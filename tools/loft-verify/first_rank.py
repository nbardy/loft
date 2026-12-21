#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
"""Catch a moving collider crossing a posed body without waking it.

tools/gpu_lock.sh uv run --script tools/loft-verify/first_rank.py --frames 15 17 22
tools/gpu_lock.sh --gpu-burst --gpu-util 25 --cpu-cores 1 --mem 1 --max-wait 60 uv run --script tools/loft-verify/first_rank.py --review

Use --stride 4.4 for the longer step, the offset heel and a pull on the far wire.
--record TAKE.zip preserves the streams. --replay TAKE.zip checks them offline.
Measure actual GPU tables at three cadences. Save paired stills from a
continuous take so a direct seek doesn't accidentally test the rest pose.
"""
import argparse
import json
import math
import struct
import subprocess
import tempfile
import zipfile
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
    return data


# At this offset a boot can slip under the descending foot. An earlier
# sole kept it trapped and stretched the shin by 22 cm after the plant.
HEEL_OFFSET = 0.18

# The same fixed-size, little-endian streams feed the online and offline
# checks. Keep the camera take independent so a changed schedule is visible.
RATES = {"camera": 24, "24": 24, "30": 30, "60": 60, "clear": 30}
PULL_RATES = {"pull24": 24, "pull30": 30, "pull60": 60, "slack": 24}


def record(path, stride, origin, takes):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        desc = dict(stride_m=stride, origin=origin)
        if "heel" in takes:
            desc["heel_offset_m"] = HEEL_OFFSET
        if "pull24" in takes:
            desc["rein_bias"] = -1
        z.writestr("take.json", json.dumps(desc))
        for name, tables in takes.items():
            for key, buf in tables.items():
                z.writestr(f"{name}/{key}.f32", buf)


def replay(path):
    with zipfile.ZipFile(path) as z:
        if z.getinfo("take.json").file_size > 16384:
            raise ValueError("oversized take description")
        desc = json.loads(z.read("take.json"))
        # A take is also a record of which step and solver were evaluated.
        # A valid set of bytes with a broken label gives a misleading report.
        if not (isinstance(desc, dict) and isinstance(desc.get("stride_m"), (int, float))
                and 1.94 <= desc["stride_m"] <= 4.5 and isinstance(desc.get("origin"), str)
                and desc["origin"].strip()):
            raise ValueError("invalid take description")
        takes = {}
        # The original five streams remain independently replayable.
        rates = RATES.copy()
        if "heel_offset_m" in desc:
            if desc["heel_offset_m"] != HEEL_OFFSET:
                raise ValueError("unexpected heel test offset")
            rates["heel"] = 24
        if "rein_bias" in desc:
            if desc["rein_bias"] != -1 or desc["stride_m"] != 4.4:
                raise ValueError("unexpected steering control")
            rates.update(PULL_RATES)
        for name, hz in rates.items():
            takes[name] = {}
            for key, size in STRIDE.items():
                entry = z.getinfo(f"{name}/{key}.f32")
                if entry.file_size != (3 * hz + 1) * size:
                    raise ValueError(f"wrong length for {entry.filename}")
                takes[name][key] = z.read(entry)
    return desc["stride_m"], desc["origin"], takes


def radial_distance(point, capsule):
    axis = [capsule[k + 4] - capsule[k] for k in range(3)]
    length2 = max(1e-12, sum(a * a for a in axis))
    offset = [point[k] - capsule[k] for k in range(3)]
    t = max(0, min(1, sum(a * x for a, x in zip(axis, offset)) / length2))
    radial = [x - a * t for x, a in zip(offset, axis)]
    distance = math.hypot(*radial)
    overlap = point[7] + (1 - t) * capsule[3] + t * capsule[7] - distance
    return overlap, radial, distance, t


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
            for j, point in enumerate(pose):
                overlap, radial, distance, t = radial_distance(point, c)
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
    for key, size in STRIDE.items():
        buf = data[key]
        assert len(buf) == (3 * fps + 1) * size, f"wrong length for {key}"
        assert all(math.isfinite(x) for (x,) in struct.iter_unpack("<f", buf)), key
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
        # A pin can shorten a shin or shove a boot through the floor even
        # when the actor wakes and settles at exactly the expected times.
        # The standing boots sit 10 mm into sand. Test the dynamic contacts
        # from the first simulated pose, before bodies settle and hide a fault.
        active = poses[start:] if start is not None else []
        burial = max((max(0.0, v[7] - v[1]) for p in active for v in p), default=0.0)
        # Odd rows are the current ends of the sweeps. Check both
        # surfaces so clamping to the floor cannot hide a trapped foot.
        overlap = max((max(0.0, radial_distance(v, c)[0])
                       for i, pose in enumerate(active, start or 0)
                       for c in colliders[8 * i + 1:8 * i + 8:2] for v in pose), default=0.0)
        rows.append(dict(max_burial_m=round(burial, 5), max_overlap_m=round(overlap, 5),
                         wake_s=round(start / fps, 5) if start is not None else None,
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


def render_pair(cli, data, n, out, *, stride=1.94, size="832x468", shadow=768, bias=0):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        tables = []
        for key in ("RagdollState", "RagdollNodes"):
            size_bytes, path = STRIDE[key], Path(tmp) / key
            path.write_bytes(data[key][n * size_bytes:(n + 1) * size_bytes])
            tables.extend(("--table", f"{key}={path}"))
        # Decode the exact f32 stamp. Rounding n / fps again can advance
        # the restored body a second time on a very small step.
        clock = struct.unpack_from("<f", data["RagdollState"], n * STRIDE["RagdollState"])[0] - 1
        camera = ["--set", f"shadow_size={shadow}", "--live", "samples=1", "--live", "print_exposure=.693",
                  "--live", "air_density=1.42", "--live", "sand_haze=.94"]
        for scene, options in [(SCENE, []), (CAMERA, camera)]:
            frame = Path(tmp) / f"{Path(scene).stem}_{n:02}.webp"
            still(cli, scene, frame, size, clock, "--live", f"sim_time={clock}",
                  "--live", f"stride_length={stride}", "--live", f"rein_bias={bias}", *tables, *options)
        for frame in Path(tmp).glob("*.webp"):
            frame.replace(out / frame.name)


def review(cli, data, out, stride=1.94):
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
            live = dict(q["live"], samples=1, stride_length=stride) | change
            settings["aim_z"] += (live["pose_t"] - .35) * (stride - 1.94)
            options = [arg for flag, values in (("--set", settings), ("--live", live))
                       for key, value in values.items() for arg in (flag, f"{key}={value}")]
            still(cli, recipe["scene"], stage / f"{name}.webp",
                  f"{width // 2}x{height // 2}", q["t"], *options)
        render_pair(cli, data, round(22 * math.sqrt(stride / 1.94)), stage, stride=stride, size="512x288", shadow=512)
        for frame in stage.glob("*.webp"):
            frame.replace(out / frame.name)
    print(f"Review stills in {out}")


def check_contacts(runs, clear):
    assert all(b["wake_s"] is None for b in clear), "moving the leg clear still caused a fall"
    for i in (0, 1):
        hits = [rows[i]["wake_s"] for rows in runs.values()]
        assert None not in hits and max(hits) - min(hits) <= 1 / 24, "first contact varies by over a frame"
    for rows in runs.values():
        assert rows[0]["wake_s"] < rows[1]["wake_s"] and rows[2]["wake_s"] is None
        assert all(row["chest_y_m"] < 0.5 for row in rows[:2]), "a struck body did not settle"
        check_limits(rows)


def check_limits(rows):
    assert all(row["max_bone_error_m"] < 0.04 for row in rows), "a segment stretched or collapsed"
    assert all(row["max_speed_m_s"] < 20 for row in rows), "a joint moved too fast"
    assert all(row["max_burial_m"] < 0.001 for row in rows), "an active node went through the floor"
    assert all(row["max_overlap_m"] < 0.04 for row in rows), "an active node stuck inside a collider"


def check_heel(center, shifted):
    # Replaying the centre twice hides the fault. Compare both ends of every capsule.
    for a, b in zip(struct.iter_unpack("<4f", center["RagdollColliders"]),
                    struct.iter_unpack("<4f", shifted["RagdollColliders"])):
        assert abs(b[0] - a[0] - HEEL_OFFSET) < 1e-6 and a[1:] == b[1:], "heel probe is off its mark"
    rows = measure(shifted, 24)
    assert rows[0]["wake_s"] is not None and rows[0]["chest_y_m"] < 0.5, "missing fall in the heel probe"
    assert rows[0]["final_speed_m_s"] < 3.0, "boot still moving after the foot planted"
    check_limits(rows)
    return rows


def check_pull(takes):
    # The bias is still set in the slack take. Tension has to cause the step.
    assert takes["slack"] == takes["24"], "slack wires changed the path"
    period = math.sqrt(4.4 / 1.94)
    landing = -4.4 * math.sin(0.08)
    results = {}
    for hz in (24, 30, 60):
        trial = takes[f"pull{hz}"]
        rows = measure(trial, hz)
        check_limits(rows)
        assert rows[0]["chest_y_m"] < 0.5 and rows[0]["final_speed_m_s"] < 3, "first guard did not fall"
        assert all(r["wake_s"] is None for r in rows[1:]), "far pull failed to clear the other guards"
        # Row 5 is the current heel-to-toe span. A fixed lateral shift or
        # moving a planted foot can both fake the right number of falls.
        ref = takes[str(hz)]["RagdollColliders"]
        for n, frame in enumerate(struct.iter_unpack("<64f", trial["RagdollColliders"])):
            base = struct.unpack_from("<64f", ref, n * STRIDE["RagdollColliders"])
            phase = n / (hz * period)
            for i in (40, 44):
                dx = frame[i] - base[i]
                if phase <= 0.41:
                    assert abs(dx) < 1e-5, "foot steered before lift"
                if phase >= 0.79:
                    assert abs(dx - landing) < 1e-5, "foot missed its target or slid after planting"
        results[str(hz)] = rows
    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--json", type=Path)
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--record", type=Path, help="save both cameras and the control runs to a ZIP")
    mode.add_argument("--replay", type=Path, help="measure a saved take offline without starting a GPU")
    ap.add_argument("--stride", type=float, help="step length in metres, 1.94 (default) through 4.5")
    ap.add_argument("--frames", type=int, nargs="+", default=[], help="paired stills, zero-based at 24 fps (0..72)")
    ap.add_argument("--review", action="store_true", help="wide, pull, release and paired landing in OUT/review")
    ap.add_argument("--out", type=Path, default=ROOT / "out/fired_hearth/first_rank")
    args = ap.parse_args()
    if any(not 0 <= n <= 72 for n in args.frames):
        ap.error("frames must be in 0..72")
    if args.replay:
        if args.stride is not None or args.frames or args.review:
            ap.error("--replay reads the recorded stride and measures tables only")
        stride, origin, takes = replay(args.replay)
    else:
        stride = 1.94 if args.stride is None else args.stride
        if not 1.94 <= stride <= 4.5:
            ap.error("stride must be between 1.94 and 4.5 metres")
        controls = ("--live", f"stride_length={stride}")
        tools = args.tools.resolve()
        origin = "loft-tools dump"
        takes = {name: take(tools, CAMERA if name == "camera" else SCENE, hz, *controls,
                            *(("--live", "lateral=-3") if name == "clear" else ()))
                 for name, hz in RATES.items()}
        if stride == 4.4:
            takes["heel"] = take(tools, SCENE, 24, *controls, "--live", f"lateral={HEEL_OFFSET}")
            for name, hz in PULL_RATES.items():
                scene = CAMERA if name == "pull24" else SCENE
                load = 0 if name == "slack" else 1
                takes[name] = take(tools, scene, hz, *controls, "--live", "rein_bias=-1",
                                   "--live", f"rein_load={load}")
        if args.record:
            record(args.record, stride, origin, takes)
    filmed = takes["camera"]
    for key in STRIDE:
        assert filmed[key] == takes["24"][key], f"the cameras disagree on {key}"
    runs = {str(hz): measure(takes[str(hz)], hz) for hz in (24, 30, 60)}
    clear = measure(takes["clear"], 30)
    result = dict(origin=origin, stride_m=stride, rates=runs, shifted=clear)
    if "heel" in takes:
        result["heel"] = dict(offset_m=HEEL_OFFSET, bodies=check_heel(takes["24"], takes["heel"]))
    if "pull24" in takes:
        # At the 4.4 m stride the rendered 69 mm sword fist first meets
        # the skin on tick 220 of 240. A full-height toe in midair woke
        # the guard on tick 212. The same two falls hid that error.
        for rows in runs.values():
            touch = rows[1]["reconstructed_first_touch"]
            assert touch["node"] == 6 and abs(round(touch["time_s"] * 240) - 220) <= 1, "sword hand out of sync"
        result["far_pull"] = dict(rein_bias=-1, rates=check_pull(takes))
    report = json.dumps(result, indent=2) + "\n"
    print(report, end="")
    if args.json:
        args.json.write_text(report)
    check_contacts(runs, clear)
    cli = args.tools.resolve().with_name("loft")
    if args.review:
        review(cli, filmed, args.out.resolve() / "review", stride)
    for n in args.frames:
        render_pair(cli, filmed, n, args.out.resolve(), stride=stride)
        if "pull24" in takes:
            render_pair(cli, takes["pull24"], n, args.out.resolve() / "far_pull", stride=stride, bias=-1)
    print("first rank passed")


if __name__ == "__main__":
    main()
