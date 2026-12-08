#!/usr/bin/env python3
"""CPU SDF preview + motion audit for scenes/robinhood_gpu_heist (used while the GPU is held).

Geometry, rig, materials, camera and sky are NOT re-authored here: the `fn`, `param`, kind `shape`,
`map` and `union ... with` source of kit.loft + main.loft is translated mechanically to NumPy, so the
preview evaluates the same expressions the Loft scene does. Only the stdlib pieces the scene imports
(sdf::solid primitives, bsdf lobes, integrators::direct::sun_sky's 13-sample loop, core loft_aces)
are mirrored by hand below, line for line from their sources. Differences from the GPU frame:
the ShadowMap + contact shadow is replaced by a soft sun-shadow march, Loft's AO by a 5-tap normal
AO, the Kulla-Conty multiple-scattering GGX term is omitted, and there is no TAA.

  uv run --with numpy --with pillow python scenes/robinhood_gpu_heist/cpu_preview.py sheet OUT.webp
  uv run --with numpy --with pillow python scenes/robinhood_gpu_heist/cpu_preview.py audit OUT.json
"""
import json, math, re, sys, time as _time
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
SOURCES = [HERE / "kit.loft", HERE / "main.loft"]

# ----------------------------------------------------------------------------------------------
# Vector + builtin prelude (Loft semantics, NumPy float32 arrays or Python scalars per component)
# ----------------------------------------------------------------------------------------------
class V:
    __slots__ = ("x", "y", "z")
    def __init__(self, x, y=None, z=None):
        if y is None:
            if isinstance(x, V):
                x, y, z = x.x, x.y, x.z
            else:
                y = z = x
        self.x, self.y, self.z = x, y, z
    def _op(self, o, f):
        if isinstance(o, V):
            return V(f(self.x, o.x), f(self.y, o.y), f(self.z, o.z))
        return V(f(self.x, o), f(self.y, o), f(self.z, o))
    def __add__(s, o): return s._op(o, lambda a, b: a + b)
    def __radd__(s, o): return s._op(o, lambda a, b: b + a)
    def __sub__(s, o): return s._op(o, lambda a, b: a - b)
    def __rsub__(s, o): return s._op(o, lambda a, b: b - a)
    def __mul__(s, o): return s._op(o, lambda a, b: a * b)
    def __rmul__(s, o): return s._op(o, lambda a, b: b * a)
    def __truediv__(s, o): return s._op(o, lambda a, b: a / b)
    def __neg__(s): return V(-s.x, -s.y, -s.z)
    def take(s, m):
        return V(*[c[m] if isinstance(c, np.ndarray) and c.ndim else c for c in (s.x, s.y, s.z)])
    def arr(s, n):
        return np.stack([np.broadcast_to(np.asarray(c, np.float32), (n,)) for c in (s.x, s.y, s.z)], -1)

def _map(f, a):
    return V(f(a.x), f(a.y), f(a.z)) if isinstance(a, V) else f(a)

def _abs(a): return _map(np.abs, a)
def _min(a, b):
    if isinstance(a, V) or isinstance(b, V):
        a, b = V(a), V(b); return V(np.minimum(a.x, b.x), np.minimum(a.y, b.y), np.minimum(a.z, b.z))
    return np.minimum(a, b)
def _max(a, b):
    if isinstance(a, V) or isinstance(b, V):
        a, b = V(a), V(b); return V(np.maximum(a.x, b.x), np.maximum(a.y, b.y), np.maximum(a.z, b.z))
    return np.maximum(a, b)
def _pow(a, b): return np.power(a, b)
def clamp(x, lo, hi): return _min(_max(x, lo), hi)
def mix(a, b, t): return a + (b - a) * t
def smoothstep(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
def step(e, x):
    r = np.where(np.asarray(x) >= np.asarray(e), 1.0, 0.0).astype(np.float32)
    return r if r.ndim else float(r)
def sin(a): return _map(np.sin, a)
def cos(a): return _map(np.cos, a)
def sqrt(a): return _map(np.sqrt, a)
def exp(a): return _map(np.exp, a)
def floor(a): return _map(np.floor, a)
def fract(a): return _map(lambda c: c - np.floor(c), a)
def atan2(a, b): return np.arctan2(a, b)
def length(v): return np.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
def dot(a, b): return a.x * b.x + a.y * b.y + a.z * b.z
def cross(a, b): return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
def normalize(v): return v / length(v)
def rgb(a): return V(a)
def coords(p): return p
def f32(a): return a
def dir(v): return normalize(v)
def select(f, t, c):
    if isinstance(f, V) or isinstance(t, V):
        f, t = V(f), V(t)
        return V(np.where(c, t.x, f.x), np.where(c, t.y, f.y), np.where(c, t.z, f.z))
    return np.where(c, t, f) if isinstance(c, np.ndarray) else (t if c else f)

# stdlib::sdf::solid (mirrored from stdlib/sdf/solid.loft)
def sphere(v, r): return length(v) - r
def smin(a, b, k):
    h = _max(k - _abs(a - b), 0.0) / k
    return _min(a, b) - h * h * k * 0.25
def smax(a, b, k): return -smin(-a, -b, k)
def box_sdf(v, half):
    q = _abs(v) - half
    return length(_max(q, V(0.0))) + _min(_max(q.x, _max(q.y, q.z)), 0.0)
def round_box(v, half, r): return box_sdf(v, half - V(r)) - r
def ellipsoid(v, r): return (length(v / r) - 1.0) * min(float(np.min(r.x)), float(np.min(r.y)), float(np.min(r.z)))
def capsule(p, a, b, r):
    pa, ba = p - a, b - a
    h = clamp(dot(pa, ba) / _max(dot(ba, ba), 1e-12), 0.0, 1.0)
    return length(pa - ba * h) - r
def round_cone(p, a, b, ra, rb):
    ba = b - a
    ln = float(length(ba)); delta = ra - rb; pa = p - a
    if ln <= abs(delta):
        return length(pa) - ra if delta >= 0 else length(p - b) - rb
    span = max(ln, 1e-6); axis = ba / span
    y = dot(pa, axis); rho = length(pa - axis * y)
    s = delta / span; c = math.sqrt((1 - s) * (1 + s))
    station = np.clip(y - rho * s / max(c, 1e-6), 0, ln)
    return length(pa - axis * station) - (ra - s * station)

# stdlib::materials::bsdf lobes as a parameter record (evaluated by `shade` below)
class Mat:
    """Sum of lobes: each lobe sets its own fields; `+` takes whichever side set a field (emit adds)."""
    DEF = dict(albedo=None, rough=0.5, metal=0.0, emit=None, coat=0.0, coat_rough=0.1, sheen=None, sheen_rough=0.5, sss=None)
    def __init__(self, **k):
        self.set = dict(k)
    def __getattr__(self, f):
        if f == "set": raise AttributeError(f)
        return self.set.get(f, Mat.DEF[f])
    def __add__(self, o):
        m = Mat(**self.set)
        for f, v in o.set.items():
            m.set[f] = m.set[f] + v if (f == "emit" and f in m.set) else v
        return m
def ggx(c, r, m): return Mat(albedo=c, rough=r, metal=m)
def lambert(c): return Mat(albedo=c, rough=1.0)
def coat(w, r): return Mat(coat=w, coat_rough=r)
def sheen(c, r): return Mat(sheen=c, sheen_rough=r)
def sss(c, r): return Mat(sss=c * float(np.clip(r * 4.0, 0.0, 1.0)))
def emit_lobe(c): return Mat(emit=c)

class MAP:
    """Loft `map` stages applied to the query point (crates/loft-emit + stdlib/core/prelude.wgsl)."""
    def __init__(self, src, stages):
        p = src
        for op, args in stages:
            if op == "translate":
                p = p + args[0]
            elif op == "mirror_x":
                p = V(np.abs(p.x), p.y, p.z)
            else:
                a = args[0]; s, c = math.sin(float(a)), math.cos(float(a))
                if op == "rot_x": p = V(p.x, c * p.y + s * p.z, c * p.z - s * p.y)
                elif op == "rot_y": p = V(c * p.x + s * p.z, p.y, c * p.z - s * p.x)
                elif op == "rot_z": p = V(c * p.x + s * p.y, c * p.y - s * p.x, p.z)
        self.p = p
    def pt(self, x, y, z): return V(x, y, z)

def UNION(k, members):
    ds = [d for d, _ in members]
    d = ds[0]
    for e in ds[1:]:
        d = smin(d, e, k)
    return d, ds, [m for _, m in members]

# ----------------------------------------------------------------------------------------------
# Loft -> Python translator (the scene keeps one statement per line for exactly this purpose)
# ----------------------------------------------------------------------------------------------
def strip_comments(src):
    return "\n".join(l.split("#", 1)[0].rstrip() for l in src.splitlines())

def match_close(s, i, o="{", c="}"):
    d = 0
    for j in range(i, len(s)):
        if s[j] == o: d += 1
        elif s[j] == c:
            d -= 1
            if d == 0: return j
    raise ValueError("unbalanced " + s[i:i + 60])

def split_top(s, sep=","):
    out, d, cur = [], 0, ""
    for ch in s:
        if ch in "([{": d += 1
        elif ch in ")]}": d -= 1
        if ch == sep and d == 0:
            out.append(cur); cur = ""
        else:
            cur += ch
    if cur.strip(): out.append(cur)
    return out

def tr_if(e):
    m = re.search(r"\bif\b", e)
    if not m: return e
    i = m.start(); b = e.index("{", i)
    cond = e[i + 2:b]; be = match_close(e, b)
    a = e[b + 1:be]
    rest = e[be + 1:].lstrip()
    assert rest.startswith("else"), e
    rest = rest[4:].lstrip()
    if rest.startswith("if"):
        tail = tr_if(rest); return e[:i] + "((%s) _IF_ (%s) _ELSE_ (%s))" % (tr(a, 0), tr(cond, 0), tail)
    b2 = rest.index("{"); be2 = match_close(rest, b2)
    # Python's own if/else are written as _IF_/_ELSE_ markers so the recursion only sees Loft `if`.
    out = e[:i] + "((%s) _IF_ (%s) _ELSE_ (%s))" % (tr(a, 0), tr(cond, 0), tr(rest[b2 + 1:be2], 0)) + rest[be2 + 1:]
    return tr_if(out)

def tr(e, top=1):
    e = e.strip()
    if re.search(r"\bif\b", e): e = tr_if(e)
    e = e.replace("@World", "")
    e = re.sub(r"(?<![\w.])(\d+(?:\.\d+)?)deg\b", lambda m: "(%s*0.017453292519943295)" % m.group(1), e)
    e = re.sub(r"(?<![\w.])(\d+(?:\.\d+)?)(m|s|rad)\b", r"\1", e)
    e = e.replace("[", "V(").replace("]", ")").replace("&&", " and ").replace("||", " or ")
    e = re.sub(r"\b(min|max|abs|pow)\(", r"_\1(", e)
    e = re.sub(r"\btrue\b", "True", e); e = re.sub(r"\bfalse\b", "False", e)
    return e.replace("_IF_", "if").replace("_ELSE_", "else") if top else e

def statements(body):
    out, d, cur = [], 0, ""
    for ch in body:
        if ch in "([{": d += 1
        elif ch in ")]}": d -= 1
        if ch == "\n" and d == 0:
            if cur.strip(): out.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

def tr_body(body, ind="    "):
    lines = []
    for st in statements(body):
        if st.startswith("let "):
            name, expr = st[4:].split("=", 1)
            lines.append("%s%s = %s" % (ind, name.strip(), tr(expr)))
        elif st.startswith("map "):
            name, rhs = st[4:].split("=", 1)
            parts = [x.strip() for x in rhs.split("|>")]
            stages = []
            for sp in parts[1:]:
                m = re.match(r"(\w+)\s*(?:\((.*)\))?$", sp, re.S)
                op = "translate" if m.group(1) == "move" else m.group(1)
                args = [tr(a) for a in split_top(m.group(2) or "")]
                stages.append("(%r, (%s,))" % (op, ", ".join(args)) if args else "(%r, ())" % op)
            lines.append("%s%s = MAP(%s, [%s])" % (ind, name.strip(), tr(parts[0]), ", ".join(stages)))
        elif re.match(r"union\s*\(", st):
            k = st[st.index("(") + 1:st.index(")")]
            inner = st[st.index("{") + 1:st.rindex("}")]
            mem = []
            for ln in statements(inner):
                d, m = ln.split(" with ", 1)
                mem.append("(%s, lambda: %s)" % (tr(d), tr(m)))
            lines.append("%sreturn UNION(%s, [%s])" % (ind, tr(k), ", ".join(mem)))
        else:
            lines.append("%sreturn %s" % (ind, tr(st)))
    return "\n".join(lines)

def translate(srcs):
    py, params, kinds, meta = [], {}, [], {}
    for path in srcs:
        s = strip_comments(path.read_text()) + "\n"
        i = 0
        while i < len(s):
            m = re.compile(r"(?m)^(pub\s+)?(param|fn|kind|camera|build|schedule|use)\b").search(s, i)
            if not m: break
            kw = m.group(2); start = m.end()
            if kw == "use":
                i = s.index("\n", start) if "\n" in s[start:] else len(s); continue
            if kw == "param":
                line = s[start:s.index("\n", start)]
                pm = re.match(r"\s*(\w+)\s*:\s*\w+\s*=\s*([-\d.]+)\s+in\s+([-\d.]+)\.\.([-\d.]+)", line)
                params[pm.group(1)] = float(pm.group(2)); i = start + len(line); continue
            if kw == "fn":
                hm = re.compile(r"\s*(\w+)\s*\((.*?)\)\s*->\s*\w+\s*").match(s, start)
                name, args = hm.group(1), hm.group(2)
                argn = [a.split(":")[0].strip() for a in split_top(args)]
                j = hm.end()
                if s[j] == "=":
                    e = s.index("\n", j); body = s[j + 1:e]
                    while body.count("(") > body.count(")") or body.count("{") > body.count("}"):
                        e2 = s.index("\n", e + 1); body = s[j + 1:e2]; e = e2
                    py.append("def %s(%s):\n    return %s\n" % (name, ", ".join(argn), tr(body)))
                    i = e
                else:
                    be = match_close(s, j)
                    py.append("def %s(%s):\n%s\n" % (name, ", ".join(argn), tr_body(s[j + 1:be])))
                    i = be + 1
                continue
            b = s.index("{", start); be = match_close(s, b); blk = s[b + 1:be]
            if kw == "kind":
                name = re.match(r"\s*(\w+)", s[start:]).group(1)
                sm = re.search(r"shape\s*\(\s*q\s*,\s*n\s*\)\s*\{", blk)
                if sm:
                    se = match_close(blk, sm.end() - 1)
                    py.append("def shape_%s(q, n):\n%s\n" % (name, tr_body(blk[sm.end():se])))
                    bm = re.search(r"if high \{ \[(.*?)\]@World \} else \{ \[(.*?)\]@World \}", blk)
                    hi = [float(x) for x in bm.group(1).split(",")]; lo = [float(x) for x in bm.group(2).split(",")]
                    kinds.append((name, lo, hi))
            elif kw == "camera":
                meta["fov"] = float(re.search(r"fov:\s*([\d.]+)deg", blk).group(1)) * math.pi / 180
            elif kw == "build":
                sm = re.search(r"emit Sun\(dir: dir\(\[(.*?)\]@World\), color: \[(.*?)\]\)", blk)
                meta["sun_dir"] = [float(x) for x in sm.group(1).split(",")]
                meta["sun_color"] = [float(x) for x in sm.group(2).split(",")]
                km = re.search(r"emit Sky\(zenith: \[(.*?)\], horizon: \[(.*?)\]\)", blk)
                meta["zenith"] = [float(x) for x in km.group(1).split(",")]
                meta["horizon"] = [float(x) for x in km.group(2).split(",")]
            elif kw == "schedule":
                sm = re.search(r"shade_tiles\(.*?sun: \[(.*?)\]", blk)
                if sm: meta["shade_sun"] = [float(x) for x in sm.group(1).split(",")]
            i = be + 1
    return "\n".join(py), params, kinds, meta

PY, PARAMS, KINDS, META = translate(SOURCES)
NS = dict(globals())
NS.update(PARAMS); NS["time"] = 0.0
exec(compile(PY, "<loft-translated>", "exec"), NS)
assert META["sun_dir"] == META["shade_sun"], "Sun row and shade_tiles sun disagree"

def set_frame(t, shot=0.0):
    NS["sim_time"] = float(t); NS["shot"] = float(shot); NS["time"] = float(t)

# Python-side culling only: the same world bound spheres the kinds `max` every member with.
def kind_bound(name, P):
    f = NS; t = f["now"]()
    if name == "Robin": return sphere(P - f["rb_root"](t), 1.30)
    if name == "Sam": return sphere(P - f["sam_root"](t), 1.25)
    if name == "HuggingFace": return sphere(P - (f["hf_root"](t) + V(0.0, 0.35, 0.0)), 1.0)
    if name == "Blades": return sphere(P - f["blade_center"](t), 0.30)
    lo, hi = next((k[1], k[2]) for k in KINDS if k[0] == name)
    c = V(*[(a + b) / 2 for a, b in zip(lo, hi)]); h = V(*[(b - a) / 2 for a, b in zip(lo, hi)])
    return box_sdf(P - c, h)

NDUMMY = V(0.0, 1.0, 0.0)

def scene(P, want_kind=False):
    n = P.x.shape[0]
    best = np.full(n, 1e9, np.float32); kid = np.zeros(n, np.int32)
    for ki, (name, _, _) in enumerate(KINDS):
        db = np.asarray(kind_bound(name, P), np.float32)
        near = db < 0.06
        d = db.copy()
        if near.any():
            d[near] = NS["shape_" + name](P.take(near), NDUMMY)[0]
        upd = d < best
        best = np.where(upd, d, best); kid = np.where(upd, ki, kid)
    return (best, kid) if want_kind else best

def materials(P, N, kid):
    n = P.x.shape[0]
    out = {k: np.zeros((n, 3), np.float32) for k in ("albedo", "emit", "sheen", "sss")}
    for k in ("rough", "metal", "coat", "coat_rough", "sheen_rough"):
        out[k] = np.zeros(n, np.float32)
    for ki, (name, _, _) in enumerate(KINDS):
        m = kid == ki
        if not m.any(): continue
        Ps, Ns = P.take(m), N.take(m); ns = int(m.sum())
        _, ds, mats = NS["shape_" + name](Ps, Ns)
        D = np.stack([np.broadcast_to(np.asarray(d, np.float32), (ns,)) for d in ds], -1)
        sel = np.argmin(D, -1)
        idx = np.nonzero(m)[0]
        for j, mf in enumerate(mats):
            mj = sel == j
            if not mj.any(): continue
            mat = mf(); rows = idx[mj]
            def put(key, val, vec):
                if val is None: return
                if vec:
                    out[key][rows] = V(val).arr(ns)[mj]
                else:
                    out[key][rows] = np.broadcast_to(np.asarray(val, np.float32), (ns,))[mj]
            put("albedo", mat.albedo, True); put("emit", mat.emit, True); put("sheen", mat.sheen, True)
            put("sss", mat.sss, True); put("rough", mat.rough, False); put("metal", mat.metal, False)
            put("coat", mat.coat, False); put("coat_rough", mat.coat_rough, False); put("sheen_rough", mat.sheen_rough, False)
    return out

# ----------------------------------------------------------------------------------------------
# Shading: stdlib::integrators::direct::sun_sky (emission + sun + 12 Fibonacci sky patches)
# ----------------------------------------------------------------------------------------------
GA = 2.399963229728653
PATCH = np.array([[math.sqrt(1 - (1 - (2 * i + 1) / 12) ** 2) * math.cos(i * GA), 1 - (2 * i + 1) / 12,
                   math.sqrt(1 - (1 - (2 * i + 1) / 12) ** 2) * math.sin(i * GA)] for i in range(12)], np.float32)

def sky_dome(d):
    zen = np.array(META["zenith"], np.float32); hor = np.array(META["horizon"], np.float32)
    up = np.clip(d[..., 1:2], -1, 1)
    return hor + (zen - hor) * np.sqrt(np.maximum(up, 0.0))   # has_sky(): Sky row emitted

def ggx_dv(nh, nv, nl, rough):
    a = np.maximum(rough * rough, 0.002); a2 = a * a
    q = (1 - nh * nh) + nh * nh * a2
    gv = nl * np.sqrt(a2 + (1 - a2) * nv * nv); gl = nv * np.sqrt(a2 + (1 - a2) * nl * nl)
    return a2 / (6.283185307 * q * q * np.maximum(gv + gl, 1e-8))

def fres(f0, mu): return f0 + (1 - f0) * (1 - np.clip(mu, 0, 1))[..., None] ** 5

def eval_bsdf(M, n, v, l):
    nl = np.maximum((n * l).sum(-1), 0); nv = np.maximum((n * v).sum(-1), 0)
    h = v + l; h /= np.maximum(np.linalg.norm(h, axis=-1, keepdims=True), 1e-8)
    nh = np.clip((n * h).sum(-1), 0, 1); vh = np.clip((v * h).sum(-1), 0, 1)
    f0 = 0.04 + (M["albedo"] - 0.04) * M["metal"][:, None]
    spec = fres(f0, vh) * (ggx_dv(nh, nv, nl, M["rough"]) * nl)[:, None]
    diff = M["albedo"] * (1 - M["metal"])[:, None] * (1 - fres(f0, nv)) * (0.318309886 * nl)[:, None]
    base = (diff + spec) * ((nl > 0) & (nv > 0))[:, None]
    cs = fres(np.float32(0.04), vh)[:, 0] * ggx_dv(nh, nv, nl, M["coat_rough"]) * nl * ((nl > 0) & (nv > 0))
    w = M["sss"].max(-1) > 0
    wrap = np.maximum((n * l).sum(-1) + 0.48, 0) / (1.48 * 1.48)
    sssv = M["sss"] * (0.31830988 * wrap)[:, None] * w[:, None]
    inv_r = 1 / np.clip(M["sheen_rough"], 0.02, 1)
    dsh = (2 + inv_r) * np.power(np.maximum(1 - nh * nh, 0), 0.5 * inv_r) * 0.159154943
    sh = M["sheen"] * (dsh * 0.25 / np.maximum(nl + nv - nl * nv, 1e-6) * nl * ((nl > 0) & (nv > 0)))[:, None]
    return base * (1 - 0.04 * M["coat"])[:, None] + (M["coat"] * cs)[:, None] + sssv + sh

def soft_shadow(P, sun):
    n = P.shape[0]; res = np.ones(n, np.float32); t = np.full(n, 0.02, np.float32)
    act = np.arange(n)
    for _ in range(72):
        if act.size == 0: break
        Q = P[act] + sun * t[act, None]
        d = scene(V(Q[:, 0], Q[:, 1], Q[:, 2]))
        res[act] = np.minimum(res[act], np.clip(14.0 * d / t[act], 0, 1))
        t[act] += np.clip(d, 0.01, 0.6)
        keep = (res[act] > 0.005) & (t[act] < 14.0)
        act = act[keep]
    return res * res * (3 - 2 * res)

def ambient_occ(P, N):
    occ = np.zeros(P.shape[0], np.float32); w = 1.0
    for i in range(5):
        h = 0.02 + 0.07 * i
        Q = P + N * h
        d = scene(V(Q[:, 0], Q[:, 1], Q[:, 2]))
        occ += (h - np.minimum(d, h)) * w; w *= 0.7
    return np.clip(1 - 2.2 * occ, 0.0, 1.0)

def aces(x): return np.clip((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0, 1)
def srgb(c): return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(np.maximum(c, 0), 1 / 2.4) - 0.055)

def shade_rays(E, rd, sun, sunc):
    n = rd.shape[0]; tt = np.zeros(n, np.float32); hit = np.zeros(n, bool)
    act = np.arange(n)
    for _ in range(320):
        if act.size == 0: break
        Q = E + rd[act] * tt[act, None]
        d = scene(V(Q[:, 0], Q[:, 1], Q[:, 2]))
        done = d < 0.0006 * np.maximum(tt[act], 1.0)
        hit[act[done]] = True
        tt[act] += d * 0.6                      # derived L is up to 2.41 (Courtyard): under-step like the GPU march
        act = act[(~done) & (tt[act] < 40.0)]
    bg = NS["heist_sky"](V(rd[:, 0], rd[:, 1], rd[:, 2]), V(*sun)).arr(n)
    col = bg.copy()
    hi = np.nonzero(hit)[0]
    if hi.size:
        P = E + rd[hi] * tt[hi, None]
        e = 0.0012
        k = np.array([[1, -1, -1], [-1, -1, 1], [-1, 1, -1], [1, 1, 1]], np.float32)
        Nn = np.zeros_like(P)
        for kk in k:
            Q = P + kk * e
            Nn += kk * scene(V(Q[:, 0], Q[:, 1], Q[:, 2]))[:, None]
        Nn /= np.maximum(np.linalg.norm(Nn, axis=-1, keepdims=True), 1e-8)
        _, kid = scene(V(P[:, 0], P[:, 1], P[:, 2]), True)
        M = materials(V(P[:, 0], P[:, 1], P[:, 2]), V(Nn[:, 0], Nn[:, 1], Nn[:, 2]), kid)
        v = -rd[hi]
        vn = (Nn * v).sum(-1, keepdims=True)
        v = np.where(vn < 0.08, v + Nn * (0.08 - vn), v); v /= np.linalg.norm(v, axis=-1, keepdims=True)
        Po = P + Nn * 0.004
        shad = soft_shadow(Po, sun); ao = ambient_occ(P, Nn)
        c = M["emit"] + eval_bsdf(M, Nn, v, np.broadcast_to(sun, P.shape)) * (sunc * shad[:, None])
        for d in PATCH:
            l = np.broadcast_to(d, P.shape)
            c += eval_bsdf(M, Nn, v, l) * (sky_dome(d[None])[0] * (0.85 * 1.0471976))[None] * ao[:, None]
        col[hi] = c
    return col, int(hit.sum())

def render(t, w, h, shot=0.0, ss=1):
    set_frame(t, shot)
    eye = NS["cam_eye"](); at = NS["cam_at"]()
    E = np.array([eye.x, eye.y, eye.z], np.float32); A = np.array([at.x, at.y, at.z], np.float32)
    fwd = (A - E) / np.linalg.norm(A - E)
    right = np.cross(fwd, [0, 1, 0]); right /= np.linalg.norm(right); up = np.cross(right, fwd)
    W, H = w * ss, h * ss; ty = math.tan(0.5 * META["fov"]); tx = ty * W / H
    xs = ((np.arange(W) + 0.5) / W * 2 - 1) * tx; ys = (1 - (np.arange(H) + 0.5) / H * 2) * ty
    X, Y = np.meshgrid(xs, ys)
    rd = fwd + X[..., None] * right + Y[..., None] * up
    rd = (rd / np.linalg.norm(rd, axis=-1, keepdims=True)).reshape(-1, 3).astype(np.float32)
    sun = np.array(META["sun_dir"], np.float32); sun /= np.linalg.norm(sun)
    sunc = np.array(META["sun_color"], np.float32)
    n = rd.shape[0]; col = np.zeros((n, 3), np.float32); hits = 0
    for c0 in range(0, n, 120000):              # ray chunks keep peak RSS low under host memory pressure
        c1 = min(n, c0 + 120000)
        col[c0:c1], h_ = shade_rays(E, rd[c0:c1], sun, sunc); hits += h_
    img = srgb(aces(col)).reshape(H, W, 3)
    if ss > 1:
        img = img.reshape(h, ss, w, ss, 3).mean((1, 3))
    return img, {"hit_frac": hits / n, "eye": [float(x) for x in E], "at": [float(x) for x in A]}

# ----------------------------------------------------------------------------------------------
# Motion audit: NaN sweep + ground clipping over all 192 frames
# ----------------------------------------------------------------------------------------------
CHAR = {"Robin": "rb_root", "Sam": "sam_root", "HuggingFace": "hf_root"}

def audit(fps=24, dur=8.0):
    rng = np.random.default_rng(7)
    worst = {k: (0.0, 0.0) for k in CHAR}; nan_frames = []
    g = np.linspace(-1.2, 1.2, 161, dtype=np.float32)   # 1.5 cm ground probe spacing
    GX, GZ = np.meshgrid(g, g)
    for i in range(int(fps * dur)):
        t = i / fps; set_frame(t)
        # NaN sweep: every rig/prop function plus all kinds at 4096 random points around the action.
        rig = [NS[f](t) for f in ("rb_root", "sam_root", "hf_root", "blade_center", "rope_end", "rb_carry_world")]
        P = V(*[rng.uniform(lo, hi, 4096).astype(np.float32) for lo, hi in ((-6.5, 6.5), (-0.5, 3.5), (-2.5, 1.5))])
        d = scene(P)
        vals = [c for r in rig for c in (r.x, r.y, r.z)] + [float(NS[f](t)) for f in ("rb_yaw", "rb_pitch", "sam_yaw", "hf_yaw", "blade_yaw")]
        if not (np.all(np.isfinite(vals)) and np.all(np.isfinite(d))): nan_frames.append(t)
        # Ground clipping: each character's own field on the deck (y = -0.003) or podium top (y = 0.297).
        for name, rootf in CHAR.items():
            r = NS[rootf](t)
            X = GX + float(r.x); Z = GZ + float(r.z)
            on_deck = (np.abs(X) > 0.95) & (X > -6.7) & (X < 6.7) & (Z > -2.9) & (Z < 1.55)
            pod = (X - 3.0) ** 2 + (Z - 0.05) ** 2 < 0.53 ** 2
            Y = np.where(pod, 0.297, -0.003).astype(np.float32)
            m = (on_deck).ravel()
            if not m.any(): continue
            Q = V(X.ravel()[m].astype(np.float32), Y.ravel()[m], Z.ravel()[m].astype(np.float32))
            dd = np.asarray(NS["shape_" + name](Q, NDUMMY)[0])
            pen = float(max(0.0, -dd.min()))
            if pen > worst[name][0]: worst[name] = (pen, t)
    return {"frames": int(fps * dur), "nan_frames": nan_frames,
            "max_ground_penetration_m": {k: round(v[0], 4) for k, v in worst.items()},
            "worst_penetration_time_s": {k: round(v[1], 3) for k, v in worst.items()}}

# ----------------------------------------------------------------------------------------------
PANELS = [(1.0, 0.0, "Beat 1 - Vault Heist  t=1.0s"), (3.8, 0.0, "Beat 2 - Mid-Air Rope Vault  t=3.8s"),
          (6.8, 0.0, "Beat 3 - Hugging Face Catch  t=6.8s"), (5.75, 1.0, "Hero close-up - the hand-off  t=5.75s")]

def sheet(out, w=800, h=450, ss=1, panels=PANELS):
    from PIL import Image, ImageDraw, ImageFont
    tiles, info = [], []
    for t, shot, label in panels:
        t0 = _time.time()
        img, meta = render(t, w, h, shot, ss)
        meta.update({"t": t, "shot": shot, "label": label, "seconds": round(_time.time() - t0, 1)})
        print(json.dumps(meta), flush=True); info.append(meta)
        tile = Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8))
        dr = ImageDraw.Draw(tile)
        try: font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", max(14, h // 26))
        except Exception: font = ImageFont.load_default()
        dr.rectangle([0, 0, w, h // 16 + 8], fill=(0, 0, 0))
        dr.text((10, 4), label, fill=(240, 240, 240), font=font)
        tiles.append(tile)
    cols = 2 if len(tiles) > 1 else 1; rows = (len(tiles) + cols - 1) // cols
    S = Image.new("RGB", (w * cols, h * rows))
    for i, tl in enumerate(tiles): S.paste(tl, ((i % cols) * w, (i // cols) * h))
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    if str(out).endswith(".webp"): S.save(out, "WEBP", quality=95, method=6)
    else: S.save(out)
    return info

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "sheet":
        w, h, ss = (int(x) for x in (sys.argv[3:6] if len(sys.argv) > 5 else (800, 450, 1)))
        info = sheet(sys.argv[2], w, h, ss)
        Path(sys.argv[2] + ".json").write_text(json.dumps(info, indent=1))
    elif cmd == "frame":
        from PIL import Image
        t, shot, w, h = float(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
        img, meta = render(t, w, h, shot)
        Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).save(sys.argv[2]); print(meta)
    elif cmd == "audit":
        r = audit(); print(json.dumps(r, indent=1)); Path(sys.argv[2]).write_text(json.dumps(r, indent=1))
    elif cmd == "dump":
        print(PY)
