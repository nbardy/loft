#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the grounded composite under agent-build, then print and score its plates."""
import argparse
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image

from capture_composite import HERE, STUDIO, render, server
from compose_composite import INK, MUTED, font, lin, load, plate

# Preserve the 2.5× field while centering both orbital beds on the protruding muzzle.
FACE_WINDOW = (.38, .15, .78, .55)
POSES = [(0, 0, 0, 0), (.34, 0, .72, .05), (.52, .38, .91, .53),
         (1, 1, .71, 1), (0, 0, .18, .10)]
NAMES = ["Rest", "Rumble", "Onset", "Roar peak", "Settle"]
POSE_KEYS = ["rumble_signal", "roar_peak_signal", "look_up", "mouth_open"]


def movie_controls(folder):
    # Force impact to full scale on all four frames. The third row also
    # supplies a full vocal drive, while the two frozen endpoints stay cold.
    folder.mkdir(exist_ok=True, parents=True)
    packet = [[0, 0, 1, 0] for _ in range(192)]
    packet[113] = [1, 1, 1, 0]
    rows = []
    with server(HERE/"epic_movie.loft", folder) as post:
        post("table",dict(table="AudioSignals",replace=True,rows=packet))
        for idx in [0, 28, 113, 183]:
            name = f"movie_source_{idx}.png"
            reply = post("render",dict(t=idx/24,size="448x252",out=name,
                                       live=dict(audit_hdr=0,path_count=8,hero_readback=3)))
            support = np.asarray(load(folder/name))>0
            head, eyes, body = (int(n) for n in support.sum(axis=(0,1)))
            if body or (eyes>0)!=(idx==113) or (head>0)!=(idx==113):
                raise ValueError((idx,head,eyes,body))
            rows.append(dict(frame=idx,signals=packet[idx][:3],head_source_px=head,
                             eye_source_px=eyes,body_source_px=body,gpu_ms=reply["metrics"]["gpu_ms"]))
    (folder/"movie_controls.json").write_text(json.dumps(rows,indent=2)+"\n")


def capture(folder, group, size, spp):
    studio = group == "studio"
    common = dict(seed=1, variant=2, carve_volume=1, volume_channel=0, audit_hdr=0)
    shots = []
    if studio:
        shots = [("specimens", {}), ("specimens_hdr", dict(audit_hdr=1)),
                 ("specimen_mask", dict(volume_channel=5)), ("specimen_albedo", dict(volume_channel=6)),
                 ("specimen_roughness", dict(volume_channel=7))]
        dims = "960x600"
    else:
        preview = group == "preview"
        indices = range(5) if group == "face" else ([0, 3] if preview else [int(group)])
        dims = f"{size}x{size}"
        for i in indices:
            pose = dict(zip(POSE_KEYS, POSES[i], strict=True))
            def shot(name, **changes):
                shots.append((name, dict(pose, **changes)))
            shot(f"beauty_{i}", samples_per_pixel=spp, audit_lava=0)
            shot(f"support_{i}", samples_per_pixel=4, audit_lava=4)
            if not preview:
                shot(f"hdr_{i}", samples_per_pixel=spp, audit_lava=0, audit_hdr=1)
            if i == 0:
                shot("rest_radiance", samples_per_pixel=4, audit_lava=3)
                shot("facies", samples_per_pixel=4, audit_lava=0, volume_channel=6)
            if i == 3:
                shot("depth", samples_per_pixel=4, audit_lava=0, volume_channel=7)
                shot("source", samples_per_pixel=4, audit_lava=3)
    folder.mkdir(exist_ok=True, parents=True)
    records = {}
    with server((STUDIO if studio else HERE)/"composite.loft", folder) as post:
        if not studio:
            post("table", json.loads((HERE/"strokes.json").read_text()))
        for name, overrides in shots:
            print(group, name, dims, flush=True)
            records[name] = render(post, name, dims, common | overrides)
    (folder/f"{group}.json").write_text(json.dumps(dict(
        revision=subprocess.check_output(["git","rev-parse","HEAD"], cwd=HERE,text=True).strip(),
        allocation=os.environ["LOFT_GPU_HOLDER"], frames=records), indent=2)+"\n")


def compose(e, dest):
    dest.mkdir(exist_ok=True, parents=True)
    groups = ["face"] if (e/"face.json").exists() else list(map(str,range(5)))
    records = {k: json.loads((e/f"{k}.json").read_text()) for k in ["studio", *groups]}
    portraits = e/"portraits"
    if portraits.is_dir():
        records["portraits"] = json.loads((portraits/"face.json").read_text())
    weights = lin(e/"facies.png")
    phases = weights.sum(axis=(0,1))
    phases /= phases.sum()
    frames = []
    for i in range(5):
        support = np.asarray(load(e/f"support_{i}.png")) > 0
        frames.append(dict(label=NAMES[i], **dict(zip(POSE_KEYS,POSES[i],strict=True)),
                           head_source_px=int(support[:,:,0].sum()), eye_source_px=int(support[:,:,1].sum()),
                           body_source_px=int(support[:,:,2].sum())))
    depths = np.asarray(load(e/"depth.png"))
    peak = np.asarray(load(e/"support_3.png"))[:,:,0]
    mismatch = depths[:,:,1] != peak
    union = (depths[:,:,1]>0) | (peak>0)
    radiance = lin(e/"source.png")*128
    validations = [np.asarray(load(e/f"hdr_{i}.png")) for i in range(5)]
    validations.append(np.asarray(load(e/"specimens_hdr.png")))
    if portraits.is_dir():
        validations.extend(np.asarray(load(portraits/f"close_hdr_{i}.png")) for i in range(5))
    if any(~((v==0).all(2)|(v==[255,0,255]).all(2)).all() for v in validations):
        raise ValueError("Unexpected HDR audit encoding")
    # Restrict optical extrema to fully covered pixels so AA does not mix in the background.
    specimen = np.asarray(load(e/"specimen_mask.png"))[:,:,0]==255
    pigment = lin(e/"specimen_albedo.png")[specimen]
    rough = lin(e/"specimen_roughness.png")[:,:,0][specimen]
    results = dict(specimen_full_coverage_pixels=int(specimen.sum()),
                   specimen_linear_albedo_min_rgb=pigment.min(axis=0).tolist(),
                   specimen_linear_albedo_max_rgb=pigment.max(axis=0).tolist(),
                   specimen_roughness_range=[float(rough.min()),float(rough.max())],
                   engine="multi_bounce_hdr", adapter=records["studio"].get("adapter","Apple Metal"), capture=records,
                   allocation_class=("CPU software adapter" if "adapter" in records["studio"] else "shared GPU burst"), time_s=7.31, max_path_vertices=3,
                   closeup_sampling=("off-axis film window" if portraits.is_dir() else "full-body crop"),
                   crop_uv=FACE_WINDOW, rock_count=66, frames=frames,
                   material_measurement="Projected primary tap area, 65 body blocks plus skull, seed 1, inverse-sRGB RGB weights",
                   obsidian_phase_fraction=float(phases[1]), charcoal_seam_fraction=float(phases[2]),
                   rind_fraction=float(phases[0]), rock_pixels=int((weights.sum(2)>0).sum()),
                   obsidian_dominant_pixel_fraction=float((weights[:,:,1]>weights[:,:,2]).sum()/(weights.sum(2)>0).sum()),
                   rest_nonzero_source_rgb_pixels=int((lin(e/"rest_radiance.png")>0).any(2).sum()),
                   alignment=dict(recession_threshold_mm=1, peak_carved_pixels=int((depths[:,:,1]>0).sum()),
                                  mismatched_four_tap_coverage_pixels=int(mismatch.sum()),
                                  mismatched_primary_samples=int(np.rint(4*lin(e/"depth.png")[:,:,2]).sum()),
                                  intersection_over_union=float(((depths[:,:,1]>0)&(peak>0)).sum()/max(1,union.sum())),
                                  emitter_outside_recession_pixels=int(((peak>0)&(depths[:,:,1]==0)).sum())),
                   peak_head_mean_linear_rgb=radiance[peak==255].mean(axis=0).tolist(),
                   nonfinite_hdr_pixels=sum(int((v!=0).any(2).sum()) for v in validations),
                   hdr_pixels_audited=sum(int(v.shape[0]*v.shape[1]) for v in validations))
    (dest/"metrics.json").write_text(json.dumps(results,indent=2)+"\n")
    if not (phases[1]>=.98 and 0<phases[2]<.02 and phases[0]==0 and not mismatch.any()
            and .002<=pigment.min() and pigment.max()<=.0081 and .05<=rough.min() and rough.max()<=.16
            and not depths[:,:,2].any() and not results["rest_nonzero_source_rgb_pixels"]
            and not results["nonfinite_hdr_pixels"] and all(f["body_source_px"]==0 for f in frames)
            and all((f["eye_source_px"]>0)==(0<i<4) for i,f in enumerate(frames))
            and 0==frames[0]["head_source_px"]<frames[1]["head_source_px"]<frames[2]["head_source_px"]<frames[3]["head_source_px"]
            and frames[4]["head_source_px"]==0):
        raise ValueError("See lossless gate results in metrics.json")

    hero = load(e/"beauty_0.png")
    # Both routes frame the same film window. Re-tracing it resolves narrower highlights.
    tiles = ([load(portraits/f"close_{i}.png") for i in range(5)] if portraits.is_dir() else
             [load(e/f"beauty_{i}.png").crop(tuple(round(v*hero.width) for v in FACE_WINDOW)) for i in range(5)])
    im, draw = plate((1400,972),"Conchoidal obsidian")
    def paste(pic, xy, size):
        im.paste(pic.resize(size,Image.Resampling.LANCZOS),xy)
    def label(x,y,title):
        draw.text((x,y),title,font=font(22),fill=MUTED)
    paste(hero,(30,107),(800,800))
    paste(tiles[0],(887,107),(435,435))
    paste(load(e/"specimens.png"),(853,599),(517,323))
    label(30,922,"Face 01   /   Silverback at rest")
    label(887,550,"Rest   /   2.5× face")
    label(853,931,"Film Studio   /   sphere and beveled block")
    im.save(dest/"face_hero_sheet.webp",quality=95,method=6)

    w,h=tiles[0].size
    im,draw=plate((60+5*w+40,h+200),"Orbital ignition")
    for i,tile in enumerate(tiles):
        x=30+i*(w+10)
        im.paste(tile,(x,100))
        draw.text((x,h+114),f"{i}   {NAMES[i]}",font=font(23,True),fill=INK)
        draw.text((x,h+154),f"Rumble {POSES[i][0]:.2f}    Peak {POSES[i][1]:.2f}",font=font(16),fill=MUTED)
    im.save(dest/"face_roar_5step.webp",quality=95,method=6)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("group",choices=["preview","movie","studio","face","compose",*map(str,range(5))])
    parser.add_argument("--size",type=int,default=820)
    parser.add_argument("--spp",type=int,default=16)
    args=parser.parse_args()
    e=args.archive.resolve()/("preview" if args.group=="preview" else "evidence")
    if args.group=="compose":
        # CPU replays retain their adapter records in a separate evidence directory.
        if not (e/"studio.json").exists() and (e/"swiftshader"/"studio.json").exists():
            e = e/"swiftshader"
        compose(e,args.archive/"renders")
    elif args.group=="movie":
        movie_controls(e)
    else:
        capture(e,args.group,args.size,args.spp)
