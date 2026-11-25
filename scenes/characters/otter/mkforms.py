"""Write forms.loft: the skull in several forms, each with its scale baked into the ellipsoid constants.

Why generated: sphere tracing steps by distance / L, L the derived Lipschitz bound, and the engine gives up after 192
steps (the pixel is then discarded: a hole). Dividing a point by a per-axis scale costs the Frobenius norm of the map
(about 1.8 for a skull stretched 0.8 x 1.3), which doubled the head's bound to 9.2 and tore holes in the muzzle in r01.
Here the stretch is in the radii and centres instead, so the only linear map left in the trace is the head turn.
The base skull's 5 degree droop is folded into the centres (they are rotated; the axes stay aligned: invisible).
"""
import math
from pathlib import Path

C5, S5 = 0.9962, 0.0872
# name: (hd, hl, ky, brow, chk)  head size, length factor, height factor, brow-pad size, cheek size
FORMS = {
    0: ("flat and sly: the base skull stretched taller and shorter, muzzle shortened", 1.00, 0.80, 1.30, 1.0, 1.0, 0.78),
    1: ("round and soft: a taller, shorter skull with big cheeks and small brows", 1.00, 0.72, 1.60, 0.7, 1.2, 0.70),
    2: ("wide and heavy-browed: low skull, big brow pads, wide cheeks", 1.00, 0.90, 1.10, 1.7, 1.3, 0.85),
    3: ("the flat form at 1.15 size", 1.15, 0.80, 1.30, 1.0, 1.0, 0.78),
    4: ("otter face: a round cranium raised above the same muzzle, eyes forward on the face, mouse ears on top", 0.80, 1.00, 1.00, 1.0, 1.0, 0.85),
    5: ("form 4 with a brow ridge in place of the brow pads: two broad pads sunk into the skull and blended wide, so the fur covers one ridge", 0.80, 1.00, 1.00, 1.0, 1.0, 0.85),
    6: ("form 4 with a low wide brow ridge, a rounder satin nose pad and shallower nostril pits", 0.80, 1.00, 1.00, 1.0, 1.0, 0.85),
}
# Per-form overrides of pieces (base units, the skull's own frame): everything not named is the base skull.
OV = {
    4: dict(cranium=((0.0, 0.026, 0.0), (0.086, 0.088, 0.080)), cheek=((0.020, -0.016, 0.048), (0.058, 0.030, 0.036)),
            brow=((0.078, 0.0650, 0.030), (0.074, 0.0650, 0.055), (0.018, 0.0085, 0.013)),
            lid=((0.0750, 0.0625, 0.050), (0.0170, 0.0120, 0.0160), 0.0200), ear=((-0.030, 0.076, 0.058), (0.022, 0.020, 0.014)),
            notch=((-0.026, 0.095, -0.060), (0.0095, 0.0095, 0.0095)), cut=False, eye=((0.070, 0.0460, 0.050), 0.0105),
            up=0.012),
}
NOSTRIL = ((0.164, -0.0082, 0.012), (0.0062, 0.0040, 0.0052))
OV[4]["nostril"] = NOSTRIL
OV[5] = dict(OV[4], brow=((0.064, 0.060, 0.030), (0.060, 0.060, 0.058), (0.026, 0.014, 0.021)), brow_k=0.022)
OV[6] = dict(OV[4], brow=((0.060, 0.056, 0.028), (0.056, 0.058, 0.060), (0.030, 0.012, 0.022)), brow_k=0.030,
             nostril=((0.1655, -0.0090, 0.013), (0.0070, 0.0040, 0.0058)))
EYE_DEFAULT = ((0.0838, 0.0011, 0.0469), 0.0105)


def f(x):
    return f"{x:.5f}"


def vec(v):
    return "[" + ", ".join(f(x) for x in v) + "]"


FACE = "bl, br, tl, tr, ll, lr, kl, kr, jw, pf, er"   # the named face numbers, see face.loft


def skull(i):
    _, hd, hl, ky, brow, chk, ml = FORMS[i]
    s = (hd * hl, hd * ky, hd)

    def cen(c):  # q-frame centre -> head frame (undo the 5 degree droop), then scale
        h = (C5 * c[0] - S5 * c[1], S5 * c[0] + C5 * c[1], c[2])
        return tuple(h[k] * s[k] for k in range(3))

    def rad(r):
        return tuple(r[k] * s[k] for k in range(3))

    X0 = 0.05

    def mz(c, r=None):
        """Shorten a muzzle-side piece: compress its x about X0 by ml (centre and x radius)."""
        c2 = (X0 + (c[0] - X0) * ml,) + tuple(c[1:])
        if r is None:
            return c2
        return c2, (r[0] * ml,) + tuple(r[1:])

    def el(var, c, r, sh=("0", "0", "0")):
        """Ellipsoid at q-frame centre c with radii r; sh are Loft expressions of the shift in base units (q frame)."""
        cc = cen(c)
        # a shift (dx, dy, dz) in base units moves the head-frame centre by Rz5inv(dx, dy, dz) * s
        sx = f"({sh[0]}) * {f(C5 * s[0])} - ({sh[1]}) * {f(S5 * s[0])}"
        sy = f"({sh[0]}) * {f(S5 * s[1])} + ({sh[1]}) * {f(C5 * s[1])}"
        sz = f"({sh[2]}) * {f(s[2])}"
        return f"el({var}, [{f(cc[0])} + {sx}, {f(cc[1])} + {sy}, {f(cc[2])} + {sz}], {vec(rad(r))})"

    m = min(s)
    lines = [f"fn skull_{i}(d: rgb, bl: f, br: f, tl: f, tr: f, ll: f, lr: f, kl: f, kr: f, jw: f, pf: f, er: f) -> f {{",
             "  let qa = [d.x, d.y, abs(d.z)]"]
    L = lines.append
    ov = OV.get(i, {})
    cc_, cr_ = ov.get("cranium", ((0, -0.0041, 0), (0.079, 0.0413, 0.0893)))
    kc_, kr_ = ov.get("cheek", ((0.0132, -0.0165, 0.051), (0.0632, 0.0313, 0.0442)))
    L(f"  let cranium = {el('d', cc_, cr_)}")
    L(f"  let cheek = {el('qa', kc_, (kr_[0], kr_[1] * chk, kr_[2] * chk), ('0.004 * pf', '0.0', '0.009 * pf'))}")
    mc = cen(mz((0.115, -0.017, 0)))
    L(f"  let muzzle = rbox(d, {vec(mc)}, {vec(rad((0.04 * ml, 0.026, 0.048)))}, {f(0.0143 * m)})")
    L(f"  let pad = {el('qa', *mz((0.127, -0.0201, 0.0374), (0.036, 0.0203, 0.0264)))}")
    L(f"  let lobe = {el('qa', *mz((0.153, -0.0062, 0.011), (0.008, 0.01, 0.013)))}")
    L(f"  let tip = {el('d', *mz((0.151, -0.0172, 0), (0.007, 0.008, 0.009)))}")
    nsc, nsr = ov.get("nostril", ((0.161, -0.0082, 0.012), (0.0045, 0.0032, 0.0042)))
    L(f"  let nostril = {el('qa', *mz(nsc, nsr))}")
    # brows: an inner and an outer pad per side; height h moves both, tilt t raises the inner end and lowers the outer
    bi_, bo_, br_ = ov.get("brow", ((0.074, 0.0155, 0.032), (0.070, 0.0155, 0.058), (0.020, 0.0085, 0.016)))
    for side, sg, h, t in (("r", 1, "br", "tr"), ("l", -1, "bl", "tl")):
        rb_ = (br_[0] * brow, br_[1] * brow, br_[2] * brow)
        L(f"  let brow_{side}i = {el('d', (bi_[0], bi_[1], bi_[2] * sg), rb_, ('0.0', f'{h} * 0.013 + {t} * 0.010', '0.0'))}")
        L(f"  let brow_{side}o = {el('d', (bo_[0], bo_[1], bo_[2] * sg), rb_, ('0.0', f'{h} * 0.013 - {t} * 0.010', '0.0'))}")
    # upper lids: an ellipsoid over each eye that slides down from above it as the closure goes 0 to 1
    lc_, lr_, ls_ = ov.get("lid", ((0.0850, 0.0176, 0.0469), (0.0118, 0.0072, 0.0112), 0.0165))
    for side, sg, c in (("r", 1, "lr"), ("l", -1, "ll")):
        L(f"  let lid_{side} = {el('d', (lc_[0], lc_[1], lc_[2] * sg), lr_, ('0.0', f'0.0 - {c} * {ls_}', '0.0'))}")
    # mouth corners: a cheek bulge that rides up with the lift and sinks with a frown
    for side, sg, k in (("r", 1, "kr"), ("l", -1, "kl")):
        L(f"  let corner_{side} = {el('d', *mz((0.100, -0.016, 0.046 * sg), (0.013, 0.010, 0.010)), ('0.0', f'{k} * 0.014', '0.0'))}")
    L(f"  let jaw = {el('d', *mz((0.095, -0.0365, 0), (0.034, 0.014, 0.034)), ('0.0', '0.0 - jw * 0.034', '0.0'))}")
    L(f"  let mouth = {el('d', *mz((0.098, -0.034, 0), (0.032, 0.010, 0.030)), ('0.0', '0.0 - jw * 0.017', '0.0'))}")
    ec_, er_ = ov.get("ear", ((-0.045, 0.012, 0.066), (0.0192, 0.0168, 0.012)))
    nc_, nr_ = ov.get("notch", ((-0.041, 0.031, -0.068), (0.0085, 0.0085, 0.0085)))
    L(f"  let ear_r = {el('d', ec_, er_, ('0.0', 'er * 0.010', '0.0'))}")
    L(f"  let ear_l0 = {el('d', (ec_[0], ec_[1], -ec_[2]), er_, ('0.0', 'er * 0.010', '0.0'))}")
    L(f"  let ear_l = smax(ear_l0, 0.0 - {el('d', nc_, nr_, ('0.0', 'er * 0.010', '0.0'))}, {f(0.003 * m)})")
    L(f"  let skull_all = smin(smin(smin(cranium, cheek, {f(0.03 * m)}), muzzle, {f(0.012 * m)}), pad, {f(0.016 * m)})")
    if ov.get("cut", True):
        L(f"  let head = smax(skull_all, d.y * 0.9988 - d.x * {f(0.0573 * s[1] / s[0])} - {f(0.036 * s[1])}, {f(0.02 * m)})")
    else:
        L("  let head = skull_all")
    L(f"  let nosed = smax(smin(smin(head, lobe, {f(0.004 * m)}), tip, {f(0.006 * m)}), 0.0 - nostril, {f(ov.get('nostril_k', 0.004 if 'nostril' in ov else 0.002) * m)})")
    L(f"  let brows = smin(smin(brow_ri, brow_ro, {f(ov.get('brow_k', 0.008) * m)}), smin(brow_li, brow_lo, {f(ov.get('brow_k', 0.008) * m)}), {f(0.008 * m)})")
    L(f"  let lids = smin(lid_r, lid_l, {f(0.01 * m)})")
    L(f"  let corners = smin(corner_r, corner_l, {f(0.01 * m)})")
    L(f"  let low = smin(smin(jaw, mouth, {f(0.012 * m)}), corners, {f(0.008 * m)})")
    L(f"  smin(smin(smin(smin(nosed, brows, {f(ov.get('brow_k', 0.010) * m)}), smin(lids, low, {f(0.008 * m)}), {f(0.006 * m)}), ear_r, {f(0.008 * m)}), ear_l, {f(0.008 * m)})")
    L("}")
    return "\n".join(lines)


def kind(i):
    name = FORMS[i][0]
    _, hd, hl, ky, brow, chk, ml = FORMS[i]
    cols = "".join(f", {c}: f in {r}" for c, r in (("bl", "-1.1..1.1"), ("br", "-1.1..1.1"), ("tl", "-1.1..1.1"), ("tr", "-1.1..1.1"),
                                                    ("ll", "-0.05..1.1"), ("lr", "-0.05..1.1"), ("kl", "-1.1..1.1"), ("kr", "-1.1..1.1"),
                                                    ("jw", "-0.05..1.1"), ("pf", "-0.05..1.1"), ("er", "-1.1..1.1"), ("mode", "-1.0..6.0")))
    sx, sy, sz = hd * hl, hd * ky, hd
    bc = (0.045 * sx, -0.01 * sy, 0.0)  # a bounding ellipsoid round the whole head (every face pose); far from it, march that
    br = (1.8 * 0.125 * sx, 1.8 * 0.07 * sy, 1.8 * 0.115 * sz)
    return f"""# Head form {i}: {name}.
pub kind Head{i} @World (c: p3@World, nod: f in -0.8..0.8, turn: f in -0.8..0.8, tilt: f in -0.8..0.8{cols}) {{
  trace(p) = skull_{i}(head_frame((p - c).xyz, nod, turn, tilt), {FACE})
  material(p, n) = head_surface(mode, head_frame((p - c).xyz, nod, turn, tilt) / {vec((hd * hl, hd * ky, hd))}, (p - c).xyz, hturn([1.0, 0.0, 0.0], nod, turn, tilt), kl, kr, jw, {ml})
}}
"""


def fur_cells(i):
    """A chart of 32 x 32 cells on the skull surface (a radial bisection from the head centre), for fur.loft's groom."""
    _, hd, hl, ky, brow, chk, ml = FORMS[i]
    sx, sy, sz = hd * hl, hd * ky, hd
    X0 = 0.05
    args = "nod: f, turn: f, tilt: f, bl: f, br: f, tl: f, tr: f, ll: f, lr: f, kl: f, kr: f, jw: f, pf: f, er: f"
    call = lambda v: f"skull_{i}({v}, {FACE})"
    return f"""fn head_cell_{i}(c: p3@World, k: u, {args}) -> frame@World {{
  let th = 3.14159265 * (f32(k % 32u) + 0.5) / 32.0
  let ph = (f32(k / 32u) + 0.5) * 0.19634954
  let dir = [cos(th), sin(th) * cos(ph), sin(th) * sin(ph)]
  var lo = 0.0
  var hi = 0.22
  for j in 0..10 {{
    let r = (lo + hi) * 0.5
    if {call('dir * r')} > 0.0 {{ hi = r }} else {{ lo = r }}
  }}
  let zero = [0, 0, 0]@World
  let d0 = dir * lo
  if lo < 0.0005 || d0.x > {f((X0 + (0.14 - X0) * ml) * sx)} {{
    return frame_axes(c, zero - zero, zero - zero, zero - zero)
  }}
  let h = 0.0002
  let f0 = {call('d0')}
  let g = normalize([{call('d0 + [h, 0.0, 0.0]')} - f0, {call('d0 + [0.0, h, 0.0]')} - f0, {call('d0 + [0.0, 0.0, h]')} - f0] + rgb(1e-12))
  let eth = [0.0 - sin(th), cos(th) * cos(ph), cos(th) * sin(ph)]
  let eph = [0.0, 0.0 - sin(ph), cos(ph)]
  let den = max(dot(g, dir), 0.10)
  let tx = (eth - dir * (dot(g, eth) / den)) * (lo * 0.09817477)
  let tv = (eph - dir * (dot(g, eph) / den)) * (lo * sin(th) * 0.19634954)
  let rb = hturn(d0, nod, turn, tilt)
  let gb = hturn(g, nod, turn, tilt)
  let xb = hturn(tx, nod, turn, tilt)
  let vb = hturn(tv, nod, turn, tilt)
  return frame_axes(c + [rb.x, rb.y, rb.z], [xb.x, xb.y, xb.z]@World - zero, [gb.x, gb.y, gb.z]@World - zero, [vb.x, vb.y, vb.z]@World - zero)
}}

# Dry soft strands over the whole head, combed back from the nose.
pub build fn head_fur{i}(c: p3@World, {args}, density: f, wet: f) {{
  let flow = hturn([-1.0, -0.2, 0.0], nod, turn, tilt)
  build for k in 0..1024 {{
    let cell = head_cell_{i}(c, k, nod, turn, tilt, bl, br, tl, tr, ll, lr, kl, kr, jw, pf, er)
    let off = (cell.origin - c).xyz
    let local = head_frame(off, nod, turn, tilt)
    groom(cell, flow, density, wet, head_dye(local / {vec((sx, sy, sz))}, off, flow, {ml}))
  }}
}}
"""



def tables():
    """Per-form constants the module needs outside the skull: scale, muzzle factor, eye, head height."""
    def chain(vals, default):
        e = default
        for i in sorted(vals):
            if i > 0:
                e = f"select({e}, {vals[i]}, form > {i - 0.5})"
        return e

    sc = {i: (FORMS[i][1] * FORMS[i][2], FORMS[i][1] * FORMS[i][3], FORMS[i][1]) for i in FORMS}
    eye = {i: OV.get(i, {}).get("eye", (EYE_DEFAULT[0], 0.0105 * FORMS[i][1])) for i in FORMS}
    out = ["# Generated by mkforms.py: per-form constants (scale, muzzle factor, eye, head height).",
           "pub fn form_s(form: f) -> rgb {",
           f"  [{chain({i: f(sc[i][0]) for i in FORMS}, f(sc[0][0]))}, {chain({i: f(sc[i][1]) for i in FORMS}, f(sc[0][1]))}, {chain({i: f(sc[i][2]) for i in FORMS}, f(sc[0][2]))}]",
           "}", "",
           "pub fn form_ml(form: f) -> f {", f"  {chain({i: f(FORMS[i][6]) for i in FORMS}, f(FORMS[0][6]))}", "}", "",
           "# the eye in the skull's q frame (base units), compressed with the muzzle for the base forms",
           "pub fn form_eye(form: f) -> rgb {",
           f"  [{chain({i: f(0.05 + (eye[i][0][0] - 0.05) * FORMS[i][6]) if i not in OV or 'eye' not in OV[i] else f(eye[i][0][0]) for i in FORMS}, f(0.05 + (eye[0][0][0] - 0.05) * FORMS[0][6]))}, {chain({i: f(eye[i][0][1]) for i in FORMS}, f(eye[0][0][1]))}, {chain({i: f(eye[i][0][2]) for i in FORMS}, f(eye[0][0][2]))}]",
           "}", "",
           "pub fn form_eye_r(form: f) -> f {", f"  {chain({i: f(eye[i][1]) for i in FORMS}, f(eye[0][1]))}", "}", "",
           "pub fn form_up(form: f) -> f {", f"  {chain({i: f(OV.get(i, {}).get('up', 0.0) + 0.10 * (FORMS[i][1] - 1.0) + 0.03 * (sc[i][1] / sc[i][2] - 1.3)) for i in FORMS}, f(0.10 * (FORMS[0][1] - 1.0) + 0.03 * (sc[0][1] / sc[0][2] - 1.3)))}", "}", ""]
    return "\n".join(out)


def main():
    out = [tables(), "# Generated by mkforms.py. Do not edit: change the table there.",
           "use stdlib::sdf::solid::{smin}",
           "use stdlib::materials::bsdf::{lambert}",
           "use self::parts::{el, rbox, smax, head_frame, hturn}", "use self::mat::{head_surface, head_dye}", "use self::fur::{groom}", ""]
    for i in FORMS:
        out.append(skull(i))
        out.append("")
        out.append(kind(i))
        out.append(fur_cells(i))
    Path(__file__).with_name("forms.loft").write_text("\n".join(out))
    print("forms.loft:", len(FORMS), "forms")
    print("sizes (sx, sy, sz):", {i: (FORMS[i][1] * FORMS[i][2], FORMS[i][1] * FORMS[i][3], FORMS[i][1]) for i in FORMS})


if __name__ == "__main__":
    main()
