#!/usr/bin/env python3
"""Woodblock verification renders of the 1-to-1 bruiser port (CPU, wb_raster).

uv run --with numpy --with pillow python3 scenes/reefback_1to1/render_bruiser.py OUT_DIR [--only NAME] [--ssaa 2]

Writes OUT_DIR/renders/bruiser_1to1.webp (2x2: front, 3/4, back, face close-up), OUT_DIR/renders/bruiser_1to1_pose.webp
(2x2: Claw Crush landing furious, the gleeful wind-up, the whole crab wide, the face in engraving mode) and OUT_DIR/metrics.json.
Cameras are reefback_titan.ts `camerasFor` where one fits (lowFront, back) and hand-placed against the reference frames
(01_wide_V.png, 02_slam.png, 05_t18.png) where the reference is a lineup or a video still.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "reefback_lineup"))
from bruiser_grids import build_bruiser_grids  # noqa: E402
from wb_raster import render_woodblock  # noqa: E402

W, H = 800, 450

# name: (eye, target, fov_y, pose kwargs, caption)
PANELS = {
    # reefback_titan.ts `lowFront` (the lineup single: straight in front, 3 above the water, 30 away), as 01_wide_V.
    "front": ((30.0, 3.0, 0.0), (0.0, 3.4, 0.0), 0.4, {}, "front: lowFront (01_wide_V)"),
    # Low three-quarter from the bow-right, as 02_slam's left crab.
    "three": ((24.0, 4.2, 13.0), (0.5, 3.0, 1.0), 0.5, {}, "3/4: low bow-right (02_slam)"),
    # reefback_titan.ts `back`: from above and behind (the terraces, the plates, the beacon on its point).
    "back": ((-15.0, 19.0, 9.0), (-1.5, 2.5, 0.0), 0.6, {}, "back: titan `back` camera"),
    # The face close-up of 05_t18: low, ahead and a little to the right, the great claw in the frame's top left.
    "face": ((13.2, 3.4, 5.6), (4.0, 2.9, 0.6), 0.62, {"audience": (13.2, 3.4, 5.6)}, "face: close-up (05_t18)"),
}
POSES = {
    # Claw Crush landing (slam q = 1): the hand flat on the disc, the body driven into it, the face furious.
    "slam": ((24.0, 6.0, -4.0), (5.0, 2.0, 3.0), 0.55, {"slam": 1.0, "mood": "furious", "claw_open": 0.0}, "Claw Crush lands: furious"),
    # The wind-up (p = 1), the dactyl wide, the gleeful laugh with the jaw dropped and the antennae pricked.
    "windup": ((16.0, 4.0, 9.0), (3.5, 3.4, 1.5), 0.62, {"claw_raise": 1.0, "claw_open": 1.0, "mood": "gleeful", "audience": (16.0, 4.0, 9.0)}, "wind-up: gleeful, claw cocked"),
    # The whole crab at rest from far ahead and low, 01_wide_V's framing: the great claw standing up to ~10 above the
    # water fits (half-height 43 tan 0.21 = 9.2 about y = 5).
    "wide": ((45.0, 3.5, 3.0), (2.0, 5.0, 2.0), 0.42, {}, "wide: whole crab at rest (01_wide_V)"),
    # 05_t18's close-up again in the woodblock's engraving mode (08_engraving: hatch across the shadow side).
    "face_engraved": ((13.2, 3.4, 5.6), (4.0, 2.9, 0.6), 0.62, {"audience": (13.2, 3.4, 5.6), "engraving": True}, "face: engraving mode (08_engraving)"),
}


def render(name, spec, ssaa, t=0.0):
    eye, target, fov, pose, caption = spec
    pose = dict(pose)
    engraving = pose.pop("engraving", False)  # a raster option, not a pose
    t0 = time.time()
    info = {}
    grids = build_bruiser_grids(t=t, info=info, **pose)
    t1 = time.time()
    img = render_woodblock(grids, eye=eye, target=target, fov_y=fov, width=W, height=H, t=t, ssaa=ssaa, engraving=engraving)
    t2 = time.time()
    im = Image.fromarray(img)
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 8 + 7 * len(caption), 18], fill=(19, 18, 23))
    d.text((5, 3), caption, fill=(237, 224, 191))
    return im, dict(build_s=round(t1 - t0, 2), raster_s=round(t2 - t1, 2), eye=eye, target=target, fov_y=fov, pose={k: v for k, v in pose.items()}, **info)


def sheet(images):
    out = Image.new("RGB", (W * 2, H * len(images) // 2 + (H if len(images) % 2 else 0)))
    for i, im in enumerate(images):
        out.paste(im, ((i % 2) * W, (i // 2) * H))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--ssaa", type=int, default=2)
    ap.add_argument("--only", default=None)
    ap.add_argument("--poses-only", action="store_true", help="skip the 2x2 turnaround")
    a = ap.parse_args()
    os.makedirs(os.path.join(a.out, "renders"), exist_ok=True)
    metrics = {"panels": {}, "poses": {}}
    if a.only:
        spec = PANELS.get(a.only) or POSES[a.only]
        im, m = render(a.only, spec, a.ssaa)
        im.save(os.path.join(a.out, "renders", f"bruiser_{a.only}.webp"), quality=95)
        print(json.dumps(m))
        return
    ims = []
    for name, spec in ({} if a.poses_only else PANELS).items():
        im, m = render(name, spec, a.ssaa)
        ims.append(im)
        metrics["panels"][name] = m
        print(name, m["build_s"], m["raster_s"], flush=True)
    if ims:
        sheet(ims).save(os.path.join(a.out, "renders", "bruiser_1to1.webp"), quality=95)
    pims = []
    for name, spec in POSES.items():
        im, m = render(name, spec, a.ssaa)
        pims.append(im)
        metrics["poses"][name] = m
        print(name, m["build_s"], m["raster_s"], flush=True)
    sheet(pims).save(os.path.join(a.out, "renders", "bruiser_1to1_pose.webp"), quality=95)
    with open(os.path.join(a.out, "metrics_render_poses.json" if a.poses_only else "metrics_render.json"), "w") as f:
        json.dump(metrics, f, indent=1, default=float)


if __name__ == "__main__":
    main()
