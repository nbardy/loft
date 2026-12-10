#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "pillow>=10"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""A numpy twin of the close clash's muster, member map, camera and ragdoll script.

It ports clash_field.wgsl and clash_body.wgsl line for line (and crowd_cull_bin's
tier rule from stdlib/crowd/combat_sim.wgsl), then asserts:

  - the 604 clash members are unique, flagged CROWD_STATEFUL (and nobody else
    is), and inside the crowd grid at every sampled time
  - opposing front ranks stand 1.2 to 1.6 m apart once closed (t >= 1.5 s)
  - no 2 m cell holds over 16 soldiers, and no 4 m melee cell over 32 members
  - no soldier outside the melee comes within CROWD_ENGAGE_M of a foe, so the
    crowd's stateless duels throw no sparks: every spark is a clash contact
  - the camera never stands within 0.6 m of a soldier's body axis
  - body 1's cut is the only blade that wakes a posed ragdoll, and it wakes
    body 0; every other body stays posed until its scripted wake
  - main.loft passes the predicted tier caps to crowd_sim and mesh_crowd_near

and writes predicted tier counts per set-up, the chosen caps, and a layout sheet
(plan and the three framings, WebP q95). Positions are the stateless rows the cull
sees; clash members move up to about half a metre from them on the GPU.

    uv run scenes/stormwall_clash/clash_scene_twin.py --out OUT_DIR
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ASPECT = 16.0 / 9.0
AGENTS, SIDE, FILES = 3040, 1520, 80
POCKET_FILE, POCKET_W, POCKET_RANKS, RESERVE_RANK = 49, 6, 3, 19
MEMBERS_SIDE = 302
GRID_ORIGIN, CELL, GRID_W, GRID_H = np.array([-40.0, -28.0]), 2.0, 40, 28
CROWD_TORCH, CROWD_BANNER, CROWD_STATEFUL = 1, 2, 64
CROWD_ENGAGE_M = 1.8
# Set-ups: cut times, eye from and to, look-at, focal length. clash_field.wgsl's CS_* constants.
CUTS = [0.0, 2.8, 5.4, 8.0]
EYE_FROM = np.array([[-36.6, 2.0, -0.9], [8.0, 1.72, 2.65], [11.0, 0.42, -3.1]])
EYE_TO = np.array([[-35.8, 2.0, -0.8], [7.95, 1.70, 2.4], [10.88, 0.45, -2.88]])
AT = np.array([[-6.0, 1.0, 0.3], [7.225, 1.45, -0.75], [8.925, 1.0, 0.8]])
MM = [35.0, 85.0, 50.0]
SETUPS = ["A line 35 mm", "B duel 85 mm", "C knockdown 50 mm"]
# The stills render_clash.py keeps, one per set-up.
STILLS = [2.4, 4.4, 6.55]


# ---- stdlib/crowd/crowd_rows.wgsl
def h32(v):
    x = np.asarray(v, dtype=np.uint64) & 0xFFFFFFFF
    x ^= x >> 16
    x = (x * 0x7FEB352D) & 0xFFFFFFFF
    x ^= x >> 15
    x = (x * 0x846CA68B) & 0xFFFFFFFF
    x ^= x >> 16
    return x


def unit(h):
    return (np.asarray(h, dtype=np.uint64) >> 8).astype(np.float64) / 16777216.0


def rand(ids, salt):
    return unit(h32(h32(ids) + salt))


def noise1(x):
    i = np.floor(x)
    f = x - i
    u = f * f * (3.0 - 2.0 * f)
    lat = lambda k: unit(h32(k.astype(np.int64) & 0xFFFFFFFF))
    return lat(i) * (1 - u) + lat(i + 1) * u


def smoothstep(a, b, x):
    u = np.clip((np.asarray(x, dtype=np.float64) - a) / (b - a), 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)


def rot_y(p, yaw):
    s, c = math.sin(yaw), math.cos(yaw)
    p = np.asarray(p, dtype=np.float64)
    return np.stack([c * p[..., 0] + s * p[..., 2], p[..., 1], c * p[..., 2] - s * p[..., 0]], axis=-1)


# ---- clash_field.wgsl
def front(t):
    return 0.75 + 0.4 * (1.0 - smoothstep(0.0, 1.5, t))


def file_x(f):
    return (np.asarray(f, dtype=np.float64) - 39.5) * 0.85


def posts(ids):
    slot = ids % SIDE
    f, r = slot % FILES, slot // FILES
    pocket = (r < POCKET_RANKS) & (f >= POCKET_FILE) & (f < POCKET_FILE + POCKET_W)
    return np.where(pocket, 4 + 4 * (r * POCKET_W + f - POCKET_FILE), f), np.where(pocket, RESERVE_RANK, r)


def muster(t, ids=np.arange(AGENTS)):
    """Position (n, 3), faction (1 citadel), kind, flags, depth of each id at time t."""
    citadel = ids < SIDE
    f, r = posts(ids)
    member = r < 4
    toward = np.where(citadel, 1.0, -1.0)
    x = file_x(f) + (rand(ids, 1) - 0.5) * np.where(member, 0.10, 0.24)
    x = x + np.where(member, 0.0, 0.3 * (noise1(0.35 * t + 50.0 * rand(ids, 5)) - 0.5))
    depth = np.where(r < 4, r, 4.3 + 1.1 * (r - 4)).astype(np.float64)
    z = toward * (front(t) + depth + (rand(ids, 2) - 0.5) * np.where(member, 0.08, 0.20))
    pick = rand(ids, 4)
    kind = np.where((r >= 2) & (r < 6), 1, np.where((r >= 14) & (pick < 0.3), 2, (pick < 0.5).astype(int)))
    kind = np.where(r < 2, 0, kind)
    vkind = np.where((pick < 0.08) & (r >= 6), 2, np.where(pick < 0.3, 1, 0))
    vkind = np.where(r < 2, np.where(pick < 0.35, 3, 0), vkind)
    kind = np.where(citadel, kind, vkind)
    flags = np.zeros(len(ids), dtype=np.int64)
    torch = np.where(citadel, ((r == 4) & (f % 7 == 3)) | ((r == 11) & (f % 9 == 4)),
                     ((r == 4) & (f % 7 == 0)) | ((r >= 6) & (rand(ids, 7) < 0.03)))
    flags |= np.where(torch, CROWD_TORCH, 0)
    banner = citadel & (r == 9) & (f % 20 == 10)
    kind = np.where(banner, 3, kind)
    flags = np.where(banner, CROWD_BANNER, flags)
    flags |= np.where(member, CROWD_STATEFUL, 0)
    pos = np.stack([x, np.zeros_like(x), z], axis=1)
    return pos, citadel.astype(int), kind, flags, depth


def clash_member(k):
    k = np.asarray(k)
    side, j = k // MEMBERS_SIDE, k % MEMBERS_SIDE
    open_files = FILES - POCKET_W
    in_front = j < POCKET_RANKS * open_files
    rank = np.where(in_front, j // open_files, 3)
    f = np.where(in_front, j % open_files, j - POCKET_RANKS * open_files)
    f = np.where(in_front & (f >= POCKET_FILE), f + POCKET_W, f)
    return side * SIDE + rank * FILES + f


def view(t):
    k = int(t >= CUTS[1]) + int(t >= CUTS[2])
    u = float(smoothstep(CUTS[k], CUTS[k + 1], t))
    eye = EYE_FROM[k] * (1 - u) + EYE_TO[k] * u
    fwd = AT[k] - eye
    fwd /= np.linalg.norm(fwd)
    right = np.cross([0.0, 1.0, 0.0], fwd)
    right /= np.linalg.norm(right)
    return {"k": k, "eye": eye, "fwd": fwd, "right": right, "up": np.cross(fwd, right), "tan_y": 10.125 / MM[k]}


def cull_tiers(t, pos, flags):
    """crowd_cull_bin: -1 culled, 1 near, 2 mid, 3 far, 4 one-capsule. No heroes, no blur."""
    V = view(t)
    d = pos + np.array([0.0, 1.2, 0.0]) - V["eye"]
    z = d @ V["fwd"]
    tan_x = V["tan_y"] * ASPECT
    radius = 2.7
    culled = (z < 0.3 - radius) | (np.abs(d @ V["right"]) > z * tan_x + radius * math.sqrt(1 + tan_x * tan_x)) \
        | (np.abs(d @ V["up"]) > z * V["tan_y"] + radius * math.sqrt(1 + V["tan_y"] ** 2))
    px = 1.9 * 540.0 / (V["tan_y"] * np.maximum(z, 0.3))
    banner = (flags & CROWD_BANNER) != 0
    tier = np.where(px > 180.0, 1, np.where((px > 40.0) | banner, 2, 3))
    tier = np.where((tier == 3) & (px < 6.0) & ~banner, 4, tier)
    return np.where(culled, -1, tier)


# ---- clash_body.wgsl and stdlib/physics/ragdoll.wgsl
RAG_STAND = np.array([[0.0, 0.95, 0.0], [0.0, 1.45, 0.0], [0.0, 1.74, 0.02], [-0.30, 1.18, 0.05], [-0.34, 0.92, 0.20],
                      [0.30, 1.18, 0.05], [0.34, 0.95, 0.22], [-0.12, 0.50, 0.04], [-0.13, 0.06, 0.0],
                      [0.12, 0.50, 0.04], [0.13, 0.06, 0.0], [0.40, 1.78, 0.62]])
RAG_RADIUS = np.array([0.14, 0.15, 0.11, 0.06, 0.05, 0.06, 0.05, 0.08, 0.07, 0.08, 0.07, 0.02])
RAG_BONES = [(0, 1), (1, 2), (1, 3), (3, 4), (1, 5), (5, 6), (0, 7), (7, 8), (0, 9), (9, 10), (6, 11)]
RD_KILLER, RD_KILL_T, RD_VICTIM = 1, 6.35, 0
RD_WAKE = [1e9, 6.4, 3.6, 4.5, 6.9, 6.9, 7.5, 7.5, 1.9, 2.7]
RD_STRUCK_BY = [1, 0, 3, 4, 5, 4, 7, 6, 9, 6]
RD_CUT_T = [(6.4, -9), (6.35, -9), (-9, -9), (3.6, -9), (4.5, 6.9), (6.9, -9), (2.7, 7.5), (7.5, -9), (-9, -9), (1.9, -9)]
RD_CUT_AIM = [(0, 0), (0, 0), (0, 0), (0, 0), (0.49, 0), (0, 0), (-0.49, 0), (0, 0), (0, 0), (0, 0)]


def rd_root(r, t):
    z = (1.0 if r % 2 == 0 else -1.0) * (front(t) + 0.05)
    if r == RD_KILLER:
        s = t - RD_KILL_T
        z += 0.45 * smoothstep(-0.3, 0.0, s) * (1.0 - smoothstep(0.35, 0.9, s))
    return np.array([float(file_x(50 + r // 2)), 0.0, float(z)])


def rd_arm(s, aim, deep):
    chest, guard = RAG_STAND[1], RAG_STAND[6]
    up, cut, back = (float(smoothstep(a, b, s)) for a, b in ((-0.45, -0.15), (-0.15, 0.13), (0.13, 0.6)))
    end = np.array([0.06, 1.0, 0.52]) if deep else np.array([0.14, 1.05, 0.48])
    mix = lambda a, b, w: a * (1 - w) + b * w
    hand = mix(mix(mix(guard, np.array([0.22, 1.70, 0.02]), up), end, cut), guard, back)
    theta = mix(mix(mix(0.448, -0.8, up), 2.25, cut), 0.448, back)
    turn = aim * up * (1 - back)
    h = chest + rot_y(hand - chest, turn)
    d0 = np.array([0.07, math.cos(theta), math.sin(theta)])
    direction = rot_y(d0 / np.linalg.norm(d0), turn)
    upper, fore = np.linalg.norm(RAG_STAND[1] - RAG_STAND[5]), np.linalg.norm(RAG_STAND[5] - RAG_STAND[6])
    to = h - chest
    d = min(max(np.linalg.norm(to), abs(upper - fore) + 1e-3), upper + fore - 1e-3)
    u = to / np.linalg.norm(to)
    a = (upper * upper - fore * fore + d * d) / (2 * d)
    pole = np.array([1.0, -0.5, -0.4])
    pole = pole - u * pole.dot(u)
    pole /= np.linalg.norm(pole)
    elbow = mix(RAG_STAND[5], chest + u * a + pole * math.sqrt(max(upper * upper - a * a, 0.0)), up * (1 - back))
    return {5: elbow, 6: h, 11: h + direction * np.linalg.norm(RAG_STAND[6] - RAG_STAND[11])}


def rd_pose(r, t):
    """All 12 nodes of body r's scripted pose at t, world space."""
    root = rd_root(r, t)
    yaw = 0.0 if r % 2 else math.pi
    nodes = root + rot_y(RAG_STAND, yaw)
    times, aims = RD_CUT_T[r], RD_CUT_AIM[r]
    k = int(abs(t - times[1]) < abs(t - times[0]))
    s = t - times[k]
    if -0.45 <= s <= 0.6:
        for n, p in rd_arm(s, aims[k], r == RD_KILLER).items():
            nodes[n] = root + rot_y(p, yaw)
    return nodes


def rd_topple(r, t, blade_t=6.4):
    """For the sheet only: a fallen body as its last pose tipped rigidly about the
    feet along its shove over 0.7 s. The GPU's fall is physics; this is a stand-in."""
    wake = blade_t if r == RD_VICTIM else RD_WAKE[r]
    if t < wake:
        return rd_pose(r, t)
    nodes = rd_pose(r, wake)
    root = rd_root(r, wake)
    away = root - rd_root(RD_STRUCK_BY[r], wake)
    away[1] = 0.0
    away /= np.linalg.norm(away)
    a = 0.5 * math.pi * float(smoothstep(wake, wake + 0.7, t))
    rel = nodes - root
    up, along = rel[:, 1:2], rel @ away
    return root + away * (along * math.cos(a) + up[:, 0] * math.sin(a))[:, None] \
        + np.array([0.0, 1.0, 0.0]) * (up[:, 0] * math.cos(a) - along * math.sin(a) + 0.08 * math.sin(a))[:, None] \
        + (rel - away * along[:, None] - np.array([0.0, 1.0, 0.0]) * up)


def blade_impulse(p, v, radius, a, b, va, vb):
    """ragdoll_blade_impulse's magnitude for nodes p (n, 3) against blade instants a..b (q, 3): (n, q)."""
    ab = b - a
    P = p[:, None, :]
    s = np.clip(((P - a) * ab).sum(-1) / np.maximum((ab * ab).sum(-1), 1e-8), 0.0, 1.0)
    to_p = P - (a + ab * s[..., None])
    dist = np.linalg.norm(to_p, axis=-1)
    n = np.where(dist[..., None] > 1e-6, to_p / np.maximum(dist, 1e-6)[..., None], np.array([0.0, 1.0, 0.0]))
    closing = ((va * (1 - s)[..., None] + vb * s[..., None] - v[:, None, :]) * n).sum(-1)
    return np.where((dist <= radius[:, None] + 0.03) & (closing > 0), closing * 1.3 * 0.5, 0.0)


def ragdoll_blades(fps=60.0):
    """Step the posed bodies as ragdoll_step tests blades, until each body's scripted
    wake. Returns every blade contact that would wake a posed body."""
    dt = 1.0 / fps
    wakes, awake = [], [False] * 10
    for i in range(1, int(8.0 * fps) + 1):
        t = i * dt
        pose = {r: rd_pose(r, t) for r in range(10)}
        prev = {r: rd_pose(r, t - dt) for r in range(10)}
        before = {r: rd_pose(r, t - 2 * dt) for r in range(10)}
        for r in range(10):
            if awake[r]:
                continue
            x, v = pose[r], (pose[r] - prev[r]) / dt
            for o in range(10):
                # A woken body's blade is physics, which this twin does not follow.
                if o == r or awake[o]:
                    continue
                hilt, tip = prev[o][6], prev[o][11]
                vh, vt = (prev[o][6] - before[o][6]) / dt, (prev[o][11] - before[o][11]) / dt
                back = dt * np.arange(8)[:, None] / 8.0
                hardest = blade_impulse(x[:11], v[:11], RAG_RADIUS[:11], hilt - vh * back, tip - vt * back, vh, vt).max(axis=1)
                for n in np.flatnonzero(hardest > 2.0):
                    wakes.append({"body": r, "by": o, "t": round(t, 4), "node": int(n), "impulse": round(float(hardest[n]), 2)})
        for r in range(10):
            if any(w["body"] == r for w in wakes) or t >= RD_WAKE[r]:
                awake[r] = True
    return wakes


# ---- The layout sheet
def project(V, p, size):
    d = np.atleast_2d(p) - V["eye"]
    z = d @ V["fwd"]
    zz = np.maximum(z, 1e-3)
    sx = (d @ V["right"]) / (zz * V["tan_y"] * ASPECT)
    sy = (d @ V["up"]) / (zz * V["tan_y"])
    return np.stack([(sx * 0.5 + 0.5) * size[0], (0.5 - 0.5 * sy) * size[1]], axis=1), z


def framing(t, size):
    V = view(t)
    img = Image.new("RGB", size)
    draw = ImageDraw.Draw(img)
    # Sky above the horizon, mud below, then the ford band on the ground.
    horizon = float(np.clip(project(V, V["eye"] + np.array([V["fwd"][0], 0.0, V["fwd"][2]]) * 1000.0, size)[0][0][1], 0, size[1]))
    draw.rectangle([0, 0, size[0], horizon], fill=(62, 66, 78))
    draw.rectangle([0, horizon, size[0], size[1]], fill=(44, 38, 32))
    along = np.linspace(-30, 30, 121)
    axis, across = np.array([0.2747, 0.9615]), np.array([0.9615, -0.2747])
    wander = 0.8 * np.sin(0.21 * along)
    edges = [np.array([6.5, 0.0]) + along[:, None] * axis + (e + wander)[:, None] * across for e in (-2.4, 2.4)]
    band = np.concatenate([edges[0], edges[1][::-1]])
    band3 = np.stack([band[:, 0], np.full(len(band), 0.08), band[:, 1]], axis=1)
    uv, z = project(V, band3, size)
    if (z > 0.3).all():
        draw.polygon([tuple(q) for q in uv], fill=(24, 30, 38))
    pos, cit, kind, flags, _ = muster(t)
    order = np.argsort(-((pos - V["eye"]) @ V["fwd"]))
    for i in order:
        base, zb = project(V, pos[i], size)
        head, _ = project(V, pos[i] + [0.0, 1.69, 0.0], size)
        if zb[0] < 0.3:
            continue
        m = 0.5 * size[1] / (zb[0] * V["tan_y"])
        if not (-0.5 * m < base[0][0] < size[0] + 0.5 * m):
            continue
        fill = (205, 205, 198) if cit[i] else (34, 31, 29)
        outline = (225, 135, 40) if flags[i] & CROWD_STATEFUL else fill
        neck, _ = project(V, pos[i] + [0.0, 1.5, 0.0], size)
        # Body 0.44 m wide to the shoulders, a 0.26 m head above.
        draw.rounded_rectangle([base[0][0] - 0.22 * m, neck[0][1], base[0][0] + 0.22 * m, base[0][1]], radius=0.1 * m, fill=fill, outline=outline)
        draw.ellipse([head[0][0] - 0.13 * m, head[0][1] - 0.13 * m, head[0][0] + 0.13 * m, head[0][1] + 0.13 * m], fill=fill, outline=outline)
        if flags[i] & CROWD_TORCH:
            flame, _ = project(V, pos[i] + rot_y(np.array([-0.36, 2.0, 0.2]), math.pi if cit[i] else 0.0), size)
            draw.ellipse([flame[0][0] - 4, flame[0][1] - 4, flame[0][0] + 4, flame[0][1] + 4], fill=(255, 190, 80))
    for r in range(10):
        nodes = rd_topple(r, t)
        uv, z = project(V, nodes, size)
        if (z < 0.3).any():
            continue
        col = (235, 230, 220) if r % 2 == 0 else (20, 18, 16)
        width = lambda n: max(2, int(1.2 * RAG_RADIUS[n] * size[1] / (z[n] * V["tan_y"])))
        for a, b in RAG_BONES:
            draw.line([tuple(uv[a]), tuple(uv[b])], fill=col, width=width(b))
        draw.ellipse([uv[2][0] - width(2) / 2, uv[2][1] - width(2) / 2, uv[2][0] + width(2) / 2, uv[2][1] + width(2) / 2], fill=col, outline=(200, 40, 40))
    return img


def plan(t, size, scale):
    img = Image.new("RGB", size, (44, 38, 32))
    draw = ImageDraw.Draw(img)
    to_px = lambda xz: ((xz[0] + 40.0) * scale + 6, (28.0 - xz[1]) * scale + 6)
    for gx in range(GRID_W + 1):
        draw.line([to_px((-40 + 2 * gx, -28)), to_px((-40 + 2 * gx, 28))], fill=(52, 46, 40))
    for gz in range(GRID_H + 1):
        draw.line([to_px((-40, -28 + 2 * gz)), to_px((40, -28 + 2 * gz))], fill=(52, 46, 40))
    along = np.linspace(-30, 30, 61)
    for edge in np.linspace(-2.4, 2.4, 9):
        pts = [to_px((6.5 + a * 0.2747 + (edge + 0.8 * math.sin(0.21 * a)) * 0.9615, a * 0.9615 - (edge + 0.8 * math.sin(0.21 * a)) * 0.2747)) for a in along]
        draw.line(pts, fill=(30, 40, 56), width=3)
    pos, cit, _, flags, _ = muster(t)
    for i in range(AGENTS):
        x, y = to_px((pos[i, 0], pos[i, 2]))
        fill = (205, 205, 198) if cit[i] else (20, 18, 16)
        outline = (225, 135, 40) if flags[i] & CROWD_STATEFUL else fill
        draw.ellipse([x - 3, y - 3, x + 3, y + 3], fill=fill, outline=outline)
        if flags[i] & CROWD_TORCH:
            draw.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(255, 190, 80))
    for r in range(10):
        x, y = to_px(rd_root(r, t)[[0, 2]])
        draw.rectangle([x - 3, y - 3, x + 3, y + 3], fill=(220, 40, 40))
    for k, name in enumerate(SETUPS):
        V = view(0.5 * (CUTS[k] + CUTS[k + 1]))
        e = V["eye"][[0, 2]]
        half = math.atan(V["tan_y"] * ASPECT)
        heading = math.atan2(V["fwd"][0], V["fwd"][2])
        reach = [30.0, 12.0, 8.0][k]
        for side in (-1, 1):
            a = heading + side * half
            draw.line([to_px(e), to_px(e + reach * np.array([math.sin(a), math.cos(a)]))], fill=(120, 200, 255), width=2)
        draw.text(to_px(e + np.array([0.6, -1.4])), name[0], fill=(120, 200, 255))
    return img


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--scene", type=Path, default=HERE / "main.loft")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    report: dict = {"agents": AGENTS}
    times = np.round(np.arange(0.0, 8.0 + 1e-9, 0.05), 4)

    # Members: unique, flagged, and the flag set is the member set.
    members = clash_member(np.arange(2 * MEMBERS_SIDE))
    assert len(np.unique(members)) == len(members) == 604, "members are not 604 unique ids"
    _, _, _, flags0, depth0 = muster(0.0)
    flagged = np.flatnonzero(flags0 & CROWD_STATEFUL)
    assert set(flagged.tolist()) == set(members.tolist()), "CROWD_STATEFUL set differs from clash_member set"
    assert (depth0[flags0 & CROWD_STATEFUL == 0] >= 2.5).all(), "a non-member stands where the crowd fells front ranks"
    report["members"] = {"count": int(len(members)), "citadel": int((members < SIDE).sum()), "flagged_equal": True}

    cell_max, clash_max, gap_lo, gap_hi, nearest_foe, eye_clear = 0, 0, 9.0, 0.0, 9.0, [9.0, 9.0, 9.0]
    tiers: dict = {name: [] for name in SETUPS}
    ids = np.arange(AGENTS)
    f, r = posts(ids)
    front_files = [ff for ff in range(FILES) if not POCKET_FILE <= ff < POCKET_FILE + POCKET_W]
    for t in times:
        pos, cit, _, flags, _ = muster(t)
        member = (flags & CROWD_STATEFUL) != 0
        cell = np.floor((pos[:, [0, 2]] - GRID_ORIGIN) / CELL).astype(int)
        inside = (cell[:, 0] >= 0) & (cell[:, 1] >= 0) & (cell[:, 0] < GRID_W) & (cell[:, 1] < GRID_H)
        assert inside[members].all(), f"a member leaves the grid at {t} s"
        cell_max = max(cell_max, int(np.bincount(cell[inside, 1] * GRID_W + cell[inside, 0]).max()))
        big = np.clip(np.floor((pos[member][:, [0, 2]] - GRID_ORIGIN) / (2 * CELL)).astype(int), 0, [GRID_W // 2 - 1, GRID_H // 2 - 1])
        clash_max = max(clash_max, int(np.bincount(big[:, 1] * (GRID_W // 2) + big[:, 0]).max()))
        if t >= 1.5:
            zc = pos[(cit == 1) & (r == 0)]
            zv = pos[(cit == 0) & (r == 0)]
            fc, fv = f[(cit == 1) & (r == 0)], f[(cit == 0) & (r == 0)]
            for ff in front_files:
                gap = float(zc[fc == ff][0, 2] - zv[fv == ff][0, 2])
                gap_lo, gap_hi = min(gap_lo, gap), max(gap_hi, gap)
        # Nobody outside the melee is within reach of a foe: crowd_resolve's stateless duels stay idle.
        for side in (0, 1):
            mine = pos[(cit == side) & ~member][:, [0, 2]]
            theirs = pos[cit != side][:, [0, 2]]
            d = np.sqrt(((mine[:, None, :] - theirs[None, :, :]) ** 2).sum(-1))
            nearest_foe = min(nearest_foe, float(d.min()))
        V = view(t)
        rel = pos - V["eye"]
        # Eye to a soldier's body axis, 0.3 to 1.6 m up (radius 0.3, helmet to 1.95 m).
        rise = np.maximum(np.maximum(-rel[:, 1] - 1.6, rel[:, 1] + 0.3), 0.0)
        eye_clear[V["k"]] = min(eye_clear[V["k"]], float(np.sqrt(rel[:, 0] ** 2 + rel[:, 2] ** 2 + rise ** 2).min()))
        tier = cull_tiers(t, pos, flags)
        tiers[SETUPS[V["k"]]].append((float(t), *(int((tier == k).sum()) for k in (1, 2, 3, 4, -1))))
    assert cell_max <= 16, f"a 2 m cell holds {cell_max} soldiers"
    assert clash_max <= 32, f"a 4 m melee cell holds {clash_max} members"
    assert 1.2 <= gap_lo and gap_hi <= 1.6, f"front ranks stand {gap_lo:.3f} to {gap_hi:.3f} m apart"
    assert nearest_foe > CROWD_ENGAGE_M, f"a non-member stands {nearest_foe:.2f} m from a foe"
    assert min(eye_clear) > 0.6, f"a camera stands {min(eye_clear):.2f} m from a soldier"
    report["layout"] = {"cell_max_of_16": cell_max, "clash_cell_max_of_32": clash_max,
                        "front_gap_m": [round(gap_lo, 3), round(gap_hi, 3)],
                        "nearest_foe_of_a_non_member_m": round(nearest_foe, 3),
                        "eye_to_nearest_soldier_axis_m": dict(zip(SETUPS, (round(v, 3) for v in eye_clear)))}

    # Tier counts per set-up, and caps with 15 % headroom.
    per_setup = {}
    for name, rows in tiers.items():
        a = np.array(rows)
        still = STILLS[SETUPS.index(name)]
        at = a[np.argmin(np.abs(a[:, 0] - still))]
        per_setup[name] = {"near_max": int(a[:, 1].max()), "mid_max": int(a[:, 2].max()), "far_max": int(a[:, 3].max()),
                           "blob_max": int(a[:, 4].max()), "culled_min": int(a[:, 5].min()),
                           "at_still": {"t": still, "near": int(at[1]), "mid": int(at[2]), "far": int(at[3]), "blob": int(at[4]), "culled": int(at[5])}}
    near_max = max(v["near_max"] for v in per_setup.values())
    mid_max = max(v["mid_max"] for v in per_setup.values())
    near_cap = min(512, int(math.ceil(near_max * 1.15 / 16.0)) * 16)
    mid_cap = min(8192, int(math.ceil(mid_max * 1.15 / 64.0)) * 64)
    budget = (8 + near_cap) * 1728 + mid_cap * 672 + 6 * AGENTS + 10 * 864
    report["tiers"] = per_setup
    report["caps"] = {"near_cap": near_cap, "mid_cap": mid_cap, "near_max": near_max, "mid_max": mid_max,
                      "vertices_per_frame": budget}
    text = args.scene.read_text()
    found = re.findall(r"near_cap: (\d+), mid_cap: (\d+)", text)
    report["caps"]["main_loft"] = found

    # Ragdolls: which blades would wake a posed body.
    wakes = ragdoll_blades()
    first = {}
    for w in wakes:
        first.setdefault(w["body"], w)
    assert set(first) == {RD_VICTIM} and first[RD_VICTIM]["by"] == RD_KILLER, f"blade wakes predicted: {list(first.values())}"
    for r in range(10):
        striker = RD_STRUCK_BY[r]
        arrive = [c for c in RD_CUT_T[striker] if c > 0]
        assert any(abs(c - min(RD_WAKE[r], first.get(r, {"t": 9})["t"])) < 0.1 for c in arrive), f"body {r} falls with no cut arriving"
        assert all(c <= RD_WAKE[striker] + 1e-6 for c in arrive), f"body {striker} cuts after it has fallen"
    report["ragdolls"] = {"blade_wake": first[RD_VICTIM], "scripted_wakes": {str(r): RD_WAKE[r] for r in range(10) if r != RD_VICTIM},
                          "blade_contacts_over_wake_threshold": len(wakes)}

    # The sheet: plan at 4 s and the three framings at their stills.
    tile = (960, 540)
    sheet = Image.new("RGB", (tile[0] * 2, tile[1] * 2))
    sheet.paste(plan(4.0, tile, 11.5), (0, 0))
    for k, t in enumerate(STILLS):
        sheet.paste(framing(t, tile), (((k + 1) % 2) * tile[0], ((k + 1) // 2) * tile[1]))
    draw = ImageDraw.Draw(sheet)
    labels = [f"plan at 4.0 s: citadel pale, vanguard dark, members ringed, ragdolls red, set-ups blue"] + \
             [f"{SETUPS[k]} at {t} s: near {per_setup[SETUPS[k]]['at_still']['near']} mid {per_setup[SETUPS[k]]['at_still']['mid']}" for k, t in enumerate(STILLS)]
    for k, label in enumerate(labels):
        x, y = (k % 2) * tile[0] + 10, (k // 2) * tile[1] + 10
        draw.rectangle([x, y, x + 8 + 6 * len(label), y + 18], fill=(0, 0, 0))
        draw.text((x + 4, y + 3), label, fill=(235, 235, 235))
    sheet_path = args.out / "clash_twin_layout.webp"
    sheet.save(sheet_path, "WEBP", quality=95, method=6)
    report["sheet"] = sheet_path.name
    (args.out / "clash_twin.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"caps": report["caps"], "layout": report["layout"], "blade_wake": first[RD_VICTIM]}, indent=1))
    # Last, so the sheet and json are written even when the caps are stale.
    assert len(found) == 2 and all((int(a), int(b)) == (near_cap, mid_cap) for a, b in found), \
        f"main.loft passes {found}; the twin predicts near_cap: {near_cap}, mid_cap: {mid_cap} for both schedules"
    print(f"ok: wrote {sheet_path} and clash_twin.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
