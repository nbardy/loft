"""CPU mirror of scenes/reefback_lineup/islander.loft: the same SDF and the same paint/PBR equations, line for line,
in numba, sphere-traced on the CPU (the host GPU is held by long training jobs; specs/reefback_lineup_faithful_port.md §4).

Run from a clean directory (a stray bisect.py in /tmp shadows the stdlib):
  uv run --no-project --with numba --with numpy --with pillow python -I scenes/reefback_lineup/preview_islander.py OUT.webp

Mirrored exactly: every primitive (stdlib round_cone / capsule / ellipsoid / bezier_cone / smin / smax), every map
(Loft prelude rot_x/y/z conventions), the IK, the pose functions, the baked plan (islander_plan.plan(), the same numbers
the GENERATED block holds), the stdlib noises (hash3, noise2, cellular2, facet_site, granules), chitin_warp and the
islander_mat paint. The lighting is a small stand-in for sun_sky + ShadowMap + tonemap_aces: the stdlib chitin `wet`
lobe under the sun with a marched soft shadow, a hemispherical sky term with 5-tap AO, a Fresnel sky reflection carrying
the coat and the Airy thin film, sheen, emission, ACES. The only acceleration is bounding spheres round part groups,
which return a lower bound of the same field (the surfaces are unchanged).
"""
import hashlib
import math
import os
import sys

import numpy as np
from numba import njit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import islander_plan as IP  # noqa: E402

PL = IP.plan()
PP, LP = PL['P'], PL['LP']
AY, AX, AZ = IP.euler_for_rows([PP['fore'], PP['rise_rh'], PP['axis']])
SHELL_TIP = np.array(PP['tip'])
SHELL_AXIS = np.array(PP['axis'])
SHELL_FORE = np.array(PP['fore'])
SHELL_RISE = np.array(PP['rise_rh'])
LIGHT_BACK, LIGHT_PHI = LP['top']
LIGHT_AT = np.array(LP['at'])
LIGHT_FOOT = np.array(LP['tower_foot'])
LIGHT_DIR = np.array(LP['dir'])
LIGHT_TOP = LIGHT_FOOT + LIGHT_DIR * 1.6
LIGHT_GALLERY = LIGHT_FOOT + LIGHT_DIR * 1.44
PLINTH_A = np.array(PL['plinth'][0])
PLINTH_B = np.array(PL['plinth'][1])
GROVE0 = np.array(PL['groves'][0]['site'])
GROVE1 = np.array(PL['groves'][1]['site'])
BARN = np.array([list(np.add(a, np.multiply(o, -0.1 * s))) + list(np.add(a, np.multiply(o, 0.2 * s))) + [0.3 * s, 0.17 * s]
                 for a, o, s in PL['barnacles']])
TRUNK = np.array([t['trunk'][0] + t['trunk'][1] + [t['trunk'][2], t['trunk'][3]] for g in PL['groves'] for t in g['trees']])
CROWN = np.array([list(c) + [r] for g in PL['groves'] for t in g['trees'] for c, r in t['crowns']])


def _eye_arr(e):
    E = IP.eye_numbers(e)
    n0u, n1u, uu = E['lidU']
    n0l, n1l, ul = E['lidL']
    return np.array(E['root'] + E['tip'] + E['mid'] + [0.0, E['R'], E['side']] + E['F'] + E['side0'] + E['up0']
                    + n0u + n1u + uu + n0l + n1l + ul + [E['upper'], E['lower'], E['pupil']])


EYE_R = _eye_arr(IP.EYES[0])
EYE_L = _eye_arr(IP.EYES[1])

INK_BLACK = np.array([0.075, 0.07, 0.09]); INK_CREAM = np.array([0.93, 0.88, 0.75])
INK_BRICK = np.array([0.66, 0.22, 0.13]); INK_BRICK_DARK = np.array([0.42, 0.12, 0.09])
INK_MOSS = np.array([0.47, 0.56, 0.24]); INK_MOSS_DEEP = np.array([0.2, 0.32, 0.17])
INK_STONE = np.array([0.7, 0.63, 0.5]); INK_BARK = np.array([0.3, 0.2, 0.14])
INK_CORAL = np.array([0.86, 0.56, 0.46]); INK_PAPER = np.array([0.97, 0.86, 0.6])

RIDE, FLOOR = 1.35, -1.7
COIL_C, COIL_R, COIL_A, COIL_T, AXK, LNW, MOUTH_AT, WHORLS = 2.7, 2.7, 4.6, 6.49, 0.586957, 1.098612, 0.75, 3.0
MOUTH_OUT = np.array([0.731689, -0.681639, 0.0]); MOUTH_AHEAD = np.array([0.681639, 0.731689, 0.0])
SHOW_LO, SHOW_HI, BAND_E = 0.006680, 1.910641, 0.260274
CLAW_L, CLAW_R = 8.64, 2.28
CLAW_SHOULDER = np.array([3.9, -0.1, 2.255]); CUT_SHOULDER = np.array([3.9, -0.1, -2.255])
TAU = 6.2831853


# ---------------------------------------------------------------- vector helpers
@njit(cache=True, fastmath=True)
def v3(x, y, z):
    return np.array((float(x), float(y), float(z)))


@njit(cache=True, fastmath=True)
def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


@njit(cache=True, fastmath=True)
def length(a):
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


@njit(cache=True, fastmath=True)
def normalize(a):
    return a / max(length(a), 1e-12)


@njit(cache=True, fastmath=True)
def cross(a, b):
    return v3(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


@njit(cache=True, fastmath=True)
def clamp(x, lo, hi):
    return min(max(x, lo), hi)


@njit(cache=True, fastmath=True)
def smoothstep(e0, e1, x):
    u = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)


@njit(cache=True, fastmath=True)
def mix(a, b, t):
    return a + (b - a) * t


@njit(cache=True, fastmath=True)
def fract(x):
    return x - np.floor(x)


@njit(cache=True, fastmath=True)
def cut(x, at, w):
    return smoothstep(at - w, at + w, x)


@njit(cache=True, fastmath=True)
def rot_x(p, a):
    s, c = math.sin(a), math.cos(a)
    return v3(p[0], c * p[1] + s * p[2], c * p[2] - s * p[1])


@njit(cache=True, fastmath=True)
def rot_y(p, a):
    s, c = math.sin(a), math.cos(a)
    return v3(c * p[0] + s * p[2], p[1], c * p[2] - s * p[0])


@njit(cache=True, fastmath=True)
def rot_z(p, a):
    s, c = math.sin(a), math.cos(a)
    return v3(c * p[0] + s * p[1], c * p[1] - s * p[0], p[2])


# ---------------------------------------------------------------- stdlib solids (stdlib/sdf/solid.loft)
@njit(cache=True, fastmath=True)
def smin(a, b, k):
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * k * 0.25


@njit(cache=True, fastmath=True)
def smax(a, b, k):
    return -smin(-a, -b, k)


@njit(cache=True, fastmath=True)
def capsule(p, a, b, r):
    pa = p - a
    ba = b - a
    h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0)
    return length(pa - ba * h) - r


@njit(cache=True, fastmath=True)
def ellipsoid(v, r):
    return (length(v / r) - 1.0) * min(r[0], min(r[1], r[2]))


@njit(cache=True, fastmath=True)
def round_cone(p, a, b, ra, rb):
    ba = b - a
    ln = length(ba)
    delta = ra - rb
    pa = p - a
    if ln <= abs(delta):
        if delta >= 0:
            return length(pa) - ra
        return length(p - b) - rb
    span = max(ln, 1e-6)
    axis = ba / span
    y = dot(pa, axis)
    rho = length(pa - axis * y)
    s = delta / span
    c = math.sqrt((1 - s) * (1 + s))
    station = clamp(y - rho * s / max(c, 1e-6), 0.0, ln)
    return length(pa - axis * station) - (ra - s * station)


@njit(cache=True, fastmath=True)
def bezier_cone(p, a, b, c, ra, rb):
    ab = b - a
    bc = c - b
    p1 = a + ab * 0.4375 + bc * 0.0625
    p2 = a + ab * 0.75 + bc * 0.25
    p3 = a + ab * 0.9375 + bc * 0.5625
    r1, r2, r3 = mix(ra, rb, 0.25), mix(ra, rb, 0.5), mix(ra, rb, 0.75)
    return min(min(round_cone(p, a, p1, ra, r1), round_cone(p, p1, p2, r1, r2)),
               min(round_cone(p, p2, p3, r2, r3), round_cone(p, p3, c, r3, rb)))


# ---------------------------------------------------------------- stdlib noise (value.loft, cellular.loft)
@njit(cache=True, fastmath=False)
def hash3(x, y, z):
    M = 0xFFFFFFFF
    h = (((x & M) * 73856093) & M) ^ (((y & M) * 19349663) & M)
    h = h ^ (((z & M) * 83492791) & M)
    h = ((h ^ (h >> 13)) * 1274126177) & M
    h = h ^ (h >> 16)
    return float(h & 16777215) / 16777216.0


@njit(cache=True, fastmath=True)
def planar_corner(x, y, ox, oy):
    ang = TAU * hash3(x, y, 0)
    return math.cos(ang) * ox + math.sin(ang) * oy


@njit(cache=True, fastmath=True)
def noise2(px, py):
    cx, cy = np.floor(px), np.floor(py)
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
def cellular2_x(px, py):
    cx, cy = np.floor(px), np.floor(py)
    qx, qy = px - cx, py - cy
    first = 8.0
    for j in range(3):
        for i in range(3):
            x = int(cx) + i - 1
            y = int(cy) + j - 1
            lx = i - 1 + hash3(x, y, 0)
            ly = j - 1 + hash3(x, y, 1)
            d = (lx - qx) ** 2 + (ly - qy) ** 2
            if d < first:
                first = d
    return math.sqrt(first)


@njit(cache=True, fastmath=True)
def facet_site(p):
    c0, c1, c2 = np.floor(p[0]), np.floor(p[1]), np.floor(p[2])
    q = v3(p[0] - c0, p[1] - c1, p[2] - c2)
    first = 12.0
    second = 12.0
    site = v3(c0, c1, c2)
    for k in range(3):
        for j in range(3):
            for i in range(3):
                x, y, z = int(c0) + i - 1, int(c1) + j - 1, int(c2) + k - 1
                lx = i - 1 + hash3(x, y, z)
                ly = j - 1 + hash3(x, y, z + 109)
                lz = k - 1 + hash3(x, y, z + 227)
                d = (lx - q[0]) ** 2 + (ly - q[1]) ** 2 + (lz - q[2]) ** 2
                if d < first:
                    second = first
                    first = d
                    site = v3(c0 + lx, c1 + ly, c2 + lz)
                else:
                    second = min(second, d)
    return site, math.sqrt(second) - math.sqrt(first)


@njit(cache=True, fastmath=True)
def granules(q, n, pitch, amp):
    g, _ = facet_site(q / pitch)
    d = q / pitch - g
    t = d - n * dot(d, n)
    return t * (amp * 2.0 * (1.0 - smoothstep(0.30, 0.42, length(d))))


@njit(cache=True, fastmath=True)
def mottle(q, pitch, cover):
    g, gw = facet_site(q / pitch)
    r = length(q / pitch - g)
    e = 0.004 / pitch
    size = (0.12 + 0.55 * cover) * (0.7 + 0.6 * fract(g[0] * 7.13 + g[1] * 3.71 + g[2] * 5.17))
    spot = 1.0 - smoothstep(size - e, size + e, r)
    return spot * smoothstep(0.10 - e, 0.10 + e, gw) * (1.0 if cover >= 0.01 else 0.0)


@njit(cache=True, fastmath=True)
def limb_albedo(q, axis, n, colour, mark, bx, by, taper, tip):
    len2 = max(dot(axis, axis), 1e-6)
    along = clamp(dot(q, axis) / len2, 0.0, 1.0)
    stretched = q - axis * (dot(q, axis) / len2 * 0.45)
    mottled = mix(colour, mark, mottle(stretched, 0.04, bx) * smoothstep(-0.1, 0.5, n[1]))
    banded = mix(mottled, mark, by * (1.0 - smoothstep(0.10, 0.16, abs(along - 0.45))))
    tipped = mix(banded, tip, smoothstep(0.55, 0.75, 1.0 - taper) * smoothstep(0.5, 0.95, along))
    return tipped * (1.0 - 0.45 * smoothstep(0.82, 1.0, along))


@njit(cache=True, fastmath=True)
def limb_tilt(q, axis, n, gx, gy):
    dr = normalize(axis + 1e-7)
    radial = normalize(n - dr * dot(n, dr) + 1e-5)
    across = normalize(cross(dr, v3(0.0, 1.0, 0.0)) + 1e-5)
    phi = math.atan2(dot(radial, cross(dr, across)), dot(radial, across))
    facet = (np.floor(phi / 1.2566 + 0.5) * 1.2566 - phi) * 0.8
    return granules(q, n, gx, 0.18 * gy) + cross(dr, radial) * facet


@njit(cache=True, fastmath=True)
def barnacle_crust(q, pitch, cover):
    g, _ = facet_site(q / max(pitch, 0.005))
    d = length(q / max(pitch, 0.005) - g)
    crater = (1.0 - smoothstep(0.24, 0.36, d)) * smoothstep(0.06, 0.16, d)
    patch = smoothstep(1.0 - cover, 1.0 - cover + 0.25, 0.5 + 0.5 * noise2(q[0] * 5.2, q[2] * 5.2))
    return crater * patch


@njit(cache=True, fastmath=True)
def carapace_dome_warp(q, ax, ay, az):
    nx, ny, nz = q[0] / ax, q[1] / ay, q[2] / az
    r = math.sqrt(nx * nx + ny * ny + nz * nz + 0.0001)
    flank = 1.0 + 0.34 * smoothstep(0.65, -0.35, ny / r)
    return v3(nx / max(0.35, r) * flank * ax, q[1], nz / max(0.35, r) * flank * az)


@njit(cache=True, fastmath=True)
def shell_whorl_ribs(whorl, axial):
    suture = 1.0 - smoothstep(0.04, 0.14, abs(fract(whorl) - 0.5) * 2.0)
    ribs = 0.5 + 0.5 * math.cos(whorl * 6.2831853 + 2.4 * noise2(whorl * 3.0, axial * 5.0))
    return clamp(ribs * (1.0 - 0.65 * suture) + 0.15 * suture, 0.0, 1.0)


# ---------------------------------------------------------------- islander.loft helpers
@njit(cache=True, fastmath=True)
def ik_knee(a, e, l1, l2, pole):
    d = e - a
    dist = max(length(d), 1e-4)
    dr = d / dist
    ln = clamp(dist, abs(l1 - l2) + 0.01, l1 + l2 - 0.01)
    ca = clamp((l1 * l1 + ln * ln - l2 * l2) / (2.0 * l1 * ln), -1.0, 1.0)
    sa = math.sqrt(max(1.0 - ca * ca, 0.0))
    side = pole - dr * dot(pole, dr)
    pp = side / max(length(side), 1e-4)
    return a + dr * (l1 * ca) + pp * (l1 * sa)


@njit(cache=True, fastmath=True)
def ik_end(a, e, l1, l2):
    d = e - a
    dist = max(length(d), 1e-4)
    return a + d / dist * clamp(dist, abs(l1 - l2) + 0.01, l1 + l2 - 0.01)


@njit(cache=True, fastmath=True)
def bone(b, a, c, ln, ra, rb):
    d = c - a
    u = d / max(length(d), 1e-4)
    m = rot_x(rot_z(b - a, math.atan2(-u[0], u[1])), math.atan2(u[2], math.sqrt(u[0] * u[0] + u[1] * u[1])))
    return round_cone(m, v3(0.0, 0.0, 0.0), v3(0.0, ln, 0.0), ra, rb)


@njit(cache=True, fastmath=True)
def to_body(g, pose_y, lean_z, roll, yaw):
    return rot_x(rot_y(g - v3(0.0, RIDE + pose_y, lean_z), yaw), roll)


@njit(cache=True, fastmath=True)
def dir_to_body(g, roll, yaw):
    return rot_x(rot_y(g, yaw), roll)


# ---- shell
@njit(cache=True, fastmath=True)
def coil_c(back):
    s = math.exp(-LNW * back)
    psi = MOUTH_AT + TAU * back
    return v3(COIL_C * s * math.cos(psi), -COIL_C * s * math.sin(psi), -COIL_T * AXK * s)


@njit(cache=True, fastmath=True)
def coil_rad(back):
    s = math.exp(-LNW * back)
    flare = 1.0 + 0.12 * (1.0 - smoothstep(0.0, 0.07, back))
    close = math.sqrt(clamp((WHORLS - back) * 10.0, 0.0, 1.0))
    return COIL_R * s * flare * close


@njit(cache=True, fastmath=True)
def throat_rad(back):
    s = math.exp(-LNW * back)
    k = clamp(back / 0.22, 0.0, 1.0)
    return COIL_R * s * 0.97 * math.sqrt(max(1.0 - k * k, 0.0))


@njit(cache=True, fastmath=True)
def coil_seg(k, b0, b1):
    return round_cone(k, coil_c(b0), coil_c(b1), coil_rad(b0), coil_rad(b1))


@njit(cache=True, fastmath=True)
def isl_shell(b):
    cq = rot_z(rot_x(rot_y(b - SHELL_TIP, AY), AX), AZ)
    k = v3(cq[0], cq[1], cq[2] * AXK)
    last = 1e6
    for i in range(4):
        last = min(last, coil_seg(k, 0.0175 * i, 0.0175 * (i + 1)))
    for i in range(11):
        last = min(last, coil_seg(k, 0.07 + 0.0390909 * i, 0.07 + 0.0390909 * (i + 1)))
    rest = 1e6
    for i in range(12):
        rest = min(rest, coil_seg(k, 0.5 + 0.0416667 * i, 0.5 + 0.0416667 * (i + 1)))
    for i in range(16):
        rest = min(rest, coil_seg(k, 1.0 + 0.0625 * i, 1.0 + 0.0625 * (i + 1)))
    for i in range(8):
        rest = min(rest, coil_seg(k, 2.0 + 0.125 * i, 2.0 + 0.125 * (i + 1)))
    ahead = dot(k, MOUTH_AHEAD)
    lipside = dot(k, MOUTH_OUT)
    cut_mouth = smax(last, min(ahead, lipside), 0.3)
    throat = 1e6
    for i in range(6):
        b0 = -0.06 + 0.0466667 * i
        b1 = -0.06 + 0.0466667 * (i + 1)
        throat = min(throat, round_cone(k, coil_c(b0), coil_c(b1), throat_rad(b0), throat_rad(b1)))
    return min(smax(cut_mouth, -throat, 0.12), rest)


# ---- carapace
@njit(cache=True, fastmath=True)
def isl_carapace(b):
    front = ellipsoid(b - v3(2.0, 0.1, 0.0), v3(3.0, 1.25, 4.1))
    shoulder = ellipsoid(b - v3(2.3, -0.05, 0.0), v3(2.5, 1.0, 4.05))
    tl = ellipsoid(rot_z(b - v3(0.0, 1.05, 0.0), -0.534), v3(2.2, 1.05, 3.1))
    return smin(smin(front, shoulder, 0.5), tl, 0.9)


# ---- legs
@njit(cache=True, fastmath=True)
def leg_root(i, s):
    x = 3.6 if i == 0 else (2.8 if i == 1 else 2.0)
    return v3(x, -0.1, s * 3.485)


@njit(cache=True, fastmath=True)
def leg_foot_g(i, s):
    x = 7.2 if i == 0 else (4.6 if i == 1 else 1.8)
    z = 7.4 if i == 0 else (9.4 if i == 1 else 10.0)
    return v3(x, FLOOR, s * z)


@njit(cache=True, fastmath=True)
def leg_joints(j, pose):
    i = j % 3
    s = 1.0 if j >= 3 else -1.0
    root = leg_root(i, s)
    foot = to_body(leg_foot_g(i, s), pose[0], pose[1], pose[2], pose[3])
    ankle = foot + v3(0.0, 1.6, 0.0)
    knee = ik_knee(root, ankle, 4.0, 3.8, v3(0.0, 0.928477, 0.371391 * s))
    toe = ik_end(root, ankle, 4.0, 3.8)
    tip = toe + (foot - toe) / max(length(foot - toe), 1e-4) * 1.6
    return root, knee, toe, tip


@njit(cache=True, fastmath=True)
def isl_legs(b, pose):
    d = 1e6
    for j in range(6):
        root, knee, toe, tip = leg_joints(j, pose)
        d = min(d, bone(b, root, knee, 4.0, 0.5, 0.40))
        d = min(d, bone(b, knee, toe, 3.8, 0.40, 0.25))
        d = min(d, bone(b, toe, tip, 1.6, 0.23, 0.07))
    return d


# ---- great claw
@njit(cache=True, fastmath=True)
def slam_p(s):
    return smoothstep(0.0, 0.45, s)


@njit(cache=True, fastmath=True)
def slam_q(s):
    return smoothstep(0.55, 0.92, s)


@njit(cache=True, fastmath=True)
def claw_along(lift, out, slam):
    p, q = slam_p(slam), slam_q(slam)
    toward = v3(0.912871, 0.0, 0.408248)
    rest_a = normalize(v3(-0.3, 0.92, 0.15) + v3(0.1, 0.35, 0.75) * lift + v3(0.0, 0.0, 0.5) * out)
    back_a = normalize(v3(0.0, 0.8, 0.0) - toward * 0.6)
    hit_a = normalize(toward - v3(0.0, 0.1, 0.0))
    return normalize(mix(mix(rest_a, back_a, p), hit_a, q * p))


@njit(cache=True, fastmath=True)
def claw_face_raw(slam):
    p, q = slam_p(slam), slam_q(slam)
    toward = v3(0.912871, 0.0, 0.408248)
    back_n = normalize(v3(0.0, 0.6, 0.0) + toward * 0.8)
    return mix(mix(v3(0.7, 0.0, 0.7), back_n, p), v3(0.0, 1.0, 0.0), q * p)


@njit(cache=True, fastmath=True)
def claw_wrist(t, lift, out, slam):
    p, q = slam_p(slam), slam_q(slam)
    drift = v3(0.25 * math.sin(t * 1.07), 0.3 * math.sin(t * 1.32 + 1.0), 0.2 * math.sin(t * 1.19 + 2.0))
    rest = v3(5.6, 1.2, 4.955) + v3(0.0, 1.1, 0.8) * lift + v3(0.0, 0.0, 1.6) * out + drift
    cocked = rest + v3(-1.2, 1.4, 0.3)
    goal = mix(mix(rest, cocked, p), v3(8.2, -0.9, 4.6), q * p)
    return ik_end(CLAW_SHOULDER, goal, 2.688, 2.52)


@njit(cache=True, fastmath=True)
def claw_gape(lift, slam, click):
    p, q = slam_p(slam), slam_q(slam)
    g = mix(0.12 + 0.45 * lift, 1.05, p) * (1.0 - p * smoothstep(0.55, 0.95, q))
    opened = smoothstep(0.0, 0.7, click) * (1.0 - smoothstep(0.86, 1.0, click))
    return mix(g, 1.1, opened)


@njit(cache=True, fastmath=True)
def claw_euler(a, o, n):
    ax = math.atan2(-n[1], math.sqrt(n[0] * n[0] + n[2] * n[2]))
    ay = math.atan2(-n[0], n[2])
    r1 = v3(math.cos(ay), 0.0, math.sin(ay))
    r2 = v3(-math.sin(ax) * math.sin(ay), math.cos(ax), math.sin(ax) * math.cos(ay))
    return ay, ax, math.atan2(dot(a, r2), dot(a, r1))


@njit(cache=True, fastmath=True)
def hand_seg(h, m0, s0, g0, m1, s1, g1):
    return round_cone(h, v3(CLAW_L * m0, 0.5 * CLAW_R * s0, 0.0), v3(CLAW_L * m1, 0.5 * CLAW_R * s1, 0.0), 0.5 * CLAW_R * g0, 0.5 * CLAW_R * g1)


@njit(cache=True, fastmath=True)
def hand_d(hl):
    h = v3(hl[0], hl[1] * 0.5, hl[2])
    d = hand_seg(h, 0.0, 0.0, 0.55, 0.12, 0.0, 0.85)
    d = smin(d, hand_seg(h, 0.12, 0.0, 0.85, 0.3, 0.0, 1.0), 0.2)
    d = smin(d, hand_seg(h, 0.3, 0.0, 1.0, 0.45, 0.0, 0.95), 0.2)
    d = smin(d, hand_seg(h, 0.45, 0.0, 0.95, 0.56, -0.27, 0.7), 0.2)
    d = smin(d, hand_seg(h, 0.56, -0.27, 0.7, 0.66, -0.4, 0.42), 0.15)
    d = smin(d, hand_seg(h, 0.66, -0.4, 0.42, 0.85, -0.42, 0.28), 0.1)
    return smin(d, hand_seg(h, 0.85, -0.42, 0.28, 1.0, -0.2, 0.1), 0.08)


@njit(cache=True, fastmath=True)
def dactyl_d(dq):
    d = 1e6
    for i in range(4):
        a0, a1 = 0.1875 * i, 0.1875 * (i + 1)
        p0 = v3(5.76 * math.sin(a0), -5.76 * (1.0 - math.cos(a0)), 0.0)
        p1 = v3(5.76 * math.sin(a1), -5.76 * (1.0 - math.cos(a1)), 0.0)
        d = smin(d, round_cone(dq, p0, p1, 0.8208 * (1.0 - 0.195 * i), 0.8208 * (1.0 - 0.195 * (i + 1))), 0.06)
    return d


@njit(cache=True, fastmath=True)
def isl_claw(b, t, ch):
    lift, out, slam, click = ch[0], ch[1], ch[3], ch[4]
    w = claw_wrist(t, lift, out, slam)
    elbow = ik_knee(CLAW_SHOULDER, w, 2.688, 2.52, v3(0.0, 0.514496, 0.857493))
    arm = smin(bone(b, CLAW_SHOULDER, elbow, 2.688, 0.912, 0.78), bone(b, elbow, w, 2.52, 0.78, 0.64), 0.2)
    a = claw_along(lift, out, slam)
    o = normalize(cross(claw_face_raw(slam), a))
    n = cross(a, o)
    ey, ex, ez = claw_euler(a, o, n)
    hp = rot_z(rot_x(rot_y(b - w, ey), ex), ez)
    palm = hand_d(hp)
    dq = rot_z(hp - v3(CLAW_L * 0.55, CLAW_R * 0.45, 0.0), claw_gape(lift, slam, click))
    return min(smin(arm, palm, 0.35), dactyl_d(dq))


# ---- cutter
@njit(cache=True, fastmath=True)
def cutter_wrist(t, lift):
    idle = v3(0.19 * math.sin(t * 2.83), 0.27 * math.sin(t * 2.51 + 0.7), 0.21 * math.sin(t * 1.57 + 1.9)) * 0.6
    return ik_end(CUT_SHOULDER, v3(5.75, 0.4, -2.705) + v3(0.3, 1.4, -0.4) * lift + idle, 2.219, 2.13)


@njit(cache=True, fastmath=True)
def cutter_finger(b, hinge, along, outv, opn):
    d0 = along * math.cos(opn) + outv * math.sin(opn)
    inw = outv * math.cos(opn) - along * math.sin(opn)
    d = 1e6
    for i in range(3):
        a0, a1 = 0.26667 * i, 0.26667 * (i + 1)
        p0 = hinge + d0 * (2.5875 * math.sin(a0)) - inw * (2.5875 * (1.0 - math.cos(a0)))
        p1 = hinge + d0 * (2.5875 * math.sin(a1)) - inw * (2.5875 * (1.0 - math.cos(a1)))
        d = min(d, capsule(b, p0, p1, 0.198 * (1.0 - 0.28 * i)))
    return d


@njit(cache=True, fastmath=True)
def isl_cutter(b, t, lift):
    w = cutter_wrist(t, lift)
    elbow = ik_knee(CUT_SHOULDER, w, 2.219, 2.13, v3(0.0, 0.447214, -0.894427))
    arm = min(bone(b, CUT_SHOULDER, elbow, 2.219, 0.189, 0.168), bone(b, elbow, w, 2.13, 0.168, 0.144))
    along = normalize(normalize(w - elbow) + v3(0.0, 0.0, 0.55))
    tip = w + along * 2.175
    palm = capsule(b, w + along * 0.25, tip - along * 0.3, 0.34)
    across = normalize(cross(along, v3(0.0, 1.0, 0.0)))
    hinge = w + along * (0.88 * 2.175)
    gape = 0.3 + 0.12 * max(math.sin(t * 1.7), 0.0)
    fa = cutter_finger(b, hinge + across * 0.11, along, across, gape)
    fb = cutter_finger(b, hinge - across * 0.11, along, across * -1.0, gape * 0.35)
    return min(smin(arm, palm, 0.12), min(fa, fb))


# ---- face
@njit(cache=True, fastmath=True)
def lid_d(q, rl, n0, n1):
    return max(abs(length(q) - rl) - 0.04, max(-dot(q, n0), dot(q, n1)))


@njit(cache=True, fastmath=True)
def isl_face_static(b, t):
    d = 1e6
    for j in range(2):
        s = 1.0 if j == 1 else -1.0
        root = v3(4.95, 0.2, -0.5 + s * 0.35)
        d0 = normalize(v3(0.25, -0.1 + 0.14 * s, s))
        up = v3(0.0, 1.0, 0.0)
        upp = normalize(up - d0 * dot(up, d0))
        for i in range(5):
            a0, a1 = 0.38 * i, 0.38 * (i + 1)
            p0 = root + d0 * (1.2105 * math.sin(a0)) + upp * (1.2105 * (1.0 - math.cos(a0)))
            p1 = root + d0 * (1.2105 * math.sin(a1)) + upp * (1.2105 * (1.0 - math.cos(a1)))
            d = min(d, round_cone(b, p0, p1, 0.12 * (1.0 - 0.14 * i), 0.12 * (1.0 - 0.14 * (i + 1))))
    d = min(d, ellipsoid(b - v3(4.775, -0.625, 0.0), v3(0.21, 0.72, 0.6)))
    jaw = 0.08 + 0.12 * max(math.sin(t * 2.1), 0.0)
    fq = v3(b[0], b[1] * 0.32, b[2] * 0.32)
    for j in range(2):
        s = 1.0 if j == 1 else -1.0
        hinge = v3(4.75, -0.3 * 0.32, s * 0.48 * 0.32)
        tipv = v3(5.3 + 0.25 * jaw, (-1.15 + 0.2 * jaw) * 0.32, s * (0.22 + 0.85 * jaw) * 0.32)
        d = min(d, capsule(fq, hinge, tipv, 0.11))
    return d


@njit(cache=True, fastmath=True)
def eye_angles(E, t, lift, which):
    sw = 0.0 if which == 0 else 1.0
    az = 0.05 * math.sin(t * 1.1 + sw) + 0.03 * math.sin(t * 2.3 + sw + 0.7)
    ax = E[11] * (0.22 * lift + 0.03 * math.sin(t * 0.9 + sw + 0.3))
    return az, ax


@njit(cache=True, fastmath=True)
def eye_local(E, q, t, lift, which):
    az, ax = eye_angles(E, t, lift, which)
    return rot_x(rot_z(q - E[0:3], az), ax)


@njit(cache=True, fastmath=True)
def isl_eye(E, b, t, lift, which):
    ep = eye_local(E, b, t, lift, which)
    R = E[10]
    tip, mid = E[3:6], E[6:9]
    stalk = bezier_cone(ep, v3(0.0, 0.0, 0.0), mid, tip, 0.4 * R, 0.27 * R)
    qt = ep - tip
    ball = length(qt) - R
    upper = lid_d(qt, 1.12 * R, E[21:24], E[24:27])
    lower = lid_d(qt, 1.07 * R, E[30:33], E[33:36])
    return min(min(stalk, ball), min(upper, lower))


@njit(cache=True, fastmath=True)
def eye_ink(E, q, t, lift, which):
    e = eye_local(E, q, t, lift, which)
    R = E[10]
    tip = E[3:6]
    F, side0, up0 = E[12:15], E[15:18], E[18:21]
    qt = e - tip
    tl = length(tip)
    m = clamp(dot(e, tip) / (tl * tl), 0.0, 1.0)
    d_stalk = length(e - tip * m) - 0.4 * R + m * 0.13 * R
    d_ball = abs(length(qt) - R)
    d_up = lid_d(qt, 1.12 * R, E[21:24], E[24:27])
    d_lo = lid_d(qt, 1.07 * R, E[30:33], E[33:36])
    ink = mix(mix(INK_CREAM, INK_BLACK, 1.0 - cut(abs(fract(m * 6.0) - 0.5), 0.07, 0.01)), INK_BRICK, 1.0 - cut(m, 0.1, 0.01))
    gloss = 0.0
    best = d_stalk
    if d_ball < best:
        best = d_ball
        z = dot(qt, F) / R
        x = dot(qt, side0) / R
        y = dot(qt, up0) / R
        dd = math.sqrt(x * x + y * y)
        pup = E[41]
        front = cut(z, 0.0, 0.02)
        iris = (1.0 - cut(dd, 0.5, 0.01)) * front
        ring = (1.0 - cut(abs(dd - 0.5), 0.045, 0.01)) * front
        pupil = (1.0 - cut(dd, pup, 0.01)) * front
        glint = (1.0 - cut(math.sqrt((x + 0.35 * pup) ** 2 + (y - 0.45 * pup) ** 2), 0.32 * pup, 0.01)) * front
        white = mix(mix(mix(mix(INK_CREAM, INK_MOSS, iris), INK_BLACK, ring), INK_BLACK, pupil), INK_CREAM, glint)
        ink = mix(INK_BRICK_DARK, white, cut(z, -0.28, 0.03))
        gloss = 1.0
    if d_up < best:
        best = d_up
        a = math.atan2(dot(qt, F), dot(qt, E[27:30]))
        ink = mix(INK_CORAL, INK_BLACK, 1.0 - cut(E[39] - a, 0.2, 0.03))
        gloss = 0.3
    if d_lo < best:
        best = d_lo
        a = math.atan2(dot(qt, F), dot(qt, E[36:39]))
        ink = mix(INK_CORAL, INK_BLACK, 1.0 - cut(E[40] - a, 0.2, 0.03))
        gloss = 0.3
    return ink, gloss


# ---- light, growth
@njit(cache=True, fastmath=True)
def isl_tower(b):
    tower = round_cone(b, LIGHT_FOOT, LIGHT_TOP, 0.55, 0.42)
    g = b - LIGHT_GALLERY
    gallery = math.sqrt((math.sqrt(g[0] * g[0] + g[2] * g[2]) - 0.548) ** 2 + (g[1] / 1.6) ** 2) - 0.052
    return min(tower, gallery)


@njit(cache=True, fastmath=True)
def isl_lantern(b):
    glass = capsule(b, LIGHT_TOP, LIGHT_TOP + LIGHT_DIR * 0.3, 0.2)
    roof = smax(length(b - (LIGHT_TOP + LIGHT_DIR * 0.3)) - 0.25, -dot(b - (LIGHT_TOP + LIGHT_DIR * 0.29), LIGHT_DIR), 0.03)
    spire = capsule(b, LIGHT_TOP + LIGHT_DIR * 0.45, LIGHT_TOP + LIGHT_DIR * 0.62, 0.025)
    finial = length(b - (LIGHT_TOP + LIGHT_DIR * 0.64)) - 0.05
    return min(min(glass, roof), min(spire, finial))


@njit(cache=True, fastmath=True)
def isl_barnacles(b):
    d = 1e6
    for i in range(BARN.shape[0]):
        d = min(d, round_cone(b, BARN[i, 0:3], BARN[i, 3:6], BARN[i, 6], BARN[i, 7]))
    return d


@njit(cache=True, fastmath=True)
def isl_trunks(b):
    d = 1e6
    for i in range(TRUNK.shape[0]):
        d = min(d, round_cone(b, TRUNK[i, 0:3], TRUNK[i, 3:6], TRUNK[i, 6], TRUNK[i, 7]))
    return d


@njit(cache=True, fastmath=True)
def isl_crowns(b):
    d = 1e6
    for i in range(CROWN.shape[0]):
        d = smin(d, length(b - CROWN[i, 0:3]) - CROWN[i, 3], 0.12)
    return d


# ---------------------------------------------------------------- the whole islander (+ the harness's sea)
# Bounding spheres (preview only): a group farther than its sphere returns the sphere's distance, a lower bound.
SH_C = np.array([-1.8, 0.4, -1.6]); SH_R = 9.6
GR_C = np.array([-2.6, 2.6, -1.4]); GR_R = 5.2
FACE_C = np.array([4.9, -0.3, -0.3]); FACE_R = 2.4


@njit(cache=True, fastmath=True)
def parts(p, t, pose, ch, out):
    """All part distances in the body frame (out[0..15]); same pieces as islander_sdf / islander_mat."""
    b = to_body(p, pose[0], pose[1], pose[2], pose[3])
    ds = length(b - SH_C) - SH_R
    if ds > 0.5:
        shell = ds
    else:
        shell = isl_shell(b)
    out[0] = shell
    out[1] = max(shell - 0.12, length(b - GROVE0) - 1.2)
    out[2] = max(shell - 0.12, length(b - GROVE1) - 0.9)
    out[3] = max(shell - 0.1, length(b - LIGHT_AT) - 1.1)
    out[4] = round_cone(b, PLINTH_A, PLINTH_B, 0.88, 0.6325)
    out[5] = isl_tower(b)
    out[6] = isl_lantern(b)
    dg = length(b - GR_C) - GR_R
    if dg > 0.5:
        out[7] = dg
        out[8] = dg
        out[9] = dg
    else:
        out[7] = isl_barnacles(b)
        out[8] = isl_trunks(b)
        out[9] = isl_crowns(b)
    out[10] = isl_carapace(b)
    df = length(b - FACE_C) - FACE_R
    out[11] = df if df > 0.5 else isl_face_static(b, t)
    out[12] = isl_legs(b, pose)
    out[13] = isl_claw(b, t, ch)
    out[14] = isl_cutter(b, t, ch[2])
    out[15] = min(isl_eye(EYE_R, b, t, ch[0], 0), isl_eye(EYE_L, b, t, ch[0], 1))
    return b


@njit(cache=True, fastmath=True)
def islander_sdf(p, t, pose, ch, buf):
    parts(p, t, pose, ch, buf)
    back = min(min(buf[0], min(min(buf[1], buf[2]), buf[3])), min(buf[4], min(buf[5], buf[6])))
    growth = min(buf[7], min(buf[8], buf[9]))
    body_d = smin(buf[10], buf[11], 0.12)
    limbs = min(buf[12], min(buf[13], buf[14]))
    d = min(min(back, growth), min(smin(body_d, limbs, 0.25), buf[15]))
    return max(d, FLOOR - 0.1 - p[1])


@njit(cache=True, fastmath=True)
def scene_sdf(p, t, pose, ch, buf):
    crab = islander_sdf(p, t, pose, ch, buf)
    sea = p[1]  # the harness's Sea: opaque still water at y = 0
    return min(crab, sea), (1 if sea < crab else 0)


# ---------------------------------------------------------------- materials (islander_mat)
@njit(cache=True, fastmath=True)
def shell_patch(back, phi, b0, p0, radius, lumps):
    size = math.exp(-LNW * b0)
    along = (back - b0) * TAU * (COIL_C + COIL_R * math.cos(p0)) * size
    across = math.sin((phi - p0) * 0.5) * 2.0 * COIL_R * size
    dd = along * along + across * across
    ang = along * 1.7 + across * 2.3
    return radius * radius - dd * (1.0 + math.sin(ang * 2.1) * lumps)


@njit(cache=True, fastmath=True)
def shell_ink(back, phi):
    s = phi + math.sin(2.0 * phi) * BAND_E * 0.5
    g = s * 0.95493 + 0.15
    across = (g - np.floor(g)) / 0.3
    up = phi - np.floor(phi * 0.15915494) * TAU
    ca = (up - SHOW_LO) / (SHOW_HI - SHOW_LO)
    in_face = smoothstep(-0.06, -0.05, ca) * (1.0 - smoothstep(1.05, 1.06, ca))
    coil_cream = cut(ca, 0.55, 0.01)
    gl = abs(fract(back * 3.1 + math.sin(back * 4.3) * 0.35) - 0.5)
    brick = mix(INK_BRICK, INK_BRICK_DARK, (1.0 - cut(gl, 0.012, 0.006)) * 0.9)
    boss = cut(back, WHORLS - 0.45, 0.01)
    collar = cut(shell_patch(back, phi, LIGHT_BACK, LIGHT_PHI, 1.1, 0.08), 0.0, 0.03)
    plain = max(boss, collar)
    rim_cream = 1.0 - cut(across, 1.0, 0.01)
    rim_key = max(1.0 - cut(abs(across), 0.06, 0.02), 1.0 - cut(abs(across - 1.0), 0.06, 0.02))
    coil_key = 1.0 - cut(abs(ca - 0.55), 0.035, 0.008)
    in_band = max(mix(rim_cream, coil_cream, in_face), plain)
    band_key = mix(rim_key, coil_key, in_face) * (1.0 - plain)
    suture_key = max((1.0 - cut(abs(up - SHOW_HI), 0.045, 0.01)) * (1.0 - cut(back, WHORLS - 1.0, 0.01)),
                     (1.0 - cut(abs(up - SHOW_LO), 0.045, 0.01)) * cut(back, 1.0, 0.01))
    ink = mix(mix(brick, INK_CREAM, in_band), INK_BLACK, max(band_key, suture_key))
    ink = mix(ink, INK_BLACK, (1.0 - cut(abs(shell_patch(back, phi, LIGHT_BACK, LIGHT_PHI, 1.1, 0.08)), 0.05, 0.02)) * (1.0 - boss))
    return ink


@njit(cache=True, fastmath=True)
def shell_coords(q):
    d = q - SHELL_TIP
    h = dot(d, SHELL_AXIS)
    x = dot(d, SHELL_FORE)
    y = dot(d, SHELL_RISE)
    rho = math.sqrt(x * x + y * y)
    turn = (math.atan2(-y, x) - MOUTH_AT) * 0.15915494
    first = turn - np.floor(turn)
    bb, bp, be = first, 0.0, 9.0
    found = False
    for k in range(5):
        bk = first + k - 1.0
        s = math.exp(-LNW * bk)
        u = (rho / s - COIL_C) / COIL_R
        vv = (h / s + COIL_T) / COIL_A
        e = math.sqrt(u * u + vv * vv)
        flare = 1.0 + 0.12 * (1.0 - smoothstep(0.0, 0.07, bk))
        if (not found) and bk > -0.08 and bk <= WHORLS and e <= flare + 0.06:
            bb, bp, be = bk, math.atan2(vv, u), e
            found = True
    return bb, bp, be


@njit(cache=True, fastmath=True)
def mortar(m, v, courses, rnd):
    course = 1.0 - cut(abs(fract(m * courses) - 0.5), 0.44, 0.02)
    joint = (1.0 - cut(abs(fract(v * rnd + np.floor(m * courses) * 0.5) - 0.5), 0.44, 0.02)) * 0.7
    return max(course, joint)


@njit(cache=True, fastmath=True)
def islander_mat(p, n, t, pose, ch, buf):
    q = parts(p, t, pose, ch, buf)
    nb = dir_to_body(n, pose[2], pose[3])
    # Part ids in islander_mat order: 0 shell, 1 turf, 2 collar, 3 plinth, 4 tower, 5 lantern, 6 barnacles, 7 trunk,
    # 8 crown, 9 carapace, 10 face, 11 legs, 12 claw, 13 cutter, 14 eyes (buf holds turf0/turf1 at 1, 2).
    order_ids = (0, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14)
    pid = 0
    best = buf[0]
    for k in range(1, 16):
        if buf[k] < best:
            best = buf[k]
            pid = order_ids[k]
    albedo = INK_BRICK.copy()
    rough, coatw = 0.45, 0.6
    tilt = granules(q, nb, 0.09, 0.25)
    sheen_c = np.zeros(3)
    film_w = 0.0
    glow = np.zeros(3)
    if pid == 0:
        back, phi, e = shell_coords(q)
        ink = shell_ink(back, phi)
        throat = (1.0 - smoothstep(0.93, 0.985, e)) * (1.0 - smoothstep(0.2, 0.26, back))
        lip = (1.0 - smoothstep(0.02, 0.045, back)) * smoothstep(0.93, 0.985, e)
        ink = mix(mix(ink, INK_CREAM, lip), mix(INK_BRICK_DARK, INK_BLACK, 0.45), throat)
        # spiral_shell_coords(...).z is the radial distance from the axis.
        dd = q - SHELL_TIP
        spz = length(dd - SHELL_AXIS * dot(dd, SHELL_AXIS))
        r0 = shell_whorl_ribs(back * 9.0, phi * 0.159)
        r1 = shell_whorl_ribs(back * 9.0 + 0.05, phi * 0.159)
        tang = normalize(cross(SHELL_AXIS, dd) + v3(0.0, 1e-5, 0.0))
        albedo = ink * (0.92 + 0.08 * r0)
        rough = mix(0.34, 0.22, throat + lip)
        coatw = mix(0.35, 0.85, 1.0 - smoothstep(-1.2, 1.5, q[1]))
        tilt = granules(q, nb, 0.14, 0.15) + tang * ((r1 - r0) * 1.6)
        film_w = 0.10 + 0.55 * max(throat, lip)
    elif pid == 1:
        sd = min(length(q - GROVE0) - 1.2, length(q - GROVE1) - 0.9)
        rim = cut(sd, -0.18, 0.03)
        tuft = noise2(q[0] * 3.1, q[2] * 3.1)
        albedo = mix(mix(INK_MOSS, INK_MOSS_DEEP, 0.35 + 0.35 * tuft), mix(INK_CREAM, INK_BLACK, cut(sd, -0.04, 0.02)), rim)
        rough, coatw = 0.85, 0.05
        sheen_c = INK_MOSS * 0.35
        tilt = granules(q, nb, 0.07, 0.5)
    elif pid == 2:
        crust = barnacle_crust(q, 0.16, 0.75)
        albedo = mix(INK_CREAM, mix(INK_STONE, INK_BARK, 0.35), crust)
        rough, coatw = mix(0.55, 0.8, crust), 0.25
        tilt = granules(q, nb, 0.08, 0.6)
    elif pid == 3:
        courses = 1.0 - cut(abs(fract(q[1] * 4.5 + math.sin(q[0] * 6.0) * 0.15) - 0.5), 0.42, 0.03)
        albedo = mix(INK_CREAM, INK_STONE, courses)
        rough, coatw = 0.7, 0.15
    elif pid == 4:
        rel = q - LIGHT_FOOT
        m = clamp(dot(rel, LIGHT_DIR) / 1.6, 0.0, 1.0)
        radial = rel - LIGHT_DIR * dot(rel, LIGHT_DIR)
        v = math.atan2(radial[2], radial[0]) * 0.15915494 + 0.5
        brick = mix(INK_CORAL, INK_BRICK, mortar(m, v, 16.0, 10.0) * 0.75)
        band = cut(m, 0.74, 0.01) * (1.0 - cut(m, 0.8, 0.01))
        win = (1.0 - cut(abs(v - 0.3), 0.025, 0.006)) * cut(abs(fract(m * 4.0) - 0.5), 0.38, 0.02)
        albedo = mix(mix(brick, INK_CREAM, band), INK_BLACK, win * (1.0 - cut(m, 0.86, 0.01)))
        g = q - LIGHT_GALLERY
        on_gallery = 1.0 - smoothstep(0.08, 0.12, abs(math.sqrt(g[0] * g[0] + g[2] * g[2]) - 0.548) + abs(g[1]) * 0.5)
        rails = cut(abs(fract((math.atan2(g[2], g[0]) * 0.15915494 + 0.5) * 18.0) - 0.5), 0.38, 0.02)
        albedo = mix(albedo, mix(INK_CREAM, INK_BLACK, rails), on_gallery)
        rough, coatw = 0.62, 0.12
        tilt = granules(q, nb, 0.05, 0.3)
    elif pid == 5:
        rel = q - LIGHT_TOP
        m = dot(rel, LIGHT_DIR) / 0.6
        radial = rel - LIGHT_DIR * dot(rel, LIGHT_DIR)
        v = math.atan2(radial[2], radial[0]) * 0.15915494 + 0.5
        mull = 1.0 - cut(abs(fract(v * 8.0) - 0.5), 0.41, 0.02)
        glass = (1.0 - cut(m, 0.47, 0.01)) * cut(m, 0.04, 0.01) * (1.0 - mull)
        ribs = (1.0 - cut(abs(fract(v * 8.0) - 0.5), 0.44, 0.02)) * cut(m, 0.52, 0.01)
        albedo = mix(mix(INK_BLACK, INK_STONE, ribs * 0.8), INK_PAPER, glass)
        rough, coatw = mix(0.35, 0.08, glass), 0.5
        glow = INK_PAPER * (6.0 * glass)
    elif pid == 6:
        crust = barnacle_crust(q * 1.6, 0.1, 0.9)
        albedo = mix(mix(INK_CREAM, INK_STONE, 0.4 + 0.4 * noise2(q[0] * 9.0, q[1] * 9.0)), INK_BARK, crust * 0.8)
        rough, coatw = 0.72, 0.3
        tilt = granules(q, nb, 0.04, 0.8)
    elif pid == 7:
        albedo = INK_BARK * (0.85 + 0.3 * noise2(q[1] * 7.0, q[0] * 2.0))
        rough, coatw = 0.85, 0.0
    elif pid == 8:
        swirl = math.sin(q[0] * 2.5 + math.sin(q[1] * 3.0) * 1.5) + math.sin(q[2] * 2.5 + math.sin(q[0] * 2.2) * 1.5)
        lines = 1.0 - cut(abs(math.sin(swirl * 2.2)), 0.12, 0.04)
        albedo = mix(mix(INK_MOSS_DEEP, INK_MOSS, 0.3 * noise2(q[0] * 4.0, q[2] * 4.0) + 0.15), INK_BLACK, lines * 0.7)
        rough, coatw = 0.6, 0.1
        sheen_c = INK_MOSS * 0.5
        tilt = granules(q, nb, 0.06, 0.9)
    elif pid == 9:
        w = carapace_dome_warp(q - v3(2.0, 0.1, 0.0), 3.0, 1.25, 4.1)
        sv = clamp((q[1] - 0.1) / 1.25, -1.0, 1.0)
        cell = cellular2_x(w[0] * 1.1, w[2] * 1.1)
        mot = smoothstep(0.2, 0.55, noise2(w[0] * 0.9, w[2] * 0.9) * 0.5 + 0.5) * (1.0 - smoothstep(0.15, 0.35, cell))
        top = mix(INK_BRICK, INK_BRICK_DARK, max(mot, 0.25 * noise2(w[0] * 3.0, w[2] * 3.0) + 0.1))
        rim = 1.0 - cut(abs(sv + 0.15), 0.035, 0.02)
        albedo = mix(mix(INK_CREAM, top, cut(sv, -0.2, 0.03)), INK_BLACK, rim)
        rough, coatw = 0.42, 0.7
        tilt = granules(w, nb, 0.11, 0.55)
    elif pid == 10:
        plate = (1.0 - smoothstep(0.05, 0.15, abs(abs(q[2]) - 0.4))) * (1.0 if q[1] <= -0.25 else 0.0) * (1.0 if q[0] >= 4.6 else 0.0)
        m = clamp((-0.3 - q[1]) / 0.85, 0.0, 1.0)
        segs = mix(INK_BRICK, INK_CREAM, cut(m, 0.3, 0.02))
        joint = 1.0 - cut(abs(m - 0.33), 0.025, 0.01)
        bristle = cut(math.sin(m * 40.0), 0.3, 0.1) * cut(abs(q[2]), 0.5, 0.05)
        albedo = mix(INK_BLACK, mix(segs, INK_BLACK, max(joint, bristle)), plate * (1.0 if q[0] >= 4.98 else 0.0))
        rough, coatw = 0.4, 0.6
    elif pid == 11:
        lm, ld = 0.0, 1e6
        laxis, lroot = v3(0.0, -1.0, 0.0), v3(0.0, 0.0, 0.0)
        for j in range(6):
            root, knee, toe, tip = leg_joints(j, pose)
            h0 = clamp(dot(q - root, knee - root) / 16.0, 0.0, 1.0)
            e0 = length(q - root - (knee - root) * h0)
            if e0 < ld:
                ld, lm, laxis, lroot = e0, h0 * 4.0 / 9.4, knee - root, root
            h1 = clamp(dot(q - knee, toe - knee) / 14.44, 0.0, 1.0)
            e1 = length(q - knee - (toe - knee) * h1)
            if e1 < ld:
                ld, lm, laxis, lroot = e1, (4.0 + h1 * 3.8) / 9.4, toe - knee, knee
            h2 = clamp(dot(q - toe, tip - toe) / 2.56, 0.0, 1.0)
            e2 = length(q - toe - (tip - toe) * h2)
            if e2 < ld:
                ld, lm, laxis, lroot = e2, (7.8 + h2 * 1.6) / 9.4, tip - toe, toe
        near_knot = min(abs(lm - 0.4255), abs(lm - 0.8298))
        sv = nb[1]
        mott = limb_albedo(q - lroot, laxis, nb, INK_BRICK, INK_BRICK_DARK, 0.45, 0.0, 0.5, INK_CREAM)
        shellc = mix(INK_CREAM, mott, cut(sv, -0.2, 0.08))
        band = 1.0 - cut(near_knot, 0.028, 0.006)
        ring = 1.0 - cut(near_knot, 0.012, 0.004)
        albedo = mix(mix(mix(shellc, INK_CREAM, max(band, cut(lm, 0.84, 0.01))), INK_BLACK, ring), INK_BLACK, cut(lm, 0.98, 0.005))
        rough, coatw = 0.38, 0.72
        tilt = limb_tilt(q - lroot, laxis, nb, 0.06, 0.6)
    elif pid == 12:
        lift, out, slam, click = ch[0], ch[1], ch[3], ch[4]
        w = claw_wrist(t, lift, out, slam)
        a = claw_along(lift, out, slam)
        o = normalize(cross(claw_face_raw(slam), a))
        nn = cross(a, o)
        rel = q - w
        hx_, hy_, hz_ = dot(rel, a), dot(rel, o), dot(rel, nn)
        m = clamp(hx_ / CLAW_L, 0.0, 1.0)
        v = math.atan2(hz_, hy_) * 0.15915494
        ragged = 0.6 + math.sin(v * 18.849556) * 0.03
        lines = (1.0 - cut(math.cos((v * 6.0 + m * 1.5) * 3.14159265), -0.93, 0.02)) * (1.0 - cut(m, 0.5, 0.01))
        ink = mix(mix(INK_BRICK, INK_CREAM, cut(m, ragged, 0.01)), INK_BLACK, lines)
        ink = mix(mix(ink, INK_BLACK, cut(m, 0.96, 0.006)), INK_BLACK, 1.0 - cut(m, 0.025, 0.006))
        gape = claw_gape(lift, slam, click)
        hx = hx_ - CLAW_L * 0.55
        hy = hy_ - CLAW_R * 0.45
        dx = math.cos(gape) * hx + math.sin(gape) * hy
        dy = math.cos(gape) * hy - math.sin(gape) * hx
        dm = clamp(dx / 4.32, 0.0, 1.0)
        on_dactyl = (1.0 if dx >= 0.0 else 0.0) * (1.0 - smoothstep(0.6, 0.9, math.sqrt((dx - 5.76 * math.sin(dm * 0.75)) ** 2 + (dy + 5.76 * (1.0 - math.cos(dm * 0.75))) ** 2) - 0.82 * (1.0 - 0.78 * dm)))
        dink = mix(mix(INK_BRICK, INK_CREAM, cut(dm, 0.2, 0.01)), INK_BLACK, cut(dm, 0.93, 0.008))
        ink = mix(ink, dink, on_dactyl)
        arm_up = cut(nb[1], -0.3, 0.06)
        elbow = ik_knee(CLAW_SHOULDER, w, 2.688, 2.52, v3(0.0, 0.514496, 0.857493))
        ring = 1.0 - cut(length(q - elbow), 0.9, 0.04)
        on_hand = 1.0 - smoothstep(-0.3, 0.1, -hx_)
        ink = mix(ink, mix(mix(INK_BRICK, INK_CREAM, arm_up), INK_BLACK, ring), 1.0 - on_hand)
        albedo = ink
        rough, coatw = 0.3, 0.9
        # claw_arc_warp: [t along the arched claw, phi, rad]; the granules read it stretched along the claw.
        span = a * CLAW_L
        tt = clamp(dot(q - w, a) / CLAW_L, 0.0, 1.0)
        loc = q - w - a * (tt * CLAW_L) - v3(0.0, 0.4 * 4.0 * tt * (1.0 - tt), 0.0)
        aw = v3(tt * 6.0, math.atan2(loc[1], loc[0]), length(loc))
        tilt = granules(aw, nb, 0.12, 0.35)
        film_w = 0.06
    elif pid == 13:
        w = cutter_wrist(t, ch[2])
        elbow = ik_knee(CUT_SHOULDER, w, 2.219, 2.13, v3(0.0, 0.447214, -0.894427))
        along = normalize(normalize(w - elbow) + v3(0.0, 0.0, 0.55))
        m = dot(q - w, along) / 2.175
        up_side = nb[1]
        palm = mix(mix(INK_BRICK, INK_CREAM, cut(-up_side, 0.3, 0.08)), INK_BLACK, 1.0 - cut(m, 0.04, 0.01))
        fm = clamp((m - 0.88) / 0.95, 0.0, 1.0)
        finger = mix(mix(INK_BRICK, INK_CREAM, cut(fm, 0.56, 0.02)), INK_BLACK, cut(fm, 0.965, 0.01))
        arm = mix(INK_CREAM, mix(INK_BRICK, INK_BRICK_DARK, 0.3), cut(up_side, -0.25, 0.08))
        albedo = arm if m < 0.0 else (finger if m > 0.88 else palm)
        rough, coatw = 0.35, 0.85
    else:
        dr = isl_eye(EYE_R, q, t, ch[0], 0)
        dl = isl_eye(EYE_L, q, t, ch[0], 1)
        if dr < dl:
            ink, gl = eye_ink(EYE_R, q, t, ch[0], 0)
        else:
            ink, gl = eye_ink(EYE_L, q, t, ch[0], 1)
        albedo = ink
        rough, coatw = mix(0.45, 0.08, gl), mix(0.5, 1.0, gl)
        tilt = granules(q, nb, 0.05, 0.2) * (1.0 - gl)
    # Back to the ground frame for the tilt (the material's normal is the world normal; the body is rigid).
    tilt_g = rot_y(rot_x(tilt, -pose[2]), -pose[3])
    return albedo, rough, coatw, tilt_g, sheen_c, film_w, glow


# ---------------------------------------------------------------- the light stand-in (sun_sky + tonemap_aces)
SUN = np.array([0.55, 0.42, 0.72]) / np.linalg.norm([0.55, 0.42, 0.72])
SUN_COL = np.array([1.0, 0.84, 0.64]) * 3.2


@njit(cache=True, fastmath=True)
def sky(rd):
    up = clamp(rd[1], 0.0, 1.0)
    s = mix(v3(0.96, 0.62, 0.36), v3(0.18, 0.26, 0.52), up ** 0.6)
    glow = max(0.0, dot(rd, SUN)) ** 18.0 * 0.9
    return s + v3(1.0, 0.72, 0.42) * glow


@njit(cache=True, fastmath=True)
def ggx_term(nh, nv, nl, rough):
    a = max(rough * rough, 0.002)
    a2 = a * a
    q = nh * nh * (a2 - 1.0) + 1.0
    vis = 0.5 / max(nl * math.sqrt(nv * nv * (1.0 - a2) + a2) + nv * math.sqrt(nl * nl * (1.0 - a2) + a2), 1e-5)
    return a2 / (3.14159265 * q * q) * vis


@njit(cache=True, fastmath=True)
def airy(ior, thick, mu):
    cos_t = math.sqrt(max(1.0 - (1.0 - mu * mu) / (ior * ior), 0.0))
    f = (ior - 1.0) / (ior + 1.0)
    r0 = f * f
    ph = 12.566371 * ior * thick * cos_t
    out = np.zeros(3)
    lams = (650.0, 532.0, 450.0)
    for i in range(3):
        c = math.cos(ph / lams[i])
        out[i] = 2.0 * r0 * (1.0 - c) / (1.0 + r0 * r0 - 2.0 * r0 * c)
    return out


@njit(cache=True, fastmath=True)
def normal_at(p, t, pose, ch, buf):
    e = 0.004
    dx = scene_sdf(p + v3(e, 0, 0), t, pose, ch, buf)[0] - scene_sdf(p - v3(e, 0, 0), t, pose, ch, buf)[0]
    dy = scene_sdf(p + v3(0, e, 0), t, pose, ch, buf)[0] - scene_sdf(p - v3(0, e, 0), t, pose, ch, buf)[0]
    dz = scene_sdf(p + v3(0, 0, e), t, pose, ch, buf)[0] - scene_sdf(p - v3(0, 0, e), t, pose, ch, buf)[0]
    return normalize(v3(dx, dy, dz))


@njit(cache=True, fastmath=True)
def soft_shadow(p, t, pose, ch, buf):
    res = 1.0
    s = 0.08
    for _ in range(56):
        h = islander_sdf(p + SUN * s, t, pose, ch, buf)
        res = min(res, 10.0 * h / s)
        if res < 0.02:
            return 0.0
        s += clamp(h, 0.05, 1.2)
        if s > 30.0:
            break
    return clamp(res, 0.0, 1.0)


@njit(cache=True, fastmath=True)
def ao(p, n, t, pose, ch, buf):
    occ = 0.0
    w = 1.0
    for i in range(5):
        hd = 0.08 + 0.22 * i
        d = islander_sdf(p + n * hd, t, pose, ch, buf)
        occ += (hd - d) * w
        w *= 0.7
    return clamp(1.0 - 1.1 * occ, 0.0, 1.0)


@njit(cache=True, fastmath=True)
def shade(ro, rd, t, pose, ch):
    buf = np.zeros(16)
    s = 0.0
    hit = -1
    for _ in range(320):
        p = ro + rd * s
        d, which = scene_sdf(p, t, pose, ch, buf)
        if d < 0.0015 * (1.0 + s * 0.15):
            hit = which
            break
        s += d * 0.9
        if s > 140.0:
            break
    if hit < 0:
        return sky(rd)
    p = ro + rd * s
    v = -rd
    if hit == 1:
        # The harness's Sea: indigo ggx + glassy coat reflecting the sky, the crab's shadow on it.
        swell = 0.5 + 0.5 * noise2(p[0] * 0.35, p[2] * 0.5)
        col = mix(v3(0.05, 0.09, 0.19), v3(0.13, 0.2, 0.37), 0.4 + 0.4 * swell)
        n = normalize(v3(0.02 * noise2(p[0] * 1.3, p[2] * 1.7), 1.0, 0.02 * noise2(p[2] * 1.3 + 5.0, p[0] * 1.7)))
        sh = soft_shadow(p + v3(0.0, 0.01, 0.0), t, pose, ch, buf)
        nl = max(dot(n, SUN), 0.0)
        nv = max(dot(n, v), 0.02)
        fr = 0.04 + 0.96 * (1.0 - nv) ** 5
        r = rd - n * 2.0 * dot(rd, n)
        return col * (SUN_COL * nl * sh * 0.318 + sky(v3(0.0, 1.0, 0.0)) * 0.5) * (1.0 - fr) + sky(r) * fr * 0.45 * (0.4 + 0.6 * sh)
    n = normal_at(p, t, pose, ch, buf)
    albedo, rough, coatw, tilt, sheen_c, film_w, glow = islander_mat(p, n, t, pose, ch, buf)
    m = normalize(n + tilt)
    sh = soft_shadow(p + n * 0.02, t, pose, ch, buf)
    occ = ao(p, n, t, pose, ch, buf)
    l = SUN
    col = np.zeros(3)
    nl = dot(m, l)
    nv = max(dot(m, v), 0.02)
    if nl > 0.0 and dot(n, l) > 0.0:
        h = normalize(v + l)
        nh = max(dot(m, h), 0.0)
        f = 0.04 + 0.96 * (1.0 - max(dot(v, h), 0.0)) ** 5
        spec = f * (0.25 * ggx_term(nh, nv, nl, rough) + coatw * ggx_term(nh, nv, nl, 0.12))
        col += (albedo * (0.318309886 * (1.0 - f)) + spec) * nl * SUN_COL * sh
        # Charlie sheen, its peak at grazing.
        col += sheen_c * (1.0 - nv) ** 2 * nl * SUN_COL * sh * 0.8
    # Sky: a hemisphere term with AO, a bounce off the indigo water from below.
    amb = mix(v3(0.10, 0.12, 0.2), sky(v3(0.0, 1.0, 0.0)) * 0.85 + sky(normalize(v3(m[0], 0.3, m[2]))) * 0.15, 0.5 + 0.5 * m[1])
    col += albedo * amb * occ * 0.55
    # Fresnel reflection of the sky carrying the wet coat and the thin film (nacre).
    r = rd - m * 2.0 * dot(rd, m)
    fr = 0.04 + 0.96 * (1.0 - nv) ** 5
    refl = sky(r) * (0.25 + 0.75 * max(r[1], 0.0)) * occ
    col += refl * (fr * coatw * 0.9 + fr * (1.0 - rough) * 0.25)
    col += refl * airy(1.45, 420.0, nv) * film_w * 2.0
    col += glow
    return col


@njit(cache=True, fastmath=True)
def aces(x):
    a, b, c, d, e = 2.51, 0.03, 2.43, 0.59, 0.14
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0)


# Serial over a band of rows: numba's parallel workqueue corrupted the macOS nano malloc zone here
# (nanov2_guard_corruption_detected under NRT_MemInfo_alloc_aligned, bounds-checked clean), so bands run in processes.
@njit(cache=True, fastmath=True)
def render_rows(eye, target, fov, W, H, y0, y1, ss, t, pose, ch, exposure):
    img = np.zeros((y1 - y0, W, 3))
    fw = normalize(target - eye)
    rt = normalize(cross(fw, v3(0.0, 1.0, 0.0)))
    up = cross(rt, fw)
    th = math.tan(fov * 0.5)
    for y in range(y0, y1):
        for x in range(W):
            acc = np.zeros(3)
            for sy in range(ss):
                for sx in range(ss):
                    u = ((x + (sx + 0.5) / ss) / W * 2.0 - 1.0) * th * W / H
                    vv = (1.0 - (y + (sy + 0.5) / ss) / H * 2.0) * th
                    rd = normalize(fw + rt * u + up * vv)
                    c = shade(eye, rd, t, pose, ch) * exposure
                    for k in range(3):
                        acc[k] += aces(c[k])
            for k in range(3):
                img[y - y0, x, k] = (acc[k] / (ss * ss)) ** (1.0 / 2.2)
    return img


def _band(args):
    return args[5], render_rows(*args)


def render(eye, target, fov, W, H, ss, t, pose, ch, exposure, pool, band=6):
    jobs = [(eye, target, fov, W, H, y0, min(y0 + band, H), ss, t, pose, ch, exposure) for y0 in range(0, H, band)]
    img = np.zeros((H, W, 3))
    for y0, rows in pool.map(_band, jobs, chunksize=1):
        img[y0:y0 + rows.shape[0]] = rows
    return img


# The four turnaround panels: (label, eye, target, fov rad, t, pose [pose_y, lean_z, roll, yaw],
# channels [claw_lift, claw_out, small_lift, slam_phase, click_phase]).
PANELS = [
    ('front hero (lowFront)', (30.0, 3.4, 0.6), (1.0, 5.0, 0.4), 0.62, 1.3, (0.0, 0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 0.0, 0.0)),
    ('3/4 hero', (24.0, 9.5, 21.0), (0.5, 4.3, 0.0), 0.64, 2.1, (0.06, 0.0, 0.0, 0.0), (0.35, 0.0, 0.2, 0.0, 0.0)),
    ('back architecture (spiral face)', (-15.0, 15.0, -22.0), (-1.8, 2.6, -1.5), 0.58, 3.7, (0.0, 0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 0.0, 0.0)),
    ('dance: wind-up, claw cocked, click wide', (22.0, 6.5, -19.0), (1.5, 4.8, 0.5), 0.62, 5.2, (0.15, 0.2, 0.05, 0.12), (0.6, 0.3, 1.0, 0.45, 0.55)),
]


def main():
    from PIL import Image, ImageDraw
    out = sys.argv[1] if len(sys.argv) > 1 else 'islander_turnaround.webp'
    W, H = int(os.environ.get('PW', 640)), int(os.environ.get('PH', 480))
    ss = int(os.environ.get('SS', 1))
    only = os.environ.get('PANELS')
    tiles = []
    import time as _t
    from concurrent.futures import ProcessPoolExecutor
    import multiprocessing as mp
    render_rows(np.array(PANELS[0][1], float), np.array(PANELS[0][2], float), 0.5, 4, 2, 0, 1, 1, 0.0, np.zeros(4), np.zeros(5), 1.0)
    pool = ProcessPoolExecutor(max_workers=int(os.environ.get('WORKERS', 6)), mp_context=mp.get_context('spawn'))
    for i, (label, eye, tgt, fov, t, pose, ch) in enumerate(PANELS):
        if only is not None and str(i) not in only:
            tiles.append(np.zeros((H, W, 3)))
            continue
        # Finished panels are cached beside the output (keyed by this script's and the plan's bytes and the panel), so a
        # run stopped by the host's memory guard resumes instead of re-rendering.
        key = hashlib.sha1(open(__file__, 'rb').read() + open(IP.__file__, 'rb').read()
                           + repr((i, PANELS[i], W, H, ss)).encode()).hexdigest()[:16]
        cache = os.path.join(os.path.dirname(os.path.abspath(out)), '.panel_cache', f'p{i}_{key}.npy')
        if os.path.exists(cache):
            tiles.append(np.load(cache))
            print(f'panel {i} {label}: cached', flush=True)
            continue
        t0 = _t.time()
        img = render(np.array(eye, float), np.array(tgt, float), fov, W, H, ss, t, np.array(pose, float), np.array(ch, float), 1.0, pool)
        print(f'panel {i} {label}: {_t.time() - t0:.1f}s', flush=True)
        os.makedirs(os.path.dirname(cache), exist_ok=True)
        np.save(cache, img)
        tiles.append(img)
    top = np.concatenate(tiles[:2], axis=1)
    bot = np.concatenate(tiles[2:], axis=1)
    full = (np.clip(np.concatenate([top, bot], axis=0), 0, 1) * 255).astype(np.uint8)
    im = Image.fromarray(full)
    dr = ImageDraw.Draw(im)
    for i, (label, *_r) in enumerate(PANELS):
        x, y = (i % 2) * W + 10, (i // 2) * H + 8
        dr.text((x, y), label, fill=(250, 240, 220))
    im.save(out, quality=95)
    print('wrote', out)


if __name__ == '__main__':
    main()
