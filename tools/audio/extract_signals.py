#!/usr/bin/env python3
# /// script
# requires-python = "==3.12.*"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3", "pillow==11.2.1"]
# ///
"""Extract simulation and picture envelopes from a WAV. Each rates entry is a Loft POST /table body."""

import argparse
import hashlib
import json
import math
import subprocess
from pathlib import Path

import numpy as np
from scipy import signal

HZ = 48_000
TICK = HZ // 96
COLUMNS = ["rumble_signal", "roar_peak_signal", "impact_shock", "padding"]


def envelopes(samples, stems=None):
    starts = np.arange(0, len(samples), TICK)
    counts = np.diff(np.r_[starts, len(samples)])

    def levels(source, lo, hi):
        sos = signal.butter(4, [lo, hi], btype="bandpass", fs=HZ, output="sos")
        trace = signal.sosfilt(sos, source, axis=0)
        # Sum squared pressure across ears so anti-phase stereo keeps its measured energy.
        power = np.mean(trace**2, axis=1)
        rms = np.sqrt(np.add.reduceat(power, starts) / counts)
        peak = np.sqrt(np.maximum.reduceat(power, starts))
        return rms, peak

    def follow(x, attack, release):
        coeff = np.exp(-1 / (96 * np.array([attack, release])))
        result = np.empty_like(x)
        held = 0.0
        for i, value in enumerate(x):
            keep = coeff[0 if value > held else 1]
            held = value + keep * (held - value)
            result[i] = held
        return result

    # With aligned delivered stems, stone can drive shock without flashing the face.
    mouth, stone = stems if stems is not None else (samples, samples)
    bass, _ = levels(mouth, 30, 180)
    vowel, peaks = levels(mouth, 400, 2800)
    if stems is None:
        impact_bass = bass
        grit, _ = levels(stone, 3200, 9200)
    else:
        impact_bass, _ = levels(stone, 30, 180)
        grit, _ = levels(stone, 180, 1600)

    # Remove the preceding eight ticks of steady texture before looking for coincident onsets.
    def novelty(x):
        history = np.lib.stride_tricks.sliding_window_view(np.pad(x, (8, 0)), 8)[:-1]
        return np.maximum(0, x - 1.65 * np.mean(history, axis=1))

    # The high-frequency crack precedes peak ground displacement by roughly one tick.
    edge = novelty(grit)
    edge = np.maximum(edge, np.r_[0, edge[:-1]] * 0.85)
    shock = np.sqrt(edge * novelty(impact_bass))
    raw = np.column_stack(
        [
            follow(bass, 0.040, 0.115),
            follow(0.68 * vowel + 0.32 * peaks, 0.016, 0.065),
            follow(shock, 0.001, 0.027),
        ]
    )
    # A band with only filter leakage must stay dark even when normalized on its own clip.
    reference = np.sqrt(
        np.max(np.add.reduceat(np.mean(samples**2, axis=1), starts) / counts)
    )
    scale = np.maximum(raw.max(axis=0), max(reference * 0.12, 1e-10))
    ticks = np.round(raw / scale, 6)
    starts = np.arange(0, len(ticks), 4)
    counts = np.diff(np.r_[starts, len(ticks)])
    frames = np.column_stack(
        [
            np.add.reduceat(ticks[:, 0], starts) / counts,
            np.maximum.reduceat(ticks[:, 1:], starts, axis=0),
        ]
    )
    return ticks, np.round(frames, 6), scale


def plot(path, name, ticks, frames):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from PIL import Image

    fig, axes = plt.subplots(3, 1, figsize=(12, 6.4), dpi=120, sharex=True)
    fig.subplots_adjust(left=0.19, right=0.974, top=0.84, bottom=0.12, hspace=0.30)
    fig.patch.set_facecolor("#12171c")
    fig.text(
        0.055,
        0.926,
        "Sound to motion and light",
        color="white",
        fontsize=21,
        weight="bold",
    )
    fig.text(
        0.055,
        0.875,
        name + "   /   normalized pressure envelopes",
        color="#bdcbd2",
        fontsize=10,
    )
    labels = [
        ("Seam reach", "30–180 Hz", "#6ac9ce"),
        ("Roar emission", "400–2,800 Hz", "#ffa16f"),
        ("Impact shock", "coincident onset", "#cab2fc"),
    ]
    for i, (ax, (label, subtitle, color)) in enumerate(zip(axes, labels)):
        ax.set_facecolor("#192128")
        times = np.arange(len(ticks)) / 96
        ax.fill_between(times, ticks[:, i], step="post", color=color, alpha=0.23)
        ax.step(times, ticks[:, i], where="post", lw=1.1, color=color, label="96 Hz")
        ax.scatter(
            (np.arange(len(frames)) + 0.5) / 24,
            frames[:, i],
            s=5,
            color="#e2e8e9",
            label="24 Hz",
        )
        ax.set_ylim(-0.025, 1.06)
        ax.set_yticks([0, 0.5, 1])
        ax.tick_params(colors="#c2cfd6", length=0, pad=6)
        ax.grid(axis="y", color="#354149", lw=0.6)
        for spine in ax.spines.values():
            spine.set_visible(False)
        ax.text(
            -0.174,
            0.62,
            label,
            transform=ax.transAxes,
            color=color,
            fontsize=12,
            weight="bold",
        )
        ax.text(
            -0.174, 0.39, subtitle, transform=ax.transAxes, color="#c2cfd6", fontsize=9
        )
    axes[0].legend(loc="upper right", frameon=False, labelcolor="white", ncol=2)
    axes[-1].set(xlim=(0, len(ticks) / 96), xlabel="Time from WAV sample zero (s)")
    axes[-1].xaxis.label.set_color("#d1dbe0")
    fig.canvas.draw()
    Image.fromarray(np.asarray(fig.canvas.buffer_rgba())[:, :, :3]).save(
        path, quality=95, method=6
    )
    plt.close(fig)


def read_wav(path):
    stream = json.loads(
        subprocess.check_output(
            [
                "ffprobe",
                "-v",
                "error",
                "-select_streams",
                "a:0",
                "-show_entries",
                "stream=channels,sample_rate:format=format_name",
                "-of",
                "json",
                str(path),
            ]
        )
    )
    if stream["format"]["format_name"] != "wav":
        raise ValueError(f"expected a WAV container: {path}")
    channels = stream["streams"][0]["channels"]
    data = subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-i",
            str(path),
            "-map",
            "0:a:0",
            "-c:a",
            "pcm_f64le",
            "-f",
            "f64le",
            "-",
        ]
    )
    samples = np.frombuffer(data, "<f8").reshape(-1, channels)
    if not len(samples) or not np.isfinite(samples).all():
        raise ValueError(f"expected a nonempty finite waveform: {path}")
    source_hz = int(stream["streams"][0]["sample_rate"])
    duration = len(samples) / source_hz
    if source_hz != HZ:
        # A streaming resampler can swallow a very short WAV in its filter delay.
        divisor = math.gcd(HZ, source_hz)
        samples = signal.resample_poly(
            samples, HZ // divisor, source_hz // divisor, axis=0
        )
    return samples, source_hz, duration


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("wav", type=Path)
    parser.add_argument("--out", type=Path, default=Path("."))
    parser.add_argument("--plot", action="store_true")
    parser.add_argument(
        "--stems",
        nargs=2,
        type=Path,
        metavar=("MOUTH", "IMPACTS"),
        help="Aligned WAV stems whose sum reconstructs the master",
    )
    parser.add_argument("--output-name", default="audio_signals.json")
    args = parser.parse_args()
    samples, source_hz, duration = read_wav(args.wav)
    stems = None
    if args.stems:
        stems = []
        for path in args.stems:
            stem, hz, seconds = read_wav(path)
            if (hz, seconds, stem.shape) != (source_hz, duration, samples.shape):
                parser.error(
                    f"stem clock or channel count differs from the master: {path}"
                )
            stems.append(stem)
        if np.max(np.abs(samples - stems[0] - stems[1])) > 3 / 32768:
            parser.error("stems do not sum to the delivered master")
    ticks, frames, scale = envelopes(samples, stems)
    rates = {}
    for hz, values in [(96, ticks), (24, frames)]:
        rows = np.column_stack([values, np.zeros(len(values))])
        rates[str(hz)] = {
            "table": "AudioSignals",
            "replace": True,
            "rows": rows.tolist(),
        }
    document = {
        "source_sha256": hashlib.sha256(args.wav.read_bytes()).hexdigest(),
        "source_rate_hz": source_hz,
        "channels": samples.shape[1],
        "duration_s": duration,
        "columns": COLUMNS,
        "stride_bytes": 16,
        "normalization_pressure": scale.tolist(),
        "rates": rates,
    }
    if args.stems:
        document["stem_sha256"] = {
            role: hashlib.sha256(path.read_bytes()).hexdigest()
            for role, path in zip(("mouth", "impacts"), args.stems)
        }
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / args.output_name).write_text(
        json.dumps(document, separators=(",", ":"), allow_nan=False) + "\n"
    )
    if args.plot:
        plot(args.out / "audio_signals_dual_plot.webp", args.wav.name, ticks, frames)


if __name__ == "__main__":
    main()
