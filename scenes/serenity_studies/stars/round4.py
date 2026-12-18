# Round 4 measurements from lossless PNGs (called by round4.cjs); brightness is scene-linear as in round3.py.
#   stars WIDE.png ZOOMED.png ZOOM           detected stars in the zoomed frame and in the same window at 1x
#   lanes COLOUR.png PROBE.png               stars per area inside lanes (T < .4) over outside (T > .8), within the band
#   slope PROBE.png                          radially averaged power-spectrum slope of tau = -ln T (central 512 px)
import sys, json
import numpy as np
from scipy import ndimage as nd
from round3 import rgb, lum, window
from measure import residual, peaks


def found(path, floor=.002):
    # Peaks of the 9 px median residual, as measure.py, on the display-linear picture.
    from measure import linear
    return peaks(residual(linear(path)), floor)


def stars(wide, zoomed, z):
    a = found(wide)
    h, w = 520, 1200
    hw, hh = w / z / 2, h / z / 2
    inside = (np.abs(a[:, 1] + .5 - w / 2) <= hw) & (np.abs(a[:, 0] + .5 - h / 2) <= hh)
    n1, nz = int(inside.sum()), len(found(zoomed))
    return dict(zoom=z, at_1x=n1, zoomed=nz, ratio=round(nz / max(n1, 1), 1))


def lanes(colour, probe):
    t = rgb(probe)[..., 1]
    t = t / np.percentile(t, 99.5)
    band = nd.gaussian_filter(lum(colour), 25)
    band = band > np.percentile(band, 55)
    at = found(colour)
    tin = t[at[:, 0], at[:, 1]]
    bin_ = band[at[:, 0], at[:, 1]]
    lane, clear = band & (t < .4), band & (t > .8)
    n_in = int((bin_ & (tin < .4)).sum())
    n_out = int((bin_ & (tin > .8)).sum())
    d_in, d_out = n_in / max(lane.sum(), 1), n_out / max(clear.sum(), 1)
    return dict(lane_px=int(lane.sum()), clear_px=int(clear.sum()), stars_in=n_in, stars_out=n_out,
                ratio=round(d_in / max(d_out, 1e-9), 3))


def slope(probe):
    t = rgb(probe)[..., 1]
    t = np.clip(t / np.percentile(t, 99.9), 1e-4, 1)
    tau = -np.log(t)
    h, w = tau.shape
    c = tau[h // 2 - 256:h // 2 + 256, w // 2 - 256:w // 2 + 256]
    c = (c - c.mean()) * np.outer(np.hanning(512), np.hanning(512))
    p = np.abs(np.fft.fftshift(np.fft.fft2(c))) ** 2
    y, x = np.indices(p.shape) - 256
    k = np.hypot(x, y).astype(int)
    ks = np.arange(8, 128)          # wavelengths 64 to 4 px
    pk = np.array([p[k == i].mean() for i in ks])
    s, _ = np.polyfit(np.log(ks), np.log(pk), 1)
    return dict(slope=round(float(s), 2), tau_mean=round(float(tau.mean()), 3))


if __name__ == '__main__':
    mode, args = sys.argv[1], sys.argv[2:]
    if mode == 'stars':
        print(json.dumps(stars(args[0], args[1], float(args[2]))))
    elif mode == 'lanes':
        print(json.dumps(lanes(*args)))
    elif mode == 'slope':
        print(json.dumps(slope(args[0])))
    else:
        raise SystemExit('mode is stars, lanes or slope')
