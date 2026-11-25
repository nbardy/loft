"""Round 12: channel sheet (SHEET_AOVS=albedo,normal) and readability. Three cold-moon variants (M1 = r10, M2 brighter sky and fill,
M3 key from the front-left), the hide with and without 0.7 mm micro displacement (normal detail), pad pores, and the view set at
the level three-quarter camera."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r12"
os.makedirs(OUT, exist_ok=True)
Q = (5, 10)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
B = mod.BODY_K
V = {
 "face": ((0.12, 0.37, 0.80), (0.0, 0.36, 0.24), 30.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "hero": ((0.12, 0.26, 1.05), (0.0, 0.27, 0.16), 34.0),
 "side": ((-1.20, 0.26, 0.17), (0.0, 0.24, 0.16), 36.0),
 "back": ((0.70, 0.30, -0.80), (0.0, 0.24, 0.10), 36.0),
}
LIB = {"m1": (mod.MOON, 0.0), "m2": (mod.MOON2, 0.0), "m3": (mod.MOON3, 0.0), "m2u": (mod.MOON2, 0.0007)}
for k, (cfg, mi) in LIB.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4", body=B, extras=EX, cfg=cfg, quills=Q, micro=mi))
def sc(name, lib, view, parent, what, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    open(f"{OUT}/{name}.loft", "w").write(mod.scene(what, parent, f"walrus_{lib}", eye, at, fov, extras=EX, cfg=LIB[lib][0], quills=True, **kw))
sc("m1_tq", "m1", "tq", "r10/q100_tq", "M1 cold moon (r10 light): level three-quarter")
sc("m2_tq", "m2", "tq", "r12/m1_tq", "M2 brighter sky and fill: level three-quarter")
sc("m3_tq", "m3", "tq", "r12/m1_tq", "M3 key from the front-left: level three-quarter")
sc("m1_face", "m1", "face", "r10/q100_face", "M1: face")
sc("m2_face", "m2", "face", "r12/m1_face", "M2: face")
sc("m3_face", "m3", "face", "r12/m1_face", "M3: face")
sc("u_face", "m2u", "face", "r12/m2_face", "M2 with 0.7 mm micro displacement on the hide, pad pores: face")
sc("u_tq", "m2u", "tq", "r12/m2_tq", "M2 with 0.7 mm micro displacement: level three-quarter")
sc("m2_hero", "m2", "hero", "r12/m2_tq", "M2: front")
sc("m2_side", "m2", "side", "r12/m2_tq", "M2: side")
sc("m2_back", "m2", "back", "r12/m2_tq", "M2: back")
sc("m2_slam", "m2", "hero", "r12/m2_hero", "M2: stamp paw raised, whistle arm down", stamp=0.7, whistle=0.0)
