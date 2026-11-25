"""Scene writer for the split module (round 5 on): one `heron(...)` call, positional because build fns take no named arguments."""
import math, shutil, sys
from pathlib import Path
HERE = Path(__file__).parent
sys.path.insert(0, str(HERE))
from gen import VIEWS, camera, sun_for

ORDER = ["look", "pitch", "sweep", "squeeze", "rise", "cowl", "stoop", "curl", "head", "tex", "view", "mask"]
DEFAULT = dict(look="0.6rad", pitch="1.33rad", sweep="0.0", squeeze="0.8", rise="0.076", cowl="1.0", stoop="0.0", curl="1.0", head="0.0", tex="0.0", view="0.0", mask="0.0")
KINDS = "HeronCloak, HeronHead, HeronLeg, HeronStole, HeronBell, HeronWeight, HeronTatter"

def call(args, yaw=None):
    a = dict(DEFAULT); a.update(args)
    pose = "place([0.0, 0.16, 0.0]@World" + (f", {yaw}rad" if yaw is not None else "") + ")"
    return f"heron({pose}, " + ", ".join(str(a[k]) for k in ORDER) + ")"

SCHED = """schedule Main {
  use_camera(View)
  cull_indirect(%(kinds)s)
  render_bundle(Vis64) { draw_indirect(%(kinds)s) }
  find_shadow_map(%(casters)s, size: %(shadow)s)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: %(sun)s)
  tonemap_aces(ColorHdr, sky: %(sky)s)
}
"""

def lit(title, parent, view, args, dist=0.8, target_y=0.33, angle=35.0, elev=0.30, post_tex=1.0, snags=True, sun_color="[3.2, 2.5, 1.7]",
        sky="zenith: [0.30, 0.40, 0.48], horizon: [0.52, 0.58, 0.58]", mask=False, flat_sun=None, cam=None,
        shadow=1024, casters=None, module="heron"):
    s = sun_for(view, angle, elev)
    sv = flat_sun or f"[{s[0]:.3f}, {s[1]:.3f}, {s[2]:.3f}]"
    a = dict(args)
    if mask:
        a["mask"] = "1.0"
    kinds = KINDS + ("" if mask else ", Post, Marsh" + (", Snag" if snags else ""))
    env = ""
    if not mask:
        env = f"  emit Post(at: [0.0, 0.16, 0.0]@World, tex: {post_tex})\n  emit Marsh(tex: {post_tex})\n"
        if snags:
            env += ("  emit Snag(at: [-0.45, 0.0, -0.75]@World, r: 0.05, h: 0.34, lean: 0.06, fog: 0.35)\n"
                    "  emit Snag(at: [0.35, 0.0, -1.35]@World, r: 0.06, h: 0.42, lean: -0.05, fog: 0.6)\n")
        env += f"  emit Sun(dir: dir({sv}@World), color: {sun_color})\n  emit Sky({sky})\n"
    casters = casters or ("HeronCloak, HeronHead, HeronStole, HeronWeight, HeronTatter" + ("" if mask else ", Post"))
    return (f"# {title}\n# parent: {parent}\nuse self::{module}::{{heron, {KINDS}, Post, Marsh, Snag, dusk, bleach}}\n"
            f"use stdlib::integrators::direct::{{sun_sky}}\n\n{cam or camera(view, dist=dist, target_y=target_y)}\nbuild {{\n  {call(a)}\n{env}}}\n"
            + sched(kinds, casters, sv, "bleach" if mask else "dusk", shadow))

def sched(kinds, casters, sun, sky, shadow):
    t = SCHED % dict(kinds=kinds, casters=casters, sun=sun, sky=sky, shadow=shadow)
    if shadow is None:
        t = "".join(l for l in t.splitlines(True) if "find_shadow_map" not in l)
    return t

def write_round(rnd, scenes):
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
