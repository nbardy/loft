# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2", "pillow>=10"]
# ///
"""Compare log luminance in four spatial bands. Only reads input images.

uv run --script tools/loft-verify/bark_spectrum.py --out study.json trunk.jpg@128,128,2048 bark.png
For a standalone viewer, use --out study.html photo.jpg --pair Flat old.png new.png
The optional suffix gives source x,y,side in pixels. Without it, use the centre square.
"""
import argparse
import base64
import json
from pathlib import Path

import numpy as np
from PIL import Image

N = 512
EDGES = (2, 8, 32, 128, 224)


def sample(spec):
    name, sep, coords = spec.rpartition("@")
    path = Path(name if sep else spec)
    with Image.open(path) as im:
        w, h = im.size
        s = min(w, h)
        x, y = (w - s) // 2, (h - s) // 2
        if sep:
            x, y, s = map(int, coords.split(","))
        if min(x, y) < 0 or x + s > w or y + s > h or s < N:
            raise ValueError(f"need an in-frame square at least {N}px across in {spec}")
        # Coordinates are encoded pixels. Keep the same low-pass filter for
        # every photo, with no per-image equalisation or sharpening.
        rgb = im.crop((x, y, x+s, y+s)).convert("RGB").resize((N, N), Image.Resampling.LANCZOS)
        return path.name, (x, y, s), np.asarray(rgb)


def analyze(rgb, layers=False):
    srgb = rgb / 255.
    linear = np.where(srgb <= .04045, srgb/12.92, ((srgb+.055)/1.055)**2.4)
    y = np.log(.003 + linear @ [.2126, .7152, .0722])
    w = np.outer(np.hanning(N), np.hanning(N))
    f = np.fft.fft2((y - np.average(y, weights=w))*w, norm="forward")
    power = abs(f)**2 / (w*w).mean()
    fx = np.fft.fftfreq(N, 1/N)
    z = fx[None, :] + 1j*fx[:, None]
    r = abs(z)
    # Axial moment, insensitive to polarity. For a vertical fissure the
    # Fourier normal is horizontal. +angle means its top leans right.
    axis = (z / np.maximum(1., r))**2
    energy = power[(r >= EDGES[0]) & (r < EDGES[-1])].sum()
    if energy <= 1e-12:
        raise ValueError("no measurable texture")
    bands = []
    for lo, hi in zip(EDGES, EDGES[1:]):
        q = (r >= lo) & (r < hi)
        mass = power[q].sum()
        m = (power[q] @ axis[q]) / max(1e-15, mass)
        bands.append(dict(cycles=[lo, hi], share=mass/energy, rms=mass**.5,
                          axial=abs(m), angle_deg=np.degrees(np.angle(m))*.5,
                          vertical=float(m.real)))
    result = dict(rms=energy**.5, bands=bands)
    if layers:
        # The analysis uses the Hann window above. For the visual inverse
        # use a reflected border and raised-cosine crossovers so opposite
        # edges cannot manufacture a large crack through the crop.
        ext = np.pad(y, N//2, mode="symmetric")
        transform = np.fft.rfft2(ext)
        radius = np.hypot(np.fft.rfftfreq(2*N, 1/N)[None, :],
                          np.fft.fftfreq(2*N, 1/N)[:, None])
        def low(edge):
            t = np.clip((radius/edge-.75)*2, 0, 1)
            return .5 + .5*np.cos(np.pi*t)
        def pack(data):
            return base64.b64encode(np.clip(data, 0, 255).astype(np.uint8).tobytes()).decode()
        result["rgb"] = pack(rgb)
        result["spectrum"] = pack(255+20*np.log10(np.fft.fftshift(power)+1e-14))
        result["components"] = []
        for lo, hi in zip(EDGES, EDGES[1:]):
            component = np.fft.irfft2(transform*(low(hi)-low(lo)))
            result["components"].append(pack(128+94*component[N//2:3*N//2, N//2:3*N//2]))
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("images", nargs="+")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--layers", action="store_true", help="include raw RGB and grayscale display planes")
    p.add_argument("--pair", nargs=3, action="append", default=[], metavar=("LABEL", "OLD", "NEW"),
                   help="compare a pair of shader renders against the reference images")
    args = p.parse_args()
    html = args.out.suffix.lower() == ".html"
    if html and not args.pair and len(args.images) < 3:
        p.error("the viewer needs a reference and a shader pair")
    specs = args.images + [name for _, old, new in args.pair for name in (old, new)]
    if any(Path(name.rpartition("@")[0] or name).resolve() == args.out.resolve() for name in specs):
        p.error("output would overwrite an input image")
    rows = []
    for spec in specs:
        name, rect, rgb = sample(spec)
        item = analyze(rgb, args.layers or html)
        print(name, round(item["rms"], 3), " ".join(
            f'{b["share"]:.2f}/{b["axial"]:.2f}/{b["angle_deg"]:+.0f}' for b in item["bands"]))
        rows.append(dict(image=name, rect=rect, **item))
    payload = json.dumps(dict(size=N, rows=rows, pairs=[label for label, _, _ in args.pair]),
                         allow_nan=False)
    if html:
        template = Path(__file__).with_suffix(".html").read_text()
        # A filename can contain markup. Keep even a closing tag inside the JS data.
        payload = template.replace("/*BARK_DATA*/null", payload.replace("<", "\\u003c"))
    args.out.write_text(payload + "\n")


if __name__ == "__main__":
    main()
