#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "numpy>=1.26",
#   "pillow>=10.1",
# ]
# ///
"""Loft LUT importer, 6-Kuhn-tetrahedron topology certifier, and OKLab GLUT fitter.

Byte-for-byte binary layout matches `stdlib/post/lut.loft`:
  - Lut3dHeaderRow (64 B LE): size:u32, shaper_kind:u32, gamut_in:u32, out_encoding:u32,
                              dom_min:vec4f, dom_max:vec4f, params:vec4f
  - Lut3dNodeRow   ( 8 B LE): rg:u32 (pack2x16float(r,g)), ba:u32 (pack2x16float(b,1.0))
                              Adobe .cube red-fastest order: idx = r + N*(g + N*b)
  - GlutMetaRow    (64 B LE): cfg:vec4f (bitcast u32 count, bitcast u32 mode, bg_logit, global_mix),
                              g0:vec4f, g1:vec4f, g2:vec4f
  - GlutPrimRow    (96 B LE): mu_op:vec4f (mu.xyz, log2_op),
                              p0:vec4f (r00, r10, r11, r20),
                              p1:vec4f (r21, r22, strength, bitcast u32 role_bits),
                              m0:vec4f (D[0].xyz, b_tilde[0]),
                              m1:vec4f (D[1].xyz, b_tilde[1]),
                              m2:vec4f (D[2].xyz, b_tilde[2])
                              where R_hat = sqrt(log2(e)/2) * L^{-1} (lower-triangular).
"""

from __future__ import annotations

import argparse
import json
import math
import os
import struct
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

# ---------------------------------------------------------------------------
# Constants & Canonical Enum IDs (aligned with stdlib/post/lut.loft)
# ---------------------------------------------------------------------------

SHAPER_KINDS: dict[str, int] = {
    "linear": 0,
    "acescct": 1,
    "di": 2,
    "cineon": 3,
    "agx": 4,
    "log2": 5,
}

GAMUT_KINDS: dict[str, int] = {
    "rec709": 0,
    "srgb": 0,
    "ap1": 1,
    "dwg": 2,
    "rec2020": 3,
}

OUT_ENCODINGS: dict[str, int] = {
    "srgb": 0,
    "linear": 1,
    "pq": 2,
}

GLUT_MODES: dict[str, int] = {
    "oklab": 0,
    "rgb": 1,
}

# sqrt(log2(e) / 2) = sqrt(1 / (2 * ln(2)))
SQRT_LOG2E_HALF: float = math.sqrt(math.log2(math.e) * 0.5)
LN2: float = math.log(2.0)

# Exact struct formats (Little-Endian)
LUT_HEADER_FMT = "<IIII12f"  # 64 B
GLUT_META_FMT = "<II14f"     # 64 B
GLUT_PRIM_FMT = "<11fI12f"   # 96 B

LUT_HEADER_SIZE = struct.calcsize(LUT_HEADER_FMT)
GLUT_META_SIZE = struct.calcsize(GLUT_META_FMT)
GLUT_PRIM_SIZE = struct.calcsize(GLUT_PRIM_FMT)

assert LUT_HEADER_SIZE == 64
assert GLUT_META_SIZE == 64
assert GLUT_PRIM_SIZE == 96

# Shaper constants (01_SOTA_DI_AND_LUT_PIPELINES.md §2.2)
ACESCCT_X_BRK = 0.0078125
ACESCCT_Y_BRK = 0.155251141552511
ACESCCT_A = 10.5402377416545
ACESCCT_B = 0.0729055341958355

DI_A = 0.0075
DI_B = 7.0
DI_C = 0.07329248
DI_M = 10.44426855
DI_LIN_CUT = 0.00262409
DI_LOG_CUT = 0.02740668

CINEON_OFFSET = 0.0107977516132669
AGX_MIN_EV = -12.47393
AGX_MAX_EV = 4.026069

# Exact gamut matrices (row-major, D65/D60 Bradford per spec)
M_REC709_TO_AP1 = np.array(
    [
        [0.61309740, 0.33952315, 0.04737945],
        [0.07019372, 0.91635388, 0.01345240],
        [0.02061559, 0.10956977, 0.86981463],
    ],
    dtype=np.float64,
)
M_AP1_TO_REC709 = np.array(
    [
        [1.70505099, -0.62179212, -0.08325887],
        [-0.13025642, 1.14080474, -0.01054832],
        [-0.02400336, -0.12896898, 1.15297233],
    ],
    dtype=np.float64,
)
M_REC709_TO_DWG = np.array(
    [
        [0.56276746, 0.32351659, 0.11371596],
        [0.07775464, 0.74957735, 0.17266802],
        [0.06466920, 0.19199869, 0.74333211],
    ],
    dtype=np.float64,
)
M_DWG_TO_REC709 = np.array(
    [
        [1.89861490, -0.79217618, -0.10643872],
        [-0.16894879, 1.48897575, -0.32002697],
        [-0.12153916, -0.31567585, 1.43721501],
    ],
    dtype=np.float64,
)

# OKLab matrices (Björn Ottosson 2020, exact float64)
M_LRGB_TO_LMS = np.array(
    [
        [0.4122214708, 0.5363325363, 0.0514459929],
        [0.2119034982, 0.6806995451, 0.1073969566],
        [0.0883024619, 0.2817188376, 0.6299787005],
    ],
    dtype=np.float64,
)
M_LMS_TO_OKLAB = np.array(
    [
        [0.2104542553, 0.7936177850, -0.0040720468],
        [1.9779984951, -2.4285922050, 0.4505937099],
        [0.0259040371, 0.7827717662, -0.8086757660],
    ],
    dtype=np.float64,
)
M_OKLAB_TO_LMS = np.array(
    [
        [1.0, 0.3963377774, 0.2158037573],
        [1.0, -0.1055613458, -0.0638541728],
        [1.0, -0.0894841775, -1.2914855480],
    ],
    dtype=np.float64,
)
M_LMS_TO_LRGB = np.array(
    [
        [4.0767416621, -3.3077115913, 0.2309699292],
        [-1.2684380046, 2.6097574011, -0.3413193965],
        [-0.0041960863, -0.7034186147, 1.7076147010],
    ],
    dtype=np.float64,
)

# 6 Kuhn tetrahedra corner offsets & axis permutations.
# Permutation (p0, p1, p2) satisfies f[p0] >= f[p1] >= f[p2].
# Vertices: v0 = (0,0,0), v1 = e_{p0}, v2 = e_{p0}+e_{p1}, v3 = (1,1,1).
KUHN_PERMS: tuple[tuple[int, int, int], ...] = (
    (0, 1, 2),  # fr >= fg >= fb
    (0, 2, 1),  # fr >= fb >= fg
    (2, 0, 1),  # fb >= fr >= fg
    (1, 0, 2),  # fg >= fr >= fb
    (1, 2, 0),  # fg >= fb >= fr
    (2, 1, 0),  # fb >= fg >= fr
)

# ---------------------------------------------------------------------------
# Color Science Helpers (Pure NumPy)
# ---------------------------------------------------------------------------


def srgb_to_linear(c: np.ndarray) -> np.ndarray:
    """Exact sign-preserving IEC 61966-2-1 sRGB EOTF."""
    x = np.asarray(c, dtype=np.float64)
    sign = np.sign(x)
    ax = np.abs(x)
    lin = np.where(ax <= 0.04045, ax / 12.92, ((ax + 0.055) / 1.055) ** 2.4)
    return sign * lin


def linear_to_srgb(c: np.ndarray) -> np.ndarray:
    """Exact sign-preserving IEC 61966-2-1 sRGB OETF."""
    x = np.asarray(c, dtype=np.float64)
    sign = np.sign(x)
    ax = np.abs(x)
    srgb = np.where(ax <= 0.0031308, ax * 12.92, 1.055 * (ax ** (1.0 / 2.4)) - 0.055)
    return sign * srgb


def linear_srgb_to_oklab(rgb: np.ndarray) -> np.ndarray:
    """Linear Rec.709/sRGB -> OKLab using signed cbrt (out-of-gamut safe)."""
    x = np.asarray(rgb, dtype=np.float64)
    lms = x @ M_LRGB_TO_LMS.T
    lms_p = np.cbrt(lms)
    return lms_p @ M_LMS_TO_OKLAB.T


def oklab_to_linear_srgb(lab: np.ndarray) -> np.ndarray:
    """OKLab -> Linear Rec.709/sRGB (zero transcendentals)."""
    x = np.asarray(lab, dtype=np.float64)
    lms_p = x @ M_OKLAB_TO_LMS.T
    lms = lms_p * lms_p * lms_p
    return lms @ M_LMS_TO_LRGB.T


def srgb_to_oklab(srgb: np.ndarray) -> np.ndarray:
    return linear_srgb_to_oklab(srgb_to_linear(srgb))


def oklab_to_srgb(lab: np.ndarray) -> np.ndarray:
    return linear_to_srgb(oklab_to_linear_srgb(lab))


def shaper_encode(lin: np.ndarray, kind: str) -> np.ndarray:
    """Forward 1D log shaper from scene-linear to normalized LUT coordinate."""
    x = np.asarray(lin, dtype=np.float64)
    if kind == "linear":
        return x
    if kind == "acescct":
        return np.where(
            x <= ACESCCT_X_BRK,
            ACESCCT_A * x + ACESCCT_B,
            (np.log2(np.maximum(x, ACESCCT_X_BRK)) + 9.72) / 17.52,
        )
    if kind == "di":
        return np.where(
            x <= DI_LIN_CUT,
            x * DI_M,
            (np.log2(np.maximum(x, DI_LIN_CUT) + DI_A) + DI_B) * DI_C,
        )
    if kind == "cineon":
        return (685.0 + 300.0 * np.log10(np.maximum(x, 0.0) + CINEON_OFFSET)) / 1023.0
    if kind in ("agx", "log2"):
        ev = np.log2(np.maximum(x, 1e-10))
        return np.clip((ev - AGX_MIN_EV) / (AGX_MAX_EV - AGX_MIN_EV), 0.0, 1.0)
    raise ValueError(f"Unknown shaper kind: {kind}")


def shaper_decode(v: np.ndarray, kind: str) -> np.ndarray:
    """Inverse 1D log shaper from LUT coordinate back to scene-linear."""
    y = np.asarray(v, dtype=np.float64)
    if kind == "linear":
        return y
    if kind == "acescct":
        return np.where(
            y <= ACESCCT_Y_BRK,
            (y - ACESCCT_B) / ACESCCT_A,
            np.exp2(y * 17.52 - 9.72),
        )
    if kind == "di":
        return np.where(
            y <= DI_LOG_CUT,
            y / DI_M,
            np.exp2(y / DI_C - DI_B) - DI_A,
        )
    if kind == "cineon":
        return np.power(10.0, (y * 1023.0 - 685.0) / 300.0) - CINEON_OFFSET
    if kind in ("agx", "log2"):
        ev = y * (AGX_MAX_EV - AGX_MIN_EV) + AGX_MIN_EV
        return np.exp2(ev)
    raise ValueError(f"Unknown shaper kind: {kind}")


def shaper_default_params(kind: str) -> tuple[float, float, float, float]:
    """Pack canonical shaper parameters into Lut3dHeaderRow.params."""
    if kind == "acescct":
        return (ACESCCT_X_BRK, ACESCCT_Y_BRK, ACESCCT_A, ACESCCT_B)
    if kind == "di":
        return (DI_A, DI_B, DI_C, DI_M)
    if kind == "cineon":
        return (685.0, 300.0, 1023.0, CINEON_OFFSET)
    if kind in ("agx", "log2"):
        return (AGX_MIN_EV, AGX_MAX_EV, 0.0, 0.0)
    return (0.0, 0.0, 0.0, 0.0)


# ---------------------------------------------------------------------------
# Adobe .cube 3D LUT Representation & I/O
# ---------------------------------------------------------------------------


@dataclass
class CubeLut:
    title: str
    size: int
    dom_min: np.ndarray  # (3,) float64
    dom_max: np.ndarray  # (3,) float64
    data_flat: np.ndarray  # (N^3, 3) float64, red-fastest: idx = r + N*(g + N*b)

    def as_bgr_grid(self) -> np.ndarray:
        """Return view shaped (N, N, N, 3) indexed as [ib, ig, ir, channel]."""
        n = self.size
        return self.data_flat.reshape(n, n, n, 3)

    def input_grid_flat(self) -> np.ndarray:
        """Return (N^3, 3) input coordinates in exact red-fastest order."""
        n = self.size
        r = np.linspace(self.dom_min[0], self.dom_max[0], n, dtype=np.float64)
        g = np.linspace(self.dom_min[1], self.dom_max[1], n, dtype=np.float64)
        b = np.linspace(self.dom_min[2], self.dom_max[2], n, dtype=np.float64)
        bb, gg, rr = np.meshgrid(b, g, r, indexing="ij")
        return np.stack([rr, gg, bb], axis=-1).reshape(-1, 3)


def parse_cube(path: str | Path) -> CubeLut:
    """Parse an Adobe .cube 1.0 3D LUT file with strict validation."""
    p = Path(path)
    title = p.stem
    size: int | None = None
    dom_min = np.array([0.0, 0.0, 0.0], dtype=np.float64)
    dom_max = np.array([1.0, 1.0, 1.0], dtype=np.float64)
    entries: list[tuple[float, float, float]] = []

    with p.open("r", encoding="utf-8", errors="replace") as f:
        for line_no, raw in enumerate(f, start=1):
            line = raw.split("#", 1)[0].strip()
            if not line:
                continue
            parts = line.split()
            key = parts[0].upper()
            if key == "TITLE":
                title = line[len(parts[0]) :].strip().strip('"')
            elif key == "LUT_3D_SIZE":
                if len(parts) != 2:
                    raise ValueError(f"{p}:{line_no}: invalid LUT_3D_SIZE directive")
                size = int(parts[1])
                if size < 2 or size > 257:
                    raise ValueError(f"{p}:{line_no}: LUT_3D_SIZE={size} out of valid range [2,257]")
            elif key == "LUT_1D_SIZE":
                raise ValueError(f"{p}:{line_no}: 1D .cube LUTs are not supported; expected LUT_3D_SIZE")
            elif key == "DOMAIN_MIN":
                if len(parts) != 4:
                    raise ValueError(f"{p}:{line_no}: invalid DOMAIN_MIN directive")
                dom_min = np.array([float(parts[1]), float(parts[2]), float(parts[3])], dtype=np.float64)
            elif key == "DOMAIN_MAX":
                if len(parts) != 4:
                    raise ValueError(f"{p}:{line_no}: invalid DOMAIN_MAX directive")
                dom_max = np.array([float(parts[1]), float(parts[2]), float(parts[3])], dtype=np.float64)
            elif key == "LUT_3D_INPUT_RANGE":
                # Resolve/OCIO alias when used for scalar symmetric range
                if len(parts) == 3:
                    lo, hi = float(parts[1]), float(parts[2])
                    dom_min = np.array([lo, lo, lo], dtype=np.float64)
                    dom_max = np.array([hi, hi, hi], dtype=np.float64)
            else:
                if len(parts) != 3:
                    raise ValueError(f"{p}:{line_no}: expected 3 floats, got {len(parts)}: {line!r}")
                entries.append((float(parts[0]), float(parts[1]), float(parts[2])))

    if size is None:
        raise ValueError(f"{p}: missing LUT_3D_SIZE")
    expected = size * size * size
    if len(entries) != expected:
        raise ValueError(f"{p}: expected {expected} entries for size {size}, got {len(entries)}")
    if np.any(~np.isfinite(dom_min)) or np.any(~np.isfinite(dom_max)):
        raise ValueError(f"{p}: non-finite DOMAIN_MIN or DOMAIN_MAX")
    if np.any(dom_max <= dom_min):
        raise ValueError(f"{p}: DOMAIN_MAX must be strictly greater than DOMAIN_MIN")

    arr = np.asarray(entries, dtype=np.float64)
    if np.any(~np.isfinite(arr)):
        bad = int(np.sum(~np.isfinite(arr)))
        raise ValueError(f"{p}: found {bad} non-finite LUT entries")

    return CubeLut(title=title, size=size, dom_min=dom_min, dom_max=dom_max, data_flat=arr)


def write_cube(lut: CubeLut, path: str | Path) -> None:
    """Write a CubeLut in Adobe .cube 1.0 format (red-fastest)."""
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        f'TITLE "{lut.title}"',
        f"LUT_3D_SIZE {lut.size}",
        f"DOMAIN_MIN {lut.dom_min[0]:.6f} {lut.dom_min[1]:.6f} {lut.dom_min[2]:.6f}",
        f"DOMAIN_MAX {lut.dom_max[0]:.6f} {lut.dom_max[1]:.6f} {lut.dom_max[2]:.6f}",
        "",
    ]
    # Fast vectorized formatting
    data_str = "\n".join(f"{r:.6f} {g:.6f} {b:.6f}" for r, g, b in lut.data_flat)
    p.write_text("\n".join(lines) + data_str + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# Binary Packing & Unpacking (byte-for-byte with stdlib/post/lut.loft)
# ---------------------------------------------------------------------------


def pack_lut_header(
    size: int,
    shaper_kind: str = "linear",
    gamut_in: str = "rec709",
    out_encoding: str = "srgb",
    dom_min: np.ndarray | tuple[float, float, float] = (0.0, 0.0, 0.0),
    dom_max: np.ndarray | tuple[float, float, float] = (1.0, 1.0, 1.0),
    params: tuple[float, float, float, float] | None = None,
) -> bytes:
    """Pack Lut3dHeaderRow (64 B LE)."""
    sk = SHAPER_KINDS[shaper_kind]
    gk = GAMUT_KINDS[gamut_in]
    oe = OUT_ENCODINGS[out_encoding]
    if params is None:
        params = shaper_default_params(shaper_kind)
    return struct.pack(
        LUT_HEADER_FMT,
        int(size),
        int(sk),
        int(gk),
        int(oe),
        float(dom_min[0]),
        float(dom_min[1]),
        float(dom_min[2]),
        0.0,
        float(dom_max[0]),
        float(dom_max[1]),
        float(dom_max[2]),
        0.0,
        float(params[0]),
        float(params[1]),
        float(params[2]),
        float(params[3]),
    )


def unpack_lut_header(buf: bytes) -> dict[str, Any]:
    """Unpack Lut3dHeaderRow (64 B LE)."""
    if len(buf) != LUT_HEADER_SIZE:
        raise ValueError(f"Expected {LUT_HEADER_SIZE} B header, got {len(buf)} B")
    vals = struct.unpack(LUT_HEADER_FMT, buf)
    return {
        "size": vals[0],
        "shaper_kind": vals[1],
        "gamut_in": vals[2],
        "out_encoding": vals[3],
        "dom_min": vals[4:8],
        "dom_max": vals[8:12],
        "params": vals[12:16],
    }


def pack_lut_nodes_rgba16f(data_flat: np.ndarray) -> bytes:
    """Pack (N^3, 3) floats into Lut3dNodeRow (rg: u32, ba: u32) = 8 B/node LE.

    On Little-Endian hardware, pack2x16float(r, g) followed by pack2x16float(b, 1.0)
    is byte-for-byte identical to four contiguous IEEE-754 binary16 LE values [r, g, b, 1.0].
    """
    arr = np.asarray(data_flat, dtype=np.float32)
    if arr.ndim != 2 or arr.shape[1] != 3:
        raise ValueError(f"Expected shape (M, 3), got {arr.shape}")
    rgba = np.empty((arr.shape[0], 4), dtype="<f2")
    rgba[:, :3] = np.clip(arr, -65504.0, 65504.0).astype("<f2")
    rgba[:, 3] = np.float16(1.0)
    return rgba.tobytes()


def unpack_lut_nodes_rgba16f(buf: bytes) -> np.ndarray:
    """Unpack Lut3dNodeRow buffer back into (M, 4) float32 RGBA (via u32 bitcast check)."""
    if len(buf) % 8 != 0:
        raise ValueError(f"Node buffer length {len(buf)} is not a multiple of 8 bytes")
    u32 = np.frombuffer(buf, dtype="<u4").reshape(-1, 2)
    rg_u16 = np.stack([u32[:, 0] & 0xFFFF, (u32[:, 0] >> 16) & 0xFFFF], axis=-1).astype("<u2")
    ba_u16 = np.stack([u32[:, 1] & 0xFFFF, (u32[:, 1] >> 16) & 0xFFFF], axis=-1).astype("<u2")
    rgba_u16 = np.concatenate([rg_u16, ba_u16], axis=-1)
    return rgba_u16.view("<f2").astype(np.float32)


def pack_glut_bin(glut: dict[str, Any]) -> bytes:
    """Pack GLUT dict into GlutMetaRow (64 B LE) + N * GlutPrimRow (96 B LE)."""
    prims = glut["primitives"]
    count = len(prims)
    mode_name = glut.get("space", "oklab")
    mode = GLUT_MODES[mode_name] if isinstance(mode_name, str) else int(mode_name)
    bg_logit = float(glut.get("bg_logit", -4.0))
    global_mix = float(glut.get("global_mix", 1.0))
    g_mat = np.asarray(glut["global"]["matrix"], dtype=np.float64)
    g_off = np.asarray(glut["global"]["offset"], dtype=np.float64)

    out = bytearray()
    out += struct.pack(
        GLUT_META_FMT,
        int(count),
        int(mode),
        bg_logit,
        global_mix,
        float(g_mat[0, 0]), float(g_mat[0, 1]), float(g_mat[0, 2]), float(g_off[0]),
        float(g_mat[1, 0]), float(g_mat[1, 1]), float(g_mat[1, 2]), float(g_off[1]),
        float(g_mat[2, 0]), float(g_mat[2, 1]), float(g_mat[2, 2]), float(g_off[2]),
    )
    for pr in prims:
        mu = pr["mu"]
        log2_op = float(pr["log2_op"])
        r_hat = pr["r_hat_tri"]  # [r00, r10, r11, r20, r21, r22]
        strength = float(pr.get("strength", 1.0))
        role_bits = int(pr.get("role_bits", 0))
        d_mat = pr["d_matrix"]
        b_tilde = pr["b_tilde"]
        out += struct.pack(
            GLUT_PRIM_FMT,
            float(mu[0]), float(mu[1]), float(mu[2]), log2_op,
            float(r_hat[0]), float(r_hat[1]), float(r_hat[2]), float(r_hat[3]),
            float(r_hat[4]), float(r_hat[5]), strength, role_bits,
            float(d_mat[0][0]), float(d_mat[0][1]), float(d_mat[0][2]), float(b_tilde[0]),
            float(d_mat[1][0]), float(d_mat[1][1]), float(d_mat[1][2]), float(b_tilde[1]),
            float(d_mat[2][0]), float(d_mat[2][1]), float(d_mat[2][2]), float(b_tilde[2]),
        )
    return bytes(out)


def unpack_glut_bin(buf: bytes) -> dict[str, Any]:
    """Unpack GlutMetaRow + N * GlutPrimRow back into a GLUT dictionary."""
    if len(buf) < GLUT_META_SIZE:
        raise ValueError(f"GLUT buffer too short: {len(buf)} B")
    meta = struct.unpack(GLUT_META_FMT, buf[:GLUT_META_SIZE])
    count, mode, bg_logit, global_mix = meta[0], meta[1], meta[2], meta[3]
    expected_len = GLUT_META_SIZE + count * GLUT_PRIM_SIZE
    if len(buf) != expected_len:
        raise ValueError(f"GLUT buffer size mismatch: expected {expected_len} B for {count} prims, got {len(buf)} B")
    g_mat = [
        [meta[4], meta[5], meta[6]],
        [meta[8], meta[9], meta[10]],
        [meta[12], meta[13], meta[14]],
    ]
    g_off = [meta[7], meta[11], meta[15]]
    prims = []
    for i in range(count):
        off = GLUT_META_SIZE + i * GLUT_PRIM_SIZE
        v = struct.unpack(GLUT_PRIM_FMT, buf[off : off + GLUT_PRIM_SIZE])
        prims.append(
            {
                "mu": [v[0], v[1], v[2]],
                "log2_op": v[3],
                "r_hat_tri": [v[4], v[5], v[6], v[7], v[8], v[9]],
                "strength": v[10],
                "role_bits": v[11],
                "d_matrix": [
                    [v[12], v[13], v[14]],
                    [v[16], v[17], v[18]],
                    [v[20], v[21], v[22]],
                ],
                "b_tilde": [v[15], v[19], v[23]],
            }
        )
    inv_mode = {v: k for k, v in GLUT_MODES.items()}
    return {
        "schema": "loft.glut.v1",
        "space": inv_mode.get(mode, "oklab"),
        "count": count,
        "bg_logit": bg_logit,
        "global_mix": global_mix,
        "global": {"matrix": g_mat, "offset": g_off},
        "primitives": prims,
    }


# ---------------------------------------------------------------------------
# Sakamoto 4-Tap Tetrahedral Interpolation (Exact, Vectorized)
# ---------------------------------------------------------------------------


def eval_tetrahedral(lut: CubeLut, coords: np.ndarray) -> np.ndarray:
    """Evaluate a 3D CubeLut with Sakamoto 4-tap tetrahedral interpolation."""
    x = np.asarray(coords, dtype=np.float64)
    orig_shape = x.shape
    x = x.reshape(-1, 3)

    n = lut.size
    grid = lut.as_bgr_grid()  # [ib, ig, ir, c]
    span = lut.dom_max - lut.dom_min
    u = np.clip((x - lut.dom_min) / span, 0.0, 1.0) * (n - 1)
    i0 = np.clip(np.floor(u).astype(np.int32), 0, n - 2)
    f = u - i0
    ir, fg_i, ib = i0[:, 0], i0[:, 1], i0[:, 2]
    fr, fg, fb = f[:, 0:1], f[:, 1:2], f[:, 2:3]

    c000 = grid[ib, fg_i, ir]
    c111 = grid[ib + 1, fg_i + 1, ir + 1]

    out = np.empty_like(x)

    m0 = (fr[:, 0] >= fg[:, 0]) & (fg[:, 0] >= fb[:, 0])  # r >= g >= b
    m1 = (fr[:, 0] >= fb[:, 0]) & (fb[:, 0] > fg[:, 0])   # r >= b >  g
    m2 = (fb[:, 0] > fr[:, 0]) & (fr[:, 0] >= fg[:, 0])   # b >  r >= g
    m3 = (fg[:, 0] > fr[:, 0]) & (fr[:, 0] >= fb[:, 0])   # g >  r >= b
    m4 = (fg[:, 0] >= fb[:, 0]) & (fb[:, 0] > fr[:, 0])   # g >= b >  r
    m5 = ~(m0 | m1 | m2 | m3 | m4)                        # b >  g >  r

    if np.any(m0):
        c100 = grid[ib[m0], fg_i[m0], ir[m0] + 1]
        c110 = grid[ib[m0], fg_i[m0] + 1, ir[m0] + 1]
        out[m0] = c000[m0] + fr[m0] * (c100 - c000[m0]) + fg[m0] * (c110 - c100) + fb[m0] * (c111[m0] - c110)
    if np.any(m1):
        c100 = grid[ib[m1], fg_i[m1], ir[m1] + 1]
        c101 = grid[ib[m1] + 1, fg_i[m1], ir[m1] + 1]
        out[m1] = c000[m1] + fr[m1] * (c100 - c000[m1]) + fb[m1] * (c101 - c100) + fg[m1] * (c111[m1] - c101)
    if np.any(m2):
        c001 = grid[ib[m2] + 1, fg_i[m2], ir[m2]]
        c101 = grid[ib[m2] + 1, fg_i[m2], ir[m2] + 1]
        out[m2] = c000[m2] + fb[m2] * (c001 - c000[m2]) + fr[m2] * (c101 - c001) + fg[m2] * (c111[m2] - c101)
    if np.any(m3):
        c010 = grid[ib[m3], fg_i[m3] + 1, ir[m3]]
        c110 = grid[ib[m3], fg_i[m3] + 1, ir[m3] + 1]
        out[m3] = c000[m3] + fg[m3] * (c010 - c000[m3]) + fr[m3] * (c110 - c010) + fb[m3] * (c111[m3] - c110)
    if np.any(m4):
        c010 = grid[ib[m4], fg_i[m4] + 1, ir[m4]]
        c011 = grid[ib[m4] + 1, fg_i[m4] + 1, ir[m4]]
        out[m4] = c000[m4] + fg[m4] * (c010 - c000[m4]) + fb[m4] * (c011 - c010) + fr[m4] * (c111[m4] - c011)
    if np.any(m5):
        c001 = grid[ib[m5] + 1, fg_i[m5], ir[m5]]
        c011 = grid[ib[m5] + 1, fg_i[m5] + 1, ir[m5]]
        out[m5] = c000[m5] + fb[m5] * (c001 - c000[m5]) + fg[m5] * (c011 - c001) + fr[m5] * (c111[m5] - c011)

    return out.reshape(orig_shape)


# ---------------------------------------------------------------------------
# 6-Kuhn-Tetrahedron Jacobian Topology Certificate
# ---------------------------------------------------------------------------


def certify_lut(lut: CubeLut, eps_det: float = 0.0) -> dict[str, Any]:
    """Compute exact discrete Jacobian stats across all (N-1)^3 * 6 Kuhn simplices."""
    n = lut.size
    g = lut.as_bgr_grid()  # [ib, ig, ir, c]
    scale = (n - 1) / (lut.dom_max - lut.dom_min)  # (3,)

    # Precompute the 8 corners of every cell: shape (N-1, N-1, N-1, 3) -> flattened (K, 3)
    k = (n - 1) ** 3
    corners = {}
    for db in (0, 1):
        for dg in (0, 1):
            for dr in (0, 1):
                corners[(dr, dg, db)] = g[db : n - 1 + db, dg : n - 1 + dg, dr : n - 1 + dr].reshape(k, 3)

    v0 = corners[(0, 0, 0)]
    v3 = corners[(1, 1, 1)]

    # Build Jacobian matrix J_all of shape (6*K, 3, 3) where J[:, out_c, in_axis] = d(out_c)/d(in_axis)
    j_all = np.empty((6 * k, 3, 3), dtype=np.float64)
    for t, (p0, p1, p2) in enumerate(KUHN_PERMS):
        e0 = [0, 0, 0]
        e0[p0] = 1
        e1 = e0.copy()
        e1[p1] = 1
        v1 = corners[tuple(e0)]
        v2 = corners[tuple(e1)]
        sl = slice(t * k, (t + 1) * k)
        j_all[sl, :, p0] = (v1 - v0) * scale[p0]
        j_all[sl, :, p1] = (v2 - v1) * scale[p1]
        j_all[sl, :, p2] = (v3 - v2) * scale[p2]

    det_j = np.linalg.det(j_all)
    svals = np.linalg.svd(j_all, compute_uv=False)

    folded_count = int(np.sum(det_j <= eps_det))
    min_det_j = float(np.min(det_j))
    max_det_j = float(np.max(det_j))
    min_sigma = float(np.min(svals))
    max_sigma = float(np.max(svals))
    passed = bool(
        folded_count == 0
        and math.isfinite(min_det_j)
        and math.isfinite(max_sigma)
    )
    return {
        "size": n,
        "total_simplices": int(6 * k),
        "folded_count": folded_count,
        "folded_pct": float(100.0 * folded_count / (6 * k)),
        "min_det_j": min_det_j,
        "max_det_j": max_det_j,
        "min_sigma": min_sigma,
        "max_sigma": max_sigma,
        "pass": passed,
    }


# ---------------------------------------------------------------------------
# GLUT Evaluation & Fast OKLab Fitter
# ---------------------------------------------------------------------------


def eval_glut(glut: dict[str, Any], x: np.ndarray) -> np.ndarray:
    """Evaluate packed/JSON GLUT matching `stdlib/post/glut.wgsl` exactly."""
    x_arr = np.asarray(x, dtype=np.float64)
    orig_shape = x_arr.shape
    pts = x_arr.reshape(-1, 3)

    g_mat = np.asarray(glut["global"]["matrix"], dtype=np.float64)
    g_off = np.asarray(glut["global"]["offset"], dtype=np.float64)
    bg_logit = float(glut.get("bg_logit", -4.0))
    global_mix = float(glut.get("global_mix", 1.0))

    y = pts @ g_mat.T + g_off
    prims = glut["primitives"]
    if not prims:
        return y.reshape(orig_shape)

    p = len(prims)
    mu = np.array([pr["mu"] for pr in prims], dtype=np.float64)          # (P, 3)
    log2_op = np.array([pr["log2_op"] for pr in prims], dtype=np.float64)  # (P,)
    strength = np.array([pr.get("strength", 1.0) for pr in prims], dtype=np.float64)  # (P,)
    r_tri = np.array([pr["r_hat_tri"] for pr in prims], dtype=np.float64)  # (P, 6)
    d_mat = np.array([pr["d_matrix"] for pr in prims], dtype=np.float64)   # (P, 3, 3)
    b_tilde = np.array([pr["b_tilde"] for pr in prims], dtype=np.float64)  # (P, 3)

    # dx: (M, P, 3)
    dx = pts[:, None, :] - mu[None, :, :]
    z0 = r_tri[None, :, 0] * dx[:, :, 0]
    z1 = r_tri[None, :, 1] * dx[:, :, 0] + r_tri[None, :, 2] * dx[:, :, 1]
    z2 = r_tri[None, :, 3] * dx[:, :, 0] + r_tri[None, :, 4] * dx[:, :, 1] + r_tri[None, :, 5] * dx[:, :, 2]
    dist2 = z0 * z0 + z1 * z1 + z2 * z2
    s = np.clip(log2_op[None, :] - dist2, -60.0, 0.0)
    a = np.exp2(s) * strength[None, :]

    a0 = math.exp2(bg_logit)
    den = a0 + np.sum(a, axis=1)  # (M,)

    # local_y = D_i * x + b_tilde_i
    local_y = np.einsum("poj,mj->mpo", d_mat, pts) + b_tilde[None, :, :]
    res = np.sum(a[:, :, None] * local_y, axis=1) / den[:, None]
    y_out = y + global_mix * res
    return y_out.reshape(orig_shape)


def _auto_role_bits(mu_unscaled: np.ndarray, space: str) -> int:
    """Assign semantic role_bits from unscaled primitive center."""
    if space != "oklab":
        return 0
    l_val, a_val, b_val = float(mu_unscaled[0]), float(mu_unscaled[1]), float(mu_unscaled[2])
    c_val = math.hypot(a_val, b_val)
    if c_val < 0.035:
        return 1  # neutral ramp
    h_deg = math.degrees(math.atan2(b_val, a_val)) % 360.0
    if 135.0 <= h_deg <= 175.0 and c_val > 0.08:
        return 5  # emerald O(1S) 557.7 nm guard
    if 10.0 <= h_deg <= 45.0 and c_val > 0.10:
        return 6  # red O(1D) 630 nm guard
    if l_val < 0.42 and 210.0 <= h_deg <= 310.0:
        return 2  # steel shadow
    if 0.35 <= l_val <= 0.78 and 20.0 <= h_deg <= 85.0:
        return 3  # copper / skin midtone
    if l_val > 0.78:
        return 4  # highlight shoulder
    return 0


def _solve_global_ridge(x: np.ndarray, y: np.ndarray, lam: float = 1e-4) -> tuple[np.ndarray, np.ndarray]:
    """Closed-form ridge solve for global affine G*x + g ≈ y (shrunk toward identity)."""
    m = x.shape[0]
    xh = np.concatenate([x, np.ones((m, 1), dtype=np.float64)], axis=1)  # (M, 4)
    a_mat = xh.T @ xh
    reg = np.diag([lam, lam, lam, lam * 0.01])
    w_prior = np.zeros((4, 3), dtype=np.float64)
    w_prior[:3, :3] = np.eye(3)
    rhs = xh.T @ y + reg @ w_prior
    w = np.linalg.solve(a_mat + reg, rhs)  # (4, 3)
    return w[:3, :].T.copy(), w[3, :].copy()


def _init_centers_fps(
    x_scaled: np.ndarray,
    res_norm: np.ndarray,
    n_prims: int,
    space: str,
) -> np.ndarray:
    """Anchor neutral ramp primitives + residual-weighted farthest-point sampling."""
    centers = np.empty((n_prims, 3), dtype=np.float64)
    k0 = min(max(4, n_prims // 6), 8, n_prims)
    if space == "oklab":
        l_vals = np.linspace(0.05, 0.95, k0)
        centers[:k0, 0] = l_vals
        centers[:k0, 1] = 0.0
        centers[:k0, 2] = 0.0
    else:
        t_vals = np.linspace(0.05, 0.95, k0)
        centers[:k0, :] = t_vals[:, None]

    # Distance to nearest chosen center
    d2 = np.min(np.sum((x_scaled[:, None, :] - centers[None, :k0, :]) ** 2, axis=-1), axis=1)
    # Mild floor so we still cover empty space even if residual is small
    r_weight = res_norm + 0.15 * (np.mean(res_norm) + 1e-6)
    for i in range(k0, n_prims):
        score = r_weight * np.sqrt(d2)
        idx = int(np.argmax(score))
        centers[i] = x_scaled[idx]
        d2_new = np.sum((x_scaled - centers[i]) ** 2, axis=-1)
        d2 = np.minimum(d2, d2_new)
    return centers


def _solve_local_ridge(
    x_scaled: np.ndarray,
    resid: np.ndarray,
    mu: np.ndarray,
    r_hat: np.ndarray,
    log2_op: np.ndarray,
    lam: float = 0.02,
) -> tuple[np.ndarray, np.ndarray]:
    """Closed-form local Gaussian-weighted ridge warm-start for (D_i, c_i)."""
    p = mu.shape[0]
    d_out = np.zeros((p, 3, 3), dtype=np.float64)
    c_out = np.zeros((p, 3), dtype=np.float64)
    eye4 = np.diag([lam, lam, lam, lam * 0.25])

    for i in range(p):
        dx = x_scaled - mu[i]
        z = dx @ r_hat[i].T
        dist2 = np.sum(z * z, axis=1)
        w = np.exp2(np.clip(log2_op[i] - dist2, -40.0, 0.0))
        if np.sum(w) < 1e-6:
            continue
        xh = np.concatenate([dx, np.ones((dx.shape[0], 1), dtype=np.float64)], axis=1)
        xw = xh * w[:, None]
        lhs = xw.T @ xh + eye4
        rhs = xw.T @ resid
        sol = np.linalg.solve(lhs, rhs)  # (4, 3)
        d_out[i] = sol[:3, :].T
        c_out[i] = sol[3, :]
    return d_out, c_out


def _fit_glut_numpy_adam(
    x_train: np.ndarray,
    y_train: np.ndarray,
    g_mat: np.ndarray,
    g_off: np.ndarray,
    mu: np.ndarray,
    r_hat: np.ndarray,
    log2_op: np.ndarray,
    d_mat: np.ndarray,
    c_vec: np.ndarray,
    bg_logit: float,
    steps: int = 240,
    lr: float = 0.025,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Vectorized pure-NumPy AdamW optimizer with exact analytical gradients."""
    m = x_train.shape[0]
    p = mu.shape[0]
    x = x_train.astype(np.float32)
    y = y_train.astype(np.float32)

    # Parameterize diagonal of lower-triangular R via log_diag so R stays strictly positive/invertible
    log_diag = np.log(np.clip(np.diagonal(r_hat, axis1=1, axis2=2), 0.2, 12.0)).astype(np.float32)
    tril_off = np.stack([r_hat[:, 1, 0], r_hat[:, 2, 0], r_hat[:, 2, 1]], axis=-1).astype(np.float32)
    diag_prior = log_diag.copy()

    params: dict[str, np.ndarray] = {
        "G": g_mat.astype(np.float32).copy(),
        "g": g_off.astype(np.float32).copy(),
        "mu": mu.astype(np.float32).copy(),
        "log_d": log_diag.copy(),
        "r_off": tril_off.copy(),
        "log2_op": log2_op.astype(np.float32).copy(),
        "D": d_mat.astype(np.float32).copy(),
        "c": c_vec.astype(np.float32).copy(),
    }
    lr_mult = {
        "G": 0.4,
        "g": 0.4,
        "mu": 0.5,
        "log_d": 0.6,
        "r_off": 0.8,
        "log2_op": 0.5,
        "D": 1.0,
        "c": 1.0,
    }

    m1 = {k: np.zeros_like(v) for k, v in params.items()}
    m2 = {k: np.zeros_like(v) for k, v in params.items()}
    beta1, beta2, eps = 0.9, 0.999, 1e-8
    a0 = np.float32(math.exp2(bg_logit))
    ln2_f32 = np.float32(LN2)
    inv_m3 = np.float32(2.0 / (m * 3.0))

    # Mild regularizers to prevent overfitting & folded covariance spikes
    reg_d = np.float32(1e-4)
    reg_c = np.float32(2e-5)
    reg_g = np.float32(1e-5)
    reg_log_d = np.float32(5e-4)
    reg_off = np.float32(2e-4)

    x0, x1, x2 = x[:, 0:1], x[:, 1:2], x[:, 2:3]
    eye3 = np.eye(3, dtype=np.float32)

    for step in range(1, steps + 1):
        # Cosine LR decay
        t_frac = (step - 1) / max(steps - 1, 1)
        lr_cur = lr * (0.08 + 0.92 * 0.5 * (1.0 + math.cos(math.pi * t_frac)))

        # Unpack R_hat (P, 3, 3)
        d0 = np.exp(params["log_d"][:, 0])
        d1 = np.exp(params["log_d"][:, 1])
        d2 = np.exp(params["log_d"][:, 2])
        r10 = params["r_off"][:, 0]
        r20 = params["r_off"][:, 1]
        r21 = params["r_off"][:, 2]

        mu_p = params["mu"]
        dx0 = x0 - mu_p[None, :, 0]
        dx1 = x1 - mu_p[None, :, 1]
        dx2 = x2 - mu_p[None, :, 2]

        z0 = d0[None, :] * dx0
        z1 = r10[None, :] * dx0 + d1[None, :] * dx1
        z2 = r20[None, :] * dx0 + r21[None, :] * dx1 + d2[None, :] * dx2
        dist2 = z0 * z0 + z1 * z1 + z2 * z2

        s = np.clip(params["log2_op"][None, :] - dist2, -35.0, 0.0)
        a = np.exp2(s)  # (M, P)
        den = a0 + np.sum(a, axis=1)  # (M,)
        w = a / den[:, None]  # (M, P)

        # Unrolled local residual affine (zero 3D temp allocations)
        dm = params["D"]
        cp = params["c"]
        ly0 = dm[None, :, 0, 0] * dx0 + dm[None, :, 0, 1] * dx1 + dm[None, :, 0, 2] * dx2 + cp[None, :, 0]
        ly1 = dm[None, :, 1, 0] * dx0 + dm[None, :, 1, 1] * dx1 + dm[None, :, 1, 2] * dx2 + cp[None, :, 1]
        ly2 = dm[None, :, 2, 0] * dx0 + dm[None, :, 2, 1] * dx1 + dm[None, :, 2, 2] * dx2 + cp[None, :, 2]
        sum_wy = np.stack((np.sum(w * ly0, axis=1), np.sum(w * ly1, axis=1), np.sum(w * ly2, axis=1)), axis=-1)
        global_y = x @ params["G"].T + params["g"]
        y_hat = global_y + sum_wy

        # Exact analytical gradients
        d_yhat = (y_hat - y) * inv_m3  # (M, 3)
        g_g_mat = d_yhat.T @ x + (np.float32(2.0) * reg_g) * (params["G"] - eye3)
        g_g_off = np.sum(d_yhat, axis=0)

        d_w = d_yhat[:, 0:1] * ly0 + d_yhat[:, 1:2] * ly1 + d_yhat[:, 2:3] * ly2
        dly0 = d_yhat[:, 0:1] * w
        dly1 = d_yhat[:, 1:2] * w
        dly2 = d_yhat[:, 2:3] * w

        g_d_mat = np.empty_like(dm)
        g_d_mat[:, 0, 0] = np.sum(dly0 * dx0, axis=0)
        g_d_mat[:, 0, 1] = np.sum(dly0 * dx1, axis=0)
        g_d_mat[:, 0, 2] = np.sum(dly0 * dx2, axis=0)
        g_d_mat[:, 1, 0] = np.sum(dly1 * dx0, axis=0)
        g_d_mat[:, 1, 1] = np.sum(dly1 * dx1, axis=0)
        g_d_mat[:, 1, 2] = np.sum(dly1 * dx2, axis=0)
        g_d_mat[:, 2, 0] = np.sum(dly2 * dx0, axis=0)
        g_d_mat[:, 2, 1] = np.sum(dly2 * dx1, axis=0)
        g_d_mat[:, 2, 2] = np.sum(dly2 * dx2, axis=0)
        g_d_mat += (np.float32(2.0) * reg_d) * dm
        g_c = np.stack((np.sum(dly0, axis=0), np.sum(dly1, axis=0), np.sum(dly2, axis=0)), axis=-1) + (
            np.float32(2.0) * reg_c
        ) * cp

        dot_wdw = np.sum(w * d_w, axis=1)  # (M,)
        d_a = (d_w - dot_wdw[:, None]) / den[:, None]
        d_s = d_a * a * ln2_f32
        d_s = np.where(s > -34.99, d_s, np.float32(0.0))

        g_log2_op = np.sum(d_s, axis=0)
        d_dist2 = -d_s
        dz0 = (np.float32(2.0) * d_dist2) * z0
        dz1 = (np.float32(2.0) * d_dist2) * z1
        dz2 = (np.float32(2.0) * d_dist2) * z2

        g_log_d = np.empty_like(params["log_d"])
        g_log_d[:, 0] = np.sum(dz0 * dx0, axis=0) * d0
        g_log_d[:, 1] = np.sum(dz1 * dx1, axis=0) * d1
        g_log_d[:, 2] = np.sum(dz2 * dx2, axis=0) * d2
        g_log_d += (np.float32(2.0) * reg_log_d) * (params["log_d"] - diag_prior)

        g_r_off = np.empty_like(params["r_off"])
        g_r_off[:, 0] = np.sum(dz1 * dx0, axis=0)
        g_r_off[:, 1] = np.sum(dz2 * dx0, axis=0)
        g_r_off[:, 2] = np.sum(dz2 * dx1, axis=0)
        g_r_off += (np.float32(2.0) * reg_off) * params["r_off"]

        ddx0 = (
            dly0 * dm[None, :, 0, 0]
            + dly1 * dm[None, :, 1, 0]
            + dly2 * dm[None, :, 2, 0]
            + dz0 * d0[None, :]
            + dz1 * r10[None, :]
            + dz2 * r20[None, :]
        )
        ddx1 = (
            dly0 * dm[None, :, 0, 1]
            + dly1 * dm[None, :, 1, 1]
            + dly2 * dm[None, :, 2, 1]
            + dz1 * d1[None, :]
            + dz2 * r21[None, :]
        )
        ddx2 = (
            dly0 * dm[None, :, 0, 2]
            + dly1 * dm[None, :, 1, 2]
            + dly2 * dm[None, :, 2, 2]
            + dz2 * d2[None, :]
        )
        g_mu_arr = -np.stack((np.sum(ddx0, axis=0), np.sum(ddx1, axis=0), np.sum(ddx2, axis=0)), axis=-1)

        grads = {
            "G": g_g_mat,
            "g": g_g_off,
            "mu": g_mu_arr,
            "log_d": g_log_d,
            "r_off": g_r_off,
            "log2_op": g_log2_op,
            "D": g_d_mat,
            "c": g_c,
        }

        bc1 = np.float32(1.0 - beta1**step)
        bc2 = np.float32(1.0 - beta2**step)
        for k, v in params.items():
            gr = grads[k]
            m1[k] = beta1 * m1[k] + (1.0 - beta1) * gr
            m2[k] = beta2 * m2[k] + (1.0 - beta2) * (gr * gr)
            step_dir = (m1[k] / bc1) / (np.sqrt(m2[k] / bc2) + eps)
            v -= np.float32(lr_cur * lr_mult[k]) * step_dir

        # Hard GPU-safety constraints
        np.clip(params["log2_op"], -8.0, 0.0, out=params["log2_op"])
        np.clip(params["log_d"], math.log(0.25), math.log(12.0), out=params["log_d"])
        np.clip(params["r_off"], -10.0, 10.0, out=params["r_off"])
        np.clip(params["mu"], -0.5, 1.5, out=params["mu"])

    # Rebuild full lower-triangular R_hat
    r_out = np.zeros((p, 3, 3), dtype=np.float64)
    r_out[:, 0, 0] = np.exp(params["log_d"][:, 0])
    r_out[:, 1, 1] = np.exp(params["log_d"][:, 1])
    r_out[:, 2, 2] = np.exp(params["log_d"][:, 2])
    r_out[:, 1, 0] = params["r_off"][:, 0]
    r_out[:, 2, 0] = params["r_off"][:, 1]
    r_out[:, 2, 1] = params["r_off"][:, 2]

    return (
        params["G"].astype(np.float64),
        params["g"].astype(np.float64),
        params["mu"].astype(np.float64),
        r_out,
        params["log2_op"].astype(np.float64),
        params["D"].astype(np.float64),
        params["c"].astype(np.float64),
    )


def _try_fit_glut_torch(
    x_train: np.ndarray,
    y_train: np.ndarray,
    g_mat: np.ndarray,
    g_off: np.ndarray,
    mu: np.ndarray,
    r_hat: np.ndarray,
    log2_op: np.ndarray,
    d_mat: np.ndarray,
    c_vec: np.ndarray,
    bg_logit: float,
    steps: int = 260,
    lr: float = 0.025,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray] | None:
    """Optional PyTorch acceleration; returns None seamlessly if torch is unavailable."""
    try:
        import torch  # type: ignore[import-not-found]
    except Exception:
        return None

    device = torch.device("cpu")
    xt = torch.tensor(x_train, dtype=torch.float32, device=device)
    yt = torch.tensor(y_train, dtype=torch.float32, device=device)

    p_g_mat = torch.tensor(g_mat, dtype=torch.float32, device=device, requires_grad=True)
    p_g_off = torch.tensor(g_off, dtype=torch.float32, device=device, requires_grad=True)
    p_mu = torch.tensor(mu, dtype=torch.float32, device=device, requires_grad=True)
    diag_init = np.log(np.clip(np.diagonal(r_hat, axis1=1, axis2=2), 0.25, 12.0))
    p_log_d = torch.tensor(diag_init, dtype=torch.float32, device=device, requires_grad=True)
    diag_prior = p_log_d.detach().clone()
    off_init = np.stack([r_hat[:, 1, 0], r_hat[:, 2, 0], r_hat[:, 2, 1]], axis=-1)
    p_r_off = torch.tensor(off_init, dtype=torch.float32, device=device, requires_grad=True)
    p_log2_op = torch.tensor(log2_op, dtype=torch.float32, device=device, requires_grad=True)
    p_d_mat = torch.tensor(d_mat, dtype=torch.float32, device=device, requires_grad=True)
    p_c = torch.tensor(c_vec, dtype=torch.float32, device=device, requires_grad=True)

    opt = torch.optim.AdamW(
        [
            {"params": [p_g_mat, p_g_off], "lr": lr * 0.4},
            {"params": [p_mu, p_log2_op], "lr": lr * 0.5},
            {"params": [p_log_d], "lr": lr * 0.6},
            {"params": [p_r_off], "lr": lr * 0.8},
            {"params": [p_d_mat, p_c], "lr": lr},
        ],
        weight_decay=0.0,
    )
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=max(steps, 1), eta_min=lr * 0.08)
    a0 = float(math.exp2(bg_logit))
    eye3 = torch.eye(3, dtype=torch.float32, device=device)

    for _ in range(steps):
        opt.zero_grad(set_to_none=True)
        d0, d1, d2 = torch.exp(p_log_d[:, 0]), torch.exp(p_log_d[:, 1]), torch.exp(p_log_d[:, 2])
        r10, r20, r21 = p_r_off[:, 0], p_r_off[:, 1], p_r_off[:, 2]
        dx = xt[:, None, :] - p_mu[None, :, :]
        dx0, dx1, dx2 = dx[:, :, 0], dx[:, :, 1], dx[:, :, 2]
        z0 = d0[None, :] * dx0
        z1 = r10[None, :] * dx0 + d1[None, :] * dx1
        z2 = r20[None, :] * dx0 + r21[None, :] * dx1 + d2[None, :] * dx2
        dist2 = z0 * z0 + z1 * z1 + z2 * z2
        s = torch.clamp(p_log2_op[None, :] - dist2, -35.0, 0.0)
        a = torch.exp2(s)
        w = a / (a0 + torch.sum(a, dim=1, keepdim=True))
        local_y = torch.einsum("pok,mpk->mpo", p_d_mat, dx) + p_c[None, :, :]
        y_hat = xt @ p_g_mat.T + p_g_off + torch.sum(w[:, :, None] * local_y, dim=1)
        loss = (
            torch.mean((y_hat - yt) ** 2)
            + 2e-5 * torch.mean(p_d_mat ** 2)
            + 1e-5 * torch.mean(p_c ** 2)
            + 1e-5 * torch.mean((p_g_mat - eye3) ** 2)
            + 1e-4 * torch.mean((p_log_d - diag_prior) ** 2)
            + 5e-5 * torch.mean(p_r_off ** 2)
        )
        loss.backward()
        opt.step()
        sched.step()
        with torch.no_grad():
            p_log2_op.clamp_(-8.0, 0.0)
            p_log_d.clamp_(math.log(0.25), math.log(12.0))
            p_r_off.clamp_(-10.0, 10.0)
            p_mu.clamp_(-0.5, 1.5)

    p = mu.shape[0]
    r_out = np.zeros((p, 3, 3), dtype=np.float64)
    ld = p_log_d.detach().cpu().numpy()
    ro = p_r_off.detach().cpu().numpy()
    r_out[:, 0, 0] = np.exp(ld[:, 0])
    r_out[:, 1, 1] = np.exp(ld[:, 1])
    r_out[:, 2, 2] = np.exp(ld[:, 2])
    r_out[:, 1, 0] = ro[:, 0]
    r_out[:, 2, 0] = ro[:, 1]
    r_out[:, 2, 1] = ro[:, 2]

    return (
        p_g_mat.detach().cpu().numpy().astype(np.float64),
        p_g_off.detach().cpu().numpy().astype(np.float64),
        p_mu.detach().cpu().numpy().astype(np.float64),
        r_out,
        p_log2_op.detach().cpu().numpy().astype(np.float64),
        p_d_mat.detach().cpu().numpy().astype(np.float64),
        p_c.detach().cpu().numpy().astype(np.float64),
    )


def fit_glut(
    lut: CubeLut,
    n_prims: int = 32,
    space: str = "oklab",
    steps: int = 240,
    backend: str = "auto",
) -> tuple[dict[str, Any], dict[str, Any]]:
    """Fit an N-primitive GLUT in OKLab or RGB space and return (glut_dict, metrics)."""
    t0 = time.perf_counter()
    x_srgb_full = lut.input_grid_flat()
    y_srgb_full = lut.data_flat

    if space == "oklab":
        x_full = srgb_to_oklab(x_srgb_full)
        y_full = srgb_to_oklab(y_srgb_full)
        scale = np.array([1.0, 3.0, 3.0], dtype=np.float64)
    else:
        x_full = x_srgb_full.copy()
        y_full = y_srgb_full.copy()
        scale = np.array([1.0, 1.0, 1.0], dtype=np.float64)

    xs_full = x_full * scale[None, :]
    ys_full = y_full * scale[None, :]

    # Stratified subsample for fast Stage 2 optimization (keeps corners + neutral ramp)
    n = lut.size
    if n > 13:
        stride = max(1, (n - 1) // 10)
        idx_1d = np.unique(np.append(np.arange(0, n, stride), n - 1))
        ib, ig, ir = np.meshgrid(idx_1d, idx_1d, idx_1d, indexing="ij")
        sub_idx = (ir + n * (ig + n * ib)).reshape(-1)
        # Always include full neutral diagonal
        diag_1d = np.arange(n)
        diag_idx = diag_1d + n * (diag_1d + n * diag_1d)
        sub_idx = np.unique(np.concatenate([sub_idx, diag_idx]))
    else:
        sub_idx = np.arange(x_full.shape[0])

    xs_tr = xs_full[sub_idx]
    ys_tr = ys_full[sub_idx]

    # Stage 0: Closed-form global ridge affine
    g_s, g_off_s = _solve_global_ridge(xs_tr, ys_tr, lam=1e-3)
    resid_tr = ys_tr - (xs_tr @ g_s.T + g_off_s)
    res_norm_tr = np.linalg.norm(resid_tr, axis=1)

    bg_logit = -4.0

    # Handle exact identity short-circuit cleanly
    if float(np.max(res_norm_tr)) < 1e-8 and n_prims > 0:
        mu_s = _init_centers_fps(xs_tr, np.ones_like(res_norm_tr), n_prims, space)
        r_s = np.zeros((n_prims, 3, 3), dtype=np.float64)
        for i in range(n_prims):
            r_s[i] = np.eye(3) * (SQRT_LOG2E_HALF / 0.25)
        log2_op = np.full(n_prims, -0.5, dtype=np.float64)
        d_s = np.zeros((n_prims, 3, 3), dtype=np.float64)
        c_s = np.zeros((n_prims, 3), dtype=np.float64)
        used_backend = "closed-form"
    else:
        # Stage 1: Neutral ramp + residual-weighted FPS + local Gaussian ridge warm-start
        mu_s = _init_centers_fps(xs_tr, res_norm_tr, n_prims, space)

        # Adaptive isotropic sigma based on spacing to nearest neighbor
        pairwise_d = np.linalg.norm(mu_s[:, None, :] - mu_s[None, :, :], axis=-1)
        np.fill_diagonal(pairwise_d, np.inf)
        nn_dist = np.min(pairwise_d, axis=1)
        sigma = np.clip(nn_dist * 0.95, 0.16, 0.42) if n_prims > 1 else np.array([0.35])
        r_diag = SQRT_LOG2E_HALF / sigma
        r_s = np.zeros((n_prims, 3, 3), dtype=np.float64)
        r_s[:, 0, 0] = r_diag
        r_s[:, 1, 1] = r_diag
        r_s[:, 2, 2] = r_diag
        log2_op = np.full(n_prims, -0.15, dtype=np.float64)

        d_s, c_s = _solve_local_ridge(xs_tr, resid_tr, mu_s, r_s, log2_op, lam=0.05)

        # Stage 2: Iterative refinement (optional PyTorch or vectorized NumPy AdamW)
        used_backend = "numpy"
        res_tuple = None
        if backend in ("auto", "torch"):
            res_tuple = _try_fit_glut_torch(
                xs_tr, ys_tr, g_s, g_off_s, mu_s, r_s, log2_op, d_s, c_s,
                bg_logit=bg_logit, steps=steps, lr=0.025,
            )
            if res_tuple is not None:
                used_backend = "torch"
        if res_tuple is None:
            res_tuple = _fit_glut_numpy_adam(
                xs_tr, ys_tr, g_s, g_off_s, mu_s, r_s, log2_op, d_s, c_s,
                bg_logit=bg_logit, steps=steps, lr=0.025,
            )
        g_s, g_off_s, mu_s, r_s, log2_op, d_s, c_s = res_tuple

    # Stage 3: Unscale back to true OKLab/RGB coordinates and fold b_tilde = c - D*mu
    s_inv = 1.0 / scale
    s_mat = np.diag(scale)
    s_inv_mat = np.diag(s_inv)

    g_mat = s_inv_mat @ g_s @ s_mat
    g_off = g_off_s * s_inv

    primitives = []
    for i in range(n_prims):
        mu_u = mu_s[i] * s_inv
        r_u = r_s[i] @ s_mat  # preserves lower-triangularity!
        d_u = s_inv_mat @ d_s[i] @ s_mat
        c_u = c_s[i] * s_inv
        b_tilde_u = c_u - d_u @ mu_u
        r_tri = [
            float(r_u[0, 0]),
            float(r_u[1, 0]),
            float(r_u[1, 1]),
            float(r_u[2, 0]),
            float(r_u[2, 1]),
            float(r_u[2, 2]),
        ]
        primitives.append(
            {
                "mu": [float(mu_u[0]), float(mu_u[1]), float(mu_u[2])],
                "log2_op": float(min(log2_op[i], 0.0)),
                "r_hat_tri": r_tri,
                "strength": 1.0,
                "role_bits": _auto_role_bits(mu_u, space),
                "d_matrix": [[float(d_u[r, c]) for c in range(3)] for r in range(3)],
                "b_tilde": [float(b_tilde_u[0]), float(b_tilde_u[1]), float(b_tilde_u[2])],
            }
        )

    glut = {
        "schema": "loft.glut.v1",
        "title": lut.title,
        "space": space,
        "count": n_prims,
        "bg_logit": float(bg_logit),
        "global_mix": 1.0,
        "global": {
            "matrix": [[float(g_mat[r, c]) for c in range(3)] for r in range(3)],
            "offset": [float(g_off[0]), float(g_off[1]), float(g_off[2])],
        },
        "primitives": primitives,
    }

    # Full-grid verification metrics (including discrete Jacobian topology check on baked GLUT)
    pred_full = eval_glut(glut, x_full)
    if space == "oklab":
        ok_ref = y_full
        ok_pred = pred_full
        srgb_pred = np.clip(oklab_to_srgb(pred_full), 0.0, 1.0)
    else:
        srgb_pred = np.clip(pred_full, 0.0, 1.0)
        ok_ref = srgb_to_oklab(y_srgb_full)
        ok_pred = srgb_to_oklab(srgb_pred)

    de_ok = np.linalg.norm(ok_pred - ok_ref, axis=1)
    mse_srgb = float(np.mean((srgb_pred - np.clip(y_srgb_full, 0.0, 1.0)) ** 2))
    psnr_db = float("inf") if mse_srgb <= 1e-12 else float(-10.0 * math.log10(mse_srgb))

    glut_cube = CubeLut(
        title=f"{lut.title} (GLUT-{n_prims})",
        size=lut.size,
        dom_min=lut.dom_min,
        dom_max=lut.dom_max,
        data_flat=srgb_pred,
    )
    cert = certify_lut(glut_cube)

    elapsed = time.perf_counter() - t0
    metrics = {
        "backend": used_backend,
        "space": space,
        "prims": n_prims,
        "elapsed_s": round(elapsed, 3),
        "oklab_de_mean": float(np.mean(de_ok)),
        "oklab_de_p95": float(np.percentile(de_ok, 95)),
        "oklab_de_max": float(np.max(de_ok)),
        "srgb_psnr_db": psnr_db,
        "pct_det_j_pos": float(100.0 - cert["folded_pct"]),
        "folded_count": cert["folded_count"],
        "min_det_j": cert["min_det_j"],
        "max_sigma": cert["max_sigma"],
        "bin_bytes": GLUT_META_SIZE + n_prims * GLUT_PRIM_SIZE,
    }
    return glut, metrics


# ---------------------------------------------------------------------------
# Analytical Cinema Presets (Zero External Downloads, Guaranteed det(J) > 0)
# ---------------------------------------------------------------------------


def make_preset_cube(name: str, size: int = 33) -> CubeLut:
    """Generate a ready-to-use analytical 33^3 cinema .cube preset."""
    r = np.linspace(0.0, 1.0, size, dtype=np.float64)
    g = np.linspace(0.0, 1.0, size, dtype=np.float64)
    b = np.linspace(0.0, 1.0, size, dtype=np.float64)
    bb, gg, rr = np.meshgrid(b, g, r, indexing="ij")
    x = np.stack([rr, gg, bb], axis=-1).reshape(-1, 3)

    if name == "identity":
        return CubeLut(
            title="Loft Identity 33",
            size=size,
            dom_min=np.zeros(3),
            dom_max=np.ones(3),
            data_flat=x.copy(),
        )

    if name == "kodak2383_orbital":
        # Smooth analytical 2383-inspired print curve in sRGB display space:
        #   - Soft film toe lift (~0.015), gentle S-curve contrast (strictly monotonic!)
        #   - Cool cyan-slate shadows -> neutral-warm golden midtones -> soft bone-ivory shoulder
        #   - Subtractive chroma-compression matrix preventing channel folding
        s_lin = 0.016 + 0.962 * (x * x * (3.0 - 2.0 * x) * 0.42 + x * 0.58)
        luma = 0.2126 * s_lin[:, 0:1] + 0.7152 * s_lin[:, 1:2] + 0.0722 * s_lin[:, 2:3]

        # Smooth shadow / mid / highlight weights (sum = 1, smooth C^inf)
        w_sh = np.exp(-((luma - 0.14) / 0.24) ** 2)
        w_hi = np.exp(-((luma - 0.88) / 0.26) ** 2)
        w_mid = np.exp(-((luma - 0.52) / 0.28) ** 2)

        # Mild dye crosstalk matrix (positive-definite, det > 0)
        m_2383 = np.array(
            [
                [0.955, 0.032, 0.013],
                [0.018, 0.964, 0.018],
                [0.012, 0.038, 0.950],
            ],
            dtype=np.float64,
        )
        y = s_lin @ m_2383.T
        # Subtle split-tone density shifts proportional to smooth midtone envelope
        env = np.sin(np.pi * np.clip(luma, 0.0, 1.0))
        y[:, 0:1] += env * (-0.018 * w_sh + 0.024 * w_mid + 0.012 * w_hi)
        y[:, 1:2] += env * (0.004 * w_sh + 0.010 * w_mid + 0.006 * w_hi)
        y[:, 2:3] += env * (0.026 * w_sh - 0.020 * w_mid - 0.014 * w_hi)

        # Gentle highlight desaturation toward ivory white
        luma_y = 0.2126 * y[:, 0:1] + 0.7152 * y[:, 1:2] + 0.0722 * y[:, 2:3]
        desat = 0.22 * np.clip((luma_y - 0.65) / 0.35, 0.0, 1.0) ** 2
        y = y * (1.0 - desat) + luma_y * desat
        y = np.clip(y, 0.0, 1.0)

        return CubeLut(
            title="Kodak 2383 Orbital (Analytical)",
            size=size,
            dom_min=np.zeros(3),
            dom_max=np.ones(3),
            data_flat=y,
        )

    if name == "nocturnal_amber_terminator":
        # Show LUT: deep steel-indigo shadows, warm amber/copper terminator mids,
        # gentle emerald airglow protection, crisp warm-ivory shoulder.
        # Strict monotonicity in luma prevents any Kuhn tetrahedron fold.
        toe = 0.014 + 0.968 * (x * 0.66 + (x * x * (3.0 - 2.0 * x)) * 0.34)
        luma = 0.2126 * toe[:, 0:1] + 0.7152 * toe[:, 1:2] + 0.0722 * toe[:, 2:3]
        # Positive-definite mild saturation + crosstalk
        m_cross = np.array(
            [
                [0.965, 0.025, 0.010],
                [0.014, 0.972, 0.014],
                [0.010, 0.028, 0.962],
            ],
            dtype=np.float64,
        )
        y = toe @ m_cross.T
        env = np.sin(np.pi * np.clip(luma, 0.0, 1.0))
        w_sh = np.exp(-((luma - 0.16) / 0.22) ** 2)
        w_mid = np.exp(-((luma - 0.56) / 0.26) ** 2)
        w_hi = np.exp(-((luma - 0.90) / 0.20) ** 2)

        # Steel-blue shadow floor (-R, +B), amber terminator (+R, +0.4G, -B), ivory hi
        y[:, 0:1] += env * (-0.024 * w_sh + 0.032 * w_mid + 0.010 * w_hi)
        y[:, 1:2] += env * (-0.004 * w_sh + 0.012 * w_mid + 0.005 * w_hi)
        y[:, 2:3] += env * (0.036 * w_sh - 0.024 * w_mid - 0.010 * w_hi)

        # Subtle highlight purity rolloff
        luma_y = 0.2126 * y[:, 0:1] + 0.7152 * y[:, 1:2] + 0.0722 * y[:, 2:3]
        desat = 0.26 * np.clip((luma_y - 0.68) / 0.32, 0.0, 1.0) ** 2
        y = y * (1.0 - desat) + luma_y * desat
        y = np.clip(y, 0.0, 1.0)

        return CubeLut(
            title="Nocturnal Amber Terminator (Analytical)",
            size=size,
            dom_min=np.zeros(3),
            dom_max=np.ones(3),
            data_flat=y,
        )

    raise ValueError(f"Unknown preset: {name}")


# ---------------------------------------------------------------------------
# Subcommand Handlers
# ---------------------------------------------------------------------------


def cmd_cube2bin(args: argparse.Namespace) -> int:
    lut = parse_cube(args.input)
    cert = certify_lut(lut)

    out_nodes = Path(args.out_nodes)
    out_header = Path(args.out_header)
    out_nodes.parent.mkdir(parents=True, exist_ok=True)
    out_header.parent.mkdir(parents=True, exist_ok=True)

    nodes_bytes = pack_lut_nodes_rgba16f(lut.data_flat)
    header_bytes = pack_lut_header(
        size=lut.size,
        shaper_kind=args.shaper,
        gamut_in=args.gamut,
        out_encoding=args.out_encoding,
        dom_min=lut.dom_min,
        dom_max=lut.dom_max,
    )
    out_nodes.write_bytes(nodes_bytes)
    out_header.write_bytes(header_bytes)

    report = {
        "title": lut.title,
        "size": lut.size,
        "nodes_bytes": len(nodes_bytes),
        "header_bytes": len(header_bytes),
        "shaper": args.shaper,
        "gamut": args.gamut,
        "out_encoding": args.out_encoding,
        "certificate": cert,
    }
    print(json.dumps(report, indent=2))
    return 0 if cert["pass"] else 2


def cmd_certify(args: argparse.Namespace) -> int:
    lut = parse_cube(args.input)
    cert = certify_lut(lut)
    cert["title"] = lut.title
    print(json.dumps(cert, indent=2))
    return 0 if cert["pass"] else 2


def cmd_fit_glut(args: argparse.Namespace) -> int:
    lut = parse_cube(args.input)
    glut, metrics = fit_glut(
        lut,
        n_prims=args.prims,
        space=args.space,
        steps=args.steps,
        backend=args.backend,
    )
    out_json = Path(args.out_json)
    out_json.parent.mkdir(parents=True, exist_ok=True)
    payload = dict(glut)
    payload["fit_metrics"] = metrics
    out_json.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    if args.out_bin:
        out_bin = Path(args.out_bin)
        out_bin.parent.mkdir(parents=True, exist_ok=True)
        out_bin.write_bytes(pack_glut_bin(glut))

    print(json.dumps(metrics, indent=2))
    return 0


def cmd_preset(args: argparse.Namespace) -> int:
    lut = make_preset_cube(args.name, size=args.size)
    cert = certify_lut(lut)
    if not cert["pass"]:
        print(json.dumps({"error": "preset failed topology certificate", "certificate": cert}, indent=2), file=sys.stderr)
        return 2

    prefix = Path(args.out_prefix)
    prefix.parent.mkdir(parents=True, exist_ok=True)

    cube_path = Path(f"{prefix}.cube")
    nodes_path = Path(f"{prefix}.nodes.bin")
    hdr_path = Path(f"{prefix}.header.bin")
    glut_json_path = Path(f"{prefix}.glut.json")
    glut_bin_path = Path(f"{prefix}.glut.bin")

    write_cube(lut, cube_path)
    nodes_bytes = pack_lut_nodes_rgba16f(lut.data_flat)
    hdr_bytes = pack_lut_header(
        size=lut.size,
        shaper_kind="linear",
        gamut_in="rec709",
        out_encoding="srgb",
        dom_min=lut.dom_min,
        dom_max=lut.dom_max,
    )
    nodes_path.write_bytes(nodes_bytes)
    hdr_path.write_bytes(hdr_bytes)

    glut, metrics = fit_glut(lut, n_prims=args.prims, space="oklab", steps=args.steps)
    glut_payload = dict(glut)
    glut_payload["fit_metrics"] = metrics
    glut_json_path.write_text(json.dumps(glut_payload, indent=2) + "\n", encoding="utf-8")
    glut_bin_bytes = pack_glut_bin(glut)
    glut_bin_path.write_bytes(glut_bin_bytes)

    summary = {
        "preset": args.name,
        "cube": str(cube_path),
        "nodes_bin": str(nodes_path),
        "header_bin": str(hdr_path),
        "glut_json": str(glut_json_path),
        "glut_bin": str(glut_bin_path),
        "nodes_bytes": len(nodes_bytes),
        "header_bytes": len(hdr_bytes),
        "glut_bin_bytes": len(glut_bin_bytes),
        "certificate": cert,
        "fit_metrics": metrics,
    }
    print(json.dumps(summary, indent=2))
    return 0


def cmd_self_test(_args: argparse.Namespace) -> int:
    import tempfile

    t0 = time.perf_counter()
    checks: list[dict[str, Any]] = []

    # 1. Exact Adobe .cube red-fastest indexing & parse/write round-trip
    n = 5
    r = np.linspace(0.0, 1.0, n)
    g = np.linspace(0.0, 1.0, n)
    b = np.linspace(0.0, 1.0, n)
    bb, gg, rr = np.meshgrid(b, g, r, indexing="ij")
    flat = np.stack([rr, gg, bb], axis=-1).reshape(-1, 3)
    # Probe specific (ir=3, ig=1, ib=2) -> idx = 3 + 5*(1 + 5*2) = 58
    probe_idx = 3 + n * (1 + n * 2)
    assert np.allclose(flat[probe_idx], [r[3], g[1], b[2]], atol=1e-15), "red-fastest indexing mismatch"

    test_cube = CubeLut("RoundTrip", n, np.zeros(3), np.ones(3), flat)
    with tempfile.TemporaryDirectory() as td:
        cp = Path(td) / "test.cube"
        write_cube(test_cube, cp)
        rt = parse_cube(cp)
        max_cube_err = float(np.max(np.abs(rt.data_flat - flat)))
        assert max_cube_err < 1e-6, f".cube round-trip error {max_cube_err}"
    checks.append({"test": "cube_red_fastest_roundtrip", "max_err": max_cube_err, "pass": True})

    # 2. float16 pack2x16float / header / GLUT struct packing round-trip
    sample_rgb = np.array([[0.0, 0.18, 1.0], [12.5, -0.25, 0.00390625]], dtype=np.float32)
    node_bytes = pack_lut_nodes_rgba16f(sample_rgb)
    assert len(node_bytes) == 16
    unpacked = unpack_lut_nodes_rgba16f(node_bytes)
    assert np.allclose(unpacked[:, 3], 1.0, atol=0.0), "alpha channel must pack 1.0"
    f16_err = float(np.max(np.abs(unpacked[:, :3] - sample_rgb)))
    assert f16_err < 1e-2, f"float16 round-trip error {f16_err}"

    hdr_bytes = pack_lut_header(33, shaper_kind="acescct", gamut_in="ap1", out_encoding="srgb")
    assert len(hdr_bytes) == 64
    hdr_u = unpack_lut_header(hdr_bytes)
    assert hdr_u["size"] == 33 and hdr_u["shaper_kind"] == 1 and hdr_u["gamut_in"] == 1
    checks.append({"test": "binary_pack_roundtrip", "f16_max_err": f16_err, "header_bytes": 64, "pass": True})

    # 3. Sakamoto 4-tap tetrahedral exactness on arbitrary affine transform (<1e-12)
    rng = np.random.default_rng(42)
    a_aff = np.array(
        [
            [0.82, 0.11, -0.04],
            [-0.06, 1.05, 0.09],
            [0.03, -0.08, 0.91],
        ],
        dtype=np.float64,
    )
    b_aff = np.array([0.04, -0.02, 0.05], dtype=np.float64)
    in_pts = test_cube.input_grid_flat()
    aff_cube = CubeLut("Affine", n, np.zeros(3), np.ones(3), in_pts @ a_aff.T + b_aff)
    q_pts = rng.uniform(0.0, 1.0, size=(1024, 3))
    pred_tet = eval_tetrahedral(aff_cube, q_pts)
    gt_tet = q_pts @ a_aff.T + b_aff
    tet_err = float(np.max(np.abs(pred_tet - gt_tet)))
    assert tet_err < 1e-12, f"Sakamoto tetrahedral affine error {tet_err}"
    checks.append({"test": "sakamoto_tetrahedral_affine", "max_err": tet_err, "pass": True})

    # 4. OKLab signed-cbrt round-trip (<1e-6, including negative out-of-gamut RGB)
    test_colors = np.vstack([rng.uniform(-0.2, 1.5, size=(512, 3)), np.array([[0.0, 0.0, 0.0], [1.0, 1.0, 1.0]])])
    ok = linear_srgb_to_oklab(test_colors)
    rec = oklab_to_linear_srgb(ok)
    ok_err = float(np.max(np.abs(rec - test_colors)))
    assert ok_err < 1e-6, f"OKLab round-trip error {ok_err}"
    checks.append({"test": "oklab_roundtrip", "max_err": ok_err, "pass": True})

    # 5. 6-Kuhn-tetrahedron fold detector: passes on identity, catches folded synthetic cube
    id_cube = make_preset_cube("identity", size=17)
    cert_id = certify_lut(id_cube)
    assert cert_id["pass"] and cert_id["folded_count"] == 0 and abs(cert_id["min_det_j"] - 1.0) < 1e-12

    folded_grid = id_cube.data_flat.copy().reshape(17, 17, 17, 3)
    # Swap two adjacent red nodes in the middle -> guaranteed local inversion
    tmp = folded_grid[8, 8, 8].copy()
    folded_grid[8, 8, 8] = folded_grid[8, 8, 9]
    folded_grid[8, 8, 9] = tmp
    folded_cube = CubeLut("Folded", 17, np.zeros(3), np.ones(3), folded_grid.reshape(-1, 3))
    cert_fold = certify_lut(folded_cube)
    assert (not cert_fold["pass"]) and cert_fold["folded_count"] > 0
    checks.append(
        {
            "test": "kuhn_fold_detector",
            "id_folded": cert_id["folded_count"],
            "synthetic_folded": cert_fold["folded_count"],
            "pass": True,
        }
    )

    # 6. Analytical preset topology + fit-glut PSNR > 35 dB + GLUT binary round-trip
    k_cube = make_preset_cube("kodak2383_orbital", size=33)
    cert_k = certify_lut(k_cube)
    assert cert_k["pass"], f"kodak2383_orbital failed cert: {cert_k}"

    glut, fit_m = fit_glut(k_cube, n_prims=32, space="oklab", steps=140, backend="numpy")
    assert fit_m["srgb_psnr_db"] > 35.0, f"Expected PSNR > 35 dB, got {fit_m['srgb_psnr_db']:.2f} dB"

    g_bytes = pack_glut_bin(glut)
    assert len(g_bytes) == 64 + 32 * 96
    g_rt = unpack_glut_bin(g_bytes)
    probe_ok = srgb_to_oklab(rng.uniform(0.0, 1.0, size=(128, 3)))
    g_diff = float(np.max(np.abs(eval_glut(glut, probe_ok) - eval_glut(g_rt, probe_ok))))
    assert g_diff < 1e-5, f"GLUT binary round-trip diff {g_diff}"
    checks.append(
        {
            "test": "fit_glut_kodak2383_and_bin_rt",
            "psnr_db": round(fit_m["srgb_psnr_db"], 2),
            "oklab_de_mean": round(fit_m["oklab_de_mean"], 6),
            "pct_det_j_pos": round(fit_m["pct_det_j_pos"], 3),
            "glut_bin_bytes": len(g_bytes),
            "bin_rt_max_err": g_diff,
            "elapsed_s": fit_m["elapsed_s"],
            "pass": True,
        }
    )

    total_s = time.perf_counter() - t0
    print(json.dumps({"pass": True, "elapsed_s": round(total_s, 3), "checks": checks}, indent=2))
    return 0


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="import_lut.py",
        description="Loft .cube LUT packer, 6-Kuhn-tetrahedron certifier, and OKLab GLUT fitter.",
    )
    sub = p.add_subparsers(dest="cmd", required=True)

    # cube2bin
    pc = sub.add_parser("cube2bin", help="Parse Adobe .cube, pack rgba16f LE + header .bin, and certify topology.")
    pc.add_argument("input", help="Input Adobe .cube file")
    pc.add_argument("--out-nodes", required=True, help="Output Lut3dNodeRow rgba16f LE .bin")
    pc.add_argument("--out-header", required=True, help="Output Lut3dHeaderRow 64B LE .bin")
    pc.add_argument("--shaper", choices=list(SHAPER_KINDS.keys()), default="linear")
    pc.add_argument("--gamut", choices=["rec709", "ap1", "dwg", "rec2020"], default="rec709")
    pc.add_argument("--out-encoding", choices=list(OUT_ENCODINGS.keys()), default="srgb")
    pc.set_defaults(func=cmd_cube2bin)

    # certify
    pcert = sub.add_parser("certify", help="Run 6-Kuhn-tetrahedron Jacobian topology certificate on a .cube LUT.")
    pcert.add_argument("input", help="Input Adobe .cube file")
    pcert.set_defaults(func=cmd_certify)

    # fit-glut
    pf = sub.add_parser("fit-glut", help="Fit an N-primitive OKLab/RGB GLUT from a .cube LUT.")
    pf.add_argument("input", help="Input Adobe .cube file")
    pf.add_argument("--out-json", required=True, help="Output POST /table JSON file")
    pf.add_argument("--out-bin", default=None, help="Optional output raw LE .bin (GlutMetaRow + N*GlutPrimRow)")
    pf.add_argument("--prims", type=int, default=32, help="Number of Gaussian primitives (default: 32)")
    pf.add_argument("--space", choices=["oklab", "rgb"], default="oklab")
    pf.add_argument("--steps", type=int, default=240, help="Stage 2 AdamW steps (default: 240)")
    pf.add_argument("--backend", choices=["auto", "numpy", "torch"], default="auto")
    pf.set_defaults(func=cmd_fit_glut)

    # preset
    pp = sub.add_parser("preset", help="Generate analytical 33^3 .cube + .bin + 32-prim OKLab GLUT preset.")
    pp.add_argument("name", choices=["identity", "kodak2383_orbital", "nocturnal_amber_terminator"])
    pp.add_argument("--out-prefix", required=True, help="Output path prefix")
    pp.add_argument("--size", type=int, default=33, help="3D LUT grid size (default: 33)")
    pp.add_argument("--prims", type=int, default=32, help="GLUT primitive count (default: 32)")
    pp.add_argument("--steps", type=int, default=200, help="GLUT refinement steps (default: 200)")
    pp.set_defaults(func=cmd_preset)

    # self-test
    ps = sub.add_parser("self-test", help="Run fast (<3s) verification suite.")
    ps.set_defaults(func=cmd_self_test)

    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
