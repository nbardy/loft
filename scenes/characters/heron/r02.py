import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen import *
BUILDS = {
  "V1_hood": ("hooded: tall column, big cowl, hooded skull, beak 72 deg", dict(rise=0.07, cowl=1.3, sweep=0.3, squeeze=0.72, stoop=0.2, curl=0.8, pitch="1.25rad", head=1.0)),
  "V2_heron": ("heron first: long S neck above a swept cloak, beak 57 deg forward", dict(rise=0.11, cowl=0.7, sweep=1.0, squeeze=0.7, stoop=1.0, curl=1.2, pitch="1.0rad", head=0.0)),
  "V3_judge": ("judge: head sunk in a heavy cowl, stern brow, beak 80 deg down", dict(rise=0.04, cowl=1.5, sweep=0.0, squeeze=0.6, stoop=0.0, curl=0.5, pitch="1.4rad", head=2.0)),
}
PAR = {"V1": ("A_column", 1), "V2": ("B_sweep", 4), "V3": ("C_wall", 7)}
VOFF = {"side": 0, "front": 1, "q3": 2}
def parent(key, view):
    n, base = PAR[key[:2]]
    return f"r01/s{base + VOFF[view]}_{n}_{view}"
scenes = {}
i = 0
for key, (what, args) in BUILDS.items():
    for view in ("side", "front", "q3"):
        scenes[f"t{i:02d}_{key}_{view}"] = scene(f"{key.split('_')[0]} {view}: {what}", parent(key, view), view, args, dist=0.78, target_y=0.31)
        i += 1
for key, (what, args) in BUILDS.items():
    scenes[f"t{i:02d}_{key}_mask_side"] = scene(f"MASK {key.split('_')[0]} side (black on white, no post)", parent(key, "side"), "side", args, mask=True, dist=0.78, target_y=0.31)
    i += 1
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", scenes)
