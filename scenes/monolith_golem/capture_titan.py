#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the titan with a warm server inside one cooperative GPU batch."""
import argparse
import json
import os
import subprocess
from pathlib import Path

from capture_composite import HERE, server

# Pose lifts before the vocal attack, and the jaw follows the two eye valves.
POSES = [(0,0,0,0), (.55,0,.9,.08), (.78,.30,1,.48), (1,1,.63,1), (0,0,.15,.12)]
KEYS = ("rumble_signal","roar_peak_signal","look_up","mouth_open")

def capture(folder, group):
    folder.mkdir(exist_ok=True, parents=True)
    revision = subprocess.check_output(["git","rev-parse","HEAD"],cwd=HERE,text=True).strip()
    with server(HERE/"titan.loft", folder) as post:
        if os.environ.get("LOFT_GPU_HOLDER"):
            (folder/"adapter.json").write_text(json.dumps({
                "renderer":"loft-tools serve","allocation":"agent-build GPU burst",
                "holder":os.environ["LOFT_GPU_HOLDER"]},indent=2)+"\n")
        def shot(name, idx=0, t=7.66, size=480, full=0, **overrides):
            live = dict(zip(KEYS,POSES[idx],strict=True)) | dict(carve_volume=1, variant=2,
                seed=1, full_figure=full, samples_per_pixel=8, volume_channel=0, audit_lava=0, audit_hdr=0) | overrides
            payload = dict(out=name+".png",size=f"{size}x{size}",t=t,live=live)
            if group == "clay":
                payload.update(clay=True,aov="normal")
            if full:
                payload["set"] = {"full_figure":1}
            print(name, flush=True)
            for attempt in range(3):
                try:
                    reply = post("render",payload)
                    break
                except RuntimeError as error:
                    if attempt == 2 or "unusable required timestamps" not in str(error):
                        raise
            m=reply["metrics"]
            if any("live param" in str(w) for w in m.get("warnings",[])):
                raise ValueError(m["warnings"])
            (folder/(name+".json")).write_text(json.dumps(dict(request=payload,revision=revision,gpu_ms=m["gpu_ms"]),indent=2)+"\n")
        if group == "clay":
            for name,t,idx in [("front",0,0),("oblique",7.28,0),("profile",2,0),("open",7.66,3)]:
                shot("clay_"+name,idx,t,size=288,samples_per_pixel=4)
        elif group=="pilot":
            shot("phase",size=192,volume_channel=6,samples_per_pixel=4)
            shot("rest",size=208,samples_per_pixel=8)
            shot("peak",3,size=208,samples_per_pixel=8)
        elif group=="hero":
            shot("full",full=1,t=7.48,size=448,samples_per_pixel=20)
            shot("full_hdr",full=1,t=7.48,size=448,samples_per_pixel=20,audit_hdr=1)
            shot("full_peak_source",3,full=1,t=7.48,size=448,samples_per_pixel=4,audit_lava=4)
            shot("hero",t=7.66,size=560,samples_per_pixel=24)
            shot("hero_hdr",t=7.66,size=560,samples_per_pixel=24,audit_hdr=1)
            shot("phase",t=7.66,size=400,volume_channel=6,samples_per_pixel=4)
        else:
            idx=int(group)
            shot(f"pose_{idx}",idx,size=384,samples_per_pixel=20)
            shot(f"hdr_{idx}",idx,size=384,samples_per_pixel=20,audit_hdr=1)
            shot(f"source_{idx}",idx,size=384,samples_per_pixel=4,audit_lava=4)
            if idx==3:
                shot("depth",idx,size=384,samples_per_pixel=4,volume_channel=7)

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("group",choices=["clay","pilot","hero",*map(str,range(5))])
    args=p.parse_args()
    capture(args.folder.resolve(),args.group)
