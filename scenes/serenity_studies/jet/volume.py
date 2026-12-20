# The jet's volume against the original. Input: the JSON study.cjs writes
# (frames, jet-free frames, axis samples). For every hull distance d where the
# trail spans at least 8 px per hull and sits in the frame, the recovered gas
# (-ln((1-out)/(1-bare)), summed over channels) is sampled across the axis over
# +-3 original radii. Per d: integral (gas across the section, per original
# radius), width (2 x the RMS lateral spread, in original radii), and centre (mean
# gas within 0.3 radii of the axis). Each is reported as variant / original,
# pooled over d (sums for integral and centre, median ratio for width).
import json, sys
import numpy as np
from PIL import Image

spec = json.load(open(sys.argv[1]))
load = lambda p: np.asarray(Image.open(p).convert("RGB"), dtype=np.float64) / 255.0


def gas(image, bare):
    a = np.clip(1.0 - image, 1.0 / 255.0, 1.0)
    b = np.clip(1.0 - bare, 1.0 / 255.0, 1.0)
    return np.clip(-np.log(a / b), 0.0, None).sum(axis=2)


def bilinear(G, x, y):
    h, w = G.shape
    x = np.clip(x, 0, w - 1.001); y = np.clip(y, 0, h - 1.001)
    x0 = x.astype(int); y0 = y.astype(int); fx = x - x0; fy = y - y0
    return (G[y0, x0] * (1 - fx) * (1 - fy) + G[y0, x0 + 1] * fx * (1 - fy)
            + G[y0 + 1, x0] * (1 - fx) * fy + G[y0 + 1, x0 + 1] * fx * fy)


def sections(G, ax):
    S = ax["samples"]; h, w = G.shape; out = []
    for i in range(0, len(S) - 1, 10):
        s, n = S[i], S[i + 1]
        if s["pxPerHull"] < 8: continue
        x, y = s["at"]
        if not (0 <= x < w and 0 <= y < h): continue
        t = np.array(n["at"]) - np.array(s["at"]); L = np.hypot(*t)
        if L == 0: continue
        nx, ny = -t[1] / L, t[0] / L
        r = s["radius"]; off = np.linspace(-3, 3, 121)
        prof = bilinear(G, x + nx * off * r, y + ny * off * r)
        tot = prof.sum() * (off[1] - off[0])
        if tot <= 1e-6: out.append((s["d"], 0.0, np.nan, 0.0)); continue
        wid = 2 * np.sqrt((prof * off ** 2).sum() / prof.sum())
        out.append((s["d"], tot, wid, prof[np.abs(off) <= 0.3].mean()))
    return out


axes = spec["axes"]; times = sorted({j["t"] for j in spec["jobs"]})
data = {}
for j in spec["jobs"]:
    data[(j["name"], j["t"])] = sections(gas(load(j["image"]), load(j["bare"])), axes[str(j["t"])])
names = [n for n in dict.fromkeys(j["name"] for j in spec["jobs"])]
by = {}
for n in names:
    rows = []
    for t in times:
        o = np.array(data[("original", t)], dtype=float); v = np.array(data[(n, t)], dtype=float)
        ok = (o[:, 1] > 0.05)
        rows.append({"integral": float(v[ok, 1].sum() / o[ok, 1].sum()),
                     "width": float(np.nanmedian(v[ok, 2] / o[ok, 2])),
                     "centre": float(v[ok, 3].sum() / o[ok, 3].sum()), "sections": int(ok.sum())})
    by[n] = rows
out = {"times": times, "byName": by,
       "method": "Recovered gas across the trail at every hull distance resolved at 8 px per hull or more. width: 2x the "
                 "RMS lateral spread over the original's (median of ratios); brightness: gas integrated across the "
                 "section, summed along the trail, over the original's; centre: mean gas within 0.3 radii of the axis "
                 "over the original's. 1.00 is the original."}
json.dump(out, open(sys.argv[2], "w"), indent=1)
for n, r in by.items():
    print(n.ljust(12), "  ".join(f"{t}: w {x['width']:.2f} I {x['integral']:.2f} c {x['centre']:.2f}" for t, x in zip(times, r)))
