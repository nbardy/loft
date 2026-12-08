#!/usr/bin/env python3
"""4-panel woodblock turnaround of the 1-to-1 mask crab (scenes/reefback_1to1/mask_grids.py) via wb_raster.

uv run --with numpy --with pillow python3 scenes/reefback_1to1/render_mask.py OUT_DIR
Writes OUT_DIR/renders/mask_1to1.webp (2x2), one webp per panel, and OUT_DIR/metrics.json.
"""

from __future__ import annotations

import json
import os
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "reefback_lineup"))
from mask_grids import build_mask_grids  # noqa: E402
from wb_raster import render_woodblock  # noqa: E402

W, H = 800, 540
# (name, eye, target, fov_y, pose kwargs, engraving). Cameras sit on the crab's +x side (it faces the camera, the
# SUNSET sun disc behind it at -x, as in 01_wide_V).
PANELS = [
    # 1. Front hero, the 01_wide_V camera: low over the water, square on the mask.
    ("front", (40.0, 5.0, 2.0), (0.0, 2.4, 0.0), 0.52, {}, False),
    # 2. Three-quarter hero from the crab's right (the game camera's side, where the crusher stands).
    ("three_quarter", (26.0, 11.0, 24.0), (0.5, 2.6, 0.5), 0.6, {"t": 0.8}, False),
    # 3. The back's architecture: the keep and its two pines from behind and above the crab's left shoulder.
    ("keep_closeup", (-11.0, 13.0, -13.0), (-0.7, 5.2, 0.0), 0.62, {"t": 1.6}, False),
    # 4. The glare before the slam (a mie with the nirami): crusher up, gaping, eyes crossed, jaw dropped; engraved.
    ("furious_glare", (30.0, 6.5, 12.0), (1.0, 3.6, 1.5), 0.62, {"claw_raise": 0.75, "claw_open": 1.0, "lean": -0.06, "t": 2.4}, True),
]


def main(out_dir: str) -> None:
    os.makedirs(os.path.join(out_dir, "renders"), exist_ok=True)
    tiles, metrics = [], {"panels": []}
    for name, eye, target, fov, pose, engraving in PANELS:
        t0 = time.time()
        grids = build_mask_grids(audience=eye, **pose)
        t1 = time.time()
        img = render_woodblock(grids, eye=eye, target=target, fov_y=fov, width=W, height=H, t=pose.get("t", 0.0), engraving=engraving, ssaa=2)
        t2 = time.time()
        Image.fromarray(img).save(os.path.join(out_dir, "renders", f"mask_{name}.webp"), quality=95)
        tiles.append((name, img))
        tris = sum((g.pos.shape[0] - 1) * (g.pos.shape[1] - 1) * 2 for g in grids)
        lo = np.min([g.pos.reshape(-1, 3).min(0) for g in grids], axis=0)
        hi = np.max([g.pos.reshape(-1, 3).max(0) for g in grids], axis=0)
        metrics["panels"].append({"name": name, "eye": eye, "target": target, "fov_y": fov, "pose": pose, "engraving": engraving,
                                  "grids": len(grids), "triangles": tris, "build_s": round(t1 - t0, 3), "render_s": round(t2 - t1, 3),
                                  "bbox_min": [round(float(x), 3) for x in lo], "bbox_max": [round(float(x), 3) for x in hi]})
        print(f"{name}: {len(grids)} grids, {tris} tris, build {t1 - t0:.2f}s, render {t2 - t1:.2f}s", flush=True)
    sheet = Image.new("RGB", (W * 2, H * 2))
    draw = ImageDraw.Draw(sheet)
    for k, (name, img) in enumerate(tiles):
        x, y = (k % 2) * W, (k // 2) * H
        sheet.paste(Image.fromarray(img), (x, y))
        draw.text((x + 10, y + 8), f"{k + 1}. {name}", fill=(20, 18, 22))
    sheet.save(os.path.join(out_dir, "renders", "mask_1to1.webp"), quality=95)
    with open(os.path.join(out_dir, "metrics.json"), "w") as f:
        json.dump(metrics, f, indent=2)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out"))
