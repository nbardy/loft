#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Capture the Vis64 acting study with its frame numbers and pre-film HDR audit."""

import argparse
from hashlib import sha256
import json
from math import ceil
from pathlib import Path
from time import sleep
import subprocess
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw, ImageFont
from render_monolith import ROOT, SCENE, image, save_webp, studio

FPS = 24
FRAMES = 8 * FPS
SIZE = (768, 512)
STORY = (
    (58, "Left fist plants"),
    (67, "Gaze leads the pivot"),
    (78, "Shoulders catch up"),
    (86, "Locks eyes with camera"),
    (91, "Draws breath"),
    (99, "Jaw drops into roar"),
    (115, "Roar holds"),
    (131, "Fists cock"),
    (136, "Left fist lands"),
    (145, "Right fist lands"),
    (153, "Left fist lands again"),
    (189, "Open challenge"),
)
DETAILS = (
    (136, 0.52, "First contact · three-quarter"),
    (99, 0.65, "Roar · three-quarter"),
    (99, 1.57, "Roar · profile"),
    (189, -0.50, "Stance · three-quarter"),
)
SCENE_PATH = SCENE / "fast_motion_preview.loft"


def capture(post, n, name, *, gpu_share, audit=0, clay=0, yaw=0.0):
    request = {
        "t": n / FPS, "size": f"{SIZE[0]}x{SIZE[1]}", "out": name,
        "live": {"audit_hdr": audit, "clay": clay},
    }
    if yaw:
        request["set"] = {"view_yaw": yaw}
    result = post("render", request)
    if gpu_share < 50:
        # Pace the request stream when other jobs already reserve most of the device.
        elapsed = result["elapsed_ms"]
        gpu_ms = result["metrics"].get("gpu_ms")
        sleep(max(0, (100 * (gpu_ms if gpu_ms is not None else elapsed) / gpu_share - elapsed) / 1000))
    return result


def reframe(source, n):
    # Tighten after gaze lock, then make room for the sweep. Keep the dais contact
    # visible through the pivot and retain headroom above the shoulders.
    def ease(start, end):
        u = min(1.0, max(0.0, (n - start) / (end - start)))
        return u * u * (3.0 - 2.0 * u)

    push = ease(70, 94) * (1.0 - ease(151, 171))
    width, height = source.size
    w, h = width * (1.0 - 0.12 * push), height * (1.0 - 0.12 * push)
    x, y = width / 2, height * (0.50 - 0.042 * push)
    return source.resize(SIZE, Image.Resampling.LANCZOS, box=(x-w/2, y-h/2, x+w/2, y+h/2))


def sheet(path, panels, title, cols):
    tile_w, tile_h = 384, 256
    edge, gutter, header, caption = 18, 12, 55, 39
    rows = ceil(len(panels) / cols)
    w = 2 * edge + cols * tile_w + (cols - 1) * gutter
    h = header + rows * (tile_h + caption) + (rows - 1) * gutter + edge
    plate = Image.new("RGB", (w, h), (17, 23, 29))
    draw = ImageDraw.Draw(plate)
    font = ImageFont.load_default(size=17)
    clock = ImageFont.load_default(size=14)
    draw.text((edge, 15), title, fill=(234, 235, 225), font=ImageFont.load_default(size=24))
    for i, (n, label, still) in enumerate(panels):
        x = edge + i % cols * (tile_w + gutter)
        y = header + i // cols * (tile_h + caption + gutter)
        plate.paste(still.resize((tile_w, tile_h), Image.Resampling.LANCZOS), (x, y))
        y += tile_h
        draw.rectangle((x, y, x + tile_w - 1, y + caption - 1), fill=(27, 34, 41))
        draw.text((x + 10, y + 9), label, fill=(239, 233, 220), font=font)
        draw.text((x + tile_w - 10, y + 11), f"{n / FPS:04.2f} s", anchor="ra", fill=(218, 169, 114), font=clock)
    save_webp(plate, path)


def review(output, temporary, gpu_share):
    with studio(ROOT / "target/lab/loft-tools", temporary, 10, scene=SCENE_PATH, gpu=("--gpu-util", str(gpu_share), "--cpu-cores", "2")) as post:
        for n, _ in STORY:
            capture(post, n, f"c{n:03d}.png", gpu_share=gpu_share, clay=1)
        for i, (n, yaw, _) in enumerate(DETAILS):
            capture(post, n, f"d{i}.png", gpu_share=gpu_share, clay=1, yaw=yaw)
    sheet(output / "acting_clay_12f.webp", [
        (n, label, reframe(image(temporary / f"c{n:03d}.png"), n)) for n, label in STORY
    ], "Monolith golem  /  motion in clay", 4)
    sheet(output / "acting_clay_views.webp", [
        (n, label, image(temporary / f"d{i}.png")) for i, (n, _, label) in enumerate(DETAILS)
    ], "Monolith golem  /  form and clearance", 2)


def percentile95(values):
    ordered = sorted(values)
    return ordered[ceil(len(ordered) * 0.95) - 1] if ordered else None


def final(output, temporary, gpu_share):
    metrics = []
    bad_pixels = 0
    with studio(ROOT / "target/lab/loft-tools", temporary, 10, scene=SCENE_PATH, gpu=("--gpu-util", str(gpu_share), "--cpu-cores", "2")) as post:
        for n in range(FRAMES):
            result = capture(post, n, f"f{n:03d}.png", gpu_share=gpu_share)
            stats = result["metrics"]
            metrics.append({"frame": n, "elapsed_ms": result["elapsed_ms"], **stats})
            capture(post, n, "audit.png", gpu_share=gpu_share, audit=1)
            # The pre-film audit is all black unless the shader writes magenta.
            bad_pixels += SIZE[0] * SIZE[1] - image(temporary / "audit.png").histogram()[0]
            if n % FPS == 0:
                print(f"Captured frame {n}/{FRAMES - 1}", flush=True)
        startup = post.ready["compile_ms"]

    if bad_pixels:
        raise RuntimeError(f"Pre-film audit found {bad_pixels} non-finite pixels")

    panels = []
    strip = []
    strip_frames = {0, 58, 78, 99, 136, 145, 163, 191}
    image_hashes = set()
    labels = dict(STORY)
    for n in range(FRAMES):
        path = temporary / f"f{n:03d}.png"
        still = reframe(image(path), n)
        image_hashes.add(sha256(still.tobytes()).hexdigest())
        still.save(path)
        if n in labels:
            panels.append((n, labels[n], still))
        if n in strip_frames:
            strip.append((n, labels.get(n, f"Frame {n:03d}"), still))
    sheet(output / "acting_filmstrip_8f.webp", strip, "Obsidian Monolith  /  clip inspection", 4)
    sheet(output / "acting_storyboard_12f.webp", panels, "Obsidian Monolith  /  turn, roar, chest beat, challenge", 4)

    clip = output / "acting_preview.mp4"
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-framerate", str(FPS), "-i", str(temporary / "f%03d.png"),
        "-c:v", "libsvtav1", "-preset", "10", "-crf", "42", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart", str(clip),
    ], check=True)
    probe = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-count_frames", "-show_streams", "-of", "json", str(clip),
    ]))["streams"][0]
    if (probe["codec_name"], probe["r_frame_rate"], int(probe["nb_read_frames"])) != ("av1", "24/1", FRAMES):
        raise RuntimeError(f"Unexpected video stream {probe}")

    hardware = json.loads(subprocess.check_output(["system_profiler", "SPDisplaysDataType", "-json"]))
    adapter = hardware["SPDisplaysDataType"][0]["_name"]
    gpu = [entry["gpu_ms"] for entry in metrics if entry.get("gpu_ms") is not None]
    (output.parent / "metrics.json").write_text(json.dumps({
        "scene": str(SCENE_PATH.relative_to(ROOT)),
        "schedule": "fast_motion_preview",
        "adapter": f"{adapter} (Metal)",
        "gpu_contention": f"cooperative {gpu_share}% allocation; not an exclusive benchmark",
        "render_size": list(SIZE),
        "clip": {k: probe[k] for k in ("codec_name", "r_frame_rate", "nb_read_frames", "duration", "width", "height")},
        "startup_ms": startup,
        "gpu_ms_p95": percentile95(gpu),
        "render_request_ms_p95": percentile95([entry["elapsed_ms"] for entry in metrics]),
        "gpu_timing_samples": len(gpu),
        "audit_frames": FRAMES,
        "non_finite_hdr_pixels": bad_pixels,
        "unique_reframed_frames": len(image_hashes),
        "storyboard_frames": [n for n, _ in STORY],
        "chest_impact_frames": [136, 145, 153],
        "frames": metrics,
    }, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--review", action="store_true", help="Render the clay motion and multi-view sheets")
    parser.add_argument("--gpu-util", type=int, choices=range(1, 101), default=50, metavar="PERCENT")
    args = parser.parse_args()
    output = args.archive.resolve() / "renders"
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="monolith-acting-") as staging:
        (review if args.review else final)(output, Path(staging), args.gpu_util)


if __name__ == "__main__":
    main()
