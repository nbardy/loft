#!/usr/bin/env python3
"""1-to-1 port of the Reefback Titan's `islander` variant (Center Hermit Islander) to parametric SurfGrids.

Every strand and surface below is the TS source's, line for line, in the crab's own coordinates (x forward, y up,
z to its right; the body frame rides `ride` above the still water), then placed in the world by one rigid pose:

  examples/bosses/reefback_titan.ts      islander = { claws: fiddler, face: dandy, back: spiral, legs: hermit },
                                         numbers { carapace.rise: 2.2 }
  examples/bosses/titan/numbers.ts       `S` (every number), overridden by fiddler.numbers and hermit.numbers
  examples/bosses/titan/carapace/base.ts the hull strand
  examples/bosses/titan/legs/{hermit,base}.ts  three banded pairs (`banded(rig, 3)`), 3-segment IK
  examples/bosses/titan/claws/fiddler.ts the great claw (arm, hand, spiralTube dactyl) + base.ts `cutterOf` pincer
  examples/bosses/titan/face/{dandy,base}.ts   eyes on stalks, two lids each, mouth plates, gullet, moustache
  examples/bosses/titan/back/spiral_shell.ts   Raup coil `shellMap` / `shellTwin` / `planOf` / `bandAt` / `coilAt`
  examples/bosses/titan/back/spiral.ts   shell paint, barnacle runs, groves, plinth, collar ring + crust, light
  examples/bosses/titan/back/lighthouse.ts  `lightOn` (tower, gallery, broken lantern) and `mortar`
  examples/bosses/lib/growth.ts          barnacles / cluster / run (the copies' rounded cones)
  753f5fc6:src/geom/{spiral,limb}.ts     spiralTube's `spiralLine`, `chain` (two-bone IK, polyline)

What is NOT the TS (named so nobody mistakes it for the source):
- `alive(...)` noise drifts and the rig's attack clocks are not ported; the pose arguments stand in for them
  (`claw_raise` = the banner's `wave`, `claw_open` = the dance's click toward DACTYL_WIDE, `slam` = Claw Crush's
  posture p and progress q, `lean` = the stance lean, pitching the body -0.12 rad per unit as `pitchOf`).
- The crush lunge law lives in rig.ts (not ported): the wrist is moved from rest to cocked (back `crushCoil`, up
  `crushRise`) to landed (`crushLead` short of the disc, at the lunge's height 0.7 over the water) by straight mixes.
- The shell frame is the body frame (the TS reads it `temper.lag` = 0.25 s late; at rest they coincide).
- `cut` (a one-pixel screen-derivative edge in TS) is a fixed-width smoothstep here (CUT_W in the paint's own units).

Usage:
    uv run --with numpy --with pillow python3 scenes/reefback_1to1/islander_grids.py --out OUT_DIR
    uv run --with numpy --with pillow python3 scenes/reefback_1to1/islander_grids.py --write-loft scenes/reefback_1to1/islander.loft
"""

from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "reefback_lineup"))
import wb_raster as wb  # noqa: E402
from wb_raster import INK, TAU, SurfGrid  # noqa: E402

# ---------------------------------------------------------------------------------------------------------------
# The numbers: numbers.ts `S`, with the islander's picks' overrides (fiddler.numbers, hermit.numbers, variant).
# ---------------------------------------------------------------------------------------------------------------
RIDE, FLOOR = 1.35, -1.7
CARAPACE = dict(frm=-1.6, to=5.0, width=4.1, height=1.25, rise=2.2)  # rise 2.2: reefback_titan.ts islander
LEG_ROOTS = [3.6, 2.8, 2.0, -0.4]  # legs/hermit.ts
LEG_FEET = [(7.2, 7.4), (4.6, 9.4), (1.8, 10.0), (-2.6, 9.0)]  # legs/hermit.ts
LEG_LENGTHS = (4.0, 3.8, 1.6)
PERIOD = 3.2
CRUSHER, CUTTER, CLAW_PALM, CLAW_FAT, ARM_LENGTHS = 2.4, 0.75, 2.9, 0.6, (2.5, 2.4)  # fiddler.numbers
CRUSH_CENTRE, CRUSH_COIL, CRUSH_RISE = (9.6, 5.6), 3.0, 0.4  # crushRise 0.4: fiddler.numbers
SPIRAL = dict(
    whorls=3.0, growth=3.0, hand="sinistral", radial=2.7, axial=4.6, spire=0.7, tilt=0.08, rake=3.22, mouthAt=0.75,
    seat=dict(inn=2.9, up=2.1, side=0.3, lip=0.8), band=dict(count=6, cream=0.3, at=0.0, proud=0.0),
    coil=dict(cream=0.45, boss=0.45), lip=dict(flare=0.12, thick=0.15, throat=0.22),
    light=dict(collar=1.1, height=1.6, girth=(0.55, 0.42), size=0.4, gulls=0, lean=0.12, rise=0.0),
    groves=[(0.1, 4, 1.2), (0.19, 3, 0.9)],
)

# Paint edge half-width (`cut`), in the painted quantity's own units: about one pixel of the 1280-wide frames here.
CUT_W = 0.006


# ---------------------------------------------------------------------------------------------------------------
# Small exact helpers (ink.ts `cut`, growth.ts `chance`, noise.ts `hash3`, curve.ts `keys` monotone, Rodrigues)
# ---------------------------------------------------------------------------------------------------------------
def ss(e0, e1, x):
    """WGSL smoothstep, reversed edges allowed (legs' `smoothstep(0.05, 0, nearKnot)`)."""
    t = np.clip((np.asarray(x, dtype=np.float64) - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cut(x, at, w=CUT_W):
    return ss(at - w, at + w, x)


def mixc(a, b, t):
    """mix for colours/vectors: a, b of shape (3,) or (N, 3); t of shape (N,) or scalar."""
    t = np.asarray(t, dtype=np.float64)
    if t.ndim:
        t = t[..., None]
    return np.asarray(a, dtype=np.float64) * (1.0 - t) + np.asarray(b, dtype=np.float64) * t


def fract(x):
    return x - np.floor(x)


def chance(seed: float) -> float:
    x = math.sin(seed * 127.1 + 311.7) * 43758.5453
    return x - math.floor(x)


def _pcg(v: int) -> int:
    s = (v * 747796405 + 2891336453) & 0xFFFFFFFF
    w = (((s >> ((s >> 28) + 4)) ^ s) * 277803737) & 0xFFFFFFFF
    return ((w >> 22) ^ w) & 0xFFFFFFFF


def hash3(p) -> float:
    """753f5fc6:src/lib/noise.ts `hash3`: pcg of the integer cell, top 24 bits in [0, 1)."""
    lat = [int(math.floor(c)) & 0xFFFFFFFF for c in p]
    h = _pcg((lat[0] + _pcg((lat[1] + _pcg(lat[2])) & 0xFFFFFFFF)) & 0xFFFFFFFF)
    return (h >> 8) / 16777216.0


def unit(a):
    a = np.asarray(a, dtype=np.float64)
    return a / max(float(np.linalg.norm(a)), 1e-12)


def unit_rows(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def rotate_about(v, axis, ang):
    v, k = np.asarray(v, dtype=np.float64), unit(axis)
    c, s = math.cos(ang), math.sin(ang)
    return v * c + np.cross(k, v) * s + k * np.dot(k, v) * (1.0 - c)


def keys(points):
    """curve.ts `keys` with the default `smooth` interp: monotone cubic Hermite (harmonic-mean tangents)."""
    xs = np.array([p[0] for p in points], dtype=np.float64)
    ys = np.array([p[1] for p in points], dtype=np.float64)
    n = len(xs)
    sec = np.diff(ys) / np.diff(xs)
    tan = np.zeros(n)
    tan[0], tan[-1] = sec[0], sec[-1]
    for i in range(1, n - 1):
        a, b = sec[i - 1], sec[i]
        tan[i] = 0.0 if a * b <= 0 else 2 * a * b / (a + b)

    def f(u):
        u = np.clip(np.asarray(u, dtype=np.float64), xs[0], xs[-1])
        k = np.clip(np.searchsorted(xs, u, side="right") - 1, 0, n - 2)
        h = xs[k + 1] - xs[k]
        t = (u - xs[k]) / h
        t2, t3 = t * t, t * t * t
        return (2 * t3 - 3 * t2 + 1) * ys[k] + (t3 - 2 * t2 + t) * tan[k] * h + (-2 * t3 + 3 * t2) * ys[k + 1] + (t3 - t2) * tan[k + 1] * h
    return f


def through(m, pts):
    return wb.through(m, pts).astype(np.float64)


# ---------------------------------------------------------------------------------------------------------------
# The pose: the body frame (rig.ts `body`) and the ground frame (where the feet and the audience are).
# ---------------------------------------------------------------------------------------------------------------
class Pose:
    def __init__(self, origin_xz=(0.0, 0.0), yaw=0.0, lift=0.0, lean=0.0):
        cy, sy = math.cos(yaw), math.sin(yaw)
        self.G = np.array([[cy, 0.0, sy], [0.0, 1.0, 0.0], [-sy, 0.0, cy]])  # ground axes (columns x, y, z)
        p = -0.12 * lean  # rig.ts pitchOf(lean) = -0.12 lean, about the body's z
        cp, sp = math.cos(p), math.sin(p)
        Rz = np.array([[cp, -sp, 0.0], [sp, cp, 0.0], [0.0, 0.0, 1.0]])
        self.R = self.G @ Rz
        self.g = np.array([origin_xz[0], 0.0, origin_xz[1]])
        self.o = self.g + np.array([0.0, RIDE + lift, 0.0])
        self.lift = lift
        self.x, self.y, self.z = self.R[:, 0], self.R[:, 1], self.R[:, 2]

    def local(self, p):
        """Crab coordinates -> world (rig.ts `local`). p: (..., 3)."""
        return self.o + np.asarray(p, dtype=np.float64) @ self.R.T

    def vec(self, v):
        return np.asarray(v, dtype=np.float64) @ self.R.T

    def ground(self, p):
        return self.g + np.asarray(p, dtype=np.float64) @ self.G.T


def strand(spine, girth, paint, along, around, up=(0.0, 1.0, 0.0), aspect=None, squareness=2.0,
           tips=(("round", 0.05), ("round", 0.05)), outline=0.05):
    """`strand({...})`: spine(m) -> world (Nu, 3) (already placed); TS default tips are round 0.05 / point 0.12."""
    return wb.build_strand(spine, girth, paint, along=along, around=around, aspect_fn=aspect, squareness=squareness,
                           tips=tips, up=tuple(np.asarray(up, dtype=np.float64)), outline=outline)


def spiral_line(length, curl, taper, girth, out, toward, twist=0.0):
    """753f5fc6:src/geom/spiral.ts `spiralLine` in its local frame: (spine(m) local, girth(m), up local)."""
    o = unit(out)
    w = unit(np.asarray(toward, dtype=np.float64) - o * np.dot(o, toward))
    sd = np.cross(o, w)
    k = math.log(taper) / max(curl, 1e-4)
    flat = abs(k) < 1e-4
    kk = 1e-4 if flat else k
    q = math.sqrt(1 + kk * kk)
    rho0 = length / max(curl, 1e-4) if flat else length * kk / (q * (taper - 1))

    def spine(m):
        m = np.asarray(m, dtype=np.float64)
        g = 1 + m * (taper - 1)
        theta = m * curl if flat else np.log(g) / kk
        re, im = g * np.cos(theta) - 1, g * np.sin(theta)
        along = rho0 * (kk * re + im) / q
        across = rho0 * (kk * im - re) / q
        return along[:, None] * o + across[:, None] * w + (length * twist * m * m)[:, None] * sd
    return spine, (lambda m: girth * (1 + np.asarray(m) * (taper - 1))), sd


def two_bone(root, target, a, b, bend):
    toward = target - root
    e = unit(toward)
    d = min(max(float(np.linalg.norm(toward)), max(abs(a - b), 1e-5)), a + b)
    cos_a = min(max((a * a + d * d - b * b) / (2 * a * d), -1.0), 1.0)
    sin_a = math.sqrt(max(1 - cos_a * cos_a, 0.0))
    n = unit(bend - e * np.dot(bend, e))
    knee = root + (e * cos_a + n * sin_a) * a
    return knee, knee + unit(target - knee) * b


def chain(root, target, lengths, bend, foot=(0.0, -1.0, 0.0)):
    """limb.ts `chain`: joints, knots (arc fractions), polyline spine(m)."""
    root, target, bend = (np.asarray(v, dtype=np.float64) for v in (root, target, bend))
    if len(lengths) == 2:
        knee, tip = two_bone(root, target, lengths[0], lengths[1], bend)
        joints = [root, knee, tip]
    else:
        c = lengths[2]
        ankle_t = target - unit(foot) * c
        knee, ankle = two_bone(root, ankle_t, lengths[0], lengths[1], bend)
        joints = [root, knee, ankle, ankle + unit(target - ankle) * c]
    total = sum(lengths)
    knots = [0.0]
    for i, l in enumerate(lengths):
        knots.append(1.0 if i == len(lengths) - 1 else (knots[i] * total + l) / total)
    J, K = np.array(joints), np.array(knots)

    def spine(m):
        x = np.clip(np.asarray(m, dtype=np.float64), 0.0, 1.0)
        return np.stack([np.interp(x, K, J[:, c]) for c in range(3)], axis=-1)
    return joints, knots, spine


def round_cone(pose: Pose, a, b, ra, rb, paint_pn, nu=7, nv=12, outline=0.03):
    """A `draw.copies` cone (a rounded cone: two spheres and their tangent cone), crab coordinates in, world out.
    u in [0, .45] is the a-sphere from its pole to the tangent circle, [.45, .55] the cone, [.55, 1] the b-sphere.
    paint_pn(P_crab, N_crab) -> rgb: the copies' paints read the hit point and normal in the carried frame."""
    a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
    d = b - a
    L = float(np.linalg.norm(d))
    dh = d / L if L > 1e-9 else np.array([0.0, 1.0, 0.0])
    ref = np.array([0.0, 1.0, 0.0]) if abs(dh[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    e1 = unit(np.cross(dh, ref))
    e2 = np.cross(dh, e1)
    al = math.asin(min(max((ra - rb) / L, -0.999), 0.999)) if L > 1e-9 else 0.0

    def ev(u, v):
        u, v = np.asarray(u, dtype=np.float64), np.asarray(v, dtype=np.float64)
        ang = TAU * v
        radial = np.cos(ang)[..., None] * e1 + np.sin(ang)[..., None] * e2
        th_a = -math.pi / 2 + (al + math.pi / 2) * np.clip(u / 0.45, 0, 1)
        th_b = al + (math.pi / 2 - al) * np.clip((u - 0.55) / 0.45, 0, 1)
        na = np.sin(th_a)[..., None] * dh + np.cos(th_a)[..., None] * radial
        nb = np.sin(th_b)[..., None] * dh + np.cos(th_b)[..., None] * radial
        nal = math.sin(al) * dh + math.cos(al) * radial
        pa, pb = a + ra * na, b + rb * nb
        w = np.clip((u - 0.45) / 0.1, 0, 1)[..., None]
        cone = a + ra * nal + (b + rb * nal - (a + ra * nal)) * w
        P = np.where((u <= 0.45)[..., None], pa, np.where((u >= 0.55)[..., None], pb, cone))
        N = np.where((u <= 0.45)[..., None], na, np.where((u >= 0.55)[..., None], nb, np.broadcast_to(nal, P.shape)))
        return P, N

    us = np.concatenate([np.linspace(0.0, 0.45, nu), np.linspace(0.55, 1.0, nu)])
    vs = np.linspace(0.0, 1.0, nv + 1)
    UU, VV = np.meshgrid(us, vs, indexing="ij")
    P, N = ev(UU, VV)
    UV = np.stack([UU, VV], axis=-1).astype(np.float32)
    return SurfGrid(pos=pose.local(P).astype(np.float32), norm=pose.vec(N).astype(np.float32), uv=UV,
                    paint_fn=lambda u, v: paint_pn(*ev(u, v)), outline=outline)


# ---------------------------------------------------------------------------------------------------------------
# The spiral shell: spiral_shell.ts `planOf`, `shellMap`, `shellTwin`, `bandAt`, `coilAt`, `bandEdges`, `gridU`.
# ---------------------------------------------------------------------------------------------------------------
GRID = dict(outer=60, roll=6, throat=8, round=32)
NU = GRID["outer"] + GRID["roll"] + GRID["throat"]
U_LIP, U_THROAT = GRID["outer"] / NU, (GRID["outer"] + GRID["roll"]) / NU
MOUTH = 0.15


def plan_of():
    S = SPIRAL
    W = S["growth"]
    r, a = S["radial"], S["axial"]
    c, t = r, a + S["spire"] * r
    axis = np.array([-math.sin(S["rake"]) * math.cos(S["tilt"]), math.sin(S["tilt"]), math.cos(S["rake"]) * math.cos(S["tilt"])])
    fore = unit(np.array([1.0, 0.0, 0.0]) + axis * -axis[0])
    turn = {"dextral": 1, "sinistral": -1}[S["hand"]]
    rise = np.cross(axis, fore) * turn
    out_at = lambda back: fore * math.cos(S["mouthAt"] + TAU * back) + rise * math.sin(S["mouthAt"] + TAU * back)
    seat = np.array([CARAPACE["frm"] + S["seat"]["inn"], S["seat"]["up"], S["seat"]["side"]])
    tip = seat + out_at(0) * -(2 * r - S["seat"]["lip"]) + axis * t
    q, tq = a / r, t / r

    def inside(phi):
        x, h = (1 + math.cos(phi)) / W, (-tq + q * math.sin(phi)) / W
        return (x - 1) ** 2 + ((h + tq) / q) ** 2 - 1
    lo, hi = 0.0, math.pi / 2
    assert inside(lo) < 0 < inside(hi), "spiral: the turns do not overlap on the face's side"
    for _ in range(60):
        mid = (lo + hi) / 2
        if inside(mid) < 0:
            lo = mid
        else:
            hi = mid
    suture_x = (1 + math.cos(lo)) / W
    return dict(W=W, whorls=S["whorls"], r=r, a=a, c=c, t=t, axis=axis, fore=fore, rise=rise, turn=turn, tip=tip,
                seat=seat, sutureX=suture_x, shows=(lo, math.acos(suture_x - 1)), lnW=math.log(W))


P = plan_of()
LIP = dict(out=1 + SPIRAL["lip"]["flare"], inn=1 + SPIRAL["lip"]["flare"] - SPIRAL["lip"]["thick"],
           advance=SPIRAL["lip"]["thick"] / (4 * math.pi), flareOver=0.07)


def coil(back, phi, k):
    """The coil's point for a section scaled by k (arrays broadcast; returns (..., 3) crab coordinates)."""
    back, phi, k = (np.asarray(x, dtype=np.float64) for x in (back, phi, k))
    s = np.exp(-back * P["lnW"])
    psi = SPIRAL["mouthAt"] + back * TAU
    out = np.cos(psi)[..., None] * P["fore"] + np.sin(psi)[..., None] * P["rise"]
    rad = (P["c"] + k * P["r"] * np.cos(phi))[..., None]
    ax = (-P["t"] + k * P["a"] * np.sin(phi))[..., None]
    return P["tip"] + (out * rad + P["axis"] * ax) * s[..., None]


def flared(back):
    return 1 + (1 - ss(0, LIP["flareOver"], back)) * SPIRAL["lip"]["flare"]


def outside(back, phi):
    return coil(back, phi, flared(back))  # band.proud = 0: proud() is 0 everywhere


def phi_of(v):
    return np.asarray(v) * (-TAU * P["turn"])


def shell_point(u, v):
    """shellMap(n).point(u, v): the drawn surface, outside -> lip roll -> throat."""
    u = np.asarray(u, dtype=np.float64)
    phi = phi_of(v)
    along = np.clip(u / U_LIP, 0, 1)
    close_tip = np.sqrt(np.clip(along * P["whorls"] * 10, 0, 1))
    w = np.clip((u - U_LIP) / (U_THROAT - U_LIP), 0, 1)
    rolled = LIP["out"] - (1 - np.cos(w * math.pi)) * (LIP["out"] - LIP["inn"]) / 2
    d = np.clip((u - U_THROAT) / (1 - U_THROAT), 0, 1)
    back = (1 - along) * P["whorls"] + np.sin(w * math.pi) * -LIP["advance"] + d * SPIRAL["lip"]["throat"]
    on_outside = 1 - ss(0, 0.5, w)
    k = (rolled + (flared(back) - rolled) * on_outside) * close_tip * np.sqrt(np.maximum(1 - d * d, 0))
    return coil(back, phi, k)


def grid_u(s):
    """spiral_shell.ts `gridU`: grid lines spaced by the tube's size (2 parts) and evenly in turns (1 part)."""
    W, wh = P["W"], P["whorls"]
    q0 = W ** -wh
    f = np.minimum(s, U_LIP) / U_LIP
    by_size = np.log(q0 + f * (1 - q0)) * (-1 / math.log(W))
    back = by_size * (2 / 3) + (1 - f) * (wh / 3)
    return (1 - back / wh) * U_LIP + np.maximum(s - U_LIP, 0)


def twin_at(back, phi):
    return outside(back, phi)


def twin_normal(back, phi):
    e = 1e-3
    db = twin_at(back - e, phi) - twin_at(back + e, phi)
    dp = twin_at(back, phi + e) - twin_at(back, phi - e)
    return unit_rows(np.cross(dp, db)) * P["turn"]


def twin_where(q):
    d = np.asarray(q, dtype=np.float64) - P["tip"]
    h, x, y = float(np.dot(d, P["axis"])), float(np.dot(d, P["fore"])), float(np.dot(d, P["rise"]))
    rho = math.hypot(x, y)
    turn = (math.atan2(y, x) - SPIRAL["mouthAt"]) / TAU
    first = turn - math.floor(turn)
    turns, back = [], first
    while back <= P["whorls"]:
        s = P["W"] ** -back
        if ((rho / s - P["c"]) / P["r"]) ** 2 + ((h / s + P["t"]) / P["a"]) ** 2 < 1:
            turns.append(back)
        back += 1
    if not turns:
        return "outside"
    return "mouth" if (len(turns) == 1 and turns[0] < MOUTH) else "wall"


def twin_inside(q):
    return twin_where(q) != "outside"


def band_at(phi):
    B = SPIRAL["band"]
    e = (P["a"] - P["r"]) / (P["a"] + P["r"])
    s = phi + np.sin(phi * 2) * (e / 2)
    g = s * (B["count"] / TAU) + B["cream"] / 2 - B["at"]
    ring = np.floor(g)
    return ring, (g - ring) / B["cream"]


def coil_at(phi):
    lo, hi = P["shows"]
    up = phi - np.floor(phi / TAU) * TAU
    across = (up - lo) / (hi - lo)
    return across, ss(-0.06, -0.05, across) * (1 - ss(1.05, 1.06, across))


def band_edges():
    B = SPIRAL["band"]
    e = (P["a"] - P["r"]) / (P["a"] + P["r"])
    s_of = lambda phi: phi + (e / 2) * math.sin(2 * phi)

    def phi_at(s):
        lo, hi = s - 1, s + 1
        for _ in range(50):
            m = (lo + hi) / 2
            if s_of(m) < s:
                lo = m
            else:
                hi = m
        return (lo + hi) / 2
    wrap = lambda x: ((x % TAU) + TAU) % TAU
    out = []
    for k in range(B["count"]):
        a = phi_at(((k + B["at"] - B["cream"] / 2) * TAU) / B["count"])
        b = phi_at(((k + B["at"] + B["cream"] / 2) * TAU) / B["count"])
        out.append((wrap(a), wrap(b)))
    return sorted(out)


def summit_of():
    """spiral.ts `summitOf`: the outer whorl's highest point (turns back, phi), on the same 41 x 90 search."""
    bi, pj = np.meshgrid(0.05 + 0.95 * np.arange(41) / 40, -math.pi + TAU * np.arange(90) / 90, indexing="ij")
    y = twin_at(bi, pj)[..., 1]
    i, j = np.unravel_index(int(np.argmax(y)), y.shape)  # first max in (i, j) order, as the TS's strict `>`
    return float(bi[i, j]), float(pj[i, j])


def shoulder_of(back):
    lo, suture = P["shows"]
    frm, to = (-math.pi + 0.6, math.pi - 0.6) if back < 1 else (lo + 0.2, suture - 0.2)
    phis = frm + (to - frm) * np.arange(121) / 120
    ny = twin_normal(np.full_like(phis, back), phis)[:, 1]
    return float(phis[int(np.argmax(ny))])


def light_plan():
    L = SPIRAL["light"]
    tb, tp = summit_of()
    at = twin_at(tb, tp)
    out = twin_normal(np.array(tb), np.array(tp))
    level = math.hypot(out[0], out[2])
    away = np.array([-1.0, 0.0, 0.0]) if level < 1e-3 else np.array([out[0] / level, 0.0, out[2] / level])
    lean = np.array([away[0] * L["lean"], 1.0, away[2] * L["lean"]])
    foot = at + out * -0.25
    return dict(top=(tb, tp), at=at, out=out, foot=foot, lean=lean, dir=unit(lean), towerFoot=foot)  # neck: down


LP = light_plan()
GROVES = [dict(b0=LP["top"][0] + db, p0=shoulder_of(LP["top"][0] + db), trees=n, radius=r) for db, n, r in SPIRAL["groves"]]


def patch(back, phi, b0, p0, radius, lumps):
    size = P["W"] ** -b0
    along = (back - b0) * (TAU * (P["c"] + P["r"] * math.cos(p0)) * size)
    across = np.sin((phi - p0) * 0.5) * 2 * (P["r"] * size)
    d = along * along + across * across
    ang = along * 1.7 + across * 2.3
    return radius * radius - d * (1 + np.sin(ang * 2.1) * lumps)


def shell_paint(u, v):
    """spiral.ts `paint(u, v)` verbatim."""
    u = np.asarray(u, dtype=np.float64)
    phi = phi_of(v)
    back = (1 - np.minimum(u / U_LIP, 1)) * P["whorls"]
    lo, suture = P["shows"]
    _, across = band_at(phi)
    c_across, in_face = coil_at(phi)
    coil_cream = cut(c_across, 1 - SPIRAL["coil"]["cream"])
    growth = np.abs(fract(back * 3.1 + np.sin(back * 4.3) * 0.35) - 0.5)
    brick = mixc(INK["brick"], INK["brickDark"], (1 - cut(growth, 0.012, 0.004)) * 0.9)
    boss = cut(back, P["whorls"] - SPIRAL["coil"]["boss"])
    tb, tp = LP["top"]
    collar_p = patch(back, phi, tb, tp, SPIRAL["light"]["collar"], 0.08)
    plain = np.maximum(boss, cut(collar_p, 0))
    rim_cream = 1 - cut(across, 1)
    rim_key = np.maximum(1 - cut(np.abs(across), 0.06, 0.012), 1 - cut(np.abs(across - 1), 0.06, 0.012))
    coil_key = 1 - cut(np.abs(c_across - (1 - SPIRAL["coil"]["cream"])), 0.035, 0.008)
    in_band = np.maximum(rim_cream + (coil_cream - rim_cream) * in_face, plain)
    band_key = (rim_key + (coil_key - rim_key) * in_face) * (1 - plain)
    phi_up = fract(phi / TAU) * TAU
    suture_key = np.maximum((1 - cut(np.abs(phi_up - suture), 0.045, 0.01)) * (1 - cut(back, P["whorls"] - 1)),
                            (1 - cut(np.abs(phi_up - lo), 0.045, 0.01)) * cut(back, 1))
    ink = mixc(mixc(brick, INK["cream"], in_band), INK["black"], np.maximum(band_key, suture_key))
    for g in GROVES:
        t = patch(back, phi, g["b0"], g["p0"], g["radius"], 0.12)
        gg = cut(t, 0)
        rim = cut(t, -0.35) * (1 - gg)
        line = 1 - cut(np.abs(t + 0.35), 0.04, 0.012)
        ink = mixc(mixc(mixc(ink, INK["cream"], rim), INK["moss"], gg), INK["black"], line)
    lip_line = np.maximum(1 - cut(np.abs(u - (U_LIP - 0.004)), 0.004, 0.0015), 1 - cut(np.abs(u - (U_THROAT + 0.006)), 0.004, 0.0015))
    on_lip = cut(u, U_LIP - 0.002, 0.0015)
    throat = cut(u, U_THROAT + 0.01, 0.0015)
    ink = mixc(ink, INK["black"], (1 - cut(np.abs(collar_p), 0.05, 0.012)) * (1 - boss))
    return mixc(mixc(mixc(ink, INK["cream"], on_lip), INK["black"], lip_line), mixc(INK["brickDark"], INK["black"], 0.45), throat)


def shell_grid(pose: Pose, dens=2):
    """draw.surface('spiral', surface(m.point), grid: u by gridU (74 cells x dens), v periodic 32 cells x dens)."""
    s = np.linspace(0.0, 1.0, NU * dens + 1)
    us = grid_u(s)
    vs = np.linspace(0.0, 1.0, GRID["round"] * dens + 1)
    UU, VV = np.meshgrid(us, vs, indexing="ij")
    Pc = shell_point(UU, VV)
    N = wb.compute_grid_normals(Pc.astype(np.float32), wrap_v=True).astype(np.float64)
    # Out of the tube (spiral_shell.ts: d/du x d/dv faces out only with v turning the coil's way): checked against
    # the twin's outward normal on the outer whorl, not assumed.
    i = int(np.searchsorted(us, U_LIP * 0.8))
    back_i = (1 - us[i] / U_LIP) * P["whorls"]
    ref = twin_normal(np.full(VV.shape[1], back_i), phi_of(vs))
    if float(np.mean(np.sum(N[i] * ref, axis=-1))) < 0:
        N = -N
    UV = np.stack([UU, VV], axis=-1).astype(np.float32)
    return SurfGrid(pos=pose.local(Pc).astype(np.float32), norm=pose.vec(N).astype(np.float32), uv=UV,
                    paint_fn=shell_paint, outline=0.07)


# ---------------------------------------------------------------------------------------------------------------
# What grows on the shell (spiral.ts + lib/growth.ts): barnacle runs, groves, plinth, collar ring, crust.
# ---------------------------------------------------------------------------------------------------------------
KINDS = ["barnacle", "mussel", "coral", "fan", "kelp", "trunk", "crown", "plinth"]
UP = np.array([0.0, 1.0, 0.0])


def site(back, phi):
    return dict(at=twin_at(back, phi), out=twin_normal(np.array(back), np.array(phi)))


def across_site(st):
    out = st["out"]
    side = unit(np.cross(UP, out)) if math.hypot(out[0], out[2]) > 1e-3 else np.array([1.0, 0.0, 0.0])
    return side, unit(np.cross(out, side))


def barnacles(st, size, seed, count):
    side, rise = across_site(st)
    res = []
    for j in range(count):
        turn = 2 * math.pi * (j / max(count - 1, 1) + 0.37 * chance(seed + j))
        far = 0.0 if j == 0 else size * (0.42 + 0.3 * chance(seed * 3 + j))
        r = size * (0.3 if j == 0 else 0.14 + 0.1 * chance(seed * 5 + j))
        root = st["at"] + side * (math.cos(turn) * far) + rise * (math.sin(turn) * far) + st["out"] * (-0.35 * r)
        lean = unit(st["out"] + UP * 0.45 + side * (0.5 * (chance(seed * 7 + j) - 0.5)) + rise * (0.5 * (chance(seed * 11 + j) - 0.5)))
        axis = unit([lean[0], max(lean[1], 0.12), lean[2]])
        res.append(dict(kind="barnacle", a=root, b=root + axis * (1.15 * r), ra=r, rb=0.42 * r, id=(0, axis[0], axis[2])))
    return res


def cluster_knot(st, size, seed):
    """growth.ts `cluster` with spiral.ts KNOT = [{barnacles x3, many 1, spread 0, size 1, middle}]."""
    s = seed * 17
    return barnacles(dict(at=st["at"], out=st["out"]), size * 1 * (0.85 + 0.3 * chance(s + 2)), s, 3)


def run(curve, clusters, size, seed, thin, crowd, rests):
    gaps = []
    for g in range(rests):
        frm = 0.25 + (0.75 * (g + 0.3 * chance(seed + g))) / rests
        gaps.append((frm, frm + 0.1 + 0.1 * chance(seed + g + 7)))
    res = []
    for k in range(clusters):
        even = 0 if clusters == 1 else (k + 0.35 * (chance(seed * 3 + k) - 0.5)) / (clusters - 1)
        raw = min(max(even, 0), 1) ** crowd
        gap = next((gp for gp in gaps if gp[0] < raw < gp[1]), None)
        t = raw if gap is None else gap[0] - 0.02 * k
        res += cluster_knot(curve(max(t, 0)), size * (1 - thin * t), seed * 31 + k)
    return res


def cone(kind, a, b, ra, rb, salt):
    return dict(kind=kind, a=np.asarray(a, dtype=np.float64), b=np.asarray(b, dtype=np.float64), ra=ra, rb=rb, id=(KINDS.index(kind), salt, 0))


def tree(foot, h, salt):
    lean = (0.2 * (chance(salt) - 0.5), 0.2 * (chance(salt + 1) - 0.5))
    top = np.array([foot[0] + lean[0] * h, foot[1] + h, foot[2] + lean[1] * h])
    blob = lambda dx, dy, dz, r, j: cone("crown", top + [dx, dy, dz], top + [dx, dy + 0.01, dz], r, r, salt * 3 + j)
    return [cone("trunk", [foot[0], foot[1] - 0.25, foot[2]], top, 0.13, 0.09, salt),
            blob(0, 0.3, 0, 0.42 * h, 0), blob(0.3, 0.05, 0.22, 0.3 * h, 1), blob(-0.28, 0.1, -0.25, 0.32 * h, 2)]


def growth_copies():
    """The spiral back's `draw.copies` list: [...runs, ...groves, plinth, ...ring, ...crust] in crab coordinates."""
    water = -RIDE
    f_lo, f_hi = P["shows"]
    on_face = lambda phi: f_lo - 0.1 < ((phi % TAU) + TAU) % TAU < f_hi + 0.1
    runs = []
    for k, (edge, _) in enumerate([e for e in band_edges() if not on_face(e[0])]):
        sprigs = run(lambda t, edge=edge: site(0.03 + t * 1.6, edge), clusters=11, size=0.85, seed=900 + 37 * k, thin=0.8, crowd=1.6, rests=2)
        runs += [g for g in sprigs if g["a"][1] > water + 0.1 and not twin_inside(g["b"])]
    groves = []
    for g, gv in enumerate(GROVES):
        for k in range(gv["trees"]):
            ang = k * 2.4 + g
            r = 0.0 if k == 0 else gv["radius"] * (0.45 + 0.25 * chance(g * 10 + k))
            size = P["W"] ** -gv["b0"]
            back = gv["b0"] + (r * math.cos(ang)) / (TAU * (P["c"] + P["r"] * math.cos(gv["p0"])) * size)
            phi = gv["p0"] + (r * math.sin(ang)) / (P["r"] * size)
            h = (1.15 if k == 0 else 0.85 + 0.2 * chance(g * 10 + k + 5)) * (1 if g == 0 else 0.8)
            groves += tree(twin_at(back, phi), h, 40 + g * 10 + k)
    G = SPIRAL["light"]["girth"][0]
    plinth = cone("plinth", LP["foot"] + LP["out"] * -0.35, LP["foot"] + LP["dir"] * 0.45, G * 1.6, G * 1.15, 700)
    up0 = LP["out"]
    side0 = unit(np.cross(up0, [1.0, 0.0, 0.0]))
    side1 = np.cross(up0, side0)
    ring = []
    for k in range(12):
        a = (k / 12) * TAU + 0.3 * chance(k + 710)
        rr = G * (1.7 + 0.25 * chance(k + 720))
        at = LP["foot"] + side0 * (math.cos(a) * rr) + side1 * (math.sin(a) * rr)
        ring += barnacles(dict(at=at + up0 * 0.05, out=up0), 0.6 + 0.3 * chance(k + 730), 740 + k, 1)
    crust = []
    tb, tp = LP["top"]
    for k in range(16):
        a = k * 2.39996
        rr = SPIRAL["light"]["collar"] * (0.55 + 0.4 * chance(k + 760))
        size = P["W"] ** -tb
        back = tb + (rr * math.cos(a)) / (TAU * (P["c"] + P["r"] * math.cos(tp)) * size)
        phi = tp + (rr * math.sin(a)) / (P["r"] * size)
        st = site(back, phi)
        if st["at"][1] > water + 0.1 and not twin_inside(st["at"] + st["out"] * 0.05):
            crust += barnacles(st, 0.5 + 0.35 * chance(k + 770), 780 + k, 1)
    return runs + groves + [plinth] + ring + crust


def copy_paint(c):
    """The copies' paints (growthPaints barnacle + spiral.ts trunk / crown / plinth), one per kind."""
    kind = c["kind"]
    if kind == "barnacle":
        ax = np.array([c["id"][1], math.sqrt(max(1 - c["id"][1] ** 2 - c["id"][2] ** 2, 0.0)), c["id"][2]])

        def paint(Pc, Nc):
            facing = Nc @ ax
            ridge = (1 - cut(np.abs(np.sin((Pc[..., 0] + Pc[..., 2] + Pc[..., 1] * 0.4) * 30)), 0.3, 0.05)) * (1 - cut(facing, 0.55))
            return mixc(mixc(INK["cream"], INK["stone"], ridge), INK["bark"], cut(facing, 0.9, 0.02))
        return paint
    if kind == "trunk":
        return lambda Pc, Nc: np.broadcast_to(INK["bark"], Pc.shape).astype(np.float64)
    if kind == "crown":
        h = cut(hash3(c["id"]), 0.5)

        def paint(Pc, Nc):
            x, y, z = Pc[..., 0], Pc[..., 1], Pc[..., 2]
            swirl = np.sin(x * 2.5 + np.sin(y * 3) * 1.5) + np.sin(z * 2.5 + np.sin(x * 2.2) * 1.5)
            return mixc(INK["mossDeep"], INK["black"], (1 - cut(np.abs(np.sin(swirl * 2.2)), 0.12, 0.03)) * h)
        return paint
    if kind == "plinth":
        return lambda Pc, Nc: mixc(INK["cream"], INK["stone"], 1 - cut(np.abs(fract(Pc[..., 1] * 4.5 + np.sin(Pc[..., 0] * 6) * 0.15) - 0.5), 0.08, 0.02))
    raise ValueError(f"spiral growth: no paint for kind {kind!r}")


# ---------------------------------------------------------------------------------------------------------------
# The light on the summit: lighthouse.ts `lightOn` (tower, gallery, broken lantern; gulls 0) and `mortar`.
# ---------------------------------------------------------------------------------------------------------------
def mortar(m, v, courses, rnd):
    course = 1 - cut(np.abs(fract(m * courses) - 0.5), 0.06, 0.015)
    joint = (1 - cut(np.abs(fract(v * rnd + np.floor(m * courses) * 0.5) - 0.5), 0.06, 0.015)) * 0.7
    return np.maximum(course, joint)


def light_grids(pose: Pose):
    L = SPIRAL["light"]
    k, H, (g0, g1) = L["size"], L["height"], L["girth"]
    d = unit(LP["lean"])  # rockBy = 0 at rest
    foot = LP["towerFoot"]
    at = lambda m: foot + np.asarray(m, dtype=np.float64)[..., None] * (d * H)

    def tower_paint(m, v):
        brick = mixc(INK["coral"], INK["accent"], mortar(m, v, 16, 10) * 0.75)
        band = cut(m, 0.74) * (1 - cut(m, 0.8))
        win = (1 - cut(np.abs(v - 0.3), 0.025)) * cut(np.abs(fract(m * 4) - 0.5), 0.38)
        return mixc(mixc(brick, INK["cream"], band), INK["black"], win * (1 - cut(m, 0.86)))
    tower = strand(lambda m: pose.local(at(m)), lambda m: g0 + (g1 - g0) * m, tower_paint, 40, 28,
                   up=pose.vec([1, 0, 0]), tips=(("round", 0.05), "open"), outline=0.04)
    top, radius = at(0.9), g1 + 0.32 * k
    ring = lambda m: pose.local(top + np.stack([np.cos(m * TAU) * radius, 0 * m, np.sin(m * TAU) * radius], axis=-1))
    gallery = strand(ring, 0.13 * k, lambda m, v: mixc(INK["cream"], INK["black"], cut(np.abs(fract(m * 18) - 0.5), 0.38)),
                     48, 8, up=pose.vec([0, 1, 0]), aspect=1.6, outline=0.025)
    lantern = strand(lambda m: pose.local(at(1.0) + np.asarray(m)[..., None] * (d * 1.0 * k)),
                     lambda m: 0.56 * k + (0.5 * k - 0.56 * k) * m,
                     lambda m, v: mixc(INK["black"], INK["cream"], cut(np.abs(fract(v * 6) - 0.5), 0.32) * (cut(m, 0.2) * (1 - cut(m, 0.75)))),
                     8, 24, up=pose.vec([1, 0, 0]), tips=(("round", 0.05), "open"), outline=0.03)
    return [tower, gallery, lantern]


# ---------------------------------------------------------------------------------------------------------------
# The body: carapace/base.ts, legs/base.ts `banded(rig, 3)`.
# Each part is a plan (plain numbers, world coordinates) and a grid built from it; `loft_rows` emits the same plans.
# ---------------------------------------------------------------------------------------------------------------
CARAPACE_PTS = [[CARAPACE["frm"], -0.1 + CARAPACE["rise"], 0.0], [(CARAPACE["frm"] + CARAPACE["to"]) / 2, 0.15, 0.0], [CARAPACE["to"], 0.0, 0.0]]


def carapace_grid(pose: Pose):
    C = CARAPACE

    def paint(m, v):
        sv = np.sin(v * math.pi * 2)
        rim = 1 - cut(np.abs(sv - -0.15), 0.035, 0.01)
        back = mixc(INK["brick"], INK["brickDark"], wb.mottle(m, v))
        return mixc(mixc(INK["cream"], back, cut(sv, -0.2, 0.01)), INK["black"], rim)
    return strand(lambda m: pose.local(through(m, CARAPACE_PTS)), C["width"], paint, 40, 40, up=pose.vec([0, 1, 0]),
                  aspect=C["height"] / C["width"], squareness=2.3, tips=(("round", 0.45), ("round", 0.4)), outline=0.08)


SEGS = keys([[0, 1], [0.4, 0.85], [0.8, 0.5], [1, 0.18]])


def leg_plans(pose: Pose):
    """The three drawn pairs: chain(root on the flank, the foot's home on the sea floor), knots, side."""
    plans = []
    for s in (-1, 1):
        for i, x in enumerate(LEG_ROOTS[:3]):
            root = pose.local([x, -0.1, s * CARAPACE["width"] * 0.85])
            fx, fz = LEG_FEET[i]
            target = pose.ground([fx, FLOOR, s * fz])  # walk.foot(k) at its home: rig.ts feetHome
            joints, knots, spine = chain(root, target, LEG_LENGTHS, pose.y + pose.z * (s * 0.4), foot=-pose.y)
            plans.append(dict(s=s, i=i, joints=joints, knots=knots, spine=spine))
    return plans


def leg_grids(pose: Pose):
    out = []
    for lp in leg_plans(pose):
        kn = lp["knots"][1:3]
        near = lambda m, kn=kn: np.minimum.reduce([np.abs(np.asarray(m) - kk) for kk in kn] + [np.ones_like(np.asarray(m, dtype=np.float64))])
        pinch = lambda m, near=near: 1 - ss(0.05, 0, near(m)) * 0.3

        def paint(m, v, near=near):
            top = mixc(INK["brick"], INK["brickDark"], wb.mottle(m * 0.7, v))
            shell = mixc(INK["cream"], top, cut(np.sin(v * math.pi * 2), -0.2, 0.01))
            band = 1 - cut(near(m), 0.028, 0.002)
            ring = 1 - cut(near(m), 0.012, 0.002)
            tip = cut(m, 0.84, 0.003)
            return mixc(mixc(mixc(shell, INK["cream"], np.maximum(band, tip)), INK["black"], ring), INK["black"], cut(m, 0.98, 0.003))
        out.append(strand(lp["spine"], lambda m, pinch=pinch: SEGS(m) * 0.5 * pinch(m), paint, 64, 12, up=pose.y,
                          aspect=0.8, tips=(("round", 0.05), ("point", 0.1)), outline=0.045))
    return out


# ---------------------------------------------------------------------------------------------------------------
# The claws: fiddler.ts (great claw, `fiddler` banner) + claws/base.ts `cutterOf` / `pincerClaw` (the cutter).
# ---------------------------------------------------------------------------------------------------------------
LEN, FAT = 3.6, 0.95
GIRTH_K = [[0, 0.55], [0.12, 0.85], [0.3, 1.0], [0.45, 0.95], [0.56, 0.7], [0.66, 0.42], [0.85, 0.28], [1, 0.1]]
SIDE_K = [[0, 0], [0.5, 0], [0.62, -0.4], [0.85, -0.42], [1, -0.2]]
IMPACT, HINGE, DACTYL, HINGE_OUT, DACTYL_WIDE = 0.1, 0.55, 0.5, 0.45, 1.1
BANNER = dict(wrist=(0.6, 1.2, 2.7), along=(-0.3, 0.92, 0.15))  # fiddler.ts `fiddler`


def key_at(k, m):
    for i in range(1, len(k)):
        if m <= k[i][0]:
            a, va = k[i - 1]
            b, vb = k[i]
            return va + ((m - a) / (b - a)) * (vb - va)
    return k[-1][1]


def footprint_lead():
    """fiddler.ts `footprintLead`: the landed hand's footprint centroid along the lane (vectorised, same 0.04 raster)."""
    s = 1 - IMPACT
    L, R = LEN * CRUSHER * s, FAT * CRUSHER / math.sqrt(s)
    J = np.array([(i / 47 * L, key_at(SIDE_K, i / 47) * R, key_at(GIRTH_K, i / 47) * R) for i in range(48)])
    xs, zs = np.arange(-R, L + R, 0.04), np.arange(-R, R, 0.04)
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    hit = np.zeros(X.shape, dtype=bool)
    for jx, jz, jr in J:
        hit |= np.hypot(X - jx, Z - jz) <= jr
    return float(X[hit].mean())


CRUSH_LEAD = footprint_lead()


def horn_axes(frame, out, toward):
    """spiralTube's basis(out, toward) carried by `rigid(frame)`: world (o, out, toward, side)."""
    o, X, Y, Z = (np.asarray(a, dtype=np.float64) for a in frame)
    M = np.stack([X, Y, Z], axis=1)
    ol = unit(out)
    wl = unit(np.asarray(toward, dtype=np.float64) - ol * np.dot(ol, toward))
    return o, M @ ol, M @ wl, M @ np.cross(ol, wl)


def great_claw_plan(pose: Pose, wave, claw_open, slam):
    """The banner: wrist at rest (+ the wave's lift), arm by IK from the shoulder, flat hand, curled dactyl."""
    C = CARAPACE
    len_, fat, arm = LEN * CRUSHER, FAT * CRUSHER, (1.12 * CRUSHER, 1.05 * CRUSHER)
    p, q = float(ss(0, 0.5, slam)), float(ss(0.5, 1.0, slam))
    shoulder = pose.local([C["to"] - 1.1, -0.1, C["width"] * 0.55])
    rest = pose.local(np.array([C["to"] + BANNER["wrist"][0], BANNER["wrist"][1], C["width"] * 0.55 + BANNER["wrist"][2]]) + np.array([0, 1.1, 0.8]) * wave)
    disc = pose.ground([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]])
    lane = lambda w: unit([disc[0] - w[0], 0.0, disc[2] - w[2]])
    up = np.array([0.0, 1.0, 0.0])
    cocked = rest - lane(rest) * CRUSH_COIL + up * CRUSH_RISE  # the lunge's wind-up: back `coil`, up `rise`
    landed = disc - lane(rest) * CRUSH_LEAD
    landed[1] = 0.7  # the lunge's height over the still water
    w = rest + (cocked - rest) * p
    w = w + (landed - w) * (p * q)
    toward = lane(w)
    in_body = lambda x, y, z: pose.x * x + pose.y * y + pose.z * z
    rest_a = unit(in_body(*BANNER["along"]) + in_body(wave * 0.1, wave * 0.35, wave * 0.75))
    rest_n = in_body(0.7, 0, 0.7)
    back_a, back_n = unit(up * 0.8 - toward * 0.6), unit(up * 0.6 + toward * 0.8)
    hit_a = unit(toward - up * 0.1)
    struck = q * p
    a0 = rest_a + (back_a - rest_a) * p
    a = unit(a0 + (hit_a - a0) * struck)
    n0 = rest_n + (back_n - rest_n) * p
    o = unit(np.cross(n0 + (up - n0) * struck, a))
    nrm = np.cross(a, o)
    flight = math.sin(max(q, 0) * math.pi) * 0.16 * (p * (1 - float(ss(1, 1.1, q))))
    len_k = 1 + flight
    L, R = len_k * len_, max(len_k, 1e-3) ** -0.5 * fat
    joints, knots, arm_spine = chain(shoulder, w, arm, pose.z + pose.y * 0.6)
    gape = (0.12 + wave * 0.45) + (1.05 - (0.12 + wave * 0.45)) * p
    gape *= 1 - p * float(ss(0.55, 0.95, q))
    gape = gape + (DACTYL_WIDE - gape) * claw_open  # rig.dance.clicked: opened toward DACTYL_WIDE before a click
    hinge_at = w + a * (L * HINGE) + o * (R * HINGE_OUT)
    ca, sa = math.cos(gape), math.sin(gape)
    dactyl = horn_axes((hinge_at, a * ca + o * sa, o * ca - a * sa, nrm), [1, 0, 0], [0, -1, 0])
    return dict(fat=fat, joints=joints, knots=knots, arm_spine=arm_spine, w=w, a=a, o=o, nrm=nrm, L=L, R=R,
                dactyl=dict(axes=dactyl, length=L * DACTYL, curl=0.75, taper=0.22, girth=R * 0.36))


def great_claw_grids(pose: Pose, wave, claw_open, slam):
    gp = great_claw_plan(pose, wave, claw_open, slam)
    fat, knots, w, a, o, L, R = gp["fat"], gp["knots"], gp["w"], gp["a"], gp["o"], gp["L"], gp["R"]
    g, side_k = keys(GIRTH_K), keys(SIDE_K)

    def arm_paint(m, v):
        top = mixc(INK["brick"], INK["cream"], cut(np.sin(v * TAU), -0.3, 0.01))
        return mixc(top, INK["black"], 1 - cut(np.abs(m - knots[1]), 0.02, 0.003))
    arm_g = strand(gp["arm_spine"], lambda m: fat * (0.4 - m * 0.12), arm_paint, 40, 14, up=pose.y, outline=0.06)

    def hand_paint(m, v):
        ragged = 0.6 + np.sin(v * TAU * 3) * 0.03
        lines = (1 - cut(np.cos((v * 6 + m * 1.5) * math.pi), -0.93, 0.01)) * (1 - cut(m, 0.5, 0.003))
        body = mixc(mixc(INK["accent"], INK["cream"], cut(m, ragged, 0.003)), INK["black"], lines)
        return mixc(mixc(body, INK["black"], cut(m, 0.96, 0.003)), INK["black"], 1 - cut(m, 0.025, 0.003))
    hand = strand(lambda m: w + np.asarray(m)[:, None] * (a * L) + (side_k(m) * R)[:, None] * o, lambda m: g(m) * R,
                  hand_paint, 56, 28, up=gp["nrm"], aspect=0.5, squareness=2.2, tips=(("round", 0.12), ("round", 0.04)), outline=0.07)
    d = gp["dactyl"]
    dactyl = horn_grid(d, lambda m, v: mixc(mixc(INK["accent"], INK["cream"], cut(m, 0.2, 0.003)), INK["black"], cut(m, 0.93, 0.003)), 28, 14, 0.05)
    return [arm_g, hand, dactyl]


def horn_grid(h, paint, along, around, outline):
    """`spiralTube` placed: tips open / point 0.12, from its world axes (horn_axes)."""
    spine_l, girth_f, _ = spiral_line(h["length"], h["curl"], h["taper"], h["girth"], [1, 0, 0], [0, 1, 0])
    o, ho, hw, hs = h["axes"]
    M = np.stack([ho, hw, hs], axis=1)
    return strand(lambda m: o + spine_l(m) @ M.T, girth_f, paint, along, around, up=hs, tips=("open", ("point", 0.12)), outline=outline)


def cutter_plan(pose: Pose):
    """claws/base.ts `cutterOf` at rest (no grab): the base pincer at the cutter's size."""
    C, size, side = CARAPACE, CUTTER, -1
    len_, fat = CLAW_PALM * size, CLAW_FAT * size
    arm = tuple(l * (0.55 + 0.45 * size) for l in ARM_LENGTHS)
    wrist = pose.local([C["to"] + 1.0 * size, 0.4, side * (C["width"] * 0.55 + 0.6 * size)])
    gape, fold = 0.3, 1.0
    joints, knots, arm_spine = chain(pose.local([C["to"] - 1.1, -0.1, side * C["width"] * 0.55]), wrist, arm, pose.z * side + pose.y * 0.5)
    elbow, w = joints[1], joints[2]
    along = unit(unit(w - elbow) + pose.z * (fold * -side * 0.55))
    # palm.frame(vec3(0.88, v, 0.35)): x the tangent, y outward at v in the section, z = x cross y.
    T = along
    D = unit(pose.y - T * np.dot(pose.y, T))
    S = np.cross(T, D)
    tipk = math.sqrt(max(1 - (1 - 0.12 / 0.3) ** 2, 0))  # round 0.3, 0.12 from the end: 0.8
    rx = fat * (0.55 + math.sin(0.88 * math.pi) * 0.3) * tipk
    ry = rx * 0.62
    fingers = []
    for v, opens in ((0.5 if side > 0 else 0.0, 0.35), (0.0 if side > 0 else 0.5, 1.0)):  # fixed, dactyl
        cv, sv = math.cos(TAU * v), math.sin(TAU * v)
        fo = w + T * (len_ * 0.88) + (S * (rx * cv) + D * (ry * sv)) * 0.35
        fy = unit(S * cv + D * sv)
        fz = np.cross(T, fy)
        ang = gape * opens
        axes = horn_axes((fo, rotate_about(T, fz, ang), rotate_about(fy, fz, ang), fz), [1, -0.15, 0], [0, -1, 0])
        fingers.append(dict(axes=axes, length=len_ * 0.95, curl=0.8, taper=0.16, girth=fat * 0.44))
    return dict(len=len_, fat=fat, joints=joints, knots=knots, arm_spine=arm_spine, w=w, along=along, fingers=fingers)


def cutter_grids(pose: Pose):
    cp = cutter_plan(pose)
    fat, knots, w, along, len_ = cp["fat"], cp["knots"], cp["w"], cp["along"], cp["len"]

    def arm_paint(m, v):
        top = mixc(INK["brick"], INK["brickDark"], wb.mottle(m * 0.6, v))
        return mixc(mixc(INK["cream"], top, cut(np.sin(v * math.pi * 2), -0.25, 0.01)), INK["black"], 1 - cut(np.abs(m - knots[1]), 0.022, 0.003))
    arm_g = strand(cp["arm_spine"], lambda m: fat * (0.42 - m * 0.1), arm_paint, 40, 14, up=pose.y, outline=0.04)
    palm_paint = lambda m, v: mixc(mixc(INK["brick"], INK["cream"], cut(-np.sin(v * TAU), 0.3, 0.01)), INK["black"], 1 - cut(m, 0.04, 0.003))
    palm = strand(lambda m: w + np.asarray(m)[:, None] * (along * len_), lambda m: fat * (0.55 + np.sin(np.asarray(m) * math.pi) * 0.3),
                  palm_paint, 24, 20, up=pose.y, aspect=0.62, tips=(("round", 0.3), ("round", 0.3)), outline=0.04)
    finger_paint = lambda m, v: mixc(mixc(INK["brick"], INK["cream"], cut(m, 0.56, 0.003)), INK["black"], cut(m, 0.965, 0.003))
    return [arm_g, palm] + [horn_grid(f, finger_paint, 24, 12, 0.03) for f in cp["fingers"]]


# ---------------------------------------------------------------------------------------------------------------
# The face: dandy.ts (eyes, stalks, two coral lids each, moustache) + face/base.ts faceKit (plates, gullet).
# ---------------------------------------------------------------------------------------------------------------
AUDIENCE, FACING = (23.0, 27.0, 21.0), (23.0, 19.0, 16.0)
EYES = [
    dict(tag="R", side=1, root=(4.45, 0.85, 0.5), reach=(1.0, 2.5, -0.05), radius=0.8, cockRise=0.3, cockLid=0.26),
    dict(tag="L", side=-1, root=(4.35, 0.85, -1.6), reach=(0.9, 2.15, -0.5), radius=0.62, cockRise=-0.2, cockLid=-0.08),
]
REST = dict(upper=0.9, lower=0.3, slant=0.1, pupil=0.3, tall=1.0, spread=0.0, lean=0.0, aside=0.0, cock=1.0, jaw=0.08, whisk=0.0)
IRIS, TURN, SLIDE, BALL_ACROSS, LID_MIN, LID_BACK = 0.5, 0.25, 0.4, 1, 0.25, -0.4


def lid_ink(edge):
    return mixc(INK["coral"], INK["black"], 1 - cut(edge, 0.2, 0.01))


def face_plan(pose: Pose, t):
    """dandy.ts `eye(e)` at the cast's rest (posing), its moustache and faceKit's plates, as plain numbers."""
    c = REST
    audience, facing = pose.ground(AUDIENCE), pose.ground(FACING)
    in_body = lambda x, y, z: pose.x * x + pose.y * y + pose.z * z
    eyes = []
    for e in EYES:
        reach = (c["lean"] + e["reach"][0], c["tall"] * e["reach"][1] + c["cock"] * e["cockRise"], c["spread"] * e["side"] + c["aside"] + e["reach"][2])
        base = pose.local(e["root"])
        idle = in_body(0, 0, math.cos(t * TAU / PERIOD - (1.1 + 0.3 * e["side"])) * 0.22)  # the walk's sway, a beat late
        tip = base + in_body(*reach) + idle
        look = unit(audience - tip)  # c.ship = c.disc = 0 at rest: it watches the audience
        front = unit(unit(facing - tip) + (look - unit(facing - tip)) * TURN)
        side0 = unit(np.cross(front, pose.y))
        up0 = np.cross(side0, front)
        slant = c["slant"] * e["side"]
        eyes.append(dict(
            tag=e["tag"], R=e["radius"], base=base, mid=base + (tip - base) * 0.55 + pose.y * 0.4, tip=tip, front=front,
            gx=float(np.dot(look, side0)) * SLIDE, gy=float(np.dot(look, up0)) * SLIDE,
            side=side0 * math.cos(slant) + up0 * math.sin(slant), up=up0 * math.cos(slant) - side0 * math.sin(slant),
            upper=min(max((c["upper"] + c["cock"] * -e["cockLid"]) * math.pi / 2, LID_MIN), math.pi),
            lower=min(max(c["lower"] * math.pi / 2, LID_MIN), math.pi)))
    jaw = min(max(c["jaw"] + max(math.sin(t * 2.1), 0) * 0.12, 0), 1)
    plates = [dict(s=s, hinge=pose.local([4.75, -0.3, s * 0.48]), tip=pose.local([5.3 + jaw * 0.25, -1.15 + jaw * 0.2, s * 0.22 + jaw * s * 0.85]))
              for s in (1, -1)]
    moustache = []
    for s in (1, -1):
        lift_ = c["whisk"] + c["cock"] * 0.14 * s
        frame = (pose.local([4.95, 0.2, -0.5 + s * 0.35]), pose.x, rotate_about(pose.y, pose.x, -s * lift_), rotate_about(pose.z, pose.x, -s * lift_))
        moustache.append(dict(axes=horn_axes(frame, [0.25, -0.1, s], [0, 1, 0]), length=2.3, curl=1.9, taper=0.3, girth=0.12))
    return dict(eyes=eyes, plates=plates, moustache=moustache, gullet=(pose.local([4.7, -0.2, 0]), pose.local([4.85, -1.05, 0])))


def lid_point(tip, side, up, front, angle, frm, rad, u, v):
    aa = LID_BACK + (angle - LID_BACK) * np.asarray(u)
    bb = 0.1 + (math.pi - 0.2) * np.asarray(v)
    ring_at = up * (np.cos(aa) * frm)[..., None] + front * np.sin(aa)[..., None]
    return tip + (side * np.cos(bb)[..., None] + ring_at * np.sin(bb)[..., None]) * rad


def face_grids(pose: Pose, t):
    fp = face_plan(pose, t)
    out = []
    for e in fp["eyes"]:
        R, base, mid, tip = e["R"], e["base"], e["mid"], e["tip"]
        stalk_spine = lambda m, base=base, mid=mid, tip=tip: (lambda mm: (base * (1 - mm) + mid * mm) * (1 - mm) + (mid * (1 - mm) + tip * mm) * mm)(np.asarray(m)[:, None])
        stalk_paint = lambda m, v: mixc(mixc(INK["cream"], INK["black"], 1 - cut(np.abs(fract(m * 6) - 0.5), 0.07, 0.006)), INK["brick"], 1 - cut(m, 0.1, 0.004))
        out.append(strand(stalk_spine, lambda m, R=R: R * 0.4 + (R * 0.27 - R * 0.4) * np.asarray(m), stalk_paint, 18, 10,
                          tips=("open", ("round", 0.05)), outline=0.04))

        def ball_paint(m, v, gx=e["gx"], gy=e["gy"]):
            z = m * 2 - 1
            r = np.sqrt(np.maximum(1 - z * z, 0))
            x, y = r * np.cos(v * TAU) * BALL_ACROSS, r * np.sin(v * TAU)
            d = np.hypot(x - gx, y - gy)
            on_front = cut(m, 0.5, 0.004)
            pupil_r = REST["pupil"]
            iris = cut(IRIS - d, 0, 0.01) * on_front
            ring = (1 - cut(np.abs(d - IRIS), 0.045, 0.01)) * on_front
            pupil = cut(pupil_r - d, 0, 0.01) * on_front
            glint = cut(pupil_r * 0.32 - np.hypot(x - (gx - pupil_r * 0.35), y - (gy + pupil_r * 0.45)), 0, 0.01) * on_front
            white = mixc(mixc(mixc(mixc(INK["cream"], INK["moss"], iris), INK["black"], ring), INK["black"], pupil), INK["cream"], glint)
            return mixc(INK["brickDark"], white, cut(m, 0.36, 0.004))
        out.append(strand(lambda m, tip=tip, front=e["front"], R=R: tip + ((np.asarray(m) - 0.5) * R * 2)[:, None] * front,
                          R, ball_paint, 18, 24, up=pose.y, tips=(("round", 0.5), ("round", 0.5)), outline=0.045))
        for angle, frm, rad in ((e["lower"], -1, R * 1.07), (e["upper"], 1, R * 1.12)):  # cheek, lid
            pos = lambda u, v, angle=angle, frm=frm, rad=rad, e=e: lid_point(e["tip"], e["side"], e["up"], e["front"], angle, frm, rad, u, v)
            out.append(wb.build_surface(pos, lambda u, v, angle=angle: lid_ink((1 - u) * (angle - LID_BACK)), nu=10, nv=14,
                                        outline=0.03, two_sided=True))
    for pl in fp["plates"]:
        def plate_paint(m, v, s=pl["s"]):
            segs = mixc(INK["brick"], INK["cream"], cut(m, 0.3, 0.004))
            joint = 1 - cut(np.abs(m - 0.33), 0.025, 0.004)
            bristle = cut(np.cos(v * TAU) * -s, 0.8, 0.01) * cut(np.sin(m * 40), 0.3, 0.02)
            return mixc(segs, INK["black"], np.maximum(joint, bristle))
        out.append(strand(lambda m, h=pl["hinge"], tn=pl["tip"]: h + (tn - h) * np.asarray(m)[:, None], lambda m: 0.4 * (1 - np.asarray(m) * 0.3),
                          plate_paint, 10, 14, up=pose.x, aspect=0.32, squareness=3, tips=(("round", 0.1), ("round", 0.15)), outline=0.035))
    g0, g1 = fp["gullet"]
    out.append(strand(lambda m: g0 + (g1 - g0) * np.asarray(m)[:, None], 0.6, INK["black"], 6, 10, up=pose.vec([1, 0, 0]),
                      aspect=0.35, tips=(("round", 0.2), ("round", 0.3)), outline=0.03))
    out += [horn_grid(h, INK["black"], 16, 6, 0.03) for h in fp["moustache"]]
    return out


# ---------------------------------------------------------------------------------------------------------------
# The whole crab.
# ---------------------------------------------------------------------------------------------------------------
def build_islander_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0, slam=0.0) -> list[SurfGrid]:
    pose = Pose(origin_xz, yaw, lift, lean)
    grids = [carapace_grid(pose), shell_grid(pose)]
    grids += [round_cone(pose, c["a"], c["b"], c["ra"], c["rb"], copy_paint(c), outline=0.025) for c in growth_copies()]
    grids += light_grids(pose)
    grids += leg_grids(pose)
    grids += great_claw_grids(pose, claw_raise, claw_open, slam)
    grids += cutter_grids(pose)
    grids += face_grids(pose, t)
    return grids


# ---------------------------------------------------------------------------------------------------------------
# The .loft data: the searched plan numbers (bisection, summit, shoulders) and every row's columns at rest (t = 0),
# from the same plan functions as the grids. Points in crab coordinates (the rest pose's rotation is the identity).
# ---------------------------------------------------------------------------------------------------------------
LOFT_BEGIN = "# ---- BEGIN GENERATED by islander_grids.py --write-loft (rest pose, t = 0; do not edit by hand) ----"
LOFT_END = "# ---- END GENERATED ----"


def _v(a):
    return "[" + ", ".join(f"{float(x):.5f}" for x in a) + "]"


def loft_rows() -> str:
    pose = Pose()
    c = lambda p: np.asarray(p, dtype=np.float64) - pose.o  # world -> crab (rest: no rotation)
    L = [LOFT_BEGIN]
    w = L.append
    w(f"const SP_LO = {P['shows'][0]:.6f}              # suture search (planOf): where the next turn out covers a turn")
    w(f"const SP_SUTURE = {P['shows'][1]:.6f}          # acos(sutureX - 1): the turn's own suture")
    w(f"const SP_SUMMIT_BACK = {LP['top'][0]:.6f}     # summitOf: the outer whorl's highest point (turns back, phi)")
    w(f"const SP_SUMMIT_PHI = {LP['top'][1]:.6f}")
    for k, g in enumerate(GROVES):
        w(f"const GROVE{k}_BACK = {g['b0']:.6f}       # shoulderOf: where the whorl faces most nearly up")
        w(f"const GROVE{k}_PHI = {g['p0']:.6f}")
        w(f"const GROVE{k}_R = {g['radius']:.3f}")
    w("")
    w("build fn islander_rows(pose: xf@Crab>World) {")
    for lp in leg_plans(pose):
        j, k = [c(x) for x in lp["joints"]], lp["knots"]
        for seg in range(3):
            w(f"  emit LegSeg(pose: pose, a: {_v(j[seg])}, b: {_v(j[seg + 1])}, m0: {k[seg]:.5f}, m1: {k[seg + 1]:.5f}, k1: {k[1]:.5f}, k2: {k[2]:.5f})")
    gp = great_claw_plan(pose, 0.0, 0.0, 0.0)
    j, k = [c(x) for x in gp["joints"]], gp["knots"]
    for seg in range(2):
        w(f"  emit CrusherArm(pose: pose, a: {_v(j[seg])}, b: {_v(j[seg + 1])}, m0: {k[seg]:.5f}, m1: {k[seg + 1]:.5f}, knot: {k[1]:.5f})")
    w(f"  emit CrusherHand(pose: pose, w: {_v(c(gp['w']))}, a: {_v(gp['a'])}, o: {_v(gp['o'])}, nrm: {_v(gp['nrm'])}, len: {gp['L']:.5f}, fat: {gp['R']:.5f})")
    horns = [(gp["dactyl"], 0)]
    cp = cutter_plan(pose)
    j, k = [c(x) for x in cp["joints"]], cp["knots"]
    for seg in range(2):
        w(f"  emit CutterArm(pose: pose, a: {_v(j[seg])}, b: {_v(j[seg + 1])}, m0: {k[seg]:.5f}, m1: {k[seg + 1]:.5f}, knot: {k[1]:.5f})")
    w(f"  emit CutterPalm(pose: pose, w: {_v(c(cp['w']))}, along: {_v(cp['along'])}, len: {cp['len']:.5f}, fat: {cp['fat']:.5f})")
    horns += [(f, 1) for f in cp["fingers"]]
    fp = face_plan(pose, 0.0)
    horns += [(h, 2) for h in fp["moustache"]]
    for h, look in horns:
        o, ho, hw, hs = h["axes"]
        w(f"  emit Horn(pose: pose, o: {_v(c(o))}, ho: {_v(ho)}, hw: {_v(hw)}, hs: {_v(hs)}, length: {h['length']:.5f}, curl: {h['curl']:.3f}, taper: {h['taper']:.3f}, girth: {h['girth']:.5f}, look: {look}.0)")
    for e in fp["eyes"]:
        w(f"  emit Stalk(pose: pose, base: {_v(c(e['base']))}, mid: {_v(c(e['mid']))}, tip: {_v(c(e['tip']))}, r: {e['R']:.3f})")
        w(f"  emit EyeBall(pose: pose, tip: {_v(c(e['tip']))}, front: {_v(e['front'])}, r: {e['R']:.3f}, gx: {e['gx']:.5f}, gy: {e['gy']:.5f})")
        for angle, frm, rad in ((e["lower"], -1, e["R"] * 1.07), (e["upper"], 1, e["R"] * 1.12)):
            w(f"  emit Lid(pose: pose, tip: {_v(c(e['tip']))}, side: {_v(e['side'])}, up: {_v(e['up'])}, front: {_v(e['front'])}, angle: {angle:.5f}, from: {frm}.0, r: {rad:.5f})")
    for pl in fp["plates"]:
        w(f"  emit MouthPlate(pose: pose, hinge: {_v(c(pl['hinge']))}, tip: {_v(c(pl['tip']))}, s: {pl['s']}.0)")
    L_ = SPIRAL["light"]
    w(f"  emit LightTower(pose: pose, foot: {_v(LP['towerFoot'])}, axis: {_v(LP['dir'])}, height: {L_['height']:.3f})")
    w(f"  emit LightGallery(pose: pose, top: {_v(LP['towerFoot'] + LP['dir'] * (L_['height'] * 0.9))}, radius: {L_['girth'][1] + 0.32 * L_['size']:.5f}, girth: {0.13 * L_['size']:.5f})")
    w(f"  emit LightLantern(pose: pose, foot: {_v(LP['towerFoot'] + LP['dir'] * L_['height'])}, axis: {_v(LP['dir'])}, size: {L_['size']:.3f})")
    for cc in growth_copies():
        d = cc["b"] - cc["a"]
        up = np.array([0.0, 0.0, 1.0]) if abs(unit(d)[2]) < 0.9 else np.array([1.0, 0.0, 0.0])  # any side not along the axis
        head = f"pose: pose, a: {_v(cc['a'])}, b: {_v(cc['b'])}, ra: {cc['ra']:.5f}, rb: {cc['rb']:.5f}, up: {_v(up)}"
        if cc["kind"] == "barnacle":
            ax = (cc["id"][1], math.sqrt(max(1 - cc["id"][1] ** 2 - cc["id"][2] ** 2, 0.0)), cc["id"][2])
            w(f"  emit Barnacle({head}, axis: {_v(ax)})")
        elif cc["kind"] == "crown":
            w(f"  emit Crown({head}, lines: {cut(hash3(cc['id']), 0.5):.1f})")
        elif cc["kind"] == "trunk":
            w(f"  emit Trunk({head})")
        elif cc["kind"] == "plinth":
            w(f"  emit Plinth({head})")
        else:
            raise ValueError(f"loft_rows: no kind for copy {cc['kind']!r}")
    w("}")
    w(LOFT_END)
    return "\n".join(L)


def write_loft(path: str):
    """Replace the generated block between LOFT_BEGIN and LOFT_END in `path` with `loft_rows()`."""
    src = open(path).read()
    i, j = src.index(LOFT_BEGIN), src.index(LOFT_END) + len(LOFT_END)
    open(path, "w").write(src[:i] + loft_rows() + src[j:])


# ---------------------------------------------------------------------------------------------------------------
# The 4-panel woodblock turnaround.
# ---------------------------------------------------------------------------------------------------------------
PANELS = [
    # (title, eye, target, fov, pose kwargs, engraving)
    ("front hero (lineup lens: 1.2 x 30 ahead, aim 3.4 + 1.5)", (36.0, 3.0, 0.0), (0.0, 4.9, 0.0), 0.4, {}, False),
    ("3/4 hero, great-claw side", (25.0, 9.0, 21.0), (1.5, 4.2, 0.5), 0.52, {}, False),
    ("back architecture: the coil's face (crab's left)", (2.0, 6.5, -26.0), (-1.5, 3.2, -3.0), 0.46, {}, False),
    ("Claw Crush wind-up: cocked, dactyl wide, body lifted (engraving)", (24.0, 8.0, -17.0), (1.0, 4.6, 0.5), 0.55,
     dict(t=1.3, lift=0.35, lean=0.6, slam=0.5), True),
]

def render_turnaround(out_dir: str, width=800, height=540, ssaa=2):
    import json
    import time as _time
    from PIL import Image, ImageDraw

    os.makedirs(os.path.join(out_dir, "renders"), exist_ok=True)
    tiles, timings, counts = [], [], []
    for title, eye, target, fov, kw, engr in PANELS:
        t0 = _time.time()
        grids = build_islander_grids(**kw)
        t1 = _time.time()
        img = wb.render_woodblock(grids, eye, target, fov_y=fov, width=width, height=height, t=kw.get("t", 0.0), engraving=engr, ssaa=ssaa)
        t2 = _time.time()
        im = Image.fromarray(img)
        ImageDraw.Draw(im).text((10, 8), title, fill=(240, 230, 200))
        tiles.append(im)
        timings.append(dict(panel=title, build_s=round(t1 - t0, 2), raster_s=round(t2 - t1, 2)))
        counts.append(dict(grids=len(grids), triangles=int(sum(2 * (g.pos.shape[0] - 1) * (g.pos.shape[1] - 1) for g in grids))))
        print(f"{title}: {len(grids)} grids, build {t1 - t0:.1f}s, raster {t2 - t1:.1f}s", flush=True)
    sheet = Image.new("RGB", (width * 2, height * 2))
    for i, im in enumerate(tiles):
        sheet.paste(im, ((i % 2) * width, (i // 2) * height))
    path = os.path.join(out_dir, "renders", "islander_1to1.webp")
    sheet.save(path, "WEBP", quality=95)
    return path, timings, counts


def plan_metrics() -> dict:
    copies = growth_copies()
    kinds = {k: sum(1 for c in copies if c["kind"] == k) for k in KINDS if any(c["kind"] == k for c in copies)}
    return dict(
        shell=dict(axis=[round(float(x), 5) for x in P["axis"]], tip=[round(float(x), 4) for x in P["tip"]],
                   suture_phi=round(P["shows"][0], 5), shows=[round(x, 5) for x in P["shows"]], sutureX=round(P["sutureX"], 5),
                   summit_back_phi=[round(x, 4) for x in LP["top"]], summit_crab=[round(float(x), 4) for x in LP["at"]],
                   groves=[dict(b0=round(g["b0"], 4), p0=round(g["p0"], 4), trees=g["trees"]) for g in GROVES],
                   band_edges=[[round(a, 4), round(b, 4)] for a, b in band_edges()]),
        copies=kinds, crush_lead=round(CRUSH_LEAD, 4),
    )


if __name__ == "__main__":
    import argparse
    import json

    ap = argparse.ArgumentParser()
    ap.add_argument("--out", help="archive dir: writes renders/islander_1to1.webp and metrics.json")
    ap.add_argument("--loft-rows", action="store_true", help="print the generated .loft data block")
    ap.add_argument("--write-loft", help="rewrite the generated block of this .loft file")
    ap.add_argument("--ssaa", type=int, default=2)
    args = ap.parse_args()
    if args.loft_rows:
        print(loft_rows())
    if args.write_loft:
        write_loft(args.write_loft)
    if args.out:
        path, timings, counts = render_turnaround(args.out, ssaa=args.ssaa)
        m = dict(render=path, ssaa=args.ssaa, panels=[dict(**a, **b) for a, b in zip(timings, counts)], plan=plan_metrics())
        with open(os.path.join(args.out, "metrics.json"), "w") as f:
            json.dump(m, f, indent=2)
        print(path)
