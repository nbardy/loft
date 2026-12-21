#!/usr/bin/env python3
"""Compose synchronized Boost Jet A/B videos, labeled comparison PNGs, and flicker/NaN metrics."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        [
            "/System/Library/Fonts/Supplemental/Menlo.ttc",
            "/System/Library/Fonts/SFNSMono.ttf",
            "/System/Library/Fonts/Menlo.ttc",
            "/System/Library/Fonts/Helvetica.ttc",
        ]
        if not bold
        else [
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/System/Library/Fonts/HelveticaNeue.ttc",
            "/System/Library/Fonts/Helvetica.ttc",
        ]
    )
    for p in candidates:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size=size)
            except OSError:
                continue
    return ImageFont.load_default()


FONT_TITLE = load_font(17, bold=True)
FONT_MONO = load_font(14, bold=False)
FONT_SMALL = load_font(12, bold=False)


def frame_stats(arr: np.ndarray) -> dict:
    f = arr.astype(np.float32) / 255.0
    luma = 0.2126 * f[..., 0] + 0.7152 * f[..., 1] + 0.0722 * f[..., 2]
    clipped = float(np.mean(np.max(f, axis=-1) >= 0.996)) * 100.0
    return {
        "meanLuma": round(float(np.mean(luma)), 5),
        "p99Luma": round(float(np.percentile(luma, 99)), 5),
        "maxChan": int(np.max(arr)),
        "clippedPct": round(clipped, 4),
        "hasNonFinite": bool(not np.all(np.isfinite(f))),
        "isAllBlack": bool(int(np.max(arr)) == 0),
    }


def make_header_bar(width: int, height: int, left: str, right: str, accent: tuple[int, int, int]) -> Image.Image:
    bar = Image.new("RGB", (width, height), (11, 14, 20))
    draw = ImageDraw.Draw(bar)
    draw.rectangle([0, 0, 6, height], fill=accent)
    draw.line([(0, height - 1), (width, height - 1)], fill=(38, 46, 62), width=1)
    draw.text((16, (height - 18) // 2), left, fill=(238, 242, 248), font=FONT_TITLE)
    bbox = draw.textbbox((0, 0), right, font=FONT_MONO)
    rw = bbox[2] - bbox[0]
    draw.text((width - rw - 16, (height - 15) // 2), right, fill=(185, 198, 218), font=FONT_MONO)
    return bar


def stack_compare(
    untamed: Image.Image,
    tamed: Image.Image,
    t: float,
    idx: int | None,
    total: int | None,
    jet_until: float,
    diff_info: str,
) -> Image.Image:
    w, h = untamed.size
    bar_h = 34
    out = Image.new("RGB", (w, h * 2 + bar_h * 2 + 2), (6, 8, 12))
    phase = "PRE-BURN" if t < 12.96 else ("POST-CUTOFF (IDENTICAL)" if t >= jet_until else "ACTIVE BOOST BURN")
    frame_tag = f"f{idx + 1:02d}/{total:02d}  " if idx is not None and total is not None else ""
    top_right = f"{frame_tag}t = {t:5.2f} s  |  {phase}  |  {diff_info}"
    bot_right = f"{frame_tag}t = {t:5.2f} s  |  iss-night + starlight-v4"
    out.paste(make_header_bar(w, bar_h, "TOP:  JET = FINAL  (UNTAMED)", top_right, (255, 152, 66)), (0, 0))
    out.paste(untamed, (0, bar_h))
    out.paste(make_header_bar(w, bar_h, "BOT:  JET = FINAL-TAMED  (NEAR-CAMERA ATTENUATED)", bot_right, (92, 184, 255)), (0, bar_h + h + 2))
    out.paste(tamed, (0, bar_h * 2 + h + 2))
    return out


def encode_h264_from_pattern(pattern: str, fps: int, out_path: Path, crf: int = 18) -> None:
    cmd = [
        "ffmpeg", "-v", "error", "-y",
        "-framerate", str(fps),
        "-i", pattern,
        "-c:v", "libx264",
        "-threads", os.environ.get("AGENT_BUILD_CPU_CORES", "0"),
        "-preset", "medium",
        "-crf", str(crf),
        "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        str(out_path),
    ]
    subprocess.run(cmd, check=True)


def encode_h264_from_list(frames: list[str], fps: int, out_path: Path, tmp_dir: Path, prefix: str) -> None:
    seq_dir = tmp_dir / prefix
    seq_dir.mkdir(parents=True, exist_ok=True)
    for i, src in enumerate(frames):
        os.symlink(src, seq_dir / f"{i:04d}.png")
    encode_h264_from_pattern(str(seq_dir / "%04d.png"), fps, out_path)


def diff_summary(a: np.ndarray, b: np.ndarray) -> tuple[float, float, int]:
    d = np.abs(a.astype(np.float32) - b.astype(np.float32))
    mean_abs = float(np.mean(d))
    p99 = float(np.percentile(d, 99))
    max_d = int(np.max(d))
    return mean_abs, p99, max_d


def make_contact_sheet(rows: list[tuple[str, list[tuple[str, Image.Image]]]], thumb_w: int = 600) -> Image.Image:
    sample_img = rows[0][1][0][1]
    thumb_h = round(sample_img.height * thumb_w / sample_img.width)
    cols = max(len(r[1]) for r in rows)
    hdr_h = 26
    pad = 8
    total_w = cols * thumb_w + (cols + 1) * pad
    total_h = len(rows) * (thumb_h + hdr_h + pad) + pad
    canvas = Image.new("RGB", (total_w, total_h), (8, 10, 15))
    draw = ImageDraw.Draw(canvas)
    for ri, (row_label, items) in enumerate(rows):
        y0 = pad + ri * (thumb_h + hdr_h + pad)
        draw.text((pad, y0 + 5), row_label, fill=(230, 236, 245), font=FONT_MONO)
        for ci, (lbl, im) in enumerate(items):
            x0 = pad + ci * (thumb_w + pad)
            th = im.resize((thumb_w, thumb_h), Image.Resampling.LANCZOS)
            canvas.paste(th, (x0, y0 + hdr_h))
            draw.rectangle([x0, y0 + hdr_h, x0 + 96, y0 + hdr_h + 20], fill=(0, 0, 0))
            draw.text((x0 + 6, y0 + hdr_h + 4), lbl, fill=(255, 226, 172), font=FONT_SMALL)
    return canvas


def check_staged_video(path: Path, count: int, size: tuple[int, int]) -> None:
    # The staged picture is the bottom panel in the split and the full solo.
    w, h = size
    cmd = ["ffmpeg", "-v", "error", "-threads", "2", "-i", str(path),
           "-vf", f"crop={w}:{h}:0:ih-{h}", "-threads", "2", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"]
    peak = 0.
    with subprocess.Popen(cmd, stdout=subprocess.PIPE) as decoder:
        for i in range(count):
            rgb = np.frombuffer(decoder.stdout.read(w*h*3), np.uint8).reshape(h, w, 3)
            peak = max(peak, 100 * np.mean(rgb.max(axis=-1) >= 254))
        if decoder.stdout.read() or decoder.wait():
            raise ValueError(f"Unexpected decode length or error in {path.name}")
    if peak >= .15:
        raise ValueError(f"{path.name} clips {peak:.4f}%")
    print(f"{path.name} peak decoded clipping {peak:.4f}%")


def video_highlights(rgb: np.ndarray) -> Image.Image:
    # In 4:2:0 the flame shares chroma with the white core. Reserve
    # 16 codes for overshoot on decode. The quadratic joins with unit
    # slope at 207 and preserves hue. Leave the lossless plates alone.
    maximum = rgb.max(axis=-1)
    bright = maximum > 207
    value = maximum[bright].astype(np.float32)
    scale = 1. - (value - 207.)**2 / (144. * value)
    rgb[bright] = np.rint(rgb[bright] * scale[:, None]).astype(np.uint8)
    return Image.fromarray(rgb)


def compose_staged(manifest: dict) -> None:
    # Original v3 manifests predate the review field.
    review = manifest.get("review", "v3")
    control, variant, label_a, label_b = {
        "v3": ("tamed", "staged", "FINAL-TAMED", "FINAL-STAGED   /   V3"),
        "v4": ("staged", "volumetric", "FINAL-STAGED   /   V3", "FINAL-VOLUMETRIC   /   V4"),
    }[review]
    out = Path(manifest["outDir"])
    work = out / "work/jet"
    frames = manifest["frames"]
    dest = out / "stills" if frames else work / "probe"
    dest.mkdir(parents=True, exist_ok=True)
    for name, src in manifest["stills"].items():
        stats = frame_stats(np.asarray(Image.open(src).convert("RGB")))
        print(name, stats)
        if name.endswith(f"-{review}.png") and stats["clippedPct"] >= .15:
            raise ValueError(f'{name} clips {stats["clippedPct"]}%')
        shutil.copyfile(src, dest / name)
    if not frames:
        return
    peak = 0.
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        for i, frame in enumerate(frames):
            top = Image.open(frame[control]).convert("RGB")
            bottom = Image.open(frame[variant]).convert("RGB")
            w, h = top.size
            if bottom.size != top.size:
                raise ValueError(f"Mismatched frame sizes at {i}")
            # A clean 14.2 s plate can still hide a clipped ignition flash.
            rgb = np.array(bottom)
            maximum = rgb.max(axis=-1)
            clipped = 100 * np.mean(maximum >= 254)
            if clipped >= .15:
                raise ValueError(f"Frame {i} clips {clipped:.4f}%")
            peak = max(peak, clipped)
            bottom = video_highlights(rgb)
            if review == "v4":
                top = video_highlights(np.array(top))
            bottom.save(Path(tmp) / f"solo-{i:04d}.png", compress_level=1)
            split = Image.new("RGB", (w, 2*h+68))
            stamp = f'{frame["t"]:.2f} s'
            split.paste(make_header_bar(w, 34, label_a, stamp, (92, 184, 255)))
            split.paste(top, (0, 34))
            split.paste(make_header_bar(w, 34, label_b, stamp, (255, 162, 75)), (0, h+34))
            split.paste(bottom, (0, h+68))
            split.save(Path(tmp) / f"{i:04d}.png", compress_level=1)
        print(f"Maximum {variant} clip across {len(frames)} frames {peak:.4f}%")
        for prefix, name in [("", f"jet-{review}-split.mp4"), ("solo-", f"jet-final-{variant}.mp4")]:
            movie = Path(tmp) / name
            encode_h264_from_pattern(str(Path(tmp) / (prefix + "%04d.png")), manifest["fps"], movie, crf=13)
            check_staged_video(movie, len(frames), (w, h))
            movie.replace(out / name)


def main() -> None:
    manifest = json.loads(Path(sys.argv[1]).read_text())
    if "stills" in manifest:
        return compose_staged(manifest)
    out_dir = Path(manifest["outDir"])
    out_dir.mkdir(parents=True, exist_ok=True)
    fps = int(manifest["fps"])
    jet_until = float(manifest["jetUntil"])

    untamed_paths = manifest["untamedFrames"]
    tamed_paths = manifest["tamedFrames"]
    jet_times = manifest["jetTimes"]
    sky_paths = manifest["skyFrames"]
    sky_times = manifest["skyTimes"]

    metrics: dict = {
        "fps": fps,
        "size": manifest["size"],
        "jetUntil": jet_until,
        "picksUntamed": manifest["picksUntamed"],
        "picksTamed": manifest["picksTamed"],
        "planetId": manifest["planetId"],
        "starsIdx": manifest["starsIdx"],
        "jetFrames": len(jet_times),
        "skyFrames": len(sky_times),
        "untamed": [],
        "tamed": [],
        "abDiff": [],
        "sky": [],
    }

    with tempfile.TemporaryDirectory(prefix="jet-ab-") as tmp:
        tmp_dir = Path(tmp)
        split_dir = tmp_dir / "split"
        split_dir.mkdir()

        prev_u = None
        prev_t = None
        u_deltas = []
        t_deltas = []
        for i, (t, pu, pt) in enumerate(zip(jet_times, untamed_paths, tamed_paths)):
            im_u = Image.open(pu).convert("RGB")
            im_t = Image.open(pt).convert("RGB")
            au = np.asarray(im_u)
            at = np.asarray(im_t)

            su = frame_stats(au)
            st = frame_stats(at)
            mean_d, p99_d, max_d = diff_summary(au, at)
            if prev_u is not None:
                du = float(np.mean(np.abs(au.astype(np.float32) - prev_u.astype(np.float32))))
                dt = float(np.mean(np.abs(at.astype(np.float32) - prev_t.astype(np.float32))))
                u_deltas.append(du)
                t_deltas.append(dt)
                su["frameDelta"] = round(du, 4)
                st["frameDelta"] = round(dt, 4)
            prev_u, prev_t = au, at

            metrics["untamed"].append({"i": i, "t": t, **su})
            metrics["tamed"].append({"i": i, "t": t, **st})
            metrics["abDiff"].append({
                "i": i,
                "t": t,
                "meanAbsDiff": round(mean_d, 4),
                "p99Diff": round(p99_d, 2),
                "maxDiff": max_d,
            })

            diff_str = f"meanΔ={mean_d:4.2f} p99Δ={p99_d:5.1f}"
            comp = stack_compare(im_u, im_t, t, i, len(jet_times), jet_until, diff_str)
            comp.save(split_dir / f"{i:04d}.png")

        encode_h264_from_list(untamed_paths, fps, out_dir / "jet-final-untamed.mp4", tmp_dir, "untamed")
        encode_h264_from_list(tamed_paths, fps, out_dir / "jet-final-tamed.mp4", tmp_dir, "tamed")
        encode_h264_from_pattern(str(split_dir / "%04d.png"), fps, out_dir / "jet-ab-split.mp4")
        encode_h264_from_list(sky_paths, fps, out_dir / "end-sky-15-17s-starlight-v4.mp4", tmp_dir, "sky")

    # Exact comparison PNGs
    for key in ("13.6", "14.2"):
        pair = manifest["comparePairs"][key]
        im_u = Image.open(pair["untamed"]).convert("RGB")
        im_t = Image.open(pair["tamed"]).convert("RGB")
        au, at = np.asarray(im_u), np.asarray(im_t)
        mean_d, p99_d, max_d = diff_summary(au, at)
        su, st = frame_stats(au), frame_stats(at)
        diff_str = f"meanΔ={mean_d:4.2f} p99Δ={p99_d:5.1f} clipU={su['clippedPct']:.3f}% clipT={st['clippedPct']:.3f}%"
        comp = stack_compare(im_u, im_t, float(key), None, None, jet_until, diff_str)
        comp.save(out_dir / f"jet-{key}s-compare.png")

    # Exact 16.0 s end-sky PNG
    shutil.copyfile(manifest["sky16Frame"], out_dir / "end-sky-16s-starlight-v4.png")

    # Sky transition stats
    prev_s = None
    s_deltas = []
    for i, (t, ps) in enumerate(zip(sky_times, sky_paths)):
        arr = np.asarray(Image.open(ps).convert("RGB"))
        ss = frame_stats(arr)
        if prev_s is not None:
            ds = float(np.mean(np.abs(arr.astype(np.float32) - prev_s.astype(np.float32))))
            s_deltas.append(ds)
            ss["frameDelta"] = round(ds, 4)
        prev_s = arr
        metrics["sky"].append({"i": i, "t": t, **ss})

    # Contact sheets for fast multi-frame inspection
    def nearest_idx(times: list[float], target: float) -> int:
        return min(range(len(times)), key=lambda i: abs(times[i] - target))

    jet_pick = [13.0, 13.35, 13.6, 13.9, 14.2, 14.6]
    jet_idxs = [nearest_idx(jet_times, t) for t in jet_pick]
    jet_sheet = make_contact_sheet([
        ("JET = FINAL (UNTAMED)", [(f"t={jet_times[i]:.2f}s", Image.open(untamed_paths[i]).convert("RGB")) for i in jet_idxs]),
        ("JET = FINAL-TAMED", [(f"t={jet_times[i]:.2f}s", Image.open(tamed_paths[i]).convert("RGB")) for i in jet_idxs]),
    ], thumb_w=420)
    jet_sheet.save(out_dir / "jet-key-sheet.png")

    sky_pick = [15.0, 15.5, 16.0, 16.5, 16.96]
    sky_idxs = [nearest_idx(sky_times, t) for t in sky_pick]
    sky_sheet = make_contact_sheet([
        ("END-SKY TRANSITION (STARLIGHT-V4, 15.0–17.0 s)", [(f"t={sky_times[i]:.2f}s", Image.open(sky_paths[i]).convert("RGB")) for i in sky_idxs]),
    ], thumb_w=420)
    sky_sheet.save(out_dir / "end-sky-sheet.png")

    metrics["summary"] = {
        "untamedAnyNonFinite": any(r["hasNonFinite"] for r in metrics["untamed"]),
        "untamedAnyBlack": any(r["isAllBlack"] for r in metrics["untamed"]),
        "tamedAnyNonFinite": any(r["hasNonFinite"] for r in metrics["tamed"]),
        "tamedAnyBlack": any(r["isAllBlack"] for r in metrics["tamed"]),
        "skyAnyNonFinite": any(r["hasNonFinite"] for r in metrics["sky"]),
        "skyAnyBlack": any(r["isAllBlack"] for r in metrics["sky"]),
        "untamedPeakClipPct": max(r["clippedPct"] for r in metrics["untamed"]),
        "tamedPeakClipPct": max(r["clippedPct"] for r in metrics["tamed"]),
        "untamedMaxFrameDelta": round(max(u_deltas), 4) if u_deltas else 0.0,
        "tamedMaxFrameDelta": round(max(t_deltas), 4) if t_deltas else 0.0,
        "skyMaxFrameDelta": round(max(s_deltas), 4) if s_deltas else 0.0,
        "peakAbDiff": max(metrics["abDiff"], key=lambda r: r["meanAbsDiff"]),
        "maxPostCutoffDiff": max(
            (r["maxDiff"] for r in metrics["abDiff"] if r["t"] >= jet_until),
            default=0,
        ),
    }
    (out_dir / "metrics.json").write_text(json.dumps(metrics, indent=2))
    print(json.dumps(metrics["summary"], indent=2))
    print("Outputs written to:", out_dir)


if __name__ == "__main__":
    main()
