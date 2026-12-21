"""NumPy float32 mirror of scenes/reefback_lineup/stilt.loft (stilt_sdf and the paint half of stilt_mat).

sdf(P, t, pose) -> (N,) distances; mat(P, Nrm, t, pose) -> paint dict. P is (N,3) float32 crab-local.
Points are processed as three contiguous (N,) arrays (SoA); every pose-only quantity (wrists, IK joints, gapes, eye and
lantern centres, thorn cones) is a (3,) constant computed once per pose (cached) with the loftnp helpers.

Culling: each group is wrapped in `_gated` with a conservative bound. Points whose bound distance is < thr get the exact
group evaluated (on the gathered subset); the others get the bound distance, a lower bound on the group's distance to
the true surface. Bounds are axis-aligned boxes (tighter than spheres for the long thin legs and arms; the same idea),
the 190 thorns + 6 spines sit in ~2-unit clusters, each with its own box. Deviations are listed in the report."""
import os
import sys
import types

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import loftnp as L  # noqa: E402

F = np.float32
POSE_KEYS = ("pose_y", "lean_z", "roll", "yaw", "claw_lift", "claw_out", "small_lift", "slam_phase", "click_phase")
_CULL = True  # self-check flips this to compare against the unculled field

StBlack = L.v(0.075, 0.07, 0.09)
StCream = L.v(0.93, 0.88, 0.75)
StBrickDark = L.v(0.42, 0.12, 0.09)
StStraw = L.v(0.86, 0.79, 0.58)
StStrawDark = L.v(0.52, 0.43, 0.27)
StThorn = L.v(0.34, 0.31, 0.20)
StThornDark = L.v(0.15, 0.13, 0.09)
StShrine = L.v(0.80, 0.16, 0.10)
StShrineDark = L.v(0.42, 0.07, 0.06)
StPaper = L.v(0.97, 0.86, 0.60)


# ---------------------------------------------------------------- fast SoA primitives (same formulas as loftnp)
def _sph(S, c, r):
    dx = S[0] - c[0]
    dy = S[1] - c[1]
    dz = S[2] - c[2]
    dx *= dx
    dy *= dy
    dz *= dz
    dx += dy
    dx += dz
    np.sqrt(dx, out=dx)
    dx -= r
    return dx


def _cap(S, a, b, r):
    a = np.asarray(a, np.float64)
    ba = np.asarray(b, np.float64) - a
    inv = 1.0 / max(float(np.dot(ba, ba)), 1e-12)
    px = S[0] - a[0]
    py = S[1] - a[1]
    pz = S[2] - a[2]
    h = px * ba[0]
    h += py * ba[1]
    h += pz * ba[2]
    h *= inv
    np.clip(h, 0.0, 1.0, out=h)
    px -= ba[0] * h
    py -= ba[1] * h
    pz -= ba[2] * h
    px *= px
    py *= py
    pz *= pz
    px += py
    px += pz
    np.sqrt(px, out=px)
    px -= r
    return px


def _rcone_prep(a, b, ra, rb):
    a = np.asarray(a, np.float64)
    ba = np.asarray(b, np.float64) - a
    ln = float(np.sqrt(np.dot(ba, ba)))
    delta = float(ra) - float(rb)
    assert ln > abs(delta), "degenerate round cone"
    span = max(ln, 1e-6)
    ax = ba / span
    s = delta / span
    c = np.sqrt((1 - s) * (1 + s))
    return (a[0], a[1], a[2], ax[0], ax[1], ax[2], ln, s, s / max(c, 1e-6), float(ra))


def _rcone_k(S, k):
    a0, a1, a2, x0, x1, x2, ln, s, kk, ra = k
    px = S[0] - a0
    py = S[1] - a1
    pz = S[2] - a2
    y = px * x0
    y += py * x1
    y += pz * x2
    rx = px - x0 * y
    ry = py - x1 * y
    rz = pz - x2 * y
    rx *= rx
    ry *= ry
    rz *= rz
    rx += ry
    rx += rz
    np.sqrt(rx, out=rx)
    rx *= kk
    y -= rx  # y - rho * s / c
    np.clip(y, 0.0, ln, out=y)  # station
    px -= x0 * y
    py -= x1 * y
    pz -= x2 * y
    px *= px
    py *= py
    pz *= pz
    px += py
    px += pz
    np.sqrt(px, out=px)
    y *= s
    px += y
    px -= ra
    return px


def _rcone(S, a, b, ra, rb):
    return _rcone_k(S, _rcone_prep(a, b, ra, rb))


def _cones_min(S, preps):
    d = _rcone_k(S, preps[0])
    for k in preps[1:]:
        np.minimum(d, _rcone_k(S, k), out=d)
    return d


def _rbox(S, c, half, r):
    h = [float(half[i]) - r for i in range(3)]
    dx = np.abs(S[0] - c[0])
    dx -= h[0]
    dy = np.abs(S[1] - c[1])
    dy -= h[1]
    dz = np.abs(S[2] - c[2])
    dz -= h[2]
    inner = np.minimum(np.maximum(np.maximum(dx, dy), dz), 0.0)
    np.maximum(dx, 0.0, out=dx)
    np.maximum(dy, 0.0, out=dy)
    np.maximum(dz, 0.0, out=dz)
    dx *= dx
    dy *= dy
    dz *= dz
    dx += dy
    dx += dz
    np.sqrt(dx, out=dx)
    dx += inner
    dx -= r
    return dx


def _ell(S, c, r):
    dx = (S[0] - c[0]) / float(r[0])
    dy = (S[1] - c[1]) / float(r[1])
    dz = (S[2] - c[2]) / float(r[2])
    dx *= dx
    dy *= dy
    dz *= dz
    dx += dy
    dx += dz
    np.sqrt(dx, out=dx)
    dx -= 1.0
    dx *= float(min(r))
    return dx


# ---------------------------------------------------------------- culling
def _bbox(pairs, margin=0.05):
    """Axis-aligned box over (point, radius-or-halfextents) pairs, plus margin."""
    pts = np.array([np.asarray(p, np.float64) for p, _ in pairs])
    rs = np.array([np.broadcast_to(np.asarray(r, np.float64), (3,)) for _, r in pairs])
    return (tuple((pts - rs).min(0) - margin), tuple((pts + rs).max(0) + margin))


def _lb(S, bx, sc=1.0):
    (l0, l1, l2), (h0, h1, h2) = bx
    dx = np.maximum(np.maximum(l0 - S[0], S[0] - h0), 0.0)
    dy = np.maximum(np.maximum(l1 - S[1], S[1] - h1), 0.0)
    dz = np.maximum(np.maximum(l2 - S[2], S[2] - h2), 0.0)
    dx *= dx
    dy *= dy
    dz *= dz
    dx += dy
    dx += dz
    np.sqrt(dx, out=dx)
    if sc != 1.0:
        dx *= sc
    return dx


def _gated(S, bx, fn, thr=0.3, sc=1.0):
    """fn(S) exactly where sc * dist-to-box < thr, else that bound (a lower bound on the group's distance)."""
    if not _CULL:
        return fn(S)
    lb = _lb(S, bx, sc)
    m = lb < thr
    n = int(np.count_nonzero(m))
    if n == 0:
        return lb
    if n == lb.size:
        return fn(S)
    idx = np.flatnonzero(m)
    lb[idx] = fn((S[0][idx], S[1][idx], S[2][idx]))
    return lb


# ---------------------------------------------------------------- constant geometry (pose independent)
def _unit(*xs):
    return L.normalize(L.v(*xs))


def _thorn_root(m, v):
    u = F(1.0) - F(2.0) * m
    x = F(2.4) * u
    ring = np.sqrt(max(F(1.0) - u * u, F(0.0))) * F(0.95)
    ang = F(6.2831853) * v
    return L.v(x * F(0.95), F(2.1) * ring * np.sin(ang), F(2.4) * ring * np.cos(ang))


def _thorn_dir(m, v):
    r = _thorn_root(m, v)
    return L.normalize(L.v(r[0] / F(5.76), r[1] / F(4.41), r[2] / F(5.76)) + L.v(-0.35, 0.15, 0.0))


def _build_clusters():
    cones = []
    for i in range(190):
        fi = F(i)
        m = F(0.03) + (F(0.84) - F(0.03)) * ((fi + F(0.5)) / F(190.0))
        v = L.fract(fi * F(0.6180339887))
        sc = (F(0.7) + (F(1.35) - F(0.7)) * L.fract(fi * F(0.7548776662))) * (F(1.0) - F(0.45) * L.smoothstep(0.62, 0.84, m))
        a = _thorn_root(m, v)
        tip = a + _thorn_dir(m, v) * (F(0.62) * sc)
        cones.append((a, tip, float(F(0.11) * sc), float(F(0.03) * sc)))
    spines = []
    for m, v in ((0.62, 0.2), (0.62, 0.3), (0.45, 0.12), (0.45, 0.38), (0.3, 0.06), (0.3, 0.44)):
        a = _thorn_root(F(m), F(v))
        spines.append((a, a + _thorn_dir(F(m), F(v)) * F(1.5), 0.12, 0.05))

    def cluster(cs, cell=2.0):
        cells = {}
        for c in cs:
            mid = (np.asarray(c[0], np.float64) + np.asarray(c[1], np.float64)) / 2
            cells.setdefault(tuple(np.floor(mid / cell).astype(int)), []).append(c)
        out = []
        for g in cells.values():
            box = _bbox([(p, r) for a, b, ra, rb in g for p, r in ((a, ra), (b, rb))], 0.0)
            out.append((box, [_rcone_prep(*c) for c in g]))
        return out

    return cluster(cones), cluster(spines)


_THORN_CL, _SPINE_CL = _build_clusters()
_SHELL_BOX = _bbox([((0, 0, 0), (2.4, 2.1, 2.4))] + [((0, 0, 0), 0)], 0.0)
_SHELL_BOX = (tuple(min(a, b) for a, b in zip(_SHELL_BOX[0], np.min([bx[0] for bx, _ in _THORN_CL + _SPINE_CL], 0))),
              tuple(max(a, b) for a, b in zip(_SHELL_BOX[1], np.max([bx[1] for bx, _ in _THORN_CL + _SPINE_CL], 0))))
_SHELL_BOX = (tuple(x - 0.05 for x in _SHELL_BOX[0]), tuple(x + 0.05 for x in _SHELL_BOX[1]))  # smin 0.06 dips <= 0.015


def _clusters(S, cl, thr):
    d = None
    for bx, preps in cl:
        r = _gated(S, bx, lambda T, p=preps: _cones_min(T, p), thr)
        d = r if d is None else np.minimum(d, r, out=d)
    return d


# ---------------------------------------------------------------- stilt.loft helpers on constants
def _foot(k):
    return [L.v(5.83, -1.0, 9.33), L.v(0.38, -1.0, 10.99), L.v(-5.16, -1.0, 9.71), L.v(-9.33, -1.0, 5.83)][k]


def _leg_root(k, s):
    f = _foot(k)
    a = _unit(f[0], 0.0, f[2])
    return L.v(a[0] * F(1.92), -0.4, a[2] * F(1.92) * s)


def _leg_ankle(k, s):
    f = _foot(k)
    outw = _unit(f[0], 0.0, f[2] * s)
    d = L.normalize(L.v(0.0, -1.0, 0.0) + outw * F(0.25))
    return L.v(f[0], f[1], f[2] * s) - d * F(4.5)


def _stalk_pt(sock, side, long_, s):
    d0 = _unit(0.6, 0.62, F(0.5) * side)
    dn = L.v(0.0, -1.0, 0.0)
    n0 = L.normalize(dn - d0 * L.dot(dn, d0))
    s = F(s)
    return sock + (d0 * (np.sin(F(2.0) * s) / F(2.0)) + n0 * ((F(1.0) - np.cos(F(2.0) * s)) / F(2.0))) * long_


def _front(y, z, out):
    y, z = F(y), F(z)
    return L.v(F(2.4) * np.sqrt(max(F(1.0) - (y / F(2.1)) * (y / F(2.1)) - (z / F(2.4)) * (z / F(2.4)), F(0.0))) + F(out), y, z)


_STAFF_ARM = L.v(-1.45, 8.15, 1.55)
_LIDN = _unit(-0.35, 1.0, 0.0)
_LIDN_F = tuple(float(x) for x in _LIDN)


def _slam_p(s):
    return L.smoothstep(0.0, 0.4, s) * (F(1.0) - L.smoothstep(0.88, 1.0, s))


def _slam_q(s):
    return L.smoothstep(0.45, 0.75, s)


def _wrist(side, lift, out_, sp, sq):
    rest = L.v(F(4.6) + F(0.8) * lift, F(-3.6) + F(2.6) * lift, side * (F(2.9) + F(0.3) * lift + F(1.2) * out_))
    cocked = L.v(2.6, 1.6, side * F(3.3))
    landed = L.v(6.4, -6.2, side * F(3.0))
    return L.mix(L.mix(rest, cocked, sp), landed, sp * sq)


def _along(side, w, el, sp, sq):
    rest = L.normalize(L.normalize(w - el) + L.v(0.0, 0.0, F(-0.55) * side))
    back = _unit(0.25, 1.0, F(0.15) * side)
    hit = _unit(0.7, -0.75, 0.0)
    return L.normalize(L.mix(L.mix(rest, back, sp), hit, sp * sq))


def _shoulder(side):
    return L.v(1.3, -0.1, F(1.32) * side)


def _bend(side):
    return L.v(0.0, 0.5, side)


# ---------------------------------------------------------------- per-pose constants and group closures
_CACHE = [None, None]


def _consts(t, pose):
    key = (float(t),) + tuple(float(pose[k]) for k in POSE_KEYS)
    if _CACHE[0] == key:
        return _CACHE[1]
    pose_y, lean_z, roll, yaw, claw_lift, claw_out, small_lift, slam, click = (F(pose[k]) for k in POSE_KEYS)
    t = F(t)
    sway = lean_z
    org = L.v(0.0, F(6.8) + pose_y, lean_z)
    C = types.SimpleNamespace(org=org, yaw=yaw, roll=roll)

    cy, sy = float(np.cos(yaw)), float(np.sin(yaw))
    cx, sx = float(np.cos(roll)), float(np.sin(roll))

    def to_body(q):
        x = q[0] - float(org[0])
        y = q[1] - float(org[1])
        z = q[2] - float(org[2])
        bx = cy * x + sy * z
        bz = cy * z - sy * x
        return (bx, cx * y + sx * bz, cx * bz - sx * y)

    C.to_body = to_body

    def from_body(v):
        return L.rot_y(L.rot_x(v, -roll), -yaw)

    def out(v):
        return from_body(v) + org

    sp = _slam_p(np.clip(slam, F(0), F(1)))
    sq = _slam_q(np.clip(slam, F(0), F(1)))
    clk = np.clip(click, F(0), F(1))
    cl_lift = np.clip(claw_lift, F(0), F(1))
    cl_out = np.clip(claw_out, F(0), F(1))
    sm_lift = np.clip(small_lift, F(0), F(1))

    # ---- legs (crab space)
    by = out(L.v(0.0, 1.0, 0.0)) - out(L.v(0.0, 0.0, 0.0))
    legs = []
    for i in range(8):
        s = F(1.0) if i >= 4 else F(-1.0)
        k = i % 4
        root = out(L.v(0.0, 0.0, 0.0) + _leg_root(k, s))
        fl = _foot(k)
        foot = L.v(fl[0], fl[1], s * fl[2])
        ank = _leg_ankle(k, s)
        knee = L.ik(root, ank, 5.5, 6.95, by)
        box = _bbox([(root, 0.2), (knee, 0.33), (ank, 0.27), (foot, 0.11)], 0.05)

        def legfn(S, root=root, knee=knee, ank=ank, foot=foot):
            joints = np.minimum(_sph(S, knee, 0.33), _sph(S, ank, 0.27))
            bones = np.minimum(np.minimum(_cap(S, root, knee, 0.2), _cap(S, knee, ank, 0.16)), _cap(S, ank, foot, 0.11))
            return L.smin(bones, joints, 0.12)

        legs.append(types.SimpleNamespace(root=root, knee=knee, ank=ank, foot=foot, box=box, fn=legfn))
    C.legs = legs

    # ---- tongs (body space, o = 0)
    wr = _wrist(F(1.0), cl_lift, cl_out, sp, sq)
    wl = _wrist(F(-1.0), sm_lift, F(0.0), F(0.0), F(0.0))
    elr = L.ik(_shoulder(F(1.0)), wr, 5.34, 5.12, _bend(F(1.0)))
    ell = L.ik(_shoulder(F(-1.0)), wl, 5.0, 4.8, _bend(F(-1.0)))
    ar = _along(F(1.0), wr, elr, sp, sq)
    al = _along(F(-1.0), wl, ell, F(0.0), F(0.0))
    gr = L.mix(F(0.35) + F(0.25) * cl_lift + F(0.4) * sp * (F(1.0) - sq), F(0.03), clk)
    gl = L.mix(F(0.3), F(0.03), clk)
    C.wr, C.wl, C.ar, C.al = wr, wl, ar, al

    def tong(side, w, el, a, size, gape):
        sh = _shoulder(F(side))
        sz = F(size)
        r = lambda x: float(F(x) * sz)
        pl = F(3.0) * sz
        p1 = w + a * (F(0.55) * pl)
        p2 = w + a * pl
        fl = F(0.55) * pl
        op = _unit(-a[1], a[0], 0.0001)
        pe = p2
        fm = pe + a * (F(0.55) * fl) - op * (F(0.02) * fl)
        ft = fm + L.normalize(a + op * F(0.3)) * (F(0.45) * fl)
        hinge = pe + op * (F(0.12) * sz)
        dd = a * np.cos(gape) + op * np.sin(gape)
        dm = hinge + dd * (F(0.55) * fl)
        dt = dm + L.normalize(dd - op * F(0.6)) * (F(0.45) * fl)

        def arm(S):
            return L.smin(np.minimum(_cap(S, sh, el, r(0.15)), _cap(S, el, w, r(0.13))),
                          np.minimum(_sph(S, el, r(0.24)), _sph(S, w, r(0.2))), 0.08)

        def palm(S):
            return L.smin(_cap(S, w, p1, r(0.26)), _cap(S, p1, p2, r(0.2)), 0.1)

        def fing(S):
            fixed = np.minimum(_cap(S, pe, fm, r(0.13)), _cap(S, fm, ft, r(0.06)))
            dact = np.minimum(_cap(S, hinge, dm, r(0.13)), _cap(S, dm, dt, r(0.06)))
            return np.minimum(fixed, dact)

        box = _bbox([(sh, r(0.15)), (el, r(0.24)), (w, r(0.26)), (p1, r(0.26)), (p2, r(0.2)), (pe, r(0.13)), (fm, r(0.13)),
                     (ft, r(0.06)), (hinge, r(0.13)), (dm, r(0.13)), (dt, r(0.06))], 0.06)
        return types.SimpleNamespace(arm=arm, palm=palm, fing=fing, box=box,
                                     all=lambda S: np.minimum(np.minimum(arm(S), palm(S)), fing(S)))

    TR = tong(1.0, wr, elr, ar, 1.15, gr)
    TL = tong(-1.0, wl, ell, al, 1.0, gl)
    C.tongs = (TR, TL)

    # ---- face
    def eye_c(side):
        side = F(side)
        right = side > 0
        sock = L.v(2.02, 0.42, 0.7) if right else L.v(1.98, 0.357, -0.7)
        long_ = F(2.9) if right else F(3.35)
        r = F(0.62) if right else F(0.58)
        swing = np.sin(F(1.3) * t + side) * F(0.12) + sway * F(0.15)
        return _stalk_pt(sock, side, long_, 1.0) + L.v(F(0.06) * np.sin(F(0.9) * t + F(2.0) * side), F(-0.85) * r, swing)

    C.eye_c = eye_c
    ecR, ecL = eye_c(1.0), eye_c(-1.0)
    face_pairs = []
    stalk_caps = []
    for side in (1.0, -1.0):
        sd = F(side)
        right = side > 0
        sock = L.v(2.02, 0.42, 0.7) if right else L.v(1.98, 0.357, -0.7)
        long_ = F(2.9) if right else F(3.35)
        p = [_stalk_pt(sock, sd, long_, s) for s in (0.0, 0.33, 0.67, 1.0)]
        ec = ecR if right else ecL
        stalk_caps += [(p[0], p[1], 0.14), (p[1], p[2], 0.12), (p[2], p[3], 0.09), (p[3], ec, 0.06)]
        face_pairs += [(p[0], 0.14), (p[1], 0.14), (p[2], 0.12), (p[3], 0.09), (ec, 0.62)]

    def stalks(S):
        d = _cap(S, *stalk_caps[0])
        for c in stalk_caps[1:]:
            np.minimum(d, _cap(S, *c), out=d)
        return d

    def eyes(S):
        return np.minimum(_sph(S, ecR, 0.62), _sph(S, ecL, 0.58))

    def lids(S):
        res = None
        for ec, r in ((ecR, 0.67), (ecL, 0.626)):
            ex, ey, ez = S[0] - ec[0], S[1] - ec[1], S[2] - ec[2]
            ln = np.sqrt(ex * ex + ey * ey + ez * ez)
            dn = ex * _LIDN_F[0] + ey * _LIDN_F[1] + ez * _LIDN_F[2]
            lid = L.smax(np.abs(ln - r) - 0.045, -dn - 0.04, 0.03)
            res = lid if res is None else np.minimum(res, lid)
        return res

    fr = _front
    brow_caps = []
    for z in (1.0, -1.0):
        brow_caps += [(fr(0.92, 1.25 * z, 0.04), fr(1.08, 0.95 * z, 0.04), 0.11), (fr(1.08, 0.95 * z, 0.04), fr(1.12, 0.45 * z, 0.04), 0.1)]
    mc = fr(-0.5, 0.0, 0.02)
    mouth_caps = [(fr(-0.62, -0.55, 0.02), mc, 0.07), (mc, fr(-0.62, 0.55, 0.02), 0.07)]
    hr = L.v(2.28, 0.63, 0.16)
    hl = L.v(2.28, 0.63, -0.16)
    horn_k = [_rcone_prep(hr, hr + _unit(0.75, 0.62, 0.18) * F(1.9), 0.14, 0.04), _rcone_prep(hl, hl + _unit(0.75, 0.62, -0.18) * F(1.9), 0.14, 0.04)]
    horn_pts = [(hr, 0.14), (hr + _unit(0.75, 0.62, 0.18) * F(1.9), 0.04), (hl, 0.14), (hl + _unit(0.75, 0.62, -0.18) * F(1.9), 0.04)]

    def capmin(S, caps):
        d = _cap(S, *caps[0])
        for c in caps[1:]:
            np.minimum(d, _cap(S, *c), out=d)
        return d

    brows = lambda S: capmin(S, brow_caps)
    mouth = lambda S: capmin(S, mouth_caps)
    horns = lambda S: _cones_min(S, horn_k)
    face_pairs += [(ecL, 0.72), (ecR, 0.72)] + [(p, 0.12) for c in brow_caps + mouth_caps for p in c[:2]] + horn_pts
    face_box = _bbox(face_pairs, 0.05)

    def face(S):
        return np.minimum(np.minimum(np.minimum(stalks(S), eyes(S)), np.minimum(lids(S), brows(S))), np.minimum(mouth(S), horns(S)))

    # ---- shrine
    deck = lambda S: _rbox(S, (-0.45, 1.9, 0.0), (1.5, 0.12, 1.45), 0.05)
    post_caps = [((x, 1.8, z), (x, 4.65, z), 0.12) for x in (0.6, -1.5) for z in (1.05, -1.05)]

    def red(S):
        posts = capmin(S, post_caps)
        ties = np.minimum(_rbox(S, (-0.45, 4.15, 1.05), (1.35, 0.07, 0.07), 0.02), _rbox(S, (-0.45, 4.15, -1.05), (1.35, 0.07, 0.07), 0.02))
        ties2 = np.minimum(_rbox(S, (0.6, 4.15, 0.0), (0.07, 0.07, 1.35), 0.02), _rbox(S, (-1.5, 4.15, 0.0), (0.07, 0.07, 1.35), 0.02))
        return np.minimum(posts, np.minimum(ties, ties2))

    lint_caps = []
    for x in (0.6, -1.5):
        lint_caps += [((x, 4.97, -1.95), (x, 4.72, -1.0), 0.09), ((x, 4.72, -1.0), (x, 4.72, 1.0), 0.11), ((x, 4.72, 1.0), (x, 4.97, 1.95), 0.09)]
    lintels = lambda S: capmin(S, lint_caps)
    walls = lambda S: _rbox(S, (-0.45, 3.05, 0.0), (0.93, 1.0, 0.93), 0.02)

    def roof(S):
        vx = S[0] + 0.45
        m = np.clip((S[1] - 4.95) / 1.45, 0.0, 1.0)
        w = 1.95 * (1.0 - m) * (1.0 - 0.75 * m) + 0.04
        d = np.maximum(np.abs(vx) / 1.06, np.abs(S[2])) - w
        d = np.maximum(np.maximum(d, np.maximum(4.95 - S[1], S[1] - 6.4)), -0.5)
        return d * 0.298

    black_caps = [((-0.45, 6.25, 0.0), (-0.45, 7.15, 0.0), 0.05), ((-1.8, 1.9, 1.35), (-2.2, 8.2, 1.55), 0.06), ((-2.2, 8.2, 1.55), _STAFF_ARM, 0.05)]
    black = lambda S: np.minimum(capmin(S, black_caps), _sph(S, (-0.45, 7.15, 0.0), 0.17))

    def swing(k):
        k = F(k)
        return L.v(np.sin(F(1.1) * t + k) * F(0.08), 0.0, np.sin(F(1.1) * t + k + F(1.3)) * F(0.06) + sway * F(0.25))

    pc = _STAFF_ARM + L.v(0.0, -0.975, 0.0) + swing(0.0)
    C.paper_c = pc
    paper = lambda S: np.minimum(_ell(S, pc, (0.44, 0.52, 0.44)), _cap(S, _STAFF_ARM, pc, 0.02))
    rl = []
    for x, z, k in ((0.97, 1.48, 1.0), (0.97, -1.48, 2.0), (-1.87, 1.48, 3.0), (-1.87, -1.48, 4.0)):
        hook = L.v(x, 4.85, z)
        rl.append((hook, hook + L.v(0.0, -0.975, 0.0) + swing(k)))

    def redl(S):
        d = None
        for hook, c in rl:
            e = np.minimum(_ell(S, c, (0.26, 0.32, 0.26)), _cap(S, hook, c, 0.015))
            d = e if d is None else np.minimum(d, e)
        return d

    shrine_box = _bbox([((-0.45, 1.9, 0.0), (1.5, 0.12, 1.45)), ((-0.45, 3.05, 0.0), (0.93, 1.0, 0.93)),
                        ((0.6, 4.2, 1.05), (0.12, 2.5, 0.12)), ((0.6, 4.2, -1.05), (0.12, 2.5, 0.12)),
                        ((-1.5, 4.2, 1.05), (0.12, 2.5, 0.12)), ((-1.5, 4.2, -1.05), (0.12, 2.5, 0.12)),
                        ((-0.45, 4.15, 0.0), (1.37, 0.09, 1.37)), ((0.6, 4.84, 0.0), (0.11, 0.3, 1.95)),
                        ((-1.5, 4.84, 0.0), (0.11, 0.3, 1.95)), ((-0.45, 6.7, 0.0), (0.17, 0.5, 0.17)),
                        ((-2.0, 5.05, 1.45), (0.35, 3.2, 0.15))], 0.05)
    roof_box = _bbox([((-0.45, 5.675, 0.0), (2.12, 0.725, 2.0))], 0.02)
    lamp_box = _bbox([(pc, (0.44, 0.52, 0.44)), (_STAFF_ARM, 0.02)] + [(c, (0.26, 0.32, 0.26)) for _, c in rl] + [(h, 0.02) for h, _ in rl], 0.05)

    def shrine(S):
        return np.minimum(np.minimum(np.minimum(deck(S), red(S)), np.minimum(lintels(S), walls(S))), black(S))

    thorns = lambda S, thr=0.3: _clusters(S, _THORN_CL, thr)
    spines = lambda S, thr=0.3: _clusters(S, _SPINE_CL, thr)
    carap = lambda S: _ell(S, (0.0, 0.0, 0.0), (2.4, 2.1, 2.4))

    C.G = dict(carap=carap, thorns=thorns, spines=spines, stalks=stalks, eyes=eyes, lids=lids, brows=brows, mouth=mouth,
               horns=horns, deck=deck, red=red, lintels=lintels, walls=walls, roof=roof, black=black, paper=paper, redl=redl)
    C.face, C.face_box, C.shrine, C.shrine_box, C.roof_box, C.lamp_box = face, face_box, shrine, shrine_box, roof_box, lamp_box
    C.lamps = lambda S: np.minimum(paper(S), redl(S))
    C.shell_box = _SHELL_BOX
    C.sp, C.sq = sp, sq
    _CACHE[0], _CACHE[1] = key, C
    return C


def _soa(P):
    P = np.asarray(P, F)
    return (np.ascontiguousarray(P[:, 0]), np.ascontiguousarray(P[:, 1]), np.ascontiguousarray(P[:, 2]))


# ---------------------------------------------------------------- the field
def sdf(P, t, pose):
    C = _consts(t, pose)
    q = _soa(P)
    b = C.to_body(q)
    G = C.G
    # The carapace is evaluated exactly wherever the shell box is near: the smin with the thorns stays exact there.
    d = _gated(b, C.shell_box, lambda S: L.smin(G["carap"](S), np.minimum(G["thorns"](S), G["spines"](S)), 0.06), 0.3)
    for lg in C.legs:
        np.minimum(d, _gated(q, lg.box, lg.fn, 0.3), out=d)
    for T in C.tongs:
        np.minimum(d, _gated(b, T.box, T.all, 0.3), out=d)
    np.minimum(d, _gated(b, C.face_box, C.face, 0.3), out=d)
    np.minimum(d, _gated(b, C.shrine_box, C.shrine, 0.3), out=d)
    # The roof is a x0.298 scaled field: its distance-to-box bound is scaled by 0.16 (<= 0.298 / (1.06 sqrt 3)).
    np.minimum(d, _gated(b, C.roof_box, G["roof"], 0.3, 0.16), out=d)
    # Ellipsoid lanterns under-estimate distance: a wider exact band (0.5) keeps the d < 0.3 region exact.
    np.minimum(d, _gated(b, C.lamp_box, C.lamps, 0.5), out=d)
    return d.astype(F, copy=False)


# ---------------------------------------------------------------- the paint
def _cut(x, at):
    return L.cut(x, at)


def mat(P, Nrm, t, pose):
    P = np.asarray(P, F)
    Nrm = np.asarray(Nrm, F)
    C = _consts(t, pose)
    G = C.G
    n = P.shape[0]
    q = _soa(P)
    b = C.to_body(q)
    bl = np.stack(b, -1).astype(F)
    nb = L.rot_x(L.rot_y(Nrm, C.yaw), C.roll)
    thr = 1.0  # only the argmin at a surface point matters; groups farther than this cannot win

    # legs: first leg with the strictly smallest distance wins ties (loft: `if dl < legs`)
    legs = np.full(n, 1e5, F)
    leg_i = np.zeros(n, np.int64)
    for i, lg in enumerate(C.legs):
        dl = _gated(q, lg.box, lg.fn, thr)
        m = dl < legs
        leg_i[m] = i
        legs = np.where(m, dl, legs)

    TR, TL = C.tongs
    D = [G["carap"](b), G["thorns"](b, thr), G["spines"](b, thr), legs,
         np.minimum(TR.arm(b), TL.arm(b)), np.minimum(TR.palm(b), TL.palm(b)), np.minimum(TR.fing(b), TL.fing(b)),
         G["stalks"](b), G["eyes"](b), G["lids"](b), G["brows"](b), G["mouth"](b), G["horns"](b), G["deck"](b),
         np.minimum(G["red"](b), G["lintels"](b)), G["walls"](b), G["roof"](b), G["black"](b), G["paper"](b), G["redl"](b)]
    best = D[0]
    grp = np.zeros(n, F)
    for g in range(1, 20):
        m = D[g] < best
        best = np.where(m, D[g], best)
        grp[m] = g
    del D

    alb = np.tile(StThorn, (n, 1)).astype(F)
    rough = np.full(n, 0.5, F)
    chit = np.zeros(n, F)
    coatw = np.zeros(n, F)
    em = np.zeros((n, 3), F)
    ssc = np.zeros((n, 3), F)

    def sel(*gs):
        return np.flatnonzero(np.isin(grp, gs))

    def put(idx, a=None, r=None, c=None, w=None, e=None, s=None):
        if a is not None:
            alb[idx] = a
        if r is not None:
            rough[idx] = r
        if c is not None:
            chit[idx] = c
        if w is not None:
            coatw[idx] = w
        if e is not None:
            em[idx] = e
        if s is not None:
            ssc[idx] = s

    ax3 = L.v(2.4, 2.1, 2.4)
    idx = sel(0, 1, 2)
    if idx.size:
        B, N_, g = bl[idx], nb[idx], grp[idx]
        under = 1.0 - _cut(N_[:, 1], -0.35)
        blot = _cut(np.sin(B[:, 0] * 7.0 + np.sin(B[:, 2] * 5.0) * 1.5) * np.sin(B[:, 2] * 6.0 + B[:, 1] * 4.0), 0.45)
        # loft also mixes toward StCream by (...)*0.0, an exact no-op, omitted.
        shell = L.mix(L.mix(StThorn, StThornDark, np.maximum(blot * 0.6, under)), StCream, 0.0)
        ln = L.length(B / ax3)
        a = np.where((g == 2.0)[:, None], L.mix(StThornDark, StStraw, _cut(ln, 1.5)),
                     np.where((g == 1.0)[:, None], L.mix(StThorn, StThornDark, _cut(ln, 1.18)), shell))
        put(idx, a, 0.55, 1.0, 0.35)

    idx = sel(3)
    if idx.size:
        B = bl[idx]
        Q = P[idx]
        li = leg_i[idx]
        leg_len = np.zeros(idx.size, F)
        leg_joint = np.zeros(idx.size, F)

        def segm(p, a, c):
            ba = c - a
            m = L.clamp(L.dot(p - a, ba) / np.maximum(L.dot(ba, ba), F(1e-6)), 0.0, 1.0)
            return m, L.length((p - a) - ba * L.col(m))

        for j, lg in enumerate(C.legs):
            s_ = li == j
            if not s_.any():
                continue
            p = Q[s_]
            m0, d0 = segm(p, lg.root, lg.knee)
            m1, d1 = segm(p, lg.knee, lg.ank)
            m2, d2 = segm(p, lg.ank, lg.foot)
            leg_len[s_] = np.where(d0 < np.minimum(d1, d2), 5.5 * m0, np.where(d1 < d2, 5.5 + 6.95 * m1, 12.45 + 4.5 * m2))
            leg_joint[s_] = np.minimum(L.length(p - lg.knee), L.length(p - lg.ank))
        ring_at = np.abs(L.fract(leg_len / 1.25 + 0.37 * li.astype(F)) - 0.5)
        node = _cut(ring_at, 0.465)
        grain = 0.5 + 0.5 * np.sin(L.dot(B, L.v(13.0, 7.0, 11.0)) * 2.0 + np.sin(leg_len * 9.0))
        knuckle = 1.0 - _cut(leg_joint, 0.42)
        tipc = _cut(leg_len, 15.9)
        a = L.mix(L.mix(L.mix(L.mix(StStraw, StStrawDark, grain * 0.35), StBlack, node), StStrawDark, knuckle), StBrickDark, tipc)
        put(idx, a, 0.42, None, 0.55, None, StStraw * F(0.12))

    idx = sel(4, 5)
    if idx.size:
        B, g = bl[idx], grp[idx]
        wr_l = B - C.wr
        wl_l = B - C.wl
        right = L.length(wr_l) < L.length(wl_l)
        mp = np.where(right, L.dot(wr_l, C.ar) / 3.45, L.dot(wl_l, C.al) / 3.0)
        ma = L.length(B - np.where(right[:, None], _shoulder(F(1.0)), _shoulder(F(-1.0)))) / 10.0
        mm = np.where(g == 5.0, mp * 3.0, ma * 6.0)
        node = _cut(np.abs(L.fract(mm) - 0.5), 0.45)
        put(idx, L.mix(L.mix(StStraw, StStrawDark, 0.25 + 0.25 * np.sin(mm * 31.0)), StBlack, node), 0.4, None, 0.55)

    idx = sel(6)
    if idx.size:
        B = bl[idx]
        pr = L.length(B - (C.wr + C.ar * F(3.45)))
        pl = L.length(B - (C.wl + C.al * F(3.0)))
        m = np.where(pr < pl, pr / 1.9, pl / 1.65)
        put(idx, L.mix(L.mix(StStraw, StStrawDark, _cut(m, 0.4)), StBrickDark, _cut(m, 0.8)), 0.38, 1.0, 0.6)

    idx = sel(7)
    if idx.size:
        put(idx, L.mix(StStrawDark, StThorn, 0.4), 0.5, 1.0, 0.4)

    ecR, ecL = C.eye_c(1.0), C.eye_c(-1.0)
    idx = sel(8)
    if idx.size:
        B = bl[idx]
        er, el = B - ecR, B - ecL
        d = np.where((L.length(er) < L.length(el))[:, None], L.normalize(er), L.normalize(el))
        chord = L.length(d - _unit(0.75, -0.62, 0.0))
        put(idx, L.mix(L.mix(StCream, StStrawDark, 1.0 - _cut(chord, 0.42)), StBlack, 1.0 - _cut(chord, 0.28)), 0.08, None, 1.0, None, StCream * F(0.15))

    idx = sel(9)
    if idx.size:
        B = bl[idx]
        er, el = B - ecR, B - ecL
        e = np.where((L.length(er) < L.length(el))[:, None], er, el)
        put(idx, L.mix(StStrawDark, StBlack, 1.0 - _cut(np.abs(L.dot(e, _LIDN) + 0.04), 0.07)), 0.45, 1.0, 0.4)

    idx = sel(10)
    if idx.size:
        put(idx, StBlack, 0.6)

    idx = sel(11, 12)
    if idx.size:
        B, g = bl[idx], grp[idx]
        a = np.where((g == 12.0)[:, None], L.mix(StThorn, StThornDark, _cut(B[:, 0], 3.0)), StStraw)
        put(idx, a, 0.45, 1.0, 0.4)

    idx = sel(13)
    if idx.size:
        B = bl[idx]
        put(idx, L.mix(StShrineDark, StBlack, (1.0 - _cut(np.abs(L.fract(B[:, 2] * 3.0) - 0.5), 0.45)) * 0.6), 0.35, None, 0.7)

    idx = sel(14)
    if idx.size:
        B, N_ = bl[idx], nb[idx]
        put(idx, L.mix(StShrine, StBlack, _cut(B[:, 1], 4.82) * _cut(N_[:, 1], 0.5)), 0.28, None, 0.85)

    idx = sel(15)
    if idx.size:
        B = bl[idx]
        u = np.where(np.abs(B[:, 2]) > np.abs(B[:, 0] + 0.45), B[:, 0] + 0.45, B[:, 2])
        lat = np.maximum(_cut(np.abs(L.fract((u + 0.93) / 1.86 * 3.0) - 0.5), 0.44), _cut(np.abs(L.fract((B[:, 1] - 2.05) / 2.0 * 2.0) - 0.5), 0.44))
        put(idx, L.mix(StPaper, StShrine, lat), 0.7, None, None, L.v(1.0, 0.62, 0.28) * L.col(1.6 * (1.0 - lat)),
            StPaper * L.col(0.5 * (1.0 - lat)))

    idx = sel(16)
    if idx.size:
        B, N_ = bl[idx], nb[idx]
        eave = 1.0 - _cut(B[:, 1], 5.07)
        rafter = _cut(np.abs(L.fract(B[:, 2] * 2.5) - 0.5), 0.38) * _cut(-N_[:, 1], 0.3)
        put(idx, L.mix(L.mix(StBlack, StShrineDark, rafter), StShrine, eave), 0.22, None, 0.9)

    idx = sel(17)
    if idx.size:
        put(idx, StBlack, 0.35, None, 0.6)

    idx = sel(18)
    if idx.size:
        B = bl[idx]
        rib = _cut(np.abs(L.fract((B[:, 1] - C.paper_c[1]) * 6.0) - 0.5), 0.42)
        put(idx, L.mix(StPaper, StStrawDark, rib), 0.7, None, None, L.v(1.0, 0.7, 0.32) * L.col(3.0 * (1.0 - rib)), StPaper * F(0.5))

    idx = sel(19)
    if idx.size:
        B = bl[idx]
        cap = _cut(np.abs(L.fract(B[:, 1] * 1.0 + 0.125) - 0.5), 0.42)
        put(idx, L.mix(StShrine, StBlack, cap), 0.6, None, None, L.v(1.0, 0.25, 0.1) * L.col(1.6 * (1.0 - cap)))

    return dict(alb=alb.astype(F), rough=rough, chit=chit, coatw=coatw, em=em.astype(F), ssc=ssc.astype(F), grp=grp)


# ---------------------------------------------------------------- self-check
if __name__ == "__main__":
    import time

    rng = np.random.default_rng(1)
    # 1. fast kernels vs loftnp transcriptions
    X = rng.uniform(-3, 3, (20000, 3)).astype(F)
    S = _soa(X)
    a, c = L.v(0.3, -0.2, 0.5), L.v(1.5, 1.0, -0.7)
    errs = {
        "capsule": np.abs(_cap(S, a, c, 0.2) - L.capsule(X, a, c, 0.2)).max(),
        "sphere": np.abs(_sph(S, a, 0.3) - L.sphere(X - a, 0.3)).max(),
        "round_cone": np.abs(_rcone(S, a, c, 0.14, 0.04) - L.round_cone(X, a, c, 0.14, 0.04)).max(),
        "round_box": np.abs(_rbox(S, a, (1.5, 0.12, 1.45), 0.05) - L.round_box(X - a, L.v(1.5, 0.12, 1.45), 0.05)).max(),
        "ellipsoid": np.abs(_ell(S, a, (0.44, 0.52, 0.44)) - L.ellipsoid(X - a, L.v(0.44, 0.52, 0.44))).max(),
    }
    print("kernel max |err| vs loftnp:", {k: float("%.2g" % v) for k, v in errs.items()})
    assert max(errs.values()) < 1e-4

    poses = {
        "rest": (0.0, dict.fromkeys(POSE_KEYS, 0.0)),
        "slam": (0.0, {**dict.fromkeys(POSE_KEYS, 0.0), "slam_phase": 0.75, "claw_lift": 0.5}),
        "odd": (1.3, dict(pose_y=0.1, lean_z=0.2, roll=0.2, yaw=0.3, claw_lift=0.3, claw_out=0.6, small_lift=0.4, slam_phase=0.2, click_phase=0.5)),
    }
    lo, hi = np.array([-13.0, -1.5, -13.0]), np.array([13.0, 9.0, 13.0])
    ns = (104, 42, 104)
    g = np.stack(np.meshgrid(*[np.linspace(lo[i], hi[i], ns[i]) for i in range(3)], indexing="ij"), -1).reshape(-1, 3).astype(F)
    chunk = 100000
    for name, (t, pose) in poses.items():
        _CACHE[0] = None
        globals()["_CULL"] = True
        sdf(g[:10], t, pose)
        t0 = time.perf_counter()
        parts = [sdf(g[i:i + chunk], t, pose) for i in range(0, len(g), chunk)]
        dt = time.perf_counter() - t0
        d = np.concatenate(parts)
        per100k = dt / len(g) * 1e5
        globals()["_CULL"] = False
        t0 = time.perf_counter()
        du = np.concatenate([sdf(g[i:i + chunk], t, pose) for i in range(0, len(g), chunk)])
        dtu = (time.perf_counter() - t0) / len(g) * 1e5
        globals()["_CULL"] = True
        near = du < 0.2
        err = np.abs(d - du)[near].max()
        over = (d - du).max()
        print(f"{name:5s}: N={len(g)} min={d.min():.3f} max={d.max():.3f} inside={np.mean(d < 0):.4%} "
              f"culled {per100k * 1e3:.0f} ms/100k, unculled {dtu * 1e3:.0f} ms/100k, max|culled-unculled| where d<0.2: {err:.2e} "
              f"(n={near.sum()}), max(culled-unculled) anywhere: {over:.3f}")
        assert err < 1e-4
        # mat on near-surface points
        surf = np.flatnonzero(np.abs(du) < 0.02)[::7][:50000]
        Pn = g[surf]
        nr = rng.normal(size=Pn.shape).astype(F)
        nr /= np.linalg.norm(nr, axis=1, keepdims=True)
        t0 = time.perf_counter()
        pm = mat(Pn, nr, t, pose)
        dm = time.perf_counter() - t0
        gh = np.bincount(pm["grp"].astype(int), minlength=20)
        print(f"       mat: {len(Pn)} surface pts in {dm * 1e3:.0f} ms; group histogram {gh.tolist()}; alb range [{pm['alb'].min():.2f},{pm['alb'].max():.2f}]")
