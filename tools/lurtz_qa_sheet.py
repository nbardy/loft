#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the Lurtz Target vs. Live Loft GPU 4x4 QA plate and JSON metrics report.

Outputs:
  - out/expedition_8h_heads/plates/lurtz_v5_target_vs_loft.png
  - out/photoskin_lurtz/lurtz_v5_qa_report.json

Usage:
  uv run --no-project --with pillow --with numpy python tools/lurtz_qa_sheet.py \
      --root /Users/nicholasbardy/git/loft
"""

from __future__ import annotations

import argparse
import json
from collections import deque
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw, ImageFont

EXPRESSIONS = ("neutral", "snarl", "howl", "yell")

# Exact Live Loft camera constants from scenes/lurtz_hero/common_abi.wgsl
# and stdlib/character/portrait_lens.wgsl (85mm portrait lens, 36x24mm sensor).
LIVE_CAMERA_DIST_MM = 1260.0
LIVE_CAMERA_TARGET_Z_MM = 60.0
LIVE_FACE_SURFACE_Z_MM = 132.0  # approximate anterior lip/brow plane
LIVE_FOCAL_MM = 85.0
LIVE_SENSOR_H_MM = 24.0


def live_mm_per_px(img_h: int, plane_z_mm: float = LIVE_FACE_SURFACE_Z_MM) -> float:
    """Return physical mm per vertical pixel at the requested world Z plane."""
    dist_mm = LIVE_CAMERA_DIST_MM - (plane_z_mm - LIVE_CAMERA_TARGET_Z_MM)
    tan_half_fov_y = 0.5 * LIVE_SENSOR_H_MM / LIVE_FOCAL_MM
    view_h_mm = 2.0 * dist_mm * tan_half_fov_y
    return view_h_mm / float(img_h)


def load_rgb(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)


def srgb_to_linear(srgb_01: np.ndarray) -> np.ndarray:
    c = np.clip(srgb_01, 0.0, 1.0)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_luma(srgb_255: np.ndarray) -> np.ndarray:
    lin = srgb_to_linear(srgb_255 / 255.0)
    return 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]


def srgb_to_lab(srgb_255: np.ndarray) -> np.ndarray:
    """Convert sRGB [0, 255] array (..., 3) to CIE L*a*b* (D65)."""
    lin = srgb_to_linear(srgb_255 / 255.0)
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
    y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.00000
    z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883

    eps = (6.0 / 29.0) ** 3
    kappa = (29.0 / 3.0) ** 2 / 3.0

    def f(t: np.ndarray) -> np.ndarray:
        return np.where(t > eps, np.cbrt(np.maximum(t, 0.0)), kappa * t + 4.0 / 29.0)

    fx, fy, fz = f(x), f(y), f(z)
    L = 116.0 * fy - 16.0
    a = 500.0 * (fx - fy)
    b_ch = 200.0 * (fy - fz)
    return np.stack([L, a, b_ch], axis=-1)


def largest_connected_component(mask: np.ndarray, scale: int = 4) -> np.ndarray:
    """Keep largest foreground component via downsampled BFS to remove specks."""
    h, w = mask.shape
    sh, sw = h // scale, w // scale
    small = mask.reshape(sh, scale, sw, scale).mean(axis=(1, 3)) > 0.35
    visited = np.zeros_like(small, dtype=bool)
    best_count = 0
    best_comp = np.zeros_like(small, dtype=bool)

    for y0 in range(sh):
        for x0 in range(sw):
            if not small[y0, x0] or visited[y0, x0]:
                continue
            q: deque[tuple[int, int]] = deque([(y0, x0)])
            visited[y0, x0] = True
            coords = [(y0, x0)]
            while q:
                y, x = q.popleft()
                for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                    if 0 <= ny < sh and 0 <= nx < sw and small[ny, nx] and not visited[ny, nx]:
                        visited[ny, nx] = True
                        q.append((ny, nx))
                        coords.append((ny, nx))
            if len(coords) > best_count:
                best_count = len(coords)
                best_comp = np.zeros_like(small, dtype=bool)
                for cy, cx in coords:
                    best_comp[cy, cx] = True

    up = np.repeat(np.repeat(best_comp, scale, axis=0), scale, axis=1)
    # Trim or pad if h/w not exact multiple of scale
    out = np.zeros_like(mask, dtype=bool)
    mh, mw = min(h, up.shape[0]), min(w, up.shape[1])
    out[:mh, :mw] = up[:mh, :mw] & mask[:mh, :mw]
    # Horizontal fill per row closes interior shadow crevices in the silhouette.
    filled = np.zeros_like(mask, dtype=bool)
    for y in range(h):
        xs = np.where(out[y])[0]
        if xs.size >= 2:
            filled[y, xs[0] : xs[-1] + 1] = True
    return filled


def segment_clay_foreground(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Segment uniform/gradient studio-grey clay portrait foreground mask."""
    h, w, _ = rgb.shape
    rows = []
    vals = []
    # Upper 52% margins are pure studio backdrop on both Target and Live clay.
    max_y = int(0.52 * h)
    margin = max(12, w // 48)
    for y in range(max_y):
        strip = np.concatenate([rgb[y, :margin, :], rgb[y, w - margin :, :]], axis=0)
        if float(strip.std()) < 5.0:
            rows.append(y)
            vals.append(np.median(strip, axis=0))
    if len(rows) < 20:
        bg_val = np.median(rgb[:24, :64, :], axis=(0, 1))
        bg_row = np.broadcast_to(bg_val[None, :], (h, 3)).astype(np.float32)
    else:
        r_arr = np.asarray(rows, dtype=np.float32)
        v_arr = np.asarray(vals, dtype=np.float32)
        yy = np.arange(h, dtype=np.float32)
        bg_row = np.zeros((h, 3), dtype=np.float32)
        for c in range(3):
            # Robust slope clamp: Live clay bg is flat; Target has slight gradient.
            slope, intercept = np.polyfit(r_arr, v_arr[:, c], 1)
            slope = float(np.clip(slope, -0.02, 0.02))
            bg_row[:, c] = slope * yy + intercept

    dist = np.linalg.norm(rgb - bg_row[:, None, :], axis=2)
    raw = dist > 11.0
    # Clear tiny 2px edge artifacts at very top border.
    raw[:8, :] &= dist[:8, :] > 20.0
    mask = largest_connected_component(raw, scale=4)
    return mask, bg_row


def extract_head_geometry(mask: np.ndarray, rgb: np.ndarray) -> dict[str, Any]:
    """Derive crown, ears, neck waist, chin estimate, and head-only mask."""
    h, w = mask.shape
    widths = mask.sum(axis=1)
    # Require sustained width >= 30px to reject stray dust specks at top edge.
    valid = np.where(widths >= 30)[0]
    crown_y = int(valid[0])

    # Collar/shoulder flare starts where silhouette width jumps steeply past 72% of frame.
    # Search for the narrowest neck waist between 52% and 74% down the frame.
    w_lo, w_hi = int(0.50 * h), int(0.73 * h)
    waist_slice = widths[w_lo:w_hi]
    neck_waist_y = int(w_lo + np.argmin(waist_slice))
    # Find the true bottom of the chin (NOT the mentolabial groove under the lower lip).
    # Scan the midline luminance profile downward from 62%..84% of frame height for the deep
    # submental neck shadow minimum below the lit chin pad, then step back to the steepest
    # downward luminance drop exiting that bright chin pad.
    gray_255 = rgb.mean(axis=2)
    c_x0, c_x1 = int(0.45 * w), int(0.55 * w)
    col_profile = gray_255[:, c_x0:c_x1].mean(axis=1)
    # Smooth slightly with a 9px box kernel to avoid micro-wrinkle spikes.
    col_smooth = np.convolve(col_profile, np.ones(9, dtype=np.float32) / 9.0, mode="same")

    # Pick the chin-pad ridge in 62%..76% of frame height (avoids lower lip above and lit neck below).
    p_lo, p_hi = int(0.62 * h), int(0.76 * h)
    win_max = float(col_smooth[p_lo:p_hi].max())
    ridge_rows = np.where(col_smooth[p_lo:p_hi] >= 0.78 * win_max)[0]
    chin_peak_y = int(p_lo + (ridge_rows[-1] if ridge_rows.size else np.argmax(col_smooth[p_lo:p_hi])))
    # Submental shadow sits below chin peak; clamp before deep collar creases (> 79% of frame).
    s_lo = min(int(0.78 * h), chin_peak_y + 6)
    s_hi = min(int(0.80 * h), chin_peak_y + 95)
    dy = np.diff(col_smooth[s_lo:s_hi])
    chin_y = int(s_lo + np.argmin(dy)) if dy.size >= 2 else chin_peak_y

    # Ensure head_cut_y excludes collar/shoulders while retaining the full chin.
    head_cut_y = max(neck_waist_y, chin_y)
    head_mask = mask.copy()
    head_mask[head_cut_y:, :] = False

    # Head horizontal bounds from head_mask above neck waist (includes ears).
    ys_h, xs_h = np.where(head_mask)
    x_min, x_max = int(xs_h.min()), int(xs_h.max())
    head_h = max(1, chin_y - crown_y)
    y_forehead = min(h - 1, crown_y + int(0.24 * head_h))
    y_temple = min(h - 1, crown_y + int(0.36 * head_h))
    y_ear = int(np.argmax(widths[: max(1, neck_waist_y)]))
    y_jaw = min(h - 1, crown_y + int(0.80 * head_h))
    ear_width = int(widths[y_ear])
    forehead_width = int(widths[y_forehead])
    temple_width = int(widths[y_temple])
    jaw_width = int(widths[y_jaw])

    # Midline average across forehead, temple, cheek, and jaw spans (ignores hair asymmetry).
    mids = []
    for frac in (0.24, 0.36, 0.62, 0.78):
        yr = min(h - 1, crown_y + int(frac * head_h))
        xs_r = np.where(head_mask[yr])[0]
        if xs_r.size:
            mids.append(0.5 * float(xs_r[0] + xs_r[-1]))
    face_cx = float(np.median(mids)) if mids else float(0.5 * (x_min + x_max))
    core_w = float(np.median([forehead_width, temple_width, jaw_width]))

    return {
        "mask": head_mask,
        "crown_y": crown_y,
        "chin_y": chin_y,
        "neck_waist_y": neck_waist_y,
        "head_cut_y": head_cut_y,
        "x_min": x_min,
        "x_max": x_max,
        "face_cx": face_cx,
        "head_height_px": int(head_h),
        "ear_width_px": ear_width,
        "forehead_width_px": forehead_width,
        "temple_width_px": temple_width,
        "jaw_width_px": jaw_width,
        "core_width_px": round(core_w, 2),
        "core_width_to_height": round(core_w / float(head_h), 4),
        "ear_width_to_height": round(ear_width / float(head_h), 4),
    }


def mask_iou(a: np.ndarray, b: np.ndarray) -> float:
    inter = int(np.logical_and(a, b).sum())
    union = int(np.logical_or(a, b).sum())
    return float(inter / union) if union > 0 else 0.0


def mask_stats(pred: np.ndarray, target: np.ndarray) -> dict[str, float]:
    inter = float(np.logical_and(pred, target).sum())
    union = float(np.logical_or(pred, target).sum())
    ps = float(pred.sum())
    ts = float(target.sum())
    iou = inter / union if union > 0 else 0.0
    dice = (2.0 * inter / (ps + ts)) if (ps + ts) > 0 else 0.0
    prec = inter / ps if ps > 0 else 0.0
    rec = inter / ts if ts > 0 else 0.0
    return {
        "iou": round(iou, 4),
        "dice": round(dice, 4),
        "precision": round(prec, 4),
        "recall": round(rec, 4),
    }


def align_mask_to_box(
    mask: np.ndarray,
    y0: int,
    y1: int,
    cx: float,
    half_w: float,
    out_size: int = 256,
) -> np.ndarray:
    """Warp a head/face mask crop into a canonical square canvas for shape IoU."""
    h, w = mask.shape
    x0 = max(0, int(round(cx - half_w)))
    x1 = min(w, int(round(cx + half_w)))
    yc0 = max(0, int(y0))
    yc1 = min(h, int(y1))
    crop = mask[yc0:yc1, x0:x1].astype(np.uint8) * 255
    resized = Image.fromarray(crop, mode="L").resize((out_size, out_size), Image.Resampling.BILINEAR)
    return np.asarray(resized) >= 128


def measure_brow_furrow(rgb_clay: np.ndarray, head: dict[str, Any]) -> dict[str, Any]:
    """Measure brow-ridge / glabella furrow contrast ratio and vertical crease energy."""
    h, w, _ = rgb_clay.shape
    hh = head["head_height_px"]
    cx = head["face_cx"]
    cw = head["core_width_px"]

    # Detect the eye-brow trough row in the upper-mid face (28%..52% down from crown).
    lum = linear_luma(rgb_clay)
    scan_x0 = max(0, int(cx - 0.24 * cw))
    scan_x1 = min(w, int(cx + 0.24 * cw))
    s_y0 = max(0, head["crown_y"] + int(0.24 * hh))
    s_y1 = min(h, head["crown_y"] + int(0.56 * hh))
    row_p15 = np.percentile(lum[s_y0:s_y1, scan_x0:scan_x1], 15, axis=1)
    # Darkest horizontal band is the orbital/brow trough; glabella furrows sit just above it.
    eye_trough_y = s_y0 + int(np.argmin(row_p15))

    y0 = max(head["crown_y"], eye_trough_y - int(0.11 * hh))
    y1 = min(h, eye_trough_y + int(0.03 * hh))
    x0 = max(0, int(cx - 0.24 * cw))
    x1 = min(w, int(cx + 0.24 * cw))

    roi = lum[y0:y1, x0:x1]
    p05 = float(np.percentile(roi, 5))
    p50 = float(np.percentile(roi, 50))
    p95 = float(np.percentile(roi, 95))
    # WCAG-style luminance contrast ratio avoids division-by-zero blowup in near-black pits.
    wcag_cr = (p95 + 0.05) / (p05 + 0.05)
    raw_cr = p95 / max(p05, 1e-3)
    michelson = (p95 - p05) / max(p95 + p05, 1e-6)

    # Horizontal Sobel gradient responds strongly to vertical glabella frown creases.
    gray_255 = rgb_clay.mean(axis=2)[y0:y1, x0:x1]
    if gray_255.shape[0] >= 3 and gray_255.shape[1] >= 3:
        gx = (
            -gray_255[:-2, :-2]
            + gray_255[:-2, 2:]
            - 2.0 * gray_255[1:-1, :-2]
            + 2.0 * gray_255[1:-1, 2:]
            - gray_255[2:, :-2]
            + gray_255[2:, 2:]
        ) / 4.0
        vertical_crease_grad_rms = float(np.sqrt(np.mean(gx * gx)))
        vertical_crease_grad_p90 = float(np.percentile(np.abs(gx), 90))
    else:
        vertical_crease_grad_rms = 0.0
        vertical_crease_grad_p90 = 0.0

    # Fraction of ROI darker than 65% of ROI median (deep furrow shadow footprint).
    deep_furrow_frac = float((roi < 0.65 * p50).mean())

    return {
        "roi_xyxy": [x0, y0, x1, y1],
        "eye_trough_y": int(eye_trough_y),
        "luma_p05": round(p05, 4),
        "luma_p50": round(p50, 4),
        "luma_p95": round(p95, 4),
        "contrast_ratio_wcag": round(wcag_cr, 4),
        "contrast_ratio_p95_p05": round(raw_cr, 4),
        "michelson_contrast": round(michelson, 4),
        "vertical_crease_grad_rms": round(vertical_crease_grad_rms, 3),
        "vertical_crease_grad_p90": round(vertical_crease_grad_p90, 3),
        "deep_furrow_frac": round(deep_furrow_frac, 4),
    }


def measure_jaw_gape(
    rgb_clay: np.ndarray,
    head: dict[str, Any],
    mm_per_px: float,
    is_target_howl: bool = False,
) -> dict[str, Any]:
    """Measure vertical mouth opening in pixels and mm from clay geometry.

    Reports two complementary measurements inside the mouth band (below nose, above chin):
      1) aperture_px / aperture_mm: vertical span from upper inner lip crease to lower
         inner lip crease (includes exposed teeth + dark cavity, matching anatomical gape).
      2) cavity_px / cavity_mm: strictly dark oral-cavity height (excluding bright teeth
         and the tongue highlight).
    """
    h, w, _ = rgb_clay.shape
    hh = head["head_height_px"]
    cx = head["face_cx"]
    cw = head["core_width_px"]
    g = rgb_clay.mean(axis=2)

    # Locate mouth band anchored below the nostrils using true crown->chin height.
    # For straight-on neutral/snarl/yell: nostrils ~0.55..0.64*hh, mouth ~0.68..0.90*hh.
    # Target howl tilts the head back: nostrils ~0.43*hh, roaring mouth ~0.52..0.82*hh.
    if is_target_howl:
        y_lo = max(0, head["crown_y"] + int(0.50 * hh))
        y_hi = min(h, head["crown_y"] + int(0.84 * hh))
    else:
        # Dynamically confirm philtrum ridge sits above mouth by scanning the darkest nostril trough
        # in 0.50..0.68*hh and starting below the nose bottom/philtrum crest.
        n_y0 = max(0, head["crown_y"] + int(0.50 * hh))
        n_y1 = min(h, head["crown_y"] + int(0.68 * hh))
        nx0 = max(0, int(cx - 0.14 * cw))
        nx1 = min(w, int(cx + 0.14 * cw))
        n_p15 = np.percentile(g[n_y0:n_y1, nx0:nx1], 15, axis=1)
        nostril_y = n_y0 + int(np.argmin(n_p15))
        y_lo = max(nostril_y + int(0.055 * hh), head["crown_y"] + int(0.68 * hh))
        y_hi = min(h, head["crown_y"] + int(0.91 * hh))

    # Inner oral width excludes nasolabial folds and cheek hollow shadows.
    x0 = max(0, int(cx - 0.14 * cw))
    x1 = min(w, int(cx + 0.14 * cw))
    band = g[y_lo:y_hi, x0:x1]
    bh, bw = band.shape

    # Reference lip/cheek skin brightness on flanking cheeks just outside mouth corners.
    ref_l = g[y_lo:y_hi, max(0, x0 - 40) : max(1, x0 - 8)]
    ref_r = g[y_lo:y_hi, min(w - 1, x1 + 8) : min(w, x1 + 40)]
    ref_vals = np.concatenate([ref_l.ravel(), ref_r.ravel()])
    skin_p80 = float(np.percentile(ref_vals, 80)) if ref_vals.size else float(np.percentile(band, 85))

    # Row profiles inside the mouth box:
    # - A row inside the open mouth (dark cavity, pharynx, OR exposed tooth gaps)
    #   has strong horizontal texture OR depressed dark percentile vs lip skin.
    # - Specifically, look at the darkest central region (center 60% of mouth ROI).
    c0, c1 = int(0.20 * bw), int(0.80 * bw)
    center_band = band[:, c0:c1]
    row_p10 = np.percentile(center_band, 10, axis=1)
    row_p25 = np.percentile(center_band, 25, axis=1)
    row_p50 = np.percentile(center_band, 50, axis=1)
    row_p85 = np.percentile(center_band, 85, axis=1)

    # Strict dark oral cavity threshold (dark interior shadow behind lips/teeth).
    cav_thr = 0.56 * skin_p80
    dark_frac = (center_band < cav_thr).mean(axis=1)
    # A cavity row is substantially darkened across >= 25% of central mouth width,
    # excluding the chin underside crease at the bottom edge (last ~12% of band).
    max_cav_y = int(0.88 * bh)
    cav_rows = dark_frac[:max_cav_y] >= 0.25

    # Group contiguous cavity runs and pick the tallest/deepest run that represents the mouth,
    # skipping thin outer lip creases if a real cavity exists.
    runs: list[tuple[int, int, float]] = []
    start = None
    for i, flag in enumerate(cav_rows):
        if flag and start is None:
            start = i
        elif not flag and start is not None:
            runs.append((start, i, float(row_p10[start:i].min())))
            start = None
    if start is not None:
        runs.append((start, len(cav_rows), float(row_p10[start:].min())))

    # For aperture (upper inner lip border -> lower inner lip border including teeth & tongue):
    # Teeth sit between the upper and lower dark lip-contact/gum shadow bands, so inside an open
    # mouth the rows stay flanked by dark lateral corners (row_p10 low) even where incisors sit bright.
    # Use a softer corner-aware threshold across the full mouth box (`center_band` p15 or inner edges).
    inner_dark_mask = band < (0.64 * skin_p80)
    corner_or_cav_frac = inner_dark_mask[:max_cav_y, :].mean(axis=1)
    # Find upper lip underside shadow crest -> lower lip inner rim shadow trough.
    # On closed neutral lips there is only ONE tight horizontal seam (runs merged or <= ~6 px).
    # On open mouth, lateral corners + gum shadows create a continuous vertical envelope
    # spanning upper tooth line to lower tooth line.
    open_env = (corner_or_cav_frac >= 0.22) | ((row_p85[:max_cav_y] - row_p10[:max_cav_y]) >= 0.42 * skin_p80)

    # Smooth gaps inside teeth/tongue highlight rows (up to ~15px) via vertical closing
    # without inflating the outer top/bottom lip borders.
    k = 15
    pad_k = k // 2
    padded = np.pad(open_env[:max_cav_y].astype(np.int32), (pad_k, pad_k), mode="edge")
    dil = np.convolve(padded, np.ones(k, dtype=np.int32), mode="same")[pad_k:-pad_k] > 0
    padded_d = np.pad((~dil).astype(np.int32), (pad_k, pad_k), mode="constant", constant_values=1)
    env_closed = np.convolve(padded_d, np.ones(k, dtype=np.int32), mode="same")[pad_k:-pad_k] == 0

    # Pick the longest contiguous envelope run; if none, fall back to max dark run.
    def longest_run(b: np.ndarray) -> tuple[int, int]:
        best = (0, 0)
        s = None
        for idx, flag in enumerate(b):
            if flag and s is None:
                s = idx
            elif not flag and s is not None:
                if (idx - s) > (best[1] - best[0]):
                    best = (s, idx)
                s = None
        if s is not None and (len(b) - s) > (best[1] - best[0]):
            best = (s, len(b))
        return best

    ap_s, ap_e = longest_run(env_closed)
    # Trim leading/trailing rows that are purely outer lip shadow (no internal teeth or cavity):
    # require dark_frac >= 0.22 or steep brightness jump into teeth/cavity.
    # For sealed mouth, measure strictly the dark lip-parting crevice itself.
    cavity_px = 0
    cav_s, cav_e = 0, 0
    if runs:
        # Select the best oral cavity run by vertical span weighted by darkness depth.
        # On neutral sealed lips, span is very small (<= 10 px).
        best_run = max(runs, key=lambda r: (r[1] - r[0]) * (1.0 + max(0.0, (cav_thr - r[2]) / 60.0)))
        cav_s, cav_e = best_run[0], best_run[1]
        cavity_px = cav_e - cav_s

    # Measure direct central vertical dark-and-teeth opening between inner lip edges:
    # Detect inner upper lip edge and inner lower lip edge by locating the brightest teeth/rim
    # envelope bounded by the dark lip-lining edges; for howl where tongue sits inside, use the
    # full span from top dark gum/cavity border to bottom dark gum/tooth border.
    # Measure strictly interior oral-cavity dark pixel count / area-equivalent height too.
    # Count rows inside [y_lo, y_hi] whose central 50% vertical median is below 0.72*skin_p80
    # OR whose horizontal min-to-max spans teeth against dark cavity.
    # Bridge up to 14px ONLY when bounded both above and below by dark cavity rows (captures teeth/tongue).
    ap_true_s, ap_true_e = ap_s, ap_e
    if cavity_px > 0 and (ap_e - ap_s) > 0:
        # Restrict aperture to the envelope containing the primary dark cavity run if overlapping.
        if not (ap_s <= cav_s < ap_e or ap_s < cav_e <= ap_e):
            ap_true_s, ap_true_e = cav_s, cav_e
    # Wait: compute tight oral-opening height directly from pixel columns across center mouth:
    # For each column, find the continuous vertical opening bounded by upper/lower lip edges.
    aperture_px = max(0, ap_true_e - ap_true_s)

    # Also compute pixel-verified mean column dark height inside [ap_true_s, ap_true_e] (captures how
    # cleanly black/hollow the oral cavity reads — distinguishes sealed vs parted vs roaring).
    if aperture_px > 0:
        cav_col_heights = (band[ap_true_s:ap_true_e, c0:c1] < cav_thr).sum(axis=0)
        cav_mean_col_px = float(np.percentile(cav_col_heights, 75))
    else:
        cav_mean_col_px = 0.0

    # Refine closed-mouth vs open-mouth tooth-gap detection:
    # On Target neutral clay, the lip crease is a single ~3-6px dark shadow line between upper
    # and lower closed lips (no dark cavity flanking bright teeth). Measure max column darkness run.
    col_dark = band[:max_cav_y, c0:c1] < cav_thr
    max_col_cav = int(col_dark.sum(axis=0).max()) if col_dark.size else 0

    return {
        "roi_xyxy": [x0, y_lo, x1, y_hi],
        "aperture_y0_y1": [y_lo + ap_true_s, y_lo + ap_true_e],
        "cavity_y0_y1": [y_lo + cav_s, y_lo + cav_e],
        "skin_ref_p80": round(skin_p80, 2),
        "cavity_threshold": round(cav_thr, 2),
        "mm_per_px": round(mm_per_px, 5),
        "aperture_px": int(aperture_px),
        "aperture_mm": round(aperture_px * mm_per_px, 2),
        "cavity_px": int(cavity_px),
        "cavity_mm": round(cavity_px * mm_per_px, 2),
        "cavity_p75_col_px": round(cav_mean_col_px, 2),
        "cavity_p75_col_mm": round(cav_mean_col_px * mm_per_px, 2),
        "max_col_cavity_px": int(max_col_cav),
        "oral_mean_luma": round(float(band[ap_true_s:ap_true_e, c0:c1].mean()), 2) if aperture_px > 0 else 0.0,
        "mouth_open_width_px": int(
            (band[cav_s:cav_e, :] < cav_thr).any(axis=0).sum()
        ) if cavity_px > 0 else 0,
    }


def segment_face_and_paint(
    rgb_photo: np.ndarray,
    clay_head: dict[str, Any],
    is_live: bool,
) -> dict[str, Any]:
    """Segment unpainted skin, White Hand paint, and background inside the face mask."""
    h, w, _ = rgb_photo.shape
    lab = srgb_to_lab(rgb_photo)
    L = lab[..., 0]
    a = lab[..., 1]
    b = lab[..., 2]
    chroma = np.sqrt(a * a + b * b)

    # Use the clay head mask as the exact anatomical silhouette so hair & bokeh background
    # never contaminate skin/paint statistics! Erode slightly horizontally to drop ear edges.
    head_mask = clay_head["mask"].copy()
    hh = clay_head["head_height_px"]
    cx = clay_head["face_cx"]
    cw = clay_head["core_width_px"]

    # Exclude outer ears and deep neck sides by intersecting with an elliptical face core
    # spanning crown -> chin_y (0.50*cw radius horizontally).
    yy, xx = np.mgrid[0:h, 0:w]
    cy = clay_head["crown_y"] + 0.50 * hh
    ry = 0.52 * hh
    rx = 0.52 * cw
    face_ellipse = (((xx - cx) / max(rx, 1.0)) ** 2 + ((yy - cy) / max(ry, 1.0)) ** 2) <= 1.0
    # Wait: keep full forehead width up to the hairline; crop strictly inside clay head mask.
    face_mask = head_mask & face_ellipse
    # On Target Photo, a dark matted hairline sits over the topmost 8-10% of the crown;
    # exclude very dark hair pixels inside top 14% of head_mask (L* < 20 and low chroma).
    top_hair_band = yy < (clay_head["crown_y"] + 0.14 * hh)
    hair_on_crown = top_hair_band & (L < 22.0) & (chroma < 8.0)
    face_mask &= ~hair_on_crown

    # White Hand paint: bright chalky low-chroma pixels on forehead/brows/nose/cheeks.
    # Exclude mouth opening, teeth, and specular highlights along the chin/jaw margin below 66% of head height.
    mouth_excl = (
        (yy >= clay_head["crown_y"] + 0.64 * hh)
        & (yy <= clay_head["crown_y"] + 0.89 * hh)
        & (np.abs(xx - cx) <= 0.17 * cw)
    )
    paint_region = face_mask & (~mouth_excl) & (yy <= clay_head["crown_y"] + 0.66 * hh)
    if is_live:
        paint_mask = paint_region & (L > 52.0) & (chroma < 14.0)
    else:
        paint_mask = paint_region & (L > 48.0) & (chroma < 18.0)

    # Check raw lower-chin excluded too? Wait: chin specular dots were strictly below 0.66*hh;
    # keep unpainted skin across the whole face (including jaw/chin), excluding paint & cavities.
    dark_cavities = (L < 12.0) | mouth_excl
    unpainted_skin_mask = face_mask & (~paint_mask) & (~dark_cavities)
    # Lit midtone unpainted skin avoids deep socket/shadow compression when comparing hue/chroma.
    midtone_skin_mask = unpainted_skin_mask & (L >= 18.0) & (L <= 50.0)

    # Background sample: upper-left and upper-right corners (guaranteed away from head & hair).
    bg_patch = np.concatenate(
        [
            rgb_photo[: int(0.18 * h), : int(0.18 * w), :].reshape(-1, 3),
            rgb_photo[: int(0.18 * h), int(0.82 * w) :, :].reshape(-1, 3),
        ],
        axis=0,
    )
    bg_lab = srgb_to_lab(bg_patch)

    # Compute paint centroid normalized inside canonical face box.
    py, px = np.where(paint_mask)
    if py.size > 0:
        paint_cx_norm = float((px.mean() - (cx - 0.5 * cw)) / max(cw, 1.0))
        paint_cy_norm = float((py.mean() - clay_head["crown_y"]) / max(hh, 1.0))
        paint_bbox_px = [int(px.min()), int(py.min()), int(px.max()), int(py.max())]
    else:
        paint_cx_norm = 0.0
        paint_cy_norm = 0.0
        paint_bbox_px = [0, 0, 0, 0]

    def region_stats(m: np.ndarray) -> dict[str, Any]:
        if int(m.sum()) == 0:
            return {
                "pixels": 0,
                "srgb_mean": [0, 0, 0],
                "lab_mean": [0, 0, 0],
                "chroma_mean": 0.0,
                "luma_lin_mean": 0.0,
            }
        pts_rgb = rgb_photo[m]
        pts_lab = lab[m]
        pts_lin = linear_luma(pts_rgb)
        lab_m = pts_lab.mean(axis=0)
        chroma_m = float(np.sqrt(lab_m[1] ** 2 + lab_m[2] ** 2))
        return {
            "pixels": int(m.sum()),
            "srgb_mean": [round(float(v), 2) for v in pts_rgb.mean(axis=0)],
            "lab_mean": [round(float(v), 2) for v in lab_m],
            "lab_std": [round(float(v), 2) for v in pts_lab.std(axis=0)],
            "chroma_mean": round(chroma_m, 2),
            "luma_lin_mean": round(float(pts_lin.mean()), 4),
            "luma_lin_p95": round(float(np.percentile(pts_lin, 95)), 4),
        }

    return {
        "face_mask": face_mask,
        "paint_mask": paint_mask,
        "skin_mask": unpainted_skin_mask,
        "paint_coverage_frac": round(float(paint_mask.sum()) / max(float(face_mask.sum()), 1.0), 4),
        "paint_centroid_norm": [round(paint_cx_norm, 4), round(paint_cy_norm, 4)],
        "paint_bbox_px": paint_bbox_px,
        "unpainted_skin": region_stats(unpainted_skin_mask),
        "midtone_skin": region_stats(midtone_skin_mask),
        "white_hand": region_stats(paint_mask),
        "whole_face": region_stats(face_mask & (~mouth_excl)),
        "background": {
            "srgb_mean": [round(float(v), 2) for v in bg_patch.mean(axis=0)],
            "lab_mean": [round(float(v), 2) for v in bg_lab.mean(axis=0)],
            "luma_lin_mean": round(float(linear_luma(bg_patch).mean()), 4),
        },
    }


def color_delta(live_s: dict[str, Any], target_s: dict[str, Any]) -> dict[str, float]:
    l_lab = np.asarray(live_s["lab_mean"], dtype=np.float32)
    t_lab = np.asarray(target_s["lab_mean"], dtype=np.float32)
    diff = l_lab - t_lab
    dE76 = float(np.linalg.norm(diff))
    t_lum = float(target_s["luma_lin_mean"])
    l_lum = float(live_s["luma_lin_mean"])
    return {
        "delta_L": round(float(diff[0]), 2),
        "delta_a": round(float(diff[1]), 2),
        "delta_b": round(float(diff[2]), 2),
        "delta_E76": round(dE76, 2),
        "delta_luma_lin": round(l_lum - t_lum, 4),
        "luma_lin_ratio": round(l_lum / max(t_lum, 1e-4), 3),
    }


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for p in candidates:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def build_contact_sheet(
    out_path: Path,
    targets_dir: Path,
    live_dir: Path,
    report: dict[str, Any],
) -> None:
    """Compose the 4x4 Target vs Live Loft GPU comparison plate."""
    tile = 512
    pad = 14
    label_w = 210
    header_h = 86
    col_hdr_h = 44
    badge_h = 46
    footer_h = 92

    rows_meta = [
        ("Row 1", "Target Clay", "Distillation target", (175, 185, 200)),
        ("Row 2", "Live Loft Clay", "RTX 5080 v5 clay", (130, 215, 255)),
        ("Row 3", "Target Photo", "Look-dev target", (240, 195, 140)),
        ("Row 4", "Live Loft Beauty", "RTX 5080 v5 beauty", (130, 235, 165)),
    ]

    width = label_w + len(EXPRESSIONS) * tile + (len(EXPRESSIONS) + 1) * pad
    height = header_h + col_hdr_h + len(rows_meta) * (tile + badge_h) + (len(rows_meta) + 1) * pad + footer_h

    canvas = Image.new("RGB", (width, height), (14, 16, 20))
    draw = ImageDraw.Draw(canvas)

    f_title = load_font(30, bold=True)
    f_sub = load_font(17, bold=False)
    f_col = load_font(22, bold=True)
    f_row_b = load_font(20, bold=True)
    f_row_s = load_font(14, bold=False)
    f_badge = load_font(14, bold=True)
    f_foot = load_font(15, bold=False)

    perf = report.get("rtx_5080_perf", {})
    p50_txt = f"{perf['median_gpu_p50_ms']:.2f} ms p50" if "median_gpu_p50_ms" in perf else "RTX 5080"
    draw.text((pad + 6, 16), "LURTZ v5 — TARGET vs. LIVE LOFT GPU (4 EXPRESSIONS x 4 MODES)", fill=(242, 245, 249), font=f_title)
    draw.text(
        (pad + 6, 54),
        f"Source: 1024x1024 PNGs  |  {p50_txt}  |  Aligned Head Silhouette, Brow Relief, Jaw Gape (mm), White Hand IoU & CIELAB ΔE76",
        fill=(165, 174, 188),
        font=f_sub,
    )

    # Column headers
    for ci, expr in enumerate(EXPRESSIONS):
        x = label_w + pad + ci * (tile + pad)
        t_dist = report.get("distill_stats", {}).get("expressions", {}).get(expr, {})
        gape_ref = t_dist.get("gape_mm")
        hdr = expr.upper()
        if gape_ref is not None:
            hdr = f"{expr.upper()}  (tbl gape {gape_ref:.1f} mm)"
        draw.rectangle([x, header_h, x + tile, header_h + col_hdr_h - 4], fill=(24, 28, 36))
        draw.text((x + 14, header_h + 8), hdr, fill=(235, 240, 246), font=f_col)

    # Populate 4x4 grid
    for ri, (tag, title, sub, accent) in enumerate(rows_meta):
        y = header_h + col_hdr_h + pad + ri * (tile + badge_h + pad)
        # Left row header card
        draw.rectangle([pad, y, label_w - 4, y + tile + badge_h], fill=(20, 24, 30))
        draw.rectangle([pad, y, pad + 6, y + tile + badge_h], fill=accent)
        draw.text((pad + 18, y + tile // 2 - 28), tag, fill=accent, font=f_row_s)
        draw.text((pad + 18, y + tile // 2 - 6), title, fill=(240, 244, 248), font=f_row_b)
        draw.text((pad + 18, y + tile // 2 + 24), sub, fill=(145, 155, 170), font=f_row_s)

        for ci, expr in enumerate(EXPRESSIONS):
            x = label_w + pad + ci * (tile + pad)
            if ri == 0:
                img_path = targets_dir / f"lurtz_expr_{expr}_clay.png"
            elif ri == 1:
                img_path = live_dir / f"lurtz_expr_{expr}_clay.png"
            elif ri == 2:
                img_path = targets_dir / f"lurtz_expr_{expr}_photo.png"
            else:
                img_path = live_dir / f"lurtz_expr_{expr}_front.png"

            im = Image.open(img_path).convert("RGB").resize((tile, tile), Image.Resampling.LANCZOS)
            canvas.paste(im, (x, y))

            # Subtle info strip below tile (never occludes portrait!)
            draw.rectangle([x, y + tile, x + tile, y + tile + badge_h], fill=(22, 26, 33))
            m = report["expressions"][expr]
            if ri == 0:
                txt = (
                    f"W/H {m['silhouette']['target_core_w_to_h']:.2f}  |  "
                    f"BrowCR {m['brow_furrow']['target']['contrast_ratio_wcag']:.2f}  |  "
                    f"Ap/Cav {m['jaw_gape']['target']['aperture_mm']:.1f}/{m['jaw_gape']['target']['cavity_mm']:.1f} mm"
                )
            elif ri == 1:
                txt = (
                    f"IoU {m['silhouette']['clay_head_aligned_iou']:.3f} (raw {m['silhouette']['clay_head_raw_iou']:.2f}) | "
                    f"Brow {m['brow_furrow']['live']['contrast_ratio_wcag']:.2f} | "
                    f"Ap/Cav {m['jaw_gape']['live']['aperture_mm']:.1f}/{m['jaw_gape']['live']['cavity_mm']:.1f} mm"
                )
            elif ri == 2:
                t_skin = m["color_luminance"]["target_unpainted_skin"]["lab_mean"]
                txt = (
                    f"Paint {m['white_hand']['target_coverage_frac']*100:.1f}%  |  "
                    f"Skin Lab ({t_skin[0]:.0f},{t_skin[1]:+.0f},{t_skin[2]:+.0f})  |  "
                    f"BG L* {m['color_luminance']['target_background']['lab_mean'][0]:.0f}"
                )
            else:
                d_skin = m["color_luminance"]["delta_unpainted_skin"]
                txt = (
                    f"PaintIoU {m['white_hand']['aligned_iou']:.3f} (raw {m['white_hand']['raw_iou']:.2f}) | "
                    f"Skin ΔE {d_skin['delta_E76']:.1f} (ΔL {d_skin['delta_L']:+.1f}, Δa {d_skin['delta_a']:+.1f})"
                )
            draw.text((x + 12, y + tile + 14), txt, fill=(215, 222, 232), font=f_badge)

    # Summary footer
    fy = height - footer_h + 6
    draw.rectangle([pad, fy, width - pad, height - pad], fill=(20, 24, 30))
    s = report["summary"]
    line1 = (
        f"MEANS  |  Head-Aligned Clay IoU: {s['mean_clay_head_aligned_iou']:.3f} (raw {s['mean_clay_head_raw_iou']:.3f})  |  "
        f"Skull W/H: live {s['mean_live_core_w_to_h']:.2f} vs target {s['mean_target_core_w_to_h']:.2f}  |  "
        f"Brow CR (L/T): {s['mean_brow_cr_live']:.2f} vs {s['mean_brow_cr_target']:.2f}  |  "
        f"White Hand IoU (aligned): {s['mean_white_hand_aligned_iou']:.3f}"
    )
    line2 = (
        f"MIDTONE SKIN ΔE76: {s['mean_midtone_skin_delta_E76']:.1f}  "
        f"(chroma ratio L/T: {s['mean_midtone_chroma_ratio_live_to_target']:.2f}, Δa* {s['mean_skin_delta_a']:+.1f}, Δb* {s['mean_skin_delta_b']:+.1f})  |  "
        f"Howl vs Yell clay L1: live {report['inter_expression']['live_howl_vs_yell_face_l1']:.2f} vs target {report['inter_expression']['target_howl_vs_yell_face_l1']:.2f}  |  "
        f"BG L*: live {s['mean_live_bg_L']:.0f} vs target {s['mean_target_bg_L']:.0f}"
    )
    draw.text((pad + 16, fy + 16), line1, fill=(232, 238, 246), font=f_foot)
    draw.text((pad + 16, fy + 44), line2, fill=(182, 194, 210), font=f_foot)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, optimize=True)


def save_debug_rois(
    debug_path: Path,
    targets_dir: Path,
    live_dir: Path,
    report: dict[str, Any],
    photo_masks: dict[str, dict[str, np.ndarray]],
) -> None:
    """Optional visual sanity check of detected crown/chin/brow/mouth/paint/skin ROIs."""
    tile = 384
    canvas = Image.new("RGB", (tile * 4, tile * 4), (10, 10, 10))
    for ci, expr in enumerate(EXPRESSIONS):
        m = report["expressions"][expr]
        for ri, (d, key) in enumerate([(targets_dir, "target"), (live_dir, "live")]):
            im = Image.open(d / f"lurtz_expr_{expr}_clay.png").convert("RGB")
            draw = ImageDraw.Draw(im)
            sil = m["silhouette"][f"{key}_geom"]
            cx = sil["face_cx"]
            draw.line([(0, sil["crown_y"]), (1024, sil["crown_y"])], fill=(0, 255, 255), width=3)
            draw.line([(0, sil["chin_y"]), (1024, sil["chin_y"])], fill=(0, 200, 255), width=3)
            draw.line([(cx, sil["crown_y"]), (cx, sil["chin_y"])], fill=(0, 140, 255), width=2)
            draw.rectangle(m["brow_furrow"][key]["roi_xyxy"], outline=(255, 220, 0), width=4)
            mr = m["jaw_gape"][key]["roi_xyxy"]
            draw.rectangle(mr, outline=(255, 0, 255), width=3)
            ay0, ay1 = m["jaw_gape"][key]["aperture_y0_y1"]
            draw.rectangle([mr[0] + 12, ay0, mr[2] - 12, ay1], outline=(0, 255, 80), width=4)
            cy0, cy1 = m["jaw_gape"][key]["cavity_y0_y1"]
            if cy1 > cy0:
                draw.rectangle([mr[0] + 24, cy0, mr[2] - 24, cy1], outline=(255, 50, 50), width=3)
            canvas.paste(im.resize((tile, tile), Image.Resampling.BILINEAR), (ci * tile, ri * tile))

        for ri, (d, key, suf) in enumerate([(targets_dir, "target", "photo"), (live_dir, "live", "front")]):
            im = np.asarray(Image.open(d / f"lurtz_expr_{expr}_{suf}.png").convert("RGB"), dtype=np.float32)
            pm = photo_masks[f"{key}_{expr}"]["paint_mask"]
            sm = photo_masks[f"{key}_{expr}"]["skin_mask"]
            vis = im.copy()
            vis[pm] = 0.55 * vis[pm] + 0.45 * np.array([0.0, 255.0, 100.0])
            vis[sm] = 0.72 * vis[sm] + 0.28 * np.array([255.0, 80.0, 40.0])
            canvas.paste(
                Image.fromarray(np.clip(vis, 0, 255).astype(np.uint8)).resize((tile, tile), Image.Resampling.BILINEAR),
                (ci * tile, (ri + 2) * tile),
            )
    debug_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(debug_path)


def run_qa(
    targets_dir: Path,
    live_dir: Path,
    out_plate: Path,
    out_json: Path,
    receipt_path: Path | None,
    distill_path: Path | None,
    debug_rois_path: Path | None,
) -> dict[str, Any]:
    mm_px_live = live_mm_per_px(1024, LIVE_FACE_SURFACE_Z_MM)
    expr_results: dict[str, Any] = {}
    clay_arrays_t: dict[str, np.ndarray] = {}
    clay_arrays_l: dict[str, np.ndarray] = {}
    heads_t: dict[str, dict[str, Any]] = {}
    heads_l: dict[str, dict[str, Any]] = {}
    photo_masks: dict[str, dict[str, np.ndarray]] = {}

    # Pass 1: clay foreground & head geometry for scale calibration.
    for expr in EXPRESSIONS:
        tc = load_rgb(targets_dir / f"lurtz_expr_{expr}_clay.png")
        lc = load_rgb(live_dir / f"lurtz_expr_{expr}_clay.png")
        clay_arrays_t[expr] = tc
        clay_arrays_l[expr] = lc
        tm, _ = segment_clay_foreground(tc)
        lm, _ = segment_clay_foreground(lc)
        heads_t[expr] = extract_head_geometry(tm, tc)
        heads_l[expr] = extract_head_geometry(lm, lc)
        heads_t[expr]["full_mask"] = tm
        heads_l[expr]["full_mask"] = lm

    # Scale-calibrate Target mm/px using neutral crown-to-chin ratio so Target & Live share physical mm.
    live_neutral_h = heads_l["neutral"]["head_height_px"]
    target_neutral_h = heads_t["neutral"]["head_height_px"]
    mm_px_target = mm_px_live * (float(live_neutral_h) / max(float(target_neutral_h), 1.0))

    # Load optional distill stats for reference comparison.
    distill_stats: dict[str, Any] = {}
    if distill_path and distill_path.exists():
        distill_stats = json.loads(distill_path.read_text())

    # Pass 2: all per-expression metrics.
    for expr in EXPRESSIONS:
        tc = clay_arrays_t[expr]
        lc = clay_arrays_l[expr]
        tp = load_rgb(targets_dir / f"lurtz_expr_{expr}_photo.png")
        lp = load_rgb(live_dir / f"lurtz_expr_{expr}_front.png")
        ht = heads_t[expr]
        hl = heads_l[expr]

        # 1. Silhouette IoU (raw full portrait, head-only raw, and crown-to-chin aligned shape).
        clay_raw_iou = mask_iou(hl["full_mask"], ht["full_mask"])
        clay_head_raw_iou = mask_iou(hl["mask"], ht["mask"])
        ht_al = align_mask_to_box(ht["mask"], ht["crown_y"], ht["chin_y"], ht["face_cx"], 0.68 * ht["head_height_px"])
        hl_al = align_mask_to_box(hl["mask"], hl["crown_y"], hl["chin_y"], hl["face_cx"], 0.68 * hl["head_height_px"])
        clay_head_aligned_iou = mask_iou(hl_al, ht_al)

        # 2. Brow-furrow contrast ratio (clay geometry relief).
        brow_t = measure_brow_furrow(tc, ht)
        brow_l = measure_brow_furrow(lc, hl)

        # 3. Jaw-gape pixel opening in mm.
        jaw_t = measure_jaw_gape(tc, ht, mm_px_target, is_target_howl=(expr == "howl"))
        jaw_l = measure_jaw_gape(lc, hl, mm_px_live, is_target_howl=False)

        # 4. White Hand coverage overlap IoU & 5. Color / luminance delta.
        pt = segment_face_and_paint(tp, ht, is_live=False)
        pl = segment_face_and_paint(lp, hl, is_live=True)
        photo_masks[f"target_{expr}"] = {"paint_mask": pt["paint_mask"], "skin_mask": pt["skin_mask"]}
        photo_masks[f"live_{expr}"] = {"paint_mask": pl["paint_mask"], "skin_mask": pl["skin_mask"]}

        wh_raw = mask_stats(pl["paint_mask"], pt["paint_mask"])
        pt_wh_al = align_mask_to_box(pt["paint_mask"], ht["crown_y"], ht["chin_y"], ht["face_cx"], 0.54 * ht["core_width_px"])
        pl_wh_al = align_mask_to_box(pl["paint_mask"], hl["crown_y"], hl["chin_y"], hl["face_cx"], 0.54 * hl["core_width_px"])
        wh_al = mask_stats(pl_wh_al, pt_wh_al)

        # Clay luminance delta on whole head core.
        t_clay_L = srgb_to_lab(tc[ht["mask"]])[:, 0]
        l_clay_L = srgb_to_lab(lc[hl["mask"]])[:, 0]

        def compact_geom(hdict: dict[str, Any]) -> dict[str, Any]:
            return {k: v for k, v in hdict.items() if k not in ("mask", "full_mask")}

        expr_results[expr] = {
            "silhouette": {
                "clay_raw_iou": round(clay_raw_iou, 4),
                "clay_head_raw_iou": round(clay_head_raw_iou, 4),
                "clay_head_aligned_iou": round(clay_head_aligned_iou, 4),
                "target_core_w_to_h": ht["core_width_to_height"],
                "live_core_w_to_h": hl["core_width_to_height"],
                "target_ear_w_to_h": ht["ear_width_to_height"],
                "live_ear_w_to_h": hl["ear_width_to_height"],
                "core_width_ratio_live_to_target": round(hl["core_width_px"] / max(ht["core_width_px"], 1.0), 4),
                "target_geom": compact_geom(ht),
                "live_geom": compact_geom(hl),
            },
            "brow_furrow": {
                "target": brow_t,
                "live": brow_l,
                "wcag_cr_ratio_live_to_target": round(
                    brow_l["contrast_ratio_wcag"] / max(brow_t["contrast_ratio_wcag"], 1e-4), 4
                ),
                "crease_grad_ratio_live_to_target": round(
                    brow_l["vertical_crease_grad_rms"] / max(brow_t["vertical_crease_grad_rms"], 1e-4), 4
                ),
            },
            "jaw_gape": {
                "table_target_gape_mm": distill_stats.get("expressions", {}).get(expr, {}).get("gape_mm"),
                "clay_refined_max_mm": distill_stats.get("expressions", {}).get(expr, {}).get("clay_refined_max_mm"),
                "target": jaw_t,
                "live": jaw_l,
                "aperture_delta_mm": round(jaw_l["aperture_mm"] - jaw_t["aperture_mm"], 2),
                "cavity_delta_mm": round(jaw_l["cavity_mm"] - jaw_t["cavity_mm"], 2),
            },
            "white_hand": {
                "raw_iou": wh_raw["iou"],
                "raw_dice": wh_raw["dice"],
                "aligned_iou": wh_al["iou"],
                "aligned_dice": wh_al["dice"],
                "aligned_precision": wh_al["precision"],
                "aligned_recall": wh_al["recall"],
                "target_coverage_frac": pt["paint_coverage_frac"],
                "live_coverage_frac": pl["paint_coverage_frac"],
                "coverage_delta_frac": round(pl["paint_coverage_frac"] - pt["paint_coverage_frac"], 4),
                "target_centroid_norm": pt["paint_centroid_norm"],
                "live_centroid_norm": pl["paint_centroid_norm"],
                "centroid_delta_norm": [
                    round(pl["paint_centroid_norm"][0] - pt["paint_centroid_norm"][0], 4),
                    round(pl["paint_centroid_norm"][1] - pt["paint_centroid_norm"][1], 4),
                ],
                "target_paint_bbox_px": pt["paint_bbox_px"],
                "live_paint_bbox_px": pl["paint_bbox_px"],
            },
            "color_luminance": {
                "target_unpainted_skin": pt["unpainted_skin"],
                "live_unpainted_skin": pl["unpainted_skin"],
                "delta_unpainted_skin": color_delta(pl["unpainted_skin"], pt["unpainted_skin"]),
                "target_midtone_skin": pt["midtone_skin"],
                "live_midtone_skin": pl["midtone_skin"],
                "delta_midtone_skin": color_delta(pl["midtone_skin"], pt["midtone_skin"]),
                "midtone_chroma_ratio_live_to_target": round(
                    pl["midtone_skin"]["chroma_mean"] / max(pt["midtone_skin"]["chroma_mean"], 1e-4), 3
                ),
                "target_white_hand": pt["white_hand"],
                "live_white_hand": pl["white_hand"],
                "delta_white_hand": color_delta(pl["white_hand"], pt["white_hand"]),
                "target_whole_face": pt["whole_face"],
                "live_whole_face": pl["whole_face"],
                "delta_whole_face": color_delta(pl["whole_face"], pt["whole_face"]),
                "target_background": pt["background"],
                "live_background": pl["background"],
                "clay_L_target_mean": round(float(t_clay_L.mean()), 2),
                "clay_L_live_mean": round(float(l_clay_L.mean()), 2),
                "clay_L_delta": round(float(l_clay_L.mean() - t_clay_L.mean()), 2),
                "clay_L_range_target_p95_p05": round(float(np.percentile(t_clay_L, 95) - np.percentile(t_clay_L, 5)), 2),
                "clay_L_range_live_p95_p05": round(float(np.percentile(l_clay_L, 95) - np.percentile(l_clay_L, 5)), 2),
            },
        }

    # Inter-expression differentiation (specifically howl vs yell, neutral vs snarl).
    def face_l1(a_img: np.ndarray, b_img: np.ndarray, hdict: dict[str, Any]) -> float:
        m = hdict["mask"]
        return round(float(np.abs(a_img[m] - b_img[m]).mean()), 3)

    def mouth_l1(a_img: np.ndarray, b_img: np.ndarray, hdict: dict[str, Any]) -> float:
        hh = hdict["head_height_px"]
        cx = hdict["face_cx"]
        cw = hdict["core_width_px"]
        y0 = max(0, hdict["crown_y"] + int(0.64 * hh))
        y1 = min(a_img.shape[0], hdict["crown_y"] + int(0.92 * hh))
        x0 = max(0, int(cx - 0.20 * cw))
        x1 = min(a_img.shape[1], int(cx + 0.20 * cw))
        return round(float(np.abs(a_img[y0:y1, x0:x1] - b_img[y0:y1, x0:x1]).mean()), 3)

    inter_expr = {
        "target_howl_vs_yell_face_l1": face_l1(clay_arrays_t["howl"], clay_arrays_t["yell"], heads_t["yell"]),
        "live_howl_vs_yell_face_l1": face_l1(clay_arrays_l["howl"], clay_arrays_l["yell"], heads_l["yell"]),
        "live_howl_vs_yell_mouth_l1": mouth_l1(clay_arrays_l["howl"], clay_arrays_l["yell"], heads_l["yell"]),
        "target_neutral_vs_snarl_face_l1": face_l1(clay_arrays_t["neutral"], clay_arrays_t["snarl"], heads_t["neutral"]),
        "live_neutral_vs_snarl_face_l1": face_l1(clay_arrays_l["neutral"], clay_arrays_l["snarl"], heads_l["neutral"]),
        "target_neutral_vs_howl_face_l1": face_l1(clay_arrays_t["neutral"], clay_arrays_t["howl"], heads_t["neutral"]),
        "live_neutral_vs_howl_face_l1": face_l1(clay_arrays_l["neutral"], clay_arrays_l["howl"], heads_l["neutral"]),
    }

    # Pull RTX 5080 perf metadata from spurt receipt if available.
    rtx_perf: dict[str, Any] = {}
    if receipt_path and receipt_path.exists():
        rec = json.loads(receipt_path.read_text())
        p50s = []
        p95s = []
        per_job = {}
        for j in rec.get("jobs", []):
            prof = (j.get("inspection") or {}).get("profile")
            if prof and prof.get("ok"):
                p50s.append(prof["gpu_frame_p50_ms"])
                p95s.append(prof["gpu_frame_p95_ms"])
                per_job[j["id"]] = {
                    "p50_ms": prof["gpu_frame_p50_ms"],
                    "p95_ms": prof["gpu_frame_p95_ms"],
                    "adapter": prof.get("adapter"),
                }
        rtx_perf = {
            "gpu_name": rec.get("gpu_name"),
            "estimated_usd": rec.get("estimated_usd"),
            "median_gpu_p50_ms": round(float(np.median(p50s)), 3) if p50s else None,
            "max_gpu_p95_ms": round(float(max(p95s)), 3) if p95s else None,
            "profiled_jobs": per_job,
        }

    # Compute summary means.
    def mean_of(fn) -> float:
        return round(float(np.mean([fn(expr_results[e]) for e in EXPRESSIONS])), 4)

    summary = {
        "mean_clay_raw_iou": mean_of(lambda m: m["silhouette"]["clay_raw_iou"]),
        "mean_clay_head_raw_iou": mean_of(lambda m: m["silhouette"]["clay_head_raw_iou"]),
        "mean_clay_head_aligned_iou": mean_of(lambda m: m["silhouette"]["clay_head_aligned_iou"]),
        "mean_target_core_w_to_h": mean_of(lambda m: m["silhouette"]["target_core_w_to_h"]),
        "mean_live_core_w_to_h": mean_of(lambda m: m["silhouette"]["live_core_w_to_h"]),
        "mean_brow_cr_target": mean_of(lambda m: m["brow_furrow"]["target"]["contrast_ratio_wcag"]),
        "mean_brow_cr_live": mean_of(lambda m: m["brow_furrow"]["live"]["contrast_ratio_wcag"]),
        "mean_brow_crease_grad_target": mean_of(lambda m: m["brow_furrow"]["target"]["vertical_crease_grad_rms"]),
        "mean_brow_crease_grad_live": mean_of(lambda m: m["brow_furrow"]["live"]["vertical_crease_grad_rms"]),
        "mean_white_hand_raw_iou": mean_of(lambda m: m["white_hand"]["raw_iou"]),
        "mean_white_hand_aligned_iou": mean_of(lambda m: m["white_hand"]["aligned_iou"]),
        "mean_white_hand_cov_target": mean_of(lambda m: m["white_hand"]["target_coverage_frac"]),
        "mean_white_hand_cov_live": mean_of(lambda m: m["white_hand"]["live_coverage_frac"]),
        "mean_skin_delta_E76": mean_of(lambda m: m["color_luminance"]["delta_unpainted_skin"]["delta_E76"]),
        "mean_skin_delta_L": mean_of(lambda m: m["color_luminance"]["delta_unpainted_skin"]["delta_L"]),
        "mean_skin_delta_a": mean_of(lambda m: m["color_luminance"]["delta_unpainted_skin"]["delta_a"]),
        "mean_skin_delta_b": mean_of(lambda m: m["color_luminance"]["delta_unpainted_skin"]["delta_b"]),
        "mean_midtone_skin_delta_E76": mean_of(lambda m: m["color_luminance"]["delta_midtone_skin"]["delta_E76"]),
        "mean_midtone_chroma_ratio_live_to_target": mean_of(
            lambda m: m["color_luminance"]["midtone_chroma_ratio_live_to_target"]
        ),
        "mean_target_bg_L": mean_of(lambda m: m["color_luminance"]["target_background"]["lab_mean"][0]),
        "mean_live_bg_L": mean_of(lambda m: m["color_luminance"]["live_background"]["lab_mean"][0]),
    }

    report: dict[str, Any] = {
        "schema": "loft.lurtz_qa_report.v1",
        "live_tag": live_dir.name,
        "camera_calibration": {
            "live_dist_mm": LIVE_CAMERA_DIST_MM,
            "live_target_z_mm": LIVE_CAMERA_TARGET_Z_MM,
            "live_face_surface_z_mm": LIVE_FACE_SURFACE_Z_MM,
            "live_focal_mm": LIVE_FOCAL_MM,
            "live_mm_per_px": round(mm_px_live, 5),
            "target_mm_per_px_scaled_to_neutral_head_h": round(mm_px_target, 5),
            "live_neutral_head_h_px": int(live_neutral_h),
            "target_neutral_head_h_px": int(target_neutral_h),
        },
        "rtx_5080_perf": rtx_perf,
        "distill_stats": distill_stats,
        "summary": summary,
        "inter_expression": inter_expr,
        "expressions": expr_results,
        "artifacts": {
            "comparison_plate": str(out_plate),
            "qa_report_json": str(out_json),
        },
    }

    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(report, indent=2) + "\n")
    build_contact_sheet(out_plate, targets_dir, live_dir, report)
    if debug_rois_path is not None:
        save_debug_rois(debug_rois_path, targets_dir, live_dir, report, photo_masks)
    return report


def main() -> None:
    repo_root = Path(__file__).resolve().parent.parent
    ap = argparse.ArgumentParser(description="Build Lurtz Target vs Live Loft QA sheet + metrics JSON.")
    ap.add_argument("--root", type=Path, default=repo_root, help="Checkout containing out/ assets.")
    ap.add_argument("--targets-dir", type=Path, default=None)
    ap.add_argument("--live-dir", type=Path, default=None)
    ap.add_argument("--out-plate", type=Path, default=None)
    ap.add_argument("--out-json", type=Path, default=None)
    ap.add_argument("--debug-rois", type=Path, default=None, help="Optional ROI overlay sanity PNG.")
    args = ap.parse_args()

    root: Path = args.root
    targets_dir = args.targets_dir or (root / "out/photoskin_lurtz/targets")
    live_dir = args.live_dir or (root / "out/expedition_8h_heads/spurts/lurtz_expr_v5_1k")
    out_plate = args.out_plate or (root / "out/expedition_8h_heads/plates/lurtz_v5_target_vs_loft.png")
    out_json = args.out_json or (root / "out/photoskin_lurtz/lurtz_v5_qa_report.json")
    receipt_path = live_dir / "spurt_receipt.json"
    distill_path = root / "out/photoskin_lurtz/lurtz_distill_stats.json"

    report = run_qa(
        targets_dir=targets_dir,
        live_dir=live_dir,
        out_plate=out_plate,
        out_json=out_json,
        receipt_path=receipt_path,
        distill_path=distill_path,
        debug_rois_path=args.debug_rois,
    )
    print(f"Wrote plate: {out_plate}")
    print(f"Wrote report: {out_json}")
    print(json.dumps({"summary": report["summary"], "inter_expression": report["inter_expression"]}, indent=2))


if __name__ == "__main__":
    main()
