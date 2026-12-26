#!/usr/bin/env python3
"""
T05 [Neon] — Frontier Hair Rendering Numerical Verification Suite (float64)
===========================================================================
Verifies three core theoretical pillars for Loft's 0-LOC-in-crates hair engine:
  1. K=4, 8 Sorted Front Fragments + Tail Closures:
       - Truncated K-buffer (drops tail -> ghost skull leak)
       - Standard WBOIT Tail (McGuire & Bavoil 2013)
       - TressFX ShortCut / Transmittance-Weighted Tail (unweighted avg + exact T_tail)
       - Single-Pass Langevin Radiance-Moment Tail (linear depth regression)
       - Single-Pass Shift-Invariant Multi-Rate Laplace Bank (convex-hull bounded!)
       - Two-Pass 4-Moment Hamburger Power MBOIT Tail (Münstermann et al. 2018)
       - Two-Pass 2-Harmonic Trigonometric MBOIT Tail (Peters et al. 2019)
     across N in {5, 15, 40, 80} strands/pixel and 5 portrait depth-lighting regimes
     against exact sorted front-to-back `over`.
  2. Sub-pixel cylindrical hair coverage AA (0.07 mm strand in 0.33 mm pixel):
     isotropic Gaussian pre-integrated ribbon vs axis-aligned box filter vs
     stochastic MSAA/A2C, plus 1-Jet Frenet curvature roughness broadening
     of Chiang (2016) `hair_marschner.wgsl` longitudinal lobe M_p.
  3. Exact Zinke (2008) Dual Scattering vs Poisson-Kubelka-Munk Dual Scattering
     (PKM-DS) coupled directly to `hair_marschner.wgsl` across 6 hair palettes
     (Silver, Blonde, Ginger, Chestnut, Espresso, Obsidian), verified against
     1D multi-bounce Monte Carlo fiber-medium transport.
"""

from __future__ import annotations

import math
import numpy as np


# =============================================================================
# PART 1: K-BUFFER + TAIL CLOSURE VERIFICATION (VECTORIZED f64)
# =============================================================================

def exact_over(alphas: np.ndarray, colors: np.ndarray, c_bg: float) -> float:
    """Exact front-to-back Porter-Duff `over` for depth-sorted fragments."""
    one_minus_a = 1.0 - alphas
    # T_before[i] = prod_{j < i} (1 - a_j)
    T_before = np.empty_like(alphas)
    T_before[0] = 1.0
    if len(alphas) > 1:
        np.cumprod(one_minus_a[:-1], out=T_before[1:])
    T_total = T_before[-1] * one_minus_a[-1]
    return float(np.sum(T_before * alphas * colors) + T_total * c_bg)


def langevin_phi(m0: float) -> float:
    """Normalized transmittance-weighted depth shift phi(M0) = 2/M0 - coth(M0/2) in (-1, 0]."""
    if m0 < 1e-4:
        return -m0 / 6.0 + (m0 ** 3) / 360.0
    if m0 > 40.0:
        return 2.0 / m0 - 1.0
    half = 0.5 * m0
    coth = math.cosh(half) / math.sinh(half)
    return 2.0 / m0 - coth


def hamburger_4moment_cdf_vec(b: np.ndarray, u: np.ndarray, bias: float = 2e-4) -> np.ndarray:
    """
    Vectorized Peters & Klein (2015) / Münstermann et al. (2018) 4-moment Hamburger
    CDF midpoint estimate F(u) = F_-(u) + 0.5 * w_1 for vector u in [-1, 1].
    """
    b_unif = np.array([0.0, 1.0 / 3.0, 0.0, 1.0 / 5.0], dtype=np.float64)
    bm = (1.0 - bias) * b + bias * b_unif
    b1, b2, b3, b4 = float(bm[0]), float(bm[1]), float(bm[2]), float(bm[3])

    a11 = b1 - u
    a12 = b2 - u * b1
    a22 = b3 - u * b2
    rhs1 = -(b3 - u * b2)
    rhs2 = -(b4 - u * b3)

    det = a11 * a22 - a12 * a12
    safe_det = np.where(np.abs(det) > 1e-14, det, 1.0)
    p0 = (rhs1 * a22 - a12 * rhs2) / safe_det
    p1 = (a11 * rhs2 - rhs1 * a12) / safe_det

    disc = np.maximum(0.0, p1 * p1 - 4.0 * p0)
    sq = np.sqrt(disc)
    z1 = u
    z2 = 0.5 * (-p1 - sq)
    z3 = 0.5 * (-p1 + sq)

    # Analytical Vandermonde inverse for 3 points (z1, z2, z3):
    # w_i = (b2 - (z_j + z_k)*b1 + z_j*z_k) / ((z_i - z_j)*(z_i - z_k))
    d12 = z1 - z2
    d13 = z1 - z3
    d23 = z2 - z3
    good = (np.abs(det) > 1e-14) & (np.abs(d12) > 1e-9) & (np.abs(d13) > 1e-9) & (np.abs(d23) > 1e-9)

    sd12 = np.where(good, d12, 1.0)
    sd13 = np.where(good, d13, 1.0)
    sd23 = np.where(good, d23, 1.0)

    w1 = (b2 - (z2 + z3) * b1 + z2 * z3) / (sd12 * sd13)
    w2 = (b2 - (z1 + z3) * b1 + z1 * z3) / (-sd12 * sd23)
    w3 = (b2 - (z1 + z2) * b1 + z1 * z2) / (sd13 * sd23)

    w1 = np.clip(w1, 0.0, 1.0)
    w2 = np.clip(w2, 0.0, 1.0)
    w3 = np.clip(w3, 0.0, 1.0)
    wsum = np.maximum(w1 + w2 + w3, 1e-12)
    w1 /= wsum
    w2 /= wsum
    w3 /= wsum

    F = 0.5 * w1 + np.where(z2 < z1, w2, 0.0) + np.where(z3 < z1, w3, 0.0)
    fallback = np.where(u > b1, 1.0, np.where(u < b1, 0.0, 0.5))
    return np.clip(np.where(good, F, fallback), 0.0, 1.0)


def trig_4moment_cdf_vec(c_m: np.ndarray, s_m: np.ndarray, thetas: np.ndarray, bias: float = 2e-3) -> np.ndarray:
    """
    Vectorized 2-Harmonic Trigonometric Moment CDF (Peters et al. 2019) on [-pi/2, pi/2].
    """
    c1 = (1.0 - bias) * complex(c_m[0], s_m[0]) + bias * complex(2.0 / math.pi, 0.0)
    c2 = (1.0 - bias) * complex(c_m[1], s_m[1])
    cm1 = np.conj(c1)
    cm2 = np.conj(c2)

    z0 = np.cos(thetas) + 1j * np.sin(thetas)
    m11 = 1.0 - z0 * cm1
    m12 = c1 - z0
    m21 = cm1 - z0 * cm2
    m22 = m11
    r1 = -(c2 - z0 * c1)
    r2 = -(c1 - z0)

    det = m11 * m22 - m12 * m21
    sdet = np.where(np.abs(det) > 1e-13, det, 1.0 + 0j)
    p0 = (r1 * m22 - m12 * r2) / sdet
    p1 = (m11 * r2 - r1 * m21) / sdet

    sq = np.sqrt(p1 * p1 - 4.0 * p0)
    r_a = 0.5 * (-p1 - sq)
    r_b = 0.5 * (-p1 + sq)
    ang1 = np.arctan2(r_a.imag, r_a.real)
    ang2 = np.arctan2(r_b.imag, r_b.real)
    w1 = np.cos(ang1) + 1j * np.sin(ang1)
    w2 = np.cos(ang2) + 1j * np.sin(ang2)

    # Solve 3x3 Hermitian Vandermonde [1, 1, 1; z0, w1, w2; conj(z0), conj(w1), conj(w2)] * wts = [1, c1, cm1]
    # Cramer's rule in closed form (vectorized):
    def det3(a0, a1, a2, b0, b1, b2, c0, c1_, c2_):
        return (
            a0 * (b1 * c2_ - b2 * c1_)
            - a1 * (b0 * c2_ - b2 * c0)
            + a2 * (b0 * c1_ - b1 * c0)
        )

    cz0, cw1, cw2 = np.conj(z0), np.conj(w1), np.conj(w2)
    D = det3(1.0, 1.0, 1.0, z0, w1, w2, cz0, cw1, cw2)
    good = (np.abs(det) > 1e-13) & (np.abs(D) > 1e-10)
    sD = np.where(good, D, 1.0 + 0j)
    wt0 = (det3(1.0, 1.0, 1.0, c1, w1, w2, cm1, cw1, cw2) / sD).real
    wt1 = (det3(1.0, 1.0, 1.0, z0, c1, w2, cz0, cm1, cw2) / sD).real
    wt2 = (det3(1.0, 1.0, 1.0, z0, w1, c1, cz0, cw1, cm1) / sD).real

    wt0 = np.clip(wt0, 0.0, 1.0)
    wt1 = np.clip(wt1, 0.0, 1.0)
    wt2 = np.clip(wt2, 0.0, 1.0)
    ws = np.maximum(wt0 + wt1 + wt2, 1e-12)
    wt0 /= ws
    wt1 /= ws
    wt2 /= ws

    F = 0.5 * wt0 + np.where(ang1 < thetas, wt1, 0.0) + np.where(ang2 < thetas, wt2, 0.0)
    return np.clip(np.where(good, F, 0.5), 0.0, 1.0)


def eval_all_closures(
    z: np.ndarray,
    alphas: np.ndarray,
    colors: np.ndarray,
    c_bg: float,
    K: int,
    z_near: float,
    z_far: float,
) -> dict[str, float]:
    """
    Evaluate exact `over` and 7 tail closures for depth-sorted arrays (z, alphas, colors).
    All tail closures are strictly order-independent on indices [K:]!
    """
    N = len(z)
    gt = exact_over(alphas, colors, c_bg)

    k_eff = min(K, N)
    T_K = 1.0
    C_front = 0.0
    for i in range(k_eff):
        C_front += T_K * float(alphas[i]) * float(colors[i])
        T_K *= (1.0 - float(alphas[i]))

    c_trunc = C_front + T_K * c_bg
    if N <= K:
        return {
            "exact": gt,
            "trunc": c_trunc,
            "wboit_std": c_trunc,
            "shortcut": c_trunc,
            "langevin": c_trunc,
            "laplace_3b": c_trunc,
            "mboit_4pow": c_trunc,
            "mboit_4trig": c_trunc,
        }

    zt = z[K:]
    at = alphas[K:]
    ct = colors[K:]
    taus = -np.log(np.maximum(1.0 - at, 1e-12))
    tau_tail = float(np.sum(taus))
    T_tail = math.exp(-tau_tail)
    opac_tail = 1.0 - T_tail

    # 2. Standard McGuire & Bavoil (2013) WBOIT Tail
    w_mb = at * np.clip(10.0 / (1e-5 + (np.abs(zt) / 5.0) ** 2 + (np.abs(zt) / 200.0) ** 6), 1e-2, 3e3)
    c_wboit_bar = float(np.sum(w_mb * at * ct) / max(np.sum(w_mb * at), 1e-12))
    c_wboit_std = C_front + T_K * (opac_tail * c_wboit_bar + T_tail * c_bg)

    # 3. TressFX ShortCut / Transmittance-Weighted Tail (exact T_tail, coverage-weighted avg)
    c_short_bar = float(np.sum(at * ct) / max(np.sum(at), 1e-12))
    c_shortcut = C_front + T_K * (opac_tail * c_short_bar + T_tail * c_bg)

    # 4a. Single-Pass Shift-Invariant Langevin Radiance-Moment Tail (M0, M1, M2, S0, S1)
    ut = zt - z_near
    M0 = tau_tail
    M1 = float(np.sum(taus * ut))
    M2 = float(np.sum(taus * ut * ut))
    S0 = float(np.sum(taus * ct))
    S1 = float(np.sum(taus * ut * ct))

    u_bar = M1 / max(M0, 1e-12)
    var_u = max(M2 / max(M0, 1e-12) - u_bar * u_bar, 0.0)
    c_bar = S0 / max(M0, 1e-12)
    if var_u > 1e-12:
        g_c = (S1 / M0 - u_bar * c_bar) / var_u
        delta_half = math.sqrt(3.0 * var_u)
        c_lang_bar = max(0.0, c_bar + langevin_phi(M0) * delta_half * g_c)
    else:
        c_lang_bar = c_bar
    c_langevin = C_front + T_K * (opac_tail * c_lang_bar + T_tail * c_bg)

    # 4b. Single-Pass Shift-Invariant 3-Rate Laplace Bank (convex-hull bounded, ZERO overshoot!)
    # Because exp(-lam*(z_i - z_ref)) / sum(exp(-lam*(z_j - z_ref))) is 100% invariant to z_ref,
    # we accumulate 3 fixed decay bands lam in {0, 50, 220} m^-1 in ONE single pass and
    # interpolate smoothly at the moment-estimated extinction rate lam_hat = M0 / sqrt(12*var_u)!
    lams = (0.0, 50.0, 220.0)
    c_bands = []
    for lam in lams:
        if lam == 0.0:
            c_bands.append(c_bar)
        else:
            w_l = taus * np.exp(-lam * ut)
            w_sum = float(np.sum(w_l))
            c_bands.append(float(np.sum(w_l * ct)) / max(w_sum, 1e-30) if w_sum > 1e-30 else c_bar)

    if var_u > 1e-12:
        lam_hat = M0 / math.sqrt(12.0 * var_u)
    else:
        lam_hat = 0.0

    # Piecewise linear interpolation in log(1 + lam/25) space (monotone, stays strictly in convex hull!)
    def s_map(x: float) -> float:
        return math.log1p(x / 25.0)

    s0, s1, s2 = s_map(lams[0]), s_map(lams[1]), s_map(lams[2])
    sh = s_map(min(lam_hat, lams[2]))
    if sh <= s1:
        t_interp = (sh - s0) / (s1 - s0)
        c_lap_bar = (1.0 - t_interp) * c_bands[0] + t_interp * c_bands[1]
    else:
        t_interp = (sh - s1) / (s2 - s1)
        c_lap_bar = (1.0 - t_interp) * c_bands[1] + t_interp * c_bands[2]
    c_laplace_3b = C_front + T_K * (opac_tail * c_lap_bar + T_tail * c_bg)

    # 4c. Two-Pass 4-Moment Hamburger Power MBOIT Tail (Münstermann et al. 2018)
    u_norm = np.clip(2.0 * (zt - z_near) / max(z_far - z_near, 1e-6) - 1.0, -1.0, 1.0)
    b_pow = np.array([
        np.sum(taus * u_norm) / M0,
        np.sum(taus * (u_norm ** 2)) / M0,
        np.sum(taus * (u_norm ** 3)) / M0,
        np.sum(taus * (u_norm ** 4)) / M0,
    ], dtype=np.float64)
    F_pow = hamburger_4moment_cdf_vec(b_pow, u_norm, bias=2e-4)
    w_mboit = np.exp(-M0 * F_pow) * at
    c_mboit_bar = float(np.sum(w_mboit * ct) / max(np.sum(w_mboit), 1e-12))
    c_mboit_4pow = C_front + T_K * (opac_tail * c_mboit_bar + T_tail * c_bg)

    # 4d. Two-Pass 2-Harmonic Trigonometric MBOIT Tail (Peters et al. 2019)
    thetas = 0.5 * math.pi * u_norm
    c_m = np.array([np.sum(taus * np.cos(thetas)) / M0, np.sum(taus * np.cos(2.0 * thetas)) / M0])
    s_m = np.array([np.sum(taus * np.sin(thetas)) / M0, np.sum(taus * np.sin(2.0 * thetas)) / M0])
    F_trig = trig_4moment_cdf_vec(c_m, s_m, thetas, bias=2e-3)
    w_trig = np.exp(-M0 * F_trig) * at
    c_trig_bar = float(np.sum(w_trig * ct) / max(np.sum(w_trig), 1e-12))
    c_mboit_4trig = C_front + T_K * (opac_tail * c_trig_bar + T_tail * c_bg)

    return {
        "exact": gt,
        "trunc": c_trunc,
        "wboit_std": c_wboit_std,
        "shortcut": c_shortcut,
        "langevin": c_langevin,
        "laplace_3b": c_laplace_3b,
        "mboit_4pow": c_mboit_4pow,
        "mboit_4trig": c_mboit_4trig,
    }


def linear_to_srgb_code(x: float) -> float:
    x = max(0.0, min(1.0, x))
    s = 12.92 * x if x <= 0.0031308 else 1.055 * (x ** (1.0 / 2.4)) - 0.055
    return 255.0 * s


def run_part1_tail_closures() -> None:
    print("=" * 108)
    print("PART 1: K-BUFFER (K=4, K=8) + TAIL CLOSURES ACROSS N={5, 15, 40, 80} STRANDS/PIXEL")
    print("=" * 108)

    rng = np.random.default_rng(20261226)
    z_near = 0.58  # 58 cm from camera
    z_far = 0.66   # 66 cm from camera (8 cm hair depth span)
    n_trials = 600

    def sample_scenario(name: str, u: np.ndarray, rng_local: np.random.Generator) -> tuple[np.ndarray, float]:
        jitter = rng_local.uniform(0.88, 1.12, size=len(u))
        if name == "S1_DarkOverBrightSkin":
            return 0.045 * jitter, 0.65
        elif name == "S2_BacklitRimBehindCore":
            c = np.where(u < 0.55, 0.04, 1.80) * jitter
            return c, 0.05
        elif name == "S3_SunlitFrontOverSkull":
            c = (0.03 + 0.85 * np.exp(-4.5 * u)) * jitter
            return c, 0.45
        elif name == "S4_MidSpecularRibbon":
            c = (0.05 + 1.20 * np.exp(-((u - 0.30) ** 2) / 0.015)) * jitter
            return c, 0.20
        elif name == "S5_LinearDepthGradient":
            c = (0.75 - 0.70 * u) * jitter
            return c, 0.15
        raise ValueError(name)

    scenarios = [
        "S1_DarkOverBrightSkin",
        "S2_BacklitRimBehindCore",
        "S3_SunlitFrontOverSkull",
        "S4_MidSpecularRibbon",
        "S5_LinearDepthGradient",
    ]
    methods = ["trunc", "wboit_std", "shortcut", "langevin", "laplace_3b", "mboit_4pow", "mboit_4trig"]

    for K in (4, 8):
        print(f"\n--- K = {K} Sorted Front Fragments (strand 0.06–0.08 mm, pixel 0.33 mm, alpha ~ U[0.16, 0.24]) ---")
        header = f"{'Scenario':<25} {'N':>3} | " + " ".join(f"{m:>10}" for m in methods) + " | MeanGT"
        print(header)
        print("-" * len(header))
        for sc in scenarios:
            for N in (5, 15, 40, 80):
                errs = {m: [] for m in methods}
                gts = []
                for _ in range(n_trials):
                    u = np.sort(rng.uniform(0.0, 1.0, size=N))
                    z = z_near + u * (z_far - z_near)
                    alphas = rng.uniform(0.16, 0.24, size=N)
                    colors, c_bg = sample_scenario(sc, u, rng)
                    res = eval_all_closures(z, alphas, colors, c_bg, K, z_near, z_far)
                    gt = res["exact"]
                    gts.append(gt)
                    for m in methods:
                        errs[m].append(res[m] - gt)
                row = f"{sc:<25} {N:>3} | "
                for m in methods:
                    rmse = math.sqrt(float(np.mean(np.square(errs[m]))))
                    row += f"{rmse:>10.5f} "
                row += f"| {float(np.mean(gts)):.4f}"
                print(row)

    print("\n--- Portrait Hero Regime (N=40, K=8): Mean (p95) |Delta sRGB| out of 255 ---")
    header2 = f"{'Scenario':<25} | " + " ".join(f"{m:>12}" for m in methods)
    print(header2)
    print("-" * len(header2))
    for sc in scenarios:
        srgb_errs = {m: [] for m in methods}
        for _ in range(n_trials):
            u = np.sort(rng.uniform(0.0, 1.0, size=40))
            z = z_near + u * (z_far - z_near)
            alphas = rng.uniform(0.16, 0.24, size=40)
            colors, c_bg = sample_scenario(sc, u, rng)
            res = eval_all_closures(z, alphas, colors, c_bg, 8, z_near, z_far)
            gt_s = linear_to_srgb_code(res["exact"])
            for m in methods:
                srgb_errs[m].append(abs(linear_to_srgb_code(res[m]) - gt_s))
        row = f"{sc:<25} | "
        for m in methods:
            mean_e = float(np.mean(srgb_errs[m]))
            p95_e = float(np.percentile(srgb_errs[m], 95))
            row += f"{mean_e:5.2f} ({p95_e:4.1f}) "
        print(row)


# =============================================================================
# PART 2: SUB-PIXEL CYLINDRICAL AA & 1-JET CURVATURE ROUGHNESS BROADENING
# =============================================================================

def hair_log_i0_scaled(x: float) -> float:
    """Exact f64 port of stdlib/materials/hair_marschner.wgsl::hair_log_i0_scaled."""
    if x >= 12.0:
        r = 1.0 / x
        return -0.5 * math.log(2.0 * math.pi * x) + math.log(
            1.0 + r * (0.125 + r * (0.0703125 + r * (0.0732421875 + r * 0.1121520996)))
        )
    q = 0.25 * x * x
    term = 1.0
    s = 1.0
    for k in range(1, 25):
        term *= q / (k * k)
        s += term
    return math.log(s) - x


def hair_mp(si: float, ci: float, so: float, co: float, v: float) -> float:
    """Exact f64 port of hair_marschner.wgsl::hair_mp."""
    a = ci * co / v
    dx = ci - co
    dy = si + so
    d2 = dx * dx + dy * dy
    denom = v * (1.0 - math.exp(-2.0 / v)) if v > 1e-4 else v
    return math.exp(hair_log_i0_scaled(a) - 0.5 * d2 / v) / denom


def run_part2_subpixel_aa_and_1jet() -> None:
    print("\n" + "=" * 108)
    print("PART 2: SUB-PIXEL CYLINDRICAL COVERAGE AA & 1-JET CURVATURE ROUGHNESS BROADENING")
    print("=" * 108)

    d_hair_mm = 0.07
    w_px_mm = 0.33
    r_px = 0.5 * d_hair_mm / w_px_mm  # 0.10606 px
    sigma = 0.45

    ds = np.linspace(-4.0, 4.0, 80001)
    dd = ds[1] - ds[0]

    erf_vec = np.vectorize(math.erf)
    alpha_gauss = 0.5 * (
        erf_vec((ds + r_px) / (math.sqrt(2.0) * sigma))
        - erf_vec((ds - r_px) / (math.sqrt(2.0) * sigma))
    )
    sigma_eff = math.sqrt(sigma * sigma + (r_px * r_px) / 3.0)
    alpha_gauss_approx = (2.0 * r_px / (math.sqrt(2.0 * math.pi) * sigma_eff)) * np.exp(
        -0.5 * (ds / sigma_eff) ** 2
    )
    x_abs = np.abs(ds)
    alpha_box_0 = np.clip(np.minimum(x_abs + 0.5, r_px) - np.maximum(x_abs - 0.5, -r_px), 0.0, 1.0)

    s2 = math.sqrt(2.0)
    lo = np.maximum(-1.0 / s2, ds - r_px)
    hi = np.minimum(1.0 / s2, ds + r_px)
    def indef_arr(u: np.ndarray) -> np.ndarray:
        return s2 * u - np.where(u >= 0.0, u * u, -u * u)
    alpha_box_45 = np.where(hi > lo, indef_arr(hi) - indef_arr(lo), 0.0)

    int_exact = 2.0 * r_px
    int_gauss = float(np.sum(alpha_gauss) * dd)
    int_approx = float(np.sum(alpha_gauss_approx) * dd)
    max_approx_err = float(np.max(np.abs(alpha_gauss - alpha_gauss_approx)))

    print(f"Strand diameter d = {d_hair_mm:.2f} mm, pixel w_px = {w_px_mm:.2f} mm -> r_px = {r_px:.5f} px, 2*r_px = {int_exact:.5f} px")
    print(f"Energy integral sum(alpha)*dd:  Exact={int_exact:.6f} | Gauss={int_gauss:.6f} | GaussApprox={int_approx:.6f} (max err={max_approx_err:.2e})")
    print(f"Peak pixel alpha (d=0):         Gauss={float(np.max(alpha_gauss)):.5f} | Box(0 deg)={float(np.max(alpha_box_0)):.5f} | Box(45 deg)={float(np.max(alpha_box_45)):.5f} (peak shift +{(float(np.max(alpha_box_45))/float(np.max(alpha_box_0))-1)*100:.1f}%!)")
    print(f"Box(0 deg) vs Box(45 deg) L_inf discrepancy: {float(np.max(np.abs(alpha_box_0 - alpha_box_45))):.5f} ({float(np.max(np.abs(alpha_box_0 - alpha_box_45)))/int_exact*100:.1f}% of strand width)")

    a_ref = 2.0 * r_px
    print("\nCoverage Noise Comparison (single 0.07 mm strand centered in 0.33 mm pixel, alpha = 0.212):")
    for M in (4, 8, 16, 64):
        rmse_a2c = math.sqrt(a_ref * (1.0 - a_ref) / M)
        print(f"  Stochastic A2C / MSAA {M:>2}x: RMSE = {rmse_a2c:.4f} ({rmse_a2c / a_ref * 100:5.1f}% relative noise)")
    print(f"  Analytical Pre-Integrated Ribbon (1 sample/px): RMSE = 0.0000 (  0.0% noise)")

    print("\n--- 1-Jet Frenet Curvature Broadening of Chiang Longitudinal Lobe M_p ---")
    w_px_cm = 0.033
    print(f"{'DistScale':>9} {'beta_m':>6} {'kappa(1/cm)':>11} | {'Unfilt RMSE':>11} {'1Jet RMSE':>10} {'PeakErr Unf':>11} {'PeakErr 1J':>10}")
    print("-" * 80)

    u_q = np.linspace(-4.0, 4.0, 129)
    w_q = np.exp(-0.5 * u_q * u_q)
    w_q /= np.sum(w_q)

    for dist_scale in (1.0, 2.5):
        sigma_s = sigma * (w_px_cm * dist_scale)
        for beta_m in (0.15, 0.25):
            width = 0.726 * beta_m + 0.812 * beta_m * beta_m + 3.7 * (beta_m ** 20)
            v_base = width * width
            for kappa in (1.0, 2.5, 5.0):
                shifts = np.linspace(-0.5, 0.5, 41)
                err_unfilt, err_1jet = [], []
                pk_gt, pk_unf, pk_1j = 0.0, 0.0, 0.0
                dv_curv = (2.0 * kappa * sigma_s) ** 2
                for theta_center in shifts:
                    th_o0 = 0.5 * float(theta_center)
                    th_i0 = 0.5 * float(theta_center)
                    mp_gt = 0.0
                    for u_val, wt in zip(u_q, w_q):
                        dpsi = kappa * sigma_s * float(u_val)
                        to = max(-0.49 * math.pi, min(0.49 * math.pi, th_o0 + dpsi))
                        ti = max(-0.49 * math.pi, min(0.49 * math.pi, th_i0 + dpsi))
                        mp_gt += float(wt) * hair_mp(math.sin(ti), math.cos(ti), math.sin(to), math.cos(to), v_base)
                    mp_unf = hair_mp(math.sin(th_i0), math.cos(th_i0), math.sin(th_o0), math.cos(th_o0), v_base)
                    mp_1j = hair_mp(math.sin(th_i0), math.cos(th_i0), math.sin(th_o0), math.cos(th_o0), v_base + dv_curv)
                    err_unfilt.append(mp_unf - mp_gt)
                    err_1jet.append(mp_1j - mp_gt)
                    pk_gt = max(pk_gt, mp_gt)
                    pk_unf = max(pk_unf, mp_unf)
                    pk_1j = max(pk_1j, mp_1j)
                rmse_u = math.sqrt(float(np.mean(np.square(err_unfilt))))
                rmse_1 = math.sqrt(float(np.mean(np.square(err_1jet))))
                pke_u = abs(pk_unf - pk_gt) / max(pk_gt, 1e-12) * 100.0
                pke_1 = abs(pk_1j - pk_gt) / max(pk_gt, 1e-12) * 100.0
                print(f"{dist_scale:>8.1f}x {beta_m:>6.2f} {kappa:>11.1f} | {rmse_u:>11.5f} {rmse_1:>10.5f} {pke_u:>10.2f}% {pke_1:>9.2f}%")


# =============================================================================
# PART 3: ZINKE DUAL SCATTERING vs POISSON-KUBELKA-MUNK DUAL SCATTERING (PKM-DS)
# =============================================================================

def hair_fresnel(cos_i: float, eta: float) -> float:
    sin2_t = (1.0 - cos_i * cos_i) / (eta * eta)
    cos_t = math.sqrt(max(0.0, 1.0 - sin2_t))
    rs = (cos_i - eta * cos_t) / (cos_i + eta * cos_t)
    rp = (eta * cos_i - cos_t) / (eta * cos_i + cos_t)
    return 0.5 * (rs * rs + rp * rp)


def hair_logistic_cdf(x: float, s: float) -> float:
    e = math.exp(-abs(x) / s)
    return (1.0 if x >= 0.0 else e) / (1.0 + e)


def compute_chiang_hemisphere_albedos(
    sigma_a: np.ndarray,
    beta_n: float = 0.38,
    eta: float = 1.55,
    theta_d: float = 0.35,
    n_h: int = 32,
    n_phi: int = 128,
) -> tuple[np.ndarray, np.ndarray]:
    so = math.sin(theta_d)
    co = math.cos(theta_d)
    s = 0.626657069 * (0.265 * beta_n + 1.194 * beta_n * beta_n + 5.372 * (beta_n ** 22))
    norm = hair_logistic_cdf(math.pi, s) - hair_logistic_cdf(-math.pi, s)

    phis = np.linspace(-math.pi, math.pi, n_phi, endpoint=False) + math.pi / n_phi
    dphi = 2.0 * math.pi / n_phi
    is_fwd = np.abs(phis) >= (0.5 * math.pi)
    is_bwd = ~is_fwd

    a_f = np.zeros(3, dtype=np.float64)
    a_b = np.zeros(3, dtype=np.float64)

    for k in range(n_h):
        h = -1.0 + 2.0 * (k + 0.5) / n_h
        gamma_o = math.asin(h)
        st = so / eta
        sg = h * co / math.sqrt(eta * eta - so * so)
        gamma_t = math.asin(max(-1.0, min(1.0, sg)))
        path = 2.0 * math.sqrt(max(0.0, 1.0 - sg * sg)) / math.sqrt(1.0 - st * st)
        trans = np.exp(-sigma_a * path)
        fr = hair_fresnel(co * math.sqrt(max(0.0, 1.0 - h * h)), eta)
        esc = 1.0 - fr
        bounce = fr * trans

        att0 = np.full(3, fr)
        att1 = (esc * esc) * trans
        att2 = att1 * bounce
        att3 = att2 * bounce
        residual = att3 / np.maximum(esc + fr * (1.0 - trans), 1e-20)

        for order, att in ((0, att0), (1, att1), (2, att2)):
            delta = phis - (2.0 * order * gamma_t - 2.0 * gamma_o + order * math.pi)
            wrapped = delta - 2.0 * math.pi * np.floor((delta + math.pi) / (2.0 * math.pi))
            e = np.exp(-np.abs(wrapped) / s)
            np_val = e / (s * (1.0 + e) * (1.0 + e) * norm)
            frac_f = float(np.sum(np_val[is_fwd]) * dphi)
            frac_b = float(np.sum(np_val[is_bwd]) * dphi)
            a_f += att * frac_f
            a_b += att * frac_b

        a_f += 0.5 * residual
        a_b += 0.5 * residual

    a_f /= n_h
    a_b /= n_h
    return a_f, a_b


def mc_1d_fiber_slab(
    a_f: float,
    a_b: float,
    tau_slab: float,
    n_photons: int,
    rng: np.random.Generator,
) -> tuple[float, float, float]:
    z = np.zeros(n_photons, dtype=np.float64)
    direction = np.ones(n_photons, dtype=np.float64)
    active = np.ones(n_photons, dtype=bool)
    transmitted = 0
    reflected = 0

    for _ in range(400):
        idx = np.flatnonzero(active)
        if len(idx) == 0:
            break
        step = rng.exponential(1.0, size=len(idx))
        z_new = z[idx] + direction[idx] * step

        hit_trans = z_new >= tau_slab
        hit_refl = z_new <= 0.0
        transmitted += int(np.sum(hit_trans))
        reflected += int(np.sum(hit_refl))

        still = ~(hit_trans | hit_refl)
        active[idx[~still]] = False
        idx_s = idx[still]
        z[idx_s] = z_new[still]

        u = rng.random(size=len(idx_s))
        fwd = u < a_f
        bwd = (u >= a_f) & (u < a_f + a_b)
        absb = ~(fwd | bwd)

        direction[idx_s[bwd]] *= -1.0
        active[idx_s[absb]] = False

    T = transmitted / n_photons
    R = reflected / n_photons
    return T, R, 1.0 - T - R


def pkm_slab_TR(a_f: float, a_b: float, tau: float) -> tuple[float, float]:
    k_eff = max(0.0, 1.0 - a_f)
    s_eff = max(0.0, a_b)
    disc = max(0.0, k_eff * k_eff - s_eff * s_eff)
    gamma = math.sqrt(disc)
    if gamma < 1e-8:
        denom = 1.0 + s_eff * tau
        return 1.0 / denom, (s_eff * tau) / denom
    e2 = math.exp(-2.0 * gamma * tau)
    e1 = math.exp(-gamma * tau)
    denom = (k_eff + gamma) - (k_eff - gamma) * e2
    T = (2.0 * gamma * e1) / denom
    R = (s_eff * (1.0 - e2)) / denom
    return T, R


def run_part3_dual_scattering() -> None:
    print("\n" + "=" * 108)
    print("PART 3: ZINKE DUAL SCATTERING vs POISSON-KUBELKA-MUNK (PKM-DS) vs 1D MONTE CARLO")
    print("=" * 108)

    def sigma_from_melanin(eu: float, pheo: float) -> np.ndarray:
        return eu * np.array([0.419, 0.697, 1.37]) + pheo * np.array([0.187, 0.400, 1.05])

    def sigma_from_refl(c: list[float], bn: float = 0.38) -> np.ndarray:
        fit = 5.969 + bn * (-0.215 + bn * (2.532 + bn * (-10.73 + bn * (5.574 + bn * 0.245))))
        a = np.log(np.clip(np.array(c), 1e-7, 1.0)) / fit
        return a * a

    palettes = {
        "Silver/White": np.array([0.015, 0.015, 0.018]),
        "Blonde": sigma_from_melanin(0.10, 0.25),
        "Ginger": sigma_from_melanin(0.15, 0.90),
        "Chestnut(P0)": sigma_from_refl([0.060, 0.030, 0.018]),
        "Espresso(P1)": sigma_from_refl([0.014, 0.0095, 0.0075]),
        "Obsidian(P2)": sigma_from_refl([0.012, 0.0118, 0.0115]),
    }

    print(f"\nExact Chiang (2016) Hemisphere Albedos at theta_d=20 deg, beta_n=0.38 (Red channel & RGB):")
    print(f"{'Palette':<14} | {'a_f (R,G,B)':<24} | {'a_b (R,G,B)':<24} | {'a_f+a_b (R)':>11}")
    print("-" * 84)
    albedos = {}
    for name, sig in palettes.items():
        af, ab = compute_chiang_hemisphere_albedos(sig, beta_n=0.38, theta_d=math.radians(20.0))
        albedos[name] = (af, ab)
        print(
            f"{name:<14} | ({af[0]:.3f}, {af[1]:.3f}, {af[2]:.3f})     | "
            f"({ab[0]:.3f}, {ab[1]:.3f}, {ab[2]:.3f})     | {af[0]+ab[0]:>11.4f}"
        )

    rng = np.random.default_rng(777)
    print("\n--- Forward Transmittance T_f & Backscatter R_b vs Exact 1D Monte Carlo (Red Channel, 100k photons) ---")
    print(f"{'Palette':<14} {'tau':>4} | {'T_MC':>7} {'T_Zinke':>8} {'T_Pois':>8} {'T_PKM':>8} | {'R_MC':>7} {'R_Zinke':>8} {'R_PKM':>8} | {'Zinke(T+R)':>10} {'PKM(T+R)':>8}")
    print("-" * 116)
    for name in ("Silver/White", "Blonde", "Ginger", "Chestnut(P0)", "Obsidian(P2)"):
        af = float(albedos[name][0][0])
        ab = float(albedos[name][1][0])
        for tau in (0.3, 1.5, 6.0):
            T_mc, R_mc, _ = mc_1d_fiber_slab(af, ab, tau, 100_000, rng)
            T_zinke = af ** tau
            T_pois = math.exp(-tau * (1.0 - af))
            R_zinke = ab / max(1.0 - af * af, 1e-6)
            T_pkm, R_pkm = pkm_slab_TR(af, ab, tau)
            print(
                f"{name:<14} {tau:>4.1f} | {T_mc:>7.4f} {T_zinke:>8.4f} {T_pois:>8.4f} {T_pkm:>8.4f} | "
                f"{R_mc:>7.4f} {R_zinke:>8.4f} {R_pkm:>8.4f} | {T_zinke+R_zinke:>10.4f} {T_pkm+R_pkm:>8.4f}"
            )


if __name__ == "__main__":
    run_part1_tail_closures()
    run_part2_subpixel_aa_and_1jet()
    run_part3_dual_scattering()
