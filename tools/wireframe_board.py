#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Generic CPU fallback renderer for Loft stdlib/debug WirePrim storyboards.

When the GPU is free, render directly with `stdlib/debug/wireframe.{loft,wgsl}`
via `loft render` / `loft-tools serve`. When an external job holds the GPU lock,
any scene or script can feed a tiny JSON list of WirePrim shapes (`spheres`,
`segments`, `rings`, `cones`, `orbs`) per panel into this ~140-line shared tool
instead of writing 1,300 lines of bespoke projection & PIL boilerplate!

Usage:
  uv run tools/wireframe_board.py board.json --out out/storyboard.webp
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw


def _cam_basis(eye: np.ndarray, target: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    fwd = target - eye
    fwd /= max(float(np.linalg.norm(fwd)), 1e-9)
    up_ref = np.array([0.0, 1.0, 0.0], dtype=np.float64)
    if abs(float(np.dot(fwd, up_ref))) > 0.99:
        up_ref = np.array([0.0, 0.0, 1.0], dtype=np.float64)
    right = np.cross(fwd, up_ref)
    right /= max(float(np.linalg.norm(right)), 1e-9)
    up = np.cross(right, fwd)
    return fwd, right, up


def _project(p: np.ndarray, eye: np.ndarray, fwd: np.ndarray, right: np.ndarray, up: np.ndarray,
             w: int, h: int, fov: float) -> tuple[float, float, float] | None:
    d = p - eye
    z = float(np.dot(d, fwd))
    if z <= 0.15:
        return None
    f = 0.5 * h / math.tan(0.5 * fov)
    u = 0.5 * w + f * float(np.dot(d, right)) / z
    v = 0.5 * h - f * float(np.dot(d, up)) / z
    return u, v, z


def render_panel(panel: dict, pw: int, ph: int) -> Image.Image:
    bg = tuple(panel.get("bg", [15, 18, 26]))
    img = Image.new("RGB", (pw, ph), bg)
    draw = ImageDraw.Draw(img, "RGBA")

    eye = np.array(panel.get("eye", [0.0, 2.2, 7.5]), dtype=np.float64)
    target = np.array(panel.get("target", [0.0, 1.2, 0.0]), dtype=np.float64)
    fov = float(panel.get("fov", 0.58))
    fwd, right, up = _cam_basis(eye, target)
    proj = lambda pt: _project(np.asarray(pt, dtype=np.float64), eye, fwd, right, up, pw, ph, fov)

    # 1. Ground reference grid
    grid_y = panel.get("grid_y", 0.0)
    if grid_y is not None:
        span = int(panel.get("grid_span", 6))
        for k in range(-span, span + 1):
            for a, b in (([k, grid_y, -span], [k, grid_y, span]), ([-span, grid_y, k], [span, grid_y, k])):
                pa, pb = proj(a), proj(b)
                if pa and pb:
                    draw.line((pa[0], pa[1], pb[0], pb[1]), fill=(48, 60, 82, 110), width=1)

    # 2. Wireframe cones (crater rims, volcano columns, plumes)
    for cn in panel.get("cones", []):
        bx, by, bz = cn["base"]
        h_c, r0, r1 = float(cn["height"]), float(cn["r_base"]), float(cn["r_top"])
        col = tuple(cn.get("color", [180, 110, 70]))
        n_rings = int(cn.get("rings", 4))
        n_segs = int(cn.get("segs", 20))
        ring_pts = []
        for ri in range(n_rings):
            frac = ri / max(1, n_rings - 1)
            y = by + frac * h_c
            r = r0 + frac * (r1 - r0)
            pts = []
            for si in range(n_segs):
                ang = 2.0 * math.pi * si / n_segs
                pts.append(proj([bx + r * math.cos(ang), y, bz + r * math.sin(ang)]))
            ring_pts.append(pts)
            for si in range(n_segs):
                p0, p1 = pts[si], pts[(si + 1) % n_segs]
                if p0 and p1:
                    draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(*col, 190), width=1)
        for si in range(0, n_segs, 2):
            p0, p1 = ring_pts[0][si], ring_pts[-1][si]
            if p0 and p1:
                draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(*col, 120), width=1)

    # 3. Horizontal rings (contacts, rim grabs, shockwaves)
    for rg in panel.get("rings", []):
        cx, cy, cz = rg["center"]
        r = float(rg["radius"])
        col = tuple(rg.get("color", [70, 220, 140]))
        w_px = int(rg.get("width", 2))
        pts = [proj([cx + r * math.cos(2 * math.pi * i / 28), cy, cz + r * math.sin(2 * math.pi * i / 28)]) for i in range(28)]
        for i in range(28):
            p0, p1 = pts[i], pts[(i + 1) % 28]
            if p0 and p1:
                draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(*col, 235), width=w_px)

    # 4. Depth-sorted spheres & emissive orbs (part envelopes, eyes, lava domes)
    items = []
    for sp in panel.get("spheres", []):
        pr = proj(sp["center"])
        if pr:
            items.append((pr[2], "sphere", pr, float(sp["radius"]), tuple(sp.get("color", [95, 118, 145])), tuple(sp.get("fill", [18, 21, 28]))))
    for ob in panel.get("orbs", []):
        pr = proj(ob["center"])
        if pr:
            items.append((pr[2], "orb", pr, float(ob["radius"]), tuple(ob.get("color", [255, 110, 30])), tuple(ob.get("color", [255, 110, 30]))))
    f_px = 0.5 * ph / math.tan(0.5 * fov)
    for z, kind, (u, v, _), rad, rim, fill in sorted(items, key=lambda x: -x[0]):
        prad = max(1.5, f_px * rad / z)
        box = (u - prad, v - prad, u + prad, v + prad)
        if kind == "orb":
            draw.ellipse(box, fill=(*fill, 230), outline=(255, 220, 140, 255), width=1)
        else:
            draw.ellipse(box, fill=(*fill, 220), outline=(*rim, 225), width=1)

    # 5. Wireframe skeleton bones / trajectories (drawn on top for IK readability)
    for sg in panel.get("segments", []):
        pa, pb = proj(sg["a"]), proj(sg["b"])
        if pa and pb:
            col = tuple(sg.get("color", [90, 220, 255]))
            draw.line((pa[0], pa[1], pb[0], pb[1]), fill=(*col, 240), width=int(sg.get("width", 2)))

    # Title + HUD footer
    title = panel.get("title", "")
    hud = panel.get("hud", "")
    if title:
        draw.rectangle((0, 0, pw, 22), fill=(8, 10, 15, 195))
        draw.text((8, 5), title, fill=(230, 238, 248))
    if hud:
        draw.rectangle((0, ph - 20, pw, ph), fill=(8, 10, 15, 195))
        draw.text((8, ph - 16), hud, fill=(145, 165, 190))
    return img


def render_board(spec: dict, out_path: Path) -> None:
    panels = spec["panels"]
    cols = int(spec.get("cols", min(4, len(panels))))
    rows = int(spec.get("rows", math.ceil(len(panels) / max(1, cols))))
    pw, ph = int(spec.get("panel_w", 384)), int(spec.get("panel_h", 256))
    pad, header = 8, 36
    canvas = Image.new("RGB", (cols * pw + (cols + 1) * pad, header + rows * ph + (rows + 1) * pad), (10, 12, 18))
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 10), spec.get("title", "Loft Wireframe Storyboard"), fill=(238, 242, 248))
    for i, p in enumerate(panels):
        r, c = divmod(i, cols)
        canvas.paste(render_panel(p, pw, ph), (pad + c * (pw + pad), header + pad + r * (ph + pad)))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "WEBP", quality=90)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("board_json", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    render_board(json.loads(args.board_json.read_text()), args.out)
    print(f"Saved wireframe storyboard: {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
