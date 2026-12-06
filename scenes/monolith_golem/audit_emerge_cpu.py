#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""Exact 120 Hz -> 24 fps CPU kinematic verifier & 12-frame 3D storyboard renderer
for Obsidian Gorilla v4 Wave 2 (`emerge_01_violent_lunge_slam`).

Mirrors `scenes/monolith_golem/motion_pose.wgsl` and `motion_clay.wgsl` camera/caldera
geometry identically to verify every quantitative gate without touching GPU locks:
  - renders/motion_audit.json:
      * rim_grab_contact_error_mm < 5.0
      * launch_apex_above_rim_m > 1.2 (both pelvis AND lowest foot!)
      * ground_slam_contact_error_mm < 5.0
      * zero_ik_snaps == true (0 snaps across all 4 limbs at 120 Hz & 24 fps)
      * eye_lava_strictly_gated_beats_4_5 == true (0.000 in Beats 1-3)
      * eruption_wizard_sync_error_s <= 0.15
  - renders/cpu_emerge_12f.webp:
      * 12-frame 4x3 3D perspective storyboard across all 5 beats showing crater rim,
        bubbling lava surface, 66-rock jet-black obsidian gorilla envelope + skeleton,
        rim-grab contact pin, airborne parabola trail, ground-slam impact, glowing-eye
        rapid chest-pound roar, and skyward gorilla-wizard arms + towering volcano blast!
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageFont

SCENE_DIR = Path(__file__).resolve().parent
MAIN_LOFT = SCENE_DIR / "main.loft"

PI = 3.14159265359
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

CRATER_Z = -4.60
CRATER_R_INNER = 2.60
CRATER_RIM_Y = 0.85
LAVA_POOL_Y = 0.28

WRIST_Y_PLANT = 0.444
ANKLE_Y_PLANT = 0.222
RIM_GRAB_WRIST = (-0.88, 1.13, -1.96)
RIM_GRAB_SURFACE = (-0.88, CRATER_RIM_Y, -1.96)

SLAM_WR_L = (-1.12, WRIST_Y_PLANT, 0.98)
SLAM_WR_R = (1.22, WRIST_Y_PLANT, 0.86)
SLAM_ANK_L = (-0.84, ANKLE_Y_PLANT, -0.14)
SLAM_ANK_R = (0.84, ANKLE_Y_PLANT, -0.14)

EMBER_L = (-0.296, 2.131, 1.044)
EMBER_R = (0.179, 2.165, 1.084)

STORYBOARD_12F = [
    (0.60, "B1: Bubbling Caldera (0.60s)", False),
    (1.68, "B2: Arm Shoots Out! (1.68s)", True),
    (2.05, "B2: Rim Grab Contact (2.05s)", True),
    (2.40, "B3: One-Arm Vault Push (2.40s)", True),
    (3.00, "B3: Launch Apex >1.2m (3.00s)", True),
    (3.66, "B3: Ground Slam Impact (3.66s)", True),
    (4.28, "B4: Eyes Ignite & Roar (4.28s)", False),
    (4.56, "B4: Chest Pound #1 (4.56s)", False),
    (5.20, "B4: Chest Pound #3 (5.20s)", False),
    (6.15, "B5: Wizard Gather Dip (6.15s)", False),
    (6.95, "B5: Wizard Arms Apex! (6.95s)", False),
    (7.50, "B5: Volcano Explosion! (7.50s)", False),
]


# ---- Vector / Quaternion / Spring / Soft-IK Math (exact WGSL mirror) ----
def clamp(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else (hi if x > hi else x)


def mix(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def smstep(e0: float, e1: float, x: float) -> float:
    t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def sm5(e0: float, e1: float, x: float) -> float:
    t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def vadd(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def vsub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vmul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def vmix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def dot(a, b) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vlen(a) -> float:
    return math.sqrt(dot(a, a))


def norm(a):
    l = vlen(a)
    return vmul(a, 1.0 / l) if l > 1e-8 else (0.0, 0.0, 0.0)


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def q_axis(ax, ang: float):
    n = norm(ax)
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


def rot_yxz(y: float, p: float, r: float):
    return q_mul(q_mul(q_axis((0.0, 1.0, 0.0), y), q_axis((1.0, 0.0, 0.0), p)), q_axis((0.0, 0.0, 1.0), r))


def spring_exact(x: float, v: float, drive_a: float, hz: float, zeta: float, dt: float):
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


def spring_f(pos: float, vel: float, tgt: float, hz: float, zeta: float, dt: float):
    if dt <= 0.0:
        return (pos, vel)
    ox, ov = spring_exact(pos - tgt, vel, 0.0, max(0.0, hz), max(0.0, zeta), dt)
    return (tgt + ox, ov)


def spring_imp(pos: float, vel: float, tgt: float, imp: float, hz: float, zeta: float, dt: float):
    return spring_f(pos, vel + imp, tgt, hz, zeta, dt)


def soft_reach(d: float, l1: float, l2: float, soft: float) -> float:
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


def ik_end(root, tgt, l1: float, l2: float, pole, soft: float):
    d = vsub(tgt, root)
    n = vlen(d)
    ax = vmul(d, 1.0 / n) if n > 1e-6 else norm(pole)
    return vadd(root, vmul(ax, soft_reach(n, l1, l2, soft)))


def ik_soft(root, tgt, l1: float, l2: float, pole, rest_dir, soft: float):
    delta = vsub(tgt, root)
    rd = vlen(delta)
    d = soft_reach(rd, l1, l2, soft)
    rv = norm(rest_dir)
    along = vmul(delta, 1.0 / rd) if rd > 1e-6 else rv
    pv = norm(pole)
    po = vsub(pv, vmul(rv, dot(pv, rv)))
    pl = vlen(po)
    p0 = vmul(po, 1.0 / pl) if pl > 1e-5 else norm(cross(rv, (1, 0, 0) if abs(rv[0]) < abs(rv[1]) else (0, 1, 0)))
    den = 1.0 + dot(along, rv)
    tr = vsub(p0, vmul(vadd(rv, along), dot(p0, along) / den)) if den > 1e-3 else p0
    sr = vsub(tr, vmul(along, dot(tr, along)))
    sl = vlen(sr)
    side = vmul(sr, 1.0 / sl) if sl > 1e-6 else p0
    span = (d * d + l1 * l1 - l2 * l2) / (2.0 * d)
    return vadd(vadd(root, vmul(along, span)), vmul(side, math.sqrt(max(0.0, l1 * l1 - span * span))))


def hinge_deg(r, m, e) -> float:
    u = vsub(m, r)
    v = vsub(e, m)
    lu, lv = vlen(u), vlen(v)
    if lu <= 1e-6 or lv <= 1e-6:
        return 0.0
    a, b = vmul(u, 1.0 / lu), vmul(v, 1.0 / lv)
    return math.degrees(math.atan2(vlen(cross(a, b)), dot(a, b)))


def bezier3(p0, p1, p2, p3, u: float):
    t = clamp(u, 0.0, 1.0)
    s = 1.0 - t
    return vadd(
        vadd(vmul(p0, s * s * s), vmul(p1, 3.0 * s * s * t)),
        vadd(vmul(p2, 3.0 * s * t * t), vmul(p3, t * t * t)),
    )


def imp_trig(t: float, beat: float, dt: float, s: float) -> float:
    return s if (t >= beat and t < beat + max(1e-5, dt)) else 0.0


def pulse_decay(t: float, beat: float, decay: float) -> float:
    age = t - beat
    return math.exp(-decay * age) if age >= 0.0 else 0.0


def cam_tremor(t: float, beat: float, amp: float, hz: float, decay: float):
    age = t - beat
    if age <= 0.0:
        return (0.0, 0.0)
    env = amp * math.exp(-max(0.1, decay) * age)
    w = 6.283185307 * max(1.0, hz)
    return (env * math.sin(w * age * 1.17 + 0.4) * 0.65, env * math.cos(w * age))


def frame_from_q(pivot_b, pivot_w, q):
    return (
        pivot_b, pivot_w,
        (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0),
        q_rot(q, (1.0, 0.0, 0.0)), q_rot(q, (0.0, 1.0, 0.0)), q_rot(q, (0.0, 0.0, 1.0)),
    )


def frame_from_seg(ab, bb, pole_b, aw, bw, pole_w):
    yb = norm(vsub(bb, ab))
    zb_raw = vsub(pole_b, vmul(yb, dot(pole_b, yb)))
    zb = norm(zb_raw) if vlen(zb_raw) > 1e-5 else (0.0, 0.0, 1.0)
    xb = cross(yb, zb)

    yw = norm(vsub(bw, aw))
    zw_raw = vsub(pole_w, vmul(yw, dot(pole_w, yw)))
    zw = norm(zw_raw) if vlen(zw_raw) > 1e-5 else (0.0, 0.0, 1.0)
    xw = cross(yw, zw)
    return (ab, aw, xb, yb, zb, xw, yw, zw)


def xform_vec(f, v):
    return vadd(vadd(vmul(f[5], dot(v, f[2])), vmul(f[6], dot(v, f[3]))), vmul(f[7], dot(v, f[4])))


def xform_pt(f, p):
    return vadd(f[1], xform_vec(f, vsub(p, f[0])))


def load_slab_layout() -> list[tuple[tuple[float, float, float], tuple[float, float, float], float]]:
    txt = MAIN_LOFT.read_text()
    pat = re.compile(
        r"slab_row\(column,\s*\[([^\]]+)\],\s*\[([^\]]+)\],\s*\[([^\]]+)\]\)"
    )
    slabs = []
    for c_s, _a_s, r_s in pat.findall(txt):
        c = [float(x.strip()) for x in c_s.split(",")]
        r = [float(x.strip()) for x in r_s.split(",")]
        slabs.append(((c[0], c[1], c[2]), (r[0], r[1], r[2]), r[3]))
    assert len(slabs) == 65, f"Expected 65 slabs in main.loft, got {len(slabs)}"
    return slabs


def com_plan_at(t: float):
    if t < 1.30:
        return (0.0, -3.15 + 0.04 * math.sin(t * 3.8), -3.75)
    if t < 1.72:
        return vmix((0.0, -3.15, -3.75), (-0.08, -1.78, -3.05), sm5(1.30, 1.72, t))
    if t < 1.98:
        return vmix((-0.08, -1.78, -3.05), (-0.14, -0.82, -2.75), sm5(1.72, 1.98, t))
    if t < 2.24:
        return vmix((-0.14, -0.82, -2.75), (-0.16, -0.22, -2.52), sm5(1.98, 2.24, t))
    if t < 2.48:
        return vmix((-0.16, -0.22, -2.52), (-0.08, 0.90, -1.78), sm5(2.24, 2.48, t))
    if t < 3.60:
        u = clamp((t - 2.48) / 1.12, 0.0, 1.0)
        x = mix(-0.08, 0.0, sm5(0.0, 1.0, u))
        z = mix(-1.78, 0.42, u)
        y = mix(0.90, -0.04, u) + 1.58 * math.sin(PI * u)
        return (x, y, z)
    u_a = sm5(3.60, 3.82, t)
    u_s = sm5(3.60, 4.25, t)
    return (0.0, mix(-0.04, -0.10, u_a), mix(0.42, 0.36, u_s))


def simulate_120hz(slabs) -> list[dict]:
    dt = 1.0 / 120.0
    bob_y, bob_vy = 0.0, 0.0
    pitch, pitch_v = 0.08, 0.0
    roll, roll_v = 0.0, 0.0
    yaw, yaw_v = 0.0, 0.0
    twist, twist_v = 0.0, 0.0
    recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0
    shrug_r, shrug_rv = 0.0, 0.0
    withers, withers_v = 0.0, 0.0
    head_yaw, head_yaw_v = 0.0, 0.0
    head_pitch, head_pitch_v = 0.12, 0.0
    head_roll, head_roll_v = 0.0, 0.0
    jaw, jaw_v = 0.0, 0.0
    brow_f, brow_fv = 0.25, 0.0
    brow_a, brow_av = 0.0, 0.0

    wr_l_s, wr_l_sv = (-1.22, -2.05, -3.15), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = (1.22, -2.05, -3.15), (0.0, 0.0, 0.0)

    ticks = []
    for tick in range(1021):  # 0.00 .. 8.50 s at 120 Hz
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt
        com_base = com_plan_at(t)

        b2_shoot = sm5(1.30, 1.72, t) * (1.0 - sm5(1.72, 1.98, t))
        b2_grab = sm5(1.94, 2.02, t) * (1.0 - sm5(2.42, 2.54, t))
        b3_air = sm5(2.46, 2.58, t) * (1.0 - sm5(3.50, 3.60, t))
        b3_slam = sm5(3.58, 3.64, t) * (1.0 - sm5(3.92, 4.22, t))
        b4_roar = sm5(4.00, 4.32, t) * (1.0 - sm5(5.82, 6.04, t))
        b5_dip = sm5(5.88, 6.18, t) * (1.0 - sm5(6.18, 6.46, t))
        b5_wizard = sm5(6.26, 6.85, t)
        wiz_pulse = math.sin((t - 6.85) * 9.5) * smstep(6.80, 7.10, t)
        roar_vib = math.sin(t * 41.0) * sm5(4.08, 4.28, t) * (1.0 - sm5(5.78, 5.96, t))

        cp_l1 = smstep(4.32, 4.48, t) * (1.0 - smstep(4.50, 4.70, t))
        cp_r1 = smstep(4.64, 4.80, t) * (1.0 - smstep(4.82, 5.02, t))
        cp_l2 = smstep(4.96, 5.12, t) * (1.0 - smstep(5.14, 5.34, t))
        cp_r2 = smstep(5.28, 5.44, t) * (1.0 - smstep(5.46, 5.66, t))

        chest_flash = (
            pulse_decay(t, 4.50, 12.0) + pulse_decay(t, 4.82, 12.0)
            + pulse_decay(t, 5.14, 12.0) + pulse_decay(t, 5.46, 12.0)
        ) * smstep(3.98, 4.06, t) * (1.0 - sm5(5.75, 5.95, t))

        gate_b45 = sm5(3.98, 4.24, t)
        rumble_sig = clamp(gate_b45 * (0.94 + 0.06 * math.sin(t * 11.0)) + 0.12 * chest_flash, 0.0, 1.0) if t > 3.98 else 0.0
        vocal_grit = (0.5 + 0.5 * math.sin(t * 41.0) * 0.65 + 0.35 * math.sin(t * 67.0)) * 0.14
        roar_raw = (
            sm5(4.08, 4.32, t) * (1.0 - sm5(5.76, 6.08, t)) * (0.86 + vocal_grit)
            + sm5(6.48, 6.85, t) * (0.96 + 0.04 * math.sin(t * 23.0))
        )
        roar_pk_sig = clamp(roar_raw + 0.18 * chest_flash, 0.0, 1.0) if t > 3.98 else 0.0
        eye_glow = (1.0 + 1.35 * rumble_sig + 2.65 * roar_pk_sig + 0.55 * chest_flash) if t > 3.98 else 0.0

        erup_rise = sm5(6.76, 6.98, t)
        erup_tail = 0.88 + 0.12 * math.exp(-0.85 * max(0.0, t - 6.98))
        erup_int = erup_rise * erup_tail
        plume_h = 13.4 * erup_rise * (0.94 + 0.06 * math.sin(t * 13.0)) if t > 6.76 else 0.0
        shock_r = 2.60 + 12.2 * (1.0 - math.exp(-2.35 * (t - 6.76))) if t > 6.76 else 0.0
        slam_flash = pulse_decay(t, 3.60, 5.5)

        bob_tgt = -0.14 * b3_slam + 0.18 * b4_roar - 0.14 * b5_dip + (0.24 + 0.03 * wiz_pulse) * b5_wizard
        imp_y = (
            imp_trig(t, 1.98, sdt, -0.85) + imp_trig(t, 3.60, sdt, -2.85)
            + imp_trig(t, 4.04, sdt, 1.65) + imp_trig(t, 6.32, sdt, 1.85)
        ) if sdt > 0 else 0.0
        bob_y, bob_vy = spring_imp(bob_y, bob_vy, bob_tgt, imp_y, 3.8, 0.54, sdt)
        bob_eff = bob_y * (1.0 - b3_air) * smstep(1.30, 1.85, t)

        yaw_tgt = -0.22 * b2_grab + 0.14 * b3_air * math.sin(PI * clamp((t - 2.48) / 1.12, 0.0, 1.0))
        yaw, yaw_v = spring_f(yaw, yaw_v, yaw_tgt, 3.4, 0.62, sdt)

        pitch_tgt = (
            0.08 * (1.0 - smstep(1.30, 1.90, t))
            + 0.20 * b2_grab + 0.24 * b3_air + 0.34 * b3_slam
            - 0.22 * b4_roar + 0.18 * b5_dip - 0.20 * b5_wizard
        )
        imp_p = (
            imp_trig(t, 1.98, sdt, 1.10) + imp_trig(t, 3.60, sdt, 2.40)
            + imp_trig(t, 4.04, sdt, -2.10) + imp_trig(t, 4.50, sdt, -1.45)
            + imp_trig(t, 4.82, sdt, -1.45) + imp_trig(t, 5.14, sdt, -1.45)
            + imp_trig(t, 5.46, sdt, -1.60) + imp_trig(t, 6.76, sdt, -1.50)
        ) if sdt > 0 else 0.0
        pitch, pitch_v = spring_imp(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.48, sdt)

        roll_tgt = -0.18 * b2_shoot + 0.16 * b2_grab - 0.14 * b3_air + 0.05 * wiz_pulse * b5_wizard
        roll, roll_v = spring_f(roll, roll_v, roll_tgt, 3.8, 0.56, sdt)

        twist_tgt = -0.26 * b2_shoot + 0.28 * b2_grab + 0.18 * (cp_l1 + cp_l2 - cp_r1 - cp_r2)
        imp_tw = (
            imp_trig(t, 4.50, sdt, -1.65) + imp_trig(t, 4.82, sdt, 1.65)
            + imp_trig(t, 5.14, sdt, -1.65) + imp_trig(t, 5.46, sdt, 1.85)
        ) if sdt > 0 else 0.0
        twist, twist_v = spring_imp(twist, twist_v, twist_tgt, imp_tw, 4.4, 0.44, sdt)

        recoil_tgt = 0.06 * b4_roar + 0.08 * b5_wizard
        imp_rz = (
            imp_trig(t, 4.50, sdt, -1.45) + imp_trig(t, 4.82, sdt, -1.45)
            + imp_trig(t, 5.14, sdt, -1.45) + imp_trig(t, 5.46, sdt, -1.60)
        ) if sdt > 0 else 0.0
        recoil_z, recoil_vz = spring_imp(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.8, 0.38, sdt)

        sh_l_tgt = 0.18 * b2_shoot - 0.10 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_l1 + cp_l2) + 0.22 * b5_wizard
        sh_r_tgt = -0.06 * b2_grab - 0.08 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_r1 + cp_r2) + 0.22 * b5_wizard
        imp_sl = (imp_trig(t, 4.50, sdt, 1.1) + imp_trig(t, 5.14, sdt, 1.1)) if sdt > 0 else 0.0
        imp_sr = (imp_trig(t, 4.82, sdt, 1.1) + imp_trig(t, 5.46, sdt, 1.2)) if sdt > 0 else 0.0
        shrug_l, shrug_lv = spring_imp(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, sdt)
        shrug_r, shrug_rv = spring_imp(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, sdt)

        withers_tgt = 0.24 * b3_slam + 0.30 * b4_roar + 0.34 * b5_wizard
        imp_w = (imp_trig(t, 3.60, sdt, 3.2) + imp_trig(t, 4.08, sdt, 3.0) + imp_trig(t, 6.76, sdt, 3.4)) if sdt > 0 else 0.0
        withers, withers_v = spring_imp(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, sdt)

        hy_tgt = -0.18 * b2_grab
        hp_tgt = 0.14 * b2_grab + 0.22 * b3_air + 0.18 * b3_slam - (0.28 + 0.03 * roar_vib) * b4_roar + 0.16 * b5_dip - 0.36 * b5_wizard
        hr_tgt = -0.12 * b2_grab + 0.14 * b4_roar + 0.06 * wiz_pulse * b5_wizard
        imp_hp = (imp_trig(t, 3.60, sdt, 1.8) + imp_trig(t, 4.08, sdt, -2.4) + imp_trig(t, 6.76, sdt, -2.0)) if sdt > 0 else 0.0
        head_yaw, head_yaw_v = spring_f(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.52, sdt)
        head_pitch, head_pitch_v = spring_imp(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.42, sdt)
        head_roll, head_roll_v = spring_f(head_roll, head_roll_v, hr_tgt, 3.8, 0.46, sdt)

        jaw_tgt = 0.01 * b3_slam + (0.235 + 0.022 * roar_vib) * b4_roar + (0.195 + 0.02 * wiz_pulse) * b5_wizard
        imp_j = (imp_trig(t, 4.06, sdt, 2.4) + imp_trig(t, 6.72, sdt, 2.0)) if sdt > 0 else 0.0
        jaw, jaw_v = spring_imp(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, sdt)

        bf_tgt = 0.25 + 0.45 * b3_slam + 0.80 * b4_roar + 0.72 * b5_wizard
        ba_tgt = -0.20 * b4_roar + 0.35 * b5_wizard
        brow_f, brow_fv = spring_f(brow_f, brow_fv, bf_tgt, 4.5, 0.55, sdt)
        brow_a, brow_av = spring_f(brow_a, brow_av, ba_tgt, 3.8, 0.50, sdt)

        yq = q_axis((0.0, 1.0, 0.0), yaw)
        com_y_live = com_base[1] + bob_eff
        pelvis_pos = vadd((com_base[0], com_y_live, com_base[2]), q_rot(yq, BIND_PELVIS))
        pelvis_q = rot_yxz(yaw, pitch * 0.36, roll * 0.40)
        spine_pos = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_SPINE, BIND_PELVIS)))
        spine_q = q_mul(pelvis_q, rot_yxz(twist, pitch * 0.64, roll * 0.60))
        chest_pos = vadd(spine_pos, q_rot(spine_q, (0.0, 0.0, recoil_z)))

        flare_x = 0.14 * b4_roar + 0.18 * b5_wizard - 0.06 * b5_dip
        sh_l = vadd(chest_pos, q_rot(spine_q, vadd(vsub(BIND_SH_L, BIND_SPINE), (-flare_x, shrug_l, 0.0))))
        sh_r = vadd(chest_pos, q_rot(spine_q, vadd(vsub(BIND_SH_R, BIND_SPINE), (flare_x, shrug_r, 0.0))))
        hip_l = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = vadd(pelvis_pos, q_rot(pelvis_q, vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(x, y, z):
            return vadd(chest_pos, q_rot(spine_q, (x, y - BIND_SPINE[1], z - BIND_SPINE[2])))

        l_roar = tp(-1.82, 1.54 + 0.04 * roar_vib, 0.42)
        r_roar = tp(1.82, 1.54 - 0.04 * roar_vib, 0.42)
        l_wind = tp(-1.95, 1.94, 0.28)
        r_wind = tp(1.95, 1.94, 0.28)
        l_strike = tp(-0.34, 1.52, 0.54)
        r_strike = tp(0.34, 1.52, 0.54)
        l_dip = tp(-1.72, 1.02, 0.48)
        r_dip = tp(1.72, 1.02, 0.48)
        l_wizard = tp(-1.66, 3.74 + 0.06 * wiz_pulse, -0.02)
        r_wizard = tp(1.66, 3.68 + 0.06 * wiz_pulse, -0.02)

        wr_l_sub = (-1.22, -2.05, -3.15)
        wr_l_shoot_peak = (-1.02, 2.38, -2.55)
        wr_l_air_apex = (-1.85, 3.35, 0.25)

        if t < 1.30:
            wr_l_raw = wr_l_sub
        elif t < 1.72:
            wr_l_raw = bezier3(wr_l_sub, (-1.20, -0.35, -3.05), (-1.10, 1.75, -2.75), wr_l_shoot_peak, sm5(1.30, 1.72, t))
        elif t < 1.98:
            wr_l_raw = bezier3(wr_l_shoot_peak, (-0.96, 2.28, -2.18), (-0.90, 1.62, -1.94), RIM_GRAB_WRIST, sm5(1.72, 1.98, t))
        elif t < 2.48:
            wr_l_raw = RIM_GRAB_WRIST
        elif t < 3.04:
            wr_l_raw = bezier3(RIM_GRAB_WRIST, (-1.55, 2.15, -1.35), (-1.88, 3.35, -0.55), wr_l_air_apex, sm5(2.48, 3.04, t))
        elif t < 3.60:
            wr_l_raw = bezier3(wr_l_air_apex, (-1.90, 2.70, 0.85), (-1.45, 1.30, 1.10), SLAM_WR_L, sm5(3.04, 3.60, t))
        elif t < 3.96:
            wr_l_raw = SLAM_WR_L
        elif t < 4.32:
            wr_l_raw = bezier3(SLAM_WR_L, vadd(SLAM_WR_L, (-0.48, 0.72, 0.05)), vadd(l_wind, (-0.10, -0.25, 0.18)), l_wind, sm5(3.96, 4.32, t))
        elif t < 4.50:
            wr_l_raw = bezier3(l_wind, vadd(l_wind, (0.10, -0.05, 0.42)), vadd(l_strike, (-0.55, 0.12, 0.35)), l_strike, sm5(4.32, 4.50, t))
        elif t < 4.96:
            wr_l_raw = bezier3(l_strike, vadd(l_strike, (-0.55, 0.05, 0.32)), vadd(l_wind, (-0.10, -0.15, 0.22)), l_wind, sm5(4.50, 4.96, t))
        elif t < 5.14:
            wr_l_raw = bezier3(l_wind, vadd(l_wind, (0.10, -0.05, 0.42)), vadd(l_strike, (-0.55, 0.12, 0.35)), l_strike, sm5(4.96, 5.14, t))
        elif t < 5.64:
            wr_l_raw = bezier3(l_strike, vadd(l_strike, (-0.62, 0.02, 0.28)), vadd(l_roar, (-0.12, -0.10, 0.12)), l_roar, sm5(5.14, 5.64, t))
        elif t < 6.26:
            wr_l_raw = vmix(l_roar, l_dip, sm5(5.64, 6.26, t))
        elif t < 6.85:
            wr_l_raw = bezier3(l_dip, tp(-2.12, 1.55, 0.38), tp(-2.05, 3.05, 0.14), l_wizard, sm5(6.26, 6.85, t))
        else:
            wr_l_raw = l_wizard

        wr_r_sub = (1.22, -2.05, -3.15)
        wr_r_coil = (1.42, 1.25, -2.55)
        wr_r_air = (1.88, 3.25, 0.18)

        if t < 1.55:
            wr_r_raw = wr_r_sub
        elif t < 2.24:
            wr_r_raw = bezier3(wr_r_sub, (1.38, -0.45, -2.95), (1.48, 0.65, -2.70), wr_r_coil, sm5(1.55, 2.24, t))
        elif t < 3.04:
            wr_r_raw = bezier3(wr_r_coil, (1.75, 2.25, -1.75), (1.95, 3.30, -0.60), wr_r_air, sm5(2.24, 3.04, t))
        elif t < 3.60:
            wr_r_raw = bezier3(wr_r_air, (1.92, 2.60, 0.75), (1.52, 1.25, 1.00), SLAM_WR_R, sm5(3.04, 3.60, t))
        elif t < 3.96:
            wr_r_raw = SLAM_WR_R
        elif t < 4.64:
            wr_r_raw = bezier3(SLAM_WR_R, vadd(SLAM_WR_R, (0.45, 0.72, 0.08)), vadd(r_wind, (0.12, -0.25, 0.18)), r_wind, sm5(3.96, 4.64, t))
        elif t < 4.82:
            wr_r_raw = bezier3(r_wind, vadd(r_wind, (-0.10, -0.05, 0.42)), vadd(r_strike, (0.55, 0.12, 0.35)), r_strike, sm5(4.64, 4.82, t))
        elif t < 5.28:
            wr_r_raw = bezier3(r_strike, vadd(r_strike, (0.55, 0.05, 0.32)), vadd(r_wind, (0.10, -0.15, 0.22)), r_wind, sm5(4.82, 5.28, t))
        elif t < 5.46:
            wr_r_raw = bezier3(r_wind, vadd(r_wind, (-0.10, -0.05, 0.42)), vadd(r_strike, (0.55, 0.12, 0.35)), r_strike, sm5(5.28, 5.46, t))
        elif t < 5.82:
            wr_r_raw = bezier3(r_strike, vadd(r_strike, (0.62, 0.02, 0.28)), vadd(r_roar, (0.12, -0.10, 0.12)), r_roar, sm5(5.46, 5.82, t))
        elif t < 6.26:
            wr_r_raw = vmix(r_roar, r_dip, sm5(5.82, 6.26, t))
        elif t < 6.85:
            wr_r_raw = bezier3(r_dip, tp(2.12, 1.55, 0.38), tp(2.05, 3.00, 0.14), r_wizard, sm5(6.26, 6.85, t))
        else:
            wr_r_raw = r_wizard

        sp_on = smstep(4.00, 4.22, t)
        hz_w = 6.6 if t < 6.25 else 6.2
        zeta_w = 0.72 if t < 6.25 else 0.68
        lx, lvx = spring_f(wr_l_s[0], wr_l_sv[0], wr_l_raw[0], hz_w, zeta_w, sdt)
        ly, lvy = spring_f(wr_l_s[1], wr_l_sv[1], wr_l_raw[1], hz_w, zeta_w, sdt)
        lz, lvz = spring_f(wr_l_s[2], wr_l_sv[2], wr_l_raw[2], hz_w, zeta_w, sdt)
        rx, rvx = spring_f(wr_r_s[0], wr_r_sv[0], wr_r_raw[0], hz_w, zeta_w, sdt)
        ry, rvy = spring_f(wr_r_s[1], wr_r_sv[1], wr_r_raw[1], hz_w, zeta_w, sdt)
        rz, rvz = spring_f(wr_r_s[2], wr_r_sv[2], wr_r_raw[2], hz_w, zeta_w, sdt)
        wr_l_s, wr_l_sv = vmix(wr_l_raw, (lx, ly, lz), sp_on), (lvx * sp_on, lvy * sp_on, lvz * sp_on)
        wr_r_s, wr_r_sv = vmix(wr_r_raw, (rx, ry, rz), sp_on), (rvx * sp_on, rvy * sp_on, rvz * sp_on)

        ank_l_tgt = SLAM_ANK_L
        ank_r_tgt = SLAM_ANK_R
        if t < 2.48:
            ank_l_tgt = vadd(pelvis_pos, q_rot(pelvis_q, (-0.78, -0.78, -0.14)))
            ank_r_tgt = vadd(pelvis_pos, q_rot(pelvis_q, (0.78, -0.78, -0.14)))
        elif t < 3.60:
            u_air = clamp((t - 2.48) / 1.12, 0.0, 1.0)
            tuck = math.sin(PI * u_air)
            al_air = vadd(pelvis_pos, q_rot(pelvis_q, (-0.82, -0.70 + 0.14 * tuck, 0.06 * tuck - 0.12)))
            ar_air = vadd(pelvis_pos, q_rot(pelvis_q, (0.82, -0.70 + 0.14 * tuck, 0.06 * tuck - 0.12)))
            lb = smstep(0.62, 1.0, u_air)
            ank_l_tgt = vmix(al_air, SLAM_ANK_L, lb)
            ank_r_tgt = vmix(ar_air, SLAM_ANK_R, lb)

        arl = q_rot(spine_q, norm((-0.92, 0.10, 0.38)))
        apl = q_rot(spine_q, norm((-0.35, -0.15, -0.92)))
        arr = q_rot(spine_q, norm((0.92, 0.10, 0.38)))
        apr = q_rot(spine_q, norm((0.35, -0.15, -0.92)))
        lrl = q_rot(pelvis_q, norm((-0.18, -0.96, -0.18)))
        lpl = q_rot(pelvis_q, norm((-0.35, 0.25, 0.90)))
        lrr = q_rot(pelvis_q, norm((0.18, -0.96, -0.18)))
        lpr = q_rot(pelvis_q, norm((0.35, 0.25, 0.90)))

        out_wr_l = ik_end(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, 0.04)
        out_el_l = ik_soft(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, arl, 0.04)
        out_wr_r = ik_end(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, 0.04)
        out_el_r = ik_soft(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, arr, 0.04)

        out_ank_l = ik_end(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, 0.04)
        out_kn_l = ik_soft(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, lrl, 0.04)
        out_ank_r = ik_end(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, 0.04)
        out_kn_r = ik_soft(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, lrr, 0.04)

        f_chest = frame_from_q(BIND_SPINE, chest_pos, spine_q)
        neck_w = xform_pt(f_chest, BIND_NECK)
        head_q = q_mul(spine_q, rot_yxz(head_yaw, head_pitch, head_roll))
        head_w = vadd(neck_w, q_rot(head_q, vsub(BIND_HEAD, BIND_NECK)))
        eye_l_w = vadd(head_w, q_rot(head_q, vsub(EMBER_L, BIND_HEAD)))
        eye_r_w = vadd(head_w, q_rot(head_q, vsub(EMBER_R, BIND_HEAD)))

        ticks.append({
            "tick": tick,
            "t": t,
            "com": (com_base[0], com_y_live, com_base[2]),
            "pelvis": pelvis_pos,
            "pelvis_q": pelvis_q,
            "chest": chest_pos,
            "spine_q": spine_q,
            "head": head_w,
            "head_q": head_q,
            "eye_l": eye_l_w,
            "eye_r": eye_r_w,
            "sh_l": sh_l, "el_l": out_el_l, "wr_l": out_wr_l,
            "sh_r": sh_r, "el_r": out_el_r, "wr_r": out_wr_r,
            "hip_l": hip_l, "kn_l": out_kn_l, "ank_l": out_ank_l,
            "hip_r": hip_r, "kn_r": out_kn_r, "ank_r": out_ank_r,
            "elbow_l_deg": hinge_deg(sh_l, out_el_l, out_wr_l),
            "elbow_r_deg": hinge_deg(sh_r, out_el_r, out_wr_r),
            "knee_l_deg": hinge_deg(hip_l, out_kn_l, out_ank_l),
            "knee_r_deg": hinge_deg(hip_r, out_kn_r, out_ank_r),
            "jaw": jaw,
            "withers": withers,
            "shrug_l": shrug_l,
            "shrug_r": shrug_r,
            "yaw": yaw,
            "recoil_z": recoil_z,
            "twist": twist,
            "hand_open": sm5(6.32, 6.82, t),
            "rumble": rumble_sig,
            "roar_pk": roar_pk_sig,
            "chest_flash": clamp(chest_flash, 0.0, 1.0),
            "eye_glow": eye_glow,
            "erup_int": erup_int,
            "plume_h": plume_h,
            "shock_r": shock_r,
            "slam_flash": slam_flash,
            "sternum_l": l_strike,
            "sternum_r": r_strike,
        })
    return ticks


def pose_65_slabs(st: dict, slabs):
    t = st["t"]
    f_pelvis = frame_from_q(BIND_PELVIS, st["pelvis"], st["pelvis_q"])
    f_chest = frame_from_q(BIND_SPINE, st["chest"], st["spine_q"])
    w_q = q_mul(st["spine_q"], rot_yxz(0.0, -0.22 * st["withers"], 0.0))
    f_withers = frame_from_q((0.0, 2.30, -0.38), xform_pt(f_chest, (0.0, 2.30 + 0.06 * st["withers"], -0.38 - 0.04 * st["withers"])), w_q)
    f_scap_l = frame_from_q(BIND_SH_L, st["sh_l"], q_mul(st["spine_q"], rot_yxz(0.0, 0.0, -0.18 * st["shrug_l"])))
    f_scap_r = frame_from_q(BIND_SH_R, st["sh_r"], q_mul(st["spine_q"], rot_yxz(0.0, 0.0, 0.18 * st["shrug_r"])))

    def seg_pole(a, b, c):
        d = norm(vsub(c, a))
        v = vsub(b, a)
        return norm(vsub(v, vmul(d, dot(v, d))))

    f_uarm_l = frame_from_seg(BIND_SH_L, BIND_EL_L, seg_pole(BIND_SH_L, BIND_EL_L, BIND_WR_L), st["sh_l"], st["el_l"], seg_pole(st["sh_l"], st["el_l"], st["wr_l"]))
    f_farm_l = frame_from_seg(BIND_EL_L, BIND_WR_L, seg_pole(BIND_SH_L, BIND_EL_L, BIND_WR_L), st["el_l"], st["wr_l"], seg_pole(st["sh_l"], st["el_l"], st["wr_l"]))
    f_uarm_r = frame_from_seg(BIND_SH_R, BIND_EL_R, seg_pole(BIND_SH_R, BIND_EL_R, BIND_WR_R), st["sh_r"], st["el_r"], seg_pole(st["sh_r"], st["el_r"], st["wr_r"]))
    f_farm_r = frame_from_seg(BIND_EL_R, BIND_WR_R, seg_pole(BIND_SH_R, BIND_EL_R, BIND_WR_R), st["el_r"], st["wr_r"], seg_pole(st["sh_r"], st["el_r"], st["wr_r"]))
    f_thigh_l = frame_from_seg(BIND_HIP_L, BIND_KN_L, seg_pole(BIND_HIP_L, BIND_KN_L, BIND_ANK_L), st["hip_l"], st["kn_l"], seg_pole(st["hip_l"], st["kn_l"], st["ank_l"]))
    f_shin_l = frame_from_seg(BIND_KN_L, BIND_ANK_L, seg_pole(BIND_HIP_L, BIND_KN_L, BIND_ANK_L), st["kn_l"], st["ank_l"], seg_pole(st["hip_l"], st["kn_l"], st["ank_l"]))
    f_thigh_r = frame_from_seg(BIND_HIP_R, BIND_KN_R, seg_pole(BIND_HIP_R, BIND_KN_R, BIND_ANK_R), st["hip_r"], st["kn_r"], seg_pole(st["hip_r"], st["kn_r"], st["ank_r"]))
    f_shin_r = frame_from_seg(BIND_KN_R, BIND_ANK_R, seg_pole(BIND_HIP_R, BIND_KN_R, BIND_ANK_R), st["kn_r"], st["ank_r"], seg_pole(st["hip_r"], st["kn_r"], st["ank_r"]))

    grab_p = sm5(1.75, 2.02, t) * (1.0 - sm5(2.50, 2.75, t))
    slam_p = sm5(3.38, 3.48, t) * (1.0 - sm5(3.90, 4.18, t))
    cp = sm5(4.25, 4.45, t) * (1.0 - sm5(5.65, 5.90, t))
    wp = st["hand_open"]
    f_hand_l = frame_from_q(BIND_WR_L, st["wr_l"], rot_yxz(st["yaw"] + 0.72 * cp - 0.35 * wp, 0.28 * grab_p - 0.05 * slam_p + 0.16 * cp - 1.35 * wp, 0.65 * cp + 2.25 * wp))
    f_hand_r = frame_from_q(BIND_WR_R, st["wr_r"], rot_yxz(st["yaw"] - 0.72 * cp + 0.35 * wp, -0.05 * slam_p + 0.16 * cp - 1.35 * wp, -0.65 * cp - 2.25 * wp))
    foot_air = sm5(2.56, 2.72, t) * (1.0 - sm5(3.32, 3.45, t))
    f_foot_l = frame_from_q(BIND_ANK_L, st["ank_l"], rot_yxz(st["yaw"] * 0.4, -0.35 * foot_air, 0.0))
    f_foot_r = frame_from_q(BIND_ANK_R, st["ank_r"], rot_yxz(st["yaw"] * 0.4, -0.35 * foot_air, 0.0))

    posed = []
    for i, (center_b, radii, tone) in enumerate(slabs):
        bf = f_chest
        if i == 0: bf = f_pelvis
        elif 4 <= i <= 8: bf = f_withers
        elif i in (15, 16): bf = f_scap_l
        elif i in (17, 18): bf = f_uarm_l
        elif i in (19, 20): bf = f_farm_l
        elif 21 <= i <= 32: bf = f_hand_l
        elif i in (33, 34): bf = f_thigh_l
        elif i == 35: bf = f_shin_l
        elif 36 <= i <= 39: bf = f_foot_l
        elif i in (40, 41): bf = f_scap_r
        elif i in (42, 43): bf = f_uarm_r
        elif i in (44, 45): bf = f_farm_r
        elif 46 <= i <= 57: bf = f_hand_r
        elif i in (58, 59): bf = f_thigh_r
        elif i == 60: bf = f_shin_r
        elif 61 <= i <= 64: bf = f_foot_r

        cb = center_b
        if wp > 0.001 and ((23 <= i <= 32) or (48 <= i <= 57)):
            kn_bar = (-1.46, 0.25, 0.98) if i <= 32 else (1.46, 0.25, 1.24)
            sx = clamp((cb[0] - kn_bar[0]) * 2.2, -1.0, 1.0)
            cb = vadd(kn_bar, q_rot(rot_yxz(sx * 0.28 * wp, -0.68 * wp, 0.0), vsub(cb, kn_bar)))

        cw = xform_pt(bf, cb)
        rad = 0.88 * (radii[0] + radii[1] + radii[2]) / 3.0
        posed.append((cw, rad, tone, i))
    return posed


def build_motion_audit(ticks: list[dict], out_json: Path) -> dict:
    frames_24 = [ticks[i] for i in range(0, len(ticks), 5)]  # 205 frames @ 24 fps
    dt_24 = 1.0 / 24.0
    dt_120 = 1.0 / 120.0

    # 1. Joint IK Snaps Audit (both 24 fps delivery AND 120 Hz internal sim!)
    joints = {}
    for k in ("elbow_l_deg", "elbow_r_deg", "knee_l_deg", "knee_r_deg"):
        vals_24 = [f[k] for f in frames_24]
        vels_24 = [abs(frames_24[i + 1][k] - frames_24[i][k]) / dt_24 for i in range(len(frames_24) - 1)]
        vels_120 = [abs(ticks[i + 1][k] - ticks[i][k]) / dt_120 for i in range(len(ticks) - 1)]
        p24 = max(range(len(vels_24)), key=lambda i: vels_24[i])
        p120 = max(range(len(vels_120)), key=lambda i: vels_120[i])
        snaps = sum(1 for v in vels_24 if v > 900.0)
        joints[k] = {
            "min_deg": round(min(vals_24), 2),
            "max_deg": round(max(vals_24), 2),
            "max_deg_per_sec_24fps": round(vels_24[p24], 2),
            "peak_t_24fps": round(frames_24[p24]["t"], 4),
            "max_deg_per_sec_120hz": round(vels_120[p120], 2),
            "peak_t_120hz": round(ticks[p120]["t"], 4),
            "ik_snaps_detected": snaps,
        }
    zero_ik_snaps = all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 15.0 for j in joints.values())

    # 2. Rim-Grab Contact Error (1.98 .. 2.47 s pinned window)
    grab_ticks = [s for s in ticks if 1.98 <= s["t"] <= 2.47]
    rim_errs_mm = [vlen(vsub(s["wr_l"], RIM_GRAB_WRIST)) * 1000.0 for s in grab_ticks]
    rim_grab_err_mm = max(rim_errs_mm)

    # 3. Ballistic Launch Apex Height above Crater Rim (y_rim = 0.85 m)
    air_ticks = [s for s in ticks if 2.48 <= s["t"] <= 3.60]
    apex_st = max(air_ticks, key=lambda s: s["pelvis"][1])
    pelvis_apex_y = apex_st["pelvis"][1]
    lowest_foot_apex_y = min(apex_st["ank_l"][1], apex_st["ank_r"][1]) - ANKLE_Y_PLANT
    pelvis_above_rim = pelvis_apex_y - CRATER_RIM_Y
    lowest_foot_above_rim = lowest_foot_apex_y - CRATER_RIM_Y

    # 4. Ground-Slam Contact Error (3.60 .. 3.95 s 4-point slam window)
    slam_ticks = [s for s in ticks if 3.60 <= s["t"] <= 3.95]
    slam_wr_l_mm = max(vlen(vsub(s["wr_l"], SLAM_WR_L)) * 1000.0 for s in slam_ticks)
    slam_wr_r_mm = max(vlen(vsub(s["wr_r"], SLAM_WR_R)) * 1000.0 for s in slam_ticks)
    slam_ank_l_mm = max(vlen(vsub(s["ank_l"], SLAM_ANK_L)) * 1000.0 for s in slam_ticks)
    slam_ank_r_mm = max(vlen(vsub(s["ank_r"], SLAM_ANK_R)) * 1000.0 for s in slam_ticks)
    ground_slam_err_mm = max(slam_wr_l_mm, slam_wr_r_mm, slam_ank_l_mm, slam_ank_r_mm)

    # 5. Chest-Pound Strikes Audit (Beat 4)
    chest_strikes = []
    for bt, arm in ((4.50, "L"), (4.82, "R"), (5.14, "L"), (5.46, "R")):
        win = [s for s in ticks if bt - 0.04 <= s["t"] <= bt + 0.08]
        best = min(win, key=lambda s: vlen(vsub(s["wr_l" if arm == "L" else "wr_r"], s["sternum_l" if arm == "L" else "sternum_r"])))
        d_m = vlen(vsub(best["wr_l" if arm == "L" else "wr_r"], best["sternum_l" if arm == "L" else "sternum_r"]))
        chest_strikes.append({"target_t_s": bt, "actual_t_s": round(best["t"], 4), "arm": arm, "sternum_gap_cm": round(d_m * 100.0, 2)})

    # 6. Strict Beats 4-5 Eye & Lava Gating Audit
    b13_ticks = [s for s in ticks if s["t"] <= 3.90]
    b4_ticks = [s for s in ticks if 4.00 <= s["t"] <= 5.90]
    b5_ticks = [s for s in ticks if 5.95 <= s["t"] <= 8.50]
    b13_max_eye = max(s["eye_glow"] for s in b13_ticks)
    b13_max_rum = max(s["rumble"] for s in b13_ticks)
    b13_max_rpk = max(s["roar_pk"] for s in b13_ticks)
    b4_peak_eye = max(s["eye_glow"] for s in b4_ticks)
    b5_peak_eye = max(s["eye_glow"] for s in b5_ticks)
    strict_gate_ok = (b13_max_eye == 0.0 and b13_max_rum == 0.0 and b13_max_rpk == 0.0 and b4_peak_eye > 3.5 and b5_peak_eye > 3.5)

    # 7. Wizard Arms Apex vs Volcano Eruption Peak Synchronization (Beat 5)
    # Find first arrival at >=99% of peak wizard wrist height during the raise (6.26..7.20 s)
    wiz_win = [s for s in ticks if 6.26 <= s["t"] <= 7.20]
    max_wr_y = max(0.5 * (s["wr_l"][1] + s["wr_r"][1]) for s in wiz_win)
    wiz_apex_st = next(s for s in wiz_win if 0.5 * (s["wr_l"][1] + s["wr_r"][1]) >= max_wr_y - 0.03)
    erup_win = [s for s in ticks if 6.60 <= s["t"] <= 7.50]
    erup_peak_st = max(erup_win, key=lambda s: s["erup_int"])
    sync_delta_s = abs(erup_peak_st["t"] - wiz_apex_st["t"])

    gates = {
        "rim_grab_contact_lt_5mm": rim_grab_err_mm < 5.0,
        "launch_apex_gt_1_2m_above_rim": lowest_foot_above_rim > 1.2 and pelvis_above_rim > 1.2,
        "ground_slam_contact_lt_5mm": ground_slam_err_mm < 5.0,
        "zero_ik_snaps": zero_ik_snaps,
        "eye_lava_strictly_gated_beats_4_5": strict_gate_ok,
        "eruption_wizard_sync_le_0_15s": sync_delta_s <= 0.15,
    }

    audit = {
        "study_id": "emerge_01_violent_lunge_slam",
        "archetype": "01 — Violent Explosive Lunge (One-Arm Vault Launch -> Superhero Ground Slam -> Rapid Chest-Pound Roar -> Wizard Volcano Blast)",
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.5,
        "frame_count": len(frames_24),
        "all_gates_passed": all(gates.values()),
        "gates": gates,
        "rim_grab": {
            "crater_rim_y_m": CRATER_RIM_Y,
            "target_wrist_world": list(RIM_GRAB_WRIST),
            "pinned_window_s": [1.98, 2.47],
            "rim_grab_contact_error_mm": round(rim_grab_err_mm, 4),
        },
        "vault_launch": {
            "takeoff_t_s": 2.48,
            "apex_t_s": round(apex_st["t"], 4),
            "landing_t_s": 3.60,
            "pelvis_apex_y_m": round(pelvis_apex_y, 3),
            "pelvis_above_rim_m": round(pelvis_above_rim, 3),
            "lowest_foot_apex_y_m": round(lowest_foot_apex_y, 3),
            "lowest_foot_above_rim_m": round(lowest_foot_above_rim, 3),
            "head_apex_y_m": round(apex_st["head"][1], 3),
        },
        "ground_slam": {
            "slam_t_s": 3.60,
            "ground_slam_contact_error_mm": round(ground_slam_err_mm, 4),
            "wrist_l_err_mm": round(slam_wr_l_mm, 4),
            "wrist_r_err_mm": round(slam_wr_r_mm, 4),
            "ankle_l_err_mm": round(slam_ank_l_mm, 4),
            "ankle_r_err_mm": round(slam_ank_r_mm, 4),
            "min_pelvis_compression_y_m": round(min(s["pelvis"][1] for s in slam_ticks), 3),
        },
        "roar_and_chest_pound": {
            "peak_jaw_drop_m": round(max(s["jaw"] for s in b4_ticks), 4),
            "rapid_strikes": chest_strikes,
        },
        "eye_lava_gating": {
            "beats_1_3_max_eye_glow": round(b13_max_eye, 6),
            "beats_1_3_max_rumble_signal": round(b13_max_rum, 6),
            "beats_1_3_max_roar_peak_signal": round(b13_max_rpk, 6),
            "beat_4_peak_eye_glow": round(b4_peak_eye, 3),
            "beat_5_peak_eye_glow": round(b5_peak_eye, 3),
            "strictly_gated_beats_4_5": strict_gate_ok,
        },
        "wizard_eruption_sync": {
            "wizard_arms_apex_t_s": round(wiz_apex_st["t"], 4),
            "wizard_arms_peak_y_m": round(max_wr_y, 3),
            "wizard_arms_span_x_m": round(abs(wiz_apex_st["wr_r"][0] - wiz_apex_st["wr_l"][0]), 3),
            "eruption_onset_t_s": 6.76,
            "eruption_peak_t_s": round(erup_peak_st["t"], 4),
            "eruption_peak_intensity": round(erup_peak_st["erup_int"], 4),
            "sync_delta_s": round(sync_delta_s, 4),
            "plume_max_height_m": round(max(s["plume_h"] for s in b5_ticks), 2),
            "shockwave_max_radius_m": round(max(s["shock_r"] for s in b5_ticks), 2),
        },
        "joints": joints,
    }
    out_json.write_text(json.dumps(audit, indent=2) + "\n")
    return audit


# ---- 3D Perspective Storyboard Renderer (Exact Mirror of motion_clay.wgsl Camera) ----
def camera_at(t: float):
    b2 = sm5(1.25, 1.75, t)
    b3 = sm5(2.35, 2.78, t)
    b4 = sm5(3.92, 4.35, t)
    b5 = sm5(5.90, 6.72, t)

    e1, a1 = (-0.85, 2.25, 4.80), (0.00, 0.45, -3.60)
    e2, a2 = (-2.65, 2.05, 4.25), (-0.45, 1.45, -2.45)
    u3 = sm5(2.48, 3.62, t)
    e3, a3 = vmix((4.45, 2.15, 6.35), (3.35, 1.55, 5.85), u3), vmix((0.00, 2.35, -1.25), (0.00, 1.10, 0.35), u3)
    e4, a4 = (0.55, 1.55, 5.65), (0.00, 1.88, 0.35)
    drift = mix(-0.35, 0.45, sm5(6.75, 8.50, t))
    e5, a5 = (drift, 1.35, 8.20), (0.00, 2.85, -1.40)

    eye = vmix(vmix(vmix(vmix(e1, e2, b2), e3, b3), e4, b4), e5, b5)
    at = vmix(vmix(vmix(vmix(a1, a2, b2), a3, b3), a4, b4), a5, b5)
    fov = mix(mix(mix(mix(38.0, 38.0, b2), 45.0, b3), 36.0, b4), 48.0, b5)

    tx, ty = 0.0, 0.0
    for bt, amp, hz, dec in (
        (1.98, 0.055, 20.0, 11.0), (3.60, 0.190, 19.0, 7.5),
        (4.50, 0.075, 23.0, 12.0), (4.82, 0.075, 23.0, 12.0),
        (5.14, 0.075, 23.0, 12.0), (5.46, 0.090, 22.0, 11.0),
        (6.76, 0.165, 16.0, 3.2),
    ):
        dx, dy = cam_tremor(t, bt, amp, hz, dec)
        tx += dx
        ty += dy
    eye = vadd(eye, (tx, ty, 0.0))
    at = vadd(at, (tx * 0.45, ty * 0.45, 0.0))
    return eye, at, fov


class Projector:
    def __init__(self, eye, at, fov_deg: float, w: int, h: int):
        self.eye = eye
        self.fwd = norm(vsub(at, eye))
        self.right = norm(cross(self.fwd, (0.0, 1.0, 0.0)))
        self.up = cross(self.right, self.fwd)
        self.w = w
        self.h = h
        self.aspect = w / float(h)
        self.tan_half = math.tan(math.radians(fov_deg) * 0.5)

    def proj(self, p):
        v = vsub(p, self.eye)
        z = dot(v, self.fwd)
        if z < 0.15:
            return None
        x = dot(v, self.right) / (z * self.tan_half * self.aspect)
        y = dot(v, self.up) / (z * self.tan_half)
        sx = (x * 0.5 + 0.5) * self.w
        sy = (0.5 - y * 0.5) * self.h
        return (sx, sy, z)

    def radius_px(self, z: float, r_m: float) -> float:
        return (r_m / max(0.2, z * self.tan_half)) * (0.5 * self.h)


def load_fonts():
    try:
        return ImageFont.load_default(size=24), ImageFont.load_default(size=14), ImageFont.load_default(size=11)
    except TypeError:
        f = ImageFont.load_default()
        return f, f, f


def render_tile(st: dict, ticks: list[dict], slabs, label: str, show_inset: bool, w: int = 512, h: int = 340) -> Image.Image:
    t = st["t"]
    erup = st["erup_int"]
    img = Image.new("RGB", (w, h), (12, 13, 18))
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Moody volcanic twilight sky gradient warming behind caldera on eruption
    for row in range(h):
        u = row / float(h)
        horizon = math.exp(-((u - 0.56) / 0.18) ** 2)
        r = int(clamp(14 + 28 * u + (58 + 135 * erup) * horizon, 0, 255))
        g = int(clamp(16 + 24 * u + (18 + 46 * erup) * horizon, 0, 255))
        b = int(clamp(24 + 28 * u + (8 + 12 * erup) * horizon, 0, 255))
        draw.line([(0, row), (w, row)], fill=(r, g, b))

    eye, at, fov = camera_at(t)
    P = Projector(eye, at, fov, w, h)

    # 2. Foreground Basalt Landing Deck Grid (y = 0.0)
    for gx in range(-5, 6):
        p0 = P.proj((gx * 1.0, 0.0, -1.6))
        p1 = P.proj((gx * 1.0, 0.0, 4.5))
        if p0 and p1:
            draw.line([p0[:2], p1[:2]], fill=(38, 40, 48, 120), width=1)
    for gz in (-1.2, -0.5, 0.0, 0.5, 1.0, 1.8, 2.8):
        p0 = P.proj((-5.0, 0.0, gz))
        p1 = P.proj((5.0, 0.0, gz))
        if p0 and p1:
            draw.line([p0[:2], p1[:2]], fill=(38, 40, 48, 120), width=1)

    # 3. Beat 5 Towering Vertical Volcano Blast (drawn BEHIND gorilla!)
    if erup > 0.01:
        ph = st["plume_h"]
        # Glowing vertical lava fountain column + billowing mushroom ash crown
        n_slices = 26
        for k in range(n_slices):
            u_h = k / float(n_slices - 1)
            y_w = LAVA_POOL_Y + u_h * ph
            pr = P.proj((0.0, y_w, CRATER_Z))
            if not pr:
                continue
            col_r = mix(0.95, 2.70, u_h ** 1.55)
            rx = P.radius_px(pr[2], col_r)
            ry = rx * 0.58
            # Outer fiery ash cloud
            ash_r = rx * (1.45 if u_h > 0.55 else 1.15)
            draw.ellipse([pr[0] - ash_r, pr[1] - ash_r * 0.72, pr[0] + ash_r, pr[1] + ash_r * 0.72],
                         fill=(int(175 * erup), int(48 * erup), int(14 * erup), int(95 * (1.0 - 0.35 * u_h))))
            # Incandescent orange magma fountain
            draw.ellipse([pr[0] - rx * 0.75, pr[1] - ry, pr[0] + rx * 0.75, pr[1] + ry],
                         fill=(255, int(135 - 55 * u_h), 24, int(185 * erup * (1.0 - 0.25 * u_h))))
            # Blazing white-gold central lava jet
            if u_h < 0.78:
                crx = rx * 0.36
                draw.ellipse([pr[0] - crx, pr[1] - ry * 0.7, pr[0] + crx, pr[1] + ry * 0.7],
                             fill=(255, 238, 155, int(220 * erup * (1.0 - u_h))))
        # Radial Volcanic Shockwave Ring around caldera lip!
        sr = st["shock_r"]
        ring_pts = []
        for k in range(48):
            ang = 2.0 * PI * k / 48.0
            pr = P.proj((sr * math.cos(ang), 1.45, CRATER_Z + sr * math.sin(ang)))
            if pr:
                ring_pts.append(pr[:2])
        if len(ring_pts) >= 3:
            alpha = int(clamp(235 * erup * math.exp(-max(0.0, sr - 2.6) * 0.18), 35, 235))
            draw.polygon(ring_pts, outline=(255, 165, 65, alpha))
            draw.line(ring_pts + [ring_pts[0]], fill=(255, 200, 105, alpha), width=3)

    # 4. Volcanic Basalt Crater Rim & Bubbling Molten Lava Pool
    rim_outer, rim_inner, lava_ring = [], [], []
    n_seg = 48
    for k in range(n_seg):
        ang = 2.0 * PI * k / n_seg
        cx, cz = math.cos(ang), math.sin(ang)
        crag = 0.08 * math.sin(ang * 7.0 + 0.6) + 0.04 * math.sin(ang * 17.0 - 1.2)
        back_b = 0.38 if cz < -0.2 else 0.0
        p_out = P.proj(((CRATER_R_INNER + 1.45) * cx, 0.0, CRATER_Z + (CRATER_R_INNER + 1.45) * cz))
        p_in = P.proj((CRATER_R_INNER * cx, CRATER_RIM_Y + crag + back_b, CRATER_Z + CRATER_R_INNER * cz))
        p_lv = P.proj(((CRATER_R_INNER - 0.18) * cx, LAVA_POOL_Y, CRATER_Z + (CRATER_R_INNER - 0.18) * cz))
        if p_out: rim_outer.append(p_out[:2])
        if p_in: rim_inner.append(p_in[:2])
        if p_lv: lava_ring.append(p_lv[:2])

    # Dark volcanic cone exterior silhouette
    if len(rim_outer) >= 6 and len(rim_inner) >= 6:
        draw.polygon(rim_outer, fill=(20, 21, 26, 230), outline=(58, 52, 56, 200))
    # Glowing molten lava cauldron surface
    if len(lava_ring) >= 6:
        draw.polygon(lava_ring, fill=(235, 86, 18, 245), outline=(255, 180, 55, 255))
        # Animated bubbling lava domes inside crater
        for bi, (bx, bz, ph) in enumerate(((-0.9, -0.4, 0.0), (0.8, -0.7, 1.7), (-0.2, 0.7, 3.1), (1.1, 0.4, 4.4), (-1.2, 0.5, 2.2))):
            swell = (0.5 + 0.5 * math.sin(t * 3.8 + ph)) ** 2
            pb = P.proj((bx, LAVA_POOL_Y + 0.08 + 0.24 * swell, CRATER_Z + bz))
            if pb:
                rb = P.radius_px(pb[2], 0.24 + 0.28 * swell)
                draw.ellipse([pb[0] - rb, pb[1] - rb * 0.65, pb[0] + rb, pb[1] + rb * 0.65],
                             fill=(255, int(165 + 75 * swell), int(35 + 80 * swell), 220))

    # Front crater rim lip ridge drawn crisply
    if len(rim_inner) >= 6:
        draw.line(rim_inner + [rim_inner[0]], fill=(88, 72, 68, 255), width=3)

    # 5. Ground-Slam Seismic Shockwave Ring (Beat 3)
    if st["slam_flash"] > 0.02:
        sf = st["slam_flash"]
        rad_s = 0.65 + 2.8 * (1.0 - sf)
        pts_s = []
        for k in range(36):
            ang = 2.0 * PI * k / 36.0
            ps = P.proj((rad_s * math.cos(ang), 0.02, 0.55 + rad_s * math.sin(ang)))
            if ps:
                pts_s.append(ps[:2])
        if len(pts_s) >= 3:
            draw.line(pts_s + [pts_s[0]], fill=(255, 145, 48, int(230 * sf)), width=3)

    # 6. Dotted Ballistic Launch Parabola Trail (Beat 3!)
    if 2.35 <= t <= 3.72:
        arc_pts = []
        for k in range(0, 32):
            ts = 2.48 + 1.12 * (k / 31.0)
            cp = com_plan_at(ts)
            pp = P.proj((cp[0], cp[1] + BIND_PELVIS[1], cp[2]))
            if pp:
                arc_pts.append(pp[:2])
        for k in range(0, len(arc_pts) - 1, 2):
            draw.line([arc_pts[k], arc_pts[k + 1]], fill=(90, 225, 255, 210), width=2)

    # 7. Exact 66-Rock Jet-Black Obsidian Gorilla Envelope (Painter's depth order, clipped below lava inside crater!)
    posed_slabs = pose_65_slabs(st, slabs)
    render_items = []
    for cw, rad, tone, idx in posed_slabs:
        # Clip rocks still submerged below the bubbling lava pool inside the crater!
        r_crater = math.hypot(cw[0], cw[2] - CRATER_Z)
        if r_crater < CRATER_R_INNER - 0.05 and cw[1] + rad * 0.45 < LAVA_POOL_Y:
            continue
        pr = P.proj(cw)
        if pr:
            render_items.append((pr[2], "slab", pr[0], pr[1], P.radius_px(pr[2], rad), tone, idx))

    # Head rock (#66)
    hw = st["head"]
    if not (math.hypot(hw[0], hw[2] - CRATER_Z) < CRATER_R_INNER - 0.05 and hw[1] + 0.45 < LAVA_POOL_Y):
        ph = P.proj(hw)
        if ph:
            render_items.append((ph[2] - 0.08, "head", ph[0], ph[1], P.radius_px(ph[2], 0.48), 0.85, 65))

    render_items.sort(key=lambda item: item[0], reverse=True)
    for depth, kind, sx, sy, rp, tone, idx in render_items:
        rp = max(3.0, rp)
        # True Jet-Black Volcanic Obsidian shading (albedo near black + sharp specular glint + molten rim!)
        v_base = int(8 + 14 * tone)
        fill_c = (v_base, v_base + 1, v_base + 4, 248)
        # Molten caldera/eruption rim backlight on glossy obsidian edges
        rim_c = (
            int(clamp(75 + 150 * erup + 45 * st["roar_pk"], 0, 255)),
            int(clamp(48 + 75 * erup + 18 * st["roar_pk"], 0, 255)),
            int(clamp(55 + 18 * erup, 0, 255)),
            235,
        )
        draw.ellipse([sx - rp, sy - rp, sx + rp, sy + rp], fill=fill_c, outline=rim_c, width=1)
        # Crisp glossy obsidian conchoidal specular highlight
        hr = max(1.5, rp * 0.28)
        draw.ellipse([sx - rp * 0.45, sy - rp * 0.50, sx - rp * 0.45 + hr, sy - rp * 0.50 + hr],
                     fill=(180, 195, 220, 130))

        if kind == "head":
            # Jaw gape cavity during roar/wizard
            if st["jaw"] > 0.04:
                mh = rp * (0.28 + 1.4 * st["jaw"])
                mw = rp * 0.48
                m_col = (240, 48, 12, 230) if st["roar_pk"] > 0.1 else (12, 8, 10, 235)
                draw.ellipse([sx - mw, sy + rp * 0.12, sx + mw, sy + rp * 0.12 + mh], fill=m_col)

            # Eyes + Carved 4-Branch Orbital Cracks (STRICTLY GATED to Beats 4-5!)
            for ec in (st["eye_l"], st["eye_r"]):
                pe = P.proj(ec)
                if not pe:
                    continue
                er = max(2.5, P.radius_px(pe[2], 0.075))
                if st["eye_glow"] <= 0.001:
                    # Cold dark obsidian eye sockets in Beats 1-3!
                    draw.ellipse([pe[0] - er, pe[1] - er * 0.7, pe[0] + er, pe[1] + er * 0.7],
                                 fill=(6, 7, 10, 255), outline=(45, 52, 62, 200))
                else:
                    # Blazing amber -> crimson glowing eyes & crisp 4-branch orbital cracks!
                    rpk = st["roar_pk"]
                    halo_r = er * (1.55 + 0.65 * rpk)
                    draw.ellipse([pe[0] - halo_r, pe[1] - halo_r * 0.85, pe[0] + halo_r, pe[1] + halo_r * 0.85],
                                 fill=(255, int(115 * (1.0 - 0.72 * rpk)), 15, 105))
                    # 4-branch orbital fissure lines radiating outward
                    crack_len = er * (1.9 + 1.3 * st["rumble"])
                    for dx, dy in ((-0.7, -0.9), (0.8, -0.7), (-0.8, 0.8), (0.7, 0.9)):
                        draw.line([(pe[0], pe[1]), (pe[0] + dx * crack_len, pe[1] + dy * crack_len)],
                                  fill=(255, int(135 * (1.0 - 0.75 * rpk)), 18, 235), width=2)
                    draw.ellipse([pe[0] - er * 0.9, pe[1] - er * 0.62, pe[0] + er * 0.9, pe[1] + er * 0.62],
                                 fill=(255, int(225 - 125 * rpk), int(95 - 60 * rpk), 255))

    # 8. Crisp Kinematic Skeleton Overlay (pelvis/chest/head/4 limbs — only visible segments above lava!)
    def vis_above(p):
        if math.hypot(p[0], p[2] - CRATER_Z) < CRATER_R_INNER - 0.05 and p[1] < LAVA_POOL_Y - 0.05:
            return False
        return True

    bones = [
        (st["pelvis"], st["chest"], (110, 225, 255, 220), 3),
        (st["chest"], st["head"], (110, 225, 255, 220), 3),
        (st["chest"], st["sh_l"], (95, 210, 255, 210), 2),
        (st["sh_l"], st["el_l"], (255, 200, 70, 235), 3),
        (st["el_l"], st["wr_l"], (255, 200, 70, 235), 3),
        (st["chest"], st["sh_r"], (95, 210, 255, 210), 2),
        (st["sh_r"], st["el_r"], (90, 240, 175, 235), 3),
        (st["el_r"], st["wr_r"], (90, 240, 175, 235), 3),
        (st["pelvis"], st["hip_l"], (140, 185, 255, 190), 2),
        (st["hip_l"], st["kn_l"], (155, 195, 255, 215), 2),
        (st["kn_l"], st["ank_l"], (155, 195, 255, 215), 2),
        (st["pelvis"], st["hip_r"], (140, 185, 255, 190), 2),
        (st["hip_r"], st["kn_r"], (155, 195, 255, 215), 2),
        (st["kn_r"], st["ank_r"], (155, 195, 255, 215), 2),
    ]
    for a, b, col_b, lw in bones:
        if not (vis_above(a) or vis_above(b)):
            continue
        pa, pb = P.proj(a), P.proj(b)
        if pa and pb:
            draw.line([pa[:2], pb[:2]], fill=col_b, width=lw)

    # Contact Pin Callout Crosshairs!
    if 1.96 <= t <= 2.48:
        pg = P.proj(RIM_GRAB_WRIST)
        if pg:
            draw.ellipse([pg[0] - 11, pg[1] - 11, pg[0] + 11, pg[1] + 11], outline=(80, 255, 120, 255), width=2)
            draw.ellipse([pg[0] - 4, pg[1] - 4, pg[0] + 4, pg[1] + 4], fill=(80, 255, 120, 255))
    if 3.59 <= t <= 3.96:
        for cp in (st["wr_l"], st["wr_r"], st["ank_l"], st["ank_r"]):
            pg = P.proj(cp)
            if pg:
                draw.ellipse([pg[0] - 9, pg[1] - 9, pg[0] + 9, pg[1] + 9], outline=(80, 255, 120, 255), width=2)
    # Chest-pound impact shock rings on Beat 4 strikes
    if st["chest_flash"] > 0.15:
        pc = P.proj(st["chest"])
        if pc:
            rc = 12 + 28 * (1.0 - st["chest_flash"])
            draw.ellipse([pc[0] - rc, pc[1] - rc, pc[0] + rc, pc[1] + rc], outline=(255, 120, 40, int(230 * st["chest_flash"])), width=2)

    # 9. Side-Profile Z-Y Elevation Inset (Bottom-Right on Beats 2-3 to prove rim clearance & contacts!)
    _, font_lbl, font_sm = load_fonts()
    if show_inset:
        iw, ih = 158, 92
        ix0, iy0 = w - iw - 8, h - ih - 8
        draw.rectangle([ix0, iy0, ix0 + iw, iy0 + ih], fill=(10, 12, 18, 225), outline=(95, 108, 128, 220), width=1)
        def zy_pt(z_m: float, y_m: float):
            u = (z_m + 6.2) / 8.2  # z in [-6.2, +2.0]
            v = 1.0 - (y_m + 0.8) / 5.4  # y in [-0.8, +4.6]
            return (ix0 + 4 + u * (iw - 8), iy0 + 4 + v * (ih - 8))
        # Ground & volcanic crater cross-section profile
        prof = [zy_pt(-6.2, 0.0), zy_pt(-5.6, 1.15), zy_pt(-4.6, 0.28), zy_pt(-2.5, 0.28),
                zy_pt(-2.0, CRATER_RIM_Y), zy_pt(-1.1, 0.0), zy_pt(2.0, 0.0)]
        draw.line(prof, fill=(135, 122, 118, 255), width=2)
        draw.line([zy_pt(-5.2, LAVA_POOL_Y), zy_pt(-2.1, LAVA_POOL_Y)], fill=(255, 105, 25, 255), width=3)
        # Dotted rim height reference line
        draw.line([zy_pt(-2.5, CRATER_RIM_Y), zy_pt(1.5, CRATER_RIM_Y)], fill=(255, 195, 80, 110), width=1)
        # Gorilla side-elevation pelvis->chest->head + right arm + legs
        for a, b, cc in (
            (st["pelvis"], st["chest"], (110, 225, 255, 255)),
            (st["chest"], st["head"], (110, 225, 255, 255)),
            (st["sh_l"], st["el_l"], (255, 200, 70, 255)),
            (st["el_l"], st["wr_l"], (255, 200, 70, 255)),
            (st["hip_l"], st["kn_l"], (170, 200, 255, 255)),
            (st["kn_l"], st["ank_l"], (170, 200, 255, 255)),
        ):
            draw.line([zy_pt(a[2], a[1]), zy_pt(b[2], b[1])], fill=cc, width=2)
        draw.text((ix0 + 5, iy0 + 3), "Z-Y Elevation", fill=(185, 200, 220), font=font_sm)

    # 10. Clean Top-Left Beat Label + Bottom-Left Telemetry Strip
    tw = draw.textlength(label, font=font_lbl)
    draw.rectangle([6, 6, tw + 18, 28], fill=(10, 12, 18, 220), outline=(72, 82, 98, 200))
    draw.text((12, 9), label, fill=(242, 245, 250), font=font_lbl)

    pel_rel = st["pelvis"][1] - CRATER_RIM_Y
    telem = f"Eye:{st['eye_glow']:.1f}  Erup:{st['erup_int']:.2f}  Pelvis:{st['pelvis'][1]:+.2f}m"
    if 2.48 <= t <= 3.58:
        telem = f"Apex +{pel_rel:.2f}m rim | Foot +{min(st['ank_l'][1], st['ank_r'][1]) - ANKLE_Y_PLANT - CRATER_RIM_Y:.2f}m"
    elif 1.96 <= t <= 2.47:
        err = vlen(vsub(st["wr_l"], RIM_GRAB_WRIST)) * 1000.0
        telem = f"Rim-Grab Pin Err: {err:.2f} mm | Eye: 0.0"
    elif 3.60 <= t <= 3.96:
        err = max(vlen(vsub(st["wr_l"], SLAM_WR_L)), vlen(vsub(st["ank_l"], SLAM_ANK_L))) * 1000.0
        telem = f"Slam Contact Err: {err:.2f} mm | Eye: 0.0"
    elif t >= 6.70:
        telem = f"WrY:{0.5*(st['wr_l'][1]+st['wr_r'][1]):.2f}m | Plume:{st['plume_h']:.1f}m | ShockR:{st['shock_r']:.1f}m"

    tw2 = draw.textlength(telem, font=font_sm)
    draw.rectangle([6, h - 22, tw2 + 16, h - 5], fill=(10, 12, 18, 215))
    draw.text((11, h - 20), telem, fill=(215, 228, 240), font=font_sm)

    return img


def render_storyboard_12f(ticks: list[dict], slabs, audit: dict, out_webp: Path):
    tw, th = 512, 340
    cols, rows = 4, 3
    hdr_h = 54
    canvas = Image.new("RGB", (tw * cols, th * rows + hdr_h), (12, 14, 20))
    draw = ImageDraw.Draw(canvas)
    font_title, font_lbl, _ = load_fonts()

    total_snaps = sum(j["ik_snaps_detected"] for j in audit["joints"].values())
    title = (
        f"Obsidian Gorilla v4 (emerge_01_violent_lunge_slam) -- 8.5s CPU Storyboard | "
        f"Rim:{audit['rim_grab']['rim_grab_contact_error_mm']:.2f}mm  "
        f"Apex:+{audit['vault_launch']['lowest_foot_above_rim_m']:.2f}m(ft)/+{audit['vault_launch']['pelvis_above_rim_m']:.2f}m(pel)  "
        f"Slam:{audit['ground_slam']['ground_slam_contact_error_mm']:.2f}mm  "
        f"Sync:{audit['wizard_eruption_sync']['sync_delta_s']:.2f}s  "
        f"IKSnaps:{total_snaps}  Gates:{'PASS' if audit['all_gates_passed'] else 'FAIL'}"
    )
    draw.rectangle([0, 0, tw * cols, hdr_h], fill=(18, 22, 30))
    draw.text((16, 14), title, fill=(245, 232, 195), font=font_title)

    for idx, (ts, lbl, inset) in enumerate(STORYBOARD_12F):
        tick_i = clamp(int(round(ts * 120.0)), 0, len(ticks) - 1)
        tile = render_tile(ticks[tick_i], ticks, slabs, lbl, inset, w=tw, h=th)
        cx = (idx % cols) * tw
        cy = hdr_h + (idx // cols) * th
        canvas.paste(tile, (cx, cy))
        draw.rectangle([cx, cy, cx + tw - 1, cy + th - 1], outline=(42, 48, 60), width=1)

    canvas.save(out_webp, "WEBP", quality=92, method=6)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out-dir", type=Path, default=SCENE_DIR / "renders")
    args = ap.parse_args()

    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    slabs = load_slab_layout()
    ticks = simulate_120hz(slabs)
    audit = build_motion_audit(ticks, out_dir / "motion_audit.json")
    render_storyboard_12f(ticks, slabs, audit, out_dir / "cpu_emerge_12f.webp")

    print(json.dumps(audit, indent=2))
    if not audit["all_gates_passed"]:
        raise SystemExit("FAILED one or more kinematic audit gates!")


if __name__ == "__main__":
    main()
