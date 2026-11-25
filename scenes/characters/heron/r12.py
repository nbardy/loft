"""r12: finals and choices, one change per pair: light (moon vs moon_hard), hood (up vs back), pose (C vs B), plus views and face close-ups."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen3 import *
B = dict(look="0.3rad", pitch="0.85rad", hunch="1.4", legs="2.0", hood="1.0")
C = dict(look="1.0rad", pitch="1.0rad", hunch="0.8", legs="2.0", hood="1.0")
CBACK = dict(C, hood="0.0")
K = dict(dist=0.86, target_y=0.44)
FC = "camera View { eye: [0.40, 0.66, 0.42]@World, at: [0.08, 0.56, 0.03]@World, fov: 34.0deg }"
FB = "camera View { eye: [0.42, 0.66, 0.40]@World, at: [0.10, 0.55, 0.02]@World, fov: 34.0deg }"
S = {}
S["f00_C_q3_moon"] = lit("hero: C three quarter, cold moon (low key, pale rim); hood up", "r11/a07_C_q3", "q3", C, **K)
S["f01_C_q3_moon_hard"] = lit("PAIR light: same, harder moon (deeper dark, stronger rim)", "r12/f00_C_q3_moon", "q3", C, light="moon_hard", **K)
S["f02_C_q3_hood_back"] = lit("PAIR hood: same as f00 but the hood thrown back on the shoulders", "r12/f00_C_q3_moon", "q3", CBACK, **K)
S["f03_B_q3_moon"] = lit("PAIR pose: B deep hunch, same light and camera as f00", "r11/a00_B_q3", "q3", B, **K)
S["f04_C_side_moon"] = lit("C side", "r11/a08_C_side", "side", C, **K)
S["f05_C_front_moon"] = lit("C front", "r12/f00_C_q3_moon", "front", C, **K)
S["f06_C_face_moon"] = lit("C face close up, moon", "r11/a09_C_head", "q3", C, cam=FC)
S["f07_C_face_moon_hard"] = lit("PAIR light: face close up, harder moon", "r12/f06_C_face_moon", "q3", C, light="moon_hard", cam=FC)
S["f08_C_face_hood_back"] = lit("PAIR hood: face close up, hood back", "r12/f06_C_face_moon", "q3", CBACK, cam=FC)
S["f09_B_side_moon"] = lit("B side", "r11/a01_B_side", "side", B, **K)
S["f10_B_front_moon"] = lit("B front", "r11/a02_B_front", "front", B, **K)
S["f11_B_face_moon"] = lit("B face close up", "r11/a03_B_head", "q3", B, cam=FB)
if len(sys.argv) > 1:
    write_round(sys.argv[1], S)
else:
    n = 1
    while (HERE / "rounds" / f"_draft{n}").exists(): n += 1
    write_round(f"_draft{n}", S)
