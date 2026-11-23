"""Pixel measurements for the Auncel log. Usage: measure.py lum IMG x,y,w,h [...] | accent IMG | extent IMG"""
import sys
import numpy as np
from PIL import Image

def load(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float64) / 255.0

def luminance(rgb):
    lin = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    return lin @ np.array([0.2126, 0.7152, 0.0722])

cmd, path = sys.argv[1], sys.argv[2]
img = load(path) if cmd != "lag" else None
if cmd == "lum":
    for box in sys.argv[3:]:
        x, y, w, h = map(int, box.split(","))
        patch = img[y:y + h, x:x + w]
        print(f"{box}: relative luminance {luminance(patch).mean():.3f}  sRGB mean {patch.mean(axis=(0,1)).round(3)}")
elif cmd == "accent":
    # Strongly saturated = HSV saturation > 0.5 and value > 0.15. Orange-red band = hue 345..40 deg.
    mx, mn = img.max(2), img.min(2)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-9), 0)
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    d = np.maximum(mx - mn, 1e-9)
    hue = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
    strong = (sat > 0.5) & (mx > 0.15)
    band = (hue >= 345) | (hue <= 40)
    n, out = strong.sum(), (strong & ~band).sum()
    print(f"strongly saturated px {n} ({100*n/strong.size:.2f}%), outside orange-red band {out} ({100*out/max(n,1):.2f}% of them)")
    if out:
        hs = hue[strong & ~band]
        print("  hues outside band, histogram 30deg bins:", np.histogram(hs, bins=12, range=(0, 360))[0].tolist())

if cmd == "lag":
    # lag DIR START FPS: luminance of a 7x7 patch at the frame centre across frame_*.png; reports the two
    # darkest dips (the bird occluding the dish, then its reflection) and their separation.
    import glob, os
    start, fps = float(sys.argv[3]), float(sys.argv[4])
    files = sorted(glob.glob(os.path.join(path, "frame_*.png")))
    lum = []
    for f in files:
        im = load(f); h, w = im.shape[:2]
        lum.append(luminance(im[h//2-3:h//2+4, w//2-3:w//2+4]).mean())
    lum = np.array(lum); t = start + np.arange(len(lum)) / fps
    print("t,lum:", " ".join(f"{a:.3f}:{b:.3f}" for a, b in zip(t, lum)))
    base = np.median(lum)
    dips = [i for i in range(1, len(lum)-1) if lum[i] <= lum[i-1] and lum[i] <= lum[i+1] and lum[i] < 0.6*base]
    def centroid(i):
        lo = i
        while lo > 0 and lum[lo-1] < 0.6*base: lo -= 1
        hi = i
        while hi < len(lum)-1 and lum[hi+1] < 0.6*base: hi += 1
        wts = base - lum[lo:hi+1]
        return float((t[lo:hi+1]*wts).sum()/wts.sum()), t[lo], t[hi]
    cs = []
    for i in dips:
        c = centroid(i)
        if not cs or abs(c[0]-cs[-1][0]) > 0.2: cs.append(c)
    print("median", round(base,3), "dip events (centroid, first, last):", [(round(a,3),round(b,3),round(c,3)) for a,b,c in cs])
    if len(cs) >= 2: print(f"lag = {cs[1][0]-cs[0][0]:.3f} s")
