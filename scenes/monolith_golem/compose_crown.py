#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Print Face 03 from its lossless primary rays, and fail on a broken audit."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from capture_crown import KEYS, POSES
from compose_composite import font, lin, load

LABELS = ("Rest", "Anticipation", "Roar onset", "Roar peak", "Wizard summon")
PAPER = "#151619"
INK = "#f0ece4"
CAPTION = "#c5beb5"
ACCENT = "#e29465"

def compose(root, dest=None):
    evidence = root/"evidence"
    dest = dest or root/"renders"
    dest.mkdir(exist_ok=True)
    frames = []
    for i, (pose, name) in enumerate(zip(POSES, LABELS, strict=True)):
        d = evidence/str(i)
        records = json.loads((d/"capture.json").read_text())
        support = np.asarray(load(d/"sources.png")) > 0
        bad = np.asarray(load(d/"hdr.png"))
        if not ((bad==0).all(2) | (bad==[255,0,255]).all(2)).all():
            raise ValueError(f"{name}: invalid HDR audit encoding")
        row = dict(name=name, **dict(zip(KEYS,pose,strict=True)),
                   orbital_source_px=int(support[:,:,0].sum()), eye_source_px=int(support[:,:,1].sum()),
                   body_source_px=int(support[:,:,2].sum()), hdr_pixels=bad.shape[0]*bad.shape[1],
                   nonfinite_hdr_pixels=int(bad.any(2).sum()), capture=records)
        if i>=2:
            # AOV 3 stores linear emitter radiance / 128 before film and bloom.
            energy=128*lin(d/"emission.png").sum(axis=(0,1))
            row["emission_green_over_red"]=float(energy[1]/energy[0])
        if i in (3,4):
            depth = np.asarray(load(d/"depth.png"))
            recess = depth[:,:,1]>0
            row.update(recessed_head_px=int(recess.sum()),
                       emitter_outside_recession_px=int((support[:,:,0] & ~recess).sum()),
                       recession_source_xor_taps=int(np.rint(4*lin(d/"depth.png")[:,:,2]).sum()))
        if i==3:
            whole=np.asarray(load(d/"whole_sources.png"))>0
            row["whole_figure_sources_px"] = dict(zip(("orbit","eyes","body"),map(int,whole.sum(axis=(0,1)))))
        frames.append(row)
    context = {}
    for name in ("profile","whole"):
        audit = evidence/"context_hdr"/(name+"_hdr.png")
        if not audit.exists():
            continue
        bad = np.asarray(load(audit))
        if not ((bad==0).all(2) | (bad==[255,0,255]).all(2)).all():
            raise ValueError(f"{name}: invalid context HDR encoding")
        context[name] = dict(hdr_pixels=bad.shape[0]*bad.shape[1],nonfinite_hdr_pixels=int(bad.any(2).sum()))
    area = lin(evidence/"0/facies.png").sum(axis=(0,1))
    glass, basalt, granite = (area/area.sum()).tolist()
    full_area = lin(evidence/"3/whole_facies.png").sum(axis=(0,1))
    full_ratio = (full_area/full_area.sum()).tolist()
    adapter = root/"software_adapter.json"
    metrics = dict(study="face_03_volcanic_wizard_crown",engine="multi_bounce_hdr",
                   backend=json.loads(adapter.read_text()) if adapter.exists() else "Loft native",
                   transport_vertices=3, primary_visibility_taps=4, study_geometry="65 body slabs plus sculpted skull and two inset eyes",
                   measurement="Isolated skull in the Rest portrait; assembled 66-rock figure at peak. Four primary ray strata and inverse-sRGB phase weights.",
                   whole_figure_phase_fractions=dict(zip(("obsidian","basalt","granite"),full_ratio,strict=True)),
                   obsidian_fraction=glass, basalt_fraction=basalt, granite_fraction=granite,
                   glass_linear_rgb_bounds=[.002,.010],glass_roughness_bounds=[.045,.18],
                   optical_bounds_basis="shader clamps before mixing with basalt or darkening a recessed channel",
                   hdr_pixels_audited=sum(f["hdr_pixels"] for f in [*frames,*context.values()]),
                   context_hdr=context,
                   nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in [*frames,*context.values()]),frames=frames)
    provenance = root/"capture_provenance.json"
    if provenance.exists():
        metrics["capture_provenance"] = json.loads(provenance.read_text())
    gates = dict(facies=.88<=glass<=.92 and granite==0 and .88<=full_ratio[0]<=.92 and full_ratio[2]==0, cold=all(f["orbital_source_px"]+f["eye_source_px"]==0 for f in frames[:2]),
                 active=all(f["orbital_source_px"] and f["eye_source_px"] for f in frames[2:]),
                 zero_body=all(f["body_source_px"]==0 for f in frames) and frames[3]["whole_figure_sources_px"]["body"]==0,
                 alignment=all(f["emitter_outside_recession_px"]==0 and f["recession_source_xor_taps"]==0 for f in frames[3:]),
                 peak_redder=frames[3]["emission_green_over_red"] < frames[4]["emission_green_over_red"] < frames[2]["emission_green_over_red"],
                 context_complete=len(context)==2,
                 finite=metrics["nonfinite_hdr_pixels"]==0)
    metrics["gates"]=gates
    (dest/"metrics.json").write_text(json.dumps(metrics,indent=2)+"\n")
    if not all(gates.values()):
        raise ValueError(gates)

    print_sheets(evidence,dest)

def print_sheets(evidence,dest):
    stills = [load(evidence/str(i)/"beauty.png") for i in range(5)]
    w = stills[0].width
    def page(width,height,title,kicker):
        canvas = Image.new("RGB",(width,height),PAPER)
        draw = ImageDraw.Draw(canvas)
        draw.text((24,14),kicker,font=font(13),fill=ACCENT)
        draw.text((22,38),title,font=font(36,True),fill=INK)
        return canvas,draw
    margin, gap, above = 24, 10, 92
    # Rest and summon retain their native grid; the smaller pair supplies
    # side silhouette and the canonical view of all four planted limbs.
    small=(w-40)//2
    hero,draw=page(2*margin+2*w+small+2*gap,above+w+60,"Volcanic wizard crown","OBSIDIAN GORILLA    /    FACE 03")
    for i,(im,name) in enumerate([(stills[0],"Cold glass"),(stills[4],"Wizard summon")]):
        x=margin+i*(w+gap)
        hero.paste(im,(x,above))
        draw.text((x,above+w+10),name,font=font(22,True),fill=CAPTION)
    x=margin+2*(w+gap)
    for j,(im,name) in enumerate([(load(evidence/"0/profile.png"),"Side view"),(load(evidence/"3/whole.png"),"Full figure at peak")]):
        y=above+j*(small+40)
        hero.paste(im.resize((small,small),Image.Resampling.LANCZOS),(x,y))
        draw.text((x,y+small+8),name,font=font(15),fill=CAPTION)
    hero.save(dest/"face_hero_sheet.webp",quality=95,method=6)
    strip,draw=page(2*margin+5*w+4*gap,above+w+80,"The orbital channels","OBSIDIAN GORILLA    /    FIVE-STEP ROAR")
    for i,(im,name) in enumerate(zip(stills,LABELS,strict=True)):
        x=margin+i*(w+gap)
        strip.paste(im,(x,above))
        draw.text((x,above+w+10),name,font=font(22,True),fill=INK)
        draw.text((x,above+w+42),f"Rumble {POSES[i][0]:.2f}    Peak {POSES[i][1]:.2f}",font=font(14),fill=CAPTION)
    strip.save(dest/"face_roar_5step.webp",quality=95,method=6)

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("--output",type=Path)
    args = parser.parse_args()
    compose(args.archive,args.output)
