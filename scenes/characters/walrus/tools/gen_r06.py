"""Round 6: the carried figure with the r05 findings fixed: bristles over the whole slab, bigger eyes, an anchor that reads as one,
horn claws, throat rolls and forehead ridges as real geometry; the view set plus three figure-only silhouettes."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r06"
os.makedirs(OUT, exist_ok=True)
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
V = {
 "hero": ((0.12, 0.20, 1.00), (0.0, 0.23, 0.10), 34.0),
 "tq": ((-0.80, 0.34, 0.85), (0.0, 0.21, 0.10), 36.0),
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "back": ((0.70, 0.34, -0.80), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.15, 0.26, 0.12), (0.0, 0.21, 0.10), 36.0),
 "front": ((0.10, 0.34, 1.15), (0.0, 0.21, 0.10), 36.0),
 "coat": ((-0.38, 0.30, 0.62), (0.0, 0.18, 0.12), 30.0),
}
open(f"{OUT}/walrus_l1.loft", "w").write(mod.module("l1", "h2", body=mod.BODY_E, extras=EX, cfg=mod.LANTERN))
open(f"{OUT}/walrus_l2.loft", "w").write(mod.module("l2", "h2", body=mod.BODY_E, extras=EX, cfg=mod.MOON))
open(f"{OUT}/walrus_m.loft", "w").write(mod.module("m", "h2", body=mod.BODY_E, extras=EX, cfg=mod.LANTERN, mask=True))
def sc(name, lib, view, parent, what, cfg=mod.LANTERN, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.42); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=cfg, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
sc("hero", "walrus_l1", "hero", "r05/hero_f", "L1 hero: bristles over the slab, bigger eyes, anchor, claws")
sc("tq", "walrus_l1", "tq", "r05/tq_f", "L1 three-quarter")
sc("side", "walrus_l1", "side", "r05/side_f", "L1 side")
sc("face", "walrus_l1", "face", "r05/face_f", "L1 face close-up")
sc("back", "walrus_l1", "back", "r05/back_f", "L1 from behind: seam and belt")
sc("tq_up", "walrus_l1", "tq", "r05/tq_up_f", "L1 head tipped back to 0.50, more roll", tip=0.50, roll=0.14)
sc("slam", "walrus_l1", "hero", "r06/hero", "L1 stamp paw raised, whistle arm lowered", stamp=0.7, whistle=0.0)
sc("moon_hero", "walrus_l2", "hero", "r06/hero", "L2 cold moon hero", cfg=mod.MOON)
sc("coat", "walrus_l1", "coat", "r04/l1_coat", "L1 coat, buttons, keys, left flipper close")
for v in ("front", "side", "tq"):
    sc(f"mask_{v}", "walrus_m", v, f"r06/{v if v != 'front' else 'hero'}", f"figure silhouette (no desk, no pier): {v}", mask=True)
