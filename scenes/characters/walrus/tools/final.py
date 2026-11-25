"""Writes the deliverable: walrus.loft (the module, L1 lantern night) and odd.loft (a scene: camera, odd, desk, ground, schedule)."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
K1 = dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)
EX = costume.extras_for(coat=True, props=True, hardware=True, pier=True, **K1)
src = mod.module("final", "h2", body=mod.BODY_J, name="walrus", extras=EX, cfg=mod.LANTERN)
open("walrus.loft", "w").write(src)
s = mod.scene("Harbour-master Odd Brasstusk: hero view (the module's own scene)", "none", "walrus", (0.12, 0.22, 1.05), (0.0, 0.24, 0.16), 34.0,
              tip=0.34, roll=0.09, stamp=0.0, whistle=0.8, extras=EX, cfg=mod.LANTERN)
open("odd.loft", "w").write(s)
