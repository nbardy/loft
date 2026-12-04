#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Render and verify the wrapped studies, pairwise plates and Monolith sets."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MONOLITH = HERE.parent / "monolith_golem"
sys.path.insert(0, str(HERE.parent / "continuum_obsidian_sheet"))
from study_capture import Sheet, TOOLS, face_crop, render, server

FINISHES = {
    "granite": ("Coastal Granodiorite", "Chiselled Aji Granite", "Weathered Quarry Granite"),
    "bark": ("Old-Growth Cedar Bark", "Knotted Burl Heartwood", "Weathered Split Timber"),
}
WINDOWS = {"granite": (12, 96, 480, 1800, 10000), "bark": (96, 480, 1800, 6000)}
ANCHORS = {"granite": (-.220, -.0812), "bark": (.023, -.041)}
ZOOM = (1800, 480, 96, 24, 6)
PHOTOS = {
    "granite": "granite_study/inspection/half_dome_reference.jpg",
    "bark": "study_bark_wood/cedar-reference.jpg",
}
SCRATCH = (Path.home() / ".gemini/antigravity-cli/brain"
           / "64a56354-581d-4618-8b99-bf515f6b920d/scratch")
OUTPUT = Path.home() / "git/loft/out/pairwise_continuum_2026_12_04/v12_wrapped_granite_bark"
GATE = ["agent-build", "--gpu", "--gpu-util", "50", "--max-wait", "10",
        "--max-minutes", "25", "Wrapped Continuum multi-bounce visual capture", "--"]
STUDY_SIZE = "1200x750"
HERO_SIZE = "1400x1400"


def study_frames(material):
    # Use one metre chart, camera and exposure on both sides of every vote.
    # The centered slab is also the old micro_studio study's coordinate origin.
    base = dict(width_m=.48, center_x=0, center_y=0, shape=0, rig=0, channel=0,
                original=0, variant=0, seed=1, samples=32)
    def shot(name, **live):
        return name, STUDY_SIZE, base | live

    for variant in range(2):
        for width in WINDOWS[material]:
            yield shot(f"slab-{variant}-{width}", variant=variant, width_m=width/1000)
    for variant in range(3):
        for rig in (0, 1):
            yield shot(f"studio-{variant}-{rig}", variant=variant, shape=1, rig=rig)
            if material == "bark":
                yield shot(f"trunk-{variant}-{rig}", variant=variant, shape=3, rig=rig)
    for seed in (2, 3):
        yield shot(f"history-{seed}", seed=seed)
    x, y = ANCHORS[material]
    for width in ZOOM:
        yield shot(f"zoom-{width}", width_m=width/1000, center_x=x, center_y=y)
    for channel in (1, 2, 3):
        yield shot(f"aov-{channel}", shape=1, channel=channel)
    for width in (96, 480, 1800):
        yield shot(f"old-{width}", original=1, width_m=width/1000)
    shape = 4 if material == "granite" else 3
    yield shot("old-form", original=1, shape=shape)
    if material == "granite":
        yield shot("new-form", shape=shape)
        yield shot("specimen", shape=2)
    yield "secondary", "384x240", base | dict(shape=1, channel=7)


def capture(work, material, group):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("GPU capture requires agent-build")
    folder = work / material / group
    folder.mkdir(parents=True, exist_ok=True)
    manifest = dict(frames={}, allocation=int(os.environ["AGENT_BUILD_GPU_PCT"]),
                    gate=subprocess.check_output(["agent-build", "--status"], text=True))
    scene = (MONOLITH if group == "monolith" else HERE) / f"{material}.loft"
    layout = json.loads(subprocess.check_output([TOOLS, "inspect", scene, "--json"]))
    bank = next(row for row in layout["gpu_tables"] if row["name"] == "ContinuumBank")
    manifest["bank_bytes"] = bank["capacity"] * bank["stride_bytes"]
    manifest["source_commit"] = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if group == "monolith":
        frames = [(f"hero-{v}", HERO_SIZE, dict(variant=v, seed=1, samples_per_pixel=96))
                  for v in range(3)]
    else:
        frames = study_frames(material)
    with server(scene, folder) as post:
        if group == "monolith":
            post("table", json.loads((MONOLITH / "strokes.json").read_text()))
        for name, size, live in frames:
            print(f"{material} {group} {name}", flush=True)
            frame = render(post, name, size, dict(live, audit_hdr=0))
            if name == "secondary":
                with Image.open(folder / "secondary.png") as im:
                    hist = im.convert("L").histogram()
                    covered = sum(hist[1:])
                    if not covered:
                        raise ValueError(f"No secondary geometry hits in {material} studio")
                    manifest["pixels_with_secondary_hits"] = covered
                    manifest["secondary_probe_pixels"] = im.width * im.height
            render(post, "audit", size, dict(live, audit_hdr=1))
            with Image.open(folder / "audit.png") as mask:
                if mask.size != tuple(map(int, size.split("x"))):
                    raise ValueError(f"Wrong audit dimensions for {name}")
                colors = mask.convert("RGB").getcolors(2)
                if not colors or any(c not in ((0, 0, 0), (255, 0, 255)) for _, c in colors):
                    raise ValueError(f"{name} did not produce a binary HDR audit")
                bad = sum(n for n, c in colors if c == (255, 0, 255))
                if bad:
                    raise ValueError(f"{material}/{name} has {bad} nonfinite HDR pixels")
                frame.update(nonfinite_hdr_pixels=bad, audited_pixels=mask.width * mask.height)
            manifest["frames"][name] = frame
        if material == "bark" and group == "studio":
            # Opposite parameterizations of exactly the same cylindrical point.
            # The shader multiplies the maximum color/normal/roughness error by 16.
            for v in range(3):
                render(post, "closure", "512x320", dict(shape=0, width_m=.18,
                       circumference_m=.65973446, variant=v, seed=1, channel=6, original=0, audit_hdr=0))
                with Image.open(folder / "closure.png") as im:
                    code = max(hi for _, hi in im.convert("RGB").getextrema())
                bound = (code + .5) / (255 * 16)
                manifest.setdefault("closure_error_bound", {})[v] = bound
                if bound >= .001:
                    raise ValueError(f"Finish {v} has a cylindrical chart mismatch of up to {bound:.6f}")
    (folder / "metrics.json").write_text(json.dumps(manifest, indent=2) + "\n")


def units(mm):
    return f"{mm//1000} m" if mm >= 6000 else f"{mm:,} mm"


def compose_material(work, out, material, scratch):
    def read(name, group="studio"):
        with Image.open(work / material / group / f"{name}.png") as im:
            return im.convert("RGB")
    def row(sheet, names, labels, height):
        sheet.row([read(name) for name in names], labels, height)

    title = "Granite" if material == "granite" else "Timber and bark"
    labels = FINISHES[material]
    hero = Sheet(1728, 3000, f"{title} on the Monolith",
                 "Loft Continuum  /  Three finishes in the multi-bounce HDR studio")
    portraits = [read(f"hero-{v}", "monolith") for v in range(3)]
    faces = [face_crop(im) for im in portraits]
    hero.row(portraits, labels, 536)
    hero.heading("Face and shoulder  ·  2.5×")
    hero.row(faces, labels, 536)
    hero.heading("Half Dome granodiorite" if material == "granite" else "Western red cedar")
    specimen = read("specimen" if material == "granite" else "trunk-0-0")
    with Image.open(scratch / PHOTOS[material]) as photo:
        # Half Dome's mineral labels reach the edge. Preserve the whole photograph.
        reference = ImageOps.pad(ImageOps.exif_transpose(photo).convert("RGB"), (815, 475),
                                 method=Image.Resampling.LANCZOS, color="#1c1c1a")
    hero.row([reference, specimen], ["Reference photograph", "Continuum specimen  /  Film Studio"], 475)
    hero.save(out / f"{material}_monolith_3way_v12.webp")

    individual = out / "individual"
    individual.mkdir(exist_ok=True)
    for v, label in enumerate(labels):
        prefix = f"{material}_{v}_{label.lower().replace(' ', '_')}"
        form = read(f"studio-{v}-0" if material == "granite" else f"trunk-{v}-0")
        for suffix, im in (("hero", portraits[v]), ("face", faces[v]), ("specimen", form)):
            im.save(individual / f"{prefix}_{suffix}.webp", "WEBP", quality=95, method=6)

    master = Sheet(2224, 7000, f"{title} across scales",
                   "Loft Continuum  /  Physical windows in rest-space metres")
    for v, label in enumerate(labels[:2]):
        master.heading(f"Multi-scale  ·  {label}")
        widths = WINDOWS[material]
        row(master, [f"slab-{v}-{w}" for w in widths], list(map(units, widths)), 260)
    master.heading("Seed variation  ·  480 mm")
    row(master, ["slab-0-480", "history-2", "history-3"], ["Seed 1", "Seed 2", "Seed 3"], 435)
    master.heading(f"Anchored zoom  ·  {labels[0]}")
    row(master, [f"zoom-{w}" for w in ZOOM], list(map(units, ZOOM)), 260)
    for rig, name in enumerate(("Film Studio", "Grazing Rake")):
        master.heading(f"Sphere and beveled block  ·  {name}")
        row(master, [f"studio-{v}-{rig}" for v in range(3)], labels, 435)
    master.heading(f"PBR breakdown  ·  {labels[0]}")
    row(master, ["aov-1", "aov-2", "aov-3", "studio-0-0"],
        ["Albedo", "World normal", "Roughness", "Beauty"], 326)
    if material == "bark":
        for rig, name in enumerate(("Film Studio", "Grazing Rake")):
            master.heading(f"Trunk cylinder  ·  {name}")
            row(master, [f"trunk-{v}-{rig}" for v in range(3)], labels, 435)
    master.save(out / f"{material}_continuum_master_v12.webp")

    pair = Sheet(2224, 1500, f"{labels[0]}  ·  Pairwise study",
                 "Film Studio  /  Identical geometry, camera, exposure and light samples")
    form = "Sphere" if material == "granite" else "Trunk cylinder"
    captions = ["96 mm", "480 mm", "1,800 mm", form]
    pair.heading("Original study")
    row(pair, ["old-96", "old-480", "old-1800", "old-form"], captions, 326)
    pair.heading("Wrapped Continuum")
    row(pair, ["slab-0-96", "slab-0-480", "slab-0-1800",
               "new-form" if material == "granite" else "trunk-0-0"], captions, 326)
    pair.save(out / f"{material}_old_vs_wrapped_pairwise.webp")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, help="Retain native PNGs and frame manifests")
    parser.add_argument("--scratch", type=Path, default=SCRATCH)
    parser.add_argument("--out", type=Path, default=OUTPUT)
    parser.add_argument("--compose-only", action="store_true")
    parser.add_argument("--batch", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="continuum-v12-") as tmp:
        work = (args.work or Path(tmp)).resolve()
        if args.batch:
            for material in FINISHES:
                for group in ("studio", "monolith"):
                    capture(work, material, group)
            return
        out = args.out.resolve()
        out.mkdir(parents=True, exist_ok=True)
        # Hold one allocation through the contiguous render batch. Each warm
        # server exits before its successor loads. Typesetting runs after release.
        if not args.compose_only:
            subprocess.run([*GATE, sys.executable, __file__, "--work", work, "--batch"],
                           check=True, env=dict(os.environ, WGPU_BACKEND="metal"))
        all_groups = {}
        for material in FINISHES:
            for group in ("studio", "monolith"):
                all_groups[f"{material}/{group}"] = json.loads(
                    (work / material / group / "metrics.json").read_text())
            compose_material(work, out, material, args.scratch)
        mirror = args.scratch / "continuum_granite_bark_sheet"
        mirror.mkdir(exist_ok=True, parents=True)
        for src in out.glob("*_continuum_master_v12.webp"):
            shutil.copyfile(src, mirror / src.name)
        frames = [f for g in all_groups.values() for f in g["frames"].values()]
        provenance = {}
        for path in sorted(out.rglob("*.webp")):
            with Image.open(path) as im:
                provenance[str(path.relative_to(out))] = dict(size=im.size, sha256=sha256(path.read_bytes()).hexdigest())
        report = dict(source_commit=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
                      groups=all_groups, audited_hdr_pixels=sum(f["audited_pixels"] for f in frames),
                      nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in frames), webp=provenance)
        (out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
