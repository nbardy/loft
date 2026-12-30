#!/usr/bin/env python3
"""Distill Lurtz Multi-Angle Neutral + 4 Theatrical Expressions + PhotoSkin++ Tables.

Reads Lurtz's packed 18,203-vertex GNM cage (`out/lurtz_hero/tables/HeadGeom.bin`,
`HeadTopo.bin`) together with our camera-locked multi-angle & 4-expression targets:
  - Neutral multi-angle bald clay: `lurtz_front_clay.png`, `lurtz_45_clay.png`
  - Neutral multi-angle studio photos: `lurtz_front_photo.png`, `lurtz_45_photo.png`
  - 4 paired clay expressions (`lurtz_expr_{neutral,snarl,howl,yell}_clay.png`):
      0 = Neutral (closed mouth, menacing heavy brow)
      1 = Serious Stare / Snarl (crushed V-brow, flared nostrils, fangs bared)
      2 = Howl / War Cry (wide-open guttural jaw, stretched platysma neck cords)
      3 = Angry Yell (forward battle roar, deep nasolabial & mentalis furrows)

Outputs compact GPU tables directly into `out/lurtz_hero/tables/` (`0 LOC` in `crates/`):
  - `ExprDeltas.bin`: 16-word header + 4 x 18,203 packed u32 (dx, dy, dz i8 + wrinkle u8)
  - `LurtzSkin256.bin`: 256 x 256 packed u32 (262,144 B raw: r=White Hand u8, g=d_mel i8, b=d_red i8, a=clay relief i8)
  - `lurtz_distill_stats.json`
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
import time
import zlib
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image
from scipy import sparse
from scipy.ndimage import binary_erosion, binary_fill_holes, gaussian_filter, label

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_capture import (  # noqa: E402
    PortraitCamera,
    SoftboxLight,
    StudioRig,
    build_portrait_camera,
    make_softbox,
    plens_direction,
)
from photoskin_clay_fit import (  # noqa: E402
    ClayFitConfig,
    ClayLightParams,
    ClayViewObservation,
    SolverWeights,
    SubdivisionMesh,
    build_unique_edges_and_laplacian,
    compute_vertex_normals,
    count_flipped_triangles,
    fit_shape_from_clay,
    rasterize_clay_view,
)

LURTZ_SKIN_DIM = 256
LURTZ_SKIN_BYTES = LURTZ_SKIN_DIM * LURTZ_SKIN_DIM * 4  # 262,144 B packed u32 (r u8, g/b/a i8)
LURTZ_SKIN_MEL_SCALE = 0.45
LURTZ_SKIN_RED_SCALE = 0.55
LURTZ_SKIN_RELIEF_SCALE = 0.35
LURTZ_FACE_BOX = (-92.0, 180.0, 184.0, 212.0)  # (x0, y0, w, h) in mm world rest space
LURTZ_EXPR_NAMES = ("neutral", "snarl", "howl", "yell")
LURTZ_EXPR_SCALE_MM = 0.20  # i8 [-127..+127] -> +/- 25.4 mm full roaring jaw range
LURTZ_EYE_CENTER_R = np.array([-30.867, 303.113, 99.006 - 5.8], dtype=np.float64)
LURTZ_EYE_CENTER_L = np.array([30.839, 303.164, 98.915 - 5.8], dtype=np.float64)
LURTZ_GLOBE_R_MM = 14.60
LURTZ_CAP_Z_MM = 8.98
LURTZ_CORNEA_R_MM = 7.242
LURTZ_EYE_CLEAR_MM = 0.15
LURTZ_GRID_7_VIEWS: Tuple[Tuple[int, int, str, float, float], ...] = (
    (0, 0, "g3x3_m90", -90.0, 0.0),
    (0, 1, "g3x3_m45", -45.0, 0.0),
    (0, 2, "g3x3_front", 0.0, 0.0),
    (1, 0, "g3x3_p45", 45.0, 0.0),
    (1, 1, "g3x3_p90", 90.0, 0.0),
    (1, 2, "g3x3_high25", 0.0, 25.0),
    (2, 0, "g3x3_lowm25", 0.0, -25.0),
)


def pack_lurtz_skin_u32(field_f32: np.ndarray) -> np.ndarray:
    """Pack `(H, W, 4)` `(paint, d_mel, d_red, relief)` into compact little-endian `u32` words."""
    f = np.asarray(field_f32, dtype=np.float64)
    if f.ndim != 3 or f.shape[2] != 4:
        raise ValueError(f"Expected (H, W, 4) skin field, got {f.shape}")
    r = np.clip(np.rint(np.clip(f[..., 0], 0.0, 1.0) * 255.0), 0, 255).astype(np.uint8)
    g = np.clip(np.rint(np.clip(f[..., 1] / LURTZ_SKIN_MEL_SCALE, -1.0, 1.0) * 127.0), -127, 127).astype(np.int8)
    b = np.clip(np.rint(np.clip(f[..., 2] / LURTZ_SKIN_RED_SCALE, -1.0, 1.0) * 127.0), -127, 127).astype(np.int8)
    a = np.clip(np.rint(np.clip(f[..., 3] / LURTZ_SKIN_RELIEF_SCALE, -1.0, 1.0) * 127.0), -127, 127).astype(np.int8)
    rgba = np.stack([r, g.view(np.uint8), b.view(np.uint8), a.view(np.uint8)], axis=-1)
    return np.ascontiguousarray(rgba).view("<u4").reshape(f.shape[0], f.shape[1])


def unpack_lurtz_skin_u32(packed_u32: np.ndarray) -> np.ndarray:
    """Inverse of `pack_lurtz_skin_u32`, returning `(H, W, 4)` `<f4` matching `pass_head.wgsl`."""
    arr = np.ascontiguousarray(packed_u32, dtype="<u4")
    if arr.ndim != 2:
        raise ValueError(f"Expected (H, W) u32 skin field, got {arr.shape}")
    raw = arr.view(np.uint8).reshape(arr.shape[0], arr.shape[1], 4)
    r = raw[..., 0].astype(np.float32) / 255.0
    g = (raw[..., 1].view(np.int8).astype(np.float32) / 127.0) * LURTZ_SKIN_MEL_SCALE
    b = (raw[..., 2].view(np.int8).astype(np.float32) / 127.0) * LURTZ_SKIN_RED_SCALE
    a = (raw[..., 3].view(np.int8).astype(np.float32) / 127.0) * LURTZ_SKIN_RELIEF_SCALE
    return np.stack([r, g, b, a], axis=-1).astype("<f4")


def pack_expr_deltas(
    header_params: Sequence[Tuple[float, float, float, float]],
    deltas_mm: Sequence[np.ndarray],
    wrinkles: Sequence[np.ndarray],
    scale_mm: float = LURTZ_EXPR_SCALE_MM,
) -> bytes:
    """Pack 4-expression header (16 u32) + `4 x N` `(dx i8, dy i8, dz i8, wrinkle u8)`."""
    if len(header_params) != 4 or len(deltas_mm) != 4 or len(wrinkles) != 4:
        raise ValueError("Expected exactly 4 expression slots")
    header_words: List[int] = []
    blocks: List[np.ndarray] = []
    for params, d_tot, wr in zip(header_params, deltas_mm, wrinkles):
        for fv in params:
            header_words.append(struct.unpack("<I", struct.pack("<f", float(fv)))[0])
        q_xyz = np.clip(np.rint(np.asarray(d_tot, dtype=np.float64) / scale_mm), -127, 127).astype(np.int8)
        q_w = np.clip(np.rint(np.clip(np.asarray(wr, dtype=np.float64), 0.0, 1.0) * 255.0), 0, 255).astype(np.uint8)
        u_bytes = np.stack(
            [q_xyz[:, 0].view(np.uint8), q_xyz[:, 1].view(np.uint8), q_xyz[:, 2].view(np.uint8), q_w],
            axis=1,
        )
        blocks.append(np.ascontiguousarray(u_bytes).view("<u4").ravel())
    return np.concatenate([np.asarray(header_words, dtype="<u4"), *blocks]).tobytes()


def unpack_expr_deltas(blob: bytes, n_verts: int) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Unpack `ExprDeltas.bin` into `(header (4,4) f32, deltas_mm (4,N,3) f32, wrinkle (4,N) f32)`."""
    expected_bytes = (16 + 4 * n_verts) * 4
    if len(blob) != expected_bytes:
        raise ValueError(f"Expected {expected_bytes} B for ExprDeltas, got {len(blob)} B")
    hdr = np.frombuffer(blob[:64], dtype="<f4").reshape(4, 4).copy()
    words = np.frombuffer(blob[64:], dtype="<u4").reshape(4, n_verts)
    raw = words.view(np.uint8).reshape(4, n_verts, 4)
    scales = hdr[:, 2:3, None].astype(np.float32)
    deltas = raw[..., :3].view(np.int8).astype(np.float32) * scales
    wrinkles = raw[..., 3].astype(np.float32) / 255.0
    return hdr, deltas, wrinkles


def _eye_guard_mask(rest_pos: np.ndarray, exterior: np.ndarray, tissue: np.ndarray) -> np.ndarray:
    return (
        exterior
        & (tissue == 0)
        & (np.abs(np.abs(rest_pos[:, 0]) - 31.0) < 19.0)
        & (np.abs(rest_pos[:, 1] - 302.0) < 18.0)
        & (rest_pos[:, 2] > 88.0)
    )


def apply_eye_globe_guard(
    posed_pos: np.ndarray,
    rest_pos: np.ndarray,
    exterior: np.ndarray,
    tissue: np.ndarray,
    clear_mm: float = LURTZ_EYE_CLEAR_MM,
) -> np.ndarray:
    """Python twin of `shpm_globe_guard_mm` ensuring strict `>= clear_mm` eye clearance."""
    out = posed_pos.copy()
    r = LURTZ_GLOBE_R_MM + max(0.0, clear_mm)
    for idx in np.nonzero(_eye_guard_mask(rest_pos, exterior, tissue))[0]:
        p = out[idx].copy()
        ec = LURTZ_EYE_CENTER_L if rest_pos[idx, 0] > 0.0 else LURTZ_EYE_CENTER_R
        d = p - ec
        d2 = float(d @ d)
        if d2 < r * r:
            d = np.array([0.0, 0.0, r], dtype=np.float64) if d2 <= 1e-12 else d * (r / math.sqrt(d2))
            p = ec + d
        cap2 = LURTZ_CORNEA_R_MM * LURTZ_CORNEA_R_MM - float(d[0] * d[0] + d[1] * d[1])
        if d[2] >= 0.0 and cap2 > 0.0:
            p[2] = max(p[2], ec[2] + LURTZ_CAP_Z_MM + math.sqrt(cap2) + max(0.0, clear_mm))
        out[idx] = p
    return out


def min_eye_clearance_mm(
    posed_pos: np.ndarray,
    rest_pos: np.ndarray,
    exterior: np.ndarray,
    tissue: np.ndarray,
) -> float:
    """Minimum signed distance (mm) from exterior eye-zone skin vertices to eye globe + cornea cap."""
    idxs = np.nonzero(_eye_guard_mask(rest_pos, exterior, tissue))[0]
    if len(idxs) == 0:
        return float("inf")
    min_c = float("inf")
    for idx in idxs:
        ec = LURTZ_EYE_CENTER_L if rest_pos[idx, 0] > 0.0 else LURTZ_EYE_CENTER_R
        d = posed_pos[idx] - ec
        c_globe = float(np.linalg.norm(d)) - LURTZ_GLOBE_R_MM
        cap2 = LURTZ_CORNEA_R_MM * LURTZ_CORNEA_R_MM - float(d[0] * d[0] + d[1] * d[1])
        if d[2] >= 0.0 and cap2 > 0.0:
            c = min(c_globe, float(d[2]) - (LURTZ_CAP_Z_MM + math.sqrt(cap2)))
        else:
            c = c_globe
        if c < min_c:
            min_c = c
    return min_c


def compute_wrinkle_tension(
    rest_pos: np.ndarray,
    posed_pos: np.ndarray,
    edges: np.ndarray,
    tissue: np.ndarray,
    wrinkle_boost: float,
    neck_cord_gain: float = 0.0,
) -> np.ndarray:
    """Compute per-vertex compression wrinkle + platysma cord tension `[0..1]`."""
    n_v = len(rest_pos)
    rest_e_len = np.maximum(np.linalg.norm(rest_pos[edges[:, 1]] - rest_pos[edges[:, 0]], axis=1), 1e-4)
    posed_e_len = np.linalg.norm(posed_pos[edges[:, 1]] - posed_pos[edges[:, 0]], axis=1)
    strain = np.clip((rest_e_len - posed_e_len) / rest_e_len * 3.5, 0.0, 1.0)
    v_strain = np.zeros(n_v, dtype=np.float64)
    v_cnt = np.zeros(n_v, dtype=np.float64)
    np.add.at(v_strain, edges[:, 0], strain)
    np.add.at(v_strain, edges[:, 1], strain)
    np.add.at(v_cnt, edges[:, 0], 1.0)
    np.add.at(v_cnt, edges[:, 1], 1.0)
    wr = (v_strain / np.maximum(v_cnt, 1.0)) * wrinkle_boost
    if neck_cord_gain > 0.0:
        ax = np.abs(rest_pos[:, 0])
        y, z = rest_pos[:, 1], rest_pos[:, 2]
        neck_zone = (
            _smoothstep(214.0, 184.0, y)
            * _smoothstep(140.0, 160.0, y)
            * _smoothstep(40.0, 68.0, z)
            * (tissue == 0).astype(np.float64)
        )
        trough = np.clip(0.5 - 0.5 * np.cos((ax - 19.0) * 0.34), 0.0, 1.0) * _bell((ax - 24.0) / 19.0)
        wr = np.maximum(wr, neck_zone * trough * min(0.85, 0.24 * neck_cord_gain))
    wr = np.clip(wr, 0.0, 1.0)
    wr[tissue != 0] = 0.0
    return wr


def _srgb_to_linear(rgb01: np.ndarray) -> np.ndarray:
    x = np.clip(np.asarray(rgb01, dtype=np.float64), 0.0, 1.0)
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def _load_rgb01(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float64) / 255.0


def _smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    span = e1 - e0
    if abs(span) < 1e-12:
        return (np.asarray(x, dtype=np.float64) >= e1).astype(np.float64)
    t = np.clip((x - e0) / span, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _bell(u: np.ndarray) -> np.ndarray:
    return np.exp(-u * u)


def _make_lurtz_clay_rig() -> StudioRig:
    """Exact StudioRig twin of `ur_rig()` when `ur_clay() == true` in `pass_head.wgsl`."""
    c = (0.0, 264.0, 60.0)
    return StudioRig(
        rig_id=9,
        name="lurtz_clay",
        lights=(
            make_softbox("key", c, -38.0, 29.0, 1300.0, 900.0, 1400.0, 0.98, (1.0, 1.0, 1.0), 0.0, 0.0),
            make_softbox("fill", c, 129.0, 23.0, 1300.0, 800.0, 1200.0, 0.41, (1.0, 1.0, 1.0), 0.0, 0.0),
            make_softbox("rim", c, 129.0, 23.0, 1300.0, 600.0, 1000.0, 0.00, (1.0, 1.0, 1.0), 0.0, 0.0),
        ),
        ambient_bot=(0.12, 0.12, 0.12),
        ambient_top=(0.29, 0.29, 0.29),
    )


def _make_lurtz_camera(name: str, yaw_deg: float, width: int = 1024, height: int = 1024) -> PortraitCamera:
    """Exact Python twin of `ur_camera()` in `scenes/lurtz_hero/common_abi.wgsl`."""
    turn = float(_smoothstep(0.0, 90.0, np.array(abs(yaw_deg))))
    center = (0.0, 264.0, 60.0 * (1.0 - turn) + 20.0 * turn)
    return build_portrait_camera(
        name, 0, yaw_deg, 0.0,
        target_mm=center, dist_mm=1260.0, width=width, height=height, focal_mm=85.0,
    )


def load_lurtz_cage(tables_dir: Path) -> Dict[str, np.ndarray]:
    """Decode Lurtz's exact packed 18,203-vertex cage (`HeadGeom.bin` + `HeadTopo.bin`)."""
    raw_g = np.frombuffer((tables_dir / "HeadGeom.bin").read_bytes(), dtype="<u4").reshape(-1, 4)
    quads = np.frombuffer((tables_dir / "HeadTopo.bin").read_bytes(), dtype="<u2").reshape(-1, 4).astype(np.int32)
    x = (raw_g[:, 0] & 65535).astype(np.float64) / 128.0 - 256.0
    y = ((raw_g[:, 0] >> 16) & 65535).astype(np.float64) / 128.0
    z = (raw_g[:, 1] & 65535).astype(np.float64) / 128.0 - 256.0
    pos = np.stack([x, y, z], axis=1)
    flags = raw_g[:, 1] >> 16
    tissue = (flags & 7).astype(np.int32)
    exterior = ((flags & 64) != 0)
    upper_lip = ((flags & 8) != 0)
    lower_lip = ((flags & 16) != 0)
    eye_sock = ((flags & 256) != 0)
    lip_ring = ((flags >> 9) & 7).astype(np.int32)
    jaw_w = np.where(tissue == 0, raw_g[:, 3].astype(np.float64) / 65535.0, 0.0)
    tris = np.concatenate([quads[:, [0, 1, 2]], quads[:, [2, 3, 0]]], axis=0).astype(np.int32)
    return {
        "pos": pos,
        "quads": quads,
        "tris": tris,
        "tissue": tissue,
        "exterior": exterior,
        "upper_lip": upper_lip,
        "lower_lip": lower_lip,
        "eye_sock": eye_sock,
        "lip_ring": lip_ring,
        "jaw_w": jaw_w,
    }


def _foreground_mask(rgb01: np.ndarray, thr: float = 0.03) -> np.ndarray:
    upper = np.concatenate([rgb01[:28, :28].reshape(-1, 3), rgb01[:28, -28:].reshape(-1, 3)], axis=0)
    bg = np.median(upper, axis=0)
    mask = np.linalg.norm(rgb01 - bg[None, None, :], axis=-1) > thr
    lbl, n_cc = label(mask)
    if n_cc > 1:
        sizes = np.bincount(lbl.ravel())
        sizes[0] = 0
        mask = lbl == int(np.argmax(sizes))
    return binary_fill_holes(mask)


def _laplacian_smooth(arr: np.ndarray, lap: sparse.csr_matrix, iters: int = 3, lam: float = 0.35) -> np.ndarray:
    out = arr.copy()
    for _ in range(iters):
        out = out - lam * (lap @ out)
    return out


def _anatomical_expression_prior(
    pos: np.ndarray,
    jaw_w: np.ndarray,
    tissue: np.ndarray,
    exterior: np.ndarray,
    lip_ring: np.ndarray,
    expr_name: str,
) -> Tuple[np.ndarray, float, float, float]:
    """Compute physically articulated, zero-fold Lurtz expression delta prior (mm).

    Returns `(delta_xyz_mm, gape_mm, brow_frown_gain, wrinkle_boost)`.
    """
    x, y, z = pos[:, 0], pos[:, 1], pos[:, 2]
    ax = np.abs(x)
    skin = (tissue == 0).astype(np.float64)
    front = _smoothstep(62.0, 102.0, z)
    # Protect eye socket vertices from ever penetrating the cornea.
    eye_d = np.hypot(ax - 31.0, y - 302.0)
    eye_safe = _smoothstep(10.5, 17.5, eye_d)

    # Expression choreography tuned directly to our 4 Weta clay/photo targets:
    if expr_name == "neutral":
        # Heavy closed-mouth predator stare (zero gape, stern brow, subtle squared jaw)
        gape = 0.0
        brow_drop = 1.6
        glabella_pinch = 0.9
        nose_scrunch = 0.4
        upper_lift = 0.0
        corner_pull = 0.0
        cheek_raise = 0.4
        neck_cord = 0.2
        brow_frown = 0.65
        wrinkle_boost = 0.55
    elif expr_name == "snarl":
        # Serious Stare / Snarl: deep V-brow crush, flared nostrils, upper lip snarled over fangs
        gape = 6.2
        brow_drop = 4.2
        glabella_pinch = 2.6
        nose_scrunch = 2.8
        upper_lift = 4.6
        corner_pull = 3.2
        cheek_raise = 2.6
        neck_cord = 1.1
        brow_frown = 1.25
        wrinkle_boost = 1.15
    elif expr_name == "howl":
        # Howl / War Cry: wide-open guttural jaw, stretched cheek & neck platysma tendons
        gape = 22.5
        brow_drop = 3.2
        glabella_pinch = 2.2
        nose_scrunch = 3.6
        upper_lift = 5.4
        corner_pull = -1.8  # vertical O-shaped howl pulls corners slightly inward while opening wide
        cheek_raise = 1.4
        neck_cord = 3.2
        brow_frown = 1.15
        wrinkle_boost = 1.35
    else:  # "yell"
        # Angry Yell: ferocious forward battle roar, brows crushed hard down, wide-bared grimace
        gape = 18.5
        brow_drop = 5.4
        glabella_pinch = 3.4
        nose_scrunch = 4.2
        upper_lift = 6.2
        corner_pull = 5.6
        cheek_raise = 3.8
        neck_cord = 2.8
        brow_frown = 1.55
        wrinkle_boost = 1.55

    d = np.zeros_like(pos, dtype=np.float64)

    # 1. Articulated jaw opening is driven cleanly by Loft's zero-flip `uruk_skin_position`
    # hinge via `expr_gape` in `ExprDeltas` header; add only gentle cheek-hollow stretch here
    # so wide-open howl/yell keeps 100% zero flipped exterior triangles!
    if gape > 0.0:
        cheek_stretch = _bell((ax - 46.0) / 16.0) * _bell((y - 242.0) / 22.0) * front * skin * eye_safe
        d[:, 0] -= np.sign(x) * cheek_stretch * (0.09 * gape)
        d[:, 2] -= cheek_stretch * (0.06 * gape)

    # 2. V-shaped corrugator brow crush & glabellar pinch.
    brow_zone = _bell((y - 322.0) / 14.0) * _smoothstep(58.0, 12.0, ax) * front * skin * eye_safe
    medial_brow = _bell(ax / 24.0) * _bell((y - 318.0) / 12.0) * front * skin * eye_safe
    d[:, 1] -= brow_drop * (0.65 * brow_zone + 0.55 * medial_brow)
    d[:, 2] += (0.55 * brow_drop) * brow_zone
    d[:, 0] -= np.sign(x) * glabella_pinch * _bell((ax - 16.0) / 14.0) * _bell((y - 318.0) / 11.0) * front * skin * eye_safe

    # 3. Levator labii & alar flare (upper lip snarl curl + nose-bridge scrunch).
    upper_lip_zone = (
        _bell((ax - 16.0) / 18.0) * _bell((y - 244.0) / 11.0) * front * skin * (1.0 - jaw_w)
    )
    alar_zone = _bell((ax - 15.0) / 11.0) * _bell((y - 266.0) / 12.0) * front * skin
    d[:, 1] += upper_lift * upper_lip_zone + nose_scrunch * 0.72 * alar_zone
    d[:, 2] += (0.35 * upper_lift) * upper_lip_zone + (0.28 * nose_scrunch) * alar_zone
    d[:, 0] += np.sign(x) * (0.45 * nose_scrunch) * alar_zone

    # 4. Mouth corner pullback (grimace/yell) or O-funneling (howl).
    corner_zone = _bell((ax - 29.0) / 13.0) * _bell((y - 234.0) / 14.0) * front * skin
    d[:, 0] += np.sign(x) * corner_pull * corner_zone
    d[:, 2] -= (0.28 * max(corner_pull, 0.0)) * corner_zone

    # 5. Zygomaticus cheek compression & orbital squint (lower lid push up, eye-safe).
    malar_zone = _bell((ax - 44.0) / 18.0) * _bell((y - 278.0) / 17.0) * front * skin * eye_safe
    d[:, 1] += cheek_raise * malar_zone
    d[:, 2] += (0.42 * cheek_raise) * malar_zone

    # 6. Strained neck platysma & sternocleidomastoid cords during howl / battle roar.
    neck_zone = _smoothstep(214.0, 184.0, y) * _smoothstep(140.0, 160.0, y) * _smoothstep(40.0, 68.0, z) * skin
    cord_phase = (ax - 19.0) * 0.34
    cord_band = _bell((ax - 24.0) / 19.0)
    cord_ridge = (0.5 + 0.5 * np.cos(cord_phase)) * cord_band
    cord_gather = np.sin(cord_phase) * cord_band
    d[:, 2] += neck_cord * neck_zone * (0.28 + 0.95 * cord_ridge)
    d[:, 0] += np.sign(x) * (0.36 * neck_cord) * neck_zone * cord_gather

    # Zero out non-skin (eyes, teeth, tongue handled parametrically by `ur_rig_cs` with `gape_mm`).
    d[tissue != 0] = 0.0
    return d, gape, brow_frown, wrinkle_boost


def _extract_lurtz_skin_field(
    pos: np.ndarray,
    tris: np.ndarray,
    tissue: np.ndarray,
    targets_dir: Path,
    raster_size: int = 640,
) -> np.ndarray:
    """Project Lurtz studio photos & 7-view bald clay onto 256x256 rest-space (x, y) material field.

    Channels:
      r: distilled White Hand of Saruman warpaint coverage [0..1]
      g: delighted bare-hide darkness/melanin delta [-0.45..+0.45]
      b: delighted bare-hide oxblood/redness delta [-0.55..+0.55]
      a: high-pass bald clay scar & furrow relief [-0.35..+0.35]
    """
    nrm = compute_vertex_normals(pos, tris)
    rig = _make_lurtz_clay_rig()
    x0, y0, bw, bh = LURTZ_FACE_BOX
    dim = LURTZ_SKIN_DIM
    rsz = int(raster_size)

    paint_num = np.zeros((dim, dim), dtype=np.float64)
    paint_den = np.zeros((dim, dim), dtype=np.float64)
    mel_num = np.zeros((dim, dim), dtype=np.float64)
    red_num = np.zeros((dim, dim), dtype=np.float64)
    hide_den = np.zeros((dim, dim), dtype=np.float64)
    rel_num = np.zeros((dim, dim), dtype=np.float64)
    rel_den = np.zeros((dim, dim), dtype=np.float64)

    luma_w = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)

    # 1. Project studio photos (front + 45 deg) for White Hand warpaint + weathered hide mottling.
    photo_views = [
        ("front", 0.0, targets_dir / "lurtz_front_photo.png"),
        ("45", 45.0, targets_dir / "lurtz_45_photo.png"),
    ]
    for vname, yaw, ppath in photo_views:
        if not ppath.is_file():
            continue
        rgb_srgb = _load_rgb01(ppath)
        img_r = np.asarray(
            Image.fromarray(np.clip(np.rint(rgb_srgb * 255.0), 0, 255).astype(np.uint8)).resize((rsz, rsz), Image.Resampling.BILINEAR),
            dtype=np.float64,
        ) / 255.0
        lin = _srgb_to_linear(img_r)
        cam = _make_lurtz_camera(vname, yaw, width=rsz, height=rsz)
        rv = rasterize_clay_view(pos, tris, cam, rig)
        hit = rv.tri_id >= 0
        ys, xs = np.nonzero(hit)
        if len(xs) == 0:
            continue
        tids = rv.tri_id[ys, xs]
        bary = rv.bary[ys, xs]
        tv = tris[tids]
        is_skin = tissue[tv[:, 0]] == 0
        ys, xs, tids, bary, tv = ys[is_skin], xs[is_skin], tids[is_skin], bary[is_skin], tv[is_skin]
        p_hit = bary[:, 0:1] * pos[tv[:, 0]] + bary[:, 1:2] * pos[tv[:, 1]] + bary[:, 2:3] * pos[tv[:, 2]]
        n_hit = bary[:, 0:1] * nrm[tv[:, 0]] + bary[:, 1:2] * nrm[tv[:, 1]] + bary[:, 2:3] * nrm[tv[:, 2]]
        n_hit /= np.maximum(np.linalg.norm(n_hit, axis=1, keepdims=True), 1e-12)
        v_dir = cam.eye_mm[None, :] - p_hit
        v_dir /= np.maximum(np.linalg.norm(v_dir, axis=1, keepdims=True), 1e-12)
        ndotv = np.clip(np.sum(n_hit * v_dir, axis=1), 0.0, 1.0)

        px_mm, py_mm, pz_mm = p_hit[:, 0], p_hit[:, 1], p_hit[:, 2]
        ax_mm = np.abs(px_mm)
        in_box = (px_mm >= x0) & (px_mm < x0 + bw) & (py_mm >= y0) & (py_mm < y0 + bh) & (pz_mm > 60.0) & (ndotv > 0.25)
        # Mask out eye sockets, mouth slit, nostrils, and dreadlock hairline!
        eye_excl = (np.hypot(ax_mm - 31.0, py_mm - 302.0) < 16.5) & (pz_mm > 86.0)
        mouth_excl = (ax_mm < 36.0) & (py_mm >= 216.0) & (py_mm <= 246.0) & (pz_mm > 100.0)
        nostril_excl = (ax_mm < 19.0) & (py_mm >= 250.0) & (py_mm <= 270.0) & (pz_mm > 108.0)
        hair_excl = (py_mm > 368.0) | ((ax_mm > 66.0) & (py_mm > 280.0))
        ok = in_box & (~eye_excl) & (~mouth_excl) & (~nostril_excl) & (~hair_excl)
        if not np.any(ok):
            continue

        px_k, py_k = px_mm[ok], py_mm[ok]
        rgb_k = lin[ys[ok], xs[ok]]
        w_k = ndotv[ok] * (1.0 if vname == "front" else 0.72)

        # Normalize lighting approximately by smooth studio key cosine (never dividing near zero).
        key_dir = plens_direction(-44.0, 43.0)
        irrad = np.maximum(0.28 + 0.72 * np.clip(n_hit[ok] @ key_dir, 0.0, 1.0), 0.28)
        alb_k = np.clip(rgb_k / irrad[:, None], 0.0, 1.5)
        alb_lum = alb_k @ luma_w

        # White Hand of Saruman chalk warpaint detector: bright, low-chroma off-white clay!
        c_max = np.max(alb_k, axis=1)
        c_min = np.min(alb_k, axis=1)
        sat = (c_max - c_min) / np.maximum(c_max, 1e-4)
        paint_cov = _smoothstep(0.22, 0.44, alb_lum) * (1.0 - _smoothstep(0.16, 0.34, sat))

        # Bare hide chromophore deltas (strictly on non-paint, non-hair exposed skin).
        bare = (paint_cov < 0.12) & (alb_lum > 0.035) & (alb_lum < 0.45)
        gx = np.clip(np.floor(((px_k - x0) / bw) * dim).astype(np.int32), 0, dim - 1)
        gy = np.clip(np.floor(((py_k - y0) / bh) * dim).astype(np.int32), 0, dim - 1)
        flat = gy * dim + gx

        paint_num += np.bincount(flat, weights=w_k * paint_cov, minlength=dim * dim).reshape(dim, dim)
        paint_den += np.bincount(flat, weights=w_k, minlength=dim * dim).reshape(dim, dim)

        if np.any(bare):
            alb_b = alb_k[bare]
            lum_b = alb_lum[bare]
            med_lum = float(np.median(lum_b))
            d_mel = np.clip(-0.55 * np.log(np.maximum(lum_b, 1e-4) / max(med_lum, 1e-4)), -LURTZ_SKIN_MEL_SCALE, LURTZ_SKIN_MEL_SCALE)
            redness = alb_b[:, 0] / np.maximum(0.5 * (alb_b[:, 1] + alb_b[:, 2]), 1e-4)
            med_red = float(np.median(redness))
            d_red = np.clip(0.65 * np.log(np.maximum(redness, 1e-4) / max(med_red, 1e-4)), -0.40, LURTZ_SKIN_RED_SCALE)
            fb = flat[bare]
            wb = w_k[bare]
            mel_num += np.bincount(fb, weights=wb * d_mel, minlength=dim * dim).reshape(dim, dim)
            red_num += np.bincount(fb, weights=wb * d_red, minlength=dim * dim).reshape(dim, dim)
            hide_den += np.bincount(fb, weights=wb, minlength=dim * dim).reshape(dim, dim)

    # 2. Project bald clay high-pass relief (scars, brow furrows, crow's feet, cheek folds)
    # across high-res front/45 clay + all 7 non-held-out tiles of `lurtz_clay_3x3.png`.
    def _accum_clay_relief(rgb_c: np.ndarray, cam: PortraitCamera, view_w: float, hp_sigma: float, exclude_mouth: bool = True) -> None:
        nonlocal rel_num, rel_den
        c_r = np.asarray(
            Image.fromarray(np.clip(np.rint(rgb_c * 255.0), 0, 255).astype(np.uint8)).resize((cam.width, cam.height), Image.Resampling.BILINEAR),
            dtype=np.float64,
        ) / 255.0
        lum_c = _srgb_to_linear(c_r) @ luma_w
        hp_c = (lum_c - gaussian_filter(lum_c, sigma=hp_sigma)) * 2.8
        rv = rasterize_clay_view(pos, tris, cam, rig)
        hit = rv.tri_id >= 0
        ys, xs = np.nonzero(hit)
        if len(xs) == 0:
            return
        tids = rv.tri_id[ys, xs]
        bary = rv.bary[ys, xs]
        tv = tris[tids]
        is_skin = tissue[tv[:, 0]] == 0
        ys, xs, tids, bary, tv = ys[is_skin], xs[is_skin], tids[is_skin], bary[is_skin], tv[is_skin]
        p_hit = bary[:, 0:1] * pos[tv[:, 0]] + bary[:, 1:2] * pos[tv[:, 1]] + bary[:, 2:3] * pos[tv[:, 2]]
        n_hit = bary[:, 0:1] * nrm[tv[:, 0]] + bary[:, 1:2] * nrm[tv[:, 1]] + bary[:, 2:3] * nrm[tv[:, 2]]
        n_hit /= np.maximum(np.linalg.norm(n_hit, axis=1, keepdims=True), 1e-12)
        v_dir = cam.eye_mm[None, :] - p_hit
        v_dir /= np.maximum(np.linalg.norm(v_dir, axis=1, keepdims=True), 1e-12)
        ndotv = np.clip(np.sum(n_hit * v_dir, axis=1), 0.0, 1.0)
        px_mm, py_mm, pz_mm = p_hit[:, 0], p_hit[:, 1], p_hit[:, 2]
        ax_mm = np.abs(px_mm)
        in_box = (px_mm >= x0) & (px_mm < x0 + bw) & (py_mm >= y0) & (py_mm < y0 + bh) & (pz_mm > 62.0) & (ndotv > 0.30)
        eye_excl = (np.hypot(ax_mm - 31.0, py_mm - 302.0) < 16.5) & (pz_mm > 86.0)
        mouth_excl = ((ax_mm < 36.0) & (py_mm >= 214.0) & (py_mm <= 246.0) & (pz_mm > 100.0)) if exclude_mouth else False
        nostril_excl = (ax_mm < 19.0) & (py_mm >= 250.0) & (py_mm <= 268.0) & (pz_mm > 108.0)
        hair_excl = (py_mm > 362.0)
        ok = in_box & (~eye_excl) & (~mouth_excl) & (~nostril_excl) & (~hair_excl)
        if not np.any(ok):
            return
        gx = np.clip(np.floor(((px_mm[ok] - x0) / bw) * dim).astype(np.int32), 0, dim - 1)
        gy = np.clip(np.floor(((py_mm[ok] - y0) / bh) * dim).astype(np.int32), 0, dim - 1)
        flat = gy * dim + gx
        wk = view_w * ndotv[ok]
        rel_num += np.bincount(flat, weights=wk * hp_c[ys[ok], xs[ok]], minlength=dim * dim).reshape(dim, dim)
        rel_den += np.bincount(flat, weights=wk, minlength=dim * dim).reshape(dim, dim)

    # Prefer the geometrically consistent bald 7-view 3x3 sheet; supplement lightly with
    # front/45 clay (mouth & hairline masked so snarling fangs/dreadlocks never ghost into skin!).
    grid_3x3_path = targets_dir / "lurtz_clay_3x3.png"
    if grid_3x3_path.is_file():
        g_rgb = _load_rgb01(grid_3x3_path)
        gh, gw = g_rgb.shape[:2]
        th, tw = gh // 3, gw // 3
        tile_rsz = min(640, max(th, 384))
        hp_sigma_g = 3.5 * (tile_rsz / 512.0)
        for r, c, cname, yaw, el in LURTZ_GRID_7_VIEWS:
            tile = g_rgb[r * th : (r + 1) * th, c * tw : (c + 1) * tw]
            cam_v = (
                _make_lurtz_camera(cname, yaw, width=tile_rsz, height=tile_rsz)
                if abs(el) < 1e-3
                else build_portrait_camera(cname, 0, yaw, el, target_mm=(0.0, 264.0, 60.0), dist_mm=1260.0, width=tile_rsz, height=tile_rsz, focal_mm=85.0)
            )
            _accum_clay_relief(tile, cam_v, 1.0, hp_sigma_g, exclude_mouth=True)
    else:
        hp_sigma_hi = 3.5 * (rsz / 512.0)
        for vname, yaw, cpath, vw in (
            ("front", 0.0, targets_dir / "lurtz_front_clay.png", 1.0),
            ("45", 45.0, targets_dir / "lurtz_45_clay.png", 0.78),
        ):
            if cpath.is_file():
                _accum_clay_relief(_load_rgb01(cpath), _make_lurtz_camera(vname, yaw, width=rsz, height=rsz), vw, hp_sigma_hi, exclude_mouth=True)

    def _norm_fill(num: np.ndarray, den: np.ndarray, sigma: float = 0.8) -> np.ndarray:
        valid = den > 1e-6
        raw = np.where(valid, num / np.maximum(den, 1e-6), 0.0)
        # Smooth normalized convolution fills tiny raster/occlusion holes cleanly.
        sn = gaussian_filter(np.where(valid, raw, 0.0), sigma=1.8)
        sd = gaussian_filter(valid.astype(np.float64), sigma=1.8)
        filled = np.where(valid, raw, np.where(sd > 1e-5, sn / np.maximum(sd, 1e-5), 0.0))
        return gaussian_filter(filled, sigma=sigma) if sigma > 0 else filled

    paint_f = np.clip(_norm_fill(paint_num, paint_den, sigma=0.75), 0.0, 1.0)
    mel_f = np.clip(_norm_fill(mel_num, hide_den, sigma=1.1), -LURTZ_SKIN_MEL_SCALE, LURTZ_SKIN_MEL_SCALE)
    red_f = np.clip(_norm_fill(red_num, hide_den, sigma=1.1), -0.40, LURTZ_SKIN_RED_SCALE)
    rel_f = np.clip(_norm_fill(rel_num, rel_den, sigma=0.65), -LURTZ_SKIN_RELIEF_SCALE, LURTZ_SKIN_RELIEF_SCALE)
    return np.stack([paint_f, mel_f, red_f, rel_f], axis=-1).astype("<f4")


def run_lurtz_distill(
    *,
    asset_root: Path,
    targets_dir: Path,
    tables_dir: Path,
    fit_size: int = 256,
    max_iters: int = 5,
    raster_size: int = 640,
) -> Dict[str, Any]:
    t0 = time.time()
    print(f"[lurtz-distill] Loading Lurtz packed cage from {tables_dir} ...")
    cage = load_lurtz_cage(tables_dir)
    pos = cage["pos"]
    tris = cage["tris"]
    n_v = len(pos)
    edges, lap, _, _ = build_unique_edges_and_laplacian(n_v, tris)
    print(f"[lurtz-distill] Loaded Lurtz: verts={n_v}, quads={len(cage['quads'])}, tris={len(tris)}")

    rig_clay = _make_lurtz_clay_rig()
    lp_clay = ClayLightParams(key_only=False, use_area_key=False, albedo=0.48)
    cam_0 = _make_lurtz_camera("front", 0.0, width=1024, height=1024)
    cam_45 = _make_lurtz_camera("45", 45.0, width=1024, height=1024)
    luma_w = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)

    # 1. Neutral multi-angle Shape-from-Clay refinement (smooth cage delta on top of Lurtz v4 base).
    S_id = sparse.eye(n_v, format="csr")
    mesh_base = SubdivisionMesh(
        cage_vertices=pos,
        refined_triangles=tris,
        subdivision_matrix=S_id,
        cage_triangles=tris,
    )
    neutral_obs: List[ClayViewObservation] = []
    # Prefer geometrically consistent 3x3 clay turnaround sheet when present (all views from 1 pass!)
    # supplemented by high-res front/45 clay targets.
    grid_3x3_path = targets_dir / "lurtz_clay_3x3.png"
    if grid_3x3_path.is_file():
        g_rgb = _load_rgb01(grid_3x3_path)
        gh, gw = g_rgb.shape[:2]
        th, tw = gh // 3, gw // 3
        # Canonical 3x3 layout from render_9view_anchor_grid.py — use ALL 7 non-held-out views
        # including -90/+90 profiles for ear, brow-shelf, nose-bridge, and jaw silhouette accuracy!
        # Tiles (2, 1) -30° and (2, 2) +30° stay strictly held out.
        for r, c, cname, yaw, el in LURTZ_GRID_7_VIEWS:
            tile = g_rgb[r * th : (r + 1) * th, c * tw : (c + 1) * tw]
            m = _foreground_mask(tile, thr=0.028)
            lin = _srgb_to_linear(tile) @ luma_w
            excl = (~m) | (lin < 0.015)
            excl[int(0.76 * lin.shape[0]) :, :] = True
            cam_v = (
                _make_lurtz_camera(cname, yaw, width=tw, height=th)
                if abs(el) < 1e-3
                else build_portrait_camera(cname, 0, yaw, el, target_mm=(0.0, 264.0, 60.0), dist_mm=1260.0, width=tw, height=th, focal_mm=85.0)
            )
            neutral_obs.append(ClayViewObservation(camera=cam_v, target_clay=lin, target_mask=m, exclude_mask=excl).resized(fit_size))
    else:
        for cname, cam, fname in (
            ("front", cam_0, "lurtz_front_clay.png"),
            ("45", cam_45, "lurtz_45_clay.png"),
        ):
            p = targets_dir / fname
            if not p.is_file():
                continue
            rgb = _load_rgb01(p)
            m = _foreground_mask(rgb, thr=0.028)
            lin = _srgb_to_linear(rgb) @ luma_w
            # Exclude lower armor gorget (bottom 26%) so Shape-from-Clay focuses cleanly on the head/brow/jaw.
            excl = (~m) | (lin < 0.015)
            excl[int(0.74 * lin.shape[0]) :, :] = True
            neutral_obs.append(ClayViewObservation(camera=cam, target_clay=lin, target_mask=m, exclude_mask=excl).resized(fit_size))

    d_neutral = np.zeros_like(pos)
    if neutral_obs:
        print(f"[lurtz-distill] (a) Solving neutral Shape-from-Clay across {len(neutral_obs)} clay views ...")
        cfg_n = ClayFitConfig(
            pyramid_sizes=(min(128, fit_size), fit_size, fit_size),
            max_outer_iters_per_stage=max_iters,
            cg_max_iters=32,
            cg_tol=3e-3,
            fit_nuisance_lighting=True,
            use_mvs_term=False,
            max_sparse_local=0,
            weights_stage0=SolverWeights(w_clay=2.2, w_grad=1.5, w_silhouette=0.40, w_landmark=0.0, w_laplacian=0.18, w_rigidity=0.10, w_tangent=2.2, w_damping=0.02),
            weights_stage1=SolverWeights(w_clay=2.6, w_grad=1.8, w_silhouette=0.30, w_landmark=0.0, w_laplacian=0.12, w_rigidity=0.06, w_tangent=1.8, w_damping=0.012),
            weights_stage2_height=SolverWeights(w_clay=0.0, w_grad=0.0, w_silhouette=0.0, w_landmark=0.0, w_laplacian=1.0, w_rigidity=1.0, w_tangent=0.0, w_damping=1.0),
        )
        res_n = fit_shape_from_clay(mesh_base, neutral_obs, rig_clay, config=cfg_n, subject_id=3, initial_light_params=lp_clay)
        raw_dn = res_n.d_cage_mm.copy()
        # Restrict strictly to skin vertices (keep eyes, teeth, tongue & eye-socket clearance exact!).
        eye_d = np.hypot(np.abs(pos[:, 0]) - 31.0, pos[:, 1] - 302.0)
        safe = (cage["tissue"] == 0).astype(np.float64) * _smoothstep(11.0, 18.0, eye_d)
        raw_dn *= safe[:, None]
        raw_dn = _laplacian_smooth(raw_dn, lap, iters=2, lam=0.35)
        raw_dn = np.clip(raw_dn, -3.5, 3.5)
        guarded_n = apply_eye_globe_guard(pos + raw_dn, pos, cage["exterior"], cage["tissue"], clear_mm=LURTZ_EYE_CLEAR_MM)
        raw_dn = guarded_n - pos
        raw_dn[cage["tissue"] != 0] = 0.0
        n_scale = 1.0
        while n_scale > 0.1 and count_flipped_triangles(pos + n_scale * raw_dn, mesh_base)[0] > 0:
            n_scale *= 0.85
        if count_flipped_triangles(pos + n_scale * raw_dn, mesh_base)[0] == 0:
            d_neutral = n_scale * raw_dn
        print(
            f"  Neutral clay delta max={float(np.linalg.norm(d_neutral, axis=1).max()):.3f} mm, "
            f"flipped={count_flipped_triangles(pos + d_neutral, mesh_base)[0]}, "
            f"eye_clear={min_eye_clearance_mm(pos + d_neutral, pos, cage['exterior'], cage['tissue']):.3f} mm"
        )

    # 2. Build all 4 distilled theatrical expressions (neutral, snarl, howl, yell) with clay residual refinement!
    print("[lurtz-distill] (b) Building 4 theatrical expression delta tables (neutral, snarl, howl, yell) ...")
    header_params: List[Tuple[float, float, float, float]] = []
    deltas_out: List[np.ndarray] = []
    wrinkles_out: List[np.ndarray] = []
    expr_stats: Dict[str, Any] = {}

    # Check triangle flips strictly on exterior visible skin (inner mouth-sock stretches freely on wide howl/yell).
    ext_tri_mask = cage["exterior"][tris].all(axis=1) & (cage["tissue"][tris] == 0).all(axis=1)
    mesh_ext = SubdivisionMesh(
        cage_vertices=pos,
        refined_triangles=tris[ext_tri_mask],
        subdivision_matrix=S_id,
        cage_triangles=tris[ext_tri_mask],
    )

    for e_idx, ename in enumerate(LURTZ_EXPR_NAMES):
        d_prior, gape_mm, brow_frown, wrinkle_boost = _anatomical_expression_prior(
            pos, cage["jaw_w"], cage["tissue"], cage["exterior"], cage["lip_ring"], ename
        )
        d_tot = d_neutral + d_prior

        # Refine each expression subtly against its own pixel-locked clay target (`lurtz_expr_<name>_clay.png`).
        epath = targets_dir / f"lurtz_expr_{ename}_clay.png"
        clay_refined_mm = 0.0
        if epath.is_file():
            rgb_e = _load_rgb01(epath)
            m_e = _foreground_mask(rgb_e, thr=0.028)
            lin_e = _srgb_to_linear(rgb_e) @ luma_w
            excl_e = (~m_e) | (lin_e < 0.015)
            excl_e[int(0.74 * lin_e.shape[0]) :, :] = True
            obs_e = ClayViewObservation(camera=cam_0, target_clay=lin_e, target_mask=m_e, exclude_mask=excl_e).resized(fit_size)
            mesh_e = SubdivisionMesh(cage_vertices=pos + d_tot, refined_triangles=tris, subdivision_matrix=S_id, cage_triangles=tris)
            cfg_e = ClayFitConfig(
                pyramid_sizes=(min(128, fit_size), fit_size, fit_size),
                max_outer_iters_per_stage=max(3, max_iters - 2),
                cg_max_iters=28,
                cg_tol=3.5e-3,
                fit_nuisance_lighting=True,
                use_mvs_term=False,
                max_sparse_local=0,
                weights_stage0=SolverWeights(w_clay=2.0, w_grad=1.5, w_silhouette=0.25, w_landmark=0.0, w_laplacian=0.22, w_rigidity=0.12, w_tangent=2.4, w_damping=0.025),
                weights_stage1=SolverWeights(w_clay=2.4, w_grad=1.8, w_silhouette=0.20, w_landmark=0.0, w_laplacian=0.16, w_rigidity=0.08, w_tangent=2.0, w_damping=0.016),
                weights_stage2_height=SolverWeights(w_clay=0.0, w_grad=0.0, w_silhouette=0.0, w_landmark=0.0, w_laplacian=1.0, w_rigidity=1.0, w_tangent=0.0, w_damping=1.0),
            )
            res_e = fit_shape_from_clay(mesh_e, [obs_e], rig_clay, config=cfg_e, subject_id=3, initial_light_params=lp_clay)
            eye_d = np.hypot(np.abs(pos[:, 0]) - 31.0, pos[:, 1] - 302.0)
            safe = (cage["tissue"] == 0).astype(np.float64) * _smoothstep(11.0, 18.0, eye_d)
            d_ref = _laplacian_smooth(res_e.d_cage_mm * safe[:, None], lap, iters=2, lam=0.35)
            d_ref = np.clip(d_ref, -2.5, 2.5)
            # Backtrack clay refinement so wide expressions (e.g. howl/yell) keep max flip-free detail.
            for r_scale in (1.0, 0.75, 0.5, 0.25, 0.125):
                cand = apply_eye_globe_guard(
                    pos + d_tot + r_scale * d_ref, pos, cage["exterior"], cage["tissue"], clear_mm=LURTZ_EYE_CLEAR_MM
                )
                cand[cage["tissue"] != 0] = pos[cage["tissue"] != 0]
                if count_flipped_triangles(cand, mesh_ext)[0] == 0:
                    d_tot = cand - pos
                    clay_refined_mm = float(np.linalg.norm(r_scale * d_ref, axis=1).max())
                    break

        # Smooth slightly on skin, enforce >= 0.15 mm eye clearance & 0 exterior flipped triangles!
        d_tot = _laplacian_smooth(d_tot, lap, iters=1, lam=0.20)
        d_tot[cage["tissue"] != 0] = 0.0
        scale_ok = 1.0
        while scale_ok > 0.1:
            cand = apply_eye_globe_guard(
                pos + scale_ok * d_tot, pos, cage["exterior"], cage["tissue"], clear_mm=LURTZ_EYE_CLEAR_MM
            )
            cand[cage["tissue"] != 0] = pos[cage["tissue"] != 0]
            if count_flipped_triangles(cand, mesh_ext)[0] == 0:
                d_tot = cand - pos
                break
            scale_ok *= 0.85
        d_tot[cage["tissue"] != 0] = 0.0
        posed = pos + d_tot
        flipped = int(count_flipped_triangles(posed, mesh_ext)[0])
        eye_clear_mm = min_eye_clearance_mm(posed, pos, cage["exterior"], cage["tissue"])

        # Per-vertex compression wrinkle + platysma neck cord tension [0..1].
        neck_cord_gain = 3.2 if ename == "howl" else (2.8 if ename == "yell" else (1.1 if ename == "snarl" else 0.0))
        wrinkle_u = compute_wrinkle_tension(pos, posed, edges, cage["tissue"], wrinkle_boost, neck_cord_gain=neck_cord_gain)

        header_params.append((gape_mm, brow_frown, LURTZ_EXPR_SCALE_MM, wrinkle_boost))
        deltas_out.append(d_tot)
        wrinkles_out.append(wrinkle_u)

        disp_mag = np.linalg.norm(d_tot, axis=1)
        expr_stats[ename] = {
            "expr_id": e_idx,
            "gape_mm": float(gape_mm),
            "brow_frown_gain": float(brow_frown),
            "wrinkle_boost": float(wrinkle_boost),
            "disp_p95_mm": float(np.percentile(disp_mag, 95.0)),
            "disp_max_mm": float(np.max(disp_mag)),
            "wrinkle_p95": float(np.percentile(wrinkle_u, 95.0)),
            "clay_refined_max_mm": clay_refined_mm,
            "flipped_triangles": flipped,
            "min_eye_clearance_mm": float(eye_clear_mm),
        }
        print(
            f"  expr[{e_idx}] {ename:8s}: gape={gape_mm:4.1f} mm, p95={expr_stats[ename]['disp_p95_mm']:.2f} mm, "
            f"max={expr_stats[ename]['disp_max_mm']:.2f} mm, wr_p95={expr_stats[ename]['wrinkle_p95']:.2f}, "
            f"clay_ref={clay_refined_mm:.2f} mm, eye_clr={eye_clear_mm:.3f} mm, flipped={flipped}"
        )

    expr_blob = pack_expr_deltas(header_params, deltas_out, wrinkles_out, scale_mm=LURTZ_EXPR_SCALE_MM)
    expr_path = tables_dir / "ExprDeltas.bin"
    expr_path.write_bytes(expr_blob)

    # 3. Project Lurtz PhotoSkin++ 256x256 warpaint + weathered hide + 7-view scar relief field.
    print("[lurtz-distill] (c) Distilling 256x256 LurtzSkin256.bin (262,144 B packed u32: paint + hide + clay relief) ...")
    skin_field = _extract_lurtz_skin_field(pos + d_neutral, tris, cage["tissue"], targets_dir, raster_size=raster_size)
    skin_packed = pack_lurtz_skin_u32(skin_field)
    skin_blob = skin_packed.tobytes()
    assert len(skin_blob) == LURTZ_SKIN_BYTES, f"Expected {LURTZ_SKIN_BYTES} B, got {len(skin_blob)} B"
    skin_path = tables_dir / "LurtzSkin256.bin"
    skin_path.write_bytes(skin_blob)

    stats = {
        "hero_id": "lurtz",
        "version": "v6",
        "elapsed_s": round(time.time() - t0, 2),
        "vertices": n_v,
        "neutral_clay_views": len(neutral_obs),
        "expressions": expr_stats,
        "outputs": {
            "ExprDeltas": {
                "path": str(expr_path),
                "bytes": len(expr_blob),
                "zlib_bytes": len(zlib.compress(expr_blob, 9)),
                "sha256": hashlib.sha256(expr_blob).hexdigest(),
            },
            "LurtzSkin256": {
                "path": str(skin_path),
                "dim": LURTZ_SKIN_DIM,
                "encoding": "u32_r8unorm_gba8snorm",
                "scales": {
                    "g_d_mel": LURTZ_SKIN_MEL_SCALE,
                    "b_d_red": LURTZ_SKIN_RED_SCALE,
                    "a_relief": LURTZ_SKIN_RELIEF_SCALE,
                },
                "bytes": len(skin_blob),
                "zlib_bytes": len(zlib.compress(skin_blob, 9)),
                "sha256": hashlib.sha256(skin_blob).hexdigest(),
                "paint_coverage_mean": float(np.mean(skin_field[..., 0])),
                "paint_coverage_max": float(np.max(skin_field[..., 0])),
                "hide_d_mel_range": [float(skin_field[..., 1].min()), float(skin_field[..., 1].max())],
                "hide_d_red_range": [float(skin_field[..., 2].min()), float(skin_field[..., 2].max())],
                "clay_relief_range": [float(skin_field[..., 3].min()), float(skin_field[..., 3].max())],
            },
        },
    }
    stats_path = targets_dir.parent / "lurtz_distill_stats.json"
    stats_path.write_text(json.dumps(stats, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    print(
        f"[lurtz-distill] DONE in {stats['elapsed_s']}s: "
        f"ExprDeltas={stats['outputs']['ExprDeltas']['zlib_bytes']} B zlib, "
        f"LurtzSkin256={stats['outputs']['LurtzSkin256']['bytes']} B raw / {stats['outputs']['LurtzSkin256']['zlib_bytes']} B zlib"
    )
    return stats


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=Path("/Users/nicholasbardy/git/loft"))
    parser.add_argument("--targets-dir", type=Path, default=None)
    parser.add_argument("--tables-dir", type=Path, default=None)
    parser.add_argument("--fit-size", type=int, default=256)
    parser.add_argument("--max-iters", type=int, default=5)
    parser.add_argument("--raster-size", type=int, default=640)
    args = parser.parse_args(argv)

    targets_dir = args.targets_dir or (args.asset_root / "out/photoskin_lurtz/targets")
    tables_dir = args.tables_dir or (args.asset_root / "out/lurtz_hero/tables")
    run_lurtz_distill(
        asset_root=args.asset_root,
        targets_dir=targets_dir,
        tables_dir=tables_dir,
        fit_size=args.fit_size,
        max_iters=args.max_iters,
        raster_size=args.raster_size,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
