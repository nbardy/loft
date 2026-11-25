"""Generates walrus_<variant>.loft modules. The module is the character; a scene is a camera plus `odd(...)`.
Numbers that never change at run time are baked as call-site literals so the traced field keeps a proven L = 1
(measured: `loft check` prints "derived L"); pose columns (yaw, head tip/roll, flippers) are fine inside sin/cos.
All lengths are metres, figure about 0.43 m tall including the cap. Local frame q: +x his right, +y up, +z forward.
"""
import math

def f(x): return f"{x:.4f}"
def v(a): return "[" + ", ".join(f(x) for x in a) + "]"
def E(base, c, r, hs=1.0):
    c = tuple(x * hs for x in c); r = tuple(x * hs for x in r)
    return f"el({base}, {v(c)}, {v(tuple(1.0 / x for x in r))}, {f(min(r))})"
def RB(base, c, hf, rr, hs=1.0):
    c = tuple(x * hs for x in c); hf = tuple(x * hs for x in hf)
    return f"round_box({base} - {v(c)}, {v(hf)}, {f(rr * hs)})"

# ---------------------------------------------------------------- skeletons (body ellipsoids in the local frame)
BODY_A = dict(
    ell=[((0, .10, -.01), (.23, .10, .21)), ((0, .19, -.03), (.19, .13, .18)), ((0, .27, -.02), (.13, .085, .12)),
         ((0, .115, .09), (.15, .10, .11)), ((0, .06, -.20), (.11, .06, .10))],
    k=.07, pivot=(0, .305, .07), hs=1.0, tusk=.15, tz=.05)

# ---------------------------------------------------------------- head constructions, in the head frame h
# each returns: Loft lines defining `hh` (skull+face, no cap), key points for eyes, nose, tusk base, pad ellipsoid
def head_h1(hs):
    lines = f"""    let skull = {E("h", (0, .040, -.005), (.074, .062, .078), hs)}
    let brow = {E("ha", (.030, .056, .052), (.034, .016, .030), hs)}
    let bridge = {E("h", (0, .005, .075), (.040, .034, .045), hs)}
    let cush = {E("ha", (.044, -.034, .088), (.064, .050, .056), hs)}
    let chin = {E("h", (0, -.060, .060), (.065, .030, .050), hs)}
    let nose = {E("h", (0, .020, .125), (.022, .016, .014), hs)}
    let ridge1 = {E("h", (0, .075, .040), (.050, .006, .040), hs)}
    let ridge2 = {E("h", (0, .064, .052), (.056, .006, .036), hs)}
    let sock = {E("ha", (.027, .041, .071), (.011, .010, .010), hs)}
    let lid = {E("ha", (.027, .050, .073), (.013, .006, .010), hs)}
    let face = smin(smin(smin(smin(smin(skull, brow, {f(.012*hs)}), bridge, {f(.015*hs)}), cush, {f(.015*hs)}), chin, {f(.02*hs)}), nose, {f(.01*hs)})
    let face2 = smin(smin(face, ridge1, {f(.006*hs)}), ridge2, {f(.006*hs)})
    let hh = smin(smax(face2, 0.0 - sock, {f(.006*hs)}), lid, {f(.004*hs)})"""
    return dict(lines=lines, eye=(.027, .041, .072), nose=(0, .020, .136), tb=(.042, -.040, .105),
                pad_c=(.044, -.034, .088), pad_r=(.064, .050, .056), nose_el=((0, .020, .125), (.022, .016, .014)),
                cush_el=((.044, -.034, .088), (.064, .050, .056)))

def head_h2(hs):
    lines = f"""    let skull = {E("h", (0, .036, -.005), (.072, .058, .076), hs)}
    let ledge = capsule(hpw, {v((.004*hs, .058*hs, .057*hs))}@World, {v((.046*hs, .066*hs, .052*hs))}@World, {f(.0095*hs)})
    let snout = {E("h", (0, .010, .082), (.036, .030, .040), hs)}
    let slab = {RB("h", (0, -.030, .092), (.092, .034, .034), .030, hs)}
    let groove = {RB("h", (0, -.030, .126), (.003, .034, .010), .002, hs)}
    let chin = {E("h", (0, -.062, .062), (.060, .028, .048), hs)}
    let nose = {E("h", (0, .026, .120), (.021, .012, .013), hs)}
    let sock = {E("ha", (.022, .040, .070), (.010, .009, .010), hs)}
    let lid = {E("ha", (.022, .049, .072), (.012, .006, .010), hs)}
    let ridge1 = {E("h", (0, .080, .038), (.052, .005, .040), hs)}
    let ridge2 = {E("h", (0, .072, .050), (.055, .005, .034), hs)}
    let face0 = smin(smin(smin(smin(smin(skull, ledge, {f(.010*hs)}), snout, {f(.015*hs)}), slab, {f(.012*hs)}), chin, {f(.02*hs)}), nose, {f(.01*hs)})
    let face = smin(smin(face0, ridge1, {f(.006*hs)}), ridge2, {f(.006*hs)})
    let hh = smin(smax(smax(face, 0.0 - sock, {f(.006*hs)}), 0.0 - groove, {f(.004*hs)}), lid, {f(.004*hs)})"""
    return dict(cush_expr=RB("h", (0, -.030, .092), (.092, .034, .034), .030, hs), lines=lines, eye=(.021, .041, .072), nose=(0, .026, .134), tb=(.044, -.038, .108),
                pad_c=(.046, -.030, .092), pad_r=(.048, .034, .034), nose_el=((0, .026, .120), (.021, .012, .013)),
                cush_el=((.046, -.030, .092), (.053, .036, .036)))

def head_h3(hs):
    lines = f"""    let skull = {E("h", (0, .046, -.008), (.070, .072, .074), hs)}
    let brw = {E("ha", (.026, .062, .056), (.030, .014, .026), hs)}
    let bridge = {E("h", (0, .012, .070), (.034, .034, .040), hs)}
    let jowl = {E("ha", (.044, -.052, .076), (.068, .060, .056), hs)}
    let upper = {E("ha", (.030, -.010, .092), (.040, .028, .034), hs)}
    let dewlap = {E("h", (0, -.082, .040), (.072, .034, .052), hs)}
    let nose = {E("h", (0, .018, .118), (.020, .016, .012), hs)}
    let ring1 = {E("h", (0, .082, .020), (.058, .006, .050), hs)}
    let ring2 = {E("h", (0, .070, .038), (.064, .006, .046), hs)}
    let ring3 = {E("h", (0, .058, .050), (.060, .005, .044), hs)}
    let sock = {E("ha", (.025, .042, .068), (.011, .010, .010), hs)}
    let lid = {E("ha", (.025, .051, .070), (.013, .006, .010), hs)}
    let f1 = smin(smin(smin(smin(smin(skull, brw, {f(.012*hs)}), bridge, {f(.015*hs)}), jowl, {f(.02*hs)}), upper, {f(.012*hs)}), dewlap, {f(.025*hs)})
    let f2 = smin(smin(smin(smin(f1, nose, {f(.01*hs)}), ring1, {f(.006*hs)}), ring2, {f(.006*hs)}), ring3, {f(.006*hs)})
    let hh = smin(smax(f2, 0.0 - sock, {f(.006*hs)}), lid, {f(.004*hs)})"""
    return dict(lines=lines, eye=(.025, .042, .070), nose=(0, .018, .129), tb=(.042, -.050, .100),
                pad_c=(.044, -.042, .080), pad_r=(.068, .060, .056), nose_el=((0, .018, .118), (.020, .016, .012)),
                cush_el=((.044, -.052, .076), (.068, .060, .056)))

BODY_D = dict(
    ell=[((0, .10, -.01), (.23, .10, .21)), ((0, .20, -.04), (.18, .14, .16)), ((0, .29, -.035), (.125, .08, .105)),
         ((0, .095, .085), (.15, .095, .11)), ((0, .06, -.20), (.11, .06, .10))],
    k=.07, pivot=(0, .325, .085), hs=1.1, tusk=.17, tz=.04)

BODY_E = dict(
    ell=[((0, .10, -.01), (.23, .10, .21)), ((0, .20, -.04), (.18, .14, .16)), ((0, .29, -.035), (.125, .08, .105)),
         ((0, .095, .085), (.15, .095, .11)), ((.085, .05, -.25), (.075, .042, .13)), ((-.085, .05, -.25), (.075, .042, .13)),
         ((0, .07, -.17), (.12, .06, .08))],
    k=.07, pivot=(0, .325, .085), hs=1.1, tusk=.17, tz=.04)

BODY_F = dict(
    ell=[((0, .10, -.01), (.20, .10, .19)), ((0, .20, -.04), (.16, .14, .15)), ((0, .29, -.035), (.115, .08, .10)),
         ((0, .095, .045), (.14, .095, .105)), ((.075, .05, -.24), (.07, .042, .12)), ((-.075, .05, -.24), (.07, .042, .12)),
         ((0, .07, -.16), (.11, .06, .08))],
    k=.07, pivot=(0, .335, .09), hs=1.3, tusk=.19, tz=.05)

BODY_H = dict(BODY_F, pivot=(0, .345, .15), tusk=.18, tz=.02)

BODY_J = dict(BODY_F, pivot=(0, .315, .14), tusk=.18, tz=.02)

HEADS = dict(h1=head_h1, h2=head_h2, h3=head_h3)

ARMS = """    let ra = [0.15, 0.14 + 0.13 * stamp, 0.36 - 0.05 * stamp]
    let re = [0.20, 0.11 + 0.06 * stamp, 0.17]
    let la = [0.0 - 0.17 + 0.07 * whistle, 0.05 + 0.14 * whistle, 0.28 - 0.07 * whistle]
    let le = [0.0 - 0.20, 0.09 + 0.06 * whistle, 0.13]"""

DAY = dict(light="sun_sky", sun_dir=(-0.7, 0.5, 0.1), sun_col=(2.3, 1.55, 0.90), zen=(0.30, 0.42, 0.62), hor=(0.40, 0.46, 0.52),
           lamp_dir=(-0.55, -0.20, 0.80), lamp_col=(0.0, 0.0, 0.0))
# Night moods. sun_dir points toward the light. The lantern (lamp) is an unshadowed directional light from low in front on his left.
LANTERN = dict(light="night", sun_dir=(-0.60, 0.30, -0.70), sun_col=(1.6, 0.85, 0.40), zen=(0.020, 0.040, 0.095), hor=(0.075, 0.115, 0.165),
               lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(1.0, 0.55, 0.22))
MOON = dict(light="night", sun_dir=(0.55, 0.55, -0.62), sun_col=(0.50, 0.68, 1.00), zen=(0.030, 0.055, 0.12), hor=(0.09, 0.13, 0.19),
            lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(1.7, 0.95, 0.40))
DUSK = dict(light="night", sun_dir=(-0.80, 0.18, -0.55), sun_col=(2.4, 1.15, 0.45), zen=(0.060, 0.12, 0.22), hor=(0.45, 0.28, 0.20),
            lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(0.45, 0.26, 0.10))

TEMPLATE = r'''# Harbour-master Odd Brasstusk (module, variant @@VARIANT@@): the character. A scene is a camera plus
#   use self::@@MODNAME@@::{odd, ground, Harbour}
#   build { odd(at, yaw, tip, roll, stamp, whistle); ground() }
use stdlib::integrators::direct::{sun_sky}
use stdlib::sky::environment::{sky_color, sky_patch, sky_dome}
use stdlib::sdf::solid::{smin, box_sdf, round_box, capsule}
use stdlib::geometry::analytic::{ray_ground, ray_sphere, ray_capsule}
use stdlib::materials::bsdf::{ggx, coat, sheen, sss, emit_lobe}
use stdlib::noise::value::{vnoise}

const Pivot = @@PIVOT@@

# Ellipsoid, proven L = 1 when `ir` (1 / radii) and `s` (smallest radius) are literals at the call site.
fn el(q: rgb, c: rgb, ir: rgb, s: f) -> f {
  (length((q - c) * ir) - 1.0) * s
}

fn smax(a: f, b: f, k: f) -> f {
  0.0 - smin(0.0 - a, 0.0 - b, k)
}

# World to the figure's local frame (+x his right, +z forward) and back.
fn loc(p: p3@World, at: p3@World, yaw: f) -> rgb {
  let d = (p - at).xyz
  [0.0 - d.x * cos(yaw) + d.z * sin(yaw), d.y, d.x * sin(yaw) + d.z * cos(yaw)]
}

fn wld(at: p3@World, yaw: f, q: rgb) -> p3@World {
  [at.x - q.x * cos(yaw) + q.z * sin(yaw), at.y + q.y, at.z + q.x * sin(yaw) + q.z * cos(yaw)]@World
}

# Local frame to the head frame (tip pitches the face up, roll tilts it) and back.
fn hf(q: rgb, tip: f, roll: f) -> rgb {
  let hd = q - Pivot
  let h1 = [hd.x, hd.y * cos(tip) + hd.z * sin(tip), 0.0 - hd.y * sin(tip) + hd.z * cos(tip)]
  [h1.x * cos(roll) + h1.y * sin(roll), 0.0 - h1.x * sin(roll) + h1.y * cos(roll), h1.z]
}

fn hq(h: rgb, tip: f, roll: f) -> rgb {
  let h1 = [h.x * cos(roll) - h.y * sin(roll), h.x * sin(roll) + h.y * cos(roll), h.z]
  Pivot + [h1.x, h1.y * cos(tip) - h1.z * sin(tip), h1.y * sin(tip) + h1.z * cos(tip)]
}

# Material ids, shown flat by the "mask" channel render: 0 hide, 1 moustache pad, 2 nose, 3 ivory, 4 brass, 5 tarnished
# brass, 6 bristle, 7 iron, 8 cord, 9 lantern glass, 10 felt, 11 leather, 12 oilskin, 13 wood, 14 paper, 15 ink, 16 plank,
# 17 ice, 18 water, 19 eye.
pub fn idcol(id: f) -> rgb {
  let k = floor(id + 0.5)
  var c = [0.55, 0.30, 0.15]
  c = select(c, [0.95, 0.85, 0.40], k > 0.5)
  c = select(c, [0.20, 0.10, 0.10], k > 1.5)
  c = select(c, [1.00, 1.00, 0.90], k > 2.5)
  c = select(c, [1.00, 0.55, 0.05], k > 3.5)
  c = select(c, [0.60, 0.35, 0.15], k > 4.5)
  c = select(c, [0.80, 0.90, 0.20], k > 5.5)
  c = select(c, [0.15, 0.25, 0.90], k > 6.5)
  c = select(c, [0.40, 0.40, 0.40], k > 7.5)
  c = select(c, [1.00, 0.95, 0.60], k > 8.5)
  c = select(c, [0.50, 0.15, 0.70], k > 9.5)
  c = select(c, [0.35, 0.20, 0.10], k > 10.5)
  c = select(c, [0.10, 0.55, 0.35], k > 11.5)
  c = select(c, [0.45, 0.30, 0.15], k > 12.5)
  c = select(c, [0.90, 0.90, 0.80], k > 13.5)
  c = select(c, [0.10, 0.10, 0.50], k > 14.5)
  c = select(c, [0.30, 0.25, 0.20], k > 15.5)
  c = select(c, [0.60, 0.80, 0.95], k > 16.5)
  c = select(c, [0.05, 0.15, 0.30], k > 17.5)
  select(c, [1.0, 1.0, 1.0], k > 18.5)
}

pub kind Hide @World (at: p3@World, yaw: f, tip: f, roll: f, stamp: f, whistle: f) {
  trace(p) {
    let q = loc(p, at, yaw)
    let pw = [q.x, q.y, q.z]@World
    let h = hf(q, tip, roll)
    let ha = [abs(h.x), h.y, h.z]
    let hpw = [ha.x, ha.y, ha.z]@World
@@BODY@@
    # throat rolls: three flattened ellipsoids stacked down the chest in front of the shoulders
@@ROLLS@@
    let rolls = smin(smin(rl1, rl2, 0.012), rl3, 0.012)
    let sack = smax(smin(@@BSUM@@, rolls, 0.02), 0.0 - q.y, 0.01)
@@HEAD@@
@@ARMS@@
    let armr = smin(smin(capsule(pw, [0.17, 0.15, 0.04]@World, [re.x, re.y, re.z]@World, 0.054), capsule(pw, [re.x, re.y, re.z]@World, [ra.x, ra.y, ra.z]@World, 0.040), 0.03), @@PADR@@, 0.02)
    let arml = smin(smin(capsule(pw, [0.0 - 0.17, 0.15, 0.04]@World, [le.x, le.y, le.z]@World, 0.054), capsule(pw, [le.x, le.y, le.z]@World, [la.x, la.y, la.z]@World, 0.040), 0.03), @@PADL@@, 0.02)
    let toer = smin(smin(el(q, [ra.x - 0.034, ra.y - 0.012, ra.z + 0.064], [90.9091, 90.9091, 50.0], 0.011), el(q, [ra.x - 0.011, ra.y - 0.012, ra.z + 0.072], [90.9091, 90.9091, 50.0], 0.011), 0.006),
      smin(el(q, [ra.x + 0.011, ra.y - 0.012, ra.z + 0.072], [90.9091, 90.9091, 50.0], 0.011), el(q, [ra.x + 0.034, ra.y - 0.012, ra.z + 0.064], [90.9091, 90.9091, 50.0], 0.011), 0.006), 0.006)
    let toel = smin(smin(el(q, [la.x - 0.034, la.y - 0.012, la.z + 0.064], [90.9091, 90.9091, 50.0], 0.011), el(q, [la.x - 0.011, la.y - 0.012, la.z + 0.072], [90.9091, 90.9091, 50.0], 0.011), 0.006),
      smin(el(q, [la.x + 0.011, la.y - 0.012, la.z + 0.072], [90.9091, 90.9091, 50.0], 0.011), el(q, [la.x + 0.034, la.y - 0.012, la.z + 0.064], [90.9091, 90.9091, 50.0], 0.011), 0.006), 0.006)
    smin(sack, smin(hh, smin(smin(armr, toer, 0.01), smin(arml, toel, 0.01), 0.01), 0.03), 0.03)
  }
  material(p, n) {
    let q = loc(p, at, yaw)
    let h = hf(q, tip, roll)
    let ha = [abs(h.x), h.y, h.z]
    let cush = @@CUSH@@
    let nose = @@NOSE@@
    let padm = 1.0 - smoothstep(0.0, 0.012, cush)
    let nosem = 1.0 - smoothstep(0.0, 0.003, nose)
    let belly = smoothstep(0.02, 0.14, q.z) * (1.0 - smoothstep(0.17, 0.27, q.y)) * (1.0 - smoothstep(0.10, 0.15, abs(q.x)))
    let g = vnoise([p.x * 40.0, p.y * 40.0, p.z * 40.0])
    let big = vnoise([p.x * 9.0, p.y * 9.0, p.z * 9.0])
    # folds: rings round the throat, creases across the brow, radial creases at the flipper roots: cosine troughs darken the hide.
    let neck = smoothstep(0.19, 0.26, q.y) * (1.0 - smoothstep(0.30, 0.34, q.y)) * smoothstep(0.0 - 0.02, 0.07, q.z) * (1.0 - smoothstep(0.10, 0.17, abs(q.x))) * (1.0 - padm)
    let ring = cos(q.y * 85.0 + 2.5 * big)
    let brow = smoothstep(0.05, 0.075, h.y) * (1.0 - smoothstep(0.095, 0.12, h.y)) * smoothstep(0.02, 0.06, h.z)
    let wr = cos(h.y * 230.0 + 3.0 * big)
    let root = (1.0 - smoothstep(0.0, 0.07, abs(abs(q.x) - 0.17) + abs(q.y - 0.18) * 0.6)) * (1.0 - padm)
    let rc = cos((q.y - 0.18) * 120.0 + q.z * 40.0)
    let crease = neck * smoothstep(0.35, 1.0, 0.0 - ring) + brow * smoothstep(0.4, 1.0, 0.0 - wr) + root * smoothstep(0.4, 1.0, 0.0 - rc)
    let skin_c = mix([0.20, 0.095, 0.050], [0.30, 0.15, 0.11], belly) * (0.65 + 0.2 * g + 0.5 * big) * (1.0 - 0.45 * min(crease, 1.0))
    let alb = mix(mix(skin_c, [0.34, 0.25, 0.11], padm), [0.05, 0.034, 0.030], nosem)
    let rough = mix(mix(mix(0.92 - 0.22 * g, 0.62, belly), 0.90, padm), 0.32, nosem)
    let mid = padm * 1.0 + nosem * 2.0
    # FINAL
    ggx(alb, rough, 0.0) + sheen(alb * 0.35, 0.55) + sss(alb, 0.06)
  }
}

# The harbour cap, far too small, perched on the skull. Felt crown, leather band, short peak, in the head frame.
pub kind Cap @World (at: p3@World, yaw: f, tip: f, roll: f) {
  trace(p) {
    let q = loc(p, at, yaw)
    let h = hf(q, tip, roll)
    let dome = @@CDOME@@
    let band = @@CBAND@@
    let peak = round_box([h.x, h.y + 0.25 * (h.z - @@PKZ@@), h.z] - @@PKC@@, @@PKH@@, @@PKR@@)
    smin(smin(dome, band, 0.004), peak, 0.004)
  }
  material(p, n) {
    let q = loc(p, at, yaw)
    let h = hf(q, tip, roll)
    let g = vnoise([p.x * 120.0, p.y * 120.0, p.z * 120.0])
    let leather = smoothstep(@@BANDY@@ + 0.006, @@BANDY@@ + 0.002, h.y)
    let felt = [0.030, 0.048, 0.044] * (0.8 + 0.4 * g)
    let alb = mix(felt, [0.020, 0.016, 0.012], leather)
    let rough = mix(0.92, 0.6, leather)
    let mid = mix(10.0, 11.0, leather)
    # FINAL
    ggx(alb, rough, 0.0) + sheen(alb * 0.6, 0.5)
  }
}

# Rods: tusks (0), brass ferrules (1), tarnished brass (2), moustache bristles (3).
pub kind Rod @World (a: p3@World, b: p3@World, r: m, mat: f) {
  visible(ro, rd) = ray_capsule(ro, rd, a, b, r)
  trace(p) = capsule(p, a, b, r)
  material(p, n) {
    let k = floor(mat + 0.5)
    # 0 ivory, 1 brass, 2 tarnished brass, 3 bristle, 4 iron, 5 cord, 6 lantern glass
    let alb = select(select(select(select(select(select(select([0.60, 0.52, 0.36], [0.75, 0.50, 0.20], k > 0.5), [0.38, 0.26, 0.12], k > 1.5),
      [0.80, 0.64, 0.32], k > 2.5), [0.07, 0.07, 0.08], k > 3.5), [0.03, 0.025, 0.02], k > 4.5), [0.5, 0.4, 0.2], k > 5.5), [0.10, 0.08, 0.06], k > 9.5)
    let rough = select(select(select(0.36, 0.42, k > 0.5), 0.7, k > 2.5), 0.9, k > 4.5)
    let metal = select(0.0, 1.0, (k > 0.5 && k < 2.5) || (k > 3.5 && k < 4.5))
    # rod ids -> material ids: ivory 3, brass 4, tarnished 5, bristle 6, iron 7, cord 8, glass 9
    let mid = select(k + 3.0, 11.0, k > 9.5)
    # FINAL
    ggx(alb, rough, metal) + sheen(alb * 0.3, 0.5) + sss(alb * select(0.0, 0.7, k > 2.5 && k < 3.5), 0.2) + emit_lobe([0.45, 0.25, 0.09] * select(0.0, 1.0, k > 5.5 && k < 6.5))
  }
}

pub kind Bead @World (c: p3@World, r: m) {
  visible(ro, rd) = ray_sphere(ro, rd, c, r)
  trace(p) = length(p - c) - r
  material(p, n) {
    let catch = pow(max(dot(n, normalize([-0.35, 0.55, 0.75])), 0.0), 60.0)
    let alb = [0.012, 0.010, 0.009]
    let rough = 0.75
    let mid = 19.0
    # FINAL
    ggx(alb, rough, 0.0) + emit_lobe(rgb(3.2 * catch))
  }
}

pub kind Floor @World () {
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.5, 0]@World, [40, 0.5, 40])
  material(p, n) {
    let alb = [0.10, 0.11, 0.12]
    let rough = 0.8
    let mid = 16.0
    # FINAL
    ggx(alb, rough, 0.0)
  }
}

@@EXTRA_KINDS@@

fn hash(x: f) -> f {
  fract(sin(x * 12.9898) * 43758.5453)
}

# The figure: Hide plus the rods and beads that depend on the head's pose.
pub build fn odd(at: p3@World, yaw: f, tip: f, roll: f, stamp: f, whistle: f) {
  emit Hide(at: at, yaw: yaw, tip: tip, roll: roll, stamp: stamp, whistle: whistle)
  emit Cap(at: at, yaw: yaw, tip: tip, roll: roll)
@@EXTRA_EMITS@@
  # anchor badge on the band: shank, stock, flukes
@@BADGE@@
  # eyes
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    let e = hq([sx * @@EYEX@@, @@EYEY@@, @@EYEZ@@], tip, roll)
    emit Bead(c: wld(at, yaw, e), r: @@EYER@@)
  }
  # tusks: a curved capsule chain each, hanging down from the head's pose. Right: ivory with a brass ferrule on the tip.
  # Left: chipped short, a mismatched tarnished cap partway down.
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    let b = hq([sx * @@TBX@@, @@TBY@@, @@TBZ@@], tip, roll)
    let len = @@TL@@ * select(1.0, 0.92, s == 0)
    let m1 = b + [sx * 0.010, 0.0 - 0.28 * len, 0.40 * @@TZ@@]
    let m2 = b + [sx * 0.016, 0.0 - 0.56 * len, 0.76 * @@TZ@@]
    let m3 = b + [sx * 0.020, 0.0 - 0.80 * len, 0.96 * @@TZ@@]
    let t = b + [sx * 0.020, 0.0 - len, @@TZ@@]
    emit Rod(a: wld(at, yaw, b), b: wld(at, yaw, m1), r: 0.0150, mat: 0.0)
    emit Rod(a: wld(at, yaw, m1), b: wld(at, yaw, m2), r: 0.0125, mat: 0.0)
    emit Rod(a: wld(at, yaw, m2), b: wld(at, yaw, m3), r: select(0.0108, 0.0120, s == 0), mat: select(0.0, 2.0, s == 0))
    emit Rod(a: wld(at, yaw, m3), b: wld(at, yaw, t), r: select(0.0100, 0.0082, s == 0), mat: select(0.0, 1.0, s == 1))
  }
  # claws: dark horn rods on each toe
  build for s in 0..2 {
    let pw = select(0.0 - 1.0, 1.0, s == 1)
    let pr = select([0.0 - 0.17 + 0.07 * whistle, 0.05 + 0.14 * whistle, 0.28 - 0.07 * whistle], [0.15, 0.135 + 0.13 * stamp, 0.30 - 0.05 * stamp], s == 1)
    build for j in 0..4 {
      let dx = (f32(j) - 1.5) * 0.0225
      let tz = 0.064 + 0.008 * select(1.0, 0.0, j == 0 || j == 3)
      let b0 = pr + [dx, 0.0 - 0.012, tz + 0.012]
      let b1 = pr + [dx * 1.15, 0.0 - 0.016, tz + 0.034]
      emit Rod(a: wld(at, yaw, b0), b: wld(at, yaw, b1), r: 0.0042, mat: 10.0)
    }
  }
  # moustache bristles: short stiff rods on the pad ellipsoid of each side
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    build for i in 0..520 {
      let z = f32(i) + 7.0 * f32(s)
      let a = hash(z * 1.7) - 0.5
      let b = hash(z * 3.1 + 5.0) - 0.5
      # roots on the moustache slab (a rounded box: inner half-sizes hi, corner radius rr), spread over its whole front
      let u = normalize([sx * (0.12 + 1.5 * abs(a)), 1.5 * b + 0.15, 0.9])
      let hi = [@@SHX@@, @@SHY@@, @@SHZ@@]
      let surf = [0.0, @@PCY@@, @@PCZ@@] + max(min(u * 0.08, hi), 0.0 - hi) + u * @@SRR@@
      let nrm = u
      let dir = normalize(nrm * 0.95 + [sx * (0.20 + 0.3 * a), 0.0 - 0.75, 0.10 * b])
      let ln = 0.030 + 0.022 * hash(z * 9.3)
      let r0 = hq(surf - nrm * 0.004, tip, roll)
      let r1 = hq(surf + dir * ln, tip, roll)
      emit Rod(a: wld(at, yaw, r0), b: wld(at, yaw, r1), r: 0.0013, mat: 3.0)
    }
  }
}

# The desk: crate, ledger, ink pad, stamp, lantern.
pub build fn desk(at: p3@World, yaw: f, stamp: f) {
@@DESK@@
}

pub build fn ground() {
@@GROUND@@
  emit Sun(dir: dir(@@SUNDIR@@@World), color: @@SUNCOL@@)
  emit Sky(zenith: @@ZEN@@, horizon: @@HOR@@)
}

# Light: the sun (low, warm, behind to his right), the sky by the stock twelve-patch quadrature, and the lantern as a
# second unshadowed directional light from low in front on his left. Lobes stay broad, so the patches never show.
pub fn night(b: Bsdf, n: rgb, v: rgb, sun: rgb, shadow: f, ao: f) -> rgb {
  var c = rgb(0.0)
  for i in 0..15 {
    var l = rgb(0.0)
    var e = rgb(1.0)
    if i == 1 {
      l = sun
      e = sun_color() * shadow
    }
    if i == 14 {
      l = normalize(@@LAMPDIR@@)
      e = @@LAMP@@
    }
    if i >= 2 && i < 14 {
      l = sky_patch(u32(i - 2))
      e = sky_dome(l) * (0.85 * 1.0471976 * ao)
    }
    c = c + eval_bsdf(b, n, v, l) * e
  }
  c
}

# A scene lists these kinds in its own schedule (the engine cannot export a kind group, see LOG Engine gaps).
'''

def module(variant, headkey, body=BODY_A, name=None, extras=None, cfg=None, mask=False, chan=None):
    cfg = cfg or DAY
    hs = body["hs"]
    hd = HEADS[headkey](hs)
    ell = body["ell"]
    bl = "\n".join(f"    let b{i} = {E('q', c, r)}" for i, (c, r) in enumerate(ell))
    bsum = "b0"
    for i in range(1, len(ell)):
        bsum = f"smin({bsum}, b{i}, {f(body['k'])})"
    P = body["pivot"]
    pad_r = E("pw_pad", (0, 0, 0), (1, 1, 1))  # placeholder not used
    padr = E("q", (0.15, 0.10, 0.34), (.05, .024, .065))   # replaced below with column-dependent ellipsoid
    # paddles move with the arm columns: build them from ra / la with literal radii
    padr = f"(length(([q.x - ra.x, q.y - ra.y + 0.004, q.z - ra.z - 0.02]) * [20.0, 41.6667, 15.3846]) - 1.0) * 0.024"
    padl = f"(length(([q.x - la.x, q.y - la.y, q.z - la.z]) * [22.2222, 33.3333, 20.0]) - 1.0) * 0.030"
    cush = hd.get("cush_expr") or E("ha", *hd["cush_el"], hs)
    ne, nr = hd["nose_el"]
    nose = E("h", ne, nr, hs)
    badge = []
    bz = .0415
    def hr(a, b, r=.0017, m=1.0):
        return f"  emit Rod(a: wld(at, yaw, hq({v(tuple(x*hs for x in a))}, tip, roll)), b: wld(at, yaw, hq({v(tuple(x*hs for x in b))}, tip, roll)), r: {f(r)}, mat: {f(m)})"
    # anchor: ring, shank, stock, curved flukes
    by = .1025
    S = 1.35
    segs = [((0, by + S * .016, bz), (0, by - S * .012, bz)), ((-S * .0055, by + S * .009, bz), (S * .0055, by + S * .009, bz))]
    for sx in (-1, 1):
        pts = [(0, by - S * .012), (sx * S * .005, by - S * .0165), (sx * S * .011, by - S * .0155), (sx * S * .0155, by - S * .010), (sx * S * .0165, by - S * .004)]
        segs += [((a[0], a[1], bz), (b[0], b[1], bz)) for a, b in zip(pts, pts[1:])]
    ring = [(S * .0032 * math.cos(2 * math.pi * i / 6), by + S * .0192 + S * .0032 * math.sin(2 * math.pi * i / 6)) for i in range(7)]
    segs += [((a[0], a[1], bz), (b[0], b[1], bz)) for a, b in zip(ring, ring[1:])]
    for a, b in segs:
        badge.append(hr(a, b))
    ex = extras(body, hs, hd) if extras else dict(kinds="", emits="", desk="", sched=[], ground_emit="")
    t = TEMPLATE
    rep = {
        "BADGE": "\n".join(badge),
        "CDOME": E("h", (0, .109, -.018), (.062, .030, .060), hs), "CBAND": E("h", (0, .094, -.018), (.066, .016, .064), hs),
        "PKZ": f(.048 * hs), "PKC": v((0, .092 * hs, .048 * hs)), "PKH": v((.046 * hs, 0.0, .026 * hs)), "PKR": f(.004 * hs), "BANDY": f(.102 * hs),
        "ROLLS": "\n".join(f"    let rl{i+1} = {E('q', c, r)}" for i, (c, r) in enumerate([((0, .262, .048), (.100, .015, .070)), ((0, .236, .051), (.105, .016, .075)), ((0, .208, .050), (.110, .016, .080))])),
        "ARMS": ARMS, "EXTRA_KINDS": ex["kinds"], "EXTRA_EMITS": ex["emits"],
        "KINDS": ", ".join(["Hide", "Cap", "Rod", "Bead", "Floor"] + ex["sched"]),
        "GROUND": ex["ground_emit"] or "  emit Floor()", "DESK": ex.get("desk", "") or "  let unused = stamp",
        "CASTERS": ", ".join(["Hide", "Cap"] + [k for k in ex["sched"] if k in ("Coat", "Props")]),
        "SUNDIR": v(cfg["sun_dir"]), "SUNCOL": v(cfg["sun_col"]), "ZEN": v(cfg["zen"]), "HOR": v(cfg["hor"]), "LAMPDIR": v(cfg["lamp_dir"]), "LAMP": v(cfg["lamp_col"]),
        "VARIANT": variant, "MODNAME": name or f"walrus_{variant}", "PIVOT": v(P), "BODY": bl, "BSUM": bsum,
        "HEAD": hd["lines"], "PADR": padr, "PADL": padl, "CUSH": cush, "NOSE": nose,
        "SHX": f(.062 * hs), "SHY": f(.004 * hs), "SHZ": f(.004 * hs), "SRR": f(.030 * hs), "EYEX": f(hd["eye"][0] * hs), "EYEY": f(hd["eye"][1] * hs), "EYEZ": f(hd["eye"][2] * hs), "EYER": f(.0085 * hs),
        "TBX": f(hd["tb"][0] * hs), "TBY": f(hd["tb"][1] * hs), "TBZ": f(hd["tb"][2] * hs),
        "TL": f(body["tusk"]), "TZ": f(body["tz"]),
        "PCX": f(hd["pad_c"][0] * hs), "PCY": f(hd["pad_c"][1] * hs), "PCZ": f(hd["pad_c"][2] * hs),
        "PRX": f(hd["pad_r"][0] * hs), "PRY": f(hd["pad_r"][1] * hs), "PRZ": f(hd["pad_r"][2] * hs),
    }
    for k, val in rep.items():
        t = t.replace(f"@@{k}@@", val)
    if chan:
        t = channel(t, chan)
    return blackout(t) if mask else t

def channel(t, which):
    """Copy of a module whose every material returns one named channel flat (emission, unlit) instead of the lobes:
    which = albedo | rough | mask. Sky and sun are kept so the background reads; the figure is the data."""
    expr = {"albedo": "alb", "rough": "rgb(rough)", "mask": "idcol(mid)"}[which]
    out, i = [], 0
    while True:
        j = t.find("    # FINAL\n", i)
        if j < 0:
            out.append(t[i:]); break
        out.append(t[i:j])
        # skip the lobe expression: up to the line holding the block's closing brace at two spaces
        k = t.index("\n  }", j)
        out.append(f"    emit_lobe({expr})")
        i = k
    return "".join(out)

def blackout(t):
    """Silhouette module: every material emits black, the sky is white, no ground and no sun."""
    out, i = [], 0
    while True:
        j = t.find("  material(p, n)", i)
        if j < 0:
            out.append(t[i:]); break
        out.append(t[i:j])
        k = j + len("  material(p, n)")
        rest = t[k:].lstrip(" ")
        if rest.startswith("{"):
            depth, pos = 0, t.index("{", k)
            while True:
                c = t[pos]
                depth += (c == "{") - (c == "}")
                pos += 1
                if depth == 0: break
            i = pos
        else:
            i = t.index("\n", k)
        out.append("  material(p, n) = emit_lobe(rgb(0.0))")
    t = "".join(out)
    a = t.index("pub build fn ground() {")
    b = t.index("# Light: the sun")
    t = t[:a] + "pub build fn ground() {\n  emit Sun(dir: dir([-0.7, 0.5, 0.1]@World), color: [0.0, 0.0, 0.0])\n  emit Sky(zenith: [2.0, 2.0, 2.0], horizon: [2.0, 2.0, 2.0])\n}\n\n" + t[b:]
    return t

SCENE = '''# {what}
# parent: {parent}
use stdlib::integrators::direct::{{sun_sky}}
use stdlib::sky::environment::{{sky_color}}
use self::{mod}::{{odd, {desk}ground, {night}{kinds}}}
camera View {{ eye: {eye}@World, at: {at}@World, fov: {fov}deg }}
build {{
  odd([0.0, 0.0, 0.0]@World, {yaw}, {tip}, {roll}, {stamp}, {whistle})
{deskcall}  ground()
}}
schedule Main {{
  use_camera(View)
  cull_indirect({kinds})
  render_bundle(Vis64) {{ draw_indirect({kinds}) }}
  find_shadow_map({casters}, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: {light}, sun: {sundir})
  tonemap_aces(ColorHdr, sky: sky_color)
}}
'''
def kinds_of(extras=None, body=None):
    ex = extras(body or BODY_A, 1.0, HEADS["h1"](1.0)) if extras else dict(sched=[], desk="")
    ks = ["Hide", "Cap", "Rod", "Bead"] + ([] if "Pier" in ex["sched"] else ["Floor"]) + ex["sched"]
    cs = ["Hide", "Cap"] + [k for k in ex["sched"] if k in ("Coat", "Props")]
    return ks, cs, bool(ex.get("desk"))

def scene(what, parent, mod, eye, at, fov=36.0, yaw=0.0, tip=0.30, roll=0.07, stamp=0.0, whistle=0.8, extras=None, cfg=None):
    cfg = cfg or DAY
    light = cfg.get('light', 'sun_sky')
    ks, cs, hasdesk = kinds_of(extras)
    return SCENE.format(what=what, parent=parent, mod=mod, eye=v(eye), at=v(at), fov=f"{fov:.1f}", yaw=f(yaw), tip=f(tip),
                        roll=f(roll), stamp=f(stamp), whistle=f(whistle), kinds=", ".join(ks), casters=", ".join(cs),
                        desk="desk, " if hasdesk else "", deskcall="  desk([0.0, 0.0, 0.0]@World, yaw_d, stamp_d)\n".replace("yaw_d", f(yaw)).replace("stamp_d", f(stamp)) if hasdesk else "",
                        light=light, sundir=v(cfg["sun_dir"]), night="night, " if light == "night" else "")
