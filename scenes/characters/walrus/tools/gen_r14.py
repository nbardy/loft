"""Round 14 (second pass, final): r13 had no visible change at the nasal bridge (it was a beak) and hide spikes showed through the coat
where the head cut-out removes the coat. Three beak-less faces (N1 no bridge, N2 no bridge with a taller domed skull and lower brow,
N3 two raised nostril bosses), the coat cut-out 20 percent smaller; N1 shown from every side plus figure masks."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r14"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
B = dict(mod.BODY_L, tusk=.19, tx=.20)
V = {
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "hero": ((0.12, 0.26, 1.05), (0.0, 0.27, 0.16), 34.0),
 "side": ((-1.20, 0.26, 0.17), (0.0, 0.24, 0.16), 36.0),
 "back": ((0.70, 0.30, -0.80), (0.0, 0.24, 0.10), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
H = {"n1": "h4n1", "n2": "h4n2", "n3": "h4n3"}
for k, hk in H.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, hk, body=B, extras=EX, cfg=mod.MOON2, quills=(5, 10), qra=.0020))
open(f"{OUT}/walrus_n1m.loft", "w").write(mod.module("n1m", "h4n1", body=B, extras=EX, cfg=mod.MOON2, quills=(5, 10), qra=.0020, mask=True))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, f"walrus_{lib}", eye, at, fov, extras=EX, cfg=mod.MOON2, quills=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
D = {"n1": "N1 no nasal bridge", "n2": "N2 no bridge, taller domed skull, lower brow", "n3": "N3 two raised nostril bosses"}
for k in H:
    sc(f"{k}_face", k, "face", "r13/face", f"{D[k]}: face")
    sc(f"{k}_tq", k, "tq", "r13/tq", f"{D[k]}: level three-quarter")
sc("n1_hero", "n1", "hero", "r13/hero", "N1: front, slightly low")
sc("n1_side", "n1", "side", "r13/side", "N1: side")
sc("n1_back", "n1", "back", "r13/back", "N1: from behind, coat cut-out smaller")
sc("n1_slam", "n1", "hero", "r14/n1_hero", "N1: stamp paw raised, whistle arm down", stamp=0.7, whistle=0.0)
sc("n1_mask_front", "n1m", "front", "r13/mask_front", "N1 figure silhouette: front", mask=True)
sc("n1_mask_tq", "n1m", "tq", "r13/mask_tq", "N1 figure silhouette: three-quarter", mask=True)
