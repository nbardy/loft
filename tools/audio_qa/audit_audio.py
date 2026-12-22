#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Loft delivery gates, acoustic fingerprints and reference comparisons."""
import argparse
import json
import math
import re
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


# Active crest range and minimum stationary prominence, all in dB.
PROFILES = dict(general=(6, 20, 12), blast=(8, 18, 12), voice=(8, 22, 12),
                engine=(6, 16, 14), ambient=(5, 18, 10))


def _loudness(audio):
    log = sm.media_command(
        "ffmpeg", "-hide_banner", "-nostdin", "-nostats", "-f", "f32le",
        "-ar", str(audio.rate), "-ac", str(audio.samples.shape[1]), "-i", "pipe:0",
        "-af", "ebur128", "-f", "null", "-", input_bytes=audio.samples.astype("<f4").tobytes()
    ).stderr.decode()
    summary = log.rsplit("Integrated loudness:", 1)[-1]
    integrated = re.search(r"\bI:\s*(-?[\d.]+) LUFS", summary)
    loudness_range = re.search(r"\bLRA:\s*([\d.]+) LU", summary)
    if integrated is None or loudness_range is None:
        raise ValueError("FFmpeg did not report integrated loudness and range")
    level, lra = float(integrated[1]), float(loudness_range[1])
    # 100 ms cadence. Compare adjacent non-overlapping 3 s windows, never partial ones.
    short = np.array(re.findall(r"\bS:\s*(-?[\d.]+)", log), float)[29:]
    valid = (short[30:] > -70) & (short[:-30] > -70)
    jumps = short[30:]-short[:-30]
    index = np.argmax(np.where(valid, abs(jumps), -1)) if valid.any() else None
    return dict(integrated_lufs=level if level > -70 else None,
                lra_lu=lra if len(short) > 1 and level > -70 else None,
                max_st_jump_lu=round(float(jumps[index]), 1) if index is not None else None,
                st_jump_boundary_s=3+int(index)/10 if index is not None else None)


def _clicks(x, sr, limit):
    # A single bad sample makes two large opposite steps. Compare its curvature
    # to the surrounding 10 ms and require an isolated excursion in both directions.
    frames = set()
    maximum = 0.
    radius = max(3, round(.005*sr))
    for channel in x.T:
        d = np.diff(channel)
        curvature = abs(np.diff(d))
        candidates = np.flatnonzero((d[:-1]*d[1:] < 0) & (np.minimum(abs(d[:-1]), abs(d[1:])) > limit))
        for i in candidates:
            local = curvature[max(0, i-radius):i+radius+1]
            ratio = curvature[i]/max(1e-7, np.median(local))
            maximum = max(maximum, ratio)
            if ratio > 12 and np.count_nonzero(local > .5*curvature[i]) < 10:
                frames.add(int(i+1))
    return dict(click_count=len(frames), click_frame=min(frames, default=None),
                click_isolation_ratio=float(maximum))


def audit_audio(audio: sm.Audio, label: str, *, strict_ring_db=None, max_infrasound_pct=2.5,
                max_slew_limit=.24, max_tp_dbtp=-1., characterize=False, reference=None,
                profile="general", ref_mode="auto"):
    x, sr = audio.samples.astype(float, copy=False), audio.rate
    failures, warnings = [], []
    row = dict(label=label, profile=profile, failures=failures, warnings=warnings,
               frames=len(x), sample_rate_hz=sr, channels=x.shape[1], duration_s=len(x)/sr)
    if not np.isfinite(x).all():
        failures.append("nonfinite_samples")
        row.update(nan_count=int(np.isnan(x).sum()), inf_count=int(np.isinf(x).sum()))
        return {**row, "pass": False}
    quantized = x.astype(np.float32)
    sub = (quantized != 0) & (abs(quantized) < np.finfo(np.float32).tiny)
    if sub.any():
        # A computed float64 decay is not a decoded float32 file. Still expose export risk.
        destination = failures if np.any(quantized[sub] == x[sub]) else warnings
        destination.append(f"subnormals={sub.sum()}")
    tp = 20*math.log10(max(true_peak_bs1770(x), 1e-12))
    flats = flat_top_runs(x)
    dc = float(abs(x.mean(axis=0)).max())
    dx = abs(np.diff(x, axis=0))
    slew = float(dx.max(initial=0))
    frame = int(dx.max(axis=1).argmax())+1 if slew else 0
    clicks = _clicks(x, sr, max_slew_limit)
    act = sm.active_slice(audio)
    core = sm.Audio(sr, x[act])
    rms = np.sqrt(np.mean(core.samples**2))
    crest = sm.db(abs(core.samples).max()/rms) if rms else None
    spectrum = ac.spectrum_metrics(core)
    bands, stereo, tones = spectrum["bands_pct"], spectrum["stereo"], spectrum["tones"]
    notch = (stereo or {}).get("mono_fold_notch_db")
    corr = None
    if stereo and core.samples.std(axis=0).min() > 0:
        corr = float(np.corrcoef(core.samples.T)[0, 1])
    row.update(active_window_samples=[act.start, act.stop], active_crest_db=crest,
               true_peak_dbtp=tp, flat_top_runs=flats, subnormal_samples=int(sub.sum()), dc_max=dc,
               max_slew=slew, max_slew_frame=frame, lr_corr=corr, **clicks, **spectrum, **_loudness(audio))
    if not rms:
        failures.append("silence")
    if tp > max_tp_dbtp:
        failures.append(f"true_peak={tp:.2f}dBTP")
    if flats:
        failures.append(f"flat_tops={flats}")
    if dc >= .002:
        failures.append(f"dc={dc:.5f}")
    if clicks["click_count"]:
        failures.append(f"click={clicks['click_frame']}")
    elif slew > max_slew_limit:
        warnings.append(f"hot transient {slew:.3f} FS")
    if notch is not None and notch > 6:
        lo, hi = stereo["mono_fold_band_hz"]
        failures.append(f"mono_notch={notch:.1f}dB at {lo:.0f}–{hi:.0f}Hz")
    elif corr is not None and corr < .2:
        warnings.append(f"L/R {corr:.2f}")
    if bands[ac.BANDS[0]] > max_infrasound_pct:
        failures.append(f"infrasound_<25Hz={bands[ac.BANDS[0]]:.3f}%")
    low, high, threshold = PROFILES[profile]
    if strict_ring_db is not None:
        threshold = strict_ring_db
    if crest is not None and not low <= crest <= high:
        warnings.append(f"crest {crest:.1f} outside {low}–{high} dB")
    if abs(row["max_st_jump_lu"] or 0) > 8:
        warnings.append(f"3 s loudness jump {row['max_st_jump_lu']:+.1f} LU at {row['st_jump_boundary_s']:.1f}s")
    if len(core.samples) > 2*sr:
        for tail in ac.ringing(sm.Audio(sr, core.samples[-2*sr:]), top_k=3):
            # A falling background can raise prominence while the line itself fades.
            relative = tail["level_db"] - sm.db(rms)
            if relative < -35:
                continue
            match = next((p for p in tones if abs(p["hz"]-tail["hz"]) < .01*tail["hz"]), None)
            if match is None:
                tones.append(tail)
                match = tail
            match["tail_stationary"] = tail["kind"] == "stationary_drone"
            match["tail_db_re_rms_hz"] = relative
            match["tail_prominence_db"] = tail["prominence_db"]
    for p in tones:
        prom = max(p["prominence_db"], p.get("tail_prominence_db", 0))
        if (p["kind"] == "stationary_drone" or
                (p["kind"] != "harmonic" and p.get("tail_stationary"))) and prom > threshold:
            warnings.append(f"stationary {p['hz']:g}Hz +{prom:.1f}dB")
    if characterize:
        row["characterization"] = ac.characterize(audio, spectrum=spectrum)
    if reference is not None:
        row["comparison"] = ac.compare_to_reference(audio, reference, ref_mode) if rms else None
        if not rms:
            warnings.append("silent candidate, comparison unavailable")
    row["pass"] = not failures
    return row


def compact(value):
    if isinstance(value, dict):
        return {k: compact(v) for k, v in value.items()}
    if isinstance(value, list):
        return [compact(v) for v in value]
    if isinstance(value, float):
        return float(f"{value:.6g}")
    return value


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
    ap.add_argument("--profile", choices=PROFILES, default="general")
    ap.add_argument("--ref-mode", choices=("auto", "codec", "style"), default="auto")
    ap.add_argument("--ref", type=Path, help="Compare each event with this reference WAV")
    ap.add_argument("--json", action="store_true", help="Emit JSON report")
    ap.add_argument("--sections", default="", help="Optional comma-separated t0:t1 windows in seconds")
    ap.add_argument("--max-ring-db", type=float, default=None)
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
        if not all(v is None or math.isfinite(v) for v in limits.values()):
            raise ValueError("thresholds must be finite")
        for path in args.files:
            audio = load_any(path)
            options = dict(**limits, characterize=True, reference=ref, profile=args.profile, ref_mode=args.ref_mode)
            if sections:
                results.extend(audit_sections(audio, path.name, sections, **options))
            else:
                results.append(audit_audio(audio, path.name, **options))
    except (ValueError, OSError, TimeoutExpired, WavFileWarning) as exc:
        ap.error(str(exc))

    modes = ac.shared_modes(results)
    if args.json:
        if not args.characterize:
            for row in results:
                row.pop("characterization", None)
        print(json.dumps(compact(dict(rows=results, shared_modes=modes)), separators=(",", ":"), allow_nan=False))
    else:
        def fmt(value):
            return "—" if value is None else f"{value:.2f}"
        for row in results:
            status = "PASS" if row["pass"] else "FAIL"
            issues = row["failures"]+row["warnings"][:3]
            if len(row["warnings"]) > 3:
                issues.append(f"+{len(row['warnings'])-3} more warnings")
            print(f"{row['label']} [{args.profile}] {status}  " + ", ".join(issues))
            if "characterization" not in row:
                continue
            c = row["characterization"]
            print(f"  TP {row['true_peak_dbtp']:.2f} dBTP | {fmt(row['integrated_lufs'])} LUFS | "
                  f"<25 Hz {row['bands_pct'][ac.BANDS[0]]:.2f}% | clicks {row['click_count']} | "
                  f"L/R {fmt(row['lr_corr'])} | mono loss {fmt((row['stereo'] or {}).get('mono_fold_notch_db'))} dB")
            dyn = "/".join(map(fmt, c["dyn_db"].values()))
            print(f"  Centroid {fmt(c['centroid_hz'])} Hz | HF/body {fmt(c['hf_body_db'])} dB | "
                  f"drone {fmt(c['drone_index'])} | sub/mid/hi {dyn} dB | Δ3s {fmt(row['max_st_jump_lu'])} LU")
            if args.characterize:
                print(f"  F0 {fmt(c['f0_hz'])} Hz | RAP {fmt(c['jitter_local_pct'])}% | T60 {fmt(c['t60_s'])} s | "
                      f"bursts/s {fmt((c['pressure_gt300hz'] or {}).get('burst_rate_hz'))}")
            if comp := row.get("comparison"):
                print(f"  vs {args.ref.name} [{comp['mode']}] STFT {comp['log_stft_distance_db']:.2f} dB | "
                      + ", ".join(comp["summary"]+[comp["ref_safety_note"] or "full band"]))
        for group in modes:
            print(f"  shared_cavity_mode {group['hz']:g} Hz in {len(group['stems'])} files")
    sys.exit(int(any(not row["pass"] for row in results)))


if __name__ == "__main__":
    main()
