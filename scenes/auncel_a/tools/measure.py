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


def game(beauty, ids, body=(28, 28, 28), dish=(113, 60, 88)):
    """Body extent, luminance of body / ground / dish, stain profile and accent split by height, from an id AOV."""
    a = load(beauty)
    ida = np.asarray(Image.open(ids))[..., :3]
    mb = np.all(ida == body, -1)
    md = np.all(ida == dish, -1)
    counts = {}
    for c, n in zip(*np.unique(ida.reshape(-1, 3), axis=0, return_counts=True)):
        counts[tuple(int(x) for x in c)] = int(n)
    big = sorted(counts.items(), key=lambda t: -t[1])[:2]
    mg = np.zeros_like(mb)
    for c, _ in big:
        if c != body:
            mg |= np.all(ida == c, -1)
    rows = np.nonzero(mb.any(1))[0]
    rows_all = np.nonzero((mb | md).any(1))[0]
    H = a.shape[0]
    print(f"body rows {rows.min()}..{rows.max()} (with dish {rows_all.min()}..{rows_all.max()}): {(rows_all.max() - rows_all.min() + 1) / H * 100:.1f}% of frame height")
    L = lum(a)
    print(f"luminance (sRGB-weighted mean): body {L[mb].mean():.3f} (lit half {np.percentile(L[mb], 75):.3f}), ground {L[mg].mean():.3f}, dish {L[md].mean() if md.any() else float('nan'):.3f}")
    # profile along the body, tip to rim, in 12 bands of the body's own height
    tip, top = rows.max(), rows.min()
    prof = []
    for k in range(12):
        y0 = int(tip - (k + 1) * (tip - top) / 12); y1 = int(tip - k * (tip - top) / 12)
        m = mb.copy(); m[:y0] = False; m[y1 + 1:] = False
        prof.append(round(float(L[m].mean()), 3) if m.any() else None)
    print("body luminance by twelfths, tip first:", prof)
    h, s, v = hsv(a)
    sat = (s > 0.55) & (v > 0.3)
    band = sat & ((h <= 30) | (h >= 340))
    print(f"strongly saturated px: {int(sat.sum())}, in 340-30 deg: {int(band.sum())} ({band.sum() / max(sat.sum(), 1) * 100:.2f}%); on body {int((sat & mb).sum())}, elsewhere {int((sat & ~mb).sum())}")


def lag(d, start, fps, cx=320, dish=(320, 190, 40)):
    """Seed (bright blob) and its reflection (mid-grey blob inside the dark dish): times each crosses column cx."""
    import glob
    fs = sorted(glob.glob(f"{d}/frame_*.png"))
    seed, refl = [], []
    X, Y = np.meshgrid(np.arange(640), np.arange(400))
    inside = (X - dish[0]) ** 2 + (Y - dish[1]) ** 2 < (dish[2] - 6) ** 2
    for i, f in enumerate(fs):
        L = lum(load(f))
        t = start + i / fps
        b = L > 0.8
        near = np.zeros_like(b)
        if b.sum() > 20:
            sx, sy = X[b].mean(), Y[b].mean()
            seed.append((t, sx))
            near = (X - sx) ** 2 + (Y - sy) ** 2 < 45 ** 2
        r = inside & (L > 0.25) & (L < 0.7) & ~near
        if r.sum() > 8:
            refl.append((t, X[r].mean()))
    def cross(tr):
        for (t0, x0), (t1, x1) in zip(tr, tr[1:]):
            if (x0 - cx) * (x1 - cx) <= 0 and x1 != x0:
                return t0 + (cx - x0) / (x1 - x0) * (t1 - t0)
    a, b = cross(seed), cross(refl)
    print(f"seed frames {len(seed)}, reflection frames {len(refl)}; seed crosses x={cx} at t={a}, reflection at t={b}; lag = {None if a is None or b is None else round(b - a, 3)} s")
    if refl:
        print("  reflection track:", [(round(t, 2), round(x, 1)) for t, x in refl[:: max(1, len(refl) // 8)]])


def arcs(path, eye=(0.0, 12.0, 0.6), at=(0.0, 0.0, 0.0), fov=38.0):
    """Unproject dark groove pixels of a top still to the ground plane and fit one circle per predicted arc."""
    a = load(path)
    H, W = a.shape[:2]
    L = lum(a)
    e, t = np.array(eye), np.array(at)
    f = (t - e) / np.linalg.norm(t - e)
    r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r)
    u = np.cross(r, f)
    k = (H / 2) / np.tan(np.radians(fov) / 2)
    ys, xs = np.nonzero(L < 0.09)
    d = f[None] + r[None] * ((xs - W / 2) / k)[:, None] + u[None] * (-(ys - H / 2) / k)[:, None]
    s = -e[1] / d[:, 1]
    P = e[None] + d * s[:, None]
    X, Z = P[:, 0], P[:, 2]
    pred = [(-1.192424, 0.350785), (0.022730, -0.350784), (1.237883, 0.350785)]
    R0 = 0.701569
    dist = np.stack([np.abs(np.hypot(X - cx, Z - cz) - R0) for cx, cz in pred])
    near = dist.min(0) < 0.05
    lab = dist.argmin(0)
    for i, (cx, cz) in enumerate(pred):
        m = near & (lab == i)
        if m.sum() < 30:
            print(f"arc {i}: only {int(m.sum())} groove pixels"); continue
        x, z = X[m], Z[m]
        A = np.stack([2 * x, 2 * z, np.ones_like(x)], 1)
        sol, *_ = np.linalg.lstsq(A, x * x + z * z, rcond=None)
        c = sol[:2]; rad = np.sqrt(sol[2] + c @ c)
        err = np.hypot(x - c[0], z - c[1]) - rad
        ang = np.degrees(np.ptp(np.unwrap(np.arctan2(z - c[1], x - c[0]))))
        print(f"arc {i}: {int(m.sum())} px, centre ({c[0]:.3f}, {c[1]:.3f}) vs predicted ({cx:.3f}, {cz:.3f}), radius {rad:.3f} vs {R0:.3f}, rms error {np.sqrt((err ** 2).mean()) * 1000:.1f} mm, spans {ang:.0f} deg")


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    if cmd == "accent":
        for p in args:
            accent(p)
    elif cmd == "region":
        region(args[0], tuple(int(x) for x in args[1:5]))
    elif cmd == "game":
        game(args[0], args[1])
    elif cmd == "lag":
        lag(args[0], float(args[1]), float(args[2]))
    elif cmd == "arcs":
        arcs(args[0])
    elif cmd == "diff":
        diff(args[0], args[1], tuple(int(x) for x in args[2:6]) if len(args) > 2 else None)
