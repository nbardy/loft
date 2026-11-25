"""Score the sheet's lossless render cache. Masks are matching red emission renders.
uv run --no-project --with scikit-image --with pillow measure.py ROUND [--masks MASK_DIR]
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as nd
from skimage.measure import perimeter_crofton

ROOT = Path(__file__).resolve().parent
LOFT = Path.home() / "git/loft/out/meta"
CACHE = LOFT / "fur/work"
# Boxes at native 960-pixel width. Coordinates are upper left; all are 40 x 40.
BOX = {"photo": (570, 342), "otter": (410, 313), "ball": (390, 293)}

def cache(scene):
    digest = hashlib.sha256(scene.read_bytes())
    for file in sorted(scene.parent.glob("*.loft")):
        if "\nschedule " not in file.read_text():
            digest.update(file.read_bytes())
    return CACHE / f"{scene.stem}-{digest.hexdigest()[:12]}"

def read(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=float) / 255.0

def luminance(rgb):
    return rgb @ [0.2126, 0.7152, 0.0722]

def contrast(y, kind):
    x, top = BOX[kind]
    high = y - nd.gaussian_filter(y, 3.0)
    return float(high[top:top+40, x:x+40].std())

def largest(binary):
    labels, count = nd.label(binary, np.ones((3, 3)))
    return int(np.bincount(labels.ravel())[1:].max()) if count else 0

def mask_for(scene, directory):
    mask_scene = directory / ("zmask_" + scene.name)
    if not mask_scene.exists():
        mask_scene = directory / scene.name
    rgb = read(cache(mask_scene) / "frame_000.png")
    # Pure red emission belongs only to the pelt. The scene sky has red <= blue.
    return (rgb[:,:,0] > 0.5) & (rgb[:,:,0] > rgb[:,:,1] + 0.4)

def outline(mask):
    labels, _ = nd.label(mask, np.ones((3, 3)))
    body = np.bincount(labels.ravel())[1:].argmax() + 1
    return float(perimeter_crofton(nd.binary_fill_holes(labels == body), directions=4))

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round")
    parser.add_argument("--masks", type=Path)
    args = parser.parse_args()
    ref = contrast(luminance(read(LOFT / "refs/otter/05.jpg")), "photo")
    clay = contrast(luminance(read(LOFT / "otter4/work/base-4ed9aa853fe2/frame_000.png")), "otter")
    print(f"# reference SD {ref:.5f}; clay SD {clay:.5f}; clay/photo {clay/ref:.3f}")
    print("scene,ms,SD,photo_ratio,bright_px,outline_px,outline_gain_pct")
    for scene in sorted((ROOT / args.round).glob("*.loft")):
        if scene.stem.startswith("zmask_"):
            continue
        folder = cache(scene)
        if not (folder / "frame_000.png").exists():
            continue
        kind = "ball" if "ball" in scene.stem else "otter"
        y = luminance(read(folder / "frame_000.png"))
        sd = contrast(y, kind)
        ms = json.loads((folder / "timing.json").read_text())["frame_gpu_p95_ms"]
        row = f"{scene.stem},{ms:.1f},{sd:.5f},{sd/ref:.3f}"
        if args.masks and (args.masks / scene.name).exists():
            mask = mask_for(scene,args.masks)
            length = outline(mask)
            bare = mask_for(Path("b_ball.loft" if kind == "ball" else "a_otter.loft"),args.masks)
            row += f",{largest(mask & (y > 0.8))},{length:.1f},{100*(length/outline(bare)-1):.1f}"
        print(row)
