# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Meters for the scored cut: `uv run --script meter.py WAV SPEC.json` prints JSON.
SPEC: {"segments": [{"name", "a", "b"}], "cuts": [{"name", "t"}], "onsets": [{"name", "t", "lo", "hi"}], "launch": {"a", "b"}}  (seconds)
 - per segment: integrated LUFS (tools/audio_qa/spectral_metrics), rms dBFS, sample peak, true peak, samples at full scale
 - per cut (and a control: the same window with a 0.005 step added at the cut): the clicks tools/audio_qa/math_critic.transients finds within 10 ms of the cut, in a 0.4 s window centred on it
   (math_critic runs on a whole file by CLI; its domain gates are for named scenes, so only its transient detector is called)
 - per onset: the first time in [t - 10 ms, t + 60 ms] that the 1 ms envelope of the band lo..hi (Hz) exceeds 5 x its loudest value in
   the 30 ms before the window (or an absolute floor), mono
 - launch: centre of the loudest 100 ms (hop 10 ms) of the mono mix in [a, b]
"""
import json, sys
from pathlib import Path
import numpy as np
from scipy import signal as sig, ndimage

QA = Path(__file__).resolve().parents[5] / "tools" / "audio_qa"
sys.path.insert(0, str(QA))
from spectral_metrics import Audio, decode_wav, integrated_lufs, true_peak, db  # noqa: E402
from math_critic import transients  # noqa: E402

RATE = 48000
audio = decode_wav(sys.argv[1])
x = audio.samples
spec = json.load(open(sys.argv[2]))
out = {"samples": int(len(x)), "seconds": len(x) / RATE, "segments": [], "cuts": [], "onsets": []}

for s in spec["segments"]:
    y = x[round(s["a"] * RATE):round(s["b"] * RATE)]
    rms = float(np.sqrt(np.mean(y ** 2)))
    out["segments"].append({"name": s["name"], "a": s["a"], "b": s["b"],
        "lufs": integrated_lufs(Audio(RATE, y)) if len(y) >= 0.4 * RATE else None,
        "rms_dbfs": db(rms), "peak_dbfs": db(float(np.abs(y).max())), "true_peak_dbtp": db(true_peak(Audio(RATE, y))),
        "full_scale_samples": int(np.sum(np.abs(y) >= 0.9999))})

for c in spec["cuts"]:
    k0 = round((c["t"] - 0.2) * RATE)
    y = x[k0:k0 + round(0.4 * RATE)]
    found = transients(y, RATE, False)["transient_groups"]
    near = [e for e in found if abs(e["t_s"] - 0.2) <= 0.010]
    # Control: the same detector on the same window with a 0.005 step added at the cut (a click a listener would hear). It must find it.
    z = y.copy(); z[len(z) // 2:] += 0.005
    ctl = [e for e in transients(z, RATE, False)["transient_groups"] if abs(e["t_s"] - 0.2) <= 0.010]
    out["cuts"].append({"name": c["name"], "t": c["t"], "groups_in_window": len(found), "groups_within_10ms": near, "control_step_0.005_found": len(ctl) > 0})

mono = x.mean(axis=1)
for o in spec["onsets"]:
    sos = sig.butter(4, (o["lo"], min(o["hi"], 0.45 * RATE)), btype="bandpass", fs=RATE, output="sos")
    k0 = max(0, round((o["t"] - 0.15) * RATE))
    seg = mono[k0:k0 + round(0.4 * RATE)]
    y = sig.sosfilt(sos, seg)
    env = np.sqrt(np.maximum(ndimage.uniform_filter1d(y ** 2, 48), 0))
    t0 = round(o["t"] * RATE) - k0
    base = env[max(0, t0 - round(0.040 * RATE)):max(1, t0 - round(0.010 * RATE))].max(initial=0)
    thr = max(5 * base, 3e-4)
    lo, hi = t0 - round(0.010 * RATE), t0 + round(0.060 * RATE)
    hit = np.flatnonzero(env[lo:hi] > thr)
    out["onsets"].append({"name": o["name"], "cue_t": o["t"], "audio_t": (k0 + lo + int(hit[0])) / RATE if len(hit) else None, "baseline": float(base), "threshold": float(thr)})

if "launch" in spec:
    a, b = round(spec["launch"]["a"] * RATE), round(spec["launch"]["b"] * RATE)
    best = (0.0, 0)
    for k in range(a, b - 4800, 480):
        r = float(np.sqrt(np.mean(mono[k:k + 4800] ** 2)))
        best = max(best, (r, k))
    out["launch"] = {"t": (best[1] + 2400) / RATE, "rms": best[0]}
print(json.dumps(out))
