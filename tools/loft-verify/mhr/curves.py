"""Replace one complete group with evaluated Blender or Alembic rest curves."""

import argparse
import itertools
from pathlib import Path

import bpy
import numpy as np
from groom import GROUPS
from mathutils.bvhtree import BVHTree


def load(path, name):
    if path.suffix.lower() == ".abc":
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.wm.alembic_import(filepath=str(path.resolve()), as_background_job=False)
    elif path.suffix.lower() == ".blend":
        bpy.ops.wm.open_mainfile(filepath=str(path.resolve()), use_scripts=False)
    else:
        raise ValueError("Expected .blend or .abc")
    scene = bpy.context.scene
    if name not in scene.objects:
        raise ValueError(
            f"Missing {name!r}. Objects in source: {list(scene.objects.keys())}"
        )
    return scene.objects[name].evaluated_get(bpy.context.evaluated_depsgraph_get())


def read_curves(data, use_radius):
    pts = np.empty((len(data.points), 4))
    pts[:, :3] = [p.position[:] for p in data.points]
    if use_radius:
        if "radius" not in data.attributes:
            raise ValueError(
                "Missing radius. Set --diameter-mm or author the radius attribute."
            )
        pts[:, 3] = [p.radius for p in data.points]
    else:
        pts[:, 3] = 0
    offsets = [x.value for x in data.curve_offset_data]
    return [pts[a:b] for a, b in itertools.pairwise(offsets)]


def read_splines(data, use_radius):
    result = []
    for spline in data.splines:
        if spline.type == "BEZIER" or spline.use_cyclic_u:
            raise ValueError(
                "Resample closed or Bezier splines to open polylines first"
            )
        result.append(np.array([(*p.co[:3], p.radius) for p in spline.points]))
    return result


def bind(points, bvh, triangles, diameter):
    if len(points) < 2 or not np.isfinite(points).all():
        raise ValueError("A hair needs two or more finite points")
    pos, _, face, gap = bvh.find_nearest(points[0, :3], 0.3)
    if pos is None:
        raise ValueError(
            f"Root {points[0, :3]} further than 3 mm from skin. Check units and pose."
        )
    a, b, c = triangles[face]
    e = np.stack([b - a, c - a])
    uv = np.linalg.solve(e @ e.T, e @ (np.asarray(pos) - a))
    uv = np.clip(uv, 0, 1)
    uv /= max(1, uv.sum())
    curve = np.empty((8, 4), dtype="<f4")
    curve[0] = face, uv[0], uv[1], 0
    arc = np.r_[0, np.linalg.norm(np.diff(points[:, :3], axis=0), axis=1).cumsum()]
    if np.any(np.diff(arc) <= 0):
        raise ValueError("Collapse repeated points before importing")
    t = np.linspace(0, 1, 8)[1:]
    for i in range(3):
        # Translate the whole fiber onto the binding, preserving its shape.
        curve[1:, i] = np.interp(t * arc[-1], arc, points[:, i] - points[0, i])
    if diameter is None:
        if points[0, 3] <= 0 or np.any(points[:, 3] < 0):
            raise ValueError("Invalid radius profile")
        curve[1:, 3] = 2 * np.interp(t * arc[-1], arc, points[:, 3])
    else:
        curve[1:, 3] = diameter * (1 - 0.87 * t**2)
    return curve, gap


def replace(args):
    group = 1 + [f.__name__ for f, _, _ in GROUPS].index(args.group)
    table = np.fromfile(args.tables / "Groom.bin", "<f4").reshape(48000, 8, 4)
    target = np.flatnonzero(table[:, 0, 3] == group)
    if len(target) != GROUPS[group - 1][1]:
        raise ValueError("Group size differs from Bram's table")
    obj = load(args.source, args.object)
    readers = {"CURVES": read_curves, "CURVE": read_splines}
    if obj.type not in readers:
        raise ValueError(f"Expected CURVES or CURVE, got {obj.type}")
    hairs = readers[obj.type](obj.data, args.radius)
    if len(hairs) < len(target):
        raise ValueError(
            f"Need at least {len(target)} evaluated strands, got {len(hairs)}"
        )
    # Blender world +Z up, -Y forward. Radius needs a uniform object scale.
    m = np.asarray(obj.matrix_world)[[0, 2, 1]].copy()
    m[2] *= -1
    m *= args.cm_per_unit
    scale = np.linalg.norm(m[:, 0])
    if args.radius and not np.allclose(
        m[:, :3].T @ m[:, :3], np.eye(3) * scale**2, atol=1e-4
    ):
        raise ValueError("Apply non-uniform scaling before exporting fiber radii")
    rest = (
        np.fromfile(args.tables / "Rest.bin", "<f4")
        .reshape(-1, 24)[:, :3]
        .astype(float)
    )
    faces = np.fromfile(args.tables / "Faces.bin", "<f4").astype(int).reshape(-1, 3)
    triangles = rest[faces]
    bvh = BVHTree.FromPolygons(rest.tolist(), faces.tolist(), all_triangles=True)
    diameter = None if args.radius else args.diameter_mm * 0.1
    max_gap = 0
    selected = np.random.default_rng(413).choice(len(hairs), len(target), replace=False)
    for row, i in zip(target, selected):
        points = hairs[i]
        points[:, :3] = points[:, :3] @ m[:, :3].T + m[:, 3]
        points[:, 3] *= scale
        table[row], gap = bind(points, bvh, triangles, diameter)
        table[row, 0, 3] = group
        max_gap = max(max_gap, gap)
    if not np.isfinite(table).all():
        raise ValueError("Nonfinite data after conversion")
    with args.out.open("xb") as f:
        table.tofile(f)
    print(f"{len(target)} {args.group} strands, maximum bind gap {max_gap * 10:.4f} mm")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("tables", type=Path)
    p.add_argument("source", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--object", required=True)
    p.add_argument("--group", required=True, choices=[f.__name__ for f, _, _ in GROUPS])
    p.add_argument("--cm-per-unit", type=float, required=True)
    width = p.add_mutually_exclusive_group(required=True)
    width.add_argument("--radius", action="store_true")
    width.add_argument("--diameter-mm", type=float)
    args = p.parse_args()
    if not np.isfinite(args.cm_per_unit) or args.cm_per_unit <= 0:
        p.error("Expected a positive length scale")
    if not args.radius and not 0 < args.diameter_mm < 1:
        p.error("Expected a positive submillimeter diameter")
    replace(args)


if __name__ == "__main__":
    main()
