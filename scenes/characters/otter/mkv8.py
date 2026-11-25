"""Build v8/: the r08 module set (rounds/r08) plus the third-pass additions, without touching what r08 looks like.

Run once: python3 mkv8.py   (rewrites v8/otter.loft, forms.loft, mat.loft, face.loft from rounds/r08 and adds nothing else;
v8/bodyfur.loft and v8/furfibre.loft are hand-written.)

Additions (each off by default, so a scene that does not ask for them is r08):
  marrow(..., fur, furp, vr)   fur 3 adds body fur (bodyfur.loft); furp = (tint scale, tip scale, channel, clump length);
                                vr = (nose variant, coat belt folds, 0, 0)
  Head4N   Head4 with the second pass's nostril pits (shallow, wider) and the satin nose pad in the material
  CoatF    Coat with the gathers above and below the belt and the pinch at it (the second pass's pucker term only)
  face     presets 6 (the second pass's sly smirk) and 7 (its open-mouth mock surprise) after r08's six
"""
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
R8 = HERE / "rounds/r08"
V8 = HERE / "v8"
for f in ("otter", "parts", "forms", "face", "mat", "fur"):
    (V8 / f"{f}.loft").write_text((R8 / f"{f}.loft").read_text())

# ---- mat.loft: head_surface gets nv (0 r08 glossy bead nose, 1 satin pad with pits)
m = (V8 / "mat.loft").read_text()
m = m.replace("pub fn head_surface(mode: f, h0: rgb, qw: rgb, flow: rgb, kl: f, kr: f, jw: f, ml: f) -> Bsdf {",
              "pub fn head_surface(mode: f, h0: rgb, qw: rgb, flow: rgb, kl: f, kr: f, jw: f, ml: f, nv: f) -> Bsdf {")
a = m.index("  let c = head_dye(h0, qw, flow, ml)")
m = m[:a] + "  let pit = (1.0 - smoothstep(0.0, 0.0020, el_m(qa, [0.164, -0.0082, 0.012], [0.0066, 0.0042, 0.0056]))) * nose\n" + m[a:]
old_nose = [l for l in m.split("\n") if l.strip() == "base = mix(base, Black, nose)"]
assert old_nose, "r08 nose line"
m = m.replace("  base = mix(base, Black, nose)\n", "  base = mix(base, mix(Black, [0.040, 0.032, 0.030], nv), nose)\n  base = mix(base, Black * 0.6, pit * nv)\n")
m = m.replace("  let rough = mix(0.72, 0.45, skin)\n", "  let rough = mix(mix(0.72, 0.45, skin), mix(0.72, mix(mix(0.58, 0.75, pit), 0.45, inside), nose), nv)\n")
m = m.replace("  let wet = max(nose * 0.7, inside * 0.9)\n", "  let wet = max(nose * mix(0.7, 0.10, nv), inside * 0.9)\n")
assert "mix(0.7, 0.10, nv)" in m and "pit * nv" in m and "mix(mix(0.58" in m
(V8 / "mat.loft").write_text(m)

# ---- forms.loft: head_surface calls get nv; Head4N = Head4 with the satin nose and the new pits
f = (V8 / "forms.loft").read_text()
f = re.sub(r"(head_surface\(mode, [^\n]*?, kl, kr, jw, [0-9.]+)\)", r"\1, 0.0)", f)
i = f.index("fn skull_4("); j = f.index("\n}\n", i) + 3
skull = f[i:j]
sk = skull.replace("skull_4", "skull_4n")
old_n = re.search(r"  let nostril = [^\n]*\n", sk).group(0)
sk = sk.replace(old_n, "  let nostril = el(qa, [0.11764, 0.00371, 0.00960], [0.00422, 0.00320, 0.00416])\n")
assert "0.0 - nostril, 0.00160)" in sk
sk = sk.replace("0.0 - nostril, 0.00160)", "0.0 - nostril, 0.00320)")
k = f.index("pub kind Head4 @World"); l = f.index("\n}\n", k) + 3
kind = f[k:l]
kn = kind.replace("Head4", "Head4N").replace("skull_4", "skull_4n").replace(", 0.85, 0.0)", ", 0.85, 1.0)")
assert ", 0.85, 1.0)" in kn
f = f[:l] + "\n# Head4 with the second pass's shallow wide nostril pits and the satin nose pad (material nv = 1).\n" + sk + "\n" + kn + f[l:]
(V8 / "forms.loft").write_text(f)

# ---- face.loft: presets 6 and 7 after r08's six (parsed from r08's own face.loft)
face = (R8 / "face.loft").read_text()
CH = ["bl", "br", "tl", "tr", "ll", "lr", "kl", "kr", "jw", "pf", "er", "gx", "gy", "dn", "dt", "dl"]
P = []
for c in CH:
    body = re.search(r"pub fn face_%s\(e: f\) -> f \{\n  ([^\n]*)\n" % c, face).group(1)
    toks = body.split(" + ")
    v = [float(toks[0])]
    for t in toks[1:]:
        v.append(v[-1] + float(t.split(" * ")[0]))
    P.append(v)
rows = [[P[c][r] for c in range(len(CH))] for r in range(6)]
# the second pass's presets (mkface.py at r11): row 0 smirk and row 2 mock surprise
rows.append([0.05, 0.65, 0.05, 0.40, 0.40, 0.10, 0.00, 1.00, 0.00, 0.45, 0.15, 0.20, 0.00, 0.00, 0.10, 0.18])
rows.append([1.10, 1.10, 0.55, 0.55, -0.05, -0.05, 0.00, 0.00, 1.00, 0.00, 1.00, 0.00, 0.25, 0.22, 0.00, 0.00])
out = ["# r08's six expressions (parsed from r08/face.loft) and two more: 6 the second pass's sly smirk, 7 its open-mouth mock surprise.",
       "use stdlib::motion::mood::{Mood, mood_jaunty, mood_timid, mood_proud, mood_alert, mood_exhausted, mood_ferocious}", ""]
for ci, c in enumerate(CH):
    v = [r[ci] for r in rows]
    terms = [f"{v[0]:.3f}"] + [f" + {v[i + 1] - v[i]:.3f} * clamp(e - {float(i)}, 0.0, 1.0)" for i in range(len(v) - 1)]
    out.append(f"pub fn face_{c}(e: f) -> f {{\n  {''.join(terms)}\n}}\n")
tail = face[face.index("fn mood_gap"):]
out.append(tail)
(V8 / "face.loft").write_text("\n".join(out))

# ---- otter.loft
o = (V8 / "otter.loft").read_text()
o = o.replace("use self::fur::{groom}", "use self::fur::{groom}\nuse self::bodyfur::{body_fur}")
o = o.replace("Head4, head_fur0", "Head4, Head4N, head_fur0")
o = o.replace("fur: f) {\n  let s = form_s(form)", "fur: f, furp: v4, vr: v4) {\n  let s = form_s(form)")
o = o.replace("# fur: 1 plants dry soft strands over the head (fur.loft; add Strand to the schedule), 0 none.",
              "# fur: 1 plants dry soft strands over the head (fur.loft; add Strand to the schedule), 2 adds the wet tail strands, 3 adds body fur\n"
              "# (bodyfur.loft; add Patch to the schedule). furp = (tint scale, tip scale, channel 0 to 3, clump length m).\n"
              "# vr = (1 for the satin nose and shallow pits: use Head4N, 1 for the belt folds: use CoatF, clump density per m2 or 0 for 4500, strand root radius m or 0 for 0.00033).")
h4 = [l for l in o.split("\n") if "emit Head4(" in l][0]
h4_new = h4.replace("form > 3.5)", "form > 3.5 && vr.x < 0.5)")
h4n = h4.replace("form > 3.5)", "form > 3.5 && vr.x > 0.5)").replace("emit Head4(", "emit Head4N(")
assert h4_new != h4 and h4n != h4
o = o.replace(h4, h4_new + "\n" + h4n)
cf = "  emit Coat(pelvis: at_v(at, pel), chest: at_v(at, che), neck: at_v(at, nek), hd: hd,\n    elbow_l: at_v(at, elb_l), elbow_r: at_v(at, elb_r), hand_l: at_v(at, hand_l), hand_r: at_v(at, hand_r), fat: fat, mode: mode)\n"
assert cf in o
o = o.replace(cf, "  build for i in 0..select(0u, 1u, vr.y < 0.5) {\n  " + cf.strip().replace("\n    ", "\n    ") + "\n  }\n  build for i in 0..select(0u, 1u, vr.y > 0.5) {\n  " + cf.strip().replace("emit Coat(", "emit CoatF(") + "\n  }\n")
bf = "  build for i in 0..select(0u, 1u, fur > 1.5) { tail_fur("
o = o.replace(bf, "  build for i in 0..select(0u, 1u, fur > 2.5) { body_fur(at_v(at, pel), at_v(at, che), at_v(at, hip_l), at_v(at, hip_r), at_v(at, knee_l), at_v(at, knee_r), at_v(at, foot_l), at_v(at, foot_r), at_v(at, elb_l), at_v(at, elb_r), at_v(at, hand_l), at_v(at, hand_r), tp0, tp1, tp2, tp3, tp4, hd, select(4500.0, vr.z, vr.z > 0.5), furp.w, select(0.00033, vr.w, vr.w > 0.0), furp.x, furp.y, furp.z) }\n" + bf)
# CoatF kind: a copy of Coat with the belt pucker (the second pass's constants)
a = o.index("pub kind Coat @World ("); b = o.index("\n}\n", o.index("  material(p, n) {", a)) + 3
coat = o[a:b]
cfk = coat.replace("pub kind Coat @World", "pub kind CoatF @World")
old = "    var d = coat_solid(p, pelvis, chest, fat) + 0.0022 * sin(fold_a)\n"
assert old in cfk, "coat trace line"
cfk = cfk.replace(old, "    let yb = pelvis.y + 0.062 + 0.02 * (p.z - pelvis.z)\n    let gy = p.y - yb\n"
                  "    # the belt cinches the cloth: gathers above and below it and a pinch at it\n"
                  "    let pucker = 0.0085 * (0.5 + 0.5 * cos(min(abs(gy - 0.026) / 0.034, 1.0) * 3.14159) + 0.5 + 0.5 * cos(min(abs(gy + 0.028) / 0.034, 1.0) * 3.14159)) - 0.0075 * (0.5 + 0.5 * cos(min(abs(gy) / 0.022, 1.0) * 3.14159))\n"
                  "    var d = coat_solid(p, pelvis, chest, fat) + 0.0022 * sin(fold_a) - pucker\n")
o = o[:b] + "\n# Coat with the gathers above and below the belt and the pinch at it (the second pass's pucker term only).\n" + cfk + o[b:]
(V8 / "otter.loft").write_text(o)
print("v8 built")
