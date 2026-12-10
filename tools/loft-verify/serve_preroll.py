#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
# SPDX-License-Identifier: Apache-2.0
"""Render a stateful Loft scene at chosen times by stepping every frame before them.

Scenes that keep state in tables (stdlib/crowd/clash_physics, the crowd pressure
field, stdlib/physics/ragdoll, cloth) show at time T whatever their tables hold,
so a single request for T is not the frame at T. `loft-tools serve` keeps one
instance, and its tables, per scene, `set`, AOV and size, and does not reset it
between requests. This script starts one server, renders t = start, start + 1/fps,
... in order at one size, and keeps the frames you name. Run it in the GPU slot:

    agent-build --gpu --max-minutes 6 "preroll" \
        uv run tools/loft-verify/serve_preroll.py scenes/smoke_ragdoll.loft \
        --until 3 --save 1.0 2.0 3.0 --out OUT_DIR

Every request sets both the host clock `t` and the live `sim_time`. Saved names
are <stem>_t<seconds>.webp. `--json` also writes gpu_ms for every stepped frame.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scene", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--start", type=float, default=0.0)
    ap.add_argument("--until", type=float, required=True)
    ap.add_argument("--fps", type=float, default=60.0)
    ap.add_argument("--save", type=float, nargs="*", help="times to keep (default: the last frame)")
    ap.add_argument("--size", default="1280x720")
    ap.add_argument("--live", default="sim_time", help="name of the scene's clock parameter")
    ap.add_argument("--port", type=int, default=7793)
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--json", type=Path)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    scene = args.scene.resolve()
    url = f"http://127.0.0.1:{args.port}"
    proc = subprocess.Popen([str(args.tools), "serve", str(scene), "--port", str(args.port), "--size", args.size,
                             "--out-dir", str(args.out), "--idle-timeout", "120"],
                            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def post(route: str, body: dict, timeout: float = 300.0) -> dict:
        request = urllib.request.Request(url + route, data=json.dumps(body).encode(), headers={"content-type": "application/json"})
        with urllib.request.urlopen(request, timeout=timeout) as reply:
            return json.loads(reply.read())

    frames = []
    try:
        assert proc.stdout and proc.stderr
        deadline = time.monotonic() + 170.0
        while True:
            line = proc.stdout.readline()
            if not line:
                raise RuntimeError(f"loft-tools serve exited: {proc.stderr.read().strip()}")
            if line.lstrip().startswith("{") and json.loads(line).get("ready"):
                break
            if time.monotonic() > deadline:
                raise RuntimeError("loft-tools serve was not ready in 170 s")
        count = int(round((args.until - args.start) * args.fps)) + 1
        times = [args.start + i / args.fps for i in range(count)]
        keep = {min(range(count), key=lambda i: abs(times[i] - t)) for t in (args.save or [args.until])}
        for i, t in enumerate(times):
            name = f"{scene.stem}_t{t:.3f}.webp" if i in keep else "_preroll.png"
            reply = post("/render", {"out": name, "size": args.size, "t": t, "live": {args.live: t}})
            if reply.get("status") != "ok":
                raise RuntimeError(f"render at {t} s failed: {reply}")
            metrics = reply.get("metrics", {})
            frames.append({"t": round(t, 4), "gpu_ms": metrics.get("gpu_ms"), "kept": i in keep})
            if i in keep:
                print(f"{name}: p50 {metrics.get('p50_luma')} blown {metrics.get('blown_white_pct')}% gpu_ms {metrics.get('gpu_ms')}", flush=True)
    finally:
        try:
            post("/quit", {}, timeout=5.0)
        except OSError:
            pass
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        (args.out / "_preroll.png").unlink(missing_ok=True)
    if args.json:
        args.json.write_text(json.dumps({"scene": str(args.scene), "size": args.size, "fps": args.fps, "frames": frames}, indent=2) + "\n")
    print(f"stepped {len(frames)} frames, kept {sum(f['kept'] for f in frames)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
