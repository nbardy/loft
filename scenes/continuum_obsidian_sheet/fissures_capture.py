#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Capture the matched Monolith basalt fissure study with the stock studio rigs."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

from PIL import Image
from study_capture import Sheet, face_crop, render, server

ROOT = Path(__file__).resolve().parents[2]
BASELINE = "7d5cc9f4"
STROKES = Path("scenes/monolith_golem/strokes.json")
HERO = Path("scenes/monolith_golem/main.loft")
STUDIO = Path("scenes/continuum_obsidian_sheet/main.loft")
# The v1.2 voting plate cuts the right-hand specimen just past the chart midpoint.
BLOCK_CROP = (360, 68, 720, 428)
SCALE_WINDOWS = (12, 96, 480, 1800, 10000)
ZOOM_WINDOWS = (1800, 480, 96, 24, 6)


def read(path):
    with Image.open(path) as frame:
        return frame.convert("RGB")


def capture(source, out, group, variant, preview):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Run each capture batch through agent-build")
    out.mkdir(parents=True, exist_ok=True)
    frames = {}
    with server(source / (HERO if group == "hero" else STUDIO), out) as post:
        def shot(name, size, **live):
            print(name, flush=True)
            frame = render(post, name, size, dict(live, audit_hdr=0))
            if live.get("channel", 0) == 0 and not preview:
                # Read masks losslessly before WebP can move exact channel values.
                frame["audit"] = render(post, name + "_hdr", size, dict(live, audit_hdr=1))
                mask = read(out / f"{name}_hdr.png")
                counts = mask.getcolors(2)
                if not counts or any(c not in ((0, 0, 0), (255, 0, 255)) for _, c in counts):
                    raise RuntimeError(f"{name} returned an invalid pre-display HDR mask")
                frame["nonfinite_hdr_pixels"] = sum(n for n, c in counts if c == (255, 0, 255))
                frame["audited_pixels"] = mask.width * mask.height
                if frame["nonfinite_hdr_pixels"]:
                    raise RuntimeError(f"{name} has nonfinite HDR pixels")
            if live.get("channel") == 6:
                colors = read(out / f"{name}.png").getcolors(4)
                if colors is None:
                    raise RuntimeError(f"{name} returned extra colors in its boundary mask")
                counts = {c: n for n, c in colors}
                frame["boundary_pixels"] = {
                    label: counts.get(rgb, 0) for label, rgb in (
                        ("quenched", (255, 0, 0)), ("hackly", (0, 255, 0)), ("breccia", (0, 0, 255)))
                }
            frames[name] = frame

        base = dict(variant=variant, seed=1, polish=.85, scar_density=.60)
        if group == "hero":
            post("table", json.loads((source / STROKES).read_text()))
            shot("hero", "720x720" if preview else "1400x1400", **base, material_preset=6,
                 obsidian_variant=0, samples_per_pixel=16 if preview else 32, brow_proj=.015, jaw_drop=0)
        else:
            # The 560 mm specimen chart is shared with the archived v1.2 voting plate.
            studio = dict(base, window_mm=480, anchored=0)
            shot("specimens", "720x450", **studio, specimen=1, rig=0, channel=0)
            if variant == 3:
                shot("rake", "720x450", **studio, specimen=1, rig=1, channel=0)
                for channel, name in enumerate(("albedo", "normals", "roughness"), 1):
                    shot(name, "720x450", **studio, specimen=1, rig=0, channel=channel)
                shot("types", "720x450", **studio, specimen=1, rig=0, channel=6)
                for width in ZOOM_WINDOWS:
                    shot(f"zoom_{width}", "640x400", **dict(studio, anchored=1, window_mm=width),
                         specimen=0, rig=0, channel=0)
                if not preview:
                    for width in SCALE_WINDOWS:
                        shot(f"scale_{width}", "640x400", **dict(studio, window_mm=width),
                             specimen=0, rig=0, channel=0)
                    for seed in (2, 3):
                        shot(f"seed_{seed}", "640x400", **dict(studio, seed=seed),
                             specimen=0, rig=0, channel=0)
                shot("types_slab", "640x400", **dict(studio, anchored=1, window_mm=480),
                     specimen=0, rig=0, channel=6)
    revision = subprocess.check_output(["git", "rev-parse", "HEAD" if source == ROOT else BASELINE],
                                       cwd=ROOT, text=True).strip()
    report = dict(source_revision=revision, gpu_allocation_pct=int(os.environ["AGENT_BUILD_GPU_PCT"]),
                  gate_status=subprocess.check_output(["agent-build", "--status"], text=True),
                  mode="multi_bounce_hdr" if group == "hero" else "film_studio_specimen",
                  frames=frames)
    (out / f"{group}.json").write_text(json.dumps(report, indent=2) + "\n")


def compose(baseline, study, out):
    out.mkdir(parents=True, exist_ok=True)
    runs = [baseline, study]
    portraits = [read(run / "hero.png") for run in runs]
    labels = ["v1.2  /  Chiseled basalt–obsidian", "Study 01  /  Vesicular crust"]
    pair = Sheet(1218, 2400, "Basalt and obsidian fissures",
                 "Monolith Golem  /  Matched seed, framing, light and exposure")
    pair.heading("Hero  /  Multi-bounce HDR")
    pair.row(portraits, labels, 560)
    pair.heading("Face and shoulder  /  2.5×")
    pair.row([face_crop(image) for image in portraits], labels, 560)
    pair.heading("Beveled block  /  Film Studio")
    pair.row([read(run / "specimens.png").crop(BLOCK_CROP) for run in runs], labels, 560)
    pair.save(out / "basalt_fissures_sheet.webp")

    detail = Sheet(1600, 3200, "Basalt fissure details",
                   "The same material under a grazing key, in rest-space zooms and through PBR channels")
    detail.heading("Specimens  /  Grazing key and boundary types")
    detail.row([read(study / f"{name}.png") for name in ("rake", "types")],
               ["Grazing rake", "Red quenched  ·  Green hackly  ·  Blue breccia"], 425)
    detail.heading("Fracture boundaries  /  480 mm")
    detail.row([read(study / f"{name}.png") for name in ("zoom_480", "types_slab")],
               ["Glass and fractured crust", "Red quenched  ·  Green hackly  ·  Blue breccia"], 390)
    detail.heading("PBR channels  /  Film Studio")
    detail.row([read(study / f"{name}.png") for name in ("albedo", "normals", "roughness")],
               ["Albedo", "World normal", "Perceptual roughness"], 300)
    detail.heading("Anchored zoom  /  Tensile root")
    detail.row([read(study / f"zoom_{width}.png") for width in ZOOM_WINDOWS],
               [f"{width:,} mm" for width in ZOOM_WINDOWS], 180)
    detail.heading("Physical windows  /  Seed 1")
    detail.row([read(study / f"scale_{width}.png") for width in SCALE_WINDOWS],
               [f"{width:,} mm" for width in SCALE_WINDOWS], 180)
    detail.heading("Independent fracture histories  /  480 mm")
    detail.row([read(study / f"{name}.png") for name in ("scale_480", "seed_2", "seed_3")],
               ["Seed 1", "Seed 2", "Seed 3"], 300)
    detail.save(out / "basalt_fissures_detail.webp")

    report = {label: {group: json.loads((run / f"{group}.json").read_text())
                      for group in ("hero", "studio")}
              for label, run in zip(("v1_2", "study_01"), runs, strict=True)}
    audited = [frame for version in report.values() for group in version.values()
               for frame in group["frames"].values() if "audited_pixels" in frame]
    expected_frames = 5 + len(SCALE_WINDOWS) + len(ZOOM_WINDOWS) + 2
    if len(audited) != expected_frames:
        raise RuntimeError(f"Expected {expected_frames} native HDR audit masks, found {len(audited)}")
    bounds = report["study_01"]["studio"]["frames"]["types_slab"]["boundary_pixels"]
    if not all(bounds.values()):
        raise RuntimeError(f"Anchored cause plate must expose each boundary type: {bounds}")
    report.update(nonfinite_hdr_pixels=sum(frame["nonfinite_hdr_pixels"] for frame in audited),
                  audited_hdr_pixels=sum(frame["audited_pixels"] for frame in audited),
                  audited_hdr_frames=len(audited), metal_adapter="Apple M4",
                  pose_time_s=7.31, framed_rock_parts=66, face_crop_scale=2.5,
                  nominal_vesicle_diameter_mm=[[15, 27], [29, 45]],
                  nominal_vesicle_center_depth_mm=[1.2, 4.39],
                  face_crop_px=[409, 246, 969, 806], block_crop_px=BLOCK_CROP,
                  sheets={path.name: {"size": read(path).size,
                                      "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
                          for path in sorted(out.glob("basalt_fissures_*.webp"))})
    (out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    batch = commands.add_parser("capture")
    batch.add_argument("group", choices=("hero", "studio"))
    batch.add_argument("out", type=Path)
    batch.add_argument("--baseline-source", type=Path)
    batch.add_argument("--preview", action="store_true")
    sheet = commands.add_parser("compose")
    sheet.add_argument("baseline", type=Path)
    sheet.add_argument("study", type=Path)
    sheet.add_argument("out", type=Path)
    args = parser.parse_args()
    if args.command == "capture":
        source = args.baseline_source.resolve() if args.baseline_source else ROOT
        capture(source, args.out.resolve(), args.group, 2 if args.baseline_source else 3, args.preview)
    else:
        compose(args.baseline, args.study, args.out)


if __name__ == "__main__":
    main()
