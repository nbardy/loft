"""Run from the workspace root with the prebuilt Loft pair in target/lab or LOFT set.

~/.local/bin/agent-build --gpu-burst --cpu-cores 2 uv run --offline --with numpy \
  --with scipy --with matplotlib python scenes/serenity_studies/sound/render_bell.py

Requires the original takeoff study (render_takeoff_study.js) in the primary
checkout. --reuse reuses its sibling bell bake when changing only the drive.
"""

import json
import os
import subprocess as sp
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy import ndimage, signal
from scipy.io import wavfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
PRIMARY = (
    (ROOT / sp.check_output(["git", "rev-parse", "--git-common-dir"], cwd=ROOT, text=True).strip())
    .resolve()
    .parent
)
OUT = PRIMARY / "out/serenity-studies/takeoff-audio"
BAKE = OUT / "bell"
LOFT = Path(os.environ.get("LOFT", PRIMARY / "target/lab/loft"))
PREFIX = "3d-fdtd-seismic"
SR, DX, C, FX = 48000, 0.013, 343, 2000
W, D, N, LIP = 97, 129, 1536, 82
PORT = (0, 0, -17)
MICS = [(0, 0, 28), (20, 0, 21), (-28, 0, 12)]
sys.path.insert(0, str(PRIMARY / HERE.relative_to(ROOT)))
import audit_takeoff_audio as audit

sys.path.insert(0, str(ROOT / "tools/audio_qa"))
from math_critic import evaluate_math_signals


def run(*args):
    sp.run(args, cwd=ROOT, check=True)


def dump(scene, inputs, outputs):
    path = HERE / (scene + ".loft")
    run(LOFT, "check", path)
    args = []
    for name, data in inputs.items():
        f = BAKE / (name + ".bin")
        np.asarray(data, "<f4").tofile(f)
        args.extend(["--tables", f"{name}={f}"])
    for name in outputs:
        args.extend(["--table", f"{name}={BAKE}/{name}.f32"])
    run(LOFT.with_name("loft-tools"), "dump", path, "--skip-render", *args)


def read(name):
    a = np.fromfile(BAKE / (name + ".f32"), "<f4").reshape(-1, 4)
    if not np.isfinite(a).all():
        raise ValueError(f"non-finite {name}")
    return a


def index(p):
    x, y, z = p
    return W // 2 + x + W * (W // 2 + y + W * (LIP + z))


def bake():
    courant = C / (SR * DX)
    assert courant < 1 / np.sqrt(3) and FX <= C / (10 * DX)
    ports = [(x, y, PORT[2]) for x in range(-4, 5) for y in range(-4, 5) if x * x + y * y <= 16]
    grid = [
        [W, W, D, 2],
        [DX, 1 / SR, C, 1.2],
        [0.050, 0.082, 0, 1],
        [*map(index, MICS), 0],
        [65000, 12000, 1, 0],
        [0, 0, (D // 2 - LIP) * DX, 0],
        [N, 0, 0, 0],
        [12000, 10, FX, 1],
    ]
    weights = [[index(p), 1 / len(ports), 0, 0] for p in ports]
    inputs = {"Grid": grid, "PortWeights": weights}
    if "--reuse" in sys.argv:
        for name, table in inputs.items():
            if (BAKE / (name + ".bin")).read_bytes() != np.asarray(table, "<f4").tobytes():
                raise ValueError(f"{name} changed since the bake. Run without --reuse.")
    else:
        dump("bell", inputs, ["Material", "Probes"])
    air = (read("Material")[:, 0] >= 0).reshape(D, W, W)

    # Label face neighbours only. A corner touch transmits no face flow.
    def connected_air(mask):
        labels = ndimage.label(mask)[0].ravel()
        s = labels[index(PORT)]
        return s != 0 and all(labels[index(p)] == s for p in ports + MICS)

    assert connected_air(air)
    blocked = air.copy()
    blocked[LIP - 5, W // 2 - 5 : W // 2 + 6, W // 2 - 5 : W // 2 + 6] = False
    assert not connected_air(blocked)
    data = read("Probes")
    ir = data[:N]
    assert ir[0, 3] == 1 and not ir[1:, 3].any()
    end = N + 16 * W * D
    sections = data[N:end].reshape(16, D, W, 4)
    energy = data[end:, :3].astype(float).reshape(-1, 128, 3).sum(axis=(1, 2))
    assert (energy >= 0).all() and (np.diff(energy) <= 1e-6 * energy[0]).all()
    print("CFL", courant, "connected_air", air.sum(), "energy ratio", energy[-1] / energy[0])
    np.savetxt(BAKE / "energy.txt", energy)
    np.save(BAKE / "green.npy", ir[:, :3])
    wavfile.write(
        BAKE / "stereo-ir.wav", SR, np.rint(ir[:, :2] * (8192 / abs(ir[:, :2]).max())).astype("<i2")
    )
    return ir, sections


def measure(ir):
    # Estimate first compression maximum with a three-point parabola in a
    # short geometric window. Do not lock to the loudest late reflection.
    H = np.fft.rfft(ir[:, :3], n=SR, axis=0)
    gain = abs(H[round(0.85 * FX) : round(1.15 * FX)]).mean(axis=0)
    rows = []
    for ear, mic in enumerate(MICS):
        expected = np.linalg.norm(np.subtract(mic, PORT)) * DX / C * SR
        x = ir[:, ear]
        start = round(expected) - 10
        i = start + signal.find_peaks(x[start : start + 24], height=0.05 * x.max())[0][0]
        assert start < i < start + 23 and x[i] > 0
        peak = i + 0.5 * (x[i - 1] - x[i + 1]) / (x[i - 1] - 2 * x[i] + x[i + 1])
        print(mic, "predicted, measured samples", expected, peak, "gain", gain[ear])
        rows.append([peak, gain[ear], 0.125, FX])
    print(
        "transfer dB rel. crossover",
        [
            (hz, round(float(20 * np.log10(abs(H[hz, 0]) / gain[0])), 1))
            for hz in [0, 20, 40, 80, 120, 200, 350, 500, 900, 1400, 2000]
        ],
    )
    return rows


def graphs(ir, sections, rows):
    plt.style.use("dark_background")
    plt.rcParams.update(
        {
            "figure.facecolor": "#0d1420",
            "axes.facecolor": "#0d1420",
            "axes.edgecolor": "#34404e",
            "text.color": "#e5ebf5",
        }
    )
    colors = ["#ffb454", "#63d8de", "#e098ed"]
    fig, axes = plt.subplots(1, 3, figsize=(13, 4.3), layout="constrained")
    for ax, k in zip(axes, [1, 3, 5]):
        p, _, loss, _ = sections[k].T
        img = np.ma.masked_where(loss < 0, np.arcsinh(p / 6.0))
        cmap = matplotlib.colors.LinearSegmentedColormap.from_list(
            "pressure", ["#b9fafa", "#238bcb", "#09111f", "#d14132", "#ffe79a"]
        )
        cmap.set_bad("#717e91")
        ax.imshow(
            img,
            origin="lower",
            cmap=cmap,
            vmin=-6,
            vmax=6,
            interpolation="nearest",
            extent=DX * np.array([-LIP - 0.5, D - LIP - 0.5, -W / 2, W / 2]),
        )
        for c, (x, y, z) in zip(colors, MICS):
            ax.scatter(z * DX, x * DX, s=45, c=c, ec="white", lw=1.0)
        ax.set_title(f"{(24 * (k + 1) - 1) / 48:.2f} ms", loc="left")
        ax.set_xlabel("Distance aft of lip (m)")
    axes[0].set_ylabel("Transverse position (m)")
    fig.suptitle(
        "Firefly  /  axial pressure     •     blue rarefaction     •     red compression", fontsize=15
    )
    fig.savefig(OUT / "serenity_bell_fdtd_slice.png", dpi=125)
    plt.close(fig)
    fig, axes = plt.subplots(3, 1, figsize=(12, 5), sharex=True, layout="constrained")
    for k, (ax, c, row, (x, y, z)) in enumerate(zip(axes, colors, rows, MICS)):
        ax.plot(np.arange(N) / 48, ir[:, k], color=c, lw=0.85)
        ax.axvline(row[0] / 48, ls=":", color="white", alpha=0.65)
        ax.set_title(
            f"{np.degrees(np.arctan2(x, z)):+.1f}°    /    first compression {row[0] / 48:.3f} ms",
            loc="left",
            fontsize=10,
        )
        ax.set_ylabel("Pa")
        ax.set_xlim(0, N / 48)
    axes[-1].set_xlabel("Time since unit flux impulse (ms)")
    fig.savefig(OUT / "serenity_bell_ir.png", dpi=125)
    plt.close(fig)


def deliver(track):
    # Zero-phase 4th-order 32 Hz Butterworth speaker-protection HPF (2nd-order sosfiltfilt):
    # strips speaker-buzzing < 25 Hz infrasound with ZERO phase-ringing overshoot on the shock front!
    from scipy import signal as sig
    sos_hp = sig.butter(2, 32.0, btype="highpass", fs=SR, output="sos")
    track = sig.sosfiltfilt(sos_hp, track, axis=0)
    # A single linked gain + transparent soft knee so crest stays 11-13 dB and LUFS ~ -14.
    sr, film = wavfile.read(OUT / "rocket-deep-seismic-full18s.wav")
    assert sr == SR and film.shape == (18 * sr, 2) and film.dtype == np.int16
    rms_act = float(np.sqrt(np.mean(track[int(0.2 * SR) : int(2.6 * SR)] ** 2)))
    scaled = track * (0.215 / max(rms_act, 1e-9))
    mag = np.max(np.abs(scaled), axis=1, keepdims=True)
    over = mag > 0.56
    knee = np.where(over, 0.56 + 0.24 * np.tanh((mag - 0.56) / 0.24), mag)
    track = scaled * np.where(over, knee / np.maximum(mag, 1e-12), 1.0)
    peak = max(audit.true_peak_4x(c) for c in track.T)
    assert 0 < peak < 1e6
    gain = min(1.0, 0.820 / peak)
    stem = np.rint(track * (gain * 32767)).astype("<i2")
    start = round(12.8 * SR)
    film[start:] = 0
    film[start : start + len(stem)] = stem
    clip = stem[: round(2.5 * SR)].copy()
    fade = 960  # 20 ms cosine fade-out prevents end-of-clip speaker pop
    w = 0.5 * (1.0 + np.cos(np.pi * np.arange(1, fade + 1) / fade))
    clip[-fade:] = np.rint(clip[-fade:] * w[:, None])
    for name, pcm in [("full18s", film), ("takeoff-5s", stem), ("takeoff-clip", clip)]:
        path = OUT / f"{PREFIX}-{name}.wav"
        wavfile.write(path, SR, pcm)

    vid_src = OUT.parent / "jet-fibre3d/jet-final-fibre3d.mp4"
    if not vid_src.exists():
        vid_src = OUT.parent / "astra-v4/jet-final-volumetric.mp4"
    run(
        "ffmpeg",
        "-v",
        "error",
        "-y",
        "-i",
        vid_src,
        "-i",
        OUT / f"{PREFIX}-takeoff-clip.wav",
        "-map",
        "0:v:0",
        "-map",
        "1:a:0",
        "-c:v",
        "libx264",
        "-threads",
        "2",
        "-pix_fmt",
        "yuv420p",
        "-crf",
        "16",
        "-movflags",
        "+faststart",
        "-c:a",
        "aac",
        "-b:a",
        "192k",
        "-ar",
        "48000",
        "-ac",
        "2",
        OUT / f"{PREFIX}-volumetric.mp4",
    )
    run(
        "ffmpeg",
        "-v",
        "error",
        "-y",
        "-i",
        OUT / f"{PREFIX}-volumetric.mp4",
        "-vn",
        "-t",
        "2.5",
        BAKE / "decoded.wav",
    )


def verify():
    # Catch an accidental dry bass bypass or a polarity error at the
    # crossover. Kernel holds the two paths before WGSL adds them.
    response = np.fft.rfft(read("Kernel"), n=SR, axis=0)
    low, high = response[:, :2], response[:, 2:]
    phase = np.angle(low[FX] / high[FX], deg=True)
    leak = 20 * np.log10(abs(high[120] / low[120]))
    assert np.all(abs(phase) < 30) and np.all(leak < -70)
    report = {
        "crossover": {
            "hz": FX,
            "phase_error_deg": phase.tolist(),
            "direct_over_fdtd_120hz_db": leak.tolist(),
        }
    }
    for name, path in [
        ("reference", OUT / "rocket-deep-seismic-takeoff-5s.wav"),
        ("stem", OUT / f"{PREFIX}-takeoff-5s.wav"),
        ("clip", OUT / f"{PREFIX}-takeoff-clip.wav"),
        ("decoded", BAKE / "decoded.wav"),
        ("film", OUT / f"{PREFIX}-full18s.wav"),
    ]:
        # The audit's 0.2–2.8 s window only describes a takeoff stem.
        # The whole film has its own opening, so score its levels separately.
        result = evaluate_math_signals(path, "rocket")
        sr, pcm = wavfile.read(path)
        assert sr == SR and pcm.shape[1] == 2
        result["frames"] = len(pcm)
        if name != "film":
            result["launch"] = audit.analyze_stem(path)
        report[name] = result
        print(
            name, result["defects"], result["loudness"]["integrated_lufs"], "LUFS", result.get("launch")
        )
    (BAKE / "delivery.json").write_text(json.dumps(report, indent=2, allow_nan=False))
    assert report["film"]["pass"] and report["film"]["loudness"]["peak_dbtp"] <= -1
    assert report["film"]["frames"] == 18 * SR
    assert report["stem"]["frames"] == 5 * SR and report["clip"]["frames"] == 120000
    for name in ("stem", "clip", "decoded"):
        assert report[name]["pass"], report[name]["defects"]
        m = report[name]["launch"]
        assert (
            m["pass"]
            and m["true_peak_dbtp"] <= -1
            and m["lr_corr"] >= 0.5
            and 8 <= m["active_crest_db"] <= 15
        ), m
        assert 55 <= m["bands"]["sub_20_120"] <= 68


def publish():
    takes = [
        ("before-whirr", "Before Whirr", "The original FM sweep rises over a sustained two-note chord."),
        (
            "rocket-deep-seismic",
            "Parametric IMAX Seismic Orbital Thunder",
            "The approved blast combines rolling sub-bass, asymmetric crackle and short reflection taps.",
        ),
        (
            PREFIX,
            "★ Real 3D FDTD Engine Bell Seismic",
            "Three-dimensional wave propagation through the throat and flared lip, heard from two angles.",
        ),
    ]
    qa, plots, variants = {}, [], []
    for key, label, description in takes:
        take = {
            "id": key,
            "label": label,
            "what": description,
            "fullWav": key + "-full18s.wav",
            "stemWav": key + "-takeoff-5s.wav",
            "mp4": key + "-volumetric.mp4",
        }
        variants.append(take)
        stem = OUT / take["stemWav"]
        meters = audit.analyze_stem(stem)
        qa[take["id"]] = meters
        take["meters"] = meters
        plots.append((take["label"], stem))
    audit.make_spectrograms(OUT, plots)
    (OUT / "qa.json").write_text(json.dumps(qa, indent=2))
    page = (HERE / "bell.html").read_text()
    (OUT / "bell-manifest.json").write_text(
        json.dumps({"outDir": str(OUT), "variants": variants}, indent=2)
    )
    rows = json.dumps(variants, ensure_ascii=False).replace("<", r"\u003c")
    (OUT / "index.html").write_text(page.replace("/*TAKES*/", rows))


if __name__ == "__main__":
    BAKE.mkdir(exist_ok=True)
    ir, sections = bake()
    rows = measure(ir)
    graphs(ir, sections, rows)
    dump("takeoff", {"Response": ir, "Join": rows[:2]}, ["Kernel", "Drive", "Field", "Track"])
    for name in ["Kernel", "Drive", "Field"]:
        print(name, np.std(read(name), axis=0))
    deliver(read("Track")[:, :2].astype(float))
    verify()
    publish()
