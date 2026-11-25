import subprocess
exec(open("gen.py").read().split("cases = {")[0])
cases = {
 "elA": "    (length((q - [0.0,0.1,0.0]) / [0.2,0.1,0.2]) - 1.0) * 0.1",
 "elB": "    let v = q - [0.0,0.1,0.0]\n    (length([v.x*5.0, v.y*10.0, v.z*5.0]) - 1.0) * 0.1",
 "elC": "    let v = q - [0.0,0.1,0.0]\n    let k0 = length(v / [0.2,0.1,0.2])\n    let k1 = length(v / [0.04,0.01,0.04])\n    k0 * (k0 - 1.0) / k1",
 "sph": "    length(q - [0.0,0.1,0.0]) - 0.1",
 "noMirror": "    length([dw.x,dw.y,dw.z] - [0.0,0.1,0.0]) - 0.1",
 "elE": "    let v = q - [0.0,0.1,0.0]\n    (length([v.x*1.0, v.y*2.0, v.z*1.0]) - 0.2) * 0.1 * 5.0 * 0.5",
}
for k, body in cases.items():
    open(f"{k}.loft","w").write(HEAD+body+"\n"+TAIL)
    r = subprocess.run(["/Users/nicholasbardy/git/loft/target/release/loft","check",f"{k}.loft"],capture_output=True,text=True)
    out = [l for l in (r.stdout+r.stderr).splitlines() if "Traced" in l or "error" in l]
    print(k, out[:2])
