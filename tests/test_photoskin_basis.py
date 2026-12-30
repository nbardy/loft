"""Tests for `tools/photoskin_basis.py` Distilled Basis Synthesizer."""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from photoskin_basis import (  # noqa: E402
    BasisHero,
    BasisRecipe,
    load_basis_hero,
    synthesize_from_basis,
)
from photoskin_clay_fit import quantize_cage_lftd1, quantize_refined_heights  # noqa: E402
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    PhotoSkinContainer,
    decode_container,
    encode_container,
    pack_marks,
    unpack_marks,
)


def _make_synthetic_hero(
    hero_id: str,
    *,
    n_cage: int = 128,
    n_ref: int = 512,
    cage_bias: float = 0.0,
    field_bias: float = 0.0,
    mark_g0: int = 20,
    seed: int = 1,
) -> BasisHero:
    rng = np.random.default_rng(seed)
    d_cage = rng.normal(cage_bias, 0.25, size=(n_cage, 3))
    h_ref = rng.normal(0.0, 0.15, size=(n_ref,))
    cage_b, _, _ = quantize_cage_lftd1(d_cage, subject_id=0)
    h_bytes, _, h_step = quantize_refined_heights(h_ref, step_mm=0.02, allow_adaptive_step=True)
    h_i8 = np.frombuffer(h_bytes, dtype=np.int8).copy()

    lo = (-0.55, -0.55, -0.18, -0.12, 0.12, 0.16)
    hi = (0.55, 0.55, 0.18, 0.20, 0.88, 0.72)
    f = np.zeros((104, 104, 6), dtype=np.float32)
    f[..., 0] = np.clip(field_bias, lo[0], hi[0])
    f[..., 1] = np.clip(-0.5 * field_bias, lo[1], hi[1])
    f[..., 4] = 0.45
    f[..., 5] = 0.35
    mat_q = PhotoSkinContainer.quantize_material_field(f, lo=lo, hi=hi)

    n_rel = 120
    n_pig = 150
    rel = {
        "u12": rng.integers(900, 3200, size=n_rel, dtype=np.uint16),
        "v12": rng.integers(1200, 3400, size=n_rel, dtype=np.uint16),
        "theta6": rng.integers(0, 64, size=n_rel, dtype=np.uint8),
        "size4": np.full(n_rel, 5, dtype=np.uint8),
        "g0_6": np.full(n_rel, mark_g0, dtype=np.uint8),
        "g1_6": np.full(n_rel, 12, dtype=np.uint8),
        "cls2": np.zeros(n_rel, dtype=np.uint8),
    }
    pig = {
        "u12": rng.integers(900, 3200, size=n_pig, dtype=np.uint16),
        "v12": rng.integers(1200, 3400, size=n_pig, dtype=np.uint16),
        "theta6": rng.integers(0, 64, size=n_pig, dtype=np.uint8),
        "size4": np.full(n_pig, 3, dtype=np.uint8),
        "g0_6": np.full(n_pig, mark_g0 + 5, dtype=np.uint8),
        "g1_6": np.full(n_pig, 35, dtype=np.uint8),
        "cls2": np.ones(n_pig, dtype=np.uint8),
    }
    c = PhotoSkinContainer(
        cage_bytes=cage_b,
        refined_heights=h_i8,
        sparse_xyz=np.empty(0, dtype="<u8"),
        material_field=mat_q,
        relief_marks=pack_marks(rel),
        relief_count=n_rel,
        pigment_marks=pack_marks(pig),
        pigment_count=n_pig,
        template_hash=b"\x11" * 32,
        uv_hash=b"\x22" * 32,
        field_lo=lo,
        field_hi=hi,
        height_step_mm=h_step,
    )
    dec = decode_container(encode_container(c, fixed_budget=True))
    return BasisHero(
        hero_id=hero_id,
        container=dec,
        d_cage_mm=d_cage,
        h_ref_mm=h_ref,
        sparse_map={},
        field_f32=dec.dequantize_material_field(),
        relief_dict=rel,
        pigment_dict=pig,
    )


def test_basis_preserves_mark_sharpness_and_determinism():
    h_a = _make_synthetic_hero("hero_a", cage_bias=-0.4, field_bias=-0.30, mark_g0=18, seed=10)
    h_b = _make_synthetic_hero("hero_b", cage_bias=+0.4, field_bias=+0.30, mark_g0=24, seed=20)
    recipe = BasisRecipe(
        name="ab_mix",
        weights={"hero_a": 0.5, "hero_b": 0.5},
        region_weights={"forehead": {"hero_a": 1.0, "hero_b": 0.0}, "cheekbones": {"hero_a": 0.0, "hero_b": 1.0}},
        seed=42,
    )
    blob1, dec1, s1 = synthesize_from_basis([h_a, h_b], recipe)
    blob2, _, s2 = synthesize_from_basis([h_a, h_b], recipe)

    assert len(blob1) <= MAX_CONTAINER_BYTES
    assert blob1 == blob2
    assert s1["archive_sha256"] == s2["archive_sha256"]
    assert dec1.relief_count > 0 and dec1.pigment_count > 0

    # Non-blurring invariant: sampled relief gains must remain strictly in {18, 24}, NEVER averaged to 21!
    rel = unpack_marks(dec1.relief_marks, dec1.relief_count)
    assert set(np.unique(rel["g0_6"]).tolist()).issubset({18, 24})
    assert len(np.unique(rel["g0_6"])) == 2

    # Regional field blending invariant: forehead takes hero_a (-0.30), cheekbones take hero_b (+0.30).
    f_out = dec1.dequantize_material_field()
    assert float(np.min(f_out[..., 0])) < -0.20
    assert float(np.max(f_out[..., 0])) > +0.20


def test_basis_different_seeds_produce_distinct_individuals():
    h_a = _make_synthetic_hero("hero_a", seed=101)
    h_b = _make_synthetic_hero("hero_b", seed=202)
    b1, _, _ = synthesize_from_basis([h_a, h_b], BasisRecipe("p1", {"hero_a": 0.6, "hero_b": 0.4}, seed=1))
    b2, _, _ = synthesize_from_basis([h_a, h_b], BasisRecipe("p2", {"hero_a": 0.6, "hero_b": 0.4}, seed=2))
    assert b1 != b2


def test_basis_loads_real_s0_archive_if_present():
    s0_bin = ROOT / "out/photoskin/s0_photoskin.bin"
    if not s0_bin.is_file():
        pytest.skip("out/photoskin/s0_photoskin.bin not built locally")
    h0 = load_basis_hero("s0", s0_bin)
    blob, dec, summary = synthesize_from_basis(
        [h0],
        BasisRecipe(name="s0_variant", weights={"s0": 1.0}, shape_gain=1.05, field_gain=0.95, seed=77),
    )
    assert len(blob) == MAX_CONTAINER_BYTES
    assert dec.relief_count == h0.container.relief_count
    assert summary["relief_count"] > 0 and summary["pigment_count"] > 0
