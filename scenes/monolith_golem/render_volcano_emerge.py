#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow"]
# ///
"""CPU-first 120 Hz -> 24 fps Kinematic Audit & 12-Frame 3D Storyboard Renderer
for Obsidian Gorilla v4 Wave 2 — Study 02: `emerge_02_heavy_colossus_haul`.

Mirrors `scenes/monolith_golem/motion_pose.wgsl` identically (exact 120 Hz spring
integration, Bezier arcs, singularity-free soft 2-bone IK, and all 65 obsidian slabs
+ sculpted head), generates:
  - renders/cpu_emerge_12f.webp (12-frame 3D perspective storyboard across all 5 beats)
  - renders/motion_audit.json   (quantitative audit of all 6 hard gates)
Zero GPU lock required in `--mode cpu-verify`.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import time

from PIL import Image, ImageDraw, ImageFont

SCENE_DIR = Path(__file__).resolve().parent
ROOT = SCENE_DIR.parents[1]

PI = 3.14159265359

# ---- Exact Bind Pose & Caldera Constants (identical to motion_pose.wgsl) ----
BIND_PELVIS = (0.0, 0.92, -0.45)
BIND_SPINE  = (0.0, 1.35, -0.35)
BIND_NECK   = (-0.04, 2.08, 0.40)
BIND_HEAD   = (-0.06, 2.08, 0.73)

BIND_SH_L   = (-1.15, 2.38, -0.03)
BIND_EL_L   = (-1.43, 1.49, 0.09)
BIND_WR_L   = (-1.49, 0.45, 0.72)
L1_ARM_L    = 0.9407444
L2_ARM_L    = 1.2174153

BIND_SH_R   = (1.15, 2.225, -0.03)
BIND_EL_R   = (1.43, 1.49, 0.35)
BIND_WR_R   = (1.49, 0.45, 0.98)
L1_ARM_R    = 0.8735130
L2_ARM_R    = 1.2174153

BIND_HIP_L  = (-0.62, 1.05, -0.58)
BIND_KN_L   = (-0.83, 0.73, -0.10)
BIND_ANK_L  = (-0.77, 0.225, -0.63)
BIND_HIP_R  = (0.62, 1.05, -0.58)
BIND_KN_R   = (0.83, 0.73, -0.10)
BIND_ANK_R  = (0.77, 0.225, -0.63)
L1_LEG      = 0.6139218
L2_LEG      = 0.7345237

WRIST_Y_PLANT   = 0.444
ANKLE_Y_PLANT   = 0.222

CRATER_Z        = -5.00
CRATER_RX       =  3.40
CRATER_RZ       =  2.60
RIM_CREST_Y     =  1.60
LAVA_POOL_Y     =  0.95
RIM_GRIP_WR_OFF =  0.28
RIM_GRAB_Z      = -2.71410
RIM_GRAB_Y      = RIM_CREST_Y + RIM_GRIP_WR_OFF  # 1.88 m
RIM_GRAB_L      = (-1.62, RIM_GRAB_Y, RIM_GRAB_Z)
RIM_GRAB_R      = ( 1.62, RIM_GRAB_Y, RIM_GRAB_Z)

SLAM_WR_L       = (-1.34, WRIST_Y_PLANT,  0.52)
SLAM_WR_R       = ( 1.34, WRIST_Y_PLANT,  0.52)
SLAM_ANK_L      = (-0.82, ANKLE_Y_PLANT, -0.48)
SLAM_ANK_R      = ( 0.82, ANKLE_Y_PLANT, -0.48)

EMBER_L         = (-0.296, 2.131, 1.044)
EMBER_R         = ( 0.179, 2.165, 1.084)

# Full 65-slab layout from scenes/monolith_golem/main.loft (center, axis, radii, tone)
SLAB_LAYOUT = [
    # 0..3: Pelvis & Torso
    ((0.0,0.92,-0.45),(0.0,1.0,0.12),(0.66,0.65,0.70),0.27),
    ((-0.04,1.80,-0.27),(-0.06,1.0,0.35),(0.91,1.04,0.68),0.29),
    ((-0.08,2.27,-0.33),(-0.13,1.0,0.15),(1.09,0.63,0.79),0.40),
    ((0.02,1.56,0.21),(0.12,1.0,-0.30),(0.60,0.55,0.34),0.25),
    # 4..8: Withers
    ((-0.63,2.68,-0.39),(-0.33,1.0,-0.19),(0.30,0.61,0.29),0.67),
    ((-0.98,2.53,-0.44),(-0.47,1.0,-0.28),(0.265,0.50,0.30),0.47),
    ((-0.32,2.72,-0.53),(-0.14,1.0,-0.16),(0.25,0.37,0.24),0.48),
    ((0.50,2.55,-0.49),(0.17,1.0,-0.15),(0.37,0.38,0.38),0.38),
    ((0.88,2.47,-0.38),(0.29,1.0,0.18),(0.30,0.32,0.39),0.56),
    # 9..14: Rib plates
    ((-0.44,1.89,0.36),(-0.43,1.0,0.12),(0.42,0.16,0.215),0.46),
    ((-0.38,1.62,0.29),(-0.43,1.0,0.12),(0.375,0.16,0.215),0.375),
    ((-0.32,1.35,0.22),(-0.43,1.0,0.12),(0.33,0.16,0.215),0.29),
    ((0.44,1.89,0.36),(0.43,1.0,0.12),(0.42,0.16,0.215),0.46),
    ((0.38,1.62,0.29),(0.43,1.0,0.12),(0.375,0.16,0.215),0.375),
    ((0.32,1.35,0.22),(0.43,1.0,0.12),(0.33,0.16,0.215),0.29),
    # 15..22: Left Arm (-X)
    ((-1.01,2.38,-0.04),(-0.46,1.0,0.15),(0.61,0.53,0.58),0.54),
    ((-1.19,2.52,-0.02),(-0.56,1.0,0.21),(0.53,0.29,0.52),0.69),
    ((-1.275,1.96,-0.035),(-0.25,-1.04,0.17),(0.36,0.6119,0.38),0.32),
    ((-1.43,1.49,0.09),(-0.07,1.0,-0.35),(0.405,0.46,0.37),0.40),
    ((-1.465,0.972,0.39),(-0.05,-1.096,0.62),(0.386,0.7057,0.335),0.40),
    ((-1.62,1.035,0.465),(0.06,-0.91,0.59),(0.212,0.5974,0.20),0.62),
    ((-1.49,0.45,0.72),(-0.05,1.0,-0.46),(0.306,0.22,0.285),0.43),
    ((-1.46,0.267,0.84),(-0.09,1.0,0.16),(0.371,0.192,0.335),0.50),
    # 23..32: Left Fingers (-X)
    ((-1.1861,0.25,1.039),(0.0498,-0.07,0.25),(0.096,0.1731,0.101),0.56),
    ((-1.15,0.1285,1.174),(0.0224,-0.173,0.02),(0.082,0.1273,0.091),0.43),
    ((-1.3687,0.25,1.104),(0.0166,-0.07,0.25),(0.096,0.1704,0.101),0.62),
    ((-1.3567,0.1285,1.239),(0.0075,-0.173,0.02),(0.082,0.1264,0.091),0.43),
    ((-1.5513,0.25,1.091),(-0.0166,-0.07,0.25),(0.096,0.1704,0.101),0.56),
    ((-1.5633,0.1285,1.226),(-0.0075,-0.173,0.02),(0.082,0.1264,0.091),0.43),
    ((-1.7339,0.25,1.026),(-0.0498,-0.07,0.25),(0.096,0.1731,0.101),0.62),
    ((-1.77,0.1285,1.161),(-0.0224,-0.173,0.02),(0.082,0.1273,0.091),0.43),
    ((-1.115,0.2095,0.985),(0.17,-0.131,0.23),(0.12,0.2076,0.12),0.45),
    ((-1.04,0.101,1.16),(-0.02,-0.094,0.12),(0.087,0.0999,0.089),0.53),
    # 33..39: Left Leg (-X)
    ((-0.69,0.93,-0.52),(-0.23,1.0,0.37),(0.50,0.64,0.55),0.36),
    ((-0.83,0.73,-0.10),(-0.16,1.0,-0.22),(0.36,0.405,0.38),0.55),
    ((-0.815,0.505,-0.52),(0.13,-0.45,-0.54),(0.286,0.4754,0.27),0.26),
    ((-0.77,0.225,-0.63),(0.0,1.0,-0.05),(0.332,0.218,0.52),0.44),
    ((-0.57,0.118,-0.23),(-0.10,1.0,0.08),(0.105,0.114,0.29),0.36),
    ((-0.75,0.118,-0.16),(-0.10,1.0,0.08),(0.105,0.114,0.29),0.41),
    ((-0.93,0.118,-0.23),(-0.10,1.0,0.08),(0.105,0.114,0.29),0.46),
    # 40..47: Right Arm (+X)
    ((1.01,2.225,-0.04),(0.46,1.0,0.15),(0.61,0.53,0.58),0.54),
    ((1.19,2.365,-0.02),(0.56,1.0,0.21),(0.53,0.29,0.52),0.69),
    ((1.275,1.8825,0.095),(0.25,-0.885,0.43),(0.36,0.5736,0.38),0.32),
    ((1.43,1.49,0.35),(0.07,1.0,-0.35),(0.405,0.46,0.37),0.40),
    ((1.465,0.972,0.65),(0.05,-1.096,0.62),(0.386,0.7057,0.335),0.40),
    ((1.62,1.035,0.725),(-0.06,-0.91,0.59),(0.212,0.5974,0.20),0.62),
    ((1.49,0.45,0.98),(0.05,1.0,-0.46),(0.306,0.22,0.285),0.43),
    ((1.46,0.267,1.10),(0.09,1.0,0.16),(0.371,0.192,0.335),0.50),
    # 48..57: Right Fingers (+X)
    ((1.1861,0.25,1.299),(-0.0498,-0.07,0.25),(0.096,0.1731,0.101),0.56),
    ((1.15,0.1285,1.449),(-0.0224,-0.173,0.05),(0.082,0.1316,0.091),0.43),
    ((1.3687,0.25,1.364),(-0.0166,-0.07,0.25),(0.096,0.1704,0.101),0.62),
    ((1.3567,0.1285,1.514),(-0.0075,-0.173,0.05),(0.082,0.1307,0.091),0.43),
    ((1.5513,0.25,1.351),(0.0166,-0.07,0.25),(0.096,0.1704,0.101),0.56),
    ((1.5633,0.1285,1.501),(0.0075,-0.173,0.05),(0.082,0.1307,0.091),0.43),
    ((1.7339,0.25,1.286),(0.0498,-0.07,0.25),(0.096,0.1731,0.101),0.62),
    ((1.77,0.1285,1.436),(0.0224,-0.173,0.05),(0.082,0.1316,0.091),0.43),
    ((1.115,0.2095,1.245),(-0.17,-0.131,0.23),(0.12,0.2076,0.12),0.45),
    ((1.04,0.101,1.42),(0.02,-0.094,0.12),(0.087,0.0999,0.089),0.53),
    # 58..64: Right Leg (+X)
    ((0.69,0.93,-0.52),(0.23,1.0,0.37),(0.50,0.64,0.55),0.36),
    ((0.83,0.73,-0.10),(0.16,1.0,-0.22),(0.36,0.405,0.38),0.55),
    ((0.815,0.505,-0.52),(-0.13,-0.45,-0.54),(0.286,0.4754,0.27),0.26),
    ((0.77,0.225,-0.63),(0.0,1.0,-0.05),(0.332,0.218,0.52),0.44),
    ((0.57,0.118,-0.23),(0.10,1.0,0.08),(0.105,0.114,0.29),0.36),
    ((0.75,0.118,-0.16),(0.10,1.0,0.08),(0.105,0.114,0.29),0.41),
    ((0.93,0.118,-0.23),(0.10,1.0,0.08),(0.105,0.114,0.29),0.46),
]

# ---- Math Primitives (exact mirror of stdlib/motion & WGSL) ----
def _clamp(x, lo, hi): return max(lo, min(hi, x))
def _mix(a, b, t): return a + (b - a) * t
def _smstep(e0, e1, x):
    t = _clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
def _sm5(e0, e1, x):
    t = _clamp((x - e0) / max(1e-9, e1 - e0), 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
def _vadd(a, b): return (a[0]+b[0], a[1]+b[1], a[2]+b[2])
def _vsub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def _vmul(a, s): return (a[0]*s, a[1]*s, a[2]*s)
def _vmix(a, b, t): return (a[0]+(b[0]-a[0])*t, a[1]+(b[1]-a[1])*t, a[2]+(b[2]-a[2])*t)
def _dot(a, b): return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
def _len(a): return math.sqrt(_dot(a, a))
def _norm(a):
    l = _len(a)
    return _vmul(a, 1.0/l) if l > 1e-8 else (0.0, 0.0, 0.0)
def _cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def _q_axis(ax, ang):
    n = _norm(ax); h = 0.5*ang; s = math.sin(h)
    return (n[0]*s, n[1]*s, n[2]*s, math.cos(h))
def _q_mul(a, b):
    return (a[3]*b[0]+b[3]*a[0]+a[1]*b[2]-a[2]*b[1], a[3]*b[1]+b[3]*a[1]+a[2]*b[0]-a[0]*b[2],
            a[3]*b[2]+b[3]*a[2]+a[0]*b[1]-a[1]*b[0], a[3]*b[3]-(a[0]*b[0]+a[1]*b[1]+a[2]*b[2]))
def _q_rot(q, p):
    tx=2*(q[1]*p[2]-q[2]*p[1]); ty=2*(q[2]*p[0]-q[0]*p[2]); tz=2*(q[0]*p[1]-q[1]*p[0])
    return (p[0]+q[3]*tx+q[1]*tz-q[2]*ty, p[1]+q[3]*ty+q[2]*tx-q[0]*tz, p[2]+q[3]*tz+q[0]*ty-q[1]*tx)
def _rot_yxz(y, p, r): return _q_mul(_q_mul(_q_axis((0,1,0), y), _q_axis((1,0,0), p)), _q_axis((0,0,1), r))

def _spring_exact(x, v, drive_a, hz, zeta, dt):
    w = 6.283185307 * hz
    if w == 0.0: return (x + dt*(v + 0.5*dt*drive_a), v + dt*drive_a)
    decay = zeta*w; eq = drive_a/(w*w); q = x - eq; disc = 1.0 - zeta*zeta
    c, s, e = 1.0, dt, math.exp(-decay*dt)
    if disc > 1e-6:
        ang = w*math.sqrt(disc); c = math.cos(ang*dt); s = math.sin(ang*dt)/ang
    elif disc < -1e-6:
        rt = w*math.sqrt(-disc); sl = math.exp((-w*w/(decay+rt))*dt); fa = math.exp(-(decay+rt)*dt)
        c = 0.5*(sl+fa); s = 0.5*(sl-fa)/rt; e = 1.0
    return (eq + e*(c*q + s*(v + decay*q)), e*(c*v - s*(w*w*q + decay*v)))

def _spring_f(pos, vel, tgt, hz, zeta, dt):
    if dt <= 0.0: return (pos, vel)
    ox, ov = _spring_exact(pos - tgt, vel, 0.0, max(0.0, hz), max(0.0, zeta), dt)
    return (tgt + ox, ov)

def _spring_imp(pos, vel, tgt, imp, hz, zeta, dt):
    return _spring_f(pos, vel + imp, tgt, hz, zeta, dt)

def _soft_reach(d, l1, l2, soft):
    mr = max(1e-4, l1+l2); mn = abs(l1-l2); mg = _clamp(soft, 0.01, 0.25)*mr
    eh = max(0.012*mr, 0.18*mg); hl = mr - eh; hs = max(mn+0.02*mr, hl-mg); hc = max(1e-4, hl-hs)
    hd = hs + hc*((d-hs)/(d-hs+hc)) if d > hs else d
    ll = mn + eh; ls = min(hs, ll+0.5*mg); lc = max(1e-4, ls-ll)
    return ls - lc*((ls-hd)/(ls-hd+lc)) if hd < ls else hd

def _ik_end(root, tgt, l1, l2, pole, soft):
    d = _vsub(tgt, root); n = _len(d)
    ax = _vmul(d, 1.0/n) if n > 1e-6 else _norm(pole)
    return _vadd(root, _vmul(ax, _soft_reach(n, l1, l2, soft)))

def _ik_soft(root, tgt, l1, l2, pole, rest_dir, soft):
    delta = _vsub(tgt, root); rd = _len(delta); d = _soft_reach(rd, l1, l2, soft)
    rv = _norm(rest_dir); along = _vmul(delta, 1.0/rd) if rd > 1e-6 else rv; pv = _norm(pole)
    po = _vsub(pv, _vmul(rv, _dot(pv, rv))); pl = _len(po)
    p0 = _vmul(po, 1.0/pl) if pl > 1e-5 else _norm(_cross(rv, (1,0,0) if abs(rv[0])<abs(rv[1]) else (0,1,0)))
    den = 1.0 + _dot(along, rv)
    tr = _vsub(p0, _vmul(_vadd(rv, along), _dot(p0, along)/den)) if den > 1e-3 else p0
    sr = _vsub(tr, _vmul(along, _dot(tr, along))); sl = _len(sr)
    side = _vmul(sr, 1.0/sl) if sl > 1e-6 else p0
    span = (d*d + l1*l1 - l2*l2)/(2.0*d)
    return _vadd(_vadd(root, _vmul(along, span)), _vmul(side, math.sqrt(max(0.0, l1*l1 - span*span))))

def _hinge_deg(r, m, e):
    u = _vsub(m, r); v = _vsub(e, m); lu, lv = _len(u), _len(v)
    if lu <= 1e-6 or lv <= 1e-6: return 0.0
    a, b = _vmul(u, 1.0/lu), _vmul(v, 1.0/lv)
    return math.degrees(math.atan2(_len(_cross(a, b)), _dot(a, b)))

def _bezier3(p0, p1, p2, p3, u):
    t = _clamp(u, 0.0, 1.0); s = 1.0 - t
    return _vadd(_vadd(_vmul(p0, s*s*s), _vmul(p1, 3*s*s*t)), _vadd(_vmul(p2, 3*s*t*t), _vmul(p3, t*t*t)))

def _imp(t, beat, dt, s): return s if (t >= beat and t < beat + dt) else 0.0
def _pulse_decay(t, beat, decay):
    age = t - beat
    return math.exp(-decay * age) if age >= 0.0 else 0.0

def _cam_tremor(t, beat, amp, hz, decay):
    age = t - beat
    if age <= 0.0: return (0.0, 0.0)
    env = amp * math.exp(-max(0.1, decay) * age)
    w = 6.283185307 * max(1.0, hz)
    return (env * math.sin(w * age * 1.17 + 0.4) * 0.65, env * math.cos(w * age))

def _frame_from_q(pb, pw, q):
    return (pb, pw, (1,0,0), (0,1,0), (0,0,1), _q_rot(q,(1,0,0)), _q_rot(q,(0,1,0)), _q_rot(q,(0,0,1)))

def _frame_from_seg(ab, bb, pole_b, aw, bw, pole_w):
    yb = _norm(_vsub(bb, ab))
    zbr = _vsub(pole_b, _vmul(yb, _dot(pole_b, yb)))
    zb = _norm(zbr) if _len(zbr) > 1e-5 else (0,0,1)
    xb = _cross(yb, zb)
    yw = _norm(_vsub(bw, aw))
    zwr = _vsub(pole_w, _vmul(yw, _dot(pole_w, yw)))
    zw = _norm(zwr) if _len(zwr) > 1e-5 else (0,0,1)
    xw = _cross(yw, zw)
    return (ab, aw, xb, yb, zb, xw, yw, zw)

def _xform_vec(f, v):
    return _vadd(_vadd(_vmul(f[5], _dot(v, f[2])), _vmul(f[6], _dot(v, f[3]))), _vmul(f[7], _dot(v, f[4])))

def _xform_pt(f, p):
    return _vadd(f[1], _xform_vec(f, _vsub(p, f[0])))


def simulate_trajectory() -> list[dict]:
    """Exact 120 Hz stateful integration sampled at 24 fps (frames 0..204, t=0.0..8.5s)."""
    dt = 1.0 / 120.0
    com_x, com_vx = 0.0, 0.0
    com_z, com_vz = -3.45, 0.0
    bob_y, bob_vy = -2.55, 0.0
    pitch, pitch_v = -0.10, 0.0
    roll, roll_v = 0.0, 0.0
    yaw, yaw_v = 0.0, 0.0
    twist, twist_v = 0.0, 0.0
    recoil_z, recoil_vz = 0.0, 0.0
    shrug_l, shrug_lv = 0.0, 0.0
    shrug_r, shrug_rv = 0.0, 0.0
    withers, withers_v = 0.0, 0.0
    head_yaw, head_yaw_v = 0.0, 0.0
    head_pitch, head_pitch_v = -0.12, 0.0
    head_roll, head_roll_v = 0.0, 0.0
    jaw, jaw_v = 0.0, 0.0
    brow_f, brow_fv = 0.25, 0.0
    brow_a, brow_av = 0.0, 0.0

    wr_l_s, wr_l_sv = (-1.22, -1.65, -3.15), (0.0, 0.0, 0.0)
    wr_r_s, wr_r_sv = ( 1.22, -1.65, -3.15), (0.0, 0.0, 0.0)

    frames = []
    for tick in range(1021):  # 0..8.50 s at 120 Hz
        t = tick * dt
        sdt = 0.0 if tick == 0 else dt

        pre_rise   = _sm5(1.18, 1.56, t)
        haul_1     = _sm5(1.88, 2.26, t)
        haul_2     = _sm5(2.24, 2.78, t)
        strain_win = _sm5(2.22, 2.38, t) * (1.0 - _sm5(2.82, 2.98, t))
        strain_vib = math.sin(t * 62.0) * 0.6 + math.sin(t * 97.0) * 0.4
        coil_dip   = _sm5(2.74, 2.90, t) * (1.0 - _sm5(2.92, 3.06, t))
        launch_u   = _clamp((t - 3.05) / 1.00, 0.0, 1.0)
        in_flight  = 1.0 if (3.05 <= t < 4.05) else 0.0
        landed     = _sm5(4.02, 4.08, t)
        rise_roar  = _sm5(4.36, 4.80, t)
        roar_win   = _sm5(4.42, 4.82, t) * (1.0 - _sm5(6.22, 6.45, t))
        chest_win  = _sm5(4.88, 5.05, t) * (1.0 - _sm5(6.18, 6.36, t))
        wiz_gather = _sm5(6.26, 6.56, t) * (1.0 - _sm5(6.60, 6.84, t))
        wiz_lift   = _sm5(6.60, 7.50, t)
        wiz_hold   = _sm5(7.42, 7.68, t)
        breath_w   = 0.5 * (math.cos((t - 7.46) * 3.8) - 1.0) * wiz_hold

        beat45_gate = 1.0 if t >= 4.40 else 0.0
        chest_flash = (_pulse_decay(t, 5.15, 9.5) + _pulse_decay(t, 5.58, 9.5) + 1.35 * _pulse_decay(t, 6.02, 8.5)) * beat45_gate
        rumble_raw  = _sm5(4.40, 4.78, t) * (1.0 - 0.18 * wiz_gather) + 0.18 * wiz_lift
        rumble_sig  = _clamp(rumble_raw, 0.0, 1.0) * beat45_gate

        vocal_grit  = (0.5 + 0.5 * math.sin(t * 39.0) * 0.65 + 0.35 * math.sin(t * 63.0)) * 0.14
        roar_core   = _sm5(4.58, 4.88, t) * (1.0 - 0.32 * _sm5(6.22, 6.56, t)) + 0.34 * _sm5(6.85, 7.45, t)
        roar_pk_sig = _clamp((0.88 + vocal_grit) * roar_core + 0.22 * chest_flash, 0.0, 1.0) * beat45_gate
        eye_glow    = _clamp(_sm5(4.40, 4.70, t) * (0.85 + 0.15 * roar_pk_sig), 0.0, 1.0) * beat45_gate

        erupt_pre   = 0.24 * _sm5(6.62, 7.20, t)
        erupt_surge = 0.76 * _sm5(7.16, 7.52, t)
        erupt_pulse = 0.04 * math.sin((t - 7.52) * 10.0) * _sm5(7.52, 7.68, t)
        erupt_sig   = _clamp(erupt_pre + erupt_surge + erupt_pulse, 0.0, 1.0)
        shock_age   = max(0.0, t - 7.38)

        if t < 1.90:
            com_z_tgt = _mix(-3.45, -3.32, pre_rise)
        elif t < 3.05:
            com_z_tgt = _mix(-3.32, -3.12, _sm5(1.90, 2.82, t)) + 0.57 * _sm5(2.85, 3.05, t)
        elif t < 4.05:
            com_z_tgt = _mix(-2.55, 0.00, launch_u)
        else:
            com_z_tgt = 0.00

        com_x_tgt = 0.16 * _sm5(1.65, 2.05, t) * (1.0 - _sm5(2.22, 2.55, t)) + 0.014 * strain_vib * strain_win

        if t < 3.05:
            bob_tgt = (-2.55 + 0.95*pre_rise + 0.62*haul_1 + 1.38*haul_2
                       - 0.24*coil_dip + 0.66*_sm5(2.90, 3.05, t) + 0.018*strain_vib*strain_win)
        elif t < 4.05:
            bob_tgt = _mix(0.82, -0.10, launch_u) + 4.0 * 2.26 * launch_u * (1.0 - launch_u)
        else:
            bob_tgt = (-0.14*(1.0 - rise_roar) + 0.14*rise_roar - 0.04*chest_win
                       - 0.22*wiz_gather + (0.04 + 0.025*breath_w)*wiz_lift)

        if 3.05 <= t < 4.05:
            com_x, com_vx = com_x_tgt, 0.0
            com_z, com_vz = com_z_tgt, 2.34
            bob_y = bob_tgt
            bob_vy = -0.92 + 4.0 * 2.26 * (1.0 - 2.0 * launch_u)
        else:
            hz_c = 7.5 if t < 3.05 else 4.8
            com_x, com_vx = _spring_f(com_x, com_vx, com_x_tgt, hz_c, 0.78, sdt)
            com_z, com_vz = _spring_f(com_z, com_vz, com_z_tgt, hz_c, 0.78, sdt)
            imp_y = 0.0
            if sdt > 0.0:
                imp_y += _imp(t, 1.90, sdt, -0.35) + _imp(t, 2.25, sdt, -0.40)
                imp_y += _imp(t, 4.05, sdt, -2.65) + _imp(t, 4.55, sdt,  1.20)
                imp_y += _imp(t, 6.02, sdt, -0.75) + _imp(t, 6.72, sdt,  0.85)
            hz_b = 5.5 if t < 3.05 else 3.6
            zt_b = 0.76 if t < 3.05 else 0.52
            bob_y, bob_vy = _spring_imp(bob_y, bob_vy, bob_tgt, imp_y, hz_b, zt_b, sdt)

        flight_pitch = _mix(-0.18, 0.26, _sm5(0.0, 0.85, launch_u)) * in_flight
        pitch_tgt = (-0.10*(1.0 - haul_1) + 0.12*haul_2 + 0.24*coil_dip + flight_pitch
                     + 0.22*landed*(1.0 - rise_roar) - 0.23*rise_roar + 0.06*chest_win
                     + 0.24*wiz_gather - (0.04 + 0.03*breath_w)*wiz_lift)
        imp_p = (_imp(t, 4.05, sdt, 2.10) + _imp(t, 4.60, sdt, -1.80)
                 + _imp(t, 5.15, sdt, -1.55) + _imp(t, 5.58, sdt, -1.55)
                 + _imp(t, 6.02, sdt, -2.15)) if sdt > 0.0 else 0.0
        pitch, pitch_v = _spring_imp(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.50, sdt)

        roll_tgt = (-0.10*_sm5(1.65, 2.02, t)*(1.0 - _sm5(2.22, 2.55, t))
                    + 0.025*strain_vib*strain_win + 0.03*math.sin((t - 7.45)*2.4)*wiz_hold)
        roll, roll_v = _spring_f(roll, roll_v, roll_tgt, 3.6, 0.58, sdt)
        yaw_tgt = -0.12*_sm5(1.60, 2.00, t)*(1.0 - _sm5(2.20, 2.55, t))
        yaw, yaw_v = _spring_f(yaw, yaw_v, yaw_tgt, 3.4, 0.65, sdt)

        beat_l1 = _smstep(4.90, 5.12, t) * (1.0 - _smstep(5.16, 5.38, t))
        beat_r  = _smstep(5.32, 5.55, t) * (1.0 - _smstep(5.59, 5.82, t))
        beat_db = _smstep(5.76, 5.99, t) * (1.0 - _smstep(6.04, 6.26, t))
        twist_tgt = 0.22*_sm5(1.55, 1.98, t)*(1.0 - _sm5(2.20, 2.52, t)) + 0.20*(beat_l1 - beat_r)
        imp_tw = (_imp(t, 5.15, sdt, -1.85) + _imp(t, 5.58, sdt, 1.85)) if sdt > 0.0 else 0.0
        twist, twist_v = _spring_imp(twist, twist_v, twist_tgt, imp_tw, 4.2, 0.44, sdt)

        recoil_tgt = 0.04*roar_win - 0.05*wiz_gather + 0.05*wiz_lift
        imp_rz = (_imp(t, 5.15, sdt, -1.60) + _imp(t, 5.58, sdt, -1.60) + _imp(t, 6.02, sdt, -2.35)) if sdt > 0.0 else 0.0
        recoil_z, recoil_vz = _spring_imp(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.36, sdt)

        sh_l_tgt = (0.16*haul_2 + 0.14*in_flight - 0.10*landed*(1.0 - rise_roar)
                    + 0.16*roar_win + 0.12*(beat_l1 + beat_db) + (0.24 + 0.025*breath_w)*wiz_lift)
        sh_r_tgt = (0.18*_sm5(1.50, 1.95, t)*(1.0 - _sm5(2.90, 3.10, t)) + 0.14*in_flight
                    - 0.10*landed*(1.0 - rise_roar) + 0.16*roar_win + 0.12*(beat_r + beat_db)
                    + (0.24 + 0.025*breath_w)*wiz_lift)
        imp_sl = (_imp(t, 2.25, sdt, 0.8) + _imp(t, 4.05, sdt, 1.5) + _imp(t, 5.15, sdt, 1.1) + _imp(t, 6.02, sdt, 1.4)) if sdt > 0.0 else 0.0
        imp_sr = (_imp(t, 1.90, sdt, 0.8) + _imp(t, 4.05, sdt, 1.5) + _imp(t, 5.58, sdt, 1.1) + _imp(t, 6.02, sdt, 1.4)) if sdt > 0.0 else 0.0
        shrug_l, shrug_lv = _spring_imp(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, sdt)
        shrug_r, shrug_rv = _spring_imp(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, sdt)

        withers_tgt = 0.22*haul_2 + 0.30*roar_win + 0.28*wiz_lift
        imp_w = (_imp(t, 4.05, sdt, 3.2) + _imp(t, 4.65, sdt, 3.0) + _imp(t, 5.15, sdt, 2.6)
                 + _imp(t, 5.58, sdt, 2.6) + _imp(t, 6.02, sdt, 3.6) + _imp(t, 7.45, sdt, 2.8)) if sdt > 0.0 else 0.0
        withers, withers_v = _spring_imp(withers, withers_v, withers_tgt, imp_w, 5.0, 0.32, sdt)

        roar_vib = math.sin(t * 41.0) * roar_win
        hy_tgt = -0.15*_sm5(1.70, 2.10, t)*(1.0 - _sm5(2.30, 2.65, t))
        hp_tgt = (-0.10*haul_2 + 0.16*coil_dip + 0.12*in_flight + 0.22*landed*(1.0 - rise_roar)
                  - 0.34*roar_win + 0.025*roar_vib + 0.18*wiz_gather - 0.36*wiz_lift)
        hr_tgt = 0.08*roar_win*math.sin(t * 2.5) - 0.06*wiz_gather
        imp_hp = (_imp(t, 4.05, sdt, 2.2) + _imp(t, 4.65, sdt, -2.5) + _imp(t, 5.15, sdt, 1.0)
                  + _imp(t, 5.58, sdt, 1.0) + _imp(t, 6.02, sdt, 1.4) + _imp(t, 7.45, sdt, -1.8)) if sdt > 0.0 else 0.0
        head_yaw, head_yaw_v = _spring_f(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.54, sdt)
        head_pitch, head_pitch_v = _spring_imp(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.42, sdt)
        head_roll, head_roll_v = _spring_f(head_roll, head_roll_v, hr_tgt, 3.6, 0.48, sdt)

        jaw_tgt = 0.015*haul_2 + (0.245 + 0.020*roar_vib)*roar_win + 0.05*wiz_gather + (0.21 + 0.02*breath_w)*wiz_lift
        imp_j = (_imp(t, 4.65, sdt, 2.4) + _imp(t, 7.35, sdt, 1.8)) if sdt > 0.0 else 0.0
        jaw, jaw_v = _spring_imp(jaw, jaw_v, jaw_tgt, imp_j, 5.4, 0.42, sdt)

        bf_tgt = 0.25 + 0.65*haul_2 + 0.35*roar_win + 0.25*wiz_lift
        ba_tgt = -0.15*roar_win + 0.22*wiz_lift
        brow_f, brow_fv = _spring_f(brow_f, brow_fv, bf_tgt, 4.5, 0.55, sdt)
        brow_a, brow_av = _spring_f(brow_a, brow_av, ba_tgt, 3.8, 0.50, sdt)

        # FK
        yaw_q = _q_axis((0,1,0), yaw)
        pel_p = _vadd((com_x, bob_y, com_z), _q_rot(yaw_q, BIND_PELVIS))
        pel_q = _rot_yxz(yaw, pitch*0.35, roll*0.40)
        sp_p  = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_SPINE, BIND_PELVIS)))
        sp_q  = _q_mul(pel_q, _rot_yxz(twist, pitch*0.65, roll*0.60))
        ch_p  = _vadd(sp_p, _q_rot(sp_q, (0.0, 0.0, recoil_z)))

        flare_x = 0.08*haul_2 + 0.14*roar_win + 0.16*wiz_lift
        sh_l = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_L, BIND_SPINE), (-flare_x, shrug_l, 0.0))))
        sh_r = _vadd(ch_p, _q_rot(sp_q, _vadd(_vsub(BIND_SH_R, BIND_SPINE), ( flare_x, shrug_r, 0.0))))
        hip_l = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_L, BIND_PELVIS)))
        hip_r = _vadd(pel_p, _q_rot(pel_q, _vsub(BIND_HIP_R, BIND_PELVIS)))

        def tp(x, y, z): return _vadd(ch_p, _q_rot(sp_q, (x, y - BIND_SPINE[1], z - BIND_SPINE[2])))
        l_roar   = tp(-1.82, 1.62 + 0.04*roar_vib, 0.54)
        r_roar   = tp( 1.82, 1.62 - 0.04*roar_vib, 0.54)
        l_wind   = tp(-2.06, 2.08, 0.38)
        r_wind   = tp( 2.06, 2.08, 0.38)
        l_strike = tp(-0.38, 1.54, 0.72)
        r_strike = tp( 0.38, 1.54, 0.72)
        l_gather = tp(-1.42, 1.24, 0.68)
        r_gather = tp( 1.42, 1.24, 0.68)
        l_wizard = tp(-1.68, 4.18 + 0.05*breath_w, 0.14)
        r_wizard = tp( 1.68, 4.14 + 0.05*breath_w, 0.14)

        # Right wrist (+X)
        r_locked = 0.0
        if t < 1.44:
            u = _sm5(1.12, 1.44, t)
            wr_r_raw = (1.52, _mix(-1.45, 0.42, u), _mix(-3.20, -2.95, u))
        elif t < 1.90:
            wr_r_raw = _bezier3((1.52, 0.42, -2.95), (1.62, 2.38, -2.92), (1.64, 2.52, -2.68), RIM_GRAB_R, _sm5(1.44, 1.90, t))
        elif t < 3.05:
            wr_r_raw = RIM_GRAB_R; r_locked = 1.0
        elif t < 4.05:
            wr_r_raw = _bezier3(RIM_GRAB_R, (1.72, 3.25, -1.95), (1.68, 3.65, -0.15), SLAM_WR_R, launch_u)
        elif t < 4.40:
            wr_r_raw = SLAM_WR_R; r_locked = 1.0
        elif t < 4.92:
            wr_r_raw = _bezier3(SLAM_WR_R, (1.75, 1.15, 0.72), _vadd(r_roar, (0.15, -0.18, 0.14)), r_roar, _sm5(4.40, 4.92, t))
        elif t < 6.26:
            if t < 5.34: wr_r_raw = _vmix(r_roar, r_wind, _sm5(4.98, 5.34, t))
            elif t < 5.58: wr_r_raw = _bezier3(r_wind, tp(1.98,1.92,0.76), tp(1.10,1.62,1.04), r_strike, _sm5(5.34, 5.58, t))
            elif t < 5.78: wr_r_raw = _bezier3(r_strike, tp(1.12,1.56,1.02), tp(2.04,1.90,0.56), r_wind, _sm5(5.58, 5.78, t))
            elif t < 6.02: wr_r_raw = _bezier3(r_wind, tp(1.96,1.92,0.78), tp(1.06,1.60,1.06), r_strike, _sm5(5.78, 6.02, t))
            else: wr_r_raw = _vmix(r_strike, r_gather, _sm5(6.02, 6.26, t))
        elif t < 6.60:
            wr_r_raw = _vmix(r_gather, _vadd(r_gather, (0.18, -0.06, 0.04)), _sm5(6.26, 6.60, t))
        else:
            wr_r_raw = _bezier3(_vadd(r_gather, (0.18, -0.06, 0.04)), tp(2.22,1.95,0.58), tp(2.26,3.38,0.30), r_wizard, _sm5(6.60, 7.50, t))

        # Left wrist (-X)
        l_locked = 0.0
        if t < 1.82:
            u = _sm5(1.28, 1.82, t)
            wr_l_raw = (-1.52, _mix(-1.45, 0.48, u), _mix(-3.20, -2.95, u))
        elif t < 2.25:
            wr_l_raw = _bezier3((-1.52, 0.48, -2.95), (-1.64, 2.42, -2.90), (-1.64, 2.52, -2.68), RIM_GRAB_L, _sm5(1.82, 2.25, t))
        elif t < 3.05:
            wr_l_raw = RIM_GRAB_L; l_locked = 1.0
        elif t < 4.05:
            wr_l_raw = _bezier3(RIM_GRAB_L, (-1.72, 3.25, -1.95), (-1.68, 3.65, -0.15), SLAM_WR_L, launch_u)
        elif t < 4.40:
            wr_l_raw = SLAM_WR_L; l_locked = 1.0
        elif t < 4.86:
            wr_l_raw = _bezier3(SLAM_WR_L, (-1.75, 1.15, 0.72), _vadd(l_roar, (-0.15, -0.18, 0.14)), l_roar, _sm5(4.40, 4.86, t))
        elif t < 6.26:
            if t < 4.91: wr_l_raw = _vmix(l_roar, l_wind, _sm5(4.76, 4.91, t))
            elif t < 5.15: wr_l_raw = _bezier3(l_wind, tp(-1.98,1.92,0.76), tp(-1.10,1.62,1.04), l_strike, _sm5(4.91, 5.15, t))
            elif t < 5.78: wr_l_raw = _bezier3(l_strike, tp(-1.18,1.56,0.98), tp(-2.06,1.92,0.52), l_wind, _sm5(5.15, 5.78, t))
            elif t < 6.02: wr_l_raw = _bezier3(l_wind, tp(-1.96,1.92,0.78), tp(-1.06,1.60,1.06), l_strike, _sm5(5.78, 6.02, t))
            else: wr_l_raw = _vmix(l_strike, l_gather, _sm5(6.02, 6.26, t))
        elif t < 6.60:
            wr_l_raw = _vmix(l_gather, _vadd(l_gather, (-0.18, -0.06, 0.04)), _sm5(6.26, 6.60, t))
        else:
            wr_l_raw = _bezier3(_vadd(l_gather, (-0.18, -0.06, 0.04)), tp(-2.22,1.95,0.58), tp(-2.26,3.38,0.30), l_wizard, _sm5(6.60, 7.50, t))

        sp_w = _smstep(4.42, 4.60, t)
        hzw, zw = (5.2, 0.65) if t < 6.50 else (3.6, 0.50)
        lx, lvx = _spring_f(wr_l_s[0], wr_l_sv[0], wr_l_raw[0], hzw, zw, sdt)
        ly, lvy = _spring_f(wr_l_s[1], wr_l_sv[1], wr_l_raw[1], hzw, zw, sdt)
        lz, lvz = _spring_f(wr_l_s[2], wr_l_sv[2], wr_l_raw[2], hzw, zw, sdt)
        rx, rvx = _spring_f(wr_r_s[0], wr_r_sv[0], wr_r_raw[0], hzw, zw, sdt)
        ry, rvy = _spring_f(wr_r_s[1], wr_r_sv[1], wr_r_raw[1], hzw, zw, sdt)
        rz, rvz = _spring_f(wr_r_s[2], wr_r_sv[2], wr_r_raw[2], hzw, zw, sdt)
        wr_l_s, wr_l_sv = _vmix(wr_l_raw, (lx,ly,lz), sp_w), (lvx*sp_w, lvy*sp_w, lvz*sp_w)
        wr_r_s, wr_r_sv = _vmix(wr_r_raw, (rx,ry,rz), sp_w), (rvx*sp_w, rvy*sp_w, rvz*sp_w)

        if tick % 5 == 0:
            if t < 3.05:
                sub_y = pel_p[1] - _mix(0.76, 0.88, _sm5(2.30, 3.05, t))
                sub_z = pel_p[2] - 0.14
                ank_l_tgt = (-0.78 + com_x, sub_y, sub_z)
                ank_r_tgt = ( 0.78 + com_x, sub_y, sub_z)
            elif t < 4.05:
                tuck = math.sin(PI * launch_u)
                base_y = _mix(0.86, ANKLE_Y_PLANT, launch_u)
                air_y = base_y + 2.54 * tuck * (0.95 + 0.10 * math.sin(PI * launch_u))
                air_z = _mix(-2.90, SLAM_ANK_L[2], launch_u) + 0.24 * tuck
                ank_l_tgt = (-0.82, air_y, air_z)
                ank_r_tgt = ( 0.82, air_y, air_z)
            else:
                ank_l_tgt = SLAM_ANK_L
                ank_r_tgt = SLAM_ANK_R

            arl = _q_rot(sp_q, _norm((-0.82, 0.05, 0.57))); apl = _q_rot(sp_q, _norm((-0.62, -0.32, -0.72)))
            arr = _q_rot(sp_q, _norm(( 0.82, 0.05, 0.57))); apr = _q_rot(sp_q, _norm(( 0.62, -0.32, -0.72)))
            lrl = _q_rot(pel_q, _norm((-0.18, -0.96, -0.18))); lpl = _q_rot(pel_q, _norm((-0.35, 0.25, 0.90)))
            lrr = _q_rot(pel_q, _norm(( 0.18, -0.96, -0.18))); lpr = _q_rot(pel_q, _norm(( 0.35, 0.25, 0.90)))

            sal = _mix(0.06, 0.03, l_locked)
            sar = _mix(0.06, 0.03, r_locked)
            slg = _mix(0.06, 0.03, landed)

            wr_l = _ik_end(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, sal)
            el_l = _ik_soft(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, apl, arl, sal)
            wr_r = _ik_end(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, sar)
            el_r = _ik_soft(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, apr, arr, sar)
            ank_l = _ik_end(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, slg)
            kn_l  = _ik_soft(hip_l, ank_l_tgt, L1_LEG, L2_LEG, lpl, lrl, slg)
            ank_r = _ik_end(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, slg)
            kn_r  = _ik_soft(hip_r, ank_r_tgt, L1_LEG, L2_LEG, lpr, lrr, slg)

            f_chest = _frame_from_q(BIND_SPINE, ch_p, sp_q)
            neck_w = _xform_pt(f_chest, BIND_NECK)
            head_q = _q_mul(sp_q, _rot_yxz(head_yaw, head_pitch, head_roll))
            head_w = _vadd(neck_w, _q_rot(head_q, _vsub(BIND_HEAD, BIND_NECK)))
            eye_l_w = _vadd(head_w, _q_rot(head_q, _vsub(EMBER_L, BIND_HEAD)))
            eye_r_w = _vadd(head_w, _q_rot(head_q, _vsub(EMBER_R, BIND_HEAD)))
            sternum_w = _xform_pt(f_chest, (0.0, 1.56, 0.52))

            frames.append({
                "frame": tick // 5, "t": round(t, 4),
                "com": (com_x, bob_y, com_z), "yaw": yaw,
                "pel_p": pel_p, "pel_q": pel_q, "ch_p": ch_p, "sp_q": sp_q,
                "neck_w": neck_w, "head_w": head_w, "head_q": head_q,
                "eye_l_w": eye_l_w, "eye_r_w": eye_r_w, "sternum_w": sternum_w,
                "sh_l": sh_l, "el_l": el_l, "wr_l": wr_l, "wr_l_tgt": wr_l_s,
                "sh_r": sh_r, "el_r": el_r, "wr_r": wr_r, "wr_r_tgt": wr_r_s,
                "hip_l": hip_l, "kn_l": kn_l, "ank_l": ank_l, "ank_l_tgt": ank_l_tgt,
                "hip_r": hip_r, "kn_r": kn_r, "ank_r": ank_r, "ank_r_tgt": ank_r_tgt,
                "withers": withers, "shrug_l": shrug_l, "shrug_r": shrug_r,
                "jaw": jaw, "hand_open": _sm5(6.80, 7.42, t),
                "rumble": rumble_sig, "roar_pk": roar_pk_sig, "flash": _clamp(chest_flash, 0.0, 1.0),
                "erupt": erupt_sig, "shock_age": shock_age, "eye_glow": eye_glow, "wiz_lift": wiz_lift,
                "l_locked": l_locked, "r_locked": r_locked, "landed": landed,
                "elbow_l_deg": _hinge_deg(sh_l, el_l, wr_l),
                "elbow_r_deg": _hinge_deg(sh_r, el_r, wr_r),
                "knee_l_deg":  _hinge_deg(hip_l, kn_l, ank_l),
                "knee_r_deg":  _hinge_deg(hip_r, kn_r, ank_r),
            })
    return frames


def pose_65_slabs(fr: dict) -> list[tuple[tuple[float,float,float], float, float, int]]:
    """Transform all 65 obsidian slabs into world space (returns (center, radius, tone, group))."""
    t = fr["t"]
    f_pelvis = _frame_from_q(BIND_PELVIS, fr["pel_p"], fr["pel_q"])
    f_chest  = _frame_from_q(BIND_SPINE, fr["ch_p"], fr["sp_q"])
    wq = _q_mul(fr["sp_q"], _rot_yxz(0.0, -0.22 * fr["withers"], 0.0))
    f_withers = _frame_from_q((0.0, 2.30, -0.38),
        _xform_pt(f_chest, (0.0, 2.30 + 0.06*fr["withers"], -0.38 - 0.04*fr["withers"])), wq)
    f_scap_l = _frame_from_q(BIND_SH_L, fr["sh_l"], _q_mul(fr["sp_q"], _rot_yxz(0, 0, -0.18*fr["shrug_l"])))
    f_scap_r = _frame_from_q(BIND_SH_R, fr["sh_r"], _q_mul(fr["sp_q"], _rot_yxz(0, 0,  0.18*fr["shrug_r"])))

    def seg_pole(a, b, c):
        ab = _vsub(b, a); ac = _norm(_vsub(c, a))
        return _norm(_vsub(ab, _vmul(ac, _dot(ab, ac))))

    bpl = seg_pole(BIND_SH_L, BIND_EL_L, BIND_WR_L); lpl = seg_pole(fr["sh_l"], fr["el_l"], fr["wr_l"])
    f_uarm_l = _frame_from_seg(BIND_SH_L, BIND_EL_L, bpl, fr["sh_l"], fr["el_l"], lpl)
    f_farm_l = _frame_from_seg(BIND_EL_L, BIND_WR_L, bpl, fr["el_l"], fr["wr_l"], lpl)

    bpr = seg_pole(BIND_SH_R, BIND_EL_R, BIND_WR_R); lpr = seg_pole(fr["sh_r"], fr["el_r"], fr["wr_r"])
    f_uarm_r = _frame_from_seg(BIND_SH_R, BIND_EL_R, bpr, fr["sh_r"], fr["el_r"], lpr)
    f_farm_r = _frame_from_seg(BIND_EL_R, BIND_WR_R, bpr, fr["el_r"], fr["wr_r"], lpr)

    bkl = seg_pole(BIND_HIP_L, BIND_KN_L, BIND_ANK_L); lkl = seg_pole(fr["hip_l"], fr["kn_l"], fr["ank_l"])
    f_thigh_l = _frame_from_seg(BIND_HIP_L, BIND_KN_L, bkl, fr["hip_l"], fr["kn_l"], lkl)
    f_shin_l  = _frame_from_seg(BIND_KN_L, BIND_ANK_L, bkl, fr["kn_l"], fr["ank_l"], lkl)

    bkr = seg_pole(BIND_HIP_R, BIND_KN_R, BIND_ANK_R); lkr = seg_pole(fr["hip_r"], fr["kn_r"], fr["ank_r"])
    f_thigh_r = _frame_from_seg(BIND_HIP_R, BIND_KN_R, bkr, fr["hip_r"], fr["kn_r"], lkr)
    f_shin_r  = _frame_from_seg(BIND_KN_R, BIND_ANK_R, bkr, fr["kn_r"], fr["ank_r"], lkr)

    roar_ph  = _sm5(4.42, 4.82, t) * (1.0 - _sm5(6.22, 6.45, t))
    chest_ph = _sm5(4.90, 5.10, t) * (1.0 - _sm5(6.18, 6.38, t))
    rim_ph_l = _sm5(1.90, 2.25, t) * (1.0 - _sm5(3.02, 3.20, t))
    rim_ph_r = _sm5(1.65, 1.90, t) * (1.0 - _sm5(3.02, 3.20, t))
    wl = fr["wiz_lift"]
    f_hand_l = _frame_from_q(BIND_WR_L, fr["wr_l"], _rot_yxz(
        fr["yaw"] + 0.35*roar_ph + 0.85*chest_ph - 0.35*wl,
        -0.32*rim_ph_l - 0.40*roar_ph + 0.16*chest_ph - 1.45*wl,
        0.55*roar_ph + 0.65*chest_ph + 2.20*wl))
    f_hand_r = _frame_from_q(BIND_WR_R, fr["wr_r"], _rot_yxz(
        fr["yaw"] - 0.35*roar_ph - 0.85*chest_ph + 0.35*wl,
        -0.32*rim_ph_r - 0.40*roar_ph + 0.16*chest_ph - 1.45*wl,
        -0.55*roar_ph - 0.65*chest_ph - 2.20*wl))
    foot_air = math.sin(PI * _clamp((t - 3.05)/1.0, 0.0, 1.0)) if (3.05 <= t < 4.05) else 0.0
    f_foot_l = _frame_from_q(BIND_ANK_L, fr["ank_l"], _rot_yxz(fr["yaw"], -0.32*foot_air, 0.0))
    f_foot_r = _frame_from_q(BIND_ANK_R, fr["ank_r"], _rot_yxz(fr["yaw"], -0.32*foot_air, 0.0))

    out = []
    for i, (cb, _ax, radii, tone) in enumerate(SLAB_LAYOUT):
        if i == 0: bf, grp = f_pelvis, 0
        elif 4 <= i <= 8: bf, grp = f_withers, 0
        elif i in (15, 16): bf, grp = f_scap_l, 1
        elif i in (17, 18): bf, grp = f_uarm_l, 1
        elif i in (19, 20): bf, grp = f_farm_l, 1
        elif 21 <= i <= 32: bf, grp = f_hand_l, 2
        elif i in (33, 34): bf, grp = f_thigh_l, 3
        elif i == 35: bf, grp = f_shin_l, 3
        elif 36 <= i <= 39: bf, grp = f_foot_l, 3
        elif i in (40, 41): bf, grp = f_scap_r, 4
        elif i in (42, 43): bf, grp = f_uarm_r, 4
        elif i in (44, 45): bf, grp = f_farm_r, 4
        elif 46 <= i <= 57: bf, grp = f_hand_r, 5
        elif i in (58, 59): bf, grp = f_thigh_r, 6
        elif i == 60: bf, grp = f_shin_r, 6
        elif 61 <= i <= 64: bf, grp = f_foot_r, 6
        else: bf, grp = f_chest, 0

        c_b = cb
        if fr["hand_open"] > 0.001 and ((23 <= i <= 32) or (48 <= i <= 57)):
            kn_bar = (-1.46, 0.25, 0.98) if i <= 32 else (1.46, 0.25, 1.24)
            sx = _clamp((c_b[0] - kn_bar[0]) * 2.2, -1.0, 1.0)
            qu = _rot_yxz(sx * 0.28 * fr["hand_open"], -0.62 * fr["hand_open"], 0.0)
            c_b = _vadd(kn_bar, _q_rot(qu, _vsub(c_b, kn_bar)))
        cw = _xform_pt(bf, c_b)
        rad = 0.88 * max(radii)
        out.append((cw, rad, tone, grp))
    return out


def compute_audit(frames: list[dict], out_json: Path) -> dict:
    dt_f = 1.0 / 24.0
    joints = {}
    for k in ("elbow_l_deg", "elbow_r_deg", "knee_l_deg", "knee_r_deg"):
        vals = [f[k] for f in frames]
        vels = [abs(frames[i+1][k] - frames[i][k]) / dt_f for i in range(len(frames)-1)]
        pi = max(range(len(vels)), key=lambda i: vels[i])
        joints[k] = {
            "min_deg": round(min(vals), 2),
            "max_deg": round(max(vals), 2),
            "max_deg_per_sec": round(vels[pi], 2),
            "peak_vel_t": frames[pi]["t"],
            "ik_snaps_detected": sum(1 for v in vels if v > 900.0),
        }

    # 1. Rim-grab contact errors (Right hand 1.90..3.04 s, Left hand 2.25..3.04 s)
    rim_r_errs = [_len(_vsub(f["wr_r"], RIM_GRAB_R)) * 1000.0 for f in frames if 1.91 <= f["t"] <= 3.04]
    rim_l_errs = [_len(_vsub(f["wr_l"], RIM_GRAB_L)) * 1000.0 for f in frames if 2.26 <= f["t"] <= 3.04]
    max_rim_err_mm = max(max(rim_r_errs), max(rim_l_errs))

    # 2. Launch apex clearance above rim (RIM_CREST_Y = 1.60 m)
    flight_f = [f for f in frames if 3.05 <= f["t"] <= 4.05]
    apex_pel_f = max(flight_f, key=lambda f: f["pel_p"][1])
    apex_foot_f = max(flight_f, key=lambda f: min(f["ank_l"][1], f["ank_r"][1]) - ANKLE_Y_PLANT)
    pelvis_above_rim_m = apex_pel_f["pel_p"][1] - RIM_CREST_Y
    foot_sole_above_rim_m = (min(apex_foot_f["ank_l"][1], apex_foot_f["ank_r"][1]) - ANKLE_Y_PLANT) - RIM_CREST_Y
    chest_above_rim_m = apex_pel_f["ch_p"][1] - RIM_CREST_Y
    head_above_rim_m = apex_pel_f["head_w"][1] - RIM_CREST_Y

    # 3. Ground-slam contact errors (knuckles 4.06..4.39 s, feet 4.06..8.50 s)
    slam_wr_errs = [max(_len(_vsub(f["wr_l"], SLAM_WR_L)), _len(_vsub(f["wr_r"], SLAM_WR_R))) * 1000.0
                    for f in frames if 4.06 <= f["t"] <= 4.39]
    slam_ank_errs = [max(_len(_vsub(f["ank_l"], SLAM_ANK_L)), _len(_vsub(f["ank_r"], SLAM_ANK_R))) * 1000.0
                     for f in frames if f["t"] >= 4.06]
    max_slam_err_mm = max(max(slam_wr_errs), max(slam_ank_errs))

    # 4. Beat 1-3 vs Beat 4-5 eye & lava glow strict gating
    b123 = [f for f in frames if f["t"] < 4.40]
    b45  = [f for f in frames if f["t"] >= 4.40]
    b123_max_glow = max(max(f["eye_glow"], f["rumble"], f["roar_pk"]) for f in b123)
    b45_max_eye   = max(f["eye_glow"] for f in b45)
    b45_max_rumb  = max(f["rumble"] for f in b45)
    b45_max_roar  = max(f["roar_pk"] for f in b45)

    # 5. Chest-pound contact verification (5.15 L, 5.58 R, 6.02 double-fist)
    def nearest_f(ts): return min(frames, key=lambda f: abs(f["t"] - ts))
    f_s1, f_s2, f_s3 = nearest_f(5.15), nearest_f(5.58), nearest_f(6.02)
    chest_strikes = {
        "strike_1_left_t": f_s1["t"],
        "strike_1_left_to_sternum_m": round(_len(_vsub(f_s1["wr_l"], f_s1["sternum_w"])), 3),
        "strike_2_right_t": f_s2["t"],
        "strike_2_right_to_sternum_m": round(_len(_vsub(f_s2["wr_r"], f_s2["sternum_w"])), 3),
        "strike_3_double_t": f_s3["t"],
        "strike_3_left_to_sternum_m": round(_len(_vsub(f_s3["wr_l"], f_s3["sternum_w"])), 3),
        "strike_3_right_to_sternum_m": round(_len(_vsub(f_s3["wr_r"], f_s3["sternum_w"])), 3),
    }

    # 6. Wizard arms apex & Volcano eruption synchronization (Beat 5: t >= 6.50 s)
    b5 = [f for f in frames if f["t"] >= 6.50]
    # Find FIRST time wizard arms reach >= 98% of max height (7.45 s) and FIRST time eruption reaches >= 98% peak (7.50 s)
    max_wr_y = max(0.5 * (f["wr_l"][1] + f["wr_r"][1]) for f in b5)
    wiz_apex_f = next(f for f in b5 if 0.5 * (f["wr_l"][1] + f["wr_r"][1]) >= max_wr_y - 0.05)
    max_erupt = max(f["erupt"] for f in b5)
    erupt_peak_f = next(f for f in b5 if f["erupt"] >= max_erupt - 0.02)
    sync_delta_s = abs(erupt_peak_f["t"] - wiz_apex_f["t"])

    zero_ik_snaps = all(j["ik_snaps_detected"] == 0 and j["min_deg"] >= 15.0 for j in joints.values())

    gates = {
        "rim_grab_contact_lt_5mm": max_rim_err_mm < 5.0,
        "launch_apex_gt_1_2m_above_rim": (pelvis_above_rim_m > 1.2 and foot_sole_above_rim_m > 1.2),
        "ground_slam_contact_lt_5mm": max_slam_err_mm < 5.0,
        "zero_ik_snaps": zero_ik_snaps,
        "eye_lava_strictly_gated_beats_4_5": (b123_max_glow == 0.0 and b45_max_eye > 0.9 and b45_max_roar > 0.9),
        "eruption_synced_within_0_15s": sync_delta_s <= 0.15,
    }

    audit = {
        "study_id": "emerge_02_heavy_colossus_haul",
        "archetype": "20-Ton Heavy Colossus Haul (Two-Arm Rim Strain -> High Ballistic Launch -> Seismic Ground Slam -> Booming Chest Roar -> Ritual Wizard Eruption)",
        "fps": 24,
        "sim_hz": 120,
        "duration_s": 8.5,
        "frame_count": len(frames),
        "all_gates_passed": all(gates.values()),
        "gates": gates,
        "rim_grab_contact": {
            "rim_crest_y_m": RIM_CREST_Y,
            "rim_grab_z_m": RIM_GRAB_Z,
            "right_arm_clamp_t_s": 1.90,
            "left_arm_clamp_t_s": 2.25,
            "max_right_rim_error_mm": round(max(rim_r_errs), 4),
            "max_left_rim_error_mm": round(max(rim_l_errs), 4),
            "max_rim_grab_contact_error_mm": round(max_rim_err_mm, 4),
        },
        "ballistic_launch": {
            "takeoff_t_s": 3.05,
            "landing_t_s": 4.05,
            "apex_t_s": apex_pel_f["t"],
            "pelvis_apex_y_m": round(apex_pel_f["pel_p"][1], 3),
            "pelvis_above_rim_m": round(pelvis_above_rim_m, 3),
            "foot_sole_above_rim_m": round(foot_sole_above_rim_m, 3),
            "chest_above_rim_m": round(chest_above_rim_m, 3),
            "head_above_rim_m": round(head_above_rim_m, 3),
        },
        "ground_slam_contact": {
            "slam_t_s": 4.05,
            "max_wrist_slam_error_mm": round(max(slam_wr_errs), 4),
            "max_ankle_slam_error_mm": round(max(slam_ank_errs), 4),
            "max_ground_slam_contact_error_mm": round(max_slam_err_mm, 4),
            "min_slam_compression_bob_y_m": round(min(f["com"][1] for f in frames if 4.05 <= f["t"] <= 4.45), 3),
        },
        "eye_and_lava_gating": {
            "beats_1_3_max_any_glow": round(b123_max_glow, 6),
            "beats_4_5_max_eye_glow": round(b45_max_eye, 4),
            "beats_4_5_max_rumble_signal": round(b45_max_rumb, 4),
            "beats_4_5_max_roar_peak_signal": round(b45_max_roar, 4),
            "roar_peak_jaw_drop_m": round(max(f["jaw"] for f in b45), 4),
        },
        "chest_pound_roar": chest_strikes,
        "wizard_eruption_sync": {
            "wizard_arms_apex_t_s": wiz_apex_f["t"],
            "wizard_arms_apex_wrist_y_m": round(max_wr_y, 3),
            "eruption_peak_t_s": erupt_peak_f["t"],
            "eruption_peak_intensity": round(max_erupt, 4),
            "sync_delta_s": round(sync_delta_s, 4),
        },
        "joints": joints,
    }
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(audit, indent=2) + "\n")
    return audit


# ---- 3D Perspective CPU Storyboard Renderer ----
STORYBOARD_12F = [
    (0.75, "1. Beat 1: Dread Bubbling Crater (0.75s)",     "dir"),
    (1.74, "2. Beat 2A: Arm Shoots Out of Magma (1.74s)", "dir"),
    (1.96, "3. Beat 2B: R-Hand Clamps Rim 0.0mm (1.96s)", "dir"),
    (2.38, "4. Beat 2C: Two-Arm Rim Grip (2.38s)",        "dir"),
    (2.78, "5. Beat 2D: 20-Ton Strain Haul (2.78s)",      "dir"),
    (3.52, "6. Beat 3A: Launch Apex +1.96m Rim (3.52s)",  "side34"),
    (4.08, "7. Beat 3B: Seismic Ground Slam (4.08s)",     "side34"),
    (4.82, "8. Beat 4A: Eyes Ignite & Roar (4.82s)",      "dir"),
    (5.15, "9. Beat 4B: Chest Pound #1 (L) (5.15s)",      "dir"),
    (6.02, "10. Beat 4C: Double-Fist Boom! (6.02s)",      "dir"),
    (7.05, "11. Beat 5A: Wizard Arms Rising (7.05s)",     "dir"),
    (7.58, "12. Beat 5B: Wizard Apex + Eruption! (7.58s)","dir"),
]


def camera_for_frame(fr: dict, cam_style: str) -> tuple[tuple[float,float,float], tuple[float,float,float], float]:
    t = fr["t"]
    if cam_style == "side34":
        # Dramatic 3/4 side angle showcasing full airborne gorilla + rim clearance + foreground ground slam!
        if t < 3.85:
            return ((-7.2, 2.85, 2.65), (0.0, 2.55, -1.65), 48.0)
        return ((-4.8, 1.95, 4.45), (0.0, 1.35, -0.45), 42.0)

    # Exact Director camera matching motion_clay.wgsl
    b2 = _sm5(1.40, 1.95, t)
    b3 = _sm5(2.85, 3.35, t)
    b4 = _sm5(4.35, 4.90, t)
    b5 = _sm5(6.30, 7.15, t)

    e1 = _vmix((0.95, 4.55, 3.45), (0.45, 4.10, 3.35), _sm5(0.0, 1.45, t))
    a1 = (0.0, 1.00, -4.65)
    e2 = (-1.55, 3.10, 3.65); a2 = (0.0, 1.80, -3.15)
    u3 = _sm5(3.05, 4.10, t)
    e3 = _vmix((-3.40, 2.95, 3.65), (-1.85, 1.70, 5.35), u3)
    a3 = _vmix((0.0, 2.65, -1.65), (0.0, 1.35, -0.10), u3)
    e4 = _vmix((0.75, 1.45, 5.15), (0.95, 1.55, 5.65), _sm5(4.50, 6.10, t))
    a4 = (0.0, 1.95, 0.05)
    drift = _mix(-0.35, 0.35, _sm5(6.50, 8.50, t))
    e5 = (drift, 1.40, 8.45); a5 = (0.0, 3.05, -1.75)

    eye = _vmix(_vmix(_vmix(_vmix(e1, e2, b2), e3, b3), e4, b4), e5, b5)
    at  = _vmix(_vmix(_vmix(_vmix(a1, a2, b2), a3, b3), a4, b4), a5, b5)
    fov = _mix(_mix(_mix(40.0, 45.0, b3), 38.0, b4), 48.0, b5)

    tr = (0.0, 0.0)
    for bt, amp, hz, dec in ((1.90,0.045,18,11),(2.25,0.05,18,11),(4.05,0.185,19,6.5),
                              (5.15,0.095,22,10),(5.58,0.095,22,10),(6.02,0.135,20,8.5),(7.38,0.14,15,2.2)):
        dx, dy = _cam_tremor(t, bt, amp, hz, dec)
        tr = (tr[0] + dx, tr[1] + dy)
    eye = (eye[0] + tr[0], eye[1] + tr[1], eye[2])
    at  = (at[0] + tr[0]*0.45, at[1] + tr[1]*0.45, at[2])
    return eye, at, fov


def make_projector(eye, at, fov_deg, w, h):
    fwd = _norm(_vsub(at, eye))
    right = _norm(_cross(fwd, (0.0, 1.0, 0.0)))
    up = _cross(right, fwd)
    aspect = w / float(h)
    tan_h = math.tan(math.radians(fov_deg) * 0.5)
    focal_y = (h * 0.5) / tan_h

    def proj(p):
        rel = _vsub(p, eye)
        z = _dot(rel, fwd)
        if z <= 0.12:
            return None
        x = _dot(rel, right) / (z * aspect * tan_h)
        y = _dot(rel, up) / (z * tan_h)
        sx = (x * 0.5 + 0.5) * w
        sy = (0.5 - y * 0.5) * h
        return (sx, sy, z, focal_y / z)

    return proj, fwd


def render_tile(fr: dict, label: str, cam_style: str, w: int = 512, h: int = 384, font_lbl=None, font_sm=None) -> Image.Image:
    t = fr["t"]
    erupt = fr["erupt"]
    eye, at, fov = camera_for_frame(fr, cam_style)
    proj, _ = make_projector(eye, at, fov, w, h)

    img = Image.new("RGB", (w, h), (14, 16, 22))
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Atmospheric volcanic twilight sky gradient (warms dramatically with caldera eruption!)
    for y in range(0, h, 3):
        u = y / float(h)
        r = int(_clamp(_mix(22, 46, u) + 125 * erupt * (1.0 - 0.55 * u), 0, 255))
        g = int(_clamp(_mix(26, 36, u) + 38 * erupt * (1.0 - 0.65 * u), 0, 255))
        b = int(_clamp(_mix(38, 44, u) + 8 * erupt, 0, 255))
        draw.rectangle((0, y, w, y + 3), fill=(r, g, b))

    # 2. Foreground volcanic basalt floor (y = 0.0 m) + distance grid lines
    floor_quad = [(-9,0,-2.0), (9,0,-2.0), (9,0,5.5), (-9,0,5.5)]
    fp = [proj(p) for p in floor_quad]
    if all(fp):
        draw.polygon([(p[0], p[1]) for p in fp], fill=(22, 24, 29, 255))
    for gz in (-1, 0, 1, 2, 3):
        a, b = proj((-5.5, 0.0, float(gz))), proj((5.5, 0.0, float(gz)))
        if a and b:
            draw.line((a[0], a[1], b[0], b[1]), fill=(46, 50, 60, 150), width=1)
    for gx in range(-4, 5):
        a, b = proj((float(gx), 0.0, -1.6)), proj((float(gx), 0.0, 3.5))
        if a and b:
            draw.line((a[0], a[1], b[0], b[1]), fill=(46, 50, 60, 130), width=1)

    # 3. Beat 5 Towering Behind-Him Volcano Lava Fountain, Ash Plume & Radial Shockwave!
    if erupt > 0.02:
        plume_h = _mix(2.6, 12.2, erupt)
        # Billowing dark volcanic ash column lit from within
        for k in range(14):
            hu = k / 13.0
            py = LAVA_POOL_Y + hu * plume_h
            sway = 0.35 * math.sin(hu * 5.0 - t * 3.0)
            p_ash = proj((sway, py, CRATER_Z - 0.2))
            if p_ash:
                rad_px = max(8.0, _mix(1.3, 4.4, math.sqrt(hu)) * erupt * p_ash[3])
                aa = int(_clamp((120 + 70 * (1.0 - hu)) * erupt, 0, 210))
                cr = int(_mix(95, 28, hu))
                cg = int(_mix(32, 22, hu))
                cb = int(_mix(20, 26, hu))
                draw.ellipse((p_ash[0]-rad_px, p_ash[1]-rad_px*0.75, p_ash[0]+rad_px, p_ash[1]+rad_px*0.75),
                             fill=(cr, cg, cb, aa))
        # Blazing incandescent core lava fountain column
        for k in range(18):
            hu = k / 17.0
            py = LAVA_POOL_Y + hu * plume_h * 0.88
            px_w = 0.22 * math.sin(hu * 8.0 - t * 6.5)
            p_c = proj((px_w, py, CRATER_Z))
            if p_c:
                rad_px = max(5.0, _mix(1.15, 2.35, hu * hu) * (0.55 + 0.55 * erupt) * p_c[3])
                r_col = 255
                g_col = int(_clamp(_mix(230, 75, hu), 40, 245))
                b_col = int(_clamp(_mix(95, 18, hu), 10, 130))
                al = int(_clamp(210 * (1.0 - 0.55 * hu) * erupt, 0, 235))
                draw.ellipse((p_c[0]-rad_px, p_c[1]-rad_px*0.9, p_c[0]+rad_px, p_c[1]+rad_px*0.9),
                             fill=(r_col, g_col, b_col, al))
        # Ballistic magma bombs arcing outward from the caldera!
        for b_i in range(14):
            ang = b_i * 2.39996 + 0.4
            phase = ((t * 1.35 + b_i * 0.17) % 1.0)
            br = (0.7 + 4.8 * phase) * erupt
            by = LAVA_POOL_Y + (3.8 + 5.8 * (b_i % 3) * 0.4) * phase * (1.0 - 0.65 * phase) * erupt
            pb = proj((br * math.cos(ang), by, CRATER_Z + br * math.sin(ang) * 0.65))
            if pb:
                rr = max(2.0, 0.11 * pb[3])
                draw.ellipse((pb[0]-rr, pb[1]-rr, pb[0]+rr, pb[1]+rr), fill=(255, 180, 45, 235))
        # Expanding radial volcanic shockwave ring!
        sa = fr["shock_age"]
        if 0.0 < sa < 1.35:
            ring_y = 2.2 + 2.6 * sa
            ring_r = 1.6 + 7.2 * sa
            pts = []
            for s in range(36):
                th = 2.0 * PI * s / 36.0
                ps = proj((ring_r * math.cos(th), ring_y, CRATER_Z + ring_r * math.sin(th)))
                if ps: pts.append((ps[0], ps[1]))
            if len(pts) >= 4:
                al = int(_clamp(230 * math.exp(-sa * 1.9), 0, 230))
                draw.line(pts + [pts[0]], fill=(255, 175, 65, al), width=4)

    # 4. Back half of Volcanic Crater Wall + Bubbling Molten Magma Pool
    def rim_pt(th, r_scale=1.0, y_override=None):
        x = CRATER_RX * r_scale * math.cos(th)
        z = CRATER_Z + CRATER_RZ * r_scale * math.sin(th)
        if y_override is not None:
            return (x, y_override, z)
        # Flatten front grip zones (x = +/-1.62, z = -2.714) to exact y = 1.60 m
        gl = math.exp(-((x + 1.62)**2 + (z + 2.714)**2) * 2.2)
        gr = math.exp(-((x - 1.62)**2 + (z + 2.714)**2) * 2.2)
        gf = _clamp(gl + gr, 0.0, 1.0)
        jag = (0.28*math.sin(th*5.0+0.6) + 0.16*math.sin(th*11.0-1.2)) * (1.0 - gf)
        back_h = 0.35 * _smstep(0.1, -0.8, math.sin(th))
        return (x, RIM_CREST_Y + jag + back_h, z)

    # Back caldera basalt wall (sin(th) <= 0, i.e., th in [pi, 2*pi])
    back_top = [proj(rim_pt(PI + PI * k / 24.0)) for k in range(25)]
    back_bot = [proj(rim_pt(PI + PI * k / 24.0, 1.48, 0.0)) for k in range(24, -1, -1)]
    if all(back_top) and all(back_bot):
        poly = [(p[0], p[1]) for p in back_top] + [(p[0], p[1]) for p in back_bot]
        draw.polygon(poly, fill=(28, 25, 28, 255), outline=(65, 48, 42, 220))

    # Active molten lava pool inside the crater (y = 0.65 m)
    lava_pts = [proj(rim_pt(2.0 * PI * k / 36.0, 0.92, LAVA_POOL_Y)) for k in range(36)]
    if all(lava_pts):
        draw.polygon([(p[0], p[1]) for p in lava_pts], fill=(235, 82, 16, 245), outline=(255, 165, 38, 255))
        # Bubbling magma domes inside the pool!
        domes = [
            ( 0.85, -4.25, 0.55 + 0.18 * math.sin(t * 3.1)),
            (-1.05, -4.60, 0.50 + 0.16 * math.sin(t * 2.6 + 1.9)),
            ( 0.10, -5.55, 0.60 + 0.18 * math.sin(t * 2.2 + 3.4)),
        ]
        # Pre-emergence bulge where colossal right arm punches out (1.05..1.90 s)
        em_env = _sm5(1.05, 1.50, t) * (1.0 - _sm5(1.80, 2.20, t))
        if em_env > 0.05:
            domes.append((1.55, -2.95, 0.45 + 0.45 * em_env))
        for dx, dz, dr in domes:
            pd = proj((dx, LAVA_POOL_Y + 0.18 * dr, dz))
            if pd:
                rx = max(6.0, dr * 0.85 * pd[3])
                ry = max(3.5, dr * 0.42 * pd[3])
                draw.ellipse((pd[0]-rx, pd[1]-ry, pd[0]+rx, pd[1]+ry),
                             fill=(255, 198, 48, 235), outline=(255, 240, 140, 240))
        # Rising incandescent volcanic ember sparks above active bubbling magma!
        for ei in range(16):
            ex = math.sin(ei * 2.17 + 0.5) * 2.2
            ez = CRATER_Z + math.cos(ei * 1.73 + 0.8) * 1.6
            ep = (t * 0.55 + ei * 0.19) % 1.0
            ey = LAVA_POOL_Y + 0.25 + 2.35 * ep
            pe = proj((ex + 0.25 * math.sin(ep * 6.0 + ei), ey, ez))
            if pe:
                er_p = max(1.5, 0.045 * pe[3])
                al_e = int(235 * (1.0 - ep))
                draw.ellipse((pe[0]-er_p, pe[1]-er_p, pe[0]+er_p, pe[1]+er_p), fill=(255, 175, 45, al_e))

    # 5. Depth-sorted 66-Rock Jet-Black Obsidian Gorilla + Front Crater Rim Wall!
    # Anything below LAVA_POOL_Y inside the caldera is submerged under opaque molten magma (hidden!).
    # Anything behind the curved front rim ellipse z_rim(x) AND below RIM_CREST_Y is strictly
    # inside the crater bowl -> drawn BEFORE the front basalt wall for exact rim occlusion!
    def z_front_rim(x_val: float) -> float:
        nx = _clamp(x_val / CRATER_RX, -0.999, 0.999)
        return CRATER_Z + CRATER_RZ * math.sqrt(max(0.0, 1.0 - nx * nx))

    slabs = pose_65_slabs(fr)
    inside_items = []
    outside_items = []
    for cw, rad, tone, grp in slabs:
        in_crater_xz = ((cw[0] / (CRATER_RX * 1.05))**2 + ((cw[2] - CRATER_Z) / (CRATER_RZ * 1.05))**2) < 1.05
        if in_crater_xz and (cw[1] + rad * 0.45 < LAVA_POOL_Y):
            continue
        p = proj(cw)
        if not p:
            continue
        is_inside = (cw[2] < z_front_rim(cw[0]) - 0.02) and (cw[1] < RIM_CREST_Y + 0.02)
        item = (p[2], "slab", p, rad, tone, cw, grp)
        if is_inside:
            inside_items.append(item)
        else:
            outside_items.append(item)

    # Head item (66th rock)
    head_submerged = (((fr["head_w"][0] / CRATER_RX)**2 + ((fr["head_w"][2] - CRATER_Z) / CRATER_RZ)**2) < 1.05
                      and fr["head_w"][1] + 0.35 < LAVA_POOL_Y)
    ph = None if head_submerged else proj(fr["head_w"])
    if ph:
        head_inside = (fr["head_w"][2] < z_front_rim(fr["head_w"][0]) - 0.02) and (fr["head_w"][1] < RIM_CREST_Y + 0.02)
        h_item = (ph[2], "head", ph, 0.56, 0.65, fr["head_w"], 7)
        (inside_items if head_inside else outside_items).append(h_item)

    def draw_rock_item(item):
        _, kind, p, rad, tone, cw, grp = item
        sx, sy, z, scale = p
        r_px = max(2.5, rad * scale)
        # True jet-black volcanic obsidian glass shading (deep obsidian core + crisp specular cleavage rim!)
        v_base = int(9 + 13 * tone)
        spec_rim = (95, 118, 148, 235) if erupt < 0.25 else (240, 122, 46, 245)
        if kind == "head":
            draw.ellipse((sx - r_px*0.96, sy - r_px*1.04, sx + r_px*0.96, sy + r_px*(0.96 + 0.42*fr["jaw"])),
                         fill=(12, 13, 18, 255), outline=spec_rim, width=2)
            draw.arc((sx - r_px*0.75, sy - r_px*0.85, sx + r_px*0.75, sy + r_px*0.15),
                     205, 335, fill=(140, 165, 205, 210), width=2)
            if fr["jaw"] > 0.06:
                my = sy + r_px * 0.45
                mr_x = r_px * 0.42
                mr_y = r_px * (0.12 + 0.65 * fr["jaw"])
                m_fill = (175, 26, 12, 245) if fr["roar_pk"] > 0.2 else (6, 4, 5, 245)
                draw.ellipse((sx - mr_x, my - mr_y, sx + mr_x, my + mr_y), fill=m_fill, outline=(95, 35, 22, 210))
            # STRICTLY GATED EYES & ORBITAL CRACKS: fierce horizontal obsidian slits + jagged orbital veins!
            pe_l = proj(fr["eye_l_w"])
            pe_r = proj(fr["eye_r_w"])
            for idx_e, pe in enumerate((pe_l, pe_r)):
                if not pe: continue
                erx = max(3.5, 0.115 * pe[3])
                ery = max(2.0, 0.052 * pe[3])
                side = -1.0 if idx_e == 0 else 1.0
                if fr["eye_glow"] > 0.01:
                    # Tight fierce amber->crimson ember bloom (never oversized blobs!)
                    ec_halo = (255, int(_mix(115, 32, fr["roar_pk"])), 14, int(115 * fr["eye_glow"]))
                    ec_core = (255, int(_mix(225, 115, fr["roar_pk"])), 35, 255)
                    draw.ellipse((pe[0]-erx*1.65, pe[1]-ery*1.9, pe[0]+erx*1.65, pe[1]+ery*1.9), fill=ec_halo)
                    # Crisp 4-branch carved orbital magma fissures radiating across obsidian brow & cheek!
                    rumb = fr["rumble"]
                    vein_c = (255, int(_mix(125, 42, fr["roar_pk"])), 16, int(245 * rumb))
                    for dx, dy in ((side*1.7,-1.9), (side*2.3,-0.6), (side*1.5,1.8), (side*0.6,2.1)):
                        mx = pe[0] + dx * 0.55 * erx * rumb
                        my = pe[1] + dy * 0.55 * erx * rumb + 2.0 * side
                        ex = pe[0] + dx * erx * rumb
                        ey = pe[1] + dy * erx * rumb
                        draw.line((pe[0], pe[1], mx, my, ex, ey), fill=vein_c, width=2)
                    draw.ellipse((pe[0]-erx, pe[1]-ery, pe[0]+erx, pe[1]+ery), fill=ec_core, outline=(255, 245, 190, 240))
                else:
                    # Cold pitch-black volcanic glass eye socket (0 glow!)
                    draw.ellipse((pe[0]-erx, pe[1]-ery, pe[0]+erx, pe[1]+ery), fill=(5, 6, 9, 255), outline=(45, 52, 65, 160))
        else:
            fill_c = (v_base, v_base + 1, v_base + 5, 248)
            draw.ellipse((sx - r_px, sy - r_px, sx + r_px, sy + r_px), fill=fill_c, outline=spec_rim, width=1)
            if cw[1] < 2.2 and cw[2] < -1.0:
                draw.arc((sx - r_px*0.8, sy - r_px*0.8, sx + r_px*0.8, sy + r_px*0.8),
                         35, 145, fill=(235, 92, 22, 155), width=2)

    for it in sorted(inside_items, key=lambda x: -x[0]):
        draw_rock_item(it)

    # Front Basalt Crater Rim Wall (th in [0, pi], facing camera!)
    front_top = [proj(rim_pt(PI * k / 28.0)) for k in range(29)]
    front_bot = [proj(rim_pt(PI * k / 28.0, 1.50, 0.0)) for k in range(28, -1, -1)]
    if all(front_top) and all(front_bot):
        poly = [(p[0], p[1]) for p in front_top] + [(p[0], p[1]) for p in front_bot]
        draw.polygon(poly, fill=(18, 19, 24, 252), outline=(72, 62, 58, 220))
        draw.line([(p[0], p[1]) for p in front_top], fill=(235, 118, 42, 240), width=2)

    for it in sorted(outside_items, key=lambda x: -x[0]):
        draw_rock_item(it)

    # 6. Crisp Anatomical Kinematic Skeleton Overlay (only draw segments visible above rim/lava!)
    def seg(p0, p1, color, wd=3):
        # Hide segments occluded behind the curved front basalt crater wall or under lava!
        p0_hid = (p0[1] < RIM_CREST_Y - 0.02 and p0[2] < z_front_rim(p0[0]))
        p1_hid = (p1[1] < RIM_CREST_Y - 0.02 and p1[2] < z_front_rim(p1[0]))
        if p0_hid and p1_hid:
            return
        a, b = proj(p0), proj(p1)
        if a and b:
            draw.line((a[0], a[1], b[0], b[1]), fill=color, width=wd)

    sk_al = 225
    seg(fr["pel_p"], fr["ch_p"], (120, 225, 255, sk_al), 3)
    seg(fr["ch_p"], fr["head_w"], (120, 225, 255, sk_al), 3)
    seg(fr["sh_l"], fr["sh_r"], (100, 200, 245, sk_al), 2)
    seg(fr["sh_l"], fr["el_l"], (95, 245, 195, sk_al), 3)
    seg(fr["el_l"], fr["wr_l"], (95, 245, 195, sk_al), 3)
    seg(fr["sh_r"], fr["el_r"], (255, 210, 90, sk_al), 3)
    seg(fr["el_r"], fr["wr_r"], (255, 210, 90, sk_al), 3)
    seg(fr["hip_l"], fr["kn_l"], (170, 165, 255, sk_al), 3)
    seg(fr["kn_l"], fr["ank_l"], (170, 165, 255, sk_al), 3)
    seg(fr["hip_r"], fr["kn_r"], (215, 155, 255, sk_al), 3)
    seg(fr["kn_r"], fr["ank_r"], (215, 155, 255, sk_al), 3)

    # Contact & Impact Indicator Rings
    def ring(pt, col, r=10):
        pp = proj(pt)
        if pp:
            draw.ellipse((pp[0]-r, pp[1]-r, pp[0]+r, pp[1]+r), outline=col, width=3)

    if fr["r_locked"] > 0.5:
        ring(fr["wr_r"], (80, 255, 130, 255), 11)
    if fr["l_locked"] > 0.5:
        ring(fr["wr_l"], (80, 255, 130, 255), 11)
    if fr["landed"] > 0.5 and t <= 4.35:
        ring(fr["ank_l"], (80, 255, 130, 255), 9)
        ring(fr["ank_r"], (80, 255, 130, 255), 9)
        # Ground-slam shockwave ring on basalt floor!
        sa_g = max(0.0, t - 4.05)
        if sa_g < 0.40:
            rr = 1.2 + 5.5 * sa_g
            pts = [proj((rr*math.cos(2*PI*k/28), 0.04, rr*math.sin(2*PI*k/28))) for k in range(28)]
            pts = [(p[0], p[1]) for p in pts if p]
            if len(pts) > 4:
                draw.line(pts + [pts[0]], fill=(255, 190, 95, 210), width=3)
    # Chest-pound impact flash ring!
    if fr["flash"] > 0.25:
        ring(fr["sternum_w"], (255, 85, 35, 240), int(14 + 18 * fr["flash"]))

    # Airborne launch trajectory arc overlay on Beat 3A frame!
    if 3.10 <= t <= 3.95:
        arc_pts = []
        for k in range(21):
            u = k / 20.0
            az = _mix(-2.55, 0.0, u) - 0.45
            ay = 0.92 + _mix(0.82, -0.10, u) + 4.0 * 2.26 * u * (1.0 - u)
            pa = proj((0.0, ay, az))
            if pa: arc_pts.append((pa[0], pa[1]))
        if len(arc_pts) > 2:
            draw.line(arc_pts, fill=(255, 220, 95, 220), width=2)
        # Vertical clearance arrow from rim crest (1.60m) to pelvis apex!
        p_rim = proj((0.0, RIM_CREST_Y, fr["pel_p"][2]))
        p_pel = proj(fr["pel_p"])
        if p_rim and p_pel:
            draw.line((p_rim[0], p_rim[1], p_pel[0], p_pel[1]), fill=(90, 255, 150, 240), width=2)

    # 7. Crisp Title & Live Telemetry Overlay
    draw.rectangle((0, 0, w, 28), fill=(10, 12, 16, 215))
    draw.text((8, 6), label, fill=(242, 245, 250), font=font_lbl)

    # Bottom telemetry bar
    glow_str = f"EYE/LAVA={fr['eye_glow']:.2f}/{fr['roar_pk']:.2f}" if fr["eye_glow"] > 0.0 else "EYE/LAVA=0.00 (COLD)"
    telem = f"pelY={fr['pel_p'][1]:.2f}m  wrY={max(fr['wr_l'][1],fr['wr_r'][1]):.2f}m  {glow_str}"
    if erupt > 0.01:
        telem += f"  ERUPT={erupt:.2f}"
    draw.rectangle((0, h - 22, w, h), fill=(10, 12, 16, 205))
    t_col = (255, 145, 70) if (fr["eye_glow"] > 0.0 or erupt > 0.1) else (155, 215, 240)
    draw.text((8, h - 18), telem, fill=t_col, font=font_sm)

    return img


def render_storyboard_12f(frames: list[dict], audit: dict, out_path: Path):
    try:
        font_title = ImageFont.load_default(size=21)
        font_lbl = ImageFont.load_default(size=14)
        font_sm = ImageFont.load_default(size=12)
    except TypeError:
        font_title = font_lbl = font_sm = ImageFont.load_default()

    tw, th = 512, 384
    cols, rows = 4, 3
    hdr_h = 46
    canvas = Image.new("RGB", (tw * cols, th * rows + hdr_h), (12, 14, 18))
    draw = ImageDraw.Draw(canvas)

    status = "ALL 6 GATES PASS" if audit["all_gates_passed"] else "GATE FAIL"
    title = (
        f"Obsidian Gorilla v4 -- emerge_02_heavy_colossus_haul (8.5s) | {status} | "
        f"RimErr={audit['rim_grab_contact']['max_rim_grab_contact_error_mm']:.2f}mm  "
        f"Apex=+{audit['ballistic_launch']['pelvis_above_rim_m']:.2f}m(foot+{audit['ballistic_launch']['foot_sole_above_rim_m']:.2f}m)  "
        f"SlamErr={audit['ground_slam_contact']['max_ground_slam_contact_error_mm']:.2f}mm  "
        f"Sync={audit['wizard_eruption_sync']['sync_delta_s']:.2f}s"
    )
    draw.rectangle((0, 0, tw * cols, hdr_h), fill=(18, 22, 30))
    draw.text((14, 12), title, fill=(248, 232, 185) if audit["all_gates_passed"] else (255, 95, 95), font=font_title)

    for idx, (ts, lbl, cstyle) in enumerate(STORYBOARD_12F):
        fr = min(frames, key=lambda f: abs(f["t"] - ts))
        tile = render_tile(fr, lbl, cstyle, tw, th, font_lbl=font_lbl, font_sm=font_sm)
        cx = (idx % cols) * tw
        cy = hdr_h + (idx // cols) * th
        canvas.paste(tile, (cx, cy))
        draw.rectangle((cx, cy, cx + tw - 1, cy + th - 1), outline=(45, 52, 64), width=1)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "WEBP", quality=92, method=6)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=ROOT / "renders")
    parser.add_argument("--mode", choices=("cpu-verify",), default="cpu-verify")
    args = parser.parse_args()

    t0 = time.monotonic()
    out_dir = args.out_dir.resolve()
    frames = simulate_trajectory()
    audit = compute_audit(frames, out_dir / "motion_audit.json")
    render_storyboard_12f(frames, audit, out_dir / "cpu_emerge_12f.webp")

    print(f"CPU verification finished in {time.monotonic() - t0:.2f}s -> {out_dir}")
    print("GATES:", json.dumps(audit["gates"], indent=2))
    print("Rim grab:", json.dumps(audit["rim_grab_contact"]))
    print("Launch:", json.dumps(audit["ballistic_launch"]))
    print("Slam:", json.dumps(audit["ground_slam_contact"]))
    print("Glow gating:", json.dumps(audit["eye_and_lava_gating"]))
    print("Wizard/Eruption sync:", json.dumps(audit["wizard_eruption_sync"]))
    for jk, jv in audit["joints"].items():
        print(f"  {jk}: min={jv['min_deg']}deg max={jv['max_deg']}deg max_vel={jv['max_deg_per_sec']}deg/s (@{jv['peak_vel_t']}s) snaps={jv['ik_snaps_detected']}")
    if not audit["all_gates_passed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
