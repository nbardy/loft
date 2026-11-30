"""Score decoded sRGB forest images against the North Shore envelope."""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

def load(path):
    with Image.open(path) as im:
        if min(im.size) < 64:
            raise ValueError(f"{path} is too small for a six-octave measurement")
        return np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0


def lin(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def oklab(l):
    M1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]], dtype=np.float32)
    M2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]], dtype=np.float32)
    lms = np.cbrt(l @ M1.T)
    return lms @ M2.T


def spectrum_slope(Y):
    h, w = Y.shape
    n = min(h, w)
    Y = Y[:n, :n]
    Y = Y - Y.mean()
    win = np.outer(np.hanning(n), np.hanning(n))
    F = np.abs(np.fft.fftshift(np.fft.fft2(Y * win))) ** 2
    yy, xx = np.indices(F.shape)
    r = np.hypot(yy - n / 2, xx - n / 2).astype(int)
    rad = np.bincount(r.ravel(), F.ravel()) / np.maximum(np.bincount(r.ravel()), 1)
    f = np.arange(len(rad))
    sel = (f > 4) & (f < n // 2 - 2) & (rad > 0)
    if sel.sum() < 2:
        return float("nan")
    s, _ = np.polyfit(np.log(f[sel]), np.log(rad[sel]), 1)
    return s


def pyramid_energy(Y, levels=6):
    # band energy per octave (box-pyramid DoG), normalized
    out = []
    cur = Y.copy()
    for _ in range(levels):
        h, w = cur.shape
        h2, w2 = h // 2 * 2, w // 2 * 2
        cur = cur[:h2, :w2]
        down = cur.reshape(h2 // 2, 2, w2 // 2, 2).mean(axis=(1, 3))
        up = np.repeat(np.repeat(down, 2, 0), 2, 1)
        out.append(float(np.mean((cur - up) ** 2)))
        cur = down
    e = np.array(out)
    return (e / e.sum()).round(3).tolist() if e.sum() > 0 else [0.0] * levels


def stats(rgb):
    L = lin(rgb)
    Y = 0.2126 * L[..., 0] + 0.7152 * L[..., 1] + 0.0722 * L[..., 2]
    lab = oklab(L)
    Lk, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    C = np.hypot(a, b)
    hue = (np.degrees(np.arctan2(b, a)) + 360) % 360
    p = np.percentile(Y, [1, 5, 50, 95, 99])
    green = (C > 0.03) & (hue > 90) & (hue < 180)
    # hue bins in OKLab: ~100-125 yellow-green/olive, 125-150 green, 150-180 cyan-green
    hb = np.histogram(hue[C > 0.03], bins=[0, 60, 100, 115, 130, 145, 160, 200, 360])[0]
    hb = (hb / max(hb.sum(), 1)).round(3).tolist()
    # luminance-hue coupling among chromatic greens: corr(L, hue) <0 means brighter -> yellower
    if green.sum() > 100 and np.ptp(Lk[green]) > 0 and np.ptp(C[green]) > 0:
        corr_Lh = float(np.corrcoef(Lk[green], hue[green])[0, 1]) if np.ptp(hue[green]) else None
        corr_LC = float(np.corrcoef(Lk[green], C[green])[0, 1])
    else:
        corr_Lh = corr_LC = float("nan")
    # chroma-weighted ab entropy (colour variety)
    H2, _, _ = np.histogram2d(a.ravel(), b.ravel(), bins=48, range=[[-0.2, 0.2], [-0.2, 0.2]])
    P = H2 / H2.sum()
    ent = float(-(P[P > 0] * np.log2(P[P > 0])).sum())
    gy, gx = np.gradient(np.log(Y + 1e-3))
    g = np.hypot(gx, gy).ravel()
    variance = g.var()
    kurt = float(((g - g.mean()) ** 4).mean() / variance**2) if variance > 0 else None
    return dict(
        green_hue_median=float(np.median(hue[green])) if green.any() else None,
        blue_teal_fraction=float((hue[C > 0.03] > 200).mean()) if (C > 0.03).any() else 0.0,
        clipped_channels=int(((rgb == 0) | (rgb == 1)).sum()),
        Y_p1=round(p[0], 4), Y_p5=round(p[1], 4), Y_p50=round(p[2], 4), Y_p95=round(p[3], 4), Y_p99=float(p[4]),
        stops_p1_p99=float(np.log2(max(p[4],1e-8) / max(p[0], 1e-4))),
        frac_Y_lt_0p005=float((Y < 0.005).mean()),
        green_frac=round(float(green.mean()), 3),
        C_mean_green=float(C[green].mean()) if green.any() else 0,
        C_p95=round(float(np.percentile(C, 95)), 4),
        hue_bins_0_60_100_115_130_145_160_200_360=hb,
        corr_L_hue_green=round(corr_Lh, 3) if corr_Lh is not None else None, corr_L_chroma_green=corr_LC,
        ab_entropy_bits=round(ent, 2),
        spectrum_slope=round(float(spectrum_slope(Y)), 3),
        octave_energy_fine_to_coarse=pyramid_energy(np.log(Y + 1e-3)),
        loggrad_kurtosis=kurt,
    )


LIMITS = {
    "corr_L_chroma_green": (0.70, 1.0),
    "C_mean_green": (0.07, 1.0),
    "green_hue_median": (100.0, 145.0),
    "stops_p1_p99": (8.0, float("inf")),
    "Y_p99": (0.75, 1.0),
    "frac_Y_lt_0p005": (0.02, 0.12),
    "loggrad_kurtosis": (0.0, 11.0),
}


def measure(path):
    data = stats(load(path))
    return {k: (float(v) if np.isfinite(v) else None) if isinstance(v, (np.floating, float))
            else v for k, v in data.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("renders", type=Path, nargs="+")
    parser.add_argument("--references", type=Path, help="directory containing ref1.webp through ref5.webp")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    references = {}
    if args.references:
        for i in range(1, 6):
            path = args.references / f"ref{i}.webp"
            references[path.name] = measure(path)
    renders = {}
    for path in args.renders:
        values = measure(path)
        failed = [key for key, (lo, hi) in LIMITS.items()
                  if values[key] is None or not lo <= values[key] <= hi]
        if values["clipped_channels"]:
            failed.append("clipped_channels")
        if values["blue_teal_fraction"] >= 0.10:
            failed.append("blue_teal_fraction")
        renders[str(path)] = {"metrics": values, "failed": failed, "passed": not failed}
    report = json.dumps({"references": references, "renders": renders}, indent=2, allow_nan=False)
    if args.json:
        args.json.write_text(report + "\n")
    print(report)
    return int(any(not row["passed"] for row in renders.values()))


if __name__ == "__main__":
    raise SystemExit(main())
