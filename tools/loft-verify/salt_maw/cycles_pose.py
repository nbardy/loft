# /// script
# requires-python = ">=3.11,<3.12"
# dependencies = ["bpy==5.0.1"]
# ///
"""Reconstruct a frozen Salt Maw pose with an editable Cycles light rig.

Inputs are Shell, BedCut and ViewFrame from negative.py --pose. Homogeneous
materials isolate actual geometry, form shadows and bounced light.
Use --skin for the Loft material atlas with a Principled wet coating.
No air, loose grains, Loft surface nodes, shutter blur or film stock.
"""

import argparse
import json
import math
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path)
parser.add_argument("k", type=int)
parser.add_argument("--samples", type=int, default=24)
parser.add_argument("--width", type=int, default=1280)
choice = parser.add_mutually_exclusive_group()
choice.add_argument("--neutral", action="store_true")
choice.add_argument("--skin", action="store_true", help="Pack the unlit maps exported by negative.py --skin")
parser.add_argument("--rake", action="store_true")
parser.add_argument("--save-blend", action="store_true", help="Also save an editable posed scene")
arg = parser.parse_args()
src = arg.source.resolve()
stamp = f"cycles-{arg.k}" + ("-skin" if arg.skin else "") + ("-neutral" if arg.neutral else "") + ("-rake" if arg.rake else "")
plan = json.loads((src / "plan.json").read_text())
at = arg.k
if at < 0 or arg.width % 2 or arg.width < 2 or arg.samples < 1:
    parser.error("Use a nonnegative frame index, positive samples and an even width")
for shot in plan["shots"]:
    if at < shot["frames"]:
        live = plan["live"] | shot["lens"]
        break
    at -= shot["frames"]
else:
    parser.error("Frame beyond end of film")
cut_path = src / f"BedCut-{arg.k}.bin"
if not cut_path.is_file() or cut_path.stat().st_size != 257 * 193 * 4:
    parser.error(
        f"Missing or incomplete {cut_path}. Re-export frame {arg.k} with "
        f'negative.py "{src / "plan.json"}" "{src}" --pose {arg.k}'
    )
bed_cut = np.fromfile(cut_path, dtype="<f4")
if not np.isfinite(bed_cut).all():
    parser.error(f"Non-finite bank clearance in {cut_path}")
nodes = np.fromfile(src / f"Shell-{arg.k}.bin", dtype="<f4").reshape(220826, 8)
view = np.fromfile(src / f"ViewFrame-{arg.k}.bin", dtype="<f4").reshape(6, 4)
assert np.isfinite(nodes[:200322]).all() and np.isfinite(view).all()
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.render.threads_mode = "FIXED"
scene.render.threads = 2
scene.cycles.device = "CPU"
scene.cycles.samples = arg.samples
scene.cycles.seed = 19
scene.cycles.use_adaptive_sampling = False
scene.cycles.max_bounces = 6
scene.cycles.diffuse_bounces = 4
scene.cycles.glossy_bounces = 3
scene.cycles.use_denoising = True
scene.render.resolution_percentage = 100
scene.render.resolution_x = arg.width
scene.render.resolution_y = arg.width // 2
scene.view_settings.view_transform = "AgX"
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"
scene.render.image_settings.color_depth = "16"
scene.render.filepath = str(src / (stamp + ".png"))
scene.world = bpy.data.worlds.new("Open dome")
scene.world.use_nodes = True
sky = scene.world.node_tree.nodes.get("Background")
sky.inputs["Color"].default_value = (0.17, 0.20, 0.255, 1)
sky.inputs["Strength"].default_value = 1.0


def mount(obj):
    ob = bpy.data.objects.new(obj.name, obj)
    scene.collection.objects.link(ob)
    return ob


cam = bpy.data.cameras.new("Loft perspective")
cam.sensor_fit = "VERTICAL"
cam.sensor_height = 24.0
f = float(view[1, 3])
cam.lens = 24.0 * f
cam.clip_start = 0.01
cam.clip_end = 1800.0
origin = (
    view[0, :3] + view[3, :3] * view[0, 3] * f + view[4, 0] * view[1, :3] + view[4, 1] * view[2, :3]
)
shift = view[5, :2] - view[4, :2] * f / view[4, 2]
cam.shift_x, cam.shift_y = map(float, shift)
ob = mount(cam)
basis = Matrix(view[1:4, :3].T)
assert abs(basis.determinant() - 1) < 0.001
ob.matrix_world = Matrix.Translation(Vector(origin)) @ basis.to_4x4()
scene.camera = ob
sun = bpy.data.lights.new("Daylight", "SUN")
a = live["sun"] if not arg.rake else -0.56
h = live["altitude"] if not arg.rake else 0.225
sun.angle = 2 * live["sun_disc"]
sun.energy = math.pi * 2.97
sun.color = (1, 2.23 / 2.97, 1.51 / 2.97)
direction = Vector((math.cos(a) * math.cos(h), math.sin(h), -math.sin(a) * math.cos(h)))
mount(sun).rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()


def matter(name, albedo, r, sss=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    node = mat.node_tree.nodes.get("Principled BSDF")
    node.inputs["Base Color"].default_value = (*albedo, 1.0)
    node.inputs["Roughness"].default_value = r
    if sss > 0:
        # The mantle is a single rolled sheet, open at the end of the throat.
        node.subsurface_method = "BURLEY"
        node.inputs["Subsurface Weight"].default_value = sss
        node.inputs["Subsurface Radius"].default_value = (1.0, 0.42, 0.22)
        node.inputs["Subsurface Scale"].default_value = 0.22
    return mat


hide = matter("Dry keratin", (0.185, 0.083, 0.042), 0.64)
lip = matter("Roll", (0.34, 0.095, 0.042), 0.32, 0.24)
lining = matter("Inner return", (0.37, 0.046, 0.032), 0.41, 0.43)
tooth = matter("Dentine", (0.51, 0.31, 0.17), 0.35)
dune = matter("Sand", (0.57, 0.299, 0.132), 0.85)
neutral = matter("Grey card", (0.22, 0.22, 0.22), 0.64)


def read_skin():
    maps = {}
    for name in ("Colour", "Normal", "Surface"):
        path = src / (name + ".png")
        if not path.is_file():
            parser.error(f"Missing {path}. Include --skin when capturing the pose.")
        image = bpy.data.images.load(str(path))
        if tuple(image.size) != (2048, 4096):
            parser.error(f"Invalid chart size for {path}")
        image.colorspace_settings.name = "sRGB" if name == "Colour" else "Non-Color"
        image.pack()
        maps[name] = image
    return maps


def place_skin(material, maps):
    tree = material.node_tree
    link = tree.links.new
    shader = tree.nodes.get("Principled BSDF")
    shader.location = (245, 325)
    tree.nodes.get("Material Output").location = (600, 325)

    def add(kind, at):
        node = tree.nodes.new("ShaderNode" + kind)
        node.location = at
        return node

    uv = add("UVMap", (-1050, 60))
    uv.uv_map = "Mantle"
    sources = {}
    for at, (label, image) in enumerate(maps.items()):
        sample = add("TexImage", (-788, 488 - at * 332))
        sample.image = image
        link(uv.outputs["UV"], sample.inputs["Vector"])
        sources[label] = sample.outputs["Color"]
    link(sources["Colour"], shader.inputs["Base Color"])
    unpack = add("NormalMap", (-308, 132))
    unpack.uv_map = "Mantle"
    link(sources["Normal"], unpack.inputs["Color"])
    link(unpack.outputs["Normal"], shader.inputs["Normal"])
    link(unpack.outputs["Normal"], shader.inputs["Coat Normal"])
    split = add("SeparateColor", (-364, -205))
    link(sources["Surface"], split.inputs["Color"])
    link(split.outputs["Red"], shader.inputs["Roughness"])
    glaze = add("Math", (-125, -255))
    glaze.operation = "MULTIPLY"
    glaze.inputs[1].default_value = 0.28
    link(split.outputs["Green"], glaze.inputs[0])
    link(glaze.outputs[0], shader.inputs["Coat Weight"])
    shader.inputs["Coat IOR"].default_value = 1.34
    shader.inputs["Coat Roughness"].default_value = .24


if arg.skin:
    charts = read_skin()
    for material in (hide, lip, lining):
        place_skin(material, charts)


def clip_bank(vertices, triangles, uv, clearance):
    """Clip each terrain triangle to Loft's linearly interpolated BedCut >= 0."""
    if np.all(clearance >= 0):
        return vertices, triangles, uv
    field = clearance[triangles]
    whole = (field >= 0).all(axis=1)
    crossing = ~whole & (field > 0).any(axis=1)
    points = np.column_stack((vertices, uv)).astype(float)
    edges = {}
    boundary = []
    pieces = []
    for tri in triangles[crossing]:
        polygon = []
        for a, b in zip(tri, (tri[1], tri[2], tri[0])):
            da, db = float(clearance[a]), float(clearance[b])
            if da >= 0:
                polygon.append(a)
            # A vertex exactly on the cut is already part of the polygon.
            # Only strict sign changes need a new point shared by both faces.
            if da * db < 0:
                edge = (min(a, b), max(a, b))
                if edge not in edges:
                    edges[edge] = len(points) + len(boundary)
                    t = da / (da - db)
                    boundary.append(points[a] + t * (points[b] - points[a]))
                polygon.append(edges[edge])
        for i in range(1, len(polygon) - 1):
            pieces.append((polygon[0], polygon[i], polygon[i + 1]))
    faces = triangles[whole]
    if boundary:
        points = np.vstack((points, boundary))
        faces = np.vstack((faces, np.asarray(pieces, dtype="i")))
    # Leave no loose vertices filling the aperture in the editable mesh.
    used, indices = np.unique(faces.ravel(), return_inverse=True)
    points = points[used].astype("f4")
    return points[:, :3], indices.reshape(-1, 3).astype("i"), points[:, 3:]


def grids(name, offset, nx, ny, count, palette, wrapped=False):
    width = nx + 1
    stride = width * (ny + 1)
    vertices = nodes[offset : offset + count * stride, :3].copy()
    face = np.arange(count * stride, dtype="i").reshape(count, ny + 1, width)[:, :-1, :-1].ravel()
    ids = (face % stride) // width
    triangles = (face[:, None] + np.array([[0, width, 1, 1, width, width + 1]], dtype="i")).reshape(
        -1, 3
    )
    local = np.arange(len(vertices), dtype="i") % stride
    uv = np.empty((local.size, 2), dtype="f4")
    uv[:, 0] = (local % width) / nx
    rows = (local // width).astype(float)
    if name == "Valves":
        # Unroll the long outside, half-turn, and inner wall by distance.
        length = 192.0 if live["action"] > 5.5 else 55.0
        pitch = (length + 9.0) / 400.0
        arc = 0.66 * math.pi
        uv[:, 1] = (
            pitch * np.minimum(rows, 400)
            + arc * np.clip((rows - 400.0) / 16.0, 0, 1)
            + 0.16875 * np.maximum(0.0, rows - 416)
        )
        if arg.skin:
            # Same piecewise pitch as studio.wgsl. Keep the original
            # rest UVs for painting and all non-packed materials.
            delta = uv[:, 1] - length + 15.12
            mantle = uv.copy()
            mantle[:, 1] = .453125 + delta / np.where(delta < 0, 393.216, 98.304)
            if mantle.min() < 0 or mantle.max() > 1:
                raise ValueError("Skin outside the packed atlas")
            mantle = mantle[triangles.ravel()]
        uv[:, 1] /= length + 9.0 + arc + 27.0
    else:
        uv[:, 1] = rows / ny
    if name == "Bank":
        vertices, triangles, uv = clip_bank(vertices, triangles, uv, bed_cut)
        if not len(triangles):
            return
    # Keep distinct loop UVs before welding the two ends of a wrapped grid.
    uv = uv[triangles.ravel()]
    if wrapped:
        triangles[triangles % width == nx] -= nx
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(len(vertices))
    mesh.vertices.foreach_set("co", vertices.ravel())
    mesh.loops.add(triangles.size)
    mesh.loops.foreach_set("vertex_index", triangles.ravel())
    mesh.polygons.add(len(triangles))
    mesh.polygons.foreach_set("loop_start", np.arange(0, triangles.size, 3, dtype="i"))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(triangles), dtype="?"))
    for material in palette:
        mesh.materials.append(neutral if arg.neutral and name != "Bank" else material)
    if len(palette) == 3:
        indices = ((ids >= 395).astype("i") + (ids >= 418).astype("i")).repeat(2)
        mesh.polygons.foreach_set("material_index", indices)
    mesh.update(calc_edges=True)
    layer = mesh.uv_layers.new(name="Rest", do_init=False)
    layer.uv.foreach_set("vector", uv.ravel())
    if arg.skin and name == "Valves":
        layer = mesh.uv_layers.new(name="Mantle", do_init=False)
        layer.uv.foreach_set("vector", mantle.ravel())
    mount(mesh)


grids("Valves", 0, 240, 576, 1, [hide, lip, lining], True)
grids("Fangs", 139057, 8, 8, 144, [tooth], True)
grids("Bank", 150721, 256, 192, 1, [dune])
print("Blender", bpy.app.version_string, stamp, scene.cycles.samples, flush=True)
if arg.save_blend:
    # Keep the example portable. Preserve the pose as a still, with a
    # local render directory, without requiring the Loft source files.
    output = scene.render.filepath
    scene.render.filepath = "//renders/"
    scene.name = f"Salt Maw · {arg.k:03}"
    bpy.ops.wm.save_as_mainfile(filepath=str(src / (stamp + ".blend")), compress=True)
    scene.render.filepath = output
bpy.ops.render.render(write_still=True)
(src / (stamp + ".json")).write_text(
    json.dumps(
        dict(
            blender=bpy.app.version_string,
            samples=arg.samples,
            width=arg.width,
            neutral=arg.neutral,
            skin=arg.skin,
            rake=arg.rake,
            lens=cam.lens,
            shift=shift.tolist(),
            sun=list(direction),
        ),
        indent=2,
    )
)
