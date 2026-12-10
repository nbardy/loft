#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""Render the close clash by stepping every frame from 0 to 8 s on one instance.

The melee (clash_physics) and the ragdolls are state: a frame shows whatever
the tables hold, so the frame at T is only the frame at T if every frame
before it was stepped first, in order, on the same instance and at the same
size. This script starts one `loft-tools serve`, renders t = 0, 1/fps, ...,
8 s at one size, and keeps one still per set-up, a knockdown sequence, a
contact sheet, and gpu_ms for every stepped frame (pass_ms for kept ones).

Frame 0 is the restart state: both modules start from the crowd's stateless
rows there, and a request more than 0.25 s from the last one restarts them.

    agent-build --gpu --max-minutes 8 "stormwall clash" \\
        uv run scenes/stormwall_clash/render_clash.py --out OUT_DIR --contention exclusive

Timings carry the contention the caller declares. Compare them only with
timings taken under the same contention.
"""
from __future__ import annotations

import argparse
import json
import statistics
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SCENE = ROOT / "scenes/stormwall_clash/main.loft"
# (name, seconds, label). The first three are the set-ups' stills.
KEEP = [
    ("A_line", 2.4, "A  2.4 s  the line along the seam, 35 mm"),
    ("B_duel", 4.4, "B  4.4 s  over the shoulder in the ford, 85 mm"),
    ("C_knockdown", 6.55, "C  6.55 s  the knockdown, 50 mm"),
    ("C_strike", 6.3, "C  6.30 s  the lunge"),
    ("C_contact", 6.45, "C  6.45 s  the blade lands"),
    ("C_down", 7.0, "C  7.00 s  down"),
]
SETUP_CUTS = [("A", 0.0, 2.8), ("B", 2.8, 5.4), ("C", 5.4, 8.01)]


def percentile(values: list[float], q: float) -> float:
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, round(q * (len(ordered) - 1)))]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--contention", required=True, help="how the GPU was held, e.g. exclusive, gpu-burst beside training")
    ap.add_argument("--size", default="1920x1080", help="every frame is stepped at this one size")
    ap.add_argument("--fps", type=float, default=60.0)
    ap.add_argument("--until", type=float, default=8.0)
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--port", type=int, default=7795)
    ap.add_argument("--ready-seconds", type=float, default=170.0)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    width, height = (int(v) for v in args.size.lower().split("x"))

    count = int(round(args.until * args.fps)) + 1
    times = [i / args.fps for i in range(count)]
    keep = {min(range(count), key=lambda i: abs(times[i] - t)): (name, t, label) for name, t, label in KEEP}
    report: dict = {"scene": str(SCENE.relative_to(ROOT)), "contention": args.contention, "size": [width, height],
                    "fps": args.fps, "restart": "frame 0 (t = 0) is the closed-form restart state of both stateful modules",
                    "frames": [], "kept": {}}

    with tempfile.TemporaryDirectory(prefix="stormwall_clash_") as tmp:
        work = Path(tmp)
        url = f"http://127.0.0.1:{args.port}"
        proc = subprocess.Popen([str(args.tools), "serve", str(SCENE), "--port", str(args.port), "--size", args.size,
                                 "--out-dir", str(work), "--idle-timeout", "120"],
                                cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

        def post(route: str, body: dict, timeout: float = 300.0) -> dict:
            request = urllib.request.Request(url + route, data=json.dumps(body).encode(), headers={"content-type": "application/json"})
            with urllib.request.urlopen(request, timeout=timeout) as reply:
                return json.loads(reply.read())

        tiles: dict[str, tuple[Image.Image, str]] = {}
        try:
            assert proc.stdout and proc.stderr
            deadline = time.monotonic() + args.ready_seconds
            while True:
                line = proc.stdout.readline()
                if not line:
                    raise RuntimeError(f"loft-tools serve exited: {proc.stderr.read().strip()}")
                if line.lstrip().startswith("{") and json.loads(line).get("ready"):
                    report["compile_ms"] = json.loads(line).get("compile_ms")
                    break
                if time.monotonic() > deadline:
                    raise RuntimeError(f"loft-tools serve was not ready in {args.ready_seconds:.0f} s")
            started = time.monotonic()
            for i, t in enumerate(times):
                kept = keep.get(i)
                name = f"{kept[0]}.png" if kept else "_step.png"
                # `t` is the host clock and `sim_time` the shot clock. Send both on every call.
                reply = post("/render", {"out": name, "size": args.size, "t": t, "live": {"sim_time": t}})
                if reply.get("status") != "ok":
                    raise RuntimeError(f"render at {t:.4f} s failed: {reply}")
                metrics = reply.get("metrics", {})
                report["frames"].append({"t": round(t, 4), "gpu_ms": metrics.get("gpu_ms")})
                if kept:
                    image = Image.open(reply["artifacts"][0]).convert("RGB")
                    path = args.out / f"clash_{kept[0]}_t{kept[1]:.2f}.webp"
                    image.save(path, "WEBP", quality=95, method=6)
                    tiles[kept[0]] = (image, kept[2])
                    report["kept"][kept[0]] = {"t": round(t, 4), "file": path.name, "label": kept[2],
                                               **{k: metrics.get(k) for k in ("gpu_ms", "pass_ms", "p50_luma", "p95_luma",
                                                                              "blown_white_pct", "crushed_black_pct", "warnings")}}
                    print(f"{path.name}: gpu_ms {metrics.get('gpu_ms')} p50 {metrics.get('p50_luma')} "
                          f"blown {metrics.get('blown_white_pct')}%", flush=True)
            report["wall_s"] = round(time.monotonic() - started, 1)
        finally:
            try:
                post("/quit", {}, timeout=5.0)
            except OSError:
                pass
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.kill()

    summary = {}
    for setup, lo, hi in SETUP_CUTS:
        ms = [f["gpu_ms"] for f in report["frames"] if lo <= f["t"] < hi and f["gpu_ms"] is not None and f["t"] > 0]
        if ms:
            summary[setup] = {"frames": len(ms), "p50": round(statistics.median(ms), 3), "p95": round(percentile(ms, 0.95), 3), "max": round(max(ms), 3)}
    report["gpu_ms_by_setup"] = summary

    # Contact sheet: the three set-ups above, the knockdown below.
    tw, th = width // 2, height // 2
    sheet = Image.new("RGB", (tw * 3, th * 2))
    draw = ImageDraw.Draw(sheet)
    for k, (name, _, _) in enumerate(KEEP):
        image, label = tiles[name]
        corner = ((k % 3) * tw, (k // 3) * th)
        sheet.paste(image.resize((tw, th), Image.LANCZOS), corner)
        draw.rectangle([corner[0] + 10, corner[1] + 10, corner[0] + 20 + 6 * len(label), corner[1] + 30], fill=(0, 0, 0))
        draw.text((corner[0] + 15, corner[1] + 15), label, fill=(235, 235, 235))
    sheet.save(args.out / "clash_contact_sheet.webp", "WEBP", quality=95, method=6)
    (args.out / "clash_gpu_ms.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"stepped {len(report['frames'])} frames under '{args.contention}': {summary}")
    print(f"wrote {args.out / 'clash_contact_sheet.webp'} and clash_gpu_ms.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
