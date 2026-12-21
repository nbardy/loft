#!/usr/bin/env python3
# /// script
# requires-python = "==3.12.*"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3", "pillow==11.2.1"]
# ///
"""Render, extract controls and score the eight-second grounded obsidian performance."""

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path

import loft_obsidian_audio_v2 as room
import numpy as np
from loft_obsidian_audio_v2 import FS, N, add_at, band, finite, rms, smooth
from scipy import ndimage, signal
from scipy.io import wavfile

REFERENCE = {
    "roar": "audio/gorilla_roar_FvpCY5DyLR0.wav",
    "crumble": "audio/rock_crumble_BhA_pHIUbPI.wav",
    "crash": "audio/ground_crash_XsiCZCtYu_c.wav",
    "chest": "audio/real_gorilla_chest_beat_MMe.wav",
    "v3": "analysis/failed_wave2_movie_audio.wav",
}
BANDS = [(0, 20), (20, 120), (120, 400), (400, 1800), (1800, 8000), (8000, FS / 2 + 1)]
NAMES = ["infrasound", "sub", "chest", "bark", "treble_to_8k", "above_8k"]
FILES = ["impacts_only_v4.wav", "roar_only_v4.wav", "roar_master_v4.wav"]
VOICE_START, VOICE_END = 3.79, 5.49
SEED = 20261205


def load_pcm(path):
    hz, x = wavfile.read(path)
    if hz != FS or x.dtype not in (np.int16, np.int32):
        raise ValueError(f"expected signed 48 kHz PCM at {path}")
    return x.reshape(len(x), -1).astype(float) / -float(np.iinfo(x.dtype).min)


def power_shares(x):
    # Parseval weights include both ears, DC, Nyquist and the unreported infrasonic band.
    f = np.fft.rfftfreq(len(x), 1 / FS)
    e = (abs(np.fft.rfft(x.reshape(len(x), -1), axis=0)) ** 2).sum(axis=1)
    e[1 : -1 if len(x) % 2 == 0 else None] *= 2
    if e.sum() == 0:
        raise ValueError("zero energy in a scored window")
    shares = {
        name: float(e[(f >= lo) & (f < hi)].sum() / e.sum())
        for name, (lo, hi) in zip(NAMES, BANDS)
    }
    shares["above_1800"] = shares["treble_to_8k"] + shares["above_8k"]
    return shares


def colour(x, target):
    # Broad overlapping shelves set the emitter's power budget. Smooth transitions preserve
    # the irregular fine structure inside each band. The room is downstream of calibration.
    pad = FS // 8
    y = np.pad(x, (pad, pad))
    f = np.fft.rfftfreq(len(y), 1 / FS)
    shelves = np.stack(
        [
            0.5 + 0.5 * np.tanh(np.log2(np.maximum(f, 1) / cut) / 0.27)
            for cut in (120, 400, 1800)
        ]
    )
    weights = np.stack(
        [1 - shelves[0], shelves[0] - shelves[1], shelves[1] - shelves[2], shelves[2]]
    )
    spectrum = np.fft.rfft(y)
    for _ in range(4):
        e = abs(spectrum) ** 2
        totals = np.array(
            [
                e[(f >= lo) & (f < hi)].sum()
                for lo, hi in [(20, 120), (120, 400), (400, 1800), (1800, FS / 2 + 1)]
            ]
        )
        correction = np.clip(0.5 * np.log(target * totals.sum() / np.maximum(totals, 1e-18)), -4.0, 4.0)
        spectrum *= np.exp(correction @ weights)
    return np.fft.irfft(spectrum, n=len(y))[pad:-pad]


def impact(impulse, duration_ms, recordings, rng):
    t = np.arange(round(0.38 * FS)) / FS
    width = (2.5 + 0.075 * duration_ms) / 1000
    u = (t - 3.4 * width) / width
    ground = (1 - u**2) * np.exp(-0.5 * u**2)
    rubble = band(rng.normal(size=len(t)), 29, 98)
    ground += 0.50 * rubble / rms(rubble) * smooth(t / 0.012) * np.exp(-t / 0.046)

    # Fresh fracture excites the near surface once. Ejected fragments land at separate
    # times; shorter grains and diminishing speeds give a progressively finer scatter.
    crunch = np.zeros_like(t)
    for i in range(22):
        if i == 0:
            delay, length, amp = 0.0, 0.062, 1.0
            src = recordings["crash"]
            offset = rng.uniform(1.04, 1.17)
        else:
            delay = 0.008 + rng.beta(1.25, 2.6) * 0.32
            length = rng.uniform(0.009, 0.035)
            amp = rng.uniform(0.19, 0.56) * np.exp(-delay / 0.105)
            src = recordings["crumble"]
            offset = rng.uniform(0.50, 2.54)
        k = round(length * FS)
        # A short one-sided strike window keeps the front dry; no plate poles enter this source.
        grain = src[round(offset * FS) : round(offset * FS) + k]
        age = np.arange(k) / FS
        env = (
            smooth(age / 0.0014)
            * np.exp(-3 * age / length)
            * smooth((length - age) / 0.003)
        )
        add_at(crunch, round(delay * FS), amp * env * grain / rms(grain))
    y = colour(
        ground / rms(ground) + 0.58 * crunch / rms(crunch),
        np.array([0.765, 0.11, 0.112, 0.013]),
    )
    y *= smooth(t / 0.001) * smooth((t[-1] - t) / 0.018)
    return y / rms(y[: round(0.09 * FS)]) * (impulse / 145) ** 0.70


def mouth(reference, rng):
    t = np.arange(round((VOICE_END - VOICE_START) * FS)) / FS
    span = t[-1]
    jaw = np.interp(
        t,
        [0, 0.28, 0.54, 0.96, 1.13, 1.44, span],
        [0.09, 0.61, 0.48, 1, 0.83, 0.40, 0.05],
    )
    folds = np.zeros_like(t)
    aperture = np.zeros_like(t)
    pulses = []
    start = 0
    while start < len(t):
        hz = np.clip((47 + 37 * jaw[start]) * np.exp(rng.normal(0, 0.115)), 40, 95)
        period = round(FS / hz)
        phase = np.arange(min(period, len(t) - start)) / period
        # Unequal ventricular loading, asymmetric opening/closure and an irregular wet doublet.
        strength = rng.uniform(0.73, 1.21) * (0.58 if len(pulses) % 2 else 1.0)
        opening = rng.uniform(0.45, 0.64)
        flow = smooth(phase / opening) * smooth((opening + 0.10 - phase) / 0.10)
        release = np.exp(-0.5 * ((phase - opening) / rng.uniform(0.027, 0.075)) ** 2)
        doublet = np.exp(
            -0.5 * ((phase - opening - rng.uniform(0.08, 0.16)) / 0.055) ** 2
        )
        sl = slice(start, start + len(phase))
        aperture[sl] = flow
        folds[sl] = strength * (
            flow - 2.35 * release - rng.uniform(0.15, 0.79) * doublet
        )
        pulses.append([start / FS, FS / period])
        start += period
    jet = band(rng.normal(size=len(t)), 90, 4100)
    drive = folds + (0.11 + 0.38 * aperture) * jet / rms(jet)
    # Cross-synthesis transfers a coarse pressure envelope, never recorded phases or pitch.
    # The donor phrase has a bark, a catch and a falling release inside the scored gesture.
    ref = reference[round(4.10 * FS) : round(5.80 * FS)]
    opts = {"fs": FS, "nperseg": 1536, "noverlap": 1296}
    f, times, src = signal.stft(drive, **opts)
    _, _, donor = signal.stft(ref, **opts)
    donor_env = np.sqrt(ndimage.gaussian_filter(abs(donor) ** 2, (2.3, 2.0)))
    drive_env = np.sqrt(ndimage.gaussian_filter(abs(src) ** 2, (2.3, 3.0)))
    jaw_hop = np.interp(times, t, jaw)
    shaped = np.empty_like(src)
    for i, opening in enumerate(jaw_hop):
        # Stretch the reference tract as a whole; the teeth and larynx share this jaw trajectory.
        scale = 0.74 + 0.57 * opening
        envelope = np.interp(f / scale, f, donor_env[:, i])
        shaped[:, i] = src[:, i] * envelope / np.maximum(drive_env[:, i], 0.00008)
    _, y = signal.istft(shaped, **opts)
    y = colour(y[: len(t)], np.array([0.208, 0.307, 0.449, 0.036]))
    y *= smooth(t / 0.045) * smooth((span - t) / 0.14)
    source = np.zeros(N)
    add_at(source, round(VOICE_START * FS), y / rms(y) * 0.85)
    # Pre-roar intake opens the reach lane with very little vowel energy.
    t_all = np.arange(N) / FS
    air = band(rng.normal(size=N), 36, 102)
    env = smooth((t_all - 2.68) / 0.64) * smooth((3.79 - t_all) / 0.20)
    source += 0.15 * env * air / rms(air)
    return source, np.array(pulses)


def propagate(source, position, send):
    ir, gains, delay, path = room.chamber(position)
    track = np.zeros((N, 2))
    whole = int(delay)
    skew = delay - whole
    add_at(track, whole, source[:, None] * gains * (1 - skew))
    add_at(track, whole + 1, source[:, None] * gains * skew)
    for ch in range(2):
        conv = signal.fftconvolve(source, ir[:, ch])
        m = min(N, len(conv))
        track[:m, ch] += send * conv[:m]
    return track, path


def render(refs):
    rng = np.random.default_rng(SEED)
    recordings = {
        key: band(refs[key].mean(axis=1), 145, 2700) for key in ("crash", "crumble")
    }
    stone = np.zeros((N, 2))
    events = []
    # 96 Hz Study 03 solve (56880a66). The horizontal support pins are sampled at
    # touchdown. Surface height is the floor, and normal impulse is an authored estimate.
    contacts = [
        # tick, body row, world x/z in metres, impulse in N·s
        (0, 61, 3.439, -2.352, 40),
        (24, 49, 1.636, -0.075, 56),
        (48, 36, 1.829, -3.062, 42),
        (72, 24, -0.845, -1.931, 54),
        (96, 61, 2.086, -1.322, 44),
        (120, 49, 0.284, 0.955, 59),
        (144, 36, 0.477, -2.032, 45),
        (168, 24, -2.198, -0.901, 58),
        (192, 61, 0.734, -0.292, 47),
        (216, 49, -1.025, 1.952, 61),
        (240, 36, -0.531, -1.265, 51),
        (264, 24, -2.861, -0.396, 57),
        (285, 61, 0.850, -0.580, 70),
        (326, 36, -0.850, -0.500, 77),
        (544, 10, -0.43, 1.12, 128),
        (580, 13, 0.43, 1.16, 117),
        (612, 10, -0.43, 1.12, 152),
    ]
    limbs = {
        61: "right hind",
        49: "right knuckle",
        36: "left hind",
        24: "left knuckle",
        10: "left chest",
        13: "right chest",
    }
    for tick, row, x, z, impulse in contacts:
        chest = row in (10, 13)
        position = [x, 1.74 if chest else 0.045, z]
        hit = impact(impulse, 4.2 if chest else 8.7, recordings, rng)
        sound, path = propagate(hit, position, 0.17 if chest else 0.22)
        add_at(stone, tick * FS // 96, sound)
        events.append(
            {
                "tick": tick,
                "frame": tick / 4,
                "row": row,
                "kind": limbs[row],
                "impulse_Ns": impulse,
                "arrival_s": tick / 96 + path["direct_ms"] / 1000,
                **path,
            }
        )
    source, pulses = mouth(refs["roar"].mean(axis=1), rng)
    voice, path = propagate(source, room.MOUTH, 0.44)
    fade = smooth((room.SECONDS - np.arange(N) / FS) / 0.070)[:, None]
    voice *= fade
    stone *= fade
    master = stone + voice
    gain = 0.86 / max(room.true_peak(x) for x in (stone, voice, master))
    return [x * gain for x in (stone, voice, master)], events, pulses, path, gain


def stone_gates(p):
    return {
        "sub_65_to_85pct": 0.65 <= p["sub"] <= 0.85,
        "treble_below_3pct": p["above_1800"] < 0.03,
    }


def roar_gates(p):
    return {
        "chest_25_to_38pct": 0.25 <= p["chest"] <= 0.38,
        "bark_35_to_50pct": 0.35 <= p["bark"] <= 0.50,
        "treble_below_6pct": p["above_1800"] < 0.06,
    }


def vocal_contour(x):
    # Centroid of the audible bark tracks the exported vowel independently of source controls.
    f, ts, z = signal.stft(x.T, FS, nperseg=2048, noverlap=1808)
    use = (f >= 400) & (f < 1800)
    power = (abs(z[:, use, :]) ** 2).sum(axis=0)
    centroid = (f[use] @ power) / np.maximum(power.sum(axis=0), 1e-20)
    return [
        float(np.median(centroid[(ts >= a) & (ts < b)]))
        for a, b in ((3.92, 4.10), (4.65, 4.88), (5.10, 5.32))
    ]


def fixed_ridge(x, min_hz=300):
    # Count fixed-frequency peaks that persist above both neighbours and the frame floor.
    f, _, z = signal.stft(x.T, FS, nperseg=2048, noverlap=1808)
    mag = np.sqrt((abs(z) ** 2).mean(axis=0))
    db = 20 * np.log10(np.maximum(mag, 1e-12))
    local = ndimage.median_filter(db, size=(11, 1))
    masks = (
        (db > local + 8)
        & (db > db.max() - 32)
        & (db == ndimage.maximum_filter1d(db, size=3, axis=0))
    )
    longest, freq = 0, None
    for i in np.flatnonzero((f >= min_hz) & (f <= 5000)):
        edges = np.flatnonzero(np.diff(np.r_[False, masks[i], False]))
        length = int((edges[1::2] - edges[::2]).max(initial=0))
        if length > longest:
            longest, freq = length, float(f[i])
    return {"duration_s": longest * 240 / FS, "frequency_hz": freq}


def compare_plot(path, rows):
    import matplotlib.pyplot as plt
    from PIL import Image

    fig, axs = plt.subplots(
        len(rows), 1, figsize=(12, 12.4), dpi=120, sharex=True, sharey=True
    )
    fig.subplots_adjust(left=0.10, right=0.87, top=0.91, bottom=0.06, hspace=0.20)
    fig.patch.set_facecolor("#111820")
    fig.text(
        0.10,
        0.956,
        "Stone contacts and gorilla phonation",
        fontsize=25,
        color="white",
        weight="bold",
    )
    fig.text(
        0.10,
        0.931,
        "First eight seconds   ·   stereo power   ·   same scale relative to each recording’s peak",
        color="#c6d2d8",
        fontsize=11,
    )
    for ax, (name, x) in zip(axs, rows):
        f, t, z = signal.stft(x[:N].T.astype(np.float32), FS, nperseg=2048, noverlap=1568)
        # Store only visible cells. The common 10 ms hop resolves the shortest gravel contacts.
        visible = (f > 0) & (f <= 8100)
        e = (abs(z[:, visible]) ** 2).sum(axis=0)
        ax.set_facecolor("#0b0c12")
        mesh = ax.pcolormesh(
            t,
            f[visible],
            10 * np.log10(np.maximum(e / e.max(), 1e-9)),
            cmap="magma",
            vmin=-63,
            vmax=0,
            shading="auto",
            rasterized=True,
        )
        ax.set(
            yscale="log",
            ylim=(24, 8000),
            xlim=(0, 8),
            yticks=[60, 400, 1800],
            yticklabels=["60", "400", "1.8k"],
        )
        ax.tick_params(colors="#c1cfd5", labelsize=8)
        ax.text(
            0.008,
            0.86,
            name,
            transform=ax.transAxes,
            fontsize=10,
            color="white",
            bbox={"facecolor": "#10151b", "alpha": 0.83, "edgecolor": "none", "pad": 3},
        )
    axs[-1].set_xlabel("Time from file start (s)", color="white")
    fig.text(0.035, 0.49, "Frequency (Hz)", rotation=90, color="white")
    cax = fig.add_axes([0.895, 0.38, 0.012, 0.23])
    bar = fig.colorbar(mesh, cax=cax, ticks=[-60, -40, -20, 0])
    bar.ax.tick_params(colors="white")
    bar.set_label("Relative power (dB)", color="white")
    fig.canvas.draw()
    Image.fromarray(np.asarray(fig.canvas.buffer_rgba())[:, :, :3]).save(
        path, quality=95, method=6
    )
    plt.close(fig)


def score(out, refs, events, pulses, path, gain):
    # Reopen each delivered integer file; every gate below operates on these samples or their controls.
    stone, voice, master = tracks = [load_pcm(out / name) for name in FILES]
    voiced = slice(round(3.83 * FS), round(5.46 * FS))
    arrivals = [round(ev["arrival_s"] * FS) for ev in events]
    files = {}
    for name, x in zip(FILES, tracks):
        active = (
            np.concatenate([x[i : i + round(0.075 * FS)] for i in arrivals])
            if name == FILES[0]
            else x[voiced]
        )
        p = power_shares(x)
        m = room.measure(x, active)
        m["active_window"] = (
            "first 75 ms after each direct arrival"
            if name == FILES[0]
            else "3.83–5.46 s"
        )
        m["whole_file_energy_fraction"] = p
        m["integrated_lufs"], m["independent_dbtp"] = room.loudness(out / name)
        m["pass"]["independent_true_peak"] = m["independent_dbtp"] <= room.db(0.92)
        m["pass"]["format"] = x.shape == (N, 2)
        if name == FILES[0]:
            m["pass"].update(stone_gates(p))
        else:
            m["pass"].update(roar_gates(p))
        files[name] = m
    for ev, i in zip(events, arrivals):
        ev["window_s"] = [i / FS, i / FS + 0.24]
        for name, x in (("isolated", stone), ("master", master)):
            p = power_shares(x[i : i + round(0.24 * FS)])
            ev[name] = {"energy_fraction": p, "pass": stone_gates(p)}
    active = {}
    for name, x in (("isolated", voice), ("master", master)):
        p = power_shares(x[voiced])
        active[name] = {"energy_fraction": p, "pass": roar_gates(p)}
    pulse_phase = [
        float(np.median(pulses[(pulses[:, 0] >= a) & (pulses[:, 0] < b), 1]))
        for a, b in ((0, 0.20), (0.85, 1.14), (1.43, 1.67))
    ]
    center = vocal_contour(voice)
    ridges = {
        kind: fixed_ridge(x) for kind, x in (("stone", stone), ("voice", voice[voiced]))
    }
    packet = json.loads((out / "audio_signals_v4.json").read_text())
    frames = np.array(packet["rates"]["24"]["rows"])
    ticks = np.array(packet["rates"]["96"]["rows"])
    shock = [float(np.max(ticks[i * 96 // FS : i * 96 // FS + 6, 2])) for i in arrivals]
    idle = (frames[:61, 1].max(), frames[163:, 1].max())
    extra = {
        "stem_sum_within_one_pcm24_lsb": abs(master - stone - voice).max() <= 2**-23,
        "pulse_rate_40_to_95_hz": pulses[:, 1].min() >= 39.99
        and pulses[:, 1].max() <= 95.1,
        "pulse_medians_rise_then_fall": pulse_phase[1]
        > max(pulse_phase[0], pulse_phase[2]) + 12,
        "delivered_bark_centroid_rises_then_falls": center[1]
        > max(center[0], center[2]) + 30,
        "stone_fixed_ridge_under_90ms": ridges["stone"]["duration_s"] < 0.09,
        "voice_fixed_ridge_under_180ms": ridges["voice"]["duration_s"] < 0.18,
        "control_row_counts": ticks.shape == (768, 4) and frames.shape == (192, 4),
        "controls_in_range": np.all((ticks >= 0) & (ticks <= 1))
        and np.all((frames >= 0) & (frames <= 1)),
        "all_contact_shocks": min(shock) >= 0.10,
        "walk_and_stance_light_zero": idle[0] == 0 and idle[1] == 0,
        "inhale_reach_precedes_roar": np.max(frames[66:90, 0]) > 0.12
        and np.max(frames[66:90, 1]) < 0.05,
    }
    gates = [m["pass"] for m in files.values()] + [
        entry["pass"] for entry in active.values()
    ]
    gates += [ev[k]["pass"] for ev in events for k in ("isolated", "master")]
    gates.append(extra)
    qa = {
        "seed": SEED,
        "common_gain": gain,
        "objective_pass": all(all(g.values()) for g in gates),
        "power_estimator": "whole-window one-sided real FFT squared pressure summed across ears / full-band total, including DC and Nyquist; fractions",
        "reference_power": {key: power_shares(x) for key, x in refs.items()},
        "files": files,
        "master_scoring": "Whole-file composition and treble; 240 ms received contacts and 3.83–5.46 s roar scored against their own source targets.",
        "voiced_window": active,
        "events": events,
        "mouth_path": path,
        "voice": {
            "reference_envelope_s": [4.10, 5.80],
            "pulse_count": len(pulses),
            "pulse_rate_range_hz": [
                float(pulses[:, 1].min()),
                float(pulses[:, 1].max()),
            ],
            "pulse_phase_medians_hz": pulse_phase,
            "delivered_bark_centroid_phase_medians_hz": center,
        },
        "fixed_ridges": ridges,
        "maximum_stem_sum_error": float(abs(master - stone - voice).max()),
        "controls": {
            "rows_96_24_hz": [len(ticks), len(frames)],
            "shock_at_contacts": shock,
            "max_light_walk_stance": list(map(float, idle)),
        },
        "additional_gates": {k: bool(v) for k, v in extra.items()},
    }
    (out / "audio_qa_v4.json").write_text(
        json.dumps(qa, indent=2, allow_nan=False) + "\n"
    )
    return qa, tracks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--references",
        type=Path,
        required=True,
        help="Root of the gorilla_study reference pack",
    )
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    refs = {key: load_pcm(args.references / name) for key, name in REFERENCE.items()}
    tracks, events, pulses, mouth_path, gain = render(refs)
    for name, x in zip(FILES, tracks):
        finite(x, name)
        if abs(x).max() >= 1:
            raise ValueError(f"PCM overflow in {name}")
        wavfile.write(args.out / name, FS, np.rint(x * 2**23).astype(np.int32) << 8)
    subprocess.run(
        [
            sys.executable,
            str(Path(__file__).with_name("extract_signals.py")),
            str(args.out / FILES[2]),
            "--stems",
            str(args.out / FILES[1]),
            str(args.out / FILES[0]),
            "--out",
            str(args.out),
            "--output-name",
            "audio_signals_v4.json",
        ],
        check=True,
    )
    qa, (stone, voice, master) = score(args.out, refs, events, pulses, mouth_path, gain)
    compare_plot(
        args.out / "audio_v4_vs_real_refs_spectrogram.webp",
        [
            ("Real rock crumble", refs["crumble"]),
            ("Real ground crash", refs["crash"]),
            ("V4  /  isolated stone", stone),
            ("Real gorilla calls", refs["roar"]),
            ("V4  /  isolated mouth and cavern", voice),
            ("V4  /  eight-second master", master),
            ("Rejected v3  /  decoded movie", refs["v3"]),
        ],
    )
    print(
        json.dumps(
            {
                "objective_pass": qa["objective_pass"],
                "files": FILES,
                "master_sha256": hashlib.sha256(
                    (args.out / FILES[2]).read_bytes()
                ).hexdigest(),
            }
        )
    )
    if not qa["objective_pass"]:
        raise SystemExit("failed gates in audio_qa_v4.json")


if __name__ == "__main__":
    main()
