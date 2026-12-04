#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture one allocation-sized batch at a time, keeping the source PNGs lossless."""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
STUDIO = HERE.parent / "continuum_obsidian_sheet"
sys.path.insert(0, str(STUDIO))
from study_capture import face_crop, render, server

STEPS = [(0, 0, 0, 0), (.55, .05, 1, .02), (.85, .45, .85, .62),
         (.95, 1, .65, 1), (.35, .15, .20, .12)]


def capture(out, group, post):
    preview = group.startswith("preview")
    studio = group.endswith("studio")
    index = None if studio or group == "controls" else int(group[-1])
    folder = out / ("preview" if preview else "evidence")
    folder.mkdir(parents=True, exist_ok=True)
    live = dict(seed=1, variant=2, volume_channel=0, carve_volume=1, audit_hdr=0)
    if studio:
        size = "640x400" if preview else "1120x700"
        shots = [("specimens", {})] if preview else [
            ("specimens", {}), ("outline", dict(volume_channel=8)), ("depth", dict(volume_channel=1)),
            ("roughness", dict(volume_channel=7))]
    else:
        size = "520x520" if preview else "1050x1050"
        live.update(samples_per_pixel=8 if preview else 24, audit_lava=0)
        def pose(params):
            return dict(zip(("rumble_signal", "roar_peak_signal", "look_up", "mouth_open"), params, strict=True))
        if group == "controls":
            # Keep skull, camera, and convection phase identical on the ablations.
            size = "700x700"
            shots = [(name, dict(pose((r, p, .6, .2)), audit_lava=a, samples_per_pixel=4))
                     for name, r, p, a in [
                         ("short", .55, 0, 4), ("long", .85, 0, 4),
                         ("quiet", .85, 0, 3), ("loud", .85, 1, 3), ("fullscope", .85, 1, 4)]]
        else:
            live.update(pose(STEPS[index]))
            shots = [(f"beauty_{index}", {})]
            if not preview:
                shots += [(f"emitter_{index}", dict(audit_lava=3, samples_per_pixel=4)),
                          (f"transport_{index}", dict(audit_lava=1, samples_per_pixel=4))]
    records = {}
    for name, changes in shots:
        knobs = dict(live, **changes)
        print(name, size, flush=True)
        records[name] = render(post, name, size, knobs)
        if not preview and (name.startswith("beauty") or name == "specimens"):
            records[name]["audit"] = render(post, name+"_hdr", size, dict(knobs, audit_hdr=1))
            pixels = np.asarray(Image.open(folder / (name+"_hdr.png")).convert("RGB"))
            bad = (pixels == (255, 0, 255)).all(axis=2)
            if not (bad | (pixels == 0).all(axis=2)).all() or bad.any():
                raise ValueError(f"Invalid HDR mask for {name}: {bad.sum()} nonfinite")
            records[name]["nonfinite_hdr_pixels"] = int(bad.sum())
    report = dict(source_commit=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=HERE,
                  text=True).strip(), allocation=os.environ["LOFT_GPU_HOLDER"], frames=records)
    (folder / (group+".json")).write_text(json.dumps(report, indent=2)+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("groups", nargs="+", choices=["studio", "controls", "preview-studio"] +
                        [p+str(i) for i in range(5) for p in ("step", "preview")])
    args = parser.parse_args()
    first = args.groups[0]
    studio = first.endswith("studio")
    preview = first.startswith("preview")
    if any((g.endswith("studio"), g.startswith("preview")) != (studio, preview) for g in args.groups):
        parser.error("Each batch shares one scene and one evidence directory")
    out = args.archive.resolve()
    folder = out / ("preview" if preview else "evidence")
    folder.mkdir(parents=True, exist_ok=True)
    # A warm set of poses shares the exact same compiled pipeline and donors.
    with server((STUDIO if studio else HERE) / "composite.loft", folder) as post:
        if not studio:
            post("table", json.loads((HERE / "strokes.json").read_text()))
        for group in args.groups:
            capture(out, group, post)
