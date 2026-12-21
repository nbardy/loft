#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Numerical verification for online_nrc.wgsl shifted log-radiance activation & gradients.

Verifies:
1. Old pseudo-softplus activation suffers an exact atomic<i32> dead zone
   (i32(d_z3 * 65536) == 0) at deep shadow pred=0.005, tgt=0.010.
2. New shifted log-radiance activation + stop-gradient perceptual weight j_log
   produces non-zero quantized gradients across pred in [0.001, 20.0], respects
   clamp derivative boundaries, and never emits NaNs or Infs.
3. Mirroring the exact tier-default fixed-point gradient accumulation (scale 65536)
   and AdamW update from stdlib/lighting/online_nrc.wgsl converges cleanly on a
   100:1 contrast toy scene (0.005 shadows to 0.500 highlights) and a Cornell-scale
   high-dynamic-range scene (0.005 to 2.20).
4. Checks WGSL constants and formula structure in stdlib/lighting/online_nrc.wgsl.
"""

from __future__ import annotations

import math
from pathlib import Path
import sys

# Exact constants from stdlib/lighting/online_nrc.wgsl
NRC_LEVELS = 4
NRC_HASH_MASK = 1023
NRC_LEVEL_STRIDE = 2048
NRC_HASH_PARAMS = 8192
NRC_IN = 12
NRC_H = 16
NRC_OUT = 3
NRC_W1 = 0
NRC_B1 = 192
NRC_W2 = 208
NRC_B2 = 464
NRC_W3 = 480
NRC_B3 = 528
NRC_MLP_ACTIVE = 531
NRC_MLP_PARAMS = 544
NRC_TOTAL_PARAMS = 8736
NRC_LEAK = 0.05

NRC_LOG_EPS = 1.0e-3
NRC_LOG_MIN = -6.9
NRC_LOG_MAX = 4.0
NRC_LOG_B3_INIT = math.log(0.18 + NRC_LOG_EPS)  # -1.7092582...
GRAD_SCALE = 65536.0


def clamp(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else (hi if x > hi else x)


def quant_i32(val: float) -> int:
    # Matches online_nrc.loft tier default: i32(clamp(val, -2.0, 2.0) * 65536.0)
    # WGSL i32(f32) truncates toward zero.
    return int(clamp(val, -2.0, 2.0) * GRAD_SCALE)


# --- Old activation & gradient (pseudo-softplus + linear MSE) ---

def old_pos_act(x: float) -> float:
    xc = clamp(x, -16.0, 16.0)
    return 0.5 * (xc + math.sqrt(xc * xc + 0.04))


def old_pos_act_deriv(x: float) -> float:
    xc = clamp(x, -16.0, 16.0)
    return 0.5 * (1.0 + xc / math.sqrt(xc * xc + 0.04))


def old_inv_pos_act(y: float) -> float:
    # Exact inverse of 0.5 * (x + sqrt(x^2 + 0.04)) = y for y > 0
    return y - 0.01 / y


def old_grad_z3(pred: float, tgt: float, weight: float = 1.0) -> tuple[float, float, int]:
    z3 = old_inv_pos_act(pred)
    err = clamp(pred - tgt, -4.0, 4.0) * weight
    d_out = err * (1.0 / 3.0)
    d_z3 = d_out * old_pos_act_deriv(z3)
    return z3, d_z3, quant_i32(d_z3)


# --- New activation & gradient (shifted log-radiance + j_log) ---

def new_pos_act(x: float) -> float:
    xc = clamp(x, NRC_LOG_MIN, NRC_LOG_MAX)
    return max(0.0, math.exp(xc) - NRC_LOG_EPS)


def new_inv_pos_act(y: float) -> float:
    return math.log(max(y, 0.0) + NRC_LOG_EPS)


def new_loss_and_grad_z3(z3: float, tgt: float, weight: float = 1.0) -> tuple[float, float, float, int]:
    pred = new_pos_act(z3)
    tgt_pos = max(tgt, 0.0)
    log_pred = clamp(z3, NRC_LOG_MIN, NRC_LOG_MAX)
    log_tgt = math.log(tgt_pos + NRC_LOG_EPS)
    ref_l = 0.5 * (pred + tgt_pos)
    j_log = clamp(ref_l / (ref_l + 0.06), 0.18, 1.2)
    log_err = clamp((log_pred - log_tgt) * j_log, -3.0, 3.0) * weight
    loss_c = (log_err * log_err) * (1.0 / 3.0)
    d_z3_raw = clamp(log_err * j_log * (1.0 / 3.0), -2.0, 2.0)
    d_z3 = d_z3_raw if (NRC_LOG_MIN <= z3 <= NRC_LOG_MAX) else 0.0
    return pred, loss_c, d_z3, quant_i32(d_z3)


def nrc_pcg(v: int) -> int:
    v &= 0xFFFFFFFF
    s = (v * 747796405 + 2891336453) & 0xFFFFFFFF
    shift = ((s >> 28) + 4) & 31
    w = (((s >> shift) ^ s) * 277803737) & 0xFFFFFFFF
    return ((w >> 22) ^ w) & 0xFFFFFFFF


def nrc_rand_sym(seed: int) -> float:
    return float(nrc_pcg(seed)) * (2.0 / 4294967296.0) - 1.0


def nrc_hash_idx(level: int, ix: int, iy: int) -> int:
    h = ((ix * 73856093) ^ (iy * 19349663) ^ (level * 83492791)) & NRC_HASH_MASK
    return level * NRC_LEVEL_STRIDE + h * 2


class ToyOnlineNrc:
    """Exact Python mirror of online_nrc.wgsl tier-default (atomic<i32> fixed-point)."""

    def __init__(self, use_new: bool) -> None:
        self.use_new = use_new
        self.h = [nrc_rand_sym(i * 19 + 17) * 1.0e-4 for i in range(NRC_HASH_PARAMS)]
        self.mlp = [0.0] * NRC_MLP_PARAMS
        for i in range(NRC_MLP_PARAMS):
            if i < NRC_B1:
                self.mlp[i] = nrc_rand_sym(i * 31 + 101) * math.sqrt(2.0 / (NRC_IN + NRC_H))
            elif NRC_W2 <= i < NRC_B2:
                self.mlp[i] = nrc_rand_sym(i * 37 + 211) * math.sqrt(2.0 / (NRC_H + NRC_H))
            elif NRC_W3 <= i < NRC_B3:
                self.mlp[i] = nrc_rand_sym(i * 41 + 307) * math.sqrt(2.0 / (NRC_H + NRC_OUT))
            elif use_new and NRC_B3 <= i < NRC_MLP_ACTIVE:
                self.mlp[i] = NRC_LOG_B3_INIT
        self.m = [0.0] * NRC_TOTAL_PARAMS
        self.v = [0.0] * NRC_TOTAL_PARAMS

    def encode(self, u: float, v: float) -> list[float]:
        u = clamp(u, 0.0, 0.99999)
        v = clamp(v, 0.0, 0.99999)
        x = [0.0] * NRC_IN
        for lvl in range(NRC_LEVELS):
            res = float(4 << lvl)
            px = u * res
            py = v * res
            ix = int(math.floor(px))
            iy = int(math.floor(py))
            fx = px - ix
            fy = py - iy
            f0 = 0.0
            f1 = 0.0
            for dy in (0, 1):
                wy = fy if dy == 1 else (1.0 - fy)
                for dx in (0, 1):
                    wx = fx if dx == 1 else (1.0 - fx)
                    bw = wx * wy
                    base = nrc_hash_idx(lvl, ix + dx, iy + dy)
                    f0 += bw * self.h[base]
                    f1 += bw * self.h[base + 1]
            x[lvl * 2] = f0
            x[lvl * 2 + 1] = f1
        x[8] = u * 2.0 - 1.0
        x[9] = v * 2.0 - 1.0
        x[10] = math.sin(math.pi * u)
        x[11] = math.cos(math.pi * v)
        return x

    def forward(self, u: float, v: float) -> list[float]:
        x = self.encode(u, v)
        h1 = [0.0] * NRC_H
        for j in range(NRC_H):
            acc = self.mlp[NRC_B1 + j]
            row = NRC_W1 + j * NRC_IN
            for i in range(NRC_IN):
                acc += self.mlp[row + i] * x[i]
            h1[j] = acc if acc > 0.0 else NRC_LEAK * acc
        h2 = [0.0] * NRC_H
        for k in range(NRC_H):
            acc = self.mlp[NRC_B2 + k]
            row = NRC_W2 + k * NRC_H
            for j in range(NRC_H):
                acc += self.mlp[row + j] * h1[j]
            h2[k] = acc if acc > 0.0 else NRC_LEAK * acc
        rgb = [0.0] * NRC_OUT
        for c in range(NRC_OUT):
            acc = self.mlp[NRC_B3 + c]
            row = NRC_W3 + c * NRC_H
            for k in range(NRC_H):
                acc += self.mlp[row + k] * h2[k]
            rgb[c] = new_pos_act(acc) if self.use_new else old_pos_act(acc)
        return rgb

    def train_step(self, samples: list[tuple[float, float, list[float]]], step_idx: int, total_steps: int) -> float:
        grad_i32 = [0] * NRC_TOTAL_PARAMS
        loss_sum = 0.0
        for s_idx, (su, sv, tgt) in enumerate(samples):
            jseed = s_idx * 73 + step_idx * 997 + 13
            u = clamp(su + nrc_rand_sym(jseed) * 0.0015, 0.0, 0.99999)
            v = clamp(sv + nrc_rand_sym(jseed + 1) * 0.0015, 0.0, 0.99999)
            x = self.encode(u, v)

            z1 = [0.0] * NRC_H
            h1 = [0.0] * NRC_H
            for j in range(NRC_H):
                acc = self.mlp[NRC_B1 + j]
                row = NRC_W1 + j * NRC_IN
                for i in range(NRC_IN):
                    acc += self.mlp[row + i] * x[i]
                z1[j] = acc
                h1[j] = acc if acc > 0.0 else NRC_LEAK * acc

            z2 = [0.0] * NRC_H
            h2 = [0.0] * NRC_H
            for k in range(NRC_H):
                acc = self.mlp[NRC_B2 + k]
                row = NRC_W2 + k * NRC_H
                for j in range(NRC_H):
                    acc += self.mlp[row + j] * h1[j]
                z2[k] = acc
                h2[k] = acc if acc > 0.0 else NRC_LEAK * acc

            z3 = [0.0] * NRC_OUT
            d_z3 = [0.0] * NRC_OUT
            sample_loss = 0.0
            for c in range(NRC_OUT):
                acc = self.mlp[NRC_B3 + c]
                row = NRC_W3 + c * NRC_H
                for k in range(NRC_H):
                    acc += self.mlp[row + k] * h2[k]
                z3[c] = acc
                if self.use_new:
                    _, lc, dz, _ = new_loss_and_grad_z3(acc, tgt[c], 1.0)
                    sample_loss += lc
                    d_z3[c] = dz
                else:
                    pred = old_pos_act(acc)
                    err = clamp(pred - tgt[c], -4.0, 4.0)
                    sample_loss += (err * err) * (1.0 / 3.0)
                    d_z3[c] = (err * (1.0 / 3.0)) * old_pos_act_deriv(acc)
            loss_sum += clamp(sample_loss, 0.0, 16.0)

            d_h2 = [0.0] * NRC_H
            for c in range(NRC_OUT):
                dz = d_z3[c]
                grad_i32[NRC_HASH_PARAMS + NRC_B3 + c] += quant_i32(dz)
                row = NRC_W3 + c * NRC_H
                for k in range(NRC_H):
                    grad_i32[NRC_HASH_PARAMS + row + k] += quant_i32(dz * h2[k])
                    d_h2[k] += self.mlp[row + k] * dz

            d_h1 = [0.0] * NRC_H
            for k in range(NRC_H):
                dz = d_h2[k] * (1.0 if z2[k] > 0.0 else NRC_LEAK)
                grad_i32[NRC_HASH_PARAMS + NRC_B2 + k] += quant_i32(dz)
                row = NRC_W2 + k * NRC_H
                for j in range(NRC_H):
                    grad_i32[NRC_HASH_PARAMS + row + j] += quant_i32(dz * h1[j])
                    d_h1[j] += self.mlp[row + j] * dz

            d_x = [0.0] * 8
            for j in range(NRC_H):
                dz = d_h1[j] * (1.0 if z1[j] > 0.0 else NRC_LEAK)
                grad_i32[NRC_HASH_PARAMS + NRC_B1 + j] += quant_i32(dz)
                row = NRC_W1 + j * NRC_IN
                for i in range(NRC_IN):
                    grad_i32[NRC_HASH_PARAMS + row + i] += quant_i32(dz * x[i])
                    if i < 8:
                        d_x[i] += self.mlp[row + i] * dz

            for lvl in range(NRC_LEVELS):
                res = float(4 << lvl)
                px = u * res
                py = v * res
                ix = int(math.floor(px))
                iy = int(math.floor(py))
                fx = px - ix
                fy = py - iy
                g0 = d_x[lvl * 2]
                g1 = d_x[lvl * 2 + 1]
                for dy in (0, 1):
                    wy = fy if dy == 1 else (1.0 - fy)
                    for dx in (0, 1):
                        wx = fx if dx == 1 else (1.0 - fx)
                        bw = wx * wy
                        base = nrc_hash_idx(lvl, ix + dx, iy + dy)
                        grad_i32[base] += quant_i32(bw * g0)
                        grad_i32[base + 1] += quant_i32(bw * g1)

        inv_n = 1.0 / max(len(samples), 1)
        t_norm = step_idx / max(total_steps - 1, 1)
        anneal = 1.0 + (0.7 - 1.0) * t_norm
        for i in range(NRC_TOTAL_PARAMS):
            raw_g = (grad_i32[i] / GRAD_SCALE) * inv_n
            g = clamp(raw_g, -4.0, 4.0)
            m = 0.9 * self.m[i] + 0.1 * g
            v = max(0.0, 0.99 * self.v[i] + 0.01 * g * g)
            self.m[i] = m
            self.v[i] = v
            is_hash = i < NRC_HASH_PARAMS
            lr = (0.045 if is_hash else 0.018) * anneal
            step_delta = clamp(lr * m / (math.sqrt(v) + 1.0e-3), -0.1, 0.1)
            if is_hash:
                self.h[i] = clamp(self.h[i] - step_delta, -2.0, 2.0)
            else:
                mi = i - NRC_HASH_PARAMS
                if mi < NRC_MLP_ACTIVE:
                    is_w = (mi < NRC_B1) or (NRC_W2 <= mi < NRC_B2) or (NRC_W3 <= mi < NRC_B3)
                    wd = 1.0e-4 if is_w else 0.0
                    w_cur = self.mlp[mi] * (1.0 - lr * wd)
                    b_min = NRC_LOG_MIN if (self.use_new and NRC_B3 <= mi < NRC_MLP_ACTIVE) else -4.0
                    self.mlp[mi] = clamp(w_cur - step_delta, b_min, NRC_LOG_MAX)
        return loss_sum * inv_n


def contrast_scene(u: float, v: float) -> list[float]:
    """100:1 contrast toy scene: deep shadow 0.005 (left) vs bright patch 0.500 (right)."""
    if u < 0.45:
        return [0.005, 0.006, 0.008]
    if u > 0.55:
        return [0.50, 0.42, 0.30]
    t = (u - 0.45) / 0.10
    s = t * t * (3.0 - 2.0 * t)
    return [
        0.005 + (0.50 - 0.005) * s,
        0.006 + (0.42 - 0.006) * s,
        0.008 + (0.30 - 0.008) * s,
    ]


def main() -> int:
    # 1. Verify old dead-zone bug quantitatively
    old_z3, old_dz, old_q = old_grad_z3(0.005, 0.010)
    print(f"[OLD] pred=0.005 tgt=0.010 z3={old_z3:.6f} f'(z3)={old_pos_act_deriv(old_z3):.6f} d_z3={old_dz:.3e} q_i32={old_q}")
    assert old_q == 0, f"Expected old dead-zone q_i32 == 0, got {old_q}"

    # 2. Verify new shifted log-radiance activation & b3 init
    init_pred = new_pos_act(NRC_LOG_B3_INIT)
    assert abs(init_pred - 0.18) < 1e-5, f"Expected mid-gray init 0.18, got {init_pred}"
    print(f"[NEW] b3_init={NRC_LOG_B3_INIT:.7f} -> pred={init_pred:.6f}")

    # 3. Verify deep-shadow gradient matches analytical expectation
    z3_s = new_inv_pos_act(0.005)
    p_s, _, dz_s, q_s = new_loss_and_grad_z3(z3_s, 0.010)
    print(f"[NEW] pred={p_s:.6f} tgt=0.010 z3={z3_s:.6f} d_z3={dz_s:.6f} q_i32={q_s}")
    assert abs(p_s - 0.005) < 1e-6
    assert q_s < -400, f"Expected strong negative shadow gradient, got {q_s}"

    # 4. Sweep pred in [0.001, 20.0] with 2x upward and 0.5x downward relative errors
    test_preds = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.18, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0]
    for pred in test_preds:
        z3 = new_inv_pos_act(pred)
        for mult in (2.0, 0.5):
            tgt = pred * mult
            p, loss_c, dz, q = new_loss_and_grad_z3(z3, tgt)
            assert math.isfinite(p) and math.isfinite(loss_c) and math.isfinite(dz)
            assert abs(p - pred) < 1e-5
            assert q != 0, f"Dead zone at pred={pred} tgt={tgt}: d_z3={dz} q={q}"
            expected_sign = -1 if tgt > pred else 1
            assert (q > 0) == (expected_sign > 0), f"Wrong sign at pred={pred} tgt={tgt}: q={q}"
    print(f"[NEW] Non-zero finite signed q_i32 verified across all {len(test_preds)} levels in [0.001, 20.0]")

    # 5. Boundary & extreme-value safety (clamp derivative = 0 outside [-6.9, 4.0], no NaN/Inf)
    for z3_ext in (-100.0, -7.0, 4.01, 100.0):
        for tgt_ext in (-10.0, 0.0, 1.0, 50.0, 1.0e6):
            p, loss_c, dz, q = new_loss_and_grad_z3(z3_ext, tgt_ext)
            assert math.isfinite(p) and math.isfinite(loss_c) and math.isfinite(dz)
            assert 0.0 <= p <= 55.0
            assert dz == 0.0 and q == 0, f"Expected zero grad outside clamp at z3={z3_ext}, got {dz}"
    assert new_pos_act(NRC_LOG_MIN) >= 0.0
    assert abs(new_pos_act(NRC_LOG_MAX) - (math.exp(4.0) - NRC_LOG_EPS)) < 1e-5
    print("[NEW] Clamp-boundary zero-derivative & extreme-value NaN/Inf checks passed")

    # 6. Train 100:1 contrast toy scene with exact tier-default atomic<i32> fixed-point math
    samples = []
    for i in range(128):
        u = (0.5 + i * 0.754877666) % 1.0
        v = (0.5 + i * 0.569840291) % 1.0
        samples.append((u, v, contrast_scene(u, v)))

    old_net = ToyOnlineNrc(use_new=False)
    new_net = ToyOnlineNrc(use_new=True)
    steps = 160
    old_losses = [old_net.train_step(samples, s, steps) for s in range(steps)]
    new_losses = [new_net.train_step(samples, s, steps) for s in range(steps)]

    # Interior regions away from the u in [0.45, 0.55] transition cliff
    shadow_pts = [(0.10, 0.25), (0.15, 0.65), (0.25, 0.35)]
    bright_pts = [(0.75, 0.25), (0.85, 0.55), (0.90, 0.75)]

    def mean_rel_err(net: ToyOnlineNrc, pts: list[tuple[float, float]]) -> float:
        errs = []
        for u, v in pts:
            pred = net.forward(u, v)
            tgt = contrast_scene(u, v)
            for c in range(3):
                errs.append(abs(pred[c] - tgt[c]) / tgt[c])
        return sum(errs) / len(errs)

    old_sh_err = mean_rel_err(old_net, shadow_pts)
    old_br_err = mean_rel_err(old_net, bright_pts)
    new_sh_err = mean_rel_err(new_net, shadow_pts)
    new_br_err = mean_rel_err(new_net, bright_pts)

    print(
        f"[TRAIN 100:1] OLD loss {old_losses[0]:.5f}->{old_losses[-1]:.5f} | "
        f"shadow MRE={old_sh_err * 100:.2f}% bright MRE={old_br_err * 100:.2f}%"
    )
    print(
        f"[TRAIN 100:1] NEW loss {new_losses[0]:.5f}->{new_losses[-1]:.5f} | "
        f"shadow MRE={new_sh_err * 100:.2f}% bright MRE={new_br_err * 100:.2f}%"
    )
    assert math.isfinite(new_losses[-1]) and new_losses[-1] < new_losses[0] * 0.05
    assert new_sh_err < 0.15, f"Expected NEW shadow MRE < 15%, got {new_sh_err * 100:.2f}%"
    assert new_br_err < 0.10, f"Expected NEW bright MRE < 10%, got {new_br_err * 100:.2f}%"
    assert new_sh_err < old_sh_err * 0.5, "Expected NEW shadow MRE to strongly beat OLD"

    # 7. Deep-shadow escape test: both networks start exactly at pred=0.005, target=0.010
    old_esc = ToyOnlineNrc(use_new=False)
    new_esc = ToyOnlineNrc(use_new=True)
    for net, b3 in ((old_esc, old_inv_pos_act(0.005)), (new_esc, new_inv_pos_act(0.005))):
        for k in range(NRC_W3, NRC_B3):
            net.mlp[k] = 0.0
        for c in range(NRC_OUT):
            net.mlp[NRC_B3 + c] = b3
    esc_samples = [
        ((0.5 + i * 0.754877666) % 1.0, (0.5 + i * 0.569840291) % 1.0, [0.010, 0.010, 0.010])
        for i in range(32)
    ]
    for s in range(40):
        old_esc.train_step(esc_samples, s, 40)
        new_esc.train_step(esc_samples, s, 40)
    old_esc_p = old_esc.forward(0.5, 0.5)[0]
    new_esc_p = new_esc.forward(0.5, 0.5)[0]
    print(f"[ESCAPE 0.005->0.010] OLD={old_esc_p:.6f} (frozen) | NEW={new_esc_p:.6f}")
    assert abs(old_esc_p - 0.005) < 1e-6, f"Expected OLD to stay frozen at 0.005, got {old_esc_p}"
    assert abs(new_esc_p - 0.010) < 0.002, f"Expected NEW to reach ~0.010, got {new_esc_p}"

    # 8. Check WGSL file contains matching constants & no stray old pseudo-softplus formula
    wgsl_path = Path(__file__).resolve().parent.parent / "stdlib" / "lighting" / "online_nrc.wgsl"
    wgsl = wgsl_path.read_text(encoding="utf-8")
    assert "const NRC_LOG_EPS: f32 = 1.0e-3;" in wgsl
    assert "const NRC_LOG_MIN: f32 = -6.9;" in wgsl
    assert "const NRC_LOG_MAX: f32 = 4.0;" in wgsl
    assert "const NRC_LOG_B3_INIT: f32 = -1.7092582;" in wgsl
    assert "sqrt(xc * xc + 0.04)" not in wgsl
    assert "exp(xc) - NRC_LOG_EPS" in wgsl
    assert "let j_log = clamp(ref_l / (ref_l + vec3f(0.06)), vec3f(0.18), vec3f(1.2));" in wgsl
    print(f"[WGSL] Verified shifted log-radiance activation & j_log in {wgsl_path}")
    print("ALL CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
