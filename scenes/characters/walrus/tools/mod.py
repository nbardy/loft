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
    let ledge = {RB("ha", (.032, .060, .054), (.026, .008, .020), .008, hs)}
    let snout = {E("h", (0, .010, .082), (.036, .030, .040), hs)}
    let slab = {RB("h", (0, -.030, .092), (.075, .030, .024), .030, hs)}
    let groove = {RB("h", (0, -.030, .118), (.002, .030, .020), .002, hs)}
    let chin = {E("h", (0, -.062, .062), (.060, .028, .048), hs)}
    let nose = {E("h", (0, .024, .120), (.026, .018, .016), hs)}
    let sock = {E("ha", (.026, .040, .070), (.011, .010, .010), hs)}
    let lid = {E("ha", (.026, .049, .072), (.013, .006, .010), hs)}
    let face = smin(smin(smin(smin(smin(skull, ledge, {f(.010*hs)}), snout, {f(.015*hs)}), slab, {f(.012*hs)}), chin, {f(.02*hs)}), nose, {f(.01*hs)})
    let hh = smin(smax(smax(face, 0.0 - sock, {f(.006*hs)}), 0.0 - groove, {f(.004*hs)}), lid, {f(.004*hs)})"""
    return dict(lines=lines, eye=(.026, .040, .071), nose=(0, .024, .134), tb=(.044, -.038, .108),
                pad_c=(.042, -.030, .094), pad_r=(.062, .044, .042), nose_el=((0, .024, .120), (.026, .018, .016)),
                cush_el=((.034, -.028, .095), (.052, .040, .036)))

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

HEADS = dict(h1=head_h1, h2=head_h2, h3=head_h3)

ARMS = """    let ra = [0.14, 0.17 + 0.13 * stamp, 0.32 - 0.05 * stamp]
    let re = [0.20, 0.14 + 0.08 * stamp, 0.17]
    let la = [0.0 - 0.14 + 0.05 * whistle, 0.10 + 0.115 * whistle, 0.30 - 0.09 * whistle]
    let le = [0.0 - 0.22 + 0.02 * whistle, 0.10 + 0.07 * whistle, 0.14]"""

TEMPLATE = r'''# Harbour-master Odd Brasstusk (module, variant @@VARIANT@@): the character. A scene is a camera plus
#   use self::@@MODNAME@@::{odd, ground, Harbour}
#   build { odd(at, yaw, tip, roll, stamp, whistle); ground() }
use stdlib::integrators::direct::{sun_sky}
use stdlib::sky::environment::{sky_color, sky_patch, sky_dome}
use stdlib::sdf::solid::{smin, box_sdf, round_box, capsule}
use stdlib::geometry::analytic::{ray_ground, ray_sphere, ray_capsule}
use stdlib::materials::bsdf::{ggx, sheen, emit_lobe}
use stdlib::noise::value::{vnoise}

pub const SunDir = [-0.7, 0.5, 0.1]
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

# Hide: wrapped diffuse with a broad rough lobe. `tilt` bends the normal for creases.
lobe skin(albedo: rgb, tilt: rgb, n: rgb, v: rgb, l: rgb) {
  let m = normalize(n + tilt)
  let wrap = max(dot(m, l) + 0.25, 0.0) / 1.5625
  let nl = max(dot(m, l), 0.0)
  let h = normalize(v + l)
  let nh = max(dot(m, h), 0.0)
  let spec = 0.03 * pow(nh, 6.0) * nl
  v4(albedo * (0.318309886 * wrap) + rgb(spec), 1.0)
}

pub kind Hide @World (at: p3@World, yaw: f, tip: f, roll: f, stamp: f, whistle: f) {
  trace(p) {
    let q = loc(p, at, yaw)
    let pw = [q.x, q.y, q.z]@World
    let h = hf(q, tip, roll)
    let ha = [abs(h.x), h.y, h.z]
@@BODY@@
    let sack = smax(@@BSUM@@, 0.0 - q.y, 0.01)
@@HEAD@@
@@ARMS@@
    let armr = smin(smin(capsule(pw, [0.16, 0.20, 0.06]@World, [re.x, re.y, re.z]@World, 0.052), capsule(pw, [re.x, re.y, re.z]@World, [ra.x, ra.y, ra.z]@World, 0.040), 0.03), @@PADR@@, 0.02)
    let arml = smin(smin(capsule(pw, [0.0 - 0.16, 0.20, 0.06]@World, [le.x, le.y, le.z]@World, 0.052), capsule(pw, [le.x, le.y, le.z]@World, [la.x, la.y, la.z]@World, 0.040), 0.03), @@PADL@@, 0.02)
    smin(sack, smin(hh, smin(armr, arml, 0.01), 0.03), 0.03)
  }
  material(p, n) {
    let q = loc(p, at, yaw)
    let h = hf(q, tip, roll)
    let ha = [abs(h.x), h.y, h.z]
    let cush = @@CUSH@@
    let nose = @@NOSE@@
    let padm = 1.0 - smoothstep(0.0, 0.012, cush)
    let nosem = 1.0 - smoothstep(0.0, 0.003, nose)
    let belly = smoothstep(0.02, 0.14, q.z) * (1.0 - smoothstep(0.17, 0.27, q.y))
    let g = vnoise([p.x * 40.0, p.y * 40.0, p.z * 40.0])
    let skin_c = mix([0.20, 0.095, 0.050], [0.30, 0.15, 0.11], belly) * (0.85 + 0.3 * g)
    let c = mix(mix(skin_c, [0.50, 0.38, 0.18], padm), [0.03, 0.02, 0.02], nosem)
    skin(c, rgb(0.0))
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
    skin(mix(felt, [0.020, 0.016, 0.012], leather), rgb(0.0))
  }
}

# Rods: tusks (0), brass ferrules (1), tarnished brass (2), moustache bristles (3).
pub kind Rod @World (a: p3@World, b: p3@World, r: m, mat: f) {
  visible(ro, rd) = ray_capsule(ro, rd, a, b, r)
  trace(p) = capsule(p, a, b, r)
  material(p, n) {
    let ivory = mat < 0.5
    let brass = mat > 0.5 && mat < 1.5
    let tarn = mat > 1.5 && mat < 2.5
    let alb = select(select(select([0.55, 0.45, 0.22], [0.38, 0.26, 0.12], tarn), [0.75, 0.50, 0.20], brass), [0.60, 0.52, 0.36], ivory)
    let rough = select(select(0.7, 0.35, brass || tarn), 0.5, ivory)
    ggx(alb, rough, select(0.0, 1.0, brass || tarn))
  }
}

pub kind Bead @World (c: p3@World, r: m) {
  visible(ro, rd) = ray_sphere(ro, rd, c, r)
  trace(p) = length(p - c) - r
  material(p, n) {
    let catch = pow(max(dot(n, normalize([-0.35, 0.55, 0.75])), 0.0), 60.0)
    ggx([0.015, 0.012, 0.010], 0.2, 0.0) + emit_lobe(rgb(3.0 * catch))
  }
}

pub kind Floor @World () {
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.5, 0]@World, [40, 0.5, 40])
  material(p, n) = ggx([0.10, 0.11, 0.12], 0.8, 0.0)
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
    let m1 = b + [sx * 0.007, 0.0 - 0.28 * len, 0.40 * @@TZ@@]
    let m2 = b + [sx * 0.010, 0.0 - 0.56 * len, 0.76 * @@TZ@@]
    let m3 = b + [sx * 0.008, 0.0 - 0.80 * len, 0.96 * @@TZ@@]
    let t = b + [sx * 0.004, 0.0 - len, @@TZ@@]
    emit Rod(a: wld(at, yaw, b), b: wld(at, yaw, m1), r: 0.0150, mat: 0.0)
    emit Rod(a: wld(at, yaw, m1), b: wld(at, yaw, m2), r: 0.0125, mat: 0.0)
    emit Rod(a: wld(at, yaw, m2), b: wld(at, yaw, m3), r: select(0.0108, 0.0120, s == 0), mat: select(0.0, 2.0, s == 0))
    emit Rod(a: wld(at, yaw, m3), b: wld(at, yaw, t), r: select(0.0100, 0.0082, s == 0), mat: select(0.0, 1.0, s == 1))
  }
  # moustache bristles: short stiff rods on the pad ellipsoid of each side
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    build for i in 0..150 {
      let z = f32(i) + 7.0 * f32(s)
      let a = hash(z * 1.7) - 0.5
      let b = hash(z * 3.1 + 5.0) - 0.5
      let n0 = normalize([0.9 * a + sx * 0.25, 0.8 * b - 0.35, 1.0])
      let c = [sx * @@PCX@@, @@PCY@@, @@PCZ@@]
      let rr = [@@PRX@@, @@PRY@@, @@PRZ@@]
      let surf = c + n0 * rr
      let nrm = normalize(n0 / rr)
      let dir = normalize(nrm + [sx * 0.15 * a, 0.0 - 0.35, 0.10 * b])
      let ln = 0.016 + 0.014 * hash(z * 9.3)
      let r0 = hq(surf - dir * 0.004, tip, roll)
      let r1 = hq(surf + dir * ln, tip, roll)
      emit Rod(a: wld(at, yaw, r0), b: wld(at, yaw, r1), r: 0.0011, mat: 3.0)
    }
  }
}

pub build fn ground() {
@@GROUND@@
  emit Sun(dir: dir([-0.7, 0.5, 0.1]@World), color: [2.3, 1.55, 0.90])
  emit Sky(zenith: [0.30, 0.42, 0.62], horizon: [0.40, 0.46, 0.52])
}

# Light: the sun (low, warm, behind to his right), the sky by the stock twelve-patch quadrature, and the lantern as a
# second unshadowed directional light from low in front on his left. Lobes stay broad, so the patches never show.
fn night(b: Bsdf, n: rgb, v: rgb, sun: rgb, shadow: f, ao: f) -> rgb {
  var c = rgb(0.0)
  for i in 0..15 {
    var l = rgb(0.0)
    var e = rgb(1.0)
    if i == 1 {
      l = sun
      e = sun_color() * shadow
    }
    if i == 14 {
      l = normalize([0.0 - 0.55, 0.0 - 0.20, 0.80])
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

pub schedule Harbour {
  use_camera(View)
  cull_indirect(@@KINDS@@)
  render_bundle(Vis64) { draw_indirect(@@KINDS@@) }
  find_shadow_map(@@CASTERS@@, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: @@LIGHT@@, sun: [-0.7, 0.5, 0.1])
  tonemap_aces(ColorHdr, sky: sky_color)
}
'''

def module(variant, headkey, body=BODY_A, name=None, extras=None, light='sun_sky', lamp=(0.0, 0.0, 0.0)):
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
    ce, cr = hd["cush_el"]
    cush = E("ha", ce, cr, hs)
    ne, nr = hd["nose_el"]
    nose = E("h", ne, nr, hs)
    badge = []
    bz = .0705
    def hr(a, b, r=.0011, m=1.0):
        return f"  emit Rod(a: wld(at, yaw, hq({v(tuple(x*hs for x in a))}, tip, roll)), b: wld(at, yaw, hq({v(tuple(x*hs for x in b))}, tip, roll)), r: {f(r)}, mat: {f(m)})"
    for a, b in [((0, .096, bz), (0, .077, bz)), ((-.006, .091, bz), (.006, .091, bz)), ((-.008, .080, bz), (0, .076, bz)), ((.008, .080, bz), (0, .076, bz)), ((-.008, .080, bz), (-.008, .083, bz)), ((.008, .080, bz), (.008, .083, bz))]:
        badge.append(hr(a, b))
    ex = extras(body, hs, hd) if extras else dict(kinds="", emits="", sched=[], ground_emit="")
    t = TEMPLATE
    rep = {
        "BADGE": "\n".join(badge),
        "CDOME": E("h", (0, .097, .004), (.062, .030, .060), hs), "CBAND": E("h", (0, .082, .004), (.066, .016, .064), hs),
        "PKZ": f(.066 * hs), "PKC": v((0, .080 * hs, .066 * hs)), "PKH": v((.046 * hs, 0.0, .026 * hs)), "PKR": f(.004 * hs), "BANDY": f(.090 * hs),
        "ARMS": ARMS, "EXTRA_KINDS": ex["kinds"], "EXTRA_EMITS": ex["emits"],
        "KINDS": ", ".join(["Hide", "Cap", "Rod", "Bead", "Floor"] + ex["sched"]),
        "GROUND": ex["ground_emit"] or "  emit Floor()",
        "CASTERS": ", ".join(["Hide", "Cap"] + [k for k in ex["sched"] if k in ("Coat", "Props", "Pier")]),
        "LIGHT": light, "LAMP": v(lamp),
        "VARIANT": variant, "MODNAME": name or f"walrus_{variant}", "PIVOT": v(P), "BODY": bl, "BSUM": bsum,
        "HEAD": hd["lines"], "PADR": padr, "PADL": padl, "CUSH": cush, "NOSE": nose,
        "EYEX": f(hd["eye"][0] * hs), "EYEY": f(hd["eye"][1] * hs), "EYEZ": f(hd["eye"][2] * hs), "EYER": f(.0078 * hs),
        "TBX": f(hd["tb"][0] * hs), "TBY": f(hd["tb"][1] * hs), "TBZ": f(hd["tb"][2] * hs),
        "TL": f(body["tusk"]), "TZ": f(body["tz"]),
        "PCX": f(hd["pad_c"][0] * hs), "PCY": f(hd["pad_c"][1] * hs), "PCZ": f(hd["pad_c"][2] * hs),
        "PRX": f(hd["pad_r"][0] * hs), "PRY": f(hd["pad_r"][1] * hs), "PRZ": f(hd["pad_r"][2] * hs),
    }
    for k, val in rep.items():
        t = t.replace(f"@@{k}@@", val)
    return t

SCENE = '''# {what}
# parent: {parent}
use self::{mod}::{{odd, ground, Harbour}}
camera View {{ eye: {eye}@World, at: {at}@World, fov: {fov}deg }}
build {{
  odd([0.0, 0.0, 0.0]@World, {yaw}, {tip}, {roll}, {stamp}, {whistle})
  ground()
}}
'''
def scene(what, parent, mod, eye, at, fov=36.0, yaw=0.0, tip=0.30, roll=0.07, stamp=0.0, whistle=0.8):
    return SCENE.format(what=what, parent=parent, mod=mod, eye=v(eye), at=v(at), fov=f"{fov:.1f}", yaw=f(yaw), tip=f(tip),
                        roll=f(roll), stamp=f(stamp), whistle=f(whistle))
