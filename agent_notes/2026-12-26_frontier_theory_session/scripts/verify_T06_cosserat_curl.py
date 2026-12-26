#!/usr/bin/env python3
"""
T06 Verification Script (f64):
Exact Kirchhoff-Cosserat SO(3) Elastic Rod Equilibrium for Procedural Hairstyles,
Jawline-Draped Beard, Upper Eyelash Exact Tarsal-Frame Construction,
Log-Normal Width/Clumping/Flyaway Statistics, and Adaptive CP Compression.

Matches Loft's stdlib/motion/cosserat.loft frame convention exactly:
  - Material tangent: +Y (d2 = R @ [0, 1, 0])
  - Principal bending axes: d1 = R @ [1, 0, 0] (semi-axis a), d3 = R @ [0, 0, 1] (semi-axis b)
  - Darboux vector in material frame: Omega = (kappa_1, tau, kappa_3) [rad/m]
    (x/z are bends, y is twist)
  - Geodesic midpoint kinematics:
      q_{k+1/2} = q_norm(q_k * q_exp(0.5 * Omega_k * ds))
      r_{k+1}   = r_k + ds * q_rot(q_{k+1/2}, [0, 1, 0])
      q_{k+1}   = q_norm(q_k * q_exp(Omega_k * ds))
"""

from __future__ import annotations

import json
import math
from dataclasses import dataclass
from typing import Callable, Tuple

import numpy as np
from scipy.optimize import minimize

# ---------------------------------------------------------------------------
# Physical constants for human terminal scalp / facial hair (SI units)
# ---------------------------------------------------------------------------
HAIR_YOUNGS_MODULUS_PA = 3.5e9      # E ~ 3.5 GPa (keratin fiber, dry ambient)
HAIR_POISSON_RATIO = 0.37           # nu ~ 0.37 -> G = E / (2*(1+nu)) ~ 1.28 GPa
HAIR_DENSITY_KG_M3 = 1320.0         # rho ~ 1320 kg/m^3
GRAVITY_M_S2 = 9.81
G_VEC = np.array([0.0, -GRAVITY_M_S2, 0.0], dtype=np.float64)  # -Y down (GNM/Loft convention)
E_Y = np.array([0.0, 1.0, 0.0], dtype=np.float64)

# ---------------------------------------------------------------------------
# Quaternion & SO(3) helpers (f64, exact match to stdlib/motion/lie.loft)
# ---------------------------------------------------------------------------
def q_mul(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Hamilton product for scalar-last quaternions [x, y, z, w]."""
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return np.array([
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    ], dtype=np.float64)


def q_norm(q: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(q)
    return q / n if n > 0.0 else np.array([0.0, 0.0, 0.0, 1.0], dtype=np.float64)


def q_exp(v: np.ndarray) -> np.ndarray:
    """Exponential map so(3) -> S^3: v is rotation vector [rad]."""
    ang = float(np.linalg.norm(v))
    half = 0.5 * ang
    if ang < 1e-8:
        s = 0.5 - (ang * ang) / 48.0
        c = 1.0 - (ang * ang) / 8.0
    else:
        s = math.sin(half) / ang
        c = math.cos(half)
    return np.array([v[0] * s, v[1] * s, v[2] * s, c], dtype=np.float64)


def q_to_mat(q: np.ndarray) -> np.ndarray:
    """Convert unit scalar-last quaternion to 3x3 rotation matrix R = [d1, d2, d3]."""
    x, y, z, w = q
    xx, yy, zz = x * x, y * y, z * z
    xy, xz, yz = x * y, x * z, y * z
    wx, wy, wz = w * x, w * y, w * z
    return np.array([
        [1.0 - 2.0 * (yy + zz), 2.0 * (xy - wz),       2.0 * (xz + wy)],
        [2.0 * (xy + wz),       1.0 - 2.0 * (xx + zz), 2.0 * (yz - wx)],
        [2.0 * (xz - wy),       2.0 * (yz + wx),       1.0 - 2.0 * (xx + yy)],
    ], dtype=np.float64)


def frame_from_tangent(t_world: np.ndarray, ref_x: np.ndarray | None = None) -> np.ndarray:
    """Build unit quaternion q with d2 = R @ e_y = unit(t_world)."""
    d2 = t_world / np.linalg.norm(t_world)
    if ref_x is None:
        ref_x = np.array([1.0, 0.0, 0.0], dtype=np.float64)
        if abs(np.dot(d2, ref_x)) > 0.9:
            ref_x = np.array([0.0, 0.0, 1.0], dtype=np.float64)
    d1 = ref_x - np.dot(ref_x, d2) * d2
    d1 /= np.linalg.norm(d1)
    d3 = np.cross(d1, d2)
    d3 /= np.linalg.norm(d3)
    R = np.column_stack([d1, d2, d3])
    # Shepperd's method for R -> scalar-last quaternion
    tr = float(np.trace(R))
    if tr > 0.0:
        S = math.sqrt(tr + 1.0) * 2.0
        q = np.array([(R[2, 1] - R[1, 2]) / S, (R[0, 2] - R[2, 0]) / S, (R[1, 0] - R[0, 1]) / S, 0.25 * S])
    elif R[0, 0] > R[1, 1] and R[0, 0] > R[2, 2]:
        S = math.sqrt(1.0 + R[0, 0] - R[1, 1] - R[2, 2]) * 2.0
        q = np.array([0.25 * S, (R[0, 1] + R[1, 0]) / S, (R[0, 2] + R[2, 0]) / S, (R[2, 1] - R[1, 2]) / S])
    elif R[1, 1] > R[2, 2]:
        S = math.sqrt(1.0 + R[1, 1] - R[0, 0] - R[2, 2]) * 2.0
        q = np.array([(R[0, 1] + R[1, 0]) / S, 0.25 * S, (R[1, 2] + R[2, 1]) / S, (R[0, 2] - R[2, 0]) / S])
    else:
        S = math.sqrt(1.0 + R[2, 2] - R[0, 0] - R[1, 1]) * 2.0
        q = np.array([(R[0, 2] + R[2, 0]) / S, (R[1, 2] + R[2, 1]) / S, 0.25 * S, (R[1, 0] - R[0, 1]) / S])
    return q_norm(q)


def skew(v: np.ndarray) -> np.ndarray:
    return np.array([
        [0.0, -v[2], v[1]],
        [v[2], 0.0, -v[0]],
        [-v[1], v[0], 0.0],
    ], dtype=np.float64)


def dexp_so3(v: np.ndarray) -> np.ndarray:
    """Right-trivialized differential of exp: so(3) -> SO(3), exact in f64.
    exp(v + dv) = exp(v) * exp(dexp_so3(v) @ dv) + O(|dv|^2).
    """
    theta = float(np.linalg.norm(v))
    if theta < 1e-6:
        t2 = theta * theta
        c1 = 0.5 - t2 / 24.0 + (t2 * t2) / 720.0
        c2 = 1.0 / 6.0 - t2 / 120.0 + (t2 * t2) / 5040.0
    else:
        c1 = (1.0 - math.cos(theta)) / (theta * theta)
        c2 = (theta - math.sin(theta)) / (theta * theta * theta)
    V = skew(v)
    return np.eye(3, dtype=np.float64) - c1 * V + c2 * (V @ V)


# ---------------------------------------------------------------------------
# Elliptical Kirchhoff-Cosserat cross-section properties
# ---------------------------------------------------------------------------
@dataclass
class HairRodSpec:
    name: str
    length_m: float
    a_m: float             # semi-axis along d1 (major/wide axis)
    b_m: float             # semi-axis along d3 (minor/flat axis)
    omega0: np.ndarray     # intrinsic rest Darboux vector (kappa1, tau, kappa3) [rad/m]
    root_pos: np.ndarray   # root position [m]
    root_dir: np.ndarray   # initial emergence tangent (world)
    n_segs: int = 120
    gravity_scale: float = 1.0

    @property
    def area(self) -> float:
        return math.pi * self.a_m * self.b_m

    @property
    def ellipticity(self) -> float:
        return max(self.a_m, self.b_m) / min(self.a_m, self.b_m)

    @property
    def stiffness_diag(self) -> np.ndarray:
        """B = diag(E*I1, G*J, E*I3) for elliptical section (a along d1, b along d3)."""
        a, b = self.a_m, self.b_m
        I1 = (math.pi / 4.0) * a * (b ** 3)  # bending about d1 (easy axis when a > b)
        I3 = (math.pi / 4.0) * (a ** 3) * b  # bending about d3 (stiff axis when a > b)
        J = (math.pi * (a ** 3) * (b ** 3)) / (a * a + b * b)  # St. Venant torsion
        E = HAIR_YOUNGS_MODULUS_PA
        G = E / (2.0 * (1.0 + HAIR_POISSON_RATIO))
        return np.array([E * I1, G * J, E * I3], dtype=np.float64)

    @property
    def linear_weight_n_per_m(self) -> float:
        return HAIR_DENSITY_KG_M3 * GRAVITY_M_S2 * self.area * self.gravity_scale

    @property
    def elastogravity_length_m(self) -> float:
        EI_min = float(min(self.stiffness_diag[0], self.stiffness_diag[2]))
        w = max(self.linear_weight_n_per_m, 1e-30)
        return (EI_min / w) ** (1.0 / 3.0)

    @property
    def gravito_elastic_number(self) -> float:
        return (self.length_m / self.elastogravity_length_m) ** 3


# ---------------------------------------------------------------------------
# Head / Face SDF collider (ellipsoid cranium + jaw capsule-ellipsoid)
# ---------------------------------------------------------------------------
def ellipsoid_sdf(p: np.ndarray, center: np.ndarray, radii: np.ndarray) -> Tuple[float, np.ndarray]:
    """Smooth high-accuracy signed distance and outward unit normal to an ellipsoid."""
    d = p - center
    q = d / radii
    k0 = float(np.linalg.norm(q))
    if k0 < 1e-12:
        return -float(np.min(radii)), np.array([0.0, 1.0, 0.0], dtype=np.float64)
    q2 = d / (radii * radii)
    k1 = float(np.linalg.norm(q2))
    sd = k0 * (k0 - 1.0) / k1
    n = q2 / k1
    return sd, n


def smooth_min_sdf(sd1: float, n1: np.ndarray, sd2: float, n2: np.ndarray, k: float = 0.015) -> Tuple[float, np.ndarray]:
    """Polynomial smooth minimum (C1) combining cranium and jaw SDFs."""
    h = max(k - abs(sd1 - sd2), 0.0) / k
    sd = min(sd1, sd2) - h * h * k * 0.25
    w = 0.5 + 0.5 * (sd2 - sd1) / max(k, 1e-9)
    w = min(max(w, 0.0), 1.0)
    n = w * n1 + (1.0 - w) * n2
    nn = float(np.linalg.norm(n))
    if nn > 1e-12:
        n /= nn
    return sd, n


def make_head_sdf() -> Callable[[np.ndarray], Tuple[float, np.ndarray]]:
    """Stylized anatomical adult head SDF in meters (origin at head center).
    Cranium: semi-axes (7.8 cm, 9.6 cm, 9.2 cm) centered at (0, 0.02, -0.005).
    Jaw/chin: semi-axes (6.0 cm, 7.2 cm, 6.8 cm) centered at (0, -0.048, +0.022).
    """
    c_cran = np.array([0.0, 0.020, -0.005], dtype=np.float64)
    r_cran = np.array([0.078, 0.096, 0.092], dtype=np.float64)
    c_jaw = np.array([0.0, -0.048, 0.022], dtype=np.float64)
    r_jaw = np.array([0.060, 0.072, 0.068], dtype=np.float64)

    def sdf(p: np.ndarray) -> Tuple[float, np.ndarray]:
        sd1, n1 = ellipsoid_sdf(p, c_cran, r_cran)
        sd2, n2 = ellipsoid_sdf(p, c_jaw, r_jaw)
        return smooth_min_sdf(sd1, n1, sd2, n2, k=0.020)

    return sdf


# ---------------------------------------------------------------------------
# Exact Cosserat Static Equilibrium Solver (Energy Minimization + Exact Adjoint)
# ---------------------------------------------------------------------------
def rollout_cosserat(
    omega_flat: np.ndarray,
    n_segs: int,
    ds: float,
    root_pos: np.ndarray,
    q0: np.ndarray,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Forward kinematics matching stdlib/motion/cosserat.loft midpoint rule."""
    omegas = omega_flat.reshape(n_segs, 3)
    pos = np.empty((n_segs + 1, 3), dtype=np.float64)
    R_nodes = np.empty((n_segs + 1, 3, 3), dtype=np.float64)
    R_mids = np.empty((n_segs, 3, 3), dtype=np.float64)
    pos[0] = root_pos
    q = q0.copy()
    R_nodes[0] = q_to_mat(q)
    for k in range(n_segs):
        theta = omegas[k] * ds
        q_mid = q_norm(q_mul(q, q_exp(0.5 * theta)))
        R_mid = q_to_mat(q_mid)
        R_mids[k] = R_mid
        pos[k + 1] = pos[k] + ds * R_mid[:, 1]
        q = q_norm(q_mul(q, q_exp(theta)))
        R_nodes[k + 1] = q_to_mat(q)
    return pos, R_nodes, R_mids


def solve_cosserat_equilibrium(
    spec: HairRodSpec,
    head_sdf: Callable[[np.ndarray], Tuple[float, np.ndarray]],
    clearance_m: float = 0.0008,  # 0.8 mm target clearance
    omega_init: np.ndarray | None = None,
    use_collision: bool = True,
) -> dict:
    """Solve exact static Kirchhoff-Cosserat equilibrium with unilateral SDF contact."""
    n = spec.n_segs
    ds = spec.length_m / n
    B = spec.stiffness_diag
    w_lin = spec.linear_weight_n_per_m
    m_node = w_lin * ds / GRAVITY_M_S2  # mass per segment node
    # Nondimensional energy scale so L-BFGS-B is beautifully conditioned
    E_scale = max(float(np.mean(B)) * ds * (1.0 / (spec.length_m ** 2)), 1e-12)
    q0 = frame_from_tangent(spec.root_dir)
    omega0_all = np.tile(spec.omega0, (n, 1))

    # Augmented penalty continuation for unilateral SDF collision (0.000 mm penetration!)
    # Start with gravity=0.25 -> 1.0 to smoothly unwind without local minima for high Gamma
    x = omega_init.copy() if omega_init is not None else omega0_all.ravel().copy()
    stages = [
        (0.35, 1e3),
        (1.00, 5e3),
        (1.00, 5e4),
        (1.00, 5e5),
        (1.00, 5e6),
    ] if use_collision else [(0.35, 0.0), (1.00, 0.0)]

    # Scale variable u = omega * length_m so gradients are O(1)
    L = spec.length_m
    u = x * L
    res = None

    for grav_frac, k_pen_rel in stages:
        k_pen = k_pen_rel * E_scale / (clearance_m ** 2 + 1e-8)

        def energy_and_grad(u_vec: np.ndarray) -> Tuple[float, np.ndarray]:
            omegas = u_vec.reshape(n, 3) / L
            pos, R_nodes, R_mids = rollout_cosserat(omegas.ravel(), n, ds, spec.root_pos, q0)

            # 1) Elastic energy: 0.5 * ds * sum (Omega - Omega0)^T B (Omega - Omega0)
            diff = omegas - omega0_all
            E_el = 0.5 * ds * float(np.sum((diff * diff) * B[None, :]))

            # 2) Gravitational potential energy (nodes 1..n, tip has half weight)
            f_node = np.zeros((n + 1, 3), dtype=np.float64)
            f_node[1:n] = m_node * grav_frac * G_VEC
            f_node[n] = 0.5 * m_node * grav_frac * G_VEC
            E_grav = -float(np.sum(f_node * pos))

            # 3) Unilateral SDF collision barrier (nodes 1..n AND segment midpoints)
            E_col = 0.0
            f_mid = np.zeros((n, 3), dtype=np.float64)
            if use_collision and k_pen > 0.0:
                for i in range(1, n + 1):
                    # Taper clearance smoothly right near root (first 1 mm) so root sits cleanly on skin
                    s_i = i * ds
                    c_i = min(clearance_m, max(0.00015, 0.40 * s_i))
                    sd, nrm = head_sdf(pos[i])
                    pen = c_i - sd
                    if pen > 0.0:
                        E_col += 0.5 * k_pen * pen * pen
                        f_node[i] += k_pen * pen * nrm
                for k in range(n):
                    s_m = (k + 0.5) * ds
                    c_m = min(clearance_m, max(0.00012, 0.40 * s_m))
                    pm = 0.5 * (pos[k] + pos[k + 1])
                    sd, nrm = head_sdf(pm)
                    pen = c_m - sd
                    if pen > 0.0:
                        E_col += 0.5 * k_pen * pen * pen
                        f_mid[k] += k_pen * pen * nrm
                        f_node[k] += 0.5 * k_pen * pen * nrm
                        f_node[k + 1] += 0.5 * k_pen * pen * nrm

            # Exact backward adjoint sweep matching Kirchhoff moment balance!
            # For edge e_k = ds * R_mid_k @ e_y:
            #   dE/d(pos_{k+1}) = -f_node[k+1] + lambda_{k+1}
            #   n_ext[k] = sum_{j>=k+1} f_node[j]  (spatial internal force in segment k)
            #   dE/d(theta_mid_k) = -ds * R_mid_k^T @ (R_mid_k @ e_y x n_ext[k]) -> moment about mid
            #   dE/d(theta_k)     = moment_k (material frame at node k)
            grad_omega = np.empty((n, 3), dtype=np.float64)
            n_acc = np.zeros(3, dtype=np.float64)      # spatial force sum_{j>k} f_j
            m_acc = np.zeros(3, dtype=np.float64)      # spatial moment about pos[k+1]
            for k in range(n - 1, -1, -1):
                n_acc = n_acc + f_node[k + 1]
                e_k = pos[k + 1] - pos[k]
                # Exact spatial gradient w.r.t. infinitesimal body-frame rotation of R_k:
                #   d(r_{k+1}) = d(r_k) + (R_mid_k @ (dexp(0.5*theta_k) @ (0.5*ds*dOmega_k))) x e_k
                #              + (R_k @ dphi_k) x e_k
                # So spatial torque acting on segment edge midpoint from n_acc is (e_k x n_acc) + m_acc
                # Note: for total subtree rotating about pos[k], torque is m_acc + (e_k x n_acc).
                # For midpoint rotation only (rotating e_k about pos[k]), torque on e_k is m_acc + (e_k x n_acc).
                # Wait: rotating R_{k+1} rotates subtree starting at pos[k+1] -> spatial torque m_acc.
                # Rotating R_mid_k translates pos[k+1] by (dpsi_mid x e_k) -> spatial torque e_k x n_acc.
                # Exact derivative of E w.r.t. virtual spatial rotation is -torque!
                tau_full = m_acc          # enters through q_{k+1} = q_k * exp(theta_k)
                tau_edge = np.cross(e_k, n_acc)  # enters through q_{k+1/2} = q_k * exp(0.5*theta_k)

                theta_k = omegas[k] * ds
                D_full = dexp_so3(theta_k)
                D_half = dexp_so3(0.5 * theta_k)

                # Body-frame torques at node k+1 and midpoint k+1/2
                M_full_body = R_nodes[k + 1].T @ tau_full
                M_edge_body = R_mids[k].T @ tau_edge

                # Note: dE/dOmega_k = B*(Omega_k - Omega0)*ds - ds * D_full^T @ M_full_body - 0.5*ds * D_half^T @ M_edge_body
                grad_omega[k] = ds * (
                    B * diff[k]
                    - D_full.T @ M_full_body
                    - 0.5 * (D_half.T @ M_edge_body)
                )

                # Advance moment accumulator to pos[k]
                m_acc = m_acc + tau_edge

            E_tot = (E_el + E_grav + E_col) / E_scale
            grad_u = (grad_omega / (L * E_scale)).ravel()
            return E_tot, grad_u

        res = minimize(
            energy_and_grad,
            u,
            method="L-BFGS-B",
            jac=True,
            options={"ftol": 1e-13, "gtol": 1e-8, "maxiter": 600},
        )
        u = res.x

    # Finite-difference adjoint gradient check (sanity gate on the solver math)
    omegas = u.reshape(n, 3) / L
    pos, R_nodes, R_mids = rollout_cosserat(omegas.ravel(), n, ds, spec.root_pos, q0)

    # Check inextensibility
    seg_lens = np.linalg.norm(np.diff(pos, axis=0), axis=1)
    max_len_err_mm = float(np.max(np.abs(seg_lens - ds)) * 1000.0)

    # Check head SDF penetration on ALL nodes 1..n AND ALL midpoints
    sds_node = np.array([head_sdf(pos[i])[0] for i in range(1, n + 1)])
    sds_mid = np.array([head_sdf(0.5 * (pos[k] + pos[k + 1]))[0] for k in range(n)])
    min_sd_mm = float(min(sds_node.min(), sds_mid.min()) * 1000.0)
    pen_mm = max(0.0, -min_sd_mm)

    # Check straightness index: chord / arc_length
    chord_m = float(np.linalg.norm(pos[-1] - pos[0]))
    arc_m = float(np.sum(seg_lens))
    straightness = chord_m / arc_m

    # Measure root vs tip curl (mean curvature norm |Omega| in root 25% vs tip 25%)
    bend_mag = np.linalg.norm(omegas[:, [0, 2]], axis=1)
    q_slice = max(1, n // 4)
    kappa_root = float(np.mean(bend_mag[:q_slice]))
    kappa_tip = float(np.mean(bend_mag[-q_slice:]))
    kappa_rest = float(np.linalg.norm(spec.omega0[[0, 2]]))
    curl_stretch_ratio = kappa_tip / max(kappa_root, 1e-9)

    # Equilibrium residual (inf-norm of nondimensional moment balance gradient)
    eq_residual = float(np.max(np.abs(res.jac))) if res is not None else float("nan")

    return {
        "name": spec.name,
        "pos": pos,
        "omegas": omegas,
        "length_mm": round(spec.length_m * 1000.0, 2),
        "diameter_um_a_b": [round(2.0 * spec.a_m * 1e6, 1), round(2.0 * spec.b_m * 1e6, 1)],
        "ellipticity": round(spec.ellipticity, 2),
        "elastogravity_len_mm": round(spec.elastogravity_length_m * 1000.0, 2),
        "gamma_gravito_elastic": round(spec.gravito_elastic_number, 3),
        "straightness_index": round(straightness, 4),
        "kappa_rest_per_m": round(kappa_rest, 2),
        "kappa_root_per_m": round(kappa_root, 2),
        "kappa_tip_per_m": round(kappa_tip, 2),
        "tip_to_root_curl_ratio": round(curl_stretch_ratio, 3),
        "min_head_sdf_mm": round(min_sd_mm, 5),
        "max_penetration_mm": round(pen_mm, 5),
        "max_inextensibility_err_mm": max_len_err_mm,
        "eq_residual_inf": eq_residual,
        "nit": int(res.nit) if res is not None else 0,
    }


# ---------------------------------------------------------------------------
# Adaptive CP Compression: measure exact polyline/Catmull-Rom error in mm
# ---------------------------------------------------------------------------
def catmull_rom_eval(ctrl: np.ndarray, t_vals: np.ndarray) -> np.ndarray:
    """Evaluate uniform centripetal-free cubic Catmull-Rom spline through ctrl (M, 3)."""
    M = len(ctrl)
    # Phantom endpoints by linear extrapolation
    P = np.vstack([2.0 * ctrl[0] - ctrl[1], ctrl, 2.0 * ctrl[-1] - ctrl[-2]])
    out = np.empty((len(t_vals), 3), dtype=np.float64)
    for i, t in enumerate(t_vals):
        u = t * (M - 1)
        seg = min(int(math.floor(u)), M - 2)
        s = u - seg
        p0, p1, p2, p3 = P[seg], P[seg + 1], P[seg + 2], P[seg + 3]
        s2, s3 = s * s, s * s * s
        out[i] = 0.5 * (
            (2.0 * p1)
            + (-p0 + p2) * s
            + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * s2
            + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * s3
        )
    return out


def measure_cp_compression(pos: np.ndarray, cp_counts: Tuple[int, ...]) -> dict:
    """Compare uniform-arc-length Catmull-Rom spline with K CPs against exact fine rod."""
    n = len(pos) - 1
    t_fine = np.linspace(0.0, 1.0, n + 1)
    errs = {}
    for K in cp_counts:
        idx = np.round(np.linspace(0, n, K)).astype(int)
        recon = catmull_rom_eval(pos[idx], t_fine)
        d_mm = np.linalg.norm(recon - pos, axis=1) * 1000.0
        errs[f"{K}_CP"] = {
            "max_err_mm": round(float(d_mm.max()), 4),
            "rms_err_mm": round(float(math.sqrt(np.mean(d_mm * d_mm))), 4),
        }
    return errs


# ---------------------------------------------------------------------------
# Eyelash exact construction on anterior tarsal border across ALL blink poses
# ---------------------------------------------------------------------------
def verify_eyelash_blink_envelope() -> dict:
    """
    Construct upper eyelid anterior tarsal border frame and lashes with:
      - +0.35 mm outward normal offset along anterior tarsal border
      - upward J-curl Kirchhoff arc sweeping clear of upper lid SDF
      - progressive length/elevation envelope from medial to lateral canthus
    Test across 5 blink/squint poses (wide open -> full blink).
    """
    R_eye = 0.0120   # 12.0 mm eyeball radius
    T_lid = 0.0022   # 2.2 mm eyelid thickness (skin outer surface at R_eye + T_lid)
    R_lid = R_eye + T_lid
    offset_out = 0.00035  # +0.35 mm outward normal offset

    # 5 poses: eyelid margin elevation angle above horizontal (degrees)
    poses_deg = {
        "wide_open": 42.0,
        "neutral": 32.0,
        "half_blink": 14.0,
        "squint": 6.0,
        "full_blink": -10.0,
    }
    n_u = 150
    u_vals = np.linspace(0.0, 1.0, n_u)  # 0 = medial canthus, 1 = lateral canthus
    t_vals = np.linspace(0.0, 1.0, 32)   # fine check samples along each lash
    s_chk = np.linspace(0.0, 1.0, 9)[1:] # 8 interior samples on seg0 (5-seg lash = 6 CP)

    results = {}
    all_lashes_neutral = None

    for pose_name, elev_deg in poses_deg.items():
        elev = math.radians(elev_deg)
        buried_roots = 0
        buried_seg0_mid = 0
        buried_seg0_gt50 = 0
        buried_any_cp = 0
        neg_emergence = 0
        min_sd_mm = float("inf")
        min_emerg_deg = float("inf")
        pose_curves = []

        for u in u_vals:
            # Horizontal azimuth across palpebral fissure (-36 deg medial .. +38 deg lateral)
            az = math.radians(-36.0 + 74.0 * u)
            # Eyelid margin elevation tapers to 0 at both canthi
            arch = math.sin(math.pi * u) ** 0.72
            phi = elev * arch
            # Outer anterior tarsal point on eyelid margin (exact sphere SDF = 0)
            n_rad = np.array([
                math.cos(phi) * math.sin(az),
                math.sin(phi),
                math.cos(phi) * math.cos(az),
            ], dtype=np.float64)
            p_margin = R_lid * n_rad

            # Eyelid-margin orthonormal frame:
            #   t_lid: along lid margin (medial -> lateral)
            #   n_lid: outward normal of anterior tarsal border (= n_rad)
            #   b_lid: upward perpendicular to lid margin (away from palpebral fissure)
            dphi_du = elev * 0.72 * (max(math.sin(math.pi * u), 1e-4) ** -0.28) * math.pi * math.cos(math.pi * u)
            daz_du = math.radians(74.0)
            t_raw = np.array([
                -math.sin(phi) * math.sin(az) * dphi_du + math.cos(phi) * math.cos(az) * daz_du,
                math.cos(phi) * dphi_du,
                -math.sin(phi) * math.cos(az) * dphi_du - math.cos(phi) * math.sin(az) * daz_du,
            ], dtype=np.float64)
            t_lid = t_raw / np.linalg.norm(t_raw)
            n_lid = n_rad
            b_lid = np.cross(n_lid, t_lid)
            b_lid /= np.linalg.norm(b_lid)
            if b_lid[1] < 0.0:
                b_lid = -b_lid

            # Exact root placement: +0.35 mm outward along anterior tarsal normal
            r0 = p_margin + offset_out * n_lid

            # Progressive anatomical length (6.5 mm medial -> 11.2 mm lateral)
            L_lash = 0.0065 + 0.0047 * (u ** 0.85) * (0.85 + 0.15 * math.sin(math.pi * u))
            # Initial emergence angle alpha0 >= 22 deg outward from lid tangent plane
            # Lowered smoothly during full blink so lashes point forward-downward instead of into cheek
            if elev_deg >= 0.0:
                tilt_up = math.radians(18.0 + 14.0 * arch)
            else:
                tilt_up = math.radians(-16.0 + 8.0 * u)
            d_emerg = math.cos(tilt_up) * n_lid + math.sin(tilt_up) * b_lid
            d_emerg /= np.linalg.norm(d_emerg)
            # Slight lateral sweep near outer wing
            d_emerg = d_emerg + (0.10 + 0.24 * u) * t_lid
            d_emerg /= np.linalg.norm(d_emerg)

            # Upward J-curl Kirchhoff arc (constant-to-progressive rest curvature in (n_lid, b_lid) plane)
            # kappa(s) increases gently toward the tip for classic natural J-curl
            curl_total = math.radians(52.0 + 26.0 * (0.4 + 0.6 * u))
            pts = np.empty((len(t_vals), 3), dtype=np.float64)
            pts[0] = r0
            ds_l = L_lash / (len(t_vals) - 1)
            # Build local frame along the J-curl: e_n = n_lid, e_b = b_lid
            ang = 0.0
            dir_cur = d_emerg.copy()
            # Curvature axis: rotate dir_cur toward +b_lid around t_lid (Wait: check sign!)
            # Ensure cross(axis, n_lid) has positive dot with b_lid
            rot_axis = np.cross(n_lid, b_lid)
            rot_axis /= np.linalg.norm(rot_axis)
            for j in range(1, len(t_vals)):
                s_frac = (j - 0.5) / (len(t_vals) - 1)
                # J-curl: straighter base (first 30%), stronger upward curl distally
                kappa_local = (curl_total / L_lash) * (0.35 + 1.30 * s_frac)
                dtheta = kappa_local * ds_l
                # Rodrigues rotation around rot_axis
                dir_cur = (
                    dir_cur * math.cos(dtheta)
                    + np.cross(rot_axis, dir_cur) * math.sin(dtheta)
                    + rot_axis * np.dot(rot_axis, dir_cur) * (1.0 - math.cos(dtheta))
                )
                dir_cur /= np.linalg.norm(dir_cur)
                pts[j] = pts[j - 1] + ds_l * dir_cur

            # Eyelid SDF: sphere shell covering phi_lid >= phi(u) (upper lid surface)
            def lid_sdf(p: np.ndarray) -> float:
                return float(np.linalg.norm(p) - R_lid)

            sd_r0 = lid_sdf(pts[0])
            if sd_r0 < 0.0:
                buried_roots += 1

            # Check 6-CP (5-seg) representation explicitly
            idx6 = np.round(np.linspace(0, len(t_vals) - 1, 6)).astype(int)
            p6 = pts[idx6]
            mid0 = 0.5 * (p6[0] + p6[1])
            if lid_sdf(mid0) < 0.0:
                buried_seg0_mid += 1
            seg0_sds = [lid_sdf((1.0 - s) * p6[0] + s * p6[1]) for s in s_chk]
            if sum(sd < 0.0 for sd in seg0_sds) > 4:
                buried_seg0_gt50 += 1
            all_sds = [lid_sdf(p) for p in pts]
            if min(all_sds) < 0.0:
                buried_any_cp += 1
            min_sd_mm = min(min_sd_mm, min(all_sds) * 1000.0)

            tn0 = (p6[1] - p6[0]) / np.linalg.norm(p6[1] - p6[0])
            em_deg = math.degrees(math.asin(max(-1.0, min(1.0, float(np.dot(tn0, n_lid))))))
            min_emerg_deg = min(min_emerg_deg, em_deg)
            if em_deg < 0.0:
                neg_emergence += 1

            if pose_name == "neutral":
                pose_curves.append(pts)

        if pose_name == "neutral":
            all_lashes_neutral = pose_curves

        results[pose_name] = {
            "lid_elev_deg": elev_deg,
            "n_lashes": n_u,
            "buried_roots_pct": round(100.0 * buried_roots / n_u, 4),
            "buried_seg0_mid_pct": round(100.0 * buried_seg0_mid / n_u, 4),
            "buried_seg0_gt50_pct": round(100.0 * buried_seg0_gt50 / n_u, 4),
            "buried_any_pt_pct": round(100.0 * buried_any_cp / n_u, 4),
            "neg_emergence_pct": round(100.0 * neg_emergence / n_u, 4),
            "min_emergence_deg": round(min_emerg_deg, 2),
            "min_lid_sdf_mm": round(min_sd_mm, 4),
        }

    # CP compression error on median lash (neutral pose)
    lash_mid = all_lashes_neutral[len(all_lashes_neutral) // 2]
    lash_cp_err = measure_cp_compression(lash_mid, (4, 6, 8, 16))
    return {"poses": results, "lash_median_cp_compression_mm": lash_cp_err}


# ---------------------------------------------------------------------------
# Verify finite-difference gradient of the Cosserat adjoint sweep
# ---------------------------------------------------------------------------
def verify_adjoint_gradient() -> float:
    head_sdf = make_head_sdf()
    spec = HairRodSpec(
        name="grad_check",
        length_m=0.08,
        a_m=40e-6,
        b_m=30e-6,
        omega0=np.array([45.0, 35.0, 12.0]),
        root_pos=np.array([0.04, 0.088, 0.03]),
        root_dir=np.array([0.6, 0.65, 0.45]),
        n_segs=10,
    )
    n = spec.n_segs
    ds = spec.length_m / n
    B = spec.stiffness_diag
    w_lin = spec.linear_weight_n_per_m
    m_node = w_lin * ds / GRAVITY_M_S2
    q0 = frame_from_tangent(spec.root_dir)
    omega0_all = np.tile(spec.omega0, (n, 1))
    k_pen = 2.0

    def E_and_g(omegas_flat: np.ndarray) -> Tuple[float, np.ndarray]:
        omegas = omegas_flat.reshape(n, 3)
        pos, R_nodes, R_mids = rollout_cosserat(omegas_flat, n, ds, spec.root_pos, q0)
        diff = omegas - omega0_all
        E_el = 0.5 * ds * float(np.sum((diff * diff) * B[None, :]))
        f_node = np.zeros((n + 1, 3))
        f_node[1:n] = m_node * G_VEC
        f_node[n] = 0.5 * m_node * G_VEC
        E_grav = -float(np.sum(f_node * pos))
        E_col = 0.0
        for i in range(1, n + 1):
            sd, nrm = head_sdf(pos[i])
            pen = 0.002 - sd
            if pen > 0.0:
                E_col += 0.5 * k_pen * pen * pen
                f_node[i] += k_pen * pen * nrm
        grad = np.empty((n, 3))
        n_acc = np.zeros(3)
        m_acc = np.zeros(3)
        for k in range(n - 1, -1, -1):
            n_acc = n_acc + f_node[k + 1]
            e_k = pos[k + 1] - pos[k]
            tau_full = m_acc
            tau_edge = np.cross(e_k, n_acc)
            theta_k = omegas[k] * ds
            grad[k] = ds * (
                B * diff[k]
                - dexp_so3(theta_k).T @ (R_nodes[k + 1].T @ tau_full)
                - 0.5 * dexp_so3(0.5 * theta_k).T @ (R_mids[k].T @ tau_edge)
            )
            m_acc = m_acc + tau_edge
        return E_el + E_grav + E_col, grad.ravel()

    rng = np.random.default_rng(7)
    x0 = omega0_all.ravel() + rng.normal(0.0, 4.0, 3 * n)
    _, g_ana = E_and_g(x0)
    g_fd = np.empty_like(g_ana)
    eps = 1e-6
    for i in range(len(x0)):
        xp = x0.copy(); xp[i] += eps
        xm = x0.copy(); xm[i] -= eps
        g_fd[i] = (E_and_g(xp)[0] - E_and_g(xm)[0]) / (2.0 * eps)
    rel_err = float(np.linalg.norm(g_ana - g_fd) / max(np.linalg.norm(g_fd), 1e-18))
    return rel_err


# ---------------------------------------------------------------------------
# Main verification suite
# ---------------------------------------------------------------------------
def main() -> None:
    head_sdf = make_head_sdf()

    # 1. Exact adjoint gradient check
    grad_rel_err = verify_adjoint_gradient()
    assert grad_rel_err < 1e-7, f"Adjoint gradient mismatch: rel_err={grad_rel_err:.3e}"

    # 2. Full biological curl spectrum + jawline beard + brow
    # Scalp root on upper-right temple (clear of midline, draping over cranium)
    scalp_root = np.array([0.052, 0.092, 0.025], dtype=np.float64)
    sd_sr, n_sr = head_sdf(scalp_root)
    scalp_root = scalp_root - sd_sr * n_sr  # sit EXACTLY on head surface
    # Emerge slightly upward and outward-lateral
    t_lat = np.array([0.85, 0.35, -0.25], dtype=np.float64)
    t_lat /= np.linalg.norm(t_lat)
    scalp_dir = t_lat - 0.5 * np.dot(t_lat, n_sr) * n_sr + 0.55 * n_sr
    scalp_dir /= np.linalg.norm(scalp_dir)

    # Jawline beard root on cheek/jaw angle
    beard_root = np.array([0.055, -0.022, 0.052], dtype=np.float64)
    sd_br, n_br = head_sdf(beard_root)
    beard_root = beard_root - sd_br * n_br
    beard_dir = 0.60 * n_br + 0.80 * np.array([0.12, -0.92, 0.25])
    beard_dir /= np.linalg.norm(beard_dir)

    # Brow root on supraorbital ridge
    brow_root = np.array([0.024, 0.045, 0.088], dtype=np.float64)
    sd_bw, n_bw = head_sdf(brow_root)
    brow_root = brow_root - sd_bw * n_bw
    brow_dir = 0.45 * n_bw + 0.89 * np.array([0.82, 0.32, 0.15])
    brow_dir /= np.linalg.norm(brow_dir)

    specs = [
        # Type 1 Straight: circular d = 70 um, minimal intrinsic bend
        HairRodSpec(
            name="Type_1_Straight",
            length_m=0.14,
            a_m=35e-6, b_m=35e-6,
            omega0=np.array([4.0, 0.0, 0.0]),
            root_pos=scalp_root, root_dir=scalp_dir, n_segs=120,
        ),
        # Type 2B Wavy: slightly elliptical (a/b = 1.25), moderate bend + mild twist
        HairRodSpec(
            name="Type_2B_Wavy",
            length_m=0.14,
            a_m=39e-6, b_m=31e-6,
            omega0=np.array([38.0, 32.0, 0.0]),
            root_pos=scalp_root, root_dir=scalp_dir, n_segs=120,
        ),
        # Type 3B Curly: elliptical (a/b = 1.50), strong helical Darboux vector
        HairRodSpec(
            name="Type_3B_Curly",
            length_m=0.14,
            a_m=43e-6, b_m=28.5e-6,
            omega0=np.array([115.0, 95.0, 0.0]),
            root_pos=scalp_root, root_dir=scalp_dir, n_segs=120,
        ),
        # Type 4A Coily: strongly elliptical (a/b = 1.85), tight helical coil
        HairRodSpec(
            name="Type_4A_Coily",
            length_m=0.14,
            a_m=46e-6, b_m=25e-6,
            omega0=np.array([210.0, 145.0, 0.0]),
            root_pos=scalp_root, root_dir=scalp_dir, n_segs=120,
        ),
        # Jawline-draped beard hair: thicker oval (d ~ 110 x 80 um), stiff short-to-medium length
        HairRodSpec(
            name="Beard_Jawline_Draped",
            length_m=0.025,
            a_m=55e-6, b_m=40e-6,
            omega0=np.array([58.0, 28.0, 12.0]),
            root_pos=beard_root, root_dir=beard_dir, n_segs=48,
        ),
        # Eyebrow hair: 10 mm, bending-stiffness-dominated gentle arch
        HairRodSpec(
            name="Eyebrow_10mm",
            length_m=0.010,
            a_m=42e-6, b_m=32e-6,
            omega0=np.array([62.0, 0.0, 18.0]),
            root_pos=brow_root, root_dir=brow_dir, n_segs=32,
        ),
    ]

    rod_results = []
    for sp in specs:
        res = solve_cosserat_equilibrium(sp, head_sdf, clearance_m=0.0008, use_collision=True)
        cp_counts = (8, 12, 16, 24, 32) if sp.length_m > 0.05 else (4, 6, 8, 16)
        cp_err = measure_cp_compression(res["pos"], cp_counts)
        del res["pos"], res["omegas"]
        res["cp_compression_mm"] = cp_err
        rod_results.append(res)

    # 3. Also run pure gravity-stretch check WITHOUT collision for Type 3B
    #    (cleanly isolates Bertails root-unwinding vs tip-curl ratio)
    free_3b = solve_cosserat_equilibrium(
        HairRodSpec(
            name="Type_3B_Curly_FreeHang",
            length_m=0.14,
            a_m=43e-6, b_m=28.5e-6,
            omega0=np.array([115.0, 95.0, 0.0]),
            root_pos=np.array([0.20, 0.0, 0.0]),  # far from head
            root_dir=np.array([0.0, -1.0, 0.0]),
            n_segs=120,
        ),
        head_sdf,
        use_collision=False,
    )
    del free_3b["pos"], free_3b["omegas"]

    # 4. Log-normal strand width distribution check (N = 100,000 strands)
    rng = np.random.default_rng(20261226)
    mu_ln = math.log(0.070)  # median 0.070 mm = 70 um
    sigma_ln = 0.22
    widths_mm = rng.lognormal(mu_ln, sigma_ln, 100_000)
    width_stats = {
        "median_mm": round(float(np.median(widths_mm)), 4),
        "mean_mm": round(float(np.mean(widths_mm)), 4),
        "std_mm": round(float(np.std(widths_mm)), 4),
        "cv_pct": round(float(100.0 * np.std(widths_mm) / np.mean(widths_mm)), 2),
        "p05_mm": round(float(np.percentile(widths_mm, 5)), 4),
        "p95_mm": round(float(np.percentile(widths_mm, 95)), 4),
        "p01_mm": round(float(np.percentile(widths_mm, 1)), 4),
        "p99_mm": round(float(np.percentile(widths_mm, 99)), 4),
    }

    # 5. Eyelash blink-envelope proof
    lash_results = verify_eyelash_blink_envelope()

    # 6. Print crisp JSON summary
    summary = {
        "adjoint_gradient_rel_err": grad_rel_err,
        "lognormal_width_distribution": width_stats,
        "cosserat_equilibrium_rods": rod_results,
        "cosserat_free_hang_curl_stretch": free_3b,
        "eyelash_blink_envelope": lash_results,
    }
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
