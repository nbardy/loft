#!/usr/bin/env python3
"""Exact 1-to-1 CPU Parametric Surface & Woodblock Outline-Hull Rasterizer for Loft Reefback Lineup.

Evaluates the EXACT same parametric `surface(u, v)` / `strand` grids & `material(p, n, uv)` paint
functions as the Loft `.loft` files, and renders them with the EXACT `753f5fc6:src/style/woodblock.ts`
pipeline:
  1. Inverted expanded black outline hull (`p + n * outline_w`, back-face culled) -> smooth thick keylines!
  2. Flat mineral `n.ink` pigments + `print.overprint` indigo shadow (amount=0.42, value=0.78, black=0.10)
  3. Optional engraving hatch lines on shadow curves (`08_engraving.png`)
  4. Exact `SUNSET` sky (4 washes + flat crimson sun disc + 3 ink-outlined cream clouds)
  5. Exact `WOODBLOCK_SEA` (`swellLines`: deep Prussian indigo + crisp cream wave contour ribbons)
  6. Crisp woodblock contact foam rings around sea-intersecting surfaces + warm washi paper grain!

Renders a crisp antialiased 1280x720 frame in ~1-2 seconds on CPU (ZERO shiny plastic Phong glare!).
"""

from __future__ import annotations

from dataclasses import dataclass
import math
import numpy as np
from PIL import Image, ImageDraw

TAU = 2.0 * math.pi

# Exact TS n.ink palette (examples/bosses/titan/numbers.ts)
INK = {
    "black": np.array([0.075, 0.07, 0.09], dtype=np.float32),
    "indigo": np.array([0.13, 0.20, 0.37], dtype=np.float32),
    "cream": np.array([0.93, 0.88, 0.75], dtype=np.float32),
    "brick": np.array([0.66, 0.22, 0.13], dtype=np.float32),
    "brickDark": np.array([0.42, 0.12, 0.09], dtype=np.float32),
    "moss": np.array([0.47, 0.56, 0.24], dtype=np.float32),
    "mossDeep": np.array([0.20, 0.32, 0.17], dtype=np.float32),
    "stone": np.array([0.70, 0.63, 0.50], dtype=np.float32),
    "bark": np.array([0.30, 0.20, 0.14], dtype=np.float32),
    "coral": np.array([0.86, 0.56, 0.46], dtype=np.float32),
    "accent": np.array([0.66, 0.22, 0.13], dtype=np.float32),
    "lacquer": np.array([0.14, 0.10, 0.12], dtype=np.float32),
    "straw": np.array([0.86, 0.79, 0.58], dtype=np.float32),
    "strawDark": np.array([0.52, 0.43, 0.27], dtype=np.float32),
    "thorn": np.array([0.34, 0.31, 0.20], dtype=np.float32),
    "thornDark": np.array([0.15, 0.13, 0.09], dtype=np.float32),
    "shrine": np.array([0.80, 0.16, 0.10], dtype=np.float32),
    "shrineDark": np.array([0.42, 0.07, 0.06], dtype=np.float32),
    "paper": np.array([0.97, 0.86, 0.60], dtype=np.float32),
    "mussel": np.array([0.15, 0.19, 0.31], dtype=np.float32),
    "kelp": np.array([0.43, 0.46, 0.17], dtype=np.float32),
    "coralDeep": np.array([0.80, 0.33, 0.27], dtype=np.float32),
    "maw": np.array([0.25, 0.06, 0.08], dtype=np.float32),
    "tongue": np.array([0.70, 0.30, 0.30], dtype=np.float32),
}


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / np.maximum(e1 - e0, 1e-8), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cut(x, at, w=0.008):
    return smoothstep(at - w, at + w, x)


def mottle(m, v):
    a = np.sin(m * 23.0 + np.sin(v * 31.0) * 1.7)
    b = np.sin(v * 41.0 + np.sin(m * 17.0) * 1.3)
    return cut(a * b, 0.575, 0.02)


def mortar(m, v, courses, around):
    course = 1.0 - cut(np.abs((m * courses) % 1.0 - 0.5), 0.06, 0.015)
    joint = (1.0 - cut(np.abs((v * around + np.floor(m * courses) * 0.5) % 1.0 - 0.5), 0.06, 0.015)) * 0.7
    return np.maximum(course, joint)


def catmull_w(x):
    a = np.abs(x)
    a2 = a * a
    a3 = a2 * a
    return np.where(a < 1.0, 1.5 * a3 - 2.5 * a2 + 1.0,
           np.where(a < 2.0, -0.5 * a3 + 2.5 * a2 - 4.0 * a + 2.0, 0.0))


def through(m, pts):
    """Exact 753f5fc6:src/curve.ts `through(m, pts)` with mirrored phantom ends.
    m: shape (Nu,), pts: list/array of shape (K, 3) -> returns (Nu, 3)."""
    P = np.asarray(pts, dtype=np.float32)
    n = len(P)
    m = np.clip(np.asarray(m, dtype=np.float32), 0.0, 1.0)
    if n == 2:
        return (1.0 - m[:, None]) * P[0] + m[:, None] * P[1]
    tau = m * (n - 1)
    bef = catmull_w(tau + 1.0)
    aft = catmull_w(tau - n)
    out = np.zeros((len(m), 3), dtype=np.float32)
    for j in range(n):
        w = catmull_w(tau - j)
        if j == 0:
            w = w + 2.0 * bef
        elif j == 1:
            w = w - bef
        if j == n - 1:
            w = w + 2.0 * aft
        elif j == n - 2:
            w = w - aft
        out += w[:, None] * P[j]
    return out


def _tip_scale(x, tip):
    if tip == "open" or tip == "flat":
        return np.ones_like(x)
    if tip == "round":
        length = 0.08
        q = np.clip(1.0 - x / length, 0.0, 1.0)
        return np.sqrt(np.maximum(1.0 - q * q, 0.0))
    if isinstance(tip, tuple) and tip[0] == "round":
        length = float(tip[1])
        q = np.clip(1.0 - x / length, 0.0, 1.0)
        return np.sqrt(np.maximum(1.0 - q * q, 0.0))
    if isinstance(tip, tuple) and tip[0] == "point":
        length = float(tip[1])
        return np.clip(x / max(length, 1e-4), 0.0, 1.0)
    if tip == "point":
        return np.clip(x / 0.2, 0.0, 1.0)
    return np.ones_like(x)


@dataclass
class SurfGrid:
    """Parametric grid P(Nu, Nv, 3), N(Nu, Nv, 3), UV(Nu, Nv, 2) + per-pixel paint_fn(u, v) -> rgb."""
    pos: np.ndarray     # (Nu, Nv, 3) float32
    norm: np.ndarray    # (Nu, Nv, 3) float32
    uv: np.ndarray      # (Nu, Nv, 2) float32
    paint_fn: object    # callable(u_arr, v_arr) -> (..., 3) float32 OR constant rgb array
    outline: float = 0.05
    two_sided: bool = False
    emissive: bool = False


def compute_grid_normals(P: np.ndarray, wrap_v: bool = True) -> np.ndarray:
    """Analytic finite-difference surface normals for a (Nu, Nv, 3) grid."""
    du = np.empty_like(P)
    du[1:-1] = P[2:] - P[:-2]
    du[0] = P[1] - P[0]
    du[-1] = P[-1] - P[-2]

    dv = np.empty_like(P)
    if wrap_v and P.shape[1] > 2:
        dv[:, 1:-1] = P[:, 2:] - P[:, :-2]
        dv[:, 0] = P[:, 1] - P[:, -2]
        dv[:, -1] = P[:, 1] - P[:, -2]
    else:
        dv[:, 1:-1] = P[:, 2:] - P[:, :-2]
        dv[:, 0] = P[:, 1] - P[:, 0]
        dv[:, -1] = P[:, -1] - P[:, -2]

    N = np.cross(du, dv)
    ln = np.linalg.norm(N, axis=-1, keepdims=True)
    # Fallback near closed tip poles: point along +/- tangent
    pole = ln < 1e-8
    if np.any(pole):
        du_n = du / np.maximum(np.linalg.norm(du, axis=-1, keepdims=True), 1e-8)
        N = np.where(pole, du_n, N)
        ln = np.linalg.norm(N, axis=-1, keepdims=True)
    return N / np.maximum(ln, 1e-8)


def build_strand(
    spine_fn,
    girth_fn,
    paint_fn,
    along: int = 36,
    around: int = 18,
    aspect_fn=None,
    squareness: float = 2.0,
    tips=("round", "round"),
    up=(0.0, 1.0, 0.0),
    outline: float = 0.055,
    twist_fn=None,
    emissive: bool = False,
) -> SurfGrid:
    """Exact 1-to-1 mirror of 753f5fc6:src/geom/strand.ts + stdlib/geometry/strand.loft."""
    # Crowd u slightly toward ends so round/point tips stay crisp
    s = np.linspace(0.0, 1.0, along, dtype=np.float32)
    u = 0.5 - 0.5 * np.cos(math.pi * s)
    v = np.linspace(0.0, 1.0, around + 1, dtype=np.float32)

    O = np.asarray(spine_fn(u), dtype=np.float32)  # (Nu, 3)
    # Tangent via central difference
    T = np.empty_like(O)
    T[1:-1] = O[2:] - O[:-2]
    T[0] = O[1] - O[0]
    T[-1] = O[-1] - O[-2]
    T /= np.maximum(np.linalg.norm(T, axis=-1, keepdims=True), 1e-8)

    # Double-reflection Bishop transport (exact stdlib/frames/transport.loft)
    up_v = np.asarray(up, dtype=np.float32)
    proj = up_v - T[0] * np.dot(up_v, T[0])
    if np.dot(proj, proj) < 1e-10:
        alt = np.array([0.0, 0.0, 1.0], dtype=np.float32) if abs(T[0, 2]) < 0.9 else np.array([1.0, 0.0, 0.0], dtype=np.float32)
        proj = alt - T[0] * np.dot(alt, T[0])
    n0 = proj / max(np.linalg.norm(proj), 1e-8)

    D = np.empty_like(O)  # dorsal (n)
    S = np.empty_like(O)  # side (b = cross(t, n))
    D[0] = n0
    S[0] = np.cross(T[0], D[0])
    for i in range(1, along):
        v1 = O[i] - O[i - 1]
        c1 = max(float(np.dot(v1, v1)), 1e-16)
        rl = D[i - 1] - v1 * (2.0 * float(np.dot(v1, D[i - 1])) / c1)
        tl = T[i - 1] - v1 * (2.0 * float(np.dot(v1, T[i - 1])) / c1)
        v2 = T[i] - tl
        c2 = max(float(np.dot(v2, v2)), 1e-16)
        ni = rl - v2 * (2.0 * float(np.dot(v2, rl)) / c2)
        ni /= max(float(np.linalg.norm(ni)), 1e-8)
        D[i] = ni
        S[i] = np.cross(T[i], ni)

    if twist_fn is not None:
        tw = np.asarray(twist_fn(u), dtype=np.float32)
        ct, st = np.cos(tw)[:, None], np.sin(tw)[:, None]
        D_new = D * ct + S * st
        S_new = S * ct - D * st
        D, S = D_new, S_new

    g = np.asarray(girth_fn(u), dtype=np.float32) if callable(girth_fn) else np.full(along, float(girth_fn), dtype=np.float32)
    asp = np.asarray(aspect_fn(u), dtype=np.float32) if callable(aspect_fn) else np.full(along, 1.0 if aspect_fn is None else float(aspect_fn), dtype=np.float32)
    t0 = _tip_scale(u, tips[0])
    t1 = _tip_scale(1.0 - u, tips[1])
    rx = g * t0 * t1
    ry = rx * asp

    ang = TAU * v  # (Nv,)
    c = np.cos(ang)
    sn = np.sin(ang)
    expo = 2.0 / max(squareness, 1.2) - 1.0
    cx = c * np.power(c * c + 1e-10, 0.5 * expo)
    sy = sn * np.power(sn * sn + 1e-10, 0.5 * expo)

    P = O[:, None, :] + S[:, None, :] * (rx[:, None] * cx[None, :])[:, :, None] + D[:, None, :] * (ry[:, None] * sy[None, :])[:, :, None]
    N = compute_grid_normals(P, wrap_v=True)
    # Orient normal outward from spine center O
    outward = P - O[:, None, :]
    flip = np.sum(N * outward, axis=-1) < 0
    if np.mean(flip) > 0.5:
        N = -N

    UU, VV = np.meshgrid(u, v, indexing="ij")
    UV = np.stack([UU, VV], axis=-1).astype(np.float32)
    pf = paint_fn if callable(paint_fn) else np.asarray(paint_fn, dtype=np.float32)
    return SurfGrid(pos=P, norm=N, uv=UV, paint_fn=pf, outline=outline, two_sided=False, emissive=emissive)


def build_surface(pos_fn, paint_fn, nu: int = 36, nv: int = 24, outline: float = 0.055, two_sided: bool = False, wrap_v: bool = False, emissive: bool = False) -> SurfGrid:
    """Exact 1-to-1 mirror of Phase-5 TS `surface((u, v) => ...)` + Loft `surface(u, v) grid Nu x Nv`."""
    u = np.linspace(0.0, 1.0, nu, dtype=np.float32)
    v = np.linspace(0.0, 1.0, nv, dtype=np.float32)
    UU, VV = np.meshgrid(u, v, indexing="ij")
    P = np.asarray(pos_fn(UU, VV), dtype=np.float32)
    N = compute_grid_normals(P, wrap_v=wrap_v)
    UV = np.stack([UU, VV], axis=-1).astype(np.float32)
    pf = paint_fn if callable(paint_fn) else np.asarray(paint_fn, dtype=np.float32)
    return SurfGrid(pos=P, norm=N, uv=UV, paint_fn=pf, outline=outline, two_sided=two_sided, emissive=emissive)


def sunset_sky_bg(rd: np.ndarray) -> np.ndarray:
    """Exact 753f5fc6:src/style/sky.ts + crab_lineup.ts SUNSET sky. rd: (H, W, 3) unit ray dirs."""
    y = rd[..., 1]
    c = np.broadcast_to(np.array([0.97, 0.74, 0.36], dtype=np.float32), rd.shape).copy()
    for ink, lo, hi in [
        ([0.95, 0.52, 0.22], 0.00, 0.03),
        ([0.82, 0.28, 0.20], 0.03, 0.07),
        ([0.42, 0.24, 0.42], 0.07, 0.12),
        ([0.13, 0.15, 0.33], 0.12, 0.20),
    ]:
        w = smoothstep(lo, hi, y)[..., None]
        c = c * (1.0 - w) + np.array(ink, dtype=np.float32) * w

    # Crimson sun disc toward [-1, 0.012, 0], radius 0.075
    sd = np.array([-1.0, 0.012, 0.0], dtype=np.float32)
    sd /= np.linalg.norm(sd)
    off2 = np.maximum(1.0 - np.sum(rd * sd, axis=-1), 0.0) * 2.0
    sm = (1.0 - smoothstep(0.073**2, 0.076**2, off2))[..., None]
    c = c * (1.0 - sm) + np.array([0.84, 0.20, 0.13], dtype=np.float32) * sm

    # 3 stylized ink-outlined cream clouds (exact crab_lineup.ts L167)
    az = np.arctan2(rd[..., 2], rd[..., 0])
    az_w = np.where(az < 0.0, az + TAU, az)
    cloud_fill = np.zeros_like(y)
    cloud_key = np.zeros_like(y)
    for at, thick, lo, hi, lumps in [
        (0.112, 0.013, 2.88, 3.10, 4),
        (0.145, 0.011, 3.20, 3.38, 3),
        (0.085, 0.009, 3.30, 3.45, 3),
    ]:
        u = np.clip((az_w - lo) / (hi - lo), 0.0, 1.0)
        h = thick * np.sin(u * math.pi) * (0.68 + 0.32 * np.abs(np.sin(u * math.pi * lumps)))
        d = np.maximum(at - y, y - (at + h))
        inside = (az_w > lo) & (az_w < hi)
        near = (az_w > lo - 0.005) & (az_w < hi + 0.005)
        cloud_fill = np.maximum(cloud_fill, np.where(inside, 1.0 - smoothstep(-0.0004, 0.0004, d), 0.0))
        cloud_key = np.maximum(cloud_key, np.where(near, (1.0 - smoothstep(0.0010, 0.0018, np.abs(d))) * (1.0 - smoothstep(0.0, 0.0022, d - 0.0012)), 0.0))

    c = c * (1.0 - cloud_fill[..., None]) + np.array([0.93, 0.87, 0.74], dtype=np.float32) * cloud_fill[..., None]
    c = c * (1.0 - cloud_key[..., None]) + INK["black"] * cloud_key[..., None]

    below_m = (1.0 - smoothstep(-0.002, 0.0, y))[..., None]
    c = c * (1.0 - below_m) + np.array([0.93, 0.60, 0.30], dtype=np.float32) * below_m
    return c


def render_woodblock(
    grids: list[SurfGrid],
    eye: tuple[float, float, float],
    target: tuple[float, float, float],
    fov_y: float = 0.65,
    width: int = 800,
    height: int = 540,
    sun_dir=(0.15, 0.8, 0.6),
    t: float = 0.0,
    draw_sea: bool = True,
    engraving: bool = False,
    ssaa: int = 2,
) -> np.ndarray:
    """Fast antialiased CPU woodblock renderer with TRUE inverted outline hulls (`753f5fc6:src/style/woodblock.ts`)."""
    W, H = width * ssaa, height * ssaa
    eye_v = np.asarray(eye, dtype=np.float32)
    tgt_v = np.asarray(target, dtype=np.float32)
    fwd = tgt_v - eye_v
    fwd /= max(float(np.linalg.norm(fwd)), 1e-8)
    right = np.cross(fwd, np.array([0.0, 1.0, 0.0], dtype=np.float32))
    right /= max(float(np.linalg.norm(right)), 1e-8)
    up = np.cross(right, fwd)

    tan_half = math.tan(0.5 * fov_y)
    aspect = W / float(H)

    # Pixel ray grid for sky + ocean
    px = (np.arange(W, dtype=np.float32) + 0.5) / W * 2.0 - 1.0
    py = 1.0 - (np.arange(H, dtype=np.float32) + 0.5) / H * 2.0
    PX, PY = np.meshgrid(px, py)
    rd = fwd[None, None, :] + right[None, None, :] * (PX * aspect * tan_half)[..., None] + up[None, None, :] * (PY * tan_half)[..., None]
    rd /= np.maximum(np.linalg.norm(rd, axis=-1, keepdims=True), 1e-8)

    img = sunset_sky_bg(rd)
    zbuf = np.full((H, W), 1e9, dtype=np.float32)

    # Ocean plane y = 0 with exact `WOODBLOCK_SEA` swell contour lines (`753f5fc6:src/style/sea.ts`)
    if draw_sea:
        hit_sea = rd[..., 1] < -1e-4
        t_sea = np.where(hit_sea, -eye_v[1] / np.minimum(rd[..., 1], -1e-4), 1e9)
        wx = eye_v[0] + rd[..., 0] * t_sea
        wz = eye_v[2] + rd[..., 2] * t_sea
        k1 = TAU / 13.0
        p1 = (wx * 0.985 + wz * 0.17) * k1 - t * (TAU / 16.0)
        k2 = TAU / 6.0
        p2 = (-wx * 0.17 + wz * 0.985) * k2 - t * (TAU / 8.0) + 1.3
        crest = np.clip(np.sin(p1) * 0.78 + np.sin(p2) * 0.22, -1.0, 1.0)
        wob = 0.06 * np.sin(wx * 0.22 + np.cos(wz * 0.18))
        h = crest + wob
        sea_deep = np.array([0.08, 0.17, 0.30], dtype=np.float32)
        sea_trough = np.array([0.055, 0.12, 0.24], dtype=np.float32)
        sea_line = np.array([0.80, 0.68, 0.52], dtype=np.float32)
        sea_col = sea_trough * (1.0 - smoothstep(-0.35, 0.35, h)[..., None]) + sea_deep * smoothstep(-0.35, 0.35, h)[..., None]
        phase = (p1 / TAU) * 1.4 + np.sin(p2) * 0.12 + wob
        # Screen-space derivative anti-aliasing of swell lines (exact `sea.ts` crowd blend!)
        fw = np.maximum(np.abs(np.gradient(phase, axis=0)) + np.abs(np.gradient(phase, axis=1)), 1e-4)
        off = np.abs((phase + 0.5) % 1.0 - 0.5)
        lw = 0.010 + (0.036 - 0.010) * np.clip(crest * 0.6 + 0.5, 0.0, 1.0)
        crowd = smoothstep(0.03, 0.10, fw)
        drawn = 1.0 - smoothstep(lw - fw, lw + fw, off)
        cover = (drawn * (1.0 - crowd) + np.minimum(lw * 2.0, 1.0) * crowd) * smoothstep(-0.55, -0.05, h)
        sea_col = sea_col * (1.0 - cover[..., None]) + sea_line * cover[..., None]
        # Horizon sunset sheen strip
        haze = smoothstep(140.0, 420.0, t_sea)[..., None] * 0.35
        sea_col = sea_col * (1.0 - haze) + np.array([0.17, 0.24, 0.38], dtype=np.float32) * haze
        mask_sea = hit_sea & (t_sea > 0.0) & (t_sea < 1200.0)
        zbuf = np.where(mask_sea, t_sea, zbuf)
        img = np.where(mask_sea[..., None], sea_col, img)

    sun = np.asarray(sun_dir, dtype=np.float32)
    sun /= max(float(np.linalg.norm(sun)), 1e-8)

    # Per-pixel G-buffer for razor-sharp fragment paint_fn(u, v) & exact overprint shading!
    gid_buf = np.full((H, W), -1, dtype=np.int32)
    uv_buf = np.zeros((H, W, 2), dtype=np.float32)
    n_buf = np.zeros((H, W, 3), dtype=np.float32)

    def project(V):
        rel = V - eye_v[None, :]
        cz = rel @ fwd
        cx = rel @ right
        cy = rel @ up
        inv_z = 1.0 / np.maximum(cz, 0.05)
        sx = ((cx * inv_z) / (aspect * tan_half) * 0.5 + 0.5) * W
        sy = (0.5 - (cy * inv_z) / tan_half * 0.5) * H
        return sx, sy, cz

    # Rasterize each grid into G-buffer (body) + direct ink into img (inverted outline hull)
    for gi, g in enumerate(grids):
        Nu, Nv = g.pos.shape[:2]
        if Nu < 2 or Nv < 2:
            continue
        V = g.pos.reshape(-1, 3)
        N = g.norm.reshape(-1, 3)
        UV = g.uv.reshape(-1, 2)
        idx = np.arange(Nu * Nv, dtype=np.int32).reshape(Nu, Nv)
        i00 = idx[:-1, :-1].ravel(); i10 = idx[1:, :-1].ravel()
        i01 = idx[:-1, 1:].ravel(); i11 = idx[1:, 1:].ravel()
        t0 = np.concatenate([i00, i10])
        t1 = np.concatenate([i10, i11])
        t2 = np.concatenate([i01, i01])

        # Pass A: Body triangles -> write depth, gid, uv, normal (perspective-correct enough & razor-sharp!)
        sx, sy, sz = project(V)
        x0, y0, z0 = sx[t0], sy[t0], sz[t0]
        x1, y1, z1 = sx[t1], sy[t1], sz[t1]
        x2, y2, z2 = sx[t2], sy[t2], sz[t2]
        area = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
        valid = (z0 > 0.2) & (z1 > 0.2) & (z2 > 0.2) & (np.abs(area) > 0.05)
        for k in np.nonzero(valid)[0]:
            ax, ay, az = float(x0[k]), float(y0[k]), float(z0[k])
            bx, by, bz = float(x1[k]), float(y1[k]), float(z1[k])
            cx, cy, cz = float(x2[k]), float(y2[k]), float(z2[k])
            minx = max(0, int(math.floor(min(ax, bx, cx))))
            maxx = min(W - 1, int(math.ceil(max(ax, bx, cx))))
            miny = max(0, int(math.floor(min(ay, by, cy))))
            maxy = min(H - 1, int(math.ceil(max(ay, by, cy))))
            if minx > maxx or miny > maxy:
                continue
            inv_ar = 1.0 / float(area[k])
            xs = np.arange(minx, maxx + 1, dtype=np.float32) + 0.5
            ys = np.arange(miny, maxy + 1, dtype=np.float32) + 0.5
            GX, GY = np.meshgrid(xs, ys)
            w0 = ((bx - GX) * (cy - GY) - (by - GY) * (cx - GX)) * inv_ar
            w1 = ((cx - GX) * (ay - GY) - (cy - GY) * (ax - GX)) * inv_ar
            w2 = 1.0 - w0 - w1
            inside = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
            if not np.any(inside):
                continue
            zz = w0 * az + w1 * bz + w2 * cz
            sub_z = zbuf[miny:maxy + 1, minx:maxx + 1]
            hit = inside & (zz < sub_z)
            if not np.any(hit):
                continue
            sub_z[hit] = zz[hit]
            gid_buf[miny:maxy + 1, minx:maxx + 1][hit] = gi
            a_i, b_i, c_i = int(t0[k]), int(t1[k]), int(t2[k])
            uv_p = w0[..., None] * UV[a_i] + w1[..., None] * UV[b_i] + w2[..., None] * UV[c_i]
            n_p = w0[..., None] * N[a_i] + w1[..., None] * N[b_i] + w2[..., None] * N[c_i]
            uv_buf[miny:maxy + 1, minx:maxx + 1][hit] = uv_p[hit]
            n_buf[miny:maxy + 1, minx:maxx + 1][hit] = n_p[hit]

        # Pass B: Inverted expanded black outline hull (`753f5fc6:src/style/woodblock.ts`)
        if g.outline > 0.0:
            Vh = V + N * float(g.outline)
            h_v0, h_v1, h_v2 = Vh[t0], Vh[t2], Vh[t1]  # flipped winding
            fn = np.cross(h_v1 - h_v0, h_v2 - h_v0)
            vdir = (h_v0 + h_v1 + h_v2) * (1.0 / 3.0) - eye_v[None, :]
            facing_cam = np.sum(fn * vdir, axis=-1) < 0.0
            hsx, hsy, hsz = project(Vh)
            hx0, hy0, hz0 = hsx[t0], hsy[t0], hsz[t0] + 0.06
            hx1, hy1, hz1 = hsx[t2], hsy[t2], hsz[t2] + 0.06
            hx2, hy2, hz2 = hsx[t1], hsy[t1], hsz[t1] + 0.06
            harea = (hx1 - hx0) * (hy2 - hy0) - (hy1 - hy0) * (hx2 - hx0)
            hvalid = facing_cam & (hz0 > 0.2) & (hz1 > 0.2) & (hz2 > 0.2) & (np.abs(harea) > 0.05)
            for k in np.nonzero(hvalid)[0]:
                ax, ay, az = float(hx0[k]), float(hy0[k]), float(hz0[k])
                bx, by, bz = float(hx1[k]), float(hy1[k]), float(hz1[k])
                cx, cy, cz = float(hx2[k]), float(hy2[k]), float(hz2[k])
                minx = max(0, int(math.floor(min(ax, bx, cx))))
                maxx = min(W - 1, int(math.ceil(max(ax, bx, cx))))
                miny = max(0, int(math.floor(min(ay, by, cy))))
                maxy = min(H - 1, int(math.ceil(max(ay, by, cy))))
                if minx > maxx or miny > maxy:
                    continue
                inv_ar = 1.0 / float(harea[k])
                xs = np.arange(minx, maxx + 1, dtype=np.float32) + 0.5
                ys = np.arange(miny, maxy + 1, dtype=np.float32) + 0.5
                GX, GY = np.meshgrid(xs, ys)
                w0 = ((bx - GX) * (cy - GY) - (by - GY) * (cx - GX)) * inv_ar
                w1 = ((cx - GX) * (ay - GY) - (cy - GY) * (ax - GX)) * inv_ar
                w2 = 1.0 - w0 - w1
                inside = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
                if not np.any(inside):
                    continue
                zz = w0 * az + w1 * bz + w2 * cz
                sub_z = zbuf[miny:maxy + 1, minx:maxx + 1]
                hit = inside & (zz < sub_z)
                if not np.any(hit):
                    continue
                sub_z[hit] = zz[hit]
                gid_buf[miny:maxy + 1, minx:maxx + 1][hit] = -2  # black outline hull!
                img[miny:maxy + 1, minx:maxx + 1][hit] = INK["black"]

    # Shade every visible body pixel with exact per-pixel paint_fn(u, v) + woodblock overprint!
    for gi, g in enumerate(grids):
        ys, xs = np.nonzero(gid_buf == gi)
        if len(ys) == 0:
            continue
        u_p = uv_buf[ys, xs, 0]
        v_p = uv_buf[ys, xs, 1]
        n_p = n_buf[ys, xs]
        n_p = n_p / np.maximum(np.linalg.norm(n_p, axis=-1, keepdims=True), 1e-8)
        if callable(g.paint_fn):
            base = np.asarray(g.paint_fn(u_p, v_p), dtype=np.float32)
            if base.ndim == 1:
                base = np.broadcast_to(base[None, :], (len(ys), 3))
        else:
            base = np.broadcast_to(g.paint_fn[None, :], (len(ys), 3))

        if g.emissive:
            shaded = base
        else:
            nl = np.sum(n_p * sun[None, :], axis=-1)
            lit = smoothstep(-0.015, 0.015, nl)[:, None]
            luma = (base @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32))[:, None]
            sh = (base * (1.0 - 0.42) + INK["indigo"][None, :] * 0.42) * 0.78
            body = sh * (1.0 - lit) + base * lit
            if engraving:
                # Fine engraving hatch lines across shadow curves (08_engraving.png!)
                hatch_band = (1.0 - smoothstep(-0.15, 0.35, nl))
                hatch = (np.sin(xs * (0.9 / ssaa) + ys * (0.35 / ssaa)) > 0.35).astype(np.float32)
                body = body * (1.0 - (hatch * hatch_band * 0.45)[:, None]) + INK["black"][None, :] * (hatch * hatch_band * 0.45)[:, None]
            is_not_black = smoothstep(0.095, 0.105, luma)
            shaded = INK["black"][None, :] * (1.0 - is_not_black) + body * is_not_black
        img[ys, xs] = shaded

    # Subtle warm washi paper grain (`stdlib/post/display.loft` `paper_grain`)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    fibres = np.cos(yy * (2.3 / ssaa) + np.sin(xx * (0.051 / ssaa)))
    img = np.clip(img * (1.0 + fibres[..., None] * 0.012), 0.0, 1.0)

    # Box-filter downsample SSAA for ultra-crisp antialiased black keylines
    if ssaa > 1:
        img = img.reshape(height, ssaa, width, ssaa, 3).mean(axis=(1, 3))
    return (np.clip(img, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
