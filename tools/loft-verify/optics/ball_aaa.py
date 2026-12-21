"""Run from checkout root with agent-build --gpu-share uv run --with pillow tools/loft-verify/optics/ball_aaa.py."""
import argparse
import math
import struct
import subprocess
from pathlib import Path

from PIL import Image

LOFT = Path("/Users/nicholasbardy/git/loft/target/lab/loft")
STUDY = Path("scenes/optics_aaa/ball")
WORK = Path("out/ball_aaa")
GALLERY = Path("/Users/nicholasbardy/git/loft/out/optics_library_aaa")
PASSES = {"aaa": 0, "fast": 0, "caustic": 1, "reflection": 2, "transmission": 3, "indirect": 4, "pencil": 5}


def run(name, preview):
    pencil = name == "pencil"
    spp = 0 if name == "fast" else 24 if preview else 128
    size = "4096x2048" if pencil else "800x500" if preview else "1536x960"
    scene = WORK / f"{name}.loft"
    output = scene.with_suffix(".png")
    data = (STUDY / "main.loft").read_text()
    data = data.replace('"ball.wgsl"', f'"../../{STUDY}/ball.wgsl"')
    data = data.replace("SPP: 128u", f"SPP: {spp}u").replace("PASS_ID: 0u", f"PASS_ID: {PASSES[name]}u")
    if pencil:
        data = data.replace("STOP_MM: 24.0", "STOP_MM: 0.5")
    scene.write_text(data)
    subprocess.run([LOFT, "render", scene, "--size", size, "--out", output], check=True)
    if pencil:
        # One f32 per 32 pixels, least significant bit first.
        pixels = Image.open(output)
        lookup = {i: int(f"{i:08b}"[::-1], 2) for i in range(256)}
        packed = pixels.convert("1", dither=Image.Dither.NONE).tobytes()
        w = struct.unpack("<262144f", bytes(lookup[v] for v in packed))
        x = 27 + sum((i % 512 + 0.5) * a for i, a in enumerate(w)) / (16 * sum(w))
        print(f"1 mm white pencil centroid at x={x:.4f} mm, decoded chart power={sum(w):.5f}")
        # Normal-incidence Fresnel losses and an 80 mm chord at the d line.
        # Allow 1% for dispersion and finite stop width.
        f = ((1.5168 - 1) / (1.5168 + 1)) ** 2
        expected = (1 - f) ** 2 * math.exp(-0.16 * 0.08)
        assert abs(x - 42.96) < 0.1 and abs(sum(w) / expected - 1) < 0.01
    elif not preview:
        Image.open(output).save(GALLERY / f"ball-{name}.webp", quality=95)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*")
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args()
    WORK.mkdir(parents=True, exist_ok=True)
    GALLERY.mkdir(parents=True, exist_ok=True)
    for name in args.names or ["pencil", "fast", "aaa", "caustic", "reflection", "transmission", "indirect"]:
        run(name, args.preview)
