#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Catch a moving collider crossing a posed body without waking it.

tools/gpu_lock.sh uv run --script tools/loft-verify/first_rank.py --frames 15 17 22
tools/gpu_lock.sh --gpu-burst --gpu-util 25 --cpu-cores 1 --mem 1 --max-wait 60 uv run --script tools/loft-verify/first_rank.py --review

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


def reconstruct_touch(pose, sweep, frame, fps):
    # The contact buffer keeps the largest impulse. A second joint can
    # replace the one that woke this stationary pose in the same frame.
    assert all(p[4:7] == (0, 0, 0) for p in pose), "this reconstruction requires a stationary rank"
    steps = 240 // fps
    assert steps * fps == 240
    for tick in range(1, steps + 1):
        best = 0
        for i in range(0, len(sweep), 2):
            before, after = sweep[i:i + 2]
            delta = [y - x for x, y in zip(before, after)]
            c = [x + dx * tick / steps for x, dx in zip(before, delta)]
            axis = [c[k + 4] - c[k] for k in range(3)]
            length2 = max(1e-12, sum(a * a for a in axis))
            for j, point in enumerate(pose):
                offset = [point[k] - c[k] for k in range(3)]
                t = max(0, min(1, sum(a * x for a, x in zip(axis, offset)) / length2))
                radial = [x - a * t for x, a in zip(offset, axis)]
                distance = math.hypot(*radial)
                overlap = point[7] + (1 - t) * c[3] + t * c[7] - distance
                if overlap <= 0:
                    continue
                assert distance > 1e-6, "undefined contact normal on the leg axis"
                normal = [x / distance for x in radial]
                velocity = [fps * ((1 - t) * delta[k] + t * delta[k + 4]) for k in range(4)]
                closing = sum(v * a for v, a in zip(velocity, normal)) + velocity[3]
                if closing > best:
                    best = closing
                    contact = dict(node=j, capsule=i // 2, time_s=round((frame - 1 + tick / steps) / fps, 6),
                                   normal=[round(x, 5) for x in normal], overlap_mm=round(overlap * 1000, 2),
                                   impulse_Ns=round(closing / point[3], 3))
        if best > 0:
            return contact
    raise AssertionError(f"no closing overlap in wake frame {frame} at {fps} Hz")


def measure(data, fps):
    stamps = list(struct.iter_unpack("<4f", data["RagdollState"]))
    points = list(struct.iter_unpack("<8f", data["RagdollNodes"]))
    contacts = list(struct.iter_unpack("<16f", data["RagdollContacts"]))
    colliders = list(struct.iter_unpack("<8f", data["RagdollColliders"]))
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
        event = touch = None
        if start is not None:
            blade, hit = contacts[6 * start + 2 * body:][:2]
            assert blade[7] == 0 and hit[7] > 0, "handoff was not caused by the moving surface"
            touch = reconstruct_touch(poses[0], colliders[8 * start:8 * start + 8], start, fps)
            event = dict(node=int(hit[15]), time_s=round(hit[3], 6), impulse_Ns=round(hit[7], 3))
            assert touch["time_s"] <= event["time_s"] + 2e-6, "peak preceded the onset of contact"
        rows.append(dict(wake_s=round(start / fps, 5) if start is not None else None,
                         reconstructed_first_touch=touch, strongest_at_wake=event,
                         max_bone_error_m=round(max(errors), 5), max_speed_m_s=round(max(speeds), 3),
                         chest_y_m=round(poses[-1][1][1], 3),
                         final_speed_m_s=round(max(speeds[-12:]), 3)))
    return rows


def still(cli, scene, frame, size, clock, *options):
    subprocess.run([cli, "render", scene, "--size", size, "--time", str(clock), *options,
                    "--out", frame], check=True, cwd=ROOT)
    deviation = subprocess.check_output(["magick", frame, "-format", "%[fx:standard_deviation]", "info:"])
    if not float(deviation) > 0.01:
        raise ValueError(f"flat image returned for {frame.name}")


def render_pair(cli, data, n, out, *, size="832x468", shadow=768):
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
        camera = ["--set", f"shadow_size={shadow}", "--live", "samples=1", "--live", "print_exposure=.693",
                  "--live", "air_density=1.42", "--live", "sand_haze=.94"]
        for scene, options in [(SCENE, []), (CAMERA, camera)]:
            frame = Path(tmp) / f"{Path(scene).stem}_{n:02}.webp"
            still(cli, scene, frame, size, clock, "--live", f"sim_time={clock}", *tables, *options)
        for frame in Path(tmp).glob("*.webp"):
            frame.replace(out / frame.name)


def review(cli, data, out):
    recipe = json.loads((ROOT / SCENE).with_name("rider.json").read_text())
    views = {step["id"]: step["args"] for step in recipe["steps"]}
    out.mkdir(parents=True, exist_ok=True)
    # A failed camera must not mix a new pose with a previous landing.
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        stage = Path(tmp)
        profile = views["profile"]
        for name, q, change in [("wide", views["wide"], {}), ("profile", profile, {}),
                                ("release", profile, {"rein_load": 0})]:
            width, height = map(int, q["size"].split("x"))
            settings = dict(q["set"], shadow_size=512)
            live = dict(q["live"], samples=1) | change
            options = [arg for flag, values in (("--set", settings), ("--live", live))
                       for key, value in values.items() for arg in (flag, f"{key}={value}")]
            still(cli, recipe["scene"], stage / f"{name}.webp",
                  f"{width // 2}x{height // 2}", q["t"], *options)
        render_pair(cli, data, 22, stage, size="512x288", shadow=512)
        for frame in stage.glob("*.webp"):
            frame.replace(out / frame.name)
    print(f"Review stills in {out}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--json", type=Path)
    ap.add_argument("--frames", type=int, nargs="+", default=[], help="paired stills, zero-based at 24 fps (0..72)")
    ap.add_argument("--review", action="store_true", help="wide, pull, release and paired landing in OUT/review")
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
    cli = tools.with_name("loft")
    if args.review:
        review(cli, filmed, args.out.resolve() / "review")
    for n in args.frames:
        render_pair(cli, filmed, n, args.out.resolve())
    print("first rank passed")


if __name__ == "__main__":
    main()
