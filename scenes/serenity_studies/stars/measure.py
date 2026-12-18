# Star statistics of rendered frames, read from lossless PNGs.
#   uv run --with numpy --with pillow --with scipy python measure.py stats FRAME.png...
#   uv run --with numpy --with pillow --with scipy python measure.py flicker FRAME_000.png FRAME_001.png ...
#   uv run --with numpy --with pillow --with scipy python measure.py survival LOSSLESS.png DECODED.png
# Values are display-linear (sRGB decoded). The film curve is monotonic, so the
# ratio of one star's flux between neighbouring frames is a fair flicker measure.
import sys, json
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from scipy.spatial import cKDTree


def linear(path):
    a = np.asarray(Image.open(path).convert('RGB')).astype(np.float64) / 255.
    a = np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)
    return a @ np.array([.2126, .7152, .0722])


def residual(y):
    return y - nd.median_filter(y, size=9)


def peaks(r, floor):
    m = (r == nd.maximum_filter(r, size=3)) & (r > floor)
    m[:3, :] = m[-3:, :] = m[:, :3] = m[:, -3:] = False
    return np.argwhere(m)


def flux(r, at):
    s = nd.convolve(np.maximum(r, 0), np.ones((5, 5)), mode='nearest')
    return s[at[:, 0], at[:, 1]]


def stats(path):
    y = linear(path)
    r = residual(y)
    at = peaks(r, .002)
    f = np.sort(flux(r, at))[::-1]
    n = len(at)
    h, w = y.shape
    # Clark-Evans ratio: 1 is Poisson, above 1 evenly spaced, below 1 clustered.
    ce = float('nan')
    if n > 3:
        d, _ = cKDTree(at).query(at, k=2)
        ce = d[:, 1].mean() / (.5 / np.sqrt(n / (h * w)))
    # Slope of log N(>F) against log F between rank 3% and rank 60%.
    alpha = float('nan')
    if n > 30:
        i0, i1 = int(.03 * n) + 1, int(.6 * n)
        alpha = -np.log(i1 / i0) / np.log(f[i1] / f[i0])
    b = y[: h // 40 * 40, : w // 40 * 40].reshape(h // 40, 40, w // 40, 40).mean((1, 3))
    return dict(frame='/'.join(path.split('/')[-2:]), stars=n, clark_evans=round(float(ce), 3),
                alpha=round(float(alpha), 2),
                top_over_median=round(float(f[0] / np.median(f)), 1) if n else 0,
                top5=[round(float(v), 3) for v in f[:5]],
                mean=round(float(y.mean()), 5), structure=round(float(b.std() / b.mean()), 3))


def flicker(paths):
    # Stars are matched frame to frame (the pan moves them ~.3 px a frame at
    # 1200 wide) and their 5x5 flux compared. `pops` counts stars brighter than
    # .03 that have no partner within 1 px in the next frame.
    rs = [residual(linear(p)) for p in paths]
    found = [peaks(r, .004) for r in rs]
    fluxes = [flux(r, at) for r, at in zip(rs, found)]
    steps, pops, bright = [], 0, 0
    for i in range(len(rs) - 1):
        a, fa = found[i], fluxes[i]
        keep = fa > .01
        a, fa = a[keep], fa[keep]
        d, j = cKDTree(found[i + 1]).query(a, k=1)
        hit = d <= 1.
        steps.append(np.abs(fluxes[i + 1][j[hit]] - fa[hit]) / fa[hit])
        strong = fa > .03
        bright += int(strong.sum())
        pops += int((strong & ~hit).sum())
    step = np.concatenate(steps)
    total = np.array([np.maximum(r, 0).sum() for r in rs])
    dt = np.diff(total) / total[:-1]
    return dict(stars=int((fluxes[0] > .01).sum()), star_step_median=round(float(np.median(step)), 4),
                star_step_p95=round(float(np.percentile(step, 95)), 4),
                pops=round(pops / max(bright, 1), 4),
                total_step_max=round(float(np.abs(dt).max()), 4),
                total_step_rms=round(float(np.sqrt((dt ** 2).mean())), 4))


def survival(lossless, decoded):
    # Fraction of the lossless frame's stars still found within 1.5 px after
    # encoding, by 5x5 aperture flux (display-linear).
    r0, r1 = residual(linear(lossless)), residual(linear(decoded))
    at = peaks(r0, .002)
    f = flux(r0, at)
    found = cKDTree(peaks(r1, .002)).query(at, k=1)[0] <= 1.5 if len(at) else np.array([])
    edges = [.002, .005, .01, .02, .05, .1, 1e9]
    out = {}
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (f >= lo) & (f < hi)
        if m.sum():
            out[f'{lo}-{hi if hi < 1e9 else "up"}'] = [int(m.sum()), round(float(found[m].mean()), 2)]
    return out


if __name__ == '__main__':
    mode, files = sys.argv[1], sys.argv[2:]
    if mode == 'stats':
        for p in files:
            print(json.dumps(stats(p)))
    elif mode == 'flicker':
        print(json.dumps(flicker(files)))
    elif mode == 'survival':
        print(json.dumps(survival(*files)))
    else:
        raise SystemExit('mode is stats, flicker or survival')
