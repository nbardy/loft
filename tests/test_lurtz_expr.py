# SPDX-License-Identifier: Apache-2.0
"""Unit and regression tests for Lurtz v6 ExprDeltas & LurtzSkin256 GPU tables."""

from __future__ import annotations

import re
import sys
import zlib
from pathlib import Path

import numpy as np
from scipy import sparse

REPO_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = REPO_ROOT / "tools"
PRIMARY_TABLES = Path("/Users/nicholasbardy/git/loft/out/lurtz_hero/tables")
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from photoskin_clay_fit import (  # noqa: E402
    SubdivisionMesh,
    build_unique_edges_and_laplacian,
    count_flipped_triangles,
)
from run_photoskin_lurtz import (  # noqa: E402
    LURTZ_EXPR_NAMES,
    LURTZ_EXPR_SCALE_MM,
    LURTZ_GRID_7_VIEWS,
    LURTZ_SKIN_BYTES,
    LURTZ_SKIN_DIM,
    LURTZ_SKIN_MEL_SCALE,
    LURTZ_SKIN_RED_SCALE,
    LURTZ_SKIN_RELIEF_SCALE,
    _anatomical_expression_prior,
    apply_eye_globe_guard,
    compute_wrinkle_tension,
    load_lurtz_cage,
    min_eye_clearance_mm,
    pack_expr_deltas,
    pack_lurtz_skin_u32,
    unpack_expr_deltas,
    unpack_lurtz_skin_u32,
)


def _tables_dir() -> Path:
    local = REPO_ROOT / "out/lurtz_hero/tables"
    return local if (local / "HeadGeom.bin").is_file() else PRIMARY_TABLES


def test_grid_7_views_include_profiles_and_hold_out_30deg() -> None:
    yaws_els = {(yaw, el) for _, _, _, yaw, el in LURTZ_GRID_7_VIEWS}
    assert len(LURTZ_GRID_7_VIEWS) == 7
    assert (-90.0, 0.0) in yaws_els
    assert (90.0, 0.0) in yaws_els
    assert (-45.0, 0.0) in yaws_els
    assert (45.0, 0.0) in yaws_els
    assert (0.0, 0.0) in yaws_els
    assert (0.0, 25.0) in yaws_els
    assert (0.0, -25.0) in yaws_els
    assert (-30.0, 0.0) not in yaws_els
    assert (30.0, 0.0) not in yaws_els


def test_smoothstep_supports_descending_edges() -> None:
    from run_photoskin_lurtz import _smoothstep

    xs = np.array([150.0, 184.0, 199.0, 214.0, 240.0])
    ys = _smoothstep(214.0, 184.0, xs)
    assert np.isclose(ys[0], 1.0)
    assert np.isclose(ys[1], 1.0)
    assert np.isclose(ys[2], 0.5)
    assert np.isclose(ys[3], 0.0)
    assert np.isclose(ys[4], 0.0)


def test_lurtz_skin_256_byte_size_and_roundtrip() -> None:
    rng = np.random.default_rng(7)
    field = np.zeros((LURTZ_SKIN_DIM, LURTZ_SKIN_DIM, 4), dtype=np.float32)
    field[..., 0] = rng.uniform(0.0, 1.0, size=(LURTZ_SKIN_DIM, LURTZ_SKIN_DIM))
    field[..., 1] = rng.uniform(-LURTZ_SKIN_MEL_SCALE, LURTZ_SKIN_MEL_SCALE, size=(LURTZ_SKIN_DIM, LURTZ_SKIN_DIM))
    field[..., 2] = rng.uniform(-0.40, LURTZ_SKIN_RED_SCALE, size=(LURTZ_SKIN_DIM, LURTZ_SKIN_DIM))
    field[..., 3] = rng.uniform(-LURTZ_SKIN_RELIEF_SCALE, LURTZ_SKIN_RELIEF_SCALE, size=(LURTZ_SKIN_DIM, LURTZ_SKIN_DIM))

    # Exact zeros must stay exact zeros after packing.
    field[0, 0, :] = 0.0
    packed = pack_lurtz_skin_u32(field)
    blob = packed.tobytes()
    assert packed.shape == (256, 256)
    assert len(blob) == LURTZ_SKIN_BYTES == 262_144

    decoded = unpack_lurtz_skin_u32(np.frombuffer(blob, dtype="<u4").reshape(256, 256))
    assert np.allclose(decoded[0, 0], 0.0, atol=0.0)
    assert np.max(np.abs(decoded[..., 0] - field[..., 0])) <= 0.5 / 255.0 + 1e-6
    assert np.max(np.abs(decoded[..., 1] - field[..., 1])) <= 0.5 * LURTZ_SKIN_MEL_SCALE / 127.0 + 1e-6
    assert np.max(np.abs(decoded[..., 2] - field[..., 2])) <= 0.5 * LURTZ_SKIN_RED_SCALE / 127.0 + 1e-6
    assert np.max(np.abs(decoded[..., 3] - field[..., 3])) <= 0.5 * LURTZ_SKIN_RELIEF_SCALE / 127.0 + 1e-6

    skin_path = _tables_dir() / "LurtzSkin256.bin"
    if skin_path.is_file():
        disk = skin_path.read_bytes()
        assert len(disk) == LURTZ_SKIN_BYTES
        assert len(zlib.compress(disk, 9)) <= 220_000
        vals = unpack_lurtz_skin_u32(np.frombuffer(disk, dtype="<u4").reshape(256, 256))
        assert np.all(np.isfinite(vals))
        assert float(vals[..., 0].max()) > 0.5
        assert float(np.ptp(vals[..., 3])) > 0.05


def test_expr_deltas_pack_unpack_roundtrip() -> None:
    n_v = 128
    rng = np.random.default_rng(11)
    hdr_in = [
        (0.0, 0.65, LURTZ_EXPR_SCALE_MM, 0.55),
        (6.2, 1.25, LURTZ_EXPR_SCALE_MM, 1.15),
        (22.5, 1.15, LURTZ_EXPR_SCALE_MM, 1.35),
        (18.5, 1.55, LURTZ_EXPR_SCALE_MM, 1.55),
    ]
    deltas_in = [rng.uniform(-12.0, 12.0, size=(n_v, 3)) for _ in range(4)]
    wrinkles_in = [rng.uniform(0.0, 1.0, size=n_v) for _ in range(4)]
    blob = pack_expr_deltas(hdr_in, deltas_in, wrinkles_in, scale_mm=LURTZ_EXPR_SCALE_MM)
    assert len(blob) == (16 + 4 * n_v) * 4

    hdr_out, deltas_out, wrinkles_out = unpack_expr_deltas(blob, n_v)
    assert np.allclose(hdr_out, np.asarray(hdr_in, dtype=np.float32), atol=1e-6)
    for i in range(4):
        assert np.max(np.abs(deltas_out[i] - deltas_in[i])) <= 0.5 * LURTZ_EXPR_SCALE_MM + 1e-5
        assert np.max(np.abs(wrinkles_out[i] - wrinkles_in[i])) <= 0.5 / 255.0 + 1e-5


def test_all_four_expressions_zero_exterior_flips_and_eye_clearance() -> None:
    tables = _tables_dir()
    if not (tables / "HeadGeom.bin").is_file():
        return
    cage = load_lurtz_cage(tables)
    pos, tris, tissue, ext = cage["pos"], cage["tris"], cage["tissue"], cage["exterior"]
    n_v = len(pos)
    edges, _, _, _ = build_unique_edges_and_laplacian(n_v, tris)
    ext_tri_mask = ext[tris].all(axis=1) & (tissue[tris] == 0).all(axis=1)
    mesh_ext = SubdivisionMesh(
        cage_vertices=pos,
        refined_triangles=tris[ext_tri_mask],
        subdivision_matrix=sparse.eye(n_v, format="csr"),
        cage_triangles=tris[ext_tri_mask],
    )

    # Check anatomical prior directly for all 4 expressions with eye globe guard.
    for e_idx, ename in enumerate(LURTZ_EXPR_NAMES):
        d_prior, gape_mm, brow_frown, wr_boost = _anatomical_expression_prior(
            pos, cage["jaw_w"], tissue, ext, cage["lip_ring"], ename
        )
        posed = apply_eye_globe_guard(pos + d_prior, pos, ext, tissue, clear_mm=0.15)
        posed[tissue != 0] = pos[tissue != 0]
        assert count_flipped_triangles(posed, mesh_ext)[0] == 0, f"{ename} prior flipped exterior tris"
        assert min_eye_clearance_mm(posed, pos, ext, tissue) >= 0.14, f"{ename} prior violated eye clearance"
        neck_gain = 3.2 if ename == "howl" else (2.8 if ename == "yell" else (1.1 if ename == "snarl" else 0.0))
        wr = compute_wrinkle_tension(pos, posed, edges, tissue, wr_boost, neck_cord_gain=neck_gain)
        assert float(wr.min()) >= 0.0 and float(wr.max()) <= 1.0
        if ename in ("howl", "yell"):
            neck_m = (tissue == 0) & (pos[:, 1] > 150.0) & (pos[:, 1] < 205.0) & (pos[:, 2] > 60.0)
            assert float(np.percentile(wr[neck_m], 95.0)) > 0.25, f"{ename} missing dynamic neck-cord tension"

    # Also verify shipped ExprDeltas.bin if present.
    expr_path = tables / "ExprDeltas.bin"
    if expr_path.is_file():
        hdr, deltas, wrinkles = unpack_expr_deltas(expr_path.read_bytes(), n_v)
        assert hdr.shape == (4, 4)
        for e_idx, ename in enumerate(LURTZ_EXPR_NAMES):
            posed = apply_eye_globe_guard(pos + deltas[e_idx], pos, ext, tissue, clear_mm=0.15)
            posed[tissue != 0] = pos[tissue != 0]
            assert count_flipped_triangles(posed, mesh_ext)[0] == 0, f"{ename} shipped flipped exterior tris"
            assert min_eye_clearance_mm(posed, pos, ext, tissue) >= 0.14, f"{ename} shipped violated eye clearance"
            assert np.all((wrinkles[e_idx] >= 0.0) & (wrinkles[e_idx] <= 1.0))


def test_main_loft_respects_ssbo_budget_and_wires_lurtz_skin_256() -> None:
    loft_src = (REPO_ROOT / "scenes/lurtz_hero/main.loft").read_text(encoding="utf-8")
    assert "LurtzSkin256" in loft_src
    assert "LurtzSkin104" not in loft_src
    for m in re.finditer(r"reads\s*\[([^\]]+)\]", loft_src):
        items = [x.strip() for x in m.group(1).split(",") if x.strip()]
        non_ssbo = {"FrameUniform", "DfgLut", "KeyZ", "RimZ", "Z", "Direct", "Substrate", "Guide", "Frizz", "LitPlate", "Bloom", "Linear"}
        ssbos = [it for it in items if it.split(" as ")[0].strip() not in non_ssbo]
        assert len(ssbos) <= 6, f"Pass exceeded <= 6 SSBOs: {ssbos}"
