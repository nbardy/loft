#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Unified Loft Audio Audit Utility (`tools/audio_qa/audit_audio.py`).

Combines:
  - ITU-R BS.1770-5 Annex 2 4-phase FIR true-peak estimate, subnormal, flat-top,
    and slew-rate forensics ported from `car_self_driving/projects/loft_audio_core/examples/support/audit.rs`
  - Loft `tools/audio_qa/spectral_metrics.py` Hilbert-envelope roughness, LUFS,
    band shares, L/R correlation, and AAC container decoding
  - Speaker-excursion infrasound gate (< 25 Hz & 25-50 Hz) to catch cone buzz /
    DSP limiter choking on laptop & desktop monitors
  - Narrow-band ringing / high-Q tonal prominence detector across active and
    late-tail windows
  - Mono-fold spectral cancellation notch detector & multi-section loudness jump gate

Usage:
  uv run --offline --with numpy --with scipy python tools/audio_qa/audit_audio.py <file.wav|file.mp4> ...
  uv run --offline --with numpy --with scipy python tools/audio_qa/audit_audio.py --json --sections 0:5,5:12.5,12.8:17.8 film.wav
"""

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io.wavfile import WavFileWarning
from subprocess import TimeoutExpired

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import spectral_metrics as sm
import characterize as ac

# ITU-R BS.1770-5 Annex 2 exact 4-phase FIR filter coefficients (units of 1/8192),
# ported directly from car_self_driving/projects/loft_audio_core/examples/support/audit.rs.
BS1770_PHASES = (
    np.array([14, 90, -161, 272, -487, 1125, 7964, -838, 390, -218, 122, -68], dtype=np.float64) / 8192.0,
    np.array([-239, 240, -424, 730, -1364, 3810, 6388, -1641, 832, -477, 271, -155], dtype=np.float64) / 8192.0,
)


def true_peak_bs1770(samples: np.ndarray) -> float:
    """Exact 4x true-peak estimate using ITU-R BS.1770-5 Annex 2 12-tap polyphase FIR."""
    peak = float(np.max(np.abs(samples)))
    for ch in range(samples.shape[1]):
        x = samples[:, ch]
        for taps in BS1770_PHASES:
            for rev in (False, True):
                h = taps[::-1] if rev else taps
                y = signal.convolve(x, h, mode="full")
                peak = max(peak, float(np.max(np.abs(y))))
    return peak


def flat_top_runs(samples: np.ndarray, threshold: float = 0.975, min_run: int = 3) -> int:
    """Count runs of >= min_run consecutive same-polarity samples with |x| >= threshold."""
    count = 0
    for x in samples.T:
        for mask in (x >= threshold, x <= -threshold):
            edges = np.flatnonzero(np.diff(np.r_[False, mask, False]))
            count += int(np.sum(edges[1::2] - edges[::2] >= min_run))
    return count


def narrowband_ringing_peaks(mono, sr, f_lo=60., f_hi=8000., top_k=5):
    peaks = ac.ringing(sm.Audio(sr, mono[:, None]), f_lo, f_hi, top_k)
    return peaks, peaks[0]["prominence_db"] if peaks else 0.


def mono_fold_notch_db(samples, sr):
    stereo = ac._stereo(*ac._spectrum(sm.Audio(sr, samples)))
    return round((stereo or {}).get("mono_fold_notch_db") or 0., 2)


def audit_audio(audio: sm.Audio, label: str, *, strict_ring_db: float = 10.0, max_infrasound_pct: float = 2.5,
                max_slew_limit: float = 0.24, max_tp_dbtp: float = -1.0,
                characterize=False, reference=None) -> dict:
    x = audio.samples.astype(float, copy=False)
    sr = audio.rate
    nan_count = int(np.count_nonzero(np.isnan(x)))
    inf_count = int(np.count_nonzero(np.isinf(x)))
    subnormal_count = int(np.count_nonzero((x != 0.0) & (np.abs(x) < np.finfo(np.float32).tiny)))

    if nan_count + inf_count > 0:
        return {"label": label, "pass": False, "warnings": [], "failures": ["nonfinite_samples"],
                "nan_count": nan_count, "inf_count": inf_count}

    tp_lin = true_peak_bs1770(x)
    tp_dbtp = 20.0 * math.log10(max(tp_lin, 1e-12))
    flats = flat_top_runs(x)
    dc_max = float(np.max(np.abs(np.mean(x, axis=0))))

    dx = np.abs(np.diff(x, axis=0))
    max_slew = float(np.max(dx)) if dx.size else 0.0
    # diff[i] arrives at sample i+1, as in the Rust auditor.
    slew_frame = 1 + int(np.argmax(np.max(dx, axis=1))) if max_slew else 0
    max_slew_t = slew_frame / sr
    slew_over_024 = int(np.count_nonzero(dx > 0.24))
    slew_over_035 = int(np.count_nonzero(dx > 0.35))

    act = sm.active_slice(audio)
    core = x[act]
    rms_act = float(np.sqrt(np.mean(core ** 2))) if core.size else 0.0
    pk_act = float(np.max(np.abs(core))) if core.size else 0.0
    crest_act = 20.0 * math.log10(pk_act / max(rms_act, 1e-12)) if rms_act > 0 else 0.0
    lufs = sm.integrated_lufs(audio)

    active = sm.Audio(sr, core)
    spectrum = ac.spectrum_metrics(active)
    bands = spectrum["bands_pct"]
    peaks = spectrum["ringing_peaks"]
    tail_peaks = ac.ringing(sm.Audio(sr, core[-2*sr:])) if len(core) > 2*sr else peaks
    max_ring_db = peaks[0]["prominence_db"] if peaks else 0.
    tail_ring_db = tail_peaks[0]["prominence_db"] if tail_peaks else 0.

    roughness = float(sm.roughness_band(sm.Audio(sr, core)).sum()) if core.size >= 512 else 0.0
    lr_corr = None
    if x.shape[1] == 2 and core.size:
        c0 = core[:, 0] - np.mean(core[:, 0])
        c1 = core[:, 1] - np.mean(core[:, 1])
        denom = float(np.linalg.norm(c0) * np.linalg.norm(c1))
        lr_corr = round(float(np.dot(c0, c1) / denom), 4) if denom > 1e-12 else None
    mono_notch = round((spectrum["stereo"] or {}).get("mono_fold_notch_db") or 0., 2)

    failures = []
    if subnormal_count > 0:
        failures.append(f"subnormals={subnormal_count}")
    if tp_dbtp > max_tp_dbtp:
        failures.append(f"true_peak={tp_dbtp:.2f}dBTP>{max_tp_dbtp:.2f}")
    if flats > 0:
        failures.append(f"flat_tops={flats}")
    if dc_max >= 0.002:
        failures.append(f"dc={dc_max:.5f}>=0.002")
    if max_slew > max_slew_limit:
        failures.append(f"max_slew={max_slew:.4f}>{max_slew_limit:.2f}@{max_slew_t:.3f}s(n>0.24:{slew_over_024})")
    if not (7.0 <= crest_act <= 16.5):
        failures.append(f"crest={crest_act:.2f}dB_out_of_7..16.5")
    if lr_corr is not None and lr_corr < 0.2:
        failures.append(f"lr_corr={lr_corr}<0.2")
    if mono_notch > 10.0:
        failures.append(f"mono_notch={mono_notch}dB>10")
    if bands["infrasound_lt_25hz"] > max_infrasound_pct:
        failures.append(f"infrasound_<25Hz={bands['infrasound_lt_25hz']:.3f}%>{max_infrasound_pct}%")
    if max_ring_db > strict_ring_db:
        failures.append(f"ringing={peaks[0]['hz']}Hz(+{max_ring_db}dB>{strict_ring_db}dB)")
    if tail_ring_db > strict_ring_db + 2.0:
        failures.append(f"tail_ringing={tail_peaks[0]['hz']}Hz(+{tail_ring_db}dB)")

    report = {
        "warnings": [],
        "frames": len(x),
        "channels": x.shape[1],
        "active_window_samples": [act.start, act.stop],
        "whole_file_crest_db": sm.db(np.max(abs(x)) / np.sqrt(np.mean(x*x))) if x.any() else None,
        "label": label,
        "pass": len(failures) == 0,
        "failures": failures,
        "sample_rate_hz": sr,
        "duration_s": round(len(x) / sr, 3),
        "true_peak_lin": round(tp_lin, 4),
        "true_peak_dbtp": round(tp_dbtp, 2),
        "integrated_lufs": round(lufs, 2) if lufs is not None else None,
        "active_crest_db": round(crest_act, 2),
        "dc_max": round(dc_max, 6),
        "flat_top_runs": flats,
        "subnormal_samples": subnormal_count,
        "max_slew": round(max_slew, 4),
        "max_slew_time_s": max_slew_t,
        "max_slew_frame": slew_frame,
        "slew_over_024": slew_over_024,
        "slew_over_035": slew_over_035,
        "lr_corr": lr_corr,
        "mono_fold_notch_db": mono_notch,
        "modulation_roughness_20_120hz": round(roughness, 4),
        "bands_pct": bands,
        "top_ringing_peaks": peaks[:3],
        "tail_ringing_peaks": tail_peaks[:3],
    }
    if characterize:
        report["characterization"] = ac.characterize(audio, spectrum=spectrum)
    if reference is not None:
        if x.any():
            report["comparison"] = ac.compare_to_reference(audio, reference)
        else:
            report["comparison"] = None
            report["warnings"].append("silent candidate, comparison unavailable")
    return report


def load_any(path: Path) -> sm.Audio:
    if path.suffix.lower() in (".mp4", ".m4a", ".mov", ".aac"):
        aud, _ = sm.decode_aac(path)
        return aud
    return sm.decode_wav(path)


def audit_sections(audio, label, sections, **options):
    rows = []
    previous = None
    for start, stop in sections:
        if not (0 <= start < stop <= len(audio.samples)/audio.rate):
            raise ValueError(f"{label} invalid section {start}–{stop} s")
        a, b = round(start * audio.rate), round(stop * audio.rate)
        clip = sm.Audio(audio.rate, audio.samples[a:b])
        row = audit_audio(clip, f"{label}[{start}-{stop}s]", **options)
        level = row.get("integrated_lufs")
        jump = None if previous is None or level is None else round(level - previous, 2)
        row.update(section_s=[start, stop], lufs_delta_lu=jump)
        if jump is not None and abs(jump) > 8:
            row["warnings"].append(f"section loudness jump {jump:+.1f} LU exceeds 8 LU")
        previous = level
        rows.append(row)
    return rows


def main():
    ap = argparse.ArgumentParser(description="Unified Loft speaker-safety, ringing, slew, and acoustics auditor.")
    ap.add_argument("files", nargs="+", type=Path)
    ap.add_argument("--characterize", action="store_true", help="Include acoustic fingerprint")
    ap.add_argument("--ref", type=Path, help="Compare each event with this reference WAV")
    ap.add_argument("--json", action="store_true", help="Emit JSON report")
    ap.add_argument("--sections", default="", help="Optional comma-separated t0:t1 windows in seconds")
    ap.add_argument("--max-ring-db", type=float, default=10.0)
    ap.add_argument("--max-infrasound", type=float, default=2.5)
    ap.add_argument("--max-slew", type=float, default=0.24)
    ap.add_argument("--max-tp", type=float, default=-1.0)
    args = ap.parse_args()

    results = []
    try:
        sections = []
        if args.sections:
            for token in args.sections.split(","):
                a, b = token.split(":")
                sections.append((float(a), float(b)))
        ref = load_any(args.ref) if args.ref else None
        if ref is not None and (not np.isfinite(ref.samples).all() or not ref.samples.any()):
            raise ValueError("reference must be finite and non-silent")
        limits = dict(strict_ring_db=args.max_ring_db, max_infrasound_pct=args.max_infrasound,
                      max_slew_limit=args.max_slew, max_tp_dbtp=args.max_tp)
        if not all(map(math.isfinite, limits.values())):
            raise ValueError("thresholds must be finite")
        for path in args.files:
            audio = load_any(path)
            options = dict(**limits, characterize=args.characterize, reference=ref)
            if sections:
                results.extend(audit_sections(audio, path.name, sections, **options))
            else:
                results.append(audit_audio(audio, path.name, **options))
    except (ValueError, OSError, TimeoutExpired, WavFileWarning) as exc:
        ap.error(str(exc))

    if args.json:
        print(json.dumps(results, indent=2, allow_nan=False))
    else:
        for r in results:
            if "bands_pct" not in r:
                print(f"{r['label']} | FAIL {r['failures']} NaN={r['nan_count']} Inf={r['inf_count']}")
                continue
            b = r["bands_pct"]
            st = "PASS" if r["pass"] else f"FAIL ({', '.join(r['failures'])})"
            pk = r["top_ringing_peaks"][0] if r["top_ringing_peaks"] else {"hz": 0, "prominence_db": 0}
            print(
                f"{r['label']:36s} | {st}\n"
                f"  TP={r['true_peak_dbtp']:6.2f}dBTP  LUFS={str(r['integrated_lufs']):>6s}  "
                f"Crest={r['active_crest_db']:5.2f}dB  Slew={r['max_slew']:.4f}({r['slew_over_024']}>0.24)  "
                f"Corr={r['lr_corr']}  Notch={r['mono_fold_notch_db']}dB  Rough={r['modulation_roughness_20_120hz']:.3f}\n"
                f"  <25Hz={b['infrasound_lt_25hz']:5.2f}%  25-50={b['deep_25_50hz']:5.2f}%  "
                f"50-120={b['punch_50_120hz']:5.2f}%  120-400={b['low_mid_120_400hz']:5.2f}%  "
                f"0.4-1.8k={b['mid_400_1800hz']:5.2f}%  1.8-8k={b['presence_1800_8000hz']:4.2f}%  "
                f"TopPeak={pk['hz']}Hz(+{pk['prominence_db']}dB)"
            )
            for key in ("characterization", "comparison"):
                if key in r:
                    print(key, json.dumps(r[key], indent=2, ensure_ascii=False, allow_nan=False))
            for warning in r["warnings"]:
                print("  WARNING", warning)
    sys.exit(int(any(not row["pass"] for row in results)))


if __name__ == "__main__":
    main()
