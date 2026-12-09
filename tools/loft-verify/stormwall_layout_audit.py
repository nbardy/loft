#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "pillow>=10", "scipy>=1.11"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""CPU twin of STORMWALL's closed forms, drawn as one audit sheet.

It re-derives, in numpy, what scenes/stormwall/battlefield.wgsl and
stdlib/crowd/combat_sim.wgsl compute on the GPU: the hash, the muster of
100,000 soldiers, the blast and surge, the grid and duel clocks, the camera
spline, the screen-height tiers and the masonry ballistics. It needs no GPU.

    uv run tools/loft-verify/stormwall_layout_audit.py --out DIR

writes DIR/cpu_layout_audit.webp and DIR/cpu_layout_audit.json. The numbers are
predictions to score a GPU run against, not measurements of one. Floats here are
64-bit and the shaders' are 32-bit, so counts can differ by a few soldiers.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.spatial import cKDTree

N = 100_000
ADVANCE, ENGAGE, STRIKE, PARRY, STAGGER, SURGE, FALLEN, HOLD = range(8)
STATE_NAMES = ["ADVANCE", "ENGAGE_DUEL", "STRIKE", "PARRY", "STAGGER", "SURGE_BREACH", "FALLEN", "HOLD"]
VANGUARD, CITADEL = 0, 1
TORCH, BANNER, HERO, SCRIPTED, ON_WALL = 1, 2, 4, 8, 16
DUEL = np.array([0.0, -140.0])
BREACH = np.array([60.0, 0.0])
BLAST_T, EPS = 9.0, 1e-4
FIELD = dict(origin=np.array([-320.0, -720.0]), cell=2.0, grid=(320, 384), cell_cap=16,
             blast=np.array([60.0, 3.0, 6.0]), throw=55.0, stagger=170.0, shock=343.0, surge_r=120.0,
             surge_v=7.0, gate=np.array([60.0, -6.0]), gate_exit=np.array([60.0, 40.0]), gate_half=9.0,
             rubble_min=np.array([44.0, 0.0, 0.0]), rubble_max=np.array([76.0, 60.0, 18.0]), dims=(10, 20, 6))
BEATS = [("Beat 1", 0.4), ("Beat 2", 4.0), ("Beat 3", 6.2), ("Beat 5", 9.4)]
BEAT_COLORS = [(255, 220, 90), (120, 255, 140), (120, 200, 255), (255, 120, 90)]
STATE_COLORS = {ENGAGE: (255, 170, 40), STRIKE: (255, 245, 110), PARRY: (90, 200, 255), STAGGER: (255, 70, 210),
                SURGE: (40, 255, 160), FALLEN: (110, 110, 110)}


def u32(x):
    return np.asarray(x, dtype=np.uint32)


def h32(x):
    x = u32(x).copy()
    x ^= x >> u32(16); x *= u32(0x7FEB352D)
    x ^= x >> u32(15); x *= u32(0x846CA68B)
    x ^= x >> u32(16)
    return x


def unit(h):
    return (h >> u32(8)).astype(np.float64) / 16777216.0


def rand(ids, salt):
    return unit(h32(h32(ids) + u32(salt)))


def smoothstep(a, b, x):
    t = np.clip((np.asarray(x, dtype=np.float64) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def noise1(x):
    x = np.atleast_1d(np.asarray(x, dtype=np.float64))
    i = np.floor(x)
    f = x - i
    u = f * f * (3.0 - 2.0 * f)
    lattice = lambda k: unit(h32(k.astype(np.int64).astype(np.int32).view(np.uint32)))
    return lattice(i) * (1.0 - u) + lattice(i + 1.0) * u


def seam_base(x):
    return -140.0 + 85.0 * smoothstep(8, 48, x) * (1.0 - 0.30 * smoothstep(160, 300, x)) + 22.0 * np.exp(-((x - 62.0) / 26.0) ** 2)


def seam_rough(x, t):
    return smoothstep(5, 24, np.abs(x)) * (12.0 * (noise1(x / 23.0 + 7.3) - 0.5) + 4.0 * (noise1(x / 5.3 + 1.9) - 0.5)
                                           + 1.6 * np.sin(0.7 * t + 0.031 * x) + 0.8 * np.sin(1.9 * t - 0.083 * x))


STREAM_U = np.array([-0.39392, -0.91915])
STREAM_N = np.array([0.91915, -0.39392])


def stream(p):
    d = p - BREACH
    s = d @ STREAM_U
    wander = 4.0 * np.sin(0.045 * s + 0.6) * smoothstep(10, 60, s) * smoothstep(0, 25, np.abs(s - 152.32))
    return d @ STREAM_N - wander, s


def terrain(p, t):
    q = p.copy()
    lateral, s = stream(q)
    wet = (s > 2.0) & (np.abs(lateral) < 20.0)
    bank = np.where(lateral >= 0.0, 1.0, -1.0) * (3.4 + 0.83 * np.abs(lateral))
    q[wet] += STREAM_N * (bank - lateral)[wet, None]
    away = q - DUEL
    r = np.linalg.norm(away, axis=1)
    ring = r < 16.0
    grown = 5.5 + 0.65625 * r
    q[ring] = DUEL + away[ring] / np.maximum(r[ring], 0.01)[:, None] * grown[ring, None]
    opened = (t > BLAST_T) & (np.abs(q[:, 0] - BREACH[0]) < 10.5)
    q[:, 1] = np.where(opened, q[:, 1], np.minimum(q[:, 1], -2.5))
    q[:, 0] = np.clip(q[:, 0], -312.0, 312.0)
    return q, np.zeros(len(q))


def muster(t):
    ids = np.arange(N, dtype=np.uint32)
    pos = np.zeros((N, 3))
    depth = np.zeros(N)
    faction = np.zeros(N, dtype=np.int64)
    kind = np.zeros(N, dtype=np.int64)
    flags = np.zeros(N, dtype=np.int64)

    c = np.arange(8, 14504)
    slot = c - 8
    file, rank = slot % 500, slot // 500
    x = -300.0 + (file + 0.5) * 1.2 + (rand(ids[c], 1) - 0.5) * 0.16
    base = seam_base(x)
    room = np.minimum(base + 79.5, -14.0) - base - 0.75
    crowding = 1.0 - np.clip((room - 30.0) / 48.75, 0.0, 1.0)
    ordered = np.where(rank < 18, 1.5 * rank, 62.0 + 1.6 * (rank - 18))
    behind = ordered * (1.0 - crowding) + room * rank / 28.0 * crowding
    rough = seam_rough(x, t)
    front = base + rough + 0.75
    x = x + (rand(ids[c], 3) - 0.5) * 0.9 * crowding
    z = base + 0.75 + (1.0 - smoothstep(0, 40, behind)) * rough + behind + (rand(ids[c], 2) - 0.5) * (0.14 + 0.9 * crowding)
    pos[c, 0], pos[c, 2], depth[c], faction[c] = x, z, z - front, CITADEL
    k = np.where(rank >= 20, 2, (rand(ids[c], 4) < 0.5).astype(np.int64))
    k = np.where(rank < 6, 1, k)
    k = np.where(rank < 2, 0, k)
    f = np.where(np.isin(rank, (3, 12, 22)) & (file % 6 == 0), TORCH, 0)
    banner = np.isin(rank, (6, 16)) & (file % 24 == 12)
    kind[c], flags[c] = np.where(banner, 3, k), np.where(banner, BANNER, f)

    w = np.arange(14504, 16004)
    slot = w - 14504
    file, row = slot % 500, slot // 500
    x = -309.0 + file * 1.24
    on_tower = np.abs(x - 100.0 * np.clip(np.round(x / 100.0), -3, 3)) < 11.0
    pos[w] = np.stack([x, np.where(on_tower, 91.0, 60.0), 2.0 + row * 1.7], axis=1)
    depth[w], faction[w], kind[w] = 99.0, CITADEL, 2
    flags[w] = ON_WALL | np.where((row == 2) & (file % 10 == 0), TORCH, 0)

    v = np.arange(16004, N)
    slot = v - 16004
    file, rank = slot % 560, slot // 560
    rr = rank / 149.0
    d0 = 0.75 + 0.92 * rank + 400.0 * rr ** 2.4
    spacing = 0.92 + 6.443 * rr ** 1.4
    loose = smoothstep(0, 3, rank)
    d = d0 - 1.0 * t * smoothstep(8, 90, d0) + (rand(ids[v], 2) - 0.5) * (0.25 + (0.9 * spacing - 0.25) * loose)
    x = (file - 279.5) * 1.04 * (1.0 - 0.17 * smoothstep(60, 300, d0)) + (rand(ids[v], 1) - 0.5) * 0.9 * (1.0 + np.minimum(d0 / 40.0, 2.5)) * loose
    warp = smoothstep(15, 80, d0)
    zq = -140.0 - d
    x = x + 5.0 * warp * np.sin(0.043 * zq + 1.7 * np.sin(0.021 * x))
    d = d + 4.0 * warp * np.sin(0.052 * x + 0.9 * np.sin(0.031 * zq))
    pos[v, 0], pos[v, 2], depth[v], faction[v] = x, seam_base(x) + (1.0 - smoothstep(0, 40, d0)) * seam_rough(x, t) - d, d - 0.75, VANGUARD
    pick = rand(ids[v], 4)
    k = np.where(pick < 0.08, 2, np.where(pick < 0.25, 1, 0))
    k = np.where(rank < 7, (pick < 0.5).astype(np.int64), k)
    kind[v] = np.where(rank < 2, np.where(pick < 0.35, 3, 0), k)
    flags[v] = np.where((rank >= 1) & (rand(ids[v], 7) < 0.04), TORCH, 0)

    # Heroes: the duel, then three free pairs behind it along the lens axis.
    for i in (0, 1):
        knight = i == 0
        pos[i] = [0.05 if knight else -0.05, -0.12, -140.0 + (0.62 if knight else -0.62)]
        faction[i], kind[i] = (CITADEL, 0) if knight else (VANGUARD, 2)
        flags[i] = HERO | (SCRIPTED if t < 3.0 else 0)
    for i in range(2, 8):
        k3, citadel = (i - 2) % 3, i < 5
        turn = (0.3, 1.2, 2.2)[k3]
        axis = np.array([np.sin(turn), np.cos(turn)])
        p = DUEL + np.array([0.832, 0.555]) * (5.0, 7.5, 4.2)[k3] + np.array([0.555, -0.832]) * (1.4, -1.5, -1.7)[k3] + axis * (0.62 if citadel else -0.62)
        pos[i] = [p[0], 0.0, p[1]]
        faction[i], kind[i], flags[i] = (CITADEL if citadel else VANGUARD), (k3 % 2 if citadel else k3), HERO
    return dict(ids=ids, pos=pos, depth=depth, faction=faction, kind=kind, flags=flags)


def intent(t):
    m = muster(t)
    ids, flags, faction = m["ids"], m["flags"], m["faction"]
    p = m["pos"].copy()
    state = np.where(faction == CITADEL, HOLD, ADVANCE)
    on_wall = (flags & ON_WALL) != 0
    hero = (flags & HERO) != 0
    scripted = (flags & SCRIPTED) != 0
    hop = np.zeros(N)
    tb = t - BLAST_T
    if tb >= 0.0:
        rel = p[:, [0, 2]] - FIELD["blast"][[0, 2]]
        r = np.linalg.norm(rel, axis=1)
        direction = rel / np.maximum(r, 0.5)[:, None]
        tau = tb - r / FIELD["shock"]
        falls = on_wall & (p[:, 0] > FIELD["rubble_min"][0]) & (p[:, 0] < FIELD["rubble_max"][0])
        vy = 6.0 + 8.0 * rand(ids, 31)
        u = np.minimum(tb, (vy + np.sqrt(vy * vy + 19.62 * p[:, 1])) / 9.81)
        thrown_wall = np.stack([p[:, 0] + rel[:, 0] * 0.5 * u, np.maximum(p[:, 1] + vy * u - 4.905 * u * u, 0.0),
                                p[:, 2] + (-6.0 - 10.0 * rand(ids, 32)) * u], axis=1)
        ground = ~on_wall & ~scripted & (tau > 0.0)
        near = ground & (r < FIELD["throw"])
        k = (1.0 - r / FIELD["throw"]) ** 2
        u2 = np.minimum(tau / (0.5 + 1.1 * k), 1.0)
        slide = (11.0 * k + 1.5) * (1.0 - (1.0 - u2) ** 2)
        p[near, 0] += (direction[:, 0] * slide)[near]
        p[near, 2] += (direction[:, 1] * slide)[near]
        hop[near] = (12.8 * k * u2 * (1.0 - u2))[near]
        state[near] = np.where(k > 0.12, FALLEN, STAGGER)[near]
        reel = np.exp(-tau / 0.7) * (1.0 - r / FIELD["stagger"])
        mid = ground & ~near & (r < FIELD["stagger"]) & (reel > 0.04)
        p[mid, 0] += (direction[:, 0] * 0.9 * reel)[mid]
        p[mid, 2] += (direction[:, 1] * 0.9 * reel)[mid]
        state[mid] = STAGGER
        r0 = np.linalg.norm(m["pos"][:, [0, 2]] - FIELD["gate"], axis=1)
        h = rand(ids, 33)
        go = BLAST_T + 0.6 + r0 / 60.0 + 0.8 * h
        runs = (state != FALLEN) & ~on_wall & ~scripted & (faction == VANGUARD) & (r0 < FIELD["surge_r"]) & (rand(ids, 34) < 0.8) & (t > go)
        lateral = np.clip((m["pos"][:, 0] - FIELD["gate"][0]) / (0.45 * FIELD["surge_r"]), -1.0, 1.0)
        mouth = FIELD["gate"] + np.stack([lateral * FIELD["gate_half"] * 0.8, np.zeros(N)], axis=1)
        beyond = FIELD["gate_exit"] + np.stack([lateral * FIELD["gate_half"] * 0.6, np.zeros(N)], axis=1)
        run = FIELD["surge_v"] * (0.85 + 0.3 * h) * (t - go)
        here = p[:, [0, 2]]
        l1 = np.linalg.norm(here - mouth, axis=1)
        q = here + (mouth - here) * np.minimum(run / np.maximum(l1, 0.01), 1.0)[:, None]
        l2 = np.maximum(np.linalg.norm(beyond - mouth, axis=1), 0.01)
        past = mouth + (beyond - mouth) * np.minimum((run - l1) / l2, 1.0)[:, None]
        q = np.where((run > l1)[:, None], past, q)
        p[runs, 0], p[runs, 2] = q[runs, 0], q[runs, 1]
        state[runs] = SURGE
        p[falls], state[falls] = thrown_wall[falls], FALLEN
    die = 2.0 + 150.0 * rand(ids, 35) ** 2
    dead = ~on_wall & ~hero & ~scripted & (m["depth"] < 2.5) & (state != FALLEN) & (state != SURGE) & (t > die)
    state[dead] = FALLEN
    free = ~on_wall & ~hero
    q, height = terrain(p[:, [0, 2]], t)
    p[free, 0], p[free, 2], p[free, 1] = q[free, 0], q[free, 1], height[free]
    p[~on_wall, 1] += hop[~on_wall]
    m.update(pos=p, state=state, scripted=scripted)
    return m


def resolve(t):
    """States after the neighbour pass, the grid's occupancy and the live sparks."""
    a = intent(t)
    ids, p, state, faction = a["ids"], a["pos"], a["state"].copy(), a["faction"]
    cell = np.floor((p[:, [0, 2]] - FIELD["origin"]) / FIELD["cell"]).astype(np.int64)
    gw, gh = FIELD["grid"]
    inside = (cell[:, 0] >= 0) & (cell[:, 1] >= 0) & (cell[:, 0] < gw) & (cell[:, 1] < gh)
    gridded = (state != FALLEN) & (state != SURGE) & ((a["flags"] & ON_WALL) == 0) & inside
    occupancy = np.bincount((cell[gridded, 1] * gw + cell[gridded, 0]), minlength=gw * gh)
    foe = np.full(N, -1, dtype=np.int64)
    gap = np.full(N, np.inf)
    xz = p[:, [0, 2]]
    for mine, theirs in ((VANGUARD, CITADEL), (CITADEL, VANGUARD)):
        me = np.flatnonzero(gridded & (faction == mine))
        them = np.flatnonzero(gridded & (faction == theirs))
        dist, index = cKDTree(xz[them]).query(xz[me], k=1, distance_upper_bound=1.8)
        hit = np.isfinite(dist)
        foe[me[hit]], gap[me[hit]] = them[index[hit]], dist[hit]
    duel = (foe >= 0) & ~a["scripted"] & ((state == ADVANCE) | (state == HOLD))
    lo, hi = np.minimum(ids, u32(np.maximum(foe, 0))), np.maximum(ids, u32(np.maximum(foe, 0)))
    key = h32(lo * u32(0x9E3779B9) ^ h32(hi))
    period = 0.9 + 0.6 * unit(key)
    cycle = t / period + unit(h32(key + u32(1)))
    turn = np.floor(cycle).astype(np.int64)
    f = cycle - turn
    striker = ((turn + (ids > u32(np.maximum(foe, 0)))) & 1) == 0
    state[duel] = np.where(f < 0.6, np.where(striker, STRIKE, PARRY), ENGAGE)[duel]
    age = (f - 0.42) * period
    lit = duel & striker & (age >= 0.0) & (age < 0.55) & (unit(h32(key + u32(turn % (1 << 32)) * u32(7919))) < 0.22)
    sparks = 6 * int(lit.sum())
    hero_age = min([t - c + EPS for c in (0.4, 1.2, 2.0) if t - c + EPS >= 0.0], default=9.0)
    if t < 3.0 and hero_age < 0.55 and (0.42 + (t - 0.4 + EPS) / 0.8) % 1.0 >= 0.42:
        sparks += 400
    # Pairs closer than the separation radius: what the shove acts on.
    crowded = len(cKDTree(xz[gridded]).query_pairs(0.8))
    a.update(state=state, foe=foe, occupancy=occupancy, sparks=sparks, crowded_pairs=crowded, gridded=gridded)
    return a


KEY_T = np.array([0.0, 2.4, 5.0, 8.0, 9.0, 12.0])
KEY_EYE = np.array([[-3.6, 1.5, -142.4, 85.0], [-4.2, 1.7, -143.6, 85.0], [-14.0, 14.0, -168.0, 40.0],
                    [-62.0, 58.0, -285.0, 28.0], [-74.0, 66.0, -313.0, 24.0], [-80.0, 70.0, -327.0, 24.0]])
KEY_AT = np.array([[0.0, 1.6, -140.0, 2.0], [0.0, 1.6, -140.0, 2.0], [8.0, 1.0, -128.0, 5.6],
                   [48.0, 12.0, -30.0, 5.6], [60.0, 22.0, 0.0, 5.6], [60.0, 25.0, 0.0, 5.6]])


def tangent(a, b):
    with np.errstate(divide="ignore", invalid="ignore"):
        return np.where(a * b > 0.0, 2.0 * a * b / (a + b), 0.0)


def spline(keys, t):
    i = int(np.clip(np.searchsorted(KEY_T, t, side="right") - 1, 0, 4))
    h = KEY_T[i + 1] - KEY_T[i]
    d = (keys[i + 1] - keys[i]) / h
    m0 = tangent((keys[i] - keys[i - 1]) / (KEY_T[i] - KEY_T[i - 1]), d) if i > 0 else d
    m1 = tangent(d, (keys[i + 2] - keys[i + 1]) / (KEY_T[i + 2] - KEY_T[i + 1])) if i < 4 else d
    u = float(np.clip((t - KEY_T[i]) / h, 0.0, 1.0))
    return ((2 * u**3 - 3 * u**2 + 1) * keys[i] + (u**3 - 2 * u**2 + u) * h * m0
            + (3 * u**2 - 2 * u**3) * keys[i + 1] + (u**3 - u**2) * h * m1)


def camera(t):
    e, at = spline(KEY_EYE, t), spline(KEY_AT, t)
    eye = e[:3].copy()
    q = t - 10.05
    if q > 0.0:
        eye += np.array([np.sin(61 * q), np.sin(47 * q + 1), np.sin(53 * q + 2)]) * 0.45 * np.exp(-2.2 * q)
    fwd = at[:3] - eye
    fwd /= np.linalg.norm(fwd)
    right = np.cross([0.0, 1.0, 0.0], fwd)
    right /= np.linalg.norm(right)
    focus, focal = float(np.linalg.norm(at[:3] - eye)), 0.001 * e[3]
    blur = 0.5 * focal * focal / (at[3] * max(focus - focal, 0.01)) * 1080.0 / 0.02025
    return dict(eye=eye, fwd=fwd, right=right, up=np.cross(fwd, right), tan_y=10.125 / e[3], aspect=16 / 9, mm=e[3],
                focus=focus, blur=blur, f_number=at[3])


def project(cam, pts):
    d = pts - cam["eye"]
    z = d @ cam["fwd"]
    safe = np.maximum(z, 1e-6)
    return np.stack([(d @ cam["right"]) / (safe * cam["tan_y"] * cam["aspect"]), (d @ cam["up"]) / (safe * cam["tan_y"])], axis=1), z


def tiers(cam, a):
    centre = a["pos"] + [0.0, 1.2, 0.0]
    d = centre - cam["eye"]
    z, x, y = d @ cam["fwd"], np.abs(d @ cam["right"]), np.abs(d @ cam["up"])
    tx, ty, radius = cam["tan_y"] * cam["aspect"], cam["tan_y"], 2.7
    seen = (z >= 0.3 - radius) & (x <= z * tx + radius * np.hypot(1, tx)) & (y <= z * ty + radius * np.hypot(1, ty))
    depth = np.maximum(z, 0.3)
    px = 1.9 * 540.0 / (ty * depth)
    coc = cam["blur"] * np.abs(1.0 - cam["focus"] / depth)
    detail = px / (1.0 + coc / 3.0)
    # A banner is taller than the far tier's frame and never leaves the mid tier.
    tier = np.where((a["flags"] & HERO) != 0, 0, np.where(detail > 180.0, 1, np.where((detail > 40.0) | ((a["flags"] & BANNER) != 0), 2, 3)))
    blob = (tier == 3) & ((detail < 6.0) | (8.0 * coc > px)) & ((a["flags"] & BANNER) == 0) & (a["state"] != FALLEN)
    # The GPU demotes past a full bucket (512 near, 8192 mid). Tier 4 is the one-capsule soldier.
    tier = np.where(blob, 4, tier)
    tier = np.where(seen, tier, -1)
    return tier, px


def chunks(t):
    nx, ny, nz = FIELD["dims"]
    i = np.arange(nx * ny * nz, dtype=np.uint32)
    lattice = np.stack([i % nx, (i // nx) % ny, i // (nx * ny)], axis=1).astype(np.float64)
    size = (FIELD["rubble_max"] - FIELD["rubble_min"]) / np.array(FIELD["dims"])
    rest = FIELD["rubble_min"] + (lattice + 0.5) * size
    # The lattice narrows to 22 m at the base (taper 0.6875) to fit the breach's V.
    rest[:, 0] = 60.0 + (rest[:, 0] - 60.0) * (0.6875 + (1.0 - 0.6875) * (lattice[:, 1] + 0.5) / ny)
    h = np.stack([rand(i, 51), rand(i, 52), rand(i, 53)], axis=1)
    h2 = np.stack([rand(i, 54), rand(i, 55), rand(i, 56)], axis=1)
    rel = rest - FIELD["blast"]
    r = np.linalg.norm(rel, axis=1)
    half = 0.5 * size * np.where(h[:, 2] < 0.2, 0.22 + 0.2 * h[:, 1], 0.55 + 0.4 * h[:, 1])[:, None]
    tau = (t - BLAST_T) - r / 200.0 - 0.25 * smoothstep(25, 60, rest[:, 1])
    aim = rel + np.stack([np.zeros_like(r), 0.35 * r, (rest[:, 2] - 10.5) * 0.1 * r], axis=1) + (h2 - 0.5) * 0.5 * r[:, None]
    aim /= np.linalg.norm(aim, axis=1)[:, None]
    speed = (45.0 + (25.0 - 45.0) * np.clip(r / 55.0, 0, 1)) * (0.75 + 0.5 * h[:, 0]) * (1.0 - 0.6 * smoothstep(25, 60, rest[:, 1]))
    v0 = aim * speed[:, None]
    floor_y = half[:, 1]
    t1 = (v0[:, 1] + np.sqrt(v0[:, 1] ** 2 + 19.62 * np.maximum(rest[:, 1] - floor_y, 0.0))) / 9.81
    tt = np.maximum(tau, 0.0)
    p = rest + v0 * tt[:, None]
    p[:, 1] -= 4.905 * tt * tt
    v1 = np.stack([v0[:, 0] * 0.45, (9.81 * t1 - v0[:, 1]) * 0.28, v0[:, 2] * 0.45], axis=1)
    t2 = 2.0 * v1[:, 1] / 9.81
    u = tt - t1
    p1 = np.stack([rest[:, 0] + v0[:, 0] * t1, floor_y, rest[:, 2] + v0[:, 2] * t1], axis=1)
    bounce = p1 + v1 * u[:, None]
    bounce[:, 1] -= 4.905 * u * u
    skid = (1.0 - np.exp(-3.0 * np.maximum(u - t2, 0.0))) / 3.0
    rest2 = np.stack([p1[:, 0] + v1[:, 0] * (t2 + 0.35 * skid), floor_y, p1[:, 2] + v1[:, 2] * (t2 + 0.35 * skid)], axis=1)
    p = np.where((tt > t1)[:, None], np.where((u < t2)[:, None], bounce, rest2), p)
    p = np.where((tau > 0.0)[:, None], p, rest)
    airborne = (tau > 0.0) & ((tt <= t1) | (u < t2))
    return p, airborne, speed, rest


class Panel:
    """A rectangle of the sheet with its own world-to-pixel map."""

    def __init__(self, canvas, box, lo, hi):
        self.canvas, self.box, self.lo, self.hi = canvas, box, np.array(lo, float), np.array(hi, float)
        canvas[box[1]:box[3], box[0]:box[2]] = (14, 16, 20)

    def px(self, pts):
        w, h = self.box[2] - self.box[0], self.box[3] - self.box[1]
        uv = (np.asarray(pts, float) - self.lo) / (self.hi - self.lo)
        return np.stack([self.box[0] + uv[..., 0] * (w - 1), self.box[3] - 1 - uv[..., 1] * (h - 1)], axis=-1)

    def dots(self, pts, colors, size=1):
        p = np.round(self.px(pts)).astype(np.int64)
        colors = np.broadcast_to(np.asarray(colors, dtype=np.uint8), (len(p), 3))
        for dx in range(size):
            for dy in range(size):
                x, y = p[:, 0] + dx, p[:, 1] + dy
                ok = (x >= self.box[0]) & (x < self.box[2]) & (y >= self.box[1]) & (y < self.box[3])
                self.canvas[y[ok], x[ok]] = colors[ok]

    def line(self, pts, color, steps=400, size=1):
        pts = np.asarray(pts, float)
        for a, b in zip(pts[:-1], pts[1:]):
            s = np.linspace(0.0, 1.0, steps)[:, None]
            self.dots(a + (b - a) * s, color, size)

    def circle(self, centre, radius, color):
        a = np.linspace(0.0, 2 * np.pi, 1500)
        self.dots(np.asarray(centre) + radius * np.stack([np.cos(a), np.sin(a)], axis=1), color)


def agent_colors(a):
    colors = np.where((a["faction"] == CITADEL)[:, None], (200, 208, 222), (150, 52, 40)).astype(np.uint8)
    for s, c in STATE_COLORS.items():
        colors[a["state"] == s] = c
    return colors


def world_outline(t):
    """Polylines in world space: wall, towers, breach, stream."""
    lines = []
    for y in (0.0, 60.0):
        lines.append(np.stack([np.linspace(-322, 322, 400), np.full(400, y), np.zeros(400)], axis=1))
    for tx in range(-300, 301, 100):
        for side in (-11.0, 11.0):
            lines.append(np.array([[tx + side, 0.0, -6.0], [tx + side, 90.0, -6.0]]))
        lines.append(np.array([[tx - 11.0, 90.0, -6.0], [tx + 11.0, 90.0, -6.0]]))
    for side in (-1.0, 1.0):
        base, top = (11.0, 16.0) if t >= BLAST_T else (3.0, 3.0)
        height = 60.0 if t >= BLAST_T else 5.0
        lines.append(np.array([[60.0 + side * base, 0.0, 0.0], [60.0 + side * top, height, 0.0]]))
    s = np.linspace(0.0, 700.0, 500)
    wander = 4.0 * np.sin(0.045 * s + 0.6) * smoothstep(10, 60, s) * smoothstep(0, 25, np.abs(s - 152.32))
    xz = BREACH + s[:, None] * STREAM_U + wander[:, None] * STREAM_N
    lines.append(np.stack([xz[:, 0], np.zeros_like(s), xz[:, 1]], axis=1))
    return lines


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    canvas = np.zeros((1760, 2560, 3), dtype=np.uint8)
    canvas[:] = (30, 33, 40)
    report = {"agents": N, "factions": {}, "beats": {}, "grid": {}, "chunks": {}, "camera": {}}
    frames = {name: (resolve(t), camera(t), t) for name, t in BEATS}
    first = frames["Beat 1"][0]
    report["factions"] = {"citadel": int((first["faction"] == CITADEL).sum()), "vanguard": int((first["faction"] == VANGUARD).sum()),
                          "on_wall": int(((first["flags"] & ON_WALL) != 0).sum()), "torches": int(((first["flags"] & TORCH) != 0).sum()),
                          "banners": int(((first["flags"] & BANNER) != 0).sum())}

    # Top-down map at the breach beat.
    a, cam5, t5 = frames["Beat 5"]
    top = Panel(canvas, (20, 110, 1120, 1577), (-330.0, -720.0), (330.0, 160.0))
    for line in world_outline(t5):
        top.line(line[:, [0, 2]], (70, 110, 150), steps=60)
    top.line([[-322, 0], [322, 0], [322, 18], [-322, 18], [-322, 0]], (150, 150, 160), size=2)
    top.dots(a["pos"][:, [0, 2]], agent_colors(a))
    for radius, color in ((FIELD["throw"], (255, 90, 60)), (FIELD["surge_r"], (40, 255, 160)), (FIELD["stagger"], (255, 70, 210)),
                          (150.0 * (t5 - BLAST_T), (230, 200, 150))):
        top.circle(FIELD["blast"][[0, 2]], radius, color)
    track = np.array([camera(t)["eye"][[0, 2]] for t in np.linspace(0.0, 12.0, 240)])
    top.line(track, (255, 255, 255), steps=20, size=2)
    for (name, (_, cam, _)), color in zip(frames.items(), BEAT_COLORS):
        corners = []
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            ray = cam["fwd"] + cam["right"] * sx * cam["tan_y"] * cam["aspect"] + cam["up"] * sy * cam["tan_y"]
            reach = -cam["eye"][1] / ray[1] if ray[1] < -1e-3 else 1e9
            corners.append((cam["eye"] + ray * min(reach, 900.0 / np.linalg.norm(ray)))[[0, 2]])
        top.line(corners + corners[:1], color, steps=600, size=2)
        top.dots(cam["eye"][None, [0, 2]] - 1.5, color, size=6)
    for at, color in (((-22, -112), (255, 248, 230)), ((-150, -104), (60, 110, 255)), ((48, -196), (255, 190, 50))):
        top.dots(np.array([at], float) - 2.0, color, size=7)

    # What each beat's camera sees, soldiers coloured by tier.
    tier_colors = np.array([(255, 255, 255), (255, 230, 70), (90, 230, 110), (0, 0, 0), (0, 0, 0)], dtype=np.uint8)
    for k, ((name, (agents, cam, t)), color) in enumerate(zip(frames.items(), BEAT_COLORS)):
        x0, y0 = 1160 + (k % 2) * 700, 110 + (k // 2) * 420
        view = Panel(canvas, (x0, y0, x0 + 680, y0 + 382), (-1.0, -1.0), (1.0, 1.0))
        tier, px = tiers(cam, agents)
        ndc, z = project(cam, agents["pos"] + [0.0, 1.0, 0.0])
        order = np.argsort(-z)
        seen = order[(tier[order] >= 0) & (z[order] > 0.3)]
        colors = tier_colors[tier[seen]]
        far = tier[seen] >= 3
        colors[far] = np.where((agents["faction"][seen][far] == CITADEL)[:, None], (190, 200, 220), (130, 46, 36))
        view.dots(ndc[seen], colors)
        big = seen[tier[seen] <= 2]
        view.dots(ndc[big], tier_colors[tier[big]], size=3)
        for line in world_outline(t):
            dense = np.concatenate([line[i] + (line[i + 1] - line[i]) * np.linspace(0, 1, 40)[:, None] for i in range(len(line) - 1)])
            pn, pz = project(cam, dense)
            view.dots(pn[pz > 0.3], (70, 110, 150))
        if t >= BLAST_T:
            cp, flying, _, _ = chunks(t)
            pn, pz = project(cam, cp)
            view.dots(pn[pz > 0.3], np.where(flying[pz > 0.3][:, None], (255, 150, 60), (120, 120, 120)), size=2)
        counts = {f"T{i}": int((tier == i).sum()) for i in range(5)}
        states = {STATE_NAMES[s]: int((agents["state"] == s).sum()) for s in range(8)}
        duel_px = float(px[0])
        report["beats"][name] = {"t": t, "focal_mm": round(float(cam["mm"]), 2), "eye": [round(float(v), 2) for v in cam["eye"]],
                                 "tiers": counts, "culled": int((tier < 0).sum()),
                                 "t1_overflow": max(counts["T1"] - 512, 0), "t2_overflow": max(counts["T2"] - 8192, 0),
                                 "duelist_height_px_1080": round(duel_px, 1), "states": states,
                                 "f_number": round(float(cam["f_number"]), 2), "blur_px_1080_at_infinity": round(float(cam["blur"]), 2),
                                 "live_sparks": agents["sparks"], "max_cell_occupancy": int(agents["occupancy"].max()),
                                 "pairs_inside_0.8m": agents["crowded_pairs"],
                                 "visible_torches": int(((tier >= 0) & ((agents["flags"] & TORCH) != 0) & (agents["state"] != FALLEN)).sum())}

    # Breach ballistics in side elevation (looking east along the wall).
    side = Panel(canvas, (1160, 960, 1960, 1360), (-190.0, -5.0), (130.0, 155.0))
    side.line([[0, 0], [0, 60], [18, 60], [18, 0]], (150, 150, 160), size=2)
    side.line([[-190, 0], [130, 0]], (90, 80, 70))
    for t in np.linspace(BLAST_T, 12.0, 90):
        cp, _, _, _ = chunks(float(t))
        side.dots(cp[::6][:, [2, 1]], (90, 70, 50))
    for t, color in ((9.4, (255, 150, 60)), (12.0, (120, 200, 255))):
        cp, flying, speed, rest = chunks(t)
        side.dots(cp[:, [2, 1]], color, size=2)
        report["chunks"][f"t={t}"] = {"airborne": int(flying.sum()), "launched": int((np.linalg.norm(cp - rest, axis=1) > 0.01).sum()),
                                      "max_height_m": round(float(cp[:, 1].max()), 1), "max_range_m": round(float(np.abs(cp[:, 2] - 9.0).max()), 1)}
    _, _, speed, _ = chunks(12.0)
    report["chunks"]["count"] = int(len(speed))
    report["chunks"]["launch_speed_m_s"] = [round(float(speed.min()), 1), round(float(speed.max()), 1)]

    # The duel and its ring at the first contact.
    b1 = frames["Beat 1"][0]
    ring = Panel(canvas, (1980, 960, 2540, 1360), (-21.0, -155.0), (21.0, -125.0))
    for line in world_outline(0.4):
        ring.line(line[:, [0, 2]], (70, 110, 150), steps=200)
    ring.dots(b1["pos"][:, [0, 2]], agent_colors(b1), size=4)
    ring.dots(b1["pos"][:8][:, [0, 2]], (255, 255, 255), size=7)
    ring.dots(frames["Beat 1"][1]["eye"][None, [0, 2]], BEAT_COLORS[0], size=8)

    # Grid occupancy over the whole shot against the 16-id cell capacity.
    worst = {}
    for t in (0.0, 2.0, 4.0, 6.2, 8.0, 9.0, 9.4, 10.5, 12.0):
        r = resolve(t)
        full = int(r["occupancy"].argmax())
        worst[f"t={t}"] = {"max_cell_occupancy": int(r["occupancy"].max()), "cells_over_cap": int((r["occupancy"] > FIELD["cell_cap"]).sum()),
                           "fullest_cell_xz": [FIELD["origin"][0] + 2.0 * (full % FIELD["grid"][0]) + 1.0, FIELD["origin"][1] + 2.0 * (full // FIELD["grid"][0]) + 1.0],
                           "live_sparks": r["sparks"], "duelling": int(np.isin(r["state"], (ENGAGE, STRIKE, PARRY)).sum())}
    report["grid"] = {"cell_m": FIELD["cell"], "cells": FIELD["grid"][0] * FIELD["grid"][1], "cell_cap": FIELD["cell_cap"], "by_time": worst}
    eye_path = np.array([camera(t)["eye"] for t in np.arange(0.0, 12.0001, 1 / 60)])
    speeds = np.linalg.norm(np.diff(eye_path[: int(10.0 * 60)], axis=0), axis=1) * 60.0
    report["camera"] = {"peak_speed_m_s_before_shake": round(float(speeds.max()), 1),
                        "min_height_m": round(float(eye_path[:, 1].min()), 2),
                        "closest_to_duel_m": round(float(np.linalg.norm(eye_path - [0.0, 1.5, -140.0], axis=1).min()), 2),
                        "final_distance_to_breach_m": round(float(np.linalg.norm(eye_path[-1] - [60.0, 25.0, 0.0])), 1)}

    image = Image.fromarray(canvas)
    draw = ImageDraw.Draw(image)
    draw.text((20, 14), "STORMWALL CPU layout audit: numpy twin of battlefield.wgsl and combat_sim.wgsl. Predictions, not a GPU render.", fill=(240, 240, 240))
    draw.text((20, 34), "Map (north up) at t = 9.4 s. pale: citadel, red: vanguard, orange/yellow/blue: ENGAGE/STRIKE/PARRY, magenta: STAGGER, green: SURGE_BREACH, grey: FALLEN.", fill=(200, 200, 200))
    draw.text((20, 54), "White line: camera track. Quads: ground footprint of each beat's frustum. Circles: throw 55 m, surge 120 m, stagger 170 m, dust ring.", fill=(200, 200, 200))
    f = report["factions"]
    draw.text((20, 74), f"{f['citadel']:,} citadel ({f['on_wall']:,} on the wall) + {f['vanguard']:,} vanguard = {N:,}. {f['torches']:,} torches, {f['banners']} banners.", fill=(200, 200, 200))
    for k, ((name, _), color) in enumerate(zip(frames.items(), BEAT_COLORS)):
        b = report["beats"][name]
        x0, y0 = 1160 + (k % 2) * 700, 110 + (k // 2) * 420
        draw.text((x0, y0 - 14), f"{name}  t={b['t']} s  {b['focal_mm']} mm   T0 {b['tiers']['T0']}  T1 {b['tiers']['T1']}  T2 {b['tiers']['T2']}  T3 {b['tiers']['T3']:,}  T4 {b['tiers']['T4']:,}  culled {b['culled']:,}", fill=color)
    draw.text((1160, 944), "Chunk arcs 9.0 to 12.0 s, side elevation (south left). orange: t = 9.4 s, blue: t = 12.0 s.", fill=(200, 200, 200))
    draw.text((1980, 944), "Duel and ring at t = 0.4 s (42 x 30 m). white: agents 0..7.", fill=(200, 200, 200))
    y = 1380
    draw.text((1160, y), "beat      states (ADV ENG STR PAR STG SRG FAL HLD)                         sparks  max/cell  duel px@1080", fill=(240, 240, 240))
    for name, _ in BEATS:
        b = report["beats"][name]
        s = b["states"]
        y += 18
        draw.text((1160, y), f"{name}    {'  '.join(f'{s[n]:>6,}' for n in STATE_NAMES)}    {b['live_sparks']:>5}  {b['max_cell_occupancy']:>3}/16     {b['duelist_height_px_1080']:>8}", fill=(200, 200, 200))
    y += 30
    draw.text((1160, y), "time      max soldiers per 2 m cell (cap 16), cells over cap, live sparks (cap 1,200), soldiers duelling", fill=(240, 240, 240))
    for key, w in worst.items():
        y += 18
        draw.text((1160, y), f"{key:<8}  {w['max_cell_occupancy']:>3}   {w['cells_over_cap']:>4}   {w['live_sparks']:>5}   {w['duelling']:>6,}", fill=(200, 200, 200))
    y += 30
    c = report["camera"]
    draw.text((1160, y), f"camera: peak {c['peak_speed_m_s_before_shake']} m/s, lowest {c['min_height_m']} m, nearest the duel {c['closest_to_duel_m']} m, ends {c['final_distance_to_breach_m']} m from the breach.", fill=(200, 200, 200))
    ch = report["chunks"]
    draw.text((1160, y + 18), f"chunks: {ch['count']} launched at {ch['launch_speed_m_s'][0]} to {ch['launch_speed_m_s'][1]} m/s; airborne {ch['t=9.4']['airborne']} at 9.4 s and {ch['t=12.0']['airborne']} at 12.0 s.", fill=(200, 200, 200))
    image.save(args.out / "cpu_layout_audit.webp", "WEBP", quality=95, method=6)
    (args.out / "cpu_layout_audit.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
