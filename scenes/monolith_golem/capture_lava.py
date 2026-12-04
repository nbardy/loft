#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Capture the 2.5× molten-eye progression and lossless transport diagnostics."""

import argparse
import json
import os
from pathlib import Path
import subprocess

from PIL import Image, ImageDraw, ImageFont

from render_monolith import QUARTER, ROOT, SCENE, VIEWS, image, peak_histogram, save_webp

PROGRESS = (0.0, 0.25, 0.5, 0.75, 1.0)
CROP = VIEWS[-1]["crop"]


def capture_graph(out, size, samples, preview):
    steps = []

    def render(name, progress, *, hdr=0, lava=0, time=QUARTER):
        steps.append({
            "id": name, "tool": "render", "gate": True,
            "args": {
                "out": f"{name}.png", "size": f"{size}x{size}", "t": time,
                "live": {"lava_progress": progress, "material_preset": 6, "variant": 0,
                         "seed": 1, "polish": .85, "scar_density": .60,
                         "samples_per_pixel": samples, "audit_hdr": hdr, "audit_lava": lava},
            },
        })

    for i, progress in enumerate(PROGRESS):
        render(f"beauty_{i}", progress)
        if not preview:
            render(f"hdr_{i}", progress, hdr=1)
        render(f"transport_{i}", progress, lava=1)
    if not preview:
        # An orbit later gives the same camera with a different convection phase.
        render("eye_rephase", PROGRESS[0], lava=1, time=QUARTER + 8)
        render("seam_reflection", PROGRESS[-1], lava=2)

    graph = out / "capture.json"
    graph.write_text(json.dumps({"scene": str(SCENE / "main.loft"),
                                 "out_dir": str(out), "steps": steps}, indent=2) + "\n")
    subprocess.run([ROOT / "target/lab/loft-tools", "run", graph], cwd=ROOT, check=True)
    return json.loads((out / "report.json").read_text())


def crop(picture):
    # Measure finite pixels on the full native frame. The display-only crop
    # maps the canonical UVs to integer edges at the study's multiples of 250.
    return picture.crop(tuple(round(uv * picture.width) for uv in CROP))


def write_sheet(panels, path):
    width, height = panels[0].size
    gap, header, footer = 8, 64, 38
    sheet = Image.new("RGB", (width * len(panels) + gap * (len(panels) + 1),
                              header + height + footer), (15, 18, 22))
    draw = ImageDraw.Draw(sheet)
    draw.text((gap + 8, 11), "MOLTEN EYES", font=ImageFont.load_default(size=26), fill="#f6ebda")
    draw.text((gap + 9, 41), "MONOLITH GOLEM   /   2.5x FACE STUDY", font=ImageFont.load_default(size=13),
              fill="#aab1b8")
    for i, panel in enumerate(panels):
        x = gap + i * (width + gap)
        sheet.paste(panel, (x, header))
        draw.text((x + 8, header + height + 10), f"LAVA PROGRESS  {PROGRESS[i]:.2f}",
                  font=ImageFont.load_default(size=14), fill="#ddd6cc")
    save_webp(sheet, path)


def invalid_pixels(audit):
    return sum(peak_histogram(audit)[1:])


def measure(aov):
    # Ignore two sRGB codes near zero. This is support on the display grid,
    # while the bloom-free blue channel comes only from sampled GGX paths.
    red, green, blue = (channel.tobytes() for channel in aov.split())
    return {
        "primary_seam_pixels": sum(r > 2 for r in red),
        "primary_eye_pixels": sum(g > 2 for g in green),
        "reflected_lava_pixels_on_nonemitting_head": sum(
            b > 2 and r <= 2 and g <= 2 for r, g, b in zip(red, green, blue, strict=True)),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args()
    if not os.environ.get("LOFT_GPU_HOLDER"):
        parser.error("run the capture through agent-build with a GPU allocation")
    out = args.output.resolve()
    raw = out / "evidence"
    raw.mkdir(parents=True, exist_ok=True)
    # Render the canonical crop at its actual pixel density.
    size, samples = (500, 12) if args.preview else (1250, 32)
    report = capture_graph(raw, size, samples, args.preview)
    panels = [crop(image(raw / f"beauty_{i}.png")) for i in range(len(PROGRESS))]
    aovs = [crop(image(raw / f"transport_{i}.png")) for i in range(len(PROGRESS))]
    write_sheet(panels, out / "lava_seam_growth_5step.webp")
    frames = []
    capture_times = {step["id"]: step["metrics"]["gpu_ms"] for step in report["steps"]}
    for i, progress in enumerate(PROGRESS):
        frames.append({
            "lava_progress": progress,
            "nonfinite_hdr_pixels": None if args.preview else invalid_pixels(image(raw / f"hdr_{i}.png")),
            "beauty_gpu_ms": capture_times[f"beauty_{i}"],
            **measure(aovs[i]),
        })
    metrics = {
        "mode": "multi_bounce_hdr", "camera_time_s": QUARTER, "crop_uv": CROP, "zoom": 2.5,
        "native_size": [size, size], "tile_size": list(panels[0].size),
        "samples_per_pixel": samples, "max_continuation_bounces": 2,
        "gpu_p95_ms": max(frame["beauty_gpu_ms"] for frame in frames),  # Nearest rank of five.
        "frames": frames, "capture_report": "evidence/report.json",
        "source_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
    }
    if not args.preview:
        later = crop(image(raw / "eye_rephase.png"))
        initial_eye = aovs[0].getchannel("G").tobytes()
        later_eye = later.getchannel("G").tobytes()
        metrics["eye_convection_after_one_camera_orbit"] = {
            "seconds": 8,
            "changed_eye_pixels": sum(g > 2 and abs(g - other_g) > 2
                                      for g, other_g in zip(initial_eye, later_eye, strict=True)),
        }
        reflected_seams = crop(image(raw / "seam_reflection.png"))
        metrics["reflected_seam_pixels_on_nonemitting_head_at_peak"] = measure(reflected_seams)[
            "reflected_lava_pixels_on_nonemitting_head"
        ]
        metrics["nonfinite_hdr_pixels"] = sum(frame["nonfinite_hdr_pixels"] for frame in frames)

    (out / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    print(json.dumps(metrics, indent=2), flush=True)
    seam_pixels = [frame["primary_seam_pixels"] for frame in frames]
    if report.get("gate_failed") or (not args.preview and (
        metrics["nonfinite_hdr_pixels"]
        or not metrics["reflected_seam_pixels_on_nonemitting_head_at_peak"]
        or not metrics["eye_convection_after_one_camera_orbit"]["changed_eye_pixels"]
        or seam_pixels[0]
        or any(a >= b for a, b in zip(seam_pixels[:-1], seam_pixels[1:], strict=True))
        or any(frame["reflected_lava_pixels_on_nonemitting_head"] == 0 for frame in frames)
    )):
        raise SystemExit("Lava transport or HDR audit failed")


if __name__ == "__main__":
    main()
