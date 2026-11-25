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
    return dict(slab=((0, -.030, .092), (.062, .004, .004), .030), qxw=.075, cush_expr=RB("h", (0, -.030, .092), (.092, .034, .034), .030, hs), lines=lines, eye=(.021, .041, .072), nose=(0, .026, .134), tb=(.044, -.038, .108),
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

def head_h4(hs, var=0):
    """A walrus face: a small domed skull, a stern brow, small eyes set high and wide, and a broad flat moustache slab wider
    than the skull that IS the lower face; two nostril pits on top of the slab; no snout ball."""
    SL = ((0, -.030, .060), (.112, .040, .046), .035)     # slab centre, half sizes, corner radius
    lines = f"""    let skull = {E("h", (0, .044, -.012), (.076, .054, .074), hs)}
    let ledge = capsule(hpw, {v((.006*hs, .064*hs, .040*hs))}@World, {v((.056*hs, .069*hs, .030*hs))}@World, {f(.0095*hs)})
    let bridge = {E("h", (0, .014, .060), (.022, .016, .028), hs)}
    let slab = {RB("h", SL[0], SL[1], SL[2], hs)}
    let groove = {RB("h", (0, -.030, .100), (.003, .040, .012), .002, hs)}
    let chin = {E("h", (0, -.066, .040), (.095, .026, .044), hs)}
    let sock = {E("ha", (.034, .047, .050), (.009, .008, .009), hs)}
    let lid = {E("ha", (.034, .0555, .052), (.0105, .0055, .009), hs)}
    let nost = {E("ha", (.016, .004, .097), (.0048, .0032, .009), hs)}
    let ridge1 = {E("h", (0, .082, .030), (.046, .005, .036), hs)}
    let ridge2 = {E("h", (0, .074, .042), (.050, .005, .030), hs)}
    let face0 = smin(smin(smin(smin(skull, ledge, {f(.010*hs)}), bridge, {f(.012*hs)}), slab, {f(.014*hs)}), chin, {f(.02*hs)})
    let face = smin(smin(face0, ridge1, {f(.006*hs)}), ridge2, {f(.006*hs)})
    let hh = smin(smax(smax(smax(face, 0.0 - sock, {f(.006*hs)}), 0.0 - groove, {f(.004*hs)}), 0.0 - nost, {f(.003*hs)}), lid, {f(.004*hs)})"""
    if var in (1, 2, 3, 4):
        # no beak: the nasal bridge is dropped (1), dropped with a taller domed skull and lower brow (2), or replaced by two nostril bosses (3)
        lines = lines.replace("smin(smin(smin(smin(skull, ledge, " + f(.010*hs) + "), bridge, " + f(.012*hs) + "), slab, " + f(.014*hs) + "), chin, " + f(.02*hs) + ")",
                              "smin(smin(smin(skull, ledge, " + f(.010*hs) + "), slab, " + f(.014*hs) + "), chin, " + f(.02*hs) + ")")
        if var == 2:
            lines = lines.replace(E("h", (0, .044, -.012), (.076, .054, .074), hs), E("h", (0, .050, -.012), (.076, .064, .074), hs))
            lines = lines.replace(f"{v((.006*hs, .064*hs, .040*hs))}@World, {v((.056*hs, .069*hs, .030*hs))}@World", f"{v((.006*hs, .060*hs, .040*hs))}@World, {v((.056*hs, .065*hs, .030*hs))}@World")
        if var in (3, 4):
            lines = lines.replace("    let face = smin(", "    let boss = smin(" + E("ha", (.016, .012, .090), (.011, .009, .013), hs) + ", " + E("h", (0, .006, .085), (.014, .012, .016), hs) + ", " + f(.006*hs) + ")\n    let face = smin(smin(", 1)
            lines = lines.replace("smin(smin(face0, ridge1, " + f(.006*hs) + "), ridge2, " + f(.006*hs) + ")", "smin(smin(face0, ridge1, " + f(.006*hs) + "), ridge2, " + f(.006*hs) + "), boss, " + f(.008*hs) + ")")
    eyep = (.034, .047, .052)
    if var == 4:
        # a middle head: N3's eyes, brow, bosses and pad, but a bigger skull (0.090 wide against 0.076, so the pad is 1.24 times the skull, not 1.47)
        lines = lines.replace(E("h", (0, .044, -.012), (.076, .054, .074), hs), E("h", (0, .040, -.012), (.090, .062, .078), hs))
        lines = lines.replace(E("ha", (.034, .047, .050), (.009, .008, .009), hs), E("ha", (.034, .047, .058), (.009, .008, .009), hs))
        lines = lines.replace(E("ha", (.034, .0555, .052), (.0105, .0055, .009), hs), E("ha", (.034, .0555, .060), (.0105, .0055, .009), hs))
        eyep = (.034, .047, .058)
    hi = (SL[1][0] - SL[2], SL[1][1] - SL[2], SL[1][2] - SL[2])
    return dict(cush_expr=RB("h", SL[0], SL[1], SL[2], hs), nose_expr=E("ha", (.016, .004, .097), (.0048, .0032, .009), hs),
                lines=lines, eye=eyep, tb=(.056, -.052, .084),
                slab=(SL[0], hi, SL[2]), pad_c=SL[0], pad_r=(.1, .04, .046), nose_el=((0, 0, 0), (1, 1, 1)), cush_el=((0, 0, 0), (1, 1, 1)))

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

BODY_K = dict(
    ell=[((0, .10, -.01), (.17, .10, .18)), ((0, .20, -.04), (.14, .14, .14)), ((0, .29, -.035), (.10, .08, .09)),
         ((0, .095, .045), (.12, .095, .10)), ((.062, .05, -.23), (.06, .042, .115)), ((-.062, .05, -.23), (.06, .042, .115)),
         ((0, .07, -.16), (.09, .06, .08))],
    k=.07, pivot=(0, .35, .14), hs=1.25, tusk=.23, tz=.05, tx=.12)

BODY_L = dict(BODY_K, ell=[((0, .10, -.01), (.165, .10, .17)), ((0, .20, -.04), (.13, .14, .13)), ((0, .29, -.035), (.09, .08, .085)), ((0, .095, .045), (.115, .095, .10)), ((.060, .05, -.23), (.06, .042, .115)), ((-.060, .05, -.23), (.06, .042, .115)), ((0, .07, -.16), (.09, .06, .08))])

HEADS = dict(h1=head_h1, h2=head_h2, h3=head_h3, h4=head_h4, h4n1=lambda hs: head_h4(hs, 1), h4n2=lambda hs: head_h4(hs, 2), h4n3=lambda hs: head_h4(hs, 3), h4m=lambda hs: head_h4(hs, 4))

ARMS = """    let ra = [0.13, 0.14 + 0.13 * stamp, 0.36 - 0.05 * stamp]
    let re = [0.17, 0.11 + 0.06 * stamp, 0.17]
    let la = [0.0 - 0.15 + 0.06 * whistle, 0.05 + 0.14 * whistle, 0.28 - 0.07 * whistle]
    let le = [0.0 - 0.17, 0.09 + 0.06 * whistle, 0.13]"""

DAY = dict(light="sun_sky", sun_dir=(-0.7, 0.5, 0.1), sun_col=(2.3, 1.55, 0.90), zen=(0.30, 0.42, 0.62), hor=(0.40, 0.46, 0.52),
           lamp_dir=(-0.55, -0.20, 0.80), lamp_col=(0.0, 0.0, 0.0))
# Night moods. sun_dir points toward the light. The lantern (lamp) is an unshadowed directional light from low in front on his left.
LANTERN = dict(light="night", sun_dir=(-0.60, 0.30, -0.70), sun_col=(1.6, 0.85, 0.40), zen=(0.020, 0.040, 0.095), hor=(0.075, 0.115, 0.165),
               lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(1.0, 0.55, 0.22))
MOON = dict(light="night", sun_dir=(0.70, 0.50, -0.20), sun_col=(0.95, 1.20, 1.55), zen=(0.06, 0.10, 0.20), hor=(0.17, 0.23, 0.34),
            lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(0.30, 0.38, 0.52), glow=1.0)
# r09's cold moon (the owner's pick of the front view): a dim blue moon key from behind his left, a very dark sky and a STRONG WARM lantern
# fill from low in front on his left (1.7, 0.95, 0.4), so the hide goes warm orange against deep blue. r15's MOON2 has 2x the key, 3-4x the sky
# and a cool fill (0.5, 0.62, 0.85) instead, which greys the hide.
R09MOON = dict(light="night", sun_dir=(0.55, 0.55, -0.62), sun_col=(0.50, 0.68, 1.00), zen=(0.03, 0.055, 0.12), hor=(0.09, 0.13, 0.19),
               lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(1.70, 0.95, 0.40), glow=1.0)
# r11 readability variants of the cold moon
MOON2 = dict(MOON, zen=(0.10, 0.16, 0.30), hor=(0.26, 0.34, 0.48), sun_col=(1.10, 1.40, 1.80), lamp_col=(0.50, 0.62, 0.85))
MOON3 = dict(MOON, sun_dir=(0.55, 0.60, 0.45), sun_col=(1.00, 1.30, 1.70), zen=(0.08, 0.13, 0.26), hor=(0.22, 0.30, 0.42), lamp_dir=(-0.60, 0.10, 0.60), lamp_col=(0.35, 0.45, 0.62))

DUSK = dict(light="night", sun_dir=(-0.80, 0.18, -0.55), sun_col=(2.4, 1.15, 0.45), zen=(0.060, 0.12, 0.22), hor=(0.45, 0.28, 0.20),
            lamp_dir=(-0.55, -0.15, 0.80), lamp_col=(0.45, 0.26, 0.10))

TUSKS_OLD = r'''  # tusks: a curved capsule chain each, hanging down from the head's pose. Right: ivory with a brass ferrule on the tip.
  # Left: chipped short, a mismatched tarnished cap partway down.
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    let b = hq([sx * @@TBX@@, @@TBY@@, @@TBZ@@], tip, roll)
    let len = @@TL@@ * select(1.0, 0.92, s == 0)
    let m1 = b + [sx * 0.28 * @@TX@@, 0.0 - 0.28 * len, 0.40 * @@TZ@@]
    let m2 = b + [sx * 0.62 * @@TX@@, 0.0 - 0.56 * len, 0.76 * @@TZ@@]
    let m3 = b + [sx * 0.90 * @@TX@@, 0.0 - 0.86 * len, 0.96 * @@TZ@@]
    let t = b + [sx * @@TX@@, 0.0 - len, @@TZ@@]
    emit Rod(a: wld(at, yaw, b), b: wld(at, yaw, m1), r: 0.0170, mat: 0.0)
    emit Rod(a: wld(at, yaw, m1), b: wld(at, yaw, m2), r: 0.0145, mat: 0.0)
    emit Rod(a: wld(at, yaw, m2), b: wld(at, yaw, m3), r: select(0.0125, 0.0135, s == 0), mat: select(0.0, 2.0, s == 0))
    emit Rod(a: wld(at, yaw, m3), b: wld(at, yaw, t), r: select(0.0115, 0.0095, s == 0), mat: select(0.0, 1.0, s == 1))
  }
'''
TUSK_EMIT = r'''  # tusks: thick ivory cones from under the pad, close together, widest at the root, tapering to a blunt point, hanging mostly down,
  # curving gently (a sine bulge forward, back at the tip) with the tips a little apart; eight tapered segments each.
  # Right: a small brass cap on the last eighth. Left: chipped 8 percent shorter, a small tarnished cap on the last eighth.
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    let b = hq([sx * @@TBX@@, @@TBY@@, @@TBZ@@], tip, roll)
    let len = @@TL@@ * select(1.0, 0.92, s == 0)
    build for k in 0..8 {
      let s0 = f32(k) / 8.0
      let s1 = f32(k + 1) / 8.0
      let p0 = b + [sx * @@TX@@ * s0 * s0, 0.0 - len * s0, @@TZ@@ * sin(3.14159 * s0)]
      let p1 = b + [sx * @@TX@@ * s1 * s1, 0.0 - len * s1, @@TZ@@ * sin(3.14159 * s1)]
      let capk = select(0.0, 0.0007, k == 7)
      emit Tusk(a: wld(at, yaw, p0), b: wld(at, yaw, p1), ra: @@TR0@@ * (1.0 - 0.80 * s0) + capk, rb: @@TR0@@ * (1.0 - 0.80 * s1) + capk, mat: select(0.0, select(1.0, 2.0, s == 0), k == 7))
    }
  }
'''
TUSK_KIND = r'''# Tusk segment: a tapered ivory cone, warm and satin (rough 0.55, albedo 0.40), with a small brass or tarnished cap on its last eighth.
pub kind Tusk @World (a: p3@World, b: p3@World, ra: m, rb: m, mat: f) {
  visible(ro, rd) = ray_round_cone(ro, rd, a, b, ra, rb)
  trace(p) = capsule(p, a, b, ra)
  material(p, n) {
    let k = floor(mat + 0.5)
    let alb = select(select([0.40, 0.32, 0.21], [0.75, 0.50, 0.20], k > 0.5), [0.38, 0.26, 0.12], k > 1.5)
    let rough = select(0.55, 0.45, k > 0.5)
    let metal = select(0.0, 1.0, k > 0.5)
    let mid = k + 3.0
    # FINAL
    ggx(alb, rough, metal) + sheen(alb * 0.25, 0.6) + emit_lobe(alb * lamp_glow(p, n))
  }
}
'''
FIBRE = r'''# Fibre lighting (after the whisker study): two shifted highlights along the quill's own axis, dark roots, light through it,
# and a soft knee so a lobe never returns more than 1 / 1.2 and a back-lit bundle cannot clip to white.
lobe fibre(root: rgb, tip: rgb, axis: rgb, u: f, thin: f, sun: rgb, mat: v4, n: rgb, v: rgb, l: rgb) {
  if dot(l, l) < 0.5 { return v4(rgb(0.0), 1.0) }
  let flip = mat.x
  let body = mix(root, tip, smoothstep(0.05, 0.95, u))
  let dark = mix(0.16, 1.0, smoothstep(0.0, 0.38, u))
  let tl = dot(axis, l)
  let kk = sqrt(max(1.0 - tl * tl, 0.0))
  let wrap = max(dot(n, l) + 0.45, 0.0) / 1.45
  let h = normalize(l + v)
  let t1 = normalize(axis + n * (0.14 * flip))
  let t2 = normalize(axis - n * (0.22 * flip))
  let s1 = sqrt(max(1.0 - dot(t1, h) * dot(t1, h), 0.0))
  let s2 = sqrt(max(1.0 - dot(t2, h) * dot(t2, h), 0.0))
  let glint = step(0.995, dot(l, normalize(sun)))
  let lum = dot(body, rgb(0.3, 0.59, 0.11))
  let rich = max(rgb(lum) + (body - rgb(lum)) * 1.7, rgb(0.0))
  let spec1 = rgb(0.9, 0.88, 0.8) * (pow(s1, 120.0) * glint * 0.8 + pow(s1, 16.0) * 0.02)
  let spec2 = rich * (pow(s2, 28.0) * 0.20)
  let back = pow(max(0.0 - dot(l, v), 0.0), 2.0)
  let glow = (body * 0.7 + rgb(0.04, 0.02, 0.0)) * (back * kk * (0.12 + 0.3 * thin))
  let diff = mix(body, rich * 1.25, mat.y) * (@@QDIFF@@ * (0.5 * kk + 0.5 * wrap))
  let c = (diff + spec1 + spec2) * dark + glow * (0.35 + 0.65 * dark)
  v4(c / (rgb(1.0) + c * 1.2), 1.0)
}

# One tapered segment of one moustache quill (a quill is four of them, curved).
pub kind Quill @World (a: p3@World, b: p3@World, ra: m, rb: m, tint: rgb, u0: f, u1: f) {
  visible(ro, rd) = ray_round_cone(ro, rd, a, b, ra, rb)
  trace(p) = capsule(p, a, b, ra)
  material(p, n) {
    let ab = (b - a).xyz
    let ln = max(length(ab), 0.000001)
    let axis = ab / ln
    let w = clamp(dot((p - a).xyz, axis) / ln, 0.0, 1.0)
    let u = mix(u0, u1, w)
    let alb = tint
    let rough = 0.5
    let mid = 6.0
    # FINAL
    fibre(tint * 0.55, mix(tint, [0.55, 0.42, 0.22], 0.3), axis, u, u, @@SUNDIR@@, [1.0, 0.3, 0.0, 0.0]) + emit_lobe(alb * lamp_glow(p, n))
  }
}
'''
QUILL_EMIT = r'''  # moustache quills: tapered and curved, rooted on a lattice over the slab, ivory to pale amber, fanning out and down,
  # longer at the sides (after the whisker study; @@QN@@ quills)
  build for sd in 0..2 {
    let sx = select(-1.0, 1.0, sd == 1)
    build for j in 0..@@QR@@ {
      build for i in 0..@@QC@@ {
        let jf = f32(j)
        let fi = f32(i)
        let xt = (fi + 0.5 * (jf - 2.0 * floor(0.5 * jf)) + 0.3) / f32(@@QC@@)
        let yt = (jf + 0.5) / f32(@@QR@@)
        let x = sx * (@@QX0@@ + xt * @@QXW@@)
        let y = @@QY0@@ - yt * @@QYH@@
        let ex = max(abs(x) - @@SHX@@, 0.0)
        let ey = max(abs(y - @@PCY@@) - @@SHY@@, 0.0)
        let zr = @@PCZ@@ + @@SHZ@@ + sqrt(max(@@SRR@@ * @@SRR@@ - ex * ex - ey * ey, 0.000001)) - 0.002
        let z0 = fi * 7.0 + jf * 13.0 + 3.0 * f32(sd)
        let h1 = hash(z0 * 1.7)
        let h2 = hash(z0 * 3.1 + 5.0)
        let h3 = hash(z0 * 5.3 + 1.0)
        let h4 = hash(z0 * 9.7 + 2.0)
        let nx = x - max(min(x, @@SHX@@), 0.0 - @@SHX@@)
        let ny = (y - @@PCY@@) - max(min(y - @@PCY@@, @@SHY@@), 0.0 - @@SHY@@)
        let nz = zr - @@PCZ@@ - @@SHZ@@
        let nrm = normalize([nx, ny, max(nz, 0.002)])
        let d = normalize(nrm * 0.80 + [sx * (0.10 + 0.55 * xt) + (h1 - 0.5) * 0.25, 0.0 - (0.40 + 0.25 * yt) + (h2 - 0.5) * 0.2, (h3 - 0.5) * 0.2])
        let len = (@@QL0@@ + @@QL1@@ * xt) * (0.75 + 0.5 * h4) * (0.85 + 0.35 * yt)
        let r0 = @@QRA@@ + 0.0010 * xt
        let down = [0.0, 0.0 - 1.0, 0.0]
        let drop = normalize(down - d * dot(d, down) + rgb(0.0000001))
        let cv = drop * (1.0 + 0.8 * h2) + normalize(cross(d, [0.0, 0.0, 1.0]) + rgb(0.0000001)) * ((h3 - 0.5) * 0.6) + [0.0 - sx * 0.25 * h2, 0.0, 0.0]
        let root = [x, y, zr]
        let tint = mix([0.80, 0.70, 0.46], [0.62, 0.45, 0.22], h4) * @@QDIM@@
        build for k in 0..4 {
          let s0 = f32(k) / 4.0
          let s1 = f32(k + 1) / 4.0
          let p0 = root + (d * s0 + cv * (0.5 * s0 * s0)) * len
          let p1 = root + (d * s1 + cv * (0.5 * s1 * s1)) * len
          emit Quill(a: wld(at, yaw, hq(p0, tip, roll)), b: wld(at, yaw, hq(p1, tip, roll)), ra: r0 * (1.0 - 0.92 * s0), rb: r0 * (1.0 - 0.92 * s1), tint: tint, u0: s0, u1: s1)
        }
      }
    }
  }
'''
BRISTLES_OLD = r'''  # moustache bristles: short stiff rods on the pad ellipsoid of each side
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
'''
GROOVES = ''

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


# The lantern as a warm accent: light from a point at the lantern (world position, figure at the origin facing +z) that
# falls off within about 30 cm, added as emission so it needs no light callback.
fn lamp_glow(p: p3@World, n: rgb) -> rgb {
  let dv = [0.235 - p.x, 0.080 - p.y, 0.43 - p.z]
  let dl = max(length(dv), 0.0001)
  rgb(1.0, 0.55, 0.22) * (max(dot(n, dv / dl), 0.0) * @@GLOWK@@ / (1.0 + 90.0 * dl * dl))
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
    let body0 = smax(smin(@@BSUM@@, rolls, 0.02), 0.0 - q.y, 0.01)
    # deep folds as geometry: slots carved across the throat and round each flipper root
@@GROOVES@@
    let sack = smax(body0, 0.0 - grooves, 0.004) + @@MICRO@@
@@HEAD@@
@@ARMS@@
    let armr = smin(smin(capsule(pw, [0.14, 0.15, 0.04]@World, [re.x, re.y, re.z]@World, 0.054), capsule(pw, [re.x, re.y, re.z]@World, [ra.x, ra.y, ra.z]@World, 0.040), 0.03), @@PADR@@, 0.02)
    let arml = smin(smin(capsule(pw, [0.0 - 0.14, 0.15, 0.04]@World, [le.x, le.y, le.z]@World, 0.054), capsule(pw, [le.x, le.y, le.z]@World, [la.x, la.y, la.z]@World, 0.040), 0.03), @@PADL@@, 0.02)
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
@@PORES@@
    let alb = mix(mix(skin_c, [0.30, 0.19, 0.12] * (0.6 + 0.8 * big) * (1.0 - 0.55 * pore), padm), [0.07, 0.04, 0.035], nosem)
    let rough = mix(mix(mix(0.92 - 0.22 * g, 0.62, belly), 0.90, padm), 0.32, nosem)
    let mid = padm * 1.0 + nosem * 2.0
    # FINAL
    ggx(alb, rough, 0.0) + sheen(alb * 0.35, 0.55) + sss(alb, 0.06) + emit_lobe(alb * lamp_glow(p, n))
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
    let pv = h - @@PLC@@
    let plaque = max(length([pv.x, pv.y]) - @@PLRAD@@, abs(pv.z) - @@PLT@@)
    min(smin(smin(dome, band, 0.004), peak, 0.004), plaque)
  }
  material(p, n) {
    let q = loc(p, at, yaw)
    let h = hf(q, tip, roll)
    let pq = h - @@PLC@@
    let plq = 1.0 - smoothstep(0.0, 0.0008, max(length([pq.x, pq.y]) - @@PLRAD@@, abs(pq.z) - @@PLT@@))
    let g = vnoise([p.x * 120.0, p.y * 120.0, p.z * 120.0])
    let leather = smoothstep(@@BANDY@@ + 0.006, @@BANDY@@ + 0.002, h.y)
    let felt = [0.030, 0.048, 0.044] * (0.8 + 0.4 * g)
    let alb = mix(mix(felt, [0.020, 0.016, 0.012], leather), [0.72, 0.48, 0.18], plq)
    let rough = mix(mix(0.92, 0.6, leather), 0.5, plq)
    let mid = mix(mix(10.0, 11.0, leather), 4.0, plq)
    # FINAL
    ggx(alb, rough, plq) + sheen(alb * 0.6 * (1.0 - plq), 0.5)
  }
}

# Rods: tusks (0), brass ferrules (1), tarnished brass (2), moustache bristles (3).
pub kind Rod @World (a: p3@World, b: p3@World, r: m, mat: f) {
  visible(ro, rd) = ray_capsule(ro, rd, a, b, r)
  trace(p) = capsule(p, a, b, r)
  material(p, n) {
    let k = floor(mat + 0.5)
    # 0 ivory, 1 brass, 2 tarnished brass, 3 bristle, 4 iron, 5 cord, 6 lantern glass
    let alb = select(select(select(select(select(select(select([0.50, 0.41, 0.27], [0.75, 0.50, 0.20], k > 0.5), [0.38, 0.26, 0.12], k > 1.5),
      [0.80, 0.64, 0.32], k > 2.5), [0.07, 0.07, 0.08], k > 3.5), [0.03, 0.025, 0.02], k > 4.5), [0.5, 0.4, 0.2], k > 5.5), [0.10, 0.08, 0.06], k > 9.5)
    let rough = select(select(select(0.62, 0.45, k > 0.5), 0.7, k > 2.5), 0.9, k > 4.5)
    let metal = select(0.0, 1.0, (k > 0.5 && k < 2.5) || (k > 3.5 && k < 4.5))
    # rod ids -> material ids: ivory 3, brass 4, tarnished 5, bristle 6, iron 7, cord 8, glass 9
    let mid = select(k + 3.0, 11.0, k > 9.5)
    # FINAL
    ggx(alb, rough, metal) + sheen(alb * 0.3, 0.5) + sss(alb * select(0.0, 0.7, k > 2.5 && k < 3.5), 0.2) + emit_lobe(alb * lamp_glow(p, n)) + emit_lobe([0.45, 0.25, 0.09] * select(0.0, 1.0, k > 5.5 && k < 6.5))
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
@@TUSKS@@
  # claws: dark horn rods on each toe
  build for s in 0..2 {
    let pw = select(0.0 - 1.0, 1.0, s == 1)
    let pr = select([0.0 - 0.15 + 0.06 * whistle, 0.05 + 0.14 * whistle, 0.28 - 0.07 * whistle], [0.13, 0.14 + 0.13 * stamp, 0.36 - 0.05 * stamp], s == 1)
    build for j in 0..4 {
      let dx = (f32(j) - 1.5) * 0.0225
      let tz = 0.064 + 0.008 * select(1.0, 0.0, j == 0 || j == 3)
      let b0 = pr + [dx, 0.0 - 0.012, tz + 0.012]
      let b1 = pr + [dx * 1.15, 0.0 - 0.016, tz + 0.034]
      emit Rod(a: wld(at, yaw, b0), b: wld(at, yaw, b1), r: 0.0042, mat: 10.0)
    }
  }
@@BRISTLES@@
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

def module(variant, headkey, body=BODY_A, name=None, extras=None, cfg=None, mask=False, chan=None, quills=None, micro=0.0, grooves=True, qra=.0020, tusk2=False, qdim=1.0):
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
    nose = hd.get("nose_expr") or E("h", ne, nr, hs)
    badge = []
    bz = .0385
    def hr(a, b, r=.0017, m=1.0):
        return f"  emit Rod(a: wld(at, yaw, hq({v(tuple(x*hs for x in a))}, tip, roll)), b: wld(at, yaw, hq({v(tuple(x*hs for x in b))}, tip, roll)), r: {f(r)}, mat: {f(m)})"
    # anchor: ring, shank, stock, curved flukes
    by = .117
    S = .85
    segs = [((0, by + S * .016, bz), (0, by - S * .012, bz)), ((-S * .0055, by + S * .009, bz), (S * .0055, by + S * .009, bz))]
    for sx in (-1, 1):
        pts = [(0, by - S * .012), (sx * S * .005, by - S * .0165), (sx * S * .011, by - S * .0155), (sx * S * .0155, by - S * .010), (sx * S * .0165, by - S * .004)]
        segs += [((a[0], a[1], bz), (b[0], b[1], bz)) for a, b in zip(pts, pts[1:])]
    ring = [(S * .0032 * math.cos(2 * math.pi * i / 6), by + S * .0192 + S * .0032 * math.sin(2 * math.pi * i / 6)) for i in range(7)]
    segs += [((a[0], a[1], bz), (b[0], b[1], bz)) for a, b in zip(ring, ring[1:])]
    # the brass roundel is part of the Cap kind (a flat plaque); the anchor is drawn on it in dark iron
    for a, b in segs:
        badge.append(hr((a[0], a[1], bz + .0035), (b[0], b[1], bz + .0035), .0021, 4.0))
    ex = extras(body, hs, hd) if extras else dict(kinds="", emits="", desk="", sched=[], ground_emit="")
    GROOVES_TXT = (GROOVES.replace('E("ha_q"', 'E("ha_q"')) if grooves else "    let grooves = 1.0"
    if grooves:
        GROOVES_TXT = "\n".join([
            "    let qa = [abs(q.x), q.y, q.z]",
            f"    let gv1 = {E('q', (0, .222, .135), (.095, .0035, .045))}",
            f"    let gv2 = {E('q', (0, .248, .120), (.085, .0035, .040))}",
            f"    let gv3 = {E('q', (0, .196, .150), (.100, .0035, .045))}",
            f"    let gr = {E('qa', (.118, .165, .095), (.004, .045, .045))}",
            f"    let gr2 = {E('qa', (.130, .125, .105), (.004, .040, .040))}",
            "    let grooves = smin(smin(smin(gv1, gv2, 0.004), gv3, 0.004), smin(gr, gr2, 0.004), 0.004)"])
    MICRO_TXT = f"{micro:.4f} * sin(q.x * 120.0 + q.z * 60.0) * sin(q.y * 100.0 - q.z * 80.0)" if micro else "0.0"
    TUSKS_TXT = TUSKS_OLD
    if tusk2:
        TUSKS_TXT = TUSK_EMIT
        ex["kinds"] = ex["kinds"] + "\n" + TUSK_KIND
        ex["sched"] = ex["sched"] + ["Tusk"]
        hd = dict(hd, tb=(body.get("tbx", .028), hd["tb"][1], hd["tb"][2]))
    qn = 0
    PORES_TXT = "    let pore = 0.0"
    if quills:
        QR, QC = quills
        _dx, _dy = hd.get('qxw', .100) * hs / QC, .056 * hs / QR
        PORES_TXT = "\n".join([
            f"    let prj = clamp(floor(({f(-.006*hs)} - h.y) / {f(_dy)}), 0.0, {QR-1}.0)",
            "    let prodd = prj - 2.0 * floor(0.5 * prj)",
            f"    let pri = clamp(floor((abs(h.x) - {f(.012*hs)}) / {f(_dx)} - 0.3 - 0.5 * prodd + 0.5), 0.0, {QC-1}.0)",
            f"    let pnx = {f(.012*hs)} + (pri + 0.5 * prodd + 0.3) * {f(_dx)}",
            f"    let pny = {f(-.006*hs)} - (prj + 0.5) * {f(_dy)}",
            f"    let pore = padm * exp(0.0 - ((abs(h.x) - pnx) * (abs(h.x) - pnx) + (h.y - pny) * (h.y - pny)) / {f((.0012*hs)**2)})"])
        qn = 2 * QR * QC
        sl = hd["slab"]
        (pcx, pcy, pcz), (shx, shy, shz), srr = sl
        qt = QUILL_EMIT
        for k2, v2 in {"QR": str(QR), "QC": str(QC), "QN": str(qn), "QX0": f(.012 * hs), "QXW": f(hd.get("qxw", .100) * hs), "QY0": f(-.006 * hs), "QYH": f(.056 * hs),
                       "SHX": f(shx * hs), "SHY": f(shy * hs), "PCY": f(pcy * hs), "PCZ": f(pcz * hs), "SHZ": f(shz * hs), "SRR": f(srr * hs),
                       "QL0": f(.030), "QL1": f(.034), "QRA": f(qra)}.items():
            qt = qt.replace(f"@@{k2}@@", v2)
        BRISTLE_TXT = qt
        ex["kinds"] = ex["kinds"] + "\n" + FIBRE
        ex["sched"] = ex["sched"] + ["Quill"]
    else:
        BRISTLE_TXT = BRISTLES_OLD
    t = TEMPLATE
    rep = {
        "BADGE": "\n".join(badge),
        "CDOME": E("h", (0, .109, -.018), (.062, .030, .060), hs), "CBAND": E("h", (0, .094, -.018), (.066, .016, .064), hs),
        "PLC": v((0, .1195 * hs, .0385 * hs)), "PLRAD": f(.0165 * hs), "PLT": f(.003 * hs), "PKZ": f(.048 * hs), "PKC": v((0, .092 * hs, .048 * hs)), "PKH": v((.046 * hs, 0.0, .026 * hs)), "PKR": f(.004 * hs), "BANDY": f(.102 * hs),
        "ROLLS": "\n".join(f"    let rl{i+1} = {E('q', c, r)}" for i, (c, r) in enumerate([((0, .262, .048), (.082, .015, .070)), ((0, .236, .051), (.088, .016, .075)), ((0, .208, .050), (.092, .016, .080))])),
        "TUSKS": TUSKS_TXT, "QDIM": f(qdim), "QDIFF": f(0.30 * (qdim if qdim < 1.0 else 1.0) * (0.75 if qdim < 1.0 else 1.0)), "TR0": f(body.get("tr0", .022)), "BRISTLES": BRISTLE_TXT, "PORES": PORES_TXT, "GROOVES": GROOVES_TXT, "MICRO": MICRO_TXT, "QN": str(qn), "SUNDIR": v(cfg["sun_dir"]), "GLOWK": f(cfg.get("glow", 1.0)),
        "ARMS": ARMS, "EXTRA_KINDS": ex["kinds"], "EXTRA_EMITS": ex["emits"],
        "KINDS": ", ".join(["Hide", "Cap", "Rod", "Bead", "Floor"] + ex["sched"]),
        "GROUND": ex["ground_emit"] or "  emit Floor()", "DESK": ex.get("desk", "") or "  let unused = stamp",
        "CASTERS": ", ".join(["Hide", "Cap"] + [k for k in ex["sched"] if k in ("Coat", "Props")]),
        "SUNDIR": v(cfg["sun_dir"]), "SUNCOL": v(cfg["sun_col"]), "ZEN": v(cfg["zen"]), "HOR": v(cfg["hor"]), "LAMPDIR": v(cfg["lamp_dir"]), "LAMP": v(cfg["lamp_col"]),
        "VARIANT": variant, "MODNAME": name or f"walrus_{variant}", "PIVOT": v(P), "BODY": bl, "BSUM": bsum,
        "HEAD": hd["lines"], "PADR": padr, "PADL": padl, "CUSH": cush, "NOSE": nose,
        "SHX": f(.062 * hs), "SHY": f(.004 * hs), "SHZ": f(.004 * hs), "SRR": f(.030 * hs), "EYEX": f(hd["eye"][0] * hs), "EYEY": f(hd["eye"][1] * hs), "EYEZ": f(hd["eye"][2] * hs), "EYER": f(.0068 * hs),
        "TBX": f(hd["tb"][0] * hs), "TBY": f(hd["tb"][1] * hs), "TBZ": f(hd["tb"][2] * hs),
        "TL": f(body["tusk"]), "TZ": f(body["tz"]), "TX": f(body.get("tx", 0.02)),
        "PCX": f(hd["pad_c"][0] * hs), "PCY": f(hd["pad_c"][1] * hs), "PCZ": f(hd["pad_c"][2] * hs),
        "PRX": f(hd["pad_r"][0] * hs), "PRY": f(hd["pad_r"][1] * hs), "PRZ": f(hd["pad_r"][2] * hs),
    }
    for _pass in range(2):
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
def kinds_of(extras=None, body=None, quills=False, tusk2=False):
    ex = extras(body or BODY_A, 1.0, HEADS["h1"](1.0)) if extras else dict(sched=[], desk="")
    ks = ["Hide", "Cap", "Rod", "Bead"] + (["Quill"] if quills else []) + (["Tusk"] if tusk2 else []) + ([] if "Pier" in ex["sched"] else ["Floor"]) + ex["sched"]
    cs = ["Hide", "Cap"] + [k for k in ex["sched"] if k in ("Coat", "Props")]
    return ks, cs, bool(ex.get("desk"))

def scene(what, parent, mod, eye, at, fov=36.0, yaw=0.0, tip=0.30, roll=0.07, stamp=0.0, whistle=0.8, extras=None, cfg=None, quills=False, tusk2=False):
    cfg = cfg or DAY
    light = cfg.get('light', 'sun_sky')
    ks, cs, hasdesk = kinds_of(extras, quills=quills, tusk2=tusk2)
    return SCENE.format(what=what, parent=parent, mod=mod, eye=v(eye), at=v(at), fov=f"{fov:.1f}", yaw=f(yaw), tip=f(tip),
                        roll=f(roll), stamp=f(stamp), whistle=f(whistle), kinds=", ".join(ks), casters=", ".join(cs),
                        desk="desk, " if hasdesk else "", deskcall="  desk([0.0, 0.0, 0.0]@World, yaw_d, stamp_d)\n".replace("yaw_d", f(yaw)).replace("stamp_d", f(stamp)) if hasdesk else "",
                        light=light, sundir=v(cfg["sun_dir"]), night="night, " if light == "night" else "")
