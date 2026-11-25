"""Round 1: three skeletons (A mountain, B sumo, C slump) as flat-clay blockouts, front/side/three-quarter, plus side masks.
Run from scenes/characters/walrus:  python3 tools/gen_r01.py"""
import math, os
OUT = "rounds/r01"
os.makedirs(OUT, exist_ok=True)

def f(x): return f"{x:.4f}"
def v(a): return "[" + ", ".join(f(x) for x in a) + "]"

# Each skeleton: body ellipsoids (centre, radii), head pivot, head tip-back/roll (rad), head scale, flippers, tusk length.
SK = {
 "a": dict(what="mountain sack: pear of five ellipsoids widest at the pier, small head sunk into the shoulders",
   body=[((0,.10,-.01),(.23,.10,.21)),((0,.19,-.03),(.19,.13,.18)),((0,.27,-.02),(.13,.085,.12)),((0,.115,.09),(.15,.10,.11)),((0,.06,-.20),(.11,.06,.10))],
   k=.07, pivot=(0,.305,.07), tip=.30, roll=.07, hs=1.0, tusk=.15, tz=.05,
   rpaw=(.14,.14,.32), lpaw=(-.09,.215,.21)),
 "b": dict(what="seated sumo: taller barrel chest and a separate forward belly sphere, head higher on a longer back",
   body=[((0,.095,-.02),(.215,.095,.20)),((0,.20,-.04),(.16,.14,.15)),((0,.285,-.03),(.14,.07,.11)),((0,.15,.06),(.15,.13,.13)),((0,.07,-.19),(.12,.07,.10))],
   k=.06, pivot=(0,.335,.06), tip=.40, roll=.10, hs=.92, tusk=.15, tz=.07,
   rpaw=(.14,.14,.33), lpaw=(-.10,.235,.21)),
 "c": dict(what="slump: wide low pile with a shoulder hump, head sunk forward between the shoulders",
   body=[((0,.085,0),(.26,.085,.22)),((0,.16,-.03),(.22,.11,.19)),((0,.23,-.02),(.17,.09,.14)),((0,.10,.12),(.17,.085,.11)),((0,.05,-.20),(.13,.05,.10))],
   k=.07, pivot=(0,.265,.10), tip=.20, roll=.05, hs=1.05, tusk=.13, tz=.05,
   rpaw=(.15,.14,.33), lpaw=(-.10,.20,.22)),
}

def rot(tip, roll):
    # h = Rz(-roll) * Rx(tip) * d ; positive tip pitches the face UP (forward points rise)
    ct, st, cr, sr = math.cos(tip), math.sin(tip), math.cos(roll), math.sin(roll)
    r0 = (cr, sr * ct, sr * st)
    r1 = (-sr, cr * ct, cr * st)
    r2 = (0, -st, ct)
    return r0, r1, r2

def head_to_q(h, P, R):
    d = [sum(R[i][j] * h[i] for i in range(3)) for j in range(3)]
    return [P[j] + d[j] for j in range(3)]

VIEWS = {
 "front": ((0.10, 0.34, 1.15), (0.0, 0.19, 0.10)),
 "side": ((-1.15, 0.28, 0.12), (0.0, 0.19, 0.10)),
 "tq": ((-0.80, 0.36, 0.85), (0.0, 0.19, 0.10)),
}

def el(c, r):
    # ellipsoid with proven L = 1: call-site literals of 1/r and min(r) (the prover is tight on constant scales)
    return f"el(q, {v(c)}, {v(tuple(1.0/x for x in r))}, {f(min(r))})"
def elh(base, c, r, hs):
    c = tuple(x*hs for x in c); r = tuple(x*hs for x in r)
    return f"el({base}, {v(c)}, {v(tuple(1.0/x for x in r))}, {f(min(r))})"

def scene(key, vn, mask, parent):
    s = SK[key]
    eye, at = VIEWS[vn]
    hs = s["hs"]
    P = s["pivot"]
    ct, st, cr, sr = math.cos(s["tip"]), math.sin(s["tip"]), math.cos(s["roll"]), math.sin(s["roll"])
    R = rot(s["tip"], s["roll"])
    def H(*a): return tuple(x * hs for x in a)
    body = "\n".join(f"    let b{i} = {el(c, r)}" for i, (c, r) in enumerate(s["body"]))
    bsum = "b0"
    for i in range(1, len(s["body"])):
        bsum = f"smin({bsum}, b{i}, {f(s['k'])})"
    tb = head_to_q(H(.042, -.040, .105), P, R)
    tl, tz = s["tusk"], s["tz"]
    def tusk(sx):
        b = [sx * tb[0], tb[1], tb[2]]
        pts = [b, [b[0] + sx*.006, b[1] - .35*tl, b[2] + .45*tz], [b[0] + sx*.008, b[1] - .70*tl, b[2] + .85*tz], [b[0] + sx*.004, b[1] - tl, b[2] + tz]]
        rad = [.0115, .0095, .0072, .0045]
        segs = [f"capsule(pw, {v(pts[i])}@World, {v(pts[i+1])}@World, {f(rad[i+1])})" for i in range(3)]
        return f"smin(smin({segs[0]}, {segs[1]}, 0.004), {segs[2]}, 0.004)"
    S_r = (.16, .20, .06); E_r = (.20, .115, .17)
    rp, lp = s["rpaw"], s["lpaw"]
    S_l = (-.16, .20, .06); E_l = (-.20, .17, .15)
    def arm(S, E, pw_, padr, padc):
        return (f"smin(smin(capsule(pw, {v(S)}@World, {v(E)}@World, 0.052), capsule(pw, {v(E)}@World, {v(pw_)}@World, 0.040), 0.03), "
                f"{el(padc, padr)}, 0.02)")
    arm_r = arm(S_r, E_r, rp, (.05, .024, .065), (rp[0], rp[1]-.004, rp[2]+.02))
    arm_l = arm(S_l, E_l, lp, (.045, .03, .05), lp)
    trace = f"""  trace(p) {{
    let dw = p.xyz
    let q = [0.0 - dw.x, dw.y, dw.z]
    let pw = [q.x, q.y, q.z]@World
    let hd = q - {v(P)}
    let h1 = [hd.x, hd.y * {f(ct)} + hd.z * {f(st)}, 0.0 - hd.y * {f(st)} + hd.z * {f(ct)}]
    let h = [h1.x * {f(cr)} + h1.y * {f(sr)}, 0.0 - h1.x * {f(sr)} + h1.y * {f(cr)}, h1.z]
    let ha = [abs(h.x), h.y, h.z]
{body}
    let sack = smax({bsum}, 0.0 - q.y, 0.01)
    let skull = {elh("h", (0, .040, -.005), (.074, .062, .078), hs)}
    let brow = {elh("ha", (.030, .056, .052), (.034, .016, .030), hs)}
    let bridge = {elh("h", (0, .005, .075), (.040, .034, .045), hs)}
    let cush = {elh("ha", (.040, -.030, .085), (.055, .042, .048), hs)}
    let chin = {elh("h", (0, -.060, .060), (.065, .030, .050), hs)}
    let nose = {elh("h", (0, .020, .125), (.022, .016, .014), hs)}
    let hh = smin(smin(smin(smin(smin(skull, brow, {f(.012*hs)}), bridge, {f(.015*hs)}), cush, {f(.015*hs)}), chin, {f(.02*hs)}), nose, {f(.01*hs)})
    let cdome = {elh("h", (0, .097, .004), (.062, .030, .060), hs)}
    let cband = {elh("h", (0, .082, .004), (.066, .016, .064), hs)}
    let visor = round_box(h - {v(H(0, .080, .066))}, {v(H(.046, .0, .026))}, {f(.004*hs)})
    let capall = smin(smin(cdome, cband, 0.004), visor, 0.004)
    let tuskr = {tusk(1.0)}
    let tuskl = {tusk(-1.0)}
    let armr = {arm_r}
    let arml = {arm_l}
    let crate = round_box(q - [0.03, 0.055, 0.37], [0.15, 0.055, 0.10], 0.006)
    let lamp = round_box(q - [-0.22, 0.04, 0.33], [0.025, 0.04, 0.025], 0.004)
    let whole = smin(sack, smin(hh, smin(armr, arml, 0.01), 0.03), 0.03)
    min(min(whole, capall), min(min(tuskr, tuskl), min(crate, lamp)))
  }}"""
    mat = "  material(p, n) = emit_lobe([1.0, 1.0, 1.0])" if mask else "  material(p, n) = lambert(Clay)"
    floor = "" if mask else """
kind Floor @World () {
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.5, 0]@World, [40, 0.5, 40])
  material(p, n) = ggx([0.10, 0.11, 0.12], 0.8, 0.0)
}
"""
    kinds = "Figure" if mask else "Figure, Floor"
    emitf = "" if mask else "  emit Floor()\n"
    sky = "[0.0, 0.0, 0.0], horizon: [0.0, 0.0, 0.0]" if mask else "[0.30, 0.42, 0.62], horizon: [0.40, 0.46, 0.52]"
    sunc = "[0.0, 0.0, 0.0]" if mask else "[2.3, 1.55, 0.90]"
    what = f"{s['what']}; {'side silhouette mask' if mask else vn}"
    return f"""# {key.upper()}: {what}
# parent: {parent}
use stdlib::integrators::direct::{{sun_sky}}
use stdlib::sky::environment::{{sky_color}}
use stdlib::sdf::solid::{{smin, box_sdf, round_box, capsule}}
use stdlib::geometry::analytic::{{ray_ground}}
use stdlib::materials::bsdf::{{lambert, ggx, emit_lobe}}

const Clay = [0.34, 0.24, 0.17]

# Ellipsoid, proven L = 1 when `ir` (1 / radii) and `s` (smallest radius) are literals at the call site.
fn el(q: rgb, c: rgb, ir: rgb, s: f) -> f {{
  (length((q - c) * ir) - 1.0) * s
}}

fn smax(a: f, b: f, k: f) -> f {{
  0.0 - smin(0.0 - a, 0.0 - b, k)
}}

kind Figure @World () {{
{trace}
{mat}
}}
{floor}
camera View {{ eye: {v(eye)}@World, at: {v(at)}@World, fov: 36.0deg }}
build {{
  emit Figure()
{emitf}  emit Sun(dir: dir([-0.7, 0.5, 0.1]@World), color: {sunc})
  emit Sky(zenith: {sky})
}}
schedule Main {{
  use_camera(View)
  cull_indirect({kinds})
  render_bundle(Vis64) {{ draw_indirect({kinds}) }}
  find_shadow_map(Figure, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [-0.7, 0.5, 0.1])
  tonemap_aces(ColorHdr, sky: sky_color)
}}
"""

for key in "abc":
    for vn in VIEWS:
        open(f"{OUT}/{key}_{vn}.loft", "w").write(scene(key, vn, False, "none"))
    open(f"{OUT}/{key}_mask.loft", "w").write(scene(key, "side", True, "none"))
print("ok")
