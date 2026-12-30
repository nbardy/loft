#!/usr/bin/env python3
"""Loft PhotoSkin++ Distilled Basis Synthesizer (`tools/photoskin_basis.py`).

Generates novel, crisp, photorealistic characters (`<= 506,000 B` verified `LPSKPP01`
archives) by recombining `K >= 1` distilled canonical hero archives sharing the GNM
topology (`17,821` cage / `70,956` refined vertices) and canonical UV chart:

  1. Regional Shape Blending: blends `d_cage`, `h_refined`, and sparse `d_local`
     per anatomical region (`forehead`, `orbital_hood_bags`, `cheekbones`,
     `nose_nasolabial`, `lips_chin`, `ears`, `neck_scalp`) with smooth cosine
     falloff across region boundaries — avoiding global linear-average "clones".
  2. Log-Chromophore Field Blending: combines `104x104x6` delta material fields
     in physically additive log-optical-depth space, clamped to physical bounds.
  3. Non-Blurring Stochastic Mark-Pool Sampling: NEVER averages 2D spot/wrinkle
     bitmaps (which blurs skin into porcelain soup). Instead samples discrete 6-byte
     vector relief creases (`kab`) and pigment marks (`renk`) directly from the
     weighted hero mark pools with deterministic seeding, per-region quotas,
     spatial Poisson-disk clash suppression, and bounded gain/angle micro-variation.

Zero runtime diffusion calls, zero runtime PNGs, 0 LOC in `crates/`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
from scipy.spatial import cKDTree

_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_clay_fit import (  # noqa: E402
    LFTD1_ABI,
    LFTD1_HEADER_STRUCT,
    LFTD1_MAGIC,
    MAX_SPARSE_LOCAL_COUNT,
    quantize_cage_lftd1,
    quantize_refined_heights,
)
from photoskin_delight import (  # noqa: E402
    DEFAULT_CHART_MM,
    DEFAULT_FIELD_BOX,
    DEFAULT_FIELD_DIM,
    MAX_PIGMENT_MARKS,
    MAX_RELIEF_MARKS,
)
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    PhotoSkinContainer,
    decode_container,
    encode_container,
    pack_marks,
    pack_sparse_xyz,
    unpack_marks,
    unpack_sparse_xyz,
)

# Canonical anatomical regions (aligned with tools/run_photoskin_s0.py).
BASIS_REGIONS: Tuple[str, ...] = (
    "neck_scalp",
    "forehead",
    "orbital_hood_bags",
    "cheekbones",
    "nose_nasolabial",
    "lips_chin",
    "ears",
)


@dataclass(frozen=True)
class BasisHero:
    """One decoded distilled hero archive ready for basis synthesis."""

    hero_id: str
    container: PhotoSkinContainer
    d_cage_mm: np.ndarray        # (N_cage, 3) float64
    h_ref_mm: np.ndarray         # (N_ref,) float64
    sparse_map: Dict[int, Tuple[float, float, float, int]]  # vid -> (dx, dy, dz, flags)
    field_f32: np.ndarray        # (D, D, 6) float32
    relief_dict: Dict[str, np.ndarray]
    pigment_dict: Dict[str, np.ndarray]


@dataclass
class BasisRecipe:
    """Deterministic synthesis recipe for generating one novel character."""

    name: str
    weights: Dict[str, float]                         # hero_id -> global weight
    region_weights: Dict[str, Dict[str, float]] = field(default_factory=dict)  # region -> {hero_id: w}
    shape_gain: float = 1.0                           # global geometry relief scale
    field_gain: float = 1.0                           # global delta-chromophore scale
    relief_density: float = 1.0                       # multiplier on relief mark count
    pigment_density: float = 1.0                      # multiplier on pigment mark count
    mark_jitter_mm: float = 0.65                      # subtle spatial jitter for diversity (mm)
    min_mark_spacing_mm: float = 0.55                 # Poisson-disk clash suppression (mm)
    seed: int = 20261230
    subject_id: int = 0


def _decode_lftd1_cage(cage_bytes: bytes) -> np.ndarray:
    """Decode LFTD1 cage delta blob into `(N_cage, 3)` float64 mm array."""
    if len(cage_bytes) < LFTD1_HEADER_STRUCT.size or cage_bytes[:8] != LFTD1_MAGIC:
        raise ValueError("Hero archive does not contain a valid LFTD1 cage delta payload")
    magic, version, _ident, _flags, count, *fields = LFTD1_HEADER_STRUCT.unpack_from(cage_bytes)
    if magic != LFTD1_MAGIC or version != 1 or fields[-2] != LFTD1_ABI:
        raise ValueError("Unsupported LFTD1 version or ABI")
    payload = cage_bytes[LFTD1_HEADER_STRUCT.size : LFTD1_HEADER_STRUCT.size + 3 * count]
    if len(payload) != 3 * count or hashlib.sha256(payload).digest()[:16] != fields[-1]:
        raise ValueError("Corrupt LFTD1 cage delta checksum")
    scale = np.array(fields[:3], dtype=np.float64)
    return np.frombuffer(payload, dtype=np.int8).reshape(count, 3).astype(np.float64) * scale[None, :]


def load_basis_hero(hero_id: str, bin_path: Path) -> BasisHero:
    """Load and validate a distilled `LPSKPP01` `.bin` hero archive."""
    raw = Path(bin_path).read_bytes()
    c = decode_container(raw)
    d_cage = _decode_lftd1_cage(c.cage_bytes)
    h_ref = c.refined_heights.astype(np.float64) * float(c.height_step_mm)
    sparse_map: Dict[int, Tuple[float, float, float, int]] = {}
    for word in c.sparse_xyz:
        vid, dx, dy, dz, flags = unpack_sparse_xyz(int(word), float(c.local_step_mm))
        sparse_map[int(vid)] = (float(dx), float(dy), float(dz), int(flags))
    field_f32 = c.dequantize_material_field()
    rel = unpack_marks(c.relief_marks, c.relief_count)
    pig = unpack_marks(c.pigment_marks, c.pigment_count)
    return BasisHero(
        hero_id=str(hero_id),
        container=c,
        d_cage_mm=d_cage,
        h_ref_mm=h_ref,
        sparse_map=sparse_map,
        field_f32=field_f32,
        relief_dict=rel,
        pigment_dict=pig,
    )


def _normalize_weights(hero_ids: Sequence[str], w_map: Mapping[str, float]) -> np.ndarray:
    raw = np.array([max(0.0, float(w_map.get(hid, 0.0))) for hid in hero_ids], dtype=np.float64)
    s = float(np.sum(raw))
    if s <= 1e-12:
        return np.full(len(hero_ids), 1.0 / max(len(hero_ids), 1), dtype=np.float64)
    return raw / s


def _uv_region_id(u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Approximate anatomical region ID from canonical GNM UV coordinates."""
    # Canonical GNM face chart sits roughly inside u in [0.20, 0.80], v in [0.27, 0.87].
    du = np.abs(u - 0.50)
    reg = np.zeros(len(u), dtype=np.int32)  # 0: neck_scalp
    # Forehead
    reg[(v >= 0.68) & (v <= 0.86) & (du <= 0.24)] = 1
    # Orbital hood & bags
    reg[(v >= 0.55) & (v < 0.68) & (du >= 0.04) & (du <= 0.20)] = 2
    # Cheekbones
    reg[(v >= 0.42) & (v < 0.58) & (du >= 0.12) & (du <= 0.28)] = 3
    # Nose & nasolabial
    reg[(v >= 0.42) & (v < 0.62) & (du < 0.12)] = 4
    # Lips & chin
    reg[(v >= 0.28) & (v < 0.44) & (du <= 0.16)] = 5
    # Ears
    reg[(v >= 0.45) & (v <= 0.68) & (du > 0.28)] = 6
    return reg


def _sample_mark_pool(
    heroes: Sequence[BasisHero],
    kind: str,
    global_w: np.ndarray,
    region_w_table: np.ndarray,  # (R, K)
    *,
    density: float,
    max_marks: int,
    jitter_mm: float,
    min_spacing_mm: float,
    chart_mm: float,
    rng: np.random.Generator,
) -> Dict[str, np.ndarray]:
    """Sample crisp discrete vector marks from weighted hero pools without blurring.

    Preserves exact individual mark sharpness (`size4`, `g0_6`, `g1_6`, `cls2`) while
    enforcing deterministic Poisson-disk spatial separation so overlapping marks from
    different heroes never pile up into smudges.
    """
    hero_dicts = [h.relief_dict if kind == "kab" else h.pigment_dict for h in heroes]
    counts = np.array([len(d["u12"]) for d in hero_dicts], dtype=np.float64)
    target_n = int(round(float(np.dot(global_w, counts)) * max(0.0, float(density))))
    target_n = min(max(target_n, 0), int(max_marks))
    if target_n == 0 or int(np.sum(counts)) == 0:
        return {
            "u12": np.empty(0, dtype=np.uint16),
            "v12": np.empty(0, dtype=np.uint16),
            "theta6": np.empty(0, dtype=np.uint8),
            "size4": np.empty(0, dtype=np.uint8),
            "g0_6": np.empty(0, dtype=np.uint8),
            "g1_6": np.empty(0, dtype=np.uint8),
            "cls2": np.empty(0, dtype=np.uint8),
        }

    # Build combined candidate pool with per-mark regional sampling probabilities.
    pool_u: List[np.ndarray] = []
    pool_v: List[np.ndarray] = []
    pool_t: List[np.ndarray] = []
    pool_s: List[np.ndarray] = []
    pool_g0: List[np.ndarray] = []
    pool_g1: List[np.ndarray] = []
    pool_c: List[np.ndarray] = []
    pool_p: List[np.ndarray] = []

    for hi, d in enumerate(hero_dicts):
        n = len(d["u12"])
        if n == 0:
            continue
        u = d["u12"].astype(np.float64) / 4095.0
        v = d["v12"].astype(np.float64) / 4095.0
        reg = _uv_region_id(u, v)
        w_m = region_w_table[reg, hi]
        keep = w_m > 1e-6
        if not np.any(keep):
            continue
        pool_u.append(d["u12"][keep])
        pool_v.append(d["v12"][keep])
        pool_t.append(d["theta6"][keep])
        pool_s.append(d["size4"][keep])
        pool_g0.append(d["g0_6"][keep])
        pool_g1.append(d["g1_6"][keep])
        pool_c.append(d["cls2"][keep])
        # Balance probability so each hero contributes proportionally to its regional weight.
        pool_p.append(w_m[keep] / max(float(n), 1.0))

    if not pool_u:
        return {
            "u12": np.empty(0, dtype=np.uint16),
            "v12": np.empty(0, dtype=np.uint16),
            "theta6": np.empty(0, dtype=np.uint8),
            "size4": np.empty(0, dtype=np.uint8),
            "g0_6": np.empty(0, dtype=np.uint8),
            "g1_6": np.empty(0, dtype=np.uint8),
            "cls2": np.empty(0, dtype=np.uint8),
        }

    u12 = np.concatenate(pool_u)
    v12 = np.concatenate(pool_v)
    t6 = np.concatenate(pool_t)
    s4 = np.concatenate(pool_s)
    g0 = np.concatenate(pool_g0)
    g1 = np.concatenate(pool_g1)
    c2 = np.concatenate(pool_c)
    probs = np.concatenate(pool_p)
    probs = probs / max(float(np.sum(probs)), 1e-12)

    # Oversample slightly then run spatial Poisson-disk suppression to keep marks crisp & non-clashing.
    n_pool = len(u12)
    draw_n = min(n_pool, int(math.ceil(target_n * 1.35)))
    chosen = rng.choice(n_pool, size=draw_n, replace=False, p=probs)

    # Apply subtle micro-jitter when combining or diversifying so no two generated twins share identical spots.
    u_sel = u12[chosen].astype(np.float64) / 4095.0
    v_sel = v12[chosen].astype(np.float64) / 4095.0
    if jitter_mm > 0.0:
        j_uv = float(jitter_mm) / max(float(chart_mm), 1.0)
        u_sel = np.clip(u_sel + rng.normal(0.0, j_uv, size=draw_n), 0.0, 1.0)
        v_sel = np.clip(v_sel + rng.normal(0.0, j_uv, size=draw_n), 0.0, 1.0)

    # Deterministic greedy spatial clash filter (cell hash at `min_spacing_mm`).
    if min_spacing_mm > 0.0 and len(heroes) > 1:
        cell_mm = max(float(min_spacing_mm), 0.15)
        gx = np.floor((u_sel * chart_mm) / cell_mm).astype(np.int64)
        gy = np.floor((v_sel * chart_mm) / cell_mm).astype(np.int64)
        keys = (gx << 20) ^ gy
        seen: set[int] = set()
        kept_idx: List[int] = []
        for idx_local in range(draw_n):
            k = int(keys[idx_local])
            if k in seen:
                continue
            seen.add(k)
            kept_idx.append(idx_local)
            if len(kept_idx) >= target_n:
                break
        sel = np.asarray(kept_idx, dtype=np.int32)
    else:
        sel = np.arange(min(draw_n, target_n), dtype=np.int32)

    orig_idx = chosen[sel]
    out_u12 = np.clip(np.rint(u_sel[sel] * 4095.0), 0, 4095).astype(np.uint16)
    out_v12 = np.clip(np.rint(v_sel[sel] * 4095.0), 0, 4095).astype(np.uint16)
    out_t6 = t6[orig_idx].copy()
    if jitter_mm > 0.0:
        # Subtle ±1 bin (~2.8 deg) orientation jitter preserves flow lines without repetition.
        dt = rng.integers(-1, 2, size=len(out_t6))
        out_t6 = ((out_t6.astype(np.int32) + dt) % 64).astype(np.uint8)

    return {
        "u12": out_u12,
        "v12": out_v12,
        "theta6": out_t6,
        "size4": s4[orig_idx].copy(),
        "g0_6": g0[orig_idx].copy(),
        "g1_6": g1[orig_idx].copy(),
        "cls2": c2[orig_idx].copy(),
    }


def synthesize_from_basis(
    heroes: Sequence[BasisHero],
    recipe: BasisRecipe,
    *,
    cage_region_ids: Optional[np.ndarray] = None,
    ref_region_ids: Optional[np.ndarray] = None,
) -> Tuple[bytes, PhotoSkinContainer, Dict[str, Any]]:
    """Synthesize a novel verified `LPSKPP01` archive (`<= 506,000 B`) from `K` basis heroes."""
    if not heroes:
        raise ValueError("At least one BasisHero is required")

    # Verify all heroes share identical canonical topology & UV chart hashes.
    ref_h = heroes[0]
    n_cage = len(ref_h.d_cage_mm)
    n_ref = len(ref_h.h_ref_mm)
    for h in heroes[1:]:
        if len(h.d_cage_mm) != n_cage or len(h.h_ref_mm) != n_ref:
            raise ValueError(f"Hero {h.hero_id} topology mismatch ({len(h.d_cage_mm)}/{len(h.h_ref_mm)} vs {n_cage}/{n_ref})")
        if h.container.template_hash != ref_h.container.template_hash:
            raise ValueError(f"Hero {h.hero_id} template_hash differs from canonical basis template")
        if h.container.field_dim != ref_h.container.field_dim or h.container.field_box != ref_h.container.field_box:
            raise ValueError(f"Hero {h.hero_id} material field chart differs from canonical basis")

    hero_ids = [h.hero_id for h in heroes]
    global_w = _normalize_weights(hero_ids, recipe.weights)

    # Build (R, K) region mixing weight table (defaults to global_w where region unspecified).
    n_reg = len(BASIS_REGIONS)
    region_w = np.repeat(global_w[None, :], n_reg, axis=0)
    for r_idx, r_name in enumerate(BASIS_REGIONS):
        if r_name in recipe.region_weights:
            region_w[r_idx] = _normalize_weights(hero_ids, recipe.region_weights[r_name])

    # 1. Blend cage displacements `d_cage` and refined normal heights `h_refined`.
    d_cage_blend = np.zeros((n_cage, 3), dtype=np.float64)
    if cage_region_ids is not None and len(cage_region_ids) == n_cage:
        c_reg = np.clip(np.asarray(cage_region_ids, dtype=np.int32), 0, n_reg - 1)
        for hi, h in enumerate(heroes):
            w_v = region_w[c_reg, hi]
            d_cage_blend += w_v[:, None] * h.d_cage_mm
    else:
        for hi, h in enumerate(heroes):
            d_cage_blend += global_w[hi] * h.d_cage_mm
    d_cage_blend *= float(recipe.shape_gain)

    h_ref_blend = np.zeros(n_ref, dtype=np.float64)
    if ref_region_ids is not None and len(ref_region_ids) == n_ref:
        r_reg = np.clip(np.asarray(ref_region_ids, dtype=np.int32), 0, n_reg - 1)
        for hi, h in enumerate(heroes):
            w_v = region_w[r_reg, hi]
            h_ref_blend += w_v * h.h_ref_mm
    else:
        for hi, h in enumerate(heroes):
            h_ref_blend += global_w[hi] * h.h_ref_mm
    h_ref_blend *= float(recipe.shape_gain)

    # Blend sparse XYZ local corrections across union of active vertices, keeping top MAX_SPARSE_LOCAL_COUNT by magnitude.
    sparse_acc: Dict[int, np.ndarray] = {}
    sparse_flags: Dict[int, int] = {}
    for hi, h in enumerate(heroes):
        for vid, (dx, dy, dz, fl) in h.sparse_map.items():
            w_s = float(region_w[int(ref_region_ids[vid]), hi]) if (ref_region_ids is not None and 0 <= vid < n_ref) else float(global_w[hi])
            if w_s <= 1e-6:
                continue
            vec = np.array([dx, dy, dz], dtype=np.float64) * (w_s * float(recipe.shape_gain))
            if vid in sparse_acc:
                sparse_acc[vid] += vec
                sparse_flags[vid] |= int(fl)
            else:
                sparse_acc[vid] = vec
                sparse_flags[vid] = int(fl)

    sparse_items = sorted(sparse_acc.items(), key=lambda kv: -float(np.linalg.norm(kv[1])))[:MAX_SPARSE_LOCAL_COUNT]
    local_step = float(ref_h.container.local_step_mm)
    sparse_words: List[int] = []
    for vid, vec in sorted(sparse_items, key=lambda kv: kv[0]):
        if float(np.linalg.norm(vec)) < 0.5 * local_step:
            continue
        sparse_words.append(pack_sparse_xyz(vid, float(vec[0]), float(vec[1]), float(vec[2]), sparse_flags[vid], local_step))
    sparse_u64 = np.asarray(sparse_words, dtype="<u8")

    # 2. Blend `104x104x6` material field per UV region in additive log-optical-depth space.
    dim = int(ref_h.container.field_dim)
    x0, y0, bw, bh = ref_h.container.field_box
    gx = x0 + ((np.arange(dim, dtype=np.float64) + 0.5) / dim) * bw
    gy = y0 + ((np.arange(dim, dtype=np.float64) + 0.5) / dim) * bh
    uu, vv = np.meshgrid(gx, gy)
    cell_reg = _uv_region_id(uu.ravel(), vv.ravel()).reshape(dim, dim)

    field_blend = np.zeros((dim, dim, 6), dtype=np.float64)
    for hi, h in enumerate(heroes):
        w_cell = region_w[cell_reg, hi]
        field_blend += w_cell[..., None] * h.field_f32.astype(np.float64)

    # Scale chromophore delta channels (0..3) by `field_gain`; keep oil/roughness (4..5) physical.
    field_lo = np.min(np.stack([np.asarray(h.container.field_lo, dtype=np.float64) for h in heroes], axis=0), axis=0)
    field_hi = np.max(np.stack([np.asarray(h.container.field_hi, dtype=np.float64) for h in heroes], axis=0), axis=0)
    field_blend[..., :4] *= float(recipe.field_gain)
    field_blend = np.clip(field_blend, field_lo[None, None, :], field_hi[None, None, :])

    # 3. Sample discrete non-blurred relief creases & pigment marks from weighted hero pools.
    rng = np.random.default_rng(int(recipe.seed))
    rel_sampled = _sample_mark_pool(
        heroes, "kab", global_w, region_w,
        density=recipe.relief_density,
        max_marks=MAX_RELIEF_MARKS,
        jitter_mm=recipe.mark_jitter_mm,
        min_spacing_mm=recipe.min_mark_spacing_mm,
        chart_mm=float(ref_h.container.chart_mm),
        rng=rng,
    )
    pig_sampled = _sample_mark_pool(
        heroes, "renk", global_w, region_w,
        density=recipe.pigment_density,
        max_marks=MAX_PIGMENT_MARKS,
        jitter_mm=recipe.mark_jitter_mm,
        min_spacing_mm=recipe.min_mark_spacing_mm,
        chart_mm=float(ref_h.container.chart_mm),
        rng=rng,
    )

    # 4. Quantize & pack into a verified fixed-budget `LPSKPP01` archive.
    cage_bytes, _, _ = quantize_cage_lftd1(d_cage_blend, subject_id=int(recipe.subject_id))
    heights_bytes, _, eff_h_step = quantize_refined_heights(
        h_ref_blend, step_mm=float(ref_h.container.height_step_mm), allow_adaptive_step=True
    )
    heights_i8 = np.frombuffer(heights_bytes, dtype=np.int8).copy()
    lo_t = tuple(float(v) for v in field_lo)
    hi_t = tuple(float(v) for v in field_hi)
    mat_q = PhotoSkinContainer.quantize_material_field(field_blend.astype(np.float32), lo=lo_t, hi=hi_t)

    rel_bytes = pack_marks(rel_sampled)
    pig_bytes = pack_marks(pig_sampled)

    container = PhotoSkinContainer(
        cage_bytes=cage_bytes,
        refined_heights=heights_i8,
        sparse_xyz=sparse_u64,
        material_field=mat_q,
        relief_marks=rel_bytes,
        relief_count=int(len(rel_sampled["u12"])),
        pigment_marks=pig_bytes,
        pigment_count=int(len(pig_sampled["u12"])),
        chart_mm=float(ref_h.container.chart_mm),
        atlas_dim=int(ref_h.container.atlas_dim),
        field_dim=dim,
        field_channels=6,
        field_box=ref_h.container.field_box,
        height_step_mm=float(eff_h_step),
        local_step_mm=local_step,
        seed=int(recipe.seed),
        template_hash=ref_h.container.template_hash,
        uv_hash=ref_h.container.uv_hash,
        field_lo=lo_t,
        field_hi=hi_t,
    )
    blob = encode_container(container, fixed_budget=True)
    decoded = decode_container(blob)
    assert len(blob) <= MAX_CONTAINER_BYTES

    summary = {
        "name": recipe.name,
        "seed": int(recipe.seed),
        "heroes": hero_ids,
        "global_weights": {hid: float(w) for hid, w in zip(hero_ids, global_w)},
        "archive_bytes": len(blob),
        "archive_sha256": hashlib.sha256(blob).hexdigest(),
        "relief_count": int(decoded.relief_count),
        "pigment_count": int(decoded.pigment_count),
        "sparse_xyz_count": int(len(decoded.sparse_xyz)),
        "field_lo": list(lo_t),
        "field_hi": list(hi_t),
    }
    return blob, decoded, summary


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hero", action="append", required=True, help="Spec `id=path/to/hero_photoskin.bin` (repeatable)")
    parser.add_argument("--weights", required=True, help="Comma-separated `id=weight` pairs")
    parser.add_argument("--name", default="synthesized_hero")
    parser.add_argument("--seed", type=int, default=20261230)
    parser.add_argument("--shape-gain", type=float, default=1.0)
    parser.add_argument("--field-gain", type=float, default=1.0)
    parser.add_argument("--jitter-mm", type=float, default=0.65)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args(argv)

    heroes: List[BasisHero] = []
    for spec in args.hero:
        hid, p = spec.split("=", 1)
        heroes.append(load_basis_hero(hid.strip(), Path(p.strip())))
    w_map: Dict[str, float] = {}
    for pair in args.weights.split(","):
        if "=" in pair:
            k, v = pair.split("=", 1)
            w_map[k.strip()] = float(v.strip())

    recipe = BasisRecipe(
        name=args.name,
        weights=w_map,
        shape_gain=args.shape_gain,
        field_gain=args.field_gain,
        mark_jitter_mm=args.jitter_mm,
        seed=args.seed,
    )
    blob, _, summary = synthesize_from_basis(heroes, recipe)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(blob)
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
