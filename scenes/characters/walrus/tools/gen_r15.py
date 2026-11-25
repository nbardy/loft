"""Round 15 (third pass, one sheet): tusks rebuilt as thick tapered ivory cones from under the pad (roots a groove apart, widest at the root, blunt
point, a gentle forward-then-back curve, tips a little apart, hanging down to mid-chest, small brass / tarnished caps on the last eighth), and
the throat rolls narrowed so they stop poking through the coat shoulder. Face, quills, cap, light and body unchanged (r14 N3)."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r15"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
BA = dict(mod.BODY_L, tusk=.13, tz=.03, tx=.03, tr0=.022, tbx=.028)
BB = dict(mod.BODY_L, tusk=.17, tz=.05, tx=.05, tr0=.024, tbx=.030)
BC = dict(mod.BODY_L, tusk=.10, tz=.015, tx=.02, tr0=.021, tbx=.028)
V = {
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "hero": ((0.12, 0.26, 1.05), (0.0, 0.27, 0.16), 34.0),
 "side": ((-1.20, 0.26, 0.17), (0.0, 0.24, 0.16), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
for k, b, mk in (("a", BA, False), ("b", BB, False), ("c", BC, False), ("am", BA, True)):
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4n3", body=b, extras=EX, cfg=mod.MOON2, quills=(5, 10), qra=.0020, tusk2=True, mask=mk))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, f"walrus_{lib}", eye, at, fov, extras=EX, cfg=mod.MOON2, quills=True, tusk2=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
sc("a_face", "a", "face", "r14/n3_face", "A tusks: 13 cm thick cones from under the pad, gentle curve: face")
sc("b_face", "b", "face", "r15/a_face", "B tusks: 17 cm, more curve, tips further apart: face")
sc("c_face", "c", "face", "r15/a_face", "C tusks: 10 cm, nearly straight, short: face")
sc("a_tq", "a", "tq", "r14/n3_tq", "A tusks: level three-quarter (shoulder rolls narrowed)")
sc("a_front", "a", "front", "r14/n1_hero", "A tusks: front")
sc("a_side", "a", "side", "r14/n1_side", "A tusks: side")
sc("a_mask_front", "am", "front", "r14/n1_mask_front", "A tusks figure silhouette: front", mask=True)
sc("a_mask_tq", "am", "tq", "r14/n1_mask_tq", "A tusks figure silhouette: three-quarter", mask=True)
