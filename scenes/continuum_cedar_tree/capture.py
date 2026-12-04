#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Capture the cedar study with a warm renderer, and assemble its archived evidence."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys

from PIL import Image, ImageChops, ImageOps

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "continuum_obsidian_sheet"))
from study_capture import Sheet, render, server

SCENE = HERE / "main.loft"
REF_CROP = (1810, 550, 2510, 1250)
SEED = 17
HERO_SIZE = "880x980"
DETAIL_SIZE = "800x800"
FINAL = {
    "hero": (HERO_SIZE, {"samples": 32}),
    "hero-rake": (HERO_SIZE, {"rig": 1, "samples": 32}),
    "bark": (DETAIL_SIZE, {"view": 1, "rig": 1, "samples": 32}),
    "end-grain": (DETAIL_SIZE, {"view": 2, "samples": 32}),
}
DIAGNOSTICS = {
    "clay-cut": (HERO_SIZE, {"channel": 4, "samples": 24}),
    "clay-base": (HERO_SIZE, {"channel": 4, "samples": 24, "carve": 0}),
    "wood-cut": (HERO_SIZE, {"channel": 6}),
    "wood-base": (HERO_SIZE, {"channel": 6, "carve": 0}),
    "albedo": (DETAIL_SIZE, {"view": 1, "channel": 1}),
    "normal": (DETAIL_SIZE, {"view": 1, "channel": 2}),
    "roughness": (DETAIL_SIZE, {"view": 1, "channel": 3}),
    "depth": (DETAIL_SIZE, {"view": 1, "channel": 5}),
    "base-depth": (DETAIL_SIZE, {"view": 1, "channel": 5, "carve": 0}),
    "shadow": (DETAIL_SIZE, {"view": 1, "channel": 7}),
    "base-shadow": (DETAIL_SIZE, {"view": 1, "channel": 7, "carve": 0}),
    "geometric-normal": (DETAIL_SIZE, {"view": 1, "channel": 8}),
    "seam": ("640x400", {"channel": 9}),
}


def capture_plan(preview):
    # Clay is the first gate in either batch. Pair each plate with its
    # audit so the checkpoint preserves matching evidence after an exit.
    shots = {key: DIAGNOSTICS[key] for key in ("clay-base", "clay-cut")} | FINAL | DIAGNOSTICS
    if preview:
        branch = {"end-grain": shots.pop("end-grain")}
        shots = {key: shots.pop(key) for key in ("clay-base", "clay-cut")} | branch | shots
        sizes = {HERO_SIZE: "510x568", DETAIL_SIZE: "560x560"}
        shots = {name: (sizes.get(size, size), overrides | {
            "samples": min(4, overrides.get("samples", 1)),
        }) for name, (size, overrides) in shots.items()}
    plan = {}
    for name, (size, overridden) in shots.items():
        plan[name] = (size, overridden)
        if name != "seam":
            plan["audit-" + name] = (size, overridden | {"audit_hdr": 1})
    return plan


def render_frame(post, work, name, size, live):
    width, height = map(int, size.split("x"))
    # The Metal watchdog limits a single command buffer. Keep CPU assembly
    # lossless and preserve the full-size film, including pixel RNG indices.
    tile_edge = 64 if live["samples"] > 1 else 112
    # The branch-audit failure completed as four 32 px tiles with the
    # original parent rays. Use that submission size on a direct replay.
    if live["samples"] > 4 or (live["view"] == 2 and live["audit_hdr"]):
        tile_edge = 32
    tile_size = f"{tile_edge}x{tile_edge}"
    image = Image.new("RGB", (width, height))
    folder = work / "tiles" / name
    folder.mkdir(parents=True, exist_ok=True)
    tiles = []
    for y in range(0, height, tile_edge):
        for x in range(0, width, tile_edge):
            tile = dict(tile_x=x, tile_y=y, image_w=width, image_h=height)
            stem = folder / f"{x}-{y}"
            pixels_path = stem.with_suffix(".png")
            metadata_path = stem.with_suffix(".json")
            if pixels_path.is_file() and metadata_path.is_file():
                frame = json.loads(metadata_path.read_text())
            else:
                try:
                    frame = render(post, "_tile", tile_size, live | tile)
                except RuntimeError as error:
                    raise RuntimeError(f"{name}: tile at ({x}, {y}) of {size}: {error}") from error
                (work / "_tile.png").replace(pixels_path)
                checkpoint = metadata_path.with_suffix(".tmp")
                checkpoint.write_text(json.dumps(frame))
                checkpoint.replace(metadata_path)
            tiles.append(frame)
            # Keep the same GPU pipeline for edge tiles. Drop padding on
            # the CPU; the shader returns before tracing beyond the film.
            box = (0, 0, min(tile_edge, width - x), min(tile_edge, height - y))
            with Image.open(pixels_path) as pixels:
                image.paste(pixels.crop(box).convert("RGB"), (x, y))
    image.save(work / f"{name}.png")
    return {"size": size, "live": live, "tiles": tiles}


def capture(work, shots):
    work.mkdir(parents=True, exist_ok=True)
    manifest = work / "capture.json"
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=HERE, text=True).strip()
    metadata = json.loads(manifest.read_text()) if manifest.is_file() else {
        "adapter": subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
                   + " / Metal" if sys.platform == "darwin" else sys.platform,
        "source_commit": revision,
        "frames": {},
        "batches": [],
    }
    if metadata["source_commit"] != revision:
        raise ValueError("Capture directory belongs to a different revision; use a new one")
    frames = metadata["frames"]
    todo = {name: shot for name, shot in shots.items() if name not in frames or not (work / (name + ".png")).is_file()}
    if not todo:
        return
    batch = len(metadata["batches"])
    metadata["batches"].append({
        "allocation_pct": int(os.environ["AGENT_BUILD_GPU_PCT"]),
        "contention": subprocess.check_output(["agent-build", "--status"], text=True),
    })
    manifest.write_text(json.dumps(metadata, indent=2) + "\n")
    with server(SCENE, work) as post:
        for name, (size, overrides) in todo.items():
            print(name, flush=True)
            # Graphics and audit requests assign every live parameter; Loft
            # carries these values over when a later request omits a key.
            live = dict(view=0, rig=0, channel=0, carve=1, audit_hdr=0, samples=1, seed=SEED) | overrides
            frames[name] = render_frame(post, work, name, size, live) | {"batch": batch}
            # Keep completed captures if the scheduler ends a shared batch.
            checkpoint = manifest.with_suffix(".tmp")
            checkpoint.write_text(json.dumps(metadata, indent=2) + "\n")
            checkpoint.replace(manifest)


def compose(work, photo):
    renders = work.parent / "renders"
    renders.mkdir(parents=True, exist_ok=True)

    def read(name):
        with Image.open(work / (name + ".png")) as image:
            return image.convert("RGB")

    # The Wave 1.5 rectangle is in JPEG pixel coordinates. Crop first,
    # then apply the photograph's EXIF orientation exactly once.
    with Image.open(photo) as source:
        orientation = source.getexif().get(274, 1)
        ref = ImageOps.exif_transpose(source.crop(REF_CROP)).convert("RGB")
    ref.save(work / "reference-crop.png")
    sheet = Sheet(1858, 2400, "Western red cedar",
                  "Lower bole, buttress roots and sawn timber · Multi-bounce HDR")
    sheet.row([read("hero"), read("hero-rake")],
              ["Film Studio · lower bole and cut stump", "Grazing Rake · matched camera"], 980)
    sheet.heading("Bark and exposed wood")
    sheet.row([read("bark"), ref, read("end-grain")],
              ["Carved cedar · grazing key", "Wright Park Arboretum · reference photograph",
               "Sawn branch · heartwood and sapwood"], 580)
    sheet.save(renders / "cedar_tree_hero_sheet.webp")

    depth = read("depth").convert("L")
    depth_hist = depth.histogram()
    removed = ImageChops.subtract(read("wood-base"), read("wood-cut")).convert("L")
    added = ImageChops.subtract(read("wood-cut"), read("wood-base")).convert("L")
    shadow_hist = read("shadow").convert("L").histogram()
    shadow_base_hist = read("base-shadow").convert("L").histogram()
    seam = read("seam")
    failures = [sum(c.histogram()[1:]) for c in seam.split()]
    checks = {}
    for name in (*FINAL, *DIAGNOSTICS):
        if name == "seam":
            continue
        audit = read("audit-" + name)
        if audit.size != read(name).size:
            raise ValueError(f"Audit resolution mismatch for {name}")
        colors = audit.getcolors(3)
        if not colors or any(c not in ((0, 0, 0), (255, 0, 255)) for _, c in colors):
            raise ValueError(f"Invalid audit colors for {name}")
        checks[name] = {"pixels": audit.width * audit.height,
                        "nonfinite_hdr_pixels": sum(n for n, c in colors if c == (255, 0, 255))}
    metrics = {
        "engine": "multi_bounce_hdr",
        "transport_surface_vertices": 3,
        "seed": SEED,
        "reference": {"name": "Wright Park Arboretum Western red cedar (Thuja plicata)",
                      "path": str(photo), "sha256": sha256(photo.read_bytes()).hexdigest(),
                      "native_crop": list(REF_CROP), "exif_orientation": orientation},
        "capture": json.loads((work / "capture.json").read_text()),
        "hdr": {"audit_masks": checks, "pixels": sum(a["pixels"] for a in checks.values()),
                "nonfinite_hdr_pixels": sum(a["nonfinite_hdr_pixels"] for a in checks.values())},
        "full_turn_closure": {"pixels": seam.width * seam.height, "cut_threshold_m": .001,
                              "finish_threshold": .001, "normal_min_dot": .99999,
                              "cut_failures": failures[0], "finish_failures": failures[1],
                              "normal_failures": failures[2]},
        "recession": {"encoding_m": .038, "max_visible_m": .038 * max(i for i, n in enumerate(depth_hist) if n) / 255,
                      "pixels_at_least_12_mm": sum(depth_hist[81:]),
                      "base_nonzero_pixels": sum(read("base-depth").convert("L").histogram()[1:])},
        "hero_wood_silhouette": {"removed_pixels": sum(removed.histogram()[1:]),
                                 "added_pixels": sum(added.histogram()[1:]),
                                 "uncarved_pixels": read("wood-base").convert("L").histogram()[255]},
        "local_same_wood_shadows": {"ray_limit_m": .115, "carved_pixels": sum(shadow_hist[1:]),
                                    "uncarved_pixels": sum(shadow_base_hist[1:])},
    }
    aov = Sheet(1858, 2600, "What the cuts change",
                "Locked cameras · B + H carved roots, bark and branch · Lossless masks used for measurement")
    aov.row([read("clay-base"), read("clay-cut"), ImageOps.colorize(removed, "#1c2925", "#e1a968")],
            ["Clay · base field", "Clay · carved field", "Silhouette removed by carving"], 620)
    aov.heading("Grazing-rake bark detail")
    aov.row([read("bark"), read("depth"), read("shadow")],
            ["Beauty", "Recession · 0–38 mm", "Near-field wood self-shadow · binary"], 580)
    aov.row([read("albedo"), read("geometric-normal"), read("normal"), read("roughness")],
            ["Albedo", "Geometric normal", "Shading normal", "Roughness"], 430)
    aov.save(renders / "cedar_volume_carved_aov.webp")
    (renders / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    if (metrics["hdr"]["nonfinite_hdr_pixels"] or any(failures)
            or not metrics["recession"]["pixels_at_least_12_mm"]
            or metrics["recession"]["base_nonzero_pixels"]
            or not metrics["hero_wood_silhouette"]["removed_pixels"]
            or metrics["local_same_wood_shadows"]["carved_pixels"] <= metrics["local_same_wood_shadows"]["uncarved_pixels"]):
        raise ValueError("One or more cedar gates failed; see metrics.json")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("preview", "capture", "compose"))
    parser.add_argument("work", type=Path)
    parser.add_argument("--reference", type=Path)
    args = parser.parse_args()
    if args.mode in ("preview", "capture"):
        capture(args.work, capture_plan(preview=args.mode == "preview"))
    else:
        if args.reference is None:
            parser.error("compose requires --reference")
        compose(args.work, args.reference)


if __name__ == "__main__":
    main()
