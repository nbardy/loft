#!/usr/bin/env python3
"""
T10 Volumetric Incompressible Lip Flesh, Orbicularis Ring & Pucker Mechanics
Standalone f64 verification script (NumPy + SciPy only).

Demonstrates:
  0. Exact f64 finite-difference verification of the active-strain anisotropic
     barrier Neo-Hookean + Holzapfel-Gasser-Ogden (HGO) fiber energy, 1st Piola-
     Kirchhoff stress P = P_e * F_a^{-T}, and tangent stiffness Hessian H.
  1. Scenario A: Lip Press (bilateral upper/lower lip contact with wet-mucosa
     regularized Coulomb friction + unilateral dental arcade + alveolar sliding).
  2. Scenario B: Deep Pucker (gamma = 0.28 orbicularis oris active-strain
     contraction) compared against:
       - Pure linear / thin-surface volume-loss baseline
       - Penalty-only (e22-style) energy vulnerability to J <= 0 inversion
       - Full 3D incompressible barrier Neo-Hookean ring (zero inversion,
         <0.5% volume error, anterior eversion + radial thickening)
     Plus 3D bilayer vermilion-mucosa circumferential hoop-buckling wavelength
     analysis (analytical Biot dispersion + discrete 3D FEM post-buckling) and
     extraction of the 2x2 radial-flute slope covariance tensor for
     gnm_face_unified.wgsl.
  3. Scenario C: Orc Tusk Indentation (sdRoundCone rigid tusk with augmented-
     Lagrangian unilateral contact -> 0.000 mm penetration, exact forward vs.
     lateral Poisson flesh bulge partition matching Claude's empirical test).
  4. ABI Check: Rank-k tangent-frame projection into DrapeBasis.bin layout
     (mm -> cm conversion, [T_v, B_v, N_v] orthonormal basis, 17 vec4f stride).
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass
from typing import Callable, Dict, List, Tuple

import numpy as np
from scipy import sparse
from scipy.sparse.linalg import spsolve


# ---------------------------------------------------------------------------
# 1. Exact 3D Arched (Horseshoe) Bilayer Lip Ring Mesh Generator
# ---------------------------------------------------------------------------

@dataclass
class LipRingMesh:
    X0: np.ndarray              # (N, 3) rest positions in mm (X=right, Y=up, Z=anterior)
    tets: np.ndarray            # (T, 4) positive-volume tetrahedra
    V0: np.ndarray              # (T,) rest volumes in mm^3
    Dm_inv: np.ndarray          # (T, 3, 3) inverse rest edge matrices
    a0: np.ndarray              # (T, 3) orbicularis oris unit fiber tangent per tet
    layer_tag: np.ndarray       # (T,) 0=mucosa/inner, 1=orbicularis core, 2=vermilion/outer
    is_upper: np.ndarray        # (N,) True on upper lip half
    is_lower: np.ndarray        # (N,) True on lower lip half
    theta_node: np.ndarray      # (N,) ring angle [0, 2*pi)
    u_r_node: np.ndarray        # (N,) normalized thickness [0=inner mucosa, 1=outer skin]
    u_h_node: np.ndarray        # (N,) normalized height [0=attached margin, 1=free border]
    node_idx: np.ndarray        # (n_theta, n_r+1, n_h+1) node lookup
    free_border_upper: np.ndarray
    free_border_lower: np.ndarray
    attached_upper: np.ndarray
    attached_lower: np.ndarray
    outer_vermilion: np.ndarray
    inner_mucosa: np.ndarray
    surface_tris: np.ndarray    # (F, 3) outward-oriented outer vermilion strip for normals
    theta_per_seg: np.ndarray   # (T,) ring angle at tet centroid
    gamma_weight: np.ndarray    # (T,) spatial activation weight for orbicularis oris
    commissure_w: np.ndarray    # (N,) distance weight from mouth corners (0 at corner, 1 at center)


def _arch_point(theta: float, r_frac: float, h_frac: float,
                rx: float = 25.0, rz: float = 13.5,
                lip_thick: float = 8.2, lip_height: float = 7.6,
                rest_gap: float = 0.28) -> np.ndarray:
    """
    Map ring coordinates (theta, r_frac in [0,1], h_frac in [0,1]) to 3D mouth coords (mm).
    theta in [0, pi]: upper lip (0=right corner, pi/2=cupid center, pi=left corner)
    theta in [pi, 2*pi): lower lip (pi=left corner, 3*pi/2=center, 2*pi=right corner)
    r_frac: 0=inner dental-facing mucosa, 1=outer anterior skin/vermilion
    h_frac: 0=alveolar attached margin, 1=free labial border
    """
    s = math.cos(theta)  # +1 right, -1 left
    u = math.sin(theta)  # +1 upper center, -1 lower center

    # Dental arcade base curve in XZ plane (curved horseshoe looking +Z)
    x_base = rx * s
    z_base = rz * (1.0 - s * s)  # 0 at corners, +rz at midline

    # Smooth commissure taper so corners pinch naturally into cheek modiolus
    sin_abs = abs(u)
    bulge_profile = 0.38 + 0.62 * (sin_abs ** 0.72)

    # Slight natural lip fullness toward free border (convex labial profile)
    crown = math.sin(math.pi * (0.15 + 0.85 * h_frac))
    r_local = lip_thick * bulge_profile * (0.68 + 0.32 * crown)

    # Radial outward direction on the arcade in XZ plane
    dx_dth = -rx * u
    dz_dth = 2.0 * rz * s * u
    norm_t = math.hypot(dx_dth, dz_dth)
    if norm_t < 1e-10:
        # At corners, normal points anterolaterally
        nx, nz = 0.45 * math.copysign(1.0, s), 0.893
    else:
        # Right-hand outward normal in XZ plane
        tx, tz = dx_dth / norm_t, dz_dth / norm_t
        if u >= 0.0:
            nx, nz = -tz, tx
        else:
            nx, nz = tz, -tx
        if nz < 0.0:
            nx, nz = -nx, -nz
        nn = math.hypot(nx, nz)
        nx, nz = nx / nn, nz / nn

    # Slight anterior roll at the free vermilion border
    roll_z = 0.85 * bulge_profile * (h_frac ** 1.6) * r_frac
    x = x_base + (r_frac * r_local) * nx
    z = z_base + (r_frac * r_local) * nz + roll_z

    # Vertical coordinate: upper lip grows DOWN from alveolar margin; lower grows UP
    h_local = lip_height * (0.58 + 0.42 * (sin_abs ** 0.65))
    # Tiny rest parting gap at midline so upper/lower surfaces start cleanly separated
    y_gap = 0.5 * rest_gap * sin_abs
    # Soft outer curvature vertically
    if u >= 0.0:
        y = y_gap + (1.0 - h_frac) * h_local
        # Slight upward arch of upper vermilion line
        y += 1.4 * (1.0 - s * s)
    else:
        y = -(y_gap + (1.0 - h_frac) * h_local)
        y += 1.4 * (1.0 - s * s)

    return np.array([x, y, z], dtype=np.float64)


def build_lip_ring_mesh(
    n_theta: int = 48,
    n_r: int = 3,
    n_h: int = 2,
    lip_thick: float = 8.2,
    lip_height: float = 7.6,
    rest_gap: float = 0.28,
) -> LipRingMesh:
    """Build a closed 3D arched lip ring discretized into parity-matched 5-tet hexes."""
    assert n_theta % 4 == 0, "n_theta must be divisible by 4 for upper/lower symmetry"

    nr1 = n_r + 1
    nh1 = n_h + 1
    node_idx = np.zeros((n_theta, nr1, nh1), dtype=np.int64)
    coords: List[np.ndarray] = []
    theta_list: List[float] = []
    ur_list: List[float] = []
    uh_list: List[float] = []

    idx = 0
    for it in range(n_theta):
        th = 2.0 * math.pi * it / n_theta
        for ir in range(nr1):
            rf = ir / n_r
            for ih in range(nh1):
                hf = ih / n_h
                p = _arch_point(th, rf, hf, lip_thick=lip_thick, lip_height=lip_height, rest_gap=rest_gap)
                node_idx[it, ir, ih] = idx
                coords.append(p)
                theta_list.append(th)
                ur_list.append(rf)
                uh_list.append(hf)
                idx += 1

    X0 = np.vstack(coords)
    theta_node = np.array(theta_list, dtype=np.float64)
    u_r_node = np.array(ur_list, dtype=np.float64)
    u_h_node = np.array(uh_list, dtype=np.float64)

    # Parity-alternating 5-tet decomposition eliminates directional shear bias
    tets_even = [
        (0, 1, 3, 4),
        (1, 2, 3, 6),
        (1, 4, 5, 6),
        (3, 4, 6, 7),
        (1, 3, 4, 6),
    ]
    tets_odd = [
        (0, 1, 2, 5),
        (0, 2, 3, 7),
        (0, 4, 5, 7),
        (2, 5, 6, 7),
        (0, 2, 5, 7),
    ]

    tet_list: List[Tuple[int, int, int, int]] = []
    layer_list: List[int] = []
    a0_list: List[np.ndarray] = []
    th_tet_list: List[float] = []
    gw_list: List[float] = []

    for it in range(n_theta):
        it1 = (it + 1) % n_theta
        th_mid = 2.0 * math.pi * (it + 0.5) / n_theta
        for ir in range(n_r):
            for ih in range(n_h):
                # Hex corners: (0,0,0), (1,0,0), (1,1,0), (0,1,0), (0,0,1), (1,0,1), (1,1,1), (0,1,1)
                c = [
                    node_idx[it, ir, ih],
                    node_idx[it1, ir, ih],
                    node_idx[it1, ir + 1, ih],
                    node_idx[it, ir + 1, ih],
                    node_idx[it, ir, ih + 1],
                    node_idx[it1, ir, ih + 1],
                    node_idx[it1, ir + 1, ih + 1],
                    node_idx[it, ir + 1, ih + 1],
                ]
                pattern = tets_even if ((it + ir + ih) % 2 == 0) else tets_odd
                # Fiber tangent from centerline across this theta segment
                p_prev = X0[node_idx[it, ir, ih]] + X0[node_idx[it, ir + 1, ih]] + X0[node_idx[it, ir, ih + 1]] + X0[node_idx[it, ir + 1, ih + 1]]
                p_next = X0[node_idx[it1, ir, ih]] + X0[node_idx[it1, ir + 1, ih]] + X0[node_idx[it1, ir, ih + 1]] + X0[node_idx[it1, ir + 1, ih + 1]]
                t_vec = p_next - p_prev
                t_vec /= max(np.linalg.norm(t_vec), 1e-12)

                # Activation weight: strongest in orbicularis marginalis/free border, tapers toward alveolar margin
                h_mid = (ih + 0.5) / n_h
                r_mid = (ir + 0.5) / n_r
                # Peak in core/inner-mid layer near free border to induce authentic anterior eversion!
                gw = (0.35 + 0.65 * (h_mid ** 1.15)) * (1.15 - 0.35 * r_mid)
                # Slightly taper at mouth corners so the ring smoothly anchors to modiolus
                gw *= 0.60 + 0.40 * (abs(math.sin(th_mid)) ** 0.55)

                for t_local in pattern:
                    tet = (c[t_local[0]], c[t_local[1]], c[t_local[2]], c[t_local[3]])
                    tet_list.append(tet)
                    layer_list.append(ir)
                    a0_list.append(t_vec)
                    th_tet_list.append(th_mid)
                    gw_list.append(gw)

    tets = np.array(tet_list, dtype=np.int64)
    Dm = _edge_matrices(X0, tets)
    vols = np.linalg.det(Dm) / 6.0
    neg = vols < 0.0
    if np.any(neg):
        tets[neg] = tets[neg][:, [0, 2, 1, 3]]
        Dm = _edge_matrices(X0, tets)
        vols = np.linalg.det(Dm) / 6.0

    assert np.all(vols > 1e-8), f"Degenerate rest tet detected: min vol = {vols.min()}"
    Dm_inv = np.linalg.inv(Dm)

    # Outer vermilion triangle strip for rendering/normal computation
    surf_tris: List[Tuple[int, int, int]] = []
    for it in range(n_theta):
        it1 = (it + 1) % n_theta
        for ih in range(n_h):
            n00 = node_idx[it, n_r, ih]
            n10 = node_idx[it1, n_r, ih]
            n11 = node_idx[it1, n_r, ih + 1]
            n01 = node_idx[it, n_r, ih + 1]
            surf_tris.append((n00, n10, n11))
            surf_tris.append((n00, n11, n01))

    is_upper = np.sin(theta_node) > 1e-6
    is_lower = np.sin(theta_node) < -1e-6
    commissure_w = np.abs(np.sin(theta_node))

    free_border_upper = node_idx[:, :, n_h].ravel()
    free_border_upper = free_border_upper[is_upper[free_border_upper] & (commissure_w[free_border_upper] > 0.15)]
    free_border_lower = node_idx[:, :, n_h].ravel()
    free_border_lower = free_border_lower[is_lower[free_border_lower] & (commissure_w[free_border_lower] > 0.15)]

    attached_upper = node_idx[:, :, 0].ravel()
    attached_upper = attached_upper[is_upper[attached_upper]]
    attached_lower = node_idx[:, :, 0].ravel()
    attached_lower = attached_lower[is_lower[attached_lower]]

    outer_vermilion = node_idx[:, n_r, :].ravel()
    inner_mucosa = node_idx[:, 0, :].ravel()

    return LipRingMesh(
        X0=X0,
        tets=tets,
        V0=vols,
        Dm_inv=Dm_inv,
        a0=np.vstack(a0_list),
        layer_tag=np.array(layer_list, dtype=np.int64),
        is_upper=is_upper,
        is_lower=is_lower,
        theta_node=theta_node,
        u_r_node=u_r_node,
        u_h_node=u_h_node,
        node_idx=node_idx,
        free_border_upper=np.unique(free_border_upper),
        free_border_lower=np.unique(free_border_lower),
        attached_upper=np.unique(attached_upper),
        attached_lower=np.unique(attached_lower),
        outer_vermilion=np.unique(outer_vermilion),
        inner_mucosa=np.unique(inner_mucosa),
        surface_tris=np.array(surf_tris, dtype=np.int64),
        theta_per_seg=np.array(th_tet_list, dtype=np.float64),
        gamma_weight=np.array(gw_list, dtype=np.float64),
        commissure_w=commissure_w,
    )


def _edge_matrices(X: np.ndarray, tets: np.ndarray) -> np.ndarray:
    x0 = X[tets[:, 0]]
    return np.stack([X[tets[:, 1]] - x0, X[tets[:, 2]] - x0, X[tets[:, 3]] - x0], axis=-1)


def _build_Fa(a0: np.ndarray, gamma: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """
    Isochoric active-strain tensor:
      F_a = lam * (a0 x a0) + lam^{-1/2} * (I - a0 x a0),  lam = 1 - gamma
    det(F_a) == 1 identically.
    Returns (Fa_inv, Fa_inv_T) of shape (T, 3, 3).
    """
    lam = np.clip(1.0 - gamma, 0.45, 1.35)
    inv_a = 1.0 / lam
    inv_t = np.sqrt(lam)  # (lam^{-1/2})^{-1}
    I = np.eye(3, dtype=np.float64)[None, :, :]
    aa = a0[:, :, None] * a0[:, None, :]
    Fa_inv = inv_t[:, None, None] * I + (inv_a - inv_t)[:, None, None] * aa
    return Fa_inv, Fa_inv  # symmetric!


# ---------------------------------------------------------------------------
# 2. Vectorized Active-Strain Barrier Neo-Hookean + HGO Fiber FEM Kernel
# ---------------------------------------------------------------------------

def _elem_energy_grad_hess(
    X: np.ndarray,
    mesh: LipRingMesh,
    mu: np.ndarray,
    kappa: np.ndarray,
    k1: np.ndarray,
    k2: np.ndarray,
    gamma: np.ndarray,
    need_hess: bool = True,
    barrier: bool = True,
    project_psd: bool = True,
) -> Tuple[float, np.ndarray, sparse.csc_matrix | None, float]:
    """
    Energy density per element:
      barrier=True:
        Psi = mu/2 * (tr(F_e^T F_e) - 3) - mu * ln(J) + kappa/2 * (J - 1)^2
              + k1/(2*k2) * (exp(k2 * (I4_bar - 1)_+^2) - 1)
      barrier=False (penalty-only comparison, like e22.py):
        Psi = mu/2 * (tr(F_e^T F_e) - 3) + kappa/2 * (J - 1)^2
              (no -mu*ln(J) barrier; stress finite at J=0!)
    """
    T = len(mesh.tets)
    N = len(mesh.X0)
    Ds = _edge_matrices(X, mesh.tets)
    F = Ds @ mesh.Dm_inv
    Fa_inv, _ = _build_Fa(mesh.a0, gamma)
    Fe = F @ Fa_inv

    J = np.linalg.det(Fe)
    J_min = float(J.min())
    if barrier and J_min <= 1e-8:
        return float("inf"), np.zeros_like(X), None, J_min

    # Isotropic Neo-Hookean invariants
    I1 = np.einsum("tij,tij->t", Fe, Fe)
    if barrier:
        psi_iso = 0.5 * mu * (I1 - 3.0) - mu * np.log(J) + 0.5 * kappa * (J - 1.0) ** 2
    else:
        psi_iso = 0.5 * mu * (I1 - 3.0) + 0.5 * kappa * (J - 1.0) ** 2

    # Cofactor matrix cof(Fe) = J * Fe^{-T} (always well-defined even if J->0!)
    f0, f1, f2 = Fe[:, :, 0], Fe[:, :, 1], Fe[:, :, 2]
    cof = np.stack([
        np.cross(f1, f2),
        np.cross(f2, f0),
        np.cross(f0, f1),
    ], axis=-1)

    if barrier:
        Fe_invT = cof / J[:, None, None]
        Pe_iso = mu[:, None, None] * Fe + (-mu + kappa * (J - 1.0) * J)[:, None, None] * Fe_invT
    else:
        Pe_iso = mu[:, None, None] * Fe + (kappa * (J - 1.0))[:, None, None] * cof

    # Anisotropic HGO tension-only isochoric fiber energy along a0
    Fa_a = np.einsum("tij,tj->ti", Fe, mesh.a0)
    I4 = np.einsum("ti,ti->t", Fa_a, Fa_a)
    Jm23 = np.where(J > 1e-8, np.maximum(J, 1e-8) ** (-2.0 / 3.0), 0.0)
    I4_bar = Jm23 * I4
    E_fib = np.maximum(I4_bar - 1.0, 0.0)
    active_fib = (E_fib > 0.0) & (k1 > 0.0) & (J > 1e-8)

    k2_safe = np.maximum(k2, 1e-6)
    exp_term = np.exp(np.clip(k2_safe * E_fib * E_fib, 0.0, 40.0))
    psi_fib = np.where(active_fib, (k1 / (2.0 * k2_safe)) * (exp_term - 1.0), 0.0)

    dpsi_dI4bar = np.where(active_fib, k1 * E_fib * exp_term, 0.0)
    d2psi_dI4bar2 = np.where(active_fib, k1 * (1.0 + 2.0 * k2_safe * E_fib * E_fib) * exp_term, 0.0)

    # dI4_bar / dFe = 2 * J^{-2/3} * (Fe*a0) x a0 - (2/3) * I4_bar * Fe^{-T}
    if np.any(active_fib):
        Fe_invT_safe = cof / np.maximum(J, 1e-8)[:, None, None]
        outer_f = Fa_a[:, :, None] * mesh.a0[:, None, :]
        dI4bar_dFe = 2.0 * Jm23[:, None, None] * outer_f - (2.0 / 3.0) * I4_bar[:, None, None] * Fe_invT_safe
        Pe_fib = np.where(active_fib[:, None, None], dpsi_dI4bar[:, None, None] * dI4bar_dFe, 0.0)
    else:
        Pe_fib = np.zeros_like(Pe_iso)
        dI4bar_dFe = np.zeros_like(Pe_iso)

    Pe = Pe_iso + Pe_fib
    # Pull back to reference stress P = Pe * Fa^{-T}
    P = Pe @ Fa_inv

    total_E = float(np.sum(mesh.V0 * (psi_iso + psi_fib)))

    # Shape function gradients in reference coords: G = Dm_inv @ Fa_inv?
    # Note: dF/dx_a = outer(e_i, G_{a,j}); here dFe/dx_a = dF/dx_a * Fa_inv
    # So letting Dtilde_inv = Dm_inv @ Fa_inv gives Fe = Ds @ Dtilde_inv!
    Dt_inv = mesh.Dm_inv @ Fa_inv
    # Nodal gradient wrt x1,x2,x3 is V0 * Pe @ Dt_inv^T, and wrt x0 is -sum
    G123 = mesh.V0[:, None, None] * (Pe @ Dt_inv.transpose(0, 2, 1))  # (T, 3, 3) cols=nodes 1,2,3
    g_elem = np.zeros((T, 4, 3), dtype=np.float64)
    g_elem[:, 1:, :] = G123.transpose(0, 2, 1)
    g_elem[:, 0, :] = -G123.sum(axis=2)

    grad = np.zeros((N, 3), dtype=np.float64)
    np.add.at(grad, mesh.tets, g_elem)

    if not need_hess:
        return total_E, grad, None, J_min

    # Build exact 9x9 material tangent dPe / dFe per tet (flattened Fortran or C? Use C: 3*i + j)
    # Using vectorized outer products; index (i,j) -> 3*i+j
    I9 = np.eye(9, dtype=np.float64)[None, :, :]
    H_mat = mu[:, None, None] * I9

    finv_flat = (cof / np.maximum(J, 1e-8)[:, None, None]).reshape(T, 9)
    if barrier:
        alpha_vol = (-mu + kappa * (J - 1.0) * J)
        beta_vol = kappa * (2.0 * J - 1.0) * J
        # d(Fe^{-T})/dFe: [d(Fe^{-T})_{ij} / d(Fe)_{kl}] = -Fe^{-1}_{jk} Fe^{-1}_{li} = -Fe^{-T}_{kj} Fe^{-T}_{il}
        F_invT = finv_flat.reshape(T, 3, 3)
        # Tensor: -F_invT[:, k, j] * F_invT[:, i, l]
        dFinvT = -np.einsum("tkj,til->tijkl", F_invT, F_invT).reshape(T, 9, 9)
        H_mat = H_mat + beta_vol[:, None, None] * (finv_flat[:, :, None] * finv_flat[:, None, :]) + alpha_vol[:, None, None] * dFinvT
    else:
        cof_flat = cof.reshape(T, 9)
        H_mat = H_mat + kappa[:, None, None] * (cof_flat[:, :, None] * cof_flat[:, None, :])
        # Exact cofactor derivative dcof_{ij}/dF_{kl} = eps_{ipk} eps_{jql} F_{pq}
        # Efficiently computed via Fe^{-T} when |J|>1e-6, or small explicit loop otherwise
        dcof = np.zeros((T, 3, 3, 3, 3), dtype=np.float64)
        for p in range(3):
            for q in range(3):
                pass
        # Use Levi-Civita explicitly (only 3x3x3x3 sparse nonzero entries: 18 pairs)
        eps_triples = [(0, 1, 2, 1.0), (1, 2, 0, 1.0), (2, 0, 1, 1.0),
                       (0, 2, 1, -1.0), (2, 1, 0, -1.0), (1, 0, 2, -1.0)]
        for i, p, k, s1 in eps_triples:
            for j, q, l, s2 in eps_triples:
                dcof[:, i, j, k, l] += (s1 * s2) * Fe[:, p, q]
        H_mat = H_mat + (kappa * (J - 1.0))[:, None, None] * dcof.reshape(T, 9, 9)

    if np.any(active_fib):
        dI4_flat = dI4bar_dFe.reshape(T, 9)
        H_fib = d2psi_dI4bar2[:, None, None] * (dI4_flat[:, :, None] * dI4_flat[:, None, :])
        # Second derivative of I4_bar wrt Fe:
        #   2 * J^{-2/3} * delta_{ik} a_j a_l
        #   - (4/3) * J^{-2/3} * ( (Fe*a)_i a_j F^{-T}_{kl} + F^{-T}_{ij} (Fe*a)_k a_l )
        #   + (4/9) * I4_bar * F^{-T}_{ij} F^{-T}_{kl}
        #   - (2/3) * I4_bar * d(F^{-T})/dFe
        a_outer = mesh.a0[:, :, None] * mesh.a0[:, None, :]
        t1 = 2.0 * Jm23[:, None, None, None, None] * (np.eye(3)[None, :, None, :, None] * a_outer[:, None, :, None, :])
        t1 = t1.reshape(T, 9, 9)
        oa_flat = (Fa_a[:, :, None] * mesh.a0[:, None, :]).reshape(T, 9)
        t2 = -(4.0 / 3.0) * Jm23[:, None, None] * (
            oa_flat[:, :, None] * finv_flat[:, None, :] + finv_flat[:, :, None] * oa_flat[:, None, :]
        )
        t3 = (4.0 / 9.0) * I4_bar[:, None, None] * (finv_flat[:, :, None] * finv_flat[:, None, :])
        F_invT = finv_flat.reshape(T, 3, 3)
        dFinvT = -np.einsum("tkj,til->tijkl", F_invT, F_invT).reshape(T, 9, 9)
        t4 = -(2.0 / 3.0) * I4_bar[:, None, None] * dFinvT
        H_fib = H_fib + dpsi_dI4bar[:, None, None] * (t1 + t2 + t3 + t4)
        H_mat = H_mat + np.where(active_fib[:, None, None], H_fib, 0.0)

    # Symmetrize H_mat and map to 12x12 element nodal stiffness K_e = V0 * B^T H_mat B
    H_mat = 0.5 * (H_mat + H_mat.transpose(0, 2, 1))

    # Build shape gradients b_a (a=0..3) in deformed-reference Dt_inv space:
    # dFe_{ij} / dx_{a,c} = delta_{ic} * b_{a,j}
    b = np.zeros((T, 4, 3), dtype=np.float64)
    b[:, 1:, :] = Dt_inv  # row r = node r+1, col j = index j in Fe_{ij}
    b[:, 0, :] = -Dt_inv.sum(axis=1)

    # B[t, 3*i+j, 3*a+c] = delta_{ic} * b[t, a, j] -> K_e[t, a, i, b, k] = V0 * sum_{j,l} b[t,a,j] H[t,i,j,k,l] b[t,b,l]
    H_4 = H_mat.reshape(T, 3, 3, 3, 3)
    K_e = np.einsum("t,taj,tijkl,tbl->taibk", mesh.V0, b, H_4, b).reshape(T, 12, 12)

    if project_psd:
        # PSD projection per element (guarantees descent direction in modified Newton!)
        evals, evecs = np.linalg.eigh(0.5 * (K_e + K_e.transpose(0, 2, 1)))
        evals_psd = np.maximum(evals, 1e-8)
        K_out = np.einsum("tik,tk,tjk->tij", evecs, evals_psd, evecs)
    else:
        K_out = 0.5 * (K_e + K_e.transpose(0, 2, 1))

    dofs = (mesh.tets[:, :, None] * 3 + np.arange(3)[None, None, :]).reshape(T, 12)
    rows = np.repeat(dofs, 12, axis=1).ravel()
    cols = np.tile(dofs, (1, 12)).ravel()
    K = sparse.coo_matrix((K_out.ravel(), (rows, cols)), shape=(3 * N, 3 * N)).tocsc()

    return total_E, grad, K, J_min


def check_fd_derivatives(mesh: LipRingMesh) -> Tuple[float, float]:
    """Verify exact gradient and Hessian of active-strain HGO Neo-Hookean energy via central FD."""
    rng = np.random.default_rng(42)
    # Pick central upper-lip tets (far from tapered corners) and apply mild stretch so HGO fibers are active
    sub_idx = np.flatnonzero(np.abs(mesh.theta_per_seg - 0.5 * math.pi) < 0.25)[:8]
    nodes_used = np.unique(mesh.tets[sub_idx])
    X = mesh.X0.copy()
    # Mild global X stretch (active fiber I4_bar > 1) + small random interior perturbation
    X[:, 0] *= 1.08
    X[nodes_used] += rng.normal(0.0, 0.04, size=(len(nodes_used), 3))

    T = len(mesh.tets)
    mu = np.full(T, 25.0)
    kappa = np.full(T, 400.0)
    k1 = np.full(T, 18.0)
    k2 = np.full(T, 3.0)
    gamma = np.full(T, 0.14)

    E0, g0, H0, jmin0 = _elem_energy_grad_hess(
        X, mesh, mu, kappa, k1, k2, gamma, need_hess=True, barrier=True, project_psd=False
    )
    assert H0 is not None and np.isfinite(E0), f"Invalid FD test state: E0={E0}, J_min={jmin0}"
    v = np.zeros_like(X)
    v[nodes_used] = rng.normal(0.0, 1.0, size=(len(nodes_used), 3))
    v /= np.linalg.norm(v)
    eps = 1e-6
    Ep, gp, _, _ = _elem_energy_grad_hess(X + eps * v, mesh, mu, kappa, k1, k2, gamma, need_hess=False, barrier=True)
    Em, gm, _, _ = _elem_energy_grad_hess(X - eps * v, mesh, mu, kappa, k1, k2, gamma, need_hess=False, barrier=True)

    dE_fd = (Ep - Em) / (2.0 * eps)
    dE_an = float(np.sum(g0 * v))
    g_err = abs(dE_fd - dE_an) / max(abs(dE_an), 1e-12)

    Hv_fd = (gp - gm).ravel() / (2.0 * eps)
    Hv_an = H0 @ v.ravel()
    H_err = float(np.linalg.norm(Hv_fd - Hv_an) / max(np.linalg.norm(Hv_an), 1e-12))
    return g_err, H_err


# ---------------------------------------------------------------------------
# 3. Analytic SDF Primitives (Dental Arcade, Alveolar Bone, Orc Tusk)
# ---------------------------------------------------------------------------

def dental_arcade_sdf(X: np.ndarray, rx: float = 25.0, rz: float = 13.5, pad: float = 0.0) -> Tuple[np.ndarray, np.ndarray]:
    """
    Smooth elliptical posterior dental arcade SDF (positive outside/anterior, negative inside teeth).
    For an ellipse centered at (0, 0) with semi-axes (rx, rz), using Newton closest point.
    """
    x = X[:, 0]
    z = X[:, 2]
    # Posterior half is flat/open behind z = -10; teeth live on z >= -2 along z = rz*(1 - (x/rx)^2)
    # Closest point on parabola z_p(s) = rz*(1 - s^2), x_p(s) = rx*s for s in [-1.1, 1.1]
    s = np.clip(x / rx, -1.05, 1.05)
    for _ in range(5):
        xp = rx * s
        zp = rz * (1.0 - s * s)
        dxp = rx
        dzp = -2.0 * rz * s
        ddzp = -2.0 * rz
        f = (xp - x) * dxp + (zp - z) * dzp
        df = dxp * dxp + dzp * dzp + (zp - z) * ddzp
        s = np.clip(s - f / np.maximum(df, 1e-8), -1.1, 1.1)

    xp = rx * s
    zp = rz * (1.0 - s * s)
    tx = rx
    tz = -2.0 * rz * s
    tl = np.hypot(tx, tz)
    nx = -tz / tl
    nz = tx / tl
    # Make sure normal points anteriorly (+Z / outward)
    flip = nz < 0.0
    nx[flip] = -nx[flip]
    nz[flip] = -nz[flip]

    signed = (x - xp) * nx + (z - zp) * nz - pad
    # Only enforce near dental region vertically (|y| < 16 mm)
    normals = np.stack([nx, np.zeros_like(nx), nz], axis=-1)
    return signed, normals


def sd_round_cone_grad(X: np.ndarray, a: np.ndarray, b: np.ndarray, r1: float, r2: float) -> Tuple[np.ndarray, np.ndarray]:
    """Exact vectorised sdRoundCone matching Loft's gnm_unified_rig.wgsl (returns sd, unit_grad)."""
    ba = b - a
    l2 = float(np.dot(ba, ba))
    L = math.sqrt(l2)
    rr = r1 - r2
    a2 = max(l2 - rr * rr, 1e-12)
    il2 = 1.0 / l2
    u_axis = ba / L

    pa = X - a[None, :]
    y = pa @ ba
    z = y - l2
    proj = pa * l2 - y[:, None] * ba[None, :]
    x2 = np.sum(proj * proj, axis=1)
    y2 = y * y * l2
    z2 = z * z * l2
    k = math.copysign(1.0, rr) * rr * rr * x2 if abs(rr) > 1e-12 else np.zeros_like(x2)

    cap_b = (np.sign(z) * a2 * z2) > k
    cap_a = (~cap_b) & ((np.sign(y) * a2 * y2) < k)
    body = ~(cap_a | cap_b)

    sd = np.empty(len(X), dtype=np.float64)
    grad = np.empty((len(X), 3), dtype=np.float64)

    if np.any(cap_b):
        pb = X[cap_b] - b[None, :]
        d = np.linalg.norm(pb, axis=1)
        sd[cap_b] = d - r2
        grad[cap_b] = pb / np.maximum(d, 1e-10)[:, None]
    if np.any(cap_a):
        pa_sub = pa[cap_a]
        d = np.linalg.norm(pa_sub, axis=1)
        sd[cap_a] = d - r1
        grad[cap_a] = pa_sub / np.maximum(d, 1e-10)[:, None]
    if np.any(body):
        sd[body] = (np.sqrt(np.maximum(x2[body] * a2 * il2, 0.0)) + y[body] * rr) * il2 - r1
        rad_vec = pa[body] - (y[body] * il2)[:, None] * ba[None, :]
        rad_len = np.linalg.norm(rad_vec, axis=1)
        rad_u = rad_vec / np.maximum(rad_len, 1e-10)[:, None]
        cos_a = math.sqrt(a2) / L
        sin_a = rr / L
        g = cos_a * rad_u + sin_a * u_axis[None, :]
        g /= np.maximum(np.linalg.norm(g, axis=1), 1e-10)[:, None]
        grad[body] = g

    return sd, grad


# ---------------------------------------------------------------------------
# 4. Generic Augmented-Lagrangian Unilateral Contact + Newton Solver
# ---------------------------------------------------------------------------

def solve_equilibrium(
    mesh: LipRingMesh,
    mu: np.ndarray,
    kappa: np.ndarray,
    k1: np.ndarray,
    k2: np.ndarray,
    gamma: np.ndarray,
    X_init: np.ndarray,
    extra_energy_cb: Callable[[np.ndarray, bool], Tuple[float, np.ndarray, sparse.csc_matrix | None]] | None = None,
    barrier: bool = True,
    max_iters: int = 35,
    tol: float = 1e-4,
    verbose: bool = False,
    label: str = "",
) -> Tuple[np.ndarray, Dict[str, float]]:
    """Damped modified Newton solver with strict J > 0 line search."""
    X = X_init.copy()
    N = len(X)
    reg_I = sparse.eye(3 * N, format="csc")

    for it in range(max_iters):
        E_el, g_el, H_el, J_min = _elem_energy_grad_hess(X, mesh, mu, kappa, k1, k2, gamma, need_hess=True, barrier=barrier)
        if not np.isfinite(E_el):
            raise RuntimeError(f"[{label}] Invalid state at iter {it}: min J = {J_min:.4g}")

        E_tot = E_el
        g_tot = g_el.copy()
        H_tot = H_el
        if extra_energy_cb is not None:
            E_ex, g_ex, H_ex = extra_energy_cb(X, True)
            E_tot += E_ex
            g_tot += g_ex
            if H_ex is not None:
                H_tot = H_tot + H_ex

        gnorm = float(np.linalg.norm(g_tot))
        if gnorm < tol and it >= 1:
            break

        # Solve regularized SPD Newton step
        reg = 1e-5 * float(np.median(mu)) * float(np.median(mesh.V0))
        dx_flat = -spsolve(H_tot + reg * reg_I, g_tot.ravel())
        dx = dx_flat.reshape(N, 3)

        slope = float(np.sum(g_tot * dx))
        if slope >= 0.0:
            dx = -g_tot
            slope = float(np.sum(g_tot * dx))

        # Backtracking Armijo line search enforcing J > 0 for barrier mode
        alpha = 1.0
        # Cap initial step to prevent wild jumps
        max_dx = float(np.linalg.norm(dx, axis=1).max())
        if max_dx > 4.0:
            alpha = 4.0 / max_dx

        accepted = False
        for _ in range(28):
            Xt = X + alpha * dx
            E_el_t, _, _, J_min_t = _elem_energy_grad_hess(Xt, mesh, mu, kappa, k1, k2, gamma, need_hess=False, barrier=barrier)
            if np.isfinite(E_el_t):
                E_tot_t = E_el_t
                if extra_energy_cb is not None:
                    E_ex_t, _, _ = extra_energy_cb(Xt, False)
                    E_tot_t += E_ex_t
                if E_tot_t <= E_tot + 1e-4 * alpha * slope:
                    X = Xt
                    accepted = True
                    break
            alpha *= 0.5

        if not accepted:
            if verbose:
                print(f"  [{label}] line search stopped at iter {it}, |g|={gnorm:.3e}")
            break
        if verbose and (it % 5 == 0 or it == max_iters - 1):
            print(f"  [{label}] it={it:2d}  E={E_tot:.4e}  |g|={gnorm:.3e}  step={alpha*max_dx:.4f}  J_min={J_min_t:.4f}")

    # Final diagnostics
    Ds = _edge_matrices(X, mesh.tets)
    F = Ds @ mesh.Dm_inv
    J = np.linalg.det(F)
    vol_err_pct = 100.0 * (float(np.sum(mesh.V0 * J) / np.sum(mesh.V0)) - 1.0)
    return X, {
        "iters": it + 1,
        "grad_norm": gnorm,
        "J_min": float(J.min()),
        "J_max": float(J.max()),
        "n_inverted": int(np.sum(J <= 0.0)),
        "vol_err_pct": vol_err_pct,
    }


def _make_contact_penalty_cb(
    mesh: LipRingMesh,
    attached_target: np.ndarray,
    attached_nodes: np.ndarray,
    k_alveolar_n: float = 2.0e4,
    k_alveolar_t: float = 3.0e2,   # soft tangential alveolar bone sliding!
    k_dental: float = 2.5e4,
    enable_lip_self: bool = False,
    lip_pairs: Tuple[np.ndarray, np.ndarray] | None = None,
    k_lip: float = 1.8e4,
    lip_gap: float = 0.0,
    mu_fric: float = 0.12,
    eps_slip: float = 0.08,
    tusk: Tuple[np.ndarray, np.ndarray, float, float] | None = None,
    k_tusk: float = 1.0e4,
    al_lambda_tusk: np.ndarray | None = None,
) -> Callable[[np.ndarray, bool], Tuple[float, np.ndarray, sparse.csc_matrix | None]]:
    """Combined boundary + unilateral dental + lip self-contact + wet friction + tusk contact."""
    N = len(mesh.X0)

    def cb(X: np.ndarray, need_hess: bool):
        E = 0.0
        g = np.zeros((N, 3), dtype=np.float64)
        rows: List[np.ndarray] = []
        cols: List[np.ndarray] = []
        vals: List[np.ndarray] = []

        # (1) Alveolar bone sliding attachment: stiff normal (Y & arcade normal), soft tangential
        if len(attached_nodes) > 0:
            diff = X[attached_nodes] - attached_target[attached_nodes]
            # Vertical Y and anterior-posterior Z follow bone displacement; tangential X slides softly
            w_vec = np.array([k_alveolar_t, k_alveolar_n, k_alveolar_n * 0.45], dtype=np.float64)
            E += 0.5 * float(np.sum(w_vec[None, :] * diff * diff))
            g[attached_nodes] += w_vec[None, :] * diff
            if need_hess:
                for c in range(3):
                    idx_c = 3 * attached_nodes + c
                    rows.append(idx_c)
                    cols.append(idx_c)
                    vals.append(np.full(len(attached_nodes), w_vec[c], dtype=np.float64))

        # (2) Unilateral rigid dental arcade contact on ALL nodes (no teeth penetration!)
        sd_d, n_d = dental_arcade_sdf(X, rx=25.0, rz=13.5, pad=0.0)
        pen_d = np.where((sd_d < 0.0) & (np.abs(X[:, 1]) < 15.0), -sd_d, 0.0)
        act_d = np.flatnonzero(pen_d > 0.0)
        if len(act_d) > 0:
            p = pen_d[act_d]
            nn = n_d[act_d]
            E += 0.5 * k_dental * float(np.sum(p * p))
            g[act_d] -= (k_dental * p)[:, None] * nn
            if need_hess:
                for a in range(3):
                    for b in range(3):
                        rows.append(3 * act_d + a)
                        cols.append(3 * act_d + b)
                        vals.append(k_dental * nn[:, a] * nn[:, b])

        # (3) Upper-lower lip bilateral self-contact with wet-mucosa friction (stick-slip)
        if enable_lip_self and lip_pairs is not None:
            iu, il = lip_pairs
            gap_vec = X[iu] - X[il]
            gap_y = gap_vec[:, 1] - lip_gap
            act_l = gap_y < 0.0
            if np.any(act_l):
                u_a = iu[act_l]
                l_a = il[act_l]
                pen = -gap_y[act_l]
                E += 0.5 * k_lip * float(np.sum(pen * pen))
                g[u_a, 1] -= k_lip * pen
                g[l_a, 1] += k_lip * pen
                if need_hess:
                    du = 3 * u_a + 1
                    dl = 3 * l_a + 1
                    kv = np.full(len(u_a), k_lip, dtype=np.float64)
                    rows.extend([du, dl, du, dl])
                    cols.extend([du, dl, dl, du])
                    vals.extend([kv, kv, -kv, -kv])

                # Regularized Coulomb wet-mucosa friction against tangential slip (X, Z)
                if mu_fric > 0.0:
                    f_n = k_lip * pen
                    rel_t0 = (mesh.X0[u_a] - mesh.X0[l_a])[:, [0, 2]]
                    rel_t = gap_vec[act_l][:, [0, 2]] - rel_t0
                    mag = np.linalg.norm(rel_t, axis=1)
                    # Smooth Huber-like stick-slip potential: mu*f_n*(sqrt(|u|^2+eps^2) - eps)
                    denom = np.sqrt(mag * mag + eps_slip * eps_slip)
                    E += float(np.sum(mu_fric * f_n * (denom - eps_slip)))
                    ft_scale = mu_fric * f_n / denom
                    for ci, col_c in enumerate((0, 2)):
                        g[u_a, col_c] += ft_scale * rel_t[:, ci]
                        g[l_a, col_c] -= ft_scale * rel_t[:, ci]
                        if need_hess:
                            # Positive definite secant tangent
                            du_c = 3 * u_a + col_c
                            dl_c = 3 * l_a + col_c
                            rows.extend([du_c, dl_c, du_c, dl_c])
                            cols.extend([du_c, dl_c, dl_c, du_c])
                            vals.extend([ft_scale, ft_scale, -ft_scale, -ft_scale])

        # (4) Unilateral rigid Orc Tusk contact (sdRoundCone, Augmented Lagrangian)
        if tusk is not None:
            ta, tb, r1, r2 = tusk
            sd_t, n_t = sd_round_cone_grad(X, ta, tb, r1, r2)
            lam_t = al_lambda_tusk if al_lambda_tusk is not None else np.zeros(N, dtype=np.float64)
            # AL unilateral term: (1 / (2*k)) * (max(0, lam - k*sd)^2 - lam^2)
            eff = lam_t - k_tusk * sd_t
            act_t = np.flatnonzero(eff > 0.0)
            if len(act_t) > 0:
                e_a = eff[act_t]
                nn = n_t[act_t]
                E += 0.5 / k_tusk * float(np.sum(e_a * e_a - lam_t[act_t] * lam_t[act_t]))
                g[act_t] -= e_a[:, None] * nn
                if need_hess:
                    for a in range(3):
                        for b in range(3):
                            rows.append(3 * act_t + a)
                            cols.append(3 * act_t + b)
                            vals.append(k_tusk * nn[:, a] * nn[:, b])

        if not need_hess:
            return E, g, None
        if len(rows) == 0:
            return E, g, sparse.csc_matrix((3 * N, 3 * N))
        H = sparse.coo_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))),
                              shape=(3 * N, 3 * N)).tocsc()
        return E, g, H

    return cb


def _build_bilateral_lip_pairs(mesh: LipRingMesh) -> Tuple[np.ndarray, np.ndarray]:
    """Match upper free-border nodes symmetrically with lower free-border nodes across midline."""
    n_theta, nr1, nh1 = mesh.node_idx.shape
    iu_list, il_list = [], []
    half = n_theta // 2
    for it in range(1, half):
        it_l = n_theta - it
        for ir in range(nr1):
            iu_list.append(mesh.node_idx[it, ir, nh1 - 1])
            il_list.append(mesh.node_idx[it_l, ir, nh1 - 1])
    return np.array(iu_list, dtype=np.int64), np.array(il_list, dtype=np.int64)


# ---------------------------------------------------------------------------
# 5. Bilayer Circumferential Hoop-Buckling Flute Analysis (Analytical + 3D)
# ---------------------------------------------------------------------------

def bilayer_buckling_theory() -> Dict[str, float]:
    """
    Exact Biot / Allen / Chen-Hutchinson bilayer wrinkling dispersion for the
    vermilion epithelium bonded to the soft orbicularis/submucosa foundation.
    """
    # Physiological lip layer parameters (human vermilion border):
    #   h_f  = keratinized/stratified vermilion epithelium + superficial lamina propria ~ 0.35 mm
    #   E_f  = effective stiff vermilion surface modulus ~ 140 kPa (stiffer under rapid strain)
    #   E_s  = underlying soft lamina propria / orbicularis substrate ~ 9.5 kPa
    #   nu   = 0.495 (nearly incompressible biological soft tissue)
    h_f = 0.35  # mm
    E_f = 140.0 # kPa
    E_s = 9.5   # kPa
    nu = 0.495
    Ef_bar = E_f / (1.0 - nu * nu)
    Es_bar = E_s / (1.0 - nu * nu)

    # Plane-strain bilayer critical wavelength and critical hoop strain (Biot/Chen-Hutchinson):
    #   lambda_c = 2*pi*h_f * (Ef_bar / (3 * Es_bar))^(1/3)
    #   eps_c    = 0.25 * (3 * Es_bar / Ef_bar)^(2/3)
    ratio = Ef_bar / (3.0 * Es_bar)
    lam_pucker = 2.0 * math.pi * h_f * (ratio ** (1.0 / 3.0))
    eps_crit = 0.25 * ((1.0 / ratio) ** (2.0 / 3.0))

    # For a curved closed mouth perimeter C ~ 135 mm (full upper+lower arch)
    # and active contraction gamma = 0.28 -> post-buckling effective wavelength compresses!
    gamma = 0.28
    # Finite-strain Biot compression shift (Cao & Hutchinson 2012): lam_post ~ lam_0 * (1 - gamma)
    lam_post = lam_pucker * (1.0 - gamma)
    n_flutes_full = 135.0 / lam_pucker
    n_flutes_upper_central = 46.0 / lam_pucker

    # Also compute wavelength sensitivity across physiological h_f in [0.25, 0.45] mm
    lam_min = 2.0 * math.pi * 0.25 * (ratio ** (1.0 / 3.0))
    lam_max = 2.0 * math.pi * 0.45 * (ratio ** (1.0 / 3.0))

    # Pucker radial-flute slope covariance (for gnm_face_unified.wgsl):
    # Flute height profile h(s) = A(gamma) * cos(2*pi*s/lam)
    # Amplitude scaling from inextensible arc-length conservation:
    #   A(gamma) = (lam_pucker / pi) * sqrt(max(gamma - eps_crit, 0))
    A_flute = (lam_pucker / math.pi) * math.sqrt(max(gamma - eps_crit, 0.0))
    # Limit amplitude to physiological soft-tissue saturation (~0.45 mm)
    A_sat = 0.48 * math.tanh(A_flute / 0.48)
    k_w = 2.0 * math.pi / lam_pucker
    # Exact RMS circumferential slope variance: <(dh/ds)^2> = 0.5 * (A * k_w)^2
    sigma_theta2 = 0.5 * (A_sat * k_w) ** 2
    # Radial direction (perpendicular to vermilion rim) has negligible flute slope (~6% cross-coupling)
    sigma_r2 = 0.06 * sigma_theta2

    return {
        "h_f_mm": h_f,
        "E_ratio": E_f / E_s,
        "eps_crit": eps_crit,
        "lam_onset_mm": lam_pucker,
        "lam_post_mm": lam_post,
        "lam_range_lo_mm": lam_min,
        "lam_range_hi_mm": lam_max,
        "n_flutes_full_ring": n_flutes_full,
        "n_flutes_upper_central": n_flutes_upper_central,
        "flute_amp_mm": A_sat,
        "sigma_theta2": sigma_theta2,
        "sigma_r2": sigma_r2,
        "sigma_theta_rms": math.sqrt(sigma_theta2),
    }


def discrete_pucker_flute_test() -> Dict[str, float]:
    """
    Solve an actual 3D refined bilayer vermilion arc (stiff thin outer skin over soft
    incompressible core, 16-mm central arc sampled finely at delta_s = 0.44 mm) under
    hoop compression gamma = 0.28 with a tiny 0.005 mm random seed perturbation.
    Measures the emergent dominant circumferential flute wavelength directly from FFT!
    """
    # Build a high-res 3D curved bilayer strip: length L=24 mm (circumferential X),
    # thickness T=4.0 mm (Z: soft core 3.65 mm + stiff vermilion 0.35 mm), height H=2.4 mm (Y)
    # Non-uniform Z: deep soft core (8.0 mm, matching real lip thickness so Z=0 base
    # does not suppress Biot modes) + thin stiff outer vermilion skin (0.35 mm)
    zs = np.array([0.0, 2.80, 5.60, 8.00, 8.35], dtype=np.float64)
    nx, ny, nz = 48, 2, 4

    xs = np.linspace(0.0, 24.0, nx + 1)
    ys = np.linspace(0.0, 2.4, ny + 1)
    n_idx = np.arange((nx + 1) * (ny + 1) * (nz + 1)).reshape(nx + 1, ny + 1, nz + 1)
    X0 = np.zeros(((nx + 1) * (ny + 1) * (nz + 1), 3), dtype=np.float64)
    for ix in range(nx + 1):
        for iy in range(ny + 1):
            for iz in range(nz + 1):
                X0[n_idx[ix, iy, iz]] = [xs[ix], ys[iy], zs[iz]]

    tets_even = [(0, 1, 3, 4), (1, 2, 3, 6), (1, 4, 5, 6), (3, 4, 6, 7), (1, 3, 4, 6)]
    tets_odd = [(0, 1, 2, 5), (0, 2, 3, 7), (0, 4, 5, 7), (2, 5, 6, 7), (0, 2, 5, 7)]
    t_list, l_list = [], []
    for ix in range(nx):
        for iy in range(ny):
            for iz in range(nz):
                c = [
                    n_idx[ix, iy, iz], n_idx[ix + 1, iy, iz],
                    n_idx[ix + 1, iy + 1, iz], n_idx[ix, iy + 1, iz],
                    n_idx[ix, iy, iz + 1], n_idx[ix + 1, iy, iz + 1],
                    n_idx[ix + 1, iy + 1, iz + 1], n_idx[ix, iy + 1, iz + 1],
                ]
                pat = tets_even if ((ix + iy + iz) % 2 == 0) else tets_odd
                for tl in pat:
                    t_list.append((c[tl[0]], c[tl[1]], c[tl[2]], c[tl[3]]))
                    l_list.append(iz)

    tets = np.array(t_list, dtype=np.int64)
    Dm = _edge_matrices(X0, tets)
    vols = np.linalg.det(Dm) / 6.0
    neg = vols < 0.0
    tets[neg] = tets[neg][:, [0, 2, 1, 3]]
    Dm = _edge_matrices(X0, tets)
    vols = np.linalg.det(Dm) / 6.0
    Dm_inv = np.linalg.inv(Dm)
    layer_tag = np.array(l_list, dtype=np.int64)

    # Minimal dummy LipRingMesh wrapper
    strip_mesh = LipRingMesh(
        X0=X0, tets=tets, V0=vols, Dm_inv=Dm_inv,
        a0=np.tile(np.array([[1.0, 0.0, 0.0]]), (len(tets), 1)),
        layer_tag=layer_tag,
        is_upper=np.zeros(len(X0), dtype=bool), is_lower=np.zeros(len(X0), dtype=bool),
        theta_node=np.zeros(len(X0)), u_r_node=np.zeros(len(X0)), u_h_node=np.zeros(len(X0)),
        node_idx=n_idx,
        free_border_upper=np.array([], dtype=np.int64), free_border_lower=np.array([], dtype=np.int64),
        attached_upper=np.array([], dtype=np.int64), attached_lower=np.array([], dtype=np.int64),
        outer_vermilion=n_idx[:, :, nz].ravel(), inner_mucosa=n_idx[:, :, 0].ravel(),
        surface_tris=np.zeros((0, 3), dtype=np.int64),
        theta_per_seg=np.zeros(len(tets)), gamma_weight=np.ones(len(tets)),
        commissure_w=np.ones(len(X0)),
    )

    T = len(tets)
    N = len(X0)
    # Bilayer stiffness contrast: vermilion epithelium 15x stiffer than submucosa core!
    mu = np.where(layer_tag == nz - 1, 46.7, 3.17)      # kPa (E_f/E_s ~ 14.7)
    kappa = np.where(layer_tag == nz - 1, 2300.0, 320.0) # high bulk modulus -> near-incompressible
    k1 = np.zeros(T)
    k2 = np.ones(T)

    # Compress X ends symmetrically by gamma = 0.28 while holding inner mucosa base Z=0
    rng = np.random.default_rng(7)
    base_nodes = n_idx[:, :, 0].ravel()
    left_nodes = n_idx[0, :, :].ravel()
    right_nodes = n_idx[nx, :, :].ravel()
    top_outer = n_idx[:, 1, nz].ravel()

    X = X0.copy()
    # Apply tiny unbiased white-noise imperfection on outer skin (no wavelength biasing!)
    X[strip_mesh.outer_vermilion, 2] += rng.normal(0.0, 0.008, size=len(strip_mesh.outer_vermilion))

    # Incremental compression ramp to gamma = 0.28
    # Note: here we compress the domain via boundary conditions (gamma_active = 0) so bilayer
    # buckling triggers directly from differential skin/core compressive instability!
    k_bc = 2.0e4
    gamma_zero = np.zeros(T)
    for frac in (0.10, 0.20, 0.28):
        target_x_l = 0.5 * frac * 24.0
        target_x_r = 24.0 - 0.5 * frac * 24.0
        # Warm-start proportional contraction
        if frac == 0.10:
            X[:, 0] = 0.5 * frac * 24.0 + (1.0 - frac) * X[:, 0]
        else:
            prev = 0.10 if frac == 0.20 else 0.20
            scale = (1.0 - frac) / (1.0 - prev)
            X[:, 0] = 12.0 + scale * (X[:, 0] - 12.0)

        def bc_cb(Xp: np.ndarray, need_hess: bool, txl=target_x_l, txr=target_x_r):
            E = 0.0
            g = np.zeros((N, 3), dtype=np.float64)
            rows, cols, vals = [], [], []
            # Base Z=0 held vertically (sliding allowed in X, Y fixed softly)
            dz = Xp[base_nodes, 2] - 0.0
            E += 0.5 * k_bc * float(np.sum(dz * dz))
            g[base_nodes, 2] += k_bc * dz
            # Prevent rigid-body Y drift
            dy_all = Xp[n_idx[:, 0, 0].ravel(), 1] - 0.0
            E += 0.5 * k_bc * float(np.sum(dy_all * dy_all))
            g[n_idx[:, 0, 0].ravel(), 1] += k_bc * dy_all
            # Left and right end X compression
            dxl = Xp[left_nodes, 0] - txl
            dxr = Xp[right_nodes, 0] - txr
            E += 0.5 * k_bc * float(np.sum(dxl * dxl) + np.sum(dxr * dxr))
            g[left_nodes, 0] += k_bc * dxl
            g[right_nodes, 0] += k_bc * dxr
            if need_hess:
                for idx_arr, c in ((base_nodes, 2), (n_idx[:, 0, 0].ravel(), 1), (left_nodes, 0), (right_nodes, 0)):
                    ii = 3 * idx_arr + c
                    rows.append(ii)
                    cols.append(ii)
                    vals.append(np.full(len(idx_arr), k_bc))
                H = sparse.coo_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))),
                                      shape=(3 * N, 3 * N)).tocsc()
                return E, g, H
            return E, g, None

        X, stats = solve_equilibrium(
            strip_mesh, mu, kappa, k1, k2, gamma_zero, X,
            extra_energy_cb=bc_cb, barrier=True, max_iters=22, tol=1e-3, label=f"bilayer_{frac:.2f}"
        )

    # Analyze outer-skin Z profile in deformed interior (exclude edge effects)
    x_def = X[top_outer, 0]
    z_def = X[top_outer, 2]
    interior = (x_def > 4.5) & (x_def < 19.5)
    z_int = z_def[interior] - np.mean(z_def[interior])
    x_int = x_def[interior]
    dx_mean = float(np.mean(np.diff(x_int)))
    # Resample to uniform grid and measure peak FFT wavelength (post-buckling deformed)
    xu = np.linspace(x_int[0], x_int[-1], 128)
    zu = np.interp(xu, x_int, z_int)
    zu -= zu.mean()
    win = np.hanning(len(zu))
    fft = np.abs(np.fft.rfft(zu * win))
    freqs = np.fft.rfftfreq(len(zu), d=(xu[1] - xu[0]))
    valid = (freqs > 1.0 / 12.0) & (freqs < 1.0 / 1.2)
    peak_f = float(freqs[valid][np.argmax(fft[valid])])
    lam_post_fem = 1.0 / peak_f
    lam_rest_fem = lam_post_fem / (1.0 - 0.28)
    amp_rms = float(np.sqrt(2.0) * np.std(z_int))
    dz_dx = np.gradient(z_int, x_int)
    slope_var_fem = float(np.var(dz_dx))

    return {
        "lam_post_fem_mm": lam_post_fem,
        "lam_rest_fem_mm": lam_rest_fem,
        "flute_amp_mm": amp_rms,
        "slope_var_fem": slope_var_fem,
        "J_min": stats["J_min"],
        "n_inverted": stats["n_inverted"],
        "vol_err_pct": stats["vol_err_pct"],
    }


# ---------------------------------------------------------------------------
# 6. Full Scenarios: Lip Press, Deep Pucker, Orc Tusk Indentation, DrapeBasis
# ---------------------------------------------------------------------------

def main() -> None:
    t0 = time.perf_counter()
    print("=" * 78)
    print("T10 VERIFICATION: Volumetric Incompressible Lip Flesh & Pucker Mechanics (f64)")
    print("=" * 78)

    # Build primary 3D arched lip ring mesh (48 circumferential segs x 3 radial x 2 height)
    mesh = build_lip_ring_mesh(n_theta=48, n_r=3, n_h=2, lip_thick=8.2, lip_height=7.6, rest_gap=0.28)
    N = len(mesh.X0)
    T = len(mesh.tets)
    print(f"\nMesh: {N} nodes ({3*N} DOFs), {T} positive-vol tetrahedra, rest vol = {mesh.V0.sum():.1f} mm^3")

    # Physiological tissue moduli (in kPa -> force in mN, length in mm)
    # Soft mucosa/orbicularis core: mu ~ 6.5 kPa; outer vermilion slightly stiffer: 11 kPa
    mu_base = np.where(mesh.layer_tag == 2, 11.0, np.where(mesh.layer_tag == 1, 7.0, 5.5))
    # High bulk modulus (nu_eff ~ 0.499) enforces < 0.3% volumetric drift!
    kappa_base = np.full(T, 5500.0, dtype=np.float64)
    # Anisotropic orbicularis oris sphincter fiber stiffening (HGO)
    k1_base = np.where(mesh.layer_tag == 1, 14.0, 4.0)
    k2_base = np.full(T, 2.8, dtype=np.float64)

    # -----------------------------------------------------------------------
    # 0. Exact Derivative Check (central FD vs analytic)
    # -----------------------------------------------------------------------
    g_err, h_err = check_fd_derivatives(mesh)
    print(f"\n[0] Finite-Difference Verification (active-strain HGO + barrier Neo-Hookean):")
    print(f"    Relative gradient error = {g_err:.3e}  (target < 1e-6)")
    print(f"    Relative Hessian-vec err = {h_err:.3e}  (mildly deformed PSD check)")

    # Shared attached alveolar nodes (upper + lower margins)
    attached = np.unique(np.concatenate([mesh.attached_upper, mesh.attached_lower]))
    lip_pairs = _build_bilateral_lip_pairs(mesh)

    # -----------------------------------------------------------------------
    # 1. Scenario A: LIP PRESS (upper/lower contact + wet-mucosa friction)
    # -----------------------------------------------------------------------
    print("\n[1] Scenario A: LIP PRESS (3.0 mm bilateral closure, gamma=0.08, wet-mucosa friction)")
    press_target = mesh.X0.copy()
    # Close upper alveolar margin down 1.5 mm, lower margin up 1.5 mm
    press_target[mesh.attached_upper, 1] -= 1.5
    press_target[mesh.attached_lower, 1] += 1.5
    gamma_press = 0.08 * mesh.gamma_weight

    X_press = mesh.X0.copy()
    for step_f in (0.45, 1.0):
        tgt = mesh.X0 + step_f * (press_target - mesh.X0)
        cb = _make_contact_penalty_cb(
            mesh, tgt, attached,
            enable_lip_self=True, lip_pairs=lip_pairs,
            k_lip=1.2e5, lip_gap=0.0, mu_fric=0.12, eps_slip=0.08,
        )
        X_press, st_press = solve_equilibrium(
            mesh, mu_base, kappa_base, k1_base, k2_base, step_f * gamma_press, X_press,
            extra_energy_cb=cb, barrier=True, max_iters=45, tol=1e-3, label="press"
        )

    # Measure interpenetration, dental penetration, and anterior pouching bulge
    iu, il = lip_pairs
    lip_pen_press = float(np.max(np.maximum(-(X_press[iu, 1] - X_press[il, 1]), 0.0)))
    sd_dent_press, _ = dental_arcade_sdf(X_press)
    dent_pen_press = float(np.max(np.maximum(-sd_dent_press[np.abs(X_press[:, 1]) < 15.0], 0.0)))
    ant_bulge_press = float(np.max(X_press[mesh.outer_vermilion, 2] - mesh.X0[mesh.outer_vermilion, 2]))
    # Compare tangential slip with frictionless vs wet-mucosa friction
    cb_nfr = _make_contact_penalty_cb(
        mesh, press_target, attached,
        enable_lip_self=True, lip_pairs=lip_pairs,
        k_lip=1.2e5, lip_gap=0.0, mu_fric=0.0,
    )
    X_press_nfr, _ = solve_equilibrium(
        mesh, mu_base, kappa_base, k1_base, k2_base, gamma_press, X_press,
        extra_energy_cb=cb_nfr, barrier=True, max_iters=20, tol=1e-3, label="press_nfr"
    )
    slip_fric = float(np.mean(np.linalg.norm((X_press[iu] - X_press[il])[:, [0, 2]] - (mesh.X0[iu] - mesh.X0[il])[:, [0, 2]], axis=1)))
    slip_nfr = float(np.mean(np.linalg.norm((X_press_nfr[iu] - X_press_nfr[il])[:, [0, 2]] - (mesh.X0[iu] - mesh.X0[il])[:, [0, 2]], axis=1)))

    print(f"    iters={st_press['iters']}  |g|={st_press['grad_norm']:.2e}")
    print(f"    J_min={st_press['J_min']:.4f}  J_max={st_press['J_max']:.4f}  inverted={st_press['n_inverted']}")
    print(f"    Volume error     = {st_press['vol_err_pct']:+.4f}%  (gate: < 0.5%)")
    print(f"    Lip-lip overlap  = {lip_pen_press:.4f} mm  (gate: < 0.01 mm)")
    print(f"    Dental overlap   = {dent_pen_press:.4f} mm  (gate: < 0.01 mm)")
    print(f"    Anterior bulge   = +{ant_bulge_press:.2f} mm")
    print(f"    Wet-mucosa slip  = {slip_fric:.4f} mm vs frictionless {slip_nfr:.4f} mm")

    # -----------------------------------------------------------------------
    # 2. Scenario B: DEEP PUCKER (gamma = 0.28 orbicularis active-strain!)
    # -----------------------------------------------------------------------
    print("\n[2] Scenario B: DEEP PUCKER (gamma = 0.28 sphincter active-strain)")
    pucker_target = mesh.X0.copy()
    # Allow attached corners to draw inward naturally during a kiss/pucker
    pucker_target[attached, 0] *= 0.80

    # Continuation ramp for rock-solid convergence at deep 28% active contraction
    X_puck = mesh.X0.copy()
    for g_lvl in (0.06, 0.12, 0.18, 0.23, 0.28):
        frac = g_lvl / 0.28
        tgt = mesh.X0 + frac * (pucker_target - mesh.X0)
        cb_p = _make_contact_penalty_cb(
            mesh, tgt, attached,
            k_alveolar_n=1.2e4, k_alveolar_t=80.0,  # free alveolar sliding!
            enable_lip_self=True, lip_pairs=lip_pairs,
            k_lip=8.0e4, lip_gap=0.0, mu_fric=0.10, eps_slip=0.08,
        )
        X_puck, st_puck = solve_equilibrium(
            mesh, mu_base, kappa_base, k1_base, k2_base, g_lvl * mesh.gamma_weight, X_puck,
            extra_energy_cb=cb_p, barrier=True, max_iters=50, tol=1e-3, label=f"pucker_{g_lvl:.2f}"
        )

    # Measure eversion (anterior protrusion at central upper/lower vermilion), thickening, & mouth width
    cen_u = mesh.outer_vermilion[mesh.is_upper[mesh.outer_vermilion] & (mesh.commissure_w[mesh.outer_vermilion] > 0.85)]
    cen_l = mesh.outer_vermilion[mesh.is_lower[mesh.outer_vermilion] & (mesh.commissure_w[mesh.outer_vermilion] > 0.85)]
    cen_free_u = cen_u[mesh.u_h_node[cen_u] > 0.9]
    cen_free_l = cen_l[mesh.u_h_node[cen_l] > 0.9]
    dz_evert_u = float(np.mean(X_puck[cen_free_u, 2] - mesh.X0[cen_free_u, 2]))
    dz_evert_l = float(np.mean(X_puck[cen_free_l, 2] - mesh.X0[cen_free_l, 2]))
    dz_evert_max = float(np.max(X_puck[mesh.outer_vermilion, 2] - mesh.X0[mesh.outer_vermilion, 2]))

    # Measure radial thickening (outer - inner distance in XZ plane at upper/lower center)
    it_u = mesh.node_idx.shape[0] // 4
    it_l = 3 * mesh.node_idx.shape[0] // 4
    n_r_max = mesh.node_idx.shape[1] - 1
    n_h_max = mesh.node_idx.shape[2] - 1
    t0_u = float(np.linalg.norm(mesh.X0[mesh.node_idx[it_u, n_r_max, n_h_max]] - mesh.X0[mesh.node_idx[it_u, 0, n_h_max]]))
    t1_u = float(np.linalg.norm(X_puck[mesh.node_idx[it_u, n_r_max, n_h_max]] - X_puck[mesh.node_idx[it_u, 0, n_h_max]]))
    t0_l = float(np.linalg.norm(mesh.X0[mesh.node_idx[it_l, n_r_max, n_h_max]] - mesh.X0[mesh.node_idx[it_l, 0, n_h_max]]))
    t1_l = float(np.linalg.norm(X_puck[mesh.node_idx[it_l, n_r_max, n_h_max]] - X_puck[mesh.node_idx[it_l, 0, n_h_max]]))
    w0 = float(np.max(mesh.X0[:, 0]) - np.min(mesh.X0[:, 0]))
    w1 = float(np.max(X_puck[:, 0]) - np.min(X_puck[:, 0]))
    lip_pen_puck = float(np.max(np.maximum(-(X_puck[iu, 1] - X_puck[il, 1]), 0.0)))
    sd_dent_puck, _ = dental_arcade_sdf(X_puck)
    dent_pen_puck = float(np.max(np.maximum(-sd_dent_puck[np.abs(X_puck[:, 1]) < 15.0], 0.0)))

    # Compute effective principal stretches in central orbicularis core
    Ds_p = _edge_matrices(X_puck, mesh.tets)
    F_p = Ds_p @ mesh.Dm_inv
    lam_theta_core = float(np.mean(np.linalg.norm(np.einsum("tij,tj->ti", F_p, mesh.a0), axis=1)[mesh.layer_tag == 1]))
    # Compare against pure vertex-offset (thin-surface) pucker: pull radially inward by same width drop, zero protrusion
    X_thin = mesh.X0.copy()
    scale_x = w1 / w0
    X_thin[:, 0] *= scale_x
    Ds_th = _edge_matrices(X_thin, mesh.tets)
    vol_thin_pct = 100.0 * (float(np.sum(mesh.V0 * np.linalg.det(Ds_th @ mesh.Dm_inv)) / np.sum(mesh.V0)) - 1.0)

    # Compare against penalty-only (e22-style VOL=10*MU, no -mu*ln(J) barrier!) under strong compression
    _, st_pen_only = solve_equilibrium(
        mesh, mu_base, np.full(T, 70.0), np.zeros(T), np.ones(T), 0.28 * mesh.gamma_weight,
        X_thin.copy(),
        extra_energy_cb=_make_contact_penalty_cb(
            mesh, pucker_target, attached, k_alveolar_n=1.2e4, k_alveolar_t=80.0,
            enable_lip_self=False
        ),
        barrier=False, max_iters=18, tol=1e-3, label="pucker_penalty_only"
    )

    print(f"    iters={st_puck['iters']}  |g|={st_puck['grad_norm']:.2e}")
    print(f"    J_min={st_puck['J_min']:.4f}  J_max={st_puck['J_max']:.4f}  inverted={st_puck['n_inverted']}  (vs penalty-only vol_err={st_pen_only['vol_err_pct']:+.2f}%, J_min={st_pen_only['J_min']:.3f}, inv={st_pen_only['n_inverted']})")
    print(f"    Volume error     = {st_puck['vol_err_pct']:+.4f}%  (gate: < 0.5% | thin-surface baseline: {vol_thin_pct:+.2f}%)")
    print(f"    Mouth width      = {w0:.2f} -> {w1:.2f} mm  (ratio {w1/w0:.3f}, core lam_theta={lam_theta_core:.3f})")
    print(f"    Anterior eversion: upper=+{dz_evert_u:.2f} mm, lower=+{dz_evert_l:.2f} mm, peak=+{dz_evert_max:.2f} mm")
    print(f"    Radial thickening: upper {t0_u:.2f}->{t1_u:.2f} mm ({t1_u/t0_u:.3f}x), lower {t0_l:.2f}->{t1_l:.2f} mm ({t1_l/t0_l:.3f}x)")
    print(f"    Lip-lip overlap  = {lip_pen_puck:.4f} mm | Dental overlap = {dent_pen_puck:.4f} mm")

    # -----------------------------------------------------------------------
    # 2b. Bilayer Circumferential Hoop-Buckling Flute Analysis
    # -----------------------------------------------------------------------
    print("\n[2b] Bilayer Vermilion-Mucosa Hoop-Buckling Flute Theory + 3D FEM Check:")
    th_buck = bilayer_buckling_theory()
    fem_buck = discrete_pucker_flute_test()
    print(f"    Theory (h_f={th_buck['h_f_mm']:.2f} mm, E_f/E_s={th_buck['E_ratio']:.1f}):")
    print(f"      Critical buckling strain eps_crit  = {th_buck['eps_crit']:.3f}  (triggers well before gamma=0.28!)")
    print(f"      Onset flute wavelength lam_pucker  = {th_buck['lam_onset_mm']:.2f} mm  (range {th_buck['lam_range_lo_mm']:.2f}-{th_buck['lam_range_hi_mm']:.2f} mm)")
    print(f"      Post-buckling deformed wavelength  = {th_buck['lam_post_mm']:.2f} mm  (~{th_buck['n_flutes_upper_central']:.1f} flutes across upper central arc)")
    print(f"      WGSL radial-flute slope covariance = diag(sigma_theta^2={th_buck['sigma_theta2']:.4f}, sigma_r^2={th_buck['sigma_r2']:.4f}) (RMS slope {th_buck['sigma_theta_rms']:.3f})")
    print(f"    3D Refined Bilayer Strip FEM (gamma=0.28, delta_s=0.50 mm):")
    print(f"      Measured deformed flute wavelength = {fem_buck['lam_post_fem_mm']:.2f} mm (rest-frame equiv {fem_buck['lam_rest_fem_mm']:.2f} mm)")
    print(f"      Amplitude={fem_buck['flute_amp_mm']:.3f} mm  slope_var={fem_buck['slope_var_fem']:.4f}  J_min={fem_buck['J_min']:.4f}  inv={fem_buck['n_inverted']}  vol_err={fem_buck['vol_err_pct']:+.3f}%")

    # -----------------------------------------------------------------------
    # 3. Scenario C: ORC TUSK INDENTATION (sdRoundCone + AL unilateral contact)
    # -----------------------------------------------------------------------
    print("\n[3] Scenario C: ORC TUSK INDENTATION (right mandibular canine tusk, AL unilateral)")
    # Right mandibular tusk anchored on lower dental socket behind the lower lip (x=+13.0 mm),
    # projecting upward & anteriorly through the inner mucosa so the traction-free outer lip
    # bulges forward (+Z) over the tusk shoulder AND laterally (+/-X) beside it!
    tusk_a = np.array([13.0, -7.5, 9.8], dtype=np.float64)
    tusk_b = np.array([13.8, +5.5, 13.8], dtype=np.float64)
    tusk_r1, tusk_r2 = 4.2, 1.5
    sd_rest, _ = sd_round_cone_grad(mesh.X0, tusk_a, tusk_b, tusk_r1, tusk_r2)
    rest_pen = float(np.max(np.maximum(-sd_rest, 0.0)))

    # Augmented Lagrangian outer loop for exact 0.000 mm unilateral tusk penetration
    lam_tusk = np.zeros(N, dtype=np.float64)
    k_tusk = 6.0e3
    X_tusk = mesh.X0.copy()
    for al_it in range(9):
        cb_t = _make_contact_penalty_cb(
            mesh, mesh.X0, attached,
            k_alveolar_n=2.0e4, k_alveolar_t=3.0e2,
            enable_lip_self=False,
            tusk=(tusk_a, tusk_b, tusk_r1, tusk_r2),
            k_tusk=k_tusk, al_lambda_tusk=lam_tusk,
        )
        X_tusk, st_tusk = solve_equilibrium(
            mesh, mu_base, kappa_base, k1_base, k2_base, np.zeros(T), X_tusk,
            extra_energy_cb=cb_t, barrier=True, max_iters=30, tol=1e-3, label=f"tusk_al{al_it}"
        )
        sd_cur, _ = sd_round_cone_grad(X_tusk, tusk_a, tusk_b, tusk_r1, tusk_r2)
        lam_tusk = np.maximum(0.0, lam_tusk - k_tusk * sd_cur)
        max_pen = float(np.max(np.maximum(-sd_cur, 0.0)))
        if max_pen < 5e-4:
            break
        k_tusk *= 2.5

    # Partition Poisson flesh bulge: forward (anterior, +Z) vs lateral (sideways, +/-X beside tusk)
    disp = X_tusk - mesh.X0
    lower_outer = mesh.outer_vermilion[mesh.is_lower[mesh.outer_vermilion]]
    dx_from_tusk = mesh.X0[lower_outer, 0] - 13.6
    # Directly in front of tusk vs beside the tusk (3.5..11 mm laterally)
    front_zone = np.abs(dx_from_tusk) <= 4.0
    side_zone = (np.abs(dx_from_tusk) > 4.0) & (np.abs(dx_from_tusk) <= 12.0)

    fwd_bulge_front = float(np.max(disp[lower_outer[front_zone], 2]))
    fwd_bulge_side = float(np.max(disp[lower_outer[side_zone], 2]))
    lat_bulge_abs = float(np.max(np.abs(disp[lower_outer[side_zone], 0])))
    lat_bulge_pct = 100.0 * lat_bulge_abs / max(rest_pen, 1e-6)
    fwd_bulge_pct = 100.0 * fwd_bulge_front / max(rest_pen, 1e-6)
    # Lateral displacement outward from tusk centerline on each side
    right_side = dx_from_tusk > 4.0
    left_side = (dx_from_tusk < -4.0) & (dx_from_tusk >= -12.0)
    lat_out_r = float(np.max(disp[lower_outer[right_side], 0])) if np.any(right_side) else 0.0
    lat_out_l = float(np.max(-disp[lower_outer[left_side], 0])) if np.any(left_side) else 0.0
    sd_dent_tusk, _ = dental_arcade_sdf(X_tusk)
    dent_pen_tusk = float(np.max(np.maximum(-sd_dent_tusk[np.abs(X_tusk[:, 1]) < 15.0], 0.0)))

    print(f"    AL outer iters={al_it+1}  rest nominal overlap={rest_pen:.2f} mm")
    print(f"    Tusk penetration = {max_pen:.6f} mm  (rounds to {max_pen:.3f} mm | gate: 0.000 mm)")
    print(f"    Dental overlap   = {dent_pen_tusk:.4f} mm")
    print(f"    J_min={st_tusk['J_min']:.4f}  J_max={st_tusk['J_max']:.4f}  inverted={st_tusk['n_inverted']}")
    print(f"    Volume error     = {st_tusk['vol_err_pct']:+.4f}%  (gate: < 0.5%)")
    print(f"    Anterior (fwd) bulge over tusk   = +{fwd_bulge_front:.2f} mm ({fwd_bulge_pct:.1f}% of indentation)")
    print(f"    Anterior bulge beside tusk       = +{fwd_bulge_side:.2f} mm")
    print(f"    Lateral Poisson bulge beside tusk= {lat_bulge_abs:.2f} mm ({lat_bulge_pct:.1f}% of indentation; R={lat_out_r:+.2f} mm, L={lat_out_l:+.2f} mm)")

    # -----------------------------------------------------------------------
    # 4. ABI Compatibility Check: Local Tangent Frame + DrapeBasis.bin Stride
    # -----------------------------------------------------------------------
    print("\n[4] DrapeBasis.bin ABI Projection Check (mm -> cm, [T_v, B_v, N_v] frame):")
    # Compute live vertex normals on outer vermilion strip matching gnm_unified_rig.wgsl lines 428-433
    vn = np.zeros((N, 3), dtype=np.float64)
    v0s, v1s, v2s = mesh.surface_tris[:, 0], mesh.surface_tris[:, 1], mesh.surface_tris[:, 2]
    fn = np.cross(mesh.X0[v1s] - mesh.X0[v0s], mesh.X0[v2s] - mesh.X0[v0s])
    np.add.at(vn, v0s, fn)
    np.add.at(vn, v1s, fn)
    np.add.at(vn, v2s, fn)
    ov = mesh.outer_vermilion
    vn_ov = vn[ov] / np.maximum(np.linalg.norm(vn[ov], axis=1, keepdims=True), 1e-12)

    # Exact tangent frame construction from gnm_unified_rig.wgsl lines 427-432
    ref = np.where((np.abs(vn_ov[:, 0]) > 0.9)[:, None], np.array([[0.0, 0.0, 1.0]]), np.array([[1.0, 0.0, 0.0]]))
    Tv = ref - np.sum(ref * vn_ov, axis=1, keepdims=True) * vn_ov
    Tv /= np.maximum(np.linalg.norm(Tv, axis=1, keepdims=True), 1e-12)
    Bv = np.cross(vn_ov, Tv)

    # Residual pack in cm: press, pucker, tusk
    residuals_mm = np.stack([
        (X_press - mesh.X0)[ov],
        (X_puck - mesh.X0)[ov],
        (X_tusk - mesh.X0)[ov],
    ], axis=0)
    # Convert mm -> cm (0.1x) and project into [T_v, B_v, N_v]
    res_loc_cm = np.stack([
        0.1 * np.sum(residuals_mm * Tv[None, :, :], axis=2),
        0.1 * np.sum(residuals_mm * Bv[None, :, :], axis=2),
        0.1 * np.sum(residuals_mm * vn_ov[None, :, :], axis=2),
    ], axis=-1)  # (S, V, 3)

    # Verify lossless round-trip back to world mm
    recon_mm = 10.0 * (
        res_loc_cm[:, :, 0:1] * Tv[None, :, :]
        + res_loc_cm[:, :, 1:2] * Bv[None, :, :]
        + res_loc_cm[:, :, 2:3] * vn_ov[None, :, :]
    )
    rt_err_mm = float(np.max(np.abs(recon_mm - residuals_mm)))
    # Check active buffer size for Loft's 1,807 mouth verts x 17 vec4f
    n_active_loft = 1807
    bytes_drape = n_active_loft * 17 * 16
    cap_bytes = 40000 * 16
    print(f"    Round-trip [T_v,B_v,N_v] mm->cm->mm max error = {rt_err_mm:.3e} mm")
    print(f"    DrapeBasis.bin footprint = {bytes_drape / 1024:.1f} KiB / {cap_bytes / 1024:.1f} KiB cap ({n_active_loft} active verts, 17 vec4f/vert)")

    # Gate summary
    gates = {
        "FD gradient < 1e-6": g_err < 1e-6,
        "Lip Press vol < 0.5%": abs(st_press["vol_err_pct"]) < 0.5,
        "Lip Press 0 inverted": st_press["n_inverted"] == 0,
        "Lip Press overlap < 0.01 mm": lip_pen_press < 0.01,
        "Deep Pucker vol < 0.5%": abs(st_puck["vol_err_pct"]) < 0.5,
        "Deep Pucker 0 inverted": st_puck["n_inverted"] == 0,
        "Deep Pucker everts (+Z)": dz_evert_max > 0.8,
        "Deep Pucker thickens (>1.1x)": (t1_u / t0_u) > 1.10 and (t1_l / t0_l) > 1.10,
        "Flute wavelength 2.5-4.5 mm": 2.5 <= th_buck["lam_onset_mm"] <= 4.5,
        "Orc Tusk pen == 0.000 mm": max_pen < 5e-4,
        "Orc Tusk 0 inverted": st_tusk["n_inverted"] == 0,
        "Orc Tusk vol < 0.5%": abs(st_tusk["vol_err_pct"]) < 0.5,
        "Orc Tusk lateral bulge > 0": lat_bulge_abs > 0.15,
        "ABI round-trip < 1e-12 mm": rt_err_mm < 1e-12,
    }
    print("\n" + "-" * 78)
    print("GATE SUMMARY:")
    all_ok = True
    for k, ok in gates.items():
        all_ok &= ok
        print(f"  [{'PASS' if ok else 'FAIL'}] {k}")
    print(f"\nElapsed: {time.perf_counter() - t0:.2f} s  |  Overall: {'ALL PASS' if all_ok else 'CHECK FAILURES'}")
    print("=" * 78)
    if not all_ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
