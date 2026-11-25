"""Round 11 (second pass): r10 fixed. Wider pad (half-width 0.125 x head scale, wider than the narrower shoulders), nostril slits, thick quills
that hang down over the pad (60 thick, 100, 150 thin), a flat brass plaque for the anchor, ivory darker (r10 tusks were the brightest regions),
and three tusk shapes checked in figure-only masks. SHEET_AOVS=albedo,normal gives the channel views of every tile."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r11"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
BL = mod.BODY_L
BA = dict(BL, tusk=.20, tx=.17)
BB = dict(BL, tusk=.19, tx=.22)
BC = dict(BL, tusk=.18, tx=.10)
V = {
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
W = {"w60": ((5, 6), .0026, 60), "w100": ((5, 10), .0020, 100), "w150": ((6, 12), .0016, 144)}
for k, (q, ra, n) in W.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4", body=BA, extras=EX, cfg=mod.MOON2, quills=q, qra=ra))
for k, b in (("ta", BA), ("tb", BB), ("tc", BC)):
    open(f"{OUT}/walrus_{k}m.loft", "w").write(mod.module(k + "m", "h4", body=b, extras=EX, cfg=mod.MOON2, quills=W["w100"][0], qra=.0020, mask=True))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=mod.MOON2, quills=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
for k, (q, ra, n) in W.items():
    sc(f"{k}_face", f"walrus_{k}", "face", "r10/q100_face", f"{n} thick quills hanging over a wider pad, flat brass plaque anchor, cold moon: face")
    sc(f"{k}_tq", f"walrus_{k}", "tq", "r10/q100_tq", f"{n} quills, wider pad, cold moon: level three-quarter")
T = {"ta": "tusks 20 cm, splay 17 cm", "tb": "tusks 19 cm, wide splay 22 cm", "tc": "tusks 18 cm, splay 10 cm"}
for t in ("ta", "tb", "tc"):
    sc(f"{t}_mask_tq", f"walrus_{t}m", "tq", "r10/t2_mask_tq", f"figure silhouette, {T[t]}: three-quarter", mask=True)
    sc(f"{t}_mask_front", f"walrus_{t}m", "front", "r10/t2_mask_front", f"figure silhouette, {T[t]}: front", mask=True)
