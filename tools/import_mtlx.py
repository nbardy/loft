#!/usr/bin/env python3
"""Lower MaterialX shading graphs to native Loft and WGSL."""
import argparse
from dataclasses import dataclass
from functools import cache
import json
import math
import os
from pathlib import Path
import re
import sys

import MaterialX as mx


ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "stdlib/materials/mtlx_runtime.wgsl"
EXAMPLES = ROOT / "tools/tests/fixtures/materialx"
TYPES = {
    "float": "f32", "integer": "i32", "boolean": "bool",
    "vector2": "vec2f", "vector3": "vec3f", "vector4": "vec4f",
    "color3": "vec3f", "color4": "vec4f",
}
TEXT = {"filename", "string"}
SURFACES = {"standard_surface", "open_pbr_surface", "gltf_pbr", "UsdPreviewSurface",
            "usd_preview_surface"}
SWIZZLES = "xyzw"
IDENTIFIER = re.compile(r"[a-z][a-z0-9_]*\Z")
LOFT_KEYWORDS = set("as if else let fn for use pub mod kind build schedule param target true false self wgsl".split())
CHART_ARGS = "p: vec3f, n: vec3f, fp: f32"
LOFT_TYPES = """use stdlib::materials::micro_surface::{MicroSurface}
use stdlib::materials::openpbr::{OpenPbrParams}
"""


class ImportError(ValueError):
    """A material that cannot be represented by the importer."""


def identifier(name):
    return re.sub(r"[^a-z0-9_]+", "_", name.lower()).strip("_")


def module_name(name, explicit):
    if not explicit:
        name = identifier(name)
        if not IDENTIFIER.fullmatch(name) or name in LOFT_KEYWORDS:
            name = "material_" + name
    if not IDENTIFIER.fullmatch(name) or name in LOFT_KEYWORDS:
        raise ImportError(f"invalid Loft module name {name!r}; use a lower-case identifier")
    return name


def number(value):
    value = float(value)
    if not math.isfinite(value) or abs(value) > 3.4028234663852886e38:
        raise ImportError(f"number outside finite WGSL f32 range: {value}")
    result = repr(value)
    if "e" in result and "." not in result.split("e")[0]:
        result = result.replace("e", ".0e")
    return result


def dimensions(kind):
    return int(TYPES[kind][3]) if TYPES.get(kind, "").startswith("vec") else 1


@dataclass(frozen=True)
class Value:
    kind: str
    code: str
    text: str | None = None
    uniform: bool = False


def literal(kind, raw):
    if kind in TEXT:
        return Value(kind, "", raw, True)
    if kind not in TYPES:
        raise ImportError(f"unsupported value type {kind!r}")
    if kind == "boolean":
        if raw not in {"true", "false", "1", "0"}:
            raise ImportError(f"invalid boolean {raw!r}")
        code = "true" if raw in {"true", "1"} else "false"
    elif kind == "integer":
        integer = int(raw)
        if not -(2**31) <= integer < 2**31:
            raise ImportError(f"integer outside WGSL i32 range: {raw}")
        code = f"{integer}i"
    else:
        fields = [number(x) for x in re.split(r"[,\s]+", raw.strip())]
        if len(fields) not in {1, dimensions(kind)}:
            raise ImportError(f"{kind} needs {dimensions(kind)} components, got {raw!r}")
        code = fields[0] if kind == "float" else f"{TYPES[kind]}({', '.join(fields)})"
    return Value(kind, code, None, True)


def as_type(value, kind):
    if value.kind == kind:
        return value.code
    if value.kind in TYPES and kind in TYPES and TYPES[value.kind] == TYPES[kind]:
        return value.code
    if value.kind == "float" and dimensions(kind) > 1:
        return f"{TYPES[kind]}({value.code})"
    raise ImportError(f"cannot use {value.kind} as {kind}; insert a MaterialX convert node")


def channel(code, index):
    return f"({code}).{SWIZZLES[index]}"


def scalar_call(function, kind, values):
    width = dimensions(kind)
    calls = []
    for index in range(width):
        args = [channel(v.code, index) if dimensions(v.kind) > 1 else v.code for v in values]
        calls.append(f"{function}({', '.join(args)})")
    return calls[0] if width == 1 else f"{TYPES[kind]}({', '.join(calls)})"


@cache
def standard_library():
    library = mx.createDocument()
    mx.loadLibraries(mx.getDefaultDataLibraryFolders(), mx.getDefaultDataSearchPath(), library)
    return library


def read_document(path):
    doc = mx.createDocument()
    search = mx.FileSearchPath(str(path.parent))
    search.append(mx.getDefaultDataSearchPath())
    mx.readFromXmlFile(doc, str(path), search)
    doc.setDataLibrary(standard_library())
    return doc


def connection(port):
    if port.hasAttribute("nodegraph"):
        output = port.getConnectedOutput()
        if output is None:
            raise ImportError(f"{port.getNamePath()}: unresolved nodegraph output")
        return output, ""
    if port.hasAttribute("nodename"):
        node = port.getConnectedNode()
        if node is None:
            raise ImportError(f"{port.getNamePath()}: unresolved node {port.getNodeName()!r}")
        return node, port.getOutputString()
    if port.hasAttribute("output"):
        output = port.getConnectedOutput()
        if output is None:
            raise ImportError(f"{port.getNamePath()}: unresolved output {port.getOutputString()!r}")
        return output, ""
    return None, ""


def find_surface(doc, selection):
    local = [n for n in doc.traverseTree() if isinstance(n, mx.Node)]
    materials = [n for n in local if n.getCategory() == "surfacematerial"]
    surfaces = [n for n in local if n.getType() == "surfaceshader"]
    candidates = materials or surfaces
    if selection:
        candidates = [n for n in materials + surfaces
                      if selection in {n.getName(), n.getNamePath()}]
    if len(candidates) != 1:
        names = ", ".join(n.getNamePath() for n in candidates or materials or surfaces)
        raise ImportError(f"select one surface with --material (available: {names or 'none'})")
    node = candidates[0]
    label = node.getNamePath()
    if node.getCategory() == "surfacematerial":
        surface = node.getInput("surfaceshader")
        node = connection(surface)[0] if surface is not None else None
        seen = set()
        while isinstance(node, mx.Output):
            if node.getNamePath() in seen:
                raise ImportError(f"{label}: cycle in surface output")
            seen.add(node.getNamePath())
            node = connection(node)[0]
        if node is None:
            raise ImportError(f"{label}: missing surfaceshader connection")
    if node.getCategory() not in SURFACES:
        raise ImportError(f"unsupported surface {node.getCategory()!r} at {node.getNamePath()}")
    return label, node


@dataclass(frozen=True)
class Scope:
    path: tuple[str, ...] = ()
    implementation: str = ""
    instance: mx.Node | None = None
    parent: "Scope | None" = None


class Graph:
    """Resolve a reachable output once per graph instance, in dependency order."""
    def __init__(self, compiler):
        self.compiler = compiler
        self.values = {}
        self.active = set()
        self.lines = []

    def port(self, port, scope):
        source, output = connection(port) if isinstance(port, mx.PortElement) else (None, "")
        if source is not None:
            # A nodegraph edge can leave a compound instance. An interface in
            # that graph belongs to its own instance or standalone declaration.
            owner = source.getParent().getNamePath()
            while scope.parent is not None and scope.implementation != owner:
                scope = scope.parent
            return self.resolve(source, output, scope)
        if isinstance(port, mx.Input) and port.hasInterfaceName():
            name = port.getInterfaceName()
            if scope.instance is not None:
                return self.input(scope.instance, name, scope.parent)
            interface = port.getInterfaceInput()
            if interface is None:
                raise ImportError(f"{port.getNamePath()}: unresolved interface {name!r}")
            return self.resolve(interface, "", scope)
        if isinstance(port, mx.Input) and port.hasDefaultGeomPropString():
            prop = port.getDefaultGeomPropString()
            geometry = {
                "Pobject": "mx_position(p)", "Pworld": "mx_position(p)",
                "Nobject": "mx_normal(n)", "Nworld": "mx_normal(n)",
                "Tobject": "mx_tangent(mx_normal(n))", "Tworld": "mx_tangent(mx_normal(n))",
                "Bobject": "cross(mx_normal(n), mx_tangent(mx_normal(n)))",
                "Bworld": "cross(mx_normal(n), mx_tangent(mx_normal(n)))",
                "UV0": "mx_texcoord(p)",
            }
            if prop not in geometry:
                raise ImportError(f"{port.getNamePath()}: unsupported geomprop {prop!r}")
            return Value(port.getType(), geometry[prop])
        if not port.hasValueString() and port.getType() not in TEXT:
            raise ImportError(f"{port.getNamePath()}: missing value or connection")
        return literal(port.getType(), port.getValueString())

    def input(self, node, name, scope):
        port = node.getInput(name)
        definition = self.compiler.definition(node)
        default = definition.getActiveInput(name) if definition is not None else None
        if port is None or (not port.hasValueString() and not port.hasInterfaceName()
                            and not port.hasDefaultGeomPropString()
                            and not any(port.hasAttribute(a) for a in ("nodename", "nodegraph", "output"))):
            port = default
        if port is None:
            raise ImportError(f"{node.getNamePath()}: missing input {name!r}")
        return self.resolve(port, "", scope)

    def resolve(self, element, output, scope):
        key = (scope.path, element.getNamePath(), output)
        if key in self.values:
            return self.values[key]
        if key in self.active:
            raise ImportError(f"cycle at {element.getNamePath()}")
        self.active.add(key)
        if isinstance(element, mx.Node):
            value = self.node(element, output, scope)
            if value.kind not in TEXT and not value.uniform:
                label = f"v{len(self.lines)}_{identifier(element.getName())}"
                origin = line_comment(f"{element.getNamePath()} [{element.getCategory()}]")
                self.lines.append(f"    let {label}: {TYPES[value.kind]} = {value.code}; // {origin}")
                value = Value(value.kind, label)
        else:
            value = self.port(element, scope)
            if value.kind != element.getType():
                value = Value(element.getType(), as_type(value, element.getType()), value.text, value.uniform)
        self.active.remove(key)
        self.values[key] = value
        return value

    def node(self, node, output, scope):
        definition = self.compiler.definition(node)
        if node.getType() == "multioutput":
            declared = definition.getActiveOutput(output) if definition is not None else None
            if declared is None:
                raise ImportError(f"{node.getNamePath()}: choose a declared multioutput port (got {output!r})")
            kind = declared.getType()
        else:
            kind = node.getType()
            if output and output != "out" and (definition is None or definition.getActiveOutput(output) is None):
                raise ImportError(f"{node.getNamePath()}: unknown output {output!r}")
        category = node.getCategory()
        handler = NODES.get(category)
        if handler is None:
            impl = definition.getImplementation() if definition is not None else None
            if isinstance(impl, mx.NodeGraph):
                if any(part.startswith(impl.getNamePath() + "@") for part in scope.path):
                    raise ImportError(f"recursive nodegraph {impl.getNamePath()}")
                name = impl.getNamePath()
                nested = Scope(scope.path + (f"{name}@{node.getNamePath()}",), name, node, scope)
                ports = impl.getOutputs()
                port = impl.getOutput(output) if output else (ports[0] if len(ports) == 1 else None)
                if port is not None:
                    return self.resolve(port, "", nested)
            raise ImportError(f"unsupported node {category!r} at {node.getNamePath()} ({kind})")
        if kind not in TYPES and kind not in TEXT:
            raise ImportError(f"unsupported node {category!r} at {node.getNamePath()} ({kind})")
        inputs = Inputs(self, node, scope, kind, output)
        try:
            result = handler(inputs)
        except (ValueError, KeyError) as error:
            raise ImportError(f"{node.getNamePath()} [{category}]: {error}") from error
        return result if isinstance(result, Value) else Value(kind, result)


@dataclass(frozen=True)
class Inputs:
    graph: Graph
    node: mx.Node
    scope: Scope
    kind: str
    output: str

    def get(self, key):
        return self.graph.input(self.node, key, self.scope)

    def code(self, key):
        value = self.get(key)
        if value.kind in TEXT:
            raise ImportError(f"input {key!r} is a string")
        return value.code

    def text(self, key):
        value = self.get(key)
        if value.kind not in TEXT or value.text is None:
            raise ImportError(f"input {key!r} must resolve to a literal string")
        return value.text

    def shaped(self, *keys):
        return [as_type(self.get(k), self.kind) for k in keys]

    def call(self, fn, *keys):
        return f"{fn}({', '.join(self.code(k) for k in keys)})"


NODES = {}


def lower(*categories):
    def register(handler):
        for category in categories:
            NODES[category] = handler
        return handler
    return register


for category, operator in {"add": "+", "subtract": "-", "multiply": "*", "divide": "/"}.items():
    def binary(inputs, operator=operator):
        a, b = inputs.shaped("in1", "in2")
        return f"({a} {operator} {b})"
    NODES[category] = binary


for category, fn in {"min": "min", "max": "max", "power": "pow"}.items():
    def binary_call(inputs, fn=fn):
        return f"{fn}({', '.join(inputs.shaped('in1', 'in2'))})"
    NODES[category] = binary_call


for category, fn in {
    "absval": "abs", "floor": "floor", "ceil": "ceil", "round": "round", "sin": "sin",
    "cos": "cos", "tan": "tan", "sqrt": "sqrt", "ln": "log", "exp": "exp", "sign": "sign",
    "normalize": "normalize", "magnitude": "length", "dotproduct": "dot", "crossproduct": "cross",
}.items():
    keys = ("in1", "in2") if category in {"dotproduct", "crossproduct"} else ("in",)
    def builtin(inputs, fn=fn, keys=keys):
        if inputs.kind == "integer" and fn in {"ceil", "floor", "round"}:
            return f"i32({fn}(f32({inputs.code('in')})))"
        return inputs.call(fn, *keys)
    NODES[category] = builtin


for category, keys in {
    "smoothstep": ("in", "low", "high"),
    "remap": ("in", "inlow", "inhigh", "outlow", "outhigh"),
    "contrast": ("in", "amount", "pivot"),
    "ramp4": ("valuetl", "valuetr", "valuebl", "valuebr", "texcoord"),
    "ramplr": ("valuel", "valuer", "texcoord"),
    "ramptb": ("valuet", "valueb", "texcoord"),
}.items():
    def scalar(inputs, category=category, keys=keys):
        values = [inputs.get(k) for k in keys if k != "texcoord"]
        uv = inputs.code("texcoord") if "texcoord" in keys else None
        if uv is not None:
            # The coordinate is shared by all channels, unlike the ramp values.
            calls = [f"mx_{category}({', '.join([*(channel(v.code, i) if dimensions(v.kind) > 1 else v.code for v in values), uv])})"
                     for i in range(dimensions(inputs.kind))]
            return calls[0] if len(calls) == 1 else f"{TYPES[inputs.kind]}({', '.join(calls)})"
        return scalar_call(f"mx_{category}", inputs.kind, values)
    NODES[category] = scalar


for category, keys in {
    "place2d": ("texcoord", "pivot", "scale", "rotate", "offset", "operationorder"),
    "rotate2d": ("in", "amount"),
    "rotate3d": ("in", "amount", "axis"),
    "cellnoise2d": ("texcoord",),
    "cellnoise3d": ("position",),
    "unifiednoise2d": ("texcoord", "freq", "offset", "jitter", "outmin", "outmax",
                       "clampoutput", "octaves", "lacunarity", "diminish", "type", "style"),
    "unifiednoise3d": ("position", "freq", "offset", "jitter", "outmin", "outmax",
                       "clampoutput", "octaves", "lacunarity", "diminish", "type", "style"),
}.items():
    NODES[category] = lambda inputs, category=category, keys=keys: inputs.call(f"mx_{category}", *keys)


@lower("constant")
def constant(inputs):
    return inputs.get("value")


@lower("modulo")
def modulo(inputs):
    a, b = inputs.shaped("in1", "in2")
    return f"({a} - {b} * floor({a} / {b}))"


@lower("clamp")
def clamp(inputs):
    return f"clamp({', '.join(inputs.shaped('in', 'low', 'high'))})"


@lower("mix")
def mix(inputs):
    return f"mix({', '.join(inputs.shaped('bg', 'fg', 'mix'))})"


@lower("invert")
def invert(inputs):
    value, amount = inputs.shaped("in", "amount")
    return f"({amount} - {value})"


@lower("rgbtohsv", "hsvtorgb", "hsvadjust", "luminance")
def color(inputs):
    category = inputs.node.getCategory()
    code = inputs.code("in")
    argument = f"({code}).rgb" if inputs.kind == "color4" else code
    extra = {"hsvadjust": "amount", "luminance": "lumacoeffs"}.get(category)
    if extra is not None:
        argument += f", {inputs.code(extra)}"
    rgb = f"mx_{category}({argument})"
    return f"vec4f({rgb}, ({code}).a)" if inputs.kind == "color4" else rgb


@lower("convert")
def convert(inputs):
    value = inputs.get("in")
    source = value.kind
    destination = inputs.kind
    a, b = dimensions(source), dimensions(destination)
    code = value.code
    if source == destination or TYPES[source] == TYPES[destination]:
        return code
    if destination == "boolean":
        return f"({code} != {TYPES[source]}(0))"
    if source == "boolean":
        code = f"select(0.0, 1.0, {code})"
    if a > b:
        return f"({code}).{SWIZZLES[:b]}"
    if a == b:
        return f"{TYPES[destination]}({code})"
    if a == 1:
        scalar = f"f32({code})" if source == "integer" else code
        return f"{TYPES[destination]}({scalar})"
    tail = ["0.0"] * (b - a)
    if destination == "color4" or (source == "color3" and destination == "vector4"):
        tail[-1] = "1.0"
    return f"{TYPES[destination]}({code}, {', '.join(tail)})"


@lower("extract")
def extract(inputs):
    value = inputs.get("in")
    index = inputs.get("index")
    if index.uniform:
        i = int(index.code.removesuffix("i"))
        if not 0 <= i < dimensions(value.kind):
            raise ImportError(f"channel index {i} outside {value.kind}")
        return channel(value.code, i)
    return f"({value.code})[clamp({index.code}, 0i, {dimensions(value.kind)-1}i)]"


@lower("separate2", "separate3", "separate4")
def separate(inputs):
    name = inputs.output.removeprefix("out")
    if len(name) != 1 or name not in "xyzwrgba":
        raise ImportError(f"unknown channel {inputs.output!r}")
    return f"({inputs.code('in')}).{name}"


@lower("combine2", "combine3", "combine4")
def combine(inputs):
    count = int(inputs.node.getCategory()[-1])
    return inputs.call(TYPES[inputs.kind], *(f"in{i}" for i in range(1, count+1)))


@lower("swizzle")
def swizzle(inputs):
    value = inputs.get("in")
    mask = inputs.text("channels").translate(str.maketrans("rgba", SWIZZLES))
    if len(mask) != dimensions(inputs.kind):
        raise ImportError(f"channel mask {mask!r} does not match {inputs.kind}")
    parts = []
    for char in mask:
        if char in "01":
            parts.append(f"{char}.0")
        elif char in SWIZZLES[:dimensions(value.kind)]:
            parts.append(value.code if dimensions(value.kind) == 1 else f"({value.code}).{char}")
        else:
            raise ImportError(f"invalid channel {char!r} for {value.kind}")
    return parts[0] if len(parts) == 1 else f"{TYPES[inputs.kind]}({', '.join(parts)})"


@lower("ifequal", "ifgreater", "ifgreatereq")
def conditional(inputs):
    op = {"ifequal": "==", "ifgreater": ">", "ifgreatereq": ">="}[inputs.node.getCategory()]
    return f"select({inputs.code('in2')}, {inputs.code('in1')}, {inputs.code('value1')} {op} {inputs.code('value2')})"


@lower("switch")
def switch(inputs):
    category = inputs.get("which")
    suffix = "i" if category.kind == "integer" else ".0"
    result = f"{TYPES[inputs.kind]}(0)"
    for index in range(10, 0, -1):
        result = f"select({result}, {inputs.code(f'in{index}')}, {category.code} < {index}{suffix})"
    return result


@lower("position", "normal", "tangent", "bitangent")
def chart(inputs):
    if inputs.text("space") not in {"world", "object"}:
        raise ImportError(f"unsupported chart space {inputs.text('space')!r}")
    return {
        "position": "mx_position(p)", "normal": "mx_normal(n)",
        "tangent": "mx_tangent(mx_normal(n))",
        "bitangent": "cross(mx_normal(n), mx_tangent(mx_normal(n)))",
    }[inputs.node.getCategory()]


@lower("texcoord")
def texcoord(inputs):
    if inputs.code("index") != "0i":
        raise ImportError("the Loft chart supplies only texture coordinate set 0")
    return "vec3f(mx_texcoord(p), 0.0)" if inputs.kind == "vector3" else "mx_texcoord(p)"


@lower("noise2d", "noise3d", "fractal3d", "worleynoise2d", "worleynoise3d")
def noise(inputs):
    category = inputs.node.getCategory()
    two_d = category.endswith("2d")
    q = inputs.code("texcoord" if two_d else "position")
    width = dimensions(inputs.kind)
    if category.startswith("worley"):
        scalar = "true" if width == 1 else "false"
        return f"mx_{category}({q}, {inputs.code('jitter')}, {inputs.code('style')}, {scalar}).{SWIZZLES[:width]}"
    extra = ""
    if category == "fractal3d":
        extra = ", " + ", ".join(inputs.code(x) for x in ("octaves", "lacunarity", "diminish"))
    result = f"mx_{category}({q}{extra})"
    shift = {"noise2d": "vec2f(19, 73)", "noise3d": "vec3f(19, 73, 29)",
             "fractal3d": "vec3f(19, 193, 17)"}[category]
    shifted = f"mx_{category}({q} + {shift}{extra}).x"
    if width == 4:
        result = f"vec4f({result}, {shifted})"
    elif width == 2 and category == "fractal3d":
        result = f"vec2f({result}.x, {shifted})"
    elif width < 3:
        result += f".{SWIZZLES[:width]}"
    result += f" * {as_type(inputs.get('amplitude'), inputs.kind)}"
    if category != "fractal3d":
        result += f" + {as_type(inputs.get('pivot'), inputs.kind)}"
    return result


@lower("normalmap")
def normalmap(inputs):
    scale = as_type(inputs.get("scale"), "vector2")
    return f"mx_normalmap({inputs.code('in')}, {scale}, {inputs.code('normal')}, {inputs.code('tangent')}, {inputs.code('bitangent')})"


@lower("bump")
def bump(inputs):
    height = inputs.get("height")
    n, t, b = (inputs.code(x) for x in ("normal", "tangent", "bitangent"))
    if height.uniform:
        return n
    compiler = inputs.graph.compiler
    fn = compiler.height_function(inputs.node, inputs.scope)
    h = "max(0.5 * abs(fp), 0.00001)"
    def derivative(direction):
        return f"{fn}(p + ({direction}) * {h}, n, fp) - {fn}(p - ({direction}) * {h}, n, fp)"
    return f"mx_bump({derivative(t)}, {derivative(b)}, {h}, {inputs.code('scale')}, {n}, {t}, {b})"


def line_comment(text):
    return text.replace("\n", r"\n").replace("\r", r"\r").replace("{{", "{ {")


def texture_hook(inputs, suffix, file_key, uv, fallback, kind=None):
    kind = kind or inputs.kind
    filename = inputs.text(file_key)
    if not filename:
        return fallback
    return inputs.graph.compiler.texture(inputs, suffix, filename, kind, fallback, uv)


@lower("image", "tiledimage")
def image(inputs):
    uv = inputs.code("texcoord")
    if inputs.node.getCategory() == "tiledimage":
        tiling, offset, source, target = (inputs.code(k) for k in
            ("uvtiling", "uvoffset", "realworldimagesize", "realworldtilesize"))
        uv = f"(({uv} * {tiling} - {offset}) / {source} * {target})"
    return texture_hook(inputs, "", "file", uv, inputs.code("default"))


@lower("triplanarprojection", "triplanar")
def triplanar(inputs):
    p = inputs.code("position")
    up = inputs.code("upaxis")
    uv = f"mx_triplanar_uv({p}, {up})"
    weights = inputs.call("mx_triplanar", "normal", "blend")
    default = inputs.code("default")
    return " + ".join(f"{texture_hook(inputs, axis, 'file'+axis, f'{uv}[{i}]', default)} * {weights}.{axis}"
                      for i, axis in enumerate("xyz"))


@lower("UsdUVTexture")
def usd_texture(inputs):
    uv, fallback, scale, bias = (inputs.code(k) for k in ("st", "fallback", "scale", "bias"))
    sampled = texture_hook(inputs, "", "file", uv, fallback, "color4")
    return f"({sampled} * {scale} + {bias}).{inputs.output}"


@lower("UsdPrimvarReader", "geompropvalue")
def primvar(inputs):
    usd = inputs.node.getCategory() == "UsdPrimvarReader"
    name = inputs.text("varname" if usd else "geomprop")
    if inputs.kind == "vector2" and name in {"st", "uv", "UVMap", "map1", "UV0"}:
        return "mx_texcoord(p)"
    inputs.graph.compiler.warnings.add(f"{inputs.node.getNamePath()}: using fallback for primvar {name!r}")
    return inputs.get("fallback" if usd else "default")


@lower("UsdTransform2d")
def usd_transform(inputs):
    uv, scale, rotation, translation = (inputs.code(k) for k in ("in", "scale", "rotation", "translation"))
    return f"mx_rotate2d({uv} * {scale}, -({rotation})) + {translation}"


def function(name, args, result, body):
    return f"fn {name}({args}) -> {result} {{\n" + "\n".join(body) + "\n}\n"


# Values on this side of the metal/glass boundary are carried by MicroSurface.
# Additional optical inputs are evaluated in the same graph and returned by optics_at.
MICRO = {
    "base": "vec3f(1)", "normal": "mx_normal(n)", "tangent": "mx_tangent(mx_normal(n))",
    "emission": "vec3f(0)", "rough": "0.3", "metal": "0.0", "aniso": "0.0", "ior": "1.5",
    "coat": "0.0", "coat_rough": "0.0", "sss": "0.0", "sss_color": "vec3f(1)",
    "radius_mm": "0.0", "thickness_mm": "0.0", "ao": "1.0", "sheen": "vec3f(0)",
    "sheen_rough": "0.5", "height_m": "0.0",
}
def surface_parameters(inputs):
    """Map the four source models to the current Loft material ABI."""
    category = inputs.node.getCategory()
    micro, optics = {}, {}
    used = set()

    def take(name):
        used.add(name)
        return inputs.get(name)

    def assign(mapping, fields):
        mapping.update((dest, take(source)) for dest, source in fields.items())

    def expr(mapping, dest, template, *source):
        args = [take(name) for name in source]
        mapping[dest] = Value("", template.format(*(v.code for v in args)), uniform=all(v.uniform for v in args))

    if category == "standard_surface":
        assign(micro, {
            "normal": "normal", "rough": "specular_roughness", "metal": "metalness",
            "aniso": "specular_anisotropy", "ior": "specular_IOR", "coat": "coat",
            "coat_rough": "coat_roughness", "sss": "subsurface", "sss_color": "subsurface_color",
            "sheen_rough": "sheen_roughness",
        })
        expr(micro, "tangent", "mx_rotate3d({}, 360.0 * {}, {})", "tangent", "specular_rotation", "normal")
        expr(micro, "base", "{} * {}", "base_color", "base")
        expr(micro, "emission", "{} * {}", "emission_color", "emission")
        expr(micro, "sheen", "{} * {}", "sheen_color", "sheen")
        expr(micro, "radius_mm", "dot({} * {}, vec3f(1.0/3.0))", "subsurface_radius", "subsurface_scale")
        assign(optics, {
            "diffuse_roughness": "diffuse_roughness", "specular_weight": "specular",
            "transmission": "transmission", "transmission_color": "transmission_color",
            "coat_ior": "coat_IOR", "film_ior": "thin_film_IOR", "film_nm": "thin_film_thickness",
        })
        expr(optics, "subsurface_radius_m", "0.001 * {} * {}", "subsurface_radius", "subsurface_scale")
    elif category == "open_pbr_surface":
        assign(micro, {
            "normal": "geometry_normal", "tangent": "geometry_tangent",
            "rough": "specular_roughness", "metal": "base_metalness",
            "aniso": "specular_roughness_anisotropy", "ior": "specular_ior",
            "coat": "coat_weight", "coat_rough": "coat_roughness",
            "sss": "subsurface_weight", "sss_color": "subsurface_color", "sheen_rough": "fuzz_roughness",
        })
        expr(micro, "base", "{} * {}", "base_color", "base_weight")
        expr(micro, "emission", "{} * {}", "emission_color", "emission_luminance")
        expr(micro, "sheen", "{} * {}", "fuzz_color", "fuzz_weight")
        expr(micro, "radius_mm", "dot({} * {}, vec3f(1.0/3.0))", "subsurface_radius", "subsurface_radius_scale")
        assign(optics, {
            "diffuse_roughness": "base_diffuse_roughness", "specular_weight": "specular_weight",
            "transmission": "transmission_weight", "transmission_color": "transmission_color",
            "coat_ior": "coat_ior", "film_ior": "thin_film_ior",
        })
        expr(optics, "film_nm", "1000.0 * {} * {}", "thin_film_thickness", "thin_film_weight")
        expr(optics, "subsurface_radius_m", "0.001 * {} * {}", "subsurface_radius", "subsurface_radius_scale")
    elif category == "gltf_pbr":
        assign(micro, {
            "base": "base_color", "normal": "normal", "rough": "roughness", "metal": "metallic",
            "aniso": "anisotropy_strength", "ior": "ior", "coat": "clearcoat",
            "coat_rough": "clearcoat_roughness", "ao": "occlusion", "sheen": "sheen_color",
            "sheen_rough": "sheen_roughness",
        })
        expr(micro, "tangent", "mx_rotate3d({}, -degrees({}), {})", "tangent", "anisotropy_rotation", "normal")
        expr(micro, "emission", "{} * {}", "emissive", "emissive_strength")
        assign(optics, {
            "specular_weight": "specular", "transmission": "transmission",
            "transmission_color": "attenuation_color", "film_ior": "iridescence_ior",
        })
        optics["coat_ior"] = literal("float", "1.5")
        expr(optics, "film_nm", "{} * {}", "iridescence", "iridescence_thickness")
    else:
        assign(micro, {
            "base": "diffuseColor", "emission": "emissiveColor", "rough": "roughness",
            "coat": "clearcoat", "coat_rough": "clearcoatRoughness", "ior": "ior",
            "ao": "occlusion", "height_m": "displacement",
        })
        expr(micro, "metal", "select({}, 0.0, {} != 0i)", "metallic", "useSpecularWorkflow")
        expr(micro, "normal", "mx_normalmap(0.5 * ({} + 1.0), vec2f(1), mx_normal(n), mx_tangent(mx_normal(n)), cross(mx_normal(n), mx_tangent(mx_normal(n))))", "normal")
        expr(optics, "transmission", "select(0.0, 1.0 - saturate({}), {} == 0i && {} == 0.0)",
             "opacity", "opacityMode", "opacityThreshold")
        expr(optics, "specular_weight", "select(1.0, dot({}, vec3f(0.2126, 0.7152, 0.0722)) / 0.04, {} != 0i)",
             "specularColor", "useSpecularWorkflow")
        optics["coat_ior"] = literal("float", "1.5")

    for port in inputs.node.getInputs():
        name = port.getName()
        if name not in used:
            # Traverse even discarded inputs so exotic nodes cannot silently fall back.
            value = take(name)
            default = inputs.graph.compiler.definition(inputs.node).getActiveInput(name)
            if default is None or not value.uniform or port.getValue() != default.getValue():
                inputs.graph.compiler.warnings.add(f"{port.getNamePath()}: input has no matching Loft surface field")
    return micro, optics


class Compiler:
    def __init__(self, name, source):
        self.name = name
        self.source = source
        self.warnings = set()
        self.helpers = {}
        self.heights = {}
        self.texture_names = {}

    def definition(self, node):
        nd = node.getNodeDef()
        if nd is None and node.getCategory() == "usd_preview_surface":
            nd = standard_library().getNodeDef("ND_UsdPreviewSurface_surfaceshader")
        return nd

    def texture(self, inputs, suffix, filename, kind, fallback, uv):
        path = inputs.node.getNamePath()
        key = (inputs.scope.path, path, suffix)
        if key not in self.texture_names:
            name = f"{self.name}_texture_{len(self.texture_names)}_{identifier(inputs.node.getName())}{suffix}"
            self.texture_names[key] = name
            file_key = "file" + suffix
            file_port = inputs.node.getInput(file_key)
            # MaterialX may supply this through a graph interface. The original
            # value and node path still identify the edit point in that case.
            prefix = inputs.node.getActiveFilePrefix()
            color = file_port.getActiveColorSpace() if file_port is not None else inputs.node.getActiveColorSpace()
            asset = line_comment(json.dumps(prefix + filename, ensure_ascii=True))
            color = line_comment(color or "unspecified")
            self.helpers[name] = (
                f"// Texture {line_comment(path)}: {asset}, colorspace {color}\n"
                + function(name, f"uv: vec2f, fp: f32, fallback: {TYPES[kind]}", TYPES[kind],
                           ["    return fallback;"])
            )
            self.warnings.add(f"{path}: {prefix + filename!r} uses MaterialX fallback (edit {name})")
        return f"{self.texture_names[key]}({uv}, fp, {fallback})"

    def height_function(self, node, scope):
        key = (scope.path, node.getNamePath())
        if key not in self.heights:
            name = f"{self.name}_height_{len(self.heights)}_{identifier(node.getName())}"
            self.heights[key] = name
            graph = Graph(self)
            result = graph.input(node, "height", scope)
            self.helpers[name] = function(name, CHART_ARGS, "f32", graph.lines + [f"    return {result.code};"])
        return self.heights[key]

    def compile(self, node):
        if self.definition(node) is None:
            raise ImportError(f"{node.getNamePath()}: missing NodeDef for {node.getCategory()}")
        name = self.name
        graph = Graph(self)
        category = node.getCategory()
        micro, optics = surface_parameters(Inputs(graph, node, Scope(), node.getType(), ""))
        adapter = "mx_open_pbr_surface_to_micro" if category == "open_pbr_surface" else "mx_standard_surface_to_micro"
        fields = [f"        {micro[k].code if k in micro else default}, // {k}"
                  for k, default in MICRO.items()]
        sample_lines = [f"    let s = {adapter}(", *fields, "    );"]
        # Keep the scene ABI usable for an engine that calls optics with a baked
        # sample. Graph-driven optical-only fields require the original chart.
        scene_optics = []
        full_optics = []
        for field, value in optics.items():
            line = f"    params.{field} = {value.code};"
            full_optics.append(line)
            if value.uniform:
                scene_optics.append(line)
            if not value.uniform:
                self.warnings.add(f"{node.getNamePath()}: graph-driven {field} requires {name}_optics_at")
        setup = ["    var params = micro_to_openpbr(s);"]
        pair = f"{name}_surface_and_optics"
        evaluate = f"{name}_evaluate"
        return "\n".join([
            f"// Source: {line_comment(self.source.name)} / {line_comment(node.getNamePath())} [{category}]",
            *self.helpers.values(),
            f"struct {pair} {{ surface: MicroSurface, optics: OpenPbrParams }}\n",
            function(evaluate, CHART_ARGS, pair, graph.lines + sample_lines + setup + full_optics
                     + [f"    return {pair}(s, params);"]),
            function(f"{name}_eval", CHART_ARGS, "MicroSurface",
                     [f"    return {evaluate}(p, n, fp).surface;"]),
            function(f"{name}_optics", "s: MicroSurface, treatment: f32", "OpenPbrParams",
                     setup + scene_optics + ["    return params;"]),
            function(f"{name}_optics_at", CHART_ARGS, "OpenPbrParams",
                     [f"    return {evaluate}(p, n, fp).optics;"]),
        ])


def loft_module(name):
    return LOFT_TYPES + f"""
# Metres in the specimen chart. The engine supplies treatment and footprint.
pub fn {name}_sample(p: v3, n: v3, treatment: f, fp: f) -> MicroSurface =
  wgsl(p: v3, n: v3, treatment: f, fp: f) -> MicroSurface {{
    return {name}_eval(p, n, fp);
  }}

pub fn {name}_optics(s: MicroSurface, treatment: f) -> OpenPbrParams =
  wgsl(s: MicroSurface, treatment: f) -> OpenPbrParams {{
    return {name}_optics(s, treatment);
  }}

pub fn {name}_optics_at(p: v3, n: v3, fp: f) -> OpenPbrParams =
  wgsl(p: v3, n: v3, fp: f) -> OpenPbrParams {{
    return {name}_optics_at(p, n, fp);
  }}
"""


def scenes(name):
    common = f"use self::{name}::{{{name}_sample,{name}_optics}}\n"
    return {
        f"smoke_{name}_study.loft": common + f"""use stdlib::engines::micro_studio::{{micro_studio}}

fn finish() -> f {{ 0.0 }}
fn window() -> v2 {{ [96.0, 0.1] }}
schedule Main {{
  micro_studio({name}_sample,finish,"{name}.wgsl",window,{name}_optics)
}}
""",
        f"smoke_{name}_lighting.loft": common + f"""use stdlib::engines::lighting_study::{{lighting_study}}

fn finish() -> f {{ 0.0 }}
schedule Main {{
  lighting_study({name}_sample,finish,"{name}.wgsl",{name}_optics)
}}
""",
    }


def builtins():
    # Most wheels install only libraries/. Keep original upstream material
    # documents locally so builtins and the verification suite work offline.
    roots = [EXAMPLES, Path(mx.__file__).resolve().parent / "resources/Materials/Examples"]
    if location := os.environ.get("MATERIALX_EXAMPLES"):
        roots.append(Path(location).expanduser())
    result = {}
    for root in roots:
        for path in sorted(root.rglob("*.mtlx")):
            result[path.relative_to(root).with_suffix("").as_posix()] = path
    return result


def builtin_path(name):
    choices = builtins()
    name = name.removesuffix(".mtlx")
    if name in choices:
        return choices[name]
    matches = [path for key, path in choices.items() if key.rsplit("/", 1)[-1] == name]
    if len(matches) != 1:
        raise ImportError(f"cannot choose builtin {name!r}; see --list-builtins")
    return matches[0]


def compile_material(path, name=None, selection=None):
    document = read_document(path)
    label, node = find_surface(document, selection)
    name = module_name(name if name is not None else label, name is not None)
    compiler = Compiler(name, path)
    return name, compiler.compile(node), sorted(compiler.warnings)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", nargs="?", type=Path)
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--name")
    parser.add_argument("--material")
    parser.add_argument("--emit-scenes", action="store_true")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--list-builtins", action="store_true")
    modes.add_argument("--import-builtin")
    args = parser.parse_args(argv)
    if args.list_builtins:
        if args.input is not None:
            parser.error("--list-builtins takes no input path")
        print(*sorted(builtins()), sep="\n")
        return 0
    if (args.input is None) == (args.import_builtin is None) or args.out_dir is None:
        parser.error("provide INPUT.mtlx or --import-builtin NAME, and --out-dir DIR")
    try:
        path = args.input or builtin_path(args.import_builtin)
        name, shader, warnings = compile_material(path.resolve(), args.name, args.material)
        files = {
            f"{name}.loft": loft_module(name),
            f"{name}.wgsl": RUNTIME.read_text() + "\n" + shader,
        }
        if args.emit_scenes:
            files.update(scenes(name))
        args.out_dir.mkdir(parents=True, exist_ok=True)
        for filename, data in files.items():
            (args.out_dir / filename).write_text(data, encoding="utf-8")
    except (ValueError, OSError, mx.Exception) as error:
        print(f"import_mtlx: {error}", file=sys.stderr)
        return 1
    for warning in warnings:
        print(f"import_mtlx: {warning}", file=sys.stderr)
    print(f"{name}: wrote {len(files)} files to {args.out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
