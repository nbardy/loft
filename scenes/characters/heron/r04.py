"""r04: a frame-time ablation. r03 cost 340 to 370 ms per tile (r02: 57 ms). One pose (S1 verdict, side), twelve module copies
that each remove or replace one suspect, so the sheet's per-tile frame time says which part costs what."""
import re, sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen import *

def fn_span(src, name):
    i = src.index(f"fn {name}(")
    j = src.index("{", src.index(")", i))
    depth, k = 0, j
    while True:
        depth += src[k] == "{"
        depth -= src[k] == "}"
        k += 1
        if depth == 0:
            return i, k

def swap(src, name, new):
    i, k = fn_span(src, name)
    return src[:i] + new + src[k:]

base = (HERE / "heron.loft").read_text()
V = {}
V["a_control"] = (base, "control: the current module (r03 plus torn hem and tears)")
V["b_flat_material"] = (re.sub(r"material\(p, n\) \{\n    let c = mix\(clay_color.*?\n    lambert\(c\) \+ sheen\(c \* \(0\.30 \* tex\), 0\.55\)\n  \}", "material(p, n) = lambert([0.5, 0.46, 0.42])", base, flags=re.S, count=1), "material replaced by one constant colour")
V["c_solid_tabard"] = (swap(base, "tabard_d", "fn tabard_d(f: rgb, h: Heron) -> f {\n  let tp = [f.x, f.y, f.z * h.squeeze]\n  let cone = rc(tp, [-0.026 * h.sweep, 0.080, 0.0], [-0.002, 0.285, 0.0], 0.034 + 0.008 * h.sweep, 0.029)\n  let sh = el(tp, [-0.004, 0.292, 0.0], [0.040, 0.034, 0.030])\n  max(smin(cone, sh, 0.02), 0.100 - f.y)\n}"), "tabard solid: no shell, slots, tears, torn hem")
V["d_no_weights"] = (swap(base, "weights_d", "fn weights_d(f: rgb, h: Heron) -> f = 1.0"), "no lead weights")
V["e_no_bell"] = (swap(base, "bell_d", "fn bell_d(f: rgb) -> f = 1.0"), "no bell")
V["f_no_stole"] = (swap(base, "stole_d", "fn stole_d(f: rgb, h: Heron) -> f = 1.0"), "no stole")
V["g_no_body"] = (swap(base, "body_d", "fn body_d(f: rgb, h: Heron) -> f = 1.0"), "no body or wing")
V["h_plain_hem"] = (base.replace("0.088 + 0.010 * (1.0 - abs(sin(q.z * 46.0 + q.x * 28.0))) + 0.016 * (1.0 - abs(sin(q.z * 19.0 + q.x * 13.0 + 1.3)))", "0.100").replace("  let tear = max((0.94 - sin(f.z * 53.0 + f.x * 31.0)) * 0.02, f.y - 0.150)", "  let tear = 1.0"), "straight hem, no tears")
V["i_bare_costume"] = (V["g_no_body"][0].replace("fn weights_d(f: rgb, h: Heron) -> f {", "fn weights_old(f: rgb, h: Heron) -> f {").replace("fn bell_d(f: rgb) -> f {", "fn bell_old(f: rgb) -> f {").replace("fn stole_d(f: rgb, h: Heron) -> f {", "fn stole_old(f: rgb, h: Heron) -> f {") + "\nfn weights_d(f: rgb, h: Heron) -> f = 1.0\nfn bell_d(f: rgb) -> f = 1.0\nfn stole_d(f: rgb, h: Heron) -> f = 1.0\n", "no body, weights, bell, stole")
# j: weights as ten literal spheres (S1 parameters: sweep 0.6, squeeze 0.8), no trig and no hem_y call
import math
pts = []
for i in range(10):
    th = 0.6283 * i + 0.31
    cx = -0.026 * 0.6 * (1 - 0.0) - 0.0  # tab_cx(0.088) ~ -0.0156 + 0.0008
    r = 0.034 + 0.008 * 0.6 - 0.0
    pts.append((cx + r * math.cos(th), r * math.sin(th) / 0.8))
wsrc = "fn weights_d(f: rgb, h: Heron) -> f {\n  var d = 1.0\n" + "".join(f"  d = min(d, length(f - [{x:.4f}, 0.092, {z:.4f}]) - 0.0048)\n" for x, z in pts) + "  d\n}"
V["j_literal_weights"] = (swap(base, "weights_d", wsrc), "weights as ten literal spheres")
V["k_bell_cord_only"] = (swap(base, "bell_d", "fn bell_d(f: rgb) -> f {\n  let cord = rc(f, [0.012, 0.092, 0.050], [0.012, -0.118, 0.075], 0.0016, 0.0016)\n  let body = rc(f, [0.012, -0.121, 0.075], [0.012, -0.153, 0.075], 0.0050, 0.0125)\n  min(cord, body)\n}"), "bell without its lip torus")
cheap = '''fn paint_color(h: Heron, p: p3@World, tex: f) -> rgb {
  let f = coords(inv(h.pose) * p)
  let dt = tabard_d(f, h) - 0.003
  let db = body_d(f, h)
  var c = [0.60, 0.62, 0.60]
  c = select(c, [0.11, 0.12, 0.13], dt < db && dt < 0.004)
  c = select(c, [0.20, 0.26, 0.31], db < dt && db < 0.004 && f.y < 0.285)
  c = select(c, [0.34, 0.07, 0.06], f.x > 0.015 && abs(f.z - 0.030) < 0.009 && f.y > 0.10 && f.y < 0.295)
  c = select(c, [0.30, 0.28, 0.11], f.y < 0.15 && length([f.x, f.z]) < 0.05 && dt > 0.01)
  select(c, [0.45, 0.27, 0.10], f.y < 0.095 && f.z > 0.04)
}'''
V["m_cheap_paint"] = (swap(base, "paint_color", cheap), "paint by two distances plus position rules")
args = dict(rise=0.13, curl=1.2, stoop=0.7, pitch="1.2rad", sweep=0.6, squeeze=0.8, cowl=0.9, head=0.0, paint=1.0)
scenes = {}
out = HERE / "rounds" / "r04"
for i, (k, (src, what)) in enumerate(V.items()):
    mod = f"heron_{k}"
    t = scene(f"{k[0]} {what}", "r03/u00_S1_verdict_side", "side", args, dist=0.80, target_y=0.33)
    scenes[f"v{i:02d}_{k}"] = t.replace("use self::heron::", f"use self::{mod}::")
    V[k] = (src, what, mod)
if len(sys.argv) > 1 and sys.argv[1] == "write":
    write_round("r04", scenes)
    for k, (src, what, mod) in V.items():
        (out / f"{mod}.loft").write_text(src)
    (out / "heron.loft").unlink()
else:
    write_round("_draft", scenes)
    import glob
    d = sorted(glob.glob(str(HERE / "rounds" / "_draft*")))[-1]
    for k, (src, what, mod) in V.items():
        (Path(d) / f"{mod}.loft").write_text(src)
    (Path(d) / "heron.loft").unlink()
