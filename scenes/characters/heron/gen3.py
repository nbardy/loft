"""Scene writer for the version-2 figure (r11 on): lit scenes with fog, a cold or warm light, positional heron(...) call."""
import math, shutil, sys
from pathlib import Path
HERE = Path(__file__).parent
sys.path.insert(0, str(HERE))
from gen import VIEWS, camera, sun_for

KINDS = "HeronCloak, HeronHead, HeronLegs, HeronStrip"
POSE_KEYS = ["look", "pitch", "hunch", "legs", "hood", "tex", "view", "mask"]
LIGHTS = {
  "moon": dict(sun_color="[1.4, 1.8, 2.6]", sky="zenith: [0.07, 0.11, 0.17], horizon: [0.20, 0.27, 0.31]", skyfn="moon", mist="[0.23, 0.30, 0.33]", angle=-40.0, elev=0.18),
  "moon_hard": dict(sun_color="[2.4, 3.0, 4.2]", sky="zenith: [0.03, 0.05, 0.09], horizon: [0.10, 0.14, 0.17]", skyfn="moon", mist="[0.12, 0.16, 0.19]", angle=-55.0, elev=0.12),
  "lantern": dict(sun_color="[3.2, 2.3, 1.4]", sky="zenith: [0.14, 0.15, 0.17], horizon: [0.34, 0.31, 0.27]", skyfn="dusk", mist="[0.44, 0.50, 0.51]", angle=-40.0, elev=0.14),
}

def call(a, yaw=None):
    d = dict(look="0.5rad", pitch="1.0rad", hunch="0.8", legs="2.0", hood="1.0", tex="1.0", view="0.0", mask="0.0"); d.update(a)
    return "heron(place([0.0, 0.16, 0.0]@World), " + ", ".join(str(d[k]) for k in POSE_KEYS) + ")"

def lit(title, parent, view, pose, light="moon", dist=0.76, target_y=0.44, cam=None, eye=None, shadow=512, snags=True):
    L = LIGHTS[light]
    s = sun_for(view, L["angle"], L["elev"])
    sv = f"[{s[0]:.3f}, {s[1]:.3f}, {s[2]:.3f}]"
    off, _ = VIEWS[view]
    ex, ez = off[0] * dist, off[2] * dist
    ey = target_y + off[1] * dist
    if eye is None:
        eye = (ex, ey, ez)
    n = math.hypot(eye[0], eye[2]); cx, cz = eye[0] / n, eye[2] / n
    back, perp = (-cx, -cz), (-cz, cx)
    env = f"  emit Post(at: [0.0, 0.16, 0.0]@World, tex: 1.0)\n  emit Marsh(eye: [{eye[0]:.3f}, {eye[1]:.3f}, {eye[2]:.3f}]@World, k: 1.0, mist: {L['mist']})\n"
    if snags:
        for (b, p, h, r, lean) in ((0.9, -0.45, 0.34, 0.05, 0.05), (1.6, 0.55, 0.46, 0.06, -0.04), (2.6, -0.9, 0.62, 0.08, 0.03)):
            x, z = back[0] * b + perp[0] * p, back[1] * b + perp[1] * p
            d = math.hypot(x - eye[0], z - eye[2])
            fog = 1 - math.exp(-max(d - 0.8, 0.0) * 1.0)
            env += f"  emit Snag(at: [{x:.3f}, 0.0, {z:.3f}]@World, r: {r}, h: {h}, lean: {lean}, fog: {fog:.2f}, mist: {L['mist']})\n"
    env += f"  emit Sun(dir: dir({sv}@World), color: {L['sun_color']})\n  emit Sky({L['sky']})\n"
    kinds = KINDS + ", Post, Marsh" + (", Snag" if snags else "")
    camtxt = cam or f"camera View {{ eye: [{eye[0]:.3f}, {eye[1]:.3f}, {eye[2]:.3f}]@World, at: [0.0, {target_y:.3f}, 0.0]@World, fov: 40.0deg }}"
    return (f"# {title}\n# parent: {parent}\nuse self::heron::{{heron, {KINDS}, Post, Marsh, Snag, moon, dusk}}\n"
            f"use stdlib::integrators::direct::{{sun_sky}}\n\n{camtxt}\nbuild {{\n  {call(pose)}\n{env}}}\n"
            f"schedule Main {{\n  use_camera(View)\n  cull_indirect({kinds})\n  render_bundle(Vis64) {{ draw_indirect({kinds}) }}\n"
            f"  find_shadow_map(HeronCloak, HeronHead, HeronStrip, Post, size: {shadow})\n  tile_classify(Vis64, tile: 8)\n"
            f"  shade_tiles(Vis64, light: sun_sky, sun: {sv})\n  tonemap_aces(ColorHdr, sky: {L['skyfn']})\n}}\n")

def write_round(rnd, scenes):
    out = HERE / "rounds" / rnd
    if out.exists():
        sys.exit(f"{out} exists")
    out.mkdir(parents=True)
    shutil.copyfile(HERE / "heron.loft", out / "heron.loft")
    for name, text in scenes.items():
        (out / f"{name}.loft").write_text(text)
    print(out, len(scenes), "scenes")

def masked(title, parent, view, pose, dist=0.70, target_y=0.44):
    p = dict(pose); p["mask"] = "1.0"; p["tex"] = "0.0"
    return (f"# {title}\n# parent: {parent}\nuse self::heron::{{heron, {KINDS}, bleach}}\nuse stdlib::integrators::direct::{{sun_sky}}\n\n"
            f"{camera(view, dist=dist, target_y=target_y, fov=40.0)}\nbuild {{\n  {call(p)}\n}}\n"
            f"schedule Main {{\n  use_camera(View)\n  cull_indirect({KINDS})\n  render_bundle(Vis64) {{ draw_indirect({KINDS}) }}\n  tile_classify(Vis64, tile: 8)\n"
            f"  shade_tiles(Vis64, light: sun_sky, sun: [0.45, 0.55, 0.70])\n  tonemap_aces(ColorHdr, sky: bleach)\n}}\n")
