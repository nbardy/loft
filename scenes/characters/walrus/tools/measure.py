"""Measures a round's stills against the brief's tests.
  uv run --no-project --with pillow --with numpy --with scipy python tools/measure.py ROUND [mask|plain ...]
- every still: area of the largest connected region with display luma > 0.8 (brief: under 30 px except brass/iron)
- *_mask stills: writes a 200 px wide black-on-white silhouette strip to ~/git/loft/out/meta/boss/walrus/ROUND/sil200.png
"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage

root = Path.home() / "git/loft/out/meta/boss/walrus"
rnd = sys.argv[1]
d = root / rnd
sil = []
for p in sorted(q for q in d.glob("*.webp") if q.stem.count(".") == 0):
    im = np.asarray(Image.open(p).convert("RGB")).astype(float) / 255.0
    luma = 0.2126 * im[..., 0] + 0.7152 * im[..., 1] + 0.0722 * im[..., 2]
    lab, n = ndimage.label(luma > 0.8) if not ('mask' in p.stem) else (np.zeros_like(luma, int), 0)
    big = int(np.bincount(lab.ravel())[1:].max()) if n else 0
    tag = ""
    if ('mask' in p.stem):
        m = (luma < 0.5) if np.median(luma) > 0.5 else (luma > 0.3)   # white-sky masks: figure is black
        # crop to the figure, pad, downscale to 200 px wide
        ys, xs = np.where(m)
        if len(xs):
            x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
            pad = 20
            crop = (~m)[max(y0 - pad, 0):y1 + pad, max(x0 - pad, 0):x1 + pad].astype(np.uint8) * 255
            ci = Image.fromarray(crop).resize((200, round(200 * crop.shape[0] / crop.shape[1])), Image.Resampling.LANCZOS)
            sil.append((p.stem, ci))
            tag = f" fig {x1-x0}x{y1-y0}px aspect w/h {(x1-x0)/(y1-y0):.2f}"
    print(f"{p.stem:28s} largest >0.8 region {big:6d} px{tag}")
if sil:
    H = max(i.height for _, i in sil)
    strip = Image.new("L", (210 * len(sil), H + 6), 200)
    for k, (_, i) in enumerate(sil):
        strip.paste(i, (210 * k + 5, 3))
    strip.save(d / "sil200.png")
    print("silhouettes", d / "sil200.png", [s for s, _ in sil])
