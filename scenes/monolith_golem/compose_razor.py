#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Score lossless primary samples and print the Face 05 portrait and vocal score."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from capture_razor import KEYS, POSES
from compose_composite import font, lin, load

PAPER, WHITE, GREY, COPPER = "#191a1c", "#eeede7", "#c5c3bb", "#e99977"
NAMES = ["Rest", "Rumble", "Onset", "Roar peak", "Settle"]


def count_support(path):
    return (np.asarray(load(path))>0).sum(axis=(0,1)).tolist()


def facies(path):
    phase = lin(path).sum(axis=(0,1))
    if phase.sum()<=0:
        raise ValueError(f"Empty phase AOV {path}")
    return dict(zip(("obsidian","rind","granite"),(phase/phase.sum()).tolist(),strict=True))


def score(archive):
    e=archive/"evidence"
    results=[]
    for i,pose in enumerate(POSES):
        d=e/str(i)
        rgb=count_support(d/"sources.png")
        results.append(dict(stage=NAMES[i], **dict(zip(KEYS,pose,strict=True)),
                            head_source_px=rgb[0], eye_source_px=rgb[1], body_source_px=rgb[2]))
    nonfinite=0
    audited=0
    requests={}
    for group in [*map(str,range(5)),"whole","profile"]:
        d=e/group
        requests[group]=json.loads((d/"capture.json").read_text())
        mask=np.asarray(load(d/"hdr.png"))
        bad=(mask==[255,0,255]).all(2)
        if not ((mask==0).all(2)|bad).all():
            raise ValueError(f"Invalid HDR mask for {group}")
        nonfinite+=int(bad.sum())
        audited+=int(bad.size)
    regions=count_support(e/"3/regions.png")
    signal=lin(e/"3/emission.png")*128
    whole=count_support(e/"whole/sources.png")
    rgb=signal.sum(axis=(0,1))
    if rgb[0]<=0:
        raise ValueError("No primary emission at peak")
    adapter=archive/"software_adapter.json"
    provenance=e/"replay_provenance.json"
    return dict(engine="multi_bounce_hdr", max_path_vertices=3, source_aov_taps=4,
                adapter=json.loads(adapter.read_text()) if adapter.exists() else "native loft-tools",
                replay=json.loads(provenance.read_text()) if provenance.exists() else None,
                phase_estimator="Projected rock area, inverse-sRGB linear weights from four primary ray taps. Eyes and background excluded.",
                rest_head_phase_fraction=facies(e/"0/phase.png"),
                mounted_peak_phase_fraction=facies(e/"whole/phase.png"),frames=results,
                mounted_peak_source_px=dict(zip(("head","eyes","body"),whole,strict=True)),
                peak_region_pixels=dict(orbital=regions[0],maw=regions[1]),
                peak_primary_emission_rgb_sum=rgb.tolist(),peak_emission_green_over_red=float(rgb[1]/rgb[0]),
                nonfinite_hdr_pixels=nonfinite,hdr_pixels_audited=audited,
                shader_glass_roughness_bounds=[.048,.155],shader_glass_albedo_linear_bounds=[.002,.010],
                shader_rind_roughness=.68,dielectric_f0=.04,geometry_units="metres",
                peak_mandible_rotation_radians=.65,capture=requests)


def header(size,heading,sub):
    im=Image.new("RGB",size,PAPER)
    draw=ImageDraw.Draw(im)
    draw.text((26,18),sub,font=font(15),fill=COPPER)
    draw.text((23,42),heading,font=font(45,True),fill=WHITE)
    draw.line((25,104,size[0]-25,104),fill="#545354")
    return im,draw


def sheets(archive,metrics):
    e=archive/"evidence"
    dest=archive/"renders"
    def put(im,group,name,xy,size):
        im.paste(load(e/group/(name+".png")).resize((size,size),Image.Resampling.LANCZOS),xy)

    im,d=header((1124,647),"Razor Fang","OBSIDIAN GORILLA     /     FACE 05")
    for x,stage,caption in [(25,"0","Cold glass"),(458,"3","Peak roar")]:
        put(im,stage,"beauty",(x,121),423)
        d.text((x,555),caption,font=font(26,True),fill=WHITE)
    for y,g,label in [(121,"whole","Mounted figure"),(363,"profile","Canine profile")]:
        put(im,g,g,(893,y),205)
        d.text((893,y+209),label,font=font(16),fill=GREY)
    phase=metrics["rest_head_phase_fraction"]
    d.line((25,606,1099,606),fill="#545354")
    d.text((25,618),f"Projected skull surface    {phase['obsidian']:.1%} obsidian glass   /   {phase['rind']:.1%} volcanic rind",font=font(16),fill=GREY)
    im.save(dest/"face_hero_sheet.webp",quality=95,method=6)

    width=285
    im,d=header((50+width*5+4*8,470),"The roar","RAZOR FANG     /     FACIAL PERFORMANCE")
    for i,(name,pose) in enumerate(zip(NAMES,POSES,strict=True)):
        x=25+i*(width+8)
        put(im,str(i),"beauty",(x,120),width)
        d.text((x,413),name,font=font(22,True),fill=WHITE)
        d.text((x,444),f"Jaw {pose[3]:.0%}    /    Vocal drive {pose[1]:.0%}",font=font(14),fill=GREY)
    im.save(dest/"face_roar_5step.webp",quality=95,method=6)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    a=parser.parse_args().archive.resolve()
    (a/"renders").mkdir(exist_ok=True)
    m=score(a)
    cold=[m["frames"][i] for i in [0,1,4]]
    ok=(all(all(f[k]==0 for k in ["head_source_px","eye_source_px","body_source_px"]) for f in cold)
        and all(f["body_source_px"]==0 for f in m["frames"])
        # The eye inserts stay the same size; neck tilt can change their visible projection.
        and all(m["frames"][i][k]>0 for i in [2,3] for k in ["head_source_px","eye_source_px"])
        and m["mounted_peak_source_px"]["body"]==0 and all(m["peak_region_pixels"].values())
        and m["peak_emission_green_over_red"]<.12 and m["nonfinite_hdr_pixels"]==0
        and all(.94<=m[k]["obsidian"]<=.96 and m[k]["granite"]==0
                for k in ["rest_head_phase_fraction","mounted_peak_phase_fraction"]))
    m["passed"]=bool(ok)
    (a/"renders/metrics.json").write_text(json.dumps(m,indent=2)+"\n")
    if not ok:
        raise ValueError("Inspect lossless gates in renders/metrics.json")
    sheets(a,m)
