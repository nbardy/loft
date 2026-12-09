#!/usr/bin/env python3
"""Unified 1-to-1 Reefback Titan Lineup Woodblock Renderer.
Renders individual 4-panel turnarounds for Mask, Islander, and Stilt+Stage AND
the full unified 4-crab (exact 01_wide_V.png match) + 5-crab (with Center Hermit Islander)
dancing lineup in both Default Woodblock and Engraving looks!"""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import sys
import time
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path("/Users/nicholasbardy/git/_wt/port-crab-dance-meta-v2")
sys.path.insert(0, str(ROOT / "scenes/reefback_lineup"))
sys.path.insert(0, str(ROOT / "scenes/reefback_1to1"))

from wb_raster import render_woodblock
from fiddler_grids import build_fiddler_grids
from mask_grids import build_mask_grids
from islander_grids import build_islander_grids
from bruiser_grids import build_bruiser_grids
from stilt_stage_grids import build_stilt_grids, build_sailboat_grids, dance_state

OUT = Path("/Users/nicholasbardy/git/loft/out/reefback_1to1")
OUT.mkdir(parents=True, exist_ok=True)


def tile_2x2(panels: list[tuple[str, np.ndarray]], out_path: Path) -> None:
    h, w, _ = panels[0][1].shape
    canvas = Image.new("RGB", (w * 2, h * 2))
    draw = ImageDraw.Draw(canvas)
    coords = [(0, 0), (w, 0), (0, h), (w, h)]
    for (label, arr), (ox, oy) in zip(panels, coords):
        canvas.paste(Image.fromarray(arr), (ox, oy))
        draw.rectangle([ox + 8, oy + 8, ox + 8 + len(label) * 7 + 14, oy + 28], fill=(15, 18, 28))
        draw.text((ox + 15, oy + 12), label, fill=(242, 234, 214))
    canvas.save(out_path, quality=92)
    print(f"Wrote {out_path}", flush=True)


def render_turnaround(name: str, builder, specs: list[tuple], out_name: str) -> None:
    t0 = time.time()
    panels = []
    for label, kwargs, eye, target, fov, eng in specs:
        grids = builder(**kwargs)
        arr = render_woodblock(grids, eye=eye, target=target, fov_y=fov, width=640, height=400, engraving=eng, ssaa=2)
        panels.append((label, arr))
    tile_2x2(panels, OUT / out_name)
    print(f"  {name} turnaround done in {time.time() - t0:.1f}s", flush=True)


def main() -> None:
    # Copy already-rendered Fiddler & Bruiser turnarounds into unified out/reefback_1to1
    arc = Path("/Users/nicholasbardy/git/loft/out/rollouts/reefback_lineup_1to1_surface/20261209_1to1_surface")
    for src, dst in [
        (arc / "s1_fiddler/renders/fiddler_1to1.webp", OUT / "fiddler_1to1.webp"),
        (arc / "s4_bruiser/renders/bruiser_1to1.webp", OUT / "bruiser_1to1.webp"),
        (arc / "s4_bruiser/renders/bruiser_1to1_pose.webp", OUT / "bruiser_1to1_pose.webp"),
    ]:
        if src.is_file():
            shutil.copy2(src, dst)

    # 1. Samurai Mask 4-panel turnaround
    render_turnaround(
        "mask",
        build_mask_grids,
        [
            ("Mask Front Hero (01_wide_V)", dict(t=0.5), (26.0, 3.8, 0.0), (0.0, 3.6, 0.0), 0.44, False),
            ("Mask 3/4 Hero", dict(t=1.2), (22.0, 6.5, 13.0), (0.0, 3.2, 0.0), 0.48, False),
            ("Mask Back: Kabuto, Keep & Pines", dict(t=0.5), (-22.0, 9.0, -10.0), (-1.5, 4.0, 0.0), 0.50, False),
            ("Mask Claw Crush + Engraving", dict(t=6.0, claw_raise=0.85, slam=0.4), (24.0, 4.5, 6.0), (0.0, 4.2, 0.0), 0.48, True),
        ],
        "mask_1to1.webp",
    )

    # 2. Center Hermit Islander (Raup Spiral Shell) 4-panel turnaround
    render_turnaround(
        "islander",
        build_islander_grids,
        [
            ("Islander Front Hero (Spiral Shell)", dict(t=0.5), (28.0, 4.5, 0.0), (-1.0, 3.8, 0.0), 0.46, False),
            ("Islander 3/4 Hero (Whorl & Beacon)", dict(t=1.0), (22.0, 8.0, 16.0), (-1.5, 4.0, 0.0), 0.50, False),
            ("Islander Back: Spiral Coil & Groves", dict(t=0.5), (-20.0, 10.0, -14.0), (-2.0, 4.2, 0.0), 0.52, False),
            ("Islander Dance Pose + Engraving", dict(t=3.0, claw_raise=0.7, claw_open=0.7), (26.0, 5.2, 8.0), (-1.0, 4.2, 0.0), 0.48, True),
        ],
        "islander_1to1.webp",
    )

    # 3. Towering Stilt + Sailboats 4-panel turnaround
    t0 = time.time()
    stilt_panels = []
    for label, grids, eye, target, fov, eng in [
        ("Stilt Front Hero (01_wide_V)", build_stilt_grids(t=0.5), (34.0, 5.5, 0.0), (0.0, 6.5, 0.0), 0.46, False),
        ("Stilt 3/4 + Shrine & Lanterns", build_stilt_grids(t=1.2), (28.0, 9.0, 18.0), (0.0, 6.5, 0.0), 0.50, False),
        ("Stilt Back: Torii Shrine Roof", build_stilt_grids(t=0.5), (-24.0, 11.0, -14.0), (-1.0, 7.2, 0.0), 0.50, False),
        (
            "Scale Sloops (Cream & Blue) + Engraving",
            build_sailboat_grids(origin_xz=(0.0, 2.2), yaw=0.25, sail_blue=False)
            + build_sailboat_grids(origin_xz=(-1.2, -2.5), yaw=-0.35, sail_blue=True),
            (11.0, 2.4, 3.0),
            (-0.5, 1.8, -0.2),
            0.52,
            True,
        ),
    ]:
        arr = render_woodblock(grids, eye=eye, target=target, fov_y=fov, width=640, height=400, engraving=eng, ssaa=2)
        stilt_panels.append((label, arr))
    tile_2x2(stilt_panels, OUT / "stilt_stage_1to1.webp")
    print(f"  stilt+stage turnaround done in {time.time() - t0:.1f}s", flush=True)

    # 4. UNIFIED 4-CRAB LINEUP (Exact 01_wide_V.png composition: Bruiser, Fiddler, Mask, Stilt + 4 sloops!)
    t0 = time.time()
    g4 = []
    # Left to right in camera (+z is camera left, -z is camera right!)
    g4 += build_bruiser_grids(origin_xz=(0.0, 22.0), t=0.5, claw_raise=0.35)
    g4 += build_fiddler_grids(origin_xz=(2.0, 7.5), t=0.5, claw_raise=0.35)
    g4 += build_mask_grids(origin_xz=(0.0, -7.5), t=0.5)
    g4 += build_stilt_grids(origin_xz=(-2.0, -22.5), t=0.5)
    # 4 foreground wooden sloops matching 01_wide_V.png!
    g4 += build_sailboat_grids(origin_xz=(7.5, 27.5), yaw=0.25, sail_blue=False)
    g4 += build_sailboat_grids(origin_xz=(8.0, 14.5), yaw=0.22, sail_blue=False)
    g4 += build_sailboat_grids(origin_xz=(7.5, -10.5), yaw=-0.20, sail_blue=False)
    g4 += build_sailboat_grids(origin_xz=(6.5, -24.5), yaw=-0.25, sail_blue=False)

    img4 = render_woodblock(g4, eye=(62.0, 5.2, 0.0), target=(0.0, 4.6, 0.0), fov_y=0.52, width=1280, height=720, engraving=False, ssaa=2)
    Image.fromarray(img4).save(OUT / "lineup_4crab_original_match.webp", quality=93)
    print(f"Wrote lineup_4crab_original_match.webp in {time.time() - t0:.1f}s", flush=True)

    # 5. UNIFIED 5-CRAB FULL DANCING LINEUP (V-Formation: Fiddler, Mask, Islander center hermit, Bruiser, Stilt + 5 sloops!)
    t0 = time.time()
    g5 = []
    # Exact LINE order from crab_lineup.ts: ["fiddler", "mask", "islander", "bruiser", "stilt"]
    # Exact V formation PLACES from lineup_shots.ts: [[-16, 30], [-8, 15], [0, 0], [-8, -12], [-16, -24]]
    g5 += build_fiddler_grids(origin_xz=(-12.0, 28.0), t=0.5, claw_raise=0.45)
    g5 += build_mask_grids(origin_xz=(-6.0, 14.0), t=0.5, claw_raise=0.25)
    g5 += build_islander_grids(origin_xz=(2.0, 0.0), t=0.5, claw_raise=0.40)
    g5 += build_bruiser_grids(origin_xz=(-6.0, -13.5), t=0.5, claw_raise=0.35)
    g5 += build_stilt_grids(origin_xz=(-12.0, -26.5), t=0.5)
    g5 += build_sailboat_grids(origin_xz=(9.0, 20.0), yaw=0.25, sail_blue=True)
    g5 += build_sailboat_grids(origin_xz=(11.0, 6.5), yaw=0.20, sail_blue=False)
    g5 += build_sailboat_grids(origin_xz=(9.5, -7.5), yaw=-0.22, sail_blue=True)
    g5 += build_sailboat_grids(origin_xz=(7.5, -20.5), yaw=-0.28, sail_blue=False)

    img5 = render_woodblock(g5, eye=(68.0, 14.0, 1.5), target=(-4.0, 3.8, 0.0), fov_y=0.56, width=1280, height=720, engraving=False, ssaa=2)
    Image.fromarray(img5).save(OUT / "lineup_5crab_full_V.webp", quality=93)
    print(f"Wrote lineup_5crab_full_V.webp in {time.time() - t0:.1f}s", flush=True)

    # 6. UNIFIED 4-CRAB ENGRAVING LOOK (matching 08_engraving.png!)
    t0 = time.time()
    img4_eng = render_woodblock(g4, eye=(62.0, 5.2, 0.0), target=(0.0, 4.6, 0.0), fov_y=0.52, width=1280, height=720, engraving=True, ssaa=2)
    Image.fromarray(img4_eng).save(OUT / "lineup_4crab_engraving.webp", quality=93)
    print(f"Wrote lineup_4crab_engraving.webp in {time.time() - t0:.1f}s", flush=True)


if __name__ == "__main__":
    main()
