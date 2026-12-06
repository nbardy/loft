#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the silverback in one managed GPU batch per group."""
import argparse
import json
import os
from pathlib import Path
import subprocess

from capture_grounded import HERE, NAMES, POSES, POSE_KEYS, server


def capture(folder, group):
    folder.mkdir(parents=True, exist_ok=True)
    common = dict(seed=1, variant=2, carve_volume=1, clay=0, volume_channel=0,
                  audit_hdr=0, audit_lava=0, samples_per_pixel=4)
    shots = []
    if group == "clay":
        for name, t, pose in [("front", 0, 0), ("quarter", .75, 0), ("profile", 2, 0), ("gape", .75, 3)]:
            shots.append((name, t, pose, 384, dict(clay=1, samples_per_pixel=8)))
    elif group == "material":
        shots = [("rest", .28, 0, 384, dict(samples_per_pixel=12)),
                 ("peak", .28, 3, 384, dict(samples_per_pixel=12)),
                 ("facies", .28, 0, 384, dict(volume_channel=6))]
    elif group == "angles":
        shots = [("quarter", .79, 0, 640, dict(samples_per_pixel=24)),
                 ("profile", 1.80, 0, 480, dict(samples_per_pixel=24))]
    else:
        i = int(group)
        shots = [(f"beauty_{i}", .28, i, 640, dict(samples_per_pixel=24)),
                 (f"source_{i}", .28, i, 640, dict(audit_lava=4)),
                 (f"hdr_{i}", .28, i, 640, dict(samples_per_pixel=24, audit_hdr=1))]
        if i == 0:
            shots.append(("facies", .28, i, 640, dict(volume_channel=6)))
        if i == 3:
            shots.append(("recession", .28, i, 640, dict(volume_channel=7)))
    records = {}
    with server(HERE/"flared_king.loft", folder) as post:
        for name, t, pose, size, overrides in shots:
            live = common | dict(zip(POSE_KEYS, POSES[pose], strict=True)) | overrides
            request = dict(out=name+".png", size=f"{size}x{size}", t=t, live=live)
            print(name, request, flush=True)
            for attempt in range(3):
                try:
                    m = post("render", request)["metrics"]
                    break
                except RuntimeError as exc:
                    if "unusable required timestamps" not in str(exc) or attempt == 2:
                        raise
            if any("live param" in w for w in m.get("warnings", [])):
                raise ValueError(m["warnings"])
            records[name] = dict(request=request, gpu_ms=m["gpu_ms"], warnings=m.get("warnings", []))
    (folder/f"{group}.json").write_text(json.dumps(dict(
        revision=subprocess.check_output(["git","rev-parse","HEAD"], text=True, cwd=HERE).strip(),
        gpu_holder=os.environ["LOFT_GPU_HOLDER"], frames=records), indent=2)+"\n")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("folder", type=Path)
    ap.add_argument("group", choices=["clay","material","angles",*map(str,range(5))])
    args = ap.parse_args()
    capture(args.folder.resolve(), args.group)
