"""Package and measure the native North Shore captures, their crop and proof plate."""
import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms, ImageDraw, ImageFilter, ImageFont

import forest_stats


BEAUTY = ("north_shore_realtime_game.webp", "north_shore_4k_pathtrace.webp")
CROP = (1440, 180, 2760, 1500)


def webp(im, path, icc):
    """Encode VP8 and retain channel headroom after its 4:2:0 reconstruction."""
    import tempfile

    rgb = np.asarray(im.convert("RGB"), dtype=np.float32)
    height, width, _ = rgb.shape
    if width % 2 or height % 2:
        raise ValueError("the North Shore delivery formats must have even dimensions")
    luma = rgb @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
    cb = (rgb[:, :, 2] - luma) / 1.772
    cr = (rgb[:, :, 0] - luma) / 1.402
    # Fit the chroma grid to the VP8 decoder's bilinear reconstruction.
    # A thin neutral sky gap is particularly sensitive to green colour bleed.
    # An independent box average cannot account for its four shared samples.
    chroma_range = rgb.max(axis=2) - rgb.min(axis=2)
    weight = 1 + 32 * np.exp(-(chroma_range / 19)**2) * (.25 + (luma / 135)**2)

    def reconstruct(chroma):
        return np.asarray(Image.fromarray(chroma).resize((width, height), Image.Resampling.BILINEAR))

    def transpose_axis(full):
        even, odd = full[:, ::2], full[:, 1::2]
        half = .75 * (even + odd)
        half[:, :-1] += .25 * even[:, 1:]
        half[:, 1:] += .25 * odd[:, :-1]
        half[:, 0] += .25 * even[:, 0]
        half[:, -1] += .25 * odd[:, -1]
        return half

    def adjoint(plane):
        return transpose_axis(transpose_axis(plane).T).T

    def fit(plane):
        diagonal = adjoint(weight)
        x = adjoint(weight * plane) / diagonal
        residual = adjoint(weight * (plane - reconstruct(x)))
        scaled = residual / diagonal
        direction = scaled.copy()
        for _ in range(12):
            product = adjoint(weight * reconstruct(direction))
            previous = np.sum(residual * scaled)
            step = previous / max(np.sum(direction * product), 1e-16)
            x += step * direction
            residual -= step * product
            scaled = residual / diagonal
            direction = scaled + direction * (np.sum(residual * scaled) / max(previous, 1e-16))
        return x

    cb, cr = fit(cb), fit(cr)
    blue = 1.772 * reconstruct(cb)
    red = 1.402 * reconstruct(cr)
    green = -(0.299 * red + 0.114 * blue) / 0.587
    # Preserve chroma; move luminance only where the reconstructed colour
    # would exceed SDR gamut. The codec can still ring at a sharp silhouette.
    lower = 8.5 - np.minimum(np.minimum(red, green), blue)
    upper = 247 - np.maximum(np.maximum(red, green), blue)
    y = np.clip(luma, lower, upper)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        raw, encoded = work / "frame.yuv", work / "frame.webp"
        profile = work / "srgb.icc"
        profile.write_bytes(icc)
        for attempt in range(14):
            planes = (16 + y * (219 / 255), 128 + cb * (224 / 255), 128 + cr * (224 / 255))
            with raw.open("wb") as stream:
                for plane in planes:
                    np.rint(plane).clip(0, 255).astype(np.uint8).tofile(stream)
            subprocess.run(["cwebp", "-quiet", "-s", str(width), str(height), "-q", "95",
                            "-m", "6", "-sns", "0", "-f", "0", str(raw), "-o", str(encoded)], check=True)
            with Image.open(encoded) as compressed:
                decoded = np.asarray(compressed.convert("RGB"))
            low = np.any(decoded == 0, axis=2)
            high = np.any(decoded == 255, axis=2)
            if not low.any() and not high.any():
                subprocess.run(["webpmux", "-set", "icc", str(profile), str(encoded), "-o", str(path)],
                               check=True, capture_output=True)
                return
            if attempt >= 3:
                # One chroma sample can serve both a dark twig and a bright gap.
                # If their luma corrections conflict, reduce only that block's
                # colour excursion. Include the chroma reconstruction footprint.
                affected = (low | high).reshape(height // 2, 2, width // 2, 2).any((1, 3))
                radius = 3 if attempt < 7 else 9
                affected = np.asarray(Image.fromarray(affected).convert("L").filter(
                    ImageFilter.MaxFilter(radius))) > 0
                cb[affected] *= 0.65
                cr[affected] *= 0.65
                region = affected.repeat(2, 0).repeat(2, 1)
                margin = min(22, 7 + attempt)
                y[region] = y[region].clip(margin, 255 - margin)
            for mask, sign in ((low, 1), (high, -1)):
                if mask.any():
                    halo = np.asarray(Image.fromarray(mask).convert("L").filter(ImageFilter.MaxFilter(3))) > 0
                    y[halo] += sign * min(9.0, 3.0 + attempt)
            y = y.clip(1, 254)
        raise ValueError(f"could not preserve WebP channel headroom in {path}")


def publish_native_comparison(game, studio, previous, out, icc):
    from forest_crop import ORIGIN, WIDTH

    with Image.open(previous) as before:
        if before.size != studio.size:
            raise ValueError("the previous studio exposure must have the same native dimensions")
        window = (*ORIGIN, ORIGIN[0] + WIDTH, ORIGIN[1] + WIDTH)
        strip_height = WIDTH * studio.height // studio.width
        lower = 54 + strip_height + 63
        board = Image.new("RGB", (2 * WIDTH, lower + WIDTH), (26, 31, 29))
        draw = ImageDraw.Draw(board)
        font = ImageFont.truetype("Helvetica.ttc", 27)
        for column, (im, title) in enumerate(((before, "Round 2"), (studio, "Round 3"))):
            x = column * WIDTH
            draw.text((x + 22, 12), title + "  /  full frame", fill=(219, 224, 214), font=font)
            board.paste(im.resize((WIDTH, strip_height), Image.Resampling.LANCZOS), (x, 54))
            draw.text((x + 22, lower - 51), title + "  /  native crop", fill=(219, 224, 214), font=font)
            board.paste(im.crop(window), (x, lower))
    for image, name in ((game, "north_shore_v3_realtime"), (studio, "north_shore_v3_4k"),
                        (studio.crop(window), "north_shore_v3_crop_1x1"), (board, "v2_vs_v3_compare")):
        webp(image, out / f"{name}.webp", icc)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--raster", type=Path, required=True, help="game.png, plate.png and profile.json")
    ap.add_argument("--trace", type=Path, required=True, help="exposure.png and the bake report.json")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--references", type=Path, required=True)
    ap.add_argument("--previous", type=Path, help="archived previous-round WebPs for the comparison")
    ap.add_argument("--compare-studio", type=Path, help="package Round 3 with a prior native 4K exposure")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    srgb = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    game = Image.open(args.raster / "game.png").convert("RGB")
    trace = Image.open(args.trace / "exposure.png").convert("RGB")
    if game.size != (1280, 720) or trace.size != (3840, 2160):
        raise ValueError("expected the native 720p and 4K camera frames")
    if args.compare_studio:
        publish_native_comparison(game, trace, args.compare_studio, args.out, srgb)
        return subprocess.run([sys.executable, str(Path(forest_stats.__file__)), "--references", str(args.references),
                               "--json", str(args.out / "forest_stats_v3.json"), str(args.out / "north_shore_v3_realtime.webp"),
                               str(args.out / "north_shore_v3_4k.webp")], check=False).returncode
    plate = Image.open(args.raster / "plate.png")
    for im, name in [(game, "realtime_game"), (plate, "realtime_plate"), (trace, "4k_pathtrace")]:
        webp(im, args.out / f"north_shore_{name}.webp", srgb)
    # One source pixel per output pixel. This window contains the curtain on
    # the upper bough, the slanting frond and the tapering moss margin below the sill.
    webp(trace.crop(CROP), args.out / "north_shore_4k_crop_4x.webp", srgb)
    gate = subprocess.run([sys.executable, str(Path(forest_stats.__file__)), "--references", str(args.references),
                    "--json", str(args.out / "forest_stats.json"), *(str(args.out / n) for n in BEAUTY)], check=False)
    publish_comparison(args.raster, args.trace, args.out, srgb)
    if args.previous:
        compare_rounds(args.previous, args.out, srgb)
    proofs = ["north_shore_realtime_plate.webp", "north_shore_4k_crop_4x.webp", "north_shore_rt_vs_4k.webp"]
    if args.previous:
        proofs.append("v1_vs_v2_compare.webp")
    metrics = {name: forest_stats.measure(args.out / name) for name in proofs}
    (args.out / "proof_stats.json").write_text(json.dumps(metrics, indent=2, allow_nan=False) + "\n")
    return gate.returncode


def compare_rounds(previous, out, srgb):
    canvas = Image.new("RGB", (1920, 1184), (29, 33, 27))
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype("Arial.ttf", 26)
    for row, (directory, label) in enumerate(((previous, "Round 1"), (out, "Round 2"))):
        for col, (name, engine) in enumerate(zip(BEAUTY, ("Game", "Path trace"))):
            x, y = col * 960, row * 592
            with Image.open(directory / name) as hero:
                canvas.paste(hero.resize((960, 540), Image.Resampling.LANCZOS), (x, y))
            draw.text((x + 20, y + 550), f"{label}  /  {engine}", font=font, fill=(230, 233, 214))
    webp(canvas, out / "v1_vs_v2_compare.webp", srgb)


def publish_comparison(raster, trace, out, srgb):
    report = json.loads((out / "forest_stats.json").read_text())
    scores = {Path(name).name: row["metrics"] for name, row in report["renders"].items()}
    profile = json.loads((raster / "profile.json").read_text())
    frames = np.asarray(profile["gpu_frame_ms"])
    median, p95 = np.percentile(frames, [50, 95], method="inverted_cdf")
    steps = json.loads((trace / "report.json").read_text())["steps"]
    bake_ms = sum(row["metrics"]["gpu_ms"] for row in steps)
    spp = int(steps[-1]["id"].split("_")[1])
    batch = int(steps[0]["id"].split("_")[1])
    if batch <= 0 or [step["id"] for step in steps] != [f"spp_{n:03}" for n in range(batch, spp + 1, batch)] or not 48 <= spp <= 256:
        raise ValueError("expected a complete series of evenly spaced progressive passes")
    timing = {"adapter": profile["adapter"], "contended": profile["contended"],
              "frames": len(frames), "p50_gpu_ms": median, "p95_gpu_ms": p95,
              "peak_gpu_ms": frames.max(), "spp": spp, "progressive_batches": len(steps),
              "frames_under_16_ms": int(np.count_nonzero(frames < 16)),
              "camera_moving": len(set(profile["frame_time_bits"])) > 1,
              "path_gpu_seconds": bake_ms / 1000,
              "bake_elapsed_seconds": sum(row["elapsed_ms"] for row in steps) / 1000,
              "crop_xyxy": CROP}
    (out / "timing.json").write_text(json.dumps(timing, indent=2) + "\n")
    (out / "realtime_profile.json").write_bytes((raster / "profile.json").read_bytes())
    (out / "progressive_batches.json").write_bytes((trace / "report.json").read_bytes())
    canvas = Image.new("RGB", (1920, 690), (29, 33, 27))
    draw = ImageDraw.Draw(canvas)
    face = ImageFont.truetype("Arial.ttf", 30)
    detail = ImageFont.truetype("Arial.ttf", 23)
    for i, (name, title, mode) in enumerate(zip(
        BEAUTY, ["Real-time game", "Progressive path trace"],
        [f"1280 × 720   /   {p95:.2f} ms p95", f"3840 × 2160   /   {spp} spp   /   {bake_ms/1000:.1f} s GPU"])):
        x = i * 960
        with Image.open(out / name) as delivered:
            canvas.paste(delivered.resize((960, 540), Image.Resampling.LANCZOS), (x, 0))
        draw.text((x + 24, 552), title, font=face, fill=(230, 233, 214))
        draw.text((x + 24, 592), mode, font=detail, fill=(200, 208, 189))
        m = scores[name]
        line = (f"Green L–C  {m['corr_L_chroma_green']:.2f}     Chroma  {m['C_mean_green']:.3f}"
                f"     Range  {m['stops_p1_p99']:.1f} stops     Voids  {100*m['frac_Y_lt_0p005']:.1f}%")
        draw.text((x + 24, 635), line, font=detail, fill=(200, 208, 189))
    webp(canvas, out / "north_shore_rt_vs_4k.webp", srgb)


if __name__ == "__main__":
    raise SystemExit(main())
