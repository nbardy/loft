# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Meter the rendered score and decoded movies. References are comparisons, never gates."""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
from scipy import signal

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "audio_qa"))
from math_critic import stereo_metrics, transients
from spectral_metrics import Audio, band_shares, comparison_sheet, db, decode_aac, decode_wav, measure

RATE = 48000
LENGTH = 18 * RATE
CUES = {"chamber": (0, 3), "throat": (3, 6), "iris": (6, 9), "escape": (9, 12.55),
        "hush": (12.55, 12.95), "jump": (13, 14.3), "wake": (14.3, 18)}


def profile(audio):
    x = audio.samples
    rms = np.sqrt(np.mean(x**2))
    # A stationary hiss and a string of separate impacts can have identical
    # band power. Compare the loudest 5 ms with the full high-band RMS.
    sos = signal.butter(3, (1800, 8000), fs=audio.rate, btype="bandpass", output="sos")
    high = signal.sosfiltfilt(sos, x, axis=0)
    step = round(audio.rate * .005)
    power = np.mean(high[:len(high)//step*step].reshape(-1, step, x.shape[1])**2, axis=(1, 2))
    return dict(rms_dbfs=db(rms), crest_db=db(np.max(abs(x))/rms) if rms else None,
                mono_rms_dbfs=db(np.sqrt(np.mean(x.mean(axis=1)**2))),
                burst_db=db(np.sqrt(power.max()/power.mean())) if power.mean() else None,
                band_percent=np.round(100*band_shares(audio), 3).tolist(),
                **stereo_metrics(x, audio.rate))


def check(path, score):
    if score is None:
        audio = decode_wav(path)
    else:
        audio, stream = decode_aac(path)
        if abs(float(stream["start_time"])) > 1/RATE or abs(float(stream["duration"])-18) > 1/RATE:
            raise ValueError(f"{path} has shifted or truncated audio")
    x = audio.samples
    # AAC decoders can retain one trailing partial frame of encoder padding.
    if (audio.rate != RATE or x.shape[1] != 2 or not np.isfinite(x).all()
            or not 0 <= len(x)-LENGTH <= (1023 if score is not None else 0)):
        raise ValueError(f"{path} must contain 18 seconds of finite 48 kHz stereo")
    audio = Audio(RATE, x[:LENGTH])
    m = measure(audio)
    m["decoded_frames"] = len(x)
    m["hf_click_groups"] = transients(audio.samples, RATE, False)["hf_click_groups"]
    m["cues"] = {name: profile(Audio(RATE, x[round(a*RATE):round(b*RATE)]))
                 for name, (a, b) in CUES.items()}
    checks = {
        "true_peak": m["true_peak_dbtp"] is not None and m["true_peak_dbtp"] <= -1,
        "dc": max(map(abs, m["dc_offset"])) < .002,
        "slew": m["max_step"] <= .24,
        "flat_tops": not m["flat_top_samples"],
        "subnormals": not m["subnormal_samples"],
        "hf_clicks": m["hf_click_groups"] <= 1,
        "stereo": m["lr_correlation"] is not None and .2 <= m["lr_correlation"] <= .992,
    }
    # A whole-film average hides a transient cancellation while the listener
    # passes the port. The hush and decaying score tail are not driven cues.
    for cue in ("chamber", "throat", "iris", "escape", "jump"):
        c = m["cues"][cue]
        checks[cue + "_crest"] = c["crest_db"] is not None and 7 <= c["crest_db"] <= 16
        checks[cue + "_stereo"] = c["stereo_corr"] is not None and c["stereo_corr"] >= .2
        checks[cue + "_mono"] = (c["mono_fold_max_notch_db"] or 0) <= 10
    if score is not None:
        # Start-time metadata alone cannot reveal a misplaced or stale score.
        m["per_ear_waveform_match"] = [float(np.corrcoef(l, r)[0, 1])
                                      for l, r in zip(score.samples.T, audio.samples.T)]
        checks["waveform_match"] = all(c >= .95 for c in m["per_ear_waveform_match"])
    m["failed_checks"] = [key for key, passed in checks.items() if not passed]
    m["passed"] = not m["failed_checks"]
    return audio, m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("score", type=Path)
    parser.add_argument("movies", type=Path, nargs="*")
    parser.add_argument("--reference", type=Path, action="append", default=[])
    parser.add_argument("--sheet", type=Path)
    args = parser.parse_args()
    score, stats = check(args.score, None)
    delivery = {str(args.score): stats}
    for movie in args.movies:
        _, delivery[str(movie)] = check(movie, score)
    columns = [(args.score.stem, score)]
    refs = {}
    for path in args.reference:
        sample = decode_wav(path)
        refs[str(path)] = profile(sample)
        columns.append((f"{path.parent.name} / {path.stem}", sample))
    if args.sheet:
        args.sheet.parent.mkdir(parents=True, exist_ok=True)
        comparison_sheet(args.sheet, columns)
    print(json.dumps(dict(delivery=delivery, references=refs), indent=2, allow_nan=False))
    return 0 if all(item["passed"] for item in delivery.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
