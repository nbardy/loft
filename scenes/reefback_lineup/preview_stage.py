# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy", "pillow"]
# ///
"""CPU twin of scenes/reefback_lineup/{dance_rig,ocean_stage,test_stage}.loft.

Evaluates the same channel, sea, foam, sloop, dancer, sky and light equations as the .loft files (line-for-line ports,
named after their Loft functions) and sphere-traces a 4-panel verification sheet:
  1. the V formation on the struck button (t 31.6 s, GROUP.wide.V)
  2. the line at the slam: crash foam, ring waves and crown spray (t 6.45 s, GROUP.wide.line)
  3. the throw: five sloops over the group with their ballistic arcs overlaid (t 13.3 s, GROUP.wide.lineClose)
  4. the islander's sloop afloat on count 19 (t 9.5 s, close camera)

  uv run scenes/reefback_lineup/preview_stage.py OUT.webp [--width 800] [--metrics metrics.json]
The GPU path is test_stage.loft through stage_sun_sky; this twin exists because the GPU queue was held.
"""
from __future__ import annotations

import argparse
import json
import math
import time as wall

import numpy as np
from PIL import Image, ImageDraw

TAU = 6.2831853
BEAT, PERIOD = 0.5, 32.0

# ============================== dance_rig.loft ==============================
UP = np.array([0.2, 0.76, 0.12]); OUT = np.array([0.2, 0.28, 0.76]); LOW = np.array([0.45, 0.05, 0.6])
HIGH_OUT = np.array([0.1, 0.55, 0.85]); CROWN = np.array([0.15, 0.72, 0.3])


def clamp(x, a, b):
    return np.minimum(np.maximum(x, a), b)


def loop_t(t):
    return t - math.floor(t / PERIOD) * PERIOD


def sio2(x):
    c = min(max(x, 0.0), 1.0)
    return 0.5 * (2 * c) ** 2 if c < 0.5 else 1.0 - 0.5 * (2 - 2 * c) ** 2


def sio4(x):
    c = min(max(x, 0.0), 1.0)
    return 0.5 * (2 * c) ** 4 if c < 0.5 else 1.0 - 0.5 * (2 - 2 * c) ** 4


def anticipated(x):
    c = min(max(x, 0.0), 1.0)
    return c * c * (2.7 * c - 1.7)


def slow_in2(x):
    c = min(max(x, 0.0), 1.0)
    return c * c


def slow_out2(x):
    c = 1.0 - min(max(x, 0.0), 1.0)
    return 1.0 - c * c


def k4(u, at):
    s = at * BEAT - 0.15
    return sio4((u - s) / 0.15) + sio4((u - PERIOD - s) / 0.15)


def ko(u, at, over):
    lead = over * BEAT
    s = at * BEAT - lead
    return sio2((u - s) / lead) + sio2((u - PERIOD - s) / lead)


def ks(u, at):
    s = at * BEAT - 0.13
    return anticipated((u - s) / 0.13) + anticipated((u - PERIOD - s) / 0.13)


def kj(u, at, lead):
    return 1.0 if u >= at * BEAT - lead else 0.0


def is_m(m, k):
    return 1.0 if abs(m - k) < 0.5 else 0.0


def place_f(form, m):
    a = abs(m - 2.0)
    v = np.array([-8.0 * a, (15.0 if m < 2.0 else 12.0) * (2.0 - m)])
    ln = np.array([-2.0 * a * a, 13.0 * (2.0 - m)])
    dg = np.array([-6.0 * m, 18.0 - 9.0 * m])
    solo = 8.0 if abs(form - 4.0 - m) < 0.5 else 0.0
    p = dg + np.array([solo, 4.0 if abs(form - 3.0) < 0.5 else 0.0])
    if abs(form - 1.0) < 0.5:
        p = ln
    if form < 0.5:
        p = v
    return p


SLAM_WINDUP_START, SLAM_STRIKE_START, SLAM_LAND, SLAM_SETTLE = 4.5, 5.7, 6.0, 1.8


def slam_phase_u(u):
    a = min(max((u - 4.5) / 1.2, 0), 1); s = min(max((u - 5.7) / 0.3, 0), 1); st = min(max((u - 6.0) / 1.8, 0), 1)
    return (a + s + st) if 4.5 <= u < 7.8 else 0.0


def slam_lean_u(u):
    a = (u - 4.5) / 1.2; s = (u - 5.7) / 0.3; st = (u - 6.0) / 1.8
    return (0 + (-0.6 - 0) * sio4(a)) * (1 - slow_in2(s)) * (1 - sio2(st)) + slow_in2(s) * (1 - sio2(st))


def slam_thud_u(u):
    a = u - 6.0
    w = 12.566371
    return -0.45 * math.exp(-0.3 * w * a) * math.cos(w * 0.9539392 * a) if 0.0 <= a < 4.0 else 0.0


def seg(u, a, b):
    return sio2((u - a) / (b - a))


def grab_lift_u(u):
    y = 0.67 * seg(u, 9.78, 10.13)
    y -= 0.87 * anticipated((u - 10.13) / (10.78 - 10.13))
    carry = min(max((u - 11.0) / 0.7, 0), 1)
    y += 0.43 * sio2(carry) + 0.41 * math.sin(math.pi * carry)
    y += 0.87 * slow_in2((u - 11.7) / 0.3)
    y += 0.1 * slow_out2((u - 12.0) / 0.25)
    return y - 1.2 * seg(u, 12.25, 13.0)


def grab_body_u(u):
    b = np.array([-0.25, -0.2]) * seg(u, 9.78, 10.13)
    b = b + np.array([0.75, 0.05]) * seg(u, 10.13, 10.78)
    b = b + np.array([-0.7, -0.15]) * seg(u, 11.0, 11.6)
    b = b + np.array([0.5, 0.2]) * seg(u, 11.6, 11.7)
    b = b + np.array([-1.0, 0.3]) * seg(u, 11.7, 12.0)
    return b + np.array([0.7, -0.2]) * seg(u, 12.0, 13.0)


def solo_first(m):
    return 48.0 + 2.0 * m


def soloing_u(m, u):
    has = 1.0 - is_m(m, 2.0)
    fr = (solo_first(m) - 0.75) * BEAT; to = (solo_first(m) + 2.0) * BEAT
    return has * sio2((u - fr) / 0.25) * (1.0 - sio2((u - (to - 0.25)) / 0.25))


def bump(u, a):
    return sio2((u - (a - 0.25)) / 0.25) - sio2((u - a) / 0.25)


def solo_wave(m, u):
    return bump(u, solo_first(m) * BEAT) + bump(u, (solo_first(m) + 1.0) * BEAT)


def solo_swing(m, u):
    return bump(u, solo_first(m) * BEAT) - bump(u, (solo_first(m) + 1.0) * BEAT)


def score_level(m, u):
    odd = is_m(m, 1) + is_m(m, 3); l30 = 1 - 2 * odd; s2 = is_m(m, 2)
    x = 1.0 - k4(u, 1) - 0.6 * k4(u, 8) + 0.6 * k4(u, 13)
    x += k4(u, 16) - 1.5 * k4(u, 17) + 1.5 * k4(u, 18) - 1.5 * k4(u, 19)
    x += 1.5 * k4(u, 26) - 1.5 * k4(u, 27) + 1.5 * k4(u, 28) - 1.5 * k4(u, 29)
    x += (l30 + 0.5) * k4(u, 30) + (-1 - l30) * k4(u, 31) + k4(u, 32)
    x += k4(u, 38) - 1.5 * k4(u, 39) + 1.5 * k4(u, 40) - 1.5 * k4(u, 41) + 0.5 * k4(u, 42) - k4(u, 43)
    x += 2.0 * k4(u, 44 + 0.5 * m)
    x += -k4(u, 47) - 0.3 * k4(u, 48) + 0.9 * s2 * k4(u, 52) + (0.3 - 0.9 * s2) * k4(u, 58)
    return x + ks(u, 62)


def score_lean(m, u):
    s2 = is_m(m, 2); mir = (1.0 if m < 1.5 else -1.0) * (1 - s2)
    x = k4(u, 2) - 2 * k4(u, 3) + k4(u, 4)
    x += k4(u, 17) - k4(u, 18) - k4(u, 19) + k4(u, 26) + k4(u, 27) - k4(u, 28) - k4(u, 29) + k4(u, 30)
    x += k4(u, 39) - k4(u, 40) - k4(u, 41) + k4(u, 42)
    x += mir * (k4(u, 47) - k4(u, 48))
    return x + s2 * (-0.6 * k4(u, 52) + 0.6 * ko(u, 54, 1))


def score_face(m, u):
    return 0.4 * (ko(u, 40, 1) - ko(u, 42, 1)) + is_m(m, 2) * 0.4 * (ko(u, 52, 1) - ko(u, 54, 1))


def claw_weight(m, u):
    return 1 - k4(u, 1) + k4(u, 16) - k4(u, 31) + k4(u, 38) - k4(u, 43) + k4(u, 44 + 0.5 * m) - k4(u, 58) + ks(u, 62)


def claw_aim(m, u):
    s2 = is_m(m, 2); odd = is_m(m, 1) + is_m(m, 3)
    a62 = UP + (CROWN - UP) * s2; a30 = UP + (LOW - UP) * odd; a48 = LOW + (HIGH_OUT - LOW) * s2
    a = a62 + (UP - a62) * kj(u, 16, 0.15)
    a = a + (LOW - UP) * (k4(u, 17) - k4(u, 18) + k4(u, 19) - k4(u, 26) + k4(u, 27) - k4(u, 28) + k4(u, 29))
    a = a + (a30 - LOW) * k4(u, 30) + (UP - a30) * kj(u, 38, 0.15)
    a = a + (LOW - UP) * (k4(u, 39) - k4(u, 40) + k4(u, 41)) + (OUT - LOW) * k4(u, 42)
    a = a + (UP - OUT) * kj(u, 44 + 0.5 * m, 0.15) + (OUT - UP) * k4(u, 47) + (LOW - OUT) * k4(u, 48)
    a = a + (HIGH_OUT - LOW) * s2 * k4(u, 52)
    return a + (a62 - a48) * kj(u, 62, 0.13)


def small_weight(u):
    return 1 - k4(u, 1) + k4(u, 42) - k4(u, 43) + k4(u, 47) - k4(u, 48) + ks(u, 62)


def still_u(u):
    return 1.0 if (u >= 31.0 or u < 0.25) else 0.0


def groove_u(u):
    c = 0.5 * (math.cos(u / BEAT * TAU) + 1.0)
    return -0.35 * c * c * (1 - still_u(u))


CLICK_SNAP, CLICK_OPEN = 0.0666667, 0.125


def snap_open(u, c):
    s = c * BEAT
    return sio2((u - (s - CLICK_SNAP - CLICK_OPEN)) / CLICK_OPEN) - anticipated((u - (s - CLICK_SNAP)) / CLICK_SNAP)


def run_w(u, first, last):
    fr = first * BEAT - CLICK_SNAP - CLICK_OPEN; to = last * BEAT + 0.25
    return sio2((u - fr) / CLICK_OPEN) - sio2((u - (to - 0.15)) / 0.15)


def click_open(m, u):
    p13 = is_m(m, 1) + is_m(m, 3)
    o = sum(snap_open(u, c) for c in [1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 10, 10.5, 11, 11.5, 17, 17.5, 19, 19.5, 27, 27.5, 29, 29.5])
    o += p13 * (snap_open(u, 30) + snap_open(u, 30.5))
    o += sum(snap_open(u, c) for c in [39, 39.5, 41, 41.5, 42, 42.5])
    o += is_m(m, 0) * sum(snap_open(u, c) for c in [48.5, 49, 49.5]) + is_m(m, 1) * (snap_open(u, 50) + snap_open(u, 51))
    o += is_m(m, 2) * sum(snap_open(u, c) for c in [52, 52.5, 53]) + is_m(m, 3) * sum(snap_open(u, c) for c in [54, 54.5, 55.5])
    o += is_m(m, 4) * sum(snap_open(u, c) for c in [56, 56.5, 57, 57.5])
    return o + sum(snap_open(u, c) for c in [58.5, 59.5, 60, 60.5, 61, 61.5])


def click_weight(m, u):
    p13 = is_m(m, 1) + is_m(m, 3)
    w = sum(run_w(u, c, c) for c in [1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5])
    w += run_w(u, 10, 11.5) + run_w(u, 17, 17.5) + run_w(u, 19, 19.5) + run_w(u, 27, 27.5)
    w += run_w(u, 29, 29.5) * (1 - p13) + run_w(u, 29, 30.5) * p13
    w += run_w(u, 39, 39.5) + run_w(u, 41, 42.5)
    w += is_m(m, 0) * run_w(u, 48.5, 49.5) + is_m(m, 1) * (run_w(u, 50, 50) + run_w(u, 51, 51))
    w += is_m(m, 2) * run_w(u, 52, 53) + is_m(m, 3) * (run_w(u, 54, 54.5) + run_w(u, 55.5, 55.5))
    w += is_m(m, 4) * run_w(u, 56, 57.5)
    return w + run_w(u, 58.5, 58.5) + run_w(u, 59.5, 61.5)


def member_pos_xz(m, t):
    u = loop_t(t)
    v, ln, dg = place_f(0, m), place_f(1, m), place_f(2, m)
    p = v + (ln - v) * ko(u, 8, 4) + (dg - ln) * ko(u, 38, 4)
    p = p + np.array([0.0, 4.0]) * (ko(u, 42, 1) - ko(u, 43, 1))
    solo = (is_m(m, 0) * ko(u, 48, 1) + (is_m(m, 1) - is_m(m, 0)) * ko(u, 50, 1) + (is_m(m, 2) - is_m(m, 1)) * ko(u, 52, 1)
            + (is_m(m, 3) - is_m(m, 2)) * ko(u, 54, 1) + (is_m(m, 4) - is_m(m, 3)) * ko(u, 56, 1) - is_m(m, 4) * ko(u, 62, 4))
    p = p + np.array([8.0, 0.0]) * solo + (v - dg) * ko(u, 62, 4)
    sl = slam_lean_u(u)
    shift = (0.6 * sl if sl > 0 else 0.75 * sl) + grab_body_u(u)[0]
    return p + np.array([shift, 0.0])


def member_pose_y(m, t):
    u = loop_t(t)
    solo = soloing_u(m, u) * 0.55 * solo_wave(m, u)
    a = (u - 4.5) / 1.2; s = (u - 5.7) / 0.3; sc = min(max(s, 0), 1)
    slam = ((-0.35 * sio4(a)) * (1 - slow_in2(s)) + -0.25 * slow_in2(s)) * (1 - sio2((u - 6.0) / 1.8)) + 0.3 * math.sin(math.pi * sc) * (1.0 if s < 1.0 else 0.0)
    return groove_u(u) + score_level(m, u) + solo + slam + slam_thud_u(u) + grab_body_u(u)[1]


def side_u(m, u):
    return score_lean(m, u) + soloing_u(m, u) * 0.6 * solo_swing(m, u)


def member_lean_z(m, t):
    return 0.8 * side_u(m, loop_t(t))


def member_roll(m, t):
    u = loop_t(t)
    return 0.14 * side_u(m, u) + 0.14 * slam_lean_u(u)


def member_yaw(m, t):
    u = loop_t(t)
    return score_face(m, u) + soloing_u(m, u) * 0.06 * solo_swing(m, u)


def slam_env_u(u):
    return (1.0 - sio2((u - 6.45) / 1.35)) if 4.5 <= u < 7.8 else 0.0


def slam_claw_u(u):
    up = 1.59 * sio4((u - 4.5) / 1.2); k = slow_in2((u - 5.7) / 0.3)
    return np.array([up + (-0.35 - up) * k, -0.16 * k])


def member_claw_lift(m, t):
    u = loop_t(t); so = soloing_u(m, u)
    scored = claw_weight(m, u) * (1 - so) * claw_aim(m, u)[1] + so * (0.49 * solo_wave(m, u) + 0.163)
    e = slam_env_u(u)
    return scored + (slam_claw_u(u)[0] - scored) * e


def member_claw_out(m, t):
    u = loop_t(t); so = soloing_u(m, u)
    scored = claw_weight(m, u) * (1 - so) * claw_aim(m, u)[2] + so * (0.204 * solo_wave(m, u) + 0.184 * solo_swing(m, u))
    e = slam_env_u(u)
    return scored + (slam_claw_u(u)[1] - scored) * e


def member_small_lift(m, t):
    u = loop_t(t); so = soloing_u(m, u)
    return small_weight(u) * (1 - so) * OUT[1] + so * (0.35 * solo_wave(m, u - 0.25) + 0.1) + grab_lift_u(u)


def member_slam_phase(m, t):
    return slam_phase_u(loop_t(t))


def member_click_phase(m, t):
    u = loop_t(t)
    return min(max(click_weight(m, u), 0), 1) * (1 - 2 * min(max(click_open(m, u), 0), 1))


def slam_since(t):
    return loop_t(t) - 6.0


def lens(id_):
    """lens_eye / lens_aim: eye (3), target (3), fovY."""
    def raised(z, h, d, pitch):
        p = math.radians(pitch)
        return np.array([d, h, z]), np.array([d - 10 * math.cos(p), h - 10 * math.sin(p), z]), 0.8
    table = {1: raised(3, 20, 34, 15), 2: raised(0, 24, 40, 17), 3: raised(0, 24, 40, 17), 4: raised(0, 22, 44, 13),
             5: raised(9, 20, 30, 22), 6: raised(9, 20, 28, 22)}
    if id_ in table:
        return table[id_]
    k = 2 if id_ > 11.5 else id_ - 7
    at = place_f(1, 2) if id_ > 11.5 else place_f(4 + k, k)
    d = {0: (26, 3.2), 1: (31, 3.4), 2: (30, 3.4), 3: (30, 3.4), 4: (40, 5.8)}[int(k)]
    return np.array([at[0] + 1.2 * d[0], 3.0, at[1]]), np.array([at[0], d[1] + 1.5, at[1]]), 0.4


# ============================== ocean_stage.loft ==============================
def swell(x, z, t):
    a = 0.1 * np.sin(0.48332194 * (x * 0.9578263 + z * 0.2873479) - 0.39269908 * t)
    b = 0.035 * np.sin(1.0471976 * (-x * 0.2873479 + z * 0.9578263) - 0.78539816 * t + 1.3)
    c = 0.035 * np.sin(1.9634954 * (x * 0.8 + z * 0.6) - 4.5160394 * t + 0.4)
    d = 0.016 * np.sin(3.9269908 * (-x * 0.6 + z * 0.8) - 6.0868358 * t + 2.1)
    e = 0.006 * np.sin(7.8539816 * (x * 0.9507 - z * 0.3101) - 8.8357293 * t + 4.0)
    return a + b + c + d + e


def slam_centre(i):
    return place_f(1, i) + np.array([10.0, 1.5])


CENTRES = [slam_centre(i) for i in range(5)]


def ring_lift(x, z, c, tau):
    r = np.sqrt((x - c[0]) ** 2 + (z - c[1]) ** 2)
    xi = (3.4 + tau * 3.2863353 - r) / 6.0
    xc = clamp(xi, 0.0, 1.0)
    s = np.sin(xc * TAU)
    shape = 0.175 * (1 - np.cos(xc * 12.566371)) + 0.65 * s * np.abs(s)
    spread = (0.45 + 0.55 * np.exp(-0.16 * np.maximum(r - 3.4, 0))) * clamp((22 - r) / 5.5, 0, 1)
    return shape * spread * min(max(tau * 50, 0), 1)


def sea_height(x, z, t, st):
    h = swell(x, z, t)
    if 0 < st < 8.0:
        for c in CENTRES:
            h = h + ring_lift(x, z, c, st)
    return h


def capsule(px, py, pz, a, b, r):
    bax, bay, baz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
    pax, pay, paz = px - a[0], py - a[1], pz - a[2]
    h = clamp((pax * bax + pay * bay + paz * baz) / max(bax * bax + bay * bay + baz * baz, 1e-12), 0, 1)
    return np.sqrt((pax - bax * h) ** 2 + (pay - bay * h) ** 2 + (paz - baz * h) ** 2) - r


def crown_sdf(px, py, pz, st):
    d = np.full(px.shape, 1000.0)
    if 0 < st < 1.2:
        k = st / 1.2; rise = math.sin(math.pi * min(st / 0.9, 1.0)); rim = 3.4 * (0.55 + 0.6 * math.sqrt(k))
        for i, c in enumerate(CENTRES):
            base = np.array([c[0], -0.2, c[1]])
            d = np.minimum(d, capsule(px, py, pz, base, base + [0, 0.05 + 1.3 * rise, 0], 0.5 * (1 - 0.5 * k)))
            for j in range(11):
                a = j * 0.5711987 + 0.35 * i
                out = np.array([math.cos(a), 0, math.sin(a)])
                root = base + out * rim
                tip = root + out * (1.5 + 2.4 * k) + np.array([0, (1.5 + 0.35 * (j % 3)) * rise, 0])
                d = np.minimum(d, capsule(px, py, pz, root, tip, 0.2 * (1 - 0.6 * k) + 0.04))
    return d


# noise2: gradient noise (stdlib::noise::value), a faithful-in-character stand-in (hash differs from WGSL's).
def _hash2(ix, iy):
    h = (ix * 374761393 + iy * 668265263) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h ^ (h >> 16)) / 4294967295.0 * TAU


def noise2(x, y):
    cx, cy = np.floor(x), np.floor(y); qx, qy = x - cx, y - cy
    ix, iy = cx.astype(np.int64), cy.astype(np.int64)
    wx = qx * qx * qx * (qx * (qx * 6 - 15) + 10); wy = qy * qy * qy * (qy * (qy * 6 - 15) + 10)

    def corner(ox, oy):
        a = _hash2(ix + ox, iy + oy)
        return np.cos(a) * (qx - ox) + np.sin(a) * (qy - oy)
    a, b, c, d = corner(0, 0), corner(1, 0), corner(0, 1), corner(1, 1)
    return 1.41421356 * ((a + (b - a) * wx) * (1 - wy) + (c + (d - c) * wx) * wy)


def smoothstep(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def splash_shape(x, z, c, since, reach, seconds):
    k = min(max(since / seconds, 0), 1)
    d = np.sqrt((x - c[0]) ** 2 + (z - c[1]) ** 2)
    front = (0.2 + 0.8 * math.sqrt(k)) * reach
    ring = 1 - smoothstep(0, (0.45 + (0.12 - 0.45) * k) * reach, np.abs(d - front))
    boil = (1 - float(smoothstep(0.1, 0.35, k))) * (1 - smoothstep(front * 0.5, front, d))
    live = (1.0 if since >= 0 else 0.0) * (1 - float(smoothstep(0.7, 1.0, k)))
    return np.maximum(ring, boil) * live


def ridge(shape, x, z):
    cut = shape - 0.5 - np.abs(noise2(x * 1.3, z * 1.3)) * 0.6
    return smoothstep(-0.02, 0.06, cut)


BASE_FEET = [(6.8, 8.2), (4.0, 9.6), (0.8, 9.9), (-2.6, 9.0)]
HERMIT_FEET = [(7.2, 7.4), (4.6, 9.4), (1.8, 10.0), (-2.6, 9.0)]
STILT_FEET = [(5.83, 9.33), (0.38, 10.99), (-5.16, 9.71), (-9.33, 5.83)]


def foot_xz(m, j):
    f = BASE_FEET[j] if m not in (2, 4) else (HERMIT_FEET[j] if m == 2 else STILT_FEET[j])
    return np.array(f) * 0.93 + np.array([1.7, 0.0]) * 0.07


def collar_foam(x, z, t):
    beat = 0.5 + 0.5 * math.cos(loop_t(t) * 12.566371)
    foam = np.zeros_like(x)
    for i in range(5):
        at = member_pos_xz(i, t); yaw = member_yaw(i, t)
        rx, rz = x - at[0], z - at[1]
        lx = rx * math.cos(yaw) + rz * math.sin(yaw); lz = rz * math.cos(yaw) - rx * math.sin(yaw)
        near = (np.abs(lx) < 16) & (np.abs(lz) < 16)
        if not near.any():
            continue
        for k in range(8):
            fz = foot_xz(i, k % 4); s = 1.0 if k >= 4 else -1.0
            d = np.sqrt((lx - fz[0]) ** 2 + (lz - s * fz[1]) ** 2)
            wob = 0.18 * noise2(lx * 2.3 + k * 3.1, lz * 2.3 + t * 1.7)
            r = 0.55 + 0.35 * beat + wob
            f = (1 - smoothstep(0, 0.45 + 0.25 * beat, np.abs(d - r))) * (1 - smoothstep(r, r + 1.2, d) * 0.4)
            foam = np.maximum(foam, np.where(near, f, 0))
    return clamp(foam, 0, 1)


def boat_at(m, t):
    u = loop_t(t); st = slam_since(t)
    lane = place_f(1, m); home = lane + np.array([12.607, -4.576])
    fan = np.array([-20.0 if m == 3 else -16.0, 3.0 - 1.5 * m]); land = lane + fan
    up = 3.0 if m > 3.5 else 2.15
    taken = np.array([home[0], 0.25, home[1]])
    windback = taken + np.array([-1.4496, up, 0.3856])
    v0 = (np.array([land[0], 0.25, land[1]]) - windback + np.array([0, 0.5 * 20 * 9, 0])) / (3.0 + 0.15)
    release = windback + v0 * 0.15
    mid = np.array([lane[0] + 150, 0.25, lane[1]]); turn = 0.0
    if 8.0 <= u < 11.0:
        mid = np.array([home[0], float(sea_height(np.array(home[0]), np.array(home[1]), t, st)) + 0.25, home[1]])
    c = min(max((u - 11.0) / 0.7, 0), 1); cs = c * c * (3 - 2 * c)
    if 11.0 <= u < 11.7:
        mid = taken + (windback - taken) * cs + np.array([0, 2.0 * math.sin(math.pi * c), 0])
    if 11.7 <= u < 12.0:
        s = min(max(u - 11.7, 0), 0.3); mid = windback + v0 * (s * s / 0.6)
    if 12.0 <= u < 15.0:
        tau = u - 12.0; mid = release + v0 * tau - np.array([0, 10 * tau * tau, 0]); turn = TAU * tau / 3.0
    if 15.0 <= u < 16.5:
        a = u - 15.0; bob = -0.3 * math.exp(-0.45 * 5.654867 * a) * math.cos(5.654867 * a)
        mid = np.array([land[0], float(sea_height(np.array(land[0]), np.array(land[1]), t, st)) + 0.25 + bob, land[1]])
    return np.array([mid[0], mid[1] - 0.25, mid[2], turn])


def boat_foam(x, z, t, boats):
    u = loop_t(t); foam = np.zeros_like(x)
    for i, b in enumerate(boats):
        rx, rz = x - b[0], z - b[2]
        if b[1] < 1.0:
            lx = rx * 0.9664 - rz * 0.2571; lz = rx * 0.2571 + rz * 0.9664
            e = np.sqrt((lx / 2.05) ** 2 + (lz / 0.72) ** 2)
            bow = smoothstep(-1.2, 1.9, lx)
            streak = 0.6 + 0.4 * noise2(lx * 1.4 + t * 0.8, lz * 5.0)
            f = (1 - smoothstep(0, 0.35 + 0.25 * bow, np.abs(e - 1.05 - 0.15 * bow))) * (0.45 + 0.55 * bow) * streak
            foam = np.maximum(foam, np.where((np.abs(rx) < 8) & (np.abs(rz) < 8), f, 0))
        land = place_f(1, i) + np.array([-20.0 if i == 3 else -16.0, 3.0 - 1.5 * i])
        if 0 <= u - 15.0 < 1.5:
            foam = np.maximum(foam, ridge(splash_shape(x, z, land, u - 15.0, 3.6, 1.5), x, z))
    return foam


def foam_at(px, py, pz, t, st, boats):
    foam = np.zeros_like(px); front = np.zeros_like(px)
    if 0 < st < 8.0:
        for c in CENTRES:
            if st < 1.4:
                foam = np.maximum(foam, ridge(splash_shape(px, pz, c, st, 5.44, 1.4), px, pz))
            front = np.maximum(front, ring_lift(px, pz, c, st))
    foam = np.maximum(foam, smoothstep(0.35, 0.8, front) * (0.55 + 0.45 * noise2(px * 0.9 + st, pz * 0.9)))
    foam = np.maximum(foam, collar_foam(px, pz, t))
    foam = np.maximum(foam, boat_foam(px, pz, t, boats))
    crest = np.sin(0.48332194 * (px * 0.9578263 + pz * 0.2873479) - 0.39269908 * t)
    lines = smoothstep(0.93, 0.99, crest) * smoothstep(0.1, 0.6, noise2(px * 0.08, pz * 0.3) + 0.3)
    foam = np.maximum(foam, 0.45 * lines)
    return clamp(np.maximum(foam, smoothstep(0.15, 0.6, py - sea_height(px, pz, t, st))), 0, 1)


# ---- the sloop ----
def sheer_y(x):
    s = clamp(x / 1.9, -1.05, 1.05)
    return 0.326 + 0.136 * s * s + 0.038 * s * np.abs(s)


def ellipsoid(x, y, z, r):
    return (np.sqrt((x / r[0]) ** 2 + (y / r[1]) ** 2 + (z / r[2]) ** 2) - 1.0) * min(r)


def hull_d(x, y, z):
    plan = np.maximum(np.maximum(np.sqrt(x * x + (z + 2.725) ** 2) - 3.32, np.sqrt(x * x + (z - 2.725) ** 2) - 3.32), -1.72 - x)
    bowl = ellipsoid(x, y - 0.35, z, (2.0, 0.866, 0.66))
    solid = np.maximum(np.maximum(plan, bowl), y - sheer_y(x))
    well = np.maximum(plan + 0.06, sheer_y(x) - 0.09 - y)
    return np.maximum(solid, -well)


def round_cone(px, py, pz, a, b, ra, rb):
    # Exact enough for a short, slightly tapered mast: a capsule with interpolated radius.
    bax, bay, baz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
    h = clamp(((px - a[0]) * bax + (py - a[1]) * bay + (pz - a[2]) * baz) / (bax * bax + bay * bay + baz * baz), 0, 1)
    return np.sqrt((px - a[0] - bax * h) ** 2 + (py - a[1] - bay * h) ** 2 + (pz - a[2] - baz * h) ** 2) - (ra + (rb - ra) * h)


CA, SA = 0.9553365, 0.2955202


def spars_d(x, y, z):
    mast = round_cone(x, y, z, (0.38, 0.2, 0), (0.17, 5.46, 0), 0.065, 0.04)
    boom = capsule(x, y, z, (0.36, 0.78, 0), (0.36 - 2.35 * CA, 0.78, 2.35 * SA), 0.04)
    gaff = capsule(x, y, z, (0.24, 4.45, 0), (0.24 - 1.75 * CA, 5.45, 1.75 * SA), 0.032)
    sprit = capsule(x, y, z, (1.62, 0.46, 0), (3.55, 0.64, 0), 0.035)
    stays = np.minimum(capsule(x, y, z, (3.5, 0.64, 0), (0.19, 5.3, 0), 0.012), capsule(x, y, z, (-1.72, 0.45, 0), (0.18, 5.4, 0), 0.012))
    return np.minimum(np.minimum(np.minimum(mast, boom), np.minimum(gaff, sprit)), stays)


def sail_shell(u, w, uc, wc, radius, t):
    flutter = 0.02 * np.sin(3.0 * u - 9.0 * t)
    return np.maximum(np.abs(np.sqrt((u - uc) ** 2 + (w - wc) ** 2) - radius - flutter) - 0.022, np.abs(w) - 0.7)


def edge(qx, qy, a, b):
    ex, ey = b[0] - a[0], b[1] - a[1]; l = math.hypot(ex, ey); ex, ey = ex / l, ey / l
    return (qx - a[0]) * ey - (qy - a[1]) * ex


def poly(qx, qy, pts):
    d = None
    for i in range(len(pts)):
        e = edge(qx, qy, pts[i], pts[(i + 1) % len(pts)])
        d = e if d is None else np.maximum(d, e)
    return d


def sails_d(x, y, z, t):
    rx = x - 0.36
    a = -rx * CA + z * SA; w = rx * SA + z * CA
    main = np.maximum(poly(a, y, [(0.08, 0.82), (2.28, 0.8), (1.86, 5.3), (0.08, 4.5)]), sail_shell(a, w, 1.15, -2.2, 2.46, t))
    jib = np.maximum(poly(x, y, [(3.45, 0.7), (0.32, 4.7), (1.55, 0.95)]), sail_shell(x, z, 1.9, -4.68, 4.93, t))
    stay = np.maximum(poly(x, y, [(1.78, 0.58), (0.36, 3.5), (0.85, 0.82)]), sail_shell(x, z, 1.07, -1.605, 1.755, t))
    return np.minimum(main, np.minimum(jib, stay))


def heeled(x, y, z):
    c, s = 0.9800666, 0.1986693
    return x, y * c + z * s, z * c - y * s


def sailboat_sdf(x, y, z, t):
    x, y, z = heeled(x, y, z)
    return np.minimum(np.minimum(hull_d(x, y, z), spars_d(x, y, z)), sails_d(x, y, z, t))


def boat_local(px, py, pz, b):
    rx, ry, rz = px - b[0], py - b[1], pz - b[2]
    x = rx * 0.9664 - rz * 0.2571; z = rx * 0.2571 + rz * 0.9664
    cw, sw = math.cos(b[3]), math.sin(b[3])
    return x * cw + ry * sw, ry * cw - x * sw, z


# ============================== test_stage.loft: the stand-in dancer ==============================
def dancer_sdf(px, py, pz, ch):
    at, yaw, pose_y, lean_z, roll, cl, co, sl, click = ch
    rx, rz = px - at[0], pz - at[1]
    gx = rx * math.cos(yaw) + rz * math.sin(yaw); gy = py; gz = rz * math.cos(yaw) - rx * math.sin(yaw)
    dy, dz = gy - 1.35 - pose_y, gz - lean_z
    cr, sr = math.cos(roll), math.sin(roll)
    bx, by, bz = gx, dy * cr + dz * sr, dz * cr - dy * sr
    d = ellipsoid(bx - 1.7, by, bz, (3.3, 1.25, 4.1))
    for s in (-1.0, 1.0):
        base = (4.4, 0.7, s * 0.9); eye = (4.9, 2.9, s * 1.25)
        d = np.minimum(d, np.minimum(capsule(bx, by, bz, base, eye, 0.16), np.sqrt((bx - eye[0]) ** 2 + (by - eye[1]) ** 2 + (bz - eye[2]) ** 2) - 0.45))
    span = 4.9
    sh = np.array([3.9, -0.1, 2.255]); wr = sh + np.array([2.6, -0.4, 1.4]) + np.array([0, cl, co]) * span
    el = (sh + wr) * 0.5 + np.array([-0.4, 0.9, 1.1])
    d = np.minimum(d, np.minimum(capsule(bx, by, bz, sh, el, 0.55), capsule(bx, by, bz, el, wr, 0.5)))
    c = wr + [1.1, 0, 0]
    d = np.minimum(d, ellipsoid(bx - c[0], by - c[1], bz - c[2], (1.5, 0.95, 0.8)))
    gape = 0.8 * min(max(1.0 - click, 0.0), 2.0)
    d = np.minimum(d, capsule(bx, by, bz, wr + [2.3, 0.35, 0], wr + [4.0, 0.35 + gape, 0], 0.32))
    d = np.minimum(d, capsule(bx, by, bz, wr + [2.3, -0.35, 0], wr + [3.7, -0.4 - 0.3 * gape, 0], 0.28))
    shl = np.array([3.9, -0.1, -2.255]); wl = shl + np.array([2.4, -0.5, -1.0]) + np.array([0, sl, 0]) * span
    ell = (shl + wl) * 0.5 + np.array([-0.3, 0.7, -0.8])
    d = np.minimum(d, np.minimum(capsule(bx, by, bz, shl, ell, 0.4), capsule(bx, by, bz, ell, wl, 0.36)))
    c = wl + [0.8, 0, 0]
    d = np.minimum(d, ellipsoid(bx - c[0], by - c[1], bz - c[2], (1.05, 0.65, 0.55)))
    d = np.minimum(d, capsule(bx, by, bz, wl + [1.6, 0.2, 0], wl + [2.8, 0.25, 0], 0.22))
    for i in range(8):
        s = 1.0 if i >= 4 else -1.0; j = i % 4
        b = np.array([3.2 - 1.2 * j, -0.3, s * 3.3])
        root = np.array([b[0], b[1] * cr - b[2] * sr + 1.35 + pose_y, b[1] * sr + b[2] * cr + lean_z])
        f = BASE_FEET[j]; foot = np.array([f[0], -1.7, s * f[1]])
        knee = root + (foot - root) * 0.45 + np.array([0, 2.6, 0])
        d = np.minimum(d, np.minimum(capsule(gx, gy, gz, root, knee, 0.42), capsule(gx, gy, gz, knee, foot, 0.3)))
    return d, (bx, by, bz)


BODY = [(0.34, 0.14, 0.14), (0.14, 0.10, 0.12), (0.86, 0.56, 0.46), (0.66, 0.22, 0.13), (0.34, 0.31, 0.20)]
CLAW = [(0.78, 0.22, 0.12), (0.80, 0.16, 0.10), (0.80, 0.33, 0.27), (0.42, 0.12, 0.09), (0.86, 0.79, 0.58)]


# ============================== light (stage_light), sky (stage_sky), lobes ==============================
SKY_PATCH = np.array([
    [0.3996526, 0.9166667, 0.0], [-0.4877236, 0.75, 0.4467949], [0.0710099, 0.5833334, -0.8091229], [0.5531073, 0.4166667, 0.7214298],
    [-0.9534448, 0.25, -0.1686506], [0.8408204, 0.0833333, -0.5348613], [-0.2587003, -0.0833334, 0.9623563], [-0.4462720, -0.25, -0.8592679],
    [0.8538991, -0.4166666, 0.3118419], [-0.7507836, -0.5833334, 0.3099131], [0.2803475, -0.75, -0.5990870], [0.1196097, -0.9166666, 0.3813342]])
ZENITH, HORIZON = np.array([0.16, 0.18, 0.40]), np.array([0.95, 0.66, 0.34])
SUN = np.array([-0.95, 0.3, 0.05]); SUN = SUN / np.linalg.norm(SUN)
SUN_COL = np.array([2.9, 1.75, 0.95])
FILL = np.array([0.85, 0.42, 0.3]); FILL = FILL / np.linalg.norm(FILL); FILL_COL = np.array([0.16, 0.15, 0.28])


def sky_dome(d):
    up = max(d[1], 0.0)
    return HORIZON + (ZENITH - HORIZON) * math.sqrt(up)


def stage_sky(rd):
    h = np.maximum(rd[:, 1], 0)[:, None]
    c = np.array([0.97, 0.74, 0.36]) + (np.array([0.95, 0.52, 0.22]) - [0.97, 0.74, 0.36]) * smoothstep(0, 0.03, h)
    for col, a, b in [((0.82, 0.28, 0.20), 0.025, 0.07), ((0.42, 0.24, 0.42), 0.06, 0.12), ((0.13, 0.15, 0.33), 0.11, 0.2), ((0.06, 0.07, 0.19), 0.3, 0.9)]:
        c = c + (np.array(col) - c) * smoothstep(a, b, h)
    s = np.array([-1.0, 0.012, 0.0]); s /= np.linalg.norm(s)
    g = np.maximum(rd @ s, 0)[:, None]
    c = c + np.array([1.0, 0.5, 0.22]) * (0.9 * g ** 40 + 0.35 * g ** 6)
    disc = 1 - smoothstep(0.07, 0.075, np.linalg.norm(rd - s, axis=1))[:, None]
    c = c + (np.array([0.672, 0.033, 0.015]) * 1.4 - c) * disc
    az = np.arctan2(rd[:, 2], rd[:, 0]); az = np.where(az < 0, az + TAU, az)

    def band(at, thick, fr, to, lumps):
        s_ = clamp((az - fr) / (to - fr), 0, 1); inside = (az > fr) & (az < to)
        th = thick * np.sin(math.pi * s_) * (0.55 + 0.45 * np.abs(np.sin(lumps * math.pi * s_)))
        return np.where(inside, 1 - smoothstep(th * 0.6, th + 1e-9, np.abs(rd[:, 1] - at)), 0)
    cl = np.maximum(band(0.112, 0.013, 2.88, 3.1, 4), np.maximum(band(0.145, 0.011, 3.2, 3.38, 3), band(0.085, 0.009, 3.3, 3.45, 3)))[:, None]
    c = c + (np.array([0.93, 0.87, 0.74]) * (1 + 0.8 * g ** 8) * np.array([1.1, 0.9, 0.75]) - c) * cl
    below = np.array([0.93, 0.6, 0.3]) + (np.array([0.13, 0.2, 0.37]) * 0.4 - [0.93, 0.6, 0.3]) * smoothstep(0, -0.06, rd[:, 1:2])
    return 1.5 * np.where(rd[:, 1:2] >= 0, c, below)


def fresnel(f0, mu):
    return f0 + (1 - f0) * (1 - np.clip(mu, 0, 1)) ** 5


def ggx_d_vis(nh, nv, nl, rough):
    a = max(rough * rough, 0.002); a2 = a * a
    q = (1 - nh * nh) + nh * nh * a2
    gv = nl * np.sqrt(a2 + (1 - a2) * nv * nv); gl = nv * np.sqrt(a2 + (1 - a2) * nl * nl)
    return a2 / (6.283185307 * q * q * np.maximum(gv + gl, 1e-8))


def eval_stack(layers, n, v, l):
    """A Bsdf stack (bottom to top) at one light direction: each lobe returns (value, transmittance)."""
    nl = np.clip((n * l).sum(1), 0, 1)[:, None]; nv = np.clip((n * v).sum(1), 1e-4, 1)[:, None]
    h = v + l; h = h / np.maximum(np.linalg.norm(h, axis=1, keepdims=True), 1e-8)
    nh = np.clip((n * h).sum(1), 0, 1)[:, None]; vh = np.clip((v * h).sum(1), 0, 1)[:, None]
    total = 0
    for kind, p in layers:
        if kind == "lambert":
            val, tr = p["albedo"] * nl / math.pi, 1.0
        elif kind == "ggx":
            f0 = 0.04 + (p["albedo"] - 0.04) * p.get("metal", 0.0)
            spec = fresnel(f0, vh) * ggx_d_vis(nh, nv, nl, p["rough"]) * nl
            val = p["albedo"] * (1 - p.get("metal", 0.0)) * (1 - fresnel(f0, nv)) * nl / math.pi + spec
            tr = 1 - fresnel(0.04, nv).mean(1, keepdims=True) * 0.5
        elif kind == "coat":
            val = p["weight"] * fresnel(0.04, vh) * ggx_d_vis(nh, nv, nl, p["rough"]) * nl
            tr = 1 - p["weight"] * fresnel(0.04, nv)
        elif kind == "wet":
            f = 0.04 + 0.96 * (1 - vh) ** 5
            spec = f * (0.25 * 2 * ggx_d_vis(nh, nv, nl, p["rough"]) + p["coat"] * 2 * ggx_d_vis(nh, nv, nl, 0.12))
            val, tr = (p["albedo"] / math.pi * (1 - f) + spec) * nl, 1.0
        elif kind == "sheen":
            val, tr = p["color"] * (1 - nh ** 2) ** 2 * nl * 0.5, 1.0
        elif kind == "sss":
            w = min(p["radius"] * 4, 1.0)
            wrap = np.maximum((n * l).sum(1)[:, None] + w, 0) / (1 + w) ** 2
            val, tr = p["color"] * wrap * w / math.pi, 1.0
        total = total * tr + val
    return total


def light_stage(layers, n, v, shadow):
    """stage_light: the sun (shadowed), 12 sky patches, the eastern fill (ao 1: the harness has no GTAO)."""
    c = eval_stack(layers, n, v, np.broadcast_to(SUN, n.shape)) * SUN_COL * shadow[:, None]
    for d in SKY_PATCH:
        c = c + eval_stack(layers, n, n, np.broadcast_to(d, n.shape)) * sky_dome(d) * (0.85 * 1.0471976)  # view = n (no patch glints)
    return c + eval_stack(layers, n, v, np.broadcast_to(FILL, n.shape)) * FILL_COL


def aces(x):
    x = x * 0.6
    return np.clip((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0, 1)


# ============================== the tracer ==============================
class Frame:
    def __init__(self, t):
        self.t = t; self.st = slam_since(t)
        self.ch = [(member_pos_xz(m, t), member_yaw(m, t), member_pose_y(m, t), member_lean_z(m, t), member_roll(m, t),
                    member_claw_lift(m, t), member_claw_out(m, t), member_small_lift(m, t), member_click_phase(m, t)) for m in range(5)]
        self.boats = [boat_at(m, t) for m in range(5)]
        # Per-object bounding spheres for the twin's culling (the GPU uses the kinds' boxes).
        self.crab_c = [np.array([c[0][0] + 3.0, 4.0, c[0][1]]) for c in self.ch]
        self.boat_live = [b[0] < 100 for b in self.boats]

    def sea(self, x, y, z):
        return np.minimum(0.6 * (y - sea_height(x, z, self.t, self.st)), crown_sdf(x, y, z, self.st))

    def objects(self, x, y, z, want_id=False):
        d = np.full(x.shape, 1e9); oid = np.full(x.shape, -1)
        for m in range(5):
            c = self.crab_c[m]
            bs = np.sqrt((x - c[0]) ** 2 + (y - c[1]) ** 2 + (z - c[2]) ** 2) - 17.0
            near = bs < 0.5
            dm = bs.copy()
            if near.any():
                dm[near] = dancer_sdf(x[near], y[near], z[near], self.ch[m])[0]
            if want_id:
                oid = np.where(dm < d, m, oid)
            d = np.minimum(d, dm)
        for m in range(5):
            if not self.boat_live[m]:
                continue
            b = self.boats[m]
            bs = np.sqrt((x - b[0]) ** 2 + (y - b[1] - 2.5) ** 2 + (z - b[2]) ** 2) - 5.0
            near = bs < 0.5
            dm = bs.copy()
            if near.any():
                lx, ly, lz = boat_local(x[near], y[near], z[near], b)
                dm[near] = sailboat_sdf(lx, ly, lz, self.t)
            if want_id:
                oid = np.where(dm < d, 10 + m, oid)
            d = np.minimum(d, dm)
        return (d, oid) if want_id else d

    def scene(self, x, y, z):
        return np.minimum(self.sea(x, y, z), self.objects(x, y, z))


def trace(fr, ro, rd, tmax=700.0, steps=260):
    n = rd.shape[0]
    t = np.zeros(n); hit = np.zeros(n, bool); alive = np.ones(n, bool)
    # Start each ray at the top of the stage slab (nothing stands above y 34).
    top = np.where(rd[:, 1] < 0, np.maximum((ro[1] - 34.0) / -rd[:, 1], 0), 0)
    t[:] = top
    for _ in range(steps):
        idx = np.nonzero(alive)[0]
        if idx.size == 0:
            break
        p = ro + rd[idx] * t[idx, None]
        d = fr.scene(p[:, 0], p[:, 1], p[:, 2])
        eps = 0.002 * t[idx] + 0.004
        h = d < eps
        hit[idx[h]] = True
        t[idx] += np.maximum(d, 0.004 * t[idx] * 0 + 0.002) * 0.95
        gone = h | (t[idx] > tmax) | (p[:, 1] > 40)
        alive[idx[gone]] = False
    return t, hit


def normal(fn, p, e):
    k = np.array([[1, -1, -1], [-1, -1, 1], [-1, 1, -1], [1, 1, 1]], float)
    g = sum(k[i][None, :] * fn(*(p + k[i] * e[:, None]).T)[:, None] for i in range(4))
    return g / np.maximum(np.linalg.norm(g, axis=1, keepdims=True), 1e-9)


def shadow(fr, p, n):
    o = p + n * 0.05
    t = np.full(len(p), 0.1); res = np.ones(len(p)); alive = np.ones(len(p), bool)
    for _ in range(48):
        idx = np.nonzero(alive)[0]
        if idx.size == 0:
            break
        q = o[idx] + SUN * t[idx, None]
        d = fr.objects(q[:, 0], q[:, 1], q[:, 2])
        res[idx] = np.minimum(res[idx], np.clip(8 * d / t[idx], 0, 1))
        t[idx] += np.clip(d, 0.05, 4.0)
        alive[idx[(d < 0.01) | (t[idx] > 60)]] = False
    return res ** 1.5


def shade(fr, ro, rd, t, hit):
    out = stage_sky(rd)
    idx = np.nonzero(hit)[0]
    if idx.size == 0:
        return out
    p = ro + rd[idx] * t[idx, None]
    ds = fr.sea(p[:, 0], p[:, 1], p[:, 2]); do, oid = fr.objects(p[:, 0], p[:, 1], p[:, 2], want_id=True)
    is_sea = ds <= do
    e = 0.0015 * t[idx] + 0.003
    v = -rd[idx]
    col = np.zeros((idx.size, 3))
    sea_i = np.nonzero(is_sea)[0]
    if sea_i.size:
        ps = p[sea_i]
        n = normal(fr.sea, ps, np.maximum(e[sea_i], 0.03))
        crest = clamp(ps[:, 1] * 1.4 + 0.15, 0, 1)[:, None]
        body = np.array([0.13, 0.20, 0.37]) * 0.32 + (np.array([0.05, 0.22, 0.26]) - np.array([0.13, 0.20, 0.37]) * 0.32) * 0.55 * crest
        f = foam_at(ps[:, 0], ps[:, 1], ps[:, 2], fr.t, fr.st, fr.boats)[:, None]
        grain = 0.85 + 0.15 * noise2(ps[:, 0] * 6, ps[:, 2] * 6)[:, None]
        cream = np.array([0.93, 0.88, 0.75])
        sh = shadow(fr, ps, n)
        water = light_stage([("ggx", {"albedo": body, "rough": 0.07}), ("coat", {"weight": 1.0, "rough": 0.035})], n, v[sea_i], sh)
        foam = light_stage([("lambert", {"albedo": cream * 0.92 * grain}), ("sheen", {"color": cream * 0.4})], n, v[sea_i], sh)
        col[sea_i] = water + (foam - water) * f
    for m in range(5):
        ci = np.nonzero(~is_sea & (oid == m))[0]
        if ci.size == 0:
            continue
        pc = p[ci]
        fn = lambda x, y, z, m=m: dancer_sdf(x, y, z, fr.ch[m])[0]
        n = normal(fn, pc, e[ci])
        _, (bx, by, bz) = dancer_sdf(pc[:, 0], pc[:, 1], pc[:, 2], fr.ch[m])
        is_claw = ((bx > 5.2) & (np.abs(bz) > 2.0))[:, None]
        is_eye = ((by > 2.4) & (bx > 4.3))[:, None]
        alb = np.where(is_eye, np.array([0.93, 0.88, 0.75]), np.where(is_claw, np.array(CLAW[m]), np.array(BODY[m])))
        col[ci] = light_stage([("wet", {"albedo": alb, "rough": 0.35, "coat": 0.8})], n, v[ci], shadow(fr, pc, n))
    for m in range(5):
        bi = np.nonzero(~is_sea & (oid == 10 + m))[0]
        if bi.size == 0:
            continue
        b = fr.boats[m]; pb = p[bi]
        fn = lambda x, y, z, b=b: sailboat_sdf(*boat_local(x, y, z, b), fr.t)
        n = normal(fn, pb, np.minimum(e[bi], 0.01))
        x, y, z = heeled(*boat_local(pb[:, 0], pb[:, 1], pb[:, 2], b))
        dh, dsp, dc = hull_d(x, y, z), spars_d(x, y, z), sails_d(x, y, z, 0.0)
        grain = 0.88 + 0.12 * noise2(x * 9, y * 40)
        plank = smoothstep(0, 0.12, np.abs(((y + 0.6) / 0.085) % 1.0 - 0.5) * 2)
        sheer = sheer_y(x)
        wale = ((y > sheer - 0.1) & (y < sheer - 0.045))[:, None]; cap = (y > sheer - 0.03)[:, None]
        nloc_y = n[:, 1]
        deck = ((y > sheer - 0.11) & (nloc_y > 0.7))[:, None]
        wood = np.array([0.30, 0.20, 0.14]) * (grain * (0.75 + 0.25 * plank))[:, None]
        wood = np.where(deck, np.array([0.45, 0.28, 0.14]) * grain[:, None], wood)
        wood = np.where(wale, np.array([0.05, 0.05, 0.06]), wood)
        wood = np.where(cap & ~deck, np.array([0.92, 0.87, 0.74]), wood)
        seam = (1 - 0.18 * (1 - smoothstep(0, 0.05, np.abs((y / 0.45) % 1.0 - 0.5) * 2 - 0.88)))[:, None]
        sh = shadow(fr, pb, n); vv = v[bi]
        hull = light_stage([("ggx", {"albedo": wood, "rough": 0.42}), ("coat", {"weight": 0.55, "rough": 0.22})], n, vv, sh)
        spar = light_stage([("ggx", {"albedo": np.array([0.30, 0.20, 0.14]) * grain[:, None], "rough": 0.5}), ("coat", {"weight": 0.4, "rough": 0.25})], n, vv, sh)
        cream = np.array([0.93, 0.88, 0.75])
        cloth = light_stage([("lambert", {"albedo": cream * seam}), ("sheen", {"color": cream * 0.35}), ("sss", {"color": np.array([0.98, 0.78, 0.5]), "radius": 0.22})], n, vv, sh)
        c = np.where((dsp < dh)[:, None], spar, hull)
        col[bi] = np.where((dc < np.minimum(dh, dsp))[:, None], cloth, c)
    out[idx] = col
    return out


def camera_rays(eye, target, fov, w, h):
    f = target - eye; f = f / np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, f)
    ys, xs = np.mgrid[0:h, 0:w]
    th = math.tan(fov / 2)
    sx = (2 * (xs + 0.5) / w - 1) * th * w / h; sy = (1 - 2 * (ys + 0.5) / h) * th
    d = f[None, None] + sx[..., None] * r + sy[..., None] * u
    d = d.reshape(-1, 3)
    return d / np.linalg.norm(d, axis=1, keepdims=True)


def project(eye, target, fov, w, h, pts):
    f = target - eye; f = f / np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, f)
    th = math.tan(fov / 2); out = []
    for p in pts:
        q = p - eye; z = q @ f
        if z <= 0.1:
            out.append(None); continue
        out.append(((q @ r / z / (th * w / h) + 1) * 0.5 * w, (1 - q @ u / z / th) * 0.5 * h))
    return out


def render_panel(t, eye, target, fov, w, h, chunk=24000):
    fr = Frame(t)
    rd = camera_rays(eye, target, fov, w, h)
    img = np.zeros((rd.shape[0], 3))
    for s in range(0, rd.shape[0], chunk):
        dd = rd[s:s + chunk]
        tt, hit = trace(fr, eye, dd)
        img[s:s + chunk] = shade(fr, eye, dd, tt, hit)
    rgb = aces(img) ** (1 / 2.2)
    return Image.fromarray((rgb.reshape(h, w, 3) * 255 + 0.5).clip(0, 255).astype(np.uint8)), fr


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--width", type=int, default=800)
    ap.add_argument("--metrics", default=None)
    ap.add_argument("--panels", default="0,1,2,3")
    a = ap.parse_args()
    w = a.width; h = w * 9 // 16
    eyeV, tgV, fovV = lens(1); eyeL, tgL, fovL = lens(2)
    panels = [
        ("V formation - the struck button (count 63.2, GROUP.wide.V)", 31.6, eyeV, tgV, fovV),
        ("Line - Claw Crush lands (count 12.9): crash foam, ring waves, crown spray", 6.45, eyeL, tgL, fovL),
        # A level verification eye pulled back past lineClose so the 26 m apex stays in frame (lineClose crops it).
        ("The throw (count 26.6): five sloops over the group, ballistic arcs overlaid", 13.3, np.array([60.0, 14.0, 0.0]), np.array([-4.0, 12.0, 0.0]), 0.8),
        ("The islander's sloop afloat (count 19)", 9.5, np.array([21.5, 2.6, 0.8]), np.array([12.3, 1.7, -4.4]), 0.5),
    ]
    sel = [int(s) for s in a.panels.split(",")]
    sheet = Image.new("RGB", (2 * w, 2 * h)); metrics = {"panels": []}
    for k in sel:
        name, t, eye, tg, fov = panels[k]
        t0 = wall.time()
        im, fr = render_panel(t, eye, tg, fov, w, h)
        dr = ImageDraw.Draw(im)
        if k == 2:
            for m in range(5):
                pts = [boat_at(m, 12.0 + 3.0 * i / 40)[:3] + np.array([0, 0.25, 0]) for i in range(41)]
                pp = [q for q in project(eye, tg, fov, w, h, pts) if q is not None]
                for i in range(0, len(pp) - 1, 2):
                    dr.line([pp[i], pp[i + 1]], fill=(250, 236, 200), width=2)
        dr.rectangle([0, 0, w, 22], fill=(12, 12, 20)); dr.text((6, 5), name, fill=(240, 228, 200))
        sheet.paste(im, ((k % 2) * w, (k // 2) * h))
        metrics["panels"].append({"panel": k, "name": name, "t": t, "count": t / BEAT, "seconds": round(wall.time() - t0, 1),
                                  "boats": [[round(float(v), 3) for v in b] for b in fr.boats],
                                  "members": [{"pos_xz": [round(float(v), 3) for v in c[0]], "yaw": round(c[1], 4), "pose_y": round(c[2], 4), "lean_z": round(c[3], 4),
                                               "roll": round(c[4], 4), "claw_lift": round(c[5], 4), "claw_out": round(c[6], 4), "small_lift": round(c[7], 4),
                                               "click_phase": round(c[8], 4), "slam_phase": round(member_slam_phase(m, t), 4)} for m, c in enumerate(fr.ch)]})
        print(f"panel {k} t={t} done in {wall.time() - t0:.1f}s", flush=True)
    sheet.save(a.out, quality=95, method=6)
    if a.metrics:
        json.dump(metrics, open(a.metrics, "w"), indent=1)


if __name__ == "__main__":
    main()
