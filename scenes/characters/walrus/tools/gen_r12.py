"""Round 12 (second pass): r11 fixed. Quills now leave the slab along its surface normal and curl down (r11's hung down inside the slab, so
only the bottom rows showed); pad darker and mottled, 0.112 wide; skull wider; ivory matte; anchor on a flat brass disc higher on the dome so the
peak no longer hides the flukes. Variants: 60, 100, 144 quills; 0.7 mm micro displacement on the hide (normal channel) at 100 quills; one
light variant with the key from the front-left; figure-only masks with the wide splay. SHEET_AOVS=albedo,normal."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r12"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
B = dict(mod.BODY_L, tusk=.19, tx=.20)
V = {
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
W = {"w60": ((5, 6), .0026, 60), "w100": ((5, 10), .0020, 100), "w150": ((6, 12), .0016, 144)}
LIB = {}
for k, (q, ra, n) in W.items():
    LIB[k] = mod.MOON2
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4", body=B, extras=EX, cfg=mod.MOON2, quills=q, qra=ra))
LIB["w100u"] = mod.MOON2
open(f"{OUT}/walrus_w100u.loft", "w").write(mod.module("w100u", "h4", body=B, extras=EX, cfg=mod.MOON2, quills=W["w100"][0], qra=.0020, micro=0.0007))
LIB["w100f"] = mod.MOON3
open(f"{OUT}/walrus_w100f.loft", "w").write(mod.module("w100f", "h4", body=B, extras=EX, cfg=mod.MOON3, quills=W["w100"][0], qra=.0020))
open(f"{OUT}/walrus_mk.loft", "w").write(mod.module("mk", "h4", body=B, extras=EX, cfg=mod.MOON2, quills=W["w100"][0], qra=.0020, mask=True))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=LIB.get(lib.replace("walrus_", ""), mod.MOON2), quills=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
for k, (q, ra, n) in W.items():
    sc(f"{k}_face", f"walrus_{k}", "face", "r11/w100_face", f"{n} quills leaving the pad along its normal and curling down: face")
    sc(f"{k}_tq", f"walrus_{k}", "tq", "r11/w100_tq", f"{n} quills: level three-quarter")
sc("u_face", "walrus_w100u", "face", "r12/w100_face", "100 quills, 0.7 mm micro displacement on the hide (normal detail): face")
sc("u_tq", "walrus_w100u", "tq", "r12/w100_tq", "100 quills, 0.7 mm micro displacement: level three-quarter")
sc("f_face", "walrus_w100f", "face", "r12/w100_face", "100 quills, key light from the front-left: face")
sc("f_tq", "walrus_w100f", "tq", "r12/w100_tq", "100 quills, key light from the front-left: level three-quarter")
sc("mk_front", "walrus_mk", "front", "r11/tb_mask_front", "figure silhouette, tusks 19 cm splay 20 cm: front", mask=True)
sc("mk_tq", "walrus_mk", "tq", "r11/tb_mask_tq", "figure silhouette, tusks 19 cm splay 20 cm: three-quarter", mask=True)
