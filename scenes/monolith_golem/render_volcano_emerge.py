#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""CPU Kinematic Evaluator, Audit & 12-Frame 3D Storyboard for Volcano Emergence 03
(`emerge_03_predator_claw_leap`).

Mirrors `scenes/monolith_golem/motion_pose.wgsl` at exact 120 Hz -> 24 fps (8.5 s = 205 frames),
evaluates all 65 obsidian rock slabs + sculpted head + articulated 4-limb skeleton,
verifies every hard kinematic/contact/gating/sync contract in `renders/motion_audit.json`,
and renders a depth-sorted 3D 12-frame kinematic storyboard `renders/cpu_emerge_12f.webp`.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageFont

SCENE_DIR = Path(__file__).resolve().parent
ROOT = SCENE_DIR.parents[1]
MAIN_LOFT = SCENE_DIR / "main.loft"

PI = math.pi
CRATER_CZ = -4.65
CRATER_R = 2.80
RIM_Y = 0.85
LAVA_Y = 0.15
WRIST_Y_PLANT = 0.444
ANKLE_Y_PLANT = 0.222
WRIST_Y_RIM = 1.294
GRAB_X = 1.12
GRAB_Z = CRATER_CZ + math.sqrt(CRATER_R * CRATER_R - GRAB_X * GRAB_X)

BIND_PELVIS = (0.0, 0.92, -0.45)
BIND_SPINE = (0.0, 1.35, -0.35)
BIND_NECK = (-0.04, 2.08, 0.40)
BIND_HEAD = (-0.06, 2.08, 0.73)
BIND_SH_L = (-1.15, 2.38, -0.03)
BIND_EL_L = (-1.43, 1.49, 0.09)
BIND_WR_L = (-1.49, 0.45, 0.72)
L1_ARM_L = 0.9407444
L2_ARM_L = 1.2174153
BIND_SH_R = (1.15, 2.225, -0.03)
BIND_EL_R = (1.43, 1.49, 0.35)
BIND_WR_R = (1.49, 0.45, 0.98)
L1_ARM_R = 0.8735130
L2_ARM_R = 1.2174153
BIND_HIP_L = (-0.62, 1.05, -0.58)
BIND_KN_L = (-0.83, 0.73, -0.10)
BIND_ANK_L = (-0.77, 0.225, -0.63)
BIND_HIP_R = (0.62, 1.05, -0.58)
BIND_KN_R = (0.83, 0.73, -0.10)
BIND_ANK_R = (0.77, 0.225, -0.63)
L1_LEG = 0.6139218
L2_LEG = 0.7345237
EMBER_L = (-0.296, 2.131, 1.044)
EMBER_R = (0.179, 2.165, 1.084)

STORYBOARD_12F = [
    (0.55, "1. Beat 1: Bubbling Lava Crater (0.55s)", "3/4"),
    (1.46, "2. Beat 2a: Arm Rockets Out (1.46s)", "3/4"),
    (1.70, "3. Beat 2b: R-Hand Rim Slam (1.70s)", "3/4"),
    (2.04, "4. Beat 2c: Double-Hand Coil (2.04s)", "side"),
    (2.46, "5. Beat 3a: Vault Over Rim (2.46s)", "side"),
    (2.75, "6. Beat 3b: Parabolic Apex +2.19m (2.75s)", "side"),
    (3.25, "7. Beat 3c: 4-Pt Ground Slam (3.25s)", "side"),
    (3.52, "8. Beat 3d: Sliding Skid Crouch (3.52s)", "3/4"),
    (4.38, "9. Beat 4a: Crimson-Eye Roar (4.38s)", "front"),
    (5.86, "10. Beat 4b: Double-Fist Chest Slam (5.86s)", "front"),
    (6.82, "11. Beat 5a: Wizard Claw Apex (6.82s)", "front_wide"),
    (7.45, "12. Beat 5b: Twin-Plume Blast (7.45s)", "front_wide"),
]


# ---- Exact Math Primitives Mirroring motion_pose.wgsl ----
def clamp(x: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, x))


def mix(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def smstep(e0: float, e1: float, x: float) -> float:
    t = clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def sm5(e0: float, e1: float, x: float) -> float:
    t = clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def vadd(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def vsub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vmul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def vmix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vlen(a):
    return math.sqrt(dot(a, a))


def vnorm(a):
    l = vlen(a)
    return vmul(a, 1.0 / l) if l > 1e-8 else (0.0, 0.0, 0.0)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def q_axis(ax, ang):
    n = vnorm(ax)
    h = 0.5 * ang
    s = math.sin(h)
    return (n[0] * s, n[1] * s, n[2] * s, math.cos(h))


def q_mul(a, b):
    return (
        a[3] * b[0] + b[3] * a[0] + a[1] * b[2] - a[2] * b[1],
        a[3] * b[1] + b[3] * a[1] + a[2] * b[0] - a[0] * b[2],
        a[3] * b[2] + b[3] * a[2] + a[0] * b[1] - a[1] * b[0],
        a[3] * b[3] - (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]),
    )


def q_rot(q, p):
    tx = 2.0 * (q[1] * p[2] - q[2] * p[1])
    ty = 2.0 * (q[2] * p[0] - q[0] * p[2])
    tz = 2.0 * (q[0] * p[1] - q[1] * p[0])
    return (
        p[0] + q[3] * tx + q[1] * tz - q[2] * ty,
        p[1] + q[3] * ty + q[2] * tx - q[0] * tz,
        p[2] + q[3] * tz + q[0] * ty - q[1] * tx,
    )


def rot_yxz(y, p, r):
    return q_mul(q_mul(q_axis((0.0, 1.0, 0.0), y), q_axis((1.0, 0.0, 0.0), p)), q_axis((0.0, 0.0, 1.0), r))


def spring_exact(x, v, drive_a, hz, zeta, dt):
    w = 6.283185307 * hz
    if w == 0.0:
        return (x + dt * (v + 0.5 * dt * drive_a), v + dt * drive_a)
    decay = zeta * w
    eq = drive_a / (w * w)
    q = x - eq
    disc = 1.0 - zeta * zeta
    c, s, e = 1.0, dt, math.exp(-decay * dt)
    if disc > 1e-6:
        ang = w * math.sqrt(disc)
        c = math.cos(ang * dt)
        s = math.sin(ang * dt) / ang
    elif disc < -1e-6:
        rt = w * math.sqrt(-disc)
        sl = math.exp((-w * w / (decay + rt)) * dt)
        fa = math.exp(-(decay + rt) * dt)
        c = 0.5 * (sl + fa)
        s = 0.5 * (sl - fa) / rt
        e = 1.0
    return (eq + e * (c * q + s * (v + decay * q)), e * (c * v - s * (w * w * q + decay * v)))


def spring_f(pos, vel, tgt, hz, zeta, dt):
    if dt <= 0.0:
        return (pos, vel)
    ox, ov = spring_exact(pos - tgt, vel, 0.0, max(0.0, hz), max(0.0, zeta), dt)
    return (tgt + ox, ov)


def spring_imp(pos, vel, tgt, imp, hz, zeta, dt):
    return spring_f(pos, vel + imp, tgt, hz, zeta, dt)


def soft_reach(d, l1, l2, soft):
    mr = max(1e-4, l1 + l2)
    mn = abs(l1 - l2)
    mg = clamp(soft, 0.01, 0.25) * mr
    eh = max(0.012 * mr, 0.18 * mg)
    hl = mr - eh
    hs = max(mn + 0.02 * mr, hl - mg)
    hc = max(1e-4, hl - hs)
    hd = hs + hc * ((d - hs) / (d - hs + hc)) if d > hs else d
    ll = mn + eh
    ls = min(hs, ll + 0.5 * mg)
    lc = max(1e-4, ls - ll)
    return ls - lc * ((ls - hd) / (ls - hd + lc)) if hd < ls else hd


def ik_end(root, tgt, l1, l2, pole, soft):
    d = vsub(tgt, root)
    n = vlen(d)
    ax = vmul(d, 1.0 / n) if n > 1e-6 else vnorm(pole)
    return vadd(root, vmul(ax, soft_reach(n, l1, l2, soft)))


def ik_soft(root, tgt, l1, l2, pole, rest_dir, soft):
    delta = vsub(tgt, root)
    rd = vlen(delta)
    d = soft_reach(rd, l1, l2, soft)
    rv = vnorm(rest_dir)
    along = vmul(delta, 1.0 / rd) if rd > 1e-6 else rv
    pv = vnorm(pole)
    po = vsub(pv, vmul(rv, dot(pv, rv)))
    pl = vlen(po)
    p0 = vmul(po, 1.0 / pl) if pl > 1e-5 else vnorm(cross(rv, (1, 0, 0) if abs(rv[0]) < abs(rv[1]) else (0, 1, 0)))
    den = 1.0 + dot(along, rv)
    tr = vsub(p0, vmul(vadd(rv, along), dot(p0, along) / den)) if den > 1e-3 else p0
    sr = vsub(tr, vmul(along, dot(tr, along)))
    sl = vlen(sr)
    side = vmul(sr, 1.0 / sl) if sl > 1e-6 else p0
    span = (d * d + l1 * l1 - l2 * l2) / (2.0 * d)
    return vadd(vadd(root, vmul(along, span)), vmul(side, math.sqrt(max(0.0, l1 * l1 - span * span))))


def hinge_deg(r, m, e):
    u = vsub(m, r)
    v = vsub(e, m)
    lu, lv = vlen(u), vlen(v)
    if lu <= 1e-6 or lv <= 1e-6:
        return 0.0
    a, b = vmul(u, 1.0 / lu), vmul(v, 1.0 / lv)
    return math.degrees(math.atan2(vlen(cross(a, b)), dot(a, b)))


def bezier3(p0, p1, p2, p3, u):
    t = clamp(u, 0.0, 1.0)
    s = 1.0 - t
    return vadd(
        vadd(vmul(p0, s * s * s), vmul(p1, 3 * s * s * t)),
        vadd(vmul(p2, 3 * s * t * t), vmul(p3, t * t * t)),
    )


def imp(t, beat, dt, s):
    return s if (t >= beat and t < beat + dt) else 0.0


def pulse_decay(t, beat, decay):
    age = t - beat
    return math.exp(-decay * age) if age >= 0.0 else 0.0


def frame_from_q(pb, pw, q):
    return (pb, pw, (1, 0, 0), (0, 1, 0), (0, 0, 1), q_rot(q, (1, 0, 0)), q_rot(q, (0, 1, 0)), q_rot(q, (0, 0, 1)))


def frame_from_seg(ab, bb, pole_b, aw, bw, pole_w):
    yb = vnorm(vsub(bb, ab))
    zbr = vsub(pole_b, vmul(yb, dot(pole_b, yb)))
    zb = vnorm(zbr) if vlen(zbr) > 1e-5 else (0, 0, 1)
    xb = cross(yb, zb)
    yw = vnorm(vsub(bw, aw))
    zwr = vsub(pole_w, vmul(yw, dot(pole_w, yw)))
    zw = vnorm(zwr) if vlen(zwr) > 1e-5 else (0, 0, 1)
    xw = cross(yw, zw)
    return (ab, aw, xb, yb, zb, xw, yw, zw)


def xform_pt(f, p):
    pb, pw, xb, yb, zb, xw, yw, zw = f
    v = vsub(p, pb)
    return vadd(pw, vadd(vadd(vmul(xw, dot(v, xb)), vmul(yw, dot(v, yb))), vmul(zw, dot(v, zb))))


def parse_slab_layout() -> list[tuple[tuple[float, float, float], tuple[float, float, float], float]]:
    """Read all 65 rock slab centers, radii, and tones directly from scenes/monolith_golem/main.loft."""
    text = MAIN_LOFT.read_text()
    pat = re.compile(
        r"slab_row\(column,\s*\[([^\]]+)\],\s*\[([^\]]+)\],\s*\[([^\]]+)\]\)"
    )
    slabs = []
    for m in pat.finditer(text):
        c = [float(x.strip()) for x in m.group(1).split(",")]
        r = [float(x.strip()) for x in m.group(3).split(",")]
        slabs.append(((c[0], c[1], c[2]), (r[0], r[1], r[2]), r[3]))
    assert len(slabs) == 65, f"Expected 65 slabs in main.loft, found {len(slabs)}"
    return slabs


def eval_com_z(t: float) -> float:
    if t < 1.12:
        return -3.65
    if t < 1.66:
        return mix(-3.65, -3.12, sm5(1.12, 1.66, t))
    if t < 1.92:
        return mix(-3.12, -2.92, sm5(1.66, 1.92, t))
    if t < 2.25:
        u = (t - 1.92) / 0.33
        return mix(-2.92, -2.62, sm5(0.0, 1.0, u)) - 0.16 * math.sin(PI * u)
    if t < 3.25:
        u = (t - 2.25) / 1.00
        return -2.62 + 2.80 * u
    if t < 3.68:
        u = (t - 3.25) / 0.43
        rem = 1.0 - u
        return 0.18 + 0.602 * (1.0 - rem * rem)
    return 0.782


def eval_bob_base(t: float) -> float:
    if t < 1.12:
        return -2.75
    if t < 1.48:
        return mix(-2.75, -1.65, sm5(1.12, 1.48, t))
    if t < 1.66:
        return mix(-1.65, -1.10, sm5(1.48, 1.66, t))
    if t < 1.92:
        return mix(-1.10, -0.62, sm5(1.66, 1.92, t))
    if t < 2.10:
        return mix(-0.62, -0.82, sm5(1.92, 2.10, t))
    if t < 2.25:
        return mix(-0.82, 0.10, sm5(2.10, 2.25, t))
    if t < 3.25:
        u = (t - 2.25) / 1.00
        return mix(0.10, -0.10, u) + 2.12 * 4.0 * u * (1.0 - u)
    if t < 3.85:
        return mix(-0.10, -0.26, sm5(3.25, 3.60, t))
    if t < 4.22:
        return mix(-0.26, 0.12, sm5(3.85, 4.22, t))
    if t < 5.95:
        return mix(0.12, 0.04, sm5(4.90, 5.15, t))
    if t < 6.26:
        return mix(0.04, -0.22, sm5(5.95, 6.24, t))
    if t < 6.82:
        return mix(-0.22, 0.18, sm5(6.26, 6.76, t))
    return 0.18 + 0.025 * math.sin((t - 6.82) * 3.8)


def simulate_all(slabs: list) -> list[dict]:
    """Run exact 120 Hz stateful simulation mirroring motion_pose.wgsl from t=0.0 to 8.5s."""
    dt = 1.0 / 120.0
    grab_l = (-GRAB_X, WRIST_Y_RIM, GRAB_Z)
    grab_r = (GRAB_X, WRIST_Y_RIM, GRAB_Z)

    bob_spr, bob_sv = 0.0, 0.0
    pitch, pitch_v = 0.10, 0.0
    roll, roll_v = 0.0, 0.0
    yaw, yaw_v = 0.0, 0.0
    twist, twist_v = 0.0, 0.0
    recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0
    shrug_r, shrug_rv = 0.0, 0.0
    withers, withers_v = 0.0, 0.0
    head_yaw, head_yaw_v = 0.0, 0.0
    head_pitch, head_pitch_v = 0.0, 0.0
    head_roll, head_roll_v = 0.0, 0.0
    jaw, jaw_v = 0.0, 0.0
    wr_l_s, wr_l_sv = (-1.18, -1.20, -3.10), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = (1.18, -1.20, -3.10), (0.0, 0.0, 0.0)

    states = []
    for tick in range(1021):  # 0.0 to 8.50 s at 120 Hz
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt

        com_z = eval_com_z(t)
        com_x = 0.06 * math.sin((t - 1.20) * 3.5) * sm5(1.20, 1.40, t) * (1.0 - sm5(2.10, 2.25, t))
        com = (com_x, com_z)

        in_flight = sm5(2.22, 2.30, t) * (1.0 - sm5(3.18, 3.25, t))
        coil_env = sm5(1.82, 2.06, t) * (1.0 - sm5(2.12, 2.28, t))
        skid_env = sm5(3.25, 3.35, t) * (1.0 - sm5(3.75, 3.92, t))
        roar_ign = sm5(3.85, 4.18, t) * (1.0 - sm5(4.90, 5.08, t))
        roar_hold = sm5(4.12, 4.35, t) * (1.0 - sm5(4.90, 5.10, t))
        chest_win = sm5(4.95, 5.10, t) * (1.0 - sm5(5.90, 6.02, t))
        wiz_dip = sm5(5.95, 6.20, t) * (1.0 - sm5(6.24, 6.40, t))
        wiz_up = sm5(6.26, 6.82, t)
        roar_vib = math.sin(t * 43.0) * (roar_hold + 0.65 * wiz_up)

        chest_flash_raw = (
            pulse_decay(t, 5.14, 12.0)
            + pulse_decay(t, 5.38, 12.0)
            + pulse_decay(t, 5.62, 12.0)
            + 1.35 * pulse_decay(t, 5.86, 10.0)
        )
        gate_45 = 1.0 if t >= 3.85 else 0.0
        chest_flash = clamp(chest_flash_raw * gate_45, 0.0, 1.0)
        rumble_sig = clamp(sm5(3.85, 4.15, t), 0.0, 1.0) if t >= 3.85 else 0.0
        vocal_grit = (0.5 + 0.5 * math.sin(t * 43.0) * 0.65 + 0.35 * math.sin(t * 71.0)) * 0.12
        roar_surge = (0.90 + vocal_grit) * sm5(4.10, 4.34, t) * (1.0 - 0.35 * sm5(4.95, 5.15, t))
        wiz_surge = (0.94 + 0.06 * math.sin(t * 28.0)) * sm5(6.26, 6.72, t)
        roar_pk_sig = clamp(max(roar_surge + 0.25 * chest_flash, wiz_surge), 0.0, 1.0) if t >= 3.85 else 0.0
        ember_mag = (1.15 * rumble_sig + 2.85 * roar_pk_sig + 0.70 * chest_flash) if t >= 3.85 else 0.0

        erupt_rise = sm5(6.68, 6.86, t)
        erupt_burst = 1.0 + 0.18 * math.exp(-3.5 * abs(t - 6.86)) * (1.0 if t >= 6.68 else 0.0)
        eruption_env = clamp(erupt_rise * (0.92 + 0.08 * math.sin(max(0.0, t - 6.68) * 11.0)), 0.0, 1.0) * (
            erupt_burst if t >= 6.68 else 1.0
        )
        shock_r = (2.55 + 9.2 * (1.0 - math.exp(-2.1 * (t - 6.72)))) if t >= 6.72 else 0.0
        magma_ag = clamp(0.65 + 0.25 * sm5(0.20, 1.20, t) + 0.35 * sm5(5.95, 6.72, t) + 0.45 * erupt_rise, 0.0, 1.5)

        imp_y = 0.0
        if sdt > 0.0:
            imp_y += imp(t, 1.66, sdt, -0.35) + imp(t, 1.92, sdt, -0.30) + imp(t, 3.25, sdt, -2.50)
            imp_y += imp(t, 4.18, sdt, 1.45) + imp(t, 5.86, sdt, -0.95) + imp(t, 6.26, sdt, 1.65)
        bob_spr, bob_sv = spring_imp(bob_spr, bob_sv, 0.0, imp_y, 3.6, 0.56, sdt)
        bob_spr *= 1.0 - in_flight
        bob_sv *= 1.0 - in_flight
        bob_y = eval_bob_base(t) + bob_spr

        flight_u = clamp((t - 2.25) / 1.00, 0.0, 1.0)
        flight_pitch = (-0.22 * (1.0 - flight_u) + 0.38 * flight_u) * in_flight
        pitch_tgt = (
            0.08 * (1.0 - sm5(1.20, 1.62, t))
            + 0.26 * coil_env
            + flight_pitch
            + 0.28 * skid_env
            + 0.14 * sm5(3.85, 4.05, t) * (1.0 - sm5(4.08, 4.30, t))
            - 0.22 * roar_hold
            + 0.06 * chest_win
            + 0.20 * wiz_dip
            - 0.18 * wiz_up
        )
        imp_p = 0.0
        if sdt > 0.0:
            imp_p += imp(t, 1.62, sdt, 0.65) + imp(t, 3.25, sdt, 1.60) + imp(t, 4.18, sdt, -1.95)
            imp_p += imp(t, 5.14, sdt, -1.55) + imp(t, 5.38, sdt, -1.55) + imp(t, 5.62, sdt, -1.65)
            imp_p += imp(t, 5.86, sdt, -2.30) + imp(t, 6.26, sdt, -1.80) + imp(t, 6.82, sdt, -1.20)
        pitch, pitch_v = spring_imp(pitch, pitch_v, pitch_tgt, imp_p, 3.8, 0.50, sdt)

        grab_roll = -0.14 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.75, 1.95, t))
        roll, roll_v = spring_f(roll, roll_v, grab_roll + 0.03 * math.sin((t - 6.82) * 2.1) * wiz_up, 3.8, 0.56, sdt)

        grab_yaw = -0.18 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.78, 2.02, t))
        yaw, yaw_v = spring_f(yaw, yaw_v, grab_yaw, 4.0, 0.60, sdt)

        b1 = smstep(4.96, 5.12, t) * (1.0 - smstep(5.14, 5.30, t))
        b2 = smstep(5.20, 5.36, t) * (1.0 - smstep(5.38, 5.54, t))
        b3 = smstep(5.44, 5.60, t) * (1.0 - smstep(5.62, 5.76, t))
        twist_tgt = 0.20 * (b1 + b3 - b2) - 0.16 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.78, 1.98, t))
        imp_tw = (imp(t, 5.14, sdt, -1.85) + imp(t, 5.38, sdt, 1.85) + imp(t, 5.62, sdt, -2.05)) if sdt > 0.0 else 0.0
        twist, twist_v = spring_imp(twist, twist_v, twist_tgt, imp_tw, 4.4, 0.44, sdt)

        recoil_tgt = 0.06 * roar_hold - 0.04 * wiz_dip + 0.05 * wiz_up
        imp_rz = (
            imp(t, 5.14, sdt, -1.45)
            + imp(t, 5.38, sdt, -1.45)
            + imp(t, 5.62, sdt, -1.65)
            + imp(t, 5.86, sdt, -2.40)
            + imp(t, 6.82, sdt, 1.15)
        ) if sdt > 0.0 else 0.0
        recoil_z, recoil_vz = spring_imp(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.38, sdt)

        sh_l_tgt = 0.08 * coil_env + 0.16 * roar_hold + 0.12 * (b1 + b3) + 0.22 * wiz_up
        sh_r_tgt = (
            0.10 * sm5(1.25, 1.60, t) * (1.0 - sm5(1.80, 2.05, t))
            + 0.08 * coil_env
            + 0.16 * roar_hold
            + 0.12 * b2
            + 0.22 * wiz_up
        )
        imp_sl = (imp(t, 5.14, sdt, 1.1) + imp(t, 5.62, sdt, 1.2) + imp(t, 5.86, sdt, 1.5)) if sdt > 0.0 else 0.0
        imp_sr = (imp(t, 5.38, sdt, 1.1) + imp(t, 5.86, sdt, 1.5)) if sdt > 0.0 else 0.0
        shrug_l, shrug_lv = spring_imp(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, sdt)
        shrug_r, shrug_rv = spring_imp(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, sdt)

        withers_tgt = 0.16 * coil_env + 0.28 * roar_hold + 0.14 * chest_win + 0.24 * wiz_up
        imp_w = (imp(t, 3.25, sdt, 2.4) + imp(t, 4.18, sdt, 3.4) + imp(t, 5.86, sdt, 3.2) + imp(t, 6.82, sdt, 3.5)) if sdt > 0.0 else 0.0
        withers, withers_v = spring_imp(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, sdt)

        hy_tgt = -yaw * 0.75
        hp_tgt = (
            -0.15 * coil_env
            - 0.18 * in_flight
            + 0.22 * skid_env
            - 0.26 * roar_ign
            - 0.30 * roar_hold
            + 0.025 * roar_vib
            + 0.06 * chest_win
            + 0.18 * wiz_dip
            - 0.34 * wiz_up
        )
        hr_tgt = 0.12 * roar_hold - 0.08 * wiz_up
        imp_hp = (imp(t, 3.25, sdt, 1.6) + imp(t, 4.18, sdt, -2.4) + imp(t, 5.86, sdt, 1.2) + imp(t, 6.26, sdt, -2.2)) if sdt > 0.0 else 0.0
        head_yaw, head_yaw_v = spring_f(head_yaw, head_yaw_v, hy_tgt, 4.5, 0.52, sdt)
        head_pitch, head_pitch_v = spring_imp(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.44, sdt)
        head_roll, head_roll_v = spring_f(head_roll, head_roll_v, hr_tgt, 3.8, 0.48, sdt)

        jaw_tgt = (
            0.01 * coil_env
            + 0.02 * skid_env
            + (0.245 + 0.020 * roar_vib) * roar_hold
            + 0.075 * chest_win
            + (0.215 + 0.018 * roar_vib) * wiz_up
        )
        imp_j = (imp(t, 4.18, sdt, 2.5) + imp(t, 6.32, sdt, 2.2)) if sdt > 0.0 else 0.0
        jaw, jaw_v = spring_imp(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, sdt)

        yaw_q = q_axis((0.0, 1.0, 0.0), yaw)
        pelvis_pos = vadd((com[0], bob_y, com[1]), q_rot(yaw_q, BIND_PELVIS))
        pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.40)
        spine_pos = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_SPINE, BIND_PELVIS)))
        spine_q = q_mul(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.60))
        chest_pos = vadd(spine_pos, q_rot(spine_q, (0.0, 0.0, recoil_z)))

        flare_x = 0.14 * roar_hold + 0.10 * wiz_up - 0.06 * coil_env
        sh_l = vadd(chest_pos, q_rot(spine_q, vadd(vsub(BIND_SH_L, BIND_SPINE), (-flare_x, shrug_l, 0.0))))
        sh_r = vadd(chest_pos, q_rot(spine_q, vadd(vsub(BIND_SH_R, BIND_SPINE), (flare_x, shrug_r, 0.0))))
        hip_l = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(x, y, z):
            return vadd(chest_pos, q_rot(spine_q, (x, y - BIND_SPINE[1], z - BIND_SPINE[2])))

        l_roar = tp(-1.82, 1.60 + 0.04 * roar_vib, 0.48)
        r_roar = tp(1.82, 1.60 - 0.04 * roar_vib, 0.48)
        l_wind = tp(-2.05, 1.98, 0.35)
        r_wind = tp(2.05, 1.98, 0.35)
        l_strike = tp(-0.36, 1.48, 0.65)
        r_strike = tp(0.36, 1.48, 0.65)
        l_dip = tp(-1.46, 1.04, 0.44)
        r_dip = tp(1.46, 1.04, 0.44)
        wiz_trem = 0.035 * math.sin(t * 24.0) * wiz_up
        l_wiz = tp(-1.58, 4.10 + wiz_trem, 0.24)
        r_wiz = tp(1.58, 4.10 - wiz_trem, 0.24)

        land_wr_l = (-1.18, WRIST_Y_PLANT, com[1] + 0.56)
        land_wr_r = (1.18, WRIST_Y_PLANT, com[1] + 0.56)

        # Right wrist
        r_sub = vadd(sh_r, (0.28, -0.78, 0.52))
        r_apex = (1.28, 2.18, -2.42)
        r_locked = 0.0
        if t < 1.15:
            wr_r_raw = r_sub
        elif t < 1.48:
            wr_r_raw = bezier3(r_sub, (1.62, -0.10, -2.75), (1.56, 1.55, -2.48), r_apex, sm5(1.15, 1.48, t))
        elif t < 1.66:
            wr_r_raw = bezier3(r_apex, (1.22, 2.02, -2.14), (1.14, 1.56, -2.08), grab_r, sm5(1.48, 1.66, t))
        elif t < 2.25:
            wr_r_raw = grab_r
            r_locked = 1.0
        elif t < 3.25:
            u = (t - 2.25) / 1.00
            wr_r_raw = bezier3(grab_r, (1.48, 2.45, -1.70), (1.38, 1.85, 0.25), (1.18, WRIST_Y_PLANT, 0.74), sm5(0.0, 1.0, u))
        elif t < 3.88:
            wr_r_raw = land_wr_r
            r_locked = 1.0
        elif t < 4.30:
            p0 = (1.18, WRIST_Y_PLANT, 0.782 + 0.56)
            wr_r_raw = bezier3(p0, vadd(p0, (0.45, 0.55, 0.10)), vadd(r_roar, (0.20, -0.25, 0.15)), r_roar, sm5(3.88, 4.30, t))
        elif t < 5.14:
            wr_r_raw = r_roar
        elif t < 5.28:
            wr_r_raw = vmix(r_roar, r_wind, sm5(5.14, 5.28, t))
        elif t < 5.38:
            wr_r_raw = bezier3(r_wind, tp(1.85, 1.85, 0.76), tp(1.05, 1.56, 0.96), r_strike, sm5(5.28, 5.38, t))
        elif t < 5.74:
            wr_r_raw = vmix(r_strike, r_wind, sm5(5.38, 5.74, t))
        elif t < 5.86:
            wr_r_raw = bezier3(r_wind, tp(1.85, 1.85, 0.78), tp(1.02, 1.56, 0.98), r_strike, sm5(5.74, 5.86, t))
        elif t < 6.26:
            wr_r_raw = bezier3(r_strike, tp(1.10, 1.32, 0.75), tp(1.52, 1.15, 0.60), r_dip, sm5(5.86, 6.24, t))
        elif t < 6.82:
            wr_r_raw = bezier3(r_dip, tp(2.15, 1.75, 0.55), tp(2.05, 3.35, 0.42), r_wiz, sm5(6.26, 6.82, t))
        else:
            wr_r_raw = r_wiz

        # Left wrist
        l_sub = vadd(sh_l, (-0.28, -0.78, 0.52))
        l_apex = (-1.28, 2.28, -2.36)
        l_locked = 0.0
        if t < 1.58:
            wr_l_raw = l_sub
        elif t < 1.76:
            wr_l_raw = bezier3(l_sub, (-1.58, 0.60, -2.72), (-1.52, 1.85, -2.45), l_apex, sm5(1.58, 1.76, t))
        elif t < 1.92:
            wr_l_raw = bezier3(l_apex, (-1.20, 2.04, -2.12), (-1.14, 1.56, -2.08), grab_l, sm5(1.76, 1.92, t))
        elif t < 2.25:
            wr_l_raw = grab_l
            l_locked = 1.0
        elif t < 3.25:
            u = (t - 2.25) / 1.00
            wr_l_raw = bezier3(grab_l, (-1.48, 2.45, -1.70), (-1.38, 1.85, 0.25), (-1.18, WRIST_Y_PLANT, 0.74), sm5(0.0, 1.0, u))
        elif t < 3.88:
            wr_l_raw = land_wr_l
            l_locked = 1.0
        elif t < 4.30:
            p0 = (-1.18, WRIST_Y_PLANT, 0.782 + 0.56)
            wr_l_raw = bezier3(p0, vadd(p0, (-0.45, 0.55, 0.10)), vadd(l_roar, (-0.20, -0.25, 0.15)), l_roar, sm5(3.88, 4.30, t))
        elif t < 4.92:
            wr_l_raw = l_roar
        elif t < 5.04:
            wr_l_raw = vmix(l_roar, l_wind, sm5(4.92, 5.04, t))
        elif t < 5.14:
            wr_l_raw = bezier3(l_wind, tp(-1.85, 1.85, 0.76), tp(-1.05, 1.56, 0.96), l_strike, sm5(5.04, 5.14, t))
        elif t < 5.50:
            wr_l_raw = vmix(l_strike, l_wind, sm5(5.14, 5.50, t))
        elif t < 5.62:
            wr_l_raw = bezier3(l_wind, tp(-1.85, 1.85, 0.76), tp(-1.05, 1.56, 0.96), l_strike, sm5(5.50, 5.62, t))
        elif t < 5.74:
            wr_l_raw = vmix(l_strike, l_wind, sm5(5.62, 5.74, t))
        elif t < 5.86:
            wr_l_raw = bezier3(l_wind, tp(-1.85, 1.85, 0.78), tp(-1.02, 1.56, 0.98), l_strike, sm5(5.74, 5.86, t))
        elif t < 6.26:
            wr_l_raw = bezier3(l_strike, tp(-1.10, 1.32, 0.75), tp(-1.52, 1.15, 0.60), l_dip, sm5(5.86, 6.24, t))
        elif t < 6.82:
            wr_l_raw = bezier3(l_dip, tp(-2.15, 1.75, 0.55), tp(-2.05, 3.35, 0.42), l_wiz, sm5(6.26, 6.82, t))
        else:
            wr_l_raw = l_wiz

        free_l = (1.0 - l_locked) * smstep(3.88, 4.02, t)
        free_r = (1.0 - r_locked) * smstep(3.88, 4.02, t)
        hz_w = 4.6 if t >= 6.20 else 5.5
        zeta_w = 0.58 if t >= 6.20 else 0.68
        lx, lvx = spring_f(wr_l_s[0], wr_l_sv[0], wr_l_raw[0], hz_w, zeta_w, sdt)
        ly, lvy = spring_f(wr_l_s[1], wr_l_sv[1], wr_l_raw[1], hz_w, zeta_w, sdt)
        lz, lvz = spring_f(wr_l_s[2], wr_l_sv[2], wr_l_raw[2], hz_w, zeta_w, sdt)
        rx, rvx = spring_f(wr_r_s[0], wr_r_sv[0], wr_r_raw[0], hz_w, zeta_w, sdt)
        ry, rvy = spring_f(wr_r_s[1], wr_r_sv[1], wr_r_raw[1], hz_w, zeta_w, sdt)
        rz, rvz = spring_f(wr_r_s[2], wr_r_sv[2], wr_r_raw[2], hz_w, zeta_w, sdt)
        wr_l_s, wr_l_sv = vmix(wr_l_raw, (lx, ly, lz), free_l), (lvx * free_l, lvy * free_l, lvz * free_l)
        wr_r_s, wr_r_sv = vmix(wr_r_raw, (rx, ry, rz), free_r), (rvx * free_r, rvy * free_r, rvz * free_r)

        if tick % 5 == 0:
            if t < 2.25:
                ank_l_tgt = vadd(hip_l, (-0.22, -0.74, -0.06))
                ank_r_tgt = vadd(hip_r, (0.22, -0.74, -0.06))
            elif t < 3.25:
                u = (t - 2.25) / 1.00
                tuck_y = mix(-0.74, -0.73, u) + 0.28 * math.sin(PI * u)
                tuck_z = mix(-0.06, 0.08, u) + 0.16 * math.sin(PI * u)
                air_l = vadd(hip_l, (-0.22, tuck_y, tuck_z))
                air_r = vadd(hip_r, (0.22, tuck_y, tuck_z))
                bl = sm5(0.88, 1.00, u)
                ank_l_tgt = vmix(air_l, (-0.86, ANKLE_Y_PLANT, -0.32), bl)
                ank_r_tgt = vmix(air_r, (0.86, ANKLE_Y_PLANT, -0.32), bl)
            else:
                ank_l_tgt = (-0.86, ANKLE_Y_PLANT, com[1] - 0.50)
                ank_r_tgt = (0.86, ANKLE_Y_PLANT, com[1] - 0.50)

            arl = q_rot(spine_q, vnorm((-0.38, -0.45, 0.81)))
            apl = q_rot(spine_q, vnorm((-0.55, -0.25, -0.80)))
            arr = q_rot(spine_q, vnorm((0.38, -0.45, 0.81)))
            apr = q_rot(spine_q, vnorm((0.55, -0.25, -0.80)))
            lrl = q_rot(pelvis_q, vnorm((-0.18, -0.96, -0.18)))
            lpl = q_rot(pelvis_q, vnorm((-0.35, 0.25, 0.90)))
            lrr = q_rot(pelvis_q, vnorm((0.18, -0.96, -0.18)))
            lpr = q_rot(pelvis_q, vnorm((0.35, 0.25, 0.90)))

            wr_l = ik_end(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, 0.04)
            el_l = ik_soft(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, arl, 0.04)
            wr_r = ik_end(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, 0.04)
            el_r = ik_soft(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, arr, 0.04)
            ank_l = ik_end(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, 0.04)
            kn_l = ik_soft(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, lrl, 0.04)
            ank_r = ik_end(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, 0.04)
            kn_r = ik_soft(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, lrr, 0.04)

            # Build bone frames and evaluate all 65 posed rock slabs + head + eyes
            f_pel = frame_from_q(BIND_PELVIS, pelvis_pos, pelvis_q)
            f_ch = frame_from_q(BIND_SPINE, chest_pos, spine_q)
            wq = q_mul(spine_q, rot_yxz(0.0, -0.22 * withers, 0.0))
            f_wi = frame_from_q((0.0, 2.30, -0.38), xform_pt(f_ch, (0.0, 2.30 + 0.06 * withers, -0.38 - 0.04 * withers)), wq)
            f_sl = frame_from_q(BIND_SH_L, sh_l, q_mul(spine_q, rot_yxz(0.0, 0.0, -0.18 * shrug_l)))
            f_sr = frame_from_q(BIND_SH_R, sh_r, q_mul(spine_q, rot_yxz(0.0, 0.0, 0.18 * shrug_r)))

            def seg_pair(a_b, m_b, e_b, a_w, m_w, e_w):
                ch_b = vnorm(vsub(e_b, a_b))
                pb = vnorm(vsub(vsub(m_b, a_b), vmul(ch_b, dot(vsub(m_b, a_b), ch_b))))
                ch_w = vnorm(vsub(e_w, a_w))
                pw = vnorm(vsub(vsub(m_w, a_w), vmul(ch_w, dot(vsub(m_w, a_w), ch_w))))
                return frame_from_seg(a_b, m_b, pb, a_w, m_w, pw), frame_from_seg(m_b, e_b, pb, m_w, e_w, pw)

            f_ual, f_fal = seg_pair(BIND_SH_L, BIND_EL_L, BIND_WR_L, sh_l, el_l, wr_l)
            f_uar, f_far = seg_pair(BIND_SH_R, BIND_EL_R, BIND_WR_R, sh_r, el_r, wr_r)
            f_thl, f_shl = seg_pair(BIND_HIP_L, BIND_KN_L, BIND_ANK_L, hip_l, kn_l, ank_l)
            f_thr, f_shr = seg_pair(BIND_HIP_R, BIND_KN_R, BIND_ANK_R, hip_r, kn_r, ank_r)

            roar_p = sm5(3.95, 4.30, t) * (1.0 - sm5(4.92, 5.10, t))
            chest_p = sm5(4.95, 5.12, t) * (1.0 - sm5(5.90, 6.06, t))
            wiz_p = sm5(6.26, 6.82, t)
            air_p = sm5(2.25, 2.45, t) * (1.0 - sm5(3.05, 3.25, t))
            f_hl = frame_from_q(BIND_WR_L, wr_l, rot_yxz(yaw + 0.40 * roar_p + 0.80 * chest_p - 0.35 * wiz_p, -0.35 * air_p - 0.45 * roar_p + 0.16 * chest_p - 1.35 * wiz_p, 0.62 * roar_p + 0.68 * chest_p + 1.85 * wiz_p))
            f_hr = frame_from_q(BIND_WR_R, wr_r, rot_yxz(yaw - 0.40 * roar_p - 0.80 * chest_p + 0.35 * wiz_p, -0.35 * air_p - 0.45 * roar_p + 0.16 * chest_p - 1.35 * wiz_p, -0.62 * roar_p - 0.68 * chest_p - 1.85 * wiz_p))
            f_fl = frame_from_q(BIND_ANK_L, ank_l, rot_yxz(0.0, -0.35 * air_p, 0.0))
            f_fr = frame_from_q(BIND_ANK_R, ank_r, rot_yxz(0.0, -0.35 * air_p, 0.0))

            claw_r = sm5(1.20, 1.38, t) * (1.0 - sm5(1.52, 1.62, t))
            hand_open = clamp(max(claw_r * 0.75, sm5(6.32, 6.82, t)), 0.0, 1.0)

            posed_slabs = []
            for idx, (cb, rad, tone) in enumerate(slabs):
                bf = f_ch
                if idx == 0: bf = f_pel
                elif 4 <= idx <= 8: bf = f_wi
                elif idx in (15, 16): bf = f_sl
                elif idx in (17, 18): bf = f_ual
                elif idx in (19, 20): bf = f_fal
                elif 21 <= idx <= 32: bf = f_hl
                elif idx in (33, 34): bf = f_thl
                elif idx == 35: bf = f_shl
                elif 36 <= idx <= 39: bf = f_fl
                elif idx in (40, 41): bf = f_sr
                elif idx in (42, 43): bf = f_uar
                elif idx in (44, 45): bf = f_far
                elif 46 <= idx <= 57: bf = f_hr
                elif idx in (58, 59): bf = f_thr
                elif idx == 60: bf = f_shr
                elif 61 <= idx <= 64: bf = f_fr

                c_loc = cb
                if hand_open > 0.001 and ((23 <= idx <= 32) or (48 <= idx <= 57)):
                    is_l = idx <= 32
                    kn_bar = (-1.46, 0.25, 0.98) if is_l else (1.46, 0.25, 1.24)
                    sp_x = clamp((cb[0] - kn_bar[0]) * 2.4, -1.0, 1.0)
                    qu = rot_yxz(sp_x * 0.28 * hand_open, -0.64 * hand_open, 0.0)
                    c_loc = vadd(kn_bar, q_rot(qu, vsub(cb, kn_bar)))
                cw = xform_pt(bf, c_loc)
                r_eff = 0.72 * (rad[0] + rad[1] + rad[2]) / 3.0 + 0.28 * max(rad)
                posed_slabs.append((cw, r_eff, tone))

            neck_w = xform_pt(f_ch, BIND_NECK)
            head_q = q_mul(spine_q, rot_yxz(head_yaw, head_pitch, head_roll))
            head_w = vadd(neck_w, q_rot(head_q, vsub(BIND_HEAD, BIND_NECK)))
            eye_l_w = vadd(head_w, q_rot(head_q, vsub(EMBER_L, BIND_HEAD)))
            eye_r_w = vadd(head_w, q_rot(head_q, vsub(EMBER_R, BIND_HEAD)))
            sternum_w = tp(0.0, 1.48, 0.65)

            states.append({
                "frame": tick // 5,
                "t": round(t, 4),
                "com": com,
                "bob_y": bob_y,
                "pelvis": pelvis_pos,
                "chest": chest_pos,
                "neck": neck_w,
                "head": head_w,
                "eye_l": eye_l_w,
                "eye_r": eye_r_w,
                "sternum": sternum_w,
                "sh_l": sh_l, "el_l": el_l, "wr_l": wr_l, "wr_l_tgt": wr_l_s,
                "sh_r": sh_r, "el_r": el_r, "wr_r": wr_r, "wr_r_tgt": wr_r_s,
                "hip_l": hip_l, "kn_l": kn_l, "ank_l": ank_l, "ank_l_tgt": ank_l_tgt,
                "hip_r": hip_r, "kn_r": kn_r, "ank_r": ank_r, "ank_r_tgt": ank_r_tgt,
                "l_locked": l_locked, "r_locked": r_locked,
                "jaw": jaw,
                "rumble": rumble_sig,
                "roar_pk": roar_pk_sig,
                "ember_mag": ember_mag,
                "flash": chest_flash,
                "erupt": eruption_env,
                "shock_r": shock_r,
                "magma_ag": magma_ag,
                "wiz": wiz_up,
                "elbow_l_deg": hinge_deg(sh_l, el_l, wr_l),
                "elbow_r_deg": hinge_deg(sh_r, el_r, wr_r),
                "knee_l_deg": hinge_deg(hip_l, kn_l, ank_l),
                "knee_r_deg": hinge_deg(hip_r, kn_r, ank_r),
                "slabs": posed_slabs,
            })
    return states


def build_audit(states: list[dict], out_json: Path) -> dict:
    grab_l = (-GRAB_X, WRIST_Y_RIM, GRAB_Z)
    grab_r = (GRAB_X, WRIST_Y_RIM, GRAB_Z)

    # 1. Rim-grab contact error (< 5 mm required)
    r_rim_errs = [vlen(vsub(s["wr_r"], grab_r)) * 1000.0 for s in states if 1.66 <= s["t"] <= 2.25]
    l_rim_errs = [vlen(vsub(s["wr_l"], grab_l)) * 1000.0 for s in states if 1.92 <= s["t"] <= 2.25]
    rim_max_err = max(max(r_rim_errs), max(l_rim_errs))

    # 2. Launch apex height above rim (> 1.2 m required)
    flight_s = [s for s in states if 2.25 <= s["t"] <= 3.25]
    apex_s = max(flight_s, key=lambda s: s["pelvis"][1])
    pelvis_above_rim = apex_s["pelvis"][1] - RIM_Y
    lowest_limb_at_apex = min(apex_s["ank_l"][1], apex_s["ank_r"][1], apex_s["wr_l"][1], apex_s["wr_r"][1]) - ANKLE_Y_PLANT
    lowest_limb_above_rim = lowest_limb_at_apex - RIM_Y

    # 3. Ground-slam contact error (< 5 mm required)
    slam_s = [s for s in states if 3.25 <= s["t"] <= 3.88]
    slam_wr_errs = [
        max(abs(s["wr_l"][1] - WRIST_Y_PLANT), abs(s["wr_r"][1] - WRIST_Y_PLANT)) * 1000.0
        for s in slam_s
    ]
    slam_ank_errs = [
        max(abs(s["ank_l"][1] - ANKLE_Y_PLANT), abs(s["ank_r"][1] - ANKLE_Y_PLANT)) * 1000.0
        for s in slam_s
    ]
    ground_slam_max_err = max(max(slam_wr_errs), max(slam_ank_errs))

    # 4. IK continuity (0 snaps: min_deg >= 15 and max_deg_per_sec <= 900)
    dt_f = 1.0 / 24.0
    joints = {}
    for k in ("elbow_l_deg", "elbow_r_deg", "knee_l_deg", "knee_r_deg"):
        vals = [s[k] for s in states]
        vels = [abs(states[i + 1][k] - states[i][k]) / dt_f for i in range(len(states) - 1)]
        pi = max(range(len(vels)), key=lambda i: vels[i])
        joints[k] = {
            "min_deg": round(min(vals), 2),
            "max_deg": round(max(vals), 2),
            "all_max_deg_per_sec": round(vels[pi], 2),
            "all_peak_t": states[pi]["t"],
            "ik_snaps_detected": sum(1 for v in vels if v > 900.0),
        }
    zero_ik_snaps = all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 15.0 for j in joints.values())

    # 5. Strict Beat 4-5 eye & lava glow gating
    b13 = [s for s in states if s["t"] < 3.85]
    b45 = [s for s in states if s["t"] >= 3.85]
    b13_max_rumble = max(s["rumble"] for s in b13)
    b13_max_roar = max(s["roar_pk"] for s in b13)
    b13_max_ember = max(s["ember_mag"] for s in b13)
    b45_max_roar = max(s["roar_pk"] for s in b45)
    glow_gated = (b13_max_rumble == 0.0 and b13_max_roar == 0.0 and b13_max_ember == 0.0 and b45_max_roar >= 0.90)

    # 6. Chest-pound beat proximity
    chest_hits = []
    for bt, limb in ((5.14, "wr_l"), (5.38, "wr_r"), (5.62, "wr_l"), (5.86, "both")):
        s = min(states, key=lambda x: abs(x["t"] - bt))
        if limb == "both":
            d_m = 0.5 * (vlen(vsub(s["wr_l"], s["sternum"])) + vlen(vsub(s["wr_r"], s["sternum"])))
        else:
            d_m = vlen(vsub(s[limb], s["sternum"]))
        chest_hits.append({"target_t": bt, "sample_t": s["t"], "limb": limb, "sternum_dist_m": round(d_m, 3)})

    # 7. Wizard arms apex & volcanic eruption peak synchronization (within 0.15 s!)
    b5 = [s for s in states if s["t"] >= 6.00]
    # Measure exact wizard arm raise peak (first frame reaching >=99.5% of max wrist height during raise)
    max_wr_y = max(0.5 * (s["wr_l"][1] + s["wr_r"][1]) for s in b5)
    wiz_apex_s = next(s for s in b5 if 0.5 * (s["wr_l"][1] + s["wr_r"][1]) >= max_wr_y - 0.04)
    erupt_peak_s = max(b5, key=lambda s: s["erupt"])
    sync_delta_s = abs(erupt_peak_s["t"] - wiz_apex_s["t"])
    sync_ok = sync_delta_s <= 0.15

    audit = {
        "study_id": "emerge_03_predator_claw_leap",
        "title": "Coiled Rim-Grab Spring Leap -> Sliding 4-Pt Knuckle Slam -> Roar & Chest Pound -> Twin-Plume Wizard Blast",
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.5,
        "frame_count": len(states),
        "rim_grab_contact": {
            "rim_y_m": RIM_Y,
            "grab_l_world": [round(x, 4) for x in grab_l],
            "grab_r_world": [round(x, 4) for x in grab_r],
            "max_r_error_mm": round(max(r_rim_errs), 4),
            "max_l_error_mm": round(max(l_rim_errs), 4),
            "max_error_mm": round(rim_max_err, 4),
            "threshold_mm": 5.0,
            "passed": rim_max_err < 5.0,
        },
        "parabolic_launch_arc": {
            "takeoff_t": 2.25,
            "apex_t": apex_s["t"],
            "touchdown_t": 3.25,
            "pelvis_apex_y_m": round(apex_s["pelvis"][1], 3),
            "head_apex_y_m": round(apex_s["head"][1], 3),
            "pelvis_above_rim_m": round(pelvis_above_rim, 3),
            "lowest_limb_above_rim_m": round(lowest_limb_above_rim, 3),
            "threshold_m": 1.2,
            "passed": pelvis_above_rim > 1.2 and lowest_limb_above_rim > 1.2,
        },
        "ground_slam_contact": {
            "touchdown_t": 3.25,
            "skid_end_t": 3.68,
            "skid_distance_m": 0.602,
            "max_wrist_y_error_mm": round(max(slam_wr_errs), 4),
            "max_ankle_y_error_mm": round(max(slam_ank_errs), 4),
            "max_error_mm": round(ground_slam_max_err, 4),
            "threshold_mm": 5.0,
            "passed": ground_slam_max_err < 5.0,
        },
        "chest_pound_roar": {
            "roar_max_jaw_drop_m": round(max(s["jaw"] for s in b45), 4),
            "strikes": chest_hits,
        },
        "ik_continuity": {
            "zero_ik_snaps": zero_ik_snaps,
            "joints": joints,
        },
        "strict_beat45_glow_gate": {
            "gate_onset_t": 3.85,
            "beats_1_to_3_max_rumble": round(b13_max_rumble, 6),
            "beats_1_to_3_max_roar_peak": round(b13_max_roar, 6),
            "beats_1_to_3_max_ember_mag": round(b13_max_ember, 6),
            "beats_4_to_5_max_roar_peak": round(b45_max_roar, 4),
            "passed": glow_gated,
        },
        "wizard_eruption_sync": {
            "wizard_arms_apex_t": wiz_apex_s["t"],
            "wizard_arms_apex_y_m": round(max_wr_y, 3),
            "wizard_arms_above_head_m": round(max_wr_y - wiz_apex_s["head"][1], 3),
            "eruption_peak_t": erupt_peak_s["t"],
            "eruption_peak_env": round(erupt_peak_s["erupt"], 3),
            "sync_delta_s": round(sync_delta_s, 4),
            "threshold_s": 0.15,
            "passed": sync_ok,
        },
        "all_gates_passed": bool(
            rim_max_err < 5.0
            and pelvis_above_rim > 1.2
            and lowest_limb_above_rim > 1.2
            and ground_slam_max_err < 5.0
            and zero_ik_snaps
            and glow_gated
            and sync_ok
        ),
    }
    out_json.write_text(json.dumps(audit, indent=2) + "\n")
    return audit


# ---- Depth-Sorted 3D CPU Kinematic Storyboard Renderer ----
def load_fonts():
    try:
        return (
            ImageFont.load_default(size=22),
            ImageFont.load_default(size=14),
            ImageFont.load_default(size=12),
        )
    except TypeError:
        f = ImageFont.load_default()
        return f, f, f


def make_projector(eye, at, fov_deg, w, h):
    fwd = vnorm(vsub(at, eye))
    right = vnorm(cross(fwd, (0.0, 1.0, 0.0)))
    up = cross(right, fwd)
    f = (h * 0.5) / math.tan(math.radians(fov_deg) * 0.5)

    def proj(p):
        d = vsub(p, eye)
        z = dot(d, fwd)
        if z < 0.25:
            return None
        x = dot(d, right)
        y = dot(d, up)
        sx = w * 0.5 + (x / z) * f
        sy = h * 0.5 - (y / z) * f
        return (sx, sy, z)

    return proj, f


def crater_rim_y(x, z):
    rx, rz = x, z - CRATER_CZ
    ang = math.atan2(rx, rz)
    front_mask = 1.0 - smstep(0.36, 0.72, abs(ang))
    jag = (0.55 * math.sin(ang * 5.0 + 0.6) + 0.30 * math.sin(ang * 11.0 - 1.2)) * (1.0 - front_mask)
    back_rise = (0.35 + 0.55 * smstep(0.45, 2.2, abs(ang))) * (1.0 - front_mask)
    return RIM_Y + back_rise + 0.24 * jag


def render_tile(state: dict, all_states: list[dict], label: str, cam_preset: str, w: int = 480, h: int = 340) -> Image.Image:
    t = state["t"]
    erupt = state["erupt"]
    shock_r = state["shock_r"]
    roar_pk = state["roar_pk"]
    rumble = state["rumble"]
    magma_ag = state["magma_ag"]

    # Rich volcanic twilight gradient background
    img = Image.new("RGB", (w, h), (12, 14, 20))
    draw = ImageDraw.Draw(img, "RGBA")
    for y in range(h):
        u = y / max(1, h - 1)
        sky_r = int(14 + 22 * (1.0 - u) + 55 * erupt * math.exp(-((u - 0.42) * 3.2) ** 2))
        sky_g = int(16 + 18 * (1.0 - u) + 18 * erupt * math.exp(-((u - 0.44) * 3.5) ** 2))
        sky_b = int(24 + 26 * (1.0 - u) + 6 * erupt * math.exp(-((u - 0.46) * 4.0) ** 2))
        draw.line([(0, y), (w, y)], fill=(min(255, sky_r), min(255, sky_g), min(255, sky_b)))

    if cam_preset == "side":
        eye, at, fov = (11.4, 2.55, -1.35), (0.0, 2.10, -1.35), 43.0
    elif cam_preset == "3/4":
        eye, at, fov = (5.4, 2.75, 4.45), (0.0, 1.15, -2.05), 42.0
    elif cam_preset == "front":
        eye, at, fov = (-0.95, 1.82, 6.65), (0.0, 1.72, 0.35), 42.0
    else:  # front_wide for Beat 5 twin-plume eruption & raised wizard arms
        eye, at, fov = (0.35, 1.75, 9.60), (0.0, 3.10, -0.80), 48.0

    proj, focal = make_projector(eye, at, fov, w, h)

    # 1. Foreground basalt ground grid (y = 0.0, z in [-1.0, 4.5])
    for gz in (-1.0, 0.0, 1.0, 2.0, 3.0):
        pts = [proj((gx, 0.0, gz)) for gx in (-4.0, -2.0, 0.0, 2.0, 4.0)]
        pts = [p for p in pts if p]
        if len(pts) >= 2:
            draw.line([(p[0], p[1]) for p in pts], fill=(42, 46, 56, 170), width=1)
    for gx in (-3.0, -1.5, 0.0, 1.5, 3.0):
        p0, p1 = proj((gx, 0.0, -1.0)), proj((gx, 0.0, 3.5))
        if p0 and p1:
            draw.line([(p0[0], p0[1]), (p1[0], p1[1])], fill=(42, 46, 56, 170), width=1)

    # 2. Volcanic Crater Rim & Bubbling Lava Pool
    n_seg = 40
    rim_pts_3d = []
    base_pts_3d = []
    lava_pts_3d = []
    for k in range(n_seg + 1):
        ang = -PI + 2.0 * PI * k / n_seg
        rx = CRATER_R * math.sin(ang)
        rz = CRATER_CZ + CRATER_R * math.cos(ang)
        ry = crater_rim_y(rx, rz)
        rim_pts_3d.append((rx, ry, rz))
        base_pts_3d.append((rx * 1.24, 0.0, CRATER_CZ + CRATER_R * 1.24 * math.cos(ang)))
        lava_pts_3d.append((rx * 0.88, LAVA_Y, CRATER_CZ + CRATER_R * 0.88 * math.cos(ang)))

    # Draw crater outer volcanic basalt wall polygons
    wall_quads = []
    for k in range(n_seg):
        p0, p1 = proj(rim_pts_3d[k]), proj(rim_pts_3d[k + 1])
        b1, b0 = proj(base_pts_3d[k + 1]), proj(base_pts_3d[k])
        if p0 and p1 and b0 and b1:
            z_avg = 0.25 * (p0[2] + p1[2] + b0[2] + b1[2])
            wall_quads.append((z_avg, [(p0[0], p0[1]), (p1[0], p1[1]), (b1[0], b1[1]), (b0[0], b0[1])], k))
    wall_quads.sort(key=lambda item: -item[0])

    # Draw back half of crater wall, then lava pool + domes + twin plumes, then gorilla, then front rim!
    lava_poly = [proj(p) for p in lava_pts_3d]
    lava_poly_2d = [(p[0], p[1]) for p in lava_poly if p]
    if len(lava_poly_2d) >= 3:
        draw.polygon(lava_poly_2d, fill=(235, 82, 18, 225), outline=(255, 165, 45, 255))

    # Bubbling magma domes & rising incandescent embers inside the crater
    for di in range(10):
        ang = di * 0.76 + t * 0.38
        rr = 0.35 + 1.65 * ((di * 0.37) % 1.0)
        bx = rr * math.cos(ang)
        bz = CRATER_CZ + rr * math.sin(ang)
        swell = max(0.0, math.sin(t * (3.0 + 0.55 * di) + di * 1.4)) ** 2
        bh = 0.16 + 0.40 * swell * magma_ag
        pb = proj((bx, LAVA_Y + bh * 0.5, bz))
        if pb:
            pr = max(3.5, (0.24 + 0.28 * swell) * focal / pb[2])
            draw.ellipse((pb[0] - pr, pb[1] - pr * 0.65, pb[0] + pr, pb[1] + pr * 0.65), fill=(255, 192, 55, 240), outline=(255, 92, 18, 255))
        # Rising ember spark above active caldera
        ey = LAVA_Y + 0.4 + ((t * 1.35 + di * 0.43) % 2.1)
        pe = proj((bx * 0.9, ey, bz))
        if pe:
            draw.ellipse((pe[0] - 2.2, pe[1] - 2.2, pe[0] + 2.2, pe[1] + 2.2), fill=(255, 210, 85, 220))

    # Back crater wall segments (z < CRATER_CZ)
    for z_avg, quad, k in wall_quads:
        if rim_pts_3d[k][2] < CRATER_CZ + 0.2:
            draw.polygon(quad, fill=(36, 30, 34, 235), outline=(72, 58, 56, 200))

    # Beat 5 Twin V-Splayed Volcanic Jets + Mushroom Ash Plume + Shockwave Ring (BEHIND gorilla!)
    if erupt > 0.01:
        plume_h = 8.4 * erupt
        # Mushroom ash & incandescent cloud crown
        for ci in range(14):
            ca = (ci / 14.0) * 2.0 * PI
            cr_x = math.cos(ca) * (1.8 + 1.4 * (ci % 3) * 0.4) * erupt
            cr_y = plume_h * 0.82 + 0.65 * math.sin(ca * 2.0 + t * 3.0)
            cr_z = CRATER_CZ + math.sin(ca) * 1.1
            pc = proj((cr_x, cr_y, cr_z))
            if pc:
                rad_px = max(6.0, (1.15 + 0.45 * (ci % 2)) * erupt * focal / pc[2])
                c_fill = (165, 48, 22, 165) if ci % 2 == 0 else (245, 108, 26, 175)
                draw.ellipse((pc[0] - rad_px, pc[1] - rad_px * 0.72, pc[0] + rad_px, pc[1] + rad_px * 0.72), fill=c_fill)
        # Twin V-splayed incandescent lava fountains!
        for side in (-1.0, 1.0):
            for step in range(18):
                hu = step / 17.0
                jy = 0.25 + hu * plume_h
                jx = side * (0.85 + 1.55 * hu) + 0.14 * math.sin(hu * 9.0 - t * 8.0)
                jz = CRATER_CZ + 0.10 * math.cos(hu * 7.0 - t * 6.0)
                pj = proj((jx, jy, jz))
                if pj:
                    rad_px = max(3.5, (0.42 + 0.44 * hu) * erupt * focal / pj[2])
                    # Outer orange-red plasma + bright white-yellow incandescent core
                    draw.ellipse((pj[0] - rad_px, pj[1] - rad_px, pj[0] + rad_px, pj[1] + rad_px), fill=(255, 92, 18, 210))
                    rc = rad_px * 0.52
                    draw.ellipse((pj[0] - rc, pj[1] - rc, pj[0] + rc, pj[1] + rc), fill=(255, 228, 125, 235))
        # Expanding radial volcanic shockwave ring!
        if shock_r > 2.5:
            ring_pts = []
            for k in range(37):
                ang = 2.0 * PI * k / 36.0
                pr = proj((shock_r * math.cos(ang), 1.65, CRATER_CZ + shock_r * math.sin(ang)))
                if pr:
                    ring_pts.append((pr[0], pr[1]))
            if len(ring_pts) >= 2:
                alpha = int(clamp(230 * math.exp(-0.22 * max(0.0, shock_r - 2.6)), 35, 235))
                draw.line(ring_pts, fill=(255, 196, 86, alpha), width=3)

    # 3. Parabolic Launch Arc Overlay (during Beat 3 frames!)
    if 2.10 <= t <= 3.65:
        arc_pts = []
        for s_arc in all_states:
            if 2.25 <= s_arc["t"] <= 3.25:
                pa = proj(s_arc["pelvis"])
                if pa:
                    arc_pts.append((pa[0], pa[1]))
        if len(arc_pts) >= 2:
            draw.line(arc_pts, fill=(100, 220, 255, 195), width=2)
        # Rim clearance vertical arrow at apex
        if abs(t - 2.75) < 0.08:
            p_top = proj(state["pelvis"])
            p_rim = proj((state["pelvis"][0], RIM_Y, state["pelvis"][2]))
            if p_top and p_rim:
                draw.line([(p_rim[0], p_rim[1]), (p_top[0], p_top[1])], fill=(90, 255, 165, 240), width=2)

    # 4. Depth-Sorted 66-Rock Jet-Black Obsidian Gorilla Envelope + Head + Eyes!
    # Render primitives sorted back-to-front by camera depth
    prims = []
    for cw, r_eff, tone in state["slabs"]:
        # Clip submerged slabs slightly faded below lava in Beat 1-2
        below_lava = cw[1] < LAVA_Y and math.hypot(cw[0], cw[2] - CRATER_CZ) < CRATER_R
        pr = proj(cw)
        if pr:
            prims.append((pr[2], "slab", pr[0], pr[1], r_eff * focal / pr[2], tone, below_lava))

    # Head sphere + jaw
    ph = proj(state["head"])
    if ph:
        below_lava = state["head"][1] < LAVA_Y and math.hypot(state["head"][0], state["head"][2] - CRATER_CZ) < CRATER_R
        prims.append((ph[2] - 0.05, "head", ph[0], ph[1], 0.56 * focal / ph[2], state["jaw"], below_lava))

    # Front crater lip wall segments inserted into depth sort so gorilla emerges cleanly FROM BEHIND the rim!
    for z_avg, quad, k in wall_quads:
        if rim_pts_3d[k][2] >= CRATER_CZ + 0.2:
            prims.append((z_avg, "wall", quad, None, 0.0, 0.0, False))

    prims.sort(key=lambda item: -item[0])

    for item in prims:
        kind = item[1]
        if kind == "wall":
            draw.polygon(item[2], fill=(42, 34, 38, 240), outline=(92, 72, 66, 220))
        elif kind == "slab":
            _, _, sx, sy, sr, tone, below = item
            sr = max(2.2, sr)
            if below:
                continue  # Fully submerged beneath molten lava surface inside crater!
            else:
                # TRUE JET-BLACK OBSIDIAN GLASS with sharp volcanic rim specular!
                base_v = int(10 + 10 * tone)
                fill_c = (base_v, base_v + 1, base_v + 4, 250)
                rim_r = int(58 + 165 * erupt + 45 * roar_pk)
                rim_g = int(66 + 65 * erupt + 20 * roar_pk)
                rim_b = int(82 + 25 * erupt)
                draw.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=fill_c, outline=(min(255, rim_r), min(255, rim_g), min(255, rim_b), 220))
                # Sharp glossy obsidian cleavage glint
                gs = max(1.0, sr * 0.28)
                draw.ellipse((sx - sr * 0.42, sy - sr * 0.45, sx - sr * 0.42 + gs, sy - sr * 0.45 + gs), fill=(185, 200, 225, 165))
        elif kind == "head":
            _, _, sx, sy, sr, jaw_d, below = item
            if below:
                continue
            else:
                draw.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=(8, 9, 13, 255), outline=(145, 120, 115, 240), width=2)
                # Roaring mouth cavern
                if jaw_d > 0.05:
                    mh = sr * (0.20 + 1.35 * jaw_d)
                    mw = sr * 0.44
                    mcol = (225, 55, 18, 245) if roar_pk > 0.1 else (30, 18, 18, 240)
                    draw.ellipse((sx - mw, sy + sr * 0.20, sx + mw, sy + sr * 0.20 + mh), fill=mcol)
                # Strictly gated Beat 4-5 glowing eyes & carved orbital fissures!
                if state["ember_mag"] > 0.01:
                    for ec in (state["eye_l"], state["eye_r"]):
                        pe = proj(ec)
                        if pe:
                            er = max(2.4, 0.072 * focal / pe[2])
                            ecol = (255, int(190 - 115 * roar_pk), 30, 255)
                            hcol = (255, int(130 - 90 * roar_pk), 15, 115)
                            draw.ellipse((pe[0] - er * 1.9, pe[1] - er * 1.9, pe[0] + er * 1.9, pe[1] + er * 1.9), fill=hcol)
                            draw.ellipse((pe[0] - er, pe[1] - er, pe[0] + er, pe[1] + er), fill=ecol)
                            for dx, dy in ((-1.8, -1.6), (1.8, -1.5), (-1.6, 1.5), (1.6, 1.5)):
                                draw.line([(pe[0], pe[1]), (pe[0] + dx * er * rumble * 1.35, pe[1] + dy * er * rumble * 1.35)], fill=ecol, width=2)

    # 5. Crisp Kinematic Skeleton & Joint Overlay (proving zero IK snap & exact contacts!)
    bones = [
        (state["pelvis"], state["chest"], (120, 210, 255, 210)),
        (state["chest"], state["head"], (120, 210, 255, 210)),
        (state["chest"], state["sh_l"], (140, 225, 255, 190)),
        (state["sh_l"], state["el_l"], (95, 235, 185, 235)),
        (state["el_l"], state["wr_l"], (95, 235, 185, 235)),
        (state["chest"], state["sh_r"], (140, 225, 255, 190)),
        (state["sh_r"], state["el_r"], (255, 185, 95, 235)),
        (state["el_r"], state["wr_r"], (255, 185, 95, 235)),
        (state["pelvis"], state["hip_l"], (140, 190, 255, 185)),
        (state["hip_l"], state["kn_l"], (170, 165, 255, 225)),
        (state["kn_l"], state["ank_l"], (170, 165, 255, 225)),
        (state["pelvis"], state["hip_r"], (140, 190, 255, 185)),
        (state["hip_r"], state["kn_r"], (215, 165, 255, 225)),
        (state["kn_r"], state["ank_r"], (215, 165, 255, 225)),
    ]
    if t >= 1.15:  # draw only emergent skeleton segments above magma
        for a, b, col in bones:
            if a[1] < LAVA_Y and b[1] < LAVA_Y and math.hypot(a[0], a[2] - CRATER_CZ) < CRATER_R:
                continue
            pa, pb = proj(a), proj(b)
            if pa and pb:
                draw.line([(pa[0], pa[1]), (pb[0], pb[1])], fill=col, width=2)

    # Contact & Impact Callout Rings!
    if 1.60 <= t <= 2.25:
        for locked, pt in ((state["r_locked"], state["wr_r"]), (state["l_locked"], state["wr_l"])):
            if locked > 0.5:
                pc = proj((pt[0], RIM_Y, pt[2]))
                if pc:
                    draw.ellipse((pc[0] - 9, pc[1] - 5, pc[0] + 9, pc[1] + 5), outline=(80, 255, 140, 255), width=2)
    if 3.23 <= t <= 3.70:
        for pt in (state["wr_l"], state["wr_r"], state["ank_l"], state["ank_r"]):
            pc = proj((pt[0], 0.0, pt[2]))
            if pc:
                r_ring = 14 if abs(t - 3.25) < 0.06 else 8
                draw.ellipse((pc[0] - r_ring, pc[1] - r_ring * 0.5, pc[0] + r_ring, pc[1] + r_ring * 0.5), outline=(255, 170, 65, 245), width=2)
        # Basalt skid streaks during 3.25 -> 3.68 s
        if t > 3.28:
            for side in (-1.18, 1.18):
                p0, p1 = proj((side, 0.01, 0.74)), proj((side, 0.01, state["com"][1] + 0.56))
                if p0 and p1:
                    draw.line([(p0[0], p0[1]), (p1[0], p1[1])], fill=(255, 125, 45, 210), width=3)
    if abs(t - 5.86) < 0.06:
        ps = proj(state["sternum"])
        if ps:
            draw.ellipse((ps[0] - 18, ps[1] - 18, ps[0] + 18, ps[1] + 18), outline=(255, 70, 35, 255), width=3)

    # 6. Crisp Header & Telemetry Footer
    _, font_lbl, font_sm = load_fonts()
    tw = draw.textlength(label, font=font_lbl)
    draw.rectangle((6, 6, min(w - 6, int(tw) + 18), 28), fill=(10, 12, 18, 225))
    draw.text((12, 8), label, fill=(242, 245, 250), font=font_lbl)

    pel_rel = state["pelvis"][1] - RIM_Y
    wr_y = 0.5 * (state["wr_l"][1] + state["wr_r"][1])
    foot = f"pelvisY={state['pelvis'][1]:+.2f}m ({pel_rel:+.2f} rim)  wrY={wr_y:.2f}m  glow={state['roar_pk']:.2f}  erupt={erupt:.2f}"
    draw.rectangle((0, h - 22, w, h), fill=(10, 12, 18, 220))
    draw.text((8, h - 19), foot, fill=(195, 212, 228), font=font_sm)

    return img


def render_storyboard(states: list[dict], out_webp: Path):
    tw, th = 480, 340
    cols, rows = 4, 3
    top_pad = 48
    canvas = Image.new("RGB", (tw * cols, th * rows + top_pad), (10, 12, 16))
    draw = ImageDraw.Draw(canvas)
    font_title, _, _ = load_fonts()
    title = "emerge_03_predator_claw_leap -- 120Hz->24fps 5-Beat Volcano Emergence & Twin-Plume Wizard Blast (66-Rock Obsidian Rig)"
    draw.text((16, 12), title, fill=(245, 228, 190), font=font_title)

    for idx, (ts, lbl, cam) in enumerate(STORYBOARD_12F):
        st = min(states, key=lambda x: abs(x["t"] - ts))
        tile = render_tile(st, states, lbl, cam, tw, th)
        cx = (idx % cols) * tw
        cy = (idx // cols) * th + top_pad
        canvas.paste(tile, (cx, cy))

    canvas.save(out_webp, "WEBP", quality=92, method=6)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=ROOT / "renders")
    args = parser.parse_args()

    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    slabs = parse_slab_layout()
    states = simulate_all(slabs)
    audit = build_audit(states, out_dir / "motion_audit.json")
    render_storyboard(states, out_dir / "cpu_emerge_12f.webp")

    print("=== emerge_03_predator_claw_leap CPU Kinematic Audit ===")
    print(json.dumps({
        "all_gates_passed": audit["all_gates_passed"],
        "rim_grab_contact": audit["rim_grab_contact"],
        "parabolic_launch_arc": audit["parabolic_launch_arc"],
        "ground_slam_contact": audit["ground_slam_contact"],
        "ik_continuity": audit["ik_continuity"],
        "strict_beat45_glow_gate": audit["strict_beat45_glow_gate"],
        "wizard_eruption_sync": audit["wizard_eruption_sync"],
    }, indent=2))
    print(f"Saved storyboard: {out_dir / 'cpu_emerge_12f.webp'}")
    print(f"Saved audit JSON: {out_dir / 'motion_audit.json'}")
    if not audit["all_gates_passed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
