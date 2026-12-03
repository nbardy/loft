#!/usr/bin/env python3
"""Import an external shader into Loft and validate its smoke scene."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from import_shadergraph import ShaderGraph

ROOT = Path(__file__).resolve().parents[1]
PINNED_LOFT = ROOT.parent / "loft-v1-rc/target/lab/loft"
MODES = ("auto", "glsl", "shadertoy", "spv", "unity-graph")
COMMENTS = re.compile(r"/\*[\s\S]*?\*/|//[^\n]*")
STAGES = {".frag": "fragment", ".vert": "vertex", ".comp": "compute"}
NAGA_STAGE = {"fragment": "frag", "vertex": "vert", "compute": "compute"}
SHADER_TYPES = r"float|vec[234]"
SCREEN_POSITION = "array(vec2f(-1., -1.), vec2f(3., -1.), vec2f(-1., 3.))[vertex]"
ENTRY = re.compile(r"@(fragment|vertex|compute)\b\s*(?:@workgroup_size\(([^)]*)\)\s*)?"
                   r"fn\s+(\w+)\s*\(((?:[^()]|\([^()]*\))*)\)\s*(?:->\s*([^{]+))?\{")
LOCATION = re.compile(r"@location\((\d+)\)\s*((?:@\w+\([^)]*\)\s*)*)"
                      r"(?:\w+\s*:\s*)?((?:vec[234])?<f32>|\w+)")
CLEAR = """@fragment fn import_preview() -> @location(0) vec4f {
    return vec4f(.18, .48, .72, 1.);
}
"""
PREVIEW_FRAME = """struct ImportPreviewFrame {
    vp: mat4x4f, inv_vp: mat4x4f, eye_time: vec4f, sun: vec4f, size: vec4u,
}
@group(0) @binding(0) var<uniform> import_frame: ImportPreviewFrame;
"""
FRAME = """layout(set=0, binding=0, std140) uniform ImportFrameUniform {
    mat4 vp;
    mat4 inv_vp;
    vec4 eye_time;
    vec4 sun;
    uvec4 size;
    uvec4 cold;
    mat4 light_vp;
} import_frame;
"""
# FrameUniform supplies seconds and integer viewport pixels. The pinned host has
# no delta, mouse or frame-count fields, so those have explicit preview semantics.
STANDARD_UNIFORMS = {
    "iResolution": ("vec3", "vec3(vec2(import_frame.size.xy), 1.0)"),
    "u_resolution": ("vec2", "vec2(import_frame.size.xy)"),
    "iTime": ("float", "import_frame.eye_time.w"),
    "u_time": ("float", "import_frame.eye_time.w"),
    "iTimeDelta": ("float", "(1.0 / 60.0)"),
    "iFrame": ("int", "int(floor(max(0.0, import_frame.eye_time.w) * 60.0))"),
    "iMouse": ("vec4", "vec4(0.0)"),
    "iFrameRate": ("float", "60.0"),
    "iSampleRate": ("float", "44100.0"),
}


def run(*args, cwd=ROOT):
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True)
    if result.returncode:
        message = "\n".join(part.strip() for part in (result.stdout, result.stderr) if part.strip())
        raise ValueError(f"{Path(args[0]).name} failed:\n{message}")
    return result.stdout


def tool(name):
    preferred = PINNED_LOFT if name == "loft" else Path.home() / ".cargo/bin/naga"
    found = os.environ.get(name.upper()) or (str(preferred) if preferred.is_file() else shutil.which(name))
    if not found:
        raise ValueError(f"{name} not found. Set {name.upper()} to its executable path.")
    return found


def blank(match):
    return re.sub(r"[^\n]", " ", match[0])


def rewrite(source, pattern, replace, flags=0):
    """Match declarations/tokens outside comments and leave the rest verbatim."""
    matches = list(re.finditer(pattern, COMMENTS.sub(blank, source), flags))
    for match in reversed(matches):
        source = source[:match.start()] + replace(match) + source[match.end():]
    return source


def standard_uniforms(source):
    types = dict(STANDARD_UNIFORMS)

    def register(ty, name):
        if name == "u_resolution" and ty in {"vec3", "vec4"}:
            tail = "1.0" if ty == "vec3" else "1.0, 0.0"
            types[name] = (ty, f"{ty}(vec2(import_frame.size.xy), {tail})")
        if name not in types or ty != types[name][0]:
            raise ValueError(f"uniform {ty} {name} has no Loft FrameUniform mapping")
        return types[name][1]

    declarations = r"(?:lowp\s+|mediump\s+|highp\s+)?(\w+)\s+(\w+)\s*;"
    layout = r"(?:layout\s*\([^)]*\)\s*)?"
    members = {}

    def block(match):
        body, instance = match.groups()
        while body.strip():
            field = re.match(r"\s*" + declarations, body)
            if not field:
                raise ValueError("only scalar and vector FrameUniform fields are supported in GLSL uniform blocks")
            ty, name = field.groups()
            expression = register(ty, name)
            if instance:
                members[(instance, name)] = expression
            body = body[field.end():]
        return blank(match)

    def uniform(match):
        register(*match.groups())
        return blank(match)

    source = rewrite(source, layout + r"\buniform\s+\w+\s*\{([^}]*)\}\s*(\w+)?\s*;", block)
    source = rewrite(source, layout + r"\buniform\s+" + declarations, uniform)
    for (instance, name), expression in members.items():
        source = rewrite(source, rf"\b{instance}\s*\.\s*{name}\b", lambda _: f"({expression})")
    # Expand globals through the GLSL preprocessor so conditional code still works.
    code = COMMENTS.sub(blank, source)
    macros = "".join(f"#define {name} ({expr})\n" for name, (_, expr) in types.items()
                     if re.search(rf"\b{name}\b", code))
    return source, macros


def library_output(code):
    signature = rf"\b({SHADER_TYPES})\s+(\w+)\s*\(([^()]*)\)\s*\{{"
    # The last compatible function is the library's preview entry. Earlier
    # helpers remain available through ordinary GLSL calls.
    for match in reversed(list(re.finditer(signature, code))):
        ty, name, params = match.groups()
        args = []
        for param in filter(str.strip, params.split(",") if params.strip() != "void" else []):
            arg = re.fullmatch(rf"\s*(?:in\s+)?({SHADER_TYPES})\s+(\w+)\s*", param)
            if not arg:
                break
            kind, identifier = arg.groups()
            args.append({
                "float": "import_frame.eye_time.w" if "time" in identifier.lower() else "import_uv.x",
                "vec2": "import_uv",
                "vec3": "vec3(import_uv, 0.0)",
                "vec4": "vec4(import_uv, 0.0, 1.0)",
            }[kind])
        else:
            value = f"{name}({', '.join(args)})"
            return {
                "float": f"vec4(vec3({value}), 1.0)",
                "vec2": f"vec4({value}, 0.0, 1.0)",
                "vec3": f"vec4({value}, 1.0)",
                "vec4": value,
            }[ty]
    raise ValueError("GLSL library needs a preview function returning float or vec2/3/4")


def glsl_input(path, source, mode):
    code = COMMENTS.sub(blank, source)
    stage = "fragment" if mode == "shadertoy" else STAGES.get(path.suffix.lower())
    stage = stage or ("compute" if re.search(r"\blocal_size_[xyz]\b", code) else
                      "vertex" if re.search(r"\bgl_Position\b", code) else "fragment")
    source = rewrite(source, r"^[ \t]*#[ \t]*version[^\n]*", blank, re.M)
    extensions = re.findall(r"^[ \t]*#[ \t]*extension[^\n]*", COMMENTS.sub(blank, source), re.M)
    source = rewrite(source, r"^[ \t]*#[ \t]*extension[^\n]*", blank, re.M)
    if stage == "compute":
        def image(match):
            qualifiers = [q.strip() for q in (match[1] or "").split(",") if q.strip()]
            descriptor_set = next((q for q in qualifiers if re.fullmatch(r"set\s*=\s*\d+", q)), "")
            if not descriptor_set or int(descriptor_set.split("=")[1]) == 0:
                qualifiers = [q for q in qualifiers if q != descriptor_set] + ["set=1"]
            if not any(re.fullmatch(r"binding\s*=\s*\d+", q) for q in qualifiers):
                qualifiers.append("binding=0")
            return f"layout({', '.join(qualifiers)}) uniform writeonly image2D {match[2]};"

        source = rewrite(source, r"(?:layout\s*\(([^)]*)\)\s*)?"
                         r"(?:uniform\s+writeonly|writeonly\s+uniform)\s+image2D\s+(\w+)\s*;", image)
    source, macros = standard_uniforms(source)
    harness = "\n".join(["#version 450", *extensions, ""]) + FRAME + macros
    if stage == "vertex":
        harness += "#define gl_VertexID gl_VertexIndex\n"
    if stage == "compute":
        images = re.findall(r"\buniform\s+writeonly\s+image2D\s+([a-z_]\w*)\s*;",
                            COMMENTS.sub(blank, source))
        if len(images) == 1:
            harness += f"#define {images[0]} ImportedImage\n"
    if stage != "fragment":
        return stage, harness + source

    code = COMMENTS.sub(blank, source)
    has_main = re.search(r"\bvoid\s+main\s*\(", code)
    if mode == "shadertoy":
        if has_main or not re.search(r"\bvoid\s+mainImage\s*\(", code):
            raise ValueError("Shadertoy input must define mainImage and leave main to the importer")
        if re.search(r"\biChannel[0-3]\b", code):
            raise ValueError("Shadertoy channel inputs need external texture, audio or buffer assets")
        harness += "layout(location=0) out vec4 import_color;\n"
        return stage, harness + source + """
void main() {
    vec2 pixel = vec2(gl_FragCoord.x, float(import_frame.size.y) - gl_FragCoord.y);
    mainImage(import_color, pixel);
}
"""

    if has_main:
        source = rewrite(source, r"^([ \t]*)(out\s+vec4\s+\w+\s*;)",
                         lambda m: f"{m[1]}layout(location=0) {m[2]}", re.M)
        source = rewrite(source, r"^([ \t]*)(?:in|varying)\s+(vec[234]\s+\w+\s*;)",
                         lambda m: f"{m[1]}layout(location=0) in {m[2]}", re.M)
        if re.search(r"\bgl_FragColor\b", code):
            harness += "layout(location=0) out vec4 import_color;\n#define gl_FragColor import_color\n"
        return stage, harness + source
    harness += "layout(location=0) out vec4 import_color;\n"
    return stage, harness + source + f"""
void main() {{
    vec2 import_uv = gl_FragCoord.xy / vec2(import_frame.size.xy);
    import_color = {library_output(code)};
}}
"""


def screen_vertex(inputs):
    if not inputs:
        return f"""@vertex fn import_screen(@builtin(vertex_index) vertex: u32) -> @builtin(position) vec4f {{
    return vec4f({SCREEN_POSITION}, 0., 1.);
}}
"""
    values = {"vec2<f32>": "uv", "vec3<f32>": "vec3f(uv, 0.)", "vec4<f32>": "vec4f(uv, 0., 1.)"}
    if len(inputs) != 1 or inputs[0][0] != "0" or inputs[0][2] not in values:
        raise ValueError("fullscreen preview supports one floating-point UV varying at location 0")
    _, interpolation, ty = inputs[0]
    return f"""
struct ImportVertexOutput {{
    @builtin(position) position: vec4f,
    @location(0) {interpolation}uv: {ty},
}}
@vertex fn import_screen(@builtin(vertex_index) vertex: u32) -> ImportVertexOutput {{
    let p = {SCREEN_POSITION};
    let uv = p * vec2f(.5, -.5) + .5;
    return ImportVertexOutput(vec4f(p, 0., 1.), {values[ty]});
}}
"""


def draw(shader, vertex, fragment):
    return f'    draw("{shader}","{vertex}","{fragment}",vertices: 3,cull: none)\n'


def fullscreen(name, wgsl, from_glsl):
    entries = ENTRY.findall(wgsl)
    if len(entries) != 1:
        raise ValueError(f"expected one shader entry point, found {len(entries)}")
    stage, group_size, entry, params, result = entries[0]
    bindings = re.findall(r"@group\((\d+)\)\s*@binding\((\d+)\)\s*var\b([^;]+);", wgsl)
    resources = []
    for group, binding, decl in bindings:
        if from_glsl and (group, binding) == ("0", "0") and re.fullmatch(
            r"<uniform>\s+import_frame\s*:\s*\w+", decl.strip()
        ):
            continue
        resources.append((group, binding, decl.strip()))

    shader = f"{name}.wgsl"
    present_shader = shader
    extra = {}
    target = ""
    dispatch = ""
    reads = "FrameUniform"
    if stage == "compute":
        width, height, depth = map(int, (group_size.split(",") + ["1", "1"])[:3])
        if len(resources) > 1 or depth != 1:
            raise ValueError("compute preview supports a 2D dispatch and at most one storage image")
        if resources:
            group, _, decl = resources[0]
            image = re.fullmatch(r"(\w+)\s*:\s*texture_storage_2d<rgba(16|32)float,\s*write>", decl)
            if group == "0" or not image or not re.fullmatch(r"[A-Z][A-Za-z0-9_]*", image[1]):
                raise ValueError("compute output must be an rgba16f/rgba32f write-only 2D image with an uppercase Loft name outside group 0")
            output, bits = image.groups()
            x, y = max(1, 256 // width), max(1, 256 // height)
            target = f"target {output}: rgba{bits}f {x * width}x{y * height}\n"
            dispatch = (f"  pass import_compute reads [FrameUniform] writes [{output}] {{\n"
                        f'    dispatch("{shader}","{entry}",[{x},{y},1])\n  }}\n')
            reads += f",{output}"
            present_shader = f"{name}_preview.wgsl"
            extra[present_shader] = PREVIEW_FRAME + screen_vertex([]) + f"""
@group(1) @binding(0) var {output}: texture_2d<f32>;
@fragment fn import_preview(@builtin(position) pixel: vec4f) -> @location(0) vec4f {{
    let extent = vec2f(textureDimensions({output}));
    let uv = pixel.xy / vec2f(import_frame.size.xy);
    return textureLoad({output}, vec2i(clamp(uv * extent, vec2f(0.), extent - 1.)), 0);
}}
"""
        else:
            dispatch = (f"  pass import_compute reads [FrameUniform] {{\n"
                        f'    dispatch("{shader}","{entry}",[1,1,1])\n  }}\n')
            wgsl += CLEAR + screen_vertex([])
        vertex, fragment = "import_screen", "import_preview"
    elif resources:
        raise ValueError(f"preview cannot supply external shader resources: {', '.join(d for _, _, d in resources)}")
    elif stage == "vertex":
        if LOCATION.search(params):
            raise ValueError("vertex preview requires a vertex-index shader without mesh inputs")
        wgsl += CLEAR
        vertex, fragment = entry, "import_preview"
    else:
        # Naga flattens GLSL/SPIR-V entry inputs and may wrap outputs in a struct.
        if re.fullmatch(r"\w+\s*", result):
            declaration = re.search(rf"\bstruct\s+{result.strip()}\s*\{{([^}}]*)\}}", wgsl)
            if declaration:
                result = declaration[1]
        outputs = LOCATION.findall(result)
        if len(outputs) != 1 or outputs[0][0] != "0" or outputs[0][2] != "vec4<f32>" or "@builtin(frag_depth)" in result:
            raise ValueError("fullscreen preview requires a vec4 color at location 0 and no depth output")
        wgsl += screen_vertex(LOCATION.findall(params))
        vertex, fragment = "import_screen", entry
    schedule = (f"{target}pub schedule {name}_pass(output = Swapchain) {{\n{dispatch}"
                f"  pass import_present reads [{reads}] writes [output] {{\n"
                f"{draw(present_shader, vertex, fragment)}  }}\n}}\n")
    smoke = f"use self::{name}::{{{name}_pass}}\n\nschedule Main {{ {name}_pass() }}\n"
    return {f"{name}.loft": schedule, shader: wgsl, f"{name}_smoke.loft": smoke, **extra}


def unity_files(name, source):
    wgsl = ShaderGraph(source).wgsl(name)
    module = f"""use stdlib::materials::micro_surface::{{MicroSurface}}

pub fn {name}_surface(p: v3, n: v3, control: f, pitch: f) -> MicroSurface =
  wgsl(p: v3, n: v3, control: f, pitch: f) -> MicroSurface {{
    return {name}_surface(p,n,control,pitch);
  }}
"""
    files = {f"{name}.loft": module, f"{name}.wgsl": wgsl}
    for studio in ("micro_studio", "lighting_study"):
        files[f"{name}_{studio}_smoke.loft"] = f"""use stdlib::engines::{studio}::{{{studio}}}
use self::{name}::{{{name}_surface}}

fn import_treatment() -> f {{ 0.8 }}
schedule Main {{
  {studio}({name}_surface,import_treatment,"{name}.wgsl")
}}
"""
    return files


def import_shader(path, out, mode, name):
    if mode == "auto":
        mode = {".spv": "spv", ".shadergraph": "unity-graph"}.get(path.suffix.lower(), "auto")
    source = None if mode == "spv" else path.read_text(encoding="utf-8-sig")
    if mode == "auto":
        mode = "shadertoy" if re.search(r"\bvoid\s+mainImage\s*\(", COMMENTS.sub(blank, source)) else "glsl"
    naga = tool("naga")
    loft = tool("loft")
    out.parent.mkdir(parents=True, exist_ok=True)
    # Validate a complete set of sibling files before publishing any of them.
    with tempfile.TemporaryDirectory(prefix=".shader-import-", dir=out.parent) as directory:
        work = Path(directory)
        translated = work / "translated.wgsl"
        if mode == "unity-graph":
            files = unity_files(name, source)
            materials = ROOT / "stdlib/materials"
            translated.write_text("\n".join((materials / f"{module}.wgsl").read_text()
                                            for module in ("dfg_lut", "openpbr", "micro_surface"))
                                  + files[f"{name}.wgsl"])
            run(naga, translated)
        else:
            if mode == "spv":
                run(naga, "--input-kind", "spv", path, translated)
            else:
                stage, glsl = glsl_input(path, source, mode)
                glsl_path = work / "input.glsl"
                glsl_path.write_text(glsl)
                run(naga, "--input-kind", "glsl", "--shader-stage", NAGA_STAGE[stage], glsl_path, translated)
            files = fullscreen(name, translated.read_text(), mode != "spv")
        for filename, contents in files.items():
            (work / filename).write_text(contents)
        if mode != "unity-graph":
            for filename in files:
                if filename.endswith(".wgsl"):
                    run(naga, work / filename)
        for filename in files:
            if filename.endswith("_smoke.loft"):
                run(loft, "check", "--offline", work / filename)
        out.mkdir(parents=True, exist_ok=True)
        for filename in files:
            (work / filename).replace(out / filename)
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--mode", choices=MODES, default="auto")
    parser.add_argument("--name", help="Loft module name (lowercase identifier)")
    args = parser.parse_args()
    name = args.name or re.sub(r"[^a-z0-9_]+", "_", args.input.stem.lower()).strip("_")
    if args.name is None and not re.match(r"[a-z]", name):
        name = f"shader_{name}"
    if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        parser.error("--name must be a lowercase Loft identifier")
    try:
        files = import_shader(args.input.resolve(), args.out_dir.resolve(), args.mode, name)
    except (OSError, ValueError, TypeError, KeyError, RecursionError) as error:
        parser.exit(1, f"shader import: {error}\n")
    for filename in files:
        print(args.out_dir / filename)


if __name__ == "__main__":
    main()
