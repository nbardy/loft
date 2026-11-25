"""Generate a comparison round. Run from this directory with uv run generate.py rNN."""
from pathlib import Path
import sys
import subprocess

ROOT = Path(__file__).resolve().parent
round_id = sys.argv[1]
out = ROOT / round_id
out.mkdir(exist_ok=True)
lib = (ROOT / "study/initial.loft").read_text()
(out / "fur.loft").write_text(lib)
starter = {kind: (ROOT / "start" / f"{kind}.loft").read_text() for kind in ("otter", "ball")}
def save(name, source):
    (out / f"{name}.loft").write_text(source)

save("a_otter", starter["otter"])
save("b_ball", starter["ball"])
def render(kind, name, wet, height, pitch, structure="points", coat="fur_coat"):
    s = starter[kind].split("\n", 1)[1]
    s = f"# {name.replace('_', ' ')} {height:g} mm, {pitch:g} rad/m\nuse self::fur::{{fur_field, fur_coat}}\n" + s
    q = "d" if kind == "ball" else "q"
    field = f"fur_field(BASE, {q}, {wet:.1f}, {height/1000:.6f}, {pitch:.1f})"
    if structure != "points":
        field = field.replace("fur_field(", f"{structure}(")
        s = s.replace("{fur_field,", "{"+structure+",")
    if kind == "ball":
        base = "smin(ball, lump, 0.04)"
        s = s.replace(base, field.replace("BASE", base))
        s = s.replace("lambert(Fur)", f"fur_coat((p - [0.0, 0.11, 0.0]@World).xyz, Fur, {wet:.1f})")
    else:
        # Preserve the nostril and tip by clipping displacement before the nose.
        s = s.replace("max(whole, 0.0 - p.y)", "max(max("+field.replace("BASE","whole")+", min(whole, q.x - 0.14)), 0.0 - p.y)")
        if round_id >= "r03":
            # The existing eye is a separate bead sunk into the bare shape.
            s = s.replace("min(whole, q.x - 0.14)", "min(whole, max(q.x - 0.14, 0.014 - length(qa - [0.0838, 0.0011, 0.0469])))")
        start = s.index("    let e = 0.003")
        end = s.index("\n  }",start)
        s = s[:start]+f"    mix_bsdf(fur_coat(q, c, {wet:.1f}), ggx(Black, 0.26, 0.0), nose)"+s[end:]
    s = s.replace("fur_coat", coat)
    save(f"{'c' if kind == 'ball' else 'd'}_{kind}_{name}",s)

ribs = """
pub fn ribs(d: f, q: rgb, wet: f, height: f, pitch: f) -> f {
  let phase = pitch * (0.20 * q.x + q.y + 0.57 * q.z)
  d - height * (0.5 + 0.5 * sin(phase + 1.6 * sin(49.0 * q.x - 62.0 * q.z)))
}
"""
def experiment_library():
    shell = (ROOT / "study/shell.loft").read_text()
    pigment = (ROOT / "study/pigment.loft").read_text().replace("fur_coat", "tipped_coat")
    guard = (ROOT / "study/guard.loft").read_text().replace("fur_coat", "guard_coat")
    return lib + shell + pigment + guard

if round_id == "r01":
    (out / "fur.loft").write_text(lib+ribs)
    variants = [("ribbon",1,3,640,"ribs"),("locks",1,3,640,"points"),("spikes",0,4,1050,"points")]
elif round_id == "r02":
    (out / "fur.loft").write_text(experiment_library())
    variants = [("ridge",1,3,640,"points"),("blade",1,4,620,"blades"),("tufts",0,5,480,"tufts")]
elif round_id == "r03":
    (out / "fur.loft").write_text(experiment_library())
    variants = [("wet_tuft",1,3.5,400,"tufts","guard_coat"),
                ("dry_needle",0,5,480,"tufts","guard_coat"),
                ("guard_3mm",0,3,630,"guards","guard_coat"),
                ("guard_6mm",0,6,630,"guards","guard_coat"),
                ("guard_9mm",0,9,630,"guards","guard_coat")]
elif round_id == "r04":
    if not (ROOT / "r03/d_otter_wet_tuft.loft").exists():
        subprocess.run([sys.executable, __file__, "r03"], check=True)
    sys.path.insert(0, str(ROOT / "study"))
    from finalize import write_round
    write_round(out, ROOT / "r03", ("dry_needle", "wet_tuft"), "tufts", "groom.loft", (0.005, 0.0055, 480, 390))
    module = out / "fur.loft"
    module.write_text(module.read_text() + (ROOT / "study/filament.loft").read_text())
    for kind, prefix in (("ball","c"),("otter","d")):
        for look in ("wet","dry"):
            scene = (out / f"{prefix}_{kind}_{look}.loft").read_text()
            scene = scene.replace("fur_coat","filament").replace("a combed coat","broken silver fibres")
            save(f"{prefix}_{kind}_{look}_lines", scene)
    variants = []
else:
    raise ValueError(f"unknown round {round_id}")
for kind in ("ball","otter"):
    for variant in variants:
        render(kind,*variant)
