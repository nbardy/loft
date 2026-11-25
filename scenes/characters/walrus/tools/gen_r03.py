"""Round 3: costume and props on the carried head: three coats, three views each, plus a coat close-up and figure masks."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import mod, costume
HEAD = sys.argv[1] if len(sys.argv) > 1 else "h1"
OUT = "rounds/r03"
os.makedirs(OUT, exist_ok=True)
VIEWS = {
 "front": ((0.10, 0.34, 1.15), (0.0, 0.21, 0.10), 36.0),
 "tq": ((-0.80, 0.36, 0.85), (0.0, 0.21, 0.10), 36.0),
 "side": ((-1.15, 0.28, 0.12), (0.0, 0.21, 0.10), 36.0),
 "face": ((0.14, 0.34, 0.72), (0.0, 0.31, 0.16), 28.0),
 "coat": ((-0.38, 0.30, 0.62), (0.0, 0.18, 0.12), 30.0),
}
VAR = {
 "k1": ("K1 open greatcoat: wide opening, big collar, sleeves over the flipper roots, double row of buttons", dict(open_x=.085, collar=(.125, .075, .10), sleeves=True, hem=.105)),
 "k2": ("K2 tight coat: narrow opening, small collar, long hem", dict(open_x=.055, collar=(.110, .060, .095), sleeves=True, hem=.130)),
 "k3": ("K3 sleeveless cape: wide opening, tall collar, short hem", dict(open_x=.075, collar=(.135, .090, .105), sleeves=False, hem=.090)),
}
def ex(k): return costume.extras_for(coat=True, props=True, hardware=True, pier=False, **VAR[k][1])
for k, (what, kw) in VAR.items():
    open(f"{OUT}/walrus_{k}.loft", "w").write(mod.module(k, HEAD, body=mod.BODY_D, extras=ex(k)))
    for vn in (("front", "tq", "side") if k != "k3" else ("tq", "side")):
        eye, at, fov = VIEWS[vn]
        open(f"{OUT}/{k}_{vn}.loft", "w").write(mod.scene(f"{what}; {vn}", "r02/%s_%s" % (HEAD, "tq" if vn != "side" else "side"), f"walrus_{k}", eye, at, fov, stamp=0.0, whistle=0.8, extras=ex(k)))
eye, at, fov = VIEWS["coat"]
open(f"{OUT}/k1_coat.loft", "w").write(mod.scene(VAR["k1"][0] + "; close on buttons, keys, flipper", "r03/k1_tq", "walrus_k1", eye, at, fov, extras=ex("k1")))
# figure-only masks of K1 (no desk, white sky)
open(f"{OUT}/walrus_k1m.loft", "w").write(mod.module("k1m", HEAD, body=mod.BODY_D, extras=ex("k1"), mask=True))
for vn in ("front", "side"):
    eye, at, fov = VIEWS[vn]
    s = mod.scene(f"K1 figure silhouette (no desk); {vn} mask", "r03/k1_" + vn, "walrus_k1m", eye, at, fov, extras=ex("k1"))
    s = s.replace("  desk([0.0, 0.0, 0.0]@World, 0.0000, 0.0000)\n", "")
    for dead in (", Floor", ", Props"):   # a kind with no rows may not be drawn
        s = s.replace(dead, "")
    s = s.replace("find_shadow_map(Hide, Cap, size", "find_shadow_map(Hide, Cap, size")
    open(f"{OUT}/k1_{vn}_mask.loft", "w").write(s)
eye, at, fov = VIEWS["face"]
open(f"{OUT}/k1_face.loft", "w").write(mod.scene(VAR["k1"][0] + "; face close-up (eyes, nose, bristles, cap badge)", "r02/%s_face" % HEAD, "walrus_k1", eye, at, fov, extras=ex("k1")))
