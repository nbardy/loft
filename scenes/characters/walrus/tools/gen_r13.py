"""Round 13 (second pass, candidate final): r12 with the nasal bridge cut to a low ridge (it read as a beak), ivory 0.50, no back vent in the coat
(it showed hide spikes through the slit), micro displacement dropped (no visible gain, +25 ms cold). Full view set at the level three-quarter camera,
three figure-only masks, and alternates: 144 thinner quills and shorter tusks."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r13"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
BA = dict(mod.BODY_L, tusk=.19, tx=.20)
BS = dict(mod.BODY_L, tusk=.16, tx=.14)
V = {
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "hero": ((0.12, 0.26, 1.05), (0.0, 0.27, 0.16), 34.0),
 "side": ((-1.20, 0.26, 0.17), (0.0, 0.24, 0.16), 36.0),
 "back": ((0.70, 0.30, -0.80), (0.0, 0.24, 0.10), 36.0),
 "front": ((0.10, 0.28, 1.20), (0.0, 0.26, 0.15), 36.0),
}
mods = {"a": (BA, (5, 10), .0020, False), "b": (BA, (6, 12), .0016, False), "s": (BS, (5, 10), .0020, False), "am": (BA, (5, 10), .0020, True)}
for k, (b, q, ra, mk) in mods.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, "h4", body=b, extras=EX, cfg=mod.MOON2, quills=q, qra=ra, mask=mk))
def sc(name, lib, view, parent, what, mask=False, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    s = mod.scene(what, parent, f"walrus_{lib}", eye, at, fov, extras=EX, cfg=mod.MOON2, quills=True, **kw)
    if mask:
        s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
        for dead in (", Pier", ", Water", ", Floe", ", Props", ", Floor"):
            s = s.replace(dead, "")
    open(f"{OUT}/{name}.loft", "w").write(s)
sc("tq", "a", "tq", "r12/w100_tq", "A final: level three-quarter, 100 quills, cold moon")
sc("face", "a", "face", "r12/w100_face", "A final: face close-up, low nasal ridge, anchor disc, 100 quills")
sc("hero", "a", "hero", "r12/w100_tq", "A final: front, slightly low")
sc("side", "a", "side", "r12/w100_tq", "A final: side")
sc("back", "a", "back", "r12/w100_tq", "A final: from behind (coat without the vent)")
sc("slam", "a", "hero", "r13/hero", "A final: stamp paw raised, whistle arm down", stamp=0.7, whistle=0.0)
for v in ("front", "tq", "side"):
    sc(f"mask_{v}", "am", v, f"r12/mk_{v}" if v != "side" else "r12/mk_tq", f"A figure silhouette (tusks 19 cm, splay 20 cm): {v}", mask=True)
sc("b_face", "b", "face", "r13/face", "B: 144 thinner quills: face")
sc("b_tq", "b", "tq", "r13/tq", "B: 144 thinner quills: level three-quarter")
sc("s_tq", "s", "tq", "r13/tq", "S: shorter tusks (16 cm, splay 14 cm): level three-quarter")
