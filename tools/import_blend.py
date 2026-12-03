#!/usr/bin/env python3
"""Export a Blender Principled material with headless Blender and Cycles CPU."""
import argparse
import os
from pathlib import Path
import re
from shutil import copyfile
import subprocess
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET

SCRIPT = Path(__file__).resolve()
DEFAULT_BLENDER = "/opt/homebrew/bin/blender"


def material_surface(bpy, name):
    material = bpy.data.materials.get(name) if name else (
        bpy.context.object.active_material if bpy.context.object else None
    )
    if material is None and name is None:
        candidates = [m for m in bpy.data.materials if m.use_nodes and m.users and not m.is_grease_pencil]
        if len(candidates) == 1:
            material = candidates[0]
    if material is None or not material.use_nodes:
        raise ValueError("select an unambiguous node material with --material NAME")
    tree = material.node_tree
    output = tree.get_output_node("CYCLES")
    links = output.inputs["Surface"].links if output else []
    if not links or links[0].from_node.type != "BSDF_PRINCIPLED":
        raise ValueError("material output must be driven directly by Principled BSDF")
    return material, tree, output, links[0].from_node


SURFACE_INPUTS = {
    "Base Color": ("base_color", "color3"), "Metallic": ("metalness", "float"),
    "Roughness": ("specular_roughness", "float"), "IOR": ("specular_IOR", "float"),
    "Specular IOR Level": ("specular", "float"), "Coat Weight": ("coat", "float"),
    "Coat Roughness": ("coat_roughness", "float"), "Transmission Weight": ("transmission", "float"),
    "Alpha": ("opacity", "color3"), "Normal": ("normal", "vector3"),
    "Emission Color": ("emission_color", "color3"), "Emission Strength": ("emission", "float"),
    "Subsurface Weight": ("subsurface", "float"), "Subsurface Radius": ("subsurface_radius", "color3"),
    "Anisotropic IOR Level": ("specular_anisotropy", "float"),
    "Sheen Weight": ("sheen", "float"), "Sheen Roughness": ("sheen_roughness", "float"),
    "Sheen Tint": ("sheen_color", "color3"),
}
FLOAT_OPERATIONS = {
    "ADD": "add", "SUBTRACT": "subtract", "MULTIPLY": "multiply",
    "MINIMUM": "min", "MAXIMUM": "max",
}


def mtlx_value(value, kind):
    if kind == "float":
        return str(float(value))
    if isinstance(value, (int, float)):
        value = (value,) * 3
    return ", ".join(str(float(x)) for x in value[:3])


def export_mtlx(bpy, material, shader, output, folder):
    """Translate the supported Principled inputs to a typed MaterialX graph."""
    if output.inputs["Displacement"].is_linked:
        raise ValueError("MaterialX displacement needs --mode bake")
    document = ET.Element("materialx", version="1.38")
    surface = ET.SubElement(document, "standard_surface", name="Surface", type="surfaceshader")
    exported = {}
    staged_images = []

    def input_value(parent, name, kind, value=None, node=None):
        attrs = {"name": name, "type": kind}
        if node is not None:
            attrs["nodename"] = node
        elif value is not None:
            attrs["value"] = mtlx_value(value, kind)
        ET.SubElement(parent, "input", attrs)

    def translate(socket, kind):
        node = socket.node
        key = (node.name, socket.name, kind)
        if key in exported:
            return exported[key]
        name = f"Node_{len(exported)}"
        exported[key] = name
        if node.type == "VALUE" or (node.type == "RGB" and kind in {"color3", "vector3"}):
            item = ET.SubElement(document, "constant", name=name, type=kind)
            input_value(item, "value", kind, value=socket.default_value)
        elif node.type == "MATH" and kind == "float" and node.operation in FLOAT_OPERATIONS:
            math_name = f"{name}_math" if node.use_clamp else name
            item = ET.SubElement(document, FLOAT_OPERATIONS[node.operation], name=math_name, type="float")
            feed(item, "in1", "float", node.inputs[0])
            feed(item, "in2", "float", node.inputs[1])
            if node.use_clamp:
                clamp = ET.SubElement(document, "clamp", name=name, type="float")
                input_value(clamp, "in", "float", node=math_name)
        elif node.type == "TEX_IMAGE" and node.image and socket.name == "Color":
            vector = node.inputs["Vector"]
            if vector.is_linked and not (vector.links[0].from_node.type == "TEX_COORD" and
                                         vector.links[0].from_socket.name == "UV"):
                raise ValueError(f"{node.name}: MaterialX image export requires the active UV map")
            if node.projection != "FLAT" or node.interpolation not in {"Linear", "Closest"}:
                raise ValueError(f"{node.name}: unsupported MaterialX image projection or filtering")
            if node.image.source != "FILE":
                raise ValueError(f"{node.name}: MaterialX image export requires a single file image")
            image_path = Path(bpy.path.abspath(node.image.filepath, library=node.image.library))
            if node.image.packed_file:
                filename = f"{name}{image_path.suffix or '.png'}"
                staged_images.append((filename, bytes(node.image.packed_file.data)))
            else:
                if not image_path.is_file():
                    raise ValueError(f"missing image: {image_path}")
                filename = f"{name}_{image_path.name}"
                staged_images.append((filename, image_path))
            item = ET.SubElement(document, "image", name=name, type=kind)
            attrs = {"name": "file", "type": "filename", "value": filename}
            if node.image.colorspace_settings.name == "sRGB":
                attrs["colorspace"] = "srgb_texture"
            ET.SubElement(item, "input", attrs)
            address = {"REPEAT": "periodic", "EXTEND": "clamp", "CLIP": "constant", "MIRROR": "mirror"}
            for axis in ("u", "v"):
                ET.SubElement(item, "input", name=f"{axis}addressmode", type="string", value=address[node.extension])
            ET.SubElement(item, "input", name="filtertype", type="string",
                          value="closest" if node.interpolation == "Closest" else "linear")
        elif node.type == "NORMAL_MAP" and node.space == "TANGENT" and not node.uv_map:
            item = ET.SubElement(document, "normalmap", name=name, type="vector3")
            feed(item, "in", "vector3", node.inputs["Color"])
            feed(item, "scale", "float", node.inputs["Strength"])
        else:
            raise ValueError(f"{node.name} ({node.bl_idname}) is outside the MaterialX export subset; use --mode bake")
        return name

    def feed(parent, name, kind, socket):
        if socket.is_linked:
            input_value(parent, name, kind, node=translate(socket.links[0].from_socket, kind))
        else:
            input_value(parent, name, kind, value=socket.default_value)

    for socket in shader.inputs:
        if socket.is_linked and socket.name not in SURFACE_INPUTS:
            raise ValueError(f"linked {socket.name} requires --mode bake")
    for blender, (mx, kind) in SURFACE_INPUTS.items():
        socket = shader.inputs.get(blender)
        if socket and (blender != "Normal" or socket.is_linked):
            feed(surface, mx, kind, socket)
    item = ET.SubElement(document, "surfacematerial", name="Material", type="material")
    input_value(item, "surfaceshader", "surfaceshader", node="Surface")
    folder.mkdir(parents=True, exist_ok=True)
    for filename, image in staged_images:
        if isinstance(image, Path):
            copyfile(image, folder / filename)
        else:
            (folder / filename).write_bytes(image)
    name = re.sub(r"[^a-zA-Z0-9_-]+", "_", material.name).strip("_") or "material"
    path = folder / f"{name}.mtlx"
    ET.indent(document)
    ET.ElementTree(document).write(path, encoding="utf-8", xml_declaration=True)
    print(path)


def bake_plane(bpy, material, tree, output, shader, folder, res, threads):
    import numpy as np

    folder.mkdir(parents=True, exist_ok=True)
    scene = bpy.data.scenes.new("Loft PBR Bake")
    bpy.context.window.scene = scene
    bpy.ops.mesh.primitive_plane_add(size=1, location=(.5,.5,0))
    plane = bpy.context.object
    plane.data.materials.append(material)
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 8
    scene.render.threads_mode = "FIXED"
    scene.render.threads = threads
    scene.render.bake.use_selected_to_active = False
    scene.render.bake.margin = 0
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.color_depth = "16"

    def bake(name, bake_type, color=False):
        img = bpy.data.images.new(name, width=res, height=res, alpha=False, float_buffer=True)
        target.image = img
        # Bake into float linear, including albedo. PNG saving applies the
        # standard sRGB display transfer only to the color image.
        img.colorspace_settings.name = "Linear Rec.709" if color else "Non-Color"
        try:
            print(f"Baking {name}", flush=True)
            if "FINISHED" not in bpy.ops.object.bake(type=bake_type, normal_space="TANGENT"):
                raise RuntimeError(f"Cycles did not finish baking {name}")
            pixels = np.empty(res*res*4, dtype=np.float32)
            img.pixels.foreach_get(pixels)
            pixels = pixels.reshape(res,res,4)
            # Replace the UV border with a continuous half-period-shifted
            # strip. The same C1 weights preserve registration across maps.
            axis = (np.arange(res)+.5)/res
            t = np.clip(np.minimum(axis,1-axis)/.125,0,1)
            w = (t*t*(3-2*t)).astype(np.float32)
            for dimension, weight in ((1,w[None,:,None]), (0,w[:,None,None])):
                pixels = pixels*weight + np.roll(pixels,res//2,axis=dimension)*(1-weight)
            pixels[...,3] = 1
            if name == "normal_gl":
                n = 2*pixels[...,:3]-1
                pixels[...,:3] = .5+.5*n/np.maximum(1e-8,np.linalg.norm(n,axis=-1,keepdims=True))
            img.pixels.foreach_set(pixels.ravel())
            img.save_render(str(folder/f"{name}.png"), scene=scene)
        finally:
            target.image = None
            bpy.data.images.remove(img)

    normal_link = shader.inputs["Normal"].links
    normal_node = normal_link[0].from_node if normal_link else None
    displacement = output.inputs["Displacement"]
    height = None
    if displacement.is_linked and displacement.links[0].from_node.type == "DISPLACEMENT":
        height = displacement.links[0].from_node.inputs["Height"]
    elif normal_node and normal_node.type == "BUMP":
        height = normal_node.inputs["Height"]
    ao_nodes = [n for n in tree.nodes if n.type == "AMBIENT_OCCLUSION"]
    ao = ao_nodes[0].outputs["AO"] if len(ao_nodes) == 1 else None
    target = tree.nodes.new("ShaderNodeTexImage")
    for node in tree.nodes:
        node.select = node == target
    tree.nodes.active = target
    try:
        bake("normal_gl", "NORMAL")
        emission = tree.nodes.new("ShaderNodeEmission")
        tree.links.new(emission.outputs[0], output.inputs["Surface"])
        channels = [
            ("albedo", shader.inputs["Base Color"], (.5,.5,.5,1)),
            ("roughness", shader.inputs["Roughness"], (.5,.5,.5,1)),
            ("metallic", shader.inputs["Metallic"], (0,0,0,1)),
            ("height", height, (.5,.5,.5,1)),
            ("ao", ao, (1,1,1,1)),
        ]
        for name, socket_name, default in (
            ("opacity", "Alpha", 1), ("coat", "Coat Weight", 0),
            ("thickness", "Transmission Weight", 0),
        ):
            socket = shader.inputs[socket_name]
            if socket.is_linked or socket.default_value != default:
                channels.append((name, socket, (default,)*3+(1,)))
        for name, source, default in channels:
            color = emission.inputs["Color"]
            for link in list(color.links):
                tree.links.remove(link)
            value = source.default_value if source is not None and not source.is_output else default
            color.default_value = (value,)*3+(1,) if isinstance(value, (int,float)) else value
            if source is not None:
                if source.is_output:
                    tree.links.new(source,color)
                elif source.is_linked:
                    tree.links.new(source.links[0].from_socket,color)
            tree.nodes.active = target
            bake(name, "EMIT", color=name == "albedo")
    finally:
        tree.nodes.remove(target)


def worker(argv):
    import bpy
    mode, folder, name, res, threads = argv
    material, tree, output, shader = material_surface(bpy, name or None)
    if mode == "mtlx":
        export_mtlx(bpy, material, shader, output, Path(folder))
    else:
        bake_plane(bpy, material, tree, output, shader, Path(folder), int(res), int(threads))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--material")
    parser.add_argument("--mode", choices=("auto","mtlx","bake"), default="auto")
    parser.add_argument("--res", type=int, default=512)
    parser.add_argument("--blender", default=os.environ.get("LOFT_BLENDER", DEFAULT_BLENDER))
    parser.add_argument("--threads", type=int, default=min(4,os.cpu_count() or 1))
    parser.add_argument("--name")
    parser.add_argument("--tile-mm", type=float, default=500)
    parser.add_argument("--height-mm", type=float, default=12)
    parser.add_argument("--thickness-mm", type=float, default=0)
    parser.add_argument("--untile", action=argparse.BooleanOptionalAction, default=True)
    args = parser.parse_args()
    if not args.input.is_file() or args.input.suffix.lower() != ".blend":
        parser.error("input must be an existing .blend")
    if not 16 <= args.res <= 2048 or args.res & (args.res-1) or args.threads < 1:
        parser.error("--res must be a power of two from 16 to 2048 and --threads must be positive")
    mode = "mtlx" if args.mode == "mtlx" else "bake"
    out = args.out_dir.resolve()
    with TemporaryDirectory(prefix="loft-blend-") as tmp:
        maps = Path(tmp) / "maps"
        command = [args.blender,"--background","--disable-autoexec",str(args.input.resolve()),
                   "--threads",str(args.threads),"--python-exit-code","1","--python",str(SCRIPT),
                   "--",mode,str(out if mode == "mtlx" else maps),args.material or "",str(args.res),str(args.threads)]
        try:
            subprocess.run(command, check=True)
            if mode == "bake":
                name = args.name or re.sub(r"[^A-Za-z0-9_-]+","_",args.input.stem).strip("_-") or "material"
                subprocess.run(["uv","run","--no-project","--with","pillow","--with","numpy","python",
                                str(SCRIPT.with_name("import_pbr_pack.py")),str(maps),"--out-dir",str(out),
                                "--name",name,"--tile-mm",str(args.tile_mm),"--height-mm",str(args.height_mm),
                                "--thickness-mm",str(args.thickness_mm),"--normal-convention","gl",
                                "--max-res",str(args.res),*(["--untile"] if args.untile else [])], check=True)
                dest = out / "maps"
                dest.mkdir(exist_ok=True)
                for path in maps.iterdir():
                    copyfile(path,dest/path.name)
        except (OSError,subprocess.CalledProcessError) as e:
            parser.exit(1, f"Blender import failed: {e}\n")


if __name__ == "__main__":
    if "--" in sys.argv and "bpy" in sys.modules:
        worker(sys.argv[sys.argv.index("--")+1:])
    else:
        main()
