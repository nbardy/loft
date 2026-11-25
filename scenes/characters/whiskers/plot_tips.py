"""Tip displacement against time for the longest and the shortest whisker, measured from the rendered clip of
rounds/rNN/pair.loft (frames in clips/NAME/frames), with the closed form overlaid as a check.

    uv run --no-project --with pillow --with numpy --with matplotlib python3 plot_tips.py NAME [OUT.png]

Tip = rightmost bright pixel of each quill's band. Metres per pixel from the camera (fov 30 deg, 0.40 m, 720 px).
The head's own motion (known) is subtracted, so this is the tip relative to its root."""
import sys, math
from pathlib import Path
import numpy as np
from PIL import Image
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

name = sys.argv[1]
OUT = Path.home() / "git/loft/out/meta/boss/whiskers/clips"
frames = sorted((OUT / name / "frames").glob("frame_*.png"))
MPP = 2 * 0.40 * math.tan(math.radians(15)) / 720
CAM_Y = -0.005
V = np.array([0.10, 1.10, -0.60])


def ramp(t, te): return max(t - te, 0.0)
def head_y(t): return V[1] * (ramp(t, .25) - ramp(t, .27) - ramp(t, .40) / 3 + ramp(t, .46) / 3)


def ring(t, te, w, z):
    tau = t - te
    if tau <= 0: return 0.0
    wd = w * math.sqrt(1 - z * z)
    return -math.exp(-z * w * tau) * math.sin(wd * tau) / wd


def closed(t, f, z, L):
    w = 2 * math.pi * f
    a = V[1] * (ring(t, .25, w, z) - ring(t, .27, w, z) - ring(t, .40, w, z) / 3 + ring(t, .46, w, z) / 3)
    return float(np.clip(a, -0.35 * L, 0.35 * L))


def tip_row(img, y0m, band=0.04):
    h = img.shape[0]
    rows = slice(max(0, int(h / 2 - (y0m - CAM_Y + band) / MPP)), min(h, int(h / 2 - (y0m - CAM_Y - band) / MPP)))
    sub = img[rows].astype(float)
    mask = sub > 90
    cols = np.where(mask.any(axis=0))[0]
    if len(cols) == 0: return None
    xmax = cols.max()
    ys = np.where(mask[:, max(xmax - 2, 0):xmax + 1].any(axis=1))[0]
    return (rows.start + ys.mean()), xmax


series = {"longest (65 mm, 4 Hz)": ([], 0.03, 3.99, 0.2, 0.065), "shortest (17.6 mm, 10 Hz)": ([], -0.04, 10.0, 0.2, 0.0176)}
ts = []
base = {}
for k, f in enumerate(frames):
    t = k / 30
    ts.append(t)
    g = np.asarray(Image.open(f).convert("L"))
    for key, (vals, y0, hz, z, L) in series.items():
        r = tip_row(g, y0 + head_y(t) * 0 + 0.0)
        # tip y in metres relative to the frame centre, minus the head's motion
        vals.append(np.nan if r is None else -(r[0] - g.shape[0] / 2) * MPP - head_y(t))
fig, ax = plt.subplots(figsize=(6.4, 3.2), dpi=150)
for key, (vals, y0, hz, z, L) in series.items():
    v = np.array(vals, float)
    v = (v - np.nanmedian(v[:6])) * 1000
    ax.plot(ts, v, label=key + " measured")
    ax.plot(ts, [closed(t, hz, z, L) * 1000 for t in ts], ":", color="k", lw=0.8)
    ts_a = np.array(ts)
    late = np.where((np.abs(v) > 0.5) & (ts_a > 0.46))[0]
    last = ts_a[late[-1]] if len(late) else float("nan")
    peak = np.nanmax(np.abs(v))
    print(f"{key}: peak {peak:.1f} mm, last time above 0.5 mm: {last:.2f} s ({last - 0.46:.2f} s after the last kick)")
ax.set_xlabel("time (s)")
ax.set_ylabel("tip y relative to root (mm)")
ax.legend(fontsize=7)
ax.set_title("whisker tip response to the snort (dotted: closed form)", fontsize=8)
fig.tight_layout()
out = Path(sys.argv[2]) if len(sys.argv) > 2 else OUT / f"{name}_tips.png"
fig.savefig(out)
print(out)
