#!/usr/bin/env python3
"""Rebuild Stage 1 calibration and real-asset evidence without modifying source media."""
import argparse
import json
from pathlib import Path

import numpy as np
from scipy import fft

from audit_audio import audit_audio, audit_sections, load_any
from characterize import BANDS
from spectral_metrics import Audio

RATE = 48000
SEED = 20261222
OUT = Path.home() / "git/loft/out"
CARS = Path.home() / "git/car_self_driving/vehicles/gallery_assets/demos"
SECTIONS = [(0, 5), (5, 12.5), (12.8, 17.8)]


def calibration():
    rng = np.random.default_rng(SEED)
    t = np.arange(3*RATE)/RATE
    sine = np.sin(2*np.pi*440*t)
    cases = {}
    checks = {}

    def measure(name, x):
        nonlocal checks
        checks = {}
        row = audit_audio(Audio(RATE, x[:, None]), name, characterize=True)
        cases[name] = dict(checks=checks, audit=row)
        return row, row["characterization"]

    def check(metric, actual, target, tolerance=0, *, minimum=False):
        passed = actual == target
        if actual is not None and target is not None:
            passed = actual >= target if minimum else abs(actual-target) <= tolerance
        checks[metric] = dict(predicted=target, measured=actual, pass_check=bool(passed),
                                      criterion="minimum" if minimum else "absolute", tolerance=tolerance)

    def gate(row, prefix):
        check(prefix + " gate fails", any(s.startswith(prefix+"=") for s in row["failures"]), True)

    row, c = measure("440 Hz sine", .5*sine)
    check("centroid Hz", c["centroid_hz"], 440, 1)
    check("flatness", c["flatness"], 0, .001)
    check("HNR dB", c["hnr_db"], 25, minimum=True)
    check("skew", c["pressure_full"]["skewness"], 0, .01)
    check("F0 Hz", c["f0_hz"], 440, .1)
    check("jitter CV %", c["jitter_cv_pct"], 0, .01)
    gate(row, "ringing")

    # A linear filter preserves Gaussianity. A low-frequency shelf makes variance finite.
    f = fft.rfftfreq(6*RATE, 1/RATE)
    pink = fft.irfft(fft.rfft(rng.standard_normal(6*RATE))/np.sqrt(np.maximum(f, 20)))
    row, c = measure("Gaussian pink", pink*3)
    check("slope dB/oct", c["slope_db_oct"], float(-10*np.log10(2)), .25)
    check("skew", c["pressure_full"]["skewness"], 0, .1)
    check("excess kurtosis", c["pressure_full"]["excess_kurtosis"], 0, .15)
    check("ring peaks", len(c["ringing_peaks"]), 0)
    check("F0 Hz", c["f0_hz"], None)

    duration, rate = 10, 8
    x = np.zeros(duration*RATE)
    pulse = np.r_[np.linspace(1, 0, 12), np.linspace(0, -.25, 48)]
    # Conditional on N, Poisson arrivals are uniform. Close pairs remain in the fixture.
    arrivals = rng.integers(0, len(x), rng.poisson(duration*rate))
    for i in arrivals:
        x[i:i+len(pulse)] += .5*pulse[:len(x)-i]
    row, c = measure("Poisson asymmetric N-waves", x)
    check("F0 Hz", c["f0_hz"], None)
    high = c["pressure_gt300hz"]
    check("HF skew", high["skewness"], .5, minimum=True)
    check("HF excess kurtosis", high["excess_kurtosis"], 10, minimum=True)
    check("events vs emitted", high["burst_count"], len(arrivals))
    check("events/s vs realized", high["burst_rate_hz"], len(arrivals)/duration)
    check("events/s vs lambda (2 sigma)", high["burst_rate_hz"], rate, 2*(rate/duration)**.5)
    # Compound Poisson cumulants of order k are lambda * integral(pulse ** k).
    var = rate/RATE * sum(pulse**2)
    for k, name in [(3, "skewness"), (4, "excess_kurtosis")]:
        expected = float(rate/RATE * sum(pulse**k) / var**(k/2))
        check("population "+name, c["pressure_full"][name], expected, .25*expected)

    row, c = measure("18 + 80 Hz", .6*np.sin(2*np.pi*18*t)+.3*np.sin(2*np.pi*80*t))
    check("infrasound %", row["bands_pct"][BANDS[0]], 80, .01)
    gate(row, "infrasound_<25Hz")

    row, c = measure("Hard clip", np.clip(2*sine, -1, 1))
    check("flat top runs", row["flat_top_runs"], 2*440*3)
    gate(row, "flat_tops")
    gate(row, "true_peak")

    click = np.zeros_like(t)
    sample = RATE + 37
    click[sample] = .5
    row, c = measure("Single click", click)
    check("step FS", row["max_slew"], .5)
    check("frame", row["max_slew_frame"], sample)
    check("time s", row["max_slew_time_s"], sample/RATE)
    gate(row, "max_slew")

    # A single free decay cannot independently specify Q and T60.
    factor = np.pi*500/np.log(1000)
    def decay(seconds):
        return .5*np.exp(-np.log(1000)*t/seconds)*np.sin(2*np.pi*500*t)

    row, c = measure("500 Hz ring-down", decay(1.2))
    fast = audit_audio(Audio(RATE, decay(40/factor)[:, None]), "Q40", characterize=True)
    cases["500 Hz ring-down"]["q40_audit"] = fast
    for label, seconds, metrics in [("slow", 1.2, c), ("fast", 40/factor, fast["characterization"])]:
        peak = next((p for p in metrics["ringing_peaks"] if abs(p["hz"]-500) <= 10), {})
        check(label+" T60 s", metrics["t60_s"], seconds, .02*seconds)
        check(label+" R²", metrics["fit_r2"], 1, .005)
        check(label+" Q", peak.get("q_est"), float(seconds*factor), .1*seconds*factor)

    # Equal power in all 10 Hz bins up to each midpoint cutoff. Exact band
    # centroid (10 + cutoff)/2, so the target OLS slope is -600 Hz/s.
    blocks = []
    for i in range(30):
        cutoff = 4000 - (2*i+1)*60
        phases = rng.uniform(-np.pi, np.pi, cutoff//10)
        spectrum = np.zeros(RATE//20+1, complex)
        spectrum[1:len(phases)+1] = np.exp(1j*phases)/np.sqrt(len(phases))
        blocks.append(fft.irfft(spectrum)*300)
    row, c = measure("Receding 4 kHz to 400 Hz", np.concatenate(blocks))
    check("drift Hz/s", c["centroid_drift_hz_s"], -600, 45)
    for case in cases.values():
        case["misses"] = [k for k, v in case["checks"].items() if not v["pass_check"]]
    return dict(sample_rate_hz=RATE, seed=SEED, cases=cases)


def corpus(root, cars):
    take = root/"serenity-studies/takeoff-audio"
    refs = root/"references/volcano_study"
    stromboli = refs/"stromboli_eruption_48k.wav"
    full = take/"3d-fdtd-seismic-full18s.wav"
    mux = take/"3d-fdtd-seismic-volumetric.mp4"
    paths = [take/(name+"-takeoff-5s.wav") for name in
             ("before-whirr", "rocket-saturn", "rocket-ignition-crack", "rocket-deep-seismic", "3d-fdtd-seismic")]
    # The MP4 is a 2.5 s excerpt. Use its source excerpt to isolate codec effects.
    clip = take/"3d-fdtd-seismic-takeoff-clip.wav"
    comparisons = {paths[-1]: stromboli, mux: clip}
    paths.append(clip)
    paths.extend([full, mux, stromboli, refs/"lava_pops_48k.wav"])
    missing = []
    for directory in (root/"references/gorilla_study/audio", root/"audio_3d_loft", cars):
        files = sorted(directory.glob("*.wav"))
        if not files:
            missing.append(str(directory/"*.wav"))
        paths.extend(files)
    rows = []
    for path in paths:
        if not path.is_file():
            missing.append(str(path))
            continue
        print("Auditing", path.name, flush=True)
        audio = load_any(path)
        ref = comparisons.get(path)
        row = audit_audio(audio, path.name, characterize=True,
                          reference=load_any(ref) if ref and ref.is_file() else None)
        if ref:
            row["reference"] = str(ref)
        rows.append(dict(path=str(path), **row))
        if path == full:
            rows.extend(dict(path=str(path), **section) for section in
                        audit_sections(audio, path.name, SECTIONS, characterize=True))
    return dict(rows=rows, missing=missing)


def number(x):
    if isinstance(x, bool):
        return "yes" if x else "no"
    return "—" if x is None else f"{x:.5g}"


def report(cal, data):
    rows = data["rows"]
    measured = [r for r in rows if "characterization" in r]
    lines = ["# Loft audio audit v1", "",
             f"{len({r['path'] for r in rows})} files, {len(rows)} audits including sections, "
             f"{sum(r['pass'] for r in rows)} cleared every Layer 1 gate. No listening sign-off.", "",
             "## Calibration", "",
             "Checks score analytical targets independently of safety. A clipped signal should fail delivery.",
             "The Poisson count tests both realized events and the population rate. Close pairs can merge.",
             "For exponential decay Q ≈ π f T60 / ln(1000). Case 7 needs two probes to test both targets.",
             "The sweep has equal power per bin below each cutoff, so centroid falls at half the cutoff rate.", "",
             "| Fixture | Metric | Target | Observed | Result |", "|---|---|---:|---:|---|"]
    for name, case in cal["cases"].items():
        for metric, check in case["checks"].items():
            target = number(check["predicted"])
            if check["criterion"] == "minimum":
                target = "≥"+target
            elif check["tolerance"]:
                target += " ± "+number(check["tolerance"])
            result = "OK" if check["pass_check"] else "**MISS**"
            lines.append(f"| {name} | {metric} | {target} | {number(check['measured'])} | {result} |")
    by_name = {r["label"]: r for r in measured}
    lines += ["", "## First-pass findings", "",
              "- The click landed at the exact sample. The Gaussian control tests slope and false alarms. "
              "Only interpret slope on broadband content. A near-pure sine still yields a slope from the numerical floor.",
              "- The 5 ms burst separation merges nearby arrivals. The slow resonator's intrinsic width "
              "is just 1.83 Hz, narrower than the 2 Hz native Welch bins. Zero padding helps interpolate "
              "crossings but cannot undo window broadening. Even the faster decay biases Q low.",
              "- During development, sparse crackle elicited a false 25 Hz pitch when a lag left one overlap silent. "
              "The F0 control above checks the correction. Attack now uses the first prominent crest because "
              "global thresholds spanned 11.8 s on the original 18 s montage."]
    for r in measured:
        for warning in r["warnings"]:
            lines.append(f"- **{r['label']}** {warning}. Compare adjacent programme sections before adjusting levels.")
    stems = [r for r in measured if Path(r["path"]).parent.name == "audio_3d_loft"]
    if stems:
        flags = sum(any("ringing=" in failure for failure in r["failures"]) for r in stems)
        lines.append(f"- Ringing flags **{flags}/{len(stems)} Loft stems**. This screen catches intentional "
                     "notes as well as possible modes. Check sustained lines in context before rejecting stems.")
    fits = [r for r in measured if r["characterization"]["fit_r2"] is not None]
    for r in sorted(fits, key=lambda r: r["characterization"]["fit_r2"])[:2]:
        c = r["characterization"]
        lines.append(f"- {r['label']} extrapolates {c['t60_s']:.2f} s of decay from "
                         f"{r['duration_s']:.2f} s of audio (R² {c['fit_r2']:.3f}). Inspect the envelope before use.")
    stromboli = by_name.get("stromboli_eruption_48k.wav")
    lava = by_name.get("lava_pops_48k.wav")
    if stromboli and lava:
        lines.append(f"- Stromboli carries {stromboli['bands_pct'][BANDS[0]]:.2f}% below 25 Hz and only "
                     f"{stromboli['bands_pct'][BANDS[5]]:.4f}% at 1.8–8 kHz. The large crackle delta below "
                     "uses a very small denominator. Matching infrasonic energy would conflict with Layer 1.")
        lines.append(f"- Lava pops has a detected burst count of {lava['characterization']['pressure_gt300hz']['burst_count']} "
                     f"over {lava['duration_s']} s. A high continuous bed raises the median threshold. "
                     "Do not interpret this count as the number of physical pops.")
    mux = by_name.get("3d-fdtd-seismic-volumetric.mp4")
    if mux:
        lines.append(f"- The AAC decode spans {mux['duration_s']} s including codec padding. Compare it with "
                     "the short source WAV. Only the 18 s WAV covers all three sections.")
    lines += ["", "## Delivery", "", "| File or interval | LUFS | Δ LU | dBTP | Crest dB | <25 % | Failures and warnings |",
              "|---|---:|---:|---:|---:|---:|---|"]
    for r in rows:
        fields = [r.get(k) for k in ("integrated_lufs", "lufs_delta_lu", "true_peak_dbtp", "active_crest_db")]
        fields.append(r.get("bands_pct", {}).get(BANDS[0]))
        status = ", ".join(r["failures"]+r["warnings"]) or "Pass"
        lines.append("| "+r["label"]+" | "+" | ".join(map(number, fields))+" | "+status+" |")
    lines += ["", "## Character", "",
              "| Clip | Attack ms | Centroid Hz | Drift Hz/s | 1.8–8k % | HF skew | Bursts/s | HNR dB | F0 Hz | CV % | T60 s | R² |",
              "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for r in measured:
        c = r["characterization"]
        high = c["pressure_gt300hz"] or {}
        fields = [c["attack_ms"], c["centroid_hz"], c["centroid_drift_hz_s"], c["bands_pct"][BANDS[5]],
                  high.get("skewness"), high.get("burst_rate_hz"), c["hnr_db"], c["f0_hz"], c["jitter_cv_pct"], c["t60_s"], c["fit_r2"]]
        lines.append("| "+r["label"]+" | "+" | ".join(map(number, fields))+" |")
    lines += ["", "## Active RMS matched comparisons", ""]
    for r in measured:
        if r.get("comparison"):
            comp = r["comparison"]
            lines += [f"**{r['label']} versus {Path(r['reference']).name}**", "",
                      f"Log-STFT distance {comp['log_stft_distance_db']:.2f} dB, onset envelope r "
                      f"{number(comp['envelope_correlation'])}. " + (", ".join(comp["summary"]) or "No supported ≥3 dB differences."),
                      "", "| Hz | <25 | 25–50 | 50–120 | 120–400 | 400–1800 | 1800–8000 | 8000+ |",
                      "|---|---:|---:|---:|---:|---:|---:|---:|",
                      "| Δ dB | "+" | ".join(f"{x:+.2f}" for x in comp["band_delta_db"].values())+" |", ""]
    chars = [r["characterization"] for r in measured]
    fits = [c["fit_r2"] for c in chars if c["fit_r2"] is not None]
    peaks = [p for c in chars for p in c["ringing_peaks"]]
    lines += ["## Reading the first pass", "",
              f"- Only {len(fits)} of {len(chars)} windows produced a decay estimate. {sum(x < .9 for x in fits)} "
              "fits have R² below 0.9. A fade or a gap between events can masquerade as reverberation.",
              f"- {sum(p['resolution_limited'] for p in peaks)} of {len(peaks)} active peaks hit the window resolution limit. "
              "Treat these Q values as lower estimates. Musical notes and engine orders can trigger ringing.",
              f"- {sum(c['f0_hz'] is not None for c in chars)} windows cleared pitch confidence. "
              "Engine sweeps and octave errors can inflate pitch CV. HNR is an autocorrelation proxy.",
              "- Burst counts depend on the bed level, 5 ms separation and the largest peak. "
              "Attack depends on crest selection and can collapse to zero for sharp fronts. Pressure moments include pauses.",
              "- Band deltas near silence and log distance above an AAC cutoff can be large with little absolute energy. "
              "The summary excludes bands below 0.01% on both sides. Envelope r compares only overlapping time.",
              "- A dash indicates an unavailable measurement. Section bounds are file-relative. Slew frames are relative to each audited interval."]
    if data["missing"]:
        lines += ["", "## Missing inputs", ""] + ["- "+p for p in data["missing"]]
    return "\n".join(lines)+"\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=OUT, help="Loft out directory")
    parser.add_argument("--cars", type=Path, default=CARS)
    args = parser.parse_args()
    folder = args.root/"audio_audit_validation"
    folder.mkdir(parents=True, exist_ok=True)
    cal = calibration()
    for name, case in cal["cases"].items():
        print(name, case["misses"] or "OK")
    data = corpus(args.root, args.cars)
    for name, value in [("calibration", cal), ("corpus", data)]:
        (folder/f"v1_{name}.json").write_text(json.dumps(value, indent=2, allow_nan=False)+"\n")
    (folder/"v1_report.md").write_text(report(cal, data))
    print(folder)


if __name__ == "__main__":
    main()
