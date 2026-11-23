# Pixel measurements for the Auncel log. Inputs are lossless PNGs. Run: uv run --with numpy --with pillow python measure.py CMD ...
import sys, colorsys
import numpy as np
from PIL import Image


def load(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float32) / 255.0


def lum(a):
    return 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]


def hsv(a):
    mx, mn = a.max(-1), a.min(-1)
    s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    d = np.maximum(mx - mn, 1e-6)
    h = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
    return h, s, mx


def accent(path, smin=0.55, vmin=0.3):
    a = load(path)
    h, s, v = hsv(a)
    m = (s > smin) & (v > vmin)
    n = int(m.sum())
    band = m & ((h <= 30) | (h >= 340))
    rows = np.nonzero(m)[0]
    print(f"accent {path}: strongly saturated px={n} ({n / m.size * 100:.3f}%), in orange-red 340-30 deg: {int(band.sum())} ({band.sum() / max(n, 1) * 100:.2f}%)")
    if n:
        hh = h[m]
        print("  hue histogram (30 deg bins):", np.histogram(hh, bins=12, range=(0, 360))[0].tolist())
        print(f"  rows of saturated px: {rows.min()}..{rows.max()} median {int(np.median(rows))}")


def region(path, box):
    x0, y0, x1, y1 = box
    a = load(path)[y0:y1, x0:x1]
    print(f"region {box}: mean sRGB {a.reshape(-1, 3).mean(0).round(3).tolist()} luminance {lum(a).mean():.3f}")


def diff(p, q, box=None):
    a, b = load(p), load(q)
    if box:
        x0, y0, x1, y1 = box
        a, b = a[y0:y1, x0:x1], b[y0:y1, x0:x1]
    d = np.abs(a - b) * 255
    print(f"diff {p} vs {q} {box}: mean {d.mean():.3f}/255, max {d.max():.0f}, px>4: {(d.max(-1) > 4).mean() * 100:.2f}%")


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    if cmd == "accent":
        for p in args:
            accent(p)
    elif cmd == "region":
        region(args[0], tuple(int(x) for x in args[1:5]))
    elif cmd == "diff":
        diff(args[0], args[1], tuple(int(x) for x in args[2:6]) if len(args) > 2 else None)
