#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""CPU twin of scenes/stormwall_units/rig_units.wgsl: the eight unit archetypes.

A line-for-line numpy port of the rig (crowd_rig, crowd_paint) and of the
studio's light (studio_field.wgsl crowd_lit) and display curve (agx_display).
It rasterises every archetype orthographically, front and side, at 256, 40 and
16 px of CROWD_HEIGHT, writes one silhouette sheet and one pose sheet, and
asserts the contract:

  * value: mean albedo luminance of the citadel over the vanguard at 16 px >= 4
  * shape: every citadel kind is taller than wide by >= 2.2, every vanguard < 2.0
    (front view, the guard pose the far tier bakes as pose 3, at 256 px)
  * 24 primitives at tiers 0 and 1, 14 at tier 2, 6 at tier 3; each tier a prefix
  * every primitive inside crowd_draw's bounds in every pose crowd_fig can make
  * a carried torch's flame at CROWD_TORCH_AT
  * every archetype but the bannerman inside the impostor frame in poses 0..3

    uv run scenes/stormwall_units/silhouette_twin.py --out OUT_DIR

render_units.py imports this file for the studio layout and its predictions.
Shared assumption: the port is by hand, so it verifies the rig as written here.
The GPU sheet's bounding boxes, scored by render_units.py, check the transcription.
"""
from __future__ import annotations

import argparse
import itertools
import json
import math
import sys
from dataclasses import dataclass, replace
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

# ---- crowd_rows.wgsl / crowd_rig.wgsl constants -------------------------------------------
ADVANCE, ENGAGE, STRIKE, PARRY, STAGGER, SURGE, FALLEN, HOLD, SWING = range(9)
VANGUARD, CITADEL = 0, 1
TORCH, BANNER, SCRIPTED = 1, 2, 8
IMPACT = 0.42
CROWD_HEIGHT = 1.9
T1_PX, T2_PX, T4_PX = 180.0, 40.0, 6.0
IMPOSTOR_R = 1.5
IMPOSTOR_TILE = 32
PLATE, CLOTH, SKIN, BLADE, SHIELD, FLAME, WOOD, BANNER_M, TRIM, DARK, HIDE, BLOB = range(12)
MAT_NAMES = ["plate", "cloth", "skin", "blade", "shield", "flame", "wood", "banner", "trim", "dark", "hide", "blob"]
KIND_NAMES = {(CITADEL, 0): "citadel sword", (CITADEL, 1): "citadel spear", (CITADEL, 2): "citadel archer",
              (CITADEL, 3): "citadel banner", (VANGUARD, 0): "vanguard cleaver", (VANGUARD, 1): "vanguard pike",
              (VANGUARD, 2): "vanguard berserker", (VANGUARD, 3): "vanguard brute"}
ARCHETYPES = [(f, k) for f in (CITADEL, VANGUARD) for k in range(4)]


def V(x: float, y: float, z: float) -> np.ndarray:
    return np.array([x, y, z], dtype=np.float64)


TORCH_AT = V(-0.36, 2.0, 0.2)
ZERO = V(0, 0, 0)


def sat(x: float) -> float:
    return min(max(x, 0.0), 1.0)


def smoothstep(e0: float, e1: float, x: float) -> float:
    t = sat((x - e0) / (e1 - e0))
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    return a + (b - a) * t


def norm(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


# ---- crowd_rows.wgsl hashing (lowbias32) -----------------------------------------------------
def crowd_hash(v: int) -> int:
    x = v & 0xFFFFFFFF
    x ^= x >> 16
    x = (x * 0x7FEB352D) & 0xFFFFFFFF
    x ^= x >> 15
    x = (x * 0x846CA68B) & 0xFFFFFFFF
    x ^= x >> 16
    return x


def crowd_unit(h: int) -> float:
    return (h >> 8) * (1.0 / 16777216.0)


# ---- crowd_rig.wgsl: figure, pose helpers ------------------------------------------------------
@dataclass(frozen=True)
class Fig:
    faction: int
    kind: int
    flags: int
    state: int
    tier: int
    stride: float
    reach: float
    guard: float
    lean: float
    fall: float
    range: float
    seed: float
    min_r: float


@dataclass
class Prim:
    shape: int  # 0 capsule, 1 slab, 2 sphere
    a: np.ndarray
    b: np.ndarray
    r: float
    side: np.ndarray
    mat: int


def cap(a, b, r, mat):
    return Prim(0, a, b, r, ZERO, mat)


def slab(a, b, side, r, mat):
    return Prim(1, a, b, r, side, mat)


def ball(c, r, mat):
    return Prim(2, c, c.copy(), r, ZERO, mat)


def crowd_reach(state: int, f: float) -> float:
    if state == STRIKE:
        return mix(-0.5 * smoothstep(0.0, 0.3, f), 1.0, smoothstep(0.35, IMPACT, f))
    if state == SWING:
        return mix(-0.5, 1.0, f)
    if state == PARRY:
        return 0.85 * smoothstep(0.25, IMPACT, f)
    if state == ENGAGE:
        return mix(0.9, 0.15, smoothstep(0.6, 0.85, f))
    if state == SURGE:
        return -0.35
    if state in (STAGGER, FALLEN):
        return -0.3
    return 0.0


def crowd_guard(state: int, f: float) -> float:
    if state == PARRY:
        return smoothstep(0.2, 0.4, f)
    if state in (ENGAGE, SWING):
        return 0.5
    if state == HOLD:
        return 0.3
    if state == STRIKE:
        return 0.2
    return 0.0


def crowd_fig(faction, kind, flags, state, f, stun, speed, seed, t, tier, range_m=1.4, min_r=0.0) -> Fig:
    """Port of crowd_fig: the pose a row implies."""
    stride = math.sin(6.2831853 * seed + 9.0 * t) * sat(speed / 1.2 + 0.08)
    lean = 0.03 * math.sin(1.3 * t + 40.0 * seed)
    if state == SURGE:
        lean += 0.35
    if state == STAGGER:
        lean -= 0.6 * stun
    if state == STRIKE:
        lean += 0.25 * smoothstep(0.3, IMPACT, f)
    if state == ADVANCE:
        lean += 0.06
    fall = stun if state == FALLEN else (0.25 * stun if state == STAGGER else 0.0)
    return Fig(faction, kind, flags, state, tier, stride, crowd_reach(state, f), crowd_guard(state, f), lean,
               fall, range_m, seed, min_r)


def crowd_impostor_fig(faction: int, kind: int, pose: int, min_r: float) -> Fig:
    fig = Fig(faction, kind, 0, HOLD, 1, 0.0, 0.0, 0.3, 0.0, 0.0, 1.4, 0.37, min_r)
    if pose == 0:
        fig = replace(fig, stride=1.0, lean=0.06)
    if pose == 1:
        fig = replace(fig, stride=-1.0, lean=0.06)
    if pose == 2:
        fig = replace(fig, state=STRIKE, reach=1.0, guard=0.2, lean=0.25)
    if pose == 3:
        fig = replace(fig, state=ENGAGE, reach=0.15, guard=0.5)
    if pose == 4:
        fig = replace(fig, state=FALLEN, reach=-0.3, fall=1.0)
    return fig


def impostor_center(pose: int) -> np.ndarray:
    return V(0.0, 0.35, -0.95) if pose == 4 else V(0.0, 1.35, 0.15)


def crowd_bend(p, hip, lean):
    s, c = math.sin(lean), math.cos(lean)
    y = p[1] - hip
    return V(p[0], hip + y * c - p[2] * s, y * s + p[2] * c)


def unit_tilt(v, lean):
    """rig_units.wgsl unit_tilt: a direction turned with the upper body by crowd_bend."""
    s, c = math.sin(lean), math.cos(lean)
    return V(v[0], v[1] * c - v[2] * s, v[1] * s + v[2] * c)


def crowd_arm(shoulder, rest, back, fig: Fig):
    clash = V(0.04, 1.45, 0.5 * fig.range)
    wind = max(-fig.reach, 0.0)
    ext = sat(fig.reach)
    hand = mix(shoulder + rest, clash + V(0.16, -0.14, -0.42), ext) + back * wind
    d = norm(mix(norm(V(0.12, 0.92, 0.30)), norm(clash - hand), ext) + V(0.0, 0.25, -0.9) * wind)
    return hand, d


def crowd_topple(p, fall):
    s, c = math.sin(1.45 * fall), math.cos(1.45 * fall)
    return V(p[0], p[1] * c + p[2] * s + 0.14 * fall, p[2] * c - p[1] * s)


def crowd_topple_dir(p, fall):
    s, c = math.sin(1.45 * fall), math.cos(1.45 * fall)
    return V(p[0], p[1] * c + p[2] * s, p[2] * c - p[1] * s)


# ---- rig_units.wgsl ----------------------------------------------------------------------------
def rig_citadel(fig: Fig, t: float) -> list[Prim]:
    P: list[Prim | None] = [None] * 24
    hip, L = 0.95, fig.lean

    def B(x, y, z):
        return crowd_bend(V(x, y, z), hip, L)

    torch = (fig.flags & TORCH) != 0
    far = fig.tier == 3
    k = fig.kind
    # A falling man stops walking: his feet would otherwise swing through the ground.
    stride = fig.stride * (1.0 - fig.fall)
    P[0] = slab(B(0, 0.97, 0), B(0, 1.50, 0), V(0.20, 0, 0), 0.13, PLATE)
    P[1] = cap(B(0, 1.63, 0.01), B(0, 1.75, 0.01), 0.118, PLATE)
    foot_l = V(-0.12, 0.09, 0.28 * stride)
    foot_r = V(0.12, 0.09, -0.28 * stride)
    knee_l = V(-0.115, 0.50, 0.5 * foot_l[2] + 0.08)
    knee_r = V(0.115, 0.50, 0.5 * foot_r[2] + 0.08)
    P[2] = cap(V(-0.11, 0.93, 0), foot_l if far else knee_l, 0.088, PLATE)
    P[3] = cap(V(0.11, 0.93, 0), foot_r if far else knee_r, 0.088, PLATE)
    sh = B(0.27, 1.45, 0)
    shl = B(-0.27, 1.45, 0)
    if k == 0:
        # Sword and kite shield: a vertical blade beside a tall pale shield.
        hand, d = crowd_arm(sh, V(0.06, -0.27, 0.24), V(0.10, 0.28, -0.30), fig)
        edge = norm(np.cross(V(1, 0, 0), d) + V(0, 1e-4, 0))
        P[4] = slab(hand + d * 0.10, hand + d * 0.97, edge * 0.028, 0.007, BLADE)
        c = B(-0.27, 1.10 + 0.24 * fig.guard, 0.20 + 0.10 * fig.guard)
        P[5] = slab(c + V(0, 0.46, 0), c - V(0, 0.40, 0), V(0.20, 0, 0), 0.024, SHIELD)
        off = c - V(0, 0, 0.06)
        detail_a = cap(hand + d * 0.10 - edge * 0.12, hand + d * 0.10 + edge * 0.12, 0.016, BLADE)
        # The kite's point: a square turned 45 degrees under the shield.
        tip = c - V(0, 0.40, 0)
        detail_b = slab(tip - V(0.1, 0.1, 0), tip + V(0.1, 0.1, 0), V(-0.1, 0.1, 0), 0.024, SHIELD)
    elif k == 1:
        # Spear: a 1.95 m shaft, upright at rest and levelled at the foe as he
        # reaches. The hand draws back and slides up the shaft as it levels, so
        # the butt stays inside crowd_draw's far box and the head inside the
        # impostor frame.
        level = max(0.9 * sat(fig.reach), 0.25 * fig.guard)
        hand = B(0.27, 1.12, 0.12 - 0.08 * level)
        aim = norm(V(0.04, 1.45, 0.5 * fig.range + 0.5) - hand)
        d = norm(mix(V(0, 1, 0.04), aim, level))
        grip = 0.95 - 0.50 * level
        top = hand + d * (1.95 - grip)
        P[4] = cap(hand - d * grip, top, 0.019, WOOD)
        c = B(-0.29, 1.12 + 0.22 * fig.guard, 0.17 + 0.10 * fig.guard)
        P[5] = slab(c + V(0, 0.30, 0), c - V(0, 0.30, 0), V(0.15, 0, 0), 0.022, SHIELD)
        off = c - V(0, 0, 0.06)
        leaf = norm(np.cross(d, V(0, 0, 1)) + V(1e-3, 0, 0))
        detail_a = slab(top, top + d * 0.22, leaf * 0.035, 0.008, BLADE)
        detail_b = cap(top - leaf * 0.06, top + leaf * 0.06, 0.012, PLATE)
    elif k == 2:
        # Archer: a bow held at the left side, drawn to the cheek at full reach.
        pull = sat(fig.reach)
        bow = mix(B(-0.33, 1.22, 0.16), B(-0.10, 1.46, 0.62), pull)
        hand = mix(B(0.25, 1.10, 0.18), B(-0.02, 1.56, 0.06), pull)
        top, bottom = bow + V(0, 0.64, 0), bow - V(0, 0.62, 0)
        P[4] = cap(bottom, top, 0.02, WOOD)
        # Kettle hat: a flat square brim.
        P[5] = slab(B(-0.20, 1.765, 0.01), B(0.20, 1.765, 0.01), unit_tilt(V(0, 0, 0.20), L), 0.012, PLATE)
        off = bow
        nock = mix(bow - V(0, 0, 0.10), hand, pull)
        detail_a = cap(top, nock, 0.006, CLOTH)
        detail_b = cap(nock, bottom, 0.006, CLOTH)
    else:
        # Bannerman: a pole taller than any spear with a hanging standard.
        hand = V(0.27, 1.25, 0.05)
        sway = 0.10 * math.sin(2.1 * t + 30.0 * fig.seed)
        P[4] = cap(V(0.27, 0.05, 0.05), V(0.27, 3.50, 0.05), 0.024, WOOD)
        P[5] = slab(V(0.27, 3.40, 0.05), V(0.27, 2.12, 0.05 + sway), V(0.28, 0, 0), 0.012, BANNER_M)
        off = B(-0.26, 1.0, 0.10)
        detail_a = cap(V(-0.03, 3.42, 0.05), V(0.57, 3.42, 0.05), 0.018, WOOD)
        detail_b = ball(V(0.27, 3.555, 0.05), 0.045, TRIM)
    if far:
        return P[:6]
    if torch:
        off = TORCH_AT - V(0, 0.45, 0)
    P[6] = cap(knee_l, foot_l, 0.072, PLATE)
    P[7] = cap(knee_r, foot_r, 0.072, PLATE)
    P[8] = cap(sh, hand, 0.056, PLATE)
    P[9] = cap(shl, off, 0.056, PLATE)
    # Square pauldrons.
    depth = unit_tilt(V(0, 0, 0.13), L)
    P[10] = slab(B(0.15, 1.50, 0), B(0.37, 1.46, 0), depth, 0.06, PLATE)
    P[11] = slab(B(-0.15, 1.50, 0), B(-0.37, 1.46, 0), depth, 0.06, PLATE)
    P[12] = slab(V(0, 0.99, 0), V(0, 0.58, 0.03 * stride), V(0.19, 0, 0), 0.105, CLOTH)
    if torch:
        P[13] = ball(TORCH_AT, 0.10, FLAME)
    elif k == 2:
        P[13] = cap(B(0.10, 0.98, -0.17), B(-0.04, 1.66, -0.20), 0.05, HIDE)
    else:
        P[13] = slab(B(0, 1.86, -0.10), B(0, 1.90, 0.09), V(0.014, 0, 0), 0.035, TRIM)
    if fig.tier == 2:
        return P[:14]
    P[14] = detail_a
    P[15] = slab(B(-0.07, 1.70, 0.118), B(0.07, 1.70, 0.118), unit_tilt(V(0, 0.012, 0), L), 0.012, DARK)
    P[16] = slab(V(-0.205, 1.0, 0), V(0.205, 1.0, 0), V(0, 0.035, 0), 0.137, HIDE)
    P[17] = cap(B(0, 1.50, 0), B(0, 1.60, 0), 0.075, PLATE)
    P[18] = cap(foot_l, foot_l + V(0, -0.02, 0.15), 0.072, PLATE)
    P[19] = cap(foot_r, foot_r + V(0, -0.02, 0.15), 0.072, PLATE)
    P[20] = ball(hand, 0.06, PLATE)
    P[21] = slab(V(0, 0.97, 0.108), V(0, 0.60, 0.108 + 0.03 * stride), V(0.055, 0, 0), 0.006, TRIM)
    P[22] = detail_b
    P[23] = cap(TORCH_AT - V(0, 0.5, 0), TORCH_AT - V(0, 0.08, 0), 0.02, WOOD) if torch else ball(off, 0.058, PLATE)
    return P  # type: ignore[return-value]


def rig_vanguard(fig: Fig, t: float) -> list[Prim]:
    P: list[Prim | None] = [None] * 24
    hip, L = 0.80, 0.40 + fig.lean

    def B(x, y, z):
        return crowd_bend(V(x, y, z), hip, L)

    torch = (fig.flags & TORCH) != 0
    far = fig.tier == 3
    k = fig.kind
    brute = k == 3
    P[0] = cap(B(0, 0.90, -0.02), B(0, 1.28, 0), 0.31 if brute else 0.27, SKIN if k == 2 else HIDE)
    head = B(0, 1.50, 0.13)
    P[1] = ball(head, 0.14, SKIN)
    stride = fig.stride * (1.0 - fig.fall)
    foot_l = V(-0.25, 0.10, 0.04 + 0.30 * stride)
    foot_r = V(0.25, 0.10, 0.04 - 0.30 * stride)
    knee_l = V(-0.27, 0.44, 0.20 + 0.5 * foot_l[2])
    knee_r = V(0.27, 0.44, 0.20 + 0.5 * foot_r[2])
    P[2] = cap(V(-0.17, 0.80, 0), foot_l if far else knee_l, 0.105, HIDE)
    P[3] = cap(V(0.17, 0.80, 0), foot_r if far else knee_r, 0.105, HIDE)
    sh = B(0.33, 1.30, 0.02)
    shl = B(-0.33, 1.30, 0.02)
    pauldron = B(-0.37, 1.37, 0)
    ext = sat(fig.reach)
    hand, d = crowd_arm(sh, V(0.10 - 0.08 * (k == 0), -0.38, 0.22), V(0.12, 0.40, -0.35), fig)
    # Weapons are carried flared out: diagonal at rest, on the foe at full reach.
    # The berserker flings his arms wider than the rest.
    d = norm(d + V((0.18 + 0.14 * (k == 2)) * (1.0 - ext), 0, 0))
    flat = V(-d[1], d[0], 1e-4)
    spike = cap(pauldron + V(0.02, 0.12, -0.12), pauldron + V(-0.12, 0.40, -0.34), 0.028, PLATE)
    off = B(-0.44, 0.78, 0.30)
    if k == 0:
        # Cleaver: one broad blade held out over the right side.
        P[4] = slab(hand + d * 0.12, hand + d * 0.80, flat * 0.12, 0.012, BLADE)
        second = ball(sh + V(0.02, 0.05, 0), 0.12, PLATE)
        detail = spike
    elif k == 1:
        # Pike: two-handed, leaning forward and out; lowered at the foe as he reaches.
        # A 1.9 m shaft; the grip slides as it lowers, as the spear's does.
        level = 0.8 * ext
        hand = B(0.18, 1.00, 0.18 - 0.15 * level)
        aim = norm(V(0.04, 1.45, 0.5 * fig.range + 0.6) - hand)
        d = norm(mix(norm(V(0.26, 0.80, 0.54)), aim, level))
        grip = 0.80 - 0.45 * level
        tip = hand + d * (1.9 - grip)
        P[4] = cap(hand - d * grip, tip, 0.021, WOOD)
        off = hand + d * 0.42
        second = slab(tip, tip + d * 0.20, norm(np.cross(d, V(0, 0, 1)) + V(1e-3, 0, 0)) * 0.04, 0.01, BLADE)
        detail = spike
    elif k == 2:
        # Berserker: a blade in each hand, arms flung wide.
        P[4] = slab(hand + d * 0.10, hand + d * 0.62, flat * 0.06, 0.010, BLADE)
        off = B(-0.46, 1.22 + 0.20 * fig.guard, 0.18)
        d2 = norm(V(-0.45, 0.85, 0.12))
        second = slab(off + d2 * 0.10, off + d2 * 0.66, V(-d2[1], d2[0], 1e-4) * 0.065, 0.010, BLADE)
        detail = spike
    else:
        # Shield-brute: a broad diamond shield and a club.
        c = B(-0.22, 1.00 + 0.22 * fig.guard, 0.40)
        u = V(0.7071, 0.7071, 0)
        P[4] = slab(c - u * 0.40, c + u * 0.40, V(-0.7071, 0.7071, 0) * 0.40, 0.03, SHIELD)
        off = c - V(0, 0, 0.08)
        second = cap(hand + d * 0.04, hand + d * 0.62, 0.04, WOOD)
        detail = ball(hand + d * 0.70, 0.10, PLATE)
    # The oversized spiked pauldron, on the left shoulder only.
    P[5] = ball(pauldron, 0.21, PLATE)
    if far:
        return P[:6]
    if torch:
        off = TORCH_AT - V(0, 0.45, 0)
    P[6] = cap(knee_l, foot_l, 0.09, HIDE)
    P[7] = cap(knee_r, foot_r, 0.09, HIDE)
    P[8] = cap(sh, hand, 0.08, SKIN)
    P[9] = cap(shl, off, 0.08, SKIN)
    P[10] = cap(pauldron + V(-0.04, 0.15, 0), pauldron + V(-0.22, 0.52, -0.05), 0.034, PLATE)
    P[11] = cap(pauldron + V(-0.13, 0.06, 0.05), pauldron + V(-0.46, 0.24, 0.10), 0.03, PLATE)
    P[12] = slab(V(0, 0.80, 0.10), V(0, 0.40, 0.13), V(0.17, 0, 0), 0.035, HIDE)
    P[13] = ball(TORCH_AT, 0.10, FLAME) if torch else second
    if fig.tier == 2:
        return P[:14]
    P[14] = ball(head + V(0, -0.10, 0.07), 0.105, SKIN)
    if k == 2:
        # Bare head: a crest of dark hair and one spike.
        P[15] = slab(head + V(0, 0.09, -0.13), head + V(0, 0.15, 0.08), V(0.012, 0, 0), 0.04, DARK)
    else:
        P[15] = ball(head + V(0, 0.045, -0.025), 0.142, PLATE)
    P[16] = cap(head + V(0, 0.14, -0.03), head + V(-0.05, 0.34, -0.12), 0.026, PLATE)
    P[17] = ball(B(0, 0.98, 0.10), 0.29 if brute else 0.25, HIDE)
    P[18] = cap(foot_l, foot_l + V(0, -0.02, 0.18), 0.085, PLATE)
    P[19] = cap(foot_r, foot_r + V(0, -0.02, 0.18), 0.085, PLATE)
    P[20] = ball(hand, 0.085, SKIN)
    P[21] = slab(V(-0.26, 0.86, 0.02), V(0.26, 0.86, 0.02), V(0, 0.05, 0), 0.27 if brute else 0.23, WOOD)
    P[22] = detail
    P[23] = cap(TORCH_AT - V(0, 0.5, 0), TORCH_AT - V(0, 0.08, 0), 0.02, WOOD) if torch else ball(off, 0.085, SKIN)
    return P  # type: ignore[return-value]


def crowd_rig(fig: Fig, t: float = 0.0) -> list[Prim]:
    P = rig_citadel(fig, t) if fig.faction == CITADEL else rig_vanguard(fig, t)
    if fig.fall > 0.001:
        P = [Prim(p.shape, crowd_topple(p.a, fig.fall), crowd_topple(p.b, fig.fall), p.r,
                  crowd_topple_dir(p.side, fig.fall), p.mat) for p in P]
    return P


# Area-weighted mean albedo of each faction (MAT_BLOB), measured by this twin and
# copied into rig_units.wgsl. main() checks the two agree.
BLOB_ALBEDO = {CITADEL: (0.541, 0.545, 0.578), VANGUARD: (0.075, 0.060, 0.045)}
COBALT = np.array([0.04, 0.13, 0.60])
BONE = np.array([0.74, 0.70, 0.60])
RUST = np.array([0.50, 0.24, 0.07])


def crowd_paint(fig: Fig, mat: np.ndarray, q: np.ndarray):
    """Vectorised port of crowd_paint at tier 2 (no grain): albedo (N,3), rough, metal, emissive."""
    n = len(mat)
    citadel = fig.faction == CITADEL
    albedo = np.full((n, 3), 0.3)
    rough = np.full(n, 0.6)
    metal = np.zeros(n)
    emissive = np.zeros((n, 3))

    def put(m, a, r=None, me=None):
        sel = mat == m
        albedo[sel] = a
        if r is not None:
            rough[sel] = r
        if me is not None:
            metal[sel] = me

    if citadel:
        put(PLATE, (0.62, 0.64, 0.66), 0.32, 0.6)
        put(CLOTH, BONE, 0.85)
        put(SKIN, (0.55, 0.42, 0.36), 0.6)
        put(BLADE, (0.72, 0.74, 0.77), 0.22, 1.0)
        put(SHIELD, (0.72, 0.68, 0.58), 0.6)
        put(WOOD, (0.45, 0.38, 0.28), 0.8)
        put(TRIM, COBALT, 0.8)
        put(HIDE, (0.30, 0.22, 0.15), 0.8)
        # Cobalt stripes: down the shield's middle and the standard's.
        shield_x = -0.27 if fig.kind == 0 else -0.29
        stripe = (mat == SHIELD) & (np.abs(q[:, 0] - shield_x) < 0.045)
        albedo[stripe] = COBALT
        banner = mat == BANNER_M
        albedo[banner] = np.where((np.abs(q[banner, 0] - 0.27) < 0.10)[:, None], COBALT, BONE)
        rough[banner] = 0.8
    else:
        put(PLATE, (0.035, 0.035, 0.04), 0.5, 0.8)
        put(CLOTH, (0.05, 0.045, 0.04), 0.85)
        put(SKIN, (0.085, 0.095, 0.06), 0.6)
        put(BLADE, (0.10, 0.10, 0.11), 0.3, 1.0)
        put(SHIELD, (0.06, 0.045, 0.03), 0.7)
        put(WOOD, (0.07, 0.05, 0.035), 0.8)
        put(TRIM, (0.35, 0.16, 0.05), 0.8)
        put(BANNER_M, (0.35, 0.16, 0.05), 0.8)
        put(HIDE, (0.06, 0.045, 0.035), 0.8)
        # Rust-ochre warpaint in diagonal bands on the bare skin of the upper body.
        painted = mat == SKIN
        band = np.clip((np.sin(23.0 * q[:, 1] + 9.0 * q[:, 0] + 40.0 * fig.seed) - 0.80) / 0.10, 0, 1)
        band = band * band * (3 - 2 * band)
        hi = np.clip((q[:, 1] - 0.7) / 0.3, 0, 1)
        hi = hi * hi * (3 - 2 * hi)
        w = np.where(painted, band * hi, 0.0)[:, None]
        albedo = albedo + (RUST - albedo) * w
    put(DARK, (0.005, 0.005, 0.005), 0.9)
    flame = mat == FLAME
    emissive[flame] = (28.0, 10.0, 1.6)
    albedo[flame] = 0.0
    blob = mat == BLOB
    albedo[blob] = BLOB_ALBEDO[fig.faction]
    rough[blob] = 0.7
    # Wet mud on the boots.
    m = np.clip((q[:, 1] - 0.04) / 0.31, 0, 1)
    m = 0.6 * (1.0 - m * m * (3 - 2 * m))
    albedo = albedo + (np.array([0.10, 0.085, 0.07]) - albedo) * m[:, None]
    return albedo, rough, metal, emissive


# ---- studio_field.wgsl crowd_lit and stdlib/post/display agx_display ----------------------------
STUDIO_KEY = norm(V(-0.5, 0.8, -0.6))
STUDIO_FILL = norm(V(0.7, 0.25, -0.6))
STUDIO_EXPOSURE = 1.3


def crowd_lit(albedo, n, v, rough, metal, emissive, ao):
    """Port of studio_field.wgsl crowd_lit. A neutral dome, one key, one fill.
    The dome also feeds the specular, so a metal of albedo A reads about A:
    value does not depend on metalness, and the far tier (baked metal 0) agrees."""
    dome = (0.55 + 0.15 * n[:, 1:2]) * ao[:, None]
    key = np.clip(n @ STUDIO_KEY, 0, None)[:, None]
    fill = np.clip(n @ STUDIO_FILL, 0, None)[:, None]
    light = dome + 1.15 * key + 0.25 * fill
    h = (STUDIO_KEY[None, :] + v)
    h = h / np.linalg.norm(h, axis=1, keepdims=True)
    r = np.maximum(rough, 0.15)[:, None]
    gloss = np.clip(np.sum(n * h, axis=1, keepdims=True), 0, 1) ** (2.0 / (r * r)) * (1.0 - r) * key
    f0 = 0.04 + (albedo - 0.04) * metal[:, None]
    return STUDIO_EXPOSURE * (albedo * (1.0 - metal[:, None]) * light + f0 * (dome + 0.7 * key + 0.25 * fill + 3.0 * gloss)) + emissive


AGX_IN = np.array([[0.842479, 0.042328, 0.042375], [0.078433, 0.878468, 0.078434], [0.079223, 0.079166, 0.879142]])
AGX_OUT = np.array([[1.196880, -0.052897, -0.052971], [-0.098020, 1.151904, -0.098042], [-0.099030, -0.098961, 1.151073]])


def agx_display(c: np.ndarray) -> np.ndarray:
    """stdlib/post/display.loft agx_display. WGSL mat3x3 columns are the rows written above."""
    x = np.clip((np.log2(np.maximum(c @ AGX_IN, 1e-8)) + 12.47393) / 16.5, 0, 1)
    y = (((((15.5 * x - 40.14) * x + 31.96) * x - 6.868) * x + 0.4298) * x + 0.1191) * x - 0.00232
    return np.clip(np.maximum(y @ AGX_OUT, 0) ** 2.2, 0, 1)


def luma(c: np.ndarray) -> np.ndarray:
    return c @ np.array([0.2126, 0.7152, 0.0722])


def srgb_encode(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def srgb_decode(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


# ---- crowd_rig.wgsl intersectors, vectorised over rays ----------------------------------------
def ray_sphere(ro, rd, c, r):
    oc = ro - c
    b = oc @ rd
    h = b * b - np.sum(oc * oc, axis=1) + r * r
    return np.where(h < 0, -1.0, -b - np.sqrt(np.maximum(h, 0)))


def ray_capsule(ro, rd, pa, pb, r):
    ba = pb - pa
    oa = ro - pa
    baba = ba @ ba
    bard = ba @ rd
    baoa = oa @ ba
    rdoa = oa @ rd
    oaoa = np.sum(oa * oa, axis=1)
    a = baba - bard * bard
    b = baba * rdoa - baoa * bard
    c = baba * oaoa - baoa * baoa - r * r * baba
    h = b * b - a * c
    with np.errstate(divide="ignore", invalid="ignore"):
        t = (-b - np.sqrt(np.maximum(h, 0))) / a
    y = baoa + t * bard
    cyl = (h >= 0) & (a > 1e-7) & (y > 0) & (y < baba)
    ta = ray_sphere(ro, rd, pa, r)
    tb = ray_sphere(ro, rd, pb, r)
    ends = np.where((ta > 0) & ((tb <= 0) | (ta < tb)), ta, tb)
    return np.where(cyl, t, ends)


def crowd_box(p: Prim, min_r: float):
    ax = p.b - p.a
    length = max(np.linalg.norm(ax), 1e-5)
    u = ax / length
    side_len = max(np.linalg.norm(p.side), 1e-5)
    s = norm(p.side - u * (p.side @ u) + V(1e-6, 0, 0))
    return 0.5 * (p.a + p.b), u, s, np.cross(u, s), V(0.5 * length, max(side_len, min_r), max(p.r, min_r))


def ray_box(ro, rd, box):
    c, u, s, w, half = box
    oc = ro - c
    o = np.stack([oc @ u, oc @ s, oc @ w], axis=1)
    d = np.array([rd @ u, rd @ s, rd @ w])
    d = np.where(np.abs(d) < 1e-6, 1e-6, d)
    m = 1.0 / d
    k = np.abs(m) * half
    t1 = -m * o - k
    t2 = -m * o + k
    tn = t1.max(axis=1)
    tf = t2.min(axis=1)
    return np.where((tn > tf) | (tf < 0), -1.0, tn)


def crowd_hit(p: Prim, ro, rd, min_r):
    if p.shape == 1:
        return ray_box(ro, rd, crowd_box(p, min_r))
    if p.shape == 2:
        return ray_sphere(ro, rd, p.a, max(p.r, min_r))
    return ray_capsule(ro, rd, p.a, p.b, max(p.r, min_r))


def crowd_normal(p: Prim, q, min_r):
    if p.shape == 1:
        c, u, s, w, half = crowd_box(p, min_r)
        d = q - c
        l = np.stack([d @ u, d @ s, d @ w], axis=1) / half
        m = np.abs(l)
        axes = np.where((m[:, 0] > m[:, 1]) & (m[:, 0] > m[:, 2]), 0, np.where(m[:, 1] > m[:, 2], 1, 2))
        basis = np.stack([u, s, w])
        return basis[axes] * np.sign(l[np.arange(len(q)), axes])[:, None]
    ba = p.b - p.a
    h = np.clip(((q - p.a) @ ba) / max(ba @ ba, 1e-8), 0, 1)
    n = q - p.a - h[:, None] * ba
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)


# ---- orthographic raster -----------------------------------------------------------------------
def view_basis(fwd: np.ndarray):
    """crowd_look's convention: right = cross(up, fwd), up = cross(fwd, right)."""
    right = norm(np.cross(V(0, 1, 0), fwd))
    return right, np.cross(fwd, right)


@dataclass
class Raster:
    cover: np.ndarray  # (H, W) coverage in [0, 1]
    value: np.ndarray  # (H, W) mean albedo luminance over covered samples
    color: np.ndarray  # (H, W, 3) mean display colour (AgX) over covered samples, linear
    albedo: np.ndarray  # (H, W, 3) mean albedo over covered samples
    px_m: float
    origin: tuple[float, float]  # image-plane (u, v) of pixel (0, 0)'s top-left corner


def raster(prims: list[Prim], fig: Fig, fwd, centre, half_w, half_h, px_m, ss=4, min_r=0.0, lit_metal=True) -> Raster:
    fwd = norm(np.asarray(fwd, dtype=np.float64))
    right, up = view_basis(fwd)
    W = max(1, int(round(2 * half_w / px_m)))
    H = max(1, int(round(2 * half_h / px_m)))
    u = -half_w + (np.arange(W * ss) + 0.5) / ss * px_m
    v = half_h - (np.arange(H * ss) + 0.5) / ss * px_m
    uu, vv = np.meshgrid(u, v)
    ro = (centre[None, None, :] + uu[..., None] * right + vv[..., None] * up - fwd * 30.0)
    best = np.full(uu.shape, np.inf)
    which = np.full(uu.shape, -1)
    step = px_m / ss
    for i, p in enumerate(prims):
        # Only the rays inside the primitive's own screen rectangle can meet it.
        u0, u1 = extent_along(p, right, min_r)
        v0, v1 = extent_along(p, up, min_r)
        cu = centre @ right
        cv = centre @ up
        c0 = max(0, int((u0 - cu + half_w) / step) - 1)
        c1 = min(uu.shape[1], int((u1 - cu + half_w) / step) + 2)
        r0 = max(0, int((half_h - (v1 - cv)) / step) - 1)
        r1 = min(uu.shape[0], int((half_h - (v0 - cv)) / step) + 2)
        if c0 >= c1 or r0 >= r1:
            continue
        window = ro[r0:r1, c0:c1].reshape(-1, 3)
        t = crowd_hit(p, window, fwd, min_r).reshape(r1 - r0, c1 - c0)
        b = best[r0:r1, c0:c1]
        hit = (t > 0) & (t < b)
        b[hit] = t[hit]
        which[r0:r1, c0:c1][hit] = i
    ro = ro.reshape(-1, 3)
    best = best.reshape(-1)
    which = which.reshape(-1)
    covered = which >= 0
    lum = np.zeros(len(ro))
    col = np.zeros((len(ro), 3))
    alb = np.zeros((len(ro), 3))
    if covered.any():
        idx = np.nonzero(covered)[0]
        q = ro[idx] + fwd * best[idx, None]
        mats = np.array([prims[w].mat for w in which[idx]])
        albedo, rough, metal, emissive = crowd_paint(fig, mats, q)
        if not lit_metal:
            metal = np.zeros_like(metal)
        nrm = np.zeros((len(idx), 3))
        for i, p in enumerate(prims):
            sel = which[idx] == i
            if sel.any():
                nrm[sel] = crowd_normal(p, q[sel], min_r)
        ao = 0.45 + 0.55 * np.clip(q[:, 1] / 1.5, 0, 1)
        rgb = crowd_lit(albedo, nrm, np.repeat(-fwd[None, :], len(idx), 0), rough, metal, emissive, ao)
        lum[idx] = luma(albedo)
        alb[idx] = albedo
        col[idx] = agx_display(rgb)

    def pool(a):
        shape = (H, ss, W, ss) + a.shape[1:]
        return a.reshape(shape).sum(axis=(1, 3))

    cnt = pool(covered.astype(np.float64))
    with np.errstate(invalid="ignore", divide="ignore"):
        value = np.where(cnt > 0, pool(lum) / cnt, 0.0)
        color = np.where(cnt[..., None] > 0, pool(col) / cnt[..., None], 0.0)
        albedo = np.where(cnt[..., None] > 0, pool(alb) / cnt[..., None], 0.0)
    return Raster(cnt / (ss * ss), value, color, albedo, px_m, (-half_w, half_h))


FRONT = V(0, 0, -1)   # camera in front of the figure, looking at its face
SIDE = V(-1, 0, 0)    # camera on the figure's right (+X), looking across it


def bbox(cover: np.ndarray, thresh=0.5):
    ys, xs = np.nonzero(cover >= thresh)
    if len(xs) == 0:
        return None
    return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1


def mean_value(r: Raster) -> float:
    return float((r.value * r.cover).sum() / max(r.cover.sum(), 1e-9))


# ---- extents: draw bounds and the impostor frame -----------------------------------------------
def extent_along(p: Prim, axis: np.ndarray, min_r=0.0) -> tuple[float, float]:
    if p.shape == 1:
        c, u, s, w, half = crowd_box(p, min_r)
        reach = abs(u @ axis) * half[0] + abs(s @ axis) * half[1] + abs(w @ axis) * half[2]
        return c @ axis - reach, c @ axis + reach
    r = max(p.r, min_r)
    lo, hi = sorted((p.a @ axis, p.b @ axis))
    return lo - r, hi + r


def draw_bounds(fig: Fig):
    """crowd_draw.wgsl crowd_vs: the local box a rig must stay inside."""
    lo = V(-0.9, -0.15, -0.85)
    hi = V(0.9, 2.3, 1.5)
    if fig.kind == 1:
        hi = V(0.9, 3.0, 2.25)
    if fig.kind == 3 and fig.faction == CITADEL:
        hi[1] = 3.7
    if fig.tier == 3:
        lo = V(-0.8, -0.1, -0.5)
        hi[0] = 0.8
    if fig.fall > 0.001:
        lo[2] = -hi[1] - 0.3
    return lo, hi


def bounds_violations(fig: Fig, prims: list[Prim], tol=1e-6):
    lo, hi = draw_bounds(fig)
    out = []
    for i, p in enumerate(prims):
        for ax in range(3):
            e = np.eye(3)[ax]
            a, b = extent_along(p, e)
            if a < lo[ax] - tol or b > hi[ax] + tol:
                out.append((i, "xyz"[ax], round(a, 3), round(b, 3), round(lo[ax], 3), round(hi[ax], 3)))
    return out


def impostor_overflow(prims: list[Prim], pose: int, elevations=(0.0, 15.0), min_r=IMPOSTOR_R / IMPOSTOR_TILE) -> float:
    """Largest distance (m) any primitive reaches past the 3 m impostor square, over views."""
    centre = impostor_center(pose)
    worst = 0.0
    for el in elevations:
        for az in range(0, 360, 15):
            e, a = math.radians(el), math.radians(az)
            d = V(math.cos(e) * math.sin(a), math.sin(e), math.cos(e) * math.cos(a))
            helper = V(0, 0, 1) if abs(d[1]) > 0.99 else V(0, 1, 0)
            right = norm(np.cross(helper, d))
            up = np.cross(d, right)
            for p in prims:
                if p.mat == FLAME:
                    continue
                for axis in (right, up):
                    lo, hi = extent_along(p, axis, min_r)
                    c = centre @ axis
                    worst = max(worst, (c - IMPOSTOR_R) - lo, hi - (c + IMPOSTOR_R))
    return worst


# ---- every pose crowd_fig can produce ----------------------------------------------------------
def pose_sweep(faction: int, kind: int, tier: int):
    """Distinct figures over every state, phase, stun, stride and foe range a row can carry."""
    phases = [i / 8 for i in range(9)] + [IMPACT]
    seen = set()
    for state in (ADVANCE, ENGAGE, STRIKE, PARRY, STAGGER, SURGE, FALLEN, HOLD, SWING):
        stuns = (0.0, 0.5, 1.0) if state in (STAGGER, FALLEN) else (0.0,)
        for f, stun, speed, phase_seed, rng, torch in itertools.product(
                phases, stuns, (0.0, 1.5), (0.0, 0.25, 0.5, 0.75), (0.6, 1.8), (0, TORCH)):
            # seed sets the stride phase and the lean jitter: these four reach both signs of each.
            fig = crowd_fig(faction, kind, torch, state, f, stun, speed, phase_seed, 0.0, tier, rng)
            key = tuple(round(x, 4) if isinstance(x, float) else x for x in fig.__dict__.values())
            if key not in seen:
                seen.add(key)
                yield fig


# ---- the studio layout (studio_field.wgsl) -------------------------------------------------------
STUDIO_TAN_Y = 0.1
STUDIO_EYE = V(0.0, 8.0, 0.0)
STUDIO_PITCH = math.atan(STUDIO_TAN_Y)  # horizon on the frame's top edge
# Height in pixels of a 1080-line frame that each row is sized to: inside each tier's band.
STUDIO_ROW_PX = (215.0, 100.0, 34.0)
STUDIO_ROW_TIER = (1, 2, 3)
STUDIO_TURN = 0.55  # radians the figures turn from facing the camera: a three-quarter view
STUDIO_COLUMNS = 8


def studio_view():
    fwd = V(0.0, -math.sin(STUDIO_PITCH), math.cos(STUDIO_PITCH))
    right = norm(np.cross(V(0, 1, 0), fwd))
    return fwd, right, np.cross(fwd, right)


def studio_slot(id_: int, aspect: float = 16 / 9):
    """Port of studio_field.wgsl studio_slot: (faction, kind, flags, pos, yaw) of soldier id."""
    fwd, right, up = studio_view()
    row, col = id_ // STUDIO_COLUMNS, id_ % STUDIO_COLUMNS
    faction = CITADEL if col < 4 else VANGUARD
    kind = col % 4
    flags = SCRIPTED | (BANNER if (faction == CITADEL and kind == 3) else 0)
    # Forward depth of the point 1.2 m up that the cull measures, for the row's height.
    z = CROWD_HEIGHT * 540.0 / (STUDIO_TAN_Y * STUDIO_ROW_PX[row])
    gz = (z + (STUDIO_EYE[1] - 1.2) * math.sin(STUDIO_PITCH)) / math.cos(STUDIO_PITCH)
    sx = -1.0 + (col + 0.5) * 2.0 / STUDIO_COLUMNS
    z_mid = (STUDIO_EYE[1] - 1.0) * math.sin(STUDIO_PITCH) + gz * math.cos(STUDIO_PITCH)
    pos = V(sx * STUDIO_TAN_Y * aspect * z_mid, 0.0, gz)
    to_eye = STUDIO_EYE - pos
    yaw = math.atan2(to_eye[0], to_eye[2]) + STUDIO_TURN
    return faction, kind, flags, pos, yaw


STUDIO_FLOOR = 0.075


def floor_display_luma() -> float:
    """studio_world.wgsl's floor, unshadowed, seen from the studio camera, through AgX."""
    fwd, _, _ = studio_view()
    n = V(0, 1, 0)[None, :]
    rgb = crowd_lit(np.full((1, 3), STUDIO_FLOOR), n, -fwd[None, :], np.array([0.9]), np.zeros(1), np.zeros((1, 3)), np.ones(1))
    return round(float(luma(agx_display(rgb))[0]), 4)


def rot_y(p: np.ndarray, yaw: float) -> np.ndarray:
    s, c = math.sin(yaw), math.cos(yaw)
    return V(c * p[0] + s * p[2], p[1], c * p[2] - s * p[0])


def project(p: np.ndarray, aspect=16 / 9, height=1080):
    """Pixel of world point p on a frame `height` lines tall (crowd_clip, then viewport)."""
    fwd, right, up = studio_view()
    d = p - STUDIO_EYE
    z = d @ fwd
    ndc = np.array([(d @ right) / (STUDIO_TAN_Y * aspect * z), (d @ up) / (STUDIO_TAN_Y * z)])
    return np.array([(ndc[0] + 1) * 0.5 * height * aspect, (1 - ndc[1]) * 0.5 * height]), z


def studio_tier(pos, flags) -> int:
    """crowd_cull_bin's tier for a soldier at pos."""
    fwd, _, _ = studio_view()
    z = (pos + V(0, 1.2, 0) - STUDIO_EYE) @ fwd
    detail = CROWD_HEIGHT * 540.0 / (STUDIO_TAN_Y * z)
    if detail > T1_PX:
        return 1
    if detail > T2_PX or (flags & BANNER):
        return 2
    return 3


def studio_fig(id_: int, tier: int, min_r: float = 0.0) -> Fig:
    """The pose of a studio soldier: scripted CROWD_ENGAGE at phase 0.9 (the impostor's pose 3)."""
    faction, kind, flags, _, _ = studio_slot(id_)
    seed = crowd_unit(crowd_hash(id_))
    return crowd_fig(faction, kind, flags, ENGAGE, 0.9, 0.0, 0.0, seed, 0.0, tier, 1.4, min_r)


def predict_slot(id_: int, aspect=16 / 9, height=1080):
    """Predicted screen box and mean display luminance of studio soldier id on the GPU sheet."""
    return _predict(id_, aspect, height)[0]


def _predict(id_: int, aspect=16 / 9, height=1080):
    faction, kind, flags, pos, yaw = studio_slot(id_, aspect)
    tier = studio_tier(pos, flags)
    feet_px, z = project(pos, aspect, height)
    px_m = 2.0 * z * STUDIO_TAN_Y / height
    fig = studio_fig(id_, 1 if tier == 3 else tier, min_r=0.35 * px_m)
    prims = crowd_rig(fig)
    if tier == 3:
        prims = crowd_rig(replace(fig, tier=1, min_r=IMPOSTOR_R / IMPOSTOR_TILE))
    centre = pos + V(0, 1.0, 0)
    look = norm(centre - STUDIO_EYE)
    fwd_local = rot_y(look, -yaw)
    r = raster(prims, fig, fwd_local, V(0, 1.6, 0.3), 2.4, 2.4, px_m, ss=4,
               min_r=(IMPOSTOR_R / IMPOSTOR_TILE if tier == 3 else 0.35 * px_m), lit_metal=tier != 3)
    box = bbox(r.cover)
    # Image-plane offset of the feet from the raster's centre, so the box lands in frame pixels.
    right_l, up_l = view_basis(fwd_local)
    feet_uv = np.array([(ZERO - V(0, 1.6, 0.3)) @ right_l, (ZERO - V(0, 1.6, 0.3)) @ up_l])
    feet_raster = np.array([(feet_uv[0] + 2.4) / px_m, (2.4 - feet_uv[1]) / px_m])
    shift = feet_px - feet_raster
    screen_box = None if box is None else [box[0] + shift[0], box[1] + shift[1], box[2] + shift[0], box[3] + shift[1]]
    lum = float((luma(r.color) * r.cover).sum() / max(r.cover.sum(), 1e-9))
    return ({"id": id_, "archetype": KIND_NAMES[(faction, kind)], "row": id_ // STUDIO_COLUMNS, "tier": tier,
             "depth_m": round(z, 2), "height_px": round(CROWD_HEIGHT * 540.0 / (STUDIO_TAN_Y * z), 1),
             "box_px": [round(float(v), 1) for v in screen_box] if screen_box else None,
             "display_luma": round(lum, 4), "cover_px": round(float(r.cover.sum()), 1)}, r, shift)


def predicted_frame(path: Path, size=(1920, 1080)):
    """The studio frame as the twin expects the GPU to draw it: each figure's raster
    composited at its predicted place over the unshadowed floor."""
    floor = srgb_encode(np.array([floor_display_luma()]))[0]
    img = np.full((size[1], size[0], 3), floor)
    for i in range(3 * STUDIO_COLUMNS):
        _, r, shift = _predict(i, size[0] / size[1], size[1])
        h, w = r.cover.shape
        x0, y0 = int(round(shift[0])), int(round(shift[1]))
        xs = slice(max(0, x0), min(size[0], x0 + w))
        ys = slice(max(0, y0), min(size[1], y0 + h))
        sub = (slice(ys.start - y0, ys.stop - y0), slice(xs.start - x0, xs.stop - x0))
        cov = r.cover[sub][..., None]
        img[ys, xs] = img[ys, xs] * (1 - cov) + srgb_encode(r.color[sub]) * cov
    Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8)).save(path, "WEBP", quality=95, method=6)


# ---- sheets -----------------------------------------------------------------------------------
BG = (118, 118, 118)


def panel_image(r: Raster, mode: str, scale: int) -> Image.Image:
    """mode 'value': lit display colour over grey; 'silhouette': black over light grey."""
    cov = r.cover[..., None]
    if mode == "silhouette":
        img = (1 - cov) * 205.0 + cov * 8.0
        img = np.repeat(img, 3, axis=2)
    else:
        bg = np.array(BG, dtype=np.float64) / 255.0
        rgb = srgb_encode(r.color) * cov + bg * (1 - cov)
        img = rgb * 255.0
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    if scale != 1:
        im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
    return im


def silhouette_sheet(rasters, path: Path):
    """rasters[(arch_index, view, px)] -> Raster. One sheet: 256 px lit, 40 px x4, 16 px x8, native strip."""
    cell_w, pad = 300, 12
    sections = []
    for px, scale, modes in ((256, 1, ("value",)), (40, 4, ("silhouette", "value")), (16, 8, ("silhouette", "value"))):
        for view in ("front", "side"):
            for mode in modes:
                ims = [panel_image(rasters[(i, view, px)], mode, scale) for i in range(8)]
                sections.append((f"{px} px  {view}  {mode}" + (f"  (x{scale} nearest)" if scale > 1 else ""), ims))
    native = [panel_image(rasters[(i, "front", 16)], "value", 1) for i in range(8)]
    rows_h = [max(im.height for im in ims) for _, ims in sections]
    width = pad + 8 * (cell_w + pad)
    height = pad + sum(h + 30 for h in rows_h) + 120
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    y = pad
    for i, name in enumerate(KIND_NAMES[a] for a in ARCHETYPES):
        draw.text((pad + i * (cell_w + pad) + 4, y), name, fill=(250, 250, 250))
    y += 16
    for (label, ims), h in zip(sections, rows_h):
        draw.text((pad, y), label, fill=(20, 20, 20))
        y += 14
        for i, im in enumerate(ims):
            x = pad + i * (cell_w + pad) + (cell_w - im.width) // 2
            sheet.paste(im.crop((max(0, (im.width - cell_w) // 2), 0, max(0, (im.width - cell_w) // 2) + min(cell_w, im.width), im.height)),
                        (max(x, pad + i * (cell_w + pad)), y + h - im.height))
        y += h + 16
    draw.text((pad, y), "16 px  front  value  at native size, as a far rank shows them", fill=(20, 20, 20))
    x = pad
    for im in native:
        sheet.paste(im, (x, y + 18))
        x += im.width + 6
    sheet.save(path, "WEBP", quality=95, method=6)


def pose_sheet(rows, path: Path, scale=2):
    """rows: list of (label, [(caption, Raster, bounds_rect_px)])"""
    cells = [c for _, cs in rows for c in cs]
    cw = max(r.cover.shape[1] for _, r, _ in cells) * scale
    ch = max(r.cover.shape[0] for _, r, _ in cells) * scale
    pad, label_w = 8, 150
    ncol = max(len(cs) for _, cs in rows)
    sheet = Image.new("RGB", (label_w + ncol * (cw + pad) + pad, len(rows) * (ch + pad + 14) + pad + 14), BG)
    draw = ImageDraw.Draw(sheet)
    for j, (caption, _, _) in enumerate(rows[0][1]):
        draw.text((label_w + j * (cw + pad) + 4, 4), caption, fill=(250, 250, 250))
    for i, (label, cs) in enumerate(rows):
        y = 18 + i * (ch + pad + 14)
        draw.text((6, y + ch // 2), label, fill=(250, 250, 250))
        for j, (_, r, rect) in enumerate(cs):
            x = label_w + j * (cw + pad)
            sheet.paste(panel_image(r, "value", scale), (x, y))
            if rect is not None:
                draw.rectangle([x + rect[0] * scale, y + rect[1] * scale, x + rect[2] * scale, y + rect[3] * scale],
                               outline=(240, 200, 60))
    sheet.save(path, "WEBP", quality=95, method=6)


# ---- main ---------------------------------------------------------------------------------------
def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    failures: list[str] = []
    report: dict = {"archetypes": {}, "pose": "pose 3 (CROWD_ENGAGE, reach 0.15, guard 0.5): what the studio sheet shows and the far tier bakes"}

    # 1. Primitive counts per tier, and each tier a prefix of the next.
    for f, k in ARCHETYPES:
        for fig in itertools.islice(pose_sweep(f, k, 1), 0, None, 37):
            full = crowd_rig(fig)
            mid = crowd_rig(replace(fig, tier=2))
            far = crowd_rig(replace(fig, tier=3))
            hero = crowd_rig(replace(fig, tier=0))
            if (len(hero), len(full), len(mid), len(far)) != (24, 24, 14, 6):
                failures.append(f"{KIND_NAMES[(f, k)]}: counts {len(hero)}/{len(full)}/{len(mid)}/{len(far)}")
                break
            same = lambda p, q: p.shape == q.shape and p.mat == q.mat and np.allclose(p.a, q.a) and np.allclose(p.b, q.b) and np.allclose(p.side, q.side) and p.r == q.r
            if not all(same(p, q) for p, q in zip(full[:14], mid)) or not all(same(full[i], far[i]) for i in (0, 1, 4, 5)):
                failures.append(f"{KIND_NAMES[(f, k)]}: a lower tier is not a prefix of tier 1")
                break

    # 2. Draw bounds in every pose, every tier, with and without a torch.
    poses_checked = 0
    for f, k in ARCHETYPES:
        worst = []
        # Tier 2 is a prefix of tier 1 (checked above), so tiers 1 and 3 cover it.
        for tier in (1, 3):
            for fig in pose_sweep(f, k, tier):
                poses_checked += 1
                v = bounds_violations(fig, crowd_rig(fig))
                if v:
                    worst.append((fig.state, round(fig.reach, 2), round(fig.fall, 2), tier, v[0]))
        if worst:
            failures.append(f"{KIND_NAMES[(f, k)]}: {len(worst)} poses leave the draw bounds, e.g. {worst[:3]}")
    report["bounds_poses_checked"] = poses_checked

    # 3. The torch flame sits at CROWD_TORCH_AT.
    for f, k in ARCHETYPES:
        for tier in (0, 1, 2):
            for pose in range(4):
                fig = replace(crowd_impostor_fig(f, k, pose, 0.0), flags=TORCH, tier=tier)
                flames = [p for p in crowd_rig(fig) if p.mat == FLAME]
                if len(flames) != 1 or not np.allclose(flames[0].a, TORCH_AT):
                    failures.append(f"{KIND_NAMES[(f, k)]} tier {tier} pose {pose}: flame {[p.a for p in flames]}")

    # 4. Impostor frame, poses 0..3, views 0 and 15 degrees up. The bannerman stays mid tier.
    for f, k in ARCHETYPES:
        over = {pose: impostor_overflow(crowd_rig(crowd_impostor_fig(f, k, pose, IMPOSTOR_R / IMPOSTOR_TILE)), pose) for pose in range(5)}
        over30 = {pose: impostor_overflow(crowd_rig(crowd_impostor_fig(f, k, pose, IMPOSTOR_R / IMPOSTOR_TILE)), pose, (30.0,)) for pose in range(5)}
        report["archetypes"].setdefault(KIND_NAMES[(f, k)], {})["impostor_overflow_m"] = {
            "0-15deg": {p: round(max(v, 0.0), 3) for p, v in over.items()},
            "30deg": {p: round(max(v, 0.0), 3) for p, v in over30.items()}}
        if not (f == CITADEL and k == 3) and max(over[p] for p in range(4)) > 0.005:
            failures.append(f"{KIND_NAMES[(f, k)]}: leaves the impostor frame by {max(over[p] for p in range(4)):.3f} m")

    # 5. Rasters: front and side at 256, 40 and 16 px of CROWD_HEIGHT.
    rasters = {}
    sizes = {256: (1, 0.35, 3), 40: (2, 0.35, 4), 16: (3, 0.6, 4)}
    for i, (f, k) in enumerate(ARCHETYPES):
        entry = report["archetypes"][KIND_NAMES[(f, k)]]
        for px, (tier, min_px, ss) in sizes.items():
            px_m = CROWD_HEIGHT / px
            fig = replace(crowd_impostor_fig(f, k, 3, 0.0), tier=tier)
            prims = crowd_rig(fig)
            for view, fwd, half_w in (("front", FRONT, 1.0), ("side", SIDE, 1.6)):
                centre = V(0, 1.8, 0) if view == "front" else V(0, 1.8, 0.55)
                rasters[(i, view, px)] = raster(prims, fig, fwd, centre, half_w, 2.0, px_m, ss=ss, min_r=min_px * px_m)
            # The impostor path bakes all 24 primitives; crowd_draw's far tier draws 6.
            if px == 16:
                fig24 = replace(fig, tier=1)
                r24 = raster(crowd_rig(fig24), fig24, FRONT, V(0, 1.8, 0), 1.0, 2.0, px_m, ss=ss, min_r=0.4 * px_m)
                entry["value_16px_impostor"] = round(mean_value(r24), 4)
        r256 = rasters[(i, "front", 256)]
        x0, y0, x1, y1 = bbox(r256.cover)
        entry["aspect_front_256"] = round((y1 - y0) / (x1 - x0), 3)
        xs0, ys0, xs1, ys1 = bbox(rasters[(i, "side", 256)].cover)
        entry["aspect_side_256"] = round((ys1 - ys0) / (xs1 - xs0), 3)
        entry["height_m"] = round((y1 - y0) * CROWD_HEIGHT / 256, 3)
        entry["width_front_m"] = round((x1 - x0) * CROWD_HEIGHT / 256, 3)
        for px in sizes:
            entry[f"value_{px}px_front"] = round(mean_value(rasters[(i, "front", px)]), 4)
            entry[f"value_{px}px_side"] = round(mean_value(rasters[(i, "side", px)]), 4)
        entry["area_front_m2"] = round(float(r256.cover.sum()) * (CROWD_HEIGHT / 256) ** 2, 3)
        # The three representations agree: silhouette overlap of the 14- and 6-primitive
        # figures with the 24-primitive one, at the size each is drawn.
        for px, tier in ((40, 2), (16, 3)):
            px_m = CROWD_HEIGHT / px
            f24 = replace(crowd_impostor_fig(f, k, 3, 0.0), tier=1)
            a = raster(crowd_rig(f24), f24, FRONT, V(0, 1.8, 0), 1.0, 2.0, px_m, ss=4, min_r=0.35 * px_m).cover >= 0.5
            b = rasters[(i, "front", px)].cover >= 0.5
            entry[f"iou_tier{tier}_vs_24_at_{px}px"] = round(float((a & b).sum() / max((a | b).sum(), 1)), 3)

    def faction_mean(f, key):
        names = [KIND_NAMES[(f, k)] for k in range(4)]
        areas = [report["archetypes"][n]["area_front_m2"] for n in names]
        return sum(report["archetypes"][n][key] * a for n, a in zip(names, areas)) / sum(areas)

    value = {}
    for key in ("value_16px_front", "value_16px_side", "value_16px_impostor", "value_40px_front", "value_256px_front"):
        c, v = faction_mean(CITADEL, key), faction_mean(VANGUARD, key)
        value[key] = {"citadel": round(c, 4), "vanguard": round(v, 4), "ratio": round(c / v, 3)}
    worst_pair = min(report["archetypes"][KIND_NAMES[(CITADEL, k)]]["value_16px_front"] for k in range(4)) / \
        max(report["archetypes"][KIND_NAMES[(VANGUARD, k)]]["value_16px_front"] for k in range(4))
    value["worst_pair_16px_front"] = round(worst_pair, 3)
    report["value"] = value
    for key in ("value_16px_front", "value_16px_side", "value_16px_impostor"):
        if value[key]["ratio"] < 4.0:
            failures.append(f"value ratio {key} {value[key]['ratio']} < 4")
    for f, k in ARCHETYPES:
        a = report["archetypes"][KIND_NAMES[(f, k)]]["aspect_front_256"]
        if f == CITADEL and a < 2.2:
            failures.append(f"{KIND_NAMES[(f, k)]}: aspect {a} < 2.2")
        if f == VANGUARD and a >= 2.0:
            failures.append(f"{KIND_NAMES[(f, k)]}: aspect {a} >= 2.0")
    # MAT_BLOB in rig_units.wgsl is the faction's area-weighted mean albedo.
    report["blob_albedo_measured"] = {}
    for f in (CITADEL, VANGUARD):
        total, area = np.zeros(3), 0.0
        for i, (ff, k) in enumerate(ARCHETYPES):
            if ff == f:
                r = rasters[(i, "front", 256)]
                total += (r.albedo * r.cover[..., None]).sum(axis=(0, 1))
                area += r.cover.sum()
        mean = total / area
        report["blob_albedo_measured"]["citadel" if f == CITADEL else "vanguard"] = [round(x, 3) for x in mean]
        if np.abs(mean - np.array(BLOB_ALBEDO[f])).max() > 0.01:
            failures.append(f"MAT_BLOB {BLOB_ALBEDO[f]} disagrees with the measured faction mean {np.round(mean, 3)}")

    silhouette_sheet(rasters, args.out / "units_silhouettes.webp")

    # 6. Pose sheet: side view of the five impostor poses and a torch-bearer, with the draw bounds.
    rows = []
    px_m = CROWD_HEIGHT / 72
    for f, k in ARCHETYPES:
        cells = []
        for pose, torch, caption in ((0, 0, "stride +"), (1, 0, "stride -"), (2, 0, "strike"), (3, 0, "guard"),
                                     (4, 0, "fallen"), (0, TORCH, "torch, walking")):
            fig = replace(crowd_impostor_fig(f, k, pose, 0.0), flags=torch, tier=1)
            r = raster(crowd_rig(fig), fig, SIDE, V(0, 1.8, -1.0), 3.3, 2.1, px_m, ss=3, min_r=0.35 * px_m)
            lo, hi = draw_bounds(fig)
            # Side view: screen right is +Z, up is +Y.
            rect = ((lo[2] + 3.3 + 1.0) / px_m, (2.1 + 1.8 - hi[1]) / px_m, (hi[2] + 3.3 + 1.0) / px_m, (2.1 + 1.8 - lo[1]) / px_m)
            cells.append((caption, r, rect))
        rows.append((KIND_NAMES[(f, k)], cells))
    pose_sheet(rows, args.out / "units_poses.webp")

    # 7. Studio predictions, written before any render.
    report["studio_prediction"] = [predict_slot(i) for i in range(3 * STUDIO_COLUMNS)]
    report["studio_floor_display_luma"] = floor_display_luma()
    predicted_frame(args.out / "units_sheet_predicted.webp")
    report["failures"] = failures
    (args.out / "silhouette_twin.json").write_text(json.dumps(report, indent=2) + "\n")
    for name, e in report["archetypes"].items():
        print(f"{name:20s} aspect front {e['aspect_front_256']:.2f} side {e['aspect_side_256']:.2f}  "
              f"value16 {e['value_16px_front']:.3f}  iou40 {e['iou_tier2_vs_24_at_40px']:.2f} iou16 {e['iou_tier3_vs_24_at_16px']:.2f}  "
              f"h {e['height_m']:.2f} w {e['width_front_m']:.2f}")
    print("value:", json.dumps(value))
    for s in report["studio_prediction"]:
        print(f"slot {s['id']:2d} {s['archetype']:20s} tier {s['tier']} {s['height_px']:6.1f}px box {s['box_px']} luma {s['display_luma']}")
    if failures:
        for f in failures:
            print("FAIL", f)
        return 1
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
