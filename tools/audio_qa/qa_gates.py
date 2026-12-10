# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Run Section 6 gates and audit an export.

Probe stdout is one JSON object. The fields consumed by each probe are documented
at its validator below. The timing payload comes from bench, or from the
rt_benchmark member of a probe. Exit 1 denotes a measured failure, exit 2
denotes unavailable required evidence, and exit 0 denotes passing selected gates.
"""

import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from scipy import signal
from scipy.io.wavfile import WavFileWarning

from spectral_metrics import (
    REFERENCE_DIR, REFERENCE_FILES, comparison_sheet, decode_aac, decode_wav,
    media_command, measure, resample,
)


def write_json(path, value):
    path.write_text(json.dumps(value, allow_nan=False, indent=2) + "\n")


def binary_json(binary, *args, timeout=120):
    result = media_command(str(binary), *args, timeout=timeout)
    data = json.loads(result.stdout, parse_constant=reject_json_constant)
    if not isinstance(data, dict):
        raise ValueError(f"{args[0]} must return a JSON object")
    return data


def reject_json_constant(value):
    raise ValueError(f"nonfinite JSON value {value}")


def number(value):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError(f"expected a finite number, got {value!r}")
    return value


def integer(value):
    if type(value) is not int or value < 0:
        raise ValueError(f"expected a nonnegative integer, got {value!r}")
    return value


def array(values, ndim):
    result = np.asarray(values)
    if result.ndim != ndim or not result.size or result.dtype.kind not in "iuf" or not np.isfinite(result).all():
        raise ValueError(f"expected nonempty finite {ndim}-D numeric data")
    return result.astype(np.float64, copy=False)


def closed_valve(data):
    """pressure_pa lists every undecimated closed-port microstep, including the initial 1 Pa."""
    raw = array(data["pressure_pa"], 1)
    amplitude = np.abs(raw)
    # Below one ULP of the 1 Pa excitation, f64 cancellation can change the sign
    # or raise the tail. Compare to a running minimum so roundoff cannot accumulate.
    roundoff_pa = np.spacing(1.0)
    rise = float(np.max(amplitude - np.minimum.accumulate(amplitude)))
    tail = raw[-4:]
    alternating_plateau = bool(len(tail) == 4 and abs(tail[-1]) > roundoff_pa and np.all(tail[1:] == -tail[:-1]))
    peak_flow = number(data["peak_closed_flow_m3_s"])
    passed = (len(raw) >= 3 and amplitude[0] == 1 and amplitude[-1] < 1
              and rise <= roundoff_pa and not alternating_plateau and peak_flow == 0)
    return bool(passed), {"substeps": len(raw) - 1, "final_pa": float(raw[-1]),
                          "max_amplitude_rise_pa": rise, "roundoff_tolerance_pa": float(roundoff_pa),
                          "tail_nyquist_plateau": alternating_plateau, "peak_closed_flow_m3_s": peak_flow}


def modal_poles(data):
    """poles_hz maps decimal sample-rate strings to corresponding measured frequencies."""
    poles = [np.sort(array(data["poles_hz"][str(rate)], 1)) for rate in (44100, 48000, 96000)]
    if any(len(row) != len(poles[0]) for row in poles):
        raise ValueError("expected the same modal poles at each sample rate")
    drift = float(np.ptp(poles, axis=0).max())
    return bool(drift < 0.5 and np.min(poles) > 0 and all(
        np.max(row) < rate / 2 for row, rate in zip(poles, (44100, 48000, 96000))
    )), {"max_pole_drift_hz": drift}


def stereo_ild(data):
    """ild_db is signed left/right level difference at the binaural probe."""
    ild = number(data["ild_db"])
    return abs(ild) >= 6, {"ild_db": ild}


def euler_shock(data):
    """Probe reports observed and exact RH speed, lowest cell states and shock entropy jump."""
    exact = number(data["rankine_hugoniot_speed_m_s"])
    measured = number(data["shock_speed_m_s"])
    if exact == 0:
        raise ValueError("the shock must travel")
    error = abs((measured - exact) / exact)
    conservative_error = abs(number(data["conservative_speed_m_s"]) / exact - 1)
    passed = (
        max(error, conservative_error) <= 0.02 and number(data["min_density"]) > 0 and number(data["min_energy"]) > 0
        and number(data["min_pressure"]) > 0 and number(data["entropy_increase"]) > 0
    )
    return passed, {"relative_shock_speed_error": error, "relative_conservative_speed_error": conservative_error}


def tier2_passivity(data):
    """p and pose_transitions serialize common P and all per-vertex (s,a) -> (s',b) maps."""
    p = array(data["p"], 2)
    poses = array(data["pose_transitions"], 3)
    epsilon = number(data["epsilon"])
    size = len(p)
    if p.shape != (size, size) or poses.shape[1:] != (size + 1, size + 1):
        raise ValueError("invalid storage metric or transition dimensions")
    if not np.allclose(p, p.T, rtol=0, atol=1e-12) or not 0 < epsilon < 1:
        return False, {"epsilon": epsilon}
    h = np.eye(size + 1)
    h[:-1, :-1] = (p + p.T) / 2
    try:
        l = np.linalg.cholesky(h)
    except np.linalg.LinAlgError:
        return False, {"positive_definite_p": False}
    # H=L L^T, so each squared singular value is a storage-normalized energy gain.
    gains = [float(np.linalg.norm(np.linalg.solve(l, (l.T @ pose).T).T, ord=2)**2)
             for pose in poses]
    counter = data["counterexample"]
    energy = number(counter["output_energy"])
    ratio = number(data["max_step_energy_ratio"])
    switched_energy = number(data["switched_output_energy"])
    passed = (max(gains) <= 1 - epsilon + 1e-12 and counter["contractive"] is False
              and 0 <= ratio <= 1 - epsilon + 1e-12 and 0 <= switched_energy <= 1
              and math.isclose(energy, 0.9**2 + 0.9**2, rel_tol=1e-6))
    return passed, {"max_energy_gain": max(gains), "epsilon": epsilon,
                    "counterexample_output_energy": energy}


def realtime(data):
    """One complete voice; timings in milliseconds and allocation/miss counts over the run."""
    p50, p999, maximum, cold = (number(data[key]) for key in ("p50_ms", "p99_9_ms", "max_ms", "cold_ms"))
    passed = (
        integer(data["frames"]) == 256 and integer(data["sample_rate_hz"]) == 48000
        and 0 < p50 <= p999 <= maximum < 0.5 and 0 < cold < 0.5
        and integer(data["rt_allocations"]) == 0 and integer(data["deadline_misses"]) == 0
    )
    return passed, data


PROBES = {
    "closed_valve_1pa": closed_valve, "modal_poles": modal_poles, "stereo_ild": stereo_ild,
    "euler_shock": euler_shock, "tier2_passivity": tier2_passivity,
}


def gate(passed, details=None):
    return {"status": "pass" if passed else "fail", "details": details}


def unverified(reason):
    return {"status": "unverified", "details": reason}


def check_evidence(validate, data):
    try:
        passed, details = validate(data)
        return gate(passed, details)
    except (KeyError, TypeError, ValueError, OverflowError, np.linalg.LinAlgError) as exc:
        return unverified(f"invalid or missing evidence: {exc}")


def probe_gates(binary, voice):
    checks = {}
    timing = None
    for name, validator in PROBES.items():
        try:
            options = ("--voice", voice) if name == "stereo_ild" else ()
            data = binary_json(binary, "probe", "--test", name, *options)
            checks[name] = dict(check_evidence(validator, data), raw=data)
            if "rt_benchmark" in data:
                timing = data["rt_benchmark"]
        except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
            checks[name] = unverified(str(exc))
    if timing is None:
        try:
            timing = binary_json(binary, "bench", "--voice", voice)
        except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
            checks["realtime_256_at_48000"] = unverified(str(exc))
    if timing is not None:
        checks["realtime_256_at_48000"] = check_evidence(realtime, timing)
    return checks


def copy_similarity(candidate, references):
    """Look for shared 250 ms waveform excerpts, allowing lag, fixed gain and polarity."""
    rate = 12000
    n = rate // 4
    source = resample(candidate, rate).samples
    starts = sorted(set(range(0, len(source) - n + 1, n // 2)) | {len(source) - n})
    if len(source) < n:
        return None
    best = 0.0
    compared = False
    for reference in references:
        for channel in resample(reference, rate).samples.T:
            if len(channel) < n:
                continue
            integral = np.r_[0.0, np.cumsum(channel)]
            power = np.r_[0.0, np.cumsum(channel**2)]
            variances = power[n:] - power[:-n] - (integral[n:] - integral[:-n])**2 / n
            valid = variances > n * 1e-10
            for start in starts:
                excerpt = source[start : start + n]
                for ear in (excerpt - excerpt.mean(axis=0)).T:
                    energy = np.sum(ear**2)
                    if energy <= n * 1e-10:
                        continue
                    compared |= bool(np.any(valid))
                    dot = np.abs(signal.fftconvolve(channel, ear[::-1], mode="valid"))
                    correlation = dot[valid] / np.sqrt(energy * variances[valid])
                    best = max(best, float(correlation.max(initial=0)))
                    if best >= 0.995:
                        return min(best, 1.0)
    return best if compared else None


def delivery_gates(data, binaural, contact_steps):
    checks = {"finite": gate(data["nonfinite_samples"] == 0)}
    if data["nonfinite_samples"]:
        return checks
    peak, crest = data["true_peak_dbtp"], data["active_crest_db"]
    checks.update(
        true_peak=gate(peak is not None and peak <= -1.0, peak),
        active_crest=gate(crest is not None and 7 <= crest <= 16, crest),
        dc=gate(max(map(abs, data["dc_offset"])) < 0.002, data["dc_offset"]),
        flat_tops=gate(data["flat_top_samples"] == 0, data["flat_top_samples"]),
        subnormals=gate(data["subnormal_samples"] == 0, data["subnormal_samples"]),
        steps=gate(data["steps_over_0_35"] == 0 or bool(contact_steps),
                   {"count": data["steps_over_0_35"], "contact_evidence": contact_steps}),
    )
    if binaural:
        ild = data.get("ild_db")
        checks["binaural_ild"] = gate(ild is not None and abs(ild) >= 6, ild)
    if data["channels"] == 2:
        correlation = data.get("lr_correlation")
        checks["mono_compatibility"] = gate(correlation is not None and correlation >= 0.2, correlation)
    return checks


def audit_wav(path, mux, refs, provenance, binaural, contact_steps):
    source = decode_wav(path)
    data = measure(source)
    checks = delivery_gates(data, binaural, contact_steps)
    report = {"wav": str(path), "metrics": data, "gates": checks}
    if data["nonfinite_samples"]:
        return report, None

    similarity = copy_similarity(source, refs) if refs else None
    checks["reference_copy_check"] = (
        gate(similarity < 0.995, {"max_excerpt_correlation": similarity, "excerpt_s": 0.25})
        if similarity is not None else unverified("needs reference audio and at least 250 ms of candidate audio")
    )
    claims = provenance.get(sha256(path.read_bytes()).hexdigest())
    checks["physical_provenance"] = (
        gate(all(claims.get(key) is False for key in ("global_fft_eq", "blowout_masking_lpf", "copied_audio"))
             and bool(claims.get("source_review")), claims)
        if isinstance(claims, dict) else unverified("needs a source review keyed by WAV SHA-256")
    )
    try:
        with TemporaryDirectory(prefix="loft-aac-") as tmp:
            if mux is None:
                encoded = Path(tmp) / "round_trip.m4a"
                media_command("ffmpeg", "-nostdin", "-v", "error", "-i", str(path),
                              "-map", "0:a:0", "-c:a", "aac", "-b:a", "256k", str(encoded))
            else:
                encoded = mux
            decoded, stream = decode_aac(encoded)
        codec_metrics = measure(decoded)
        report["aac"] = {
            "origin": str(mux) if mux else "local AAC round trip",
            "codec": stream["codec_name"],
            "stream_start_s": stream.get("start_time"),
            "stream_duration_s": stream.get("duration"),
            "metrics": codec_metrics,
        }
        # AAC-LC frames cover 1024 PCM samples. A mux may expose trailing codec padding.
        rates_match = decoded.rate == source.rate and decoded.samples.shape[1] == source.samples.shape[1]
        frames_match = 0 <= len(decoded.samples) - len(source.samples) < 1024
        start_aligned = abs(float(stream.get("start_time", "nan"))) <= 1 / source.rate
        corr = None
        if rates_match and frames_match and not codec_metrics["nonfinite_samples"]:
            original = source.samples
            reopened = decoded.samples[:len(original)]
            denom = np.sqrt(np.sum(original**2) * np.sum(reopened**2))
            corr = float(np.sum(original * reopened) / denom) if denom else None
        checks["aac_round_trip"] = gate(
            corr is not None and corr >= 0.9 and start_aligned,
            {"rate_and_channels_match": rates_match, "frame_count_matches": frames_match,
             "sample_aligned_correlation": corr, "stream_starts_at_source_origin": start_aligned},
        )
        checks.update({f"aac_{name}": result for name, result in
                       delivery_gates(codec_metrics, binaural, contact_steps).items()})
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        checks["aac_round_trip"] = gate(False, str(exc))
    return report, source


def section6_gates(evidence):
    """Cross-lane measurements. Every row needs an artifact or audition-log citation."""
    def boolean(row, key):
        return row[key] is True

    def bounded(row, key, limit):
        return 0 <= number(row[key]) <= limit

    checks = {
        "m0_cfl": lambda row: boolean(row, "rejected_5mm_96khz_before_dispatch"),
        "m0_analytical_modes": lambda row: all(bounded(row, key, 0.002) for key in
                                               ("box_relative_error", "tube_relative_error")),
        "m0_work_ledger": lambda row: 0 < number(row["declared_tolerance"])
        and bounded(row, "f32_relative_residual_vs_f64", row["declared_tolerance"]),
        "m0_port_cases": lambda row: all(boolean(row, key) for key in
                                         ("closure", "silence", "collision", "reverse_flow")),
        "m0_sponge": lambda row: number(row["max_reflection_db"]) <= -40 and bool(row["band_and_incidence"]),
        "m0_m4_wall_time": lambda row: "M4" in row["chip"] and boolean(row, "uncontended")
        and all(number(row[key]) > 0 for key in ("stencil_seconds", "coupled_seconds", "total_seconds")),
        "m1_repeat_parity": lambda row: row["iterations"] == [1, 2, 3, 4000]
        and all(boolean(row, key) for key in ("final_state", "probe_order", "readback_bytes", "scene_gates")),
        "m2_held_out_pose": lambda row: bounded(row, "max_formant_relative_error", 0.02)
        and bounded(row, "max_passband_error_db", 2) and bounded(row, "max_arrival_error_samples", 1)
        and bool(row["nasal_antiresonance_results"]),
        "m3_gorilla_obsidian": lambda row: all(boolean(row, key) for key in
            ("strike_impulse_position_fracture", "solid_strike_no_cavity_tone", "roar_onset",
             "air_sac_resonance", "alternate_false_fold_closures")),
        "m3_human_singing": lambda row: all(boolean(row, key) for key in
            ("f1_f2", "nasal_zeros", "vibrato_rate_and_depth")),
        "m3_volcanic_handoff": lambda row: boolean(row, "linear_two_amplitude_check"),
        "m3_motorsport_itb": lambda row: boolean(row, "raw_open_air_1pa_pass"),
        "m3_audition": lambda row: all(boolean(row, key) for key in
            ("dry", "spatial_return", "master", "decoded_mux", "real_references")),
        "inverse_fit": lambda row: all(boolean(row, key) for key in
            ("only_bounded_physical_parameters", "stft_and_modulation_loss", "real_reference")),
    }
    results = {}
    for name, validate in checks.items():
        row = evidence.get(name)
        if not isinstance(row, dict) or not row.get("artifact"):
            results[name] = unverified("cross-lane measurement or audition log required")
        else:
            results[name] = check_evidence(lambda data: (bool(validate(data)), data), row)
    return results


def load_object(path):
    if path is None:
        return {}
    data = json.loads(path.read_text(), parse_constant=reject_json_constant)
    if not isinstance(data, dict):
        raise ValueError(f"{path} must contain a JSON object")
    return data


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, help="Lane 3 loft-audio executable")
    parser.add_argument("--voice", default="gorilla_roar", help="voice for the stereo probe and 256-frame benchmark")
    parser.add_argument("--wav", action="append", type=Path, default=[], help="rendered WAV, repeatable")
    parser.add_argument("--mux", type=Path, help="delivered AAC container for a single WAV")
    parser.add_argument("--reference", action="append", type=Path, help="reference WAV, repeatable")
    parser.add_argument("--reference-dir", type=Path, default=REFERENCE_DIR)
    parser.add_argument("--provenance", type=Path, help="physical source review JSON keyed by WAV SHA-256")
    parser.add_argument("--section6-evidence", type=Path, help="cross-lane evidence JSON keyed by gate name")
    parser.add_argument("--require-section6", action="store_true", help="require all Section 6 evidence")
    parser.add_argument("--non-binaural", action="store_true", help="audit an isolated dry/non-spatial stem")
    parser.add_argument("--contact-steps", help="cite deliberate impulses for step exceptions")
    parser.add_argument("--out", type=Path, default=Path("out/audio_qa"))
    args = parser.parse_args(argv)
    if not args.bin and not args.wav:
        parser.error("supply --bin, --wav, or both")
    if args.mux and len(args.wav) != 1:
        parser.error("--mux requires exactly one --wav")
    if args.require_section6 and (not args.bin or not args.wav or not args.mux or args.non_binaural):
        parser.error("--require-section6 requires --bin, a binaural --wav and its delivered --mux")

    args.out.mkdir(parents=True, exist_ok=True)
    try:
        provenance = load_object(args.provenance)
        evidence = load_object(args.section6_evidence)
        ref_paths = args.reference or [
            args.reference_dir / filename for filename in REFERENCE_FILES
            if (args.reference_dir / filename).is_file()
        ]
        refs = [decode_wav(path) for path in ref_paths] if args.wav else []
        if any(not np.isfinite(audio.samples).all() for audio in refs):
            raise ValueError("reference audio contains nonfinite samples")
    except (OSError, ValueError, WavFileWarning) as exc:
        parser.error(str(exc))

    probes = probe_gates(args.bin.resolve(), args.voice) if args.bin else {}
    renders = []
    columns = []
    for wav in args.wav:
        try:
            report, audio = audit_wav(wav, args.mux, refs, provenance, not args.non_binaural, args.contact_steps)
            if audio is not None:
                columns.append((wav.stem, audio))
        except (OSError, ValueError, WavFileWarning, subprocess.TimeoutExpired) as exc:
            report = {"wav": str(wav), "gates": {"read_and_measure": gate(False, str(exc))}}
        renders.append(report)

    section6 = section6_gates(evidence)
    delivery = [result for render in renders for result in render["gates"].values()]
    required = list(probes.values())
    if args.require_section6:
        required += delivery + list(section6.values())
    else:
        required += [result for result in delivery if result["status"] != "unverified"]
        required += [section6[key] for key in evidence if key in section6]
    statuses = {check["status"] for check in required}
    status = "fail" if "fail" in statuses else "unverified" if "unverified" in statuses else "pass"
    write_json(args.out / "qa_report.json", {
        "status": status,
        "scope": "section_6" if args.require_section6 else "selected_automated_gates",
        "probes": probes, "renders": renders, "reference_paths": list(map(str, ref_paths)),
        "cross_lane_section6": section6,
    })
    if columns:
        columns += [(path.stem, audio) for path, audio in zip(ref_paths, refs)]
        comparison_sheet(args.out / "comparison_spectrograms.webp", columns)
    print(f"{status}: {args.out / 'qa_report.json'}")
    return {"pass": 0, "fail": 1, "unverified": 2}[status]


if __name__ == "__main__":
    raise SystemExit(main())
