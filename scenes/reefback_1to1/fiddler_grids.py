#!/usr/bin/env python3
"""Exact 1-to-1 port of the Reefback Titan's `fiddler` variant to parametric `SurfGrid`s.

Every strand / surface below is translated line for line from the Phase-5 TypeScript (same control points, girths,
sections, tips and `paint(m, v)` equations), posed by the same rig numbers (`examples/bosses/titan/numbers.ts`,
`rig.ts`) with the fiddler variant's overrides (`reefback_titan.ts`, `variants.fiddler`):

  carapace/pebble.ts   titan            dark oxblood pebble, cream belly, black rim, two growth lines
  legs/slim.ts         legL0..legR3     8 slim 3-segment IK legs, cream bands + black rings at the joints
  claws/fiddler.ts     crusherArm, crusherPalm, crusherDactyl   the great banner claw
  claws/base.ts        cutterArm, cutterPalm, cutterFixed, cutterDactyl   (`cutterOf`: the small pincer)
  face/jitter.ts       stalkR/L (bent), toothR/L
  lib/stalk_eyes.ts    eyeR/L (balls + pupils + glint), lidR/L, cheekR/L (lune lids)
  back/lighthouse.ts   rock, lighthouse, gallery, lantern, gull0..gull4

Library laws ported verbatim from 753f5fc6: `chain` (src/geom/limb.ts), `bent` (src/geom/bend.ts), `spiralLine`
(src/geom/spiral.ts), `strand` tips (src/map/sweep.ts `tipLaw`), `palm.frame` (sweep.ts `frame`), `lookOf`.

What is NOT ported (it is noise or a clock, not shape): the `alive` idle drift, `tremor`, the restless `dart` clock and
the expression score's moods. The pose is the score's resting cast (`CAST` base) with both eyes on the audience. The
slam is an approximation of the `lunge` law (src/geom/attack.ts is not in the base file list): wind-up pulls the wrist
back by `crushCoil` and up by `crushRise`, the strike lands it `crushLead` short of the disc centre at height 0.7.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np

_HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(_HERE.parent / "reefback_lineup"))
from wb_raster import INK, SurfGrid, build_strand, build_surface, through  # noqa: E402

TAU = 2.0 * math.pi
F32 = np.float32

# ---- inks: the base S.ink with the fiddler variant's overrides (reefback_titan.ts `variants.fiddler.numbers.ink`) ----
I = {k: np.asarray(v, F32).copy() for k, v in INK.items()}
I["brick"] = np.array([0.34, 0.14, 0.14], F32)      # the body darkens to oxblood ...
I["brickDark"] = np.array([0.16, 0.09, 0.11], F32)  # ... and near-black
I["accent"] = np.array([0.78, 0.22, 0.12], F32)     # the great claw: the one accent, vermilion-brick

# ---- numbers (titan/numbers.ts `S`, with pebble's carapace.height 1.7 and fiddler claws' numbers) ----
RIDE, FLOOR = 1.35, -1.7
C_FROM, C_TO, C_WIDTH, C_HEIGHT = -1.6, 5.0, 4.1, 1.7
LEG_ROOTS = (3.2, 2.0, 0.8, -0.4)
LEG_FEET = ((6.8, 8.2), (4.0, 9.6), (0.8, 9.9), (-2.6, 9.0))
LEG_LENGTHS = (4.0, 3.8, 1.6)
CRUSHER, CUTTER, CLAW_FAT, CLAW_PALM, ARM_LENGTHS = 2.4, 0.75, 0.6, 2.9, (2.5, 2.4)
CRUSH_CENTRE, CRUSH_RISE, CRUSH_COIL = (9.6, 5.6), 0.4, 3.0
OWN_AUDIENCE = (23.0, 27.0, 21.0)  # rig.ts: where the game camera stands when the crab is at home

# claws/fiddler.ts
LEN, FAT = 3.6, 0.95
GIRTH = ((0, 0.55), (0.12, 0.85), (0.3, 1.0), (0.45, 0.95), (0.56, 0.7), (0.66, 0.42), (0.85, 0.28), (1, 0.1))
SIDE = ((0, 0), (0.5, 0), (0.62, -0.4), (0.85, -0.42), (1, -0.2))
IMPACT, HINGE, DACTYL, HINGE_OUT, DACTYL_WIDE = 0.1, 0.55, 0.5, 0.45, 1.1
BANNER = {"wrist": (0.6, 1.2, 2.7), "along": (-0.3, 0.92, 0.15)}  # `fiddler` = fiddlerWith({...})

# face/jitter.ts EYES (R leads: taller, bigger) and the resting CAST
EYES = (
    {"tag": "R", "side": 1, "root": (4.35, 0.9, 0.95), "length": 4.0, "girth": (0.2, 0.13), "radius": 0.72},
    {"tag": "L", "side": -1, "root": (4.3, 0.9, -0.95), "length": 3.6, "girth": (0.19, 0.12), "radius": 0.66},
)
REST = {"upper": 0.1, "lower": 0.0, "slant": 0.0, "pupil": 0.42, "swell": 1.0, "tall": 1.0, "lean": 0.06, "aside": 0.0,
        "spread": 0.1, "bow": 0.0, "crane": 0.12, "cross": 0.0, "jaw": 0.1, "sneer": 0.0, "flush": 0.0}
BELOW, TURN, SLIDE, FOLLOW, LID_MIN, LID_BACK = 0.17, 0.2, 0.32, 0.45, 0.06, -0.4
MOUTH = {"hinge": (4.74, 0.8, -0.1), "tip": (4.99, 0.18, -0.1)}

# back/lighthouse.ts TOWER
TOWER = {"foot": (-0.9, 1.55, -0.7), "height": 6.4, "girth": (1.05, 0.72), "lean": (-0.26, 1.0, -0.2), "size": 1.0, "gulls": 5}

# Keyline hull thickness (world units) per size class: the TS hull is screen-sized; these read the same at the
# lineup's 30-unit camera distance (big masses get the heavy line, gulls and rails a hairline).
OUT_BIG, OUT_MID, OUT_FINE = 0.06, 0.04, 0.018

# ---------------------------------------------------------------------------------------------------------------------
# Small exact helpers (numpy mirrors of the TS expression ops)


def v3(*a) -> np.ndarray:
    return np.array(a if len(a) == 3 else a[0], F32)


def unit(v: np.ndarray) -> np.ndarray:
    """limb.ts `unit`: v / max(|v|, 1e-6)."""
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)


def rotate_about(v: np.ndarray, axis: np.ndarray, ang: float) -> np.ndarray:
    """Rodrigues: v turned by `ang` about unit `axis` (right-handed), as `rotateAbout`."""
    c, s = math.cos(ang), math.sin(ang)
    return v * c + np.cross(axis, v) * s + axis * float(np.dot(axis, v)) * (1.0 - c)


def sstep(e0: float, e1: float, x):
    """GLSL smoothstep, edges in either order (jitter/slim use smoothstep(0.05, 0, x))."""
    t = np.clip((np.asarray(x, F32) - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def cut(x, at, w: float = 0.006):
    """ink.ts `cut`: a crisp edge, 1 where x > at (one pixel wide in TS; `w` in parameter units here)."""
    return sstep(at - w, at + w, x)


def mixc(a, b, t):
    """mix(a, b, t) for colours: a, b (3,) or (N, 3); t (N,)."""
    t = np.asarray(t, F32)[..., None]
    return np.asarray(a, F32) * (1.0 - t) + np.asarray(b, F32) * t


def mottle(m, v):
    """ink.ts `mottle` (dark brick blots)."""
    a = np.sin(m * 23.0 + np.sin(v * 31.0) * 1.7)
    b = np.sin(v * 41.0 + np.sin(m * 17.0) * 1.3)
    return cut(a * b, 0.575, 0.02)


def mortar(m, v, courses: float, round_: float):
    """back/lighthouse.ts `mortar` verbatim."""
    course = 1.0 - cut(np.abs(np.mod(m * courses, 1.0) - 0.5), 0.06)
    joint = (1.0 - cut(np.abs(np.mod(v * round_ + np.floor(m * courses) * 0.5, 1.0) - 0.5), 0.06)) * 0.7
    return np.maximum(course, joint)


def key_at(table, m):
    """fiddler.ts `keyAt` / `keys`: piecewise linear, held past the ends."""
    xs = np.array([k[0] for k in table], F32)
    ys = np.array([k[1] for k in table], F32)
    return np.interp(np.asarray(m, F32), xs, ys).astype(F32)


def tip(spec):
    """strand.ts `canonicalTip` -> wb_raster tip tuple (defaults: round 0.05, point 0.12)."""
    if spec == "round":
        return ("round", 0.05)
    if spec == "point":
        return ("point", 0.12)
    if spec == "open":
        return "open"
    kind, length = next(iter(spec.items()))
    return (kind, float(length))


class Frame:
    """A rigid frame (o; x, y, z): `local(p)` = o + x p.x + y p.y + z p.z, `rot(d)` turns a direction."""

    def __init__(self, o, x, y, z):
        self.o, self.x, self.y, self.z = (np.asarray(a, F32) for a in (o, x, y, z))

    def rot(self, d) -> np.ndarray:
        d = np.asarray(d, F32)
        return d[..., 0:1] * self.x + d[..., 1:2] * self.y + d[..., 2:3] * self.z

    def local(self, p) -> np.ndarray:
        return self.o + self.rot(p)


# ---------------------------------------------------------------------------------------------------------------------
# Library laws (753f5fc6:src/geom/limb.ts, bend.ts, spiral.ts)


def two_bone(root, target, a, b, bend):
    toward = target - root
    e = unit(toward)
    d = float(np.clip(np.linalg.norm(toward), max(abs(a - b), 1e-5), a + b))
    cos_a = float(np.clip((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0))
    sin_a = math.sqrt(max(1.0 - cos_a * cos_a, 0.0))
    n = unit(bend - e * float(np.dot(bend, e)))
    knee = root + (e * cos_a + n * sin_a) * a
    return knee, knee + unit(target - knee) * b


def chain(root, target, lengths, bend, foot=(0.0, -1.0, 0.0)):
    """limb.ts `chain`: joints and knots (arc fractions)."""
    root, target, bend = (np.asarray(x, F32) for x in (root, target, bend))
    if len(lengths) == 2:
        knee, tip_ = two_bone(root, target, lengths[0], lengths[1], bend)
        joints = [root, knee, tip_]
    else:
        a, b, c = lengths
        ankle_target = target - unit(np.asarray(foot, F32)) * c
        knee, ankle = two_bone(root, ankle_target, a, b, bend)
        joints = [root, knee, ankle, ankle + unit(target - ankle) * c]
    total = float(sum(lengths))
    knots = [0.0]
    for i, l in enumerate(lengths):
        knots.append(1.0 if i == len(lengths) - 1 else (knots[i] * total + l) / total)
    return joints, knots


def polyline(m, joints, knots):
    m = np.clip(np.asarray(m, F32), 0.0, 1.0)
    J = np.stack(joints)
    return np.stack([np.interp(m, knots, J[:, k]) for k in range(3)], axis=-1).astype(F32)


_GAUSS = ((0.0694318442, 0.1739274226), (0.3300094782, 0.3260725774), (0.6699905218, 0.3260725774), (0.9305681558, 0.1739274226))


def bent(root, along, a, b, length, lean=(0, 0), bow=(0, 0), crook=(0, 0), sharp=2.0):
    """bend.ts `bent`: heading = Exp_along(lean + bow (1-(1-m)^2) + crook m^sharp); spine = root + L * int heading."""
    root, along, a, b = (np.asarray(x, F32) for x in (root, along, a, b))

    def heading(s):
        s = np.asarray(s, F32)
        w_bow = 1.0 - (1.0 - s) ** 2
        w_crook = np.power(np.maximum(s, 0.0), sharp)
        ta = lean[0] + bow[0] * w_bow + crook[0] * w_crook
        tb = lean[1] + bow[1] * w_bow + crook[1] * w_crook
        size = np.sqrt(ta * ta + tb * tb + 1e-8)
        k = np.sin(size) / size
        return along * np.cos(size)[..., None] + (a * ta[..., None] + b * tb[..., None]) * k[..., None]

    def spine(m):
        m = np.asarray(m, F32)
        acc = sum(heading(m * x) * w for x, w in _GAUSS)
        return root + acc * (m * length)[..., None]

    return spine, heading


def spiral_line(length, curl, taper, girth, out, toward):
    """spiral.ts `spiralLine`: a tapered tube on a logarithmic spiral in the (out, toward) plane; up = out x toward."""
    o = unit(np.asarray(out, F32))
    w = np.asarray(toward, F32)
    w = unit(w - o * float(np.dot(o, w)))
    sd = np.cross(o, w)
    k = math.log(taper) / max(curl, 1e-4)
    q = math.sqrt(1.0 + k * k)
    rho0 = length * k / (q * (taper - 1.0))

    def spine(m):
        g = 1.0 + np.asarray(m, F32) * (taper - 1.0)
        th = np.log(g) / k
        re, im = g * np.cos(th) - 1.0, g * np.sin(th)
        al = rho0 * (k * re + im) / q
        ac = rho0 * (k * im - re) / q
        return o * al[..., None] + w * ac[..., None]

    return spine, (lambda m: girth * (1.0 + np.asarray(m, F32) * (taper - 1.0))), sd


def strand_frame(spine, girth_m, aspect, up, m, v, rho, tip0=None, tip1=None):
    """sweep.ts `Body.frame(vec3(m, v, rho))` on a straight-ish strand: o on the ring at v (rho of the way out),
    x the tangent, y the in-plane outward normal at v, z = x cross y."""
    h = 1e-3
    p = spine(np.array([m], F32))[0]
    t = unit(spine(np.array([m + h], F32))[0] - spine(np.array([m - h], F32))[0])
    d = unit(up - t * float(np.dot(up, t)))
    s = np.cross(t, d)
    closure = 1.0
    for tp, x in ((tip0, m), (tip1, 1.0 - m)):
        if isinstance(tp, tuple) and tp[0] == "round":
            q = min(max(1.0 - x / tp[1], 0.0), 1.0)
            closure *= math.sqrt(max(1.0 - q * q, 0.0))
    A = girth_m * closure
    ang = TAU * v
    c, sn = math.cos(ang), math.sin(ang)
    pos = p + s * (A * c) + d * (A * aspect * sn)
    # ellipse (squareness 2) gradient: (x * aspect, y) in (side, dorsal) for x = cos, y = sin
    radial = unit(s * (c * aspect) + d * sn)
    return Frame(p + (pos - p) * rho, t, radial, np.cross(t, radial))


# ---------------------------------------------------------------------------------------------------------------------
# The crab


def _paint_const(col):
    return lambda u, v: np.broadcast_to(col, (len(u), 3))


def build_fiddler_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0,
                        slam=0.0, audience=None, res=1.0) -> list[SurfGrid]:
    """Every fiddler strand as a `SurfGrid`, posed.

    origin_xz, yaw: where the crab stands and which way it faces (yaw radians about +y; 0 faces +x).
    t: seconds (gull wheels and flaps, the teeth's chatter: the TS clocks verbatim).
    lift: extra ride height. lean: rig.ts `lean` (-0.6 reared back, 1 driven into the slam), pitching the body by -0.12 lean.
    claw_raise: the display wave's weight (fiddler.ts `wave`, 0..1). claw_open: dactyl gape toward DACTYL_WIDE (0..1).
    slam: Claw Crush progress, 0 rest -> 0.6 cocked (posture p = 1) -> 1 landed (q = 1).
    audience: world point the eyes play to (default: the game camera at home). res: grid density factor.
    """
    G = lambda n: max(4, int(round(n * res)))  # noqa: E731
    grids: list[SurfGrid] = []

    # ---- the ground and body frames (rig.ts: origin = g.o + g.y (ride + bob); pitch rotateAbout(_, z, -0.12 lean)) ----
    cy, sy = math.cos(yaw), math.sin(yaw)
    gx, gy, gz = v3(cy, 0.0, -sy), v3(0.0, 1.0, 0.0), v3(sy, 0.0, cy)
    ground = Frame(v3(origin_xz[0], 0.0, origin_xz[1]), gx, gy, gz)

    # Claw Crush beats from `slam` (see module docstring): posture p rises over the wind-up, q runs the strike.
    p = float(sstep(0.0, 0.6, slam))
    q = float(np.clip((slam - 0.6) / 0.4, 0.0, 1.0))
    lean_total = lean + (-0.6 * p) * (1.0 - q) + 1.0 * q  # leanAt: -0.6 reared in the wind-up, 1 driven into the slam
    pitch = -0.12 * lean_total
    bx, byv = rotate_about(gx, gz, pitch), rotate_about(gy, gz, pitch)
    body = Frame(ground.o + gy * (RIDE + lift), bx, byv, gz)
    shell = body  # rig.ts: the shell frame is the body's read late; at a held pose they coincide
    local = body.local
    aud = np.asarray(audience if audience is not None else ground.local(OWN_AUDIENCE), F32)

    # ================= carapace/pebble.ts =================
    def pebble_paint(m, v):
        s = np.sin(v * TAU)  # 1 on the crown, -1 under the belly; the rim is where it crosses -0.1
        dome = mixc(I["brickDark"], I["brick"], 1.0 - cut(np.abs(s - 0.32), 0.022))
        lined = mixc(dome, I["brick"], 1.0 - cut(np.abs(s - 0.12), 0.018))
        rim = 1.0 - cut(np.abs(s + 0.1), 0.03)
        return mixc(mixc(I["cream"], lined, cut(s, -0.1)), I["black"], rim)

    pebble_pts = [[C_FROM, 0.05, 0.0], [(C_FROM + C_TO) / 2.0, 0.2, 0.0], [C_TO, 0.05, 0.0]]
    grids.append(build_strand(
        lambda m: local(through(m, pebble_pts)), lambda m: C_WIDTH * (0.86 + m * 0.14), pebble_paint,
        along=G(44), around=G(44), aspect_fn=C_HEIGHT / C_WIDTH, squareness=2.05,
        tips=(tip({"round": 0.5}), tip({"round": 0.42})), up=body.y, outline=OUT_BIG))

    # ================= legs/slim.ts =================
    segs = ((0, 1), (0.4, 0.8), (0.8, 0.5), (1, 0.2))
    for si, s in enumerate((-1, 1)):
        for i, x in enumerate(LEG_ROOTS):
            fx, fz = LEG_FEET[i]
            root = local([x, -0.1, s * C_WIDTH * 0.85])
            target = ground.local([fx, FLOOR, s * fz])  # walk.foot: feet home on the floor (world, at home)
            joints, knots = chain(root, target, LEG_LENGTHS, body.y + body.z * (s * 0.4), foot=-body.y)
            k1, k2 = knots[1], knots[2]

            def near_knot(m, k1=k1, k2=k2):
                return np.minimum(np.minimum(np.abs(m - k1), np.abs(m - k2)), 1.0)

            def leg_paint(m, v, nk=near_knot):
                shell_c = mixc(I["cream"], I["brick"], cut(np.sin(v * TAU), -0.3))
                band, ring = 1.0 - cut(nk(m), 0.03), 1.0 - cut(nk(m), 0.012)
                return mixc(mixc(mixc(shell_c, I["cream"], band), I["black"], ring), I["black"], cut(m, 0.9))

            grids.append(build_strand(
                lambda m, j=joints, k=knots: polyline(m, j, k),
                lambda m, nk=near_knot: key_at(segs, m) * 0.34 * (1.0 - sstep(0.05, 0.0, nk(m)) * 0.25),
                leg_paint, along=G(64), around=G(10), aspect_fn=0.75, tips=(tip("round"), tip({"point": 0.12})),
                up=body.y, outline=OUT_MID))

    # ================= claws/fiddler.ts: the great claw =================
    h_len, h_fat, h_arm = LEN * CRUSHER, FAT * CRUSHER, (1.12 * CRUSHER, 1.05 * CRUSHER)
    wave = float(claw_raise)
    wrist_home = v3(C_TO + BANNER["wrist"][0], BANNER["wrist"][1], C_WIDTH * 0.55 + BANNER["wrist"][2])
    rest_wrist = local(wrist_home + v3(0.0, 1.1, 0.8) * wave)
    shoulder_r = local([C_TO - 1.1, -0.1, C_WIDTH * 0.55])
    shoulder_l = local([C_TO - 1.1, -0.1, -C_WIDTH * 0.55])
    centre = ground.local([CRUSH_CENTRE[0], 0.0, CRUSH_CENTRE[1]])
    lead = footprint_lead()
    to_disc = unit((centre - rest_wrist) * v3(1.0, 0.0, 1.0))
    cocked = rest_wrist - to_disc * CRUSH_COIL + gy * CRUSH_RISE
    landed = v3(centre[0], 0.7, centre[2]) - to_disc * lead
    eq = q * q * (3.0 - 2.0 * q)
    w = (rest_wrist * (1.0 - p) + cocked * p) * (1.0 - eq) + landed * eq
    toward = unit(v3(centre[0] - w[0], 0.0, centre[2] - w[2]))
    up = gy

    rest_a = unit(body.rot(BANNER["along"]) + body.rot([wave * 0.1, wave * 0.35, wave * 0.75]))
    rest_n = body.rot([0.7, 0.0, 0.7])
    back_a, back_n = unit(up * 0.8 - toward * 0.6), unit(up * 0.6 + toward * 0.8)
    hit_a = unit(toward - up * 0.1)
    struck = q * p
    a = unit((rest_a * (1 - p) + back_a * p) * (1 - struck) + hit_a * struck)
    n_raw = (rest_n * (1 - p) + back_n * p) * (1 - struck) + up * struck
    o = unit(np.cross(n_raw, a))
    nrm = np.cross(a, o)
    flight = math.sin(max(q, 0.0) * math.pi) * 0.16 * p * (1.0 - float(sstep(1.0, 1.1, q)))
    len_k = 1.0 + flight
    width_k = max(len_k, 1e-3) ** -0.5
    L, R = len_k * h_len, width_k * h_fat

    joints, knots = chain(shoulder_r, w, h_arm, body.z + body.y * 0.6)
    k_elbow = knots[1]

    def crusher_arm_paint(m, v):
        top = mixc(I["brick"], I["cream"], cut(np.sin(v * TAU), -0.3))
        ring = 1.0 - cut(np.abs(m - k_elbow), 0.02)
        return mixc(top, I["black"], ring)

    grids.append(build_strand(
        lambda m: polyline(m, joints, knots), lambda m: h_fat * (0.4 - m * 0.12), crusher_arm_paint,
        along=G(40), around=G(14), tips=(tip("round"), tip("round")), up=body.y, outline=OUT_MID))

    def palm_paint(m, v):
        # Accent red to cream fingers along a ragged line; three engraved lines down each face of the palm; a black point.
        ragged = 0.6 + np.sin(v * TAU * 3.0) * 0.03
        lines = (1.0 - cut(np.cos((v * 6.0 + m * 1.5) * math.pi), -0.93)) * (1.0 - cut(m, 0.5))
        body_ = mixc(mixc(I["accent"], I["cream"], cut(m, ragged)), I["black"], lines)
        return mixc(mixc(body_, I["black"], cut(m, 0.96)), I["black"], 1.0 - cut(m, 0.025))

    grids.append(build_strand(
        lambda m: w + a * (L * m)[:, None] + o * (key_at(SIDE, m) * R)[:, None],
        lambda m: key_at(GIRTH, m) * R, palm_paint, along=G(56), around=G(28), aspect_fn=0.5, squareness=2.2,
        tips=(tip({"round": 0.12}), tip({"round": 0.04})), up=nrm, outline=OUT_BIG))

    gape = (0.12 + wave * 0.45) * (1 - p) + 1.05 * p
    gape *= 1.0 - p * float(sstep(0.55, 0.95, q))
    gape = gape + (DACTYL_WIDE - gape) * float(claw_open)
    hinge_at = w + a * (L * HINGE) + o * (R * HINGE_OUT)
    ca, sa = math.cos(gape), math.sin(gape)
    hinged = Frame(hinge_at, a * ca + o * sa, o * ca - a * sa, nrm)
    d_spine, d_girth, d_up = spiral_line(L * DACTYL, 0.75, 0.22, R * 0.36, (1, 0, 0), (0, -1, 0))
    grids.append(build_strand(
        lambda m: hinged.local(d_spine(m)), d_girth,
        lambda m, v: mixc(mixc(I["accent"], I["cream"], cut(m, 0.2)), I["black"], cut(m, 0.93)),
        along=G(28), around=G(14), tips=("open", tip({"point": 0.12})), up=hinged.rot(d_up), outline=OUT_MID))

    # ================= claws/base.ts `cutterOf` + `pincerClaw`: the tiny cutter (side -1) =================
    c_len, c_fat = CLAW_PALM * CUTTER, CLAW_FAT * CUTTER
    c_arm = tuple(l * (0.55 + 0.45 * CUTTER) for l in ARM_LENGTHS)
    c_wrist = local([C_TO + 1.0 * CUTTER, 0.4, -(C_WIDTH * 0.55 + 0.6 * CUTTER)])  # wristRest(look, n, -1, size)
    c_gape, fold, side = 0.3, 1.0, -1
    cj, ck = chain(shoulder_l, c_wrist, c_arm, body.z * side + body.y * 0.5)
    elbow, cw = cj[1], cj[2]
    c_along = unit(unit(cw - elbow) + body.z * (fold * -side * 0.55))
    ck1 = ck[1]

    def cutter_arm_paint(m, v):
        top = mixc(I["brick"], I["brickDark"], mottle(m * 0.6, v))
        ring = 1.0 - cut(np.abs(m - ck1), 0.022)
        return mixc(mixc(I["cream"], top, cut(np.sin(v * TAU), -0.25)), I["black"], ring)

    grids.append(build_strand(
        lambda m: polyline(m, cj, ck), lambda m: c_fat * (0.42 - m * 0.1), cutter_arm_paint,
        along=G(40), around=G(14), tips=(tip("round"), tip("round")), up=body.y, outline=OUT_MID))

    c_palm_spine = lambda m: cw + c_along * (c_len * np.asarray(m, F32))[..., None]  # noqa: E731
    c_palm_girth = lambda m: c_fat * (0.55 + np.sin(np.asarray(m, F32) * math.pi) * 0.3)  # noqa: E731
    grids.append(build_strand(
        c_palm_spine, c_palm_girth,
        # fiddler.ts: "the base pincer, painted as the body, its palm with one cream band"
        lambda m, v: mixc(mixc(I["brick"], I["cream"], cut(np.sin(v * TAU) * -1.0, 0.3)), I["black"], 1.0 - cut(m, 0.04)),
        along=G(24), around=G(20), aspect_fn=0.62, tips=(tip({"round": 0.3}), tip({"round": 0.3})), up=body.y,
        outline=OUT_MID))
    for fv, opens in ((0.0, 0.35), (0.5, 1.0)):  # side < 0: the fixed finger at v 0, the dactyl at v 0.5
        f = strand_frame(c_palm_spine, float(c_palm_girth(0.88)), 0.62, body.y, 0.88, fv, 0.35,
                         tip0=("round", 0.3), tip1=("round", 0.3))
        ang = c_gape * opens
        hf = Frame(f.o, rotate_about(f.x, f.z, ang), rotate_about(f.y, f.z, ang), f.z)
        f_spine, f_girth, f_up = spiral_line(c_len * 0.95, 0.8, 0.16, c_fat * 0.44, (1, -0.15, 0), (0, -1, 0))
        grids.append(build_strand(
            lambda m, hf=hf, fs=f_spine: hf.local(fs(m)), f_girth,
            lambda m, v: mixc(mixc(I["brick"], I["cream"], cut(m, 0.56)), I["black"], cut(m, 0.965)),
            along=G(24), around=G(12), tips=("open", tip({"point": 0.12})), up=hf.rot(f_up), outline=OUT_FINE))

    # ================= face/jitter.ts + lib/stalk_eyes.ts =================
    c = REST
    for e in EYES:
        base = local(e["root"])
        length = c["tall"] * e["length"]
        lean_ab = (c["aside"] + c["spread"] * e["side"], c["lean"])
        toward_eye = unit(aud - base)  # the look's target: the audience (first of both haunts)
        crook = (c["cross"] * -e["side"] + float(np.dot(toward_eye, body.z)) * FOLLOW,
                 c["crane"] + float(np.dot(toward_eye, body.x)) * FOLLOW)
        spine, heading = bent(base, body.y, body.z, body.x, length, lean=lean_ab, bow=(c["bow"], 0.0), crook=crook)
        tip_p = spine(np.array([1.0], F32))[0]

        def stalk_paint(m, v):
            # Vermilion, a black ring at every seventh, a dark collar where it leaves the shell.
            ringed = mixc(I["accent"], I["black"], 1.0 - cut(np.abs(np.mod(m * 7.0, 1.0) - 0.5), 0.08))
            return mixc(ringed, I["brickDark"], 1.0 - cut(m, 0.07))

        g0, g1 = e["girth"]
        grids.append(build_strand(
            spine, lambda m, g0=g0, g1=g1: g0 + (g1 - g0) * m, stalk_paint, along=G(22), around=G(10),
            tips=("open", tip("round")), up=gy, outline=OUT_FINE))

        # the eyeball: a four-station strand round its own origin, placed in the socket frame (lookOf)
        Rr, swell = e["radius"], c["swell"]
        middle = tip_p
        look = unit(aud - middle)
        facing = unit(unit(aud - middle) - body.y * BELOW)
        front = unit(facing * (1 - TURN) + look * TURN)
        side0 = unit(np.cross(front, body.y))
        up0 = np.cross(side0, front)
        gxz, gyz = float(np.dot(look, side0)) * SLIDE, float(np.dot(look, up0)) * SLIDE
        pupil_r = c["pupil"]

        def ball_paint(m, v, gxz=gxz, gyz=gyz, pr=pupil_r):
            z = m * 2.0 - 1.0
            r = np.sqrt(np.maximum(1.0 - z * z, 0.0))
            x, y = r * np.cos(v * TAU), r * np.sin(v * TAU)
            d = np.hypot(x - gxz, y - gyz)
            on_front = cut(m, 0.5)
            pupil = cut(pr - d, 0.0, 0.012) * on_front
            glint = cut(pr * 0.34 - np.hypot(x - (gxz - pr * 0.35), y - (gyz + pr * 0.45)), 0.0, 0.012) * on_front
            rim = cut(r, 1.0 - 0.06, 0.01) * on_front
            white = mixc(mixc(mixc(I["cream"], I["black"], pupil), I["cream"], glint), I["black"], rim)
            return mixc(I["cream"], white, cut(m, 0.36))

        grids.append(build_strand(
            lambda m, mid=middle, fr=front, R_=Rr * swell: mid + fr * (((m - 0.5) * 2.0 * R_)[:, None]),
            lambda m, R_=Rr * swell: np.full_like(m, R_), ball_paint, along=G(18), around=G(24),
            tips=(tip({"round": 0.5}), tip({"round": 0.5})), up=up0, outline=OUT_MID))

        # the lids: spherical lunes hinged on the eye's corners (slant 0 at rest: hinge = side0, up0)
        upper = float(np.clip((c["upper"] + 0.0) * math.pi / 2, LID_MIN, math.pi))
        lower = float(np.clip((c["lower"] + 0.0) * math.pi / 2, LID_MIN, math.pi))
        flush = 0.22 + (1.0 - 0.22) * float(np.clip(c["flush"], 0.0, 1.0))
        for angle, frm, rad in ((lower, -1.0, Rr * 1.07), (upper, 1.0, Rr * 1.12)):
            def lid_pos(U, V, angle=angle, frm=frm, rad=rad, mid=middle, fr=front, sd=side0, u0=up0):
                aa = LID_BACK + (angle - LID_BACK) * U
                cc = 0.1 + (math.pi - 0.2) * V
                ring_at = u0 * (np.cos(aa) * frm)[..., None] + fr * np.sin(aa)[..., None]
                return mid + (sd * np.cos(cc)[..., None] + ring_at * np.sin(cc)[..., None]) * (swell * rad)

            def lid_paint(u, v, angle=angle):
                edge = (1.0 - u) * (angle - LID_BACK)
                return mixc(mixc(I["cream"], I["accent"], np.full_like(u, flush)), I["black"], 1.0 - cut(edge, 0.2, 0.01))

            grids.append(build_surface(lid_pos, lid_paint, nu=G(10), nv=G(14), outline=OUT_FINE * 0.5, two_sided=True))

    # the teeth (jitter.ts `tooth`): two cream plates high on the pebble's front, chattering on the TS clock
    jaw = float(np.clip(c["jaw"] + max(math.sin(t * 2.7), 0.0) * 0.1, 0.0, 1.2))
    grin, frown = max(-c["sneer"], 0.0), max(c["sneer"], 0.0)
    for s in (1, -1):
        hinge = local([MOUTH["hinge"][0], MOUTH["hinge"][1], MOUTH["hinge"][2] + (0.23 + grin * 0.22) * s])
        tip_t = local([MOUTH["tip"][0] + jaw * 0.28, MOUTH["tip"][1] - jaw * 0.22, MOUTH["tip"][2] + (0.23 + frown * 0.3) * s])
        grids.append(build_strand(
            lambda m, h0=hinge, h1=tip_t: h0 + (h1 - h0) * m[:, None], lambda m: 0.25 * (1.0 - m * 0.15),
            _paint_const(I["cream"]), along=G(8), around=G(12), aspect_fn=0.4, squareness=2.6,
            tips=(tip({"round": 0.12}), tip({"round": 0.3})), up=body.x, outline=OUT_MID))

    # ================= back/lighthouse.ts (rides the shell frame) =================
    sl = shell.local
    grids.append(build_strand(
        lambda m: sl(v3(-2.6, 1.15, -0.5) * (1 - m)[:, None] + v3(0.9, 1.35, -0.3) * m[:, None]),
        lambda m: 1.9 * (0.75 + np.sin(m * math.pi) * 0.25),
        # Dark stone with pale strata.
        lambda m, v: mixc(I["bark"], I["stone"], 1.0 - cut(np.abs(np.sin(v * 21.0 + m * 5.0)), 0.12)),
        along=G(20), around=G(24), aspect_fn=0.42, squareness=1.7, tips=(tip({"round": 0.5}), tip({"round": 0.5})),
        up=shell.y, outline=OUT_BIG))

    k = TOWER["size"]
    rock_by = 0.0  # swing(crushAfter - 0.15, ...) + alive(time, 0.015, 51): still at a held pose
    lx, ly, lz = TOWER["lean"]
    ldir = unit(v3(lx + rock_by, ly, lz + rock_by * 0.4))
    foot, H = v3(*TOWER["foot"]), TOWER["height"]
    g0t, g1t = TOWER["girth"]
    at = lambda m: foot + ldir * (H * np.asarray(m, F32))[..., None]  # noqa: E731  crab coordinates

    def tower_paint(m, v):
        # Salmon brick in courses, offset joints; a cream band below the gallery; three black windows up one side.
        brick = mixc(I["coral"], I["accent"], mortar(m, v, 16, 10) * 0.75)
        band = cut(m, 0.74) * (1.0 - cut(m, 0.8))
        win = (1.0 - cut(np.abs(v - 0.3), 0.025)) * cut(np.abs(np.mod(m * 4.0, 1.0) - 0.5), 0.38)
        return mixc(mixc(brick, I["cream"], band), I["black"], win * (1.0 - cut(m, 0.86)))

    grids.append(build_strand(
        lambda m: sl(at(m)), lambda m: g0t + (g1t - g0t) * m, tower_paint, along=G(40), around=G(28),
        tips=(tip({"round": 0.05}), "open"), up=shell.x, outline=OUT_BIG))

    top9, radius = at(0.9), g1t + 0.32 * k  # galleryRound: a cream ring with black rails, level
    grids.append(build_strand(
        lambda m: sl(top9 + np.stack([np.cos(m * TAU) * radius, np.zeros_like(m), np.sin(m * TAU) * radius], -1)),
        lambda m: np.full_like(m, 0.13 * k),
        lambda m, v: mixc(I["cream"], I["black"], cut(np.abs(np.mod(m * 18.0, 1.0) - 0.5), 0.38)),
        along=G(48 * 3), around=G(8), aspect_fn=1.6, tips=(tip("round"), tip("round")), up=shell.y, outline=OUT_FINE))

    top1 = at(1.0)
    grids.append(build_strand(  # the lantern, broken: a black cage stub, open, its cream glass mostly gone
        lambda m: sl(top1 + ldir * (m * 1.0 * k)[:, None]), lambda m: 0.56 * k + (0.5 * k - 0.56 * k) * m,
        lambda m, v: mixc(I["black"], I["cream"], cut(np.abs(np.mod(v * 6.0, 1.0) - 0.5), 0.32) * cut(m, 0.2) * (1.0 - cut(m, 0.75))),
        along=G(8), around=G(24), tips=(tip({"round": 0.05}), "open"), up=shell.x, outline=OUT_MID))

    # gullsRound: cream Vs with black tips wheeling round the top at their own heights and rates, flapping
    scatter = 0.0  # smoothstep(0, 0.5, crushAfter) * (1 - smoothstep(1.5, 4.5, crushAfter)): 0 before the slam lands
    for i in range(TOWER["gulls"]):
        turn = t * (0.42 if i % 2 == 0 else -0.33) + i * 1.3
        rho = (2.2 + 0.55 * i) * k + scatter * (2.5 + 0.4 * i) * k
        centre_g = top1 + v3(0.0, (0.9 + 0.45 * i) * k, 0.0)
        gb = centre_g + v3(math.cos(turn) * rho, math.sin(t * 0.7 + i) * 0.35 * k, math.sin(turn) * rho) + v3(0.0, scatter * 1.2 * k, 0.0)
        radial = v3(math.cos(turn), 0.0, math.sin(turn))
        flap = math.sin(t * (6.5 + 0.7 * i) + i * 2.1)
        tip_up = v3(0.0, 0.18 * k + flap * 0.26 * k, 0.0)
        pts = [gb - radial * 0.55 * k + tip_up, gb - radial * 0.2 * k, gb, gb + radial * 0.2 * k, gb + radial * 0.55 * k + tip_up]
        grids.append(build_strand(
            lambda m, pts=pts: sl(through(m, pts)), lambda m: 0.085 * k * (1.0 - np.abs(m * 2.0 - 1.0) * 0.55),
            lambda m, v: mixc(I["cream"], I["black"], cut(np.abs(m * 2.0 - 1.0), 0.72)),
            along=G(12), around=G(6), tips=(tip({"point": 0.2}), tip({"point": 0.2})), up=shell.y, outline=OUT_FINE))

    for g, name in zip(grids, NAMES, strict=True):
        g.name = name  # the TS strand name, for the census and landmarks
    return grids


NAMES = (["titan"] + [f"leg{'L' if s < 0 else 'R'}{i}" for s in (-1, 1) for i in range(4)]
         + ["crusherArm", "crusherPalm", "crusherDactyl", "cutterArm", "cutterPalm", "cutterFixed", "cutterDactyl"]
         + [f"{part}{tag}" for tag in ("R", "L") for part in ("stalk", "eye", "cheek", "lid")]
         + ["toothR", "toothL", "rock", "lighthouse", "gallery", "lantern"] + [f"gull{i}" for i in range(TOWER["gulls"])])


_LEAD_CACHE: dict[float, float] = {}


def footprint_lead(crusher: float = CRUSHER) -> float:
    """fiddler.ts `footprintLead` verbatim (vectorised): the landed hand's footprint centroid from the wrist."""
    if crusher in _LEAD_CACHE:
        return _LEAD_CACHE[crusher]
    s = 1 - IMPACT
    L, R, step = LEN * crusher * s, FAT * crusher / math.sqrt(s), 0.04
    ms = np.arange(48) / 47.0
    jx, jz, jr = ms * L, key_at(SIDE, ms) * R, key_at(GIRTH, ms) * R
    xs = np.arange(-R, L + R, step)
    zs = np.arange(-R, R, step)
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    inside = np.zeros_like(X, dtype=bool)
    for x0, z0, r0 in zip(jx, jz, jr):
        inside |= np.hypot(X - x0, Z - z0) <= r0
    _LEAD_CACHE[crusher] = float(X[inside].mean())
    return _LEAD_CACHE[crusher]


# Strand census per TS source (what the port must contain; checked by render_fiddler.py into metrics.json)
CENSUS = {
    "carapace/pebble.ts": 1, "legs/slim.ts": 8, "claws/fiddler.ts": 3, "claws/base.ts (cutterOf)": 4,
    "face/jitter.ts (stalks + teeth)": 4, "lib/stalk_eyes.ts (balls + lids)": 6, "back/lighthouse.ts": 4 + TOWER["gulls"],
}
