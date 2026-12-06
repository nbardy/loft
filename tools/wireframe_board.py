#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Generic CPU renderer for Loft `stdlib/debug/wireframe` WirePrim storyboards.

Pairs 1:1 with `stdlib/debug/wireframe.{loft,wgsl}`:
- On GPU, `wireframe_pass.wgsl` evaluates the same `WirePrim` shapes natively
  in <5 ms directly off scene storage tables.
- When an external job holds the GPU lock, any scene emits a tiny JSON list of
  `WirePrim` shapes (`disks`, `cones`, `plumes`, `spheres`, `orbs`, `segments`,
  `rings`, `callouts`, optional `inset`) into this shared renderer — eliminating
  1,000+ lines of bespoke camera projection, sorting & PIL code per study.

Usage:
  uv run tools/wireframe_board.py board.json --out out/storyboard.webp
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont


def _load_fonts():
    try:
        return ImageFont.load_default(size=24), ImageFont.load_default(size=14), ImageFont.load_default(size=11)
    except TypeError:
        d = ImageFont.load_default()
        return d, d, d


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


def render_panel(panel: dict, pw: int, ph: int, fonts=None) -> Image.Image:
    _, font_lbl, font_sm = fonts or _load_fonts()
    img = Image.new("RGB", (pw, ph), tuple(panel.get("bg", [12, 13, 18])))
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Optional atmospheric twilight/volcanic sky gradient
    if "sky_warmth" in panel:
        warm = float(panel["sky_warmth"])
        for row in range(ph):
            u = row / float(ph)
            hz = math.exp(-((u - 0.56) / 0.18) ** 2)
            r = int(min(255, max(0, 14 + 28 * u + (58 + 135 * warm) * hz)))
            g = int(min(255, max(0, 16 + 24 * u + (18 + 46 * warm) * hz)))
            b = int(min(255, max(0, 24 + 28 * u + (8 + 12 * warm) * hz)))
            draw.line((0, row, pw, row), fill=(r, g, b))

    eye = np.array(panel.get("eye", [0.0, 2.2, 7.5]), dtype=np.float64)
    target = np.array(panel.get("target", [0.0, 1.2, 0.0]), dtype=np.float64)
    fov = float(panel.get("fov", 0.58))
    fwd, right, up = _cam_basis(eye, target)
    f_px = 0.5 * ph / math.tan(0.5 * fov)
    proj = lambda pt: _project(np.asarray(pt, dtype=np.float64), eye, fwd, right, up, pw, ph, fov)

    # 2. Ground reference grid
    grid_y = panel.get("grid_y", 0.0)
    if grid_y is not None:
        gx_lo, gx_hi = panel.get("grid_x", [-5, 5])
        gz_vals = panel.get("grid_z", [-1.2, -0.5, 0.0, 0.5, 1.0, 1.8, 2.8])
        gz_min, gz_max = float(panel.get("grid_z_min", -1.6)), float(panel.get("grid_z_max", 4.5))
        for gx in range(int(gx_lo), int(gx_hi) + 1):
            pa, pb = proj([gx, grid_y, gz_min]), proj([gx, grid_y, gz_max])
            if pa and pb:
                draw.line((pa[0], pa[1], pb[0], pb[1]), fill=(38, 40, 48, 120), width=1)
        for gz in gz_vals:
            pa, pb = proj([gx_lo, grid_y, gz]), proj([gx_hi, grid_y, gz])
            if pa and pb:
                draw.line((pa[0], pa[1], pb[0], pb[1]), fill=(38, 40, 48, 120), width=1)

    # 3. Volumetric vertical plumes (drawn behind actor envelopes)
    for pl in panel.get("plumes", []):
        bx, by, bz = pl["base"]
        h_p = float(pl["height"])
        er = float(pl.get("intensity", 1.0))
        if er <= 0.01:
            continue
        r0, r1 = float(pl.get("r_base", 0.95)), float(pl.get("r_top", 2.70))
        n_sl = int(pl.get("slices", 26))
        for k in range(n_sl):
            u_h = k / float(max(1, n_sl - 1))
            pr = proj([bx, by + u_h * h_p, bz])
            if not pr:
                continue
            rx = f_px * (r0 + (r1 - r0) * (u_h ** 1.55)) / pr[2]
            ry = rx * 0.58
            ash = rx * (1.45 if u_h > 0.55 else 1.15)
            draw.ellipse((pr[0] - ash, pr[1] - ash * 0.72, pr[0] + ash, pr[1] + ash * 0.72),
                         fill=(int(175 * er), int(48 * er), int(14 * er), int(95 * (1.0 - 0.35 * u_h))))
            draw.ellipse((pr[0] - rx * 0.75, pr[1] - ry, pr[0] + rx * 0.75, pr[1] + ry),
                         fill=(255, int(135 - 55 * u_h), 24, int(185 * er * (1.0 - 0.25 * u_h))))
            if u_h < 0.78:
                crx = rx * 0.36
                draw.ellipse((pr[0] - crx, pr[1] - ry * 0.7, pr[0] + crx, pr[1] + ry * 0.7),
                             fill=(255, 238, 155, int(220 * er * (1.0 - u_h))))

    # 4. Horizontal disks & craggy crater rims (background props)
    for dk in panel.get("disks", []):
        cx, cy, cz = dk["center"]
        rad = float(dk["radius"])
        n_seg = int(dk.get("segs", 48))
        crag = float(dk.get("crag", 0.0))
        back_b = float(dk.get("back_lift", 0.0))
        pts = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            cs, sn = math.cos(ang), math.sin(ang)
            dy = (0.08 * math.sin(ang * 7.0 + 0.6) + 0.04 * math.sin(ang * 17.0 - 1.2)) * crag
            dy += back_b if sn < -0.2 else 0.0
            pr = proj([cx + rad * cs, cy + dy, cz + rad * sn])
            if pr:
                pts.append(pr[:2])
        if len(pts) >= 4:
            if dk.get("fill") is not None:
                draw.polygon(pts, fill=tuple(dk["fill"]), outline=tuple(dk.get("outline", dk["fill"])))
            elif dk.get("outline") is not None:
                draw.line(pts + [pts[0]], fill=tuple(dk["outline"]), width=int(dk.get("width", 2)))

    # 5. Wireframe cones
    for cn in panel.get("cones", []):
        bx, by, bz = cn["base"]
        h_c, r0, r1 = float(cn["height"]), float(cn["r_base"]), float(cn["r_top"])
        col = tuple(cn.get("color", [180, 110, 70]))
        n_rings, n_segs = int(cn.get("rings", 4)), int(cn.get("segs", 20))
        ring_pts = []
        for ri in range(n_rings):
            frac = ri / max(1, n_rings - 1)
            y, r = by + frac * h_c, r0 + frac * (r1 - r0)
            pts = [proj([bx + r * math.cos(2 * math.pi * si / n_segs), y, bz + r * math.sin(2 * math.pi * si / n_segs)]) for si in range(n_segs)]
            ring_pts.append(pts)
            for si in range(n_segs):
                p0, p1 = pts[si], pts[(si + 1) % n_segs]
                if p0 and p1:
                    draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(*col, 190), width=1)
        for si in range(0, n_segs, 2):
            p0, p1 = ring_pts[0][si], ring_pts[-1][si]
            if p0 and p1:
                draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(*col, 120), width=1)

    # 6. Background/lava orbs (drawn before actor envelopes when layer=="bg")
    for ob in panel.get("orbs", []):
        if ob.get("layer", "fg") != "bg":
            continue
        pr = proj(ob["center"])
        if pr:
            rx = f_px * float(ob["radius"]) / pr[2]
            ry = rx * float(ob.get("aspect", 0.65))
            c = tuple(ob.get("color", [255, 165, 35, 220]))
            draw.ellipse((pr[0] - rx, pr[1] - ry, pr[0] + rx, pr[1] + ry), fill=c)

    # 7. Horizontal rings (ground slam, shockwaves)
    for rg in panel.get("rings", []):
        cx, cy, cz = rg["center"]
        r = float(rg["radius"])
        col = tuple(rg.get("color", [70, 220, 140]))
        if len(col) == 3:
            col = (*col, 235)
        n_s = int(rg.get("segs", 40))
        pts = [proj([cx + r * math.cos(2 * math.pi * i / n_s), cy, cz + r * math.sin(2 * math.pi * i / n_s)]) for i in range(n_s)]
        pts2 = [p[:2] for p in pts if p]
        if len(pts2) >= 3:
            draw.line(pts2 + [pts2[0]], fill=col, width=int(rg.get("width", 2)))

    # 8. Background trajectory polylines (dashed launch arcs)
    for sg in panel.get("segments", []):
        if sg.get("layer", "fg") != "bg":
            continue
        pa, pb = proj(sg["a"]), proj(sg["b"])
        if pa and pb:
            c = tuple(sg.get("color", [90, 225, 255]))
            if len(c) == 3:
                c = (*c, 210)
            draw.line((pa[0], pa[1], pb[0], pb[1]), fill=c, width=int(sg.get("width", 2)))

    # 9. Depth-sorted actor spheres (obsidian envelopes + glint + optional head mouth/eyes)
    items = []
    for sp in panel.get("spheres", []):
        pr = proj(sp["center"])
        if pr:
            z_bias = float(sp.get("z_bias", 0.0))
            items.append((pr[2] + z_bias, pr, sp))
    for _, (u, v, z), sp in sorted(items, key=lambda x: -x[0]):
        rp = max(3.0, f_px * float(sp["radius"]) / z)
        fill = tuple(sp.get("fill", [18, 21, 28, 245]))
        rim = tuple(sp.get("color", [95, 118, 145, 235]))
        draw.ellipse((u - rp, v - rp, u + rp, v + rp), fill=fill, outline=rim, width=1)
        if sp.get("glint", False):
            hr = max(1.5, rp * 0.28)
            draw.ellipse((u - rp * 0.45, v - rp * 0.50, u - rp * 0.45 + hr, v - rp * 0.50 + hr),
                         fill=(180, 195, 220, 130))
        if sp.get("mouth"):
            m = sp["mouth"]
            mh, mw = rp * float(m["h_frac"]), rp * float(m["w_frac"])
            draw.ellipse((u - mw, v + rp * 0.12, u + mw, v + rp * 0.12 + mh), fill=tuple(m["color"]))

    # 10. Foreground emissive orbs (eyes + optional orbital fissure spikes)
    for ob in panel.get("orbs", []):
        if ob.get("layer", "fg") != "fg":
            continue
        pr = proj(ob["center"])
        if not pr:
            continue
        er = max(2.5, f_px * float(ob["radius"]) / pr[2])
        c = tuple(ob.get("color", [255, 90, 20, 255]))
        out_c = tuple(ob.get("outline", [255, 220, 140, 255]))
        ey = er * float(ob.get("aspect", 0.75))
        draw.ellipse((pr[0] - er, pr[1] - ey, pr[0] + er, pr[1] + ey), fill=c, outline=out_c, width=1)
        if ob.get("spikes"):
            sp_len = er * float(ob["spikes"])
            sp_c = tuple(ob.get("spike_color", [255, 70, 18, 235]))
            for ang_d in (-135, -45, 45, 135):
                ar = math.radians(ang_d)
                draw.line((pr[0], pr[1], pr[0] + sp_len * math.cos(ar), pr[1] + sp_len * math.sin(ar)), fill=sp_c, width=2)

    # 11. Foreground wireframe skeleton bones
    for sg in panel.get("segments", []):
        if sg.get("layer", "fg") != "fg":
            continue
        pa, pb = proj(sg["a"]), proj(sg["b"])
        if pa and pb:
            c = tuple(sg.get("color", [90, 220, 255]))
            if len(c) == 3:
                c = (*c, 235)
            draw.line((pa[0], pa[1], pb[0], pb[1]), fill=c, width=int(sg.get("width", 2)))

    # 12. Screen-space contact pin / impact callouts
    for co in panel.get("callouts", []):
        pr = proj(co["center"])
        if pr:
            r_px = float(co.get("radius_px", 10))
            c = tuple(co.get("color", [80, 255, 120, 255]))
            draw.ellipse((pr[0] - r_px, pr[1] - r_px, pr[0] + r_px, pr[1] + r_px), outline=c, width=2)
            if co.get("dot", False):
                draw.ellipse((pr[0] - 4, pr[1] - 4, pr[0] + 4, pr[1] + 4), fill=c)

    # 13. Optional Z-Y Side Elevation Inset
    if panel.get("inset"):
        ins = panel["inset"]
        iw, ih = int(ins.get("w", 158)), int(ins.get("h", 92))
        ix0, iy0 = pw - iw - 8, ph - ih - 8
        draw.rectangle((ix0, iy0, ix0 + iw, iy0 + ih), fill=(10, 12, 18, 225), outline=(95, 108, 128, 220), width=1)
        z0, z1 = ins.get("z_range", [-6.2, 2.0])
        y0, y1 = ins.get("y_range", [-0.8, 4.6])
        zy = lambda zm, ym: (ix0 + 4 + ((zm - z0) / (z1 - z0)) * (iw - 8), iy0 + 4 + (1.0 - (ym - y0) / (y1 - y0)) * (ih - 8))
        for pl in ins.get("polylines", []):
            pts = [zy(p[0], p[1]) for p in pl["pts"]]
            draw.line(pts, fill=tuple(pl["color"]), width=int(pl.get("width", 2)))
        draw.text((ix0 + 5, iy0 + 3), ins.get("title", "Z-Y Elevation"), fill=(185, 200, 220), font=font_sm)

    # 14. Clean Top-Left Beat Label + Bottom-Left Telemetry Strip
    title = panel.get("title", "")
    hud = panel.get("hud", "")
    if title:
        tw = draw.textlength(title, font=font_lbl)
        draw.rectangle((6, 6, tw + 18, 28), fill=(10, 12, 18, 220), outline=(72, 82, 98, 200))
        draw.text((12, 9), title, fill=(242, 245, 250), font=font_lbl)
    if hud:
        tw2 = draw.textlength(hud, font=font_sm)
        draw.rectangle((6, ph - 22, tw2 + 16, ph - 5), fill=(10, 12, 18, 215))
        draw.text((11, ph - 20), hud, fill=(215, 228, 240), font=font_sm)
    return img


def render_board(spec: dict, out_path: Path) -> None:
    fonts = _load_fonts()
    font_title = fonts[0]
    panels = spec["panels"]
    cols = int(spec.get("cols", min(4, len(panels))))
    rows = int(spec.get("rows", math.ceil(len(panels) / max(1, cols))))
    pw, ph = int(spec.get("panel_w", 512)), int(spec.get("panel_h", 340))
    hdr_h = int(spec.get("header_h", 54))
    canvas = Image.new("RGB", (cols * pw, rows * ph + hdr_h), (12, 14, 20))
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((0, 0, cols * pw, hdr_h), fill=(18, 22, 30))
    draw.text((16, 14), spec.get("title", "Loft Wireframe Storyboard"), fill=(245, 232, 195), font=font_title)
    for i, p in enumerate(panels):
        r, c = divmod(i, cols)
        x0, y0 = c * pw, hdr_h + r * ph
        canvas.paste(render_panel(p, pw, ph, fonts=fonts), (x0, y0))
        draw.rectangle((x0, y0, x0 + pw - 1, y0 + ph - 1), outline=(42, 48, 60), width=1)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "WEBP", quality=92, method=6)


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
