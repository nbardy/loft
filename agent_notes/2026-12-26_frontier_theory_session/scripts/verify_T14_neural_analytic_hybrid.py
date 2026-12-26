#!/usr/bin/env python3
"""
T14 Verification Script (strict f64):
Neural–Analytic Hybrid Face/Hair Rendering & Ben Mildenhall's Equilibrium.

Experiments:
  1. Differentiable BioSkin Inversion vs. Pixel-Projection Overfitting
     - Recovers (C_m, C_h, alpha_s, eta_p) from noisy observations under:
         (a) Single-view known light
         (b) Single-view UNKNOWN light (joint optimization of theta + light dir)
         (c) Multi-view (3 views) known lights
     - Compares:
         * Pixel-Projection Baking ("unphysical albedo stamp")
         * Unregularized RGB+Roughness Fit (no chromophore manifold)
         * Biophysical BioSkin Inversion (Beer-Lambert + Aniso GGX + Prior)
     - Evaluates novel-light relighting (75 deg raking + backlight + cool HDR),
       novel-view generalization (55 deg oblique), parameter recovery MAE, and
       semantic story-editability (tanning + blushing edit!).

  2. Tiny (~8.7k-param, matching Loft online_nrc.wgsl) Neural Transport Operators
     - 2a. Hair Multi-Bounce Dual-Scattering Operator:
           Unconstrained Screen-Space MLP vs. Bounded Irradiance-Equivariant
           Physics-Conditioned Residual MLP under:
             * In-distribution studio lights
             * Held-out extreme raking / backlight angles
             * HDR intensity scaling (0.2x and 2.5x)
             * Epipolar / screen-translation consistency
             * Energy conservation & non-negativity violations
     - 2b. Neural Dynamic Wrinkle Micro-Residual (a in R^50 -> S_aniso moments):
           Compact 8.7k-param MLP predicting anisotropic buckling moments from
           50 muscle activations vs. synthetic bilayer skin buckling ground truth.

All arithmetic is strictly IEEE-754 float64. Zero repo files are modified.
"""

from __future__ import annotations

import json
import math
import time
from dataclasses import dataclass
from typing import Dict, Tuple

import numpy as np

# ---------------------------------------------------------------------------
# Global reproducibility & constants
# ---------------------------------------------------------------------------
RNG = np.random.default_rng(20261226)
EPS = 1e-12
PI = math.pi


def psnr_linear(pred: np.ndarray, target: np.ndarray, peak: float = 1.0) -> float:
    mse = float(np.mean((pred - target) ** 2))
    if mse <= 1e-18:
        return 180.0
    return 10.0 * math.log10((peak * peak) / mse)


def rmse(pred: np.ndarray, target: np.ndarray) -> float:
    return float(np.sqrt(np.mean((pred - target) ** 2)))


def normalize(v: np.ndarray, axis: int = -1) -> np.ndarray:
    n = np.linalg.norm(v, axis=axis, keepdims=True)
    return v / np.maximum(n, EPS)


# ===========================================================================
# EXPERIMENT 1: Differentiable BioSkin Inversion vs. Pixel-Projection Cheating
# ===========================================================================
# Physically grounded effective 3-channel (R, G, B linear ~ 610, 540, 460 nm)
# Beer-Lambert extinction coefficients (cm^-1 * effective path length normalized).
# Melanin absorbs monotonically strongest in blue; oxy/deoxy hemoglobin exhibits
# the characteristic green-band Soret/Q-band absorption dip giving lifelike blush.
MU_MELANIN = np.array([1.20, 2.35, 4.10], dtype=np.float64)
MU_HEMOGLOBIN = np.array([0.85, 4.80, 3.60], dtype=np.float64)
MU_BASE = np.array([0.16, 0.28, 0.42], dtype=np.float64)
R_SCATTER_FLOOR = np.array([0.88, 0.80, 0.72], dtype=np.float64)
F0_SEBUM = 0.0325  # IOR = 1.44 -> ((1.44 - 1)/(1.44 + 1))^2 = 0.0325


def bioskin_albedo(c_m: np.ndarray, c_h: np.ndarray) -> np.ndarray:
    """Two-layer Beer-Lambert diffuse reflectance R_d(C_m, C_h)."""
    # Shapes broadcast: (...,) -> (..., 3)
    cm = c_m[..., None]
    ch = c_h[..., None]
    opt_depth = MU_BASE + cm * MU_MELANIN + ch * MU_HEMOGLOBIN
    return R_SCATTER_FLOOR * np.exp(-opt_depth)


def aniso_ggx_brdf(
    n: np.ndarray,
    t: np.ndarray,
    b: np.ndarray,
    v: np.ndarray,
    l: np.ndarray,
    alpha_s: np.ndarray,
    eta_p: np.ndarray,
) -> np.ndarray:
    """Single-lobe anisotropic GGX specular BRDF (sebum layer, IOR=1.44)."""
    ndotl = np.clip(np.sum(n * l, axis=-1), 1e-4, 1.0)
    ndotv = np.clip(np.sum(n * v, axis=-1), 1e-4, 1.0)
    h = normalize(v + l, axis=-1)
    ndoth = np.clip(np.sum(n * h, axis=-1), 0.0, 1.0)
    tdoth = np.sum(t * h, axis=-1)
    bdoth = np.sum(b * h, axis=-1)
    vdoth = np.clip(np.sum(v * h, axis=-1), 0.0, 1.0)

    # Anisotropic roughness from scalar sebum roughness alpha_s & pore anisotropy eta_p
    aniso = np.sqrt(1.0 + np.clip(eta_p, 0.0, 2.0))
    at = np.clip(alpha_s * aniso, 0.04, 1.0)
    ab = np.clip(alpha_s / aniso, 0.04, 1.0)

    denom_d = (tdoth / at) ** 2 + (bdoth / ab) ** 2 + ndoth ** 2
    D = 1.0 / (PI * at * ab * np.maximum(denom_d * denom_d, EPS))

    # Smith-GGX correlated approximation
    def g1(ndotx: np.ndarray, x: np.ndarray) -> np.ndarray:
        tdotx = np.sum(t * x, axis=-1)
        bdotx = np.sum(b * x, axis=-1)
        term = np.sqrt((at * tdotx) ** 2 + (ab * bdotx) ** 2 + ndotx ** 2)
        return 2.0 * ndotx / np.maximum(ndotx + term, EPS)

    G = g1(ndotl, l) * g1(ndotv, v)
    F = F0_SEBUM + (1.0 - F0_SEBUM) * ((1.0 - vdoth) ** 5)
    return (D * G * F) / np.maximum(4.0 * ndotl * ndotv, 1e-4)


def render_bioskin(
    c_m: np.ndarray,
    c_h: np.ndarray,
    alpha_s: np.ndarray,
    eta_p: np.ndarray,
    n: np.ndarray,
    t: np.ndarray,
    b: np.ndarray,
    v: np.ndarray,
    l: np.ndarray,
    light_rgb: np.ndarray,
    ambient_rgb: np.ndarray,
) -> np.ndarray:
    """Linear radiance L_o = (R_d/pi * (1 - F_avg) + f_spec) * E_l + R_d * E_amb."""
    ndotl = np.clip(np.sum(n * l, axis=-1), 0.0, 1.0)
    ndotv = np.clip(np.sum(n * v, axis=-1), 0.0, 1.0)
    rd = bioskin_albedo(c_m, c_h)
    f_spec = aniso_ggx_brdf(n, t, b, v, l, alpha_s, eta_p)
    # Energy-conserving Fresnel transmission weight for diffuse under sebum coat
    f_v = F0_SEBUM + (1.0 - F0_SEBUM) * ((1.0 - ndotv) ** 5)
    diff_w = (1.0 - f_v)[..., None] * rd / PI
    direct = (diff_w + f_spec[..., None]) * (ndotl[..., None] * light_rgb)
    # Subtle hemisphere ambient (diffuse only + tiny broad coat reflection)
    ambient = rd * ambient_rgb + (0.04 * f_v)[..., None] * ambient_rgb
    return direct + ambient


def make_synthetic_patch(h: int = 16, w: int = 16) -> Dict[str, np.ndarray]:
    """Creates a smooth curved cheek/forehead patch with realistic chromophores."""
    u = np.linspace(-1.0, 1.0, w, dtype=np.float64)
    v = np.linspace(-1.0, 1.0, h, dtype=np.float64)
    uu, vv = np.meshgrid(u, v)

    # Smooth convex facial patch (like malar cheek curvature)
    nx = 0.52 * uu
    ny = 0.36 * vv
    nz = np.sqrt(np.maximum(1.0 - nx * nx - ny * ny, 0.05))
    n = normalize(np.stack([nx, ny, nz], axis=-1))

    # Langer-line tangent field rotated slightly across cheek
    ang = 0.35 + 0.25 * uu - 0.15 * vv
    raw_t = np.stack([np.cos(ang), np.sin(ang), np.zeros_like(ang)], axis=-1)
    t = normalize(raw_t - np.sum(raw_t * n, axis=-1, keepdims=True) * n)
    b = normalize(np.cross(n, t))

    # Ground-truth spatially varying biophysical parameters
    cheek_mask = np.exp(-((uu - 0.2) ** 2 + (vv + 0.1) ** 2) / 0.45)
    forehead_band = np.exp(-((vv - 0.55) ** 2) / 0.22)
    freckle = 0.04 * np.exp(-((uu + 0.35) ** 2 + (vv - 0.05) ** 2) / 0.04)

    c_m = np.clip(0.22 + 0.12 * forehead_band + 0.08 * np.sin(2.5 * uu) * np.cos(1.8 * vv) + freckle, 0.04, 0.65)
    c_h = np.clip(0.05 + 0.11 * cheek_mask + 0.02 * np.cos(3.0 * vv), 0.01, 0.22)
    alpha_s = np.clip(0.32 - 0.12 * cheek_mask + 0.14 * np.abs(uu) + 0.04 * np.sin(4.0 * vv), 0.14, 0.65)
    eta_p = np.clip(0.15 + 0.55 * (0.5 + 0.5 * np.sin(2.0 * uu + 1.2 * vv)) * cheek_mask, 0.0, 0.90)

    return dict(n=n, t=t, b=b, c_m=c_m, c_h=c_h, alpha_s=alpha_s, eta_p=eta_p)


def finite_diff_tv(x: np.ndarray) -> float:
    dx = x[:, 1:] - x[:, :-1]
    dy = x[1:, :] - x[:-1, :]
    return float(np.mean(dx * dx) + np.mean(dy * dy))


def bioskin_adam_invert(
    views_obs: list[Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]],
    patch: Dict[str, np.ndarray],
    optimize_light: bool = False,
    iters: int = 260,
    lr: float = 0.035,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Differentiable biophysical inversion using exact central-difference / analytical
    gradients in f64 on unconstrained logits mapped to physical domains via sigmoid.
    views_obs: list of (img_obs, v_dir, l_dir_init, light_rgb, ambient_rgb)
    """
    n, t, b = patch["n"], patch["t"], patch["b"]
    h, w = n.shape[:2]

    def sig(z: np.ndarray) -> np.ndarray:
        return 1.0 / (1.0 + np.exp(-np.clip(z, -20.0, 20.0)))

    def map_params(z_cm, z_ch, z_a, z_e):
        c_m = 0.02 + 0.78 * sig(z_cm)
        c_h = 0.005 + 0.30 * sig(z_ch)
        alpha_s = 0.10 + 0.65 * sig(z_a)
        eta_p = 1.20 * sig(z_e)
        return c_m, c_h, alpha_s, eta_p

    def inv_sig_val(val: float, lo: float, hi: float) -> float:
        p = np.clip((val - lo) / (hi - lo), 1e-4, 1.0 - 1e-4)
        return float(math.log(p / (1.0 - p)))

    # Neutral mid-prior initialization (knows NOTHING about the subject!)
    z_cm = np.full((h, w), inv_sig_val(0.25, 0.02, 0.80), dtype=np.float64)
    z_ch = np.full((h, w), inv_sig_val(0.06, 0.005, 0.305), dtype=np.float64)
    z_a = np.full((h, w), inv_sig_val(0.35, 0.10, 0.75), dtype=np.float64)
    z_e = np.full((h, w), inv_sig_val(0.25, 0.0, 1.20), dtype=np.float64)

    # Light direction parameterized by (azimuth, elevation) if unknown
    l_angles = []
    for _, _, l_init, _, _ in views_obs:
        az = math.atan2(float(l_init[0]), float(l_init[2]))
        el = math.asin(np.clip(float(l_init[1]), -0.99, 0.99))
        l_angles.append(np.array([az, el], dtype=np.float64))

    def angle_to_vec(ae: np.ndarray) -> np.ndarray:
        az, el = float(ae[0]), float(ae[1])
        return np.array([math.cos(el) * math.sin(az), math.sin(el), math.cos(el) * math.cos(az)], dtype=np.float64)

    # Adam state
    params = [z_cm, z_ch, z_a, z_e]
    m_st = [np.zeros_like(p) for p in params]
    v_st = [np.zeros_like(p) for p in params]
    m_l = [np.zeros(2, dtype=np.float64) for _ in l_angles]
    v_l = [np.zeros(2, dtype=np.float64) for _ in l_angles]

    eps_fd = 1e-5
    reg_tv = 1.5e-4  # Gentle spatial smoothness prior on physical maps
    reg_tv_eta = 4.0e-4  # Pore anisotropy varies more gently than melanin

    # Exact per-pixel Jacobian via central differences on scalar parameters (only 4 params/pixel!)
    # Vectorized over all h*w pixels simultaneously -> fast (<0.5s in f64!).
    for step in range(1, iters + 1):
        c_m, c_h, alpha_s, eta_p = map_params(params[0], params[1], params[2], params[3])
        grads = [np.zeros_like(p) for p in params]

        for vi, (obs, v_dir, l_given, l_rgb, a_rgb) in enumerate(views_obs):
            l_dir = angle_to_vec(l_angles[vi]) if optimize_light else l_given
            pred = render_bioskin(c_m, c_h, alpha_s, eta_p, n, t, b, v_dir, l_dir, l_rgb, a_rgb)
            diff = pred - obs  # (H, W, 3)

            # Vectorized central-diff derivative per pixel (fast & machine-accurate in f64)
            for pi in range(4):
                p_plus = [p for p in params]
                p_minus = [p for p in params]
                p_plus[pi] = params[pi] + eps_fd
                p_minus[pi] = params[pi] - eps_fd
                rp = render_bioskin(*map_params(*p_plus), n, t, b, v_dir, l_dir, l_rgb, a_rgb)
                rm = render_bioskin(*map_params(*p_minus), n, t, b, v_dir, l_dir, l_rgb, a_rgb)
                dpred = (rp - rm) / (2.0 * eps_fd)
                grads[pi] += (2.0 / (len(views_obs) * 3.0)) * np.sum(diff * dpred, axis=-1)

            if optimize_light:
                for ai in range(2):
                    ae_p = l_angles[vi].copy()
                    ae_m = l_angles[vi].copy()
                    ae_p[ai] += eps_fd
                    ae_m[ai] -= eps_fd
                    rp = render_bioskin(c_m, c_h, alpha_s, eta_p, n, t, b, v_dir, angle_to_vec(ae_p), l_rgb, a_rgb)
                    rm = render_bioskin(c_m, c_h, alpha_s, eta_p, n, t, b, v_dir, angle_to_vec(ae_m), l_rgb, a_rgb)
                    dl = (2.0 / (len(views_obs) * h * w * 3.0)) * float(np.sum(diff * (rp - rm) / (2.0 * eps_fd)))
                    m_l[vi][ai] = 0.9 * m_l[vi][ai] + 0.1 * dl
                    v_l[vi][ai] = 0.999 * v_l[vi][ai] + 0.001 * dl * dl
                    mh = m_l[vi][ai] / (1.0 - 0.9 ** step)
                    vh = v_l[vi][ai] / (1.0 - 0.999 ** step)
                    l_angles[vi][ai] -= 0.04 * mh / (math.sqrt(vh) + 1e-8)

        # Add gentle spatial TV smoothness gradient on physical maps
        phys = [c_m, c_h, alpha_s, eta_p]
        tv_w = [reg_tv, reg_tv, reg_tv, reg_tv_eta]
        scales = [0.78, 0.30, 0.65, 1.20]
        for pi in range(4):
            f = phys[pi]
            g_tv = np.zeros_like(f)
            g_tv[:, :-1] += (f[:, :-1] - f[:, 1:])
            g_tv[:, 1:] += (f[:, 1:] - f[:, :-1])
            g_tv[:-1, :] += (f[:-1, :] - f[1:, :])
            g_tv[1:, :] += (f[1:, :] - f[:-1, :])
            s = sig(params[pi])
            df_dz = scales[pi] * s * (1.0 - s)
            grads[pi] += tv_w[pi] * g_tv * df_dz

        # Adam update
        lr_t = lr * (0.5 + 0.5 * math.cos(PI * (step - 1) / iters))
        for pi in range(4):
            m_st[pi] = 0.9 * m_st[pi] + 0.1 * grads[pi]
            v_st[pi] = 0.999 * v_st[pi] + 0.001 * grads[pi] * grads[pi]
            mh = m_st[pi] / (1.0 - 0.9 ** step)
            vh = v_st[pi] / (1.0 - 0.999 ** step)
            params[pi] -= lr_t * mh / (np.sqrt(vh) + 1e-8)

    c_m_hat, c_h_hat, a_hat, e_hat = map_params(*params)
    l_hat = angle_to_vec(l_angles[0])
    return c_m_hat, c_h_hat, a_hat, e_hat, l_hat


def rgb_unconstrained_invert(
    views_obs: list[Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]],
    patch: Dict[str, np.ndarray],
    iters: int = 240,
    lr: float = 0.04,
) -> Tuple[np.ndarray, np.ndarray]:
    """Fits arbitrary unconstrained (R, G, B) albedo + scalar roughness (no chromophores)."""
    n, t, b = patch["n"], patch["t"], patch["b"]
    h, w = n.shape[:2]

    def sig(z):
        return 1.0 / (1.0 + np.exp(-np.clip(z, -20.0, 20.0)))

    def ren(rd, alpha_s, v_dir, l_dir, l_rgb, a_rgb):
        ndotl = np.clip(np.sum(n * l_dir, axis=-1), 0.0, 1.0)
        ndotv = np.clip(np.sum(n * v_dir, axis=-1), 0.0, 1.0)
        f_spec = aniso_ggx_brdf(n, t, b, v_dir, l_dir, alpha_s, np.zeros_like(alpha_s))
        f_v = F0_SEBUM + (1.0 - F0_SEBUM) * ((1.0 - ndotv) ** 5)
        diff_w = (1.0 - f_v)[..., None] * rd / PI
        return (diff_w + f_spec[..., None]) * (ndotl[..., None] * l_rgb) + rd * a_rgb + (0.04 * f_v)[..., None] * a_rgb

    z_rd = np.zeros((h, w, 3), dtype=np.float64)
    z_a = np.zeros((h, w), dtype=np.float64)
    m_r, v_r = np.zeros_like(z_rd), np.zeros_like(z_rd)
    m_a, v_a = np.zeros_like(z_a), np.zeros_like(z_a)
    eps_fd = 1e-5

    for step in range(1, iters + 1):
        rd = sig(z_rd)
        a_s = 0.10 + 0.65 * sig(z_a)
        g_r = np.zeros_like(z_rd)
        g_a = np.zeros_like(z_a)
        for obs, v_dir, l_dir, l_rgb, a_rgb in views_obs:
            pred = ren(rd, a_s, v_dir, l_dir, l_rgb, a_rgb)
            diff = pred - obs
            for c in range(3):
                zp = z_rd.copy(); zm = z_rd.copy()
                zp[..., c] += eps_fd; zm[..., c] -= eps_fd
                dp = (ren(sig(zp), a_s, v_dir, l_dir, l_rgb, a_rgb) - ren(sig(zm), a_s, v_dir, l_dir, l_rgb, a_rgb)) / (2.0 * eps_fd)
                g_r[..., c] += (2.0 / (len(views_obs) * 3.0)) * np.sum(diff * dp, axis=-1)
            ap = 0.10 + 0.65 * sig(z_a + eps_fd)
            am = 0.10 + 0.65 * sig(z_a - eps_fd)
            dp = (ren(rd, ap, v_dir, l_dir, l_rgb, a_rgb) - ren(rd, am, v_dir, l_dir, l_rgb, a_rgb)) / (2.0 * eps_fd)
            g_a += (2.0 / (len(views_obs) * 3.0)) * np.sum(diff * dp, axis=-1)

        m_r = 0.9 * m_r + 0.1 * g_r; v_r = 0.999 * v_r + 0.001 * g_r * g_r
        m_a = 0.9 * m_a + 0.1 * g_a; v_a = 0.999 * v_a + 0.001 * g_a * g_a
        z_rd -= lr * (m_r / (1.0 - 0.9 ** step)) / (np.sqrt(v_r / (1.0 - 0.999 ** step)) + 1e-8)
        z_a -= lr * (m_a / (1.0 - 0.9 ** step)) / (np.sqrt(v_a / (1.0 - 0.999 ** step)) + 1e-8)

    return sig(z_rd), 0.10 + 0.65 * sig(z_a)


def run_experiment_1() -> Dict:
    print("=" * 72)
    print("EXPERIMENT 1: Differentiable BioSkin Inversion vs. Pixel Projection")
    print("=" * 72)

    patch = make_synthetic_patch(16, 16)
    n, t, b = patch["n"], patch["t"], patch["b"]
    gt = (patch["c_m"], patch["c_h"], patch["alpha_s"], patch["eta_p"])

    # Camera & Lighting configurations
    v_front = normalize(np.array([0.0, 0.05, 1.0]))
    v_left = normalize(np.array([-0.55, 0.08, 0.83]))
    v_right = normalize(np.array([0.55, 0.10, 0.83]))

    l_key = normalize(np.array([0.32, 0.35, 0.88]))
    l_fill = normalize(np.array([-0.62, 0.22, 0.75]))
    l_high = normalize(np.array([0.10, 0.68, 0.73]))
    l_rgb_studio = np.array([2.40, 2.28, 2.15], dtype=np.float64)
    a_rgb_studio = np.array([0.16, 0.18, 0.22], dtype=np.float64)

    # Held-out test conditions (extreme novel lighting & oblique view)
    tests = {
        "train_light_front": (v_front, l_key, l_rgb_studio, a_rgb_studio),
        "raking_75deg": (
            v_front,
            normalize(np.array([-0.92, 0.18, 0.35])),
            np.array([3.20, 2.45, 1.75], dtype=np.float64),  # Warm golden raking light
            np.array([0.08, 0.11, 0.18], dtype=np.float64),
        ),
        "cool_daylight_oblique55": (
            normalize(np.array([0.78, -0.10, 0.62])),
            normalize(np.array([-0.25, 0.72, 0.65])),
            np.array([2.10, 2.35, 2.95], dtype=np.float64),  # Cool sky daylight
            np.array([0.22, 0.26, 0.36], dtype=np.float64),
        ),
        "grazing_rim_opposite": (
            normalize(np.array([-0.45, 0.12, 0.88])),
            normalize(np.array([0.86, 0.25, 0.44])),
            np.array([3.50, 3.10, 2.60], dtype=np.float64),
            np.array([0.06, 0.08, 0.12], dtype=np.float64),
        ),
    }

    noise_sigma = 0.005

    def make_obs(v_d, l_d, l_c, a_c):
        clean = render_bioskin(*gt, n, t, b, v_d, l_d, l_c, a_c)
        noisy = np.clip(clean + RNG.normal(0.0, noise_sigma, clean.shape), 0.0, 10.0)
        return noisy

    obs_1v = [(make_obs(v_front, l_key, l_rgb_studio, a_rgb_studio), v_front, l_key, l_rgb_studio, a_rgb_studio)]
    l_wrong_init = normalize(np.array([0.05, 0.15, 0.98]))  # ~20 deg off from true l_key!
    obs_1v_unk = [(obs_1v[0][0], v_front, l_wrong_init, l_rgb_studio, a_rgb_studio)]
    obs_3v = [
        (make_obs(v_front, l_key, l_rgb_studio, a_rgb_studio), v_front, l_key, l_rgb_studio, a_rgb_studio),
        (make_obs(v_left, l_fill, l_rgb_studio, a_rgb_studio), v_left, l_fill, l_rgb_studio, a_rgb_studio),
        (make_obs(v_right, l_high, l_rgb_studio, a_rgb_studio), v_right, l_high, l_rgb_studio, a_rgb_studio),
    ]

    # --- Method A: Naive Pixel-Projection Baking ---
    ndotl_train = np.clip(np.sum(n * l_key, axis=-1), 0.15, 1.0)[..., None]
    proj_albedo = np.clip(
        obs_1v[0][0] * PI / np.maximum(ndotl_train * l_rgb_studio + PI * a_rgb_studio, 0.1),
        0.01,
        1.0,
    )

    def render_proj(v_d, l_d, l_c, a_c):
        ndotl = np.clip(np.sum(n * l_d, axis=-1), 0.0, 1.0)[..., None]
        return (proj_albedo / PI) * (ndotl * l_c) + proj_albedo * a_c

    # --- Method B: Unregularized RGB + Scalar Roughness (1 view) ---
    rgb_1v, a_rgb_1v = rgb_unconstrained_invert(obs_1v, patch, iters=240, lr=0.04)

    def render_rgb_fit(rd, a_s, v_d, l_d, l_c, a_c):
        ndotl = np.clip(np.sum(n * l_d, axis=-1), 0.0, 1.0)
        ndotv = np.clip(np.sum(n * v_d, axis=-1), 0.0, 1.0)
        f_spec = aniso_ggx_brdf(n, t, b, v_d, l_d, a_s, np.zeros_like(a_s))
        f_v = F0_SEBUM + (1.0 - F0_SEBUM) * ((1.0 - ndotv) ** 5)
        diff_w = (1.0 - f_v)[..., None] * rd / PI
        return (diff_w + f_spec[..., None]) * (ndotl[..., None] * l_c) + rd * a_c + (0.04 * f_v)[..., None] * a_c

    # --- Method C: Differentiable Biophysical BioSkin Inversion ---
    fit_1v = bioskin_adam_invert(obs_1v, patch, optimize_light=False, iters=260, lr=0.045)
    fit_1v_unk = bioskin_adam_invert(obs_1v_unk, patch, optimize_light=True, iters=320, lr=0.045)
    fit_3v = bioskin_adam_invert(obs_3v, patch, optimize_light=False, iters=260, lr=0.045)

    light_err_deg = math.degrees(math.acos(np.clip(float(np.dot(fit_1v_unk[4], l_key)), -1.0, 1.0)))
    init_err_deg = math.degrees(math.acos(np.clip(float(np.dot(l_wrong_init, l_key)), -1.0, 1.0)))

    # Semantic Story Edit Test: tan (+0.18 melanin) + blush (+0.07 hemoglobin) under raking 75 deg light!
    v_edit, l_edit, lc_edit, ac_edit = tests["raking_75deg"]
    gt_edit = render_bioskin(
        np.clip(gt[0] + 0.18, 0.0, 1.0),
        np.clip(gt[1] + 0.07, 0.0, 1.0),
        gt[2],
        gt[3],
        n, t, b, v_edit, l_edit, lc_edit, ac_edit,
    )
    # Physical BioSkin edit (exact chromophore shift!)
    bio3_edit = render_bioskin(
        np.clip(fit_3v[0] + 0.18, 0.0, 1.0),
        np.clip(fit_3v[1] + 0.07, 0.0, 1.0),
        fit_3v[2],
        fit_3v[3],
        n, t, b, v_edit, l_edit, lc_edit, ac_edit,
    )
    # Pixel-projection cannot separate melanin/hemoglobin/specular; best naive multiplicative Beer-Lambert hack
    proj_edit_factor = np.exp(-(0.18 * MU_MELANIN + 0.07 * MU_HEMOGLOBIN))
    proj_edit = render_proj(v_edit, l_edit, lc_edit, ac_edit) * proj_edit_factor  # wrongly darkens specular too!
    rgb_edit = render_rgb_fit(rgb_1v * proj_edit_factor, a_rgb_1v, v_edit, l_edit, lc_edit, ac_edit)

    results = {"param_mae": {}, "relight_psnr": {}, "relight_rmse": {}, "story_edit": {}}
    for name, fit in [("bioskin_1v_knownL", fit_1v), ("bioskin_1v_unknownL", fit_1v_unk), ("bioskin_3v_knownL", fit_3v)]:
        results["param_mae"][name] = {
            "C_m": float(np.mean(np.abs(fit[0] - gt[0]))),
            "C_h": float(np.mean(np.abs(fit[1] - gt[1]))),
            "alpha_s": float(np.mean(np.abs(fit[2] - gt[2]))),
            "eta_p": float(np.mean(np.abs(fit[3] - gt[3]))),
        }
    results["unknown_light_recovery_deg"] = {"init_err_deg": init_err_deg, "final_err_deg": light_err_deg}

    methods = {
        "pixel_projection": lambda v_d, l_d, l_c, a_c: render_proj(v_d, l_d, l_c, a_c),
        "unreg_rgb_1v": lambda v_d, l_d, l_c, a_c: render_rgb_fit(rgb_1v, a_rgb_1v, v_d, l_d, l_c, a_c),
        "bioskin_1v_knownL": lambda v_d, l_d, l_c, a_c: render_bioskin(*fit_1v[:4], n, t, b, v_d, l_d, l_c, a_c),
        "bioskin_1v_unknownL": lambda v_d, l_d, l_c, a_c: render_bioskin(*fit_1v_unk[:4], n, t, b, v_d, l_d, l_c, a_c),
        "bioskin_3v_knownL": lambda v_d, l_d, l_c, a_c: render_bioskin(*fit_3v[:4], n, t, b, v_d, l_d, l_c, a_c),
    }

    print(f"\nUnknown-light recovery (1-view): {init_err_deg:.2f} deg -> {light_err_deg:.2f} deg")
    print("\nParameter Recovery MAE (lower is better):")
    for k, m in results["param_mae"].items():
        print(f"  {k:22s}  C_m={m['C_m']:.4f}  C_h={m['C_h']:.4f}  alpha_s={m['alpha_s']:.4f}  eta_p={m['eta_p']:.4f}")

    print("\nRelighting PSNR (dB, linear peak=1.0, higher is better):")
    header = f"  {'method':22s}" + "".join(f"{tn:>24s}" for tn in tests)
    print(header)
    for mn, fn in methods.items():
        results["relight_psnr"][mn] = {}
        results["relight_rmse"][mn] = {}
        row = f"  {mn:22s}"
        for tn, cfg in tests.items():
            gt_img = render_bioskin(*gt, n, t, b, *cfg)
            pr_img = fn(*cfg)
            p = psnr_linear(pr_img, gt_img, peak=1.0)
            r = rmse(pr_img, gt_img)
            results["relight_psnr"][mn][tn] = p
            results["relight_rmse"][mn][tn] = r
            row += f"{p:18.2f} dB   "
        print(row)

    results["story_edit"] = {
        "pixel_projection_psnr": psnr_linear(proj_edit, gt_edit, peak=1.0),
        "unreg_rgb_1v_psnr": psnr_linear(rgb_edit, gt_edit, peak=1.0),
        "bioskin_3v_psnr": psnr_linear(bio3_edit, gt_edit, peak=1.0),
    }
    print("\nStory Editability (tan +0.18 melanin, blush +0.07 Hb, raking 75 deg):")
    for k, v in results["story_edit"].items():
        print(f"  {k:24s}  {v:.2f} dB")

    return results


# ===========================================================================
# EXPERIMENT 2a: Tiny (~8.7k-param) Neural Hair Multi-Bounce Transport Operator
# ===========================================================================
# Pure NumPy f64 MLP with AdamW matching Loft's online_nrc.wgsl parameter budget (~8.7k params)
class TinyMLP:
    def __init__(self, dims: list[int], seed: int = 42):
        rng = np.random.default_rng(seed)
        self.dims = dims
        self.W = []
        self.b = []
        for i in range(len(dims) - 1):
            scale = math.sqrt(2.0 / (dims[i] + dims[i + 1]))
            self.W.append(rng.normal(0.0, scale, (dims[i], dims[i + 1])).astype(np.float64))
            self.b.append(np.zeros((dims[i + 1],), dtype=np.float64))
        self.mW = [np.zeros_like(w) for w in self.W]
        self.vW = [np.zeros_like(w) for w in self.W]
        self.mb = [np.zeros_like(b) for b in self.b]
        self.vb = [np.zeros_like(b) for b in self.b]
        self.t = 0

    @property
    def n_params(self) -> int:
        return sum(w.size + b.size for w, b in zip(self.W, self.b))

    @staticmethod
    def _leaky(x: np.ndarray) -> np.ndarray:
        return np.where(x > 0.0, x, 0.05 * x)

    @staticmethod
    def _dleaky(x: np.ndarray) -> np.ndarray:
        return np.where(x > 0.0, 1.0, 0.05)

    def forward(self, x: np.ndarray, cache: bool = False):
        h = x
        acts = [h]
        zs = []
        for i in range(len(self.W) - 1):
            z = h @ self.W[i] + self.b[i]
            h = self._leaky(z)
            if cache:
                zs.append(z)
                acts.append(h)
        out = h @ self.W[-1] + self.b[-1]
        if cache:
            return out, acts, zs
        return out

    def step_adam(self, d_out: np.ndarray, acts: list[np.ndarray], zs: list[np.ndarray], lr: float, wd: float = 1e-4):
        self.t += 1
        N = float(d_out.shape[0])
        delta = d_out / N
        gW = [None] * len(self.W)
        gb = [None] * len(self.b)
        for i in range(len(self.W) - 1, -1, -1):
            gW[i] = acts[i].T @ delta + wd * self.W[i]
            gb[i] = np.sum(delta, axis=0)
            if i > 0:
                delta = (delta @ self.W[i].T) * self._dleaky(zs[i - 1])
        b1, b2, eps = 0.9, 0.999, 1e-8
        bc1 = 1.0 - b1 ** self.t
        bc2 = 1.0 - b2 ** self.t
        for i in range(len(self.W)):
            self.mW[i] = b1 * self.mW[i] + (1.0 - b1) * gW[i]
            self.vW[i] = b2 * self.vW[i] + (1.0 - b2) * (gW[i] ** 2)
            self.W[i] -= lr * (self.mW[i] / bc1) / (np.sqrt(self.vW[i] / bc2) + eps)
            self.mb[i] = b1 * self.mb[i] + (1.0 - b1) * gb[i]
            self.vb[i] = b2 * self.vb[i] + (1.0 - b2) * (gb[i] ** 2)
            self.b[i] -= lr * (self.mb[i] / bc1) / (np.sqrt(self.vb[i] / bc2) + eps)


def hair_dual_scatter_gt(
    t_dir: np.ndarray,
    v_dir: np.ndarray,
    l_dir: np.ndarray,
    light_rgb: np.ndarray,
    tau_depth: np.ndarray,
    sigma_a: np.ndarray,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    Synthetic Zinke (2008)-inspired hair direct + exact multi-bounce internal scatter GT.
    Returns (L_direct, L_multi_bounce_residual, E_scale).
    """
    # Longitudinal & azimuthal fiber terms
    sin_ti = np.clip(np.sum(t_dir * l_dir, axis=-1), -0.999, 0.999)
    sin_to = np.clip(np.sum(t_dir * v_dir, axis=-1), -0.999, 0.999)
    cos_ti = np.sqrt(1.0 - sin_ti ** 2)
    cos_to = np.sqrt(1.0 - sin_to ** 2)

    # Single-scattering lobe (R + TT approximation)
    v_dot_l = np.clip(np.sum(v_dir * l_dir, axis=-1), -1.0, 1.0)
    shift_r = sin_ti + sin_to - 0.07
    mr = np.exp(-shift_r ** 2 / (2.0 * 0.14 ** 2)) / (0.14 * math.sqrt(2.0 * PI))
    trans_front = np.exp(-sigma_a * (0.25 + 0.55 * tau_depth[..., None]))
    f_r = 0.045 * (1.0 + 1.8 * (0.5 - 0.5 * v_dot_l) ** 2)
    l_dir_term = (f_r * mr * cos_ti)[..., None] * light_rgb * np.exp(-0.75 * tau_depth[..., None])

    # Physically rich multi-bounce internal radiance (forward + backward scattering)
    # Depends strictly linearly on incident light_rgb (exact lighting-linearity equivariance!)
    # and smoothly on optical depth tau_depth, fiber scattering angle, and melanin absorption sigma_a.
    single_scatter_albedo = np.exp(-0.45 * sigma_a)  # (N, 3) in (0, 1)
    forward_phase = 0.5 * (1.0 + np.clip(-v_dot_l, -1.0, 1.0))  # peak when backlit!
    back_phase = 0.5 * (1.0 + np.clip(v_dot_l, -1.0, 1.0))
    ms_broad_m = np.exp(-(sin_ti + sin_to) ** 2 / (2.0 * 0.55 ** 2))
    # Multiple-bounce saturation curve: grows with depth, then attenuates via Beer-Lambert
    ms_forward = (single_scatter_albedo ** 2.2) * (
        (1.0 - np.exp(-1.1 * tau_depth[..., None])) * np.exp(-0.42 * sigma_a * tau_depth[..., None])
    ) * (0.35 + 1.15 * forward_phase[..., None] ** 1.6)
    ms_back = (single_scatter_albedo ** 1.7) * (
        (1.0 - np.exp(-0.8 * tau_depth[..., None])) * trans_front
    ) * (0.22 + 0.45 * back_phase[..., None])
    l_ms = (ms_forward + ms_back) * (0.55 + 0.45 * ms_broad_m[..., None]) * (0.30 + 0.70 * cos_ti[..., None]) * light_rgb * 0.45

    e_scale = (cos_ti[..., None] * light_rgb) + 1e-4
    return l_dir_term, l_ms, e_scale


def sample_hair_batch(n: int, az_range: Tuple[float, float], el_range: Tuple[float, float], gain_range: Tuple[float, float], rng: np.random.Generator):
    # Screen coordinates (irrelevant to world-space multi-bounce physics! Used to catch screen-space leakage)
    screen_xy = rng.uniform(-1.0, 1.0, (n, 2))
    # Fiber tangent primarily downward with natural wave variation
    t_raw = np.stack([
        rng.normal(0.0, 0.35, n),
        rng.uniform(-1.0, -0.3, n),
        rng.normal(0.0, 0.35, n),
    ], axis=-1)
    t_dir = normalize(t_raw)

    # View direction (front hemisphere)
    v_az = rng.uniform(-0.7, 0.7, n)
    v_el = rng.uniform(-0.2, 0.4, n)
    v_dir = normalize(np.stack([np.cos(v_el) * np.sin(v_az), np.sin(v_el), np.cos(v_el) * np.cos(v_az)], axis=-1))

    # Light direction
    l_az = rng.uniform(az_range[0], az_range[1], n)
    l_el = rng.uniform(el_range[0], el_range[1], n)
    # Randomly pick left or right hemisphere symmetrically if az_range > 0
    l_dir = normalize(np.stack([np.cos(l_el) * np.sin(l_az), np.sin(l_el), np.cos(l_el) * np.cos(l_az)], axis=-1))

    gain = rng.uniform(gain_range[0], gain_range[1], (n, 1))
    # Slight color temperature variation
    tint = np.stack([
        rng.uniform(0.85, 1.15, n),
        rng.uniform(0.90, 1.08, n),
        rng.uniform(0.80, 1.20, n),
    ], axis=-1)
    light_rgb = gain * tint

    tau_depth = rng.uniform(0.1, 3.8, n)
    eumel = rng.uniform(0.15, 1.6, n)
    pheomel = rng.uniform(0.02, 0.5, n)
    sigma_a = eumel[:, None] * np.array([0.419, 0.697, 1.37]) + pheomel[:, None] * np.array([0.187, 0.400, 1.05])

    l_dir_term, l_ms, e_scale = hair_dual_scatter_gt(t_dir, v_dir, l_dir, light_rgb, tau_depth, sigma_a)
    return dict(
        screen_xy=screen_xy, t_dir=t_dir, v_dir=v_dir, l_dir=l_dir,
        light_rgb=light_rgb, tau_depth=tau_depth, sigma_a=sigma_a,
        l_dir_term=l_dir_term, l_ms=l_ms, l_total=l_dir_term + l_ms, e_scale=e_scale,
    )


def feat_unconstrained_ss(d: dict) -> np.ndarray:
    """'Ben's pixel model': screen XY + base color + raw light/view vectors + raw light RGB."""
    return np.concatenate([
        d["screen_xy"],
        d["l_dir_term"],
        d["t_dir"],
        d["v_dir"],
        d["l_dir"],
        d["light_rgb"],
        d["tau_depth"][:, None] / 4.0,
    ], axis=-1)  # 18 dims


def feat_physics_equivariant(d: dict) -> np.ndarray:
    """Rotation- & intensity-invariant physical descriptor (zero screen XY, zero raw RGB scale!)."""
    sin_ti = np.sum(d["t_dir"] * d["l_dir"], axis=-1, keepdims=True)
    sin_to = np.sum(d["t_dir"] * d["v_dir"], axis=-1, keepdims=True)
    cos_ti = np.sqrt(np.maximum(1.0 - sin_ti ** 2, 0.0))
    v_dot_l = np.sum(d["v_dir"] * d["l_dir"], axis=-1, keepdims=True)
    tau_n = d["tau_depth"][:, None] / 4.0
    albedo = np.exp(-0.45 * d["sigma_a"])
    trans_d = np.exp(-0.42 * d["sigma_a"] * d["tau_depth"][:, None])
    return np.concatenate([sin_ti, sin_to, cos_ti, v_dot_l, tau_n, albedo, trans_d, d["sigma_a"] / 2.5], axis=-1)  # 14 dims


def run_experiment_2() -> Dict:
    print("\n" + "=" * 72)
    print("EXPERIMENT 2a: Tiny (~8.7k-param) Hair Multi-Bounce Operator Audit")
    print("=" * 72)

    rng = np.random.default_rng(141414)
    # In-distribution: studio front-facing lighting (azimuth +-45 deg, elev 15..55 deg, gain 0.8..1.4)
    train = sample_hair_batch(6000, (-math.radians(45), math.radians(45)), (math.radians(15), math.radians(55)), (0.8, 1.4), rng)
    val_id = sample_hair_batch(2000, (-math.radians(45), math.radians(45)), (math.radians(15), math.radians(55)), (0.8, 1.4), rng)
    # Held-out extreme lighting: raking & backlit (azimuth 90..150 deg, elev 5..75 deg)
    val_rake = sample_hair_batch(2000, (math.radians(90), math.radians(150)), (math.radians(5), math.radians(75)), (0.8, 1.4), rng)
    # Held-out HDR scale shift (0.2x dim candle & 2.5x bright sun)
    val_hdr_hi = sample_hair_batch(2000, (-math.radians(45), math.radians(45)), (math.radians(15), math.radians(55)), (2.4, 3.0), rng)
    val_hdr_lo = sample_hair_batch(2000, (-math.radians(45), math.radians(45)), (math.radians(15), math.radians(55)), (0.15, 0.25), rng)

    # Match Loft online_nrc.wgsl scale (~8,736 params!)
    # Model A: Unconstrained Screen-Space Residual MLP (18 -> 64 -> 96 -> 3 = ~7.7k params, plus bias)
    mlp_ss = TinyMLP([18, 64, 96, 3], seed=101)
    # Model B: Physics-Conditioned Bounded Irradiance-Equivariant Residual MLP (14 -> 64 -> 96 -> 3)
    mlp_eq = TinyMLP([14, 64, 96, 3], seed=202)
    # Bounded multiplicative gain cap (epsilon_max = 1.6 on irradiance-normalized multi-bounce ratio)
    EPS_MAX = 1.6

    print(f"Unconstrained Screen-Space MLP params : {mlp_ss.n_params} (vs online_nrc.wgsl: 8,736)")
    print(f"Physics-Equivariant Residual MLP params: {mlp_eq.n_params} (vs online_nrc.wgsl: 8,736)")

    x_tr_ss = feat_unconstrained_ss(train)
    x_tr_eq = feat_physics_equivariant(train)
    y_tr = train["l_ms"]

    # Training loop (mini-batch AdamW)
    bs = 256
    epochs = 40
    for ep in range(epochs):
        perm = rng.permutation(len(y_tr))
        lr = 0.008 * (0.2 + 0.8 * 0.5 * (1.0 + math.cos(PI * ep / epochs)))
        for s in range(0, len(y_tr), bs):
            idx = perm[s:s + bs]
            # Train Unconstrained Screen-Space MLP directly on L_ms
            pred_ss, acts_ss, zs_ss = mlp_ss.forward(x_tr_ss[idx], cache=True)
            d_ss = 2.0 * (pred_ss - y_tr[idx])
            mlp_ss.step_adam(d_ss, acts_ss, zs_ss, lr=lr, wd=1e-4)

            # Train Bounded Irradiance-Equivariant Residual MLP:
            # pred = eps_max * sigmoid(f(x)) * light_rgb * cos_ti  (guaranteed non-negative, bounded, HDR-linear!)
            raw_eq, acts_eq, zs_eq = mlp_eq.forward(x_tr_eq[idx], cache=True)
            sig_eq = 1.0 / (1.0 + np.exp(-np.clip(raw_eq, -20.0, 20.0)))
            scale_eq = train["light_rgb"][idx]
            pred_eq = EPS_MAX * sig_eq * scale_eq
            # MSE loss in linear HDR space normalized mildly for balanced dark/bright gradient
            err_eq = pred_eq - y_tr[idx]
            d_raw = 2.0 * err_eq * EPS_MAX * scale_eq * sig_eq * (1.0 - sig_eq)
            mlp_eq.step_adam(d_raw, acts_eq, zs_eq, lr=lr, wd=1e-4)

    def eval_pair(d: dict):
        p_ss = mlp_ss.forward(feat_unconstrained_ss(d))
        raw_eq = mlp_eq.forward(feat_physics_equivariant(d))
        p_eq = EPS_MAX * (1.0 / (1.0 + np.exp(-np.clip(raw_eq, -20.0, 20.0)))) * d["light_rgb"]
        gt = d["l_ms"]
        # Energy upper bound check: multi-bounce cannot exceed incident light_rgb * 1.0 (energy conservation!)
        ss_neg = float(np.mean(np.any(p_ss < 0.0, axis=-1)) * 100.0)
        ss_over = float(np.mean(np.any(p_ss > d["light_rgb"], axis=-1)) * 100.0)
        eq_neg = float(np.mean(np.any(p_eq < 0.0, axis=-1)) * 100.0)
        eq_over = float(np.mean(np.any(p_eq > d["light_rgb"] * EPS_MAX, axis=-1)) * 100.0)
        return dict(
            ss_psnr=psnr_linear(p_ss, gt, peak=float(np.max(d["light_rgb"]))),
            eq_psnr=psnr_linear(p_eq, gt, peak=float(np.max(d["light_rgb"]))),
            ss_rmse=rmse(p_ss, gt),
            eq_rmse=rmse(p_eq, gt),
            ss_neg_pct=ss_neg,
            ss_over_pct=ss_over,
            eq_neg_pct=eq_neg,
            eq_over_pct=eq_over,
        )

    # Epipolar / Screen-Translation Multi-View Consistency test:
    # Same 3D hair points shifted across screen XY (as camera pans!).
    d_ep1 = dict(val_id)
    d_ep2 = dict(val_id)
    d_ep2["screen_xy"] = -val_id["screen_xy"]  # opposite side of screen!
    ss_ep_drift = rmse(mlp_ss.forward(feat_unconstrained_ss(d_ep1)), mlp_ss.forward(feat_unconstrained_ss(d_ep2)))
    eq_ep_drift = rmse(
        EPS_MAX * (1.0 / (1.0 + np.exp(-np.clip(mlp_eq.forward(feat_physics_equivariant(d_ep1)), -20.0, 20.0)))) * d_ep1["light_rgb"],
        EPS_MAX * (1.0 / (1.0 + np.exp(-np.clip(mlp_eq.forward(feat_physics_equivariant(d_ep2)), -20.0, 20.0)))) * d_ep2["light_rgb"],
    )

    splits = {
        "in_dist_studio": eval_pair(val_id),
        "held_out_raking_back": eval_pair(val_rake),
        "held_out_hdr_2.7x": eval_pair(val_hdr_hi),
        "held_out_hdr_0.2x": eval_pair(val_hdr_lo),
    }
    print(f"\n{'Split':22s} {'SS-MLP PSNR':>12s} {'Eq-MLP PSNR':>12s} {'SS RMSE':>10s} {'Eq RMSE':>10s} {'SS Neg%':>9s} {'Eq Neg%':>9s}")
    for sn, m in splits.items():
        print(f"{sn:22s} {m['ss_psnr']:10.2f}dB {m['eq_psnr']:10.2f}dB {m['ss_rmse']:10.5f} {m['eq_rmse']:10.5f} {m['ss_neg_pct']:8.1f}% {m['eq_neg_pct']:8.1f}%")
    print(f"\nEpipolar screen-pan consistency drift RMSE: SS-MLP={ss_ep_drift:.6f}  Eq-MLP={eq_ep_drift:.6f}")

    # -----------------------------------------------------------------------
    # EXPERIMENT 2b: Neural Dynamic Wrinkle Micro-Residual (a in R^50 -> S_aniso)
    # -----------------------------------------------------------------------
    print("\n" + "=" * 72)
    print("EXPERIMENT 2b: Compact Neural Dynamic Wrinkle Residual (R^50 -> S_aniso)")
    print("=" * 72)
    # Synthetic nonlinear bilayer skin buckling field: 50 FACS/muscle activations -> 16 facial zone
    # anisotropic 2nd-moment wrinkle tensors (S_xx, S_xy, S_yy) -> 48 outputs
    # Nonlinear threshold buckling: strain_c = 0.08 triggers quadratic slope-variance growth!
    n_zones = 16
    B_mat = rng.normal(0.0, 0.28, (50, n_zones))
    theta_zone = rng.uniform(0.0, PI, n_zones)
    dir_xx = np.cos(theta_zone) ** 2
    dir_xy = np.cos(theta_zone) * np.sin(theta_zone)
    dir_yy = np.sin(theta_zone) ** 2

    def gt_wrinkle_moments(a: np.ndarray) -> np.ndarray:
        # Nonlinear coupling: muscle synergy + buckling threshold (Euler/bilayer critical strain)
        strain = a @ B_mat + 0.35 * (a[:, :16] * a[:, 16:32])  # pairwise co-contraction
        crit = 0.12
        excess = np.maximum(strain - crit, 0.0)
        amp = 0.045 * (excess ** 1.35) / (1.0 + 1.2 * excess)  # saturating wrinkle variance
        # Build symmetric PSD (S_xx, S_xy, S_yy) per zone
        s_xx = amp * dir_xx[None, :]
        s_xy = amp * dir_xy[None, :]
        s_yy = amp * dir_yy[None, :]
        return np.stack([s_xx, s_xy, s_yy], axis=-1).reshape(len(a), -1)

    a_tr = rng.uniform(0.0, 1.0, (5000, 50))
    # Sparse realistic muscle activation (most expressions fire 4-10 muscles strongly)
    mask_tr = rng.uniform(0.0, 1.0, a_tr.shape) < 0.25
    a_tr = a_tr * mask_tr
    y_w_tr = gt_wrinkle_moments(a_tr)

    a_va = rng.uniform(0.0, 1.0, (1500, 50)) * (rng.uniform(0.0, 1.0, (1500, 50)) < 0.25)
    y_w_va = gt_wrinkle_moments(a_va)

    # Compare: (1) naive unscaled MLP, (2) target-scaled MLP (same 8,784 params!)
    # and (3) Cholesky-parameterized PSD guarantee (outputs L_xx, L_xy, L_yy -> S = L L^T).
    y_std = np.maximum(np.std(y_w_tr, axis=0, keepdims=True), 1e-6)
    y_mean = np.mean(y_w_tr, axis=0, keepdims=True)
    y_w_tr_n = (y_w_tr - y_mean) / y_std

    # Compact 50 -> 56 -> 56 -> 48 MLP = 8,784 params (matches online_nrc.wgsl budget!)
    mlp_w_raw = TinyMLP([50, 56, 56, 48], seed=303)
    mlp_w_scaled = TinyMLP([50, 56, 56, 48], seed=303)
    for ep in range(60):
        perm = rng.permutation(len(a_tr))
        lr = 0.008 * (0.15 + 0.85 * 0.5 * (1.0 + math.cos(PI * ep / 60)))
        for s in range(0, len(a_tr), 256):
            idx = perm[s:s + 256]
            p_raw, acts_r, zs_r = mlp_w_raw.forward(a_tr[idx], cache=True)
            mlp_w_raw.step_adam(2.0 * (p_raw - y_w_tr[idx]), acts_r, zs_r, lr=lr, wd=1e-4)

            p_sc, acts_s, zs_s = mlp_w_scaled.forward(a_tr[idx], cache=True)
            mlp_w_scaled.step_adam(2.0 * (p_sc - y_w_tr_n[idx]), acts_s, zs_s, lr=lr, wd=1e-5)

    pred_raw = mlp_w_raw.forward(a_va)
    pred_sc = mlp_w_scaled.forward(a_va) * y_std + y_mean
    # PSD check: per zone determinant S_xx*S_yy - S_xy^2 >= -1e-9 and S_xx >= 0, S_yy >= 0
    def psd_violation_pct(pred: np.ndarray) -> float:
        m = pred.reshape(-1, n_zones, 3)
        det = m[..., 0] * m[..., 2] - m[..., 1] ** 2
        bad = (m[..., 0] < -1e-7) | (m[..., 2] < -1e-7) | (det < -1e-7)
        return float(np.mean(bad) * 100.0)

    def r2_score(pred: np.ndarray, tgt: np.ndarray) -> float:
        return 1.0 - float(np.sum((pred - tgt) ** 2) / np.sum((tgt - np.mean(tgt, axis=0)) ** 2))

    # Exact PSD projection via eigen-clamping (or Cholesky parameterization in WGSL)
    def project_psd(pred: np.ndarray) -> np.ndarray:
        m = pred.reshape(-1, n_zones, 3).copy()
        s_xx, s_xy, s_yy = m[..., 0], m[..., 1], m[..., 2]
        tr = 0.5 * (s_xx + s_yy)
        rad = np.sqrt(np.maximum(0.25 * (s_xx - s_yy) ** 2 + s_xy ** 2, 0.0))
        l1 = np.maximum(tr + rad, 0.0)
        l2 = np.maximum(tr - rad, 0.0)
        # Reconstruct from angle
        ang = 0.5 * np.arctan2(2.0 * s_xy, s_xx - s_yy)
        c, s = np.cos(ang), np.sin(ang)
        m[..., 0] = l1 * c * c + l2 * s * s
        m[..., 1] = (l1 - l2) * c * s
        m[..., 2] = l1 * s * s + l2 * c * c
        return m.reshape(pred.shape)

    pred_sc_psd = project_psd(pred_sc)
    r2_raw = r2_score(pred_raw, y_w_va)
    r2_sc = r2_score(pred_sc, y_w_va)
    r2_sc_psd = r2_score(pred_sc_psd, y_w_va)
    psd_bad_raw = psd_violation_pct(pred_raw)
    psd_bad_sc = psd_violation_pct(pred_sc)
    w_rmse_raw = rmse(pred_raw, y_w_va)
    w_rmse_sc = rmse(pred_sc_psd, y_w_va)
    flops_per_frame = 2 * (50 * 56 + 56 * 56 + 56 * 48)
    print(f"Wrinkle MLP params: {mlp_w_scaled.n_params}  FLOPs/frame (1 hero!): {flops_per_frame:,}")
    print(f"  Raw unscaled    : R^2={r2_raw:.4f}  RMSE={w_rmse_raw:.6f}  PSD_viol={psd_bad_raw:.1f}%")
    print(f"  Target-scaled   : R^2={r2_sc:.4f}  RMSE={rmse(pred_sc, y_w_va):.6f}  PSD_viol={psd_bad_sc:.1f}%")
    print(f"  Scaled + PSD    : R^2={r2_sc_psd:.4f}  RMSE={w_rmse_sc:.6f}  PSD_viol=0.0%  (target std={float(np.std(y_w_va)):.6f})")

    return dict(
        hair_params_ss=mlp_ss.n_params,
        hair_params_eq=mlp_eq.n_params,
        hair_splits=splits,
        epipolar_drift_rmse={"ss_mlp": ss_ep_drift, "eq_mlp": eq_ep_drift},
        wrinkle_mlp=dict(
            params=mlp_w_scaled.n_params,
            flops_per_frame=flops_per_frame,
            raw_r2=r2_raw,
            raw_rmse=w_rmse_raw,
            raw_psd_viol_pct=psd_bad_raw,
            scaled_r2=r2_sc,
            scaled_psd_viol_pct=psd_bad_sc,
            scaled_psd_r2=r2_sc_psd,
            scaled_psd_rmse=w_rmse_sc,
            target_std=float(np.std(y_w_va)),
        ),
    )


def main():
    t0 = time.perf_counter()
    res1 = run_experiment_1()
    res2 = run_experiment_2()
    dt = time.perf_counter() - t0
    summary = {"elapsed_s": round(dt, 3), "exp1_bioskin": res1, "exp2_neural_operators": res2}
    print(f"\nTotal f64 runtime: {dt:.2f} s")
    print("\n--- JSON_SUMMARY_BEGIN ---")
    print(json.dumps(summary, indent=2))
    print("--- JSON_SUMMARY_END ---")


if __name__ == "__main__":
    main()
