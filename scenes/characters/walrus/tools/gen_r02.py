"""Round 2: three head constructions on the carried skeleton, each from face, front, three-quarter, side."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r02"
os.makedirs(OUT, exist_ok=True)
VIEWS = {
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "front": ((0.10, 0.34, 1.15), (0.0, 0.21, 0.10), 36.0),
 "tq": ((-0.80, 0.36, 0.85), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.15, 0.28, 0.12), (0.0, 0.21, 0.10), 36.0),
}
WHAT = {"h1": "H1 blended skull: separate cushions, brow ridges, forehead folds",
        "h2": "H2 slab mask: one round-box moustache with a groove, brow ledge",
        "h3": "H3 jowl: hanging pad lobes, tall domed skull, three neck rings"}
EX = costume.extras_for(coat=False, hardware=False, pier=False)
for h in ("h1", "h2", "h3"):
    open(f"{OUT}/walrus_{h}.loft", "w").write(mod.module(h, h, body=mod.BODY_D, extras=EX))
    for vn, (eye, at, fov) in VIEWS.items():
        open(f"{OUT}/{h}_{vn}.loft", "w").write(mod.scene(f"{WHAT[h]}; {vn}", "r01/a_" + ("front" if vn in ("face", "front") else vn), f"walrus_{h}", eye, at, fov, extras=EX))
