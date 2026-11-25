import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen import *
B = {
  "S1_verdict": ("heron first, slim: long S neck, swept hem, beak 69 deg", "r02/t0%d_V2_heron_%s", 3, dict(rise=0.13, curl=1.2, stoop=0.7, pitch="1.2rad", sweep=0.6, squeeze=0.8, cowl=0.9, head=0.0, paint=1.0)),
  "S2_hooded": ("hooded: big cowl, hooded skull, beak 77 deg", "r02/t0%d_V1_hood_%s", 0, dict(rise=0.09, cowl=1.4, head=1.0, pitch="1.35rad", sweep=0.3, stoop=0.3, curl=0.9, squeeze=0.8, paint=1.0)),
  "S3_sentinel": ("sentinel: tall straight neck, stern brow, beak 80 deg", "r02/t0%d_V3_judge_%s", 6, dict(rise=0.15, curl=0.6, pitch="1.4rad", head=2.0, sweep=0.0, squeeze=0.85, stoop=0.2, cowl=0.8, paint=1.0)),
}
OFF = {"side": 0, "front": 1, "q3": 2}
scenes, i = {}, 0
for key, (what, par, base, args) in B.items():
    for view in ("side", "front", "q3"):
        scenes[f"u{i:02d}_{key}_{view}"] = scene(f"{key.split('_')[0]} {view}: {what}", par % (base + OFF[view], view), view, args, dist=0.80, target_y=0.33)
        i += 1
for key, (what, par, base, args) in B.items():
    scenes[f"u{i:02d}_{key}_mask_side"] = scene(f"MASK {key.split('_')[0]} side (black on white, no post)", par % (base, "side"), "side", args, mask=True, dist=0.70, target_y=0.30)
    i += 1
write_round(sys.argv[1] if len(sys.argv) > 1 else "_draft", scenes)
