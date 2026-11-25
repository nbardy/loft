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
MODULES = ("otter", "parts", "forms", "face", "mat", "fur", "bodyfur", "furfibre")
LIFT = 0.065
FURP = (1.7, 1.15, 0.0, 0.012)  # tint scale, tip scale, channel, clump length (m)


def camera(view):
    if view == "body":  # a closer look at the hide: chest, forearms, legs, feet, tail root
        at = (0.0, 0.17 + LIFT, 0.02)
        az, el, dist = 55.0, 8.0, 0.55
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


def scene(what, parent, view, fur=2.0, expr=0.0, furp=FURP, vr=(0.0, 0.0, 0.0, 0.0), sun="[-0.70, 0.32, -0.30]", pose=None, nose=False, coatf=False):
    p = dict(gen.STAGE, form=4.0)
    p.update(pose or {})
    head = "Head4N" if vr[0] > 0.5 else "Head4"
    coat = "CoatF" if vr[1] > 0.5 else "Coat"
    kinds = [head, "Eye", "Torso", coat, "Belt", "Tail", "Bit", "Log", "Strand"] + (["Patch"] if fur > 2.5 else []) + ["Water"]
    cast = [k for k in kinds if k != "Patch"]  # a Patch's trace is only a bound sphere: it casts no shadow (cost)
    fp = "[" + ", ".join(str(x) for x in furp) + "]"
    v = "[" + ", ".join(str(x) for x in vr) + "]"
    use_extra = "use self::bodyfur::{Patch}\n" if fur > 2.5 else ""
    return f"""# {what}
# parent: {parent}
use self::otter::{{marrow, raft, Eye, Torso, {coat}, Belt, Tail, Bit, Log, Water, water}}
use self::forms::{{{head}}}
use self::fur::{{Strand}}
{use_extra}use self::mat::{{maq_light, river_sky}}
{camera(view)}
build {{
  # marrow(at, lean sway crouch nod turn tilt head fat leg tail gaff form expr mode fur furp vr)
  marrow([0.0, {LIFT}, 0.0]@World, {pose_args(dict(p, expr=expr))}, 0.0, {fur}, {fp}, {v})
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


if __name__ == "__main__":
    write_round(sys.argv[1], globals()[sys.argv[1]]())
