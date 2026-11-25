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
  muzzle({t0}s, {up})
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
BASE = dict(ex=0.10, ey=0.05, ez=0.34, ax=0.0, ay=-0.02, fov=34.0, t0=0.0, up=0.0)

ROUNDS = {
 'r02': [
  ('rest',  'muzzle at rest: 4-segment tapered quills, two-highlight fibre lobe, pad with pores; motion is a closed form of time', 'none', {}),
  ('snort', 'same muzzle 0.33 s into the snort (kicks have just stopped the head)', 'r02/rest', dict(t0=0.33)),
  ('settle', 'same muzzle 0.60 s into the snort (long quills still swinging)', 'r02/rest', dict(t0=0.60)),
 ],
}


def main(rnd):
    d = HERE / 'rounds' / rnd
    d.mkdir(parents=True, exist_ok=True)
    for f in (HERE / 'lib').glob('*.loft'):
        shutil.copyfile(f, d / f.name)
    for name, label, parent, kw in ROUNDS[rnd]:
        p = dict(BASE, **kw)
        (d / f'{name}.loft').write_text(MUZZLE.format(label=label, parent=parent, **p))


main(sys.argv[1])
