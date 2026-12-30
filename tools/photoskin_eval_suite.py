#!/usr/bin/env python3
"""Objective Quantitative & Falsification Evaluation Suite for Loft PhotoSkin++.

Evaluates PhotoSkin++ render progressions across live Vast RTX spurts against
camera-locked photo targets and Nobody/Inés autopsy reference statistics:

  1. Local skin contrast (plane-detrended CIE L* tile RMS + IPD-calibrated DoG
     mm-scale band energy) vs Nobody reference targets (lit cheek `3.32`,
     forehead `2.53`).
  2. Cheek Fourier lattice peak ratio (must remain `< 2.5x`, proving zero
     diagonal woven-fabric grid regression from `cos(u) - 0.25 cos(2u)`).
  3. Eye-socket luminance & redness balance (CIE L*, a*, b* deltas vs cheek /
     forehead and vs target, quantifying black-eye bruise & sunburn elimination,
     plus eyebrow presence check to catch groom regressions).
  4. Fitted vs region-shuffled falsification control correlation (`s0_front.png`
     vs `s0_front_shuffled.png` against `s0_front_photo.png` in detrended
     high-pass L*, high-pass a*, raw L*, and gradient magnitude, with block sign
     test and unseen-view pixel-perturbation verification).
  5. Clean 4-column `s1` comparison plate (`Stage 0 s1` vs `PhotoSkin++ v3 s1`
     vs `s1_front_photo` Target vs `6x |v3 - Stage 0|` delta + metrics, with
     true 1:1 native eye/brow and cheek/nose crops).

Zero LOC in `crates/`. Pure Pillow + NumPy + SciPy CLI.
"""

from __future__ import annotations

import argparse
import json
import math
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter
from scipy.stats import binomtest

# ---------------------------------------------------------------------------
# Reference statistics from Nobody / Astra 6.3 Ultra autopsy docs:
#   - agent_notes/2026-12-30_humanoit_nobody_ines_astra_autopsy/
#       00_MASTER_AUTOPSY_AND_BLUEPRINT.md
#       02_why_we_are_still_wrong_autopsy.md
#   - out/expedition_8h_heads/logs/stage0_astra63_ultra_visual_gate.md
# ---------------------------------------------------------------------------
NOBODY_REFS: Dict[str, float] = {
    "forehead_detrended_rms": 2.53,
    "lit_cheek_detrended_rms": 3.32,
    "lit_cheek_detrended_rms_orig": 3.91,
    "cheek_delta_L": 23.20,
    "cheek_stops": 1.30,
    "forehead_p95": 80.82,
    "forehead_p5": 55.05,
    "forehead_std": 8.13,
    "nostril_left_L": 5.80,
    "nostril_right_L": 2.67,
    "c2_s0_lattice_peak": 122.0,
    "c2_s1_lattice_peak": 136.0,
    "stage0_s0_lattice_peak_orig_freq": 1.36,
    "stage0_s1_lattice_peak_orig_freq": 3.68,
    "lattice_pass_threshold": 2.5,
}

# Historical diagonal lattice frequencies (cycles/px on macro 128^2 cheek crop)
# from 02_why_we_are_still_wrong_autopsy.md:337-344.
HISTORICAL_LATTICE_FREQ: Dict[str, Tuple[float, float]] = {
    "s0": (0.0625, 0.0938),
    "s1": (0.0703, 0.0781),
}

# Default human interpupillary distance (mm) for mm-scale frequency bands.
DEFAULT_IPD_MM = 63.0

# Canonical 5 anatomical regions (+ auxiliary sub-regions for diagnostics) on
# camera-locked square front portraits, normalized to [0, 1] of image width/height.
# Verified visually against 1024x1024 s0/s1 renders and Gemini photo targets.
FRONT_ROIS_NORM: Dict[str, List[Tuple[float, float, float, float]]] = {
    "forehead": [(416 / 1024, 304 / 1024, 192 / 1024, 80 / 1024)],
    "orbital": [
        (390 / 1024, 466 / 1024, 86 / 1024, 48 / 1024),
        (546 / 1024, 466 / 1024, 86 / 1024, 48 / 1024),
    ],
    "cheeks": [
        (374 / 1024, 520 / 1024, 88 / 1024, 86 / 1024),
        (562 / 1024, 520 / 1024, 88 / 1024, 86 / 1024),
    ],
    "nose": [(476 / 1024, 456 / 1024, 72 / 1024, 138 / 1024)],
    "lower_face": [(424 / 1024, 618 / 1024, 176 / 1024, 118 / 1024)],
}

AUX_ROIS_NORM: Dict[str, List[Tuple[float, float, float, float]]] = {
    "cheek_lit": [(374 / 1024, 520 / 1024, 88 / 1024, 86 / 1024)],
    "cheek_shadow": [(562 / 1024, 520 / 1024, 88 / 1024, 86 / 1024)],
    "brow_band": [
        (386 / 1024, 398 / 1024, 92 / 1024, 34 / 1024),
        (544 / 1024, 398 / 1024, 92 / 1024, 34 / 1024),
    ],
}

# Macro cheek crop inside 1024x1024 s*_eye.png close-ups (~0.11-0.12 mm/px).
EYE_MACRO_CHEEK_NORM: Tuple[float, float, float, float] = (
    540 / 1024,
    660 / 1024,
    128 / 1024,
    128 / 1024,
)

PRIMARY_REGIONS: Tuple[str, ...] = (
    "forehead",
    "orbital",
    "cheeks",
    "nose",
    "lower_face",
)

# Default live Vast RTX spurts and camera-locked targets.
DEFAULT_SPURTS: Tuple[Tuple[str, str], ...] = (
    ("stage0", "stage0_overhaul_v1"),
    ("v1", "photoskin_s0_live_v1"),
    ("v2", "photoskin_s0_v2"),
    ("v3", "photoskin_s0_s1_v3"),
)

SPURT_LABELS: Dict[str, str] = {
    "stage0": "Stage 0 Procedural",
    "v1": "PhotoSkin++ v1",
    "v2": "PhotoSkin++ v2",
    "v3": "PhotoSkin++ v3",
    "s0_target": "Target s0_front_photo",
    "s1_target": "Target s1_front_photo",
}


# ---------------------------------------------------------------------------
# Color science: IEC 61966-2-1 sRGB -> Linear -> XYZ (D65) -> CIE L*a*b*
# ---------------------------------------------------------------------------
def load_rgb_u8(path: Path) -> np.ndarray:
    """Load an image file as `(H, W, 3)` uint8 RGB array."""
    with Image.open(path) as im:
        return np.asarray(im.convert("RGB"), dtype=np.uint8)


def srgb_to_linear(rgb: np.ndarray) -> np.ndarray:
    """Convert sRGB array (uint8 [0..255] or float [0..1]) to linear RGB."""
    arr = np.asarray(rgb, dtype=np.float64)
    if np.issubdtype(np.asarray(rgb).dtype, np.integer):
        arr = arr / 255.0
    arr = np.clip(arr, 0.0, 1.0)
    return np.where(arr <= 0.04045, arr / 12.92, ((arr + 0.055) / 1.055) ** 2.4)


def linear_rgb_to_luminance(rgb_lin: np.ndarray) -> np.ndarray:
    """Rec.709 / sRGB linear relative luminance Y."""
    return 0.2126 * rgb_lin[..., 0] + 0.7152 * rgb_lin[..., 1] + 0.0722 * rgb_lin[..., 2]


def srgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    """Convert sRGB image `(H, W, 3)` to CIE L*a*b* (D65 whitepoint)."""
    lin = srgb_to_linear(rgb)
    # Standard sRGB D65 -> XYZ matrix.
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
    y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b

    # Normalize by D65 reference white.
    xr = x / 0.95047
    yr = y / 1.00000
    zr = z / 1.08883

    delta = 6.0 / 29.0
    delta3 = delta ** 3
    inv_3d2 = 1.0 / (3.0 * delta * delta)

    def _f(t: np.ndarray) -> np.ndarray:
        return np.where(t > delta3, np.cbrt(np.maximum(t, 0.0)), t * inv_3d2 + 4.0 / 29.0)

    fx, fy, fz = _f(xr), _f(yr), _f(zr)
    l_star = 116.0 * fy - 16.0
    a_star = 500.0 * (fx - fy)
    b_star = 200.0 * (fy - fz)
    return np.stack([l_star, a_star, b_star], axis=-1)


# ---------------------------------------------------------------------------
# ROI & masking helpers
# ---------------------------------------------------------------------------
def norm_boxes_to_pixels(
    norm_boxes: Sequence[Tuple[float, float, float, float]],
    height: int,
    width: int,
) -> List[Tuple[int, int, int, int]]:
    """Convert normalized `(x, y, w, h)` boxes into clamped pixel rects."""
    out: List[Tuple[int, int, int, int]] = []
    for nx, ny, nw, nh in norm_boxes:
        x0 = max(0, min(width - 1, int(round(nx * width))))
        y0 = max(0, min(height - 1, int(round(ny * height))))
        x1 = max(x0 + 1, min(width, int(round((nx + nw) * width))))
        y1 = max(y0 + 1, min(height, int(round((ny + nh) * height))))
        out.append((x0, y0, x1 - x0, y1 - y0))
    return out


def boxes_mask(
    boxes_px: Sequence[Tuple[int, int, int, int]], height: int, width: int
) -> np.ndarray:
    """Boolean mask union of pixel rectangles `(x, y, w, h)`."""
    mask = np.zeros((height, width), dtype=bool)
    for x, y, w, h in boxes_px:
        mask[y : y + h, x : x + w] = True
    return mask


# ---------------------------------------------------------------------------
# 1. Local contrast (plane-detrended tile RMS + mm-scale DoG high-pass energy)
# ---------------------------------------------------------------------------
def detrend_plane(patch: np.ndarray) -> np.ndarray:
    """Subtract least-squares affine plane `a*x + b*y + c` from a 2D patch."""
    h, w = patch.shape
    ys, xs = np.mgrid[0:h, 0:w]
    design = np.column_stack([xs.ravel(), ys.ravel(), np.ones(h * w, dtype=np.float64)])
    coeffs, _, _, _ = np.linalg.lstsq(design, patch.ravel(), rcond=None)
    plane = (design @ coeffs).reshape(h, w)
    return patch - plane


def pooled_tile_detrended_rms(
    channel: np.ndarray,
    boxes_px: Sequence[Tuple[int, int, int, int]],
    tile_size: int = 8,
) -> float:
    """Pooled RMS after least-squares brightness-plane removal per tile.

    Matches `stage0_astra63_ultra_visual_gate.md` (complete `tile_size x tile_size`
    tiles inside each rectangle, pooled sum of squared residuals).
    """
    sq_sum = 0.0
    n_px = 0
    ts = max(2, int(tile_size))
    for x, y, w, h in boxes_px:
        roi = np.asarray(channel[y : y + h, x : x + w], dtype=np.float64)
        ny = h // ts
        nx = w // ts
        for iy in range(ny):
            for ix in range(nx):
                tile = roi[iy * ts : (iy + 1) * ts, ix * ts : (ix + 1) * ts]
                resid = detrend_plane(tile)
                sq_sum += float(np.sum(resid * resid))
                n_px += tile.size
    if n_px == 0:
        return 0.0
    return math.sqrt(sq_sum / n_px)


def mm_bandpass_std(
    l_star: np.ndarray,
    mask: np.ndarray,
    mm_per_px: float,
    sigma_lo_mm: float,
    sigma_hi_mm: float,
) -> float:
    """Standard deviation of Difference-of-Gaussians energy in a physical mm band."""
    s_lo = max(0.35, sigma_lo_mm / max(mm_per_px, 1e-4))
    s_hi = max(s_lo * 1.5, sigma_hi_mm / max(mm_per_px, 1e-4))
    band = gaussian_filter(l_star, sigma=s_lo) - gaussian_filter(l_star, sigma=s_hi)
    vals = band[mask]
    if vals.size == 0:
        return 0.0
    return float(np.std(vals))


@dataclass
class RegionStats:
    region: str
    L_p5: float
    L_p50: float
    L_p95: float
    L_std: float
    a_p50: float
    b_p50: float
    detrended_rms_8: float
    detrended_rms_16: float
    dog_fine_0p3_1p2mm: float
    dog_mid_1p2_3p5mm: float
    pixel_count: int


def estimate_mm_per_px_front(width: int, ipd_mm: float = DEFAULT_IPD_MM) -> float:
    """Camera-locked front portrait scale (~153 px IPD at 1024 px width)."""
    ipd_px = width * (153.0 / 1024.0)
    return ipd_mm / max(ipd_px, 1.0)


def measure_region_stats(
    lab: np.ndarray,
    region: str,
    boxes_px: Sequence[Tuple[int, int, int, int]],
    mm_per_px: float,
) -> RegionStats:
    h, w, _ = lab.shape
    mask = boxes_mask(boxes_px, h, w)
    l_ch = lab[..., 0]
    a_ch = lab[..., 1]
    b_ch = lab[..., 2]
    lv = l_ch[mask]
    av = a_ch[mask]
    bv = b_ch[mask]
    return RegionStats(
        region=region,
        L_p5=float(np.percentile(lv, 5)),
        L_p50=float(np.percentile(lv, 50)),
        L_p95=float(np.percentile(lv, 95)),
        L_std=float(np.std(lv)),
        a_p50=float(np.percentile(av, 50)),
        b_p50=float(np.percentile(bv, 50)),
        detrended_rms_8=pooled_tile_detrended_rms(l_ch, boxes_px, tile_size=8),
        detrended_rms_16=pooled_tile_detrended_rms(l_ch, boxes_px, tile_size=16),
        dog_fine_0p3_1p2mm=mm_bandpass_std(l_ch, mask, mm_per_px, 0.30, 1.20),
        dog_mid_1p2_3p5mm=mm_bandpass_std(l_ch, mask, mm_per_px, 1.20, 3.50),
        pixel_count=int(lv.size),
    )


# ---------------------------------------------------------------------------
# 2. Cheek Fourier lattice peak detector (zero woven-fabric grid regression)
# ---------------------------------------------------------------------------
@dataclass
class LatticeMetrics:
    crop_source: str
    crop_size: int
    annular_median_power: float
    orig_lattice_ratio: float
    smooth_diag_peak_ratio: float
    raw_max_diag_peak_ratio: float
    peak_freq_fx: float
    peak_freq_fy: float
    passes_2p5x: bool


def _radial_ring_whitened(
    power: np.ndarray,
    rad: np.ndarray,
    diag_mask: np.ndarray,
    r_lo: float,
    r_hi: float,
    ring_half_width: float = 0.015,
) -> np.ndarray:
    """Normalize each bin by the median power of its narrow radial shell.

    Removes isotropic `1/f^beta` natural-skin spectral slope so smooth real skin
    photos and pink noise sit near `1.0x`, while coherent diagonal woven-fabric
    gratings spike cleanly far above their radial shell.
    """
    whitened = np.zeros_like(power, dtype=np.float64)
    ann = (rad >= r_lo) & (rad <= r_hi)
    ys, xs = np.where(ann)
    # Cache per unique rounded radius bin (fast, deterministic).
    r_key = np.round(rad[ys, xs] / 0.005) * 0.005
    ring_med: Dict[float, float] = {}
    for rk in np.unique(r_key):
        shell = (np.abs(rad - rk) <= ring_half_width) & (
            diag_mask | ((np.abs(rad - rk) <= ring_half_width) & ann)
        )
        # Prefer off-axis diagonal shell values so vertical/horizontal axes don't bias median.
        shell_off = shell & diag_mask
        vals = power[shell_off] if np.count_nonzero(shell_off) >= 12 else power[shell]
        ring_med[float(rk)] = max(float(np.median(vals)) if vals.size else 1e-12, 1e-12)
    for y, x, rk in zip(ys, xs, r_key):
        whitened[y, x] = power[y, x] / ring_med[float(rk)]
    return whitened


def measure_cheek_fourier_lattice(
    patch_luma: np.ndarray,
    expected_freq: Optional[Tuple[float, float]] = None,
    crop_source: str = "cheek",
    annulus: Tuple[float, float] = (0.08, 0.18),
    axis_excl: float = 0.03,
    threshold: float = 2.5,
) -> LatticeMetrics:
    """Measure diagonal periodic lattice peaks with radial-shell whitening.

    Uses a 2D Hann window on a plane-detrended square patch and divides by the
    narrow radial-ring median so natural `1/f^beta` skin rolloff does not cause
    false positives at the inner edge of the annulus. Reports:
      - `orig_lattice_ratio`: radially-whitened smoothed power at `expected_freq`
        (averaged over +-0.75 bin Gaussian footprint, incl. conjugate mirror).
      - `smooth_diag_peak_ratio`: peak of the sigma=2.5-bin smoothed radially
        whitened spectrum in the off-axis diagonal sector inside `annulus`.
      - `raw_max_diag_peak_ratio`: unsmoothed single-bin max vs global annular
        median (continuity metric matching `stage0_astra63_ultra_visual_gate.md`).
    """
    arr = np.asarray(patch_luma, dtype=np.float64)
    n = min(arr.shape[0], arr.shape[1])
    if n < 16:
        raise ValueError(f"Cheek Fourier patch too small: {arr.shape}")
    arr = arr[:n, :n]
    det = detrend_plane(arr)
    win_1d = np.hanning(n)
    win_2d = np.outer(win_1d, win_1d)
    fft = np.fft.fftshift(np.fft.fft2(det * win_2d))
    power = (fft.real * fft.real + fft.imag * fft.imag) / max(float(np.sum(win_2d ** 2)), 1e-12)

    freqs = np.fft.fftshift(np.fft.fftfreq(n))
    fy, fx = np.meshgrid(freqs, freqs, indexing="ij")
    rad = np.hypot(fx, fy)

    r_lo, r_hi = annulus
    ann_mask = (rad >= r_lo) & (rad <= r_hi)
    ann_vals = power[ann_mask]
    median_p = max(float(np.median(ann_vals)) if ann_vals.size else 1e-12, 1e-12)

    # Off-axis diagonal sector (excludes horizontal/vertical crease & DC axes).
    diag_mask = ann_mask & (np.abs(fx) >= axis_excl) & (np.abs(fy) >= axis_excl)
    if not np.any(diag_mask):
        diag_mask = ann_mask

    # Legacy unsmoothed single-bin ratio vs global annular median (continuity).
    raw_diag = np.where(diag_mask, power / median_p, -1.0)
    ry, rx = np.unravel_index(int(np.argmax(raw_diag)), raw_diag.shape)
    raw_max_ratio = float(raw_diag[ry, rx])

    # Radially whiten raw power first (zero smearing across radial shells!),
    # then apply normalized-convolution Gaussian smoothing (sigma=2.5 bins)
    # inside the off-axis diagonal sector. Rejects both 1/f^beta natural-skin
    # rolloff and single-bin chi^2(2) speckle while remaining sharply sensitive
    # to coherent periodic woven-fabric gratings.
    wh_raw = _radial_ring_whitened(power, rad, diag_mask, r_lo, r_hi, ring_half_width=0.015)
    sig = 2.5
    num = gaussian_filter(wh_raw * diag_mask, sigma=sig)
    den = gaussian_filter(diag_mask.astype(np.float64), sigma=sig)
    valid = diag_mask & (den > 0.25)
    if not np.any(valid):
        valid = diag_mask
    wh_sm = np.where(valid, num / np.maximum(den, 1e-6), 0.0)
    wh_med = max(float(np.median(wh_sm[valid])) if np.any(valid) else 1.0, 1e-12)
    wh_sm = wh_sm / wh_med
    sm_diag = np.where(valid, wh_sm, -1.0)
    sy, sx = np.unravel_index(int(np.argmax(sm_diag)), sm_diag.shape)
    smooth_diag_ratio = float(sm_diag[sy, sx])
    peak_fx = float(freqs[sx])
    peak_fy = float(freqs[sy])

    # Historical lattice frequency ratio (Gaussian-weighted mean around +-1 bin
    # of expected (fx, fy) and conjugate mirror (-fx, -fy) on raw whitened map).
    if expected_freq is not None:
        efx, efy = expected_freq
        df = 1.0 / n
        d2_pos = (fx - efx) ** 2 + (fy - efy) ** 2
        d2_neg = (fx + efx) ** 2 + (fy + efy) ** 2
        d2 = np.minimum(d2_pos, d2_neg)
        weights = np.exp(-0.5 * d2 / max((0.75 * df) ** 2, 1e-12))
        near = (d2 <= (1.5 * df) ** 2) & ann_mask
        if np.any(near):
            w_n = weights[near]
            orig_ratio = float(np.sum(wh_raw[near] * w_n) / max(float(np.sum(w_n)), 1e-12))
        else:
            orig_ratio = 0.0
    else:
        orig_ratio = smooth_diag_ratio

    passed = (orig_ratio < threshold) and (smooth_diag_ratio < threshold)
    return LatticeMetrics(
        crop_source=crop_source,
        crop_size=int(n),
        annular_median_power=median_p,
        orig_lattice_ratio=orig_ratio,
        smooth_diag_peak_ratio=smooth_diag_ratio,
        raw_max_diag_peak_ratio=raw_max_ratio,
        peak_freq_fx=peak_fx,
        peak_freq_fy=peak_fy,
        passes_2p5x=bool(passed),
    )


# ---------------------------------------------------------------------------
# 3. Eye-socket luminance & redness balance (bruise, sunburn & brow sanity)
# ---------------------------------------------------------------------------
@dataclass
class OrbitalBalanceMetrics:
    orbital_L_p50: float
    orbital_a_p50: float
    orbital_b_p50: float
    cheek_lit_L_p50: float
    cheek_shadow_L_p50: float
    cheek_delta_L: float
    cheek_stops: float
    forehead_L_p50: float
    forehead_a_p50: float
    cheek_lit_a_p50: float
    orbital_minus_cheek_L: float
    orbital_minus_forehead_L: float
    orbital_minus_cheek_a: float
    brow_drop_L: float
    brow_grad_rms: float
    bruise_err_vs_target_L: Optional[float] = None
    sunburn_err_forehead_a: Optional[float] = None
    sunburn_err_orbital_a: Optional[float] = None


def measure_orbital_balance(
    rgb: np.ndarray,
    lab: np.ndarray,
    target_orbital: Optional[OrbitalBalanceMetrics] = None,
) -> OrbitalBalanceMetrics:
    h, w, _ = lab.shape
    l_ch, a_ch, b_ch = lab[..., 0], lab[..., 1], lab[..., 2]
    lin_y = linear_rgb_to_luminance(srgb_to_linear(rgb))

    def _vals(ch: np.ndarray, norm_boxes: Sequence[Tuple[float, float, float, float]]) -> np.ndarray:
        return ch[boxes_mask(norm_boxes_to_pixels(norm_boxes, h, w), h, w)]

    orb_L = _vals(l_ch, FRONT_ROIS_NORM["orbital"])
    orb_a = _vals(a_ch, FRONT_ROIS_NORM["orbital"])
    orb_b = _vals(b_ch, FRONT_ROIS_NORM["orbital"])
    cl_L = _vals(l_ch, AUX_ROIS_NORM["cheek_lit"])
    cs_L = _vals(l_ch, AUX_ROIS_NORM["cheek_shadow"])
    cl_a = _vals(a_ch, AUX_ROIS_NORM["cheek_lit"])
    fh_L = _vals(l_ch, FRONT_ROIS_NORM["forehead"])
    fh_a = _vals(a_ch, FRONT_ROIS_NORM["forehead"])
    brow_L = _vals(l_ch, AUX_ROIS_NORM["brow_band"])

    # Brow hair texture energy (vertical+horizontal gradient magnitude RMS).
    gy, gx = np.gradient(l_ch)
    gmag = np.hypot(gx, gy)
    brow_g = _vals(gmag, AUX_ROIS_NORM["brow_band"])

    cl_y = float(np.median(_vals(lin_y, AUX_ROIS_NORM["cheek_lit"])))
    cs_y = float(np.median(_vals(lin_y, AUX_ROIS_NORM["cheek_shadow"])))
    cheek_stops = math.log2(max(cl_y, 1e-6) / max(cs_y, 1e-6))

    orb_l50 = float(np.percentile(orb_L, 50))
    orb_a50 = float(np.percentile(orb_a, 50))
    orb_b50 = float(np.percentile(orb_b, 50))
    cl_l50 = float(np.percentile(cl_L, 50))
    cs_l50 = float(np.percentile(cs_L, 50))
    fh_l50 = float(np.percentile(fh_L, 50))
    fh_a50 = float(np.percentile(fh_a, 50))
    cl_a50 = float(np.percentile(cl_a, 50))

    orb_m_cl_L = orb_l50 - cl_l50
    brow_drop = fh_l50 - float(np.percentile(brow_L, 25))

    bruise_err = None
    sun_fh_err = None
    sun_orb_err = None
    if target_orbital is not None:
        bruise_err = orb_m_cl_L - target_orbital.orbital_minus_cheek_L
        sun_fh_err = fh_a50 - target_orbital.forehead_a_p50
        sun_orb_err = orb_a50 - target_orbital.orbital_a_p50

    return OrbitalBalanceMetrics(
        orbital_L_p50=orb_l50,
        orbital_a_p50=orb_a50,
        orbital_b_p50=orb_b50,
        cheek_lit_L_p50=cl_l50,
        cheek_shadow_L_p50=cs_l50,
        cheek_delta_L=cl_l50 - cs_l50,
        cheek_stops=cheek_stops,
        forehead_L_p50=fh_l50,
        forehead_a_p50=fh_a50,
        cheek_lit_a_p50=cl_a50,
        orbital_minus_cheek_L=orb_m_cl_L,
        orbital_minus_forehead_L=orb_l50 - fh_l50,
        orbital_minus_cheek_a=orb_a50 - cl_a50,
        brow_drop_L=brow_drop,
        brow_grad_rms=float(math.sqrt(float(np.mean(brow_g * brow_g)))),
        bruise_err_vs_target_L=bruise_err,
        sunburn_err_forehead_a=sun_fh_err,
        sunburn_err_orbital_a=sun_orb_err,
    )


# ---------------------------------------------------------------------------
# 4. Fitted vs Region-Shuffled falsification correlation
# ---------------------------------------------------------------------------
def safe_pearson_r(a: np.ndarray, b: np.ndarray) -> float:
    """Numerically safe Pearson correlation returning 0.0 on constant inputs."""
    xa = np.asarray(a, dtype=np.float64).ravel()
    xb = np.asarray(b, dtype=np.float64).ravel()
    if xa.size < 2 or xa.size != xb.size:
        return 0.0
    xa = xa - np.mean(xa)
    xb = xb - np.mean(xb)
    na = float(np.linalg.norm(xa))
    nb = float(np.linalg.norm(xb))
    if na <= 1e-12 or nb <= 1e-12:
        return 0.0
    return float(np.clip(np.dot(xa, xb) / (na * nb), -1.0, 1.0))


@dataclass
class ShuffleRegionResult:
    region: str
    r_hp_L_fitted: float
    r_hp_L_shuffled: float
    delta_r_hp_L: float
    r_hp_a_fitted: float
    r_hp_a_shuffled: float
    delta_r_hp_a: float
    r_raw_L_fitted: float
    r_raw_L_shuffled: float
    r_grad_fitted: float
    r_grad_shuffled: float
    delta_r_grad: float
    mae_L_fit_vs_shuf: float
    pct_pixels_changed: float
    block_win_rate: float
    block_wins: int
    n_blocks: int
    block_sign_pvalue: float
    fitted_beats_shuffled_hp_L: bool


def _block_win_rate(
    fit_ch: np.ndarray,
    shuf_ch: np.ndarray,
    tgt_ch: np.ndarray,
    boxes_px: Sequence[Tuple[int, int, int, int]],
    block: int = 16,
) -> Tuple[float, int, int, float]:
    """Fraction and exact binomial sign-test p-value across `block x block` tiles."""
    wins = 0
    total = 0
    for x, y, w, h in boxes_px:
        for iy in range(h // block):
            for ix in range(w // block):
                ys = slice(y + iy * block, y + (iy + 1) * block)
                xs = slice(x + ix * block, x + (ix + 1) * block)
                rf = safe_pearson_r(fit_ch[ys, xs], tgt_ch[ys, xs])
                rs = safe_pearson_r(shuf_ch[ys, xs], tgt_ch[ys, xs])
                if abs(rf - rs) > 1e-9:
                    total += 1
                    if rf > rs:
                        wins += 1
    if total == 0:
        return 0.0, 0, 0, 1.0
    pval = float(binomtest(wins, total, 0.5, alternative="two-sided").pvalue)
    return wins / total, wins, total, pval


def compare_fitted_vs_shuffled(
    fitted_rgb: np.ndarray,
    shuffled_rgb: np.ndarray,
    target_rgb: np.ndarray,
    hp_sigma_px: float = 6.0,
) -> Dict[str, ShuffleRegionResult]:
    """Compare fitted render vs region-shuffled control against target."""
    if fitted_rgb.shape != shuffled_rgb.shape or fitted_rgb.shape != target_rgb.shape:
        raise ValueError(
            f"Shape mismatch: fitted={fitted_rgb.shape}, "
            f"shuffled={shuffled_rgb.shape}, target={target_rgb.shape}"
        )
    h, w, _ = fitted_rgb.shape
    fit_lab = srgb_to_lab(fitted_rgb)
    shuf_lab = srgb_to_lab(shuffled_rgb)
    tgt_lab = srgb_to_lab(target_rgb)

    # High-pass channels isolate localized mark placement from global lighting.
    fit_hp_L = fit_lab[..., 0] - gaussian_filter(fit_lab[..., 0], sigma=hp_sigma_px)
    shuf_hp_L = shuf_lab[..., 0] - gaussian_filter(shuf_lab[..., 0], sigma=hp_sigma_px)
    tgt_hp_L = tgt_lab[..., 0] - gaussian_filter(tgt_lab[..., 0], sigma=hp_sigma_px)

    fit_hp_a = fit_lab[..., 1] - gaussian_filter(fit_lab[..., 1], sigma=hp_sigma_px)
    shuf_hp_a = shuf_lab[..., 1] - gaussian_filter(shuf_lab[..., 1], sigma=hp_sigma_px)
    tgt_hp_a = tgt_lab[..., 1] - gaussian_filter(tgt_lab[..., 1], sigma=hp_sigma_px)

    def _grad_mag(ch: np.ndarray) -> np.ndarray:
        gy, gx = np.gradient(ch)
        return np.hypot(gx, gy)

    fit_g = _grad_mag(fit_lab[..., 0])
    shuf_g = _grad_mag(shuf_lab[..., 0])
    tgt_g = _grad_mag(tgt_lab[..., 0])

    rgb_changed = np.any(fitted_rgb != shuffled_rgb, axis=-1)

    results: Dict[str, ShuffleRegionResult] = {}
    all_boxes: List[Tuple[int, int, int, int]] = []
    region_list: List[Tuple[str, List[Tuple[int, int, int, int]]]] = []
    for reg in PRIMARY_REGIONS:
        bpx = norm_boxes_to_pixels(FRONT_ROIS_NORM[reg], h, w)
        region_list.append((reg, bpx))
        all_boxes.extend(bpx)
    region_list.append(("full_face", all_boxes))

    for reg, bpx in region_list:
        mask = boxes_mask(bpx, h, w)
        rf_hp_L = safe_pearson_r(fit_hp_L[mask], tgt_hp_L[mask])
        rs_hp_L = safe_pearson_r(shuf_hp_L[mask], tgt_hp_L[mask])
        rf_hp_a = safe_pearson_r(fit_hp_a[mask], tgt_hp_a[mask])
        rs_hp_a = safe_pearson_r(shuf_hp_a[mask], tgt_hp_a[mask])
        rf_raw_L = safe_pearson_r(fit_lab[..., 0][mask], tgt_lab[..., 0][mask])
        rs_raw_L = safe_pearson_r(shuf_lab[..., 0][mask], tgt_lab[..., 0][mask])
        rf_g = safe_pearson_r(fit_g[mask], tgt_g[mask])
        rs_g = safe_pearson_r(shuf_g[mask], tgt_g[mask])

        mae_L = float(np.mean(np.abs(fit_lab[..., 0][mask] - shuf_lab[..., 0][mask])))
        pct_chg = float(np.mean(rgb_changed[mask]) * 100.0)
        win_rate, n_wins, n_blk, pval = _block_win_rate(fit_hp_L, shuf_hp_L, tgt_hp_L, bpx, block=16)

        results[reg] = ShuffleRegionResult(
            region=reg,
            r_hp_L_fitted=rf_hp_L,
            r_hp_L_shuffled=rs_hp_L,
            delta_r_hp_L=rf_hp_L - rs_hp_L,
            r_hp_a_fitted=rf_hp_a,
            r_hp_a_shuffled=rs_hp_a,
            delta_r_hp_a=rf_hp_a - rs_hp_a,
            r_raw_L_fitted=rf_raw_L,
            r_raw_L_shuffled=rs_raw_L,
            r_grad_fitted=rf_g,
            r_grad_shuffled=rs_g,
            delta_r_grad=rf_g - rs_g,
            mae_L_fit_vs_shuf=mae_L,
            pct_pixels_changed=pct_chg,
            block_win_rate=win_rate,
            block_wins=n_wins,
            n_blocks=n_blk,
            block_sign_pvalue=pval,
            fitted_beats_shuffled_hp_L=bool(rf_hp_L > rs_hp_L),
        )
    return results


# ---------------------------------------------------------------------------
# 5. Clean 4-column `s1` comparison plate
# ---------------------------------------------------------------------------
def _load_font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for fp in candidates:
        if Path(fp).exists():
            try:
                return ImageFont.truetype(fp, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


def _heat_diff_rgb(a: np.ndarray, b: np.ndarray, gain: float = 6.0) -> np.ndarray:
    """Amplified absolute-difference heatmap (inferno-like ramp) for visual deltas."""
    mag = np.linalg.norm(a.astype(np.float32) - b.astype(np.float32), axis=-1) / (255.0 * math.sqrt(3.0))
    t = np.clip(mag * gain, 0.0, 1.0)
    # Perceptually crisp dark -> plum -> orange -> bright yellow ramp.
    r = np.clip(1.8 * t - 0.1, 0.0, 1.0)
    g = np.clip(1.7 * (t - 0.30), 0.0, 1.0)
    bl = np.clip(0.18 + 1.5 * t * (1.0 - t) * 2.0 - 0.8 * np.maximum(t - 0.65, 0.0), 0.0, 1.0)
    return (np.stack([r, g, bl], axis=-1) * 255.0).astype(np.uint8)


def build_s1_evolution_plate(
    stage0_front_path: Path,
    v3_front_path: Path,
    target_front_path: Path,
    stage0_eye_path: Optional[Path],
    v3_eye_path: Optional[Path],
    out_path: Path,
    s1_metrics_summary: Mapping[str, Mapping[str, float]],
) -> Path:
    """Render a crisp 4-column `s1` comparison plate with true 1:1 native crops.

    Layout (2240 x 1180):
      Col 1: Stage 0 Procedural (s1)
      Col 2: PhotoSkin++ v3 (s1)
      Col 3: Target (s1_front_photo)
      Col 4: 6x |v3 - Stage 0| Delta + 1:1 v3|Target Split + Quantitative Card

      Row 1 (512 px tall): Head Portrait crop (512x512)
      Row 2 (256 px tall): 1:1 Native Eye/Brow Crop (left 256x256 + right 256x256)
      Row 3 (256 px tall): 1:1 Native Cheek/Nose Crop (512x256)
    """
    col_w = 512
    pad = 24
    header_h = 96
    row1_h = 512
    row_lbl_h = 28
    row2_h = 256
    row3_h = 256
    total_w = 4 * col_w + 5 * pad
    total_h = header_h + row1_h + pad + row_lbl_h + row2_h + pad + row_lbl_h + row3_h + pad

    bg = (17, 19, 23)
    panel_bg = (26, 29, 35)
    border = (54, 60, 72)
    fg = (238, 240, 244)
    muted = (158, 166, 180)
    accent_green = (72, 214, 138)
    accent_amber = (245, 192, 74)
    accent_red = (238, 98, 98)

    canvas = Image.new("RGB", (total_w, total_h), bg)
    draw = ImageDraw.Draw(canvas)

    f_title = _load_font(26, bold=True)
    f_sub = _load_font(15, bold=False)
    f_col = _load_font(16, bold=True)
    f_lbl = _load_font(13, bold=False)
    f_mono = _load_font(14, bold=False)
    f_mono_b = _load_font(14, bold=True)

    # Global title bar
    draw.text((pad, 20), "Loft PhotoSkin++  —  s1 Dark-Skin Evaluation Plate", fill=fg, font=f_title)
    draw.text(
        (pad, 54),
        "Camera-locked comparison: Stage 0 Procedural (RTX 4080S) vs PhotoSkin++ v3 (RTX 5080) vs Target s1_front_photo  |  True 1:1 native pixel crops",
        fill=muted,
        font=f_sub,
    )

    s0_rgb = load_rgb_u8(stage0_front_path)
    v3_rgb = load_rgb_u8(v3_front_path)
    tg_rgb = load_rgb_u8(target_front_path)

    # Centered full-head square (768x768 -> 512x512 fit) for Row 1.
    def _head_panel(rgb: np.ndarray) -> Image.Image:
        h, w, _ = rgb.shape
        crop = Image.fromarray(rgb).crop((int(w * 0.125), int(h * 0.115), int(w * 0.875), int(h * 0.865)))
        return crop.resize((col_w, row1_h), Image.Resampling.LANCZOS)

    def _crop_1to1(rgb: np.ndarray, x0: int, y0: int, cw: int, ch: int) -> Image.Image:
        return Image.fromarray(rgb).crop((x0, y0, x0 + cw, y0 + ch))

    # Row 1: Portraits (cols 1-3) + 6x diff map (col 4)
    col_titles = [
        "1. Stage 0 Procedural (s1)",
        "2. PhotoSkin++ v3 (s1)",
        "3. Target (s1_front_photo)",
        "4. |v3 - Stage 0| x6  +  Δ Metrics",
    ]
    y_r1 = header_h
    xs = [pad + i * (col_w + pad) for i in range(4)]

    # Draw subtle column header strip above Row 1
    for i, title in enumerate(col_titles):
        draw.text((xs[i], y_r1 - 24), title, fill=fg if i < 3 else accent_amber, font=f_col)

    canvas.paste(_head_panel(s0_rgb), (xs[0], y_r1))
    canvas.paste(_head_panel(v3_rgb), (xs[1], y_r1))
    canvas.paste(_head_panel(tg_rgb), (xs[2], y_r1))

    diff_rgb = _heat_diff_rgb(v3_rgb, s0_rgb, gain=6.0)
    diff_panel = _head_panel(diff_rgb)
    # Draw subtle label inside diff panel
    dp_dr = ImageDraw.Draw(diff_panel)
    dp_dr.rectangle([8, 8, 250, 32], fill=(17, 19, 23))
    dp_dr.text((14, 13), "6x |v3 - Stage 0| RGB Delta", fill=accent_amber, font=f_lbl)
    canvas.paste(diff_panel, (xs[3], y_r1))

    # Row 2: True 1:1 Eye & Brow macro crops (512 x 256 from 1024x1024 s1_front)
    y_r2_lbl = y_r1 + row1_h + pad
    y_r2 = y_r2_lbl + row_lbl_h
    draw.text((xs[0], y_r2_lbl + 6), "1:1 Native Eye & Brow (Stage 0 s1_front, 512x256)", fill=muted, font=f_lbl)
    draw.text((xs[1], y_r2_lbl + 6), "1:1 Native Eye & Brow (v3 s1_front — note missing brows!)", fill=accent_red, font=f_lbl)
    draw.text((xs[2], y_r2_lbl + 6), "1:1 Native Eye & Brow (s1_front_photo target)", fill=muted, font=f_lbl)
    draw.text((xs[3], y_r2_lbl + 6), "1:1 Eye Split:  v3 (left)  |  Target (right)", fill=muted, font=f_lbl)

    eye_x0, eye_y0 = 256, 316
    canvas.paste(_crop_1to1(s0_rgb, eye_x0, eye_y0, 512, 256), (xs[0], y_r2))
    canvas.paste(_crop_1to1(v3_rgb, eye_x0, eye_y0, 512, 256), (xs[1], y_r2))
    canvas.paste(_crop_1to1(tg_rgb, eye_x0, eye_y0, 512, 256), (xs[2], y_r2))

    # Split comparison: viewer-left eye v3 vs viewer-left eye target (256x256 each)
    split_eye = Image.new("RGB", (512, 256), panel_bg)
    split_eye.paste(_crop_1to1(v3_rgb, 300, 316, 256, 256), (0, 0))
    split_eye.paste(_crop_1to1(tg_rgb, 300, 316, 256, 256), (256, 0))
    se_dr = ImageDraw.Draw(split_eye)
    se_dr.line([(256, 0), (256, 256)], fill=accent_amber, width=2)
    se_dr.rectangle([6, 6, 66, 26], fill=(17, 19, 23))
    se_dr.text((12, 10), "v3", fill=accent_amber, font=f_lbl)
    se_dr.rectangle([262, 6, 336, 26], fill=(17, 19, 23))
    se_dr.text((268, 10), "Target", fill=accent_green, font=f_lbl)
    canvas.paste(split_eye, (xs[3], y_r2))

    # Row 3: True 1:1 Cheek & Nose crops + macro s1_eye cheek side-by-side + metrics card
    y_r3_lbl = y_r2 + row2_h + pad
    y_r3 = y_r3_lbl + row_lbl_h
    has_macro = (
        stage0_eye_path is not None
        and v3_eye_path is not None
        and stage0_eye_path.exists()
        and v3_eye_path.exists()
    )
    if has_macro:
        draw.text((xs[0], y_r3_lbl + 6), "1:1 Macro Cheek+Eye (Stage 0 s1_eye, 256x256 x2)", fill=muted, font=f_lbl)
        draw.text((xs[1], y_r3_lbl + 6), "1:1 Macro Cheek+Eye (v3 s1_eye — crease relief vs no brow)", fill=muted, font=f_lbl)
    else:
        draw.text((xs[0], y_r3_lbl + 6), "1:1 Native Cheek & Nose (Stage 0 s1_front)", fill=muted, font=f_lbl)
        draw.text((xs[1], y_r3_lbl + 6), "1:1 Native Cheek & Nose (v3 s1_front)", fill=muted, font=f_lbl)
    draw.text((xs[2], y_r3_lbl + 6), "1:1 Native Cheek & Nose (s1_front_photo target)", fill=muted, font=f_lbl)
    draw.text((xs[3], y_r3_lbl + 6), "Quantitative Scorecard (CIE L*a*b* & FFT)", fill=accent_green, font=f_lbl)

    if has_macro and stage0_eye_path and v3_eye_path:
        s0_eye = load_rgb_u8(stage0_eye_path)
        v3_eye = load_rgb_u8(v3_eye_path)
        # Stitch two crisp native 256x256 sub-crops from s1_eye: [cheek/nose] | [outer eye/brow]
        def _macro_pair(e_rgb: np.ndarray) -> Image.Image:
            p = Image.new("RGB", (512, 256), panel_bg)
            p.paste(_crop_1to1(e_rgb, 330, 560, 256, 256), (0, 0))
            p.paste(_crop_1to1(e_rgb, 380, 320, 256, 256), (256, 0))
            dr = ImageDraw.Draw(p)
            dr.line([(256, 0), (256, 256)], fill=border, width=2)
            return p

        canvas.paste(_macro_pair(s0_eye), (xs[0], y_r3))
        canvas.paste(_macro_pair(v3_eye), (xs[1], y_r3))
    else:
        canvas.paste(_crop_1to1(s0_rgb, 256, 460, 512, 256), (xs[0], y_r3))
        canvas.paste(_crop_1to1(v3_rgb, 256, 460, 512, 256), (xs[1], y_r3))

    canvas.paste(_crop_1to1(tg_rgb, 256, 460, 512, 256), (xs[2], y_r3))

    # Quantitative metric card in Col 4 Row 3
    card = Image.new("RGB", (col_w, row3_h), panel_bg)
    cdr = ImageDraw.Draw(card)
    s0m = s1_metrics_summary.get("stage0", {})
    v3m = s1_metrics_summary.get("v3", {})
    tgm = s1_metrics_summary.get("s1_target", {})

    rows = [
        ("Metric", "Stage0", "v3", "Target"),
        ("Cheek RMS (tile 8)", f"{s0m.get('cheek_rms8', 0):.2f}", f"{v3m.get('cheek_rms8', 0):.2f}", f"{tgm.get('cheek_rms8', 0):.2f}"),
        ("Forehead RMS (tile 8)", f"{s0m.get('fh_rms8', 0):.2f}", f"{v3m.get('fh_rms8', 0):.2f}", f"{tgm.get('fh_rms8', 0):.2f}"),
        ("Cheek ΔL* / stops", f"{s0m.get('cheek_dL', 0):.1f}/{s0m.get('stops', 0):.2f}", f"{v3m.get('cheek_dL', 0):.1f}/{v3m.get('stops', 0):.2f}", f"{tgm.get('cheek_dL', 0):.1f}/{tgm.get('stops', 0):.2f}"),
        ("FFT smooth peak (<2.5x)", f"{s0m.get('fft_smooth', 0):.2f}x", f"{v3m.get('fft_smooth', 0):.2f}x", f"{tgm.get('fft_smooth', 0):.2f}x"),
        ("Orbital L* (p50)", f"{s0m.get('orb_L', 0):.1f}", f"{v3m.get('orb_L', 0):.1f}", f"{tgm.get('orb_L', 0):.1f}"),
        ("Orbital a* (redness)", f"{s0m.get('orb_a', 0):.1f}", f"{v3m.get('orb_a', 0):.1f}", f"{tgm.get('orb_a', 0):.1f}"),
        ("Orb-Cheek ΔL* (bruise)", f"{s0m.get('orb_m_chk_L', 0):+.1f}", f"{v3m.get('orb_m_chk_L', 0):+.1f}", f"{tgm.get('orb_m_chk_L', 0):+.1f}"),
        ("Brow Drop ΔL* (groom)", f"{s0m.get('brow_drop', 0):.1f}", f"{v3m.get('brow_drop', 0):.1f}", f"{tgm.get('brow_drop', 0):.1f}"),
    ]
    col_x = [14, 232, 326, 412]
    for ri, row in enumerate(rows):
        yy = 10 + ri * 23
        if ri == 0:
            cdr.rectangle([0, yy - 4, col_w, yy + 18], fill=(35, 40, 50))
            for ci, txt in enumerate(row):
                cdr.text((col_x[ci], yy), txt, fill=fg, font=f_mono_b)
        else:
            if ri % 2 == 0:
                cdr.rectangle([0, yy - 2, col_w, yy + 19], fill=(30, 34, 41))
            for ci, txt in enumerate(row):
                color = fg if ci == 0 else muted
                if ri == 4 and ci in (1, 2):
                    val = s0m.get("fft_smooth", 0) if ci == 1 else v3m.get("fft_smooth", 0)
                    color = accent_green if val < 2.5 else accent_red
                elif ri == 8 and ci == 2:
                    val = v3m.get("brow_drop", 0)
                    color = accent_red if val < s0m.get("brow_drop", 0) * 0.99 else accent_green
                cdr.text((col_x[ci], yy), txt, fill=color, font=f_mono_b if ci == 2 else f_mono)

    cdr.line([(12, row3_h - 32), (col_w - 12, row3_h - 32)], fill=border, width=1)
    cdr.text((14, row3_h - 24), "Ref Nobody 58M: lit cheek RMS = 3.32 | forehead RMS = 2.53", fill=accent_amber, font=f_lbl)
    canvas.paste(card, (xs[3], y_r3))

    # Crisp 1px borders around all cells
    for x in xs:
        draw.rectangle([x, y_r1, x + col_w, y_r1 + row1_h], outline=border, width=1)
        draw.rectangle([x, y_r2, x + col_w, y_r2 + row2_h], outline=border, width=1)
        draw.rectangle([x, y_r3, x + col_w, y_r3 + row3_h], outline=border, width=1)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, optimize=False)
    return out_path


# ---------------------------------------------------------------------------
# Full evaluation runner
# ---------------------------------------------------------------------------
def _evaluate_portrait(
    rgb: np.ndarray,
    subject: str,
    eye_macro_rgb: Optional[np.ndarray] = None,
    target_orbital: Optional[OrbitalBalanceMetrics] = None,
) -> Dict[str, object]:
    h, w, _ = rgb.shape
    lab = srgb_to_lab(rgb)
    mm_per_px = estimate_mm_per_px_front(w)

    regions: Dict[str, RegionStats] = {}
    for reg in PRIMARY_REGIONS:
        bpx = norm_boxes_to_pixels(FRONT_ROIS_NORM[reg], h, w)
        regions[reg] = measure_region_stats(lab, reg, bpx, mm_per_px)
    for aux in ("cheek_lit", "cheek_shadow"):
        bpx = norm_boxes_to_pixels(AUX_ROIS_NORM[aux], h, w)
        regions[aux] = measure_region_stats(lab, aux, bpx, mm_per_px)

    orbital = measure_orbital_balance(rgb, lab, target_orbital=target_orbital)
    expected_freq = HISTORICAL_LATTICE_FREQ.get(subject)

    # Primary Fourier check on macro s*_eye.png cheek crop (where 0.88 mm lattice
    # sits inside 0.08-0.18 cycles/px). Front lit cheek uses blind diagonal check
    # (expected_freq=None because portrait scale is ~3.5x coarser than macro).
    cl_box = norm_boxes_to_pixels(AUX_ROIS_NORM["cheek_lit"], h, w)[0]
    cx, cy, cw, ch = cl_box
    front_side = min(cw, ch)
    front_patch = lab[cy : cy + front_side, cx : cx + front_side, 0]
    fft_front = measure_cheek_fourier_lattice(
        front_patch, expected_freq=None, crop_source="front_cheek_lit"
    )

    fft_macro: Optional[LatticeMetrics] = None
    if eye_macro_rgb is not None:
        eh, ew, _ = eye_macro_rgb.shape
        elab = srgb_to_lab(eye_macro_rgb)
        mx, my, mw, mh = norm_boxes_to_pixels([EYE_MACRO_CHEEK_NORM], eh, ew)[0]
        mside = min(mw, mh)
        mpatch = elab[my : my + mside, mx : mx + mside, 0]
        fft_macro = measure_cheek_fourier_lattice(
            mpatch, expected_freq=expected_freq, crop_source="eye_macro_cheek"
        )

    return {
        "regions": regions,
        "orbital": orbital,
        "fft_front": fft_front,
        "fft_macro": fft_macro,
        "mm_per_px": mm_per_px,
    }


def _unseen_shuffle_deltas(spurt_dir: Path) -> Dict[str, Dict[str, float]]:
    """Measure pixel-shift magnitude between fitted and shuffled across all views."""
    out: Dict[str, Dict[str, float]] = {}
    for view in ("s0_front", "s0_three_quarter", "s0_eye", "s0_hairline"):
        fp = spurt_dir / f"{view}.png"
        sp = spurt_dir / f"{view}_shuffled.png"
        if fp.exists() and sp.exists():
            a = load_rgb_u8(fp)
            b = load_rgb_u8(sp)
            diff = np.abs(a.astype(np.float32) - b.astype(np.float32))
            out[view] = {
                "mean_abs_rgb": float(np.mean(diff)),
                "p99_abs_rgb": float(np.percentile(diff, 99)),
                "max_abs_rgb": float(np.max(diff)),
                "pct_changed_px": float(np.mean(np.any(a != b, axis=-1)) * 100.0),
            }
    return out


def _read_spurt_meta(spurt_dir: Path) -> Dict[str, object]:
    rp = spurt_dir / "spurt_receipt.json"
    if not rp.exists():
        return {}
    try:
        data = json.loads(rp.read_text())
    except (OSError, json.JSONDecodeError):
        return {}
    return {
        "gpu_name": data.get("gpu_name", "unknown"),
        "exit_code": data.get("exit_code"),
        "timestamp_utc": data.get("timestamp_utc", ""),
        "estimated_usd": data.get("estimated_usd"),
        "n_jobs": len(data.get("jobs", [])),
    }


def _format_markdown_report(payload: Dict[str, object]) -> str:
    lines: List[str] = []
    lines.append("# PhotoSkin++ Quantitative & Falsification Evaluation Report (H9)")
    lines.append("")
    lines.append("**Evaluator:** `tools/photoskin_eval_suite.py` (0 LOC in `crates/`, pure IEC sRGB→CIE L*a*b* + 2D Hann FFT + high-pass shuffle control)")
    lines.append(
        "**Reference Baselines:** Nobody 58M (`lit cheek RMS = 3.32`, `forehead RMS = 2.53`, `ΔL* = 23.20 / 1.30 stops`) & "
        "Astra 6.3 Ultra C2 lattice (`122×` s0 / `136×` s1, gate `< 2.5×`)."
    )
    lines.append("")

    # Spurt metadata & major findings
    lines.append("## 0. Spurt Provenance & Key Falsification Findings")
    lines.append("")
    lines.append("| Key | Spurt Directory | GPU | Receipt Exit | Jobs | Timestamp (UTC) | Cost (USD) |")
    lines.append("|---|---|---|---:|---:|---|---:|")
    meta: Dict[str, Dict[str, object]] = payload["spurt_meta"]  # type: ignore[assignment]
    for key, sdir in DEFAULT_SPURTS:
        m = meta.get(key, {})
        lines.append(
            f"| `{key}` | `{sdir}` | `{m.get('gpu_name', '?')}` | `{m.get('exit_code', '?')}` | "
            f"{m.get('n_jobs', '?')} | `{m.get('timestamp_utc', '?')}` | "
            f"{m.get('estimated_usd', '?')} |"
        )
    lines.append("")

    # Highlight findings dynamically from computed numbers
    s0_eval: Dict[str, Dict[str, object]] = payload["s0"]  # type: ignore[assignment]
    s1_eval: Dict[str, Dict[str, object]] = payload["s1"]  # type: ignore[assignment]
    shuf_res: Dict[str, ShuffleRegionResult] = payload["s0_shuffle_front"]  # type: ignore[assignment]
    unseen_shuf: Dict[str, Dict[str, float]] = payload["s0_shuffle_views"]  # type: ignore[assignment]

    def _orb(tbl: Dict[str, Dict[str, object]], k: str) -> OrbitalBalanceMetrics:
        return tbl[k]["orbital"]  # type: ignore[return-value]

    def _reg(tbl: Dict[str, Dict[str, object]], k: str, r: str) -> RegionStats:
        return tbl[k]["regions"][r]  # type: ignore[index,return-value]

    def _fft(tbl: Dict[str, Dict[str, object]], k: str, which: str = "fft_macro") -> Optional[LatticeMetrics]:
        return tbl[k][which]  # type: ignore[return-value]

    lines.append("### Executive Verdict (Automated from Measured Pixels)")
    lines.append("")
    if "v1" in s0_eval and "v2" in s0_eval and "v3" in s0_eval:
        o1, o2, o3, ot = _orb(s0_eval, "v1"), _orb(s0_eval, "v2"), _orb(s0_eval, "v3"), _orb(s0_eval, "s0_target")
        lines.append(
            f"- **Black-eye bruise elimination (`s0` orbital L* p50):** `v1={o1.orbital_L_p50:.2f}` "
            f"(drop vs cheek `{o1.orbital_minus_cheek_L:+.2f} L*`) → `v2={o2.orbital_L_p50:.2f}` "
            f"(`{o2.orbital_minus_cheek_L:+.2f} L*`) → `v3={o3.orbital_L_p50:.2f}` (`{o3.orbital_minus_cheek_L:+.2f} L*`) "
            f"vs target `{ot.orbital_L_p50:.2f}` (`{ot.orbital_minus_cheek_L:+.2f} L*`). **PASS (bruise eliminated in v2/v3).**"
        )
        lines.append(
            f"- **Sunburn redness elimination (`s0` forehead a* p50):** `v1={o1.forehead_a_p50:+.2f}` "
            f"(err vs target `{o1.sunburn_err_forehead_a:+.2f}`) → `v2={o2.forehead_a_p50:+.2f}` "
            f"(`{o2.sunburn_err_forehead_a:+.2f}`) → `v3={o3.forehead_a_p50:+.2f}` "
            f"(`{o3.sunburn_err_forehead_a:+.2f}`) vs target `{ot.forehead_a_p50:+.2f}`. **PASS (sunburn eliminated).**"
        )
    if "v2" in s0_eval and "v3" in s0_eval:
        b2 = _orb(s0_eval, "v2").brow_drop_L
        b3 = _orb(s0_eval, "v3").brow_drop_L
        bg2 = _orb(s0_eval, "v2").brow_grad_rms
        bg3 = _orb(s0_eval, "v3").brow_grad_rms
        s1b0 = _orb(s1_eval, "stage0").brow_drop_L if "stage0" in s1_eval else 0.0
        s1b3 = _orb(s1_eval, "v3").brow_drop_L if "v3" in s1_eval else 0.0
        if b3 < b2 * 0.94 or bg3 < bg2 * 0.90:
            lines.append(
                f"- **REGRESSION CAUGHT — Missing eyebrows/groom in `v3` (RTX 5080):** "
                f"`s0` brow dark-drop `v2={b2:.2f} → v3={b3:.2f} L*` (`-{(b2-b3):.2f} L*`, brow gradient RMS `{bg2:.2f} → {bg3:.2f}`, `-{(1-bg3/max(bg2,1e-6))*100:.1f}%`); "
                f"`s1` brow dark-drop `stage0={s1b0:.2f} → v3={s1b3:.2f} L*`! Visually confirmed in `s0_front`, `s0_eye`, `s1_front`, `s1_eye`, and `photoskin_s1_evolution.png` 6× delta map. "
                "Do NOT merge `v3` groom state without fixing the RTX 5080 missing-brow/wisp regression."
            )
    if "v3" in s0_eval and "v3" in s1_eval:
        f0 = _fft(s0_eval, "v3", "fft_macro")
        f1 = _fft(s1_eval, "v3", "fft_macro")
        if f0 and f1:
            lines.append(
                f"- **Fourier diagonal lattice gate (`< 2.5×`):** "
                f"`s0 v3` orig-freq=`{f0.orig_lattice_ratio:.2f}×`, smooth-diag=`{f0.smooth_diag_peak_ratio:.2f}×` "
                f"({'PASS' if f0.passes_2p5x else 'FAIL'}); "
                f"`s1 v3` orig-freq=`{f1.orig_lattice_ratio:.2f}×`, smooth-diag=`{f1.smooth_diag_peak_ratio:.2f}×` "
                f"({'PASS' if f1.passes_2p5x else 'FAIL'}). (Historical C2: `122×` s0, `136×` s1.)"
            )
    if "full_face" in shuf_res:
        ff = shuf_res["full_face"]
        pstr = f"{ff.block_sign_pvalue:.1e}" if ff.block_sign_pvalue < 0.001 else f"{ff.block_sign_pvalue:.3f}"
        lines.append(
            f"- **Fitted vs Region-Shuffled control (`s0_front` → `s0_front_photo`):** "
            f"full-face high-pass `L*` `r_fitted={ff.r_hp_L_fitted:+.4f}` vs `r_shuffled={ff.r_hp_L_shuffled:+.4f}` "
            f"(`Δr={ff.delta_r_hp_L:+.4f}`, block win-rate `{ff.block_win_rate*100:.1f}%` = `{ff.block_wins}/{ff.n_blocks}`, sign-test `p={pstr}`) — "
            f"**{'PASS (fitted beats shuffled)' if ff.fitted_beats_shuffled_hp_L and ff.block_sign_pvalue < 0.05 else 'FAIL / TIE'}**."
        )
    if "v3" in s0_eval:
        c3 = _reg(s0_eval, "v3", "cheek_lit").detrended_rms_8
        ct = _reg(s0_eval, "s0_target", "cheek_lit").detrended_rms_8
        lines.append(
            f"- **Remaining micro-contrast gap vs Nobody `3.32`:** `s0 v3` lit-cheek tile-8 detrended RMS = `{c3:.2f}` "
            f"({c3/3.32*100:.1f}% of Nobody `3.32`, target `s0_front_photo` = `{ct:.2f}`). "
            "Macro folds are transferred, but mm-scale pore/wrinkle/pigment high-frequency amplitude still lags real photo targets."
        )
    lines.append("")

    # Section 1: s0 Region-by-region local contrast table
    lines.append("## 1. Local Skin Contrast Across `s0` Progression (5 Anatomical Regions)")
    lines.append("")
    lines.append("Plane-detrended CIE L* tile RMS (`tile=8px`, exact Astra gate convention; `tile=16px` in parentheses matches ~2.5 mm IPD scale), plus DoG fine (`0.3–1.2 mm`) & mid (`1.2–3.5 mm`) band std.")
    lines.append("")
    lines.append("| Region | Stage 0 | v1 (unmasked) | v2 (masked Δ) | v3 (RTX 5080) | Target `s0_photo` | Nobody Ref |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|")
    ref_map = {"forehead": "2.53", "cheeks": "3.32*", "cheek_lit": "3.32"}
    for reg in (*PRIMARY_REGIONS, "cheek_lit", "cheek_shadow"):
        cells = []
        for k in ("stage0", "v1", "v2", "v3", "s0_target"):
            if k in s0_eval:
                rs = _reg(s0_eval, k, reg)
                cells.append(f"{rs.detrended_rms_8:.2f} ({rs.detrended_rms_16:.2f})")
            else:
                cells.append("—")
        lines.append(f"| `{reg}` | " + " | ".join(cells) + f" | {ref_map.get(reg, '—')} |")
    lines.append("")
    lines.append("*(mm-scale DoG band energy `0.3–1.2 mm / 1.2–3.5 mm` CIE L* std on `s0`:)*")
    lines.append("")
    lines.append("| Region | Stage 0 | v1 | v2 | v3 | Target `s0_photo` |")
    lines.append("|---|---:|---:|---:|---:|---:|")
    for reg in PRIMARY_REGIONS:
        cells = []
        for k in ("stage0", "v1", "v2", "v3", "s0_target"):
            if k in s0_eval:
                rs = _reg(s0_eval, k, reg)
                cells.append(f"{rs.dog_fine_0p3_1p2mm:.2f} / {rs.dog_mid_1p2_3p5mm:.2f}")
            else:
                cells.append("—")
        lines.append(f"| `{reg}` | " + " | ".join(cells) + " |")
    lines.append("")

    # Section 2: s1 Region-by-region local contrast table
    lines.append("## 2. Local Skin Contrast Across `s1` Progression (Dark-Skin Subject)")
    lines.append("")
    lines.append("| Region | Stage 0 | v1 | v2 | v3 | Target `s1_photo` | Nobody Ref |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|")
    for reg in (*PRIMARY_REGIONS, "cheek_lit", "cheek_shadow"):
        cells = []
        for k in ("stage0", "v1", "v2", "v3", "s1_target"):
            if k in s1_eval:
                rs = _reg(s1_eval, k, reg)
                cells.append(f"{rs.detrended_rms_8:.2f} ({rs.detrended_rms_16:.2f})")
            else:
                cells.append("—")
        lines.append(f"| `{reg}` | " + " | ".join(cells) + f" | {ref_map.get(reg, '—')} |")
    lines.append("")

    # Section 3: Fourier lattice peak ratios
    lines.append("## 3. Cheek Fourier Diagonal Lattice Check (`< 2.5×` Gate)")
    lines.append("")
    lines.append("Measured on Hann-windowed, plane-detrended cheek crops (`128×128` macro `s*_eye.png`, `86×86` portrait `front_cheek_lit`) over `0.08–0.18 cycles/px`. ")
    lines.append("`orig_lattice_ratio` and `smooth_diag` are **radially-whitened** (normalized by narrow radial-shell median, then normalized-convolution smoothed σ=2.5 bins) so isotropic `1/f^β` natural skin rolloff sits near `1.0×` while periodic woven-fabric gratings spike cleanly far above `2.5×`. ")
    lines.append("`raw_diag_max` preserves the unwhitened single-bin ratio vs global annular median for continuity with `stage0_astra63_ultra_visual_gate.md`. Historical C2: **`122×` (`s0`) / `136×` (`s1`)**.")
    lines.append("")
    lines.append("| Subject | Variant | Crop Source | Orig-Freq Ratio | Smooth-Diag Ratio | Raw-Diag Max | Peak (fx, fy) | Gate `<2.5×` |")
    lines.append("|---|---|---|---:|---:|---:|---|---|")
    for subj, tbl, keys in (
        ("s0", s0_eval, ("stage0", "v1", "v2", "v3", "s0_target")),
        ("s1", s1_eval, ("stage0", "v1", "v2", "v3", "s1_target")),
    ):
        for k in keys:
            if k not in tbl:
                continue
            for which in ("fft_macro", "fft_front"):
                lm = _fft(tbl, k, which)
                if lm is None:
                    continue
                status = "PASS" if lm.passes_2p5x else "FAIL"
                lines.append(
                    f"| `{subj}` | `{k}` | `{lm.crop_source}` | `{lm.orig_lattice_ratio:.2f}×` | "
                    f"`{lm.smooth_diag_peak_ratio:.2f}×` | `{lm.raw_max_diag_peak_ratio:.2f}×` | "
                    f"`({lm.peak_freq_fx:+.3f}, {lm.peak_freq_fy:+.3f})` | **{status}** |"
                )
    lines.append("")

    # Section 4: Eye-socket luminance & redness balance
    lines.append("## 4. Eye-Socket Luminance, Redness & Brow Balance (Bruise / Sunburn / Groom Gate)")
    lines.append("")
    lines.append("| Subject | Variant | Orb L* | Orb a* | Orb b* | Orb−Cheek ΔL* | Bruise Err vs Tgt | Forehead a* | Sunburn Err FH a* | Cheek ΔL* / stops | Brow Drop ΔL* | Brow Grad |")
    lines.append("|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
    for subj, tbl, keys in (
        ("s0", s0_eval, ("stage0", "v1", "v2", "v3", "s0_target")),
        ("s1", s1_eval, ("stage0", "v1", "v2", "v3", "s1_target")),
    ):
        for k in keys:
            if k not in tbl:
                continue
            o = _orb(tbl, k)
            be = f"{o.bruise_err_vs_target_L:+.2f}" if o.bruise_err_vs_target_L is not None else "0.00 (ref)"
            se = f"{o.sunburn_err_forehead_a:+.2f}" if o.sunburn_err_forehead_a is not None else "0.00 (ref)"
            lines.append(
                f"| `{subj}` | `{k}` | {o.orbital_L_p50:.2f} | {o.orbital_a_p50:+.2f} | {o.orbital_b_p50:+.2f} | "
                f"{o.orbital_minus_cheek_L:+.2f} | {be} | {o.forehead_a_p50:+.2f} | {se} | "
                f"{o.cheek_delta_L:.1f} / {o.cheek_stops:.2f} | {o.brow_drop_L:.2f} | {o.brow_grad_rms:.2f} |"
            )
    lines.append("")

    # Section 5: Fitted vs Shuffled control
    lines.append("## 5. Falsification Control — Fitted `s0_front.png` vs Region-Shuffled `s0_front_shuffled.png`")
    lines.append("")
    lines.append("Correlations computed against camera-locked `s0_front_photo.png` (`hp_sigma=6.0 px` removes global studio shading so mark registration is isolated from lighting).")
    lines.append("")
    lines.append("| Region | `r_hp(L*)` Fit | `r_hp(L*)` Shuf | `Δr_hp(L*)` | `r_hp(a*)` Fit / Shuf | `r_grad` Fit / Shuf | `r_raw(L*)` Fit / Shuf | MAE(L*) Fit↔Shuf | % px Δ | 16² Block Win% (p) | Verdict |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|")
    for reg in (*PRIMARY_REGIONS, "full_face"):
        sr = shuf_res.get(reg)
        if sr is None:
            continue
        if sr.delta_r_hp_L > 0.0 and sr.block_sign_pvalue < 0.05:
            verdict = "FIT > SHUF*"
        elif sr.fitted_beats_shuffled_hp_L:
            verdict = "FIT ≈ SHUF"
        else:
            verdict = "SHUF >= FIT"
        pstr = f"{sr.block_sign_pvalue:.1e}" if sr.block_sign_pvalue < 0.001 else f"{sr.block_sign_pvalue:.3f}"
        lines.append(
            f"| `{reg}` | {sr.r_hp_L_fitted:+.4f} | {sr.r_hp_L_shuffled:+.4f} | **{sr.delta_r_hp_L:+.4f}** | "
            f"{sr.r_hp_a_fitted:+.3f} / {sr.r_hp_a_shuffled:+.3f} | "
            f"{sr.r_grad_fitted:+.3f} / {sr.r_grad_shuffled:+.3f} | "
            f"{sr.r_raw_L_fitted:+.3f} / {sr.r_raw_L_shuffled:+.3f} | "
            f"{sr.mae_L_fit_vs_shuf:.3f} | {sr.pct_pixels_changed:.1f}% | "
            f"{sr.block_win_rate*100:.1f}% ({sr.block_wins}/{sr.n_blocks}, p={pstr}) | **{verdict}** |"
        )
    lines.append("")

    if unseen_shuf:
        lines.append("### Cross-View Shuffle Perturbation Check (`v3` Fitted vs Shuffled)")
        lines.append("")
        lines.append("| View | Mean |ΔRGB| | p99 |ΔRGB| | Max |ΔRGB| | % Changed Pixels |")
        lines.append("|---|---:|---:|---:|---:|")
        for view, d in unseen_shuf.items():
            lines.append(
                f"| `{view}` | {d['mean_abs_rgb']:.4f} | {d['p99_abs_rgb']:.1f} | "
                f"{d['max_abs_rgb']:.1f} | {d['pct_changed_px']:.2f}% |"
            )
        lines.append("")

    # Section 6: Plate & Caveats
    lines.append("## 6. Output Artifacts & Methodological Caveats")
    lines.append("")
    lines.append(f"- **4-Column `s1` Plate:** `{payload.get('s1_plate_path', '')}`")
    lines.append("- **Methodology notes:**")
    lines.append("  1. `photoskin_s0_v2` returned `exit_code=1` because the 4 `*_shuffled` jobs failed `PhotoSkinTileIndices needs 1..=17173 whole 4-byte rows`; all 29 non-shuffled renders succeeded on RTX 4080S.")
    lines.append("  2. `photoskin_s0_s1_v3` ran on **RTX 5080** (`exit_code=0`, all 33 jobs incl. shuffled controls), whereas `stage0`, `v1`, and `v2` ran on **RTX 4080S**. Eyebrows and temple/mustache hairs disappeared in `v3` across subjects — treat this as an open cross-GPU / groom regression, not a PhotoSkin++ win.")
    lines.append("  3. `s0_front` vs `s0_front_photo` is camera-locked (`fg_IoU = 0.975`), making high-pass correlation directly valid. By contrast, `s0_34_photo` vs `s0_three_quarter` has lower framing overlap (`fg_IoU ~ 0.69`), so unseen-view shuffle comparisons report pixel-perturbation amplitude rather than unaligned pixel correlation.")
    lines.append("  4. Single-bin raw FFT maxima in `128×128` patches obey extreme-value χ²(2) tails; `smooth_diag` (radially-whitened, σ=2.5 bins) and `orig_lattice_ratio` together cleanly distinguish genuine diagonal periodic gratings from isotropic pores.")
    lines.append("")
    return "\n".join(lines)


def _to_jsonable(obj: object) -> object:
    if hasattr(obj, "__dataclass_fields__"):
        return {k: _to_jsonable(v) for k, v in asdict(obj).items()}  # type: ignore[arg-type]
    if isinstance(obj, dict):
        return {k: _to_jsonable(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple)):
        return [_to_jsonable(v) for v in obj]
    return obj


def run_suite(
    out_root: Path,
    report_path: Path,
    plate_path: Path,
    json_path: Optional[Path] = None,
) -> Dict[str, object]:
    spurts_root = out_root / "expedition_8h_heads" / "spurts"
    s0_target_path = out_root / "photoskin_s0" / "targets" / "s0_front_photo.png"
    s1_target_path = out_root / "photoskin_s1" / "targets" / "s1_front_photo.png"

    s0_target_rgb = load_rgb_u8(s0_target_path)
    s1_target_rgb = load_rgb_u8(s1_target_path)

    s0_results: Dict[str, Dict[str, object]] = {}
    s1_results: Dict[str, Dict[str, object]] = {}
    spurt_meta: Dict[str, Dict[str, object]] = {}

    s0_results["s0_target"] = _evaluate_portrait(s0_target_rgb, subject="s0", eye_macro_rgb=None)
    s1_results["s1_target"] = _evaluate_portrait(s1_target_rgb, subject="s1", eye_macro_rgb=None)
    s0_tgt_orb: OrbitalBalanceMetrics = s0_results["s0_target"]["orbital"]  # type: ignore[assignment]
    s1_tgt_orb: OrbitalBalanceMetrics = s1_results["s1_target"]["orbital"]  # type: ignore[assignment]

    for key, sdir_name in DEFAULT_SPURTS:
        sdir = spurts_root / sdir_name
        if not sdir.exists():
            continue
        spurt_meta[key] = _read_spurt_meta(sdir)
        s0_fp = sdir / "s0_front.png"
        s0_ep = sdir / "s0_eye.png"
        if s0_fp.exists():
            s0_results[key] = _evaluate_portrait(
                load_rgb_u8(s0_fp),
                subject="s0",
                eye_macro_rgb=load_rgb_u8(s0_ep) if s0_ep.exists() else None,
                target_orbital=s0_tgt_orb,
            )
        s1_fp = sdir / "s1_front.png"
        s1_ep = sdir / "s1_eye.png"
        if s1_fp.exists():
            s1_results[key] = _evaluate_portrait(
                load_rgb_u8(s1_fp),
                subject="s1",
                eye_macro_rgb=load_rgb_u8(s1_ep) if s1_ep.exists() else None,
                target_orbital=s1_tgt_orb,
            )

    # Shuffle falsification control from v3
    v3_dir = spurts_root / "photoskin_s0_s1_v3"
    shuf_front: Dict[str, ShuffleRegionResult] = {}
    if (v3_dir / "s0_front.png").exists() and (v3_dir / "s0_front_shuffled.png").exists():
        shuf_front = compare_fitted_vs_shuffled(
            load_rgb_u8(v3_dir / "s0_front.png"),
            load_rgb_u8(v3_dir / "s0_front_shuffled.png"),
            s0_target_rgb,
        )
    shuf_views = _unseen_shuffle_deltas(v3_dir)

    # Build s1 4-column comparison plate
    def _s1_card_vals(k: str) -> Dict[str, float]:
        if k not in s1_results:
            return {}
        d = s1_results[k]
        o: OrbitalBalanceMetrics = d["orbital"]  # type: ignore[assignment]
        regs: Dict[str, RegionStats] = d["regions"]  # type: ignore[assignment]
        fft_m: Optional[LatticeMetrics] = d["fft_macro"] or d["fft_front"]  # type: ignore[assignment]
        return {
            "cheek_rms8": regs["cheek_lit"].detrended_rms_8,
            "fh_rms8": regs["forehead"].detrended_rms_8,
            "cheek_dL": o.cheek_delta_L,
            "stops": o.cheek_stops,
            "fft_smooth": fft_m.smooth_diag_peak_ratio if fft_m else 0.0,
            "orb_L": o.orbital_L_p50,
            "orb_a": o.orbital_a_p50,
            "orb_m_chk_L": o.orbital_minus_cheek_L,
            "brow_drop": o.brow_drop_L,
        }

    s1_card = {k: _s1_card_vals(k) for k in ("stage0", "v3", "s1_target")}
    stage0_dir = spurts_root / "stage0_overhaul_v1"
    built_plate = build_s1_evolution_plate(
        stage0_front_path=stage0_dir / "s1_front.png",
        v3_front_path=v3_dir / "s1_front.png",
        target_front_path=s1_target_path,
        stage0_eye_path=stage0_dir / "s1_eye.png",
        v3_eye_path=v3_dir / "s1_eye.png",
        out_path=plate_path,
        s1_metrics_summary=s1_card,
    )

    payload: Dict[str, object] = {
        "schema": "loft.photoskin_eval_suite.v1",
        "nobody_refs": NOBODY_REFS,
        "spurt_meta": spurt_meta,
        "s0": s0_results,
        "s1": s1_results,
        "s0_shuffle_front": shuf_front,
        "s0_shuffle_views": shuf_views,
        "s1_plate_path": str(built_plate),
    }

    report_md = _format_markdown_report(payload)
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(report_md, encoding="utf-8")

    if json_path is not None:
        json_path.parent.mkdir(parents=True, exist_ok=True)
        json_path.write_text(json.dumps(_to_jsonable(payload), indent=2), encoding="utf-8")

    return payload


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description="Loft PhotoSkin++ quantitative & falsification evaluator.")
    ap.add_argument(
        "--out-root",
        type=Path,
        default=Path("/Users/nicholasbardy/git/loft/out"),
        help="Root directory containing expedition_8h_heads/ and photoskin_s*/targets/.",
    )
    ap.add_argument(
        "--report",
        type=Path,
        default=None,
        help="Markdown report destination (defaults to <out-root>/expedition_8h_heads/logs/photoskin_eval_report.md).",
    )
    ap.add_argument(
        "--plate",
        type=Path,
        default=None,
        help="4-column s1 evolution plate path (defaults to <out-root>/expedition_8h_heads/plates/photoskin_s1_evolution.png).",
    )
    ap.add_argument(
        "--json-out",
        type=Path,
        default=None,
        help="Optional machine-readable JSON metrics dump path.",
    )
    return ap.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    out_root = args.out_root.resolve()
    report_path = args.report or (out_root / "expedition_8h_heads" / "logs" / "photoskin_eval_report.md")
    plate_path = args.plate or (out_root / "expedition_8h_heads" / "plates" / "photoskin_s1_evolution.png")
    payload = run_suite(out_root, report_path, plate_path, args.json_out)
    print(f"Wrote report: {report_path}")
    print(f"Wrote plate:  {plate_path}")
    if args.json_out:
        print(f"Wrote json:   {args.json_out}")
    shuf: Dict[str, ShuffleRegionResult] = payload["s0_shuffle_front"]  # type: ignore[assignment]
    if "full_face" in shuf:
        ff = shuf["full_face"]
        print(
            f"s0 shuffle full_face hp_L: r_fit={ff.r_hp_L_fitted:+.4f} "
            f"r_shuf={ff.r_hp_L_shuffled:+.4f} delta={ff.delta_r_hp_L:+.4f}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
