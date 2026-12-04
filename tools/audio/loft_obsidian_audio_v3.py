#!/usr/bin/env python3
# /// script
# requires-python = "==3.12.*"
# dependencies = ["numpy==2.2.6", "scipy==1.15.3", "matplotlib==3.10.3", "pillow==11.2.1"]
# ///
"""Render the stone, mouth, cavern and QuickTime preview on the Study 03 acting clock."""

import argparse
import json
import subprocess
from pathlib import Path

import loft_obsidian_audio_v2 as room
import numpy as np
from loft_obsidian_audio_v2 import FS, band, rms, smooth
from scipy import interpolate, signal


def stone(event, radii, rng):
    t = np.arange(round(0.39 * FS)) / FS
    # A finite compressive pulse and release move the ground once. No low-frequency poles.
    width = 0.005 + event.duration_ms * 0.00017
    u = (t - 2.8 * width) / width
    seismic = (1 - u * u) * np.exp(-0.5 * u * u)
    debris = band(rng.normal(size=len(t)), 27, 83)
    seismic += 0.16 * np.tanh(debris / rms(debris)) * np.exp(-t / 0.076)
    fracture_noise = rng.normal(size=len(t))
    grit = band(fracture_noise, 1100, 8100)
    crack = 0.68 * np.tanh(grit / rms(grit)) * np.exp(-t / 0.008)
    # A propagating fracture sheds chips over several milliseconds. Preserve the
    # irregular, lower-mid body beneath the bright initial face-to-face contact.
    crush = band(fracture_noise, 235, 1350)
    burst = np.exp(-t / 0.011)
    for delay, level in [(0.009 + 0.006 * event.uv[0], 0.69), (0.022 + 0.011 * event.uv[1], 0.42)]:
        dt = np.maximum(t - delay, 0)
        burst += level * smooth(dt / 0.0011) * np.exp(-dt / 0.010)
    crack += 0.68 * burst * np.tanh(crush / rms(crush))
    # Rough shear paths end on irregular faces. Each projecting edge has its own flight and loss.
    shear_speed = np.sqrt(54e9 / (2 * (1 + 0.25) * 2880))
    freqs = shear_speed / (4 * np.sort(radii)[::-1]) * rng.uniform(0.84, 1.15, 3)
    clack = np.zeros_like(t)
    for i, freq in enumerate(freqs):
        for delay, level in [(0, 1), (rng.uniform(0.009, 0.030), 0.37), (rng.uniform(0.033, 0.057), 0.16)]:
            dt = np.maximum(t - delay, 0)
            clack += level / (1 + i) * np.sin(2 * np.pi * freq * dt) * np.exp(-dt / (0.0055 - i * 0.0012))
    y = (0.86 * seismic + crack + 0.32 * clack) * smooth(t / 0.0007) * event.impulse / 145
    room.finite(y, "fracture and ground displacement")
    return y, freqs.round(1).tolist()


def inhale(t, rng):
    breath = band(rng.normal(size=len(t)), 38, 112)
    # Broad pressure underneath the look-up. Close the inlet when the jaw drops.
    envelope = smooth((t - 2.57) / 1.10) * smooth((3.83 - t) / 0.15)
    return 0.26 * np.tanh(breath / rms(breath)) * envelope


def resonator(excitation, frequency, width_hz, rate):
    # The complex pole rotates continuously as the mouth opens; carry state across every sample.
    radius = np.exp(-np.pi * width_hz / rate)
    pole = radius * np.exp((2j * np.pi / rate) * frequency)
    state = 0j
    output = np.empty_like(excitation)
    for i, (rotation, drive) in enumerate(zip(pole, excitation)):
        state = rotation * state + drive
        output[i] = state.real
    room.finite(output, "tract resonator")
    return (1 - radius) * output


def roar(rng):
    rate = 2 * FS
    t = np.arange(round(2.20 * rate)) / rate + 3.36
    knots = [3.36, 3.78, 3.825, 3.94, 4.11, 4.34, 4.49, 4.71, 4.86, 5.04, 5.23, 5.42, 5.56]

    def gesture(values):
        return interpolate.PchipInterpolator(knots, values)(t)

    pressure = gesture([0, 0, 0.86, 1, 0.71, 0.91, 0.72, 1, 0.95, 0.75, 0.50, 0.04, 0])
    jaw = gesture([0, 0.05, 0.59, 1, 0.83, 0.94, 0.80, 1, 0.98, 0.84, 0.64, 0.28, 0.10])
    pitch = gesture([72, 78, 103, 143, 112, 153, 122, 181, 168, 122, 86, 58, 54])
    flutter = band(rng.normal(size=len(t)), 7, 47, rate)
    pitch *= 1 + 0.11 * np.tanh(flutter / rms(flutter))
    phase = np.cumsum(pitch) / rate
    # Unequal closures on alternate glottal cycles plus a slipping secondary fold.
    secondary = np.sin(2 * np.pi * np.cumsum(pitch * (0.474 + 0.029 * np.sin(2 * np.pi * phase / 9))) / rate)
    aperture = np.maximum(0, np.sin(2 * np.pi * phase)) ** (0.45 + 0.17 * secondary)
    flow = aperture * (0.69 + 0.30 * np.sin(np.pi * phase) + 0.20 * secondary)
    closure = np.diff(flow, prepend=flow[0]) * rate / 700
    jet = band(rng.normal(size=len(t)), 380, 3600, rate)
    # Abrupt pressure release at contact of the folds radiates a bipolar pulse.
    # Ventricular loading changes both pulse strength and the instant of closure.
    offset = ((phase % 1) - 0.5 - 0.035 * secondary) / (pitch * 0.00038)
    release = (1 - offset**2) * np.exp(-0.5 * offset**2) * (0.94 + 0.61 * secondary)
    drive = release + 0.55 * np.tanh(closure) + (0.09 + 0.49 * aperture) * jet / rms(jet)
    formants = [390 + 460 * jaw, 850 + 540 * jaw, 1580 + 810 * jaw]
    tract = sum(
        weight * resonator(drive, freq, width, rate)
        for freq, width, weight in zip(formants, [155, 255, 440], [1, 0.83, 0.64])
    )
    room.finite(flow, "fold aperture")
    # Lip radiation carries the tearing midrange; retain a much smaller ventricular pressure path.
    radiation = tract + 0.036 * secondary + 0.032 * (flow - 0.3)
    throat = pressure * np.tanh(radiation / 0.48)
    room.finite(throat, "oversampled mouth pressure")
    y = signal.resample_poly(throat, 1, 2)
    y *= 0.35 / rms(y[(t[::2] >= 3.94) & (t[::2] < 5.04)])
    return y, {
        "source_rate_hz": rate,
        "formant_range_hz": [[float(f.min()), float(f.max())] for f in formants],
        "pitch_knots_s": knots,
        "pitch_median_hz_by_phase": [
            float(np.median(pitch[(t >= a) & (t < b)])) for a, b in [(3.80, 3.90), (4.68, 4.87), (5.25, 5.41)]
        ],
        "raw_flow_peak": float(abs(flow).max()),
        "raw_mouth_pressure_peak": float(abs(throat).max()),
        "raw_nonfinite": 0,
    }


def mux(picture, wav, out):
    subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-y",
            "-v",
            "error",
            "-i",
            str(picture),
            "-i",
            str(wav),
            "-map",
            "0:v:0",
            "-map",
            "1:a:0",
            "-c:v",
            "libx264",
            "-threads:v",
            "2",
            "-preset",
            "medium",
            "-crf",
            "17",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-ar",
            "48000",
            "-ac",
            "2",
            "-b:a",
            "320k",
            "-movflags",
            "+faststart",
            str(out),
        ],
        check=True,
    )
    streams = json.loads(
        subprocess.check_output(
            ["ffprobe", "-v", "error", "-count_frames", "-show_streams", "-of", "json", str(out)]
        )
    )["streams"]
    v, a = streams
    if (
        v["codec_name"],
        v["pix_fmt"],
        v["avg_frame_rate"],
        v["nb_read_frames"],
        a["codec_name"],
        a["sample_rate"],
        a["channels"],
    ) != ("h264", "yuv420p", "24/1", "192", "aac", "48000", 2):
        raise ValueError("unexpected delivery stream format")
    if any(float(s["start_time"]) != 0 or float(s["duration"]) != 8 for s in streams):
        raise ValueError("stream duration or origin changed")
    return {"picture_source": picture.name, "streams": streams}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--picture", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    # The short mineral fronts need an extra crest margin after AAC reconstruction.
    master, dry, ir, qa = room.render(stone, roar, inhale, peak_ratio=3.9)
    del qa["chest_neck_hz"]
    for event in qa["events"]:
        event["mineral_modes_hz"] = event.pop("plate_modes_hz")
    room.score(args.out, args.picture, master, dry, ir, qa, "v3", "obsidian_roar_v3_muxed_h264.mp4", mux)


if __name__ == "__main__":
    main()
