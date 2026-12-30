#!/usr/bin/env python3
"""Tests for tools/photoskin_ngp_layers.py (differentiable KM NGP UV layer optimizer)."""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
TOOLS_DIR = ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from photoskin_delight import extract_pigment_marks  # noqa: E402
from photoskin_ngp_layers import (  # noqa: E402
    CONTAINER_DELTA_HI,
    CONTAINER_DELTA_LO,
    DEFAULT_BASE_MATERIAL_6,
    DEFAULT_FIELD_BOX,
    SKM_BIOSKIN,
    SKM_D65,
    SKM_HIGH,
    SKM_KM,
    SKM_LOW,
    NGPOptimizerConfig,
    StudioLight,
    _gather_scatter_backward,
    _level_lookup_indices_and_weights,
    create_uv_pyramid,
    evaluate_pyramid_at_uvs,
    evaluate_pyramid_normals_on_grid,
    evaluate_pyramid_on_grid,
    extract_highfreq_residual,
    optimize_uv_layers,
    predict_km_skin_radiance,
    skm_bioskin_gain_with_grad,
    skm_eval_31band,
)
from photoskin_pack import PhotoSkinContainer  # noqa: E402


def _parse_wgsl_array(src: str, name: str, vec_len: int) -> np.ndarray:
    m = re.search(rf"const\s+{name}\s*=\s*array<vec{vec_len}f,\s*\d+>\((.*?)\);", src, re.S)
    assert m is not None, f"Could not find {name} in km_lut.wgsl"
    body = re.sub(r"//.*", "", m.group(1))
    body = re.sub(r"vec\d+f", "", body)
    nums = [float(x) for x in re.findall(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", body)]
    return np.asarray(nums, dtype=np.float64).reshape(-1, vec_len)


def _skm_bioskin_gain_clenshaw_ref(fractions: np.ndarray) -> np.ndarray:
    """Direct port of Clenshaw recurrence in stdlib/skin/km_lut.wgsl."""
    powers = np.array([1.0 / 3.0, 0.25], dtype=np.float64)
    low = np.power(SKM_LOW, powers)
    high = np.power(SKM_HIGH, powers)
    p = 2.0 * (np.power(fractions, powers) - low) / (high - low) - 1.0
    coeffs = SKM_BIOSKIN.reshape(130, 3)
    b1 = np.zeros(3, dtype=np.float64)
    b2 = np.zeros(3, dtype=np.float64)
    for j in range(9, -1, -1):
        a1 = np.zeros(3, dtype=np.float64)
        a2 = np.zeros(3, dtype=np.float64)
        for i in range(12, 0, -1):
            a = coeffs[13 * j + i] + 2.0 * p[0] * a1 - a2
            a2 = a1
            a1 = a
        row = coeffs[13 * j] + p[0] * a1 - a2
        b = row + (1.0 if j == 0 else 2.0) * p[1] * b1 - b2
        b2 = b1
        b1 = b
    return np.exp(b1)


def _make_hh2_studio_lights() -> list[StudioLight]:
    """3-lamp portrait rig matching hh2_studio in scenes/head_hero_v2/pass_head.wgsl."""
    def _dir(az_deg: float, el_deg: float) -> np.ndarray:
        az = math.radians(az_deg)
        el = math.radians(el_deg)
        v = np.array([math.cos(el) * math.sin(az), math.sin(el), math.cos(el) * math.cos(az)])
        return v / np.linalg.norm(v)

    return [
        StudioLight(direction=_dir(-44.0, 43.0), radiance=np.array([2.40, 2.28, 2.15]), angular_radius=0.14),
        StudioLight(direction=_dir(+87.0, 15.0), radiance=np.array([0.48, 0.50, 0.55]), angular_radius=0.22),
        StudioLight(direction=_dir(+129.0, 27.0), radiance=np.array([0.65, 0.68, 0.74]), angular_radius=0.10),
    ]


def test_km_constants_and_clenshaw_match_wgsl() -> None:
    wgsl = (ROOT / "stdlib/skin/km_lut.wgsl").read_text(encoding="utf-8")
    km_ref = _parse_wgsl_array(wgsl, "SKM_KM", 4)
    d65_ref = _parse_wgsl_array(wgsl, "SKM_D65", 4)
    bio_ref = _parse_wgsl_array(wgsl, "SKM_BIOSKIN", 3).reshape(10, 13, 3)
    np.testing.assert_allclose(SKM_KM, km_ref, rtol=0.0, atol=1e-12)
    np.testing.assert_allclose(SKM_D65, d65_ref, rtol=0.0, atol=1e-12)
    np.testing.assert_allclose(SKM_BIOSKIN, bio_ref, rtol=0.0, atol=1e-12)

    # Confirm Chebyshev polynomial contraction matches WGSL Clenshaw recurrence exactly.
    for mel, hb in [(0.005, 0.004), (0.022, 0.018), (0.14, 0.045), (0.31, 0.11)]:
        fr = np.array([mel, hb], dtype=np.float64)
        g_fast, _, _ = skm_bioskin_gain_with_grad(fr)
        g_ref = _skm_bioskin_gain_clenshaw_ref(fr)
        np.testing.assert_allclose(g_fast, g_ref, rtol=1e-12, atol=1e-12)

    # Monotonic darkening with higher melanin and higher blood load.
    r_fair = skm_eval_31band(0.015, 0.015, 0.05)
    r_dark = skm_eval_31band(0.250, 0.015, 0.05)
    assert np.all(r_dark < r_fair)
    r_flush = skm_eval_31band(0.015, 0.080, 0.05)
    assert r_flush[1] < r_fair[1] and r_flush[0] > r_flush[1]
    assert np.all(np.isfinite(skm_eval_31band(0.55, 0.02, 0.1)))


def test_finite_difference_gradient_check_km_burley_ggx() -> None:
    rng = np.random.default_rng(7)
    lights = _make_hh2_studio_lights()

    # Include fair skin, dark skin, high-melanin tail (>0.35), and micro-normal offsets.
    mats = np.array(
        [
            [math.log(0.022), math.log(0.018), 0.72, 0.08, 0.45, 0.36, 0.04, -0.03],
            [math.log(0.110), math.log(0.032), 0.62, 0.18, 0.68, 0.28, -0.06, 0.05],
            [math.log(0.460), math.log(0.025), 0.76, 0.12, 0.35, 0.52, 0.02, 0.07],
        ],
        dtype=np.float64,
    )
    normals = np.array(
        [
            [-0.25, 0.20, 0.94],
            [0.35, 0.30, 0.88],
            [-0.10, 0.42, 0.90],
        ],
        dtype=np.float64,
    )
    view_dirs = np.array(
        [
            [-0.18, 0.10, 0.98],
            [0.12, 0.05, 0.99],
            [-0.35, 0.25, 0.90],
        ],
        dtype=np.float64,
    )
    vis = rng.uniform(0.35, 1.0, size=(len(lights), 3))
    amb = np.array([0.08, 0.085, 0.095], dtype=np.float64)

    _, jac = predict_km_skin_radiance(
        mats, normals, view_dirs, lights, visibility=vis, ambient=amb, include_normals=True
    )

    eps = 1e-6
    max_rel = 0.0
    for ch in range(8):
        m_p = mats.copy()
        m_m = mats.copy()
        m_p[:, ch] += eps
        m_m[:, ch] -= eps
        rgb_p, _ = predict_km_skin_radiance(
            m_p, normals, view_dirs, lights, visibility=vis, ambient=amb, include_normals=True
        )
        rgb_m, _ = predict_km_skin_radiance(
            m_m, normals, view_dirs, lights, visibility=vis, ambient=amb, include_normals=True
        )
        fd = (rgb_p - rgb_m) / (2.0 * eps)
        ana = jac[:, :, ch]
        denom = np.maximum(np.abs(fd), 1e-5)
        rel = float(np.max(np.abs(ana - fd) / denom))
        max_rel = max(max_rel, rel)
        assert rel < 1e-4, f"Channel {ch} failed FD check: rel_err={rel:.3e}\nana={ana}\nfd={fd}"

    print(f"  FD max_rel_err across 8 channels = {max_rel:.3e}")
    assert max_rel < 1e-4

    # Also verify exact bilinear gather/scatter adjoint via finite differences.
    pyr = create_uv_pyramid((8, 16), include_normals=True, field_box=DEFAULT_FIELD_BOX)
    for lv in pyr.levels:
        lv.table[:] = rng.normal(0.0, 0.05, size=lv.table.shape)
    uv_s = np.column_stack(
        [
            rng.uniform(0.22, 0.78, size=64),
            rng.uniform(0.29, 0.85, size=64),
        ]
    )
    probe = rng.normal(size=(64, 8))
    lv = pyr.levels[1]
    _, idx, wt = _level_lookup_indices_and_weights(uv_s, lv, pyr.field_box)
    g_tbl = _gather_scatter_backward(lv, idx, wt, probe)
    val0 = evaluate_pyramid_at_uvs(pyr, uv_s, clamp_bounds=False, add_base=False)
    loss0 = float(np.sum(val0 * probe))
    eps_t = 1e-6
    for flat_i in [3 * 16 + 5, 9 * 16 + 11, 12 * 16 + 2]:
        for ch in (0, 5, 7):
            old = lv.table[flat_i, ch]
            lv.table[flat_i, ch] = old + eps_t
            lp = float(np.sum(evaluate_pyramid_at_uvs(pyr, uv_s, clamp_bounds=False, add_base=False) * probe))
            lv.table[flat_i, ch] = old - eps_t
            lm = float(np.sum(evaluate_pyramid_at_uvs(pyr, uv_s, clamp_bounds=False, add_base=False) * probe))
            lv.table[flat_i, ch] = old
            fd_g = (lp - lm) / (2.0 * eps_t)
            assert abs(fd_g - g_tbl[flat_i, ch]) < 1e-5 * max(1.0, abs(fd_g))


def test_multiview_synthetic_recovery_and_shadow_stability() -> None:
    rng = np.random.default_rng(42)
    lights = _make_hh2_studio_lights()
    x0, y0, bw, bh = DEFAULT_FIELD_BOX
    h, w = 96, 96

    # Build smooth spherical-cap portrait patch covering DEFAULT_FIELD_BOX.
    uu_1d = np.linspace(x0 + 0.01, x0 + bw - 0.01, w)
    vv_1d = np.linspace(y0 + 0.01, y0 + bh - 0.01, h)
    uu, vv = np.meshgrid(uu_1d, vv_1d)
    nx_p = ((uu - (x0 + 0.5 * bw)) / (0.5 * bw)) * 0.85
    ny_p = -((vv - (y0 + 0.5 * bh)) / (0.5 * bh)) * 0.85
    nz_p = np.sqrt(np.maximum(1.0 - nx_p * nx_p - ny_p * ny_p, 0.08))
    geom_n = np.stack([nx_p, ny_p, nz_p], axis=-1)
    geom_n /= np.linalg.norm(geom_n, axis=-1, keepdims=True)
    uv_grid = np.stack([uu, vv], axis=-1)

    # Planted ground-truth regional deltas + high-frequency freckles!
    pu = (uu - x0) / bw
    pv = (vv - y0) / bh
    d_mel = (
        0.38 * np.exp(-((pu - 0.25) ** 2 + (pv - 0.28) ** 2) / (2.0 * 0.14**2))
        - 0.22 * np.exp(-((pu - 0.72) ** 2 + (pv - 0.75) ** 2) / (2.0 * 0.15**2))
    )
    d_bld = (
        0.48 * np.exp(-((pu - 0.30) ** 2 + (pv - 0.62) ** 2) / (2.0 * 0.11**2))
        + 0.42 * np.exp(-((pu - 0.70) ** 2 + (pv - 0.62) ** 2) / (2.0 * 0.11**2))
    )
    d_oxy = -0.10 * np.exp(-((pu - 0.50) ** 2 + (pv - 0.45) ** 2) / (2.0 * 0.12**2))
    d_bili = 0.09 * np.exp(-((pu - 0.72) ** 2 + (pv - 0.26) ** 2) / (2.0 * 0.14**2))
    oil_gt = np.clip(0.42 + 0.38 * np.exp(-((pu - 0.50) ** 2 + (pv - 0.38) ** 2) / (2.0 * 0.14**2)), 0.05, 0.98)
    rough_gt = np.clip(0.46 - 0.24 * np.exp(-((pu - 0.50) ** 2 + (pv - 0.42) ** 2) / (2.0 * 0.16**2)), 0.14, 0.85)

    # Sharp high-frequency freckles across cheek/nose band (resolved by 128/256 levels).
    freckle_centers = [
        (0.32, 0.56), (0.37, 0.59), (0.43, 0.57), (0.57, 0.56),
        (0.62, 0.60), (0.67, 0.55), (0.48, 0.52), (0.53, 0.53),
        (0.35, 0.49), (0.65, 0.48), (0.41, 0.62), (0.59, 0.63),
    ]
    freckle_map = np.zeros_like(pu)
    for cx, cy in freckle_centers:
        freckle_map += 0.55 * np.exp(-((pu - cx) ** 2 + (pv - cy) ** 2) / (2.0 * 0.0085**2))
    d_mel_total = d_mel + freckle_map

    base = DEFAULT_BASE_MATERIAL_6.copy()
    mat_gt = np.empty((h, w, 6), dtype=np.float64)
    mat_gt[..., 0] = base[0] + d_mel_total
    mat_gt[..., 1] = base[1] + d_bld
    mat_gt[..., 2] = base[2] + d_oxy
    mat_gt[..., 3] = base[3] + d_bili
    mat_gt[..., 4] = oil_gt
    mat_gt[..., 5] = rough_gt

    # 5 camera viewpoints (frontal, +22, -28, +25 pitch, -25 pitch) matching HH2 capture.
    cam_angles = [(0.0, 0.0), (22.0, -2.0), (-28.0, -14.0), (0.0, 25.0), (0.0, -25.0)]
    v_cnt = len(cam_angles)
    imgs = np.empty((v_cnt, h, w, 3), dtype=np.float64)
    uv_maps = np.broadcast_to(uv_grid[None, ...], (v_cnt, h, w, 2)).copy()
    normals_all = np.broadcast_to(geom_n[None, ...], (v_cnt, h, w, 3)).copy()
    vdirs_all = np.empty((v_cnt, h, w, 3), dtype=np.float64)
    vis_all = np.ones((len(lights), v_cnt, h, w), dtype=np.float64)
    clean_masks = np.ones((v_cnt, h, w), dtype=np.float64)
    amb = np.array([0.07, 0.075, 0.085], dtype=np.float64)

    # Plant two occluded eye sockets (masked + deep shadow vis=0 + extreme dark corrupted pixels).
    eye_l = ((pu - 0.31) / 0.085) ** 2 + ((pv - 0.37) / 0.055) ** 2 < 1.0
    eye_r = ((pu - 0.69) / 0.085) ** 2 + ((pv - 0.37) / 0.055) ** 2 < 1.0
    eye_mask = eye_l | eye_r
    # Also plant an unmasked deep-shadow strip with vis=0 on key lamp to test zero 1/E blowup.
    shadow_strip = (pu > 0.80) & (pv > 0.42) & (pv < 0.78)

    for vi, (yaw_d, pitch_d) in enumerate(cam_angles):
        yr, pr = math.radians(yaw_d), math.radians(pitch_d)
        vd = np.array([math.cos(pr) * math.sin(yr), math.sin(pr), math.cos(pr) * math.cos(yr)])
        vd /= np.linalg.norm(vd)
        vdirs_all[vi] = vd
        vis_all[0, vi, eye_mask | shadow_strip] = 0.0
        vis_all[1, vi, eye_mask] = 0.0
        vis_all[2, vi, eye_mask] = 0.0
        rgb_v, _ = predict_km_skin_radiance(
            mat_gt, geom_n, vdirs_all[vi], lights, visibility=vis_all[:, vi], ambient=amb
        )
        # Mild sensor shot noise + corrupted dark pixels strictly inside masked eyes.
        rgb_v = np.clip(rgb_v + rng.normal(0.0, 0.0015, size=rgb_v.shape), 0.0, 1.0)
        rgb_v[eye_mask] = 0.0001
        imgs[vi] = rgb_v
        clean_masks[vi, eye_mask] = 0.0

    cfg = NGPOptimizerConfig(
        levels=(16, 32, 64, 128, 256),
        total_steps=280,
        lr=0.06,
        huber_delta=0.05,
        coarse_to_fine_span=0.45,
        warmup_frac=0.08,
    )
    pyramid = optimize_uv_layers(
        imgs,
        uv_maps,
        normals_all,
        vdirs_all,
        lights,
        clean_masks=clean_masks,
        visibility=vis_all,
        ambient=amb,
        base_material=base,
        field_box=DEFAULT_FIELD_BOX,
        config=cfg,
    )

    reduction = 1.0 - (pyramid.final_loss / max(pyramid.initial_loss, 1e-12))
    print(
        f"NGP KM recovery: RMS {pyramid.initial_loss:.5f} -> {pyramid.final_loss:.5f} "
        f"({reduction * 100:.1f}% reduction)"
    )
    assert pyramid.final_loss < 0.02, f"Final linear RGB RMS too high: {pyramid.final_loss:.5f}"
    assert reduction > 0.75, f"Insufficient RMS reduction: {reduction * 100:.2f}%"

    # Check LPSKPP01 (104, 104, 6) export contract and zero black-eye blowup.
    field_104 = evaluate_pyramid_on_grid(pyramid, dim=104, field_is_delta=True)
    assert field_104.shape == (104, 104, 6)
    assert field_104.dtype == np.float32
    assert np.all(np.isfinite(field_104))
    assert np.all(field_104 >= CONTAINER_DELTA_LO - 1e-6)
    assert np.all(field_104 <= CONTAINER_DELTA_HI + 1e-6)
    q_u8 = PhotoSkinContainer.quantize_material_field(
        field_104,
        lo=tuple(float(x) for x in CONTAINER_DELTA_LO),
        hi=tuple(float(x) for x in CONTAINER_DELTA_HI),
    )
    assert q_u8.shape == (104, 104, 6) and q_u8.dtype == np.uint8

    # Check masked eye sockets stayed smooth & bounded (zero black-eye blowup!).
    u104 = x0 + (np.arange(104) + 0.5) * (bw / 104)
    v104 = y0 + (np.arange(104) + 0.5) * (bh / 104)
    uu104, vv104 = np.meshgrid((u104 - x0) / bw, (v104 - y0) / bh)
    eye104 = (((uu104 - 0.31) / 0.085) ** 2 + ((vv104 - 0.37) / 0.055) ** 2 < 1.0) | (
        ((uu104 - 0.69) / 0.085) ** 2 + ((vv104 - 0.37) / 0.055) ** 2 < 1.0
    )
    assert float(np.max(np.abs(field_104[eye104, :2]))) < 0.35

    # Check quantitative correlation on recovered regional melanin, blood, oil, roughness.
    rec_grid = evaluate_pyramid_on_grid(pyramid, dim=h, field_is_delta=True)
    clean_2d = ~eye_mask
    for name, est, gt in [
        ("melanin", rec_grid[..., 0], d_mel_total),
        ("blood", rec_grid[..., 1], d_bld),
        ("oil", rec_grid[..., 4], oil_gt),
        ("roughness", rec_grid[..., 5], rough_gt),
    ]:
        corr = float(np.corrcoef(est[clean_2d], gt[clean_2d])[0, 1])
        print(f"  corr({name}) = {corr:.3f}")
        assert corr > 0.70, f"Low correlation for {name}: {corr:.3f}"

    # Verify high-frequency residual export plugs directly into extract_pigment_marks!
    hf_mel, hf_bld = extract_highfreq_residual(pyramid, dim=512, low_cutoff_res=64)
    assert hf_mel.shape == (512, 512) and hf_mel.dtype == np.float32
    assert hf_bld.shape == (512, 512) and hf_bld.dtype == np.float32
    assert np.all(np.isfinite(hf_mel)) and np.all(np.isfinite(hf_bld))

    # Peak melanin residual on planted freckles must strongly exceed clean cheek background.
    u512 = (np.arange(512) + 0.5) / 512.0
    uu512, vv512 = np.meshgrid(u512, u512)
    fmask_512 = np.zeros((512, 512), dtype=bool)
    for cx, cy in freckle_centers:
        fmask_512 |= ((uu512 - cx) ** 2 + (vv512 - cy) ** 2) < (0.015**2)
    bg_std = float(np.std(hf_mel[~fmask_512]))
    fk_peak = float(np.percentile(hf_mel[fmask_512], 95))
    print(f"  freckle HF p95={fk_peak:.4f} vs bg_std={bg_std:.4f}")
    assert fk_peak > 3.0 * max(bg_std, 1e-4)

    marks = extract_pigment_marks(hf_mel, hf_bld, max_marks=256, min_gain_per_byte=1e-7)
    print(f"  extracted pigment marks = {marks.count} (rejected={marks.rejected_count})")
    assert marks.count > 0

    # Unused normal grid export returns zero (104, 104, 2) cleanly when include_normals=False.
    assert evaluate_pyramid_normals_on_grid(pyramid, dim=104).shape == (104, 104, 2)
