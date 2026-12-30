#!/usr/bin/env python3
"""Render an exact pixel-locked 3x3 9-view Loft clay turnaround anchor grid.

Produces a borderless 1536x1536 (3x3 tiles of 512x512) multi-angle reference grid
matching Loft's exact `plens_camera_at` projection across all 9 canonical angles:
  Row 0: (-90, 0) Left Profile | (-45, 0) Left 3/4  | (0, 0) Front
  Row 1: (+45, 0) Right 3/4    | (+90, 0) Right Prof| (0, +25) High
  Row 2: (0, -25) Low Nostril  | (-30, 0) Held-out L| (+30, 0) Held-out R

Passing this exact 3x3 grid into Nano Banana or Codex `$imagegen` locks ALL 9 angles
into a single geometrically & identity-consistent multi-view turnaround pass!
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import List, Tuple

import numpy as np
from PIL import Image

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_capture import (  # noqa: E402
    DEFAULT_LIGHT_ANCHOR_MM,
    DEFAULT_PIVOT_MM,
    build_portrait_camera,
    make_studio_rig,
)
from photoskin_clay_fit import ClayLightParams, rasterize_clay_view  # noqa: E402
from run_photoskin_lurtz import _make_lurtz_camera, _make_lurtz_clay_rig, load_lurtz_cage  # noqa: E402
from run_photoskin_s0 import load_s0_mesh_bundle  # noqa: E402

NINE_GRID_VIEWS: Tuple[Tuple[str, float, float, bool], ...] = (
    ("prof_left", -90.0, 0.0, False),
    ("34_left", -45.0, 0.0, False),
    ("front", 0.0, 0.0, False),
    ("34_right", 45.0, 0.0, False),
    ("prof_right", 90.0, 0.0, False),
    ("high_25", 0.0, 25.0, False),
    ("low_m25", 0.0, -25.0, False),
    ("held_m30", -30.0, 0.0, True),
    ("held_p30", 30.0, 0.0, True),
)


def _linear_to_srgb_u8(lum: np.ndarray, mask: np.ndarray, bg: float = 0.44) -> np.ndarray:
    lin = np.where(mask, np.clip(lum, 0.0, 1.0), bg)
    srgb = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.power(np.clip(lin, 1e-8, 1.0), 1.0 / 2.4) - 0.055)
    u8 = np.clip(np.rint(srgb * 255.0), 0, 255).astype(np.uint8)
    return np.repeat(u8[..., None], 3, axis=-1)


def render_9view_grid(subject: str, asset_root: Path, out_path: Path, tile_size: int = 512) -> None:
    if subject == "lurtz":
        cage = load_lurtz_cage(asset_root / "out/lurtz_hero/tables")
        verts, tris = cage["pos"], cage["tris"]
        rig = _make_lurtz_clay_rig()
        lp = ClayLightParams(key_only=False, use_area_key=False, albedo=0.48)
        def _cam(name: str, yaw: float, el: float):
            if abs(el) < 1e-3:
                return _make_lurtz_camera(name, yaw, width=tile_size, height=tile_size)
            return build_portrait_camera(name, 0, yaw, el, target_mm=(0.0, 264.0, 60.0), dist_mm=1260.0, width=tile_size, height=tile_size, focal_mm=85.0)
    else:
        s_idx = int(subject.lstrip("s"))
        bundle = load_s0_mesh_bundle(asset_root, subject_index=s_idx)
        verts = bundle.mesh.refined_rest
        tris = bundle.mesh.refined_triangles
        rig = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=1)
        lp = ClayLightParams(key_only=True, use_area_key=True, albedo=0.50)
        def _cam(name: str, yaw: float, el: float):
            return build_portrait_camera(name, 0, yaw, el, target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=tile_size, height=tile_size)

    grid = np.zeros((3 * tile_size, 3 * tile_size, 3), dtype=np.uint8)
    meta: List[dict] = []
    for idx, (vname, yaw, el, held) in enumerate(NINE_GRID_VIEWS):
        r, c = divmod(idx, 3)
        cam = _cam(vname, yaw, el)
        rv = rasterize_clay_view(verts, tris, cam, rig, light_params=lp)
        tile = _linear_to_srgb_u8(rv.image, rv.mask)
        grid[r * tile_size : (r + 1) * tile_size, c * tile_size : (c + 1) * tile_size] = tile
        meta.append({"index": idx, "row": r, "col": c, "name": vname, "yaw_deg": yaw, "elevation_deg": el, "held_out": held})

    out_path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(grid).save(out_path)
    out_path.with_suffix(".json").write_text(json.dumps({"subject": subject, "tile_size": tile_size, "views": meta}, indent=2) + "\n")
    print(f"Saved 3x3 anchor grid: {out_path} ({grid.shape[1]}x{grid.shape[0]})")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--subject", required=True, help="s0..s4 or lurtz")
    ap.add_argument("--asset-root", type=Path, default=Path("/Users/nicholasbardy/git/loft"))
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--tile-size", type=int, default=512)
    args = ap.parse_args()
    render_9view_grid(args.subject, args.asset_root, args.out, tile_size=args.tile_size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
