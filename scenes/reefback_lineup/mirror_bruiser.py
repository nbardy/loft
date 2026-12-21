"""NumPy float32 mirror of scenes/reefback_lineup/bruiser.loft (`bruiser_sdf` and the paint half of `bruiser_mat`).

    sdf(P, t, pose)        -> (N,) float32 distance      P: (N,3) crab-local points
    mat(P, Nrm, t, pose)   -> dict of paint arrays        (alb, rough, chit, coatw, em, ssc, grp; also coatr, shc)

Structure: every Loft group is a `Node` (a bounding sphere, a cull margin and an exact function). A node evaluates its
exact function only on points whose distance to the sphere is below the margin and returns the sphere distance (a
conservative lower bound of the group) elsewhere, so surfaces are exact and sphere tracing stays correct. Regions are
nodes whose children are nodes (hierarchical culling); `sdf` is the min of the top-level regions.

Cull margins are 0.3 for plain min-combined round primitives and larger (documented per node) where the group is
smooth-blended into a neighbour (smin k) or built from anisotropic ellipsoids (an ellipsoid's distance estimate is
only ~min(r)/max(r) of the true distance), so culled and unculled agree wherever the result is below 0.2.

Deviations from bruiser.loft (all documented here, none in the distance field):
  * paint: `granules` / `limb_tilt` / the bump `tilt` are ignored (they only perturb shading normals).
  * `barnacle_crust` (stdlib/textures/chitin_warp.loft needs noise2 / facet_site) is replaced by `_barnacle_crust`: the
    same crater-on-a-lattice mask with an axis-aligned lattice site and a sine product instead of noise2. Only the rock
    paint (group 15, above the tide line) uses it.
  * generated numbers are rounded to the 4 decimals the .loft prints (`f"{x:.4f}"`), exactly as the GPU sees them.
Pose constants (wrist, IK knees, angles, antenna points ...) are computed once per pose in float64 and cached.
"""
import functools
import math
import os
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import loftnp as L  # noqa: E402
import reefback_gen as GEN  # noqa: E402

F = np.float32
f64 = np.float64
POSE_KEYS = ("pose_y", "lean_z", "roll", "yaw", "claw_lift", "claw_out", "small_lift", "slam_phase", "click_phase")
_CULL = True  # module switch: False evaluates every group exactly everywhere (self-check)


# ---------------------------------------------------------------------------------------------------------------
# float64 constant maths (per-pose constants; the points only ever see float32 arrays and python-float scalars)
# ---------------------------------------------------------------------------------------------------------------
def V(*xs):
    return np.array(xs, dtype=f64)


def _n(a):
    a = np.asarray(a, f64)
    return a / max(float(np.linalg.norm(a)), 1e-30)


def _mixk(a, b, t):
    return np.asarray(a, f64) + (np.asarray(b, f64) - np.asarray(a, f64)) * t


def _ss(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def _ry(v, a):
    c, s = math.cos(a), math.sin(a)
    return np.array([c * v[0] + s * v[2], v[1], c * v[2] - s * v[0]], f64)


def _rx(v, a):
    c, s = math.cos(a), math.sin(a)
    return np.array([v[0], c * v[1] + s * v[2], c * v[2] - s * v[1]], f64)


def _rz(v, a):
    c, s = math.cos(a), math.sin(a)
    return np.array([c * v[0] + s * v[1], c * v[1] - s * v[0], v[2]], f64)


_ROT = {"x": _rx, "y": _ry, "z": _rz}


def C(x):
    """A float32 constant array for point maths."""
    return np.asarray(x, F)


def _ik(a, c, l1, l2, bend):
    return L.ik(a, c, l1, l2, bend).astype(f64)


class Frame:
    """`b |> move(m) |> rot_*(..)...`: p(b) = M (b + m); out(v) = M^T v - m."""

    def __init__(self, mv, rots):
        self.mv = np.asarray(mv, f64)
        cols = []
        for e in np.eye(3):
            x = e
            for ax, a in rots:
                x = _ROT[ax](x, a)
            cols.append(x)
        self.M = np.stack(cols, axis=1)
        self.M32 = np.ascontiguousarray(self.M.T.astype(F))
        self.mv32 = self.mv.astype(F)

    def p(self, bs):
        return (bs + self.mv32) @ self.M32

    def out(self, v):
        return self.M.T @ np.asarray(v, f64) - self.mv

    def odir(self, v):
        return self.M.T @ np.asarray(v, f64)

    def bound(self, c, r):
        return (self.out(c), float(r))


# ---------------------------------------------------------------------------------------------------------------
# culling nodes
# ---------------------------------------------------------------------------------------------------------------
def _ds(bs, c, R):
    d = bs - c
    return np.sqrt(np.einsum("ij,ij->i", d, d)) - R


def _enclose(cs, rs):
    cs = np.asarray(cs, f64)
    rs = np.asarray(rs, f64)
    lo = np.min(cs - rs[:, None], axis=0)
    hi = np.max(cs + rs[:, None], axis=0)
    c = (lo + hi) * 0.5
    return c, float(np.max(np.linalg.norm(cs - c, axis=1) + rs))


class Node:
    __slots__ = ("c", "R", "margin", "fn")

    def __init__(self, c, R, margin, fn):
        self.c = C(c)
        self.R = float(R)
        self.margin = float(margin)
        self.fn = fn

    @staticmethod
    def of(kids, fn=None, margin=None, pad=0.0):
        c, R = _enclose([k.c for k in kids], [k.R for k in kids])
        m = max(k.margin for k in kids)
        if margin is not None:
            m = max(m, margin)
        if fn is None:
            fn = lambda bs: functools.reduce(np.minimum, [k(bs) for k in kids])  # noqa: E731
        return Node(c, R + pad, m, fn)

    @staticmethod
    def leaf(items, fn, margin=0.3, pad=0.0):
        c, R = _enclose([i[0] for i in items], [i[1] for i in items])
        return Node(c, R + pad, margin, fn)

    def __call__(self, bs):
        if not _CULL:
            return self.fn(bs)
        ds = _ds(bs, self.c, self.R)
        idx = np.flatnonzero(ds < self.margin)
        if idx.size == 0:
            return ds
        if idx.size == ds.size:
            return self.fn(bs)
        ds[idx] = self.fn(bs[idx])
        return ds


# ---- min-combined primitive sets (vectorised over a chunk of primitives) and their cluster trees ----
class ConeSet:
    def __init__(self, A, B, ra, rb):
        self.A = np.asarray(A, f64)
        self.B = np.asarray(B, f64)
        self.ra = np.asarray(ra, f64)
        self.rb = np.asarray(rb, f64)
        ba = self.B - self.A
        self.ln = np.linalg.norm(ba, axis=1)
        delta = self.ra - self.rb
        if np.any(self.ln <= np.abs(delta)):  # loftnp.round_cone's degenerate branch is not needed by any scene list
            raise ValueError("round_cone with one end swallowing the other")
        span = np.maximum(self.ln, 1e-6)
        self.axis = ba / span[:, None]
        s = delta / span
        c = np.sqrt((1 - s) * (1 + s))
        self.s = s
        self.soc = s / np.maximum(c, 1e-6)

    def bounds(self):
        return (self.A + self.B) * 0.5, self.ln * 0.5 + np.maximum(self.ra, self.rb)

    def eval(self, bs, ids):
        A, ax, ln, s, soc, ra = (C(self.A[ids]), C(self.axis[ids]), C(self.ln[ids]), C(self.s[ids]),
                                 C(self.soc[ids]), C(self.ra[ids]))
        x, y, z = bs[:, 0:1], bs[:, 1:2], bs[:, 2:3]
        out = None
        step = max(1, 600000 // max(len(bs), 1))
        for i in range(0, len(ids), step):
            sl = slice(i, i + step)
            px, py, pz = x - A[sl, 0], y - A[sl, 1], z - A[sl, 2]
            ax_, ay_, az_ = ax[sl, 0], ax[sl, 1], ax[sl, 2]
            yy = px * ax_ + py * ay_ + pz * az_
            rx, ry, rz = px - ax_ * yy, py - ay_ * yy, pz - az_ * yy
            rho = np.sqrt(rx * rx + ry * ry + rz * rz)
            st = np.minimum(np.maximum(yy - rho * soc[sl], 0.0), ln[sl])
            dx, dy, dz = px - ax_ * st, py - ay_ * st, pz - az_ * st
            d = (np.sqrt(dx * dx + dy * dy + dz * dz) - (ra[sl] - s[sl] * st)).min(axis=1)
            out = d if out is None else np.minimum(out, d)
        return out


class SphereSet:
    def __init__(self, c, r):
        self.c = np.asarray(c, f64)
        self.r = np.asarray(r, f64)

    def bounds(self):
        return self.c, self.r

    def eval(self, bs, ids):
        c, r = C(self.c[ids]), C(self.r[ids])
        x, y, z = bs[:, 0:1], bs[:, 1:2], bs[:, 2:3]
        out = None
        step = max(1, 600000 // max(len(bs), 1))
        for i in range(0, len(ids), step):
            sl = slice(i, i + step)
            dx, dy, dz = x - c[sl, 0], y - c[sl, 1], z - c[sl, 2]
            d = (np.sqrt(dx * dx + dy * dy + dz * dz) - r[sl]).min(axis=1)
            out = d if out is None else np.minimum(out, d)
        return out


class CapSet:
    def __init__(self, A, B, r):
        self.A = np.asarray(A, f64)
        self.B = np.asarray(B, f64)
        self.r = np.asarray(r, f64)

    def bounds(self):
        return (self.A + self.B) * 0.5, np.linalg.norm(self.B - self.A, axis=1) * 0.5 + self.r

    def eval(self, bs, ids):
        out = None
        for i in ids:
            d = L.capsule(bs, C(self.A[i]), C(self.B[i]), float(self.r[i]))
            out = d if out is None else np.minimum(out, d)
        return out


def _cluster(cs, rs, rmax):
    cl = []  # each: [ids, c, R]
    for i in range(len(cs)):
        placed = False
        for k in sorted(range(len(cl)), key=lambda k: float(np.linalg.norm(cl[k][1] - cs[i]))):
            ids = cl[k][0] + [i]
            c, R = _enclose(cs[ids], rs[ids])
            if R <= rmax:
                cl[k] = [ids, c, R]
                placed = True
                break
        if not placed:
            cl.append([[i], np.asarray(cs[i], f64), float(rs[i])])
    return [c[0] for c in cl]


def tree(S, rleaf, rtop, margin=0.3):
    cs, rs = S.bounds()
    leaves = []
    for ids in _cluster(cs, rs, rleaf):
        ids = np.array(ids)
        c, R = _enclose(cs[ids], rs[ids])
        leaves.append(Node(c, R, margin, (lambda ids: lambda bs: S.eval(bs, ids))(ids)))
    if len(leaves) == 1:
        return leaves[0]
    lc = np.array([n.c for n in leaves], f64)
    lr = np.array([n.R for n in leaves], f64)
    tops = [Node.of([leaves[i] for i in g]) for g in _cluster(lc, lr, rtop)]
    return tops[0] if len(tops) == 1 else Node.of(tops)


# ---------------------------------------------------------------------------------------------------------------
# colours and small maths (bruiser.loft br_* helpers)
# ---------------------------------------------------------------------------------------------------------------
BrBlack, BrIndigo, BrCream = C([0.075, 0.07, 0.09]), C([0.13, 0.20, 0.37]), C([0.93, 0.88, 0.75])
BrBrick, BrBrickDark, BrMoss = C([0.66, 0.22, 0.13]), C([0.42, 0.12, 0.09]), C([0.47, 0.56, 0.24])
BrMossDeep, BrStone, BrBark = C([0.20, 0.32, 0.17]), C([0.70, 0.63, 0.50]), C([0.30, 0.20, 0.14])
BrCoral, BrMussel, BrKelp = C([0.86, 0.56, 0.46]), C([0.15, 0.19, 0.31]), C([0.43, 0.46, 0.17])
BrCoralDeep, BrMaw, BrTongue = C([0.80, 0.33, 0.27]), C([0.25, 0.06, 0.08]), C([0.70, 0.30, 0.30])

BrEyeR = V(1.0772, 0.95, 1.2)
BrEyeL = V(1.1529, 0.82, -1.15)
BrEyeFront = V(0.96547, 0.0, 0.26068)
BrEyeSide = V(-0.26068, 0.0, 0.96547)
BrToward = V(0.848, 0.0, 0.530)
BrTowerFoot = V(-8.692, -0.85, -1.488)
BrTowerDir = V(-0.22827, 0.97238, -0.04852)
TWR_X, TWR_Z = -0.049862, 0.230229

cut = L.cut
smin, smax, ssub = L.smin, L.smax, L.ssub


def mixc(a, b, t):
    """Colour mix: a, b (3,) or (n,3); t scalar or (n,)."""
    a = np.asarray(a, F)
    b = np.asarray(b, F)
    t = np.asarray(t, F)
    return a + (b - a) * (t[..., None] if t.ndim else t)


def mixs(a, b, t):
    return np.asarray(a, F) + (np.asarray(b, F) - np.asarray(a, F)) * np.asarray(t, F)


def fract(x):
    return x - np.floor(x)


def clampf(x, a, b):
    return np.minimum(np.maximum(x, a), b)


def br_mottle(m, v):
    return cut(np.sin(m * 23.0 + np.sin(v * 31.0) * 1.7) * np.sin(v * 41.0 + np.sin(m * 17.0) * 1.3), 0.575)


def br_mortar(m, v, courses, rnd):
    course = 1.0 - cut(np.abs(fract(m * courses) - 0.5), 0.06)
    joint = (1.0 - cut(np.abs(fract(v * rnd + np.floor(m * courses) * 0.5) - 0.5), 0.06)) * 0.7
    return np.maximum(course, joint)


def br_ell(x, y, cx, cy, rx, ry):
    return np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)


def br_turn(a, b):
    return (fract((a - b) / 6.2831853 + 0.5) - 0.5) * 6.2831853


def _rim_y(x):
    return -0.85 + (-0.1875 + 0.85) * L.smoothstep(-4.42, -1.12, x)


# ---------------------------------------------------------------------------------------------------------------
# pose scalars (f64)
# ---------------------------------------------------------------------------------------------------------------
def _slam_p(s):
    return _ss(0.0, 0.4, s) * (1.0 - _ss(0.88, 1.0, s))


def _slam_q(s):
    return _ss(0.45, 0.75, s)


def _claw_wrist(wave, out, sp, sq):
    rest = V(4.8, 1.2 + 1.1 * wave, 6.055 + 0.8 * wave + 1.2 * out)
    return _mixk(_mixk(rest, V(3.3, 1.6, 5.555), sp), V(6.4, -0.3, 3.6), sp * sq)


def _claw_a(wave, sp, sq):
    rest_a = _n(V(-0.3 + 0.1 * wave, 0.92 + 0.35 * wave, 0.3 + 0.75 * wave))
    back_a = _n(V(0.0, 0.8, 0.0) - BrToward * 0.6)
    hit_a = _n(BrToward - V(0.0, 0.1, 0.0))
    return _n(_mixk(_mixk(rest_a, back_a, sp), hit_a, sp * sq))


def _claw_o(wave, sp, sq):
    a = _claw_a(wave, sp, sq)
    back_n = _n(V(0.0, 0.6, 0.0) + BrToward * 0.8)
    n_raw = _mixk(_mixk(V(0.7, 0.0, 0.7), back_n, sp), V(0.0, 1.0, 0.0), sp * sq)
    return _n(np.cross(n_raw, a))


def _frame_angles(a, o):
    al = math.atan2(a[2], a[0])
    be = math.atan2(a[1], math.hypot(a[0], a[2]))
    o2 = _rz(_ry(o, al), be)
    return al, be, math.atan2(o2[2], o2[1])


def _gape(wave, sp, sq, click):
    return (0.12 + 0.45 * wave + (1.05 - (0.12 + 0.45 * wave)) * sp) * (1.0 - sp * _ss(0.55, 0.95, sq)) * (1.0 - click)


def _dactyl_pt(g, s):
    xh = V(math.cos(g), math.sin(g), 0.0)
    yh = V(-math.sin(g), math.cos(g), 0.0)
    return V(4.752, 1.026, 0.0) + (xh * (math.sin(0.75 * s) / 0.75) - yh * ((1.0 - math.cos(0.75 * s)) / 0.75)) * 4.32


def _foot(k):
    return [V(6.8, -1.7, 8.2), V(4.0, -1.7, 9.6), V(0.8, -1.7, 9.9), V(-2.6, -1.7, 9.0)][k]


def _shell_out(x, y, down):
    ys = abs(y) / (down if y < 0.0 else 2.0)
    return 1.5 * max(1.0 - (abs(x) / 2.788) ** 3 - ys ** 3, 0.000001) ** 0.33333333


def _lid_normal(ang, slant, dn):
    # bruiser.loft br_lid_normal; br_lid's map frame cuts by the same plane, so a dot product here is exact.
    return (V(0.0, 1.0, 0.0) * math.cos(slant) + BrEyeSide * math.sin(slant)) * (math.sin(ang) * dn) - BrEyeFront * math.cos(ang)


def _brow_pt(c, rb, phi, th):
    return c + (V(0.0, 1.0, 0.0) * math.cos(th) + (BrEyeFront * math.cos(phi) + BrEyeSide * math.sin(phi)) * math.sin(th)) * rb


def _brow_th(brow, slant, cock, cock_brow, u):
    over = 0.15 + brow * 1.05 - cock * cock_brow
    b0 = min(max(over + slant * 0.65, 0.0), 1.7)
    b1 = min(max(over - 0.08, 0.0), 1.5)
    b2 = min(max(over - slant * 0.3 + 0.12, 0.0), 1.5)
    return b0 + (b1 - b0) * (2.0 * u) if u < 0.5 else b1 + (b2 - b1) * (2.0 * u - 1.0)


def _antenna_pt(root, s, long, lag, seed, t, m):
    late = m * lag
    lean = -0.1 + 0.07 * math.sin(0.9 * (t - late) + seed)
    a = lean + 1.25 * m
    back = (math.cos(lean) - math.cos(a)) / 1.25 * long
    rise = (math.sin(a) - math.sin(lean)) / 1.25 * long
    w = 1.9634954
    trail = (math.sin(w * (t - late)) - math.sin(w * t)) * 0.55 * m
    out = s * (0.12 * m + 0.12 * m * m) * long + trail
    return root + V(-back, rise, out)


def _q4(x):
    """The .loft prints generated numbers with 4 decimals."""
    return np.array([float(f"{float(e):.4f}") for e in np.ravel(x)], f64).reshape(np.shape(x))


# ---------------------------------------------------------------------------------------------------------------
# island (static, body frame)
# ---------------------------------------------------------------------------------------------------------------
def _island_u(bs):
    return bs[:, 0] + 2.43, bs[:, 1], bs[:, 2] * 0.9556


def _hull_pt(bear, g):
    tc = min(max((g - 0.42) / 0.58, 0.0), 1.0)
    r = 4.3 * (0.55 + 0.45 * tc)
    x = r * math.cos(bear)
    yr = GEN.rim_y(x - 2.43)
    return V(x, yr + (0.8 - 0.8 * tc) * (3.6 - yr), r * math.sin(bear))


def _hull(ux, uy, uz):
    yr = _rim_y(ux - 2.43)
    tt = clampf((uy - yr) / 3.28, 0.0, 1.0)
    return np.sqrt(ux * ux + uz * uz) - (4.3 - 1.935 * tt)


def _cap(ux, uy, uz):
    yr = _rim_y(ux - 2.43)
    k = np.minimum(np.sqrt(ux * ux + uz * uz), 2.365) / 2.365
    h = 3.6 - 0.2 * (3.6 - yr) * k * k + 0.08 * np.sin(ux * 1.7 + 0.3) * np.sin(uz * 1.3 + 1.1)
    return (uy - h) * 0.43


def _ledge_fn(g, w, bear, span):
    p0, p1 = _hull_pt(bear, g), _hull_pt(bear, g + w)
    rad1, p0y = float(math.hypot(p1[0], p1[2])), float(p0[1])
    s1, c1, s2, c2 = math.sin(bear + span), math.cos(bear + span), math.sin(bear - span), math.cos(bear - span)

    def f(ux, uy, uz):
        ring = np.maximum(np.maximum(np.sqrt(ux * ux + uz * uz) - rad1, uy - p0y), p0y - 0.9 - uy)
        return np.maximum(ring, np.maximum(ux * -s1 + uz * c1, ux * s2 + uz * -c2))
    return f


_PLATES = [(0.5934, 0.5236, 0.6283, 0.43, 0.48), (2.7576, 0.5934, 0.6632, 0.42, 0.5), (4.7473, 0.5236, 0.5760, 0.44, 0.46),
           (1.6755, 0.3142, 0.2618, 0.56, 0.32), (3.7001, 0.3491, 0.2094, 0.6, 0.28), (5.7596, 0.4189, 0.2967, 0.54, 0.34)]


def _plate_consts(root, sweep, half, tip, thick):
    gm = 1.0 - 0.55 * (1.0 - tip)
    bm = root - sweep * 0.55
    wm = half * 0.9018
    dn = V(0.0, 0.35, 0.0)
    a1 = _hull_pt(root + half, 1.0) - dn
    a2 = _hull_pt(root - half, 1.0) - dn
    m1, m2 = _hull_pt(bm + wm, gm), _hull_pt(bm - wm, gm)
    tp, ins = _hull_pt(root - sweep, tip), _hull_pt(bm, gm)
    edges = []
    for a, b in ((a1, m1), (m1, tp), (a2, m2), (m2, tp)):
        mid = (a + b) * 0.5
        n = _n(np.cross(b - a, _n(V(mid[0], 0.0, mid[2]))))
        n = n * (-1.0 if float(np.dot(ins - a, n)) > 0.0 else 1.0)
        edges.append((n, float(np.dot(a, n))))
    return edges, float(min(a1[1], a2[1]) - 0.3), thick, [a1, a2, m1, m2, tp]


def _plate_fn(consts):
    edges, ylow, thick, _ = consts

    def f(ux, uy, uz):
        u = np.stack([ux, uy, uz], axis=1)
        cone = _hull(ux, uy, uz)
        e = [u @ C(n) - F(d) for n, d in edges]
        outline = np.maximum(np.maximum(e[0], e[1]), np.maximum(e[2], e[3]))
        slab = np.maximum(cone * 0.84 - thick, -cone * 0.84 - 0.25) * 0.47
        return smax(smax(slab, outline, 0.2), ylow - uy, 0.1)
    return f


def _u_to_b(p):
    return V(p[0] - 2.43, p[1], p[2] / 0.9556)


_FR_COVE = Frame(V(6.4040, 1.35, -1.1897), [("y", 2.8623)])
_FR_SAND = Frame(V(7.0013, 1.65, -1.3474), [("y", 2.8623)])
_FR_SHELF = Frame(V(5.2016, 1.55, -4.4022), [("y", 2.1293)])
_FR_TOWER = Frame(V(8.692, 0.85, 1.488), [("x", TWR_X), ("z", TWR_Z)])
_FR_HEAD = Frame(V(-4.3, -0.45, 0.0), [("z", 0.7)])
_R125 = C([1.25, 1.2, 1.25])


def _cove(bs):
    return L.ellipsoid(_FR_COVE.p(bs), _R125)


def _carapace(bs):
    e = L.ellipsoid(bs - C([1.7, 0.05, 0.0]), C([3.3, 1.25, 4.1]))
    r = L.round_box(bs - C([1.7, 0.0, 0.0]), C([2.5, 0.95, 3.35]), 0.45)
    return smin(e, r, 0.5)


@functools.lru_cache(maxsize=1)
def _static():
    S = {}
    # --- island: hull (+ledges, cove) and the six plates ---
    led = [_ledge_fn(0.6, 0.07, 2.4435, 0.4887), _ledge_fn(0.66, 0.06, 5.1661, 0.3840)]

    def hull_all(bs):
        ux, uy, uz = _island_u(bs)
        hull = np.maximum(np.maximum(_hull(ux, uy, uz) * 0.39, _cap(ux, uy, uz)), -(uy + 1.95))
        ledges = np.minimum(led[0](ux, uy, uz), led[1](ux, uy, uz))
        return ssub(smin(hull, ledges, 0.12), _cove(bs), 0.2)
    # u-space box (|u.x|,|u.z| <= 4.3, y -1.95..3.68) -> a sphere about (-2.43, 0.865, 0) in b; margin .6: hull*0.84, cap*0.75
    S["hull_all"] = Node(V(-2.43, 0.865, 0.0), math.hypot(4.5, 2.82) + 0.15, 0.6, hull_all)
    plates = []
    for pl in _PLATES:
        cs = _plate_consts(*pl)
        pts = np.array([_u_to_b(p) for p in cs[3]])
        c, R = _enclose(pts, np.zeros(len(pts)))
        f = _plate_fn(cs)
        # pad: slab reaches 0.3 inside / ~0.6 outside the hull, plus smax blends 0.2
        plates.append(Node(c, R + 0.9, 0.6, (lambda f: lambda bs: f(*_island_u(bs)))(f)))
    S["plates_all"] = Node.of(plates, fn=lambda bs: ssub(functools.reduce(np.minimum, [p(bs) for p in plates]), _cove(bs), 0.2),
                              margin=0.6)
    S["island"] = Node.of([S["hull_all"], S["plates_all"]], fn=lambda bs: smin(S["hull_all"](bs), S["plates_all"](bs), 0.1))

    # --- rock and sand ---
    lean = _q4(GEN.STACK_LEAN)
    stacks = [((-5.5040, -2.05, 5.0470), (-5.5040 + lean[0], 0.95, 5.0470 - lean[0]), 0.72, 0.3024),
              ((-5.5230, -2.05, 6.1370), (-5.5230 + lean[1], 0.15, 6.1370 - lean[1]), 0.5, 0.21),
              ((-5.4160, -2.05, 7.0170), (-5.4160 + lean[2], -0.45, 7.0170 - lean[2]), 0.36, 0.1512)]
    stk = tree(ConeSet([s[0] for s in stacks], [s[1] for s in stacks], [s[2] for s in stacks], [s[3] for s in stacks]), 3.0, 9.0)
    rc_a, rc_b = C([-6.0, -2.25, -0.89]), C([-9.9, -1.95, -1.76])
    mound_c, mound_r = C([-8.692, -1.6, -1.488]), C([1.35, 1.05, 1.35])
    rd_a, rd_b = V(-6.0, -2.25, -0.89), V(-9.9, -1.95, -1.76)
    ridge = Node.leaf([((rd_a + rd_b) / 2, np.linalg.norm(rd_b - rd_a) / 2 + 1.35), (V(-8.692, -1.6, -1.488), 1.35)],
                      lambda bs: smin(L.round_cone(bs, rc_a, rc_b, 1.35, 0.8), L.ellipsoid(bs - mound_c, mound_r), 0.4),
                      margin=1.0, pad=0.1)
    sh_r = C([1.6, 0.62, 1.1])
    shelf = Node.leaf([(_FR_SHELF.out(V(0, 0, 0)), 1.6)], lambda bs: L.ellipsoid(_FR_SHELF.p(bs), sh_r), margin=0.8)
    bo = [(V(-6.9907, -1.22, 2.2733), 0.2), (V(-7.3180, -1.2, 1.2512), 0.27)]
    bould = tree(SphereSet([b[0] for b in bo], [b[1] for b in bo]), 3.0, 9.0)
    S["rock"] = Node.of([shelf, stk, ridge, bould])
    sd_r = C([1.7, 0.42, 1.3])
    # ellipsoid [1.7,0.42,1.3]: distance estimate is 0.25 of the truth along x, so margin 0.3/0.25
    S["sand"] = Node.leaf([(_FR_SAND.out(V(0, 0, 0)), 1.7)], lambda bs: L.ellipsoid(_FR_SAND.p(bs), sd_r), margin=1.2)
    S["shore"] = Node.of([S["rock"], S["sand"]])

    # --- the beacon ---
    fr = _FR_TOWER
    o_ = V(0, 0, 0)
    ta, tb = C([0, 0, 0]), C([0, 3.6, 0])
    tc, td = C([0, -0.2, 0]), C([0, 1.08, 0])
    S["tower"] = Node.leaf([fr.bound((0, 1.8, 0), 1.8 + 0.72), fr.bound((0, 0.44, 0), 0.64 + 0.83)],
                           lambda bs: np.minimum(L.round_cone(fr.p(bs), ta, tb, 0.72, 0.46), L.round_cone(fr.p(bs), tc, td, 0.83, 0.6)))

    def gallery(bs):
        v = fr.p(bs)
        rho = np.sqrt(v[:, 0] ** 2 + v[:, 2] ** 2) - 0.66
        y = v[:, 1] - 3.348
        return (np.sqrt(rho * rho + y * y) - 0.13) * 0.7071
    # the torus is 0.7071-scaled: margin 0.3/0.7071
    S["gallery"] = Node.leaf([fr.bound((0, 3.348, 0), 0.66 + 0.13)], gallery, margin=0.45)
    fa, fb = C([0, 4.75, 0]), C([0, 5.0, 0])

    def lantern(bs):
        pp = fr.p(bs)
        v = pp
        glass = np.maximum(np.sqrt(v[:, 0] ** 2 + v[:, 2] ** 2) - 0.5, np.abs(v[:, 1] - 3.921) - 0.375)
        roof = np.maximum(L.ellipsoid(v - C([0, 4.296, 0]), C([0.66, 0.6, 0.66])), 4.27 - v[:, 1])
        finial = np.minimum(L.capsule(pp, fa, fb, 0.04), L.sphere(v - C([0, 4.956, 0]), 0.125))
        return np.minimum(np.minimum(glass, roof), finial)
    S["lantern"] = Node.leaf([fr.bound((0, 3.921, 0), 0.63), fr.bound((0, 4.296, 0), 0.66), fr.bound((0, 4.9, 0), 0.2)], lantern, margin=0.5)
    sb = C([0.17, 0.345, 0.03])

    def shutters(bs):
        v = fr.p(bs)
        return np.minimum(L.round_box(v - C([0, 3.951, 0.56]), sb, 0.01), L.round_box(v - C([0, 3.951, -0.56]), sb, 0.01))
    S["shutters"] = Node.leaf([fr.bound((0, 3.951, 0.56), 0.39), fr.bound((0, 3.951, -0.56), 0.39)], shutters)

    # --- trees (trunks, crowns) and sea growth, from reefback_gen's lists as the .loft prints them ---
    tr = GEN.trees()
    ta_, tb_, tra, trb = [], [], [], []
    cc, cr, cl = [], [], []
    for a, b, ra, rb, crowns in tr:
        ta_.append(_q4(a)); tb_.append(_q4(b)); tra.append(ra); trb.append(rb)
        for c, r, lined in crowns:
            cc.append(_q4(c)); cr.append(float(f"{r:.4f}")); cl.append(bool(lined))
    S["trunks"] = tree(ConeSet(ta_, tb_, tra, trb), 1.2, 6.0)
    S["crowns"] = tree(SphereSet(cc, cr), 1.2, 6.0)
    S["crowns_lined"] = SphereSet(np.array(cc)[np.array(cl)], np.array(cr)[np.array(cl)])
    gr = GEN.growth()
    for kind, name in (("barnacle", "barn"), ("mussel", "muss"), ("coral", "coral"), ("kelp", "kelp")):
        items = [s for s in gr if s[0] == kind]
        S[name] = tree(ConeSet([_q4(s[1]) for s in items], [_q4(s[2]) for s in items], [float(f"{s[3]:.4f}") for s in items],
                               [float(f"{s[4]:.4f}") for s in items]), 0.9, 3.5)
    S["grown"] = Node.of([S["trunks"], S["crowns"], S["barn"], S["muss"], S["coral"], S["kelp"]])
    return S


# ---------------------------------------------------------------------------------------------------------------
# the per-pose rig
# ---------------------------------------------------------------------------------------------------------------
class Rig:
    def __init__(self, t, pose):
        S = _static()
        self.S = S
        t = float(t)
        pose_y, lean_z, roll, yaw = (float(pose[k]) for k in ("pose_y", "lean_z", "roll", "yaw"))
        self.t, self.yaw, self.roll = t, yaw, roll
        org = V(0.0, 1.35 + pose_y, lean_z)
        self.org = org
        self.body = body = Frame(-org, [("y", yaw), ("x", roll)])
        wave = min(max(float(pose["claw_lift"]), 0.0), 1.0)
        cout = min(max(float(pose["claw_out"]), 0.0), 1.0)
        small = min(max(float(pose["small_lift"]), 0.0), 1.0)
        slam = min(max(float(pose["slam_phase"]), 0.0), 1.0)
        click = min(max(float(pose["click_phase"]), 0.0), 1.0)
        sp, sq = _slam_p(slam), _slam_q(slam)
        self.sp, self.sq, self.click, self.wave = sp, sq, click, wave
        self.jaw = jaw = min(max(0.5 + 0.42 * sp - 0.15 * click, 0.0), 1.0)
        self.brow, self.slant, self.cock = 0.42 + 0.38 * sp, 0.12 + 0.78 * sp, 1.0 - sp
        brow, slant, cock = self.brow, self.slant, self.cock

        # ---- legs (crab-local frame, evaluated on P) ----
        by = body.odir(V(0, 1, 0))
        bz = body.odir(V(0, 0, 1))
        self.by = by
        self.leg_pts, self.leg_nodes = [], []
        for i in range(8):
            s = -1.0 if i < 4 else 1.0
            k = i % 4
            root = body.out(V(3.2 - 1.2 * k, -0.1, s * 3.485))
            fl = _foot(k)
            foot = V(fl[0], fl[1], s * fl[2])
            ank = foot + by * 1.6
            knee = _ik(root, ank, 4.0, 3.8, by + bz * (0.4 * s))
            self.leg_pts.append((root, knee, ank, foot))
            m1, m2, m3 = root + (knee - root) * 0.5, knee + (ank - knee) * 0.5, ank + (foot - ank) * 0.5
            cs = CapSet([root, m1, knee, m2, ank, m3], [m1, knee, m2, ank, m3, foot], [0.47, 0.41, 0.36, 0.27, 0.19, 0.11])
            self.leg_nodes.append(tree(cs, 2.0, 12.0))

        # ---- the great claw ----
        w = _claw_wrist(wave, cout, sp, sq)
        self.w = w
        ang = _frame_angles(_claw_a(wave, sp, sq), _claw_o(wave, sp, sq))
        self.ang = ang
        g = _gape(wave, sp, sq, click)
        self.g = g
        sh = V(3.9, -0.1, 2.255)
        el = _ik(sh, w, 2.688, 2.52, V(0, 0.6, 1.0))
        self.el = el
        shC, elC, wC = C(sh), C(el), C(w)
        arm = Node.leaf([(((sh + el) / 2), np.linalg.norm(el - sh) / 2 + 0.88), ((el + w) / 2, np.linalg.norm(w - el) / 2 + 0.72), (el, 0.8)],
                        lambda bs: smin(smin(L.capsule(bs, shC, elC, 0.88), L.capsule(bs, elC, wC, 0.72), 0.25),
                                        L.sphere(bs - elC, 0.8), 0.2), margin=1.2, pad=0.1)
        self.hm = hm = Frame(-w, [("y", ang[0]), ("z", ang[1]), ("x", ang[2])])
        pa, ne, po = C([2.03, 0, 0]), C([4.84, -0.46, 0]), C([6.91, -0.96, 0])
        hk_a, hk_b = C([7.34, -0.96, 0]), C([8.64, -0.456, 0])
        ra_, rn_, rp_ = C([2.29, 2.28, 1.25]), C([1.3, 1.6, 0.85]), C([1.75, 0.72, 0.45])

        def hand(bs):
            v = hm.p(bs)
            palm = L.ellipsoid(v - pa, ra_)
            neck = L.ellipsoid(v - ne, rn_)
            pollex = L.ellipsoid(v - po, rp_)
            hook = L.capsule(v, hk_a, hk_b, 0.26)
            return smin(smin(palm, neck, 0.5), smin(pollex, hook, 0.25), 0.4)
        # smin 0.5 / 0.4 and ellipsoid [1.75,.72,.45]; margin 1.5 keeps exact agreement below d = 0.2
        hand_n = Node.leaf([hm.bound((2.03, 0, 0), 2.29), hm.bound((4.84, -0.46, 0), 1.6), hm.bound((6.91, -0.96, 0), 1.75),
                            hm.bound((7.99, -0.71, 0), 0.7 + 0.26)], hand, margin=1.5, pad=0.15)
        dp = [_dactyl_pt(g, s_) for s_ in (0.0, 0.34, 0.68, 1.0)]
        d0, d1, d2, d3 = (C(x) for x in dp)

        def dactyl(bs):
            v = hm.p(bs)
            return np.minimum(smin(L.capsule(v, d0, d1, 0.74), L.capsule(v, d1, d2, 0.52), 0.15), L.capsule(v, d2, d3, 0.3))
        dac_n = Node.leaf([hm.bound((dp[0] + dp[1]) / 2, np.linalg.norm(dp[1] - dp[0]) / 2 + 0.74),
                           hm.bound((dp[1] + dp[2]) / 2, np.linalg.norm(dp[2] - dp[1]) / 2 + 0.52),
                           hm.bound((dp[2] + dp[3]) / 2, np.linalg.norm(dp[3] - dp[2]) / 2 + 0.3)], dactyl, margin=0.6, pad=0.1)
        self.arm, self.hand, self.dactyl = arm, hand_n, dac_n
        claw = Node.of([arm, hand_n, dac_n], fn=lambda bs: np.minimum(smin(arm(bs), hand_n(bs), 0.3), dac_n(bs)))

        # ---- the cutter ----
        wc = V(5.75 + 0.4 * small, 0.4 + 1.8 * small, -2.705 - 0.5 * small)
        self.wc = wc
        csh = V(3.9, -0.1, -2.255)
        cel = _ik(csh, wc, 2.219, 2.130, V(0, 0.5, -1.0))
        along = _n(_n(wc - cel) + V(0, 0, 0.55))
        across = _n(np.cross(along, V(0, 1, 0)))
        base = wc + along * 1.914
        gp = 0.3 + 0.25 * click
        fd = _n(along * math.cos(gp) - across * math.sin(gp) - V(0, 0.15, 0))
        ff = _n(along * math.cos(0.35 * gp) + across * math.sin(0.35 * gp) - V(0, 0.15, 0))
        hd_, hf_ = base - across * 0.108, base + across * 0.108

        def curl(h, d, a):
            return h + (d * (math.sin(a) / 0.8) - V(0, (1 - math.cos(a)) / 0.8, 0)) * 2.066
        dm, dt, fm, ft = curl(hd_, fd, 0.4), curl(hd_, fd, 0.8), curl(hf_, ff, 0.4), curl(hf_, ff, 0.8)
        palm_e = wc + along * 2.175
        palm_s = wc + along * 1.09
        K = {k_: C(v_) for k_, v_ in dict(sh=csh, el=cel, wc=wc, pe=palm_e, ps=palm_s, hd=hd_, dm=dm, dt=dt, hf=hf_, fm=fm, ft=ft).items()}

        def cutter(bs):
            arm_ = smin(L.capsule(bs, K["sh"], K["el"], 0.19), L.capsule(bs, K["el"], K["wc"], 0.165), 0.08)
            palm = smin(L.capsule(bs, K["wc"], K["pe"], 0.26), L.sphere(bs - K["ps"], 0.37), 0.2)
            fingers = np.minimum(np.minimum(L.capsule(bs, K["hd"], K["dm"], 0.19), L.capsule(bs, K["dm"], K["dt"], 0.09)),
                                 np.minimum(L.capsule(bs, K["hf"], K["fm"], 0.19), L.capsule(bs, K["fm"], K["ft"], 0.09)))
            return np.minimum(smin(arm_, palm, 0.1), smin(palm, fingers, 0.08))
        cap_items = [((a + b) / 2, np.linalg.norm(b - a) / 2 + r) for a, b, r in
                     ((csh, cel, 0.19), (cel, wc, 0.165), (wc, palm_e, 0.26), (hd_, dm, 0.19), (dm, dt, 0.09), (hf_, fm, 0.19), (fm, ft, 0.09))]
        cut_n = Node.leaf(cap_items + [(palm_s, 0.37)], cutter, margin=0.7, pad=0.1)
        self.cutter = cut_n

        # ---- the head (face/brow.ts) ----
        hd = _FR_HEAD
        down = 2.15 + 0.4 * jaw
        self.down = down
        tall = 0.05 + 0.62 * jaw
        my = -0.95 - tall
        cav_c = C([_shell_out(0.0, my, down) + 0.05, my, 0.0])
        cav_r = C([0.17 + 0.5 * jaw, tall + 0.05, 0.5 + 0.85 * jaw])
        r_dome, r_dome2 = C([1.5, 2.0, 2.788]), C([1.5, down, 2.788])
        bx_c, bx_h = C([0.0, -0.05, 0.0]), C([1.2, 1.65, 2.23])
        mz_c, mz_r = C([1.29, -0.55, 0.0]), C([0.62, 0.62, 1.3])
        ch_r = C([0.5, 0.62, 0.8])
        chk1, chk2 = C([1.03, -0.525, 1.75]), C([1.03, -0.525, -1.75])
        shf = [C([0.76, 1.45, -1.9]), C([1.03, 1.45, 0.0]), C([0.76, 1.45, 1.9])]
        eR, eL = C(BrEyeR), C(BrEyeL)

        def head(bs):
            v = hd.p(bs)
            vy = v[:, 1]
            dome = np.minimum(np.maximum(L.ellipsoid(v, r_dome), -vy), np.maximum(L.ellipsoid(v, r_dome2), vy))
            boxy = smin(dome, L.round_box(v - bx_c, bx_h, 0.55), 0.2)
            muzzle = L.ellipsoid(v - mz_c, mz_r)
            cheeks = np.minimum(L.ellipsoid(v - chk1, ch_r), L.ellipsoid(v - chk2, ch_r))
            shelf = np.minimum(L.capsule(v, shf[0], shf[1], 0.45), L.capsule(v, shf[1], shf[2], 0.45))
            hd_ = smin(boxy, np.minimum(np.minimum(muzzle, cheeks), shelf), 0.25)
            sockets = np.minimum(L.sphere(v - eR, 1.0), L.sphere(v - eL, 0.85))
            cavity = L.ellipsoid(v - cav_c, cav_r)
            return ssub(ssub(hd_, sockets, 0.12), cavity, 0.1)
        head_items = [hd.bound((0, 0, 0), 2.788), hd.bound((0, -0.05, 0), 3.02), hd.bound((1.29, -0.55, 0), 1.3),
                      hd.bound((1.03, -0.525, 1.75), 0.8), hd.bound((1.03, -0.525, -1.75), 0.8),
                      hd.bound((0.9, 1.45, -0.95), 1.0 + 0.45 + 0.5), hd.bound((0.9, 1.45, 0.95), 1.0 + 0.45 + 0.5)]
        # dome ellipsoid [1.5,2,2.788] estimates 0.54 of the truth, smin(carapace, face, .35): margin (0.2 + 1.25*.35)/.54
        head_n = Node.leaf(head_items, head, margin=1.2, pad=0.1)

        eyes_n = Node.leaf([hd.bound(BrEyeR, 0.85), hd.bound(BrEyeL, 0.72)],
                           lambda bs: np.minimum(L.sphere(hd.p(bs) - eR, 0.85), L.sphere(hd.p(bs) - eL, 0.72)), margin=0.7)
        mur = _lid_normal(max(min((1.0 - cock * 0.15) * 1.5708, 3.14), 0.25), slant * 0.6, 1.0)
        mul = _lid_normal(max(min((1.0 + cock * 0.08) * 1.5708, 3.14), 0.25), -slant * 0.6, 1.0)
        mlr = _lid_normal(0.3927, slant * 0.6, -1.0)
        mll = _lid_normal(0.3927, -slant * 0.6, -1.0)
        self.lid_n = (mur, mul, mlr, mll)

        def lids(bs):
            v = hd.p(bs)
            er, el_ = v - eR, v - eL
            lr_, ll_ = L.length(er), L.length(el_)
            ur = smax(np.abs(lr_ - 0.952) - 0.045, -L.dot(er, C(mur)), 0.03)
            ul = smax(np.abs(ll_ - 0.806) - 0.04, -L.dot(el_, C(mul)), 0.03)
            lr = smax(np.abs(lr_ - 0.91) - 0.04, -L.dot(er, C(mlr)), 0.03)
            ll = smax(np.abs(ll_ - 0.77) - 0.035, -L.dot(el_, C(mll)), 0.03)
            return np.minimum(np.minimum(ur, ul), np.minimum(lr, ll))
        lids_n = Node.leaf([hd.bound(BrEyeR, 1.0), hd.bound(BrEyeL, 0.85)], lids, margin=0.7)

        def brow_caps(c, rb, side, cb):
            ps = [_brow_pt(c, rb, ph * side, _brow_th(brow, slant, cock, cb, u)) for ph, u in
                  ((-0.9, 0.0), (-0.2667, 0.3333), (0.3667, 0.6667), (1.0, 1.0))]
            return ps
        bw = [brow_caps(BrEyeR, 1.1828, 1.0, 0.3), brow_caps(BrEyeL, 1.0372, -1.0, -0.12)]
        bwC = [[C(p) for p in ps] for ps in bw]

        def brows(bs):
            v = hd.p(bs)
            out = []
            for a in bwC:
                out.append(smin(smin(L.capsule(v, a[0], a[1], 0.34), L.capsule(v, a[1], a[2], 0.29), 0.06),
                                L.capsule(v, a[2], a[3], 0.24), 0.06))
            return np.minimum(out[0], out[1])
        b_items = []
        for ps in bw:
            for a, b, r in ((ps[0], ps[1], 0.34), (ps[1], ps[2], 0.29), (ps[2], ps[3], 0.24)):
                b_items.append(hd.bound((a + b) / 2, np.linalg.norm(b - a) / 2 + r))
        brows_n = Node.leaf(b_items, brows, margin=0.7, pad=0.1)
        self.head, self.eyes, self.lids, self.brows = head_n, eyes_n, lids_n, brows_n

        # mandibles
        hx, tx = 0.34 + 0.8 * jaw, 0.3 + 0.75 * jaw
        hz = _shell_out(hx, -0.85, down) + 0.1
        tz = _shell_out(tx, -1.9, down) + 0.2 + 0.75 * jaw
        bow = V(0.12 * jaw + 0.06, 0.0, 0.0)
        r0, r2 = V(hz, -0.85, hx), V(tz, -1.9, tx)
        r1 = r0 + (r2 - r0) * 0.5 + bow
        l0, l2 = V(hz, -0.85, -hx), V(tz, -1.9, -tx)
        l1 = l0 + (l2 - l0) * 0.5 + bow
        tipr = 0.3 + (0.17 - 0.3) * jaw
        mc = [C(x) for x in (r0, r1, r2, l0, l1, l2)]

        def mandibles(bs):
            v = hd.p(bs)
            return np.minimum(smin(L.capsule(v, mc[0], mc[1], 0.34), L.capsule(v, mc[1], mc[2], tipr), 0.08),
                              smin(L.capsule(v, mc[3], mc[4], 0.34), L.capsule(v, mc[4], mc[5], tipr), 0.08))
        mand_n = Node.leaf([hd.bound((a + b) / 2, np.linalg.norm(b - a) / 2 + r) for a, b, r in
                            ((r0, r1, 0.34), (r1, r2, tipr), (l0, l1, 0.34), (l1, l2, tipr))], mandibles, margin=0.5, pad=0.1)
        # moustache
        lr_ = 0.05 + 0.12 * cock
        ll_ = 0.05 - 0.12 * cock
        mr = [V(1.94, -0.67, 0.2), V(1.86, -0.86 + 0.2 * lr_, 0.75), V(1.70, -0.9 + 0.5 * lr_, 1.3), V(1.62, -0.48 + 0.8 * lr_, 1.62)]
        ml = [V(1.94, -0.67, -0.2), V(1.86, -0.86 + 0.2 * ll_, -0.75), V(1.70, -0.9 + 0.5 * ll_, -1.3), V(1.62, -0.48 + 0.8 * ll_, -1.62)]
        mrC, mlC = [C(x) for x in mr], [C(x) for x in ml]
        mous_r = (0.22, 0.17, 0.11)

        def moust(bs):
            v = hd.p(bs)
            rr = np.minimum(np.minimum(L.capsule(v, mrC[0], mrC[1], 0.22), L.capsule(v, mrC[1], mrC[2], 0.17)), L.capsule(v, mrC[2], mrC[3], 0.11))
            lt = np.minimum(np.minimum(L.capsule(v, mlC[0], mlC[1], 0.22), L.capsule(v, mlC[1], mlC[2], 0.17)), L.capsule(v, mlC[2], mlC[3], 0.11))
            return np.minimum(rr, lt)
        mous_n = Node.leaf([hd.bound((pts[j] + pts[j + 1]) / 2, np.linalg.norm(pts[j + 1] - pts[j]) / 2 + mous_r[j])
                            for pts in (mr, ml) for j in range(3)], moust)
        self.mand, self.mous = mand_n, mous_n

        # antennae (b-space whips): roots on the crown
        ants = []
        for (z, s_, long, lag, seed) in ((0.55, 1.0, 5.4, 0.55, 71.0), (-0.55, -1.0, 4.7, 0.7, 81.0)):
            root = hd.out(V(0.7984, 1.85, z))
            pts = [_antenna_pt(root, s_, long, lag, seed, t, m) for m in (0.0, 0.25, 0.5, 0.75, 1.0)]
            cs = CapSet(pts[:4], pts[1:], [0.2, 0.155, 0.11, 0.07])
            ants.append(tree(cs, 3.0, 9.0))
        self.ant_nodes = ants
        self.antennae = Node.of(ants)

        # gulls
        gulls = []
        top = BrTowerFoot + BrTowerDir * 5.046
        for i in (0.0, 1.0):
            turn = t * (-0.33 if i > 0.5 else 0.42) + 1.3 * i
            rho = (2.2 + 0.55 * i) * 0.62
            c = top + V(math.cos(turn) * rho, (0.9 + 0.45 * i) * 0.62 + math.sin(0.7 * t + i) * 0.217, math.sin(turn) * rho)
            rad = V(math.cos(turn), 0.0, math.sin(turn))
            flap = math.sin(t * (6.5 + 0.7 * i) + 2.1 * i)
            tip_up = V(0.0, 0.1116 + flap * 0.1612, 0.0)
            w_ = [c - rad * 0.341 + tip_up, c - rad * 0.124, c, c + rad * 0.124, c + rad * 0.341 + tip_up]
            gulls.append(tree(CapSet(w_[:4], w_[1:], [0.03, 0.05, 0.05, 0.03]), 3.0, 9.0))
        self.gull_nodes = gulls
        self.gulls = Node.of(gulls)

        # ---- regions ----
        carapace = _carapace
        face_min = lambda bs: np.minimum(np.minimum(head_n(bs), eyes_n(bs)), np.minimum(lids_n(bs), brows_n(bs)))  # noqa: E731
        head_region = Node.of([head_n, eyes_n, lids_n, brows_n, mand_n, mous_n],
                              fn=lambda bs: np.minimum(smin(carapace(bs), face_min(bs), 0.35), np.minimum(mand_n(bs), mous_n(bs))))
        light = Node.of([S["tower"], S["gallery"], S["lantern"], S["shutters"]] + gulls)
        self.b_regions = [head_region, self.antennae, claw, cut_n, S["island"], S["shore"], light, S["grown"]]
        self.claw = claw


@functools.lru_cache(maxsize=6)
def _rig_cached(key):
    return Rig(key[-1], dict(zip(POSE_KEYS, key[:-1])))


def _rig(t, pose):
    return _rig_cached(tuple(float(pose[k]) for k in POSE_KEYS) + (float(t),))


# ---------------------------------------------------------------------------------------------------------------
# sdf
# ---------------------------------------------------------------------------------------------------------------
def sdf(P, t, pose):
    rig = _rig(t, pose)
    P = np.ascontiguousarray(P, dtype=F)
    b = rig.body.p(P)
    d = _carapace(b)
    for r in rig.b_regions:
        d = np.minimum(d, r(b))
    for n in rig.leg_nodes:
        d = np.minimum(d, n(P))
    return d.astype(F, copy=False)


# ---------------------------------------------------------------------------------------------------------------
# paint
# ---------------------------------------------------------------------------------------------------------------
def _barnacle_crust(q, pitch, cover):
    """Approximation of chitin_warp.loft barnacle_crust: crater ring on a regular lattice (facet_site -> cell centre) with
    a sine-product patch mask (noise2 -> sines). Same value range and feature size, different layout."""
    s = q / max(pitch, 0.005)
    d = np.sqrt(np.sum((s - (np.floor(s) + 0.5)) ** 2, axis=-1))
    crater = (1.0 - L.smoothstep(0.24, 0.36, d)) * L.smoothstep(0.06, 0.16, d)
    patch = L.smoothstep(1.0 - cover, 1.0 - cover + 0.25, 0.5 + 0.5 * np.sin(q[:, 0] * 8.84 + 0.5) * np.sin(q[:, 2] * 6.76 + 1.9))
    return crater * patch


def _dome_warp(q, axes):
    ax, ay, az = (max(float(a), 0.01) for a in axes)
    nx, ny, nz = q[:, 0] / ax, q[:, 1] / ay, q[:, 2] / az
    r = np.sqrt(nx * nx + ny * ny + nz * nz + 0.0001)
    flank = 1.0 + 0.34 * L.smoothstep(0.65, -0.35, ny / r)
    return (nx / np.maximum(0.35, r)) * flank * ax, (nz / np.maximum(0.35, r)) * flank * az


class Ctx:
    """The points of one paint group: body-frame position bl, body-frame normal nb, crab-local normal n, leg parameter."""

    def __init__(self, rig, bl, nb, n, leg_m, grp):
        self.rig, self.bl, self.nb, self.n, self.leg_m, self.grp = rig, bl, nb, n, leg_m, grp
        self.u = _island_u(bl)


def _hv(c):
    return _FR_HEAD.p(c.bl)


def _p_carapace(c):
    cq = c.bl - C([1.7, 0.05, 0.0])
    wx, wz = _dome_warp(cq, (3.3, 1.25, 4.1))
    sv = clampf(cq[:, 1] / 1.25, -1.0, 1.0)
    back = mixc(BrBrick, BrBrickDark, br_mottle((wx + 1.6) / 6.6 * 0.9, wz / 4.1 * 0.5 + 0.5))
    rim = 1.0 - cut(np.abs(sv + 0.15), 0.035)
    return dict(alb=mixc(mixc(BrCream, back, cut(sv, -0.2)), BrBlack, rim), rough=0.34, chit=1.0, coatw=0.75)


def _p_legs(c):
    up = clampf(c.n @ C(c.rig.by), -1.0, 1.0)
    m = c.leg_m
    top = mixc(BrBrick, BrBrickDark, br_mottle(m * 0.7 * 9.4 / 6.0, up * 0.5 + 0.5))
    shell = mixc(BrCream, top, cut(up, -0.2))
    near = np.minimum(np.abs(m - 0.4255), np.abs(m - 0.8298))
    band = 1.0 - cut(near, 0.028)
    ring = 1.0 - cut(near, 0.012)
    tipc = cut(m, 0.84)
    alb = mixc(mixc(mixc(shell, BrCream, np.maximum(band, tipc)), BrBlack, ring), BrBlack, cut(m, 0.98))
    return dict(alb=alb, rough=0.36, chit=1.0, coatw=0.7)


def _p_arm(c):
    up = c.nb[:, 1]
    d = L.length(c.bl - C(c.rig.el))
    ring = 1.0 - cut(d, 0.85)
    return dict(alb=mixc(mixc(BrCream, BrBrick, cut(up, -0.3)), BrBlack, ring * (1.0 - cut(d, 0.95))), rough=0.34, chit=1.0, coatw=0.7)


def _p_hand(c):
    rig = c.rig
    hl = rig.hm.p(c.bl)
    root, tip = np.zeros(3, f64), V(8.64, -0.456, 0.0)
    span = tip - root
    ln = max(float(np.linalg.norm(span)), 0.01)
    fwd = C(span / ln)
    tt = clampf(L.dot(hl, fwd) / ln, 0.0, 1.0)  # claw_arc_warp(hl, 0, tip, arch 0): x = t
    vv = np.arctan2(hl[:, 2], hl[:, 1]) / 6.2831853
    m = tt
    ragged = 0.6 + np.sin(vv * 18.85) * 0.03
    lines = (1.0 - cut(np.cos((vv * 6.0 + m * 1.5) * 3.14159), -0.93)) * (1.0 - cut(m, 0.5))
    hand = mixc(mixc(BrBrick, BrCream, cut(m, ragged)), BrBlack, lines)
    hand2 = mixc(mixc(hand, BrBlack, cut(m, 0.96)), BrBlack, 1.0 - cut(m, 0.025))
    ds = clampf(L.length(hl - C(_dactyl_pt(rig.g, 0.0))) / 4.4, 0.0, 1.0)
    dac = mixc(mixc(BrBrick, BrCream, cut(ds, 0.2)), BrBlack, cut(ds, 0.93))
    return dict(alb=np.where((c.grp == 4.0)[:, None], dac, hand2), rough=0.3, chit=1.0, coatw=0.8)


def _p_cutter(c):
    rig = c.rig
    along = C(_n(rig.wc - V(5.75, 0.4, -2.705) + V(1.0, 0.25, 0.0)))
    m = clampf(L.dot(c.bl - C(rig.wc), along) / 3.6, 0.0, 1.0)
    up = c.nb[:, 1]
    palm = mixc(mixc(BrBrick, BrCream, cut(-up, 0.3)), BrBlack, 1.0 - cut(m + 0.5, 0.54))
    return dict(alb=mixc(mixc(palm, BrCream, cut(m, 0.75)), BrBlack, cut(m, 0.93)), rough=0.36, chit=1.0, coatw=0.7)


def _p_head(c):
    jaw = c.rig.jaw
    hv = _hv(c)
    fx, fy = -hv[:, 2], hv[:, 1]
    front = L.smoothstep(0.05, 0.45, hv[:, 0] / 1.5)
    ax = np.abs(fx)
    blots = br_mottle(fx * 0.23 + 0.37, fy * 0.11 + 0.21) * np.maximum(L.smoothstep(0.75, 1.0, br_ell(fx, fy, 0.0, 0.0, 2.3, 2.0)), 1.0 - front)
    sock = np.maximum(1.0 - cut(br_ell(fx, fy, -1.2, 0.95, 1.037, 1.037), 1.0), 1.0 - cut(br_ell(fx, fy, 1.15, 0.82, 0.878, 0.878), 1.0))
    cheek_y = -0.6 + 0.3 * 0.25
    fold = (1.0 - cut(np.abs(br_ell(ax, fy, 1.75, cheek_y, 0.84, 0.66) - 1.0), 0.05)) * cut(fy, cheek_y + 0.1) * (1.0 - cut(ax, 2.45))
    nostril = 1.0 - cut(br_ell(ax, fy, 0.17, -0.55 + 0.005 + 0.5, 0.085, 0.05), 1.0)
    tall = 0.05 + 0.62 * jaw
    wide = 0.5 + 0.85 * jaw
    edge = br_ell(fx, fy, 0.0, -0.95 - tall, wide, tall) - 1.0
    in_mouth = 1.0 - cut(edge, 0.0)
    tongue = 1.0 - cut(br_ell(fx, fy, 0.0, -0.95 - 1.5 * tall, 0.62 * wide, 0.62 * tall), 1.0)
    col = mixc(mixc(BrBrick, BrBrickDark, blots), BrBrickDark, sock)
    col = mixc(col, BrBlack, np.maximum(fold, nostril) * front)
    col = mixc(col, mixc(BrMaw, BrTongue, tongue), in_mouth)
    alb = mixc(col, BrBlack, (1.0 - cut(np.abs(edge), 0.09)) * front)
    return dict(alb=alb, rough=mixs(0.36, 0.22, in_mouth), chit=1.0 - in_mouth, coatw=mixs(0.65, 0.9, in_mouth),
                ssc=BrTongue[None, :] * (0.5 * in_mouth)[:, None])


def _p_eyes(c):
    hv = _hv(c)
    er, el = hv - C(BrEyeR), hv - C(BrEyeL)
    dir_ = np.where((L.length(er) / 0.85 < L.length(el) / 0.72)[:, None], L.normalize(er), L.normalize(el))
    gaze = C(_n(BrEyeFront + V(0.0, -0.08, 0.06)))
    chord = L.length(dir_ - gaze)
    iris = 1.0 - cut(chord, 0.45)
    pupil = 1.0 - cut(chord, 0.3 * 0.8)
    backside = cut(-L.dot(dir_, C(BrEyeFront)), 0.2)
    return dict(alb=mixc(mixc(mixc(BrCream, BrMoss, iris), BrBlack, pupil), BrBrickDark, backside), rough=0.08, coatw=1.0, coatr=0.03,
                ssc=BrCream * 0.15)


def _p_lids(c):
    rig = c.rig
    hv = _hv(c)
    er, el = hv - C(BrEyeR), hv - C(BrEyeL)
    mu, ml, mlr, mll = (C(x) for x in rig.lid_n)
    e_r = np.minimum(np.abs(L.dot(er, mu)), np.abs(L.dot(er, mlr))) / 0.85
    e_l = np.minimum(np.abs(L.dot(el, ml)), np.abs(L.dot(el, mll))) / 0.72
    edge = np.where(L.length(er) < L.length(el) + 0.1, e_r, e_l)
    return dict(alb=mixc(BrCoral, BrBlack, 1.0 - cut(edge, 0.2)), rough=0.4, chit=1.0, coatw=0.5, ssc=BrCoral * 0.3)


def _p_brows(c):
    return dict(alb=BrBrickDark, rough=0.42, chit=1.0, coatw=0.55)


def _p_mand(c):
    m = clampf((-0.85 - _hv(c)[:, 1]) / 1.05, 0.0, 1.0)
    return dict(alb=mixc(BrCream, BrBlack, 1.0 - cut(m, 0.07)), rough=0.25, chit=1.0, coatw=0.6, ssc=BrCream * 0.2)


def _p_mous(c):
    return dict(alb=BrBlack, rough=0.55, shc=C([0.20, 0.18, 0.16]))


def _p_ant(c):
    m = clampf((c.bl[:, 1] - 2.0) / 4.4, 0.0, 1.0)
    return dict(alb=mixc(BrBrick, BrBrickDark, cut(np.sin(m * 38.0), 0.55)), rough=0.36, chit=1.0, coatw=0.6)


def _p_island(c):
    ux, uy, uz = c.u
    nby = c.nb[:, 1]
    yr = _rim_y(ux - 2.43)
    rho = np.sqrt(ux * ux + uz * uz)
    a = np.arctan2(uz, ux)
    capy = yr + 0.8 * (3.6 - yr)
    gg = np.where((uy > capy - 0.02) & (rho < 2.4), 0.42 * np.minimum(rho, 2.365) / 2.365,
                  0.42 + 0.58 * clampf((capy - uy) / (capy - yr), 0.0, 1.0))
    h = clampf((uy - yr) / (3.6 - yr), 0.0, 1.0)
    cap_edge = 0.42 + (np.sin(a * 2.0 + 0.7) + np.sin(a * 5.0 + 2.9) * 0.5) * 0.0333
    turf_edge = cap_edge + np.sin(a * 23.0 + 0.4) * 0.008
    ledge = np.maximum(np.maximum(cut(nby, 0.75) * (1.0 - cut(np.abs(br_turn(a, 2.4435)), 0.43)) * (1.0 - cut(np.abs(gg - 0.635), 0.06)), 0.0),
                       cut(nby, 0.75) * (1.0 - cut(np.abs(br_turn(a, 5.1661)), 0.34)) * (1.0 - cut(np.abs(gg - 0.69), 0.05)))
    is_turf = np.maximum(1.0 - cut(gg, turf_edge), ledge)
    tuft = (1.0 - cut(np.abs(fract(a * 9.0 + gg * 7.0) - 0.5), 0.02)) * cut(np.sin(gg * 61.0 + a * 13.0), 0.6)
    turf = mixc(BrMoss, BrMossDeep, np.maximum(tuft, 0.35 * L.smoothstep(0.3, 0.9, np.sin(ux * 3.1) * np.sin(uz * 2.7))))
    dash = cut(np.sin(a * 7.0 + h * 11.0) + np.sin(a * 17.0 + 1.3) * 0.6, -0.45)
    strata = (1.0 - cut(np.abs(fract(h * 6.5 + np.sin(a * 3.0) * 0.12) - 0.5), 0.045)) * cut(gg, cap_edge + 0.06) * dash
    stone = mixc(mixc(BrCream, BrStone, 0.35), BrBark, strata * 0.8)
    below = 1.0 - cut(uy, yr)
    belly = mixc(BrBlack, BrBrickDark, cut(yr - uy, 0.06))
    turf_line = (1.0 - cut(np.abs(gg - turf_edge), 0.006)) * (1.0 - is_turf * 0.0)
    above = mixc(mixc(stone, turf, is_turf), BrBlack, turf_line * 0.8)
    k = is_turf * (1.0 - below)
    return dict(alb=mixc(above, belly, below), rough=mixs(0.85, 0.9, is_turf), shc=BrMoss[None, :] * (0.5 * k)[:, None],
                ssc=BrMossDeep[None, :] * (0.35 * k)[:, None], coatw=0.35 * below, coatr=0.2)


_PL_ROOT = (0.5934, 2.7576, 4.7473, 1.6755, 3.7001, 5.7596)
_PL_SWEEP = (0.5236, 0.5934, 0.5236, 0.3142, 0.3491, 0.4189)
_PL_HALF = (0.6283, 0.6632, 0.5760, 0.2618, 0.2094, 0.2967)
_PL_TIP = (0.43, 0.42, 0.44, 0.56, 0.6, 0.54)


def _p_plates(c):
    ux, uy, uz = c.u
    yr = _rim_y(ux - 2.43)
    a = np.arctan2(uz, ux)
    capy = yr + 0.8 * (3.6 - yr)
    gg = 0.42 + 0.58 * clampf((capy - uy) / (capy - yr), 0.0, 1.0)
    xs = np.full(len(ux), 2.0, F)
    for k in range(6):
        s = np.maximum((1.0 - gg) / (1.0 - _PL_TIP[k]), 0.0)
        leaf = np.power(np.maximum(1.0 - np.minimum(s, 1.0), 0.00001), 0.45) * (1.0 + 0.6 * np.minimum(s, 1.0)) / 1.03
        x = br_turn(a, _PL_ROOT[k] - _PL_SWEEP[k] * s) / np.maximum(_PL_HALF[k] * leaf, 0.0001)
        xs = np.where(np.abs(x) < np.abs(xs), x, xs)
    rib = (1.0 - cut(np.abs(fract((xs + 1.0) * 3.5) - 0.5), 0.07)) * (1.0 - cut(np.abs(xs), 0.8))
    lip = cut(xs, 0.78) * (1.0 - cut(xs, 0.93))
    alb = mixc(mixc(mixc(BrBrick, BrBrickDark, rib), BrCream, lip), BrBlack, cut(np.abs(xs), 0.93))
    return dict(alb=alb, rough=0.32, chit=1.0, coatw=0.75)


def _p_rock(c):
    bl = c.bl
    wy = bl[:, 1] + 1.35
    strata = 1.0 - cut(np.abs(np.sin(bl[:, 1] * 9.0 + np.sin(bl[:, 0] * 5.0) * 1.2)), 0.2)
    wet = 1.0 - cut(wy, 0.3)
    crust = _barnacle_crust(bl, 0.16, 0.55) * cut(wy, 0.35)
    return dict(alb=mixc(mixc(mixc(BrStone, BrBark, strata), BrBark, wet), BrCream, crust * 0.8), rough=mixs(0.82, 0.35, wet),
                coatw=0.6 * wet, coatr=0.12)


def _p_sand(c):
    bl = c.bl
    dots = np.sin(bl[:, 0] * 41.0) * np.sin(bl[:, 2] * 37.0 + bl[:, 0] * 3.0)
    damp = 1.0 - cut(bl[:, 1] + 1.35, 0.06)
    return dict(alb=mixc(mixc(BrCream, BrStone, cut(dots, 0.93)), BrStone * 0.7, damp), rough=mixs(0.9, 0.45, damp), coatw=0.4 * damp)


def _p_trunk(c):
    return dict(alb=BrBark, rough=0.85)


def _p_crowns(c):
    bl = c.bl
    swirl = np.sin(bl[:, 0] * 2.5 + np.sin(bl[:, 1] * 3.0) * 1.5) + np.sin(bl[:, 2] * 2.5 + np.sin(bl[:, 0] * 2.2) * 1.5)
    ids = np.arange(len(_static()["crowns_lined"].r))
    lined = (_static()["crowns_lined"].eval(bl, ids) < 0.05).astype(F)
    return dict(alb=mixc(BrMossDeep, BrBlack, (1.0 - cut(np.abs(np.sin(swirl * 2.2)), 0.12)) * lined), rough=0.8,
                shc=BrMoss * 0.4, ssc=BrMoss * 0.45)


def _tv(c):
    return _FR_TOWER.p(c.bl)


def _p_tower(c):
    tv = _tv(c)
    m = clampf(tv[:, 1] / 3.6, 0.0, 1.0)
    v = np.arctan2(tv[:, 2], tv[:, 0]) / 6.2831853 + 0.5
    turn = v * 6.2831853
    tide = 0.3 + np.sin(turn * 3.0 + 1.0) * 0.045 + np.sin(turn * 7.0) * 0.028
    mort = br_mortar(m, v, 12.0, 8.0)
    brick = mixc(BrBrick, BrCream, mort * 0.8)
    band = cut(m, 0.84) * (1.0 - cut(m, 0.9))
    win = (1.0 - cut(np.abs(v - 0.3), 0.03)) * cut(np.abs(fract(m * 3.0) - 0.5), 0.36) * cut(m, 0.4) * (1.0 - cut(m, 0.84))
    clean = mixc(mixc(brick, BrCream, band), BrBlack, win)
    cell = np.sin(m * 52.0) * np.sin(turn * 7.0 + m * 9.0)
    crust = mixc(mixc(BrCream, BrStone, cut(cell, 0.3)), BrBark, cut(cell, 0.78))
    tongue = (0.05 + (1.0 + np.sin(turn * 5.0 + 2.0)) * 0.05) * cut(np.sin(turn * 9.0 + np.sin(turn * 2.0) * 1.3), 0.25)
    kelp = cut(m, tide - tongue) * (1.0 - cut(m, tide))
    line = 1.0 - cut(np.abs(m - tide), 0.006)
    alb = mixc(mixc(mixc(crust, BrKelp, kelp), clean, cut(m, tide)), BrBlack, line)
    return dict(alb=alb, rough=0.8)


def _p_lantern(c):
    tv = _tv(c)
    v = np.arctan2(tv[:, 2], tv[:, 0]) / 6.2831853
    mull = 1.0 - cut(np.abs(fract(v * 8.0) - 0.5), 0.09)
    is_glass = 1.0 - cut(tv[:, 1], 4.27)
    ribbed = (1.0 - cut(np.abs(fract(v * 8.0) - 0.5), 0.06)) * cut(tv[:, 1], 4.3)
    glass = mixc(BrCream, BrBlack, mull)
    roof = mixc(BrBlack, BrStone, np.maximum(ribbed * 0.8, cut(tv[:, 1], 4.83)))
    return dict(alb=mixc(roof, glass, is_glass), rough=mixs(0.35, 0.1, is_glass), coatw=0.6,
                em=C([1.0, 0.78, 0.42])[None, :] * (2.6 * is_glass * (1.0 - mull))[:, None])


def _p_gallery(c):
    tv = _tv(c)
    m = np.arctan2(tv[:, 2], tv[:, 0]) / 6.2831853
    return dict(alb=mixc(BrCream, BrBlack, cut(np.abs(fract(m * 18.0) - 0.5), 0.38)), rough=0.5)


def _p_shutters(c):
    tv = _tv(c)
    return dict(alb=mixc(BrBark, BrStone, (1.0 - cut(np.abs(fract(tv[:, 1] * 14.0) - 0.5), 0.2)) * 0.8), rough=0.7)


def _p_gulls(c):
    tv = c.bl - C(BrTowerFoot + BrTowerDir * 5.046)
    k = cut(np.sqrt(tv[:, 0] ** 2 + tv[:, 2] ** 2), 1.2) * 0.0 + cut(np.abs(fract(L.length(c.bl) * 3.7) - 0.5), 0.47)
    return dict(alb=mixc(BrCream, BrBlack, k), rough=0.6, shc=BrCream * 0.2)


def _p_barn(c):
    bl, nby = c.bl, c.nb[:, 1]
    ridge = (1.0 - cut(np.abs(np.sin((bl[:, 0] + bl[:, 2] + bl[:, 1] * 0.4) * 30.0)), 0.3)) * (1.0 - cut(nby, 0.55))
    return dict(alb=mixc(mixc(BrCream, BrStone, ridge), BrBark, cut(nby, 0.9)), rough=0.75)


def _p_muss(c):
    bl = c.bl
    return dict(alb=mixc(BrMussel, BrCream, (1.0 - cut(np.abs(np.sin((bl[:, 1] + bl[:, 0] * 0.5) * 21.0)), 0.16)) * 0.75),
                rough=0.25, coatw=0.85, coatr=0.06)


def _p_coral(c):
    bl = c.bl
    return dict(alb=mixc(BrCoral, BrCream, cut(np.sin(bl[:, 0] * 9.0) * np.sin(bl[:, 1] * 9.0 + 1.0) * np.sin(bl[:, 2] * 9.0 + 2.0), 0.33)),
                rough=0.6, ssc=BrCoralDeep * 0.4)


def _p_kelp(c):
    bl = c.bl
    return dict(alb=mixc(BrKelp, BrMossDeep, cut(np.cos(bl[:, 0] * 7.0 + bl[:, 2] * 5.0), 0.2)), rough=0.45, coatw=0.4, ssc=BrKelp * 0.4)


# group number -> paint handler (the Loft if-chain; 3 and 4 share the hand's handler)
_PAINT = {0: _p_carapace, 1: _p_legs, 2: _p_arm, 3: _p_hand, 4: _p_hand, 5: _p_cutter, 6: _p_head, 7: _p_eyes, 8: _p_lids,
          9: _p_brows, 10: _p_mand, 11: _p_mous, 12: _p_ant, 13: _p_island, 14: _p_plates, 15: _p_rock, 16: _p_sand,
          17: _p_trunk, 18: _p_crowns, 19: _p_tower, 20: _p_lantern, 21: _p_gallery, 22: _p_shutters, 23: _p_gulls,
          24: _p_barn, 25: _p_muss, 26: _p_coral, 27: _p_kelp}


def _seg_m(p, a, b):
    a, b = C(a), C(b)
    return clampf(L.dot(p - a, b - a) / np.maximum(L.dot(b - a, b - a), 1e-6), 0.0, 1.0)


def mat(P, Nrm, t, pose):
    rig = _rig(t, pose)
    S = rig.S
    P = np.ascontiguousarray(P, dtype=F)
    N = len(P)
    bl = rig.body.p(P)
    nb = rig.body.p(np.ascontiguousarray(Nrm, dtype=F) - rig.body.mv32)  # same rotations, no translation
    # ---- nearest group (strict `<`, in the Loft order) ----
    best = _carapace(bl)
    grp = np.zeros(N, F)

    def take(g, d):
        nonlocal best
        m = d < best
        best = np.where(m, d, best)
        grp[m] = g

    legs = np.full(N, 1e5, F)
    leg_m = np.zeros(N, F)
    for i, (root, knee, ank, foot) in enumerate(rig.leg_pts):
        dl = rig.leg_nodes[i](P)
        idx = np.flatnonzero(dl < legs)
        if idx.size:
            p = P[idx]
            m0, m1, m2 = _seg_m(p, root, knee), _seg_m(p, knee, ank), _seg_m(p, ank, foot)
            d0 = L.length((p - C(root)) - C(knee - root) * m0[:, None])
            d1 = L.length((p - C(knee)) - C(ank - knee) * m1[:, None])
            d2 = L.length((p - C(ank)) - C(foot - ank) * m2[:, None])
            mm = np.where(d0 < np.minimum(d1, d2), m0 * 0.4255, np.where(d1 < d2, 0.4255 + 0.4043 * m1, 0.8298 + 0.1702 * m2))
            leg_m[idx] = mm
        legs = np.minimum(legs, dl)
    take(1.0, legs)
    for g, node in ((2.0, rig.arm), (3.0, rig.hand), (4.0, rig.dactyl), (5.0, rig.cutter), (6.0, rig.head), (7.0, rig.eyes),
                    (8.0, rig.lids), (9.0, rig.brows), (10.0, rig.mand), (11.0, rig.mous), (12.0, rig.antennae),
                    (13.0, S["hull_all"]), (14.0, S["plates_all"]), (15.0, S["rock"]), (16.0, S["sand"]), (17.0, S["trunks"]),
                    (18.0, S["crowns"]), (19.0, S["tower"]), (20.0, S["lantern"]), (21.0, S["gallery"]), (22.0, S["shutters"]),
                    (23.0, rig.gulls), (24.0, S["barn"]), (25.0, S["muss"]), (26.0, S["coral"]), (27.0, S["kelp"])):
        take(g, node(bl))
    out = dict(alb=np.tile(BrCream, (N, 1)), rough=np.full(N, 0.5, F), chit=np.zeros(N, F), coatw=np.zeros(N, F),
               coatr=np.full(N, 0.1, F), shc=np.zeros((N, 3), F), ssc=np.zeros((N, 3), F), em=np.zeros((N, 3), F), grp=grp)
    for g, handler in _PAINT.items():
        idx = np.flatnonzero(grp == g)
        if idx.size == 0:
            continue
        ctx = Ctx(rig, bl[idx], nb[idx], np.ascontiguousarray(Nrm, dtype=F)[idx], leg_m[idx], grp[idx])
        for k, val in handler(ctx).items():
            out[k][idx] = val
    return out


# ---------------------------------------------------------------------------------------------------------------
# self-check
# ---------------------------------------------------------------------------------------------------------------
def _main():
    global _CULL
    xs, ys, zs = np.arange(-12.0, 12.01, 0.4), np.arange(-3.6, 9.01, 0.4), np.arange(-11.0, 11.01, 0.4)
    G = np.stack(np.meshgrid(xs, ys, zs, indexing="ij"), -1).reshape(-1, 3).astype(F)
    rest = {k: 0.0 for k in POSE_KEYS}
    slam = dict(rest, slam_phase=0.75, claw_lift=0.5)
    print(f"grid {len(G)} points")
    for name, pose, t in (("rest", rest, 0.0), ("slam", slam, 0.0), ("walk", dict(rest, pose_y=0.3, lean_z=0.4, roll=0.1, yaw=0.5, claw_out=0.7,
                                                                                  small_lift=0.6, click_phase=0.5, slam_phase=0.4), 1.7)):
        _CULL = True
        sdf(G[:1000], t, pose)  # build rig
        t0 = time.perf_counter()
        d = sdf(G, t, pose)
        dt = time.perf_counter() - t0
        _CULL = False
        t0 = time.perf_counter()
        d0 = sdf(G, t, pose)
        dt0 = time.perf_counter() - t0
        _CULL = True
        near = d0 < 0.2
        err = float(np.max(np.abs(d[near] - d0[near])))
        print(f"{name}: min {d.min():.3f} max {d.max():.3f} inside {np.mean(d < 0):.4f}  culled {dt / len(G) * 1e5 * 1000:.1f} ms/100k  "
              f"unculled {dt0 / len(G) * 1e5 * 1000:.1f} ms/100k  max|culled-exact| (exact<0.2, {int(near.sum())} pts) = {err:.2e}  "
              f"lower-bound violations {int(np.sum(d > d0 + 1e-4))}")
    # paint: surface points of the slam pose
    d = sdf(G, 0.0, slam)
    surf = G[np.abs(d) < 0.05][::7]
    eps = 0.01
    gx = np.stack([sdf(surf + eps * e, 0.0, slam) - sdf(surf - eps * e, 0.0, slam) for e in np.eye(3, dtype=F)], -1)
    nrm = (gx / np.maximum(np.linalg.norm(gx, axis=1, keepdims=True), 1e-9)).astype(F)
    t0 = time.perf_counter()
    m = mat(surf, nrm, 0.0, slam)
    dt = time.perf_counter() - t0
    cnt = np.bincount(m["grp"].astype(int), minlength=28)
    print(f"mat: {len(surf)} surface points in {dt * 1000:.0f} ms; groups hit: " + " ".join(f"{g}:{n}" for g, n in enumerate(cnt) if n))
    print("alb range", float(m["alb"].min()), float(m["alb"].max()), "nan:", bool(np.isnan(m["alb"]).any()))


if __name__ == "__main__":
    _main()
