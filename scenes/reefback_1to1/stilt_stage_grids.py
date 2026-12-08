#!/usr/bin/env python3
"""1-to-1 port of the Reefback lineup's Stilt crab, the scale sloops and the 64-count dance stage.

Every number below is copied from the Phase-5 TS sources (cited per block); the grids are the same `strand(...)` and
`surface(...)` calls, evaluated with `wb_raster.build_strand` / `build_surface` (the exact strand.ts sweep):

  examples/bosses/titan/numbers.ts           S (inks, ride, floor) and the stilt option's overrides
  examples/bosses/titan/carapace/thorny.ts   the thorny ball, 190 golden-angle thorns, 6 long spines
  examples/bosses/titan/legs/stilt.ts        8 bamboo legs by 3-segment IK (limb.ts `chain`), foot foam
  examples/bosses/titan/claws/{tongs,base}.ts   the tongs: 2-bone arm, palm, two spiral-horn fingers
  examples/bosses/titan/face/mourner.ts      bent stalks (bend.ts), hanging eyes + lids (lib/stalk_eyes.ts), brows,
                                             mouth, rostral horns
  examples/bosses/titan/back/shrine.ts       deck, posts, paper walls, beams, lintels, roof, finial, staff, lanterns
  examples/bosses/lib/scale_ship.ts + recipes/{ship,hull}.ts + scenes/lib/fleet.ts   the 3.8-unit scale sloop
  examples/bosses/crab_lineup.ts + lineup_shots.ts   the 120 BPM, 64-count score, formations and cameras

Crab axes (numbers.ts): +x forward (toward the camera), +y up from still water y = 0, +z the crab's right.
Deviations (named, never silent): pixel-wide `cut` edges become fixed-width smoothsteps in paint space; noise2 is a
deterministic sine lattice; the walk's re-plants, pendulum ODEs and `alive` wander are closed-form sines of `t`.
"""

from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "reefback_lineup"))
from wb_raster import INK, SurfGrid, build_strand, build_surface  # noqa: E402

TAU = 2.0 * math.pi
I = {k: np.asarray(v, dtype=np.float64) for k, v in INK.items()}

# ============================================================== small maths (C0 allowed: this is the paint/build side)


def unit(x):
    x = np.asarray(x, dtype=np.float64)
    return x / max(float(np.linalg.norm(x)), 1e-12)


def ss(e0, e1, x):
    """smoothstep that also takes reversed edges (TS/WGSL formula); wb_raster.smoothstep clamps e1 - e0 > 0."""
    t = np.clip((np.asarray(x, dtype=np.float64) - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cut(x, at, w=0.006):
    """titan/ink.ts `cut`: a crisp ink edge. TS is one pixel wide (fwidth); here `w` in the paint's own units."""
    return ss(at - w, at + w, x)


def fract(x):
    return x - np.floor(x)


def mixc(a, b, t):
    t = np.asarray(t, dtype=np.float64)[..., None]
    return np.asarray(a, dtype=np.float64) * (1.0 - t) + np.asarray(b, dtype=np.float64) * t


def noise2(x, z):
    """Deterministic smooth stand-in for lib noise2 (range about -1..1)."""
    return np.sin(1.7 * x + 0.9 * np.sin(2.3 * z + 0.4)) * np.cos(1.3 * z + 0.7 * np.sin(1.9 * x + 1.1))


class Frame:
    """o + x p.x + y p.y + z p.z (a rigid chart: the TS `rigid(frame)`)."""

    def __init__(self, o, x, y, z):
        self.o, self.x, self.y, self.z = (np.asarray(a, dtype=np.float64) for a in (o, x, y, z))

    def pt(self, p):
        p = np.asarray(p, dtype=np.float64)
        return self.o + p[..., 0:1] * self.x + p[..., 1:2] * self.y + p[..., 2:3] * self.z

    def vec(self, d):
        d = np.asarray(d, dtype=np.float64)
        return d[..., 0:1] * self.x + d[..., 1:2] * self.y + d[..., 2:3] * self.z


def _tip(t):
    # src/geom/strand.ts DEFAULT_TIP: round 0.05, point 0.12.
    if t == "round":
        return ("round", 0.05)
    if t == "point":
        return ("point", 0.12)
    return t


def strand(spine, girth, paint, along, around, aspect=1.0, squareness=2.0, tips=("round", "round"), up=(0, 1, 0),
           outline=0.04, emissive=False) -> SurfGrid:
    return build_strand(spine, girth, paint, along=int(along), around=int(around), aspect_fn=aspect, squareness=squareness,
                        tips=(_tip(tips[0]), _tip(tips[1])), up=tuple(float(c) for c in unit(up)), outline=outline,
                        emissive=emissive)


def line_spine(a, b):
    a, b = np.asarray(a, float), np.asarray(b, float)
    return lambda m: a[None, :] + (np.asarray(m, float)[:, None]) * (b - a)[None, :]


def polyline(points, knots):
    """limb.ts `polyline`: linear in m between joints at their arc fractions."""
    P = np.asarray(points, float)
    K = np.asarray(knots, float)
    return lambda m: np.stack([np.interp(np.clip(np.asarray(m, float), 0, 1), K, P[:, j]) for j in range(3)], axis=-1)


def through(pts):
    """curve.ts `through`: Catmull-Rom with mirrored phantom ends (wb_raster.through)."""
    from wb_raster import through as _through
    P = np.asarray(pts, float)
    return lambda m: _through(np.asarray(m, np.float32), P).astype(np.float64)


def border(P, width=0.012, ink=None, sides=(True, True, True, True)):
    """TS `outline: "border"` for a two-sided sheet: a thin black tube along each edge of the grid."""
    ink = I["black"] if ink is None else ink
    out = []
    edges = [P[0, :, :], P[-1, :, :], P[:, 0, :], P[:, -1, :]]
    for e, on in zip(edges, sides):
        if not on or len(e) < 2:
            continue
        seg = np.linalg.norm(np.diff(e, axis=0), axis=1)
        if seg.sum() < 1e-6:
            continue
        knots = np.concatenate([[0.0], np.cumsum(seg)]) / seg.sum()
        out.append(strand(polyline(e, knots), width, ink, max(8, len(e)), 5, tips=("open", "open"), outline=0.0))
    return out


# ======================================================================================= the stilt crab's numbers

# numbers.ts S, overridden by legs/stilt.ts, carapace/thorny.ts, claws/tongs.ts and face/mourner.ts (the stilt variant)
RIDE, FLOOR = 6.8, -1.0
CARAPACE = dict(frm=-2.4, to=2.4, width=2.4, height=2.1)
LEG_FEET = [(5.83, 9.33), (0.38, 10.99), (-5.16, 9.71), (-9.33, 5.83)]
LEG_LENGTHS = (5.5, 6.95, 4.5)
ROOT_OUT, ROOT_Y, SPLAY = 0.8, -0.4, 0.25
PERIOD_WALK, SWAY = 4.2, 0.42
CLAW = dict(crusher=1.15, cutter=1.0, palm=3.0, fat=0.45, arms=(5.0, 4.8), rise=6.0, coil=2.4)
THORNS, GOLDEN = 190, 0.6180339887
SPINES = [(0.62, 0.2), (0.62, 0.3), (0.45, 0.12), (0.45, 0.38), (0.3, 0.06), (0.3, 0.44)]
# crab_lineup.ts: the slam disc in the crab's lane, the group's audience; numbers.ts gravity
CRUSH_CENTRE = (10.0, 1.5)
AUDIENCE = (100.0, 3.0, 6.0)
GRAVITY = 5.0


def place_frame(origin_xz, yaw):
    """The crab's placement on the water (heading `yaw`, radians from +x toward +z): what `rig.place` carries."""
    c, s = math.cos(yaw), math.sin(yaw)
    return Frame((origin_xz[0], 0.0, origin_xz[1]), (c, 0, s), (0, 1, 0), (-s, 0, c))


def body_frame(origin_xz, yaw, lift, lean, slam):
    """rig.ts body: `ride` over the water, the taunt's rise (`lift`), its lean (crab_lineup DANCE size: lean 0.8 units
    of sway, roll 0.14 rad a unit) and the slam's settle (stance.slam.settle 0.25 on the landing)."""
    g = place_frame(origin_xz, yaw)
    sway = 0.8 * lean
    roll = 0.14 * lean
    y = g.y * math.cos(roll) + g.z * math.sin(roll)
    z = g.z * math.cos(roll) - g.y * math.sin(roll)
    sink = 0.25 * float(ss(0.75, 1.0, slam))
    o = g.o + g.y * (RIDE + lift - sink) + g.z * sway
    return Frame(o, g.x, y, z)


# ---------------------------------------------------------------------- carapace/thorny.ts


def _ball_ring(m, v):
    """thorny.ts hull at body coords (m, v): centre, skin point and outward radial (strand frame, sweep.ts `ring`)."""
    C = CARAPACE
    q0 = np.clip(1.0 - m / 0.5, 0, 1)
    q1 = np.clip(1.0 - (1.0 - m) / 0.5, 0, 1)
    A = C["width"] * np.sqrt(np.maximum(1 - q0 * q0, 0)) * np.sqrt(np.maximum(1 - q1 * q1, 0))
    aspect = C["height"] / C["width"]
    a = TAU * v
    centre = np.array([C["frm"] + (C["to"] - C["frm"]) * m, 0.0, 0.0])
    skin = centre + np.array([0.0, A * aspect * math.sin(a), A * math.cos(a)])
    gx, gy = math.cos(a) * aspect, math.sin(a)
    radial = unit([0.0, gy, gx])
    return centre, skin, radial


def thorny_grids(body: Frame):
    C = CARAPACE
    out = []

    def paint(m, v):
        # Short hatching strokes and scattered straw knobs (thorny.ts paint, verbatim).
        hatch = cut(np.sin(m * 70 + v * 41), 0.55, 0.05) * cut(np.sin(m * 13 + v * 97), -0.2, 0.05)
        knob = cut(np.sin(m * 37) * np.sin(v * 53 + 0.7), 0.82, 0.03)
        return mixc(mixc(I["thorn"], I["thornDark"], hatch), I["strawDark"], knob)

    hull = strand(lambda m: body.pt(np.stack([C["frm"] + (C["to"] - C["frm"]) * m, 0 * m, 0 * m], -1)), C["width"], paint,
                  40, 40, aspect=C["height"] / C["width"], tips=(("round", 0.5), ("round", 0.5)), up=body.y, outline=0.07)
    out.append(hull)

    def thorn_at(m, v, rho, scale, length, curl, taper, girth, ink_at, along, around):
        centre, skin, radial = _ball_ring(m, v)
        o = body.pt(centre + (skin - centre) * rho)
        fx = body.x
        fy = body.vec(radial)
        # spiralTube out [0,1,0] (frame y: outward), toward [-1,0,0] (frame -x: back toward the tail)
        return spiral_tube(o, fy, -fx, scale, length, curl, taper, girth,
                           lambda mm, vv, a=ink_at: mixc(I["thornDark"], I["straw"], cut(mm, a, 0.02)), along, around, 0.018)

    for i in range(THORNS):
        m = 0.03 + (0.84 - 0.03) * ((i + 0.5) / THORNS)
        v = (i * GOLDEN) % 1.0
        big = 0.7 + (1.35 - 0.7) * ((i * 0.7548776662) % 1.0)
        scale = big * (1 - float(ss(0.62, 0.84, m)) * 0.45)
        out.append(thorn_at(m, v, 0.92, scale, 0.62, 0.45, 0.12, 0.11, 0.72, 7, 6))
    for m, v in SPINES:
        out.append(thorn_at(m, v, 0.9, 1.0, 1.5, 0.25, 0.1, 0.12, 0.6, 9, 6))
    return out


def spiral_tube(o, out, toward, scale, length, curl, taper, girth, paint, along=24, around=12, outline=0.02):
    """geom/spiral.ts `spiralTube` / `spiralLine`: a log-spiral horn, tips ["open", {point: 0.12}], up = its side."""
    ou = unit(out)
    w = unit(np.asarray(toward, float) - ou * float(np.dot(ou, toward)))
    sd = np.cross(ou, w)
    k = math.log(taper) / max(curl, 1e-4)
    q = math.sqrt(1 + k * k)
    rho0 = length * k / (q * (taper - 1))

    def spine(m):
        m = np.asarray(m, float)
        g = 1 + m * (taper - 1)
        th = np.log(g) / k
        re, im = g * np.cos(th) - 1, g * np.sin(th)
        al, ac = rho0 * (k * re + im) / q, rho0 * (k * im - re) / q
        return o[None, :] + scale * (al[:, None] * ou[None, :] + ac[:, None] * w[None, :])

    return strand(spine, lambda m: scale * girth * (1 + np.asarray(m) * (taper - 1)), paint, along, around,
                  tips=("open", ("point", 0.12)), up=sd, outline=outline)


# ---------------------------------------------------------------------- limb.ts chain (closed-form IK)


def two_bone(root, target, a, b, bend):
    toward = target - root
    e = unit(toward)
    d = min(max(float(np.linalg.norm(toward)), max(abs(a - b), 1e-5)), a + b)
    cos_a = min(max((a * a + d * d - b * b) / (2 * a * d), -1), 1)
    sin_a = math.sqrt(max(1 - cos_a * cos_a, 0))
    n = unit(bend - e * float(np.dot(bend, e)))
    knee = root + (e * cos_a + n * sin_a) * a
    return knee, knee + unit(target - knee) * b


def chain(root, target, lengths, bend, foot=(0, -1, 0)):
    root, target, bend = (np.asarray(x, float) for x in (root, target, bend))
    if len(lengths) == 2:
        knee, tip = two_bone(root, target, lengths[0], lengths[1], bend)
        joints = [root, knee, tip]
    else:
        ankle_target = target - unit(foot) * lengths[2]
        knee, ankle = two_bone(root, ankle_target, lengths[0], lengths[1], bend)
        joints = [root, knee, ankle, ankle + unit(target - ankle) * lengths[2]]
    total = sum(lengths)
    knots = [0.0]
    for i, l in enumerate(lengths):
        knots.append(1.0 if i == len(lengths) - 1 else (knots[i] * total + l) / total)
    return joints, knots


# ---------------------------------------------------------------------- legs/stilt.ts


def foot_home(place: Frame, k):
    s = -1 if k < 4 else 1
    fx, fz = LEG_FEET[k % 4]
    return place.pt([fx, FLOOR, s * fz])


def stilt_leg_grids(body: Frame, place: Frame, t: float):
    total = sum(LEG_LENGTHS)
    out = []
    for si, s in enumerate((-1, 1)):
        for i, (fx, fz) in enumerate(LEG_FEET):
            k = si * 4 + i
            angle = math.atan2(fz, fx)
            root_r = CARAPACE["width"] * ROOT_OUT
            root = body.pt([root_r * math.cos(angle), ROOT_Y, s * root_r * math.sin(angle)])
            # The foot pole leans out along the leg's own bearing (horizontal, in the crab's placement).
            outd = place.vec([math.cos(angle), 0, s * math.sin(angle)])
            target = foot_home(place, k)
            joints, knots = chain(root, target, LEG_LENGTHS, body.y, unit(np.array([0, -1.0, 0]) + outd * SPLAY))
            k1, k2 = knots[1], knots[2]

            def near_knot(m, k1=k1, k2=k2):
                return np.minimum(np.abs(m - k1), np.abs(m - k2))

            def node_at(m, k=k):
                # Bamboo nodes every 1.25 along the leg (world length), offset per leg so no two legs ring in step.
                return np.abs(fract(m * (total / 1.25) + 0.37 * k) - 0.5)

            def knuckle(m, nk=near_knot):
                return ss(0.045, 0.0, nk(m))

            def girth(m, kn=knuckle, na=node_at):
                return (1 - m * 0.45) * 0.21 + kn(m) * 0.2 + ss(0.47, 0.5, na(m)) * 0.035

            def paint(m, v, kn=knuckle, na=node_at, nk=near_knot):
                # Straw with two thin dark grain lines, a black ring at each node, the knuckles dark straw banded in black.
                grain = 1 - cut(np.abs(np.sin(v * math.pi * 6)), 0.18, 0.03)
                pole = mixc(I["straw"], I["strawDark"], grain * 0.8)
                node = 1 - cut(0.5 - na(m), 0.03, 0.006)
                knob = cut(kn(m), 0.35, 0.05)
                knob_ring = 1 - cut(np.abs(nk(m) - 0.03), 0.006, 0.0015)
                tip = cut(m, 0.93, 0.004)
                leg_ink = mixc(mixc(pole, I["strawDark"], knob), I["black"], np.maximum(node, knob_ring * cut(nk(m), 0.01, 0.002)))
                return mixc(leg_ink, I["brickDark"], tip)

            out.append(strand(polyline(joints, knots), girth, paint, 120, 10, tips=("round", ("point", 0.08)), up=body.y,
                              outline=0.035))
    return out


def foot_foam(x, z, standing, k, t):
    """legs/stilt.ts `footFoam`: a clawed cream cloud (radius `cloud` 2.3) round a standing foot, its lumps from noise.
    The glazed TS sheet is alpha-cut; here the cloud's boundary is solved per bearing and printed as an opaque sheet
    plus its black ink line (`line`: the band c in (-0.07, 0))."""
    cloud = 2.3
    r = cloud * max(standing, 0.02)
    nth, nr = 72, 8
    th = np.linspace(0, TAU, nth)
    ds = np.linspace(0.01, 3.8, 160)
    edge = np.zeros(nth)
    edge_line = np.zeros(nth)
    for j, a in enumerate(th):
        px, pz = x + ds * math.cos(a), z + ds * math.sin(a)
        d = ds * (1 + noise2(px * 0.55, pz * 0.55) * 0.28)
        body = (1 - ss(r * 0.6, r * 1.25, d)) * ss(0.02, 0.08, standing)
        fingers = np.abs(noise2(px * 1.1 + 3.1, pz * 1.1 - 1.7))
        c = body - 0.5 - fingers * 0.4
        inside = np.nonzero(c > 0)[0]
        edge[j] = ds[inside[-1]] if len(inside) else 0.05
        line_in = np.nonzero(c > -0.07)[0]
        edge_line[j] = max(ds[line_in[-1]] if len(line_in) else 0.08, edge[j] + 0.04)
    edge[-1], edge_line[-1] = edge[0], edge_line[0]

    def disc(radii, y, ink):
        def pos(U, V):
            rr = U * radii[np.clip((V * (nth - 1)).round().astype(int), 0, nth - 1)]
            ang = V * TAU
            return np.stack([x + rr * np.cos(ang), np.full_like(U, y), z + rr * np.sin(ang)], -1)
        return build_surface(pos, ink, nu=nr, nv=nth, outline=0.0, two_sided=True)

    swirl = lambda u, v: mixc(I["cream"], I["cream"] * 0.92, cut(np.sin(v * 37 + u * 9 + 0.3 * k), 0.85, 0.05))
    return [disc(edge_line, 0.015, I["black"]), disc(edge, 0.03, swirl)]


# ---------------------------------------------------------------------- claws/tongs.ts + claws/base.ts


def bamboo(m, v, per):
    """tongs.ts `bamboo`: straw with black node rings `per` to the unit of m, and a dark grain line down one side."""
    node = cut(np.abs(fract(m * per) - 0.5), 0.47, 0.004)
    grain = 1 - cut(np.abs(fract(v) - 0.6), 0.04, 0.008)
    return mixc(mixc(I["straw"], I["strawDark"], grain), I["black"], node)


def shoulder(side):
    """rig.ts: [carapace.to - 1.1, -0.1, side * width * 0.55]."""
    return [CARAPACE["to"] - 1.1, -0.1, side * CARAPACE["width"] * 0.55]


def claw_dims(size):
    return dict(len=CLAW["palm"] * size, fat=CLAW["fat"] * size, arm=[l * (0.55 + 0.45 * size) for l in CLAW["arms"]])


def tong_grids(body: Frame, place: Frame, claw_raise: float, claw_open: float, slam: float):
    out = []
    UP_AIM = (0.2, 0.76, 0.12)  # crab_lineup.ts UP: forward, up, out from its side, in arm spans
    for side in (1, -1):
        size = CLAW["crusher"] if side > 0 else CLAW["cutter"]
        d = claw_dims(size)
        span = d["arm"][0] + d["arm"][1]
        sh = shoulder(side)
        rest = [CARAPACE["to"] + 2.2, -3.6, side * (CARAPACE["width"] + 0.5)]  # tongs.ts rest.wrist
        # The dance's `raised`: the wrist toward shoulder + aim * span (the small claw answers at half weight).
        aim = [sh[0] + UP_AIM[0] * span, sh[1] + UP_AIM[1] * span, sh[2] + side * UP_AIM[2] * span]
        w_raise = claw_raise if side > 0 else 0.5 * claw_raise
        wl = np.asarray(rest) + (np.asarray(aim) - np.asarray(rest)) * w_raise
        wrist = body.pt(wl)
        fold = 1.0
        if side > 0 and slam > 0:
            # Claw Crush (rig.ts lunge): rises crushRise and coils back crushCoil over the wind-up, then drives to the
            # disc and lands `crushLead` (half its palm) short of its centre; the palm unfolds (fold = 1 - env.p).
            windup = body.pt([rest[0] - CLAW["coil"], rest[1] + CLAW["rise"], rest[2]])
            disc = place.pt([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]])
            sh_w = body.pt(sh)
            land = disc - unit(np.array([disc[0] - sh_w[0], 0.0, disc[2] - sh_w[2]])) * (d["len"] * 0.5) + np.array([0, 0.35, 0])
            a = float(ss(0.0, 0.75, slam))
            b = float(ss(0.75, 1.0, slam))
            wrist = wrist + (windup - wrist) * a
            wrist = wrist + (land - wrist) * b
            fold = 1.0 - a
        joints, knots = chain(body.pt(sh), wrist, d["arm"], body.z * side + body.y * 0.5)
        _, elbow, w = joints
        # The palm continues the forearm, folded in toward the face at rest (tongs rest.fold 0.55).
        along = unit(unit(w - elbow) + body.z * (fold * -side * 0.55))
        el = knots[1]

        arm_paint = lambda m, v, el=el: mixc(bamboo(m, v, 6), I["strawDark"], cut(0.035 - np.abs(m - el), 0.0, 0.003))
        out.append(strand(polyline(joints, knots), lambda m, f=d["fat"]: f * (0.42 - m * 0.1), arm_paint, 40, 14,
                          up=body.y, outline=0.03))
        L, fat = d["len"], d["fat"]
        palm_girth = lambda m, f=fat: f * (0.55 + np.sin(m * math.pi) * 0.3)
        out.append(strand(lambda m, w=w, a=along, L=L: w[None, :] + np.asarray(m)[:, None] * (a * L)[None, :], palm_girth,
                          lambda m, v: bamboo(m, v, 3), 24, 20, aspect=0.62, tips=(("round", 0.3), ("round", 0.3)),
                          up=body.y, outline=0.03))
        # Fingers: hinged on palm.frame(0.88, v, 0.35), opening sideways in the palm's flat plane.
        # base.ts: the crusher gapes from CRUSH_SHUT 0.28 to CRUSH_WIDE 1.13; the cutter idles at 0.3 (+ its slow work).
        gape = (0.28 + (1.13 - 0.28) * claw_open) if side > 0 else (0.3 + 0.35 * 0.3 * claw_open)
        tdir = along
        dorsal = unit(body.y - tdir * float(np.dot(body.y, tdir)))
        sidev = np.cross(tdir, dorsal)
        A = palm_girth(np.array(0.88)) * math.sqrt(1 - ((0.88 - 0.7) / 0.3) ** 2)
        centre = w + along * (L * 0.88)
        for fv, opens in (((0.5 if side > 0 else 0.0), 0.35), ((0.0 if side > 0 else 0.5), 1.0)):
            ang = TAU * fv
            radial = sidev * math.cos(ang) + dorsal * math.sin(ang)  # aspect 0.62 ring: at v = 0, 0.5 it is +-side
            o = centre + (radial * A) * 0.35
            fx, fy = tdir, radial
            fz = np.cross(fx, fy)
            a = gape * opens

            def rot(vv, a=a, fz=fz):  # rotateAbout(v, fz, a), Rodrigues
                return vv * math.cos(a) + np.cross(fz, vv) * math.sin(a) + fz * float(np.dot(fz, vv)) * (1 - math.cos(a))

            hx, hy = rot(fx), rot(fy)
            out_w = hx * 1.0 + hy * -0.15
            tow_w = -hy
            out.append(spiral_tube(o, out_w, tow_w, 1.0, L * 0.95, 0.8, 0.16, fat * 0.44,
                                   lambda m, v: mixc(mixc(I["straw"], I["strawDark"], cut(m, 0.55, 0.01)), I["brickDark"], cut(m, 0.86, 0.01)),
                                   24, 12, 0.02))
    return out


# ---------------------------------------------------------------------- face/mourner.ts + lib/stalk_eyes.ts + geom/bend.ts

# Not twins: the left stalk is longer (mourner.ts EYES, verbatim).
EYES = [
    dict(tag="R", side=1, socket=(-0.38, 0.2, 0.7), leaves=(0.88, 0.42, 0.12), length=2.9, girth=(0.14, 0.09), radius=0.62, lag=0.2, blink_at=1.4),
    dict(tag="L", side=-1, socket=(-0.42, 0.17, -0.7), leaves=(0.86, 0.4, 0.16), length=3.35, girth=(0.14, 0.09), radius=0.58, lag=0.45, blink_at=3.1),
]
HANG, BELOW, TURN, SLIDE, LID_BACK = 0.85, 0.17, 0.15, 0.3, -0.4
WATER = (14.0, -7.0, 2.0)
# CAST: rest (mourning), and `fury` (before the slam), `triumph` (the taunt): the channels each eye is drawn from.
CAST_REST = dict(upper=1.0, lower=0.25, slant=-0.4, pupil=0.28, reach=1.0, droop=2.0, lift=0.0, splay=0.0, aside=0.0, stiff=0.0, smile=-0.3, brow=0.6)
CAST_FURY = dict(upper=0.95, lower=0.3, slant=0.8, pupil=0.16, reach=1.1, droop=1.0, lift=0.3, splay=0.25, aside=0.2, stiff=0.85, smile=-1.0, brow=-1.0)
CAST_TRIUMPH = dict(upper=0.8, lower=0.85, slant=-0.5, pupil=0.32, reach=1.05, droop=1.6, lift=0.25, splay=0.2, aside=0.0, stiff=0.0, smile=0.9, brow=0.9)
GL4 = [(0.0694318442, 0.1739274226), (0.3300094782, 0.3260725774), (0.6699905218, 0.3260725774), (0.9305681558, 0.1739274226)]


def bent(root, along, a, b, length, lean=(0, 0), bow=(0, 0), crook=(0, 0), sharp=2.0):
    """geom/bend.ts `bent`: heading(m) = Exp_along(lean + bow (1 - (1-m)^2) + crook m^sharp); spine by 4-point Gauss."""
    def heading(s):
        s = np.asarray(s, float)
        w_bow, w_crook = 1 - (1 - s) ** 2, np.maximum(s, 0) ** sharp
        ta = lean[0] + bow[0] * w_bow + crook[0] * w_crook
        tb = lean[1] + bow[1] * w_bow + crook[1] * w_crook
        size = np.sqrt(ta * ta + tb * tb + 1e-8)
        k = np.sin(size) / size
        return along[None, :] * np.cos(size)[:, None] + (a[None, :] * ta[:, None] + b[None, :] * tb[:, None]) * k[:, None]

    def spine(m):
        m = np.asarray(m, float)
        acc = sum(heading(m * x) * wgt for x, wgt in GL4)
        return root[None, :] + acc * (m * length)[:, None]

    return spine, heading


def mood_channels(claw_raise, slam):
    """The score's blend for this pose: fury gathers over the slam's wind-up, triumph through a taunt's raised claw."""
    fury = float(ss(0.0, 0.5, slam)) * (1 - float(ss(0.85, 1.0, slam)))
    tri = float(claw_raise) * (1 - fury)
    c = {}
    for k in CAST_REST:
        c[k] = CAST_REST[k] + (CAST_TRIUMPH[k] - CAST_REST[k]) * tri + (CAST_FURY[k] - CAST_REST[k]) * fury
    return c


def mourner_grids(body: Frame, t: float, claw_raise: float, slam: float):
    out = []
    C = CARAPACE
    c = mood_channels(claw_raise, slam)
    F0, H = C["to"], C["height"]
    at = lambda x, y, z: [F0 + x, y * H, z]
    water = body.pt(WATER)
    audience = np.asarray(AUDIENCE, float)
    for idx, e in enumerate(EYES):
        side = e["side"]
        base = body.pt(at(*e["socket"]))
        along = unit(body.vec([e["leaves"][0], e["leaves"][1], e["leaves"][2] * side]))
        across = unit(np.cross(along, body.y))
        down = np.cross(along, across)
        # eyeFrom: lids, slant, length, lean, droop
        upper = min(max(c["upper"] * math.pi / 2, 0.3), math.pi)
        lower = min(max(c["lower"] * math.pi / 2, 0.15), math.pi)
        slant = c["slant"] * side
        length = c["reach"] * e["length"]
        lean = (c["aside"] + c["splay"] * side, -c["lift"])
        droop = min(max(c["droop"], 0.5), 2.7) + 0.05 * math.sin(0.7 * t + 71 + idx)
        # The pendulum (geom/pendulum.ts): period 2 pi sqrt(arm / g) from its own arm, driven by the body's sway.
        arm = 0.5 * e["length"] + HANG * e["radius"]
        wn = math.sqrt(GRAVITY / arm)
        loose = 1 - c["stiff"]
        swing_across = 0.22 * math.sin(wn * (t - e["lag"]) - 1.0)
        swing_fore = 0.08 * math.sin(wn * 0.97 * (t - e["lag"]) + 0.6)
        across_gain = droop / max(math.sin(droop), 0.35)
        crook = (swing_across * loose * across_gain, droop - swing_fore * loose)
        spine, heading = bent(base, along, across, down, length, lean=lean, crook=crook, sharp=2.0)
        tip = spine(np.array([1.0]))[0]
        tip_h = heading(np.array([1.0]))[0]
        R = e["radius"]
        middle = tip + tip_h * (R * HANG)
        # lookOf: the socket faces its audience BELOW lower, turned TURN toward the water; the pupil slides the rest.
        look = unit(water - middle)
        facing = unit(unit(audience - middle) - body.y * BELOW)
        front = unit(facing + (look - facing) * TURN)
        side0 = unit(np.cross(front, body.y))
        up0 = np.cross(side0, front)
        gx, gy = float(np.dot(look, side0)) * SLIDE, float(np.dot(look, up0)) * SLIDE
        pupil_r = c["pupil"]

        stalk_paint = lambda m, v: mixc(mixc(I["straw"], I["black"], 1 - cut(np.abs(fract(m * 6) - 0.5), 0.07, 0.01)), I["thornDark"], 1 - cut(m, 0.12, 0.01))
        g0, g1 = e["girth"]
        out.append(strand(spine, lambda m, g0=g0, g1=g1: g0 + (g1 - g0) * np.asarray(m), stalk_paint, 22, 10,
                          tips=("open", "round"), up=body.y, outline=0.025))

        def eye_paint(m, v, gx=gx, gy=gy, pr=pupil_r):
            z = m * 2 - 1
            r = np.sqrt(np.maximum(1 - z * z, 0))
            x, y = r * np.cos(v * TAU), r * np.sin(v * TAU)
            dd = np.hypot(x - gx, y - gy)
            on_front = cut(m, 0.5, 0.01)
            pupil = cut(pr - dd, 0.0, 0.015) * on_front
            glint = cut(pr * 0.2 - np.hypot(x - (gx - pr * 0.35), y - (gy + pr * 0.45)), 0.0, 0.01) * on_front
            rim = cut(r, 1 - 0.05, 0.01) * on_front
            white = mixc(mixc(mixc(I["cream"], I["black"], pupil), I["cream"], glint), I["black"], rim)
            return mixc(I["thornDark"], white, cut(m, 0.36, 0.01))

        ball_axis = lambda m, c0=middle, f=front, R=R: c0[None, :] + ((np.asarray(m) - 0.5) * 2 * R)[:, None] * f[None, :]
        out.append(strand(ball_axis, R, eye_paint, 18, 24, tips=(("round", 0.5), ("round", 0.5)), up=up0, outline=0.04))

        # Lids (stalk_eyes.ts `lid`): hinged by the slant; the upper lid from above, the lower (cheek) from below.
        every = 32.0 / 3.0  # crushPeriod / 3 (the lineup's loop is 32 s)
        since_blink = abs(((t / every) % 1.0) * every - e["blink_at"])
        blink = (1 - float(ss(0.15, 0.6, since_blink)))
        shut = math.pi / 2 + 0.08
        hs = side0 * math.cos(slant) + up0 * math.sin(slant)
        hu = up0 * math.cos(slant) - side0 * math.sin(slant)
        for name, angle, frm, rad in (("cheek", lower + (shut - lower) * blink, -1, R * 1.07), ("lid", upper + (shut - upper) * blink, 1, R * 1.12)):
            def pos(U, Vv, angle=angle, frm=frm, rad=rad, mid=middle, hs=hs, hu=hu, f=front):
                a = LID_BACK + (angle - LID_BACK) * U
                cc = 0.1 + (math.pi - 0.2) * Vv
                ring = hu[None, None, :] * (np.cos(a) * frm)[..., None] + f[None, None, :] * np.sin(a)[..., None]
                return mid[None, None, :] + (hs[None, None, :] * np.cos(cc)[..., None] + ring * np.sin(cc)[..., None]) * rad

            lid_ink = lambda u, v, angle=angle: mixc(mixc(I["strawDark"], I["straw"], 0.55), I["black"], 1 - cut((1 - u) * (angle - LID_BACK), 0.22, 0.02))
            g = build_surface(pos, lid_ink, nu=10, nv=14, outline=0.0, two_sided=True)
            out.append(g)
            out.extend(border(g.pos, 0.022, sides=(False, True, True, True)))

    # Brows and mouth on the ball's front (x from the ellipsoid's surface), reading the score late (0.3 s).
    mid, half = (C["frm"] + C["to"]) / 2, (C["to"] - C["frm"]) / 2

    def front_pt(y, z, dy, proud=0.04):
        x = mid + half * math.sqrt(max(1 - (y / C["height"]) ** 2 - (z / C["width"]) ** 2, 0)) + proud
        return body.pt([x, y + dy, z])

    bu, sm = c["brow"], c["smile"]
    for s in (1, -1):
        pts = [front_pt(0.92, s * 1.25, bu * -0.08), front_pt(1.08, s * 0.95, bu * 0.02), front_pt(1.12, s * 0.45, bu * 0.2)]
        out.append(strand(through(pts), lambda m: 0.12 * (1.25 - np.asarray(m) * 0.5), I["black"], 12, 8, up=body.y, outline=0.0))
    pts = [front_pt(-0.62, -0.55, sm * 0.14), front_pt(-0.5, 0, sm * -0.07), front_pt(-0.62, 0.55, sm * 0.14)]
    out.append(strand(through(pts), 0.1, I["straw"], 12, 8, up=body.y, outline=0.025))
    # Two rostral horns between the sockets, forward and up, diverging a little.
    for s in (1, -1):
        o = body.pt(at(-0.12, 0.3, s * 0.16))
        out.append(spiral_tube(o, body.vec([0.75, 0.62, s * 0.18]), body.y, 1.0, 1.9, 0.35, 0.12, 0.13,
                               lambda m, v: mixc(I["thornDark"], I["straw"], cut(m, 0.45, 0.01)), 12, 8, 0.025))
    return out


# ---------------------------------------------------------------------- back/shrine.ts

X0, DECK, HALF, POST_TOP = -0.45, 1.9, 1.05, 4.65


def shrine_grids(shell: Frame, t: float, slam: float):
    out = []
    red, black = I["shrine"], I["black"]
    def sp(fx, fy, fz):
        return lambda m: shell.pt(np.stack([np.broadcast_to(fx(m), m.shape), np.broadcast_to(fy(m), m.shape), np.broadcast_to(fz(m), m.shape)], -1))

    out.append(strand(sp(lambda m: X0 - 1.55 + 3.1 * m, lambda m: DECK, lambda m: 0.0), 1.5,
                      lambda m, v: mixc(I["shrineDark"], black, 1 - cut(np.sin(m * 40), -0.85, 0.03)), 16, 24,
                      aspect=0.1, squareness=8, tips=(("round", 0.03), ("round", 0.03)), up=shell.y, outline=0.04))
    for (x, z) in ((-HALF, -HALF), (-HALF, HALF), (HALF, -HALF), (HALF, HALF)):
        out.append(strand(sp(lambda m, x=x: X0 + x, lambda m: DECK - 0.1 + (POST_TOP - DECK + 0.1) * m, lambda m, z=z: z), 0.12,
                          lambda m, v: mixc(red, black, cut(m, 0.96, 0.004)), 6, 8, squareness=4,
                          tips=(("round", 0.05), ("round", 0.05)), up=shell.x, outline=0.03))

    def walls(m, v):
        # Thin red lines where the pane coordinates wrap: twelve panes round, two high.
        mull = cut(np.abs(fract(v * 12) - 0.5), 0.43, 0.006)
        bar = cut(np.abs(fract(m * 2) - 0.5), 0.45, 0.006)
        return mixc(I["paper"], red, np.maximum(mull, bar))

    # The paper walls are lit from inside (the spec's one sanctioned emitter): printed as painted, no indigo overprint.
    out.append(strand(sp(lambda m: X0, lambda m: DECK + 0.15 + (POST_TOP - 0.6 - DECK - 0.15) * m, lambda m: 0.0), 0.93, walls,
                      12, 48, squareness=10, tips=(("round", 0.02), ("round", 0.02)), up=shell.x, outline=0.03, emissive=True))
    for x in (-HALF, HALF):
        out.append(strand(sp(lambda m, x=x: X0 + x, lambda m: POST_TOP - 0.5, lambda m: -1.35 + 2.7 * m), 0.08, red, 6, 8,
                          aspect=1.4, squareness=4, tips=(("round", 0.03), ("round", 0.03)), up=shell.y, outline=0.025))
        pts = [shell.pt([X0 + x, POST_TOP + dy, z]) for dy, z in ((0.32, -1.95), (0.08, -1.0), (0.02, 0.0), (0.08, 1.0), (0.32, 1.95))]
        out.append(strand(through(pts), 0.13, lambda m, v: mixc(black, red, cut(np.sin(v * TAU), 0.6, 0.03)), 16, 10,
                          aspect=1.3, squareness=3, tips=(("round", 0.03), ("round", 0.03)), up=shell.y, outline=0.03))
    # The roof: a hip roof whose sides are concave (girth falls as (1 - m)(1 - 0.75 m)), so the eaves sweep out and up.
    out.append(strand(sp(lambda m: X0, lambda m: POST_TOP + 0.3 + 1.45 * m, lambda m: 0.0),
                      lambda m: 1.95 * (1 - m) * (1 - m * 0.75) + 0.04,
                      lambda m, v: mixc(mixc(black, I["shrineDark"], (1 - cut(np.sin(v * 80), -0.75, 0.04)) * cut(m, 0.08, 0.004)), red, 1 - cut(m, 0.07, 0.004)),
                      20, 32, aspect=1.06, squareness=3.2, tips=(("round", 0.02), ("point", 0.08)), up=shell.x, outline=0.04))
    out.append(strand(sp(lambda m: X0, lambda m: POST_TOP + 1.6 + 0.9 * m, lambda m: 0.0),
                      lambda m: 0.05 + ss(0.7, 0.85, m) * ss(1.0, 0.85, m) * 0.12,
                      lambda m, v: mixc(black, red, cut(m, 0.7, 0.01)), 10, 8, up=shell.x, outline=0.02))
    staff_foot, staff_top, arm_end = [X0 - 1.35, DECK, 1.35], [X0 - 1.75, DECK + 6.3, 1.55], [X0 - 1.0, DECK + 6.25, 1.55]
    out.append(strand(through([shell.pt(staff_foot), shell.pt(staff_top), shell.pt(arm_end)]), 0.06, black, 16, 6,
                      up=shell.x, outline=0.0))

    # The lanterns' swing: the body's sway trailed by 0.35 s (w = 2 pi / period), the slam throwing them forward.
    w = TAU / 2.0  # crab_lineup onTheBeat: period = BAR = 2 s
    ex = 0.5 * float(ss(0.8, 1.0, slam)) * math.sin(TAU * 0.7 * 0.2)
    ez = math.sin((t - 0.35) * w) * SWAY * 0.5

    def lantern(hook, seed, body_ink, glow):
        dx = ex + 0.05 * math.sin(1.3 * t + seed)
        dz = ez + 0.05 * math.sin(1.1 * t + seed + 7)
        up = unit(shell.y - (shell.x * dx + shell.z * dz))
        fx = unit(np.cross(up, shell.z))
        o = shell.pt(hook)

        def paint(m, v):
            caps = (1 - cut(m, 0.4, 0.004)) + cut(m, 0.93, 0.004)
            rib = (1 - cut(np.sin(m * 60), -0.9, 0.03)) * 0.8
            return mixc(mixc(body_ink, I["shrineDark"], rib * cut(np.sin(v * TAU * 4), 0.98, 0.005)), black, cut(caps, 0.5, 0.01))

        return strand(lambda m: o[None, :] - np.asarray(m)[:, None] * (up * 1.5)[None, :],
                      lambda m: 0.025 + ss(0.3, 0.36, m) * np.sin((m - 0.3) * math.pi / 0.7) * 0.42,
                      paint, 24, 12, tips=("round", ("round", 0.05)), up=fx, outline=0.03, emissive=glow)

    corners = [[X0 + 1.42, POST_TOP + 0.2, 1.48], [X0 + 1.42, POST_TOP + 0.2, -1.48], [X0 - 1.42, POST_TOP + 0.2, 1.48], [X0 - 1.42, POST_TOP + 0.2, -1.48]]
    for i, cpt in enumerate(corners):
        out.append(lantern(cpt, 50 + i, red, False))
    out.append(lantern(arm_end, 60, I["paper"], True))
    return out


# ---------------------------------------------------------------------- the whole stilt


def build_stilt_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0, slam=0.0) -> list[SurfGrid]:
    """The stilt crab at a pose: `yaw` its heading, `lift` the taunt's rise (units), `lean` the dance lean (-1..1),
    `claw_raise` the great tong toward the score's UP aim (0..1), `claw_open` its gape (0 shut .. 1 the wind-up's wide),
    `slam` Claw Crush's progress (0 rest, 0.75 top of the wind-up, 1 landed on the disc)."""
    place = place_frame(origin_xz, yaw)
    body = body_frame(origin_xz, yaw, lift, lean, slam)
    grids = []
    grids += thorny_grids(body)
    grids += stilt_leg_grids(body, place, t)
    grids += [g for k in range(8) for g in foot_foam(*foot_home(place, k)[[0, 2]], 1.0, k, t)]
    grids += tong_grids(body, place, claw_raise, claw_open, slam)
    grids += mourner_grids(body, t, claw_raise, slam)
    grids += shrine_grids(body, t, slam)  # rig.shell: the body's frame read late (a lag of 0.2 s at rest is a no-op)
    return grids


# ======================================================================================= the scale sloop

# fleet.ts sloopSpec, scaled by scenes/lib/fleet.ts `scaled` to SCALE_SHIP_LENGTH 3.8 (k = 3.8 / 7)
_K = 3.8 / 7.0
SLOOP = dict(length=7 * _K, beam=2.2 * _K, depth=0.95 * _K, freeboard=0.6 * _K, sheer=(0.18 * _K, 0.32 * _K), entry=1.7, run=2.2,
             fullness=2.1, deadrise=0.35, tumblehome=0.02, transom=0.45, rake=0.7, widest=0.55, stations=17, bulwark=0.22,
             mast_height=9.5 * _K, mast_rake=0.04, jibs=2, bowsprit=3 * _K, billow=0.12, flutter=0.045 * _K, heel=0.2)
# scale_ship.ts SCALE_SHIP_COLOURS + SAIL; numbers.ts boatTwo.sail is the cream (straw) cloth of the second boat.
SAIL_BLUE = (0.2, 0.4, 0.9)
SAIL_CREAM = (0.86, 0.79, 0.58)
SHIP_INK = dict(hull=(0.45, 0.28, 0.14), bottom=(0.45, 0.28, 0.14), wale=(0.05, 0.05, 0.06), trim=(0.92, 0.87, 0.74),
                deck=(0.45, 0.28, 0.14), spar=(0.45, 0.28, 0.14), rope=(0.05, 0.05, 0.06), team=(0.92, 0.87, 0.74))
WIND = (0.35, 1.0)  # rig.ts WIND


def _powz(x, k):
    return np.power(np.maximum(x, 1e-12), k)


class HullLines:
    """recipes/hull.ts `Hull` (half, keel, sheerAt, fullnessAt, split, section), numpy-vectorised."""

    def __init__(self, L):
        self.L = L

    def x(self, u):
        return (u - 0.5) * self.L["length"]

    def half(self, u):
        L, um = self.L, self.L["widest"]
        fore = 1 - _powz(np.maximum(u - um, 0) / (1 - um), L["entry"])
        aft = 1 - _powz(np.maximum(um - u, 0) / um, L["run"]) * (1 - L["transom"])
        return fore * aft * L["beam"] / 2

    def keel(self, u):
        return (1 - _powz(ss(0.7, 1, u), 1.5) * 0.5) * self.L["depth"]

    def sheer_at(self, u):
        L = self.L
        aft, fore = np.maximum(0.5 - u, 0) / 0.5, np.maximum(u - 0.5, 0) / 0.5
        return L["freeboard"] + aft * aft * L["sheer"][0] + fore * fore * L["sheer"][1]

    def fullness_at(self, u):
        ends = np.maximum(ss(0.55, 0.95, u), ss(0.4, 0.05, u))
        f = self.L["fullness"]
        return f + (min(f, 1.9) - f) * ends

    def bilge(self):
        return 0.2 * self.L["freeboard"]

    def split(self, u):
        B, D, F, yb = self.half(u), self.keel(u), self.sheer_at(u), self.bilge()
        below = (B + (D + yb)) * 0.9 + 1e-4
        return below / (below + (F - yb))

    def section(self, u, v):
        L = self.L
        u, v = np.asarray(u, float), np.asarray(v, float)
        B, D, F, yb = self.half(u), self.keel(u), self.sheer_at(u), self.bilge()
        w, side = np.abs(v * 2 - 1), np.sign(v * 2 - 1)
        wb = self.split(u)
        a = np.clip(w / wb, 0, 1) * math.pi / 2
        tau = np.clip((w - wb) / (1 - wb), 0, 1)
        e = 2 / self.fullness_at(u)
        cb, sb = _powz(np.cos(a), e), _powz(np.sin(a), e)
        z_low = B * sb * (1 - ss(0.32, 0, u) * 0.75 * (1 - sb))
        y_low = yb - (D + yb) * cb + z_low * cb * L["deadrise"]
        z_top = B * (1 - tau * tau * L["tumblehome"])
        y_top = yb + (F - yb) * tau
        low = w < wb
        z, y = np.where(low, z_low, z_top), np.where(low, y_low, y_top)
        rise = y + D
        bow = ss(0.72, 1, u) ** 2
        counter = ss(0.2, 0, u)
        x = self.x(u) + (rise * bow * L["rake"] - rise * counter * 0.18)
        return np.stack([x, y, z * side], -1)

    def skin(self, U, Vv):
        """The skin lofted through the 17 stations by Catmull-Rom (hull.ts `through(u, n, section(j / (n - 1), v))`)."""
        n = self.L["stations"]
        from wb_raster import catmull_w
        tau = np.clip(U, 0, 1) * (n - 1)
        out = np.zeros(U.shape + (3,))
        bef, aft = catmull_w(tau + 1.0), catmull_w(tau - n)
        for j in range(n):
            wgt = catmull_w(tau - j)
            if j == 0:
                wgt = wgt + 2 * bef
            elif j == 1:
                wgt = wgt - bef
            if j == n - 1:
                wgt = wgt + 2 * aft
            elif j == n - 2:
                wgt = wgt - aft
            out += wgt[..., None] * self.section(np.full_like(U, j / (n - 1)), Vv)
        return out

    def paint(self, look):
        L = self.L

        def edge(d, fw=0.006):
            return 1 - ss(-fw, fw, d)

        def f(u, v):
            w = np.abs(v * 2 - 1)
            D, F, yb = self.keel(u), self.sheer_at(u), self.bilge()
            wb = self.split(u)
            c = _powz(yb / (D + yb), self.fullness_at(u) / 2)
            wl = np.arctan2(np.sqrt(np.maximum(1 - c * c, 0)), c) / (math.pi / 2) * wb
            tau = (w - wb) / (1 - wb)
            col = np.broadcast_to(np.asarray(look["hull"]), u.shape + (3,)).astype(np.float64)
            plank = np.abs(fract(w * 16) - 0.5)
            col = mixc(col, col * 0.72, edge(0.47 - plank) * 0.6)
            col = mixc(col, look["trim"], edge(np.abs(tau - 0.86) - 0.065))
            col = mixc(col, look["wale"], edge(np.abs(tau - 0.16) - 0.07))
            below = 1 - ss(wb, wb + 0.002, w)
            col = mixc(col, np.asarray(look["hull"]) * 0.85, below)
            col = mixc(col, (0.08, 0.06, 0.07), edge(np.abs(w - (wl + 0.03)) - 0.018))
            col = mixc(col, look["bottom"], edge(w - (wl + 0.012)))
            return col

        return f


def _fluttering(u, v, phase, t):
    a = np.sin(((u * 1.7 + v * 0.9) - t * 1.25) * TAU + phase)
    b = np.sin(((u * 3.1 + v * -1.3) - t * 2.1) * TAU + phase * 1.9)
    return a * 0.7 + b * 0.3


def build_sailboat_grids(origin_xz=(0.0, 0.0), yaw=0.0, roll=0.0, sail_blue=False, t=0.0) -> list[SurfGrid]:
    """scale_ship.ts `scaleShip` (sail_blue) / `scaleShipNamed(.., boatTwo.sail)` (cream), afloat at `origin_xz` with bow
    heading `yaw` (radians from +x toward +z) and heeled `roll` radians (the wind's heel is spec.heel 0.2)."""
    L = SLOOP
    H = HullLines(L)
    cloth = SAIL_BLUE if sail_blue else SAIL_CREAM
    C = dict(SHIP_INK, cloth=cloth)
    ch, sh = math.cos(yaw), math.sin(yaw)
    gx, gz = np.array([ch, 0, sh]), np.array([-sh, 0, ch])
    gy = np.array([0, 1.0, 0])
    gy, gz = gy * math.cos(roll) + gz * math.sin(roll), gz * math.cos(roll) - gy * math.sin(roll)
    G = Frame((origin_xz[0], 0.0, origin_xz[1]), gx, gy, gz)
    W = unit([WIND[0], 0, WIND[1]])
    wl = unit([float(np.dot(W, G.x)), 0, float(np.dot(W, G.z))])
    out = []
    W3 = lambda P: G.pt(P)

    def surf(pos_local, paint, nu, nv, two_sided, outline=0.02, bord=False):
        g = build_surface(lambda U, Vv: W3(pos_local(U, Vv)), paint, nu=nu, nv=nv, outline=0.0 if two_sided else outline, two_sided=two_sided)
        res = [g]
        if bord:
            res += border(g.pos, 0.012)
        return res

    # ---- hull, deck, bulwarks, transom, rails, rudder
    out += surf(lambda U, Vv: H.skin(U, Vv), H.paint(C), 72, 40, False, outline=0.03)
    dl = L["bulwark"] * L["freeboard"]

    def deck_edge(u, v):
        p = H.skin(u, np.full_like(u, v))
        return np.stack([p[..., 0], p[..., 1] - dl, p[..., 2] * 0.93], -1)

    def deck_point(U, Vv):
        camber = Vv * (1 - Vv) * 4 * 0.025 * L["beam"]
        return deck_edge(U, 1.0) * (1 - Vv[..., None]) + deck_edge(U, 0.0) * Vv[..., None] + np.stack([0 * U, camber, 0 * U], -1)

    deck_paint = lambda u, v: mixc(C["deck"], np.asarray(C["deck"]) * 0.8, ss(0.4, 0.47, np.abs(fract(v * 14) - 0.5)))
    out += surf(deck_point, deck_paint, 40, 6, True)
    for vv in (1.0, 0.0):
        out += surf(lambda U, Vv, vv=vv: H.skin(U, np.full_like(U, vv)) * (1 - Vv[..., None]) + deck_edge(U, vv) * Vv[..., None],
                    np.asarray(C["hull"]) * 0.8, 40, 2, True)

    def transom(U, Vv):
        stern = H.section(np.zeros_like(U), U)
        top = H.section(np.zeros_like(U), np.zeros_like(U)) * (1 - U[..., None]) + H.section(np.zeros_like(U), np.ones_like(U)) * U[..., None]
        return stern * (1 - Vv[..., None]) + top * Vv[..., None]

    def transom_paint(u, v):
        across = np.abs(u - 0.5)
        lights = (1 - ss(0.3, 0.34, np.abs(fract(u * 9) - 0.5) * 2)) * (ss(0.8, 0.82, v) * (1 - ss(0.92, 0.94, v)))
        win = lights * (1 - ss(0.24, 0.26, across))
        base = mixc(np.asarray(C["hull"]) * 0.9, C["trim"], np.maximum(ss(0.955, 0.965, v), ss(0.76, 0.77, v) * (1 - ss(0.785, 0.795, v))))
        return mixc(base, (0.98, 0.84, 0.42), win)

    out += surf(transom, transom_paint, 20, 3, True, bord=True)
    rail_g = 0.035 + 0.02 * L["freeboard"]
    for vv in (1.0, 0.0):
        out.append(strand(lambda m, vv=vv: W3(H.skin(np.asarray(m, float), np.full(np.shape(m), vv))), rail_g, C["trim"], 48, 8,
                          aspect=0.8, up=G.y, outline=0.02))
    keel0 = H.section(np.array(0.0), np.array(0.5))
    top_y = 0.65 * L["freeboard"]

    def rudder(U, Vv):
        y = keel0[1] + (top_y - keel0[1]) * U
        post = np.stack([keel0[0] + (y - keel0[1]) * -0.18, y, 0 * U], -1)
        chord = (0.16 * L["depth"] + 0.1) + ((0.05 * L["depth"] + 0.04) - (0.16 * L["depth"] + 0.1)) * U
        return post - np.stack([chord * Vv, 0 * U, 0 * U], -1)

    out += surf(rudder, np.asarray(C["hull"]) * 0.75, 6, 4, True, bord=True)

    # ---- the mast (plan 1: [[0.6, 1]]), a fore-and-aft gaff rig (tiers 0), two jibs, the bowsprit
    def spar(a, b, girth, taper, tips, both=False):
        a, b = np.asarray(a, float), np.asarray(b, float)
        gfn = (lambda m: girth * (1 - np.abs(np.asarray(m) * 2 - 1) * taper)) if both else (lambda m: girth * (1 - np.asarray(m) * taper))
        return strand(lambda m: W3(a[None, :] + np.asarray(m)[:, None] * (b - a)[None, :]), gfn, C["spar"], 10, 10, tips=tips,
                      up=G.vec([0, 1, 0.3]), outline=0.015)

    mu, h = 0.6, L["mast_height"]
    deck_at = lambda u: float(H.sheer_at(np.array(u))) - L["bulwark"] * L["freeboard"]
    xm, y0 = float(H.x(np.array(mu))), deck_at(mu)
    foot, top = np.array([xm, y0 - 0.4, 0]), np.array([xm - math.sin(L["mast_rake"]) * h, y0 + h, 0])
    at = lambda f: foot + (top - foot) * f
    mg = 0.022 * L["mast_height"] + 0.03
    out.append(spar(foot, top, mg, 0.5, ("open", ("round", 0.03))))
    ropes = []
    half = float(H.half(np.array(mu)))
    for side in (-1, 1):
        for k in range(4):
            chain_pt = np.array([xm - 0.12 * h * (k / 3) + 0.04 * h, float(H.sheer_at(np.array(mu))) - 0.05, side * (half + 0.06)])
            ropes.append((at(0.6) + np.array([0, 0, side * mg]), chain_pt))
    # Gaff rig (ship.ts gaffRig, fore = true, aftermost = true)
    swing = min(max(wl[2] * 2.2, -1), 1) * 1.0
    aft = np.array([-math.cos(swing), 0, math.sin(swing)])
    boom_len = 0.5 * L["length"] * (h / L["mast_height"])
    peak = 0.55
    gaff_dir = aft * math.cos(peak) + np.array([0, math.sin(peak), 0])
    gaff_len = boom_len * 0.62
    boom0, throat = at(0.1), at(0.82)
    sg = 0.45 * mg
    out.append(spar(boom0, boom0 + aft * boom_len, sg, 0.25, ("open", ("round", 0.05)), True))
    out.append(spar(throat, throat + gaff_dir * gaff_len, sg * 0.85, 0.25, ("open", ("round", 0.05)), True))
    sidev = np.array([aft[2], 0, -aft[0]])
    fill = float(np.dot(wl, sidev))
    flut = L["flutter"]

    def gaff_point(U, Vv):
        flat = (boom0 + aft * (U * boom_len * 0.97)[..., None]) * (1 - Vv[..., None]) + (throat + gaff_dir * (U * gaff_len * 0.97)[..., None]) * Vv[..., None]
        belly = _powz(np.sin(U * math.pi), 0.8) * _powz(np.sin((Vv * 0.8 + 0.1) * math.pi), 0.7)
        fl = _fluttering(U, Vv, 0.0, t) * (flut * (0.35 + (1 - abs(fill)) * 0.9)) * (U * _powz(np.sin(Vv * math.pi), 0.5))
        return flat + sidev * (belly * fill * L["billow"] * boom_len + fl)[..., None]

    def cloth_paint(kind):
        cl, team = np.asarray(C["cloth"]), np.asarray(C["team"])

        def f(u, v):
            panels = np.abs(fract(u * 9) - 0.5)
            c = mixc(cl, cl * 0.86, ss(0.43, 0.49, panels))
            tabling = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v))
            c = mixc(cl * 0.82, c, ss(0.015, 0.035, tabling))
            band = (1 - ss(0.1, 0.12, np.abs(u - 0.55))) if kind == "gaff" else ss(0.82, 0.84, v)
            return mixc(c, team, band)

        return f

    out += surf(gaff_point, cloth_paint("gaff"), 22, 16, True, bord=True)
    ropes.append((at(1.0), boom0 + aft * boom_len))
    ropes.append((at(0.97), throat + gaff_dir * gaff_len))
    stem_x = float(H.section(np.array(1.0), np.array(0.0))[0])
    sa = 0.26
    sprit_root = np.array([stem_x - 0.08 * L["length"], float(H.sheer_at(np.array(1.0))) - 0.15, 0])
    sprit_tip = sprit_root + np.array([math.cos(sa), math.sin(sa), 0]) * (L["bowsprit"] + 0.08 * L["length"])
    out.append(spar(sprit_root, sprit_tip, 0.6 * mg, 0.55, ("open", ("round", 0.05))))
    fore_at = lambda f: top + (np.array([top[0] + math.sin(L["mast_rake"]) * h, deck_at(mu) - 0.4, 0]) - top) * (1 - f)
    for j in range(L["jibs"]):
        tack = sprit_root + (sprit_tip - sprit_root) * (1 - 0.28 * j)
        head = fore_at(0.8 - 0.14 * j)
        ropes.append((head, tack))
        luff = head - tack
        jsw = min(max(wl[2] * 2, -1), 1)
        clew = (tack + (head - tack) * 0.08) + np.array([-abs(luff[0]) * 0.46, 0, 0]) + np.array([0, 0, jsw * abs(luff[1]) * 0.16])
        n0 = unit(np.cross(luff, clew - tack))
        jfill = float(np.dot(wl, n0))
        width = abs(luff[1]) * 0.5

        def jib_point(U, Vv, tack=tack, head=head, clew=clew, n0=n0, jfill=jfill, width=width):
            flat = (tack + (head - tack) * U[..., None]) * (1 - Vv[..., None]) + clew * Vv[..., None]
            belly = _powz(np.sin(U * math.pi), 0.7) * (Vv * (1 - Vv) * 4)
            fl = _fluttering(U, Vv, 0.7, t) * (flut * (Vv * (1 - Vv)))
            return flat + n0 * (belly * jfill * width * L["billow"] * 1.6 + fl)[..., None]

        out += surf(jib_point, cloth_paint("jib"), 20, 10, True, bord=True)
    ropes.append((fore_at(0.62), np.array([stem_x - 0.02, float(H.sheer_at(np.array(1.0))), 0])))
    for side in (-1, 1):
        q = 0.1
        ropes.append((top, np.array([float(H.x(np.array(q))), float(H.sheer_at(np.array(q))), side * float(H.half(np.array(q)))])))
    # Pennant at the truck, streaming downwind (team colour, two-sided, border outline).
    root = top + np.array([0, 0.08, 0])
    pside = np.array([wl[2], 0, -wl[0]])
    plen, pw = 0.45 * L["mast_height"], 0.06 * L["mast_height"]

    def pennant(U, Vv):
        wave = np.sin((U * 2.2 - t * 1.9) * TAU)
        wave2 = np.sin((U * 4.1 - t * 3.3) * TAU)
        wdt = pw * (1 - U * 0.85)
        along = root + wl * (U * plen)[..., None] + pside * ((wave + wave2 * 0.3) * U * plen * 0.08)[..., None]
        return along + np.array([0, 1.0, 0]) * ((Vv - 0.5) * wdt)[..., None] + np.array([0, 1.0, 0]) * (U * U * -plen * 0.12)[..., None]

    team = np.asarray(C["team"])
    out += surf(pennant, lambda u, v: mixc(team, team * 0.7, ss(0.45, 0.55, np.abs(v - 0.5) * 2 + u * 0.3)), 16, 2, True, bord=True)
    rope_w = (0.012 + 0.0015 * L["mast_height"]) * 0.5
    for a, b in ropes:
        out.append(strand(line_spine(W3(a), W3(b)), rope_w, C["rope"], 4, 4, tips=("open", "open"), outline=0.0))
    return out


# ======================================================================================= the 64-count dance stage

# lineup_shots.ts: tempo, formations, cameras
BPM = 120
BEAT = 60.0 / BPM
BAR, BARS = 4 * BEAT, 16
PERIOD = BARS * BAR
LINE = ["fiddler", "mask", "islander", "bruiser", "stilt"]
_DIAG = [(0, 18), (-6, 9), (-12, 0), (-18, -9), (-24, -18)]
PLACES = {
    "V": [(-16, 30), (-8, 15), (0, 0), (-8, -12), (-16, -24)],
    "line": [(-8, 26), (-2, 13), (0, 0), (-2, -13), (-8, -26)],
    "diagonal": _DIAG,
    "diagonalLeft": [(x, z + 4) for x, z in _DIAG],
    **{f"solo{k}": [((x + 8) if j == k else x, z) for j, (x, z) in enumerate(_DIAG)] for k in range(5)},
}
ATTACK_COUNTS = dict(slam=12, grip=22, release=24, lands=30)
SINGLE = dict(fiddler=(26, 3.2), mask=(31, 3.4), islander=(30, 3.4), bruiser=(30, 3.4), stilt=(40, 5.8))
UP, OUT, LOW = (0.2, 0.76, 0.12), (0.2, 0.28, 0.76), (0.45, 0.05, 0.6)
HIGH_OUT, CROWN = (0.1, 0.55, 0.85), (0.15, 0.72, 0.3)


def beat(c):
    return c * BEAT


def lens(eye, target, fov):
    return dict(eye=tuple(float(x) for x in eye), target=tuple(float(x) for x in target), fov_y=float(fov))


def raised(front, z, height, distance, pitch, fov):
    p = math.radians(pitch)
    x = front + distance
    return lens((x, height, z), (x - 10 * math.cos(p), height - 10 * math.sin(p), z), fov)


GROUP = {
    "wide": dict(V=raised(0, 3, 20, 34, 15, 0.8), line=raised(0, 0, 24, 40, 17, 0.8), lineLow=raised(0, 0, 24, 40, 17, 0.8),
                 lineClose=raised(0, 0, 22, 44, 13, 0.8), diagonal=raised(0, 9, 20, 30, 22, 0.8), diagonalIn=raised(0, 9, 20, 28, 22, 0.8)),
    "square": dict(V=raised(0, 3, 40, 46, 22, 0.8), line=raised(0, 0, 40, 50, 22, 0.8), lineLow=raised(0, 0, 40, 53, 22, 0.8),
                   lineClose=raised(0, 0, 40, 50, 22, 0.8), diagonal=raised(0, 9, 36, 38, 22, 0.8), diagonalIn=raised(0, 9, 36, 39, 22, 0.8)),
}


def single(variant, at):
    d, aim = SINGLE.get(variant, SINGLE["islander"])
    return lens((at[0] + 1.2 * d, 3, at[1]), (at[0], aim + 1.5, at[1]), 0.4)


def edit(fmt="wide"):
    G = GROUP[fmt]
    cuts = [(beat(0), dict(kind="move", name="open", frm=G["V"], to=G["line"], start=beat(4), end=beat(8))),
            (beat(16), dict(kind="move", name="throw", frm=G["lineLow"], to=G["lineClose"], start=beat(16), end=beat(26))),
            (beat(33), dict(kind="still", name="face", lens=single(LINE[2], PLACES["line"][2]))),
            (beat(34), dict(kind="move", name="chorus", frm=G["line"], to=G["diagonalIn"], start=beat(34), end=beat(46)))]
    cuts += [(beat(48 + 2 * k), dict(kind="still", name=f"solo{k}", lens=single(v, PLACES[f"solo{k}"][k]))) for k, v in enumerate(LINE)]
    cuts += [(beat(58), dict(kind="move", name="button", frm=G["diagonal"], to=G["V"], start=beat(58), end=beat(62)))]
    return cuts


def _film_ease(u):  # recipes/film.ts `ease`: the square ease in and out
    return 2 * u * u if u < 0.5 else 1 - 2 * (1 - u) * (1 - u)


def shot_at(t, fmt="wide"):
    u = t % PERIOD
    cur = None
    for at, shot in edit(fmt):
        if u >= at:
            cur = shot
    if cur["kind"] == "still":
        return cur["name"], cur["lens"]
    k = _film_ease(min(max((u - cur["start"]) / (cur["end"] - cur["start"]), 0), 1))
    a, b = cur["frm"], cur["to"]
    mixv = lambda p, q: tuple(pp + (qq - pp) * k for pp, qq in zip(p, q))
    return cur["name"], lens(mixv(a["eye"], b["eye"]), mixv(a["target"], b["target"]), a["fov_y"] + (b["fov_y"] - a["fov_y"]) * k)


def _ease(x, p):
    """routine.ts smooth ease of power p (the manner's `snap`)."""
    x = min(max(x, 0.0), 1.0)
    a, b = x ** p, (1 - x) ** p
    return a / (a + b) if a + b > 0 else x


def _track(keys, c, initial, arrive_counts, snap):
    """A channel: each key lands on its count and holds until the next; it arrives over `over` counts (or the manner's
    arrive) with the smooth ease. keys: (at, value, over|None) sorted by at; c wraps into the loop, the last key holds
    across the seam (the button is held still across it)."""
    val = initial
    # The loop's seam: start from the value the last key leaves.
    for at, value, over in keys:
        val = value
    v = val
    for at, value, over in keys:
        o = over if over is not None else arrive_counts
        start = at - o
        if c < start:
            break
        v = v + (value - v) * _ease((c - start) / o, snap) if isinstance(value, float) else value
    return v


def _vec_track(keys, c, arrive_counts, snap):
    """The same for vector values (a place or an aim): blended component-wise."""
    v = np.asarray(keys[-1][1], float)
    for at, value, over in keys:
        o = over if over is not None else arrive_counts
        start = at - o
        if c < start:
            break
        v = v + (np.asarray(value, float) - v) * _ease((c - start) / o, snap)
    return v


def dance_state(t: float) -> dict:
    """The lineup at loop time t (crab_lineup.ts DANCE + ATTACK_COUNTS + lineup_shots.ts cameras): each member's place,
    and the stilt's (member 4) pose channels, ready for `build_stilt_grids`."""
    u = t % PERIOD
    c = u / BEAT
    arrive = 0.15 / BEAT  # manner.arrive 0.15 s
    snap = 4.0  # manner.snap 4
    members = []
    goes = [(8, "line", 4), (38, "diagonal", 4), (42, "diagonalLeft", 1), (43, "diagonal", 1), (48, "solo0", 1), (50, "solo1", 1),
            (52, "solo2", 1), (54, "solo3", 1), (56, "solo4", 1), (62, "V", 4)]
    for k in range(5):
        place = _vec_track([(at, PLACES[name][k], over) for at, name, over in goes], c, arrive, 2.0)
        level_keys = [(1, 0.0), (8, -0.6), (13, 0.0)]
        for a, side in ((16, 1), (18, -1), (26, 1), (28, -1), (38, 1), (40, -1)):
            level_keys += [(a, 1.0), (a + 1, -0.5)]
        level_keys += [(30, 1.0 if k in (0, 2, 4) else -1.0), (31, -1.0), (32, 0.0), (42, 0.0), (43, -1.0), (44 + 0.5 * k, 1.0),
                       (47, 0.0), (48, -0.3), (58, 0.0), (62, 1.0)]
        if k == 2:
            level_keys += [(52, 0.6)]
        level_keys.sort(key=lambda x: x[0])
        lean_keys = [(2, 1.0), (3, -1.0), (4, 0.0)]
        for a, side in ((16, 1), (18, -1), (26, 1), (28, -1), (38, 1), (40, -1)):
            lean_keys += [(a, 0.0), (a + 1, float(side))]
        lean_keys += [(30, 0.0), (42, 0.0), (47, -1.0 if k <= 2 else 1.0), (48, 0.0)]
        if k == 2:
            lean_keys += [(52, -0.6), (54, 0.0)]
        lean_keys.sort(key=lambda x: x[0])
        claw_keys = [(1, None)]
        for a in (16, 18, 26, 28, 38, 40):
            claw_keys += [(a, UP), (a + 1, LOW)]
        claw_keys += [(30, UP if k in (0, 2, 4) else LOW), (31, None), (42, OUT), (43, None), (44 + 0.5 * k, UP), (47, OUT), (48, LOW),
                      (58, None), (62, CROWN if k == 2 else UP)]
        if k == 2:
            claw_keys += [(52, HIGH_OUT)]
        claw_keys.sort(key=lambda x: x[0])
        face_keys = [(40, 0.4, 1), (42, 0.0, 1)] + ([(52, 0.4, 1), (54, 0.0, 1)] if k == 2 else [])
        face_keys.sort(key=lambda x: x[0])
        level = _track([(a, v, None) for a, v in level_keys], c, 0.0, arrive, snap)
        lean = _track([(a, v, None) for a, v in lean_keys], c, 0.0, arrive, snap)
        face = _track(face_keys, c, 0.0, arrive, snap)
        # The claw: its weight (rest 0 .. raised 1) and its aim (held from the last raised key).
        wkeys = [(a, 0.0 if v is None else 1.0, None) for a, v in claw_keys]
        claw_raise = _track(wkeys, c, 0.0, arrive, snap)
        aim = UP
        for a, v in claw_keys:
            if c >= a - arrive and v is not None:
                aim = v
        members.append(dict(name=LINE[k], place=(float(place[0]), float(place[1])), level=level, lean=lean, face=face,
                            claw_raise=claw_raise, claw_aim=aim))
    # Clicks: snaps every half count; the great claw opens over a quarter count before each and shuts on it.
    clicks = [(a, 1) for a in (1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 58.5, 59.5)] + [(10, 4), (17, 2), (19, 2), (27, 2), (29, 2), (39, 2), (41, 2), (42, 2), (60, 4), (56, 4)]
    open_ = 0.0
    for a, n in clicks:
        for j in range(n):
            s = a + 0.5 * j
            if s - 0.25 <= c <= s:
                open_ = max(open_, (c - (s - 0.25)) / 0.25)
    # Claw Crush: three counts from its first movement to the landing on 12 (windup 3 beats - 0.3 s, strike 0.3 s),
    # held 0.45 s, recovering over 0.5 s. Throw: the grip closes on 22, lets go on 24, lands on 30.
    sl0, sl1 = beat(ATTACK_COUNTS["slam"]) - 3 * BEAT, beat(ATTACK_COUNTS["slam"])
    if u < sl0:
        slam = 0.0
    elif u < sl1:
        slam = (u - sl0) / (sl1 - sl0)
    else:
        slam = 1.0 - float(ss(sl1 + 0.45, sl1 + 0.95, u))
    grip, release, lands = (beat(ATTACK_COUNTS[x]) for x in ("grip", "release", "lands"))
    shot, cam = shot_at(t)
    st = members[4]
    return dict(
        t=t, loop_t=u, count=c, bar=int(c // 4) + 1, members=members, shot=shot, camera=cam,
        slam=slam, slam_lands=sl1, grip=grip, release=release, boats_land=lands,
        throw=0.0 if u < release else min((u - release) / (lands - release), 1.0),
        stilt=dict(origin_xz=st["place"], yaw=st["face"], lift=0.5 * st["level"], lean=st["lean"], claw_raise=st["claw_raise"],
                   claw_open=open_, slam=slam),
    )
