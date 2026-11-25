"""r08: hero set. T2 with a thinner bill, an eye stripe, a neck that darkens toward the shoulders; closer cameras; the low sun from r05/w05."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen2 import *
T2 = dict(rise="0.15", curl="1.3", stoop="0.3", pitch="1.35rad", sweep="0.2", squeeze="0.7", cowl="0.9", head="0.0", tex="1.0")
K = dict(dist=0.62, target_y=0.34, shadow=512, angle=-40.0, elev=0.14)
S = {}
S["z00_hero_side"] = lit("hero side: low sun behind-left, closer camera", "r07/y00_side_final", "side", T2, **K)
S["z01_hero_front"] = lit("hero front", "r06/x07_T2_front", "front", T2, **K)
S["z02_hero_q3"] = lit("hero three quarter", "r07/y03_q3_final", "q3", T2, **K)
S["z03_hero_back"] = lit("hero from behind-left", "r07/y03_q3_final", "back", T2, **K)
S["z04_hero_halo"] = lit("sun straight behind: halo", "r05/w07_sun_behind", "q3", T2, dist=0.62, target_y=0.34, shadow=512, angle=2.0, elev=0.16)
S["z05_head_a"] = lit("head close up a: thinner bill, eye stripe", "r07/y06_head_final", "q3", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.40, 0.68, 0.46]@World, at: [0.04, 0.60, 0.02]@World, fov: 26.0deg }")
S["z06_head_b"] = lit("head close up b: from the front, the eye toward the camera", "r07/y06_head_final", "front", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.52, 0.62, 0.30]@World, at: [0.04, 0.58, 0.01]@World, fov: 26.0deg }")
S["z07_hem"] = lit("hem, tatters, weights, leg, bell, post", "r07/y09_hem_final", "q3", T2, shadow=512, angle=-40.0, elev=0.14,
    cam="camera View { eye: [0.46, 0.16, 0.50]@World, at: [0.02, 0.14, 0.03]@World, fov: 34.0deg }")
S["z08_mask_side"] = lit("MASK side", "r06/x10_T2_mask_side", "side", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["z09_mask_front"] = lit("MASK front", "r06/x11_T2_mask_front", "front", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["z10_mask_q3"] = lit("MASK three quarter", "r06/x11_T2_mask_front", "q3", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["z11_chan_albedo_hero"] = lit("hero side again, roughness channel flat (view 1) for the final channel check", "r07/y01_side_roughness", "side", dict(T2, view="1.0"), **K)
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S)
