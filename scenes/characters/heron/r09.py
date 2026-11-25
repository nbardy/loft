"""r09: the hero set with the head in frame (r08 cropped it), a smooth flared bell, and a low three-quarter camera."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen2 import *
T2 = dict(rise="0.15", curl="1.3", stoop="0.3", pitch="1.35rad", sweep="0.2", squeeze="0.7", cowl="0.9", head="0.0", tex="1.0")
K = dict(dist=0.74, target_y=0.37, shadow=512, angle=-40.0, elev=0.14)
S = {}
S["h00_hero_side"] = lit("hero side, head in frame", "r08/z00_hero_side", "side", T2, **K)
S["h01_hero_front"] = lit("hero front", "r08/z01_hero_front", "front", T2, **K)
S["h02_hero_q3"] = lit("hero three quarter", "r08/z02_hero_q3", "q3", T2, **K)
S["h03_hero_back"] = lit("hero from behind-left", "r08/z03_hero_back", "back", T2, **K)
S["h04_hero_halo"] = lit("sun straight behind: halo", "r08/z04_hero_halo", "q3", T2, dist=0.74, target_y=0.37, shadow=512, angle=2.0, elev=0.16)
S["h05_hero_low"] = lit("low camera, three quarter, looking up at her", "r08/z02_hero_q3", "q3", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.55, 0.22, 0.58]@World, at: [0.0, 0.40, 0.0]@World, fov: 38.0deg }")
S["h06_head_a"] = lit("head close up a", "r08/z05_head_a", "q3", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.40, 0.68, 0.46]@World, at: [0.04, 0.60, 0.02]@World, fov: 26.0deg }")
S["h07_head_b"] = lit("head close up b, from the front", "r08/z06_head_b", "front", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.52, 0.62, 0.30]@World, at: [0.04, 0.58, 0.01]@World, fov: 26.0deg }")
S["h08_hem"] = lit("hem, tatters, weights, leg, bell (flared), post", "r08/z07_hem", "q3", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.46, 0.16, 0.50]@World, at: [0.02, 0.14, 0.03]@World, fov: 34.0deg }")
S["h09_mask_side"] = lit("MASK side", "r08/z08_mask_side", "side", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["h10_mask_front"] = lit("MASK front", "r08/z09_mask_front", "front", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["h11_mask_q3"] = lit("MASK three quarter", "r08/z10_mask_q3", "q3", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S)
