# Regularity of the main jet, in perspective-correct hull distance d.
# Input: the JSON study.cjs writes (frames, jet-free frames, axis samples).
# Output: a summary JSON with an HTML table. Definitions are in PREDICTIONS.md.
#
# The gas is recovered exactly from each picture: the composite is
# out = 1 - (1-plate) e^{-gas} (glows), so gas = -ln((1-out)/(1-bare)). The jet is
# then unrolled into U[d, l]: rows of fixed lateral offset l (in units of the
# original radius at d), sampled every STEP hull. Statistics are averaged over
# the rows of the edge zone, which gives far more data than one traced edge.
import json, sys
import numpy as np
from PIL import Image

spec = json.load(open(sys.argv[1]))
STEP = 0.02                      # hull units per sample along the trail
MIN_PX = 16.0                    # keep d where the trail spans >= 16 px per hull
LATS = np.arange(-1.4, 1.41, 0.1)
EDGE = (np.abs(LATS) >= 0.5) & (np.abs(LATS) <= 1.3)
DETREND = 1.5                    # hull units: Gaussian sigma of the removed trend
KMIN, KMAX = 0.6, 6.0            # cycles per hull considered as eddies


def load(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float64) / 255.0


def gas(image, bare):
    a = np.clip(1.0 - image, 1.0 / 255.0, 1.0)
    b = np.clip(1.0 - bare, 1.0 / 255.0, 1.0)
    return np.clip(-np.log(a / b), 0.0, None).sum(axis=2)


def bilinear(img, x, y):
    h, w = img.shape
    x = np.clip(x, 0, w - 1.001); y = np.clip(y, 0, h - 1.001)
    i = x.astype(int); j = y.astype(int); s = x - i; t = y - j
    return (img[j, i] * (1 - s) * (1 - t) + img[j, i + 1] * s * (1 - t)
            + img[j + 1, i] * (1 - s) * t + img[j + 1, i + 1] * s * t)


def unroll(G, axis):
    nz = np.array(axis["nozzle"]); en = np.array(axis["end"])
    u = (en - nz) / np.linalg.norm(en - nz); n = np.array([u[1], -u[0]])
    h, w = G.shape
    keep = [s for s in axis["samples"] if s["pxPerHull"] >= MIN_PX and s["f"] <= 0.8]
    keep = [s for s in keep if all(0 <= s["at"][0] + sg * 1.4 * s["radius"] * n[0] < w and
                                   0 <= s["at"][1] + sg * 1.4 * s["radius"] * n[1] < h for sg in (1, -1))]
    if len(keep) < 50:
        return None, None
    # Keep the longest run of consecutive samples.
    d = np.array([s["d"] for s in keep])
    breaks = np.nonzero(np.diff(d) > 1.5 * 0.01)[0]
    cuts = np.split(np.arange(len(d)), breaks + 1)
    run = max(cuts, key=len)
    keep = [keep[i] for i in run]
    d = d[run]
    at = np.array([s["at"] for s in keep]); R = np.array([s["radius"] for s in keep])
    global kmax
    # Only scales resolved along the whole run (4 px per cycle), so resolution cannot fake growth.
    kmax = min(KMAX, min(s["pxPerHull"] for s in keep) / 4.0)
    grid = np.arange(d.min(), d.max(), STEP)
    U = np.empty((len(LATS), len(grid)))
    for r, l in enumerate(LATS):
        p = at + (l * R)[:, None] * n[None, :]
        U[r] = np.interp(grid, d, np.log(bilinear(G, p[:, 0], p[:, 1]) + 0.1))
    return grid, U


def detrend(x):
    k = np.arange(-int(4 * DETREND / STEP), int(4 * DETREND / STEP) + 1) * STEP
    g = np.exp(-0.5 * (k / DETREND) ** 2); g /= g.sum()
    pad = min(len(k) // 2, len(x) - 1)
    trend = np.convolve(np.pad(x, pad, mode="reflect"), g[len(k) // 2 - pad: len(k) // 2 + pad + 1], mode="valid")
    return x - trend


def power(x):
    w = np.hanning(len(x))
    return np.abs(np.fft.rfft((x - x.mean()) * w)) ** 2, np.fft.rfftfreq(len(x), STEP)


def stats(rows):
    # Mean spectrum over rows, its autocorrelation, and its narrowness.
    P = None
    for x in rows:
        p, k = power(x)
        P = p if P is None else P + p
    sel = (k >= KMIN) & (k <= kmax)
    # Energy per octave (k P), so the peak is the dominant eddy size, not the reddest bin.
    P = P * k
    kp = k[sel][np.argmax(P[sel])]
    band = P[sel][(k[sel] > kp / 2 ** .5) & (k[sel] < kp * 2 ** .5)].sum() / P[sel].sum()
    # Autocorrelation of the band-limited signal (Wiener-Khinchin on the mean spectrum).
    Q = np.where(sel, P, 0.0)
    r = np.fft.irfft(Q)[: len(rows[0]) // 3]
    r /= r[0]
    z = np.nonzero(r < 0)[0]
    acf = float(r[z[0]:].max()) if len(z) else float("nan")
    centroid = (P[sel] * k[sel]).sum() / P[sel].sum()
    return acf, band, centroid, 1 / kp


summary, detail = {}, []
for name in dict.fromkeys(j["name"] for j in spec["jobs"]):
    acc = {"acf": [], "band": [], "growth": [], "sym": [], "burst": []}
    for job in (j for j in spec["jobs"] if j["name"] == name):
        grid, U = unroll(gas(load(job["image"]), load(job["bare"])), spec["axes"][str(job["t"])])
        if grid is None or len(grid) * STEP < 3.0:
            detail.append({"name": name, "t": job["t"], "span": 0.0})
            continue
        A = np.array([detrend(x) for x in U])
        V = A[EDGE]
        n = V.shape[1]
        acf, band, _, peak = stats(V)
        acc["acf"].append((acf, n)); acc["band"].append((band, n))
        # d grows toward the camera: the last third is the oldest gas.
        third = n // 3
        if third * STEP >= 2.0:
            young = stats(V[:, :third])[2]; old = stats(V[:, -third:])[2]
            acc["growth"].append((young / old, n))
        # Intermittency: how much the local edge roughness varies along the trail
        # (coefficient of variation of the RMS over 1 hull windows). Even texture: low.
        win = int(1.0 / STEP)
        if n >= 3 * win:
            env = np.sqrt(np.array([np.convolve(x * x, np.ones(win) / win, mode="valid") for x in V]).mean(0))
            acc["burst"].append((float(env.std() / env.mean()), n))
        up, down = A[(LATS >= 0.6) & (LATS <= 1.0)].mean(0), A[(LATS <= -0.6) & (LATS >= -1.0)].mean(0)
        acc["sym"].append((float(np.corrcoef(up, down)[0, 1]), n))
        detail.append({"name": name, "t": job["t"], "span": float(grid[-1] - grid[0]),
                       "acf": acf, "band": band, "peak_wavelength": peak})
    wavg = lambda v: float(np.average([a for a, _ in v], weights=[n for _, n in v])) if v else float("nan")
    summary[name] = {k: wavg(v) for k, v in acc.items()}

head = "<table><tr><th>variant</th><th>acf peak</th><th>band</th><th>growth</th><th>burst</th><th>sym</th></tr>"
body = "".join(f"<tr><td>{k}</td><td>{v['acf']:.2f}</td><td>{v['band']:.2f}</td><td>{v['growth']:.2f}</td>"
               f"<td>{v['burst']:.2f}</td><td>{v['sym']:+.2f}</td></tr>" for k, v in summary.items())
method = ("The gas is recovered exactly from each frame (-ln of the transmittance ratio against a jet-free frame), "
          "unrolled along perspective-correct hull distance d where the trail spans at least 16 px per hull (scales resolved at 4 px per cycle), in rows of "
          "fixed lateral offset; rows in the edge zone (0.5 to 1.3 radii) are detrended over 1.5 hull. Pooled over 13.1, "
          "13.35, 13.6 and 14.0 s. acf: the highest autocorrelation past the first zero, for eddies of 0.6 to 6 cycles "
          "per hull (periodicity). band: the share of that power within half an octave of the peak (a narrow band reads "
          "as an even row; power is taken per octave). growth: the eddy wavelength in the oldest third over that in the youngest (1 = stationary). "
          "burst: the coefficient of variation of the edge roughness over 1 hull windows (0 = even everywhere). "
          "sym: the correlation of the upper and lower edge zones.")
json.dump({"summary": summary, "detail": detail, "method": method, "table": head + body + "</table>"},
          open(sys.argv[2], "w"), indent=1)
for k, v in summary.items():
    print(f"{k:10s} acf {v['acf']:.2f}  band {v['band']:.2f}  growth {v['growth']:.2f}  burst {v['burst']:.2f}  sym {v['sym']:+.2f}")
