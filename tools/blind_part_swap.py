#!/usr/bin/env python3
"""
Loft Automated Blind Part-Swap Ablation Pack Builder (`tools/blind_part_swap.py`).

Composites registered single-region swaps between a rendered Loft portrait and a
target reference portrait in **linear light** with matched **Gaussian feathering**.

Generates a fully blinded evaluation directory containing ONLY randomized opaque
PNG files (`item_001.png`, ...) with all filenames, EXIF, XMP, ICC, and PNG text
metadata stripped, plus a separately escrowed key JSON mapping opaque IDs back to
their conditions and SHA-256 digests.

Generated conditions per (Loft, Target) pair:
  - untouched_loft    : unmodified Loft frame (re-encoded stripped)
  - untouched_target  : unmodified Target frame (re-encoded stripped)
  - sham_loft         : Loft resampled and composited back into Loft through the
                        exact same linear-light + Gaussian-feather pipeline
  - swap_<region>     : Target <region> composited into Loft (target -> loft)
  - reverse_<region>  : Loft <region> composited into Target (loft -> target)
  - swap_control_*    : equal-area control patch swaps (target -> loft)
  - reverse_control_* : equal-area control patch reverse swaps (loft -> target)

Default regions: ears, hair, eyes, midface, lower_face.
Optional hair matte override (`--hair-matte`) isolates fine hair alpha separately.
Optional similarity registration (`--anchors`) aligns Target to Loft using robust
2D Umeyama/Procrustes similarity fit (no dense warp that could hide geometry bugs).

Example:
  uv run --with numpy --with pillow tools/blind_part_swap.py \\
    --loft loft.png --target target.png --out out/blind_swap_s0 \\
    --subject-id s0 --view-id front --seed 42
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import random
import secrets
import struct
from pathlib import Path
from typing import Any, Mapping, Sequence

import numpy as np
from PIL import Image

SCHEMA_VERSION = "loft.blind_part_swap.v1"
DEFAULT_REGIONS: tuple[str, ...] = ("ears", "hair", "eyes", "midface", "lower_face")

# PNG chunk types that can carry metadata, provenance, timestamps, or labels.
FORBIDDEN_PNG_METADATA_CHUNKS: frozenset[str] = frozenset(
    {
        "tEXt",
        "zTXt",
        "iTXt",
        "eXIf",
        "tIME",
        "iCCP",
        "sPLT",
        "hIST",
    }
)


# ---------------------------------------------------------------------------
# Color space conversion (exact IEC 61966-2-1 sRGB <-> linear light)
# ---------------------------------------------------------------------------

def srgb_to_linear(srgb: np.ndarray) -> np.ndarray:
    """Convert normalized sRGB values in [0, 1] to scene-linear light."""
    x = np.clip(np.asarray(srgb, dtype=np.float64), 0.0, 1.0)
    return np.where(x <= 0.04045, x / 12.92, np.power((x + 0.055) / 1.055, 2.4))


def linear_to_srgb(linear: np.ndarray) -> np.ndarray:
    """Convert scene-linear light values in [0, 1] to normalized sRGB."""
    x = np.clip(np.asarray(linear, dtype=np.float64), 0.0, 1.0)
    return np.where(
        x <= 0.0031308,
        x * 12.92,
        1.055 * np.power(np.maximum(x, 0.0), 1.0 / 2.4) - 0.055,
    )


def uint8_rgb_to_linear(img_u8: np.ndarray) -> np.ndarray:
    """Convert uint8 RGB (H, W, 3) array to float64 linear light in [0, 1]."""
    arr = np.asarray(img_u8)
    if arr.ndim != 3 or arr.shape[2] != 3:
        raise ValueError(f"Expected (H, W, 3) RGB array, got shape {arr.shape}")
    return srgb_to_linear(arr.astype(np.float64) / 255.0)


def linear_to_uint8_rgb(linear: np.ndarray) -> np.ndarray:
    """Convert float64 linear light (H, W, 3) in [0, 1] to uint8 RGB."""
    srgb = linear_to_srgb(linear)
    return np.clip(np.rint(srgb * 255.0), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# Hashing & PNG metadata stripping
# ---------------------------------------------------------------------------

def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def canonical_json_sha256(payload: Mapping[str, Any]) -> str:
    encoded = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return sha256_bytes(encoded)


def load_rgb_u8(path: Path) -> np.ndarray:
    """Load an image file as uint8 RGB (H, W, 3), discarding alpha onto black if RGBA."""
    with Image.open(path) as im:
        rgb = im.convert("RGB")
        return np.asarray(rgb, dtype=np.uint8).copy()


def load_mask_f64(path: Path, expected_hw: tuple[int, int]) -> np.ndarray:
    """Load a single-channel mask as float64 in [0, 1] matching expected (H, W)."""
    with Image.open(path) as im:
        gray = im.convert("L")
        if gray.size != (expected_hw[1], expected_hw[0]):
            raise ValueError(
                f"Mask {path} size {gray.size} does not match image (W={expected_hw[1]}, H={expected_hw[0]})"
            )
        return np.asarray(gray, dtype=np.float64) / 255.0


def save_stripped_png(rgb_u8: np.ndarray, dst: Path) -> str:
    """Write a brand-new RGB PNG with zero metadata chunks and return its SHA-256."""
    arr = np.asarray(rgb_u8, dtype=np.uint8)
    if arr.ndim != 3 or arr.shape[2] != 3:
        raise ValueError(f"Expected (H, W, 3) uint8 array, got {arr.shape}")
    dst.parent.mkdir(parents=True, exist_ok=True)
    # Build directly from raw bytes so PIL carries over zero info/exif/icc/text.
    clean = Image.frombytes("RGB", (arr.shape[1], arr.shape[0]), arr.tobytes())
    clean.save(dst, format="PNG", pnginfo=None, optimize=False)
    verify_png_metadata_stripped(dst)
    return sha256_file(dst)


def inspect_png_chunks(path: Path) -> list[str]:
    """Parse raw PNG chunk types from disk without trusting image decoders."""
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a valid PNG signature: {path}")
    chunks: list[str] = []
    pos = 8
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8].decode("ascii", errors="replace")
        chunks.append(ctype)
        pos += 12 + length
        if ctype == "IEND":
            break
    return chunks


def verify_png_metadata_stripped(path: Path) -> None:
    """Raise ValueError if a PNG contains any metadata chunk or PIL text/EXIF info."""
    chunks = inspect_png_chunks(path)
    bad_chunks = sorted(set(chunks) & FORBIDDEN_PNG_METADATA_CHUNKS)
    if bad_chunks:
        raise ValueError(f"Metadata chunks leaked into {path}: {bad_chunks}")
    with Image.open(path) as im:
        exif = im.getexif()
        if len(exif) > 0:
            raise ValueError(f"EXIF tags leaked into {path}: {dict(exif)}")
        forbidden_info = sorted(k for k in im.info.keys() if k not in {"interlace", "gamma"})
        if forbidden_info:
            raise ValueError(f"PNG info metadata leaked into {path}: {forbidden_info}")


# ---------------------------------------------------------------------------
# Pure-NumPy Gaussian feathering & linear-light compositing
# ---------------------------------------------------------------------------

def gaussian_kernel_1d(sigma: float) -> np.ndarray:
    """Construct a normalized 1D Gaussian kernel truncated at 3.5 sigma."""
    if sigma <= 0.0:
        return np.array([1.0], dtype=np.float64)
    radius = max(1, int(math.ceil(3.5 * sigma)))
    x = np.arange(-radius, radius + 1, dtype=np.float64)
    k = np.exp(-0.5 * (x / sigma) ** 2)
    k /= np.sum(k)
    return k


def gaussian_blur_2d(field: np.ndarray, sigma: float) -> np.ndarray:
    """Separable 2D Gaussian blur with edge-reflect padding (zero dark border bias)."""
    arr = np.asarray(field, dtype=np.float64)
    if sigma <= 0.0:
        return arr.copy()
    k = gaussian_kernel_1d(sigma)
    r = len(k) // 2

    def _convolve_axis(a: np.ndarray, axis: int) -> np.ndarray:
        pad_width = [(0, 0)] * a.ndim
        pad_width[axis] = (r, r)
        padded = np.pad(a, pad_width, mode="edge")
        out = np.zeros_like(a, dtype=np.float64)
        size = a.shape[axis]
        for idx, weight in enumerate(k):
            slc = [slice(None)] * a.ndim
            slc[axis] = slice(idx, idx + size)
            out += weight * padded[tuple(slc)]
        return out

    blurred = _convolve_axis(arr, axis=0)
    blurred = _convolve_axis(blurred, axis=1)
    return blurred


def feather_mask(mask: np.ndarray, feather_px: float) -> np.ndarray:
    """Smoothly feather a mask in [0, 1] using matched Gaussian blur."""
    m = np.clip(np.asarray(mask, dtype=np.float64), 0.0, 1.0)
    if feather_px <= 0.0:
        return m
    return np.clip(gaussian_blur_2d(m, feather_px), 0.0, 1.0)


def composite_linear_light(
    base_lin: np.ndarray,
    donor_lin: np.ndarray,
    alpha_mask: np.ndarray,
) -> np.ndarray:
    """Composite donor onto base strictly in linear light: alpha*donor + (1-alpha)*base."""
    if base_lin.shape != donor_lin.shape:
        raise ValueError(f"Shape mismatch: base {base_lin.shape} vs donor {donor_lin.shape}")
    if alpha_mask.shape != base_lin.shape[:2]:
        raise ValueError(
            f"Alpha mask shape {alpha_mask.shape} != image HW {base_lin.shape[:2]}"
        )
    a = np.clip(alpha_mask, 0.0, 1.0)[..., None]
    return a * donor_lin + (1.0 - a) * base_lin


# ---------------------------------------------------------------------------
# Robust 2D similarity registration & bilinear resampling (pure NumPy)
# ---------------------------------------------------------------------------

def fit_similarity_2d(
    src_pts: np.ndarray,
    dst_pts: np.ndarray,
    huber_delta: float = 2.0,
    max_iters: int = 8,
) -> tuple[np.ndarray, dict[str, float]]:
    """
    Fit a 2D similarity transform M (3x3) mapping src_pts -> dst_pts using
    iteratively reweighted Umeyama/Procrustes SVD (no reflection allowed).

    Returns (M_src_to_dst, stats_dict) where stats_dict reports median & p95 residuals.
    """
    src = np.asarray(src_pts, dtype=np.float64)
    dst = np.asarray(dst_pts, dtype=np.float64)
    if src.shape != dst.shape or src.ndim != 2 or src.shape[1] != 2 or src.shape[0] < 2:
        raise ValueError("Need at least 2 matched 2D anchor pairs with shape (N, 2)")

    n = src.shape[0]
    weights = np.ones(n, dtype=np.float64)
    m = np.eye(3, dtype=np.float64)

    for _ in range(max_iters):
        w_sum = float(np.sum(weights))
        if w_sum <= 1e-12:
            break
        w = weights / w_sum
        mu_s = np.sum(src * w[:, None], axis=0)
        mu_d = np.sum(dst * w[:, None], axis=0)
        cs = src - mu_s
        cd = dst - mu_d
        var_s = float(np.sum(w * np.sum(cs * cs, axis=1)))
        if var_s <= 1e-12:
            raise ValueError("Degenerate anchor configuration (zero variance)")
        cov = (cd * w[:, None]).T @ cs
        u, singular_vals, vt = np.linalg.svd(cov)
        s = np.eye(2, dtype=np.float64)
        if np.linalg.det(u @ vt) < 0.0:
            s[1, 1] = -1.0
        rot = u @ s @ vt
        scale = float(np.sum(singular_vals * np.diag(s)) / var_s)
        t = mu_d - scale * (rot @ mu_s)

        m = np.eye(3, dtype=np.float64)
        m[:2, :2] = scale * rot
        m[:2, 2] = t

        proj = (src @ (scale * rot).T) + t
        residuals = np.linalg.norm(proj - dst, axis=1)
        if n <= 2 or huber_delta <= 0.0:
            break
        # Robust Huber weights
        new_w = np.where(residuals <= huber_delta, 1.0, huber_delta / np.maximum(residuals, 1e-9))
        if np.max(np.abs(new_w - weights)) < 1e-6:
            weights = new_w
            break
        weights = new_w

    proj = (src @ m[:2, :2].T) + m[:2, 2]
    res = np.linalg.norm(proj - dst, axis=1)
    scale_out = float(np.sqrt(max(0.0, np.linalg.det(m[:2, :2]))))
    roll_deg = float(math.degrees(math.atan2(m[1, 0], m[0, 0])))
    stats = {
        "n_anchors": float(n),
        "scale": scale_out,
        "roll_deg": roll_deg,
        "tx_px": float(m[0, 2]),
        "ty_px": float(m[1, 2]),
        "median_residual_px": float(np.median(res)),
        "p95_residual_px": float(np.percentile(res, 95)),
        "max_residual_px": float(np.max(res)),
    }
    return m, stats


def is_identity_transform(m: np.ndarray, tol: float = 1e-12) -> bool:
    return bool(np.allclose(m, np.eye(3, dtype=np.float64), atol=tol, rtol=0.0))


def resample_bilinear_linear(img_lin: np.ndarray, src_to_dst: np.ndarray) -> np.ndarray:
    """
    Resample a float64 linear-light (H, W, C) image into dst coordinates using
    inverse bilinear lookup from a 3x3 similarity transform src_to_dst.
    An exact identity transform returns an exact copy (zero drift for sham tests).
    """
    if is_identity_transform(src_to_dst):
        return img_lin.copy()

    h, w = img_lin.shape[:2]
    inv_m = np.linalg.inv(src_to_dst)
    ys, xs = np.meshgrid(np.arange(h, dtype=np.float64), np.arange(w, dtype=np.float64), indexing="ij")
    sx = inv_m[0, 0] * xs + inv_m[0, 1] * ys + inv_m[0, 2]
    sy = inv_m[1, 0] * xs + inv_m[1, 1] * ys + inv_m[1, 2]

    sx = np.clip(sx, 0.0, float(w - 1))
    sy = np.clip(sy, 0.0, float(h - 1))

    x0 = np.floor(sx).astype(np.int64)
    y0 = np.floor(sy).astype(np.int64)
    x1 = np.minimum(x0 + 1, w - 1)
    y1 = np.minimum(y0 + 1, h - 1)

    wx = (sx - x0)[..., None]
    wy = (sy - y0)[..., None]

    top = (1.0 - wx) * img_lin[y0, x0] + wx * img_lin[y0, x1]
    bot = (1.0 - wx) * img_lin[y1, x0] + wx * img_lin[y1, x1]
    return (1.0 - wy) * top + wy * bot


# ---------------------------------------------------------------------------
# Region masks & equal-area control patches
# ---------------------------------------------------------------------------

def _ellipse_mask(hw: tuple[int, int], cx: float, cy: float, rx: float, ry: float) -> np.ndarray:
    h, w = hw
    ys, xs = np.meshgrid(np.linspace(0.0, 1.0, h), np.linspace(0.0, 1.0, w), indexing="ij")
    d = ((xs - cx) / max(rx, 1e-6)) ** 2 + ((ys - cy) / max(ry, 1e-6)) ** 2
    return (d <= 1.0).astype(np.float64)


def default_portrait_masks(
    hw: tuple[int, int],
    regions: Sequence[str] = DEFAULT_REGIONS,
) -> dict[str, np.ndarray]:
    """Generate normalized canonical portrait ROI masks for the five standard regions."""
    built: dict[str, np.ndarray] = {
        "ears": np.maximum(
            _ellipse_mask(hw, 0.21, 0.50, 0.065, 0.115),
            _ellipse_mask(hw, 0.79, 0.50, 0.065, 0.115),
        ),
        "hair": np.clip(
            _ellipse_mask(hw, 0.50, 0.22, 0.30, 0.16)
            + _ellipse_mask(hw, 0.26, 0.34, 0.08, 0.12)
            + _ellipse_mask(hw, 0.74, 0.34, 0.08, 0.12),
            0.0,
            1.0,
        ),
        "eyes": np.maximum(
            _ellipse_mask(hw, 0.39, 0.44, 0.085, 0.055),
            _ellipse_mask(hw, 0.61, 0.44, 0.085, 0.055),
        ),
        "midface": _ellipse_mask(hw, 0.50, 0.55, 0.20, 0.135),
        "lower_face": _ellipse_mask(hw, 0.50, 0.73, 0.165, 0.115),
    }
    out: dict[str, np.ndarray] = {}
    for r in regions:
        if r not in built:
            raise ValueError(f"Unknown default region '{r}'. Available: {sorted(built.keys())}")
        out[r] = built[r]
    return out


def build_equal_area_control_mask(
    ref_mask: np.ndarray,
    *,
    valid_mask: np.ndarray | None = None,
    prefer_disjoint: bool = True,
    center_yx: tuple[float, float] | None = None,
) -> np.ndarray:
    """
    Construct a compact circular/disk control patch whose binary pixel area matches
    `ref_mask` (measured at threshold > 0.5) to exact pixel count when feasible.

    Uses candidate pixels sorted by squared Euclidean distance from `center_yx`
    (defaulting to a peripheral/neutral region away from the reference mask).
    """
    ref_bin = np.asarray(ref_mask, dtype=np.float64) > 0.5
    target_area = int(np.sum(ref_bin))
    h, w = ref_bin.shape
    if target_area <= 0:
        return np.zeros((h, w), dtype=np.float64)

    candidates = np.ones((h, w), dtype=bool)
    if valid_mask is not None:
        v = np.asarray(valid_mask, dtype=np.float64) > 0.5
        if int(np.sum(v)) >= target_area:
            candidates &= v

    if prefer_disjoint:
        disjoint = candidates & (~ref_bin)
        if int(np.sum(disjoint)) >= target_area:
            candidates = disjoint

    if center_yx is None:
        # Place control patch near the centroid of the available complement
        # opposite the reference centroid so it does not just overlap ref_mask.
        ys_ref, xs_ref = np.nonzero(ref_bin)
        cy_ref = float(np.mean(ys_ref))
        cx_ref = float(np.mean(xs_ref))
        cy = np.clip(h - 1.0 - cy_ref, 0.15 * h, 0.85 * h)
        cx = np.clip(w - 1.0 - cx_ref, 0.15 * w, 0.85 * w)
        if abs(cy - cy_ref) < 0.08 * h and abs(cx - cx_ref) < 0.08 * w:
            cy = 0.25 * h if cy_ref > 0.5 * h else 0.75 * h
            cx = 0.25 * w if cx_ref > 0.5 * w else 0.75 * w
    else:
        cy, cx = float(center_yx[0]), float(center_yx[1])

    cand_y, cand_x = np.nonzero(candidates)
    n_cand = len(cand_y)
    k = min(target_area, n_cand)
    dist2 = (cand_y.astype(np.float64) - cy) ** 2 + (cand_x.astype(np.float64) - cx) ** 2
    if k < n_cand:
        pick = np.argpartition(dist2, k - 1)[:k]
    else:
        pick = np.arange(n_cand)

    out = np.zeros((h, w), dtype=np.float64)
    out[cand_y[pick], cand_x[pick]] = 1.0
    return out


def load_masks_from_dir(
    masks_dir: Path,
    hw: tuple[int, int],
    regions: Sequence[str],
) -> tuple[dict[str, np.ndarray], np.ndarray | None, dict[str, str]]:
    """Load `<region>.png` masks and optional `valid_face.png` from a directory."""
    masks: dict[str, np.ndarray] = {}
    hashes: dict[str, str] = {}
    for region in regions:
        p = masks_dir / f"{region}.png"
        if not p.is_file():
            raise FileNotFoundError(f"Missing mask for region '{region}': {p}")
        masks[region] = load_mask_f64(p, hw)
        hashes[region] = sha256_file(p)
    valid_path = masks_dir / "valid_face.png"
    valid_mask = None
    if valid_path.is_file():
        valid_mask = load_mask_f64(valid_path, hw)
        hashes["valid_face"] = sha256_file(valid_path)
    return masks, valid_mask, hashes


# ---------------------------------------------------------------------------
# Core blind part-swap pack builder
# ---------------------------------------------------------------------------

def build_blind_part_swap_pack(
    loft_path: Path,
    target_path: Path,
    out_dir: Path,
    *,
    key_out: Path | None = None,
    masks: Mapping[str, np.ndarray] | None = None,
    mask_hashes: Mapping[str, str] | None = None,
    valid_mask: np.ndarray | None = None,
    hair_matte_path: Path | None = None,
    anchors_path: Path | None = None,
    regions: Sequence[str] = DEFAULT_REGIONS,
    feather_px: float | None = None,
    include_controls: bool = True,
    control_regions: Sequence[str] | None = None,
    include_reverse: bool = True,
    subject_id: str = "subject_0",
    view_id: str = "front",
    seed: int | None = None,
    per_region_sham: bool = False,
) -> dict[str, Any]:
    """
    Build a complete blinded part-swap pack.

    Creates:
      - `<out_dir>/blind_items/item_001.png`, ... (opaque, metadata-stripped PNGs)
      - `<out_dir>/blind_items/manifest.json` (opaque IDs + SHA-256 ONLY, zero labels)
      - `<key_out>` (default `<out_dir>/escrow/escrow_key.json`, strictly outside
        `blind_items/`)

    Returns a summary dict containing paths, counts, seed, and escrow key SHA-256.
    """
    loft_path = Path(loft_path)
    target_path = Path(target_path)
    out_dir = Path(out_dir)
    blind_dir = out_dir / "blind_items"
    if key_out is None:
        key_out = out_dir / "escrow" / "escrow_key.json"
    else:
        key_out = Path(key_out)

    if blind_dir.resolve() in key_out.resolve().parents or key_out.resolve() == blind_dir.resolve():
        raise ValueError(
            f"Escrowed key path ({key_out}) must NEVER reside inside blind_items ({blind_dir})"
        )

    actual_seed = secrets.randbits(64) if seed is None else int(seed)
    rng = random.Random(actual_seed)

    loft_u8 = load_rgb_u8(loft_path)
    target_u8 = load_rgb_u8(target_path)
    if loft_u8.shape != target_u8.shape:
        raise ValueError(
            f"Loft shape {loft_u8.shape} must match Target shape {target_u8.shape}"
        )
    hw = (loft_u8.shape[0], loft_u8.shape[1])

    if feather_px is None:
        feather_px = max(2.0, float(min(hw)) * 0.012)
    if feather_px < 0.0:
        raise ValueError(f"feather_px must be non-negative, got {feather_px}")

    loft_lin = uint8_rgb_to_linear(loft_u8)
    target_lin = uint8_rgb_to_linear(target_u8)

    source_hashes: dict[str, str] = {
        "loft": sha256_file(loft_path),
        "target": sha256_file(target_path),
    }

    # Optional 2D similarity registration (never dense warp!)
    reg_matrix = np.eye(3, dtype=np.float64)
    reg_stats: dict[str, float] | None = None
    if anchors_path is not None:
        anchors_path = Path(anchors_path)
        anchor_data = json.loads(anchors_path.read_text(encoding="utf-8"))
        target_pts = np.asarray(anchor_data["target_anchors"], dtype=np.float64)
        loft_pts = np.asarray(anchor_data["loft_anchors"], dtype=np.float64)
        reg_matrix, reg_stats = fit_similarity_2d(target_pts, loft_pts)
        source_hashes["anchors"] = sha256_file(anchors_path)

    target_reg_lin = resample_bilinear_linear(target_lin, reg_matrix)
    loft_sham_lin = resample_bilinear_linear(loft_lin, np.eye(3, dtype=np.float64))

    # Masks
    if masks is None:
        region_masks = default_portrait_masks(hw, regions=regions)
        frozen_mask_hashes: dict[str, str] = {
            name: sha256_bytes(np.ascontiguousarray(m, dtype=np.float64).tobytes())
            for name, m in region_masks.items()
        }
    else:
        region_masks = {}
        frozen_mask_hashes = dict(mask_hashes or {})
        for r in regions:
            if r not in masks:
                raise ValueError(f"Provided masks dict missing region '{r}'")
            m = np.clip(np.asarray(masks[r], dtype=np.float64), 0.0, 1.0)
            if m.shape != hw:
                raise ValueError(f"Mask '{r}' shape {m.shape} != image HW {hw}")
            region_masks[r] = m
            frozen_mask_hashes.setdefault(
                r, sha256_bytes(np.ascontiguousarray(m, dtype=np.float64).tobytes())
            )

    # Separate hair matte override if supplied
    hair_matte_override: np.ndarray | None = None
    if hair_matte_path is not None:
        hair_matte_path = Path(hair_matte_path)
        hair_matte_override = load_mask_f64(hair_matte_path, hw)
        source_hashes["hair_matte"] = sha256_file(hair_matte_path)

    # Build candidate records (unblinded metadata held only in memory until escrowed)
    total_px = float(hw[0] * hw[1])
    candidates: list[dict[str, Any]] = []

    def _add_candidate(
        img_u8: np.ndarray,
        *,
        role: str,
        condition: str,
        region: str,
        direction: str,
        mask_area_px: int,
        sham_condition: str = "sham_loft",
        matched_region: str | None = None,
    ) -> None:
        candidates.append(
            {
                "rgb_u8": img_u8,
                "role": role,
                "condition": condition,
                "region": region,
                "direction": direction,
                "mask_area_px": int(mask_area_px),
                "mask_area_frac": float(mask_area_px) / total_px,
                "subject_id": subject_id,
                "view_id": view_id,
                "sham_condition": sham_condition,
                "matched_region": matched_region or region,
            }
        )

    # 1. Untouched Loft & Untouched Target
    _add_candidate(
        loft_u8.copy(),
        role="untouched_loft",
        condition="untouched_loft",
        region="none",
        direction="none",
        mask_area_px=0,
    )
    _add_candidate(
        target_u8.copy(),
        role="untouched_target",
        condition="untouched_target",
        region="all",
        direction="target_to_loft",
        mask_area_px=int(total_px),
    )

    # 2. Sham resample (Loft -> Loft through exact same linear-light composite path)
    sham_alpha = feather_mask(
        region_masks.get("midface", next(iter(region_masks.values()))),
        feather_px,
    )
    sham_global_lin = composite_linear_light(loft_lin, loft_sham_lin, sham_alpha)
    _add_candidate(
        linear_to_uint8_rgb(sham_global_lin),
        role="sham",
        condition="sham_loft",
        region="sham",
        direction="loft_to_loft",
        mask_area_px=int(np.sum(sham_alpha > 0.5)),
        sham_condition="sham_loft",
    )

    # 3. Single-region forward swaps (+ optional per-region sham & reverse swaps)
    effective_masks: dict[str, np.ndarray] = {}
    for region in regions:
        raw_mask = region_masks[region]
        if region == "hair" and hair_matte_override is not None:
            eff_mask = hair_matte_override
        else:
            eff_mask = raw_mask
        effective_masks[region] = eff_mask
        alpha = feather_mask(eff_mask, feather_px)
        area_px = int(np.sum(eff_mask > 0.5))

        sham_cond = "sham_loft"
        if per_region_sham:
            sham_cond = f"sham_{region}"
            r_sham_lin = composite_linear_light(loft_lin, loft_sham_lin, alpha)
            _add_candidate(
                linear_to_uint8_rgb(r_sham_lin),
                role="sham",
                condition=sham_cond,
                region=region,
                direction="loft_to_loft",
                mask_area_px=area_px,
                sham_condition=sham_cond,
            )

        fwd_lin = composite_linear_light(loft_lin, target_reg_lin, alpha)
        _add_candidate(
            linear_to_uint8_rgb(fwd_lin),
            role="forward_swap",
            condition=f"swap_{region}",
            region=region,
            direction="target_to_loft",
            mask_area_px=area_px,
            sham_condition=sham_cond,
        )

        if include_reverse:
            rev_lin = composite_linear_light(target_reg_lin, loft_lin, alpha)
            _add_candidate(
                linear_to_uint8_rgb(rev_lin),
                role="reverse_swap",
                condition=f"reverse_{region}",
                region=region,
                direction="loft_to_target",
                mask_area_px=area_px,
                sham_condition=sham_cond,
            )

    # 4. Equal-area control patches (prevents large midface masks from winning on size alone)
    control_mask_hashes: dict[str, str] = {}
    if include_controls:
        ctrl_targets = list(control_regions) if control_regions is not None else list(regions)
        for region in ctrl_targets:
            if region not in effective_masks:
                continue
            ctrl_mask = build_equal_area_control_mask(
                effective_masks[region], valid_mask=valid_mask, prefer_disjoint=True
            )
            ctrl_name = f"control_{region}"
            control_mask_hashes[ctrl_name] = sha256_bytes(
                np.ascontiguousarray(ctrl_mask, dtype=np.float64).tobytes()
            )
            ctrl_area = int(np.sum(ctrl_mask > 0.5))
            ctrl_alpha = feather_mask(ctrl_mask, feather_px)
            ctrl_fwd_lin = composite_linear_light(loft_lin, target_reg_lin, ctrl_alpha)
            _add_candidate(
                linear_to_uint8_rgb(ctrl_fwd_lin),
                role="control_swap",
                condition=f"swap_{ctrl_name}",
                region=ctrl_name,
                direction="target_to_loft",
                mask_area_px=ctrl_area,
                sham_condition="sham_loft",
                matched_region=region,
            )
            if include_reverse:
                ctrl_rev_lin = composite_linear_light(target_reg_lin, loft_lin, ctrl_alpha)
                _add_candidate(
                    linear_to_uint8_rgb(ctrl_rev_lin),
                    role="reverse_control_swap",
                    condition=f"reverse_{ctrl_name}",
                    region=ctrl_name,
                    direction="loft_to_target",
                    mask_area_px=ctrl_area,
                    sham_condition="sham_loft",
                    matched_region=region,
                )

    # Shuffle thoroughly and assign opaque randomized item IDs
    rng.shuffle(candidates)
    digits = max(3, len(str(len(candidates))))

    blind_dir.mkdir(parents=True, exist_ok=True)
    # Remove stale PNGs from previous runs inside blind_dir if any
    for old_png in blind_dir.glob("item_*.png"):
        old_png.unlink()

    public_items: list[dict[str, str]] = []
    escrow_items: list[dict[str, Any]] = []
    cond_to_item_id: dict[str, str] = {}

    for idx, rec in enumerate(candidates, start=1):
        item_id = f"item_{idx:0{digits}d}"
        filename = f"{item_id}.png"
        dst = blind_dir / filename
        digest = save_stripped_png(rec["rgb_u8"], dst)
        public_items.append(
            {
                "item_id": item_id,
                "filename": filename,
                "sha256": digest,
            }
        )
        cond_to_item_id[rec["condition"]] = item_id
        escrow_items.append(
            {
                "item_id": item_id,
                "filename": filename,
                "sha256": digest,
                "role": rec["role"],
                "condition": rec["condition"],
                "region": rec["region"],
                "direction": rec["direction"],
                "mask_area_px": rec["mask_area_px"],
                "mask_area_frac": round(rec["mask_area_frac"], 6),
                "subject_id": rec["subject_id"],
                "view_id": rec["view_id"],
                "matched_region": rec["matched_region"],
                "sham_condition": rec["sham_condition"],
            }
        )

    for entry in escrow_items:
        entry["sham_ref_id"] = cond_to_item_id.get(entry["sham_condition"])

    # Public manifest contains ZERO labels, regions, filenames, or project paths.
    public_manifest = {
        "schema_version": "blind_pack.v1",
        "item_count": len(public_items),
        "items": public_items,
    }
    manifest_path = blind_dir / "manifest.json"
    manifest_path.write_text(json.dumps(public_manifest, indent=2) + "\n", encoding="utf-8")

    # Escrowed key written separately outside blind_items/
    key_body: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "seed": actual_seed,
        "subject_id": subject_id,
        "view_id": view_id,
        "image_hw": [hw[0], hw[1]],
        "composite_params": {
            "colorspace": "linear_srgb",
            "feather_px": float(feather_px),
            "hair_matte_override": hair_matte_path is not None,
            "registration": reg_stats,
        },
        "source_hashes": source_hashes,
        "mask_hashes": frozen_mask_hashes,
        "control_mask_hashes": control_mask_hashes,
        "items": escrow_items,
    }
    key_sha = canonical_json_sha256(key_body)
    key_payload = dict(key_body)
    key_payload["key_sha256"] = key_sha

    key_out.parent.mkdir(parents=True, exist_ok=True)
    key_out.write_text(json.dumps(key_payload, indent=2) + "\n", encoding="utf-8")

    return {
        "blind_dir": str(blind_dir),
        "manifest_path": str(manifest_path),
        "key_path": str(key_out),
        "key_sha256": key_sha,
        "seed": actual_seed,
        "item_count": len(public_items),
        "regions": list(regions),
        "feather_px": float(feather_px),
        "registration": reg_stats,
    }


def load_and_verify_escrow_key(key_path: Path, blind_dir: Path | None = None) -> dict[str, Any]:
    """Load an escrowed key JSON and verify its canonical digest and (item_id, filename, sha256) bindings."""
    payload = json.loads(Path(key_path).read_text(encoding="utf-8"))
    if "key_sha256" not in payload:
        raise ValueError(f"Escrow key missing key_sha256: {key_path}")
    recorded_sha = payload["key_sha256"]
    body = {k: v for k, v in payload.items() if k != "key_sha256"}
    computed_sha = canonical_json_sha256(body)
    if computed_sha != recorded_sha:
        raise ValueError(
            f"Escrow key integrity check failed: recorded={recorded_sha} != computed={computed_sha}"
        )
    key_items = list(payload.get("items", []))
    seen_ids: set[str] = set()
    seen_files: set[str] = set()
    key_tuples: dict[str, tuple[str, str]] = {}
    for item in key_items:
        iid = item["item_id"]
        fname = item["filename"]
        sha = item["sha256"]
        if iid in seen_ids:
            raise ValueError(f"Duplicate item_id in escrow key: {iid}")
        if fname in seen_files:
            raise ValueError(f"Duplicate filename in escrow key: {fname}")
        seen_ids.add(iid)
        seen_files.add(fname)
        key_tuples[iid] = (fname, sha)

    if blind_dir is not None:
        bdir = Path(blind_dir)
        for item in key_items:
            p = bdir / item["filename"]
            if not p.is_file():
                raise FileNotFoundError(f"Blind item missing: {p}")
            actual = sha256_file(p)
            if actual != item["sha256"]:
                raise ValueError(
                    f"Blind item hash mismatch for {item['item_id']} ({item['filename']}): "
                    f"expected={item['sha256']} actual={actual}"
                )
        manifest_path = bdir / "manifest.json"
        if manifest_path.is_file():
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            m_items = list(manifest.get("items", []))
            if len(m_items) != len(key_tuples):
                raise ValueError(
                    f"Manifest item count ({len(m_items)}) does not match escrow key ({len(key_tuples)})"
                )
            m_seen_ids: set[str] = set()
            m_seen_files: set[str] = set()
            for m_item in m_items:
                mid = m_item.get("item_id")
                mfname = m_item.get("filename")
                msha = m_item.get("sha256")
                if mid in m_seen_ids:
                    raise ValueError(f"Duplicate item_id in manifest: {mid}")
                if mfname in m_seen_files:
                    raise ValueError(f"Duplicate filename in manifest: {mfname}")
                m_seen_ids.add(mid)
                m_seen_files.add(mfname)
                if mid not in key_tuples:
                    raise ValueError(f"Manifest item_id {mid!r} absent from escrow key")
                expected_fname, expected_sha = key_tuples[mid]
                if mfname != expected_fname or msha != expected_sha:
                    raise ValueError(
                        f"Manifest/key binding mismatch for {mid}: "
                        f"manifest=({mfname}, {msha}) != key=({expected_fname}, {expected_sha})"
                    )
    return payload


def _parse_csv(value: str) -> list[str]:
    return [tok.strip() for tok in value.split(",") if tok.strip()]


def main(argv: Sequence[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Build a metadata-stripped, linear-light blind part-swap ablation pack."
    )
    ap.add_argument("--loft", required=True, type=Path, help="Path to untouched Loft render PNG")
    ap.add_argument("--target", required=True, type=Path, help="Path to untouched Target portrait PNG")
    ap.add_argument("--out", required=True, type=Path, help="Output root directory")
    ap.add_argument(
        "--key-out",
        type=Path,
        default=None,
        help="Escrowed key JSON path (must be outside <out>/blind_items/)",
    )
    ap.add_argument(
        "--masks-dir",
        type=Path,
        default=None,
        help="Directory with <region>.png masks (and optional valid_face.png)",
    )
    ap.add_argument(
        "--hair-matte",
        type=Path,
        default=None,
        help="Optional separate hair matte PNG for the hair region",
    )
    ap.add_argument(
        "--anchors",
        type=Path,
        default=None,
        help="Optional JSON with target_anchors and loft_anchors (N x 2 pixel coordinates)",
    )
    ap.add_argument(
        "--regions",
        default=",".join(DEFAULT_REGIONS),
        help="Comma-separated regions (default: ears,hair,eyes,midface,lower_face)",
    )
    ap.add_argument(
        "--feather-px",
        type=float,
        default=None,
        help="Matched Gaussian feather sigma in pixels (default: 1.2%% of min dimension)",
    )
    ap.add_argument("--subject-id", default="subject_0", help="Escrowed subject identifier")
    ap.add_argument("--view-id", default="front", help="Escrowed view identifier")
    ap.add_argument("--seed", type=int, default=None, help="PRNG seed for opaque ID shuffling")
    ap.add_argument("--no-controls", action="store_true", help="Skip equal-area control patches")
    ap.add_argument("--no-reverse", action="store_true", help="Skip reverse (Loft -> Target) swaps")
    ap.add_argument(
        "--per-region-sham",
        action="store_true",
        help="Also emit a sham Loft->Loft composite for every individual region mask",
    )
    args = ap.parse_args(argv)

    regions = _parse_csv(args.regions)
    masks = None
    valid_mask = None
    mask_hashes = None
    if args.masks_dir is not None:
        loft_hw = load_rgb_u8(args.loft).shape[:2]
        masks, valid_mask, mask_hashes = load_masks_from_dir(args.masks_dir, loft_hw, regions)

    summary = build_blind_part_swap_pack(
        args.loft,
        args.target,
        args.out,
        key_out=args.key_out,
        masks=masks,
        mask_hashes=mask_hashes,
        valid_mask=valid_mask,
        hair_matte_path=args.hair_matte,
        anchors_path=args.anchors,
        regions=regions,
        feather_px=args.feather_px,
        include_controls=not args.no_controls,
        include_reverse=not args.no_reverse,
        subject_id=args.subject_id,
        view_id=args.view_id,
        seed=args.seed,
        per_region_sham=args.per_region_sham,
    )
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
