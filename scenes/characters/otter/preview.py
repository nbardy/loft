"""CPU mirror of otter.loft geometry for a quick look (orthographic depth, no GPU). Theory check, not a render.

    uv run --no-project --with numpy --with pillow preview.py OUT.png [pose k=v ...]

Mirrors the trace functions of Head, Torso, Coat, Belt, Tail, Bit, Log. Keep in step with otter.loft.
"""
import sys
import numpy as np
from PIL import Image

V = lambda *a: np.array(a, dtype=np.float32)


def length(v):
    return np.sqrt(np.sum(v * v, axis=-1))


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k):
    return -smin(-a, -b, k)


def el(q, c, r):
    r = np.asarray(r, np.float32)
    return (length((q - np.asarray(c, np.float32)) / r) - 1.0) * r.min()


def rbox(q, c, h, r):
    d = np.abs(q - np.asarray(c, np.float32)) - np.asarray(h, np.float32) + r
    return length(np.maximum(d, 0)) + np.minimum(np.max(d, axis=-1), 0) - r


def round_cone(p, a, b, ra, rb):
    a = np.asarray(a, np.float32); b = np.asarray(b, np.float32)
    ba = b - a
    ln = float(np.linalg.norm(ba))
    delta = ra - rb
    pa = p - a
    if ln <= abs(delta):
        return length(pa) - ra if delta >= 0 else length(p - b) - rb
    axis = ba / ln
    y = pa @ axis
    rho = length(pa - y[..., None] * axis)
    s = delta / ln
    c = np.sqrt((1 - s) * (1 + s))
    station = np.clip(y - rho * s / max(c, 1e-6), 0, ln)
    return length(pa - station[..., None] * axis) - (ra - s * station)


def hturn(v, nod, turn, tilt):
    ct, st = np.cos(tilt), np.sin(tilt)
    a = V(v[0], ct * v[1] - st * v[2], st * v[1] + ct * v[2])
    cn, sn = np.cos(nod), np.sin(nod)
    b = V(cn * a[0] - sn * a[1], sn * a[0] + cn * a[1], a[2])
    cu, su = np.cos(turn), np.sin(turn)
    return V(cu * b[0] - su * b[2], b[1], su * b[0] + cu * b[2])


def skull(h, brow_k=1.0, chk=1.0):
    q = np.stack([0.9962 * h[..., 0] + 0.0872 * h[..., 1], -0.0872 * h[..., 0] + 0.9962 * h[..., 1], h[..., 2]], -1)
    qa = q.copy(); qa[..., 2] = np.abs(q[..., 2])
    cranium = el(q, [0, -0.0041, 0], [0.079, 0.0413, 0.0893])
    cheek = el(qa, [0.0132, -0.0165, 0.051], [0.0632, 0.0313 * chk, 0.0442 * chk])
    muzzle = rbox(q, [0.115, -0.017, 0], [0.04, 0.026, 0.048], 0.0143)
    chin = el(q, [0.095, -0.0365, 0], [0.038, 0.0117, 0.0384])
    pad = el(qa, [0.127, -0.0201, 0.0374], [0.036, 0.0203, 0.0264])
    lobe = el(qa, [0.153, -0.0062, 0.011], [0.008, 0.01, 0.013])
    tip = el(q, [0.151, -0.0172, 0], [0.007, 0.008, 0.009])
    stop = el(q, [0.085, 0.0347, 0], [0.0184, 0.0165, 0.0468])
    nostril = el(qa, [0.161, -0.0082, 0.012], [0.0045, 0.0032, 0.0042])
    brow = el(qa, [0.074, 0.0155, 0.046], [0.026 * brow_k, 0.010 * brow_k, 0.021 * brow_k])
    smirk = el(q, [0.100, -0.012, 0.046], [0.013, 0.010, 0.010])
    ear_r = el(q, [-0.0595, 0.0155, 0.0792], [0.0192, 0.0168, 0.012])
    ear_l0 = el(q, [-0.0595, 0.0155, -0.0792], [0.0192, 0.0168, 0.012])
    ear_l = smax(ear_l0, -el(q, [-0.0555, 0.0345, -0.0812], [0.0085] * 3), 0.003)
    sa = smin(smin(smin(smin(cranium, cheek, 0.03), muzzle, 0.012), chin, 0.025), pad, 0.016)
    head = smax(sa, q[..., 1] + 0.03 * q[..., 0] - 0.036, 0.02)
    hn = smax(smax(smin(smin(head, lobe, 0.004), tip, 0.006), -stop, 0.02), -nostril, 0.002)
    return smin(smin(smin(smin(hn, brow, 0.010), smirk, 0.008), ear_r, 0.008), ear_l, 0.008)


FORMS = {0: (1.3, 0.8, 1.0, 1.0), 1: (1.6, 0.72, 0.7, 1.2), 2: (1.1, 0.9, 1.7, 1.3)}


def head_sd(P, c, nod, turn, tilt, hd, form=0):
    ky, hl, brow, chk = FORMS[form]
    d = P - c
    fw, up, rt = hturn([1, 0, 0], nod, turn, tilt), hturn([0, 1, 0], nod, turn, tilt), hturn([0, 0, 1], nod, turn, tilt)
    q = np.stack([d @ fw, d @ up, d @ rt], -1)
    h = q / np.array([hd * hl, hd * ky, hd], np.float32)
    return skull(h, brow, chk) * (hd * min(hl, 1.0))


def q_to_body(q, c, nod, turn, tilt, hd, form=0):
    ky, hl, _, _ = FORMS[form]
    h = V(0.9962 * q[0] - 0.0872 * q[1], 0.0872 * q[0] + 0.9962 * q[1], q[2])
    return c + hturn(V(h[0] * hd * hl, h[1] * hd * ky, h[2] * hd), nod, turn, tilt)


def head_close(form, nod, turn, tilt, hd, res=0.0025, azs=(0, 50, 90)):
    c = V(0, 0, 0)
    ax = np.arange(-0.16, 0.16, res, dtype=np.float32)
    U, W, Vv = np.meshgrid(ax, ax, ax, indexing='ij')  # u right on screen, v up, w toward camera
    imgs = []
    for az in azs:
        a = np.radians(az)
        # camera at azimuth az from +z toward +x: screen right = (cos a, 0, -sin a), toward camera = (sin a, 0, cos a)
        right = V(np.cos(a), 0, -np.sin(a)); cam = V(np.sin(a), 0, np.cos(a)); upv = V(0, 1, 0)
        P = U[..., None] * right + Vv[..., None] * upv + W[..., None] * cam
        d = head_sd(P, c, nod, turn, tilt, hd, form)
        for s in (1, -1):
            e = q_to_body([0.0838, 0.0011, 0.0469 * s], c, nod, turn, tilt, hd, form)
            d = np.minimum(d, length(P - e) - 0.0095 * hd * 0.9)
        occ = d < 0
        first = np.where(occ.any(1), occ.shape[1] - 1 - np.argmax(occ[:, ::-1], axis=1), -1)  # axis 1 is w? see below
        imgs.append(first)
    return imgs



def foot_sd(P, f, side):
    d = P - f
    c, s = 0.90045, 0.43497 * side
    q = np.stack([c * d[..., 0] + s * d[..., 2], d[..., 1], -s * d[..., 0] + c * d[..., 2]], -1)
    sole = el(q, [0.022, 0, 0], [0.058, 0.0155, 0.036])
    ts = [el(q, [x, -0.002, z], [0.016, 0.0125, 0.0115]) for x, z in ((0.064, -0.022), (0.070, 0), (0.064, 0.022))]
    return smin(smin(smin(sole, ts[0], 0.008), ts[1], 0.008), ts[2], 0.008)


def torso_sd(P, J, hd, fat):
    pel = el(P, J['pelvis'], [0.060 * fat, 0.085, 0.075 * fat])
    belly = el(P, J['pelvis'] + V(0.012, 0.045, 0), [0.062 * fat, 0.078, 0.068 * fat])
    chs = el(P, J['chest'], [0.046, 0.085, 0.045])
    yoke = el(P, J['chest'] + V(-0.008, 0.030, 0), [0.036, 0.030, 0.047])
    neck = el(P, J['chest'] + V(0.025, 0.085, 0), [0.045 * hd, 0.045, 0.050 * hd])
    d = smin(smin(smin(smin(pel, belly, 0.05), chs, 0.05), yoke, 0.04), neck, 0.04)
    for s, k in ((-1.0, 'l'), (1.0, 'r')):
        hip = J['pelvis'] + V(0.005, -0.045, s * 0.045 * fat)
        foot, knee = J['foot_' + k], J['knee_' + k]
        ankle = foot + V(-0.012, 0.024, 0)
        leg = smin(round_cone(P, hip, knee, 0.052, 0.038), round_cone(P, knee, ankle, 0.037, 0.026), 0.02)
        d = smin(d, smin(leg, foot_sd(P, foot, s), 0.015), 0.03)
        sh = J['chest'] + V(-0.005, 0.040, s * 0.050)
        arm = smin(round_cone(P, sh, J['elbow_' + k], 0.024, 0.021), round_cone(P, J['elbow_' + k], J['hand_' + k], 0.021, 0.018), 0.015)
        d = smin(d, smin(arm, el(P, J['hand_' + k], [0.026, 0.021, 0.022]), 0.01), 0.02)
    return d


def coat_solid(P, J, fat):
    pel = el(P, J['pelvis'], [0.071 * fat, 0.095, 0.087 * fat])
    belly = el(P, J['pelvis'] + V(0.012, 0.045, 0), [0.073 * fat, 0.088, 0.079 * fat])
    chs = el(P, J['chest'], [0.057, 0.095, 0.056])
    yoke = el(P, J['chest'] + V(-0.008, 0.030, 0), [0.046, 0.040, 0.058])
    hem = (J['pelvis'][1] - 0.040 - 0.2 * (P[..., 0] - J['pelvis'][0])) - P[..., 1]
    return smax(smin(smin(smin(pel, belly, 0.05), chs, 0.05), yoke, 0.04), hem, 0.012)


def coat_sd(P, J, hd, fat):
    d = coat_solid(P, J, fat)
    d = smax(d, -el(P, J['chest'] + V(0.066, -0.020, 0), [0.040, 0.075, 0.028]), 0.01)
    for s, k in ((-1.0, 'l'), (1.0, 'r')):
        sh = J['chest'] + V(-0.005, 0.040, s * 0.050)
        elb, hand = J['elbow_' + k], J['hand_' + k]
        cuff = elb + (hand - elb) * 0.78
        d = smin(d, smin(round_cone(P, sh, elb, 0.030, 0.028), round_cone(P, elb, cuff, 0.028, 0.026), 0.02), 0.02)
    n = J['neck']
    ro = el(P, n + V(-0.020, 0, 0), [0.080 * hd, 0.050, 0.098 * hd])
    ri = el(P, n + V(0.005, 0.015, 0), [0.056 * hd, 0.052, 0.078 * hd])
    sack = el(P, n + V(-0.070 * hd, 0, 0), [0.045 * hd, 0.050, 0.075 * hd])
    h0 = smax(smin(ro, sack, 0.03), -ri, 0.01)
    hood = smax(h0, -el(P, n + V(0.075 * hd, 0, 0), [0.060, 0.070, 0.060 * hd]), 0.01)
    return smin(d, hood, 0.025)


def belly_belt(P, J, fat):
    yb = J['pelvis'][1] + 0.062 + 0.02 * (P[..., 2] - J['pelvis'][2])
    return length(np.stack([coat_solid(P, J, fat) - 0.004, P[..., 1] - yb], -1)) - 0.0115


def tail_sd(P, T):
    a = smin(round_cone(P, T[0], T[1], 0.038, 0.036), round_cone(P, T[1], T[2], 0.036, 0.032), 0.03)
    return smin(a, smin(round_cone(P, T[2], T[3], 0.032, 0.024), round_cone(P, T[3], T[4], 0.024, 0.010), 0.02), 0.03)


def bend(root, end, l1, l2, pole):
    dv = end - root
    d0 = max(float(np.linalg.norm(dv)), 1e-4)
    d = np.clip(d0, abs(l1 - l2) + 0.001, l1 + l2 - 0.001)
    along = dv / d0
    side = pole - along * (pole @ along) + 1e-5
    side = side / np.linalg.norm(side)
    span = (d * d + l1 * l1 - l2 * l2) / (2 * d)
    return root + along * span + side * np.sqrt(max(l1 * l1 - span * span, 0))


LOGS = [(-0.36, 0.28, -0.044, -0.176, 0.042), (-0.33, 0.31, -0.043, -0.090, 0.045), (-0.38, 0.26, -0.045, 0.0, 0.046),
        (-0.34, 0.30, -0.043, 0.091, 0.044), (-0.37, 0.27, -0.044, 0.178, 0.041)]


def log_sd(P, x0, x1, y, z, r):
    w = np.stack([np.abs(P[..., 0] - 0.5 * (x0 + x1)) - 0.5 * (x1 - x0) + 0.008,
                  length(np.stack([P[..., 1] - y, P[..., 2] - z], -1)) - r + 0.008], -1)
    return np.minimum(w.max(-1), 0) + length(np.maximum(w, 0)) - 0.008


def scene(P, o):
    lean, sway, crouch, nod, turn, tilt, head, fat, leg, tail, gaff = (o[k] for k in
        ('lean', 'sway', 'crouch', 'nod', 'turn', 'tilt', 'head', 'fat', 'leg', 'tail', 'gaff'))
    pel = V(-0.030, 0.125 * leg - crouch, sway)
    che = V(pel[0] + 0.095 * np.sin(lean) + 0.018, pel[1] + 0.095 * np.cos(lean), pel[2] - 0.6 * sway)
    hea = V(che[0] + 0.040, che[1] + 0.130 + 0.10 * (head - 1.0), che[2])
    nek = V(hea[0] - 0.030, hea[1] - 0.055, hea[2])
    J = dict(pelvis=pel, chest=che, neck=nek)
    J['foot_l'], J['foot_r'] = V(-0.010, 0.0155, -0.050), V(0.045, 0.0155, 0.066)
    for s, k in ((-1, 'l'), (1, 'r')):
        hip = V(pel[0] + 0.005, pel[1] - 0.045, pel[2] + s * 0.045 * fat)
        ank = J['foot_' + k] + V(-0.012, 0.024, 0)
        J['knee_' + k] = (hip + ank) * 0.5 + V(0.022, 0, s * 0.022)
    gb = V(0.085, 0, 0.098)
    gd = V(np.sin(gaff), np.cos(gaff), 0)
    J['hand_r'] = gb + gd * 0.19
    J['hand_l'] = V(pel[0] + 0.050, pel[1] + 0.065, pel[2] - 0.082)
    J['elbow_r'] = bend(che + V(-0.005, 0.040, 0.050), J['hand_r'], 0.085, 0.085, V(0.3, -0.5, 1.0))
    J['elbow_l'] = bend(che + V(-0.005, 0.040, -0.050), J['hand_l'], 0.085, 0.085, V(-0.4, -0.2, -1.0))
    T = [pel + V(-0.060, -0.050, 0), V(-0.140, 0.050, 0), V(-0.230, 0.038, 0.012),
         V(-0.300, 0.042 + 0.05 * tail, -0.010), V(-0.345, 0.085 + 0.14 * tail, -0.020)]
    top = gb + gd * 0.52
    hook = [top, top + V(0.020, 0.012, 0), top + V(0.045, 0.010, 0), top + V(0.060, -0.012, 0), top + V(0.054, -0.040, 0)]
    parts = {
        'head': head_sd(P, hea, nod, turn, tilt, head),
        'torso': torso_sd(P, J, head, fat),
        'coat': coat_sd(P, J, head, fat),
        'belt': belly_belt(P, J, fat),
        'tail': tail_sd(P, T),
        'gaff': round_cone(P, gb, top, 0.0085, 0.0085),
    }
    for i, (a, b, ra, rb) in enumerate(((0, 1, 0.0085, 0.007), (1, 2, 0.007, 0.0055), (2, 3, 0.0055, 0.004), (3, 4, 0.004, 0.002))):
        parts['hook%d' % i] = round_cone(P, hook[a], hook[b], ra, rb)
    logs = None
    for lg in LOGS:
        d = log_sd(P, *lg)
        logs = d if logs is None else np.minimum(logs, d)
    parts['logs'] = logs
    return parts


DEFAULT = dict(lean=0.0, sway=0.015, crouch=0.0, nod=0.15, turn=0.15, tilt=0.08, head=1.0, fat=1.0, leg=1.0, tail=0.5, gaff=0.06)
POSES = {
    'pin': DEFAULT,
    'lean': dict(lean=0.16, sway=0.04, crouch=0.01, nod=0.28, turn=0.3, tilt=0.14, head=0.95, fat=0.95, leg=1.12, tail=0.9, gaff=0.2),
    'chunk': dict(lean=0.0, sway=0.0, crouch=0.02, nod=0.0, turn=0.0, tilt=0.0, head=1.15, fat=1.2, leg=0.8, tail=0.2, gaff=0.0),
}


def view(o, axis, res=0.005, sil=False):
    """Orthographic depth along `axis` (0 = looking along -x from +x, 2 = looking along -z from +z)."""
    xs = np.arange(-0.46, 0.36, res, dtype=np.float32)
    ys = np.arange(-0.06, 0.62, res, dtype=np.float32)
    zs = np.arange(-0.26, 0.26, res, dtype=np.float32)
    X, Y, Z = np.meshgrid(xs, ys, zs, indexing='ij')
    P = np.stack([X, Y, Z], -1)
    d = None
    for v in scene(P, o).values():
        d = v if d is None else np.minimum(d, v)
    occ = d < 0.0
    if axis == 2:  # side: look from +z, image x = world x, image y = world y
        first = np.where(occ.any(2), occ.shape[2] - 1 - np.argmax(occ[:, :, ::-1], axis=2), -1)
        img = first.T[::-1]
    else:  # front: from +x
        first = np.where(occ.any(0), occ.shape[0] - 1 - np.argmax(occ[::-1], axis=0), -1)
        img = first[::-1, ::-1]
    mask = img >= 0
    z = np.where(mask, img.astype(np.float32), 0)
    gy, gx = np.gradient(z)
    shade = np.clip(0.55 - 0.18 * gx + 0.22 * gy, 0.1, 1.0)
    out = np.where(mask, shade, 0.93)
    return (out * 255).astype(np.uint8), mask


if __name__ == '__main__':
    out = sys.argv[1]
    o = dict(DEFAULT)
    name = None
    for a in sys.argv[2:]:
        if '=' in a:
            k, v = a.split('=')
            o[k] = float(v)
        else:
            o = dict(POSES[a])
    (si, sm), (fi, fm) = view(o, 2), view(o, 0)
    s = Image.fromarray(si).resize((820, 680))
    f = Image.fromarray(fi)
    f = f.resize((int(f.width * 680 / f.height * 1), 680)) if False else f.resize((520, 680))
    sheet = Image.new('L', (s.width + f.width, 680), 255)
    sheet.paste(s, (0, 0)); sheet.paste(f, (s.width, 0))
    sheet.save(out)
    sil = Image.new('L', (sm.shape[1] + fm.shape[1] + 8, max(sm.shape[0], fm.shape[0])), 255)
    sil.paste(Image.fromarray(np.where(sm, 0, 255).astype(np.uint8)), (0, 0)); sil.paste(Image.fromarray(np.where(fm, 0, 255).astype(np.uint8)), (sm.shape[1] + 8, 0))
    sil.save(out.replace('.png', '_sil.png'))
    print('wrote', out)
