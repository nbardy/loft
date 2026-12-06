#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture, audit, and compose Face 05 (Razor Fang Berserker) v4 sheets under agent-build."""
import argparse
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from PIL import Image, ImageDraw

from capture_composite import HERE, STUDIO, face_crop, render, server
from compose_composite import INK, MUTED, font, lin, load, plate

POSES = [
    (0.0, 0.0, 0.0, 0.0),
    (0.34, 0.0, 0.72, 0.08),
    (0.56, 0.42, 0.88, 0.58),
    (1.0, 1.0, 0.68, 1.0),
    (0.0, 0.0, 0.18, 0.06),
]
NAMES = ["Rest", "Look-up rumble", "Roar onset", "Roar peak", "Challenge / settle"]
POSE_KEYS = ["rumble_signal", "roar_peak_signal", "look_up", "mouth_open"]


def render_at(post, name, size, live, t=7.31):
    """Render a frame at a chosen orbit timestamp (t=7.31 hero 3/4, t=5.95 side profile)."""
    import time
    started = time.monotonic()
    request = {"out": name + ".png", "size": size, "t": t, "live": live}
    for attempt in range(3):
        try:
            reply = post("render", request)
            break
        except RuntimeError as exc:
            if "unusable required timestamps" not in str(exc) or attempt == 2:
                raise
            print(f"{name}: repeating capture after rejected GPU timestamps", flush=True)
    m = reply["metrics"]
    if any("live param" in w for w in m.get("warnings", [])):
        raise RuntimeError(m["warnings"])
    return dict(size=size, t=t, live=live, gpu_ms=m["gpu_ms"], wall_s=time.monotonic() - started,
                pass_ms=m["pass_ms"], warnings=m.get("warnings", {}), timestamp_retries=attempt)


def capture_preview(folder, size, spp):
    """Fast single-server preview: Rest, Roar Peak (3/4 + side profile), facies, and zero-rest-glow audit."""
    folder.mkdir(exist_ok=True, parents=True)
    common = dict(seed=1, variant=2, carve_volume=1, volume_channel=0, audit_hdr=0, audit_lava=0)
    dims = f"{size}x{size}"
    records = {}
    with server(HERE / "composite.loft", folder) as post:
        post("table", json.loads((HERE / "strokes.json").read_text()))
        p0 = dict(zip(POSE_KEYS, POSES[0], strict=True))
        p3 = dict(zip(POSE_KEYS, POSES[3], strict=True))
        shots = [
            ("beauty_0", common | p0 | dict(samples_per_pixel=spp, audit_hdr=0, audit_lava=0), 7.31),
            ("beauty_3", common | p3 | dict(samples_per_pixel=spp, audit_hdr=0, audit_lava=0), 7.31),
            ("profile_3", common | p3 | dict(samples_per_pixel=spp, audit_hdr=0, audit_lava=0), 5.95),
            ("front_3", common | p3 | dict(samples_per_pixel=spp, audit_hdr=0, audit_lava=0), 0.0),
            ("facies", common | p0 | dict(samples_per_pixel=4, volume_channel=6, audit_hdr=0, audit_lava=0), 7.31),
            ("support_0", common | p0 | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=4), 7.31),
            ("support_3", common | p3 | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=4), 7.31),
        ]
        for name, knobs, t_val in shots:
            print("preview", name, dims, f"t={t_val}", flush=True)
            records[name] = render_at(post, name, dims, knobs, t=t_val)

    phases = lin(folder / "facies.png").sum(axis=(0, 1))
    phases = phases / max(phases.sum(), 1e-9)
    sup0 = np.asarray(load(folder / "support_0.png")) > 0
    sup3 = np.asarray(load(folder / "support_3.png")) > 0
    summary = dict(
        rind_fraction=float(phases[0]),
        glass_fraction=float(phases[1]),
        granite_fraction=float(phases[2]),
        volcanic_fraction=float(phases[:2].sum()),
        rest_head_px=int(sup0[:, :, 0].sum()),
        rest_eye_px=int(sup0[:, :, 1].sum()),
        rest_body_px=int(sup0[:, :, 2].sum()),
        peak_head_px=int(sup3[:, :, 0].sum()),
        peak_eye_px=int(sup3[:, :, 1].sum()),
        peak_body_px=int(sup3[:, :, 2].sum()),
        records=records,
    )
    (folder / "preview_summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print("PREVIEW SUMMARY:", json.dumps({k: v for k, v in summary.items() if k != "records"}, indent=2), flush=True)

    # Compose a quick 4-panel preview contact sheet for rapid visual inspection!
    b0 = load(folder / "beauty_0.png")
    b3 = load(folder / "beauty_3.png")
    pr3 = load(folder / "profile_3.png")
    fr3 = load(folder / "front_3.png")
    c0 = face_crop(b0)
    c3 = face_crop(b3)
    cp3 = face_crop(pr3)
    cf3 = face_crop(fr3)
    tw = 380
    im, draw = plate((4 * tw + 90, tw + 430), "Face 05 Preview — 95% Razor Obsidian / Berserker Fangs")
    panels = [
        (c0, "Rest 3/4 (0 glow)"),
        (c3, "Roar Peak 3/4 (crimson + fangs)"),
        (cf3, "Roar Peak Front"),
        (cp3, "Roar Peak 90° Side Profile"),
    ]
    for idx, (pic, title) in enumerate(panels):
        x = 30 + idx * (tw + 10)
        im.paste(pic.resize((tw, tw), Image.Resampling.LANCZOS), (x, 100))
        draw.text((x, tw + 112), title, font=font(18, True), fill=INK)
    # Bottom row: full monolith Rest + Roar Peak
    im.paste(b0.resize((360, 360), Image.Resampling.LANCZOS), (30, tw + 150))
    im.paste(b3.resize((360, 360), Image.Resampling.LANCZOS), (410, tw + 150))
    info = (
        f"Glass: {summary['glass_fraction']*100:.1f}%   Rind: {summary['rind_fraction']*100:.1f}%   "
        f"Granite: {summary['granite_fraction']*100:.2f}%\n"
        f"Rest emit px (head/eye/body): {summary['rest_head_px']}/{summary['rest_eye_px']}/{summary['rest_body_px']}\n"
        f"Peak emit px (head/eye/body): {summary['peak_head_px']}/{summary['peak_eye_px']}/{summary['peak_body_px']}"
    )
    draw.text((800, tw + 200), info, font=font(20), fill=INK)
    im.save(folder / "preview_sheet.webp", quality=92, method=6)


def capture_full(folder, group, size, spp):
    """Full hero capture for studio or monolith poses (all beauty renders pass explicit audit_hdr=0)."""
    folder.mkdir(exist_ok=True, parents=True)
    common = dict(seed=1, variant=2, carve_volume=1, volume_channel=0, audit_hdr=0)
    studio = group == "studio"
    if studio:
        dims = "960x600"
        shots = [
            ("specimens", dict(audit_hdr=0)),
            ("specimens_hdr", dict(audit_hdr=1)),
        ]
    else:
        indices = list(range(5)) if group == "all_poses" else [int(group)]
        dims = f"{size}x{size}"
        shots = []
        for i in indices:
            pose = dict(zip(POSE_KEYS, POSES[i], strict=True))
            shots.append((f"beauty_{i}", pose | dict(samples_per_pixel=spp, audit_hdr=0, audit_lava=0)))
            shots.append((f"support_{i}", pose | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=4)))
            shots.append((f"hdr_{i}", pose | dict(samples_per_pixel=spp, audit_hdr=1, audit_lava=0)))
            if i == 0:
                shots.append(("facies", pose | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=0, volume_channel=6)))
            if i == 3:
                shots.append(("depth", pose | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=0, volume_channel=7)))
                shots.append(("source", pose | dict(samples_per_pixel=4, audit_hdr=0, audit_lava=3)))
    records = {}
    with server((STUDIO if studio else HERE) / "composite.loft", folder) as post:
        if not studio:
            post("table", json.loads((HERE / "strokes.json").read_text()))
        for name, overrides in shots:
            print(group, name, dims, flush=True)
            records[name] = render(post, name, dims, common | overrides)
    (folder / f"{group}.json").write_text(json.dumps(dict(
        revision=subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=HERE, text=True).strip(),
        allocation=os.environ["LOFT_GPU_HOLDER"], frames=records), indent=2) + "\n")


def compose_final(e, dest):
    """Compose renders/face_hero_sheet.webp, renders/face_roar_5step.webp, and renders/metrics.json."""
    dest.mkdir(exist_ok=True, parents=True)
    record_keys = ["studio", "all_poses"] if (e / "all_poses.json").exists() else ["studio", *map(str, range(5))]
    records = {k: json.loads((e / f"{k}.json").read_text()) for k in record_keys}
    phases = lin(e / "facies.png").sum(axis=(0, 1))
    phases = phases / max(phases.sum(), 1e-9)

    frames = []
    for i in range(5):
        support = np.asarray(load(e / f"support_{i}.png")) > 0
        frames.append(dict(
            label=NAMES[i],
            **dict(zip(POSE_KEYS, POSES[i], strict=True)),
            head_source_px=int(support[:, :, 0].sum()),
            eye_source_px=int(support[:, :, 1].sum()),
            body_source_px=int(support[:, :, 2].sum()),
        ))

    depths = np.asarray(load(e / "depth.png"))
    peak = np.asarray(load(e / "support_3.png"))[:, :, 0]
    radiance = lin(e / "source.png") * 128.0
    fissure_mismatch_samples = int(np.rint(4.0 * lin(e / "depth.png")[:, :, 2]).sum())

    validations = [np.asarray(load(e / f"hdr_{i}.png")) for i in range(5)]
    validations.append(np.asarray(load(e / "specimens_hdr.png")))
    if any(~((v == 0).all(2) | (v == [255, 0, 255]).all(2)).all() for v in validations):
        raise ValueError("Unexpected HDR audit encoding")
    nonfinite = sum(int((v != 0).any(2).sum()) for v in validations)

    results = dict(
        study_id="face_05_razor_fang_berserker",
        engine="multi_bounce_hdr",
        adapter="Apple Metal",
        allocation_class="shared GPU burst",
        time_s=7.31,
        max_path_vertices=3,
        crop_uv=[0.292, 0.176, 0.692, 0.576],
        rock_count=66,
        frames=frames,
        material_measurement="Projected primary tap area, 65 body blocks plus skull, seed 1, inverse-sRGB RGB weights",
        volcanic_fraction=float(phases[:2].sum()),
        rind_fraction=float(phases[0]),
        glass_fraction=float(phases[1]),
        granite_fraction=float(phases[2]),
        alignment=dict(
            recession_threshold_mm=1,
            peak_carved_fissure_pixels=int((depths[:, :, 1] > 0).sum()),
            fissure_mismatched_primary_samples=fissure_mismatch_samples,
            peak_total_head_emission_pixels=int((peak > 0).sum()),
            peak_maw_and_fissure_extra_pixels=int(((peak > 0) & (depths[:, :, 1] == 0)).sum()),
        ),
        peak_head_mean_linear_rgb=radiance[peak == 255].mean(axis=0).tolist() if (peak == 255).any() else [0.0, 0.0, 0.0],
        rest_total_emission_pixels=int(frames[0]["head_source_px"] + frames[0]["eye_source_px"] + frames[0]["body_source_px"]),
        settle_total_emission_pixels=int(frames[4]["head_source_px"] + frames[4]["eye_source_px"] + frames[4]["body_source_px"]),
        nonfinite_hdr_pixels=nonfinite,
        hdr_pixels_audited=sum(int(v.shape[0] * v.shape[1]) for v in validations),
        capture=records,
    )
    (dest / "metrics.json").write_text(json.dumps(results, indent=2) + "\n")

    # Strict lossless v4 gates for Face 05 (95% razor obsidian + 5% matte black rind, 0% granite, 0 rest glow).
    gate_failures = []
    if not (0.91 <= results["glass_fraction"] <= 0.98):
        gate_failures.append(f"glass_fraction={results['glass_fraction']:.4f} not in [0.91, 0.98]")
    if results["granite_fraction"] > 0.005:
        gate_failures.append(f"granite_fraction={results['granite_fraction']:.4f} > 0.005")
    if results["nonfinite_hdr_pixels"] != 0:
        gate_failures.append(f"nonfinite_hdr_pixels={results['nonfinite_hdr_pixels']}")
    if results["rest_total_emission_pixels"] != 0:
        gate_failures.append(f"rest_total_emission_pixels={results['rest_total_emission_pixels']} != 0")
    if results["settle_total_emission_pixels"] != 0:
        gate_failures.append(f"settle_total_emission_pixels={results['settle_total_emission_pixels']} != 0")
    if any(f["body_source_px"] != 0 for f in frames):
        gate_failures.append("nonzero body_source_px leak")
    if not (0 == frames[0]["head_source_px"] < frames[1]["head_source_px"] < frames[2]["head_source_px"] < frames[3]["head_source_px"]):
        gate_failures.append(f"non-monotonic head_source_px: {[f['head_source_px'] for f in frames]}")
    if fissure_mismatch_samples != 0:
        gate_failures.append(f"fissure_mismatched_primary_samples={fissure_mismatch_samples}")
    if gate_failures:
        raise ValueError("Lossless v4 gates failed: " + "; ".join(gate_failures))

    # 1. face_hero_sheet.webp: Full monolith (Roar Peak or Rest) + 2.5x Rest & Roar Peak face close-ups + Obsidian Studio Specimens
    hero_rest = load(e / "beauty_0.png")
    hero_peak = load(e / "beauty_3.png")
    specimens = load(e / "specimens.png")

    im, draw = plate((1640, 1020), "Face 05  ·  Razor Fang Berserker (95% Mirror Obsidian / 5% Matte Volcanic Rind)")
    def paste(pic, xy, sz):
        im.paste(pic.resize(sz, Image.Resampling.LANCZOS), xy)
    def label(x, y, title, bold=False):
        draw.text((x, y), title, font=font(21, bold), fill=INK if bold else MUTED)

    # Left: Full 66-rock obsidian monolith (Rest cold jet-black glass)
    paste(hero_rest, (30, 104), (820, 820))
    label(30, 938, "Monolith  /  66 Obsidian Stones (Rest — 0% Lava, 0% Granite)", True)
    label(30, 968, f"95% Mirror Obsidian Glass ({results['glass_fraction']*100:.1f}%)  ·  Matte Black Volcanic Rind ({results['rind_fraction']*100:.1f}%)  ·  Granite 0.0%")

    # Top-right: 2.5x Face Close-Up Rest vs Roar Peak side-by-side
    paste(face_crop(hero_rest), (880, 104), (355, 355))
    paste(face_crop(hero_peak), (1255, 104), (355, 355))
    label(880, 470, "Rest  /  2.5× Face (0 Glow)", True)
    label(1255, 470, "Roar Peak  /  2.5× Fangs & Crimson Maw", True)

    # Bottom-right: Film Studio obsidian specimens (sphere + beveled block)
    paste(specimens, (880, 524), (730, 400))
    label(880, 938, "Obsidian Studio Specimen  /  Conchoidal Shard Cleavage & Mirror Specular", True)
    label(880, 968, "Sphere & Beveled Block  ·  Zero Grey Granite  ·  Zero Nonfinite HDR")
    im.save(dest / "face_hero_sheet.webp", quality=95, method=6)

    # 2. face_roar_5step.webp: 5-step roar sequence (Rest -> Rumble -> Onset -> Roar Peak -> Settle)
    tiles = [face_crop(load(e / f"beauty_{i}.png")) for i in range(5)]
    w, h = tiles[0].size
    im, draw = plate((60 + 5 * w + 40, h + 205), "Face 05  ·  Razor Fang Berserker Roar Sequence (Rest -> Peak -> Settle)")
    for i, tile in enumerate(tiles):
        x = 30 + i * (w + 10)
        im.paste(tile, (x, 100))
        draw.text((x, h + 114), f"{i}   {NAMES[i]}", font=font(22, True), fill=INK)
        draw.text((x, h + 152), f"Rumble {POSES[i][0]:.2f}  ·  Peak {POSES[i][1]:.2f}  ·  Jaw {POSES[i][3]:.2f}", font=font(15), fill=MUTED)
    im.save(dest / "face_roar_5step.webp", quality=95, method=6)
    print("COMPOSED:", dest / "face_hero_sheet.webp", dest / "face_roar_5step.webp", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("group", choices=["preview", "studio", "all_poses", "compose", *map(str, range(5))])
    parser.add_argument("--size", type=int, default=820)
    parser.add_argument("--spp", type=int, default=16)
    args = parser.parse_args()
    e = args.archive.resolve() / ("preview" if args.group == "preview" else "evidence")
    if args.group == "preview":
        capture_preview(e, args.size, args.spp)
    elif args.group == "compose":
        compose_final(e, args.archive.resolve() / "renders")
    else:
        capture_full(e, args.group, args.size, args.spp)
