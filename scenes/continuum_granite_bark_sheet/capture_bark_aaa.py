#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Capture the cedar rollout with warmed Loft binaries and compose its voting plates."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageOps

from capture import FINISHES, HERO_SIZE, MONOLITH, PHOTOS, SCRATCH, STUDY_SIZE, Sheet, TOOLS
from capture import face_crop

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BASELINE_COMMIT = "2747f5ab55f2907effa19272b147ae62ae19da31"
REQUIRED_SEAM_ERROR = .0002
SEAM_SCALE = 512
HERO_SETTINGS = dict(seed=1, samples_per_pixel=32)
STUDIO_SETTINGS = dict(seed=1, variant=0, width_m=.48, shape=0, rig=0, channel=0,
                       center_x=0, center_y=0, circumference_m=0, original=0, samples=32)
SOURCES = (
    "stdlib/materials/continuum_bark.loft",
    "stdlib/materials/continuum_bark.wgsl",
    "stdlib/materials/bark_observation.wgsl",
    "stdlib/textures/bark_wood_study.wgsl",
    "stdlib/textures/study_observation.wgsl",
    "scenes/monolith_golem/bark.loft",
    "scenes/monolith_golem/bark_part.wgsl",
    "scenes/continuum_granite_bark_sheet/bark.loft",
    "scenes/continuum_granite_bark_sheet/bark_view.wgsl",
)


def studio_frames(group):
    if group == "forms":
        for finish in range(3):
            yield f"trunk-{finish}-film", dict(shape=3, variant=finish)
        yield "trunk-rake", dict(shape=3, rig=1)
        yield "sphere-film", dict(shape=1)
        yield "sphere-rake", dict(shape=1, rig=1)
        for channel, name in enumerate(("albedo", "normal", "roughness"), 1):
            yield name, dict(shape=1, channel=channel)
        return

    for mm in (12, 96, 480, 1800, 6000):
        yield f"scale-{mm}", dict(width_m=mm / 1000)
    for seed in (2, 3):
        yield f"seed-{seed}", dict(seed=seed)
    for mm in (1800, 480, 96, 24, 6):
        yield f"zoom-{mm}", dict(width_m=mm / 1000, center_x=.023, center_y=-.041)
    # Alongside the beauty spectrum, isolate growth recurrence from the light rig.
    for mm in (480, 1800):
        yield f"slab-albedo-{mm}", dict(width_m=mm / 1000, channel=1)


def rgb(path):
    with Image.open(path) as source:
        return source.convert("RGB")


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")


def audit(folder, name, size):
    with Image.open(folder / f"audit-{name}.png") as source:
        colors = source.convert("RGB").getcolors(2)
        if source.size != tuple(map(int, size.split("x"))) or not colors:
            raise ValueError(f"{name}: malformed HDR audit")
        if any(color not in ((0, 0, 0), (255, 0, 255)) for _, color in colors):
            raise ValueError(f"{name}: expected black/magenta HDR audit")
        count = sum(n for n, color in colors if color == (255, 0, 255))
        return dict(audited_pixels=source.width * source.height, nonfinite_hdr_pixels=count)


def closure_probes():
    # Compare equivalent charts over the full turn, including u = 0 and the
    # centered chart's branch cut. Compensating for swapchain transfer gives
    # an integer round(255*gain*error). Preserve the half-code error bound.
    for seed in (1, 2, 3):
        for center_y, width in ((0, .18), (.19, .72)):
            name = f"closure-{seed}-{width:g}"
            live = STUDIO_SETTINGS | dict(seed=seed, center_y=center_y, width_m=width,
                                         circumference_m=.65973446, seam_gain=SEAM_SCALE,
                                         channel=6, audit_hdr=0)
            yield name, "1024x640", live


def capture_graph(folder, scene, frames, probes, tables):
    # The native graph loads only its Beauty pipeline. Its session still
    # shares loaded geometry and both donor banks between the frames.
    steps = []
    for name, size, live in (*frames, *probes):
        args = dict(size=size, t=7.31, live=dict(live, audit_hdr=0))
        if tables:
            args["tables"] = tables
        steps.append(dict(id=name, tool="render", args=args))
        if not name.startswith("closure-"):
            audit_args = dict(args, live=dict(live, audit_hdr=1))
            steps.append(dict(id="audit-" + name, tool="render", args=audit_args))
    graph = folder / "capture_graph.json"
    write_json(graph, dict(scene=str(scene), out_dir=str(folder), steps=steps))
    subprocess.run([TOOLS, "run", graph], check=True, cwd=ROOT)
    report = json.loads((folder / "report.json").read_text())
    result = {}
    for step in report["steps"]:
        info = step["metrics"]
        if step["status"] != "ok" or any("live param" in w for w in info.get("warnings", [])):
            raise ValueError(step)
        result[step["id"]] = info
    return result


def capture_group(work, group):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Native capture requires an agent-build GPU allocation")
    folder = work / group
    folder.mkdir(parents=True, exist_ok=True)
    monolith = group == "monolith"
    scene = (MONOLITH if monolith else HERE) / "bark.loft"
    layout = json.loads(subprocess.check_output([TOOLS, "inspect", scene, "--json"]))
    bank = next(table for table in layout["gpu_tables"] if table["name"] == "ContinuumBank")
    manifest = dict(
        source_commit=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        source_hashes={name: sha256((ROOT / name).read_bytes()).hexdigest() for name in SOURCES},
        scene=str(scene.relative_to(ROOT)),
        bank_bytes=bank["capacity"] * bank["stride_bytes"],
        backend=os.environ.get("WGPU_BACKEND"),
        gpu_allocation_percent=int(os.environ["AGENT_BUILD_GPU_PCT"]),
        shared_gate_status=subprocess.check_output(["agent-build", "--status"], text=True),
        frames={},
    )
    tables = {}
    if monolith:
        strokes = json.loads((MONOLITH / "strokes.json").read_text())
        tables = {strokes["table"]: strokes["rows"]}
        frames = [(f"hero-{finish}", HERO_SIZE, HERO_SETTINGS | dict(variant=finish)) for finish in range(3)]
    else:
        frames = [(name, STUDY_SIZE, STUDIO_SETTINGS | settings) for name, settings in studio_frames(group)]
    probes = list(closure_probes()) if group == "scales" else []
    results = capture_graph(folder, scene, frames, probes, tables)
    for name, size, live in frames:
        frame = dict(results[name], size=size, live=dict(live, audit_hdr=0))
        frame.update(audit(folder, name, size))
        if frame["nonfinite_hdr_pixels"]:
            raise ValueError(f"{name}: {frame['nonfinite_hdr_pixels']} nonfinite HDR pixels")
        manifest["frames"][name] = frame
    if probes:
        manifest["closure"] = {}
        for name, size, live in probes:
            code = max(hi for _, hi in rgb(folder / f"{name}.png").getextrema())
            manifest["closure"][name] = dict(results[name], size=size, live=live, peak_srgb_code=code,
                                              max_error_upper_bound=(code + .5) / (255 * SEAM_SCALE))
    write_json(folder / "metrics.json", manifest)


def source_luma(image):
    srgb = np.asarray(image, dtype=np.float64) / 255
    linear = np.where(srgb <= .04045, srgb / 12.92, ((srgb + .055) / 1.055) ** 2.4)
    return linear @ np.array([.2126, .7152, .0722])


def spectral_metrics(picture, width_m):
    # Inspect an interior Hann-windowed crop at the render's physical pitch.
    margin = 32
    luma = source_luma(picture)[margin:-margin, margin:-margin]
    h, w = luma.shape
    pitch = width_m / picture.width
    window = np.hanning(h)[:, None] * np.hanning(w)
    data = (luma - np.average(luma, weights=window)) * window
    power = abs(np.fft.rfft2(data)) ** 2
    # Four orthogonal sine tapers distinguish a coherent line from the
    # expected extremes of a single noisy periodogram. Score meso power
    # separately with the standard interior Hann window.
    taps_y = np.pi * np.arange(1, h + 1) / (h + 1)
    taps_x = np.pi * np.arange(1, w + 1) / (w + 1)
    stable_power = np.zeros_like(power)
    for yy, xx in ((1, 1), (1, 2), (2, 1), (2, 2)):
        taper = np.sin(yy * taps_y[:, None]) * np.sin(xx * taps_x)
        centered = luma - np.average(luma, weights=taper ** 2)
        stable_power += abs(np.fft.rfft2(centered * taper)) ** 2
    x, y = np.meshgrid(np.fft.rfftfreq(w, pitch), np.fft.fftfreq(h, pitch))
    radius = np.hypot(x, y)
    band = (radius >= 1 / .250) & (radius <= 1 / .030)
    neighborhood = radius < 1.22 / .030 + 2 / (w * pitch)
    near_r, near_x, near_y, near_power = (v[neighborhood] for v in (radius, x, y, stable_power))
    # Compare a peak with the neighboring bins at comparable wavelengths.
    # Compare along the local direction when enough independent bins fit.
    peaks = []
    for row, col in zip(*np.nonzero(band), strict=True):
        r = radius[row, col]
        skirt = 2 / (w * pitch)
        is_neighbor = ((abs(near_r - r) <= max(.22 * r, skirt))
                       & (np.hypot(near_x - x[row, col], near_y - y[row, col]) > skirt)
                       & (np.hypot(near_x + x[row, col], near_y + y[row, col]) > skirt)
                       & (near_r != 0))
        same_band = is_neighbor & (abs(near_x*x[row, col] + near_y*y[row, col]) >= .88*r*near_r)
        if np.count_nonzero(same_band) >= 8:
            is_neighbor = same_band
        background = np.median(near_power[is_neighbor])
        if background > 0:
            peaks.append((float(stable_power[row, col] / background), float(r)))
    peak_ratio, peak_frequency = max(peaks)
    mirror = np.full_like(power, 2)
    mirror[:, 0] = 1
    mirror[:, -1] = 1
    # Lag evidence is separate from the spectral test. Each overlap uses its
    # own mean and RMS, so the Hann taper cannot suppress a repeated landmark.
    lags = {}
    for mm in (87, 151, 241, 440, 1024):
        d = round(mm / (pitch * 1000))
        overlaps = {}
        if d < w * .8:
            overlaps["u"] = (luma[:, d:], luma[:, :-d])
        if d < h * .8:
            overlaps["v"] = (luma[d:], luma[:-d])
        lags[str(mm)] = {axis: float(np.corrcoef(a.ravel(), b.ravel())[0, 1])
                          for axis, (a, b) in overlaps.items()}
    return dict(mm_per_pixel=pitch * 1000, crop_px=[margin, margin, picture.width-margin, picture.height-margin],
                meso_energy_fraction=float(np.sum((power * mirror)[band]) / np.sum(power * mirror)),
                strongest_peak_power_over_neighbor_median=peak_ratio,
                strongest_peak_wavelength_mm=1000 / peak_frequency,
                nominal_lag_correlations=lags)


def image_hash(path):
    return dict(size=list(rgb(path).size), sha256=sha256(path.read_bytes()).hexdigest())


def compose(work, baseline, reference, out):
    out.mkdir(parents=True, exist_ok=True)
    manifests = {group: json.loads((work / group / "metrics.json").read_text())
                 for group in ("monolith", "forms", "scales")}
    material_sources = [name for name in SOURCES if name.startswith("stdlib/")]
    if any(len({m["source_hashes"][name] for m in manifests.values()}) != 1 for name in material_sources):
        raise ValueError("Capture groups used different revisions of the bark material")
    old = json.loads((baseline / "metrics.json").read_text())
    if old["source_commit"] != BASELINE_COMMIT:
        raise ValueError("Expected the original v1.2 wrapped bark capture")

    def read(group, name):
        return rgb(work / group / f"{name}.png")

    heroes = [read("monolith", f"hero-{index}") for index in range(3)]
    trunks = [read("forms", f"trunk-{index}-film") for index in range(3)]
    prefix = "bark_0_old-growth_cedar_bark"
    old_hero_path = baseline / "individual" / f"{prefix}_hero.webp"
    old_trunk_path = baseline / "individual" / f"{prefix}_specimen.webp"
    old_hero, old_trunk = rgb(old_hero_path), rgb(old_trunk_path)
    if old_hero.size != heroes[0].size or old_trunk.size != trunks[0].size:
        raise ValueError("Pairwise inputs must match the original capture dimensions")
    old_hero_record = old["groups"]["bark/monolith"]["frames"]["hero-0"]
    old_trunk_record = old["groups"]["bark/studio"]["frames"]["trunk-0-0"]
    for prior, current in ((old_hero_record, manifests["monolith"]["frames"]["hero-0"]),
                           (old_trunk_record, manifests["forms"]["frames"]["trunk-0-film"])):
        if any(current["live"].get(key) != value for key, value in prior["live"].items()):
            raise ValueError("Pairwise live overrides differ from v1.2")

    with Image.open(reference) as source:
        photo = ImageOps.exif_transpose(source).convert("RGB")
    pair = Sheet(1718, 3000, "Old-growth cedar bark",
                 "Loft Continuum   /   Matched Film Studio captures")
    labels = ("v1.2   /   Wrapped cedar", "AAA   /   Weathered cedar")
    pair.heading("Monolith hero")
    pair.row([old_hero, heroes[0]], labels, 810)
    pair.heading("Face and shoulder   ·   2.5×")
    pair.row([face_crop(old_hero), face_crop(heroes[0])], labels, 810)
    pair.heading("Trunk cylinder")
    pair.row([old_trunk, trunks[0]], labels, 506)
    pair_path = out / "bark_aaa_vs_v12_pairwise.webp"
    pair.save(pair_path)

    finish_labels = FINISHES["bark"]
    three = Sheet(1728, 3100, "Timber and bark on the Monolith",
                  "Loft Continuum   /   Three finishes in the multi-bounce HDR studio")
    three.row(heroes, finish_labels, 538)
    three.heading("Face and shoulder   ·   2.5×")
    three.row([face_crop(im) for im in heroes], finish_labels, 538)
    three.heading("Trunk cylinders")
    three.row(trunks, finish_labels, 336)
    three.heading("Western red cedar")
    three.row([photo, read("forms", "trunk-rake")],
              ["Reference photograph", "Old-growth cedar   /   Grazing Rake"], 507)
    three_path = out / "bark_monolith_3way_aaa.webp"
    three.save(three_path)

    study = Sheet(2224, 4300, "Old-growth cedar across scales",
                  "Loft Continuum   /   Film Studio and Grazing Rake")
    study.heading("Physical scale")
    study.row([read("scales", f"scale-{mm}") for mm in (12, 96, 480, 1800, 6000)],
              ["12 mm", "96 mm", "480 mm", "1,800 mm", "6 m"], 260)
    study.heading("Seed variation   ·   480 mm")
    study.row([read("scales", name) for name in ("scale-480", "seed-2", "seed-3")],
              [f"Seed {seed}" for seed in (1, 2, 3)], 440)
    study.heading("Anchored zoom")
    study.row([read("scales", f"zoom-{mm}") for mm in (1800, 480, 96, 24, 6)],
              ["1,800 mm", "480 mm", "96 mm", "24 mm", "6 mm"], 260)
    study.heading("Sphere, beveled block and trunk")
    forms = ("sphere-film", "sphere-rake", "trunk-0-film", "trunk-rake")
    study.row([read("forms", name) for name in forms],
              ["Film Studio", "Grazing Rake", "Film Studio", "Grazing Rake"], 326)
    study.heading("PBR channels")
    study.row([read("forms", name) for name in ("albedo", "normal", "roughness", "sphere-film")],
              ["Albedo", "World normal", "Roughness", "Beauty"], 326)
    study.heading("Western red cedar")
    study.row([photo, read("scales", "scale-480")],
              ["Reference photograph", "480 mm   /   Film Studio"], 665)
    study_path = out / "bark_aaa_material_study.webp"
    study.save(study_path)

    target_box = (728, 350, 889, 466)  # Forehead, above the emissive sockets.
    a, b = (float(np.median(source_luma(im.crop(target_box)))) for im in (old_hero, heroes[0]))
    closure = max(f["max_error_upper_bound"] for f in manifests["scales"]["closure"].values())
    audit_frames = [f for group in manifests.values() for f in group["frames"].values()]
    report = dict(
        comparison="Matched v1.2 archived Film Studio exports and new native Metal captures",
        baseline=dict(commit=BASELINE_COMMIT, inputs=dict(hero=image_hash(old_hero_path), trunk=image_hash(old_trunk_path)),
                      archived_audits=dict(hero=old_hero_record["nonfinite_hdr_pixels"],
                                           trunk=old_trunk_record["nonfinite_hdr_pixels"])),
        groups=manifests,
        face_forehead=dict(crop_px=target_box, v12_median_display_linear_luma=a,
                           aaa_median_display_linear_luma=b, relative_change=b / a - 1),
        anti_repetition={str(mm): {
            "beauty": spectral_metrics(read("scales", f"scale-{mm}"), mm / 1000),
            "albedo": spectral_metrics(read("scales", f"slab-albedo-{mm}"), mm / 1000),
        } for mm in (480, 1800)},
        spectrum_method="Hann-windowed meso energy; four-sine-taper recurrence peaks, 30–250 mm",
        seam_error_upper_bound=closure,
        seam_error_threshold=REQUIRED_SEAM_ERROR,
        audited_hdr_pixels=sum(f["audited_pixels"] for f in audit_frames),
        nonfinite_hdr_pixels=sum(f["nonfinite_hdr_pixels"] for f in audit_frames),
        webp={path.name: image_hash(path) for path in (pair_path, three_path, study_path)},
    )
    write_json(out / "metrics.json", report)
    if closure >= REQUIRED_SEAM_ERROR:
        raise ValueError(f"Cylindrical closure bound {closure:.7f} exceeds {REQUIRED_SEAM_ERROR}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=("monolith", "forms", "scales", "compose"))
    parser.add_argument("--work", type=Path, required=True, help="Directory for native PNGs and capture manifests")
    parser.add_argument("--out", type=Path, help="Directory for final WebP plates and metrics")
    parser.add_argument("--reference", type=Path, default=SCRATCH / PHOTOS["bark"])
    parser.add_argument("--baseline", type=Path, default=Path.home() /
                        "git/loft/out/pairwise_continuum_2026_12_04/v12_wrapped_granite_bark")
    args = parser.parse_args()
    if args.group == "compose":
        if args.out is None:
            parser.error("compose requires --out")
        compose(args.work.resolve(), args.baseline, args.reference, args.out.resolve())
    else:
        capture_group(args.work.resolve(), args.group)


if __name__ == "__main__":
    main()
