"""Score native, lossless harness frames. uv run --with pillow --with scipy measure.py ROUND"""
from pathlib import Path
import hashlib
import json
import sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = Path.home() / "git/loft/out/meta"
HERE = Path(__file__).resolve().parent
ROIS = {"ball": (380, 310), "otter": (398, 323), "photo": (580, 318)}
SIDE = 32

def load(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=float) / 255

def luma(rgb):
    return rgb @ np.array([0.2126, 0.7152, 0.0722])

def contrast(y, kind):
    x0, y0 = ROIS[kind]
    # Compute with real neighbours before cropping, including at ROI boundaries.
    hi = y - nd.gaussian_filter(y, 3)
    return float(hi[y0:y0 + SIDE, x0:x0 + SIDE].std())

def cache(scene):
    key = hashlib.sha256(scene.read_bytes())
    for sibling in sorted(scene.parent.glob("*.loft")):
        if "\nschedule " not in sibling.read_text():
            key.update(sibling.read_bytes())
    return ROOT / "fur/work" / f"{scene.stem}-{key.hexdigest()[:12]}"

def outline(mask):
    # Four-direction Crofton perimeter counts crossings with isotropic weights.
    # Trace dropouts inside the coat are not additional exterior silhouette.
    labels, _ = nd.label(mask, np.ones((3, 3)))
    areas = np.bincount(labels.ravel())[1:]
    if not len(areas):
        raise ValueError("Empty silhouette mask")
    p = np.pad(nd.binary_fill_holes(labels == (1 + np.argmax(areas))), 1)
    axial = np.sum(p[1:] != p[:-1]) + np.sum(p[:,1:] != p[:,:-1])
    diagonal = np.sum(p[1:,1:] != p[:-1,:-1]) + np.sum(p[1:,:-1] != p[:-1,1:])
    return np.pi / 8 * (axial + diagonal / np.sqrt(2))

def measure(folder):
    ref = contrast(luma(load(ROOT / "refs/otter/05.jpg")), "photo")
    print(f"Photo 05 contrast {ref:.5f}")
    for f in sorted(folder.glob("*.loft")):
        if f.stem == "fur" or "mask" in f.stem:
            continue
        kind = "ball" if "ball" in f.stem else "otter"
        d = cache(f)
        y = luma(load(d / "frame_000.png"))
        sigma = contrast(y, kind)
        shape = next((k for k in ("raised", "wave") if f"_{k}_" in f.stem), "bare")
        maskfile = next(iter(folder.glob(f"*mask_{kind}_{shape}.loft")), None)
        if maskfile is None and kind == "ball":
            maskfile = next(iter((HERE / "r02").glob(f"*mask_ball_{shape}.loft")), None)
        extra = ""
        if maskfile:
            rgb = load(cache(maskfile) / "frame_000.png")
            m = (rgb[:,:,0] - rgb[:,:,1] > 0.4) & (rgb[:,:,2] - rgb[:,:,1] > 0.4)
            groups, _ = nd.label(m & (y > 0.8), np.ones((3,3)))
            areas = np.bincount(groups.ravel())[1:]
            extra = f" mask={m.sum()} outline={outline(m):.2f} hot={max(areas, default=0)}"
        ms = json.loads((d / "timing.json").read_text())["frame_gpu_p95_ms"]
        print(f"{f.stem} sigma={sigma:.5f} ratio={sigma/ref:.3f} ms={ms:.2f}{extra}")

if __name__ == "__main__":
    measure(HERE / sys.argv[1])
