"""Draw the four-panel proof from recorded values. No resimulation or spatial smoothing."""
import json
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
S = 2
W, H = 2640, 1840
PAPER, INK, MUTED, RULE = "#ffffff", "#182e37", "#475f6a", "#cddadd"
TEAL, RED, GOLD = "#006c79", "#a13828", "#bd521f"
page = Image.new("RGB", (W*S, H*S), PAPER)
draw = ImageDraw.Draw(page)


@lru_cache(None)
def font(size, style):
    mac = Path("/System/Library/Fonts/Supplemental")
    if mac.is_dir():
        name = mac / ("Arial.ttf", "Arial Bold.ttf", "Georgia.ttf")[style]
    else:
        name = ("DejaVuSans.ttf", "DejaVuSans-Bold.ttf", "DejaVuSerif.ttf")[style]
    return ImageFont.truetype(str(name), size*S)


def label(x, y, string, size=25, color=INK, align="l", style=0):
    draw.text((x*S, y*S), str(string), fill=color, font=font(size, style), anchor=align+"m")


def line(points, color=RULE, width=2):
    draw.line([(round(x*S), round(y*S)) for x, y in points], color, width*S, joint="curve")


def dot(x, y, color, r=7):
    draw.ellipse(((x-r)*S, (y-r)*S, (x+r)*S, (y+r)*S), PAPER, color, 3*S)


def title(x, y, letter, heading):
    label(x, y, letter, 42, TEAL, style=1)
    label(x+56, y, heading, 35, style=1)


def nice_step(v):
    scale = 10**np.floor(np.log10(max(v, 1e-12)))
    return next(i*scale for i in (1, 2, 2.5, 5, 10) if i*scale >= v)


def fmt(v, digits=3):
    return f"{v:.{digits}g}".replace("-", "−")


def chamber(table):
    title(78, 190, "a", "Net volume into the right reservoir")
    label(134, 244, "Single chamber at equal reservoir pressures   ·   Fraction of resting volume per cycle", 23, MUTED)
    x, analytic, sim = [np.asarray(table[k]) for k in ("omega_tau", "analytic", "simulated")]
    lo, hi = min(.03, x.min()), max(30, x.max())
    left, right, top, bottom = 203, 1143, 308, 688
    X = lambda v: left + (right-left)*np.log(v/lo)/np.log(hi/lo)
    Y = lambda v: top - v/.30*(bottom-top)
    for tick in np.arange(7):
        v = -tick*.05
        line([(left, Y(v)), (right, Y(v))], MUTED if tick == 0 else RULE)
        label(left-22, Y(v), fmt(v) if tick else "0", 23, MUTED, "r")
    for v in (.03, .1, .3, 1, 3, 10, 30):
        line([(X(v), bottom), (X(v), bottom+9)], MUTED)
        label(X(v), bottom+37, f"{v:g}", 24, MUTED, "m")
    label((left+right)/2, 782, "Dimensionless frequency, ωτ", 27, align="m")
    curve_x = np.geomspace(x.min(), x.max(), 500)
    curve_y = np.mean(analytic*(1+x*x))/(1+curve_x**2)
    line(zip(X(curve_x), Y(curve_y)), INK, 5)
    for px, py in zip(X(x), Y(sim)):
        dot(px, py, GOLD, 6)
    line([(235, 355), (310, 355)], INK, 5)
    label(335, 355, "Analytic", 25)
    dot(273, 407, GOLD)
    label(335, 407, "Simulated", 25)


def raster(data, colors, x, y, w, h):
    ramp = np.asarray(colors, float)
    values = np.stack([np.interp(data, np.linspace(0, 1, len(c)), c) for c in ramp.T], -1)
    im = Image.fromarray(values.round().astype(np.uint8))
    page.paste(im.resize((w*S, h*S), Image.Resampling.NEAREST), (x*S, y*S))


def maps(fields, case):
    title(1250, 190, "b", "Oxygenation at release")
    label(1306, 244, "Dermis   ·   20 mmHg   ·   Two cycles at 0.5 Hz   ·   Changes in percentage points (pp)", 23, MUTED)
    f, r = [100*(fields[k] - float(fields["rest"])) for k in ("forward", "reverse")]
    span = max(abs(f).max(), abs(r).max(), 1e-14)
    diff = max(abs(f-r).max(), 1e-14)
    ramp = [(31, 87, 136), (118, 176, 206), (247, 247, 242), (231, 153, 108), (159, 51, 37)]
    for i, (name, data, limit) in enumerate(zip(("Forward", "Reverse", "Forward − reverse"),
                                                (f, r, f-r), (span, span, diff))):
        left = 1306 + i*446
        label(left+160, 304, name, 25, align="m", style=1)
        raster(.5+.5*data[::-1]/limit, ramp, left, 336, 320, 320)
        if i == 1:
            continue
        width = 766 if i == 0 else 320
        raster(np.linspace(0, 1, width)[None, :], ramp, left, 677, width, 16)
        for dx, t, align in ((0, fmt(-limit), "l"), (width/2, "0", "m"), (width, "+"+fmt(limit), "r")):
            label(left+dx, 718, t, 22, MUTED, align)
    a, b = case["net_ul"]
    residual = abs(f[:, ::-1]-r).max()
    flows = f"{1000*a:+.3g} / {1000*b:+.3g}".replace("-", "−")
    label(1306, 782, f"Midline transport   {flows} nL", 24, TEAL, style=1)
    label(2518, 782, f"Peak mirror residual   {fmt(residual, 2)} pp", 23, MUTED, "r")


def heatmap(rows):
    title(78, 899, "c", "Oxygen-only color difference")
    label(134, 953, "Larger peak ΔE00 of the dermal and mucosal beds by Fitzpatrick preset", 24, MUTED)
    peak = rows.max()
    left, width, top = 329, 137, 1043
    for x, name in [(125, "Hz"), (243, "mmHg")] + [(left+(i+.5)*width, k)
                            for i, k in enumerate(("I", "II", "III", "IV", "V", "VI"))]:
        label(x, 1014, name, 24, MUTED, "m", 1)
    ramp = [(246, 249, 248), (181, 221, 217), (74, 158, 160), (1, 86, 101)]
    for i, row in enumerate(rows):
        y = top + i*39 + i//4*10
        if i % 4 == 0:
            label(125, y+78, f"{(.5, 1, 2, 4)[i//4]:g}", 27, INK, "m", 1)
        label(243, y+19, (4, 10, 20, 35)[i % 4], 24, MUTED, "m")
        for j, v in enumerate(row):
            x = left + j*width
            u = v/max(peak, 1e-16)
            raster(np.array([[u]]), ramp, x, y, width-2, 37)
            label(x+width/2, y+18, fmt(v, 3), 22, PAPER if u > .66 else INK, "m")
            if v >= 2:
                draw.rectangle((x*S, y*S, (x+width-2)*S, (y+37)*S), outline=GOLD, width=4*S)
    label(90, 1774, "Peak ΔE00", 23, MUTED)
    label(244, 1774, "0", 23, MUTED, "r")
    raster(np.linspace(0, 1, 322)[None, :], ramp, 262, 1765, 322, 18)
    label(602, 1774, fmt(peak), 23, MUTED)
    label(1149, 1774, f"{(rows >= 2).sum()} of 96 cells reach 2.0", 24, RED, "r", 1)


def traces(face):
    title(1250, 899, "d", "Held-out facial trajectories")
    label(1306, 953, "Central patch volume change (%)", 24, MUTED)
    line([(1794, 953), (1854, 953)], INK, 5)
    label(1867, 953, "Graph", 24)
    dot(2023, 953, TEAL)
    label(2045, 953, "Reduced", 24)
    for i in range(3):
        line([(2210+22*i, 953), (2224+22*i, 953)], GOLD, 5)
    label(2288, 953, "Local relaxation", 24)
    left, right = 1410, 2518
    for key, caption, top in (("cheek", "Cheek press", 1060), ("scar", "Scar occlusion", 1445)):
        row = next(r for r in face if r["name"] == key)
        t = np.asarray(row["t"])
        signals = np.array([row[k] for k in ("graph", "local", "reduced")])
        dv = nice_step(np.ptp(np.append(signals, 0))/4.5)
        lo = min(-1, int(np.floor(signals.min()/dv)))
        hi = max(0, int(np.ceil(signals.max()/dv)))
        bottom = top+246
        X = lambda v: left+(right-left)*v/t.max()
        Y = lambda v: top+(bottom-top)*(hi-v/dv)/(hi-lo)
        label(left, top-41, caption, 26, INK, style=1)
        for tick in range(lo, hi+1):
            v = tick*dv
            line([(left, Y(v)), (right, Y(v))], MUTED if tick == 0 else RULE)
            label(left-20, Y(v), fmt(v), 23, MUTED, "r")
        step = nice_step(t.max()/7)
        for v in np.arange(0, t.max()+1e-9, step):
            line([(X(v), bottom), (X(v), bottom+8)], MUTED)
            label(X(v), bottom+33, fmt(v), 23, MUTED, "m")
        cut = X(row["release_s"])
        line([(cut, top-15), (cut, bottom)], "#8499a1", 2)
        label(cut, top-41, "Release", 23, MUTED, "m")
        xx, (graph, local, reduced) = X(t), Y(signals)
        line(zip(xx, graph), INK, 5)
        # Short horizontal segments can hide sharp extrema. Dash by arc length.
        dist = np.r_[0, np.cumsum(np.hypot(np.diff(xx), np.diff(local)))]
        for d in np.arange(0, dist[-1], 26):
            s = np.arange(d, min(d+17, dist[-1]+1))
            if len(s) > 1:
                line(zip(np.interp(s, dist, xx), np.interp(s, dist, local)), GOLD, 5)
        for k in np.unique(np.linspace(0, len(t)-1, 37).round().astype(int)):
            dot(xx[k], reduced[k], TEAL, 6)
    label((left+right)/2, 1774, "Time (s)", 27, align="m")


if __name__ == "__main__":
    data = json.loads((HERE/"metrics_lane_8.json").read_text())
    grid = {(r["bed"], r["hz"], r["mmHg"]): r for r in data["grid"]}
    cells = np.array([np.maximum(grid["dermis", f, p]["peak_de00"], grid["mucosa", f, p]["peak_de00"])
                      for f in (.5, 1, 2, 4) for p in (4, 10, 20, 35)])
    label(78, 70, "Vascular pumping and skin color", 58, style=2)
    label(2300, 73, "LANE 8     /     4,096 NODES     /     FLOAT64", 24, MUTED, "r", 1)
    label(2554, 71, data["verdict"], 35, RED if data["verdict"] == "KILL" else TEAL, "r", 1)
    line([(80, 128), (2558, 128)], INK, 3)
    line([(80, 838), (2558, 838)])
    chamber(data["theorem"])
    with np.load(HERE/"fields.npz") as atlas:
        maps(atlas, grid["dermis", .5, 20])
    heatmap(cells)
    traces(data["face"])
    page.resize((W, H), Image.Resampling.LANCZOS).save(HERE/"vascular_pumping_proof.webp", quality=95)
