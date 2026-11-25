import subprocess, sys, re
from pathlib import Path
H = Path(__file__).parent
mod = (H / "heron.loft").read_text()
def probe(name, expr, args="spread: 0.95"):
    d = H / "rounds" / "_probe"
    d.mkdir(exist_ok=True)
    (d / "pm.loft").write_text(mod.replace("trace(p) = heron_d(self, p)", f"trace(p) = {expr}"))
    (d / "p.loft").write_text(f"""use self::pm::{{Heron}}
use stdlib::integrators::direct::{{sun_sky}}
use self::pm::{{haze}}
camera View {{ eye: [0.0, 0.3, 1.2]@World, at: [0.0, 0.3, 0.0]@World, fov: 40deg }}
build {{ emit Heron({args}) }}
schedule Main {{
  use_camera(View)
  cull_indirect(Heron)
  render_bundle(Vis64) {{ draw_indirect(Heron) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.4,0.5,0.7])
  tonemap_aces(ColorHdr, sky: haze)
}}
""")
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft", "check", str(d / "p.loft")], capture_output=True, text=True)
    out = r.stdout + r.stderr
    m = re.search(r"derived L ([\d.]+)", out)
    e = re.search(r"error\[(\w+)\]", out)
    print(f"{name:12s} L={m.group(1) if m else '-':>10s} {e.group(0) if e else ''}")
if __name__ == "__main__":
    for n, e in [("column", "column(to_local(p, self.at, self.yaw), self)"),
                 ("leg", "leg(to_local(p, self.at, self.yaw))"),
                 ("head", "head(to_local(p, self.at, self.yaw), self)"),
                 ("neck", "rc(to_local(p, self.at, self.yaw), neck_at(self, 0.0), neck_at(self, 0.3), 0.016, 0.014)"),
                 ("el", "el(to_local(p, self.at, self.yaw), [0.0,0.2,0.0], [0.05,0.08,0.04])"),
                 ("rc", "rc(to_local(p, self.at, self.yaw), [0.0,0.2,0.0], [0.02,0.1,0.0], 0.01, 0.005)"),
                 ]:
        probe(n, e)
