"""Round 16 (fourth pass, one sheet): the r15 character (N3 head, quills, version A tusks, fixed shoulder) back in the r09 front staging.
r09's moon_hero differs from r15's front in: camera (eye 0.12, 0.22, 1.05 at 0, 0.24, 0.16, fov 34 against 0.10, 0.28, 1.20 at 0, 0.26, 0.15, fov 36),
and in the light only: key 0.5/0.68/1.0 against 1.1/1.4/1.8, sky zenith 0.03/0.055/0.12 and horizon 0.09/0.13/0.19 against 0.10/0.16/0.30 and
0.26/0.34/0.48, and the lantern fill 1.7/0.95/0.4 (warm, strong, from low front-left) against 0.5/0.62/0.85 (cool). The hide albedo formula is unchanged."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
OUT = "rounds/r16"
os.makedirs(OUT, exist_ok=True)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
BA = dict(mod.BODY_L, tusk=.13, tz=.03, tx=.03, tr0=.022, tbx=.028)
BB = dict(mod.BODY_L, tusk=.17, tz=.05, tx=.05, tr0=.024, tbx=.030)
V = {
 "r09": ((0.12, 0.22, 1.05), (0.0, 0.24, 0.16), 34.0),
 "tq": ((-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0),
 "face": ((0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0),
}
HEAD = {"o": "h2", "m": "h4m"}
MODS = {"w": (BA, mod.R09MOON, 1.0), "o": (BA, mod.R09MOON, 1.0), "m": (BA, mod.R09MOON, 1.0), "c": (BA, mod.MOON2, 1.0), "d": (BA, mod.R09MOON, 0.8), "b": (BB, mod.R09MOON, 1.0)}
CFG = {}
for k, (b, cfg, qd) in MODS.items():
    CFG[k] = cfg
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, HEAD.get(k, "h4n3"), body=b, extras=EX, cfg=cfg, quills=(5, 10), qra=.0020, tusk2=True, qdim=qd))
def sc(name, lib, view, parent, what, **kw):
    eye, at, fov = V[view]
    kw.setdefault("tip", 0.34); kw.setdefault("roll", 0.09)
    open(f"{OUT}/{name}.loft", "w").write(mod.scene(what, parent, f"walrus_{lib}", eye, at, fov, extras=EX, cfg=CFG[lib], quills=True, tusk2=True, **kw))
sc("s1_front_r09", "w", "r09", "r09/moon_hero", "1 front in the r09 staging (r09 camera, r09 moon and warm lantern fill) with the r15 character")
sc("s2_front_r15light", "c", "r09", "r16/s1_front_r09", "2 front: r09 camera, r15 light (MOON2 cool fill, bright sky)")
sc("s3_tq_r09light", "w", "tq", "r15/a_tq", "3a level three-quarter with the r09 moon and warm fill")
sc("s3_face_r09light", "w", "face", "r14/n3_face", "3b face close-up with the r09 moon and warm fill")
sc("s4_quills_dim", "d", "r09", "r16/s1_front_r09", "4 as scene 1 with the quills dimmed (tint 0.8, diffuse 0.18)")
sc("s5_tusks_b", "b", "r09", "r16/s1_front_r09", "5 as scene 1 with tusks B (17 cm, more curve, tips 5 cm apart)")
sc("s6_oldhead_r09", "o", "r09", "r16/s1_front_r09", "6 the r09 head (first-pass face) with the new quills and tusks A, r09 staging (isolates face shape)")
sc("s7_midhead_r09", "m", "r09", "r16/s1_front_r09", "7 a middle head: N3 eyes, brow, bosses and pad with a bigger skull (pad 1.24 x skull, not 1.47), r09 staging")
sc("s8_tq_midhead", "m", "tq", "r16/s3_tq_r09light", "8 the middle head at the level three-quarter camera with the r09 light")
