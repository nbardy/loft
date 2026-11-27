"""Third pass: scenes on the r08 base (v8/ module set). python3 gen8.py r13   (an unrendered round may be rewritten)

A scene is r08's text (same light maq_light, same camera set, same pose STAGE with form 4) plus:
  fur 3 and furp = (tint scale, tip scale, channel, clump length) for body fur;  vr = (nose variant, belt folds, 0, 0).
"""
import math
import shutil
import sys
from pathlib import Path

import gen  # the r08-era camera and pose tables (STAGE, camera())

HERE = Path(__file__).resolve().parent
V8 = HERE / "v8"
MODULES = ("otter", "parts", "forms", "face", "mat", "fur", "bodyfur", "hide")  # r16: no furfibre, the body fur uses the head's lobe
LIFT = 0.065
FURP = (1.7, 1.15, 0.0, 0.012)  # r13: tint scale, tip scale, channel, clump length (m)
FURP2 = (1.5, 1.15, 0.0, 0.014)  # r14: after r13's dashes defect
VR2 = (0.0, 0.0, 7000.0, 0.0008)  # r14: density per m2 and strand root radius (m) in vr.z, vr.w


def camera(view):
    if view == "body":  # a closer look at the hide: chest, forearms, legs, feet, tail root
        at = (0.0, 0.17 + LIFT, 0.02)
        az, el, dist = 55.0, 8.0, 0.55
        a, e = math.radians(az), math.radians(el)
        eye = (at[0] + dist * math.cos(e) * math.sin(a), at[1] + dist * math.sin(e), at[2] + dist * math.cos(e) * math.cos(a))
        f = lambda v: "[" + ", ".join(f"{x:.4f}" for x in v) + "]@World"
        return f"camera View {{ eye: {f(eye)}, at: {f(at)}, fov: 38.0deg }}"
    if view == "tail":  # the tail from his right and behind, close: strands against the sun-side rim
        at = (-0.29, 0.07 + LIFT, 0.0)
        az, el, dist = 40.0, 14.0, 0.48
        a, e = math.radians(az), math.radians(el)
        eye = (at[0] + dist * math.cos(e) * math.sin(a), at[1] + dist * math.sin(e), at[2] + dist * math.cos(e) * math.cos(a))
        f = lambda v: "[" + ", ".join(f"{x:.4f}" for x in v) + "]@World"
        return f"camera View {{ eye: {f(eye)}, at: {f(at)}, fov: 38.0deg }}"
    if view == "facef":
        gen.VIEWS["facef"] = (85, 6)
    return gen.camera_lift(view, gen.STAGE, LIFT, None) if view in ("face", "facef") else gen.camera(view, gen.STAGE, at=(-0.03, 0.24 + LIFT, 0.0))


def pose_args(p):
    order = ["lean", "sway", "crouch", "nod", "turn", "tilt", "head", "fat", "leg", "tail", "gaff", "form", "expr"]
    return ", ".join(str(p[k]) for k in order)


def scene(what, parent, view, fur=2.0, expr=0.0, furp=FURP, vr=(0.0, 0.0, 0.0, 0.0), sun="[-0.70, 0.32, -0.30]", pose=None, nose=False, coatf=False, pp=(1.0, 0.0, 0.0, 0.0), patch=False, skip=()):
    p = dict(gen.STAGE, form=4.0)
    p.update(pose or {})
    head = "Head4N" if vr[0] > 0.5 else "Head4"
    coat = "CoatF" if vr[1] > 0.5 else "Coat"
    kinds = [head, "Eye", "Torso", coat, "Belt", "Tail", "Bit", "Log", "Strand"] + (["Patch"] if (fur > 2.5 and patch) else []) + (["Fur"] if (fur > 2.5 and not patch) else []) + (["FurT"] if (fur > 2.5 and pp[1] >= 2.0) else []) + ["Water"]
    kinds = [k for k in kinds if k not in skip]  # ablation: a kind left out of the schedule is built but not drawn
    cast = [k for k in kinds if k not in ("Patch", "Fur", "FurT")]  # a Patch's trace is only a bound sphere: it casts no shadow (cost)
    fp = "[" + ", ".join(str(x) for x in furp) + "]"
    v = "[" + ", ".join(str(x) for x in vr) + "]"
    use_extra = ("use self::bodyfur::{Patch}\n" if patch else "use self::fur::{Fur" + (", FurT" if pp[1] >= 2.0 else "") + "}\n") if fur > 2.5 else ""
    ppv = "[" + ", ".join(str(x) for x in pp) + "]"
    return f"""# {what}
# parent: {parent}
use self::otter::{{marrow, raft, Eye, Torso, {coat}, Belt, Tail, Bit, Log, Water, water}}
use self::forms::{{{head}}}
use self::fur::{{Strand}}
{use_extra}use self::mat::{{maq_light, river_sky}}
{camera(view)}
build {{
  # marrow(at, lean sway crouch nod turn tilt head fat leg tail gaff form expr mode fur furp vr)
  marrow([0.0, {LIFT}, 0.0]@World, {pose_args(dict(p, expr=expr))}, 0.0, {fur}, {fp}, {v}, {ppv})
  raft([0.0, {LIFT}, 0.0]@World, 0.0)
  water(0.0)
}}
schedule Main {{
  use_camera(View)
  cull_indirect({", ".join(kinds)})
  render_bundle(Vis64) {{ draw_indirect({", ".join(kinds)}) }}
  find_shadow_map({", ".join(cast)}, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: maq_light, sun: {sun})
  tonemap_aces(ColorHdr, sky: river_sky)
}}
"""


def write_round(rnd, scenes):
    out = HERE / "rounds" / rnd
    trail = Path.home() / "git/loft/out/meta/boss/otter/trail.jsonl"
    if out.exists() and trail.exists() and f'"round": "{rnd}"' in trail.read_text():
        sys.exit(f"{out} was rendered: a round is never overwritten")
    out.mkdir(parents=True, exist_ok=True)
    for m in MODULES:
        shutil.copyfile(V8 / f"{m}.loft", out / f"{m}.loft")
    for stem, text in scenes.items():
        (out / f"{stem}.loft").write_text(text)
    print(f"{out}: {len(scenes)} scenes")


def r13():
    s = {}
    for view, nm in (("q3", "three-quarter"), ("side", "side"), ("face", "face close-up"), ("body", "closer body shot")):
        s[f"{view}_r08"] = scene(f"r08 original, {nm} (head and tail strands only; r08 module, light, eyes, brows, coat)", f"r08/hero_{view}" if view != "body" else "r08/hero_q3", view, fur=2.0)
        s[f"{view}_fur"] = scene(f"r08 plus body fur (one row per chart cell, the whisker study's b_patch), {nm}", f"r13/{view}_r08", view, fur=3.0)
    s["q3_flow"] = scene("body fur, flow channel alone (comb direction as colour), three-quarter", "r13/q3_fur", "q3", fur=3.0, furp=(1.7, 1.15, 1.0, 0.012))
    s["q3_tint_lo"] = scene("body fur, tint scale 1.2 (darker than the head strands), three-quarter", "r13/q3_fur", "q3", fur=3.0, furp=(1.2, 1.15, 0.0, 0.012))
    s["q3_tint_hi"] = scene("body fur, tint scale 2.4 (brighter than the head strands), three-quarter", "r13/q3_fur", "q3", fur=3.0, furp=(2.4, 1.15, 0.0, 0.012))
    return s


def r14():
    """Single changes from the second pass, each alone on the r08 base; the pair differs by that one change."""
    s = {}
    # (a) the satin nose pad with two shallow pits
    s["a_nose_r08"] = scene("(a) r08 original face close-up (glossy bead nostrils)", "r08/hero_face", "face", fur=2.0)
    s["a_nose_satin"] = scene("(a) ONE CHANGE: the satin nose pad with two shallow pits (Head4N), face close-up", "r14/a_nose_r08", "face", fur=2.0, vr=(1.0, 0.0, 0.0, 0.0))
    # (b) the open-mouth mock surprise and the sly smirk against r08's expressions
    s["b_smirk_r08"] = scene("(b) r08 smirk (expression 0), face close-up", "r08/hero_face", "face", fur=2.0, expr=0.0)
    s["b_smirk_new"] = scene("(b) ONE CHANGE: the sly smirk (expression 6: asymmetric brows, lids 0.40 and 0.10, head tilted), face close-up", "r14/b_smirk_r08", "face", fur=2.0, expr=6.0)
    s["b_surprise_r08"] = scene("(b) r08 mock surprise (expression 2), face close-up", "r08/hero_face", "face", fur=2.0, expr=2.0)
    s["b_surprise_new"] = scene("(b) ONE CHANGE: the open-mouth mock surprise (expression 7: brows 1.1, lids open, jaw open, head back), face close-up", "r14/b_surprise_r08", "face", fur=2.0, expr=7.0)
    # (c) coat folds at the belt on the r08 dark coat
    s["c_coat_r08"] = scene("(c) r08 original from behind (smooth near-black coat)", "r08/hero_q3", "back", fur=2.0)
    s["c_coat_belt"] = scene("(c) ONE CHANGE: folds at the belt (gathers above and below it, a pinch at it; CoatF), from behind", "r14/c_coat_r08", "back", fur=2.0, vr=(0.0, 1.0, 0.0, 0.0))
    # (d) fur tips a step paler and a step darker than sheet 1 (base 1.15), body fur on, three-quarter
    base = FURP2
    s["d_tips_base"] = scene("(d) body fur with r13's dashes fix (strand radius 0.8 mm not 0.33, 7000 clumps/m2 not 4500, feet and paws x3, tint 1.5, clump 14 mm), tips 1.15, three-quarter", "r13/q3_fur", "q3", fur=3.0, furp=base, vr=VR2)
    s["d_tips_pale"] = scene("(d) ONE CHANGE: fur tips a step paler (tip scale 1.5), three-quarter", "r14/d_tips_base", "q3", fur=3.0, furp=(base[0], 1.5, 0.0, base[3]), vr=VR2)
    s["d_tips_dark"] = scene("(d) ONE CHANGE: fur tips a step darker (tip scale 0.85), three-quarter", "r14/d_tips_base", "q3", fur=3.0, furp=(base[0], 0.85, 0.0, base[3]), vr=VR2)
    s["d_body_base"] = scene("(d) the dashes fix at the closer body shot (compare r13/body_fur), tips 1.15", "r13/body_fur", "body", fur=3.0, furp=base, vr=VR2)
    return s


FURF = (1.0, 1.0, 0.0, 0.014)  # r15 candidate F: tint 1.0 and tips 1.0 (r14 was 1.5 and 1.15: too orange against the head)


def r15():
    """The fix for r14's colour: the tail and feet read orange against the head's dark brown. Candidate F plus two variants."""
    s = {}
    s["q3_r08"] = scene("r08 original, three-quarter (profile partner)", "r08/hero_q3", "q3", fur=2.0)
    s["face_r08"] = scene("r08 original, face close-up (profile partner)", "r08/hero_face", "face", fur=2.0)
    s["q3_F"] = scene("body fur candidate F: tint 1.0, tips 1.0, radius 0.8 mm, 7000/m2, 14 mm, three-quarter", "r14/d_tips_base", "q3", fur=3.0, furp=FURF, vr=VR2)
    s["q3_V1"] = scene("variant V1: tint 0.7, tips 1.0 (darker still), three-quarter", "r15/q3_F", "q3", fur=3.0, furp=(0.7, 1.0, 0.0, 0.014), vr=VR2)
    s["q3_V2"] = scene("variant V2: tint 1.0, tips 0.7 (pale roots against dark tips), three-quarter", "r15/q3_F", "q3", fur=3.0, furp=(1.0, 0.7, 0.0, 0.014), vr=VR2)
    s["side_F"] = scene("candidate F, side", "r15/q3_F", "side", fur=3.0, furp=FURF, vr=VR2)
    s["body_F"] = scene("candidate F, closer body shot", "r14/d_body_base", "body", fur=3.0, furp=FURF, vr=VR2)
    s["face_F"] = scene("candidate F, face close-up (the neck join)", "r15/q3_F", "face", fur=3.0, furp=FURF, vr=VR2)
    return s


# r16: furp = (lift, tail tip length factor, channel, clump length m); vr = (0, 0, clumps per m2, root radius m)
P16 = (0.36, 0.5, 0.0, 0.010)
VR16 = (0.0, 0.0, 15000.0, 0.0007)


def r16():
    """The fourth pass: the body fur is the head's fur (the hair lobe), a short flat pelt. Each view beside its r08 original."""
    s = {}
    views = (("q3", "three-quarter", "r08/hero_q3"), ("side", "side", "r08/hero_side"), ("face", "face close-up", "r08/hero_face"),
             ("body", "closer body shot", "r08/hero_q3"), ("tail", "tail close-up", "r08/hero_q3"))
    for view, nm, par in views:
        s[f"{view}_r08"] = scene(f"r08 original, {nm} (head and tail strands only)", par, view, fur=2.0)
        s[f"{view}_fur"] = scene(f"r08 plus the pelt (the head's hair lobe, 10 mm strands 20 degrees off the hide, 15000 clumps per m2, matte root-colour hide), {nm}", f"r16/{view}_r08", view, fur=3.0, furp=P16, vr=VR16)
    s["q3_flow"] = scene("the pelt, flow channel alone (comb direction as colour), three-quarter", "r16/q3_fur", "q3", fur=3.0, furp=(P16[0], P16[1], 1.0, P16[3]), vr=VR16)
    shag = (0.55, 0.5, 0.0, 0.014)
    s["q3_shag"] = scene("ONE CHANGE: shaggier pelt (14 mm, lift 0.55 = 21 to 35 degrees), three-quarter", "r16/q3_fur", "q3", fur=3.0, furp=shag, vr=VR16)
    s["body_shag"] = scene("ONE CHANGE: shaggier pelt (14 mm, lift 0.55), closer body shot", "r16/body_fur", "body", fur=3.0, furp=shag, vr=VR16)
    return s


def r17():
    """Sheet 2: r16's pelt was buried inside the blends of the hide and clustered. Same views; the r08 partners are r16's (same source, camera, light)."""
    s = {}
    for view, nm, _ in (("q3", "three-quarter", ""), ("side", "side", ""), ("face", "face close-up", ""), ("body", "closer body shot", ""), ("tail", "tail close-up", "")):
        s[f"{view}_fur"] = scene(f"the pelt on the true hide (chart cells projected onto the body and tail signed distance, strands scattered over 7 mm), {nm}", f"r16/{view}_fur", view, fur=3.0, furp=P16, vr=VR16)
    s["q3_flow"] = scene("the pelt on the true hide, flow channel alone, three-quarter", "r17/q3_fur", "q3", fur=3.0, furp=(P16[0], P16[1], 1.0, P16[3]), vr=VR16)
    shag = (0.55, 0.5, 0.0, 0.014)
    s["q3_shag"] = scene("ONE CHANGE: shaggier pelt (14 mm, lift 0.55), three-quarter", "r17/q3_fur", "q3", fur=3.0, furp=shag, vr=VR16)
    s["body_shag"] = scene("ONE CHANGE: shaggier pelt (14 mm, lift 0.55), closer body shot", "r17/body_fur", "body", fur=3.0, furp=shag, vr=VR16)
    return s


FULL = (0.0, 0.0, 15000.0, 0.0007)   # vr: clumps per m2 (x 12.5 strands) and root radius: the r17 pelt, 187 000 strands per m2
LITE = (0.0, 0.0, 4000.0, 0.0011)    # a third of the rows, thicker strands: 50 000 strands per m2
HEADL = (0.0, 0.0, 2800.0, 0.0009)   # the head's density, 35 000 strands per m2


def r18():
    """Fifth pass, sheet 1: the pelt as rows of the stock strand kind Fur (and FurT: a kind's tile lists hold 24 000 rows).
    s1 = r17's sites exactly (for the pixel difference); new = strands on a Kronecker sequence (no cell stripes) plus the pelvis
    below the hem; dark = r17's pelt with the body dye x 0.6; lite and head = fewer, thicker strands (matte hide, and the head's own hide)."""
    s = {}
    s["q3_r08"] = scene("r08 original, three-quarter (profile and pixel partner; the shading of the unfurred scene is r08's)", "r08/hero_q3", "q3", fur=2.0)
    s["face_r08"] = scene("r08 original, face close-up (profile and pixel partner)", "r08/hero_face", "face", fur=2.0)
    s["face_s1"] = scene("the pelt as Fur rows at r17's exact sites (clumps), face close-up: for the pixel difference against r17/face_fur", "r17/face_fur", "face", fur=3.0, furp=P16, vr=FULL, pp=(1.0, 2.0, 0.0, 0.0))
    s["q3_s1"] = scene("the pelt as Fur rows at r17's exact sites (clumps), three-quarter: for the pixel difference against r17/q3_fur", "r17/q3_fur", "q3", fur=3.0, furp=P16, vr=FULL, pp=(1.0, 2.0, 0.0, 0.0))
    for view, nm in (("q3", "three-quarter"), ("side", "side"), ("face", "face close-up"), ("body", "closer body shot"), ("tail", "tail close-up")):
        s[f"{view}_new"] = scene(f"the pelt as Fur rows, strands on a Kronecker sequence (no cell stripes), pelvis below the hem furred, {nm}", f"r17/{view}_fur", view, fur=3.0, furp=P16, vr=FULL, pp=(1.0, 3.0, 1.0, 0.0))
    for view, nm in (("q3", "three-quarter"), ("tail", "tail close-up")):
        s[f"{view}_dark"] = scene(f"ONE CHANGE from r17: the body dye x 0.6 (r17's sites, strands and hide otherwise the same), {nm}", f"r17/{view}_fur", view, fur=3.0, furp=P16, vr=FULL, pp=(0.6, 2.0, 0.0, 0.0))
    for view, nm in (("q3", "three-quarter"), ("tail", "tail close-up"), ("face", "face close-up")):
        s[f"{view}_lite"] = scene(f"a lighter pelt: 50 000 strands per m2 of 1.1 mm root radius (a third of the rows), matte hide, {nm}", f"r18/{view}_new", view, fur=3.0, furp=P16, vr=LITE, pp=(1.0, 1.0, 1.0, 0.0))
    for view, nm in (("q3", "three-quarter"), ("tail", "tail close-up"), ("face", "face close-up")):
        s[f"{view}_head"] = scene(f"the head's way: 35 000 strands per m2 of 0.9 mm root radius over the head's own hide (clump streaks, no matte), {nm}", f"r18/{view}_new", view, fur=3.0, furp=P16, vr=HEADL, pp=(-1.0, 1.0, 1.0, 0.0))
    return s


def orbit_copy(round_dir, out_dir, scenes):
    """Copy scenes (and their modules) with the fixed camera replaced by an orbit, as the perf lane did: the new engine reuses the last
    frame's visibility under a fixed camera and would report about 2 ms."""
    import re
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    for m in MODULES:
        shutil.copyfile(Path(round_dir) / f"{m}.loft", out / f"{m}.loft")
    for stem in scenes:
        t = (Path(round_dir) / f"{stem}.loft").read_text()
        m = re.search(r"eye: \[([^\]]*)\]@World, at: \[([^\]]*)\]@World", t)
        e = [float(x) for x in m.group(1).split(",")]
        a = [float(x) for x in m.group(2).split(",")]
        r = math.hypot(e[0] - a[0], e[2] - a[2])
        h = e[1] - a[1]
        t = t.replace(m.group(0), f"radius: {r:.10f}, height: {h:.10f}, period: 24.0, at: [{a[0]:.4f}, {a[1]:.4f}, {a[2]:.4f}]@World")
        (out / f"{stem}.loft").write_text(t)


if __name__ == "__main__":
    write_round(sys.argv[1], globals()[sys.argv[1]]())
