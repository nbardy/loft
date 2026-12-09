#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""Render the unit sheet (scenes/stormwall_units/main.loft) and score the twin's predictions.

Run from the checkout root, in the GPU slot:

    agent-build --gpu-burst --max-minutes 3 "unit sheet" \
        uv run scenes/stormwall_units/render_units.py --out OUT_DIR

One `loft-tools serve` instance at twice the sheet size renders four frames:
the sheet twice (the scene is stateless: the impostor atlas bakes in the first
frame's compute passes, before its draws, so frame 1 must equal frame 2), the
sheet without contact shadows, and the empty stage. The difference of the last
two is each figure's mask. For every soldier the script compares the mask's box
and mean display luminance with silhouette_twin.predict_slot, which was written
to metrics.json before any render.

Writes units_sheet.webp (1920x1080, reduced from 3840x2160, WebP q95),
units_far_row_x4.webp (the impostor row from the 2x frame, x2 nearest), and
units_gpu.json (gpu_ms with the declared contention, and every score).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import silhouette_twin as twin  # noqa: E402

SCENE = HERE / "main.loft"
ROW_LABELS = ("24 primitives", "14 primitives", "impostor")


class Server:
    """One `loft-tools serve` process and its HTTP endpoint."""

    def __init__(self, tools: Path, port: int, size: tuple[int, int], work: Path, ready_s: float):
        self.url = f"http://127.0.0.1:{port}"
        self.proc = subprocess.Popen(
            [str(tools), "serve", str(SCENE), "--port", str(port), "--size", f"{size[0]}x{size[1]}",
             "--out-dir", str(work), "--idle-timeout", "120"],
            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.ready: dict = {}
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

    def post(self, route: str, body: dict, timeout: float = 300.0) -> dict:
        request = urllib.request.Request(self.url + route, data=json.dumps(body).encode(),
                                         headers={"content-type": "application/json"})
        with urllib.request.urlopen(request, timeout=timeout) as reply:
            return json.loads(reply.read())

    def frame(self, size: tuple[int, int], out: str, sim_time: float, shadows: float) -> tuple[np.ndarray, dict]:
        # Live parameters persist between requests: send both every time.
        reply = self.post("/render", {"out": out, "size": f"{size[0]}x{size[1]}", "t": 0.0,
                                      "live": {"sim_time": sim_time, "shadows": shadows}})
        if reply.get("status") != "ok":
            raise RuntimeError(f"render {out} failed: {reply}")
        image = np.asarray(Image.open(reply["artifacts"][0]).convert("RGB"))
        return image, reply.get("metrics", {})

    def close(self) -> None:
        try:
            self.post("/quit", {}, timeout=5.0)
        except OSError:
            pass
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()


def score(sheet: np.ndarray, plate: np.ndarray, scale: float, predictions: list[dict]) -> list[dict]:
    """Box and mean display luminance of each figure: pixels that differ from the empty stage."""
    diff = np.abs(sheet.astype(np.int16) - plate.astype(np.int16)).max(axis=2)
    mask = diff > 6
    linear = twin.luma(twin.srgb_decode(sheet.astype(np.float64) / 255.0))
    out = []
    for p in predictions:
        col = p["id"] % twin.STUDIO_COLUMNS
        x0 = int(col * sheet.shape[1] / twin.STUDIO_COLUMNS)
        x1 = int((col + 1) * sheet.shape[1] / twin.STUDIO_COLUMNS)
        box = np.array(p["box_px"]) * scale
        h = box[3] - box[1]
        y0 = int(max(0, box[1] - 0.25 * h - 6))
        y1 = int(min(sheet.shape[0], box[3] + 0.15 * h + 6))
        region = mask[y0:y1, x0:x1]
        ys, xs = np.nonzero(region)
        entry = {"id": p["id"], "archetype": p["archetype"], "tier": p["tier"], "predicted_box_px": p["box_px"],
                 "predicted_display_luma": p["display_luma"]}
        if len(xs) == 0:
            entry["measured_box_px"] = None
        else:
            measured = np.array([xs.min() + x0, ys.min() + y0, xs.max() + 1 + x0, ys.max() + 1 + y0]) / scale
            entry["measured_box_px"] = [round(float(v), 1) for v in measured]
            entry["box_error_px"] = [round(float(m - q), 1) for m, q in zip(measured, p["box_px"])]
            lum = float(linear[y0:y1, x0:x1][region].mean())
            entry["measured_display_luma"] = round(lum, 4)
            entry["luma_ratio_measured_over_predicted"] = round(lum / max(p["display_luma"], 1e-6), 3)
        out.append(entry)
    return out


def labelled(image: Image.Image, predictions: list[dict]) -> Image.Image:
    sheet = image.copy()
    draw = ImageDraw.Draw(sheet)
    w, h = sheet.size
    for col in range(twin.STUDIO_COLUMNS):
        name = twin.KIND_NAMES[twin.ARCHETYPES[col]]
        x = int((col + 0.5) * w / twin.STUDIO_COLUMNS)
        draw.text((x - 3 * len(name), h - 40), name, fill=(235, 235, 235))
    for row, label in enumerate(ROW_LABELS):
        p = predictions[row * twin.STUDIO_COLUMNS]
        y = int(0.5 * (p["box_px"][1] + p["box_px"][3]) * h / 1080)
        draw.text((8, y), label, fill=(235, 235, 235))
    return sheet


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--tools", type=Path, default=ROOT / "target/lab/loft-tools")
    ap.add_argument("--port", type=int, default=7795)
    ap.add_argument("--contention", default="undeclared", help="how the GPU was held, e.g. gpu-burst beside training")
    ap.add_argument("--ready-seconds", type=float, default=170.0)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    final = (1920, 1080)
    big = (3840, 2160)
    predictions = [twin.predict_slot(i) for i in range(3 * twin.STUDIO_COLUMNS)]
    report: dict = {"scene": str(SCENE.relative_to(ROOT)), "size": list(big), "contention": args.contention}

    with tempfile.TemporaryDirectory(prefix="units_") as tmp:
        server = Server(args.tools, args.port, big, Path(tmp), args.ready_seconds)
        report["compile_ms"] = server.ready.get("compile_ms")
        try:
            first, m1 = server.frame(big, "sheet_1.png", 0.0, 1.0)
            second, m2 = server.frame(big, "sheet_2.png", 0.0, 1.0)
            bare, m3 = server.frame(big, "bare.png", 0.0, 0.0)
            plate, m4 = server.frame(big, "plate.png", 1000.0, 0.0)
        finally:
            server.close()

    report["gpu_ms"] = {"first_frame_with_bake": m1.get("gpu_ms"), "second_frame": m2.get("gpu_ms"),
                        "no_shadows": m3.get("gpu_ms"), "empty_stage": m4.get("gpu_ms")}
    report["pass_ms_second_frame"] = m2.get("pass_ms")
    report["stateless"] = {"frame1_sha1": hashlib.sha1(first.tobytes()).hexdigest(),
                           "frame2_sha1": hashlib.sha1(second.tobytes()).hexdigest(),
                           "max_abs_diff": int(np.abs(first.astype(np.int16) - second.astype(np.int16)).max())}
    report["display_metrics"] = {k: m2.get(k) for k in ("p50_luma", "p95_luma", "blown_white_pct", "crushed_black_pct", "warnings")}
    report["slots"] = score(bare, plate, big[1] / 1080.0, predictions)
    floor = twin.luma(twin.srgb_decode(plate[int(0.9 * big[1]), big[0] // 2].astype(np.float64) / 255.0))
    report["floor_display_luma"] = {"measured": round(float(floor), 4), "predicted": twin.floor_display_luma()}

    sheet = Image.fromarray(first).resize(final, Image.LANCZOS)
    labelled(sheet, predictions).save(args.out / "units_sheet.webp", "WEBP", quality=95, method=6)
    far = [p["box_px"] for p in predictions[2 * twin.STUDIO_COLUMNS:]]
    top = int(min(b[1] for b in far) * 2 - 30)
    bottom = int(max(b[3] for b in far) * 2 + 20)
    crop = Image.fromarray(first[top:bottom])
    crop.resize((crop.width * 2, crop.height * 2), Image.NEAREST).save(args.out / "units_far_row_x4.webp", "WEBP", quality=95, method=6)
    (args.out / "units_gpu.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"stateless: {report['stateless']}")
    print(f"gpu_ms: {report['gpu_ms']} ({args.contention})")
    for s in report["slots"]:
        print(f"{s['id']:2d} {s['archetype']:20s} tier {s['tier']} box err {s.get('box_error_px')} "
              f"luma {s.get('measured_display_luma')} vs {s['predicted_display_luma']}")
    print(f"wrote {args.out / 'units_sheet.webp'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
