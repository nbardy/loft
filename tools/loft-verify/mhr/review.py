"""Render or audit the Loft study from a directory of packed tables."""

import argparse
import os
import struct
import subprocess
from pathlib import Path

from PIL import Image


def render(scene, size, t, target):
    inputs = ["Motion", "Encoder", "Offsets", "Basis", "Expressions", "Rest"]
    inputs += (
        ["Reference"]
        if scene == "audit"
        else ["Faces", "Ring", "Stars", "Lens", "Groom", "Scarf"]
    )
    cmd = [
        os.environ.get("LOFT", "target/lab/loft"),
        "render",
        f"scenes/bram/{scene}.loft",
        "--size",
        size,
        "--time",
        str(t),
        "--out",
        str(target),
    ]
    for name in inputs:
        file = name
        if name == "Scarf" and target.stem == "classical":
            file = "Classical"
        if name == "Reference":
            file += str(round(t * 30))
        if name == "Motion" and target.stem == "uncorrected":
            file = "Without"
        cmd += ["--table", f"{name}={folder}/{file}.bin"]
    subprocess.run(cmd, check=True)


def shot(name, angle, y, scale, t, heat=0):
    (folder / "Lens.bin").write_bytes(struct.pack("<4f", angle, y, scale, heat))
    render("main", "1536x1152", t, folder / f"{name}.webp")


parser = argparse.ArgumentParser()
parser.add_argument("folder", type=Path)
parser.add_argument("--clip", action="store_true")
parser.add_argument("--start", type=int, default=0)
args = parser.parse_args()
folder = args.folder
if args.clip:
    (folder / "Lens.bin").write_bytes(struct.pack("<4f", 0.22, 154, 23, 0))
    for i in range(args.start, 96):
        render("main", "1920x1440", i / 30, folder / f"frame{i:03}.png")
else:
    for i in (0, 14, 38, 70):
        render("audit", "256x73", i / 30, folder / "audit.png")
        pixels = Image.open(folder / "audit.png").convert("RGB")
        hist = {rgb: n for n, rgb in pixels.getcolors()}
        if hist.get((0, 255, 0)) != 18439:
            raise ValueError(f"GPU reference mismatch at {i}: {hist}")
    print("All 18,439 points agree to 0.001 cm across four poses.")
    # Zero local features only. Preserve joints and expression, so any change is the network.
    data = bytearray((folder / "Motion.bin").read_bytes())
    for i in range(96):
        start = i * 588 * 16
        data[start : start + 750 * 4] = bytes(750 * 4)
    (folder / "Without.bin").write_bytes(data)
    shot("uncorrected", -0.52, 123, 55, 1.6)
    shot("bram", 0.22, 154, 23, 1.25)
    shot("profile", -0.82, 157, 20, 0)
    shot("seated", -0.52, 123, 55, 1.6)
    shot("classical", 0.22, 141, 35, 1.6)
    shot("hybrid", 0.22, 141, 35, 1.6)
    shot("corrections", -0.52, 123, 55, 1.6, 1)
