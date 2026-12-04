#!/usr/bin/env python3
# /// script
# requires-python = "==3.12.*"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3", "pillow==11.2.1"]
# ///
"""Render the obsidian score. uv run --script THIS --out renders --picture acting_preview.mp4"""

import argparse
import json
import math
import re
import subprocess
from dataclasses import dataclass
from itertools import pairwise, product
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image
from scipy import interpolate, signal
from scipy.io import wavfile

FS, FPS, SECONDS = 48_000, 24, 8
N = FS * SECONDS
AIR = 343.0
ROOM = np.array([14.3, 8.1, 21.4])
ORIGIN = np.array([6.3, 0.35, 7.1])  # World origin in chamber coordinates; the dais sits above its floor.
MIC = ORIGIN + [0, 1.70, 8.40]
MOUTH = (-0.06, 2.47, 0.98)
SCULPT = Path(__file__).resolve().parents[2] / "scenes/monolith_golem/main.loft"
SEED = 731504
IR_N = 2 * FS


def smooth(x):
    x = np.clip(x, 0, 1)
    return x**3 * (10 + x * (-15 + 6 * x))


def band(x, lo, hi, fs=FS):
    return signal.sosfilt(signal.butter(2, [lo, hi], fs=fs, btype="bandpass", output="sos"), x, axis=0)


def rms(x):
    return float(np.sqrt(np.mean(x * x)))


def db(x):
    return float(20 * np.log10(max(float(x), 1e-15)))


def finite(x, name):
    if not np.all(np.isfinite(x)):
        raise ValueError(f"nonfinite {name}")


def radiators():
    # These rows are the actual middle ribs, hooked knuckles and heels in the bind sculpt.
    text = SCULPT.read_text()
    rows = {}
    for row in (10, 13, 24, 49, 36, 61):
        m = re.search(
            rf"^\s*{row}u => slab_row\(column,\[([^\]]+)\],\[[^\]]+\],\[([^\]]+)\]\)", text, re.MULTILINE
        )
        if not m:
            raise ValueError(f"missing slab_layout row {row} in {SCULPT}")
        rows[row] = tuple(np.array([float(s) for s in values.split(",")][:3]) for values in m.groups())
    return rows


@dataclass(frozen=True)
class Contact:
    frame: int
    row: int
    impulse: float  # N s, effective normal momentum delivered to this plate
    duration_ms: float
    uv: tuple  # fractional coordinates of contact on the vibrating face


CONTACTS = [
    Contact(3, 24, 35, 8, (0.34, 0.63)),
    Contact(15, 61, 46, 12, (0.43, 0.35)),
    Contact(28, 49, 48, 7, (0.28, 0.51)),
    Contact(40, 36, 45, 10, (0.67, 0.41)),
    Contact(52, 24, 54, 8, (0.44, 0.36)),
    Contact(76, 61, 92, 10, (0.37, 0.72)),
    Contact(88, 36, 100, 9, (0.46, 0.41)),
    Contact(136, 10, 128, 4, (0.36, 0.41)),
    Contact(145, 13, 117, 3.6, (0.70, 0.58)),
    Contact(153, 10, 152, 4.6, (0.49, 0.62)),
]
CHEST_NECK_HZ = AIR / (2 * np.pi) * np.sqrt(0.018 / (0.061 * 0.083))


def contact_sound(event, radii, rng):
    chest = event.row in (10, 13)
    a, b = 2 * np.sort(radii)[-2:]
    # Outer slab dimensions set standing-wave lengths. Fissures leave a thinner mobile rind.
    h = np.min(radii) * (0.061 if chest else 0.083)
    density, young, poisson = 2880, 54e9, 0.25
    flex = np.pi / 2 * h * np.sqrt(young / (12 * density * (1 - poisson**2)))
    t = np.arange(int(0.82 * FS)) / FS
    impulse_response = np.zeros_like(t)
    modes = []
    for m, n in product(range(1, 5), range(1, 5)):
        freq = flex * ((m / a) ** 2 + (n / b) ** 2)
        if freq > 7400:
            continue
        shape = np.sin(m * np.pi * event.uv[0]) * np.sin(n * np.pi * event.uv[1])
        radiation = np.sin(m * np.pi * 0.42) * np.sin(n * np.pi * 0.57)
        q = 11 + 4 * (m + n)
        impulse_response += (
            shape * radiation / np.sqrt(m * n) * np.sin(2 * np.pi * freq * t) * np.exp(-np.pi * freq * t / q)
        )
        modes.append(round(freq, 1))
    # The vault and the joint carry most of the momentum below the rind modes.
    body_hz = CHEST_NECK_HZ if chest else (49 if event.row in (36, 61) else 66)
    impulse_response += (
        1.42 * np.sin(2 * np.pi * body_hz * t) * np.exp(-np.pi * body_hz * t / (18 if chest else 11))
    )
    impulse_response += (
        0.46 * np.sin(2 * np.pi * 1.64 * body_hz * t) * np.exp(-np.pi * 1.64 * body_hz * t / 12)
    )
    k = round(FS * event.duration_ms / 1000)
    force = np.sin(np.pi * (np.arange(k) + 0.5) / k)
    # A tiny leading asperity and later splinters load the same modes at distinct times.
    taps = np.zeros(round(0.10 * FS))
    taps[:k] = force / force.sum()
    taps[2:16] += 0.32 * signal.windows.hann(14) / 6.5
    for dt, amp in zip(rng.uniform(0.008, 0.074, 9), rng.uniform(0.012, 0.063, 9)):
        taps[int(dt * FS)] += amp * np.exp(-dt / 0.035)
    taps *= event.impulse / taps.sum()
    z1, z2 = density * 5200, 2400 * 5800
    coupling = 2 * np.sqrt(z1 * z2) / (z1 + z2)
    y = signal.fftconvolve(taps, impulse_response)[: len(t)] * coupling
    grit = band(rng.standard_normal(len(t)), 650, 4900)
    y += event.impulse * 0.22 * grit * smooth(t / 0.002) * np.exp(-t / 0.023)
    return y / 175, modes


def voice(rng):
    rate = 2 * FS
    t = np.arange(round(2.20 * rate)) / rate + 3.36
    jaw = (
        smooth((t - 3.77) / 0.37)
        * (1 - smooth((t - 4.91) / 0.49))
        * (0.220 + 0.013 * np.sin(16 * (t - 4.14)))
        / 0.220
    )
    knots = [3.36, 3.60, 3.72, 3.87, 4.03, 4.16, 4.36, 4.51, 4.65, 4.82, 5.02, 5.17, 5.32, 5.48, 5.56]
    pressure = interpolate.PchipInterpolator(
        knots, [0, 0.01, 0.15, 0.95, 0.62, 0.88, 0.98, 0.38, 0.94, 0.85, 0.63, 0.34, 0.23, 0.01, 0]
    )(t)
    wander = band(rng.normal(size=len(t)), 6, 31, rate)
    f0 = interpolate.PchipInterpolator(
        knots, [78, 78, 112, 127, 90, 83, 105, 83, 116, 111, 91, 85, 76, 76, 76]
    )(t)
    attack = smooth((t - 3.67) / 0.13) * (1 - smooth((t - 4.16) / 0.17))
    f0 += (4.6 + 9 * attack) * np.tanh(wander / rms(wander)) * pressure
    noise = band(rng.normal(size=len(t)), 260, 3100, rate)
    # Four bidirectional sections and a thoracic side branch. Each buffer stores one travel time.
    lengths = [0.083, 0.105, 0.086, 0.074, 0.52]
    delays = np.rint(np.array(lengths) * rate / AIR).astype(int).tolist()
    fwd = [[0.0] * d for d in delays]
    back = [[0.0] * d for d in delays]
    pos = [0] * 5
    x, v, s, w = 0.18, 0.22, -0.23, 0.15  # true and ventricular fold displacement and scaled velocity
    lp = sac_lp = 0.0
    rad = np.zeros(len(t))
    fold = np.zeros(len(t))
    peak_state = 0.0
    closures = []
    for i, (p, j, hz, hiss, catch) in enumerate(zip(pressure, jaw, f0, noise, attack)):
        p, j, hiss = float(p), float(j), float(hiss)
        h = float(2 * np.pi * hz / rate)
        # Lung work offsets tissue losses; stiff closure and the second fold interrupt the flow.
        v += h * (
            (1.8 * p - 0.30 - 1.22 * x * x) * v
            - x
            + 0.10 * (s - x)
            + 0.29 * max(-0.35 - x, 0) ** 2
            + 0.08 * back[0][pos[0]]
        )
        w += h * ((1.25 * p - 0.38 - 0.96 * s * s) * w - 0.263 * s + 0.075 * (x - s) + 0.05 * x * x)
        prev = x
        x += h * v
        s += h * w
        if prev <= 0 < x and p > 0.3:
            closures.append(i)
        # Partial closure excites a turbulent jet at onset; an open passage carries more voiced flow.
        aperture = max(0.0, x + 0.08) * max(0.05, 0.65 + (0.78 + 0.66 * catch) * s)
        jet = 0.08 + 0.46 * aperture + 0.65 * catch / (1 + 4 * (x + 0.06) ** 2)
        flow = math.sqrt(p) * (aperture + jet * hiss)
        a, b, c, d, e = (line[k] for line, k in zip(fwd, pos))
        u, vb, wc, zd, es = (line[k] for line, k in zip(back, pos))
        # Pressure continuity and conserved volume flow at the three-way pharynx junction.
        throat, mouth, lip = 2.8 + 1.2 * j, 4.3 + 8.8 * j, 1.6 + 18 * j
        p1 = 2 * (3.6 * a + throat * vb + 1.7 * es) / (3.6 + throat + 1.7)
        p2 = 2 * (throat * b + mouth * wc) / (throat + mouth)
        p3 = 2 * (mouth * c + lip * zd) / (mouth + lip)
        lp += 0.31 * (d - lp)
        sac_lp += 0.11 * (e - sac_lp)
        outgoing = (flow + 0.64 * u, p1 - vb, p2 - wc, p3 - zd, p1 - es)
        returning = (p1 - a, p2 - b, p3 - c, -0.79 * lp, 0.82 * sac_lp)
        for k in range(5):
            fwd[k][pos[k]] = 0.972 * outgoing[k]
            back[k][pos[k]] = 0.972 * returning[k]
            pos[k] = (pos[k] + 1) % delays[k]
        rad[i] = d - 0.79 * lp + 0.17 * sac_lp
        fold[i] = x
        peak_state = max(peak_state, abs(x), abs(v), abs(s), abs(w), abs(d), abs(sac_lp))
    finite(fold, "fold displacement")
    finite(rad, "airway pressure")
    pulse_hz = rate / np.diff(closures)
    # Differentiated mouth pressure gives bite. Retain chest radiation underneath the lip edge.
    lip_velocity = np.diff(rad, prepend=0) * rate / 1000
    mouth_sound = band(rad, 45, 3200, rate) + 1.35 * band(lip_velocity, 240, 1550, rate)
    # Wall losses steepen above the main mouth modes; suppress ultrasonic jet differentiation.
    mouth_sound = signal.sosfilt(signal.butter(3, 2850, fs=rate, output="sos"), mouth_sound)
    # Finite lung pressure limits rare closure jets before air propagation. Apply the soft
    # knee at 96 kHz so its new harmonics pass through the antialiasing downsampler.
    knee = 1.85 * rms(mouth_sound[round(0.65 * rate) : round(1.52 * rate)])
    mouth_sound = mouth_sound / np.sqrt(1 + (mouth_sound / knee) ** 2)
    mouth_sound = signal.resample_poly(mouth_sound, 1, 2)
    gate = smooth((t[::2] - 3.40) / 0.18) * smooth((5.56 - t[::2]) / 0.12)
    y = signal.sosfilt(signal.butter(2, 18, btype="highpass", fs=FS, output="sos"), mouth_sound * gate)
    # One calibration of the full pressure gesture leaves natural variation within it.
    y *= 0.39 / rms(y[int(0.65 * FS) : int(1.52 * FS)])
    return y, {
        "raw_state_peak": peak_state,
        "primary_crossing_hz_p10_p50_p90": np.percentile(pulse_hz, [10, 50, 90]).tolist(),
        "section_delay_samples_at_96k": delays,
        "section_lengths_m": lengths,
        "raw_nonfinite": 0,
    }


def mic_gains(rays):
    # Coincident ±45° cardioids at the picture camera, forward along world -Z.
    return np.stack(
        [0.5 + 0.5 * (sign * rays[..., 0] - rays[..., 2]) / np.sqrt(2) for sign in (-1, 1)], axis=-1
    )


def chamber(at):
    source = ORIGIN + np.array(at)
    direct = source - MIC
    r0 = np.linalg.norm(direct)
    # Shoebox image lattice, increasing order, with band-dependent loss for fractured walls/openings.
    # The direct image is kept separately so a dry arrival is never counted twice.
    axis = np.arange(-35, 36)
    idx = np.stack(np.meshgrid(axis, axis, axis, indexing="ij"), axis=-1).reshape(-1, 3)
    order = abs(idx).sum(axis=1)
    keep = (order > 0) & (order <= 35)
    idx, order = idx[keep], order[keep]
    image = idx * ROOM + np.where(idx % 2 == 0, source, ROOM - source)
    disp = image - MIC
    distance = np.linalg.norm(disp, axis=1)
    delay = FS * distance / AIR
    keep = delay < IR_N - 2
    order, delay, disp, distance = (arr[keep] for arr in (order, delay, disp, distance))
    integer = delay.astype(int)
    frac = delay - integer
    gains = mic_gains(disp / distance[:, None]) * (8 / distance[:, None])
    z = 2400 * 5800
    reflection = (z - 1.20 * AIR) / (z + 1.20 * AIR)
    ir = np.zeros((IR_N, 2))
    for lo, hi, retention in [(34, 360, 0.905), (360, 1900, 0.846), (1900, 11900, 0.715)]:
        gain = gains * ((reflection * retention) ** order)[:, None]
        for ch in range(2):
            taps = np.bincount(integer, gain[:, ch] * (1 - frac), minlength=IR_N)
            taps += np.bincount(integer + 1, gain[:, ch] * frac, minlength=IR_N)
            ir[:, ch] += band(taps, lo, hi)
    # Dominant smooth planes return a sharp front; rough facets spread a fraction into a dense tail.
    # Mean free flight 4V/S determines the mixing time and each band's amplitude decay.
    mfp = 4 * np.prod(ROOM) / (2 * (ROOM[0] * ROOM[1] + ROOM[1] * ROOM[2] + ROOM[2] * ROOM[0]))
    t = np.arange(IR_N) / FS
    start = delay.min() / FS + 2 * mfp / AIR
    rng = np.random.default_rng([SEED, *np.rint(source * 100).astype(int)])
    diffuse = np.zeros_like(ir)
    for lo, hi, ret in [(40, 530, 0.905), (530, 2600, 0.846), (2600, 9000, 0.715)]:
        noise = rng.normal(size=(IR_N, 3))
        field = band(0.76 * noise[:, 0, None] + 0.65 * noise[:, 1:], lo, hi)
        env = smooth((t - start) / 0.095) * ret ** (np.maximum(t - start, 0) * AIR / mfp)
        diffuse += field * env[:, None] * 0.010
    ir = 0.24 * ir + diffuse
    ir *= smooth((2 - t) / 0.14)[:, None]
    return (
        ir,
        8 / r0 * mic_gains(direct / r0),
        FS * r0 / AIR,
        {
            "emitter_world_m": list(at),
            "direct_ms": 1000 * r0 / AIR,
            "first_reflection_ms": float(delay.min() * 1000 / FS),
            "image_paths": len(delay),
            "mean_free_path_m": float(mfp),
        },
    )


def add_at(track, start, x):
    count = min(len(x), len(track) - start)
    if count > 0:
        track[start : start + count] += x[:count]


def render(contact_source=contact_sound, mouth_source=voice, inhale_source=None, peak_ratio=4.75):
    rng = np.random.default_rng(SEED)
    rows = radiators()
    stems = {}
    events = []

    def emit(at, sample, y):
        stem = stems.setdefault(tuple(at), np.zeros(N))
        add_at(stem, sample, y)

    for ev in CONTACTS:
        center, radii = rows[ev.row]
        chest = ev.row in (10, 13)
        side = np.sign(center[0])
        # Final strike and planted ankle targets come from acting.loft at 735955cc.
        if chest:
            at = (side * 0.43, 1.71 if side > 0 else 1.76, 1.16 if side > 0 else 1.12)
        elif ev.frame >= 76:
            at = (side * 0.92, 0.045, -0.47 if side > 0 else -0.51)
        else:
            at = (
                center[0] * np.cos(-0.74) + center[2] * np.sin(-0.74) - 0.33,
                0.045,
                -center[0] * np.sin(-0.74) + center[2] * np.cos(-0.74) - 0.10,
            )
        y, modes = contact_source(ev, radii, rng)
        start = ev.frame * FS // FPS
        emit(at, start, y)
        events.append(
            {
                "kind": "chest" if chest else "stone load",
                "frame": ev.frame,
                "sample": start,
                "body_row": ev.row,
                "impulse_Ns": ev.impulse,
                "emitter_world_m": at,
                "plate_modes_hz": modes,
            }
        )

    y, fold_qa = mouth_source(rng)
    emit(MOUTH, round(3.36 * FS), y)
    # Inhale through the narrow jaw, pivot grit under load, and residual breathing at the open stance.
    t = np.arange(N) / FS
    breath = band(rng.normal(size=N), 130, 1640)
    env = sum(
        level * smooth((t - a) / rise) * smooth((b - t) / fall)
        for a, b, rise, fall, level in [
            (0.12, 2.35, 0.9, 0.95, 0.057),
            (2.75, 3.83, 0.61, 0.12, 0.24),
            (6.62, 7.86, 0.29, 0.76, 0.11),
        ]
    )
    emit(MOUTH, 0, breath * env)
    if inhale_source is not None:
        emit(MOUTH, 0, inhale_source(t, rng))
    # A pivot releases load at individual ridges along a 12 cm sliding patch. Every
    # encounter excites the same hooked stone with a different contact projection.
    travel_t = np.arange(round(0.78 * FS)) / FS
    travel_m = 0.12 * smooth(travel_t / 0.78)
    ridge_m = np.cumsum(rng.uniform(0.004, 0.018, 18))
    for distance in ridge_m[ridge_m < 0.12]:
        strike = int(np.searchsorted(travel_m, distance))
        event = Contact(
            0, 24, 8.0 + 5.0 * np.sin(np.pi * distance / 0.12), 2.4, (0.25 + distance / 0.3, 0.46)
        )
        slip, _ = contact_source(event, rows[24][1], rng)
        emit(tuple(events[0]["emitter_world_m"]), round(2.40 * FS) + strike, slip)
    dry, wet = np.zeros((N, 2)), np.zeros((N, 2))
    paths = []
    for at, stem in stems.items():
        ir, gains, delay, info = chamber(at)
        paths.append(info)
        direct = stem[:, None] * gains
        d = int(delay)
        add_at(dry, d, direct * (1 - (delay - d)))
        add_at(dry, d + 1, direct * (delay - d))
        for ch in range(2):
            wet[:, ch] += signal.fftconvolve(stem, ir[:, ch])[:N]
        if at == MOUTH:
            mouth_ir = ir
    fade = smooth((SECONDS - t) / 0.075)[:, None]
    dry *= fade
    master = dry + wet * fade
    finite(master, "master")
    # Look one 5 ms block either side of each peak. The same smooth fader rides both
    # ears AND both exports; room direction and dry/return balance survive mastering.
    block = FS // 200
    relative = np.maximum(abs(dry) / rms(dry), abs(master) / rms(master))
    peak = relative.reshape(-1, 2 * block).max(axis=1)
    adjacent = np.maximum.reduce([peak, np.r_[peak[0], peak[:-1]], np.r_[peak[1:], peak[-1]]])
    fader = np.minimum(1, (peak_ratio / np.maximum(adjacent, 1e-12)) ** 0.97)
    ride = np.interp(np.arange(N), (np.arange(len(fader)) + 0.5) * block, fader)[:, None]
    for event in events:
        # Hold the fader across the direct contact and the first wall returns. Releasing
        # between those arrivals can make the reflection louder than the fist.
        path = next(p for p in paths if tuple(p["emitter_world_m"]) == tuple(event["emitter_world_m"]))
        start = event["sample"]
        stop = start + round(FS * (path["direct_ms"] * 0.001 + 3 * path["mean_free_path_m"] / AIR))
        held = np.min(ride[start:stop])
        span = np.arange(start - block, stop + block)
        blend = smooth((span - start + block) / block) * smooth((stop + block - span) / block)
        ride[span, 0] += blend * (held - ride[span, 0])
    dry *= ride
    master *= ride
    # Reserve margin for AAC reconstruction and unusually steep legitimate contact fronts.
    gain = min(
        0.85 / max(true_peak(master), true_peak(dry)),
        0.30 / max(np.max(abs(np.diff(master, axis=0))), np.max(abs(np.diff(dry, axis=0)))),
    )
    return (
        master * gain,
        dry * gain,
        mouth_ir,
        {
            "seed": SEED,
            "events": events,
            "paths": paths,
            "voice": fold_qa,
            "chest_neck_hz": CHEST_NECK_HZ,
            "shared_program_gain": gain,
            "maximum_linked_gain_reduction_db": -db(fader.min()),
            "ir_kind": "mouth to coincident camera, reflections only; native convolution gain",
        },
    )


def true_peak(x):
    return float(np.max(abs(signal.resample_poly(x, 4, 1, axis=0, window=("kaiser", 8)))))


def crest(x):
    return db(np.max(abs(x)) / rms(x))


def measure(x, active):
    finite(x, "export")
    flats = 0
    for ch in x.T:
        for polarity in (-1, 1):
            mask = polarity * ch >= 0.975
            edges = np.flatnonzero(np.diff(np.r_[False, mask, False]))
            flats += int(np.count_nonzero(edges[1::2] - edges[::2] >= 3))
    peak = true_peak(x)
    dc = abs(np.mean(x, axis=0))
    corr = float(np.corrcoef(x.T)[0, 1])
    c = crest(active)
    steps = abs(np.diff(x, axis=0))
    return {
        "frames": len(x),
        "channels": x.shape[1],
        "rate_hz": FS,
        "nan": int(np.isnan(x).sum()),
        "inf": int(np.isinf(x).sum()),
        "true_peak_linear": peak,
        "true_peak_dbtp": db(peak),
        "flat_top_runs": flats,
        "dc_abs": dc.tolist(),
        "correlation": corr,
        "crest_full_db": crest(x),
        "crest_active_db": c,
        "max_step": float(np.max(steps)),
        "steps_over_035": int(np.sum(steps > 0.35)),
        "pass": {
            "true_peak": peak <= 0.92,
            "finite": True,
            "dc": bool(np.all(dc < 0.002)),
            "flat_tops": flats == 0,
            "mono": corr >= 0.2,
            "active_crest": 7 <= c <= 16,
            "steps": bool(np.max(steps) <= 0.35),
        },
    }


def audio_bytes(path):
    data = subprocess.check_output(
        ["ffmpeg", "-v", "error", "-i", str(path), "-map", "0:a:0", "-f", "f64le", "-"]
    )
    return np.frombuffer(data, "<f8").reshape(-1, 2)


def loudness(path):
    meter = subprocess.run(
        [
            "ffmpeg",
            "-nostats",
            "-i",
            str(path),
            "-vn",
            "-af",
            "loudnorm=print_format=json",
            "-f",
            "null",
            "-",
        ],
        capture_output=True,
        text=True,
        check=True,
    ).stderr
    summary = json.loads(meter[meter.rindex("{") : meter.rindex("}") + 1])
    return float(summary["input_i"]), float(summary["input_tp"])


def plot(out, master, ir):
    plt.rcParams.update(
        {
            "font.family": "DejaVu Sans",
            "font.size": 10,
            "axes.facecolor": "#161c24",
            "figure.facecolor": "#10151c",
            "axes.labelcolor": "#d8dfe6",
            "text.color": "#e8edf2",
            "xtick.color": "#c2cdd7",
            "ytick.color": "#c2cdd7",
            "axes.edgecolor": "#46515e",
        }
    )
    fig, (ax, wave, tail) = plt.subplots(3, 1, figsize=(12, 7.5), height_ratios=[3.15, 1, 1.2])
    fig.subplots_adjust(left=0.095, right=0.94, top=0.86, bottom=0.085, hspace=0.77)
    fig.text(0.094, 0.945, "Obsidian chamber", fontsize=23, weight="bold")
    fig.text(0.095, 0.903, "Master pressure spectrum  /  dB relative to the strongest bin", color="#bdc9d2")
    f, t, z = signal.stft(master.mean(axis=1), FS, nperseg=1536, noverlap=1296)
    mag = abs(z)
    ax.pcolormesh(
        t,
        f,
        20 * np.log10(np.maximum(mag / mag.max(), 1e-6)),
        cmap="magma",
        vmin=-68,
        vmax=0,
        shading="auto",
        rasterized=True,
    )
    ax.set_yscale("log")
    ax.set(
        ylim=(34, 10000),
        xlim=(0, 8),
        ylabel="Frequency (Hz)",
        yticks=[60, 250, 1000, 4000, 8000],
        yticklabels=["60", "250", "1k", "4k", "8k"],
    )
    for left, right, label in [
        (0, 2.4, "Approach"),
        (2.4, 3.6, "Pivot"),
        (3.6, 5.4, "Roar"),
        (5.4, 6.6, "Chest"),
        (6.6, 8, "Stance"),
    ]:
        ax.text((left + right) / 2, 1.025, label, ha="center", transform=ax.get_xaxis_transform(), fontsize=9)
        if left:
            ax.axvline(left, color="white", lw=0.65, alpha=0.45)
    # Min/max over each 2 ms column retains the brief contact peaks at printed scale.
    pressure = master.mean(axis=1).reshape(-1, 96)
    wave.fill_between(
        np.arange(len(pressure)) * 0.002, pressure.min(axis=1), pressure.max(axis=1), color="#f4b76c"
    )
    for frame in (136, 145, 153):
        wave.axvline(frame / FPS, color="#e2ebf2", lw=0.7, linestyle=":")
    wave.set(xlim=(0, 8), ylim=(-1, 1), ylabel="Pressure (FS)", xlabel="Picture time (s)")
    for low, high, color in [(50, 250, "#ffba70"), (500, 2000, "#79c6cf"), (3000, 8000, "#cb98ed")]:
        energy = (band(ir, low, high) ** 2).sum(axis=1)
        edc = np.cumsum(energy[::-1])[::-1]
        tail.plot(
            np.arange(len(ir))[::60] / FS,
            10 * np.log10(np.maximum(edc[::60] / edc[0], 1e-10)),
            color=color,
            lw=1.6,
            label=f"{low}–{high} Hz",
        )
    tail.set(xlim=(0, 2), ylim=(-65, 2), ylabel="IR energy (dB)", xlabel="Time after mouth excitation (s)")
    tail.legend(loc="upper right", frameon=False, fontsize=8, ncol=3)
    fig.canvas.draw()
    Image.fromarray(np.asarray(fig.canvas.buffer_rgba())[:, :, :3]).save(out, quality=95, method=6)
    plt.close(fig)


def video_hash(path):
    return subprocess.check_output(
        [
            "ffmpeg",
            "-v",
            "error",
            "-i",
            str(path),
            "-map",
            "0:v:0",
            "-c:v",
            "copy",
            "-f",
            "streamhash",
            "-hash",
            "sha256",
            "-",
        ],
        text=True,
    ).strip()


def mux(picture, master_path, out):
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-v",
            "error",
            "-i",
            str(picture),
            "-i",
            str(master_path),
            "-map",
            "0:v:0",
            "-map",
            "1:a:0",
            "-c:v",
            "copy",
            "-c:a",
            "aac",
            "-b:a",
            "320k",
            "-movflags",
            "+faststart",
            str(out),
        ],
        check=True,
    )
    probe = json.loads(
        subprocess.check_output(
            [
                "ffprobe",
                "-v",
                "error",
                "-count_frames",
                "-show_entries",
                "stream=codec_type,codec_name,width,height,nb_read_frames,avg_frame_rate,duration,start_time,sample_rate,channels",
                "-of",
                "json",
                str(out),
            ]
        )
    )
    video, audio = probe["streams"]
    if (
        video_hash(picture) != video_hash(out)
        or int(video["nb_read_frames"]) != 192
        or video["avg_frame_rate"] != "24/1"
    ):
        raise ValueError("picture changed")
    if any(float(s["duration"]) != 8 or float(s["start_time"]) != 0 for s in (video, audio)):
        raise ValueError("mux duration or origin differs from the 8-second score")
    return {"streams": probe["streams"], "video_payload": video_hash(out), "identical_to_source_video": True}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--picture", type=Path, required=True)
    args = p.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    master, dry, ir, qa = render()
    plot(args.out / "audio_spectrogram_v2.webp", master, ir)
    score(args.out, args.picture, master, dry, ir, qa, "v2", "obsidian_roar_preview_muxed.mp4", mux)


def score(out, picture, master, dry, ir, qa, revision, movie_name, encode):
    active = slice(round(3.77 * FS), round(5.4 * FS))
    paths = [out / f"{name}_{revision}.wav" for name in ("roar_master", "roar_dry", "obsidian_ir")]
    qa["files"] = {}
    for path, x in zip(paths, (master, dry, ir)):
        finite(x, path.name)
        if abs(x).max() >= 1:
            raise ValueError(f"PCM overflow {path}")
        # Left-justify quantized 24-bit values in PCM32 so scipy can write exact integer WAVs.
        wavfile.write(path, FS, (np.rint(x * 8388608).astype(np.int32) << 8))
        decoded = audio_bytes(path)
        window = decoded[active]
        domain = "picture 3.77–5.40 s"
        if path == paths[2]:
            probe = dry[active].mean(axis=1)
            window = np.stack([signal.fftconvolve(probe, ch)[: len(probe)] for ch in decoded.T], axis=1)
            domain = (
                "IR driven by 3.77–5.40 s dry mono gesture, first 1.63 s; raw full crest reported separately"
            )
        result = measure(decoded, window)
        result["active_window"] = domain
        if path != paths[2]:
            result["pass"]["whole_program_crest"] = 7 <= result["crest_full_db"] <= 16
        result["integrated_lufs"], result["ffmpeg_dbtp"] = loudness(path)
        result["pass"]["ffmpeg_true_peak"] = result["ffmpeg_dbtp"] <= db(0.92)
        qa["files"][path.name] = result
    exported_ir = audio_bytes(paths[2])
    room_bands = []
    for low, high in ((50, 250), (500, 2000), (3000, 8000)):
        energy = np.sum(band(exported_ir, low, high) ** 2, axis=1)
        integral = np.cumsum(energy[::-1])[::-1]
        decay = 10 * np.log10(np.maximum(integral / integral[0], 1e-20))
        interval = (decay <= -5) & (decay >= -25)
        slope = np.polyfit(np.flatnonzero(interval) / FS, decay[interval], 1)[0]
        room_bands.append({"band_hz": [low, high], "t60_from_t20_s": float(-60 / slope)})
    qa["ir_decay"] = room_bands
    room_onset = int(np.flatnonzero(np.any(exported_ir != 0, axis=1))[0])
    mouth_path = next(path for path in qa["paths"] if tuple(path["emitter_world_m"]) == MOUTH)
    qa["ir_first_nonzero_sample"] = room_onset
    qa["ir_onset_error_samples"] = room_onset - round(mouth_path["first_reflection_ms"] * FS / 1000)
    for ev in qa["events"]:
        start = ev["sample"]
        envelope = np.max(abs(master[start : start + round(0.10 * FS)]), axis=1)
        ev["master_first_100ms_peak_delay_ms"] = float(np.argmax(envelope) * 1000 / FS)
    preview = out / movie_name
    qa["mux"] = encode(picture, paths[0], preview)
    # AAC may expose a final padded packet beyond the presentation duration. Compare on movie time.
    decoded = audio_bytes(preview)
    qa["mux"]["decoder_frames_including_padding"] = len(decoded)
    if len(decoded) < N:
        raise ValueError("truncated audio")
    decoded = decoded[:N]
    result = measure(decoded, decoded[active])
    result["pass"]["whole_program_crest"] = 7 <= result["crest_full_db"] <= 16
    result["integrated_lufs"], result["ffmpeg_dbtp"] = loudness(preview)
    result["pass"]["ffmpeg_true_peak"] = result["ffmpeg_dbtp"] <= db(0.92)
    qa["files"][preview.name] = result
    a, b = master.mean(axis=1), decoded.mean(axis=1)
    lag = int(np.argmax(signal.correlate(b, a, method="fft")) - (N - 1))
    qa["mux"]["measured_audio_lag_samples"] = lag
    qa["mux"]["decoded_master_correlation"] = float(np.corrcoef(a, b)[0, 1])
    qa["sync_and_space_pass"] = {
        "chest_peaks_in_contact_frames": all(
            ev["master_first_100ms_peak_delay_ms"] < 1000 / FPS
            for ev in qa["events"]
            if ev["kind"] == "chest"
        ),
        "mouth_ir_onset_within_one_sample": abs(qa["ir_onset_error_samples"]) <= 1,
        "darkening_tail": all(a["t60_from_t20_s"] > b["t60_from_t20_s"] for a, b in pairwise(room_bands)),
        "decoded_audio_alignment": lag == 0 and qa["mux"]["decoded_master_correlation"] > 0.99,
    }
    qa["objective_pass"] = all(all(v["pass"].values()) for v in qa["files"].values()) and all(
        qa["sync_and_space_pass"].values()
    )
    (out / f"audio_qa_{revision}.json").write_text(json.dumps(qa, indent=2, allow_nan=False) + "\n")
    print(
        json.dumps(
            {
                k: {
                    m: v[m]
                    for m in (
                        "true_peak_linear",
                        "crest_full_db",
                        "crest_active_db",
                        "max_step",
                        "correlation",
                        "pass",
                    )
                }
                for k, v in qa["files"].items()
            },
            indent=2,
        )
    )
    if not qa["objective_pass"]:
        raise SystemExit(f"objective gate failed; see audio_qa_{revision}.json")


if __name__ == "__main__":
    main()
