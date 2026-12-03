"""Package matched wide frames and native boulder crops from loft-tools run."""

import argparse
from pathlib import Path

from PIL import Image, ImageCms, ImageDraw, ImageFont

SIZE = (1280, 720)
# Keep the creek, the exposed face under the lantern, and its moss crown.
BOULDER = (655, 700, 1935, 1420)
SRGB = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()


def read(path, size):
    with Image.open(path) as frame:
        if frame.size != size:
            raise ValueError(f"{path} must be {size}, got {frame.size}")
        return frame.convert("RGB")


def save(path, frame):
    frame.save(path, quality=95, method=6, icc_profile=SRGB)
    with Image.open(path) as stored:
        stored.load()
        if (stored.format, stored.size, stored.info.get("icc_profile")) != ("WEBP", frame.size, SRGB):
            raise ValueError(f"Failed to verify {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    plate = Image.new("RGB", (2560, 1528), (24, 28, 25))
    draw = ImageDraw.Draw(plate)
    for column, (version, label) in enumerate(((5, "BEFORE"), (6, "AFTER"))):
        wide = read(args.captures / f"v{version}_main_1280.png", SIZE)
        zoom = read(args.captures / f"v{version}_main_2560.png", (2560, 1440)).crop(BOULDER)
        for row, (name, view) in enumerate((("Forest", wide), ("Boulder and creek", zoom))):
            x, y = column * SIZE[0], row * 764
            draw.text((x+16, y+8), f"v{version}   {label}    /    {name}",
                      font=ImageFont.load_default(size=23), fill=(235, 238, 229))
            plate.paste(view, (x, y+44))
        if version == 6:
            save(args.out / "forest_v6_hero.webp", wide)
            save(args.out / "forest_v6_boulder_zoom.webp", zoom)
    save(args.out / "forest_v5_vs_v6_before_after.webp", plate)


if __name__ == "__main__":
    main()
