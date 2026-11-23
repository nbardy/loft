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
img = load(path) if cmd in ("lum", "accent") else None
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
    # Events are departures from the median either way (the bird is darker than the sky's reflection,
    # but lighter than the black itself when the reflectance is low).
    base = np.median(lum)
    dev = np.abs(lum - base)
    on = dev > 0.4 * base
    dips = [i for i in range(1, len(lum)-1) if on[i] and dev[i] >= dev[i-1] and dev[i] >= dev[i+1]]
    def centroid(i):
        lo = i
        while lo > 0 and on[lo-1]: lo -= 1
        hi = i
        while hi < len(lum)-1 and on[hi+1]: hi += 1
        wts = dev[lo:hi+1]
        return float((t[lo:hi+1]*wts).sum()/wts.sum()), t[lo], t[hi]
    cs = []
    for i in dips:
        c = centroid(i)
        if not cs or abs(c[0]-cs[-1][0]) > 0.2: cs.append(c)
    print("median", round(base,3), "dip events (centroid, first, last):", [(round(a,3),round(b,3),round(c,3)) for a,b,c in cs])
    if len(cs) >= 2: print(f"lag = {cs[1][0]-cs[0][0]:.3f} s")

if cmd == "arcs":
    # arcs IMG EYE_H FOV_RAD CX CZ: the top camera looks straight down from height EYE_H at floor point (CX, CZ).
    # Dark groove pixels are split by the known arc centres (nearest predicted arc), each set gets a least-squares
    # circle fit (Kasa), reported in metres with the RMS radial error. Image axes: +x right = world +x,
    # +y down = world +z (checked against the known start and end points in the log).
    eye_h, fov, cx, cz = map(float, sys.argv[3:7])
    im = load(path); H, W = im.shape[:2]
    scale = 2 * eye_h * np.tan(fov / 2) / H
    lum = luminance(im)
    ys, xs = np.nonzero(lum < 0.03)
    wx = cx + (xs - W / 2) * scale
    wz = cz + (ys - H / 2) * scale
    pred = [(5.468, -4.223), (4.256, -2.511), (2.227, -1.978), (1.015, -0.266)]
    R = 1.0489
    d = np.stack([np.abs(np.hypot(wx - gx, wz - gz) - R) for gx, gz in pred])
    k = d.argmin(0); near = d.min(0) < 0.06
    for i, (gx, gz) in enumerate(pred):
        m = near & (k == i)
        x, z = wx[m], wz[m]
        if len(x) < 20: print(f"arc {i}: {len(x)} px, too few"); continue
        A = np.c_[2 * x, 2 * z, np.ones_like(x)]
        sol, *_ = np.linalg.lstsq(A, x * x + z * z, rcond=None)
        fx, fz = sol[0], sol[1]; fr = np.sqrt(sol[2] + fx * fx + fz * fz)
        rms = np.sqrt(np.mean((np.hypot(x - fx, z - fz) - fr) ** 2))
        print(f"arc {i}: {m.sum()} px  centre ({fx:.3f}, {fz:.3f}) m  radius {fr:.4f} m  rms {rms*1000:.1f} mm"
              f"  | predicted ({gx}, {gz}) r {R}, centre error {np.hypot(fx-gx, fz-gz)*1000:.0f} mm")
    print(f"scale {scale*1000:.2f} mm/px")

if cmd == "wave":
    # wave DIR FPS T: warm-tint profile (R - G, sRGB) down the body's middle column band, at t, t+5, t+10;
    # and the mean absolute difference over the body box between those frames.
    import os
    fps, t0 = float(sys.argv[3]), float(sys.argv[4])
    fr = lambda t: load(os.path.join(path, f"frame_{int(round(t*fps)):03d}.png"))
    a, b, c = fr(t0), fr(t0 + 5), fr(t0 + 10)
    lum = luminance(a); ys, xs = np.nonzero(lum > 0.2)
    # body: bright pixels in the middle third of the frame
    H, W = lum.shape; keep = (xs > W*0.3) & (xs < W*0.7); ys, xs = ys[keep], xs[keep]
    y0, y1, x0, x1 = ys.min(), ys.max(), xs.min(), xs.max()
    box = lambda im: im[y0:y1, x0:x1]
    d5 = np.abs(box(a) - box(b)).mean(); d10 = np.abs(box(a) - box(c)).mean()
    print(f"body box y {y0}-{y1} x {x0}-{x1}; mean |frame(t) - frame(t+5)| = {d5*255:.2f}/255, |frame(t) - frame(t+10)| = {d10*255:.2f}/255")
    cx = (x0 + x1) // 2
    for name, im in (("t", a), ("t+5", b), ("t+10", c)):
        col = im[y0:y1, cx-2:cx+3]
        tint = (col[..., 0] - col[..., 1]).mean(1)
        rows = np.array_split(tint, 10)
        print(f"  {name:5s} warm tint by tenth of height (top to tip):", " ".join(f"{r.mean()*255:4.0f}" for r in rows))

if cmd == "crawl":
    # crawl DIR: temporal second difference |f(n+1) - 2 f(n) + f(n-1)| on the body (bright, middle third)
    # against the floor, over all frames. Shimmer shows as a body value far above the floor's.
    import glob, os
    files = sorted(glob.glob(os.path.join(path, "frame_*.png")))
    ims = [luminance(load(f)) for f in files]
    H, W = ims[0].shape
    body = (ims[0] > 0.2); body[:, :int(W*0.3)] = False; body[:, int(W*0.7):] = False
    # Only the part of the body below the longest thread (threads swing fast on purpose).
    rows = np.nonzero(body.any(1))[0]; body[:rows.min() + int(0.55*(rows.max()-rows.min())), :] = False
    floor = (ims[0] < 0.2) & (ims[0] > 0.05)
    sb, sf = [], []
    for i in range(1, len(ims) - 1):
        d2 = np.abs(ims[i+1] - 2*ims[i] + ims[i-1])
        sb.append(d2[body].mean()); sf.append(d2[floor].mean())
    print(f"frames {len(ims)}; mean |second difference| body {np.mean(sb)*1000:.3f}e-3, floor {np.mean(sf)*1000:.3f}e-3; worst body frame {max(sb)*1000:.3f}e-3")

if cmd == "extent":
    # extent IMG X0 X1: vertical extent of chalk/stain pixels (body) between columns X0..X1, as a share of height.
    im = load(path); x0, x1 = int(sys.argv[3]), int(sys.argv[4])
    lum = luminance(im); mx, mn = im.max(2), im.min(2); sat = (mx - mn) / np.maximum(mx, 1e-9)
    floorish = (lum < 0.22) & (sat < 0.35)
    band = ~floorish[:, x0:x1]
    rows = np.nonzero(band.mean(1) > 0.04)[0]
    print(f"body rows {rows.min()}..{rows.max()} of {im.shape[0]}: {100*(rows.max()-rows.min()+1)/im.shape[0]:.1f}% of frame height")

if cmd == "reach":
    # reach IMG EYE_H FOV CX CZ KIND: farthest pixel of KIND (orange | body) from world (0, 0), in metres on the floor
    # plane (top camera straight down; for raised parts this overstates by the parallax H/(H - y)).
    eye_h, fov, cx, cz = map(float, sys.argv[3:7]); kind = sys.argv[7]
    im = load(path); H, W = im.shape[:2]; scale = 2 * eye_h * np.tan(fov / 2) / H
    lum = luminance(im); mx, mn = im.max(2), im.min(2); sat = (mx - mn) / np.maximum(mx, 1e-9)
    r, g, b = im[..., 0], im[..., 1], im[..., 2]
    if kind == "orange": m = (sat > 0.6) & (r > 0.5) & (r > g * 1.5)
    else: m = (lum > 0.3) & (sat < 0.25)
    ys, xs = np.nonzero(m)
    wx = cx + (xs - W/2) * scale; wz = cz + (ys - H/2) * scale
    d = np.hypot(wx, wz)
    near = d < 7.0  # the kerb (r = 9) is chalk-bright too
    wx, wz, d = wx[near], wz[near], d[near]
    print(f"{kind}: {m.sum()} px; reach from (0,0): max {d.max():.3f} m, 99.5th pct {np.percentile(d, 99.5):.3f} m; x {wx.min():.2f}..{wx.max():.2f} z {wz.min():.2f}..{wz.max():.2f}")
