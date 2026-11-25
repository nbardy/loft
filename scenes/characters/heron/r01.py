import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen import *
SK = {
  "A_column": ("straight narrow column, tight S neck, beak near vertical", dict(sweep=0.0, squeeze=0.80, tuck=0.0, stoop=0.0, curl=1.0, pitch="1.36rad")),
  "B_sweep": ("cloak flows back, head forward of the shoulders, beak tilted forward", dict(sweep=1.0, squeeze=0.69, tuck=0.0, stoop=1.0, curl=1.0, pitch="1.15rad")),
  "C_wall": ("wide square shoulders, head sunk low, beak straight down", dict(sweep=0.0, squeeze=0.52, tuck=1.0, stoop=0.0, curl=0.6, pitch="1.50rad")),
}
scenes = {}
orig = (HERE.parent.parent / "heron.loft").read_text()
scenes["s0_orig"] = "# unchanged scenes/heron.loft (hunting heron, existing S-neck solve)\n# parent: none\n" + orig
i = 1
for key, (what, args) in SK.items():
    for view in ("side", "front", "q3"):
        name = f"s{i}_{key}_{view}"; i += 1
        scenes[name] = scene(f"blockout {key.split('_')[0]} {view}: {what}", "none", view, args)
write_round(sys.argv[1] if len(sys.argv)>1 else "_draft", scenes)
