import subprocess
exec(open("gen.py").read().split("cases = {")[0])
HEAD = HEAD.replace("kind K @World () {", "fn el2(q: rgb, c: rgb, ir: rgb, s: f) -> f { (length((q - c) * ir) - 1.0) * s }\nkind K @World (tip: f = 0.2, roll: f = 0.1, yaw: f = 0.3) {")
cases = {
 "colrot": "    let h = [q.x, q.y * cos(tip) - q.z * sin(tip), q.y * sin(tip) + q.z * cos(tip)]\n    el2(h, [0.0,0.1,0.0],[5.0,10.0,5.0], 0.1)",
 "colrot3": "    let h1 = [q.x, q.y * cos(tip) - q.z * sin(tip), q.y * sin(tip) + q.z * cos(tip)]\n    let h = [h1.x * cos(roll) - h1.y * sin(roll), h1.x * sin(roll) + h1.y * cos(roll), h1.z]\n    el2(h, [0.0,0.1,0.0],[5.0,10.0,5.0], 0.1)",
 "yawcol": "    let h = [q.x * cos(yaw) - q.z * sin(yaw), q.y, q.x * sin(yaw) + q.z * cos(yaw)]\n    el2(h, [0.0,0.1,0.0],[5.0,10.0,5.0], 0.1)",
}
for k, body in cases.items():
    open(f"{k}.loft","w").write(HEAD+body+"\n"+TAIL)
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft","check",f"{k}.loft"],capture_output=True,text=True)
    out = [l for l in (r.stdout+r.stderr).splitlines() if "Traced" in l or "error" in l]
    print(k, out[:3])
