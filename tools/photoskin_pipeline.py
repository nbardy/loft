#!/usr/bin/env python3
"""Reusable PhotoSkin++ Pipeline Orchestrator (`tools/photoskin_pipeline.py`).

One CLI entrypoint turning ANY supported subject (`s0`..`s4`, `lurtz`, or a custom
GNM hero mapped to a topology slot) into verified compact GPU tables (`<= 506,000 B`):

  - `anchor`: calls `tools/render_9view_anchor_grid.py` to render an exact
    pixel-locked 3x3 9-view clay anchor grid + metadata JSON.
  - `slice`: slices a generated 3x3 clay or photo turnaround sheet into 9 named
    `1024x1024` tiles (`prof_left`, `34_left`, `front`, `34_right`, `prof_right`,
    `high_25`, `low_m25`, `held_m30`, `held_p30`) with automatic border/margin
    trim detection, divider-gutter removal / seam snapping, isotropic square pad,
    and strict 4-DOF similarity alignment audit against the anchor grid.
  - `distill`: dispatches cleanly to `tools/run_photoskin_s0.py` (humans `s0`..`s4`
    or custom GNM heroes) or `tools/run_photoskin_lurtz.py` (`lurtz`), validates
    `<= 506,000 B`, `0` flipped triangles, `>= 0.14 mm` eye clearance (humans),
    and both real + region-shuffled controls.
  - `basis`: wraps `tools/photoskin_basis.py` to synthesize a batch of `N` novel
    human characters from all available distilled heroes (`s*_photoskin.bin`)
    with deterministic seeds and per-region mixing recipes.
  - `status`: scans `out/photoskin*` and prints a summary table of every hero's
    anchors, 3x3 clay/photo sheets, distilled `.bin` bytes, mark counts,
    clay/held-out RMS, and readiness.

0 LOC in `crates/`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, Iterable, List, Mapping, Optional, Sequence, Tuple

import numpy as np
from PIL import Image
from scipy.ndimage import binary_fill_holes, label

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_basis import (  # noqa: E402
    BASIS_REGIONS,
    BasisHero,
    BasisRecipe,
    load_basis_hero,
    synthesize_from_basis,
)
from photoskin_capture import (  # noqa: E402
    AlignmentConfig,
    fit_similarity_2d,
)
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    decode_container,
)

DEFAULT_ASSET_ROOT = Path("/Users/nicholasbardy/git/loft")
DEFAULT_TILE_SIZE = 1024
DEFAULT_EYE_CLEARANCE_MIN_MM = 0.14
DEFAULT_SHUFFLE_SEED = 20261230

# Canonical 3x3 turnaround layout (exact mirror of `render_9view_anchor_grid.NINE_GRID_VIEWS`).
CANONICAL_NINE_VIEWS: Tuple[Tuple[str, float, float, bool], ...] = (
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

NINE_TILE_NAMES: Tuple[str, ...] = tuple(v[0] for v in CANONICAL_NINE_VIEWS)
_HUMAN_SUBJECT_RE = re.compile(r"^s(\d+)$")
_SHUFFLED_NAME_RE = re.compile(r"_shuffled\.bin$")
_BASIS_HERO_FILE_RE = re.compile(r"^(s\d+)_photoskin\.bin$")


def _parse_human_index(subject: str, subject_index: Optional[int]) -> Optional[int]:
    """Return numeric GNM subject slot for human subjects, or None for non-human."""
    if subject == "lurtz":
        return None
    if subject_index is not None:
        if subject_index < 0:
            raise ValueError(f"subject_index must be >= 0, got {subject_index}")
        return int(subject_index)
    m = _HUMAN_SUBJECT_RE.match(subject)
    if m:
        return int(m.group(1))
    raise ValueError(
        f"Custom hero '{subject}' requires --subject-index <N> to select its base GNM topology slot "
        "(or use s0..s4 / lurtz)."
    )


def _natural_hero_sort_key(hero_id: str) -> Tuple[int, int, str]:
    m = _HUMAN_SUBJECT_RE.match(hero_id)
    if m:
        return (0, int(m.group(1)), hero_id)
    if hero_id == "lurtz":
        return (1, 0, hero_id)
    return (2, 0, hero_id)


def _strip_bg_median(strip_rgb: np.ndarray) -> np.ndarray:
    """Estimate flat background RGB from the outer edge regions of a row/column."""
    n = strip_rgb.shape[0]
    k = max(1, min(24, n // 8))
    samples = np.concatenate([strip_rgb[:k], strip_rgb[-k:]], axis=0)
    return np.median(samples, axis=0)


def _line_is_uniform(line_rgb: np.ndarray, uniform_std_thr: float) -> bool:
    """True when a row or column has low color variance (border, gutter, or blank bg)."""
    std_mean = float(line_rgb.std(axis=0).mean())
    if std_mean > uniform_std_thr:
        return False
    med = np.median(line_rgb, axis=0)
    p95_dev = float(np.percentile(np.linalg.norm(line_rgb - med[None, :], axis=-1), 95))
    return p95_dev <= max(8.0, uniform_std_thr * 2.5)


def _count_matching_perp_bars(
    arr: np.ndarray,
    edge_color: np.ndarray,
    uniform_std_thr: float,
) -> Tuple[int, int]:
    """Count outer perpendicular columns matching `edge_color` (2D frame border bars)."""
    n_rows, n_cols = arr.shape[:2]
    max_perp = n_cols // 4
    tol = max(6.0, uniform_std_thr * 1.6)

    def _lead(view: np.ndarray) -> int:
        count = 0
        for c in range(max_perp):
            col = view[:, c, :]
            if not _line_is_uniform(col, uniform_std_thr):
                break
            if float(np.linalg.norm(np.median(col, axis=0) - edge_color)) > tol:
                break
            count = c + 1
        return count

    return _lead(arr), _lead(arr[:, ::-1, :])


def _scan_edge_trim(
    img_f: np.ndarray,
    *,
    axis: int,
    from_end: bool,
    max_trim: int,
    contrast_thr: float,
    uniform_std_thr: float,
) -> int:
    """Detect outer distinct border/margin width on one side without eating studio headroom."""
    # Reorient so we always scan along axis 0 from index 0 inward.
    arr = np.swapaxes(img_f, 0, 1) if axis == 1 else img_f
    if from_end:
        arr = arr[::-1]
    length = arr.shape[0]
    limit = min(max_trim, length // 4)
    if limit <= 0 or not _line_is_uniform(arr[0], uniform_std_thr):
        return 0

    edge_color = np.median(arr[0], axis=0)
    run_end = 0
    for i in range(limit):
        row = arr[i]
        if not _line_is_uniform(row, uniform_std_thr):
            break
        row_med = np.median(row, axis=0)
        if float(np.linalg.norm(row_med - edge_color)) > max(6.0, uniform_std_thr * 1.6):
            # Encountered a distinct second uniform band right under the outer frame.
            return i
        run_end = i + 1

    if run_end == 0 or run_end >= length - 1:
        return 0

    # Skip any matching perpendicular 2D frame border bars before sampling the tile background
    # corners immediately inside the border, so a 4-sided frame never masks its own edge while
    # dark/gray studio background meeting a shoulder at one end is NEVER trimmed as a border.
    l_bar, r_bar = _count_matching_perp_bars(arr[run_end:], edge_color, uniform_std_thr)
    inner_w = arr.shape[1] - l_bar - r_bar
    if inner_w <= 4:
        l_bar, r_bar = 0, 0
    probe_end = min(length, run_end + 4)
    inner_end = arr.shape[1] - r_bar
    k = max(2, min(24, (inner_end - l_bar) // 8))
    patch_l = arr[run_end:probe_end, l_bar : l_bar + k].reshape(-1, 3)
    patch_r = arr[run_end:probe_end, inner_end - k : inner_end].reshape(-1, 3)
    d_l = float(np.linalg.norm(np.median(patch_l, axis=0) - edge_color))
    d_r = float(np.linalg.norm(np.median(patch_r, axis=0) - edge_color))
    if min(d_l, d_r) >= contrast_thr:
        return run_end
    return 0


def detect_outer_border(
    rgb_u8: np.ndarray,
    *,
    max_trim_frac: float = 0.15,
    contrast_thr: float = 10.0,
    uniform_std_thr: float = 5.0,
) -> Tuple[int, int, int, int]:
    """Return `(top, bottom, left, right)` bounds trimming distinct outer frame/margin bands."""
    if rgb_u8.ndim != 3 or rgb_u8.shape[2] < 3:
        raise ValueError(f"Expected HxWx3 RGB array, got {rgb_u8.shape}")
    h, w = rgb_u8.shape[:2]
    img_f = rgb_u8[..., :3].astype(np.float32)
    max_h = int(h * max_trim_frac)
    max_w = int(w * max_trim_frac)

    t = _scan_edge_trim(img_f, axis=0, from_end=False, max_trim=max_h, contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr)
    b = h - _scan_edge_trim(img_f, axis=0, from_end=True, max_trim=max_h, contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr)
    l = _scan_edge_trim(img_f, axis=1, from_end=False, max_trim=max_w, contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr)
    r = w - _scan_edge_trim(img_f, axis=1, from_end=True, max_trim=max_w, contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr)

    # Safety guard: never collapse sheet below 70% of original extent.
    if (b - t) < int(0.70 * h):
        t, b = 0, h
    if (r - l) < int(0.70 * w):
        l, r = 0, w
    return int(t), int(b), int(l), int(r)


def _estimate_axis_bg_color(arr: np.ndarray, uniform_std_thr: float) -> np.ndarray:
    """Estimate flat background color from the flattest lines (immune to thin gutters & heads)."""
    stds = arr.std(axis=(1, 2))
    meds = np.median(arr, axis=1)
    flat_idx = np.nonzero(stds <= max(uniform_std_thr, float(np.percentile(stds, 15)) + 0.5))[0]
    if len(flat_idx) == 0:
        flat_idx = np.argsort(stds)[: max(1, arr.shape[0] // 8)]
    return np.median(meds[flat_idx], axis=0)


def _find_gutter_run(
    arr: np.ndarray,
    nominal: float,
    search_px: int,
    max_gutter_px: int,
    bg_color: np.ndarray,
    gutter_contrast_thr: float,
    uniform_std_thr: float,
) -> Optional[Tuple[int, int]]:
    """Find a distinct uniform divider gutter stripe `[g0, g1)` near `nominal`."""
    n = arr.shape[0]
    lo = max(1, int(round(nominal)) - search_px)
    hi = min(n - 1, int(round(nominal)) + search_px)
    if lo >= hi:
        return None

    is_gutter = np.zeros(hi - lo, dtype=bool)
    for idx, pos in enumerate(range(lo, hi)):
        line = arr[pos]
        if not _line_is_uniform(line, uniform_std_thr):
            continue
        med = np.median(line, axis=0)
        if float(np.linalg.norm(med - bg_color)) >= gutter_contrast_thr:
            is_gutter[idx] = True

    if not np.any(is_gutter):
        return None

    # Group contiguous runs and pick the run closest to `nominal` within max thickness.
    best_run: Optional[Tuple[int, int]] = None
    best_dist = float("inf")
    start: Optional[int] = None
    for idx in range(len(is_gutter) + 1):
        active = idx < len(is_gutter) and bool(is_gutter[idx])
        if active and start is None:
            start = idx
        elif not active and start is not None:
            g0 = lo + start
            g1 = lo + idx
            thickness = g1 - g0
            if 1 <= thickness <= max_gutter_px:
                # Confirm at least one flanking side outside the stripe differs from the gutter
                # (guards against mistaking a solid row background shift for a divider bar).
                g_med = np.median(arr[g0:g1].reshape(-1, 3), axis=0)
                flank_l = _strip_bg_median(arr[max(0, g0 - 1)])
                flank_r = _strip_bg_median(arr[min(n - 1, g1)])
                d_l = float(np.linalg.norm(g_med - flank_l))
                d_r = float(np.linalg.norm(g_med - flank_r))
                if d_l >= gutter_contrast_thr * 0.8 or d_r >= gutter_contrast_thr * 0.8:
                    center = 0.5 * (g0 + g1)
                    dist = abs(center - nominal)
                    if dist < best_dist:
                        best_dist = dist
                        best_run = (g0, g1)
            start = None
    return best_run


def _snap_seam_cut(
    arr: np.ndarray,
    nominal: float,
    win_px: int,
) -> Tuple[int, bool]:
    """Snap a borderless seam cut to a sharp shoulder->background transition if present."""
    n = arr.shape[0]
    nom_i = int(round(nominal))
    lo = max(2, nom_i - win_px)
    hi = min(n - 2, nom_i + win_px)
    if lo >= hi:
        return nom_i, False

    diffs = np.abs(arr[lo:hi] - arr[lo - 1 : hi - 1]).mean(axis=(1, 2))
    med_diff = float(np.median(diffs))
    stds = arr[lo - 1 : hi + 1].std(axis=(1, 2))

    # Candidate cut `pos` lies between `pos - 1` (active foreground shoulder) and `pos` (flat headroom).
    best_pos = nom_i
    best_score = 0.0
    for idx, pos in enumerate(range(lo, hi)):
        d_val = float(diffs[idx])
        if d_val < max(5.0, 2.5 * med_diff):
            continue
        std_prev = float(stds[idx])
        std_next = float(stds[idx + 1])
        # Strong shoulder-to-background transition (e.g., ImageGen shifting row seam by 3..6 px).
        if std_prev >= 5.0 and std_next <= 3.0:
            # Slightly prefer transitions closer to exact nominal third to break ties cleanly.
            score = d_val / (1.0 + 0.05 * abs(pos - nominal))
            if score > best_score:
                best_score = score
                best_pos = pos

    if best_score > 0.0:
        return int(best_pos), True
    return nom_i, False


def _detect_axis_spans(
    img_f: np.ndarray,
    *,
    axis: int,
    n: int,
    search_frac: float,
    gutter_contrast_thr: float,
    uniform_std_thr: float,
) -> Tuple[List[Tuple[int, int]], Dict[str, Any]]:
    arr = np.swapaxes(img_f, 0, 1) if axis == 1 else img_f
    length = arr.shape[0]
    exact_cuts = [int(round(k * length / float(n))) for k in range(1, n)]
    bg_color = _estimate_axis_bg_color(arr, uniform_std_thr)
    search_px = max(6, int(round(search_frac * length)))
    max_gutter_px = max(4, int(round(0.08 * length)))
    snap_win_px = max(6, int(round(0.04 * length)))

    gutters: List[Optional[Tuple[int, int]]] = []
    for k in range(1, n):
        nom = k * length / float(n)
        g = _find_gutter_run(
            arr, nom, search_px, max_gutter_px, bg_color, gutter_contrast_thr, uniform_std_thr
        )
        gutters.append(g)

    modes: List[str] = []
    spans: List[Tuple[int, int]] = []
    cursor = 0
    for k in range(n - 1):
        g = gutters[k]
        if g is not None:
            spans.append((cursor, g[0]))
            cursor = g[1]
            modes.append(f"gutter[{g[0]}:{g[1]}]")
        else:
            nom = k * length / float(n) + length / float(n)
            cut, snapped = _snap_seam_cut(arr, nom, snap_win_px)
            spans.append((cursor, cut))
            cursor = cut
            modes.append(f"snap@{cut}" if snapped else f"third@{cut}")
    spans.append((cursor, length))

    # Sanity guard: every span must be between 60% and 140% of ideal cell size.
    ideal = length / float(n)
    if any((e - s) < 0.60 * ideal or (e - s) > 1.40 * ideal for s, e in spans):
        edges = [0, *exact_cuts, length]
        spans = [(edges[i], edges[i + 1]) for i in range(n)]
        modes = ["fallback_exact_thirds"]

    info = {
        "length": int(length),
        "bg_rgb": [round(float(c), 2) for c in bg_color],
        "spans": [[int(s), int(e)] for s, e in spans],
        "modes": modes,
    }
    return spans, info


def detect_grid_spans(
    cropped_u8: np.ndarray,
    *,
    n: int = 3,
    search_frac: float = 0.06,
    gutter_contrast_thr: float = 10.0,
    uniform_std_thr: float = 5.0,
) -> Tuple[List[Tuple[int, int]], List[Tuple[int, int]], Dict[str, Any]]:
    """Detect row and column tile spans inside a border-trimmed `n x n` turnaround sheet."""
    img_f = cropped_u8[..., :3].astype(np.float32)
    row_spans, row_info = _detect_axis_spans(
        img_f, axis=0, n=n, search_frac=search_frac,
        gutter_contrast_thr=gutter_contrast_thr, uniform_std_thr=uniform_std_thr,
    )
    col_spans, col_info = _detect_axis_spans(
        img_f, axis=1, n=n, search_frac=search_frac,
        gutter_contrast_thr=gutter_contrast_thr, uniform_std_thr=uniform_std_thr,
    )
    return row_spans, col_spans, {"rows": row_info, "cols": col_info}


def pad_to_square(tile_u8: np.ndarray) -> Tuple[np.ndarray, Dict[str, int]]:
    """Pad a slightly rectangular tile isotropically to square using corner background median."""
    h, w = tile_u8.shape[:2]
    if h == w:
        return tile_u8, {"pad_top": 0, "pad_bottom": 0, "pad_left": 0, "pad_right": 0}
    side = max(h, w)
    k = max(2, min(16, min(h, w) // 8))
    corners = np.concatenate(
        [tile_u8[:k, :k].reshape(-1, 3), tile_u8[:k, -k:].reshape(-1, 3)], axis=0
    )
    bg = np.clip(np.rint(np.median(corners, axis=0)), 0, 255).astype(np.uint8)
    canvas = np.broadcast_to(bg[None, None, :], (side, side, 3)).copy()
    pad_top = (side - h) // 2
    pad_left = (side - w) // 2
    canvas[pad_top : pad_top + h, pad_left : pad_left + w] = tile_u8[..., :3]
    return canvas, {
        "pad_top": int(pad_top),
        "pad_bottom": int(side - h - pad_top),
        "pad_left": int(pad_left),
        "pad_right": int(side - w - pad_left),
    }


def _extract_foreground_mask(rgb01: np.ndarray, threshold: float = 0.055) -> np.ndarray:
    """Largest connected foreground silhouette mask against upper-corner studio background."""
    h, w = rgb01.shape[:2]
    k = max(4, min(32, min(h, w) // 16))
    upper = np.concatenate(
        [rgb01[:k, :k].reshape(-1, 3), rgb01[:k, -k:].reshape(-1, 3)], axis=0
    )
    bg = np.median(upper, axis=0)
    dist = np.linalg.norm(rgb01 - bg[None, None, :], axis=-1)
    mask = dist > threshold
    lbl, n_cc = label(mask)
    if n_cc > 1:
        sizes = np.bincount(lbl.ravel())
        sizes[0] = 0
        mask = lbl == int(np.argmax(sizes))
    return binary_fill_holes(mask)


def _extract_silhouette_anchors(mask: np.ndarray) -> Dict[str, Tuple[float, float]]:
    """Extract 8 rigid contour anchors across crown, temples, ears, cheeks, and neck."""
    ys, xs = np.nonzero(mask)
    if len(xs) < 100:
        raise ValueError("Foreground mask too small to extract alignment anchors")
    y_top = int(ys.min())
    y_bot = int(ys.max())
    span_y = max(1.0, float(y_bot - y_top))

    def _row_bounds(frac: float) -> Tuple[float, float, float]:
        yc = int(round(y_top + frac * span_y))
        band = mask[max(0, yc - 2) : min(mask.shape[0], yc + 3), :]
        cols = np.nonzero(np.any(band, axis=0))[0]
        if len(cols) == 0:
            xm = float(xs.mean())
            return xm, xm, float(yc)
        return float(cols.min()), float(cols.max()), float(yc)

    crown_cols = xs[ys <= y_top + 4]
    xl_20, xr_20, y_20 = _row_bounds(0.20)
    xl_35, xr_35, y_35 = _row_bounds(0.35)
    xl_50, xr_50, y_50 = _row_bounds(0.50)
    xl_65, xr_65, y_65 = _row_bounds(0.65)
    return {
        "crown_top": (float(np.median(crown_cols)), float(y_top)),
        "temple_left": (xr_20, y_20),
        "temple_right": (xl_20, y_20),
        "ear_upper_left": (xr_35, y_35),
        "ear_upper_right": (xl_35, y_35),
        "cheek_jaw_left": (xr_50, y_50),
        "cheek_jaw_right": (xl_50, y_50),
        "neck_mid": (0.5 * (xl_65 + xr_65), y_65),
    }


def audit_tile_against_anchor(
    tile_rgb01: np.ndarray,
    anchor_rgb01: np.ndarray,
    view_name: str,
    *,
    mask_threshold: float = 0.055,
    max_median_px: float = 1.0,
    max_p95_px: float = 2.0,
    max_scale_dev: float = 0.08,
    max_roll_deg: float = 5.0,
) -> Dict[str, Any]:
    """Run strict 4-DOF similarity audit (`tile -> anchor`) without warping."""
    if tile_rgb01.shape[:2] != anchor_rgb01.shape[:2]:
        raise ValueError(
            f"Tile and anchor resolution mismatch for {view_name}: {tile_rgb01.shape[:2]} vs {anchor_rgb01.shape[:2]}"
        )
    h, w = tile_rgb01.shape[:2]
    anchor_mask = _extract_foreground_mask(anchor_rgb01, threshold=mask_threshold)
    tile_mask = _extract_foreground_mask(tile_rgb01, threshold=mask_threshold)
    anchor_area = int(np.sum(anchor_mask))
    tile_area = int(np.sum(tile_mask))
    iou_before = float(np.sum(anchor_mask & tile_mask)) / max(float(np.sum(anchor_mask | tile_mask)), 1.0)
    area_ratio = float(tile_area) / max(float(anchor_area), 1.0)

    try:
        ref_a = _extract_silhouette_anchors(anchor_mask)
        tgt_a = _extract_silhouette_anchors(tile_mask)
    except ValueError as exc:
        return {
            "view": view_name,
            "audit_resolution": int(w),
            "accepted_strict_2px": False,
            "median_anchor_px": None,
            "p95_anchor_px": None,
            "max_anchor_px": None,
            "scale": None,
            "roll_deg": None,
            "tx_px": None,
            "ty_px": None,
            "chirality_flip": False,
            "iou_before": round(iou_before, 6),
            "iou_after": round(iou_before, 6),
            "silhouette_area_ratio": round(area_ratio, 6),
            "rejection_reasons": [str(exc)],
        }

    cfg = AlignmentConfig(
        max_median_px=max_median_px,
        max_p95_px=max_p95_px,
        max_scale_dev=max_scale_dev,
        max_roll_deg=max_roll_deg,
    )
    rep = fit_similarity_2d(tgt_a, ref_a, image_size=(w, h), config=cfg)

    iou_after = iou_before
    scale_val: Optional[float] = None
    roll_val: Optional[float] = None
    tx_val: Optional[float] = None
    ty_val: Optional[float] = None
    if rep.transform is not None:
        scale_val = float(rep.transform.scale)
        roll_val = float(rep.transform.roll_deg)
        tx_val = float(rep.transform.tx)
        ty_val = float(rep.transform.ty)
        if not rep.chirality_flip_detected and abs(scale_val - 1.0) <= 0.25 and abs(roll_val) <= 20.0:
            warped_mask = rep.transform.warp_image(tile_mask.astype(np.float32), order=0, cval=0.0) >= 0.5
            iou_after = float(np.sum(anchor_mask & warped_mask)) / max(float(np.sum(anchor_mask | warped_mask)), 1.0)

    def _finite_or_none(v: float) -> Optional[float]:
        return round(float(v), 4) if np.isfinite(v) else None

    return {
        "view": view_name,
        "audit_resolution": int(w),
        "accepted_strict_2px": bool(rep.accepted),
        "median_anchor_px": _finite_or_none(rep.median_residual_px),
        "p95_anchor_px": _finite_or_none(rep.p95_residual_px),
        "max_anchor_px": _finite_or_none(rep.max_residual_px),
        "scale": _finite_or_none(scale_val) if scale_val is not None else None,
        "roll_deg": _finite_or_none(roll_val) if roll_val is not None else None,
        "tx_px": _finite_or_none(tx_val) if tx_val is not None else None,
        "ty_px": _finite_or_none(ty_val) if ty_val is not None else None,
        "chirality_flip": bool(rep.chirality_flip_detected),
        "iou_before": round(iou_before, 6),
        "iou_after": round(iou_after, 6),
        "silhouette_area_ratio": round(area_ratio, 6),
        "rejection_reasons": list(rep.rejection_reasons),
    }


def slice_turnaround_sheet(
    sheet_path: Path,
    out_dir: Path,
    *,
    anchor_path: Optional[Path] = None,
    tile_size: int = DEFAULT_TILE_SIZE,
    prefix: str = "",
    report_path: Optional[Path] = None,
    trim_borders: bool = True,
    square_pad: bool = True,
    mask_threshold: float = 0.055,
    contrast_thr: float = 10.0,
    uniform_std_thr: float = 5.0,
) -> Dict[str, Any]:
    """Slice a 3x3 turnaround sheet into 9 named tiles + optional 4-DOF anchor audit."""
    if tile_size < 16:
        raise ValueError(f"tile_size must be >= 16, got {tile_size}")
    sheet_u8 = np.asarray(Image.open(sheet_path).convert("RGB"), dtype=np.uint8)
    orig_h, orig_w = sheet_u8.shape[:2]

    if trim_borders:
        t, b, l, r = detect_outer_border(
            sheet_u8, contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr
        )
    else:
        t, b, l, r = 0, orig_h, 0, orig_w
    cropped = sheet_u8[t:b, l:r]
    row_spans, col_spans, seam_info = detect_grid_spans(
        cropped, n=3, gutter_contrast_thr=contrast_thr, uniform_std_thr=uniform_std_thr
    )

    anchor_u8: Optional[np.ndarray] = None
    anchor_row_spans: Optional[List[Tuple[int, int]]] = None
    anchor_col_spans: Optional[List[Tuple[int, int]]] = None
    if anchor_path is not None and anchor_path.is_file():
        anchor_u8 = np.asarray(Image.open(anchor_path).convert("RGB"), dtype=np.uint8)
        ah, aw = anchor_u8.shape[:2]
        # Anchor sheets from `render_9view_anchor_grid.py` are exact borderless 3x3 grids.
        anchor_row_spans = [(k * ah // 3, (k + 1) * ah // 3) for k in range(3)]
        anchor_col_spans = [(k * aw // 3, (k + 1) * aw // 3) for k in range(3)]

    out_dir.mkdir(parents=True, exist_ok=True)
    tiles_report: List[Dict[str, Any]] = []
    accepted_count = 0

    for idx, (vname, yaw_deg, el_deg, held_out) in enumerate(CANONICAL_NINE_VIEWS):
        ri, ci = divmod(idx, 3)
        y0, y1 = row_spans[ri]
        x0, x1 = col_spans[ci]
        raw_tile = cropped[y0:y1, x0:x1]
        pad_info = {"pad_top": 0, "pad_bottom": 0, "pad_left": 0, "pad_right": 0}
        if square_pad:
            raw_tile, pad_info = pad_to_square(raw_tile)

        tile_img = Image.fromarray(raw_tile)
        if tile_img.size != (tile_size, tile_size):
            tile_img = tile_img.resize((tile_size, tile_size), Image.Resampling.LANCZOS)
        tile_path = out_dir / f"{prefix}{vname}.png"
        tile_img.save(tile_path)

        entry: Dict[str, Any] = {
            "index": idx,
            "row": ri,
            "col": ci,
            "name": vname,
            "yaw_deg": float(yaw_deg),
            "elevation_deg": float(el_deg),
            "held_out": bool(held_out),
            "source_box_cropped_xyxy": [int(x0), int(y0), int(x1), int(y1)],
            "source_box_sheet_xyxy": [int(l + x0), int(t + y0), int(l + x1), int(t + y1)],
            "square_pad": pad_info,
            "tile_path": str(tile_path),
            "tile_size": int(tile_size),
        }

        if anchor_u8 is not None and anchor_row_spans is not None and anchor_col_spans is not None:
            ay0, ay1 = anchor_row_spans[ri]
            ax0, ax1 = anchor_col_spans[ci]
            anc_img = Image.fromarray(anchor_u8[ay0:ay1, ax0:ax1])
            if anc_img.size != (tile_size, tile_size):
                anc_img = anc_img.resize((tile_size, tile_size), Image.Resampling.LANCZOS)
            tile_f = np.asarray(tile_img, dtype=np.float64) / 255.0
            anc_f = np.asarray(anc_img, dtype=np.float64) / 255.0
            audit = audit_tile_against_anchor(tile_f, anc_f, vname, mask_threshold=mask_threshold)
            entry["alignment_audit"] = audit
            if audit["accepted_strict_2px"]:
                accepted_count += 1
        tiles_report.append(entry)

    report: Dict[str, Any] = {
        "sheet_path": str(sheet_path),
        "sheet_size": [int(orig_w), int(orig_h)],
        "trim_box_xyxy": [int(l), int(t), int(r), int(b)],
        "trimmed_margins_px": {
            "top": int(t),
            "bottom": int(orig_h - b),
            "left": int(l),
            "right": int(orig_w - r),
        },
        "seams": seam_info,
        "tile_size": int(tile_size),
        "anchor_path": str(anchor_path) if (anchor_u8 is not None and anchor_path is not None) else None,
        "audit_summary": {
            "audited": anchor_u8 is not None,
            "strict_2px_accepted": int(accepted_count),
            "total_tiles": len(tiles_report),
            "mean_iou": round(
                float(np.mean([e["alignment_audit"]["iou_before"] for e in tiles_report])), 6
            ) if anchor_u8 is not None else None,
        },
        "tiles": tiles_report,
    }
    out_report = report_path or (out_dir / "slice_audit.json")
    out_report.parent.mkdir(parents=True, exist_ok=True)
    out_report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def build_anchor_command(
    subject: str,
    asset_root: Path,
    out_path: Path,
    *,
    tile_size: int = 512,
    subject_index: Optional[int] = None,
) -> Tuple[List[str], bool]:
    """Build subprocess command invoking `render_9view_anchor_grid.py`."""
    script = _TOOLS_DIR / "render_9view_anchor_grid.py"
    if subject == "lurtz":
        cli_subject = "lurtz"
        patch_subject_name = False
    else:
        s_idx = _parse_human_index(subject, subject_index)
        cli_subject = f"s{s_idx}"
        patch_subject_name = cli_subject != subject
    cmd = [
        sys.executable,
        str(script),
        "--subject", cli_subject,
        "--asset-root", str(asset_root),
        "--out", str(out_path),
        "--tile-size", str(tile_size),
    ]
    return cmd, patch_subject_name


def build_distill_command(
    subject: str,
    asset_root: Path,
    *,
    subject_index: Optional[int] = None,
    targets_dir: Optional[Path] = None,
    loft_renders_dir: Optional[Path] = None,
    tables_dir: Optional[Path] = None,
    out_dir: Optional[Path] = None,
    fit_size: int = 256,
    delight_size: int = 512,
    atlas_dim: int = 1024,
    max_iters: Optional[int] = None,
    shuffle_seed: int = DEFAULT_SHUFFLE_SEED,
) -> List[str]:
    """Build subprocess command dispatching to `run_photoskin_lurtz.py` or `run_photoskin_s0.py`."""
    if subject == "lurtz":
        script = _TOOLS_DIR / "run_photoskin_lurtz.py"
        cmd = [
            sys.executable,
            str(script),
            "--asset-root", str(asset_root),
            "--fit-size", str(fit_size),
            "--max-iters", str(5 if max_iters is None else max_iters),
        ]
        if targets_dir is not None:
            cmd.extend(["--targets-dir", str(targets_dir)])
        if tables_dir is not None:
            cmd.extend(["--tables-dir", str(tables_dir)])
        return cmd

    s_idx = _parse_human_index(subject, subject_index)
    script = _TOOLS_DIR / "run_photoskin_s0.py"
    cmd = [
        sys.executable,
        str(script),
        "--asset-root", str(asset_root),
        "--subject-index", str(s_idx),
        "--hero-id", str(subject),
        "--fit-size", str(fit_size),
        "--delight-size", str(delight_size),
        "--atlas-dim", str(atlas_dim),
        "--max-iters", str(8 if max_iters is None else max_iters),
        "--shuffle-seed", str(shuffle_seed),
    ]
    if targets_dir is not None:
        cmd.extend(["--targets-dir", str(targets_dir)])
    if loft_renders_dir is not None:
        cmd.extend(["--loft-renders-dir", str(loft_renders_dir)])
    if out_dir is not None:
        cmd.extend(["--out-dir", str(out_dir)])
    return cmd


def validate_distill_outputs(
    subject: str,
    asset_root: Path,
    *,
    out_dir: Optional[Path] = None,
    targets_dir: Optional[Path] = None,
    tables_dir: Optional[Path] = None,
    eye_clearance_min_mm: float = DEFAULT_EYE_CLEARANCE_MIN_MM,
    max_bytes: int = MAX_CONTAINER_BYTES,
) -> Dict[str, Any]:
    """Validate distilled compact GPU tables, triangle flips, eye clearance, and shuffled controls."""
    checks: List[Dict[str, Any]] = []

    def _record(name: str, ok: bool, detail: Any) -> None:
        checks.append({"check": name, "passed": bool(ok), "detail": detail})

    if subject == "lurtz":
        t_dir = targets_dir or (asset_root / "out" / "photoskin_lurtz" / "targets")
        tbl_dir = tables_dir or (asset_root / "out" / "lurtz_hero" / "tables")
        stats_path = t_dir.parent / "lurtz_distill_stats.json"
        expr_path = tbl_dir / "ExprDeltas.bin"
        skin_path = tbl_dir / "LurtzSkin104.bin"

        _record("stats_exists", stats_path.is_file(), str(stats_path))
        _record("expr_deltas_exists", expr_path.is_file(), str(expr_path))
        _record("skin104_exists", skin_path.is_file(), str(skin_path))
        total_bytes = (
            (expr_path.stat().st_size if expr_path.is_file() else 0)
            + (skin_path.stat().st_size if skin_path.is_file() else 0)
        )
        _record("within_budget_bytes", 0 < total_bytes <= max_bytes, f"{total_bytes} <= {max_bytes}")

        flips_by_expr: Dict[str, int] = {}
        if stats_path.is_file():
            stats = json.loads(stats_path.read_text(encoding="utf-8"))
            exprs = stats.get("expressions", {})
            for ename, einfo in exprs.items():
                flips_by_expr[ename] = int(einfo.get("flipped_triangles", -1))
            all_zero = bool(flips_by_expr) and all(v == 0 for v in flips_by_expr.values())
            _record("zero_flipped_triangles", all_zero, flips_by_expr)
        else:
            _record("zero_flipped_triangles", False, "missing stats json")

        passed = all(c["passed"] for c in checks)
        return {"subject": subject, "passed": passed, "total_bytes": total_bytes, "checks": checks}

    o_dir = out_dir or (asset_root / "out" / "photoskin")
    real_path = o_dir / f"{subject}_photoskin.bin"
    shuf_path = o_dir / f"{subject}_photoskin_shuffled.bin"
    stats_path = o_dir / f"{subject}_distill_stats.json"

    _record("real_bin_exists", real_path.is_file(), str(real_path))
    _record("shuffled_bin_exists", shuf_path.is_file(), str(shuf_path))
    _record("stats_exists", stats_path.is_file(), str(stats_path))

    real_dec = None
    shuf_dec = None
    real_bytes = 0
    shuf_bytes = 0

    if real_path.is_file():
        blob = real_path.read_bytes()
        real_bytes = len(blob)
        _record("real_within_budget_bytes", 0 < real_bytes <= max_bytes, f"{real_bytes} <= {max_bytes}")
        try:
            real_dec = decode_container(blob)
            _record("real_container_valid", True, {"relief": real_dec.relief_count, "pigment": real_dec.pigment_count})
        except Exception as exc:  # noqa: BLE001
            _record("real_container_valid", False, str(exc))
    else:
        _record("real_within_budget_bytes", False, "missing file")
        _record("real_container_valid", False, "missing file")

    if shuf_path.is_file():
        s_blob = shuf_path.read_bytes()
        shuf_bytes = len(s_blob)
        _record("shuffled_within_budget_bytes", 0 < shuf_bytes <= max_bytes, f"{shuf_bytes} <= {max_bytes}")
        try:
            shuf_dec = decode_container(s_blob)
            _record("shuffled_container_valid", True, {"relief": shuf_dec.relief_count, "pigment": shuf_dec.pigment_count})
        except Exception as exc:  # noqa: BLE001
            _record("shuffled_container_valid", False, str(exc))
    else:
        _record("shuffled_within_budget_bytes", False, "missing file")
        _record("shuffled_container_valid", False, "missing file")

    if real_dec is not None and shuf_dec is not None:
        counts_match = (
            real_dec.relief_count == shuf_dec.relief_count
            and real_dec.pigment_count == shuf_dec.pigment_count
        )
        _record(
            "shuffled_control_matches_counts",
            counts_match,
            {
                "real": [int(real_dec.relief_count), int(real_dec.pigment_count)],
                "shuffled": [int(shuf_dec.relief_count), int(shuf_dec.pigment_count)],
            },
        )
        bytes_differ = real_path.read_bytes() != shuf_path.read_bytes()
        _record("shuffled_differs_from_real", bytes_differ, "sha256 distinct" if bytes_differ else "identical")
    else:
        _record("shuffled_control_matches_counts", False, "missing decoded archive(s)")

    if stats_path.is_file():
        stats = json.loads(stats_path.read_text(encoding="utf-8"))
        sfc = stats.get("shape_from_clay", {})
        flips = sfc.get("flipped_triangles")
        eye_mm = sfc.get("min_eye_clearance_mm")
        _record("zero_flipped_triangles", flips == 0, flips)
        _record(
            "eye_clearance_mm",
            eye_mm is not None and float(eye_mm) >= float(eye_clearance_min_mm),
            f"{eye_mm} >= {eye_clearance_min_mm}",
        )
    else:
        _record("zero_flipped_triangles", False, "missing stats json")
        _record("eye_clearance_mm", False, "missing stats json")

    passed = all(c["passed"] for c in checks)
    return {
        "subject": subject,
        "passed": passed,
        "real_bytes": real_bytes,
        "shuffled_bytes": shuf_bytes,
        "checks": checks,
    }


def discover_basis_heroes(photoskin_dir: Path) -> List[Tuple[str, Path]]:
    """Discover all distilled human hero archives (`s*_photoskin.bin`, excluding `*_shuffled.bin`)."""
    if not photoskin_dir.is_dir():
        return []
    found: List[Tuple[str, Path]] = []
    for p in sorted(photoskin_dir.iterdir()):
        if not p.is_file() or _SHUFFLED_NAME_RE.search(p.name):
            continue
        m = _BASIS_HERO_FILE_RE.match(p.name)
        if m:
            found.append((m.group(1), p))
    found.sort(key=lambda item: _natural_hero_sort_key(item[0]))
    return found


def generate_basis_recipes(
    hero_ids: Sequence[str],
    count: int,
    *,
    base_seed: int = DEFAULT_SHUFFLE_SEED,
    prefix: str = "novel",
    shape_gain: float = 1.0,
    field_gain: float = 1.0,
    jitter_mm: float = 0.65,
    min_mark_spacing_mm: float = 0.55,
) -> List[BasisRecipe]:
    """Generate `count` deterministic region-mixing `BasisRecipe` objects over `hero_ids`."""
    if not hero_ids:
        raise ValueError("At least one distilled hero is required to generate basis recipes")
    if count < 1:
        raise ValueError(f"count must be >= 1, got {count}")

    k = len(hero_ids)
    rng = np.random.default_rng(int(base_seed))
    recipes: List[BasisRecipe] = []
    for i in range(count):
        seed_i = int(base_seed) + i * 7919
        if k == 1:
            g_w = np.array([1.0], dtype=np.float64)
            region_weights = {r: {hero_ids[0]: 1.0} for r in BASIS_REGIONS}
        else:
            # Global blend drawn from Dirichlet(1.2) for varied balanced character silhouettes.
            g_w = rng.dirichlet(np.full(k, 1.2, dtype=np.float64))
            region_weights = {}
            for r_idx, r_name in enumerate(BASIS_REGIONS):
                # Emphasize one deterministically varied hero per anatomical region so novel
                # characters mix distinct features instead of collapsing to linear averages.
                alpha = np.full(k, 0.75, dtype=np.float64)
                dom = (i + r_idx + int(rng.integers(0, k))) % k
                alpha[dom] += 2.25
                rw = rng.dirichlet(alpha)
                region_weights[r_name] = {hid: round(float(w), 6) for hid, w in zip(hero_ids, rw)}

        sg = float(shape_gain) * float(rng.uniform(0.90, 1.12))
        fg = float(field_gain) * float(rng.uniform(0.88, 1.14))
        rd = float(rng.uniform(0.88, 1.12))
        pd = float(rng.uniform(0.88, 1.12))
        recipes.append(
            BasisRecipe(
                name=f"{prefix}_{i:02d}",
                weights={hid: round(float(w), 6) for hid, w in zip(hero_ids, g_w)},
                region_weights=region_weights,
                shape_gain=round(sg, 5),
                field_gain=round(fg, 5),
                relief_density=round(rd, 5),
                pigment_density=round(pd, 5),
                mark_jitter_mm=float(jitter_mm),
                min_mark_spacing_mm=float(min_mark_spacing_mm),
                seed=seed_i,
                subject_id=i,
            )
        )
    return recipes


def run_basis_batch(
    hero_specs: Sequence[Tuple[str, Path]],
    out_dir: Path,
    *,
    count: int = 4,
    base_seed: int = DEFAULT_SHUFFLE_SEED,
    prefix: str = "novel",
    shape_gain: float = 1.0,
    field_gain: float = 1.0,
    jitter_mm: float = 0.65,
    min_mark_spacing_mm: float = 0.55,
) -> Dict[str, Any]:
    """Synthesize a batch of `count` novel verified `LPSKPP01` characters from basis heroes."""
    if not hero_specs:
        raise ValueError("No distilled basis hero archives found (expected s*_photoskin.bin)")
    heroes: List[BasisHero] = [load_basis_hero(hid, Path(p)) for hid, p in hero_specs]
    hero_ids = [h.hero_id for h in heroes]
    recipes = generate_basis_recipes(
        hero_ids,
        count,
        base_seed=base_seed,
        prefix=prefix,
        shape_gain=shape_gain,
        field_gain=field_gain,
        jitter_mm=jitter_mm,
        min_mark_spacing_mm=min_mark_spacing_mm,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    generated: List[Dict[str, Any]] = []
    for recipe in recipes:
        blob, decoded, summary = synthesize_from_basis(heroes, recipe)
        if len(blob) > MAX_CONTAINER_BYTES:
            raise ValueError(f"Synthesized archive {recipe.name} exceeds {MAX_CONTAINER_BYTES} B ({len(blob)} B)")
        # Extra decode round-trip guard.
        _ = decode_container(blob)
        out_path = out_dir / f"{recipe.name}.bin"
        out_path.write_bytes(blob)
        entry = {
            **summary,
            "path": str(out_path),
            "shape_gain": float(recipe.shape_gain),
            "field_gain": float(recipe.field_gain),
            "relief_density": float(recipe.relief_density),
            "pigment_density": float(recipe.pigment_density),
            "mark_jitter_mm": float(recipe.mark_jitter_mm),
            "min_mark_spacing_mm": float(recipe.min_mark_spacing_mm),
            "region_weights": recipe.region_weights,
            "within_budget": len(blob) <= MAX_CONTAINER_BYTES,
            "decoded_relief_count": int(decoded.relief_count),
            "decoded_pigment_count": int(decoded.pigment_count),
        }
        generated.append(entry)

    manifest = {
        "base_seed": int(base_seed),
        "count": int(count),
        "source_heroes": [{"hero_id": hid, "path": str(p)} for hid, p in hero_specs],
        "characters": generated,
    }
    manifest_path = out_dir / "basis_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return {
        "manifest_path": str(manifest_path),
        "source_heroes": hero_ids,
        "count": len(generated),
        "characters": generated,
    }


def _extract_scalar_rms(value: Any) -> Optional[float]:
    if isinstance(value, (int, float)) and np.isfinite(value):
        return float(value)
    if isinstance(value, Mapping):
        for key in ("rms", "mean", "mean_rms", "overall"):
            if key in value:
                v = _extract_scalar_rms(value[key])
                if v is not None:
                    return v
        nums = [float(v) for v in value.values() if isinstance(v, (int, float)) and np.isfinite(v)]
        if nums:
            return float(np.mean(nums))
    if isinstance(value, list):
        nums = [float(v) for v in value if isinstance(v, (int, float)) and np.isfinite(v)]
        if nums:
            return float(np.mean(nums))
    return None


def _find_held_out_rms(stats: Optional[Mapping[str, Any]], hero_dir: Optional[Path]) -> Optional[float]:
    """Read held-out RMS strictly from explicit held-out/eval fields (never conflated with fit RMS)."""
    candidate_keys = ("held_out_rms", "heldout_rms", "interpolation_rms", "eval_rms")
    if stats is not None:
        for key in candidate_keys:
            if key in stats:
                v = _extract_scalar_rms(stats[key])
                if v is not None:
                    return v
        sfc = stats.get("shape_from_clay")
        if isinstance(sfc, Mapping):
            for key in candidate_keys:
                if key in sfc:
                    v = _extract_scalar_rms(sfc[key])
                    if v is not None:
                        return v

    if hero_dir is not None and hero_dir.is_dir():
        for pat in ("*eval*.json", "*held*.json", "*rms*.json"):
            for jpath in sorted(hero_dir.glob(pat)):
                try:
                    data = json.loads(jpath.read_text(encoding="utf-8"))
                except Exception:  # noqa: BLE001
                    continue
                if isinstance(data, Mapping):
                    for key in candidate_keys:
                        if key in data:
                            v = _extract_scalar_rms(data[key])
                            if v is not None:
                                return v
    return None


def collect_status(asset_root: Path) -> Dict[str, Any]:
    """Scan `out/photoskin*` and collect readiness telemetry for every discovered hero."""
    out_root = asset_root / "out"
    photoskin_dir = out_root / "photoskin"

    hero_ids: set[str] = set()
    hero_dirs: Dict[str, Path] = {}
    if out_root.is_dir():
        for d in sorted(out_root.glob("photoskin_*")):
            if d.is_dir():
                hid = d.name[len("photoskin_") :]
                if hid:
                    hero_ids.add(hid)
                    hero_dirs[hid] = d

    if photoskin_dir.is_dir():
        for p in photoskin_dir.iterdir():
            if not p.is_file():
                continue
            if p.name.endswith("_photoskin.bin") and not _SHUFFLED_NAME_RE.search(p.name):
                hero_ids.add(p.name[: -len("_photoskin.bin")])
            elif p.name.endswith("_distill_stats.json"):
                hero_ids.add(p.name[: -len("_distill_stats.json")])

    rows: List[Dict[str, Any]] = []
    for hid in sorted(hero_ids, key=_natural_hero_sort_key):
        hdir = hero_dirs.get(hid)
        tdir = (hdir / "targets") if hdir is not None else None
        has_anchor_png = bool(tdir is not None and (tdir / f"{hid}_anchor_3x3.png").is_file())
        has_anchor_json = bool(tdir is not None and (tdir / f"{hid}_anchor_3x3.json").is_file())
        anchor_state = "YES" if (has_anchor_png and has_anchor_json) else ("IMG" if has_anchor_png else "-")
        has_clay_3x3 = bool(tdir is not None and (tdir / f"{hid}_clay_3x3.png").is_file())
        has_photo_3x3 = bool(tdir is not None and (tdir / f"{hid}_photo_3x3.png").is_file())

        bin_bytes: Optional[int] = None
        has_shuffled = False
        marks_str = "-"
        flips: Optional[int] = None
        eye_mm: Optional[float] = None
        clay_rms: Optional[float] = None
        stats_data: Optional[Dict[str, Any]] = None
        valid_distill = False
        distill_present = False

        if hid == "lurtz":
            tbl_dir = out_root / "lurtz_hero" / "tables"
            expr_p = tbl_dir / "ExprDeltas.bin"
            skin_p = tbl_dir / "LurtzSkin104.bin"
            stats_p = (hdir / "lurtz_distill_stats.json") if hdir is not None else None
            if expr_p.is_file() or skin_p.is_file():
                distill_present = True
                bin_bytes = (expr_p.stat().st_size if expr_p.is_file() else 0) + (skin_p.stat().st_size if skin_p.is_file() else 0)
            if stats_p is not None and stats_p.is_file():
                try:
                    stats_data = json.loads(stats_p.read_text(encoding="utf-8"))
                except Exception:  # noqa: BLE001
                    stats_data = None
            if stats_data is not None:
                exprs = stats_data.get("expressions", {})
                marks_str = f"{len(exprs)}expr" if exprs else "-"
                if exprs:
                    flips = sum(int(v.get("flipped_triangles", 0)) for v in exprs.values())
            if distill_present:
                valid_distill = (
                    expr_p.is_file()
                    and skin_p.is_file()
                    and bin_bytes is not None
                    and 0 < bin_bytes <= MAX_CONTAINER_BYTES
                    and flips == 0
                )
        else:
            bin_p = photoskin_dir / f"{hid}_photoskin.bin"
            shuf_p = photoskin_dir / f"{hid}_photoskin_shuffled.bin"
            stats_p = photoskin_dir / f"{hid}_distill_stats.json"
            if bin_p.is_file():
                distill_present = True
                bin_bytes = bin_p.stat().st_size
            has_shuffled = shuf_p.is_file()
            if stats_p.is_file():
                try:
                    stats_data = json.loads(stats_p.read_text(encoding="utf-8"))
                except Exception:  # noqa: BLE001
                    stats_data = None
            if stats_data is not None:
                mk = stats_data.get("marks", {})
                rc = mk.get("relief_count")
                pc = mk.get("pigment_count")
                if rc is not None and pc is not None:
                    marks_str = f"{rc}/{pc}"
                sfc = stats_data.get("shape_from_clay", {})
                if "flipped_triangles" in sfc:
                    flips = int(sfc["flipped_triangles"])
                if "min_eye_clearance_mm" in sfc and sfc["min_eye_clearance_mm"] is not None:
                    eye_mm = float(sfc["min_eye_clearance_mm"])
                clay_rms = _extract_scalar_rms(sfc.get("clay_rms_after"))
            elif bin_p.is_file():
                try:
                    dec = decode_container(bin_p.read_bytes())
                    marks_str = f"{dec.relief_count}/{dec.pigment_count}"
                except Exception:  # noqa: BLE001
                    pass
            if distill_present:
                valid_distill = (
                    bin_bytes is not None
                    and 0 < bin_bytes <= MAX_CONTAINER_BYTES
                    and has_shuffled
                    and flips == 0
                    and (eye_mm is not None and eye_mm >= DEFAULT_EYE_CLEARANCE_MIN_MM)
                )

        held_rms = _find_held_out_rms(stats_data, hdir)

        if valid_distill:
            readiness = "READY"
        elif distill_present:
            readiness = "INVALID"
        elif has_anchor_png and has_clay_3x3 and has_photo_3x3:
            readiness = "SHEETS_READY"
        elif has_anchor_png and (has_clay_3x3 or has_photo_3x3):
            readiness = "PARTIAL"
        elif has_anchor_png:
            readiness = "ANCHOR_ONLY"
        else:
            readiness = "MISSING"

        rows.append(
            {
                "hero": hid,
                "anchor": anchor_state,
                "clay_3x3": has_clay_3x3,
                "photo_3x3": has_photo_3x3,
                "bin_bytes": bin_bytes,
                "has_shuffled": has_shuffled,
                "marks": marks_str,
                "flipped_triangles": flips,
                "min_eye_clearance_mm": round(eye_mm, 3) if eye_mm is not None else None,
                "clay_rms": round(clay_rms, 4) if clay_rms is not None else None,
                "held_out_rms": round(held_rms, 4) if held_rms is not None else None,
                "readiness": readiness,
            }
        )

    basis_pool = [hid for hid, _ in discover_basis_heroes(photoskin_dir)]
    ready_count = sum(1 for r in rows if r["readiness"] == "READY")
    invalid_count = sum(1 for r in rows if r["readiness"] == "INVALID")
    return {
        "asset_root": str(asset_root),
        "total_heroes": len(rows),
        "ready_count": ready_count,
        "invalid_count": invalid_count,
        "basis_pool": basis_pool,
        "heroes": rows,
    }


def format_status_table(status: Mapping[str, Any]) -> str:
    """Format `collect_status()` output as a clean aligned ASCII table."""
    headers = (
        "Hero", "Anchor", "Clay3x3", "Photo3x3", "Bin(B)", "Shuf",
        "Marks(R/P)", "Flips", "Eye(mm)", "ClayRMS", "HeldRMS", "Readiness",
    )
    table_rows: List[Tuple[str, ...]] = []
    for h in status["heroes"]:
        bin_s = f"{h['bin_bytes']:,}" if h["bin_bytes"] is not None else "-"
        shuf_s = "n/a" if h["hero"] == "lurtz" else ("YES" if h["has_shuffled"] else "-")
        flips_s = str(h["flipped_triangles"]) if h["flipped_triangles"] is not None else "-"
        eye_s = f"{h['min_eye_clearance_mm']:.3f}" if h["min_eye_clearance_mm"] is not None else "-"
        crms_s = f"{h['clay_rms']:.4f}" if h["clay_rms"] is not None else "-"
        hrms_s = f"{h['held_out_rms']:.4f}" if h["held_out_rms"] is not None else "-"
        table_rows.append(
            (
                str(h["hero"]),
                str(h["anchor"]),
                "YES" if h["clay_3x3"] else "-",
                "YES" if h["photo_3x3"] else "-",
                bin_s,
                shuf_s,
                str(h["marks"]),
                flips_s,
                eye_s,
                crms_s,
                hrms_s,
                str(h["readiness"]),
            )
        )

    widths = [len(col) for col in headers]
    for r in table_rows:
        for i, cell in enumerate(r):
            widths[i] = max(widths[i], len(cell))

    def _fmt_row(cells: Sequence[str]) -> str:
        return " | ".join(cell.ljust(widths[i]) for i, cell in enumerate(cells))

    sep = "-+-".join("-" * w for w in widths)
    lines = [
        f"PhotoSkin++ Status ({status['asset_root']})",
        _fmt_row(headers),
        sep,
    ]
    if table_rows:
        lines.extend(_fmt_row(r) for r in table_rows)
    else:
        lines.append("(no out/photoskin* heroes found)")
    pool_s = ", ".join(status["basis_pool"]) if status["basis_pool"] else "none"
    lines.append(
        f"\nSummary: {status['ready_count']}/{status['total_heroes']} READY, "
        f"{status['invalid_count']} INVALID | Basis pool ({len(status['basis_pool'])}): {pool_s} "
        f"| Budget cap: {MAX_CONTAINER_BYTES:,} B"
    )
    return "\n".join(lines)


def _cmd_anchor(args: argparse.Namespace) -> int:
    out_path = args.out or (args.asset_root / f"out/photoskin_{args.subject}/targets/{args.subject}_anchor_3x3.png")
    cmd, patch_name = build_anchor_command(
        args.subject, args.asset_root, out_path, tile_size=args.tile_size, subject_index=args.subject_index
    )
    if args.dry_run:
        print(json.dumps({"command": cmd, "out": str(out_path), "patch_subject_name": patch_name}, indent=2))
        return 0
    subprocess.run(cmd, check=True)
    meta_path = out_path.with_suffix(".json")
    if not out_path.is_file() or not meta_path.is_file():
        print(f"ERROR: expected anchor outputs missing: {out_path}, {meta_path}", file=sys.stderr)
        return 1
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    if patch_name:
        meta["subject"] = args.subject
        meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    view_names = [v.get("name") for v in meta.get("views", [])]
    if tuple(view_names) != NINE_TILE_NAMES:
        print(f"ERROR: anchor JSON view order mismatch: {view_names}", file=sys.stderr)
        return 1
    print(json.dumps({"subject": args.subject, "anchor_png": str(out_path), "anchor_json": str(meta_path), "views": len(view_names)}, indent=2))
    return 0


def _cmd_slice(args: argparse.Namespace) -> int:
    anchor_path = args.anchor
    if anchor_path is None and args.subject is not None:
        cand = args.asset_root / f"out/photoskin_{args.subject}/targets/{args.subject}_anchor_3x3.png"
        if cand.is_file():
            anchor_path = cand
    report = slice_turnaround_sheet(
        args.sheet,
        args.out_dir,
        anchor_path=anchor_path,
        tile_size=args.tile_size,
        prefix=args.prefix,
        report_path=args.report,
        trim_borders=not args.no_trim,
        square_pad=not args.no_square_pad,
        mask_threshold=args.mask_threshold,
    )
    print(json.dumps({
        "sheet": report["sheet_path"],
        "out_dir": str(args.out_dir),
        "trimmed_margins_px": report["trimmed_margins_px"],
        "audit_summary": report["audit_summary"],
    }, indent=2))
    return 0


def _cmd_distill(args: argparse.Namespace) -> int:
    if not args.validate_only:
        cmd = build_distill_command(
            args.subject,
            args.asset_root,
            subject_index=args.subject_index,
            targets_dir=args.targets_dir,
            loft_renders_dir=args.loft_renders_dir,
            tables_dir=args.tables_dir,
            out_dir=args.out_dir,
            fit_size=args.fit_size,
            delight_size=args.delight_size,
            atlas_dim=args.atlas_dim,
            max_iters=args.max_iters,
            shuffle_seed=args.shuffle_seed,
        )
        if args.dry_run:
            print(json.dumps({"command": cmd}, indent=2))
            return 0
        subprocess.run(cmd, check=True)
    result = validate_distill_outputs(
        args.subject,
        args.asset_root,
        out_dir=args.out_dir,
        targets_dir=args.targets_dir,
        tables_dir=args.tables_dir,
        eye_clearance_min_mm=args.eye_clearance_min_mm,
    )
    print(json.dumps(result, indent=2))
    return 0 if result["passed"] else 1


def _cmd_basis(args: argparse.Namespace) -> int:
    photoskin_dir = args.photoskin_dir or (args.asset_root / "out" / "photoskin")
    if args.hero:
        hero_specs: List[Tuple[str, Path]] = []
        for spec in args.hero:
            hid, p_str = spec.split("=", 1)
            hero_specs.append((hid.strip(), Path(p_str.strip())))
    else:
        hero_specs = discover_basis_heroes(photoskin_dir)
    if not hero_specs:
        print(f"ERROR: no distilled s*_photoskin.bin heroes found in {photoskin_dir}", file=sys.stderr)
        return 1
    out_dir = args.out_dir or (photoskin_dir / "basis_batch")
    result = run_basis_batch(
        hero_specs,
        out_dir,
        count=args.count,
        base_seed=args.seed,
        prefix=args.prefix,
        shape_gain=args.shape_gain,
        field_gain=args.field_gain,
        jitter_mm=args.jitter_mm,
        min_mark_spacing_mm=args.min_mark_spacing_mm,
    )
    print(json.dumps({
        "manifest_path": result["manifest_path"],
        "source_heroes": result["source_heroes"],
        "count": result["count"],
        "bytes": [c["archive_bytes"] for c in result["characters"]],
    }, indent=2))
    return 0


def _cmd_status(args: argparse.Namespace) -> int:
    status = collect_status(args.asset_root)
    if args.json:
        print(json.dumps(status, indent=2))
    else:
        print(format_status_table(status))
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="photoskin_pipeline.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="command", required=True)

    # anchor
    p_anc = sub.add_parser("anchor", help="Render pixel-locked 3x3 9-view clay anchor grid + metadata JSON")
    p_anc.add_argument("--subject", required=True, help="s0..s4, lurtz, or custom GNM hero id")
    p_anc.add_argument("--subject-index", type=int, default=None, help="GNM topology slot for custom hero id")
    p_anc.add_argument("--asset-root", type=Path, default=DEFAULT_ASSET_ROOT)
    p_anc.add_argument("--out", type=Path, default=None)
    p_anc.add_argument("--tile-size", type=int, default=512)
    p_anc.add_argument("--dry-run", action="store_true")
    p_anc.set_defaults(func=_cmd_anchor)

    # slice
    p_sl = sub.add_parser("slice", help="Slice a 3x3 sheet into 9 named 1024x1024 tiles with trim + 4-DOF audit")
    p_sl.add_argument("--sheet", required=True, type=Path, help="Generated 3x3 clay or photo turnaround sheet")
    p_sl.add_argument("--out-dir", required=True, type=Path)
    p_sl.add_argument("--anchor", type=Path, default=None, help="Optional 3x3 anchor grid PNG for 4-DOF audit")
    p_sl.add_argument("--subject", type=str, default=None, help="Optional subject id to auto-locate anchor PNG")
    p_sl.add_argument("--asset-root", type=Path, default=DEFAULT_ASSET_ROOT)
    p_sl.add_argument("--tile-size", type=int, default=DEFAULT_TILE_SIZE)
    p_sl.add_argument("--prefix", type=str, default="", help="Optional filename prefix before view name")
    p_sl.add_argument("--report", type=Path, default=None, help="Optional JSON report path")
    p_sl.add_argument("--mask-threshold", type=float, default=0.055)
    p_sl.add_argument("--no-trim", action="store_true", help="Disable automatic outer border trim detection")
    p_sl.add_argument("--no-square-pad", action="store_true", help="Resize tiles directly without isotropic square pad")
    p_sl.set_defaults(func=_cmd_slice)

    # distill
    p_ds = sub.add_parser("distill", help="Dispatch hero distillation and validate compact GPU tables")
    p_ds.add_argument("--subject", required=True, help="s0..s4, lurtz, or custom GNM hero id")
    p_ds.add_argument("--subject-index", type=int, default=None, help="GNM topology slot for custom hero id")
    p_ds.add_argument("--asset-root", type=Path, default=DEFAULT_ASSET_ROOT)
    p_ds.add_argument("--targets-dir", type=Path, default=None)
    p_ds.add_argument("--loft-renders-dir", type=Path, default=None)
    p_ds.add_argument("--tables-dir", type=Path, default=None)
    p_ds.add_argument("--out-dir", type=Path, default=None)
    p_ds.add_argument("--fit-size", type=int, default=256)
    p_ds.add_argument("--delight-size", type=int, default=512)
    p_ds.add_argument("--atlas-dim", type=int, default=1024)
    p_ds.add_argument("--max-iters", type=int, default=None)
    p_ds.add_argument("--shuffle-seed", type=int, default=DEFAULT_SHUFFLE_SEED)
    p_ds.add_argument("--eye-clearance-min-mm", type=float, default=DEFAULT_EYE_CLEARANCE_MIN_MM)
    p_ds.add_argument("--dry-run", action="store_true")
    p_ds.add_argument("--validate-only", action="store_true")
    p_ds.set_defaults(func=_cmd_distill)

    # basis
    p_ba = sub.add_parser("basis", help="Synthesize a batch of N novel human characters from distilled heroes")
    p_ba.add_argument("--count", "-n", type=int, default=4, help="Number of novel characters to synthesize")
    p_ba.add_argument("--asset-root", type=Path, default=DEFAULT_ASSET_ROOT)
    p_ba.add_argument("--photoskin-dir", type=Path, default=None)
    p_ba.add_argument("--hero", action="append", default=None, help="Explicit `id=path` (repeatable); auto-discovers if omitted")
    p_ba.add_argument("--out-dir", type=Path, default=None)
    p_ba.add_argument("--seed", type=int, default=DEFAULT_SHUFFLE_SEED)
    p_ba.add_argument("--prefix", type=str, default="novel")
    p_ba.add_argument("--shape-gain", type=float, default=1.0)
    p_ba.add_argument("--field-gain", type=float, default=1.0)
    p_ba.add_argument("--jitter-mm", type=float, default=0.65)
    p_ba.add_argument("--min-mark-spacing-mm", type=float, default=0.55)
    p_ba.set_defaults(func=_cmd_basis)

    # status
    p_st = sub.add_parser("status", help="Scan out/photoskin* and print readiness table for every hero")
    p_st.add_argument("--asset-root", type=Path, default=DEFAULT_ASSET_ROOT)
    p_st.add_argument("--json", action="store_true")
    p_st.set_defaults(func=_cmd_status)

    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
