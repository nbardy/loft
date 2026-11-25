import subprocess
src = open("gen.py").read().split("cases = {")[0]

exec(src)
HEAD = HEAD.replace("kind K @World", "fn el2(q: rgb, c: rgb, ir: rgb, s: f) -> f { (length((q - c) * ir) - 1.0) * s }\nkind K @World")
cases = {
 "el2": "    el2(q, [0.0,0.1,0.0], [5.0,10.0,5.0], 0.1)",
 "el2s": "    smin(el2(q, [0.0,0.1,0.0], [5.0,10.0,5.0], 0.1), el2(q, [0.0,0.2,0.0], [10.0,10.0,10.0], 0.1), 0.05)",
 "rot2": "    let h = [dot([0.9,0.1,0.3], q), dot([-0.1,0.95,0.2], q), dot([0.0,-0.3,0.95], q)]\n    el2(h, [0.0,0.1,0.0],[5.0,10.0,5.0], 0.1)",
 "rotc": "    let c = 0.96\n    let s = 0.28\n    let h = [q.x, q.y * c - q.z * s, q.y * s + q.z * c]\n    el2(h, [0.0,0.1,0.0],[5.0,10.0,5.0], 0.1)",
 "rbox2": "    let d = abs(q - [0.0,0.1,0.0]) - [0.09,0.09,0.09]\n    length(max(d, rgb(0.0))) + min(max(d.x, max(d.y, d.z)), 0.0) - 0.01",
 "rcfn": "    rc(q, [0.0,0.1,0.0],[0.05,0.2,0.1], 0.02, 0.01)",
 "abs2": "    let ha=[abs(q.x),q.y,q.z]\n    el2(ha, [0.03,0.1,0.0],[10.0,10.0,10.0], 0.1)",
 "dotrow": "    let h = [dot([0.6,0.0,0.8], q), q.y, dot([-0.8,0.0,0.6], q)]\n    el2(h, [0.0,0.1,0.0],[10.0,10.0,10.0], 0.1)",
}
for k, body in cases.items():
    open(f"{k}.loft","w").write(HEAD+body+"\n"+TAIL)
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft","check",f"{k}.loft"],capture_output=True,text=True)
    out = [l for l in (r.stdout+r.stderr).splitlines() if "Traced" in l or "error" in l]
    print(k, out[:2])
