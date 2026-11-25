"""CPU probe of a Fig-space SDF through `loft check` (checks run on the CPU): signed distance at points.
usage: from evalsdf import evals; evals(module_text, "fn name(h, x, y, z) call expr", points)"""
import re, subprocess
from pathlib import Path
H = Path(__file__).parent
LOFT = "/Users/nicholasbardy/git/loft/target/release/loft"
def evals(module_text, kind_name, emit_args, points, call="heron_d(h, [x, y + 0.16, z]@World)", extra=""):
    """points are Fig-frame (x, y, z) with y from the post top; returns list of signed distances."""
    import os
    d = H / "rounds" / ("_probe" + str(os.getpid()))
    d.mkdir(exist_ok=True)
    chk = "\n".join(
        f"check c{i}(h: {kind_name}) -> m {{ let x = {x:.6f}\n let y = {y:.6f}\n let z = {z:.6f}\n let d = {call}\n return if d < 0.0 {{ held(0.0 - d) }} else {{ missed(d) }} }}"
        for i, (x, y, z) in enumerate(points))
    names = ", ".join(f"c{i}" for i in range(len(points)))
    src = module_text + f"""
{extra}
{chk}
camera View {{ eye: [0.0, 0.3, 1.2]@World, at: [0.0, 0.3, 0.0]@World, fov: 40deg }}
build {{ emit {kind_name}({emit_args}) }}
schedule Main {{
  use_camera(View)
  cull_indirect({kind_name})
  render_bundle(Vis64) {{ draw_indirect({kind_name}) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.4, 0.5, 0.7])
  tonemap_aces(ColorHdr, sky: sky_color)
  check({names})
}}
"""
    (d / "e.loft").write_text(src)
    r = subprocess.run([LOFT, "check", str(d / "e.loft")], capture_output=True, text=True)
    out = r.stdout + r.stderr
    vals = {}
    for m in re.finditer(r"\.c(\d+) at t=0: (Held|Missed)\((?:margin|by) ([-\d.e+]+)\)", out):
        v = float(m.group(3))
        vals[int(m.group(1))] = -v if m.group(2) == "Held" else v
    if len(vals) != len(points):
        print(out[:1500])
    return [vals.get(i) for i in range(len(points))]
