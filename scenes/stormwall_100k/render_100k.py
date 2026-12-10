#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""Render STORMWALL 100k's four beats from one stepped run, with gpu_ms and pass_ms.

Run from the checkout root, inside the machine's GPU slot:

    agent-build --gpu --max-minutes 10 "stormwall 100k" \\
        uv run scenes/stormwall_100k/render_100k.py --out OUT_DIR --contention exclusive

The scene is state (the melee and the pressure field), so a still at T is only
the frame at T after every frame before it on the same instance. This starts
one `loft-tools serve`, renders t = 0, 1/30, ... 9.4 s in order at one size,
and keeps the frames at 0.4, 4.0, 6.2 and 9.4 s. Frame 0 is the restart state:
the melee starts from the stateless rows, the pressure field from zero, and
the impostor atlas bakes in its compute passes.

Every stepped frame's gpu_ms and pass_ms are recorded. A beat's timing is its
own frame plus the stepped frames within 0.2 s either side, so no frame is
rendered twice and the state is never disturbed to take a timing. Timings carry
the --contention the caller declares; only compare runs taken under the same one.

--compare-m1 then renders scenes/stormwall (M1's ray-traced soldiers, stateless)
at the same four times and size, in the same process and so the same GPU slot.

Writes stormwall_100k_<beat>_t<t>.webp, stormwall_100k_4beat.webp and
gpu_ms_100k.json (and m1_<beat>_t<t>.webp with --compare-m1).
"""
from __future__ import annotations

import argparse
import json
import re
import statistics
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SCENE = ROOT / "scenes/stormwall_100k/main.loft"
M1_SCENE = ROOT / "scenes/stormwall/main.loft"
BEATS = [
    ("beat1_clash", 0.4, "Beat 1  0.4 s  duel in the stream"),
    ("beat2_seam", 4.0, "Beat 2  4.0 s  the contact seam"),
    ("beat3_lightning", 6.2, "Beat 3  6.2 s  lightning over the wall"),
    ("beat5_breach", 9.4, "Beat 5  9.4 s  the breach"),
]
WINDOW_S = 0.2


def pass_names(loft: Path, scene: Path) -> list[str]:
    """Schedule order, as `loft check` prints it; pass_ms comes back in this order."""
    text = subprocess.run([str(loft), "check", str(scene)], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return [name.strip() for name in re.search(r"passes \[(.*)\]", text).group(1).split(",")]


def group_of(name: str) -> str:
    if name.startswith("crowd_pressure"):
        return "pressure"
    if name.startswith("clash_"):
        return "melee"
    if name in ("crowd_clear", "crowd_intent", "crowd_resolve", "crowd_cull_bin", "crowd_debris"):
        return "crowd_sim"
    if name == "storm_world":
        return "world"
    if name in ("crowd_chunks", "crowd_near", "crowd_far") or name.startswith(("mesh_", "impostor_")):
        return "soldiers_and_chunks"
    if name in ("storm_atmos", "crowd_glow", "crowd_sparks"):
        return "atmos_and_fx"
    return "lens_and_bloom"


class Server:
    """One `loft-tools serve` process: one instance per scene and size, state kept between requests."""

    def __init__(self, tools: Path, scene: Path, port: int, size: str, work: Path, ready_s: float):
        self.url = f"http://127.0.0.1:{port}"
        self.proc = subprocess.Popen(
            [str(tools), "serve", str(scene), "--port", str(port), "--size", size, "--out-dir", str(work), "--idle-timeout", "120"],
            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        deadline = time.monotonic() + ready_s
        assert self.proc.stdout and self.proc.stderr
        while time.monotonic() < deadline:
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError(f"loft-tools serve exited: {self.proc.stderr.read().strip()}")
            if line.lstrip().startswith("{") and json.loads(line).get("ready"):
                self.ready = json.loads(line)
                return
        self.close()
        raise RuntimeError(f"loft-tools serve was not ready in {ready_s:.0f} s")

    def frame(self, t: float, size: str, out: str) -> dict:
        # `t` is the host clock and `sim_time` the shot clock. Send both on every call.
        body = json.dumps({"out": out, "size": size, "t": t, "live": {"sim_time": t}}).encode()
        request = urllib.request.Request(self.url + "/render", data=body, headers={"content-type": "application/json"})
        with urllib.request.urlopen(request, timeout=300.0) as reply:
            result = json.loads(reply.read())
        if result.get("status") != "ok":
            raise RuntimeError(f"render at {t} s failed: {result}")
        return result

    def close(self) -> None:
        try:
            request = urllib.request.Request(self.url + "/quit", data=b"{}", headers={"content-type": "application/json"})
            urllib.request.urlopen(request, timeout=5.0).read()
        except OSError:
            pass
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()


def percentile(values: list[float], q: float) -> float:
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, round(q * (len(ordered) - 1)))]


def named(passes: list[float], names: list[str]) -> dict | list:
    return dict(zip(names, passes)) if len(passes) == len(names) else passes


def timing(frames: list[dict], names: list[str]) -> dict:
    """gpu_ms percentiles, per-pass medians and per-group medians over a set of frames."""
    gpu = [f["gpu_ms"] for f in frames if f["gpu_ms"] is not None]
    out: dict = {"frames": len(frames)}
    if gpu:
        out["gpu_ms"] = {"p50": round(percentile(gpu, 0.5), 3), "p95": round(percentile(gpu, 0.95), 3), "min": min(gpu), "max": max(gpu)}
    rows = [f["pass_ms"] for f in frames if f["pass_ms"] and len(f["pass_ms"]) == len(names)]
    if rows:
        medians = [round(statistics.median(r[i] for r in rows), 3) for i in range(len(names))]
        out["pass_ms_median"] = dict(zip(names, medians))
        groups: dict[str, float] = {}
        for name, ms in zip(names, medians):
            groups[group_of(name)] = round(groups.get(group_of(name), 0.0) + ms, 3)
        out["group_ms_median"] = groups
    return out


def keep_still(reply: dict, path: Path) -> dict:
    Image.open(reply["artifacts"][0]).convert("RGB").save(path, "WEBP", quality=95, method=6)
    metrics = reply.get("metrics", {})
    return {k: metrics.get(k) for k in ("p50_luma", "p95_luma", "blown_white_pct", "crushed_black_pct", "warnings")}


def agent_build_status() -> str:
    try:
        return subprocess.run([str(Path.home() / ".local/bin/agent-build"), "--status"], capture_output=True, text=True, timeout=20).stdout
    except (OSError, subprocess.TimeoutExpired):
        return "unavailable"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--contention", required=True, help="how the GPU was held, e.g. exclusive, gpu-burst beside training")
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--loft", type=Path, default=ROOT / "target/lab/loft")
    ap.add_argument("--port", type=int, default=7796)
    ap.add_argument("--size", default="1280x720", help="the one size every stepped frame is rendered at")
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--until", type=float, default=9.4)
    ap.add_argument("--compare-m1", action="store_true", help="also time scenes/stormwall at the four beats, same slot and size")
    ap.add_argument("--m1-frames", type=int, default=12, help="timed M1 frames per beat after 2 warm-ups")
    ap.add_argument("--ready-seconds", type=float, default=240.0)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    names = pass_names(args.loft, SCENE)
    count = int(round(args.until * args.fps)) + 1
    keep = {int(round(t * args.fps)): (name, t, label) for name, t, label in BEATS if t <= args.until + 1e-9}
    report = {"scene": str(SCENE.relative_to(ROOT)), "contention": args.contention, "size": args.size, "fps": args.fps,
              "stepped": f"t = 0 .. {args.until} s, {count} frames on one instance", "passes": names,
              "agent_build_status_at_start": agent_build_status(), "beats": {}}
    frames, tiles = [], []
    with tempfile.TemporaryDirectory(prefix="stormwall_100k_") as tmp:
        server = Server(args.tools, SCENE, args.port, args.size, Path(tmp), args.ready_seconds)
        report["compile_ms"] = server.ready.get("compile_ms")
        try:
            for i in range(count):
                t = i / args.fps
                beat = keep.get(i)
                reply = server.frame(t, args.size, f"{beat[0]}.png" if beat else "_step.png")
                metrics = reply.get("metrics", {})
                frames.append({"t": round(t, 4), "gpu_ms": metrics.get("gpu_ms"), "pass_ms": metrics.get("pass_ms") or []})
                if beat:
                    name, bt, label = beat
                    path = args.out / f"stormwall_100k_{name}_t{bt:.1f}.webp"
                    report["beats"][name] = {"t": bt, "label": label, "file": path.name, **keep_still(reply, path)}
                    tiles.append((Image.open(path).convert("RGB"), label))
                    print(f"{path.name}: gpu_ms {metrics.get('gpu_ms')} p50 {metrics.get('p50_luma')} blown {metrics.get('blown_white_pct')}%", flush=True)
        finally:
            server.close()

        report["frame0_restart_and_bake"] = {"gpu_ms": frames[0]["gpu_ms"], "pass_ms": named(frames[0]["pass_ms"], names)}
        report["steady"] = timing(frames[1:], names)
        for i, (name, bt, _) in keep.items():
            entry = report["beats"][name]
            entry["frame"] = {"gpu_ms": frames[i]["gpu_ms"], "pass_ms": named(frames[i]["pass_ms"], names)}
            entry["window"] = {"seconds": [round(bt - WINDOW_S, 3), round(bt + WINDOW_S, 3)],
                               **timing([f for f in frames[1:] if abs(f["t"] - bt) <= WINDOW_S + 1e-6], names)}
        report["frames"] = frames

        if args.compare_m1:
            m1_names = pass_names(args.loft, M1_SCENE)
            server = Server(args.tools, M1_SCENE, args.port, args.size, Path(tmp), args.ready_seconds)
            m1 = {"scene": str(M1_SCENE.relative_to(ROOT)), "passes": m1_names, "frames_per_beat": args.m1_frames,
                  "note": "stateless: each beat is the same frame rendered 2 + frames_per_beat times", "beats": {}}
            try:
                for name, bt, _ in BEATS:
                    timed = []
                    for k in range(args.m1_frames + 2):
                        reply = server.frame(bt, args.size, f"m1_{name}.png")
                        if k >= 2:
                            metrics = reply.get("metrics", {})
                            timed.append({"gpu_ms": metrics.get("gpu_ms"), "pass_ms": metrics.get("pass_ms") or []})
                    path = args.out / f"m1_{name}_t{bt:.1f}.webp"
                    m1["beats"][name] = {"file": path.name, **keep_still(reply, path), **timing(timed, m1_names)}
                    print(f"M1 {name}: {m1['beats'][name].get('gpu_ms')}", flush=True)
            finally:
                server.close()
            report["m1_same_slot"] = m1

    w, h = (int(v) for v in args.size.lower().split("x"))
    sheet = Image.new("RGB", (w * 2, h * 2))
    draw = ImageDraw.Draw(sheet)
    for i, (image, label) in enumerate(tiles):
        corner = ((i % 2) * w, (i // 2) * h)
        sheet.paste(image, corner)
        draw.rectangle([corner[0] + 12, corner[1] + 12, corner[0] + 24 + 7 * len(label), corner[1] + 34], fill=(0, 0, 0))
        draw.text((corner[0] + 18, corner[1] + 17), label, fill=(235, 235, 235))
    sheet.save(args.out / "stormwall_100k_4beat.webp", "WEBP", quality=95, method=6)
    (args.out / "gpu_ms_100k.json").write_text(json.dumps(report, indent=1) + "\n")
    print(f"steady gpu_ms {report['steady'].get('gpu_ms')}; wrote {args.out / 'stormwall_100k_4beat.webp'} and gpu_ms_100k.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
