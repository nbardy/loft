#!/usr/bin/env python3
"""Deep FFT, loudness, modulation-spectrum, and perceptual-critique alignment tool
for Loft Physical Audio (PrimateCall vs real reference targets)."""

import json
import os
import sys
import numpy as np
import scipy.io.wavfile as wav
import scipy.signal as sig
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


THIRD_OCT_CENTERS = np.array([
    31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400,
    500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000
], dtype=np.float64)


def load_stereo(path, t0=None, t1=None):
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
        return mono
    p = np.mean(mono[:nblk * blk].reshape(nblk, blk) ** 2, axis=1)
    thr = np.max(p) * (10.0 ** (rel_db / 10.0))
    idx = np.where(p >= thr)[0]
    if not len(idx):
        return mono
    return mono[idx[0] * blk:(idx[-1] + 1) * blk]


def third_octave_db(mono, sr):
    f, P = sig.welch(mono, fs=sr, nperseg=min(8192, len(mono)))
    tot = np.sum(P) + 1e-24
    P_norm = P / tot
    out = []
    half = 2.0 ** (1.0 / 6.0)
    for fc in THIRD_OCT_CENTERS:
        m = (f >= fc / half) & (f < fc * half)
        e = float(np.sum(P_norm[m])) if np.any(m) else 1e-12
        out.append(10.0 * np.log10(max(e, 1e-12)))
    return np.array(out)


def modulation_spectrum_check(mono, sr):
    """Detect mechanical piston-engine / flapper periodicity in 18-55 Hz envelope FFT."""
    # Hilbert / rectified low-passed amplitude envelope at 400 Hz
    dec = max(1, sr // 400)
    env = sig.resample_poly(np.abs(mono), 1, dec)
    env = env - np.mean(env)
    fs_e = sr / dec
    f, P = sig.welch(env, fs=fs_e, nperseg=min(512, len(env)))
    band = (f >= 18.0) & (f <= 55.0)
    if not np.any(band):
        return 0.0, 0.0, 0.0
    pb = P[band]
    fb = f[band]
    pk_i = int(np.argmax(pb))
    # Peak-to-median ratio in 18-55 Hz: >8 indicates mechanical periodic chug/engine LFO!
    tonality = float(pb[pk_i] / (np.median(pb) + 1e-18))
    rough_share = float(np.sum(pb) / (np.sum(P[(f >= 2.0) & (f <= 120.0)]) + 1e-18))
    return float(fb[pk_i]), round(tonality, 2), round(rough_share, 3)


def analyze(path, t0=None, t1=None):
    sr, st = load_stereo(path, t0, t1)
    mono = st.mean(axis=1)
    xa = active_slice(mono, sr)

    peak = float(np.max(np.abs(st)))
    peak_db = 20.0 * np.log10(max(peak, 1e-12))
    rms_all = float(np.sqrt(np.mean(st ** 2)))
    rms_act = float(np.sqrt(np.mean(xa ** 2)))
    rms_act_db = 20.0 * np.log10(max(rms_act, 1e-12))
    crest_act_db = peak_db - rms_act_db

    # 90th-percentile 50ms loudness (perceived punch/presence!)
    blk = int(0.05 * sr)
    nblk = len(xa) // blk
    p50 = np.sqrt(np.mean(xa[:nblk * blk].reshape(nblk, blk) ** 2, axis=1)) if nblk >= 1 else np.array([rms_act])
    loud_p90_db = float(20.0 * np.log10(max(np.percentile(p50, 90), 1e-12)))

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

    # Autocorrelation f0 + HNR
    win, hop = int(0.05 * sr), int(0.025 * sr)
    lo, hi = int(sr / 650), int(sr / 65)
    f0s, hnrs = [], []
    for i in range(0, len(xa) - win, hop):
        seg = xa[i:i + win]
        if np.sqrt(np.mean(seg ** 2)) < 0.08 * rms_act:
            continue
        s = seg - np.mean(seg)
        ac = np.correlate(s, s, mode="full")[len(s) - 1:]
        if ac[0] <= 1e-12:
            continue
        ac /= ac[0]
        lag = lo + int(np.argmax(ac[lo:hi]))
        r = float(np.clip(ac[lag], 1e-4, 0.9999))
        f0s.append(sr / lag)
        hnrs.append(10.0 * np.log10(r / (1.0 - r)))

    mod_pk, mod_ton, mod_share = modulation_spectrum_check(xa, sr)
    oct3 = third_octave_db(xa, sr)

    # Stereo width (1 - L/R correlation)
    l, r_ch = st[:, 0], st[:, 1]
    corr = float(np.corrcoef(l, r_ch)[0, 1]) if np.std(l) > 1e-9 and np.std(r_ch) > 1e-9 else 1.0

    # Spectral centroid (Hz)
    centroid = float(np.sum(f * P) / tot)

    # Analytic speaker-scratchiness / crackle / clipping detectors:
    # Real vocal recordings have d2_kurtosis ~ 0.1..12, d2_pr ~ 5..18, max|dx| < 0.20.
    # Overdriven clippers / zipper clicks produce d2_kurtosis 40..150+ & hundreds of 10-sigma spikes.
    dx = np.diff(xa)
    d2 = np.diff(dx)
    max_dx = float(np.max(np.abs(dx))) if len(dx) else 0.0
    d2_rms = float(np.sqrt(np.mean(d2 ** 2))) + 1e-12
    d2_pr = float(np.max(np.abs(d2)) / d2_rms) if len(d2) else 0.0
    d2_mean = float(np.mean(d2)) if len(d2) else 0.0
    d2_var = float(np.mean((d2 - d2_mean) ** 2)) + 1e-24
    d2_kurt = float(np.mean((d2 - d2_mean) ** 4) / (d2_var ** 2) - 3.0) if len(d2) else 0.0
    clicks_10s = int(np.sum(np.abs(d2) > 10.0 * d2_rms)) if len(d2) else 0

    return {
        "peak_dbtp": round(peak_db, 2),
        "active_rms_dbfs": round(rms_act_db, 2),
        "loud_p90_dbfs": round(loud_p90_db, 2),
        "active_crest_db": round(crest_act_db, 2),
        "centroid_hz": round(centroid, 1),
        "f0_med_hz": round(float(np.median(f0s)), 1) if f0s else 0.0,
        "hnr_db": round(float(np.median(hnrs)), 2) if hnrs else 0.0,
        "mod_peak_hz": round(mod_pk, 1),
        "mod_engine_tonality": mod_ton,
        "mod_rough_share": mod_share,
        "stereo_width": round(1.0 - corr, 3),
        "max_dx": round(max_dx, 3),
        "d2_pr": round(d2_pr, 1),
        "d2_kurtosis": round(d2_kurt, 1),
        "clicks_10s": clicks_10s,
        "bands": {k: round(v, 2) for k, v in bands.items()},
        "third_oct_db": [round(float(v), 2) for v in oct3],
    }


def diagnose_pair(name, cand, ref):
    issues = []
    if cand["active_rms_dbfs"] < -16.5:
        issues.append(f"QUIET ({cand['active_rms_dbfs']} dBFS, crest {cand['active_crest_db']} dB -> need -11..-15 dBFS)")
    if cand["active_crest_db"] > 14.5:
        issues.append(f"THIN/SPIKY (crest {cand['active_crest_db']} dB -> needs denser body)")
    chest_gap = cand["bands"]["chest_120_400"] - ref["bands"]["chest_120_400"]
    if chest_gap < -12.0:
        issues.append(f"LOW CHEST WEIGHT ({cand['bands']['chest_120_400']}% vs ref {ref['bands']['chest_120_400']}%)")
    sub_gap = cand["bands"]["sub_20_120"] - ref["bands"]["sub_20_120"]
    if sub_gap < -5.0:
        issues.append(f"LOW SUB ({cand['bands']['sub_20_120']}% vs ref {ref['bands']['sub_20_120']}%)")
    hnr_gap = cand["hnr_db"] - ref["hnr_db"]
    if hnr_gap > 3.0:
        issues.append(f"TOO CLEAN/SYNTHY (HNR {cand['hnr_db']:+.1f} vs ref {ref['hnr_db']:+.1f} dB)")
    if cand["mod_engine_tonality"] > 8.5 and cand["mod_rough_share"] > 0.15 and "Growl" not in name:
        issues.append(f"ENGINE-LIKE MOD PEAK ({cand['mod_peak_hz']} Hz, tonality {cand['mod_engine_tonality']}x)")
    if "Growl" in name and cand["mod_rough_share"] < 0.35:
        issues.append(f"WEAK GROWL RUMBLE (mod_rough={cand['mod_rough_share']:.2f} vs ref {ref['mod_rough_share']:.2f})")
    if cand["bands"]["hiss_8000_plus"] > 0.5:
        issues.append(f"HIGH HISS (>8k={cand['bands']['hiss_8000_plus']}%)")
    if cand["d2_kurtosis"] > 22.0 or cand["clicks_10s"] > 35:
        issues.append(f"SCRATCHY/CLIPPED (d2_kurt={cand['d2_kurtosis']}, clicks={cand['clicks_10s']}, max|dx|={cand['max_dx']})")
    if cand["max_dx"] > 0.24:
        issues.append(f"HARSH SLEW (max|dx|={cand['max_dx']} > 0.24)")
    # 1/3-octave L1 spectral envelope error (63..4000 Hz)
    c_oct = np.array(cand["third_oct_db"])
    r_oct = np.array(ref["third_oct_db"])
    mask = (THIRD_OCT_CENTERS >= 63) & (THIRD_OCT_CENTERS <= 4000)
    oct_mae_db = float(np.mean(np.abs(c_oct[mask] - r_oct[mask])))
    return round(oct_mae_db, 2), issues


def plot_alignment(pairs, out_png):
    n = len(pairs)
    fig, axes = plt.subplots(n, 2, figsize=(15, 2.7 * n), gridspec_kw={"width_ratios": [2.4, 1.4]})
    if n == 1:
        axes = np.array([axes])
    fig.patch.set_facecolor("#0c0d10")

    for row, (label, cand, ref, oct_mae, issues) in enumerate(pairs):
        ax = axes[row, 0]
        ax.set_facecolor("#141720")
        c_oct = np.array(cand["third_oct_db"])
        r_oct = np.array(ref["third_oct_db"])
        ax.semilogx(THIRD_OCT_CENTERS, r_oct, color="#38bdf8", lw=2.2, label="Real Target")
        ax.semilogx(THIRD_OCT_CENTERS, c_oct, color="#f97316", lw=2.2, label="Loft Primate")
        ax.fill_between(THIRD_OCT_CENTERS, r_oct, c_oct, where=(c_oct < r_oct), color="#ef4444", alpha=0.22)
        ax.fill_between(THIRD_OCT_CENTERS, r_oct, c_oct, where=(c_oct >= r_oct), color="#22c55e", alpha=0.18)
        ax.set_xlim(31.5, 8000)
        ax.set_ylim(-55, 0)
        ax.set_xticks([40, 80, 160, 315, 630, 1250, 2500, 5000])
        ax.get_xaxis().set_major_formatter(matplotlib.ticker.ScalarFormatter())
        ax.grid(True, which="both", color="#232938", lw=0.6)
        ax.tick_params(colors="#94a3b8", labelsize=8)
        ax.set_ylabel("Rel dB", color="#cbd5e1", fontsize=8)
        ax.set_title(
            f"{label}  |  1/3-Oct MAE={oct_mae:.1f} dB  |  RMS={cand['active_rms_dbfs']} dBFS (Ref {ref['active_rms_dbfs']})  |  Crest={cand['active_crest_db']} dB  |  HNR={cand['hnr_db']:+.1f} (Ref {ref['hnr_db']:+.1f})",
            color="#f8fafc", fontsize=9.2, loc="left", pad=5
        )
        if row == 0:
            ax.legend(loc="lower left", facecolor="#1c202b", edgecolor="#282e3d", labelcolor="#e8ecf4", fontsize=8)

        ax2 = axes[row, 1]
        ax2.set_facecolor("#141720")
        bnames = ["Sub\n20-120", "Chest\n120-400", "Core\n400-1.8k", "Pres\n1.8-4.5k", "Air\n4.5-8k"]
        bkeys = ["sub_20_120", "chest_120_400", "core_400_1800", "pres_1800_4500", "air_4500_8000"]
        x_idx = np.arange(len(bnames))
        w = 0.36
        ax2.bar(x_idx - w / 2, [ref["bands"][k] for k in bkeys], width=w, color="#38bdf8", label="Ref")
        ax2.bar(x_idx + w / 2, [cand["bands"][k] for k in bkeys], width=w, color="#f97316", label="Synth")
        ax2.set_xticks(x_idx)
        ax2.set_xticklabels(bnames, fontsize=7.5, color="#cbd5e1")
        ax2.set_ylim(0, 100)
        ax2.tick_params(colors="#94a3b8", labelsize=7.5)
        ax2.grid(True, axis="y", color="#232938", lw=0.6)
        status = "ALIGNED" if not issues else " | ".join(issues[:2])
        ax2.set_title(status, color="#4ade80" if not issues else "#facc15", fontsize=7.8, loc="left", pad=5)

    fig.suptitle("Loft PrimateCall — 1/3-Octave FFT Envelope, Loudness & Critique Alignment Audit", color="#f8fafc", fontsize=12.5, fontweight="bold", y=0.995)
    plt.tight_layout(rect=[0, 0, 1, 0.985])
    plt.savefig(out_png, dpi=125, facecolor=fig.get_facecolor())
    plt.close(fig)


if __name__ == "__main__":
    out_dir = sys.argv[1]
    refs = {
        "hoot_roar": analyze("/Users/nicholasbardy/git/loft/out/references/gorilla_study/user_targets/VLUheDzteo0_48k.wav", 0.55, 3.35),
        "screech": analyze("/Users/nicholasbardy/git/loft/out/references/gorilla_study/user_targets/LEYTXYRxYZc_screech_32s.wav"),
        "low_growl": analyze("/Users/nicholasbardy/git/loft/out/references/gorilla_study/user_targets/FMR9fXSI4sM_low_growl_clean_39s.wav"),
    }
    specs = [
        ("v1: Silverback Hoot-Roar", f"{out_dir}/v1_silverback_hoot_roar.wav", "hoot_roar"),
        ("v2: Deep Giant Silverback", f"{out_dir}/v2_deep_giant_silverback.wav", "hoot_roar"),
        ("v3: Aggressive Gritty Bark", f"{out_dir}/v3_gritty_aggressive_bark.wav", "hoot_roar"),
        ("v4: Rhythmic Pant-Hoot -> Roar", f"{out_dir}/v4_rhythmic_chest_hoots.wav", "hoot_roar"),
        ("v5: Obsidian Caldera Titan", f"{out_dir}/v5_obsidian_caldera_titan.wav", "hoot_roar"),
        ("v6: Staccato Screech (0:32)", f"{out_dir}/v6_screech_LEYTXYRxYZc.wav", "screech"),
        ("v7: Deep Chest Growl (0:39)", f"{out_dir}/v7_low_growl_FMR9fXSI4sM.wav", "low_growl"),
    ]
    pairs = []
    report = {"refs": refs, "variants": {}}
    print(f"{'VARIANT':32s} | {'RMS':>6s} | {'CREST':>5s} | {'MAE':>6s} | {'HNR':>5s} | {'d2K/CLK/dX':>15s} | {'SUB/CHEST/CORE/PRES':>20s} | {'DIAGNOSIS'}")
    print("-" * 144)
    for label, path, rkey in specs:
        c = analyze(path)
        r = refs[rkey]
        oct_mae, issues = diagnose_pair(label, c, r)
        b = c["bands"]
        bstr = f"{b['sub_20_120']:4.1f}/{b['chest_120_400']:4.1f}/{b['core_400_1800']:4.1f}/{b['pres_1800_4500']:4.1f}"
        sstr = f"{c['d2_kurtosis']:4.1f}/{c['clicks_10s']:3d}/{c['max_dx']:.2f}"
        print(f"{label:32s} | {c['active_rms_dbfs']:6.1f} | {c['active_crest_db']:5.1f} | {oct_mae:4.1f}dB | {c['hnr_db']:+5.1f} | {sstr:>15s} | {bstr:>20s} | {'; '.join(issues) if issues else 'ALIGNED'}")
        report["variants"][label] = {"metrics": c, "oct_mae_db": oct_mae, "issues": issues}
        pairs.append((label, c, r, oct_mae, issues))

    with open(f"{out_dir}/fft_audit.json", "w") as fp:
        json.dump(report, fp, indent=2)
    plot_alignment(pairs, f"{out_dir}/fft_alignment_audit.webp")
    print(f"\nWrote {out_dir}/fft_alignment_audit.webp and {out_dir}/fft_audit.json")
