"""Grid measure for the cloud layer (round 3). (H90 and SG replaced A4 and S4 after the first variant
scores: a 4-fold harmonic also fires on plain streaks, which the new variants have on purpose.) For each 256 px tile of a cloud-only planet render:
A4 = |sum w e^{4i theta}| / sum w over edge orientations theta (gradient angle, weight |grad|): a 90 degree
grid gives peaks 90 deg apart and A4 near 1; isotropic structure gives A4 near 0 (plus a small sampling floor).
S4 = FFT energy within +-10 deg of that tile's axis pair over the energy within +-10 deg of the diagonals,
periods 4-64 px. Both are maximised over the tile's own axis, so isotropic noise does not give 0 / 1:
the same measure on a synthetic isotropic field of the same tile size is printed as the floor.
Usage: grid.py OUT.json MAP.png name=file.png ...   (file: a cloud-only render, black off the globe)"""
import json, sys
import numpy as np
from PIL import Image

T = 256


def lum(f):
    a = np.asarray(Image.open(f).convert('RGB'), dtype=np.float64) / 255.
    return a @ np.array([.2126, .7152, .0722])


def tile_stats(t, pmin=4, pmax=64):
    """Two grid indices, each ~1 for isotropic structure, below 1 for streaks along one direction (they fill one
    axis only) and far above 1 for a 90 degree grid (it fills both):
    H90: edge-orientation histogram (gradient angle, weighted by |grad|), the weaker of the two +-10 deg
    wedges at the grid axes over the mean of the two diagonal wedges. The axes are the phase of the 4-fold
    harmonic. SG: the same ratio on the FFT power spectrum, periods 4-64 px.
    (A plain 4-fold harmonic was tried first; it also fires on streaks, which the new variants have on purpose.)"""
    gy, gx = np.gradient(t)
    w = np.hypot(gx, gy)
    th = np.arctan2(gy, gx)
    axis = np.angle((w * np.exp(4j * th)).sum()) / 4
    hw = lambda off: w[np.abs((th - axis - off + np.pi / 2) % np.pi - np.pi / 2) < np.radians(10)].sum()
    h = [hw(k * np.pi / 4) for k in range(4)]
    h90 = min(h[0], h[2]) / max(.5 * (h[1] + h[3]), 1e-30)
    N = t.shape[0]
    win = np.outer(np.hanning(N), np.hanning(N))
    F = np.abs(np.fft.fftshift(np.fft.fft2((t - t.mean()) * win))) ** 2
    fy, fx = np.mgrid[-N // 2:N // 2, -N // 2:N // 2]
    r = np.hypot(fx, fy)
    phi = np.arctan2(fy, fx)
    band = (r >= N / pmax) & (r <= N / pmin)
    wedge = lambda off: F[band & (np.abs((phi - axis - off + np.pi / 2) % np.pi - np.pi / 2) < np.radians(10))].sum()
    e = [wedge(k * np.pi / 4) for k in range(4)]
    return h90, min(e[0], e[2]) / max(.5 * (e[1] + e[3]), 1e-30)


def measure(Y):
    out = []
    H, W = Y.shape
    for y in range(0, H - T + 1, T):
        for x in range(0, W - T + 1, T):
            t = Y[y:y + T, x:x + T]
            if (t > 1e-3).mean() < .6 or t.std() < 1e-3:
                continue
            a4, s4 = tile_stats(t)
            out.append((y, x, a4, s4))
    return out


def chart_stats(Y):
    """The top-down chart view: one centred 1024 px tile, periods 8-300 px (the 23-cycle lattice is ~170 px here)."""
    H, W = Y.shape
    t = Y[(H - 1024) // 2:(H + 1024) // 2, (W - 1024) // 2:(W + 1024) // 2] if H >= 1024 else Y[:, (W - H) // 2:(W + H) // 2]
    return tile_stats(t, 8, 300)


def chart_floor(seed=4, n=1024):
    rng = np.random.default_rng(seed)
    res = []
    for _ in range(8):
        f = np.fft.fft2(rng.standard_normal((n, n)))
        fy, fx = np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n), indexing='ij')
        x = np.real(np.fft.ifft2(f / (np.hypot(fx, fy) + 1e-3) ** 2.))
        x = np.clip((x - np.median(x)) / x.std() / .8 + .5, 0, 1)
        res.append(tile_stats(x * x * (3 - 2 * x) + 10., 8, 300))
    return tuple(float(v) for v in np.median(np.array(res), 0))


def isotropic_floor(seed=1, blobs=False):
    """Isotropic controls. blobs=False: 1/f^1.5 noise. blobs=True: 1/f^2.5 noise thresholded like cloud cover
    (smoothstep around the median), whose few large blobs give the sampling floor a cloud tile really has."""
    rng = np.random.default_rng(seed)
    res = []
    for _ in range(40):
        f = np.fft.fft2(rng.standard_normal((T, T)))
        fy, fx = np.meshgrid(np.fft.fftfreq(T), np.fft.fftfreq(T), indexing='ij')
        r = np.hypot(fx, fy) + 1e-3
        x = np.real(np.fft.ifft2(f / r ** (2.5 if blobs else 1.5)))
        if blobs:
            x = (x - np.median(x)) / x.std()
            x = np.clip((x + .4) / .8, 0, 1)
            x = x * x * (3 - 2 * x)
        res.append(tile_stats(x + 10.))
    a = np.array(res)
    return float(np.median(a[:, 0])), float(np.median(a[:, 1]))


if __name__ == '__main__':
    out, mapfile, pairs = sys.argv[1], sys.argv[2], [a.split('=', 1) for a in sys.argv[3:]]
    floor = isotropic_floor()
    blob = isotropic_floor(2, True)
    result = {'floor': {'H90': floor[0], 'SG': floor[1]}, 'floor_blobs': {'H90': blob[0], 'SG': blob[1]}}
    maps = []
    for name, f in pairs:
        Y = lum(f)
        tiles = measure(Y)
        a = np.array([[t[2], t[3]] for t in tiles]) if tiles else np.zeros((1, 2))
        result[name] = {'tiles': len(tiles), 'H90_median': float(np.median(a[:, 0])), 'H90_p90': float(np.percentile(a[:, 0], 90)),
                        'SG_median': float(np.median(a[:, 1])), 'SG_p90': float(np.percentile(a[:, 1], 90))}
        # Where: the render with each tile tinted red by its A4 above the floor.
        img = np.stack([Y] * 3, -1) / max(Y.max(), 1e-6)
        for y, x, a4, _ in tiles:
            k = np.clip((a4 - floor[0]) / .3, 0, 1)
            img[y:y + T, x:x + T, 0] = np.clip(img[y:y + T, x:x + T, 0] + .6 * k, 0, 1)
        maps.append(Image.fromarray((img * 255).astype(np.uint8)).resize((Y.shape[1] // 2, Y.shape[0] // 2)))
    json.dump(result, open(out, 'w'), indent=1)
    if maps:
        H = sum(m.height for m in maps)
        sheet = Image.new('RGB', (maps[0].width, H))
        y = 0
        for m in maps:
            sheet.paste(m, (0, y))
            y += m.height
        sheet.save(mapfile)
    print(json.dumps(result, indent=1))


def sizes(Y, thresh=None, km_per_px=None):
    """The research note's second check (Wood & Field 2011; Lovejoy 1982): clouds as connected components of the
    cloud-only chart image above half its 99th percentile. Returns the slope of the cumulative size count
    N(>l) against l (l = sqrt(area); the note predicts -0.66 for real cloud) over the decade-and-more it spans,
    and the perimeter-area dimension D (perimeter ~ area^(D/2); real cloud ~1.35)."""
    from scipy import ndimage
    t = thresh if thresh is not None else .5 * np.percentile(Y, 99)
    lab, n = ndimage.label(Y > t)
    if n < 10:
        return {'objects': int(n)}
    idx = np.arange(1, n + 1)
    area = ndimage.sum(np.ones_like(Y), lab, idx)
    edge = (Y > t) & ~ndimage.binary_erosion(Y > t)
    perim = ndimage.sum(edge, lab, idx)
    keep = area >= 9
    l = np.sqrt(area[keep])
    ls = np.sort(l)[::-1]
    N = np.arange(1, len(ls) + 1)
    lo, hi = np.percentile(ls, 10), np.percentile(ls, 99)
    sel = (ls >= lo) & (ls <= hi)
    slope = np.polyfit(np.log(ls[sel]), np.log(N[sel]), 1)[0] if sel.sum() > 5 else float('nan')
    D = 2 * np.polyfit(np.log(area[keep]), np.log(np.maximum(perim[keep], 1)), 1)[0]
    return {'objects': int(keep.sum()), 'slope': float(slope), 'D': float(D), 'decades': float(np.log10(hi / max(lo, 1e-9)))}


def periodicity(Y):
    """The lattice test the orientation and spectrum indices missed: the strongest off-centre peak of the
    normalised autocorrelation of the centred 1024 px tile (lags 12-300 px). A lattice of peaks repeats, so its
    autocorrelation has strong side peaks; noise of the same size gives a small value."""
    H, W = Y.shape
    t = Y[(H - 1024) // 2:(H + 1024) // 2, (W - 1024) // 2:(W + 1024) // 2] if H >= 1024 else Y[:, (W - H) // 2:(W + H) // 2]
    t = t - t.mean()
    N = t.shape[0]
    F = np.fft.fft2(t, s=(2 * N, 2 * N))
    ac = np.real(np.fft.ifft2(np.abs(F) ** 2))
    ac = np.fft.fftshift(ac) / max(ac[0, 0], 1e-30)
    c = N
    yy, xx = np.mgrid[-c:c, -c:c]
    r = np.hypot(yy, xx)
    ring = (r >= 12) & (r <= 300)
    # Peaks only: a point above all eight neighbours, so the smooth central lobe's tail does not count.
    from scipy import ndimage
    local = ac == ndimage.maximum_filter(ac, size=9)
    peaks = ac[ring & local]
    return float(peaks.max()) if peaks.size else 0.
