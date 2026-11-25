"""Generate a round of Sly Marrow scenes from one table. Never overwrites a round.

    python3 gen.py r01        # writes rounds/r01/*.loft and copies the module in as otter.loft

Each scene is a few lines: a pose (positional, see `marrow` in otter.loft), a camera, a schedule. The first two lines
of every scene are the trail: what it changes, and its parent.
"""
import math
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
POSE_ORDER = ["lean", "sway", "crouch", "nod", "turn", "tilt", "head", "fat", "leg", "tail", "gaff", "form"]
BASE = HERE / "base_otter.loft"

PINS = dict(lean=0.0, sway=0.015, crouch=0.0, nod=0.3, turn=0.15, tilt=0.08, head=1.0, fat=1.0, leg=1.0, tail=0.5, gaff=0.06, form=0.0)
STAGE = dict(lean=0.18, sway=0.045, crouch=0.01, nod=0.3, turn=0.35, tilt=0.16, head=0.95, fat=0.95, leg=1.1, tail=1.0, gaff=0.22, form=0.0)
CHUNK = dict(lean=0.0, sway=0.0, crouch=0.02, nod=0.05, turn=0.0, tilt=0.0, head=1.15, fat=1.25, leg=0.8, tail=0.25, gaff=0.0, form=0.0)
PROWL = dict(lean=0.35, sway=0.03, crouch=0.04, nod=0.1, turn=0.25, tilt=0.12, head=1.0, fat=1.0, leg=1.0, tail=0.9, gaff=0.5, form=0.0)

VIEWS = {  # azimuth degrees from +z (his right side) toward +x (his front); elevation degrees
    "side": (0, 10), "front": (90, 10), "q3": (50, 12), "back": (180, 10), "q3b": (140, 12), "face": (40, 8),
}


def head_centre(pose):
    """Where marrow puts the head centre, for close-up cameras (same formula as the module)."""
    pel = (-0.030, 0.125 * pose["leg"] - pose["crouch"], pose["sway"])
    che = (pel[0] + 0.095 * math.sin(pose["lean"]) + 0.018, pel[1] + 0.095 * math.cos(pose["lean"]), pel[2] - 0.6 * pose["sway"])
    hd = 1.15 if pose["form"] > 2.5 else 1.0
    ky = [1.3, 1.6, 1.1, 1.3][int(pose["form"])]
    return (che[0] + 0.040, che[1] + 0.130 + 0.10 * (hd - 1.0) + 0.03 * (ky - 1.3), che[2])


def kinds_for(pose):
    return f"Head{int(pose['form'])}, Eye, Torso, Coat, Belt, Tail, Bit, Log"


def camera(view, pose=None, dist=1.12, at=(-0.03, 0.24, 0.0)):
    az, el = VIEWS[view]
    if view == "face":
        at, dist = head_centre(pose), 0.42
    a, e = math.radians(az), math.radians(el)
    eye = (at[0] + dist * math.cos(e) * math.sin(a), at[1] + dist * math.sin(e), at[2] + dist * math.cos(e) * math.cos(a))
    f = lambda v: "[" + ", ".join(f"{x:.4f}" for x in v) + "]@World"
    return f"camera View {{ eye: {f(eye)}, at: {f(at)}, fov: 38.0deg }}"


def clay_scene(what, parent, pose, view, light="[0.55, 0.62, 0.56]"):
    args = ", ".join(f"{pose[k]}" for k in POSE_ORDER)
    names = " ".join(POSE_ORDER)
    return f"""# {what}
# parent: {parent}
use self::otter::{{marrow, raft, Eye, Torso, Coat, Belt, Tail, Bit, Log, flat_sky}}
use self::forms::{{Head{int(pose["form"])}}}
use stdlib::integrators::direct::{{sun_sky}}
{camera(view, pose)}
build {{
  # marrow(at, {names})
  marrow([0.0, 0.0, 0.0]@World, {args})
  raft([0.0, 0.0, 0.0]@World)
}}
schedule Main {{
  use_camera(View)
  cull_indirect({kinds_for(pose)})
  render_bundle(Vis64) {{ draw_indirect({kinds_for(pose)}) }}
  find_shadow_map({kinds_for(pose)}, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: {light})
  tonemap_aces(ColorHdr, sky: flat_sky)
}}
"""


def write_round(rnd, scenes):
    out = HERE / "rounds" / rnd
    if out.exists():
        sys.exit(f"{out} exists: a round is never overwritten")
    out.mkdir(parents=True)
    for m in ("otter", "parts", "forms", "mat"):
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


if __name__ == "__main__":
    rnd = sys.argv[1]
    write_round(rnd, globals()[rnd]())
