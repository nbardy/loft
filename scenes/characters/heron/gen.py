"""Generate one round: python gen.py rNN  (reads rounds_spec.py's ROUNDS[rNN]); copies heron.loft into the round folder."""
import shutil, sys
from pathlib import Path

HERE = Path(__file__).parent
SPECS = {}

VIEWS = {
    "side": ([0.0, 0.0, 1.25], 0),
    "front": ([1.25, 0.0, 0.0], 0),
    "q3": ([0.88, 0.14, 0.88], 0),
    "back": ([-1.1, 0.1, 0.6], 0),
}

def camera(view, target_y=0.33, fov=40.0, dist=1.0, at_x=0.0):
    off, _ = VIEWS[view]
    e = [at_x + off[0] * dist, target_y + off[1] * dist, off[2] * dist]
    return f"camera View {{ eye: [{e[0]:.3f}, {e[1]:.3f}, {e[2]:.3f}]@World, at: [{at_x:.3f}, {target_y:.3f}, 0.0]@World, fov: {fov}deg }}"

SCHEDULE = """schedule Main {
  use_camera(View)
  cull_indirect(%(kinds)s)
  render_bundle(Vis64) { draw_indirect(%(kinds)s) }
  find_shadow_map(Heron, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: %(sun)s)
  tonemap_aces(ColorHdr, sky: %(sky)s)
}
"""

import math
def sun_for(view, angle=35.0, elev=0.30):
    """Direction toward a low sun behind the figure and to one side of the camera."""
    c = VIEWS[view][0]
    n = math.hypot(c[0], c[2])
    x, z = -c[0] / n, -c[2] / n
    th = math.radians(angle)
    sx, sz = x * math.cos(th) - z * math.sin(th), x * math.sin(th) + z * math.cos(th)
    v = [sx * 0.95, elev, sz * 0.95]
    m = math.sqrt(sum(a * a for a in v))
    return [a / m for a in v]

def lit_scene(title, parent, view, heron_args, dist=0.8, target_y=0.33, angle=35.0, elev=0.30, post_tex=1.0, snags=True, sun_color="[3.2, 2.5, 1.7]",
              sky="zenith: [0.30, 0.40, 0.48], horizon: [0.52, 0.58, 0.58]"):
    s = sun_for(view, angle, elev)
    sv = f"[{s[0]:.3f}, {s[1]:.3f}, {s[2]:.3f}]"
    args = dict(heron_args)
    a = ", ".join(f"{k}: {v}" for k, v in args.items())
    sn = ""
    if snags:
        sn = ("  emit Snag(at: [-0.45, 0.0, -0.75]@World, r: 0.05, h: 0.34, lean: 0.06, fog: 0.55)\n"
              "  emit Snag(at: [0.35, 0.0, -1.35]@World, r: 0.06, h: 0.42, lean: -0.05, fog: 0.8)\n")
    return f"""# {title}
# parent: {parent}
use self::heron::{{Heron, Post, Marsh, Snag, dusk}}
use stdlib::integrators::direct::{{sun_sky}}

{camera(view, dist=dist, target_y=target_y)}
build {{
  emit Heron(pose: place([0.0, 0.16, 0.0]@World){', ' + a if a else ''})
  emit Post(at: [0.0, 0.16, 0.0]@World, tex: 1.0)
  emit Marsh(tex: 1.0)
{sn}  emit Sun(dir: dir({sv}@World), color: {sun_color})
  emit Sky({sky})
}}
""" + (SCHEDULE % dict(kinds="Heron, Post, Marsh" + (", Snag" if snags else ""), sun=sv, sky="dusk")).replace("find_shadow_map(Heron, size: 1024)", "find_shadow_map(Heron, Post, size: 1024)")

def scene(title, parent, view, heron_args, sun="[0.45, 0.55, 0.70]", extra_build="", cam=None, mask=False, dist=1.0, target_y=0.33):
    args = dict(heron_args)
    if mask:
        args["mask"] = "1.0"
    a = ", ".join(f"{k}: {v}" for k, v in args.items())
    body = f"  emit Heron(pose: place([0.0, 0.16, 0.0]@World){', ' + a if a else ''})\n"
    kinds = "Heron"
    if not mask:
        body += "  emit Post(at: [0.0, 0.16, 0.0]@World)\n  emit Marsh()\n"
        kinds = "Heron, Post, Marsh"
    return f"""# {title}
# parent: {parent}
use self::heron::{{Heron, Post, Marsh, haze, bleach}}
use stdlib::integrators::direct::{{sun_sky}}

{cam or camera(view, dist=dist, target_y=target_y)}
build {{
{body}{extra_build}}}
""" + SCHEDULE % dict(kinds=kinds, sun=sun, sky="bleach" if mask else "haze")

def write_round(rnd, scenes, orig=None):
    out = HERE / "rounds" / rnd
    if rnd == "_draft":
        n = 1
        while (HERE / "rounds" / f"_draft{n}").exists():
            n += 1
        out = HERE / "rounds" / f"_draft{n}"
    if out.exists():
        sys.exit(f"{out} exists: never overwrite a round")
    out.mkdir(parents=True)
    shutil.copyfile(HERE / "heron.loft", out / "heron.loft")
    for name, text in scenes.items():
        (out / f"{name}.loft").write_text(text)
    print(out, len(scenes), "scenes")
