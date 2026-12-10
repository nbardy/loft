"""NumPy float32 mirrors of the Loft stdlib pieces bruiser.loft and stilt.loft use (stdlib/sdf/solid.loft, the `map`
rotation stages of crates/loft-eval), vectorised over N points. Vectors are (N, 3) arrays, or (3,) constants that
broadcast; scalars are (N,) arrays or floats. Formulas are transcribed line for line from the .loft sources."""
import numpy as np

F = np.float32


def v(*xs):
    return np.array(xs, dtype=F)


def dot(a, b):
    return np.sum(np.asarray(a, F) * np.asarray(b, F), axis=-1)


def length(a):
    return np.sqrt(dot(a, a))


def normalize(a):
    a = np.asarray(a, F)
    return a / np.maximum(length(a), F(1e-30))[..., None]


def cross(a, b):
    return np.cross(np.asarray(a, F), np.asarray(b, F)).astype(F)


def col(s):
    """A scalar (N,) or float as a column for scaling vectors."""
    return np.asarray(s, F)[..., None]


def clamp(x, a, b):
    return np.minimum(np.maximum(x, a), b)


def mix(a, b, t):
    a = np.asarray(a, F)
    b = np.asarray(b, F)
    t = np.asarray(t, F)
    if (a.ndim and a.shape[-1] == 3) or (b.ndim and b.shape[-1] == 3):
        if t.ndim and t.shape[-1] != 3:
            t = t[..., None]
    return a + (b - a) * t


def smoothstep(e0, e1, x):
    t = clamp((np.asarray(x, F) - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def fract(x):
    return x - np.floor(x)


def select(f, t, c):
    """Loft select(false_value, true_value, cond)."""
    c = np.asarray(c)
    f = np.asarray(f, F)
    t = np.asarray(t, F)
    if (f.ndim and f.shape[-1] == 3) or (t.ndim and t.shape[-1] == 3):
        if c.ndim and (c.shape[-1] != 3 or c.ndim == 1):
            c = c[..., None]
    return np.where(c, t, f)


# ---- stdlib/sdf/solid.loft ----
def sphere(q, r):
    return length(q) - r


def capsule(p, a, b, r):
    pa = p - a
    ba = np.asarray(b, F) - a
    h = clamp(dot(pa, ba) / np.maximum(dot(ba, ba), F(1e-12)), 0.0, 1.0)
    return length(pa - ba * col(h)) - r


def box_sdf(q, half):
    d = np.abs(q) - half
    return length(np.maximum(d, 0.0)) + np.minimum(np.max(d, axis=-1), 0.0)


def round_box(q, half, r):
    return box_sdf(q, np.asarray(half, F) - r) - r


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k):
    return -smin(-a, -b, k)


def ssub(a, b, k):
    return -smin(-a, b, k)


def ellipsoid(q, r):
    r = np.asarray(r, F)
    return (length(q / r) - 1.0) * np.min(r)


def round_cone(p, a, b, ra, rb):
    """Constant endpoints and radii (the only use in these scenes)."""
    a = np.asarray(a, F)
    b = np.asarray(b, F)
    ba = b - a
    ln = float(np.sqrt(np.dot(ba, ba)))
    delta = ra - rb
    pa = p - a
    if ln <= abs(delta):
        return length(pa) - ra if delta >= 0 else length(p - b) - rb
    span = max(ln, 1e-6)
    axis = ba / span
    y = dot(pa, axis)
    rho = length(pa - axis * col(y))
    s = delta / span
    c = np.sqrt((1 - s) * (1 + s))
    station = clamp(y - rho * s / max(c, 1e-6), 0.0, ln)
    return length(pa - axis * col(station)) - (ra - s * station)


# ---- map stages (crates/loft-eval Stage::Rot): out_i = c v_i + s v_j, out_j = c v_j - s v_i ----
def rot_y(q, a):
    q = np.asarray(q, F)
    c, s = np.cos(a), np.sin(a)
    return np.stack([c * q[..., 0] + s * q[..., 2], q[..., 1], c * q[..., 2] - s * q[..., 0]], -1).astype(F)


def rot_x(q, a):
    q = np.asarray(q, F)
    c, s = np.cos(a), np.sin(a)
    return np.stack([q[..., 0], c * q[..., 1] + s * q[..., 2], c * q[..., 2] - s * q[..., 1]], -1).astype(F)


def rot_z(q, a):
    q = np.asarray(q, F)
    c, s = np.cos(a), np.sin(a)
    return np.stack([c * q[..., 0] + s * q[..., 1], c * q[..., 1] - s * q[..., 0], q[..., 2]], -1).astype(F)


def ik(a, c, l1, l2, bend):
    """Two-bone IK (bruiser.loft br_ik / stilt.loft st_ik) for constant (3,) points."""
    a = np.asarray(a, np.float64)
    c = np.asarray(c, np.float64)
    bend = np.asarray(bend, np.float64)
    d = c - a
    ln = min(max(np.linalg.norm(d), 0.001), l1 + l2 - 0.001)
    dr = d / max(np.linalg.norm(d), 0.001)
    x = (l1 * l1 - l2 * l2 + ln * ln) / (2.0 * ln)
    h = np.sqrt(max(l1 * l1 - x * x, 0.0))
    up = bend - dr * np.dot(bend, dr) + np.array([0.0, 1e-5, 0.0])
    up = up / np.linalg.norm(up)
    return (a + dr * x + up * h).astype(F)


def cut(x, at):
    """The woodblock's crisp edge, fixed 0.012 wide (br_cut / st_cut)."""
    return smoothstep(at - 0.012, at + 0.012, x)
