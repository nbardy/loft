#!/usr/bin/env python3
"""1-to-1 parametric port of the Reefback Titan's `bruiser` variant (examples/bosses/reefback_titan.ts).

The bruiser is the base crab with three slots chosen (reefback_titan.ts `variants.bruiser`):
  carapace/base.ts, legs/base.ts (banded, 4 pairs), claws/fiddler.ts `fiddlerAside`, face/brow.ts `brow` (stalk 0),
  back/terraces.ts (+ back/beacon.ts, back/lighthouse.ts gallery & gulls, lib/growth.ts sea growth).
Every `strand(...)` and `surface(...)` of those files is translated here with the same control points, girths,
aspects, squareness, tips and paint formulas, in crab coordinates (titan/numbers.ts: +x bow, +y up, +z the crab's
right; the body origin rides `ride` = 1.35 above the still water) and placed in the world at the end.

What is NOT a 1-to-1 port (rig.ts and the expression score are outside this study's file list):
  * the body/shell frames are the rest pose plus an explicit `lift`, `lean` and a simple Claw Crush blend (`claw_raise`
    = the wind-up posture p, `slam` = the strike progress q) instead of the rig's carriage solver;
  * the face reads the CAST's posing rest (face/brow.ts L78) or one named mood at full weight (`mood=`), not the score;
  * `alive(...)` idles keep the library's two-sine law (lively.ts) with a CPU hash for the seed phase.
Crisp ink edges (`edgeOf`, a screen derivative in TS) are fixed-width smoothsteps here (`cut`, widths per paint domain).
"""

from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "reefback_lineup"))
from wb_raster import INK, SurfGrid, build_strand, compute_grid_normals, through  # noqa: E402

TAU = 2.0 * math.pi
F32 = np.float32

# ---------------------------------------------------------------------------------------------------------------
# numbers.ts (S) with the bruiser's overrides: fiddler claws ask crusher 2.4, cutter 0.75, clawFat 0.6, crushRadius 4.4
# ---------------------------------------------------------------------------------------------------------------
RIDE, FLOOR = 1.35, -1.7
CARA = dict(frm=-1.6, to=5.0, width=4.1, height=1.25, rise=0.0)
LEG_ROOTS = [3.2, 2.0, 0.8, -0.4]
LEG_FEET = [(6.8, 8.2), (4.0, 9.6), (0.8, 9.9), (-2.6, 9.0)]
LEG_LENGTHS = (4.0, 3.8, 1.6)
PERIOD, SWAY = 3.2, 0.25
ATOLL = dict(cx=-2.0, cz=0.0, rx=4.3, rz=4.5, top=2.9, base=-1.75)
CRUSHER, CUTTER, CLAW_PALM, CLAW_FAT, ARM_LENGTHS = 2.4, 0.75, 2.9, 0.6, (2.5, 2.4)
CRUSH_CENTRE, CRUSH_RADIUS, CRUSH_COIL, CRUSH_RISE = (9.6, 5.6), 4.4, 3.0, 0.4
CRUSH_PERIOD = 22.0
AUDIENCE = (23.0, 27.0, 21.0)  # face/dandy.ts AUDIENCE: where the game camera stands (crab axes)

T_ = dict(  # numbers.ts `terraces`
    crown=0.7, rim=0.5, cap=dict(at=0.42, radius=0.55, drop=0.2, wander=0.05), cliff=1.0,
    outline=dict(bow=0.9, tail=1.1, lumps=0.025),
    plates=[(34, 30, 36, 0.43, 0.48), (158, 34, 38, 0.42, 0.5), (272, 30, 33, 0.44, 0.46),
            (96, 18, 15, 0.56, 0.32), (212, 20, 12, 0.6, 0.28), (330, 24, 17, 0.54, 0.34)],
    ledges=[(0.6, 0.07, 140, 28), (0.66, 0.06, 296, 22)], ribs=7, flute=0.12, tongue=0.07,
    point=dict(bearing=192, tip=8.4, half=1.15, top=0.8, low=0.3),
    beach=dict(bearing=164, span=15, sand=1.4, arch=0.7, cove=0.11),
    shelf=dict(bearing=122, reach=2.3, half=1.1), stacks=[(6.1, 126, 2.3, 0.72), (7.0, 121, 1.5, 0.5), (7.7, 117, 0.9, 0.36)],
    groves=[(0.26, -60, 5), (0.3, 40, 4)],
    light=dict(at=7.0, height=3.6, girth=(0.64, 0.46), crust=0.3, size=1.0, gulls=2, lean=0.24, rise=0.0, shutters=0.0),
)

# The brow face's CAST (face/brow.ts L76-93): posing rest, and each mood's named channels.
CAST_REST = dict(upper=1.0, lower=0.25, brow=0.42, slant=0.12, cock=1.0, pupil=0.3, pop=0.0, cheek=0.25, jaw=0.04, grit=0.0,
                 skew=0.0, whisk=0.05, perk=0.0, ship=0.0, disc=0.0, boat=0.0, shake=0.0)
CAST_MOODS = {
    "greedy": dict(upper=0.02, lower=0.05, brow=0.05, slant=-0.12, cock=0.2, pupil=0.2, pop=1, cheek=0, jaw=0.4, whisk=0.2, perk=1, ship=1),
    "straining": dict(upper=0.9, lower=0.9, brow=0.9, slant=0.6, cock=0.3, pupil=0.22, cheek=1, jaw=0, grit=1, whisk=-0.15, perk=-0.4, ship=1, shake=0.05),
    "gleeful": dict(upper=0.3, lower=0.9, brow=0.1, slant=-0.35, cock=0.5, pupil=0.34, pop=0.4, cheek=1, jaw=1, whisk=0.45, perk=0.7, ship=1),
    "furious": dict(upper=0.55, lower=0.3, brow=0.8, slant=0.9, cock=0, pupil=0.15, pop=0.3, cheek=0.5, jaw=0.92, whisk=0.15, perk=-1, disc=1),
    "wincing": dict(upper=1.0, lower=1.05, brow=0.3, slant=-0.8, cock=-0.6, pupil=0.24, cheek=1, jaw=0.3, skew=1, whisk=-0.6, perk=-0.7, disc=1),
    "gloating": dict(upper=0.95, lower=0.7, brow=0.35, slant=0.2, cock=1.4, pupil=0.3, cheek=0.9, jaw=0.25, whisk=0.35, perk=0.4, boat=1),
}

# face/brow.ts constants
HEAD = dict(across=0.68, up=1.6, down=1.72, out=1.2, back=0.56, rise=0.36, tilt=0.7, power=3.0, jawDrop=0.4)
RADII = dict(across=HEAD["across"] * 4.1, up=HEAD["up"] * 1.25, down=HEAD["down"] * 1.25, out=HEAD["out"] * 1.25)
EYES = [dict(tag="R", side=1, at=(1.2, 0.95), radius=0.85, cockBrow=0.3, cockLid=0.15, lag=0.0),
        dict(tag="L", side=-1, at=(1.15, 0.82), radius=0.72, cockBrow=-0.12, cockLid=-0.08, lag=0.14)]
SINK, POP, FACE_RIGHT, IRIS, GAZE_REACH = 0.38, 0.22, 0.27, 0.45, 0.45
LID_MIN, LID_SLANT, BROW_UP, BROW_DOWN = 0.25, 0.6, 0.15, 1.2
BROW = dict(span=(-0.9, 1.0), girth=(0.34, 0.2), depth=0.62)
LID_OVER = (1.07, 1.12)
MOUTH_TOP, MUZZLE = -0.95, -0.55

# claws/fiddler.ts constants
F_LEN, F_FAT = 3.6, 0.95
F_GIRTH = [(0, 0.55), (0.12, 0.85), (0.3, 1.0), (0.45, 0.95), (0.56, 0.7), (0.66, 0.42), (0.85, 0.28), (1, 0.1)]
F_SIDE = [(0, 0), (0.5, 0), (0.62, -0.4), (0.85, -0.42), (1, -0.2)]
F_IMPACT, F_HINGE, F_DACTYL, F_HINGE_OUT, F_DACTYL_WIDE = 0.1, 0.55, 0.5, 0.45, 1.1
ASIDE = dict(wrist=(-0.2, 1.2, 3.8), along=(-0.3, 0.92, 0.3), every=CRUSH_PERIOD / 2, wave_from=5.6)


# ---------------------------------------------------------------------------------------------------------------
# small math: the TS expression vocabulary on numpy
# ---------------------------------------------------------------------------------------------------------------
def ink(name):
    return INK[name]


def ss(e0, e1, x):
    """GLSL smoothstep that also takes reversed edges (TS `smoothstep(0.05, 0, d)` is a falling step)."""
    t = np.clip((np.asarray(x, dtype=F32) - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cut(x, at, w=0.004):
    """ink.ts `cut` / face_parts `crisp`: 1 above `at`. TS takes a 1-pixel screen derivative; here a fixed half-width."""
    return ss(at - w, at + w, x)


def sat(x):
    return np.clip(x, 0.0, 1.0)


def fract(x):
    return x - np.floor(x)


def mix(a, b, t):
    """mix on scalars or rgb rows: t broadcasts over the last axis when a or b is a colour."""
    a = np.asarray(a, dtype=F32)
    b = np.asarray(b, dtype=F32)
    t = np.asarray(t, dtype=F32)
    if ((a.ndim and a.shape[-1] == 3) or (b.ndim and b.shape[-1] == 3)) and t.ndim >= 1:
        t = t[..., None]
    return a + (b - a) * t


def mottle(m, v):
    """ink.ts `mottle`: dark brick blots over a surface's (m, v)."""
    a = np.sin(m * 23.0 + np.sin(v * 31.0) * 1.7)
    b = np.sin(v * 41.0 + np.sin(m * 17.0) * 1.3)
    return cut(a * b, 0.575, 0.02)


def chance(seed):
    """growth.ts `chance` / headland.ts `hash`: a number in [0, 1) from a seed."""
    x = math.sin(seed * 127.1 + 311.7) * 43758.5453
    return x - math.floor(x)


def alive(t, amount, seed, hz=0.23):
    """lively.ts `alive`: amount (0.62 sin(2 pi hz t + phi) + 0.38 sin(2 pi 1.618 hz t + 2.3 phi)), phi from the seed."""
    ph = chance(seed + 17.3) * TAU
    return amount * (0.62 * math.sin(t * hz * TAU + ph) + 0.38 * math.sin(t * hz * 1.618 * TAU + 2.3 * ph))


def swing(after, amount, hz=1.4, damping=0.25):
    if after < 0:
        return 0.0
    w = hz * TAU
    return amount * math.exp(-damping * w * after) * math.sin(after * w * math.sqrt(max(1 - damping * damping, 1e-4)))


def unit(v):
    v = np.asarray(v, dtype=F32)
    return v / max(float(np.linalg.norm(v)), 1e-6)


def unit_rows(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)


def rot_about(v, axis, ang):
    """Rodrigues: v turned `ang` radians about unit `axis` (right-handed)."""
    v = np.asarray(v, dtype=F32)
    k = unit(axis)
    c, s = math.cos(ang), math.sin(ang)
    return v * c + np.cross(k, v) * s + k * float(np.dot(k, v)) * (1 - c)


def monotone_keys(points):
    """curve.ts `keys` (default 'smooth' = monotone cubic Hermite with harmonic-mean tangents); returns f(m) on arrays."""
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    n = len(xs)

    def secant(i):
        return (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i])

    def tangent(i):
        if i == 0:
            return secant(0)
        if i == n - 1:
            return secant(n - 2)
        a, b = secant(i - 1), secant(i)
        return 0.0 if a * b <= 0 else 2 * a * b / (a + b)

    tans = [tangent(i) for i in range(n)]

    def f(m):
        m = np.clip(np.asarray(m, dtype=F32), xs[0], xs[-1])
        out = np.zeros_like(m)
        for k in range(n - 1):
            lo, hi = xs[k], xs[k + 1]
            sel = (m >= lo) & ((m <= hi) if k == n - 2 else (m < hi))
            h = hi - lo
            t = (m[sel] - lo) / h
            t2, t3 = t * t, t * t * t
            out[sel] = (2 * t3 - 3 * t2 + 1) * ys[k] + (t3 - 2 * t2 + t) * tans[k] * h + (-2 * t3 + 3 * t2) * ys[k + 1] + (t3 - t2) * tans[k + 1] * h
        return out

    return f


def key_linear(k, m):
    """fiddler.ts `keyAt`: piecewise linear (plain numbers)."""
    for i in range(1, len(k)):
        if m <= k[i][0]:
            a, va = k[i - 1]
            b, vb = k[i]
            return va + (m - a) / (b - a) * (vb - va)
    return k[-1][1]


def polyline(m, pts, knots):
    """limb.ts `polyline`: straight between joints, joint j at m = knots[j]."""
    m = np.clip(np.asarray(m, dtype=F32), 0.0, 1.0)
    P = np.asarray(pts, dtype=F32)
    out = np.repeat(P[:1], len(m), axis=0).astype(F32)
    for j in range(len(P) - 1):
        f = sat((m - knots[j]) / max(knots[j + 1] - knots[j], 1e-6))
        out = out + f[:, None] * (P[j + 1] - P[j])
    return out


def two_bone(root, target, a, b, bend):
    """limb.ts `twoBone`: the law of cosines, the knee on the `bend` side."""
    toward = target - root
    e = unit(toward)
    d = float(np.clip(np.linalg.norm(toward), max(abs(a - b), 1e-5), a + b))
    cos_a = float(np.clip((a * a + d * d - b * b) / (2 * a * d), -1, 1))
    sin_a = math.sqrt(max(1 - cos_a * cos_a, 0))
    n = unit(bend - e * float(np.dot(bend, e)))
    knee = root + (e * cos_a + n * sin_a) * a
    return knee, knee + unit(target - knee) * b


def chain(root, target, lengths, bend, foot=(0.0, -1.0, 0.0)):
    """limb.ts `chain`: joints and knots for two or three segments."""
    root, target, bend = (np.asarray(x, dtype=F32) for x in (root, target, bend))
    if len(lengths) == 2:
        knee, tip = two_bone(root, target, lengths[0], lengths[1], bend)
        joints = [root, knee, tip]
    else:
        ankle_t = target - unit(foot) * lengths[2]
        knee, ankle = two_bone(root, ankle_t, lengths[0], lengths[1], bend)
        joints = [root, knee, ankle, ankle + unit(target - ankle) * lengths[2]]
    total = sum(lengths)
    knots = [0.0]
    for i, l in enumerate(lengths):
        knots.append(1.0 if i == len(lengths) - 1 else (knots[i] * total + l) / total)
    return joints, knots


def tip(spec):
    """strand.ts `canonicalTip`: 'round' 0.05, 'point' 0.12 by default."""
    if spec == "round":
        return ("round", 0.05)
    if spec == "point":
        return ("point", 0.12)
    return spec


def strand(spine, girth, paint, along, around, aspect=1.0, squareness=2.0, tips=("round", "round"), up=(0, 1, 0), outline=0.05):
    """geom/strand.ts `strand` on wb_raster.build_strand (transported frames, superellipse section, tip laws)."""
    g = build_strand(spine, girth, paint, along=int(along), around=int(around), aspect_fn=aspect, squareness=squareness,
                     tips=(tip(tips[0]), tip(tips[1])), up=tuple(float(x) for x in up), outline=outline)
    g.crab_pos = g.pos.copy()
    g.crab_norm = g.norm.copy()
    return g


def spiral_line(length, curl, taper, girth, out, toward, twist=0.0):
    """geom/spiral.ts `spiralLine`: a tube on a flat equiangular spiral, in its own (out, toward, side) basis."""
    o = unit(out)
    w = unit(np.asarray(toward, dtype=F32) - o * float(np.dot(o, toward)))
    side = np.cross(o, w)
    k = math.log(taper) / max(curl, 1e-4)
    q = math.sqrt(1 + k * k)
    rho0 = length * k / (q * (taper - 1))

    def spine(m):
        g = 1 + m * (taper - 1)
        th = np.log(g) / k
        re, im = g * np.cos(th) - 1, g * np.sin(th)
        al = rho0 * (k * re + im) / q
        ac = rho0 * (k * im - re) / q
        return al[:, None] * o + ac[:, None] * w + side * (length * twist * m * m)[:, None]

    return spine, (lambda m: girth * (1 + m * (taper - 1))), side


def placed(spine_local, frame):
    """`place(..., rigid(frame))`: a local spine carried into a frame (o, x, y, z)."""
    o, x, y, z = frame
    return lambda m: (lambda P: o + P[:, :1] * x + P[:, 1:2] * y + P[:, 2:3] * z)(spine_local(m))


def spiral_tube(length, curl, taper, girth, out, toward, paint, frame, along=24, around=12, outline=0.03):
    """spiral.ts `spiralTube`: tips open / point 0.12, placed rigidly in `frame`."""
    sp, gi, side = spiral_line(length, curl, taper, girth, out, toward)
    o, x, y, z = frame
    up_w = x * side[0] + y * side[1] + z * side[2]
    return strand(placed(sp, frame), gi, paint, along, around, tips=("open", ("point", 0.12)), up=up_w, outline=outline)


def grid(P, U, V, paint, outline=0.05, centre=None, wrap_v=False, two_sided=False):
    """A `surface(u, v)` sampled at the given parameter rows/columns (U: (Nu,), V: (Nv,) or a full (Nu, Nv) array)."""
    P = np.asarray(P, dtype=F32)
    N = compute_grid_normals(P, wrap_v=wrap_v)
    if centre is not None:
        outward = P - np.asarray(centre, dtype=F32)
        if np.mean(np.sum(N * outward, axis=-1) < 0) > 0.5:
            N = -N
    UU, VV = (U, V) if np.ndim(U) == 2 else np.meshgrid(U, V, indexing="ij")
    g = SurfGrid(pos=P, norm=N, uv=np.stack([UU, VV], -1).astype(F32), paint_fn=paint, outline=outline, two_sided=two_sided)
    g.crab_pos, g.crab_norm = P.copy(), N.copy()
    return g


def lookup(g, u, v):
    """Crab-coordinate point and normal of a grid at (u, v) (nearest station): what a `draw.copies` paint reads as hit.p."""
    Us, Vs = g.uv[:, 0, 0], g.uv[0, :, 1]
    i = np.clip(np.searchsorted(Us, u), 0, len(Us) - 1)
    j = np.clip(np.searchsorted(Vs, v), 0, len(Vs) - 1)
    return g.crab_pos[i, j], g.crab_norm[i, j]


# ---------------------------------------------------------------------------------------------------------------
# the body frame (rig.ts, rest pose + explicit lift / lean / Claw Crush blend)
# ---------------------------------------------------------------------------------------------------------------
class Frame:
    def __init__(self, o, x, y, z):
        self.o, self.x, self.y, self.z = (np.asarray(a, dtype=F32) for a in (o, x, y, z))

    def local(self, p):
        p = np.asarray(p, dtype=F32)
        if p.ndim == 1:
            return self.o + self.x * p[0] + self.y * p[1] + self.z * p[2]
        return self.o + p[:, :1] * self.x + p[:, 1:2] * self.y + p[:, 2:3] * self.z

    def turned(self, d):
        return self.x * d[0] + self.y * d[1] + self.z * d[2]


def body_frame(lift, lean, p, q):
    """rig.ts L547-571: origin at ride + rise; pitch = lean * -0.12 about z (nose down for a positive lean).
    Claw Crush (rig.ts L509-513): the lean rears to -0.6 over the wind-up (p) and drives to 1 on the strike (q); the
    brace (numbers.ts stance.slam) sinks 0.35 and coils 0.45 back from the disc in the wind-up, reaches 0.6 toward it
    and settles 0.25 on the strike."""
    crush_lean = (-0.6 * p) * (1 - q) + 1.0 * q * p
    pitch = (lean + crush_lean) * -0.12
    toward = unit([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]])
    o = np.array([0.0, RIDE + lift, 0.0], dtype=F32)
    o = o + toward * (-0.45 * p * (1 - q) + 0.6 * q * p) + np.array([0, -0.35 * p * (1 - q) - 0.25 * q * p, 0], dtype=F32)
    x = np.array([math.cos(pitch), math.sin(pitch), 0.0], dtype=F32)
    y = np.array([-math.sin(pitch), math.cos(pitch), 0.0], dtype=F32)
    return Frame(o, x, y, [0.0, 0.0, 1.0])


# ---------------------------------------------------------------------------------------------------------------
# carapace/base.ts
# ---------------------------------------------------------------------------------------------------------------
def carapace(B):
    C = CARA
    pts = [[C["frm"], -0.1 + C["rise"], 0], [(C["frm"] + C["to"]) / 2, 0.15, 0], [C["to"], 0, 0]]

    def paint(m, v):
        s = np.sin(v * TAU)
        rim = 1 - cut(np.abs(s - (-0.15)), 0.035, 0.006)
        back = mix(ink("brick"), ink("brickDark"), mottle(m, v))
        return mix(mix(ink("cream"), back, cut(s, -0.2, 0.006)), ink("black"), rim)

    return [strand(lambda m: B.local(through(m, pts)), C["width"], paint, 40, 40, aspect=C["height"] / C["width"], squareness=2.3,
                   tips=(("round", 0.45), ("round", 0.4)), up=B.y, outline=0.07)]


# ---------------------------------------------------------------------------------------------------------------
# legs/base.ts `banded(rig, 4)`
# ---------------------------------------------------------------------------------------------------------------
SEGS = monotone_keys([(0, 1), (0.4, 0.85), (0.8, 0.5), (1, 0.18)])


def legs(B):
    out = []
    for s in (-1, 1):
        for i, x in enumerate(LEG_ROOTS):
            root = B.local([x, -0.1, s * CARA["width"] * 0.85])
            fx, fz = LEG_FEET[i]
            target = np.array([fx, FLOOR, s * fz], dtype=F32)  # walk.foot(k) at home (ground axes)
            joints, knots = chain(root, target, LEG_LENGTHS, B.y + B.z * (s * 0.4), foot=-B.y)
            kn = knots[1:3]

            def near(m, kn=kn):
                return np.minimum(np.minimum(np.abs(m - kn[0]), np.abs(m - kn[1])), 1.0)

            def girth(m, near=near):
                return SEGS(m) * 0.5 * (1 - ss(0.05, 0.0, near(m)) * 0.3)

            def paint(m, v, near=near):
                top = mix(ink("brick"), ink("brickDark"), mottle(m * 0.7, v))
                shell = mix(ink("cream"), top, cut(np.sin(v * TAU), -0.2, 0.01))
                nk = near(m)
                band = 1 - cut(nk, 0.028, 0.003)
                ring = 1 - cut(nk, 0.012, 0.003)
                tp = cut(m, 0.84, 0.003)
                c = mix(mix(mix(shell, ink("cream"), np.maximum(band, tp)), ink("black"), ring), ink("black"), cut(m, 0.98, 0.003))
                return c

            out.append(strand(lambda m, j=joints, k=knots: polyline(m, j, k), girth, paint, 64, 12, aspect=0.8,
                              tips=("round", ("point", 0.1)), up=B.y, outline=0.045))
    return out


# ---------------------------------------------------------------------------------------------------------------
# claws/fiddler.ts `fiddlerAside` (great claw) + claws/base.ts `cutterOf` (the small cutter)
# ---------------------------------------------------------------------------------------------------------------
def footprint_lead():
    """fiddler.ts `footprintLead`: centroid of the landed hand's footprint along the lane, from the wrist."""
    ln, fat = F_LEN * CRUSHER, F_FAT * CRUSHER
    s = 1 - F_IMPACT
    L, R = ln * s, fat / math.sqrt(s)
    ms = np.arange(48) / 47.0
    jx = ms * L
    jz = np.array([key_linear(F_SIDE, m) for m in ms]) * R
    jr = np.array([key_linear(F_GIRTH, m) for m in ms]) * R
    X, Z = np.meshgrid(np.arange(-R, L + R, 0.04), np.arange(-R, R, 0.04), indexing="ij")
    inside = np.zeros(X.shape, dtype=bool)
    for x0, z0, r in zip(jx, jz, jr):
        inside |= (X - x0) ** 2 + (Z - z0) ** 2 <= r * r
    return float(X[inside].mean())


def great_claw(B, t, p, q, wave, claw_open):
    I_accent = ink("accent")
    ln, fat = F_LEN * CRUSHER, F_FAT * CRUSHER
    arm_l = (1.12 * CRUSHER, 1.05 * CRUSHER)
    span = arm_l[0] + arm_l[1]
    up = np.array([0, 1, 0], dtype=F32)
    shoulder = B.local([CARA["to"] - 1.1, -0.1, CARA["width"] * 0.55])
    wrist_home = np.array([CARA["to"] + ASIDE["wrist"][0], ASIDE["wrist"][1], CARA["width"] * 0.55 + ASIDE["wrist"][2]], dtype=F32)
    drift = np.array([alive(t, 0.25, 41, 0.17), alive(t, 0.3, 42, 0.21), alive(t, 0.2, 43, 0.19)], dtype=F32)
    rest_w = B.local(wrist_home + np.array([0, 1.1, 0.8], dtype=F32) * wave + drift)
    # Claw Crush's lunge (rig.ts, not in this study's list): back `crushCoil` from the disc and up `crushRise` in the
    # wind-up; landed `crushLead` short of the disc's centre, palm just over the water. Held inside the arm's span.
    cc = np.array([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]], dtype=F32)
    lane = unit(np.array([cc[0] - rest_w[0], 0, cc[2] - rest_w[2]], dtype=F32))
    cocked = rest_w - lane * CRUSH_COIL * 0.5 + up * (CRUSH_RISE + 1.6)
    lead = footprint_lead()
    landed = np.array([cc[0] - lane[0] * lead, 1.05, cc[2] - lane[2] * lead], dtype=F32)
    w = rest_w + (cocked - rest_w) * p
    w = w + (landed - w) * (q * p)
    d = w - shoulder
    if np.linalg.norm(d) > 0.98 * span:
        w = shoulder + unit(d) * 0.98 * span
    toward = unit(np.array([cc[0] - w[0], 0, cc[2] - w[2]], dtype=F32))

    inBody = B.turned
    restA = unit(inBody(ASIDE["along"]) + inBody([0.1 * wave, 0.35 * wave, 0.75 * wave]))
    restN = inBody([0.7, 0, 0.7])
    backA, backN = unit(up * 0.8 - toward * 0.6), unit(up * 0.6 + toward * 0.8)
    hitA = unit(toward - up * 0.1)
    struck = q * p
    a = unit(restA + (backA - restA) * p)
    a = unit(a + (hitA - a) * struck)
    nRaw = restN + (backN - restN) * p
    nRaw = nRaw + (up - nRaw) * struck
    o = unit(np.cross(nRaw, a))
    nrm = np.cross(a, o)
    flight = math.sin(max(q, 0) * math.pi) * 0.16 * p * (1 - float(ss(1, 1.1, q)))
    lenK = 1 + flight
    widthK = max(lenK, 1e-3) ** -0.5
    L, R = lenK * ln, widthK * fat
    g_k, side_k = monotone_keys(F_GIRTH), monotone_keys(F_SIDE)

    joints, knots = chain(shoulder, w, arm_l, B.z + B.y * 0.6)

    def arm_paint(m, v):
        top = mix(ink("brick"), ink("cream"), cut(np.sin(v * TAU), -0.3, 0.01))
        return mix(top, ink("black"), 1 - cut(np.abs(m - knots[1]), 0.02, 0.003))

    arm = strand(lambda m: polyline(m, joints, knots), lambda m: fat * (0.4 - m * 0.12), arm_paint, 40, 14, tips=("round", "round"), up=B.y, outline=0.05)

    def hand_paint(m, v):
        ragged = 0.6 + np.sin(v * TAU * 3) * 0.03
        lines = (1 - cut(np.cos((v * 6 + m * 1.5) * math.pi), -0.93, 0.01)) * (1 - cut(m, 0.5, 0.003))
        body = mix(mix(I_accent, ink("cream"), cut(m - ragged, 0.0, 0.004)), ink("black"), lines)
        return mix(mix(body, ink("black"), cut(m, 0.96, 0.003)), ink("black"), 1 - cut(m, 0.025, 0.003))

    hand = strand(lambda m: w + a * (L * m)[:, None] + o * (side_k(m) * R)[:, None], lambda m: g_k(m) * R, hand_paint, 56, 28,
                  aspect=0.5, squareness=2.2, tips=(("round", 0.12), ("round", 0.04)), up=nrm, outline=0.06)

    gape = (0.12 + wave * 0.45) + (1.05 - (0.12 + wave * 0.45)) * p
    gape *= 1 - p * float(ss(0.55, 0.95, q))
    gape = gape + (F_DACTYL_WIDE - gape) * claw_open
    hinge_at = w + a * (L * F_HINGE) + o * (R * F_HINGE_OUT)
    ca, sa = math.cos(gape), math.sin(gape)
    hinged = (hinge_at, a * ca + o * sa, o * ca - a * sa, nrm)

    def dactyl_paint(m, v):
        return mix(mix(I_accent, ink("cream"), cut(m, 0.2, 0.003)), ink("black"), cut(m, 0.93, 0.003))

    dactyl = spiral_tube(L * F_DACTYL, 0.75, 0.22, R * 0.36, [1, 0, 0], [0, -1, 0], dactyl_paint, hinged, along=28, around=14, outline=0.05)
    return [arm, hand, dactyl], dict(wrist=w, span=span, lead=lead, gape=gape)


def cutter_claw(B, t):
    """claws/base.ts `cutterOf` with the fiddler's palm look, idle at rest (grabOn = 0)."""
    size = CUTTER
    ln, fat = CLAW_PALM * size, CLAW_FAT * size
    arm_l = tuple(l * (0.55 + 0.45 * size) for l in ARM_LENGTHS)
    rest = np.array([CARA["to"] + 1.0 * size, 0.4, -(CARA["width"] * 0.55 + 0.6 * size)], dtype=F32)
    idle = np.array([alive(t, 0.45, 21, 0.19), alive(t, 0.4, 22, 0.27), alive(t, 0.25, 23, 0.21)], dtype=F32)
    w = B.local(rest + idle)
    gape = 0.3 + max(alive(t, 1, 24, 0.3), 0) * 0.35
    shoulder = B.local([CARA["to"] - 1.1, -0.1, -CARA["width"] * 0.55])
    joints, knots = chain(shoulder, w, arm_l, -B.z + B.y * 0.5)
    elbow = joints[1]
    side = -1
    along = unit(unit(w - elbow) + B.z * (1.0 * -side * 0.55))

    def arm_paint(m, v):
        top = mix(ink("brick"), ink("brickDark"), mottle(m * 0.6, v))
        ring = 1 - cut(np.abs(m - knots[1]), 0.022, 0.003)
        return mix(mix(ink("cream"), top, cut(np.sin(v * TAU), -0.25, 0.01)), ink("black"), ring)

    arm = strand(lambda m: polyline(m, joints, knots), lambda m: fat * (0.42 - m * 0.1), arm_paint, 40, 14, up=B.y, outline=0.03)

    def palm_paint(m, v):
        return mix(mix(ink("brick"), ink("cream"), cut(-np.sin(v * TAU), 0.3, 0.01)), ink("black"), 1 - cut(m, 0.04, 0.003))

    palm_girth = lambda m: fat * (0.55 + np.sin(m * math.pi) * 0.3)
    palm = strand(lambda m: w + along * (ln * m)[:, None], palm_girth, palm_paint, 24, 20, aspect=0.62,
                  tips=(("round", 0.3), ("round", 0.3)), up=B.y, outline=0.03)

    # palm.frame(vec3(0.88, v, 0.35)): the point 0.35 of the way out at v, x the tangent, y outward at v, z = x cross y.
    T = along
    D = unit(B.y - T * float(np.dot(B.y, T)))
    S = np.cross(T, D)
    rx = float(palm_girth(np.array([0.88]))[0]) * math.sqrt(1 - ((0.88 - 0.7) / 0.3) ** 2)
    ry = rx * 0.62
    things = [arm, palm]
    for name, v, opens in (("fixed", 0.0, 0.35), ("dactyl", 0.5, 1.0)):
        c, s_ = math.cos(TAU * v), math.sin(TAU * v)
        fo = w + T * (ln * 0.88) + (S * rx * c + D * ry * s_) * 0.35
        fy = unit(S * c + D * s_)
        fz = np.cross(T, fy)
        ang = gape * opens
        frame = (fo, rot_about(T, fz, ang), rot_about(fy, fz, ang), fz)

        def fpaint(m, v):
            return mix(mix(ink("brick"), ink("cream"), cut(m, 0.56, 0.003)), ink("black"), cut(m, 0.965, 0.003))

        things.append(spiral_tube(ln * 0.95, 0.8, 0.16, fat * 0.44, [1, -0.15, 0], [0, -1, 0], fpaint, frame, outline=0.025))
    return things


# ---------------------------------------------------------------------------------------------------------------
# face/brow.ts (stalk 0) with lib/face_parts.ts
# ---------------------------------------------------------------------------------------------------------------
def ell(x, y, cx, cy, rx, ry):
    return np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)


def bump(d):
    return 1 - ss(0, 1, d)


def inked(d, w=0.012):
    return 1 - cut(d, 0, w)


def ink_line(d, wid, w=0.012):
    return 1 - cut(np.abs(d), wid, w)


def mouth_from(c):
    x0 = c["skew"] * -0.3

    def plate(s):
        hy = MOUTH_TOP + 0.1 + c["grit"] * 0.06
        return dict(hinge=(x0 + (0.34 + c["jaw"] * 0.8 - c["grit"] * 0.05) * s, hy),
                    tip=(x0 + (0.3 + c["jaw"] * 0.75 - c["grit"] * 0.08) * s + c["skew"] * -0.25, hy - 1.05 + c["grit"] * 0.08),
                    proud=0.2 + c["jaw"] * 0.25)

    return dict(x0=x0, wide=0.5 + c["jaw"] * 0.85 + c["skew"] * 0.15, tall=0.05 + c["jaw"] * 0.62, plates=(plate(-1), plate(1)))


def eye_from(c, e):
    over = BROW_UP + c["brow"] * (BROW_DOWN - BROW_UP) + c["cock"] * -e["cockBrow"]
    return dict(
        upper=min(max((c["upper"] + c["cock"] * -e["cockLid"]) * math.pi / 2, LID_MIN), math.pi),
        lower=min(max(c["lower"] * math.pi / 2, LID_MIN), math.pi),
        slant=c["slant"] * e["side"] * LID_SLANT,
        brow=(min(max(over + c["slant"] * 0.65, 0), 1.7), min(max(over - 0.08, 0), 1.5), min(max(over - c["slant"] * 0.3 + 0.12, 0), 1.5)),
        out=c["pop"] * POP)


def shell_out(X, Y):
    ys = Y / (RADII["down"] if Y < 0 else RADII["up"])
    return RADII["out"] * max(1 - abs(X / RADII["across"]) ** 3 - abs(ys) ** 3, 0) ** (1 / 3)


def face(B, t, c, audience):
    p = HEAD["power"]
    down = RADII["down"] + c["jaw"] * HEAD["jawDrop"]
    mouth = mouth_from(c)
    ct, st = math.cos(HEAD["tilt"]), math.sin(HEAD["tilt"])
    out = B.x * ct + B.y * st
    up_face = B.y * ct - B.x * st
    H_at = [CARA["to"] - HEAD["back"] * CARA["height"], HEAD["rise"] * CARA["height"], 0.0]
    fo, fx, fy, fz = B.local(H_at), -B.z, up_face, out

    def world(P):
        P = np.asarray(P, dtype=F32)
        if P.ndim == 1:
            return fo + fx * P[0] + fy * P[1] + fz * P[2]
        return fo + P[..., :1] * fx + P[..., 1:2] * fy + P[..., 2:3] * fz

    muzzleY = MUZZLE + c["whisk"] * 0.1
    cheekY = -0.6 + c["cheek"] * 0.3

    def mouth_edge(X, Y):
        y = Y + c["skew"] * 0.25 * (X - mouth["x0"])
        return ell(X, y, mouth["x0"], MOUTH_TOP - mouth["tall"], mouth["wide"], mouth["tall"]) - 1

    def relief(X, Y):
        ax = np.abs(X)
        sockets = sum(bump(ell(X, Y, -e["side"] * e["at"][0], e["at"][1], e["radius"] * 1.3, e["radius"] * 1.3)) * -0.18 for e in EYES)
        shelf = bump(np.abs(Y - 1.45) / 0.55) * (1 - ss(1.5, 2.3, ax)) * 0.2
        muzzle = bump(ell(X, Y, 0, muzzleY, 1.3, 0.62)) * 0.42
        cheeks = bump(ell(ax, Y, 1.75, cheekY, 0.8, 0.62)) * (0.1 + c["cheek"] * 0.3)
        cavity = ss(0.06, -0.15, mouth_edge(X, Y)) * (0.12 + c["jaw"] * 0.5)
        return sockets + shelf + muzzle + cheeks - cavity

    def face_of(u, v):
        x = -np.cos(u * math.pi)
        r = np.sin(u * math.pi)
        y = r * np.sin(v * TAU)
        z = r * np.cos(v * TAU)
        k = (np.abs(x) ** p + np.abs(y) ** p + np.abs(z) ** p + 1e-12) ** (-1 / p)
        ys, zs = y * k, z * k
        return x * k * RADII["across"], ys * np.where(ys < 0, down, RADII["up"]), zs, ss(0.05, 0.45, zs)

    def skin(X, Y, proud=0.0):
        tall = down if Y < 0 else RADII["up"]
        zs = max(1 - abs(X / RADII["across"]) ** p - abs(Y / tall) ** p, 0) ** (1 / p)
        rel = float(relief(np.array([X], dtype=F32), np.array([Y], dtype=F32))[0])
        return np.array([X, Y, zs * RADII["out"] + rel * float(ss(0.05, 0.45, zs)) + proud], dtype=F32)

    def head_paint(u, v):
        X, Y, zs, front = face_of(u, v)
        ax = np.abs(X)
        blots = mottle(X * 0.23 + 0.37, Y * 0.11 + 0.21) * np.maximum(ss(0.75, 1.0, ell(X, Y, 0, 0, 2.3, 2.0)), 1 - front)
        socket = np.zeros_like(X)
        for e in EYES:
            socket = np.maximum(socket, inked(ell(X, Y, -e["side"] * e["at"][0], e["at"][1], e["radius"] * 1.22, e["radius"] * 1.22) - 1))
        furrow = ink_line(ax - (0.1 + (Y - 0.9) * 0.12), 0.03) * (ss(0.9, 1.0, Y) * (1 - ss(1.45, 1.6, Y))) * float(ss(0.2, 0.6, c["slant"]))
        fold = ink_line(ell(ax, Y, 1.75, cheekY, 0.84, 0.66) - 1, 0.04 + c["cheek"] * 0.05) * cut(Y, cheekY + 0.1, 0.012) * (1 - cut(ax, 2.45, 0.012))
        nostril = inked(ell(ax, Y, 0.17, muzzleY + 0.5, 0.085, 0.05) - 1, 0.05)
        edge = mouth_edge(X, Y)
        in_mouth = inked(edge, 0.01)
        tongue = inked(ell(X, Y, mouth["x0"], MOUTH_TOP - mouth["tall"] * 1.5, mouth["wide"] * 0.62, mouth["tall"] * 0.62) - 1, 0.02)
        col = mix(mix(ink("brick"), ink("brickDark"), blots), ink("brickDark"), socket)
        col = mix(col, ink("black"), np.maximum(np.maximum(furrow, fold), nostril) * front)
        col = mix(col, mix(ink("maw"), ink("tongue"), tongue), in_mouth)
        return mix(col, ink("black"), ink_line(edge, 0.09, 0.01) * front)

    # dome: u even (80 cells, pole to pole), v crowded toward the face (72 cells, crowd 0.55), seam at the back.
    U = np.linspace(0, 1, 81, dtype=F32)
    S = np.linspace(0, 1, 73, dtype=F32)
    V = S - 0.5 + np.sin(S * TAU) * (0.55 / TAU)
    UU, VV = np.meshgrid(U, V, indexing="ij")
    X, Y, zs, front = face_of(UU, VV)
    P = world(np.stack([X, Y, zs * RADII["out"] + relief(X, Y) * front], -1))
    things = [grid(P, U, V, head_paint, outline=0.06, centre=fo, wrap_v=True)]

    # ---- the eyes ----
    front_d = unit(out + B.z * FACE_RIGHT)
    side_d = unit(np.cross(front_d, up_face))
    up_d = np.cross(side_d, front_d)
    aud = np.asarray(audience, dtype=F32)
    disc = np.array([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]], dtype=F32)
    eyes_info = {}
    for i, e in enumerate(EYES):
        q = eye_from(c, e)
        R = e["radius"]
        seat = [-e["side"] * e["at"][0], e["at"][1], shell_out(e["at"][0], e["at"][1]) - SINK * e["radius"]]
        tremble = side_d * (math.sin(t * TAU * 9 + i) * c["shake"]) + up_d * (math.sin(t * TAU * 11 + 2 * i) * c["shake"] * 0.5)
        centre = world(seat) + front_d * (q["out"] * R) + tremble
        look_at = aud + (disc - aud) * c["disc"]
        look = unit(look_at - centre)
        gx, gy = float(np.dot(look, side_d)), float(np.dot(look, up_d))
        kk = GAZE_REACH / max(math.hypot(gx, gy), GAZE_REACH)
        gx, gy = gx * kk, gy * kk
        pupil = c["pupil"]

        def eye_paint(m, v, gx=gx, gy=gy, pupil=pupil):
            z = m * 2 - 1
            r = np.sqrt(np.maximum(1 - z * z, 0))
            x, y = r * np.cos(v * TAU), r * np.sin(v * TAU)
            d = np.hypot(x - gx, y - gy)
            on_front = cut(m, 0.5, 0.002)
            iris = cut(IRIS - d, 0, 0.012) * on_front
            ring = (1 - cut(np.abs(d - IRIS), 0.045, 0.012)) * on_front
            dark = cut(pupil - d, 0, 0.012) * on_front
            glint = cut(pupil * 0.32 - np.hypot(x - (gx - pupil * 0.35), y - (gy + pupil * 0.45)), 0, 0.012) * on_front
            white = mix(mix(mix(mix(ink("cream"), ink("moss"), iris), ink("black"), ring), ink("black"), dark), ink("cream"), glint)
            return mix(ink("brickDark"), white, cut(m, 0.36, 0.004))

        things.append(strand(lambda m, centre=centre, R=R: centre + front_d * ((m - 0.5) * R * 2)[:, None], R, eye_paint, 18, 24,
                             tips=(("round", 0.5), ("round", 0.5)), up=up_d, outline=0.04))

        # lids (face_parts `lid`): spherical lunes hinged on the eye's corners, slanted with the brows.
        sl = q["slant"]
        h_side = side_d * math.cos(sl) + up_d * math.sin(sl)
        h_up = up_d * math.cos(sl) - side_d * math.sin(sl)
        for radius, angle, frm in ((R * LID_OVER[0], q["lower"], -1), (R * LID_OVER[1], q["upper"], 1)):
            Ul = np.linspace(0, 1, 11, dtype=F32)
            Vl = np.linspace(0, 1, 15, dtype=F32)
            UL, VL = np.meshgrid(Ul, Vl, indexing="ij")
            A_ = -0.4 + (angle + 0.4) * UL
            B_ = 0.1 + (math.pi - 0.2) * VL
            ring_at = h_up * (np.cos(A_) * frm)[..., None] + front_d * np.sin(A_)[..., None]
            Pl = centre + (h_side * np.cos(B_)[..., None] + ring_at * np.sin(B_)[..., None]) * radius

            def lid_paint(u, v, angle=angle):
                edge = (1 - u) * (angle + 0.4)
                return mix(ink("coral"), ink("black"), 1 - cut(edge, 0.2, 0.01))

            things.append(grid(Pl, Ul, Vl, lid_paint, outline=0.03, centre=centre, two_sided=True))

        # the brow (face_parts `hoodBrow`): a bar riding a sphere round the eye, its thick end by the nose.
        idle = alive(t, 0.04, 31 + i)
        over = [b + idle for b in q["brow"]]
        rad = R * LID_OVER[1] + BROW["girth"][0] * BROW["depth"] + 0.02
        span = (BROW["span"][0] * e["side"], BROW["span"][1] * e["side"])
        mid = (span[0] + span[1]) / 2

        def over_eye(along_, ov, centre=centre, rad=rad):
            return centre + ((up_d * math.cos(ov) + front_d * math.sin(ov)) * math.cos(along_) + side_d * math.sin(along_)) * rad

        ends = [over_eye(span[0], over[0]), over_eye(mid, over[1]), over_eye(span[1], over[2])]
        things.append(strand(lambda m, ends=ends: through(m, ends), lambda m: BROW["girth"][0] + (BROW["girth"][1] - BROW["girth"][0]) * m,
                             ink("brickDark"), 20, 12, aspect=BROW["depth"], squareness=2.5, tips=(("round", 0.14), ("round", 0.2)), up=front_d, outline=0.045))
        eyes_info[e["tag"]] = dict(centre=centre, gaze=(gx, gy))

    # ---- the mandibles (face_parts `tusk`) ----
    chew = max(math.sin(t * 2.1), 0) * 0.07
    gape = min(max(c["jaw"] + chew, 0), 1)
    for s in (-1, 1):
        pl = mouth["plates"][0 if s < 0 else 1]
        grind = math.sin(t * TAU * 7 + s) * c["grit"] * 0.03
        hinge = world(skin(pl["hinge"][0] + grind, pl["hinge"][1], 0.1))
        tip_ = world(skin(pl["tip"][0] + grind, pl["tip"][1], 0) + np.array([0, 0, pl["proud"] + c["jaw"] * 0.5], dtype=F32))
        bow = gape * 0.12

        def tusk_spine(m, hinge=hinge, tip_=tip_, bow=bow):
            return hinge + (tip_ - hinge) * m[:, None] + out * (bow * 4 * m * (1 - m))[:, None]

        def tusk_paint(m, v):
            return mix(ink("cream"), ink("black"), 1 - cut(m, 0.07, 0.004))

        things.append(strand(tusk_spine, lambda m, g=gape: 0.36 + ((0.3 + (0.17 - 0.3) * g) - 0.36) * m, tusk_paint, 12, 14, aspect=0.4, squareness=2.6,
                             tips=(("round", 0.1), ("round", 0.3)), up=out, outline=0.04))

    # ---- the handlebar moustache (face_parts `handlebar`: a spiralTube curl 1.9, taper 0.3) ----
    for s in (1, -1):
        root = world(skin(-s * 0.2, muzzleY - 0.12, 0.12))
        lift_ = c["whisk"] + c["cock"] * 0.12 * s + alive(t, 0.05, 61 + s) + math.sin(t * TAU * 9 + s) * c["shake"] * 1.5
        y_ = rot_about(up_face, out, lift_ * -s)
        z_ = rot_about(B.z, out, lift_ * -s)
        things.append(spiral_tube(1.75, 1.9, 0.3, 0.24, [0.25, -0.5, s], [0, 1, 0], ink("black"), (root, out, y_, z_), along=16, around=6, outline=0.03))

    # ---- the antennae: whips of constant bend from the crown ----
    w_ = TAU / PERIOD
    for s, long_, lag, seed in ((1, 5.4, 0.55, 71), (-1, 4.7, 0.7, 81)):
        root = world(skin(-s * 0.55, 1.85, -0.08))
        perk = min(max(c["perk"], -1.2), 1.2)

        def spine(m, s=s, long_=long_, lag=lag, seed=seed, root=root, perk=perk):
            late = m * lag
            al1 = np.array([alive(t - l, 0.07, seed) for l in late], dtype=F32)
            al2 = np.array([alive(t - l, 0.3, seed + 1) for l in late], dtype=F32)
            lean = -0.1 + perk * -0.3 + al1
            bend = 1.25 + perk * -0.6
            a = lean + bend * m
            back = (np.cos(lean) - np.cos(a)) / bend * long_
            rise = (np.sin(a) - np.sin(lean)) / bend * long_
            trail = (np.sin((t - late) * w_) - math.sin(t * w_)) * SWAY * 2.2 * m
            out_ = s * (m * 0.12 * long_ + m * m * 0.12 * long_) + trail + al2 * m * m + math.sin(t * TAU * 8 + s) * c["shake"] * m * 3
            return root + B.x * (-back)[:, None] + B.y * rise[:, None] + B.z * out_[:, None]

        def ant_paint(m, v):
            return mix(ink("brick"), ink("brickDark"), cut(np.sin(m * 38), 0.55, 0.02))

        things.append(strand(spine, lambda m: 0.22 + (0.05 - 0.22) * m, ant_paint, 28, 8, tips=("open", ("point", 0.1)), up=B.z, outline=0.035))
    return things, eyes_info


# ---------------------------------------------------------------------------------------------------------------
# back/terraces.ts (+ headland.ts helpers, beacon.ts, lighthouse.ts gallery & gulls, lib/growth.ts)
# ---------------------------------------------------------------------------------------------------------------
def rad(deg):
    return deg * math.pi / 180.0


A_R = (ATOLL["rx"] + ATOLL["rz"]) / 2
MID = (T_["outline"]["bow"] + T_["outline"]["tail"]) / 2
EGG = (T_["outline"]["tail"] - T_["outline"]["bow"]) / 2
POINT = dict(bearing=rad(T_["point"]["bearing"]), long=T_["point"]["tip"] / A_R, half=T_["point"]["half"] / A_R)
BEACH = dict(bearing=rad(T_["beach"]["bearing"]), long=T_["outline"]["tail"] + T_["beach"]["sand"] / A_R,
             half=math.sin(rad(T_["beach"]["span"])) * T_["outline"]["tail"] * 1.12)
SHELF = dict(bearing=rad(T_["shelf"]["bearing"]), long=MID + T_["shelf"]["reach"] / A_R, half=T_["shelf"]["half"] / A_R)
PLATES = [dict(root=rad(r), sweep=rad(sw), half=rad(h), tip=tp, thick=th) for r, sw, h, tp, th in T_["plates"]]
LIGHT_RHO = T_["light"]["at"] / A_R
WATER = -RIDE
RIM_Y = -0.15 * CARA["height"]
CROWN_Y = ATOLL["top"] + T_["crown"]
U_RIM = 0.74
SIGMA = [0, 0.1, 0.6, 0.75, 0.87, 1]


def polar(rho, bearing):
    return (ATOLL["cx"] + rho * ATOLL["rx"] * math.cos(bearing), ATOLL["cz"] + rho * ATOLL["rz"] * math.sin(bearing))


def turn_from(a, b):
    return (fract((a - b) / TAU + 0.5) - 0.5) * TAU


def stations(u, us, vs):
    y = vs[0]
    for i in range(1, len(vs)):
        y = y + sat((u - us[i - 1]) / (us[i] - us[i - 1])) * (vs[i] - vs[i - 1])
    return y


def cape(a, bearing, long_, half):
    c2 = np.maximum(np.cos(a - bearing), 0) ** 2
    return 1.0 / np.sqrt(np.sqrt(c2 * c2 / long_ ** 4 + (1 - c2) ** 2 / half ** 4))


def blend(wb, wa, wc, shell, beach, apron, capev):
    return mix(mix(mix(shell, beach, wb), apron, wa), capev, wc)


def cove_at(a):
    d = turn_from(a, BEACH["bearing"]) / (rad(T_["beach"]["span"]) * 1.15)
    k = sat(1 - d * d)
    return k * k


def rim_of(a):
    return MID - EGG * np.cos(a) + (np.sin(a * 3 + 1.1) + np.sin(a * 5 + 2.3) * 0.7) * T_["outline"]["lumps"] - cove_at(a) * T_["beach"]["cove"]


def sand_edge(a):
    return cape(a, BEACH["bearing"], BEACH["long"], BEACH["half"])


def point_out(a):
    return cape(a, POINT["bearing"], POINT["long"], POINT["half"])


def shelf_edge(a):
    return cape(a, SHELF["bearing"], SHELF["long"], SHELF["half"])


def cape_at(a):
    return ss(0, 0.06, point_out(a) - rim_of(a))


def apron_at(a):
    return ss(0, 0.06, shelf_edge(a) - rim_of(a))


def beach_at(a):
    return ss(0.01, 0.08, sand_edge(a) - rim_of(a))


def cap_of(a):
    return T_["cap"]["at"] + (np.sin(a * 2 + 0.7) + np.sin(a * 5 + 2.9) * 0.5) * (T_["cap"]["wander"] / 1.5)


def hull_r(G, a):
    c = cap_of(a)
    gc = np.minimum(G, c) / c
    t = sat((G - c) / (1 - c))
    return gc * T_["cap"]["radius"] + t * (1 - T_["cap"]["radius"])


def hull_h(G, a):
    c = cap_of(a)
    gc = np.minimum(G, c) / c
    t = sat((G - c) / (1 - c))
    return 1 - gc * gc * T_["cap"]["drop"] - np.maximum(t, 1e-6) ** T_["cliff"] * (1 - T_["cap"]["drop"])


def rim_at(a):
    return mix(WATER + T_["rim"], RIM_Y, ss(-0.55, 0.2, np.cos(a)))


def ledged(G, a):
    Gy = G
    for g, w, bearing, span in T_["ledges"]:
        held = Gy - w * sat((G - g) / w) + w * sat((G - g - w) / (1 - g - w))
        d = turn_from(a, rad(bearing)) / rad(span)
        Gy = mix(Gy, held, ss(1, 0.55, np.abs(d)))
    return Gy


def ledge_at(G, a):
    on = np.zeros_like(G)
    for g, w, bearing, span in T_["ledges"]:
        d = turn_from(a, rad(bearing)) / rad(span)
        on = np.maximum(on, ss(1, 0.7, np.abs(d)) * cut(G, g - 0.004, 0.002) * (1 - cut(G, g + w + 0.004, 0.002)))
    return on


def leaf(s):
    return np.maximum(1 - s, 1e-5) ** 0.45 * (1 + s * 0.6) / 1.03


def on_plate(P, G, a, least):
    s = np.maximum((1 - G) / (1 - P["tip"]), 0)
    d = turn_from(a, P["root"] - P["sweep"] * s)
    w = P["half"] * leaf(np.minimum(s, 1))
    return s, d / np.maximum(w, 1e-4), d / np.maximum(w, P["half"] * least)


def plate_out(G, a):
    tot = 0
    for P in PLATES:
        s, x, _ = on_plate(P, G, a, 0)
        across = np.sqrt(np.maximum(1 - x * x, 0)) * (1 + sat(x) * 0.35)
        tot = tot + across * np.sqrt(sat(1 - s * s)) * P["thick"]
    return tot


def cape_top(rho, a):
    s = rho * A_R * np.cos(a - POINT["bearing"])
    t = rho * A_R * np.sin(a - POINT["bearing"])
    frm = s - LIGHT_RHO * A_R
    mound = 1 - ss(0.35, 1.35, np.sqrt(frm * frm + t * t))
    root = 1 - ss(T_["outline"]["tail"] * A_R, T_["outline"]["tail"] * A_R + 1.3, s)
    across = (t / (POINT["half"] * A_R)) ** 2
    P_ = T_["point"]
    return WATER + (P_["low"] + mound * (P_["top"] - P_["low"]) + root * (T_["rim"] - P_["low"] - 0.1) - across * 0.18)


def island_point(u, v):
    """terraces.ts `islandPoint` (crab coordinates, riding the shell frame)."""
    u = np.asarray(u, dtype=F32)
    v = np.asarray(v, dtype=F32)
    G = np.minimum(u / U_RIM, 1)
    sigma = sat((u - U_RIM) / (1 - U_RIM))
    a = v * -TAU
    wb, wa, wc = beach_at(a), apron_at(a), cape_at(a)
    rim = rim_of(a)
    out = plate_out(G, a)
    hull_rho = hull_r(G, a) * rim + out * 0.9 / A_R
    hull_height = rim_at(a) + hull_h(ledged(G, a), a) * (CROWN_Y - rim_at(a)) + out * 0.4 + wb * T_["beach"]["arch"] * ss(0.7, 1, G)
    sand, ledge, tp = sand_edge(a), shelf_edge(a), point_out(a)

    def rho_at(k):
        return blend(wb, wa, wc, rim - [0.01, 0.035, 0.05, 0.06][k], [rim - 0.035, sand - 0.02, sand + 0.01, sand][k],
                     [rim, ledge - 0.03, ledge, ledge - 0.01][k], [rim + 0.04, tp - 0.05, tp, tp - 0.01][k])

    rho = stations(sigma, SIGMA, [hull_rho, rho_at(0), rho_at(1), rho_at(2), rho_at(3), np.zeros_like(u)])
    top = cape_top(rho, a)
    base = ATOLL["base"]
    one = np.ones_like(u)

    def y_at(k):
        shell = [rim_at(a) - 0.12, one * (WATER + 0.1), one * (WATER - 0.3), one * base][k]
        beach = one * [WATER + 0.5, WATER + 0.05, WATER - 0.25, base][k]
        apron = one * [WATER + 0.42, WATER + 0.2, WATER - 0.2, base][k]
        capev = [top, top, one * (WATER - 0.2), one * base][k]
        return blend(wb, wa, wc, shell, beach, apron, capev)

    y = stations(sigma, SIGMA, [hull_height, y_at(0), y_at(1), y_at(2), y_at(3), one * (base - 0.2)])
    return np.stack([ATOLL["cx"] + rho * ATOLL["rx"] * np.cos(a), y, ATOLL["cz"] + rho * ATOLL["rz"] * np.sin(a)], -1)


def island_paint(u, v):
    """terraces.ts `islandPaint`: turf cap, cream cliffs with dashed strata, brick plates with ribs, cream lips, flutes."""
    W = 0.003  # crisp edge half-width in G / x units
    G = np.minimum(u / U_RIM, 1)
    sigma = sat((u - U_RIM) / (1 - U_RIM))
    a = v * -TAU
    at_x, at_y, at_z, at_w = cape_at(a), apron_at(a), beach_at(a), cap_of(a)
    wb, wa, wc = cut(at_z, 0.5, 0.02), cut(at_y, 0.5, 0.02), cut(at_x, 0.5, 0.02)
    plates = [on_plate(P, G, a, 0.3) for P in PLATES]
    deep = [np.minimum(1 - np.abs(x), 1 - s) for s, x, _ in plates]
    deepF = [np.minimum(1 - np.abs(xl), np.minimum(s - 1, 1 + T_["flute"] / (1 - PLATES[k]["tip"]) - s)) for k, (s, _, xl) in enumerate(plates)]
    X = sum(x * (deep[k] >= 0) for k, (_, x, _) in enumerate(plates))
    XF = sum(xl * (deepF[k] >= 0) for k, (_, _, xl) in enumerate(plates))
    red = cut(np.max(deep, axis=0), 0, 0.01)
    flutes = cut(np.max(deepF, axis=0), 0, 0.01)

    def rib_line(x, width):
        return 1 - cut(np.abs(fract((x + 1) * (T_["ribs"] / 2)) - 0.5), width, 0.015)

    plate = mix(mix(mix(ink("brick"), ink("brickDark"), rib_line(X, 0.07) * (1 - cut(np.abs(X), 0.8, 0.01))), ink("cream"), cut(X, 0.78, 0.01) * (1 - cut(X, 0.93, 0.01))),
                ink("black"), cut(np.abs(X), 0.93, 0.01))
    h = hull_h(G, a)
    dash = cut(np.sin(a * 7 + h * 11) + np.sin(a * 17 + 1.3) * 0.6, -0.45, 0.02)
    strata = (1 - cut(np.abs(fract(h * 6.5 + np.sin(a * 3) * 0.12) - 0.5), 0.045, 0.01)) * cut(G, at_w + 0.06, W) * dash
    stone = mix(mix(ink("cream"), ink("stone"), 0.35), ink("bark"), np.maximum(strata * 0.8, flutes * rib_line(XF, 0.1) * 0.8))
    tongue = T_["tongue"] * (1 - cut(np.abs(XF), 0.6, 0.01)) * flutes
    turf_edge = at_w + np.sin(a * 23 + 0.4) * 0.008 + tongue
    is_turf = np.maximum(1 - cut(G, turf_edge, W), ledge_at(G, a))
    tuft = (1 - cut(np.abs(fract(a * 9 + G * 7) - 0.5), 0.02, 0.01)) * cut(np.sin(G * 61 + a * 13), 0.6, 0.02)
    turf = mix(ink("moss"), ink("mossDeep"), tuft)
    turf_line = 1 - cut(np.abs(G - turf_edge), 0.006, W)
    above = mix(mix(mix(stone, plate, red), turf, is_turf * (1 - red)), ink("black"), turf_line * (1 - red))

    dots = np.sin(v * 67 * TAU) * np.sin(sigma * 60)
    belly = mix(ink("black"), ink("brickDark"), cut(sigma, 0.03, W))
    sand_ink = mix(ink("bark"), mix(ink("cream"), ink("stone"), cut(dots, 0.93, 0.02)), cut(sigma, SIGMA[1], W))
    rock_strata = 1 - cut(np.abs(fract(sigma * 14 + np.sin(v * 40 * TAU) * 0.3) - 0.5), 0.06, 0.01)
    rock = mix(mix(ink("stone"), ink("bark"), rock_strata * 0.85), ink("bark"), cut(sigma, SIGMA[3] - 0.035, W))
    crust = mix(mix(ink("cream"), ink("stone"), cut(dots, 0.35, 0.02)), rock, cut(sigma, SIGMA[2] - 0.02, W))
    below = blend(wb, wa, wc, belly, sand_ink, rock, crust)
    return mix(above, below, cut(u, U_RIM + 0.002, W))


def site_at(u, v):
    """terraces.ts `siteAt`: the surface's point and outward normal by differences (crab coordinates)."""
    p = island_point(np.array([u]), np.array([v]))[0]
    e = 2e-3
    du = island_point(np.array([min(u + e, 1)]), np.array([v]))[0] - p
    dv = island_point(np.array([u]), np.array([v + e]))[0] - p
    c = np.cross(du, dv)
    l = float(np.linalg.norm(c)) or 1.0
    sign = 1 if c[0] * (p[0] - ATOLL["cx"]) + c[2] * (p[2] - ATOLL["cz"]) + c[1] * 2 >= 0 else -1
    return dict(at=p.astype(F32), out=(c / l * sign).astype(F32))


def v_at(bearing):
    return (((-bearing / TAU) % 1) + 1) % 1


def facing(G, bearing):
    return site_at(G * U_RIM, v_at(bearing))


def ashore(sigma, bearing):
    return site_at(U_RIM + sigma * (1 - U_RIM), v_at(bearing))


# ---- lib/growth.ts: the kit, plain numbers on the CPU ----
UP3 = np.array([0, 1, 0], dtype=F32)


def across(site):
    out = site["out"]
    level = math.hypot(out[0], out[2]) > 1e-3
    side = unit(np.cross(UP3, out)) if level else np.array([1, 0, 0], dtype=F32)
    return side, unit(np.cross(out, side))


def sprig(kind, a, b, ra, rb, lanes):
    return dict(kind=kind, a=np.asarray(a, dtype=F32), b=np.asarray(b, dtype=F32), ra=ra, rb=rb, lanes=lanes)


def g_barnacles(site, size, seed, count):
    side, rise = across(site)
    out = []
    for j in range(count):
        turn = TAU * (j / max(count - 1, 1) + 0.37 * chance(seed + j))
        far = 0 if j == 0 else size * (0.42 + 0.3 * chance(seed * 3 + j))
        r = size * (0.3 if j == 0 else 0.14 + 0.1 * chance(seed * 5 + j))
        root = site["at"] + side * (math.cos(turn) * far) + rise * (math.sin(turn) * far) + site["out"] * (-0.35 * r)
        lean = unit(site["out"] + UP3 * 0.45 + side * (0.5 * (chance(seed * 7 + j) - 0.5)) + rise * (0.5 * (chance(seed * 11 + j) - 0.5)))
        axis = unit([lean[0], max(lean[1], 0.12), lean[2]])
        out.append(sprig("barnacle", root, root + axis * (1.15 * r), r, 0.42 * r, (axis[0], axis[2])))
    return out


def g_mussels(site, size, seed, count):
    side, rise = across(site)
    out = []
    for j in range(count):
        f = 0 if count == 1 else j / (count - 1) * 2 - 1
        long_ = size * (0.36 + 0.12 * chance(seed + j)) * (1 - 0.25 * abs(f))
        way = unit(site["out"] + UP3 * 0.5 + side * (1.1 * f) + rise * (0.25 * (chance(seed * 3 + j) - 0.3)))
        root = site["at"] + side * (0.16 * size * f) + site["out"] * (-0.04 * size)
        out.append(sprig("mussel", root, root + way * long_, 0.07 * size, 0.3 * long_, (chance(seed * 13 + j), 0)))
    return out


def g_coral(site, size, seed):
    side, rise = across(site)
    stem = unit(site["out"] + UP3 * 0.7)
    top = site["at"] + stem * (0.42 * size)
    salt = chance(seed)
    tw = lambda frm, way, long_, ra, rb: sprig("coral", frm, frm + way * long_, ra, rb, (salt, 0))
    out = [tw(site["at"] + site["out"] * (-0.08 * size), stem, 0.5 * size, 0.13 * size, 0.105 * size)]
    for k in (-1, 0, 1):
        way = unit(stem + side * (0.85 * k + 0.3 * (chance(seed + k + 5) - 0.5)) + rise * (0.5 * (chance(seed + k + 9) - 0.5)))
        end = top + way * (size * (0.5 - 0.08 * abs(k)))
        out.append(tw(top, way, size * (0.5 - 0.08 * abs(k)), 0.1 * size, 0.085 * size))
        for q in (-1, 1):
            out.append(tw(end, unit(way + side * (0.55 * q) + UP3 * 0.35), size * (0.26 + 0.1 * chance(seed + k * 3 + q)), 0.075 * size, 0.095 * size))
    return out


def g_fan(site, size, seed):
    side, _ = across(site)
    stem = unit(site["out"] + UP3 * 0.9)
    salt = chance(seed)
    root = site["at"] + site["out"] * (-0.05 * size)
    out = []
    for k in (-2, -1, 0, 1, 2):
        lean = 0.42 * k + 0.1 * (chance(seed + k + 3) - 0.5)
        way = unit(stem + side * math.tan(lean))
        long_ = size * (0.95 - 0.09 * abs(k))
        fork = root + way * (0.6 * long_)
        out.append(sprig("fan", root, root + way * (0.62 * long_), 0.06 * size, 0.045 * size, (salt, 0)))
        for q in (-1, 1):
            w2 = unit(way + side * (0.32 * q))
            out.append(sprig("fan", fork, fork + w2 * (0.42 * long_), 0.048 * size, 0.036 * size, (salt, 0)))
    return out


def g_kelp(site, size, seed, strands):
    side, rise = across(site)
    out = []
    for j in range(strands):
        f = 0 if strands == 1 else j / (strands - 1) * 2 - 1
        long_ = size * (0.9 + 0.5 * chance(seed + j))
        salt = chance(seed * 3 + j)
        knots = [site["at"] + side * (size * (0.28 * f + 0.16 * math.sin(1.9 * k + 6 * salt) * (1 if k > 0 else 0))) + rise * (-(k / 3) * long_) + site["out"] * (0.04 * size * (k + 1)) for k in range(4)]
        for k in range(3):
            out.append(sprig("kelp", knots[k], knots[k + 1], size * (0.105 - 0.02 * k), size * (0.085 - 0.02 * k), (salt, 0)))
    return out


def sprout(m, site, size, seed):
    kind = m[0]
    if kind == "barnacles":
        return g_barnacles(site, size, seed, m[1])
    if kind == "mussels":
        return g_mussels(site, size, seed, m[1])
    if kind == "coral":
        return g_coral(site, size, seed)
    if kind == "fan":
        return g_fan(site, size, seed)
    if kind == "kelp":
        return g_kelp(site, size, seed, m[1])
    raise ValueError(kind)


RECIPES = {
    "seam": [(("barnacles", 6), 1, 0.55, 1.1, "middle"), (("mussels", 5), 1, 0.45, 1.1, "middle"), (("coral",), 1, 0.35, 0.85, "high"), (("kelp", 3), 1, 0.3, 1.2, "low")],
    "reef": [(("coral",), 1, 0.4, 0.9, "middle"), (("fan",), 1, 0.5, 1.1, "high"), (("mussels", 5), 1, 0.35, 0.9, "low"), (("barnacles", 4), 1, 0.7, 0.8, "middle")],
    "crust": [(("barnacles", 6), 2, 0.6, 1.05, "middle"), (("mussels", 3), 1, 0.3, 0.8, "low")],
    "bead": [(("barnacles", 4), 1, 0, 1.1, "middle")],
}
SITS = dict(low=-0.45, middle=0.0, high=0.4)


def cluster(recipe, site, size, seed):
    side, rise = across(site)
    out = []
    for i, (motif, many, spread, psize, sits) in enumerate(RECIPES[recipe]):
        for j in range(max(1, round(many))):
            s = seed * 17 + i * 5 + j * 3
            turn = TAU * chance(s)
            far = spread * size * (0.5 + 0.5 * chance(s + 1))
            at = site["at"] + side * (math.cos(turn) * far) + rise * (math.sin(turn) * far * 0.6 + SITS[sits] * size * spread * 1.6)
            out += sprout(motif, dict(at=at, out=site["out"]), size * psize * (0.85 + 0.3 * chance(s + 2)), s)
    return out


def run(curve, recipe, clusters, size, seed, thin=0.55, crowd=1.7, rests=1):
    gaps = []
    for g in range(rests):
        frm = 0.25 + (0.75 * (g + 0.3 * chance(seed + g))) / rests
        gaps.append((frm, frm + 0.1 + 0.1 * chance(seed + g + 7)))
    out = []
    for k in range(clusters):
        even = 0 if clusters == 1 else (k + 0.35 * (chance(seed * 3 + k) - 0.5)) / (clusters - 1)
        raw = min(max(even, 0), 1) ** crowd
        gap = next((gp for gp in gaps if gp[0] < raw < gp[1]), None)
        t = raw if gap is None else gap[0] - 0.02 * k
        out += cluster(recipe, curve(max(t, 0)), size * (1 - thin * t), seed * 31 + k)
    return out


def growth_paint(kind, lanes):
    """growth.ts `growthPaints` (+ headland.ts crown/rock, terraces trunk): flat inks with key lines, from hit.p / normal."""
    if kind == "barnacle":
        axis = np.array([lanes[0], math.sqrt(max(1 - lanes[0] ** 2 - lanes[1] ** 2, 0)), lanes[1]], dtype=F32)

        def f(p, n):
            fac = n @ axis
            ridge = (1 - cut(np.abs(np.sin((p[:, 0] + p[:, 2] + p[:, 1] * 0.4) * 30)), 0.3, 0.05)) * (1 - cut(fac, 0.55, 0.03))
            return mix(mix(ink("cream"), ink("stone"), ridge), ink("bark"), cut(fac, 0.9, 0.03))
        return f
    if kind == "mussel":
        return lambda p, n: mix(ink("mussel"), ink("cream"), (1 - cut(np.abs(np.sin((p[:, 1] + p[:, 0] * 0.5) * 21 + lanes[0] * 6.3)), 0.16, 0.04)) * 0.75)
    if kind == "coral":
        return lambda p, n: mix(ink("coral"), ink("cream"), cut(np.sin(p[:, 0] * 9) * np.sin(p[:, 1] * 9 + 1) * np.sin(p[:, 2] * 9 + 2), 0.33, 0.03))
    if kind == "fan":
        return lambda p, n: np.broadcast_to(ink("coralDeep"), p.shape)
    if kind == "kelp":
        return lambda p, n: np.broadcast_to(mix(ink("kelp"), ink("mossDeep"), float(cut(math.cos(lanes[0] * 40), 0.2, 0.01))), p.shape)
    if kind == "trunk":
        return lambda p, n: np.broadcast_to(ink("bark"), p.shape)
    if kind == "crown":
        dark = 1.0 if chance(lanes[0] * 3.1 + 7.7) >= 0.5 else 0.0  # step(0.5, hash3(id))

        def f(p, n):
            swirl = np.sin(p[:, 0] * 2.5 + np.sin(p[:, 1] * 3) * 1.5) + np.sin(p[:, 2] * 2.5 + np.sin(p[:, 0] * 2.2) * 1.5)
            return mix(ink("mossDeep"), ink("black"), (1 - cut(np.abs(np.sin(swirl * 2.2)), 0.12, 0.03)) * dark)
        return f
    if kind == "rock":
        mark = lanes[1]
        return lambda p, n: mix(mix(ink("stone"), ink("bark"), 1 - cut(np.abs(np.sin(p[:, 1] * 9 + np.sin(p[:, 0] * 5) * 1.2)), 0.2, 0.03)), ink("bark"),
                                1 - cut(p[:, 1] - mark, 0.3, 0.03))
    raise ValueError(kind)


def rounded_cone(sp, frame, outline=0.025):
    """`draw.copies` kind "cone": a rounded cone from a (radius ra) to b (radius rb), hemispherical ends. Swept as a strand
    whose round tips have exactly the end radii as their lengths, so each end closes as a hemisphere."""
    a, b, ra, rb = sp["a"], sp["b"], sp["ra"], sp["rb"]
    d = b - a
    L = float(np.linalg.norm(d))
    ax = d / L if L > 1e-6 else np.array([0, 1, 0], dtype=F32)
    A_ = a - ax * ra
    Lt = L + ra + rb
    up = np.array([1, 0, 0], dtype=F32) if abs(ax[1]) > 0.9 else UP3

    def girth(u):
        s = u * Lt - ra
        return ra + (rb - ra) * sat(s / max(L, 1e-6))

    paint_p = growth_paint(sp["kind"], sp["lanes"])
    holder = {}

    def paint(u, v):
        p, n = lookup(holder["g"], u, v)
        return paint_p(p, n)

    # Swept in crab coordinates (what the copies' paint reads as hit.p), then carried by the shell frame.
    g = strand(lambda u: A_ + ax * (u * Lt)[:, None], girth, paint, 8, 8,
               tips=(("round", ra / Lt), ("round", rb / Lt)), up=up, outline=outline)
    g.pos = frame.local(g.pos.reshape(-1, 3)).reshape(g.pos.shape).astype(F32)
    g.norm = (g.norm[..., :1] * frame.x + g.norm[..., 1:2] * frame.y + g.norm[..., 2:3] * frame.z).astype(F32)
    holder["g"] = g
    return g


def terraces(Sh, t):
    """The bruiser's back, in crab coordinates carried by the shell frame `Sh`."""
    things = []
    # the island surface: rows ROW_RIM = 30 of 46 to the rim, the rest for the shore; 144 columns even in bearing.
    S_ = np.linspace(0, 1, 47, dtype=F32)
    U = stations(S_, [0, 30 / 46, 1], [0.0, U_RIM, 1.0]).astype(F32)
    V = np.linspace(0, 1, 145, dtype=F32)
    UU, VV = np.meshgrid(U, V, indexing="ij")
    P = island_point(UU, VV)
    centre = Sh.local([ATOLL["cx"], 0.5, ATOLL["cz"]])
    things.append(grid(Sh.local(P.reshape(-1, 3)).reshape(P.shape), U, V, island_paint, outline=0.06, centre=centre, wrap_v=True))

    # growth (terraces.ts L289-308)
    Pb = POINT["bearing"]
    lf = polar(LIGHT_RHO, Pb)
    mound_y = float(cape_top(np.array([LIGHT_RHO]), np.array([Pb]))[0])
    mound = dict(at=np.array([lf[0], mound_y, lf[1]], dtype=F32), out=UP3)

    def on_mound(far, toward, drop):
        return dict(at=np.array([mound["at"][0] + math.cos(toward) * far, mound_y - drop, mound["at"][2] + math.sin(toward) * far], dtype=F32),
                    out=unit([math.cos(toward) * 0.7, 0.7, math.sin(toward) * 0.7]))

    G0 = T_["light"]["girth"][0]
    broad0, broad1, broad2, blade0, blade1, blade2 = PLATES

    def seam(frm, to, high):
        def curve(tt):
            G = 0.985 - tt * (0.985 - high)
            s = max((1 - G) / (1 - (frm["tip"] + to["tip"]) / 2), 0)
            gap = ((to["root"] - frm["root"]) % TAU + TAU) % TAU
            middle = frm["root"] + gap / 2 - (frm["sweep"] + to["sweep"]) / 2 * s
            return facing(G, middle)
        return curve

    def tip_of(P_):
        return facing(P_["tip"] + 0.03, P_["root"] - P_["sweep"] * 0.94)

    growth = []
    for k in range(3):
        growth += cluster("crust", on_mound(G0 * 1.2, Pb + 0.4 + k * 2.1, 0.12), 1.15 if k == 0 else 0.85, 500 + k)
    growth += cluster("seam", on_mound(1.3, Pb - 0.9, 0.42), 1.3, 510)
    growth += run(seam(broad0, blade0, 0.62), "seam", 2, 1.35, 21, rests=0)
    growth += run(seam(blade0, broad1, 0.66), "seam", 2, 1.2, 22, thin=0.6, rests=0)
    growth += run(seam(blade1, broad2, 0.68), "seam", 1, 1.05, 23)
    growth += run(seam(broad2, blade2, 0.66), "seam", 1, 1.15, 24)
    growth += cluster("reef", ashore(0.35, rad(T_["shelf"]["bearing"] + 9)), 1.2, 30)
    for g_, P_ in enumerate((broad0, broad1, broad2)):
        growth += cluster("bead", tip_of(P_), 0.85, 40 + g_)

    # trees: two groves (headland.ts `broadleaf`: a leaning trunk and three crown blobs)
    trees = []
    for g_, (G, bearing, count) in enumerate(T_["groves"]):
        for k in range(count):
            turn = k / count * TAU + g_
            far = 0 if k == 0 else 0.085
            foot = facing(max(G + far * math.cos(turn), 0.04), rad(bearing) + far * 5.5 * math.sin(turn) / max(G * 4, 0.6))["at"]
            h = 1.15 + 0.4 * chance(g_ * 7 + k)
            salt = 40 + g_ * 10 + k
            lean = (0.25 * (chance(salt) - 0.5), 0.25 * (chance(salt + 1) - 0.5))
            top = foot + np.array([lean[0] * h, h, lean[1] * h], dtype=F32)
            trees.append(sprig("trunk", foot + np.array([0, -0.3, 0], dtype=F32), top, 0.16, 0.1, (salt, 0)))
            for j, (dx, dy, dz, r) in enumerate(((0, 0.35, 0, 0.75), (0.45, 0.05, 0.3, 0.55), (-0.4, 0.1, -0.35, 0.6))):
                c_ = top + np.array([dx, dy, dz], dtype=F32)
                trees.append(sprig("crown", c_, c_ + np.array([0, 0.01, 0], dtype=F32), r * h * 0.45, r * h * 0.45, (salt * 3 + j, 0)))

    # stacks on the shelf and boulders on the sand
    rocks = []
    for k, (r, bearing, tall, girth) in enumerate(T_["stacks"]):
        x, z = polar(r / A_R, rad(bearing))
        lean = 0.16 * (chance(200 + k) - 0.5)
        rocks.append(sprig("rock", [x, ATOLL["base"] - 0.3, z], [x + lean, WATER + tall, z - lean], girth, girth * 0.42, (200 + k, WATER)))
    for k, f in enumerate((0.3, 0.72)):
        p_ = ashore(0.42, rad(T_["beach"]["bearing"] + T_["beach"]["span"] * (2 * f - 1) * 0.7))["at"]
        s = 0.2 + 0.07 * k
        rocks.append(sprig("rock", p_, p_ + np.array([0.05, 0.1, 0], dtype=F32), s, s * 0.8, (230 + k, float(p_[1]) - s)))

    for sp in growth:
        things.append(rounded_cone(sp, Sh, outline=0.018))
    for sp in trees:
        things.append(rounded_cone(sp, Sh, outline=0.035))
    for sp in rocks:
        things.append(rounded_cone(sp, Sh, outline=0.04))

    things += beacon(Sh, t, foot=[mound["at"][0], mound_y - 0.3, mound["at"][2]], out=(math.cos(Pb), math.sin(Pb)))
    return things, dict(growth=len(growth), trees=len(trees) // 4, rocks=len(rocks), mound=mound["at"],
                        sprigs=growth + trees + rocks, beacon_foot=[float(mound["at"][0]), mound_y - 0.3, float(mound["at"][2])],
                        beacon_out=(math.cos(Pb), math.sin(Pb)))


def mortar(m, v, courses, around):
    """lighthouse.ts `mortar`: brick courses with staggered joints."""
    course = 1 - cut(np.abs(fract(m * courses) - 0.5), 0.06, 0.012)
    joint = (1 - cut(np.abs(fract(v * around + np.floor(m * courses) * 0.5) - 0.5), 0.06, 0.012)) * 0.7
    return np.maximum(course, joint)


def beacon(Sh, t, foot, out):
    """back/beacon.ts `beaconOn` with the terraces' light (lean 0.24, rise 0: no neck, shutters 0: shut)."""
    L_ = T_["light"]
    k, H = L_["size"], L_["height"]
    g0, g1 = L_["girth"]
    rock = alive(t, 0.012, 51)
    along = np.array([out[0], 0, out[1]], dtype=F32)
    lean = L_["lean"] + rock
    dr = unit(UP3 + along * lean)
    side = unit(np.cross(dr, along))
    hinge = unit(np.cross(side, dr))
    base = np.asarray(foot, dtype=F32)
    at = lambda m: base + dr * (H * m)
    things = []

    def tower_paint(m, v):
        turn = v * TAU
        tide = L_["crust"] + np.sin(turn * 3 + 1) * 0.045 + np.sin(turn * 7) * 0.028
        brick = mix(ink("accent"), ink("cream"), mortar(m, v, 12, 8) * 0.8)
        band = cut(m, 0.84, 0.003) * (1 - cut(m, 0.9, 0.003))
        win = (1 - cut(np.abs(v - 0.3), 0.03, 0.004)) * (cut(np.abs(fract(m * 3) - 0.5), 0.36, 0.01) * (cut(m, 0.4, 0.003) * (1 - cut(m, 0.84, 0.003))))
        clean = mix(mix(brick, ink("cream"), band), ink("black"), win)
        cell = np.sin(m * 52) * np.sin(turn * 7 + m * 9)
        crust = mix(mix(ink("cream"), ink("stone"), cut(cell, 0.3, 0.03)), ink("bark"), cut(cell, 0.78, 0.03))
        tongue = (0.05 + (1 + np.sin(turn * 5 + 2)) * 0.05) * cut(np.sin(turn * 9 + np.sin(turn * 2) * 1.3), 0.25, 0.03)
        kelp = cut(m, tide - tongue, 0.004) * (1 - cut(m, tide, 0.004))
        line = 1 - cut(np.abs(m - tide), 0.006, 0.003)
        return mix(mix(mix(crust, ink("kelp"), kelp), clean, cut(m, tide, 0.004)), ink("black"), line)

    things.append(strand(lambda m: Sh.local(base + dr * (H * m)[:, None]),
                         lambda m: g0 + (g1 - g0) * m + 0.13 * g0 * (1 - ss(0, L_["crust"], m)), tower_paint, 20, 20,
                         tips=(("round", 0.05), "open"), up=Sh.turned([1, 0, 0]), outline=0.05))

    # the lantern room: a sill, glass in black mullions, a black roof swelling over the eaves, drawn up to a finial
    LANTERN, GLASS, glassR = 1.5 * k, 0.5, 0.5 * k

    def profile(m):
        roof = sat(m * (1 / (1 - GLASS)) - GLASS / (1 - GLASS))
        dome = np.maximum(np.cos(np.minimum(roof * 1.3, 1) * math.pi / 2), 1e-5) ** 0.7
        ball = 0.2 * np.maximum(1 - np.abs(roof - 0.88) * 9, 0)
        return mix(glassR, glassR * 1.25 * np.maximum(dome, 0.06 + ball), ss(GLASS - 0.012, GLASS + 0.012, m))

    def lantern_paint(m, v):
        glass = mix(ink("cream"), ink("black"), 1 - cut(np.abs(fract(v * 8) - 0.5), 0.09, 0.01))
        sill = 1 - cut(m, 0.07, 0.004)
        ribbed = (1 - cut(np.abs(fract(v * 8) - 0.5), 0.06, 0.01)) * (cut(m, GLASS + 0.02, 0.004) * (1 - cut(m, GLASS + 0.36, 0.004)))
        return mix(mix(glass, ink("black"), np.maximum(sill, cut(m, GLASS - 0.03, 0.004))), ink("stone"), np.maximum(ribbed, cut(m, GLASS + 0.4, 0.004)))

    lantern_foot = at(0.985)
    things.append(strand(lambda m: Sh.local(lantern_foot + dr * (m * LANTERN)[:, None]), profile, lantern_paint, 14 * 2, 18,
                         tips=(("round", 0.05), ("round", 0.5)), up=Sh.turned([1, 0, 0]), outline=0.035))

    # the shutters: shut, each board hangs over the glass on either side, joined through the roof
    swing_by = 1.9 * L_["shutters"]
    eaves = lantern_foot + dr * (LANTERN * GLASS)
    board = LANTERN * GLASS * 0.92
    hinge_at = lambda s: eaves + side * (s * (glassR + 0.05 * k))
    tip_at = lambda s: hinge_at(s) + (dr * -math.cos(swing_by) + side * (math.sin(swing_by) * s)) * board
    KN = [0, 0.36, 0.5, 0.64, 1]
    pts = [tip_at(-1), hinge_at(-1), eaves, hinge_at(1), tip_at(1)]
    on_board = lambda m: ss(0.135, 0.15, np.abs(m - 0.5))
    things.append(strand(lambda m: Sh.local(polyline(m, pts, KN)), lambda m: 0.02 * k + (0.045 * k - 0.02 * k) * on_board(m),
                         lambda m, v: mix(ink("bark"), ink("stone"), (1 - cut(np.abs(fract(np.minimum(m, 1 - m) * 14) - 0.5), 0.2, 0.02)) * 0.8), 24, 8,
                         aspect=lambda m: 1 + (7.5 - 1) * on_board(m), squareness=5.0, tips=("round", "round"), up=Sh.turned(hinge), outline=0.02))

    # the gallery (lighthouse.ts `galleryRound`, k = 0.6 * size): a cream ring with black rails
    top_g, radius_g, kg = at(0.93), g1 + 0.2 * k, 0.6 * k
    things.append(strand(lambda m: Sh.local(top_g + np.stack([np.cos(m * TAU) * radius_g, 0 * m, np.sin(m * TAU) * radius_g], -1)), 0.13 * kg,
                         lambda m, v: mix(ink("cream"), ink("black"), cut(np.abs(fract(m * 18) - 0.5), 0.38, 0.01)), 48, 8, aspect=1.6,
                         tips=("round", "round"), up=Sh.y, outline=0.025))

    # the gulls (lighthouse.ts `gullsRound`, k = 0.62 * size): cream Vs with black tips, wheeling round the lantern
    gtop = lantern_foot + dr * LANTERN
    kq = k * 0.62
    for i in range(L_["gulls"]):
        turn = t * (0.42 if i % 2 == 0 else -0.33) + i * 1.3
        rho = (2.2 + 0.55 * i) * kq
        ctr = gtop + np.array([0, (0.9 + 0.45 * i) * kq, 0], dtype=F32)
        body = ctr + np.array([math.cos(turn) * rho, math.sin(t * 0.7 + i) * 0.35 * kq, math.sin(turn) * rho], dtype=F32)
        radial = np.array([math.cos(turn), 0, math.sin(turn)], dtype=F32)
        flap = math.sin(t * (6.5 + 0.7 * i) + i * 2.1)
        tip_up = np.array([0, 0.18 * kq + flap * 0.26 * kq, 0], dtype=F32)
        gp = [body + radial * (-0.55 * kq) + tip_up, body + radial * (-0.2 * kq), body, body + radial * (0.2 * kq), body + radial * (0.55 * kq) + tip_up]
        things.append(strand(lambda m, gp=gp: Sh.local(through(m, gp)), lambda m: 0.085 * kq * (1 - np.abs(m * 2 - 1) * 0.55),
                             lambda m, v: mix(ink("cream"), ink("black"), cut(np.abs(m * 2 - 1), 0.72, 0.01)), 12, 6,
                             tips=(("point", 0.2), ("point", 0.2)), up=Sh.y, outline=0.012))
    return things


# ---------------------------------------------------------------------------------------------------------------
# the whole crab
# ---------------------------------------------------------------------------------------------------------------
def channels(mood=None):
    c = dict(CAST_REST)
    if mood is not None:
        c.update(CAST_MOODS[mood])
    return {k: float(v) for k, v in c.items()}


def _place(g, R, off):
    g.pos = (g.pos @ R.T + off).astype(F32)
    g.norm = (g.norm @ R.T).astype(F32)
    return g


def build_bruiser_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0, slam=0.0,
                        mood=None, audience=None, info=None):
    """Every surface and strand of the bruiser as wb_raster SurfGrids in world coordinates.

    origin_xz / yaw: where the crab stands on the water and its heading (radians, about +y, from +x toward -z).
    t: the clock its idles, chewing, antennae and gulls read.  lift / lean: the body's rise and pitch (rig.ts units).
    claw_raise: Claw Crush's wind-up posture p (the great claw thrown back, the body reared).  slam: the strike's
    progress q (the hand laid flat on the disc at 1).  claw_open: the dactyl's gape toward wide open (fiddler.ts).
    mood: one of face/brow.ts's moods at full weight (greedy, straining, gleeful, furious, wincing, gloating); None
    poses (the CAST's rest).  audience: where the eyes look (crab ground axes; default the game camera, dandy.ts).
    info: an optional dict filled with counts and the rig's derived numbers.
    """
    p = max(float(claw_raise), 1.0 if slam > 0 else 0.0)
    q = float(slam)
    B = body_frame(lift, lean, p, q)
    c = channels(mood)
    # The banner's display wave (fiddler.ts L111): sin^2 twice a loop from 5.6 s, never while the slam works.
    turn = TAU / ASIDE["every"]
    wave = max(math.sin((t - ASIDE["wave_from"]) * turn), 0) ** 2 * (1 - p)
    things = []
    things += carapace(B)
    terr, tinfo = terraces(B, t)  # the shell frame is the body's at a held pose (it lags only in motion)
    things += terr
    fthings, eyes = face(B, t, c, AUDIENCE if audience is None else audience)
    things += fthings
    things += legs(B)
    gthings, ginfo = great_claw(B, t, p, q, wave, float(claw_open))
    things += gthings
    things += cutter_claw(B, t)

    cy, sy = math.cos(yaw), math.sin(yaw)
    R = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]], dtype=F32)
    off = np.array([origin_xz[0], 0.0, origin_xz[1]], dtype=F32)
    for g in things:
        _place(g, R, off)
    if info is not None:
        info.update(grids=len(things), vertices=int(sum(g.pos.shape[0] * g.pos.shape[1] for g in things)),
                    crush_lead=ginfo["lead"], wrist=[float(x) for x in ginfo["wrist"]], dactyl_gape=ginfo["gape"],
                    eye_R=[float(x) for x in eyes["R"]["centre"]], eye_L=[float(x) for x in eyes["L"]["centre"]], **{k: v for k, v in tinfo.items() if k in ("growth", "trees", "rocks")},
                    beacon_mound=[float(x) for x in tinfo["mound"]])
    return things


CONE_KINDS = ("barnacle", "mussel", "coral", "fan", "kelp", "trunk", "crown", "rock")  # bruiser.loft `Cone` ink_kind ids


def emit_loft(path):
    """Write the seeded CPU growth (growth.ts, broadleaf groves, stacks, boulders) and the beacon's place into
    bruiser.loft's GENERATED block as `emit Cone(...)` rows in crab coordinates offset by the body origin `o`."""
    _, tinfo = terraces(body_frame(0.0, 0.0, 0.0, 0.0), 0.0)
    f = lambda x: f"{float(x):.6f}"
    v = lambda a: "[" + ", ".join(f(x) for x in a) + "]"
    lines = ["build fn bruiser_reef(o: v3) {"]
    for sp in tinfo["sprigs"]:
        a, b = sp["a"], sp["b"]
        d = b - a
        L = float(np.linalg.norm(d))
        up = [1.0, 0.0, 0.0] if L > 1e-6 and abs(d[1] / L) > 0.9 else [0.0, 1.0, 0.0]
        l0, l1 = sp["lanes"]
        if sp["kind"] == "crown":  # step(0.5, hash3(id)): the crown's dark swirl on or off
            l0, l1 = (1.0 if chance(l0 * 3.1 + 7.7) >= 0.5 else 0.0), 0.0
        lines.append(f"  emit Cone(a: o + {v(a)}, b: o + {v(b)}, up: {v(up)}, ra: {f(sp['ra'])}, rb: {f(sp['rb'])}, "
                     f"ink_kind: {CONE_KINDS.index(sp['kind'])}.0, l0: {f(l0)}, l1: {f(l1)})")
    ox, oz = tinfo["beacon_out"]
    lines.append(f"  beacon(o + {v(tinfo['beacon_foot'])}, {f(ox)}, {f(oz)})")
    lines.append("}")
    src = open(path).read()
    head, rest = src.split("# BEGIN GENERATED\n", 1)
    _, tail = rest.split("# END GENERATED", 1)
    open(path, "w").write(head + "# BEGIN GENERATED\n" + "\n".join(lines) + "\n# END GENERATED" + tail)
    return len(tinfo["sprigs"])


if __name__ == "__main__":
    import sys
    import time as _time

    if len(sys.argv) > 2 and sys.argv[1] == "--emit-loft":
        print(emit_loft(sys.argv[2]), "cones written to", sys.argv[2])
        sys.exit(0)

    t0 = _time.time()
    meta = {}
    gs = build_bruiser_grids(info=meta)
    print(f"{len(gs)} grids in {_time.time() - t0:.2f} s", meta)
