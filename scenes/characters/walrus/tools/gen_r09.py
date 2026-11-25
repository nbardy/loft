"""Round 9: the head settled onto the shoulders (pivot y 0.315, tip 0.34), flatter skull, shorter brow so it stops reading as a hat brim,
bigger anchor, back vent in the coat. Same view set as r08, with r08 as the parent of each scene."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r09"
os.makedirs(OUT, exist_ok=True)
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
B = mod.BODY_J
V = {
 "hero": ((0.12, 0.22, 1.05), (0.0, 0.24, 0.16), 34.0),
 "tq": ((-0.80, 0.36, 0.90), (0.0, 0.22, 0.16), 36.0),
 "face": ((0.14, 0.37, 0.80), (0.0, 0.33, 0.22), 28.0),
 "back": ((0.70, 0.34, -0.80), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.20, 0.27, 0.16), (0.0, 0.22, 0.16), 36.0),
 "front": ((0.10, 0.34, 1.20), (0.0, 0.22, 0.14), 36.0),
 "coat": ((-0.38, 0.30, 0.66), (0.0, 0.18, 0.14), 30.0),
}
open(f"{OUT}/walrus_l1.loft", "w").write(mod.module("l1", "h2", body=B, extras=EX, cfg=mod.LANTERN))
open(f"{OUT}/walrus_l2.loft", "w").write(mod.module("l2", "h2", body=B, extras=EX, cfg=mod.MOON))
open(f"{OUT}/walrus_m.loft", "w").write(mod.module("m", "h2", body=B, extras=EX, cfg=mod.LANTERN, mask=True))
def sc(name, lib, view, parent, what, cfg=mod.LANTERN, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=cfg, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
sc("hero", "walrus_l1", "hero", "r08/hero", "L1 hero: head settled onto the shoulders (tip 0.34), flatter skull, shorter brow, bigger anchor")
sc("tq", "walrus_l1", "tq", "r08/tq", "L1 three-quarter")
sc("side", "walrus_l1", "side", "r08/side", "L1 side")
sc("face", "walrus_l1", "face", "r08/face", "L1 face close-up")
sc("back", "walrus_l1", "back", "r08/back", "L1 from behind")
sc("slam", "walrus_l1", "hero", "r09/hero", "L1 stamp paw raised, whistle arm lowered", stamp=0.7, whistle=0.0)
sc("tq_up", "walrus_l1", "tq", "r08/tq", "L1 head tipped back to 0.44, more roll", tip=0.44, roll=0.15)
sc("moon_hero", "walrus_l2", "hero", "r08/hero", "L2 cold moon hero", cfg=mod.MOON)
sc("coat", "walrus_l1", "coat", "r08/coat", "L1 coat, buttons, keys, left flipper close")
for v in ("front", "side", "tq"):
    sc(f"mask_{v}", "walrus_m", v, f"r08/mask_{v}", f"figure silhouette (no desk, no pier): {v}", mask=True)
