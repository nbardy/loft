"""Comprehensive verification suite for Loft PhotoSkin++ Stage 1:
  - tools/photoskin_capture.py (9-camera manifest, hash-cached adapter, 2D similarity registration)
  - tools/photoskin_clay_fit.py (coarse-to-fine Shape-from-Clay solver, barriers, binary budgets)

Run with:
  uv run --with numpy --with scipy --with pillow --with pytest pytest -v tests/test_photoskin_clay.py
"""

from __future__ import annotations

import hashlib
import io
import json
import math
import sys
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
import pytest
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parents[1]
TOOLS_DIR = REPO_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from photoskin_capture import (  # noqa: E402
    DEFAULT_DIST_MM,
    DEFAULT_LIGHT_ANCHOR_MM,
    DEFAULT_NINE_VIEWS,
    DEFAULT_PIVOT_MM,
    HEAD_HERO_DECLARED_PARAMS,
    HEAD_HERO_ELEVATION_TO_ANGLE,
    LURTZ_DECLARED_PARAMS,
    LURTZ_DIST_MM,
    LURTZ_PITCH_MAX_DEG,
    LURTZ_PITCH_MIN_DEG,
    PLENS_FOCAL_MM,
    PLENS_SENSOR_H_MM,
    AlignmentConfig,
    CliHookBackend,
    GeminiNanoBananaBackend,
    HashCachedTargetAdapter,
    PendingBillingError,
    PreGeneratedDirBackend,
    RefusedGenerationError,
    Similarity2D,
    TargetAdapterError,
    TargetGenerationRequest,
    build_capture_manifest,
    build_lurtz_camera,
    build_nine_cameras,
    capture_paired_targets,
    fit_similarity_2d,
    load_capture_manifest,
    lurtz_pivot_mm,
    main as capture_cli_main,
    make_studio_rig,
    save_capture_manifest,
    triangulate_anchor_3d,
    validate_paired_alignment,
)
from photoskin_clay_fit import (  # noqa: E402
    BUDGET_CAGE_BYTES,
    BUDGET_HEADER_BYTES,
    BUDGET_HEIGHTS_BYTES,
    BUDGET_SPARSE_XYZ_BYTES,
    DEFAULT_EYE_CLEARANCE_MM,
    MAX_SPARSE_LOCAL_COUNT,
    AnatomicalBarriers,
    BudgetExceededError,
    ClayFitConfig,
    ClayLightParams,
    ClayLinearizedProblem,
    ClayViewObservation,
    ContainerValidationError,
    EyeGlobeSpec,
    QuantizationSaturationError,
    SolverWeights,
    SubdivisionMesh,
    _precompute_target_fields,
    build_catmull_clark_matrix,
    compute_area_weighted_3d_error,
    compute_eye_clearances,
    compute_nostril_openings,
    compute_vertex_normals,
    count_flipped_triangles,
    decode_photoskin_geometry,
    encode_photoskin_geometry,
    fit_bounded_view_lighting,
    fit_shape_from_clay,
    main as clay_cli_main,
    pack_sparse_local_xyz,
    rasterize_clay_view,
    shade_clay_luminance,
    unpack_sparse_local_xyz,
)


# ---------------------------------------------------------------------------
# Helpers: Synthetic PNGs, Manifold Head Quad Cage & Creature Triangle Mesh
# ---------------------------------------------------------------------------

def _make_png_bytes(seed: int, size: Tuple[int, int] = (32, 32)) -> bytes:
    rng = np.random.default_rng(seed)
    arr = rng.integers(0, 256, size=(size[1], size[0], 3), dtype=np.uint8)
    buf = io.BytesIO()
    Image.fromarray(arr, mode="RGB").save(buf, format="PNG")
    return buf.getvalue()


def build_synthetic_head_quad_cage(
    n_lon: int = 24,
    n_lat: int = 16,
    pivot_mm: Tuple[float, float, float] = DEFAULT_PIVOT_MM,
) -> Tuple[np.ndarray, np.ndarray]:
    """Build an outward-oriented closed quad-cage synthetic human head in Loft mm space.

    Uses a latitude-longitude quad cage with pinched-free top/bottom quad rings (open at
    tiny polar caps or capped cleanly) centered at `pivot_mm = (0, 278, 68)` mm with
    anatomical baseline relief (nose, brow, cheeks, eye sockets, chin, jaw).
    """
    cx, cy, cz = pivot_mm
    # Latitude phi from -0.44*pi (neck base) to +0.44*pi (crown) -> clean pure-quad manifold.
    phis = np.linspace(-0.44 * math.pi, 0.44 * math.pi, n_lat)
    thetas = np.linspace(-math.pi, math.pi, n_lon, endpoint=False)

    verts = []
    for phi in phis:
        cp, sp = math.cos(phi), math.sin(phi)
        for theta in thetas:
            # theta = 0 points anterior (+Z), +pi/2 points subject left (+X)
            sx = cp * math.sin(theta)
            sy = sp
            sz = cp * math.cos(theta)
            # Base cranial-facial ellipsoid (mm)
            x = cx + 74.0 * sx
            y = cy + 102.0 * sy
            z = cz + 86.0 * sz

            # Baseline head silhouette & facial anatomy (symmetric neutral template)
            # Taper jaw smoothly below mouth
            if sy < -0.1:
                taper = 1.0 - 0.16 * min(1.0, (-sy - 0.1) / 0.8)
                x = cx + (x - cx) * taper
            # Subtle nose pyramid
            nose_w = math.exp(-0.5 * ((x - cx) / 13.0) ** 2 - 0.5 * ((y - (cy + 8.0)) / 24.0) ** 2)
            if sz > 0.35:
                z += 15.0 * nose_w * max(0.0, (sz - 0.35) / 0.65)
            # Subtle orbital hollows
            for side in (-1.0, 1.0):
                orb = math.exp(-0.5 * ((x - (cx + side * 30.0)) / 13.0) ** 2 - 0.5 * ((y - (cy + 25.0)) / 11.0) ** 2)
                if sz > 0.4:
                    z -= 5.5 * orb
            # Subtle chin projection
            chin = math.exp(-0.5 * ((x - cx) / 18.0) ** 2 - 0.5 * ((y - (cy - 64.0)) / 16.0) ** 2)
            if sz > 0.3:
                z += 6.0 * chin

            verts.append([x, y, z])

    verts_arr = np.asarray(verts, dtype=np.float64)

    quads = []
    for j in range(n_lat - 1):
        for i in range(n_lon):
            i_next = (i + 1) % n_lon
            v00 = j * n_lon + i
            v10 = j * n_lon + i_next
            v11 = (j + 1) * n_lon + i_next
            v01 = (j + 1) * n_lon + i
            # Verify outward CCW winding: (v10 - v00) x (v01 - v00) points outward!
            # v10 is +theta (toward +X at front), v01 is +phi (toward +Y): (+X) x (+Y) = +Z (outward!).
            quads.append([v00, v10, v11, v01])

    quads_arr = np.asarray(quads, dtype=np.int32)
    return verts_arr, quads_arr


def build_perturbed_ground_truth_head(
    mesh: SubdivisionMesh,
) -> Tuple[np.ndarray, Dict[str, np.ndarray], AnatomicalBarriers]:
    """Perturb the neutral refined head by known 1.2 - 2.3 mm anatomical bumps.

    Bumps:
      - cheek       : +2.3 mm (left malar cheek, sigma=18 mm)
      - nose_bridge : +1.9 mm (nasal dorsum, sigma=12 mm)
      - brow        : +1.6 mm (right supraorbital brow, sigma=15 mm)
      - lower_lid   : +1.3 mm (left infraorbital/lower lid, sigma=10 mm)
    """
    X0 = mesh.refined_rest
    N0 = compute_vertex_normals(X0, mesh.refined_triangles)
    cx, cy, cz = DEFAULT_PIVOT_MM

    # Pick exact anatomical bump centers ON the anterior neutral surface so every bump
    # sits cleanly on visible front/3-4/profile/high/low faces.
    anterior = X0[:, 2] > cz + 35.0

    def _nearest_anterior(target_xyz: Sequence[float]) -> np.ndarray:
        t = np.asarray(target_xyz, dtype=np.float64)
        ant_ids = np.flatnonzero(anterior)
        best = ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - t[None, :], axis=1)))]
        return X0[best]

    c_cheek = _nearest_anterior([cx + 42.0, cy - 8.0, cz + 78.0])
    c_nose = _nearest_anterior([cx + 0.0, cy + 16.0, cz + 98.0])
    c_brow = _nearest_anterior([cx - 26.0, cy + 42.0, cz + 80.0])
    c_lid = _nearest_anterior([cx + 28.0, cy + 12.0, cz + 84.0])

    bumps = [
        ("cheek", c_cheek, 2.3, 18.0),
        ("nose_bridge", c_nose, 1.9, 12.0),
        ("brow", c_brow, 1.6, 15.0),
        ("lower_lid", c_lid, 1.3, 10.0),
    ]

    h_gt = np.zeros(mesh.n_ref, dtype=np.float64)
    region_masks: Dict[str, np.ndarray] = {}
    for name, center, amp_mm, sigma_mm in bumps:
        d2 = np.sum((X0 - center[None, :]) ** 2, axis=1)
        g = np.exp(-0.5 * d2 / (sigma_mm * sigma_mm))
        h_gt += amp_mm * g
        region_masks[name] = d2 <= (1.6 * sigma_mm) ** 2

    X_gt = X0 + N0 * h_gt[:, None]

    # Define realistic eye globes safely seated ~2.5 mm behind the orbital surface
    # and opposing nostril rim pairs on the underside of the nose.
    eye_specs = []
    for side in (-1.0, 1.0):
        orb_surf = _nearest_anterior([cx + side * 30.0, cy + 25.0, cz + 82.0])
        globe_center = (float(orb_surf[0]), float(orb_surf[1]), float(orb_surf[2] - 18.5))
        lid_mask = (
            anterior
            & (np.hypot(X0[:, 0] - globe_center[0], X0[:, 1] - globe_center[1]) < 14.0)
        )
        eye_specs.append(
            EyeGlobeSpec(
                center_mm=globe_center,
                lid_vertex_ids=np.flatnonzero(lid_mask).astype(np.int32),
                min_clearance_mm=DEFAULT_EYE_CLEARANCE_MM,
            )
        )

    # Nostril rim pairs below nasal base
    nostril_pairs = []
    for side in (-1.0, 1.0):
        p_up = np.array([cx + side * 9.0, cy - 8.0, cz + 88.0])
        p_lo = np.array([cx + side * 9.0, cy - 16.0, cz + 86.0])
        ant_ids = np.flatnonzero(anterior)
        v_up = int(ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - p_up[None, :], axis=1)))])
        v_lo = int(ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - p_lo[None, :], axis=1)))])
        if v_up != v_lo:
            nostril_pairs.append([v_up, v_lo])

    barriers = AnatomicalBarriers(
        eye_globes=tuple(eye_specs),
        nostril_pairs=np.asarray(nostril_pairs, dtype=np.int32) if nostril_pairs else None,
    )
    return X_gt, region_masks, barriers


# ---------------------------------------------------------------------------
# 1. Deterministic 9-Camera Manifest & Portrait Lens Math Tests
# ---------------------------------------------------------------------------

def test_nine_camera_manifest_determinism_and_lens_physics(tmp_path: Path) -> None:
    m1 = build_capture_manifest("fair58", subject_description="58-year-old adult man", mode="measurement")
    m2 = build_capture_manifest("fair58", subject_description="58-year-old adult man", mode="measurement")
    assert m1["manifest_sha256"] == m2["manifest_sha256"]
    assert m1["counts"] == {
        "views": 9,
        "training_views": 7,
        "held_out_views": 2,
        "loft_frames": 18,
        "target_images": 18,
    }
    assert m1["held_out_view_names"] == ["shallow_left", "shallow_right"]
    assert len(m1["training_view_names"]) == 7

    # Exact Astra #5 pivot pitch at 2048^2: 1500 * 24 / (85 * 2048) = 0.20680147 mm/px
    expected_pitch_2k = DEFAULT_DIST_MM * PLENS_SENSOR_H_MM / (PLENS_FOCAL_MM * 2048.0)
    assert math.isclose(m1["lens"]["pivot_pitch_mm_per_px"], expected_pitch_2k, rel_tol=1e-12)
    assert abs(m1["lens"]["pivot_pitch_mm_per_px"] - 0.20680147) < 1e-6

    # Fast mode 1024^2 is exactly 2x pitch
    m_fast = build_capture_manifest("fair58", mode="fast")
    assert m_fast["resolution"] == [1024, 1024]
    assert math.isclose(m_fast["lens"]["pivot_pitch_mm_per_px"], 2.0 * expected_pitch_2k, rel_tol=1e-12)

    # Verify exact view angles match Astra #5 table
    angle_map = {v["name"]: (v["yaw_deg"], v["elevation_deg"], v["held_out"]) for v in m1["views"]}
    assert angle_map["front"] == (0.0, 0.0, False)
    assert angle_map["shallow_left"] == (30.0, 0.0, True)
    assert angle_map["shallow_right"] == (-30.0, 0.0, True)
    assert angle_map["three_quarter_left"] == (45.0, 0.0, False)
    assert angle_map["three_quarter_right"] == (-45.0, 0.0, False)
    assert angle_map["profile_left"] == (90.0, 0.0, False)
    assert angle_map["profile_right"] == (-90.0, 0.0, False)
    assert angle_map["high"] == (0.0, 25.0, False)
    assert angle_map["low_nostril"] == (0.0, -25.0, False)

    # Disk round-trip
    out_json = save_capture_manifest(m1, tmp_path / "manifest.json")
    loaded = load_capture_manifest(out_json)
    assert loaded["manifest_sha256"] == m1["manifest_sha256"]

    # Verify projection <-> pixel_rays exact inverse & analytic projection Jacobian across all 9 cameras
    cams = build_nine_cameras(mode="measurement")
    rng = np.random.default_rng(7)
    pts = np.asarray(DEFAULT_PIVOT_MM)[None, :] + rng.uniform(-60.0, 60.0, size=(12, 3))
    for cam in cams:
        px, depth = cam.project(pts)
        assert np.all(depth > cam.near_mm)
        rays = cam.pixel_rays(px)
        expected_dirs = pts - cam.eye_mm[None, :]
        expected_dirs /= np.linalg.norm(expected_dirs, axis=1, keepdims=True)
        np.testing.assert_allclose(rays, expected_dirs, atol=1e-11)

        # Finite-difference check on projection_jacobian
        J = cam.projection_jacobian(pts)
        eps = 1e-5
        for ax in range(3):
            dp = np.zeros(3)
            dp[ax] = eps
            p_plus, _ = cam.project(pts + dp)
            p_minus, _ = cam.project(pts - dp)
            fd = (p_plus - p_minus) / (2.0 * eps)
            np.testing.assert_allclose(J[:, :, ax], fd, atol=1e-6, rtol=1e-6)


# ---------------------------------------------------------------------------
# 2. Hash-Cached Target Adapter, Billing Safety & Paired Capture Flow Tests
# ---------------------------------------------------------------------------

def test_hash_cached_target_adapter_and_billing_safety(tmp_path: Path) -> None:
    render_root = tmp_path / "renders"
    manifest = build_capture_manifest("lurtz", subject_description="scarred orc warrior", species="orc", mode="fast")

    # Populate mock Loft beauty + bald-clay renders for all 9 views
    for idx, v in enumerate(manifest["views"]):
        for key in ("loft_beauty", "loft_clay"):
            p = render_root / v["files"][key]
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(_make_png_bytes(100 + idx * 10 + (0 if key == "loft_beauty" else 1)))

    # 2A. Counting backend verifies Front-first ordering, paired clay conditioning, and exact cache replay
    calls: List[TargetGenerationRequest] = []

    class CountingBackend:
        name = "mock_nano_banana"

        def generate(self, request: TargetGenerationRequest) -> bytes:
            calls.append(request)
            seed = int.from_bytes(hashlib.sha256(request.cache_key().encode()).digest()[:4], "little")
            return _make_png_bytes(seed)

    adapter = HashCachedTargetAdapter(tmp_path / "cache", CountingBackend())
    pairs_first = capture_paired_targets(manifest, render_root, adapter)
    assert len(pairs_first) == 9
    assert len(calls) == 18  # 9 beauty + 9 clay
    assert all(not p.beauty_receipt.cache_hit and not p.clay_receipt.cache_hit for p in pairs_first)

    # Front beauty must be generated first with 1 ref; non-front beauty must receive (view_render, front_target).
    assert calls[0].stage == "beauty_target" and calls[0].view_name == "front"
    assert len(calls[0].reference_paths) == 1
    front_target_path = pairs_first[0].beauty_receipt.image_path
    non_front_beauty_calls = [c for c in calls if c.stage == "beauty_target" and c.view_name != "front"]
    assert len(non_front_beauty_calls) == 8
    assert all(len(c.reference_paths) == 2 and c.reference_paths[1] == front_target_path for c in non_front_beauty_calls)

    # Every clay target must pair that view's beauty target + Loft clay frame.
    clay_calls = [c for c in calls if c.stage == "clay_target"]
    assert len(clay_calls) == 9
    assert all(len(c.reference_paths) == 2 for c in clay_calls)

    # Replay: zero new backend calls, 100% cache hits, identical byte digests.
    pairs_replay = capture_paired_targets(manifest, render_root, adapter)
    assert len(calls) == 18
    assert all(p.beauty_receipt.cache_hit and p.clay_receipt.cache_hit for p in pairs_replay)
    for a, b in zip(pairs_first, pairs_replay):
        assert a.beauty_receipt.output_sha256 == b.beauty_receipt.output_sha256
        assert a.clay_receipt.output_sha256 == b.clay_receipt.output_sha256

    # 2B. PreGeneratedDirBackend works seamlessly
    pregen_dir = tmp_path / "pregen"
    pregen_dir.mkdir()
    (pregen_dir / "front_photo.png").write_bytes(_make_png_bytes(501))
    (pregen_dir / "front_clay.png").write_bytes(_make_png_bytes(502))
    pre_adapter = HashCachedTargetAdapter(tmp_path / "cache_pre", PreGeneratedDirBackend(pregen_dir))
    ref_img = render_root / manifest["views"][0]["files"]["loft_beauty"]
    r_pre = pre_adapter.fetch_or_generate(
        TargetGenerationRequest(stage="beauty_target", view_name="front", reference_paths=(ref_img,), prompt="p")
    )
    assert not r_pre.cache_hit
    assert r_pre.image_path.read_bytes() == (pregen_dir / "front_photo.png").read_bytes()

    # 2C. Billing safety: uncertain transport error leaves pending lock until reconciled; explicit refusal cleans it up.
    class FailingBackend:
        name = "flaky"

        def __init__(self, mode: str) -> None:
            self.mode = mode

        def generate(self, request: TargetGenerationRequest) -> bytes:
            if self.mode == "refuse":
                raise RefusedGenerationError("HTTP 429")
            raise TargetAdapterError("connection reset after submit")

    req_fail = TargetGenerationRequest(stage="beauty_target", view_name="front", reference_paths=(ref_img,), prompt="fail_test")
    refuse_adapter = HashCachedTargetAdapter(tmp_path / "cache_bill", FailingBackend("refuse"))
    with pytest.raises(RefusedGenerationError):
        refuse_adapter.fetch_or_generate(req_fail)
    # Explicit refusal cleaned reservation, so retrying does NOT raise PendingBillingError
    with pytest.raises(RefusedGenerationError):
        refuse_adapter.fetch_or_generate(req_fail)

    uncertain_adapter = HashCachedTargetAdapter(tmp_path / "cache_bill", FailingBackend("uncertain"))
    with pytest.raises(TargetAdapterError):
        uncertain_adapter.fetch_or_generate(req_fail)
    # Second attempt MUST block with PendingBillingError until reconciled!
    with pytest.raises(PendingBillingError):
        uncertain_adapter.fetch_or_generate(req_fail)
    assert uncertain_adapter.clear_pending(req_fail.cache_key()) is True

    # 2D. CLI hook backend round-trip
    cli_script = tmp_path / "mock_gen.py"
    cli_script.write_text(
        "import sys, pathlib; from PIL import Image; "
        "Image.new('RGB', (16, 16), (128, 128, 128)).save(pathlib.Path(sys.argv[1]), format='PNG')\n",
        encoding="utf-8",
    )
    cli_backend = CliHookBackend(f"{sys.executable} {cli_script} {{out_path}}")
    cli_adapter = HashCachedTargetAdapter(tmp_path / "cache_cli", cli_backend)
    r_cli = cli_adapter.fetch_or_generate(
        TargetGenerationRequest(stage="clay_target", view_name="front", reference_paths=(ref_img,), prompt="cli_test")
    )
    assert r_cli.image_path.is_file() and not r_cli.cache_hit


# ---------------------------------------------------------------------------
# 3. Robust 2D Similarity Alignment & Strict Rejection Tests
# ---------------------------------------------------------------------------

def test_similarity_2d_alignment_and_strict_rejections() -> None:
    # Realistic 2048x2048 portrait anchor coordinates (canthi, alar base, ear roots)
    ref_anchors = {
        "left_medial_canthus": (1112.0, 892.0),
        "left_lateral_canthus": (1248.0, 896.0),
        "right_medial_canthus": (936.0, 894.0),
        "right_lateral_canthus": (798.0, 898.0),
        "left_alar_base": (1108.0, 1110.0),
        "right_alar_base": (940.0, 1112.0),
        "left_ear_root": (1462.0, 1020.0),
        "right_ear_root": (586.0, 1024.0),
    }
    true_sim = Similarity2D(scale=1.025, roll_rad=math.radians(2.4), tx=-14.5, ty=9.2)
    inv_sim = true_sim.inverse()

    # 3A. Clean similarity target (with small 0.25 px sensor noise) -> ACCEPTED
    rng = np.random.default_rng(42)
    clean_tgt = {}
    for k, xy in ref_anchors.items():
        p = inv_sim.apply(np.array([xy]))[0] + rng.normal(0.0, 0.22, size=2)
        clean_tgt[k] = (float(p[0]), float(p[1]))

    rep_ok = fit_similarity_2d(clean_tgt, ref_anchors, image_size=(2048, 2048))
    assert rep_ok.accepted, f"Expected acceptance, got {rep_ok.rejection_reasons}"
    assert rep_ok.transform is not None
    assert abs(rep_ok.transform.scale - true_sim.scale) < 2e-3
    assert abs(rep_ok.transform.roll_deg - true_sim.roll_deg) < 0.15
    assert rep_ok.p95_residual_px < 1.0
    assert rep_ok.median_residual_px < 0.6
    assert not rep_ok.chirality_flip_detected

    # Verify strict 4-DOF linearity (det = s^2 > 0, orthogonal columns, zero shear)
    A = rep_ok.transform.linear_matrix()
    assert abs(np.linalg.det(A) - rep_ok.transform.scale ** 2) < 1e-12
    assert abs(np.dot(A[:, 0], A[:, 1])) < 1e-12

    # 3B. Leave-region-out exclusion (exclude nose anchors while scoring nose)
    nose_moved_tgt = dict(clean_tgt)
    nose_moved_tgt["left_alar_base"] = (clean_tgt["left_alar_base"][0] + 6.0, clean_tgt["left_alar_base"][1])
    nose_moved_tgt["right_alar_base"] = (clean_tgt["right_alar_base"][0] - 6.0, clean_tgt["right_alar_base"][1])
    # Without exclusion, >2 px anchor residual MUST BE REJECTED
    rep_bad_nose = fit_similarity_2d(nose_moved_tgt, ref_anchors, image_size=(2048, 2048))
    assert not rep_bad_nose.accepted
    assert rep_bad_nose.p95_residual_px > 2.0
    assert any("anchor_p95_exceeded" in r for r in rep_bad_nose.rejection_reasons)
    # With nose anchors excluded (measuring nose edit honestly), stable canthi + ear roots PASS!
    rep_excl = fit_similarity_2d(
        nose_moved_tgt,
        ref_anchors,
        exclude_anchors=("left_alar_base", "right_alar_base"),
        image_size=(2048, 2048),
    )
    assert rep_excl.accepted
    assert rep_excl.per_anchor_residual_px["left_alar_base"] > 5.0  # measured honestly without warping it away!

    # 3C. Strict rejection of >2 px anchor residual on non-excluded stable anchors
    warped_tgt = {}
    for idx, (k, xy) in enumerate(ref_anchors.items()):
        # Non-rigid horizontal stretch of 4.5 px -> cannot be explained by 4-DOF similarity!
        dx = 4.5 if (idx % 2 == 0) else -4.5
        dy = 3.0 if (idx % 3 == 0) else -2.0
        warped_tgt[k] = (xy[0] + dx, xy[1] + dy)
    rep_warp = fit_similarity_2d(warped_tgt, ref_anchors, image_size=(2048, 2048))
    assert not rep_warp.accepted
    assert rep_warp.p95_residual_px > 2.0
    assert any("anchor_p95_exceeded" in r for r in rep_warp.rejection_reasons)

    # 3D. Strict rejection of left/right flip!
    flipped_tgt = {k: (2048.0 - xy[0], xy[1]) for k, xy in ref_anchors.items()}
    rep_flip = fit_similarity_2d(flipped_tgt, ref_anchors, image_size=(2048, 2048))
    assert not rep_flip.accepted
    assert rep_flip.chirality_flip_detected
    assert "left_right_flip" in rep_flip.rejection_reasons
    assert rep_flip.reflected_rms_px < 1e-6 and rep_flip.proper_rms_px > 50.0

    # 3E. Paired beauty vs clay alignment validation catches shifted clay target
    shifted_clay_tgt = {k: (xy[0] + 4.0, xy[1]) for k, xy in clean_tgt.items()}
    rep_clay_shifted = fit_similarity_2d(shifted_clay_tgt, ref_anchors, image_size=(2048, 2048))
    assert rep_clay_shifted.accepted  # individually rigid
    paired_ok, paired_reasons = validate_paired_alignment(rep_ok, rep_clay_shifted, ref_anchors, max_paired_disagreement_px=2.0)
    assert not paired_ok
    assert any("paired_beauty_clay_drift" in r for r in paired_reasons)

    # 3F. Image similarity warp preserves a synthetic circle center accurately
    img = np.zeros((64, 64), dtype=np.float32)
    yy, xx = np.mgrid[0:64, 0:64]
    cx0, cy0 = 28.5, 34.5
    img[((xx + 0.5 - cx0) ** 2 + (yy + 0.5 - cy0) ** 2) <= 25.0] = 1.0
    sim_small = Similarity2D(scale=1.0, roll_rad=0.0, tx=5.0, ty=-3.0)
    warped = sim_small.warp_image(img)
    wy, wx = np.nonzero(warped > 0.5)
    assert abs(float(np.mean(wx + 0.5)) - (cx0 + 5.0)) < 0.2
    assert abs(float(np.mean(wy + 0.5)) - (cy0 - 3.0)) < 0.2

    # 3G. Multi-view 3D anchor triangulation enforces >= 15 deg parallax
    cams = {c.name: c for c in build_nine_cameras(mode="measurement")}
    pt3d = np.array([25.0, 290.0, 130.0])
    obs_good = {v: cams[v].project(pt3d[None, :])[0][0] for v in ("front", "three_quarter_left", "high")}
    tri_ok = triangulate_anchor_3d(obs_good, cams)
    assert tri_ok.verified and tri_ok.position_mm is not None
    assert float(np.linalg.norm(tri_ok.position_mm - pt3d)) < 1e-6
    assert tri_ok.max_ray_separation_deg > 25.0

    # Single view MUST be rejected as unverified
    tri_one = triangulate_anchor_3d({"front": obs_good["front"]}, cams)
    assert not tri_one.verified


# ---------------------------------------------------------------------------
# 4. Subdivision, Analytic Adjoint & Binary Budget Tests
# ---------------------------------------------------------------------------

def test_catmull_clark_partition_of_unity_and_exact_adjoint() -> None:
    cage_v, quads = build_synthetic_head_quad_cage(n_lon=14, n_lat=10)
    S, child_quads, child_tris = build_catmull_clark_matrix(quads, len(cage_v))
    # Partition of unity: every subdivided vertex is an affine combination summing to 1.0
    np.testing.assert_allclose(np.asarray(S.sum(axis=1)).ravel(), 1.0, atol=1e-12)
    assert len(child_quads) == 4 * len(quads)
    assert len(child_tris) == 8 * len(quads)

    # Exact adjoint test <J dz, u> == <dz, J^T u> across ALL terms (clay, grad, MVS, silhouette, landmarks, reg, barriers)
    mesh = SubdivisionMesh.from_quad_cage(cage_v, quads)
    X_gt, _, barriers = build_perturbed_ground_truth_head(mesh)
    cams = [c.resized(64, 64) for c in build_nine_cameras(mode="fast") if not c.held_out][:3]
    rig = make_studio_rig(DEFAULT_PIVOT_MM, rig_id=0)

    obs_list = []
    for cam in cams:
        rv_gt = rasterize_clay_view(X_gt, mesh.refined_triangles, cam, rig)
        lms = {10: (float(rv_gt.projected_xy[10, 0]), float(rv_gt.projected_xy[10, 1]), 1.0)}
        obs_list.append(ClayViewObservation(camera=cam, target_clay=rv_gt.image, target_mask=rv_gt.mask, landmarks_2d=lms))

    tfs = [_precompute_target_fields(o) for o in obs_list]
    lps = [ClayLightParams() for _ in obs_list]
    X_cur, _, X_sub, N_sub = mesh.evaluate()
    rng = np.random.default_rng(123)

    for mode, act_ids in (
        ("cage", None),
        ("height", None),
        ("local", np.arange(20, dtype=np.int32)),
    ):
        prob = ClayLinearizedProblem(
            mesh, X_cur, obs_list, tfs, rig, lps, SolverWeights(), barriers,
            mode=mode, X_sub=X_sub, N_sub=N_sub, local_active_ids=act_ids,
        )
        dz = rng.normal(0.0, 1.0, size=prob.n_vars)
        Jdz = prob.apply_J(dz)
        u = rng.normal(0.0, 1.0, size=len(Jdz))
        JTu = prob.apply_JT(u)
        lhs = float(np.dot(Jdz, u))
        rhs = float(np.dot(dz, JTu))
        rel_err = abs(lhs - rhs) / max(abs(lhs), abs(rhs), 1e-12)
        assert rel_err < 1e-10, f"Adjoint mismatch in mode={mode}: lhs={lhs}, rhs={rhs}, rel={rel_err}"


def test_binary_shipping_budgets_and_full_gnm_capacity() -> None:
    """Verify exact Astra #5 budgets at Loft's full 17,821-cage / 70,956-refined / 2,048-sparse scale."""
    rng = np.random.default_rng(99)
    n_cage = 17_821
    n_ref = 70_956
    n_sparse = MAX_SPARSE_LOCAL_COUNT  # 2,048

    d_cage = rng.uniform(-3.0, 3.0, size=(n_cage, 3))
    h_ref = rng.uniform(-2.4, 2.4, size=(n_ref,))
    sparse_ids = np.sort(rng.choice(n_ref, size=n_sparse, replace=False)).astype(np.int32)
    sparse_deltas = rng.uniform(-4.5, 4.5, size=(n_sparse, 3))
    sparse_flags = rng.integers(0, 4, size=(n_sparse,), dtype=np.uint8)
    # Include legacy 480-float expression+pose controls (1,920 B) inside cage section
    controls = np.zeros(480, dtype="<f4").tobytes()

    blob, stats = encode_photoskin_geometry(
        d_cage,
        h_ref,
        sparse_ids,
        sparse_deltas,
        sparse_flags=sparse_flags,
        subject_id=0,
        controls_bytes=controls,
        height_step_mm=0.02,
        allow_adaptive_height_step=False,
        local_step_mm=0.001,
    )
    # Exact Astra #5 shipping section budgets!
    assert stats.header_padded_bytes <= BUDGET_HEADER_BYTES
    assert stats.cage_padded_bytes <= BUDGET_CAGE_BYTES
    assert stats.heights_padded_bytes == BUDGET_HEIGHTS_BYTES  # 70,956 aligned to 16 = 70,960 B exact!
    assert stats.sparse_padded_bytes == BUDGET_SPARSE_XYZ_BYTES  # 2,048 * 8 = 16,384 B exact!
    assert len(blob) == stats.total_bytes

    dec = decode_photoskin_geometry(blob)
    assert dec.stats == stats
    np.testing.assert_array_equal(dec.sparse_vertex_ids, sparse_ids)
    np.testing.assert_array_equal(dec.sparse_flags, sparse_flags)
    # Quantization error bounds: cage <= 0.5*scale, height <= 0.01 mm, local XYZ <= 0.0005 mm
    assert float(np.max(np.abs(dec.h_mm - h_ref))) <= 0.0101
    assert float(np.max(np.abs(dec.sparse_deltas_mm - sparse_deltas))) <= 0.00051

    # Tampering with payload bytes MUST fail checksum verification
    tampered = bytearray(blob)
    tampered[-10] ^= 0xFF
    with pytest.raises(ContainerValidationError):
        decode_photoskin_geometry(bytes(tampered))

    # Overrunning 2,048 sparse records MUST raise BudgetExceededError
    with pytest.raises(BudgetExceededError):
        pack_sparse_local_xyz(np.arange(MAX_SPARSE_LOCAL_COUNT + 1), np.zeros((MAX_SPARSE_LOCAL_COUNT + 1, 3)))

    # Saturating signed 15-bit local delta (> 16.383 mm at 0.001 mm step) MUST raise QuantizationSaturationError
    with pytest.raises(QuantizationSaturationError):
        pack_sparse_local_xyz(np.array([0]), np.array([[20.0, 0.0, 0.0]]), step_mm=0.001)

    # Round-trip edge values of signed 15-bit packing
    edge_ids = np.array([0, 70_955, 131_071], dtype=np.int32)
    edge_d = np.array([[-16.384, 16.383, 0.0], [0.001, -0.001, 12.345], [5.0, -5.0, 0.002]])
    raw_s = pack_sparse_local_xyz(edge_ids, edge_d, flags=np.array([0, 2, 3]), step_mm=0.001)
    u_ids, u_d, u_fl = unpack_sparse_local_xyz(raw_s, 3, step_mm=0.001)
    np.testing.assert_array_equal(u_ids, edge_ids)
    np.testing.assert_allclose(u_d, edge_d, atol=1e-9)
    np.testing.assert_array_equal(u_fl, np.array([0, 2, 3], dtype=np.uint8))


# ---------------------------------------------------------------------------
# 5. PROVE THE RULER: Synthetic Ground-Truth Multi-View Shape-from-Clay Recovery
# ---------------------------------------------------------------------------

def test_synthetic_ground_truth_shape_from_clay_recovery_sub_half_mm() -> None:
    """Prove the ruler (Astra #5 §5.1):
    Perturb a synthetic head mesh by known 1.3 - 2.3 mm anatomical bumps
    (cheek, nose bridge, brow, lower lid), render 9-camera Lambertian clay targets,
    run `photoskin_clay_fit.py` holding out ±30 deg views, round-trip through the
    binary container, and assert area-weighted p95 3D recovery error < 0.5 mm
    with ZERO flipped triangles and >= 0.14 mm eye clearance!
    """
    cage_v, quads = build_synthetic_head_quad_cage(n_lon=24, n_lat=16)
    mesh = SubdivisionMesh.from_quad_cage(cage_v, quads)
    X_gt, region_masks, barriers = build_perturbed_ground_truth_head(mesh)

    # Confirm initial perturbation is genuinely >= 1.0 - 2.3 mm!
    init_err = compute_area_weighted_3d_error(
        mesh.refined_rest, X_gt, mesh.refined_triangles, region_masks=region_masks
    )
    assert init_err["global"]["max_mm"] >= 2.2
    assert init_err["regions"]["cheek"]["p95_mm"] >= 1.8
    assert init_err["regions"]["nose_bridge"]["p95_mm"] >= 1.3
    assert init_err["regions"]["brow"]["p95_mm"] >= 1.1
    assert init_err["regions"]["lower_lid"]["p95_mm"] >= 0.9

    # Render synthetic 9-camera multi-view Lambertian clay targets under Loft's HEYKEL rig
    # at 256x256 (measurement rig scaled cleanly for fast deterministic unit verification).
    cams_9 = [c.resized(256, 256) for c in build_nine_cameras(mode="fast")]
    rig = make_studio_rig(DEFAULT_PIVOT_MM, rig_id=0)

    # Choose only 8 sparse rigid anchor landmarks (far from bump centers so bumps
    # MUST be recovered from multi-view clay shading + silhouettes!).
    X0 = mesh.refined_rest
    cx, cy, cz = DEFAULT_PIVOT_MM
    perturbed_any = np.zeros(mesh.n_ref, dtype=bool)
    for m in region_masks.values():
        perturbed_any |= m
    stable_pool = np.flatnonzero((X0[:, 2] > cz + 25.0) & (~perturbed_any))
    anchor_targets = [
        [cx - 58.0, cy + 10.0, cz + 45.0],
        [cx + 58.0, cy + 10.0, cz + 45.0],
        [cx + 0.0, cy - 62.0, cz + 62.0],
        [cx + 0.0, cy + 72.0, cz + 50.0],
        [cx - 32.0, cy - 35.0, cz + 72.0],
        [cx + 32.0, cy - 35.0, cz + 72.0],
    ]
    anchor_vids = sorted(
        {
            int(stable_pool[int(np.argmin(np.linalg.norm(X0[stable_pool] - np.array(t)[None, :], axis=1)))])
            for t in anchor_targets
        }
    )

    observations: List[ClayViewObservation] = []
    held_out_init_rms: Dict[str, float] = {}
    for cam in cams_9:
        rv_gt = rasterize_clay_view(
            X_gt, mesh.refined_triangles, cam, rig, edge_faces=mesh.edge_faces, edges=mesh.refined_edges
        )
        lms: Dict[int, Tuple[float, float, float]] = {}
        if not cam.held_out:
            for vid in anchor_vids:
                px_v = rv_gt.projected_xy[vid]
                ix, iy = int(round(px_v[0] - 0.5)), int(round(px_v[1] - 0.5))
                if 0 <= ix < cam.width and 0 <= iy < cam.height:
                    if np.isfinite(rv_gt.depth[iy, ix]) and rv_gt.projected_z[vid] <= rv_gt.depth[iy, ix] + 4.0:
                        lms[vid] = (float(px_v[0]), float(px_v[1]), 0.8)
        else:
            # Record baseline held-out ±30° clay error before fitting
            rv_0 = rasterize_clay_view(
                X0, mesh.refined_triangles, cam, rig, edge_faces=mesh.edge_faces, edges=mesh.refined_edges
            )
            valid_0 = rv_0.mask & rv_gt.mask
            held_out_init_rms[cam.name] = float(
                np.sqrt(np.mean((rv_0.image[valid_0] - rv_gt.image[valid_0]) ** 2))
            )

        observations.append(
            ClayViewObservation(
                camera=cam,
                target_clay=rv_gt.image,
                target_mask=rv_gt.mask,
                landmarks_2d=lms,
            )
        )

    cfg = ClayFitConfig(
        pyramid_sizes=(128, 256, 256),
        fit_nuisance_lighting=False,
        max_sparse_local=256,
    )
    result = fit_shape_from_clay(mesh, observations, rig, barriers=barriers, config=cfg)

    # Evaluate area-weighted 3D recovery error on the DECODED shipping geometry!
    final_err = compute_area_weighted_3d_error(
        result.decoded_vertices_mm, X_gt, mesh.refined_triangles, region_masks=region_masks
    )
    global_p95 = final_err["global"]["p95_mm"]
    print(
        f"\n[PhotoSkin++ Synthetic Ruler] global area-weighted p95 = {global_p95:.4f} mm "
        f"(init max={init_err['global']['max_mm']:.3f} mm), "
        + ", ".join(f"{k}={v['p95_mm']:.4f}mm" for k, v in final_err["regions"].items())
        + f", flipped={result.flipped_triangles}, eye_clr={result.min_eye_clearance_mm:.3f}mm"
    )

    assert global_p95 < 0.5, f"Global area-weighted p95 {global_p95:.4f} mm >= 0.5 mm"
    for rname, rstats in final_err["regions"].items():
        assert rstats["p95_mm"] < 0.5, f"Region {rname} p95 {rstats['p95_mm']:.4f} mm >= 0.5 mm"

    # Zero flipped triangles, eye clearance >= 0.14 mm, nostril preserved, budgets respected!
    assert result.flipped_triangles == 0
    assert result.min_eye_clearance_mm >= DEFAULT_EYE_CLEARANCE_MM
    assert result.min_nostril_opening_mm > 1.5
    result.section_stats.assert_within_budget()

    # Sealed held-out ±30° views must also show large photometric improvement!
    assert len(result.held_out_metrics) == 2
    for hm in result.held_out_metrics:
        vname = hm["view_name"]
        assert hm["clay_rms"] < 0.35 * held_out_init_rms[vname], (
            f"Held-out {vname} clay_rms {hm['clay_rms']:.5f} did not improve vs init {held_out_init_rms[vname]:.5f}"
        )


# ---------------------------------------------------------------------------
# 6. Physical Barrier Enforcement & Non-Human Creature Generality Tests
# ---------------------------------------------------------------------------

def test_eye_clearance_and_nostril_barriers_hold_under_adversarial_pull() -> None:
    """Pull lid vertices straight into an eye globe and opposing nostrils together;
    verify hard barriers guarantee >= 0.14 mm eye clearance, open nostrils, and 0 flips.
    """
    cage_v, quads = build_synthetic_head_quad_cage(n_lon=16, n_lat=12)
    mesh = SubdivisionMesh.from_quad_cage(cage_v, quads)
    X0 = mesh.refined_rest
    cx, cy, cz = DEFAULT_PIVOT_MM
    anterior = X0[:, 2] > cz + 35.0
    ant_ids = np.flatnonzero(anterior)

    # Place an eye globe tightly behind the left orbit with only ~0.45 mm initial clearance
    orb_id = int(ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - np.array([cx + 28.0, cy + 20.0, cz + 84.0]), axis=1)))])
    p_orb = X0[orb_id]
    # Front surface of globe at r2=0 is max(14.600, 8.980 + 7.242) = 16.222 mm ahead of center
    front_apex = 8.980 + 7.242
    globe_center = (float(p_orb[0]), float(p_orb[1]), float(p_orb[2] - front_apex - 0.45))
    lid_ids = ant_ids[np.hypot(X0[ant_ids, 0] - globe_center[0], X0[ant_ids, 1] - globe_center[1]) < 12.0]
    eye_spec = EyeGlobeSpec(center_mm=globe_center, lid_vertex_ids=lid_ids.astype(np.int32), min_clearance_mm=0.14)

    # Nostril pair
    v_n1 = int(ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - np.array([cx + 8.0, cy - 8.0, cz + 88.0]), axis=1)))])
    v_n2 = int(ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - np.array([cx + 8.0, cy - 16.0, cz + 86.0]), axis=1)))])
    barriers = AnatomicalBarriers(
        eye_globes=(eye_spec,),
        nostril_pairs=np.array([[v_n1, v_n2]], dtype=np.int32),
    )

    # Confirm initial mesh satisfies constraints
    init_clr, _ = compute_eye_clearances(X0, (eye_spec,))
    assert init_clr >= 0.30

    # Adversarial target: push the eyelid 4 mm INWARD straight through the eye globe!
    X_adv = X0.copy()
    d2_orb = np.sum((X0 - p_orb[None, :]) ** 2, axis=1)
    X_adv[:, 2] -= 4.0 * np.exp(-0.5 * d2_orb / (14.0 ** 2))
    # Also pinch nostril pair together by 60%
    mid_n = 0.5 * (X0[v_n1] + X0[v_n2])
    X_adv[v_n1] = mid_n + 0.2 * (X0[v_n1] - mid_n)
    X_adv[v_n2] = mid_n + 0.2 * (X0[v_n2] - mid_n)

    cams = [c.resized(128, 128) for c in build_nine_cameras(mode="fast") if not c.held_out]
    rig = make_studio_rig(DEFAULT_PIVOT_MM, rig_id=0)
    obs = []
    for cam in cams:
        rv = rasterize_clay_view(X_adv, mesh.refined_triangles, cam, rig)
        lms = {orb_id: (float(rv.projected_xy[orb_id, 0]), float(rv.projected_xy[orb_id, 1]), 0.5)}
        obs.append(ClayViewObservation(camera=cam, target_clay=rv.image, target_mask=rv.mask, landmarks_2d=lms))

    res = fit_shape_from_clay(
        mesh,
        obs,
        rig,
        barriers=barriers,
        config=ClayFitConfig(pyramid_sizes=(96, 128, 128), max_outer_iters_per_stage=8, max_sparse_local=64),
    )
    assert res.flipped_triangles == 0
    assert res.min_eye_clearance_mm >= DEFAULT_EYE_CLEARANCE_MM - 1e-6
    _, min_nos_margin, _, _ = compute_nostril_openings(res.decoded_vertices_mm, mesh.refined_rest, barriers)
    assert min_nos_margin >= -1e-6


def test_general_creature_triangle_mesh_without_human_assumptions() -> None:
    """Verify full generality on a non-human snouted creature triangle mesh (`S = I`)
    with custom pivot, custom camera distance, and arbitrary creature anchor names.
    """
    creature_pivot = (0.0, 120.0, 40.0)
    creature_dist = 950.0
    # Build a snouted creature bust triangle mesh directly (no quad cage, S = I)
    n_lon, n_lat = 28, 20
    phis = np.linspace(-0.42 * math.pi, 0.42 * math.pi, n_lat)
    thetas = np.linspace(-math.pi, math.pi, n_lon, endpoint=False)
    verts = []
    for phi in phis:
        cp, sp = math.cos(phi), math.sin(phi)
        for theta in thetas:
            sx, sy, sz = cp * math.sin(theta), sp, cp * math.cos(theta)
            x = creature_pivot[0] + 62.0 * sx
            y = creature_pivot[1] + 58.0 * sy
            # Elongated creature snout along +Z
            snout = 45.0 * math.exp(-0.5 * (sx / 0.45) ** 2 - 0.5 * ((sy + 0.1) / 0.35) ** 2) if sz > 0.2 else 0.0
            z = creature_pivot[2] + 65.0 * sz + snout
            verts.append([x, y, z])
    V0 = np.asarray(verts, dtype=np.float64)
    tris = []
    for j in range(n_lat - 1):
        for i in range(n_lon):
            inxt = (i + 1) % n_lon
            v00, v10 = j * n_lon + i, j * n_lon + inxt
            v11, v01 = (j + 1) * n_lon + inxt, (j + 1) * n_lon + i
            tris.append([v00, v10, v11])
            tris.append([v00, v11, v01])
    T = np.asarray(tris, dtype=np.int32)

    mesh = SubdivisionMesh.from_triangle_mesh(V0, T)
    assert mesh.n_cage == mesh.n_ref == len(V0)

    # Known 2.0 mm snout crest bump + 1.5 mm horn-brow ridge bump
    N0 = compute_vertex_normals(V0, T)
    ant = V0[:, 2] > creature_pivot[2] + 40.0
    ant_ids = np.flatnonzero(ant)
    c_snout = V0[ant_ids[int(np.argmin(np.linalg.norm(V0[ant_ids] - np.array([0.0, 120.0, 145.0]), axis=1)))]]
    c_horn = V0[ant_ids[int(np.argmin(np.linalg.norm(V0[ant_ids] - np.array([28.0, 148.0, 95.0]), axis=1)))]]
    h_gt = (
        2.0 * np.exp(-0.5 * np.sum((V0 - c_snout[None, :]) ** 2, axis=1) / (15.0 ** 2))
        + 1.5 * np.exp(-0.5 * np.sum((V0 - c_horn[None, :]) ** 2, axis=1) / (13.0 ** 2))
    )
    V_gt = V0 + N0 * h_gt[:, None]

    # Custom creature capture manifest + cameras
    manifest = build_capture_manifest(
        "drake_alpha",
        subject_description="scaled reptilian drake head",
        species="creature_reptile",
        size=(192, 192),
        pivot_mm=creature_pivot,
        dist_mm=creature_dist,
    )
    assert manifest["species"] == "creature_reptile"
    cams = build_nine_cameras(size=(192, 192), pivot_mm=creature_pivot, dist_mm=creature_dist)
    rig = make_studio_rig(head_center_mm=creature_pivot, rig_id=0)

    # Test arbitrary creature anchor names in 2D similarity alignment
    creature_anchors = {
        "snout_tip": (96.0, 102.0),
        "left_horn_base": (122.0, 62.0),
        "right_horn_base": (70.0, 62.0),
        "left_jaw_hinge": (138.0, 124.0),
        "right_jaw_hinge": (54.0, 124.0),
    }
    sim = Similarity2D(scale=1.01, roll_rad=math.radians(-1.5), tx=2.0, ty=-1.5)
    rep = fit_similarity_2d(
        {k: tuple(sim.inverse().apply(np.array([v]))[0]) for k, v in creature_anchors.items()},
        creature_anchors,
        image_size=(192, 192),
    )
    assert rep.accepted

    obs = []
    for cam in cams:
        rv_gt = rasterize_clay_view(V_gt, T, cam, rig)
        obs.append(ClayViewObservation(camera=cam, target_clay=rv_gt.image, target_mask=rv_gt.mask))

    res = fit_shape_from_clay(
        mesh,
        obs,
        rig,
        config=ClayFitConfig(pyramid_sizes=(96, 192, 192), max_sparse_local=128),
    )
    err = compute_area_weighted_3d_error(res.decoded_vertices_mm, V_gt, T)
    print(f"\n[PhotoSkin++ Creature Ruler] global area-weighted p95 = {err['global']['p95_mm']:.4f} mm, flipped={res.flipped_triangles}")
    assert err["global"]["p95_mm"] < 0.5, f"Creature p95 {err['global']['p95_mm']:.4f} mm >= 0.5 mm"
    assert res.flipped_triangles == 0
    res.section_stats.assert_within_budget()


def test_gemini_backend_mock_api_and_cli_entry_points(tmp_path: Path) -> None:
    """Verify Gemini REST payload parsing, refusal/error classification, and both CLIs."""
    import base64

    ref_img = tmp_path / "ref.png"
    ref_img.write_bytes(_make_png_bytes(700))
    out_png = _make_png_bytes(701)

    def ok_opener(req, timeout_s):
        body = json.loads(req.data.decode("utf-8"))
        assert body["generationConfig"]["imageConfig"]["aspectRatio"] == "1:1"
        resp = {
            "candidates": [
                {"content": {"parts": [{"inlineData": {"mimeType": "image/png", "data": base64.b64encode(out_png).decode()}}]}}
            ]
        }
        return 200, json.dumps(resp).encode("utf-8")

    backend_ok = GeminiNanoBananaBackend(api_key="test-key", opener=ok_opener)
    req = TargetGenerationRequest(stage="beauty_target", view_name="front", reference_paths=(ref_img,), prompt="portrait")
    assert backend_ok.generate(req) == out_png

    backend_429 = GeminiNanoBananaBackend(api_key="test-key", opener=lambda r, t: (429, b"{}"))
    with pytest.raises(RefusedGenerationError):
        backend_429.generate(req)

    backend_500 = GeminiNanoBananaBackend(api_key="test-key", opener=lambda r, t: (500, b"{}"))
    with pytest.raises(TargetAdapterError):
        backend_500.generate(req)

    # CLI smoke tests: capture manifest, capture align, and clay inspect
    man_path = tmp_path / "cli_manifest.json"
    assert capture_cli_main(["manifest", "--hero-id", "test_hero", "--out", str(man_path)]) == 0
    assert load_capture_manifest(man_path)["hero_id"] == "test_hero"

    anchors = {"a": [100.0, 100.0], "b": [200.0, 100.0], "c": [150.0, 200.0], "d": [120.0, 180.0]}
    ref_p = tmp_path / "ref_a.json"
    tgt_p = tmp_path / "tgt_a.json"
    ref_p.write_text(json.dumps(anchors), encoding="utf-8")
    tgt_p.write_text(json.dumps(anchors), encoding="utf-8")
    assert capture_cli_main(["align", "--target-anchors", str(tgt_p), "--ref-anchors", str(ref_p)]) == 0

    blob, _ = encode_photoskin_geometry(np.zeros((16, 3)), np.zeros(16), np.empty(0, dtype=np.int32), np.empty((0, 3)))
    bin_p = tmp_path / "geom.bin"
    bin_p.write_bytes(blob)
    assert clay_cli_main(["inspect", str(bin_p)]) == 0


def test_bounded_nuisance_lighting_recovery() -> None:
    """Verify bounded per-view exposure & 3-lamp nuisance estimation recovers light shifts cleanly."""
    cage_v, quads = build_synthetic_head_quad_cage(n_lon=16, n_lat=12)
    mesh = SubdivisionMesh.from_quad_cage(cage_v, quads)
    cam = build_nine_cameras(size=(128, 128))[0]
    rig = make_studio_rig(DEFAULT_PIVOT_MM, rig_id=0)

    shifted_lp = ClayLightParams(
        exposure=1.10,
        lamp_gains=np.array([1.05, 0.96, 1.0], dtype=np.float64),
        lamp_az_offset_deg=np.array([3.5, 0.0, 0.0], dtype=np.float64),
        lamp_el_offset_deg=np.array([-2.0, 0.0, 0.0], dtype=np.float64),
    )
    rv_tgt = rasterize_clay_view(mesh.refined_rest, mesh.refined_triangles, cam, rig, light_params=shifted_lp)
    rv_cur = rasterize_clay_view(mesh.refined_rest, mesh.refined_triangles, cam, rig, light_params=ClayLightParams())
    obs = ClayViewObservation(camera=cam, target_clay=rv_tgt.image, target_mask=rv_tgt.mask)
    tf = _precompute_target_fields(obs)

    fitted = fit_bounded_view_lighting(rv_cur, obs, tf, rig, ClayLightParams())
    rv_fit = rasterize_clay_view(mesh.refined_rest, mesh.refined_triangles, cam, rig, light_params=fitted)
    valid = tf["eroded"] & rv_cur.mask
    rms_before = float(np.sqrt(np.mean((rv_cur.image[valid] - rv_tgt.image[valid]) ** 2)))
    rms_after = float(np.sqrt(np.mean((rv_fit.image[valid] - rv_tgt.image[valid]) ** 2)))
    assert rms_after < 0.15 * rms_before
    assert 0.82 <= fitted.exposure <= 1.22
    assert abs(fitted.lamp_az_offset_deg[0] - 3.5) < 1.5


# ---------------------------------------------------------------------------
# 7. Astra Blockers 1 & 2: Scene Camera Mapping, Light Anchor & Identity Test
# ---------------------------------------------------------------------------

def test_head_hero_and_lurtz_declared_camera_mappings() -> None:
    """Verify Astra Blocker 1: all 9 cameras map to 9 distinct valid declared parameter tuples."""
    # Human head_hero_v2: exact angle={0:0, 25:4, -25:5}, zero elevation_deg, aligned (0, 268, 66) light anchor.
    m_human = build_capture_manifest("s0", subject_index=0, age=58.0, mode="fast")
    assert m_human["lens"]["pivot_mm"] == [0.0, 278.0, 68.0]
    assert m_human["lens"]["light_anchor_mm"] == [0.0, 268.0, 66.0]
    assert DEFAULT_LIGHT_ANCHOR_MM == (0.0, 268.0, 66.0)

    # Confirm studio rig default anchor matches scenes/head_hero_v2/pass_head.wgsl HH2_AIM.
    rig_default = make_studio_rig()
    inferred_anchor = rig_default.lights[0].center_mm - rig_default.lights[0].dist_mm * rig_default.lights[0].direction
    np.testing.assert_allclose(inferred_anchor, np.array([0.0, 268.0, 66.0]), atol=1e-9)

    for pass_kind in ("beauty", "clay"):
        jobs = [j for j in m_human["jobs"] if j["pass"] == pass_kind]
        assert len(jobs) == 9
        seen_tuples = set()
        for j in jobs:
            kv = dict(item.split("=", 1) for item in j["set"])
            assert "elevation_deg" not in kv
            assert set(kv).issubset(HEAD_HERO_DECLARED_PARAMS)
            v = m_human["views"][j["view_id"]]
            assert int(kv["angle"]) == HEAD_HERO_ELEVATION_TO_ANGLE[v["elevation_deg"]]
            assert float(kv["yaw_offset"]) == v["yaw_deg"]
            seen_tuples.add((int(kv["angle"]), float(kv["yaw_offset"]), int(kv["clay"])))
        assert len(seen_tuples) == 9

    # Lurtz lurtz_hero: declared {clay, closeup, light_mode, pitch, snarl, yaw}, 1260 mm dist, yaw-dependent pivot.
    m_lurtz = build_capture_manifest(
        "lurtz_s0",
        scene="scenes/lurtz_hero/main.loft",
        species="orc",
        snarl=0.74,
        light_mode=0,
        mode="fast",
    )
    assert m_lurtz["lens"]["dist_mm"] == LURTZ_DIST_MM == 1260.0
    for v in m_lurtz["views"]:
        assert LURTZ_PITCH_MIN_DEG <= v["elevation_deg"] <= LURTZ_PITCH_MAX_DEG
        assert math.isclose(v["dist_mm"], 1260.0, rel_tol=1e-12)
        np.testing.assert_allclose(v["target_mm"], list(lurtz_pivot_mm(v["yaw_deg"])), atol=1e-9)
    # Check smoothstep endpoints from ur_camera: yaw=0 -> z=60, yaw=90 -> z=20.
    assert math.isclose(lurtz_pivot_mm(0.0)[2], 60.0, abs_tol=1e-9)
    assert math.isclose(lurtz_pivot_mm(90.0)[2], 20.0, abs_tol=1e-9)
    assert math.isclose(lurtz_pivot_mm(-45.0)[2], 40.0, abs_tol=1e-9)
    cam_l90 = build_lurtz_camera("profile", 5, 90.0, 25.0, width=1024, height=1024)
    assert cam_l90.elevation_deg == 18.0
    assert cam_l90.dist_mm == 1260.0
    np.testing.assert_allclose(cam_l90.target_mm, [0.0, 264.0, 20.0], atol=1e-9)

    for pass_kind in ("beauty", "clay"):
        jobs = [j for j in m_lurtz["jobs"] if j["pass"] == pass_kind]
        assert len(jobs) == 9
        seen_tuples = set()
        for j in jobs:
            kv = dict(item.split("=", 1) for item in j["set"])
            assert set(kv) == LURTZ_DECLARED_PARAMS
            assert LURTZ_PITCH_MIN_DEG <= float(kv["pitch"]) <= LURTZ_PITCH_MAX_DEG
            seen_tuples.add((float(kv["yaw"]), float(kv["pitch"]), int(kv["clay"])))
        assert len(seen_tuples) == 9


def test_identity_reconstruction_aligned_anchor_and_clay_model() -> None:
    """Astra Blocker 2 identity self-test:
    Feed clean synthetic Loft clay rendered with the aligned `(0, 268, 66)` light anchor
    and `hh2_matte` key-only area softbox model through `photoskin_clay_fit.py` and verify
    it recovers near-zero displacement (`p95 < 0.05 mm`) with zero false brow/nose/orbital bumps.
    """
    cage_v, quads = build_synthetic_head_quad_cage(n_lon=20, n_lat=14, pivot_mm=DEFAULT_PIVOT_MM)
    mesh = SubdivisionMesh.from_quad_cage(cage_v, quads)
    X0 = mesh.refined_rest
    cx, cy, cz = DEFAULT_PIVOT_MM

    # Aligned Loft light anchor `(0, 268, 66)` mm and `hh2_matte` clay model.
    rig = make_studio_rig(head_center_mm=DEFAULT_LIGHT_ANCHOR_MM, rig_id=0)
    lp_matte = ClayLightParams(key_only=True, use_area_key=True, albedo=0.50)

    # Verify analytic dI/dn for two-zone area softbox matches central finite differences.
    pts_chk = np.array([[cx, cy, cz + 85.0], [cx + 40.0, cy + 20.0, cz + 72.0], [cx - 50.0, cy, cz + 30.0]])
    n_chk = np.array([[0.0, 0.0, 1.0], [0.5, 0.25, 0.83], [-0.85, 0.1, 0.52]])
    n_chk /= np.linalg.norm(n_chk, axis=1, keepdims=True)
    _, grad_an, _ = shade_clay_luminance(n_chk, rig, lp_matte, positions=pts_chk)
    eps = 1e-6
    for ax in range(3):
        dn = np.zeros_like(n_chk)
        dn[:, ax] = eps
        lp_p, _, _ = shade_clay_luminance(n_chk + dn, rig, lp_matte, positions=pts_chk)
        lp_m, _, _ = shade_clay_luminance(n_chk - dn, rig, lp_matte, positions=pts_chk)
        np.testing.assert_allclose(grad_an[:, ax], (lp_p - lp_m) / (2.0 * eps), atol=1e-5, rtol=1e-4)

    # Eye globes seated safely behind orbital surfaces.
    anterior = X0[:, 2] > cz + 35.0
    ant_ids = np.flatnonzero(anterior)
    eye_specs = []
    for side in (-1.0, 1.0):
        orb_surf = X0[ant_ids[int(np.argmin(np.linalg.norm(X0[ant_ids] - np.array([cx + side * 30.0, cy + 25.0, cz + 82.0]), axis=1)))]]
        gc = (float(orb_surf[0]), float(orb_surf[1]), float(orb_surf[2] - 18.5))
        lids = ant_ids[np.hypot(X0[ant_ids, 0] - gc[0], X0[ant_ids, 1] - gc[1]) < 14.0]
        eye_specs.append(EyeGlobeSpec(center_mm=gc, lid_vertex_ids=lids.astype(np.int32)))
    barriers = AnatomicalBarriers(eye_globes=tuple(eye_specs))

    cams_9 = [c.resized(192, 192) for c in build_nine_cameras(mode="fast")]
    observations = []
    for cam in cams_9:
        rv = rasterize_clay_view(
            X0, mesh.refined_triangles, cam, rig, light_params=lp_matte,
            edge_faces=mesh.edge_faces, edges=mesh.refined_edges,
        )
        observations.append(ClayViewObservation(camera=cam, target_clay=rv.image, target_mask=rv.mask))

    result = fit_shape_from_clay(
        mesh,
        observations,
        rig,
        barriers=barriers,
        config=ClayFitConfig(pyramid_sizes=(192, 192, 192), fit_nuisance_lighting=False, max_sparse_local=128),
        initial_light_params=lp_matte,
    )

    region_masks = {
        "brow": anterior & (np.hypot(X0[:, 0] - cx, X0[:, 1] - (cy + 42.0)) < 28.0),
        "nose": anterior & (np.hypot(X0[:, 0] - cx, X0[:, 1] - (cy + 12.0)) < 18.0),
        "orbital": anterior & (np.hypot(np.abs(X0[:, 0] - cx) - 30.0, X0[:, 1] - (cy + 25.0)) < 18.0),
    }
    err = compute_area_weighted_3d_error(result.decoded_vertices_mm, X0, mesh.refined_triangles, region_masks=region_masks)
    assert err["global"]["p95_mm"] < 0.05, f"Identity global p95 {err['global']['p95_mm']:.4f} mm >= 0.05 mm"
    assert err["global"]["max_mm"] < 0.05, f"Identity global max {err['global']['max_mm']:.4f} mm >= 0.05 mm"
    for rname, rstats in err["regions"].items():
        assert rstats["p95_mm"] < 0.05, f"Identity false bump in {rname}: p95={rstats['p95_mm']:.4f} mm"
    assert result.flipped_triangles == 0
    assert result.min_eye_clearance_mm >= DEFAULT_EYE_CLEARANCE_MM
    result.section_stats.assert_within_budget()


