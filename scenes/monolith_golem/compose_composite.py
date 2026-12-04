#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Score the lossless captures and print the two study plates at WebP quality 95."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from capture_composite import STEPS, face_crop
from study_capture import font

PAPER, INK, MUTED, RULE = "#ebe9e3", "#191b1b", "#565751", "#adafa6"


def load(path):
    with Image.open(path) as source:
        return source.convert("RGB")


def lin(path):
    s = np.asarray(load(path), dtype=float)/255
    return np.where(s <= .04045, s/12.92, ((s+.055)/1.055)**2.4)


def plate(size, title):
    im = Image.new("RGB", size, PAPER)
    draw = ImageDraw.Draw(im)
    draw.text((30, 16), title, fill=INK, font=font(43, True))
    draw.line((30, 82, size[0]-30, 82), fill=RULE, width=1)
    return im, draw


def sheets(e, renders):
    hero = load(e/"beauty_1.png")
    pair = load(e/"specimens.png")
    im, draw = plate((1332, 932), "Granite and obsidian")
    def place(pic, xy, size):
        im.paste(pic.resize(size, Image.Resampling.LANCZOS), xy)
    place(hero, (30, 102), (757, 757))
    place(face_crop(hero), (825, 102), (420, 420))
    place(pair, (810, 569), (492, 308))
    draw.text((30, 872), "Monolith  /  66 carved stones", fill=INK, font=font(24))
    draw.text((825, 530), "Face and shoulder  /  2.5×", fill=MUTED, font=font(19))
    draw.text((810, 883), "Film Studio  /  sphere and beveled block", fill=MUTED, font=font(20))
    im.save(renders/"composite_geology_sheet.webp", quality=95, method=6)
    tiles = [face_crop(load(e/f"beauty_{i}.png")) for i in range(5)]
    w, h = tiles[0].size
    im, draw = plate((60+5*w+4*9, h+212), "Orbital lava through the roar")
    labels = ["Rest", "Look-up", "Roar onset", "Roar peak", "Ember settle"]
    for i, (tile, (rumble, peak, _, _)) in enumerate(zip(tiles, STEPS, strict=True)):
        x = 30+i*(w+9)
        im.paste(tile, (x, 102))
        draw.text((x, h+116), labels[i], fill=INK, font=font(26, True))
        draw.text((x, h+159), f"Rumble  {rumble:.2f}     Roar peak  {peak:.2f}", fill=MUTED, font=font(18))
    im.save(renders/"audio_reactive_lava_5step.webp", quality=95, method=6)


def score(archive):
    e = archive/"evidence"
    frames = []
    commits = {}
    for group in ["studio", "controls"]+[f"step{i}" for i in range(5)]:
        report = json.loads((e/(group+".json")).read_text())
        commits[group] = report["source_commit"]
        if group == "studio":
            studio = report["frames"]["specimens"]
        if not group.startswith("step"):
            continue
        i = int(group[-1])
        record = report["frames"][f"beauty_{i}"]
        transport = np.asarray(load(e/f"transport_{i}.png"))
        rgb = lin(e/f"emitter_{i}.png")*128
        if rgb.max() >= 128:
            raise ValueError("Emitter readback saturated")
        frames.append(dict(rumble_signal=STEPS[i][0], roar_peak_signal=STEPS[i][1],
                           look_up_radians=.24*STEPS[i][2], mouth_open=STEPS[i][3],
                           nonfinite_hdr_pixels=record["nonfinite_hdr_pixels"], size=record["size"],
                           primary_seam_pixels=int((transport[:,:,0]>2).sum()),
                           primary_eye_pixels=int((transport[:,:,1]>2).sum()),
                           peak_primary_linear_rgb=rgb.max(axis=(0,1)).tolist(),
                           beauty_gpu_ms_shared=record["gpu_ms"]))
    def coverage(name):
        return np.asarray(load(e/(name+".png")))[:,:,0]
    short, long = coverage("short"), coverage("long")
    quiet, loud = [lin(e/(name+".png"))*128 for name in ("quiet", "loud")]
    # A fixed set of red-emitting samples includes both the eyes and their
    # orbital seams. Summation suppresses sRGB quantization of the faint tips.
    mask = quiet[:,:,0]>.20
    q, l = (im[mask].sum(axis=0) for im in (quiet, loud))
    outline = lin(e/"outline.png")[:,:,0]
    depths = lin(e/"depth.png")[:,:,0]*96
    gates = dict(short_coverage_pixels=int((short>0).sum()), long_coverage_pixels=int((long>0).sum()),
                 peak_only_changed_coverage_pixels=int((long!=coverage("fullscope")).sum()),
                 red_gain=float(l[0]/q[0]), low_green_over_red=float(q[1]/q[0]),
                 high_green_over_red=float(l[1]/l[0]),
                 emitted_luminance_gain=float((l @ [.2126,.7152,.0722])/(q @ [.2126,.7152,.0722])))
    metrics = dict(mode="multi_bounce_hdr", adapter="Apple Metal", gpu_allocation="agent-build shared burst, 50%",
                   camera_time_s=7.31, hero_samples_per_pixel=24, studio_samples_per_pixel=4,
                   max_path_vertices=3, crop_uv=[.292,.176,.692,.576], source_commits=commits,
                   frames=frames, matched_pose_700px=gates,
                   nominal_max_carve_mm=1000*.52*.156, specimen_max_depth_mm=float(depths.max()),
                   specimen_sphere_outline_loss_pixel_equivalents=float(outline[:,:outline.shape[1]//2].sum()),
                   specimen_block_outline_loss_pixel_equivalents=float(outline[:,outline.shape[1]//2:].sum()),
                   specimen_nonfinite_hdr_pixels=studio["nonfinite_hdr_pixels"],
                   nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in frames)+studio["nonfinite_hdr_pixels"],
                   hdr_pixels_audited=sum(np.prod([int(n) for n in rec["size"].split("x")]).item()
                                          for rec in [studio,*frames]),
                   raw_evidence="../evidence", signal_source="Five authored normalized input pairs")
    if not (gates["short_coverage_pixels"]<gates["long_coverage_pixels"] and
            gates["peak_only_changed_coverage_pixels"]==0 and 5.8<gates["red_gain"]<6.2 and
            gates["high_green_over_red"]<gates["low_green_over_red"] and gates["emitted_luminance_gain"]>1 and
            min(metrics["specimen_"+shape+"_outline_loss_pixel_equivalents"] for shape in ("sphere","block"))>0
            and metrics["nonfinite_hdr_pixels"]==0):
        raise ValueError(metrics)
    return metrics


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("archive", type=Path)
    archive = args.parse_args().archive
    metrics = score(archive)
    dest = archive / "renders"
    dest.mkdir(exist_ok=True)
    sheets(archive/"evidence", dest)
    (dest/"metrics.json").write_text(json.dumps(metrics, indent=2)+"\n")
