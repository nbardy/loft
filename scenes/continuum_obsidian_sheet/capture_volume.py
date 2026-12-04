# /// script
# dependencies = ["pillow"]
# ///
"""Lossless camera-matched captures and pre-display masks, under agent-build."""
import argparse
import json
from pathlib import Path
import subprocess

from PIL import Image
from study_capture import render, server

ROOT = Path(__file__).resolve().parents[2]
HERO = ROOT / "scenes/monolith_golem"
STUDIO = Path(__file__).resolve().parent


def capture(out, group):
    out.mkdir(parents=True, exist_ok=True)
    hero = group.startswith("hero")
    preview = group.endswith("preview")
    report = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
              "allocation": subprocess.check_output(["agent-build", "--status"], text=True), "frames": {}}
    with server((HERO if hero else STUDIO) / "main.loft", out) as post:
        if hero:
            post("table", json.loads((HERO / "strokes.json").read_text()))
        live = dict(seed=1, variant=2, polish=.85, scar_density=.60, carve_volume=1)
        if hero:
            live.update(material_preset=6, obsidian_variant=0, samples_per_pixel=16 if preview else 32,
                        brow_proj=.015, jaw_drop=0, audit_lava=0, lava_progress=0)
            size = "640x640" if preview else "1400x1400"
            shots = [("hero", 0), ("hero_depth", 1)]
        else:
            live.update(specimen=1, rig=0, channel=0, anchored=0, window_mm=480)
            size = "720x450"
            shots = [("specimens", 0), ("depth", 1), ("boundary", 3)]
            if not preview:
                shots += [("normal", 2), ("visibility", 4), ("coverage", 5), ("albedo", 6),
                          ("roughness", 7), ("outline_loss", 8), ("self_shadow", 9), ("rake", 0), ("depth_2x", 1)]
                shots += [(f"scale_{w}", 0) for w in (12, 96, 480, 1800, 10000)]
                shots += [(f"zoom_{w}", 0) for w in (1800, 480, 96, 24, 6)]
                shots += [(f"seed_{seed}", 0) for seed in (2, 3)]
        for name, channel in shots:
            knobs = dict(live, volume_channel=channel, audit_hdr=0)
            if name=="rake":
                knobs["rig"] = 1
            if name.startswith(("scale_", "zoom_", "seed_")):
                kind, value = name.split("_")
                knobs.update(specimen=0, anchored=int(kind=="zoom"))
                knobs["seed" if kind=="seed" else "window_mm"] = int(value)
            # Sixteen visibility samples on the two-times depth control
            # cover the same area as four samples on the delivery camera.
            shot_size = "1440x900" if name=="depth_2x" else size
            print(f"Rendering {name} at {shot_size}", flush=True)
            record = render(post, name, shot_size, knobs)
            if not preview:
                record["audit"] = render(post, name+"_hdr", shot_size, dict(knobs, audit_hdr=1))
                with Image.open(out / (name+"_hdr.png")) as im:
                    counts = im.convert("RGB").getcolors(2)
                    if not counts or any(c not in ((0,0,0),(255,0,255)) for _,c in counts):
                        raise ValueError(f"Malformed HDR mask for {name}")
                    record["nonfinite"] = sum(n for n,c in counts if c==(255,0,255))
                    record["pixels"] = im.width*im.height
                    if record["nonfinite"]:
                        raise ValueError(f"Invalid HDR in {name}")
            report["frames"][name] = record
            (out / (group+".json")).write_text(json.dumps(report, indent=2)+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=("hero", "studio", "hero-preview", "studio-preview"))
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    capture(args.out.resolve(), args.group)
