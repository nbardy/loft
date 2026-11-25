"""Round 4: night light and materials (stdlib lobes with named channels) on the carried figure (H2 head, K1 coat, pier)."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r04"
os.makedirs(OUT, exist_ok=True)
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
VIEWS = {
 "hero": ((0.12, 0.20, 1.00), (0.0, 0.23, 0.10), 34.0),
 "tq": ((-0.80, 0.34, 0.85), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.15, 0.26, 0.12), (0.0, 0.21, 0.10), 36.0),
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "back": ((0.70, 0.34, -0.80), (0.0, 0.21, 0.10), 36.0),
}
CFG = {"l1": ("L1 lantern night: low warm key behind his right, near-black blue sky, lantern fill from low front-left", mod.LANTERN),
       "l2": ("L2 cold moon: blue-white key from behind his left, lantern as the only warm light", mod.MOON),
       "l3": ("L3 dusk: amber low sun behind his right, teal sky, weak lantern", mod.DUSK)}
for k, (what, cfg) in CFG.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h2", body=mod.BODY_D, extras=EX, cfg=cfg))
def sc(name, k, view, parent, **kw):
    eye, at, fov = VIEWS[view]
    open(f"{OUT}/{name}.loft", "w").write(mod.scene(f"{CFG[k][0].split(':')[0]}: {view}" + kw.pop("note", ""), parent, f"walrus_{k}", eye, at, fov, extras=EX, cfg=CFG[k][1], **kw))
sc("l1_hero", "l1", "hero", "r03/k1_front")
sc("l1_tq", "l1", "tq", "r03/k1_tq")
sc("l1_side", "l1", "side", "r03/k1_side")
sc("l1_face", "l1", "face", "r03/k1_face")
sc("l1_back", "l1", "back", "r03/k1_side", note=" (rim light from behind)")
sc("l1_head_up", "l1", "tq", "r04/l1_tq", tip=0.46, roll=0.12, note=" head tipped back further, more tilt")
sc("l1_slam", "l1", "hero", "r04/l1_hero", stamp=0.7, whistle=0.0, note=" stamp paw raised, whistle arm down")
sc("l2_hero", "l2", "hero", "r04/l1_hero")
sc("l2_tq", "l2", "tq", "r04/l1_tq")
sc("l3_hero", "l3", "hero", "r04/l1_hero")
sc("l3_tq", "l3", "tq", "r04/l1_tq")
sc("l1_coat", "l1", "tq", "r04/l1_tq", note=" (coat and keys close)")
# the last one is a closer camera
eye, at, fov = (-0.38, 0.30, 0.62), (0.0, 0.18, 0.12), 30.0
open(f"{OUT}/l1_coat.loft", "w").write(mod.scene("L1 lantern night: coat, buttons, keys, left flipper close", "r04/l1_tq", "walrus_l1", eye, at, fov, extras=EX, cfg=CFG["l1"][1]))
