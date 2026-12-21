"""Pixel measurements for the Auncel log. Run with `uv run --with pillow --with numpy python measure.py CMD ...`.

accent IMG            strongly saturated pixels (S > 0.5, V > 0.25) outside the orange-red band (hue 0-35, 345-360)
lum IMG x0 y0 x1 y1   mean sRGB relative luminance in a pixel box (fractions of width/height)
extent IMG            vertical extent of chalk/rust/black body pixels in the central columns (flat blockouts)
arcs IMG              fit circles to the dark trail in a `top` still (1280x800, eye 22 m up, fov 30)
series DIR cx cy r    mean luminance in a pixel disc for every frame of a clip
diff A B [box]        mean absolute difference of two frames (0-255), optionally in a box of fractions
"""
import sys, glob, math
import numpy as np
from PIL import Image

def load(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float64) / 255.0

def luminance(img):
    return img[..., 0] * 0.2126 + img[..., 1] * 0.7152 + img[..., 2] * 0.0722

def hsv(img):
    mx = img.max(-1); mn = img.min(-1); d = mx - mn
    s = np.where(mx > 0, d / np.maximum(mx, 1e-9), 0)
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    h = np.zeros_like(mx)
    dd = np.maximum(d, 1e-9)
    h = np.where(mx == r, ((g - b) / dd) % 6, h)
    h = np.where(mx == g, (b - r) / dd + 2, h)
    h = np.where(mx == b, (r - g) / dd + 4, h)
    return (h * 60) % 360, s, mx

def accent(p):
    img = load(p); h, s, v = hsv(img)
    strong = (s > 0.5) & (v > 0.25)
    band = (h <= 35) | (h >= 345)
    out = strong & ~band
    n = img.shape[0] * img.shape[1]
    print(f"{p}: strong {strong.sum()} px ({strong.sum()/n:.4%}), in band {(strong & band).sum()}, outside band {out.sum()} ({out.sum()/n:.4%})")
    if out.sum():
        hist, edges = np.histogram(h[out], bins=12, range=(0, 360))
        print("  outside-band hue histogram (30 deg bins):", hist.tolist())

def lum(p, x0, y0, x1, y1):
    img = load(p); H, W = img.shape[:2]
    box = img[int(float(y0) * H):int(float(y1) * H), int(float(x0) * W):int(float(x1) * W)]
    print(f"{p} box ({x0},{y0})-({x1},{y1}): luminance {luminance(box).mean():.3f}")

def extent(p):
    img = load(p); H, W = img.shape[:2]
    h, s, v = hsv(img)
    L = luminance(img)
    rows = np.where(((L > 0.45) & (s < 0.25))[:, int(W * 0.3):int(W * 0.7)].any(1))[0]
    print(f"{p}: bright low-saturation rows {rows.min()}..{rows.max()} of {H} = {(rows.max()-rows.min())/H:.1%}")

def arcs(p, n=12, rc=3.0909626, r=1.0):
    img = load(p); H, W = img.shape[:2]
    f = (H / 2) / math.tan(math.radians(15)); scale = 22.0 / f
    L = luminance(img)
    ys, xs = np.where(L < 0.12)
    X = (xs - W / 2) * scale; Z = (ys - H / 2) * scale
    keep = np.hypot(X, Z) > 2.0  # away from the body and its shadow at the middle
    X, Z = X[keep], Z[keep]
    print(f"{p}: {len(X)} dark trail pixels")
    for j in range(n):
        psi = j * 2 * math.pi / n
        cx, cz = rc * math.cos(psi), rc * math.sin(psi)
        sel = np.abs(np.hypot(X - cx, Z - cz) - r) < 0.12
        # the scallop is the part of the circle outside the neighbours' circles; drop pixels of the neighbours' arcs
        for k in (j - 1, j + 1):
            q = k * 2 * math.pi / n
            dn = np.hypot(X - rc * math.cos(q), Z - rc * math.sin(q))
            sel &= (dn > r - 0.03) & (np.abs(dn - r) > 0.08)
        if sel.sum() < 30:
            print(f"  arc {j:2d}: {sel.sum()} px, not scored"); continue
        x, z = X[sel], Z[sel]
        A = np.c_[2 * x, 2 * z, np.ones_like(x)]
        b = x * x + z * z
        (a0, b0, c0), *_ = np.linalg.lstsq(A, b, rcond=None)
        rad = math.sqrt(c0 + a0 * a0 + b0 * b0)
        err = np.sqrt(np.mean((np.hypot(x - a0, z - b0) - rad) ** 2))
        span = np.degrees(np.ptp(np.unwrap(np.sort(np.arctan2(z - b0, x - a0)))))
        print(f"  arc {j:2d}: {sel.sum():4d} px  centre ({a0:+.3f}, {b0:+.3f}) [pred ({cx:+.3f}, {cz:+.3f})] "
              f"|c| {math.hypot(a0, b0):.3f}  r {rad:.3f}  rms {err*100:.2f} cm  span {span:.0f} deg")

def series(d, cx, cy, rad):
    frames = sorted(glob.glob(f"{d}/frame_*.png"))
    for i, p in enumerate(frames):
        img = load(p); H, W = img.shape[:2]
        yy, xx = np.mgrid[:H, :W]
        m = np.hypot(xx - float(cx), yy - float(cy)) < float(rad)
        print(f"{i:4d} {luminance(img)[m].mean():.4f}")

def diff(a, b, *box):
    A, B = load(a), load(b)
    if box:
        H, W = A.shape[:2]; x0, y0, x1, y1 = map(float, box)
        sl = (slice(int(y0 * H), int(y1 * H)), slice(int(x0 * W), int(x1 * W)))
        A, B = A[sl], B[sl]
    print(f"diff {a} {b}: {np.abs(A - B).mean() * 255:.3f}")

if __name__ == "__main__":
    {"accent": accent, "lum": lum, "extent": extent, "arcs": arcs, "series": series, "diff": diff}[sys.argv[1]](*sys.argv[2:])
