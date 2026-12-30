#!/usr/bin/env python3
"""Tests for Loft PhotoSkin++ Stage 2 (delighter, packer, tile binner, and WGSL splatter)."""

from __future__ import annotations

import math
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

REPO_ROOT = Path(__file__).resolve().parents[1]
PRIMARY_ROOT = Path("/Users/nicholasbardy/git/loft")
if str(REPO_ROOT / "tools") not in sys.path:
    sys.path.insert(0, str(REPO_ROOT / "tools"))

import photoskin_delight as pd  # noqa: E402
import photoskin_pack as pp  # noqa: E402


def _find_nobody_file(rel: str) -> Path | None:
    for root in (REPO_ROOT, PRIMARY_ROOT):
        cand = root / rel
        if cand.is_file():
            return cand
    return None


def _find_loft_binary() -> Path | None:
    for root in (REPO_ROOT, PRIMARY_ROOT):
        cand = root / "target" / "lab" / "loft"
        if cand.is_file():
            return cand
    found = shutil.which("loft")
    return Path(found) if found else None


# ---------------------------------------------------------------------------
# 1. Astra #5 exact Nobody regression vectors & TS compatibility
# ---------------------------------------------------------------------------
def test_nobody_first_kab_and_renk_regression_vectors() -> None:
    kab_syms = (8, 21, 58, 18, 12, 4, 10, 10)
    kab_row = pp.decode_nobody_atom_symbols("kab", kab_syms)
    expected_kab = (133.05664, 55.71289, 0.831470, 0.555570, 0.50, 1.30, -0.031213, 0.018021)
    np.testing.assert_allclose(kab_row, expected_kab, rtol=0.0, atol=2e-6)

    # Center height at full 2048x2048 resolution (tb = 400 / 2048 mm) before masks.
    h_center, dh_du, dh_dv, _ = pp.eval_mark_at_uv(
        "kab", kab_row, kab_row[0] / 400.0, kab_row[1] / 400.0, atlas_dim=2048, chart_mm=400.0
    )
    assert math.isclose(h_center, -0.015508, abs_tol=1e-6), f"got {h_center}"
    assert abs(dh_dv) >= 0.0 and math.isfinite(dh_du)

    # Verify first renk regression vector from exact ogrenci.ts symbols.
    # Doc prints cx, cy rounded to 5 decimals (130.810546875 -> 130.81055, 61.572265625 -> 61.57227).
    renk_syms = (9, 20, 54, 59, 6, 6, 27, 35)
    renk_row = pp.decode_nobody_atom_symbols("renk", renk_syms)
    expected_renk = (130.81055, 61.57227, 0.956940, 0.290285, 0.45, 5.85, -0.067057, 0.067057)
    np.testing.assert_allclose(renk_row, expected_renk, rtol=0.0, atol=5e-6)


def test_nobody_full_ts_roundtrip_if_present() -> None:
    og_path = _find_nobody_file("out/ref_study/nobody/src/doku/ogrenci.ts")
    orta_path = _find_nobody_file("out/ref_study/nobody/src/doku/ortaharita.ts")
    if og_path is None:
        pytest.skip("Nobody reference checkout not present")

    container = pp.container_from_nobody_ts(og_path, orta_path)
    assert container.relief_count == 12_000
    assert container.pigment_count == 17_196

    blob = pp.encode_container(container, fixed_budget=True)
    assert len(blob) == 506_000
    assert len(blob) <= pp.MAX_CONTAINER_BYTES

    decoded = pp.decode_container(blob)
    assert decoded.relief_count == 12_000
    assert decoded.pigment_count == 17_196
    assert decoded.relief_marks == container.relief_marks
    assert decoded.pigment_marks == container.pigment_marks

    # Verify first records from the actual ogrenci.ts match Astra #5 vectors bit-for-bit.
    rel_u = pp.unpack_marks(decoded.relief_marks, decoded.relief_count)
    pig_u = pp.unpack_marks(decoded.pigment_marks, decoded.pigment_count)
    rel_f = pp.decode_marks("kab", rel_u, codebook=decoded.codebook)
    pig_f = pp.decode_marks("renk", pig_u, codebook=decoded.codebook)
    np.testing.assert_allclose(
        rel_f[0],
        (133.05664, 55.71289, 0.831470, 0.555570, 0.50, 1.30, -0.031213, 0.018021),
        atol=2e-6,
    )
    np.testing.assert_allclose(
        pig_f[0],
        (130.81055, 61.57227, 0.956940, 0.290285, 0.45, 5.85, -0.067057, 0.067057),
        atol=5e-6,
    )

    # Round-trip back into Nobody symbol strings must match original strings identically.
    og = pp.parse_nobody_ts_object(og_path, "OGRENCI")
    assert pp.marks_to_nobody_stream(rel_u) == og["kab"]
    assert pp.marks_to_nobody_stream(pig_u) == og["renk"]


def test_bspline_and_ortaharita_box_lookup() -> None:
    rng = np.random.default_rng(7)
    grid = rng.uniform(-0.9, 0.9, size=(16, 16)).astype(np.float32)
    # Constant reproduction (partition of unity).
    ones = np.ones((16, 16), dtype=np.float32)
    us = np.linspace(0.0, 1.0, 25)
    vs = np.linspace(0.0, 1.0, 25)
    np.testing.assert_allclose(pp.eval_bspline_2d(ones, us, vs), 1.0, atol=1e-12)
    # Bilinear box outside returns None, inside returns finite value.
    assert pp.eval_bilinear_box(grid, (0.20, 0.27, 0.60, 0.60), 0.1, 0.5) is None
    mid = pp.eval_bilinear_box(grid, (0.20, 0.27, 0.60, 0.60), 0.5, 0.57)
    assert mid is not None and -0.9 <= mid <= 0.9


# ---------------------------------------------------------------------------
# 2. Container hard cap, lossless round-trip, bit-packing & tamper rejection
# ---------------------------------------------------------------------------
def test_6byte_mark_bit_packing_and_half_turn_flip() -> None:
    cases = [
        (0, 0, 0, 0, 0, 0, 0),
        (4095, 4095, 63, 15, 63, 63, 3),
        (1362, 570, 12, 4, 10, 10, 1),
        (2048, 1024, 31, 9, 27, 35, 2),
    ]
    for case in cases:
        raw = pp.pack_mark_u48(*case)
        assert len(raw) == 6
        assert pp.unpack_mark_u48(raw) == case

    dx, dy, odd = pp.canonicalize_half_turn(0.6, -0.8, 0.25)
    assert math.isclose(dx, -0.6) and math.isclose(dy, 0.8) and math.isclose(odd, -0.25)


def test_full_capacity_container_roundtrip_and_strict_506k_cap() -> None:
    rng = np.random.default_rng(42)
    rel_dict = {
        "u12": rng.integers(0, 4096, size=12_000, dtype=np.uint16),
        "v12": rng.integers(0, 4096, size=12_000, dtype=np.uint16),
        "theta6": rng.integers(0, 64, size=12_000, dtype=np.uint8),
        "size4": rng.integers(0, 16, size=12_000, dtype=np.uint8),
        "g0_6": rng.integers(0, 28, size=12_000, dtype=np.uint8),
        "g1_6": rng.integers(0, 24, size=12_000, dtype=np.uint8),
        "cls2": rng.integers(0, 4, size=12_000, dtype=np.uint8),
    }
    pig_dict = {
        "u12": rng.integers(0, 4096, size=17_196, dtype=np.uint16),
        "v12": rng.integers(0, 4096, size=17_196, dtype=np.uint16),
        "theta6": rng.integers(0, 64, size=17_196, dtype=np.uint8),
        "size4": rng.integers(0, 16, size=17_196, dtype=np.uint8),
        "g0_6": rng.integers(0, 63, size=17_196, dtype=np.uint8),
        "g1_6": rng.integers(0, 63, size=17_196, dtype=np.uint8),
        "cls2": rng.integers(0, 4, size=17_196, dtype=np.uint8),
    }
    sparse = np.array(
        [pp.pack_sparse_xyz(i * 17, 0.123, -0.456, 0.789, flags=i & 3) for i in range(2_048)],
        dtype=np.uint64,
    )
    assert pp.unpack_sparse_xyz(int(sparse[3])) == pytest.approx((51, 0.123, -0.456, 0.789, 3))
    with pytest.raises(ValueError, match="saturates"):
        pp.pack_sparse_xyz(0, 20.0, 0.0, 0.0)

    c = pp.PhotoSkinContainer(
        cage_bytes=rng.bytes(84_368),
        refined_heights=rng.integers(-128, 127, size=70_956, dtype=np.int8),
        sparse_xyz=sparse,
        material_field=rng.integers(0, 256, size=(104, 104, 6), dtype=np.uint8),
        relief_marks=pp.pack_marks(rel_dict),
        relief_count=12_000,
        pigment_marks=pp.pack_marks(pig_dict),
        pigment_count=17_196,
        groom_bytes=rng.bytes(65_536),
        wrap_bytes=rng.bytes(24_576),
        seed=123456789,
        template_hash=bytes(range(32)),
        uv_hash=bytes(range(32, 64)),
    )
    blob = pp.encode_container(c, fixed_budget=True)
    assert len(blob) == 506_000
    assert len(blob) <= pp.MAX_CONTAINER_BYTES

    out = pp.decode_container(blob)
    assert out.cage_bytes == c.cage_bytes
    assert np.array_equal(out.refined_heights, c.refined_heights)
    assert np.array_equal(out.sparse_xyz, c.sparse_xyz)
    assert np.array_equal(out.material_field, c.material_field)
    assert out.relief_marks == c.relief_marks
    assert out.pigment_marks == c.pigment_marks
    assert out.groom_bytes == c.groom_bytes
    assert out.wrap_bytes == c.wrap_bytes
    assert out.seed == c.seed
    assert out.template_hash == c.template_hash
    assert out.uv_hash == c.uv_hash

    # Compact layout must also strictly stay <= 506,000 B.
    small = pp.PhotoSkinContainer(
        relief_marks=pp.pack_marks({k: v[:10] for k, v in rel_dict.items()}),
        relief_count=10,
    )
    compact_blob = pp.encode_container(small, fixed_budget=False)
    assert len(compact_blob) < 100_000
    assert pp.decode_container(compact_blob).relief_count == 10

    # Tamper & overrun rejection checks.
    bad_crc = bytearray(blob)
    bad_crc[pp.OFFSET_RELIEF + 3] ^= 0x01
    with pytest.raises(ValueError, match="CRC32"):
        pp.decode_container(bytes(bad_crc))

    bad_magic = bytearray(blob)
    bad_magic[0] = ord("X")
    with pytest.raises(ValueError, match="magic"):
        pp.decode_container(bytes(bad_magic))

    with pytest.raises(ValueError, match="exceeds"):
        pp.encode_container(pp.PhotoSkinContainer(cage_bytes=b"\x00" * 84_369))

    with pytest.raises(ValueError, match="Invalid relief_marks"):
        pp.encode_container(pp.PhotoSkinContainer(relief_marks=b"\x00" * (12_001 * 6), relief_count=12_001))

    with pytest.raises(ValueError, match="hard cap"):
        pp.decode_container(blob + b"\x00" * 16)


# ---------------------------------------------------------------------------
# 3. Tiled vs brute-force splatting (< 1e-6), gradient FD & GPU buffer layout
# ---------------------------------------------------------------------------
def test_tiled_splat_matches_bruteforce_and_gradients_match_fd() -> None:
    # Build synthetic marks crossing tile boundaries (dim=64, tile=16 -> 4x4 tiles).
    dim, ts = 64, 16
    rel_marks = {
        "u12": np.array([1024, 1020, 2048, 3072, 1500], dtype=np.uint16),
        "v12": np.array([1024, 1050, 2040, 1024, 2500], dtype=np.uint16),
        "theta6": np.array([0, 12, 32, 48, 21], dtype=np.uint8),
        "size4": np.array([4, 9, 14, 7, 11], dtype=np.uint8),
        "g0_6": np.array([10, 22, 18, 15, 25], dtype=np.uint8),
        "g1_6": np.array([10, 4, 19, 0, 13], dtype=np.uint8),
        "cls2": np.array([0, 1, 2, 0, 2], dtype=np.uint8),
    }
    pig_marks = {
        "u12": np.array([1024, 2048, 3000, 1500], dtype=np.uint16),
        "v12": np.array([1024, 2050, 2048, 1500], dtype=np.uint16),
        "theta6": np.array([6, 20, 40, 55], dtype=np.uint8),
        "size4": np.array([6, 10, 2, 13], dtype=np.uint8),
        "g0_6": np.array([27, 45, 10, 50], dtype=np.uint8),
        "g1_6": np.array([35, 20, 55, 48], dtype=np.uint8),
        "cls2": np.array([0, 1, 2, 1], dtype=np.uint8),
    }
    rel_dec = pp.decode_marks("kab", rel_marks)
    pig_dec = pp.decode_marks("renk", pig_marks)

    # Isotropic chart check.
    rel_bins = pp.build_tile_bins(rel_dec, atlas_dim=dim, tile_size=ts)
    pig_bins = pp.build_tile_bins(pig_dec, atlas_dim=dim, tile_size=ts)
    rel_bf = pp.splat_marks_bruteforce("kab", rel_dec, atlas_dim=dim)
    rel_ti = pp.splat_marks_tiled("kab", rel_dec, rel_bins)
    pig_bf = pp.splat_marks_bruteforce("renk", pig_dec, atlas_dim=dim)
    pig_ti = pp.splat_marks_tiled("renk", pig_dec, pig_bins)
    assert np.max(np.abs(rel_bf - rel_ti)) < 1e-6
    assert np.max(np.abs(pig_bf - pig_ti)) < 1e-6

    # Anisotropic sheared Jacobian J check (forehead 1.346x stretch + shear).
    j_aniso = np.array([[520.0, 45.0], [30.0, 386.0]], dtype=np.float64)
    tile_jacs = np.broadcast_to(j_aniso, ((dim // ts) ** 2, 2, 2)).copy()
    rel_bins_j = pp.build_tile_bins(rel_dec, atlas_dim=dim, tile_size=ts, tile_jacobians=tile_jacs)
    rel_bf_j = pp.splat_marks_bruteforce("kab", rel_dec, atlas_dim=dim, jacobian=j_aniso)
    rel_ti_j = pp.splat_marks_tiled("kab", rel_dec, rel_bins_j, tile_jacobians=tile_jacs)
    assert np.max(np.abs(rel_bf_j - rel_ti_j)) < 1e-6

    # Analytic UV gradient must match central finite differences of H(uv) in float64.
    eps = 1e-6
    u0 = float(rel_dec[1, 0]) / 400.0 + 0.001
    v0 = float(rel_dec[1, 1]) / 400.0 + 0.0007
    _, gu, gv, _ = pp.eval_mark_at_uv("kab", rel_dec[1], u0, v0, atlas_dim=2048, jacobian=j_aniso)
    hp_u, _, _, _ = pp.eval_mark_at_uv("kab", rel_dec[1], u0 + eps, v0, atlas_dim=2048, jacobian=j_aniso)
    hm_u, _, _, _ = pp.eval_mark_at_uv("kab", rel_dec[1], u0 - eps, v0, atlas_dim=2048, jacobian=j_aniso)
    hp_v, _, _, _ = pp.eval_mark_at_uv("kab", rel_dec[1], u0, v0 + eps, atlas_dim=2048, jacobian=j_aniso)
    hm_v, _, _, _ = pp.eval_mark_at_uv("kab", rel_dec[1], u0, v0 - eps, atlas_dim=2048, jacobian=j_aniso)
    assert math.isclose(gu, (hp_u - hm_u) / (2.0 * eps), rel_tol=1e-4, abs_tol=1e-4)
    assert math.isclose(gv, (hp_v - hm_v) / (2.0 * eps), rel_tol=1e-4, abs_tol=1e-4)

    # Full 2048x2048 / 16x16 = 128x128 tile grid check (16,385 u32 offsets = 65,540 B).
    bins_2k = pp.build_tile_bins(rel_dec, atlas_dim=2048, tile_size=16)
    assert bins_2k.tiles_per_axis == 128
    assert bins_2k.offsets.shape == (16_385,)
    assert bins_2k.offsets.nbytes == 65_540
    for tid in range(128 * 128):
        seg = bins_2k.indices[int(bins_2k.offsets[tid]) : int(bins_2k.offsets[tid + 1])]
        if seg.size > 1:
            assert np.all(seg[:-1] < seg[1:])

    # GPU buffer packing sanity check.
    container = pp.PhotoSkinContainer(
        relief_marks=pp.pack_marks(rel_marks),
        relief_count=5,
        pigment_marks=pp.pack_marks(pig_marks),
        pigment_count=4,
    )
    gpu_bufs = pp.pack_gpu_buffers(container, atlas_dim=64, tile_size=16, tile_jacobians=tile_jacs)
    assert len(gpu_bufs["marks"]) == (5 + 4) * 8
    assert len(gpu_bufs["tile_offsets"]) == 2 * (16 + 1) * 4
    assert struct.unpack("<I", gpu_bufs["params"][:4])[0] == 64


def test_gpu_pigment_index_base_and_wgsl_sentinel_match() -> None:
    """Regression: one-tile relief + pigment buffer must index pigment mark, never relief mark 0."""
    rel_one = {
        "u12": np.array([2048], dtype=np.uint16),
        "v12": np.array([2048], dtype=np.uint16),
        "theta6": np.array([0], dtype=np.uint8),
        "size4": np.array([0], dtype=np.uint8),
        "g0_6": np.array([10], dtype=np.uint8),
        "g1_6": np.array([5], dtype=np.uint8),
        "cls2": np.array([0], dtype=np.uint8),
    }
    pig_one = {
        "u12": np.array([2048], dtype=np.uint16),
        "v12": np.array([2048], dtype=np.uint16),
        "theta6": np.array([6], dtype=np.uint8),
        "size4": np.array([6], dtype=np.uint8),
        "g0_6": np.array([27], dtype=np.uint8),
        "g1_6": np.array([35], dtype=np.uint8),
        "cls2": np.array([0], dtype=np.uint8),
    }
    container = pp.PhotoSkinContainer(
        relief_marks=pp.pack_marks(rel_one),
        relief_count=1,
        pigment_marks=pp.pack_marks(pig_one),
        pigment_count=1,
    )
    bufs = pp.pack_gpu_buffers(container, atlas_dim=16, tile_size=16)
    offsets = np.frombuffer(bufs["tile_offsets"], dtype="<u4")
    indices = np.frombuffer(bufs["tile_indices"], dtype="<u4")
    # params layout: 8*u32 (32 B) + 7*vec4f (112 B) + extra vec4f (16 B) = 160 B total.
    extra_x, extra_y, _, _ = struct.unpack_from("<4f", bufs["params"], 144)
    pig_base_u32 = struct.unpack("<I", bufs["pigment_index_base"])[0]
    n_tiles = 1
    assert offsets[n_tiles] == 1
    assert pig_base_u32 == 1
    assert extra_y == float(offsets[n_tiles]) == 1.0
    assert math.isclose(extra_x, pp.DEFAULT_CODEBOOK.renk_atten_long_mul, rel_tol=1e-6)
    # Mirror ps_tile_splat_cs indexing: relief reads indices[0] == 0, pigment reads indices[1] == 1.
    p_start = int(offsets[(n_tiles + 1) + 0])
    p_end = int(offsets[(n_tiles + 1) + 1])
    assert p_start == 0 and p_end == 1
    assert int(indices[0]) == 0
    assert int(indices[int(offsets[n_tiles]) + p_start]) == 1
    assert int(indices[int(extra_y) + p_start]) == 1
    # Verify WGSL derives pigment_base from ps_tile_offsets[n_tiles].
    wgsl_src = (REPO_ROOT / "stdlib" / "skin" / "photoskin_splat.wgsl").read_text(encoding="utf-8")
    assert "ps_tile_offsets[n_tiles]" in wgsl_src


def test_varying_jacobian_tile_binning_omits_zero_contributions() -> None:
    """Regression: spatially varying 400 -> 350 mm/UV scale must not drop border tile 63."""
    dim, ts = 128, 16
    tpa = dim // ts  # 8x8 = 64 tiles
    tile_jacs = np.zeros((tpa * tpa, 2, 2), dtype=np.float64)
    for ty in range(tpa):
        for tx in range(tpa):
            # Horizontal scale varies from 400 mm/UV down to 350 mm/UV toward tile 63 (7, 7).
            sx = 400.0 - 50.0 * (tx / (tpa - 1))
            sy = 400.0 - 50.0 * (ty / (tpa - 1))
            tile_jacs[ty * tpa + tx] = np.array([[sx, 0.0], [0.0, sy]], dtype=np.float64)

    # Place a wide crease near the tile (6,7) / (7,7) border so 400mm misses tile 63 while 350mm hits it.
    u_pos = int(round(((7.0 * ts - 16.0) / dim) * 4096.0 - 0.5))
    v_pos = int(round(((7.0 * ts + 8.0) / dim) * 4096.0 - 0.5))
    mark_dict = {
        "u12": np.array([u_pos, 3550], dtype=np.uint16),
        "v12": np.array([v_pos, 3600], dtype=np.uint16),
        "theta6": np.array([0, 4], dtype=np.uint8),
        "size4": np.array([15, 11], dtype=np.uint8),  # largest sigma=1.45, L=8.0
        "g0_6": np.array([25, 20], dtype=np.uint8),
        "g1_6": np.array([8, 14], dtype=np.uint8),
        "cls2": np.array([0, 2], dtype=np.uint8),
    }
    rel_dec = pp.decode_marks("kab", mark_dict)
    bins = pp.build_tile_bins(rel_dec, atlas_dim=dim, tile_size=ts, tile_jacobians=tile_jacs)
    tiled = pp.splat_marks_tiled("kab", rel_dec, bins, tile_jacobians=tile_jacs)

    # Exact brute-force reference where each destination texel evaluates with its own tile Jacobian.
    bf = np.zeros_like(tiled)
    for py in range(dim):
        v = (py + 0.5) / dim
        ty = py // ts
        for px in range(dim):
            u = (px + 0.5) / dim
            tx = px // ts
            jac = tile_jacs[ty * tpa + tx]
            acc = np.zeros((3,), dtype=np.float32)
            for mid in range(rel_dec.shape[0]):
                res = pp.eval_mark_at_uv("kab", rel_dec[mid], u, v, atlas_dim=dim, jacobian=jac)
                for c in range(3):
                    acc[c] = np.float32(acc[c] + np.float32(res[c]))
            bf[py, px] = acc

    assert np.max(np.abs(bf - tiled)) < 1e-6
    # Confirm tile 63 actually received non-zero contribution from the mark(s).
    t63 = bf[7 * ts : 8 * ts, 7 * ts : 8 * ts, 0]
    assert np.max(np.abs(t63)) > 1e-4


# ---------------------------------------------------------------------------
# 4. Delighter (no shadow blow-up), mark extractors & region_shuffle_marks
# ---------------------------------------------------------------------------
def test_delighter_handles_deep_shadows_and_reduces_loss() -> None:
    field_dim = 16  # fast grid check; also verify default 104x104 shape below
    yy, xx = np.mgrid[0:field_dim, 0:field_dim]
    fx = xx / (field_dim - 1)
    fy = yy / (field_dim - 1)
    true_mat = np.zeros((field_dim, field_dim, 6), dtype=np.float64)
    true_mat[..., 0] = -3.4 + 0.6 * np.sin(math.pi * fx)  # log_melanin
    true_mat[..., 1] = -3.7 + 0.5 * np.cos(math.pi * fy)  # log_blood
    true_mat[..., 2] = 0.72  # oxygenation
    true_mat[..., 3] = 0.14  # bilirubin
    true_mat[..., 4] = 0.52 + 0.20 * fx  # oil
    true_mat[..., 5] = 0.34  # roughness

    # 3 views with varying normals and view vectors + deep shadow band (visibility=0).
    lights = [
        pd.StudioLight(direction=np.array([0.55, 0.35, 0.75]), radiance=np.array([2.2, 2.0, 1.85])),
        pd.StudioLight(direction=np.array([-0.65, 0.25, 0.70]), radiance=np.array([0.8, 0.9, 1.15])),
    ]
    h, w = 24, 24
    gy, gx = np.mgrid[0:h, 0:w]
    u_grid = 0.22 + 0.56 * (gx + 0.5) / w
    v_grid = 0.29 + 0.56 * (gy + 0.5) / h
    uv_single = np.stack([u_grid, v_grid], axis=-1)
    nx = (gx / (w - 1) - 0.5) * 0.9
    ny = (gy / (h - 1) - 0.5) * 0.9
    nz = np.sqrt(np.clip(1.0 - nx * nx - ny * ny, 0.1, 1.0))
    normals_single = np.stack([nx, ny, nz], axis=-1)

    view_vecs = [np.array([0.0, 0.0, 1.0]), np.array([0.45, 0.05, 0.89]), np.array([-0.45, -0.05, 0.89])]
    imgs = []
    uvs = []
    nrms = []
    vds = []
    vis_list = []
    for vd in view_vecs:
        vd_arr = np.broadcast_to(vd, (h, w, 3)).copy()
        # Sample ground truth bilinearly on field box.
        _, idx4, wt4 = pd._bilinear_splat_weights(u_grid, v_grid, field_dim, pd.DEFAULT_FIELD_BOX)
        mat_px = np.sum(true_mat.reshape(-1, 6)[idx4] * wt4[..., None], axis=-2)
        vis_view = np.ones((len(lights), h, w), dtype=np.float64)
        # Put rightmost 4 columns into total shadow (E == 0) to catch any 1/E bug.
        vis_view[:, :, -4:] = 0.0
        rgb, _ = pd.predict_skin_radiance(mat_px, normals_single, vd_arr, lights, vis_view)
        imgs.append(rgb)
        uvs.append(uv_single)
        nrms.append(normals_single)
        vds.append(vd_arr)
        vis_list.append(vis_view)

    res = pd.fit_skin_material_field(
        np.stack(imgs),
        np.stack(uvs),
        np.stack(nrms),
        np.stack(vds),
        lights,
        visibility=np.stack(vis_list, axis=1),
        field_dim=field_dim,
        max_iters=8,
    )
    assert res.field.shape == (field_dim, field_dim, 6)
    assert np.all(np.isfinite(res.field))
    assert np.all(np.isfinite(res.albedo_diagnostic))
    assert res.final_loss < 0.05 * res.initial_loss
    # Lit interior linear albedo and chromophore/film proxies must recover tightly
    # (exact molecular separation is weakly identifiable from 3 RGB bands alone).
    true_alb, _ = pd.chromophores_to_albedo(
        true_mat[:, : field_dim - 4, 0],
        true_mat[:, : field_dim - 4, 1],
        true_mat[:, : field_dim - 4, 2],
        true_mat[:, : field_dim - 4, 3],
    )
    albedo_err = float(np.mean(np.abs(res.albedo_diagnostic[:, : field_dim - 4, :] - true_alb)))
    mel_err = float(np.mean(np.abs(res.field[:, : field_dim - 4, 0] - true_mat[:, : field_dim - 4, 0])))
    blood_err = float(np.mean(np.abs(res.field[:, : field_dim - 4, 1] - true_mat[:, : field_dim - 4, 1])))
    rough_err = float(np.mean(np.abs(res.field[:, : field_dim - 4, 5] - true_mat[:, : field_dim - 4, 5])))
    assert albedo_err < 0.01
    assert mel_err < 0.25
    assert blood_err < 0.20
    assert rough_err < 0.05

    # Verify default 104x104 contract runs cleanly and returns finite values.
    res104 = pd.fit_skin_material_field(
        np.stack(imgs[:1]),
        np.stack(uvs[:1]),
        np.stack(nrms[:1]),
        np.stack(vds[:1]),
        lights,
        visibility=np.stack(vis_list[:1], axis=1),
        max_iters=1,
    )
    assert res104.field.shape == (104, 104, 6)
    assert np.all(np.isfinite(res104.field))


def test_extractors_and_region_shuffle_falsification() -> None:
    h, w = 128, 128
    chart_mm = 64.0
    pixel_mm = chart_mm / w
    yy, xx = np.mgrid[0:h, 0:w]
    x_mm = (xx + 0.5) * pixel_mm
    y_mm = (yy + 0.5) * pixel_mm

    # Plant two oriented creases (even valley + odd fold).
    dx1, dy1 = x_mm - 20.0, y_mm - 24.0
    u1, v1 = (dx1 * 0.8 + dy1 * 0.6) / 4.4, (-dx1 * 0.6 + dy1 * 0.8) / 0.85
    w1 = np.maximum(0.0, 1.0 - u1 * u1) ** 2
    e1 = np.exp(-0.5 * v1 * v1)
    h_res = -0.09 * w1 * (e1 - 0.5 * np.exp(-0.125 * v1 * v1)) + 0.04 * w1 * v1 * e1

    rel = pd.extract_relief_marks(
        h_res,
        val_residual_mm=h_res,
        chart_mm=chart_mm,
        max_marks=32,
        min_gain_per_byte=1e-5,
    )
    assert 1 <= rel.count <= 32
    assert np.all(rel.gain_reduction_per_byte > 1e-5)

    # Plant a compact melanin freckle and an elongated red capillary.
    r_mel = 0.65 * np.exp(-((x_mm - 18.0) ** 2 + (y_mm - 22.0) ** 2) / (2.0 * 0.55**2))
    dx2, dy2 = x_mm - 42.0, y_mm - 36.0
    u2, v2 = dx2 / 5.0, dy2 / 0.45
    r_bld = 0.70 * (np.maximum(0.0, 1.0 - u2 * u2) ** 2) * np.exp(-0.5 * v2 * v2)
    pig = pd.extract_pigment_marks(
        r_mel,
        r_bld,
        val_log_mel=r_mel,
        val_log_blood=r_bld,
        chart_mm=chart_mm,
        max_marks=32,
        min_gain_per_byte=1e-5,
    )
    assert 1 <= pig.count <= 32

    # Build a synthetic multi-mark table and verify region_shuffle_marks invariants.
    rng = np.random.default_rng(123)
    n = 40
    base_marks = {
        "u12": rng.integers(100, 3900, size=n, dtype=np.uint16),
        "v12": rng.integers(100, 3900, size=n, dtype=np.uint16),
        "theta6": rng.integers(0, 64, size=n, dtype=np.uint8),
        "size4": rng.integers(0, 16, size=n, dtype=np.uint8),
        "g0_6": rng.integers(0, 28, size=n, dtype=np.uint8),
        "g1_6": rng.integers(0, 24, size=n, dtype=np.uint8),
        "cls2": rng.integers(0, 4, size=n, dtype=np.uint8),
    }
    shuf = pd.region_shuffle_marks(base_marks, seed=99, patch_size_mm=200.0, chart_mm=400.0)
    assert isinstance(shuf, dict)
    assert np.array_equal(shuf["size4"], base_marks["size4"])
    assert np.array_equal(shuf["g0_6"], base_marks["g0_6"])
    assert np.array_equal(shuf["g1_6"], base_marks["g1_6"])
    assert np.array_equal(shuf["cls2"], base_marks["cls2"])
    # Positions are permuted strictly within each 200mm quadrant.
    for qx in (0, 1):
        for qy in (0, 1):
            m_orig = (
                (((base_marks["u12"] + 0.5) / 4096.0 * 400.0 // 200.0) == qx)
                & (((base_marks["v12"] + 0.5) / 4096.0 * 400.0 // 200.0) == qy)
            )
            m_shuf = (
                (((shuf["u12"] + 0.5) / 4096.0 * 400.0 // 200.0) == qx)
                & (((shuf["v12"] + 0.5) / 4096.0 * 400.0 // 200.0) == qy)
            )
            assert int(np.sum(m_orig)) == int(np.sum(m_shuf))
            orig_pts = sorted(zip(base_marks["u12"][m_orig].tolist(), base_marks["v12"][m_orig].tolist()))
            shuf_pts = sorted(zip(shuf["u12"][m_shuf].tolist(), shuf["v12"][m_shuf].tolist()))
            assert orig_pts == shuf_pts
    assert not np.array_equal(shuf["theta6"], base_marks["theta6"])


# ---------------------------------------------------------------------------
# 5. WGSL static constraints & `loft wgsl-check --forbid-holes`
# ---------------------------------------------------------------------------
def test_photoskin_splat_wgsl_constraints_and_checker() -> None:
    wgsl_path = REPO_ROOT / "stdlib" / "skin" / "photoskin_splat.wgsl"
    src = wgsl_path.read_text(encoding="utf-8")
    assert len(re.findall(r"^\s*override\b", src, flags=re.MULTILINE)) == 0
    bindings = re.findall(r"@binding\s*\(\s*\d+\s*\)", src)
    assert len(bindings) <= 6, f"Expected <= 6 bindings, got {len(bindings)}"
    code_no_comments = re.sub(r"//.*", "", src)
    assert re.search(r"\batomic", code_no_comments) is None

    loft_bin = _find_loft_binary()
    if loft_bin is None:
        pytest.skip("target/lab/loft binary not present")
    proc = subprocess.run(
        [str(loft_bin), "wgsl-check", "--forbid-holes", str(wgsl_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"wgsl-check failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
