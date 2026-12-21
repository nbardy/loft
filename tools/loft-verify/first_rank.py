#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Catch a moving collider crossing a posed body without waking it.

tools/gpu_lock.sh uv run --script tools/loft-verify/first_rank.py --frames 15 17 22

Measure actual GPU tables at three cadences. Save paired stills from a
continuous take so a direct seek doesn't accidentally test the rest pose.
"""
import argparse
import json
import math
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCENE = "scenes/fired_hearth/first_rank.loft"
CAMERA = "scenes/fired_hearth/first_rank_camera.loft"
BONES = [(0, 1), (1, 2), (1, 3), (3, 4), (1, 5), (5, 6), (0, 7), (7, 8), (0, 9), (9, 10), (6, 11)]
# Byte strides for three bodies of twelve nodes, two contact slots per
# body, four moving capsules with a previous and current pose each.
STRIDE = {"RagdollState": 3 * 16, "RagdollNodes": 36 * 32,
          "RagdollContacts": 6 * 64, "RagdollColliders": 8 * 32}


def take(tools, scene, fps, *controls):
    count = 3 * fps + 1
    with tempfile.TemporaryDirectory(prefix="loft-rank-") as tmp:
        files = {key: Path(tmp) / key for key in STRIDE}
        subprocess.run([tools, "dump", scene, "--stream", "--skip-render", "--size", "96x54",
                        "--frames", str(count), "--fps", str(fps), *controls,
                        *(arg for key, p in files.items() for arg in ("--table", f"{key}={p}"))],
                       check=True, cwd=ROOT, stdout=subprocess.DEVNULL)
        data = {key: file.read_bytes() for key, file in files.items()}
    for key, buf in data.items():
        assert len(buf) == count * STRIDE[key], f"short stream in {key}"
        assert all(math.isfinite(x) for (x,) in struct.iter_unpack("<f", buf)), key
    return data


def measure(data, fps):
    stamps = list(struct.iter_unpack("<4f", data["RagdollState"]))
    points = list(struct.iter_unpack("<8f", data["RagdollNodes"]))
    contacts = list(struct.iter_unpack("<16f", data["RagdollContacts"]))
    rows = []
    for body in range(3):
        assert all(abs(s[0] - 1 - n / fps) < 2e-6 for n, s in enumerate(stamps[body::3])), "wrong clock"
        live = [s[1] > 0.5 for s in stamps[body::3]]
        assert live == sorted(live), "active body reverted to animation"
        start = live.index(True) if any(live) else None
        poses = [points[i:i + 12] for i in range(body * 12, len(points), 36)]
        lengths = [math.dist(poses[0][i][:3], poses[0][j][:3]) for i, j in BONES]
        errors = [abs(math.dist(p[i][:3], p[j][:3]) - d) for p in poses for (i, j), d in zip(BONES, lengths)]
        speeds = [math.hypot(*v[4:7]) for p in poses for v in p]
        assert all(p == poses[0] for p in poses[:start]), "unstruck pose drifted"
        event = None
        if start is not None:
            blade, hit = contacts[6 * start + 2 * body:][:2]
            assert blade[7] == 0 and hit[7] > 0, "handoff was not caused by the moving surface"
            event = dict(node=int(hit[15]), impulse_Ns=round(hit[7], 3))
        rows.append(dict(wake_s=round(start / fps, 5) if start is not None else None, strongest_at_wake=event,
                         max_bone_error_m=round(max(errors), 5), max_speed_m_s=round(max(speeds), 3),
                         chest_y_m=round(poses[-1][1][1], 3),
                         final_speed_m_s=round(max(speeds[-12:]), 3)))
    return rows


def render_pair(cli, data, n, out):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        tables = []
        for key in ("RagdollState", "RagdollNodes"):
            stride, path = STRIDE[key], Path(tmp) / key
            path.write_bytes(data[key][n * stride:(n + 1) * stride])
            tables.extend(("--table", f"{key}={path}"))
        # Decode the exact f32 stamp. Rounding n / fps again can advance
        # the restored body a second time on a very small step.
        clock = struct.unpack_from("<f", data["RagdollState"], n * STRIDE["RagdollState"])[0] - 1
        for scene, options in [(SCENE, []), (CAMERA, ["--set", "shadow_size=768", "--live", "samples=1",
                                                      "--live", "print_exposure=.693", "--live", "air_density=1.42",
                                                      "--live", "sand_haze=.94"])]:
            frame = Path(tmp) / f"{Path(scene).stem}_{n:02}.webp"
            subprocess.run([cli, "render", scene, "--size", "832x468", "--time", str(clock),
                            "--live", f"sim_time={clock}", *tables, *options, "--out", frame], check=True, cwd=ROOT)
            deviation = subprocess.check_output(["magick", frame, "-format", "%[fx:standard_deviation]", "info:"])
            if not float(deviation) > 0.01:
                raise ValueError(f"flat image returned for {frame.name}")
        for frame in Path(tmp).glob("*.webp"):
            frame.replace(out / frame.name)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--json", type=Path)
    ap.add_argument("--frames", type=int, nargs="+", default=[], help="paired stills, zero-based at 24 fps (0..72)")
    ap.add_argument("--out", type=Path, default=ROOT / "out/fired_hearth/first_rank")
    args = ap.parse_args()
    if any(not 0 <= n <= 72 for n in args.frames):
        ap.error("frames must be in 0..72")
    tools = args.tools.resolve()
    filmed = take(tools, CAMERA, 24)
    practice = take(tools, SCENE, 24)
    for key in STRIDE:
        assert filmed[key] == practice[key], f"the cameras disagree on {key}"
    runs = {"24": measure(filmed, 24)}
    for hz in (30, 60):
        runs[str(hz)] = measure(take(tools, SCENE, hz), hz)
    clear = measure(take(tools, SCENE, 30, "--live", "lateral=-3"), 30)
    report = json.dumps(dict(rates=runs, shifted=clear), indent=2) + "\n"
    print(report, end="")
    if args.json:
        args.json.write_text(report)
    assert all(b["wake_s"] is None for b in clear), "moving the leg clear still caused a fall"
    for i in (0, 1):
        hits = [rows[i]["wake_s"] for rows in runs.values()]
        assert None not in hits and max(hits) - min(hits) <= 1 / 24, "first contact varies by over a frame"
    for rows in runs.values():
        assert rows[0]["wake_s"] < rows[1]["wake_s"] and rows[2]["wake_s"] is None
        assert all(row["chest_y_m"] < 0.5 for row in rows[:2]), "a struck body did not settle"
        assert all(row["max_bone_error_m"] < 0.04 and row["max_speed_m_s"] < 20 for row in rows)
    for n in args.frames:
        render_pair(tools.with_name("loft"), filmed, n, args.out.resolve())
    print("first rank passed")


if __name__ == "__main__":
    main()
