"""CPU twin of scenes/reefback_lineup/fiddler.loft: the same SDF and the same material equations in NumPy.

Run:  uv run --with numpy --with pillow python scenes/reefback_lineup/preview_fiddler.py OUT.webp [--scale 1.0]

Every function below mirrors the .loft function of the same name, line for line, including the map stages
(rot_x / rot_y / rot_z as loft-eval applies them) and the stdlib pieces it calls (solid.loft primitives,
chitin.wet / granules / limb_tilt, chitin_warp, bsdf lobes with the ggx_energy LUT read from
crates/loft-check/src/bsdf/energy.in, noise hash3 / noise2 / vnoise / facet_site, sun_sky with the 12 sky
patches). Host values the GPU runner supplies are the repo defaults: DEFAULT_SUN_COLOR [2.2, 2.0, 1.7], the
harness sky, an ACES fit for `loft_aces`. Two speed devices change no surface: groups far from a ray (by a
bounding sphere) return that sphere's distance, a lower bound, instead of evaluating; and AO / shadows are
SDF marches standing in for GTAO and the 2048 shadow map.
"""
from __future__ import annotations

import math
import pathlib
import sys
import time as _time

import numpy as np

np.seterr(all="ignore")
ROOT = pathlib.Path(__file__).resolve().parents[2]

# ---------------------------------------------------------------- inks and numbers
Black = np.array([0.075, 0.07, 0.09]); Cream = np.array([0.93, 0.88, 0.75])
Brick = np.array([0.34, 0.14, 0.14]); BrickDark = np.array([0.16, 0.09, 0.11])
Accent = np.array([0.78, 0.22, 0.12]); Coral = np.array([0.86, 0.56, 0.46])
Bark = np.array([0.30, 0.20, 0.14]); Stone = np.array([0.70, 0.63, 0.50])
RIDE, FLOOR = 1.35, -1.7
HAND_LEN, HAND_FAT, ARM_A, ARM_B = 8.64, 2.28, 2.688, 2.52
SHOULDER_R = np.array([3.9, -0.1, 2.255]); SHOULDER_L = np.array([3.9, -0.1, -2.255])
WRIST_REST = np.array([5.6, 1.2, 4.955]); COCKED = np.array([2.9, 3.4, 4.2]); LANDED = np.array([6.6, -0.35, 3.85])
TOWARD = np.array([0.8638, 0.0, 0.5039]); UP = np.array([0.0, 1.0, 0.0])
CUT_PALM, CUT_FAT, CUT_A, CUT_B = 2.175, 0.45, 2.219, 2.13
TOWER_FOOT = np.array([-0.9, 1.55, -0.7]); TOWER_H = 6.4
AUD = np.array([30.0, 1.65, 0.0]); CLAW = np.array([5.6, 0.4, 4.2]); SKY = np.array([6.0, 14.0, 3.0])
LIGHT = np.array([-6.0, 7.0, -5.0]); NOTHING = np.array([3.0, 4.0, -16.0])
SEA_R = np.array([20.0, -1.0, 12.0]); SEA_L = np.array([18.0, -1.0, -12.0])
(P_PEBBLE, P_LEG, P_ARM, P_HAND, P_DACTYL, P_CUT_ARM, P_CUT_PALM, P_CUT_FINGER, P_STALK, P_EYE, P_LID, P_TOOTH,
 P_ROCK, P_TOWER, P_GALLERY, P_RAIL, P_GLASS, P_MULLION, P_LAMP, P_GULL) = range(20)


# ---------------------------------------------------------------- scalar / vector helpers
def norm(v):
    v = np.asarray(v, float)
    return v / max(np.linalg.norm(v), 1e-4)


def vlen(a):
    return np.sqrt(np.sum(a * a, axis=-1))


def vnorm(a):
    return a / np.maximum(vlen(a), 1e-30)[..., None]


def dotv(a, b):
    return np.sum(a * b, axis=-1)


def smoothstep(e0, e1, x):
    u = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)


def mix(a, b, t):
    return a + (b - a) * t


def cut(x, at):
    return smoothstep(at - 0.004, at + 0.004, x)


def fract(x):
    return x - np.floor(x)


def stage_x(v, a):
    v = np.asarray(v, float); c, s = np.cos(a), np.sin(a)
    return np.stack([v[..., 0], c * v[..., 1] + s * v[..., 2], c * v[..., 2] - s * v[..., 1]], -1)


def stage_y(v, a):
    v = np.asarray(v, float); c, s = np.cos(a), np.sin(a)
    return np.stack([c * v[..., 0] + s * v[..., 2], v[..., 1], c * v[..., 2] - s * v[..., 0]], -1)


def stage_z(v, a):
    v = np.asarray(v, float); c, s = np.cos(a), np.sin(a)
    return np.stack([c * v[..., 0] + s * v[..., 1], c * v[..., 1] - s * v[..., 0], v[..., 2]], -1)


def alive(t, amp, seed, hz):
    return amp * (0.62 * math.sin(6.2831853 * hz * t + seed * 1.7) + 0.38 * math.sin(10.166 * hz * t + seed * 3.1))


def tremor(t, hz, seed):
    return 0.62 * math.sin(6.2831853 * hz * t + seed * 1.93) + 0.38 * math.sin(10.744 * hz * t + seed * 4.17)


def reach(root, w, span):
    d = w - root; l = np.linalg.norm(d)
    return root + d * (min(l, span) / max(l, 1e-5))


def ik_mid(root, target, a, b, pole):
    d = target - root; l = np.linalg.norm(d)
    dist = min(max(l, abs(a - b) + 0.001), a + b - 0.001)
    dn = d / max(l, 1e-5)
    x = (a * a - b * b + dist * dist) / (2.0 * dist)
    h = math.sqrt(max(a * a - x * x, 0.0))
    side = pole - dn * np.dot(pole, dn)
    return root + dn * x + side * (h / max(np.linalg.norm(side), 1e-5))


def frame_ang(a, o):
    t1 = math.atan2(-a[0], a[1]); t2 = math.atan2(a[2], math.hypot(a[0], a[1]))
    o2 = stage_x(stage_z(o, t1), t2)
    return np.array([t1, t2, math.atan2(-o2[0], o2[2])])


# ---------------------------------------------------------------- stdlib: noise
def hash3(x, y, z):
    x = np.atleast_1d(np.asarray(x)).astype(np.int64).astype(np.uint32)
    y = np.atleast_1d(np.asarray(y)).astype(np.int64).astype(np.uint32)
    z = np.atleast_1d(np.asarray(z)).astype(np.int64).astype(np.uint32)
    h = (x * np.uint32(73856093)) ^ (y * np.uint32(19349663)) ^ (z * np.uint32(83492791))
    h = (h ^ (h >> np.uint32(13))) * np.uint32(1274126177)
    h = h ^ (h >> np.uint32(16))
    return (h & np.uint32(16777215)).astype(np.float64) / 16777216.0


def hash3s(x, y, z):
    return float(hash3(int(x), int(y), int(z))[0])


def noise2(p):
    cell = np.floor(p); q = p - cell
    w = q * q * q * (q * (q * 6.0 - 15.0) + 10.0)
    x = cell[..., 0].astype(np.int64); y = cell[..., 1].astype(np.int64)

    def corner(xx, yy, off):
        ang = 6.283185307 * hash3(xx, yy, 0)
        return np.cos(ang) * off[..., 0] + np.sin(ang) * off[..., 1]

    a = corner(x, y, q); b = corner(x + 1, y, q - [1, 0]); c = corner(x, y + 1, q - [0, 1]); d = corner(x + 1, y + 1, q - [1, 1])
    return 1.41421356237 * mix(mix(a, b, w[..., 0]), mix(c, d, w[..., 0]), w[..., 1])


def vnoise(p):
    i = np.floor(p); f = p - i; u = f * f * (3.0 - 2.0 * f)
    x, y, z = (i[..., k].astype(np.int64) for k in range(3))
    a = mix(mix(hash3(x, y, z), hash3(x + 1, y, z), u[..., 0]), mix(hash3(x, y + 1, z), hash3(x + 1, y + 1, z), u[..., 0]), u[..., 1])
    b = mix(mix(hash3(x, y, z + 1), hash3(x + 1, y, z + 1), u[..., 0]), mix(hash3(x, y + 1, z + 1), hash3(x + 1, y + 1, z + 1), u[..., 0]), u[..., 1])
    return mix(a, b, u[..., 2])


def fbm2(p):
    return 0.667 * vnoise(p) + 0.333 * vnoise(p * 2.03 + np.array([1.7, 9.2, 3.1]))


def facet_site(p):
    cell = np.floor(p); q = p - cell
    first = np.full(p.shape[:-1], 12.0); second = np.full(p.shape[:-1], 12.0); site = cell.copy()
    ci = cell.astype(np.int64)
    for k in range(3):
        for j in range(3):
            for i in range(3):
                x = ci[..., 0] + i - 1; y = ci[..., 1] + j - 1; z = ci[..., 2] + k - 1
                local = np.stack([i - 1 + hash3(x, y, z), j - 1 + hash3(x, y, z + 109), k - 1 + hash3(x, y, z + 227)], -1)
                d = dotv(local - q, local - q)
                closer = d < first
                second = np.where(closer, first, np.minimum(second, d))
                site = np.where(closer[..., None], cell + local, site)
                first = np.where(closer, d, first)
    return np.concatenate([site, (np.sqrt(second) - np.sqrt(first))[..., None]], -1)


# ---------------------------------------------------------------- stdlib: sdf primitives (solid.loft)
def sphere(v, r):
    return vlen(v) - r


def capsule(p, a, b, r):
    pa = p - a; ba = b - a
    h = np.clip(dotv(pa, ba) / max(float(np.dot(ba, ba)), 1e-12), 0.0, 1.0)
    return vlen(pa - ba * h[..., None]) - r


def box_sdf(v, half):
    q = np.abs(v) - half
    return vlen(np.maximum(q, 0.0)) + np.minimum(np.max(q, axis=-1), 0.0)


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def ssub(a, b, k):
    return -smin(-a, b, k)


def round_box(v, half, r):
    return box_sdf(v, np.asarray(half) - r) - r


def round_cone(p, a, b, ra, rb):
    ba = b - a; ln = float(np.linalg.norm(ba)); delta = ra - rb; pa = p - a
    if ln <= abs(delta):
        return vlen(pa) - ra if delta >= 0 else vlen(p - b) - rb
    axis = ba / max(ln, 1e-6)
    y = dotv(pa, axis); rho = vlen(pa - axis * y[..., None])
    s = delta / ln; c = math.sqrt((1 - s) * (1 + s))
    station = np.clip(y - rho * s / max(c, 1e-6), 0, ln)
    return vlen(pa - axis * station[..., None]) - (ra - s * station)


def ellipsoid(v, r):
    r = np.asarray(r, float)
    return (vlen(v / r) - 1.0) * float(np.min(r))


def bone(q, a, u, ln, ra, rb):
    k = stage_x(stage_z(q - a, math.atan2(-u[0], u[1])), math.atan2(u[2], math.hypot(u[0], u[1])))
    return round_cone(k, np.zeros(3), np.array([0.0, ln, 0.0]), ra, rb)


def seg_near(p, a, b):
    ba = b - a
    h = np.clip(dotv(p - a, ba) / max(float(np.dot(ba, ba)), 1e-6), 0.0, 1.0)
    return h, vlen(p - a - ba * h[..., None])


# ---------------------------------------------------------------- the pose: every once-a-frame value
class Pose:
    def __init__(self, t=0.0, pose_y=0.0, lean_z=0.0, roll=0.0, yaw=0.0, claw_lift=0.0, claw_out=0.0, small_lift=0.0, slam=0.0, click=0.0):
        self.t, self.pose_y, self.lean_z, self.roll, self.yaw = t, pose_y, lean_z, roll, yaw
        self.lift, self.out, self.small, self.slam, self.click = claw_lift, claw_out, small_lift, slam, click
        self.o = np.array([0.0, RIDE + pose_y, lean_z])
        self.up = self.body_vec(UP)
        # legs
        self.legs = [self.leg_joints(i) for i in range(8)]
        # great claw
        p = self.crush_p(); s = self.crush_struck()
        drift = np.array([alive(t, 0.25, 41.0, 0.17), alive(t, 0.3, 42.0, 0.21), alive(t, 0.2, 43.0, 0.19)])
        rest = WRIST_REST + np.array([0.0, 1.1, 0.8]) * claw_lift + np.array([0.3, -0.2, 0.7]) * claw_out + drift
        self.cw = reach(SHOULDER_R, mix(mix(rest, COCKED, p), LANDED, s), 0.97 * (ARM_A + ARM_B))
        rest_a = norm(np.array([-0.3, 0.92, 0.15]) + np.array([0.1, 0.35, 0.75]) * claw_lift + np.array([0.0, 0.0, 0.5]) * claw_out)
        back_a = norm(UP * 0.8 - TOWARD * 0.6); hit_a = norm(TOWARD - UP * 0.1)
        self.ca = norm(mix(mix(rest_a, back_a, p), hit_a, s))
        back_n = norm(UP * 0.6 + TOWARD * 0.8)
        nraw = mix(mix(np.array([0.7, 0.0, 0.7]), back_n, p), UP, s)
        self.co = norm(np.cross(nraw, self.ca))
        self.cang = frame_ang(self.ca, self.co)
        flight = math.sin(self.crush_q() * math.pi) * 0.16 * p
        squash = 0.1 * smoothstep(0.6, 0.66, slam) * (1.0 - smoothstep(0.66, 0.82, slam))
        self.lk = float((1.0 + flight) * (1.0 - squash)); self.wk = 1.0 / math.sqrt(self.lk)
        own = mix(0.12 + 0.45 * claw_lift, 1.05, p) * (1.0 - p * smoothstep(0.55, 0.95, self.crush_q()))
        clicked = 1.1 * smoothstep(0.0, 0.55, click) * (1.0 - smoothstep(0.8, 0.95, click))
        self.gape = float(mix(own, clicked, smoothstep(0.0, 0.08, click) * (1.0 - smoothstep(0.97, 1.0, click))))
        self.celbow = ik_mid(SHOULDER_R, self.cw, ARM_A, ARM_B, np.array([0.0, 0.6, 1.0]))
        # cutter
        quiet = 1.0 - 0.8 * p
        cdrift = np.array([alive(t, 0.45, 21.0, 0.19), alive(t, 0.4, 22.0, 0.27), alive(t, 0.25, 23.0, 0.21)]) * quiet
        self.kw = reach(SHOULDER_L, np.array([5.75, 0.4, -2.705]) + cdrift + np.array([0.4, 2.2, -0.6]) * small_lift, 0.97 * (CUT_A + CUT_B))
        self.ke = ik_mid(SHOULDER_L, self.kw, CUT_A, CUT_B, norm(np.array([0.0, 0.5, -1.0])))
        self.ka = norm(norm(self.kw - self.ke) + np.array([0.0, 0.0, 0.55]))
        self.kang = frame_ang(self.ka, norm(np.cross(UP, self.ka)))
        self.kgape = 0.3 + max(alive(t, 1.0, 24.0, 0.3), 0.0) * 0.35 * quiet
        # face
        self.stalks = [self.stalk_pts(e) for e in range(2)]
        self.jaw = min(max(0.1 + 0.1 * max(math.sin(2.7 * t), 0.0), 0.0), 1.2)
        # lighthouse
        r = alive(t, 0.015, 51.0, 0.3) + 0.14 * math.sin((slam - 0.62) * 24.0) * smoothstep(0.62, 0.68, slam) * (1.0 - smoothstep(0.7, 1.0, slam))
        self.tdir = norm(np.array([-0.26 + r, 1.0, -0.2 + 0.4 * r]))
        self.gal = TOWER_FOOT + self.tdir * (0.9 * TOWER_H)
        self.top = TOWER_FOOT + self.tdir * TOWER_H
        sc = smoothstep(0.62, 0.75, slam) * (1.0 - smoothstep(0.85, 1.0, slam))
        self.gulls = []
        for g in range(3):
            turn = t * (0.42 if g % 2 == 0 else -0.33) + g * 1.3
            rho = 2.2 + 0.55 * g + sc * (2.5 + 0.4 * g)
            b = self.top + np.array([math.cos(turn) * rho, 0.9 + 0.45 * g + math.sin(0.7 * t + g) * 0.35 + sc * 1.2, math.sin(turn) * rho])
            tip = 0.18 + 0.26 * math.sin(t * (6.5 + 0.7 * g) + g * 2.1)
            self.gulls.append((b, np.array([math.cos(turn), 0.0, math.sin(turn)]), np.array([0.0, tip, 0.0])))

    def body_vec(self, v):
        return stage_y(stage_x(np.asarray(v, float), self.roll), self.yaw)

    def body_pt(self, v):
        return self.o + self.body_vec(v)

    def body_local(self, p):
        return stage_x(stage_y(p - self.o, -self.yaw), -self.roll)

    def crush_p(self):
        return float(smoothstep(0.0, 0.4, self.slam) * (1.0 - smoothstep(0.85, 1.0, self.slam)))

    def crush_q(self):
        return float(smoothstep(0.45, 0.65, self.slam))

    def crush_struck(self):
        return self.crush_q() * self.crush_p()

    def leg_joints(self, i):
        s = -1.0 if i < 4 else 1.0; k = i % 4
        root = self.body_pt([[3.2, 2.0, 0.8, -0.4][k], -0.1, s * 3.485])
        goal = np.array([[6.8, 4.0, 0.8, -2.6][k], FLOOR, s * [8.2, 9.6, 9.9, 9.0][k]]) + self.up * 1.6
        knee = ik_mid(root, goal, 4.0, 3.8, self.body_vec([0.0, 1.0, 0.4 * s]))
        ankle = knee + norm(goal - knee) * 3.8
        return [root, knee, ankle, ankle - self.up * 1.6]

    def haunt(self, e, k):
        j = math.floor(hash3s(int(k), int([3.0, 8.0][e]), 17) * 6.0)
        r = [AUD, CLAW, SEA_R, AUD, SEA_L, SKY]; l = [AUD, SEA_L, NOTHING, SEA_R, AUD, LIGHT]
        return (r if e == 0 else l)[min(j, 5)]

    def eye_clock(self, e):
        tt = self.t - [0.0, 0.09][e]; ev = [0.6, 0.8][e]
        k = math.floor(tt / ev)
        return k, tt - k * ev

    def eye_target(self, e):
        k, since = self.eye_clock(e)
        s = min(max(since / 0.08, 0.0), 1.0)
        arrive = s * s * (3.0 - 2.0 * s) + 0.18 * math.sin(math.pi * min(max(since / 0.24, 0.0), 1.0))
        return mix(self.haunt(e, k - 1.0), self.haunt(e, k), arrive)

    def eye_blink(self, e):
        k, since = self.eye_clock(e)
        return (1.0 if hash3s(int(k), int([3.0, 8.0][e]) + 3, 23) < 0.4 else 0.0) * (1.0 - float(smoothstep(0.05, 0.14, since)))

    def stalk_pts(self, e):
        t, slam = self.t, self.slam
        fe = float(e); root = [np.array([4.35, 0.9, 0.95]), np.array([4.3, 0.9, -0.95])][e]
        ln = [4.0, 3.6][e]; seed = [3.0, 8.0][e]
        toward = norm(self.eye_target(e) - root)
        shake = 0.4 * mix(0.3, 1.0, min(max(1.6 * tremor(t, 0.7, seed), 0.0), 1.0))
        hz = [9.3, 11.1][e]
        tr = [tremor(t, hz, k + 10.0 * fe) * 0.12 * shake for k in range(4)]
        hb = math.floor(2.0 * t + 0.5); kick = math.exp(-5.0 * fract(2.0 * t + 0.5))
        ja = (hash3s(hb, e, 5) - 0.5) * 0.5 * kick; jb = (hash3s(hb, e, 6) - 0.5) * 0.5 * kick
        whip = [0.5, 0.65][e] * math.sin((slam - 0.65) * 20.0) * smoothstep(0.65, 0.7, slam) * (1.0 - smoothstep(0.7, 0.95, slam))
        a0 = 0.1 * [1.0, -1.0][e] + alive(t, 0.04, 31.0 + 10.0 * fe, 0.31)
        b0 = 0.06 + alive(t, 0.04, 32.0 + 10.0 * fe, 0.31)
        a1 = a0 + tr[0] + ja; b1 = b0 + tr[1] + jb - 0.5 * whip
        a2 = a1 + 0.45 * toward[2] + tr[2]; b2 = b1 + 0.12 + 0.45 * toward[0] + tr[3] + whip
        hd = lambda a, b: np.array([math.sin(b), math.cos(a) * math.cos(b), math.sin(a) * math.cos(b)])
        p1 = root + hd(a0, b0) * (0.4 * ln); p2 = p1 + hd(a1, b1) * (0.35 * ln); p3 = p2 + hd(a2, b2) * (0.25 * ln)
        return [root, p1, p2, float(p3[0]) * 0 + p3]

    def eye_front(self, e, c):
        look = norm(self.eye_target(e) - c)
        facing = norm(norm(AUD - c) - UP * 0.17)
        return norm(mix(facing, look, 0.2))

    def lid_upper(self, e):
        return mix(max(0.1 * 1.5707963, 0.06), 1.6507963, self.eye_blink(e))

    def lid_lower(self, e):
        return mix(0.06, 1.6507963, self.eye_blink(e))

    def hand_local(self, bp):
        a = self.cang
        return stage_y(stage_x(stage_z(bp - self.cw, a[0]), a[1]), a[2])

    def cutter_local(self, bp):
        a = self.kang
        return stage_y(stage_x(stage_z(bp - self.kw, a[0]), a[1]), a[2])

    def tower_local(self, bp):
        u = self.tdir
        return stage_x(stage_z(bp - TOWER_FOOT, math.atan2(-u[0], u[1])), math.atan2(u[2], math.hypot(u[0], u[1])))


# ---------------------------------------------------------------- part distances (fiddler.loft order)
GIRTH = [(0, 0.55), (0.12, 0.85), (0.3, 1.0), (0.45, 0.95), (0.56, 0.7), (0.66, 0.42), (0.85, 0.28), (1, 0.1)]
SIDE = [(0, 0), (0.5, 0), (0.62, -0.4), (0.85, -0.42), (1, -0.2)]


def hand_girth(m):
    return np.interp(m, *zip(*GIRTH))


def hand_side(m):
    return np.interp(m, *zip(*SIDE))


def hand_m(k):
    return min(0.03 + 0.073 * k, 0.985)


def cutter_girth(m):
    return CUT_FAT * (0.55 + 0.3 * math.sin(math.pi * m))


LEG_R = [0.34, 0.21, 0.124, 0.03]
DAC = [np.array([0.0, 0.0, 0.0]), np.array([0.0, 1.42877, -0.17953]), np.array([0.0, 2.76871, -0.70696]), np.array([0.0, 3.93649, -1.54949])]
DAC_R = [0.82, 0.62, 0.40, 0.18]
FIN_D = [np.array([0.0, 0.0, 0.0]), np.array([0.0, 1.01441, -0.20563]), np.array([0.0, 1.8686, -0.79004])]
FIN_F = [v * np.array([1.0, 1.0, -1.0]) for v in FIN_D]


def legs_d(P, q):
    d = np.full(q.shape[:-1], 1000.0)
    down = -P.up
    for (r, k, a, _toe) in P.legs:
        d = np.minimum(d, bone(q, r, norm(k - r), 4.0, 0.34, 0.21))
        d = np.minimum(d, bone(q, k, norm(a - k), 3.8, 0.21, 0.124))
        d = np.minimum(d, bone(q, a, down, 1.6, 0.124, 0.03))
    return d


def pebble_d(P, bq):
    rear = ellipsoid(bq - [0.16, 0.12, 0.0], [1.76, 1.52, 3.62])
    mid = ellipsoid(bq - [1.72, 0.2, 0.0], [2.2, 1.62, 3.85])
    front = ellipsoid(bq - [3.28, 0.12, 0.0], [1.72, 1.66, 4.02])
    return np.maximum(smin(smin(rear, mid, 0.6), front, 0.6), sphere(bq - [1.7, 0.15, 0.0], 4.45))


def arm_d(P, bq):
    w, e = P.cw, P.celbow
    return np.minimum(bone(bq, SHOULDER_R, norm(e - SHOULDER_R), ARM_A, 0.912, 0.77), bone(bq, e, norm(w - e), ARM_B, 0.77, 0.638))


def hand_d(P, bq):
    hp = P.hand_local(bq)
    d = np.full(bq.shape[:-1], 1000.0)
    for k in range(14):
        m = hand_m(k); g = float(hand_girth(m)) * HAND_FAT * P.wk
        c = np.array([0.0, m * HAND_LEN * P.lk, float(hand_side(m)) * HAND_FAT * P.wk])
        d = smin(d, ellipsoid(hp - c, [0.5 * g, min(0.75, 0.3 + 0.9 * g) * P.lk, g]), 0.35)
    return np.maximum(d, capsule(hp, np.zeros(3), np.array([0.0, HAND_LEN * P.lk, 0.0]), 2.7))


def dactyl_local(P, bq):
    return stage_x(P.hand_local(bq) - np.array([0.0, 0.55 * HAND_LEN * P.lk, 0.45 * HAND_FAT * P.wk]), P.gape)


def dactyl_d(P, bq):
    dp = dactyl_local(P, bq)
    return np.minimum(round_cone(dp, DAC[0], DAC[1], 0.82, 0.62), np.minimum(round_cone(dp, DAC[1], DAC[2], 0.62, 0.40), round_cone(dp, DAC[2], DAC[3], 0.40, 0.18)))


def cutter_arm_d(P, bq):
    w, e = P.kw, P.ke
    return np.minimum(bone(bq, SHOULDER_L, norm(e - SHOULDER_L), CUT_A, 0.189, 0.166), bone(bq, e, norm(w - e), CUT_B, 0.166, 0.144))


def cutter_palm_d(P, bq):
    cp = P.cutter_local(bq)
    a = ellipsoid(cp - [0.0, 0.42, 0.0], [0.62 * cutter_girth(0.19), 0.7, cutter_girth(0.19)])
    b = ellipsoid(cp - [0.0, 1.09, 0.0], [0.62 * cutter_girth(0.5), 0.7, cutter_girth(0.5)])
    e = ellipsoid(cp - [0.0, 1.76, 0.0], [0.62 * cutter_girth(0.81), 0.7, cutter_girth(0.81)])
    return smin(smin(a, b, 0.2), e, 0.2)


def finger_locals(P, bq):
    cl = P.cutter_local(bq)
    return stage_x(cl - [0.0, 1.914, 0.0832], P.kgape), stage_x(cl - [0.0, 1.914, -0.0832], -0.35 * P.kgape)


def cutter_fingers_d(P, bq):
    dp, fp = finger_locals(P, bq)
    dac = np.minimum(round_cone(dp, FIN_D[0], FIN_D[1], 0.198, 0.115), round_cone(dp, FIN_D[1], FIN_D[2], 0.115, 0.032))
    fix = np.minimum(round_cone(fp, FIN_F[0], FIN_F[1], 0.198, 0.115), round_cone(fp, FIN_F[1], FIN_F[2], 0.115, 0.032))
    return np.minimum(dac, fix)


def stalks_d(P, bq):
    d = np.full(bq.shape[:-1], 1000.0)
    for e in range(2):
        p0, p1, p2, p3 = P.stalks[e]; ln = [4.0, 3.6][e]; g0 = [0.2, 0.19][e]; g1 = [0.13, 0.12][e]
        d = np.minimum(d, bone(bq, p0, norm(p1 - p0), 0.4 * ln, g0, mix(g0, g1, 0.4)))
        d = np.minimum(d, bone(bq, p1, norm(p2 - p1), 0.35 * ln, mix(g0, g1, 0.4), mix(g0, g1, 0.75)))
        d = np.minimum(d, bone(bq, p2, norm(p3 - p2), 0.25 * ln, mix(g0, g1, 0.75), g1))
    return d


def eyes_d(P, bq):
    return np.minimum(sphere(bq - P.stalks[0][3], 0.72), sphere(bq - P.stalks[1][3], 0.66))


def lune(q, c, f, up0, frm, hi, rad):
    r = q - c
    nh = up0 * (-frm * math.sin(hi)) + f * math.cos(hi)
    nl = up0 * (frm * math.sin(0.4)) + f * math.cos(0.4)
    wedge = np.maximum(dotv(r, nh), -dotv(r, nl))
    return np.maximum(np.abs(vlen(r) - rad) - 0.03, wedge)


def eye_axes(P, e):
    c = P.stalks[e][3]; f = P.eye_front(e, c); side0 = norm(np.cross(f, UP)); up0 = np.cross(side0, f)
    return c, f, side0, up0


def lids_d(P, bq):
    d = np.full(bq.shape[:-1], 1000.0)
    for e in range(2):
        c, f, _s, up0 = eye_axes(P, e); rad = [0.72, 0.66][e]
        d = np.minimum(d, np.minimum(lune(bq, c, f, up0, 1.0, P.lid_upper(e), 1.12 * rad), lune(bq, c, f, up0, -1.0, P.lid_lower(e), 1.07 * rad)))
    return d


def teeth_d(P, bq):
    d = np.full(bq.shape[:-1], 1000.0)
    for i in range(2):
        z = -0.1 + (0.23 if i == 0 else -0.23)
        hinge = np.array([4.74, 0.8, z]); tip = np.array([4.99 + 0.28 * P.jaw, 0.18 - 0.22 * P.jaw, z])
        u = norm(tip - hinge)
        k = stage_z(bq - (hinge + tip) * 0.5, math.atan2(-u[0], u[1]))
        d = np.minimum(d, round_box(k, [0.1, 0.5 * np.linalg.norm(tip - hinge), 0.21], 0.08))
    return d


def rock_d(P, bq):
    a = ellipsoid(bq - [-1.85, 1.193, -0.457], [0.8, 0.69, 1.64])
    b = ellipsoid(bq - [-0.85, 1.25, -0.4], [1.2, 0.8, 1.9])
    c = ellipsoid(bq - [0.15, 1.307, -0.343], [0.8, 0.69, 1.64])
    return smin(smin(a, b, 0.5), c, 0.5)


def tower_d(P, bq):
    k = P.tower_local(bq)
    return np.maximum(round_cone(k, np.zeros(3), np.array([0.0, TOWER_H, 0.0]), 1.05, 0.72), k[..., 1] - TOWER_H)


BITE = np.array([0.42, 7.45, 0.25])


def glass_d(P, bq):
    k = P.tower_local(bq); y = k[..., 1]
    wall = np.maximum(np.abs(round_cone(k, np.array([0.0, 6.4, 0.0]), np.array([0.0, 7.4, 0.0]), 0.56, 0.5)) - 0.03, np.maximum(6.42 - y, y - 7.4))
    return ssub(wall, sphere(k - BITE, 0.5), 0.05)


def mullions_d(P, bq):
    k = P.tower_local(bq)
    d = np.full(bq.shape[:-1], 1000.0)
    for j in range(6):
        a = j * 1.0471976 + 0.26
        d = np.minimum(d, capsule(k, np.array([0.53 * math.cos(a), 6.4, 0.53 * math.sin(a)]), np.array([0.5 * math.cos(a), 7.42, 0.5 * math.sin(a)]), 0.05))
    return ssub(d, sphere(k - BITE, 0.5), 0.05)


def lamp_d(P, bq):
    k = P.tower_local(bq)
    return np.minimum(sphere(k - [0.0, 6.78, 0.0], 0.22), capsule(k, np.array([0.0, 6.4, 0.0]), np.array([0.0, 6.62, 0.0]), 0.08))


def gallery_d(P, bq):
    c = P.gal; d = np.full(bq.shape[:-1], 1000.0)
    for j in range(18):
        a = j * 0.34906585; a2 = a + 0.34906585
        d = np.minimum(d, capsule(bq, c + [1.04 * math.cos(a), 0.0, 1.04 * math.sin(a)], c + [1.04 * math.cos(a2), 0.0, 1.04 * math.sin(a2)], 0.14))
    return d


def rails_d(P, bq):
    c = P.gal; d = np.full(bq.shape[:-1], 1000.0)
    for j in range(18):
        a = j * 0.34906585; a2 = a + 0.34906585
        d = np.minimum(d, capsule(bq, c + [1.02 * math.cos(a), 0.08, 1.02 * math.sin(a)], c + [1.0 * math.cos(a), 0.55, 1.0 * math.sin(a)], 0.035))
        d = np.minimum(d, capsule(bq, c + [1.0 * math.cos(a), 0.55, 1.0 * math.sin(a)], c + [1.0 * math.cos(a2), 0.55, 1.0 * math.sin(a2)], 0.04))
    return d


def gulls_d(P, bq):
    d = np.full(bq.shape[:-1], 1000.0)
    for (b, radial, up) in P.gulls:
        wl = np.minimum(capsule(bq, b - radial * 0.55 + up, b - radial * 0.2, 0.045), capsule(bq, b - radial * 0.2, b, 0.085))
        wr = np.minimum(capsule(bq, b, b + radial * 0.2, 0.085), capsule(bq, b + radial * 0.2, b + radial * 0.55 + up, 0.045))
        d = np.minimum(d, np.minimum(wl, wr))
    return d


# (id, fn, crab-space?, bounding sphere centre fn, radius) — the bound only short-cuts far points.
def groups(P):
    hand_c = P.cw + P.ca * (0.5 * HAND_LEN * P.lk)
    leg_pts = np.array([j for leg in P.legs for j in leg]); leg_c = leg_pts.mean(0); leg_r = np.max(np.linalg.norm(leg_pts - leg_c, axis=1)) + 0.5
    st = np.array([p for s in P.stalks for p in s]); st_c = st.mean(0); st_r = np.max(np.linalg.norm(st - st_c, axis=1)) + 1.0
    lant = TOWER_FOOT + P.tdir * 6.9
    gpts = np.array([g[0] for g in P.gulls]); g_c = gpts.mean(0); g_r = np.max(np.linalg.norm(gpts - g_c, axis=1)) + 0.9
    return [
        (P_LEG, legs_d, True, leg_c, leg_r),
        (P_PEBBLE, pebble_d, False, np.array([1.7, 0.15, 0.0]), 4.6),
        (P_ARM, arm_d, False, (SHOULDER_R + P.cw) / 2, 4.0),
        (P_HAND, hand_d, False, hand_c, 0.5 * HAND_LEN * P.lk + 2.9),
        (P_DACTYL, dactyl_d, False, hand_c, 0.5 * HAND_LEN * P.lk + 2.9),
        (P_CUT_ARM, cutter_arm_d, False, (SHOULDER_L + P.kw) / 2, 3.2),
        (P_CUT_PALM, cutter_palm_d, False, P.kw + P.ka * 1.1, 1.8),
        (P_CUT_FINGER, cutter_fingers_d, False, P.kw + P.ka * 2.6, 2.4),
        (P_STALK, stalks_d, False, st_c, st_r),
        (P_EYE, eyes_d, False, st_c, st_r),
        (P_LID, lids_d, False, st_c, st_r),
        (P_TOOTH, teeth_d, False, np.array([4.9, 0.5, -0.1]), 1.2),
        (P_ROCK, rock_d, False, np.array([-0.85, 1.25, -0.4]), 3.2),
        (P_TOWER, tower_d, False, TOWER_FOOT + P.tdir * 3.2, 4.4),
        (P_GALLERY, gallery_d, False, P.gal, 1.4),
        (P_RAIL, rails_d, False, P.gal + [0, 0.3, 0], 1.5),
        (P_GLASS, glass_d, False, lant, 1.0),
        (P_MULLION, mullions_d, False, lant, 1.0),
        (P_LAMP, lamp_d, False, lant, 1.0),
        (P_GULL, gulls_d, False, g_c, g_r),
    ]


def scene_d(P, p, want_id=False, G=None):
    """fiddler_sdf (and fiddler_part when want_id)."""
    G = G or groups(P)
    bq = P.body_local(p)
    best = np.full(p.shape[:-1], 1e9); ids = np.zeros(p.shape[:-1], np.int32)
    for (pid, fn, crab, c, r) in G:
        q = p if crab else bq
        bound = vlen(q - c) - r
        near = bound < np.minimum(best, 2.0) + 0.05
        d = np.maximum(bound, 0.0) + np.where(bound > 0, 0.05, 0.0)  # far: a lower bound, never a surface
        d = bound.copy()
        if near.any():
            d[near] = fn(P, q[near])
        better = d < best
        ids = np.where(better, pid, ids); best = np.where(better, d, best)
    return (best, ids) if want_id else best


# ---------------------------------------------------------------- stdlib: chitin / warp / bsdf
def granules(q, n, pitch, amp):
    g = facet_site(q / pitch); d = q / pitch - g[..., :3]
    t = d - n * dotv(d, n)[..., None]
    return t * (amp * 2.0 * (1.0 - smoothstep(0.30, 0.42, vlen(d))))[..., None]


def carapace_dome_warp(q, axes):
    ax, ay, az = (max(a, 0.01) for a in axes)
    nx, ny, nz = q[..., 0] / ax, q[..., 1] / ay, q[..., 2] / az
    r = np.sqrt(nx * nx + ny * ny + nz * nz + 0.0001)
    flank = 1.0 + 0.34 * smoothstep(0.65, -0.35, ny / r)
    return np.stack([(nx / np.maximum(0.35, r)) * flank * ax, q[..., 1], (nz / np.maximum(0.35, r)) * flank * az], -1)


def claw_arc_t(q, root, tip):
    span = tip - root; ln = max(np.linalg.norm(span), 0.01); fwd = span / ln
    return np.clip(dotv(q - root, fwd) / ln, 0.0, 1.0)


def limb_tilt(q, axis, n, grain):
    dr = vnorm(axis + 1e-7)
    radial = vnorm(n - dr * dotv(n, dr)[..., None] + 1e-5)
    across = vnorm(np.cross(dr, np.array([0.0, 1.0, 0.0])) + 1e-5)
    phi = np.arctan2(dotv(radial, np.cross(dr, across)), dotv(radial, across))
    facet = (np.floor(phi / 1.2566 + 0.5) * 1.2566 - phi) * 0.8
    return granules(q, n, grain[0], 0.18 * grain[1]) + np.cross(dr, radial) * facet[..., None]


_E = None


def ggx_energy(rough, mu):
    global _E
    if _E is None:
        txt = (ROOT / "crates/loft-check/src/bsdf/energy.in").read_text().replace("[", "").replace("]", "")
        _E = np.array([int(x) for x in txt.replace("\n", " ").split(",") if x.strip()], float).reshape(33, 34) / 65535.0
    r = np.clip(rough, 0.0, 1.0) * 32; v = np.sqrt(np.clip(mu, 0.0, 1.0)) * 32
    i = np.minimum(r.astype(int), 31); j = np.minimum(v.astype(int), 31); a = r - i; b = v - j
    dirn = lambda row: (1 - b) * _E[row, j] + b * _E[row, j + 1]
    return (1 - a) * dirn(i) + a * dirn(i + 1), (1 - a) * _E[i, 33] + a * _E[i + 1, 33]


def ggx_dv(nh, nv, nl, rough):
    a = np.maximum(rough * rough, 0.002); a2 = a * a
    q = (1.0 - nh * nh) + nh * nh * a2
    gv = nl * np.sqrt(a2 + (1.0 - a2) * nv * nv); gl = nv * np.sqrt(a2 + (1.0 - a2) * nl * nl)
    return a2 / (6.283185307 * q * q * np.maximum(gv + gl, 1e-8))


def fresnel(f0, mu):
    return f0 + (1.0 - f0) * ((1.0 - np.clip(mu, 0.0, 1.0)) ** 5)[..., None]


def ggx_reflect(nh, nv, nl, rough, f_half, favg, eo):
    ei = ggx_energy(rough, nl)[0]
    ea = eo[1]; lost = 1.0 - ea
    tint = favg * favg * ea[..., None] / np.maximum(1.0 - favg * lost[..., None], 1e-6)
    ms = tint * ((1.0 - eo[0]) * (1.0 - ei) * 0.318309886 / np.maximum(lost, 1e-6))[..., None]
    return (f_half * ggx_dv(nh, nv, nl, rough)[..., None] + ms) * nl[..., None]


LUM = np.array([0.2126, 0.7152, 0.0722])


def lobe_ggx(alb, rough, metal, n, v, l):
    rough = np.broadcast_to(np.asarray(rough, float), n.shape[:-1])
    nl = np.maximum(dotv(n, l), 0.0); nv = np.maximum(dotv(n, v), 0.0)
    f0 = mix(np.full_like(alb, 0.04), alb, metal); fv = fresnel(f0, nv); eo = ggx_energy(rough, nv)
    h = vnorm(v + l); f = fresnel(f0, dotv(v, h))
    spec = ggx_reflect(np.clip(dotv(n, h), 0, 1), nv, nl, rough, f, (1.0 + 20.0 * f0) / 21.0, eo)
    spec = np.where(((nl > 0) & (nv > 0))[..., None], spec, 0.0)
    diff = alb * (1.0 - metal) * (1.0 - fv) * (0.318309886 * nl)[..., None]
    return diff + spec, 1.0 - eo[0] * dotv(fv, LUM)


def lobe_coat(weight, rough, n, v, l):
    rough = np.broadcast_to(np.asarray(rough, float), n.shape[:-1])
    nv = np.maximum(dotv(n, v), 0.0); eo = ggx_energy(rough, nv); fv = fresnel(np.full(n.shape, 0.04), nv)[..., 0]
    nl = dotv(n, l); h = vnorm(v + l); f = fresnel(np.full(n.shape, 0.04), dotv(v, h))
    spec = ggx_reflect(np.clip(dotv(n, h), 0, 1), nv, np.maximum(nl, 0), rough, f, np.full(n.shape, 1.8 / 21.0), eo)
    spec = np.where(((nl > 0) & (nv > 0))[..., None], spec, 0.0)
    return weight[..., None] * spec, 1.0 - weight * eo[0] * fv


def airy(ior, th, mu):
    cos_t = np.sqrt(np.maximum(1.0 - (1.0 - mu * mu) / (ior * ior), 0.0)); f = (ior - 1) / (ior + 1); r0 = f * f
    ph = 12.566371 * ior * th * cos_t
    c = np.stack([np.cos(ph / 650.0), np.cos(ph / 532.0), np.cos(ph / 450.0)], -1)
    return 2.0 * r0 * (1.0 - c) / ((1.0 + r0 * r0) - 2.0 * r0 * c)


def lobe_film(weight, ior, th, n, v, l):
    nv = np.maximum(dotv(n, v), 0.0); rough = np.full(nv.shape, 0.3); eo = ggx_energy(rough, nv); fv = airy(ior, th, nv)
    favg = (5 * airy(ior, th, np.full(nv.shape, 0.335711)) + 8 * airy(ior, th, np.full(nv.shape, 0.707107)) + 5 * airy(ior, th, np.full(nv.shape, 0.941965))) / 18.0
    nl = dotv(n, l); h = vnorm(v + l); f = airy(ior, th, np.clip(dotv(v, h), 0, 1))
    spec = ggx_reflect(np.clip(dotv(n, h), 0, 1), nv, np.maximum(nl, 0), rough, f, favg, eo)
    spec = np.where(((nl > 0) & (nv > 0))[..., None], spec, 0.0)
    return weight * spec, 1.0 - weight * eo[0] * dotv(fv, LUM)


def lobe_sss(color, radius, n, v, l):
    w = min(max(radius * 4.0, 0.0), 1.0); lit = np.minimum(dotv(l, l), 1.0)
    wrap = np.maximum(dotv(n, l) + w, 0.0) / ((1 + w) ** 2)
    return color * (0.31830988 * wrap * lit * w)[..., None], np.ones(n.shape[:-1])


def lobe_emit(color, n, v, l):
    return color * (1.0 - np.minimum(dotv(l, l), 1.0))[..., None], np.ones(n.shape[:-1])


def lobe_lambert(alb, n, v, l):
    return alb * (np.maximum(dotv(n, l), 0.0) * 0.318309886)[..., None], np.ones(n.shape[:-1])


def lobe_sheen(color, rough, n, v, l):
    nl = np.clip(dotv(n, l), 0, 1); nv = np.clip(dotv(n, v), 0, 1)
    nh = np.clip(dotv(n, vnorm(v + l)), 0, 1); inv_r = 1.0 / min(max(rough, 0.02), 1.0)
    d = (2.0 + inv_r) * np.maximum(1.0 - nh * nh, 0.0) ** (0.5 * inv_r) * 0.159154943
    vis = 0.25 / np.maximum(nl + nv - nl * nv, 1e-6)
    val = color * (d * vis * nl)[..., None]
    return np.where(((nl > 0) & (nv > 0))[..., None], val, 0.0), np.ones(n.shape[:-1])


def ggx_term(nh, nv, nl, rough):
    a = max(rough * rough, 0.002) if np.isscalar(rough) else np.maximum(rough * rough, 0.002); a2 = a * a
    q = nh * nh * (a2 - 1.0) + 1.0
    vis = 0.5 / np.maximum(nl * np.sqrt(nv * nv * (1.0 - a2) + a2) + nv * np.sqrt(nl * nl * (1.0 - a2) + a2), 1e-5)
    return a2 / (3.14159265 * q * q) * vis


def lobe_wet(alb, rough, coat_w, tilt, n, v, l):
    m = vnorm(n + tilt); nl = dotv(m, l); ok = (nl > 0) & (dotv(n, l) > 0)
    nv = np.maximum(dotv(m, v), 0.02); h = vnorm(v + l); nh = np.maximum(dotv(m, h), 0.0)
    f = 0.04 + 0.96 * (1.0 - np.maximum(dotv(v, h), 0.0)) ** 5
    spec = f * (0.25 * ggx_term(nh, nv, np.maximum(nl, 0), rough) + coat_w * ggx_term(nh, nv, np.maximum(nl, 0), 0.12))
    val = (alb * (0.318309886 * (1.0 - f))[..., None] + spec[..., None]) * np.maximum(nl, 0)[..., None]
    return np.where(ok[..., None], val, 0.0), np.ones(n.shape[:-1])


# A material is a bottom-to-top list of (lobe, args); eval_bsdf stacks c = c * T + value.
def eval_bsdf(stack, n, v, l):
    c = np.zeros(n.shape)
    for fn, args in stack:
        val, tr = fn(*args, n, v, l)
        c = c * np.asarray(tr)[..., None] + val
    return c


# ---------------------------------------------------------------- materials (fiddler.loft mat_*)
def bc(x, k):
    return np.broadcast_to(np.asarray(x, float), (k,))


def skin(alb, rough, coat_w, tilt, sss_col, sss_r, film_w, sheen_col, glow):
    """fiddler.loft `skin`: wet + sss + film + sheen + emit_lobe, the one stack every part shades through."""
    k = len(alb)
    tilt = np.zeros((k, 3)) if tilt is None else tilt
    return [(lobe_wet, (alb, rough, coat_w, tilt)), (lobe_sss, (np.asarray(sss_col, float), sss_r)), (lobe_film, (film_w, 1.45, 420.0)),
            (lobe_sheen, (np.asarray(sheen_col, float), 0.4)), (lobe_emit, (np.asarray(glow, float),))]


Z = np.zeros(3)


def mat_pebble(P, bp, n):
    r = bp - [1.72, 0.15, 0.0]; ny = r[..., 1] / 1.6; nz = r[..., 2] / 3.85
    s = ny / np.sqrt(ny * ny + nz * nz + 0.0004)
    dome = mix(BrickDark, Brick, (1.0 - cut(np.abs(s - 0.32), 0.022))[..., None])
    lined = mix(dome, Brick, (1.0 - cut(np.abs(s - 0.12), 0.018))[..., None])
    rim = 1.0 - cut(np.abs(s + 0.1), 0.03)
    alb = mix(mix(Cream, lined, cut(s, -0.1)[..., None]), Black, rim[..., None])
    return skin(alb, 0.34, 0.9, granules(carapace_dome_warp(r, [3.3, 1.6, 3.85]), n, 0.09, 0.14), Z, 0.0, 0.0, Z, Z)


def mat_leg(P, p, n):
    k = len(p); best = np.full(k, 1e9); M = np.zeros(k); S = np.zeros(k); A = np.zeros((k, 3)); AX = np.zeros((k, 3))
    starts, spans = [0.0, 4.0, 7.8], [4.0, 3.8, 1.6]
    for i in range(8):
        side = -1.0 if i < 4 else 1.0
        for j in range(3):
            a, b = P.legs[i][j], P.legs[i][j + 1]
            h, dist = seg_near(p, a, b); dd = dist - mix(LEG_R[j], LEG_R[j + 1], h)
            better = dd < best
            u = norm(b - a)
            radial = vnorm(p - a - (b - a) * h[..., None] + [0.0, 1e-5, 0.0])
            upn = norm(P.up - u * np.dot(P.up, u) + np.array([0.0, 0.0, 0.001 * side]))
            best = np.where(better, dd, best); M = np.where(better, (starts[j] + spans[j] * h) / 9.4, M)
            S = np.where(better, dotv(radial, upn), S); A = np.where(better[..., None], a, A); AX = np.where(better[..., None], b - a, AX)
    near = np.minimum(np.abs(M - 0.4255), np.abs(M - 0.8298))
    shell = mix(Cream, Brick, cut(S, -0.3)[..., None])
    alb = mix(mix(mix(shell, Cream, (1 - cut(near, 0.03))[..., None]), Black, (1 - cut(near, 0.012))[..., None]), Black, cut(M, 0.9)[..., None])
    return skin(alb, 0.28, 0.65, limb_tilt(p - A, AX, n, (0.05, 0.5)), Z, 0.0, 0.0, Z, Z)


def two_seg(bp, a0, a1, a2, r=None):
    h0, d0 = seg_near(bp, a0, a1); h1, d1 = seg_near(bp, a1, a2)
    if r is not None:
        upper = d0 - mix(r[0], r[1], h0) < d1 - mix(r[1], r[2], h1)
    else:
        upper = d0 < d1
    return upper, h0, h1


def section_s(bp, a, b, hh):
    u = (b - a) / np.maximum(vlen(b - a), 1e-9)[..., None]
    radial = vnorm(bp - a - (b - a) * hh[..., None] + [0.0, 1e-5, 0.0])
    upn = vnorm(UP - u * dotv(np.broadcast_to(UP, u.shape), u)[..., None] + [0.0, 0.0, 0.001])
    return dotv(radial, upn)


def mat_arm(P, bp, n):
    w, e = P.cw, P.celbow
    upper, h0, h1 = two_seg(bp, SHOULDER_R, e, w, (0.912, 0.77, 0.638))
    m = np.where(upper, 0.516 * h0, 0.516 + 0.484 * h1)
    a = np.where(upper[..., None], SHOULDER_R, e); b = np.where(upper[..., None], e, w); hh = np.where(upper, h0, h1)
    s = section_s(bp, a, b, hh)
    alb = mix(mix(Brick, Cream, cut(s, -0.3)[..., None]), Black, (1 - cut(np.abs(m - 0.516), 0.02))[..., None])
    return skin(alb, 0.3, 0.7, limb_tilt(bp - a, b - a, n, (0.08, 0.5)), Z, 0.0, 0.0, Z, Z)


def mat_hand(P, bp, n):
    hl = P.hand_local(bp)
    m = claw_arc_t(hl, np.zeros(3), np.array([0.0, HAND_LEN * P.lk, -0.2 * HAND_FAT * P.wk]))
    v = fract(np.arctan2(hl[..., 0] * 2.0, hl[..., 2] - hand_side(m) * HAND_FAT * P.wk) / 6.2831853 + 1.0)
    ragged = 0.6 + 0.03 * np.sin(v * 18.849556)
    lines = (1.0 - cut(np.cos((6.0 * v + 1.5 * m) * math.pi), -0.93)) * (1.0 - cut(m, 0.5))
    body = mix(mix(Accent, Cream, cut(m, ragged)[..., None]), Black, lines[..., None])
    alb = mix(mix(body, Black, cut(m, 0.96)[..., None]), Black, (1 - cut(m, 0.025))[..., None])
    return skin(alb, 0.22, 0.85, granules(hl, n, 0.07, 0.2), Z, 0.0, 0.0, Z, Z)


def polyline_m(p, pts):
    best = np.full(p.shape[:-1], 1e9); m = np.zeros(p.shape[:-1]); nseg = len(pts) - 1
    for j in range(nseg):
        h, d = seg_near(p, pts[j], pts[j + 1]); better = d < best
        best = np.where(better, d, best); m = np.where(better, (j + h) / nseg, m)
    return m, best


def mat_dactyl(P, bp, n):
    dl = dactyl_local(P, bp)
    m, _ = polyline_m(dl, DAC)
    alb = mix(mix(Accent, Cream, cut(m, 0.2)[..., None]), Black, cut(m, 0.93)[..., None])
    return skin(alb, 0.2, 0.85, granules(dl, n, 0.07, 0.2), Z, 0.0, 0.0, Z, Z)


def mat_cut_arm(P, bp, n):
    w, e = P.kw, P.ke
    upper, h0, h1 = two_seg(bp, SHOULDER_L, e, w)
    m = np.where(upper, 0.51 * h0, 0.51 + 0.49 * h1)
    a = np.where(upper[..., None], SHOULDER_L, e); b = np.where(upper[..., None], e, w)
    s = section_s(bp, a, b, np.where(upper, h0, h1))
    alb = mix(mix(Cream, Brick, cut(s, -0.25)[..., None]), Black, (1 - cut(np.abs(m - 0.51), 0.022))[..., None])
    return skin(alb, 0.3, 0.7, limb_tilt(bp - a, b - a, n, (0.05, 0.5)), Z, 0.0, 0.0, Z, Z)


def mat_cut_palm(P, bp, n):
    cl = P.cutter_local(bp); m = np.clip(cl[..., 1] / CUT_PALM, 0, 1)
    s = cl[..., 0] / np.maximum(np.hypot(cl[..., 0], cl[..., 2]), 1e-4)
    alb = mix(mix(Brick, Cream, cut(-s, 0.3)[..., None]), Black, (1 - cut(m, 0.04))[..., None])
    return skin(alb, 0.3, 0.7, granules(cl, n, 0.05, 0.2), Z, 0.0, 0.0, Z, Z)


def mat_cut_finger(P, bp, n):
    fd, ff = finger_locals(P, bp)
    ma, da = polyline_m(fd, FIN_D); mb, db = polyline_m(ff, FIN_F)
    m = np.where(da < db, ma, mb)
    alb = mix(mix(Brick, Cream, cut(m, 0.56)[..., None]), Black, cut(m, 0.965)[..., None])
    return skin(alb, 0.25, 0.75, granules(P.cutter_local(bp), n, 0.05, 0.2), Z, 0.0, 0.0, Z, Z)


def mat_stalk(P, bp, n):
    best = np.full(bp.shape[:-1], 1e9); m = np.zeros(bp.shape[:-1])
    for e in range(2):
        pts = P.stalks[e]
        for j, (lo, span) in enumerate([(0.0, 0.4), (0.4, 0.35), (0.75, 0.25)]):
            h, d = seg_near(bp, pts[j], pts[j + 1]); better = d < best
            best = np.where(better, d, best); m = np.where(better, lo + span * h, m)
    alb = mix(mix(Accent, Black, (1 - cut(np.abs(fract(m * 7.0) - 0.5), 0.08))[..., None]), BrickDark, (1 - cut(m, 0.07))[..., None])
    return skin(alb, 0.3, 0.7, granules(bp, n, 0.04, 0.15), Z, 0.0, 0.0, Z, Z)


def eye_of(P, bp):
    return np.where(vlen(bp - P.stalks[0][3]) < vlen(bp - P.stalks[1][3]), 0, 1)


def mat_eye(P, bp, n):
    alb = np.zeros(bp.shape)
    which = eye_of(P, bp)
    for e in range(2):
        sel = which == e
        if not sel.any():
            continue
        c, f, side0, up0 = eye_axes(P, e)
        look = norm(P.eye_target(e) - c); gx = np.dot(look, side0) * 0.32; gy = np.dot(look, up0) * 0.32
        d = vnorm(bp[sel] - c); z = d @ f; x = d @ side0; y = d @ up0
        r = np.sqrt(np.maximum(1 - z * z, 0)); front = cut(z, 0.0); pr = 0.42
        pupil = cut(pr - np.hypot(x - gx, y - gy), 0.0) * front
        glint = cut(pr * 0.34 - np.hypot(x - (gx - pr * 0.35), y - (gy + pr * 0.45)), 0.0) * front
        rim = cut(r, 0.94) * front
        alb[sel] = mix(mix(mix(Cream, Black, pupil[..., None]), np.ones(3), glint[..., None]), Black, rim[..., None])
    k = len(bp)
    return skin(alb, 0.16, 1.0, None, Cream * 0.5, 0.12, 0.0, Z, Z)


def mat_lid(P, bp, n):
    alb = np.zeros(bp.shape); which = eye_of(P, bp)
    for e in range(2):
        sel = which == e
        if not sel.any():
            continue
        c, f, side0, up0 = eye_axes(P, e)
        r = bp[sel] - c; upper = r @ up0 >= 0; frm = np.where(upper, 1.0, -1.0)
        phi = np.arctan2(r @ f, frm * (r @ up0))
        edge = np.where(upper, P.lid_upper(e), P.lid_lower(e)) - phi
        alb[sel] = mix(mix(Cream, Accent, 0.22), Black, (1 - cut(edge, 0.2))[..., None])
    return skin(alb, 0.35, 0.6, np.zeros(bp.shape), Z, 0.0, 0.0, Z, Z)


def mat_tooth(P, bp, n):
    k = len(bp)
    return skin(np.broadcast_to(Cream, bp.shape), 0.32, 0.5, None, Cream * 0.4, 0.1, 0.0, Z, Z)


def mat_rock(P, bp, n):
    m = np.clip((bp[..., 0] + 2.6) / 3.5, 0, 1)
    spine = mix(np.array([-2.6, 1.15, -0.5]), np.array([0.9, 1.35, -0.3]), m[..., None]); r = bp - spine
    v = np.arctan2(r[..., 1] / 0.42, r[..., 2]) / 6.2831853
    alb = mix(Bark, Stone, (1 - cut(np.abs(np.sin(v * 21.0 + m * 5.0)), 0.12))[..., None])
    alb = alb * (0.85 + 0.15 * noise2(np.stack([bp[..., 0] * 3.1, bp[..., 2] * 3.1], -1)))[..., None]
    k = len(bp)
    return skin(alb, 0.78, 0.35, None, Z, 0.0, 0.0, Z, Z)


def mortar(m, v, courses, rnd):
    course = 1.0 - cut(np.abs(fract(m * courses) - 0.5), 0.06)
    joint = (1.0 - cut(np.abs(fract(v * rnd + np.floor(m * courses) * 0.5) - 0.5), 0.06)) * 0.7
    return np.maximum(course, joint)


def mat_tower(P, bp, n):
    tl = P.tower_local(bp); m = np.clip(tl[..., 1] / TOWER_H, 0, 1)
    v = fract(np.arctan2(tl[..., 2], tl[..., 0]) / 6.2831853 + 1.0)
    brick = mix(Coral, Accent, (mortar(m, v, 16.0, 10.0) * 0.75)[..., None])
    band = cut(m, 0.74) * (1 - cut(m, 0.8))
    win = (1 - cut(np.abs(v - 0.3), 0.025)) * cut(np.abs(fract(m * 4.0) - 0.5), 0.38)
    alb = mix(mix(brick, Cream, band[..., None]), Black, (win * (1 - cut(m, 0.86)))[..., None])
    soot = 1.0 - 0.25 * smoothstep(0.7, 1.0, m) * (0.5 + 0.5 * noise2(np.stack([v * 9.0, m * 7.0], -1)))
    return skin(alb * soot[..., None], 0.82, 0.0, None, Z, 0.0, 0.0, Z, Z)


def mat_gallery(P, bp, n):
    k = len(bp)
    return skin(np.broadcast_to(Cream, bp.shape), 0.45, 0.3, None, Z, 0.0, 0.0, Z, Z)


def mat_iron(P, bp, n):
    return skin(np.broadcast_to(np.array([0.12, 0.11, 0.12]), bp.shape), 0.4, 0.25, None, Z, 0.0, 0.0, Z, Z)


def mat_glass(P, bp, n):
    return skin(np.broadcast_to(np.array([0.49, 0.39, 0.21]), bp.shape), 0.06, 0.6, None, Z, 0.0, 0.4, Z, [0.54, 0.33, 0.12])


def mat_lamp(P, bp, n):
    return skin(np.broadcast_to(Cream, bp.shape), 0.9, 0.0, None, Z, 0.0, 0.0, Z, [4.0, 2.6, 1.2])


def mat_gull(P, bp, n):
    best = np.full(bp.shape[:-1], 1e9); w = np.zeros(bp.shape[:-1])
    for (b, radial, _up) in P.gulls:
        dd = vlen(bp - b); better = dd < best
        best = np.where(better, dd, best); w = np.where(better, dotv(bp - b, radial) / 0.55, w)
    return skin(mix(Cream, Black, cut(np.abs(w), 0.72)[..., None]), 0.6, 0.0, None, Z, 0.0, 0.0, Cream * 0.5, Z)


MATS = {P_PEBBLE: mat_pebble, P_LEG: None, P_ARM: mat_arm, P_HAND: mat_hand, P_DACTYL: mat_dactyl, P_CUT_ARM: mat_cut_arm,
        P_CUT_PALM: mat_cut_palm, P_CUT_FINGER: mat_cut_finger, P_STALK: mat_stalk, P_EYE: mat_eye, P_LID: mat_lid,
        P_TOOTH: mat_tooth, P_ROCK: mat_rock, P_TOWER: mat_tower, P_GALLERY: mat_gallery, P_RAIL: mat_iron, P_GLASS: mat_glass,
        P_MULLION: mat_iron, P_LAMP: mat_lamp, P_GULL: mat_gull}


def material(P, pid, p, n):
    if pid == P_LEG:
        return mat_leg(P, p, n)
    return MATS[pid](P, P.body_local(p), n)


# ---------------------------------------------------------------- the harness scene: sandbar, sky, light
SUN_COLOR = np.array([2.2, 2.0, 1.7])  # stdlib/lighting/emitters.loft DEFAULT_SUN_COLOR
ZENITH = np.array([0.16, 0.29, 0.55]); HORIZON = np.array([0.48, 0.55, 0.64])  # stdlib/sky DEFAULT_*
SUN = norm(np.array([0.42, 0.62, 0.66]))
PATCHES = np.array([[0.3996526, 0.9166667, 0.0], [-0.4877236, 0.75, 0.4467949], [0.0710099, 0.5833334, -0.8091229],
                    [0.5531074, 0.4166667, 0.7214298], [-0.9534448, 0.25, -0.1686506], [0.8408204, 0.0833333, -0.5348614],
                    [-0.2587003, -0.0833334, 0.9623563], [-0.4462720, -0.25, -0.8592679], [0.8538991, -0.4166666, 0.3118419],
                    [-0.7507836, -0.5833334, 0.3099131], [0.2803475, -0.75, -0.5990870], [0.1196097, -0.9166666, 0.3813342]])


def sky_dome(d):
    up = np.clip(d[..., 1], -1, 1)
    sky = mix(HORIZON, ZENITH, np.sqrt(np.maximum(up, 0))[..., None])
    ground = mix(np.array([0.24, 0.21, 0.16]), np.array([0.12, 0.10, 0.08]), np.sqrt(np.maximum(-up, 0))[..., None])
    return np.where((up >= 0)[..., None], sky, ground)


def reef_sky(rd):
    up = np.clip(rd[..., 1], 0, 1)
    sky = mix(np.array([0.86, 0.62, 0.42]), np.array([0.20, 0.30, 0.55]), np.sqrt(up)[..., None])
    return sky + np.array([1.0, 0.8, 0.5]) * (np.maximum(0, rd @ SUN) ** 12 * 0.6)[..., None]


def sand_d(p):
    return box_sdf(p - [0.0, -1.74, 0.0], np.array([40.0, 0.04, 40.0]))


def sand_mat(p, n):
    rip = fbm2(np.stack([p[..., 0] * 0.9, np.zeros(len(p)), p[..., 2] * 1.6], -1)); puddle = smoothstep(0.45, 0.7, rip)
    alb = mix(np.array([0.40, 0.31, 0.21]), np.array([0.30, 0.24, 0.17]), puddle[..., None])
    return [(lobe_ggx, (alb, mix(0.7, 0.12, puddle), 0.0)), (lobe_coat, (0.8 * puddle, np.full(len(p), 0.06)))]


def world_d(P, p, G):
    return np.minimum(scene_d(P, p, G=G), sand_d(p))


def march(P, G, ro, rd, tmax=90.0, steps=220):
    t = np.full(len(rd), 0.05); hit = np.zeros(len(rd), bool); alive_ = np.ones(len(rd), bool)
    for _ in range(steps):
        idx = np.nonzero(alive_)[0]
        if len(idx) == 0:
            break
        p = ro + rd[idx] * t[idx, None]
        d = world_d(P, p, G)
        eps = 0.0012 * t[idx]
        h = d < eps; hit[idx[h]] = True; alive_[idx[h]] = False
        t[idx] += np.maximum(d, 0.0) * 0.95
        gone = t[idx] > tmax; alive_[idx[gone]] = False
    return t, hit


def normal(P, G, p):
    e = 0.004; out = np.zeros(p.shape)
    for k in range(3):
        dv = np.zeros(3); dv[k] = e
        out[:, k] = world_d(P, p + dv, G) - world_d(P, p - dv, G)
    return vnorm(out)


def soft_shadow(P, G, p, n):
    t = np.full(len(p), 0.08); res = np.ones(len(p)); ro = p + n * 0.02
    for _ in range(64):
        d = world_d(P, ro + SUN * t[:, None], G)
        res = np.minimum(res, np.clip(10.0 * d / t, 0, 1))
        t += np.clip(d, 0.04, 1.2)
        if (t > 30).all():
            break
    return np.clip(res, 0, 1)


def ao(P, G, p, n):
    occ = np.zeros(len(p))
    for i, h in enumerate([0.15, 0.4, 0.8, 1.4, 2.2]):
        d = world_d(P, p + n * h, G)
        occ += (h - np.minimum(d, h)) / h * (0.6 ** i)
    return np.clip(1.0 - 0.45 * occ, 0.15, 1.0)


def aces(x):
    return np.clip((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0, 1)


def srgb(x):
    return np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(np.maximum(x, 1e-9), 1 / 2.4) - 0.055)


def render(P, eye, at, fov_deg, w, h):
    G = groups(P)
    eye = np.asarray(eye, float); fwd = norm(np.asarray(at) - eye); right = norm(np.cross(fwd, UP)); up = np.cross(right, fwd)
    th = math.tan(math.radians(fov_deg) / 2)
    ys, xs = np.mgrid[0:h, 0:w]
    u = ((xs + 0.5) / w * 2 - 1) * th * w / h; v = (1 - (ys + 0.5) / h * 2) * th
    rd = vnorm(fwd + right * u.reshape(-1, 1) + up * v.reshape(-1, 1))
    t, hit = march(P, G, eye, rd)
    col = reef_sky(rd)
    idx = np.nonzero(hit)[0]
    p = eye + rd[idx] * t[idx, None]
    n = normal(P, G, p)
    vv = -rd[idx]
    sh = soft_shadow(P, G, p, n); oc = ao(P, G, p, n)
    _, ids = scene_d(P, p, want_id=True, G=G)
    crab = scene_d(P, p, G=G) <= sand_d(p)
    shaded = np.zeros((len(idx), 3))
    for pid in [-1] + list(range(20)):
        sel = (~crab) if pid == -1 else (crab & (ids == pid))
        if not sel.any():
            continue
        ps, ns, vs = p[sel], n[sel], vv[sel]
        stack = sand_mat(ps, ns) if pid == -1 else material(P, pid, ps, ns)
        c = eval_bsdf(stack, ns, vs, np.zeros_like(ns))                       # emission (l = 0)
        c += eval_bsdf(stack, ns, vs, np.broadcast_to(SUN, ns.shape)) * SUN_COLOR * sh[sel][:, None]
        for L in PATCHES:
            c += eval_bsdf(stack, ns, vs, np.broadcast_to(L, ns.shape)) * sky_dome(L[None])[0] * (0.85 * 1.0471976 * oc[sel])[:, None]
        shaded[sel] = c
    col[idx] = shaded
    img = srgb(aces(col)).reshape(h, w, 3)
    return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)


# ---------------------------------------------------------------- the four panels
PANELS = [
    ("front hero (rest, t=1.3)", dict(t=1.3), [34.0, 5.5, 3.0], [2.5, 4.6, 0.6], 36),
    ("3/4 hero (display wave, click open)", dict(t=2.05, claw_lift=1.0, click=0.5), [25.0, 9.0, 27.0], [2.0, 4.8, 1.0], 38),
    ("back: lighthouse, rock, gulls", dict(t=3.1), [-24.0, 15.0, -18.0], [-0.6, 5.0, -0.2], 38),
    ("Claw Crush cocked + cutter up", dict(t=4.4, slam=0.42, small_lift=0.7, pose_y=-0.25, roll=0.05, lean_z=0.3, yaw=0.12), [30.0, 7.0, -14.0], [2.5, 4.5, 1.0], 38),
]


def main():
    # `OUT --panel i` renders one panel alone (run the four in parallel); `OUT --compose a b c d` tiles them.
    from PIL import Image, ImageDraw
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path("fiddler_turnaround.webp")
    if "--compose" in sys.argv:
        tiles = [Image.open(x).convert("RGB") for x in sys.argv[sys.argv.index("--compose") + 1:][:4]]
        W, H = tiles[0].size
        sheet = Image.new("RGB", (2 * W, 2 * H))
        for i, im in enumerate(tiles):
            sheet.paste(im, ((i % 2) * W, (i // 2) * H))
        sheet.save(out, "WEBP", quality=95)
        print("wrote", out)
        return
    scale = float(sys.argv[sys.argv.index("--scale") + 1]) if "--scale" in sys.argv else 1.0
    only = int(sys.argv[sys.argv.index("--panel") + 1]) if "--panel" in sys.argv else None
    W, H = int(640 * scale), int(480 * scale)
    sheet = Image.new("RGB", (2 * W, 2 * H))
    for i, (label, pose, eye, at, fov) in enumerate(PANELS):
        if only is not None and i != only:
            continue
        t0 = _time.time()
        img = Image.fromarray(render(Pose(**pose), eye, at, fov, W, H))
        ImageDraw.Draw(img).text((8, 6), label, fill=(255, 255, 255))
        if only is not None:
            img.save(out)  # lossless .png tile for --compose
        sheet.paste(img, ((i % 2) * W, (i // 2) * H))
        print(f"panel {i} {label}: {_time.time() - t0:.1f}s", flush=True)
    if only is None:
        sheet.save(out, "WEBP", quality=95)
    print("wrote", out)


if __name__ == "__main__":
    main()
