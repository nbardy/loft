#!/usr/bin/env python3
"""Face 03 CPU verification: numpy port of `head_sculpt` (clay 4-view) and a Monte Carlo
calibration of the `obsidian_phases` / `granite_obsidian` material.

Run: uv run --offline --no-project --with numpy --with pillow python tools/loft-verify/face03_cpu_clay.py OUT_DIR
Writes OUT_DIR/cpu_clay_4view.webp and OUT_DIR/metrics.json. CPU only; no GPU.
"""
import json
import sys

import numpy as np
from PIL import Image, ImageDraw

# ---------------------------------------------------------------- SDF primitives (stdlib/sdf/solid.loft)
def length(*c):
    return np.sqrt(sum(x * x for x in c))

def ellipsoid(x, y, z, r):
    return (length(x / r[0], y / r[1], z / r[2]) - 1.0) * min(r)

def box(x, y, z, b):
    qx, qy, qz = np.abs(x) - b[0], np.abs(y) - b[1], np.abs(z) - b[2]
    out = length(np.maximum(qx, 0), np.maximum(qy, 0), np.maximum(qz, 0))
    return out + np.minimum(np.maximum(qx, np.maximum(qy, qz)), 0)

def round_box(x, y, z, half, r):
    return box(x, y, z, [h - r for h in half]) - r

def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25

def smax(a, b, k):
    return -smin(-a, -b, k)

def ssub(a, b, k):
    return -smin(-a, b, k)

def capsule(x, y, z, a, b, r):
    pa = (x - a[0], y - a[1], z - a[2])
    ba = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    bb = sum(c * c for c in ba)
    h = np.clip((pa[0] * ba[0] + pa[1] * ba[1] + pa[2] * ba[2]) / bb, 0, 1)
    return length(pa[0] - ba[0] * h, pa[1] - ba[1] * h, pa[2] - ba[2] * h) - r

# ---------------------------------------------------------------- head_sculpt port (local head frame v)
def head_sculpt(vx, vy, vz, brow=0.015, drop=0.0, gape=0.0):
    x = vx + 0.067 * vy
    y = vy - 0.067 * vx
    z = vz - 0.085 * vx
    a = length(x, 0.017320508)
    cr = ellipsoid(x, y - 0.10, z + 0.02, [0.55, 0.55, 0.44])
    forehead = smax(cr, y * 0.66 + z * 0.75 - 0.49, 0.04)
    skull = smax(forehead, a * 0.88 + z * 0.47 - 0.506, 0.045)
    jaw = ellipsoid(x, y + 0.24 + drop, z - 0.105, [0.425, 0.30, 0.35])
    chin = smax(jaw, 0.86 * z - 0.49 * y - 0.52, 0.036)
    brow0 = round_box(a - 0.235, y - 0.255 + 0.26 * a, z - 0.333 + 0.32 * a - brow, [0.253, 0.116, 0.178], 0.074)
    brow_ridge = smax(brow0, 0.54 * y + 0.82 * z + 0.23 * a - 0.516 - brow, 0.025)
    cheek0 = round_box(a - 0.336 - 0.25 * y, y + 0.062 - 0.29 * (a - 0.32), z - 0.290 + 0.55 * (a - 0.32), [0.135, 0.158, 0.132], 0.085)
    cheek = smax(cheek0, 0.52 * a + 0.79 * z - 0.28 * y - 0.496, 0.025)
    bridge = smax(round_box(x, y + 0.007, z - 0.387 + 0.18 * y, [0.107, 0.220, 0.149], 0.071), 0.65 * a + 0.75 * z - 0.417, 0.017)
    temple = smin(smin(skull, chin, 0.075), cheek, 0.038)
    pocket = ellipsoid(a - 0.237, y - 0.065 + 0.15 * (a - 0.237), z - 0.401, [0.174, 0.101, 0.180])
    face = smin(smin(ssub(temple, pocket, 0.035), brow_ridge, 0.036), bridge, 0.045)
    if gape > 0.0:
        ap = 0.023 + 0.72 * gape
        mouth = length(x * (ap / (0.307 + 0.23 * gape)), y + 0.279 + 0.32 * x * x + 0.40 * gape,
                       (z - 0.442) * (ap / (0.085 + 0.95 * gape))) - ap
    else:
        mouth = ellipsoid(x, y + 0.279 + 0.32 * x * x, z - 0.442, [0.307, 0.023, 0.085])
    lip = smax(face, -mouth, 0.012)
    # Face 03 crown additions (mirror main.loft exactly).
    bu = 0.80 * (y - 0.400) + 0.60 * (z - 0.215)
    bv = 0.80 * (z - 0.215) - 0.60 * (y - 0.400)
    brow_plate = smax(round_box(a - 0.235 - 0.30 * bu, bu, bv, [0.125, 0.205, 0.040], 0.012),
                      0.62 * bu + 0.78 * (a - 0.33) - 0.11, 0.012)
    crest_mid = smax(round_box(x, y - 0.585, z - 0.02 + 0.35 * (y - 0.585), [0.032, 0.135, 0.190], 0.010),
                     0.71 * y + 0.70 * z - 0.60, 0.010)
    crest_mid2 = smax(crest_mid, 0.71 * y - 0.70 * z - 0.58, 0.010)
    crest_side = smax(round_box(a - 0.300 - 0.30 * (y - 0.560), y - 0.560, z + 0.030, [0.030, 0.140, 0.130], 0.010),
                      0.80 * (y - 0.560) + 0.60 * (a - 0.300) - 0.112, 0.010)
    crowned = smin(smin(smin(lip, brow_plate, 0.030), crest_mid2, 0.024), crest_side, 0.024)
    ch_up = capsule(a, y, z, (0.245, 0.115, 0.445), (0.300, 0.330, 0.380), 0.016)
    ch_out = capsule(a, y, z, (0.300, 0.055, 0.415), (0.440, 0.020, 0.300), 0.015)
    ch_low = capsule(a, y, z, (0.230, 0.005, 0.440), (0.290, -0.120, 0.405), 0.013)
    channels = np.minimum(ch_up, np.minimum(ch_out, ch_low))
    carved = smax(crowned, -channels, 0.006)
    crown_split = np.maximum(np.abs(x + 0.19 * y - 0.076) - 0.012, np.maximum(0.33 - y, 0.17 - z))
    return smax(carved, -crown_split, 0.009), channels

# ---------------------------------------------------------------- clay raymarch
def render_view(yaw_deg, size, drop=0.0, gape=0.0, steps=200):
    yaw = np.radians(yaw_deg)
    target = np.array([0.0, 0.22, 0.05])
    dist = 2.9
    eye = target + dist * np.array([np.sin(yaw), 0.10, np.cos(yaw)])
    fwd = target - eye; fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0]); right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    j, i = np.mgrid[0:size, 0:size]
    u = (i + 0.5) / size * 2 - 1
    v = 1 - (j + 0.5) / size * 2
    f = np.tan(np.radians(15.0))
    d = fwd[None, None] + f * (u[..., None] * right + v[..., None] * up)
    d /= np.linalg.norm(d, axis=-1, keepdims=True)
    d = d.reshape(-1, 3)
    t = np.full(d.shape[0], 1.4)
    hit = np.zeros(d.shape[0], bool)
    alive = np.ones(d.shape[0], bool)
    for _ in range(steps):
        idx = np.nonzero(alive)[0]
        if idx.size == 0:
            break
        p = eye + d[idx] * t[idx, None]
        s, _ = head_sculpt(p[:, 0], p[:, 1], p[:, 2], drop=drop, gape=gape)
        t[idx] += 0.8 * s
        done = s < 0.0006
        hit[idx[done]] = True
        far = t[idx] > 3.8
        alive[idx[done | far]] = False
    img = np.zeros((d.shape[0], 3))
    bg = np.array([0.16, 0.17, 0.19])
    img[:] = bg
    hidx = np.nonzero(hit)[0]
    p = eye + d[hidx] * t[hidx, None]
    e = 0.0015
    def F(q):
        return head_sculpt(q[:, 0], q[:, 1], q[:, 2], drop=drop, gape=gape)[0]
    n = np.stack([F(p + [e, 0, 0]) - F(p - [e, 0, 0]), F(p + [0, e, 0]) - F(p - [0, e, 0]),
                  F(p + [0, 0, e]) - F(p - [0, 0, e])], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-9
    ao = np.ones(len(hidx))
    for k, h in enumerate([0.01, 0.025, 0.05, 0.09]):
        ao -= (h - F(p + n * h)) * (0.5 ** k) * 3.0
    ao = np.clip(ao, 0.25, 1.0)
    key = np.array([-0.55, 0.65, 0.52]); key /= np.linalg.norm(key)
    rim = np.array([0.7, 0.3, -0.65]); rim /= np.linalg.norm(rim)
    lam = np.clip(n @ key, 0, 1)
    fill = 0.5 + 0.5 * n[:, 1]
    rr = np.clip(n @ rim, 0, 1) ** 2
    _, ch = head_sculpt(p[:, 0], p[:, 1], p[:, 2], drop=drop, gape=gape)
    clay = np.array([0.72, 0.66, 0.58])
    col = clay[None] * ((0.85 * lam + 0.22 * fill) * ao)[:, None] + (0.35 * rr)[:, None]
    groove = (ch < 0.004)
    col[groove] *= np.array([0.95, 0.45, 0.25])  # tint carved channels so they read in clay
    img[hidx] = col
    img = np.clip(img, 0, 1) ** (1 / 2.2)
    return (img.reshape(size, size, 3) * 255).astype(np.uint8), float(hit.mean())

# ---------------------------------------------------------------- material Monte Carlo
M32 = np.uint64(0xFFFFFFFF)

def chash(v):
    h = np.asarray(v, dtype=np.uint64) & M32
    h = ((h ^ (h >> np.uint64(16))) * np.uint64(0x7FEB352D)) & M32
    h = ((h ^ (h >> np.uint64(15))) * np.uint64(0x846CA68B)) & M32
    return h ^ (h >> np.uint64(16))

def fracture_cut(px, py, pz, scale, seed):
    bits = int(chash(seed))
    angle = 1.95 * ((bits & 1023) / 1023.0 - 0.5)
    phase = 6.28318 * (((bits >> 10) & 1023) / 1023.0)
    ax = np.array([np.cos(angle), np.sin(angle)])
    qx, qy, qz = px / scale, py / scale, pz / scale
    t = qx * ax[0] + qy * ax[1] + 0.32 * np.sin(phase)
    y = -qx * ax[1] + qy * ax[0]
    bend = 0.12 * np.sin(4.1 * t + 1.8 * qz + phase) + 0.043 * np.sin(9.0 * t - 2.1 * qz + phase)
    c = y - 0.19 * qz - bend - 0.15 * np.sin(phase)
    return scale * c, ax

def phases(px, py, pz, width, seed, scale, depth):
    across, ax = fracture_cut(px, py, pz, scale, seed)
    qx, qy, qz = px / scale, py / scale, pz / scale
    t = qx * ax[0] + qy * ax[1]
    c = across / scale
    phase = 6.28318 * (int(chash(seed + 73)) & 1023) / 1023.0
    fold = np.sin(3.2 * t + phase + 1.7 * qz)
    chip = 0.024 * np.sin(17 * t + 5 * qz) * np.sin(10 * qz - 6 * t)
    bank = c - 0.31 - 0.095 * fold - 0.05 * np.sin(7 * qz + phase) - chip
    aa = np.clip(0.55 * width / scale, 0.009, 0.055)
    hw = 0.122 + 0.040 * np.sin(4.2 * t + 2 * qz + phase)
    bed = np.clip((depth / scale - 0.001) / 0.024, 0, 1)
    bed = bed * bed * (3 - 2 * bed)
    s = np.clip((np.abs(bank) - (hw - aa)) / (2 * aa), 0, 1)
    s = s * s * (3 - 2 * s)
    basalt = (1 - s) * (1 - bed)
    # albedo / roughness of granite_obsidian
    shell = 6.2 * t + 4.8 * c * c + 1.8 * qz + (seed & 15)
    strata = np.mod(2.6 * c + 0.35 * np.sin(1.3 * t + phase) + 0.18 * qz, 1.0)
    e = np.clip(np.minimum(strata, 1 - strata) / 0.08, 0, 1)
    edge = 1 - e * e * (3 - 2 * e)
    glass = np.array([0.0045, 0.0052, 0.0068])[None] * (0.92 + 0.16 * np.cos(shell))[:, None]
    glass = glass * (1 - 0.30 * edge)[:, None]
    rough_g = np.clip(0.085 + 0.03 * np.sin(shell) + 0.05 * edge, 0.05, 0.18)
    lum = np.random.default_rng(seed).uniform(0, 1, px.shape)  # granite study luminance stand-in (worst case 1)
    bas = np.array([0.0125, 0.0118, 0.0112])[None] * (0.85 + 0.3 * lum)[:, None]
    albedo = glass * (1 - basalt)[:, None] + bas * basalt[:, None]
    rough = rough_g * (1 - basalt) + 0.55 * basalt
    return basalt, albedo, rough, glass, rough_g

def slab_radii():
    import re
    src = open("scenes/monolith_golem/main.loft").read()
    rows = re.findall(r"slab_row\(column,\[[^\]]*\],\[[^\]]*\],\[([^\]]*)\]\)", src)
    return [[float(v) for v in r.split(",")[:3]] for r in rows]

def monte_carlo(n_per=4000, seed_ctl=1, width=0.0046):
    rng = np.random.default_rng(7)
    parts = [(0.46, 0.46, 0.46, 9999)] + [tuple(r) + (i,) for i, r in enumerate(slab_radii())]
    tot_area = 0.0
    acc = dict(basalt=0.0, glass_alb=0.0, basalt_alb=0.0, rough_g=0.0)
    alb_max = 0.0; glass_alb_max = 0.0; glass_alb_min = 1.0; rmin = 1.0; rmax = 0.0; rest_emit = 0.0
    lum_all = []
    for rx, ry, rz, idx in parts:
        hid = 1_000_000 if idx == 9999 else idx  # head id stand-in
        seed = seed_ctl ^ int(chash((hid * 2654435761 + 17) & 0xFFFFFFFF))
        radius = 0.46 if idx == 9999 else 0.5 * (rx + rz)
        scale = float(np.clip(0.90 * radius, 0.090, 0.52))
        d = rng.normal(size=(n_per, 3)); d /= np.linalg.norm(d, axis=1, keepdims=True)
        p = d * np.array([rx, ry, rz])
        area = 4 * np.pi * ((rx * ry) ** 1.6 + (rx * rz) ** 1.6 + (ry * rz) ** 1.6) ** (1 / 1.6) / 3
        b, alb, r, g, rg = phases(p[:, 0], p[:, 1], p[:, 2], width, seed, scale, np.zeros(n_per))
        w = area / n_per
        tot_area += area
        acc["basalt"] += b.sum() * w
        acc["glass_alb"] += (g.mean(1) * (1 - b)).sum() * w
        acc["basalt_alb"] += (alb.mean(1) * b).sum() * w
        acc["rough_g"] += (rg * (1 - b)).sum() * w
        alb_max = max(alb_max, float(alb.max()))
        glass_alb_max = max(glass_alb_max, float(g.max())); glass_alb_min = min(glass_alb_min, float(g.min()))
        rmin = min(rmin, float(rg.min())); rmax = max(rmax, float(rg.max()))
        lum_all.append(alb @ np.array([0.2126, 0.7152, 0.0722]))
        # Rest emission: socket_lava drive=max(0,0)=0 -> 0; socket_ember quiet=0, opening=0 -> 0.
        rest_emit += 0.0
    basalt_frac = acc["basalt"] / tot_area
    glass_frac = 1 - basalt_frac
    lum = np.concatenate(lum_all)
    return dict(
        samples=int(n_per * len(parts)), parts=len(parts),
        obsidian_glass_fraction=round(glass_frac, 4), basalt_crevice_fraction=round(basalt_frac, 4),
        rind_fraction=0.0,
        glass_albedo_mean=round(acc["glass_alb"] / (glass_frac * tot_area), 5),
        glass_albedo_range=[round(glass_alb_min, 5), round(glass_alb_max, 5)],
        basalt_albedo_mean=round(acc["basalt_alb"] / max(1e-9, acc["basalt"]), 5),
        max_albedo_any=round(alb_max, 5),
        luminance_p99=round(float(np.percentile(lum, 99)), 5),
        grey_patch_fraction_albedo_gt_0p03=float((lum > 0.03).mean()),
        glass_roughness_mean=round(acc["rough_g"] / (glass_frac * tot_area), 4),
        glass_roughness_range=[round(rmin, 4), round(rmax, 4)],
        basalt_roughness=0.55,
    )

def emission_audit():
    """Mirror of socket_lava / socket_ember / roar_radiance gating in molten.wgsl + socket_cut.wgsl."""
    c2 = 1.438777e7
    lam = np.array([610.0, 550.0, 460.0])
    def molten(k):
        return np.array([1, 1.679, 4.10]) * (np.exp(c2 / (610 * 1550)) - 1) / (np.exp(c2 / (lam * k)) - 1)
    def roar(rest, peak):
        spec = molten(1550 + (900 - 1550) * peak); base = molten(1550)
        tr = np.exp(-peak * np.array([0, 3.9, 2.0]))
        return rest * (1 + 5 * peak) * tr * (spec / spec[0]) / (base / base[0])
    out = {}
    for name, (rum, peak) in dict(rest=(0, 0), rumble=(1, 0), peak=(0, 1)).items():
        drive = max(rum, peak)
        eye_hot = molten(1210 + 600)  # open-pool sample
        opening = max(0.25 * rum, peak)
        quiet = 0.025 if drive > 0 else 0.0
        eye = (quiet + 0.63 * opening) * roar(1.16 * eye_hot, peak)
        lava = drive * roar(molten(1610), peak) if drive > 0 else np.zeros(3)
        uncut = np.zeros(3)  # socket_lava returns 0 for depth<=0.001 (outside carved fissures)
        out[name] = dict(eye_rgb=[round(float(v), 4) for v in eye], fissure_rgb=[round(float(v), 4) for v in lava],
                         uncut_body_rgb=[0.0, 0.0, 0.0],
                         fissure_hue="crimson" if lava[0] > 4 * max(lava[1], 1e-9) else ("amber" if lava.sum() > 0 else "dark"))
    return out

def volfield_clearance(n=72):
    """Minimum gap between the solid head (rest and open jaw) and the vol_build_live box faces."""
    lo = np.array([-0.76, 1.39, 0.12]) - np.array([-0.06, 2.08, 0.73])
    hi = np.array([0.66, 2.84, 1.43]) - np.array([-0.06, 2.08, 0.73])
    g = [np.linspace(lo[k] - 0.15, hi[k] + 0.15, n) for k in range(3)]
    X, Y, Z = np.meshgrid(*g, indexing="ij")
    best = 1e9
    for drop, gape in [(0, 0), (0.040, 0.085)]:
        s, _ = head_sculpt(X, Y, Z, drop=drop, gape=gape)
        inside = s < 0
        P = np.stack([X[inside], Y[inside], Z[inside]], -1)
        gap = np.minimum((P - lo).min(1), (hi - P).min(1)).min()
        best = min(best, float(gap))
    return round(best, 4)

def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    size = 384
    views = [("Front", 0.0, 0, 0), ("3/4", 35.0, 0, 0), ("Profile", 90.0, 0, 0), ("Open-Jaw Roar", 30.0, 0.040, 0.085)]
    tiles = []; cover = {}
    for name, yaw, drop, gape in views:
        im, c = render_view(yaw, size, drop, gape)
        cover[name] = round(c, 4)
        pil = Image.fromarray(im); dr = ImageDraw.Draw(pil); dr.text((8, 6), name, fill=(235, 235, 235))
        tiles.append(pil)
    sheet = Image.new("RGB", (size * 4, size))
    for k, t in enumerate(tiles):
        sheet.paste(t, (k * size, 0))
    sheet.save(f"{out}/cpu_clay_4view.webp", quality=92)
    metrics = dict(study_id="face_03_volcanic_wizard_crown", renderer="cpu_numpy_sdf_clay",
                   view_coverage=cover, volfield_clearance_m=volfield_clearance(),
                   material=monte_carlo(), emission=emission_audit(),
                   targets=dict(obsidian_fraction=[0.88, 0.92], glass_albedo=[0.002, 0.009],
                                glass_roughness=[0.05, 0.18], rest_emission=0.0))
    m = metrics["material"]; e = metrics["emission"]
    metrics["pass"] = dict(
        obsidian_ratio=0.88 <= m["obsidian_glass_fraction"] <= 0.92,
        glass_albedo=0.002 <= m["glass_albedo_range"][0] and m["glass_albedo_range"][1] <= 0.009,
        glass_roughness=0.05 <= m["glass_roughness_range"][0] and m["glass_roughness_range"][1] <= 0.18,
        no_grey=m["grey_patch_fraction_albedo_gt_0p03"] == 0.0,
        rest_dark=sum(e["rest"]["eye_rgb"]) == 0 and sum(e["rest"]["fissure_rgb"]) == 0,
        peak_glow=sum(e["peak"]["fissure_rgb"]) > 1.0,
        volfield_clear=metrics["volfield_clearance_m"] > 0.02)
    metrics["pass"] = {k: bool(v) for k, v in metrics["pass"].items()}
    json.dump(metrics, open(f"{out}/metrics.json", "w"), indent=1)
    print(json.dumps(metrics, indent=1))

if __name__ == "__main__":
    main()
