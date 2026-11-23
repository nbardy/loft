# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow"]
# ///
"""Measurements for the Auncel log. Inputs are lossless PNG frames.

uv run scenes/auncel_c/measure.py accent FRAME.png
uv run scenes/auncel_c/measure.py luma FRAME.png x0 y0 x1 y1 [...]      mean sRGB luma of boxes
uv run scenes/auncel_c/measure.py lag DIR fps start cx cy r            bright pixels inside the dish per frame
uv run scenes/auncel_c/measure.py diff A.png B.png [mask_x0 y0 x1 y1]  mean abs difference
uv run scenes/auncel_c/measure.py arcs TOP.png                         fit circles to the groove from `top`
uv run scenes/auncel_c/measure.py crawl DIR x0 y0 x1 y1                high-pass temporal flicker in a box
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image


def load(path):
    return np.asarray(Image.open(path).convert("RGB")).astype(np.float64) / 255.0


def luma(img):
    return img @ np.array([0.2126, 0.7152, 0.0722])


def hsv(img):
    mx = img.max(-1)
    mn = img.min(-1)
    d = mx - mn
    s = np.where(mx > 0, d / np.maximum(mx, 1e-9), 0)
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    h = np.zeros_like(mx)
    safe = np.maximum(d, 1e-9)
    h = np.where(mx == r, ((g - b) / safe) % 6, h)
    h = np.where(mx == g, (b - r) / safe + 2, h)
    h = np.where(mx == b, (r - g) / safe + 4, h)
    return h * 60.0, s, mx


def accent(path):
    h, s, v = hsv(load(path))
    strong = (s > 0.55) & (v > 0.25)
    band = (h >= 345) | (h <= 35)
    n = int(strong.sum())
    out = int((strong & ~band).sum())
    print(f"strongly saturated (S>0.55, V>0.25): {n} px of {s.size}; outside the orange-red band 345..35 deg: {out}")
    if out:
        hs = h[strong & ~band]
        print("  hues outside:", np.percentile(hs, [5, 50, 95]).round(1))


def lumas(path, boxes):
    y = luma(load(path)) * 255
    for i in range(0, len(boxes), 4):
        x0, y0, x1, y1 = map(int, boxes[i:i + 4])
        print(f"box {x0},{y0}-{x1},{y1}: mean sRGB luma {y[y0:y1, x0:x1].mean():.1f}")


def lag(folder, fps, start, cx, cy, r):
    frames = sorted(Path(folder).glob("frame_*.png"))
    ys = [luma(load(f)) for f in frames]
    # The dish moves with the precession: find the black disc in each frame
    # (dark pixels near the given centre) and cut a patch centred on it.
    patches = []
    R = int(r)
    # Place the dish exactly: its centre is 3.95 m up the axis, which precesses
    # by 0.014 rad once every 10 s (pose.loft), seen from the dish camera.
    hgt, wid = ys[0].shape
    eye, f, rgt, up, k = cam_basis([-4.3392, 9.5, 0.55], [-4.3392, 3.94, 0.0], 34, wid, hgt)
    for i, y in enumerate(ys):
        t = start + i / fps
        tx, tz = 0.014 * math.cos(2 * math.pi * t / 10), 0.014 * math.sin(2 * math.pi * t / 10)
        c = np.array([-4.3392 + 3.95 * tx, 0.01 + 3.95, 3.95 * tz]) - eye
        z = c @ f
        mx = int(round((c @ rgt / z / (k * wid / hgt) + 1) * wid / 2 - 0.5))
        my = int(round((1 - c @ up / z / k) * hgt / 2 - 0.5))
        patches.append(y[my - R:my + R, mx - R:mx + R])
    P = np.stack(patches)
    yy, xx = np.mgrid[-R:R, -R:R]
    inside = xx ** 2 + yy ** 2 < (0.85 * R) ** 2
    # The reflected clouds drift slowly; a bird crosses in under a second.
    # Compare each frame with the median of the frames 1 to 1.5 s either side.
    k0, k1 = int(fps), int(1.5 * fps)
    counts = []
    for i in range(len(P)):
        idx = [j for j in range(i - k1, i + k1 + 1) if 0 <= j < len(P) and abs(j - i) >= k0]
        base = np.median(P[idx], axis=0)
        counts.append(int(((np.abs(P[i] - base) > 0.03) & inside).sum()))
    t = start + np.arange(len(counts)) / fps
    c = np.array(counts, dtype=float)
    print("t, bright px in dish:")
    print(" ".join(f"{a:.2f}:{b}" for a, b in zip(t, counts)))
    # Split into bumps separated by empty frames, centroid of each.
    bumps, cur = [], []
    for ti, ci in zip(t, c):
        if ci > 0:
            cur.append((ti, ci))
        elif cur:
            bumps.append(cur)
            cur = []
    if cur:
        bumps.append(cur)
    cents = [sum(a * b for a, b in bp) / sum(b for _, b in bp) for bp in bumps]
    print("bump centroids (s):", [round(x, 3) for x in cents])
    if len(cents) >= 2:
        print(f"lag = {cents[1] - cents[0]:.3f} s")


def diff(a, b, box):
    A, B = load(a), load(b)
    if box:
        x0, y0, x1, y1 = map(int, box)
        A, B = A[y0:y1, x0:x1], B[y0:y1, x0:x1]
    d = np.abs(A - B).mean() * 255
    print(f"mean abs diff {d:.3f} (8-bit levels); px over 8 levels: {(np.abs(A - B).max(-1) > 8 / 255).mean() * 100:.2f}%")


def cam_basis(eye, at, fov_deg, w, h):
    eye, at = np.array(eye, float), np.array(at, float)
    f = at - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    return eye, f, r, u, math.tan(math.radians(fov_deg) / 2)


def camera(eye, at, fov_deg, w, h):
    eye, at = np.array(eye, float), np.array(at, float)
    f = at - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    k = math.tan(math.radians(fov_deg) / 2)

    def ray(px, py):
        x = (2 * (px + 0.5) / w - 1) * k * w / h
        y = (1 - 2 * (py + 0.5) / h) * k
        d = f[None] + x[:, None] * r[None] + y[:, None] * u[None]
        return d / np.linalg.norm(d, axis=1, keepdims=True)

    return eye, ray


def arcs(path):
    img = load(path)
    hgt, wid = img.shape[:2]
    y = luma(img)
    # The groove's pale spoil: bright, thin and near-neutral against dark silt.
    _, s, _ = hsv(img)
    mask = (y > 0.38) & (y < 0.75) & (s < 0.2)
    py, px = np.nonzero(mask)
    eye, ray = camera([0, 22, 3], [0, 0, 0], 40, wid, hgt)
    d = ray(px.astype(float), py.astype(float))
    tt = -eye[1] / d[:, 1]
    gx, gz = eye[0] + tt * d[:, 0], eye[2] + tt * d[:, 2]
    R, X0 = 1.0848, -4.3392
    for k in range(4):
        cx = X0 + (2 * k + 1) * R
        sel = (np.abs(np.hypot(gx - cx, gz) - R) < 0.12) & (gz < 0.05) & (np.abs(gx - cx) < R + 0.1)
        if sel.sum() < 20:
            print(f"arc {k}: too few pixels ({sel.sum()})")
            continue
        # The pale spoil lies either side of the groove: fit the inner and the
        # outer lip as two circles; the groove is their mean.
        fits = []
        for side in (np.hypot(gx[sel] - cx, gz[sel]) < R, np.hypot(gx[sel] - cx, gz[sel]) >= R):
            x, z = gx[sel][side], gz[sel][side]
            A = np.c_[2 * x, 2 * z, np.ones_like(x)]
            b = x * x + z * z
            sol = np.linalg.lstsq(A, b, rcond=None)[0]
            ccx, ccz = sol[0], sol[1]
            rr = math.sqrt(sol[2] + ccx * ccx + ccz * ccz)
            err = np.sqrt(np.mean((np.hypot(x - ccx, z - ccz) - rr) ** 2))
            fits.append((ccx, ccz, rr, err, len(x)))
        (ax, az, ar, ae, an), (bx, bz, br, be, bn) = fits
        print(f"arc {k}: centre ({(ax + bx) / 2:.3f}, {(az + bz) / 2:.3f}) m, radius {(ar + br) / 2:.3f} m "
              f"(lips {ar:.3f} and {br:.3f}), rms fit error {ae * 1000:.1f} / {be * 1000:.1f} mm over {an}/{bn} px "
              f"(pixel is {22 * 2 * math.tan(math.radians(20)) / hgt * 1000:.1f} mm)")


def crawl(folder, box):
    x0, y0, x1, y1 = map(int, box)
    frames = [luma(load(f))[y0:y1, x0:x1] for f in sorted(Path(folder).glob("frame_*.png"))]
    hp = []
    for a, b in zip(frames, frames[1:]):
        d = b - a
        # Remove motion at the scale of the body: subtract a 9x9 box blur of the difference.
        k = 9
        pad = np.pad(d, k // 2, mode="edge")
        c = np.cumsum(np.cumsum(pad, 0), 1)
        c = np.pad(c, ((1, 0), (1, 0)))
        blur = (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)
        hp.append(np.abs(d - blur).mean() * 255)
    print(f"high-pass frame-to-frame change: mean {np.mean(hp):.3f}, max {np.max(hp):.3f} (8-bit levels)")


cmd = sys.argv[1]
a = sys.argv[2:]
if cmd == "accent":
    accent(a[0])
elif cmd == "luma":
    lumas(a[0], a[1:])
elif cmd == "lagpair":
    # lagpair WITH WITHOUT fps start cx cy r: the probe bird and its reflection are
    # what differs between a render with the probe birds and one without.
    fps, start = float(a[2]), float(a[3])
    fa, fb = sorted(Path(a[0]).glob("frame_*.png")), sorted(Path(a[1]).glob("frame_*.png"))
    cx, cy, r = float(a[4]), float(a[5]), float(a[6])
    rows = []
    for i, (x, y) in enumerate(zip(fa, fb)):
        d = np.abs(luma(load(x)) - luma(load(y)))
        yy, xx = np.mgrid[0:d.shape[0], 0:d.shape[1]]
        ins = (xx - cx) ** 2 + (yy - cy) ** 2 < r * r
        rows.append((start + i / fps, int(((d > 0.02) & ins).sum()), int(((d > 0.02) & ~ins).sum())))
    print(" ".join(f"{t:.2f}:{n}/{o}" for t, n, o in rows))
    ev = [(t, n) for t, n, _ in rows if n > 0]
    bumps, cur, last = [], [], None
    for t, n in ev:
        if last is not None and t - last > 1.5 / fps:
            bumps.append(cur); cur = []
        cur.append((t, n)); last = t
    if cur: bumps.append(cur)
    c = [sum(t * n for t, n in b) / sum(n for _, n in b) for b in bumps]
    print("bumps inside the circle (s):", [round(x, 3) for x in c])
    if len(c) >= 2: print(f"lag = {c[1] - c[0]:.3f} s")
elif cmd == "lag":
    lag(a[0], float(a[1]), float(a[2]), float(a[3]), float(a[4]), float(a[5]))
elif cmd == "diff":
    diff(a[0], a[1], a[2:] or None)
elif cmd == "arcs":
    arcs(a[0])
elif cmd == "crawl":
    crawl(a[0], a[1:])
