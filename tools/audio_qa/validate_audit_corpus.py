#!/usr/bin/env python3
"""Rebuild Stage 2 calibration and real-asset evidence without modifying source media."""
import argparse
import json
from pathlib import Path

import numpy as np
from scipy import fft, signal

from audit_audio import audit_audio, audit_sections, load_any, compact
from characterize import BANDS, shared_modes, compare_to_reference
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
        row = audit_audio(Audio(RATE, x[:, None] if x.ndim == 1 else x), name, characterize=True)
        cases[name] = dict(checks=checks, audit=row)
        return row, row["characterization"]

    def check(metric, actual, target, tolerance=0, *, minimum=False):
        passed = actual == target
        if actual is not None and target is not None and not isinstance(target, str):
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
    check("RAP %", c["jitter_local_pct"], 0, .01)
    check("stationary", row["tones"][0]["kind"], "stationary_drone")
    check("HNR saturated", c["hnr_saturated"], True)
    check("slope", c["slope_db_oct"], None)

    # A linear filter preserves Gaussianity. A low-frequency shelf makes variance finite.
    f = fft.rfftfreq(6*RATE, 1/RATE)
    pink = fft.irfft(fft.rfft(rng.standard_normal(6*RATE))/np.sqrt(np.maximum(f, 20)))
    row, c = measure("Gaussian pink", pink*3)
    check("slope dB/oct", c["slope_db_oct"], float(-10*np.log10(2)), .25)
    check("skew", c["pressure_full"]["skewness"], 0, .1)
    check("excess kurtosis", c["pressure_full"]["excess_kurtosis"], 0, .15)
    check("ring peaks", len(row["tones"]), 0)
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

    check("HF bursts", c["pressure_gt300hz"]["burst_count"], 0)
    check("HF skew", c["pressure_gt300hz"]["skewness"], 0, .05)
    check("roughness", c["roughness_20_120hz"], 0, .001)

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
    check("time s", row["max_slew_frame"]/RATE, sample/RATE)
    gate(row, "click")

    # A single free decay cannot independently specify Q and T60.
    factor = np.pi*500/np.log(1000)
    def decay(seconds):
        return .5*np.exp(-np.log(1000)*t/seconds)*np.sin(2*np.pi*500*t)

    row, c = measure("500 Hz ring-down", decay(1.2))
    fast = audit_audio(Audio(RATE, decay(40/factor)[:, None]), "Q40", characterize=True)
    cases["500 Hz ring-down"]["q40_audit"] = fast
    for label, seconds, metrics in [("slow", 1.2, c), ("fast", 40/factor, fast["characterization"])]:
        peak = next((p for p in (row if label == "slow" else fast)["tones"] if abs(p["hz"]-500) <= 10), {})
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
    adversarial(measure, check, cases, rng, pink)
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
        profile = ("engine" if path.parent == cars else "ambient" if "caldera" in path.name
                   else "voice" if path.name.startswith(("opera", "human", "gorilla")) else "blast")
        row = audit_audio(audio, path.name, characterize=True, profile=profile,
                          reference=load_any(ref) if ref and ref.is_file() else None)
        if ref:
            row["reference"] = str(ref)
        rows.append(dict(path=str(path), **row))
        if path == full:
            rows.extend(dict(path=str(path), **section) for section in
                        audit_sections(audio, path.name, SECTIONS, characterize=True, profile=profile))
    stems = [r for r in rows if Path(r["path"]).parent.name == "audio_3d_loft"]
    return dict(rows=rows, missing=missing, shared_modes=shared_modes(stems))


def number(x):
    if isinstance(x, str):
        return x
    if isinstance(x, bool):
        return "yes" if x else "no"
    if isinstance(x, int):
        return str(x)
    return "—" if x is None else f"{x:.5g}"


def adversarial(measure, check, cases, rng, pink):
    def mono(x):
        return Audio(RATE, x[:, None])

    def probe(x, key):
        row = audit_audio(mono(x), key, characterize=True)
        list(cases.values())[-1][key] = row
        return row

    # Keep a pilot at time zero so active trimming cannot perform the alignment.
    burst = rng.normal(0, .1, RATE//5)*np.hanning(RATE//5)
    a = np.zeros(RATE)
    b = a.copy()
    a[:960] = b[:960] = .005*np.sin(2*np.pi*500*np.arange(960)/RATE)
    a[4800:14400] = b[26400:36000] = burst
    row, _ = measure("Time-shifted reference", a)
    comp = row["comparison"] = compare_to_reference(mono(a), mono(b), "style")
    check("lag ms", comp["best_lag_ms"], 450, 10)
    check("envelope r", comp["envelope_correlation"], .99, minimum=True)
    check("distance dB", comp["log_stft_distance_db"], 0, .05)
    check("max band delta", max(map(abs, comp["band_delta_db"].values())), 0, .1)

    noise = pink[:5*RATE].copy()
    noise *= .1/noise.std()
    clicked = noise.copy()
    clicked[111216] += .4
    row, c = measure("Pink noise + single click", clicked)
    check("click frame", row["click_frame"], 111216)
    check("peaks", len(row["tones"]), 0)
    check("slope", c["slope_db_oct"], -3.01, .25)
    check("HF bursts", c["pressure_gt300hz"]["burst_count"], 1)
    check("T60", c["t60_s"], None)

    t = np.arange(3*RATE)/RATE
    chord = sum(.08*np.sin(2*np.pi*hz*k*t)/k for hz in (261.626, 329.628, 391.995)
                for k in range(1, 8))
    row, _ = measure("Chord, hum and feedback comb", chord)
    check("harmonic triad", bool(row["tones"]) and all(p["kind"] == "harmonic" for p in row["tones"]), True)
    hum = probe(noise[:len(t)]*.2+.02*10**(.75)*np.sqrt(2)*np.sin(2*np.pi*60*t), "hum")
    check("stationary hum Hz", next((p["hz"] for p in hum["tones"] if p["kind"] == "stationary_drone"), None), 60, .5)
    comb = np.zeros_like(t)
    comb[::624] = .6*.92**np.arange(len(comb[::624]))
    modes = probe(comb, "comb")["tones"]
    check("comb modes", len(modes), 3, minimum=True)
    orders = np.array([p["hz"]*.013 for p in modes])
    check("comb grid error Hz", float(abs(orders-np.rint(orders)).max(initial=0)/.013), 0, 1)
    errors = [abs((p["q_est"] or 0)*(-np.log(.92))/(np.pi*p["hz"]*.013)-1) for p in modes]
    check("max comb Q relative error", max(errors, default=None), 0, .15)

    t = np.arange(5*RATE)/RATE
    bed = .25*(np.sin(2*np.pi*30*t)+np.sin(2*np.pi*55*t))
    x = bed.copy()
    # Conditional Poisson process, no minimum separation.
    for at in rng.integers(0, len(t)-96, 25):
        x[at:at+96] += .126*np.hanning(96)*np.sin(2*np.pi*rng.uniform(2500, 6000)*t[:96])
    row, c = measure("HF bursts over sub-bass", x)
    check("bursts", c["pressure_gt300hz"]["burst_count"], 25, 2)
    check("bed only", probe(bed, "bed")["characterization"]["pressure_gt300hz"]["burst_count"], 0)

    t = np.arange(8*RATE)/RATE
    x = signal.sosfilt(signal.butter(4, (100, 3000), "bandpass", fs=RATE, output="sos"),
                       .2*rng.normal(size=len(t)))*10**(.2*np.sin(2*np.pi*.5*t))
    x[-2400:] *= np.linspace(1, 0, 2400)
    _, c = measure("Continuous fluctuating bed", x)
    check("T60", c["t60_s"], None)
    check("R²", c["fit_r2"], None)

    t = np.arange(4*RATE)/RATE
    for seconds in [1.2, 2.5]:
        x = .5*np.exp(-np.log(1000)*t/seconds)*np.sin(2*np.pi*500*t)
        row = measure("High-Q ring-down with quiet tail", x)[0] if seconds == 1.2 else probe(x, "long")
        c = row["characterization"]
        q = np.pi*500*seconds/np.log(1000)
        check(f"{seconds}s T60", c["t60_s"], seconds, .02*seconds)
        check(f"{seconds}s Q", row["tones"][0]["q_est"], q, .05*q)
        check(f"{seconds}s HNR", c["hnr_db"], 50, minimum=True)
        check(f"{seconds}s subnormals", row["subnormal_samples"], 0)

    freq = 220*2**(t/4+.5/12*np.sin(2*np.pi*5.5*t))
    _, c = measure("Vibrato glide and jitter", .3*np.sin(2*np.pi*np.cumsum(freq)/RATE))
    check("glide RAP %", c["jitter_local_pct"], 0, .2)
    check("span st", c["pitch_span_semitones"], 12, .5)
    # Set the realized RAP, not the standard deviation of the periods.
    periods = rng.normal(size=850)
    # Gaussian 1% period SD has an expected RAP of sqrt(4/(3π)) percent.
    jittered = np.zeros_like(t)
    jittered[np.rint(np.cumsum((1+.01*periods)*RATE/220)).astype(int)] = .3
    check("1% period SD, RAP %", probe(jittered, "jitter")["characterization"]["jitter_local_pct"],
          float(np.sqrt(4/(3*np.pi))), .15)
    periods *= .01/np.mean(abs(periods[1:-1]-np.convolve(periods, np.ones(3)/3, "valid")))
    impulses = np.zeros_like(t)
    impulses[np.rint(np.cumsum((1+periods)*RATE/220)).astype(int)] = .3
    check("pulse RAP %", probe(impulses, "pulse")["characterization"]["jitter_local_pct"], 1, .25)

    row, _ = measure("Clean 12 kHz and AAC cutoff", 10**(-3/20)*np.sin(2*np.pi*12000*t))
    check("clicks", row["click_count"], 0)
    spectrum = fft.rfft(noise)
    spectrum[fft.rfftfreq(len(noise), 1/RATE) > 16000] = 0
    comp = row["comparison"] = compare_to_reference(mono(fft.irfft(spectrum)), mono(noise), "style")
    check("cutoff excluded", ">16 kHz" in comp["uninformative"], True)
    check("max band delta", max(map(abs, comp["band_delta_db"].values())), 0, .2)

    other = fft.irfft(fft.rfft(rng.normal(size=len(noise)))/np.sqrt(np.maximum(20, fft.rfftfreq(len(noise), 1/RATE))))
    wide = np.column_stack((noise, .1*other/other.std()))
    narrow = signal.lfilter(*signal.iirpeak(1000, 10, fs=RATE), noise)
    narrow *= .1/narrow.std()
    row, _ = measure("Narrow anti-phase and wide stereo", wide+np.column_stack((narrow, -narrow)))
    check("notch dB", row["stereo"]["mono_fold_notch_db"], 15, minimum=True)
    wide_row = audit_audio(Audio(RATE, wide), "wide")
    cases["Narrow anti-phase and wide stereo"]["wide"] = wide_row
    check("wide loss dB", wide_row["stereo"]["mono_fold_notch_db"], 3, .8)
    check("wide mono failures", any("mono_notch" in s for s in wide_row["failures"]), False)


def scoreboard(old, new, baseline, cases):
    def value(cal, name, metric):
        return cal[name]["checks"][metric]["measured"]

    lines = ["| Measurement | v1 | v2 |", "|---|---:|---:|"]
    def score(name, a, b):
        lines.append(f"| {name} | {number(a)} | {number(b)} |")

    for case, key in [("500 Hz ring-down", "slow Q"), ("500 Hz ring-down", "fast Q"),
                      ("440 Hz sine", "HNR dB"), ("Poisson asymmetric N-waves", "events vs emitted"),
                      ("Gaussian pink", "slope dB/oct"), ("Receding 4 kHz to 400 Hz", "drift Hz/s")]:
        score(f"{case} · {key}", *(value(v, case, key) for v in (baseline, cases)))
    for key in ("burst_count", "skewness", "excess_kurtosis"):
        score("18 + 80 Hz · HF "+key, *(v["18 + 80 Hz"]["audit"]["characterization"]["pressure_gt300hz"][key]
                                          for v in (baseline, cases)))
    score("Q40 subnormal count", *(v["500 Hz ring-down"]["q40_audit"]["subnormal_samples"]
                                   for v in (baseline, cases)))
    score("Tone slope dB/oct", *(v["440 Hz sine"]["audit"]["characterization"]["slope_db_oct"]
                                 for v in (baseline, cases)))
    score("Sole click frame", baseline["Single click"]["audit"]["max_slew_frame"],
          cases["Single click"]["audit"]["click_frame"])
    for label, func in [
        ("Passed rows including sections", lambda r: r["pass"]),
        ("3D hard ringing failures", lambda r: r["label"].endswith("_3d.wav") and any("ringing=" in x for x in r["failures"])),
        ("Hard crest failures", lambda r: any(x.startswith("crest=") for x in r["failures"])),
        ("Hard slew or click failures", lambda r: any(x.startswith(("max_slew=", "click=")) for x in r["failures"])),
        ("True peak failures", lambda r: any(x.startswith("true_peak=") for x in r["failures"])),
        ("Flat-top failures", lambda r: r["flat_top_runs"] > 0),
        ("Infrasound failures", lambda r: any(x.startswith("infrasound") for x in r["failures"])),
        ("T60 fits", lambda r: r["characterization"]["t60_s"] is not None),
        ("T60 exceeding 2× duration", lambda r: (r["characterization"]["t60_s"] or 0) > 2*r["duration_s"]),
        ("T60 with R² below .9", lambda r: (r["characterization"]["fit_r2"] or 1) < .9)]:
        score(label, *(sum(map(func, v)) for v in (old, new)))
    score("Roughness definitions", 2, 1)

    def overlap(rows):
        count = 0
        for row in rows:
            if not row["label"].endswith("_3d.wav"):
                continue
            peaks = row["tones"] if "tones" in row else (
                row["characterization"]["ringing_peaks"] + row["tail_ringing_peaks"])
            count += any(680 <= p["hz"] <= 725 for p in peaks)
        return count

    score("3D stems with a 680–725 Hz peak", overlap(old), overlap(new))
    for a, b in zip(old, new):
        name = b["label"]
        ca, cb = a["characterization"], b["characterization"]
        if name.startswith(("gorilla_growl_3d", "rock_crumble")):
            score(name+" · roughness (v1 bank / broadband)",
                  f"{a['modulation_roughness_20_120hz']:.3f} / {ca['modulation']['20_120hz']:.3f}",
                  cb["roughness_20_120hz"])
        if name.endswith("[0-5s]"):
            score("Serenity opening mono loss dB", a["mono_fold_notch_db"], b["stereo"]["mono_fold_notch_db"])
        if name.startswith(("before-whirr", "3d-fdtd-seismic-takeoff-5s")):
            score(name+" · drone index", None, cb["drone_index"])
        if name.startswith(("lava_pops", "3d-fdtd-seismic-takeoff")):
            for k in ("burst_count", "burst_rate_hz"):
                score(name+" · "+k, ca["pressure_gt300hz"][k], cb["pressure_gt300hz"][k])
        if name.startswith(("analog_", "drift_", "stromboli")):
            score(name+" · T60 s", ca["t60_s"], cb["t60_s"])
        if name.startswith(("opera_", "human_")):
            score(name+" · global CV → local RAP %", ca["jitter_cv_pct"], cb["jitter_local_pct"])
        if name.endswith("full18s.wav"):
            score("Serenity attack ms", ca["attack_ms"], cb["attack_ms"])
            score("Serenity automatic Δ3s LU", None, b["max_st_jump_lu"])
            score("Serenity LRA LU", None, b["lra_lu"])
        if b.get("comparison"):
            for k in ("log_stft_distance_db", "envelope_correlation"):
                score(name+" · "+k, a["comparison"][k], b["comparison"][k])
            for k in BANDS:
                score(name+" · Δ "+k, a["comparison"]["band_delta_db"][k], b["comparison"]["band_delta_db"].get(k))
    return lines


def report(cal, data, folder):
    rows = data["rows"]
    cases = cal["cases"]
    checks = [c for case in cases.values() for c in case["checks"].values()]
    lines = ["# Loft audio audit v2", "",
             f"{len(cases)} fixture families, {sum(c['pass_check'] for c in checks)}/{len(checks)} checks passed. "
             f"{len({r['path'] for r in rows})} files, {len(rows)} rows, {len(data['missing'])} missing inputs. "
             "No listening sign-off.", "", "## v1 vs v2 empirical scoreboard", "",
             "A dash means unavailable or excluded. Advisory changes explain some of the increased pass count. "
             "A warning is still worth auditioning. The 3 s jump and the manual section delta use different windows.", ""]
    if all((folder/f"v1_{k}.json").exists() for k in ("calibration", "corpus")):
        old = {r["label"]: r for r in json.loads((folder/"v1_corpus.json").read_text())["rows"]}
        matched = [r for r in rows if r["label"] in old]
        baseline = json.loads((folder/"v1_calibration.json").read_text())["cases"]
        lines += scoreboard([old[r["label"]] for r in matched], matched, baseline, cases)
    else:
        lines.append("No v1 JSON baseline in this directory.")
    lines += ["", "## Shared cavity candidates in 3D stems", "",
              "Recurrence across files supports investigation. Source, room and grid contributions remain unresolved.", ""]
    members = {stem for group in data["shared_modes"] if 680 <= group["hz"] <= 725 for stem in group["stems"]}
    lines += [f"The 680–725 Hz groups cover {len(members)} distinct stems. Membership can overlap.", ""]
    for group in data["shared_modes"]:
        lines.append(f"- {group['hz']:g} Hz across {len(group['stems'])} stems — "+", ".join(group["stems"]))
    lines += ["", "## Calibration", "", "| Fixture | Metric | Target | Observed | Result |", "|---|---|---:|---:|---|"]
    for name, case in cases.items():
        for metric, c in case["checks"].items():
            target = number(c["predicted"])
            if c["criterion"] == "minimum":
                target = "≥"+target
            elif c["tolerance"]:
                target += " ± "+number(c["tolerance"])
            result = "OK" if c["pass_check"] else "**MISS**"
            lines.append(f"| {name} | {metric} | {target} | {number(c['measured'])} | {result} |")
    lines += ["", "## Delivery and character", "",
              "| Clip | dBTP | LUFS | Δ section LU | <25 % | Drone | Bursts/s | T60 s | Safety | Warnings |",
              "|---|---:|---:|---:|---:|---:|---:|---:|---|---|"]
    for r in rows:
        c = r["characterization"]
        fields = [r["true_peak_dbtp"], r["integrated_lufs"], r.get("lufs_delta_lu"), r["bands_pct"][BANDS[0]],
                  c["drone_index"], c["pressure_gt300hz"]["burst_rate_hz"], c["t60_s"]]
        lines.append("| "+r["label"]+" | "+" | ".join(map(number, fields))+" | "+
                     (", ".join(r["failures"]) or "Pass")+" | "+", ".join(r["warnings"])+" |")
    lines += ["", "## Reference advice", ""]
    for r in rows:
        if comp := r.get("comparison"):
            lines.append(f"- {r['label']} vs {Path(r['reference']).name} [{comp['mode']}] — "+
                         (", ".join(comp["summary"]) or "No supported ≥3 dB differences")+
                         ". "+(comp["ref_safety_note"] or "Full bandwidth retained."))
    lines += ["", "Burst counts measure detected HF onsets. Physical pop counts are unknown. "
              "RAP measures local period variation. HNR is a periodicity estimate. "
              "The quiet-tail Q targets follow π f T60 / ln(1000)."]
    return "\n".join(lines)+"\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=OUT)
    parser.add_argument("--cars", type=Path, default=CARS)
    args = parser.parse_args()
    folder = args.root/"audio_audit_validation"
    folder.mkdir(parents=True, exist_ok=True)
    cal = calibration()
    for name, case in cal["cases"].items():
        print(name, {k: case["checks"][k] for k in case["misses"]} or "OK", flush=True)
    data = corpus(args.root, args.cars)
    for name, value in [("calibration", cal), ("corpus", data)]:
        (folder/f"v2_{name}.json").write_text(json.dumps(compact(value), separators=(",", ":"), allow_nan=False)+"\n")
    (folder/"v2_report.md").write_text(report(cal, data, folder))
    print(folder)
    if data["missing"] or any(case["misses"] for case in cal["cases"].values()):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
