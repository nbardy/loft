"""Generate a sheet directory beside this script from the fixed harness fixtures."""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
START = Path.home() / "git/loft/out/meta/fur/harness/start"
SUN = "[0.55, 0.62, 0.56]"
IMP = "use self::fur::{pelt}"
# Each row selects a structure and wetness; base tiles are copied exactly.
rounds = {1: [(s, mode, wet) for s in ("ball", "otter")
              for mode, wet in (("brush", 1), ("ridges", 1), ("seams", 1))]}
shapes = {
    "brush": "smoothstep(0.28, 0.75, lock)",
    "ridges": "1.0 - smoothstep(0.025, 0.24, abs(lock - 0.52))",
    "seams": "smoothstep(0.02, 0.18, abs(lock - 0.51))",
}

rounds[2] = [(s, mode, wet) for s in ("ball", "otter")
             for mode, wet in (("taper", 1), ("nap", 0), ("wave", 1))]

rounds[3] = [(s, mode, wet) for s in ("ball", "otter")
             for mode, wet in (("grizzle", 1), ("split", 1), ("short", 0))]

rounds[4] = [(s, mode, wet) for s in ("ball", "otter")
             for mode, wet in (("shaft", 1), ("mixed", 1), ("down", 0))]

rounds[4].append(("ball", "raised", 1))

def library_body(fn, mode):
    if mode in shapes:
        return fn.replace(shapes["brush"], shapes[mode], 1)
    signature = fn.split("  let bend", 1)[0]
    if mode in ("shaft", "down", "mixed", "raised"):
        body = (HERE / "fibres.part").read_text()
        if mode == "down":
            body = body.replace("165.0", "290.0").replace("134.0", "212.0")
            body = body.replace("grain))", "grain * 1.35))").replace("grain2))", "grain2 * 1.35))")
        if mode == "mixed":
            body = body.replace("0.51, 0.45, 0.38", "0.29, 0.25, 0.22")
        return signature + body
    body = (HERE / "locks.part").read_text()
    if mode in ("grizzle", "split", "short"):
        # Keep the taper as a weak shadow. Break up its repeating loom-like footprint.
        body = body.replace("0.56 * ridge + 0.44 * fibre", "0.12 * ridge + 0.88 * fibre")
        body = body.replace("crosswise * ridge * 3.3", "crosswise * ridge * 0.38")
        body = body.replace("0.003 * bend, q.z + 0.003 * bend", "0.012 * bend + 0.27 * q.x, q.z + 0.009 * bend")
        guard = (HERE / "guard.part").read_text().replace("0.30 + 0.70 * ridge", "0.74 + 0.26 * ridge")
        a = body.index("  let c = colour")
        b = body.index("  hair(c,", a)
        body = body[:a] + guard + body[b:]
    if mode in ("split", "short"):
        body = body.replace("138.0", "189.0").replace("62.0", "84.0")
        body = body.replace("0.003 * bend", "0.006 * bend").replace("810.0", "1080.0")
    if mode == "short":
        body = body.replace("135.0", "235.0").replace("0.30 + 0.70 * ridge", "0.64 + 0.36 * ridge")
    if mode == "nap":
        body = body.replace("138.0", "226.0").replace("62.0", "130.0")
    return signature + body

def displaced(src, subject, amp, profile="wave"):
    expr = ("sin(w.y * 2040.0 + w.z * 1210.0 + w.x * 318.0 + 1.3 * sin(w.x * 190.0))"
            " * (0.66 + 0.34 * sin(w.x * 241.0 - w.z * 337.0))")
    if profile == "raised":
        expr = ("sin(w.y * 1720.0 - w.x * 290.0 + 1.25 * sin(w.x * 143.0 + w.z * 51.0))"
                " * (0.73 + 0.27 * sin(w.x * 260.0 - w.z * 151.0))")
    if subject == "ball":
        return src.replace("    smin(ball, lump, 0.04)", f"    let w = p.xyz\n    smin(ball, lump, 0.04) - {amp:.6f} * {expr}")
    return src.replace("max(whole, 0.0 - p.y)", f"max(whole - {amp:.6f} * {expr}, 0.0 - p.y)")

def scene(subject, mode, wet):
    src = (START / (subject + ".loft")).read_text()
    # Study-only mode selection stays in generated library helpers.
    name = "pelt_" + mode
    src = src.replace("use stdlib", f"use self::fur::{{{name}}}\nuse stdlib", 1)
    if subject == "ball":
        src = src.replace("lambert(Fur)", f"{name}(p.xyz, n, [-1.0, 0.0, 0.0], Fur, {wet:.1f}, {SUN})")
    else:
        a = src.index("    let e = 0.003", src.index("    c = mix(c, Black, nose)"))
        b = src.index("\n  }", a)
        # Preserve the starter's exposed nose response, including its soft boundary.
        old = src[src.index("    fur(c,", a):b].replace("tilt", "rgb(0.0)").replace("mix(glint, 1.0, nose)", "1.0")
        src = src[:a] + f"    mix_bsdf({name}(q, n, [-0.9962, -0.0872, 0.0], c, {wet:.1f}, SunDir), {old.strip()}, nose)" + src[b:]
    if mode not in shapes and subject == "ball":
        src = src.replace("p.xyz, n, [-1.0", "(p - [0.0, 0.11, 0.0]@World).xyz, n, [-1.0")
    if mode == "wave":
        src = displaced(src, subject, 0.00085 if subject == "ball" else 0.00030)
    if mode == "raised":
        src = displaced(src, subject, 0.0014, "raised")
    label = {"taper": "overlapping tapered locks", "wave": "tapered locks + submillimetre relief",
             "nap": "short narrow tapered strokes"}.get(mode, mode)
    return f"# {label}, {'wet' if wet else 'dry'}\n" + src.split("\n", 1)[1]

def mask_scene(subject, amp=0.0, profile="wave"):
    """Magenta emission gives an object mask on the fixed camera, excluding other kinds."""
    src = (START / (subject + ".loft")).read_text()
    src = src.replace("::{lambert, ggx", "::{emit_lobe, lambert, ggx", 1)
    mark = "emit_lobe([4.0, 0.0, 4.0])"
    if subject == "ball":
        src = src.replace("lambert(Fur)", mark)
    else:
        a = src.index("    let s1 = streak")
        b = src.index("\n  }", a)
        src = src[:a] + "    emit_lobe([4.0, 0.0, 4.0] * (1.0 - step(0.5, nose)))" + src[b:]
    if amp:
        src = displaced(src, subject, amp, profile)
    return "# measurement mask, eye and nose excluded\n" + src.split("\n", 1)[1]


def main(r):
    out = HERE / f"r{r:02}"
    out.mkdir(exist_ok=True)
    lib = (HERE / "fur.loft").read_text()
    common, fn = lib.split("pub fn pelt(", 1)
    if r >= 2:
        common = common.replace("0.08 + 0.32 * wet", "0.015 + 0.065 * wet").replace("0.23 * amber", "0.045 * amber")
    rows = rounds[r]
    variants = []
    for mode in dict.fromkeys(row[1] for row in rows):
        variants.append("pub fn pelt_" + mode + "(" + library_body(fn, mode))
    (out / "fur.loft").write_text(common + "\n".join(variants))
    if r == 4:
        (out / "90_mask_ball_raised.loft").write_text(mask_scene("ball", 0.0014, "raised"))
    if r == 2:
        for key, amp in (("bare", 0), ("wave", 0.00085)):
            (out / f"90_mask_ball_{key}.loft").write_text(mask_scene("ball", amp))
    for i, subject in enumerate(("otter", "ball")):
        (out / f"0{i}_{subject}.loft").write_text((START / (subject + ".loft")).read_text())
    for i, (subject, mode, wet) in enumerate(rows):
        (out / f"{i+10}_{subject}_{mode}_{wet}.loft").write_text(scene(subject, mode, wet))

if __name__ == "__main__":
    main(int(sys.argv[1]))
