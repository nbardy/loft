"""r07: the channel sheet. T2 pose, four cameras; for each: the final picture, roughness (view 1) and part mask (view 2) as flat colour.
Run the sheet with SHEET_AOVS=albedo,normal so the renderer's own base colour and normal sit beside every tile."""
import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen2 import *
T2 = dict(rise="0.15", curl="1.3", stoop="0.3", pitch="1.35rad", sweep="0.2", squeeze="0.7", cowl="0.9", head="0.0", tex="1.0")
CAMS = {
  "side": (dict(view="side"), "r06/x06_T2_side"),
  "q3": (dict(view="q3"), "r06/x08_T2_q3"),
  "head": (dict(view="q3", cam="camera View { eye: [0.42, 0.70, 0.50]@World, at: [0.035, 0.60, 0.02]@World, fov: 28.0deg }"), "r06/x09_T2_head"),
  "hem": (dict(view="q3", cam="camera View { eye: [0.46, 0.16, 0.50]@World, at: [0.02, 0.14, 0.03]@World, fov: 34.0deg }"), "r05/w04_close_hem"),
}
S, i = {}, 0
for name, (kw, parent) in CAMS.items():
    for ch, v in (("final", "0.0"), ("roughness", "1.0"), ("partmask", "2.0")):
        a = dict(T2, view=v)
        S[f"y{i:02d}_{name}_{ch}"] = lit(f"{name} {ch}: T2, all kinds capsules (L 1), straight hem plus 16 tatter strips, collar cowl", parent, kw["view"], a,
                                         shadow=512, cam=kw.get("cam"))
        i += 1
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", S)
