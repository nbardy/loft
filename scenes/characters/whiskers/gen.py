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
  muzzle({t0}s, {up}, {mv}, {mat}, {chan})
  emit Backdrop()
}}
schedule Main {{
  use_camera(View)
  cull_indirect(Pad, Whisker, Backdrop)
  render_bundle(Vis64) {{ draw_indirect(Pad, Whisker, Backdrop) }}
  find_shadow_map(Pad, Whisker, size: {shadow})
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
use self::coat::{{Pelt, Strand, Patch, coat}}
use self::fibre::{{soft_sun}}

kind Floor @World () {{
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.5, 0]@World, [40, 0.5, 40])
  material(p, n) = ggx([0.20, 0.20, 0.19], 0.8, 0.0)
}}
camera View {{ eye: [0.34, 0.21, 0.52]@World, at: [0.06, 0.105, 0.0]@World, fov: 36.0deg }}
build {{
  coat({t0}s, {dens}, {len}, {rad}, {slack}, {mat}, {chan}, {looped})
  emit Floor()
}}
schedule Main {{
  use_camera(View)
  cull_indirect({kinds})
  render_bundle(Vis64) {{ draw_indirect({kinds}) }}
  find_shadow_map({cast}, size: 1024)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: {light}, sun: [0.55, 0.62, 0.56])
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
BALLBASE = dict(t0=0.7, dens=2500.0, len=0.016, rad=0.0004, slack=0.004, mat='[1.0, 0.0, 0.0, 0.0]', chan=0.0, light='sun_sky', looped=0.0, kinds='Pelt, Floor, Strand', cast='Pelt, Strand')
LOOPED = MUZZLE.replace("use self::muzzle::{{Pad, Whisker, muzzle}}", "use self::muzzle::{{Pad, muzzle_pad}}\nuse self::muzloop::{{Whiskers}}").replace("muzzle({t0}s, {up}, {mv}, {mat}, {chan})", "muzzle_pad({t0}s)\n  emit Whiskers(t0: {t0}s)").replace("Pad, Whisker, Backdrop","Pad, Whiskers, Backdrop").replace("Pad, Whisker, size","Pad, Whiskers, size")
COMBED = LOOPED.replace("use self::muzloop::{{Whiskers}}", "use self::muzloop::{{Comb, combs}}").replace("emit Whiskers(t0: {t0}s)", "combs({t0}s)").replace("Pad, Whiskers, Backdrop","Pad, Comb, Backdrop").replace("Pad, Whiskers, size","Pad, Comb, size")
BASE = dict(ex=0.06, ey=0.010, ez=0.27, ax=0.0, ay=-0.018, fov=34.0, t0=0.0, up=0.0, mv=0.0, mat='[1.0, 0.0, 0.0, 0.0]', chan=0.0, shadow=2048)

ROUNDS = {
 'r06': [
  ('clip_muzzle', 'clip scene: the r04 muzzle with bounds for motion; frames are t = k/30 s', 'r04/snort', dict(mv=1.0)),
 ],
 'r03': [
  ('rest', 'thicker, fewer quills (240, 22-65 mm, 0.6-1.3 mm root), new pad with nostrils; tight bounds when still', 'r02/rest', {}),
  ('snort', 'same muzzle 0.33 s into the snort, bounds sized for motion (mv=1)', 'r03/rest', dict(t0=0.33, mv=1.0)),
 ],
 'r08': [
  ('clip_muzzle3', 'clip scene: the r07 look v3 muzzle with bounds for motion; frames are t = k/30 s', 'r07/snort', dict(mv=1.0)),
 ],
 'r07': [
  ('rest', 'look v3: 200 quills with wide spread of length, thickness and colour (ivory to dark amber), longer outliers, pad cleft, closer camera', 'r04/rest', {}),
  ('snort', 'same muzzle 0.33 s into the snort (mv=1), one row per segment', 'r07/rest', dict(t0=0.33, mv=1.0)),
  ('m_all', 'all material changes together: flip +1, sat 0.6, depth 2.5, core 0.5', 'r07/rest', dict(mat='[1.0, 0.6, 2.5, 0.5]')),
  ('m_flow', 'channel alone: flow direction (select order fixed)', 'r07/rest', dict(chan=1.0)),
  ('m_depthc', 'channel alone: depth, root to tip', 'r07/rest', dict(chan=2.0)),
  ('m_clump', 'channel alone: quill id (select order fixed)', 'r07/rest', dict(chan=3.0)),
 ],
 'r04': [
  ('rest', 'amber bristles, 215 quills, more curl, shorter (22-58 mm), smaller head behind the pad; weaker glint', 'r03/rest', {}),
  ('snort', 'same muzzle 0.33 s into the snort (mv=1)', 'r04/rest', dict(t0=0.33, mv=1.0)),
  ('snort_s1k', 'the snort frame with a 1024 shadow map instead of 2048 (cost of the shadow pass)', 'r04/snort', dict(t0=0.33, mv=1.0, shadow=1024)),
  ('m_flip', 'highlights swapped: the pale one toward the root, the coloured one toward the tip (flip -1)', 'r04/rest', dict(mat='[-1.0, 0.0, 0.0, 0.0]')),
  ('m_sat', 'diffuse wraps past the terminator and takes a brightened, more saturated tint (sat 0.6)', 'r04/rest', dict(mat='[1.0, 0.6, 0.0, 0.0]')),
  ('m_depth', 'roots dark by exp(-2.5 * depth below the tip) instead of the smoothstep', 'r04/rest', dict(mat='[1.0, 0.0, 2.5, 0.0]')),
  ('m_core', 'cylinder core darker than its edges (core 0.6)', 'r04/rest', dict(mat='[1.0, 0.0, 0.0, 0.6]')),
  ('m_flow', 'channel alone: flow direction of each quill', 'r04/rest', dict(chan=1.0)),
  ('m_clump', 'channel alone: quill id', 'r04/rest', dict(chan=3.0)),
 ],
 'r02': [
  ('rest',  'muzzle at rest: 4-segment tapered quills, two-highlight fibre lobe, pad with pores; motion is a closed form of time', 'none', {}),
  ('snort', 'same muzzle 0.33 s into the snort (kicks have just stopped the head)', 'r02/rest', dict(t0=0.33)),
  ('settle', 'same muzzle 0.60 s into the snort (long quills still swinging)', 'r02/rest', dict(t0=0.60)),
 ],
}


COMBS = {
 'r07': [('comb', 'the snort frame as 18 looping rows, look v3', 'r06/comb', dict(t0=0.33))],
 'r06': [('comb', 'the snort frame with one looping row per lattice row (18 rows of 14 quills)', 'r04/looped', dict(t0=0.33))],
}
LOOPS = {
 'r07': [('looped', 'the snort frame as one looping row, look v3', 'r04/looped', dict(t0=0.33))],
 'r04': [('looped', 'the snort frame with all quills in ONE kind (loop in visible), new look', 'r04/snort', dict(t0=0.33))],
 'r03': [('looped', 'the snort frame with all quills in ONE kind: visible loops over quills', 'r03/snort', dict(t0=0.33))],
}
PAIRS = {
 'r06': [('clip_pair', 'clip scene: the longest and shortest whisker side by side, frames are t = k/30 s', 'r03/pair', {})],
 'r03': [('pair', 'measurement: the longest and shortest whisker side by side (not a design)', 'none', {})],
}
BALLS = {
 'r08': [
  ('clip_ball2', 'clip scene: patch coat dropped 5 cm with squash on landing; slack 0.07; frames are t = k/30 s', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', t0=0.0, slack=0.07)),
  ('b_land', 'the patch coat 0.337 s in: the landing squash at its deepest (sy about 0.88)', 'r08/clip_ball2', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', t0=0.337, slack=0.07)),
 ],
 'r06': [('clip_ball', 'clip scene: the r05 coat dropped 5 cm; bounds sized for the fall (slack 0.07); frames are t = k/30 s', 'r05/b_base', dict(t0=0.0, slack=0.07))],
 'r07': [
  ('b_rows', 'denser, longer, finer coat (4500 clumps per m2, 20 mm, 0.33 mm) as one row per strand: the cost of the old way', 'r05/b_base', dict(dens=4500.0, len=0.020, rad=0.00033)),
  ('b_patch', 'the same coat as one row per chart cell, tips blended toward the undercoat (tip 1.15, root 0.4)', 'r05/b_looped', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch')),
  ('b_flow', 'channel alone: flow direction (select order fixed)', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', chan=1.0)),
  ('b_depthc', 'channel alone: depth in coat, root to tip', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', chan=2.0)),
  ('b_clump', 'channel alone: clump id', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', chan=3.0)),
  ('b_wet', 'channel alone: wetness, flat zero because the coat is dry', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', chan=4.0)),
  ('b_all', 'combined materials on the patch coat: sat 0.6, depth 2.0, core 0.4, soft sun', 'r07/b_patch', dict(dens=4500.0, len=0.020, rad=0.00033, looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch', mat='[1.0, 0.6, 2.0, 0.4]', light='soft_sun')),
 ],
 'r05': [
  ('b_base', 'ball coat: undercoat muted to 35 percent, 2500 clumps per m2 of 16 mm strands, sun glint 0.2', 'r03/ball_a', {}),
  ('b_sat', 'ball coat: diffuse wraps and takes a saturated tint (sat 0.6)', 'r05/b_base', dict(mat='[1.0, 0.6, 0.0, 0.0]')),
  ('b_depth', 'ball coat: roots dark by exp(-2.5 * depth)', 'r05/b_base', dict(mat='[1.0, 0.0, 2.5, 0.0]')),
  ('b_soft', 'ball coat: soft partial shadow (soft_sun)', 'r05/b_base', dict(light='soft_sun')),
  ('b_flow', 'channel alone: flow direction', 'r05/b_base', dict(chan=1.0)),
  ('b_depthc', 'channel alone: depth in coat, root to tip', 'r05/b_base', dict(chan=2.0)),
  ('b_clump', 'channel alone: clump id', 'r05/b_base', dict(chan=3.0)),
  ('b_wet', 'channel alone: wetness (the coat is dry everywhere: flat zero)', 'r05/b_base', dict(chan=4.0)),
  ('b_looped', 'the same coat as one row per chart cell, visible loops over the cell clumps', 'r05/b_base', dict(looped=1.0, kinds='Pelt, Floor, Patch', cast='Pelt, Patch')),
 ],
 'r03': [
  ('ball_a', 'clumped coat, 1500 clumps per m2 of 5-20 strands, 14 mm, at rest', 'none', {}),
  ('ball_b', 'same, 3000 clumps per m2', 'r03/ball_a', dict(dens=3000.0)),
 ],
}


def main(rnd):
    d = HERE / 'rounds' / rnd
    if (d / '.frozen').exists():
        sys.exit(f'{rnd} is frozen (submitted); a fix is a new round')
    d.mkdir(parents=True, exist_ok=True)
    for f in (HERE / 'lib').glob('*.loft'):
        shutil.copyfile(f, d / f.name)
    for name, label, parent, kw in ROUNDS.get(rnd, []):
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(MUZZLE.format(label=label, parent=parent, **p))
    for name, label, parent, kw in LOOPS.get(rnd, []):
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(LOOPED.format(label=label, parent=parent, **p))
    for name, label, parent, kw in COMBS.get(rnd, []):
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(COMBED.format(label=label, parent=parent, **p))
    for name, label, parent, kw in PAIRS.get(rnd, []):
        (d / f'{name}.loft').write_text(PAIR.format(label=label, parent=parent, **dict(t0=0.0, **kw)))
    for name, label, parent, kw in BALLS.get(rnd, []):
        p = dict(BALLBASE, **kw)
        (d / f'{name}.loft').write_text(BALL.format(label=label, parent=parent, **p))


main(sys.argv[1])
