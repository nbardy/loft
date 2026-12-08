"""CPU mirror of scenes/reefback_lineup/mask.loft: the same distance and paint, line for line, raymarched
on the CPU (numba) with a port of the harness's light (sun_sky: the sun plus the 12-patch sky quadrature,
soft shadows standing in for the shadow map, ACES). Renders the 4-panel turnaround and a face close-up.

Run (from the worktree root, isolated so nothing local shadows the stdlib):
  uv run --no-project --python 3.12 --with numba --with numpy --with pillow \
      python -I scenes/reefback_lineup/preview_mask.py OUT_DIR

What is not exact (the GPU path is not available on this host): the GGX energy table (ggx_energy) is a
fit, the shadow map is a soft-shadow march, and the sky's horizon/zenith colours are the harness's.
Map stages follow Loft's measured convention: rot_x(a) y' = y c + z s, z' = -y s + z c; rot_y(a)
x' = x c + z s, z' = -x s + z c; rot_z(a) x' = x c + y s, y' = -x s + y c; move(v) adds v.
Four places write out what mask.loft builds as map stages (the face's tangent-frame ellipsoids, the pine
pads' yaw, the sode rows' tilt, the frusta's battered sides): the same rotations, so the same distances;
mask.loft uses stages only so the Lipschitz derive can see they are isometries.
"""
import math
import os
import sys

import numpy as np
from numba import njit, prange

# ---------------------------------------------------------------------------------------------
# vector helpers (tuples)
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True, inline="always")
def V(x, y, z):
    return (x, y, z)


@njit(cache=True, fastmath=True, inline="always")
def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


@njit(cache=True, fastmath=True, inline="always")
def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


@njit(cache=True, fastmath=True, inline="always")
def mul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


@njit(cache=True, fastmath=True, inline="always")
def hmul(a, b):
    return (a[0] * b[0], a[1] * b[1], a[2] * b[2])


@njit(cache=True, fastmath=True, inline="always")
def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


@njit(cache=True, fastmath=True, inline="always")
def length(a):
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


@njit(cache=True, fastmath=True, inline="always")
def len2(x, y):
    return math.sqrt(x * x + y * y)


@njit(cache=True, fastmath=True, inline="always")
def clamp(x, a, b):
    return min(max(x, a), b)


@njit(cache=True, fastmath=True, inline="always")
def mix(a, b, t):
    return a + (b - a) * t


@njit(cache=True, fastmath=True, inline="always")
def mix3(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


@njit(cache=True, fastmath=True, inline="always")
def smoothstep(e0, e1, x):
    t = (x - e0) / (e1 - e0)
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


@njit(cache=True, fastmath=True, inline="always")
def select(a, b, c):
    return b if c else a


@njit(cache=True, fastmath=True, inline="always")
def fract(x):
    return x - math.floor(x)


@njit(cache=True, fastmath=True, inline="always")
def normalize(v):
    l = max(length(v), 1e-12)
    return (v[0] / l, v[1] / l, v[2] / l)


# map stages (Loft's convention, measured with loft-tools slice)
@njit(cache=True, fastmath=True, inline="always")
def rot_x(v, a):
    c, s = math.cos(a), math.sin(a)
    return (v[0], v[1] * c + v[2] * s, -v[1] * s + v[2] * c)


@njit(cache=True, fastmath=True, inline="always")
def rot_y(v, a):
    c, s = math.cos(a), math.sin(a)
    return (v[0] * c + v[2] * s, v[1], -v[0] * s + v[2] * c)


@njit(cache=True, fastmath=True, inline="always")
def rot_z(v, a):
    c, s = math.cos(a), math.sin(a)
    return (v[0] * c + v[1] * s, -v[0] * s + v[1] * c, v[2])


# ---------------------------------------------------------------------------------------------
# stdlib::sdf::solid
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True, inline="always")
def sphere(v, r):
    return length(v) - r


@njit(cache=True, fastmath=True)
def capsule(p, a, b, r):
    pa = sub(p, a)
    ba = sub(b, a)
    h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0)
    return length(sub(pa, mul(ba, h))) - r


@njit(cache=True, fastmath=True)
def box_sdf(v, half):
    qx, qy, qz = abs(v[0]) - half[0], abs(v[1]) - half[1], abs(v[2]) - half[2]
    return length((max(qx, 0.0), max(qy, 0.0), max(qz, 0.0))) + min(max(qx, max(qy, qz)), 0.0)


@njit(cache=True, fastmath=True)
def round_box(v, half, r):
    return box_sdf(v, (half[0] - r, half[1] - r, half[2] - r)) - r


@njit(cache=True, fastmath=True, inline="always")
def smin(a, b, k):
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * k * 0.25


@njit(cache=True, fastmath=True, inline="always")
def smax(a, b, k):
    return -smin(-a, -b, k)


@njit(cache=True, fastmath=True, inline="always")
def ssub(a, b, k):
    return -smin(-a, b, k)


@njit(cache=True, fastmath=True)
def ellipsoid(v, r):
    return (length((v[0] / r[0], v[1] / r[1], v[2] / r[2])) - 1.0) * min(r[0], min(r[1], r[2]))


@njit(cache=True, fastmath=True)
def round_cone(p, a, b, ra, rb):
    ba = sub(b, a)
    ln = length(ba)
    delta = ra - rb
    pa = sub(p, a)
    if ln <= abs(delta):
        if delta >= 0:
            return length(pa) - ra
        return length(sub(p, b)) - rb
    span = max(ln, 0.000001)
    axis = mul(ba, 1.0 / span)
    y = dot(pa, axis)
    rho = length(sub(pa, mul(axis, y)))
    s = delta / span
    c = math.sqrt((1 - s) * (1 + s))
    station = clamp(y - rho * s / max(c, 1e-6), 0, ln)
    return length(sub(pa, mul(axis, station))) - (ra - s * station)


# ---------------------------------------------------------------------------------------------
# stdlib noise (value.loft, cellular.loft) for the paint
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=False)
def hash3(x, y, z):
    h = ((x & 0xFFFFFFFF) * 73856093) & 0xFFFFFFFF
    h ^= ((y & 0xFFFFFFFF) * 19349663) & 0xFFFFFFFF
    h ^= ((z & 0xFFFFFFFF) * 83492791) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    h = h ^ (h >> 16)
    return float(h & 16777215) / 16777216.0


@njit(cache=True, fastmath=True)
def planar_corner(x, y, ox, oy):
    ang = 6.283185307 * hash3(x, y, 0)
    return math.cos(ang) * ox + math.sin(ang) * oy


@njit(cache=True, fastmath=True)
def noise2(px, py):
    cx, cy = math.floor(px), math.floor(py)
    qx, qy = px - cx, py - cy
    wx = qx * qx * qx * (qx * (qx * 6.0 - 15.0) + 10.0)
    wy = qy * qy * qy * (qy * (qy * 6.0 - 15.0) + 10.0)
    x, y = int(cx), int(cy)
    a = planar_corner(x, y, qx, qy)
    b = planar_corner(x + 1, y, qx - 1, qy)
    c = planar_corner(x, y + 1, qx, qy - 1)
    d = planar_corner(x + 1, y + 1, qx - 1, qy - 1)
    return 1.41421356237 * mix(mix(a, b, wx), mix(c, d, wx), wy)


@njit(cache=True, fastmath=True)
def vnoise(p):
    ix, iy, iz = math.floor(p[0]), math.floor(p[1]), math.floor(p[2])
    fx, fy, fz = p[0] - ix, p[1] - iy, p[2] - iz
    ux, uy, uz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
    x, y, z = int(ix), int(iy), int(iz)
    a = mix(mix(hash3(x, y, z), hash3(x + 1, y, z), ux), mix(hash3(x, y + 1, z), hash3(x + 1, y + 1, z), ux), uy)
    b = mix(mix(hash3(x, y, z + 1), hash3(x + 1, y, z + 1), ux), mix(hash3(x, y + 1, z + 1), hash3(x + 1, y + 1, z + 1), ux), uy)
    return mix(a, b, uz)


@njit(cache=True, fastmath=True)
def fbm2(p):
    return 0.667 * vnoise(p) + 0.333 * vnoise((p[0] * 2.03 + 1.7, p[1] * 2.03 + 9.2, p[2] * 2.03 + 3.1))


@njit(cache=True, fastmath=True)
def facet_site(p):
    cx, cy, cz = math.floor(p[0]), math.floor(p[1]), math.floor(p[2])
    qx, qy, qz = p[0] - cx, p[1] - cy, p[2] - cz
    first = 12.0
    second = 12.0
    sx, sy, sz = cx, cy, cz
    for k in range(3):
        for j in range(3):
            for i in range(3):
                x = int(cx) + i - 1
                y = int(cy) + j - 1
                z = int(cz) + k - 1
                lx = i - 1 + hash3(x, y, z)
                ly = j - 1 + hash3(x, y, z + 109)
                lz = k - 1 + hash3(x, y, z + 227)
                d = (lx - qx) ** 2 + (ly - qy) ** 2 + (lz - qz) ** 2
                if d < first:
                    second = first
                    first = d
                    sx, sy, sz = cx + lx, cy + ly, cz + lz
                else:
                    second = min(second, d)
    return (sx, sy, sz, math.sqrt(second) - math.sqrt(first))


@njit(cache=True, fastmath=True)
def granules(q, n, pitch, amp):
    # stdlib::materials::chitin::granules
    g = facet_site(mul(q, 1.0 / pitch))
    d = sub(mul(q, 1.0 / pitch), (g[0], g[1], g[2]))
    t = sub(d, mul(n, dot(d, n)))
    return mul(t, amp * 2.0 * (1.0 - smoothstep(0.30, 0.42, length(d))))


@njit(cache=True, fastmath=True)
def carapace_dome_warp(q, axes):
    ax, ay, az = max(axes[0], 0.01), max(axes[1], 0.01), max(axes[2], 0.01)
    nx, ny, nz = q[0] / ax, q[1] / ay, q[2] / az
    r_dom = math.sqrt(nx * nx + ny * ny + nz * nz + 0.0001)
    flank = 1.0 + 0.34 * smoothstep(0.65, -0.35, ny / r_dom)
    return ((nx / max(0.35, r_dom)) * flank * ax, q[1], (nz / max(0.35, r_dom)) * flank * az)


@njit(cache=True, fastmath=True)
def claw_arc_warp_t(q, root, tip):
    span = sub(tip, root)
    ln = max(length(span), 0.01)
    fwd = mul(span, 1.0 / ln)
    return clamp(dot(sub(q, root), fwd) / ln, 0.0, 1.0)


# ---------------------------------------------------------------------------------------------
# inks and numbers (mask.loft)
# ---------------------------------------------------------------------------------------------

INK_BLACK = (0.075, 0.07, 0.09)
INK_CREAM = (0.93, 0.88, 0.75)
INK_BRICK = (0.66, 0.22, 0.13)
INK_BRICK_DARK = (0.42, 0.12, 0.09)
INK_MOSS = (0.47, 0.56, 0.24)
INK_MOSS_DEEP = (0.20, 0.32, 0.17)
INK_STONE = (0.70, 0.63, 0.50)
INK_BARK = (0.30, 0.20, 0.14)
INK_LACQUER = (0.14, 0.10, 0.12)
BRASS = (0.86, 0.64, 0.30)
RIDE = 1.35
MASK_R = 4.2
MASK_TILT = 0.4
HULL_C = (0.85, 0.12, 0.0)
HULL_R = (3.45, 2.5, 3.9)

# ---------------------------------------------------------------------------------------------
# channels
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_mood(claw_lift, slam):
    s = clamp(slam, 0.0, 1.0)
    fur = smoothstep(0.12, 0.30, s) * (1.0 - smoothstep(0.80, 0.86, s))
    win = smoothstep(0.80, 0.86, s) * (1.0 - smoothstep(0.94, 1.0, s))
    tri = clamp(claw_lift, 0.0, 1.0) * (1.0 - fur) * (1.0 - win)
    return (tri, fur, win)


@njit(cache=True, fastmath=True)
def mk_pose(base, tri, fur, win, w):
    return mix(mix(mix(base, tri, w[0]), fur, w[1]), win, w[2])


@njit(cache=True, fastmath=True)
def mk_slam(slam):
    s = clamp(slam, 0.0, 1.0)
    up = smoothstep(0.0, 0.62, s) * (1.0 - smoothstep(0.74, 0.84, s))
    hit = smoothstep(0.74, 0.84, s) * (1.0 - smoothstep(0.90, 1.0, s))
    after = smoothstep(0.80, 0.88, s) * (1.0 - smoothstep(0.95, 1.0, s))
    return (up, hit, after)


@njit(cache=True, fastmath=True)
def mk_pitch(slam):
    e = mk_slam(slam)
    return 0.07 * e[0] - 0.10 * e[1]


@njit(cache=True, fastmath=True)
def mk_nz(v):
    l = max(length(v), 0.0001)
    return (v[0] / l, v[1] / l, v[2] / l)


@njit(cache=True, fastmath=True)
def mk_to_ground(v, yaw, roll, pitch):
    cz, sz = math.cos(pitch), math.sin(pitch)
    a = (v[0] * cz - v[1] * sz, v[0] * sz + v[1] * cz, v[2])
    cx, sx = math.cos(roll), math.sin(roll)
    b = (a[0], a[1] * cx - a[2] * sx, a[1] * sx + a[2] * cx)
    cy, sy = math.cos(yaw), math.sin(yaw)
    return (b[0] * cy - b[2] * sy, b[1], b[0] * sy + b[2] * cy)


@njit(cache=True, fastmath=True)
def mk_reach(root, target, l1, l2):
    d = sub(target, root)
    return add(root, mul(mk_nz(d), clamp(length(d), 0.3 * (l1 + l2), 0.995 * (l1 + l2))))


@njit(cache=True, fastmath=True)
def mk_knee(root, target, l1, l2, pole):
    d = sub(target, root)
    dist = clamp(length(d), 0.3 * (l1 + l2), 0.995 * (l1 + l2))
    dr = mk_nz(d)
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = math.sqrt(max(l1 * l1 - a * a, 0.0))
    side = mk_nz(sub(pole, mul(dr, dot(pole, dr))))
    return add(add(root, mul(dr, a)), mul(side, h))


@njit(cache=True, fastmath=True)
def mk_lamed(q, a, b, ln, r0, r1, flare):
    u = sub(b, a)
    m = sub(q, a)
    m = rot_z(m, math.atan2(-u[0], u[1]))
    m = rot_x(m, math.atan2(u[2], len2(u[0], u[1])))
    d = 1000.0
    for k in range(5):
        y0 = ln * k * 0.2
        y1 = ln * (k + 1) * 0.2
        ra = mix(r0, r1, k * 0.2) * 0.9
        rb = mix(r0, r1, (k + 1) * 0.2) * (0.9 + flare)
        d = min(d, round_cone(m, (0.0, y0 + 0.03, 0.0), (0.0, y1, 0.0), ra, rb))
    return d


@njit(cache=True, fastmath=True)
def mk_seg(v, a, b):
    ba = sub(b, a)
    h = clamp(dot(sub(v, a), ba) / max(dot(ba, ba), 0.000001), 0.0, 1.0)
    return (length(sub(sub(v, a), mul(ba, h))), h)


# ---------------------------------------------------------------------------------------------
# rig
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_body_origin(pose_y, lean_z):
    return (0.0, RIDE + pose_y, lean_z)


@njit(cache=True, fastmath=True)
def mk_leg_root_x(j):
    return select(select(select(-0.4, 0.8, j == 2), 2.0, j == 1), 3.2, j == 0)


@njit(cache=True, fastmath=True)
def mk_leg_foot(j, s):
    fx = select(select(select(-2.6, 0.8, j == 2), 4.0, j == 1), 6.8, j == 0)
    fz = select(select(select(9.0, 9.9, j == 2), 9.6, j == 1), 8.2, j == 0)
    return (fx, -1.7, s * fz)


@njit(cache=True, fastmath=True)
def mk_leg_root(j, s, pose_y, lean_z, roll, yaw, slam):
    return add(mk_body_origin(pose_y, lean_z), mk_to_ground((mk_leg_root_x(j), -0.1, s * 3.315), yaw, roll, mk_pitch(slam)))


@njit(cache=True, fastmath=True)
def mk_shoulder(s):
    return (3.2, -0.1, s * 2.145)


@njit(cache=True, fastmath=True)
def mk_arm_len(size):
    return (2.5 * (0.55 + 0.45 * size), 2.4 * (0.55 + 0.45 * size))


@njit(cache=True, fastmath=True)
def mk_wrist(s, claw_lift, claw_out, small_lift, slam):
    e = mk_slam(slam)
    lift = clamp(claw_lift, 0.0, 1.0)
    out = clamp(claw_out, 0.0, 1.0)
    great = add(add(add(add((5.56, -0.35, 3.678), mul((0.6, 3.2, 1.0), lift)), mul((-0.6, 0.4, 2.0), out)), mul((-2.4, 5.0, 0.8), e[0])), mul((2.4, -1.3, 1.0), e[1]))
    small = add((5.2, -0.35, -3.318), mul((0.4, 2.4, -0.8), clamp(small_lift, 0.0, 1.0)))
    return great if s > 0.0 else small


@njit(cache=True, fastmath=True)
def mk_size(s):
    return 1.4 if s > 0.0 else 1.0


# ---------------------------------------------------------------------------------------------
# kabuto
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_hull_d(bv):
    return ellipsoid(sub(bv, HULL_C), HULL_R)


@njit(cache=True, fastmath=True)
def mk_sode_local(bq, angle):
    s1 = rot_y(bq, 1.5707963)
    s1 = (abs(s1[0]), s1[1], s1[2])
    return rot_z(sub(s1, (3.1, 1.8, 0.0)), angle)


@njit(cache=True, fastmath=True)
def mk_sode_d(bq, angle):
    l = mk_sode_local(bq, angle)
    o = l[0]
    d = -l[1]
    xb = -l[2]
    r = 1000.0
    for k in range(6):
        dc = (k + 0.5) * 0.4333
        u = ((o - 0.065) - 0.3 * (d - dc)) * 0.9578
        w = ((d - dc) + 0.3 * (o - 0.065)) * 0.9578
        r = min(r, round_box((u, w, xb - 0.45), (0.045, 0.25, 2.65), 0.03))
    return r


@njit(cache=True, fastmath=True)
def mk_sode_ab(bq, angle):
    l = mk_sode_local(bq, angle)
    return (clamp((3.1 + l[2]) / 5.3, 0.0, 1.0), clamp(-l[1] / 2.6, 0.0, 1.0))


@njit(cache=True, fastmath=True)
def mk_sode_angle(t, slam):
    e = mk_slam(slam)
    return 0.42 + 0.04 * math.sin(t * 1.9635) + 0.30 * e[2]


@njit(cache=True, fastmath=True)
def mk_tassel_pt(m, t, slam):
    e = mk_slam(slam)
    sway = 0.35 * math.sin(t * 1.9635 - 0.9)
    fling = -0.9 * e[2]
    return add((-2.35, 1.35, 0.75), (-0.55 * m + m * m * fling, -2.1 * m, 0.3 * m + m * m * sway))


@njit(cache=True, fastmath=True)
def mk_tassel_d(bm, t, slam):
    a = mk_tassel_pt(0.0, t, slam)
    k = mk_tassel_pt(0.3, t, slam)
    c = mk_tassel_pt(0.6, t, slam)
    e = mk_tassel_pt(0.82, t, slam)
    cord = min(capsule(bm, a, k, 0.09), capsule(bm, k, c, 0.09))
    knot = sphere(sub(bm, k), 0.24)
    tuft = ellipsoid(sub(bm, e), (0.27, 0.46, 0.27))
    return min(min(cord, knot), tuft)


# ---------------------------------------------------------------------------------------------
# the war mask
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_fpt(a, b, out):
    th = a / MASK_R
    ph = b / MASK_R
    r = MASK_R + out
    return (r * math.cos(ph) * math.cos(th), r * math.sin(ph), r * math.cos(ph) * math.sin(th))


@njit(cache=True, fastmath=True)
def mk_tan(d, a, b):
    th = a / MASK_R
    ph = b / MASK_R
    x1 = d[0] * math.cos(th) + d[2] * math.sin(th)
    z1 = -d[0] * math.sin(th) + d[2] * math.cos(th)
    return (x1 * math.cos(ph) + d[1] * math.sin(ph), -x1 * math.sin(ph) + d[1] * math.cos(ph), z1)


@njit(cache=True, fastmath=True)
def mk_fell(v, a, b, out, r):
    return ellipsoid(mk_tan(sub(v, mk_fpt(a, b, out)), a, b), r)


@njit(cache=True, fastmath=True)
def mk_fell_at(v, c, a, b, r):
    return ellipsoid(mk_tan(sub(v, c), a, b), r)


@njit(cache=True, fastmath=True)
def mk_window(v, shrink):
    up = max(ellipsoid(v, (60.0, 1.76 - shrink, 3.05 - shrink)), -v[1])
    lo = max(ellipsoid(v, (60.0, 2.25 - shrink, 2.85 - shrink)), v[1])
    return smin(up, lo, 0.5)


@njit(cache=True, fastmath=True)
def mk_mouth_line(s, grim):
    return -1.0 - grim * s * s


@njit(cache=True, fastmath=True)
def mk_mouth_open(s, bare):
    return bare * 0.25 * max(1.0 - s * s * s * s, 0.0)


@njit(cache=True, fastmath=True)
def mk_muzzle_h(a, b):
    return 0.28 * math.sqrt(max(1.0 - (a / 2.8) * (a / 2.8) - ((b + 1.0) / 1.1) * ((b + 1.0) / 1.1), 0.0))


@njit(cache=True, fastmath=True)
def mk_face_a(w):
    return (mk_pose(0.0, 0.45, -0.05, -0.1, w), mk_pose(0.0, 0.15, 0.9, 0.25, w), mk_pose(0.0, 0.2, 0.0, -1.3, w), mk_pose(0.0, 0.0, 1.0, 0.1, w))


@njit(cache=True, fastmath=True)
def mk_face_b(w):
    return (mk_pose(0.35, 0.0, 1.0, 0.9, w), mk_pose(0.5, 0.9, 0.7, 0.3, w), mk_pose(0.0, 0.16, -0.07, 0.07, w), mk_pose(0.0, 1.0, 1.0, 0.0, w))


@njit(cache=True, fastmath=True)
def mk_brow_d(v, s, brow, vee, cock):
    lift = brow + cock * select(-0.14, 0.34, s > 0.0)
    pi = mk_fpt(s * (0.22 - 0.1 * vee), 0.5 + lift - 0.42 * vee, 0.3)
    pm = mk_fpt(s * 1.25, 1.0 + lift + 0.05 * vee, 0.3)
    po = mk_fpt(s * 2.4, 0.86 + lift + 0.35 * vee, 0.3)
    pq = mix3(pm, po, 0.45)
    bar = min(min(capsule(v, pi, pm, 0.40), capsule(v, pm, pq, 0.33)), capsule(v, pq, po, 0.15))
    return smax(bar, abs(sphere(v, MASK_R + 0.3)) - 0.26, 0.05)


@njit(cache=True, fastmath=True)
def mk_teeth_d(vm, fa, fb):
    drop = clamp(fa[3], 0.0, 1.2) * 0.62
    grim = fb[1]
    ln0 = mk_mouth_line(0.0, grim)
    ln6 = mk_mouth_line(0.6, grim)
    ln7 = mk_mouth_line(0.76, grim)
    hm = mk_muzzle_h(0.0, ln0)
    h6 = mk_muzzle_h(1.14, ln6)
    upper = min(mk_fell_at(vm, mk_fpt(0.0, ln0 + 0.03, hm - 0.12), 0.0, -1.0, (0.26, 0.14, 0.95)), mk_fell_at(vm, mk_fpt(1.15, ln6 + 0.03, h6 - 0.12), 1.15, -1.35, (0.24, 0.13, 0.6)))
    lower = min(mk_fell_at(vm, mk_fpt(0.0, ln0 - 0.03 - drop, hm - 0.12), 0.0, -1.0, (0.26, 0.14, 0.95)), mk_fell_at(vm, mk_fpt(1.15, ln6 - 0.03 - drop, h6 - 0.12), 1.15, -1.35, (0.24, 0.13, 0.6)))
    f0 = mk_fpt(1.14, ln6 + 0.06, h6 - 0.02)
    f1 = mk_fpt(1.14, ln6 - 0.30, h6 + 0.04)
    f2 = mk_fpt(1.14, ln6 - 0.44, h6 + 0.05)
    fang = min(capsule(vm, f0, f1, 0.075), capsule(vm, f1, f2, 0.04))
    k0 = sub(mk_fpt(1.42, ln7 - 0.3, 0.3), (0.0, drop, 0.0))
    k3 = sub(mk_fpt(1.6, ln7 + 0.52, 0.62), (0.0, drop, 0.0))
    k1 = mix3(k0, k3, 0.5)
    k2 = mix3(k0, k3, 0.8)
    tusk = min(min(capsule(vm, k0, k1, 0.19), capsule(vm, k1, k2, 0.13)), capsule(vm, k2, k3, 0.06))
    return min(min(upper, lower), min(fang, tusk))


@njit(cache=True, fastmath=True)
def mk_brim_d(v):
    back = 1.2 - v[0]
    return max(max(max(sphere(v, MASK_R + 0.42), mk_window(v, -0.22)), -mk_window(v, 0.2)), max(0.55 - v[1], back))


@njit(cache=True, fastmath=True)
def mk_face_d(v, fa, fb):
    vm = (v[0], v[1], abs(v[2]))
    drop = clamp(fa[3], 0.0, 1.2) * 0.62
    grim = fb[1]
    bare = fb[0]
    back = 1.2 - v[0]
    face = max(max(sphere(v, MASK_R), mk_window(v, 0.0)), back)
    rim = max(max(max(sphere(v, MASK_R + 0.16), mk_window(v, 0.0)), -mk_window(v, 0.32)), back)
    brim = max(max(max(sphere(v, MASK_R + 0.42), mk_window(v, -0.22)), -mk_window(v, 0.2)), max(0.55 - v[1], back))
    nose = mk_fell(v, 0.0, -0.42, 0.0, (0.40, 0.66, 0.52))
    wings = mk_fell(vm, 0.4, -0.66, 0.0, (0.28, 0.32, 0.38))
    cheek = mk_fell(vm, 2.25, -0.75, 0.0, (0.34, 0.85, 1.0))
    muzzle = mk_fell(v, 0.0, -1.0, 0.0, (0.28, 1.1, 2.8))
    bumps = max(min(min(nose, wings), min(cheek, muzzle)), mk_window(v, 0.05))
    d = smin(smin(face, bumps, 0.22), rim, 0.05)
    d = ssub(d, mk_fell(vm, 1.1, 0.15, 0.32, (0.62, 1.2, 1.25)), 0.12)
    l0 = mk_mouth_line(0.0, grim)
    l6 = mk_mouth_line(0.63, grim)
    g0 = mk_fell_at(v, mk_fpt(0.0, l0 - 0.5 * drop, mk_muzzle_h(0.0, l0) + 0.02), 0.0, -1.0, (0.42, 0.1 + mk_mouth_open(0.0, bare) + 0.5 * drop, 1.25))
    g1 = mk_fell_at(vm, mk_fpt(1.2, l6 - 0.45 * drop, mk_muzzle_h(1.2, l6) + 0.02), 1.2, -1.35, (0.36, 0.08 + mk_mouth_open(0.63, bare) + 0.42 * drop, 0.72))
    d = ssub(d, min(g0, g1), 0.06)
    s1 = 0.5
    ln0 = mk_mouth_line(0.0, grim)
    ln1 = mk_mouth_line(s1, grim)
    ln2 = mk_mouth_line(1.0, grim)
    op0 = mk_mouth_open(0.0, bare)
    op1 = mk_mouth_open(s1, bare)
    h0 = mk_muzzle_h(0.0, ln0) + 0.03
    h1 = mk_muzzle_h(0.95, ln1) + 0.03
    h2 = mk_muzzle_h(1.9, ln2) + 0.03
    u0 = mk_fpt(0.0, ln0 + op0 + 0.12, h0)
    u1 = mk_fpt(0.95, ln1 + op1 + 0.12, h1)
    u2 = mk_fpt(1.9, ln2 + 0.08, h2)
    w0 = sub(mk_fpt(0.0, ln0 - op0 - 0.12, h0), (0.0, drop, 0.0))
    w1 = sub(mk_fpt(0.95, ln1 - op1 - 0.12, h1), (0.0, drop, 0.0))
    w2 = sub(mk_fpt(1.9, ln2 - 0.08, h2), (0.0, drop * 0.55, 0.0))
    lips = min(min(capsule(vm, u0, u1, 0.15), capsule(vm, u1, u2, 0.10)), min(capsule(vm, w0, w1, 0.16), capsule(vm, w1, w2, 0.10)))
    d = smin(d, lips, 0.08)
    d = min(d, mk_fell(vm, 1.1, 0.15, -0.02, (0.24, 0.8, 0.8)))
    d = min(d, min(mk_brow_d(v, 1.0, fa[0], fa[1], fa[2]), mk_brow_d(v, -1.0, fa[0], fa[1], fa[2])))
    d = min(d, brim)
    return min(d, mk_teeth_d(vm, fa, fb))


# ---------------------------------------------------------------------------------------------
# keep and pines
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_frustum(v, cx, cz, y0, y1, w0, k):
    s = 1.0 / math.sqrt(1.0 + k * k)
    w = w0 - k * (v[1] - y0)
    px = (abs(v[0] - cx) - w) * s
    pz = (abs(v[2] - cz) - w) * s
    return max(max(px, pz), max(v[1] - y1, y0 - v[1]))


@njit(cache=True, fastmath=True)
def mk_roof(v, y0, y1, eave, top, pw):
    h = y1 - y0
    g1 = top + 0.82 ** pw * (eave - top)
    g2 = top + 0.5 ** pw * (eave - top)
    a = mk_frustum(v, -0.7, 0.0, y0, y0 + 0.18 * h, eave, (eave - g1) / (0.18 * h))
    b = mk_frustum(v, -0.7, 0.0, y0 + 0.18 * h, y0 + 0.5 * h, g1, (g1 - g2) / (0.32 * h))
    c = mk_frustum(v, -0.7, 0.0, y0 + 0.5 * h, y1, g2, (g2 - top) / (0.5 * h))
    return min(min(a, b), c)


@njit(cache=True, fastmath=True)
def mk_mound_d(bv):
    return ellipsoid(sub(bv, (-0.85, 2.475, 0.0)), (1.95, 0.6, 2.2))


@njit(cache=True, fastmath=True)
def mk_keep_stone_d(bv):
    return min(mk_frustum(bv, -0.7, 0.0, 2.5, 2.9, 1.45, 0.0), min(mk_frustum(bv, -0.7, 0.0, 2.9, 3.18, 1.45, 0.8), mk_frustum(bv, -0.7, 0.0, 3.18, 3.6, 1.226, 0.3)))


@njit(cache=True, fastmath=True)
def mk_keep_wall_d(bv):
    w1 = round_box(sub(bv, (-0.7, 4.05, 0.0)), (0.95, 0.5, 0.95), 0.04)
    w2 = round_box(sub(bv, (-0.7, 5.125, 0.0)), (0.72, 0.375, 0.72), 0.04)
    w3 = round_box(sub(bv, (-0.7, 5.95, 0.0)), (0.52, 0.30, 0.52), 0.04)
    return min(min(w1, w2), w3)


@njit(cache=True, fastmath=True)
def mk_keep_roof_d(bv):
    return min(min(mk_roof(bv, 4.45, 4.85, 1.25, 0.66, 2.4), mk_roof(bv, 5.4, 5.75, 0.98, 0.48, 2.4)), mk_roof(bv, 6.15, 6.9, 0.8, 0.03, 1.8))


@njit(cache=True, fastmath=True)
def mk_keep_gold_d(bv):
    c = (abs(bv[0] + 0.7), bv[1], abs(bv[2]))
    t1 = capsule(c, (1.13, 4.48, 1.13), (1.30, 4.66, 1.30), 0.06)
    t2 = capsule(c, (0.87, 5.43, 0.87), (1.02, 5.58, 1.02), 0.05)
    t3 = capsule(c, (0.70, 6.18, 0.70), (0.84, 6.32, 0.84), 0.045)
    finial = min(sphere(sub(bv, (-0.7, 6.95, 0.0)), 0.085), capsule(bv, (-0.7, 6.85, 0.0), (-0.7, 7.3, 0.0), 0.03))
    fish = min(capsule(c, (0.10, 6.80, 0.0), (0.24, 6.98, 0.0), 0.05), sphere(sub(c, (0.26, 7.03, 0.0)), 0.06))
    return min(min(min(t1, t2), t3), min(finial, fish))


@njit(cache=True, fastmath=True)
def mk_pad(bv, at, r):
    sg = select(-1.0, 1.0, at[2] > 0.0)
    c = 0.4138
    s = 0.9104 * sg
    d = sub(bv, at)
    l = (d[0] * c + d[2] * s, d[1], -d[0] * s + d[2] * c)
    top = sub(l, (0.0, 0.17 * r, 0.0))
    return smin(ellipsoid(l, (0.85 * r, 0.27 * r, 1.0 * r)), ellipsoid(top, (0.6 * r, 0.2 * r, 0.7 * r)), 0.1 * r)


TRUNKS = np.array([
    [-1.3, 2.8, 1.6, -0.8, 4.0, 2.2, 0.22, 0.176],
    [-0.8, 4.0, 2.2, -1.5, 5.0, 3.0, 0.176, 0.132],
    [-1.5, 5.0, 3.0, -1.0, 5.9, 3.7, 0.132, 0.088],
    [-1.0, 5.9, 3.7, -1.3, 6.4, 4.4, 0.088, 0.044],
    [-1.3, 6.4, 4.4, -1.1, 6.45, 4.5, 0.11, 0.07],
    [-1.5, 5.0, 3.0, -2.2, 5.35, 3.7, 0.11, 0.07],
    [-0.8, 4.0, 2.2, -0.2, 5.05, 2.6, 0.11, 0.07],
    [-1.5, 5.0, 3.0, -1.6, 5.9, 2.9, 0.11, 0.07],
    [-0.9, 2.8, -1.7, -0.4, 3.8, -2.3, 0.22, 0.176],
    [-0.4, 3.8, -2.3, -1.0, 4.7, -3.0, 0.176, 0.132],
    [-1.0, 4.7, -3.0, -0.6, 5.4, -3.7, 0.132, 0.088],
    [-0.6, 5.4, -3.7, -0.5, 5.45, -3.85, 0.11, 0.07],
    [-1.0, 4.7, -3.0, -1.6, 4.85, -3.4, 0.11, 0.07],
    [-0.4, 3.8, -2.3, 0.1, 4.45, -2.3, 0.11, 0.07],
])
PADS = np.array([
    [-1.1, 6.5, 4.5, 1.15], [-2.2, 5.4, 3.7, 0.85], [-0.2, 5.1, 2.6, 0.8], [-1.6, 5.95, 2.9, 0.7],
    [-0.5, 5.5, -3.85, 1.05], [-1.6, 4.9, -3.4, 0.8], [0.1, 4.5, -2.3, 0.7],
])


@njit(cache=True, fastmath=True)
def mk_pine_trunk_d(bv):
    d = 1000.0
    for i in range(TRUNKS.shape[0]):
        r = TRUNKS[i]
        d = min(d, round_cone(bv, (r[0], r[1], r[2]), (r[3], r[4], r[5]), r[6], r[7]))
    return d


@njit(cache=True, fastmath=True)
def mk_pine_pad_d(bv):
    d = 1000.0
    for i in range(PADS.shape[0]):
        r = PADS[i]
        d = min(d, mk_pad(bv, (r[0], r[1], r[2]), r[3]))
    return d


# ---------------------------------------------------------------------------------------------
# legs and claws
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_leg_rig(k, pose_y, lean_z, roll, yaw, slam):
    s = select(-1.0, 1.0, k >= 4)
    j = k % 4
    root = mk_leg_root(j, s, pose_y, lean_z, roll, yaw, slam)
    foot = mk_leg_foot(j, s)
    ankle = add(foot, (0.0, 1.6, 0.0))
    knee = mk_knee(root, ankle, 4.0, 3.8, (0.0, 1.0, 0.4 * s))
    end = mk_reach(root, ankle, 4.0, 3.8)
    return root, knee, end, foot


@njit(cache=True, fastmath=True)
def mk_leg_d(q, k, pose_y, lean_z, roll, yaw, slam):
    root, knee, end, foot = mk_leg_rig(k, pose_y, lean_z, roll, yaw, slam)
    femur = mk_lamed(q, root, knee, 4.0, 0.4, 0.336, 0.26)
    tibia = mk_lamed(q, knee, end, 3.8, 0.336, 0.212, 0.26)
    tip = add(foot, (0.0, 0.06, 0.0))
    dmid = mix3(end, tip, 0.55)
    dactyl = min(capsule(q, end, dmid, 0.17), capsule(q, dmid, tip, 0.08))
    cords = min(sphere(sub(q, knee), 0.31), sphere(sub(q, end), 0.2))
    return min(min(femur, tibia), min(dactyl, cords))


@njit(cache=True, fastmath=True)
def mk_claw_rig(s, claw_lift, claw_out, small_lift, slam):
    size = mk_size(s)
    al = mk_arm_len(size)
    sh = mk_shoulder(s)
    wt = mk_wrist(s, claw_lift, claw_out, small_lift, slam)
    elbow = mk_knee(sh, wt, al[0], al[1], (0.0, 0.5, s))
    wrist = mk_reach(sh, wt, al[0], al[1])
    e = mk_slam(slam)
    along = mk_nz(add(mk_nz(sub(wrist, elbow)), (0.0, 0.0, -s * 0.15 * (1.0 - e[0]))))
    return sh, elbow, wrist, along, al, size


@njit(cache=True, fastmath=True)
def mk_claw_d(q, s, t, claw_lift, claw_out, small_lift, slam, click):
    sh, elbow, wrist, along, al, size = mk_claw_rig(s, claw_lift, claw_out, small_lift, slam)
    fat = 1.1 * size
    ln = 2.9 * size
    arm = min(mk_lamed(q, sh, elbow, al[0], 0.42 * fat, 0.37 * fat, 0.25), mk_lamed(q, elbow, wrist, al[1], 0.37 * fat, 0.32 * fat, 0.25))
    e = mk_slam(slam)
    az = math.atan2(-along[0], along[1])
    ax = math.atan2(along[2], len2(along[0], along[1]))
    ay = math.atan2(-math.sin(az), -math.cos(az) * math.sin(ax))
    pm = rot_y(rot_x(rot_z(sub(q, wrist), az), ax), ay)
    palm = smin(smin(ellipsoid(sub(pm, (0.0, 0.2 * ln, 0.0)), (0.66 * fat, 0.26 * ln, 0.41 * fat)), ellipsoid(sub(pm, (0.0, 0.5 * ln, 0.0)), (0.86 * fat, 0.34 * ln, 0.53 * fat)), 0.3 * fat), ellipsoid(sub(pm, (0.0, 0.8 * ln, 0.0)), (0.62 * fat, 0.24 * ln, 0.38 * fat)), 0.3 * fat)
    gape = select(0.3 + 0.1 * math.sin(t * 1.3), 0.28 + 0.85 * clamp(max(click, e[0]), 0.0, 1.0), s > 0.0)
    d = min(arm, palm)
    for fi in range(2):
        sg = select(-1.0, 1.0, fi == 1)
        opens = select(0.35, 1.0, fi == 1)
        seg = 0.95 * ln * 0.25
        pk = (sg * 0.28 * fat, 0.88 * ln, 0.0)
        for k in range(4):
            ak = sg * (gape * opens + 0.12 - 0.2 * (k + 0.5))
            pn = add(pk, mul((math.sin(ak), math.cos(ak), -0.12), seg))
            rk = 0.44 * fat * (1.0 - 0.22 * k)
            d = min(d, capsule(pm, pk, pn, rk))
            pk = pn
    return min(d, sphere(sub(q, elbow), 0.37 * fat))


# ---------------------------------------------------------------------------------------------
# the distance (mask_sdf), with cheap bound skips (a bound never exceeds the group's distance,
# so the zero set and every step are those of mask.loft)
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def frames(p, pose_y, lean_z, roll, yaw, slam, nod):
    bo = mk_body_origin(pose_y, lean_z)
    bv = rot_z(rot_x(rot_y(sub(p, bo), yaw), roll), mk_pitch(slam))
    fv = rot_z(sub(bv, (0.85, 0.1, 0.0)), MASK_TILT + nod)
    return bv, fv


@njit(cache=True, fastmath=True)
def mask_sdf(p, ch):
    t, pose_y, lean_z, roll, yaw, claw_lift, claw_out, small_lift, slam, click = ch[0], ch[1], ch[2], ch[3], ch[4], ch[5], ch[6], ch[7], ch[8], ch[9]
    w = mk_mood(claw_lift, slam)
    fa = mk_face_a(w)
    fb = mk_face_b(w)
    bv, fv = frames(p, pose_y, lean_z, roll, yaw, slam, fb[2])
    d = smin(mk_hull_d(bv), mk_mound_d(bv), 0.35)
    if box_sdf(sub(bv, (0.45, 0.6, 0.0)), (2.9, 1.4, 4.6)) < d:
        d = min(d, mk_sode_d(bv, mk_sode_angle(t, slam)))
    if box_sdf(sub(bv, (-2.7, 0.2, 0.0)), (0.9, 1.4, 1.4)) < d:
        d = min(d, mk_tassel_d((bv[0], bv[1], abs(bv[2])), t, slam))
    if sphere(fv, MASK_R + 0.8) < d:
        d = min(d, mk_face_d(fv, fa, fb))
    if box_sdf(sub(bv, (-0.9, 4.9, 0.0)), (2.6, 2.6, 5.8)) < d:
        d = min(d, min(mk_keep_stone_d(bv), mk_keep_wall_d(bv)))
        d = min(d, min(mk_keep_roof_d(bv), mk_keep_gold_d(bv)))
        d = min(d, min(mk_pine_trunk_d(bv), mk_pine_pad_d(bv)))
    for si in range(2):
        s = select(-1.0, 1.0, si == 0)
        sh, elbow, wrist, along, al, size = mk_claw_rig(s, claw_lift, claw_out, small_lift, slam)
        reach = 2.9 * size * 1.9 + 1.0
        bound = min(min(capsule(bv, sh, elbow, 1.0 * size), capsule(bv, elbow, wrist, 1.0 * size)), sphere(sub(bv, wrist), reach))
        if bound < d:
            d = min(d, mk_claw_d(bv, s, t, claw_lift, claw_out, small_lift, slam, click))
    for k in range(8):
        root, knee, end, foot = mk_leg_rig(k, pose_y, lean_z, roll, yaw, slam)
        bound = min(min(capsule(p, root, knee, 0.6), capsule(p, knee, end, 0.6)), capsule(p, end, foot, 0.3))
        if bound < d:
            d = min(d, mk_leg_d(p, k, pose_y, lean_z, roll, yaw, slam))
    return d


# ---------------------------------------------------------------------------------------------
# the paint (mask_mat)
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def mk_cut(x, at):
    return smoothstep(at - 0.012, at + 0.012, x)


@njit(cache=True, fastmath=True)
def mk_line(d, w):
    return 1.0 - mk_cut(abs(d), w)


@njit(cache=True, fastmath=True)
def mk_inside(d):
    return 1.0 - mk_cut(d, 0.0)


@njit(cache=True, fastmath=True)
def mk_bump(d):
    return 1.0 - smoothstep(0.0, 1.0, d)


@njit(cache=True, fastmath=True)
def mk_ell(x, y, cx, cy, rx, ry):
    return len2((x - cx) / rx, (y - cy) / ry)


@njit(cache=True, fastmath=True)
def mk_face_ink(fv, fa, fb):
    th = math.atan2(fv[2], fv[0])
    ph = math.asin(clamp(fv[1] / max(length(fv), 0.001), -1.0, 1.0))
    a = th * MASK_R
    b = ph * MASK_R
    ax = abs(a)
    yy = ph / select(0.55, 0.42, ph > 0.0)
    xx = th / mix(0.65, 0.8, smoothstep(-0.9, 0.0, yy))
    rho = len2(xx, yy)
    bare = fb[0]
    grim = fb[1]
    drop = clamp(fa[3], 0.0, 1.2) * 0.62
    s = a / 1.9
    s2 = s * s
    taper = max(1.0 - s2 * s2, 0.0)
    opn = bare * 0.25 * taper
    dy = b - (-1.0 - grim * s2)
    liner = mk_inside(mk_ell(ax, b, 1.1, 0.15, 0.896, 0.896) - 1.0)
    sweep = mk_line(b - (0.3 + (ax - 2.0) * 0.75), 0.07) * smoothstep(2.05, 2.2, ax) * smoothstep(3.0, 2.7, ax)
    cheek_line = mk_line(mk_ell(ax, b, 2.25, -0.85, 1.0, 0.8) - 1.0, 0.05) * mk_cut(b, -0.75) * smoothstep(2.9, 2.5, ax)
    furrow = mk_line(ax - (0.13 + (b - 0.5) * 0.2), 0.035) * smoothstep(0.75, 0.9, b) * smoothstep(1.4, 1.25, b)
    kumadori = max(max(sweep, cheek_line), furrow)
    wings = mk_line(mk_ell(ax, b, 0.4, -0.66, 0.4, 0.32) - 1.0, 0.05) * (1.0 - mk_cut(b, -0.6))
    nostril = mk_inside(mk_ell(ax, b, 0.3, -0.72, 0.15, 0.08) - 1.0)
    fold = mk_line(ax - (0.7 + (-0.6 - b) * 1.7), 0.03) * smoothstep(-0.55, -0.65, b) * smoothstep(-1.1, -0.85, b)
    creases = max(max(wings, nostril), fold)
    lips_apart = mk_inside(abs(dy) - opn)
    within = smoothstep(0.99, 0.93, abs(s))
    tooth = mk_line(fract(s * 5.5 + 0.5) - 0.5, 0.045)
    gap = 0.1 + 0.5 * drop
    band = mk_inside(abs(dy + 0.5 * drop) - gap)
    g = (dy + 0.5 * drop) / gap
    fang = mk_bump(abs(abs(s) - 0.6) / 0.14)
    share = 0.34 / (drop + 0.11)
    upper_row = mk_cut(g, 1.0 - share * (1.0 + fang * 1.8))
    lower_row = 1.0 - mk_cut(g, -1.0 + share)
    in_gape = mix3(INK_BLACK, mix3(INK_CREAM, INK_BLACK, tooth), max(upper_row, lower_row))
    mouth_ink = mix3(mix3(INK_CREAM, INK_BLACK, tooth), in_gape, band * clamp(drop * 4.0, 0.0, 1.0))
    lip_edge = max(mk_line(abs(dy) - opn, mix(0.065, 0.03, clamp(bare * 4.0, 0.0, 1.0))), mk_line(abs(dy) - (opn + 0.22), 0.025) * mk_cut(taper, 0.02))
    chin_line = mk_line(dy + 0.62 + drop, 0.03) * smoothstep(0.75, 0.5, abs(s))
    guard_d = 0.87 - (abs(xx) + min(yy, 0.0) * -0.15)
    guard = mk_inside(guard_d) * smoothstep(0.35, 0.25, yy)
    brim_d = 0.86 - (yy + xx * xx * -0.25)
    lacquer = max(guard, mk_inside(brim_d))
    lacquer_edge = max(mk_line(guard_d, 0.012) * smoothstep(0.35, 0.25, yy), mk_line(brim_d, 0.012))
    ink = mix3(INK_BRICK, INK_BRICK_DARK, kumadori)
    ink = mix3(ink, INK_BLACK, max(creases, chin_line))
    ink = mix3(ink, INK_BLACK, liner)
    ink = mix3(ink, INK_BLACK, lip_edge * within)
    ink = mix3(ink, mouth_ink, max(lips_apart, band * clamp(drop * 4.0, 0.0, 1.0)) * within)
    ink = mix3(ink, INK_LACQUER, lacquer)
    ink = mix3(ink, INK_CREAM, lacquer_edge)
    return mix3(ink, INK_BLACK, mk_line(rho - 0.955, 0.012))


@njit(cache=True, fastmath=True)
def mk_eye_ink(fv, t, w, fa, fb):
    side = select(-1.0, 1.0, fv[2] > 0.0)
    c = mk_fpt(side * 1.1, 0.15, -0.02)
    l = mk_tan(sub(fv, c), side * 1.1, 0.15)
    x = l[2] / 0.8
    y = l[1] / 0.8
    r = len2(x, y)
    every = 7.3333
    ph = t - math.floor(t / every) * every
    blink = 1.0 - smoothstep(0.05, 0.08, abs(ph - 1.7))
    wink = mk_pose(0.0, 0.0, 0.0, 1.0, w)
    shut = select(wink * 0.25, wink, side > 0.0)
    lid_u = clamp(mk_pose(0.5 + 0.7 * blink, 0.3, 0.05, 0.55, w) + shut, 0.0, 1.0)
    lid_l = clamp(mk_pose(0.2 + 0.9 * blink, 0.35, 0.0, 0.5, w) + shut, 0.0, 1.0)
    upper = 1.0 - lid_u
    lower = lid_l - 1.0
    slant = (0.3 + fa[1] * 0.3) * side
    pupil_r = mk_pose(0.3, 0.28, 0.22, 0.24, w)
    cross = fb[3]
    gx = clamp(cross * 0.45 * -side, pupil_r - 0.86, 0.86 - pupil_r)
    gy = clamp(0.1 - cross * 0.5, pupil_r - 0.86, 0.86 - pupil_r)
    arch = 1.0 - x * x * 0.4
    tip = x * slant
    y_u = upper * arch + tip
    y_l = lower * arch + tip * (1.0 - abs(lower))
    opn = mk_cut(y_u, y) * mk_cut(y, y_l)
    lash = max(mk_line(y - y_u, 0.09), mk_line(y - y_l, 0.05))
    pupil = mk_cut(pupil_r, len2(x - gx, y - gy))
    white = mix3(INK_CREAM, INK_BLACK, pupil)
    lid = mix3(INK_BRICK, INK_BRICK_DARK, mk_cut(y, y_u))
    front = mix3(mix3(lid, white, opn), INK_BLACK, max(lash, mk_cut(r, 0.88)))
    return mix3(INK_BLACK, front, smoothstep(-0.05, 0.02, l[0]))


@njit(cache=True, fastmath=True)
def mk_lame_ink(ph):
    return mix3(mix3(INK_LACQUER, INK_BRICK, mk_cut(ph, 0.9)), INK_BLACK, 1.0 - mk_cut(ph, 0.05))


@njit(cache=True, fastmath=True)
def mk_rope_ink(m, v):
    twist = 1.0 - mk_cut(abs(math.sin(m * 30.0 + v * 12.566)), 0.35)
    return mix3(INK_CREAM, INK_BARK, twist * 0.8)


@njit(cache=True, fastmath=True)
def mk_leg_ink(p, k, pose_y, lean_z, roll, yaw, slam):
    root, knee, end, foot = mk_leg_rig(k, pose_y, lean_z, roll, yaw, slam)
    v = p
    s1 = mk_seg(v, root, knee)
    s2 = mk_seg(v, knee, end)
    s3 = mk_seg(v, end, foot)
    around = math.atan2(v[1] - end[1], v[0] - end[0])
    col = mk_lame_ink(fract(s1[1] * 5.0))
    best = s1[0]
    if s2[0] < best:
        best = s2[0]
        col = mk_lame_ink(fract(s2[1] * 5.0))
    if s3[0] < best:
        best = s3[0]
        col = mix3(mix3(INK_BRICK, INK_CREAM, mk_cut(s3[1], 0.55)), INK_BLACK, mk_cut(s3[1], 0.92))
    cord = max(1.0 - smoothstep(0.30, 0.34, length(sub(v, knee))), 1.0 - smoothstep(0.19, 0.23, length(sub(v, end))))
    return mix3(col, mk_rope_ink(v[1] * 3.0, around), cord)


@njit(cache=True, fastmath=True)
def mk_claw_ink(bv, t, claw_lift, claw_out, small_lift, slam, click):
    s = select(-1.0, 1.0, bv[2] > 0.0)
    sh, elbow, wrist, along, al, size = mk_claw_rig(s, claw_lift, claw_out, small_lift, slam)
    ln = 2.9 * size
    a1 = mk_seg(bv, sh, elbow)
    a2 = mk_seg(bv, elbow, wrist)
    palm_m = dot(sub(bv, wrist), along) / ln
    col = mk_lame_ink(fract(a1[1] * 5.0))
    best = a1[0]
    if a2[0] < best:
        best = a2[0]
        col = mk_lame_ink(fract(a2[1] * 5.0))
    cord = 1.0 - smoothstep(0.38 * 1.1 * size, 0.45 * 1.1 * size, length(sub(bv, elbow)))
    col = mix3(col, mk_rope_ink(bv[1] * 3.0, bv[0]), cord)
    if palm_m > 0.0:
        pp = fract(palm_m * 4.0)
        plate = mix3(mix3(INK_LACQUER, INK_BRICK, mk_cut(pp, 0.88)), INK_BLACK, 1.0 - mk_cut(pp, 0.05))
        wcord = 1.0 - mk_cut(abs(palm_m - 0.12), 0.06)
        col = mix3(plate, mk_rope_ink(palm_m * 4.0, bv[1]), wcord)
    if palm_m > 0.86:
        tip = add(wrist, mul(along, ln * 1.75))
        fm = claw_arc_warp_t(bv, add(wrist, mul(along, 0.88 * ln)), tip)
        col = mix3(mix3(INK_BRICK, INK_CREAM, mk_cut(fm, 0.62)), INK_BLACK, mk_cut(fm, 0.965))
    return col


@njit(cache=True, fastmath=True)
def mask_mat(p, n, ch):
    """Returns (albedo, rough, metal, coat_w, coat_r, sheen_c, sss_c, tilt, id)."""
    t, pose_y, lean_z, roll, yaw, claw_lift, claw_out, small_lift, slam, click = ch[0], ch[1], ch[2], ch[3], ch[4], ch[5], ch[6], ch[7], ch[8], ch[9]
    w = mk_mood(claw_lift, slam)
    fa = mk_face_a(w)
    fb = mk_face_b(w)
    bv, fv = frames(p, pose_y, lean_z, roll, yaw, slam, fb[2])
    fvm = (fv[0], fv[1], abs(fv[2]))
    pid = 1.0
    best = mk_hull_d(bv)
    dm = mk_mound_d(bv)
    if dm < best:
        best = dm
        pid = 9.0
    ds = mk_sode_d(bv, mk_sode_angle(t, slam))
    if ds < best:
        best = ds
        pid = 7.0
    dt = mk_tassel_d((bv[0], bv[1], abs(bv[2])), t, slam)
    if dt < best:
        best = dt
        pid = 8.0
    df = mk_face_d(fv, fa, fb)
    if df < best:
        best = df
        pid = 2.0
    d1 = mk_keep_stone_d(bv)
    if d1 < best:
        best = d1
        pid = 10.0
    d1 = mk_keep_wall_d(bv)
    if d1 < best:
        best = d1
        pid = 11.0
    d1 = mk_keep_roof_d(bv)
    if d1 < best:
        best = d1
        pid = 12.0
    d1 = mk_keep_gold_d(bv)
    if d1 < best:
        best = d1
        pid = 13.0
    d1 = mk_pine_trunk_d(bv)
    if d1 < best:
        best = d1
        pid = 14.0
    d1 = mk_pine_pad_d(bv)
    if d1 < best:
        best = d1
        pid = 15.0
    d1 = min(mk_claw_d(bv, 1.0, t, claw_lift, claw_out, small_lift, slam, click), mk_claw_d(bv, -1.0, t, claw_lift, claw_out, small_lift, slam, click))
    if d1 < best:
        best = d1
        pid = 16.0
    dleg = 1000.0
    leg_k = 0
    for k in range(8):
        dk = mk_leg_d(p, k, pose_y, lean_z, roll, yaw, slam)
        if dk < dleg:
            dleg = dk
            leg_k = k
    if dleg < best:
        best = dleg
        pid = 17.0
    if pid == 2.0:
        de = mk_fell(fvm, 1.1, 0.15, -0.02, (0.24, 0.8, 0.8))
        dbr = min(mk_brow_d(fv, 1.0, fa[0], fa[1], fa[2]), mk_brow_d(fv, -1.0, fa[0], fa[1], fa[2]))
        dte = mk_teeth_d(fvm, fa, fb)
        dbrim = mk_brim_d(fv)
        near = 0.02
        if dbrim < near:
            pid = 6.0
        if de < near:
            pid = 3.0
        if dbr < near:
            pid = 4.0
        if dte < near:
            pid = 5.0

    albedo = INK_LACQUER
    rough = 0.16
    metal = 0.0
    coat_w = 0.9
    coat_r = 0.05
    sheen_c = (0.0, 0.0, 0.0)
    sss_c = (0.0, 0.0, 0.0)
    tilt = (0.0, 0.0, 0.0)
    if pid == 1.0:
        e = ((bv[0] - HULL_C[0]) / HULL_R[0], (bv[1] - HULL_C[1]) / HULL_R[1], (bv[2] - HULL_C[2]) / HULL_R[2])
        up = e[1] / max(length(e), 0.001)
        psi = math.atan2(e[1], e[2])
        mm = (bv[0] + 2.6) / 6.9
        ribs = 1.0 - mk_cut(abs(math.sin(psi * 11.0)), 0.09)
        lace = 1.0 - mk_cut(abs(math.sin(mm * 70.0 + psi * 6.0)), 0.18)
        band = mix3(INK_BRICK, INK_CREAM, lace * 0.85)
        lines = max(mk_line(up + 0.15, 0.012), mk_line(up + 0.5, 0.012))
        bowl = mk_cut(up, -0.15)
        albedo = mix3(mix3(mix3(INK_BRICK_DARK, band, mk_cut(up, -0.5)), INK_LACQUER, bowl), INK_BLACK, lines)
        albedo = mix3(albedo, BRASS, ribs * bowl)
        metal = ribs * bowl
        rough = mix(mix(0.42, 0.16, bowl), 0.28, ribs * bowl)
        coat_w = mix(0.55, 0.9, bowl)
        dome = carapace_dome_warp(sub(bv, HULL_C), HULL_R)
        tilt = mul(granules(dome, n, 0.16, 0.25), 1.0 - bowl * 0.7)
    elif pid == 2.0:
        albedo = mk_face_ink(fv, fa, fb)
        rough = 0.36
        coat_w = 0.6
        coat_r = 0.08
        sss_c = mul(INK_BRICK, 0.18)
        tilt = granules(bv, n, 0.11, 0.3)
    elif pid == 3.0:
        albedo = mk_eye_ink(fv, t, w, fa, fb)
        rough = 0.22
        coat_w = 1.0
        coat_r = 0.03
    elif pid == 4.0:
        edge = 1.0 - smoothstep(0.15, 0.2, abs(length(fv) - (MASK_R + 0.3)))
        albedo = mix3(INK_LACQUER, INK_BRICK, edge)
    elif pid == 5.0:
        s = math.atan2(fv[2], fv[0]) * MASK_R / 1.9
        tooth = mk_line(fract(s * 5.5 + 0.5) - 0.5, 0.045)
        tusky = smoothstep(1.3, 1.5, abs(math.atan2(fv[2], fv[0]) * MASK_R))
        albedo = mix3(mix3(INK_CREAM, INK_BLACK, tooth * (1.0 - tusky)), hmul(INK_CREAM, (1.0, 0.95, 0.82)), tusky)
        rough = 0.32
        coat_w = 0.35
        sss_c = mul(INK_CREAM, 0.12)
    elif pid == 6.0:
        lip = smoothstep(0.32, 0.4, length(fv) - MASK_R)
        key = mk_line(length(fv) - MASK_R - 0.2, 0.02)
        albedo = mix3(mix3(INK_LACQUER, INK_CREAM, key), BRASS, lip)
        metal = lip
        rough = mix(0.16, 0.3, lip)
    elif pid == 7.0:
        ab = mk_sode_ab(bv, mk_sode_angle(t, slam))
        aa = ab[0]
        bb = ab[1]
        row = fract(bb * 6.0)
        scale = fract(aa * 18.0)
        scales = mix3(INK_LACQUER, INK_BLACK, max(1.0 - mk_cut(row, 0.08), 1.0 - mk_cut(abs(scale - 0.5), 0.03)))
        lace_at = abs(fract(aa * 9.0) - 0.5)
        lace = 1.0 - mk_cut(lace_at, 0.05)
        knot = (1.0 - mk_cut(lace_at, 0.11)) * (1.0 - mk_cut(abs(row - 0.16), 0.06))
        laced = mix3(mix3(scales, INK_BRICK, lace), INK_CREAM, knot)
        crown = 1.0 - mk_cut(bb, 0.1)
        albedo = mix3(laced, mix3(INK_BRICK, INK_CREAM, mk_cut(bb, 0.085)), crown)
    elif pid == 8.0:
        kp = mk_tassel_pt(0.3, t, slam)
        knot = 1.0 - smoothstep(0.2, 0.3, length(sub((bv[0], bv[1], abs(bv[2])), kp)))
        tuft = smoothstep(-0.3, -0.5, bv[1] - kp[1])
        threads = (1.0 - mk_cut(abs(math.sin(math.atan2(bv[0] + 2.6, abs(bv[2]) - 0.9) * 10.0)), 0.25)) * tuft
        albedo = mix3(mix3(INK_BRICK, INK_CREAM, knot), INK_BRICK_DARK, threads)
        rough = 0.7
        coat_w = 0.0
        sheen_c = mul(INK_BRICK, 0.4)
    elif pid == 9.0:
        patch = mk_cut(math.sin(bv[0] * 8.4) * math.sin(bv[2] * 6.3) + 0.3 * noise2(bv[0] * 2.0, bv[2] * 2.0), 0.45)
        albedo = mix3(INK_MOSS, INK_MOSS_DEEP, patch)
        rough = 0.85
        coat_w = 0.0
        sheen_c = mul(INK_MOSS, 0.25)
    elif pid == 10.0:
        mm = (bv[1] - 2.9) / 0.7
        course = 1.0 - mk_cut(abs(fract(mm * 3.0) - 0.5), 0.04)
        around = math.atan2(bv[2], bv[0] + 0.7) * 0.15915494 + 0.5
        joint = 1.0 - mk_cut(abs(fract(around * 8.0 + fract(mm * 2.5)) - 0.5), 0.04)
        albedo = mul(mix3(INK_STONE, INK_BARK, min(course + joint, 1.0) * 0.8), 0.9 + 0.1 * noise2(bv[0] * 6.0, bv[1] * 6.0 + bv[2] * 6.0))
        rough = 0.85
        coat_w = 0.0
    elif pid == 11.0:
        y0 = select(select(3.55, 4.75, bv[1] > 4.65), 5.65, bv[1] > 5.6)
        h = select(select(1.0, 0.75, bv[1] > 4.65), 0.6, bv[1] > 5.6)
        rows = select(select(8.0, 6.0, bv[1] > 4.65), 4.0, bv[1] > 5.6)
        mm = (bv[1] - y0) / h
        around = math.atan2(bv[2], bv[0] + 0.7) * 0.15915494 + 0.5
        skirt = 1.0 - mk_cut(mm, 0.28)
        win = (1.0 - mk_cut(abs(fract(around * rows) - 0.5), 0.13)) * mk_cut(mm, 0.45) * (1.0 - mk_cut(mm, 0.75))
        top = mk_cut(mm, 0.92)
        albedo = mix3(mix3(INK_CREAM, INK_BLACK, min(skirt + win, 1.0)), INK_BLACK, top)
        rough = mix(0.88, 0.2, min(skirt + win + top, 1.0))
        coat_w = mix(0.0, 0.8, min(skirt + win + top, 1.0))
    elif pid == 12.0:
        around = math.atan2(bv[2], bv[0] + 0.7) * 0.15915494 + 0.5
        tiles = 1.0 - mk_cut(abs(fract(around * 48.0) - 0.5), 0.12)
        y0 = select(select(4.45, 5.4, bv[1] > 5.2), 6.15, bv[1] > 6.05)
        eave = 1.0 - smoothstep(0.05, 0.08, bv[1] - y0)
        hip = 1.0 - smoothstep(0.03, 0.06, abs(abs(bv[0] + 0.7) - abs(bv[2])))
        albedo = mix3(mix3(mix3(INK_BRICK, INK_BRICK_DARK, tiles * 0.9), INK_BLACK, eave), BRASS, hip * (1.0 - eave))
        metal = hip * (1.0 - eave)
        rough = mix(0.45, 0.2, eave)
        coat_w = mix(0.3, 0.9, eave)
    elif pid == 13.0:
        albedo = BRASS
        metal = 1.0
        rough = 0.25
        coat_w = 0.0
    elif pid == 14.0:
        crack = 1.0 - mk_cut(abs(math.sin(bv[1] * 11.0 + math.sin(bv[0] * 7.0) * 2.0)), 0.25)
        albedo = mix3(INK_BARK, INK_BLACK, crack * 0.7)
        rough = 0.9
        coat_w = 0.0
    elif pid == 15.0:
        needles = 1.0 - mk_cut(abs(math.sin(bv[0] * 9.0 + bv[2] * 13.0 + 2.0 * noise2(bv[0] * 3.0, bv[2] * 3.0))), 0.35)
        under = smoothstep(0.1, -0.35, n[1])
        albedo = mix3(mix3(INK_MOSS, INK_MOSS_DEEP, needles * 0.85), mul(INK_MOSS_DEEP, 0.8), under)
        rough = 0.8
        coat_w = 0.0
        sheen_c = mul(INK_MOSS, 0.35)
        sss_c = mul(INK_MOSS_DEEP, 0.3)
    elif pid == 16.0:
        albedo = mk_claw_ink(bv, t, claw_lift, claw_out, small_lift, slam, click)
        tilt = granules(bv, n, 0.09, 0.25)
        rough = 0.2
    elif pid == 17.0:
        albedo = mk_leg_ink(p, leg_k, pose_y, lean_z, roll, yaw, slam)
        tilt = granules(bv, n, 0.08, 0.25)
        rough = 0.2
    return albedo, rough, metal, coat_w, coat_r, sheen_c, sss_c, tilt, pid


# ---------------------------------------------------------------------------------------------
# stdlib::materials::bsdf lobes (ggx_energy is a fit: E(r, mu) and its cosine average)
# ---------------------------------------------------------------------------------------------


@njit(cache=True, fastmath=True)
def ggx_energy(rough, mu):
    r2 = rough * rough
    e = 1.0 - r2 * (0.55 - 0.35 * mu) * (1.0 - 0.5 * mu)
    return (clamp(e, 0.3, 1.0), clamp(1.0 - 0.47 * r2, 0.3, 1.0))


@njit(cache=True, fastmath=True)
def pow5(x):
    x2 = x * x
    return x2 * x2 * x


@njit(cache=True, fastmath=True)
def fresnel(f0, mu):
    k = pow5(1.0 - clamp(mu, 0.0, 1.0))
    return (f0[0] + (1 - f0[0]) * k, f0[1] + (1 - f0[1]) * k, f0[2] + (1 - f0[2]) * k)


@njit(cache=True, fastmath=True)
def ggx_dv(nh, nv, nl, rough):
    a = max(rough * rough, 0.002)
    a2 = a * a
    q = (1.0 - nh * nh) + nh * nh * a2
    gv = nl * math.sqrt(a2 + (1.0 - a2) * nv * nv)
    gl = nv * math.sqrt(a2 + (1.0 - a2) * nl * nl)
    return a2 / (6.283185307 * q * q * max(gv + gl, 1e-8))


@njit(cache=True, fastmath=True)
def ggx_ms(eo, ei, favg):
    ea = eo[1]
    lost = 1.0 - ea
    k = (1.0 - eo[0]) * (1.0 - ei) * 0.318309886 / max(lost, 1e-6)
    return (favg[0] * favg[0] * ea / max(1.0 - favg[0] * lost, 1e-6) * k,
            favg[1] * favg[1] * ea / max(1.0 - favg[1] * lost, 1e-6) * k,
            favg[2] * favg[2] * ea / max(1.0 - favg[2] * lost, 1e-6) * k)


@njit(cache=True, fastmath=True)
def ggx_reflect(nh, nv, nl, rough, f_half, favg, eo):
    ei = ggx_energy(rough, nl)[0]
    dv = ggx_dv(nh, nv, nl, rough)
    ms = ggx_ms(eo, ei, favg)
    return ((f_half[0] * dv + ms[0]) * nl, (f_half[1] * dv + ms[1]) * nl, (f_half[2] * dv + ms[2]) * nl)


@njit(cache=True, fastmath=True)
def lobe_ggx_bump(albedo, rough, metal, tilt, n, v, l):
    m = normalize(add(n, tilt))
    nv = max(dot(m, v), 0.02)
    f0 = mix3((0.04, 0.04, 0.04), albedo, metal)
    fv = fresnel(f0, nv)
    eo = ggx_energy(rough, nv)
    trans = 1.0 - eo[0] * (fv[0] * 0.2126 + fv[1] * 0.7152 + fv[2] * 0.0722)
    gn = dot(n, l)
    if gn <= 0.0:
        return (0.0, 0.0, 0.0), trans
    nl = max(dot(m, l), 0.0)
    horizon = smoothstep(0.0, 0.12, gn)
    spec = (0.0, 0.0, 0.0)
    vl = add(v, l)
    if nl > 0.0 and dot(vl, vl) > 1e-8:
        h = normalize(vl)
        f = fresnel(f0, max(dot(v, h), 0.0))
        favg = ((1 + 20 * f0[0]) / 21, (1 + 20 * f0[1]) / 21, (1 + 20 * f0[2]) / 21)
        spec = ggx_reflect(clamp(dot(m, h), 0.0, 1.0), nv, nl, rough, f, favg, eo)
    k = (1.0 - metal) * 0.318309886 * nl
    diff = (albedo[0] * (1 - fv[0]) * k, albedo[1] * (1 - fv[1]) * k, albedo[2] * (1 - fv[2]) * k)
    return mul(add(diff, spec), horizon), trans


@njit(cache=True, fastmath=True)
def lobe_coat_bump(weight, rough, tilt, n, v, l):
    m = normalize(add(n, tilt))
    nv = max(dot(m, v), 0.02)
    eo = ggx_energy(rough, nv)
    fv = fresnel((0.04, 0.04, 0.04), nv)[0]
    trans = 1.0 - weight * eo[0] * fv
    gn = dot(n, l)
    if gn <= 0.0:
        return (0.0, 0.0, 0.0), trans
    nl = dot(m, l)
    vl = add(v, l)
    spec = (0.0, 0.0, 0.0)
    if nl > 0.0 and dot(vl, vl) > 1e-8:
        h = normalize(vl)
        f = fresnel((0.04, 0.04, 0.04), max(dot(v, h), 0.0))
        spec = ggx_reflect(clamp(dot(m, h), 0.0, 1.0), nv, nl, rough, f, (1.8 / 21, 1.8 / 21, 1.8 / 21), eo)
    return mul(spec, weight * smoothstep(0.0, 0.12, gn)), trans


@njit(cache=True, fastmath=True)
def lobe_sheen(color, rough, n, v, l):
    nl = clamp(dot(n, l), 0.0, 1.0)
    nv = clamp(dot(n, v), 0.0, 1.0)
    if nl <= 0.0 or nv <= 0.0:
        return (0.0, 0.0, 0.0), 1.0
    nh = clamp(dot(n, normalize(add(v, l))), 0.0, 1.0)
    inv_r = 1.0 / clamp(rough, 0.02, 1.0)
    d = (2.0 + inv_r) * max(1.0 - nh * nh, 0.0) ** (0.5 * inv_r) * 0.159154943
    vis = 0.25 / max(nl + nv - nl * nv, 1e-6)
    return mul(color, d * vis * nl), 1.0


@njit(cache=True, fastmath=True)
def lobe_sss(color, radius, n, v, l):
    w = clamp(radius * 4.0, 0.0, 1.0)
    lit = min(dot(l, l), 1.0)
    wrap = max(dot(n, l) + w, 0.0) / ((1.0 + w) * (1.0 + w))
    return mul(color, 0.31830988 * wrap * lit * w), 1.0


@njit(cache=True, fastmath=True)
def eval_stack(mat, n, v, l):
    """ggx_bump + sss + sheen + coat_bump, evaluated bottom-to-top (each layer attenuates the stack below)."""
    albedo, rough, metal, coat_w, coat_r, sheen_c, sss_c, tilt, pid = mat
    c, tr = lobe_ggx_bump(albedo, rough, metal, tilt, n, v, l)
    acc = c
    c, tr = lobe_sss(sss_c, 0.25, n, v, l)
    acc = add(mul(acc, tr), c)
    c, tr = lobe_sheen(sheen_c, 0.55, n, v, l)
    acc = add(mul(acc, tr), c)
    c, tr = lobe_coat_bump(coat_w, coat_r, mul(tilt, 0.3), n, v, l)
    return add(mul(acc, tr), c)


# ---------------------------------------------------------------------------------------------
# the harness: sandbar, sky, sun_sky, ACES
# ---------------------------------------------------------------------------------------------

SKY_PATCHES = np.array([
    [0.3996526002883911, 0.9166666865348816, 0.0], [-0.48772361874580383, 0.75, 0.44679486751556396],
    [0.07100989669561386, 0.5833333730697632, -0.8091228604316711], [0.5531073808670044, 0.4166666865348816, 0.7214298248291016],
    [-0.9534448385238647, 0.25, -0.16865061223506927], [0.8408204317092896, 0.08333331346511841, -0.5348613262176514],
    [-0.25870034098625183, -0.08333337306976318, 0.9623563289642334], [-0.4462720453739166, -0.25, -0.8592678904533386],
    [0.8538990616798401, -0.4166666269302368, 0.3118418753147125], [-0.7507836222648621, -0.5833333730697632, 0.3099130690097809],
    [0.2803475260734558, -0.75, -0.5990869998931885], [0.11960970610380173, -0.9166666269302368, 0.38133421540260315],
])
# The harness emits no Sky or Sun kind, so sun_sky lights with the stdlib defaults
# (lighting/emitters.loft DEFAULT_SUN_COLOR, sky/environment.loft DEFAULT_ZENITH / DEFAULT_HORIZON, has_sky false);
# mask_sky only paints the background.
SUN_COLOR = (2.2, 2.0, 1.7)
DOME_Z = (0.16, 0.29, 0.55)
DOME_H = (0.48, 0.55, 0.64)
SKY_H = (0.86, 0.66, 0.48)
SKY_Z = (0.22, 0.38, 0.66)


@njit(cache=True, fastmath=True)
def sky_dome(d):
    up = clamp(d[1], -1.0, 1.0)
    if up >= 0.0:
        return mix3(DOME_H, DOME_Z, math.sqrt(up))
    return mix3((0.24, 0.21, 0.16), (0.12, 0.10, 0.08), math.sqrt(-up))


@njit(cache=True, fastmath=True)
def mask_sky(rd, sun):
    up = clamp(rd[1], 0.0, 1.0)
    sky = mix3(SKY_H, SKY_Z, math.sqrt(up))
    g = max(0.0, dot(rd, sun)) ** 16.0 * 0.6
    return add(sky, mul((1.0, 0.8, 0.5), g))


@njit(cache=True, fastmath=True)
def sandbar_d(p):
    return box_sdf(sub(p, (0.0, -1.76, 0.0)), (40.0, 0.04, 40.0))


@njit(cache=True, fastmath=True)
def scene_d(p, ch):
    return min(mask_sdf(p, ch), sandbar_d(p))


@njit(cache=True, fastmath=True)
def scene_normal(p, ch):
    e = 0.006
    a = scene_d((p[0] + e, p[1] - e, p[2] - e), ch)
    b = scene_d((p[0] - e, p[1] - e, p[2] + e), ch)
    c = scene_d((p[0] - e, p[1] + e, p[2] - e), ch)
    d = scene_d((p[0] + e, p[1] + e, p[2] + e), ch)
    return normalize((a - b - c + d, -a - b + c + d, -a + b - c + d))


@njit(cache=True, fastmath=True)
def soft_shadow(p, l, ch):
    res = 1.0
    t = 0.05
    for _ in range(90):
        h = scene_d(add(p, mul(l, t)), ch)
        res = min(res, 10.0 * h / t)
        if res < 0.002 or t > 40.0:
            break
        t += clamp(h, 0.03, 1.2)
    return clamp(res, 0.0, 1.0)


@njit(cache=True, fastmath=True)
def ambient_occ(p, n, ch):
    occ = 0.0
    sca = 1.0
    for i in range(5):
        h = 0.06 + 0.22 * i
        d = scene_d(add(p, mul(n, h)), ch)
        occ += (h - d) * sca
        sca *= 0.75
    return clamp(1.0 - 1.1 * occ, 0.0, 1.0)


@njit(cache=True, fastmath=True)
def sandbar_mat(p):
    rip = fbm2((p[0] * 0.6, 0.0, p[2] * 1.1))
    pool = smoothstep(0.42, 0.6, rip)
    sand = mix3((0.40, 0.31, 0.21), (0.70, 0.58, 0.40), rip)
    albedo = mix3(sand, (0.10, 0.30, 0.34), pool * 0.6)
    return (albedo, mix(0.7, 0.1, pool), 0.0, 0.8 * pool, 0.05, (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), (0.0, 0.0, 0.0), 0.0)


@njit(cache=True, fastmath=True)
def aces(x):
    a, b, c, d, e = 2.51, 0.03, 2.43, 0.59, 0.14
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0)


@njit(cache=True, fastmath=True)
def to_srgb(x):
    return 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1.0 / 2.4) - 0.055


@njit(cache=True, fastmath=True)
def shade_pixel(ro, rd, ch, sun):
    t = 0.0
    hit = False
    for _ in range(400):
        p = add(ro, mul(rd, t))
        d = scene_d(p, ch)
        if d < 0.0015 * max(t, 1.0):
            hit = True
            break
        t += d * 0.92
        if t > 120.0:
            break
    if not hit:
        return mask_sky(rd, sun)
    p = add(ro, mul(rd, t))
    n = scene_normal(p, ch)
    v = mul(rd, -1.0)
    if mask_sdf(p, ch) <= sandbar_d(p):
        mat = mask_mat(p, n, ch)
    else:
        mat = sandbar_mat(p)
    po = add(p, mul(n, 0.02))
    sh = soft_shadow(po, sun, ch)
    ao = ambient_occ(p, n, ch)
    col = mul(hmul(eval_stack(mat, n, v, sun), SUN_COLOR), sh)
    for i in range(12):
        l = (SKY_PATCHES[i, 0], SKY_PATCHES[i, 1], SKY_PATCHES[i, 2])
        e = mul(sky_dome(l), 0.85 * 1.0471976 * ao)
        col = add(col, hmul(eval_stack(mat, n, v, l), e))
    # a far haze so the sandbar falls off into the sky
    fog = 1.0 - math.exp(-max(t - 30.0, 0.0) * 0.02)
    return mix3(col, mask_sky(rd, sun), fog)


@njit(cache=True, fastmath=True, parallel=True)
def render(eye, at, fov_deg, w, h, ch, sun, aa):
    img = np.zeros((h, w, 3))
    fwd = normalize(sub(at, eye))
    right = normalize((fwd[1] * 0.0 - fwd[2] * 1.0, fwd[2] * 0.0 - fwd[0] * 0.0, fwd[0] * 1.0 - fwd[1] * 0.0))
    up = (right[1] * fwd[2] - right[2] * fwd[1], right[2] * fwd[0] - right[0] * fwd[2], right[0] * fwd[1] - right[1] * fwd[0])
    th = math.tan(math.radians(fov_deg) * 0.5)
    for j in prange(h):
        for i in range(w):
            acc = (0.0, 0.0, 0.0)
            for s in range(aa):
                ox = ((s % 2) + 0.5) / 2.0 if aa > 1 else 0.5
                oy = ((s // 2) + 0.5) / 2.0 if aa > 1 else 0.5
                u = (2.0 * (i + ox) / w - 1.0) * th * w / h
                vv = (1.0 - 2.0 * (j + oy) / h) * th
                rd = normalize(add(add(fwd, mul(right, u)), mul(up, vv)))
                acc = add(acc, shade_pixel(eye, rd, ch, sun))
            c = mul(acc, 1.0 / aa)
            img[j, i, 0] = to_srgb(aces(c[0]))
            img[j, i, 1] = to_srgb(aces(c[1]))
            img[j, i, 2] = to_srgb(aces(c[2]))
    return img


def demo_channels(sim_time):
    """The harness's demo dance (test_mask.loft) at a time."""
    b = sim_time * 2.0
    return np.array([
        sim_time,
        0.18 * (0.5 + 0.5 * math.sin(b * 3.14159265)),
        0.35 * math.sin(b * 0.78539816),
        0.05 * math.sin(b * 0.78539816),
        0.06 * math.sin(b * 0.39269908),
        0.5 + 0.5 * math.sin(b * 1.57079633),
        0.0,
        0.3,
        clamp((b - 16.0 * math.floor(b / 16.0) - 10.0) / 4.0, 0.0, 1.0),
        0.5 + 0.5 * math.cos(b * 6.28318531),
    ])


def channels(t=0.0, pose_y=0.0, lean_z=0.0, roll=0.0, yaw=0.0, claw_lift=0.0, claw_out=0.0, small_lift=0.0, slam=0.0, click=0.0):
    return np.array([t, pose_y, lean_z, roll, yaw, claw_lift, claw_out, small_lift, slam, click], dtype=np.float64)


SUN = tuple(np.array([0.15, 0.8, 0.6]) / np.linalg.norm([0.15, 0.8, 0.6]))


def save_webp(img, path):
    from PIL import Image
    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path, "WEBP", quality=95)


def label(img, text):
    from PIL import Image, ImageDraw
    im = Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8))
    dr = ImageDraw.Draw(im)
    dr.rectangle([0, 0, 8 * len(text) + 14, 22], fill=(20, 16, 22))
    dr.text((7, 5), text, fill=(240, 226, 196))
    return np.asarray(im).astype(np.float64) / 255.0


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "out/mask_preview"
    os.makedirs(out, exist_ok=True)
    pw, ph = int(os.environ.get("PANEL_W", 800)), int(os.environ.get("PANEL_H", 450))
    aa = int(os.environ.get("AA", 4))
    rest = channels()
    # Panels: front hero (the lineup's low front single, eye a little higher), 3/4 hero, back architecture,
    # and the dance: the furious glare at the top of Claw Crush's wind-up (eyes crossed, jaw dropped).
    shots = [
        ("front hero (lowFront, rest: stern)", (30.0, 4.0, 0.0), (0.0, 3.4, 0.0), 30.0, rest),
        ("3/4 hero (rest)", (24.0, 9.0, 17.0), (1.5, 3.2, 0.5), 38.0, rest),
        ("back: kabuto, keep & pines (lowRear+)", (-22.0, 11.0, -9.0), (0.0, 3.6, 0.0), 38.0, rest),
        ("dance: Claw Crush wind-up, furious nirami", (26.0, 6.5, 13.0), (2.0, 4.2, 1.0), 44.0,
         channels(t=1.0, pose_y=-0.1, lean_z=0.2, roll=0.04, yaw=0.08, claw_lift=0.0, small_lift=0.4, slam=0.6, click=0.8)),
    ]
    tiles = []
    for name, eye, at, fov, ch in shots:
        img = render(eye, at, fov, pw, ph, ch, SUN, aa)
        tiles.append(label(img, name))
        print("rendered", name, flush=True)
    top = np.concatenate(tiles[:2], axis=1)
    bot = np.concatenate(tiles[2:], axis=1)
    save_webp(np.concatenate([top, bot], axis=0), os.path.join(out, "mask_turnaround.webp"))
    # Close-ups of the face: stern at rest, and the taunt's mie (triumphant, eyes crossed).
    cw, chh = int(os.environ.get("CLOSE_W", 800)), int(os.environ.get("CLOSE_H", 600))
    c1 = render((18.0, 5.2, 3.0), (4.6, 2.4, 0.0), 26.0, cw, chh, rest, SUN, aa)
    c2 = render((18.0, 5.2, 3.0), (4.6, 2.4, 0.0), 26.0, cw, chh,
                channels(t=1.0, claw_lift=0.0, slam=0.6, click=0.6), SUN, aa)
    save_webp(np.concatenate([label(c1, "face: stern (rest)"), label(c2, "face: furious nirami (slam 0.6)")], axis=1),
              os.path.join(out, "mask_face_closeup.webp"))
    print("done", out)


if __name__ == "__main__":
    main()
