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
    out["tone_over_noise_db"] = tone_over_noise(mono[int(a * RATE):int(b * RATE)])
    return out


def tone_over_noise(mono):
    """Lines against a smooth spectrum, frame by frame (341 ms frames, 2.9 Hz bins): in each third octave from
    160 Hz to 2 kHz, the strongest bin over the median bin; the mean over bands and frames, weighted by energy.
    Below 160 Hz a third octave is too few bins to tell. Noise through any smooth filter scores 6 to 8 dB; lines,
    steady or slowly gliding, score 15 dB or more."""
    f, _, z = signal.stft(mono, RATE, nperseg=16384, noverlap=12288)
    p = np.abs(z) ** 2
    score = weight = 0.0
    for k in range(-8, 4):
        lo, hi = 1000 * 2 ** ((k - 0.5) / 3), 1000 * 2 ** ((k + 0.5) / 3)
        band = p[(f >= lo) & (f < hi)]
        e = band.sum(axis=0)
        ok = e > 0
        score += float((e[ok] * 10 * np.log10(band[:, ok].max(axis=0) / np.maximum(np.median(band[:, ok], axis=0), 1e-30))).sum())
        weight += float(e[ok].sum())
    return round(score / weight, 1) if weight else None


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


def glide(mono, t0, t1, floor_db=-30.0):
    """Is there a tone above 100 Hz that slides down? Every 5 ms (43 ms window) take the strongest true peak of
    the spectrum between 100 Hz and 2 kHz, if it is within `floor_db` of the strongest line of the whole stem.
    A slide is a run of frames in which that peak only moves down, by less than an eighth of an octave a frame
    (a hop to another harmonic ends the run). Reported: the longest slide, and all slides of 0.15 octave or more."""
    n, hop, pad = 2048, 240, 16384
    win, f = np.hanning(n), np.fft.rfftfreq(pad, 1 / RATE)
    lo, hi = int(np.searchsorted(f, 100)), int(np.searchsorted(f, 2000))
    ref = 0.0
    for at in range(0, min(len(mono), int(6.5 * RATE)) - n, 4 * hop):
        ref = max(ref, float((np.abs(np.fft.rfft(mono[at:at + n] * win, pad)) ** 2)[int(np.searchsorted(f, 30)):].max()))
    track = []
    for at in range(int(t0 * RATE), int(t1 * RATE), hop):
        p = np.abs(np.fft.rfft(mono[at:at + n] * win, pad)) ** 2
        q = p[lo:hi]
        tops = np.nonzero((q[1:-1] > q[:-2]) & (q[1:-1] >= q[2:]))[0] + 1
        if len(tops) == 0:
            track.append(None)
            continue
        k = tops[np.argmax(q[tops])]
        level = 10 * np.log10(max(q[k] / ref, 1e-30))
        track.append(((at + n / 2) / RATE, float(f[lo + k]), level) if level > floor_db else None)
    runs, run = [], []
    for x in track + [None]:
        if x and run and -0.125 < np.log2(x[1] / run[-1][1]) <= 0.005:
            run.append(x)
        else:
            if len(run) > 1:
                runs.append(run)
            run = [x] if x else []
    slides = sorted(({"from_s": round(r[0][0], 3), "to_s": round(r[-1][0], 3), "from_hz": round(r[0][1]), "to_hz": round(r[-1][1]),
                      "octaves": round(float(np.log2(r[0][1] / r[-1][1])), 2), "loudest_db": round(max(x[2] for x in r), 1)} for r in runs),
                    key=lambda d: -d["octaves"])
    slides = [d for d in slides if d["octaves"] >= 0.15]
    return {"longest_slide": slides[0] if slides else None, "slides": len(slides), "octaves_slid": round(sum(d["octaves"] for d in slides), 2)}


def zoom(mono, path, title, t0=3.6, t1=5.0):
    """The second ring, close up: 30 Hz to 1.5 kHz, 43 ms window."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from PIL import Image
    seg = mono[int((t0 - 0.1) * RATE):int((t1 + 0.1) * RATE)]
    f, t, s = signal.spectrogram(seg, RATE, nperseg=2048, noverlap=2048 - 96, nfft=16384, window="hann")
    sel = (f >= 30) & (f <= 1500)
    level = 10 * np.log10(s[sel] + 1e-20)
    fig, ax = plt.subplots(figsize=(9, 3.0), dpi=110)
    ax.pcolormesh(t + t0 - 0.1, f[sel], level, vmin=level.max() - 55, vmax=level.max(), shading="auto", cmap="magma", rasterized=True)
    ax.set_yscale("log")
    ax.set_ylim(30, 1500)
    ax.set_xlim(t0, t1)
    ax.set_yticks([30, 50, 100, 200, 400, 1000], ["30", "50", "100", "200", "400", "1k"])
    ax.axhline(100, color="#ffffff", lw=0.6, alpha=0.7)
    ax.set_xlabel("film time, s")
    ax.set_ylabel("Hz")
    ax.set_title(title, fontsize=10, loc="left")
    fig.tight_layout()
    png = Path(path).with_suffix(".png")
    fig.savefig(png)
    plt.close(fig)
    Image.open(png).save(path, "WEBP", quality=95)
    png.unlink()


def peak_hz(mono, a, b, lo=20, hi=400):
    seg = mono[int(a * RATE):int(b * RATE)]
    p = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 1 << 18)) ** 2      # zero-padded: 0.18 Hz bins
    f = np.fft.rfftfreq(1 << 18, 1 / RATE)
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
    if "horn-dragon" in mono:
        marks["dragon_note_hz"] = {str(t): peak_hz(mono["horn-dragon"], t - 0.15, t + 0.15, 38, 62) for t in (3.6, 4.1, 4.6, 5.0)}
        marks["horn_note_same_times_hz"] = {str(t): peak_hz(mono["horn"], t - 0.15, t + 0.15, 38, 62) for t in (3.6, 4.1, 4.6, 5.0)}
        e = report["stems"]["horn-dragon"]["envelope_250ms_db"]
        marks["flare_jump_at_5.5_db"] = round(e[22] - e[21], 1)
    if "bottle" in mono:
        f, p = signal.welch(mono["bottle"][:6 * RATE], RATE, nperseg=16384, noverlap=8192)
        marks["bottle_top_rung_line_db"] = round(float(10 * np.log10(p[(f >= 270) & (f < 340)].max() / np.median(p[(f >= 150) & (f < 270)]))), 1)
        fz, pz = spectrum(mono["bottle"], 0, 6)
        marks["bottle_slot_comb_db"] = {str(hz): round(float(10 * np.log10(pz[(fz > hz - 2) & (fz < hz + 2)].sum() / pz[fz >= 20].sum())), 1) for hz in (384, 768)}
        marks["bottle_slot_comb_over_neighbours_db"] = {str(hz): round(float(10 * np.log10(pz[(fz > hz - 2) & (fz < hz + 2)].max() / np.median(pz[((fz > hz - 30) & (fz < hz - 5)) | ((fz > hz + 5) & (fz < hz + 30))]))), 1) for hz in (384, 768)}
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
    rows = out / "rows.json"
    if "check-dragon" in x and rows.exists():
        d = json.loads(rows.read_text())["levels"]["dragon"]["crystal"]
        # The one-scene bake is only a check of the page if it was baked at the page's levels (bakes.jsonl says which).
        baked = [json.loads(line) for line in (st / "bakes.jsonl").read_text().splitlines() if '"check-dragon"' in line]
        horn = d["level"] * dict(d["parts"])["horn-dragon"]
        if baked and abs(baked[-1]["set"]["horn"] / horn - 1) < 1e-6:
            parts = x["shell-crystal"] + d["level"] * sum(w * x[name] for name, w in d["parts"])
            c["dragon_one_bake_minus_page_sum_db"] = round(db(rms((x["check-dragon"] - parts)[:6 * RATE]) / rms(x["check-dragon"][:6 * RATE])), 1)
        else:
            c["dragon_one_bake_minus_page_sum_db"] = None
            c["dragon_one_bake_note"] = "the one-scene bake on disk was made at other levels than the page's: run `bake.js batch check-dragon`"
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
        print(f"{name:20s} " + " ".join(f"{r[b[0]]:5.1f}" for b in BANDS) + f"  laptop {r['laptop_db']:6.1f}  >1k {r['above_1k_db']:6.1f}  tone/noise {r['tone_over_noise_db']}  crest {r['crest_0_6_db']}  hit {r['loudest_100ms']['t']}  tick {r['tick_line']}")
    print(json.dumps(marks, indent=1))
    print(json.dumps(c, indent=1))


def mixes(out, names):
    """The page's 6 s clips as a small speaker gives them: 4th-order high-pass at 150 Hz."""
    out = Path(out)
    sos = signal.butter(4, 150, fs=RATE, btype="highpass", output="sos")
    kpre = signal.butter(2, 38, fs=RATE, btype="highpass", output="sos")   # a plain stand-in for K-weighting's low cut
    report = {}
    ring = signal.butter(4, (600, 4000), fs=RATE, btype="bandpass", output="sos")
    for name in names:
        x = wav16(out / "media" / f"{name}-6s.wav")
        m = x.mean(axis=1)
        lap = signal.sosfilt(sos, m)
        row = {"bands_0_6": shares(m), "level_0_6_dbfs": round(db(rms(m[:6 * RATE])), 1), "laptop_level_0_6_dbfs": round(db(rms(lap[:6 * RATE])), 1)}
        for label, sig in (("full", signal.sosfilt(kpre, m)), ("laptop", lap)):
            gap = rms(sig[int(2.5 * RATE):int(3.5 * RATE)])
            hit = loudest(sig, 3.8, 5.0, 0.4)
            row[f"ring_over_gap_{label}_db"] = round(db(hit["rms"] / max(gap, 1e-12)), 1)
            row[f"ring_peak_t_{label}"] = hit["t"]
        row["band_600_4k_dbfs"] = round(db(rms(signal.sosfilt(ring, x, axis=0)[:6 * RATE])), 1)
        row["crest_3_6_db"] = round(db(np.abs(x[3 * RATE:]).max() / rms(x[3 * RATE:])), 1)
        row["hit_lost_on_laptop_db"] = round(db(loudest(m, 3.8, 5.0, 0.4)["rms"]) - db(loudest(lap, 3.8, 5.0, 0.4)["rms"]), 1)
        if name.endswith("-alone"):
            # The bottom of the roar: its note, and how much it throbs after the second landing.
            low = signal.hilbert(signal.sosfiltfilt(signal.butter(4, (38, 58), fs=RATE, btype="bandpass", output="sos"), m))
            phase = np.unwrap(np.angle(low))
            hz = lambda a, b: round(float((phase[int(b * RATE)] - phase[int(a * RATE)]) / (2 * np.pi * (b - a))), 2)
            row["bands_0_6"]["note_hz"] = {f"{a}-{b}": hz(a, b) for a, b in ((1.2, 1.4), (1.4, 1.6), (4.0, 4.3), (4.3, 4.8), (5.1, 5.5))}
            level = signal.sosfiltfilt(signal.butter(2, 8, fs=RATE, output="sos"), np.abs(low))[int(4.3 * RATE):int(4.9 * RATE)]
            row["bands_0_6"]["throb_db"] = round(db(level.max() / max(level.min(), 1e-12)), 1)
            row["bands_0_6"]["bottom_4_3_4_8_dbfs"] = round(db(rms(low.real[int(4.3 * RATE):int(4.8 * RATE)])), 1)
            row["bands_0_6"]["envelope_250ms_db"] = envelope(m)
            row["bands_0_6"]["loudest_100ms"] = loudest(m)
            spectrogram(m, out / "spec" / f"{name}.webp", name)
        report[name] = row
    (out / "mixes.json").write_text(json.dumps(report, indent=1))
    print(json.dumps(report))


def pluck(out, names):
    """The glide above 100 Hz at each ring, for the named 18 s or 6 s mixes (16-bit WAV, as the page plays them)."""
    out = Path(out)
    (out / "spec").mkdir(exist_ok=True)
    report = {}
    for name in names:
        m = wav16(out / "media" / f"{name}-6s.wav").mean(axis=1)
        report[name] = {"ring_2_3.90_4.40": glide(m, 3.90, 4.40), "ring_1_0.76_1.26": glide(m, 0.76, 1.26), "between_2.0_3.5": glide(m, 2.0, 3.5),
                        "swell_3.0_to_4.4_db": round(db(rms(m[int(4.25 * RATE):int(4.5 * RATE)]) / rms(m[int(3.0 * RATE):int(3.25 * RATE)])), 1),
                        "swell_4.0_to_4.4_db": round(db(rms(m[int(4.3 * RATE):int(4.5 * RATE)]) / rms(m[int(3.95 * RATE):int(4.05 * RATE)])), 1)}
        zoom(m, out / "spec" / f"zoom-{name}.webp", f"{name}: the second ring")
    (out / "pluck.json").write_text(json.dumps(report, indent=1))
    for k, v in report.items():
        print(k, v)


if __name__ == "__main__":
    if sys.argv[1] == "pluck":
        pluck(sys.argv[2], sys.argv[3:])
    elif sys.argv[1] == "stems":
        stems(sys.argv[2])
    elif sys.argv[1] == "mixes":
        mixes(sys.argv[2], sys.argv[3:])
    else:
        sys.exit(__doc__)
