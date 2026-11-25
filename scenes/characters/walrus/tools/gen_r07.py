"""Round 7: head size and body width. F = narrower body with head scale 1.3 (tusks 19 cm); G = same body, head 1.15; E = r06 body.
Fixes from r06: pad mask is the slab, 520 longer bristles per side, cap raised and back with the anchor on the dome, shallow throat rolls."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r07"
os.makedirs(OUT, exist_ok=True)
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
G = dict(mod.BODY_F, hs=1.15, tusk=.17)
BODIES = {"f": mod.BODY_F, "g": G, "e": mod.BODY_E}
V = {
 "hero": ((0.12, 0.20, 1.00), (0.0, 0.23, 0.10), 34.0),
 "tq": ((-0.80, 0.34, 0.85), (0.0, 0.21, 0.10), 36.0),
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "side": ((-1.15, 0.26, 0.12), (0.0, 0.21, 0.10), 36.0),
 "front": ((0.10, 0.34, 1.15), (0.0, 0.21, 0.10), 36.0),
}
for k, b in BODIES.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h2", body=b, extras=EX, cfg=mod.LANTERN))
for k in ("f", "g"):
    open(f"{OUT}/walrus_{k}m.loft", "w").write(mod.module(k + "m", "h2", body=BODIES[k], extras=EX, cfg=mod.LANTERN, mask=True))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.42); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=mod.LANTERN, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
F = "F narrow body, head scale 1.3"
sc("f_hero", "walrus_f", "hero", "r06/hero", F + ": hero")
sc("f_tq", "walrus_f", "tq", "r06/tq", F + ": three-quarter")
sc("f_side", "walrus_f", "side", "r06/side", F + ": side")
sc("f_face", "walrus_f", "face", "r06/face", F + ": face")
sc("f_slam", "walrus_f", "hero", "r07/f_hero", F + ": stamp raised, whistle down", stamp=0.7, whistle=0.0)
sc("g_tq", "walrus_g", "tq", "r07/f_tq", "G narrow body, head scale 1.15: three-quarter")
sc("g_side", "walrus_g", "side", "r07/f_side", "G head 1.15: side")
sc("e_tq", "walrus_e", "tq", "r06/tq", "E (r06 body, head 1.1) with the r07 fixes: three-quarter")
for v in ("front", "side", "tq"):
    sc(f"f_mask_{v}", "walrus_fm", v, "r07/f_tq", f"F figure silhouette: {v}", mask=True)
sc("g_mask_side", "walrus_gm", "side", "r07/f_mask_side", "G figure silhouette: side", mask=True)
