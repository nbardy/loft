#!/usr/bin/env python3
"""Pure-math analytical audio critic for Loft's 3D & real-time audio meta-engine.

Returns structured mathematical signals (JSON) — NOT just qualitative listening
notes — detecting speaker-damaging clipping/crackle, mechanical engine LFOs vs.
biological vocal fry, hiss, chest/sub deficits, pre-onset pulsing, inter-syllable
phantom hum drones, and signed 25-band 1/3-octave spectral gradient vectors."""

import json
import os
import sys
import numpy as np
import scipy.io.wavfile as wav
import scipy.signal as sig

THIRD_OCT_CENTERS = np.array([
    31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400,
    500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000
], dtype=np.float64)


def load_audio(path, t0=None, t1=None):
    sr, raw = wav.read(path)
    if np.issubdtype(raw.dtype, np.integer):
        x = raw.astype(np.float64) / float(np.iinfo(raw.dtype).max)
    else:
        x = raw.astype(np.float64)
    if x.ndim == 1:
        x = np.stack([x, x], axis=1)
    if t0 is not None and t1 is not None:
        x = x[int(t0 * sr):int(t1 * sr)]
    return sr, x


def active_slice(mono, sr, rel_db=-26.0):
    blk = int(0.02 * sr)
    nblk = len(mono) // blk
    if nblk < 2:
        return mono, 0, len(mono)
    p = np.mean(mono[:nblk * blk].reshape(nblk, blk) ** 2, axis=1)
    thr = np.max(p) * (10.0 ** (rel_db / 10.0))
    idx = np.where(p >= thr)[0]
    if not len(idx):
        return mono, 0, len(mono)
    i0, i1 = int(idx[0] * blk), int((idx[-1] + 1) * blk)
    return mono[i0:i1], i0, i1


def third_octave_db(mono, sr):
    f, P = sig.welch(mono, fs=sr, nperseg=min(8192, len(mono)))
    P_norm = P / (np.sum(P) + 1e-24)
    half = 2.0 ** (1.0 / 6.0)
    out = []
    for fc in THIRD_OCT_CENTERS:
        m = (f >= fc / half) & (f < fc * half)
        e = float(np.sum(P_norm[m])) if np.any(m) else 1e-12
        out.append(10.0 * np.log10(max(e, 1e-12)))
    return np.array(out)


def evaluate_math_signals(path, domain="gorilla_roar", ref_path=None, ref_span=None):
    sr, st = load_audio(path)
    mono = st.mean(axis=1)
    xa, i0, i1 = active_slice(mono, sr)

    # 1. Loudness & dynamics
    peak = float(np.max(np.abs(st)))
    peak_dbtp = 20.0 * np.log10(max(peak, 1e-12))
    rms_act = float(np.sqrt(np.mean(xa ** 2))) + 1e-12
    rms_act_db = 20.0 * np.log10(rms_act)
    crest_db = peak_dbtp - rms_act_db
    blk = int(0.05 * sr)
    nblk = len(xa) // blk
    p50 = np.sqrt(np.mean(xa[:nblk * blk].reshape(nblk, blk) ** 2, axis=1)) if nblk >= 1 else np.array([rms_act])
    loud_p90_db = float(20.0 * np.log10(max(np.percentile(p50, 90), 1e-12)))

    # 2. Speaker-safety / scratchiness / clipping / zipper math
    dx = np.diff(xa)
    d2 = np.diff(dx)
    max_slew = float(np.max(np.abs(dx))) if len(dx) else 0.0
    d2_rms = float(np.sqrt(np.mean(d2 ** 2))) + 1e-12
    d2_pr = float(np.max(np.abs(d2)) / d2_rms) if len(d2) else 0.0
    d2_c = d2 - np.mean(d2)
    d2_kurt = float(np.mean(d2_c ** 4) / ((np.mean(d2_c ** 2) + 1e-24) ** 2) - 3.0) if len(d2) else 0.0
    clicks_10s = int(np.sum(np.abs(d2) > 10.0 * d2_rms)) if len(d2) else 0
    # Flat-top clipping detector: consecutive samples >98% peak with near-zero slope
    near_pk = np.abs(xa) > 0.98 * max(peak, 1e-6)
    flat_top = int(np.sum(near_pk[:-1] & near_pk[1:] & (np.abs(dx) < 0.002 * peak))) if len(dx) else 0
    flat_top_pct = float(100.0 * flat_top / max(len(xa), 1))
    X = np.abs(np.fft.rfft(xa * np.hanning(len(xa))))
    ff = np.fft.rfftfreq(len(xa), 1.0 / sr)
    z6 = float(np.max(X[(ff > 5950) & (ff < 6050)]) / (np.median(X[(ff > 5000) & (ff < 7000)]) + 1e-12)) if np.any((ff > 5950) & (ff < 6050)) else 1.0

    # 3. Spectral bands & HNR
    f, P = sig.welch(xa, fs=sr, nperseg=min(4096, len(xa)))
    tot = np.sum(P) + 1e-24
    bands = {
        "sub_20_120": float(np.sum(P[(f >= 20) & (f < 120)]) / tot * 100),
        "chest_120_400": float(np.sum(P[(f >= 120) & (f < 400)]) / tot * 100),
        "core_400_1800": float(np.sum(P[(f >= 400) & (f < 1800)]) / tot * 100),
        "pres_1800_4500": float(np.sum(P[(f >= 1800) & (f < 4500)]) / tot * 100),
        "air_4500_8000": float(np.sum(P[(f >= 4500) & (f < 8000)]) / tot * 100),
        "hiss_8000_plus": float(np.sum(P[f >= 8000]) / tot * 100),
    }
    centroid = float(np.sum(f * P) / tot)
    # 3b. Spectral flatness (120-2500 Hz) & frame-to-frame spectral flux (catches static synth drones!)
    m_mid = (f >= 120.0) & (f <= 2500.0)
    spec_flat = float(np.exp(np.mean(np.log(P[m_mid] + 1e-24))) / (np.mean(P[m_mid]) + 1e-24)) if np.any(m_mid) else 0.0
    _, _, Z = sig.stft(xa, fs=sr, nperseg=min(1024, len(xa)), noverlap=min(512, len(xa) // 2))
    M = np.abs(Z)
    Mn = M / (np.linalg.norm(M, axis=0, keepdims=True) + 1e-12)
    spec_flux = float(np.median(np.linalg.norm(np.diff(Mn, axis=1), axis=0))) if Mn.shape[1] >= 2 else 0.0

    win, hop = int(0.05 * sr), int(0.025 * sr)
    lo, hi = int(sr / 650), int(sr / 65)
    f0s, hnrs = [], []
    for i in range(0, len(xa) - win, hop):
        seg = xa[i:i + win]
        if np.sqrt(np.mean(seg ** 2)) < 0.08 * rms_act:
            continue
        s0 = seg - np.mean(seg)
        ac = np.correlate(s0, s0, mode="full")[len(s0) - 1:]
        if ac[0] <= 1e-12:
            continue
        ac /= ac[0]
        lag = lo + int(np.argmax(ac[lo:hi]))
        r = float(np.clip(ac[lag], 1e-4, 0.9999))
        f0s.append(sr / lag)
        hnrs.append(10.0 * np.log10(r / (1.0 - r)))
    hnr_db = float(np.median(hnrs)) if hnrs else 0.0
    f0_hz = float(np.median(f0s)) if f0s else 0.0

    # 4. Mechanical engine/LFO vs biological vocal-fry discriminator
    dec = max(1, sr // 400)
    env = sig.resample_poly(np.abs(xa), 1, dec)
    env_c = env - np.mean(env)
    fs_e = sr / dec
    fe, Pe = sig.welch(env_c, fs=fs_e, nperseg=min(512, len(env_c)))
    mb = (fe >= 18.0) & (fe <= 55.0)
    mod_pk = float(fe[mb][np.argmax(Pe[mb])]) if np.any(mb) else 0.0
    mod_ton = float(np.max(Pe[mb]) / (np.median(Pe[mb]) + 1e-18)) if np.any(mb) else 0.0
    mod_rough = float(np.sum(Pe[mb]) / (np.sum(Pe[(fe >= 2.0) & (fe <= 120.0)]) + 1e-18)) if np.any(mb) else 0.0

    # Pulse-interval jitter CV (separates rigid engine cv<0.06 from organic vocal fry cv>=0.10)
    b_lp, a_lp = sig.butter(3, min(120.0 / (sr / 2.0), 0.9))
    env_f = sig.filtfilt(b_lp, a_lp, np.abs(xa))
    pks, _ = sig.find_peaks(env_f, distance=int(0.016 * sr), prominence=max(np.std(env_f) * 0.35, 1e-6))
    if len(pks) >= 6:
        dt_ms = np.diff(pks) / sr * 1000.0
        fry_rate = float(1000.0 / np.median(dt_ms))
        fry_cv = float(np.std(dt_ms) / (np.mean(dt_ms) + 1e-9))
    else:
        fry_rate, fry_cv = 0.0, 0.0

    # 5. Pre-onset pulsing & inter-syllable hum-floor check
    p_blocks = np.sqrt(np.mean(xa[:nblk * blk].reshape(nblk, blk) ** 2, axis=1)) if nblk >= 4 else np.array([rms_act])
    pk_blk_i = int(np.argmax(p_blocks))
    pre_db = float(20.0 * np.log10(max(np.percentile(p_blocks[:max(1, pk_blk_i)], 90), 1e-12)) - 20.0 * np.log10(max(p_blocks[pk_blk_i], 1e-12))) if pk_blk_i >= 2 else -40.0
    floor_db = float(20.0 * np.log10(max(np.percentile(p_blocks, 10), 1e-12)) - 20.0 * np.log10(max(p_blocks[pk_blk_i], 1e-12)))

    # 6. Signed 25-band 1/3-octave delta vs reference (character band 125-3150 Hz avoids phone bass roll-off)
    oct3 = third_octave_db(xa, sr)
    oct_mae_db = None
    oct_delta = None
    if ref_path and os.path.exists(ref_path):
        t0, t1 = ref_span if ref_span else (None, None)
        rsr, rst = load_audio(ref_path, t0, t1)
        rxa, _, _ = active_slice(rst.mean(axis=1), rsr)
        roct = third_octave_db(rxa, rsr)
        delta = oct3 - roct
        mask = (THIRD_OCT_CENTERS >= 125) & (THIRD_OCT_CENTERS <= 3150)
        oct_mae_db = round(float(np.mean(np.abs(delta[mask]))), 2)
        oct_delta = {f"{fc:g}Hz": round(float(d), 2) for fc, d in zip(THIRD_OCT_CENTERS, delta)}

    # 7. Mathematical defect flags & signed parameter gradient hints (no listening required!)
    defects = []
    hints = []
    penalty = 0.0

    if not np.all(np.isfinite(st)):
        defects.append("NONFINITE_SAMPLES")
        penalty += 100.0
    if d2_kurt > 26.0 or clicks_10s > 45:
        defects.append(f"SPEAKER_SCRATCH_CLICKS(d2K={d2_kurt:.1f},clicks={clicks_10s})")
        hints.append({"signal": "d2_kurtosis", "value": round(d2_kurt, 2), "target_max": 22.0, "action": "reduce_nonlinearity_or_smooth_transients"})
        penalty += min(35.0, (d2_kurt - 20.0) * 0.4)
    if max_slew > 0.24:
        defects.append(f"HARSH_SLEW(max_dx={max_slew:.3f})")
        hints.append({"signal": "max_slew_dx", "value": round(max_slew, 3), "target_max": 0.22, "action": "add_air_absorption_or_reduce_clipping"})
        penalty += 15.0
    if flat_top_pct > 0.05:
        defects.append(f"FLAT_TOP_CLIPPING({flat_top_pct:.3f}%)")
        hints.append({"signal": "flat_top_clip_pct", "value": round(flat_top_pct, 4), "target_max": 0.01, "action": "remove_hard_limiter_saturation"})
        penalty += 25.0
    if bands["hiss_8000_plus"] > 0.5 and domain != "volcano":
        defects.append(f"STEAM_HISS(>8k={bands['hiss_8000_plus']:.2f}%)")
        hints.append({"signal": "hiss_8000_plus", "value": round(bands["hiss_8000_plus"], 2), "target_max": 0.5, "action": "route_turbulence_through_tract_and_wet_wall_loss"})
        penalty += 20.0
    if mod_ton > 8.5 and mod_rough > 0.15 and fry_cv < 0.07 and domain not in ("human_singing", "volcano"):
        defects.append(f"MECHANICAL_ENGINE_LFO(pk={mod_pk:.1f}Hz,ton={mod_ton:.1f}x,cv={fry_cv:.3f})")
        hints.append({"signal": "fry_jitter_cv", "value": round(fry_cv, 3), "target_min": 0.10, "action": "replace_periodic_lfo_with_jittered_vocal_fry_or_chaos"})
        penalty += 22.0
    if rms_act_db < -17.5:
        defects.append(f"QUIET_MIX(rms={rms_act_db:.1f}dBFS)")
        hints.append({"signal": "active_rms_dbfs", "value": round(rms_act_db, 2), "target_range": [-14.5, -9.5], "action": "increase_sustained_body_density_without_clipping"})
        penalty += 10.0
    if domain == "gorilla_growl" and mod_rough < 0.35:
        defects.append(f"NO_GROWL_RUMBLE(mod_rough={mod_rough:.2f})")
        hints.append({"signal": "mod_rough_share", "value": round(mod_rough, 3), "target_min": 0.45, "action": "use_pulse_register_vocal_fry_25_35hz"})
        penalty += 20.0
    if domain in ("gorilla_roar", "gorilla_hoot", "gorilla_screech", "gorilla_growl") and spec_flux < 0.44:
        defects.append(f"STATIC_SYNTH_DRONE(flux={spec_flux:.3f}<0.44)")
        hints.append({"signal": "spectral_flux", "value": round(spec_flux, 3), "target_min": 0.49, "action": "replace_static_oscillator_with_aerodynamic_self_oscillation_and_turbulent_jet"})
        penalty += 30.0
    if domain in ("gorilla_roar", "gorilla_hoot", "gorilla_screech") and bands["core_400_1800"] < 38.0:
        defects.append(f"MUFFLED_DEAD_TRACT(core={bands['core_400_1800']:.1f}%<38%)")
        hints.append({"signal": "core_400_1800", "value": round(bands["core_400_1800"], 2), "target_range": [45.0, 82.0], "action": "reduce_fdtd_wall_damping_and_increase_grid_resolution"})
        penalty += 30.0
    if domain in ("gorilla_roar", "gorilla_hoot", "gorilla_screech") and bands["sub_20_120"] > 24.0:
        defects.append(f"EXCESS_SUB_MUD(sub={bands['sub_20_120']:.1f}%>24%)")
        hints.append({"signal": "sub_20_120", "value": round(bands["sub_20_120"], 2), "target_max": 20.0, "action": "reduce_sub_bypass_let_3d_tract_lead"})
        penalty += 20.0
    if domain == "gorilla_growl" and (bands["chest_120_400"] < 28.0 or bands["core_400_1800"] < 5.0):
        defects.append(f"WEAK_GROWL_TIMBRE(chest={bands['chest_120_400']:.1f}%,core={bands['core_400_1800']:.1f}%)")
        hints.append({"signal": "chest_and_core", "value": [round(bands["chest_120_400"], 1), round(bands["core_400_1800"], 1)], "action": "ring_3d_pharynx_and_sacs_with_sharp_vocal_fry"})
        penalty += 20.0
    if domain in ("gorilla_roar", "gorilla_screech") and hnr_db > 1.2:
        defects.append(f"BUZZY_OVERHARMONIC(HNR={hnr_db:+.1f}dB)")
        hints.append({"signal": "hnr_db", "value": round(hnr_db, 2), "target_max": 0.5, "action": "increase_false_fold_chaos_and_turbulent_jet"})
        penalty += 18.0
    if domain == "human_singing" and hnr_db < 7.0:
        defects.append(f"RASPY_PRESSED_SINGING(HNR={hnr_db:+.1f}dB<7.0)")
        hints.append({"signal": "hnr_db", "value": round(hnr_db, 2), "target_min": 10.0, "action": "reduce_subglottal_overdrive_and_collision_stiffness"})
        penalty += 25.0
    if domain == "volcano" and (bands["sub_20_120"] < 42.0 or bands["chest_120_400"] > 38.0):
        defects.append(f"VOLCANO_WEAK_BLAST_OR_BLOOP(sub={bands['sub_20_120']:.1f}%,chest={bands['chest_120_400']:.1f}%)")
        hints.append({"signal": "volcano_bands", "value": [round(bands["sub_20_120"], 1), round(bands["chest_120_400"], 1)], "action": "boost_25_95hz_slug_blasts_and_tame_120_400hz_bubbles"})
        penalty += 25.0
    if oct_mae_db is not None and oct_mae_db > 6.5:
        defects.append(f"SPECTRAL_CHARACTER_DRIFT(mae={oct_mae_db:.1f}dB)")
        hints.append({"signal": "third_oct_mae_db", "value": oct_mae_db, "target_max": 5.5, "action": "align_3d_tract_geometry_and_source_tilt_with_reference"})
        penalty += min(25.0, (oct_mae_db - 5.0) * 4.0)

    score = max(0.0, round(100.0 - penalty, 1))
    return {
        "file": path,
        "domain": domain,
        "math_score": score,
        "pass": len(defects) == 0,
        "defects": defects,
        "gradient_hints": hints,
        "speaker_safety": {
            "d2_kurtosis": round(d2_kurt, 2),
            "d2_peak_to_rms": round(d2_pr, 2),
            "clicks_10sigma": clicks_10s,
            "max_slew_dx": round(max_slew, 4),
            "flat_top_clip_pct": round(flat_top_pct, 4),
            "zipper_6k_ratio": round(z6, 2),
        },
        "loudness": {
            "peak_dbtp": round(peak_dbtp, 2),
            "active_rms_dbfs": round(rms_act_db, 2),
            "loud_p90_dbfs": round(loud_p90_db, 2),
            "active_crest_db": round(crest_db, 2),
            "pre_onset_ratio_db": round(pre_db, 2),
            "inter_syllable_floor_db": round(floor_db, 2),
        },
        "acoustics": {
            "f0_med_hz": round(f0_hz, 1),
            "hnr_db": round(hnr_db, 2),
            "centroid_hz": round(centroid, 1),
            "spectral_flatness": round(spec_flat, 3),
            "spectral_flux": round(spec_flux, 3),
            "mod_peak_hz": round(mod_pk, 1),
            "mod_tonality_18_55hz": round(mod_ton, 2),
            "mod_rough_share": round(mod_rough, 3),
            "fry_pulse_rate_hz": round(fry_rate, 1),
            "fry_jitter_cv": round(fry_cv, 3),
            "bands_pct": {k: round(v, 2) for k, v in bands.items()},
            "third_oct_mae_db": oct_mae_db,
            "third_oct_delta_db": oct_delta,
        },
    }


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: math_critic.py <wav_path> [domain] [ref_wav] [ref_t0] [ref_t1]")
        sys.exit(1)
    wav_path = sys.argv[1]
    domain = sys.argv[2] if len(sys.argv) > 2 else "gorilla_roar"
    ref_wav = sys.argv[3] if len(sys.argv) > 3 else None
    ref_span = (float(sys.argv[4]), float(sys.argv[5])) if len(sys.argv) > 5 else None
    res = evaluate_math_signals(wav_path, domain, ref_wav, ref_span)
    print(json.dumps(res, indent=2))
