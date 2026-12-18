# How "straight, then waves" grows along the jet. Input: the volume spec
# study.cjs writes (frames, jet-free frames, axis samples). Every 0.1 hull where
# the trail spans >= 3 px per hull and >= 2 px of radius, the recovered gas is
# sampled across the axis over +-3 original radii. Edges: the outermost points on
# each side where the section reaches 25% of its peak. Per d bin (doubling in
# hull distance from the nozzle):
#   edge: RMS of the edges about their own 1-hull running mean, in hull units;
#   mod:  RMS of the section integral about its 2-hull running mean, as a
#         fraction of that mean (the knots' brightness modulation).
# Age at the bin centre is the parcel's age in the film's coasting frame.
import json, sys
import numpy as np
from PIL import Image

spec = json.load(open(sys.argv[1]))
load = lambda p: np.asarray(Image.open(p).convert("RGB"), dtype=np.float64) / 255.0
BINS = [0, .5, 1, 2, 4, 8, 16, 32, 64, 128]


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


def age(t, travel, d):
    # jetBirth: label s = travel - d + 3.45 (t - 13) + .04*3.45; s = travel(L) + 3.45 L.
    s = travel - d + 3.45 * (t - 13) + .04 * 3.45
    if s <= 0: return t - (12.96 + s / 3.45)
    L = min((s / 52) ** .2, (s / 9) ** .5, s / 3.45, max(0., t - 12.96))
    for _ in range(8):
        g = L * L * (9 + 52 * L ** 3) + 3.45 * L - s
        L = max(0., L - g / (18 * L + 260 * L ** 4 + 3.45))
    return t - (12.96 + L)


def sections(G, ax):
    S = ax["samples"]; h, w = G.shape; rows = []
    for i in range(0, len(S) - 1, 10):
        s, n = S[i], S[i + 1]
        x, y = s["at"]
        if s["pxPerHull"] < 3 or s["radius"] < 2 or not (0 <= x < w and 0 <= y < h): continue
        t = np.array(n["at"]) - np.array(s["at"]); L = np.hypot(*t)
        if L == 0: continue
        nx, ny = -t[1] / L, t[0] / L
        off = np.linspace(-3, 3, 241)
        prof = bilinear(G, x + nx * off * s["radius"], y + ny * off * s["radius"])
        pk = prof.max()
        if pk <= .02: continue
        on = np.nonzero(prof >= .25 * pk)[0]
        R = s["radius"] / s["pxPerHull"]                      # original radius in hull
        rows.append((s["d"], off[on[-1]] * R, off[on[0]] * R, prof.sum() * (off[1] - off[0])))
    return np.array(rows)


def running(x, d, half):
    return np.array([x[np.abs(d - di) <= half].mean() for di in d])


axes = spec["axes"]; times = sorted({j["t"] for j in spec["jobs"]})
names = list(dict.fromkeys(j["name"] for j in spec["jobs"]))
out = {"bins": BINS, "times": times, "byName": {}}
for j in spec["jobs"]:
    A = axes[str(j["t"])]
    d, up, lo, I = sections(gas(load(j["image"]), load(j["bare"])), A).T
    de = np.concatenate([up - running(up, d, .5), lo - running(lo, d, .5)])
    dd = np.concatenate([d, d])
    m = I / np.maximum(running(I, d, 1.), 1e-6) - 1
    row = []
    for a, b in zip(BINS[:-1], BINS[1:]):
        k = (d >= a) & (d < b); kk = (dd >= a) & (dd < b)
        if k.sum() < 4: row.append(None); continue
        row.append({"edge": float(np.sqrt((de[kk] ** 2).mean())), "mod": float(np.sqrt((m[k] ** 2).mean())),
                    "age": float(age(j["t"], A["travel"], .5 * (a + b))), "n": int(k.sum())})
    out["byName"].setdefault(j["name"], {})[str(j["t"])] = row
json.dump(out, open(sys.argv[2], "w"), indent=1)
for n in names:
    for t in times:
        cells = [f"{a:g}-{b:g}h a{x['age']:.2f} e{x['edge']:.3f} m{x['mod']:.2f}"
                 for (a, b), x in zip(zip(BINS[:-1], BINS[1:]), out["byName"][n][str(t)]) if x]
        print(f"{n:11s} {t}: " + " | ".join(cells))
