"""Largest connected region (8-connectivity) of display luma above 0.8 in each picture, and its area in pixels.
    uv run --no-project --with pillow --with numpy --with scipy python3 bright.py PICTURE...
Luma is Rec. 709 on the display RGB of the saved webp at 960x720."""
import sys
import numpy as np
from PIL import Image
from scipy import ndimage

for p in sys.argv[1:]:
    a = np.asarray(Image.open(p).convert("RGB"), dtype=float) / 255.0
    y = a @ np.array([0.2126, 0.7152, 0.0722])
    lab, n = ndimage.label(y > 0.8, structure=np.ones((3, 3)))
    sizes = np.bincount(lab.ravel())[1:] if n else np.array([0])
    big = int((sizes > 30).sum())
    order = np.argsort(-sizes)[:3]
    boxes = ndimage.find_objects(lab)
    desc = []
    for o in order:
        if n and sizes[o] > 30:
            sl = boxes[o]
            desc.append(f"{sizes[o]}px at x {sl[1].start}-{sl[1].stop}, y {sl[0].start}-{sl[0].stop}")
    print("   top:", "; ".join(desc))
    print(f"{p.split('/')[-2]}/{p.split('/')[-1]:18s} regions > 0.8: {n:5d}; largest {sizes.max():6d} px; regions over 30 px: {big}")
