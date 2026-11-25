import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen2 import *
S1 = dict(rise="0.13", curl="1.2", stoop="0.7", pitch="1.2rad", sweep="0.6", squeeze="0.8", cowl="0.9", head="0.0", tex="1.0")
NECK = dict(S1, curl="1.6", stoop="0.9", rise="0.14")
P = {"side": "r03/u00_S1_verdict_side", "front": "r03/u01_S1_verdict_front", "q3": "r03/u02_S1_verdict_q3"}
S = {}
S["w00_lit_side"] = lit("lit side: split kinds, textured, low warm sun behind-right of the camera", P["side"], "side", S1)
S["w01_lit_front"] = lit("lit front", P["front"], "front", S1)
S["w02_lit_q3"] = lit("lit three quarter", P["q3"], "q3", S1)
S["w03_close_head"] = lit("close up of the head, to judge the face", P["q3"], "q3", S1,
    cam="camera View { eye: [0.42, 0.66, 0.50]@World, at: [0.035, 0.57, 0.02]@World, fov: 28.0deg }", snags=True)
S["w04_close_hem"] = lit("close up of hem, weights, leg, bell and post top", P["q3"], "q3", S1,
    cam="camera View { eye: [0.46, 0.16, 0.50]@World, at: [0.02, 0.14, 0.03]@World, fov: 34.0deg }", snags=True)
S["w05_sun_low_left"] = lit("sun low behind-left, elevation 0.12: long rim on the cloak", P["side"], "side", S1, angle=-40.0, elev=0.12)
S["w06_sun_key_front"] = lit("sun from the front-left, high: a key light for comparison", P["side"], "side", S1, angle=150.0, elev=0.55,
                             sun_color="[2.6, 2.3, 1.9]")
S["w07_sun_behind"] = lit("sun straight behind: a silhouette with a halo", P["side"], "side", S1, angle=2.0, elev=0.18)
S["w08_neck_side"] = lit("neck S pushed (curl 1.6, stoop 0.9, rise 0.14)", P["side"], "side", NECK)
S["w09_neck_q3"] = lit("neck S pushed, three quarter", P["q3"], "q3", NECK)
S["w10_mask_side"] = lit("MASK S1 side (black on white, no post, no bell in the measurement)", P["side"], "side", S1, mask=True, dist=0.70, target_y=0.30)
S["w11_mask_neck"] = lit("MASK neck variant side", P["side"], "side", NECK, mask=True, dist=0.70, target_y=0.30)
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S)
