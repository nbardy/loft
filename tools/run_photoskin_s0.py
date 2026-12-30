#!/usr/bin/env python3
"""Real End-to-End PhotoSkin++ Distiller for Subject `s0`.

Loads `s0`'s real rest mesh (`HeadGeom.bin`, `HeadTopo.bin`, `SceneOpticalBuf.bin`,
excluding orc tusk tissue 6 -> exact 17,821 cage / 70,956 refined vertices) together
with pixel-aligned Gemini targets (`s0_front_photo`, `s0_front_clay`, `s0_34_photo`,
`s0_34_clay`) and Loft Stage 0 frames (`s0_front`, `s0_clay_0`, `s0_three_quarter`,
`s0_clay_35`), then runs:
  (a) 4-DOF 2D similarity alignment audit against Loft's rendered frames
  (b) Multi-view Shape-from-Clay fit (`photoskin_clay_fit.py`) using the aligned
      `(0, 268, 66)` mm studio light anchor & `hh2_matte` key-only two-zone softbox
      model while preserving >= 0.14 mm eye clearance & 0 flipped triangles
  (c) Multi-view inverse-lighting delighting (`photoskin_delight.py`) producing the
      104x104 6-channel skin material field
  (d) Multiscale residual extraction (`photoskin_delight.py`) producing oriented
      relief creases (<= 12,000) & pigment spots/capillaries/freckles (<= 17,196)
  (e) Binary packing into verified `LPSKPP01` archives (<= 506,000 B):
      - `s0_photoskin.bin`
      - `s0_photoskin_shuffled.bin` (region-shuffled falsification control)
      - `s0_distill_stats.json`
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
import time
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
from PIL import Image
from scipy import sparse
from scipy.ndimage import binary_erosion, binary_fill_holes, gaussian_filter, label
from scipy.spatial import cKDTree

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_capture import (  # noqa: E402
    DEFAULT_LIGHT_ANCHOR_MM,
    DEFAULT_PIVOT_MM,
    AlignmentConfig,
    PortraitCamera,
    Similarity2D,
    StudioRig,
    build_portrait_camera,
    fit_similarity_2d,
    make_studio_rig,
)
from photoskin_clay_fit import (  # noqa: E402
    DEFAULT_EYE_CLEARANCE_MM,
    DEFAULT_HEIGHT_STEP_MM,
    MAX_SPARSE_LOCAL_COUNT,
    PSKN_HEADER_STRUCT,
    AnatomicalBarriers,
    ClayFitConfig,
    ClayFitResult,
    ClayLightParams,
    ClayViewObservation,
    EyeGlobeSpec,
    SolverWeights,
    SubdivisionMesh,
    compute_eye_clearances,
    compute_nostril_openings,
    compute_vertex_normals,
    count_flipped_triangles,
    decode_photoskin_geometry,
    encode_photoskin_geometry,
    fit_shape_from_clay,
    quantize_refined_heights,
    rasterize_clay_view,
)
from photoskin_delight import (  # noqa: E402
    DEFAULT_CHART_MM,
    DEFAULT_FIELD_BOX,
    DEFAULT_FIELD_DIM,
    MAX_PIGMENT_MARKS,
    MAX_RELIEF_MARKS,
    StudioLight,
    extract_pigment_marks,
    extract_relief_marks,
    fit_skin_material_field,
    predict_skin_radiance,
    region_shuffle_field,
    region_shuffle_marks,
)
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    MAX_REFINED_HEIGHTS,
    PhotoSkinContainer,
    decode_container,
    encode_container,
    pack_marks,
    unpack_marks,
)


REGION_NAMES: Dict[int, str] = {
    0: "neck_scalp",
    1: "forehead",
    2: "orbital_hood_bags",
    3: "cheekbones",
    4: "nose_nasolabial",
    5: "lips_chin",
    6: "ears",
}


@dataclass
class SubjectMeshBundle:
    """Real `s0` compacted mesh (`tissue != 6`), UVs, masks, and eye globes."""

    mesh: SubdivisionMesh
    cage_orig_ids: np.ndarray        # (17821,)
    ref_orig_ids: np.ndarray         # (70956,)
    ref_normals: np.ndarray          # (70956, 3)
    ref_ao: np.ndarray               # (70956,)
    ref_masks: np.ndarray            # (70956, 4) [upper_lip, lower_lip, ear, skin_ext]
    tri_tissues: np.ndarray          # (141296,) int32
    tri_corner_uvs: np.ndarray       # (141296, 3, 2) float64
    vertex_uvs: np.ndarray           # (70956, 2) float64
    vertex_is_skin: np.ndarray       # (70956,) bool
    eye_globes: Tuple[EyeGlobeSpec, ...]
    nostril_pairs: np.ndarray        # (P, 2) int32
    region_ids: np.ndarray           # (70956,) int32
    subdivision_fit_err_mm: Dict[str, float]


def _srgb_to_linear(rgb01: np.ndarray) -> np.ndarray:
    x = np.clip(np.asarray(rgb01, dtype=np.float64), 0.0, 1.0)
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def _load_rgb_srgb01(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float64) / 255.0


def _linear_to_srgb01(lum: np.ndarray, mask: np.ndarray, bg: float = 0.44) -> np.ndarray:
    """Match `render_9view_anchor_grid._linear_to_srgb_u8` tone curve in `[0, 1]` float64."""
    lin = np.where(mask, np.clip(lum, 0.0, 1.0), bg)
    srgb = np.where(
        lin <= 0.0031308,
        lin * 12.92,
        1.055 * np.power(np.clip(lin, 1e-8, 1.0), 1.0 / 2.4) - 0.055,
    )
    return np.repeat(np.clip(srgb, 0.0, 1.0)[..., None], 3, axis=-1)


def _resize_img(img: np.ndarray, size: int) -> np.ndarray:
    """Resize `(H, W, C)` float/uint8 image cleanly to `(size, size, C)` float64."""
    if img.shape[0] == size and img.shape[1] == size:
        return img
    if img.dtype == np.uint8:
        pil = Image.fromarray(img)
        return np.asarray(pil.resize((size, size), Image.Resampling.BILINEAR), dtype=np.float64) / 255.0
    if img.shape[0] == img.shape[1]:
        step = img.shape[0] / float(size)
        if step.is_integer() and step >= 1:
            s = int(step)
            return img.reshape(size, s, size, s, *img.shape[2:]).mean(axis=(1, 3))
    out_ch = []
    for c in range(img.shape[2]):
        arr_c = Image.fromarray(img[..., c].astype(np.float32), mode="F").resize((size, size), Image.Resampling.BILINEAR)
        out_ch.append(np.asarray(arr_c, dtype=np.float64))
    return np.stack(out_ch, axis=-1)


def _resize_mask(m: np.ndarray, size: int) -> np.ndarray:
    """Resize boolean mask to `(size, size)` using nearest-neighbor sampling."""
    if m.shape[0] == size and m.shape[1] == size:
        return np.asarray(m, dtype=bool)
    return np.asarray(Image.fromarray(m.astype(np.uint8) * 255).resize((size, size), Image.Resampling.NEAREST)) >= 128


def _get_nine_grid_views() -> Tuple[Tuple[str, float, float, bool], ...]:
    """Lazily load canonical `NINE_GRID_VIEWS` (avoids circular import with render_9view_anchor_grid)."""
    from render_9view_anchor_grid import NINE_GRID_VIEWS  # noqa: PLC0415

    if len(NINE_GRID_VIEWS) != 9:
        raise ValueError(f"Expected 9 canonical views in NINE_GRID_VIEWS, got {len(NINE_GRID_VIEWS)}")
    return NINE_GRID_VIEWS


def slice_3x3_grid(
    grid_rgb: np.ndarray,
    views: Optional[Sequence[Tuple[str, float, float, bool]]] = None,
) -> List[Dict[str, Any]]:
    """Slice a row-major 3x3 turnaround grid into 9 canonical view tiles.

    Uses `render_9view_anchor_grid.NINE_GRID_VIEWS` ordering by default:
      Row 0: (-90,0) | (-45,0) | (0,0)
      Row 1: (+45,0) | (+90,0) | (0,+25)
      Row 2: (0,-25) | (-30,0) held-out | (+30,0) held-out
    """
    arr = np.asarray(grid_rgb, dtype=np.float64)
    if arr.ndim != 3 or arr.shape[2] != 3:
        raise ValueError(f"Expected (H, W, 3) 3x3 grid image, got shape {arr.shape}")
    h, w, _ = arr.shape
    if h < 3 or w < 3:
        raise ValueError(f"3x3 grid image too small: {arr.shape}")
    spec = tuple(_get_nine_grid_views() if views is None else views)
    if len(spec) != 9:
        raise ValueError(f"Expected 9 view specs for 3x3 grid, got {len(spec)}")

    tiles: List[Dict[str, Any]] = []
    for idx, (vname, yaw_deg, el_deg, held_out) in enumerate(spec):
        r, c = divmod(idx, 3)
        y0 = (r * h) // 3
        y1 = ((r + 1) * h) // 3
        x0 = (c * w) // 3
        x1 = ((c + 1) * w) // 3
        tiles.append(
            {
                "index": idx,
                "row": r,
                "col": c,
                "name": str(vname),
                "yaw_deg": float(yaw_deg),
                "elevation_deg": float(el_deg),
                "held_out": bool(held_out),
                "image": arr[y0:y1, x0:x1].copy(),
            }
        )
    return tiles


def split_train_held_out(
    tiles: Sequence[Mapping[str, Any]],
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    """Strictly split sliced tiles into `(train_tiles, held_out_tiles)` with zero leakage."""
    train: List[Dict[str, Any]] = []
    held: List[Dict[str, Any]] = []
    seen_names: set = set()
    seen_indices: set = set()
    for t in tiles:
        name = str(t["name"])
        idx = int(t["index"])
        if name in seen_names or idx in seen_indices:
            raise ValueError(f"Duplicate tile detected in train/held-out split: index={idx}, name={name!r}")
        seen_names.add(name)
        seen_indices.add(idx)
        entry = dict(t)
        if bool(entry["held_out"]):
            held.append(entry)
        else:
            train.append(entry)
    train_names = {t["name"] for t in train}
    held_names = {t["name"] for t in held}
    if not train_names.isdisjoint(held_names):
        raise ValueError(f"Train/held-out view overlap detected: {train_names & held_names}")
    return train, held


def smooth_refined_heights_laplacian(
    h_mm: np.ndarray,
    laplacian_ref: sparse.csr_matrix,
    *,
    iterations: int = 2,
    lam: float = 0.35,
) -> np.ndarray:
    """Apply explicit 1-ring normalized graph Laplacian smoothing to `h_mm` before quantization.

    Recall `laplacian_ref` satisfies `(L h)_i = h_i - mean_{j in N(i)} h_j`, so each step
    `h <- h - lam * (L @ h)` is a convex combination `(1 - lam) h_i + lam * mean_N(h)`.
    Constant fields are exact fixed points and the discrete maximum principle prevents spikes.
    """
    h = np.asarray(h_mm, dtype=np.float64).ravel().copy()
    if not np.all(np.isfinite(h)):
        raise ValueError("Refined heights h_mm contain non-finite values")
    if laplacian_ref.shape != (len(h), len(h)):
        raise ValueError(f"Laplacian shape {laplacian_ref.shape} does not match h_mm length {len(h)}")
    if iterations < 0:
        raise ValueError(f"iterations must be >= 0, got {iterations}")
    if not (0.0 <= lam <= 1.0):
        raise ValueError(f"lam must be in [0.0, 1.0], got {lam}")
    if iterations == 0 or lam == 0.0:
        return h
    for _ in range(iterations):
        h = h - lam * (laplacian_ref @ h)
    return h


def _apply_h_mm_smoothing_and_repack(
    bundle: SubjectMeshBundle,
    clay_res: ClayFitResult,
    barriers: AnatomicalBarriers,
    *,
    iterations: int = 2,
    lam: float = 0.35,
    subject_index: int = 0,
) -> Tuple[ClayFitResult, Dict[str, Any]]:
    """Smooth `clay_res.h_mm` with 1-ring Laplacian BEFORE quantization and repack PSKN1."""
    raw_h = np.asarray(clay_res.h_mm, dtype=np.float64).ravel().copy()
    L = bundle.mesh.laplacian_ref
    rough_before = float(np.sqrt(np.mean((L @ raw_h) ** 2))) if len(raw_h) > 0 else 0.0
    max_abs_before = float(np.max(np.abs(raw_h))) if len(raw_h) > 0 else 0.0
    min_eye_floor = min(DEFAULT_EYE_CLEARANCE_MM, float(clay_res.min_eye_clearance_mm) - 1e-6)
    min_eye_floor = max(min_eye_floor, 0.0) if not np.isfinite(min_eye_floor) else min_eye_floor

    eff_lam = float(lam)
    accepted_pack: Optional[Tuple[ClayFitResult, float, float, float]] = None
    if iterations > 0 and eff_lam > 0.0:
        for _attempt in range(5):
            h_sm = smooth_refined_heights_laplacian(raw_h, L, iterations=iterations, lam=eff_lam)
            _, h_q, eff_h_step = quantize_refined_heights(
                h_sm, step_mm=DEFAULT_HEIGHT_STEP_MM, allow_adaptive_step=True
            )
            blob, sec_stats = encode_photoskin_geometry(
                clay_res.d_cage_mm,
                h_q,
                clay_res.sparse_vertex_ids,
                clay_res.sparse_deltas_mm,
                subject_id=subject_index,
                height_step_mm=eff_h_step,
                allow_adaptive_height_step=True,
                template_sha256=bundle.mesh.template_sha256(),
                topology_sha256=bundle.mesh.topology_sha256(),
            )
            decoded = decode_photoskin_geometry(
                blob,
                expected_template_sha256=bundle.mesh.template_sha256(),
                expected_topology_sha256=bundle.mesh.topology_sha256(),
            )
            X_dec, N_dec, _, _ = bundle.mesh.evaluate(
                decoded.d_cage_mm, decoded.h_mm, decoded.d_local_full_mm
            )
            n_flip, min_ratio = count_flipped_triangles(X_dec, bundle.mesh, min_area_ratio=barriers.min_area_ratio)
            min_eye, _ = compute_eye_clearances(X_dec, barriers.eye_globes)
            eye_ok = (len(barriers.eye_globes) == 0) or (min_eye >= DEFAULT_EYE_CLEARANCE_MM) or (min_eye >= min_eye_floor)
            if n_flip == 0 and eye_ok:
                min_nos, _, _, _ = compute_nostril_openings(X_dec, bundle.mesh.refined_rest, barriers)
                updated = replace(
                    clay_res,
                    h_mm=decoded.h_mm,
                    decoded_vertices_mm=X_dec,
                    decoded_normals=N_dec,
                    container_bytes=blob,
                    section_stats=sec_stats,
                    flipped_triangles=int(n_flip),
                    min_area_ratio=float(min_ratio),
                    min_eye_clearance_mm=float(min_eye),
                    min_nostril_opening_mm=float(min_nos),
                )
                rough_after = float(np.sqrt(np.mean((L @ decoded.h_mm) ** 2))) if len(decoded.h_mm) > 0 else 0.0
                max_abs_after = float(np.max(np.abs(decoded.h_mm))) if len(decoded.h_mm) > 0 else 0.0
                accepted_pack = (updated, eff_lam, rough_after, max_abs_after)
                break
            eff_lam *= 0.5

    if accepted_pack is None:
        stats = {
            "applied": False,
            "requested_iterations": int(iterations),
            "requested_lam": float(lam),
            "effective_lam": 0.0,
            "roughness_rms_before_mm": rough_before,
            "roughness_rms_after_mm": rough_before,
            "max_abs_before_mm": max_abs_before,
            "max_abs_after_mm": max_abs_before,
        }
        return clay_res, stats

    updated, used_lam, rough_after, max_abs_after = accepted_pack
    stats = {
        "applied": True,
        "requested_iterations": int(iterations),
        "requested_lam": float(lam),
        "effective_lam": float(used_lam),
        "roughness_rms_before_mm": rough_before,
        "roughness_rms_after_mm": rough_after,
        "max_abs_before_mm": max_abs_before,
        "max_abs_after_mm": max_abs_after,
    }
    return updated, stats


def _render_anchor_tile(
    bundle: SubjectMeshBundle,
    rig_clay: StudioRig,
    lp_matte: ClayLightParams,
    name: str,
    idx: int,
    yaw_deg: float,
    el_deg: float,
    tile_size: int,
    *,
    held_out: bool = False,
) -> Tuple[PortraitCamera, np.ndarray, np.ndarray]:
    """Render exact Loft anchor tile matching `render_9view_anchor_grid` projection & rig math."""
    cam = build_portrait_camera(
        name, idx, yaw_deg, el_deg,
        target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=tile_size, height=tile_size,
        held_out=held_out,
    )
    rv = rasterize_clay_view(bundle.mesh.refined_rest, bundle.mesh.refined_triangles, cam, rig_clay, light_params=lp_matte)
    anchor_rgb = _linear_to_srgb01(rv.image, rv.mask, bg=0.44)
    return cam, anchor_rgb, rv.mask


def _align_tile_to_anchor(
    target_rgb01: np.ndarray,
    loft_mask_exact: np.ndarray,
    name: str,
    *,
    mask_threshold: float = 0.055,
    max_scale_dev: float = 0.16,
    max_roll_deg: float = 6.0,
    max_shift_frac: float = 0.12,
    min_iou_reject: float = 0.65,
    min_iou_full: float = 0.85,
    max_p95_reject_frac: float = 0.06,
    max_p95_full_frac: float = 0.025,
) -> Tuple[np.ndarray, np.ndarray, Dict[str, Any]]:
    """Run rigid 4-DOF 2D similarity alignment of one tile against exact Loft anchor mask.

    Returns `(aligned_rgb, aligned_mask, report)` with honest `accepted_strict_2px`,
    `rejected`, `downweighted`, and `alignment_weight` in `[0.0, 1.0]`.
    """
    h, w = loft_mask_exact.shape
    tile_dim = float(max(h, w))
    if target_rgb01.shape[:2] != (h, w):
        target_rgb01 = _resize_img(target_rgb01, w) if h == w else target_rgb01[:h, :w]

    tgt_mask = _extract_foreground_mask(target_rgb01, threshold=mask_threshold)
    iou_before = float(np.sum(loft_mask_exact & tgt_mask)) / max(float(np.sum(loft_mask_exact | tgt_mask)), 1.0)

    try:
        ref_a = _extract_silhouette_anchors(loft_mask_exact)
        tgt_a = _extract_silhouette_anchors(tgt_mask)
    except ValueError as exc:
        report = {
            "pair": name,
            "accepted_strict_2px": False,
            "applied_similarity": None,
            "median_anchor_px": float("inf"),
            "p95_anchor_px": float("inf"),
            "max_anchor_px": float("inf"),
            "chirality_flip": False,
            "rejection_reasons": [str(exc)],
            "iou_before": iou_before,
            "iou_after": iou_before,
            "rejected": True,
            "downweighted": False,
            "alignment_weight": 0.0,
        }
        return target_rgb01, tgt_mask, report

    rep = fit_similarity_2d(
        tgt_a,
        ref_a,
        image_size=(w, h),
        config=AlignmentConfig(
            max_median_px=1.0,
            max_p95_px=2.0,
            max_scale_dev=max_scale_dev,
            max_roll_deg=max_roll_deg,
        ),
    )

    applied_tf: Optional[Similarity2D] = None
    aligned_rgb = target_rgb01
    aligned_mask = tgt_mask
    iou_after = iou_before
    if rep.transform is not None and not rep.chirality_flip_detected:
        center = np.array([[0.5 * w, 0.5 * h]], dtype=np.float64)
        shift_px = float(np.linalg.norm(rep.transform.apply(center)[0] - center[0]))
        max_shift_px = max(40.0, max_shift_frac * tile_dim)
        rigid_sane = (
            abs(rep.transform.scale - 1.0) <= max_scale_dev
            and abs(rep.transform.roll_deg) <= max_roll_deg
            and shift_px <= max_shift_px
        )
        if rigid_sane:
            cand_mask = rep.transform.warp_image(tgt_mask.astype(np.float32), order=0, cval=0.0) >= 0.5
            cand_iou = float(np.sum(loft_mask_exact & cand_mask)) / max(float(np.sum(loft_mask_exact | cand_mask)), 1.0)
            if rep.accepted or cand_iou > iou_before + 0.002:
                aligned_rgb = np.clip(
                    rep.transform.warp_image(target_rgb01.astype(np.float32), order=1, cval=0.0),
                    0.0,
                    1.0,
                ).astype(np.float64)
                aligned_mask = cand_mask
                applied_tf = rep.transform
                iou_after = cand_iou

    p95_px = float(rep.p95_residual_px)
    p95_full_px = max(8.0, max_p95_full_frac * tile_dim)
    p95_rej_px = max(24.0, max_p95_reject_frac * tile_dim)
    reasons = list(rep.rejection_reasons)
    if rep.chirality_flip_detected or iou_after < min_iou_reject or p95_px > p95_rej_px:
        rejected = True
        alignment_weight = 0.0
        downweighted = False
        if iou_after < min_iou_reject:
            reasons.append(f"iou_after {iou_after:.3f} < {min_iou_reject:.3f}")
        if p95_px > p95_rej_px:
            reasons.append(f"p95_anchor_px {p95_px:.2f} > {p95_rej_px:.2f}")
    else:
        rejected = False
        if iou_after >= min_iou_full:
            w_iou = 1.0
        else:
            w_iou = float(np.clip((iou_after - min_iou_reject) / max(min_iou_full - min_iou_reject, 1e-6), 0.35, 1.0))
        if p95_px <= p95_full_px:
            w_p95 = 1.0
        else:
            w_p95 = float(np.clip(1.0 - 0.65 * (p95_px - p95_full_px) / max(p95_rej_px - p95_full_px, 1e-6), 0.35, 1.0))
        alignment_weight = float(min(w_iou, w_p95))
        downweighted = alignment_weight < 0.999

    report = {
        "pair": name,
        "accepted_strict_2px": bool(rep.accepted),
        "applied_similarity": None if applied_tf is None else applied_tf.to_dict(),
        "median_anchor_px": float(rep.median_residual_px),
        "p95_anchor_px": p95_px,
        "max_anchor_px": float(rep.max_residual_px),
        "chirality_flip": bool(rep.chirality_flip_detected),
        "rejection_reasons": reasons,
        "iou_before": iou_before,
        "iou_after": iou_after,
        "rejected": rejected,
        "downweighted": downweighted,
        "alignment_weight": alignment_weight,
    }
    return aligned_rgb, aligned_mask, report


def _classify_s0_regions(pos: np.ndarray, masks: np.ndarray) -> np.ndarray:
    """Assign anatomical region IDs on the real `s0` refined mesh (mm world space)."""
    x = np.abs(pos[:, 0])
    y = pos[:, 1]
    z = pos[:, 2]
    lip_w = masks[:, 0] + masks[:, 1]
    ear_w = masks[:, 2]
    skin_ext = masks[:, 3]

    reg = np.zeros(len(pos), dtype=np.int32)  # 0: neck_scalp
    # Forehead & glabellar zone
    forehead = (skin_ext > 0.5) & (y >= 316.0) & (y <= 385.0) & (z > 88.0) & (x < 68.0)
    reg[forehead] = 1
    # Cheekbones / malar planes
    cheek = (skin_ext > 0.5) & (y >= 242.0) & (y < 306.0) & (z > 76.0) & (x >= 24.0) & (x < 72.0)
    reg[cheek] = 3
    # Nose bridge, alar wings & nasolabial folds
    nose_nl = (skin_ext > 0.5) & (y >= 236.0) & (y < 312.0) & (z > 98.0) & (x < 28.0)
    reg[nose_nl] = 4
    # Lips & chin
    lips_chin = (skin_ext > 0.5) & ((lip_w > 0.05) | ((y >= 198.0) & (y < 244.0) & (z > 92.0) & (x < 36.0)))
    reg[lips_chin] = 5
    # Eyelid hooding, supratarsal crease, lower-lid bags & tear trough
    orbital = (skin_ext > 0.5) & (y >= 282.0) & (y < 322.0) & (z > 94.0) & (x >= 12.0) & (x < 52.0)
    reg[orbital] = 2
    # Ear cartilage / pinna
    ears = (ear_w > 0.10) & (x > 55.0)
    reg[ears] = 6
    return reg


def _build_barycentric_subdivision_matrix(
    cage_pos: np.ndarray,
    cage_tris: np.ndarray,
    ref_pos: np.ndarray,
) -> Tuple[sparse.csr_matrix, Dict[str, float]]:
    """Build exact partition-of-unity sparse matrix `S (N_ref x N_cage)` mapping tier 0 -> tier 1.

    For each tier-1 vertex, projects onto the best enclosing/closest tier-0 triangle
    incident to its nearest tier-0 vertices and clamps barycentric weights onto the
    standard 2-simplex so every row sums strictly to `1.0` and is non-negative.
    """
    n_cage = len(cage_pos)
    n_ref = len(ref_pos)
    # Build vertex -> incident triangle list.
    v_tris: List[List[int]] = [[] for _ in range(n_cage)]
    for fi, (a, b, c) in enumerate(cage_tris):
        v_tris[int(a)].append(fi)
        v_tris[int(b)].append(fi)
        v_tris[int(c)].append(fi)

    tree = cKDTree(cage_pos)
    _, nn_ids = tree.query(ref_pos, k=4)

    rows = np.empty(3 * n_ref, dtype=np.int32)
    cols = np.empty(3 * n_ref, dtype=np.int32)
    vals = np.empty(3 * n_ref, dtype=np.float64)
    approx = np.empty((n_ref, 3), dtype=np.float64)

    for i in range(n_ref):
        p = ref_pos[i]
        cand_tris: set = set()
        for vid in nn_ids[i]:
            cand_tris.update(v_tris[int(vid)])

        best_d2 = float("inf")
        best_tri = None
        best_w = (1.0, 0.0, 0.0)
        best_proj = cage_pos[int(nn_ids[i, 0])]

        for fi in cand_tris:
            ia, ib, ic = cage_tris[fi]
            a, b, c = cage_pos[ia], cage_pos[ib], cage_pos[ic]
            ab = b - a
            ac = c - a
            ap = p - a
            d1 = float(np.dot(ab, ap))
            d2 = float(np.dot(ac, ap))
            if d1 <= 0.0 and d2 <= 0.0:
                w0, w1, w2 = 1.0, 0.0, 0.0
            else:
                bp = p - b
                d3 = float(np.dot(ab, bp))
                d4 = float(np.dot(ac, bp))
                if d3 >= 0.0 and d4 <= d3:
                    w0, w1, w2 = 0.0, 1.0, 0.0
                else:
                    vc = d1 * d4 - d3 * d2
                    if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
                        v = d1 / max(d1 - d3, 1e-18)
                        w0, w1, w2 = 1.0 - v, v, 0.0
                    else:
                        cp = p - c
                        d5 = float(np.dot(ab, cp))
                        d6 = float(np.dot(ac, cp))
                        if d6 >= 0.0 and d5 <= d6:
                            w0, w1, w2 = 0.0, 0.0, 1.0
                        else:
                            vb = d5 * d2 - d1 * d6
                            if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
                                w = d2 / max(d2 - d6, 1e-18)
                                w0, w1, w2 = 1.0 - w, 0.0, w
                            else:
                                va = d3 * d6 - d5 * d4
                                if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
                                    w = (d4 - d3) / max((d4 - d3) + (d5 - d6), 1e-18)
                                    w0, w1, w2 = 0.0, 1.0 - w, w
                                else:
                                    denom = 1.0 / max(va + vb + vc, 1e-18)
                                    v = vb * denom
                                    w = vc * denom
                                    w0, w1, w2 = 1.0 - v - w, v, w
            proj = w0 * a + w1 * b + w2 * c
            diff = p - proj
            err2 = float(np.dot(diff, diff))
            if err2 < best_d2:
                best_d2 = err2
                best_tri = (int(ia), int(ib), int(ic))
                best_w = (w0, w1, w2)
                best_proj = proj
                if err2 < 1e-10:
                    break

        if best_tri is None:
            nid = int(nn_ids[i, 0])
            best_tri = (nid, nid, nid)
            best_w = (1.0, 0.0, 0.0)
            best_proj = cage_pos[nid]

        base = 3 * i
        rows[base : base + 3] = i
        cols[base : base + 3] = best_tri
        vals[base : base + 3] = best_w
        approx[i] = best_proj

    S = sparse.coo_matrix((vals, (rows, cols)), shape=(n_ref, n_cage)).tocsr()
    dists = np.linalg.norm(approx - ref_pos, axis=1)
    stats = {
        "median_mm": float(np.median(dists)),
        "p95_mm": float(np.percentile(dists, 95.0)),
        "max_mm": float(np.max(dists)),
    }
    return S, stats


def load_s0_mesh_bundle(asset_root: Path, subject_index: int = 0) -> SubjectMeshBundle:
    """Load real `s0` compacted mesh (`tissue != 6`) and optical eye globes from tables."""
    tables = asset_root / "out" / "expedition_8h_heads" / "tables"
    g_raw = (tables / "HeadGeom.bin").read_bytes()
    t_raw = (tables / "HeadTopo.bin").read_bytes()
    o_raw = (tables / "SceneOpticalBuf.bin").read_bytes()

    ghdr = struct.unpack_from("<16I", g_raw, 0)
    thdr = struct.unpack_from("<16I", t_raw, 0)
    ohdr = struct.unpack_from("<16I", o_raw, 0)
    if ghdr[0] != 0x4847454D or thdr[0] != 0x48544F50 or ohdr[0] != 0x484F5054:
        raise ValueError("Unexpected table magic in HeadGeom/HeadTopo/SceneOpticalBuf")

    g_f = np.frombuffer(g_raw, dtype="<f4").reshape(-1, 4)
    t_f = np.frombuffer(t_raw, dtype="<f4").reshape(-1, 4)
    o_f = np.frombuffer(o_raw, dtype="<f4").reshape(-1, 4)

    def _load_tier(tier_idx: int) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        goff, grps, gnv, grpv = ghdr[4 + 4 * tier_idx : 8 + 4 * tier_idx]
        toff, _, tnc, _ = thdr[4 + 4 * tier_idx : 8 + 4 * tier_idx]
        sub_start = goff + subject_index * grps
        sub = g_f[sub_start : sub_start + gnv * grpv].reshape(gnv, grpv, 4)
        rows = t_f[toff : toff + tnc]
        tis = rows[:, 3].astype(np.int32)
        keep_corner = tis != 6  # exclude orc tusks (matching human runtime)
        kept = rows[keep_corner]
        orig_vids = kept[:, 0].astype(np.int32)
        uniq_orig = np.unique(orig_vids)
        remap = np.full(gnv, -1, dtype=np.int32)
        remap[uniq_orig] = np.arange(len(uniq_orig), dtype=np.int32)
        tris = remap[orig_vids].reshape(-1, 3).astype(np.int32)
        tri_tis = kept[:, 3].astype(np.int32).reshape(-1, 3)[:, 0]
        tri_uv = kept[:, 1:3].astype(np.float64).reshape(-1, 3, 2)

        pos = sub[uniq_orig, 0, :3].astype(np.float64)
        nrm = sub[uniq_orig, 1, :3].astype(np.float64)
        nrm_len = np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
        nrm /= nrm_len
        ao = sub[uniq_orig, 1, 3].astype(np.float64)
        masks = sub[uniq_orig, 2, :4].astype(np.float64)
        return uniq_orig, pos, nrm, ao, masks, tris, tri_tis, tri_uv

    c_orig, c_pos, _, _, _, c_tris, _, _ = _load_tier(0)
    r_orig, r_pos, r_nrm, r_ao, r_masks, r_tris, r_tri_tis, r_tri_uv = _load_tier(1)

    if len(r_pos) > MAX_REFINED_HEIGHTS:
        raise ValueError(f"Compacted tier-1 vertex count {len(r_pos)} > {MAX_REFINED_HEIGHTS}")

    # Assign one representative UV per vertex (preferring exterior skin corners).
    v_uv = np.zeros((len(r_pos), 2), dtype=np.float64)
    v_skin = np.zeros(len(r_pos), dtype=bool)
    skin_tris = r_tri_tis == 0
    for fi in np.flatnonzero(~skin_tris):
        for k in range(3):
            v_uv[r_tris[fi, k]] = r_tri_uv[fi, k]
    for fi in np.flatnonzero(skin_tris):
        for k in range(3):
            vid = int(r_tris[fi, k])
            v_uv[vid] = r_tri_uv[fi, k]
            v_skin[vid] = True

    S, s_err = _build_barycentric_subdivision_matrix(c_pos, c_tris, r_pos)
    reg_ids = _classify_s0_regions(r_pos, r_masks)

    mesh = SubdivisionMesh(
        cage_vertices=c_pos,
        refined_triangles=r_tris,
        subdivision_matrix=S,
        cage_triangles=c_tris,
        region_ids=reg_ids,
        region_names=dict(REGION_NAMES),
    )

    # Extract real s0 eye globe centers from SceneOpticalBuf directory entry 3.
    lid_off, lid_rps, _, _ = ohdr[12:16]
    eye_specs: List[EyeGlobeSpec] = []
    for side_off in (0, 4):
        c_xyz = o_f[lid_off + subject_index * lid_rps + side_off, :3].astype(np.float64)
        gc = (float(c_xyz[0]), float(c_xyz[1]), float(c_xyz[2]))
        near_lid = (
            v_skin
            & (r_masks[:, 3] > 0.3)
            & (r_pos[:, 2] > gc[2] + 4.0)
            & (np.hypot(r_pos[:, 0] - gc[0], r_pos[:, 1] - gc[1]) < 15.0)
        )
        eye_specs.append(
            EyeGlobeSpec(
                center_mm=gc,
                lid_vertex_ids=np.flatnonzero(near_lid).astype(np.int32),
                min_clearance_mm=DEFAULT_EYE_CLEARANCE_MM,
            )
        )

    # Identify real opposing nostril rim vertex pairs on the underside of the nose.
    nostril_pairs: List[List[int]] = []
    nose_pool = np.flatnonzero(
        v_skin & (r_masks[:, 3] > 0.4) & (r_pos[:, 1] > 246.0) & (r_pos[:, 1] < 270.0) & (r_pos[:, 2] > 118.0)
    )
    if len(nose_pool) > 0:
        for side in (-1.0, 1.0):
            p_top = np.array([side * 10.0, 263.0, 134.0])
            p_bot = np.array([side * 10.0, 253.0, 130.0])
            v_top = int(nose_pool[int(np.argmin(np.linalg.norm(r_pos[nose_pool] - p_top[None, :], axis=1)))])
            v_bot = int(nose_pool[int(np.argmin(np.linalg.norm(r_pos[nose_pool] - p_bot[None, :], axis=1)))])
            if v_top != v_bot:
                nostril_pairs.append([v_top, v_bot])

    return SubjectMeshBundle(
        mesh=mesh,
        cage_orig_ids=c_orig,
        ref_orig_ids=r_orig,
        ref_normals=r_nrm,
        ref_ao=r_ao,
        ref_masks=r_masks,
        tri_tissues=r_tri_tis,
        tri_corner_uvs=r_tri_uv,
        vertex_uvs=v_uv,
        vertex_is_skin=v_skin,
        eye_globes=tuple(eye_specs),
        nostril_pairs=np.asarray(nostril_pairs, dtype=np.int32) if nostril_pairs else np.empty((0, 2), dtype=np.int32),
        region_ids=reg_ids,
        subdivision_fit_err_mm=s_err,
    )


def _extract_foreground_mask(rgb01: np.ndarray, threshold: float = 0.055) -> np.ndarray:
    """Segment subject bust from uniform studio background via corner median & largest CC."""
    corners = np.concatenate(
        [
            rgb01[:24, :24].reshape(-1, 3),
            rgb01[:24, -24:].reshape(-1, 3),
            rgb01[-24:, :24].reshape(-1, 3),
            rgb01[-24:, -24:].reshape(-1, 3),
        ],
        axis=0,
    )
    # Use upper corners primarily (shoulders touch lower edge of portrait frame).
    upper = np.concatenate(
        [rgb01[:32, :32].reshape(-1, 3), rgb01[:32, -32:].reshape(-1, 3)], axis=0
    )
    bg = np.median(upper if len(upper) > 0 else corners, axis=0)
    dist = np.linalg.norm(rgb01 - bg[None, None, :], axis=-1)
    mask = dist > threshold
    lbl, n_cc = label(mask)
    if n_cc > 1:
        sizes = np.bincount(lbl.ravel())
        sizes[0] = 0
        mask = lbl == int(np.argmax(sizes))
    return binary_fill_holes(mask)


def _extract_silhouette_anchors(mask: np.ndarray) -> Dict[str, Tuple[float, float]]:
    """Extract 8 deterministic rigid contour anchors across crown, temples, ears, cheeks, neck."""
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
            return float(xs.mean()), float(xs.mean()), float(yc)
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


def _align_target_to_loft(
    target_rgb01: np.ndarray,
    loft_rgb01: np.ndarray,
    name: str,
    *,
    mask_threshold: float = 0.055,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, Dict[str, Any]]:
    """Run strict 4-DOF similarity audit & return aligned target, masks, and stats."""
    loft_mask = _extract_foreground_mask(loft_rgb01, threshold=mask_threshold)
    tgt_mask = _extract_foreground_mask(target_rgb01, threshold=mask_threshold)
    iou_before = float(np.sum(loft_mask & tgt_mask)) / max(float(np.sum(loft_mask | tgt_mask)), 1.0)

    ref_a = _extract_silhouette_anchors(loft_mask)
    tgt_a = _extract_silhouette_anchors(tgt_mask)
    rep = fit_similarity_2d(
        tgt_a,
        ref_a,
        image_size=(loft_rgb01.shape[1], loft_rgb01.shape[0]),
        config=AlignmentConfig(max_median_px=1.0, max_p95_px=2.0, max_scale_dev=0.08, max_roll_deg=5.0),
    )

    applied_tf: Optional[Similarity2D] = None
    aligned_rgb = target_rgb01
    aligned_mask = tgt_mask
    if rep.transform is not None and not rep.chirality_flip_detected:
        center = np.array([[0.5 * loft_rgb01.shape[1], 0.5 * loft_rgb01.shape[0]]], dtype=np.float64)
        shift_px = float(np.linalg.norm(rep.transform.apply(center)[0] - center[0]))
        rigid_sane = (
            abs(rep.transform.scale - 1.0) <= 0.08
            and abs(rep.transform.roll_deg) <= 5.0
            and shift_px <= 40.0
        )
        # Only apply a sane rigid 4-DOF similarity if accepted or improves silhouette IoU (never warp!).
        if rigid_sane:
            cand_mask = rep.transform.warp_image(tgt_mask.astype(np.float32), order=0, cval=0.0) >= 0.5
            cand_iou = float(np.sum(loft_mask & cand_mask)) / max(float(np.sum(loft_mask | cand_mask)), 1.0)
            if rep.accepted or cand_iou > iou_before + 0.002:
                aligned_rgb = np.clip(rep.transform.warp_image(target_rgb01.astype(np.float32), order=1, cval=0.0), 0.0, 1.0).astype(np.float64)
                aligned_mask = cand_mask
                applied_tf = rep.transform
                iou_after = cand_iou
            else:
                iou_after = iou_before
        else:
            iou_after = iou_before
    else:
        iou_after = iou_before

    report = {
        "pair": name,
        "accepted_strict_2px": bool(rep.accepted),
        "applied_similarity": None if applied_tf is None else applied_tf.to_dict(),
        "median_anchor_px": float(rep.median_residual_px),
        "p95_anchor_px": float(rep.p95_residual_px),
        "max_anchor_px": float(rep.max_residual_px),
        "chirality_flip": bool(rep.chirality_flip_detected),
        "rejection_reasons": list(rep.rejection_reasons),
        "iou_before": iou_before,
        "iou_after": iou_after,
    }
    return aligned_rgb, aligned_mask, loft_mask, report


def _rasterize_gbuffer_attrs(
    vertices: np.ndarray,
    normals: np.ndarray,
    triangles: np.ndarray,
    tri_tissues: np.ndarray,
    tri_corner_uvs: np.ndarray,
    camera: PortraitCamera,
    rig: StudioRig,
) -> Dict[str, np.ndarray]:
    """Rasterize world normals, view dirs, per-corner UVs, skin mask, and key shadow visibility."""
    rv = rasterize_clay_view(vertices, triangles, camera, rig, light_params=ClayLightParams(key_only=True, use_area_key=True))
    H, W = camera.height, camera.width
    hit = rv.tri_id >= 0
    ys, xs = np.nonzero(hit)

    uv_map = np.zeros((H, W, 2), dtype=np.float64)
    nrm_map = np.zeros((H, W, 3), dtype=np.float64)
    vd_map = np.zeros((H, W, 3), dtype=np.float64)
    pos_map = np.zeros((H, W, 3), dtype=np.float64)
    skin_mask = np.zeros((H, W), dtype=bool)
    vis_key = np.ones((H, W), dtype=np.float64)

    if len(xs) > 0:
        tids = rv.tri_id[ys, xs]
        bary = rv.bary[ys, xs]
        tv = triangles[tids]
        c_uv = tri_corner_uvs[tids]  # (K, 3, 2)
        uv_map[ys, xs] = np.einsum("ki,kij->kj", bary, c_uv)
        n_hit = (
            bary[:, 0:1] * normals[tv[:, 0]]
            + bary[:, 1:2] * normals[tv[:, 1]]
            + bary[:, 2:3] * normals[tv[:, 2]]
        )
        n_hit /= np.maximum(np.linalg.norm(n_hit, axis=1, keepdims=True), 1e-12)
        nrm_map[ys, xs] = n_hit
        p_hit = (
            bary[:, 0:1] * vertices[tv[:, 0]]
            + bary[:, 1:2] * vertices[tv[:, 1]]
            + bary[:, 2:3] * vertices[tv[:, 2]]
        )
        pos_map[ys, xs] = p_hit
        v_hit = camera.eye_mm[None, :] - p_hit
        v_hit /= np.maximum(np.linalg.norm(v_hit, axis=1, keepdims=True), 1e-12)
        vd_map[ys, xs] = v_hit
        skin_mask[ys, xs] = tri_tissues[tids] == 0

        # Soft key-light visibility via lightweight shadow z-buffer from key direction.
        key_dir = rig.lights[0].direction
        key_cam = build_portrait_camera(
            "key_shadow", 99, rig.lights[0].az_deg, rig.lights[0].el_deg,
            target_mm=DEFAULT_LIGHT_ANCHOR_MM, dist_mm=1300.0, width=256, height=256,
        )
        rv_k = rasterize_clay_view(vertices, triangles, key_cam, rig)
        k_xy, k_z = key_cam.project(p_hit)
        kx = np.clip(np.rint(k_xy[:, 0] - 0.5).astype(np.int32), 0, 255)
        ky = np.clip(np.rint(k_xy[:, 1] - 0.5).astype(np.int32), 0, 255)
        z_ref = rv_k.depth[ky, kx]
        occluded = np.isfinite(z_ref) & (k_z > z_ref + 4.5)
        ndotl = n_hit @ key_dir
        vis_k = np.where(occluded, 0.25, 1.0) * np.clip((ndotl + 0.15) / 0.35, 0.0, 1.0)
        vis_key[ys, xs] = vis_k

    return {
        "mask": hit,
        "skin_mask": skin_mask,
        "uv_map": uv_map,
        "normal_map": nrm_map,
        "view_dir_map": vd_map,
        "pos_map": pos_map,
        "vis_key": vis_key,
    }


def _splat_to_uv_grid(
    uv: np.ndarray,
    values: np.ndarray,
    weights: np.ndarray,
    dim: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """Deterministic weighted box-splat of scattered UV samples onto a `(dim, dim)` grid."""
    u = np.clip(uv[:, 0], 0.0, 0.999999)
    v = np.clip(uv[:, 1], 0.0, 0.999999)
    ix = np.floor(u * dim).astype(np.int32)
    iy = np.floor(v * dim).astype(np.int32)
    flat = iy * dim + ix
    w = np.maximum(weights, 0.0)
    w_sum = np.bincount(flat, weights=w, minlength=dim * dim).astype(np.float64)
    val_sum = np.bincount(flat, weights=w * values, minlength=dim * dim).astype(np.float64)
    out = np.where(w_sum > 1e-12, val_sum / np.maximum(w_sum, 1e-12), 0.0)
    return out.reshape(dim, dim), w_sum.reshape(dim, dim)


def _inpaint_grid_masked(grid: np.ndarray, valid: np.ndarray, sigma: float = 2.0) -> np.ndarray:
    """Smooth normalized convolution fill so Gaussian/Hessian filters have clean UV borders."""
    w = valid.astype(np.float64)
    num = gaussian_filter(np.where(valid, grid, 0.0), sigma=sigma)
    den = gaussian_filter(w, sigma=sigma)
    filled = np.where(den > 1e-6, num / np.maximum(den, 1e-6), 0.0)
    return np.where(valid, grid, filled)


def _build_studio_lights_for_delight(rig: StudioRig) -> List[StudioLight]:
    """Convert Loft's calibrated 3-lamp StudioRig into `photoskin_delight.StudioLight` entries."""
    out: List[StudioLight] = []
    for lt in rig.lights:
        tint = np.asarray(lt.tint_rgb, dtype=np.float64)
        rad = math.pi * lt.e_over_pi * tint
        ang_r = 0.5 * math.atan2(0.5 * max(lt.width_mm, lt.height_mm), max(lt.dist_mm, 1.0))
        out.append(StudioLight(direction=lt.direction.copy(), radiance=rad, angular_radius=float(np.clip(ang_r, 0.08, 0.45))))
    # Soft hemisphere studio ambient fill from top/bottom (matches pass_head ambient).
    amb_top = np.asarray(rig.ambient_top, dtype=np.float64) * math.pi * 1.4
    out.append(StudioLight(direction=np.array([0.0, 1.0, 0.25]), radiance=amb_top, angular_radius=0.65))
    return out


def _estimate_initial_clay_tone(
    target_lin: np.ndarray,
    loft_mask: np.ndarray,
    tgt_mask: np.ndarray,
    mesh: SubdivisionMesh,
    camera: PortraitCamera,
    rig: StudioRig,
    lp_base: ClayLightParams,
) -> Tuple[float, float]:
    """Fit global 2-scalar `(gain, ambient_lift)` matching Gemini clay studio tone to Loft HEYKEL."""
    rv = rasterize_clay_view(mesh.refined_rest, mesh.refined_triangles, camera, rig, light_params=lp_base)
    valid = binary_erosion(rv.mask & loft_mask & tgt_mask, iterations=4)
    ys, xs = np.nonzero(valid)
    if len(xs) < 200:
        return 1.0, 0.0
    ren_v = rv.image[ys, xs]
    tgt_v = target_lin[ys, xs]
    keep = (ren_v > 0.02) & (tgt_v > 0.02) & (tgt_v < 0.95)
    if int(np.sum(keep)) < 200:
        return 1.0, 0.0
    x = ren_v[keep]
    y = tgt_v[keep]
    # Robust 2-scalar linear fit y ≈ a * x + b (global albedo gain + soft gray-room bounce floor).
    A = np.stack([x, np.ones_like(x)], axis=1)
    coef, _, _, _ = np.linalg.lstsq(A, y, rcond=None)
    gain = float(np.clip(coef[0], 0.50, 2.00))
    bias = float(np.clip(coef[1], 0.0, 0.14))
    return gain, bias


def _project_vertex_heights_to_uv(
    bundle: SubjectMeshBundle,
    h_mm: np.ndarray,
    atlas_dim: int = 512,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Rasterize per-vertex `h_mm` residual (high-pass) & region IDs onto UV space."""
    v_skin = bundle.vertex_is_skin & (bundle.ref_masks[:, 3] > 0.45)
    uv = bundle.vertex_uvs[v_skin]
    hv = h_mm[v_skin]
    rv = bundle.region_ids[v_skin]
    # Remove very low-frequency offset (> ~12 mm) so marks encode creases/folds/bags rather than global shift.
    grid_h, grid_w = _splat_to_uv_grid(uv, hv, np.ones_like(hv), atlas_dim)
    valid = grid_w > 0.0
    filled = _inpaint_grid_masked(grid_h, valid, sigma=2.5)
    hp_h = np.where(valid, filled - gaussian_filter(filled, sigma=6.0), 0.0)
    # Majority/nearest region ID per UV texel.
    reg_grid = np.zeros((atlas_dim, atlas_dim), dtype=np.int32)
    u = np.clip(uv[:, 0], 0.0, 0.999999)
    v = np.clip(uv[:, 1], 0.0, 0.999999)
    ix = np.floor(u * atlas_dim).astype(np.int32)
    iy = np.floor(v * atlas_dim).astype(np.int32)
    reg_grid[iy, ix] = rv
    return hp_h, valid, reg_grid


def _region_displacement_stats(
    bundle: SubjectMeshBundle,
    X_dec: np.ndarray,
) -> Dict[str, Dict[str, float]]:
    """Compute exact 3D vertex displacement stats per anatomical region."""
    disp = np.linalg.norm(X_dec - bundle.mesh.refined_rest, axis=1)
    out: Dict[str, Dict[str, float]] = {}
    for rid, rname in sorted(REGION_NAMES.items()):
        m = bundle.region_ids == rid
        if not np.any(m):
            continue
        d = disp[m]
        out[rname] = {
            "vertices": int(np.sum(m)),
            "median_mm": float(np.median(d)),
            "p95_mm": float(np.percentile(d, 95.0)),
            "max_mm": float(np.max(d)),
        }
    return out


def _build_lpskpp_from_fit(
    bundle: SubjectMeshBundle,
    clay_res: Any,
    mat_field_f32: np.ndarray,
    field_lo: np.ndarray,
    field_hi: np.ndarray,
    relief_marks: Any,
    pigment_marks: Any,
    *,
    seed: int = 0,
) -> Tuple[bytes, PhotoSkinContainer]:
    """Assemble verified fixed-budget `LPSKPP01` binary archive (<= 506,000 B)."""
    # Extract raw quantized PSKN1 sections directly from Shape-from-Clay result.
    blob = clay_res.container_bytes
    hdr = PSKN_HEADER_STRUCT.unpack_from(blob)
    cage_off, cage_unpadded = hdr[8], hdr[9]
    heights_off, heights_unpadded = hdr[11], hdr[12]
    sparse_off, sparse_unpadded = hdr[14], hdr[15]
    height_step_mm = float(hdr[17])
    local_step_mm = float(hdr[18])

    cage_bytes = blob[cage_off : cage_off + cage_unpadded]
    heights_i8 = np.frombuffer(blob[heights_off : heights_off + heights_unpadded], dtype=np.int8).copy()
    sparse_u64 = np.frombuffer(blob[sparse_off : sparse_off + sparse_unpadded], dtype="<u8").copy()

    lo_t = tuple(float(v) for v in field_lo)
    hi_t = tuple(float(v) for v in field_hi)
    mat_q = PhotoSkinContainer.quantize_material_field(mat_field_f32, lo=lo_t, hi=hi_t)

    relief_bytes = pack_marks(relief_marks)
    pigment_bytes = pack_marks(pigment_marks)
    template_hash = bundle.mesh.template_sha256()
    uv_hash = hashlib.sha256(np.ascontiguousarray(bundle.vertex_uvs, dtype="<f8").tobytes()).digest()

    container = PhotoSkinContainer(
        cage_bytes=cage_bytes,
        refined_heights=heights_i8,
        sparse_xyz=sparse_u64,
        material_field=mat_q,
        relief_marks=relief_bytes,
        relief_count=int(relief_marks.count),
        pigment_marks=pigment_bytes,
        pigment_count=int(pigment_marks.count),
        chart_mm=DEFAULT_CHART_MM,
        atlas_dim=2048,
        field_dim=DEFAULT_FIELD_DIM,
        field_channels=6,
        field_box=DEFAULT_FIELD_BOX,
        height_step_mm=height_step_mm,
        local_step_mm=local_step_mm,
        seed=int(seed),
        template_hash=template_hash,
        uv_hash=uv_hash,
        field_lo=lo_t,
        field_hi=hi_t,
    )
    packed = encode_container(container, fixed_budget=True)
    # Mandatory round-trip decode check before returning.
    decoded = decode_container(packed)
    assert len(packed) <= MAX_CONTAINER_BYTES
    assert decoded.relief_count == relief_marks.count
    assert decoded.pigment_count == pigment_marks.count
    return packed, decoded


def _build_clean_skin_and_relief_masks(
    pos_map: np.ndarray,
    nrm_map: np.ndarray,
    vis_key: np.ndarray,
    skin_mask: np.ndarray,
    fg_mask: np.ndarray,
    img_luma: np.ndarray,
    key_dir: np.ndarray,
    eye_globes: Sequence[EyeGlobeSpec],
    *,
    mask_beard: bool = True,
) -> Tuple[np.ndarray, np.ndarray, float]:
    """Build strict 3D anatomical + photometric masks excluding sockets, brows, beard, hair & deep shadows.

    Returns `(clean_pigment_mask, key_ndotl, median_exposed_luma)`.
    """
    px = pos_map[..., 0]
    py = pos_map[..., 1]
    pz = pos_map[..., 2]
    ax = np.abs(px)

    # 1. Eye sockets, eyelids, eyelashes, tear-duct cavity (~20.5 mm radius around each globe center).
    eye_excl = np.zeros(skin_mask.shape, dtype=bool)
    for eg in eye_globes:
        gx, gy, gz = eg.center_mm
        eye_excl |= (np.hypot(px - gx, py - gy) < 20.5) & (pz > gz - 5.0)
    # Also bridge dark upper-orbital crease shadow slightly above globe center.
    eye_excl |= (ax >= 11.0) & (ax <= 52.0) & (py >= 292.0) & (py <= 316.0) & (pz > 92.0)

    # 2. Eyebrows (anatomical brow arch where dark brow hairs sit).
    brow_excl = (ax >= 7.0) & (ax <= 58.0) & (py >= 312.0) & (py <= 334.0) & (pz > 90.0)

    # 3. Nostril cavities, alar shadow undercuts & lip vermilion / oral seam.
    nostril_excl = (ax < 19.5) & (py >= 246.0) & (py <= 268.0) & (pz > 108.0)
    lip_excl = (ax < 35.0) & (py >= 224.0) & (py <= 246.0) & (pz > 106.0)

    # 4. Mustache, philtrum, chin & jaw beard stubble (3D hair strands own facial hair!).
    beard_excl = np.zeros(skin_mask.shape, dtype=bool)
    if mask_beard:
        beard_excl |= (ax < 38.0) & (py >= 235.0) & (py <= 260.0) & (pz > 98.0)
        beard_excl |= (ax < 58.0) & (py >= 192.0) & (py < 252.0) & (pz > 82.0)

    # 5. Scalp hairline, bangs, temples & sideburns.
    scalp_excl = (py > 358.0) | (pz < 58.0) | ((ax > 60.0) & (py > 270.0) & (pz < 88.0))

    # 6. Photometric lighting & hair/shadow outlier exclusion.
    ndotl_key = np.einsum("ijk,k->ij", nrm_map, key_dir)
    lit_ok = (vis_key >= 0.42) & (ndotl_key >= 0.18)

    base_skin = fg_mask & skin_mask & (~eye_excl) & (~brow_excl) & (~nostril_excl) & (~lip_excl) & (~beard_excl) & (~scalp_excl)
    # Measure median exposed cheek/forehead luminance to reject stray dark hair strands & shadow crevices.
    exposed = base_skin & lit_ok & (img_luma > 0.03) & (img_luma < 0.92)
    med_luma = float(np.median(img_luma[exposed])) if np.any(exposed) else 0.18
    photo_ok = (img_luma >= 0.34 * med_luma) & (img_luma <= 0.94)
    clean_pig = base_skin & lit_ok & photo_ok
    return clean_pig, ndotl_key, med_luma


def _build_clay_relief_mask(
    pos_map: np.ndarray,
    skin_mask: np.ndarray,
    eye_globes: Sequence[EyeGlobeSpec],
) -> np.ndarray:
    """Exclude only inner eye apertures, nostrils, mouth slit & cut bust edge on bald clay."""
    px = pos_map[..., 0]
    py = pos_map[..., 1]
    pz = pos_map[..., 2]
    ax = np.abs(px)
    excl = np.zeros(skin_mask.shape, dtype=bool)
    for eg in eye_globes:
        gx, gy, gz = eg.center_mm
        excl |= (np.hypot(px - gx, py - gy) < 13.0) & (pz > gz - 4.0)
    excl |= (ax < 16.0) & (py >= 249.0) & (py <= 264.0) & (pz > 112.0)  # nostrils
    excl |= (ax < 32.0) & (py >= 229.0) & (py <= 241.0) & (pz > 108.0)  # lip seam
    excl |= (py < 170.0) | (pz < 48.0)  # bust base & back of head
    return skin_mask & (~excl)


def _calibrate_34_photo_camera(
    bundle: SubjectMeshBundle,
    tp_mask: np.ndarray,
    rig: StudioRig,
) -> Tuple[PortraitCamera, float]:
    """Sweep turntable yaw/elevation to lock onto `s0_34_photo` exact camera pose."""
    tp_256 = tp_mask[::4, ::4]
    best_iou = -1.0
    best_pose = (35.0, 0.0)
    for yaw in (20.0, 25.0, 30.0, 35.0, 38.0, 41.0, 45.0, 48.0):
        for el in (-2.0, 0.0):
            cam = build_portrait_camera("scan", 1, yaw, el, target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=256, height=256)
            rv = rasterize_clay_view(bundle.mesh.refined_rest, bundle.mesh.refined_triangles, cam, rig)
            iou = float(np.sum(rv.mask & tp_256)) / max(float(np.sum(rv.mask | tp_256)), 1.0)
            if iou > best_iou:
                best_iou = iou
                best_pose = (yaw, el)
    # Local 1.0-deg refinement around best coarse match.
    cy, ce = best_pose
    for dy in (-2.0, -1.0, 0.0, 1.0, 2.0):
        for de in (-1.0, 0.0, 1.0):
            yaw = cy + dy
            el = ce + de
            cam = build_portrait_camera("scan", 1, yaw, el, target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=256, height=256)
            rv = rasterize_clay_view(bundle.mesh.refined_rest, bundle.mesh.refined_triangles, cam, rig)
            iou = float(np.sum(rv.mask & tp_256)) / max(float(np.sum(rv.mask | tp_256)), 1.0)
            if iou > best_iou:
                best_iou = iou
                best_pose = (yaw, el)
    yaw_opt, el_opt = best_pose
    cam_full = build_portrait_camera(
        f"34_{yaw_opt:.0f}_{el_opt:+.0f}", 1, yaw_opt, el_opt,
        target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=1024, height=1024,
    )
    return cam_full, best_iou


def run_distill_3x3(
    *,
    asset_root: Path,
    targets_dir: Path,
    out_dir: Path,
    subject_index: int = 0,
    hero_id: str = "s0",
    fit_size: int = 256,
    delight_size: int = 512,
    atlas_dim: int = 1024,
    max_iters: int = 8,
    h_smooth_iters: int = 2,
    h_smooth_lam: float = 0.35,
    shuffle_seed: int = 20261230,
) -> Dict[str, Any]:
    """Multi-view 9-view 3x3 PhotoSkin++ distiller (7 train / 2 sealed held-out ±30 deg).

    Uses canonical `render_9view_anchor_grid.NINE_GRID_VIEWS` layout:
      - Train (7): (-90,0), (-45,0), (0,0), (+45,0), (+90,0), (0,+25), (0,-25)
      - Sealed Held-Out (2): (-30,0), (+30,0) — NEVER used in fitting or mark extraction;
        evaluated ONLY for objective held-out clay RMS and delighted photo RMS.
    """
    t0 = time.time()
    out_dir.mkdir(parents=True, exist_ok=True)
    clay_3x3_path = targets_dir / f"{hero_id}_clay_3x3.png"
    photo_3x3_path = targets_dir / f"{hero_id}_photo_3x3.png"

    print(f"[{hero_id}-distill-3x3] Loading real {hero_id} mesh (subject={subject_index}) from {asset_root}/out/expedition_8h_heads/tables ...")
    bundle = load_s0_mesh_bundle(asset_root, subject_index=subject_index)
    print(
        f"[{hero_id}-distill-3x3] Loaded {hero_id}: cage={bundle.mesh.n_cage}, ref={bundle.mesh.n_ref}, "
        f"tris={len(bundle.mesh.refined_triangles)}, S_err_p95={bundle.subdivision_fit_err_mm['p95_mm']:.4f} mm"
    )

    clay_grid = _load_rgb_srgb01(clay_3x3_path)
    photo_grid = _load_rgb_srgb01(photo_3x3_path)
    clay_tiles_all = slice_3x3_grid(clay_grid)
    photo_tiles_all = slice_3x3_grid(photo_grid)

    clay_train_raw, clay_held_raw = split_train_held_out(clay_tiles_all)
    photo_train_raw, photo_held_raw = split_train_held_out(photo_tiles_all)
    if len(clay_train_raw) != 7 or len(clay_held_raw) != 2:
        raise ValueError(f"Expected 7 train / 2 held-out clay tiles, got {len(clay_train_raw)} / {len(clay_held_raw)}")
    if len(photo_train_raw) != 7 or len(photo_held_raw) != 2:
        raise ValueError(f"Expected 7 train / 2 held-out photo tiles, got {len(photo_train_raw)} / {len(photo_held_raw)}")

    luma_w = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)
    rig_clay = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=1)
    rig_photo = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=0)
    lp_matte = ClayLightParams(key_only=True, use_area_key=True, albedo=0.50)

    # (a) Per-tile 4-DOF 2D similarity alignment against exact rendered Loft anchor tile.
    print(f"[{hero_id}-distill-3x3] (a) Aligning 9 clay + 9 photo tiles against exact Loft anchor grid ...")
    clay_aligned_map: Dict[str, Dict[str, Any]] = {}
    photo_aligned_map: Dict[str, Dict[str, Any]] = {}
    clay_align_reports: List[Dict[str, Any]] = []
    photo_align_reports: List[Dict[str, Any]] = []

    for c_tile in clay_tiles_all:
        th, tw = c_tile["image"].shape[:2]
        t_sz = min(th, tw)
        c_img = c_tile["image"] if th == tw else _resize_img(c_tile["image"], t_sz)
        cam, _anchor_rgb, anchor_mask = _render_anchor_tile(
            bundle, rig_clay, lp_matte, c_tile["name"], c_tile["index"],
            c_tile["yaw_deg"], c_tile["elevation_deg"], t_sz, held_out=bool(c_tile["held_out"]),
        )
        al_rgb, al_mask, rep = _align_tile_to_anchor(
            c_img, anchor_mask, f"clay_{c_tile['name']}", mask_threshold=0.025,
        )
        rep["held_out"] = bool(c_tile["held_out"])
        rep["yaw_deg"] = float(c_tile["yaw_deg"])
        rep["elevation_deg"] = float(c_tile["elevation_deg"])
        clay_align_reports.append(rep)
        clay_aligned_map[c_tile["name"]] = {
            **c_tile,
            "camera": cam,
            "anchor_mask": anchor_mask,
            "aligned_rgb": al_rgb,
            "aligned_lin": _srgb_to_linear(al_rgb) @ luma_w,
            "aligned_mask": al_mask,
            "report": rep,
        }
        status = "REJECT" if rep["rejected"] else (f"DOWNW({rep['alignment_weight']:.2f})" if rep["downweighted"] else "OK")
        print(
            f"  clay  [{c_tile['index']}] {c_tile['name']:10s} (held={str(c_tile['held_out']):5s}): "
            f"IoU {rep['iou_before']:.3f}->{rep['iou_after']:.3f}, med={rep['median_anchor_px']:.2f}px "
            f"p95={rep['p95_anchor_px']:.2f}px {status}"
        )

    for p_tile in photo_tiles_all:
        th, tw = p_tile["image"].shape[:2]
        t_sz = min(th, tw)
        p_img = p_tile["image"] if th == tw else _resize_img(p_tile["image"], t_sz)
        cam, _anchor_rgb, anchor_mask = _render_anchor_tile(
            bundle, rig_clay, lp_matte, p_tile["name"], p_tile["index"],
            p_tile["yaw_deg"], p_tile["elevation_deg"], t_sz, held_out=bool(p_tile["held_out"]),
        )
        al_rgb, al_mask, rep = _align_tile_to_anchor(
            p_img, anchor_mask, f"photo_{p_tile['name']}", mask_threshold=0.06,
        )
        rep["held_out"] = bool(p_tile["held_out"])
        rep["yaw_deg"] = float(p_tile["yaw_deg"])
        rep["elevation_deg"] = float(p_tile["elevation_deg"])
        photo_align_reports.append(rep)
        photo_aligned_map[p_tile["name"]] = {
            **p_tile,
            "camera": cam,
            "anchor_mask": anchor_mask,
            "aligned_rgb": al_rgb,
            "aligned_lin": _srgb_to_linear(al_rgb),
            "aligned_mask": al_mask,
            "report": rep,
        }
        status = "REJECT" if rep["rejected"] else (f"DOWNW({rep['alignment_weight']:.2f})" if rep["downweighted"] else "OK")
        print(
            f"  photo [{p_tile['index']}] {p_tile['name']:10s} (held={str(p_tile['held_out']):5s}): "
            f"IoU {rep['iou_before']:.3f}->{rep['iou_after']:.3f}, med={rep['median_anchor_px']:.2f}px "
            f"p95={rep['p95_anchor_px']:.2f}px {status}"
        )

    # Filter ONLY training views by alignment gate; sealed held-out views stay strictly separate!
    accepted_clay_train = [
        clay_aligned_map[t["name"]]
        for t in clay_train_raw
        if not clay_aligned_map[t["name"]]["report"]["rejected"]
    ]
    accepted_photo_train = [
        photo_aligned_map[t["name"]]
        for t in photo_train_raw
        if not photo_aligned_map[t["name"]]["report"]["rejected"]
    ]
    clay_held_items = [clay_aligned_map[t["name"]] for t in clay_held_raw]
    photo_held_items = [photo_aligned_map[t["name"]] for t in photo_held_raw]
    if not accepted_clay_train:
        raise ValueError("All 7 clay training tiles failed 4-DOF alignment gate")
    if not accepted_photo_train:
        raise ValueError("All 7 photo training tiles failed 4-DOF alignment gate")

    # (b) Multi-view Shape-from-Clay fit (7 training views max, max_sparse_local=0, ZERO held-out views!).
    def _build_exclude(img_lin: np.ndarray, loft_m: np.ndarray, tgt_m: np.ndarray) -> np.ndarray:
        excl = (~loft_m) | (~tgt_m) | (img_lin < 0.015)
        excl[int(0.88 * img_lin.shape[0]) :, :] = True
        return excl

    print(
        f"[{hero_id}-distill-3x3] (b) Fitting Shape-from-Clay on {len(accepted_clay_train)}/7 train tiles "
        f"(2 held-out sealed) at pyramid ({min(128, fit_size)}, {fit_size}, {fit_size}) ..."
    )
    tone_matches: Dict[str, Dict[str, float]] = {}
    gains_train: List[float] = []
    biases_train: List[float] = []
    clay_train_obs: List[ClayViewObservation] = []
    for item in accepted_clay_train:
        e_v, b_v = _estimate_initial_clay_tone(
            item["aligned_lin"], item["anchor_mask"], item["aligned_mask"],
            bundle.mesh, item["camera"], rig_clay, lp_matte,
        )
        tone_matches[item["name"]] = {"gain": e_v, "ambient_lift": b_v}
        gains_train.append(e_v)
        biases_train.append(b_v)
        norm_v = np.clip((item["aligned_lin"] - b_v) / e_v, 0.0, 1.0)
        item["clay_norm"] = norm_v
        obs = ClayViewObservation(
            camera=item["camera"],
            target_clay=norm_v,
            target_mask=item["anchor_mask"] & item["aligned_mask"],
            exclude_mask=_build_exclude(norm_v, item["anchor_mask"], item["aligned_mask"]),
            weight=float(item["report"]["alignment_weight"]),
        ).resized(fit_size)
        clay_train_obs.append(obs)

    # Normalize sealed held-out clay tiles using ONLY median training tone scalars (zero leakage!).
    med_gain = float(np.median(gains_train))
    med_bias = float(np.median(biases_train))
    clay_held_obs: List[ClayViewObservation] = []
    for item in clay_held_items:
        norm_h = np.clip((item["aligned_lin"] - med_bias) / med_gain, 0.0, 1.0)
        item["clay_norm"] = norm_h
        clay_held_obs.append(
            ClayViewObservation(
                camera=item["camera"],
                target_clay=norm_h,
                target_mask=item["anchor_mask"] & item["aligned_mask"],
                exclude_mask=_build_exclude(norm_h, item["anchor_mask"], item["aligned_mask"]),
                weight=1.0,
            ).resized(fit_size)
        )

    def _eval_clay_rms_map(
        verts: np.ndarray,
        obs_list: Sequence[ClayViewObservation],
        lp_per_view: Optional[Sequence[ClayLightParams]] = None,
    ) -> Dict[str, Optional[float]]:
        out: Dict[str, Optional[float]] = {}
        for idx_o, obs in enumerate(obs_list):
            lp_o = lp_per_view[idx_o] if (lp_per_view is not None and idx_o < len(lp_per_view)) else lp_matte
            rv_o = rasterize_clay_view(verts, bundle.mesh.refined_triangles, obs.camera, rig_clay, light_params=lp_o)
            v_o = binary_erosion(rv_o.mask & obs.target_mask, iterations=2)
            if obs.exclude_mask is not None:
                v_o &= ~obs.exclude_mask
            out[obs.camera.name] = float(np.sqrt(np.mean((rv_o.image[v_o] - obs.target_clay[v_o]) ** 2))) if np.any(v_o) else None
        return out

    init_clay_rms = _eval_clay_rms_map(bundle.mesh.refined_rest, clay_train_obs)
    held_clay_rms_before = _eval_clay_rms_map(bundle.mesh.refined_rest, clay_held_obs)

    barriers = AnatomicalBarriers(
        eye_globes=bundle.eye_globes,
        nostril_pairs=bundle.nostril_pairs if len(bundle.nostril_pairs) > 0 else None,
    )
    clay_cfg = ClayFitConfig(
        pyramid_sizes=(min(128, fit_size), fit_size, fit_size),
        max_outer_iters_per_stage=max_iters,
        cg_max_iters=45,
        cg_tol=2.0e-3,
        fit_nuisance_lighting=True,
        use_mvs_term=True,
        max_sparse_local=0,
        allow_adaptive_height_step=True,
        weights_stage0=SolverWeights(
            w_clay=3.2, w_grad=2.0, w_silhouette=0.55, w_landmark=1.0,
            w_laplacian=0.14, w_rigidity=0.07, w_tangent=2.0, w_damping=0.010,
        ),
        weights_stage1=SolverWeights(
            w_clay=3.8, w_grad=2.4, w_silhouette=0.45, w_landmark=0.9,
            w_laplacian=0.06, w_rigidity=0.04, w_tangent=1.6, w_damping=0.006,
        ),
        weights_stage2_height=SolverWeights(
            w_clay=3.2, w_grad=2.2, w_silhouette=0.25, w_landmark=0.8,
            w_laplacian=0.045, w_rigidity=0.025, w_tangent=0.0, w_damping=0.006,
        ),
    )
    # Pass ONLY training observations (`held_out=False`) to the solver!
    clay_res_raw = fit_shape_from_clay(
        bundle.mesh,
        clay_train_obs,
        rig_clay,
        barriers=barriers,
        config=clay_cfg,
        subject_id=subject_index,
        initial_light_params=lp_matte,
    )
    # Mandatory 1-ring Laplacian smoothing on `h_mm` BEFORE quantization to kill vertical crease ripples.
    clay_res, h_smooth_stats = _apply_h_mm_smoothing_and_repack(
        bundle, clay_res_raw, barriers,
        iterations=h_smooth_iters, lam=h_smooth_lam, subject_index=subject_index,
    )
    clay_res.section_stats.assert_within_budget()

    final_clay_rms = _eval_clay_rms_map(clay_res.decoded_vertices_mm, clay_train_obs, clay_res.light_params)
    # Held-out clay RMS uses ONLY base `lp_matte` (zero held-out nuisance lighting fit!).
    held_clay_rms_after = _eval_clay_rms_map(clay_res.decoded_vertices_mm, clay_held_obs)
    reg_disp = _region_displacement_stats(bundle, clay_res.decoded_vertices_mm)
    print(
        f"  Clay h_mm 1-ring smooth: applied={h_smooth_stats['applied']}, "
        f"roughness {h_smooth_stats['roughness_rms_before_mm']:.4f}->{h_smooth_stats['roughness_rms_after_mm']:.4f} mm"
    )
    print(
        f"  Held-out clay RMS before={held_clay_rms_before} -> after={held_clay_rms_after}, "
        f"flipped={clay_res.flipped_triangles}, min_eye_clr={clay_res.min_eye_clearance_mm:.3f} mm, "
        f"sparse_xyz={clay_res.section_stats.n_sparse}"
    )

    # (c) Multi-view inverse-lighting delighting on accepted training photo tiles ONLY.
    print(
        f"[{hero_id}-distill-3x3] (c) Running masked multi-view delighting on {len(accepted_photo_train)}/7 train tiles "
        f"at {delight_size}x{delight_size} ..."
    )
    key_dir_photo = rig_photo.lights[0].direction
    mask_beard = subject_index in (0, 1, 3)

    imgs_list: List[np.ndarray] = []
    uv_list: List[np.ndarray] = []
    nrm_list: List[np.ndarray] = []
    vd_list: List[np.ndarray] = []
    fg_list: List[np.ndarray] = []
    vis_key_list: List[np.ndarray] = []
    clean_list: List[np.ndarray] = []
    w_list: List[np.ndarray] = []
    clean_counts: Dict[str, int] = {}

    for item in accepted_photo_train:
        cam_p = item["camera"].resized(delight_size)
        img_s = _resize_img(item["aligned_lin"], delight_size)
        fg_s = _resize_mask(item["aligned_mask"], delight_size)
        gb_p = _rasterize_gbuffer_attrs(
            clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
            bundle.tri_tissues, bundle.tri_corner_uvs, cam_p, rig_photo,
        )
        clean_p, ndotl_p, _med_l = _build_clean_skin_and_relief_masks(
            gb_p["pos_map"], gb_p["normal_map"], gb_p["vis_key"], gb_p["skin_mask"],
            fg_s, img_s @ luma_w, key_dir_photo, bundle.eye_globes, mask_beard=mask_beard,
        )
        align_w = float(item["report"]["alignment_weight"])
        w_p = np.where(clean_p, align_w * np.clip(gb_p["vis_key"] * np.clip(ndotl_p, 0.0, 1.0), 0.10, 1.0), 0.0)
        imgs_list.append(img_s)
        uv_list.append(gb_p["uv_map"])
        nrm_list.append(gb_p["normal_map"])
        vd_list.append(gb_p["view_dir_map"])
        fg_list.append(fg_s)
        vis_key_list.append(gb_p["vis_key"])
        clean_list.append(clean_p)
        w_list.append(w_p)
        clean_counts[item["name"]] = int(np.sum(clean_p))

    imgs_lin = np.stack(imgs_list, axis=0)
    uv_maps = np.stack(uv_list, axis=0)
    normals_g = np.stack(nrm_list, axis=0)
    vdirs_g = np.stack(vd_list, axis=0)
    vis_key = np.stack(vis_key_list, axis=0)
    skin_ok = np.stack(clean_list, axis=0)
    weights = np.stack(w_list, axis=0)
    vis_all = np.stack(
        [
            vis_key,
            np.where(skin_ok, 0.85, 0.0),
            np.where(skin_ok, 0.65, 0.0),
            np.where(skin_ok, 1.0, 0.0),
        ],
        axis=0,
    )
    delight_lights = _build_studio_lights_for_delight(rig_photo)

    delight_prior = np.array([-2.3, -2.5, 0.72, 0.14, 0.48, 0.36], dtype=np.float64)
    if subject_index == 1:
        delight_prior = np.array([-1.15, -2.2, 0.70, 0.08, 0.48, 0.38], dtype=np.float64)
    delight_res = fit_skin_material_field(
        imgs_lin,
        uv_maps,
        normals_g,
        vdirs_g,
        delight_lights,
        weights=weights,
        visibility=vis_all,
        field_dim=DEFAULT_FIELD_DIM,
        field_box=DEFAULT_FIELD_BOX,
        prior_mean=delight_prior,
        prior_weights=np.array([1.5e-3, 1.5e-3, 8e-2, 4e-2, 2e-2, 3e-2], dtype=np.float64),
        smooth_weights=np.array([1.4e-2, 1.4e-2, 2.5e-1, 1.2e-1, 6e-2, 8e-2], dtype=np.float64),
        lo=np.array([-5.5, -5.0, 0.25, 0.00, 0.12, 0.16], dtype=np.float64),
        hi=np.array([-0.2, -0.3, 0.98, 1.10, 0.88, 0.72], dtype=np.float64),
        max_iters=8,
    )
    print(
        f"  Delight loss {delight_res.initial_loss:.4f} -> {delight_res.final_loss:.4f} "
        f"({delight_res.iterations} iters, clean_px={clean_counts})"
    )

    # Convert channels 0..3 to Nobody-style bounded relative delta field (`field_is_delta=True`).
    conf = delight_res.confidence.astype(np.float64)
    conf_pos = conf > max(float(np.percentile(conf[conf > 0], 35.0)) if np.any(conf > 0) else 0.0, 1e-6)
    f_raw = delight_res.field.astype(np.float64)
    delta_field = np.zeros_like(f_raw, dtype=np.float64)
    delta_lo = np.array([-0.55, -0.55, -0.18, -0.12, 0.12, 0.16], dtype=np.float64)
    delta_hi = np.array([+0.55, +0.55, +0.18, +0.20, 0.88, 0.72], dtype=np.float64)
    km_scale = np.array([0.58, 0.55, 0.60, 0.50], dtype=np.float64)
    ref_medians = []
    for c in range(4):
        med_c = float(np.median(f_raw[..., c][conf_pos])) if np.any(conf_pos) else float(delight_prior[c])
        ref_medians.append(med_c)
        conf_w = np.clip(
            conf / max(float(np.percentile(conf[conf > 0], 25.0)) if np.any(conf > 0) else 1.0, 1e-6),
            0.0,
            1.0,
        )
        d_c = (f_raw[..., c] - med_c) * km_scale[c] * conf_w
        d_c = gaussian_filter(d_c, sigma=1.1)
        delta_field[..., c] = np.clip(d_c, delta_lo[c], delta_hi[c])
    delta_field[..., 4] = np.clip(gaussian_filter(f_raw[..., 4], sigma=0.8), delta_lo[4], delta_hi[4])
    delta_field[..., 5] = np.clip(gaussian_filter(f_raw[..., 5], sigma=0.8), delta_lo[5], delta_hi[5])
    delta_field_f32 = delta_field.astype(np.float32)

    # Sealed held-out delighted photo RMS using ONLY median training exposure/white-balance (zero leakage!).
    x0, y0, bw, bh = DEFAULT_FIELD_BOX
    obs_train_mask = np.array([clean_counts[item["name"]] > 0 for item in accepted_photo_train], dtype=bool)
    if np.any(obs_train_mask):
        med_exp = float(np.median(delight_res.exposures.astype(np.float64)[obs_train_mask]))
        med_wb = np.median(delight_res.white_balance.astype(np.float64)[obs_train_mask], axis=0)
    else:
        med_exp = float(np.median(delight_res.exposures.astype(np.float64)))
        med_wb = np.median(delight_res.white_balance.astype(np.float64), axis=0)
    scale_held = med_exp * med_wb

    def _sample_field_bilinear(field_arr: np.ndarray, uv_s: np.ndarray) -> np.ndarray:
        px = np.clip(((uv_s[:, 0] - x0) / bw) * (DEFAULT_FIELD_DIM - 1), 0.0, DEFAULT_FIELD_DIM - 1.0)
        py = np.clip(((uv_s[:, 1] - y0) / bh) * (DEFAULT_FIELD_DIM - 1), 0.0, DEFAULT_FIELD_DIM - 1.0)
        ix0 = np.floor(px).astype(np.int32)
        iy0 = np.floor(py).astype(np.int32)
        ix1 = np.minimum(ix0 + 1, DEFAULT_FIELD_DIM - 1)
        iy1 = np.minimum(iy0 + 1, DEFAULT_FIELD_DIM - 1)
        fx = (px - ix0)[:, None]
        fy = (py - iy0)[:, None]
        return (
            (1.0 - fy) * ((1.0 - fx) * field_arr[iy0, ix0] + fx * field_arr[iy0, ix1])
            + fy * ((1.0 - fx) * field_arr[iy1, ix0] + fx * field_arr[iy1, ix1])
        )

    held_photo_rms_prior: Dict[str, Optional[float]] = {}
    held_photo_rms_fitted: Dict[str, Optional[float]] = {}
    held_photo_clean_px: Dict[str, int] = {}
    for item in photo_held_items:
        cam_h = item["camera"].resized(delight_size)
        img_h = _resize_img(item["aligned_lin"], delight_size)
        fg_h = _resize_mask(item["aligned_mask"], delight_size)
        gb_h = _rasterize_gbuffer_attrs(
            clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
            bundle.tri_tissues, bundle.tri_corner_uvs, cam_h, rig_photo,
        )
        clean_h, _nd_h, _ml_h = _build_clean_skin_and_relief_masks(
            gb_h["pos_map"], gb_h["normal_map"], gb_h["vis_key"], gb_h["skin_mask"],
            fg_h, img_h @ luma_w, key_dir_photo, bundle.eye_globes, mask_beard=mask_beard,
        )
        ys, xs = np.nonzero(clean_h)
        held_photo_clean_px[item["name"]] = int(len(xs))
        if len(xs) == 0:
            held_photo_rms_prior[item["name"]] = None
            held_photo_rms_fitted[item["name"]] = None
            continue
        uv_h = gb_h["uv_map"][ys, xs]
        nrm_h = gb_h["normal_map"][ys, xs]
        vd_h = gb_h["view_dir_map"][ys, xs]
        vis_h = np.stack(
            [
                gb_h["vis_key"][ys, xs],
                np.full(len(xs), 0.85, dtype=np.float64),
                np.full(len(xs), 0.65, dtype=np.float64),
                np.ones(len(xs), dtype=np.float64),
            ],
            axis=0,
        )
        obs_h = img_h[ys, xs]
        mat_fit = _sample_field_bilinear(f_raw, uv_h)
        mat_pri = np.broadcast_to(delight_prior[None, :], (len(xs), 6)).copy()
        pred_fit, _ = predict_skin_radiance(mat_fit, nrm_h, vd_h, delight_lights, visibility=vis_h)
        pred_pri, _ = predict_skin_radiance(mat_pri, nrm_h, vd_h, delight_lights, visibility=vis_h)
        pred_fit *= scale_held[None, :]
        pred_pri *= scale_held[None, :]
        held_photo_rms_fitted[item["name"]] = float(np.sqrt(np.mean((pred_fit - obs_h) ** 2)))
        held_photo_rms_prior[item["name"]] = float(np.sqrt(np.mean((pred_pri - obs_h) ** 2)))

    def _mean_opt(d: Mapping[str, Optional[float]]) -> Optional[float]:
        vals = [v for v in d.values() if v is not None]
        return float(np.mean(vals)) if vals else None

    print(
        f"  Held-out delighted photo RMS prior={held_photo_rms_prior} -> fitted={held_photo_rms_fitted} "
        f"(clean_px={held_photo_clean_px})"
    )

    # (d) 1024x1024 relief & pigment mark extraction (accepted training views ONLY!).
    print(f"[{hero_id}-distill-3x3] (d) Extracting relief creases & pigment marks on {atlas_dim}x{atlas_dim} UV atlas ...")
    h_uv_hp, h_valid, reg_grid = _project_vertex_heights_to_uv(bundle, clay_res.h_mm, atlas_dim=atlas_dim)

    clay_hp_num = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    clay_w_tot = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    for item in accepted_clay_train:
        gb_c = _rasterize_gbuffer_attrs(
            clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
            bundle.tri_tissues, bundle.tri_corner_uvs, item["camera"].resized(delight_size), rig_clay,
        )
        c_small = _resize_img(item["clay_norm"][..., None], delight_size)[..., 0]
        rel_ok = _build_clay_relief_mask(gb_c["pos_map"], gb_c["skin_mask"], bundle.eye_globes)
        m_small = _resize_mask(item["anchor_mask"] & item["aligned_mask"], delight_size) & rel_ok & (c_small > 0.02)
        c_fill = _inpaint_grid_masked(c_small, m_small, sigma=2.0)
        c_hp = np.where(m_small, (c_fill - gaussian_filter(c_fill, sigma=3.5)) * 1.45, 0.0)
        ys, xs = np.nonzero(m_small)
        if len(xs) == 0:
            continue
        align_w = float(item["report"]["alignment_weight"])
        uv_s = gb_c["uv_map"][ys, xs]
        val_s = c_hp[ys, xs]
        w_s = align_w * np.clip(
            gb_c["vis_key"][ys, xs] * np.sum(gb_c["normal_map"][ys, xs] * gb_c["view_dir_map"][ys, xs], axis=-1),
            0.05,
            1.0,
        )
        g_val, g_w = _splat_to_uv_grid(uv_s, val_s, w_s, atlas_dim)
        clay_hp_num += g_val * g_w
        clay_w_tot += g_w

    clay_uv_hp = np.where(clay_w_tot > 1e-9, clay_hp_num / np.maximum(clay_w_tot, 1e-9), 0.0)
    relief_valid = (clay_w_tot > 0.0) | h_valid
    relief_res_mm = np.where(relief_valid, 0.50 * h_uv_hp + clay_uv_hp, 0.0)

    pig_m_num = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    pig_b_num = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    pig_w_tot = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    for v_idx in range(len(accepted_photo_train)):
        ok = skin_ok[v_idx]
        ys, xs = np.nonzero(ok)
        if len(xs) == 0:
            continue
        uv_s = uv_maps[v_idx, ys, xs]
        mat_s = _sample_field_bilinear(f_raw, uv_s)
        vis_s = vis_all[:, v_idx, ys, xs]
        pred_s, jac_s = predict_skin_radiance(
            mat_s, normals_g[v_idx, ys, xs], vdirs_g[v_idx, ys, xs], delight_lights, visibility=vis_s
        )
        scale_v = float(delight_res.exposures[v_idx]) * delight_res.white_balance[v_idx].astype(np.float64)
        pred_s *= scale_v[None, :]
        diff_rgb = imgs_lin[v_idx, ys, xs] - pred_s
        J2 = jac_s[..., :2] * scale_v[None, :, None]
        a00 = np.sum(J2[:, :, 0] ** 2, axis=1) + 0.06
        a01 = np.sum(J2[:, :, 0] * J2[:, :, 1], axis=1)
        a11 = np.sum(J2[:, :, 1] ** 2, axis=1) + 0.06
        r0 = np.sum(J2[:, :, 0] * diff_rgb, axis=1)
        r1 = np.sum(J2[:, :, 1] * diff_rgb, axis=1)
        det = np.maximum(a00 * a11 - a01 * a01, 1e-8)
        d_mel = np.clip(0.55 * (a11 * r0 - a01 * r1) / det, -0.55, 0.55)
        d_bld = np.clip(0.55 * (-a01 * r0 + a00 * r1) / det, -0.55, 0.55)
        w_s = weights[v_idx, ys, xs]
        gm, gw = _splat_to_uv_grid(uv_s, d_mel, w_s, atlas_dim)
        gb, _ = _splat_to_uv_grid(uv_s, d_bld, w_s, atlas_dim)
        pig_m_num += gm * gw
        pig_b_num += gb * gw
        pig_w_tot += gw

    pig_valid = pig_w_tot > 0.0
    pig_mel = np.where(pig_valid, pig_m_num / np.maximum(pig_w_tot, 1e-9), 0.0)
    pig_bld = np.where(pig_valid, pig_b_num / np.maximum(pig_w_tot, 1e-9), 0.0)
    pig_mel_hp = np.where(pig_valid, pig_mel - gaussian_filter(_inpaint_grid_masked(pig_mel, pig_valid, 2.0), sigma=4.0), 0.0)
    pig_bld_hp = np.where(pig_valid, pig_bld - gaussian_filter(_inpaint_grid_masked(pig_bld, pig_valid, 2.0), sigma=4.0), 0.0)

    relief_marks = extract_relief_marks(
        relief_res_mm,
        valid_mask=relief_valid,
        region_map=reg_grid,
        chart_mm=DEFAULT_CHART_MM,
        max_marks=MAX_RELIEF_MARKS,
        view_support_weight=np.maximum(clay_w_tot, 0.1 * relief_valid.astype(np.float64)),
        min_gain_per_byte=1e-7,
        nms_radius_px=2,
    )
    pigment_marks = extract_pigment_marks(
        pig_mel_hp,
        pig_bld_hp,
        valid_mask=pig_valid,
        region_map=reg_grid,
        chart_mm=DEFAULT_CHART_MM,
        max_marks=MAX_PIGMENT_MARKS,
        view_support_weight=pig_w_tot,
        min_gain_per_byte=1e-7,
        nms_radius_px=2,
    )
    print(
        f"  Extracted marks: relief={relief_marks.count}/{MAX_RELIEF_MARKS}, "
        f"pigment={pigment_marks.count}/{MAX_PIGMENT_MARKS}"
    )

    # (e) Pack verified LPSKPP01 container (<= 506,000 B, delta mode) + region-shuffled control.
    print(f"[{hero_id}-distill-3x3] (e) Packing verified LPSKPP01 archive (delta mode) & region-shuffled control ...")
    real_blob, real_dec = _build_lpskpp_from_fit(
        bundle, clay_res, delta_field_f32, delta_lo, delta_hi,
        relief_marks, pigment_marks, seed=0,
    )
    real_path = out_dir / f"{hero_id}_photoskin.bin"
    real_path.write_bytes(real_blob)

    shuf_relief = region_shuffle_marks(relief_marks, seed=shuffle_seed, patch_size_mm=20.0, chart_mm=DEFAULT_CHART_MM)
    shuf_pigment = region_shuffle_marks(pigment_marks, seed=shuffle_seed + 1, patch_size_mm=20.0, chart_mm=DEFAULT_CHART_MM)
    shuf_field = region_shuffle_field(delta_field_f32, seed=shuffle_seed + 2, patch_cells=8)
    shuf_blob, shuf_dec = _build_lpskpp_from_fit(
        bundle, clay_res, shuf_field, delta_lo, delta_hi,
        shuf_relief, shuf_pigment, seed=shuffle_seed,
    )
    shuf_path = out_dir / f"{hero_id}_photoskin_shuffled.bin"
    shuf_path.write_bytes(shuf_blob)

    r_real = unpack_marks(real_dec.relief_marks, real_dec.relief_count)
    r_shuf = unpack_marks(shuf_dec.relief_marks, shuf_dec.relief_count)
    p_real = unpack_marks(real_dec.pigment_marks, real_dec.pigment_count)
    p_shuf = unpack_marks(shuf_dec.pigment_marks, shuf_dec.pigment_count)
    assert real_dec.relief_count == shuf_dec.relief_count
    assert real_dec.pigment_count == shuf_dec.pigment_count
    assert np.array_equal(r_real["g0_6"], r_shuf["g0_6"]) and np.array_equal(r_real["size4"], r_shuf["size4"])
    assert np.array_equal(p_real["g0_6"], p_shuf["g0_6"]) and np.array_equal(p_real["size4"], p_shuf["size4"])

    wall_s = time.time() - t0
    stats: Dict[str, Any] = {
        "hero_id": hero_id,
        "subject_index": int(subject_index),
        "mode": "3x3_9view",
        "elapsed_s": round(wall_s, 2),
        "asset_root": str(asset_root),
        "inputs_3x3": {
            "clay_3x3": str(clay_3x3_path),
            "photo_3x3": str(photo_3x3_path),
            "grid_views": [t["name"] for t in clay_tiles_all],
            "train_views": [t["name"] for t in clay_train_raw],
            "held_out_views": [t["name"] for t in clay_held_raw],
            "used_clay_train_views": [t["name"] for t in accepted_clay_train],
            "used_photo_train_views": [t["name"] for t in accepted_photo_train],
            "rejected_clay_views": [r["pair"] for r in clay_align_reports if r["rejected"] and not r["held_out"]],
            "rejected_photo_views": [r["pair"] for r in photo_align_reports if r["rejected"] and not r["held_out"]],
            "downweighted_clay_views": [r["pair"] for r in clay_align_reports if r["downweighted"] and not r["held_out"]],
            "downweighted_photo_views": [r["pair"] for r in photo_align_reports if r["downweighted"] and not r["held_out"]],
        },
        "outputs": {
            f"{hero_id}_photoskin_bin": str(real_path),
            f"{hero_id}_photoskin_bytes": len(real_blob),
            f"{hero_id}_photoskin_sha256": hashlib.sha256(real_blob).hexdigest(),
            f"{hero_id}_photoskin_shuffled_bin": str(shuf_path),
            f"{hero_id}_photoskin_shuffled_bytes": len(shuf_blob),
            f"{hero_id}_photoskin_shuffled_sha256": hashlib.sha256(shuf_blob).hexdigest(),
            "within_506000_cap": len(real_blob) <= MAX_CONTAINER_BYTES and len(shuf_blob) <= MAX_CONTAINER_BYTES,
        },
        "mesh": {
            "n_cage": bundle.mesh.n_cage,
            "n_ref": bundle.mesh.n_ref,
            "n_tris": int(len(bundle.mesh.refined_triangles)),
            "subdivision_fit_err_mm": bundle.subdivision_fit_err_mm,
        },
        "alignment": clay_align_reports + photo_align_reports,
        "held_out_validation": {
            "views": [t["name"] for t in clay_held_raw],
            "sealed_during_fit": True,
            "clay_tone_source": "median_train_gain_and_bias",
            "photo_exposure_source": "median_train_exposure_and_wb",
            "clay_rms_before": {**held_clay_rms_before, "mean": _mean_opt(held_clay_rms_before)},
            "clay_rms_after": {**held_clay_rms_after, "mean": _mean_opt(held_clay_rms_after)},
            "delighted_photo_rms_prior": {**held_photo_rms_prior, "mean": _mean_opt(held_photo_rms_prior)},
            "delighted_photo_rms_fitted": {**held_photo_rms_fitted, "mean": _mean_opt(held_photo_rms_fitted)},
            "delighted_photo_clean_pixels": held_photo_clean_px,
        },
        "shape_from_clay": {
            "light_anchor_mm": list(DEFAULT_LIGHT_ANCHOR_MM),
            "clay_rig_id": 1,
            "clay_model": "hh2_matte_key_only_two_zone_softbox_raking",
            "max_sparse_local": 0,
            "h_mm_laplacian_smoothing": h_smooth_stats,
            "initial_tone_match": tone_matches,
            "clay_rms_before": init_clay_rms,
            "clay_rms_after": final_clay_rms,
            "flipped_triangles": int(clay_res.flipped_triangles),
            "min_area_ratio": float(clay_res.min_area_ratio),
            "min_eye_clearance_mm": float(clay_res.min_eye_clearance_mm),
            "min_nostril_opening_mm": float(clay_res.min_nostril_opening_mm),
            "section_stats": clay_res.section_stats.to_dict(),
            "region_displacement_mm": reg_disp,
        },
        "delight": {
            "field_mode": "delta",
            "field_is_delta": True,
            "field_shape": list(delta_field_f32.shape),
            "field_box": list(DEFAULT_FIELD_BOX),
            "field_lo": [float(v) for v in delta_lo],
            "field_hi": [float(v) for v in delta_hi],
            "exposed_medians_bl": [float(v) for v in ref_medians],
            "clean_skin_pixels": clean_counts,
            "initial_loss": float(delight_res.initial_loss),
            "final_loss": float(delight_res.final_loss),
            "iterations": int(delight_res.iterations),
            "exposures": [float(v) for v in delight_res.exposures],
        },
        "marks": {
            "atlas_dim": int(atlas_dim),
            "relief_count": int(relief_marks.count),
            "relief_max": MAX_RELIEF_MARKS,
            "relief_bytes": len(real_dec.relief_marks),
            "pigment_count": int(pigment_marks.count),
            "pigment_max": MAX_PIGMENT_MARKS,
            "pigment_bytes": len(real_dec.pigment_marks),
            "shuffle_seed": int(shuffle_seed),
            "shuffle_preserves_counts_widths_gains": True,
        },
    }
    stats_path = out_dir / f"{hero_id}_distill_stats.json"
    stats_path.write_text(json.dumps(stats, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    print(f"\n[{hero_id}-distill-3x3] DONE in {wall_s:.1f}s -> {real_path} ({len(real_blob)} B), {shuf_path} ({len(shuf_blob)} B)")
    print(json.dumps(stats, indent=2))
    return stats


def run_distill(
    *,
    asset_root: Path,
    targets_dir: Path,
    loft_renders_dir: Path,
    out_dir: Path,
    subject_index: int = 0,
    hero_id: str = "s0",
    fit_size: int = 256,
    delight_size: int = 512,
    atlas_dim: int = 512,
    max_iters: int = 8,
    shuffle_seed: int = 20261230,
    use_3x3: bool = False,
    h_smooth_iters: int = 2,
    h_smooth_lam: float = 0.35,
) -> Dict[str, Any]:
    if use_3x3:
        clay_3x3_path = targets_dir / f"{hero_id}_clay_3x3.png"
        photo_3x3_path = targets_dir / f"{hero_id}_photo_3x3.png"
        if clay_3x3_path.is_file() and photo_3x3_path.is_file():
            return run_distill_3x3(
                asset_root=asset_root,
                targets_dir=targets_dir,
                out_dir=out_dir,
                subject_index=subject_index,
                hero_id=hero_id,
                fit_size=fit_size,
                delight_size=delight_size,
                atlas_dim=atlas_dim,
                max_iters=max_iters,
                h_smooth_iters=h_smooth_iters,
                h_smooth_lam=h_smooth_lam,
                shuffle_seed=shuffle_seed,
            )
        print(
            f"[{hero_id}-distill] WARNING: --use-3x3 requested but missing "
            f"{clay_3x3_path.name} and/or {photo_3x3_path.name} in {targets_dir}; falling back to 2-view mode."
        )
    t0 = time.time()
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f"[{hero_id}-distill] Loading real {hero_id} mesh (subject={subject_index}) from {asset_root}/out/expedition_8h_heads/tables ...")
    bundle = load_s0_mesh_bundle(asset_root, subject_index=subject_index)
    print(
        f"[{hero_id}-distill] Loaded {hero_id}: cage={bundle.mesh.n_cage}, ref={bundle.mesh.n_ref}, "
        f"tris={len(bundle.mesh.refined_triangles)}, S_err_p95={bundle.subdivision_fit_err_mm['p95_mm']:.4f} mm"
    )

    # Load all 4 target / Loft pairs.
    loft_front_clay = _load_rgb_srgb01(loft_renders_dir / f"{hero_id}_clay_0.png")
    loft_34_clay = _load_rgb_srgb01(loft_renders_dir / f"{hero_id}_clay_35.png")
    loft_front_photo = _load_rgb_srgb01(loft_renders_dir / f"{hero_id}_front.png")
    loft_34_photo = _load_rgb_srgb01(loft_renders_dir / f"{hero_id}_three_quarter.png")

    tgt_front_clay = _load_rgb_srgb01(targets_dir / f"{hero_id}_front_clay.png")
    tgt_34_clay = _load_rgb_srgb01(targets_dir / f"{hero_id}_34_clay.png")
    tgt_front_photo = _load_rgb_srgb01(targets_dir / f"{hero_id}_front_photo.png")
    tgt_34_photo = _load_rgb_srgb01(targets_dir / f"{hero_id}_34_photo.png")

    # (a) 2D similarity alignment audit against Loft's rendered Stage 0 frames.
    # Use threshold=0.025 on neutral-gray clay so shadow cheek never splits from the gray backdrop.
    print(f"[{hero_id}-distill] (a) Running 4-DOF 2D similarity alignment audit ...")
    fc_rgb, fc_mask, loft_fc_mask, rep_fc = _align_target_to_loft(tgt_front_clay, loft_front_clay, "front_clay", mask_threshold=0.025)
    tc_rgb, tc_mask, loft_tc_mask, rep_tc = _align_target_to_loft(tgt_34_clay, loft_34_clay, "34_clay", mask_threshold=0.025)
    fp_rgb, fp_mask, loft_fp_mask, rep_fp = _align_target_to_loft(tgt_front_photo, loft_front_photo, "front_photo", mask_threshold=0.06)
    tp_rgb, tp_mask, loft_tp_mask, rep_tp = _align_target_to_loft(tgt_34_photo, loft_34_photo, "34_photo", mask_threshold=0.06)
    alignment_reports = [rep_fc, rep_tc, rep_fp, rep_tp]
    for r in alignment_reports:
        print(
            f"  {r['pair']:12s}: IoU {r['iou_before']:.3f}->{r['iou_after']:.3f}, "
            f"anchor med={r['median_anchor_px']:.2f}px p95={r['p95_anchor_px']:.2f}px, "
            f"strict_2px={r['accepted_strict_2px']}, flip={r['chirality_flip']}"
        )

    # Convert clay images to linear luminance.
    luma_w = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)
    fc_lin = _srgb_to_linear(fc_rgb) @ luma_w
    tc_lin = _srgb_to_linear(tc_rgb) @ luma_w
    fp_lin = _srgb_to_linear(fp_rgb)
    tp_lin = _srgb_to_linear(tp_rgb)

    # Exact calibrated studio rigs at (0, 268, 66) mm (HH2_AIM):
    # - Clay shots (`s0_clay_0`, `s0_clay_35`) use `rig = 1` (raking key -75/+22 deg).
    # - Photo shots (`s0_front`, `s0_three_quarter`) use `rig = 0` (HEYKEL key -44/+43 deg).
    rig_clay = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=1)
    rig_photo = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=0)
    lp_matte = ClayLightParams(key_only=True, use_area_key=True, albedo=0.50)

    cam_0_full = build_portrait_camera("front", 0, 0.0, 0.0, target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=1024, height=1024)
    cam_35_full = build_portrait_camera("34_35", 1, 35.0, 0.0, target_mm=DEFAULT_PIVOT_MM, dist_mm=1500.0, width=1024, height=1024)

    # Auto-calibrate exact 3/4 photo camera yaw/elevation to avoid lateral smearing.
    photo_34_cam_full, iou_tp_best = _calibrate_34_photo_camera(bundle, tp_mask, rig_photo)
    print(
        f"[{hero_id}-distill] 3/4 photo calibrated camera: {photo_34_cam_full.name} "
        f"(yaw={photo_34_cam_full.yaw_deg:.1f}, el={photo_34_cam_full.elevation_deg:.1f}, IoU={iou_tp_best:.3f})"
    )

    # (b) Multi-view Shape-from-Clay fit (`photoskin_clay_fit.py`) using exact raking `rig_clay`.
    print(f"[{hero_id}-distill] (b) Fitting Shape-from-Clay (rig=1 raking) at pyramid ({min(128, fit_size)}, {fit_size}, {fit_size}) ...")
    barriers = AnatomicalBarriers(
        eye_globes=bundle.eye_globes,
        nostril_pairs=bundle.nostril_pairs if len(bundle.nostril_pairs) > 0 else None,
    )

    # Normalize each Gemini clay target's global 2-scalar tone `(gain, ambient_lift)` to match
    # Loft raking clay matte so Shape-from-Clay recovers real anatomy instead of a uniform gray offset.
    e_fc, b_fc = _estimate_initial_clay_tone(fc_lin, loft_fc_mask, fc_mask, bundle.mesh, cam_0_full, rig_clay, lp_matte)
    e_tc, b_tc = _estimate_initial_clay_tone(tc_lin, loft_tc_mask, tc_mask, bundle.mesh, cam_35_full, rig_clay, lp_matte)
    fc_norm = np.clip((fc_lin - b_fc) / e_fc, 0.0, 1.0)
    tc_norm = np.clip((tc_lin - b_tc) / e_tc, 0.0, 1.0)

    # Exclude bottom shoulder crop band (bottom 10% where bust cut edge differs slightly) and dark nostril holes.
    def _build_exclude(img_lin: np.ndarray, loft_m: np.ndarray, tgt_m: np.ndarray) -> np.ndarray:
        excl = (~loft_m) | (~tgt_m) | (img_lin < 0.015)
        excl[int(0.88 * img_lin.shape[0]) :, :] = True
        return excl

    # Use intersected foreground mask for clean silhouettes on the Gemini clay busts.
    clay_obs_0 = ClayViewObservation(
        camera=cam_0_full,
        target_clay=fc_norm,
        target_mask=loft_fc_mask & fc_mask,
        exclude_mask=_build_exclude(fc_norm, loft_fc_mask, fc_mask),
    ).resized(fit_size)
    clay_obs_35 = ClayViewObservation(
        camera=cam_35_full,
        target_clay=tc_norm,
        target_mask=loft_tc_mask & tc_mask,
        exclude_mask=_build_exclude(tc_norm, loft_tc_mask, tc_mask),
    ).resized(fit_size)

    # Measure initial clay RMS BEFORE fitting.
    init_clay_rms = {}
    for obs in (clay_obs_0, clay_obs_35):
        rv0 = rasterize_clay_view(bundle.mesh.refined_rest, bundle.mesh.refined_triangles, obs.camera, rig_clay, light_params=lp_matte)
        v0 = binary_erosion(rv0.mask & obs.target_mask, iterations=2)
        if obs.exclude_mask is not None:
            v0 &= ~obs.exclude_mask
        init_clay_rms[obs.camera.name] = float(np.sqrt(np.mean((rv0.image[v0] - obs.target_clay[v0]) ** 2))) if np.any(v0) else 0.0

    # Tuned anatomical weights: smooth macro cage sculpting (`d_cage`) + smooth refined
    # normal relief (`h`), with `max_sparse_local=0` to guarantee ZERO isolated single-vertex
    # spiky facets on clay/lip/alar/neck surfaces while keeping 0 flipped tris and >= 0.14 mm eye clr.
    clay_cfg = ClayFitConfig(
        pyramid_sizes=(min(128, fit_size), fit_size, fit_size),
        max_outer_iters_per_stage=max_iters,
        cg_max_iters=45,
        cg_tol=2.0e-3,
        fit_nuisance_lighting=True,
        use_mvs_term=True,
        max_sparse_local=0,
        allow_adaptive_height_step=True,
        weights_stage0=SolverWeights(
            w_clay=3.2, w_grad=2.0, w_silhouette=0.55, w_landmark=1.0,
            w_laplacian=0.14, w_rigidity=0.07, w_tangent=2.0, w_damping=0.010,
        ),
        weights_stage1=SolverWeights(
            w_clay=3.8, w_grad=2.4, w_silhouette=0.45, w_landmark=0.9,
            w_laplacian=0.06, w_rigidity=0.04, w_tangent=1.6, w_damping=0.006,
        ),
        weights_stage2_height=SolverWeights(
            w_clay=3.2, w_grad=2.2, w_silhouette=0.25, w_landmark=0.8,
            w_laplacian=0.045, w_rigidity=0.025, w_tangent=0.0, w_damping=0.006,
        ),
    )
    clay_res = fit_shape_from_clay(
        bundle.mesh,
        [clay_obs_0, clay_obs_35],
        rig_clay,
        barriers=barriers,
        config=clay_cfg,
        subject_id=subject_index,
        initial_light_params=lp_matte,
    )
    clay_res.section_stats.assert_within_budget()

    # Measure final clay RMS AFTER fitting (on decoded container geometry).
    final_clay_rms = {}
    for idx, obs in enumerate((clay_obs_0, clay_obs_35)):
        lp_f = clay_res.light_params[idx] if idx < len(clay_res.light_params) else lp_matte
        rvf = rasterize_clay_view(clay_res.decoded_vertices_mm, bundle.mesh.refined_triangles, obs.camera, rig_clay, light_params=lp_f)
        vf = binary_erosion(rvf.mask & obs.target_mask, iterations=2)
        if obs.exclude_mask is not None:
            vf &= ~obs.exclude_mask
        final_clay_rms[obs.camera.name] = float(np.sqrt(np.mean((rvf.image[vf] - obs.target_clay[vf]) ** 2))) if np.any(vf) else 0.0

    reg_disp = _region_displacement_stats(bundle, clay_res.decoded_vertices_mm)
    print(
        f"  Clay RMS before={init_clay_rms} -> after={final_clay_rms}, "
        f"flipped={clay_res.flipped_triangles}, min_eye_clr={clay_res.min_eye_clearance_mm:.3f} mm, "
        f"sparse_xyz={clay_res.section_stats.n_sparse}"
    )

    # (c) Multi-view inverse-lighting delighting (`photoskin_delight.py`) with strict socket/brow/beard masking.
    print(f"[{hero_id}-distill] (c) Running masked multi-view inverse-lighting delighting at {delight_size}x{delight_size} ...")
    cam_fp = cam_0_full.resized(delight_size)
    cam_tp = photo_34_cam_full.resized(delight_size)

    def _resize_img(img: np.ndarray, size: int) -> np.ndarray:
        if img.shape[0] == size and img.shape[1] == size:
            return img
        pil = Image.fromarray(np.clip(np.rint(img * 255.0), 0, 255).astype(np.uint8)) if img.dtype == np.uint8 else None
        if pil is not None:
            return np.asarray(pil.resize((size, size), Image.Resampling.BILINEAR), dtype=np.float64) / 255.0
        # Linear float downsample via PIL float or stride/bilinear.
        step = img.shape[0] / float(size)
        if step.is_integer() and step >= 1:
            s = int(step)
            return img.reshape(size, s, size, s, *img.shape[2:]).mean(axis=(1, 3))
        out_ch = []
        for c in range(img.shape[2]):
            arr_c = Image.fromarray(img[..., c].astype(np.float32), mode="F").resize((size, size), Image.Resampling.BILINEAR)
            out_ch.append(np.asarray(arr_c, dtype=np.float64))
        return np.stack(out_ch, axis=-1)

    def _resize_mask(m: np.ndarray, size: int) -> np.ndarray:
        return np.asarray(Image.fromarray((m.astype(np.uint8) * 255)).resize((size, size), Image.Resampling.NEAREST)) >= 128

    imgs_lin = np.stack([_resize_img(fp_lin, delight_size), _resize_img(tp_lin, delight_size)], axis=0)
    gb_fp = _rasterize_gbuffer_attrs(
        clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
        bundle.tri_tissues, bundle.tri_corner_uvs, cam_fp, rig_photo,
    )
    gb_tp = _rasterize_gbuffer_attrs(
        clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
        bundle.tri_tissues, bundle.tri_corner_uvs, cam_tp, rig_photo,
    )
    uv_maps = np.stack([gb_fp["uv_map"], gb_tp["uv_map"]], axis=0)
    normals_g = np.stack([gb_fp["normal_map"], gb_tp["normal_map"]], axis=0)
    vdirs_g = np.stack([gb_fp["view_dir_map"], gb_tp["view_dir_map"]], axis=0)

    # Strict anatomical + photometric clean-skin masks: ZERO weight on eye sockets, brows,
    # mustache/beard stubble, nostrils, lips, hairline, and deep self-shadows so Laplacian
    # smoothness cleanly bridges clean skin tone across sockets & facial hair!
    fg_masks = np.stack([_resize_mask(fp_mask, delight_size), _resize_mask(tp_mask, delight_size)], axis=0)
    vis_key = np.stack([gb_fp["vis_key"], gb_tp["vis_key"]], axis=0)
    img_luma = imgs_lin @ luma_w
    key_dir_photo = rig_photo.lights[0].direction
    mask_beard = subject_index in (0, 1, 3)

    clean_fp, ndotl_fp, med_luma_fp = _build_clean_skin_and_relief_masks(
        gb_fp["pos_map"], gb_fp["normal_map"], gb_fp["vis_key"], gb_fp["skin_mask"],
        fg_masks[0], img_luma[0], key_dir_photo, bundle.eye_globes, mask_beard=mask_beard,
    )
    clean_tp, ndotl_tp, med_luma_tp = _build_clean_skin_and_relief_masks(
        gb_tp["pos_map"], gb_tp["normal_map"], gb_tp["vis_key"], gb_tp["skin_mask"],
        fg_masks[1], img_luma[1], key_dir_photo, bundle.eye_globes, mask_beard=mask_beard,
    )
    # If 3/4 photo alignment has larger residual, keep it strictly on lateral cheek/temple/jaw
    # (|x| > 36 mm) so crisp front_photo (IoU=0.981) owns the central face with zero smearing!
    if iou_tp_best < 0.92:
        clean_tp &= (np.abs(gb_tp["pos_map"][..., 0]) > 36.0)
    skin_ok = np.stack([clean_fp, clean_tp], axis=0)
    ndotl_all = np.stack([ndotl_fp, ndotl_tp], axis=0)
    weights = np.where(skin_ok, np.clip(vis_key * np.clip(ndotl_all, 0.0, 1.0), 0.10, 1.0), 0.0)
    if iou_tp_best < 0.92:
        weights[1] *= 0.45
    print(
        f"  Clean skin pixels: front={int(np.sum(clean_fp))} (med_luma={med_luma_fp:.3f}), "
        f"34={int(np.sum(clean_tp))} (med_luma={med_luma_tp:.3f})"
    )

    # Build (L=4, V, H, W) visibility array (key shadowed, fill/rim/ambient softly visible).
    vis_all = np.stack(
        [
            vis_key,
            np.where(skin_ok, 0.85, 0.0),
            np.where(skin_ok, 0.65, 0.0),
            np.where(skin_ok, 1.0, 0.0),
        ],
        axis=0,
    )
    delight_lights = _build_studio_lights_for_delight(rig_photo)

    # Fit smooth chromophores in Beer-Lambert delighter space, then convert to Nobody-style
    # bounded relative DELTA field centered on exposed cheek/forehead median!
    delight_prior = np.array([-2.3, -2.5, 0.72, 0.14, 0.48, 0.36], dtype=np.float64)
    if subject_index == 1:
        delight_prior = np.array([-1.15, -2.2, 0.70, 0.08, 0.48, 0.38], dtype=np.float64)
    delight_res = fit_skin_material_field(
        imgs_lin,
        uv_maps,
        normals_g,
        vdirs_g,
        delight_lights,
        weights=weights,
        visibility=vis_all,
        field_dim=DEFAULT_FIELD_DIM,
        field_box=DEFAULT_FIELD_BOX,
        prior_mean=delight_prior,
        prior_weights=np.array([1.5e-3, 1.5e-3, 8e-2, 4e-2, 2e-2, 3e-2], dtype=np.float64),
        smooth_weights=np.array([1.4e-2, 1.4e-2, 2.5e-1, 1.2e-1, 6e-2, 8e-2], dtype=np.float64),
        lo=np.array([-5.5, -5.0, 0.25, 0.00, 0.12, 0.16], dtype=np.float64),
        hi=np.array([-0.2, -0.3, 0.98, 1.10, 0.88, 0.72], dtype=np.float64),
        max_iters=8,
    )
    print(
        f"  Delight loss {delight_res.initial_loss:.4f} -> {delight_res.final_loss:.4f} "
        f"({delight_res.iterations} iters, field={delight_res.field.shape})"
    )

    # Convert channels 0..3 (log_mel, log_blood, oxy, bili) to Nobody-style bounded relative DELTAS
    # centered at the exposed-skin median so Loft's Kubelka-Munk baseline stays physically exact
    # (zero sunburn, zero black-eye bruises!). Keep channels 4..5 (oil, roughness) physical.
    conf = delight_res.confidence.astype(np.float64)
    conf_pos = conf > max(float(np.percentile(conf[conf > 0], 35.0)) if np.any(conf > 0) else 0.0, 1e-6)
    f_raw = delight_res.field.astype(np.float64)
    delta_field = np.zeros_like(f_raw, dtype=np.float64)
    delta_lo = np.array([-0.55, -0.55, -0.18, -0.12, 0.12, 0.16], dtype=np.float64)
    delta_hi = np.array([+0.55, +0.55, +0.18, +0.20, 0.88, 0.72], dtype=np.float64)
    # Conservative KM-to-BL scale factor (0.58) keeps biological cheek flush & temple tanning crisp
    # without pushing skin into artificial saturation.
    km_scale = np.array([0.58, 0.55, 0.60, 0.50], dtype=np.float64)
    ref_medians = []
    for c in range(4):
        med_c = float(np.median(f_raw[..., c][conf_pos])) if np.any(conf_pos) else float(delight_prior[c])
        ref_medians.append(med_c)
        # Smooth attenuation toward 0 in unobserved UV margins.
        conf_w = np.clip(conf / max(float(np.percentile(conf[conf > 0], 25.0)) if np.any(conf > 0) else 1.0, 1e-6), 0.0, 1.0)
        d_c = (f_raw[..., c] - med_c) * km_scale[c] * conf_w
        # Extra gentle Gaussian smooth on low-confidence bridged sockets/beard to guarantee zero halos.
        d_c = gaussian_filter(d_c, sigma=1.1)
        delta_field[..., c] = np.clip(d_c, delta_lo[c], delta_hi[c])
    delta_field[..., 4] = np.clip(gaussian_filter(f_raw[..., 4], sigma=0.8), delta_lo[4], delta_hi[4])
    delta_field[..., 5] = np.clip(gaussian_filter(f_raw[..., 5], sigma=0.8), delta_lo[5], delta_hi[5])
    delta_field_f32 = delta_field.astype(np.float32)
    print(
        f"  Delta field medians={np.round(ref_medians, 3).tolist()}, "
        f"d_mel=[{delta_field[...,0].min():.3f},{delta_field[...,0].max():.3f}], "
        f"d_bld=[{delta_field[...,1].min():.3f},{delta_field[...,1].max():.3f}]"
    )

    # (d) Multiscale residual extraction (`extract_relief_marks` & `extract_pigment_marks`).
    print(f"[{hero_id}-distill] (d) Extracting relief creases & pigment marks on {atlas_dim}x{atlas_dim} UV atlas ...")
    # 1. Relief residual: combine fitted geometric h_mm + high-pass bald Gemini clay micro-relief in UV space.
    h_uv_hp, h_valid, reg_grid = _project_vertex_heights_to_uv(bundle, clay_res.h_mm, atlas_dim=atlas_dim)

    # Project high-pass Gemini clay luminance (contains real forehead folds, crow's feet, lower-lid microfolds, pores!)
    gb_fc = _rasterize_gbuffer_attrs(
        clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
        bundle.tri_tissues, bundle.tri_corner_uvs, cam_0_full.resized(delight_size), rig_clay,
    )
    gb_tc = _rasterize_gbuffer_attrs(
        clay_res.decoded_vertices_mm, clay_res.decoded_normals, bundle.mesh.refined_triangles,
        bundle.tri_tissues, bundle.tri_corner_uvs, cam_35_full.resized(delight_size), rig_clay,
    )
    clay_hp_uv_list: List[np.ndarray] = []
    clay_hp_w_list: List[np.ndarray] = []
    for clay_full, m_full, gb_c in (
        (fc_norm, loft_fc_mask & fc_mask, gb_fc),
        (tc_norm, loft_tc_mask & tc_mask, gb_tc),
    ):
        c_small = _resize_img(clay_full[..., None], delight_size)[..., 0]
        rel_ok = _build_clay_relief_mask(gb_c["pos_map"], gb_c["skin_mask"], bundle.eye_globes)
        m_small = _resize_mask(m_full, delight_size) & rel_ok & (c_small > 0.02)
        c_fill = _inpaint_grid_masked(c_small, m_small, sigma=2.0)
        # Local luminance detail converted to conservative mm relief proxy.
        c_hp = np.where(m_small, (c_fill - gaussian_filter(c_fill, sigma=3.5)) * 1.45, 0.0)
        ys, xs = np.nonzero(m_small)
        uv_s = gb_c["uv_map"][ys, xs]
        val_s = c_hp[ys, xs]
        w_s = np.clip(gb_c["vis_key"][ys, xs] * np.sum(gb_c["normal_map"][ys, xs] * gb_c["view_dir_map"][ys, xs], axis=-1), 0.05, 1.0)
        g_val, g_w = _splat_to_uv_grid(uv_s, val_s, w_s, atlas_dim)
        clay_hp_uv_list.append(g_val * g_w)
        clay_hp_w_list.append(g_w)

    clay_w_tot = clay_hp_w_list[0] + clay_hp_w_list[1]
    clay_uv_hp = np.where(clay_w_tot > 1e-9, (clay_hp_uv_list[0] + clay_hp_uv_list[1]) / np.maximum(clay_w_tot, 1e-9), 0.0)
    relief_valid = (clay_w_tot > 0.0) | h_valid
    relief_res_mm = np.where(relief_valid, 0.50 * h_uv_hp + clay_uv_hp, 0.0)

    # 2. Pigment residuals (log_mel, log_blood): project CLEAN photo minus smooth delighted radiance via Beer-Lambert Jacobian.
    x0, y0, bw, bh = DEFAULT_FIELD_BOX
    pig_m_num = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    pig_b_num = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)
    pig_w_tot = np.zeros((atlas_dim, atlas_dim), dtype=np.float64)

    for v_idx in range(2):
        ok = skin_ok[v_idx]
        ys, xs = np.nonzero(ok)
        if len(xs) == 0:
            continue
        uv_s = uv_maps[v_idx, ys, xs]
        px = np.clip(((uv_s[:, 0] - x0) / bw) * (DEFAULT_FIELD_DIM - 1), 0.0, DEFAULT_FIELD_DIM - 1.0)
        py = np.clip(((uv_s[:, 1] - y0) / bh) * (DEFAULT_FIELD_DIM - 1), 0.0, DEFAULT_FIELD_DIM - 1.0)
        ix0 = np.floor(px).astype(np.int32)
        iy0 = np.floor(py).astype(np.int32)
        ix1 = np.minimum(ix0 + 1, DEFAULT_FIELD_DIM - 1)
        iy1 = np.minimum(iy0 + 1, DEFAULT_FIELD_DIM - 1)
        fx = (px - ix0)[:, None]
        fy = (py - iy0)[:, None]
        f_g = delight_res.field.astype(np.float64)
        mat_s = (
            (1.0 - fy) * ((1.0 - fx) * f_g[iy0, ix0] + fx * f_g[iy0, ix1])
            + fy * ((1.0 - fx) * f_g[iy1, ix0] + fx * f_g[iy1, ix1])
        )
        vis_s = vis_all[:, v_idx, ys, xs]
        pred_s, jac_s = predict_skin_radiance(
            mat_s, normals_g[v_idx, ys, xs], vdirs_g[v_idx, ys, xs], delight_lights, visibility=vis_s
        )
        scale_v = float(delight_res.exposures[v_idx]) * delight_res.white_balance[v_idx].astype(np.float64)
        pred_s *= scale_v[None, :]
        # Residual RGB relative to smooth delighted model (conservative KM-scaled residuals).
        diff_rgb = imgs_lin[v_idx, ys, xs] - pred_s
        J2 = jac_s[..., :2] * scale_v[None, :, None]  # (K, 3, 2)
        a00 = np.sum(J2[:, :, 0] ** 2, axis=1) + 0.06
        a01 = np.sum(J2[:, :, 0] * J2[:, :, 1], axis=1)
        a11 = np.sum(J2[:, :, 1] ** 2, axis=1) + 0.06
        r0 = np.sum(J2[:, :, 0] * diff_rgb, axis=1)
        r1 = np.sum(J2[:, :, 1] * diff_rgb, axis=1)
        det = np.maximum(a00 * a11 - a01 * a01, 1e-8)
        d_mel = np.clip(0.55 * (a11 * r0 - a01 * r1) / det, -0.55, 0.55)
        d_bld = np.clip(0.55 * (-a01 * r0 + a00 * r1) / det, -0.55, 0.55)
        w_s = weights[v_idx, ys, xs]
        gm, gw = _splat_to_uv_grid(uv_s, d_mel, w_s, atlas_dim)
        gb, _ = _splat_to_uv_grid(uv_s, d_bld, w_s, atlas_dim)
        pig_m_num += gm * gw
        pig_b_num += gb * gw
        pig_w_tot += gw

    pig_valid = pig_w_tot > 0.0
    pig_mel = np.where(pig_valid, pig_m_num / np.maximum(pig_w_tot, 1e-9), 0.0)
    pig_bld = np.where(pig_valid, pig_b_num / np.maximum(pig_w_tot, 1e-9), 0.0)
    # High-pass isolate spots/freckles/capillaries from low-frequency chromophore field.
    pig_mel_hp = np.where(pig_valid, pig_mel - gaussian_filter(_inpaint_grid_masked(pig_mel, pig_valid, 2.0), sigma=4.0), 0.0)
    pig_bld_hp = np.where(pig_valid, pig_bld - gaussian_filter(_inpaint_grid_masked(pig_bld, pig_valid, 2.0), sigma=4.0), 0.0)

    # Use high-resolution 1024x1024 atlas extraction & conservative threshold so crisp
    # forehead creases, crow's feet, lower-lid folds, freckles & capillaries fill the
    # 12k relief / 17k pigment vector budget cleanly within the exact 506,000 B archive.
    relief_marks = extract_relief_marks(
        relief_res_mm,
        valid_mask=relief_valid,
        region_map=reg_grid,
        chart_mm=DEFAULT_CHART_MM,
        max_marks=MAX_RELIEF_MARKS,
        view_support_weight=np.maximum(clay_w_tot, 0.1 * relief_valid.astype(np.float64)),
        min_gain_per_byte=1e-7,
        nms_radius_px=2,
    )
    pigment_marks = extract_pigment_marks(
        pig_mel_hp,
        pig_bld_hp,
        valid_mask=pig_valid,
        region_map=reg_grid,
        chart_mm=DEFAULT_CHART_MM,
        max_marks=MAX_PIGMENT_MARKS,
        view_support_weight=pig_w_tot,
        min_gain_per_byte=1e-7,
        nms_radius_px=2,
    )
    print(
        f"  Extracted marks: relief={relief_marks.count}/{MAX_RELIEF_MARKS}, "
        f"pigment={pigment_marks.count}/{MAX_PIGMENT_MARKS}"
    )

    # (e) Pack verified LPSKPP01 container (in bounded relative DELTA mode!) + region-shuffled control.
    print(f"[{hero_id}-distill] (e) Packing verified LPSKPP01 archive (delta mode) & region-shuffled control ...")
    real_blob, real_dec = _build_lpskpp_from_fit(
        bundle, clay_res, delta_field_f32, delta_lo, delta_hi,
        relief_marks, pigment_marks, seed=0,
    )
    real_path = out_dir / f"{hero_id}_photoskin.bin"
    real_path.write_bytes(real_blob)

    shuf_relief = region_shuffle_marks(relief_marks, seed=shuffle_seed, patch_size_mm=20.0, chart_mm=DEFAULT_CHART_MM)
    shuf_pigment = region_shuffle_marks(pigment_marks, seed=shuffle_seed + 1, patch_size_mm=20.0, chart_mm=DEFAULT_CHART_MM)
    shuf_field = region_shuffle_field(delta_field_f32, seed=shuffle_seed + 2, patch_cells=8)
    shuf_blob, shuf_dec = _build_lpskpp_from_fit(
        bundle, clay_res, shuf_field, delta_lo, delta_hi,
        shuf_relief, shuf_pigment, seed=shuffle_seed,
    )
    shuf_path = out_dir / f"{hero_id}_photoskin_shuffled.bin"
    shuf_path.write_bytes(shuf_blob)

    # Sanity-check shuffle preserved exact counts & gain/size code distributions!
    r_real = unpack_marks(real_dec.relief_marks, real_dec.relief_count)
    r_shuf = unpack_marks(shuf_dec.relief_marks, shuf_dec.relief_count)
    p_real = unpack_marks(real_dec.pigment_marks, real_dec.pigment_count)
    p_shuf = unpack_marks(shuf_dec.pigment_marks, shuf_dec.pigment_count)
    assert real_dec.relief_count == shuf_dec.relief_count
    assert real_dec.pigment_count == shuf_dec.pigment_count
    assert np.array_equal(r_real["g0_6"], r_shuf["g0_6"]) and np.array_equal(r_real["size4"], r_shuf["size4"])
    assert np.array_equal(p_real["g0_6"], p_shuf["g0_6"]) and np.array_equal(p_real["size4"], p_shuf["size4"])

    wall_s = time.time() - t0
    stats: Dict[str, Any] = {
        "hero_id": hero_id,
        "subject_index": int(subject_index),
        "elapsed_s": round(wall_s, 2),
        "asset_root": str(asset_root),
        "outputs": {
            f"{hero_id}_photoskin_bin": str(real_path),
            f"{hero_id}_photoskin_bytes": len(real_blob),
            f"{hero_id}_photoskin_sha256": hashlib.sha256(real_blob).hexdigest(),
            f"{hero_id}_photoskin_shuffled_bin": str(shuf_path),
            f"{hero_id}_photoskin_shuffled_bytes": len(shuf_blob),
            f"{hero_id}_photoskin_shuffled_sha256": hashlib.sha256(shuf_blob).hexdigest(),
            "within_506000_cap": len(real_blob) <= MAX_CONTAINER_BYTES and len(shuf_blob) <= MAX_CONTAINER_BYTES,
        },
        "mesh": {
            "n_cage": bundle.mesh.n_cage,
            "n_ref": bundle.mesh.n_ref,
            "n_tris": int(len(bundle.mesh.refined_triangles)),
            "subdivision_fit_err_mm": bundle.subdivision_fit_err_mm,
        },
        "alignment": alignment_reports,
        "photo_34_camera_choice": {
            "selected": photo_34_cam_full.name,
            "yaw_deg": float(photo_34_cam_full.yaw_deg),
            "elevation_deg": float(photo_34_cam_full.elevation_deg),
            "iou_best": float(iou_tp_best),
        },
        "shape_from_clay": {
            "light_anchor_mm": list(DEFAULT_LIGHT_ANCHOR_MM),
            "clay_rig_id": 1,
            "clay_model": "hh2_matte_key_only_two_zone_softbox_raking",
            "initial_tone_match": {
                "front_clay": {"gain": e_fc, "ambient_lift": b_fc},
                "34_clay": {"gain": e_tc, "ambient_lift": b_tc},
            },
            "clay_rms_before": init_clay_rms,
            "clay_rms_after": final_clay_rms,
            "flipped_triangles": int(clay_res.flipped_triangles),
            "min_area_ratio": float(clay_res.min_area_ratio),
            "min_eye_clearance_mm": float(clay_res.min_eye_clearance_mm),
            "min_nostril_opening_mm": float(clay_res.min_nostril_opening_mm),
            "section_stats": clay_res.section_stats.to_dict(),
            "region_displacement_mm": reg_disp,
        },
        "delight": {
            "field_mode": "delta",
            "field_shape": list(delta_field_f32.shape),
            "field_box": list(DEFAULT_FIELD_BOX),
            "field_lo": [float(v) for v in delta_lo],
            "field_hi": [float(v) for v in delta_hi],
            "exposed_medians_bl": [float(v) for v in ref_medians],
            "clean_skin_pixels": {"front": int(np.sum(clean_fp)), "34": int(np.sum(clean_tp))},
            "initial_loss": float(delight_res.initial_loss),
            "final_loss": float(delight_res.final_loss),
            "iterations": int(delight_res.iterations),
            "exposures": [float(v) for v in delight_res.exposures],
        },
        "marks": {
            "relief_count": int(relief_marks.count),
            "relief_max": MAX_RELIEF_MARKS,
            "relief_bytes": len(real_dec.relief_marks),
            "pigment_count": int(pigment_marks.count),
            "pigment_max": MAX_PIGMENT_MARKS,
            "pigment_bytes": len(real_dec.pigment_marks),
            "shuffle_seed": int(shuffle_seed),
            "shuffle_preserves_counts_widths_gains": True,
        },
    }
    stats_path = out_dir / f"{hero_id}_distill_stats.json"
    stats_path.write_text(json.dumps(stats, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    print(f"\n[{hero_id}-distill] DONE in {wall_s:.1f}s -> {real_path} ({len(real_blob)} B), {shuf_path} ({len(shuf_blob)} B)")
    print(json.dumps(stats, indent=2))
    return stats


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=Path("/Users/nicholasbardy/git/loft"))
    parser.add_argument("--subject-index", type=int, default=0)
    parser.add_argument("--hero-id", type=str, default=None)
    parser.add_argument("--targets-dir", type=Path, default=None)
    parser.add_argument("--loft-renders-dir", type=Path, default=None)
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--fit-size", type=int, default=256)
    parser.add_argument("--delight-size", type=int, default=512)
    parser.add_argument("--atlas-dim", type=int, default=1024)
    parser.add_argument("--max-iters", type=int, default=8)
    parser.add_argument("--shuffle-seed", type=int, default=20261230)
    parser.add_argument(
        "--use-3x3",
        action="store_true",
        help="Auto-enable 9-view 3x3 mode when {hero_id}_clay_3x3.png and {hero_id}_photo_3x3.png exist.",
    )
    parser.add_argument("--h-smooth-iters", type=int, default=2, help="1-ring Laplacian smoothing steps on h_mm before quantization (3x3 mode).")
    parser.add_argument("--h-smooth-lam", type=float, default=0.35, help="1-ring Laplacian smoothing weight in [0, 1] (3x3 mode).")
    args = parser.parse_args(argv)

    asset_root = args.asset_root
    hero_id = args.hero_id or f"s{args.subject_index}"
    targets_dir = args.targets_dir or (asset_root / f"out/photoskin_{hero_id}/targets")
    loft_renders_dir = args.loft_renders_dir or (asset_root / "out" / "expedition_8h_heads" / "spurts" / "stage0_overhaul_v1")
    out_dir = args.out_dir or (asset_root / "out" / "photoskin")

    run_distill(
        asset_root=asset_root,
        targets_dir=targets_dir,
        loft_renders_dir=loft_renders_dir,
        out_dir=out_dir,
        subject_index=args.subject_index,
        hero_id=hero_id,
        fit_size=args.fit_size,
        delight_size=args.delight_size,
        atlas_dim=args.atlas_dim,
        max_iters=args.max_iters,
        shuffle_seed=args.shuffle_seed,
        use_3x3=args.use_3x3,
        h_smooth_iters=args.h_smooth_iters,
        h_smooth_lam=args.h_smooth_lam,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
