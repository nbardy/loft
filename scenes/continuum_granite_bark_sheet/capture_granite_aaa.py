#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Capture and score the matched v1.2/AAA Granite Monolith study."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageOps

from capture import FINISHES, HERE, MONOLITH, PHOTOS, ROOT, SCRATCH, TOOLS, Sheet, face_crop, render, server

LABELS = FINISHES["granite"]
V12 = Path.home() / "git/loft/out/pairwise_continuum_2026_12_04/v12_wrapped_granite_bark"
WINDOWS_MM = (12, 96, 480, 1800, 10000)
ZOOM_MM = (1800, 480, 96, 24, 6)
FOREHEAD = (704, 418, 775, 446)
ROLLOUT_BASE = "93ae391b"
CAMERA_TIME = 7.31


def shots(group):
    if group == "hero":
        for variant in range(3):
            yield f"hero-{variant}", "1400x1400", dict(
                variant=variant, seed=1, samples_per_pixel=32, audit_lava=0)
        return

    # Explicitly reset every switched control on a warm server request.
    base = dict(width_m=.48, center_x=0, center_y=0, shape=0, rig=0, channel=0,
                original=0, variant=0, seed=1, samples=32,
                joint_density=.50, weathering=.55, mafic_ratio=.13)

    def shot(name, **overrides):
        return name, "1200x750", base | overrides

    if group == "specimen":
        for variant in range(3):
            for rig in (0, 1):
                yield shot(f"specimen-{variant}-{rig}", shape=1, variant=variant, rig=rig)
        yield shot("hand-specimen", shape=2)
        for channel in (1, 2, 3, 7):
            yield shot(f"aov-{channel}", shape=1, channel=channel)
        return

    for variant in range(3):
        for width in WINDOWS_MM:
            yield shot(f"scale-{variant}-{width}", variant=variant, width_m=width/1000)
        yield shot(f"wide-albedo-{variant}", variant=variant, width_m=1.8, channel=1)
    for seed in (2, 3):
        yield shot(f"seed-{seed}", seed=seed)
    for width in ZOOM_MM:
        yield shot(f"zoom-{width}", width_m=width/1000, center_x=-.220, center_y=-.0812)


def read(folder, name):
    with Image.open(folder / (name+".png")) as im:
        return im.convert("RGB")


def manifest_for(scene):
    return dict(commit=subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
                scene=str(scene.relative_to(ROOT)), camera_time=CAMERA_TIME,
                gate=subprocess.check_output(["agent-build","--status"],text=True), frames={})


def verify_hdr(folder, name, size, frame):
    mask = read(folder, name+"-hdr-audit")
    colors = mask.getcolors(2)
    if mask.size != tuple(map(int, size.split("x"))) or not colors or any(
            rgb not in ((0,0,0), (255,0,255)) for _, rgb in colors):
        raise ValueError(f"Invalid HDR mask for {name}")
    bad = sum(n for n, rgb in colors if rgb == (255,0,255))
    if bad:
        raise ValueError(f"{name} has {bad} non-finite HDR pixels")
    return frame | dict(audited_pixels=mask.width*mask.height, nonfinite_hdr_pixels=bad)


def capture_hero(work):
    group = "hero"
    folder = work / group
    folder.mkdir(parents=True, exist_ok=True)
    scene = MONOLITH / "granite.loft"
    manifest = manifest_for(scene)
    out = folder / "frames.json"
    if out.exists():
        saved = json.loads(out.read_text())
        if saved["commit"] != manifest["commit"]:
            raise ValueError(f"{folder} already contains captures from {saved['commit']}")
        manifest = saved
    with server(scene, folder) as post:
        strokes = (MONOLITH / "strokes.json").read_bytes()
        post("table", json.loads(strokes))
        manifest["strokes_sha256"] = sha256(strokes).hexdigest()
        for name, size, live in shots(group):
            if name in manifest["frames"] and (folder / (name+".png")).is_file():
                continue
            print(f"{group} {name}", flush=True)
            frame = render(post, name, size, dict(live, audit_hdr=0))
            render(post, name+"-hdr-audit", size, dict(live, audit_hdr=1))
            manifest["frames"][name] = verify_hdr(folder,name,size,frame)
            out.write_text(json.dumps(manifest, indent=2)+"\n")


def capture_studio(work):
    scene = HERE / "granite.loft"
    manifest = manifest_for(scene)
    groups = ("specimen","scales")
    graph_path = work/"studio-graph.json"
    # One Metal beauty pipeline serves both the scale and specimen shots.
    # The HDR mask and AOVs are live shader controls in that same pipeline.
    steps = []
    for group in groups:
        (work/group).mkdir(parents=True,exist_ok=True)
        for name,size,live in shots(group):
            for audit, suffix in ((0,""), (1,"-hdr-audit")):
                shot = name+suffix
                args = dict(out=f"{group}/{shot}.png",size=size,t=CAMERA_TIME,live=live|dict(audit_hdr=audit))
                steps.append(dict(id=shot,tool="render",args=args))
    graph_path.write_text(json.dumps(dict(scene=str(scene),out_dir=str(work),steps=steps),indent=2)+"\n")
    subprocess.run([TOOLS,"run",graph_path],check=True)
    report = json.loads((work/"report.json").read_text())
    records = {step["id"]: step for step in report["steps"]}
    for group in groups:
        frames = {}
        for name,size,live in shots(group):
            record = records[name]
            frame = record["metrics"] | dict(live=live|dict(audit_hdr=0),wall_s=record["elapsed_ms"]/1000)
            if any("live param" in warning for warning in frame["warnings"]):
                raise ValueError(frame["warnings"])
            frames[name] = verify_hdr(work/group,name,size,frame)
        (work/group/"frames.json").write_text(json.dumps(manifest|dict(frames=frames),indent=2)+"\n")


def legacy(variant, frame):
    label = LABELS[variant].lower().replace(" ", "_")
    path = V12 / "individual" / f"granite_{variant}_{label}_{frame}.webp"
    with Image.open(path) as im:
        return im.convert("RGB")


def linear_luma(im):
    rgb = np.asarray(im, dtype=np.float32)/255
    rgb = np.where(rgb <= .04045, rgb/12.92, ((rgb+.055)/1.055)**2.4)
    return rgb @ np.array([.2126, .7152, .0722], dtype=np.float32)


def blur(luma, sigma):
    radius = int(3*sigma)
    offsets = np.arange(-radius, radius+1)
    kernel = np.exp(-.5*(offsets/sigma)**2)
    kernel /= kernel.sum()
    padded = np.pad(luma, radius, mode="reflect")
    return np.apply_along_axis(np.convolve, 0,
        np.apply_along_axis(np.convolve, 1, padded, kernel, "valid"), kernel, "valid")


def forehead(im):
    luma = linear_luma(im.crop(FOREHEAD))
    # Remove slow light variation and coverage-level noise with a two-scale
    # bandpass. Report native display-linear values, after the matched film.
    band = blur(luma,.6)-blur(luma,1.8)
    return dict(mean=float(luma.mean()), band_rms=float(np.std(band[5:-5,5:-5])),
                p10=float(np.quantile(luma,.1)), p90=float(np.quantile(luma,.9)))


def quiet_face(im):
    luma = linear_luma(im.crop((210,155,990,595)))
    # The low band corresponds to ~22 mm blur sigma at 1.5 mm/px.
    low = blur(luma, 15)
    # The second attempt repeated its 35 mm cell at 23 native pixels. Sample
    # nearby horizontal and vertical lags on the intact upper-left patch.
    intact_rect = (160,35,740,185)
    intact = linear_luma(im.crop(intact_rect))
    band = (blur(intact,.6)-blur(intact,5.))[16:-16,16:-16]
    correlation = max(
        float(np.corrcoef(axis[:,lag:].ravel(),axis[:,:-lag].ravel())[0,1])
        for axis in (band,band.T) for lag in (22,23,24)
    )
    return dict(crop=[210,155,990,595], mm_per_px=1.5, mean=float(luma.mean()),
                low_band_p90_minus_p10=float(np.quantile(low,.9)-np.quantile(low,.1)),
                repeat_crop_px=intact_rect, repeat_lag_px=[22,23,24], previous_grid_peak_corr=correlation)


def fit_specimen(im, sheet, height):
    # The standard row crops to fill. Fit the entire sphere/block frame so
    # the material comparison includes both specimens and their floor contact.
    width = (sheet.im.width-2*42-2*14)//3
    return ImageOps.pad(im,(width,height),Image.Resampling.LANCZOS,color="#21262c")


def compose(work, out):
    out.mkdir(parents=True, exist_ok=True)
    groups = {group: json.loads((work/group/"frames.json").read_text())
              for group in ("hero", "specimen", "scales")}
    for group, manifest in groups.items():
        if set(manifest["frames"]) != {name for name, _, _ in shots(group)}:
            raise ValueError(f"Incomplete {group} captures")
    revision = groups["hero"]["commit"]
    studio_revision = groups["specimen"]["commit"]
    studio_sources = ("stdlib/", "scenes/continuum_granite_bark_sheet/*.loft",
                      "scenes/continuum_granite_bark_sheet/*.wgsl",
                      "scenes/monolith_golem/bsdf.wgsl", "scenes/continuum_obsidian_sheet/*.wgsl")
    if (groups["scales"]["commit"] != studio_revision or subprocess.check_output(
            ["git","diff","--name-only",studio_revision,revision,"--",*studio_sources], cwd=ROOT)):
        raise ValueError("Final images came from different studio shaders")
    if subprocess.check_output(["git","diff","--stat",ROLLOUT_BASE,revision,"--","crates/"], cwd=ROOT):
        raise ValueError("The captured revision changed Rust core files")

    heroes = [read(work/"hero", f"hero-{v}") for v in range(3)]
    faces = [face_crop(im) for im in heroes]
    specimens = [read(work/"specimen", f"specimen-{v}-0") for v in range(3)]
    pair = Sheet(1790, 4500, "Granite Monolith · v1.2 and AAA",
                 "Multi-bounce HDR   /   Matched 32-sample hero, 2.5× face and Film Studio specimens")
    for v, label in enumerate(LABELS):
        pair.heading(label)
        pair.row([legacy(v,"hero"), legacy(v,"face"), fit_specimen(legacy(v,"specimen"),pair,520)],
                 ["v1.2  ·  Hero", "v1.2  ·  2.5× face", "v1.2  ·  Specimen"], 520)
        pair.row([heroes[v], faces[v], fit_specimen(specimens[v],pair,520)],
                 ["AAA  ·  Hero", "AAA  ·  2.5× face", "AAA  ·  Specimen"], 520)
    pair.save(out / "granite_aaa_vs_v12_pairwise.webp")

    monolith = Sheet(1728, 3000, "Granite on the Monolith",
                     "Loft Continuum   /   Multi-bounce HDR portraits of the same 66-part sculpture")
    monolith.row(heroes, LABELS, 536)
    monolith.heading("Face and shoulder  ·  2.5×")
    monolith.row(faces, LABELS, 536)
    monolith.heading("Sphere and beveled block  ·  Film Studio")
    monolith.row([fit_specimen(im,monolith,470) for im in specimens], LABELS, 470)
    monolith.save(out / "granite_monolith_3way_aaa.webp")

    def scale(name):
        return read(work/"scales", name)

    def studio(name):
        return read(work/"specimen", name)

    sheet = Sheet(2200, 6200, "Granite from grain to quarry",
                  "Metric windows   /   Multi-bounce HDR   /   Film Studio and Grazing Rake")
    for v, label in enumerate(LABELS):
        sheet.heading(label)
        sheet.row([scale(f"scale-{v}-{w}") for w in WINDOWS_MM],
                  ["12 mm", "96 mm", "480 mm", "1,800 mm", "10 m"], 254)
    sheet.heading("Same joint at five scales")
    sheet.row([scale(f"zoom-{w}") for w in ZOOM_MM],
              ["1,800 mm", "480 mm", "96 mm", "24 mm", "6 mm"], 254)
    sheet.heading("Independent histories at 480 mm")
    sheet.row([scale(f) for f in ("scale-0-480", "seed-2", "seed-3")],
              ["Seed 1", "Seed 2", "Seed 3"], 432)
    sheet.heading("Grazing Rake")
    sheet.row([studio(f"specimen-{v}-1") for v in range(3)], LABELS, 432)
    sheet.heading("Coastal material response")
    sheet.row([studio(f"aov-{c}") for c in (1,2,3)]+[specimens[0]],
              ["Albedo", "World normal", "Roughness", "Beauty"], 326)
    sheet.heading("Half Dome granodiorite")
    with Image.open(SCRATCH / PHOTOS["granite"]) as source:
        # Preserve the specimen and the photo's mineral labels.
        photo = ImageOps.pad(source.convert("RGB"), (1051, 610), color="#000000")
    sheet.row([photo, studio("hand-specimen")], ["Reference photograph", "Coastal specimen"], 610)
    sheet.save(out / "granite_aaa_material_study.webp")

    baseline = json.loads((V12/"metrics.json").read_text())
    v12_groups = {key: baseline["groups"][f"granite/{key}"] for key in ("monolith","studio")}
    v12_frames = [v12_groups["monolith"]["frames"][f"hero-{v}"] for v in range(3)]
    v12_frames += [v12_groups["studio"]["frames"][f"studio-{v}-0"] for v in range(3)]
    frames = [f for g in groups.values() for f in g["frames"].values()]
    measurement = {}
    for v, label in enumerate(LABELS):
        before, after = forehead(legacy(v,"hero")), forehead(heroes[v])
        measurement[label] = dict(v12=before, aaa=after, band_rms_ratio=after["band_rms"]/before["band_rms"])
    webp = {}
    for path in sorted(out.glob("granite*.webp")):
        with Image.open(path) as im:
            webp[path.name] = dict(size=im.size, sha256=sha256(path.read_bytes()).hexdigest())
    secondary = studio("aov-7").getchannel("R")
    report = dict(
        engine="multi_bounce_hdr", groups=groups,
        v12=dict(commit=baseline["source_commit"], hdr_pixels=sum(f["audited_pixels"] for f in v12_frames),
                 nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in v12_frames)),
        audited_hdr_pixels=sum(f["audited_pixels"] for f in frames),
        nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in frames),
        forehead_portrait_rect_px=FOREHEAD, forehead_band_sigmas_px=[.6,1.8], forehead_linear_luma=measurement,
        wide_albedo={label: quiet_face(scale(f"wide-albedo-{v}")) for v,label in enumerate(LABELS)},
        secondary_hit_pixels=sum(secondary.histogram()[1:]),
        parts=66, crates_loc_changed=0, bank_bytes=v12_groups["studio"]["bank_bytes"], webp=webp,
    )
    (out/"metrics.json").write_text(json.dumps(report, indent=2)+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=("hero","studio","compose"))
    parser.add_argument("work", type=Path, help="Directory for native frames and HDR audit masks")
    parser.add_argument("--out", type=Path, help="Directory for composed WebPs and metrics")
    args = parser.parse_args()
    if args.step == "compose":
        if args.out is None:
            parser.error("compose needs --out")
        compose(args.work.resolve(), args.out.resolve())
    else:
        if not os.environ.get("LOFT_GPU_HOLDER"):
            parser.error("run GPU captures through agent-build")
        capture = capture_hero if args.step == "hero" else capture_studio
        capture(args.work.resolve())
