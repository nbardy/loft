"""Bake reference samples for the pinned Loft CLI. Run with uv and Pillow, NumPy, SciPy.

uv run --with numpy --with pillow --with scipy scenes/north_shore_v5/swatches.py REF_DIRECTORY
Only the deterministic shader input in ignored out/ is required at scene load.
"""
import argparse
from pathlib import Path
from tempfile import NamedTemporaryFile

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
from scipy.special import ndtri

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = (
    (4, (704, 1003, 801, 1375), 17, (.145, .080, .046)),
    (2, (190, 337, 235, 419), 8, (.18, .181, .158)),
    (2, (426, 299, 493, 335), 8, (.119, .18, .017)),
    (1, (814, 1337, 908, 1470), 12, (.068, .043, .024)),
)


def sample(refs, source, box, radius, base):
    rgb = np.asarray(Image.open(refs / f"ref{source}.webp").convert("RGB").crop(box)) / 255
    linear = np.where(rgb <= .04045, rgb / 12.92, ((rgb+.055)/1.055)**2.4)
    lum = np.maximum(linear @ [.27, .64, .09], .002)
    detail = np.clip(lum / gaussian_filter(lum, radius), .15, 3.4)
    chroma = (linear + .007) / (lum[..., None] + .007)
    pigment = base * detail[..., None]**.78 * (chroma / chroma.mean((0, 1)))**.36
    for axis in (0, 1):
        t = np.clip((abs(np.linspace(-1, 1, pigment.shape[axis]))-.68)/.32, 0, 1)
        w = (.5*t*t*(3-2*t)).reshape((-1,1,1) if axis == 0 else (1,-1,1))
        pigment = pigment*(1-w) + np.flip(pigment, axis)*w
    channels = []
    for i in range(3):
        plane = np.asarray(Image.fromarray(pigment[...,i].astype("f")).resize((64,64), Image.Resampling.LANCZOS))
        values = np.sort(plane, axis=None)
        ranks = np.searchsorted(values, plane)
        channels.append(np.rint(127.5 + 38 * ndtri((ranks + .5)/values.size)).clip(0,255).astype(np.uint32))
    cdf = np.stack([np.quantile(np.asarray(Image.fromarray(pigment[...,i].astype("f")).resize((64,64), Image.Resampling.LANCZOS)), (np.arange(256)+.5)/256) for i in range(3)], axis=-1)
    quant = np.rint(np.maximum(0,cdf)**.5*255).clip(0,255).astype(np.uint32)
    return channels[0] | channels[1]<<8 | channels[2]<<16, quant[:,0] | quant[:,1]<<8 | quant[:,2]<<16


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("refs", type=Path)
    args = parser.parse_args()
    source, inv = zip(*(sample(args.refs, *s) for s in SAMPLES))
    output = ROOT / "out/north_shore_v5/exemplars.wgsl"
    output.parent.mkdir(parents=True, exist_ok=True)
    # A second scene load can start while this bake is running.
    with NamedTemporaryFile(mode="w", dir=output.parent, delete=False) as f:
        for name, arrays in (("EXEMPLAR",source), ("QUANTILE",inv)):
            words = np.stack(arrays).ravel()
            f.write(f"const {name}=array<u32,{len(words)}>(\n")
            for i in range(0,len(words),12):
                f.write(",".join(f"0x{v:06x}u" for v in words[i:i+12]) + ",\n")
            f.write(");\n")
    Path(f.name).replace(output)
    print(output)


if __name__ == "__main__":
    main()
