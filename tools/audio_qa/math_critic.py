#!/usr/bin/env python3
"""Measure delivered audio and score the cues that identify each authored scene."""

import json
import sys
import wave
from math import gcd
from pathlib import Path

import numpy as np
from scipy import linalg, ndimage, signal as sig
from scipy.io import wavfile

from spectral_metrics import Audio, integrated_lufs, true_peak

THIRD_OCT_CENTERS = np.array([
    31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400,
    500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000
])
VOWEL_ZONES = {"a": (0.32, 0.84), "i": (1.40, 1.87), "o": (2.44, 2.80)}
BANDS = {
    "sub_20_120": (20, 120),
    "chest_120_400": (120, 400),
    "core_400_1800": (400, 1800),
    "pres_1800_4500": (1800, 4500),
    "air_4500_8000": (4500, 8000),
    "hiss_8000_plus": (8000, np.inf),
}
VOLCANO_DOMAINS = ("volcano", "volcano_caldera")


def read_audio(path, span=None):
    rate, raw = wavfile.read(path)
    if rate <= 0 or raw.ndim not in (1, 2):
        raise ValueError("invalid WAV clock or shape")
    if raw.ndim == 1:
        raw = raw[:, None]
    if span is not None:
        start, end = span
        if not 0 <= start < end:
            raise ValueError("invalid reference span")
        raw = raw[round(start * rate):round(end * rate)]
    if not len(raw) or not 1 <= raw.shape[1] <= 2:
        raise ValueError("expected a nonempty mono or stereo WAV")
    if raw.dtype.kind == "f":
        return rate, raw.astype(np.float64), 1e-5
    if raw.dtype.kind != "i" or raw.dtype.itemsize not in (2, 4):
        raise ValueError("expected signed PCM or IEEE float")
    bits = 8 * raw.dtype.itemsize
    try:
        with wave.open(str(path), "rb") as header:
            bits = 8 * header.getsampwidth()
    except wave.Error:
        # SciPy also accepts extended WAV headers. Its PCM24 words are left-justified.
        if bits == 32 and not np.any(raw & 255):
            bits = 24
    return rate, raw.astype(np.float64) / (1 << (8 * raw.dtype.itemsize - 1)), 2.0 ** (1 - bits)


def load_audio(path, t0=None, t1=None):
    rate, channels, _ = read_audio(path, (t0, t1) if t0 is not None and t1 is not None else None)
    return rate, channels


def dbfs(x):
    return float(20 * np.log10(max(float(x), 1e-12)))


def rms(x):
    return float(np.sqrt(np.mean(x ** 2))) if x.size else 0.0


def active_slice(x, sr, rel_db=-26.0):
    block = max(1, round(0.020 * sr))
    starts = np.arange(0, len(x), block)
    lengths = np.minimum(block, len(x) - starts)
    power = np.add.reduceat(x ** 2, starts) / lengths
    hit = np.flatnonzero((power > 0) & (power >= np.max(power) * 10 ** (rel_db / 10)))
    if not len(hit):
        return x, 0, len(x)
    first, last = int(starts[hit[0]]), int(starts[hit[-1]] + lengths[hit[-1]])
    return x[first:last], first, last


def legacy_active_slice(x, sr):
    block = max(1, int(0.02 * sr))
    if len(x) < 2 * block:
        return x
    power = np.mean(x[:len(x) // block * block].reshape(-1, block) ** 2, axis=1)
    hit = np.flatnonzero(power >= power.max() * 10 ** -2.6)
    return x[hit[0] * block:(hit[-1] + 1) * block]


def octave_power(x, sr, normal_band=None):
    f, power = sig.welch(x, fs=sr, nperseg=min(8192, len(x)))
    half = 2 ** (1 / 6)
    filters = (f >= THIRD_OCT_CENTERS[:, None] / half) & (f < THIRD_OCT_CENTERS[:, None] * half)
    total = power.sum() if normal_band is None else power[(f >= normal_band[0]) & (f <= normal_band[1])].sum()
    return filters @ power, total, np.any(filters, axis=1)


def octave_levels(power, scale):
    return 10 * np.log10(np.maximum(power / max(scale, 1e-24), 1e-12))


def third_octave_db(x, sr):
    power, total, _ = octave_power(x, sr)
    return octave_levels(power, total)


def octave_comparison(x, sr, rx, rsr, volcano):
    bounds = (31.5, 4000) if volcano else (125, 3150)
    band = (THIRD_OCT_CENTERS >= bounds[0]) & (THIRD_OCT_CENTERS <= bounds[1])
    a, a_total, sa = octave_power(active_slice(x, sr)[0], sr, bounds)
    b, b_total, sb = octave_power(active_slice(rx, rsr)[0], rsr, bounds)
    support = band & sa & sb
    delta = octave_levels(a, a_total) - octave_levels(b, b_total)
    old_delta = third_octave_db(legacy_active_slice(x, sr), sr) - third_octave_db(legacy_active_slice(rx, rsr), rsr)
    legacy_band = (THIRD_OCT_CENTERS >= 125) & (THIRD_OCT_CENTERS <= 3150)
    return {
        "third_oct_mae_db": round(float(np.mean(np.abs(delta[support]))), 2) if support.any() and a_total > 0 and b_total > 0 else None,
        "legacy_third_oct_mae_db": round(float(np.mean(np.abs(old_delta[legacy_band]))), 2),
        "third_oct_delta_db": {f"{fc:g}Hz": round(float(d), 2) for fc, d in zip(THIRD_OCT_CENTERS, delta)},
        "third_oct_supported_centers_hz": THIRD_OCT_CENTERS[support].tolist(),
        "third_oct_unresolved_centers_hz": THIRD_OCT_CENTERS[~(sa & sb)].tolist(),
    }


def flat_top_percent(st, tolerance):
    percentages = []
    for x in st.T:
        peak = np.max(np.abs(x))
        if not peak or len(x) < 3:
            percentages.append(0.0)
            continue
        a, b, c = x[:-2], x[1:-1], x[2:]
        spread = np.maximum(np.maximum(a, b), c) - np.minimum(np.minimum(a, b), c)
        triples = (
            (np.abs(a) >= 0.975 * peak) & (np.abs(b) >= 0.975 * peak) & (np.abs(c) >= 0.975 * peak)
            & (np.signbit(a) == np.signbit(b)) & (np.signbit(b) == np.signbit(c))
            & (spread < np.nextafter(tolerance, np.inf) if tolerance != 1e-5 else spread < tolerance)
        )
        hit = np.flatnonzero(triples)
        # Include both shoulders of each flagged three-sample run once.
        percentages.append(100.0 * np.unique(np.r_[hit, hit + 1, hit + 2]).size / len(x))
    return percentages


def slice_time(x, sr, span):
    return x[round(sr * span[0]):round(sr * span[1])]


def stereo_metrics(st, sr):
    out = dict(stereo_corr=None, ild_db=None, itd_ms=None, mono_fold_max_notch_db=None,
               mono_fold_notch_hz=None)
    if st.shape[1] != 2:
        return out
    l, r = st.T
    lc, rc = l - l.mean(), r - r.mean()
    norm = np.linalg.norm(lc) * np.linalg.norm(rc)
    if norm <= 1e-16:
        return out
    corr = sig.correlate(rc, lc, mode="full", method="fft")
    limit = min(round(sr * 0.001), len(l) - 1)
    start = len(l) - 1 - limit
    i = start + int(corr[start:start + 2 * limit + 1].argmax())
    a, b, c = corr[i - 1:i + 2] if start < i < start + 2 * limit else (0.0, 0.0, 0.0)
    offset = 0.5 * (a - c) / (a - 2 * b + c) if a - 2 * b + c else 0.0
    out.update(stereo_corr=round(float(np.dot(lc, rc) / norm), 6),
               ild_db=round(dbfs(rms(l)) - dbfs(rms(r)), 3),
               itd_ms=round(1000 * (i + offset - len(l) + 1) / sr, 4))

    nperseg = min(len(l), 4096, max(32, len(l) // 3))
    f, ll = sig.welch(l, sr, nperseg=nperseg)
    _, rr = sig.welch(r, sr, nperseg=nperseg)
    _, lr = sig.csd(l, r, sr, nperseg=nperseg)
    coherence = abs(lr) ** 2 / np.maximum(ll * rr, 1e-50)
    energy = ll + rr
    band = (f >= 1000) & (f <= 8000)
    support = band & (coherence > 0.75) & (energy > 1e-5 * energy[band].max(initial=0))
    if support.any():
        ratio = np.clip((energy[support] + 2 * lr.real[support]) / (2 * energy[support]), 1e-12, 1.0)
        i = int(ratio.argmin())
        out["mono_fold_max_notch_db"] = round(float(-10 * np.log10(ratio[i])), 3)
        out["mono_fold_notch_hz"] = round(float(f[support][i]), 1)
    return out


def pitch(x, sr):
    win, hop = round(0.080 * sr), round(0.025 * sr)
    lo, hi = int(np.ceil(sr / 650)), sr // 20
    floor = max(1e-7, 0.10 * rms(x))
    f0, hnr = [], []
    for i in range(0, len(x) - win + 1, hop):
        frame = x[i:i + win]
        if rms(frame) < floor:
            continue
        frame = frame - frame.mean()
        ac = sig.correlate(frame, frame, mode="full", method="fft")[win - 1:win + hi + 1]
        sq = np.r_[0.0, np.cumsum(frame ** 2)]
        lag = np.arange(len(ac))
        ac /= np.sqrt(np.maximum(sq[win - lag] * (sq[win] - sq[lag]), 1e-30))
        peaks = np.arange(lo, hi + 1)
        peaks = peaks[(ac[peaks] > ac[peaks - 1]) & (ac[peaks] > ac[peaks + 1]) & (ac[peaks] >= 0.25)]
        if peaks.size:
            lag = peaks[np.flatnonzero(ac[peaks] >= 0.88 * ac[peaks].max())[0]]
            r = np.clip(ac[lag], 0.25, 0.9999)
            f0.append(sr / lag)
            hnr.append(10 * np.log10(r / (1 - r)))
    return (float(np.median(f0)), float(np.median(hnr)), len(f0)) if f0 else (0.0, 0.0, 0)


def spectral_flux(x, sr):
    win = min(len(x), max(2, round(sr * 1024 / 48000)))
    _, _, z = sig.stft(x, fs=sr, nperseg=win, noverlap=win // 2, boundary=None, padded=False)
    m = np.abs(z)
    power = np.linalg.norm(m, axis=0)
    good = power > 0.05 * power.max(initial=0)
    normalized = m / np.maximum(power, 1e-12)
    values = np.linalg.norm(np.diff(normalized, axis=1), axis=0)[good[:-1] & good[1:]]
    return float(np.median(values)) if values.size else 0.0


def power_share(f, p, lo, hi):
    return float(100 * p[(f >= lo) & (f < hi)].sum() / max(p.sum(), 1e-24))


def modulation(x, sr, growl):
    # Estimate fry timing in the radiating chest band.
    if growl and sr > 800 and len(x) > 32:
        sos = sig.butter(2, (120, 400), fs=sr, btype="bandpass", output="sos")
        carrier = sig.sosfiltfilt(sos, x)
    else:
        carrier = x
    dec = max(1, sr // 400)
    env = sig.resample_poly(np.abs(carrier), 1, dec)
    rate = sr / dec
    f, p = sig.welch(env, fs=rate, nperseg=min(512, len(env)))
    band = (f >= 18) & (f <= 55)
    m = p[band]
    tone = float(m.max() / max(np.median(m), 1e-18)) if len(m) and m.max() > 1e-18 else 0.0
    share = float(m.sum() / max(p[(f >= 2) & (f <= 120)].sum(), 1e-18))
    peak = float(f[band][m.argmax()]) if tone else 0.0
    if len(env) > 16 and rate > 112:
        sos = sig.butter(3, 56, fs=rate, output="sos")
        env = sig.sosfiltfilt(sos, env)
    peaks, _ = sig.find_peaks(env, distance=max(1, int(0.021 * rate)), prominence=max(np.std(env) * 0.3, 1e-8))
    intervals = np.diff(peaks) / rate
    intervals = intervals[(intervals >= 0.020) & (intervals <= 0.058)]
    rate_hz = float(1 / np.median(intervals)) if len(intervals) >= 5 else 0.0
    jitter = float(np.std(intervals) / np.mean(intervals)) if rate_hz else 0.0
    return peak, tone, share, rate_hz, jitter, int(len(intervals))


def vowel_formants(mono, sr):
    div = gcd(10000, sr)
    zones = vowel_windows(len(mono) / sr)
    x = sig.resample_poly(mono, 10000 // div, sr // div)
    pre = sig.lfilter([1, -0.96], [1], x)
    result, coverage = {}, {}
    for vowel, span in zones.items():
        section = slice_time(pre, 10000, span)
        estimates = []
        for start in range(0, len(section) - 500 + 1, 200):
            frame = section[start:start + 500] * np.hamming(500)
            ac = sig.correlate(frame, frame, mode="full")[499:512]
            if ac[0] < 1e-12:
                continue
            ac[0] *= 1.000001
            coeff = linalg.solve_toeplitz(ac[:-1], -ac[1:])
            roots = np.roots(np.r_[1, coeff])
            roots = roots[np.imag(roots) > 0]
            hz = np.angle(roots) * 10000 / (2 * np.pi)
            width = -np.log(np.abs(roots)) * 10000 / np.pi
            formants = np.sort(hz[(hz >= 85) & (hz <= 4500) & (width > 0) & (width <= 650)])
            if len(formants) >= 3:
                estimates.append(formants[:3])
        med = np.median(estimates, axis=0).round(1).tolist() if estimates else [None] * 3
        result[vowel] = dict(zip(("F1", "F2", "F3"), med))
        coverage[vowel] = len(estimates)
    return result, coverage


def vowel_windows(duration):
    return {vowel: tuple(t * duration / 3.2 for t in span) for vowel, span in VOWEL_ZONES.items()}


def vocal_comb(mono, sr):
    ripples = []
    for span in vowel_windows(len(mono) / sr).values():
        section = slice_time(mono, sr, span)
        if len(section) < 256 or sr < 16000:
            continue
        f, p = sig.welch(section, sr, nperseg=min(8192, len(section)))
        log = 10 * np.log10(np.maximum(p, p.max() * 1e-16 + 1e-36))
        smooth = ndimage.gaussian_filter1d(log, 280 / f[1])
        ripples.append(log - smooth)
    if len(ripples) != 3 or any(len(x) != len(f) for x in ripples):
        return 0.0, 0.0, 0
    band = (f >= 350) & (f <= min(8800, sr * 0.45))
    whitened = np.mean(ripples, axis=0)[band]
    f = f[band]
    delays = np.linspace(0.0006, 0.00165, 211)
    # The comb has one quefrency and phase across held vowels. Vocal harmonics
    # and formants move between vowels, so their ripples do not add coherently.
    coef = 2 * (np.exp(2j * np.pi * delays[:, None] * f) @ whitened) / len(f)
    i = np.argmax(coef.real)
    delay = delays[i]
    notch_hz = (np.arange(15) + 0.5) / delay
    dips = sum(
        np.min(whitened[np.abs(f - hz) < 45], initial=0) < -6
        for hz in notch_hz if f[0] < hz < f[-1]
    )
    return float(delay * 1000), float(coef[i].real), int(dips)


def transients(st, sr, volcano):
    d = np.diff(st, axis=0)
    d2 = np.diff(d, axis=0)
    peak = float(np.abs(d).max(initial=0))
    mid = d2.mean(axis=1)
    centered = mid - mid.mean() if len(mid) else mid
    var = rms(centered) ** 2
    kurt = float(np.mean(centered ** 4) / var ** 2 - 3) if var > 1e-24 else 0.0
    mid_rms = max(rms(mid), 1e-12)
    legacy_hits = int(np.count_nonzero(np.abs(mid) > 10 * mid_rms))
    hf = np.zeros_like(d)
    if sr > 8500 and len(st) > 32:
        sos = sig.butter(3, 4000, fs=sr, btype="highpass", output="sos")
        hf = np.diff(sig.sosfiltfilt(sos, st, axis=0), axis=0)

    def outliers(v, absolute):
        if not len(v):
            return np.zeros(0, dtype=bool)
        power = v ** 2
        outer = max(3, round(0.010 * sr)) | 1
        inner = max(1, round(0.001 * sr)) | 1
        total = outer * ndimage.uniform_filter1d(power, outer, axis=0)
        center = inner * ndimage.uniform_filter1d(power, inner, axis=0)
        local = np.sqrt(np.maximum((total - center) / (outer - inner), 0))
        return np.any(np.abs(v) > np.maximum(10 * local, absolute), axis=1)

    high_hits = outliers(hf, 0.022 if volcano else 0.030)
    curve_hits = outliers(d2, 0.004)
    curve_hits = np.r_[False, curve_hits][:len(high_hits)]
    indices = np.flatnonzero(high_hits | curve_hits)
    groups = np.split(indices, np.flatnonzero(np.diff(indices) > round(sr * 0.001)) + 1)
    events = []
    for group in groups:
        if not group.size:
            continue
        k = group[np.argmax(np.max(np.abs(hf[group]), axis=1))]
        ch = int(np.argmax(np.abs(hf[k])))
        near = st[max(0, k - round(0.0006 * sr)):k + round(0.0006 * sr) + 1, ch]
        front_ms = 1000 * abs(int(near.argmax()) - int(near.argmin())) / sr
        dry_click = bool(high_hits[group].any())
        n_wave = volcano and not dry_click and 0.25 <= front_ms <= 0.50 and near.min() < 0 < near.max()
        events.append({"t_s": round(float(k / sr), 5), "channel": ch,
                       "span_ms": round(front_ms, 3),
                       "kind": "hf_click" if dry_click else ("shock_front" if n_wave else "curvature"),
                       "hf_slew": round(float(abs(hf[k, ch])), 5)})
    return {
        "d2_kurtosis": round(kurt, 2), "d2_peak_to_rms": round(float(np.abs(mid).max(initial=0) / mid_rms), 2),
        "clicks_10sigma": legacy_hits, "clicks_10sigma_groups": len(events),
        "hf_click_groups": sum(e["kind"] == "hf_click" for e in events),
        "shock_front_groups": sum(e["kind"] == "shock_front" for e in events),
        "max_slew_dx": round(peak, 5), "max_hf_slew_dx": round(float(np.abs(hf).max(initial=0)), 5),
        "transient_groups": events,
    }


def evaluate_math_signals(path, domain="gorilla_roar", ref_path=None, ref_span=None):
    path = str(path)
    domain = "gorilla_roar" if domain == "gorilla_titan" else domain
    volcano = domain in VOLCANO_DOMAINS
    binaural = Path(path).stem.endswith("_3d")
    defects, hints, penalties, verdicts = [], [], [], {}
    safety, loud, acoustics = {}, {}, {}
    report = dict(file=path, domain=domain, math_score=0.0, defects=defects,
                  gradient_hints=hints, speaker_safety=safety, loudness=loud,
                  acoustics=acoustics, verdicts=verdicts)
    report["pass"] = False

    def gate(name, passed, observation, target, defect, cost, hint=None):
        verdicts[name] = {
            "status": "unverified" if passed is None else ("pass" if passed else "fail"),
            "value": observation, "target": target,
        }
        if not passed:
            defects.append(defect)
            penalties.append(max(0.0, cost))
            if hint:
                hints.append({"signal": name, "value": observation, "target": target, "action": hint})

    try:
        sr, st, lsb = read_audio(path)
    except (OSError, ValueError) as error:
        gate("integrity", False, str(error), "readable, nonempty WAV", "INVALID_AUDIO", 100)
        return report
    finite = np.isfinite(st).all()
    if not finite or not np.any(st):
        gate("integrity", False, {"finite": bool(finite)}, "finite audio with signal",
             "NONFINITE_SAMPLES" if not finite else "SILENT_AUDIO", 100)
        return report
    gate("integrity", True, {"rate_hz": sr, "frames": len(st), "channels": st.shape[1]},
         "finite audio with signal", "", 0)

    mid = st.mean(axis=1)
    # Exact antiphase is analyzable stereo; it must still fail the fold gate.
    mono = mid if rms(mid) >= rms(st) * 1e-6 else st[:, int(np.argmax(np.std(st, axis=0)))]
    x, first, last = active_slice(mono, sr)
    active = st[first:last]
    peak = true_peak(Audio(sr, st))
    sample_peak = float(np.abs(st).max())
    rms_active = dbfs(rms(x))
    block = max(1, round(sr * 0.050))
    rms_blocks = [rms(x[i:i + block]) for i in range(0, len(x), block)]
    pre = slice_time(mono, sr, (0, first / sr))
    gaps = {"gorilla_hoot": [(0.58, 0.64), (1.075, 1.11)],
            "gorilla_screech": [(0.485, 0.55), (1.37, 1.44)]}.get(domain, [])
    gap_levels = [dbfs(rms(slice_time(mono, sr, cue))) for cue in gaps if cue[1] <= len(mono) / sr]
    try:
        lufs = integrated_lufs(Audio(sr, st))
    except (OSError, ValueError):
        lufs = None
    loud.update(peak_dbtp=round(dbfs(peak), 3), sample_peak_dbfs=round(dbfs(sample_peak), 3),
                active_rms_dbfs=round(rms_active, 2), loud_p90_dbfs=round(dbfs(np.percentile(rms_blocks, 90)), 2),
                active_crest_db=round(dbfs(sample_peak) - rms_active, 2),
                whole_crest_db=round(dbfs(sample_peak) - dbfs(rms(mid)), 2), integrated_lufs=lufs,
                pre_onset_ratio_db=round(dbfs(rms(pre)) - rms_active, 2) if pre.size else None,
                inter_syllable_floor_db=round(min(gap_levels) - rms_active, 2) if gap_levels else None,
                channel_dc_fs=st.mean(axis=0).round(6).tolist(), active_span_s=[first / sr, last / sr])

    safety.update(transients(active, sr, volcano))
    flat = flat_top_percent(st, lsb)
    safety["flat_top_by_channel_pct"] = [round(value, 5) for value in flat]
    safety["flat_top_clip_pct"] = round(max(flat), 5)
    gate("clipping", max(flat) == 0, safety["flat_top_by_channel_pct"], "0% per channel",
         "FLAT_TOP_CLIPPING", 25, "remove_hard_limiter_saturation")
    gate("true_peak", peak <= 0.92, loud["peak_dbtp"], "<= -0.724 dBTP", "TRUE_PEAK_OVER", 15)
    if binaural:
        gate("dc", max(abs(st.mean(axis=0))) < 0.002, loud["channel_dc_fs"],
             "|DC| < 0.002 FS", "DC_OFFSET", 15)
    gate("hf_transients", safety["hf_click_groups"] <= (2 if volcano else 1),
         safety["hf_click_groups"], "local >4 kHz outlier groups", "SPEAKER_SCRATCH_CLICKS",
         min(35.0, 10.0 + (safety["d2_kurtosis"] - 20.0) * 0.4))
    gate("slew", safety["max_slew_dx"] <= 0.24, safety["max_slew_dx"], "<= 0.24 FS/sample",
         "HARSH_SLEW", 15, "smooth_source_or_add_air_absorption")

    stereo = stereo_metrics(active, sr)
    acoustics.update(stereo)
    corr, notch = stereo["stereo_corr"], stereo["mono_fold_max_notch_db"]
    if binaural:
        gate("binaural", None if corr is None else corr <= 0.992, corr, "correlation <= 0.992",
             "MISSING_STEREO" if corr is None else "EXCESSIVE_MONO_DRY", 20)
    if notch is not None:
        gate("mono_fold", notch <= 10, notch, "<= 10 dB at coherence > 0.75 over 1–8 kHz",
             "MONO_FOLD_COMB_NOTCH", 25)

    f, p = sig.welch(x, sr, nperseg=min(4096, len(x)))
    bands = {key: round(power_share(f, p, *limits), 2) for key, limits in BANDS.items()}
    center = (f >= 120) & (f <= 2500)
    flatness = float(np.exp(np.mean(np.log(p[center] + 1e-24))) / (p[center].mean() + 1e-24)) if center.any() else 0.0
    f0, hnr, voiced = (0.0, 0.0, 0) if volcano else pitch(x, sr)
    z6 = (f >= 5950) & (f <= 6050)
    base = (f >= 5000) & (f <= 7000)
    if f0 > 0:
        off_harmonics = np.abs(f - f0 * np.rint(f / f0)) > max(24.0, 0.12 * f0)
        z6 &= off_harmonics
        base &= off_harmonics
    safety["zipper_6k_ratio"] = round(float(np.sqrt(p[z6].max() / max(np.median(p[base]), 1e-24))), 2) if z6.any() and base.any() else None
    mod_pk, tone, share, fry_rate, jitter, pulses = modulation(x, sr, domain == "gorilla_growl")
    chest = (f >= 120) & (f < 400)
    low = (f >= 20) & (f < 400)
    acoustics.update(
        f0_med_hz=round(f0, 1), hnr_db=round(hnr, 2), voiced_frames=voiced,
        centroid_hz=round(float(np.dot(f, p) / max(p.sum(), 1e-24)), 1),
        spectral_flatness=round(flatness, 3), spectral_flux=round(spectral_flux(x, sr), 3),
        mod_peak_hz=round(mod_pk, 1), mod_tonality_18_55hz=round(tone, 2), mod_rough_share=round(share, 3),
        fry_pulse_rate_hz=round(fry_rate, 1), fry_jitter_cv=round(jitter, 3), fry_intervals=pulses,
        bands_pct=bands,
        chest_ridge_hz=round(float(f[chest][p[chest].argmax()]), 1) if chest.any() else None,
        bass_ridge_hz=round(float(f[low][p[low].argmax()]), 1) if low.any() else None,
        third_oct_mae_db=None, third_oct_delta_db=None, legacy_third_oct_mae_db=None,
    )

    if ref_path is not None:
        try:
            rsr, rst, _ = read_audio(ref_path, ref_span)
            ref = rst.mean(axis=1)
            if not np.isfinite(ref).all() or not np.any(ref):
                raise ValueError("reference has no analyzable mid signal")
            comparison = octave_comparison(mono, sr, ref, rsr, volcano)
            acoustics.update(comparison)
            mae = comparison["third_oct_mae_db"]
            gate("spectral_character", None if mae is None else mae <= 6.5, mae,
                 "<= 6.5 dB supported 1/3-octave MAE", "SPECTRAL_CHARACTER_DRIFT" if mae is not None else "UNRESOLVED_REFERENCE",
                 min(25.0, 4.0 * (mae - 5.0)) if mae is not None else 0)
        except (OSError, ValueError) as error:
            gate("spectral_character", None, str(error), "valid spectral reference", "REFERENCE_UNAVAILABLE", 0)

    if domain == "human_singing":
        formants, frames = vowel_formants(mono, sr)
        a, i, o = (formants[v] for v in "aio")
        present = all(frames[v] >= 3 for v in "aio")
        articulated = (a["F1"] >= 520 and i["F2"] >= 1700 and i["F2"] - o["F2"] >= 500
                       and i["F2"] - a["F2"] >= 450) if present else False
        acoustics["vowel_formants"] = formants
        acoustics["vowel_formant_frames"] = frames
        gate("vowel_articulation", articulated, formants,
             {"F1(a)_min_hz": 520, "F2(i)_min_hz": 1700, "F2(i)-F2(o)_min_hz": 500, "F2(i)-F2(a)_min_hz": 450},
             "MISSING_VOWEL_ARTICULATION", 30, "inspect_each_tongue_and_lip_pose")
        delay, ripple, dips = vocal_comb(mono, sr)
        acoustics["vocal_comb"] = {"delay_ms": round(delay, 3), "ripple_db": round(ripple, 2), "periodic_dips": dips}
        gate("vocal_comb", ripple < 4.5 or dips < 4, acoustics["vocal_comb"],
             "no persistent periodic ripple >= 4.5 dB with four deep dips", "VOCAL_COMB_FILTER", 25)
        gate("singing_periodicity", voiced > 0 and hnr >= 7, acoustics["hnr_db"], ">= 7 dB HNR", "RASPY_PRESSED_SINGING", 20)
    elif domain == "opera_aria":
        # Per-phoneme mathematical verification for "Stay... by... me... to-night!" (6.0 s):
        # /s/ + [t] stop + /e->i/ ("Stay"), [b] + /a->e->i/ ("by"), 3D nostril /m/ + /i/ ("me"),
        # [t] + /u/ ("to-"), 3D nostril /n/ + /a->e->i/ + final [t] ("night!").
        opera_spans = {
            "s_fric": (0.16, 0.27),
            "stay_e": (0.44, 0.74),
            "by_a": (1.26, 1.56),
            "m_nasal": (2.08, 2.19),
            "me_i": (2.30, 2.86),
            "to_u": (3.13, 3.32),
            "n_nasal": (3.37, 3.46),
            "night_a": (3.58, 4.24),
            "night_i": (4.62, 4.82),
            "final_t": (4.935, 4.985),
            "hall_tail": (5.20, 5.90),
        }
        div = gcd(10000, sr)
        x10 = sig.resample_poly(mono, 10000 // div, sr // div)
        pre10 = sig.lfilter([1, -0.96], [1], x10)
        seg_metrics = {}
        for name, span in opera_spans.items():
            seg = slice_time(mono, sr, span)
            if not seg.size:
                continue
            fh, ph = sig.welch(seg, sr, nperseg=min(4096, len(seg)))
            seg_info = {
                "rms_dbfs": round(dbfs(rms(seg)), 2),
                "high_4k_pct": round(power_share(fh, ph, 4000, np.inf), 2),
                "ring_2k4_3k4_pct": round(power_share(fh, ph, 2400, 3400), 2),
                "low_600_pct": round(power_share(fh, ph, 20, 600), 2),
            }
            if name in ("stay_e", "by_a", "me_i", "to_u", "night_a", "night_i"):
                sec10 = slice_time(pre10, 10000, span)
                ests = []
                for start in range(0, len(sec10) - 500 + 1, 150):
                    fr = sec10[start:start + 500] * np.hamming(500)
                    ac = sig.correlate(fr, fr, mode="full")[499:512]
                    if ac[0] < 1e-12:
                        continue
                    ac[0] *= 1.000001
                    coeff = linalg.solve_toeplitz(ac[:-1], -ac[1:])
                    roots = np.roots(np.r_[1, coeff])
                    roots = roots[np.imag(roots) > 0]
                    hz = np.angle(roots) * 10000 / (2 * np.pi)
                    width = -np.log(np.abs(roots)) * 10000 / np.pi
                    fmts = np.sort(hz[(hz >= 85) & (hz <= 4500) & (width > 0) & (width <= 650)])
                    if len(fmts) >= 3:
                        ests.append(fmts[:3])
                med = np.median(ests, axis=0).round(1).tolist() if ests else [None, None, None]
                seg_info["formants"] = dict(zip(("F1", "F2", "F3"), med))
                seg_f0, seg_hnr, _ = pitch(seg, sr)
                seg_info["f0_hz"] = round(seg_f0, 1)
                seg_info["hnr_db"] = round(seg_hnr, 2)
            seg_metrics[name] = seg_info
        acoustics["opera_phonemes"] = seg_metrics
        a_f1 = seg_metrics.get("night_a", {}).get("formants", {}).get("F1")
        a_f2 = seg_metrics.get("night_a", {}).get("formants", {}).get("F2")
        i_f2 = seg_metrics.get("me_i", {}).get("formants", {}).get("F2")
        u_f2 = seg_metrics.get("to_u", {}).get("formants", {}).get("F2")
        e_f2 = seg_metrics.get("stay_e", {}).get("formants", {}).get("F2")
        s_hi = seg_metrics.get("s_fric", {}).get("high_4k_pct", 0.0)
        m_low = seg_metrics.get("m_nasal", {}).get("low_600_pct", 0.0)
        vowels_ok = (a_f1 is not None and i_f2 is not None and u_f2 is not None and e_f2 is not None
                     and a_f1 >= 520 and i_f2 >= 1700 and i_f2 - u_f2 >= 700 and e_f2 - u_f2 >= 500)
        gate("opera_vowel_contrast", vowels_ok,
             {"F1_a": a_f1, "F2_a": a_f2, "F2_u": u_f2, "F2_e": e_f2, "F2_i": i_f2},
             "F1(/a/) >= 520 Hz, F2(/i/) >= 1700 Hz, F2(/i/)-F2(/u/) >= 700 Hz, F2(/e/)-F2(/u/) >= 500 Hz",
             "WEAK_OPERA_VOWEL_CONTRAST", 25)
        gate("opera_sibilant_s", s_hi >= 45.0, s_hi, ">= 45% >4 kHz during [s] (0.16–0.27 s)",
             "MISSING_SIBILANT_S", 15)
        gate("opera_nasal_m", m_low >= 55.0, m_low, ">= 55% <=600 Hz during 3D nostril [m]",
             "NON_NASAL_M_HUM", 15)
        gate("singing_periodicity", voiced > 0 and hnr >= 7, acoustics["hnr_db"], ">= 7 dB HNR",
             "RASPY_PRESSED_SINGING", 20)
    elif domain == "gorilla_hoot":
        opening = slice_time(mono, sr, (0.12, 1.55))
        climax = slice_time(mono, sr, (1.75, 2.95))
        if opening.size and climax.size:
            hz, power = sig.welch(opening, sr, nperseg=min(4096, len(opening)))
            bright = round(power_share(hz, power, 1500, np.inf), 2)
            build = round(dbfs(rms(climax)) - dbfs(rms(opening)), 2)
        else:
            bright = build = None
        acoustics.update(opening_hoots_above_1500_pct=bright, hoot_build_db=build)
        gate("opening_hoots", None if bright is None else bright <= 6, bright,
             "<= 6% above 1.5 kHz at 0.12–1.55 s", "REED_ORGAN_HOOTS", 20)
        gate("hoot_build", None if build is None else build >= 5, build,
             ">= 5 dB from opening hoots to 1.75–2.95 s", "CRUSHED_HOOT_BUILD", 20)
    elif domain == "gorilla_growl":
        gate("growl_chest", bands["chest_120_400"] >= 45 and bands["sub_20_120"] <= 32, bands,
             "120–400 Hz >= 45%; 20–120 Hz <= 32%", "WEAK_GROWL_TIMBRE", 20)
        gate("fry_register", 26 <= fry_rate <= 34 and jitter >= 0.12,
             [round(fry_rate, 1), round(jitter, 3)], "26–34 Hz, CV >= 0.12", "WEAK_OR_MECHANICAL_FRY", 20)
    elif volcano:
        arcs = [
            ((0, 1.5), (3.5, 5.0), 6.0, "decrescendo_db"),
            ((3.0, 3.5), (4.5, 5.0), 12.0, "late_decrescendo_db"),
        ]
        for first_span, last_span, threshold, name in arcs:
            a, b = (slice_time(mono, sr, span) for span in (first_span, last_span))
            drop = round(dbfs(rms(a)) - dbfs(rms(b)), 2) if len(mono) >= round(sr * last_span[1]) and a.size and b.size else None
            acoustics[name] = drop
            gate(name, None if drop is None else drop >= threshold, drop,
                 f">= {threshold:g} dB from {first_span} to {last_span} s", "WEAK_VOLCANO_DECRESCENDO", 15)
        gate("blast_weight", bands["sub_20_120"] >= 42 and bands["chest_120_400"] <= 38, bands,
             "20–120 Hz >= 42%; 120–400 Hz <= 38%", "VOLCANO_WEAK_BLAST_OR_BLOOP", 20)

    report["math_score"] = float(np.clip(round(100 - sum(penalties), 1), 0.0, 100.0))
    report["pass"] = all(v["status"] == "pass" for v in verdicts.values())
    return report


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: math_critic.py <wav_path> [domain] [ref_wav] [ref_t0] [ref_t1]")
    wav_path = sys.argv[1]
    domain = sys.argv[2] if len(sys.argv) > 2 else "gorilla_roar"
    ref_wav = sys.argv[3] if len(sys.argv) > 3 else None
    ref_span = (float(sys.argv[4]), float(sys.argv[5])) if len(sys.argv) > 5 else None
    print(json.dumps(evaluate_math_signals(wav_path, domain, ref_wav, ref_span), indent=2, allow_nan=False))
