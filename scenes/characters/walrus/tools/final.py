"""Writes the deliverable: walrus.loft (the module) and odd.loft (a scene that uses it). Second pass: walrus face (h4), body L,
curved tapered quills, cold moon."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.07, collar=(.11, .07, .09), sleeves=True, hem=.105)
B = dict(mod.BODY_L, tusk=.13, tz=.03, tx=.03, tr0=.022, tbx=.028)
Q, QRA = (5, 10), .0020
src = mod.module("final", "h4n3", body=B, tusk2=True, name="walrus", extras=EX, cfg=mod.MOON2, quills=Q, qra=QRA)
open("walrus.loft", "w").write(src)
for name, eye, at, fov, what in (("odd", (-0.85, 0.26, 0.82), (0.0, 0.22, 0.17), 36.0, "level three-quarter"),
                                  ("odd_face", (0.12, 0.37, 0.82), (0.0, 0.35, 0.24), 34.0, "face close-up")):
    s = mod.scene(f"Harbour-master Odd Brasstusk, {what} (the module's own scene)", "none", "walrus", eye, at, fov, tip=0.34, roll=0.09,
                  stamp=0.0, whistle=0.8, extras=EX, cfg=mod.MOON2, quills=True, tusk2=True)
    open(name + ".loft", "w").write(s)
