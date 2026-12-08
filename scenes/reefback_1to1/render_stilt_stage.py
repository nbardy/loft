#!/usr/bin/env python3
"""Render the s5 4-panel woodblock turnaround: Stilt front, Stilt 3/4, the shrine from behind, sloops + foam close-up.

    uv run --with numpy --with pillow python3 scenes/reefback_1to1/render_stilt_stage.py OUT_DIR

Writes OUT_DIR/renders/stilt_stage_1to1.webp (2x2, each panel 800x540 at ssaa 2), OUT_DIR/renders/ref_compare.webp
(our front panel beside 01_wide_V's stilt crop), and OUT_DIR/render_metrics.json.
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
from stilt_stage_grids import build_sailboat_grids, build_stilt_grids, dance_state, single  # noqa: E402
from wb_raster import render_woodblock  # noqa: E402

REFS = "/Users/nicholasbardy/git/loft/out/reefback_original_refs"
W, H = 800, 540


def tri_count(grids):
    return int(sum(2 * (g.pos.shape[0] - 1) * (g.pos.shape[1] - 1) for g in grids))


def boats(t=0.0):
    # The stilt's lane (crab_lineup.ts): boat 1 (the Grab's, blue SAIL) taken nearly ahead of the left shoulder on bearing
    # -0.26; the cream sloop (boatTwo.sail) beyond the slam disc at [10, 1.5], bow toward the slam (heading 2.0).
    return (build_sailboat_grids((10.4, -4.6), yaw=-0.26, roll=0.08, sail_blue=True, t=t)
            + build_sailboat_grids((14.5, 4.2), yaw=2.0, roll=-0.06, sail_blue=False, t=t))


def main(out_dir):
    os.makedirs(os.path.join(out_dir, "renders"), exist_ok=True)
    metrics = {"panels": []}
    panels = []

    def shoot(name, grids, cam, t=0.0, engraving=False):
        t0 = time.time()
        img = render_woodblock(grids, cam["eye"], cam["target"], fov_y=cam["fov_y"], width=W, height=H, t=t, engraving=engraving, ssaa=2)
        dt = time.time() - t0
        metrics["panels"].append(dict(name=name, seconds=round(dt, 2), grids=len(grids), triangles=tri_count(grids), camera=cam, t=t))
        print(f"{name}: {len(grids)} grids, {tri_count(grids)} tris, {dt:.1f} s", flush=True)
        panels.append((name, img))

    t0 = time.time()
    rest = build_stilt_grids()
    metrics["build_stilt_seconds"] = round(time.time() - t0, 2)
    t0 = time.time()
    fleet = boats()
    metrics["build_boats_seconds"] = round(time.time() - t0, 2)

    # 1. Front: lineup_shots.ts `single("stilt", place)` (the solo framing: distance 40 x 1.2, aim 5.8 + 1.5, fovY 0.4).
    shoot("front (lineup SINGLE stilt)", rest + fleet, single("stilt", (0.0, 0.0)))
    # 2. Three-quarter, low over the water as in 02_slam.
    shoot("three-quarter", rest + fleet, dict(eye=(36.0, 4.5, 27.0), target=(0.0, 6.6, 0.0), fov_y=0.42))
    # 3. The shrine from behind and above (the staff, the paper lantern, the four red corner lanterns).
    shoot("back shrine", rest, dict(eye=(-15.5, 16.5, -8.5), target=(-0.6, 10.6, 0.3), fov_y=0.5))
    # 4. Count 16 of the dance (motif: claw UP, risen) with the sloops and the foot foam close up.
    ds = dance_state(8.0)
    st = dict(ds["stilt"])
    st["origin_xz"] = (0.0, 0.0)
    posed = build_stilt_grids(t=8.0, **st)
    shoot(f"dance count {ds['count']:.0f}: sloops + foam", posed + boats(8.0), dict(eye=(27.0, 3.2, -9.0), target=(9.0, 3.0, -1.0), fov_y=0.55), t=8.0)
    metrics["dance_count16"] = {k: (v if not isinstance(v, (np.floating,)) else float(v)) for k, v in st.items()}

    canvas = Image.new("RGB", (2 * W, 2 * H))
    for i, (name, img) in enumerate(panels):
        tile = Image.fromarray(img)
        d = ImageDraw.Draw(tile)
        d.rectangle([0, 0, 8 + 7 * len(name), 18], fill=(20, 18, 24))
        d.text((4, 3), name, fill=(240, 226, 190))
        canvas.paste(tile, ((i % 2) * W, (i // 2) * H))
    path = os.path.join(out_dir, "renders", "stilt_stage_1to1.webp")
    canvas.save(path, "WEBP", quality=95)
    print("wrote", path)

    # Side by side with the original: the stilt's quarter of 01_wide_V (right side) and of 08_engraving.
    ref = Image.open(os.path.join(REFS, "01_wide_V.png")).convert("RGB").crop((1300, 300, 1920, 720)).resize((W, H))
    cmp_ = Image.new("RGB", (2 * W, H))
    cmp_.paste(ref, (0, 0))
    cmp_.paste(Image.fromarray(panels[0][1]), (W, 0))
    cpath = os.path.join(out_dir, "renders", "ref_compare.webp")
    cmp_.save(cpath, "WEBP", quality=95)
    print("wrote", cpath)
    with open(os.path.join(out_dir, "render_metrics.json"), "w") as f:
        json.dump(metrics, f, indent=2, default=float)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "..", "out", "s5_stilt_and_stage"))
