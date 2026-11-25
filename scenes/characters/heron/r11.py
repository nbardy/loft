"""r11: cloth, face, staging on the two best silhouettes of r10: B deep hunch and C head turned toward the camera."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen3 import *
B = dict(look="0.3rad", pitch="0.85rad", hunch="1.4", legs="2.0", hood="1.0")
C = dict(look="1.0rad", pitch="1.0rad", hunch="0.8", legs="2.0", hood="1.0")
K = dict(dist=0.86, target_y=0.44)
S = {}
S["a00_B_q3"] = lit("B deep hunch, three quarter, cold moon", "r10/m05_B_deephunch_q3", "q3", B, **K)
S["a01_B_side"] = lit("B side", "r10/m03_B_deephunch_side", "side", B, **K)
S["a02_B_front"] = lit("B front", "r10/m04_B_deephunch_front", "front", B, **K)
S["a03_B_head"] = lit("B face close up: hood shadow, amber eyes, pale face and throat plume", "r10/m05_B_deephunch_q3", "q3", B,
    cam="camera View { eye: [0.42, 0.66, 0.40]@World, at: [0.10, 0.55, 0.02]@World, fov: 34.0deg }")
S["a04_B_folds"] = lit("B cloak folds close up (read the normal channel)", "r10/m05_B_deephunch_q3", "q3", B,
    cam="camera View { eye: [0.50, 0.40, 0.46]@World, at: [-0.01, 0.38, 0.0]@World, fov: 36.0deg }")
S["a05_B_mask_side"] = masked("MASK B side, rebuilt wedge, raised hem", "r10/m03_B_deephunch_side", "side", B)
S["a06_B_mask_front"] = masked("MASK B front", "r10/m04_B_deephunch_front", "front", B)
S["a07_C_q3"] = lit("C head turned toward the camera, three quarter", "r10/m08_C_turned_q3", "q3", C, **K)
S["a08_C_side"] = lit("C side", "r10/m06_C_turned_side", "side", C, **K)
S["a09_C_head"] = lit("C face close up", "r10/m08_C_turned_q3", "q3", C,
    cam="camera View { eye: [0.40, 0.66, 0.42]@World, at: [0.08, 0.56, 0.03]@World, fov: 34.0deg }")
S["a10_C_mask_side"] = masked("MASK C side", "r10/m06_C_turned_side", "side", C)
S["a11_C_mask_front"] = masked("MASK C front", "r10/m07_C_turned_front", "front", C)
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S) if len(sys.argv) > 1 else None
if len(sys.argv) == 1:
    import glob
    n = 1
    while (HERE / "rounds" / f"_draft{n}").exists(): n += 1
    write_round(f"_draft{n}", S)
