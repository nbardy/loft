"""The islander's spiral-shell plan in plain numbers: a line-for-line port of
examples/bosses/titan/back/spiral_shell.ts (`planOf`, `shellMap.outside`, `shellTwin`) and
examples/bosses/titan/back/spiral.ts (`summitOf`, `lightPlan`, `shoulderOf`, the groves, the
light's plinth, ring and crust). The TS computes these at build time from `n.spiral`; so does this.

`python3 scenes/reefback_lineup/islander_plan.py` prints the constants baked into
scenes/reefback_lineup/islander.loft (between the GENERATED markers). preview_islander.py imports
`plan()` so the CPU mirror and the .loft read one set of numbers.

Crab coordinates: x forward, y up, z the crab's right; the body origin (here) rides `ride` above
the still water. Every number below is the TS default for the islander variant
(reefback_titan.ts `islander`: claws fiddler, face dandy, back spiral, legs hermit, carapace.rise 2.2).
"""
import math

TAU = 2.0 * math.pi

# ---- n.spiral (titan/numbers.ts) ----
SP = dict(whorls=3.0, growth=3.0, hand=-1,  # sinistral
          radial=2.7, axial=4.6, spire=0.7, tilt=0.08, rake=3.22, mouthAt=0.75,
          seat=dict(inn=2.9, up=2.1, side=0.3, lip=0.8),
          band=dict(count=6, cream=0.3, at=0.0, proud=0.0),
          coil=dict(cream=0.45, boss=0.45),
          lip=dict(flare=0.12, thick=0.15, throat=0.22),
          light=dict(collar=1.1, height=1.6, girth=(0.55, 0.42), size=0.4, lean=0.12),
          groves=((0.1, 4, 1.2), (0.19, 3, 0.9)))
CARAPACE = dict(frm=-1.6, to=5.0, width=4.1, height=1.25, rise=2.2)
RIDE = 1.35
FLARE_OVER = 0.07  # spiral_shell.ts lipOf().flareOver


def add(a, b): return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
def mul(a, k): return [a[0] * k, a[1] * k, a[2] * k]
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def unit(a): return mul(a, 1.0 / math.sqrt(dot(a, a)))
def smoothstep(e0, e1, x):
    u = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return u * u * (3 - 2 * u)


def ts_hash(k):
    """spiral.ts `hash`: fract(sin(k * 127.1 + 311.7) * 43758.5453)."""
    x = math.sin(k * 127.1 + 311.7) * 43758.5453
    return x - math.floor(x)


def plan_of():
    S = SP
    W, r, a = S['growth'], S['radial'], S['axial']
    c, t = r, a + S['spire'] * r
    axis = [-math.sin(S['rake']) * math.cos(S['tilt']), math.sin(S['tilt']), math.cos(S['rake']) * math.cos(S['tilt'])]
    fore = unit(add([1, 0, 0], mul(axis, -axis[0])))
    turn = S['hand']
    rise = mul(cross(axis, fore), turn)
    rise_rh = cross(axis, fore)  # right-handed second axis (the .loft's coil frame)

    def out_at(back):
        psi = S['mouthAt'] + TAU * back
        return add(mul(fore, math.cos(psi)), mul(rise, math.sin(psi)))
    seat = [CARAPACE['frm'] + S['seat']['inn'], S['seat']['up'], S['seat']['side']]
    tip = add(add(seat, mul(out_at(0), -(2 * r - S['seat']['lip']))), mul(axis, t))
    q, tq = a / r, t / r

    def inside(phi):
        x = (1 + math.cos(phi)) / W
        h = (-tq + q * math.sin(phi)) / W
        return (x - 1) ** 2 + ((h + tq) / q) ** 2 - 1
    lo, hi = 0.0, math.pi / 2
    assert inside(lo) < 0 and inside(hi) > 0
    for _ in range(60):
        mid = (lo + hi) / 2
        if inside(mid) < 0:
            lo = mid
        else:
            hi = mid
    suture_x = (1 + math.cos(lo)) / W
    return dict(W=W, whorls=S['whorls'], r=r, a=a, c=c, t=t, axis=axis, fore=fore, rise=rise, rise_rh=rise_rh,
                turn=turn, tip=tip, seat=seat, out_at=out_at, suture_x=suture_x,
                shows=(lo, math.acos(suture_x - 1)), lnW=math.log(W))


P = plan_of()


def flared(back):
    return 1 + (1 - smoothstep(0, FLARE_OVER, back)) * SP['lip']['flare']


def coil(back, phi, k):
    s = math.exp(-back * P['lnW'])
    o = P['out_at'](back)
    return add(P['tip'], mul(add(mul(o, P['c'] + k * P['r'] * math.cos(phi)), mul(P['axis'], -P['t'] + k * P['a'] * math.sin(phi))), s))


def outside(back, phi):
    return coil(back, phi, flared(back))


def normal(back, phi):
    e = 1e-3
    db = add(outside(back - e, phi), mul(outside(back + e, phi), -1))
    dp = add(outside(back, phi + e), mul(outside(back, phi - e), -1))
    return mul(unit(cross(dp, db)), P['turn'])


def where_inside(qp):
    d = add(qp, mul(P['tip'], -1))
    h, x, y = dot(d, P['axis']), dot(d, P['fore']), dot(d, P['rise'])
    rho = math.hypot(x, y)
    turn = (math.atan2(y, x) - SP['mouthAt']) / TAU
    first = turn - math.floor(turn)
    back = first
    while back <= P['whorls']:
        s = P['W'] ** -back
        if ((rho / s - P['c']) / P['r']) ** 2 + ((h / s + P['t']) / P['a']) ** 2 < 1:
            return True
        back += 1
    return False


def summit():
    best, y = (0.0, 0.0), -1e9
    for i in range(41):
        for j in range(90):
            back, phi = 0.05 + 0.95 * i / 40, -math.pi + TAU * j / 90
            h = outside(back, phi)[1]
            if h > y:
                y, best = h, (back, phi)
    return best


def light_plan():
    L = SP['light']
    tb, tp = summit()
    at, out = outside(tb, tp), normal(tb, tp)
    level = math.hypot(out[0], out[2])
    away = [-1, 0, 0] if level < 1e-3 else [out[0] / level, 0, out[2] / level]
    lean = [away[0] * L['lean'], 1, away[2] * L['lean']]
    d = unit(lean)
    foot = add(at, mul(out, -0.25))
    return dict(top=(tb, tp), at=at, out=out, foot=foot, dir=d, tower_foot=foot)


def shoulder_of(back):
    lo, suture = P['shows']
    frm, to = (-math.pi + 0.6, math.pi - 0.6) if back < 1 else (lo + 0.2, suture - 0.2)
    best, up = frm, -1e9
    for k in range(121):
        phi = frm + (to - frm) * k / 120
        y = normal(back, phi)[1]
        if y > up:
            up, best = y, phi
    return best


def tree(foot, h, salt):
    """spiral.ts `tree`: trunk cone and three crown blobs (round cones of equal radii)."""
    lean = (0.2 * (ts_hash(salt) - 0.5), 0.2 * (ts_hash(salt + 1) - 0.5))
    top = [foot[0] + lean[0] * h, foot[1] + h, foot[2] + lean[1] * h]
    blobs = [((0, 0.3, 0), 0.42 * h), ((0.3, 0.05, 0.22), 0.3 * h), ((-0.28, 0.1, -0.25), 0.32 * h)]
    return dict(trunk=([foot[0], foot[1] - 0.25, foot[2]], top, 0.13, 0.09),
                crowns=[(add(top, list(o)), rad) for o, rad in blobs])


def plan():
    LP = light_plan()
    G = SP['light']['girth'][0]
    c, r, W = P['c'], P['r'], P['W']
    water = -RIDE
    groves = []
    for g, (db, trees, radius) in enumerate(SP['groves']):
        b0 = LP['top'][0] + db
        p0 = shoulder_of(b0)
        site = outside(b0, p0)
        nrm = normal(b0, p0)
        ts = []
        for k in range(trees):
            ang = k * 2.4 + g
            rr = 0 if k == 0 else radius * (0.45 + 0.25 * ts_hash(g * 10 + k))
            size = W ** -b0
            back = b0 + rr * math.cos(ang) / (TAU * (c + r * math.cos(p0)) * size)
            phi = p0 + rr * math.sin(ang) / (r * size)
            h = (1.15 if k == 0 else 0.85 + 0.2 * ts_hash(g * 10 + k + 5)) * (1 if g == 0 else 0.8)
            ts.append(tree(outside(back, phi), h, 40 + g * 10 + k))
        groves.append(dict(b0=b0, p0=p0, radius=radius, site=site, out=nrm, trees=ts))
    # The light's seat: plinth cone, a ring of 12 barnacles round its foot, a crust of 16 over the collar.
    plinth = (add(LP['foot'], mul(LP['out'], -0.35)), add(LP['foot'], mul(LP['dir'], 0.45)), G * 1.6, G * 1.15)
    up0 = LP['out']
    side0 = unit(cross(up0, [1, 0, 0]))
    side1 = cross(up0, side0)
    barnacles = []
    for k in range(12):
        a = k / 12 * TAU + 0.3 * ts_hash(k + 710)
        rr = G * (1.7 + 0.25 * ts_hash(k + 720))
        at = add(add(LP['foot'], mul(side0, math.cos(a) * rr)), mul(side1, math.sin(a) * rr))
        barnacles.append((add(at, mul(up0, 0.05)), up0, 0.6 + 0.3 * ts_hash(k + 730)))
    tb, tp = LP['top']
    for k in range(16):
        a = k * 2.39996
        rr = SP['light']['collar'] * (0.55 + 0.4 * ts_hash(k + 760))
        size = W ** -tb
        back = tb + rr * math.cos(a) / (TAU * (c + r * math.cos(tp)) * size)
        phi = tp + rr * math.sin(a) / (r * size)
        at, out = outside(back, phi), normal(back, phi)
        if at[1] > water + 0.1 and not where_inside(add(at, mul(out, 0.05))):
            barnacles.append((at, out, 0.5 + 0.35 * ts_hash(k + 770)))
    # Runs along the rim bands' edges (spiral.ts `runs`, the growth kit's `run`): the kit's clustering is not in
    # this checkout (lib/growth.ts is absent), so knots are placed along each off-face band edge from the mouth
    # (large, crowded) toward the collar (small, sparse) over back 0.03..1.63, as the TS comment describes.
    runs = []
    e = (P['a'] - P['r']) / (P['a'] + P['r'])
    sof = lambda ph: ph + (e / 2) * math.sin(2 * ph)
    def phi_at(s):
        lo, hi = s - 1, s + 1
        for _ in range(50):
            m = (lo + hi) / 2
            if sof(m) < s:
                lo = m
            else:
                hi = m
        return (lo + hi) / 2
    fLo, fHi = P['shows']
    B = SP['band']
    for k in range(B['count']):
        edge = phi_at(((k + B['at'] - B['cream'] / 2) * TAU) / B['count']) % TAU
        if fLo - 0.1 < edge < fHi + 0.1:
            continue
        for j in range(7):
            tt = (j + 0.5 * ts_hash(900 + 37 * k + j)) / 7.0
            back = 0.03 + tt * 1.6
            size = 0.85 * (1.0 - 0.5 * tt)
            for m in range(2):
                ph = edge + (m - 0.5) * 0.10 * (1 + ts_hash(950 + k * 7 + j))
                bb = back + 0.02 * m
                at, out = outside(bb, ph), normal(bb, ph)
                if at[1] > water + 0.1 and not where_inside(add(at, mul(out, 0.3))):
                    runs.append((at, out, size * (0.8 + 0.4 * ts_hash(990 + k * 31 + j * 3 + m))))
    return dict(P=P, LP=LP, groves=groves, plinth=plinth, barnacles=barnacles + runs, n_seat=len(barnacles))


def euler_for_rows(rows):
    """Angles (ay, ax, az) with Loft `rot_y(ay) |> rot_x(ax) |> rot_z(az)` taking a vector to its coordinates
    in the right-handed frame whose rows are `rows` (see prelude.wgsl loft_rot_*)."""
    A, O, N = rows
    ax = math.atan2(-N[1], math.hypot(N[0], N[2]))
    ay = math.atan2(-N[0], N[2])
    r1 = [math.cos(ay), 0.0, math.sin(ay)]
    r2 = [-math.sin(ax) * math.sin(ay), math.cos(ax), math.sin(ax) * math.cos(ay)]
    az = math.atan2(dot(A, r2), dot(A, r1))
    return ay, ax, az


def fmt(v):
    return '[' + ', '.join(f'{x:.4f}' for x in v) + ']'


if __name__ == '__main__':
    pl = plan()
    P, LP = pl['P'], pl['LP']
    print('tip', fmt(P['tip']), 'axis', fmt(P['axis']), 'fore', fmt(P['fore']), 'rise_rh', fmt(P['rise_rh']))
    print('c t', P['c'], P['t'], 'shows', P['shows'], 'suture_x', P['suture_x'])
    print('coil euler (ay, ax, az)', euler_for_rows([P['fore'], P['rise_rh'], P['axis']]))
    print('summit', LP['top'], 'at', fmt(LP['at']), 'out', fmt(LP['out']), 'foot', fmt(LP['foot']), 'dir', fmt(LP['dir']))
    print('plinth', [fmt(x) if isinstance(x, list) else round(x, 4) for x in pl['plinth']])
    for g in pl['groves']:
        print('grove b0 %.4f p0 %.4f' % (g['b0'], g['p0']), fmt(g['site']), fmt(g['out']))
        for t in g['trees']:
            print('  trunk', fmt(t['trunk'][0]), fmt(t['trunk'][1]), ' crowns', [(fmt(c), round(r, 3)) for c, r in t['crowns']])
    print('barnacles', len(pl['barnacles']), 'seat', pl['n_seat'])
    for b in pl['barnacles']:
        print('  ', fmt(b[0]), fmt(b[1]), round(b[2], 3))


# ---- face/dandy.ts eyes at the cast's rest (posing) ----
EYES = (
    # tag, side, root, reach, radius, cockRise, cockLid
    ('r', 1.0, [4.45, 0.85, 0.5], [1.0, 2.5, -0.05], 0.8, 0.3, 0.26),
    ('l', -1.0, [4.35, 0.85, -1.6], [0.9, 2.15, -0.5], 0.62, -0.2, -0.08),
)
REST = dict(upper=0.9, lower=0.3, slant=0.1, pupil=0.3, tall=1.0, spread=0.0, lean=0.0, aside=0.0, cock=1.0)
# The audience: the lineup's low front camera (lineup_shots.ts SINGLE / reefback_titan.ts `lowFront`), eye (30, 3, 0)
# above the still water; in the body frame it stands `ride` lower.
AUDIENCE = [30.0, 3.0 - RIDE, 0.0]
LID_MIN, LID_BACK = 0.25, -0.4


def eye_numbers(e):
    tag, side, root, reach, R, cock_rise, cock_lid = e
    c = REST
    upper = min(max((c['upper'] - c['cock'] * cock_lid) * math.pi / 2, LID_MIN), math.pi)
    lower = min(max(c['lower'] * math.pi / 2, LID_MIN), math.pi)
    slant = c['slant'] * side
    tip = [c['lean'] + reach[0], c['tall'] * reach[1] + c['cock'] * cock_rise, c['spread'] * side + c['aside'] + reach[2]]
    mid = add(mul(tip, 0.55), [0.0, 0.4, 0.0])
    tip_body = add(root, tip)
    # The socket faces the audience (the look is the audience too at rest, so TURN changes nothing).
    F = unit(add(AUDIENCE, mul(tip_body, -1)))
    side0 = unit(cross(F, [0.0, 1.0, 0.0]))
    up0 = cross(side0, F)
    sd = add(mul(side0, math.cos(slant)), mul(up0, math.sin(slant)))
    up = add(mul(up0, math.cos(slant)), mul(side0, -math.sin(slant)))

    def lid_planes(frm, angle):
        u = mul(up, frm)
        n = lambda a: add(mul(u, -math.sin(a)), mul(F, math.cos(a)))
        return n(LID_BACK), n(angle), u
    return dict(tag=tag, side=side, root=root, tip=tip, mid=mid, R=R, F=F, side0=side0, up0=up0, sd=sd, up=up,
                upper=upper, lower=lower, slant=slant, pupil=c['pupil'],
                lidU=lid_planes(1.0, upper), lidL=lid_planes(-1.0, lower))


def f4(x):
    return f'{x:.6f}'


def v(vv):
    return '[' + ', '.join(f4(x) for x in vv) + ']'


def eye_loft(E):
    t, R = E['tag'], E['R']
    sway = '0' if t == 'r' else '1'
    n0u, n1u, _ = E['lidU']
    n0l, n1l, _ = E['lidL']
    return f'''
# The {"right (great claw's side: bigger, higher, lid raised: the smug look)" if t == 'r' else "left (smaller, lower, lid heavier; it reads the score 0.14 s late)"} eye.
# Root {v(E['root'])}, tip {v(E['tip'])} from it (reach + cock), radius {R}; upper lid {E['upper']:.4f} rad, lower {E['lower']:.4f}, slant {E['slant']:+.2f}.
fn eye_{t}_angles(t: f, lift: f) -> v2 = [0.05 * sin(t * 1.1 + {sway}.0) + 0.03 * sin(t * 2.3 + {sway}.7), {f4(E['side'])} * (0.22 * lift + 0.03 * sin(t * 0.9 + {sway}.3))]

fn eye_{t}_local(q: v3, t: f, lift: f) -> v3 {{
  let an = eye_{t}_angles(t, lift)
  let d = q - {v(E['root'])}
  let cz = cos(an.x)
  let sz = sin(an.x)
  let r1 = [cz * d.x + sz * d.y, cz * d.y - sz * d.x, d.z]
  let cx = cos(an.y)
  let sx = sin(an.y)
  [r1.x, cx * r1.y + sx * r1.z, cx * r1.z - sx * r1.y]
}}

fn isl_eye_{t}(b: p3@Isl, t: f, lift: f) -> f {{
  let an = eye_{t}_angles(t, lift)
  map e = b |> move(-{v(E['root'])}) |> rot_z(an.x) |> rot_x(an.y)
  let ep = [coords(e.p)]@Isl
  let stalk = bezier_cone(ep, [0.0, 0.0, 0.0]@Isl, {v(E['mid'])}@Isl, {v(E['tip'])}@Isl, {f4(0.4 * R)}, {f4(0.27 * R)})
  let qt = coords(ep) - {v(E['tip'])}
  let ball = length(qt) - {f4(R)}
  let upper = lid_d(qt, {f4(1.12 * R)}, {v(n0u)}, {v(n1u)})
  let lower = lid_d(qt, {f4(1.07 * R)}, {v(n0l)}, {v(n1l)})
  min(min(stalk, ball), min(upper, lower))
}}

# [albedo, wet glint weight] of the {t} eye's parts at body point q (stalk, ball, lids), and its distance in w of a v4.
fn eye_{t}_ink(q: v3, t: f, lift: f) -> v4 {{
  let e = eye_{t}_local(q, t, lift)
  let qt = e - {v(E['tip'])}
  let tl = {f4(math.sqrt(dot(E['tip'], E['tip'])))}
  let m = clamp(dot(e, {v(E['tip'])}) / (tl * tl), 0.0, 1.0)
  let d_stalk = length(e - {v(E['tip'])} * m) - {f4(0.4 * R)} + m * {f4(0.13 * R)}
  let d_ball = abs(length(qt) - {f4(R)})
  let d_up = lid_d(qt, {f4(1.12 * R)}, {v(n0u)}, {v(n1u)})
  let d_lo = lid_d(qt, {f4(1.07 * R)}, {v(n0l)}, {v(n1l)})
  # Stalk: bone white, a black ring at every sixth, a brick collar at the root.
  var ink = mix(mix(INK_CREAM, INK_BLACK, 1.0 - cut(abs(fract(m * 6.0) - 0.5), 0.07, 0.01)), INK_BRICK, 1.0 - cut(m, 0.1, 0.01))
  var gloss = 0.0
  var best = d_stalk
  if d_ball < best {{
    best = d_ball
    # The front cap: across (side0) and up, -1..1; moss iris 0.5 with a black ring, pupil {E['pupil']}, a glint up-left.
    let z = dot(qt, {v(E['F'])}) / {f4(R)}
    let x = dot(qt, {v(E['side0'])}) / {f4(R)}
    let y = dot(qt, {v(E['up0'])}) / {f4(R)}
    let dd = length([x, y])
    let front = cut(z, 0.0, 0.02)
    let iris = (1.0 - cut(dd, 0.5, 0.01)) * front
    let ring = (1.0 - cut(abs(dd - 0.5), 0.045, 0.01)) * front
    let pupil = (1.0 - cut(dd, {f4(E['pupil'])}, 0.01)) * front
    let glint = (1.0 - cut(length([x + {f4(0.35 * E['pupil'])}, y - {f4(0.45 * E['pupil'])}]), {f4(0.32 * E['pupil'])}, 0.01)) * front
    let white = mix(mix(mix(mix(INK_CREAM, INK_MOSS, iris), INK_BLACK, ring), INK_BLACK, pupil), INK_CREAM, glint)
    # Dark behind: the white is a socket's opening (the strand's m < 0.36 is z < -0.28).
    ink = mix(INK_BRICK_DARK, white, cut(z, -0.28, 0.03))
    gloss = 1.0
  }}
  if d_up < best {{
    best = d_up
    # Coral lid, a heavy black rim within 0.2 rad of its edge.
    let a = atan2(dot(qt, {v(E['F'])}), dot(qt, {v(E['lidU'][2])}))
    ink = mix(INK_CORAL, INK_BLACK, 1.0 - cut({f4(E['upper'])} - a, 0.2, 0.03))
    gloss = 0.3
  }}
  if d_lo < best {{
    best = d_lo
    let a = atan2(dot(qt, {v(E['F'])}), dot(qt, {v(E['lidL'][2])}))
    ink = mix(INK_CORAL, INK_BLACK, 1.0 - cut({f4(E['lower'])} - a, 0.2, 0.03))
    gloss = 0.3
  }}
  [ink.x, ink.y, ink.z, gloss]
}}
'''


def loft_block():
    pl = plan()
    P, LP = pl['P'], pl['LP']
    ay, ax, az = euler_for_rows([P['fore'], P['rise_rh'], P['axis']])
    top = add(LP['tower_foot'], mul(LP['dir'], SP['light']['height']))
    gal = add(LP['tower_foot'], mul(LP['dir'], SP['light']['height'] * 0.9))
    L = []
    L.append('# The coil frame (planOf): the tip, the axis out of the face, fore and the right-handed cross(axis, fore).')
    L.append(f'const SHELL_TIP = {v(P["tip"])}')
    L.append(f'const SHELL_AXIS = {v(P["axis"])}')
    L.append(f'const SHELL_FORE = {v(P["fore"])}')
    L.append(f'const SHELL_RISE = {v(P["rise_rh"])}')
    L.append('# rot_y |> rot_x |> rot_z taking the body frame onto the coil frame (rows fore, rise, axis).')
    L.append(f'const COIL_AY = {f4(ay)}')
    L.append(f'const COIL_AX = {f4(ax)}')
    L.append(f'const COIL_AZ = {f4(az)}')
    L.append('# The light on the outer whorl\'s summit (summitOf: back, phi), its foot 0.25 into the shell, leaning 0.12 outward.')
    L.append(f'const LIGHT_BACK = {f4(LP["top"][0])}')
    L.append(f'const LIGHT_PHI = {f4(LP["top"][1])}')
    L.append(f'const LIGHT_AT = {v(LP["at"])}')
    L.append(f'const LIGHT_FOOT = {v(LP["tower_foot"])}')
    L.append(f'const LIGHT_DIR = {v(LP["dir"])}')
    L.append(f'const LIGHT_TOP = {v(top)}')
    L.append(f'const LIGHT_GALLERY = {v(gal)}')
    L.append('# The plinth: a cream cone from 0.35 inside the summit to 0.45 up the tower, girth 1.6 G -> 1.15 G (G = 0.55).')
    L.append(f'const PLINTH_A = {v(pl["plinth"][0])}')
    L.append(f'const PLINTH_B = {v(pl["plinth"][1])}')
    for i, g in enumerate(pl['groves']):
        L.append(f'# Grove {i}: {len(g["trees"])} trees on turf of radius {g["radius"]} at back {g["b0"]:.4f}, phi {g["p0"]:.4f} (the whorl\'s shoulder).')
        L.append(f'const GROVE{i}_SITE = {v(g["site"])}')
    L.append('')
    L.append(f'# Barnacles: {pl["n_seat"]} round the light\'s seat (12 in a ring at its foot, a crust over the collar), the rest in runs along')
    L.append('# the rim bands\' edges. Each a squat cone 0.3 size wide, 0.3 size tall along the shell\'s normal.')
    L.append('fn isl_barnacles(b: p3@Isl) -> f {')
    L.append('  var d = 1000000.0')
    for at, out, size in pl['barnacles']:
        a0 = add(at, mul(out, -0.1 * size))
        a1 = add(at, mul(out, 0.2 * size))
        L.append(f'  d = min(d, round_cone(b, {v(a0)}@Isl, {v(a1)}@Isl, {f4(0.3 * size)}, {f4(0.17 * size)}))')
    L.append('  d')
    L.append('}')
    L.append('')
    L.append('# Trees (spiral.ts `tree`): a trunk cone from 0.25 below the foot to the top, girth 0.13 -> 0.09.')
    L.append('fn isl_trunks(b: p3@Isl) -> f {')
    L.append('  var d = 1000000.0')
    for g in pl['groves']:
        for t in g['trees']:
            a, c, r0, r1 = t['trunk']
            L.append(f'  d = min(d, round_cone(b, {v(a)}@Isl, {v(c)}@Isl, {r0}, {r1}))')
    L.append('  d')
    L.append('}')
    L.append('')
    L.append('# Crowns: three round blobs per tree (0.42 h over the top, 0.3 h and 0.32 h to either side), blended into one canopy.')
    L.append('fn isl_crowns(b: p3@Isl) -> f {')
    L.append('  var d = 1000000.0')
    for g in pl['groves']:
        for t in g['trees']:
            for c, rad in t['crowns']:
                L.append(f'  d = smin(d, length(b - {v(c)}@Isl) - {f4(rad)}, 0.12)')
    L.append('  d')
    L.append('}')
    for e in EYES:
        L.append(eye_loft(eye_numbers(e)))
    L.append('fn eye_ink(q: v3, t: f, lift: f) -> v4 {')
    L.append('  let r = eye_r_ink(q, t, lift)')
    L.append('  let l = eye_l_ink(q, t, lift)')
    L.append('  let dr = isl_eye_r([q]@Isl, t, lift)')
    L.append('  let dl = isl_eye_l([q]@Isl, t, lift)')
    L.append('  select(l, r, dr < dl)')
    L.append('}')
    return '\n'.join(L)


def write_block(path):
    src = open(path).read()
    a = src.index('# BEGIN GENERATED')
    b = src.index('# END GENERATED')
    head = src[:a].rstrip('\n') + '\n'
    begin = src[a:src.index('\n', a) + 1]
    open(path, 'w').write(head + begin + loft_block() + '\n' + src[b:])


if __name__ == '__main__' and '--write' in __import__('sys').argv:
    import os
    write_block(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'islander.loft'))
    print('wrote GENERATED block')
