# Round 5 measurements from lossless PNGs (called by round5.cjs); scene-linear as in round3.py.
#   colour FRAME.png                 band colour: (R/B in the band) / (R/B off the band), stars removed
#   lanes FRAME.png PROBE.png        lane-to-band brightness: diffuse light where T < .5 over where T > .85, in the band
#   shift A.png B.png ...            bright stars' summed flux change between frames of the same sky shifted by
#                                    sub-pixel amounts (first frame is the reference)
import sys, json
import numpy as np
from scipy import ndimage as nd
from round3 import rgb, lum
from measure import residual, peaks


def diffuse(path):
    # Stars removed: a 9 px median per channel.
    c = rgb(path)
    return np.stack([nd.median_filter(c[..., i], size=9) for i in range(3)], -1)


def band_mask(d):
    y = nd.gaussian_filter(d @ np.array([.2126, .7152, .0722]), 25)
    return y > np.percentile(y, 75), y < np.percentile(y, 25)


def colour(path):
    d = diffuse(path)
    band, off = band_mask(d)
    rb = lambda m: d[..., 0][m].mean() / d[..., 2][m].mean()
    return dict(rb_band=round(float(rb(band)), 3), rb_off=round(float(rb(off)), 3),
                band_vs_off=round(float(rb(band) / rb(off)), 3))


def lanes(path, probe):
    d = diffuse(path) @ np.array([.2126, .7152, .0722])
    t = rgb(probe)[..., 1]
    t = t / np.percentile(t, 99.5)
    band = nd.gaussian_filter(d, 25) > np.percentile(nd.gaussian_filter(d, 25), 60)
    lane, clear = band & (t < .5), band & (t > .85)
    if lane.sum() < 100 or clear.sum() < 100:
        return dict(ratio=None, lane_px=int(lane.sum()))
    return dict(ratio=round(float(d[lane].mean() / d[clear].mean()), 3), lane_px=int(lane.sum()))


def darkening(term1, term2, picture, probe):
    # How much the dust darkens its lanes: (glow through dust) / (glow alone), and the picture's star-free light
    # over the glow alone, in lanes (T < .5) and in the clear band (T > .85).
    L = np.array([.2126, .7152, .0722])
    t1, t2, d = rgb(term1) @ L, rgb(term2) @ L, diffuse(picture) @ L
    t = rgb(probe)[..., 1]
    t = t / np.percentile(t, 99.5)
    band = t1 > np.percentile(t1, 60)
    lane, clear = band & (t < .5), band & (t > .85)
    r = lambda a, m: round(float(a[m].sum() / t1[m].sum()), 3)
    return dict(dust_lane=r(t2, lane), dust_clear=r(t2, clear), picture_lane=r(d, lane), picture_clear=r(d, clear))


def shift(paths, top=150, scene=False):
    # Bright stars in the reference: 7x7 aperture sum of the residual (star minus local median); in each
    # shifted frame the brightest residual peak within 1.5 px of the same place. `scene` measures in scene-linear
    # light (the film curve inverted), otherwise in display-linear light (sRGB decoded only, what the eye adds up).
    from measure import linear
    rs = [residual(lum(p) if scene else linear(p)) for p in paths]
    s = [nd.convolve(np.maximum(r, 0), np.ones((7, 7)), mode='nearest') for r in rs]
    at = peaks(rs[0], .01)
    f0 = s[0][at[:, 0], at[:, 1]]
    keep = np.argsort(f0)[::-1][:top]
    at, f0 = at[keep], f0[keep]
    out = []
    for k in range(1, len(paths)):
        best = np.zeros(len(at))
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                yy, xx = np.clip(at[:, 0] + dy, 0, rs[0].shape[0] - 1), np.clip(at[:, 1] + dx, 0, rs[0].shape[1] - 1)
                best = np.maximum(best, s[k][yy, xx])
        ch = np.abs(best / f0 - 1)
        out.append(dict(median=round(float(np.median(ch)), 4), p90=round(float(np.percentile(ch, 90)), 4)))
    return dict(stars=len(at), shifts=out)


if __name__ == '__main__':
    mode, args = sys.argv[1], sys.argv[2:]
    if mode == 'colour':
        print(json.dumps(colour(args[0])))
    elif mode == 'lanes':
        print(json.dumps(lanes(*args)))
    elif mode == 'shift':
        print(json.dumps({'top150': shift(args), 'top30': shift(args, 30), 'top30_scene': shift(args, 30, True)}))
    elif mode == 'darkening':
        print(json.dumps(darkening(*args)))
    else:
        raise SystemExit('mode is colour, lanes, darkening or shift')
