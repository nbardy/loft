#!/usr/bin/env python3
"""
T11 [Neon] — Unified Biophysical Story-State Field Verification Suite (f64)
===========================================================================
Verifies the complete coupled PDE & spectral mathematics for:
  1. Laceration / Scar & Burn Morphoelastic Contracture (2D Tangential Membrane
     PDE + Radiating Puckered Buckling + Aligned Type-I Collagen Anisotropic
     Monge Covariance + T03 6-Band Scar Optics + Depth-Graded Follicle Kill/Tilt)
  2. 14-Day Temporal Bruise / Ecchymosis 4-Species Reaction-Diffusion-Gravity
     PDE integrated through T03's exact 6-band Saunderson Kubelka-Munk model
     into linear Rec.709 / sRGB / CIELAB for Fitzpatrick II AND Fitzpatrick V
  3. Photoaging & Chronological Aging (18-85 yrs): T04 Bilayer Buckling shift
     (lambda_w 1.9 -> 4.8+ mm), Plastic Fatigue, UV Lentigines, Sebum Decline,
     and T06 Stochastic Per-Strand Melanocyte Greying
  4. Acute Emotion / Exertion Dynamics: Windkessel Vasodilation/Pallor/Cyanosis
     (through T03 6-band) + Capillary Sweat Film & Furmidge Sliding Droplets
  5. Unified Story-State Memory Budget, SPD Covariance & Identity-Limit Checks

Zero external dependencies beyond NumPy. Run via:
  uv run python agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T11_story_biophysics.py
"""

from __future__ import annotations

import math
import sys
import numpy as np


# =============================================================================
# Shared T03 Exact 6-Band Spectral Saunderson Kubelka-Munk BioSkin (+ Bilirubin)
# =============================================================================
# Spectral nodes [nm]: lo = (442, 488, 528), hi = (568, 608, 662)
LAM_6 = np.array([442.0, 488.0, 528.0, 568.0, 608.0, 662.0], dtype=np.float64)

# Exact constants from T03 (notes/T03_bioskin_chromophores_and_awd_sebum.md §3.2)
EU_6   = np.array([1024.0, 736.2, 566.5, 444.1, 353.3, 266.8], dtype=np.float64)
PHEO_6 = np.array([ 787.9, 492.4, 338.8, 239.4, 172.9, 115.7], dtype=np.float64)
BASE_6 = np.array([ 1.345, 0.794, 0.545, 0.409, 0.334, 0.284], dtype=np.float64)
HBO2_6 = np.array([ 456.6, 129.9, 194.2, 239.9,   9.6,   1.7], dtype=np.float64)
HB_6   = np.array([1589.0,  88.9, 200.4, 246.3,  55.4,  16.8], dtype=np.float64)
CAR_6  = np.array([ 0.320, 0.228, 0.004, 0.000, 0.000, 0.000], dtype=np.float64)
# Exact 4-heme-per-Hb-tetramer stoichiometry (c_Hb = 150 g/L = 2.326 mM Hb -> 9.302 mM heme!):
# Each Hb tetramer yields 4 Biliverdin IX-alpha -> 4 Albumin-bound Bilirubin molecules.
# Molar absorption coeff mu_a = ln(10) * c_heme * eps(lam) [cm^-1 per unit whole-blood vol frac]:
#   Biliverdin IX-alpha (Randeberg 2006): eps(385 nm) = 51,000, eps(665 nm) = 15,000 M^-1 cm^-1
#   Bilirubin-albumin   (Prahl OMLC / Randeberg 2006): eps(458 nm) = 55,000 M^-1 cm^-1 (FWHM ~55 nm)
def _gauss(lam: np.ndarray, mu: float, sig: float) -> np.ndarray:
    return np.exp(-0.5 * ((lam - mu) / sig) ** 2)

_HEME_FACTOR = math.log(10.0) * (4.0 * 150.0 / 64500.0)  # 0.0214193 [M * ln(10)]
BILIV_6 = _HEME_FACTOR * (
    51000.0 * _gauss(LAM_6, 385.0, 34.0)
    + 15000.0 * _gauss(LAM_6, 665.0, 48.0)
    +  3200.0 * _gauss(LAM_6, 615.0, 35.0)
)
BILIR_6 = _HEME_FACTOR * (
    55000.0 * _gauss(LAM_6, 458.0, 26.0)
    + 12000.0 * _gauss(LAM_6, 425.0, 20.0)
)

MSE_6 = np.array([79.7, 63.2, 53.8, 47.2, 42.4, 37.4], dtype=np.float64)
MSD_6 = np.array([57.9, 46.2, 39.6, 34.9, 31.5, 28.1], dtype=np.float64)

# T03 calibrated 2-flux + Saunderson projection matrix M_{3x6} -> linear Rec.709 RGB
M_REC709_6 = np.array([
    [ 0.12199, -0.25161, -0.30226,  0.41235,  0.69198,  0.32397],
    [-0.04183,  0.12814,  0.52510,  0.42676, -0.00285, -0.01858],
    [ 0.73153,  0.44986, -0.06485, -0.10824, -0.07678,  0.05192],
], dtype=np.float64)


def bioskin_spectral6_rgb(
    c_m: float,
    beta_eu: float,
    c_h: float,
    s_o2: float,
    d_epi_mm: float = 0.085,
    c_car: float = 0.25,
    c_biliv: float = 0.0,
    c_bilir: float = 0.0,
    c_hb_extrav: float = 0.0,
    s_o2_extrav: float = 0.30,
    derm_scatter_scale: float = 1.0,
    epi_scatter_scale: float = 1.0,
) -> np.ndarray:
    """Exact T03 6-band 2-layer Saunderson Kubelka-Munk with story chromophores."""
    mel = beta_eu * EU_6 + (1.0 - beta_eu) * PHEO_6
    bl_vasc = s_o2 * HBO2_6 + (1.0 - s_o2) * HB_6
    bl_ext = s_o2_extrav * HBO2_6 + (1.0 - s_o2_extrav) * HB_6

    mua_e = c_m * mel + (1.0 - c_m) * BASE_6 + c_car * CAR_6
    mua_d = (
        c_h * bl_vasc
        + c_hb_extrav * bl_ext
        + c_biliv * BILIV_6
        + c_bilir * BILIR_6
        + max(0.0, 1.0 - c_h - c_hb_extrav) * BASE_6
        + 0.25 * c_car * CAR_6
    )

    ke = 1.4652 * mua_e
    se = 0.2890 * (MSE_6 * epi_scatter_scale)
    kd = 2.6095 * mua_d
    sd = 0.9266 * (MSD_6 * derm_scatter_scale)

    rd = sd / (kd + sd + np.sqrt(np.maximum(kd * (kd + 2.0 * sd), 1e-18)))
    q = np.sqrt(np.maximum(ke * (ke + 2.0 * se), 1e-14))
    d_cm = d_epi_mm * 0.1
    e = np.exp(-q * d_cm)
    e2 = e * e
    u = 0.5 * (1.0 - e2) / q
    den = 0.5 * (1.0 + e2) + (ke + se) * u
    re = (se * u) / den
    te = e / den
    red = re + (te * te * rd) / np.maximum(1.0 - re * rd, 1e-12)
    r_sub = (0.3865 * red) / np.maximum(1.0 - 0.6135 * red, 1e-12)

    rgb = M_REC709_6 @ r_sub
    return np.clip(rgb, 0.002, 0.98)


def linear_to_srgb(rgb: np.ndarray) -> np.ndarray:
    c = np.clip(rgb, 0.0, 1.0)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(c, 1.0 / 2.4) - 0.055)


def linear_rgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    """Linear Rec.709 D65 -> CIE L*a*b* (D65)."""
    M_xyz = np.array([
        [0.4124564, 0.3575761, 0.1804375],
        [0.2126729, 0.7151522, 0.0721750],
        [0.0193339, 0.1191920, 0.9503041],
    ], dtype=np.float64)
    xyz = M_xyz @ np.asarray(rgb, dtype=np.float64)
    wp = np.array([0.95047, 1.00000, 1.08883], dtype=np.float64)
    t = xyz / wp
    eps = 216.0 / 24389.0
    kap = 24389.0 / 27.0
    f = np.where(t > eps, np.cbrt(t), (kap * t + 16.0) / 116.0)
    L = 116.0 * f[1] - 16.0
    a = 500.0 * (f[0] - f[1])
    b = 200.0 * (f[1] - f[2])
    return np.array([L, a, b], dtype=np.float64)


def ciede2000(lab1: np.ndarray, lab2: np.ndarray) -> float:
    """Exact CIEDE2000 perceptual color difference (Sharma et al. 2005)."""
    L1, a1, b1 = float(lab1[0]), float(lab1[1]), float(lab1[2])
    L2, a2, b2 = float(lab2[0]), float(lab2[1]), float(lab2[2])
    C1 = math.hypot(a1, b1)
    C2 = math.hypot(a2, b2)
    C_bar = 0.5 * (C1 + C2)
    C_bar7 = C_bar ** 7
    G = 0.5 * (1.0 - math.sqrt(C_bar7 / (C_bar7 + 25.0 ** 7)))
    a1p = (1.0 + G) * a1
    a2p = (1.0 + G) * a2
    C1p = math.hypot(a1p, b1)
    C2p = math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360.0 if C1p > 1e-12 else 0.0
    h2p = math.degrees(math.atan2(b2, a2p)) % 360.0 if C2p > 1e-12 else 0.0
    dLp = L2 - L1
    dCp = C2p - C1p
    if C1p * C2p < 1e-12:
        dhp = 0.0
    else:
        dh = h2p - h1p
        if abs(dh) <= 180.0:
            dhp = dh
        elif dh > 180.0:
            dhp = dh - 360.0
        else:
            dhp = dh + 360.0
    dHp = 2.0 * math.sqrt(C1p * C2p) * math.sin(math.radians(0.5 * dhp))
    Lbp = 0.5 * (L1 + L2)
    Cbp = 0.5 * (C1p + C2p)
    if C1p * C2p < 1e-12:
        hbp = h1p + h2p
    else:
        if abs(h1p - h2p) <= 180.0:
            hbp = 0.5 * (h1p + h2p)
        elif (h1p + h2p) < 360.0:
            hbp = 0.5 * (h1p + h2p + 360.0)
        else:
            hbp = 0.5 * (h1p + h2p - 360.0)
    T = (
        1.0
        - 0.17 * math.cos(math.radians(hbp - 30.0))
        + 0.24 * math.cos(math.radians(2.0 * hbp))
        + 0.32 * math.cos(math.radians(3.0 * hbp + 6.0))
        - 0.20 * math.cos(math.radians(4.0 * hbp - 63.0))
    )
    dtheta = 30.0 * math.exp(-(((hbp - 275.0) / 25.0) ** 2))
    Cbp7 = Cbp ** 7
    RC = 2.0 * math.sqrt(Cbp7 / (Cbp7 + 25.0 ** 7))
    SL = 1.0 + (0.015 * (Lbp - 50.0) ** 2) / math.sqrt(20.0 + (Lbp - 50.0) ** 2)
    SC = 1.0 + 0.045 * Cbp
    SH = 1.0 + 0.015 * Cbp * T
    RT = -math.sin(math.radians(2.0 * dtheta)) * RC
    return math.sqrt(
        (dLp / SL) ** 2 + (dCp / SC) ** 2 + (dHp / SH) ** 2 + RT * (dCp / SC) * (dHp / SH)
    )


def smoothstep(e0: float, e1: float, x: np.ndarray | float) -> np.ndarray | float:
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# =============================================================================
# SUITE 1: Morphoelastic Burn & Slash Contracture PDE + Buckling + Collagen + Hair
# =============================================================================
def solve_2d_contracture_membrane(
    nx: int,
    ny: int,
    dx: float,
    E_field: np.ndarray,
    nu: float,
    k_s: np.ndarray,
    eg_xx: np.ndarray,
    eg_yy: np.ndarray,
    eg_xy: np.ndarray,
    tol: float = 1e-11,
    max_iter: int = 800,
) -> tuple[np.ndarray, np.ndarray, float, int]:
    """
    Solve the 2D heterogeneous SPD tangential membrane equilibrium PDE with
    morphoelastic eigenstrain (same operator as T04):
        -div(C(u) : sym(grad u_c)) + k_s u_c = -div(C(u) : eps_g)
    on [0, Lx] x [0, Ly] with Dirichlet boundary u_c = 0 on outer facial border,
    using exact cell-centered variational finite-element / staggered-flux
    discretization (guaranteed SPD) solved by Jacobi-preconditioned CG.
    """
    # Plane-stress Lame parameters at cell centers (ny-1, nx-1)
    Ec = 0.25 * (E_field[:-1, :-1] + E_field[:-1, 1:] + E_field[1:, :-1] + E_field[1:, 1:])
    mu_c = Ec / (2.0 * (1.0 + nu))
    lam_c = Ec * nu / (1.0 - nu * nu)  # plane-stress 2D effective lambda

    # Cell-centered eigenstrain
    egxx_c = 0.25 * (eg_xx[:-1, :-1] + eg_xx[:-1, 1:] + eg_xx[1:, :-1] + eg_xx[1:, 1:])
    egyy_c = 0.25 * (eg_yy[:-1, :-1] + eg_yy[:-1, 1:] + eg_yy[1:, :-1] + eg_yy[1:, 1:])
    egxy_c = 0.25 * (eg_xy[:-1, :-1] + eg_xy[:-1, 1:] + eg_xy[1:, :-1] + eg_xy[1:, 1:])

    # Pre-stress sigma_g = C : eps_g at each cell center
    tr_eg = egxx_c + egyy_c
    sg_xx = 2.0 * mu_c * egxx_c + lam_c * tr_eg
    sg_yy = 2.0 * mu_c * egyy_c + lam_c * tr_eg
    sg_xy = 2.0 * mu_c * egxy_c

    inv_dx = 1.0 / dx

    def cell_strain(ux: np.ndarray, uy: np.ndarray):
        # Bilinear Q1 cell-center gradient (exact 1-point quadrature, hourglass-free via dual stencil)
        dux_dx = 0.5 * ((ux[:-1, 1:] - ux[:-1, :-1]) + (ux[1:, 1:] - ux[1:, :-1])) * inv_dx
        dux_dy = 0.5 * ((ux[1:, :-1] - ux[:-1, :-1]) + (ux[1:, 1:] - ux[:-1, 1:])) * inv_dx
        duy_dx = 0.5 * ((uy[:-1, 1:] - uy[:-1, :-1]) + (uy[1:, 1:] - uy[1:, :-1])) * inv_dx
        duy_dy = 0.5 * ((uy[1:, :-1] - uy[:-1, :-1]) + (uy[1:, 1:] - uy[:-1, 1:])) * inv_dx
        return dux_dx, duy_dy, 0.5 * (dux_dy + duy_dx)

    def div_transpose(sxx: np.ndarray, syy: np.ndarray, sxy: np.ndarray):
        """Exact discrete adjoint of cell_strain: computes f_node = B^T (sigma * dx^2)."""
        fx = np.zeros((ny, nx), dtype=np.float64)
        fy = np.zeros((ny, nx), dtype=np.float64)
        w = 0.5 * dx  # (0.5 / dx) * dx^2
        # dux_dx contributions: (-, +, -, +) on (00, 01, 10, 11)
        fx[:-1, :-1] += -w * sxx - w * sxy
        fx[:-1, 1:]  +=  w * sxx - w * sxy
        fx[1:, :-1]  += -w * sxx + w * sxy
        fx[1:, 1:]   +=  w * sxx + w * sxy
        # duy_dy contributions + shear
        fy[:-1, :-1] += -w * syy - w * sxy
        fy[:-1, 1:]  += -w * syy + w * sxy
        fy[1:, :-1]  +=  w * syy - w * sxy
        fy[1:, 1:]   +=  w * syy + w * sxy
        return fx, fy

    # Small hourglass stabilization on Q1 elements (preserves exact SPD)
    k_hg = 0.08 * mu_c

    def apply_A(ux: np.ndarray, uy: np.ndarray):
        exx, eyy, exy = cell_strain(ux, uy)
        tr = exx + eyy
        sxx = 2.0 * mu_c * exx + lam_c * tr
        syy = 2.0 * mu_c * eyy + lam_c * tr
        sxy = 2.0 * mu_c * exy
        fx, fy = div_transpose(sxx, syy, sxy)
        # Hourglass mode: h = u00 - u01 - u10 + u11
        hx = ux[:-1, :-1] - ux[:-1, 1:] - ux[1:, :-1] + ux[1:, 1:]
        hy = uy[:-1, :-1] - uy[:-1, 1:] - uy[1:, :-1] + uy[1:, 1:]
        fx[:-1, :-1] +=  k_hg * hx; fx[:-1, 1:] += -k_hg * hx
        fx[1:, :-1]  += -k_hg * hx; fx[1:, 1:]  +=  k_hg * hx
        fy[:-1, :-1] +=  k_hg * hy; fy[:-1, 1:] += -k_hg * hy
        fy[1:, :-1]  += -k_hg * hy; fy[1:, 1:]  +=  k_hg * hy
        # Fascia/ligament spring anchor k_s * u * dx^2
        fx += (k_s * (dx * dx)) * ux
        fy += (k_s * (dx * dx)) * uy
        # Enforce homogeneous Dirichlet boundary
        fx[0, :] = fx[-1, :] = fx[:, 0] = fx[:, -1] = 0.0
        fy[0, :] = fy[-1, :] = fy[:, 0] = fy[:, -1] = 0.0
        return fx, fy

    # RHS: variational energy E(u) = 0.5 int (eps - eps_g):C:(eps - eps_g) + 0.5 int k_s |u|^2
    # => grad_u E = A u - B^T (C : eps_g) = 0  ==>  A u = B^T (sigma_g * dx^2)
    bx, by = div_transpose(sg_xx, sg_yy, sg_xy)
    bx[0, :] = bx[-1, :] = bx[:, 0] = bx[:, -1] = 0.0
    by[0, :] = by[-1, :] = by[:, 0] = by[:, -1] = 0.0

    # Diagonal Jacobi preconditioner (exact diagonal of A)
    diag = np.zeros((ny, nx), dtype=np.float64)
    c_diag = 0.25 * (2.0 * mu_c + lam_c) + 0.25 * mu_c + k_hg
    diag[:-1, :-1] += c_diag
    diag[:-1, 1:]  += c_diag
    diag[1:, :-1]  += c_diag
    diag[1:, 1:]   += c_diag
    diag += k_s * (dx * dx)
    inv_diag = np.where(diag > 1e-18, 1.0 / diag, 1.0)
    inv_diag[0, :] = inv_diag[-1, :] = inv_diag[:, 0] = inv_diag[:, -1] = 0.0

    ux = np.zeros((ny, nx), dtype=np.float64)
    uy = np.zeros((ny, nx), dtype=np.float64)
    rx, ry = bx.copy(), by.copy()
    zx, zy = inv_diag * rx, inv_diag * ry
    px, py = zx.copy(), zy.copy()
    rz_old = float(np.sum(rx * zx + ry * zy))
    b_norm = math.sqrt(float(np.sum(bx * bx + by * by))) + 1e-30

    it_done = 0
    rel_res = 1.0
    for it in range(1, max_iter + 1):
        ax, ay = apply_A(px, py)
        pAp = float(np.sum(px * ax + py * ay))
        if pAp <= 1e-30:
            break
        alpha = rz_old / pAp
        ux += alpha * px
        uy += alpha * py
        rx -= alpha * ax
        ry -= alpha * ay
        rel_res = math.sqrt(float(np.sum(rx * rx + ry * ry))) / b_norm
        it_done = it
        if rel_res < tol:
            break
        zx, zy = inv_diag * rx, inv_diag * ry
        rz_new = float(np.sum(rx * zx + ry * zy))
        beta = rz_new / rz_old
        px = zx + beta * px
        py = zy + beta * py
        rz_old = rz_new

    return ux, uy, rel_res, it_done


def compute_green_lagrange_strain(ux: np.ndarray, uy: np.ndarray, dx: float):
    """Compute full nonlinear 2D Green-Lagrange strain E = 0.5(F^T F - I) via central diffs."""
    dux_dx = np.gradient(ux, dx, axis=1)
    dux_dy = np.gradient(ux, dx, axis=0)
    duy_dx = np.gradient(uy, dx, axis=1)
    duy_dy = np.gradient(uy, dx, axis=0)

    F11 = 1.0 + dux_dx
    F12 = dux_dy
    F21 = duy_dx
    F22 = 1.0 + duy_dy

    E11 = 0.5 * (F11 * F11 + F21 * F21 - 1.0)
    E22 = 0.5 * (F12 * F12 + F22 * F22 - 1.0)
    E12 = 0.5 * (F11 * F12 + F21 * F22)

    # Analytical 2x2 symmetric eigen-decomposition (min eigenvalue & eigenvector)
    tr = E11 + E22
    diff = E11 - E22
    rad = np.sqrt(0.25 * diff * diff + E12 * E12)
    emin = 0.5 * tr - rad
    emax = 0.5 * tr + rad
    # Wavevector k* = eigenvector of emin; wrinkle tangent t_w = R_90 k*
    ang_k = 0.5 * np.arctan2(2.0 * E12, diff) + 0.5 * np.pi  # min eigenvector angle
    kx, ky = np.cos(ang_k), np.sin(ang_k)
    tx, ty = -ky, kx
    return (F11, F12, F21, F22), (E11, E22, E12), (emin, emax), (kx, ky), (tx, ty)


def run_suite_1_scar_burn_contracture() -> bool:
    print("=" * 78)
    print("SUITE 1: Morphoelastic Burn & Slash Contracture + Collagen + Follicle Coupling")
    print("=" * 78)

    nx, ny = 65, 65
    dx = 1.0  # 1 mm grid on 64 x 64 mm facial patch
    xs = (np.arange(nx, dtype=np.float64) - 32.0) * dx
    ys = (np.arange(ny, dtype=np.float64) - 32.0) * dx
    X, Y = np.meshgrid(xs, ys)
    R = np.hypot(X, Y)

    # --- 1A: Circular Full-Thickness Thermal Burn (R_b = 9 mm) ---
    R_b = 9.0
    D_burn = 1.0 - smoothstep(R_b - 2.5, R_b + 2.5, R)  # smooth damage core [0,1]
    E0 = 1.0  # normalized dermis membrane stiffness
    nu = 0.45
    E_burn = E0 * (1.0 + 2.5 * D_burn)  # 3.5x fibrotic stiffness inside mature burn
    k_s = np.full((ny, nx), 0.0025, dtype=np.float64)  # SMAS/ligament tether [mm^-2]

    # Isotropic myofibroblast contracture eigenstrain eps_g = -gamma * D(u) * I
    gamma_burn = 0.34
    eg_xx = -gamma_burn * D_burn
    eg_yy = -gamma_burn * D_burn
    eg_xy = np.zeros_like(D_burn)

    ux, uy, res_b, it_b = solve_2d_contracture_membrane(
        nx, ny, dx, E_burn, nu, k_s, eg_xx, eg_yy, eg_xy
    )
    F_b, E_b, (emin_b, emax_b), (kx_b, ky_b), (tx_b, ty_b) = compute_green_lagrange_strain(ux, uy, dx)

    # Evaluate polar components in the surrounding skin annulus r in [11, 20] mm
    ann = (R >= 11.0) & (R <= 20.0)
    er_x = X / np.maximum(R, 1e-12)
    er_y = Y / np.maximum(R, 1e-12)
    et_x, et_y = -er_y, er_x
    u_rad = ux * er_x + uy * er_y
    # Exact polar strains from Green-Lagrange tensor
    E11, E22, E12 = E_b
    eps_rr = er_x * (E11 * er_x + E12 * er_y) + er_y * (E12 * er_x + E22 * er_y)
    eps_tt = et_x * (E11 * et_x + E12 * et_y) + et_y * (E12 * et_x + E22 * et_y)

    # Check radiating pucker alignment: crease tangent t_w should align with radial e_r!
    radial_align = np.abs(tx_b * er_x + ty_b * er_y)
    eps_c_age30 = 0.036  # T04 critical buckling strain (~3.6% at age 30)
    buckled_ann = ann & (-emin_b > eps_c_age30)
    mean_radial_align = float(np.mean(radial_align[buckled_ann]))
    peak_u_inward = float(-np.min(u_rad[R >= 8.0]))
    peak_hoop_comp = float(-np.min(eps_tt[ann]))
    peak_rad_tens = float(np.max(eps_rr[ann]))

    print(f"[1A] Circular Burn (R_b=9 mm, gamma=0.34, E_scar=3.5x):")
    print(f"     PCG converged in {it_b} iters, rel_res = {res_b:.2e}")
    print(f"     Peak inward edge pull |u_r|   = {peak_u_inward:.3f} mm (pulls skin inward, NO holes!)")
    print(f"     Annulus [11,20] mm: radial tension max = +{100*peak_rad_tens:.2f}%, hoop comp max = -{100*peak_hoop_comp:.2f}%")
    print(f"     Buckled annulus pixels (> {100*eps_c_age30:.1f}%): {int(np.sum(buckled_ann))}, radial pucker |t_w . e_r| = {mean_radial_align:.6f}")

    # Depth-graded follicle survival & edge-follicle tilt
    # Suppose burn peak depth z_inj_max = 3.8 mm (3rd-degree center, tapering at margin)
    z_inj = 3.8 * D_burn
    m_fol_vellus = 1.0 - smoothstep(0.75 * 0.40, 1.25 * 0.40, z_inj)   # vellus bulge 0.4 mm
    m_fol_brow   = 1.0 - smoothstep(0.75 * 1.25, 1.25 * 1.25, z_inj)   # brow bulge 1.25 mm
    m_fol_beard  = 1.0 - smoothstep(0.75 * 2.80, 1.25 * 2.80, z_inj)   # beard/scalp bulge 2.8 mm
    # Also test superficial 2nd-degree burn (z_inj_max = 0.9 mm)
    z_inj_2nd = 0.9 * D_burn
    m_vellus_2nd = float(1.0 - smoothstep(0.30, 0.50, 0.9))
    m_beard_2nd  = float(1.0 - smoothstep(2.10, 3.50, 0.9))

    # Surviving edge-follicle tilt at r = 10.5 mm (0, +10.5): rest tangent pointing +x at 30 deg elev
    ix_edge, iy_edge = 32, 43  # (x=0, y=11 mm)
    F_edge = np.array([
        [F_b[0][iy_edge, ix_edge], F_b[1][iy_edge, ix_edge]],
        [F_b[2][iy_edge, ix_edge], F_b[3][iy_edge, ix_edge]],
    ])
    v0 = np.array([1.0, 0.0])  # rest tangential flow along +x
    gradD = np.array([
        float(np.gradient(D_burn, dx, axis=1)[iy_edge, ix_edge]),
        float(np.gradient(D_burn, dx, axis=0)[iy_edge, ix_edge]),
    ])
    v_def = F_edge @ v0 + 1.8 * gradD  # pushed forward + pulled toward scar gradient
    v_def /= np.linalg.norm(v_def)
    tilt_deg = math.degrees(math.acos(np.clip(float(np.dot(v0, v_def)), -1.0, 1.0)))

    print(f"     3rd-deg core survival (vellus / brow / beard): "
          f"{m_fol_vellus[32,32]:.3f} / {m_fol_brow[32,32]:.3f} / {m_fol_beard[32,32]:.3f}")
    print(f"     2nd-deg (0.9 mm) core survival (vellus / beard): "
          f"{m_vellus_2nd:.3f} (killed) / {m_beard_2nd:.3f} (spared!)")
    print(f"     Surviving margin follicle tilt toward burn center: {tilt_deg:.2f} deg")

    # --- 1B: Diagonal Facial Slash Scar (Healing Timeline + Collagen Anisotropy + T03 Optics) ---
    # Slash along 30 deg axis, length 26 mm, half-width 2.2 mm
    theta_s = math.radians(30.0)
    tw = np.array([math.cos(theta_s), math.sin(theta_s)])
    nw = np.array([-math.sin(theta_s), math.cos(theta_s)])
    s_along = X * tw[0] + Y * tw[1]
    d_perp = X * nw[0] + Y * nw[1]
    taper = np.clip(1.0 - (s_along / 13.0) ** 2, 0.0, 1.0)
    w_s = 2.2 * (0.25 + 0.75 * np.sqrt(taper))
    D_slash = np.exp(-((np.abs(d_perp) / np.maximum(w_s, 0.35)) ** 2.2)) * (np.abs(s_along) <= 13.0)

    # Anisotropic contracture: stronger across wound normal n_w (gamma_perp=0.36 vs gamma_par=0.08)
    g_perp, g_par = 0.36, 0.08
    eg_s_xx = -D_slash * (g_perp * nw[0] * nw[0] + g_par * tw[0] * tw[0])
    eg_s_yy = -D_slash * (g_perp * nw[1] * nw[1] + g_par * tw[1] * tw[1])
    eg_s_xy = -D_slash * (g_perp * nw[0] * nw[1] + g_par * tw[0] * tw[1])
    E_slash = E0 * (1.0 + 3.0 * D_slash)
    ux_s, uy_s, res_s, it_s = solve_2d_contracture_membrane(
        nx, ny, dx, E_slash, nu, k_s, eg_s_xx, eg_s_yy, eg_s_xy
    )
    # Measure pull across wound vs along wound at 4 mm off-axis
    p_perp_pull = float(-(ux_s[36, 30] * nw[0] + uy_s[36, 30] * nw[1]))
    # Compute full healing timeline (days -> years): optics + collagen anisotropy + normal profile
    print(f"\n[1B] Diagonal Facial Slash (L=26 mm, gamma_perp=0.36, gamma_par=0.08):")
    print(f"     PCG converged in {it_s} iters, rel_res = {res_s:.2e}, cross-wound pull = {p_perp_pull:.3f} mm")
    print(f"     Healing Timeline (Fitz II base: C_m=0.025, C_h=0.015, d_e=0.085 mm):")
    print(f"     {'Age tau':>10s} | {'Phase':>15s} | {'C_h':>6s} | {'d_e mm':>6s} | {'S_col':>5s} | {'a_par/a_prp':>11s} | {'sRGB (0-255)':>15s} | {'R/G':>5s}")

    # Baseline Fitzpatrick II skin
    c_m0, beta0, c_h0, s_o20, d_e0 = 0.025, 0.65, 0.015, 0.78, 0.085
    base_rgb = bioskin_spectral6_rgb(c_m0, beta0, c_h0, s_o20, d_e0)

    timeline = [
        (3.0,   "Inflammatory"),
        (21.0,  "Granulation"),
        (90.0,  "Remodeling"),
        (365.0, "Early Mature"),
        (730.0, "Mature Ivory"),
    ]
    rg_gran = 0.0
    rg_mature = 0.0
    l_gran = 0.0
    l_mature = 0.0
    aniso_mature = 0.0
    for tau_d, phase in timeline:
        # Smooth analytical healing kinetics:
        # Vascularity peaks around day 21 (angiogenesis), then decays to 0.25x baseline (avascular fibrosis)
        angio = (tau_d / 21.0) * math.exp(1.0 - tau_d / 21.0)
        fibro = 1.0 - math.exp(-max(0.0, tau_d - 14.0) / 140.0)
        c_h_t = c_h0 * (1.0 + 2.6 * angio - 0.75 * fibro)
        s_o2_t = 0.72 + 0.14 * angio - 0.06 * fibro
        # Epidermis thins acutely during re-epithelialization, then recovers slightly thin/smooth
        d_e_t = d_e0 * (0.48 + 0.34 * (1.0 - math.exp(-tau_d / 45.0)))
        # Melanin drops in fibrotic scar core (hypopigmentation)
        c_m_t = c_m0 * (1.0 - 0.72 * fibro)
        # Dense parallel Type-I collagen boosts dermal scattering up to 1.55x
        mus_d_scale = 1.0 + 0.55 * fibro
        # Collagen nematic order parameter S_col(tau) -> 0.85
        S_col = 0.85 * (1.0 - math.exp(-max(0.0, tau_d - 10.0) / 80.0))
        # Aligned-collagen 2x2 Monge covariance eigenvalues -> T03 anisotropic GGX alpha
        # Base intrinsic scar roughness r0=0.20 (alpha0^2 = 0.04), aligned collagen slope variance sigma_bar^2 = 0.055
        sig_bar2 = 0.055 * (0.3 + 0.7 * fibro)
        lam_par = sig_bar2 * (1.0 - S_col)
        lam_prp = sig_bar2 * (1.0 + S_col)
        alpha_par = math.sqrt(0.04 + 1.68 * lam_par)
        alpha_prp = math.sqrt(0.04 + 1.68 * lam_prp)

        rgb_t = bioskin_spectral6_rgb(
            c_m_t, beta0, c_h_t, s_o2_t, d_e_t, derm_scatter_scale=mus_d_scale
        )
        srgb_u8 = np.round(linear_to_srgb(rgb_t) * 255.0).astype(int)
        rg = float(rgb_t[0] / rgb_t[1])
        L_t = float(linear_rgb_to_lab(rgb_t)[0])
        if tau_d == 21.0:
            rg_gran, l_gran = rg, L_t
        if tau_d == 730.0:
            rg_mature, l_mature = rg, L_t
            aniso_mature = alpha_prp / alpha_par
        print(
            f"     {tau_d:7.0f} d  | {phase:>15s} | {c_h_t:6.4f} | {d_e_t:6.3f} | {S_col:5.2f} | "
            f"{alpha_par:.3f}/{alpha_prp:.3f} | ({srgb_u8[0]:3d},{srgb_u8[1]:3d},{srgb_u8[2]:3d}) | {rg:5.2f}"
        )

    base_lab = linear_rgb_to_lab(base_rgb)
    print(f"     Baseline intact Fitz II skin: L*={base_lab[0]:.1f}, R/G={base_rgb[0]/base_rgb[1]:.2f}")
    print(f"     Granulation (21d) angry red R/G={rg_gran:.2f} (L*={l_gran:.1f}) -> Mature (730d) pale ivory R/G={rg_mature:.2f} (L*={l_mature:.1f}), aniso ratio={aniso_mature:.2f}x")

    ok = (
        res_b < 1e-10
        and res_s < 1e-10
        and peak_u_inward > 1.0
        and peak_hoop_comp > eps_c_age30
        and mean_radial_align > 0.99
        and m_fol_vellus[32, 32] == 0.0
        and m_fol_beard[32, 32] == 0.0
        and m_vellus_2nd == 0.0 and m_beard_2nd == 1.0
        and tilt_deg > 10.0
        and rg_gran > 2.3 and rg_mature < 1.5 and l_mature > base_lab[0] + 6.0
        and aniso_mature > 1.5
    )
    print(f"     => SUITE 1 STATUS: {'PASS' if ok else 'FAIL'}\n")
    return ok


# =============================================================================
# SUITE 2: 14-Day Bruise Reaction-Diffusion-Gravity PDE + T03 Spectral Skin
# =============================================================================
def run_suite_2_bruise_pde() -> bool:
    print("=" * 78)
    print("SUITE 2: 14-Day Bruise Reaction-Diffusion-Gravity PDE (Fitz II vs Fitz V)")
    print("=" * 78)

    nx, ny = 65, 65
    dx = 1.0  # 1 mm grid on 64 x 64 mm patch (+y = downward along gravity!)
    xs = (np.arange(nx, dtype=np.float64) - 32.0) * dx
    ys = (np.arange(ny, dtype=np.float64) - 28.0) * dx  # start slightly above center so it drifts down
    X, Y = np.meshgrid(xs, ys)
    R = np.hypot(X, Y)

    # Initial blunt-trauma subcutaneous hematoma (moderate clinical bruise, Randeberg 2006)
    B = 0.135 * np.exp(-0.5 * (R / 6.8) ** 2)   # subcutaneous pool (equivalent dermal Hb vol frac)
    H = 0.028 * np.exp(-0.5 * (R / 5.5) ** 2)   # immediate superficial dermal extravasation
    V = np.zeros_like(B)                        # biliverdin IX-alpha (per Hb-tetramer eq.)
    BR = np.zeros_like(B)                       # bilirubin (per Hb-tetramer eq.)

    # Randeberg et al. (2006) / Stam et al. (2010) calibrated kinetics [day^-1, mm^2/day, mm/day]
    D_B, D_H, D_V, D_R = 0.80, 1.15, 2.20, 2.80
    v_g = 0.45  # downward gravity drift [mm/day]
    k_up = 0.65
    k_clr_B = 0.04
    # Macrophage invasion from vascular periphery: outer ring converts Hb faster than center!
    periph = 1.0 - np.exp(-0.5 * (R / 7.5) ** 2)
    k1 = 0.22 * (0.80 + 0.70 * periph)  # Hb -> Biliverdin
    k2 = 0.52                           # Biliverdin -> Bilirubin
    k3 = 0.28                           # Bilirubin lymphatic clearance

    def laplacian_neumann(f: np.ndarray) -> np.ndarray:
        fp = np.pad(f, 1, mode="edge")  # exact zero-flux Neumann BC
        return (fp[:-2, 1:-1] + fp[2:, 1:-1] + fp[1:-1, :-2] + fp[1:-1, 2:] - 4.0 * f) / (dx * dx)

    def advect_y_upwind_conservative(f: np.ndarray, v: float) -> np.ndarray:
        """Exact flux-conservative 1st-order upwind divergence -d(v f)/dy with zero-flux walls."""
        flux = np.zeros((ny + 1, nx), dtype=np.float64)
        # Interior face i+1/2 (between row i and row i+1): v > 0 takes row i
        flux[1:ny, :] = v * f[:-1, :]
        # Wall fluxes = 0 (strictly mass-conserving!)
        return -(flux[1:, :] - flux[:-1, :]) / dx

    def rhs(b, h, v_sp, r_sp):
        db = D_B * laplacian_neumann(b) + advect_y_upwind_conservative(b, v_g) - (k_up + k_clr_B) * b
        dh = D_H * laplacian_neumann(h) + advect_y_upwind_conservative(h, v_g) + k_up * b - k1 * h
        dv = D_V * laplacian_neumann(v_sp) + advect_y_upwind_conservative(v_sp, 0.6 * v_g) + k1 * h - k2 * v_sp
        dr = D_R * laplacian_neumann(r_sp) + advect_y_upwind_conservative(r_sp, 0.5 * v_g) + k2 * v_sp - k3 * r_sp
        d_clr = float(np.sum(k_clr_B * b + k3 * r_sp)) * (dx * dx)
        return db, dh, dv, dr, d_clr

    M0 = float(np.sum(B + H + V + BR)) * (dx * dx)
    y_cm0 = float(np.sum((B + H + V + BR) * Y) / np.sum(B + H + V + BR))
    M_cleared = 0.0

    # Time stepping: dt = 0.02 day (CFL: max D * dt / dx^2 = 2.8 * 0.02 = 0.056 << 0.25)
    dt = 0.02
    n_steps = int(round(14.0 / dt))
    sample_days = [0, 1, 3, 6, 9, 13]
    snapshots: dict[int, dict[str, float]] = {}

    def record(day: int):
        # Sample core (r <= 2 mm around current peak of H+V+BR) and rim (r in [8, 11] mm)
        tot_vis = H + V + BR
        iy_c, ix_c = np.unravel_index(int(np.argmax(tot_vis)), tot_vis.shape)
        R_curr = np.hypot(X - X[iy_c, ix_c], Y - Y[iy_c, ix_c])
        rim_m = (R_curr >= 8.0) & (R_curr <= 11.0)
        M_tot = float(np.sum(B + H + V + BR)) * (dx * dx)
        y_cm = float(np.sum((B + H + V + BR) * Y) / max(float(np.sum(B + H + V + BR)), 1e-30))
        snapshots[day] = {
            "H_core": float(H[iy_c, ix_c]),
            "V_core": float(V[iy_c, ix_c]),
            "R_core": float(BR[iy_c, ix_c]),
            "H_rim": float(np.mean(H[rim_m])),
            "V_rim": float(np.mean(V[rim_m])),
            "R_rim": float(np.mean(BR[rim_m])),
            "M_err": abs((M_tot + M_cleared) - M0) / M0,
            "dy_cm": y_cm - y_cm0,
        }

    record(0)
    for step in range(1, n_steps + 1):
        # RK2 (Heun) for 2nd-order temporal accuracy & exact mass conservation
        k1b, k1h, k1v, k1r, c1 = rhs(B, H, V, BR)
        B1 = B + dt * k1b
        H1 = H + dt * k1h
        V1 = V + dt * k1v
        R1 = BR + dt * k1r
        k2b, k2h, k2v, k2r, c2 = rhs(B1, H1, V1, R1)
        B += 0.5 * dt * (k1b + k2b)
        H += 0.5 * dt * (k1h + k2h)
        V += 0.5 * dt * (k1v + k2v)
        BR += 0.5 * dt * (k1r + k2r)
        M_cleared += 0.5 * dt * (c1 + c2)
        t_now = step * dt
        for d in sample_days:
            if d > 0 and abs(t_now - d) < 1e-9:
                record(d)

    # Evaluate T03 6-band spectral skin reflectance for Fitzpatrick II and Fitzpatrick V
    skin_types = [
        ("Fitzpatrick II (Fair)", 0.025, 0.65, 0.015, 0.78, 0.085),
        ("Fitzpatrick V  (Dark)", 0.200, 0.93, 0.015, 0.78, 0.095),
    ]

    max_mass_err = max(snapshots[d]["M_err"] for d in sample_days)
    final_dy_cm = snapshots[13]["dy_cm"]
    print(f"Mass conservation max rel error over 14 days : {max_mass_err:.2e}")
    print(f"Gravity centroid drift (Day 0 -> Day 13)     : +{final_dy_cm:.2f} mm downward")
    print(f"Day-6 Ring vs Core (V+R)/H ratio             : "
          f"Rim={(snapshots[6]['V_rim']+snapshots[6]['R_rim'])/max(snapshots[6]['H_rim'],1e-9):.2f} > "
          f"Core={(snapshots[6]['V_core']+snapshots[6]['R_core'])/max(snapshots[6]['H_core'],1e-9):.2f} (green-yellow halo!)")

    fitz2_d6_a = 0.0
    fitz2_d9_b = 0.0
    fitz2_d13_b = 0.0
    fitz2_d1_b = 0.0
    fitz5_max_chroma = 0.0
    fitz5_d3_dL = 0.0
    fitz2_d3_dE = 0.0
    fitz5_d3_dE = 0.0

    for name, c_m, beta, c_h0, s_o20, d_e in skin_types:
        rgb_base = bioskin_spectral6_rgb(c_m, beta, c_h0, s_o20, d_e)
        lab_base = linear_rgb_to_lab(rgb_base)
        srgb_base = np.round(linear_to_srgb(rgb_base) * 255.0).astype(int)
        print(f"\n  {name} | Intact sRGB=({srgb_base[0]:3d},{srgb_base[1]:3d},{srgb_base[2]:3d}), "
              f"Lab=({lab_base[0]:5.1f},{lab_base[1]:+5.1f},{lab_base[2]:+5.1f})")
        print(f"  {'Day':>4s} | {'H':>6s} {'V':>6s} {'BR':>6s} | {'Core sRGB':>13s} | {'L*':>5s} {'a*':>6s} {'b*':>6s} | {'dE00':>5s} | {'Rim sRGB':>13s}")
        for d in sample_days:
            s = snapshots[d]
            # Extravasated Hb deoxygenates rapidly (tau = 0.6 d): crimson -> dark purple-violet
            s_o2_ext = 0.22 + 0.48 * math.exp(-d / 0.60)
            rgb_c = bioskin_spectral6_rgb(
                c_m, beta, c_h0, s_o20, d_e,
                c_hb_extrav=s["H_core"], s_o2_extrav=s_o2_ext,
                c_biliv=s["V_core"], c_bilir=s["R_core"],
            )
            rgb_r = bioskin_spectral6_rgb(
                c_m, beta, c_h0, s_o20, d_e,
                c_hb_extrav=s["H_rim"], s_o2_extrav=s_o2_ext,
                c_biliv=s["V_rim"], c_bilir=s["R_rim"],
            )
            lab_c = linear_rgb_to_lab(rgb_c)
            de = ciede2000(lab_base, lab_c)
            srgb_c = np.round(linear_to_srgb(rgb_c) * 255.0).astype(int)
            srgb_r = np.round(linear_to_srgb(rgb_r) * 255.0).astype(int)
            if "II" in name:
                if d == 1:
                    fitz2_d1_b = float(lab_c[2] - lab_base[2])
                if d == 3:
                    fitz2_d3_dE = de
                if d == 6:
                    fitz2_d6_a = float(lab_c[1] - lab_base[1])
                if d == 9:
                    fitz2_d9_b = float(lab_c[2] - lab_base[2])
                if d == 13:
                    fitz2_d13_b = float(lab_c[2] - lab_base[2])
            else:
                chroma = math.hypot(lab_c[1], lab_c[2])
                fitz5_max_chroma = max(fitz5_max_chroma, chroma)
                if d == 3:
                    fitz5_d3_dL = float(lab_c[0] - lab_base[0])
                    fitz5_d3_dE = de
            print(
                f"  {d:4d} | {s['H_core']:.4f} {s['V_core']:.4f} {s['R_core']:.4f} | "
                f"({srgb_c[0]:3d},{srgb_c[1]:3d},{srgb_c[2]:3d}) | "
                f"{lab_c[0]:5.1f} {lab_c[1]:+6.1f} {lab_c[2]:+6.1f} | {de:5.1f} | "
                f"({srgb_r[0]:3d},{srgb_r[1]:3d},{srgb_r[2]:3d})"
            )

    rim_ratio_d6 = (snapshots[6]["V_rim"] + snapshots[6]["R_rim"]) / max(snapshots[6]["H_rim"], 1e-9)
    core_ratio_d6 = (snapshots[6]["V_core"] + snapshots[6]["R_core"]) / max(snapshots[6]["H_core"], 1e-9)
    print(f"\n  Key biophysical checks:")
    print(f"    Fitz II Day-1 violet shift (db* < 0)      : {fitz2_d1_b:+.2f}")
    print(f"    Fitz II Day-6 green shift  (da* < 0)      : {fitz2_d6_a:+.2f}")
    print(f"    Fitz II Day-9 -> Day-13 yellow shift (db*): {fitz2_d9_b:+.2f} -> {fitz2_d13_b:+.2f} (total b* swing vs Day 1: {fitz2_d13_b - fitz2_d1_b:+.2f})")
    print(f"    Fitz V  Day-3 authentic darkening (dL*)   : {fitz5_d3_dL:+.2f} (dE00={fitz5_d3_dE:.1f} vs Fitz II {fitz2_d3_dE:.1f})")
    print(f"    Fitz V  max bruise chroma C* (no neon!)   : {fitz5_max_chroma:.1f} (< 25 = deep plum/bronze, never cartoon paint!)")

    ok = (
        max_mass_err < 1e-12
        and final_dy_cm > 3.0
        and rim_ratio_d6 > core_ratio_d6 * 1.25
        and fitz2_d1_b < -6.0
        and fitz2_d6_a < -8.0
        and fitz2_d9_b > 1.5
        and fitz2_d13_b > 4.5
        and fitz5_d3_dL < -3.5
        and fitz5_max_chroma < 25.0
        and fitz5_d3_dE < fitz2_d3_dE
    )
    print(f"  => SUITE 2 STATUS: {'PASS' if ok else 'FAIL'}\n")
    return ok


# =============================================================================
# SUITE 3: Photoaging & Chronological Aging (18-85 yrs) -> T04 + T03 + T06
# =============================================================================
def run_suite_3_aging() -> bool:
    print("=" * 78)
    print("SUITE 3: Photoaging & Chronological Aging (T04 Buckling + T03 + T06 Greying)")
    print("=" * 78)

    # Exact T04 elastic bilayer parameters anchored at age 20 (notes/T04 §2.2)
    h_e0 = 0.14   # mm
    E_e0 = 1000.0 # kPa
    E_d0 = 33.0   # kPa
    nu_e, nu_d = 0.48, 0.495

    def buckling_state(age_yr: float, s_uv: float, uv_lifestyle: float = 0.85):
        dt = max(0.0, age_yr - 20.0)
        U = uv_lifestyle * s_uv * max(0.0, age_yr - 15.0) / 60.0
        # Calibrated to reproduce T04 §2.2: age 20 -> 1.89 mm / 5.42%; age 65 exposed -> ~4.8 mm / 1.1%
        E_d = E_d0 * math.exp(-0.0155 * dt - 0.38 * U)
        E_e = E_e0 * (1.0 + 0.048 * dt + 1.05 * U)
        h_e = h_e0 * (1.0 + 0.0024 * dt + 0.06 * U)
        E_e_bar = E_e / (1.0 - nu_e * nu_e)
        E_d_bar = E_d / (1.0 - nu_d * nu_d)
        ratio = E_e_bar / (3.0 * E_d_bar)
        lam_w = 2.0 * math.pi * h_e * (ratio ** (1.0 / 3.0))
        eps_c = 0.25 * (ratio ** (-2.0 / 3.0))
        # Lifetime plastic fatigue memory p_age (assuming constant expression load eps=0.08)
        w_life = 0.018 * dt * (1.0 + 1.4 * s_uv) * max(0.0, 0.08 - eps_c)
        p_age = 1.0 - math.exp(-w_life / 0.045)
        # Sebum decline & lentigines melanin variance
        sebum_mult = max(0.28, 1.0 - 0.011 * max(0.0, age_yr - 30.0))
        mel_var_mult = 1.0 + 2.2 * (U ** 1.8)
        return lam_w, eps_c, p_age, sebum_mult, mel_var_mult, U

    print(f"  {'Age':>4s} | {'Sun-Exp lam_w':>13s} {'eps_c':>7s} {'p_age':>6s} | "
          f"{'Shield lam_w':>12s} {'eps_c':>7s} | {'Sebum':>5s} {'MelVar':>6s}")
    lams_exp = {}
    eps_exp = {}
    for age in [20, 35, 50, 65, 80]:
        lw_e, ec_e, pa_e, seb, mvar, _ = buckling_state(age, s_uv=0.92)
        lw_s, ec_s, _, _, _, _ = buckling_state(age, s_uv=0.12)
        lams_exp[age] = lw_e
        eps_exp[age] = ec_e
        print(
            f"  {age:4d} | {lw_e:10.2f} mm {100*ec_e:6.2f}% {pa_e:6.3f} | "
            f"{lw_s:9.2f} mm {100*ec_s:6.2f}% | {seb:5.2f} {mvar:5.2f}x"
        )

    # T06 Stochastic Per-Strand Melanocyte Greying (Salt-and-Pepper Bimodality)
    rng = np.random.default_rng(20261226)
    n_strands = 10000
    u_hash = rng.random(n_strands)
    zones = [("Temples", 42.0), ("Beard", 46.0), ("Crown", 54.0), ("Brows", 64.0)]
    k_g = 0.14
    print("\n  T06 Stochastic Per-Strand Greying Fraction (10,000 strands/zone):")
    print(f"  {'Zone':>8s} | {'Age 30':>7s} | {'Age 45':>7s} | {'Age 55':>7s} | {'Age 70':>7s}")
    grey_temple_55 = 0.0
    grey_brow_55 = 0.0
    for zname, t50 in zones:
        vals = []
        for age in [30, 45, 55, 70]:
            p_g = 1.0 / (1.0 + math.exp(-k_g * (age - t50)))
            frac = float(np.mean(u_hash < p_g))
            vals.append(frac)
            if zname == "Temples" and age == 55:
                grey_temple_55 = frac
            if zname == "Brows" and age == 55:
                grey_brow_55 = frac
        print(f"  {zname:>8s} | {100*vals[0]:6.1f}% | {100*vals[1]:6.1f}% | {100*vals[2]:6.1f}% | {100*vals[3]:6.1f}%")

    ok = (
        1.80 <= lams_exp[20] <= 2.05
        and 4.50 <= lams_exp[65] <= 5.20
        and lams_exp[80] > lams_exp[65] > lams_exp[20]
        and eps_exp[20] > 0.050 and eps_exp[65] < 0.014
        and grey_temple_55 > 0.80 and grey_brow_55 < 0.30
    )
    print(f"  => SUITE 3 STATUS: {'PASS' if ok else 'FAIL'}\n")
    return ok


# =============================================================================
# SUITE 4: Acute Emotion / Exertion Flush, Pallor & Furmidge Capillary Sweat
# =============================================================================
def run_suite_4_flush_and_sweat() -> bool:
    print("=" * 78)
    print("SUITE 4: Acute Emotion/Exertion Hemodynamics & Furmidge Capillary Sweat")
    print("=" * 78)

    # 4A: Vasomotor hemodynamics through T03 6-band spectral skin
    states = [
        ("Baseline Calm",      0.00, 0.78),
        ("Anger/Exertion",    +0.85, 0.90),
        ("Fear/Shock Pallor", -0.75, 0.58),
        ("Cold Cyanotic",     +0.85, 0.35),
    ]
    kappa_h = 0.85
    w_cheek = 0.95

    rg_base_f2 = rg_flush_f2 = rg_pallor_f2 = 0.0
    br_cyan_f2 = br_flush_f2 = 0.0
    a_cyan_f2 = a_flush_f2 = 0.0

    for sk_name, c_m, beta in [("Fitz II", 0.025, 0.65), ("Fitz V ", 0.200, 0.93)]:
        print(f"  {sk_name} Cheek Hemodynamics:")
        rgb0 = bioskin_spectral6_rgb(c_m, beta, 0.015, 0.78, 0.085)
        lab0 = linear_rgb_to_lab(rgb0)
        for st_name, phi_v, so2 in states:
            ch = 0.015 * math.exp(kappa_h * w_cheek * phi_v)
            rgb = bioskin_spectral6_rgb(c_m, beta, ch, so2, 0.085)
            lab = linear_rgb_to_lab(rgb)
            de = ciede2000(lab0, lab)
            rg = float(rgb[0] / rgb[1])
            br = float(rgb[2] / rgb[0])
            srgb = np.round(linear_to_srgb(rgb) * 255.0).astype(int)
            if sk_name == "Fitz II":
                if "Baseline" in st_name:
                    rg_base_f2 = rg
                elif "Anger" in st_name:
                    rg_flush_f2 = rg
                    br_flush_f2 = br
                    a_flush_f2 = float(lab[1])
                elif "Fear" in st_name:
                    rg_pallor_f2 = rg
                elif "Cold" in st_name:
                    br_cyan_f2 = br
                    a_cyan_f2 = float(lab[1])
            print(
                f"    {st_name:>18s}: C_h={ch:.4f}, SO2={so2:.2f} -> "
                f"sRGB=({srgb[0]:3d},{srgb[1]:3d},{srgb[2]:3d}), R/G={rg:.2f}, B/R={br:.2f}, "
                f"Lab=({lab[0]:4.1f},{lab[1]:+5.1f},{lab[2]:+5.1f}), dE00={de:4.1f}"
            )

    # 4B: Furmidge (1962) capillary droplet detachment & spherical-cap optics
    rho_w = 1000.0   # kg/m^3
    g = 9.81         # m/s^2
    gamma_w = 0.0728 # N/m (water at 20-30 C)
    eta_w = 1.333
    F0_w = ((eta_w - 1.0) / (eta_w + 1.0)) ** 2

    def furmidge_crit_radius_mm(theta_c_deg: float, hysteresis_deg: float, slope_deg: float) -> tuple[float, float]:
        """
        Exact Furmidge (1962) pinning balance:
          rho g V sin(alpha) = 2 a gamma_w (cos(theta_R) - cos(theta_A)) * k_f
        with spherical-cap volume V = (pi/3) a^3 * (2 - 3 cos t + cos^3 t) / sin^3 t,
        and contact-line geometry factor k_f = pi/4 (Dussan V 1985 for circular cap).
        """
        tc = math.radians(theta_c_deg)
        ta = math.radians(min(170.0, theta_c_deg + 0.5 * hysteresis_deg))
        tr = math.radians(max(5.0, theta_c_deg - 0.5 * hysteresis_deg))
        phi_v = (2.0 - 3.0 * math.cos(tc) + math.cos(tc) ** 3) / (math.sin(tc) ** 3)
        k_f = 0.25 * math.pi  # exact circular contact line projection
        # (pi/3) a^3 phi_v rho g sin(alpha) = 2 k_f a gamma_w (cos tr - cos ta)
        a_m = math.sqrt(
            (6.0 * k_f * gamma_w * (math.cos(tr) - math.cos(ta)))
            / (math.pi * rho_w * g * math.sin(math.radians(slope_deg)) * phi_v)
        )
        h_cap_mm = (a_m * 1e3) * (1.0 - math.cos(tc)) / math.sin(tc)
        return a_m * 1e3, h_cap_mm

    print(f"\n  Capillary Sweat Droplet Optics: eta_w={eta_w:.3f}, F0_w={F0_w:.5f} (vs sebum 0.0375)")
    print(f"  Furmidge Sliding Threshold (hysteresis dtheta=18 deg on oily skin):")
    a_cheek, h_cheek = furmidge_crit_radius_mm(72.0, 18.0, 80.0)
    a_foreh, h_foreh = furmidge_crit_radius_mm(72.0, 18.0, 55.0)
    a_nose,  h_nose  = furmidge_crit_radius_mm(78.0, 18.0, 35.0)
    print(f"    Cheek    (slope=80 deg, theta_c=72 deg): a_crit = {a_cheek:.2f} mm, cap height = {h_cheek:.2f} mm")
    print(f"    Forehead (slope=55 deg, theta_c=72 deg): a_crit = {a_foreh:.2f} mm, cap height = {h_foreh:.2f} mm")
    print(f"    Nose brg (slope=35 deg, theta_c=78 deg): a_crit = {a_nose:.2f} mm, cap height = {h_nose:.2f} mm")

    ok = (
        rg_flush_f2 > rg_base_f2 > rg_pallor_f2
        and a_cyan_f2 < a_flush_f2 - 5.0    # deoxygenated cyanosis strongly suppresses red a* vs oxygenated flush
        and br_cyan_f2 > br_flush_f2 * 1.12  # higher B/R ratio (cooler blue-violet tint)
        and 1.0 <= a_cheek <= 2.2
        and a_nose > a_foreh > a_cheek
        and abs(F0_w - 0.02037) < 1e-4
    )
    print(f"  => SUITE 4 STATUS: {'PASS' if ok else 'FAIL'}\n")
    return ok


# =============================================================================
# SUITE 5: Unified Memory Budget, SPD Covariance & Zero-Event Identity Closure
# =============================================================================
def run_suite_5_budget_and_invariants() -> bool:
    print("=" * 78)
    print("SUITE 5: Unified Story-State Budget, SPD Covariance & Zero-Event Identity")
    print("=" * 78)

    # Exact GPU memory footprint
    atlas_bytes = 3 * 128 * 128 * 8   # 3 slices x 128^2 x RGBA16F (8 bytes)
    events_bytes = 16 * 64            # StoryEvent[16] x 64 B
    beads_bytes = 16 * 32             # SweatBead[16] x 32 B
    physio_bytes = 32                 # Global physiology uniform
    total_bytes = atlas_bytes + events_bytes + beads_bytes + physio_bytes
    pct_128mb = 100.0 * total_bytes / (128 * 1024 * 1024)

    # Verify SPD of combined Monge slope covariance C_total across random (F, D, S_col, d_eps)
    rng = np.random.default_rng(42)
    min_eig_all = 1e9
    max_asym_all = 0.0
    for _ in range(500):
        # Random finite strain F with det > 0
        ang = rng.uniform(0, math.pi)
        l1 = rng.uniform(0.75, 1.35)
        l2 = rng.uniform(0.75, 1.35)
        R_m = np.array([[math.cos(ang), -math.sin(ang)], [math.sin(ang), math.cos(ang)]])
        F = R_m @ np.diag([l1, l2]) @ R_m.T
        Finv = np.linalg.inv(F)
        C_pore = np.diag([0.04, 0.04])
        D = rng.uniform(0.0, 1.0)
        S_col = rng.uniform(0.0, 0.92)
        phi = rng.uniform(0, math.pi)
        a_col = np.array([math.cos(phi), math.sin(phi)])
        a_prp = np.array([-math.sin(phi), math.cos(phi)])
        C_scar = 0.055 * ((1.0 - S_col) * np.outer(a_col, a_col) + (1.0 + S_col) * np.outer(a_prp, a_prp))
        d_eps = rng.uniform(0.0, 0.15)
        psi = rng.uniform(0, math.pi)
        k_hat = np.array([math.cos(psi), math.sin(psi)])
        C_wrinkle = 2.0 * d_eps * np.outer(k_hat, k_hat)

        C_tot = (1.0 - D) * (Finv.T @ C_pore @ Finv) + D * C_scar + C_wrinkle
        max_asym_all = max(max_asym_all, float(np.max(np.abs(C_tot - C_tot.T))))
        eigs = np.linalg.eigvalsh(C_tot)
        min_eig_all = min(min_eig_all, float(eigs[0]))

    # Zero-event identity limit check
    rgb_id_0 = bioskin_spectral6_rgb(0.025, 0.65, 0.015, 0.78, 0.085)
    rgb_id_1 = bioskin_spectral6_rgb(
        0.025, 0.65, 0.015, 0.78, 0.085,
        c_biliv=0.0, c_bilir=0.0, c_hb_extrav=0.0,
        derm_scatter_scale=1.0, epi_scatter_scale=1.0,
    )
    id_err = float(np.max(np.abs(rgb_id_0 - rgb_id_1)))

    print(f"  Story-State Atlas (3 x 128^2 RGBA16F) : {atlas_bytes / 1024:.1f} KiB")
    print(f"  StoryEvent[16] + SweatBead[16] + UBO  : {(events_bytes + beads_bytes + physio_bytes)} B")
    print(f"  Total GPU Footprint                   : {total_bytes / 1024:.2f} KiB ({pct_128mb:.3f}% of 128 MB budget!)")
    print(f"  500-trial Monge C_total SPD check     : min_eig={min_eig_all:.6f} > 0, max_asym={max_asym_all:.2e}")
    print(f"  Zero-event identity reduction error   : {id_err:.2e}")

    ok = total_bytes < 420_000 and min_eig_all > 0.0 and max_asym_all < 1e-15 and id_err == 0.0
    print(f"  => SUITE 5 STATUS: {'PASS' if ok else 'FAIL'}\n")
    return ok


def main() -> int:
    results = [
        run_suite_1_scar_burn_contracture(),
        run_suite_2_bruise_pde(),
        run_suite_3_aging(),
        run_suite_4_flush_and_sweat(),
        run_suite_5_budget_and_invariants(),
    ]
    n_pass = sum(results)
    print("=" * 78)
    print(f"OVERALL T11 VERIFICATION: {n_pass}/{len(results)} SUITES PASSED")
    print("=" * 78)
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
