"""Round 5: channel sheet. The carried figure (H2 head, K1 coat, BODY_E with hind flippers and toes, L1 lantern night) in the
beauty render plus flat roughness and material-id renders; the sheet tool adds albedo and normal beside each tile."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r05"
os.makedirs(OUT, exist_ok=True)
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
VIEWS = {
 "hero": ((0.12, 0.20, 1.00), (0.0, 0.23, 0.10), 34.0),
 "tq": ((-0.80, 0.34, 0.85), (0.0, 0.21, 0.10), 36.0),
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "back": ((0.70, 0.34, -0.80), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.15, 0.26, 0.12), (0.0, 0.21, 0.10), 36.0),
}
CFG = mod.LANTERN
for tag, ch in (("f", None), ("r", "rough"), ("m", "mask")):
    open(f"{OUT}/walrus_{tag}.loft", "w").write(mod.module(tag, "h2", body=mod.BODY_E, extras=EX, cfg=CFG, chan=ch))
parents = {"hero": "r04/l1_hero", "tq": "r04/l1_tq", "face": "r04/l1_face", "back": "r04/l1_back", "side": "r04/l1_side"}
names = {"f": "beauty", "r": "roughness (flat)", "m": "material id (flat)"}
for view, tags in (("hero", "frm"), ("tq", "frm"), ("face", "frm"), ("back", "f"), ("side", "f"), ("tq_up", "f")):
    for tag in tags:
        v = view.split("_")[0]
        eye, at, fov = VIEWS[v]
        kw = dict(tip=0.46, roll=0.12) if view == "tq_up" else dict(tip=0.42, roll=0.09)
        what = f"L1 {names[tag]}: {view}" + (" head tipped back to 0.46" if view == "tq_up" else "")
        par = "r04/l1_head_up" if view == "tq_up" else (parents[v] if tag == "f" else f"r05/{view}_f")
        open(f"{OUT}/{view}_{tag}.loft", "w").write(mod.scene(what, par, f"walrus_{tag}", eye, at, fov, extras=EX, cfg=CFG, **kw))
