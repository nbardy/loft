#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26"]
# ///
# SPDX-License-Identifier: Apache-2.0
"""CPU twin of stdlib/physics/ragdoll.wgsl: the same XPBD step in numpy.

It needs no GPU. It shoves one body over and swings another body's blade
through a third, then asserts what a working solver must show: bones keep
their length, joints stay in range, nothing sinks through the ground, nothing
explodes, and the bodies come to rest lying down.

    uv run tools/loft-verify/ragdoll_twin.py [--json OUT.json]
"""
from __future__ import annotations

import argparse
import json

import numpy as np

BONE_A = [0, 1, 1, 3, 1, 5, 0, 7, 0, 9, 6]
BONE_B = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
STAND = np.array([[0.0, 0.95, 0.0], [0.0, 1.45, 0.0], [0.0, 1.74, 0.02], [-0.30, 1.18, 0.05], [-0.34, 0.92, 0.20],
                  [0.30, 1.18, 0.05], [0.34, 0.95, 0.22], [-0.12, 0.50, 0.04], [-0.13, 0.06, 0.0], [0.12, 0.50, 0.04],
                  [0.13, 0.06, 0.0], [0.40, 1.78, 0.62]])
MASS = np.array([12.0, 16.0, 5.0, 3.0, 1.5, 3.0, 1.5, 5.0, 2.5, 5.0, 2.5, 1.2])
RADIUS = np.array([0.14, 0.15, 0.11, 0.06, 0.05, 0.06, 0.05, 0.08, 0.07, 0.08, 0.07, 0.02])
LIMIT_A = [2, 4, 6, 8, 10, 7, 3, 7, 9, 11, 8, 3, 5]
LIMIT_B = [0, 1, 1, 0, 0, 9, 5, 1, 1, 5, 10, 0, 0]
LIMIT_LO = np.array([0.66, 0.0, 0.0, 0.0, 0.0, 0.14, 0.30, 0.45, 0.45, 0.80, 0.12, 0.25, 0.25])
LIMIT_HI = np.array([0.80, 9.0, 9.0, 9.0, 9.0, 0.60, 0.80, 0.96, 0.96, 1.25, 1.10, 0.90, 0.90])


def bend_range(a, b, lo_angle, hi_angle):
    ends = [np.sqrt(max(a * a + b * b - 2 * a * b * np.cos(x), 0.0)) for x in (lo_angle, hi_angle)]
    return min(ends), max(ends)


ARM = bend_range(np.linalg.norm(STAND[1] - STAND[3]), np.linalg.norm(STAND[3] - STAND[4]), 0.52, 3.05)
LEG = bend_range(np.linalg.norm(STAND[0] - STAND[7]), np.linalg.norm(STAND[7] - STAND[8]), 0.70, 3.11)
LIMIT_LO[[1, 2]], LIMIT_HI[[1, 2]] = ARM
LIMIT_LO[[3, 4]], LIMIT_HI[[3, 4]] = LEG
REST = np.array([np.linalg.norm(STAND[a] - STAND[b]) for a, b in zip(BONE_A, BONE_B)])
W = 1.0 / MASS
# Instants across a frame at which a blade is tested against a node.
SWEEP = 8


def distance_delta(pa, pb, wa, wb, rest):
    """xpbd_distance_delta with zero compliance."""
    delta = pb - pa
    dist = np.linalg.norm(delta)
    if wa + wb <= 1e-8 or dist <= 1e-6:
        return np.zeros(3)
    return delta * ((dist - rest) / (dist * (wa + wb)))


def friction_prev(p, prev, n, mu):
    disp = p - prev
    dn = n * (disp @ n)
    return p - (dn + (disp - dn) * (1.0 - mu))


def blade_impulse(p, v, radius, a, b, va, vb, restitution):
    ab = b - a
    s = np.clip((p - a) @ ab / max(ab @ ab, 1e-8), 0.0, 1.0)
    to_p = p - (a + ab * s)
    dist = np.linalg.norm(to_p)
    n = to_p / dist if dist > 1e-6 else np.array([0.0, 1.0, 0.0])
    closing = (va + (vb - va) * s - v) @ n
    if dist > radius + 0.03 or closing <= 0.0:
        return np.zeros(3), False
    return n * (closing * (1.0 + restitution) * 0.5), True


def stand(root, yaw):
    s, c = np.sin(yaw), np.cos(yaw)
    return root + np.stack([c * STAND[:, 0] + s * STAND[:, 2], STAND[:, 1], c * STAND[:, 2] - s * STAND[:, 0]], axis=1)


def solve(x, v, frame_dt):
    h = frame_dt / 8.0
    for _ in range(8):
        before = x.copy()
        v[:, 1] -= 9.81 * h
        x = x + v * h
        for _ in range(4):
            for b, (i, j) in enumerate(zip(BONE_A, BONE_B)):
                d = distance_delta(x[i], x[j], W[i], W[j], REST[b])
                x[i] += d * W[i]; x[j] -= d * W[j]
            for l, (i, j) in enumerate(zip(LIMIT_A, LIMIT_B)):
                span = np.linalg.norm(x[i] - x[j])
                allowed = np.clip(span, LIMIT_LO[l], LIMIT_HI[l])
                if allowed != span:
                    d = distance_delta(x[i], x[j], W[i], W[j], allowed)
                    x[i] += d * W[i]; x[j] -= d * W[j]
            for n in range(12):
                if x[n, 1] < RADIUS[n]:
                    x[n, 1] = RADIUS[n]
                    before[n] = friction_prev(x[n], before[n], np.array([0.0, 1.0, 0.0]), 0.6)
        v = (x - before) / h * 0.998
    return x, v


def attacker_pose(root, t):
    """Body 0 of smoke_ragdoll_body.wgsl: standing, with a sweeping blade."""
    x = stand(root, 0.0)
    beat = (t / 2.4) % 1.0 * 2.4
    smooth = lambda a, b, u: (lambda q: q * q * (3 - 2 * q))(np.clip((u - a) / (b - a), 0, 1))
    sweep = 1.5 - 2.7 * smooth(0.80, 1.05, beat) + 2.7 * smooth(1.6, 2.3, beat)
    x[6] = root + [0.30, 1.32, 0.38]
    x[11] = x[6] + [np.sin(sweep) * 0.90, 0.12, np.cos(sweep) * 0.90]
    return x


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--json")
    args = ap.parse_args()
    dt = 1.0 / 60.0
    report = {"rest_pose": {}, "shoved": {}, "struck_by_blade": {}}

    spans = np.array([np.linalg.norm(STAND[a] - STAND[b]) for a, b in zip(LIMIT_A, LIMIT_B)])
    slack = np.minimum(spans - LIMIT_LO, LIMIT_HI - spans)
    report["rest_pose"] = {"min_joint_slack_m": round(float(slack.min()), 4), "sword_m": round(float(REST[10]), 3),
                           "elbow_range_m": [round(float(a), 3) for a in ARM], "knee_range_m": [round(float(a), 3) for a in LEG]}
    assert slack.min() >= 0.0, "the standing pose violates a joint range"

    # 1. A body shoved at the chest: 5 m/s sideways, 1.5 m/s up.
    x, v = stand(np.zeros(3), 0.0), np.zeros((12, 3))
    v[1] += [5.0, 1.5, 0.0]
    worst_bone, worst_limit, top_speed, lowest = 0.0, 0.0, 0.0, 1.0
    for _ in range(int(4.0 / dt)):
        x, v = solve(x, v, dt)
        bones = np.array([np.linalg.norm(x[a] - x[b]) for a, b in zip(BONE_A, BONE_B)])
        spans = np.array([np.linalg.norm(x[a] - x[b]) for a, b in zip(LIMIT_A, LIMIT_B)])
        worst_bone = max(worst_bone, float(np.abs(bones / REST - 1.0).max()))
        worst_limit = max(worst_limit, float(np.maximum(LIMIT_LO - spans, spans - LIMIT_HI).max()))
        top_speed = max(top_speed, float(np.linalg.norm(v, axis=1).max()))
        lowest = min(lowest, float((x[:, 1] - RADIUS).min()))
    report["shoved"] = {"worst_bone_stretch": round(worst_bone, 4), "worst_joint_overrun_m": round(worst_limit, 4),
                        "top_speed_m_s": round(top_speed, 2), "deepest_below_ground_m": round(-min(lowest, 0.0), 5),
                        "final_speed_m_s": round(float(np.linalg.norm(v, axis=1).max()), 3),
                        "final_head_height_m": round(float(x[2, 1]), 3), "final_chest_height_m": round(float(x[1, 1]), 3)}
    assert np.isfinite(x).all() and top_speed < 20.0, "the solver blew up"
    assert worst_bone < 0.03 and worst_limit < 0.03, "constraints drift"
    assert x[1, 1] < 0.45 and np.linalg.norm(v, axis=1).max() < 0.6, "the body did not come to rest lying down"

    # 2. Body 1 stands in front of body 0, whose blade sweeps through it at 0.8 to 1.05 s.
    # The first sweep must wake it at any frame rate and phase: the blade is tested at
    # eight instants across each frame and the hardest contact counts, as in the shader.
    roots = [np.array([-0.2, 0.0, -0.9]), np.array([0.0, 0.0, 0.5])]
    report["struck_by_blade"] = {}
    for fps, phase in ((60.0, 0.0), (60.0, 0.008), (30.0, 0.0), (30.0, 0.017), (24.0, 0.011)):
        step = 1.0 / fps
        x, v, awake, woke_at, kick = stand(roots[1], np.pi), np.zeros((12, 3)), False, None, 0.0
        t = phase
        while t < 4.0:
            blade_now, blade_then = attacker_pose(roots[0], t), attacker_pose(roots[0], t - 1.0 / 60.0)
            bv = (blade_now - blade_then) * 60.0
            for n in range(11):
                best = np.zeros(3)
                for q in range(SWEEP):
                    back = step * q / SWEEP
                    dv, hit = blade_impulse(x[n], v[n], RADIUS[n], blade_now[6] - bv[6] * back, blade_now[11] - bv[11] * back, bv[6], bv[11], 0.3)
                    if hit and dv @ dv > best @ best:
                        best = dv
                if best @ best > 0.0 and (awake or np.linalg.norm(best) > 2.0):
                    if not awake:
                        woke_at = t
                    awake = True
                    v[n] += best
                    kick = max(kick, float(np.linalg.norm(best)))
            if awake:
                x, v = solve(x, v, step)
            t += step
        report["struck_by_blade"][f"{fps:g} fps, phase {phase}"] = {
            "woke_at_s": None if woke_at is None else round(woke_at, 3), "hardest_kick_m_s": round(kick, 2),
            "final_chest_height_m": round(float(x[1, 1]), 3), "final_speed_m_s": round(float(np.linalg.norm(v, axis=1).max()), 3)}
        assert woke_at is not None and 0.75 <= woke_at <= 1.15, f"the first sweep did not wake the body at {fps} fps, phase {phase}"
        assert np.isfinite(x).all() and x[1, 1] < 0.6, "the struck body did not go down"
    print(json.dumps(report, indent=1))
    if args.json:
        open(args.json, "w").write(json.dumps(report, indent=2) + "\n")
    print("ragdoll twin: ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
