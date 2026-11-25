"""Stage 3 and 5 additions to the module: coat, collar, sleeves, buttons, keys, whistle, crate, ledger, stamp, lantern, pier."""
import math
from mod import E, RB, v, f, ARMS

def sack_fn(body):
    ell, k = body["ell"], body["k"]
    def el(q, c, r): return (math.sqrt(sum(((q[i] - c[i]) / r[i]) ** 2 for i in range(3))) - 1) * min(r)
    def smin(a, b, kk):
        h = max(kk - abs(a - b), 0) / kk
        return min(a, b) - h * h * kk * .25
    def sd(q, grow=0.0):
        d = None
        for c, r in ell:
            e = el(q, c, tuple(x + grow for x in r))
            d = e if d is None else smin(d, e, k)
        return d
    return sd

def surface(sd, x, y, grow=0.0):
    z = .6
    for _ in range(100):
        d = sd((x, y, z), grow)
        if d < 1e-6: break
        z -= d
    return z

def normal(sd, p, grow):
    e = 1e-3
    g = [(sd((p[0] + e*(i==0), p[1] + e*(i==1), p[2] + e*(i==2)), grow) - sd((p[0] - e*(i==0), p[1] - e*(i==1), p[2] - e*(i==2)), grow)) for i in range(3)]
    n = math.sqrt(sum(x*x for x in g))
    return [x / n for x in g]

def rod(a, b, r, mat):
    # static local-frame rod
    return f"  emit Rod(a: wld(at, yaw, {v(a)}), b: wld(at, yaw, {v(b)}), r: {f(r)}, mat: {mat:.1f})"

def extras_for(coat=True, props=True, hardware=True, pier=True, open_x=.070, collar=(.118, .068, .098), sleeves=True, hem=.105):
    def extras(body, hs, hd):
        sd = sack_fn(body)
        g = .011
        kinds, emits, sched, desk = [], [], [], []
        if coat:
            gb = "\n".join(f"    let c{i} = {E('q', c, tuple(x + g for x in r))}" for i, (c, r) in enumerate(body["ell"]))
            gs = "c0"
            for i in range(1, len(body["ell"])):
                gs = f"smin({gs}, c{i}, {f(body['k'])})"
            finish = "    smin(smin(smin(shell, collar, 0.012), slr, 0.014), sll, 0.014)" if sleeves else "    smin(shell, collar, 0.012)"
            kinds.append(f'''# Greatcoat: an oilskin shell {g*1000:.0f} mm proud of the hide, too small to close over the belly, collar turned up
# behind the head, sleeves over the flipper roots. Dark green-black, matte, a few big folds, wet at the hem.
pub kind Coat @World (at: p3@World, yaw: f, tip: f, roll: f, stamp: f, whistle: f) {{
  trace(p) {{
    let q = loc(p, at, yaw)
    let pw = [q.x, q.y, q.z]@World
    let h = hf(q, tip, roll)
{ARMS}
{gb}
    # a few big folds: two long sines in the shell, amplitude 4 mm so the bound stays near 1
    let outer = {gs} + 0.004 * sin(q.x * 21.0 + q.y * 8.0) + 0.003 * sin(q.y * 17.0 - q.z * 11.0 + 1.3)
    let hem = {hem:.4f} + 0.005 * sin(q.x * 34.0) + 0.004 * sin(q.z * 27.0 + 1.0)
    let cut = {E("h", (0, 0.0, 0.03), (.092, .100, .11), hs)}
    let opening = {E("q", (0, .14, .19), (open_x, .20, .14))}
    let vent = round_box(q - [0.0, 0.09, 0.0 - 0.20], [0.010, 0.085, 0.15], 0.004)
    let shell = smax(smax(smax(smax(outer, hem - q.y, 0.012), 0.0 - opening, 0.012), 0.0 - cut, 0.012), 0.0 - vent, 0.006)
    let col_o = {E("q", (0, .30 + (collar[1] - .068) * 0.8, -.02), collar)}
    let col_i = {E("q", (0, .318, .0), (.094, .076, .084))}
    let collar = smax(smax(col_o, 0.0 - col_i, 0.006), q.z - 0.035, 0.012)
    let wr = [re.x + (ra.x - re.x) * 0.6, re.y + (ra.y - re.y) * 0.6, re.z + (ra.z - re.z) * 0.6]
    let wl = [le.x + (la.x - le.x) * 0.6, le.y + (la.y - le.y) * 0.6, le.z + (la.z - le.z) * 0.6]
    let ndr = normalize([wr.x - re.x, wr.y - re.y, wr.z - re.z])
    let ndl = normalize([wl.x - le.x, wl.y - le.y, wl.z - le.z])
    let slr = smax(smin(capsule(pw, [0.17, 0.15, 0.04]@World, [re.x, re.y, re.z]@World, 0.064), capsule(pw, [re.x, re.y, re.z]@World, [wr.x, wr.y, wr.z]@World, 0.050), 0.03), dot([q.x - wr.x, q.y - wr.y, q.z - wr.z], ndr), 0.004)
    let sll = smax(smin(capsule(pw, [0.0 - 0.17, 0.15, 0.04]@World, [le.x, le.y, le.z]@World, 0.064), capsule(pw, [le.x, le.y, le.z]@World, [wl.x, wl.y, wl.z]@World, 0.050), 0.03), dot([q.x - wl.x, q.y - wl.y, q.z - wl.z], ndl), 0.004)
{finish}
  }}
  material(p, n) {{
    let q = loc(p, at, yaw)
    let g = vnoise([p.x * 90.0, p.y * 90.0, p.z * 90.0])
    # cracks along the folds: thin dark lines where a low-frequency noise crosses 0.5
    let fold = vnoise([q.x * 5.0, q.y * 26.0, q.z * 5.0])
    let crack = 0.5 * (1.0 - smoothstep(0.0, 0.02, abs(fold - 0.5)))
    let low = 1.0 - smoothstep(0.075, 0.125, q.y)
    let base = [0.022, 0.038, 0.034] * (0.75 + 0.5 * g) * (1.0 - 0.5 * crack)
    let seam = (1.0 - smoothstep(0.0, 0.004, abs(q.x))) * select(0.0, 1.0, q.z < 0.0)
    let belt = (1.0 - smoothstep(0.0, 0.006, abs(q.y - 0.165))) * select(0.0, 1.0, q.z < 0.04)
    let alb = mix(mix(base, [0.012, 0.022, 0.022], low), [0.006, 0.010, 0.010], max(seam, belt))
    let rough = mix(0.82, 0.32, low)
    let wet = low
    let mid = 12.0
    # FINAL
    ggx(alb, rough, 0.0) + coat(0.4 * wet, 0.4) + sheen(alb * 0.5, 0.45)
  }}
''' + "}\n")
            sched.append("Coat")
            emits.append("  emit Coat(at: at, yaw: yaw, tip: tip, roll: roll, stamp: stamp, whistle: whistle)")
        if hardware:
            # buttons: double row along the opening edge, two missing
            for side in (1, -1):
                for k, y in enumerate((.075, .115, .155, .195, .235)):
                    if (side, k) in ((1, 3), (-1, 1)):
                        continue  # two buttons missing
                    ex = open_x * math.sqrt(max(1 - ((y - .14) / .20) ** 2, 0.01)) + .017
                    x = side * ex
                    z = surface(sd, x, y, g)
                    n = normal(sd, (x, y, z), g)
                    a = [x - n[0] * .002, y - n[1] * .002, z - n[2] * .002]
                    b = [x + n[0] * .0035, y + n[1] * .0035, z + n[2] * .0035]
                    emits.append(rod(a, b, .0062, 1.0))
            # key chain across the belly, ring, keys
            pts = []
            for i in range(9):
                t_ = i / 8
                x = -.095 + .19 * t_
                y = .215 - .075 * t_ - .045 * math.sin(math.pi * t_)
                z = surface(sd, x, y) + .004
                pts.append([x, y, z])
            for a, b in zip(pts, pts[1:]):
                emits.append(rod(a, b, .0017, 4.0))
            cx, cy, cz = pts[6]
            ring = [[cx + .012 * math.cos(t), cy - .018 + .012 * math.sin(t), cz + .003] for t in [2 * math.pi * i / 10 for i in range(11)]]
            for a, b in zip(ring, ring[1:]):
                emits.append(rod(a, b, .0015, 4.0))
            for kx, kl, m in ((-.010, .034, 4.0), (.000, .040, 4.0), (.011, .030, 1.0)):
                top = [cx + kx, cy - .028, cz + .004]
                bot = [cx + kx, cy - .028 - kl, cz + .005]
                emits.append(rod(top, bot, .0022, m))
                emits.append(rod([bot[0] - .004, bot[1], bot[2]], [bot[0] + .004, bot[1] + .004, bot[2]], .0035, m))
            # bosun's whistle on the left flipper, cord to the collar
            emits.append("  let wl = [0.0 - 0.17 + 0.07 * whistle, 0.05 + 0.14 * whistle, 0.28 - 0.07 * whistle]")
            emits.append("  emit Rod(a: wld(at, yaw, wl + [0.0, 0.026, 0.008]), b: wld(at, yaw, wl + [0.0, 0.026, 0.034]), r: 0.0052, mat: 1.0)")
            emits.append("  emit Rod(a: wld(at, yaw, wl + [0.0, 0.026, 0.034]), b: wld(at, yaw, wl + [0.0, 0.026, 0.040]), r: 0.0034, mat: 1.0)")
            emits.append("  emit Rod(a: wld(at, yaw, wl + [0.0, 0.026, 0.008]), b: wld(at, yaw, [0.0 - 0.05, 0.27, 0.06]), r: 0.0008, mat: 5.0)")
            # lantern beside the crate: brass foot, glass, cap, bail
            lx, lz = -.235, .43
            desk.append(rod([lx, .004, lz], [lx, .014, lz], .019, 1.0))
            desk.append(rod([lx, .030, lz], [lx, .062, lz], .016, 6.0))
            desk.append(rod([lx, .080, lz], [lx, .088, lz], .017, 1.0))
            desk.append(rod([lx, .097, lz], [lx, .100, lz], .008, 1.0))
            desk.append(rod([lx - .016, .030, lz], [lx - .016, .080, lz], .0014, 1.0))
            desk.append(rod([lx + .016, .030, lz], [lx + .016, .080, lz], .0014, 1.0))
        if props:
            kinds.append('''# Crate, open ledger, ink pad and the stamp, all in the figure's local frame.
pub kind Props @World (at: p3@World, yaw: f, stamp: f) {
  trace(p) {
    let q = loc(p, at, yaw)
    let crate = round_box(q - [0.03, 0.03, 0.44], [0.15, 0.03, 0.10], 0.006)
    let cov = round_box(q - [0.03, 0.0625, 0.44], [0.128, 0.0045, 0.088], 0.002)
    let pages = round_box(q - [0.03, 0.0695, 0.44], [0.118, 0.0035, 0.079], 0.001)
    let pad = round_box(q - [-0.085, 0.0765, 0.49], [0.030, 0.006, 0.022], 0.003)
    let sb = round_box(q - [0.15, 0.0815, 0.36], [0.028, 0.006, 0.022], 0.002)
    let sh = round_box(q - [0.15, 0.1035, 0.36], [0.018, 0.022, 0.018], 0.005)
    min(min(min(crate, cov), min(pages, pad)), min(sb, sh))
  }
  material(p, n) {
    let q = loc(p, at, yaw)
    let g = vnoise([p.x * 70.0, p.y * 20.0, p.z * 70.0])
    let crate = round_box(q - [0.03, 0.03, 0.44], [0.15, 0.03, 0.10], 0.006)
    let cov = round_box(q - [0.03, 0.0625, 0.44], [0.128, 0.0045, 0.088], 0.002)
    let pad = round_box(q - [-0.085, 0.0765, 0.49], [0.030, 0.006, 0.022], 0.003)
    let sb = round_box(q - [0.15, 0.0815, 0.36], [0.028, 0.006, 0.022], 0.002)
    let wood = [0.085, 0.058, 0.036] * (0.7 + 0.6 * g) * (0.75 + 0.25 * sin(q.x * 150.0 + 3.0 * g))
    let leather = [0.030, 0.020, 0.014]
    let paper = [0.36, 0.32, 0.24] * (0.9 + 0.2 * g) * (0.8 + 0.2 * smoothstep(0.0, 0.01, abs(q.x - 0.03)))
    let inkpad = [0.012, 0.012, 0.030]
    let rubber = [0.020, 0.018, 0.018]
    var c = paper
    c = select(c, leather, abs(cov) < 0.0015 && n.y < 0.5)
    c = select(c, wood, crate < 0.0015)
    c = select(c, inkpad, pad < 0.0015)
    c = select(c, wood * 0.8, q.y > 0.087 && abs(q.x - 0.15) < 0.019 && abs(q.z - 0.36) < 0.019)
    c = select(c, rubber, sb < 0.0015)
    let alb = c
    let rough = select(0.9, 0.55, abs(cov) < 0.0015)
    let mid = select(select(13.0, 14.0, c.x > 0.3), 11.0, abs(cov) < 0.0015 && n.y < 0.5)
    # FINAL
    ggx(alb, rough, 0.0) + sheen(alb * 0.3, 0.6)
  }
}
''')
            sched.append("Props")
            desk.append("  emit Props(at: at, yaw: yaw, stamp: stamp)")
        ge = []
        if pier:
            kinds.append('''# The pier: iced planks across the width, black water beyond, small floes.
pub kind Pier @World () {
  trace(p) = box_sdf(p - [0.0, -0.05, 0.25]@World, [0.95, 0.05, 0.90])
  material(p, n) {
    let pl = floor((p.z + 0.65) / 0.075)
    let fz = fract((p.z + 0.65) / 0.075)
    let hp = fract(sin(pl * 12.9898) * 43758.5453)
    let g = vnoise([p.x * 14.0, pl * 3.0, p.z * 14.0])
    let seam = smoothstep(0.0, 0.06, fz) * (1.0 - smoothstep(0.94, 1.0, fz))
    let wood = [0.060, 0.052, 0.046] * (0.7 + 0.6 * hp) * (0.6 + 0.8 * g)
    let ice = smoothstep(0.55, 0.75, vnoise([p.x * 4.0 + 3.0, pl * 5.0, p.z * 30.0]) + 0.20 * (hp - 0.5) + 0.25 * (1.0 - seam))
    let alb = mix(wood, [0.42, 0.50, 0.58], ice * seam) * (0.35 + 0.65 * seam)
    let rough = mix(0.85, 0.55, ice * seam)
    let mid = select(16.0, 17.0, ice * seam > 0.5)
    # FINAL
    ggx(alb, rough, 0.0) + sheen(alb * 0.3, 0.6)
  }
}

pub kind Water @World () {
  visible(ro, rd) = ray_ground(ro, rd, 40m)
  trace(p) = box_sdf(p - [0, -0.62, 0]@World, [40, 0.5, 40])
  material(p, n) {
    let w = vnoise([p.x * 7.0, 0.0, p.z * 7.0]) + 0.5 * vnoise([p.x * 19.0, 3.0, p.z * 17.0])
    let alb = [0.012, 0.022, 0.030] * (0.7 + 0.6 * w)
    let rough = 0.6
    let mid = 18.0
    # FINAL
    ggx(alb, rough, 0.0)
  }
}

pub kind Floe @World (c: p3@World, half: rgb) {
  trace(p) = round_box(p - c, half, 0.012)
  material(p, n) {
    let alb = [0.50, 0.58, 0.64]
    let rough = 0.65
    let mid = 17.0
    # FINAL
    ggx(alb, rough, 0.0)
  }
}
''')
            sched += ["Pier", "Water", "Floe"]
            ge.append("  emit Pier()\n  emit Water()")
            for i, (x, z, rr) in enumerate([(-1.3, .6, .17), (1.25, .2, .2), (-1.0, -.3, .13), (1.5, 1.2, .26), (.2, 1.7, .22), (-.4, 2.1, .3)]):
                ge.append(f"  emit Floe(c: [{x}, -0.11, {z}]@World, half: [{rr:.3f}, 0.025, {rr*.8:.3f}])")
        return dict(kinds="\n".join(kinds), emits="\n".join(emits), desk="\n".join(desk), sched=sched, ground_emit="\n".join(ge))
    return extras
