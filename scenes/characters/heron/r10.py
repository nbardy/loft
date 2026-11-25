"""r10: silhouette only. Four pose variants as black masks on white from side, front and three quarter."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen import camera, HERE
from gen2 import write_round
POSES = {
  "A_upright": ("upright executioner: hunch 0, bill 60 deg, one leg, head turned 0.5", dict(look="0.5rad", pitch="1.05rad", hunch="0.0", legs="1.0")),
  "B_deephunch": ("deep hunch: hunch 1.4, bill 49 deg, two legs", dict(look="0.3rad", pitch="0.85rad", hunch="1.4", legs="2.0")),
  "C_turned": ("head turned toward the camera: hunch 0.8, look 1.0, bill 57 deg, two legs", dict(look="1.0rad", pitch="1.0rad", hunch="0.8", legs="2.0")),
  "D_mid": ("mid hunch: hunch 0.8, bill 54 deg, two legs", dict(look="0.4rad", pitch="0.95rad", hunch="0.8", legs="2.0")),
}
S = {}
for i, (k, (what, a)) in enumerate(POSES.items()):
    for j, view in enumerate(("side", "front", "q3")):
        args = f"place([0.0, 0.16, 0.0]@World), {a['look']}, {a['pitch']}, {a['hunch']}, {a['legs']}, 1.0"
        S[f"m{i*3+j:02d}_{k}_{view}"] = f"""# MASK {k.split('_')[0]} {view}: {what}
# parent: none
use self::heron::{{heron, HeronBody, HeronHead, HeronLegs, HeronStrip, bleach}}
use stdlib::integrators::direct::{{sun_sky}}

{camera(view, dist=0.58, target_y=0.44)}
build {{
  heron({args})
}}
schedule Main {{
  use_camera(View)
  cull_indirect(HeronBody, HeronHead, HeronLegs, HeronStrip)
  render_bundle(Vis64) {{ draw_indirect(HeronBody, HeronHead, HeronLegs, HeronStrip) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.45, 0.55, 0.70])
  tonemap_aces(ColorHdr, sky: bleach)
}}
"""
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S)
