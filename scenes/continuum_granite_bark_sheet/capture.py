#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Capture the Continuum material proofs with one warm Metal session per material."""
import argparse
from contextlib import contextmanager
from dataclasses import dataclass
from functools import lru_cache
from hashlib import sha256
import json
import os
from pathlib import Path
import socket
import subprocess
from urllib.error import HTTPError
from urllib.request import Request, urlopen

import numpy as np
from PIL import Image, ImageCms, ImageDraw, ImageFont, ImageOps

SCENES = Path(__file__).resolve().parent
ROOT = SCENES.parents[1]
LOFT = ROOT / "target/lab/loft"
TOOLS = ROOT / "target/lab/loft-tools"
AGENT_BUILD = Path.home() / ".local/bin/agent-build"
SCRATCH = (Path.home() / ".gemini/antigravity-cli/brain"
           / "64a56354-581d-4618-8b99-bf515f6b920d/scratch")
FOCUS = dict(center_x=-0.220, center_y=-0.0812)  # Seed 1, downstream bank of joint set A.
GRANITE_REFERENCE = ("granite_study/granite_study_matrix_4x3.webp", (2498, 428, 3698, 1628))
BARK_REFERENCE = ("cc0_aaa_showcase/native/studio.webp", (1420, 360, 1780, 720))
DEFAULTS = {
    "granite": dict(mafic_ratio=0.13, joint_density=0.50, weathering=0.55),
    "bark": dict(furrow_depth=1, moss_amount=0.48, wound_density=0.23),
}


@dataclass(frozen=True)
class Panel:
    name: str
    title: str
    detail: str
    live: dict


def panel(name, title, detail="", **live):
    return Panel(name, title, detail, live)


def scale(name, width, title, detail, **controls):
    return panel(name, title, detail, width_m=width, **controls)


def aovs(shape):
    return [panel(f"aov_{key.lower()}", key, "", shape=shape, channel=channel) for key, channel in
            (("Albedo", 1), ("Normal", 2), ("Roughness", 3), ("Beauty", 0))]


GRANITE = [
    ("From crystal to quarry", [
        scale("scale_12", .012, "12 mm", "Cleavage and mica", center_x=.123, center_y=-.14),
        scale("scale_96", .096, "96 mm", "Interlocking minerals", center_x=.13, center_y=-.16),
        scale("scale_480", .48, "480 mm", "Fractured face", **FOCUS),
        scale("scale_1800", 1.8, "1,800 mm", "Exposed quarry face", **FOCUS),
        scale("scale_10000", 10, "10 m", "Jointed quarry", **FOCUS),
    ]),
    ("Seeds and live mineral edits", [
        scale(f"seed_{seed}", 1.8, f"Seed {seed}", "Default finish", seed=seed, **FOCUS)
        for seed in (1, 2, 3)
    ] + [
        scale("edit_light", 1.8, "Low mafic · fresh", "Mafic 0.05  /  Weathering 0.12",
              mafic_ratio=.05, weathering=.12, **FOCUS),
        scale("edit_dark", 1.8, "High mafic · weathered", "Mafic 0.30  /  Weathering 0.95",
              mafic_ratio=.30, weathering=.95, **FOCUS),
    ]),
    ("One joint, one point", [
        scale(f"zoom_{name}", width, title, detail, **FOCUS)
        for name, width, title, detail in (
            ("10000", 10, "10 m", "Quarry face"), ("1800", 1.8, "1,800 mm", "Joint and runoff"),
            ("480", .48, "480 mm", "Downslope streak"), ("96", .096, "96 mm", "Weathered bank"),
            ("12", .012, "12 mm", "Feldspar and mica"),
        )
    ]),
    ("Studio specimens and PBR channels", [
        panel("ball_film", "Sphere", "Film Studio", shape=1),
        panel("ball_rake", "Sphere", "Grazing Rake", shape=1, rig=1),
        panel("block_film", "Beveled outcrop", "Film Studio", shape=2),
        panel("block_rake", "Beveled outcrop", "Grazing Rake", shape=2, rig=1),
    ] + aovs(2)),
]

BARK = [
    ("From bast fibers to the trunk", [
        scale("scale_96", .096, "96 mm", "Split bast", center_x=.21, center_y=.31),
        scale("scale_480", .48, "480 mm", "Tapered axial furrows", center_x=.02, center_y=.06),
        scale("scale_1800", 1.8, "1,800 mm", "Directional bark"),
        scale("scale_6000", 6, "6 m", "Growth field"),
        panel("before", "1,800 mm · Before", "Bark Brown 02 · Poly Haven CC0"),
        scale("after", 1.8, "1,800 mm · After", "Continuum Directional Bark"),
    ]),
    ("Seed variation, closure and studio lighting", [
        scale(f"seed_{seed}", 1.8, f"Seed {seed}", "1,800 mm", seed=seed) for seed in (1, 2, 3)
    ] + [
        panel("trunk", "Trunk cylinder", "0/2π closure on the front face", shape=3),
        panel("ball_film", "Sphere", "Film Studio", shape=1),
        panel("ball_rake", "Sphere", "Grazing Rake", shape=1, rig=1),
    ] + aovs(1)),
]

ROWS = {"granite": GRANITE, "bark": BARK}
EXTRAS = {
    "granite": [
        panel("clay_block", "Clay", shape=2, channel=4),
        panel("phase", "Donor area fractions", channel=5),
        scale("compare", 1.8, "Continuum Granite", "Grazing Rake", rig=1, **FOCUS),
    ],
    "bark": [
        panel("clay_trunk", "Clay", shape=3, channel=4),
        panel("periodic", "Chart closure", channel=6, width_m=.18, circumference_m=1.43884944),
    ],
}
PREVIEW = {
    "granite": {"scale_12", "scale_96", "scale_1800", "scale_10000", "zoom_12", "ball_film", "block_rake", "compare"},
    "bark": {"scale_96", "scale_1800", "scale_6000", "trunk", "ball_film"},
}


@contextmanager
def warm(scene, native, size):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def post(route, payload):
        request = Request(f"http://127.0.0.1:{port}/{route}", json.dumps(payload).encode(),
                          {"Content-Type": "application/json"})
        try:
            with urlopen(request, timeout=150) as response:
                return json.load(response)
        except HTTPError as error:
            raise RuntimeError(error.read().decode()) from error

    with subprocess.Popen([TOOLS, "serve", scene, "--size", size, "--port", str(port),
                           "--out-dir", native], stdout=subprocess.PIPE, text=True) as server:
        try:
            record = server.stdout.readline()
            if not record or not json.loads(record)["ready"]:
                raise RuntimeError(f"Metal render server failed to start for {scene}")
            yield post, json.loads(record)
            post("quit", {})
            server.wait(timeout=15)
        finally:
            if server.poll() is None:
                server.terminate()


def cases(material, preview):
    items = [p for _, row in ROWS[material] for p in row if p.name != "before"]
    items.extend(EXTRAS[material])
    if preview:
        names = PREVIEW[material] | {p.name for p in EXTRAS[material]}
        items = [p for p in items if p.name in names]
    # Warm clay establishes the silhouettes and lighting before material review.
    return sorted(items, key=lambda p: not p.name.startswith("clay_"))


def capture(out, size, preview, gpu_mode):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("Run GPU capture inside agent-build")
    os.environ["WGPU_BACKEND"] = "metal"
    status = subprocess.check_output([AGENT_BUILD, "--status"], text=True)
    native = out / ("preview" if preview else "native")
    native.mkdir(parents=True, exist_ok=True)
    checks = {}
    for path in [*(SCENES / f"{m}.loft" for m in ROWS), SCENES / "view.loft",
                 ROOT / "stdlib/materials/continuum.loft",
                 *(ROOT / f"stdlib/materials/continuum_{m}.loft" for m in ROWS)]:
        checks[str(path.relative_to(ROOT))] = subprocess.check_output([LOFT, "check", path], text=True).strip()
    metrics = dict(gpu_mode=gpu_mode, gpu_status=status, loft_check="passed", checks=checks,
                   resolution=size, materials={}, non_finite_hdr_pixels=0, hdr_pixels_audited=0)
    for material in ROWS:
        scene = SCENES / f"{material}.loft"
        base = dict(seed=1, width_m=1.8, center_x=0, center_y=0, shape=0, rig=0, channel=0,
                    circumference_m=0) | DEFAULTS[material]
        report = dict(captures={})
        metrics["materials"][material] = report
        with warm(scene, native, size) as (render, server):
            report["warm_server_ms"] = server["compile_ms"]
            for case in cases(material, preview):
                live = base | case.live
                path = native / f"{material}_{case.name}.png"
                # One display pixel per level-zero texel in the phase count.
                frame_size = "256x256" if case.name == "phase" else size
                response = render("render", dict(out=str(path), size=frame_size, live=live, t=0))
                if response["status"] != "ok":
                    raise RuntimeError(response)
                data = response["metrics"]
                pixels = np.asarray(Image.open(path).convert("RGB"))
                if case.name == "phase":
                    ratios = (pixels == 255).mean(axis=(0, 1))
                    if abs(float(sum(ratios))-1) > 1e-6:
                        raise RuntimeError("Unexpected phase readback values")
                    report["fresh_donor_area"] = dict(zip(("feldspar", "quartz", "biotite"), ratios))
                    if np.max(np.abs(ratios - [.55,.32,.13])) > .035:
                        raise RuntimeError(f"Fresh donor areas drifted beyond 3.5 percentage points: {ratios}")
                elif case.name == "periodic":
                    code = int(pixels.max())
                    report["periodic_color_normal_roughness_error_max_display_code"] = code
                    report["periodic_error_quantization_bound"] = (code + .5)/(255.*16.)
                    # The equivalent 32-bit metre coordinates differ by up to
                    # one ULP before wrapping, magnified by the millimetre bands.
                    if report["periodic_error_quantization_bound"] >= .001:
                        raise RuntimeError("Circumferential chart did not close within 0.001")
                else:
                    non_finite = int(np.all(pixels == [255, 0, 255], axis=-1).sum())
                    metrics["non_finite_hdr_pixels"] += non_finite
                    metrics["hdr_pixels_audited"] += int(np.prod(pixels.shape[:2]))
                    if non_finite:
                        raise RuntimeError(f"{case.name} contains {non_finite} non-finite HDR pixels")
                report["captures"][case.name] = dict(live=live, gpu_ms=data.get("gpu_ms"),
                     pass_gpu_ms=data.get("pass_ms"), elapsed_ms=response["elapsed_ms"],
                     physical_flat_pixel_pitch_mm=1000.*live["width_m"]/pixels.shape[1]
                     if live["shape"] == 0 and live["channel"] in (0,1,2,3) else None)
                if data.get("warnings"):
                    raise RuntimeError(f"{material}/{case.name}: {data['warnings']}")
                print(f"{material:7s} {case.name:14s} {data.get('gpu_ms')} ms", flush=True)
        if not preview:
            profile_path = native / f"{material}_profile.json"
            subprocess.run([LOFT, "profile", scene, "--size", size, "--warmup", "0", "--frames", "9",
                            "--json", profile_path], check=True)
            raw = json.loads(profile_path.read_text())
            samples = raw["gpu_frame_ms"]
            passes = raw["passes"]
            dirty_work = [i for i, name in enumerate(passes) if name != "photograph"]
            report["profile"] = dict(adapter=raw["adapter"], contended=raw["contended"],
                frame_gpu_ms=samples, initial_frame_gpu_ms=samples[0],
                steady_frame_gpu_p95_ms=float(np.percentile(samples[1:],95)),
                initial_bake_gpu_ms=sum(raw["gpu_pass_ms"][0][i] for i in dirty_work),
                steady_bake_schedule_gpu_p95_ms=float(np.percentile(
                    [sum(row[i] for i in dirty_work) for row in raw["gpu_pass_ms"][1:]], 95)))
            print(f"{material} profile {report['profile']}", flush=True)
    if not preview:
        metrics["adapter"] = metrics["materials"]["granite"]["profile"]["adapter"]
        for material, names in (("granite",("scale_1800","seed_1","zoom_1800")),
                                ("bark",("scale_1800","seed_1","after"))):
            hashes = {sha256((native / f"{material}_{name}.png").read_bytes()).hexdigest() for name in names}
            if len(hashes) != 1:
                raise RuntimeError(f"Equivalent live controls produced different {material} frames")
            metrics["materials"][material]["repeated_frame_sha256"] = hashes.pop()
        metrics["persistent_bank_bytes_per_material"] = 174762*20+48
        metrics["granite_stationary_isotropic_macro_pigment_variance_fraction"] = 0.0
        metrics["granite_zoom_anchor_metres"] = FOCUS
        metrics["reference_crops_xyxy"] = dict(granite=GRANITE_REFERENCE, bark=BARK_REFERENCE)
    (out / ("preview_metrics.json" if preview else "metrics.json")).write_text(json.dumps(metrics, indent=2)+"\n")


PAPER, INK, MUTED, RULE = "#f2efe6", "#242521", "#5c6057", "#b7b9ae"
FONTS = Path("/System/Library/Fonts/Supplemental")
ICC = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()


@lru_cache
def font(size, name="Arial"):
    return ImageFont.truetype(str(FONTS / f"{name}.ttf"), size)


def open_rgb(path):
    with Image.open(path) as image:
        if profile := image.info.get("icc_profile"):
            from io import BytesIO
            return ImageCms.profileToProfile(image, BytesIO(profile), ImageCms.createProfile("sRGB"), outputMode="RGB")
        return image.convert("RGB")


def reference(scratch, locator):
    name, box = locator
    return open_rgb(scratch / name).crop(box)


def read_panel(native, material, p, scratch):
    if p.name == "before":
        return reference(scratch, BARK_REFERENCE)
    return open_rgb(native / f"{material}_{p.name}.png")


def place(canvas, draw, x, y, width, height, p, image):
    if image.size != (width, height):
        image = ImageOps.pad(image, (width, height), Image.Resampling.LANCZOS, color="#d3d3cd")
    canvas.paste(image, (x,y))
    draw.text((x,y+height+13),p.title,font=font(28,"Arial Bold"),fill=INK)
    if p.detail:
        draw.text((x,y+height+49),p.detail,font=font(23),fill=MUTED)


def sheet(out, scratch, material, title, subtitle, groups, widths, filename):
    margin, pad, top, label = 65, 20, 197, 101
    available = max(sum(w)+pad*(len(w)-1) for w in widths)
    heights = [min(w) for w in widths]
    width = 2*margin+available
    height = top+sum(h+label+94 for h in heights)+margin-70
    canvas = Image.new("RGB",(width,height),PAPER)
    draw = ImageDraw.Draw(canvas)
    draw.text((margin,33),title,font=font(78,"Georgia"),fill=INK)
    draw.text((margin+3,132),subtitle,font=font(26),fill=MUTED)
    draw.line((margin,181,width-margin,181),fill=RULE,width=2)
    y = top
    for (heading, panels), row_w, h in zip(groups,widths,heights,strict=True):
        draw.text((margin,y+9),heading,font=font(35,"Georgia"),fill=INK)
        line = draw.textlength(heading,font=font(35,"Georgia"))
        draw.line((margin+line+30,y+33,width-margin,y+33),fill=RULE,width=2)
        y += 65
        x = margin
        for p,w in zip(panels,row_w,strict=True):
            image = p.live.get("archive")
            if image is None:
                image = read_panel(out / "native", material, p, scratch)
            place(canvas,draw,x,y,w,h,p,image)
            x += w+pad
        y += h+label+29
    canvas.save(out / filename,quality=95,method=6,icc_profile=ICC)


def linear_rgb(image):
    pixels = np.asarray(image, dtype=np.float32) / 255.
    return np.where(pixels<=.04045,pixels/12.92,((pixels+.055)/1.055)**2.4)


LUMA = np.array([.2126,.7152,.0722],dtype=np.float32)


def match_comparison_exposure(archive, candidate):
    original = linear_rgb(archive)
    revised = linear_rgb(candidate)
    gain = float(np.median(original@LUMA)/np.median(revised@LUMA))
    scaled = np.minimum(revised*gain,1.)
    encoded = np.where(scaled<=.0031308,12.92*scaled,1.055*scaled**(1./2.4)-.055)
    return Image.fromarray(np.uint8(np.rint(encoded*255.))), gain


def bark_repeat_at_half_metre(image):
    field = linear_rgb(image)@LUMA
    lag = round(field.shape[1]*.5/1.8)
    pad = round(.07*field.shape[1])
    interior = field[pad:-pad,pad:-pad]
    return [float(np.corrcoef(a.ravel(),b.ravel())[0,1]) for a,b in (
        (interior[:,:-lag],interior[:,lag:]), (interior[:-lag,:],interior[lag:,:]))]


def compose(out, scratch):
    sheet(out, scratch, "granite", "Loft Continuum Granite",
          "Quarry joints, runoff and mineral cleavage · physical widths in metres and millimetres",
          GRANITE, [[640]*5]*3+[[393]*8], "granite_continuum_master_sheet.webp")
    before = panel("archive", "Before · Weathered coastal granodiorite", "Loft granite study · original 1,200 px crop",
                   archive=reference(scratch,GRANITE_REFERENCE))
    comparison = next(p for p in EXTRAS["granite"] if p.name == "compare")
    exposed, gain = match_comparison_exposure(before.live["archive"],
        read_panel(out / "native","granite",comparison,scratch))
    after = panel("compare",comparison.title,"Grazing Rake · display exposure matched",archive=exposed)
    sheet(out, scratch, "granite", "Granite at 1,800 mm",
          "Raking light · common physical width and median luminance",
          [("Quarry face comparison", [before,after])], [[800,800]], "granite_before_after_1800mm.webp")
    sheet(out, scratch, "bark", "Loft Continuum Directional Bark",
          "Longitudinal growth, raised bark plates and a closed trunk chart",
          BARK, [[570]*6,[334]*10], "bark_continuum_master_sheet.webp")
    metrics_path = out / "metrics.json"
    metrics = json.loads(metrics_path.read_text())
    metrics["granite_comparison_display_exposure_gain"] = gain
    metrics["bark_half_metre_repeat_correlation_xy"] = {
        "archived_tiled": bark_repeat_at_half_metre(reference(scratch,BARK_REFERENCE)),
        "continuum": bark_repeat_at_half_metre(open_rgb(out/"native/bark_after.png")),
    }
    sheets = ("granite_continuum_master_sheet.webp","granite_before_after_1800mm.webp",
              "bark_continuum_master_sheet.webp")
    metrics["sheets"] = {name: {"size": list(open_rgb(out/name).size),
        "sha256": sha256((out/name).read_bytes()).hexdigest()} for name in sheets}
    metrics_path.write_text(json.dumps(metrics,indent=2)+"\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scratch", type=Path, default=SCRATCH, help="reference archive directory")
    parser.add_argument("--out", type=Path, default=SCRATCH / "continuum_granite_bark_sheet")
    parser.add_argument("--size", type=int, default=640)
    parser.add_argument("--gpu-mode", choices=("exclusive", "shared"), default="exclusive")
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--compose-only", action="store_true")
    parser.add_argument("--capture-only", action="store_true")
    args = parser.parse_args()
    args.out = args.out.resolve()
    if not args.compose_only:
        capture(args.out, f"{args.size}x{args.size}", args.preview, args.gpu_mode)
    if not args.preview and not args.capture_only:
        compose(args.out, args.scratch)


if __name__ == "__main__":
    os.chdir(ROOT)
    main()
