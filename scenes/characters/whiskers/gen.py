"""Generate a round of scenes from parameters: python3 gen.py rNN  (reads ROUNDS below).
Every scene gets the two trail comment lines. Libraries in lib/ are copied beside the scenes."""
import sys, shutil, pathlib
HERE = pathlib.Path(__file__).parent

MUZZLE = '''# {label}
# parent: {parent}
use stdlib::integrators::direct::{{sun_sky}}
use stdlib::sky::environment::{{sky_color}}
use stdlib::sdf::solid::{{box_sdf}}
use stdlib::materials::bsdf::{{ggx}}
use self::muzzle::{{Pad, Whisker, muzzle}}

kind Backdrop @World () {{
  trace(p) = min(box_sdf(p - [0.0, -0.20, 0.0]@World, [1.0, 0.1, 1.0]), box_sdf(p - [0.0, 0.0, -0.45]@World, [1.0, 1.0, 0.1]))
  material(p, n) = ggx([0.20, 0.20, 0.19], 0.85, 0.0)
}}
camera View {{ eye: [{ex}, {ey}, {ez}]@World, at: [{ax}, {ay}, 0.0]@World, fov: {fov}deg }}
build {{
  muzzle({t0}s, {up}, {mv})
  emit Backdrop()
}}
schedule Main {{
  use_camera(View)
  cull_indirect(Pad, Whisker, Backdrop)
  render_bundle(Vis64) {{ draw_indirect(Pad, Whisker, Backdrop) }}
  find_shadow_map(Pad, Whisker, size: 2048)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [-0.7, 0.45, -0.25])
  tonemap_aces(ColorHdr, sky: sky_color)
}}
'''
BALL = '''# {label}
# parent: {parent}
use stdlib::integrators::direct::{{sun_sky}}
use stdlib::sky::environment::{{sky_color}}
use stdlib::sdf::solid::{{box_sdf}}
use stdlib::geometry::analytic::{{ray_ground}}
use stdlib::materials::bsdf::{{ggx}}
use self::coat::{{Pelt, Strand, coat}}

kind Floor @World () {{
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.5, 0]@World, [40, 0.5, 40])
  material(p, n) = ggx([0.20, 0.20, 0.19], 0.8, 0.0)
}}
camera View {{ eye: [0.34, 0.21, 0.52]@World, at: [0.06, 0.105, 0.0]@World, fov: 36.0deg }}
build {{
  coat({t0}s, {dens}, {len}, {rad}, {slack})
  emit Floor()
}}
schedule Main {{
  use_camera(View)
  cull_indirect(Pelt, Floor, Strand)
  render_bundle(Vis64) {{ draw_indirect(Pelt, Floor, Strand) }}
  find_shadow_map(Pelt, Strand, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.55, 0.62, 0.56])
  tonemap_aces(ColorHdr, sky: sky_color)
}}
'''
PAIR = '''# {label}
# parent: {parent}
use stdlib::integrators::direct::{{sun_sky}}
use stdlib::sky::environment::{{sky_color}}
use stdlib::sdf::solid::{{box_sdf}}
use stdlib::materials::bsdf::{{lambert}}
use self::muzzle::{{Whisker, pair}}

kind Backdrop @World () {{
  trace(p) = box_sdf(p - [0.0, 0.0, -0.2]@World, [1.0, 1.0, 0.1])
  material(p, n) = lambert([0.05, 0.05, 0.06])
}}
camera View {{ eye: [0.04, -0.005, 0.40]@World, at: [0.04, -0.005, 0.0]@World, fov: 30.0deg }}
build {{
  pair({t0}s)
  emit Backdrop()
}}
schedule Main {{
  use_camera(View)
  cull_indirect(Whisker, Backdrop)
  render_bundle(Vis64) {{ draw_indirect(Whisker, Backdrop) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [-0.7, 0.45, -0.25])
  tonemap_aces(ColorHdr, sky: sky_color)
}}
'''
BALLBASE = dict(t0=0.7, dens=1500.0, len=0.014, rad=0.0005, slack=0.004)
LOOPED = MUZZLE.replace("use self::muzzle::{{Pad, Whisker, muzzle}}", "use self::muzzle::{{Pad, muzzle_pad}}\nuse self::muzloop::{{Whiskers}}").replace("muzzle({t0}s, {up}, {mv})", "muzzle_pad({t0}s)\n  emit Whiskers(t0: {t0}s)").replace("Pad, Whisker, Backdrop","Pad, Whiskers, Backdrop").replace("Pad, Whisker, size","Pad, Whiskers, size")
BASE = dict(ex=0.07, ey=0.012, ez=0.30, ax=0.0, ay=-0.015, fov=34.0, t0=0.0, up=0.0, mv=0.0)

ROUNDS = {
 'r03': [
  ('rest', 'thicker, fewer quills (240, 22-65 mm, 0.6-1.3 mm root), new pad with nostrils; tight bounds when still', 'r02/rest', {}),
  ('snort', 'same muzzle 0.33 s into the snort, bounds sized for motion (mv=1)', 'r03/rest', dict(t0=0.33, mv=1.0)),
 ],
 'r02': [
  ('rest',  'muzzle at rest: 4-segment tapered quills, two-highlight fibre lobe, pad with pores; motion is a closed form of time', 'none', {}),
  ('snort', 'same muzzle 0.33 s into the snort (kicks have just stopped the head)', 'r02/rest', dict(t0=0.33)),
  ('settle', 'same muzzle 0.60 s into the snort (long quills still swinging)', 'r02/rest', dict(t0=0.60)),
 ],
}


LOOPS = {
 'r03': [('looped', 'the snort frame with all quills in ONE kind: visible loops over quills', 'r03/snort', dict(t0=0.33))],
}
PAIRS = {
 'r03': [('pair', 'measurement: the longest and shortest whisker side by side (not a design)', 'none', {})],
}
BALLS = {
 'r03': [
  ('ball_a', 'clumped coat, 1500 clumps per m2 of 5-20 strands, 14 mm, at rest', 'none', {}),
  ('ball_b', 'same, 3000 clumps per m2', 'r03/ball_a', dict(dens=3000.0)),
 ],
}


def main(rnd):
    d = HERE / 'rounds' / rnd
    d.mkdir(parents=True, exist_ok=True)
    for f in (HERE / 'lib').glob('*.loft'):
        shutil.copyfile(f, d / f.name)
    for name, label, parent, kw in ROUNDS.get(rnd, []):
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(MUZZLE.format(label=label, parent=parent, **p))
    for name, label, parent, kw in LOOPS.get(rnd, []):
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(LOOPED.format(label=label, parent=parent, **p))
    for name, label, parent, kw in PAIRS.get(rnd, []):
        (d / f'{name}.loft').write_text(PAIR.format(label=label, parent=parent, **dict(t0=0.0, **kw)))
    for name, label, parent, kw in BALLS.get(rnd, []):
        p = dict(BALLBASE, **kw)
        (d / f'{name}.loft').write_text(BALL.format(label=label, parent=parent, **p))


main(sys.argv[1])
