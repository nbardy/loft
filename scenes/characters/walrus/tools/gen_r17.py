"""Round 17 (fifth pass, one sheet): the r09 character exactly (its frozen module rounds/r09/walrus_l2.loft, head, body, tusks, cap, camera, moon light)
with ONLY the moustache hairs replaced: r09's root layout (520 per side over the whole front of the rounded slab, the same hash) but each hair is a
curved tapered four-segment quill (fibre lobe from the whisker study) that leaves the surface along its normal and bends down under gravity, longer
toward the outer sides, lengths varied by hash, thinner than r15's. Scene 6 also swaps r09's capsule tusks for tapered curved cones (r15 construction)
at r09's length and placement."""
import os, sys, re, shutil
sys.path.insert(0, os.path.dirname(__file__))
import mod
OUT = "rounds/r17"
os.makedirs(OUT, exist_ok=True)
R09 = open("rounds/r09/walrus_l2.loft").read()
HAIR_START = "  # moustache bristles: short stiff rods on the pad ellipsoid of each side\n"
a = R09.index(HAIR_START); b = R09.index("}\n\n# The desk:")
OLD_HAIRS = R09[a:b]
assert "0.0806, 0.0052, 0.0052" in OLD_HAIRS

FIBRE = mod.FIBRE.replace("@@SUNDIR@@", "[0.5500, 0.5500, -0.6200]").replace("@@QDIFF@@", "0.3000")
QUILL_KIND = FIBRE[FIBRE.index("# One tapered segment"):].replace(" + emit_lobe(alb * lamp_glow(p, n))", "")
FIBRE_LOBE = FIBRE[:FIBRE.index("# One tapered segment")]
TUSK_KIND = mod.TUSK_KIND.replace(" + emit_lobe(alb * lamp_glow(p, n))", "")

DRAPE = '''# Hairs lie over the pad, not in it: a point inside 2.4 mm of the rounded slab surface is pushed out along the slab's normal.
fn drape(p: rgb) -> rgb {
  let q = p - [0.0, 0.0 - 0.0390, 0.1196]
  let hi = [0.0806, 0.0052, 0.0052]
  let w = q - max(min(q, hi), 0.0 - hi)
  let dl = max(length(w), 0.000001)
  p + w * (max(0.0414 - dl, 0.0) / dl)
}

'''
HAIRS = '''  # moustache hairs: r09's root layout (the whole front of the rounded slab), each hair a curved tapered quill that leaves along the surface
  # normal and bends down under its own weight; longer toward the outer sides, length varied by hash (+-30 percent), @@NH@@ per side
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    build for i in 0..@@NH@@ {
      let z = f32(i) + 7.0 * f32(s)
      let a = hash(z * 1.7) - 0.5
      let b = hash(z * 3.1 + 5.0) - 0.5
      let h4 = hash(z * 9.3)
      let h5 = hash(z * 5.9 + 2.0)
      let h6 = hash(z * 2.3 + 8.0)
      let u = normalize([sx * (0.12 + 1.5 * abs(a)), 1.5 * b + 0.15, 0.9])
      let hi = [0.0806, 0.0052, 0.0052]
      let root = [0.0, -0.0390, 0.1196] + max(min(u * 0.08, hi), 0.0 - hi) + u * 0.0390 - u * 0.002
      let xo = clamp(abs(root.x) / 0.115, 0.0, 1.0)
      let d = normalize(u * @@LEAVE@@ + [sx * (0.10 + 0.40 * xo) + (h5 - 0.5) * 0.3, 0.0 - @@DDOWN@@ + (h6 - 0.5) * 0.2, (h6 - 0.5) * 0.2])
      let len = (@@L0@@ + @@L1@@ * xo) * (0.70 + 0.60 * h4)
      let r0 = @@R0@@ * (0.8 + 0.4 * h5)
      let down = [0.0, 0.0 - 1.0, 0.0]
      let drop = normalize(down - d * dot(d, down) + rgb(0.0000001))
      let cv = drop * (@@DROOP@@ * (0.7 + 1.1 * h4)) + [(h6 - 0.5) * 0.5, 0.0, (h5 - 0.5) * 0.3]
      let tint = mix([0.80, 0.70, 0.46], [0.62, 0.45, 0.22], h5)
      build for k in 0..4 {
        let s0 = f32(k) / 4.0
        let s1 = f32(k + 1) / 4.0
        let p0 = select(drape(root + (d * s0 + cv * (0.5 * s0 * s0)) * len), root, k == 0)
        let p1 = drape(root + (d * s1 + cv * (0.5 * s1 * s1)) * len)
        emit Quill(a: wld(at, yaw, hq(p0, tip, roll)), b: wld(at, yaw, hq(p1, tip, roll)), ra: r0 * (1.0 - 0.92 * s0), rb: r0 * (1.0 - 0.92 * s1), tint: tint, u0: s0, u1: s1)
      }
    }
  }
'''
P = dict(NH=520, LEAVE=0.60, DDOWN=0.35, L0=0.030, L1=0.030, R0=0.0010, DROOP=1.1)
def hairs(**kw):
    p = dict(P, **kw); t = HAIRS
    for k, v in p.items():
        t = t.replace(f"@@{k}@@", str(v) if isinstance(v, int) else f"{v:.4f}")
    return t

TUSK_OLD_A = R09.index("  # tusks: a curved capsule chain each"); TUSK_OLD_B = R09.index("  # claws:")
TUSKS = '''  # tusks: tapered curved cones at r09's placement and length (r15 construction): eight segments, a gentle forward bulge that returns at the tip,
  # tips 2 cm apart; brass cap on the last eighth of the right one, tarnished on the left (8 percent shorter)
  build for s in 0..2 {
    let sx = select(-1.0, 1.0, s == 1)
    let b = hq([sx * 0.0572, -0.0494, 0.1404], tip, roll)
    let len = 0.1800 * select(1.0, 0.92, s == 0)
    build for k in 0..8 {
      let s0 = f32(k) / 8.0
      let s1 = f32(k + 1) / 8.0
      let p0 = b + [sx * 0.020 * s0 * s0, 0.0 - len * s0, 0.0200 * sin(3.14159 * s0)]
      let p1 = b + [sx * 0.020 * s1 * s1, 0.0 - len * s1, 0.0200 * sin(3.14159 * s1)]
      let capk = select(0.0, 0.0007, k == 7)
      emit Tusk(a: wld(at, yaw, p0), b: wld(at, yaw, p1), ra: 0.0170 * (1.0 - 0.80 * s0) + capk, rb: 0.0170 * (1.0 - 0.80 * s1) + capk, mat: select(0.0, select(1.0, 2.0, s == 0), k == 7))
    }
  }
'''
def module(hair_txt=None, tusks=False):
    t = R09
    t = t.replace("use stdlib::geometry::analytic::{ray_ground, ray_sphere, ray_capsule}", "use stdlib::geometry::analytic::{ray_ground, ray_sphere, ray_capsule, ray_round_cone}")
    if hair_txt is not None:
        t = t.replace(OLD_HAIRS, hair_txt)
        t = t.replace("pub kind Bead @World", FIBRE_LOBE + QUILL_KIND + "\n" + DRAPE + "pub kind Bead @World", 1)
    if tusks:
        t = t.replace(R09[TUSK_OLD_A:TUSK_OLD_B], TUSKS)
        t = t.replace("pub kind Bead @World", TUSK_KIND + "\npub kind Bead @World", 1)
    return t

MODS = {
 "l2": module(),                                              # r09 exactly: partners
 "h": module(hairs()),                                        # scene 1: about 1,040 hairs
 "d": module(hairs(NH=250)),                                  # scene 3: about 500
 "f": module(hairs(L0=0.039, L1=0.039, R0=0.0007)),           # scene 4: finer and 30 percent longer
 "g": module(hairs(DROOP=1.8, DDOWN=0.55, LEAVE=0.45)),       # scene 5: more droop
 "t": module(hairs(), tusks=True),                             # scene 6: tapered curved tusks
}
for k, t in MODS.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(t)

def scene_from(src, lib, header, parent, quill=True, tusk=False, name=None):
    s = open(src).read().split("\n")
    s[0] = "# " + header
    s[1] = "# parent: " + parent
    s = "\n".join(s)
    s = s.replace("walrus_l2", f"walrus_{lib}").replace("walrus_l1", f"walrus_{lib}")
    extra = (", Quill" if quill else "") + (", Tusk" if tusk else "")
    s = s.replace("::{odd, desk, ground, night, Hide,", "::{odd, desk, ground, night, Hide,")
    s = re.sub(r"(use self::walrus_\w+::\{[^}]*Floe)\}", r"\1" + extra + "}", s)
    s = s.replace("cull_indirect(Hide, Cap, Rod, Bead, Coat, Props, Pier, Water, Floe)", "cull_indirect(Hide, Cap, Rod, Bead, Coat, Props, Pier, Water, Floe" + extra + ")")
    s = s.replace("draw_indirect(Hide, Cap, Rod, Bead, Coat, Props, Pier, Water, Floe)", "draw_indirect(Hide, Cap, Rod, Bead, Coat, Props, Pier, Water, Floe" + extra + ")")
    # the partners and all scenes share r09's moon light
    s = re.sub(r"sun: \[[-0-9., ]+\]\)", "sun: [0.5500, 0.5500, -0.6200])", s)
    open(f"{OUT}/{name}.loft", "w").write(s)

HERO = "rounds/r09/moon_hero.loft"
scene_from(HERO, "h", "1 r09 character with about 1,040 curved tapered hairs, r09 moon_hero camera and light", "r09/moon_hero", name="s1_front")
scene_from("rounds/r09/face.loft", "h", "2a r09 character with the new hairs, face close-up, r09 moon light", "r09/face", name="s2_face")
scene_from("rounds/r09/tq.loft", "h", "2b r09 character with the new hairs, level three-quarter (r09 camera), r09 moon light", "r09/tq", name="s2_tq")
scene_from("rounds/r09/face.loft", "l2", "P2a partner of s2_face: r09 face camera re-lit with the r09 moon light (r09/face was lantern-lit)", "r09/face", quill=False, name="p_face")
scene_from("rounds/r09/tq.loft", "l2", "P2b partner of s2_tq: r09 three-quarter camera re-lit with the r09 moon light (r09/tq was lantern-lit)", "r09/tq", quill=False, name="p_tq")
scene_from(HERO, "d", "3 density: about 500 hairs (250 per side)", "r17/s1_front", name="s3_dense500")
scene_from(HERO, "f", "4 gauge: finer (0.7 mm roots) and 30 percent longer", "r17/s1_front", name="s4_fine_long")
scene_from(HERO, "g", "5 droop: more droop, tips nearly straight down", "r17/s1_front", name="s5_droop")
scene_from(HERO, "t", "6 tusks: r09 length and placement, tapered and gently curved", "r17/s1_front", tusk=True, name="s6_tusks")
