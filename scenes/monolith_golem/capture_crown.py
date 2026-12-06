#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Capture Face 03 in allocation-sized batches and score linear primary AOVs."""
import argparse
import json
from pathlib import Path

from capture_composite import HERE, server

# Each pose contains rumble, vocal peak, neck lift and jaw opening.
POSES = [(0, 0, 0, 0), (0, 0, .43, .08), (.48, .08, .57, .48),
         (1, 1, .68, 1), (.91, .48, 1, .33)]
KEYS = ("rumble_signal", "roar_peak_signal", "look_up", "mouth_open")

def capture(archive, group, size, spp):
    evidence = archive/"evidence"/group
    evidence.mkdir(parents=True, exist_ok=True)
    records = {}
    with server(HERE/"volcanic_crown.loft", evidence) as post:
        def shot(name, pose=0, angle=-.055, wide=False, **knobs):
            live = dict(seed=1, variant=0, audit_hdr=0, volume_channel=0, carve_volume=1,
                        audit_lava=0, clay_view=0, samples_per_pixel=spp, **dict(zip(KEYS, POSES[pose])))
            live.update(knobs,wide_view=int(wide))
            req = dict(out=name+".png", size=f"{size}x{size}", live=live, t=(angle%1)*8)
            if wide:
                req["set"] = dict(wide_view=1)
            for attempt in range(3):
                try:
                    print(name, flush=True)
                    metrics = post("render", req)["metrics"]
                    break
                except RuntimeError as err:
                    if "unusable required timestamps" not in str(err) or attempt==2:
                        raise
            if any("live param" in w for w in metrics.get("warnings", [])):
                raise ValueError(metrics["warnings"])
            records[name] = dict(request=req, gpu_ms=metrics["gpu_ms"])
        if group=="clay":
            for name, angle in [("front",0),("three_quarter",-.095),("profile",-.25),("reverse",.095)]:
                shot(name,angle=angle,clay_view=1)
        elif group=="context_hdr":
            shot("profile_hdr",angle=-.18,audit_hdr=1)
            shot("whole_hdr",3,angle=-.08625,wide=True,audit_hdr=1)
        elif group=="preview":
            shot("rest",angle=-.055)
            shot("peak",3,angle=-.055)
            shot("facies",angle=-.055,volume_channel=6,samples_per_pixel=4)
        else:
            i = int(group)
            def pose_shot(name, **knobs):
                shot(name,i,angle=-.055,**knobs)
            pose_shot("beauty")
            pose_shot("hdr",audit_hdr=1)
            pose_shot("sources",audit_lava=4,samples_per_pixel=4)
            if i>=2:
                pose_shot("emission",audit_lava=3,samples_per_pixel=4)
            if i==0:
                pose_shot("facies",volume_channel=6,samples_per_pixel=4)
                shot("profile",angle=-.18)
            if i==3:
                shot("whole_facies",i,angle=-.08625,wide=True,volume_channel=6,samples_per_pixel=4)
                shot("whole",i,angle=-.08625,wide=True)
                shot("whole_sources",i,angle=-.08625,wide=True,audit_lava=4,samples_per_pixel=4)
            if i in (3,4):
                pose_shot("depth",volume_channel=7,samples_per_pixel=4)
    (evidence/"capture.json").write_text(json.dumps(records,indent=2)+"\n")

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("group")
    parser.add_argument("--size",type=int,default=480)
    parser.add_argument("--spp",type=int,default=16)
    args = parser.parse_args()
    capture(args.archive.resolve(),args.group,args.size,args.spp)
