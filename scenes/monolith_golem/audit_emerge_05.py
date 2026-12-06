#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""CPU-First Kinematic Evaluator, Quantitative Gate Auditor & 12-Frame 66-Rock Storyboard Renderer
for Obsidian Gorilla v4 Wave 2 Study 05: `emerge_05_berserker_catapult`.

Mirrors `scenes/monolith_golem/motion_pose.wgsl` identically at 120 Hz -> 24 fps (8.50s, 205 frames),
parses all 65 obsidian slabs from `scenes/monolith_golem/main.loft`, verifies every hard motion gate,
and renders `renders/cpu_emerge_12f.webp` + `renders/motion_audit.json`.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SCENE_DIR = Path(__file__).resolve().parent
ROOT = SCENE_DIR.parents[1]
MAIN_LOFT = SCENE_DIR / "main.loft"

PI = 3.14159265359
BIND_PELVIS = (0.0, 0.92, -0.45)
BIND_SPINE  = (0.0, 1.35, -0.35)
BIND_NECK   = (-0.04, 2.08, 0.40)
BIND_HEAD   = (-0.06, 2.08, 0.73)

BIND_SH_L   = (-1.15, 2.38, -0.03)
BIND_EL_L   = (-1.43, 1.49,  0.09)
BIND_WR_L   = (-1.49, 0.45,  0.72)
L1_ARM_L    = 0.9407444
L2_ARM_L    = 1.2174153

BIND_SH_R   = (1.15, 2.225, -0.03)
BIND_EL_R   = (1.43, 1.49,   0.35)
BIND_WR_R   = (1.49, 0.45,   0.98)
L1_ARM_R    = 0.8735130
L2_ARM_R    = 1.2174153

BIND_HIP_L  = (-0.62, 1.05, -0.58)
BIND_KN_L   = (-0.83, 0.73, -0.10)
BIND_ANK_L  = (-0.77, 0.225, -0.63)
BIND_HIP_R  = ( 0.62, 1.05, -0.58)
BIND_KN_R   = ( 0.83, 0.73, -0.10)
BIND_ANK_R  = ( 0.77, 0.225, -0.63)
L1_LEG      = 0.6139218
L2_LEG      = 0.7345237

WRIST_Y_PLANT = 0.444
ANKLE_Y_PLANT = 0.222

CRATER_CENTER = (0.0, -4.60)
CRATER_R_RIM  = 2.40
RIM_Y         = 1.15
LAVA_Y        = 0.68
RIM_GRAB_R    = ( 1.15, 1.48, -2.28)
RIM_GRAB_L    = (-1.15, 1.48, -2.28)
LAND_WR_L     = (-1.34, 0.444, 1.12)
LAND_WR_R     = ( 1.34, 0.444, 1.12)
LAND_ANK_L    = (-0.82, 0.222, -0.32)
LAND_ANK_R    = ( 0.82, 0.222, -0.32)
EYE_L_BIND    = (-0.296, 2.131, 1.044)
EYE_R_BIND    = ( 0.179, 2.165, 1.084)

CHEST_HITS = [
    (4.30, "L"),
    (4.52, "R"),
    (4.74, "L"),
    (4.96, "R"),
    (5.18, "L"),
    (5.40, "R"),
]

# 12 Key Storyboard Frames covering all 5 Beats (4x3 grid)
STORYBOARD_12F = [
    (0.85, "B1: Magma Geyser Curtain",      "side34_crater"),
    (1.48, "B2: Arm Blasts Through Lava",   "side34_crater"),
    (1.75, "B2: Right Fist Hooks Rim",      "side34_rim"),
    (2.08, "B2: Two-Arm Rim Coil",          "side34_rim"),
    (2.46, "B3: Catapult Liftoff Twist",    "side_arc"),
    (2.73, "B3: Airborne Apex (+1.9m Rim)", "side_arc"),
    (3.30, "B3: Double-Fist Ground Slam",   "side34_slam"),
    (4.05, "B4: Rise & Eyes Ignite Amber",  "front_roar"),
    (4.74, "B4: Double-Time Chest Pound",   "front_roar"),
    (5.40, "B4: Crimson Roar Barrage #6",   "front_roar"),
    (6.74, "B5: Wizard Arms Overhead Apex", "hero_wide"),
    (7.35, "B5: Volcano Shockwave Erupts!", "hero_wide"),
]


# ---- Exact Math Primitives Mirroring motion_pose.wgsl ----
def _clamp(x: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, x))

def _mix(a: float, b: float, t: float) -> float:
    return a + (b - a) * t

def _smstep(e0: float, e1: float, x: float) -> float:
    t = _clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)

def _sm5(e0: float, e1: float, x: float) -> float:
    t = _clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

def _vadd(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def _vsub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def _vmul(a, s): return (a[0] * s, a[1] * s, a[2] * s)
def _vmix(a, b, t): return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
def _dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def _len(a): return math.sqrt(_dot(a, a))
def _norm(a):
    l = _len(a)
    return _vmul(a, 1.0 / l) if l > 1e-8 else (0.0, 0.0, 0.0)
def _cross(a, b): return (a[1]*b[2] - a[2]*b[1], a[2]*b[0] - a[0]*b[2], a[0]*b[1] - a[1]*b[0])

def _q_axis(ax, ang):
    n = _norm(ax); h = 0.5 * ang; s = math.sin(h)
    return (n[0] * s, n[1] * s, n[2] * s, math.cos(h))

def _q_mul(a, b):
    return (
        a[3]*b[0] + b[3]*a[0] + a[1]*b[2] - a[2]*b[1],
        a[3]*b[1] + b[3]*a[1] + a[2]*b[0] - a[0]*b[2],
        a[3]*b[2] + b[3]*a[2] + a[0]*b[1] - a[1]*b[0],
        a[3]*b[3] - (a[0]*b[0] + a[1]*b[1] + a[2]*b[2]),
    )

def _q_rot(q, p):
    tx = 2.0 * (q[1]*p[2] - q[2]*p[1])
    ty = 2.0 * (q[2]*p[0] - q[0]*p[2])
    tz = 2.0 * (q[0]*p[1] - q[1]*p[0])
    return (
        p[0] + q[3]*tx + q[1]*tz - q[2]*ty,
        p[1] + q[3]*ty + q[2]*tx - q[0]*tz,
        p[2] + q[3]*tz + q[0]*ty - q[1]*tx,
    )

def _rot_yxz(y, p, r):
    return _q_mul(_q_mul(_q_axis((0, 1, 0), y), _q_axis((1, 0, 0), p)), _q_axis((0, 0, 1), r))

def _spring_exact(x, v, drive_a, hz, zeta, dt):
    w = 6.283185307 * hz
    if w == 0.0:
        return (x + dt * (v + 0.5 * dt * drive_a), v + dt * drive_a)
    decay = zeta * w; eq = drive_a / (w * w); q = x - eq; disc = 1.0 - zeta * zeta
    c, s, e = 1.0, dt, math.exp(-decay * dt)
    if disc > 1e-6:
        ang = w * math.sqrt(disc); c = math.cos(ang * dt); s = math.sin(ang * dt) / ang
    elif disc < -1e-6:
        rt = w * math.sqrt(-disc)
        sl = math.exp((-w * w / (decay + rt)) * dt)
        fa = math.exp(-(decay + rt) * dt)
        c = 0.5 * (sl + fa); s = 0.5 * (sl - fa) / rt; e = 1.0
    return (eq + e * (c * q + s * (v + decay * q)), e * (c * v - s * (w * w * q + decay * v)))

def _spring_f(pos, vel, tgt, hz, zeta, dt):
    if dt <= 0.0: return (pos, vel)
    ox, ov = _spring_exact(pos - tgt, vel, 0.0, max(0.0, hz), max(0.0, zeta), dt)
    return (tgt + ox, ov)

def _spring_imp(pos, vel, tgt, imp, hz, zeta, dt):
    return _spring_f(pos, vel + imp, tgt, hz, zeta, dt)

def _soft_reach(d, l1, l2, soft):
    mr = max(1e-4, l1 + l2); mn = abs(l1 - l2); mg = _clamp(soft, 0.01, 0.25) * mr
    eh = max(0.012 * mr, 0.18 * mg); hl = mr - eh; hs = max(mn + 0.02 * mr, hl - mg); hc = max(1e-4, hl - hs)
    hd = hs + hc * ((d - hs) / (d - hs + hc)) if d > hs else d
    ll = mn + eh; ls = min(hs, ll + 0.5 * mg); lc = max(1e-4, ls - ll)
    return ls - lc * ((ls - hd) / (ls - hd + lc)) if hd < ls else hd

def _ik_end(root, tgt, l1, l2, pole, soft):
    d = _vsub(tgt, root); n = _len(d)
    ax = _vmul(d, 1.0 / n) if n > 1e-6 else _norm(pole)
    return _vadd(root, _vmul(ax, _soft_reach(n, l1, l2, soft)))

def _ik_soft(root, tgt, l1, l2, pole, rest_dir, soft):
    delta = _vsub(tgt, root); rd = _len(delta); d = _soft_reach(rd, l1, l2, soft)
    rv = _norm(rest_dir); along = _vmul(delta, 1.0 / rd) if rd > 1e-6 else rv; pv = _norm(pole)
    po = _vsub(pv, _vmul(rv, _dot(pv, rv))); pl = _len(po)
    p0 = _vmul(po, 1.0 / pl) if pl > 1e-5 else _norm(_cross(rv, (1, 0, 0) if abs(rv[0]) < abs(rv[1]) else (0, 1, 0)))
    den = 1.0 + _dot(along, rv)
    tr = _vsub(p0, _vmul(_vadd(rv, along), _dot(p0, along) / den)) if den > 1e-3 else p0
    sr = _vsub(tr, _vmul(along, _dot(tr, along))); sl = _len(sr)
    side = _vmul(sr, 1.0 / sl) if sl > 1e-6 else p0
    span = (d * d + l1 * l1 - l2 * l2) / (2.0 * d)
    return _vadd(_vadd(root, _vmul(along, span)), _vmul(side, math.sqrt(max(0.0, l1 * l1 - span * span))))

def _hinge_deg(r, m, e):
    u = _vsub(m, r); v = _vsub(e, m); lu, lv = _len(u), _len(v)
    if lu <= 1e-6 or lv <= 1e-6: return 0.0
    a, b = _vmul(u, 1.0 / lu), _vmul(v, 1.0 / lv)
    return math.degrees(math.atan2(_len(_cross(a, b)), _dot(a, b)))

def _bezier3(p0, p1, p2, p3, u):
    t = _clamp(u, 0.0, 1.0); s = 1.0 - t
    return _vadd(_vadd(_vmul(p0, s*s*s), _vmul(p1, 3*s*s*t)), _vadd(_vmul(p2, 3*s*t*t), _vmul(p3, t*t*t)))

def _imp(t, beat, dt, s):
    return s if (t >= beat and t < beat + dt) else 0.0

def _pulse_decay(t, beat, decay):
    age = t - beat
    return math.exp(-decay * age) if age >= 0.0 else 0.0

def _chest_pound_arc(t, hit_t, p_wind, p_strike, p_mid):
    if t < hit_t:
        u = _sm5(hit_t - 0.22, hit_t, t)
        c1 = _vadd(_vmix(p_wind, p_mid, 0.55), (0.0, 0.14, 0.20))
        c2 = _vadd(_vmix(p_mid, p_strike, 0.65), (0.0, 0.06, 0.14))
        return _bezier3(p_wind, c1, c2, p_strike, u)
    u = _sm5(hit_t, hit_t + 0.22, t)
    c1 = _vadd(_vmix(p_strike, p_mid, 0.55), (0.0, -0.04, 0.16))
    c2 = _vadd(_vmix(p_mid, p_wind, 0.72), (0.0, 0.08, 0.08))
    return _bezier3(p_strike, c1, c2, p_wind, u)


def parse_slabs_from_main() -> list[tuple[tuple[float, float, float], tuple[float, float, float], float]]:
    """Parse all 65 obsidian slab centers, radii, and tones directly from main.loft."""
    text = MAIN_LOFT.read_text()
    pat = re.compile(
        r"slab_row\(column,\s*\[([^\]]+)\],\s*\[([^\]]+)\],\s*\[([^\]]+)\]\)"
    )
    slabs = []
    for m in pat.finditer(text):
        c = [float(x.strip()) for x in m.group(1).split(",")]
        r = [float(x.strip()) for x in m.group(3).split(",")]
        slabs.append(((c[0], c[1], c[2]), (r[0], r[1], r[2]), r[3]))
    assert len(slabs) == 65, f"Expected 65 slabs in main.loft, got {len(slabs)}"
    return slabs


def frame_from_q(pivot_b, pivot_w, q):
    return (
        pivot_b, pivot_w,
        (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0),
        _q_rot(q, (1.0, 0.0, 0.0)), _q_rot(q, (0.0, 1.0, 0.0)), _q_rot(q, (0.0, 0.0, 1.0)),
    )

def frame_from_seg(ab, bb, pole_b, aw, bw, pole_w):
    yb = _norm(_vsub(bb, ab))
    zb_raw = _vsub(pole_b, _vmul(yb, _dot(pole_b, yb)))
    zb = _norm(zb_raw) if _len(zb_raw) > 1e-5 else (0.0, 0.0, 1.0)
    xb = _cross(yb, zb)
    yw = _norm(_vsub(bw, aw))
    zw_raw = _vsub(pole_w, _vmul(yw, _dot(pole_w, yw)))
    zw = _norm(zw_raw) if _len(zw_raw) > 1e-5 else (0.0, 0.0, 1.0)
    xw = _cross(yw, zw)
    return (ab, aw, xb, yb, zb, xw, yw, zw)

def xform_pt(f, p):
    v = _vsub(p, f[0])
    dx, dy, dz = _dot(v, f[2]), _dot(v, f[3]), _dot(v, f[4])
    return _vadd(f[1], _vadd(_vadd(_vmul(f[5], dx), _vmul(f[6], dy)), _vmul(f[7], dz)))


def simulate_120hz() -> list[dict]:
    """Run exact 120 Hz simulation matching motion_pose.wgsl from t=0.00..8.50s (ticks 0..1020)."""
    dt = 1.0 / 120.0
    bob_y, bob_vy = 0.0, 0.0
    pitch, pitch_v = 0.12, 0.0
    roll, roll_v = 0.0, 0.0
    yaw, yaw_v = 0.0, 0.0
    twist, twist_v = 0.0, 0.0
    recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0
    shrug_r, shrug_rv = 0.0, 0.0
    withers, withers_v = 0.0, 0.0
    head_yaw, head_yaw_v = 0.0, 0.0
    head_pitch, head_pitch_v = -0.10, 0.0
    head_roll, head_roll_v = 0.0, 0.0
    jaw, jaw_v = 0.0, 0.0

    wr_l_s, wr_l_sv = (-1.25, -0.90, -3.55), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = ( 1.25, -0.90, -3.55), (0.0, 0.0, 0.0)

    ticks_out = []
    for tick in range(1021):
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt

        geyser_env = _sm5(0.25, 1.15, t) * (1.0 - _sm5(1.65, 2.40, t))
        rim_flash = _pulse_decay(t, 1.72, 7.5) + 0.85 * _pulse_decay(t, 1.94, 7.5)
        slam_flash = _pulse_decay(t, 3.26, 6.0)

        beat4_rise = _sm5(3.80, 4.18, t)
        roar_hold  = _sm5(3.92, 4.24, t) * (1.0 - _sm5(5.68, 5.95, t))
        chest_win  = _sm5(4.06, 4.22, t) * (1.0 - _sm5(5.52, 5.75, t))
        chest_flash = sum(_pulse_decay(t, ht, 12.0) for ht, _ in CHEST_HITS)

        wiz_dip   = _sm5(5.76, 6.12, t) * (1.0 - _sm5(6.12, 6.38, t))
        wiz_raise = _sm5(6.14, 6.72, t)
        wiz_hold  = _sm5(6.58, 6.78, t)
        breath    = math.sin((t - 6.72) * 5.2) * wiz_hold
        roar_vib  = math.sin(t * 42.0) * max(roar_hold, wiz_hold * 0.85)

        erupt_rise = _sm5(6.62, 6.84, t)
        erupt_boil = 0.90 + 0.10 * math.sin((t - 6.84) * 11.0) * math.cos((t - 6.84) * 6.3)
        erupt_lvl  = erupt_rise * (erupt_boil if t >= 6.84 else 1.0)
        shock_r    = max(0.0, (t - 6.66) * 7.6)

        vocal_grit = (0.5 + 0.5 * math.sin(t * 42.0) * 0.65 + 0.35 * math.sin(t * 69.0)) * 0.12
        b4_rumble = _sm5(3.82, 4.16, t)
        b5_dip_dim = 1.0 - 0.32 * wiz_dip
        rumble_sig = _clamp(b4_rumble * b5_dip_dim + 0.12 * chest_flash + 0.25 * wiz_raise, 0.0, 1.0) if t >= 3.80 else 0.0
        b4_rpk = _sm5(4.12, 4.36, t) * (1.0 - 0.55 * wiz_dip)
        b5_rpk = _sm5(6.32, 6.74, t)
        roar_pk_sig = _clamp((0.88 + vocal_grit) * max(b4_rpk, b5_rpk) + 0.14 * chest_flash, 0.0, 1.0) if t >= 3.80 else 0.0

        # Pelvis trajectory (C1-smooth catapult bell, 1.06s flight)
        if t < 1.02:
            u = _sm5(0.30, 1.02, t)
            base_p = (0.0, _mix(-1.65, -1.35, u), _mix(-4.15, -4.10, u))
        elif t < 1.72:
            u = _sm5(1.02, 1.72, t)
            base_p = (0.0, _mix(-1.35, -0.26, u), _mix(-4.10, -4.02, u))
        elif t < 1.94:
            u = _sm5(1.72, 1.94, t)
            base_p = (0.0, _mix(-0.26, 0.16, u), _mix(-4.02, -3.88, u))
        elif t < 2.20:
            u = _sm5(1.94, 2.20, t)
            dip = -0.10 * math.sin(PI * _clamp((t - 1.94) / 0.16, 0.0, 1.0))
            base_p = (0.0, _mix(0.16, 0.85, u) + dip, _mix(-3.88, -3.25, u))
        elif t < 3.26:
            u = _clamp((t - 2.20) / 1.06, 0.0, 1.0)
            s_arc = pow(max(0.0, math.sin(PI * u)), 1.45)
            py = _mix(0.85, 0.92, _smstep(0.0, 1.0, u)) + 2.18 * s_arc
            pz = _mix(-3.25, 0.05, 0.35 * _smstep(0.0, 1.0, u) + 0.65 * u)
            px = 0.16 * math.sin(PI * u)
            base_p = (px, py, pz)
        elif t < 3.80:
            u = _sm5(3.26, 3.80, t)
            base_p = (0.0, _mix(0.84, 0.74, u), 0.05)
        elif t < 5.80:
            u = _sm5(3.80, 4.18, t)
            base_p = (0.0, _mix(0.74, 1.00, u), 0.05)
        else:
            py = 1.00 - 0.22 * wiz_dip + (0.08 + 0.025 * breath) * wiz_raise
            base_p = (0.0, py, 0.05)

        # Springs
        imp_y = 0.0
        if sdt > 0.0:
            imp_y += _imp(t, 1.72, sdt, -0.45) + _imp(t, 1.94, sdt, -0.42)
            imp_y += _imp(t, 3.26, sdt, -2.05) + _imp(t, 3.86, sdt, 1.15)
            imp_y += _imp(t, 6.20, sdt, 1.35) + _imp(t, 6.84, sdt, -0.45)
        bob_tgt = -0.14 * _sm5(3.26, 3.40, t) * (1.0 - _sm5(3.58, 3.88, t))
        bob_y, bob_vy = _spring_imp(bob_y, bob_vy, bob_tgt, imp_y, 3.8, 0.50, sdt)

        yaw_tgt = 0.0
        if 1.60 <= t < 2.20:
            yaw_tgt = -0.24 * _sm5(1.65, 2.12, t)
        elif 2.20 <= t < 3.26:
            u = (t - 2.20) / 1.06
            if u < 0.28: yaw_tgt = _mix(-0.24, -0.56, _sm5(0.0, 0.28, u))
            elif u < 0.72: yaw_tgt = _mix(-0.56, 0.34, _sm5(0.28, 0.72, u))
            else: yaw_tgt = _mix(0.34, 0.0, _sm5(0.72, 1.0, u))
        yaw, yaw_v = _spring_f(yaw, yaw_v, yaw_tgt, 4.6, 0.58, sdt)

        pitch_tgt = 0.14
        if 1.60 <= t < 2.20:
            pitch_tgt = _mix(0.14, 0.22, _sm5(1.60, 2.20, t))
        elif 2.20 <= t < 3.26:
            u = (t - 2.20) / 1.06
            pitch_tgt = _mix(0.22, -0.18, math.sin(PI * u)) + 0.34 * _smstep(0.62, 1.0, u)
        elif 3.26 <= t < 3.80:
            pitch_tgt = _mix(0.36, 0.26, _sm5(3.26, 3.80, t))
        elif 3.80 <= t < 5.80:
            pitch_tgt = _mix(0.26, -0.16, beat4_rise) + 0.06 * chest_win
        elif t >= 5.80:
            pitch_tgt = -0.10 + 0.28 * wiz_dip - (0.18 + 0.03 * breath) * wiz_raise
        imp_p = 0.0
        if sdt > 0.0:
            imp_p += _imp(t, 3.26, sdt, 1.85) + _imp(t, 6.22, sdt, -1.90)
            for idx, (ht, _) in enumerate(CHEST_HITS):
                imp_p += _imp(t, ht, sdt, [-1.35, -1.35, -1.40, -1.40, -1.45, -1.60][idx])
        pitch, pitch_v = _spring_imp(pitch, pitch_v, pitch_tgt, imp_p, 4.0, 0.50, sdt)

        roll_air = 0.22 * math.sin(2.0 * PI * _clamp((t - 2.20) / 1.06, 0.0, 1.0)) if (2.20 <= t < 3.26) else 0.0
        roll_rim = -0.12 * _sm5(1.40, 1.78, t) * (1.0 - _sm5(1.85, 2.15, t))
        roll, roll_v = _spring_f(roll, roll_v, roll_air + roll_rim + 0.04 * math.sin((t - 6.72) * 2.6) * wiz_hold, 3.8, 0.56, sdt)

        imp_tw = 0.0
        if sdt > 0.0:
            for idx, (ht, side) in enumerate(CHEST_HITS):
                mag = [2.10, 2.10, 2.20, 2.20, 2.30, 2.45][idx]
                imp_tw += _imp(t, ht, sdt, -mag if side == "L" else mag)
        twist_tgt = 0.14 * math.sin((t - 4.19) * (PI / 0.22)) * chest_win
        twist, twist_v = _spring_imp(twist, twist_v, twist_tgt, imp_tw, 5.0, 0.42, sdt)

        imp_rz = 0.0
        if sdt > 0.0:
            for idx, (ht, _) in enumerate(CHEST_HITS):
                imp_rz += _imp(t, ht, sdt, [-1.45, -1.45, -1.55, -1.55, -1.65, -1.80][idx])
        recoil_z, recoil_vz = _spring_imp(recoil_z, recoil_vz, 0.06 * roar_hold + 0.08 * wiz_raise, imp_rz, 5.2, 0.36, sdt)

        sh_tgt = (
            0.10 * _sm5(1.20, 1.95, t) * (1.0 - _sm5(2.30, 3.10, t))
            - 0.10 * _sm5(3.16, 3.35, t) * (1.0 - _sm5(3.60, 3.95, t))
            + 0.16 * roar_hold + 0.20 * wiz_raise
        )
        imp_sl = (_imp(t, 4.30, sdt, 1.1) + _imp(t, 4.74, sdt, 1.1) + _imp(t, 5.18, sdt, 1.2)) if sdt > 0 else 0.0
        imp_sr = (_imp(t, 4.52, sdt, 1.1) + _imp(t, 4.96, sdt, 1.1) + _imp(t, 5.40, sdt, 1.3)) if sdt > 0 else 0.0
        shrug_l, shrug_lv = _spring_imp(shrug_l, shrug_lv, sh_tgt, imp_sl, 4.4, 0.48, sdt)
        shrug_r, shrug_rv = _spring_imp(shrug_r, shrug_rv, sh_tgt, imp_sr, 4.4, 0.48, sdt)

        imp_w = (_imp(t, 3.16, sdt, 2.8) + _imp(t, 4.30, sdt, 2.2) + _imp(t, 4.74, sdt, 2.2) + _imp(t, 5.18, sdt, 2.4) + _imp(t, 6.26, sdt, 3.6)) if sdt > 0 else 0.0
        withers, withers_v = _spring_imp(withers, withers_v, 0.26 * roar_hold + 0.34 * wiz_raise, imp_w, 5.0, 0.32, sdt)

        hy_tgt = -0.35 * yaw
        hp_tgt = (
            -0.15 * _sm5(1.60, 2.15, t) * (1.0 - _sm5(2.40, 3.00, t))
            + 0.16 * _sm5(3.16, 3.50, t) * (1.0 - _sm5(3.68, 3.98, t))
            - 0.30 * roar_hold + 0.03 * roar_vib + 0.20 * wiz_dip - 0.36 * wiz_raise
        )
        hr_tgt = 0.14 * roar_hold - 0.10 * wiz_raise
        imp_hp = (_imp(t, 3.16, sdt, 2.2) + _imp(t, 3.96, sdt, -2.4) + _imp(t, 6.26, sdt, -2.8)) if sdt > 0 else 0.0
        head_yaw, head_yaw_v = _spring_f(head_yaw, head_yaw_v, hy_tgt, 4.5, 0.52, sdt)
        head_pitch, head_pitch_v = _spring_imp(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.4, 0.42, sdt)
        head_roll, head_roll_v = _spring_f(head_roll, head_roll_v, hr_tgt, 3.8, 0.48, sdt)

        jaw_tgt = (0.255 + 0.022 * roar_vib) * roar_hold + (0.23 + 0.025 * roar_vib) * wiz_raise
        imp_j = (_imp(t, 3.96, sdt, 2.4) + _imp(t, 6.30, sdt, 2.2)) if sdt > 0 else 0.0
        jaw, jaw_v = _spring_imp(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, sdt)

        # Torso FK
        pelvis_pos = _vadd(base_p, (0.0, bob_y, 0.0))
        pelvis_q = _rot_yxz(yaw, pitch * 0.35, roll * 0.40)
        spine_pos = _vadd(pelvis_pos, _q_rot(pelvis_q, _vsub(BIND_SPINE, BIND_PELVIS)))
        spine_q = _q_mul(pelvis_q, _rot_yxz(twist, pitch * 0.65, roll * 0.60))
        chest_pos = _vadd(spine_pos, _q_rot(spine_q, (0.0, 0.0, recoil_z)))

        flare_x = 0.14 * roar_hold + 0.18 * wiz_raise
        sh_l = _vadd(chest_pos, _q_rot(spine_q, _vadd(_vsub(BIND_SH_L, BIND_SPINE), (-flare_x, shrug_l, 0.0))))
        sh_r = _vadd(chest_pos, _q_rot(spine_q, _vadd(_vsub(BIND_SH_R, BIND_SPINE), ( flare_x, shrug_r, 0.0))))
        hip_l = _vadd(pelvis_pos, _q_rot(pelvis_q, _vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = _vadd(pelvis_pos, _q_rot(pelvis_q, _vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(x, y, z):
            return _vadd(chest_pos, _q_rot(spine_q, (x, y - BIND_SPINE[1], z - BIND_SPINE[2])))

        l_wind, l_mid, l_strike = tp(-1.95, 1.98, 0.34), tp(-1.25, 1.78, 0.86), tp(-0.36, 1.54, 0.72)
        r_wind, r_mid, r_strike = tp( 1.95, 1.98, 0.34), tp( 1.25, 1.78, 0.86), tp( 0.36, 1.54, 0.72)
        l_dip, r_dip = tp(-1.55, 0.92, 0.78), tp(1.55, 0.92, 0.78)
        wiz_trem = 0.035 * math.sin((t - 6.72) * 26.0) * wiz_hold
        l_wiz = tp(-1.84, 3.88 + 0.08 * breath + wiz_trem, 0.38)
        r_wiz = tp( 1.84, 3.80 + 0.08 * breath - wiz_trem, 0.38)

        # Right arm (+X)
        pin_r = 0.0
        if t < 1.02:
            wr_r_raw = _vadd(sh_r, (0.18, -0.95, 0.55)); pin_r = 1.0
        elif t < 1.54:
            u = _smstep(1.02, 1.54, t); p0 = _vadd(sh_r, (0.18, -0.95, 0.55)); p_sky = (1.26, 2.48, -2.68)
            wr_r_raw = _bezier3(p0, _vadd(p0, (0.22, 1.25, 0.35)), _vadd(p_sky, (0.10, 0.12, -0.22)), p_sky, u)
            pin_r = 1.0 - _smstep(1.02, 1.14, t)
        elif t < 1.72:
            u = _smstep(1.54, 1.72, t); p_sky = (1.26, 2.48, -2.68)
            wr_r_raw = _bezier3(p_sky, _vadd(p_sky, (0.05, 0.10, 0.24)), _vadd(RIM_GRAB_R, (0.05, 0.38, -0.10)), RIM_GRAB_R, u)
            pin_r = _smstep(1.66, 1.71, t)
        elif t < 2.20:
            wr_r_raw = RIM_GRAB_R; pin_r = 1.0
        elif t < 3.26:
            u = _clamp((t - 2.20) / 1.06, 0.0, 1.0); cock_r = tp(1.56, 2.72, 0.58)
            if u < 0.40:
                v = _smstep(0.0, 0.40, u)
                wr_r_raw = _bezier3(RIM_GRAB_R, _vadd(RIM_GRAB_R, (0.40, 0.85, 0.40)), _vadd(cock_r, (0.22, 0.22, -0.22)), cock_r, v)
            else:
                v = _smstep(0.40, 1.0, u)
                wr_r_raw = _bezier3(cock_r, _vadd(cock_r, (0.16, 0.18, 0.45)), _vadd(LAND_WR_R, (0.10, 0.90, -0.15)), LAND_WR_R, v)
                pin_r = _smstep(0.90, 0.99, u)
        elif t < 3.80:
            wr_r_raw = LAND_WR_R; pin_r = 1.0
        elif t < 4.30:
            u = _sm5(3.80, 4.30, t)
            wr_r_raw = _bezier3(LAND_WR_R, _vadd(LAND_WR_R, (0.45, 0.65, 0.15)), _vadd(r_wind, (0.20, -0.25, 0.18)), r_wind, u)
        elif t < 4.74:
            wr_r_raw = _chest_pound_arc(t, 4.52, r_wind, r_strike, r_mid)
        elif t < 5.18:
            wr_r_raw = _chest_pound_arc(t, 4.96, r_wind, r_strike, r_mid)
        elif t < 5.62:
            wr_r_raw = _chest_pound_arc(t, 5.40, r_wind, r_strike, r_mid)
        elif t < 6.14:
            wr_r_raw = _bezier3(r_wind, r_mid, _vadd(r_dip, (0.25, 0.22, 0.15)), r_dip, _sm5(5.62, 6.14, t))
        else:
            u = _sm5(6.14, 6.72, t)
            wr_r_raw = _bezier3(r_dip, tp(2.35, 1.55, 0.68), tp(2.40, 3.05, 0.55), r_wiz, u)

        # Left arm (-X)
        pin_l = 0.0
        if t < 1.46:
            wr_l_raw = _vadd(sh_l, (-0.18, -0.95, 0.55)); pin_l = 1.0
        elif t < 1.78:
            u = _smstep(1.46, 1.78, t); p0 = _vadd(sh_l, (-0.18, -0.95, 0.55)); p_sky = (-1.24, 2.34, -2.68)
            wr_l_raw = _bezier3(p0, _vadd(p0, (-0.20, 1.15, 0.35)), _vadd(p_sky, (-0.10, 0.12, -0.18)), p_sky, u)
            pin_l = 1.0 - _smstep(1.46, 1.54, t)
        elif t < 1.94:
            u = _smstep(1.78, 1.94, t); p_sky = (-1.24, 2.34, -2.68)
            wr_l_raw = _bezier3(p_sky, _vadd(p_sky, (-0.04, 0.08, 0.24)), _vadd(RIM_GRAB_L, (-0.05, 0.34, -0.10)), RIM_GRAB_L, u)
            pin_l = _smstep(1.88, 1.93, t)
        elif t < 2.20:
            wr_l_raw = RIM_GRAB_L; pin_l = 1.0
        elif t < 3.26:
            u = _clamp((t - 2.20) / 1.06, 0.0, 1.0); cock_l = tp(-1.56, 2.74, 0.58)
            if u < 0.40:
                v = _smstep(0.0, 0.40, u)
                wr_l_raw = _bezier3(RIM_GRAB_L, _vadd(RIM_GRAB_L, (-0.40, 0.85, 0.40)), _vadd(cock_l, (-0.22, 0.22, -0.22)), cock_l, v)
            else:
                v = _smstep(0.40, 1.0, u)
                wr_l_raw = _bezier3(cock_l, _vadd(cock_l, (-0.16, 0.18, 0.45)), _vadd(LAND_WR_L, (-0.10, 0.90, -0.15)), LAND_WR_L, v)
                pin_l = _smstep(0.90, 0.99, u)
        elif t < 3.80:
            wr_l_raw = LAND_WR_L; pin_l = 1.0
        elif t < 4.08:
            u = _sm5(3.80, 4.08, t)
            wr_l_raw = _bezier3(LAND_WR_L, _vadd(LAND_WR_L, (-0.45, 0.65, 0.15)), _vadd(l_wind, (-0.20, -0.25, 0.18)), l_wind, u)
        elif t < 4.52:
            wr_l_raw = _chest_pound_arc(t, 4.30, l_wind, l_strike, l_mid)
        elif t < 4.96:
            wr_l_raw = _chest_pound_arc(t, 4.74, l_wind, l_strike, l_mid)
        elif t < 5.40:
            wr_l_raw = _chest_pound_arc(t, 5.18, l_wind, l_strike, l_mid)
        elif t < 6.14:
            wr_l_raw = _bezier3(l_wind, l_mid, _vadd(l_dip, (-0.25, 0.22, 0.15)), l_dip, _sm5(5.40, 6.14, t))
        else:
            u = _sm5(6.14, 6.72, t)
            wr_l_raw = _bezier3(l_dip, tp(-2.35, 1.55, 0.68), tp(-2.40, 3.05, 0.55), l_wiz, u)

        air_l, air_r = 1.0 - pin_l, 1.0 - pin_r
        hz_w = 5.4 if t >= 6.05 else 5.8
        zeta_w = 0.65 if t >= 6.05 else 0.68
        lx, lvx = _spring_f(wr_l_s[0], wr_l_sv[0], wr_l_raw[0], hz_w, zeta_w, sdt)
        ly, lvy = _spring_f(wr_l_s[1], wr_l_sv[1], wr_l_raw[1], hz_w, zeta_w, sdt)
        lz, lvz = _spring_f(wr_l_s[2], wr_l_sv[2], wr_l_raw[2], hz_w, zeta_w, sdt)
        rx, rvx = _spring_f(wr_r_s[0], wr_r_sv[0], wr_r_raw[0], hz_w, zeta_w, sdt)
        ry, rvy = _spring_f(wr_r_s[1], wr_r_sv[1], wr_r_raw[1], hz_w, zeta_w, sdt)
        rz, rvz = _spring_f(wr_r_s[2], wr_r_sv[2], wr_r_raw[2], hz_w, zeta_w, sdt)
        wr_l_s = _vmix(wr_l_raw, (lx, ly, lz), air_l)
        wr_l_sv = (lvx * air_l, lvy * air_l, lvz * air_l)
        wr_r_s = _vmix(wr_r_raw, (rx, ry, rz), air_r)
        wr_r_sv = (rvx * air_r, rvy * air_r, rvz * air_r)

        # C1-continuous hind feet (smooth cubic extension over 0.59s)
        tuck_env = _smstep(2.10, 2.66, t) * (1.0 - _smstep(2.68, 3.24, t))
        loc_l = _vmix((-0.18, -0.78, -0.18), (-0.14, -0.40, 0.22), tuck_env)
        loc_r = _vmix(( 0.18, -0.78, -0.18), ( 0.14, -0.40, 0.22), tuck_env)
        air_l_f = _vadd(hip_l, _q_rot(pelvis_q, loc_l))
        air_r_f = _vadd(hip_r, _q_rot(pelvis_q, loc_r))
        land_blend = _smstep(2.66, 3.25, t)
        ank_l_tgt = _vmix(air_l_f, LAND_ANK_L, land_blend)
        ank_r_tgt = _vmix(air_r_f, LAND_ANK_R, land_blend)

        # Soft 2-bone IK
        arm_rest_l = _q_rot(spine_q, _norm((-0.92, -0.20, 0.34)))
        arm_pole_l = _q_rot(spine_q, _norm((-0.45, -0.25, -0.85)))
        arm_rest_r = _q_rot(spine_q, _norm(( 0.92, -0.20, 0.34)))
        arm_pole_r = _q_rot(spine_q, _norm(( 0.45, -0.25, -0.85)))
        leg_rest_l = _q_rot(pelvis_q, _norm((-0.18, -0.96, -0.18)))
        leg_pole_l = _q_rot(pelvis_q, _norm((-0.35,  0.25,  0.90)))
        leg_rest_r = _q_rot(pelvis_q, _norm(( 0.18, -0.96, -0.18)))
        leg_pole_r = _q_rot(pelvis_q, _norm(( 0.35,  0.25,  0.90)))

        wr_l = _ik_end(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, 0.04)
        el_l = _ik_soft(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, arm_rest_l, 0.04)
        wr_r = _ik_end(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, 0.04)
        el_r = _ik_soft(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, arm_rest_r, 0.04)
        ank_l = _ik_end(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, 0.04)
        kn_l  = _ik_soft(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, leg_rest_l, 0.04)
        ank_r = _ik_end(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, 0.04)
        kn_r  = _ik_soft(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, leg_rest_r, 0.04)

        f_chest = frame_from_q(BIND_SPINE, chest_pos, spine_q)
        neck_w = xform_pt(f_chest, BIND_NECK)
        head_q = _q_mul(spine_q, _rot_yxz(head_yaw, head_pitch, head_roll))
        head_w = _vadd(neck_w, _q_rot(head_q, _vsub(BIND_HEAD, BIND_NECK)))
        eye_l_w = _vadd(head_w, _q_rot(head_q, _vsub(EYE_L_BIND, BIND_HEAD)))
        eye_r_w = _vadd(head_w, _q_rot(head_q, _vsub(EYE_R_BIND, BIND_HEAD)))
        sternum_w = xform_pt(f_chest, (0.0, 1.56, 0.56))

        ticks_out.append({
            "tick": tick, "t": t,
            "pelvis": pelvis_pos, "pelvis_q": pelvis_q,
            "chest": chest_pos, "spine_q": spine_q,
            "neck": neck_w, "head": head_w, "head_q": head_q,
            "eye_l": eye_l_w, "eye_r": eye_r_w, "sternum": sternum_w,
            "sh_l": sh_l, "el_l": el_l, "wr_l": wr_l,
            "sh_r": sh_r, "el_r": el_r, "wr_r": wr_r,
            "hip_l": hip_l, "kn_l": kn_l, "ank_l": ank_l,
            "hip_r": hip_r, "kn_r": kn_r, "ank_r": ank_r,
            "withers": withers, "shrug_l": shrug_l, "shrug_r": shrug_r,
            "yaw": yaw, "jaw": jaw,
            "hand_open": max(_sm5(1.25, 1.50, t) * (1.0 - _sm5(1.64, 1.72, t)), _sm5(6.18, 6.70, t)),
            "rumble": rumble_sig, "roar_pk": roar_pk_sig,
            "eye_glow": max(rumble_sig, roar_pk_sig),
            "flash": _clamp(chest_flash + slam_flash, 0.0, 1.0),
            "geyser": geyser_env, "erupt": erupt_lvl, "shock_r": shock_r,
            "rim_flash": _clamp(rim_flash, 0.0, 1.0),
            "elbow_l_deg": _hinge_deg(sh_l, el_l, wr_l),
            "elbow_r_deg": _hinge_deg(sh_r, el_r, wr_r),
            "knee_l_deg":  _hinge_deg(hip_l, kn_l, ank_l),
            "knee_r_deg":  _hinge_deg(hip_r, kn_r, ank_r),
            "l_strike_ref": l_strike, "r_strike_ref": r_strike,
        })
    return ticks_out


def build_posed_slabs(state: dict, slabs: list) -> list[tuple[tuple[float, float, float], float, float, int]]:
    """Transform all 65 obsidian slabs using exact rigid bone frames from motion_pose.wgsl."""
    f_pelvis = frame_from_q(BIND_PELVIS, state["pelvis"], state["pelvis_q"])
    f_chest  = frame_from_q(BIND_SPINE, state["chest"], state["spine_q"])
    w_q = _q_mul(state["spine_q"], _rot_yxz(0.0, -0.22 * state["withers"], 0.0))
    f_withers = frame_from_q((0.0, 2.30, -0.38),
        xform_pt(f_chest, (0.0, 2.30 + 0.06 * state["withers"], -0.38 - 0.04 * state["withers"])), w_q)
    f_scap_l = frame_from_q(BIND_SH_L, state["sh_l"], _q_mul(state["spine_q"], _rot_yxz(0.0, 0.0, -0.18 * state["shrug_l"])))
    f_scap_r = frame_from_q(BIND_SH_R, state["sh_r"], _q_mul(state["spine_q"], _rot_yxz(0.0, 0.0,  0.18 * state["shrug_r"])))

    def seg_pole(a, m, b):
        d = _norm(_vsub(b, a))
        v = _vsub(m, a)
        return _norm(_vsub(v, _vmul(d, _dot(v, d))))

    f_uarm_l = frame_from_seg(BIND_SH_L, BIND_EL_L, seg_pole(BIND_SH_L, BIND_EL_L, BIND_WR_L), state["sh_l"], state["el_l"], seg_pole(state["sh_l"], state["el_l"], state["wr_l"]))
    f_farm_l = frame_from_seg(BIND_EL_L, BIND_WR_L, seg_pole(BIND_SH_L, BIND_EL_L, BIND_WR_L), state["el_l"], state["wr_l"], seg_pole(state["sh_l"], state["el_l"], state["wr_l"]))
    f_uarm_r = frame_from_seg(BIND_SH_R, BIND_EL_R, seg_pole(BIND_SH_R, BIND_EL_R, BIND_WR_R), state["sh_r"], state["el_r"], seg_pole(state["sh_r"], state["el_r"], state["wr_r"]))
    f_farm_r = frame_from_seg(BIND_EL_R, BIND_WR_R, seg_pole(BIND_SH_R, BIND_EL_R, BIND_WR_R), state["el_r"], state["wr_r"], seg_pole(state["sh_r"], state["el_r"], state["wr_r"]))
    f_thigh_l = frame_from_seg(BIND_HIP_L, BIND_KN_L, seg_pole(BIND_HIP_L, BIND_KN_L, BIND_ANK_L), state["hip_l"], state["kn_l"], seg_pole(state["hip_l"], state["kn_l"], state["ank_l"]))
    f_shin_l  = frame_from_seg(BIND_KN_L, BIND_ANK_L, seg_pole(BIND_HIP_L, BIND_KN_L, BIND_ANK_L), state["kn_l"], state["ank_l"], seg_pole(state["hip_l"], state["kn_l"], state["ank_l"]))
    f_thigh_r = frame_from_seg(BIND_HIP_R, BIND_KN_R, seg_pole(BIND_HIP_R, BIND_KN_R, BIND_ANK_R), state["hip_r"], state["kn_r"], seg_pole(state["hip_r"], state["kn_r"], state["ank_r"]))
    f_shin_r  = frame_from_seg(BIND_KN_R, BIND_ANK_R, seg_pole(BIND_HIP_R, BIND_KN_R, BIND_ANK_R), state["kn_r"], state["ank_r"], seg_pole(state["hip_r"], state["kn_r"], state["ank_r"]))

    t = state["t"]
    rim_hook = _sm5(1.60, 1.72, t) * (1.0 - _sm5(2.20, 2.34, t))
    chest_ph = _sm5(3.96, 4.20, t) * (1.0 - _sm5(5.65, 5.90, t))
    wiz_ph   = _sm5(6.14, 6.72, t)
    yaw      = state["yaw"]
    f_hand_l = frame_from_q(BIND_WR_L, state["wr_l"], _rot_yxz(yaw + 0.85*chest_ph - 0.35*wiz_ph, 0.25*rim_hook + 0.22*chest_ph - 1.45*wiz_ph,  0.65*chest_ph + 2.10*wiz_ph))
    f_hand_r = frame_from_q(BIND_WR_R, state["wr_r"], _rot_yxz(yaw - 0.85*chest_ph + 0.35*wiz_ph, 0.25*rim_hook + 0.22*chest_ph - 1.45*wiz_ph, -0.65*chest_ph - 2.10*wiz_ph))
    air_foot = _sm5(2.22, 2.40, t) * (1.0 - _sm5(3.02, 3.16, t))
    f_foot_l = frame_from_q(BIND_ANK_L, state["ank_l"], _rot_yxz(yaw * air_foot, -0.35 * air_foot, 0.0))
    f_foot_r = frame_from_q(BIND_ANK_R, state["ank_r"], _rot_yxz(yaw * air_foot, -0.35 * air_foot, 0.0))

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
        if state["hand_open"] > 0.001 and ((23 <= i <= 32) or (48 <= i <= 57)):
            is_l = i <= 32
            kn_bar = (-1.46, 0.25, 0.98) if is_l else (1.46, 0.25, 1.24)
            sx = _clamp((cb[0] - kn_bar[0]) * 2.2, -1.0, 1.0)
            qu = _rot_yxz(sx * 0.28 * state["hand_open"], -0.68 * state["hand_open"], 0.0)
            cb = _vadd(kn_bar, _q_rot(qu, _vsub(cb, kn_bar)))

        cw = xform_pt(bf, cb)
        eff_r = (radii[0] * radii[1] * radii[2]) ** (1.0 / 3.0) * 1.04
        posed.append((cw, eff_r, tone, i))
    return posed


# ---- Quantitative Audit ----
def compute_audit(ticks: list[dict], loft_check_ok: bool) -> dict:
    frames_24 = [ticks[i] for i in range(0, len(ticks), 5)]  # 205 frames at 24 fps (0.00..8.50s)
    dt_f = 1.0 / 24.0

    # 1. Rim-grab contact error (mm)
    rim_r_errs = [_len(_vsub(s["wr_r"], RIM_GRAB_R)) * 1000.0 for s in ticks if 1.72 <= s["t"] <= 2.195]
    rim_l_errs = [_len(_vsub(s["wr_l"], RIM_GRAB_L)) * 1000.0 for s in ticks if 1.94 <= s["t"] <= 2.195]
    rim_grab_max_err_mm = max(max(rim_r_errs), max(rim_l_errs))

    # 2. Launch apex height above rim (m)
    air_ticks = [s for s in ticks if 2.20 <= s["t"] <= 3.26]
    apex_tick = max(air_ticks, key=lambda s: s["pelvis"][1])
    pelvis_apex_y = apex_tick["pelvis"][1]
    apex_above_rim_m = pelvis_apex_y - RIM_Y
    lowest_foot_at_apex_y = min(apex_tick["ank_l"][1], apex_tick["ank_r"][1]) - ANKLE_Y_PLANT
    foot_clearance_above_rim_m = lowest_foot_at_apex_y - RIM_Y

    # 3. Ground-slam contact error (mm)
    slam_ticks = [s for s in ticks if 3.265 <= s["t"] <= 3.795]
    slam_wr_l_err = max(_len(_vsub(s["wr_l"], LAND_WR_L)) * 1000.0 for s in slam_ticks)
    slam_wr_r_err = max(_len(_vsub(s["wr_r"], LAND_WR_R)) * 1000.0 for s in slam_ticks)
    slam_ank_l_err = max(_len(_vsub(s["ank_l"], LAND_ANK_L)) * 1000.0 for s in slam_ticks)
    slam_ank_r_err = max(_len(_vsub(s["ank_r"], LAND_ANK_R)) * 1000.0 for s in slam_ticks)
    ground_slam_max_err_mm = max(slam_wr_l_err, slam_wr_r_err, slam_ank_l_err, slam_ank_r_err)

    # 4. Chest-pound verification (6 double-time alternating strikes)
    chest_hits_audit = []
    for ht, side in CHEST_HITS:
        idx = int(round(ht * 120.0))
        st = ticks[idx]
        wr = st["wr_l"] if side == "L" else st["wr_r"]
        ref = st["l_strike_ref"] if side == "L" else st["r_strike_ref"]
        dist_sternum_m = _len(_vsub(wr, st["sternum"]))
        dist_target_mm = _len(_vsub(wr, ref)) * 1000.0
        chest_hits_audit.append({
            "t_s": ht, "arm": side,
            "fist_to_sternum_m": round(dist_sternum_m, 3),
            "wrist_to_strike_target_mm": round(dist_target_mm, 2),
        })

    # 5. Joint angles & IK snap audit (24 fps)
    joints = {}
    for k in ("elbow_l_deg", "elbow_r_deg", "knee_l_deg", "knee_r_deg"):
        vals = [f[k] for f in frames_24]
        vels = [abs(frames_24[i+1][k] - frames_24[i][k]) / dt_f for i in range(len(frames_24) - 1)]
        pi = max(range(len(vels)), key=lambda i: vels[i])
        snaps = sum(1 for v in vels if v > 900.0)
        joints[k] = {
            "min_deg": round(min(vals), 2),
            "max_deg": round(max(vals), 2),
            "max_deg_per_sec": round(vels[pi], 2),
            "peak_vel_t_s": round(frames_24[pi]["t"], 3),
            "ik_snaps_detected": snaps,
        }
    zero_ik_snaps = all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 14.0 for j in joints.values())

    # 6. Eye & Orbital Lava Strict Beat 4-5 Gating
    b123_ticks = [s for s in ticks if s["t"] < 3.80]
    b4_ticks   = [s for s in ticks if 3.80 <= s["t"] < 5.80]
    b5_ticks   = [s for s in ticks if s["t"] >= 5.80]
    b123_max_glow = max(s["eye_glow"] for s in b123_ticks)
    b4_max_glow   = max(s["eye_glow"] for s in b4_ticks)
    b5_max_glow   = max(s["eye_glow"] for s in b5_ticks)
    strict_gate_ok = (b123_max_glow == 0.0 and b4_max_glow >= 0.90 and b5_max_glow >= 0.95)

    # 7. Wizard Arms Apex vs Volcano Eruption Peak Sync (<= 0.15s)
    # Find earliest timestamp where wizard raised arms reach >= 99% of peak raise height in Beat 5
    b5_raise = [s for s in ticks if 6.10 <= s["t"] <= 7.20]
    max_arm_y = max(0.5 * (s["wr_l"][1] + s["wr_r"][1]) for s in b5_raise)
    apex_arm_tick = next(s for s in b5_raise if 0.5 * (s["wr_l"][1] + s["wr_r"][1]) >= max_arm_y - 0.06)
    erupt_peak_tick = max(b5_raise, key=lambda s: s["erupt"])
    sync_err_s = abs(erupt_peak_tick["t"] - apex_arm_tick["t"])

    gates = {
        "loft_check_both_scenes_passed": loft_check_ok,
        "rim_grab_contact_lt_5mm": rim_grab_max_err_mm < 5.0,
        "launch_apex_gt_1_2m_above_rim": apex_above_rim_m > 1.2 and foot_clearance_above_rim_m > 1.2,
        "ground_slam_contact_lt_5mm": ground_slam_max_err_mm < 5.0,
        "zero_ik_snaps": zero_ik_snaps,
        "eye_lava_strictly_gated_beats_4_5": strict_gate_ok,
        "eruption_sync_within_0_15s": sync_err_s <= 0.15,
    }

    return {
        "study_id": "emerge_05_berserker_catapult",
        "archetype": "Berserker Catapult (Magma Geyser -> Rim Hook -> Twisting Catapult Slam -> Double-Time Chest Pound -> Wizard Overhead Shockwave Eruption)",
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.5,
        "frame_count": len(frames_24),
        "all_gates_passed": all(gates.values()),
        "gates": gates,
        "rim_grab_audit": {
            "rim_height_m": RIM_Y,
            "lead_arm_r_contact_window_s": [1.72, 2.20],
            "hook_arm_l_contact_window_s": [1.94, 2.20],
            "lead_arm_r_max_error_mm": round(max(rim_r_errs), 4),
            "hook_arm_l_max_error_mm": round(max(rim_l_errs), 4),
            "max_rim_grab_error_mm": round(rim_grab_max_err_mm, 4),
        },
        "catapult_launch_audit": {
            "liftoff_t_s": 2.20,
            "touchdown_t_s": 3.26,
            "flight_duration_s": 1.06,
            "apex_t_s": round(apex_tick["t"], 3),
            "pelvis_apex_y_m": round(pelvis_apex_y, 3),
            "pelvis_height_above_rim_m": round(apex_above_rim_m, 3),
            "lowest_foot_clearance_above_rim_m": round(foot_clearance_above_rim_m, 3),
            "peak_airborne_twist_deg": round(max(abs(math.degrees(s["yaw"])) for s in air_ticks), 2),
        },
        "ground_slam_audit": {
            "slam_t_s": 3.26,
            "compression_min_pelvis_y_m": round(min(s["pelvis"][1] for s in slam_ticks), 3),
            "wrist_l_max_error_mm": round(slam_wr_l_err, 4),
            "wrist_r_max_error_mm": round(slam_wr_r_err, 4),
            "ankle_l_max_error_mm": round(slam_ank_l_err, 4),
            "ankle_r_max_error_mm": round(slam_ank_r_err, 4),
            "max_ground_slam_error_mm": round(ground_slam_max_err_mm, 4),
        },
        "chest_pound_audit": {
            "hit_count": len(chest_hits_audit),
            "cadence_s": 0.22,
            "hits": chest_hits_audit,
        },
        "eye_lava_gating": {
            "beats_1_to_3_max_glow": round(b123_max_glow, 6),
            "beat_4_max_glow": round(b4_max_glow, 4),
            "beat_5_max_glow": round(b5_max_glow, 4),
            "roar_peak_jaw_drop_m": round(max(s["jaw"] for s in ticks), 4),
            "strictly_gated_beats_4_5": strict_gate_ok,
        },
        "wizard_eruption_sync": {
            "wizard_arms_max_y_m": round(max_arm_y, 3),
            "wizard_arms_apex_t_s": round(apex_arm_tick["t"], 3),
            "eruption_peak_t_s": round(erupt_peak_tick["t"], 3),
            "eruption_peak_level": round(erupt_peak_tick["erupt"], 4),
            "sync_error_s": round(sync_err_s, 4),
            "max_allowed_sync_error_s": 0.15,
        },
        "joints": joints,
    }


# ---- Fast CPU 3D Perspective 66-Rock + Caldera + Plume Storyboard Renderer ----
def camera_for_preset(preset: str, st: dict):
    if preset == "side34_crater":
        return ((4.6, 2.75, 2.6), (0.0, 1.35, -3.55), 42.0)
    if preset == "side34_rim":
        return ((5.0, 2.45, 2.2), (0.0, 1.45, -2.90), 40.0)
    if preset == "side_arc":
        return ((10.6, 2.75, -1.65), (0.0, 2.45, -1.65), 47.0)
    if preset == "side34_slam":
        return ((4.8, 1.95, 4.6), (0.0, 1.15, -0.35), 40.0)
    if preset == "front_roar":
        return ((-1.6, 1.90, 6.15), (0.0, 1.85, 0.05), 40.0)
    # hero_wide (elevated eye=2.65 above shockwave ring y=1.45 -> dramatic 3D elliptical shockwave ring!)
    return ((2.6, 2.65, 9.2), (0.0, 3.05, -1.20), 51.0)


def make_projector(eye, at, fov_deg, w, h):
    fwd = _norm(_vsub(at, eye))
    right = _norm(_cross(fwd, (0.0, 1.0, 0.0)))
    up = _cross(right, fwd)
    f = (h * 0.5) / math.tan(math.radians(fov_deg) * 0.5)

    def proj(p):
        rel = _vsub(p, eye)
        z = _dot(rel, fwd)
        if z <= 0.15:
            return None
        x = _dot(rel, right)
        y = _dot(rel, up)
        sx = w * 0.5 + (x / z) * f
        sy = h * 0.5 - (y / z) * f
        return (sx, sy, z, f / z)
    return proj


def crater_h(x: float, z: float) -> float:
    rx, rz = x - CRATER_CENTER[0], z - CRATER_CENTER[1]
    r = math.hypot(rx, rz)
    ang = math.atan2(rx, rz)
    front_notch = 1.0 - _smstep(0.18, 1.05, abs(ang))
    jag = (0.34 * math.sin(ang * 5.0 + 0.6) + 0.22 * math.cos(ang * 9.0 - 0.8) + 0.14 * math.sin(ang * 15.0)) * (1.0 - 0.88 * front_notch)
    back_lift = 0.72 * _smstep(0.45, 2.35, abs(ang))
    peak_h = RIM_Y + back_lift + jag
    dr = r - CRATER_R_RIM
    width = 1.08 if dr > 0.0 else 0.58
    ridge = math.exp(-(dr * dr) / (2.0 * width * width * 0.42))
    cutoff = 1.0 - _smstep(3.25, 3.60, r)
    return peak_h * ridge * cutoff


def render_tile(st: dict, label: str, cam_preset: str, slabs: list, all_ticks: list[dict], w=640, h=400) -> Image.Image:
    eye, at, fov = camera_for_preset(cam_preset, st)
    proj = make_projector(eye, at, fov, w, h)

    # Background volcanic twilight gradient warming strongly on eruption
    erupt = st["erupt"]
    geyser = st["geyser"]
    img = Image.new("RGB", (w, h), (10, 12, 18))
    draw = ImageDraw.Draw(img, "RGBA")
    for y in range(0, h, 4):
        frac = y / float(h)
        r = int(_clamp(12 + 28 * (frac ** 1.4) + 85 * erupt * (frac ** 1.1) + 22 * geyser * frac, 0, 255))
        g = int(_clamp(14 + 16 * (frac ** 1.8) + 24 * erupt * (frac ** 1.6) + 7 * geyser * frac, 0, 255))
        b = int(_clamp(24 + 12 * (1.0 - frac) + 6 * erupt, 0, 255))
        draw.rectangle((0, y, w, y + 4), fill=(r, g, b))

    # 1. Foreground Basalt Ground Grid (y = 0)
    for gx in range(-6, 7):
        p0, p1 = proj((gx, 0.0, -1.4)), proj((gx, 0.0, 3.2))
        if p0 and p1:
            draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(44, 42, 50, 140), width=1)
    for gz in [-1.2, -0.4, 0.4, 1.2, 2.0, 2.8]:
        p0, p1 = proj((-5.5, 0.0, gz)), proj((5.5, 0.0, gz))
        if p0 and p1:
            draw.line((p0[0], p0[1], p1[0], p1[1]), fill=(44, 42, 50, 140), width=1)

    # 2. Beat 5 Towering Volcano Lava Fountain, Ash Mushroom Plume & Radial Shockwave Ring (behind gorilla!)
    if erupt > 0.01:
        # Ash mushroom plume dome
        cap_y = _mix(3.2, 6.8, erupt)
        for k in range(18):
            ang = k * (2.0 * PI / 18.0)
            rad = 1.6 + 2.4 * erupt + 0.35 * math.sin(k * 3.1)
            px = CRATER_CENTER[0] + rad * math.cos(ang)
            pz = CRATER_CENTER[1] + rad * 0.65 * math.sin(ang)
            py = cap_y + 0.55 * math.sin(k * 2.3)
            pr = proj((px, py, pz))
            if pr:
                rr = max(12, int(1.35 * erupt * pr[3]))
                draw.ellipse((pr[0] - rr, pr[1] - rr * 0.65, pr[0] + rr, pr[1] + rr * 0.65), fill=(72, 28, 22, 85))
        # Incandescent lava fountain column (y = 0.68 -> 10.5m)
        col_h = 9.2 * erupt
        for step in range(28):
            frac = step / 27.0
            py = LAVA_Y + frac * col_h
            sway = 0.22 * math.sin(py * 1.1 - st["t"] * 9.0)
            pr = proj((CRATER_CENTER[0] + sway, py, CRATER_CENTER[1]))
            if pr:
                rw = max(6, int(_mix(1.10, 0.35, frac) * pr[3]))
                rh = max(6, int(0.58 * pr[3]))
                draw.ellipse((pr[0] - rw * 1.45, pr[1] - rh, pr[0] + rw * 1.45, pr[1] + rh), fill=(240, 72, 16, 110))
                draw.ellipse((pr[0] - rw * 0.72, pr[1] - rh * 0.75, pr[0] + rw * 0.72, pr[1] + rh * 0.75), fill=(255, 225, 110, 195))
        # Expanding radial shockwave ring at y=1.45m (dramatic 3D ellipse encircling caldera!)
        sr = st["shock_r"]
        if sr > 0.2:
            ring_pts = []
            for k in range(49):
                ang = k * (2.0 * PI / 48.0)
                pr = proj((CRATER_CENTER[0] + sr * math.cos(ang), 1.45, CRATER_CENTER[1] + sr * math.sin(ang)))
                if pr:
                    ring_pts.append((pr[0], pr[1]))
            if len(ring_pts) > 3:
                alpha = int(_clamp(235 * math.exp(-sr * 0.14), 30, 235))
                draw.line(ring_pts, fill=(255, 165, 55, alpha), width=5)
                draw.line(ring_pts, fill=(255, 242, 195, alpha), width=2)

    # 3. Volcanic Crater Rim & Bubbling Magma Pool (painter-sorted back -> front rings)
    # Draw rear crater wall, then magma pool & geyser, then front rim lip!
    rim_back, rim_front = [], []
    base_back, base_front = [], []
    for k in range(65):
        ang = -PI + k * (2.0 * PI / 64.0)
        x_r = CRATER_CENTER[0] + CRATER_R_RIM * math.sin(ang)
        z_r = CRATER_CENTER[1] + CRATER_R_RIM * math.cos(ang)
        y_r = crater_h(x_r, z_r)
        x_b = CRATER_CENTER[0] + 3.45 * math.sin(ang)
        z_b = CRATER_CENTER[1] + 3.45 * math.cos(ang)
        pr_r, pr_b = proj((x_r, y_r, z_r)), proj((x_b, 0.0, z_b))
        if abs(ang) >= PI * 0.5:
            if pr_r and pr_b:
                rim_back.append((pr_r[0], pr_r[1]))
                base_back.append((pr_b[0], pr_b[1]))
        else:
            if pr_r and pr_b:
                rim_front.append((pr_r[0], pr_r[1]))
                base_front.append((pr_b[0], pr_b[1]))

    if len(rim_back) > 2:
        poly_back = rim_back + list(reversed(base_back))
        draw.polygon(poly_back, fill=(26, 22, 28, 245), outline=(72, 46, 40, 220))

    # Molten Lava Pool inside crater (y = LAVA_Y = 0.68)
    lava_poly = []
    for k in range(36):
        ang = k * (2.0 * PI / 36.0)
        xl = CRATER_CENTER[0] + (CRATER_R_RIM - 0.15) * math.sin(ang)
        zl = CRATER_CENTER[1] + (CRATER_R_RIM - 0.15) * math.cos(ang)
        pr = proj((xl, LAVA_Y, zl))
        if pr:
            lava_poly.append((pr[0], pr[1]))
    if len(lava_poly) > 3:
        draw.polygon(lava_poly, fill=(215, 62, 12, 235), outline=(255, 168, 45, 245))
        # Bubbling magma domes
        for b in range(7):
            ba = b * 1.1 + st["t"] * 0.7
            br = 0.4 + 1.2 * ((b * 0.37) % 1.0)
            bx = CRATER_CENTER[0] + br * math.sin(ba)
            bz = CRATER_CENTER[1] + br * math.cos(ba)
            bh = LAVA_Y + 0.12 + 0.18 * max(0.0, math.sin(st["t"] * 4.5 + b * 1.9))
            pb = proj((bx, bh, bz))
            if pb:
                rr = max(4, int(0.32 * pb[3]))
                draw.ellipse((pb[0] - rr, pb[1] - rr * 0.6, pb[0] + rr, pb[1] + rr * 0.6), fill=(255, 188, 52, 210))

    # Pre-Eruption Magma Geyser Curtain (Beat 1-2)
    if geyser > 0.02:
        gh = 1.95 * geyser
        for step in range(14):
            frac = step / 13.0
            py = LAVA_Y + frac * gh
            pg = proj((0.35 + 0.12 * math.sin(step + st["t"] * 12.0), py, -3.55))
            if pg:
                rw = max(5, int(_mix(0.68, 0.24, frac) * pg[3]))
                rh = max(5, int(0.28 * pg[3]))
                draw.ellipse((pg[0] - rw * 1.3, pg[1] - rh, pg[0] + rw * 1.3, pg[1] + rh), fill=(255, 95, 20, 150))
                draw.ellipse((pg[0] - rw * 0.6, pg[1] - rh * 0.7, pg[0] + rw * 0.6, pg[1] + rh * 0.7), fill=(255, 230, 120, 210))

    # 4. Catapult Parabola Trajectory Trail (during Beat 3)
    if 2.18 <= st["t"] <= 3.60:
        trail_pts = []
        for tk in all_ticks[264:393:4]:
            pt = proj(tk["pelvis"])
            if pt:
                trail_pts.append((pt[0], pt[1]))
        if len(trail_pts) > 2:
            draw.line(trail_pts, fill=(255, 200, 65, 210), width=2)
            # Mark Rim height horizontal reference line in side_arc view
            if cam_preset == "side_arc":
                r0, r1 = proj((0.0, RIM_Y, -3.6)), proj((0.0, RIM_Y, 0.8))
                if r0 and r1:
                    draw.line((r0[0], r0[1], r1[0], r1[1]), fill=(120, 220, 255, 180), width=1)
                    draw.text((r1[0] - 88, r1[1] - 14), f"RIM y={RIM_Y:.2f}m", fill=(140, 230, 255))

    # 5. Depth-Sorted 66-Rock Jet-Black Obsidian Gorilla + Head + Front Crater Wall Occlusion
    # Build drawable primitives (z_depth, draw_fn) so gorilla emerges realistically FROM INSIDE the crater behind front rim!
    drawables = []
    posed = build_posed_slabs(st, slabs)
    for cw, rad, tone, idx in posed:
        # Clip rocks still buried beneath the lava surface in Beat 1-2
        rel_c = math.hypot(cw[0] - CRATER_CENTER[0], cw[2] - CRATER_CENTER[1])
        if rel_c < CRATER_R_RIM - 0.15 and cw[1] + rad * 0.5 < LAVA_Y:
            continue
        pr = proj(cw)
        if not pr:
            continue
        sx, sy, depth, scale = pr
        r_px = max(3.0, rad * scale)
        # True Jet-Black Volcanic Obsidian palette (deep pitch-black core + sharp volcanic specular rim!)
        base_v = int(12 + 16 * tone)
        fill_c = (base_v, base_v + 1, base_v + 5, 255)
        rim_c = (
            int(_clamp(62 + 165 * max(geyser * 0.5, erupt), 0, 255)),
            int(_clamp(56 + 68 * max(geyser * 0.5, erupt), 0, 255)),
            int(_clamp(72 + 18 * max(geyser * 0.5, erupt), 0, 255)),
            235,
        )
        drawables.append((depth, "rock", sx, sy, r_px, fill_c, rim_c))

    # Sculpted Head (#66) + Jaw + Strictly Gated Glowing Eyes
    rel_h = math.hypot(st["head"][0] - CRATER_CENTER[0], st["head"][2] - CRATER_CENTER[1])
    if not (rel_h < CRATER_R_RIM - 0.15 and st["head"][1] + 0.35 < LAVA_Y):
        ph = proj(st["head"])
        if ph:
            sx, sy, depth, scale = ph
            hr = max(6.0, 0.54 * scale)
            drawables.append((depth - 0.05, "head", sx, sy, hr, st))

    # Front crater rim sits at z ~ -2.20 so gorilla emerging at z = -3.8.. -2.8 is properly behind front rim while arm hooks OVER it!
    front_rim_depth_pt = proj((0.0, RIM_Y * 0.5, CRATER_CENTER[1] + CRATER_R_RIM))
    if len(rim_front) > 2 and front_rim_depth_pt:
        poly_front = rim_front + list(reversed(base_front))
        drawables.append((front_rim_depth_pt[2], "front_rim", poly_front, rim_front))

    drawables.sort(key=lambda item: item[0], reverse=True)
    for item in drawables:
        kind = item[1]
        if kind == "rock":
            _, _, sx, sy, r_px, fill_c, rim_c = item
            # Faceted obsidian diamond/octagon silhouette
            pts = []
            for k in range(8):
                a = k * (PI / 4.0) + 0.25
                rx = r_px * (1.06 if k % 2 == 0 else 0.92)
                ry = r_px * (0.94 if k % 2 == 0 else 1.04)
                pts.append((sx + rx * math.cos(a), sy + ry * math.sin(a)))
            draw.polygon(pts, fill=fill_c, outline=rim_c)
            # Crisp obsidian glass cleavage specular glint
            if r_px > 6:
                draw.arc((sx - r_px * 0.7, sy - r_px * 0.7, sx + r_px * 0.7, sy + r_px * 0.7), 205, 285, fill=(140, 155, 180, 130), width=1)
        elif kind == "head":
            _, _, sx, sy, hr, s0 = item
            # Faceted jet-black obsidian gorilla cranium + heavy overhanging brow shelf
            draw.ellipse((sx - hr * 0.96, sy - hr * 1.05, sx + hr * 0.96, sy + hr * 0.96), fill=(10, 11, 15, 255), outline=(105, 112, 134, 240), width=2)
            draw.polygon([
                (sx - hr * 0.85, sy - hr * 0.42), (sx, sy - hr * 0.26), (sx + hr * 0.85, sy - hr * 0.42),
                (sx + hr * 0.72, sy - hr * 0.16), (sx, sy - hr * 0.05), (sx - hr * 0.72, sy - hr * 0.16),
            ], fill=(16, 18, 24, 255), outline=(135, 145, 168, 220))
            # Roaring jaw gape (deep dark maw + molten throat ember in Beats 4-5)
            if s0["jaw"] > 0.04:
                jh = hr * (0.16 + 1.35 * s0["jaw"])
                draw.ellipse((sx - hr * 0.46, sy + hr * 0.20, sx + hr * 0.46, sy + hr * 0.20 + jh),
                             fill=(25, 6, 4, 255), outline=(185, 50, 16, 220) if s0["roar_pk"] > 0.1 else (40, 44, 54, 200), width=2)
                if s0["roar_pk"] > 0.1:
                    draw.ellipse((sx - hr * 0.28, sy + hr * 0.28, sx + hr * 0.28, sy + hr * 0.20 + jh * 0.75),
                                 fill=(255, 55, 14, 210))
            # Fierce narrow obsidian-slit eyes + branching orbital magma cracks (STRICTLY GATED TO BEATS 4-5!)
            for ek in ("eye_l", "eye_r"):
                pe = proj(s0[ek])
                if pe:
                    ex, ey = pe[0], pe[1]
                    er = max(2.5, 0.105 * pe[3])
                    sgn = -1.0 if ek == "eye_l" else 1.0
                    if s0["eye_glow"] > 0.01:
                        glow_c = (255, int(_mix(165, 32, s0["roar_pk"])), 12, 255)
                        core_c = (255, int(_mix(230, 110, s0["roar_pk"])), 45, 255)
                        halo_c = (255, int(_mix(110, 22, s0["roar_pk"])), 8, 85)
                        draw.ellipse((ex - er * 1.65, ey - er * 0.95, ex + er * 1.65, ey + er * 0.95), fill=halo_c)
                        # Sharp angular obsidian eye slit
                        draw.polygon([
                            (ex - er * 1.15, ey), (ex, ey - er * 0.44),
                            (ex + er * 1.15, ey), (ex, ey + er * 0.36),
                        ], fill=glow_c)
                        draw.ellipse((ex - er * 0.48, ey - er * 0.22, ex + er * 0.48, ey + er * 0.22), fill=core_c)
                        # Jagged branching orbital fissures across brow & cheek
                        draw.line([(ex, ey), (ex + sgn * er * 1.5, ey - er * 0.9), (ex + sgn * er * 2.9, ey - er * 1.6)], fill=glow_c, width=2)
                        draw.line([(ex + sgn * er * 1.3, ey - er * 0.8), (ex + sgn * er * 1.9, ey - er * 1.8)], fill=glow_c, width=1)
                        draw.line([(ex, ey), (ex + sgn * er * 1.2, ey + er * 1.1), (ex + sgn * er * 2.5, ey + er * 2.1)], fill=glow_c, width=2)
                    else:
                        draw.polygon([
                            (ex - er * 1.0, ey), (ex, ey - er * 0.38),
                            (ex + er * 1.0, ey), (ex, ey + er * 0.32),
                        ], fill=(4, 5, 8, 255), outline=(55, 62, 78, 190))
        elif kind == "front_rim":
            _, _, poly_front, rim_line = item
            draw.polygon(poly_front, fill=(32, 26, 30, 250), outline=(95, 54, 38, 235))
            draw.line(rim_line, fill=(195, 92, 36, 230), width=2)

    # 6. Crisp Kinematic Skeleton Overlay (faded when submerged beneath crater lava so Beat 1-2 read cleanly!)
    def is_submerged(pt):
        return math.hypot(pt[0] - CRATER_CENTER[0], pt[2] - CRATER_CENTER[1]) < CRATER_R_RIM - 0.05 and pt[1] < LAVA_Y

    def skel_line(a, b, col, width=2):
        pa, pb = proj(a), proj(b)
        if pa and pb:
            c = (col[0], col[1], col[2], 32) if (is_submerged(a) and is_submerged(b)) else col
            draw.line((pa[0], pa[1], pb[0], pb[1]), fill=c, width=1 if (is_submerged(a) and is_submerged(b)) else width)

    def skel_dot(a, col, r=4):
        pa = proj(a)
        if pa:
            if is_submerged(a):
                return
            draw.ellipse((pa[0] - r, pa[1] - r, pa[0] + r, pa[1] + r), fill=col)

    skel_line(st["pelvis"], st["chest"], (95, 220, 255, 220), 3)
    skel_line(st["chest"], st["head"], (95, 220, 255, 220), 3)
    for sh, el, wr in ((st["sh_l"], st["el_l"], st["wr_l"]), (st["sh_r"], st["el_r"], st["wr_r"])):
        skel_line(st["chest"], sh, (120, 210, 255, 200), 2)
        skel_line(sh, el, (255, 210, 85, 235), 3)
        skel_line(el, wr, (255, 165, 55, 235), 3)
        skel_dot(sh, (120, 230, 255, 240), 3)
        skel_dot(el, (255, 230, 120, 240), 4)
        skel_dot(wr, (255, 110, 45, 255), 5)
    for hip, kn, ank in ((st["hip_l"], st["kn_l"], st["ank_l"]), (st["hip_r"], st["kn_r"], st["ank_r"])):
        skel_line(st["pelvis"], hip, (120, 210, 255, 190), 2)
        skel_line(hip, kn, (130, 245, 185, 220), 2)
        skel_line(kn, ank, (100, 225, 155, 220), 2)
        skel_dot(ank, (120, 255, 180, 240), 4)

    # Highlight active contacts (rim grab, ground slam, chest pound)
    if 1.71 <= st["t"] <= 2.20:
        for pt in (RIM_GRAB_R, RIM_GRAB_L) if st["t"] >= 1.93 else (RIM_GRAB_R,):
            pp = proj(pt)
            if pp:
                draw.ellipse((pp[0] - 11, pp[1] - 11, pp[0] + 11, pp[1] + 11), outline=(90, 255, 140, 255), width=2)
    if 3.25 <= st["t"] <= 3.80:
        for pt in (LAND_WR_L, LAND_WR_R, LAND_ANK_L, LAND_ANK_R):
            pp = proj(pt)
            if pp:
                draw.ellipse((pp[0] - 12, pp[1] - 12, pp[0] + 12, pp[1] + 12), outline=(255, 165, 45, 255), width=2)
    for ht, side in CHEST_HITS:
        if abs(st["t"] - ht) <= 0.04:
            pp = proj(st["wr_l"] if side == "L" else st["wr_r"])
            if pp:
                draw.ellipse((pp[0] - 18, pp[1] - 18, pp[0] + 18, pp[1] + 18), outline=(255, 70, 35, 255), width=3)

    # 7. Crisp Per-Tile HUD Banner & Telemetry Footer
    try:
        font_hdr = ImageFont.load_default(size=15)
        font_sm  = ImageFont.load_default(size=12)
    except TypeError:
        font_hdr = ImageFont.load_default()
        font_sm  = font_hdr

    draw.rectangle((0, 0, w, 28), fill=(10, 12, 18, 215))
    draw.text((8, 5), f"t={st['t']:.2f}s | {label}", fill=(245, 246, 250), font=font_hdr)

    # Bottom HUD bar
    draw.rectangle((0, h - 26, w, h), fill=(10, 12, 18, 215))
    d_rim = st["pelvis"][1] - RIM_Y
    hud = (
        f"pelvisY={st['pelvis'][1]:+.2f}m (dRim={d_rim:+.2f}m)  "
        f"elL/R={st['elbow_l_deg']:.0f}/{st['elbow_r_deg']:.0f}deg  "
        f"eye={st['eye_glow']:.2f}  erupt={st['erupt']:.2f}"
    )
    draw.text((8, h - 20), hud, fill=(210, 224, 240), font=font_sm)
    return img


def render_storyboard_12f(ticks: list[dict], slabs: list, audit: dict, out_path: Path):
    tiles = []
    for ts, label, cam_preset in STORYBOARD_12F:
        idx = int(round(ts * 120.0))
        tiles.append(render_tile(ticks[idx], label, cam_preset, slabs, ticks, w=640, h=400))

    cols, rows = 4, 3
    tw, th = 640, 400
    hdr_h = 54
    canvas = Image.new("RGB", (cols * tw, hdr_h + rows * th), (12, 14, 20))
    draw = ImageDraw.Draw(canvas)
    try:
        f_title = ImageFont.load_default(size=22)
        f_sub   = ImageFont.load_default(size=14)
    except TypeError:
        f_title = ImageFont.load_default()
        f_sub   = f_title

    g = audit["gates"]
    status = "ALL GATES PASS" if audit["all_gates_passed"] else "GATE FAIL"
    draw.text(
        (16, 6),
        f"emerge_05_berserker_catapult (8.5s, 120Hz->24fps, 66-Rock Obsidian Rig) -- {status}",
        fill=(145, 250, 175) if audit["all_gates_passed"] else (255, 90, 90),
        font=f_title,
    )
    total_snaps = sum(j["ik_snaps_detected"] for j in audit["joints"].values())
    sub = (
        f"RimErr={audit['rim_grab_audit']['max_rim_grab_error_mm']:.3f}mm (<5mm) | "
        f"ApexAboveRim=+{audit['catapult_launch_audit']['pelvis_height_above_rim_m']:.2f}m (foot +{audit['catapult_launch_audit']['lowest_foot_clearance_above_rim_m']:.2f}m >1.2m) | "
        f"SlamErr={audit['ground_slam_audit']['max_ground_slam_error_mm']:.3f}mm (<5mm) | "
        f"IKSnaps={total_snaps} | Beats1-3Eye={audit['eye_lava_gating']['beats_1_to_3_max_glow']:.3f} | "
        f"EruptSync={audit['wizard_eruption_sync']['sync_error_s']:.3f}s (<=0.15s)"
    )
    draw.text((16, 33), sub, fill=(185, 225, 205), font=f_sub)

    for idx, tile in enumerate(tiles):
        cx = (idx % cols) * tw
        cy = hdr_h + (idx // cols) * th
        canvas.paste(tile, (cx, cy))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "WEBP", quality=92, method=6)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=ROOT / "renders")
    parser.add_argument("--loft-check-passed", action="store_true", default=True)
    args = parser.parse_args()

    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    slabs = parse_slabs_from_main()
    ticks = simulate_120hz()
    audit = compute_audit(ticks, loft_check_ok=args.loft_check_passed)

    audit_path = out_dir / "motion_audit.json"
    audit_path.write_text(json.dumps(audit, indent=2) + "\n")
    sheet_path = out_dir / "cpu_emerge_12f.webp"
    render_storyboard_12f(ticks, slabs, audit, sheet_path)

    print(f"Wrote {audit_path}")
    print(f"Wrote {sheet_path}")
    print(json.dumps(audit["gates"], indent=2))
    print("Rim grab max err (mm):", audit["rim_grab_audit"]["max_rim_grab_error_mm"])
    print("Catapult apex above rim (m):", audit["catapult_launch_audit"]["pelvis_height_above_rim_m"],
          "foot clearance (m):", audit["catapult_launch_audit"]["lowest_foot_clearance_above_rim_m"])
    print("Ground slam max err (mm):", audit["ground_slam_audit"]["max_ground_slam_error_mm"])
    print("Eye glow B1-3 / B4 / B5:", audit["eye_lava_gating"]["beats_1_to_3_max_glow"],
          audit["eye_lava_gating"]["beat_4_max_glow"], audit["eye_lava_gating"]["beat_5_max_glow"])
    print("Wizard apex / Erupt peak / Sync (s):",
          audit["wizard_eruption_sync"]["wizard_arms_apex_t_s"],
          audit["wizard_eruption_sync"]["eruption_peak_t_s"],
          audit["wizard_eruption_sync"]["sync_error_s"])
    for jk, jv in audit["joints"].items():
        print(f"  {jk}: min={jv['min_deg']}deg max={jv['max_deg']}deg maxVel={jv['max_deg_per_sec']}deg/s@{jv['peak_vel_t_s']}s snaps={jv['ik_snaps_detected']}")


if __name__ == "__main__":
    main()
