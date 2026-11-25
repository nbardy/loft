"""CPU silhouette of the version-2 figure (through `loft check`). usage: python3 sil2.py side|front hunch look pitch legs"""
import sys, time
sys.path.insert(0, '.')
from evalsdf import evals
PROBE = """
kind Probe @World (pose: xf@Fig>World, hunch: f in 0.0..1.5 = 0.0, look: rad = 0.5rad, pitch: rad = 1.05rad, legs: f in 1.0..2.0 = 1.0) {
  trace(p) = probe_d(self, p)
  material(p, n) = lambert([0.5, 0.5, 0.5])
}
fn probe_d(h: Probe, p: p3@World) -> f {
  let f = coords(inv(h.pose) * p)
  let yq = head_yaw(h.pose, p, h.hunch, h.look)
  var d = min(min(min(cloak_d(f, h.hunch), hood_d(f, h.hunch, 1.0)), legs_d(f, h.legs)), min(min(neck_head_d(f, head_frame(h.pose, p, h.hunch, h.look, h.pitch), h.hunch), crest_d(yq)), throat_d(f, h.hunch)))
  for j in 0..12 { d = min(d, cap(f, strip_top(u32(j)), strip_tip(u32(j)), 0.0072)) }
  d
}
fn proj_side(h: Probe, x: f, y: f) -> f {
  var d = 1.0
  for k in 0..9 { d = min(d, probe_d(h, [x, y + 0.16, 0.0 - 0.12 + 0.03 * f32(k)]@World)) }
  d
}
fn proj_front(h: Probe, z: f, y: f) -> f {
  var d = 1.0
  for k in 0..13 { d = min(d, probe_d(h, [0.0 - 0.10 + 0.025 * f32(k), y + 0.16, z]@World)) }
  d
}
"""
def run(view, hunch, look, pitch, legs, nx=44, ny=68, a0=-0.14, a1=0.14, y0=-0.01, y1=0.58):
    src = open("heron.loft").read()
    args = f"pose: place([0.0, 0.16, 0.0]@World), hunch: {hunch}, look: {look}rad, pitch: {pitch}rad, legs: {legs}"
    pts = [(a0 + (a1 - a0) * (i + 0.5) / nx, y1 - (y1 - y0) * (j + 0.5) / ny, 0.0) for j in range(ny) for i in range(nx)]
    call = "proj_side(h, x, y)" if view == "side" else "proj_front(h, x, y)"
    v = evals(src, "Probe", args, pts, call=call, extra=PROBE)
    out = []
    for j in range(ny):
        out.append("".join("#" if (v[j*nx+i] is not None and v[j*nx+i] < 0) else "." for i in range(nx)))
    return out
if __name__ == "__main__":
    print("\n".join(run(sys.argv[1], *sys.argv[2:6])))
