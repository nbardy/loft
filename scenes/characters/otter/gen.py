"""Generate a round of Sly Marrow scenes from one table. Never overwrites a round.

    python3 gen.py r01        # writes rounds/r01/*.loft and copies the module in as otter.loft

Each scene is a few lines: a pose (positional, see `marrow` in otter.loft), a camera, a schedule. The first two lines
of every scene are the trail: what it changes, and its parent.
"""
import math
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
POSE_ORDER = ["lean", "sway", "crouch", "nod", "turn", "tilt", "head", "fat", "leg", "tail", "gaff", "form", "expr", "fur", "coat"]
BASE = HERE / "base_otter.loft"

PINS = dict(lean=0.0, sway=0.015, crouch=0.0, nod=0.1, turn=0.15, tilt=0.08, head=1.0, fat=1.0, leg=1.0, tail=0.5, gaff=0.06, form=0.0, expr=0.0, fur=0.0)
STAGE = dict(lean=0.14, sway=0.04, crouch=0.01, nod=0.10, turn=0.22, tilt=0.12, head=0.95, fat=0.95, leg=1.1, tail=0.9, gaff=-0.30, form=4.0, expr=0.0, fur=0.0)
CHUNK = dict(lean=0.0, sway=0.0, crouch=0.02, nod=0.05, turn=0.0, tilt=0.0, head=1.15, fat=1.25, leg=0.8, tail=0.25, gaff=0.0, form=0.0, expr=0.0, fur=0.0)
PROWL = dict(lean=0.35, sway=0.03, crouch=0.04, nod=0.1, turn=0.25, tilt=0.12, head=1.0, fat=1.0, leg=1.0, tail=0.9, gaff=0.5, form=0.0, expr=0.0, fur=0.0)

VIEWS = {  # azimuth degrees from +z (his right side) toward +x (his front); elevation degrees
    "side": (0, 10), "front": (90, 10), "q3": (50, 12), "back": (180, 10), "q3b": (140, 12), "face": (40, 8), "bust": (80, 4), "facef": (85, 6),
}


def head_centre(pose):
    """Where marrow puts the head centre, for close-up cameras (same formula as the module)."""
    pel = (-0.030, 0.125 * pose["leg"] - pose["crouch"], pose["sway"])
    che = (pel[0] + 0.095 * math.sin(pose["lean"]) + 0.018, pel[1] + 0.095 * math.cos(pose["lean"]), pel[2] - 0.6 * pose["sway"])
    import mkforms
    i = int(pose["form"])
    _, hd, hl, ky, *_ = mkforms.FORMS[i]
    up = mkforms.OV.get(i, {}).get("up", 0.0) + 0.10 * (hd - 1.0) + 0.03 * (ky - 1.3)
    return (che[0] + 0.040, che[1] + 0.130 + up, che[2])


def kinds_for(pose):
    return f"Head{int(pose['form'])}, Eye, Torso, Coat, Belt, Tail, Bit, Log"


def camera(view, pose=None, dist=1.12, at=(-0.03, 0.24, 0.0), cam_pose=None):
    az, el = VIEWS[view]
    if view in ("face", "facef"):
        at, dist = head_centre(cam_pose or pose), 0.42
    if view == "bust":  # head and shoulders: the same camera for every expression (cam_pose is the neutral pose)
        hc = head_centre(cam_pose or pose)
        at, dist = (hc[0], hc[1] - 0.03, hc[2]), 0.40
    a, e = math.radians(az), math.radians(el)
    eye = (at[0] + dist * math.cos(e) * math.sin(a), at[1] + dist * math.sin(e), at[2] + dist * math.cos(e) * math.cos(a))
    f = lambda v: "[" + ", ".join(f"{x:.4f}" for x in v) + "]@World"
    return f"camera View {{ eye: {f(eye)}, at: {f(at)}, fov: 38.0deg }}"


def camera_lift(view, pose, lift, cam_pose):
    c = camera(view, pose, cam_pose=cam_pose)
    if lift == 0.0:
        return c
    import re
    nums = lambda s: [float(x) for x in re.findall(r"-?\d+\.\d+", s)]
    m = re.search(r"eye: \[([^\]]*)\]@World, at: \[([^\]]*)\]@World", c)
    e, a = nums(m.group(1)), nums(m.group(2))
    f = lambda v: "[" + ", ".join(f"{x:.4f}" for x in v) + "]@World"
    return f"camera View {{ eye: {f((e[0], e[1] + lift, e[2]))}, at: {f((a[0], a[1] + lift, a[2]))}, fov: 38.0deg }}"


LOOKS = {  # look: (light fn, film/sky lines, sun direction)
    "clay": ("sun_sky", "tonemap_aces(ColorHdr, sky: flat_sky)", "[0.55, 0.62, 0.56]", "sun_sky, flat_sky"),
    "real": ("maq_light", "tonemap_aces(ColorHdr, sky: river_sky)", "[-0.70, 0.32, -0.30]", "maq_light, river_sky"),
    "chan": ("flat_light", "tonemap(ColorHdr, sky: flat_bg, film: flat_film)", "[-0.70, 0.32, -0.30]", "flat_light, flat_bg, flat_film"),
    "mask": ("mask_light", "tonemap_aces(ColorHdr, sky: mask_sky)", "[-0.70, 0.32, -0.30]", "mask_light, mask_sky"),
}


def scene(what, parent, pose, view, look="clay", mode=None, lift=0.0, cam_pose=None, extra_use="", extra_build="", extra_kinds="", water=False, sun=None, dist=None, expr_raw=None, light_fn=None):
    """One scene. `mode`: -1 clay, 0 beauty, 1..6 a channel; default follows the look."""
    mode = {"clay": -1, "real": 0, "chan": 0, "mask": 0}[look] if mode is None else mode
    light, tone, lsun, imports = LOOKS[look]
    pose = dict(pose)
    if light_fn:
        light = light_fn
        imports = imports + ", " + light_fn
    args_a = ", ".join((expr_raw if (k == "expr" and expr_raw) else f"{pose[k]}") for k in POSE_ORDER if k not in ("fur", "coat"))
    fur_v = pose["fur"]
    names = " ".join(k for k in POSE_ORDER if k not in ("fur", "coat")) + " mode fur coat"
    kinds = kinds_for(pose) + extra_kinds + (", Strand" if fur_v > 0.5 else "") + (", Water" if water else "")
    sun = sun or lsun
    mat_imports = ", ".join(x for x in imports.split(", ") if x in ("maq_light", "river_sky", "flat_light", "flat_bg", "flat_film", "mask_light", "mask_sky"))
    stdl = "use stdlib::integrators::direct::{sun_sky}\n" if look == "clay" else ""
    flat = "" if look != "clay" else ""
    if light_fn:
        mat_imports = ", ".join(x for x in mat_imports.split(", ") if x != "maq_light")
    use_mat = (f"use self::mat::{{{mat_imports}}}\n" if mat_imports else "") + (f"use self::lights::{{{light_fn}}}\n" if light_fn else "")
    flat_sky_imp = ", flat_sky" if look == "clay" else ""
    return f"""# {what}
# parent: {parent}
use self::otter::{{marrow, raft, Eye, Torso, Coat, Belt, Tail, Bit, Log{', Water, water' if water else ''}{flat_sky_imp}}}
use self::forms::{{Head{int(pose["form"])}}}
{"use self::fur::{Strand}" + chr(10) if fur_v > 0.5 else ""}{use_mat}{stdl}{extra_use}{camera(view, pose, at=(-0.03, 0.24 + lift, 0.0), cam_pose=cam_pose) if view not in ('face', 'facef', 'bust') else camera_lift(view, pose, lift, cam_pose)}
build {{
  # marrow(at, {names})
  marrow([0.0, {lift}, 0.0]@World, {args_a}, {mode}.0, {fur_v}, {pose.get("coat", 0.0)})
  raft([0.0, {lift}, 0.0]@World, {mode}.0)
{'  water(' + str(mode) + '.0)' + chr(10) if water else ''}{extra_build}}}
schedule Main {{
  use_camera(View)
  cull_indirect({kinds})
  render_bundle(Vis64) {{ draw_indirect({kinds}) }}
  find_shadow_map({kinds}, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: {light}, sun: {sun})
  {tone}
}}
"""


def clay_scene(what, parent, pose, view, light=None):
    return scene(what, parent, pose, view, "clay")


def write_round(rnd, scenes):
    out = HERE / "rounds" / rnd
    trail = Path.home() / "git/loft/out/meta/boss/otter/trail.jsonl"
    rendered = trail.exists() and f'"round": "{rnd}"' in trail.read_text()
    if out.exists() and rendered:
        sys.exit(f"{out} was rendered: a round is never overwritten")
    out.mkdir(parents=True, exist_ok=True)  # an unrendered round may be rewritten until its sheet is queued
    for m in ("otter", "parts", "forms", "forms_narrow", "face", "mat", "fur", "lights"):
        if (HERE / f"{m}.loft").exists():
            shutil.copyfile(HERE / f"{m}.loft", out / f"{m}.loft")
    for stem, text in scenes.items():
        (out / f"{stem}.loft").write_text(text)
    print(f"{out}: {len(scenes)} scenes")


def r01():
    s = {}
    base = BASE.read_text()
    s["a_base"] = "# the base otter, unchanged: a head in water\n# parent: none\n" + base
    for key, pose, name in (("pin", PINS, "upright pin: weight on left leg, hand on belt, gaff planted"),
                            ("stage", STAGE, "stage lean: S curve, big head tilt, gaff leaned forward, tail curled high"),
                            ("chunk", CHUNK, "chunk: huge head, wide, short legs, low tail")):
        for v in ("side", "front", "q3"):
            parent = "r01/a_base" if v == "side" else f"r01/{key}_side"
            s[f"{key}_{v}"] = clay_scene(f"clay blockout, {name}, {v}", parent, pose, v)
    for v in ("side", "q3"):
        parent = "r01/a_base" if v == "side" else "r01/prowl_side"
        s[f"prowl_{v}"] = clay_scene(f"clay blockout, crouched prowl with the gaff low (the mocking bow), {v}", parent, PROWL, v)
    return s




def r02():
    s = {}
    forms = {0: "flat and sly", 1: "round and soft", 2: "wide and heavy-browed"}
    for form, fname in forms.items():
        pose = dict(STAGE, form=float(form))
        for v in ("side", "q3", "face"):
            s[f"stage{form}_{v}"] = clay_scene(f"head form {form} ({fname}) with eyes, nose, mouth, whiskers, on the stage-lean skeleton, {v}",
                                              f"r01/stage_{'side' if v != 'q3' else 'q3'}", pose, v)
    pose = dict(PINS, form=0.0)
    for v in ("side", "q3", "front"):
        s[f"pin0_{v}"] = clay_scene(f"upright pin skeleton with head form 0, thinner tail, narrower coat opening, {v}", f"r01/pin_{v}", pose, v)
    return s


EXPR_NAMES = ["smirk", "laugh", "mock surprise", "threat", "sly sideways look", "bow of defeat"]
EXPR_BODY = {0: {}, 1: dict(lean=0.02), 2: dict(lean=0.10), 3: dict(lean=0.30, crouch=0.02), 4: dict(lean=0.12), 5: dict(lean=0.55, crouch=0.03)}


def r03():
    s = {}
    neutral = dict(STAGE)
    for e in range(6):
        pose = dict(STAGE, expr=float(e), **EXPR_BODY[e])
        s[f"expr{e}_{EXPR_NAMES[e].split()[-1]}"] = scene(
            f"expression {e}, {EXPR_NAMES[e]}: head and shoulders, one camera for all six, value-study clay, front key", "r02/stage0_face",
            pose, "bust", "clay", cam_pose=neutral, sun="[0.55, 0.50, 0.65]")
    full = dict(STAGE)
    for v in ("side", "q3"):
        s[f"beauty_{v}"] = scene(f"first beauty: channel materials, props, lantern, dark water, back light, stage skeleton, {v}",
                                 f"r02/stage0_{v}", full, v, "real", lift=0.065, water=True)
    s["diag_nocoat"] = scene("cost test: the beauty scene without Coat and Belt in the schedule", "r03/beauty_side", full, "side", "real",
                             lift=0.065, water=True).replace("Torso, Coat, Belt, Tail", "Torso, Tail")
    s["diag_flat"] = scene("cost test: the beauty scene with the cheap flat channel material (mode 5) instead of the layered lobe",
                           "r03/beauty_side", full, "side", "chan", mode=5, lift=0.065, water=True)
    s["diag_headonly"] = scene("cost test: only Head, Eye and Bit in the schedule (a face and whiskers)", "r03/beauty_side", full, "side", "real",
                               lift=0.065, water=True).replace("Head0, Eye, Torso, Coat, Belt, Tail, Bit, Log, Water", "Head0, Eye, Bit")
    s["diag_logs"] = scene("cost test: only Log and Water in the schedule (the raft and the river)", "r03/beauty_side", full, "side", "real",
                           lift=0.065, water=True).replace("Head0, Eye, Torso, Coat, Belt, Tail, Bit, Log, Water", "Log, Water")
    return s


def r04():
    s = {}
    neutral = dict(STAGE)
    for e in range(6):
        pose = dict(STAGE, expr=float(e), **EXPR_BODY[e])
        s[f"expr{e}_{EXPR_NAMES[e].split()[-1]}"] = scene(
            f"expression {e}, {EXPR_NAMES[e]}: camera moved to 80 degrees so the gaff is beside the face, value-study clay, front key",
            f"r03/expr{e}_{EXPR_NAMES[e].split()[-1]}", pose, "bust", "clay", cam_pose=neutral, sun="[0.55, 0.50, 0.65]")
    full = dict(STAGE)
    kw = dict(lift=0.065, water=True)
    s["beauty_side"] = scene("beauty with brighter kicker and fill, darker sky, rough water (no sun road), bigger eyes and mustard patch, side",
                             "r03/beauty_side", full, "side", "real", **kw)
    s["beauty_q3"] = scene("beauty with brighter kicker and fill, darker sky, rough water (no sun road), bigger eyes and mustard patch, q3",
                           "r03/beauty_q3", full, "q3", "real", **kw)
    base = scene("x", "r04/beauty_q3", full, "q3", "real", **kw)
    noshadow = re.sub(r"  find_shadow_map\([^\n]*\n", "", base)
    s["cost_noshadow"] = noshadow.replace("# x\n", "# cost test: no shadow pass at all\n", 1)
    s["cost_shadow256"] = base.replace("size: 1024", "size: 256").replace("# x\n", "# cost test: shadow map 256 instead of 1024\n", 1)
    s["cost_casters"] = re.sub(r"find_shadow_map\([^\n]*\n", "find_shadow_map(Torso, Tail, Log, size: 1024)\n", base).replace("# x\n", "# cost test: only Torso, Tail and Log cast shadows\n", 1)
    s["cost_head_noshadow"] = re.sub(r"  find_shadow_map\([^\n]*\n", "", base).replace("Head0, Eye, Torso, Coat, Belt, Tail, Bit, Log, Water", "Head0, Eye, Bit").replace("# x\n", "# cost test: Head, Eye, Bit only, no shadow pass\n", 1)
    return s


CHANNELS = {1: "base colour", 2: "roughness", 3: "normal detail", 4: "wetness", 5: "material mask", 6: "fuzz"}


def r05():
    s = {}
    full = dict(STAGE)
    kw = dict(lift=0.065, water=True)
    s["ch0_beauty"] = scene("channel sheet 0: the beauty (form 4 head, gaff leaning back, brighter albedo, water spec 0.3), same pose and camera as the six channels",
                            "r04/beauty_q3", full, "q3", "real", **kw)
    for m, name in CHANNELS.items():
        s[f"ch{m}_{name.split()[-1]}"] = scene(f"channel sheet {m}: {name} alone as flat colour (identity film, no light)", "r04/beauty_q3",
                                              full, "q3", "chan", mode=m, **kw)
    for fur, name in ((1.0, "dry soft strands over the head (round-2 recipe: 35000/m2, wet 0)"), (2.0, "dry head strands plus wet strands along the tail")):
        s[f"fur{int(fur)}_face"] = scene(f"fur: {name}, face close-up", "r04/beauty_q3", dict(full, fur=fur), "face", "real", sun="[0.55, 0.50, 0.65]", **kw)
    s["fur2_q3"] = scene("fur: dry head strands plus wet tail strands, full figure q3", "r04/beauty_q3", dict(full, fur=2.0), "q3", "real", **kw)
    base = scene("x", "r05/ch0_beauty", full, "q3", "real", **kw)
    s["diag_headeye"] = base.replace("Head4, Eye, Torso, Coat, Belt, Tail, Bit, Log, Water", "Head4, Eye").replace("# x\n", "# cost test: Head and Eye only (no whiskers, no body, no water)\n", 1)
    s["diag_bitonly"] = base.replace("Head4, Eye, Torso, Coat, Belt, Tail, Bit, Log, Water", "Bit").replace("# x\n", "# cost test: Bit only (whiskers, gaff, belt things, lantern, lashings)\n", 1)
    return s


def r06():
    s = {}
    hero = dict(STAGE, fur=2.0)
    kw = dict(lift=0.065, water=True)
    neutral = dict(STAGE, fur=1.0)
    for e in range(6):
        pose = dict(neutral, expr=float(e), **EXPR_BODY[e])
        s[f"expr{e}_{EXPR_NAMES[e].split()[-1]}"] = scene(
            f"expression sheet {e}, {EXPR_NAMES[e]}: head and shoulders, one camera at 80 degrees, form 4, dry head strands, front key",
            f"r04/expr{e}_{EXPR_NAMES[e].split()[-1]}", pose, "bust", "real", cam_pose=neutral, sun="[0.55, 0.50, 0.65]")
    s["hero_q3"] = scene("the merged otter, default smirk: form 4 head, face numbers, costume and gaff, channel materials, voted fur, raft on dark water, back light, q3",
                         "r05/fur2_q3", hero, "q3", "real", **kw)
    s["hero_side"] = scene("the merged otter, smirk, side", "r06/hero_q3", hero, "side", "real", **kw)
    s["hero_front"] = scene("the merged otter, smirk, front", "r06/hero_q3", hero, "front", "real", **kw)
    s["hero_face"] = scene("the merged otter, smirk, face close-up with a front key", "r06/hero_q3", hero, "face", "real", sun="[0.55, 0.50, 0.65]", **kw)
    for v in ("side", "front"):
        s[f"mask_{v}"] = scene(f"silhouette test: black figure on white, {v}, to be read at 200 px", "r06/hero_q3", hero, v, "mask")
    return s


def r07():
    s = {}
    hero = dict(STAGE, fur=2.0)
    kw = dict(lift=0.065, water=True)
    neutral = dict(STAGE, fur=1.0, turn=0.0, tilt=0.05, nod=0.08)
    for e in range(6):
        pose = dict(neutral, expr=float(e), **EXPR_BODY[e])
        s[f"expr{e}_{EXPR_NAMES[e].split()[-1]}"] = scene(
            f"expression sheet v2, {e} {EXPR_NAMES[e]}: camera closer (0.40 m), head facing the camera, jaw and brow travel larger, dry head strands, front key",
            f"r06/expr{e}_{EXPR_NAMES[e].split()[-1]}", pose, "bust", "real", cam_pose=neutral, sun="[0.55, 0.50, 0.65]")
    s["hero_q3"] = scene("the merged otter, smirk (amused brows), shorter arms and milder elbows, q3", "r06/hero_q3", hero, "q3", "real", **kw)
    s["hero_back"] = scene("the merged otter, smirk, from behind into the low sun (rim light)", "r06/hero_q3", hero, "back", "real", **kw)
    for name, kind, mod in (("diag_head_wide", "Head4", "forms"), ("diag_head_narrow", "HeadN", "forms_narrow"), ("diag_head_simple", "HeadS", "forms_narrow")):
        what = {"Head4": "declared column ranges wide (the real kind)", "HeadN": "declared column ranges narrow (same geometry)", "HeadS": "a simple skull: cranium, cheek, muzzle only"}[kind]
        s[name] = f"""# cost test: the head alone, {what}
# parent: r05/diag_headeye
use self::{mod}::{{{kind}}}
use stdlib::integrators::direct::{{sun_sky}}
use self::otter::{{flat_sky}}
camera View {{ eye: [0.30, 0.38, 0.45]@World, at: [0.03, 0.33, 0.0]@World, fov: 38.0deg }}
build {{
  emit {kind}(c: [0.04, 0.33, 0.0]@World, nod: 0.1, turn: 0.22, tilt: 0.12, bl: 0.15, br: 0.5, tl: 0.1, tr: 0.35, ll: 0.25, lr: 0.05, kl: 0.2, kr: 1.0, jw: 0.0, pf: 0.3, er: 0.25, mode: -1.0)
}}
schedule Main {{
  use_camera(View)
  cull_indirect({kind})
  render_bundle(Vis64) {{ draw_indirect({kind}) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.55, 0.62, 0.56])
  tonemap_aces(ColorHdr, sky: flat_sky)
}}
"""
    return s


def r08():
    s = {}
    hero = dict(STAGE, fur=2.0)
    kw = dict(lift=0.065, water=True)
    s["hero_q3"] = scene("FINAL: the merged otter, default smirk, q3", "r07/hero_q3", hero, "q3", "real", **kw)
    s["hero_side"] = scene("FINAL: the merged otter, smirk, side", "r08/hero_q3", hero, "side", "real", **kw)
    s["hero_front"] = scene("FINAL: the merged otter, smirk, front", "r08/hero_q3", hero, "front", "real", **kw)
    s["hero_face"] = scene("FINAL: the merged otter, smirk, face close-up with a front key", "r08/hero_q3", hero, "face", "real", sun="[0.55, 0.50, 0.65]", **kw)
    for e in (4, 5):
        pose = dict(hero, expr=float(e), **EXPR_BODY[e])
        s[f"expr{e}_q3"] = scene(f"FINAL: the same otter in expression {e}, {EXPR_NAMES[e]}, q3", "r08/hero_q3", pose, "q3", "real", **kw)
    s["mood_q3"] = scene("FINAL: expression and walk from one stdlib mood: face_of(mood_ferocious()), q3", "r08/hero_q3",
                         dict(hero, **EXPR_BODY[3]), "q3", "real", expr_raw="face_of(mood_ferocious())",
                         extra_use="use self::face::{face_of}\nuse stdlib::motion::mood::{mood_ferocious}\n", **kw)
    for v in ("side", "front", "q3"):
        s[f"mask_{v}"] = scene(f"FINAL: silhouette test, black figure on white, {v}, to be read at 200 px", "r08/hero_q3", hero, v, "mask")
    return s


LIGHTS = {"a": "camera-side fill x3 (cool)", "b": "bright overcast sky", "c": "fixed front-right neutral fill", "d": "warm lantern-side fill",
          "e": "strong rim sun and moderate fill", "f": "warm dusk sky and warm kicker"}


def r09():
    s = {}
    hero = dict(STAGE, fur=2.0)
    kw = dict(lift=0.065, water=True)
    for k, name in LIGHTS.items():
        for v in ("q3", "side"):
            s[f"li_{k}_{v}"] = scene(f"light {k}: {name}, low sun kept behind, hero {v}", "r08/hero_" + v, hero, v, "real", light_fn=f"li_{k}", **kw)
    return s


FORM_NAMES = {4: "form 4 (brow pads, as r08)", 5: "form 5 (brow ridge: two broad sunk pads blended wide)", 6: "form 6 (low wide ridge, rounder nose pad, shallower pits)"}


def r10():
    """Face details and coat in one round (the GPU queue is the bottleneck): 6 face scenes, 6 coat scenes."""
    s = {}
    base = dict(STAGE, fur=1.0, turn=0.0, tilt=0.05, nod=0.08)
    kw = dict(lift=0.065, water=True, sun="[0.55, 0.50, 0.65]")
    for form, fname in FORM_NAMES.items():
        p0 = dict(base, form=float(form), expr=0.0)
        p2 = dict(base, form=float(form), expr=2.0)
        s[f"f{form}_smirk_front"] = scene(f"{fname}, smirk, front (satin nose pad, shallow pits, new smirk)", "r08/hero_face", p0, "facef", "real", **kw)
        s[f"f{form}_surprise_front"] = scene(f"{fname}, mock surprise, front (pushed apart from the smirk)", f"r10/f{form}_smirk_front", p2, "facef", "real", **kw)
    hero = dict(STAGE, fur=2.0, form=5.0)
    ckw = dict(lift=0.065, water=True, light_fn="li_g")
    names = {0: "smooth coat (r08)", 1: "mild folds", 2: "bold folds (belt cinch, back drape, elbow creases)", 3: "bold folds plus a rolled hem and rolled front edge"}
    for c, nm in names.items():
        s[f"coat{c}_q3"] = scene(f"coat {c}: {nm}; form 5 head, light g, q3", "r09/li_c_q3", dict(hero, coat=float(c)), "q3", "real", **ckw)
    s["coat3_side"] = scene("coat 3: bold folds plus rolled hem and front edge, side", "r10/coat3_q3", dict(hero, coat=3.0), "side", "real", **ckw)
    s["coat3_back"] = scene("coat 3: bold folds plus rolled hem and front edge, from behind (back drape)", "r10/coat3_q3", dict(hero, coat=3.0), "back", "real", **ckw)
    return s


def r11():
    """The final candidates: form 5 head, coat with bigger folds, light g, voted fur."""
    s = {}
    hero = dict(STAGE, fur=2.0, form=5.0, coat=3.0)
    kw = dict(lift=0.065, water=True, light_fn="li_g")
    s["hero_q3"] = scene("FINAL candidate: form 5 head (brow ridge, satin nose), coat 3 with bigger folds and rolled hem and edge, light g, q3", "r10/coat3_q3", hero, "q3", "real", **kw)
    s["hero_q3_coat2"] = scene("FINAL candidate: same with coat 2 (folds, no rolled edges), q3", "r11/hero_q3", dict(hero, coat=2.0), "q3", "real", **kw)
    s["hero_side"] = scene("FINAL candidate: side", "r11/hero_q3", hero, "side", "real", **kw)
    s["hero_front"] = scene("FINAL candidate: front", "r11/hero_q3", hero, "front", "real", **kw)
    s["hero_back"] = scene("FINAL candidate: from behind (back drape, belt cinch)", "r11/hero_q3", hero, "back", "real", **kw)
    s["hero_face"] = scene("FINAL candidate: face close-up, smirk, front key", "r11/hero_q3", hero, "face", "real", sun="[0.55, 0.50, 0.65]", **kw)
    for e in (4, 5):
        s[f"expr{e}_q3"] = scene(f"FINAL candidate: expression {e}, {EXPR_NAMES[e]}, q3", "r11/hero_q3", dict(hero, expr=float(e), **EXPR_BODY[e]), "q3", "real", **kw)
    for v in ("side", "q3"):
        s[f"mask_{v}"] = scene(f"silhouette, black on white, {v}", "r11/hero_q3", hero, v, "mask")
    return s


def r12():
    """Coat read: the folds are in the geometry (the normal view shows them) but the beauty shading hides them; r12 adds fold cavity shading."""
    s = {}
    hero = dict(STAGE, fur=2.0, form=5.0, coat=3.0)
    kw = dict(lift=0.065, water=True, light_fn="li_g")
    s["hero_q3"] = scene("coat 3 with cavity shading (valleys of the big folds 75% darker, ridges lighter and waxier), light g, q3", "r11/hero_q3", hero, "q3", "real", **kw)
    s["hero_back"] = scene("coat 3 with cavity shading, from behind", "r11/hero_back", hero, "back", "real", **kw)
    s["hero_side"] = scene("coat 3 with cavity shading, side", "r11/hero_side", hero, "side", "real", **kw)
    s["hero_back_rake"] = scene("coat 3 with cavity shading, from behind with the strong rim sun (light e) to rake the folds", "r11/hero_back", hero, "back", "real", lift=0.065, water=True, light_fn="li_e")
    return s


if __name__ == "__main__":
    rnd = sys.argv[1]
    write_round(rnd, globals()[rnd]())
