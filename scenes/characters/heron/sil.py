"""Silhouette of the Heron on the CPU: side (projected along z), front (along x). usage: python3 sil.py [module] [kind args...]"""
import sys, time
sys.path.insert(0, '.')
from evalsdf import evals
PROBE = """
kind Probe @World (pose: xf@Fig>World, look: rad = 0.6rad, pitch: rad = 1.2rad, sweep: f in 0.0..1.5 = 0.6, squeeze: f in 0.5..1.0 = 0.8,
  rise: f in 0.0..0.15 = 0.13, cowl: f in 0.0..2.0 = 0.9, stoop: f in 0.0..1.5 = 0.7, curl: f in 0.0..2.0 = 1.2, head: f in 0.0..2.0 = 0.0) {
  trace(p) = probe_d(self, p)
  material(p, n) = lambert([0.5, 0.5, 0.5])
}
fn probe_d(h: Probe, p: p3@World) -> f {
  let f = coords(inv(h.pose) * p)
  min(min(cloak_d(f, h.sweep, h.squeeze, h.cowl), head_d(f, head_frame(h.pose, p, h.rise, h.stoop, h.look, h.pitch), head_yaw(h.pose, p, h.rise, h.stoop, h.look), h.rise, h.stoop, h.curl, h.head)), min(leg(f), stole_d(f, h.sweep)))
}
"""
EXTRA = PROBE + """
fn proj_side(h: Probe, x: f, y: f) -> f {
  var d = 1.0
  for k in 0..9 { d = min(d, probe_d(h, [x, y + 0.16, 0.0 - 0.12 + 0.03 * f32(k)]@World)) }
  d
}
fn proj_front(h: Probe, z: f, y: f) -> f {
  var d = 1.0
  for k in 0..11 { d = min(d, probe_d(h, [0.0 - 0.12 + 0.025 * f32(k), y + 0.16, z]@World)) }
  d
}
"""
def sil(view="side", args="pose: place([0.0, 0.16, 0.0]@World)", mod="heron.loft", nx=44, ny=64, a0=-0.11, a1=0.11, y0=-0.02, y1=0.50):
    src = open(mod).read()
    pts = [(a0 + (a1 - a0) * (i + 0.5) / nx, y1 - (y1 - y0) * (j + 0.5) / ny, 0.0) for j in range(ny) for i in range(nx)]
    call = "proj_side(h, x, y)" if view == "side" else "proj_front(h, x, y)"
    t = time.time()
    v = evals(src, "Probe", args, pts, call=call, extra=EXTRA)
    print(f"[{time.time()-t:.0f}s] {view} {args}")
    for j in range(ny):
        print("".join("#" if (v[j * nx + i] is not None and v[j * nx + i] < 0) else "." for i in range(nx)))
    # width stats
    rows = [[(v[j*nx+i] is not None and v[j*nx+i] < 0) for i in range(nx)] for j in range(ny)]
    cols = [i for r in rows for i, c in enumerate(r) if c]
    ys = [j for j, r in enumerate(rows) if any(r)]
    if cols:
        w = (max(cols) - min(cols) + 1) * (a1 - a0) / nx
        hh = (max(ys) - min(ys) + 1) * (y1 - y0) / ny
        print(f"extent width {w:.3f} height {hh:.3f} ratio h/w {hh/w:.2f}")
if __name__ == "__main__":
    sil(sys.argv[1] if len(sys.argv) > 1 else "side", args=sys.argv[2] if len(sys.argv) > 2 else "pose: place([0.0, 0.16, 0.0]@World)")
