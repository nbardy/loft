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
from PIL import ImageDraw

from capture_composite import HERE, STUDIO, face_crop, render, server
from compose_composite import INK, MUTED, font, lin, load, plate

POSES = [(0, 0, 0, 0), (.34, 0, .72, .05), (.52, .38, .91, .53),
         (1, 1, .71, 1), (0, 0, .18, .10)]
NAMES = ["Rest", "Look-up rumble", "Roar onset", "Roar peak", "Challenge / settle"]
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
            if body or not eyes or (head>0)!=(idx==113):
                raise ValueError((idx,head,eyes,body))
            rows.append(dict(frame=idx,signals=packet[idx][:3],head_source_px=head,
                             eye_source_px=eyes,body_source_px=body,gpu_ms=reply["metrics"]["gpu_ms"]))
    (folder/"movie_controls.json").write_text(json.dumps(rows,indent=2)+"\n")


def capture(folder, group, size, spp):
    studio = group == "studio"
    common = dict(seed=1, variant=2, carve_volume=1, volume_channel=0, audit_hdr=0)
    if studio:
        shots = [("specimens", {}), ("specimens_hdr", dict(audit_hdr=1))]
        dims = "960x600"
    else:
        preview = group == "preview"
        indices = [0, 3] if preview else [int(group)]
        shots = []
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
    from PIL import Image
    dest.mkdir(exist_ok=True, parents=True)
    records = {k: json.loads((e/f"{k}.json").read_text()) for k in ["studio",*map(str,range(5))]}
    phases = lin(e/"facies.png").sum(axis=(0,1))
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
    if any(~((v==0).all(2)|(v==[255,0,255]).all(2)).all() for v in validations):
        raise ValueError("Unexpected HDR audit encoding")
    movie_path = e/"movie_controls.json"
    movie_data = json.loads(movie_path.read_text()) if movie_path.exists() else None
    results = dict(study_id="face_02_flared_nostril_king", engine="multi_bounce_hdr", adapter="Apple Metal", capture=records,
                   allocation_class="shared GPU burst", time_s=7.31, max_path_vertices=3,
                   crop_uv=[.292,.176,.692,.576], rock_count=66, frames=frames,
                   material_measurement="Projected primary tap area, 65 body blocks plus skull, seed 1, inverse-sRGB RGB weights",
                   volcanic_fraction=float(phases[:2].sum()), rind_fraction=float(phases[0]),
                   basalt_edge_fraction=float(phases[0]), glass_fraction=float(phases[1]),
                   obsidian_fraction=float(phases[1]), granite_fraction=float(phases[2]),
                   alignment=dict(recession_threshold_mm=1, peak_carved_pixels=int((depths[:,:,1]>0).sum()),
                                  mismatched_four_tap_coverage_pixels=int(mismatch.sum()),
                                  mismatched_primary_samples=int(np.rint(4*lin(e/"depth.png")[:,:,2]).sum()),
                                  intersection_over_union=float(((depths[:,:,1]>0)&(peak>0)).sum()/max(1,union.sum())),
                                  emitter_outside_recession_pixels=int(((peak>0)&(depths[:,:,1]==0)).sum())),
                   peak_head_mean_linear_rgb=radiance[peak==255].mean(axis=0).tolist() if (peak==255).any() else [0.,0.,0.],
                   movie_impact_controls=movie_data,
                   nonfinite_hdr_pixels=sum(int((v!=0).any(2).sum()) for v in validations),
                   hdr_pixels_audited=sum(int(v.shape[0]*v.shape[1]) for v in validations))
    (dest/"metrics.json").write_text(json.dumps(results,indent=2)+"\n")
    if not (.88<=results["glass_fraction"]<=.96 and results["granite_fraction"]<=.005 and
            not mismatch.any() and not depths[:,:,2].any() and
            results["nonfinite_hdr_pixels"]==0 and all(f["body_source_px"]==0 for f in frames) and
            frames[0]["eye_source_px"]==0 and frames[1]["eye_source_px"]>0 and frames[2]["eye_source_px"]>0 and
            frames[3]["eye_source_px"]>0 and frames[4]["eye_source_px"]==0 and
            0==frames[0]["head_source_px"]<frames[1]["head_source_px"]<frames[2]["head_source_px"]<frames[3]["head_source_px"]
            and frames[4]["head_source_px"]==0):
        raise ValueError("See lossless gate results in metrics.json")

    hero = load(e/"beauty_0.png")
    im, draw = plate((1400,972),"Flared-Nostril Silverback King  /  92% Volcanic Obsidian")
    def paste(pic, xy, size):
        im.paste(pic.resize(size,Image.Resampling.LANCZOS),xy)
    def label(x,y,title):
        draw.text((x,y),title,font=font(22),fill=MUTED)
    paste(hero,(30,107),(800,800))
    paste(face_crop(hero),(887,107),(435,435))
    paste(load(e/"specimens.png"),(853,599),(517,323))
    label(30,922,"Monolith   /   66 obsidian stones")
    label(887,550,"Rest   /   2.5× face (cold obsidian)")
    label(853,931,"Film Studio   /   92% obsidian + 8% chipped basalt")
    im.save(dest/"face_hero_sheet.webp",quality=95,method=6)

    tiles=[face_crop(load(e/f"beauty_{i}.png")) for i in range(5)]
    w,h=tiles[0].size
    im,draw=plate((60+5*w+40,h+200),"Flared-Nostril King  /  Roar Orbital Ignition")
    for i,tile in enumerate(tiles):
        x=30+i*(w+10)
        im.paste(tile,(x,100))
        draw.text((x,h+114),f"{i}   {NAMES[i]}",font=font(23,True),fill=INK)
        draw.text((x,h+154),f"Rumble {POSES[i][0]:.2f}    Peak {POSES[i][1]:.2f}",font=font(16),fill=MUTED)
    im.save(dest/"face_roar_5step.webp",quality=95,method=6)

    # Keep diagnostic hues keyed to independently rendered channels. White is
    # overlap, cyan is depth only and red is source only on the same AA taps.
    face = np.asarray(tiles[3]).mean(2)*.22
    def diagnostic(rgb):
        crop=np.asarray(face_crop(Image.fromarray(rgb))).astype(float)
        return Image.fromarray(np.maximum(crop,face[:,:,None]).astype("uint8"))
    dep=diagnostic(np.repeat(depths[:,:,:1],3,axis=2))
    src=diagnostic(np.repeat(peak[:,:,None],3,axis=2))
    overlay=diagnostic(np.stack([peak,depths[:,:,1],depths[:,:,1]],axis=2))
    im,draw=plate((60+3*w+20,h+205),"Carved depth and lava at roar peak")
    for i,(pic,title) in enumerate(zip([dep,src,overlay],["Host recession  /  40 mm white","Head emission  /  positive support","Overlap  /  white"],strict=True)):
        x=30+i*(w+10)
        im.paste(pic,(x,100))
        draw.text((x,h+110),title,font=font(18),fill=INK)
    draw.text((30,h+157),"2.5× face    ·    1 mm recession threshold    ·    Cyan = depth only    /    Red = emission only",font=font(18),fill=MUTED)
    im.save(dest/"crack_alignment_aov.webp",quality=95,method=6)


def preview_pack(archive, size, spp):
    from PIL import Image
    e = archive.resolve() / "preview"
    e.mkdir(exist_ok=True, parents=True)
    capture(e, "preview", size, spp)
    capture(e, "studio", size, spp)
    phases = lin(e/"facies.png").sum(axis=(0,1))
    phases /= max(phases.sum(), 1e-9)
    sup0 = np.asarray(load(e/"support_0.png")) > 0
    sup3 = np.asarray(load(e/"support_3.png")) > 0
    depths = np.asarray(load(e/"depth.png"))
    peak = np.asarray(load(e/"support_3.png"))[:,:,0]
    union = (depths[:,:,1]>0) | (peak>0)
    iou = float(((depths[:,:,1]>0)&(peak>0)).sum()/max(1,union.sum()))
    summary = dict(
        glass_fraction=float(phases[1]),
        basalt_edge_fraction=float(phases[0]),
        granite_fraction=float(phases[2]),
        rest_head_px=int(sup0[:,:,0].sum()),
        rest_eye_px=int(sup0[:,:,1].sum()),
        rest_body_px=int(sup0[:,:,2].sum()),
        peak_head_px=int(sup3[:,:,0].sum()),
        peak_eye_px=int(sup3[:,:,1].sum()),
        peak_body_px=int(sup3[:,:,2].sum()),
        alignment_iou=iou,
        mismatch_px=int((depths[:,:,1] != peak).sum()),
    )
    (e/"preview_summary.json").write_text(json.dumps(summary, indent=2)+"\n")
    print("PREVIEW_SUMMARY:", json.dumps(summary), flush=True)
    b0, b3, spec = load(e/"beauty_0.png"), load(e/"beauty_3.png"), load(e/"specimens.png")
    im, draw = plate((1480, 900), "Attempt preview  /  Rest + 2.5x Face + Roar Peak + Studio")
    im.paste(b0.resize((680, 680), Image.Resampling.LANCZOS), (30, 100))
    im.paste(face_crop(b0).resize((350, 350), Image.Resampling.LANCZOS), (730, 100))
    im.paste(face_crop(b3).resize((350, 350), Image.Resampling.LANCZOS), (1100, 100))
    im.paste(spec.resize((520, 325), Image.Resampling.LANCZOS), (730, 470))
    draw.text((30, 795), f"Glass {summary['glass_fraction']:.1%}  |  Basalt edge {summary['basalt_edge_fraction']:.1%}  |  Granite {summary['granite_fraction']:.1%}  |  IoU {iou:.3f}", font=font(20), fill=INK)
    draw.text((30, 830), f"Rest emit (H/E/B): {summary['rest_head_px']}/{summary['rest_eye_px']}/{summary['rest_body_px']}   |   Peak emit (H/E/B): {summary['peak_head_px']}/{summary['peak_eye_px']}/{summary['peak_body_px']}", font=font(18), fill=MUTED)
    im.save(e/"preview_sheet.webp", quality=92, method=6)


def capture_all_poses(folder, size, spp):
    common = dict(seed=1, variant=2, carve_volume=1, volume_channel=0, audit_hdr=0)
    dims = f"{size}x{size}"
    folder.mkdir(exist_ok=True, parents=True)
    rev = subprocess.check_output(["git","rev-parse","HEAD"], cwd=HERE, text=True).strip()
    holder = os.environ["LOFT_GPU_HOLDER"]
    with server(HERE/"composite.loft", folder) as post:
        post("table", json.loads((HERE/"strokes.json").read_text()))
        for i in range(5):
            pose = dict(zip(POSE_KEYS, POSES[i], strict=True))
            shots = [
                (f"beauty_{i}", dict(pose, samples_per_pixel=spp, audit_lava=0)),
                (f"support_{i}", dict(pose, samples_per_pixel=4, audit_lava=4)),
                (f"hdr_{i}", dict(pose, samples_per_pixel=spp, audit_lava=0, audit_hdr=1)),
            ]
            if i == 0:
                shots.append(("facies", dict(pose, samples_per_pixel=4, audit_lava=0, volume_channel=6)))
            if i == 3:
                shots.append(("depth", dict(pose, samples_per_pixel=4, audit_lava=0, volume_channel=7)))
                shots.append(("source", dict(pose, samples_per_pixel=4, audit_lava=3)))
            records = {}
            for name, overrides in shots:
                print(str(i), name, dims, flush=True)
                records[name] = render(post, name, dims, common | overrides)
            (folder/f"{i}.json").write_text(json.dumps(dict(
                revision=rev, allocation=holder, frames=records), indent=2)+"\n")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("group",choices=["preview","preview_pack","final_all","movie","studio","compose",*map(str,range(5))])
    parser.add_argument("--size",type=int,default=820)
    parser.add_argument("--spp",type=int,default=16)
    args=parser.parse_args()
    e=args.archive.resolve()/("preview" if args.group=="preview" else "evidence")
    if args.group=="compose":
        compose(e,args.archive/"renders")
    elif args.group=="preview_pack":
        preview_pack(args.archive,args.size,args.spp)
    elif args.group=="final_all":
        capture(e,"studio",args.size,args.spp)
        capture_all_poses(e,args.size,args.spp)
        compose(e,args.archive/"renders")
    elif args.group=="movie":
        movie_controls(e)
    else:
        capture(e,args.group,args.size,args.spp)
