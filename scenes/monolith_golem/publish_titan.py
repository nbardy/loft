#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Measure lossless transport AOVs and typeset the two Face 04 study plates."""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from compose_composite import font, lin, load
from capture_titan import KEYS, POSES

NAMES = ("Rest", "Rumble", "Onset", "Roar peak", "Settle")
PAPER = "#17191a"
TEXT = "#ece8df"
MUTED = "#bbb6ab"
RULE = "#525551"

def score(folder):
    def rgb(name):
        return np.asarray(load(folder/(name+".png")))
    def support(name):
        return dict(zip(("fissure_px","eye_px","body_px"),
                        (int(v) for v in (rgb(name)>0).sum(axis=(0,1))),strict=True))
    phase = lin(folder/"phase.png").sum(axis=(0,1))
    glass,crust = phase[:2]/phase[:2].sum()
    poses = [dict(pose=name,**dict(zip(KEYS,controls,strict=True)),**support(f"source_{i}"))
             for i,(name,controls) in enumerate(zip(NAMES,POSES,strict=True))]
    depths = rgb("depth")
    peak = rgb("source_3")[:,:,0]
    # Diagnostic blue compares each tap before the four coverage samples resolve.
    leaks = int(np.rint(4*lin(folder/"depth.png")[:,:,2]).sum())
    hdr = {}
    for name in ["hero_hdr","full_hdr",*[f"hdr_{i}" for i in range(5)]]:
        v = rgb(name)
        if not ((v==0).all(2)|(v==[255,0,255]).all(2)).all():
            raise ValueError(f"Invalid raw HDR audit encoding in {name}")
        hdr[name] = dict(pixels=int(v.shape[0]*v.shape[1]),nonfinite=int((v!=0).any(2).sum()))
    names=["hero","full","phase","full_peak_source","depth",*[f"pose_{i}" for i in range(5)],
           *[f"source_{i}" for i in range(5)],*hdr]
    captures={name:json.loads((folder/(name+".json")).read_text()) for name in names}
    for name,capture in captures.items():
        assert capture["request"]["live"]["audit_hdr"] == int(name in hdr)
    return dict(study="face_04_molten_slag_titan",engine="multi_bounce_hdr",
        adapter=json.loads((folder/"adapter.json").read_text()),
        path_vertices=3,primary_strata=4,sculpt_grid=[128,128,128],
        phase_measurement="Four primary samples per pixel, rest hero angle, skull only. Sum inverse-sRGB glass and crust weights before normalizing.",
        phase_head_pixel_equivalents=float(phase[:2].sum()),obsidian_fraction=float(glass),
        pahoehoe_basalt_fraction=float(crust),material_bounds=dict(glass_albedo_max_rgb=[.0034,.004,.0053],
            crust_albedo_max_rgb=[.018,.015,.013],glass_roughness_clamp=[.06,.17],dielectric_f0=.04),
        frames=poses,full_figure_peak_source=support("full_peak_source"),
        peak_alignment=dict(recession_threshold_mm=1,lit_outside_carved_px=int(((peak>0)&(depths[:,:,1]==0)).sum()),
            mismatched_coverage_px=int((peak!=depths[:,:,1]).sum()),mismatched_taps=leaks),
        hdr_audits=hdr,hdr_pixels_audited=sum(row["pixels"] for row in hdr.values()),
        nonfinite_hdr_pixels=sum(row["nonfinite"] for row in hdr.values()),
        captures=captures)

def plate(w,h,title,sub):
    im=Image.new("RGB",(w,h),PAPER)
    d=ImageDraw.Draw(im)
    d.text((26,15),title,font=font(38,True),fill=TEXT)
    d.text((28,70),sub,font=font(16),fill=MUTED)
    d.line((28,104,w-28,104),fill=RULE)
    return im,d

def publish(e,r):
    m=score(e)
    r.mkdir(parents=True,exist_ok=True)
    rows=m["frames"]
    if (m["nonfinite_hdr_pixels"] or any(row["body_px"] for row in rows)
        or m["full_figure_peak_source"]["body_px"] or m["peak_alignment"]["mismatched_taps"]
        or m["peak_alignment"]["mismatched_coverage_px"] or m["peak_alignment"]["lit_outside_carved_px"]
        or any(rows[i]["fissure_px"]+rows[i]["eye_px"] for i in [0,1,4])
        or not (0 < rows[2]["fissure_px"] < rows[3]["fissure_px"] and min(rows[i]["eye_px"] for i in [2,3])>0)
        or abs(m["obsidian_fraction"]-.82)>.01):
        raise ValueError({k:v for k,v in m.items() if k!="captures"})
    hero,body=load(e/"hero.png"),load(e/"full.png")
    w,h=hero.size
    bw=341
    im,d=plate(72+w+bw,184+h,"Ancient titan",
        f'Face 04    /    {100*m["obsidian_fraction"]:.1f}% quenched obsidian, {100*m["pahoehoe_basalt_fraction"]:.1f}% pahoehoe crust on the visible skull')
    im.paste(hero,(26,120))
    x=w+46
    # Keep enough vertical room beneath the scale reference for the two clay views.
    size=340
    im.paste(body.resize((size,size),Image.Resampling.LANCZOS),(x,120))
    d.text((x,468),"Full figure",font=font(18,True),fill=TEXT)
    clay=load(e.parent/"clay-host.png")
    for j,(index,label) in enumerate(((2,"Profile in clay"),(3,"Open jaw in clay"))):
        tile=clay.crop((index*196,0,index*196+190,190))
        cx=x+j*184
        im.paste(tile.resize((157,157),Image.Resampling.LANCZOS),(cx,523))
        d.text((cx,692),label,font=font(16),fill=MUTED)
    d.text((26,132+h),"Resting face",font=font(21,True),fill=TEXT)
    im.save(r/"face_hero_sheet.webp",quality=95,method=6)

    tile=load(e/"pose_0.png").width
    im,d=plate(52+5*tile+4*8,tile+188,"The roar",
        "Ancient titan    /    Orbital ignition through five matched poses")
    for i,name in enumerate(NAMES):
        x=26+i*(tile+8)
        im.paste(load(e/f"pose_{i}.png"),(x,120))
        d.text((x,132+tile),name,font=font(23,True),fill=TEXT)
    im.save(r/"face_roar_5step.webp",quality=95,method=6)
    m["webp_sha256"]={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(r.glob("face_*.webp"))}
    (r/"metrics.json").write_text(json.dumps(m,indent=2)+"\n")
    return m

if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    archive=parser.parse_args().archive
    result=publish(archive/"evidence"/"final",archive/"renders")
    print(json.dumps({k:v for k,v in result.items() if k not in ("captures","hdr_audits")},indent=2))
