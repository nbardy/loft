#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the silverback in one managed GPU burst. Use ARCHIVE study for both plates."""
import argparse
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageDraw
from compose_composite import font, lin, load
from capture_grounded import HERE, NAMES, POSE_KEYS, server

# The two source channels are samples of the archived 24 Hz FDTD AudioSignals table.
# The final pose follows the recording. Neck and jaw are separately art-directed.
AUDIO_FRAMES = [0, 10, 33, 38, None]
POSES = [(0., 0., 0., 0.), (.3285604367, .3865416902, .72, .05),
         (.4781451852, .5625237473, .91, .53), (.85, 1., .71, 1.), (0., 0., .18, .10)]


def capture(folder, groups):
    folder.mkdir(parents=True, exist_ok=True)
    common = dict(seed=1, variant=2, carve_volume=1, clay=0, volume_channel=0,
                  audit_hdr=0, audit_lava=0, samples_per_pixel=4)
    with server(HERE/"flared_king.loft", folder) as post:
        for group in groups:
            width = capture_group(folder, group, common, post)
            if width is not None:
                common["chip_width"] = width


def capture_group(folder, group, common, post):
    shots = []
    if group == "clay":
        for name, t, pose in [("front", 0, 0), ("quarter", .75, 0), ("profile", 2, 0), ("gape", .75, 3)]:
            shots.append(("clay_"+name, t, pose, 384, dict(clay=1, samples_per_pixel=8)))
    elif group == "material":
        common = common | {"chip_width": .070}
        shots = [("rest", .28, 0, 384, dict(samples_per_pixel=12)),
                 ("peak", .28, 3, 384, dict(samples_per_pixel=12)),
                 ("facies", .28, 0, 384, dict(volume_channel=6))]
    elif group == "angles":
        shots = [("quarter", .79, 0, 640, dict(samples_per_pixel=24)),
                 ("profile", 2., 0, 480, dict(samples_per_pixel=24))]
    else:
        i = int(group)
        shots = [(f"beauty_{i}", .28, i, 640, dict(samples_per_pixel=24)),
                 (f"source_{i}", .28, i, 640, dict(audit_lava=4)),
                 (f"orbit_{i}", .28, i, 640, dict(volume_channel=8)),
                 (f"hdr_{i}", .28, i, 640, dict(samples_per_pixel=24, audit_hdr=1))]
        if i == 0:
            shots.append(("facies", .28, i, 640, dict(volume_channel=6)))
        if i == 3:
            shots.append(("recession", .28, i, 640, dict(volume_channel=7)))
    records = {}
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
    measured_width = None
    if group == "material":
        low, high = 0., .35
        width = .070
        trials = []
        for probe in range(10):
            weights = lin(folder/"facies.png").sum(axis=(0,1))
            if weights.sum() == 0:
                raise ValueError("Material probe contains no rock")
            fraction = weights[0] / weights.sum()
            trials.append(dict(chip_width=width, basalt_fraction=float(fraction)))
            print(f"Width {width:.6f} gives {fraction:.3%} chipped basalt", flush=True)
            if abs(fraction-.08) < .0008:
                break
            if fraction < .08:
                low = width
            else:
                high = width
            width = .5*(low+high)
            request = request | {"live": request["live"] | {"chip_width": width}}
            post("render", request)
        else:
            raise ValueError("Failed to bracket 8% basalt")
        (folder/"chip_width.json").write_text(json.dumps(dict(chip_width=width,basalt_fraction=fraction,trials=trials))+"\n")
        measured_width = width
    (folder/f"{group}.json").write_text(json.dumps(dict(
        revision=subprocess.check_output(["git","rev-parse","HEAD"], text=True, cwd=HERE).strip(),
        gpu_holder=os.environ["LOFT_GPU_HOLDER"], frames=records), indent=2)+"\n")
    return measured_width


def compose(archive, evidence=None):
    evidence = archive/"evidence" if evidence is None else evidence
    dest = archive/"renders"
    dest.mkdir(parents=True, exist_ok=True)
    records = [json.loads((evidence/f"{group}.json").read_text()) for group in [*range(5),"angles"]]
    revisions = {r["revision"] for r in records}
    if len(revisions) != 1:
        raise ValueError(f"Mixed capture revisions: {revisions}")

    weights = lin(evidence/"facies.png").sum(axis=(0,1))
    if weights.sum() <= 0 or weights[2] != 0:
        raise ValueError("Unexpected rock facies encoding")
    basalt, glass, _ = weights / weights.sum()
    frames = []
    for i,label in enumerate(NAMES):
        source = np.asarray(load(evidence/f"source_{i}.png")) > 0
        counts = source.sum(axis=(0,1)).tolist()
        hdr = np.asarray(load(evidence/f"hdr_{i}.png"))
        finite, invalid = (hdr == 0).all(2), (hdr == [255,0,255]).all(2)
        if not (finite | invalid).all():
            raise ValueError("Unexpected HDR audit encoding")
        orbital = np.asarray(load(evidence/f"orbit_{i}.png")) > 0
        frames.append(dict(orbital_source_outside_px=int(orbital[:,:,0].sum()), orbital_source_inside_px=int(orbital[:,:,1].sum()), pose=label, fdtd_frame=AUDIO_FRAMES[i], **dict(zip(POSE_KEYS, POSES[i], strict=True)),
                           fissure_px=counts[0], eye_px=counts[1], body_px=counts[2],
                           nonfinite_hdr_px=int(invalid.sum()), hdr_px=int(finite.size)))
    recess = lin(evidence/"recession.png")
    support = np.asarray(load(evidence/"source_3.png"))[:,:,0]
    mismatch = np.count_nonzero((support>0) != (recess[:,:,1]>0))
    record = records[0]
    sampling = record["frames"]["beauty_0"]["request"]["live"]["samples_per_pixel"]
    metrics = dict(study="face_02_flared_nostril_king", engine="multi_bounce_hdr",
                   source_revision=revisions.pop(), samples_per_pixel=sampling, max_path_vertices=3,
                   audio_reference=dict(path="out/audio_3d_loft/gorilla_nostril_grunt_3d_signals.json",
                       sha256="4b20ec55e2d6215b7380d7f4304f68bb5f566648d8ad205e0a16ff4eef3ee2b1",
                       rate_hz=24, settle="after end of recording"),
                   adapter=record.get("adapter", "Metal"),
                   allocation=record.get("allocation", "agent-build shared 50% GPU burst"), frames=frames,
                   material_measurement="Inverse-sRGB area weights on visible skull and slabs in the rest portrait. Eyes and background excluded.",
                   glass_fraction=float(glass), basalt_fraction=float(basalt),
                   granite_fraction=0, peak_recession_support_mismatch_px=int(mismatch),
                   peak_recession_source_xor_primary_taps=int(np.rint(4*recess[:,:,2]).sum()),
                   capture_records=records)
    checks = dict(material=abs(glass-.92)<=.01, finite=all(f["nonfinite_hdr_px"]==0 for f in frames),
                  cold_endpoints=all(frames[i]["eye_px"]==frames[i]["fissure_px"]==0 for i in (0,4)),
                  cold_body=all(f["body_px"]==0 for f in frames),
                  orbit_bounds=all(f["orbital_source_outside_px"]==0 and f["orbital_source_inside_px"]==f["fissure_px"] for f in frames),
                  peak_orbit=frames[3]["eye_px"]>0 and frames[3]["fissure_px"]>0,
                  carved_alignment=mismatch==0 and metrics["peak_recession_source_xor_primary_taps"]==0)
    metrics["checks"] = {k:bool(v) for k,v in checks.items()}
    (dest/"metrics.json").write_text(json.dumps(metrics,indent=2)+"\n")
    if not all(checks.values()):
        raise ValueError(f"See metrics.json for failed gates: {checks}")

    paper, ink, sub, rule = "#181a1c", "#f1ede4", "#c4bcae", "#635e54"
    def sheet(w,h,title):
        im = Image.new("RGB",(w,h),paper)
        d = ImageDraw.Draw(im)
        d.text((28,19),title,font=font(40,True),fill=ink)
        d.line((28,79,w-28,79),fill=rule)
        return im,d

    def panel(im,d,name,xy,side,label):
        x,y=xy
        im.paste(load(evidence/f"{name}.png").resize((side,side),Image.Resampling.LANCZOS),xy)
        d.text((x,y+side+6),label,font=font(18),fill=sub)

    side = load(evidence/"beauty_0.png").width
    small = side//2
    middle, right = 44+side, 60+2*side
    width, height = right+small+28, 95+2*small+82
    im,d=sheet(width,height,"Flared-nostril silverback king")
    d.text((width-28,39),f"{glass:.1%} obsidian   /   {basalt:.1%} chipped basalt",
           font=font(17),fill=sub,anchor="ra")
    panel(im,d,"beauty_0",(28,95),side,"Rest")
    panel(im,d,"beauty_3",(middle,95),side,"Roar peak")
    panel(im,d,"quarter",(right,95),small,"Three-quarter view")
    panel(im,d,"profile",(right,95+small+38),small,"Profile")
    im.save(dest/"face_hero_sheet.webp",quality=95,method=6)

    im,d=sheet(1604,449,"Orbital ignition")
    for i,label in enumerate(["Rest","Intake","Roar onset","Roar peak","Settle"]):
        timing = "after the call" if AUDIO_FRAMES[i] is None else f"{AUDIO_FRAMES[i]/24:.2f} s"
        panel(im,d,f"beauty_{i}",(28+i*312,96),300,f"{label}   ·   {timing}")
    im.save(dest/"face_roar_5step.webp",quality=95,method=6)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("folder", type=Path)
    ap.add_argument("groups", nargs="+", choices=["study","clay","material","angles","compose",*map(str,range(5))])
    args = ap.parse_args()
    if args.groups == ["study"]:
        capture(args.folder.resolve()/"evidence", ["clay","material",*map(str,range(5)),"angles"])
        compose(args.folder.resolve())
    elif args.groups == ["compose"]:
        compose(args.folder.resolve())
    else:
        capture(args.folder.resolve(), args.groups)
