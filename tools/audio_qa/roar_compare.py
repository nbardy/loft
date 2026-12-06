# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Compare a rendered roar with a slice of a field recording.

    roar_compare.py --candidate render.wav --reference real.wav --start 11.45 --end 14.05 \
        --sheet roar_vs_real.webp --json metrics.json [--render-json render_stdout.json]

Both sides are measured with the same code: band shares, autocorrelation HNR (Boersma 1993),
f0 track, LPC formants, envelope-modulation roughness, multi-resolution STFT loss, crest,
true peak and ILD. The sheet is level matched on active RMS.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from scipy import fft, signal

from spectral_metrics import (
    BAND_LABELS, Audio, active_slice, band_shares, decode_wav, features, measure, resample,
    roughness_band, spectral_loss, stft,
)


def mono(audio):
    return audio.samples.mean(axis=1)


def frames(x, rate, size_s=0.040, hop_s=0.010):
    n = round(size_s * rate)
    hop = round(hop_s * rate)
    if len(x) < n:
        return np.zeros((0, n)), n
    return np.lib.stride_tricks.sliding_window_view(x, n)[::hop], n


def hnr_and_f0(x, rate, fmin=38.0, fmax=260.0):
    """Per-frame normalized autocorrelation peak r -> HNR = 10 log10(r / (1 - r))."""
    x = signal.sosfiltfilt(signal.butter(4, 30, "highpass", fs=rate, output="sos"), x)
    x = resample(Audio(rate, x[:, None]), 16000).samples[:, 0]
    rate = 16000
    view, n = frames(x, rate, 0.060, 0.010)
    window = signal.windows.hann(n)
    wac = np.fft.irfft(np.abs(np.fft.rfft(window, 2 * n)) ** 2)[:n]
    energy = np.sum(view**2, axis=1)
    loud = energy >= energy.max() * 10**-2.5
    lo, hi = int(rate / fmax), int(rate / fmin)
    hnrs, f0s = [], []
    for frame, ok in zip(view, loud):
        if not ok:
            continue
        frame = (frame - frame.mean()) * window
        ac = np.fft.irfft(np.abs(np.fft.rfft(frame, 2 * n)) ** 2)[:n]
        if ac[0] <= 0:
            continue
        r = ac[lo:hi] / ac[0] / (wac[lo:hi] / wac[0])
        k = int(np.argmax(r))
        peak = float(np.clip(r[k], 1e-4, 0.9999))
        hnrs.append(10 * np.log10(peak / (1 - peak)))
        f0s.append(rate / (lo + k))
    return np.array(hnrs), np.array(f0s)


def formants(x, rate, order=10):
    """LPC (autocorrelation method) roots on 8 kHz audio, median over loud frames."""
    x = resample(Audio(rate, x[:, None]), 8000).samples[:, 0]
    x = np.append(x[0], x[1:] - 0.63 * x[:-1])
    view, n = frames(x, 8000, 0.030, 0.010)
    energy = np.sum(view**2, axis=1)
    window = signal.windows.hamming(n)
    tracks = []
    for frame, e in zip(view, energy):
        if e < energy.max() * 10**-2:
            continue
        w = frame * window
        r = np.correlate(w, w, "full")[n - 1 : n + order]
        if r[0] <= 0:
            continue
        a = solve_toeplitz(r, order)
        roots = [z for z in np.roots(np.r_[1, a]) if z.imag > 0]
        f = sorted(
            (np.angle(z) * 8000 / (2 * np.pi), -np.log(abs(z)) * 8000 / np.pi) for z in roots
        )
        f = [hz for hz, bw in f if 250 < hz < 3500 and bw < 500]
        if len(f) >= 3:
            tracks.append(f[:3])
    t = np.array(tracks)
    return np.median(t, axis=0).tolist() if len(t) else [None] * 3


def solve_toeplitz(r, order):
    a = np.zeros(order)
    e = r[0]
    for i in range(order):
        k = -(r[i + 1] + np.dot(a[:i], r[i:0:-1])) / e
        a[: i + 1] = np.r_[a[:i] + k * a[:i][::-1], k]
        e *= 1 - k * k
    return a


def envelope(x, rate, hop_s=0.020):
    n = round(hop_s * rate)
    m = len(x) // n
    return np.sqrt(np.mean(x[: m * n].reshape(m, n) ** 2, axis=1))


def fry_modulation(x, rate):
    """Share of envelope modulation power of the 400-1800 Hz carrier inside 38-90 Hz."""
    sos = signal.butter(4, (400, 1800), "bandpass", fs=rate, output="sos")
    env = np.abs(signal.hilbert(signal.sosfiltfilt(sos, x)))
    env = resample(Audio(rate, env[:, None]), 1000).samples[20:-20, 0]
    f, p = signal.welch(env - env.mean(), fs=1000, nperseg=256)
    band = p[(f >= 38) & (f <= 90)].sum()
    return float(band / max(p[(f >= 5) & (f <= 400)].sum(), 1e-30))


def analyse(audio):
    x = mono(audio)
    core = Audio(audio.rate, audio.samples[active_slice(audio)])
    xc = mono(core)
    hnr, f0 = hnr_and_f0(xc, audio.rate)
    env = envelope(x, audio.rate)
    floor = env.max() * 10**(-20 / 20)
    above = env >= floor
    # Longest internal run of silence (> 20 dB below peak) between first and last loud block.
    gap = 0.0
    if above.any():
        idx = np.flatnonzero(above)
        inner = ~above[idx[0] : idx[-1] + 1]
        run = best = 0
        for v in inner:
            run = run + 1 if v else 0
            best = max(best, run)
        gap = best * 0.020
    m = measure(audio)
    shares = band_shares(audio)
    return {
        "band_shares": dict(zip(BAND_LABELS, [round(float(s), 5) for s in shares])),
        "hnr_db_median": float(np.median(hnr)) if len(hnr) else None,
        "hnr_db_iqr": np.percentile(hnr, [25, 75]).tolist() if len(hnr) else None,
        "f0_hz_median": float(np.median(f0)) if len(f0) else None,
        "f0_hz_p10_p90": np.percentile(f0, [10, 90]).tolist() if len(f0) else None,
        "f0_hz_first_quarter_median": float(np.median(f0[: max(1, len(f0) // 4)])) if len(f0) else None,
        "f0_hz_last_quarter_median": float(np.median(f0[-max(1, len(f0) // 4) :])) if len(f0) else None,
        "formants_hz_F1_F2_F3": formants(xc, audio.rate),
        "roughness_20_120_hz": float(roughness_band(core).sum()),
        "fry_38_90_hz_modulation_share": fry_modulation(xc, audio.rate),
        "active_duration_s": (active_slice(audio).stop - active_slice(audio).start) / audio.rate,
        "longest_internal_gap_s_below_minus20db": gap,
        "true_peak_dbtp": m.get("true_peak_dbtp"),
        "active_crest_db": m.get("active_crest_db"),
        "ild_db": m.get("ild_db"),
        "lr_correlation": m.get("lr_correlation"),
        "spectral_centroid_hz": centroid(audio),
    }


def centroid(audio):
    p = np.abs(fft.rfft(mono(audio))) ** 2
    f = fft.rfftfreq(len(mono(audio)), 1 / audio.rate)
    return float(np.sum(f * p) / np.sum(p))


def level_matched(audio, target_rms):
    core = audio.samples[active_slice(audio)]
    rms = np.sqrt(np.mean(core**2))
    return Audio(audio.rate, audio.samples * (target_rms / rms if rms else 1.0))


def sheet(path, ref, cand, ref_label, cand_label, ref_m, cand_m):
    from matplotlib.backends.backend_agg import FigureCanvasAgg
    from matplotlib.figure import Figure
    from PIL import Image

    fig = Figure(figsize=(15, 9), dpi=130, layout="constrained")
    FigureCanvasAgg(fig)
    grid = fig.add_gridspec(3, 3, height_ratios=(2.2, 1, 1.4))
    span = max(len(a.samples) / a.rate for a in (ref, cand))
    for col, (label, audio) in enumerate(((ref_label, ref), (cand_label, cand))):
        ax = fig.add_subplot(grid[0, col])
        n = 2048
        db = 20 * np.log10(np.maximum(stft(audio.samples, n), 1e-7))
        t = np.arange(len(db)) * (n // 4) / audio.rate
        f = fft.rfftfreq(n, 1 / audio.rate)
        vis = (f >= 20) & (f <= 12000)
        im = ax.pcolormesh(t, f[vis], db[:, vis].T, shading="auto", cmap="inferno", vmin=-95, vmax=-15)
        ax.set(title=label, yscale="log", ylim=(20, 12000), xlim=(0, span), ylabel="Hz")
        for hz in (120, 400, 1800, 8000):
            ax.axhline(hz, color="w", lw=0.4, alpha=0.4)
        w = fig.add_subplot(grid[1, col])
        x = mono(audio)
        stride = max(1, len(x) // 3000)
        s = np.arange(0, len(x), stride)
        w.fill_between(s / audio.rate, np.minimum.reduceat(x, s), np.maximum.reduceat(x, s), lw=0)
        w.set(xlim=(0, span), ylim=(-1, 1), xlabel="s")
    fig.colorbar(im, ax=fig.axes[0::2], label="dBFS", fraction=0.02)

    ax = fig.add_subplot(grid[0, 2])
    for label, audio, color in ((ref_label, ref, "#c06030"), (cand_label, cand, "#3070b0")):
        f, p = signal.welch(mono(audio), fs=audio.rate, nperseg=8192)
        ax.semilogx(f, 10 * np.log10(p / p.max() + 1e-12), color=color, label=label, lw=1)
    ax.set(xlim=(20, 16000), ylim=(-90, 3), xlabel="Hz", ylabel="dB re peak", title="Long-term spectrum")
    ax.legend(fontsize=8)

    ax = fig.add_subplot(grid[2, 0:2])
    xs = np.arange(len(BAND_LABELS))
    ax.bar(xs - 0.2, [100 * v for v in ref_m["band_shares"].values()], 0.4, label=ref_label, color="#c06030")
    ax.bar(xs + 0.2, [100 * v for v in cand_m["band_shares"].values()], 0.4, label=cand_label, color="#3070b0")
    for i, (a, b) in enumerate(zip(ref_m["band_shares"].values(), cand_m["band_shares"].values())):
        ax.text(i - 0.2, 100 * a + 1, f"{100 * a:.1f}", ha="center", fontsize=8)
        ax.text(i + 0.2, 100 * b + 1, f"{100 * b:.1f}", ha="center", fontsize=8)
    ax.set_xticks(xs, [f"{b} Hz" for b in BAND_LABELS])
    ax.set(ylabel="power share (%)", ylim=(0, 70))
    ax.legend()

    ax = fig.add_subplot(grid[1:, 2])
    ax.axis("off")
    rows = [
        ("HNR dB", "hnr_db_median"), ("f0 median Hz", "f0_hz_median"),
        ("f0 first/last qtr", None), ("F1/F2/F3 Hz", "formants_hz_F1_F2_F3"),
        ("roughness 20-120", "roughness_20_120_hz"), ("fry 38-90 share", "fry_38_90_hz_modulation_share"),
        ("centroid Hz", "spectral_centroid_hz"), ("active s", "active_duration_s"),
        ("max gap s", "longest_internal_gap_s_below_minus20db"),
        ("crest dB", "active_crest_db"), ("true peak dBTP", "true_peak_dbtp"), ("ILD dB", "ild_db"),
    ]

    def fmt(m, key, name):
        if key is None:
            return f"{m['f0_hz_first_quarter_median']:.0f} / {m['f0_hz_last_quarter_median']:.0f}"
        v = m[key]
        if isinstance(v, list):
            return "/".join("-" if x is None else f"{x:.0f}" for x in v)
        return "-" if v is None else f"{v:.3g}"

    text = [f"{'':<20}{'real':>16}{'synth':>16}"]
    for name, key in rows:
        text.append(f"{name:<20}{fmt(ref_m, key, name):>16}{fmt(cand_m, key, name):>16}")
    ax.text(0, 1, "\n".join(text), family="monospace", fontsize=9, va="top")
    fig.canvas.draw()
    Image.fromarray(np.asarray(fig.canvas.buffer_rgba())).convert("RGB").save(path, "WEBP", quality=95)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--reference", required=True)
    p.add_argument("--start", type=float, default=11.45)
    p.add_argument("--end", type=float, default=14.05)
    p.add_argument("--candidate")
    p.add_argument("--sheet")
    p.add_argument("--json")
    p.add_argument("--render-json")
    a = p.parse_args()
    full = decode_wav(a.reference)
    ref = Audio(full.rate, full.samples[round(a.start * full.rate) : round(a.end * full.rate)])
    result = {"reference": {"file": a.reference, "window_s": [a.start, a.end], **analyse(ref)}}
    if a.candidate:
        cand = decode_wav(a.candidate)
        result["candidate"] = {"file": a.candidate, **analyse(cand)}
        result["stft_loss_vs_reference"] = spectral_loss(features(cand), features(ref))
        if a.render_json:
            result["render"] = json.loads(Path(a.render_json).read_text())
        if a.sheet:
            target = np.sqrt(np.mean(cand.samples[active_slice(cand)] ** 2))
            sheet(a.sheet, level_matched(ref, target), cand, f"real {a.start}-{a.end} s",
                  Path(a.candidate).name, result["reference"], result["candidate"])
    text = json.dumps(result, indent=2)
    if a.json:
        Path(a.json).write_text(text + "\n")
    print(text)


if __name__ == "__main__":
    main()
