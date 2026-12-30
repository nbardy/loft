"""Unit & synthetic-falsification tests for `tools/photoskin_eval_suite.py`."""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

_TOOLS = Path(__file__).resolve().parent.parent / "tools"
if str(_TOOLS) not in sys.path:
    sys.path.insert(0, str(_TOOLS))

import photoskin_eval_suite as ev  # noqa: E402


def test_srgb_to_lab_reference_colors() -> None:
    """Black, white, and mid-gray must match IEC/D65 CIE L*a*b* anchors."""
    swatches = np.array([[[0, 0, 0], [255, 255, 255], [119, 119, 119]]], dtype=np.uint8)
    lab = ev.srgb_to_lab(swatches)
    assert np.allclose(lab[0, 0], [0.0, 0.0, 0.0], atol=1e-3)
    assert np.allclose(lab[0, 1], [100.0, 0.0, 0.0], atol=1e-2)
    assert abs(lab[0, 2, 0] - 50.0) < 0.6
    assert abs(lab[0, 2, 1]) < 0.05 and abs(lab[0, 2, 2]) < 0.05

    # Pure red has strongly positive a*, pure green strongly negative a*.
    rg = np.array([[[220, 40, 40], [40, 200, 40]]], dtype=np.uint8)
    lab_rg = ev.srgb_to_lab(rg)
    assert lab_rg[0, 0, 1] > 50.0
    assert lab_rg[0, 1, 1] < -40.0


def test_detrended_rms_zero_on_plane_and_exact_on_noise() -> None:
    """Linear illumination gradients must contribute zero detrended RMS."""
    h, w = 64, 64
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    ramp = 40.0 + 0.35 * xx - 0.25 * yy
    assert ev.pooled_tile_detrended_rms(ramp, [(0, 0, w, h)], tile_size=8) < 1e-10

    rng = np.random.default_rng(7)
    noise = rng.normal(0.0, 3.0, size=(h, w))
    rms = ev.pooled_tile_detrended_rms(ramp + noise, [(0, 0, w, h)], tile_size=8)
    # 3 degrees of freedom removed per 64-px tile => sqrt(61/64) * 3.0 ≈ 2.93.
    assert 2.6 < rms < 3.3


def test_fourier_lattice_catches_woven_grating_and_passes_noise_and_pink_skin() -> None:
    """Synthetic `cos(u) - 0.25 cos(2u)` lattice must fail <2.5x; white & 1/f^2.8 pink noise pass."""
    n = 128
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float64)
    rng = np.random.default_rng(42)
    base_noise = rng.normal(60.0, 2.0, size=(n, n))

    # Isotropic 1/f^2.8 pink skin proxy (tests radial-shell whitening against slope).
    freqs = np.fft.fftfreq(n)
    fy, fx = np.meshgrid(freqs, freqs, indexing="ij")
    rad = np.hypot(fx, fy)
    pink_amp = np.where(rad > 0, (np.maximum(rad, 1.0 / n)) ** -1.4, 0.0)
    pink_spec = rng.normal(size=(n, n)) + 1j * rng.normal(size=(n, n))
    pink_skin = 60.0 + np.fft.ifft2(pink_spec * pink_amp).real
    pink_skin = 60.0 + (pink_skin - pink_skin.mean()) / max(pink_skin.std(), 1e-6) * 2.0

    # Historical s0 diagonal frequency (0.0625, 0.0938) cycles/px.
    fx0, fy0 = ev.HISTORICAL_LATTICE_FREQ["s0"]
    u = 2.0 * np.pi * (fx0 * xx + fy0 * yy)
    grating = 1.6 * (np.cos(u) - 0.25 * np.cos(2.0 * u))

    clean = ev.measure_cheek_fourier_lattice(base_noise, expected_freq=(fx0, fy0))
    pink = ev.measure_cheek_fourier_lattice(pink_skin, expected_freq=(fx0, fy0))
    woven = ev.measure_cheek_fourier_lattice(base_noise + grating, expected_freq=(fx0, fy0))

    assert clean.passes_2p5x, f"Expected clean noise to pass: {clean}"
    assert clean.orig_lattice_ratio < 2.5
    assert clean.smooth_diag_peak_ratio < 2.5

    assert pink.passes_2p5x, f"Expected isotropic 1/f^2.8 pink skin to pass: {pink}"
    assert pink.orig_lattice_ratio < 2.5
    assert pink.smooth_diag_peak_ratio < 2.5

    assert not woven.passes_2p5x, f"Expected woven grating to fail: {woven}"
    assert woven.orig_lattice_ratio > 20.0
    assert woven.smooth_diag_peak_ratio > 10.0


def test_orbital_balance_detects_bruise_sunburn_and_missing_brows() -> None:
    """Verify orbital L* drop, forehead a* spike, and brow-band drop react cleanly."""
    h, w = 256, 256
    base = np.full((h, w, 3), [205, 165, 145], dtype=np.uint8)
    # Draw natural eyebrows in brow band
    brow_boxes = ev.norm_boxes_to_pixels(ev.AUX_ROIS_NORM["brow_band"], h, w)
    for x, y, bw, bh in brow_boxes:
        base[y + bh // 3 : y + 2 * bh // 3, x : x + bw] = [65, 50, 42]

    bruised = base.copy()
    for x, y, bw, bh in ev.norm_boxes_to_pixels(ev.FRONT_ROIS_NORM["orbital"], h, w):
        bruised[y : y + bh, x : x + bw] = [45, 22, 22]
    for x, y, bw, bh in ev.norm_boxes_to_pixels(ev.FRONT_ROIS_NORM["forehead"], h, w):
        bruised[y : y + bh, x : x + bw] = [215, 110, 110]

    no_brows = base.copy()
    for x, y, bw, bh in brow_boxes:
        no_brows[y : y + bh, x : x + bw] = [205, 165, 145]

    m_base = ev.measure_orbital_balance(base, ev.srgb_to_lab(base))
    m_bruise = ev.measure_orbital_balance(bruised, ev.srgb_to_lab(bruised), target_orbital=m_base)
    m_nobrow = ev.measure_orbital_balance(no_brows, ev.srgb_to_lab(no_brows), target_orbital=m_base)

    assert m_bruise.orbital_minus_cheek_L < -35.0
    assert m_bruise.bruise_err_vs_target_L is not None and m_bruise.bruise_err_vs_target_L < -35.0
    assert m_bruise.sunburn_err_forehead_a is not None and m_bruise.sunburn_err_forehead_a > 20.0
    assert m_base.brow_drop_L > 40.0
    assert m_nobrow.brow_drop_L < 1.0


def test_fitted_beats_shuffled_highpass_correlation() -> None:
    """Registered freckles/creases must out-correlate spatially shuffled marks."""
    rng = np.random.default_rng(123)
    h, w = 256, 256
    # Common macro shading + localized target marks.
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    base = 175.0 - 0.12 * (xx - 128.0) - 0.08 * (yy - 128.0)
    marks = rng.normal(0.0, 14.0, size=(h, w))
    # Smooth slightly so marks behave like 1-3 px pores/freckles.
    marks = ev.gaussian_filter(marks, sigma=1.1)

    target = np.clip(base + marks, 0, 255)
    fitted = np.clip(base + 0.8 * marks + rng.normal(0.0, 1.5, size=(h, w)), 0, 255)
    # Shuffle marks spatially while keeping same distribution & macro base.
    shuf_marks = np.roll(np.roll(marks, shift=19, axis=0), shift=23, axis=1)
    shuffled = np.clip(base + 0.8 * shuf_marks + rng.normal(0.0, 1.5, size=(h, w)), 0, 255)

    def _to_rgb(g: np.ndarray) -> np.ndarray:
        u = np.clip(np.round(g), 0, 255).astype(np.uint8)
        return np.stack([u, u, u], axis=-1)

    res = ev.compare_fitted_vs_shuffled(_to_rgb(fitted), _to_rgb(shuffled), _to_rgb(target))
    ff = res["full_face"]
    assert ff.fitted_beats_shuffled_hp_L
    assert ff.delta_r_hp_L > 0.5
    assert ff.block_win_rate > 0.9
    for reg in ev.PRIMARY_REGIONS:
        assert res[reg].fitted_beats_shuffled_hp_L
        assert res[reg].pct_pixels_changed > 50.0


def test_build_s1_evolution_plate_dimensions_and_output(tmp_path: Path) -> None:
    """Smoke-test 4-column s1 plate generation without relying on real renders."""
    arr = np.full((1024, 1024, 3), 100, dtype=np.uint8)
    s0p = tmp_path / "s0.png"
    v3p = tmp_path / "v3.png"
    tgp = tmp_path / "tg.png"
    Image.fromarray(arr).save(s0p)
    arr2 = arr.copy()
    arr2[400:600, 400:600] = [140, 110, 95]
    Image.fromarray(arr2).save(v3p)
    Image.fromarray(arr2).save(tgp)

    out_plate = tmp_path / "plate.png"
    summary = {
        "stage0": {"cheek_rms8": 1.2, "fh_rms8": 1.1, "cheek_dL": 15.2, "stops": 0.9, "fft_smooth": 1.3, "orb_L": 18.0, "orb_a": 12.0, "orb_m_chk_L": -4.0, "brow_drop": 10.0},
        "v3": {"cheek_rms8": 1.5, "fh_rms8": 1.4, "cheek_dL": 16.0, "stops": 0.95, "fft_smooth": 1.4, "orb_L": 19.0, "orb_a": 11.5, "orb_m_chk_L": -3.0, "brow_drop": 2.0},
        "s1_target": {"cheek_rms8": 3.5, "fh_rms8": 2.8, "cheek_dL": 21.0, "stops": 1.2, "fft_smooth": 1.5, "orb_L": 26.0, "orb_a": 14.0, "orb_m_chk_L": -1.5, "brow_drop": 16.0},
    }
    ev.build_s1_evolution_plate(s0p, v3p, tgp, None, None, out_plate, summary)
    assert out_plate.exists()
    with Image.open(out_plate) as im:
        assert im.size[0] > 2000 and im.size[1] > 1000
