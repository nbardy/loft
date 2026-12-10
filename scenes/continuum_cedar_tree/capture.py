#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Capture the cedar study with a warm renderer, and assemble its archived evidence."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image, ImageChops, ImageOps

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "continuum_obsidian_sheet"))
from study_capture import Sheet, render, server

SCENE = HERE / "main.loft"
REF_CROP = (1810, 550, 2510, 1250)
SEED = 17
HERO_SIZE = "704x784"
DETAIL_SIZE = "688x688"
FINAL = {
    "hero": (HERO_SIZE, {}),
    "hero-rake": (HERO_SIZE, {"rig": 1}),
    "bark": (DETAIL_SIZE, {"view": 1, "rig": 1}),
    "end-grain": ("640x640", {"view": 2}),
    "forest": ("1120x800", {"view": 3, "rig": 2}),
}
DIAGNOSTICS = {
    "wood-cut": (HERO_SIZE, {"channel": 6}),
    "wood-base": (HERO_SIZE, {"channel": 6, "carve": 0}),
    "depth": (DETAIL_SIZE, {"view": 1, "channel": 5}),
    "base-depth": (DETAIL_SIZE, {"view": 1, "channel": 5, "carve": 0}),
    "shadow": (DETAIL_SIZE, {"view": 1, "channel": 7}),
    "base-shadow": (DETAIL_SIZE, {"view": 1, "channel": 7, "carve": 0}),
    "roughness": (DETAIL_SIZE, {"view": 1, "channel": 3}),
    "geometric-normal": (DETAIL_SIZE, {"view": 1, "channel": 8}),
    "seam": ("640x400", {"channel": 9}),
}


def capture_plan(preview):
    plan = {}
    for name, (size, overrides) in FINAL.items():
        if preview:
            width, height = map(int, size.split("x"))
            size = f"{width//2}x{height//2}"
        plan[name] = (size, overrides | {"samples": 4 if preview else 16, "linear_hdr": 1})
        plan[name + "-albedo"] = (size, overrides | {"channel": 1})
        plan[name + "-normal"] = (size, overrides | {"channel": 2})
    if not preview:
        plan.update(DIAGNOSTICS)
    return plan


class RetryReadback(RuntimeError):
    """A cleared target requires a fresh server before rendering more tiles."""


def render_frame(post, work, name, size, live):
    width, height = map(int, size.split("x"))
    # Tile watchdog recovery preserves the same film coordinates, primary
    # AA taps and path indices as the original invocation.
    tile_edge = 48 if live["rig"] == 2 and live["samples"] > 1 else 64 if live["samples"] > 1 else 112
    image = Image.new("RGBA", (width, height))
    folder = work / "tiles" / name
    folder.mkdir(parents=True, exist_ok=True)
    tiles = []

    def draw(x, y, edge):
        tile = dict(tile_x=x, tile_y=y, image_w=width, image_h=height)
        stem = folder / f"{x}-{y}-{edge}"
        pixels_path = stem.with_suffix(".png")
        metadata_path = stem.with_suffix(".json")
        split_path = stem.with_suffix(".split")
        if split_path.exists():
            half = edge // 2
            for j in (y, y + half):
                for i in (x, x + half):
                    if i < width and j < height:
                        draw(i, j, half)
            return
        box = (0, 0, min(edge, width - x), min(edge, height - y))
        cached = pixels_path.is_file() and metadata_path.is_file()
        readback = pixels_path if cached else work / "_tile.png"
        if cached:
            frame = json.loads(metadata_path.read_text())
        else:
            try:
                frame = render(post, "_tile", f"{edge}x{edge}", live | tile)
            except RuntimeError as error:
                if "unusable required timestamps" in str(error):
                    if edge % 2 == 0 and edge > 8:
                        split_path.touch()
                    raise RetryReadback(f"{name}: rejected timestamp at ({x}, {y}), {edge}px") from error
                raise RuntimeError(f"{name}: tile at ({x}, {y}) of {size}: {error}") from error
        with Image.open(readback) as pixels:
            crop = pixels.crop(box).convert("RGBA")
        # Transparent pixels can survive a native timestamp rejection or
        # appear with reused timing data. Check coverage before checkpointing.
        alpha = crop.getchannel("A").histogram()
        allowed = (127, 128, 255) if live["linear_hdr"] else (255,)
        if sum(alpha[i] for i in allowed) != crop.width * crop.height:
            if edge % 2 == 0 and edge > 8:
                split_path.touch()
            raise RetryReadback(f"{name}: cleared native pixels at ({x}, {y}), {edge}px")
        if not cached:
            readback.replace(pixels_path)
            write_json(metadata_path, frame)
        tiles.append(frame)
        image.paste(crop, (x, y))

    for y in range(0, height, tile_edge):
        for x in range(0, width, tile_edge):
            draw(x, y, tile_edge)
    image.save(work / f"{name}.png")
    return {"size": size, "live": live, "tiles": tiles}


def write_json(path, value):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(value, indent=2) + "\n")
    temporary.replace(path)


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
    jobs = {}
    for name, (size, overrides) in shots.items():
        if overrides.get("linear_hdr") and overrides.get("samples") == 16:
            for group in range(1, 5):
                jobs[f"{name}-group{group}"] = (size, overrides | {"path_group": group})
        else:
            jobs[name] = (size, overrides)
    todo = {name: shot for name, shot in jobs.items()
            if name not in frames or not (work / (name + ".png")).is_file()}
    if not todo:
        return
    batch = len(metadata["batches"])
    metadata["batches"].append({
        "allocation_pct": int(os.environ["AGENT_BUILD_GPU_PCT"]),
        "contention": subprocess.check_output(["agent-build", "--status"], text=True),
        "readback_restarts": [],
    })
    write_json(manifest, metadata)
    for restart in range(5):
        try:
            with server(SCENE, work) as post:
                while todo:
                    name = next(iter(todo))
                    size, overrides = todo[name]
                    print(name, flush=True)
                    # A warm server persists live parameters across all calls.
                    live = dict(view=0, rig=0, channel=0, carve=1, audit_hdr=0, linear_hdr=0,
                                path_group=0, samples=1, seed=SEED) | overrides
                    frames[name] = render_frame(post, work, name, size, live) | {"batch": batch}
                    write_json(manifest, metadata)
                    del todo[name]
            return
        except RetryReadback as error:
            print(f"{error}; restarting native server", flush=True)
            metadata["batches"][batch]["readback_restarts"].append(str(error))
            write_json(manifest, metadata)
            if restart == 4:
                raise


def compose(work, photo):
    renders = work.parent / "renders"
    renders.mkdir(parents=True, exist_ok=True)

    def read(name):
        with Image.open(work / (name + ".png")) as image:
            return image.convert("RGB")

    def sb(a):
        return np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)

    def image_array(image):
        return np.asarray(image, dtype=np.float32) / 255

    def grade(c):
        c = .47 * c
        film = np.clip(c * (2.51 * c + .03) / (c * (2.43 * c + .59) + .14), 0, 1)
        rgb = np.where(film <= .0031308, 12.92 * film, 1.055 * film ** (1 / 2.4) - .055)
        return Image.fromarray(np.rint(255 * rgb).astype(np.uint8))

    def clean(name, images):
        hdr = np.zeros((images[0].height, images[0].width, 3), dtype=np.float32)
        for image in images:
            companded = sb(image_array(image.convert("RGB")))
            if np.any(companded >= 1):
                raise ValueError(f"{name}: radiance encoding saturated")
            hdr += .125 * companded / (1 - companded)
        albedo = sb(image_array(read(name + "-albedo")))
        normal = image_array(read(name + "-normal"))
        filtered = filter_radiance(hdr, albedo, normal, demodulate=name != "forest")
        result = grade(filtered)
        # Preserve an unfiltered plate for independent evaluation of the finish.
        grade(hdr).save(work / f"{name}-raw-display.png")
        result.save(work / f"{name}-filtered.png")
        return result, {
            "linear_radiance_p99": float(np.percentile(hdr, 99)),
            "mean_absolute_filter_change_linear": float(np.mean(abs(hdr - filtered))),
        }

    metadata = json.loads((work / "capture.json").read_text())
    checks = {}
    beauties = {}
    filtration = {}
    for name in FINAL:
        images = []
        bad = None
        expected_size, expected_live = FINAL[name]
        for group in range(1, 5):
            key = f"{name}-group{group}"
            frame = metadata["frames"][key]
            live = frame["live"]
            controls = {"samples": 16, "linear_hdr": 1, "audit_hdr": 0, "path_group": group,
                        "view": 0, "rig": 0, "carve": 1, "channel": 0, "seed": SEED} | expected_live
            if frame["size"] != expected_size or live != controls:
                raise ValueError(f"{key}: final film doesn't match the 16-path plan")
            with Image.open(work / f"{key}.png") as image:
                images.append(image.convert("RGBA"))
                alpha = np.asarray(image.getchannel("A"))
            if np.any(~np.isin(alpha, [127, 128, 255])):
                raise ValueError(f"{key}: incomplete native readback")
            group_bad = alpha != 255
            bad = group_bad if bad is None else bad | group_bad
        mask = bad.astype(np.uint8) * 255
        Image.fromarray(np.stack((mask, np.zeros_like(mask), mask), axis=-1)).save(work / f"audit-{name}.png")
        checks[name] = {"pixels": int(bad.size), "nonfinite_hdr_pixels": int(bad.sum())}
        if not bad.any():
            beauties[name], filtration[name] = clean(name, images)

    depth_hist = read("depth").convert("L").histogram()
    removed = ImageChops.subtract(read("wood-base"), read("wood-cut")).convert("L")
    added = ImageChops.subtract(read("wood-cut"), read("wood-base")).convert("L")
    shadow_hist = read("shadow").convert("L").histogram()
    shadow_base_hist = read("base-shadow").convert("L").histogram()
    seam = read("seam")
    failures = [sum(c.histogram()[1:]) for c in seam.split()]
    # The rectangle is in the source JPEG grid, before EXIF orientation.
    with Image.open(photo) as source:
        orientation = source.getexif().get(274, 1)
        ref = ImageOps.exif_transpose(source.crop(REF_CROP)).convert("RGB")
    ref.save(work / "reference-crop.png")
    timings = {}
    for name, frame in metadata["frames"].items():
        gpu = [tile["gpu_ms"] for tile in frame["tiles"]]
        timings[name] = {"resolution": frame["size"], "live": frame["live"],
                         "tiles": len(gpu), "p95_gpu_ms_per_tile": float(np.percentile(gpu, 95)),
                         "timestamp_retries": sum(tile["timestamp_retries"] for tile in frame["tiles"])}
    metrics = {
        "engine": "multi_bounce_hdr",
        "paths_per_beauty_pixel": 16,
        "primary_rotated_grid_taps": 4,
        "transport_surface_vertices_max": 3,
        "seed": SEED,
        "reference": {"name": "Wright Park Arboretum Western red cedar (Thuja plicata)",
                      "path": str(photo), "sha256": sha256(photo.read_bytes()).hexdigest(),
                      "native_crop": list(REF_CROP), "exif_orientation": orientation},
        "capture": {"adapter": metadata["adapter"], "source_commit": metadata["source_commit"],
                    "batches": metadata["batches"], "frames": timings,
                    "timing_scope": "Shared Metal allocation, individual submitted tiles"},
        "hdr": {"audit_source": "per-pixel alpha of the exact four progressive HDR draws",
                "audit_masks": checks, "pixels": sum(a["pixels"] for a in checks.values()),
                "nonfinite_hdr_pixels": sum(a["nonfinite_hdr_pixels"] for a in checks.values())},
        "filtration": {"method": "albedo and normal guided linear HDR à trous",
                       "processing_commit": subprocess.check_output(
                           ["git", "rev-parse", "HEAD"], cwd=HERE, text=True).strip(),
                       "forest": "direct radiance, with first-pass detail retained in warm wood",
                       "frames": filtration},
        "full_turn_closure": {"pixels": seam.width * seam.height, "cut_threshold_m": .001,
                              "finish_threshold": .001, "normal_min_dot": .99999,
                              "cut_failures": failures[0], "finish_failures": failures[1],
                              "normal_failures": failures[2]},
        "recession": {"encoding_m": .040, "max_visible_m": .040 * max(i for i, n in enumerate(depth_hist) if n) / 255,
                      "pixels_at_least_12_mm": sum(depth_hist[77:]),
                      "base_nonzero_pixels": sum(read("base-depth").convert("L").histogram()[1:])},
        "hero_wood_silhouette": {"removed_pixels": sum(removed.histogram()[1:]),
                                 "added_pixels": sum(added.histogram()[1:]),
                                 "uncarved_pixels": read("wood-base").convert("L").histogram()[255]},
        "local_same_wood_shadows": {"ray_limit_m": .115, "carved_pixels": sum(shadow_hist[1:]),
                                    "uncarved_pixels": sum(shadow_base_hist[1:])},
    }
    write_json(renders / "metrics.json", metrics)
    if (metrics["hdr"]["nonfinite_hdr_pixels"] or any(failures)
            or not metrics["recession"]["pixels_at_least_12_mm"]
            or metrics["recession"]["base_nonzero_pixels"]
            or not metrics["hero_wood_silhouette"]["removed_pixels"]
            or metrics["local_same_wood_shadows"]["carved_pixels"] <= metrics["local_same_wood_shadows"]["uncarved_pixels"]):
        raise ValueError("One or more cedar gates failed; see metrics.json")

    sheet = Sheet(1506, 1740, "Western red cedar",
                  "Thuja plicata · lower bole, buttress roots and sawn timber · 16 spp")
    sheet.row([beauties["hero"], beauties["hero-rake"]],
              ["Film Studio", "Grazing Rake"], 784)
    sheet.heading("Torn bark and sawn timber")
    sheet.row([beauties["bark"], ref, beauties["end-grain"]],
              ["Grazing-rake detail", "Wright Park Arboretum", "Sawn branch collar"], 454)
    sheet.save(renders / "cedar_aaa_16spp_hero_sheet.webp")
    beauties["forest"].save(renders / "cedar_pnw_forest_mood.webp", "WEBP", quality=95, method=6)


def filter_radiance(hdr, albedo, normal, *, demodulate):
    # Demodulate by diffuse colour so the filter can share incident light
    # across adjacent fibres without averaging away the pigment in the rings.
    # Air contributes additive radiance in the forest. Reapplying a
    # surface-only albedo there would bring distant pigment through fog.
    chroma = np.maximum(albedo, .040) if demodulate else 1.
    source = hdr / chroma
    light = source
    h, w = hdr.shape[:2]
    for step in (1, 2, 4, 8):
        pad_a = np.pad(albedo, ((step, step), (step, step), (0, 0)), mode="edge")
        pad_n = np.pad(normal, ((step, step), (step, step), (0, 0)), mode="edge")
        pad_l = np.pad(light, ((step, step), (step, step), (0, 0)), mode="edge")
        total = light.copy()
        weight = np.ones((h, w, 1), dtype=np.float32)
        for y, x in ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)):
            row, col = step * (1 + y), step * (1 + x)
            region = np.s_[row:row + h, col:col + w]
            da = np.sum((pad_a[region] - albedo) ** 2, axis=2, keepdims=True)
            dn = np.sum((pad_n[region] - normal) ** 2, axis=2, keepdims=True)
            other = pad_l[region]
            dl = np.mean(abs(other - light) / (.25 + other + light), axis=2, keepdims=True)
            affinity = np.exp(-94 * da - 64 * dn - (1.5 if step == 1 else 5) * dl)
            affinity *= .20 if x and y else .34
            total += other * affinity
            weight += affinity
        candidate = total / weight
        if step == 1:
            fine = candidate
        if step >= 4:
            # Large passes are for the sweep and smooth air. Keep isolated
            # edge relief from being imported across a chain of small steps.
            blend = .72 * np.clip((weight - 1.) / 1.45, 0, 1)
            light = light + blend * (candidate - light)
        else:
            light = candidate
    if not demodulate:
        # The finest filtered radiance retains the sawn rings. Selecting by
        # warm wood pigment keeps this pass from returning noise to the mist.
        warm_wood = np.clip((albedo[..., :1] - albedo[..., 1:2] - .032) / .055, 0., 1.)
        light = light + .86 * warm_wood * (fine - light)
    return light * chroma


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("preview", "capture", "compose"))
    parser.add_argument("work", type=Path)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--only", nargs="+", help="capture selected frames from the plan")
    args = parser.parse_args()
    if args.mode in ("preview", "capture"):
        plan = capture_plan(preview=args.mode == "preview")
        if args.only:
            unknown = set(args.only) - plan.keys()
            if unknown:
                parser.error(f"unknown frames: {', '.join(sorted(unknown))}")
            plan = {name: plan[name] for name in args.only}
        capture(args.work, plan)
    else:
        if args.reference is None:
            parser.error("compose requires --reference")
        compose(args.work, args.reference)


if __name__ == "__main__":
    main()
