import subprocess, sys
HEAD = '''use stdlib::sdf::solid::{smin, box_sdf}
use stdlib::materials::bsdf::{lambert}
fn el(q: rgb, c: rgb, r: rgb) -> f { (length((q - c) / r) - 1.0) * min(r.x, min(r.y, r.z)) }
fn rbox(q: rgb, c: rgb, h: rgb, r: f) -> f {
  let d = abs(q - c) - h + rgb(r)
  length(max(d, rgb(0.0))) + min(max(d.x, max(d.y, d.z)), 0.0) - r
}
fn rc(p: rgb, a: rgb, b: rgb, ra: f, rb: f) -> f {
  let ba = b - a
  let len = max(length(ba), 0.000001)
  let axis = ba / len
  let pa = p - a
  let y = dot(pa, axis)
  let rho = length(pa - axis * y)
  let s = (ra - rb) / len
  let c = sqrt((1.0 - s) * (1.0 + s))
  let station = clamp(y - rho * s / max(c, 0.000001), 0.0, len)
  length(pa - axis * station) - (ra - s * station)
}
kind K @World () {
  trace(p) {
    let dw = p.xyz
    let q = [0.0 - dw.x, dw.y, dw.z]
'''
TAIL = '''  }
  material(p, n) = lambert([0.3,0.2,0.1])
}
camera View { eye: [0,0.3,1]@World, at: [0,0.2,0]@World, fov: 36.0deg }
build { emit K() }
'''
cases = {
 "el": "    el(q, [0.0,0.1,0.0],[0.2,0.1,0.2])",
 "el2": "    smin(el(q, [0.0,0.1,0.0],[0.2,0.1,0.2]), el(q, [0.0,0.2,0.0],[0.1,0.1,0.1]), 0.05)",
 "rot": "    let h = [dot([0.9,0.1,0.3], q), dot([-0.1,0.95,0.2], q), dot([0.0,-0.3,0.95], q)]\n    el(h, [0.0,0.1,0.0],[0.2,0.1,0.2])",
 "rc": "    rc(q, [0.0,0.1,0.0],[0.05,0.2,0.1], 0.02, 0.01)",
 "rbox": "    rbox(q, [0.0,0.1,0.0],[0.1,0.1,0.1], 0.01)",
 "abs": "    let ha=[abs(q.x),q.y,q.z]\n    el(ha, [0.03,0.1,0.0],[0.03,0.05,0.04])",
 "smax": "    0.0 - smin(0.0 - el(q, [0.0,0.1,0.0],[0.2,0.1,0.2]), q.y, 0.01)",
}
for k, body in cases.items():
    open(f"{k}.loft","w").write(HEAD+body+"\n"+TAIL)
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft","check",f"{k}.loft"],capture_output=True,text=True)
    out = [l for l in (r.stdout+r.stderr).splitlines() if "Traced" in l or "error" in l]
    print(k, out[:2])
