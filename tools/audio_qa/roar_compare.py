# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Compare a synthesized roar with a span of a field recording at matched level.

  uv run --script roar_compare.py --wav roar.wav --reference real.wav --span 11.45 14.05 \
      --sheet roar_vs_real.webp --json metrics.json

The sheet shows both sounds at the same active RMS. The JSON holds band shares,
harmonic-to-noise ratio, pitch, modulation roughness, crest, true peak, level
difference between ears, and the multi-resolution STFT loss against the span.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from scipy import signal

import spectral_metrics as sm

# Share of power the reference roar regime allows in each band of BAND_LABELS.
BAND_WINDOWS = ((0.10, 0.20), (0.25, 0.36), (0.42, 0.56), (0.0, 0.06), (0.0, 0.005))
FINE_EDGES = (20, 60, 120, 200, 300, 400, 550, 700, 900, 1200, 1800, 2500, 3500, 5000, 8000, 24000)


def mono(audio):
    return audio.samples.mean(axis=1)


def frames(x, rate, size_s=0.040, hop_s=0.010):
    n = round(size_s * rate)
    hop = round(hop_s * rate)
    if len(x) < n:
        return np.zeros((0, n)), n
    return np.lib.stride_tricks.sliding_window_view(x, n)[::hop], n


def formants(x, rate, order=10):
    """LPC (autocorrelation method) roots on 8 kHz audio, median over loud frames."""
    x = sm.resample(sm.Audio(rate, x[:, None]), 8000).samples[:, 0]
    if not len(x):
        return [None] * 3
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
        if e <= np.finfo(float).tiny:
            break
        k = -(r[i + 1] + np.dot(a[:i], r[i:0:-1])) / e
        a[: i + 1] = np.r_[a[:i] + k * a[:i][::-1], k]
        e *= 1 - k * k
    return a


def pitch_frames(audio, lowest=35.0, highest=260.0, frame_s=0.12, hop_s=0.03):
    """Normalized autocorrelation peak per frame: (time, pitch, periodicity, rms)."""
    rate = audio.rate
    low = signal.sosfiltfilt(signal.butter(4, 1500, fs=rate, output="sos"), mono(audio))
    size, hop = round(frame_s * rate), round(hop_s * rate)
    window = signal.windows.hann(size, sym=False)
    taper = signal.correlate(window, window, mode="full")[size - 1 :]
    shortest, longest = int(rate / highest), int(rate / lowest)
    rows = []
    for start in range(0, len(low) - size, hop):
        frame = low[start : start + size]
        frame = (frame - frame.mean()) * window
        energy = float(np.dot(frame, frame))
        if energy <= 0:
            continue
        lags = signal.correlate(frame, frame, mode="full")[size - 1 :] / (taper / taper[0]) / energy
        lag = shortest + int(np.argmax(lags[shortest:longest]))
        rows.append((start / rate, rate / lag, float(np.clip(lags[lag], 1e-6, 1 - 1e-6)), np.sqrt(energy / size)))
    return np.array(rows)


def voice_metrics(audio):
    """Pitch and harmonic-to-noise ratio over frames within 20 dB of the loudest."""
    rows = pitch_frames(audio)
    loud = rows[rows[:, 3] >= rows[:, 3].max() * 0.1]
    hnr = 10 * np.log10(loud[:, 2] / (1 - loud[:, 2]))
    thirds = np.array_split(loud[:, 1], 3)
    return {
        "hnr_db_median": float(np.median(hnr)),
        "hnr_db_quartiles": [float(np.percentile(hnr, q)) for q in (25, 75)],
        "pitch_hz_median": float(np.median(loud[:, 1])),
        "pitch_hz_median_by_third": [float(np.median(part)) for part in thirds],
        "pitch_hz_quartiles": [float(np.percentile(loud[:, 1], q)) for q in (25, 75)],
    }


def fundamental_by_third(audio):
    """Strongest frequency from 35 to 180 Hz in 0.3 s windows, as the median over each
    third of the active span. It follows the rate of the glottal pulses when they are too
    irregular for the autocorrelation pitch."""
    rate = audio.rate
    core = mono(sm.Audio(rate, audio.samples[sm.active_slice(audio)]))
    low = signal.sosfiltfilt(signal.butter(4, (35, 220), btype="bandpass", fs=rate, output="sos"), core)
    size = round(0.3 * rate)
    peaks = []
    for start in range(0, len(low) - size, size // 2):
        frequencies, power = signal.welch(low[start : start + size], rate, nperseg=size, nfft=1 << 17)
        band = (frequencies >= 35) & (frequencies <= 180)
        peaks.append(frequencies[band][np.argmax(power[band])])
    return [float(np.median(part)) for part in np.array_split(peaks, 3)]


def welch(audio):
    return signal.welch(mono(audio), audio.rate, nperseg=8192)


def fine_shares(audio):
    frequencies, power = welch(audio)
    total = power[frequencies >= FINE_EDGES[0]].sum()
    return {
        f"{lo}-{hi}": float(power[(frequencies >= lo) & (frequencies < hi)].sum() / total)
        for lo, hi in zip(FINE_EDGES, FINE_EDGES[1:])
    }


def longest_gap(audio):
    """Longest silence inside the sound, in seconds: 20 ms blocks more than 30 dB below
    the loudest, between the first and last blocks within 20 dB of it."""
    block = round(0.02 * audio.rate)
    wave = mono(audio)
    levels = np.sqrt(np.mean(wave[: len(wave) // block * block].reshape(-1, block) ** 2, axis=1))
    loud = np.flatnonzero(levels >= levels.max() * 0.1)
    longest = run = 0
    for level in levels[loud[0] : loud[-1] + 1]:
        run = run + 1 if level < levels.max() * 10**-1.5 else 0
        longest = max(longest, run)
    return longest * 0.02


def describe(audio):
    measured = sm.measure(audio)
    frequencies, modulation = sm.modulation_spectrum(sm.Audio(audio.rate, audio.samples[sm.active_slice(audio)]))
    rough = (frequencies >= 20) & (frequencies <= 120)
    fry = (frequencies >= 38) & (frequencies <= 85)
    active = measured["active_window_samples"]
    return {
        "true_peak_dbtp": measured["true_peak_dbtp"],
        "active_crest_db": measured["active_crest_db"],
        "active_rms_dbfs": measured["active_rms_dbfs"],
        "active_duration_s": (active[1] - active[0]) / audio.rate,
        "longest_gap_s": longest_gap(audio),
        "ild_db": measured.get("ild_db"),
        "band_power_shares": measured["band_power_shares"],
        "fine_band_power_shares": fine_shares(audio),
        "modulation_roughness_20_120_hz": measured["modulation_roughness_20_120_hz"],
        "modulation_share_38_85_hz_of_20_120": float(modulation[fry].sum() / modulation[rough].sum()),
        "modulation_peak_hz": float(frequencies[rough][np.argmax(modulation[rough])]),
        "fundamental_hz_by_third": fundamental_by_third(audio),
        "lpc_formants_hz": formants(mono(audio), audio.rate),
        **voice_metrics(audio),
    }


def matched(audio, rms):
    core = audio.samples[sm.active_slice(audio)]
    return sm.Audio(audio.rate, audio.samples * (rms / np.sqrt(np.mean(core**2))))


def sheet(path, columns):
    from matplotlib.backends.backend_agg import FigureCanvasAgg
    from matplotlib.figure import Figure
    from PIL import Image

    figure = Figure(figsize=(6.4 * len(columns) + 5.4, 12.5), dpi=120, layout="constrained")
    canvas = FigureCanvasAgg(figure)
    grid = figure.add_gridspec(4, len(columns) + 1, height_ratios=(2.2, 2.2, 1, 1.3))
    last = max(len(audio.samples) / audio.rate for _, audio in columns)
    colors = ("#c2571a", "#2a6f97", "#6a4c93")
    for index, (label, audio) in enumerate(columns):
        wave = mono(audio)
        for row, (size, top, title) in enumerate(((4096, 3000, "narrow band"), (256, 8000, "wide band"))):
            axis = figure.add_subplot(grid[row, index])
            frequencies, times, power = signal.spectrogram(
                wave, audio.rate, nperseg=size, noverlap=size - size // 16, nfft=max(size, 2048)
            )
            image = axis.pcolormesh(
                times, frequencies, 10 * np.log10(power + 1e-16), shading="auto", cmap="inferno", vmin=-95, vmax=-30
            )
            axis.set(ylim=(0, top), xlim=(0, last), ylabel="Hz", title=f"{label} ({title})")
            if index == 0 and row == 0:
                shared = image
        axis = figure.add_subplot(grid[2, index])
        axis.plot(np.arange(len(wave)) / audio.rate, wave, lw=0.3, color=colors[index])
        axis.set(xlim=(0, last), ylim=(-1, 1), ylabel="full scale")
        axis = figure.add_subplot(grid[3, index])
        rows = pitch_frames(audio)
        loud = rows[rows[:, 3] >= rows[:, 3].max() * 0.1]
        axis.scatter(loud[:, 0], loud[:, 1], s=6, c=loud[:, 2], cmap="viridis", vmin=0, vmax=1)
        axis.set(xlim=(0, last), ylim=(30, 260), ylabel="pitch (Hz)", xlabel="time (s)", title="pitch, colored by periodicity")
        axis.grid(alpha=0.3)
    figure.colorbar(shared, ax=figure.axes[:2], label="dB at matched active RMS", fraction=0.02)

    spectrum = figure.add_subplot(grid[0:2, -1])
    for (label, audio), color in zip(columns, colors):
        frequencies, power = welch(audio)
        centres = 1000 * 2.0 ** (np.arange(-17, 13) / 3)
        thirds = [power[(frequencies >= c * 2 ** (-1 / 6)) & (frequencies < c * 2 ** (1 / 6))].sum() for c in centres]
        spectrum.semilogx(centres, 10 * np.log10(np.array(thirds) + 1e-16), marker="o", ms=3, color=color, label=label)
    spectrum.set(xlim=(20, 20000), xlabel="Hz", ylabel="third-octave power (dB)", title="long-term spectrum")
    spectrum.grid(alpha=0.3, which="both")
    spectrum.legend(fontsize=8)

    bars = figure.add_subplot(grid[2:4, -1])
    width = 0.8 / len(columns)
    for index, ((label, audio), color) in enumerate(zip(columns, colors)):
        bars.bar(np.arange(5) + index * width, 100 * sm.band_shares(audio), width, color=color, label=label)
    for index, (low, high) in enumerate(BAND_WINDOWS):
        bars.plot([index - 0.1, index + 0.8], [100 * high] * 2, color="k", lw=1)
        bars.plot([index - 0.1, index + 0.8], [100 * low] * 2, color="k", lw=1, ls=":")
    bars.set_xticks(np.arange(5) + 0.4 - width / 2, sm.BAND_LABELS, fontsize=8)
    bars.set(ylabel="power share (%)", xlabel="band (Hz)", title="band balance (black: allowed window)")
    bars.legend(fontsize=8)
    canvas.draw()
    Image.fromarray(np.asarray(canvas.buffer_rgba())).convert("RGB").save(path, "WEBP", quality=95)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--wav", required=True, type=Path, help="synthesized roar")
    parser.add_argument("--reference", required=True, type=Path, help="field recording")
    parser.add_argument("--span", nargs=2, type=float, metavar=("START", "END"), help="seconds of the reference to use")
    parser.add_argument("--also", nargs="*", default=[], type=Path, help="further renders to show beside the first")
    parser.add_argument("--sheet", type=Path, help="WebP comparison sheet to write")
    parser.add_argument("--json", type=Path, help="metrics file to write")
    args = parser.parse_args()

    reference = sm.decode_wav(args.reference)
    if args.span:
        start, end = (round(t * reference.rate) for t in args.span)
        reference = sm.Audio(reference.rate, reference.samples[start:end])
    candidates = [(path, sm.decode_wav(path)) for path in [args.wav, *args.also]]
    target = sm.features(reference)
    report = {
        "reference": {"path": str(args.reference), "span_s": args.span, **describe(reference)},
        "band_windows": dict(zip(sm.BAND_LABELS, BAND_WINDOWS)),
    }
    for path, audio in candidates:
        entry = describe(audio)
        entry["stft_loss_vs_reference"] = sm.spectral_loss(sm.features(audio), target)
        entry["bands_inside_windows"] = {
            label: bool(low <= share <= high)
            for (label, share), (low, high) in zip(entry["band_power_shares"].items(), BAND_WINDOWS)
        }
        report[path.stem if path != args.wav else "render"] = {"path": str(path), **entry}
    text = json.dumps(report, indent=1)
    if args.json:
        args.json.write_text(text + "\n")
    print(text)
    if args.sheet:
        rms = 10 ** (report["reference"]["active_rms_dbfs"] / 20)
        columns = [(f"synthesized: {path.stem}", matched(audio, rms)) for path, audio in candidates]
        sheet(args.sheet, [*columns, ("field recording", reference)])


if __name__ == "__main__":
    main()
