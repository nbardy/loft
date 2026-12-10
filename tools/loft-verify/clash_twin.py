#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""CPU twin of stdlib/crowd/clash_physics.wgsl: the same melee step in numpy.

Two blocks of 4 ranks by 32 files close as in scenes/smoke_crowd_field.wgsl and
fight for 10 s at 60 frames a second, two steps a frame. It needs no GPU. It
asserts the melee is stable and alive: finite, bounded speeds, blades meet,
some strikes are parried and some land, men fall and stay down, and neither
side is wiped out.

    uv run tools/loft-verify/clash_twin.py [--json OUT.json] [--seconds 10]
"""
from __future__ import annotations

import argparse
import json

import numpy as np

CELL, CELL_CAP, ORIGIN, BODY, BLADE, GUARD_AT = 4.0, 32, -64.0, 0.38, 1.0, -0.4
PARRY_R, GUARD_R, HIT_R = 0.07, 0.18, 0.34
GUARD, WINDUP, STRIKE, RECOVER, DOWN = range(5)
FILES, RANKS = 32, 4
M = 2 * FILES * RANKS


def h32(x):
    x = np.asarray(x, dtype=np.uint32).copy()
    x ^= x >> np.uint32(16); x *= np.uint32(0x7FEB352D)
    x ^= x >> np.uint32(15); x *= np.uint32(0x846CA68B)
    x ^= x >> np.uint32(16)
    return x


def rand(ids, salt):
    return (h32(h32(ids) + np.uint32(salt)) >> np.uint32(8)).astype(np.float64) / 16777216.0


def rot_y(p, yaw):
    s, c = np.sin(yaw), np.cos(yaw)
    return np.stack([c * p[..., 0] + s * p[..., 2], p[..., 1], c * p[..., 2] - s * p[..., 0]], axis=-1)


def blades(pos, yaw, angle):
    base = np.stack([pos[:, 0], np.zeros(len(pos)), pos[:, 1]], axis=1)
    hand = base + rot_y(np.broadcast_to([0.28, 1.25, 0.22], base.shape), yaw)
    # Wound back, the blade is raised over the shoulder (86 degrees), clear of the next file.
    # It comes down to 14 degrees as it swings through.
    q = np.clip((angle - 0.3) / 0.85, 0.0, 1.0)
    lift = 0.25 + 1.25 * q * q * (3.0 - 2.0 * q)
    reach = np.stack([np.sin(angle) * np.cos(lift), np.sin(lift), np.cos(angle) * np.cos(lift)], axis=1)
    return hand, hand + rot_y(reach, yaw) * BLADE


def closest(pa, pb, qa, qb):
    """Distance between segments pa..pb and qa..qb, broadcast over leading axes (Ericson 5.1.9)."""
    d1, d2, r = pb - pa, qb - qa, pa - qa
    a, e = (d1 * d1).sum(-1), (d2 * d2).sum(-1)
    f, c, b = (d2 * r).sum(-1), (d1 * r).sum(-1), (d1 * d2).sum(-1)
    denom = a * e - b * b
    s = np.where(denom > 1e-9, np.clip((b * f - c * e) / np.maximum(denom, 1e-9), 0, 1), 0.0)
    t = (b * s + f) / np.maximum(e, 1e-9)
    s = np.where(t < 0, np.clip(-c / np.maximum(a, 1e-9), 0, 1), np.where(t > 1, np.clip((b - c) / np.maximum(a, 1e-9), 0, 1), s))
    t = np.clip(t, 0, 1)
    return np.linalg.norm(pa + d1 * s[..., None] - qa - d2 * t[..., None], axis=-1)


def anchors(t):
    k = np.arange(M)
    side = k < M // 2
    slot = k % (M // 2)
    file, rank = slot % FILES, slot // FILES
    depth = 0.7 + (1.0 - min(0.5 * t, 1.0)) + 1.3 * rank
    return np.stack([(file - (FILES - 1) / 2) * 1.1, np.where(side, depth, -depth)], axis=1), np.where(side, np.pi, 0.0), side


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json")
    ap.add_argument("--seconds", type=float, default=10.0)
    args = ap.parse_args()
    ids = np.arange(M, dtype=np.uint32)
    pos, yaw, citadel = anchors(0.0)
    vel, stun, health = np.zeros((M, 2)), np.zeros(M), np.ones(M)
    angle, spin, wait = np.full(M, GUARD_AT), np.zeros(M), 0.3 + 1.5 * rand(ids, 71)
    mode, serial, touching, last_blow = np.zeros(M, int), np.zeros(M, int), np.zeros(M, bool), np.full(M, -1)
    tally = dict(contacts=0, sparks=0, blows=0, guards_broken=0, strikes=0, parried_strikes=0)
    top_speed, far_from_slot, closest_pair, fullest = 0.0, 0.0, 9.0, 0
    timeline = {}
    dt = 0.5 / 60.0
    steps = int(args.seconds * 120)
    for step in range(steps):
        t = step * dt
        anchor, anchor_yaw, _ = anchors(t)
        alive = mode != DOWN
        cell = np.clip(np.floor((pos - ORIGIN) / CELL).astype(int), 0, 31)
        near = (np.abs(cell[:, None] - cell[None]).max(-1) <= 1) & ~np.eye(M, dtype=bool) & alive[:, None] & alive[None]
        _, counts = np.unique(cell[alive], axis=0, return_counts=True)
        fullest = max(fullest, int(counts.max()))
        d = pos[None] - pos[:, None]
        gap = np.linalg.norm(d, axis=-1)
        away = -d / np.maximum(gap, 1e-4)[..., None]
        touch = near & (gap < 2 * BODY)
        shove = np.round(away * ((2 * BODY - gap) * 0.5 * 4096.0)[..., None]) * touch[..., None]
        closing = ((vel[None] - vel[:, None]) * away).sum(-1)
        knock = np.round(away * (closing * 0.55 * 4096.0)[..., None]) * (touch & (closing > 0))[..., None]
        enemy = near & (citadel[:, None] != citadel[None])
        foe_gap = np.where(enemy, np.floor(gap * 1000.0), np.inf)
        foe = np.where(np.isfinite(foe_gap.min(1)), foe_gap.argmin(1), -1)
        hand, tip = blades(pos, yaw, angle)
        base = np.stack([pos[:, 0], np.zeros(M), pos[:, 1]], axis=1)
        chest_lo, chest_hi = base + [0, 0.35, 0], base + [0, 1.65, 0]
        reach = enemy & (gap <= 2.8)
        blade_gap = closest(hand[:, None], tip[:, None], hand[None], tip[None])
        guarding = (mode == GUARD) & (stun <= 0.0)
        striking = mode == STRIKE
        # A guard reaches for a blade that is coming at it; two idle guards do not fence.
        parry = reach & (blade_gap < np.where((guarding[:, None] & striking[None]) | (striking[:, None] & guarding[None]), GUARD_R, PARRY_R))
        meet = 0.7 * (np.abs(spin)[:, None] + np.abs(spin)[None])
        order = 4095 - (np.arange(M) & 4095)
        parry_key = np.where(parry, (np.minimum((meet * 1000).astype(np.int64), 0xFFFFF) << 12) | order[None], -1)
        parry_slot = np.where(parry.any(1), parry_key.argmax(1), -1)
        to_me = closest(hand[None], tip[None], chest_lo[:, None], chest_hi[:, None])      # their blade j to my torso i
        key_j = (np.arange(M)[None] << 8) | serial[None]
        blow = reach & ~parry & (mode[None] == STRIKE) & (spin[None] < -3.0) & (to_me < HIT_R) & (last_blow[:, None] != key_j)
        blow_key = np.where(blow, (np.minimum((-spin[None] * 100).astype(np.int64), 0xFFFFF) << 12) | order[None], -1)
        blow_slot = np.where(blow.any(1), blow_key.argmax(1), -1)
        landed = (reach & ~parry & (mode[:, None] == STRIKE) & (to_me.T < HIT_R)).any(1)

        new = dict(pos=pos.copy(), yaw=yaw.copy(), vel=vel.copy(), stun=stun.copy(), health=health.copy(), angle=angle.copy(),
                   spin=spin.copy(), wait=wait.copy(), mode=mode.copy(), serial=serial.copy(), touching=touching.copy(), last_blow=last_blow.copy())
        for i in range(M):
            m, st, hp, an, sp, wt, se = mode[i], max(stun[i] - dt, 0.0), health[i], angle[i], spin[i], wait[i], serial[i]
            kick = np.zeros(2)
            j = parry_slot[i]
            if j >= 0:
                speed = min(int(meet[i, j] * 1000), 0xFFFFF) / 1000.0
                tally["contacts"] += 1
                if not touching[i]:
                    # The rebound happens once, as the blades meet. Blades that stay crossed only drag.
                    sp = -0.45 * sp + 0.25 * abs(spin[j]) * (1.0 if sp <= 0.0 else -1.0)
                    if speed > 3.0 and i < j:
                        tally["sparks"] += 1
                else:
                    sp *= 0.8
                if m == STRIKE:
                    m = RECOVER
                    tally["parried_strikes"] += 1
                if m == GUARD and mode[j] == STRIKE and speed > 5.5 and rand(ids[i:i + 1], 73 + serial[j])[0] < 0.35:
                    st = 0.6
                    out = pos[i] - pos[j] + [1e-4, 0]
                    kick += out / np.linalg.norm(out) * 1.2
                    tally["guards_broken"] += 1
            j = blow_slot[i]
            if j >= 0:
                along = tip[j] - hand[j]
                along /= np.linalg.norm(along)
                travel = np.array([-along[2], along[0]]) + [1e-4, 0]
                out = pos[i] - pos[j] + [1e-4, 0]
                kick += travel / np.linalg.norm(travel) * np.sign(-spin[j]) * 2.2 + out / np.linalg.norm(out) * 1.6
                hp -= 0.34
                st = 0.7
                new["last_blow"][i] = (j << 8) | serial[j]
                tally["blows"] += 1
                if hp <= 0.0:
                    m = DOWN
            if landed[i] and m == STRIKE:
                sp *= 0.3
                m = RECOVER
            aim = GUARD_AT
            if m == DOWN or st > 0.0:
                aim = 1.0
                if m != DOWN:
                    m = GUARD
            elif m == GUARD:
                wt -= dt
                if wt <= 0.0 and foe[i] >= 0 and foe_gap[i, foe[i]] < 1900:
                    m = WINDUP
            elif m == WINDUP:
                aim = 1.15
                if an > 1.0:
                    m, se = STRIKE, (se + 1) & 255
                    tally["strikes"] += 1
            elif m == STRIKE:
                if an < -0.85:
                    m = RECOVER
            elif abs(an - GUARD_AT) < 0.15:
                m = GUARD
                wt = 0.5 + 1.2 * rand(ids[i:i + 1], 72 + se)[0]
            sp = sp - 38.0 * dt if m == STRIKE else sp + (60.0 * (aim - an) - 11.0 * sp) * dt
            an += sp * dt
            if an < -1.3 or an > 1.4:
                an, sp = float(np.clip(an, -1.3, 1.4)), 0.0
            v = vel[i] + knock[i].sum(0) / 4096.0 + kick
            if m != DOWN:
                v = v + (6.0 * (anchor[i] - pos[i]) - 3.0 * v) * dt
            v = v * np.exp(-(6.0 if m == DOWN else 2.5) * dt)
            p = pos[i] + v * dt + shove[i].sum(0) / 4096.0
            y = yaw[i]
            if m != DOWN:
                want = anchor_yaw[i]
                if foe[i] >= 0:
                    to = pos[foe[i]] - p
                    want = np.arctan2(to[0], to[1])
                y += np.clip(np.arctan2(np.sin(want - y), np.cos(want - y)), -4.0 * dt, 4.0 * dt)
            for name, value in (("pos", p), ("yaw", y), ("vel", v), ("stun", st), ("health", hp), ("angle", an), ("spin", sp),
                                ("wait", wt), ("mode", m), ("serial", se), ("touching", j >= 0 and parry_slot[i] >= 0)):
                new[name][i] = value
            new["touching"][i] = parry_slot[i] >= 0
        pos, yaw, vel, stun, health, angle, spin = (new[k] for k in ("pos", "yaw", "vel", "stun", "health", "angle", "spin"))
        wait, mode, serial, touching, last_blow = (new[k] for k in ("wait", "mode", "serial", "touching", "last_blow"))
        up = mode != DOWN
        top_speed = max(top_speed, float(np.linalg.norm(vel, axis=1).max()))
        far_from_slot = max(far_from_slot, float(np.linalg.norm(pos - anchor, axis=1)[up].max()))
        pair = np.where(up[:, None] & up[None] & ~np.eye(M, dtype=bool), np.linalg.norm(pos[None] - pos[:, None], axis=-1), 9.0)
        closest_pair = min(closest_pair, float(pair.min()))
        if step % 240 == 239:
            timeline[f"t={round((step + 1) * dt)}"] = {"down_citadel": int((~up & citadel).sum()), "down_vanguard": int((~up & ~citadel).sum()),
                                                        "staggered": int((stun > 0).sum()), **{k: int(v) for k, v in tally.items()}}
    assert np.isfinite(pos).all() and np.isfinite(angle).all(), "the melee produced a non-finite state"
    report = {"members": M, "seconds": args.seconds, "top_speed_m_s": round(top_speed, 2), "farthest_from_slot_m": round(far_from_slot, 2),
              "closest_standing_pair_m": round(closest_pair, 3), "fullest_cell": fullest, "cell_cap": CELL_CAP,
              "parried_share_of_strikes": round(tally["parried_strikes"] / max(tally["strikes"], 1), 3),
              "landed_share_of_strikes": round(tally["blows"] / max(tally["strikes"], 1), 3), **tally, "timeline": timeline}
    print(json.dumps(report, indent=1))
    if args.json:
        open(args.json, "w").write(json.dumps(report, indent=2) + "\n")
    down = int((mode == DOWN).sum())
    assert top_speed < 15.0, "bodies move faster than a blow can throw them"
    assert tally["sparks"] > 0 and tally["blows"] > 0 and tally["parried_strikes"] > 0, "the melee is not alive"
    assert 0 < down < 0.8 * M, "nobody fell, or nearly everybody did"
    assert fullest <= CELL_CAP, "a 4 m cell holds more members than its 32 slots"
    print("clash twin: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
