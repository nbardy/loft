#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = [
#     "numpy",
#     "pillow",
# ]
# ///
"""Headless Professional DI Scope Suite & AI Colorist Gate for Loft renders.

Generates a DaVinci Resolve-style 4-up visual Scope Plate PNG (1200x260):
  1. RGB Parade (R, G, B waveforms side-by-side, 0-100 IRE graticule)
  2. Luma Waveform (Rec.709 Y' vs horizontal position, 0-100 IRE)
  3. Hue/Sat Vectorscope (Cb/Cr polar plot with R/Mg/B/Cy/G/Yl 75% targets,
     123 deg skin/copper I-line, dotted 303 deg complementary axis, and
     shadow cyan / highlight amber centroid dots)
  4. False-Color Exposure Map (ARRI IRE zones or Ed Lachman 15-band EL Zone EV)

Plus structured JSON DI telemetry (IRE zones, channel black floor, toe/highlight
drift, split-tone index, vectorscope copper-line error & gamut excursion, CIELab
and OKLab stats, optional mask separation, temporal continuity, and AI colorist
PASS/WARN/FAIL preset gates).

Usage:
  uv run --script tools/loft_scopes.py INPUT.png --out-plate SCOPE.png [--out-json SCOPE.json]
  uv run --script tools/loft_scopes.py --dir out/serenity-studies/cinema-looks/frames --out-dir out/serenity-studies/cinema-looks/scopes
"""
from __future__ import annotations

import argparse
import glob
import json
import math
import os
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

# Precomputed Rec.709 luma weights & graticule constants
_LUMA_W = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)

# Ed Lachman EL Zone 15-band stop edges (EV relative to 0.18 linear 18% gray)
# Bands: <-5.5 (-6), -5, -4, -3, -2, -1, -0.5, 0 (gray), +0.5, +1, +2, +3, +4, +5, >=+5.5 (+6)
_EL_ZONE_EDGES = np.array(
    [-5.5, -4.5, -3.5, -2.5, -1.5, -0.75, -0.25, 0.25, 0.75, 1.5, 2.5, 3.5, 4.5, 5.5],
    dtype=np.float32,
)
_EL_ZONE_COLORS = np.array(
    [
        [24, 10, 48],    # <= -6 EV: deep black-violet
        [52, 22, 132],   # -5 EV: indigo
        [24, 52, 178],   # -4 EV: dark cobalt
        [36, 102, 218],  # -3 EV: royal blue
        [48, 162, 218],  # -2 EV: cyan-blue
        [56, 200, 186],  # -1 EV: teal
        [92, 146, 136],  # -0.5 EV: muted cool-gray
        [128, 130, 132], #  0 EV: neutral 18% gray
        [102, 166, 104], # +0.5 EV: muted sage
        [72, 202, 86],   # +1 EV: green
        [168, 226, 70],  # +2 EV: lime
        [246, 226, 58],  # +3 EV: yellow
        [246, 152, 46],  # +4 EV: orange
        [236, 62, 46],   # +5 EV: crimson red
        [248, 232, 244], # >= +6 EV: near-white clip
    ],
    dtype=np.uint8,
)

# Vectorscope 75% Rec.709 targets
_VS_TARGETS = (
    ("R", (0.75, 0.0, 0.0), (235, 80, 75)),
    ("Mg", (0.75, 0.0, 0.75), (225, 95, 225)),
    ("B", (0.0, 0.0, 0.75), (85, 145, 255)),
    ("Cy", (0.0, 0.75, 0.75), (75, 225, 235)),
    ("G", (0.0, 0.75, 0.0), (85, 235, 115)),
    ("Yl", (0.75, 0.75, 0.0), (240, 225, 85)),
)

_PRESETS = ("neutral_rec709", "serenity_chiaroscuro", "dune_orbital")


def srgb_to_linear(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0.0, 1.0)
    return np.where(
        c <= 0.04045,
        c / 12.92,
        np.power((c + 0.055) / 1.055, 2.4, dtype=np.float32),
    ).astype(np.float32, copy=False)


def linear_to_lab_stats(lin: np.ndarray) -> dict:
    """Fast Rec.709 linear sRGB -> CIELab D65 summary statistics."""
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    X = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
    Y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    Z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883

    def f(t: np.ndarray) -> np.ndarray:
        return np.where(t > 0.008856, np.cbrt(np.maximum(t, 0.0)), 7.787 * t + (16.0 / 116.0))

    fx, fy, fz = f(X), f(Y), f(Z)
    L = 116.0 * fy - 16.0
    a = 500.0 * (fx - fy)
    bb = 200.0 * (fy - fz)
    return {
        "L_mean": round(float(L.mean()), 2),
        "L_std": round(float(L.std()), 2),
        "a_mean": round(float(a.mean()), 2),
        "a_std": round(float(a.std()), 2),
        "b_mean": round(float(bb.mean()), 2),
        "b_std": round(float(bb.std()), 2),
    }


def linear_to_oklab(lin: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Exact Björn Ottosson OKLab D65 transform from linear sRGB."""
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    l = np.cbrt(np.maximum(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 0.0))
    m = np.cbrt(np.maximum(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 0.0))
    s = np.cbrt(np.maximum(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 0.0))
    L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    ok_b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return L, a, ok_b


def oklab_stats_from_planes(L: np.ndarray, a: np.ndarray, ok_b: np.ndarray) -> dict:
    chroma = np.hypot(a, ok_b)
    c50, c95 = np.percentile(chroma, [50.0, 95.0])
    return {
        "L_mean": round(float(L.mean()), 4),
        "L_std": round(float(L.std()), 4),
        "a_mean": round(float(a.mean()), 4),
        "a_std": round(float(a.std()), 4),
        "b_mean": round(float(ok_b.mean()), 4),
        "b_std": round(float(ok_b.std()), 4),
        "chroma_p50": round(float(c50), 4),
        "chroma_p95": round(float(c95), 4),
    }


def _compute_cbcr(rgb01: np.ndarray, luma: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Rec.709 Cb, Cr in [-0.5, 0.5] and normalized polar radius (1.0 == 100% ring)."""
    cb = (rgb01[..., 2] - luma) * (1.0 / 1.8556)
    cr = (rgb01[..., 0] - luma) * (1.0 / 1.5748)
    vec_r = 2.0 * np.hypot(cb, cr)
    return cb, cr, vec_r


def draw_graticule(canvas: np.ndarray, pad_t: int, pad_b: int) -> None:
    h, _, _ = canvas.shape
    span = h - pad_t - pad_b - 1
    major = np.array([62, 72, 88], dtype=np.float32)
    minor = np.array([34, 40, 52], dtype=np.float32)
    for ire in (0, 20, 40, 60, 80, 100):
        y = int(round(pad_t + (1.0 - ire / 100.0) * span))
        col = major if ire in (0, 50, 100) else minor
        canvas[y, :, :] = np.maximum(canvas[y, :, :], col)


def render_waveform_channel(vals: np.ndarray, out_w: int, out_h: int, color: tuple[float, float, float]) -> np.ndarray:
    """Plot 2D density waveform of vals (H, W) in [0, 1] into (out_h, out_w, 3)."""
    H, W = vals.shape
    pad_t, pad_b = 14, 10
    span = out_h - pad_t - pad_b - 1
    xs = (np.arange(W, dtype=np.int32) * out_w // W)
    xs_grid = np.broadcast_to(xs[None, :], (H, W)).ravel()
    ys_grid = (pad_t + np.clip(np.rint((1.0 - vals) * span), 0, span).astype(np.int32)).ravel()
    flat_idx = ys_grid * out_w + xs_grid
    hist = np.bincount(flat_idx, minlength=out_h * out_w).reshape(out_h, out_w).astype(np.float32)
    # Log-compress trace density like a CRT / Resolve scope
    denom = max(float(np.log1p(H * 0.22)), 1e-4)
    norm = np.clip(np.log1p(hist * 1.4) / denom, 0.0, 1.0)
    img = np.full((out_h, out_w, 3), np.array([10.0, 13.0, 18.0], dtype=np.float32))
    draw_graticule(img, pad_t, pad_b)
    col = np.array(color, dtype=np.float32)
    img += norm[..., None] * col[None, None, :]
    return np.clip(img, 0, 255).astype(np.uint8)


def render_parade(rgb01: np.ndarray, out_w: int, out_h: int) -> np.ndarray:
    cw = out_w // 3
    r = render_waveform_channel(rgb01[..., 0], cw, out_h, (255.0, 72.0, 62.0))
    g = render_waveform_channel(rgb01[..., 1], cw, out_h, (72.0, 245.0, 118.0))
    b = render_waveform_channel(rgb01[..., 2], out_w - 2 * cw, out_h, (74.0, 152.0, 255.0))
    out = np.concatenate([r, g, b], axis=1)
    out[:, cw - 1 : cw + 1, :] = (42, 48, 60)
    out[:, 2 * cw - 1 : 2 * cw + 1, :] = (42, 48, 60)
    return out


def render_vectorscope(
    rgb01: np.ndarray,
    cb: np.ndarray,
    cr: np.ndarray,
    size: int,
    sh_centroid: tuple[float, float] | None = None,
    hi_centroid: tuple[float, float] | None = None,
) -> np.ndarray:
    """Rec.709 Cb/Cr Vectorscope with 75% targets, 123 deg I-line, dotted 303 deg axis & centroids."""
    cx = size * 0.5
    cy = size * 0.5
    rad = size * 0.43

    px = np.clip(np.rint(cx + cb * 2.0 * rad), 0, size - 1).astype(np.int32).ravel()
    py = np.clip(np.rint(cy - cr * 2.0 * rad), 0, size - 1).astype(np.int32).ravel()
    idx = py * size + px
    n_bins = size * size
    hist_n = np.bincount(idx, minlength=n_bins).reshape(size, size).astype(np.float32)
    hist_r = np.bincount(idx, weights=rgb01[..., 0].ravel(), minlength=n_bins).reshape(size, size).astype(np.float32)
    hist_g = np.bincount(idx, weights=rgb01[..., 1].ravel(), minlength=n_bins).reshape(size, size).astype(np.float32)
    hist_b = np.bincount(idx, weights=rgb01[..., 2].ravel(), minlength=n_bins).reshape(size, size).astype(np.float32)

    img = Image.new("RGB", (size, size), (10, 13, 18))
    dr = ImageDraw.Draw(img)
    for frac, col in ((1.0, (44, 52, 66)), (0.75, (36, 44, 58)), (0.5, (28, 34, 46)), (0.25, (24, 30, 40))):
        rr = rad * frac
        dr.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=col, width=1)
    dr.line((cx - rad, cy, cx + rad, cy), fill=(32, 38, 50), width=1)
    dr.line((cx, cy - rad, cx, cy + rad), fill=(32, 38, 50), width=1)

    # Warm skin/copper I-line (123 deg)
    ang_i = math.radians(123.0)
    dr.line((cx, cy, cx + math.cos(ang_i) * rad, cy - math.sin(ang_i) * rad), fill=(122, 82, 44), width=1)

    # Complementary cyan/slate axis (303 deg), dotted
    ang_c = math.radians(303.0)
    dx_c, dy_c = math.cos(ang_c), -math.sin(ang_c)
    step = 7.0
    dash = 3.5
    d = 6.0
    while d < rad:
        d1 = min(d + dash, rad)
        dr.line((cx + dx_c * d, cy + dy_c * d, cx + dx_c * d1, cy + dy_c * d1), fill=(58, 118, 136), width=1)
        d += step

    # Rec.709 75% targets
    for name, (tr, tg, tb), tcol in _VS_TARGETS:
        ty = 0.2126 * tr + 0.7152 * tg + 0.0722 * tb
        tcb = (tb - ty) / 1.8556
        tcr = (tr - ty) / 1.5748
        tx = cx + tcb * 2.0 * rad
        ty_p = cy - tcr * 2.0 * rad
        dr.rectangle((tx - 4, ty_p - 4, tx + 4, ty_p + 4), outline=tcol, width=1)
        dr.text((tx + 6, ty_p - 5), name, fill=tcol)

    base = np.asarray(img, dtype=np.float32)
    mask = hist_n > 0
    inv_n = np.where(mask, 1.0 / np.maximum(hist_n, 1.0), 0.0)
    avg_r = hist_r * inv_n
    avg_g = hist_g * inv_n
    avg_b = hist_b * inv_n
    mx = np.maximum(np.maximum(avg_r, avg_g), np.maximum(avg_b, 1e-4))
    boost = np.minimum(1.0 / mx, 2.2)
    gain = np.clip(np.log1p(hist_n * 0.9) / 4.2, 0.0, 1.0)
    trace = np.stack([avg_r * boost, avg_g * boost, avg_b * boost], axis=-1) * 245.0
    comp = np.clip(base * (1.0 - gain[..., None] * 0.6) + trace * gain[..., None], 0, 255).astype(np.uint8)

    # Overlay subtle shadow (cyan) and highlight (amber) centroid dots cleanly on top
    out_img = Image.fromarray(comp, "RGB")
    dr_top = ImageDraw.Draw(out_img)
    for centroid, fill_col in ((sh_centroid, (78, 228, 240)), (hi_centroid, (255, 192, 92))):
        if centroid is None:
            continue
        c_cb, c_cr = centroid
        px_c = max(5.0, min(size - 6.0, cx + c_cb * 2.0 * rad))
        py_c = max(5.0, min(size - 6.0, cy - c_cr * 2.0 * rad))
        dr_top.ellipse((px_c - 4, py_c - 4, px_c + 4, py_c + 4), fill=fill_col, outline=(10, 13, 18), width=1)
    return np.asarray(out_img, dtype=np.uint8)


def render_false_color(
    ire: np.ndarray,
    lin: np.ndarray,
    out_w: int,
    out_h: int,
    mode: str = "arri",
) -> np.ndarray:
    """False-color exposure map: ARRI IRE zones or Ed Lachman 15-band EL Zone EV."""
    if mode == "el_zone":
        y_lin = lin[..., 0] * _LUMA_W[0] + lin[..., 1] * _LUMA_W[1] + lin[..., 2] * _LUMA_W[2]
        ev = np.log2(np.maximum(y_lin, 1e-6) / 0.18)
        band = np.searchsorted(_EL_ZONE_EDGES, ev, side="right")
        fc = _EL_ZONE_COLORS[band]
    else:
        edges = np.array([2.5, 8.0, 18.0, 38.0, 56.0, 72.0, 86.0, 96.0], dtype=np.float32)
        palette = np.array(
            [
                [55, 16, 115],   # <2.5 IRE: crushed black (purple)
                [28, 62, 175],   # 2.5-8: deep shadow (cobalt)
                [48, 128, 185],  # 8-18: shadow toe (cyan-blue)
                [88, 94, 102],   # 18-38: low-midtone (slate)
                [62, 182, 92],   # 38-56: key midtone (green)
                [150, 154, 160], # 56-72: upper midtone (light gray)
                [235, 145, 170], # 72-86: bright highlight (pink)
                [242, 212, 62],  # 86-96: hot shoulder (yellow)
                [240, 48, 42],   # >=96: clip (red)
            ],
            dtype=np.uint8,
        )
        fc = palette[np.searchsorted(edges, ire, side="right")]
    im = Image.fromarray(fc, "RGB").resize((out_w, out_h), Image.Resampling.BILINEAR)
    return np.asarray(im, dtype=np.uint8)


def _eval_gates(preset: str, telemetry: dict) -> tuple[dict, list[str]]:
    """Evaluate quantitative PASS/WARN/FAIL gates & AI colorist diagnostics (§5.2)."""
    checks: list[dict] = []
    diags: list[str] = []

    def add_check(name: str, val: float | None, target: str, status: str, tip: str | None = None) -> None:
        checks.append({"name": name, "value": val, "target": target, "status": status})
        if status in ("WARN", "FAIL") and tip and tip not in diags:
            diags.append(tip)

    clip_hi = telemetry["pct_clip_hi_any"]
    ch_clip = telemetry["channel_clip_hi_pct"]
    toe_br = telemetry["toe_drift_b_minus_r_ire"]
    toe_p02 = telemetry["ire_p02"]
    copper_err = telemetry["copper_line_err_deg"]
    oob100 = telemetry["pct_outside_100_gamut"]
    sb = telemetry.get("subject_background")
    temp = telemetry.get("temporal")

    fg_crushed = sb["fg_crushed_lt3_pct"] if sb is not None else telemetry["pct_crushed_lt3"]
    crush_name = "fg_crushed_lt3_pct" if sb is not None else "frame_crushed_lt3_pct"
    delta_ire = sb["delta_ire_p50"] if sb is not None else None

    clip_tip = "Lower Lens[0].x by 0.85-0.92x (-0.12 to -0.22 EV) or raise highlight rolloff."
    if ch_clip["r"] > max(ch_clip["g"], ch_clip["b"]) * 2.0 + 0.5:
        clip_tip = "Saturated red emitter clipping: raise AgX inset / bone-ivory shoulder desat; do not crush global exposure."

    def check_upper(name: str, val: float, pass_max: float, warn_max: float, unit: str, tip: str) -> None:
        status = "PASS" if val <= pass_max else ("WARN" if val <= warn_max else "FAIL")
        add_check(name, val, f"<= {pass_max}{unit}", status, tip)

    def check_lower(name: str, val: float | None, pass_min: float, warn_min: float, unit: str, tip: str) -> None:
        if val is None:
            add_check(name, None, f">= {pass_min}{unit}", "SKIP", None)
            return
        status = "PASS" if val >= pass_min else ("WARN" if val >= warn_min else "FAIL")
        add_check(name, val, f">= {pass_min}{unit}", status, tip)

    def check_range(name: str, val: float, lo: float, hi: float, margin: float, unit: str, tip_lo: str, tip_hi: str) -> None:
        if lo <= val <= hi:
            status, tip = "PASS", None
        elif (lo - margin) <= val <= (hi + margin):
            status, tip = "WARN", (tip_lo if val < lo else tip_hi)
        else:
            status, tip = "FAIL", (tip_lo if val < lo else tip_hi)
        add_check(name, val, f"[{lo:+.1f}, {hi:+.1f}]{unit}", status, tip)

    sep_tip = "Raise sunScale +10-15% or apply Stage A hero trim; cut broadScale / horizonHaze."
    toe_lo_tip = "Shadows too warm/magenta: raise zenithFill slightly or nudge shadow OKLab primitive toward 258 deg."
    toe_hi_tip = "Over-tinted blue shadows: lower toeLift -0.20 or zenithFill -0.03."
    crush_tip = "Crushed black floor: raise toeLift +0.20 or nadirFill +0.05."
    copper_tip = "Warm alloy drifts off skin/copper line: rotate warm OKLab GLUT primitive toward 123 deg (h_OK ~ 52 deg)."
    oob_tip = "High chroma exceeds 100% Rec.709 gamut ring: apply highlight/purity compression before DRT."

    if preset == "neutral_rec709":
        check_upper("clip_hi_any_pct", clip_hi, 0.5, 1.0, "%", clip_tip)
        check_upper(crush_name, fg_crushed, 5.0, 10.0, "%", crush_tip)
        check_range("toe_drift_b_minus_r_ire", toe_br, -0.8, 0.8, 0.6, " IRE", toe_lo_tip, toe_hi_tip)
        check_lower("subject_bg_delta_ire_p50", delta_ire, 10.0, 7.0, " IRE", sep_tip)
    elif preset == "serenity_chiaroscuro":
        check_upper("clip_hi_any_pct", clip_hi, 1.5, 2.5, "%", clip_tip)
        check_upper(crush_name, fg_crushed, 15.0, 22.0, "%", crush_tip)
        check_range("toe_drift_b_minus_r_ire", toe_br, 0.2, 2.8, 1.2, " IRE", toe_lo_tip, toe_hi_tip)
        if copper_err is None:
            add_check("copper_line_err_deg", None, "<= 10.0 deg", "SKIP", None)
        else:
            check_upper("copper_line_err_deg", copper_err, 10.0, 14.0, " deg", copper_tip)
        check_lower("subject_bg_delta_ire_p50", delta_ire, 18.0, 12.0, " IRE", sep_tip)
        check_upper("pct_outside_100_gamut", oob100, 0.10, 0.35, "%", oob_tip)
    elif preset == "dune_orbital":
        check_upper("clip_hi_any_pct", clip_hi, 1.0, 1.8, "%", clip_tip)
        check_upper(crush_name, fg_crushed, 18.0, 25.0, "%", crush_tip)
        check_range("toe_p02_ire", toe_p02, 1.5, 5.5, 1.0, " IRE", crush_tip, "Shadows milky/lifted: deepen black floor or lower toeLift.")
        check_range("toe_drift_b_minus_r_ire", toe_br, 0.8, 3.5, 1.0, " IRE", toe_lo_tip, toe_hi_tip)
        check_lower("subject_bg_delta_ire_p50", delta_ire, 22.0, 15.0, " IRE", sep_tip)
        if temp is None:
            add_check("temporal_delta_toe_ire", None, "<= 0.8 IRE", "SKIP", None)
        else:
            check_upper(
                "temporal_delta_toe_ire",
                abs(temp["delta_toe_b_minus_r_ire"]),
                0.8,
                1.5,
                " IRE",
                "Lock Lens[0].x per shot; match mid_p50_ire and toe_drift_b_minus_r_ire to hero anchor.",
            )
    else:
        raise ValueError(f"Unknown preset: {preset}")

    statuses = {c["status"] for c in checks}
    verdict = "FAIL" if "FAIL" in statuses else ("WARN" if "WARN" in statuses else "PASS")
    return {"preset": preset, "verdict": verdict, "checks": checks}, diags


def _load_rgb01(path: str) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float32) * (1.0 / 255.0)


def _quick_prev_stats(prev_path: str) -> tuple[float, float, tuple[float, float, float]]:
    arr = _load_rgb01(prev_path)
    luma = arr[..., 0] * _LUMA_W[0] + arr[..., 1] * _LUMA_W[1] + arr[..., 2] * _LUMA_W[2]
    ire = luma * 100.0
    p05, p50 = np.percentile(ire, [5.0, 50.0])
    sh_m = ire <= max(float(p05), 1.0)
    toe_r = float(arr[..., 0][sh_m].mean() * 100.0)
    toe_b = float(arr[..., 2][sh_m].mean() * 100.0)
    ok_L, ok_a, ok_b = linear_to_oklab(srgb_to_linear(arr))
    return float(p50), toe_b - toe_r, (float(ok_L.mean()), float(ok_a.mean()), float(ok_b.mean()))


def analyze_image(
    path: str,
    out_plate: str | None = None,
    out_json: str | None = None,
    false_color: str = "arri",
    mask_path: str | None = None,
    prev_path: str | None = None,
    preset: str | None = None,
) -> dict:
    arr = _load_rgb01(path)
    H, W, _ = arr.shape
    r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]
    luma = r * _LUMA_W[0] + g * _LUMA_W[1] + b * _LUMA_W[2]
    ire = luma * 100.0
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    sat_mask = mx > 0.05
    sat = np.where(mx > 0.025, (mx - mn) / np.maximum(mx, 1e-4), 0.0)

    # Single-pass percentiles
    p02, p05, p10, p50, p90, p95, p99 = (float(v) for v in np.percentile(ire, [2.0, 5.0, 10.0, 50.0, 90.0, 95.0, 99.0]))

    # Darkest 5% channel floor (diagnoses blue/teal/grey toe lift immediately)
    sh_m = ire <= max(p05, 1.0)
    toe_ire = [round(float(arr[..., c][sh_m].mean() * 100.0), 2) for c in range(3)]
    toe_spread = round(max(toe_ire) - min(toe_ire), 2)
    toe_drift_b_minus_r = round(toe_ire[2] - toe_ire[0], 2)

    # Highlight p98 per channel & split-tone index
    hi_p98 = [round(float(np.percentile(arr[..., c], 98.0) * 100.0), 2) for c in range(3)]
    hi_drift_r_minus_b = round(hi_p98[0] - hi_p98[2], 2)
    split_tone_index = round(0.5 * (toe_drift_b_minus_r + hi_drift_r_minus_b), 2)

    # Channel highlight clip percentages (>=96 IRE)
    ch_clip = {
        "r": round(float((r >= 0.96).mean() * 100.0), 3),
        "g": round(float((g >= 0.96).mean() * 100.0), 3),
        "b": round(float((b >= 0.96).mean() * 100.0), 3),
    }
    pct_clip_hi_any = round(float((mx >= 0.96).mean() * 100.0), 3)

    # Vectorscope Cb/Cr telemetry
    cb, cr, vec_r = _compute_cbcr(arr, luma)
    pct_outside_75_box = round(float((vec_r > 0.75).mean() * 100.0), 3)
    pct_outside_100_gamut = round(float((vec_r > 1.0).mean() * 100.0), 3)

    # Warm cluster angle vs 123 deg skin/copper I-line (chroma-weighted circular mean)
    ang_deg = (np.degrees(np.arctan2(cr, cb)) + 360.0) % 360.0
    warm_m = (ang_deg >= 60.0) & (ang_deg <= 185.0) & (vec_r >= 0.06) & (ire >= 10.0) & (ire <= 92.0)
    if int(warm_m.sum()) >= 16:
        w = vec_r[warm_m]
        w_cb = float((cb[warm_m] * w).sum())
        w_cr = float((cr[warm_m] * w).sum())
        warm_cluster_angle_deg: float | None = round((math.degrees(math.atan2(w_cr, w_cb)) + 360.0) % 360.0, 2)
        copper_line_err_deg: float | None = round(abs((warm_cluster_angle_deg - 123.0 + 180.0) % 360.0 - 180.0), 2)
    else:
        warm_cluster_angle_deg = None
        copper_line_err_deg = None

    # Shadow / highlight centroids for Vectorscope overlay
    hi_m = ire >= max(p95, 50.0)
    if not hi_m.any():
        hi_m = ire >= p90
    sh_centroid = (float(cb[sh_m].mean()), float(cr[sh_m].mean())) if sh_m.any() else None
    hi_centroid = (float(cb[hi_m].mean()), float(cr[hi_m].mean())) if hi_m.any() else None

    # Linearize once for CIELab, OKLab, and EL Zone false color
    lin = srgb_to_linear(arr)
    ok_L, ok_a, ok_b = linear_to_oklab(lin)
    oklab_stats = oklab_stats_from_planes(ok_L, ok_a, ok_b)

    sat_vals = sat[sat_mask]
    telemetry: dict = {
        "file": os.path.basename(path),
        "ire_mean": round(float(ire.mean()), 2),
        "ire_p02": round(p02, 2),
        "ire_p05": round(p05, 2),
        "ire_p10": round(p10, 2),
        "ire_p50": round(p50, 2),
        "ire_p90": round(p90, 2),
        "ire_p99": round(p99, 2),
        "pct_crushed_lt2": round(float((ire < 2.0).mean() * 100.0), 2),
        "pct_crushed_lt3": round(float((ire < 3.0).mean() * 100.0), 2),
        "pct_shadow_2_18": round(float(((ire >= 2.0) & (ire < 18.0)).mean() * 100.0), 2),
        "pct_mid_18_60": round(float(((ire >= 18.0) & (ire < 60.0)).mean() * 100.0), 2),
        "pct_hi_60_95": round(float(((ire >= 60.0) & (ire < 95.0)).mean() * 100.0), 2),
        "pct_clip_gt96": round(float((ire >= 96.0).mean() * 100.0), 3),
        "pct_clip_hi_any": pct_clip_hi_any,
        "channel_clip_hi_pct": ch_clip,
        "toe_rgb_ire": toe_ire,
        "toe_chroma_spread_ire": toe_spread,
        "toe_drift_b_minus_r_ire": toe_drift_b_minus_r,
        "hi_rgb_p98_ire": hi_p98,
        "hi_drift_r_minus_b_ire": hi_drift_r_minus_b,
        "split_tone_index": split_tone_index,
        "warm_cluster_angle_deg": warm_cluster_angle_deg,
        "copper_line_err_deg": copper_line_err_deg,
        "pct_outside_75_box": pct_outside_75_box,
        "pct_outside_100_gamut": pct_outside_100_gamut,
        "sat_mean": round(float(sat_vals.mean()), 3) if sat_vals.size else 0.0,
        "sat_p90": round(float(np.percentile(sat_vals, 90.0)), 3) if sat_vals.size else 0.0,
        "lab": linear_to_lab_stats(lin),
        "oklab": oklab_stats,
        "false_color_mode": false_color,
    }

    if mask_path:
        m_img = Image.open(mask_path).convert("L")
        if m_img.size != (W, H):
            m_img = m_img.resize((W, H), Image.Resampling.NEAREST)
        fg = np.asarray(m_img, dtype=np.uint8) >= 128
        bg = ~fg
        fg_ire_p50 = round(float(np.percentile(ire[fg], 50.0)), 2) if fg.any() else None
        bg_ire_p50 = round(float(np.percentile(ire[bg], 50.0)), 2) if bg.any() else None
        delta_ire_p50 = round(fg_ire_p50 - bg_ire_p50, 2) if (fg_ire_p50 is not None and bg_ire_p50 is not None) else None
        if fg.any() and bg.any():
            dL = float(ok_L[fg].mean() - ok_L[bg].mean())
            da = float(ok_a[fg].mean() - ok_a[bg].mean())
            db = float(ok_b[fg].mean() - ok_b[bg].mean())
            oklab_sep: float | None = round(math.sqrt(dL * dL + da * da + db * db), 4)
        else:
            oklab_sep = None
        telemetry["subject_background"] = {
            "fg_coverage_pct": round(float(fg.mean() * 100.0), 2),
            "fg_ire_p50": fg_ire_p50,
            "bg_ire_p50": bg_ire_p50,
            "delta_ire_p50": delta_ire_p50,
            "oklab_sep_delta_e": oklab_sep,
            "fg_crushed_lt3_pct": round(float((ire[fg] < 3.0).mean() * 100.0), 2) if fg.any() else 0.0,
        }

    if prev_path:
        prev_p50, prev_toe_br, prev_ok = _quick_prev_stats(prev_path)
        dL = oklab_stats["L_mean"] - prev_ok[0]
        da = oklab_stats["a_mean"] - prev_ok[1]
        db = oklab_stats["b_mean"] - prev_ok[2]
        telemetry["temporal"] = {
            "prev_file": os.path.basename(prev_path),
            "delta_ire_p50": round(telemetry["ire_p50"] - prev_p50, 2),
            "delta_toe_b_minus_r_ire": round(toe_drift_b_minus_r - prev_toe_br, 2),
            "delta_oklab_mean_e": round(math.sqrt(dL * dL + da * da + db * db), 4),
        }

    if preset:
        gates, diagnostics = _eval_gates(preset, telemetry)
        telemetry["gates"] = gates
        telemetry["diagnostics"] = diagnostics

    if out_plate:
        ph = 230
        parade = render_parade(arr, 345, ph)
        wave = render_waveform_channel(luma, 295, ph, (220.0, 232.0, 245.0))
        vec = render_vectorscope(arr, cb, cr, ph, sh_centroid=sh_centroid, hi_centroid=hi_centroid)
        fc = render_false_color(ire, lin, 300, ph, mode=false_color)
        fc_title = "FALSE-COLOR (EL ZONE EV)" if false_color == "el_zone" else "FALSE-COLOR IRE"

        # Crisp 1-row 4-panel horizontal DI scope strip (1200x260)
        plate = Image.new("RGB", (1200, ph + 30), (8, 10, 15))
        dr = ImageDraw.Draw(plate)
        x0 = 6
        panels = (
            ("RGB PARADE (0-100 IRE)", parade, 345),
            ("LUMA WAVEFORM", wave, 295),
            ("VECTORSCOPE (75% BOX)", vec, ph),
            (fc_title, fc, 300),
        )
        for title, p_arr, w_pan in panels:
            dr.text((x0 + 4, 6), title, fill=(175, 190, 212))
            plate.paste(Image.fromarray(p_arr), (x0, 24))
            dr.rectangle((x0, 24, x0 + w_pan - 1, 24 + ph - 1), outline=(36, 44, 60), width=1)
            x0 += w_pan + 8

        os.makedirs(os.path.dirname(os.path.abspath(out_plate)), exist_ok=True)
        plate.save(out_plate)

    if out_json:
        os.makedirs(os.path.dirname(os.path.abspath(out_json)), exist_ok=True)
        with open(out_json, "w") as fh:
            json.dump(telemetry, fh, indent=2)
    return telemetry


def main() -> None:
    ap = argparse.ArgumentParser(description="Loft Headless DI Scopes (Parade, Waveform, Vectorscope, False-Color)")
    ap.add_argument("input", nargs="?", help="Input PNG image")
    ap.add_argument("--out-plate", help="Output 4-up DI Scope Plate PNG")
    ap.add_argument("--out-json", help="Output telemetry JSON")
    ap.add_argument("--dir", help="Batch directory of PNG frames")
    ap.add_argument("--out-dir", help="Batch output directory for scope plates + scopes.json")
    ap.add_argument("--false-color", choices=("arri", "el_zone"), default="arri", help="False-color mode (default: arri)")
    ap.add_argument("--mask", help="Optional foreground mask PNG (FG >= 128) for subject/background separation")
    ap.add_argument("--prev", help="Optional previous frame PNG for shot-to-shot temporal continuity")
    ap.add_argument("--preset", choices=_PRESETS, help="Optional AI colorist gate preset")
    args = ap.parse_args()

    if args.dir:
        out_dir = args.out_dir or os.path.join(args.dir, "../scopes")
        os.makedirs(out_dir, exist_ok=True)
        summary = {}
        for png in sorted(glob.glob(os.path.join(args.dir, "*.png"))):
            stem = Path(png).stem
            plate = os.path.join(out_dir, f"{stem}_scopes.png")
            summary[stem] = analyze_image(
                png,
                out_plate=plate,
                false_color=args.false_color,
                mask_path=args.mask,
                prev_path=args.prev,
                preset=args.preset,
            )
        with open(os.path.join(out_dir, "scopes.json"), "w") as fh:
            json.dump(summary, fh, indent=2)
        print(f"Generated {len(summary)} DI scope plates in {out_dir}")
    elif args.input:
        res = analyze_image(
            args.input,
            out_plate=args.out_plate,
            out_json=args.out_json,
            false_color=args.false_color,
            mask_path=args.mask,
            prev_path=args.prev,
            preset=args.preset,
        )
        print(json.dumps(res, indent=2))
    else:
        ap.error("Provide an input PNG or --dir")


if __name__ == "__main__":
    main()
