#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""Render STORMWALL's four hero beats, a 2x2 proof sheet and a gpu_ms profile.

Run from the checkout root, inside the machine's GPU slot:

    agent-build --gpu --max-minutes 5 "stormwall beats" \
        uv run scenes/stormwall/render_stormwall.py --out OUT_DIR --contention exclusive

The script starts one `loft-tools serve`, sets the live `sim_time` on every
request (live parameters persist between requests), and quits the server when
done. Stills are rendered at --supersample times the output size and reduced
with a Lanczos filter, then saved as WebP q95. Frame times are measured at the
native profile size and recorded with the contention the caller declares: only
compare timings taken under the same contention.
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
SCENE = ROOT / "scenes/stormwall/main.loft"
BEATS = [
    ("beat1_clash", 0.4, "Beat 1  0.4 s  duel in the stream"),
    ("beat2_seam", 4.0, "Beat 2  4.0 s  the contact seam"),
    ("beat3_lightning", 6.2, "Beat 3  6.2 s  lightning over the wall"),
    ("beat5_breach", 9.4, "Beat 5  9.4 s  the breach"),
]
# Schedule order, as `loft check` prints it.
PASSES = [
    "crowd_clear", "crowd_intent", "crowd_resolve", "crowd_cull_bin", "crowd_debris", "storm_world",
    "crowd_chunks", "crowd_near", "crowd_far", "storm_atmos", "crowd_glow", "crowd_sparks", "storm_lens",
    "bloom_down_2", "bloom_down_4", "bloom_down_8", "bloom_down_16", "bloom_up_8", "bloom_up_4",
    "bloom_up_2", "bloom_present",
]


def size_of(text: str) -> tuple[int, int]:
    w, h = text.lower().split("x")
    return int(w), int(h)


class Server:
    """One `loft-tools serve` process and its HTTP endpoint."""

    def __init__(self, tools: Path, port: int, warm: tuple[int, int], work: Path, ready_s: float):
        self.url = f"http://127.0.0.1:{port}"
        self.proc = subprocess.Popen(
            [str(tools), "serve", str(SCENE), "--port", str(port), "--size", f"{warm[0]}x{warm[1]}",
             "--out-dir", str(work), "--idle-timeout", "120"],
            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        deadline = time.monotonic() + ready_s
        self.ready = None
        while time.monotonic() < deadline:
            assert self.proc.stdout and self.proc.stderr
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError(f"loft-tools serve exited: {self.proc.stderr.read().strip()}")
            if line.lstrip().startswith("{") and json.loads(line).get("ready"):
                self.ready = json.loads(line)
                return
        self.close()
        raise RuntimeError(f"loft-tools serve was not ready in {ready_s:.0f} s")

    def post(self, route: str, body: dict, timeout: float = 300.0) -> dict:
        request = urllib.request.Request(self.url + route, data=json.dumps(body).encode(),
                                         headers={"content-type": "application/json"})
        with urllib.request.urlopen(request, timeout=timeout) as reply:
            return json.loads(reply.read())

    def frame(self, t: float, size: tuple[int, int], out: str) -> dict:
        # `t` is the host clock and `sim_time` the shot clock. Send both on every call.
        reply = self.post("/render", {"out": out, "size": f"{size[0]}x{size[1]}", "t": t, "live": {"sim_time": t}})
        if reply.get("status") != "ok":
            raise RuntimeError(f"render at {t} s failed: {reply}")
        return reply

    def close(self) -> None:
        try:
            self.post("/quit", {}, timeout=5.0)
        except OSError:
            pass
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()


def percentile(values: list[float], q: float) -> float:
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, round(q * (len(ordered) - 1)))]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=ROOT / "out/siege_battle/m1_fable/renders")
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--port", type=int, default=7791)
    ap.add_argument("--size", default="1280x720", help="size of each saved still")
    ap.add_argument("--supersample", type=int, default=2, help="render stills at this multiple and reduce")
    ap.add_argument("--profile-size", default="1280x720", help="native size for gpu_ms")
    ap.add_argument("--profile-frames", type=int, default=12, help="timed frames per beat after 2 warm-ups")
    ap.add_argument("--contention", default="undeclared",
                    help="how the GPU was held, e.g. exclusive, gpu-burst beside training")
    ap.add_argument("--ready-seconds", type=float, default=170.0)
    args = ap.parse_args()

    still, profile_size = size_of(args.size), size_of(args.profile_size)
    big = (still[0] * args.supersample, still[1] * args.supersample)
    args.out.mkdir(parents=True, exist_ok=True)
    report = {"scene": str(SCENE.relative_to(ROOT)), "contention": args.contention, "still_size": list(still),
              "supersample": args.supersample, "beats": {}, "profile": {"size": list(profile_size), "beats": {}}}

    with tempfile.TemporaryDirectory(prefix="stormwall_") as tmp:
        work = Path(tmp)
        server = Server(args.tools, args.port, profile_size, work, args.ready_seconds)
        report["compile_ms"] = (server.ready or {}).get("compile_ms")
        try:
            # Timings first, while nothing but the warm size is loaded.
            for name, t, _ in BEATS:
                gpu, passes = [], []
                for i in range(args.profile_frames + 2):
                    metrics = server.frame(t, profile_size, f"profile_{name}.png")["metrics"]
                    if i >= 2 and metrics.get("gpu_ms") is not None:
                        gpu.append(metrics["gpu_ms"])
                        passes.append(metrics.get("pass_ms") or [])
                entry = {"t": t, "frames": len(gpu)}
                if gpu:
                    entry["gpu_ms"] = {"p50": percentile(gpu, 0.5), "p95": percentile(gpu, 0.95),
                                       "min": min(gpu), "max": max(gpu)}
                    width = min((len(p) for p in passes), default=0)
                    medians = [round(statistics.median(p[i] for p in passes), 3) for i in range(width)]
                    entry["pass_ms_median"] = (dict(zip(PASSES, medians)) if width == len(PASSES) else medians)
                report["profile"]["beats"][name] = entry
                print(f"{name}: gpu_ms {entry.get('gpu_ms')}", flush=True)

            tiles = []
            for name, t, label in BEATS:
                reply = server.frame(t, big, f"{name}.png")
                image = Image.open(reply["artifacts"][0]).convert("RGB").resize(still, Image.LANCZOS)
                path = args.out / f"stormwall_{name}_t{t:.1f}.webp"
                image.save(path, "WEBP", quality=95, method=6)
                metrics = reply["metrics"]
                report["beats"][name] = {"t": t, "file": path.name, "label": label,
                                         **{k: metrics.get(k) for k in ("p50_luma", "p95_luma", "blown_white_pct", "crushed_black_pct", "warnings")}}
                print(f"{path.name}: p50 {metrics.get('p50_luma')} p95 {metrics.get('p95_luma')} "
                      f"blown {metrics.get('blown_white_pct')}% crushed {metrics.get('crushed_black_pct')}%", flush=True)
                tiles.append((image, label))
        finally:
            server.close()

    sheet = Image.new("RGB", (still[0] * 2, still[1] * 2))
    for i, (image, label) in enumerate(tiles):
        corner = ((i % 2) * still[0], (i // 2) * still[1])
        sheet.paste(image, corner)
        draw = ImageDraw.Draw(sheet)
        draw.rectangle([corner[0] + 12, corner[1] + 12, corner[0] + 24 + 7 * len(label), corner[1] + 34], fill=(0, 0, 0))
        draw.text((corner[0] + 18, corner[1] + 17), label, fill=(235, 235, 235))
    sheet.save(args.out / "stormwall_m1_4beat.webp", "WEBP", quality=95, method=6)
    (args.out / "gpu_ms_profile.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"wrote {args.out / 'stormwall_m1_4beat.webp'} and gpu_ms_profile.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
