# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Measure the alien engines' stems and mixes: what PREDICTIONS.md said, as numbers.

  uv run analyze.py stems ALIEN_OUT            stems/*.wav32f -> measure.json, spec/NAME.webp
  uv run analyze.py mixes ALIEN_OUT NAME ...   NAME.wav (the 18 s film mixes) -> mixes.json

Bands are shares of the energy of (L + R) / 2 over 0 to 6 s. "Laptop" is everything above 150 Hz against the whole.
"""
import json
import sys
from pathlib import Path

import numpy as np
from scipy import signal

RATE = 48000
BANDS = (("20-60", 20, 60), ("60-120", 60, 120), ("120-400", 120, 400), ("above 400", 400, 24000))


def wav32f(path):
    b = Path(path).read_bytes()
    at = 12
    while b[at:at + 4] != b"data":
        at += 8 + int.from_bytes(b[at + 4:at + 8], "little")
    return np.frombuffer(b, dtype="<f4", offset=at + 8).reshape(-1, 2).astype(np.float64)


def wav16(path):
    b = Path(path).read_bytes()
    return np.frombuffer(b, dtype="<i2", offset=44).reshape(-1, 2).astype(np.float64) / 32768


def db(x):
    return float(20 * np.log10(max(float(x), 1e-12)))


def rms(x):
    return float(np.sqrt(np.mean(np.square(x)))) if len(x) else 0.0


def spectrum(mono, a, b):
    seg = mono[int(a * RATE):int(b * RATE)]
    p = np.abs(np.fft.rfft(seg * np.hanning(len(seg)))) ** 2
    return np.fft.rfftfreq(len(seg), 1 / RATE), p


def shares(mono, a=0.0, b=6.0):
    f, p = spectrum(mono, a, b)
    e = [p[(f >= lo) & (f < hi)].sum() for _, lo, hi in BANDS]
    total = sum(e) or 1e-30
    whole = p[f >= 20].sum() or 1e-30
    out = {name: round(100 * v / total, 1) for (name, _, _), v in zip(BANDS, e)}
    out["laptop_db"] = round(10 * np.log10(max(p[f >= 150].sum() / whole, 1e-30)), 1)
    out["above_1k_db"] = round(10 * np.log10(max(p[f >= 1000].sum() / whole, 1e-30)), 1)
    # Noise-likeness of 400 Hz to 8 kHz, on a 1/3-octave-smoothed spectrum: 1 is white noise, near 0 is lines.
    sel = (f >= 400) & (f < 8000)
    band = p[sel]
    if band.sum() / whole > 1e-4:
        frames = signal.stft(mono[int(a * RATE):int(b * RATE)], RATE, nperseg=4096, noverlap=3072)[2]
        q = np.mean(np.abs(frames) ** 2, axis=1)
        ff = np.fft.rfftfreq(4096, 1 / RATE)
        q = q[(ff >= 400) & (ff < 8000)]
        out["flatness_400_8k"] = round(float(np.exp(np.mean(np.log(q + 1e-30))) / np.mean(q)), 3)
    else:
        out["flatness_400_8k"] = None
    return out


def envelope(mono, step=0.25, end=6.5):
    return [round(db(rms(mono[int(a * RATE):int((a + step) * RATE)])), 1) for a in np.arange(0, end, step)]


def loudest(mono, a=0.0, b=6.0, width=0.1):
    n, hop, best = int(width * RATE), int(0.01 * RATE), (0.0, 0.0)
    for at in range(int(a * RATE), int(b * RATE) - n, hop):
        r = rms(mono[at:at + n])
        if r > best[0]:
            best = (r, (at + n / 2) / RATE)
    return {"rms": best[0], "t": round(best[1], 3)}


def tick_lines(mono, end=6.0):
    """Worst excess of a line at 96 Hz or a multiple over the median of its neighbours, in any half second."""
    worst = {"db": -99.0}
    for a in np.arange(0, end - 0.5 + 1e-9, 0.25):
        seg = mono[int(a * RATE):int((a + 0.5) * RATE)]
        p = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 1 << 16)) ** 2
        f = np.fft.rfftfreq(1 << 16, 1 / RATE)
        for hz in (96, 192, 288, 384, 480):
            line = p[(f > hz - 2) & (f < hz + 2)].max()
            near = np.median(p[((f > hz - 14) & (f < hz - 5)) | ((f > hz + 5) & (f < hz + 14))])
            if p.max() > 0 and line > 1e-4 * p.max():
                d = 10 * np.log10(line / max(near, 1e-30))
                if d > worst["db"]:
                    worst = {"db": round(float(d), 1), "hz": hz, "t": float(a)}
    return worst


def peak_hz(mono, a, b, lo=20, hi=400):
    f, p = spectrum(mono, a, b)
    sel = (f >= lo) & (f <= hi)
    return round(float(f[sel][np.argmax(p[sel])]), 1)


def spectrogram(mono, path, title, end=6.5):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from PIL import Image
    f, t, s = signal.spectrogram(mono[:int(end * RATE)], RATE, nperseg=8192, noverlap=8192 - 256, window="hann")
    sel = (f >= 20) & (f <= 2000)
    level = 10 * np.log10(s[sel] + 1e-20)
    top = level.max()
    fig, ax = plt.subplots(figsize=(9, 3.2), dpi=110)
    ax.pcolormesh(t, f[sel], level, vmin=top - 70, vmax=top, shading="auto", cmap="magma", rasterized=True)
    ax.set_yscale("log")
    ax.set_ylim(20, 2000)
    ax.set_yticks([20, 40, 60, 120, 150, 400, 1000, 2000], ["20", "40", "60", "120", "150", "400", "1k", "2k"])
    ax.axhline(150, color="#ffffff", lw=0.5, alpha=0.5)
    ax.set_xlabel("film time, s")
    ax.set_ylabel("Hz")
    ax.set_title(title, fontsize=10, loc="left")
    fig.tight_layout()
    png = Path(path).with_suffix(".png")
    fig.savefig(png)
    plt.close(fig)
    Image.open(png).save(path, "WEBP", quality=95)
    png.unlink()


def events(path):
    words = np.array(json.loads(Path(path).read_text()), dtype=np.float32).view(np.uint32).reshape(-1, 16)
    rows = words.view(np.float32)
    kind = words[:, 13] & 255
    strike = (kind == 1) & (rows[:, 2] < 50)       # an ember on the glass; a flash's kick is logged at z = 100 m
    return {"strikes": [(int(words[i, 12]), float(rows[i, 3]), float(rows[i, 7])) for i in np.nonzero(strike)[0]],
            "kicks": int(((kind == 1) & (rows[:, 2] >= 50)).sum()), "flashes": int((kind == 10).sum())}


def stems(out):
    out = Path(out)
    st = out / "stems"
    (out / "spec").mkdir(exist_ok=True)
    x = {p.name[:-7]: wav32f(p) for p in sorted(st.glob("*.wav32f"))}
    n = min(len(v) for v in x.values())
    x = {k: v[:n] for k, v in x.items()}
    mono = {k: v.mean(axis=1) for k, v in x.items()}
    # The fire roar alone: the opening's stem less the glass struck by the same embers.
    for shell in ("crystal", "bright"):
        if f"fire-{shell}" in x and f"shell-{shell}" in x:
            x[f"fire-alone-{shell}"] = x[f"fire-{shell}"] - x[f"shell-{shell}"]
            mono[f"fire-alone-{shell}"] = x[f"fire-alone-{shell}"].mean(axis=1)
    report = {"stems": {}, "checks": {}}
    for name, m in mono.items():
        if name.startswith("check"):
            continue
        r = shares(m)
        r["rms_0_6"] = rms(m[:6 * RATE])
        r["peak_0_6"] = float(np.abs(m[:6 * RATE]).max())
        r["crest_0_6_db"] = round(db(r["peak_0_6"] / max(r["rms_0_6"], 1e-12)), 1)
        r["envelope_250ms_db"] = envelope(m)
        r["loudest_100ms"] = loudest(m)
        r["tick_line"] = tick_lines(m)
        r["stereo_corr_0_6"] = round(float(np.corrcoef(x[name][:6 * RATE, 0], x[name][:6 * RATE, 1])[0, 1]), 4)
        r["rms_after_6"] = rms(m[6 * RATE:])
        report["stems"][name] = r
        spectrogram(m, out / "spec" / f"{name}.webp", name)
    marks = report["marks"] = {}
    if "dive" in mono:
        d = mono["dive"]
        marks["dive_peak_hz"] = {str(t): peak_hz(d, t - 0.03, t + 0.03, 30, 400) for t in (3.96, 4.0, 4.1, 4.2, 4.3, 4.5, 5.0)}
        marks["dive_rms_before_first_ring_db"] = round(db(rms(d[:int(0.75 * RATE)])), 1)
    if "horn" in mono:
        h = mono["horn"]
        marks["horn_note_hz"] = {str(t): peak_hz(h, t - 0.25, t + 0.25, 35, 60) for t in (0.5, 2.0, 4.25, 5.75)}
        marks["horn_rise_db"] = round(db(rms(h[int(5.5 * RATE):6 * RATE]) / max(rms(h[:int(0.25 * RATE)]), 1e-12)), 1)
        marks["horn_ring_over_gap_db"] = round(db(rms(h[int(3.93 * RATE):int(4.6 * RATE)]) / rms(h[int(2.5 * RATE):int(3.5 * RATE)])), 1)
    if "bottle" in mono:
        e = report["stems"]["bottle"]["envelope_250ms_db"]
        marks["bottle_blow_over_first_750ms_db"] = round(max(e[15], e[16]) - float(np.mean(e[:3])), 1)
        marks["bottle_first_blow_under_second_db"] = round(max(e[15], e[16]) - max(e[3], e[4]), 1)
    for shell in ("crystal", "bright"):
        if f"beat-{shell}" in mono:
            bm = mono[f"beat-{shell}"]
            f, p = spectrum(bm, 4.5, 6.0)
            sel = (f >= 25) & (f <= 250)
            top = np.argsort(p[sel])[::-1]
            lines = []
            for i in top:
                hz = float(f[sel][i])
                if all(abs(hz - l) > 4 for l in lines):
                    lines.append(round(hz, 1))
                if len(lines) == 6:
                    break
            e = report["stems"][f"beat-{shell}"]["envelope_250ms_db"]
            marks[f"beat_{shell}"] = {"strongest_lines_hz_4.5_6s": lines, "rms_before_first_strike_db": round(db(rms(bm[:int(0.9 * RATE)])), 1),
                                      "step_at_ring_db": round(max(e[17:19]) - float(np.mean(e[12:15])), 1), "at_5.5_under_peak_db": round(max(e[17:19]) - e[22], 1)}
    c = report["checks"]
    if "check-sum" in x:
        parts = x["shell-crystal"] + x["bottle"] + x["dive"] + x["horn"] + x["beat-crystal"]
        c["together_minus_sum_db"] = round(db(rms((x["check-sum"] - parts)[:6 * RATE]) / rms(x["check-sum"][:6 * RATE])), 1)
    if "check-repeat" in x:
        c["repeat_identical"] = bool((st / "check-repeat.wav32f").read_bytes() == (st / "horn.wav32f").read_bytes())
    ring = st / "check-sum-ring.f32"
    if ring.exists():
        w = np.fromfile(ring, dtype=np.uint32).reshape(-1, 152, 4)
        c["strikes_dropped_by_ring"] = int(w[-1, :, 3].sum())
    old = Path(out).parent / "use2" / "crystal-events.json"
    if old.exists() and (st / "shell-crystal-events.json").exists():
        mine = [s for s in events(st / "shell-crystal-events.json")["strikes"] if 0 <= s[1] < 6]
        theirs = [s for s in events(old)["strikes"] if 0 <= s[1] < 6]
        c["strikes_0_6"] = {"mine": len(mine), "opening": len(theirs), "identical_rows": sum(a == b for a, b in zip(mine, theirs))}
    for name in ("bottle", "shell-crystal"):
        if (st / f"{name}-events.json").exists():
            e = events(st / f"{name}-events.json")
            c[f"{name}_log"] = {"kicks": e["kicks"], "flashes": e["flashes"], "strikes": len(e["strikes"])}
    (out / "measure.json").write_text(json.dumps(report, indent=1))
    for name, r in report["stems"].items():
        print(f"{name:20s} " + " ".join(f"{r[b[0]]:5.1f}" for b in BANDS) + f"  laptop {r['laptop_db']:6.1f}  >1k {r['above_1k_db']:6.1f}  flat {r['flatness_400_8k']}  crest {r['crest_0_6_db']}  hit {r['loudest_100ms']['t']}  tick {r['tick_line']}")
    print(json.dumps(marks, indent=1))
    print(json.dumps(c, indent=1))


def mixes(out, names):
    """The film mixes as a small speaker gives them: 4th-order high-pass at 150 Hz."""
    out = Path(out)
    sos = signal.butter(4, 150, fs=RATE, btype="highpass", output="sos")
    kpre = signal.butter(2, 38, fs=RATE, btype="highpass", output="sos")   # a plain stand-in for K-weighting's low cut
    report = {}
    for name in names:
        x = wav16(out / f"{name}.wav")
        m = x.mean(axis=1)
        lap = signal.sosfilt(sos, m)
        row = {"bands_0_6": shares(m), "level_0_6_dbfs": round(db(rms(m[:6 * RATE])), 1), "laptop_level_0_6_dbfs": round(db(rms(lap[:6 * RATE])), 1)}
        for label, sig in (("full", signal.sosfilt(kpre, m)), ("laptop", lap)):
            gap = rms(sig[int(2.5 * RATE):int(3.5 * RATE)])
            hit = loudest(sig, 3.8, 5.0, 0.4)
            row[f"ring_over_gap_{label}_db"] = round(db(hit["rms"] / max(gap, 1e-12)), 1)
            row[f"ring_peak_t_{label}"] = hit["t"]
        row["hit_lost_on_laptop_db"] = round(db(loudest(m, 3.8, 5.0, 0.4)["rms"]) - db(loudest(lap, 3.8, 5.0, 0.4)["rms"]), 1)
        report[name] = row
    (out / "mixes.json").write_text(json.dumps(report, indent=1))
    print(json.dumps(report))


if __name__ == "__main__":
    if sys.argv[1] == "stems":
        stems(sys.argv[2])
    elif sys.argv[1] == "mixes":
        mixes(sys.argv[2], sys.argv[3:])
    else:
        sys.exit(__doc__)
