"""Compile the procedural surface subset of Unity ShaderGraph."""
from dataclasses import dataclass
import json
import math
import struct


def objects(source):
    decoder = json.JSONDecoder()
    offset = 0
    while offset < len(source):
        while offset < len(source) and source[offset].isspace():
            offset += 1
        if offset == len(source):
            break
        value, offset = decoder.raw_decode(source, offset)
        yield from value if isinstance(value, list) else (value,)


def object_id(reference):
    return reference["m_Id"]


def kind(node):
    return node.get("m_Type", "").rsplit(".", 1)[-1]


def number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"expected a numeric ShaderGraph slot, got {value!r}")
    try:
        result = struct.unpack("<f", struct.pack("<f", value))[0]
    except OverflowError as error:
        raise ValueError(f"slot value {value!r} exceeds WGSL f32") from error
    if not math.isfinite(result):
        raise ValueError(f"nonfinite ShaderGraph slot value {value!r}")
    return repr(float(value))


def ty(width):
    return "f32" if width == 1 else f"vec{width}f"


@dataclass(frozen=True)
class Value:
    text: str
    width: int = 1

    def as_width(self, width):
        if width == self.width:
            return self
        if self.width == 1:
            return Value(f"{ty(width)}({self.text})", width)
        if width < self.width:
            return Value(f"{self.text}.{('xyzw')[:width]}", width)
        extra = ", ".join("0." for _ in range(width - self.width))
        return Value(f"{ty(width)}({self.text}, {extra})", width)


def literal(data, width):
    if isinstance(data, dict):
        keys = "rgba" if "r" in data else "xyzw"
        data = [data.get(axis, 0) for axis in keys[:width]]
    if isinstance(data, (tuple, list)):
        if len(data) != width:
            raise ValueError(f"expected {width} ShaderGraph components, got {data!r}")
        if width > 1:
            return Value(f"{ty(width)}({', '.join(map(number, data))})", width)
        data = data[0]
    return Value(number(data)).as_width(width)


def linear_color(data):
    # Unity's ordinary color picker stores sRGB. Preserve alpha and HDR data.
    def linear(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4

    data = dict(data)
    for key in "rgb" if "r" in data else "xyz":
        data[key] = linear(data.get(key, 0))
    return data


# Material defaults follow the standard surface block defaults, with a neutral
# coat roughness when no coat is present. Height is an optional Loft extension.
SURFACE = {
    "BaseColor": ("base_color", 3, (0.5, 0.5, 0.5)),
    "NormalTS": ("normal", 3, (0, 0, 1)),
    "Metallic": ("metallic", 1, 0),
    "Smoothness": ("roughness", 1, 0.5),
    "AmbientOcclusion": ("micro_ao", 1, 1),
    "Emission": ("emission", 3, (0, 0, 0)),
    "CoatMask": ("coat", 1, 0),
    "CoatSmoothness": ("coat_rough", 1, 0.85),
    "Height": ("height_m", 1, 0),
}
DYNAMIC = {
    "AddNode": (2, (0, 0), "({} + {})"),
    "MultiplyNode": (2, (0, 2), "({} * {})"),
    "PowerNode": (2, (0, 2), "pow({}, {})"),
    "LerpNode": (3, (0, 1, 0), "mix({}, {}, {})"),
    "SmoothstepNode": (3, (0, 1, 0), "smoothstep({}, {}, {})"),
}
NOISE = {
    "SimpleNoiseNode": ("sg_simple", 500),
    "NoiseNode": ("sg_simple", 500),
    "GradientNoiseNode": ("sg_gradient", 10),
}
NUMERIC_SLOTS = {
    "Vector1MaterialSlot": 1, "Vector2MaterialSlot": 2,
    "Vector3MaterialSlot": 3, "Vector4MaterialSlot": 4,
    "ColorRGBMaterialSlot": 3, "ColorRGBAMaterialSlot": 4,
}
NOISE_WGSL = """
// Integer cell hashing gives stable noise across graphics backends.
fn sg_hash(p: vec2i) -> f32 {
    let xy = bitcast<vec2u>(p);
    var h = (xy.x * 0x9e3779b9u) ^ (xy.y * 0x85ebca6bu);
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return f32((h ^ (h >> 16u)) >> 8u) / 16777216.;
}
fn sg_value(p: vec2f) -> f32 {
    let i = vec2i(floor(p));
    let f = fract(p);
    let w = f*f*(3.-2.*f);
    return mix(mix(sg_hash(i), sg_hash(i+vec2i(1,0)), w.x),
               mix(sg_hash(i+vec2i(0,1)), sg_hash(i+vec2i(1,1)), w.x), w.y);
}
fn sg_simple(p: vec2f) -> f32 {
    return .125*sg_value(p) + .25*sg_value(p*.5) + .5*sg_value(p*.25);
}
fn sg_gradient_at(i: vec2i, f: vec2f) -> f32 {
    let angle = 6.2831853*sg_hash(i);
    return dot(vec2f(cos(angle), sin(angle)), f);
}
fn sg_gradient(p: vec2f) -> f32 {
    let i = vec2i(floor(p));
    let f = fract(p);
    let w = f*f*f*(f*(f*6.-15.)+10.);
    return .5 + mix(mix(sg_gradient_at(i, f), sg_gradient_at(i+vec2i(1,0), f-vec2f(1,0)), w.x),
                    mix(sg_gradient_at(i+vec2i(0,1), f-vec2f(0,1)),
                        sg_gradient_at(i+vec2i(1,1), f-vec2f(1,1)), w.x), w.y);
}
fn sg_voronoi(p: vec2f, angle: f32) -> vec2f {
    let i = vec2i(floor(p));
    let f = fract(p);
    var nearest = vec2f(8., 0.);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let cell = vec2i(x,y);
            let seed = vec2f(sg_hash(i+cell), sg_hash(i+cell+vec2i(47,89)));
            let jitter = vec2f(sin(seed.y*angle), cos(seed.x*angle))*.5+.5;
            let r = vec2f(cell)+jitter-f;
            let d = dot(r,r);
            if (d < nearest.x) { nearest = vec2f(d,jitter.x); }
        }
    }
    return vec2f(sqrt(nearest.x),nearest.y);
}
"""
CONTEXT = """// The studio provides a chart in metres. UV0 spans ten centimetres.
fn sg_uv(p: vec3f) -> vec2f { return p.xy * 10. + .5; }
fn sg_tangent(n: vec3f) -> vec3f {
    let axis = select(vec3f(0.,1.,0.), vec3f(1.,0.,0.), abs(n.x) < .9);
    return normalize(axis - n * dot(axis,n));
}
"""


class ShaderGraph:
    def __init__(self, source):
        self.objects = {}
        for obj in objects(source):
            if not isinstance(obj, dict):
                raise ValueError("ShaderGraph JSON must contain objects")
            if key := obj.get("m_ObjectId"):
                if key in self.objects:
                    raise ValueError(f"duplicate ShaderGraph object {key}")
                self.objects[key] = obj
        roots = [o for o in self.objects.values() if kind(o) == "GraphData"]
        if len(roots) != 1:
            raise ValueError("expected one ShaderGraph GraphData object")
        root = roots[0]
        self.nodes = {object_id(ref): self.objects[object_id(ref)] for ref in root["m_Nodes"]}
        self.slots = {}
        for key, node in self.nodes.items():
            slots = [self.objects[object_id(ref)] for ref in node.get("m_Slots", [])]
            self.slots[key] = {slot["m_Id"]: slot for slot in slots}
            if len(self.slots[key]) != len(slots):
                raise ValueError(f"duplicate slot on {kind(node)} {key}")
        self.edges = {}
        for edge in root.get("m_Edges", []):
            endpoints = []
            for side in ("m_OutputSlot", "m_InputSlot"):
                port = edge[side]
                key, slot = object_id(port["m_Node"]), port["m_SlotId"]
                if key not in self.nodes or slot not in self.slots[key]:
                    raise ValueError(f"edge refers to missing node or slot {key}:{slot}")
                if self.slots[key][slot].get("m_SlotType", int(side == "m_OutputSlot")) != int(side == "m_OutputSlot"):
                    raise ValueError(f"edge has wrong port direction at {key}:{slot}")
                endpoints.append((key, slot))
            output, target = endpoints
            if target in self.edges:
                raise ValueError(f"multiple connections to ShaderGraph input {target}")
            self.edges[target] = output

        self.blocks = {}
        for ref in root.get("m_VertexContext", {}).get("m_Blocks", []):
            key = object_id(ref)
            if any((key, slot) in self.edges for slot in self.slots[key]):
                raise ValueError(f"unsupported connected vertex block {self.nodes[key].get('m_SerializedDescriptor', key)}")
        fragments = root.get("m_FragmentContext", {}).get("m_Blocks")
        blocks = self.nodes if fragments is None else (object_id(ref) for ref in fragments)
        for key in blocks:
            node = self.nodes[key]
            if kind(node) != "BlockNode":
                continue
            descriptor = node.get("m_SerializedDescriptor", "")
            if not descriptor.startswith("SurfaceDescription."):
                continue
            field = descriptor.rsplit(".", 1)[-1]
            slot, = self.slots[key]
            if field not in SURFACE:
                if (key, slot) in self.edges:
                    raise ValueError(f"unsupported connected surface block {descriptor}")
                continue
            if field in self.blocks:
                raise ValueError(f"duplicate surface block {descriptor}")
            self.blocks[field] = (key, slot)
        if not self.blocks:
            raise ValueError("ShaderGraph has no supported surface blocks")

    def wgsl(self, name):
        helpers = {}
        emitter = Emitter(self, name, helpers)
        fields = {}
        for block, (field, width, fallback) in SURFACE.items():
            if block in self.blocks:
                key, slot = self.blocks[block]
                value = emitter.input(key, slot, fallback, width).text
            else:
                value = literal(fallback, width).text
            if block == "NormalTS":
                value = f"normalize(mat3x3f(tangent, cross(n,tangent), n) * {value})"
            elif block in {"Smoothness", "CoatSmoothness"}:
                value = f"1. - clamp({value}, 0., 1.)"
            elif block in {"Metallic", "AmbientOcclusion", "CoatMask"}:
                value = f"clamp({value}, 0., 1.)"
            fields[field] = value
        body = "\n".join(emitter.lines)
        assign = "".join(f"    surface.{field} = {value};\n" for field, value in fields.items()
                         if field != "base_color")
        return (f"// Generated by tools/import_shader.py from Unity ShaderGraph.\n"
                + CONTEXT + NOISE_WGSL + "".join(body for _, body in helpers.values()) + f"""
fn {name}_surface(p: vec3f, n: vec3f, control: f32, pitch: f32) -> MicroSurface {{
    let uv = sg_uv(p);
    let tangent = sg_tangent(n);
{body}
    var surface = micro_surface_default({fields['base_color']}, n);
    surface.tangent = tangent;
{assign}    return surface;
}}
""")


class Emitter:
    def __init__(self, graph, name, helpers, sampling_height=False):
        self.graph = graph
        self.name = name
        self.helpers = helpers
        self.sampling_height = sampling_height
        self.lines = []
        self.values = {}
        self.active = set()

    def let(self, value):
        name = f"node_{len(self.lines)}"
        self.lines.append(f"    let {name}: {ty(value.width)} = {value.text};")
        return Value(name, value.width)

    def input(self, key, slot, default=0, width=None):
        edge = self.graph.edges.get((key, slot))
        if edge is not None:
            value = self.output(*edge)
            return value if width is None else value.as_width(width)
        obj = self.graph.slots[key].get(slot, {})
        data = obj.get("m_Value", obj.get("m_DefaultValue", default))
        if kind(obj) in {"ColorRGBMaterialSlot", "ColorRGBAMaterialSlot"} and obj.get("m_ColorMode", 0) == 0:
            data = linear_color(data)
        # Dynamic unconnected vector slots use their first component as a
        # scalar; once linked, Unity derives width from the connected ports.
        native = NUMERIC_SLOTS.get(kind(obj), width or 1)
        if native == 1 and isinstance(data, dict) and "e00" in data:
            data = data["e00"]
        value = literal(data, native)
        return value if width is None else value.as_width(width)

    def output(self, key, slot):
        port = key, slot
        if port in self.active:
            raise ValueError(f"cycle in ShaderGraph at {key}:{slot}")
        if port not in self.values:
            self.active.add(port)
            values = self.node(key)
            if slot not in values:
                raise ValueError(f"unsupported output slot {slot} on {kind(self.graph.nodes[key])} {key}")
            self.values.update({(key, index): self.let(value) for index, value in values.items()})
            self.active.remove(port)
        return self.values[port]

    def normal_from_height(self, key, strength):
        edge = self.graph.edges.get((key, 0))
        if edge is None:
            return Value("vec3f(0.,0.,1.)", 3)
        if self.sampling_height:
            raise ValueError("a height field cannot depend on Normal From Height")
        if edge not in self.helpers:
            name = f"{self.name}_height_{len(self.helpers)}"
            height = Emitter(self.graph, self.name, self.helpers, sampling_height=True)
            output = height.output(*edge).as_width(1).text
            body = "\n".join(height.lines)
            self.helpers[edge] = name, f"""
fn {name}(p: vec3f, n: vec3f, control: f32, pitch: f32) -> f32 {{
    let uv = sg_uv(p);
{body}
    return {output};
}}
"""
        name, _ = self.helpers[edge]
        # Central differences in the chart tangent frame work in both relief
        # and shading passes, including branches where screen derivatives fail.
        h = self.let(Value("max(pitch, 0.00001)")).text
        gradients = []
        for direction in ("tangent", "cross(n,tangent)"):
            hi = f"{name}(p + {direction} * {h}, n, control, pitch)"
            lo = f"{name}(p - {direction} * {h}, n, control, pitch)"
            gradients.append(self.let(Value(f"({hi} - {lo}) / (2. * {h})")).text)
        return Value(f"normalize(vec3f(-({strength}) * {gradients[0]}, -({strength}) * {gradients[1]}, 1.))", 3)

    def node(self, key):
        node = self.graph.nodes[key]
        node_kind = kind(node)

        def read(slot, default=0, width=None):
            return self.input(key, slot, default, width)

        def scalar(slot, default=0):
            return read(slot, default, 1).text

        def uv_input():
            if (key, 0) not in self.graph.edges and kind(self.graph.slots[key].get(0, {})) in {"", "UVMaterialSlot"}:
                return "uv"
            return read(0, (0, 0), 2).text

        if node_kind in DYNAMIC:
            out, defaults, operation = DYNAMIC[node_kind]
            args = [read(slot, default) for slot, default in enumerate(defaults)]
            width = min((arg.width for arg in args if arg.width > 1), default=1)
            return {out: Value(operation.format(*(arg.as_width(width).text for arg in args)), width)}
        if node_kind in NOISE:
            name, scale = NOISE[node_kind]
            return {2: Value(f"{name}({uv_input()} * {scalar(1, scale)})")}
        match node_kind:
            case "VoronoiNode":
                cell = self.let(Value(f"sg_voronoi({uv_input()} * {scalar(2, 5)}, {scalar(1, 2)})", 2))
                return {3: Value(f"{cell.text}.x"), 4: Value(f"{cell.text}.y")}
            case "RemapNode":
                arg = read(0, -1)
                src = read(1, (-1, 1), 2).text
                dst = read(2, (0, 1), 2).text
                lo = Value(f"{src}.x").as_width(arg.width).text
                bias = Value(f"{dst}.x").as_width(arg.width).text
                scale = f"(({dst}.y - {dst}.x) / ({src}.y - {src}.x))"
                return {3: Value(f"({bias} + ({arg.text} - {lo}) * {scale})", arg.width)}
            case "ColorNode":
                color = node.get("m_Color", node.get("m_Value", {}))
                channels = color.get("color", color)
                if node.get("m_SGVersion", 0) == 0 or color.get("mode", 0) == 0:
                    channels = linear_color(channels)
                return {0: literal(channels, 4)}
            case "FloatNode" | "Vector1Node":
                return {0: read(1, node.get("m_Value", 0), 1)}
            case "Vector3Node":
                value = node.get("m_Value", {})
                args = [scalar(i, value.get(axis, 0)) for i, axis in enumerate("xyz", 1)]
                return {0: Value(f"vec3f({', '.join(args)})", 3)}
            case "UVNode":
                if node.get("m_OutputChannel", 0) != 0:
                    raise ValueError(f"UVNode {key} needs a mesh UV channel other than UV0")
                return {0: Value("vec4f(uv, 0., 0.)", 4)}
            case "PositionNode":
                if node.get("m_Space", 2) not in (0, 2, 4):
                    raise ValueError(f"PositionNode {key} uses an unsupported coordinate space")
                return {0: Value("p", 3)}
            case "NormalVectorNode":
                space = node.get("m_Space", 2)
                if space not in (0, 2, 3, 4):
                    raise ValueError(f"NormalVectorNode {key} uses an unsupported coordinate space")
                return {0: Value("vec3f(0.,0.,1.)" if space == 3 else "n", 3)}
            case "SplitNode":
                v = read(0)
                if v.width == 1:
                    return {1: v, 2: Value("0."), 3: Value("0."), 4: Value("0.")}
                return {i + 1: Value(f"{v.text}.{axis}" if i < v.width else "0.")
                        for i, axis in enumerate("xyzw")}
            case "CombineNode":
                args = [scalar(i) for i in range(4)]
                return {8 - width: Value(f"{ty(width)}({', '.join(args[:width])})", width)
                        for width in (4, 3, 2)}
            case "NormalFromHeightNode":
                if node.get("m_OutputSpace", 0) != 0:
                    raise ValueError(f"NormalFromHeightNode {key} must use Tangent output space")
                return {1: self.normal_from_height(key, scalar(2, 0.01))}
            case _:
                raise ValueError(f"unsupported connected ShaderGraph node {node_kind} {key}")
