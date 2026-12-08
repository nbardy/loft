#!/usr/bin/env python3
"""4-panel woodblock turnaround of the 1-to-1 fiddler (`fiddler_grids.py`) + landmark metrics.

    uv run --with numpy --with pillow python3 scenes/reefback_1to1/render_fiddler.py OUT_DIR

Writes OUT_DIR/renders/fiddler_1to1.webp (2x2: front hero, 3/4 hero, back architecture, wind-up) and
OUT_DIR/metrics.json (strand census, triangle counts, timings, landmark heights against the theory's predictions).
"""

from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fiddler_grids import CENSUS, NAMES, build_fiddler_grids, footprint_lead  # noqa: E402
from wb_raster import render_woodblock  # noqa: E402  (fiddler_grids put scenes/reefback_lineup on the path)

W, H = 800, 540
# Cameras. Panel 1 is the lineup's `lowFront` pulled back 4 so the raised banner's tip (y ~10.7) stays in frame.
PANELS = [
    {"label": "front hero (lineup lowFront, pulled back)", "eye": (34.0, 4.0, 0.0), "target": (0.0, 4.6, 0.0), "fov": 0.45, "pose": {}},
    {"label": "3/4 hero (02_slam side)", "eye": (24.0, 7.0, 17.0), "target": (1.0, 4.2, 1.5), "fov": 0.55, "pose": {"t": 0.8}},
    {"label": "back: rock, lighthouse, gallery, lantern, gulls", "eye": (-15.0, 13.0, -11.0), "target": (-2.2, 6.0, -1.2), "fov": 0.6, "pose": {"t": 2.1}, "own_audience": True},
    {"label": "Claw Crush wind-up: cocked, dactyl wide", "eye": (27.0, 9.0, 13.0), "target": (1.0, 4.5, 2.0), "fov": 0.62,
     "pose": {"t": 3.4, "slam": 0.6, "claw_open": 1.0}},
]


def landmarks(grids) -> dict:
    by = {g.name: g for g in grids}
    top = lambda n: float(by[n].pos[..., 1].max())  # noqa: E731
    centre = lambda n: by[n].pos.reshape(-1, 3).mean(axis=0)  # noqa: E731
    return {
        "claw_tip_y": top("crusherPalm"), "lantern_top_y": top("lantern"), "tower_top_y": top("lighthouse"),
        "eyeR_centre_y": float(centre("eyeR")[1]), "eyeL_centre_y": float(centre("eyeL")[1]),
        "carapace_top_y": top("titan"), "carapace_bottom_y": float(by["titan"].pos[..., 1].min()),
    }


def main(out_dir: Path) -> None:
    (out_dir / "renders").mkdir(parents=True, exist_ok=True)
    tiles, timings, tri_counts = [], [], []
    rest = build_fiddler_grids()
    for pan in PANELS:
        t0 = time.time()
        # The lineup stages each crab with `audience: {kind: "at", eye}`: its eyes play to the camera that films it.
        # The back panel keeps the crab's own audience (the game camera at home), as nobody films it from there.
        aud = None if pan.get("own_audience") else pan["eye"]
        grids = build_fiddler_grids(**pan["pose"], audience=aud)
        t1 = time.time()
        img = render_woodblock(grids, pan["eye"], pan["target"], fov_y=pan["fov"], width=W, height=H,
                               t=pan["pose"].get("t", 0.0), ssaa=2)
        t2 = time.time()
        tile = Image.fromarray(img)
        ImageDraw.Draw(tile).text((10, 8), pan["label"], fill=(20, 18, 24))
        tiles.append(tile)
        timings.append({"panel": pan["label"], "build_s": round(t1 - t0, 3), "render_s": round(t2 - t1, 3)})
        tri_counts.append(int(sum(2 * (g.pos.shape[0] - 1) * (g.pos.shape[1] - 1) for g in grids)))
    sheet = Image.new("RGB", (2 * W, 2 * H))
    for i, tile in enumerate(tiles):
        sheet.paste(tile, ((i % 2) * W, (i // 2) * H))
    dst = out_dir / "renders" / "fiddler_1to1.webp"
    sheet.save(dst, "WEBP", quality=95)

    # Theory, worked before the first render from numbers.ts / fiddler.ts / lighthouse.ts / jitter.ts:
    # claw tip = ride 1.35 + wrist up 1.2 + 8.64 * 0.94 (unit banner `along` y) ~= 10.7
    # lantern top = 1.35 + 1.55 + (6.4 + 1.0) * 0.950 (unit lean y) ~= 9.9;  eye R ~= 2.25 + 4.0 * cos(lean) ~= 6.2
    predicted = {"claw_tip_y": 10.7, "lantern_top_y": 9.9, "eyeR_centre_y": 6.2}
    lm = landmarks(rest)
    metrics = {
        "scene": "reefback_1to1/fiddler", "renderer": "wb_raster.render_woodblock ssaa=2", "panel_px": [W, H],
        "strands": len(rest), "names": NAMES, "census_by_ts_file": CENSUS, "census_total": sum(CENSUS.values()),
        "triangles_per_panel": tri_counts, "timings": timings, "footprint_lead": round(footprint_lead(), 4),
        "landmarks_rest": {k: round(v, 3) for k, v in lm.items()},
        "landmarks_predicted": predicted,
        "landmark_error": {k: round(lm[k] - v, 3) for k, v in predicted.items()},
        "output": str(dst),
    }
    (out_dir / "metrics.json").write_text(json.dumps(metrics, indent=2))
    print(json.dumps(metrics, indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else Path("out/fiddler_1to1"))
