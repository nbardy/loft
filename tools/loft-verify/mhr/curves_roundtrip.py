"""Export an asymmetric eyebrow fixture and verify coordinate and width conversion."""

import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace

import bpy
import numpy as np
from curves import replace
from groom import roots


def check(source, folder):
    rest = np.fromfile(source / "Rest.bin", "<f4").reshape(-1, 24)[:, :3]
    faces = np.fromfile(source / "Faces.bin", "<f4").astype(int).reshape(-1, 3)
    table = roots(rest, faces).reshape(-1, 8, 4)
    (folder / "Rest.bin").symlink_to(source / "Rest.bin")
    (folder / "Faces.bin").symlink_to(source / "Faces.bin")
    table.tofile(folder / "Groom.bin")
    header = table[table[:, 0, 3] == 4, 0]
    a, b, c = rest[faces[header[:, 0].astype(int)]].transpose(1, 0, 2)
    origin = a + (b - a) * header[:, 1:2] + (c - a) * header[:, 2:3]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    data = bpy.data.hair_curves.new("Brow")
    obj = bpy.data.objects.new("Brow", data)
    bpy.context.scene.collection.objects.link(obj)
    data.add_curves([3] * len(header))
    data.set_types(type="POLY")
    positions = origin[:, None, :] + np.array([0.0, 0.3, 1])[None, :, None] * [
        0.4,
        0.2,
        -0.1,
    ]
    for point, p in zip(data.points, positions.reshape(-1, 3)):
        point.position = p[[0, 2, 1]] * [0.01, -0.01, 0.01]
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "source.blend"))
    bpy.ops.wm.alembic_export(
        filepath=str(folder / "source.abc"),
        start=1,
        end=1,
        init_scene_frame_range=False,
        as_background_job=False,
    )
    for ext in ("blend", "abc"):
        out = folder / f"{ext}.bin"
        replace(
            SimpleNamespace(
                group="eyebrows",
                tables=folder,
                source=folder / f"source.{ext}",
                object="Brow",
                radius=False,
                diameter_mm=0.08,
                cm_per_unit=100,
                out=out,
            )
        )
        got = np.fromfile(out, "<f4").reshape(-1, 8, 4)
        mask = table[:, 0, 3] == 4
        assert np.array_equal(got[~mask], table[~mask])
        assert np.allclose(got[mask, -1, :3], [0.4, 0.2, -0.1], atol=0.0001)
        assert np.allclose(got[mask, -1, 3], 0.008 * 0.13)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as scratch:
        check(Path(sys.argv[1]).resolve(), Path(scratch))
