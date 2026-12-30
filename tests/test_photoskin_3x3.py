"""Unit tests for 9-view 3x3 PhotoSkin++ grid slicing, split invariants, h_mm smoothing, and LPSKPP01 packing."""

from __future__ import annotations

import sys
from pathlib import Path
from unittest.mock import patch

import numpy as np
import pytest
from PIL import Image
from scipy import sparse

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from photoskin_clay_fit import (  # noqa: E402
    AnatomicalBarriers,
    ClayFitResult,
    EyeGlobeSpec,
    SubdivisionMesh,
    compute_vertex_normals,
    encode_photoskin_geometry,
)
from photoskin_delight import (  # noqa: E402
    DEFAULT_FIELD_DIM,
    ExtractedMarks,
)
from photoskin_pack import (  # noqa: E402
    MAX_CONTAINER_BYTES,
    decode_container,
    unpack_marks,
)
from render_9view_anchor_grid import NINE_GRID_VIEWS  # noqa: E402
from run_photoskin_s0 import (  # noqa: E402
    REGION_NAMES,
    SubjectMeshBundle,
    _align_tile_to_anchor,
    _apply_h_mm_smoothing_and_repack,
    _build_lpskpp_from_fit,
    _load_rgb_srgb01,
    main,
    run_distill,
    slice_3x3_grid,
    smooth_refined_heights_laplacian,
    split_train_held_out,
)


def _build_grid_mesh_bundle(nx: int = 12, ny: int = 12) -> SubjectMeshBundle:
    """Create a tiny planar triangle grid mesh bundle for fast (< 0.1s) unit tests."""
    xs = np.linspace(-40.0, 40.0, nx)
    ys = np.linspace(240.0, 320.0, ny)
    xx, yy = np.meshgrid(xs, ys)
    zz = np.full_like(xx, 110.0)
    pos = np.stack([xx.ravel(), yy.ravel(), zz.ravel()], axis=1).astype(np.float64)

    tris = []
    for r in range(ny - 1):
        for c in range(nx - 1):
            i0 = r * nx + c
            i1 = i0 + 1
            i2 = i0 + nx
            i3 = i2 + 1
            tris.append([i0, i1, i3])
            tris.append([i0, i3, i2])
    tris_arr = np.asarray(tris, dtype=np.int32)
    n_v = len(pos)
    S = sparse.eye(n_v, format="csr", dtype=np.float64)
    reg_ids = np.ones(n_v, dtype=np.int32)
    mesh = SubdivisionMesh(
        cage_vertices=pos.copy(),
        refined_triangles=tris_arr,
        subdivision_matrix=S,
        cage_triangles=tris_arr.copy(),
        region_ids=reg_ids,
        region_names=dict(REGION_NAMES),
    )
    uv = np.stack(
        [
            (pos[:, 0] + 40.0) / 80.0 * 0.6 + 0.2,
            (pos[:, 1] - 240.0) / 80.0 * 0.6 + 0.27,
        ],
        axis=1,
    )
    tri_uv = uv[tris_arr]
    nrm = compute_vertex_normals(pos, tris_arr)
    masks = np.zeros((n_v, 4), dtype=np.float64)
    masks[:, 3] = 1.0
    eye_specs = (
        EyeGlobeSpec(center_mm=(-20.0, 290.0, 90.0), lid_vertex_ids=np.empty(0, dtype=np.int32)),
        EyeGlobeSpec(center_mm=(20.0, 290.0, 90.0), lid_vertex_ids=np.empty(0, dtype=np.int32)),
    )
    return SubjectMeshBundle(
        mesh=mesh,
        cage_orig_ids=np.arange(n_v, dtype=np.int32),
        ref_orig_ids=np.arange(n_v, dtype=np.int32),
        ref_normals=nrm,
        ref_ao=np.ones(n_v, dtype=np.float64),
        ref_masks=masks,
        tri_tissues=np.zeros(len(tris_arr), dtype=np.int32),
        tri_corner_uvs=tri_uv,
        vertex_uvs=uv,
        vertex_is_skin=np.ones(n_v, dtype=bool),
        eye_globes=eye_specs,
        nostril_pairs=np.empty((0, 2), dtype=np.int32),
        region_ids=reg_ids,
        subdivision_fit_err_mm={"median_mm": 0.0, "p95_mm": 0.0, "max_mm": 0.0},
    )


def _make_dummy_marks(kind: str, count: int, seed: int) -> ExtractedMarks:
    rng = np.random.default_rng(seed)
    return ExtractedMarks(
        kind=kind,
        u12=rng.integers(900, 3200, size=count, dtype=np.uint16),
        v12=rng.integers(1200, 3400, size=count, dtype=np.uint16),
        theta6=rng.integers(0, 64, size=count, dtype=np.uint8),
        size4=rng.integers(1, 8, size=count, dtype=np.uint8),
        g0_6=rng.integers(10, 40, size=count, dtype=np.uint8),
        g1_6=rng.integers(8, 36, size=count, dtype=np.uint8),
        cls2=np.zeros(count, dtype=np.uint8) if kind == "kab" else np.ones(count, dtype=np.uint8),
        gain_reduction_per_byte=np.ones(count, dtype=np.float32),
        region_ids=np.ones(count, dtype=np.int32),
        rejected_count=0,
    )


def test_slice_3x3_grid_canonical_layout_and_exact_pixels() -> None:
    tile = 418
    grid = np.zeros((3 * tile, 3 * tile, 3), dtype=np.float64)
    yy, xx = np.meshgrid(np.linspace(0.0, 0.2, tile), np.linspace(0.0, 0.2, tile), indexing="ij")
    for idx in range(9):
        r, c = divmod(idx, 3)
        base = np.array([(idx + 1) / 12.0, r / 4.0, c / 4.0], dtype=np.float64)
        patch = base[None, None, :] + np.stack([xx, yy, np.zeros_like(xx)], axis=-1)
        grid[r * tile : (r + 1) * tile, c * tile : (c + 1) * tile] = patch

    tiles = slice_3x3_grid(grid)
    assert len(tiles) == 9
    for idx, (tile_dict, spec) in enumerate(zip(tiles, NINE_GRID_VIEWS)):
        vname, yaw, el, held = spec
        r, c = divmod(idx, 3)
        assert tile_dict["index"] == idx
        assert tile_dict["row"] == r and tile_dict["col"] == c
        assert tile_dict["name"] == vname
        assert tile_dict["yaw_deg"] == pytest.approx(yaw)
        assert tile_dict["elevation_deg"] == pytest.approx(el)
        assert tile_dict["held_out"] is held
        assert tile_dict["image"].shape == (tile, tile, 3)
        np.testing.assert_allclose(
            tile_dict["image"],
            grid[r * tile : (r + 1) * tile, c * tile : (c + 1) * tile],
            atol=0.0,
        )

    # Non-multiple-of-3 dimensions still cover the entire grid without gaps or overlaps.
    odd_grid = np.arange(100 * 101 * 3, dtype=np.float64).reshape(100, 101, 3)
    odd_tiles = slice_3x3_grid(odd_grid)
    row_h = [odd_tiles[r * 3]["image"].shape[0] for r in range(3)]
    col_w = [odd_tiles[c]["image"].shape[1] for c in range(3)]
    assert sum(row_h) == 100 and sum(col_w) == 101


def test_split_train_held_out_strict_invariants() -> None:
    grid = np.zeros((30, 30, 3), dtype=np.float64)
    tiles = slice_3x3_grid(grid)
    train, held = split_train_held_out(tiles)

    assert len(train) == 7
    assert len(held) == 2

    train_poses = {(t["yaw_deg"], t["elevation_deg"]) for t in train}
    held_poses = {(t["yaw_deg"], t["elevation_deg"]) for t in held}
    assert train_poses == {
        (-90.0, 0.0),
        (-45.0, 0.0),
        (0.0, 0.0),
        (45.0, 0.0),
        (90.0, 0.0),
        (0.0, 25.0),
        (0.0, -25.0),
    }
    assert held_poses == {(-30.0, 0.0), (30.0, 0.0)}
    assert {t["name"] for t in train}.isdisjoint({t["name"] for t in held})
    assert {t["index"] for t in train}.isdisjoint({t["index"] for t in held})
    assert all(not t["held_out"] for t in train)
    assert all(t["held_out"] for t in held)

    with pytest.raises(ValueError, match="Duplicate tile"):
        split_train_held_out(list(tiles) + [tiles[0]])


def test_smooth_refined_heights_laplacian_suppresses_ripples_and_repacks() -> None:
    nx, ny = 14, 14
    bundle = _build_grid_mesh_bundle(nx=nx, ny=ny)
    L = bundle.mesh.laplacian_ref
    n_v = bundle.mesh.n_ref

    # Constant field is an exact fixed point.
    const_h = np.full(n_v, 0.75, dtype=np.float64)
    np.testing.assert_allclose(smooth_refined_heights_laplacian(const_h, L, iterations=4, lam=0.4), const_h, atol=1e-12)

    # Vertical alternating crease ripples + smooth macro bump.
    cols = np.arange(n_v) % nx
    rows = np.arange(n_v) // nx
    macro = 0.50 * np.exp(-((cols - 6.5) ** 2 + (rows - 6.5) ** 2) / 18.0)
    ripples = 0.60 * np.where(cols % 2 == 0, 1.0, -1.0)
    raw_h = macro + ripples

    sm_h = smooth_refined_heights_laplacian(raw_h, L, iterations=2, lam=0.35)
    assert float(sm_h.min()) >= float(raw_h.min()) - 1e-12
    assert float(sm_h.max()) <= float(raw_h.max()) + 1e-12

    rough_before = float(np.sqrt(np.mean((L @ raw_h) ** 2)))
    rough_after = float(np.sqrt(np.mean((L @ sm_h) ** 2)))
    assert rough_after < 0.35 * rough_before

    # Verify parameter validation.
    with pytest.raises(ValueError):
        smooth_refined_heights_laplacian(raw_h, L, lam=1.2)
    with pytest.raises(ValueError):
        smooth_refined_heights_laplacian(raw_h, L, iterations=-1)
    bad = raw_h.copy()
    bad[0] = np.nan
    with pytest.raises(ValueError):
        smooth_refined_heights_laplacian(bad, L)

    # Full repack round-trip via _apply_h_mm_smoothing_and_repack (max_sparse_local=0).
    d_cage = np.zeros((bundle.mesh.n_cage, 3), dtype=np.float64)
    empty_ids = np.empty(0, dtype=np.int32)
    empty_d = np.empty((0, 3), dtype=np.float64)
    blob0, stats0 = encode_photoskin_geometry(
        d_cage, raw_h, empty_ids, empty_d,
        allow_adaptive_height_step=True,
        template_sha256=bundle.mesh.template_sha256(),
        topology_sha256=bundle.mesh.topology_sha256(),
    )
    clay_res = ClayFitResult(
        d_cage_mm=d_cage,
        h_mm=raw_h,
        sparse_vertex_ids=empty_ids,
        sparse_deltas_mm=empty_d,
        decoded_vertices_mm=bundle.mesh.refined_rest + bundle.ref_normals * raw_h[:, None],
        decoded_normals=bundle.ref_normals.copy(),
        container_bytes=blob0,
        section_stats=stats0,
        light_params=[],
        flipped_triangles=0,
        min_area_ratio=1.0,
        min_eye_clearance_mm=5.0,
        min_nostril_opening_mm=5.0,
        stage_history=[],
        stalled_regions=[],
        held_out_metrics=[],
    )
    upd, sm_stats = _apply_h_mm_smoothing_and_repack(
        bundle, clay_res, AnatomicalBarriers(eye_globes=bundle.eye_globes), iterations=2, lam=0.35
    )
    assert sm_stats["applied"] is True
    assert sm_stats["roughness_rms_after_mm"] < 0.35 * sm_stats["roughness_rms_before_mm"]
    assert upd.flipped_triangles == 0
    assert upd.section_stats.n_sparse == 0


def test_align_tile_to_anchor_registers_and_rejects_bad_tile() -> None:
    sz = 128
    yy, xx = np.mgrid[0:sz, 0:sz]
    anchor_mask = (((xx - 64.0) / 28.0) ** 2 + ((yy - 66.0) / 42.0) ** 2) <= 1.0
    # Slightly enlarged + shifted target bust on uniform dark background.
    tgt_fg = (((xx - 70.0) / 31.0) ** 2 + ((yy - 62.0) / 46.5) ** 2) <= 1.0
    tgt_rgb = np.repeat(np.where(tgt_fg[..., None], 0.62, 0.10), 3, axis=-1)

    _al_rgb, _al_mask, rep = _align_tile_to_anchor(tgt_rgb, anchor_mask, "photo_front", mask_threshold=0.06)
    assert not rep["rejected"]
    assert rep["iou_after"] >= rep["iou_before"]
    assert rep["iou_after"] > 0.90
    assert 0.35 <= rep["alignment_weight"] <= 1.0

    # Wildly misplaced tiny blob must be rejected with weight 0.0.
    bad_fg = (((xx - 20.0) / 8.0) ** 2 + ((yy - 22.0) / 8.0) ** 2) <= 1.0
    bad_rgb = np.repeat(np.where(bad_fg[..., None], 0.70, 0.10), 3, axis=-1)
    _, _, rep_bad = _align_tile_to_anchor(bad_rgb, anchor_mask, "photo_bad", mask_threshold=0.06)
    assert rep_bad["rejected"] is True
    assert rep_bad["alignment_weight"] == 0.0


def test_lpskpp_roundtrip_within_506kb_delta_mode() -> None:
    bundle = _build_grid_mesh_bundle(nx=12, ny=12)
    n_v = bundle.mesh.n_ref
    d_cage = np.zeros((bundle.mesh.n_cage, 3), dtype=np.float64)
    h_mm = smooth_refined_heights_laplacian(np.linspace(-0.2, 0.2, n_v), bundle.mesh.laplacian_ref, iterations=2, lam=0.35)
    blob0, stats0 = encode_photoskin_geometry(
        d_cage, h_mm, np.empty(0, dtype=np.int32), np.empty((0, 3), dtype=np.float64),
        allow_adaptive_height_step=True,
        template_sha256=bundle.mesh.template_sha256(),
        topology_sha256=bundle.mesh.topology_sha256(),
    )
    clay_res = ClayFitResult(
        d_cage_mm=d_cage,
        h_mm=h_mm,
        sparse_vertex_ids=np.empty(0, dtype=np.int32),
        sparse_deltas_mm=np.empty((0, 3), dtype=np.float64),
        decoded_vertices_mm=bundle.mesh.refined_rest,
        decoded_normals=bundle.ref_normals,
        container_bytes=blob0,
        section_stats=stats0,
        light_params=[],
        flipped_triangles=0,
        min_area_ratio=1.0,
        min_eye_clearance_mm=5.0,
        min_nostril_opening_mm=5.0,
        stage_history=[],
        stalled_regions=[],
        held_out_metrics=[],
    )
    delta_lo = np.array([-0.55, -0.55, -0.18, -0.12, 0.12, 0.16], dtype=np.float64)
    delta_hi = np.array([0.55, 0.55, 0.18, 0.20, 0.88, 0.72], dtype=np.float64)
    field_f32 = np.zeros((DEFAULT_FIELD_DIM, DEFAULT_FIELD_DIM, 6), dtype=np.float32)
    field_f32[..., 0] = 0.12
    field_f32[..., 1] = -0.08
    field_f32[..., 4] = 0.45
    field_f32[..., 5] = 0.34
    rel = _make_dummy_marks("kab", 180, seed=11)
    pig = _make_dummy_marks("renk", 240, seed=22)

    packed, dec = _build_lpskpp_from_fit(bundle, clay_res, field_f32, delta_lo, delta_hi, rel, pig, seed=7)
    assert len(packed) <= MAX_CONTAINER_BYTES
    dec2 = decode_container(packed)
    assert dec2.relief_count == 180 and dec2.pigment_count == 240
    assert dec2.field_lo[0] == pytest.approx(-0.55)
    assert dec2.field_lo[0] >= -1.1  # Nobody delta-mode contract consumed by pass_bake.wgsl
    assert len(dec2.sparse_xyz) == 0
    r_up = unpack_marks(dec2.relief_marks, dec2.relief_count)
    p_up = unpack_marks(dec2.pigment_marks, dec2.pigment_count)
    np.testing.assert_array_equal(r_up["u12"], rel.u12)
    np.testing.assert_array_equal(p_up["u12"], pig.u12)
    assert dec.field_hi[0] == pytest.approx(0.55)


def test_use_3x3_cli_auto_enable_dispatch(tmp_path: Path) -> None:
    targets = tmp_path / "targets"
    targets.mkdir()
    Image.fromarray(np.full((30, 30, 3), 120, dtype=np.uint8)).save(targets / "s9_clay_3x3.png")
    Image.fromarray(np.full((30, 30, 3), 40, dtype=np.uint8)).save(targets / "s9_photo_3x3.png")

    with patch("run_photoskin_s0.run_distill_3x3", return_value={"mode": "3x3_9view"}) as mock_3x3:
        res = run_distill(
            asset_root=tmp_path,
            targets_dir=targets,
            loft_renders_dir=tmp_path,
            out_dir=tmp_path / "out",
            hero_id="s9",
            use_3x3=True,
        )
        assert res["mode"] == "3x3_9view"
        mock_3x3.assert_called_once()

    with patch("run_photoskin_s0.run_distill_3x3") as mock_3x3:
        main([
            "--asset-root", str(tmp_path),
            "--targets-dir", str(targets),
            "--out-dir", str(tmp_path / "out"),
            "--hero-id", "s9",
            "--use-3x3",
            "--h-smooth-iters", "3",
            "--h-smooth-lam", "0.4",
        ])
        mock_3x3.assert_called_once()
        assert mock_3x3.call_args.kwargs["h_smooth_iters"] == 3
        assert mock_3x3.call_args.kwargs["h_smooth_lam"] == pytest.approx(0.4)

    # Without 3x3 PNGs present, --use-3x3 falls back to 2-view mode cleanly.
    empty_targets = tmp_path / "empty_targets"
    empty_targets.mkdir()
    with patch("run_photoskin_s0.load_s0_mesh_bundle", return_value=_build_grid_mesh_bundle(4, 4)):
        with pytest.raises(FileNotFoundError, match="s9_clay_0.png"):
            run_distill(
                asset_root=tmp_path,
                targets_dir=empty_targets,
                loft_renders_dir=tmp_path,
                out_dir=tmp_path / "out",
                hero_id="s9",
                use_3x3=True,
            )


def test_real_s0_3x3_grids_slice_if_present() -> None:
    primary_root = Path("/Users/nicholasbardy/git/loft/out/photoskin_s0/targets")
    clay_p = primary_root / "s0_clay_3x3.png"
    photo_p = primary_root / "s0_photo_3x3.png"
    if not (clay_p.is_file() and photo_p.is_file()):
        pytest.skip("Real s0 3x3 target grids not present locally")
    clay_tiles = slice_3x3_grid(_load_rgb_srgb01(clay_p))
    photo_tiles = slice_3x3_grid(_load_rgb_srgb01(photo_p))
    ct, ch = split_train_held_out(clay_tiles)
    pt, ph = split_train_held_out(photo_tiles)
    assert len(ct) == 7 and len(ch) == 2
    assert len(pt) == 7 and len(ph) == 2
    assert all(t["image"].shape == (418, 418, 3) for t in clay_tiles + photo_tiles)
    assert all(np.all(np.isfinite(t["image"])) for t in clay_tiles + photo_tiles)
