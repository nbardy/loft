#!/usr/bin/env python3
"""CPU preview of main.loft, for when the GPU is held.

The scene source is the single source of truth: this tool transpiles its straight-line Loft (fn, kind
shape, build, camera fns) to NumPy and sphere-traces the result, so the picture cannot drift from the
`.loft` geometry, poses or material inputs. What is hand-mirrored is small and named below:

  * the stdlib primitives the scene imports (sdf/solid.loft), the map stages (core/prelude.wgsl) and
    the `union(k)` fold (loft-parse csg_overlap / csg_smooth_min);
  * the `sun_sky` integrator: sun times shadow plus the same 12 sky patches times AO plus emission,
    with single-scatter GGX (the Kulla-Conty multiple-scatter term is dropped);
  * shadows and AO, which are sphere-traced here and come from the shadow map and tiles on the GPU.

`verify` scores the geometry mirror against the compiler's own CPU twin (`loft-tools slice`) and
measures deck clearance and finiteness over the whole 8 s.

  uv run --with numpy --with pillow scenes/robinhood_gpu_heist/cpu_preview.py sheet --out DIR
"""
import argparse
import json
import os
import re
import subprocess
import sys
from multiprocessing import Pool

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SCENE = os.path.join(HERE, "main.loft")
F = np.float32
# Rays per batch. A batch holds every local of a kind's shape alive at once, so this bounds peak memory.
CHUNK = 40000


# ------------------------------------------------------------------------------------ vector runtime
class V:
    """A bracket literal, point or offset: a tuple of scalars or arrays, combined componentwise."""
    __slots__ = ("c",)

    def __init__(self, *c):
        self.c = c[0].c if len(c) == 1 and isinstance(c[0], V) else c

    x = property(lambda s: s.c[0])
    y = property(lambda s: s.c[1])
    z = property(lambda s: s.c[2])
    xyz = property(lambda s: s)

    def _op(self, o, f):
        if isinstance(o, V):
            return V(*[f(a, b) for a, b in zip(self.c, o.c)])
        return V(*[f(a, o) for a in self.c])

    def __add__(self, o): return self._op(o, lambda a, b: a + b)
    def __radd__(self, o): return self._op(o, lambda a, b: b + a)
    def __sub__(self, o): return self._op(o, lambda a, b: a - b)
    def __rsub__(self, o): return self._op(o, lambda a, b: b - a)
    def __mul__(self, o): return self._op(o, lambda a, b: a * b)
    def __rmul__(self, o): return self._op(o, lambda a, b: b * a)
    def __truediv__(self, o): return self._op(o, lambda a, b: a / b)
    def __neg__(self): return V(*[-a for a in self.c])

    def take(self, idx):
        return V(*[a[idx] if isinstance(a, np.ndarray) else a for a in self.c])

    def stack(self, n):
        return np.stack([np.broadcast_to(np.asarray(a, F), (n,)) for a in self.c], axis=1)


def _lift(f):
    def g(a, b):
        if isinstance(a, V):
            return a._op(b, f)
        if isinstance(b, V):
            return b._op(a, lambda y, x: f(x, y))
        return f(a, b)
    return g


def _abs(a): return V(*[np.abs(x) for x in a.c]) if isinstance(a, V) else np.abs(a)
def dot(a, b): return sum(x * y for x, y in zip(a.c, b.c))
def length(v): return np.sqrt(sum(x * x for x in v.c))
def normalize(v): return v / length(v)
def cross(a, b): return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
def mix(a, b, t): return a + (b - a) * t
def clamp(x, lo, hi): return np.minimum(np.maximum(x, lo), hi)
def fract(x): return x - np.floor(x)
def step(edge, x): return np.where(x >= edge, 1.0, 0.0)


def smoothstep(a, b, x):
    t = clamp((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def select(f, t, cond):
    if isinstance(cond, (bool, np.bool_)):
        return t if cond else f
    if isinstance(f, V) or isinstance(t, V):
        f, t = (x if isinstance(x, V) else V(x, x, x) for x in (f, t))
        return V(*[np.where(cond, b, a) for a, b in zip(f.c, t.c)])
    return np.where(cond, t, f)


# stdlib/sdf/solid.loft
def sphere(v, r): return length(v) - r


def capsule(p, a, b, r):
    pa, ba = p - a, b - a
    h = clamp(dot(pa, ba) / np.maximum(dot(ba, ba), 1e-12), 0.0, 1.0)
    return length(pa - ba * h) - r


def box_sdf(v, half):
    q = _abs(v) - half
    return length(V(*[np.maximum(x, 0.0) for x in q.c])) + np.minimum(np.maximum(q.x, np.maximum(q.y, q.z)), 0.0)


def round_box(v, half, r): return box_sdf(v, half - r) - r


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def ssub(a, b, k): return -smin(-a, b, k)
def smax(a, b, k): return -smin(-a, -b, k)
def ellipsoid(v, r): return (length(v / r) - 1.0) * np.minimum(r.x, np.minimum(r.y, r.z))


def round_cone(p, a, b, ra, rb):
    ba = b - a
    ln = length(ba)
    delta = ra - rb
    # The scene only builds cones with constant, separated endpoints; the nested-ball branch never runs.
    assert np.all(ln > np.abs(delta)), "round_cone endpoints are nested"
    pa = p - a
    axis = ba / np.maximum(ln, 1e-6)
    y = dot(pa, axis)
    rho = length(pa - axis * y)
    s = delta / np.maximum(ln, 1e-6)
    c = np.sqrt((1 - s) * (1 + s))
    station = clamp(y - rho * s / np.maximum(c, 1e-6), 0.0, ln)
    return length(pa - axis * station) - (ra - s * station)


def bezier_cone(p, a, b, c, ra, rb):
    ab, bc = b - a, c - b
    p1 = a + ab * 0.4375 + bc * 0.0625
    p2 = a + ab * 0.75 + bc * 0.25
    p3 = a + ab * 0.9375 + bc * 0.5625
    r1, r2, r3 = mix(ra, rb, 0.25), mix(ra, rb, 0.50), mix(ra, rb, 0.75)
    return np.minimum(np.minimum(round_cone(p, a, p1, ra, r1), round_cone(p, p1, p2, r1, r2)),
                      np.minimum(round_cone(p, p2, p3, r2, r3), round_cone(p, p3, c, r3, rb)))


class Map:
    """`map m = p |> move(v) |> rot_*(a)`: stages as in stdlib/core/prelude.wgsl loft_rot_x/y/z."""
    AXES = {"x": (1, 2), "y": (0, 2), "z": (0, 1)}

    def __init__(self, p):
        self.p, self.stages = p, []

    @staticmethod
    def _apply(stage, p):
        kind, arg = stage
        if kind == "t":
            return p + arg
        i, j = Map.AXES[kind]
        s, co = np.sin(arg), np.cos(arg)
        c = list(p.c)
        c[i], c[j] = co * p.c[i] + s * p.c[j], co * p.c[j] - s * p.c[i]
        return V(*c)

    def _push(self, stage):
        self.stages.append(stage)
        self.p = Map._apply(stage, self.p)
        return self

    def move(self, v): return self._push(("t", v))
    def rot_x(self, a): return self._push(("x", a))
    def rot_y(self, a): return self._push(("y", a))
    def rot_z(self, a): return self._push(("z", a))
    def pt(self, x, y, z): return V(x, y, z)

    def in_(self, p):
        for stage in self.stages:
            p = Map._apply(stage, p)
        return p


# stdlib/materials/bsdf.loft, as the parameters the preview integrator reads.
WANT_MATERIAL = False


class Mat:
    __slots__ = ("albedo", "rough", "metal", "emit", "sheen", "sheen_rough")
    ZERO = V(0.0, 0.0, 0.0)

    def __init__(self, albedo=None, rough=1.0, metal=0.0, emit=None, sheen=None, sheen_rough=0.5):
        self.albedo = albedo or Mat.ZERO
        self.rough, self.metal = rough, metal
        self.emit = emit or Mat.ZERO
        self.sheen, self.sheen_rough = sheen or Mat.ZERO, sheen_rough

    def __add__(self, o):
        base = self if self.albedo is not Mat.ZERO else o
        top = o if o.sheen is not Mat.ZERO else self
        return Mat(base.albedo, base.rough, base.metal, self.emit + o.emit, top.sheen, top.sheen_rough)

    def blend(self, o, w):
        return Mat(mix(self.albedo, o.albedo, w), mix(self.rough, o.rough, w), mix(self.metal, o.metal, w),
                   mix(self.emit, o.emit, w), mix(self.sheen, o.sheen, w), mix(self.sheen_rough, o.sheen_rough, w))


def ggx(albedo, rough, metal): return Mat(albedo=albedo, rough=rough, metal=metal)
def emit_lobe(color): return Mat(emit=color)
def sheen(color, rough): return Mat(sheen=color, sheen_rough=rough)


def leaf_(d, material):
    return d, (material() if WANT_MATERIAL else None)


def union_(k, parts):
    """loft-parse shape_material: left fold of the polynomial smooth min, BSDFs blended across the band."""
    d, m = leaf_(*parts[0])
    for b, material in parts[1:]:
        t = 0.5 * np.maximum(k - np.abs(d - b), 0.0) / k
        if WANT_MATERIAL:
            m = m.blend(material(), np.where(b < d, 1.0 - t, t))
        d = np.minimum(d, b) - k * t * t
    return d, m


RUNTIME = dict(
    V=V, Map=Map, np=np, dot=dot, length=length, normalize=normalize, dir=normalize, cross=cross, mix=mix,
    clamp=clamp, fract=fract, step=step, smoothstep=smoothstep, select=select, abs=_abs,
    min=_lift(np.minimum), max=_lift(np.maximum), sin=np.sin, cos=np.cos, sqrt=np.sqrt, floor=np.floor,
    exp=np.exp, pow=np.power, atan2=np.arctan2, f32=float, sphere=sphere, capsule=capsule, box_sdf=box_sdf,
    round_box=round_box, smin=smin, ssub=ssub, smax=smax, ellipsoid=ellipsoid, round_cone=round_cone,
    bezier_cone=bezier_cone, ggx=ggx, emit_lobe=emit_lobe, sheen=sheen, leaf_=leaf_, union_=union_,
)


# ----------------------------------------------------------------------------------------- transpiler
def expr(s):
    return s.replace("@World", "").replace("[", "V(").replace("]", ")").replace(".in(", ".in_(")


def arg_names(s):
    out, depth, cur = [], 0, ""
    for ch in s + ",":
        if ch == "," and depth == 0:
            if cur.strip():
                out.append(cur.split(":")[0].strip())
            cur = ""
            continue
        depth += ch in "(["
        depth -= ch in ")]"
        cur += ch
    return out


def split_args(s):
    out, depth, cur = [], 0, ""
    for ch in s + ",":
        if ch == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
            continue
        depth += ch in "(["
        depth -= ch in ")]"
        cur += ch
    return [a for a in out if a]


def statement(line):
    body = line.strip()
    pad = line[: len(line) - len(line.lstrip())]
    if body.startswith("let "):
        return pad + expr(body[4:])
    if body.startswith("map "):
        name, chain = body[4:].split(" = ", 1)
        src, *stages = [x.strip() for x in chain.split("|>")]
        return f"{pad}{name} = Map({expr(src)})" + "".join("." + expr(st) for st in stages)
    return None


def transpile(src):
    """Returns (python source, {kind: column names}, build lines)."""
    lines = [ln.split("#")[0].rstrip() for ln in src.splitlines()]
    py, kinds, build = [], {}, []
    i = 0

    def block(end, emit_return):
        nonlocal i
        pending = None
        while lines[i] != end:
            ln = lines[i]
            i += 1
            if not ln.strip():
                continue
            if pending is not None:
                py.append(pending)
            st = statement(ln)
            head = re.match(r"^(\s*)union\((.*)\) \{$", ln)
            if head:
                parts = []
                while lines[i].strip() != "}":
                    d, m = lines[i].strip().split(" with ", 1)
                    parts.append(f"({expr(d)}, lambda: {expr(m)})")
                    i += 1
                i += 1
                pending = f"{head.group(1)}return union_({expr(head.group(2))}, [{', '.join(parts)}])"
            elif st is not None:
                pending = st
            elif " with " in ln:
                pad = ln[: len(ln) - len(ln.lstrip())]
                d, m = ln.strip().split(" with ", 1)
                pending = f"{pad}return leaf_({expr(d)}, lambda: {expr(m)})"
            else:
                pad = ln[: len(ln) - len(ln.lstrip())]
                pending = f"{pad}return {expr(ln.strip())}"
        py.append(pending)
        i += 1

    while i < len(lines):
        ln = lines[i]
        i += 1
        m = re.match(r"^param (\w+): f = (\S+) in", ln)
        if m:
            py.append(f"{m.group(1)} = {m.group(2)}")
            continue
        m = re.match(r"^fn (\w+)(?:\[\w+\])?\((.*)\) -> \S+ = (.*)$", ln)
        if m:
            py.append(f"def {m.group(1)}({', '.join(arg_names(m.group(2)))}): return {expr(m.group(3))}")
            continue
        m = re.match(r"^fn (\w+)(?:\[\w+\])?\((.*)\) -> \S+ \{$", ln)
        if m:
            py.append(f"def {m.group(1)}({', '.join(arg_names(m.group(2)))}):")
            block("}", True)
            continue
        m = re.match(r"^kind (\w+) @World \((.*)\) \{$", ln)
        if m:
            kinds[m.group(1)] = arg_names(m.group(2))
            assert lines[i].strip() == "shape(q, n) {", lines[i]
            i += 1
            py.append(f"def kind_{m.group(1)}({', '.join(['q', 'n'] + kinds[m.group(1)])}):")
            block("  }", True)
            assert lines[i] == "}", lines[i]
            i += 1
            continue
        if ln == "build {":
            while lines[i] != "}":
                build.append(lines[i].strip())
                i += 1
            i += 1
            continue
        if ln.startswith("schedule "):
            while lines[i] != "}":
                i += 1
            i += 1
    return "\n".join(py), kinds, build


class Scene:
    def __init__(self, t, shot):
        src = open(SCENE).read()
        code, self.kinds, build = transpile(src)
        self.ns = dict(RUNTIME)
        self.ns["time"] = float(t)
        exec(compile(code, "main.loft (transpiled)", "exec"), self.ns)
        self.ns["shot"] = float(shot)
        self.rows = []
        loop = None
        for ln in build:
            m = re.match(r"^build for (\w+) in (\d+)\.\.(\d+) \{$", ln)
            if m:
                loop = (m.group(1), range(int(m.group(2)), int(m.group(3))))
                continue
            if ln == "}":
                loop = None
                continue
            m = re.match(r"^emit (\w+)\((.*)\)$", ln)
            if not m:
                continue
            for value in (loop[1] if loop else [None]):
                env = {loop[0]: value} if loop else {}
                cols = {a.split(":", 1)[0].strip(): eval(expr(a.split(":", 1)[1]), self.ns, env)
                        for a in split_args(m.group(2))}
                self.rows.append((m.group(1), cols))
        self.sun = next(c for k, c in self.rows if k == "Sun")
        self.sky = next(c for k, c in self.rows if k == "Sky")
        self.instances = [(k, self.ns["kind_" + k], c) for k, c in self.rows if k in self.kinds]
        self.boxes = None

    def field(self, k, p, n=None):
        _, fn, cols = self.instances[k]
        return fn(p, n if n is not None else V(0.0, 1.0, 0.0), **cols)

    def fit_boxes(self, h=0.16):
        """Tight live AABB per row from a coarse grid: any surface lies within 0.87 h of a grid point."""
        xs, ys, zs = np.arange(-8.2, 8.2, h, F), np.arange(-2.0, 4.9, h, F), np.arange(-3.2, 4.7, h, F)
        gx, gy, gz = [a.ravel() for a in np.meshgrid(xs, ys, zs, indexing="ij")]
        self.boxes = []
        for k in range(len(self.instances)):
            near = np.concatenate([self.field(k, V(gx[s:s + 30000], gy[s:s + 30000], gz[s:s + 30000]))[0] < 0.9 * h
                                   for s in range(0, len(gx), 30000)])
            assert near.any(), self.instances[k][0]
            pts = np.stack([gx[near], gy[near], gz[near]])
            self.boxes.append((pts.min(axis=1) - h, pts.max(axis=1) + h))

    def distance(self, p, casters=None):
        """Nearest surface and its row. A row is only evaluated where its box could beat the current best."""
        n = len(p.x)
        best, ids = np.full(n, 1e9, F), np.zeros(n, np.int32)
        for k in range(len(self.instances)):
            if casters is not None and self.instances[k][0] not in casters:
                continue
            lo, hi = self.boxes[k]
            gap = np.sqrt(sum(np.maximum(np.maximum(lo[a] - p.c[a], p.c[a] - hi[a]), 0.0) ** 2 for a in range(3)))
            idx = np.nonzero(gap < best)[0]
            if len(idx) == 0:
                continue
            d = np.broadcast_to(self.field(k, p.take(idx))[0], idx.shape).astype(F)
            win = d < best[idx]
            best[idx[win]], ids[idx[win]] = d[win], k
        return best, ids


# ------------------------------------------------------------------------------------------- renderer
def sky_patches():
    text = open(os.path.join(ROOT, "stdlib/sky/environment.loft")).read()
    dirs = re.findall(r"vec3f\(([-\d.e]+), ([-\d.e]+), ([-\d.e]+)\)", text)[:12]
    return np.array(dirs, dtype=F)


def eval_bsdf(m, n, v, l):
    """ggx + sheen from bsdf.loft for unit vectors of shape (N, 3); returns BRDF times cosine."""
    nl = np.maximum((n * l).sum(1), 0.0)[:, None]
    nv = np.maximum((n * v).sum(1), 1e-4)[:, None]
    h = v + l
    h = h / np.maximum(np.linalg.norm(h, axis=1, keepdims=True), 1e-6)
    nh = np.clip((n * h).sum(1), 0.0, 1.0)[:, None]
    vh = np.clip((v * h).sum(1), 0.0, 1.0)[:, None]
    f0 = 0.04 * (1.0 - m["metal"]) + m["albedo"] * m["metal"]
    fv = f0 + (1.0 - f0) * (1.0 - nv) ** 5
    fh = f0 + (1.0 - f0) * (1.0 - vh) ** 5
    a2 = np.maximum(m["rough"] ** 2, 0.002) ** 2
    q = (1.0 - nh * nh) + nh * nh * a2
    dv = a2 / (6.283185307 * q * q * np.maximum(nl * np.sqrt(a2 + (1 - a2) * nv * nv) + nv * np.sqrt(a2 + (1 - a2) * nl * nl), 1e-8))
    diffuse = m["albedo"] * (1.0 - m["metal"]) * (1.0 - fv) * (0.318309886 * nl)
    inv_r = 1.0 / np.clip(m["sheen_rough"], 0.02, 1.0)
    charlie = (2.0 + inv_r) * np.maximum(1.0 - nh * nh, 0.0) ** (0.5 * inv_r) * 0.159154943
    cloth = m["sheen"] * (charlie * 0.25 / np.maximum(nl + nv - nl * nv, 1e-6) * nl)
    return (diffuse + fh * dv * nl + cloth) * (nl > 0)


def render(t, shot, width, height, ssaa=1, log=None):
    global WANT_MATERIAL
    sc = Scene(t, shot)
    sc.fit_boxes()
    ns = sc.ns
    w, h = width * ssaa, height * ssaa
    eye, at = np.array(ns["cam_eye"]().c, F), np.array(ns["cam_at"]().c, F)
    fwd = (at - eye) / np.linalg.norm(at - eye)
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    tan = np.tan(0.5 * float(ns["cam_fov"]()))
    px, py = np.meshgrid((np.arange(w, dtype=F) + 0.5) / w * 2 - 1, 1 - (np.arange(h, dtype=F) + 0.5) / h * 2)
    rd = fwd[None] + px.reshape(-1, 1) * right[None] * (tan * w / h) + py.reshape(-1, 1) * up[None] * tan
    rd = (rd / np.linalg.norm(rd, axis=1, keepdims=True)).astype(F)
    sun = np.array(normalize(sc.sun["dir"]).c, F)
    sun_color = np.array(sc.sun["color"].c, F)
    zenith, horizon = np.array(sc.sky["zenith"].c, F), np.array(sc.sky["horizon"].c, F)
    patches = sky_patches()
    out = np.zeros((w * h, 3), F)
    casters = set(re.search(r"find_shadow_map\((.*), size", open(SCENE).read()).group(1).split(", "))

    for s in range(0, w * h, CHUNK):
        d0 = rd[s:s + CHUNK]
        n_rays = len(d0)
        # Primary sphere trace. Every kind checks at L = 1; 0.95 covers float32 slack in the smooth unions.
        tt = np.zeros(n_rays, F)
        hit = np.zeros(n_rays, bool)
        alive = np.arange(n_rays)
        for _ in range(160):
            if len(alive) == 0:
                break
            p = V(*[eye[a] + d0[alive, a] * tt[alive] for a in range(3)])
            d, _ids = sc.distance(p)
            done = d < 0.0006 * tt[alive] + 0.0004
            hit[alive[done]] = True
            tt[alive] += 0.95 * d
            alive = alive[~done & (tt[alive] < 60.0)]
        col = np.stack(ns["heist_sky"](V(d0[:, 0], d0[:, 1], d0[:, 2]), V(*sun)).c, axis=1).astype(F)
        hi = np.nonzero(hit)[0]
        if len(hi):
            pos = eye[None] + d0[hi] * tt[hi, None]
            pv = V(pos[:, 0], pos[:, 1], pos[:, 2])
            _, ids = sc.distance(pv)
            # Tetrahedral gradient.
            e = 0.0012
            nrm = np.zeros_like(pos)
            for k in ((1, -1, -1), (-1, -1, 1), (-1, 1, -1), (1, 1, 1)):
                dk, _ = sc.distance(V(*[pos[:, a] + e * k[a] for a in range(3)]))
                nrm += np.array(k, F)[None] * dk[:, None]
            nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
            m = {key: np.zeros((len(hi), 3), F) for key in ("albedo", "emit", "sheen")}
            m.update({key: np.zeros((len(hi), 1), F) for key in ("rough", "metal", "sheen_rough")})
            WANT_MATERIAL = True
            for k in np.unique(ids):
                sel = np.nonzero(ids == k)[0]
                mat = sc.field(k, pv.take(sel), V(nrm[sel, 0], nrm[sel, 1], nrm[sel, 2]))[1]
                for key in ("albedo", "emit", "sheen"):
                    m[key][sel] = getattr(mat, key).stack(len(sel))
                for key in ("rough", "metal", "sheen_rough"):
                    m[key][sel, 0] = np.broadcast_to(np.asarray(getattr(mat, key), F), (len(sel),))
            WANT_MATERIAL = False
            # Sun visibility: soft sphere-traced shadow over the scene's shadow casters.
            org = pos + nrm * 0.015
            vis = np.ones(len(hi), F)
            ts = np.full(len(hi), 0.02, F)
            alive = np.nonzero((nrm * sun).sum(1) > 0)[0]
            vis[(nrm * sun).sum(1) <= 0] = 0.0
            for _ in range(70):
                if len(alive) == 0:
                    break
                d, _ids = sc.distance(V(*[org[alive, a] + sun[a] * ts[alive] for a in range(3)]), casters)
                vis[alive] = np.minimum(vis[alive], np.clip(10.0 * d / ts[alive], 0.0, 1.0))
                ts[alive] += np.clip(d, 0.012, 0.6)
                alive = alive[(d > 0.001) & (ts[alive] < 16.0)]
            # Ambient occlusion from five taps along the normal.
            occ = np.zeros(len(hi), F)
            for hh, wt in ((0.02, 0.30), (0.06, 0.25), (0.14, 0.20), (0.28, 0.15), (0.5, 0.10)):
                d, _ids = sc.distance(V(*[pos[:, a] + nrm[:, a] * hh for a in range(3)]))
                occ += wt * np.clip((hh - d) / hh, 0.0, 1.0)
            ao = np.clip(1.0 - 1.15 * occ, 0.0, 1.0)[:, None]
            view = -d0[hi]
            # sun_sky: sun, then twelve 4 pi / 12 sr sky patches at exposure 0.85, then emission.
            lit = eval_bsdf(m, nrm, view, np.broadcast_to(sun, pos.shape)) * sun_color[None] * vis[:, None]
            for l in patches:
                dome = horizon + (zenith - horizon) * np.sqrt(max(float(l[1]), 0.0))
                lit += eval_bsdf(m, nrm, view, np.broadcast_to(l, pos.shape)) * dome[None] * (0.85 * 1.0471976 * ao)
            col[hi] = lit + m["emit"]
        out[s:s + n_rays] = col
        if log:
            log(f"t={t} shot={shot}: {min(s + CHUNK, w * h)}/{w * h} rays")
    # loft_aces (Narkowicz fit) and the sRGB transfer.
    x = np.maximum(out, 0.0)
    x = np.clip(x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0)
    x = np.where(x <= 0.0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - 0.055)
    img = x.reshape(h, w, 3)
    if ssaa > 1:
        img = img.reshape(height, ssaa, width, ssaa, 3).mean(axis=(1, 3))
    return (img * 255.0 + 0.5).astype(np.uint8)


# Beat frames from the spec, each on its own camera, plus the toss in mid-flight as the hero close-up.
PANELS = [
    (1.0, 1, "Beat 1  Vault Heist  t = 1.0 s"),
    (3.8, 2, "Beat 2  Mid-Air Vault  t = 3.8 s"),
    (6.8, 3, "Beat 3  Hugging Face Catch  t = 6.8 s"),
    (6.42, 4, "Hero close-up  the toss  t = 6.42 s"),
]


def _panel(job):
    t, shot, width, height, ssaa = job
    return render(t, shot, width, height, ssaa, log=lambda s: print(s, file=sys.stderr, flush=True))


def save(img, path):
    from PIL import Image
    png = os.path.splitext(path)[0] + ".png"
    Image.fromarray(img).save(png)
    if path.endswith(".webp"):
        subprocess.run(["cwebp", "-quiet", "-q", "95", "-m", "6", png, "-o", path], check=True)
        os.remove(png)


def labelled(img, text):
    from PIL import Image, ImageDraw
    im = Image.fromarray(img)
    draw = ImageDraw.Draw(im)
    draw.rectangle([0, 0, 8 + 6.2 * len(text), 16], fill=(12, 14, 18))
    draw.text((4, 2), text, fill=(235, 240, 235))
    return np.asarray(im)


def grid(images, cols):
    rows = [np.concatenate(images[r:r + cols], axis=1) for r in range(0, len(images), cols)]
    return np.concatenate(rows, axis=0)


def cmd_sheet(a):
    width, height = map(int, a.size.split("x"))
    with Pool(a.jobs) as pool:
        imgs = pool.map(_panel, [(t, shot, width, height, a.ssaa) for t, shot, _ in PANELS])
    os.makedirs(a.out, exist_ok=True)
    for (t, shot, label), img in zip(PANELS, imgs):
        save(img, os.path.join(a.out, f"panel_shot{shot}_t{t:.2f}.webp"))
    save(grid([labelled(img, label) for (_, _, label), img in zip(PANELS, imgs)], 2),
         os.path.join(a.out, "robinhood_heist_4beat.webp"))


def cmd_strip(a):
    width, height = map(int, a.size.split("x"))
    times = [0.4, 1.0, 1.9, 2.8, 3.8, 4.9, 6.2, 7.6] if a.shot == 0 else [float(x) for x in a.times.split(",")]
    with Pool(a.jobs) as pool:
        imgs = pool.map(_panel, [(t, a.shot, width, height, a.ssaa) for t in times])
    save(grid([labelled(img, f"t = {t:.2f} s") for t, img in zip(times, imgs)], 4), a.out)


def cmd_still(a):
    width, height = map(int, a.size.split("x"))
    save(render(a.t, a.shot, width, height, a.ssaa, log=lambda s: print(s, file=sys.stderr, flush=True)), a.out)


def cmd_verify(a):
    """Parity with the compiler's CPU twin, deck clearance, and finiteness, as JSON."""
    report = {"slice_parity": [], "deck_clearance_m": {}, "finite": True}
    # One loft-tools graph: a 512 px slice per (plane, time). `slice` on the command line ignores time,
    # so each step sets `sim_time`. The frame is fixed so both sides sample the same pixel centres.
    cases = [(0.0, 0.3), (0.3, 1.0), (0.5, 2.0), (0.5, 3.8), (0.4, 5.6), (0.3, 6.5), (0.2, 6.8), (-1.0, 0.0), (-0.3, 3.8), (0.0, 7.6)]
    res, (u0, u1), (v0, v1) = 512, (-7.0, 7.0), (-2.0, 5.0)
    work = "/tmp/rh_heist_verify"
    os.makedirs(work, exist_ok=True)
    graph = {"scene": SCENE, "out_dir": work, "steps": [
        {"id": f"s{i}", "tool": "slice", "args": {"plane": f"z={z}", "res": res, "set": {"sim_time": t},
                                                    "bounds": [u0, u1, v0, v1], "out": f"s{i}.png"}}
        for i, (z, t) in enumerate(cases)]}
    json.dump(graph, open(os.path.join(work, "graph.json"), "w"))
    subprocess.run([os.path.join(ROOT, "target/lab/loft-tools"), "run", os.path.join(work, "graph.json")],
                   capture_output=True, text=True, check=True)
    steps = {s["id"]: s["metrics"] for s in json.load(open(os.path.join(work, "report.json")))["steps"]}
    us = u0 + (np.arange(res, dtype=np.float64) + 0.5) / res * (u1 - u0)
    vs = v1 - (np.arange(res, dtype=np.float64) + 0.5) / res * (v1 - v0)
    gu, gv = [x.ravel().astype(F) for x in np.meshgrid(us, vs)]
    # slice.rs counts a pixel when the nearest row is within 1.15 pixels of it (fill plus outline).
    reach_m = 1.15 * max((u1 - u0) / res, (v1 - v0) / res)
    worst = 0.0
    for i, (plane_z, t) in enumerate(cases):
        sc = Scene(t, 0)
        mine = {}
        for k, (name, _, _) in enumerate(sc.instances):
            inside = sc.field(k, V(gu, gv, np.full_like(gu, plane_z)))[0] <= reach_m
            mine[name] = mine.get(name, np.zeros(len(gu), bool)) | inside
        theirs = {row["kind"]: row["slice_pixels"] for row in steps[f"s{i}"]["legend"]}
        for name in sorted(set(theirs) | {k for k, m in mine.items() if m.any()}):
            lp, npx = theirs.get(name, 0), int(mine[name].sum())
            err = abs(npx - lp) / max(lp, npx, 1)
            worst = max(worst, err)
            report["slice_parity"].append({"plane": f"z={plane_z}", "t": t, "kind": name, "loft_pixels": lp,
                                           "numpy_pixels": npx, "rel_err": round(err, 4)})
    report["slice_parity_worst_rel_err"] = round(worst, 4)
    # Lowest point of each actor above the deck tops (y = 0) and of the mascot and stack above the podium (y = 0.45).
    xs = np.concatenate([np.arange(-6.5, -1.04, 0.04), np.arange(0.74, 6.5, 0.04)]).astype(F)
    gx, gz = [x.ravel() for x in np.meshgrid(xs, np.arange(-1.6, 3.0, 0.04, dtype=F))]
    px, pz = [x.ravel() for x in np.meshgrid(np.arange(2.18, 3.82, 0.03, dtype=F), np.arange(-0.72, 0.72, 0.03, dtype=F))]
    low = {"Robin": (9.0, 0.0), "Sam": (9.0, 0.0), "GpuStack": (9.0, 0.0), "HugFace_on_podium": (9.0, 0.0), "GpuStack_on_podium": (9.0, 0.0)}
    for t in np.arange(0.0, 8.0001, 0.05):
        sc = Scene(float(t), 0)
        for k, (name, _, _) in enumerate(sc.instances):
            for key, pts in ((name, V(gx, np.zeros_like(gx), gz)), (name + "_on_podium", V(px, np.full_like(px, 0.45), pz))):
                if key in low:
                    d = sc.field(k, pts)[0]
                    report["finite"] &= bool(np.isfinite(d).all())
                    low[key] = min(low[key], (float(np.min(d)), round(float(t), 2)))
    report["deck_clearance_m"] = {k: {"min": round(v[0], 4), "at_t": v[1]} for k, v in low.items()}
    report["no_ground_clipping"] = all(v[0] > 0.0 for v in low.values())
    text = json.dumps(report, indent=2)
    if a.out:
        open(a.out, "w").write(text + "\n")
    print(text)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name, fn in (("sheet", cmd_sheet), ("strip", cmd_strip), ("still", cmd_still), ("verify", cmd_verify)):
        p = sub.add_parser(name)
        p.set_defaults(fn=fn)
        p.add_argument("--out", required=name != "verify")
        if name != "verify":
            p.add_argument("--size", default="640x360")
            p.add_argument("--ssaa", type=int, default=1)
            p.add_argument("--jobs", type=int, default=4)
        if name == "still":
            p.add_argument("--t", type=float, required=True)
        if name in ("still", "strip"):
            p.add_argument("--shot", type=int, default=0)
        if name == "strip":
            p.add_argument("--times", default="")
    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
