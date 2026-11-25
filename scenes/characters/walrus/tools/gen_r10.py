"""Round 10 (second pass): a walrus face (broad flat moustache slab wider than the skull, nostrils on top, small eyes set high and
wide), curved tapered quills after the whisker study (60, 100 and 150 of them), cold moon light, and longer tusks in three splays
checked in the figure-only masks. Level three-quarter camera (the owner's pick)."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r10"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
B1 = mod.BODY_K
B2 = dict(mod.BODY_K, tusk=.24, tx=.17)
B3 = dict(mod.BODY_K, tusk=.25, tx=.05)
V = {
 "face": ((0.12, 0.37, 0.80), (0.0, 0.36, 0.24), 30.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
Q = {"q60": (5, 6), "q100": (5, 10), "q150": (6, 12)}
for k, q in Q.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4", body=B1, extras=EX, cfg=mod.MOON2, quills=q))
for k, b in (("t1", B1), ("t2", B2), ("t3", B3)):
    open(f"{OUT}/walrus_{k}m.loft", "w").write(mod.module(k + "m", "h4", body=b, extras=EX, cfg=mod.MOON2, quills=Q["q100"], mask=True))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, lib, eye, at, fov, extras=EX, cfg=mod.MOON2, quills=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
for k in Q:
    n = {"q60": 60, "q100": 100, "q150": 144}[k]
    sc(f"{k}_face", f"walrus_{k}", "face", "r09/face", f"{n} quills, walrus face (slab pad, nostrils on top, small high eyes), cold moon: face")
    sc(f"{k}_tq", f"walrus_{k}", "tq", "r09/tq", f"{n} quills, walrus face, cold moon: level three-quarter")
T = {"t1": "tusks 23 cm, splay 12 cm", "t2": "tusks 24 cm, splay 17 cm (wide V)", "t3": "tusks 25 cm, splay 5 cm (nearly straight)"}
for t in ("t1", "t2", "t3"):
    sc(f"{t}_mask_tq", f"walrus_{t}m", "tq", "r09/mask_tq", f"figure silhouette {T[t]}: three-quarter", mask=True)
    sc(f"{t}_mask_front", f"walrus_{t}m", "front", "r09/mask_front", f"figure silhouette {T[t]}: front", mask=True)
