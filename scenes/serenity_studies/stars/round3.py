# Round 3 measurements from lossless PNGs (called by round3.cjs).
#   hash FRAME.png                         sha256 of the decoded RGBA
#   coverage PROBE.png                     dust opacity from a probe frame
#   anchor PROBE.png                       the strongest dust edge near the frame centre
#   zoom 1,2.5,6,15 PROBE... COLOUR...     window means against the 1x frame, fine detail
# Brightness is scene-linear: the PNG's sRGB is decoded, then the film curve of
# stdlib/post/forward_film.wgsl, y = c(2.51c+.03)/(c(2.43c+.59)+.14), is inverted.
import sys, json, hashlib
import numpy as np
from PIL import Image
from scipy import ndimage as nd


def rgb(path):
    a = np.asarray(Image.open(path).convert('RGB')).astype(np.float64) / 255.
    y = np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)
    A, B, C = 2.43 * y - 2.51, .59 * y - .03, .14 * y
    return (-B - np.sqrt(np.maximum(B * B - 4 * A * C, 0))) / (2 * A)


def lum(path):
    return rgb(path) @ np.array([.2126, .7152, .0722])


def transmittance(path):
    # The probe draws .05 T; the clear sky (T = 1) sets the scale.
    g = rgb(path)[..., 1]
    return g / np.percentile(g, 99.5)


def coverage(path):
    t = np.clip(transmittance(path), 0, 1)
    return dict(mean_opacity=round(float(1 - t.mean()), 4), dark_fraction=round(float((t < .6).mean()), 4))


def anchor(path):
    t = nd.gaussian_filter(transmittance(path), 1.5)
    gy, gx = np.gradient(t)
    g = np.hypot(gx, gy)
    h, w = g.shape
    win = np.zeros_like(g, bool)
    win[int(.3 * h):int(.7 * h), int(.33 * w):int(.67 * w)] = True
    g[~win] = 0
    y, x = np.unravel_index(np.argmax(g), g.shape)
    return [int(x), int(y)]


def window(img, scale):
    # The central (W/scale x H/scale) window, with fractional edge pixels weighted.
    h, w = img.shape
    def weights(n):
        half = n / scale / 2
        c = np.arange(n) + .5 - n / 2
        return np.clip(half + .5 - np.abs(c), 0, 1)
    wy, wx = weights(h), weights(w)
    return float((img * wy[:, None] * wx[None, :]).sum() / (wy.sum() * wx.sum()))


def detail(t):
    # Fine structure: the probe minus its 3 px blur, relative to its mean.
    return float((t - nd.gaussian_filter(t, 3)).std() / t.mean())


def zoom(zooms, probes, colours):
    out = dict(zooms=zooms, color_vs_wide=[], probe_vs_wide=[], color_vs_previous=[], detail=[])
    # Raw linear green of the probe: .05 T on one scale in every frame.
    P = [rgb(p)[..., 1] for p in probes]
    C = [lum(p) for p in colours]
    for k, z in enumerate(zooms):
        out['color_vs_wide'].append(round(C[k].mean() / window(C[0], z) - 1, 4))
        out['probe_vs_wide'].append(round(P[k].mean() / window(P[0], z) - 1, 4))
        out['color_vs_previous'].append(round(C[k].mean() / window(C[k - 1], z / zooms[k - 1]) - 1, 4) if k else 0.)
        out['detail'].append(round(detail(P[k]), 4))
    return out


if __name__ == '__main__':
    mode, args = sys.argv[1], sys.argv[2:]
    if mode == 'hash':
        print(json.dumps(hashlib.sha256(np.asarray(Image.open(args[0]).convert('RGBA')).tobytes()).hexdigest()))
    elif mode == 'coverage':
        print(json.dumps(coverage(args[0])))
    elif mode == 'anchor':
        print(json.dumps(anchor(args[0])))
    elif mode == 'zoom':
        z = [float(v) for v in args[0].split(',')]
        n = len(z)
        print(json.dumps(zoom(z, args[1:1 + n], args[1 + n:1 + 2 * n])))
    else:
        raise SystemExit('mode is hash, coverage, anchor or zoom')
