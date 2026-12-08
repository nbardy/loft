#!/usr/bin/env python3
"""1-to-1 port of the Reefback Titan's `mask` variant (the heikegani samurai crab) to `wb_raster` SurfGrids.

Every `strand(...)` and `surface(...)` below is a line-for-line translation of
  examples/bosses/titan/face/mask.ts       (sphere-patch war mask, eyes, brow plates, tusks; CAST channels)
  examples/bosses/titan/carapace/kabuto.ts (helmet hull, two sode, two agemaki tassels)
  examples/bosses/titan/legs/armoured.ts   (8 lamellar legs on 3-segment `chain` IK)
  examples/bosses/titan/claws/gauntlet.ts  (+ claws/base.ts `clawsOf` mechanism: arm chain, palm, 2 spiralTube fingers)
  examples/bosses/titan/back/keep.ts       (mound, 7 keep tiers, 2 crooked pines with cloud pads)
with the numbers of examples/bosses/titan/numbers.ts and the kabuto's carapace override.
Library laws are mirrored from 753f5fc6: `through` (src/curve.ts), `keys` monotone (src/curve.ts), `chain`
(src/geom/limb.ts), `spiralTube`/`spiralLine` (src/geom/spiral.ts), `Body.frame` (src/map/sweep.ts).

Everything is built in crab coordinates (x forward, y up from the body origin, z to the crab's right) and carried to
the world by the body frame, as `place(..., rigid(body))` does. The shell frame is the body frame (the TS reads it
0.1 s late; a still pose has no lag).

Not ported (rig.ts is not in this study's file list): the fight clocks (`score`), the lunge law of Claw Crush, the
walk's gait. The pose arguments stand in for them; see `build_mask_grids`.
"""

from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "reefback_lineup"))
from wb_raster import INK, SurfGrid, TAU, build_strand, build_surface, smoothstep, through  # noqa: E402

# ---- numbers.ts (with kabuto's carapace override and the mask variant) -------------------------------------------
RIDE, FLOOR = 1.35, -1.7
C_FROM, C_TO, C_WIDTH, C_HEIGHT = -2.6, 4.3, 3.9, 2.5            # kabuto.ts numbers.carapace
LEG_ROOTS = [3.2, 2.0, 0.8, -0.4]
LEG_FEET = [(6.8, 8.2), (4.0, 9.6), (0.8, 9.9), (-2.6, 9.0)]
LEG_LENGTHS = (4.0, 3.8, 1.6)
PERIOD = 3.2
CRUSHER, CUTTER, CLAW_PALM, CLAW_FAT, ARM_LENGTHS = 1.4, 1.0, 2.9, 1.1, (2.5, 2.4)
CRUSH_RISE, CRUSH_COIL = 7.8, 3.0
OWN_AUDIENCE = (23.0, 27.0, 21.0)                                 # rig.ts: the game camera, crab axes

# ---- mask.ts geometry ----------------------------------------------------------------------------------------------
R, PROUD, TILT, CY = 4.2, 0.75, 0.4, 0.1
ACROSS, CHIN, UP, DOWN = 0.8, 0.65, 0.42, 0.55
EYE = dict(a=1.1, b=0.15, r=0.8, depth=0.24, out=-0.02)
BROW_LINE = [(0.22, 0.5), (1.25, 1.0), (2.4, 0.86)]
BROW_OUT, BROW_GIRTH, BROW_VEE, BROW_COCK = 0.3, (0.42, 0.3), (-0.42, 0.05, 0.35), (0.34, -0.14)
MOUTH = dict(b=-1.0, half=1.9, drop=0.62, lip=0.22, part=(0.0, 0.25), grim=1.0, skew=(0.45, 0.45))
CROSS, SLIDE, GAP = 0.45, 0.5, 0.1

CHANNELS = ["brow", "vee", "cock", "lidU", "lidL", "wink", "pupil", "cross", "ship", "jaw", "bare", "grim", "skew", "nod", "turn", "play"]
CAST_BASE = dict(brow=0, vee=0, cock=0, lidU=0.5, lidL=0.2, wink=0, pupil=0.3, cross=0, ship=0, jaw=0, bare=0.35, grim=0.5, skew=0, nod=0, turn=0, play=0.2)
CAST_NAMED = {
    "wanting": dict(cock=1.3, vee=-0.2, lidU=0.08, lidL=0, pupil=0.32, ship=1, jaw=0.25, bare=0.7, grim=0.2, nod=-0.03, turn=-0.06, play=0),
    "straining": dict(brow=-0.28, vee=0.3, lidU=0.85, lidL=0.8, pupil=0.22, jaw=0.06, bare=1, grim=0.85, nod=-0.09, play=0.06),
    "triumphant": dict(brow=0.45, vee=0.15, cock=0.2, lidU=0.3, lidL=0.35, pupil=0.28, bare=0, grim=0.9, nod=0.16, play=0.5),
    "furious": dict(brow=-0.05, vee=0.9, lidU=0.05, lidL=0, pupil=0.22, cross=1, jaw=1, bare=1, grim=0.7, nod=-0.07, play=0.5),
    "wincing": dict(brow=-0.1, vee=0.25, cock=-1.3, lidU=0.55, lidL=0.5, wink=1, pupil=0.24, jaw=0.1, bare=0.9, grim=0.3, skew=1, nod=0.07, play=0),
}

# ---- keep.ts -------------------------------------------------------------------------------------------------------
K_SCALE, KX, KZ, MOUND_TOP = 1.0, -0.7, 0.0, 3.0

I = INK
RED, DARK, BLACK, CREAM, LAC = I["brick"], I["brickDark"], I["black"], I["cream"], I["lacquer"]


# ---- ink.ts / small laws -------------------------------------------------------------------------------------------
def cut(x, at, w=1.5e-3):
    """ink.ts `cut`: a crisp ink edge, 1 above `at` (the TS edge is one pixel from screen derivatives; the CPU
    rasterizer evaluates paint per SSAA sample, so a near-step edge antialiases the same way)."""
    return smoothstep(at - w, at + w, x)


def mix(a, b, t):
    """Colour mix: a, b are rgb (3,) or (n, 3); t is a scalar or (n,) weight."""
    a = np.asarray(a, dtype=np.float32)
    b = np.asarray(b, dtype=np.float32)
    t = np.asarray(t, dtype=np.float32)
    if t.ndim >= 1:
        t = t[..., None]
    return a * (1.0 - t) + b * t


def mixf(a, b, t):
    return a * (1.0 - t) + b * t


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    return v / max(float(np.linalg.norm(v)), 1e-6)


def rotate_about(v, k, a):
    """Rodrigues: v turned by a about unit k (right hand), as src/map/transport.ts `rotateAbout`."""
    v, k = np.asarray(v, dtype=np.float64), unit(k)
    return v * math.cos(a) + np.cross(k, v) * math.sin(a) + k * float(np.dot(k, v)) * (1.0 - math.cos(a))


def monotone_keys(points):
    """src/curve.ts `keys(..., interp: smooth)`: monotone cubic Hermite through (x, y) keys, clamped outside."""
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


# ---- src/geom/limb.ts `chain` --------------------------------------------------------------------------------------
def _two_bone(root, target, a, b, bend):
    toward = target - root
    e = unit(toward)
    d = min(max(float(np.linalg.norm(toward)), max(abs(a - b), 1e-5)), a + b)
    cos_a = min(max((a * a + d * d - b * b) / (2 * a * d), -1.0), 1.0)
    sin_a = math.sqrt(max(1.0 - cos_a * cos_a, 0.0))
    n = unit(bend - e * float(np.dot(bend, e)))
    knee = root + (e * cos_a + n * sin_a) * a
    return knee, knee + unit(target - knee) * b


def chain(root, target, lengths, bend, foot=(0.0, -1.0, 0.0)):
    root, target, bend = (np.asarray(x, dtype=np.float64) for x in (root, target, bend))
    if len(lengths) == 2:
        knee, tip = _two_bone(root, target, lengths[0], lengths[1], bend)
        joints = [root, knee, tip]
    else:
        ankle_target = target - unit(foot) * lengths[2]
        knee, ankle = _two_bone(root, ankle_target, lengths[0], lengths[1], bend)
        joints = [root, knee, ankle, ankle + unit(target - ankle) * lengths[2]]
    total = sum(lengths)
    knots = [0.0]
    for i, l in enumerate(lengths):
        knots.append(1.0 if i == len(lengths) - 1 else (knots[i] * total + l) / total)

    def spine(m):
        x = np.clip(np.asarray(m, dtype=np.float64), 0.0, 1.0)
        out = np.zeros((len(x), 3))
        for j in range(len(joints) - 1):
            seg = (x >= knots[j]) & ((x < knots[j + 1]) | (j == len(joints) - 2))
            w = np.clip((x - knots[j]) / max(knots[j + 1] - knots[j], 1e-6), 0.0, 1.0)
            out[seg] = joints[j][None, :] * (1 - w[seg, None]) + joints[j + 1][None, :] * w[seg, None]
        return out
    return joints, knots, spine


# ---- the pose -----------------------------------------------------------------------------------------------------
class Frame:
    """An orthonormal frame: origin o and axes x (forward), y (up), z (right)."""

    def __init__(self, o, x, y, z):
        self.o, self.x, self.y, self.z = (np.asarray(v, dtype=np.float64) for v in (o, x, y, z))

    def point(self, p):
        p = np.asarray(p, dtype=np.float64)
        return self.o + p[..., 0:1] * self.x + p[..., 1:2] * self.y + p[..., 2:3] * self.z

    def vector(self, v):
        v = np.asarray(v, dtype=np.float64)
        return v[..., 0:1] * self.x + v[..., 1:2] * self.y + v[..., 2:3] * self.z

    def inverse_point(self, p):
        d = np.asarray(p, dtype=np.float64) - self.o
        return np.array([np.dot(d, self.x), np.dot(d, self.y), np.dot(d, self.z)])


def body_frame(origin_xz, yaw, lift, lean):
    """rig.ts body: the ground frame turned by `yaw` (radians from +x toward +z), raised `ride + lift`, pitched by
    `lean` (radians, nose down) about the turned z axis (rig.ts `pitched`)."""
    gx = np.array([math.cos(yaw), 0.0, math.sin(yaw)])
    gy = np.array([0.0, 1.0, 0.0])
    gz = np.cross(gx, gy)
    o = np.array([origin_xz[0], RIDE + lift, origin_xz[1]])
    p = -lean
    return Frame(o, rotate_about(gx, gz, p), rotate_about(gy, gz, p), gz), Frame([origin_xz[0], 0.0, origin_xz[1]], gx, gy, gz)


def expression(mood):
    """CAST + `show(name, weight)` in order (mask.ts scoreOf): each named pose blends over the channels it names."""
    c = dict(CAST_BASE)
    for name, w in mood:
        for ch, val in CAST_NAMED[name].items():
            c[ch] = c[ch] * (1.0 - w) + val * w
    return c


def features_of(c):
    """mask.ts featuresOf (the JS arithmetic)."""
    clamp = lambda x, lo, hi: min(max(x, lo), hi)  # noqa: E731

    def one(side):
        lift_ = c["brow"] + c["cock"] * (BROW_COCK[0] if side > 0 else BROW_COCK[1])
        shut = c["wink"] if side > 0 else c["wink"] * 0.25
        cU, cL = clamp(c["lidU"] + shut, 0, 1), clamp(c["lidL"] + shut, 0, 1)
        brow = [((a - (c["vee"] * 0.1 if i == 0 else 0.0)) * side, b + lift_ + c["vee"] * BROW_VEE[i]) for i, (a, b) in enumerate(BROW_LINE)]
        return dict(brow=brow, upper=1 - cU, lower=cL - 1, slant=(0.3 + c["vee"] * 0.3) * side,
                    pupil=(c["cross"] * CROSS * -side, 0.1 - c["cross"] * 0.5))
    return dict(pitch=TILT + c["nod"], turn=c["turn"], play=c["play"], right=one(1), left=one(-1), pupil=c["pupil"], ship=c["ship"],
                centre=c["skew"] * MOUTH["skew"][0], drop=clamp(c["jaw"], 0, 1.2) * MOUTH["drop"])


def mouth_at(c, s, taper):
    """mask.ts mouthAt (numpy): the mouth line's height and the lips' half-gap at s."""
    pulled = c["skew"] * MOUTH["skew"][1] * np.clip(s, 0, 1)
    line = MOUTH["b"] - c["grim"] * MOUTH["grim"] * s * s + pulled
    open_ = (MOUTH["part"][0] + c["bare"] * MOUTH["part"][1]) * taper * (1 + c["skew"] * 0.8 * s)
    return line, open_


# ---- the kabuto (carapace/kabuto.ts) --------------------------------------------------------------------------------
def kabuto_hull():
    pts = [[C_FROM, -0.1, 0], [(C_FROM + C_TO) / 2, 0.25, 0], [C_TO, 0.1, 0]]

    def paint(m, v):
        up = np.sin(v * TAU)
        ribs = 1 - cut(np.abs(np.sin(v * TAU * 11)), 0.06)
        bowl = mix(LAC, DARK, ribs)
        lace = 1 - cut(np.abs(np.sin(m * 70 + v * TAU * 6)), 0.18)
        band = mix(RED, CREAM, lace * 0.85)
        lines = np.maximum(1 - cut(np.abs(up + 0.15), 0.012), 1 - cut(np.abs(up + 0.5), 0.012))
        return mix(mix(mix(DARK, band, cut(up, -0.5)), bowl, cut(up, -0.15)), BLACK, lines)
    return build_strand(lambda u: through(u, pts), C_WIDTH, paint, along=48, around=64, aspect_fn=C_HEIGHT / C_WIDTH,
                        squareness=2.1, tips=(("round", 0.5), ("round", 0.45)), up=(0, 1, 0), outline=0.07)


ROWS, LACES = 6, 9


def sode(s, t, slam):
    # The swing about the top edge: flared 0.42 at rest, the walk's sway read 0.3 s late, flung out after the slam.
    angle = 0.42 + math.sin((t - 0.3) * TAU / PERIOD) * 0.06 * s + slam * (0.32 if s > 0 else 0.26)
    L, X0, X1, TOP, ZT = 2.6, 3.1, -2.2, 1.8, 3.1

    def point(a, b):
        row = np.mod(b * ROWS, 1.0)
        out = row * 0.13 + np.sin(a * math.pi) * 0.35            # stepped rows, bowed out across
        x = mixf(X0, X1, a)
        d = b * L
        y = TOP + np.sin(a * math.pi) * 0.12 - math.cos(angle) * d
        z = s * (ZT + math.sin(angle) * d + out * math.cos(angle))
        return np.stack([x, y + out * math.sin(angle), z], axis=-1)

    def paint(a, b):
        row = np.mod(b * ROWS, 1.0)
        scale = np.mod(a * LACES * 2, 1.0)
        scales = mix(LAC, BLACK, np.maximum(1 - cut(row, 0.08), 1 - cut(np.abs(scale - 0.5), 0.03)))
        lace_at = np.abs(np.mod(a * LACES, 1.0) - 0.5)
        lace = 1 - cut(lace_at, 0.05)
        knot = (1 - cut(lace_at, 0.11)) * (1 - cut(np.abs(row - 0.16), 0.06))
        laced = mix(mix(scales, RED, lace), CREAM, knot)
        crown = 1 - cut(b, 0.1)
        return mix(laced, mix(RED, CREAM, cut(b, 0.085)), crown)
    # grid: spacing.even(18) x even(ROWS * 6); the stepped rows need rows on both sides of each step, so 4x along b.
    g = build_surface(point, paint, nu=37, nv=ROWS * 24, outline=0.045, two_sided=True)
    if s < 0:  # the mirror flips the grid's handedness: turn the normals back outward
        g.norm = -g.norm
    return g


def tassel(s, t, slam):
    attach = np.array([C_FROM + 0.25, 1.35, s * 0.75])
    sway = math.sin((t - 0.45) * TAU / PERIOD) * 0.35
    fling = -0.9 * slam

    def spine(m):
        m = m[:, None]
        return attach + np.concatenate([m * -0.55 + m * m * fling, m * -2.1, m * s * 0.3 + m * m * sway], axis=1)

    def girth(m):
        return 0.09 + (1 - smoothstep(0, 0.07, np.abs(m - 0.3))) * 0.16 + smoothstep(0.55, 1, m) * 0.2

    def paint(m, v):
        knot = 1 - cut(np.abs(m - 0.3), 0.06)
        threads = (1 - cut(np.abs(np.sin(v * TAU * 10)), 0.25)) * cut(m, 0.62)
        return mix(mix(RED, CREAM, knot), DARK, threads)
    return build_strand(spine, girth, paint, along=24, around=10, tips=(("round", 0.05), ("round", 0.05)), up=(1, 0, 0), outline=0.035)


# ---- the war mask (face/mask.ts) -----------------------------------------------------------------------------------
def bump(d):
    return 1 - smoothstep(0, 1, d)


def ell(x, y, cx, cy, rx, ry):
    return np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)


def line(d, w):
    return 1 - cut(np.abs(d), w)


def inside(d):
    return 1 - cut(d, 0)


class Face:
    """The mask's frame and closed forms (mask.ts `draw`), in crab coordinates."""

    def __init__(self, c, audience_local):
        self.c = c
        self.f = f = features_of(c)
        self.O = np.array([C_TO + PROUD - R, CY, 0.0])
        cp, sp = math.cos(f["pitch"]), math.sin(f["pitch"])
        self.N = np.array([cp, sp, 0.0])
        self.U = np.array([-sp, cp, 0.0])
        self.Z = np.array([0.0, 0.0, 1.0])
        to_aud = unit(np.asarray(audience_local) - (self.O + self.N * R))
        self.slid = (f["turn"] + f["play"] * float(np.dot(to_aud, self.Z))) * R
        self.drop = f["drop"]

    def dir_at(self, th, ph):
        th, ph = np.asarray(th, dtype=np.float64), np.asarray(ph, dtype=np.float64)
        return (np.cos(ph) * np.cos(th))[..., None] * self.N + np.sin(ph)[..., None] * self.U + (np.cos(ph) * np.sin(th))[..., None] * self.Z

    def at(self, a, b, out):
        return self.O + self.dir_at(a / R, b / R) * (R + out)

    def where(self, p, q):
        u, v = q * 2 - 1, p * 2 - 1
        X = u * np.sqrt(1 - v * v * 0.5)
        Y = v * np.sqrt(1 - u * u * 0.5)
        th = X * mixf(CHIN, ACROSS, smoothstep(-0.9, 0.0, Y))
        ph = Y * mixf(DOWN, UP, smoothstep(-0.1, 0.1, Y))
        return dict(X=X, Y=Y, th=th, ph=ph, a=th * R - self.slid, b=ph * R)

    def mouth(self, a, b):
        s = (a - self.f["centre"]) / MOUTH["half"]
        taper = np.maximum(1 - s ** 4, 0)
        ln, op = mouth_at(self.c, s, taper)
        return dict(s=s, taper=taper, dy=b - ln, open=op)

    def relief(self, w):
        a, b, X, Y = w["a"], w["b"], w["X"], w["Y"]
        ax, rho, m = np.abs(a), np.sqrt(X * X + Y * Y), self.mouth(w["a"], w["b"])
        rim = smoothstep(0.84, 0.94, rho) * 0.16 - smoothstep(0.95, 1.0, rho) * 0.4
        socket = bump(ell(ax, b, EYE["a"], EYE["b"], EYE["r"] * 1.5, EYE["r"] * 1.45)) * 0.3
        nose = bump(ell(a, b, 0, -0.42, 0.5, 0.62)) * 0.36 + bump(ell(ax, b, 0.4, -0.66, 0.36, 0.3)) * 0.24
        cheek = bump(ell(ax, b, 2.25, -0.75, 0.95, 0.8)) * 0.3
        muzzle = bump(ell(a, b, 0, MOUTH["b"], 2.7, 1.05)) * 0.24
        lips = bump(np.abs(m["dy"]) / (m["open"] + MOUTH["lip"] * 1.4)) * (m["taper"] * 0.16)
        gape = smoothstep(0.04, -0.04, np.abs(m["dy"]) - m["open"]) * 0.2
        guard = smoothstep(0.8, 0.92, np.abs(X)) * smoothstep(0.25, -0.15, Y) * 0.18
        return rim + nose + cheek + muzzle + lips + guard - (socket + gape)

    def point(self, p, q):
        w = self.where(p, q)
        m = self.mouth(w["a"], w["b"])
        # The jaw: everything under the mouth's line drops; a straight ramp across the band (mask.ts comment).
        down = self.drop * np.clip((GAP - m["dy"]) / (2 * GAP), 0, 1) * (1 - smoothstep(0.9, 1.3, np.abs(m["s"])))
        return self.O + self.dir_at(w["th"], w["ph"]) * (R + self.relief(w))[..., None] - self.U * down[..., None]

    def paint(self, p, q):
        c = self.c
        w = self.where(p, q)
        a, b, X, Y = w["a"], w["b"], w["X"], w["Y"]
        ax, rho, m = np.abs(a), np.sqrt(X * X + Y * Y), self.mouth(a, b)
        liner = inside(ell(ax, b, EYE["a"], EYE["b"], EYE["r"] * 1.12, EYE["r"] * 1.12) - 1)
        sweep = line(b - (0.3 + (ax - 2.0) * 0.75), 0.07) * (smoothstep(2.05, 2.2, ax) * smoothstep(3.0, 2.7, ax))
        cheek_line = line(ell(ax, b, 2.25, -0.85, 1.0, 0.8) - 1, 0.05) * (cut(b, -0.75) * smoothstep(2.9, 2.5, ax))
        furrow = line(ax - (0.13 + (b - 0.5) * 0.2), 0.035) * (smoothstep(0.75, 0.9, b) * smoothstep(1.4, 1.25, b))
        kumadori = np.maximum(np.maximum(sweep, cheek_line), furrow)
        wings = line(ell(ax, b, 0.4, -0.66, 0.4, 0.32) - 1, 0.05) * (1 - cut(b, -0.6))
        nostril = inside(ell(ax, b, 0.3, -0.72, 0.15, 0.08) - 1)
        fold = line(ax - (0.7 + (-0.6 - b) * 1.7), 0.03) * (smoothstep(-0.55, -0.65, b) * smoothstep(MOUTH["b"] - 0.1, MOUTH["b"] + 0.15, b))
        creases = np.maximum(np.maximum(wings, nostril), fold)

        lips_apart = inside(np.abs(m["dy"]) - m["open"])
        band = inside(np.abs(m["dy"]) - GAP)
        within = smoothstep(0.99, 0.93, np.abs(m["s"]))
        tooth = line(np.mod(m["s"] * 5.5 + 0.5, 1.0) - 0.5, 0.045)
        g = m["dy"] / GAP
        fang = bump(np.abs(np.abs(m["s"]) - 0.6) / 0.14)
        share = (2 * 0.17) / (self.drop + 2 * GAP * 0.55)
        upper_row = cut(g, 1 - share * (1 + fang * 1.8))
        lower_row = 1 - cut(g, -1 + share)
        in_gape = mix(BLACK, mix(CREAM, BLACK, tooth), np.maximum(upper_row, lower_row))
        mouth_ink = mix(mix(CREAM, BLACK, tooth), in_gape, band)
        lip_edge = np.maximum(line(np.abs(m["dy"]) - m["open"], mixf(0.065, 0.03, min(max(c["bare"] * 4, 0), 1))),
                              line(np.abs(m["dy"]) - (m["open"] + MOUTH["lip"]), 0.025) * cut(m["taper"], 0.02))
        chin_line = line(m["dy"] + 0.62, 0.03) * smoothstep(0.75, 0.5, np.abs(m["s"]))

        guard_d = 0.87 - (np.abs(X) + np.minimum(Y, 0) * -0.15)
        guard = inside(guard_d) * smoothstep(0.35, 0.25, Y)
        brim_d = 0.86 - (Y + X * X * -0.25)
        lacquer = np.maximum(guard, inside(brim_d))
        lacquer_edge = np.maximum(line(guard_d, 0.012) * smoothstep(0.35, 0.25, Y), line(brim_d, 0.012))

        ink = mix(RED, DARK, kumadori)
        ink = mix(ink, BLACK, np.maximum(creases, chin_line))
        ink = mix(ink, BLACK, liner)
        ink = mix(ink, BLACK, lip_edge * within)
        ink = mix(ink, mouth_ink, lips_apart * within)
        ink = mix(ink, LAC, lacquer)
        ink = mix(ink, CREAM, lacquer_edge)
        return mix(ink, BLACK, line(rho - 0.955, 0.012)).astype(np.float32)

    def surface(self):
        # grid: spacing.even(96) x even(96)
        return build_surface(self.point, self.paint, nu=96, nv=96, outline=0.06)

    # ---- eyes: flattened balls in the sockets, lids and pupil painted on ----
    def eye(self, side, look_world_dir=None):
        f = self.f
        e = f["right"] if side > 0 else f["left"]
        front = self.dir_at((self.slid + side * EYE["a"]) / R, EYE["b"] / R)
        centre = self.O + front * (R + EYE["out"])
        across = unit(np.cross(front, self.U))
        up = np.cross(across, front)
        reach = 1 - 0.14
        lx = float(np.dot(look_world_dir, across)) if look_world_dir is not None else 0.0
        ly = float(np.dot(look_world_dir, up)) if look_world_dir is not None else 0.0
        gx = min(max(e["pupil"][0] + lx * SLIDE * f["ship"], f["pupil"] - reach), reach - f["pupil"])
        gy = min(max(e["pupil"][1] + ly * SLIDE * f["ship"], f["pupil"] - reach), reach - f["pupil"])
        upper, lower, slant, pr = e["upper"], e["lower"], e["slant"], f["pupil"]

        def paint(m, v):
            z = m * 2 - 1
            r = np.sqrt(np.maximum(1 - z * z, 0))
            x, y = r * np.cos(v * TAU), r * np.sin(v * TAU)
            arch = 1 - x * x * 0.4
            tip = x * slant
            yU = upper * arch + tip
            yL = lower * arch + tip * (1 - abs(lower))
            open_ = cut(yU, y) * cut(y, yL)
            lash = np.maximum(line(y - yU, 0.09), line(y - yL, 0.05))
            pupil = cut(pr, np.sqrt((x - gx) ** 2 + (y - gy) ** 2))
            white = mix(CREAM, BLACK, pupil)
            lid = mix(RED, DARK, cut(y, yU))
            front_ = mix(mix(lid, white, open_), BLACK, np.maximum(lash, cut(r, 0.88)))
            return mix(BLACK, front_, cut(m, 0.5)).astype(np.float32)
        spine = lambda m: centre + front * ((m[:, None] - 0.5) * EYE["depth"] * 2)  # noqa: E731
        # detail along 14 is the TS's; the painted lids need more rings across the flat front cap.
        return build_strand(spine, EYE["r"], paint, along=28, around=56, tips=(("round", 0.5), ("round", 0.5)), up=self.U, outline=0.045)

    def brow(self, side):
        e = self.f["right"] if side > 0 else self.f["left"]
        pts = [self.at(a + self.slid, b, BROW_OUT) for a, b in e["brow"]]

        def paint(m, v):
            return mix(LAC, RED, cut(np.abs(np.cos(v * TAU)), 0.8))
        return build_strand(lambda m: through(m, pts), lambda m: mixf(BROW_GIRTH[0], BROW_GIRTH[1], m), paint, along=22, around=12,
                            aspect_fn=0.75, squareness=3.0, tips=(("round", 0.1), ("point", 0.28)), up=self.N, outline=0.045)

    def tusk(self, side):
        f = self.f
        line_there, _ = mouth_at(self.c, np.float64(side * 0.76), np.float64(0.67))
        foot = self.at(f["centre"] + self.slid + side * 1.42, line_there - 0.3, 0.3) - self.U * self.drop
        tip = self.at(f["centre"] + self.slid + side * 1.6, line_there + 0.52, 0.62) - self.U * self.drop
        spine = lambda m: foot + (tip - foot) * m[:, None]  # noqa: E731
        return build_strand(spine, lambda m: mixf(0.2, 0.12, m), CREAM, along=8, around=8, tips=(("round", 0.1), ("point", 0.5)), up=self.N, outline=0.035)


# ---- armoured legs (legs/armoured.ts) ------------------------------------------------------------------------------
LAMES, LAME_SLIDE = 13, 0.9
SEGS = monotone_keys([(0, 1), (0.4, 0.85), (0.8, 0.55), (1, 0.2)])


def armoured_leg(s, i, foot_local):
    root = [LEG_ROOTS[i], -0.1, s * C_WIDTH * 0.85]
    joints, knots, spine = chain(root, foot_local, LEG_LENGTHS, bend=[0.0, 1.0, s * 0.4], foot=[0.0, -1.0, 0.0])
    j0, j1, j2 = joints[:3]
    bend = float(np.dot(unit(j1 - j0), unit(j2 - j1)))   # the knee's bend: 1 straight; the lames' phase moves with it
    k1, k2 = knots[1], knots[2]
    phase = lambda m: np.mod(m * LAMES + bend * LAME_SLIDE, 1.0)  # noqa: E731
    near = lambda m: np.minimum(np.minimum(np.abs(m - k1), np.abs(m - k2)), 1.0)  # noqa: E731
    armoured = lambda m: smoothstep(0.03, 0.04, near(m)) * smoothstep(0.85, 0.83, m)  # noqa: E731
    cord_g = lambda m: smoothstep(0.035, 0.025, near(m))  # noqa: E731

    def girth(m):
        return SEGS(m) * 0.4 * (0.9 + phase(m) * 0.26 * armoured(m) - cord_g(m) * 0.12)

    def paint(m, v):
        p = phase(m)
        lame = mix(mix(LAC, RED, cut(p, 0.9)), BLACK, 1 - cut(p, 0.05))
        twist = 1 - cut(np.abs(np.sin(m * 260 + v * TAU * 2)), 0.35)
        rope = mix(CREAM, I["bark"], twist * 0.8)
        cord = 1 - cut(near(m), 0.03)
        bound = mix(lame, mix(rope, BLACK, 1 - cut(near(m), 0.006)), cord)
        dactyl = mix(mix(RED, CREAM, cut(m, 0.93)), BLACK, cut(m, 0.985))
        return mix(bound, dactyl, cut(m, 0.845))
    g = build_strand(spine, girth, paint, along=120, around=12, aspect_fn=0.85, tips=(("round", 0.05), ("point", 0.12)), up=(0, 1, 0), outline=0.04)
    return g, joints


# ---- gauntlet claws (claws/gauntlet.ts through claws/base.ts `clawsOf`) --------------------------------------------
CLAW_LAMES = 9


def gauntlet_palm(m, v):
    p = np.mod(m * 4, 1.0)
    plate = mix(mix(LAC, RED, cut(p, 0.88)), BLACK, 1 - cut(p, 0.05))
    twist = 1 - cut(np.abs(np.sin(m * 120 + v * TAU * 2)), 0.35)
    rope = mix(CREAM, I["bark"], twist * 0.8)
    return mix(plate, rope, 1 - cut(np.abs(m - 0.12), 0.06))


def gauntlet_arm(elbow):
    def paint(m, v):
        p = np.mod(m * CLAW_LAMES, 1.0)
        lame = mix(mix(LAC, RED, cut(p, 0.9)), BLACK, 1 - cut(p, 0.05))
        twist = 1 - cut(np.abs(np.sin(m * 200 + v * TAU * 2)), 0.35)
        rope = mix(CREAM, I["bark"], twist * 0.8)
        return mix(lame, rope, 1 - cut(np.abs(m - elbow), 0.04))
    return paint


def gauntlet_finger(m, v):
    return mix(mix(RED, CREAM, cut(m, 0.62)), BLACK, cut(m, 0.965))


def spiral_line(length, curl, taper, girth, out, toward):
    """src/geom/spiral.ts spiralLine (taper != 1 branch): centre line in the (out, toward) plane, radius, up."""
    o = unit(out)
    w = unit(np.asarray(toward, dtype=np.float64) - o * float(np.dot(o, toward)))
    sd = np.cross(o, w)
    k = math.log(taper) / max(curl, 1e-4)
    q = math.sqrt(1 + k * k)
    rho0 = length * k / (q * (taper - 1))

    def spine(m):
        g = 1 + m * (taper - 1)
        th = np.log(g) / k
        re, im = g * np.cos(th) - 1, g * np.sin(th)
        along = rho0 * (k * re + im) / q
        across = rho0 * (k * im - re) / q
        return along[:, None] * o + across[:, None] * w
    return spine, (lambda m: girth * (1 + m * (taper - 1))), sd


def claw(side, size, wrist, gape, fold):
    """claws/base.ts pincerClaw with the gauntlet look (gauntlet.ts), in crab coordinates."""
    ln, fat = CLAW_PALM * size, CLAW_FAT * size
    arm_l = [l * (0.55 + 0.45 * size) for l in ARM_LENGTHS]
    shoulder = [C_TO - 1.1, -0.1, side * C_WIDTH * 0.55]
    joints, knots, spine = chain(shoulder, wrist, arm_l, bend=[0.0, 0.5, float(side)])
    _, elbow, w = joints
    free = unit(unit(w - elbow) + np.array([0.0, 0.0, 1.0]) * (fold * -side * 0.15))  # gauntlet rest fold 0.15
    along = free
    arm_girth = lambda m: fat * (0.42 - m * 0.1) * (0.9 + np.mod(m * CLAW_LAMES, 1.0) * 0.25)  # noqa: E731
    arm = build_strand(spine, arm_girth, gauntlet_arm(knots[1]), along=40, around=14, tips=(("round", 0.05), ("round", 0.05)), up=(0, 1, 0), outline=0.045)
    palm_girth = lambda m: fat * (0.55 + np.sin(m * math.pi) * 0.3)  # noqa: E731
    palm = build_strand(lambda m: w + along * (ln * m[:, None]), palm_girth, gauntlet_palm, along=24, around=20, aspect_fn=0.62,
                        tips=(("round", 0.3), ("round", 0.3)), up=(0, 1, 0), outline=0.05)
    # palm.frame(vec3(0.88, v, 0.35)) (src/map/sweep.ts Body.frame): on the palm's straight spine, T = along, the
    # dorsal D = up made perpendicular, the side S = T x D; at v = 0 or 0.5 the radial is +-S. Radius at m = 0.88:
    # girth times the closure (round 0.3 tip at 1 - m = 0.12: sqrt(1 - 0.6^2) = 0.8).
    T = along
    D = unit(np.array([0.0, 1.0, 0.0]) - T * T[1])
    S = np.cross(T, D)
    A = float(palm_girth(np.array([0.88]))[0]) * 0.8
    o_spine = w + along * (ln * 0.88)
    grids = [arm, palm]
    for v, opens in ((0.5 if side > 0 else 0.0, 0.35), (0.0 if side > 0 else 0.5, 1.0)):
        radial = S * math.cos(v * TAU)
        fo = o_spine + radial * (A * 0.35)
        fx, fy = T, radial
        fz = np.cross(fx, fy)
        a = gape * opens
        hx, hy = rotate_about(fx, fz, a), rotate_about(fy, fz, a)
        sp, gi, up_l = spiral_line(ln * 0.95, 0.8, 0.16, fat * 0.44, (1, -0.15, 0), (0, -1, 0))
        to_w = lambda p: fo + p[:, 0:1] * hx + p[:, 1:2] * hy + p[:, 2:3] * fz  # noqa: E731
        up_w = up_l[0] * hx + up_l[1] * hy + up_l[2] * fz
        grids.append(build_strand(lambda m, sp=sp, to_w=to_w: to_w(sp(m)), gi, gauntlet_finger, along=24, around=12,
                                  tips=("open", ("point", 0.12)), up=tuple(up_w), outline=0.04))
    return grids, joints


# ---- the keep and pines (back/keep.ts) -----------------------------------------------------------------------------
def keep_parts():
    kx, kz = KX, KZ
    parts = []

    def mound_paint(m, v):
        return mix(I["moss"], I["mossDeep"], cut(np.sin(m * 29) * np.sin(v * 41), 0.45))
    a0, a1 = np.array([kx - 1.8, MOUND_TOP - 0.55, kz]), np.array([kx + 1.5, MOUND_TOP - 0.5, kz])
    parts.append(build_strand(lambda m: a0 + (a1 - a0) * m[:, None], 2.1, mound_paint, along=20, around=28, aspect_fn=0.27, squareness=2.2,
                              tips=(("round", 0.5), ("round", 0.5)), up=(0, 1, 0), outline=0.05))

    def tier(y0, y1, girth, paint, tip_top):
        b0 = np.array([kx, MOUND_TOP - 0.1 + y0 * K_SCALE, kz])
        b1 = np.array([kx, MOUND_TOP - 0.1 + y1 * K_SCALE, kz])
        return build_strand(lambda m: b0 + (b1 - b0) * m[:, None], lambda m: girth(m) * K_SCALE, paint, along=18 * 2, around=24 * 2,
                            squareness=4.0, tips=(("round", 0.03), ("point", 0.2) if tip_top == "point" else ("round", 0.03)), up=(1, 0, 0), outline=0.035)

    def stones(m, v):
        course = 1 - cut(np.abs(np.mod(m * 3, 1.0) - 0.5), 0.04)
        joint = 1 - cut(np.abs(np.mod(v * 8 + np.mod(m * 2.5, 1.0) * 1, 1.0) - 0.5), 0.04)
        return mix(I["stone"], I["bark"], (course + joint) * 0.8)

    def wall(rows):
        def paint(m, v):
            skirt = 1 - cut(m, 0.28)
            win = (1 - cut(np.abs(np.mod(v * rows, 1.0) - 0.5), 0.13)) * (cut(m, 0.45) * (1 - cut(m, 0.75)))
            top = cut(m, 0.92)
            return mix(mix(CREAM, BLACK, skirt + win), BLACK, top)
        return paint

    def roof(m, v):
        tiles = 1 - cut(np.abs(np.mod(v * 48, 1.0) - 0.5), 0.12)
        eave = 1 - cut(m, 0.12)
        return mix(mix(RED, DARK, tiles * 0.9), BLACK, eave)

    def sweep(eave, top, power):
        return lambda m: top + np.power(1 - m, power) * (eave - top)
    parts += [
        tier(0, 0.7, lambda m: 1.1 + np.power(1 - m, 2) * 0.35, stones, "flat"),
        tier(0.65, 1.65, lambda m: np.full_like(m, 0.95), wall(8), "flat"),
        tier(1.55, 1.95, sweep(1.25, 0.66, 2.4), roof, "flat"),
        tier(1.85, 2.6, lambda m: np.full_like(m, 0.72), wall(6), "flat"),
        tier(2.5, 2.85, sweep(0.98, 0.48, 2.4), roof, "flat"),
        tier(2.75, 3.35, lambda m: np.full_like(m, 0.52), wall(4), "flat"),
        tier(3.25, 4.0, sweep(0.8, 0.03, 1.8), roof, "point"),
    ]

    y0 = MOUND_TOP - 0.2
    right = dict(path=[(kx - 0.6, y0, 1.6), (kx - 0.1, y0 + 1.2, 2.2), (kx - 0.8, y0 + 2.2, 3.0), (kx - 0.3, y0 + 3.1, 3.7), (kx - 0.6, y0 + 3.6, 4.4)],
                 pads=[(kx - 0.4, y0 + 3.7, 4.5, 1.15), (kx - 1.5, y0 + 2.6, 3.7, 0.85), (kx + 0.5, y0 + 2.3, 2.6, 0.8), (kx - 0.9, y0 + 3.15, 2.9, 0.7)])
    left = dict(path=[(kx - 0.2, y0, -1.7), (kx + 0.3, y0 + 1.0, -2.3), (kx - 0.3, y0 + 1.9, -3.0), (kx + 0.1, y0 + 2.6, -3.7)],
                pads=[(kx + 0.2, y0 + 2.7, -3.85, 1.05), (kx - 0.9, y0 + 2.1, -3.4, 0.8), (kx + 0.8, y0 + 1.7, -2.3, 0.7)])

    def cones(path, pads):
        out = [(path[i], path[i + 1], 0.22 * (1 - i * 0.2), 0.22 * (1 - (i + 1) * 0.2)) for i in range(len(path) - 1)]
        for x, y, z, _ in pads:
            near = min(path, key=lambda p: math.hypot(p[0] - x, p[1] - y, p[2] - z))
            out.append((near, (x, y - 0.05, z), 0.11, 0.07))
        return out

    def bark(a, b):
        def paint(m, v):
            p = a[None, :] + (b - a)[None, :] * m[:, None]
            crack = 1 - cut(np.abs(np.sin(p[:, 1] * 11 + np.sin(p[:, 0] * 7) * 2)), 0.25)
            return mix(I["bark"], BLACK, crack * 0.7)
        return paint

    for a, b, ra, rb in cones(right["path"], right["pads"]) + cones(left["path"], left["pads"]):
        # draw.copies "cone": a round cone (sphere caps of ra and rb). As a strand: the spine runs on by each cap's
        # radius past its end, the girth stays linear in the cone's own length, and a round tip of the cap's length closes it.
        a, b = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
        d = unit(b - a)
        L = float(np.linalg.norm(b - a))
        A, B = a - d * ra, b + d * rb
        Lt = L + ra + rb
        girth = lambda m, ra=ra, rb=rb, L=L, Lt=Lt: ra + (rb - ra) * np.clip((m * Lt - ra) / L, 0, 1)  # noqa: E731
        parts.append(build_strand(lambda m, A=A, B=B: A + (B - A) * m[:, None], girth, bark(a, b), along=14, around=10,
                                  tips=(("round", ra / Lt), ("round", rb / Lt)), up=(1, 0, 0) if abs(d[0]) < 0.9 else (0, 1, 0), outline=0.035))

    def pad_paint(m, v):
        needles = 1 - cut(np.abs(np.sin(m * 34 + v * 17)), 0.35)
        under = cut(np.abs(v - 0.5), 0.22)
        return mix(mix(I["moss"], I["mossDeep"], needles * 0.85), I["mossDeep"], 1 - under)
    for x, y, z, r in right["pads"] + left["pads"]:
        sg = math.copysign(1.0, z)
        p0 = np.array([x - r * 0.25, y, z - r * 0.55 * sg])
        p1 = np.array([x + r * 0.25, y, z + r * 0.55 * sg])
        parts.append(build_strand(lambda m, p0=p0, p1=p1: p0 + (p1 - p0) * m[:, None], r * 0.85, pad_paint, along=10 * 2, around=16 * 2, aspect_fn=0.32,
                                  squareness=2.4, tips=(("round", 0.5), ("round", 0.5)), up=(0, 1, 0), outline=0.04))
    return parts


# ---- the whole crab -------------------------------------------------------------------------------------------------
def _carry(g: SurfGrid, body: Frame) -> SurfGrid:
    g.pos = body.point(g.pos).astype(np.float32)
    g.norm = body.vector(g.norm).astype(np.float32)
    return g


def build_mask_grids(origin_xz=(0.0, 0.0), t=0.0, yaw=0.0, lift=0.0, lean=0.0, claw_raise=0.0, claw_open=0.0, slam=0.0,
                     mood=None, audience=None) -> list[SurfGrid]:
    """Every surface and strand of the mask crab, posed.

    origin_xz:  where the body stands on the water (world x, z).
    t:          seconds: the sode's late sway and the tassels' swing (kabuto.ts; period 3.2 s).
    yaw:        heading, radians from +x toward +z.  lift: body rise above `ride` (units).  lean: nose-down pitch (rad).
    claw_raise: 0..1 of Claw Crush's wind-up: the crusher's wrist climbs `crushRise` 7.8 and coils `crushCoil` 3.0 back,
                its palm unfolding (fold = 1 - claw_raise).
    claw_open:  0..1 of the crusher's gape from shut (0.28) to the wind-up's wide (1.13).
    slam:       0..1 of the strike: the crusher drives to the crush disc (world (9.6, 5.6)); the sode and tassels are
                flung (their `swing` amplitudes).
    mood:       [(name, weight), ...] struck over the CAST in order (mask.ts `show`); default: the glare (`furious`)
                weighted by claw_raise, then `wincing` by slam, as the score strikes them around Claw Crush.
    audience:   world point the face plays to (rig.audience); default the crab's own game camera (23, 27, 21).
    """
    body, ground = body_frame(origin_xz, yaw, lift, lean)
    aud_local = body.inverse_point(audience) if audience is not None else np.array(OWN_AUDIENCE)
    if mood is None:
        mood = [("furious", claw_raise), ("wincing", slam)]
    c = expression(mood)
    face = Face(c, aud_local)

    grids: list[SurfGrid] = []
    grids.append(kabuto_hull())
    for s in (-1, 1):
        grids.append(sode(s, t, slam))
        grids.append(tassel(s, t, slam))
    grids.append(face.surface())
    for s in (1, -1):
        grids.append(face.eye(s))
        grids.append(face.brow(s))
        grids.append(face.tusk(s))
    for s in (-1, 1):
        for i, (fx, fz) in enumerate(LEG_FEET):
            foot_w = ground.point(np.array([fx, FLOOR, s * fz]))
            g, _ = armoured_leg(s, i, body.inverse_point(foot_w))
            grids.append(g)
    # The crusher (right, 1.4) and the cutter (left, 1.0), at the gauntlet's rest: held low and wide.
    rest_r = np.array([C_TO + 0.9 * CRUSHER, -0.35, (C_WIDTH * 0.62 + 0.9 * CRUSHER)])
    rest_l = np.array([C_TO + 0.9 * CUTTER, -0.35, -(C_WIDTH * 0.62 + 0.9 * CUTTER)])
    raised = rest_r + np.array([-CRUSH_COIL, CRUSH_RISE, 0.0]) * claw_raise
    disc = body.inverse_point(np.array([9.6, -0.6, 5.6]))   # crushCentre on the water, the palm landing half short
    wrist_r = raised * (1 - slam) + disc * slam
    gape = 0.28 + claw_open * 0.85
    g_r, _ = claw(1, CRUSHER, wrist_r, gape, fold=1.0 - claw_raise * (1 - slam))
    g_l, _ = claw(-1, CUTTER, rest_l, 0.3, fold=1.0)
    grids += g_r + g_l
    grids += keep_parts()
    return [_carry(g, body) for g in grids]


if __name__ == "__main__":
    import time as _t
    t0 = _t.time()
    gs = build_mask_grids()
    print(len(gs), "grids", sum((g.pos.shape[0] - 1) * (g.pos.shape[1] - 1) * 2 for g in gs), "triangles", f"{_t.time() - t0:.2f}s")
