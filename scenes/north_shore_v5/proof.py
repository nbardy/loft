"""Package the Loft master, the game frame and the supplied Cycles comparison.

uv run --with pillow scenes/north_shore_v5/proof.py CAPTURE_DIR CYCLES_DIR [UPLOADED_BOULDER.jpg]
CAPTURE_DIR contains master/denoised.png, master/timing.json and realtime.png. The optional JPEG selects the uploaded comparison image.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageCms, ImageDraw, ImageFont


HERO_SIZE = (2560, 1440)
CROP_BOX = (1008, 129, 2208, 1329)
SRGB = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()


def read_rgb(path, size):
    with Image.open(path) as image:
        if image.size != size:
            raise ValueError(f"{path} must be {size}, got {image.size}")
        return image.convert("RGB")


def write_webp(path, image):
    image.save(path, format="WEBP", quality=95, method=6, icc_profile=SRGB)
    with Image.open(path) as stored:
        stored.load()
        if (stored.format, stored.size, stored.info.get("icc_profile")) != ("WEBP", image.size, SRGB):
            raise ValueError(f"WebP verification failed for {path}")


def comparison(hero, crop, reference):
    width, margin, gutter = 1200, 24, 24
    sheet = Image.new("RGB", (2 * (width + margin) + gutter, 2022), (22, 25, 23))
    draw = ImageDraw.Draw(sheet)
    header = ImageFont.load_default(size=32)
    label = ImageFont.load_default(size=22)
    columns = [
        ("Pure-Math Loft v5.3  /  Apple M4 Metal", hero, crop),
        ("Blender Cycles  /  CPU", read_rgb(reference / "bespoke_hero.webp", HERO_SIZE),
         read_rgb(reference / "bespoke_crop_1x1.webp", crop.size)),
    ]
    for i, (name, wide, detail) in enumerate(columns):
        x = margin + i * (width + gutter)
        draw.text((x, 16), name, font=header, fill=(239, 240, 234))
        sheet.paste(wide.resize((width, 675), Image.Resampling.LANCZOS), (x, 64))
        draw.text((x, 753), "Native detail   1200 x 1200", font=label, fill=(214, 218, 209))
        sheet.paste(detail, (x, 798))
    return sheet


def trunk_comparison(crop, reference_crop):
    # Both inputs are the native crop at (1008, 129). Preserve pixel scale.
    panels = [("Behind the lantern", (180, 0, 500, 580)),
              ("Right foreground", (880, 185, 1200, 765))]
    sheet = Image.new("RGB", (664, 1274), (22, 25, 23))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=21)
    for column, (engine, image) in enumerate([("Pure-Math Loft v5.3", crop),
                                              ("Blender Cycles", reference_crop)]):
        x = 8 + column * 328
        draw.text((x, 8), engine, font=font, fill="white")
        for row, (label, box) in enumerate(panels):
            y = 39 + row * 614
            draw.text((x, y), label, font=font, fill=(202, 207, 198))
            sheet.paste(image.crop(box), (x, y + 27))
    return sheet


# Registered to the original master using 2,529 inlier feature matches.
# The uploaded crop is magnified 1.524x and has a dark viewer strip at its foot.
BOULDER_BOX = (1068, 773, 1695, 1329)


def boulder_comparison(hero, reference, upload):
    x, y, right, bottom = BOULDER_BOX
    size = (right-x, bottom-y)
    # Pixel centres in the upload map to (1067.667 + .656175*x, 772.842 + .656175*y).
    if upload is None:
        detail = read_rgb(reference / "bespoke_hero.webp", HERO_SIZE).crop(BOULDER_BOX)
    else:
        ref = read_rgb(upload, (956, 854))
        scale = .656175
        detail = ref.transform(size, Image.Transform.AFFINE,
            (1/scale, 0, (x-1067.667-.5)/scale+.5, 0, 1/scale, (y-772.842-.5)/scale+.5),
            resample=Image.Resampling.BICUBIC)
    sheet = Image.new("RGB", (2*size[0], size[1]+42), (22,25,23))
    draw = ImageDraw.Draw(sheet)
    for i, (name, frame) in enumerate((("Pure-Math Loft v5.3", hero.crop(BOULDER_BOX)),
                                        ("Blender Cycles", detail))):
        draw.text((i*size[0]+12, 9), name, font=ImageFont.load_default(size=20), fill="white")
        sheet.paste(frame, (i*size[0], 42))
    return sheet


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("cycles", type=Path)
    parser.add_argument("boulder_reference", type=Path, nargs="?")
    args = parser.parse_args()
    timing = json.loads((args.capture / "master/timing.json").read_text())
    if timing["spp"] != 128 or not timing["guided_oidn"]:
        raise ValueError("The master needs 128 measured samples per pixel and guided HDR OIDN")
    hero = read_rgb(args.capture / "master/denoised.png", HERO_SIZE)
    crop = hero.crop(CROP_BOX)
    game = read_rgb(args.capture / "realtime.png", (1280, 720))
    for name, frame in [
        ("north_shore_v53_hero", hero),
        ("north_shore_v53_crop_1x1", crop),
        ("north_shore_v53_realtime", game),
        ("north_shore_v53_trunk_zoom", trunk_comparison(crop,
            read_rgb(args.cycles / "bespoke_crop_1x1.webp", crop.size))),
        ("north_shore_v53_boulder_zoom", boulder_comparison(hero, args.cycles, args.boulder_reference)),
        ("v53_vs_cycles_compare", comparison(hero, crop, args.cycles)),
    ]:
        write_webp(args.capture / f"{name}.webp", frame)


if __name__ == "__main__":
    main()
