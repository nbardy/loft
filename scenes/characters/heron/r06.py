import sys; sys.path.insert(0, __file__.rsplit("/", 1)[0])
from gen2 import *
T2 = dict(rise="0.15", curl="1.3", stoop="0.3", pitch="1.35rad", sweep="0.2", squeeze="0.7", cowl="0.9", head="0.0", tex="1.0")
P = {"side": "r05/w00_lit_side", "front": "r05/w01_lit_front", "q3": "r05/w02_lit_q3"}
S = {}
S["x00_shadow_1024"] = lit("perf: shadow map 1024 (control)", P["side"], "side", T2, shadow=1024)
S["x01_shadow_512"] = lit("perf: shadow map 512", P["side"], "side", T2, shadow=512)
S["x02_shadow_256"] = lit("perf: shadow map 256", P["side"], "side", T2, shadow=256)
S["x03_no_shadow"] = lit("perf: no shadow map", P["side"], "side", T2, shadow=None)
S["x04_cloak_casts_512"] = lit("perf: only the cloak casts, 512", P["side"], "side", T2, shadow=512, casters="HeronCloak")
S["x05_lite_figure"] = lit("perf: figure without stole, bell and weights, 512", P["side"], "side", T2, shadow=512, module="heron_lite")
def lite_sched(t):
    out = []
    for l in t.splitlines(True):
        if l.startswith("  cull_indirect(") or l.startswith("  render_bundle(") or l.startswith("  find_shadow_map("):
            l = l.replace("HeronCloak, HeronHead, HeronLeg, HeronStole, HeronBell, HeronWeight", "HeronCloak, HeronHead, HeronLeg").replace("HeronCloak, HeronHead, HeronStole, HeronWeight", "HeronCloak, HeronHead")
        out.append(l)
    return "".join(out)
S["x05_lite_figure"] = lite_sched(S["x05_lite_figure"])
S["x06_T2_side"] = lit("T2 upright: sweep 0.2, stoop 0.3, beak 77 deg, neck rise 0.15, eye smaller, cowl flatter", P["side"], "side", T2, shadow=512)
S["x07_T2_front"] = lit("T2 front", P["front"], "front", T2, shadow=512)
S["x08_T2_q3"] = lit("T2 three quarter", P["q3"], "q3", T2, shadow=512)
S["x09_T2_head"] = lit("T2 close up of the head", P["q3"], "q3", T2, shadow=512,
    cam="camera View { eye: [0.42, 0.70, 0.50]@World, at: [0.035, 0.60, 0.02]@World, fov: 28.0deg }")
S["x10_T2_mask_side"] = lit("MASK T2 side", P["side"], "side", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
S["x11_T2_mask_front"] = lit("MASK T2 front", P["front"], "front", T2, mask=True, dist=0.70, target_y=0.30, shadow=512)
rnd = sys.argv[1] if len(sys.argv) > 1 else "_draft"
write_round(rnd, S)
import glob
d = HERE / "rounds" / rnd if rnd != "_draft" else Path(sorted(glob.glob(str(HERE / "rounds" / "_draft*")))[-1])
m = (HERE / "heron.loft").read_text()
i = m.index("pub build fn heron(")
body = m[i:m.index("\n}\n", i) + 3]
lite = body.replace("  emit HeronStole(pose: pose, sweep: sweep, tex: tex, view: view, mask: mask)\n  emit HeronBell(pose: pose, tex: tex, view: view, mask: mask)\n", "")
lite = lite[:lite.index("  build for i in 0..10")] + "}\n"
(d / "heron_lite.loft").write_text(m.replace(body, lite))
