#!/usr/bin/env python3
# /// script
# requires-python = "==3.12.*"
# dependencies = [
#     "numpy==2.2.6",
#     "scipy==1.15.3",
#     "matplotlib==3.10.3",
#     "Pillow==11.2.1",
# ]
# ///
"""Render the 8 s golem soundtrack with uv run --script ... --out-dir DIR.

FFmpeg meters the exported PCM. The dry stem and master share a single gain.
"""
import argparse
from itertools import product
import json
from pathlib import Path
import subprocess
import wave

import matplotlib
import numpy as np
from scipy import interpolate, signal

matplotlib.use("Agg")
from matplotlib import pyplot as plt

RATE = 48_000
FPS = 24
DURATION = 8.0
SEED = 20261204
AIR_SPEED = 343.0
OBSIDIAN_SPEED = 5800.0
OBSIDIAN_DENSITY = 2400.0
AIR_DENSITY = 1.2
IR_SECONDS = 2.4
IR_EXPORT_GAIN = 0.8
MASTER_DBTP = -1.5
CHAMBER_LEAK_HZ = 44.0
LATE_IR_NORM = 0.10

BEATS = (
    ("Knuckle walk", 0.0, 2.4),
    ("Turn", 2.4, 3.6),
    ("Roar", 3.6, 5.4),
    ("Chest beats", 5.4, 6.6),
    ("Stance", 6.6, 8.0),
)
FOOTFALLS = (
    # Frame, side, peak force mix, relative mode tuning, supporting contact.
    (3, -0.46, 0.54, 1.06, "knuckle"),
    (15, 0.36, 0.46, 0.97, "rear foot"),
    (28, 0.43, 0.70, 0.95, "knuckle"),
    (40, -0.34, 0.50, 0.92, "rear foot"),
    (52, -0.27, 0.82, 0.86, "knuckle"),
)
CHEST_BEATS = (
    (132, -0.24, 0.87, 1.02, "left fist"),
    (141, 0.22, 0.81, 1.07, "right fist"),
    (150, -0.20, 1.02, 0.96, "left fist"),
)
CHEST_HELMHOLTZ_HZ = AIR_SPEED / (2 * np.pi) * np.sqrt(0.014 / (0.052 * 0.080))


def samples(seconds):
    return round(seconds * RATE)


def db(amplitude):
    return 20 * np.log10(np.maximum(amplitude, 1e-15))


def smoothstep(value):
    u = np.clip(value, 0.0, 1.0)
    return u**2 * (3 - 2 * u)


def bandpass(x, low, high):
    sos = signal.butter(2, (low, high), btype="bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def add_panned(track, start, mono, pan):
    angle = (pan + 1) * np.pi / 4
    track[start:start + len(mono)] += mono[:, None] * np.array([np.cos(angle), np.sin(angle)])


def impact(rng, size, tuning, contact_ms, modes, grit, grit_band):
    t = np.arange(size) / RATE
    ring = np.zeros_like(t)
    for frequency, t60, amplitude in modes:
        ring += amplitude * np.exp(-np.log(1000) * t / t60) * np.sin(2 * np.pi * frequency * tuning * t)

    # Contact force rises and unloads over a finite interval. The broader foot
    # contact removes more high partials than the sternum plate strike.
    count = samples(contact_ms / 1000)
    force = np.sin(np.pi * (np.arange(count) + 0.5) / count)
    response = signal.fftconvolve(force / force.sum(), ring)[:size]
    response[0] = 0.0  # The modal Green function starts at zero displacement.
    spall = bandpass(rng.standard_normal(size), *grit_band)
    response += grit * spall * smoothstep(t / 0.0014) * np.exp(-t / 0.011)
    response *= smoothstep((t[-1] - t) / 0.034)
    return response / np.max(np.abs(response))


def render_impacts(track, rng):
    foot_modes = (
        (44, 0.31, 1.00), (67, 0.20, 0.43), (114, 0.17, 0.30),
        (198, 0.13, 0.20), (381, 0.15, 0.17), (713, 0.09, 0.09),
    )
    chest_modes = (
        (CHEST_HELMHOLTZ_HZ, 0.41, 1.00), (54, 0.21, 0.39),
        (163, 0.28, 0.41), (247, 0.29, -0.25),
        (416, 0.18, 0.15), (960, 0.10, 0.11),
    )
    events = []
    for frame, pan, level, tuning, limb in FOOTFALLS:
        start = frame * RATE // FPS
        knuckle = limb == "knuckle"
        sound = impact(
            rng, min(samples(0.32), samples(BEATS[0][2]) - start), tuning,
            5.5 if knuckle else 9.0, foot_modes, 0.39 if knuckle else 0.20, (390, 4700),
        )
        add_panned(track, start, level * sound, pan)
        events.append({"cue": limb, "frame": frame, "sample": start, "time_s": start / RATE})
    for frame, pan, level, tuning, fist in CHEST_BEATS:
        start = frame * RATE // FPS
        sound = impact(
            rng, min(samples(0.35), samples(BEATS[3][2]) - start), tuning,
            3.8, chest_modes, 0.23, (520, 3250),
        )
        add_panned(track, start, level * sound, pan)
        events.append({"cue": f"chest beat, {fist}", "frame": frame, "sample": start, "time_s": start / RATE})
    return events


def resonant_band(x, frequency, bandwidth):
    # Demodulation makes the moving complex pole a fixed one-pole filter.
    phase = np.exp(2j * np.pi * np.cumsum(np.broadcast_to(frequency, x.shape)) / RATE)
    radius = np.exp(-np.pi * bandwidth / RATE)
    return 2 * np.real(signal.lfilter([1 - radius], [1, -radius], x * phase.conj()) * phase)


def render_roar(rng, size):
    t = np.arange(size) / RATE
    knots = [0.0, 0.11, 0.34, 0.60, 0.82, 1.04, 1.23, 1.52, 1.8]
    f0 = interpolate.PchipInterpolator(knots, [88, 104, 134, 124, 117, 108, 114, 94, 79])(t)
    flutter = bandpass(rng.standard_normal(size), 7, 32)
    f0 += 4.0 * np.tanh(flutter / np.std(flutter))
    pressure = interpolate.PchipInterpolator(knots, [0.04, 0.58, 1.0, 0.85, 0.72, 0.94, 0.68, 0.42, 0.02])(t)
    gate = smoothstep(t / 0.049) * smoothstep((t[-1] - t) / 0.115)

    phase = np.cumsum(f0) / RATE
    cycles = phase.astype(int)
    boundaries = np.r_[0, np.flatnonzero(np.diff(cycles)) + 1]
    amplitude = np.empty(len(boundaries))
    state = 0.035
    for cycle, start in enumerate(boundaries):
        # Flip normal form of a pressure-loaded fold evaluated once per closure.
        # A small aerodynamic perturbation seeds departure from the unstable zero.
        mu = 0.78 * pressure[start] - 0.24
        state = -(1 + mu) * state + state**3 + 0.021 * rng.standard_normal()
        amplitude[cycle] = 1.0 + 1.02 * state

    # Smooth opening over most of the cycle, followed by a faster fold closure.
    cycle_phase = phase - cycles
    open_quotient = 0.73 - 0.22 * pressure
    closure = open_quotient - (0.12 - 0.063 * pressure)
    opening = 0.5 - 0.5 * np.cos(np.pi * np.minimum(cycle_phase / closure, 1))
    closing = 0.5 + 0.5 * np.cos(
        np.pi * np.clip((cycle_phase - closure) / (open_quotient - closure), 0, 1)
    )
    aperture = opening * closing
    flow = aperture * amplitude[cycles] * np.sqrt(pressure)
    radiation = np.diff(flow, prepend=0.0) * RATE / 1000
    aspiration = bandpass(rng.standard_normal(size), 280, 5600)
    turbulent = aspiration * np.sqrt(aperture + 0.03) * pressure

    # Jaw extension moves the tract resonances up while the massive thorax
    # retains a broad, low resonance through the open-throat section.
    jaw = smoothstep((t - 0.015) / 0.28) * smoothstep((1.78 - t) / 0.36)
    excitation = radiation + 0.26 * turbulent
    voice = (
        0.15 * excitation
        + 1.44 * resonant_band(excitation, 127.0, 113)
        + 0.52 * resonant_band(excitation, 212.0, 135)
        + 1.17 * resonant_band(excitation, 254 + 160 * jaw, 155)
        + 0.65 * resonant_band(excitation, 690 + 270 * jaw, 200)
        + 0.35 * resonant_band(excitation, 1430 + 390 * jaw, 360)
        + 0.18 * turbulent
    )
    voice = bandpass(voice, 28, 7900)
    voice *= gate * (0.40 + 0.60 * pressure)
    voice *= 1.23 / np.max(np.abs(voice))

    window = (t > 0.51) & (t < 1.18)
    taper = signal.windows.hann(np.count_nonzero(window), sym=False)

    def subharmonic_db(x):
        source = x[window] * taper
        fundamental = np.dot(source, np.exp(-2j * np.pi * phase[window]))
        subharmonic = np.dot(source, np.exp(-1j * np.pi * phase[window]))
        return float(db(np.abs(subharmonic / fundamental)))

    return voice, {
        "nominal_fold_rate_hz": [float(f0.min()), float(f0.max())],
        "tracked_interval_s": [BEATS[2][1] + 0.51, BEATS[2][1] + 1.18],
        "glottal_half_f0_to_f0_db": subharmonic_db(radiation),
        "dry_half_f0_to_f0_db": subharmonic_db(voice),
    }


def deposit_fractional(taps, delay_s, amplitude):
    index = int(delay_s * RATE)
    fraction = delay_s * RATE - index
    taps[index:index + 2] += amplitude * np.array([1 - fraction, fraction])


def early_paths(room, source, receiver, pressure_reflection, size):
    indices = np.array([n for n in product(range(-2, 3), repeat=3) if 0 < sum(map(abs, n)) <= 2])
    hits = np.abs(indices)
    # Odd image cells mirror the emitter across their near wall.
    images = 2 * ((indices + 1) // 2) * room + np.where(indices % 2, -source, source)
    lengths = np.linalg.norm(images - receiver, axis=1)
    direct = np.linalg.norm(source - receiver)
    specularity = np.array([0.66, 0.60, 0.73])  # Loss into joints and diffuse scatter per wall.
    air_delays = (lengths - direct) / AIR_SPEED
    rock_delays = lengths / OBSIDIAN_SPEED
    air = np.zeros(size)
    rock = np.zeros(size)
    for order in (1, 2):
        taps = np.zeros(size)
        for length, delay, wall_hits in zip(lengths, air_delays, hits):
            if wall_hits.sum() == order:
                gain = 0.46 * direct / length * np.prod((pressure_reflection * specularity)**wall_hits)
                deposit_fractional(taps, delay, gain)
        lowpass = signal.butter(1, 9700 / order, fs=RATE, output="sos")
        air += signal.sosfilt(lowpass, taps)
    for length, delay, wall_hits in zip(lengths, rock_delays, hits):
        # Shared emitter mechanics couple to the rock. The small radiated
        # fraction models boundary motion driving the air at the receiver.
        gain = 0.23 * direct / length * np.prod(specularity**wall_hits)
        deposit_fractional(rock, delay, gain)
    return air, bandpass(rock, 460, 7350), {
        "paths_per_medium": len(lengths),
        "first_air_return_ms": float(1000 * air_delays.min()),
        "first_rock_return_ms": float(1000 * rock_delays.min()),
    }


def modal_tail(room, source, receivers, size):
    cutoff = 210
    limits = np.ceil(2 * room * cutoff / AIR_SPEED).astype(int)
    indices = np.array(list(product(*(range(limit + 1) for limit in limits))))
    frequencies = AIR_SPEED / 2 * np.linalg.norm(indices / room, axis=1)
    in_band = (frequencies >= 24.0) & (frequencies < cutoff)
    indices = indices[in_band]
    frequencies = frequencies[in_band]

    # Rigid-wall eigenfunctions evaluated at both ends of the impulse path.
    # The 1/f factor comes from the damped wave-equation impulse response.
    wavenumbers = np.pi * indices / room
    source_weight = np.cos(wavenumbers * source).prod(axis=1)
    receiver_weight = np.cos(wavenumbers[:, None, :] * receivers).prod(axis=2)
    norm = 2 ** np.count_nonzero(indices, axis=1)
    taper = smoothstep((cutoff - frequencies) / 55)
    # The opening relieves slow pressure swings. Keep the wall eigenfunctions
    # for geometry while approximating the opening with first-order leakage.
    radiation = frequencies / np.hypot(frequencies, CHAMBER_LEAK_HZ)
    gains = (norm * source_weight * radiation * taper / frequencies)[:, None] * receiver_weight

    modal_rate = 2000  # Adequate bandwidth for the low modes before bandlimited interpolation.
    t = np.arange(round(IR_SECONDS * modal_rate)) / modal_rate
    t60 = 1.68 / np.sqrt(1 + (frequencies / 98) ** 1.55)
    late = np.zeros((t.size, 2))
    for frequency, decay, gain in zip(frequencies, t60, gains):
        response = np.sin(2 * np.pi * frequency * t) * np.exp(-np.log(1000) * t / decay)
        late[:, 0] += gain[0] * response
        late[:, 1] += gain[1] * response
    late = signal.resample_poly(late, RATE // modal_rate, 1, axis=0)[:size]
    t = np.arange(size) / RATE
    late *= (smoothstep((t - 0.034) / 0.074) * smoothstep((t[-1] - t) / 0.10))[:, None]
    # Calibrate the diffuse return so its longest modes stay behind contact.
    late *= LATE_IR_NORM / np.sqrt(np.mean(np.sum(late**2, axis=0)))
    return late, len(frequencies)


def chamber_ir():
    room = np.array([18.0, 12.8, 8.6])
    source = np.array([6.1, 5.3, 2.9])
    receivers = np.array([[10.3, 6.42, 2.25], [10.3, 7.08, 2.25]])
    rock_impedance = OBSIDIAN_DENSITY * OBSIDIAN_SPEED
    air_impedance = AIR_DENSITY * AIR_SPEED
    reflect = (rock_impedance - air_impedance) / (rock_impedance + air_impedance)
    size = samples(IR_SECONDS)
    late, mode_count = modal_tail(room, source, receivers, size)
    ir = late.copy()
    arrivals = {}
    for channel, receiver in enumerate(receivers):
        air, rock, times = early_paths(room, source, receiver, reflect, size)
        ir[:, channel] += air + rock
        ir[0, channel] = 1.0  # Direct already arrives at the frame-aligned dry cue.
        arrivals["left" if channel == 0 else "right"] = times
    return ir, {
        "room_dimensions_m": room.tolist(),
        "source_m": source.tolist(),
        "receivers_m": receivers.tolist(),
        "air_speed_m_s": AIR_SPEED,
        "obsidian_longitudinal_speed_m_s": OBSIDIAN_SPEED,
        "obsidian_impedance_rayl": rock_impedance,
        "ideal_air_to_rock_pressure_reflection": reflect,
        "arrivals": arrivals,
        "cavity_mode_count": mode_count,
        "modal_leakage_knee_hz": CHAMBER_LEAK_HZ,
        "late_onset_ms": 34,
        "late_ir_l2_norm": LATE_IR_NORM,
        "ir_export_gain": IR_EXPORT_GAIN,
    }


def true_peak(x):
    return float(np.max(np.abs(signal.resample_poly(x, 4, 1, axis=0, window=("kaiser", 8.6)))))


def write_pcm24(path, audio):
    if audio.ndim != 2 or audio.shape[1] != 2:
        raise ValueError(f"{path.name} must be stereo")
    if not np.isfinite(audio).all() or np.max(np.abs(audio)) >= 1:
        raise ValueError(f"{path.name} contains non-finite or full-scale samples")
    scale = 1 << 23
    pcm = np.rint(audio * scale).astype(np.int32)
    if np.any(np.abs(pcm) >= scale - 1):
        raise ValueError(f"{path.name} rounds to full scale")
    packed = ((pcm[..., None] >> np.array([0, 8, 16])) & 255).astype(np.uint8)
    with wave.open(str(path), "wb") as wav:
        wav.setparams((2, 3, RATE, len(audio), "NONE", "not compressed"))
        wav.writeframes(packed.tobytes())


def meter_file(path, audio):
    result = subprocess.run(
        ["ffmpeg", "-nostdin", "-hide_banner", "-i", str(path), "-af", "loudnorm=print_format=json",
         "-f", "null", "-"],
        check=True, capture_output=True, text=True,
    )
    loudness = json.loads(result.stderr[result.stderr.rfind("{"):result.stderr.rfind("}") + 1])
    with wave.open(str(path), "rb") as wav:
        frames = wav.getnframes()
        if frames != len(audio) or (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (RATE, 2, 3):
            raise ValueError(f"{path.name} has an unexpected PCM header")
    return {
        "duration_s": frames / RATE,
        "frames": frames,
        "channels": 2,
        "sample_rate_hz": RATE,
        "pcm_bits": 24,
        "integrated_lufs": float(loudness["input_i"]),
        "true_peak_dbtp": float(loudness["input_tp"]),
        "sample_peak_dbfs": float(db(np.max(np.abs(audio)))),
        "clipped_samples": int(np.count_nonzero(np.abs(audio) >= 1)),
    }


def energy_decay(ir, low, high):
    filtered = np.stack([bandpass(channel, low, high) for channel in ir.T], axis=1)
    power = np.sum(filtered**2, axis=1)
    remaining = np.cumsum(power[::-1])[::-1]
    return db(np.sqrt(remaining / remaining[0]))


def decay_time(t, curve):
    # Report a T20 extrapolation so the noise-floor-free numerical tail does
    # not pretend to be a measured 60 dB decay of a real room.
    fit = (curve <= -5) & (curve >= -25)
    return float(-60 / np.polyfit(t[fit], curve[fit], 1)[0])


def write_diagnostic(path, master, dry, events, ir_t, decays):
    fig = plt.figure(figsize=(13.2, 8.6), dpi=145, facecolor="#f7f5ef", layout="constrained")
    grid = fig.add_gridspec(3, 2, height_ratios=(1.0, 2.15, 1.1), width_ratios=(30, 1))
    wave_ax = fig.add_subplot(grid[0, 0])
    spec_ax = fig.add_subplot(grid[1, 0], sharex=wave_ax)
    decay_ax = fig.add_subplot(grid[2, 0])
    color_ax = fig.add_subplot(grid[1, 1])
    fig.suptitle("Obsidian golem roar", x=0.08, ha="left", fontsize=21, fontweight="bold")

    # Show true min/max magnitude per plotting bin so narrow impacts stay visible.
    block = 160
    t = (np.arange(len(master) // block) + 0.5) * block / RATE
    for stem, color, label, alpha in (
        (master, "#416985", "Master", 0.60), (dry, "#a14c2a", "Dry", 0.70)
    ):
        bins = stem.reshape(-1, block, 2)
        wave_ax.fill_between(t, bins.min(axis=(1, 2)), bins.max(axis=(1, 2)),
                             color=color, label=label, alpha=alpha, linewidth=0)
    wave_ax.set_ylim(-1, 1)
    wave_ax.set_ylabel("PCM amplitude")
    wave_ax.legend(loc="lower right", frameon=False, ncols=2)
    wave_ax.tick_params(labelbottom=False)

    n_fft = 4096
    window = signal.windows.hann(n_fft, sym=False)
    freqs, spec_t, spectrum = signal.stft(
        master.T, fs=RATE, window=window, nperseg=n_fft, noverlap=n_fft - 256, boundary="zeros"
    )
    magnitudes = 2 * np.sqrt(np.mean(np.abs(spectrum)**2, axis=0))
    in_view = (freqs >= 22) & (freqs <= 9000)
    image = spec_ax.pcolormesh(spec_t, freqs[in_view], db(magnitudes[in_view]),
                              cmap="magma", shading="auto", vmin=-92, vmax=-17)
    fig.colorbar(image, cax=color_ax, label="dBFS per bin")
    spec_ax.set(yscale="log", ylim=(30, 8000), ylabel="Frequency (Hz)", xlabel="Shot time (s)")
    spec_ax.set_yticks([32, 64, 125, 250, 500, 1000, 2000, 4000, 8000],
                      labels=["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k"])
    spec_ax.set_xlim(0, DURATION)
    spec_ax.set_xticks(np.arange(0, DURATION + 0.5, 0.5))
    for label, start, end in BEATS:
        wave_ax.text((start + end) / 2, 1.06, label, transform=wave_ax.get_xaxis_transform(),
                     ha="center", fontweight="bold", fontsize=10)
        if start:
            wave_ax.axvline(start, color="#616166", lw=0.8, alpha=0.5)
            spec_ax.axvline(start, color="white", lw=0.8, alpha=0.65)
    for event in events:
        wave_ax.axvline(event["time_s"], color="#59535c", lw=0.65, ls=":", alpha=0.55)

    for label, curve, color in zip(decays, decays.values(), ("#416985", "#a14c2a")):
        decay_ax.plot(ir_t[::24], curve[::24], label=label, color=color, lw=1.7)
    decay_ax.axvspan(0, 0.034, color="#d8cfc5", alpha=0.6)
    decay_ax.set(xlim=(0, 1.6), ylim=(-85, 2), ylabel="Remaining energy (dB)",
                 xlabel="Time after chamber impulse (s)")
    decay_ax.set_title("Chamber decay", loc="left", fontsize=11, fontweight="bold")
    decay_ax.grid(axis="y", alpha=0.27)
    decay_ax.legend(loc="upper right", frameon=False)
    fig.savefig(path, pil_kwargs={"quality": 95, "method": 6})
    plt.close(fig)


def render(out):
    rng = np.random.default_rng(SEED)
    dry = np.zeros((samples(DURATION), 2))
    events = render_impacts(dry, rng)
    roar_start, roar_end = (samples(t) for t in BEATS[2][1:])
    roar, voice = render_roar(rng, roar_end - roar_start)
    add_panned(dry, roar_start, roar, 0.0)

    impulse, room = chamber_ir()
    master = signal.fftconvolve(dry, impulse, axes=0)[:len(dry)]
    # Preserve the natural pose decay, then de-click the fixed edit boundary.
    last = samples(0.070)
    master[-last:] *= smoothstep(np.linspace(1, 0, last))[:, None]
    gain = 10 ** (MASTER_DBTP / 20) / max(true_peak(master), true_peak(dry))
    master *= gain
    dry *= gain

    for _, start, end in (BEATS[1], BEATS[4]):
        if np.any(dry[samples(start):samples(end)]):
            raise ValueError("Dry audio leaked into a turn or stance window")
    if not 75 <= voice["nominal_fold_rate_hz"][0] <= voice["nominal_fold_rate_hz"][1] <= 140:
        raise ValueError("Fold rate escaped the spec")
    if not -28 <= voice["dry_half_f0_to_f0_db"] < 0:
        raise ValueError("Dry roar missed the period-doubling energy gate")

    for event in events:
        onset = event["sample"]
        response = np.max(np.abs(master[onset:onset + samples(0.3)]), axis=1)
        split = samples(0.045)
        event["master_peak_delay_ms"] = float(np.argmax(response) * 1000 / RATE)
        event["first_45ms_to_next_255ms_peak_db"] = float(db(response[:split].max() / response[split:].max()))
        if event["master_peak_delay_ms"] >= 45:
            raise ValueError(f"Cavity masks contact on picture frame {event['frame']}")

    data = {}
    for name, audio in (("roar_master.wav", master), ("roar_dry.wav", dry),
                        ("obsidian_ir.wav", IR_EXPORT_GAIN * impulse)):
        path = out / name
        write_pcm24(path, audio)
        data[name] = meter_file(path, audio)
        if data[name]["true_peak_dbtp"] > -1.0 or data[name]["clipped_samples"]:
            raise ValueError(f"{name} missed the headroom gate")

    ir_t = np.arange(len(impulse)) / RATE
    decays = {
        "45–180 Hz": energy_decay(impulse, 45, 180),
        "1.2–6 kHz": energy_decay(impulse, 1200, 6000),
    }
    room["t20_extrapolated_rt60_s"] = {band: decay_time(ir_t, curve) for band, curve in decays.items()}
    room["stereo_correlation_excluding_direct"] = float(np.corrcoef(impulse[1:].T)[0, 1])
    segments = [
        {
            "beat": label, "start_s": start, "end_s": end,
            "master_rms_dbfs": float(db(np.sqrt(np.mean(master[samples(start):samples(end)]**2)))),
            "dry_silent": bool(not np.any(dry[samples(start):samples(end)])),
        }
        for label, start, end in BEATS
    ]
    report = {
        "seed": SEED,
        "mix_gain_db": float(db(gain)),
        "meter": "FFmpeg loudnorm input_i / input_tp (ITU-R BS.1770), measured from exported WAV",
        "files": data,
        "picture_fps": FPS,
        "contacts": events,
        "timeline": segments,
        "roar": voice,
        "chest_helmholtz_hz": float(CHEST_HELMHOLTZ_HZ),
        "chamber": room,
    }
    write_diagnostic(out / "audio_spectrogram.webp", master, dry, events, ir_t, decays)
    (out / "audio_metrics.json").write_text(json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, required=True, help="Directory for WAVs, WebP and JSON")
    args = parser.parse_args()
    args.out_dir.mkdir(parents=True, exist_ok=True)
    render(args.out_dir)


if __name__ == "__main__":
    main()
