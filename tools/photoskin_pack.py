#!/usr/bin/env python3
"""Loft PhotoSkin++ Stage 2: Binary container packer, Nobody decoder & tile-bin builder.

Strictly enforces the <= 506,000 B (494.14 KiB < 500 KiB) per-hero container cap,
16-byte section alignment, CRC32 integrity checksums, exact 6-byte mark bit-packing:
  [0..12)  12-bit U
  [12..24) 12-bit V
  [24..30) 6-bit half-turn orientation [0..pi)
  [30..34) 4-bit size pair (iv << 2 | ib)
  [34..40) 6-bit gain0 (p)
  [40..46) 6-bit gain1 (q)
  [46..48) 2-bit class
exact Nobody ``ogrencikur.ts`` / ``ogrenci.ts`` / ``ortaharita.ts`` decoder compatibility,
deterministic 128x128 tile binning (16x16 texels/tile at 2048x2048), and GPU buffer packing
for ``stdlib/skin/photoskin_splat.wgsl``.
"""

from __future__ import annotations

import json
import math
import re
import struct
import zlib
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np

# ---------------------------------------------------------------------------
# Shipping budget constants (exact ledger from 05_how_nobody_was_made... §3)
# ---------------------------------------------------------------------------
CONTAINER_MAGIC = b"LPSKPP01"
CONTAINER_VERSION = 1
SECTION_ALIGN = 16
MAX_CONTAINER_BYTES = 506_000  # 494.14 KiB < 500 KiB (6,000 B headroom to 512,000 B)

SEC_CAGE = 1
SEC_HEIGHTS = 2
SEC_SPARSE_XYZ = 3
SEC_MATERIAL = 4
SEC_RELIEF = 5
SEC_PIGMENT = 6
SEC_GROOM = 7
SEC_WRAP = 8

OFFSET_HEADER = 0
CAP_HEADER = 4_096
OFFSET_CAGE = 4_096
CAP_CAGE = 84_368
OFFSET_HEIGHTS = 88_464
CAP_HEIGHTS = 70_960
MAX_REFINED_HEIGHTS = 70_956
OFFSET_SPARSE_XYZ = 159_424
CAP_SPARSE_XYZ = 16_384
MAX_SPARSE_XYZ = 2_048
OFFSET_MATERIAL = 175_808
CAP_MATERIAL = 64_896  # 104 * 104 * 6 bytes
OFFSET_RELIEF = 240_704
CAP_RELIEF = 72_000  # 12,000 * 6 bytes
MAX_RELIEF_MARKS = 12_000
OFFSET_PIGMENT = 312_704
CAP_PIGMENT = 103_184  # 17,196 * 6 = 103,176 padded to 16 B -> 103,184
MAX_PIGMENT_MARKS = 17_196
OFFSET_GROOM = 415_888
CAP_GROOM = 65_536
OFFSET_WRAP = 481_424
CAP_WRAP = 24_576

assert OFFSET_HEADER + CAP_HEADER == OFFSET_CAGE
assert OFFSET_CAGE + CAP_CAGE == OFFSET_HEIGHTS
assert OFFSET_HEIGHTS + CAP_HEIGHTS == OFFSET_SPARSE_XYZ
assert OFFSET_SPARSE_XYZ + CAP_SPARSE_XYZ == OFFSET_MATERIAL
assert OFFSET_MATERIAL + CAP_MATERIAL == OFFSET_RELIEF
assert OFFSET_RELIEF + CAP_RELIEF == OFFSET_PIGMENT
assert OFFSET_PIGMENT + CAP_PIGMENT == OFFSET_GROOM
assert OFFSET_GROOM + CAP_GROOM == OFFSET_WRAP
assert OFFSET_WRAP + CAP_WRAP == MAX_CONTAINER_BYTES

SECTION_LAYOUT = (
    (SEC_CAGE, OFFSET_CAGE, CAP_CAGE),
    (SEC_HEIGHTS, OFFSET_HEIGHTS, CAP_HEIGHTS),
    (SEC_SPARSE_XYZ, OFFSET_SPARSE_XYZ, CAP_SPARSE_XYZ),
    (SEC_MATERIAL, OFFSET_MATERIAL, CAP_MATERIAL),
    (SEC_RELIEF, OFFSET_RELIEF, CAP_RELIEF),
    (SEC_PIGMENT, OFFSET_PIGMENT, CAP_PIGMENT),
    (SEC_GROOM, OFFSET_GROOM, CAP_GROOM),
    (SEC_WRAP, OFFSET_WRAP, CAP_WRAP),
)
SECTION_CAPS = {sid: cap for sid, _, cap in SECTION_LAYOUT}

BYTES_PER_MARK = 6
FIELD_DIM = 104
FIELD_CHANNELS = 6
DEFAULT_CHART_MM = 400.0
DEFAULT_ATLAS_DIM = 2048
DEFAULT_TILE_SIZE = 16
DEFAULT_FIELD_BOX = (0.20, 0.27, 0.60, 0.60)

# Fixed binary header layout (little-endian, strictly inside 4,096 B).
_HEADER_FMT = (
    "<8sIIII"  # magic(8), version, flags, total_size, section_count
    "fIII"    # chart_mm, atlas_dim, field_dim, field_channels
    "4f"      # field_box (x0, y0, w, h)
    "ffQ"     # height_step_mm, local_step_mm, seed
    "32s32s"  # template_hash, uv_hash
    "IIII"    # relief_count, pigment_count, refined_height_count, sparse_xyz_count
    "4f4f2f"  # kab_sigma, kab_half_len, kab_exp_bounds
    "4f4ff"   # renk_sigma, renk_len_ratio, renk_gain_scale
    "4ff"     # renk_atten_k, renk_atten_long_mul
    "6f6f"    # field_lo, field_hi
    "II"      # payload_crc32, header_crc32
)
_HEADER_SIZE = struct.calcsize(_HEADER_FMT)
_DIR_ENTRY_FMT = "<IIIIIIII"  # sid, offset, stored_size, payload_size, count, reserved_cap, crc32, flags
_DIR_ENTRY_SIZE = struct.calcsize(_DIR_ENTRY_FMT)
assert _HEADER_SIZE + len(SECTION_LAYOUT) * _DIR_ENTRY_SIZE <= CAP_HEADER

# ---------------------------------------------------------------------------
# Nobody alphabet & default age-58 codebook
# ---------------------------------------------------------------------------
B64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
_B64_LUT = np.full(128, 255, dtype=np.uint8)
for _i, _ch in enumerate(B64_ALPHABET):
    _B64_LUT[ord(_ch)] = _i


@dataclass(frozen=True)
class MarkCodebook:
    """Section-specific codebooks matching Nobody ogrencikur.ts exactly."""

    kab_sigma: tuple[float, float, float, float] = (0.30, 0.50, 0.85, 1.45)
    kab_half_len: tuple[float, float, float, float] = (1.30, 2.40, 4.40, 8.00)
    kab_exp_bounds: tuple[float, float] = (-4.4622, -1.3866)
    renk_sigma: tuple[float, float, float, float] = (0.28, 0.45, 0.80, 1.50)
    renk_len_ratio: tuple[float, float, float, float] = (2.65, 5.50, 13.00, 0.00)
    renk_gain_scale: float = 1.0606
    renk_atten_k: tuple[float, float, float, float] = (0.45, 0.70, 1.35, 1.50)
    renk_atten_long_mul: float = 0.70

    def validate(self) -> None:
        all_vals = (
            list(self.kab_sigma)
            + list(self.kab_half_len)
            + list(self.kab_exp_bounds)
            + list(self.renk_sigma)
            + list(self.renk_len_ratio)
            + [self.renk_gain_scale]
            + list(self.renk_atten_k)
            + [self.renk_atten_long_mul]
        )
        for v in all_vals:
            if not math.isfinite(v):
                raise ValueError(f"Non-finite codebook value: {v}")
        if any(s <= 0.0 for s in self.kab_sigma) or any(s <= 0.0 for s in self.renk_sigma):
            raise ValueError("Codebook sigma entries must be positive")
        if any(length <= 0.0 for length in self.kab_half_len):
            raise ValueError("Codebook kab half-lengths must be positive")


DEFAULT_CODEBOOK = MarkCodebook()
DEFAULT_FIELD_LO = (-0.9, -0.9, -0.315, 0.0, 0.0, 0.10)
DEFAULT_FIELD_HI = (0.9, 0.9, 0.315, 1.20, 1.25, 0.90)


@dataclass
class PhotoSkinContainer:
    """In-memory representation of a versioned PhotoSkin++ binary hero archive."""

    cage_bytes: bytes = b""
    refined_heights: np.ndarray = field(default_factory=lambda: np.zeros((0,), dtype=np.int8))
    sparse_xyz: np.ndarray = field(default_factory=lambda: np.zeros((0,), dtype=np.uint64))
    material_field: np.ndarray = field(
        default_factory=lambda: np.zeros((FIELD_DIM, FIELD_DIM, FIELD_CHANNELS), dtype=np.uint8)
    )
    relief_marks: bytes = b""
    relief_count: int = 0
    pigment_marks: bytes = b""
    pigment_count: int = 0
    groom_bytes: bytes = b""
    wrap_bytes: bytes = b""

    flags: int = 0
    chart_mm: float = DEFAULT_CHART_MM
    atlas_dim: int = DEFAULT_ATLAS_DIM
    field_dim: int = FIELD_DIM
    field_channels: int = FIELD_CHANNELS
    field_box: tuple[float, float, float, float] = DEFAULT_FIELD_BOX
    height_step_mm: float = 0.02
    local_step_mm: float = 0.001
    seed: int = 0
    template_hash: bytes = b"\x00" * 32
    uv_hash: bytes = b"\x00" * 32
    codebook: MarkCodebook = field(default_factory=MarkCodebook)
    field_lo: tuple[float, float, float, float, float, float] = DEFAULT_FIELD_LO
    field_hi: tuple[float, float, float, float, float, float] = DEFAULT_FIELD_HI

    def dequantize_material_field(self) -> np.ndarray:
        lo = np.asarray(self.field_lo, dtype=np.float32)
        hi = np.asarray(self.field_hi, dtype=np.float32)
        return lo + (self.material_field.astype(np.float32) / 255.0) * (hi - lo)

    @staticmethod
    def quantize_material_field(
        field_f32: np.ndarray,
        lo: tuple[float, float, float, float, float, float] = DEFAULT_FIELD_LO,
        hi: tuple[float, float, float, float, float, float] = DEFAULT_FIELD_HI,
    ) -> np.ndarray:
        arr = np.asarray(field_f32, dtype=np.float64)
        if arr.ndim != 3 or arr.shape[2] != FIELD_CHANNELS:
            raise ValueError(f"Expected (dim, dim, 6) material field, got {arr.shape}")
        if not np.all(np.isfinite(arr)):
            raise ValueError("Non-finite values in material field")
        lo_a = np.asarray(lo, dtype=np.float64)
        hi_a = np.asarray(hi, dtype=np.float64)
        span = np.maximum(hi_a - lo_a, 1e-12)
        q = np.clip(np.round(((arr - lo_a) / span) * 255.0), 0, 255).astype(np.uint8)
        return q


@dataclass
class TileBins:
    """Deterministic CSR tile index tables for single-writer-per-texel GPU splatting."""

    atlas_dim: int
    tile_size: int
    tiles_per_axis: int
    offsets: np.ndarray  # uint32 (tiles_per_axis^2 + 1,)
    indices: np.ndarray  # uint32 (total_refs,) sorted ascending per tile


# ---------------------------------------------------------------------------
# 6-byte mark bit packing & sparse XYZ packing
# ---------------------------------------------------------------------------
def canonicalize_half_turn(dx: float, dy: float, odd_gain: float) -> tuple[float, float, float]:
    """Fold direction into [0, pi); reverse odd_gain if direction flips by pi."""
    if dy < 0.0 or (dy == 0.0 and dx < 0.0):
        return -dx, -dy, -odd_gain
    return dx, dy, odd_gain


def pack_mark_u48(
    u12: int,
    v12: int,
    theta6: int,
    size4: int,
    g0_6: int,
    g1_6: int,
    cls2: int,
) -> bytes:
    """Pack a single mark into 6 little-endian bytes (48 bits)."""
    if not (0 <= u12 <= 0xFFF):
        raise ValueError(f"u12 out of range: {u12}")
    if not (0 <= v12 <= 0xFFF):
        raise ValueError(f"v12 out of range: {v12}")
    if not (0 <= theta6 <= 0x3F):
        raise ValueError(f"theta6 out of range: {theta6}")
    if not (0 <= size4 <= 0xF):
        raise ValueError(f"size4 out of range: {size4}")
    if not (0 <= g0_6 <= 0x3F):
        raise ValueError(f"g0_6 out of range: {g0_6}")
    if not (0 <= g1_6 <= 0x3F):
        raise ValueError(f"g1_6 out of range: {g1_6}")
    if not (0 <= cls2 <= 0x3):
        raise ValueError(f"cls2 out of range: {cls2}")
    word = (
        (u12 & 0xFFF)
        | ((v12 & 0xFFF) << 12)
        | ((theta6 & 0x3F) << 24)
        | ((size4 & 0xF) << 30)
        | ((g0_6 & 0x3F) << 34)
        | ((g1_6 & 0x3F) << 40)
        | ((cls2 & 0x3) << 46)
    )
    return int(word).to_bytes(6, byteorder="little", signed=False)


def unpack_mark_u48(raw6: bytes) -> tuple[int, int, int, int, int, int, int]:
    """Unpack 6 little-endian bytes into (u12, v12, theta6, size4, g0_6, g1_6, cls2)."""
    if len(raw6) != 6:
        raise ValueError(f"Expected 6 bytes, got {len(raw6)}")
    word = int.from_bytes(raw6, byteorder="little", signed=False)
    return (
        word & 0xFFF,
        (word >> 12) & 0xFFF,
        (word >> 24) & 0x3F,
        (word >> 30) & 0xF,
        (word >> 34) & 0x3F,
        (word >> 40) & 0x3F,
        (word >> 46) & 0x3,
    )


def pack_marks(marks: dict[str, np.ndarray] | Any) -> bytes:
    """Vectorized pack of parallel arrays into contiguous 6-byte LE records."""
    if hasattr(marks, "to_dict"):
        d = marks.to_dict()
    else:
        d = marks
    u12 = np.asarray(d["u12"], dtype=np.uint64)
    v12 = np.asarray(d["v12"], dtype=np.uint64)
    t6 = np.asarray(d["theta6"], dtype=np.uint64)
    s4 = np.asarray(d["size4"], dtype=np.uint64)
    g0 = np.asarray(d["g0_6"], dtype=np.uint64)
    g1 = np.asarray(d["g1_6"], dtype=np.uint64)
    c2 = np.asarray(d["cls2"], dtype=np.uint64)
    n = u12.shape[0]
    if n == 0:
        return b""
    if any(arr.shape != (n,) for arr in (v12, t6, s4, g0, g1, c2)):
        raise ValueError("All mark arrays must have identical 1D length")
    if (
        np.any(u12 > 0xFFF)
        or np.any(v12 > 0xFFF)
        or np.any(t6 > 0x3F)
        or np.any(s4 > 0xF)
        or np.any(g0 > 0x3F)
        or np.any(g1 > 0x3F)
        or np.any(c2 > 0x3)
    ):
        raise ValueError("Mark field value exceeds bit-width")
    words = (
        u12
        | (v12 << np.uint64(12))
        | (t6 << np.uint64(24))
        | (s4 << np.uint64(30))
        | (g0 << np.uint64(34))
        | (g1 << np.uint64(40))
        | (c2 << np.uint64(46))
    ).astype("<u8")
    raw8 = words.view(np.uint8).reshape(n, 8)
    return raw8[:, :6].tobytes()


def unpack_marks(raw: bytes, count: int) -> dict[str, np.ndarray]:
    """Vectorized unpack of `count` 6-byte LE records into parallel arrays."""
    if len(raw) < count * BYTES_PER_MARK:
        raise ValueError(f"Truncated mark buffer: need {count * BYTES_PER_MARK} B, got {len(raw)} B")
    if count == 0:
        return {
            "u12": np.zeros((0,), dtype=np.uint16),
            "v12": np.zeros((0,), dtype=np.uint16),
            "theta6": np.zeros((0,), dtype=np.uint8),
            "size4": np.zeros((0,), dtype=np.uint8),
            "g0_6": np.zeros((0,), dtype=np.uint8),
            "g1_6": np.zeros((0,), dtype=np.uint8),
            "cls2": np.zeros((0,), dtype=np.uint8),
        }
    b6 = np.frombuffer(raw, dtype=np.uint8, count=count * 6).reshape(count, 6)
    b8 = np.zeros((count, 8), dtype=np.uint8)
    b8[:, :6] = b6
    words = b8.view("<u8").reshape(count)
    return {
        "u12": (words & np.uint64(0xFFF)).astype(np.uint16),
        "v12": ((words >> np.uint64(12)) & np.uint64(0xFFF)).astype(np.uint16),
        "theta6": ((words >> np.uint64(24)) & np.uint64(0x3F)).astype(np.uint8),
        "size4": ((words >> np.uint64(30)) & np.uint64(0xF)).astype(np.uint8),
        "g0_6": ((words >> np.uint64(34)) & np.uint64(0x3F)).astype(np.uint8),
        "g1_6": ((words >> np.uint64(40)) & np.uint64(0x3F)).astype(np.uint8),
        "cls2": ((words >> np.uint64(46)) & np.uint64(0x3)).astype(np.uint8),
    }


def decode_marks(
    kind: str,
    marks: dict[str, np.ndarray],
    *,
    codebook: MarkCodebook = DEFAULT_CODEBOOK,
    chart_mm: float = DEFAULT_CHART_MM,
) -> np.ndarray:
    """Decode packed mark arrays to (N, 8) float32 [cx, cy, dx, dy, sigma, L, g0, g1]."""
    if kind not in ("kab", "renk"):
        raise ValueError(f"Unknown mark kind: {kind}")
    u12 = np.asarray(marks["u12"], dtype=np.float64)
    v12 = np.asarray(marks["v12"], dtype=np.float64)
    t6 = np.asarray(marks["theta6"], dtype=np.float64)
    s4 = np.asarray(marks["size4"], dtype=np.int64)
    p = np.asarray(marks["g0_6"], dtype=np.float64)
    q = np.asarray(marks["g1_6"], dtype=np.float64)
    n = u12.shape[0]
    if n == 0:
        return np.zeros((0, 8), dtype=np.float32)

    cx = ((u12 + 0.5) / 4096.0) * chart_mm
    cy = ((v12 + 0.5) / 4096.0) * chart_mm
    theta = (t6 / 64.0) * math.pi
    dx = np.cos(theta)
    dy = np.sin(theta)
    iv = s4 >> 2
    ib = s4 & 3

    if kind == "kab":
        sv = np.asarray(codebook.kab_sigma, dtype=np.float64)
        bu = np.asarray(codebook.kab_half_len, dtype=np.float64)
        e0, e1 = codebook.kab_exp_bounds
        sigma = sv[iv]
        half_len = bu[ib]
        mag = np.exp(e0 + (p / 27.0) * (e1 - e0))
        phi = (q / 24.0) * (2.0 * math.pi)
        g0 = mag * np.cos(phi)
        g1 = mag * np.sin(phi)
    else:
        rsv = np.asarray(codebook.renk_sigma, dtype=np.float64)
        rb = np.asarray(codebook.renk_len_ratio, dtype=np.float64)
        ak = np.asarray(codebook.renk_atten_k, dtype=np.float64)
        sigma = rsv[iv]
        half_len = sigma * rb[ib]
        a = ((p - 31.0) / 31.0) * codebook.renk_gain_scale
        b = ((q - 31.0) / 31.0) * codebook.renk_gain_scale
        guc = np.clip((np.abs(8.4 * a + 8.0 * b) - 2.5) / 4.0, 0.0, 1.0)
        k = ak[iv].copy()
        k = np.where((ib > 0) & (iv < 2), k * codebook.renk_atten_long_mul, k)
        sr = guc + (1.0 - guc) * k
        g0 = a * sr
        g1 = b * sr

    out = np.stack([cx, cy, dx, dy, sigma, half_len, g0, g1], axis=-1)
    return out.astype(np.float32)


def pack_sparse_xyz(
    vertex_idx: int,
    dx_mm: float,
    dy_mm: float,
    dz_mm: float,
    flags: int = 0,
    step_mm: float = 0.001,
) -> int:
    """Pack sparse correction: 17b vertex index + 3x15b signed int + 2b flags (64b).

    Raises ValueError on saturation or invalid index/flag range.
    """
    if not (0 <= vertex_idx < (1 << 17)):
        raise ValueError(f"vertex_idx out of 17-bit range: {vertex_idx}")
    if not (0 <= flags <= 3):
        raise ValueError(f"flags out of 2-bit range: {flags}")
    if not (math.isfinite(dx_mm) and math.isfinite(dy_mm) and math.isfinite(dz_mm)) or step_mm <= 0.0:
        raise ValueError("Non-finite sparse XYZ delta or non-positive step")
    qi = [int(round(v / step_mm)) for v in (dx_mm, dy_mm, dz_mm)]
    for axis, val in zip("xyz", qi):
        if val < -16384 or val > 16383:
            raise ValueError(f"Sparse XYZ {axis} delta saturates 15-bit signed range: {val}")
    return (
        (vertex_idx & 0x1FFFF)
        | ((qi[0] & 0x7FFF) << 17)
        | ((qi[1] & 0x7FFF) << 32)
        | ((qi[2] & 0x7FFF) << 47)
        | ((flags & 0x3) << 62)
    )


def unpack_sparse_xyz(word: int, step_mm: float = 0.001) -> tuple[int, float, float, float, int]:
    """Unpack 64-bit sparse XYZ correction."""
    w = int(word)
    vidx = w & 0x1FFFF

    def _s15(shift: int) -> int:
        raw = (w >> shift) & 0x7FFF
        return raw - 0x8000 if (raw & 0x4000) else raw

    return (
        vidx,
        _s15(17) * step_mm,
        _s15(32) * step_mm,
        _s15(47) * step_mm,
        (w >> 62) & 0x3,
    )


# ---------------------------------------------------------------------------
# Binary container encode / decode with strict validation
# ---------------------------------------------------------------------------
def _pad16(data: bytes) -> bytes:
    rem = len(data) % SECTION_ALIGN
    return data if rem == 0 else data + b"\x00" * (SECTION_ALIGN - rem)


def encode_container(container: PhotoSkinContainer, *, fixed_budget: bool = True) -> bytes:
    """Serialize PhotoSkinContainer into little-endian bytes (strictly <= 506,000 B)."""
    container.codebook.validate()
    if not math.isfinite(container.chart_mm) or container.chart_mm <= 0.0:
        raise ValueError(f"Invalid chart_mm: {container.chart_mm}")
    if container.atlas_dim <= 0 or container.field_dim <= 0 or container.field_channels != FIELD_CHANNELS:
        raise ValueError("Invalid atlas/field dimensions")
    if any(not math.isfinite(v) for v in container.field_box) or container.field_box[2] <= 0.0 or container.field_box[3] <= 0.0:
        raise ValueError(f"Invalid field_box: {container.field_box}")
    if not math.isfinite(container.height_step_mm) or container.height_step_mm <= 0.0:
        raise ValueError("Invalid height_step_mm")
    if not math.isfinite(container.local_step_mm) or container.local_step_mm <= 0.0:
        raise ValueError("Invalid local_step_mm")
    if len(container.template_hash) != 32 or len(container.uv_hash) != 32:
        raise ValueError("template_hash and uv_hash must be 32 bytes each")
    if len(container.field_lo) != FIELD_CHANNELS or len(container.field_hi) != FIELD_CHANNELS:
        raise ValueError("field_lo and field_hi must have 6 entries")
    if any(not math.isfinite(v) for v in (*container.field_lo, *container.field_hi)):
        raise ValueError("Non-finite field_lo/field_hi")

    heights = np.asarray(container.refined_heights, dtype=np.int8)
    if heights.ndim != 1 or heights.shape[0] > MAX_REFINED_HEIGHTS:
        raise ValueError(f"refined_heights count {heights.shape} exceeds max {MAX_REFINED_HEIGHTS}")
    sxyz = np.asarray(container.sparse_xyz, dtype="<u8")
    if sxyz.ndim != 1 or sxyz.shape[0] > MAX_SPARSE_XYZ:
        raise ValueError(f"sparse_xyz count {sxyz.shape} exceeds max {MAX_SPARSE_XYZ}")
    mat = np.asarray(container.material_field, dtype=np.uint8)
    if mat.shape != (container.field_dim, container.field_dim, container.field_channels):
        raise ValueError(f"material_field shape {mat.shape} mismatch")
    if container.relief_count > MAX_RELIEF_MARKS or len(container.relief_marks) != container.relief_count * BYTES_PER_MARK:
        raise ValueError("Invalid relief_marks length/count")
    if container.pigment_count > MAX_PIGMENT_MARKS or len(container.pigment_marks) != container.pigment_count * BYTES_PER_MARK:
        raise ValueError("Invalid pigment_marks length/count")

    payloads = [
        (SEC_CAGE, container.cage_bytes, len(container.cage_bytes)),
        (SEC_HEIGHTS, heights.tobytes(), int(heights.shape[0])),
        (SEC_SPARSE_XYZ, sxyz.tobytes(), int(sxyz.shape[0])),
        (SEC_MATERIAL, mat.tobytes(), int(container.field_dim * container.field_dim)),
        (SEC_RELIEF, container.relief_marks, container.relief_count),
        (SEC_PIGMENT, container.pigment_marks, container.pigment_count),
        (SEC_GROOM, container.groom_bytes, len(container.groom_bytes)),
        (SEC_WRAP, container.wrap_bytes, len(container.wrap_bytes)),
    ]

    dir_entries: list[bytes] = []
    chunks: list[bytes] = []
    cursor = CAP_HEADER
    for (sid, fixed_off, cap), (_, raw, count) in zip(SECTION_LAYOUT, payloads):
        if len(raw) > cap:
            raise ValueError(f"Section {sid} payload ({len(raw)} B) exceeds reserved cap ({cap} B)")
        padded = _pad16(raw)
        if fixed_budget:
            off = fixed_off
            stored_size = cap
            stored = raw + b"\x00" * (cap - len(raw))
        else:
            off = cursor
            stored_size = len(padded)
            stored = padded
            cursor += stored_size
        sec_crc = zlib.crc32(raw) & 0xFFFFFFFF
        dir_entries.append(
            struct.pack(_DIR_ENTRY_FMT, sid, off, stored_size, len(raw), count, cap, sec_crc, 0)
        )
        chunks.append(stored)

    body = b"".join(chunks)
    total_size = CAP_HEADER + len(body)
    if fixed_budget and total_size != MAX_CONTAINER_BYTES:
        raise ValueError(f"Fixed budget size mismatch: {total_size} != {MAX_CONTAINER_BYTES}")
    if total_size > MAX_CONTAINER_BYTES:
        raise ValueError(f"Container size {total_size} B exceeds hard cap {MAX_CONTAINER_BYTES} B")

    payload_crc = zlib.crc32(body) & 0xFFFFFFFF
    cb = container.codebook

    def _pack_hdr(hdr_crc: int) -> bytes:
        return struct.pack(
            _HEADER_FMT,
            CONTAINER_MAGIC,
            CONTAINER_VERSION,
            container.flags,
            total_size,
            len(SECTION_LAYOUT),
            container.chart_mm,
            container.atlas_dim,
            container.field_dim,
            container.field_channels,
            *container.field_box,
            container.height_step_mm,
            container.local_step_mm,
            container.seed,
            container.template_hash,
            container.uv_hash,
            container.relief_count,
            container.pigment_count,
            int(heights.shape[0]),
            int(sxyz.shape[0]),
            *cb.kab_sigma,
            *cb.kab_half_len,
            *cb.kab_exp_bounds,
            *cb.renk_sigma,
            *cb.renk_len_ratio,
            cb.renk_gain_scale,
            *cb.renk_atten_k,
            cb.renk_atten_long_mul,
            *container.field_lo,
            *container.field_hi,
            payload_crc,
            hdr_crc,
        )

    dir_bytes = b"".join(dir_entries)
    hdr_zero = _pack_hdr(0) + dir_bytes
    hdr_zero_padded = hdr_zero + b"\x00" * (CAP_HEADER - len(hdr_zero))
    hdr_crc = zlib.crc32(hdr_zero_padded) & 0xFFFFFFFF
    hdr_final = _pack_hdr(hdr_crc) + dir_bytes
    hdr_final_padded = hdr_final + b"\x00" * (CAP_HEADER - len(hdr_final))
    return hdr_final_padded + body


def decode_container(data: bytes) -> PhotoSkinContainer:
    """Validate header, offsets, alignment, CRCs, finiteness, and decode container."""
    if len(data) < CAP_HEADER:
        raise ValueError(f"Container too small: {len(data)} B < {CAP_HEADER} B")
    if len(data) > MAX_CONTAINER_BYTES:
        raise ValueError(f"Container exceeds hard cap: {len(data)} B > {MAX_CONTAINER_BYTES} B")

    unpacked = struct.unpack_from(_HEADER_FMT, data, 0)
    idx = 0
    magic = unpacked[idx]; idx += 1
    version = unpacked[idx]; idx += 1
    flags = unpacked[idx]; idx += 1
    total_size = unpacked[idx]; idx += 1
    section_count = unpacked[idx]; idx += 1
    if magic != CONTAINER_MAGIC:
        raise ValueError(f"Invalid magic: {magic!r}")
    if version != CONTAINER_VERSION:
        raise ValueError(f"Unsupported version: {version}")
    if total_size != len(data) or total_size > MAX_CONTAINER_BYTES or (total_size % SECTION_ALIGN) != 0:
        raise ValueError(f"Invalid total_size: {total_size} (len={len(data)})")
    if section_count != len(SECTION_LAYOUT):
        raise ValueError(f"Invalid section_count: {section_count}")

    stored_hdr_crc = unpacked[-1]
    stored_payload_crc = unpacked[-2]
    # Verify header CRC32 with header_crc32 field zeroed.
    crc_off = _HEADER_SIZE - 4
    hdr_check = bytearray(data[:CAP_HEADER])
    hdr_check[crc_off : crc_off + 4] = b"\x00\x00\x00\x00"
    if (zlib.crc32(hdr_check) & 0xFFFFFFFF) != stored_hdr_crc:
        raise ValueError("Header CRC32 mismatch")
    if (zlib.crc32(data[CAP_HEADER:]) & 0xFFFFFFFF) != stored_payload_crc:
        raise ValueError("Payload CRC32 mismatch")

    chart_mm = unpacked[idx]; idx += 1
    atlas_dim = unpacked[idx]; idx += 1
    field_dim = unpacked[idx]; idx += 1
    field_channels = unpacked[idx]; idx += 1
    field_box = tuple(unpacked[idx : idx + 4]); idx += 4
    height_step_mm = unpacked[idx]; idx += 1
    local_step_mm = unpacked[idx]; idx += 1
    seed = unpacked[idx]; idx += 1
    template_hash = unpacked[idx]; idx += 1
    uv_hash = unpacked[idx]; idx += 1
    relief_count = unpacked[idx]; idx += 1
    pigment_count = unpacked[idx]; idx += 1
    refined_count = unpacked[idx]; idx += 1
    sparse_count = unpacked[idx]; idx += 1

    kab_sigma = tuple(unpacked[idx : idx + 4]); idx += 4
    kab_half_len = tuple(unpacked[idx : idx + 4]); idx += 4
    kab_exp_bounds = tuple(unpacked[idx : idx + 2]); idx += 2
    renk_sigma = tuple(unpacked[idx : idx + 4]); idx += 4
    renk_len_ratio = tuple(unpacked[idx : idx + 4]); idx += 4
    renk_gain_scale = unpacked[idx]; idx += 1
    renk_atten_k = tuple(unpacked[idx : idx + 4]); idx += 4
    renk_atten_long_mul = unpacked[idx]; idx += 1
    field_lo = tuple(unpacked[idx : idx + 6]); idx += 6
    field_hi = tuple(unpacked[idx : idx + 6]); idx += 6

    codebook = MarkCodebook(
        kab_sigma=kab_sigma,
        kab_half_len=kab_half_len,
        kab_exp_bounds=kab_exp_bounds,
        renk_sigma=renk_sigma,
        renk_len_ratio=renk_len_ratio,
        renk_gain_scale=renk_gain_scale,
        renk_atten_k=renk_atten_k,
        renk_atten_long_mul=renk_atten_long_mul,
    )
    codebook.validate()
    if any(not math.isfinite(v) for v in (chart_mm, height_step_mm, local_step_mm, *field_box, *field_lo, *field_hi)):
        raise ValueError("Non-finite float in container header")
    if chart_mm <= 0.0 or height_step_mm <= 0.0 or local_step_mm <= 0.0:
        raise ValueError("Header scales must be positive")
    if field_channels != FIELD_CHANNELS or field_dim <= 0 or atlas_dim <= 0:
        raise ValueError("Invalid header dimensions")
    if relief_count > MAX_RELIEF_MARKS or pigment_count > MAX_PIGMENT_MARKS:
        raise ValueError("Mark count exceeds container capacity")
    if refined_count > MAX_REFINED_HEIGHTS or sparse_count > MAX_SPARSE_XYZ:
        raise ValueError("Geometry count exceeds container capacity")

    # Validate section directory BEFORE allocating section arrays.
    ranges: list[tuple[int, int]] = [(0, CAP_HEADER)]
    sections: dict[int, tuple[bytes, int]] = {}
    dir_base = _HEADER_SIZE
    for i in range(section_count):
        sid, off, stored_size, payload_size, count, reserved_cap, sec_crc, _ = struct.unpack_from(
            _DIR_ENTRY_FMT, data, dir_base + i * _DIR_ENTRY_SIZE
        )
        if sid not in SECTION_CAPS or sid in sections:
            raise ValueError(f"Invalid or duplicate section id: {sid}")
        if reserved_cap != SECTION_CAPS[sid]:
            raise ValueError(f"Section {sid} reserved_cap mismatch: {reserved_cap}")
        if (off % SECTION_ALIGN) != 0 or (stored_size % SECTION_ALIGN) != 0:
            raise ValueError(f"Section {sid} is not 16-byte aligned")
        if payload_size > stored_size or stored_size > reserved_cap:
            raise ValueError(f"Section {sid} size exceeds cap")
        end = off + stored_size
        if off < CAP_HEADER or end > total_size:
            raise ValueError(f"Section {sid} out of bounds: [{off}, {end})")
        for r0, r1 in ranges:
            if not (end <= r0 or off >= r1):
                raise ValueError(f"Section {sid} overlaps existing range [{r0}, {r1})")
        ranges.append((off, end))
        raw = data[off : off + payload_size]
        if (zlib.crc32(raw) & 0xFFFFFFFF) != sec_crc:
            raise ValueError(f"Section {sid} CRC32 mismatch")
        sections[sid] = (raw, count)

    mat_raw, _ = sections[SEC_MATERIAL]
    expected_mat = field_dim * field_dim * field_channels
    if len(mat_raw) != expected_mat:
        raise ValueError(f"Material section length {len(mat_raw)} != {expected_mat}")
    h_raw, h_cnt = sections[SEC_HEIGHTS]
    if h_cnt != refined_count or len(h_raw) != refined_count:
        raise ValueError("Refined heights count mismatch")
    s_raw, s_cnt = sections[SEC_SPARSE_XYZ]
    if s_cnt != sparse_count or len(s_raw) != sparse_count * 8:
        raise ValueError("Sparse XYZ count mismatch")
    r_raw, r_cnt = sections[SEC_RELIEF]
    if r_cnt != relief_count or len(r_raw) != relief_count * BYTES_PER_MARK:
        raise ValueError("Relief marks count mismatch")
    p_raw, p_cnt = sections[SEC_PIGMENT]
    if p_cnt != pigment_count or len(p_raw) != pigment_count * BYTES_PER_MARK:
        raise ValueError("Pigment marks count mismatch")

    return PhotoSkinContainer(
        cage_bytes=sections[SEC_CAGE][0],
        refined_heights=np.frombuffer(h_raw, dtype=np.int8).copy(),
        sparse_xyz=np.frombuffer(s_raw, dtype="<u8").copy(),
        material_field=np.frombuffer(mat_raw, dtype=np.uint8).reshape(field_dim, field_dim, field_channels).copy(),
        relief_marks=r_raw,
        relief_count=r_cnt,
        pigment_marks=p_raw,
        pigment_count=p_cnt,
        groom_bytes=sections[SEC_GROOM][0],
        wrap_bytes=sections[SEC_WRAP][0],
        flags=flags,
        chart_mm=chart_mm,
        atlas_dim=atlas_dim,
        field_dim=field_dim,
        field_channels=field_channels,
        field_box=field_box,
        height_step_mm=height_step_mm,
        local_step_mm=local_step_mm,
        seed=seed,
        template_hash=template_hash,
        uv_hash=uv_hash,
        codebook=codebook,
        field_lo=field_lo,
        field_hi=field_hi,
    )


# ---------------------------------------------------------------------------
# Nobody ogrenci.ts / ogrencikur.ts / ortaharita.ts compatibility helpers
# ---------------------------------------------------------------------------
def _chars_to_vals(s: str) -> np.ndarray:
    raw = np.frombuffer(s.encode("ascii"), dtype=np.uint8)
    if np.any(raw >= 128):
        raise ValueError("Non-ASCII character in Nobody symbol stream")
    vals = _B64_LUT[raw]
    if np.any(vals == 255):
        raise ValueError("Invalid symbol in Nobody base64-alphabet stream")
    return vals


def parse_nobody_ts_object(path: str | Path, export_name: str) -> dict[str, Any]:
    """Safely parse a JSON-compatible TypeScript object literal export (no eval)."""
    text = Path(path).read_text(encoding="utf-8")
    pattern = rf"export\s+const\s+{re.escape(export_name)}\b[^=]*=\s*(\{{.*\}}\s*);"
    m = re.search(pattern, text, flags=re.DOTALL)
    if not m:
        raise ValueError(f"Export {export_name} not found in {path}")
    return json.loads(m.group(1))


def decode_nobody_symbol_grid(grid_spec: list[Any]) -> np.ndarray:
    """Decode Nobody 6-bit cumulative delta-encoded square grid."""
    g, lo, hi, text = int(grid_spec[0]), float(grid_spec[1]), float(grid_spec[2]), str(grid_spec[3])
    vals = _chars_to_vals(text)
    if vals.shape[0] != g * g:
        raise ValueError(f"Grid stream length {vals.shape[0]} != {g * g}")
    acc = (np.cumsum(vals.astype(np.uint64)) & np.uint64(63)).astype(np.float64)
    return (lo + (acc / 63.0) * (hi - lo)).reshape(g, g).astype(np.float32)


def eval_bspline_2d(grid: np.ndarray, u: np.ndarray | float, v: np.ndarray | float) -> np.ndarray:
    """Exact cubic B-spline matching ogrencikur.ts and harita.wgsl."""
    arr = np.asarray(grid, dtype=np.float64)
    g = arr.shape[0]
    ua = np.asarray(u, dtype=np.float64)
    va = np.asarray(v, dtype=np.float64)
    x_c = ua * g - 0.5
    y_c = va * g - 0.5
    ix = np.floor(x_c).astype(np.int64)
    iy = np.floor(y_c).astype(np.int64)
    fx = x_c - ix
    fy = y_c - iy

    def _w(f: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        om = 1.0 - f
        f2 = f * f
        f3 = f2 * f
        return (
            om * om * om / 6.0,
            (3.0 * f3 - 6.0 * f2 + 4.0) / 6.0,
            (-3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0) / 6.0,
            f3 / 6.0,
        )

    bx = _w(fx)
    by = _w(fy)
    out = np.zeros(np.broadcast_shapes(ua.shape, va.shape), dtype=np.float64)
    for j in range(4):
        yy = np.clip(iy - 1 + j, 0, g - 1)
        row = np.zeros_like(out)
        for i in range(4):
            xx = np.clip(ix - 1 + i, 0, g - 1)
            row += bx[i] * arr[yy, xx]
        out += by[j] * row
    return out


def eval_bilinear_box(
    grid: np.ndarray,
    box: tuple[float, float, float, float],
    u: float,
    v: float,
) -> float | None:
    """Exact kutuAc bilinear lookup over box=(x0, y0, w, h); None outside box."""
    p = (u - box[0]) / box[2]
    q = (v - box[1]) / box[3]
    if p < 0.0 or p > 1.0 or q < 0.0 or q > 1.0:
        return None
    g = grid.shape[0]
    xc = min(g - 1.001, max(0.0, p * g - 0.5))
    yc = min(g - 1.001, max(0.0, q * g - 0.5))
    i = int(math.floor(xc))
    j = int(math.floor(yc))
    fx = xc - i
    fy = yc - j
    v00 = float(grid[j, i])
    v10 = float(grid[j, i + 1])
    v01 = float(grid[j + 1, i])
    v11 = float(grid[j + 1, i + 1])
    return (v00 * (1.0 - fx) + v10 * fx) * (1.0 - fy) + (v01 * (1.0 - fx) + v11 * fx) * fy


def decode_nobody_atom_symbols(
    kind: str,
    symbols: tuple[int, int, int, int, int, int, int, int] | list[int],
    *,
    codebook: MarkCodebook = DEFAULT_CODEBOOK,
    chart_mm: float = DEFAULT_CHART_MM,
) -> tuple[float, float, float, float, float, float, float, float]:
    """Decode one 8-symbol Nobody record (yh,xh,yl,xl,t,s,p,q) to 8 floats."""
    yh, xh, yl, xl, t, s, p, q = (int(v) for v in symbols)
    marks = {
        "u12": np.array([(xh << 6) | xl], dtype=np.uint16),
        "v12": np.array([(yh << 6) | yl], dtype=np.uint16),
        "theta6": np.array([t], dtype=np.uint8),
        "size4": np.array([s], dtype=np.uint8),
        "g0_6": np.array([p], dtype=np.uint8),
        "g1_6": np.array([q], dtype=np.uint8),
        "cls2": np.array([0], dtype=np.uint8),
    }
    row = decode_marks(kind, marks, codebook=codebook, chart_mm=chart_mm)[0]
    return tuple(float(x) for x in row)  # type: ignore[return-value]


def nobody_stream_to_marks(stream: list[Any], cls_id: int = 0) -> dict[str, np.ndarray]:
    """Convert Nobody's [count, yh, xh, yl, xl, t, s, p, q] stream losslessly to mark arrays."""
    count = int(stream[0])
    yh, xh, yl, xl, t, s, p, q = (_chars_to_vals(str(stream[k])) for k in range(1, 9))
    if any(arr.shape[0] != count for arr in (yh, xh, yl, xl, t, s, p, q)):
        raise ValueError("Nobody atom string lengths do not match header count")
    return {
        "u12": ((xh.astype(np.uint16) << np.uint16(6)) | xl.astype(np.uint16)),
        "v12": ((yh.astype(np.uint16) << np.uint16(6)) | yl.astype(np.uint16)),
        "theta6": t.astype(np.uint8),
        "size4": s.astype(np.uint8),
        "g0_6": p.astype(np.uint8),
        "g1_6": q.astype(np.uint8),
        "cls2": np.full((count,), cls_id & 3, dtype=np.uint8),
    }


def marks_to_nobody_stream(marks: dict[str, np.ndarray]) -> list[Any]:
    """Convert PhotoSkin++ mark arrays back to Nobody's [count, yh, xh, yl, xl, t, s, p, q]."""
    u12 = np.asarray(marks["u12"], dtype=np.uint16)
    v12 = np.asarray(marks["v12"], dtype=np.uint16)
    n = int(u12.shape[0])

    def _enc(arr: np.ndarray) -> str:
        return "".join(B64_ALPHABET[int(x)] for x in arr)

    return [
        n,
        _enc((v12 >> np.uint16(6)) & np.uint16(63)),
        _enc((u12 >> np.uint16(6)) & np.uint16(63)),
        _enc(v12 & np.uint16(63)),
        _enc(u12 & np.uint16(63)),
        _enc(np.asarray(marks["theta6"], dtype=np.uint8) & np.uint8(63)),
        _enc(np.asarray(marks["size4"], dtype=np.uint8) & np.uint8(15)),
        _enc(np.asarray(marks["g0_6"], dtype=np.uint8) & np.uint8(63)),
        _enc(np.asarray(marks["g1_6"], dtype=np.uint8) & np.uint8(63)),
    ]


def container_from_nobody_ts(
    ogrenci_ts_path: str | Path,
    ortaharita_ts_path: str | Path | None = None,
) -> PhotoSkinContainer:
    """Build a PhotoSkinContainer directly from Nobody's age-58 TypeScript tables."""
    og = parse_nobody_ts_object(ogrenci_ts_path, "OGRENCI")
    en = [float(x) for x in og["en"]]
    kab_o = [float(x) for x in og["kabO"]]
    renk_o = [float(x) for x in og["renkO"]]
    codebook = MarkCodebook(
        kab_sigma=tuple(en[0:4]),  # type: ignore[arg-type]
        kab_half_len=tuple(en[4:8]),  # type: ignore[arg-type]
        kab_exp_bounds=(kab_o[0], kab_o[1]),
        renk_sigma=tuple(en[8:12]),  # type: ignore[arg-type]
        renk_len_ratio=tuple(en[12:16]),  # type: ignore[arg-type]
        renk_gain_scale=renk_o[0],
    )
    kab_marks = nobody_stream_to_marks(og["kab"], cls_id=0)
    renk_marks = nobody_stream_to_marks(og["renk"], cls_id=0)
    mat_f32 = np.zeros((FIELD_DIM, FIELD_DIM, FIELD_CHANNELS), dtype=np.float32)
    if ortaharita_ts_path is not None:
        orta = parse_nobody_ts_object(ortaharita_ts_path, "ORTA_ADAM")
        for ch, name in enumerate(("mel", "kan", "ok")):
            mat_f32[..., ch] = decode_nobody_symbol_grid(orta[name])
    mat_u8 = PhotoSkinContainer.quantize_material_field(mat_f32)
    return PhotoSkinContainer(
        material_field=mat_u8,
        relief_marks=pack_marks(kab_marks),
        relief_count=int(kab_marks["u12"].shape[0]),
        pigment_marks=pack_marks(renk_marks),
        pigment_count=int(renk_marks["u12"].shape[0]),
        codebook=codebook,
    )


# ---------------------------------------------------------------------------
# Reference analytic evaluator, brute-force splatter & deterministic tile binner
# ---------------------------------------------------------------------------
def eval_mark_at_uv(
    kind: str,
    mark_row: np.ndarray | tuple[float, ...],
    uv_x: float,
    uv_y: float,
    *,
    atlas_dim: int = DEFAULT_ATLAS_DIM,
    chart_mm: float = DEFAULT_CHART_MM,
    jacobian: np.ndarray | None = None,
) -> tuple[float, float, float, float]:
    """Evaluate one decoded mark at UV (uv_x, uv_y).

    For ``kind == "kab"`` returns ``(H_mm, dH_du, dH_dv, 0.0)``.
    For ``kind == "renk"`` returns ``(R_mel, R_blood, 0.0, 0.0)``.
    """
    cx, cy, dx, dy, sigma, half_len, g0, g1 = (float(x) for x in mark_row)
    if half_len <= 0.0 or sigma <= 0.0:
        return (0.0, 0.0, 0.0, 0.0)
    if jacobian is None:
        j = np.array([[chart_mm, 0.0], [0.0, chart_mm]], dtype=np.float64)
    else:
        j = np.asarray(jacobian, dtype=np.float64)

    duv = np.array([uv_x - cx / chart_mm, uv_y - cy / chart_mm], dtype=np.float64)
    d_mm = j @ duv
    perp = np.array([-dy, dx], dtype=np.float64)
    dir_v = np.array([dx, dy], dtype=np.float64)
    jt_perp = j.T @ perp
    se2 = sigma * sigma + float(np.dot(jt_perp, jt_perp)) / (12.0 * atlas_dim * atlas_dim)
    se = math.sqrt(se2)

    u = float(np.dot(d_mm, dir_v)) / half_len
    v = float(np.dot(d_mm, perp)) / se
    if abs(u) >= 1.0 or abs(v) > 6.0:
        return (0.0, 0.0, 0.0, 0.0)

    a = g0 * sigma / se
    b = g1 * sigma / se
    p = max(0.0, 1.0 - u * u)
    win = p * p
    q = v * v
    e1 = math.exp(-0.5 * q)

    if kind == "kab":
        e2 = math.exp(-0.125 * q)
        prof = a * (e1 - 0.5 * e2) + b * v * e1
        h_mm = win * prof
        dw_du = -4.0 * u * p
        dp_dv = a * (-v * e1 + 0.125 * v * e2) + b * (1.0 - q) * e1
        dh_du = dw_du * prof
        dh_dv = win * dp_dv
        g_mm = (dh_du / half_len) * dir_v + (dh_dv / se) * perp
        g_uv = j.T @ g_mm
        return (h_mm, float(g_uv[0]), float(g_uv[1]), 0.0)
    return (win * e1 * a, win * e1 * b, 0.0, 0.0)


def _precompute_tile_jac_invs(
    tile_jacobians: np.ndarray,
    atlas_dim: int,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Precompute per-tile J, J^-1, and valid mask for conservative tile binning."""
    j_all = np.asarray(tile_jacobians, dtype=np.float64).reshape(-1, 2, 2)
    dets = j_all[:, 0, 0] * j_all[:, 1, 1] - j_all[:, 0, 1] * j_all[:, 1, 0]
    valid = np.abs(dets) > 1e-12
    j_inv = np.zeros_like(j_all)
    if np.any(valid):
        inv_det = 1.0 / dets[valid]
        j_inv[valid, 0, 0] = j_all[valid, 1, 1] * inv_det
        j_inv[valid, 0, 1] = -j_all[valid, 0, 1] * inv_det
        j_inv[valid, 1, 0] = -j_all[valid, 1, 0] * inv_det
        j_inv[valid, 1, 1] = j_all[valid, 0, 0] * inv_det
    return j_all, j_inv, valid


def _mark_tiles_with_jacobians(
    mark_row: np.ndarray,
    atlas_dim: int,
    tile_size: int,
    tiles_per_axis: int,
    chart_mm: float,
    j_all: np.ndarray,
    j_inv: np.ndarray,
    valid_jac: np.ndarray,
) -> list[int]:
    """Return every tile ID whose own Jacobian overlaps the mark's filtered support.

    Uses fixed-point expansion over the neighborhood's worst-case inverse-Jacobian
    extent (plus a 1-tile halo check) and then exact per-tile UV AABB testing so
    spatially varying chart scale (e.g. 400 -> 350 mm/UV) never drops a border tile.
    """
    cx, cy, dx, dy, sigma, half_len, _, _ = (float(x) for x in mark_row)
    if half_len <= 0.0 or sigma <= 0.0:
        return []
    u_c = cx / chart_mm
    v_c = cy / chart_mm
    dir_v = np.array([dx, dy], dtype=np.float64)
    perp = np.array([-dy, dx], dtype=np.float64)
    inv_12n2 = 1.0 / (12.0 * atlas_dim * atlas_dim)
    tile_uv = tile_size / atlas_dim
    uv_eps = 1e-9

    def _tile_extents(tids: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        ok = valid_jac[tids]
        ext_u = np.zeros(tids.shape[0], dtype=np.float64)
        ext_v = np.zeros(tids.shape[0], dtype=np.float64)
        if np.any(ok):
            jt_perp = np.einsum("nji,j->ni", j_all[tids[ok]], perp)
            se = np.sqrt(sigma * sigma + np.sum(jt_perp * jt_perp, axis=-1) * inv_12n2)
            du = np.einsum("nij,j->ni", j_inv[tids[ok]], half_len * dir_v)
            dv = np.einsum("nij,j->ni", j_inv[tids[ok]], perp) * (6.0 * se[:, None])
            ext_u[ok] = np.abs(du[:, 0]) + np.abs(dv[:, 0]) + uv_eps
            ext_v[ok] = np.abs(du[:, 1]) + np.abs(dv[:, 1]) + uv_eps
        return ext_u, ext_v, ok

    t_cx = int(np.clip(math.floor(u_c * tiles_per_axis), 0, tiles_per_axis - 1))
    t_cy = int(np.clip(math.floor(v_c * tiles_per_axis), 0, tiles_per_axis - 1))
    tx0, tx1 = max(0, t_cx - 1), min(tiles_per_axis - 1, t_cx + 1)
    ty0, ty1 = max(0, t_cy - 1), min(tiles_per_axis - 1, t_cy + 1)

    # Expand until the bounding box encloses the worst-case extent of all tiles inside
    # the box plus a 1-tile halo (handles varying scale/shear across tile borders).
    while True:
        ys, xs = np.mgrid[ty0 : ty1 + 1, tx0 : tx1 + 1]
        tids = (ys * tiles_per_axis + xs).ravel()
        ext_u, ext_v, ok = _tile_extents(tids)
        if not np.any(ok):
            return []
        max_eu = float(np.max(ext_u[ok]))
        max_ev = float(np.max(ext_v[ok]))
        nx0 = max(0, int(math.floor((u_c - max_eu) / tile_uv)) - 1)
        nx1 = min(tiles_per_axis - 1, int(math.floor((u_c + max_eu) / tile_uv)) + 1)
        ny0 = max(0, int(math.floor((v_c - max_ev) / tile_uv)) - 1)
        ny1 = min(tiles_per_axis - 1, int(math.floor((v_c + max_ev) / tile_uv)) + 1)
        ux0, ux1 = min(tx0, nx0), max(tx1, nx1)
        uy0, uy1 = min(ty0, ny0), max(ty1, ny1)
        if ux0 == tx0 and ux1 == tx1 and uy0 == ty0 and uy1 == ty1:
            break
        tx0, tx1, ty0, ty1 = ux0, ux1, uy0, uy1

    # Exact per-tile overlap check using each destination tile's own Jacobian.
    tile_x = xs.ravel().astype(np.float64) * tile_uv
    tile_y = ys.ravel().astype(np.float64) * tile_uv
    hits = (
        ok
        & (u_c + ext_u >= tile_x)
        & (u_c - ext_u <= tile_x + tile_uv)
        & (v_c + ext_v >= tile_y)
        & (v_c - ext_v <= tile_y + tile_uv)
    )
    return [int(t) for t in tids[hits]]


def _mark_tile_bounds(
    mark_row: np.ndarray,
    atlas_dim: int,
    tile_size: int,
    tiles_per_axis: int,
    chart_mm: float,
) -> tuple[int, int, int, int] | None:
    """Compute conservative tile bounding box [tx0..tx1] x [ty0..ty1] for isotropic chart."""
    cx, cy, dx, dy, sigma, half_len, _, _ = (float(x) for x in mark_row)
    if half_len <= 0.0 or sigma <= 0.0:
        return None
    u_c = cx / chart_mm
    v_c = cy / chart_mm
    perp = np.array([-dy, dx], dtype=np.float64)
    tb = chart_mm / atlas_dim
    se = math.sqrt(sigma * sigma + (tb * tb) / 12.0)
    ext_u = (abs(half_len * dx) + abs(6.0 * se * perp[0])) / chart_mm
    ext_v = (abs(half_len * dy) + abs(6.0 * se * perp[1])) / chart_mm
    px0 = (u_c - ext_u) * atlas_dim - 0.5
    px1 = (u_c + ext_u) * atlas_dim - 0.5
    py0 = (v_c - ext_v) * atlas_dim - 0.5
    py1 = (v_c + ext_v) * atlas_dim - 0.5

    tx0 = int(math.floor(px0 / tile_size))
    tx1 = int(math.floor(px1 / tile_size))
    ty0 = int(math.floor(py0 / tile_size))
    ty1 = int(math.floor(py1 / tile_size))
    if tx1 < 0 or ty1 < 0 or tx0 >= tiles_per_axis or ty0 >= tiles_per_axis:
        return None
    return (
        max(0, tx0),
        min(tiles_per_axis - 1, tx1),
        max(0, ty0),
        min(tiles_per_axis - 1, ty1),
    )


def build_tile_bins(
    marks_decoded: np.ndarray,
    *,
    atlas_dim: int = DEFAULT_ATLAS_DIM,
    tile_size: int = DEFAULT_TILE_SIZE,
    chart_mm: float = DEFAULT_CHART_MM,
    tile_jacobians: np.ndarray | None = None,
) -> TileBins:
    """Build deterministic CSR tile bins (128x128 tiles of 16x16 texels at 2048x2048).

    Indices within every tile are strictly sorted by ascending stable mark ID.
    """
    if atlas_dim % tile_size != 0:
        raise ValueError(f"atlas_dim ({atlas_dim}) must be divisible by tile_size ({tile_size})")
    tiles_per_axis = atlas_dim // tile_size
    n_tiles = tiles_per_axis * tiles_per_axis
    arr = np.asarray(marks_decoded, dtype=np.float64)
    if arr.size == 0:
        return TileBins(
            atlas_dim=atlas_dim,
            tile_size=tile_size,
            tiles_per_axis=tiles_per_axis,
            offsets=np.zeros((n_tiles + 1,), dtype=np.uint32),
            indices=np.zeros((0,), dtype=np.uint32),
        )

    bins: list[list[int]] = [[] for _ in range(n_tiles)]
    if tile_jacobians is None:
        for mid in range(arr.shape[0]):
            bounds = _mark_tile_bounds(arr[mid], atlas_dim, tile_size, tiles_per_axis, chart_mm)
            if bounds is None:
                continue
            tx0, tx1, ty0, ty1 = bounds
            for ty in range(ty0, ty1 + 1):
                base = ty * tiles_per_axis
                for tx in range(tx0, tx1 + 1):
                    bins[base + tx].append(mid)  # natural ascending mid order!
    else:
        j_all, j_inv, valid_jac = _precompute_tile_jac_invs(tile_jacobians, atlas_dim)
        if j_all.shape[0] != n_tiles:
            raise ValueError(f"tile_jacobians count {j_all.shape[0]} != n_tiles {n_tiles}")
        for mid in range(arr.shape[0]):
            for tid in _mark_tiles_with_jacobians(
                arr[mid], atlas_dim, tile_size, tiles_per_axis, chart_mm, j_all, j_inv, valid_jac
            ):
                bins[tid].append(mid)  # natural ascending mid order!

    offsets = np.zeros((n_tiles + 1,), dtype=np.uint32)
    flat: list[int] = []
    for tid, lst in enumerate(bins):
        flat.extend(lst)
        offsets[tid + 1] = len(flat)
    return TileBins(
        atlas_dim=atlas_dim,
        tile_size=tile_size,
        tiles_per_axis=tiles_per_axis,
        offsets=offsets,
        indices=np.asarray(flat, dtype=np.uint32),
    )


def splat_marks_bruteforce(
    kind: str,
    marks_decoded: np.ndarray,
    *,
    atlas_dim: int = 128,
    chart_mm: float = DEFAULT_CHART_MM,
    jacobian: np.ndarray | None = None,
) -> np.ndarray:
    """Reference brute-force f32 splatter matching harita.wgsl / photoskin_splat.wgsl.

    Returns (atlas_dim, atlas_dim, 3) for ``kab`` ([H_mm, dH/du, dH/dv]) or
    (atlas_dim, atlas_dim, 2) for ``renk`` ([R_mel, R_blood]).
    """
    n_ch = 3 if kind == "kab" else 2
    out = np.zeros((atlas_dim, atlas_dim, n_ch), dtype=np.float32)
    arr = np.asarray(marks_decoded, dtype=np.float32)
    for y in range(atlas_dim):
        v = (y + 0.5) / atlas_dim
        for x in range(atlas_dim):
            u = (x + 0.5) / atlas_dim
            acc = np.zeros((n_ch,), dtype=np.float32)
            for mid in range(arr.shape[0]):
                res = eval_mark_at_uv(kind, arr[mid], u, v, atlas_dim=atlas_dim, chart_mm=chart_mm, jacobian=jacobian)
                for c in range(n_ch):
                    acc[c] = np.float32(acc[c] + np.float32(res[c]))
            out[y, x] = acc
    return out


def splat_marks_tiled(
    kind: str,
    marks_decoded: np.ndarray,
    bins: TileBins,
    *,
    chart_mm: float = DEFAULT_CHART_MM,
    tile_jacobians: np.ndarray | None = None,
) -> np.ndarray:
    """Single-writer-per-texel reference execution of the tiled GPU splatter."""
    n_ch = 3 if kind == "kab" else 2
    dim = bins.atlas_dim
    ts = bins.tile_size
    tpa = bins.tiles_per_axis
    out = np.zeros((dim, dim, n_ch), dtype=np.float32)
    arr = np.asarray(marks_decoded, dtype=np.float32)
    for ty in range(tpa):
        for tx in range(tpa):
            tid = ty * tpa + tx
            start = int(bins.offsets[tid])
            end = int(bins.offsets[tid + 1])
            if start == end:
                continue
            jac = None if tile_jacobians is None else tile_jacobians[tid]
            ids = bins.indices[start:end]
            for py in range(ty * ts, (ty + 1) * ts):
                v = (py + 0.5) / dim
                for px in range(tx * ts, (tx + 1) * ts):
                    u = (px + 0.5) / dim
                    acc = np.zeros((n_ch,), dtype=np.float32)
                    for mid in ids:
                        res = eval_mark_at_uv(kind, arr[int(mid)], u, v, atlas_dim=dim, chart_mm=chart_mm, jacobian=jac)
                        for c in range(n_ch):
                            acc[c] = np.float32(acc[c] + np.float32(res[c]))
                    out[py, px] = acc
    return out


def pack_gpu_buffers(
    container: PhotoSkinContainer,
    *,
    atlas_dim: int = DEFAULT_ATLAS_DIM,
    tile_size: int = DEFAULT_TILE_SIZE,
    tile_jacobians: np.ndarray | None = None,
) -> dict[str, bytes]:
    """Pack container marks, CSR tile bins, field & Jacobians for photoskin_splat.wgsl."""
    rel_unpacked = unpack_marks(container.relief_marks, container.relief_count)
    pig_unpacked = unpack_marks(container.pigment_marks, container.pigment_count)
    rel_dec = decode_marks("kab", rel_unpacked, codebook=container.codebook, chart_mm=container.chart_mm)
    pig_dec = decode_marks("renk", pig_unpacked, codebook=container.codebook, chart_mm=container.chart_mm)
    rel_bins = build_tile_bins(rel_dec, atlas_dim=atlas_dim, tile_size=tile_size, chart_mm=container.chart_mm, tile_jacobians=tile_jacobians)
    pig_bins = build_tile_bins(pig_dec, atlas_dim=atlas_dim, tile_size=tile_size, chart_mm=container.chart_mm, tile_jacobians=tile_jacobians)

    # Binding 1: array<vec2u> (lo32, hi16) per mark; relief followed by pigment.
    def _marks_to_vec2u(raw: bytes, count: int) -> bytes:
        if count == 0:
            return b""
        b6 = np.frombuffer(raw, dtype=np.uint8, count=count * 6).reshape(count, 6)
        b8 = np.zeros((count, 8), dtype=np.uint8)
        b8[:, :6] = b6
        return b8.tobytes()

    marks_buf = _marks_to_vec2u(container.relief_marks, container.relief_count) + _marks_to_vec2u(
        container.pigment_marks, container.pigment_count
    )
    # Binding 2: combined CSR offsets [rel_offsets, pig_offsets].
    offsets_buf = rel_bins.offsets.astype("<u4").tobytes() + pig_bins.offsets.astype("<u4").tobytes()
    # Binding 3: combined CSR indices [rel_indices, pig_indices (shifted by relief_count)].
    pig_idx_shifted = pig_bins.indices + np.uint32(container.relief_count)
    indices_buf = rel_bins.indices.astype("<u4").tobytes() + pig_idx_shifted.astype("<u4").tobytes()

    # Binding 4: 104x104x6 field packed as 2 vec4f/cell + optional per-tile Jacobian vec4f(j00,j10,j01,j11).
    field_f32 = container.dequantize_material_field()
    fd = container.field_dim
    packed_field = np.zeros((fd * fd * 2, 4), dtype=np.float32)
    flat_f = field_f32.reshape(fd * fd, 6)
    packed_field[0::2, :4] = flat_f[:, :4]
    packed_field[1::2, :2] = flat_f[:, 4:6]
    jac_offset = packed_field.shape[0]
    if tile_jacobians is not None:
        j_arr = np.asarray(tile_jacobians, dtype=np.float32).reshape(-1, 2, 2)
        j_vec4 = np.stack([j_arr[:, 0, 0], j_arr[:, 1, 0], j_arr[:, 0, 1], j_arr[:, 1, 1]], axis=-1)
        field_and_jac = np.concatenate([packed_field, j_vec4], axis=0)
        use_jac = 1
    else:
        field_and_jac = packed_field
        use_jac = 0

    cb = container.codebook
    tpa = atlas_dim // tile_size
    params_bytes = struct.pack(
        "<IIIIIIII4f4f4f4f4f4f4f",
        atlas_dim,
        tile_size,
        tpa,
        fd,
        container.relief_count,
        container.pigment_count,
        jac_offset,
        use_jac,
        container.chart_mm,
        cb.kab_exp_bounds[0],
        cb.kab_exp_bounds[1],
        cb.renk_gain_scale,
        *container.field_box,
        *cb.kab_sigma,
        *cb.kab_half_len,
        *cb.renk_sigma,
        *cb.renk_len_ratio,
        *cb.renk_atten_k,
    )
    pigment_index_base = int(rel_bins.indices.shape[0])
    params_bytes += struct.pack("<ffff", cb.renk_atten_long_mul, float(pigment_index_base), 0.0, 0.0)
    return {
        "params": params_bytes,
        "marks": marks_buf,
        "tile_offsets": offsets_buf,
        "tile_indices": indices_buf,
        "field_and_jac": field_and_jac.astype("<f4").tobytes(),
        "pigment_index_base": struct.pack("<I", pigment_index_base),
    }
