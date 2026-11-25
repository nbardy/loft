import subprocess
exec(open("gen.py").read().split("cases = {")[0])
HEAD = HEAD.replace("kind K @World", "fn el2(q: rgb, c: rgb, ir: rgb, s: f) -> f { (length((q - c) * ir) - 1.0) * s }\nkind K @World")
HEAD = HEAD.replace("use stdlib::sdf::solid::{smin, box_sdf}", "use stdlib::sdf::solid::{smin, box_sdf, round_cone, capsule, round_box}")
cases = {
 "rcone": "    let pw = [q.x, q.y, q.z]@World\n    round_cone(pw, [0.0,0.1,0.0]@World, [0.05,0.2,0.1]@World, 0.02m, 0.01m)",
 "capsule": "    let pw = [q.x, q.y, q.z]@World\n    capsule(pw, [0.0,0.1,0.0]@World, [0.05,0.2,0.1]@World, 0.02)",
 "rbox3": "    round_box(q - [0.0,0.1,0.0], [0.1,0.1,0.1], 0.01)",
 "rc_tight": "    let a = [0.0,0.1,0.0]\n    let ba = [0.05,0.1,0.1]\n    let pa = q - a\n    let t = clamp(dot(pa, ba) * 38.0, 0.0, 1.0)\n    length(pa - ba * t) - mix(0.02, 0.01, t)",
}
for k, body in cases.items():
    open(f"{k}.loft","w").write(HEAD+body+"\n"+TAIL)
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft","check",f"{k}.loft"],capture_output=True,text=True)
    out = [l for l in (r.stdout+r.stderr).splitlines() if "Traced" in l or "error" in l]
    print(k, out[:3])
