#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture Face 05 with the same camera and optical rig across the vocal score."""
import argparse
import json
import os
from pathlib import Path

from capture_composite import HERE, server

POSES = [(0, 0, 0, 0), (.55, 0, .7, .10), (.85, .32, .95, .57),
         (1, 1, .74, 1), (0, 0, .12, .12)]
KEYS = ("rumble_signal", "roar_peak_signal", "look_up", "mouth_open")


def capture(archive, group, size, spp):
    folder = archive/"evidence"/group
    folder.mkdir(parents=True, exist_ok=True)
    records = {}
    with server(HERE/"razor_fang.loft", folder) as post:
        def shot(name, i=0, angle=-.030, wide=False, **controls):
            live = dict(seed=1, variant=0, audit_hdr=0, audit_lava=0, carve_volume=1,
                        volume_channel=0, source_regions=0, samples_per_pixel=spp, clay_view=0, wide_view=int(wide))
            live.update(zip(KEYS, POSES[i]))
            live.update(controls)
            req = dict(size=f"{size}x{size}", t=8*(angle%1), out=name+".png", live=live)
            if wide:
                req["set"] = dict(wide_view=1)
            print(group, name, flush=True)
            for attempt in range(3):
                try:
                    metrics = post("render", req)["metrics"]
                    break
                except RuntimeError as err:
                    if "unusable required timestamps" not in str(err) or attempt==2:
                        raise
            if any("live param" in w for w in metrics.get("warnings", [])):
                raise ValueError(metrics["warnings"])
            records[name] = dict(request=req, gpu_ms=metrics["gpu_ms"])
        if group=="clay":
            for name, a, i in [("front",0,0),("oblique",-.08,0),("profile",-.25,0),("peak",-.055,3)]:
                shot(name,i,angle=a,clay_view=1)
        elif group=="preview":
            shot("peak",3)
            shot("rest")
            shot("phase",volume_channel=6,samples_per_pixel=4)
            shot("peak_source",3,audit_lava=4,samples_per_pixel=4)
        elif group=="whole":
            shot("whole",3,angle=-.08625,wide=True)
            shot("hdr",3,angle=-.08625,wide=True,audit_hdr=1)
            shot("sources",3,angle=-.08625,wide=True,audit_lava=4,samples_per_pixel=4)
            shot("phase",3,angle=-.08625,wide=True,volume_channel=6,samples_per_pixel=4)
        elif group=="profile":
            shot("profile",3,angle=-.20)
            shot("hdr",3,angle=-.20,audit_hdr=1)
        else:
            i=int(group)
            shot("beauty",i)
            shot("hdr",i,audit_hdr=1)
            shot("sources",i,audit_lava=4,samples_per_pixel=4)
            if i==0:
                shot("phase",i,volume_channel=6,samples_per_pixel=4)
            if i==3:
                shot("emission",i,audit_lava=3,samples_per_pixel=4)
                shot("regions",i,source_regions=1,volume_channel=6,samples_per_pixel=4)
    (folder/"capture.json").write_text(json.dumps(records,indent=2)+"\n")


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("archive",type=Path)
    p.add_argument("group")
    p.add_argument("--size",type=int,default=420)
    p.add_argument("--spp",type=int,default=16)
    a=p.parse_args()
    if "gpu" in os.environ.get("AGENT_BUILD_HELD",""):
        os.environ.setdefault("LOFT_GPU_HOLDER",os.environ["AGENT_BUILD_HELD"])
    capture(a.archive.resolve(),a.group,a.size,a.spp)
