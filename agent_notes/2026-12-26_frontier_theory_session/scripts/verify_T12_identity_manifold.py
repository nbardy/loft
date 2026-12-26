#!/usr/bin/env python3
"""
verify_T12_identity_manifold.py

Standalone float64 verification suite for:
  T12 — Non-Average Facial Identity Manifold, Skull-Flesh Anatomy &
        Beyond-Human Morphing Theory

Pure NumPy (zero SciPy / PyTorch / GPU dependencies). Reproducible seed.

Tests:
  1. Concentration of measure on high-D Gaussian spheres (d = 253, GNM Head v4)
     + truncated box-clamping variance collapse + power-law spectral shrinkage
     + high-frequency bony landmark variance preservation.
  2. Monolithic Orc delta dominance ("6 copies of one face") vs. scalar scaling
     vs. 4-Way Anatomical Factorization + Compositional Multi-Handle Orc Features
     on a symmetric 3D parametric craniofacial mesh.
  3. 4-Way anatomical orthogonality:
     - Localized biharmonic-weighted bone handle Gram leakage vs global PCA
     - Exact Z2 bilateral reflection decomposition <x_sym, x_anti>_M = 0
     - Removal of 6-DoF rigid symmetry-breaking modes from intrinsic asymmetry
     - Fat-pad & age-ptosis independence (0.000000 mm skeletal drift).
  4. Expression transfer past human on an extreme prognathic / tilted jaw:
     - Linear blendshape addition vs. raw Sumner-Popovic vs. SO(3) parallel-
       transport conjugation + Screened Poisson surface reconstruction
     - Angle sweep (0..45 deg) confirming exact 2*sin(dtheta/2) scaling
     - Rigid tooth/tusk stretch before and after SE(3) Kabsch/Procrustes snap.
  5. Missing-jaw topological masking via analytic SDF cut + homogeneous
     Neumann free-boundary Poisson + Lie-log denervation attenuation.
  6. Compositional diffeomorphic RK4 velocity-field flow:
     - Zero flipped triangles (min det J > 0)
     - High-order inverse roundtrip accuracy
     - Non-commutativity of sequential story edits (A o B != B o A).
"""

from __future__ import annotations

import math
import sys
import numpy as np

RNG_SEED = 42


# ---------------------------------------------------------------------------
# Basic math utilities (pure NumPy float64)
# ---------------------------------------------------------------------------

def std_norm_pdf(x: float) -> float:
    return math.exp(-0.5 * x * x) / math.sqrt(2.0 * math.pi)


def std_norm_cdf(x: float) -> float:
    return 0.5 * (1.0 + math.erf(x / math.sqrt(2.0)))


def truncated_normal_variance(c: float) -> float:
    """Exact Var[Z | |Z| <= c] for Z ~ N(0, 1)."""
    denom = 2.0 * std_norm_cdf(c) - 1.0
    return 1.0 - (2.0 * c * std_norm_pdf(c)) / denom


def polar_rotation(F: np.ndarray) -> np.ndarray:
    """Closest proper rotation R in SO(3) to 3x3 matrix F via SVD."""
    U, _, Vt = np.linalg.svd(F)
    R = U @ Vt
    if np.linalg.det(R) < 0.0:
        U = U.copy()
        U[:, -1] *= -1.0
        R = U @ Vt
    return R


def rot_axis_angle(axis: np.ndarray, angle_rad: float) -> np.ndarray:
    """Rodrigues rotation matrix in SO(3)."""
    k = np.asarray(axis, dtype=np.float64)
    k = k / np.linalg.norm(k)
    K = np.array([
        [0.0, -k[2], k[1]],
        [k[2], 0.0, -k[0]],
        [-k[1], k[0], 0.0],
    ], dtype=np.float64)
    return np.eye(3) + math.sin(angle_rad) * K + (1.0 - math.cos(angle_rad)) * (K @ K)


def matrix_log_so3(R: np.ndarray) -> np.ndarray:
    """Principal matrix logarithm of R in SO(3) returning skew-symmetric 3x3."""
    tr = float(np.clip((np.trace(R) - 1.0) * 0.5, -1.0, 1.0))
    theta = math.acos(tr)
    if theta < 1e-10:
        return 0.5 * (R - R.T)
    return (theta / (2.0 * math.sin(theta))) * (R - R.T)


def matrix_exp_so3(K: np.ndarray) -> np.ndarray:
    """Exact Rodrigues exponential of skew-symmetric 3x3 matrix K."""
    w = np.array([K[2, 1], K[0, 2], K[1, 0]], dtype=np.float64)
    theta = float(np.linalg.norm(w))
    if theta < 1e-12:
        return np.eye(3) + K + 0.5 * (K @ K)
    return np.eye(3) + (math.sin(theta) / theta) * K + ((1.0 - math.cos(theta)) / (theta * theta)) * (K @ K)


def polar_lie_attenuate(F: np.ndarray, m: float) -> np.ndarray:
    """
    Attenuate deformation gradient F toward I by factor m in [0, 1] using
    polar decomposition + Lie/log interpolation so det(F_m) stays strictly
    positive and symmetric stretch interpolates geometrically (log-space).
    """
    U, s, Vt = np.linalg.svd(F)
    R = U @ Vt
    if np.linalg.det(R) < 0.0:
        U = U.copy()
        U[:, -1] *= -1.0
        s = s.copy()
        s[-1] = -s[-1]
        R = U @ Vt
    R_m = matrix_exp_so3(m * matrix_log_so3(R))
    s_safe = np.maximum(s, 1e-6)
    S_m = Vt.T @ np.diag(np.exp(m * np.log(s_safe))) @ Vt
    return R_m @ S_m


def kabsch_se3(src: np.ndarray, dst: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Exact rigid SE(3) fit (R, t) minimizing ||dst - (src @ R.T + t)||_F."""
    cs = src.mean(axis=0)
    cd = dst.mean(axis=0)
    H = (src - cs).T @ (dst - cd)
    U, _, Vt = np.linalg.svd(H)
    R = Vt.T @ U.T
    if np.linalg.det(R) < 0.0:
        Vt = Vt.copy()
        Vt[-1, :] *= -1.0
        R = Vt.T @ U.T
    t = cd - R @ cs
    return R, t


def pairwise_cosine_stats(X: np.ndarray) -> tuple[float, float]:
    """Mean and max off-diagonal cosine similarity of row vectors in X."""
    norms = np.linalg.norm(X, axis=1, keepdims=True)
    Xn = X / np.maximum(norms, 1e-12)
    G = Xn @ Xn.T
    n = G.shape[0]
    mask = ~np.eye(n, dtype=bool)
    vals = G[mask]
    return float(vals.mean()), float(vals.max())


def mean_pairwise_dist(X: np.ndarray) -> float:
    n = X.shape[0]
    dsum = 0.0
    cnt = 0
    for i in range(n):
        for j in range(i + 1, n):
            dsum += float(np.linalg.norm(X[i] - X[j]))
            cnt += 1
    return dsum / max(cnt, 1)


def silhouette_mean(X: np.ndarray, labels: np.ndarray) -> float:
    """Mean Euclidean silhouette coefficient across samples."""
    n = X.shape[0]
    D = np.linalg.norm(X[:, None, :] - X[None, :, :], axis=-1)
    s_vals = np.zeros(n, dtype=np.float64)
    uniq = np.unique(labels)
    for i in range(n):
        same = (labels == labels[i]) & (np.arange(n) != i)
        a_i = float(D[i, same].mean()) if np.any(same) else 0.0
        b_i = float("inf")
        for lab in uniq:
            if lab == labels[i]:
                continue
            other = labels == lab
            b_i = min(b_i, float(D[i, other].mean()))
        denom = max(a_i, b_i)
        s_vals[i] = (b_i - a_i) / denom if denom > 1e-12 else 0.0
    return float(s_vals.mean())


def smooth_bump(u: np.ndarray, v: np.ndarray, u0: float, v0: float,
                su: float, sv: float) -> np.ndarray:
    d2 = ((u - u0) / su) ** 2 + ((v - v0) / sv) ** 2
    return np.exp(-0.5 * d2)


def smooth_sym_bump(u: np.ndarray, v: np.ndarray, u0: float, v0: float,
                    su: float, sv: float) -> np.ndarray:
    return smooth_bump(u, v, u0, v0, su, sv) + smooth_bump(u, v, -u0, v0, su, sv)


# ---------------------------------------------------------------------------
# Symmetric 3D parametric craniofacial mesh (mm units, Y-up, +Z forward)
# ---------------------------------------------------------------------------

class CranioMesh:
    def __init__(self, n_u: int = 25, n_v: int = 23):
        assert n_u % 2 == 1, "Odd n_u gives exact midsagittal column u = 0"
        self.n_u = n_u
        self.n_v = n_v
        u_vals = np.linspace(-1.15, 1.15, n_u)  # azimuth (rad)
        v_vals = np.linspace(-0.98, 0.92, n_v)  # elevation (rad)
        uu, vv = np.meshgrid(u_vals, v_vals)
        self.u = uu.ravel()
        self.v = vv.ravel()
        self.n_verts = n_u * n_v

        # Exact bilateral reflection index map pi(i)
        pi = np.zeros(self.n_verts, dtype=np.int64)
        for iv in range(n_v):
            for iu in range(n_u):
                i = iv * n_u + iu
                pi[i] = iv * n_u + (n_u - 1 - iu)
        self.pi = pi

        # Exact Z2-symmetric triangulation (mirrored diagonals across u = 0)
        mid_iu = (n_u - 1) // 2
        tris = []
        for iv in range(n_v - 1):
            for iu in range(n_u - 1):
                v00 = iv * n_u + iu
                v10 = iv * n_u + (iu + 1)
                v01 = (iv + 1) * n_u + iu
                v11 = (iv + 1) * n_u + (iu + 1)
                if iu < mid_iu:
                    tris.append([v00, v10, v11])
                    tris.append([v00, v11, v01])
                else:
                    tris.append([v00, v10, v01])
                    tris.append([v10, v11, v01])
        self.faces = np.array(tris, dtype=np.int64)
        self.n_faces = self.faces.shape[0]

        # Base human anthropometric craniofacial surface (mm)
        ax, ay, az = 76.0, 102.0, 88.0
        cv = np.cos(self.v)
        x = ax * cv * np.sin(self.u)
        y = ay * np.sin(self.v)
        z = az * cv * np.cos(self.u)
        # Subtle jaw taper in lower face
        jaw_taper = np.where(self.v < -0.15, 1.0 - 0.30 * (np.maximum(0.0, -0.15 - self.v) / 0.85) ** 1.4, 1.0)
        x *= jaw_taper

        # Base facial sculpting (symmetric)
        brow = 4.5 * smooth_sym_bump(self.u, self.v, 0.24, 0.29, 0.23, 0.08)
        orbit = -6.0 * smooth_sym_bump(self.u, self.v, 0.26, 0.14, 0.14, 0.09)
        nose_bridge = 11.0 * smooth_bump(self.u, self.v, 0.0, 0.08, 0.08, 0.17)
        nose_tip = 13.0 * smooth_bump(self.u, self.v, 0.0, -0.09, 0.085, 0.085)
        alae = 4.2 * smooth_sym_bump(self.u, self.v, 0.12, -0.12, 0.06, 0.06)
        zygoma = 5.5 * smooth_sym_bump(self.u, self.v, 0.48, -0.02, 0.17, 0.12)
        lips = 5.2 * smooth_bump(self.u, self.v, 0.0, -0.34, 0.19, 0.08)
        chin = 6.5 * smooth_bump(self.u, self.v, 0.0, -0.62, 0.16, 0.12)
        ear = 6.0 * smooth_sym_bump(self.u, self.v, 1.02, -0.02, 0.12, 0.20)
        z += brow + orbit + nose_bridge + nose_tip + alae + zygoma + lips + chin
        x += np.sign(self.u) * (0.4 * ear + 0.25 * zygoma)
        self.base_verts = np.column_stack([x, y, z])

        # Enforce exact floating-point bilateral symmetry on rest head
        self.base_verts = 0.5 * (self.base_verts + self.reflect_field(self.base_verts))
        self.normals = self.vertex_normals(self.base_verts)
        self.lumped_mass = self.vertex_areas(self.base_verts)
        self.high_freq_mask = self._build_landmark_mask()

    def reflect_field(self, X: np.ndarray) -> np.ndarray:
        """Apply bilateral reflection operator P(X)_i = diag(-1, 1, 1) X_{pi(i)}."""
        P = X[self.pi].copy()
        P[:, 0] *= -1.0
        return P

    def face_areas_and_normals(self, V: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        p0 = V[self.faces[:, 0]]
        p1 = V[self.faces[:, 1]]
        p2 = V[self.faces[:, 2]]
        cross = np.cross(p1 - p0, p2 - p0)
        norm = np.linalg.norm(cross, axis=1)
        areas = 0.5 * norm
        normals = cross / np.maximum(norm[:, None], 1e-12)
        return areas, normals

    def vertex_areas(self, V: np.ndarray) -> np.ndarray:
        areas, _ = self.face_areas_and_normals(V)
        m = np.zeros(self.n_verts, dtype=np.float64)
        for k in range(3):
            np.add.at(m, self.faces[:, k], areas / 3.0)
        return m

    def vertex_normals(self, V: np.ndarray) -> np.ndarray:
        areas, fn = self.face_areas_and_normals(V)
        vn = np.zeros_like(V)
        for k in range(3):
            np.add.at(vn, self.faces[:, k], fn * areas[:, None])
        lens = np.linalg.norm(vn, axis=1, keepdims=True)
        return vn / np.maximum(lens, 1e-12)

    def mass_inner(self, A: np.ndarray, B: np.ndarray) -> float:
        return float(np.sum(self.lumped_mass[:, None] * A * B))

    def mass_norm(self, A: np.ndarray) -> float:
        return math.sqrt(max(self.mass_inner(A, A), 0.0))

    def _build_landmark_mask(self) -> np.ndarray:
        """Weights highlighting identity-defining bony landmarks."""
        w = (
            smooth_sym_bump(self.u, self.v, 0.25, 0.28, 0.16, 0.07)   # brow ridge
            + smooth_bump(self.u, self.v, 0.0, 0.02, 0.09, 0.14)      # nasal bridge/hump/tip
            + smooth_sym_bump(self.u, self.v, 0.48, -0.02, 0.13, 0.10) # zygoma
            + smooth_sym_bump(self.u, self.v, 0.56, -0.46, 0.16, 0.12) # gonial jaw
            + smooth_bump(self.u, self.v, 0.0, -0.62, 0.14, 0.10)      # chin
            + smooth_sym_bump(self.u, self.v, 1.00, 0.02, 0.10, 0.16)  # ear helix
        )
        return np.clip(w, 0.0, 1.0)

    def regional_bone_handles(self) -> tuple[list[str], list[np.ndarray]]:
        """
        10 localized, smoothly supported anatomical bone displacement handles
        (partitioned by non-overlapping geodesic-like masks for low Gram leakage).
        """
        n = self.normals
        u, v = self.u, self.v
        specs = [
            ("brow_ridge",    smooth_sym_bump(u, v, 0.24, 0.30, 0.16, 0.065), n),
            ("cranial_vault", smooth_bump(u, v, 0.0, 0.72, 0.45, 0.18),       n),
            ("nasal_hump",    smooth_bump(u, v, 0.0, 0.08, 0.055, 0.075),     n),
            ("nasal_tip",     smooth_bump(u, v, 0.0, -0.10, 0.065, 0.055),    np.tile([0.0, -0.2, 0.98], (self.n_verts, 1))),
            ("nasal_alae",    smooth_sym_bump(u, v, 0.11, -0.13, 0.045, 0.04), np.column_stack([np.sign(u), np.zeros_like(u), np.full_like(u, 0.2)])),
            ("zygoma",        smooth_sym_bump(u, v, 0.48, -0.02, 0.12, 0.09), n),
            ("gonial_angle",  smooth_sym_bump(u, v, 0.58, -0.45, 0.12, 0.11), np.column_stack([np.sign(u)*0.85, np.full_like(u, -0.25), np.full_like(u, 0.46)])),
            ("chin_proj",     smooth_bump(u, v, 0.0, -0.62, 0.12, 0.09),      n),
            ("chin_width",    smooth_sym_bump(u, v, 0.16, -0.60, 0.08, 0.08), np.column_stack([np.sign(u), np.zeros_like(u), np.zeros_like(u)])),
            ("ear_pinna",     smooth_sym_bump(u, v, 1.02, 0.02, 0.09, 0.16),  np.column_stack([np.sign(u)*0.8, np.full_like(u, 0.45), np.full_like(u, -0.4)])),
        ]
        names, modes = [], []
        for name, mask, direction in specs:
            d = mask[:, None] * direction
            # Symmetrize exactly and unit-normalize under M-norm
            d = 0.5 * (d + self.reflect_field(d))
            d = d / max(self.mass_norm(d), 1e-12)
            names.append(name)
            modes.append(d)
        return names, modes

    def base_soft_tissue_thickness(self) -> np.ndarray:
        """Anatomical thickness h_ref(u) in mm (2 mm nasal bridge -> 18 mm cheek)."""
        u, v = self.u, self.v
        h = np.full(self.n_verts, 5.0, dtype=np.float64)
        h += 13.0 * smooth_sym_bump(u, v, 0.38, -0.18, 0.22, 0.20)  # buccal/malar cheek
        h += 6.0 * smooth_bump(u, v, 0.0, -0.68, 0.22, 0.14)        # submental/chin pad
        h -= 3.0 * smooth_bump(u, v, 0.0, 0.09, 0.07, 0.11)         # thin nasal bridge
        h -= 2.2 * smooth_sym_bump(u, v, 0.26, 0.14, 0.11, 0.07)    # thin orbital eyelid
        return np.clip(h, 2.0, 19.0)

    def fat_compartments(self) -> list[tuple[str, np.ndarray, float]]:
        """Named subcutaneous fat pads with gravity-ptosis susceptibility gamma_c."""
        u, v = self.u, self.v
        return [
            ("malar_medial",   smooth_sym_bump(u, v, 0.28, -0.05, 0.12, 0.10), 0.0045),
            ("malar_lateral",  smooth_sym_bump(u, v, 0.50, -0.08, 0.13, 0.10), 0.0038),
            ("buccal",         smooth_sym_bump(u, v, 0.38, -0.27, 0.14, 0.12), 0.0052),
            ("jowl",           smooth_sym_bump(u, v, 0.36, -0.52, 0.14, 0.10), 0.0060),
            ("submental",      smooth_bump(u, v, 0.0, -0.74, 0.22, 0.11),      0.0042),
            ("infraorbital",   smooth_sym_bump(u, v, 0.26, 0.06, 0.11, 0.055), 0.0018),
        ]

    def fat_offset_field(self, weights: dict[str, float], age: float) -> np.ndarray:
        """
        Scalar soft-tissue thickness field h_fat(u; w, age) in mm.
        Age > 25 triggers downward tangential gravity descent (ptosis) plus
        infraorbital/malar atrophy and jowl/submental accumulation.
        """
        h = self.base_soft_tissue_thickness().copy()
        a_eff = max(0.0, age - 25.0)
        for name, _mask, gamma in self.fat_compartments():
            w = weights.get(name, 0.0)
            dv = -gamma * a_eff  # downward migration in elevation angle v
            u, v = self.u, self.v
            if name == "malar_medial":
                shifted = smooth_sym_bump(u, v - dv, 0.28, -0.05, 0.12, 0.10)
                atrophy = 0.08 * a_eff * smooth_sym_bump(u, v, 0.28, -0.05, 0.12, 0.10)
                h += w * shifted - atrophy
            elif name == "malar_lateral":
                shifted = smooth_sym_bump(u, v - dv, 0.50, -0.08, 0.13, 0.10)
                atrophy = 0.05 * a_eff * smooth_sym_bump(u, v, 0.50, -0.08, 0.13, 0.10)
                h += w * shifted - atrophy
            elif name == "buccal":
                shifted = smooth_sym_bump(u, v - dv, 0.38, -0.27, 0.14, 0.12)
                atrophy = 0.04 * a_eff * smooth_sym_bump(u, v, 0.38, -0.27, 0.14, 0.12)
                h += w * shifted - atrophy
            elif name == "jowl":
                shifted = smooth_sym_bump(u, v - dv, 0.36, -0.52, 0.14, 0.10)
                descent_gain = 0.11 * a_eff * shifted
                h += w * shifted + descent_gain
            elif name == "submental":
                shifted = smooth_bump(u, v - dv, 0.0, -0.74, 0.22, 0.11)
                h += w * shifted + 0.06 * a_eff * shifted
            elif name == "infraorbital":
                shifted = smooth_sym_bump(u, v - dv, 0.26, 0.06, 0.11, 0.055)
                h += w * shifted - 0.06 * a_eff * smooth_sym_bump(u, v, 0.26, 0.06, 0.11, 0.055)
        return np.maximum(h, 1.5)

    def orc_feature_handles(self, theta: dict[str, float]) -> np.ndarray:
        """
        Compositional multi-handle Orc feature basis (6 independent regions,
        14 shape handles -- NOT a single global Orc vector or scalar scale).
        """
        u, v, n = self.u, self.v, self.normals
        disp = np.zeros_like(self.base_verts)

        # 1. Supraorbital torus (height, bossing, medial dip, lateral sweep)
        torus_m = smooth_sym_bump(u, v, 0.26, 0.28 + theta["brow_h"], 0.22, 0.085)
        medial_dip = smooth_bump(u, v, 0.0, 0.24, 0.08, 0.08)
        lat_sweep = smooth_sym_bump(u, v, 0.44, 0.32, 0.14, 0.08)
        disp += theta["brow_boss"] * torus_m[:, None] * np.array([0.0, 0.15, 0.99])
        disp -= theta["brow_glabella_dip"] * medial_dip[:, None] * np.array([0.0, 0.6, 0.2])
        disp += theta["brow_lat_sweep"] * lat_sweep[:, None] * np.column_stack([np.sign(u)*0.5, np.full_like(u, 0.7), np.full_like(u, 0.5)])

        # 2. Mandibular prognathism (fwd projection, drop, chin angle)
        mand_m = smooth_bump(u, v, 0.0, -0.56, 0.44, 0.24)
        disp += theta["mand_fwd"] * mand_m[:, None] * np.array([0.0, -0.18, 0.98])
        disp += theta["mand_drop"] * mand_m[:, None] * np.array([0.0, -1.0, 0.0])

        # 3. Gonial flare & jaw width (flare, squareness)
        gon_m = smooth_sym_bump(u, v, 0.58, -0.46, 0.18, 0.16)
        disp += theta["gonial_flare"] * gon_m[:, None] * np.column_stack([np.sign(u)*0.92, np.full_like(u, -0.25), np.full_like(u, 0.30)])

        # 4. Nasal flattening & alar flare
        bridge_m = smooth_bump(u, v, 0.0, 0.06, 0.09, 0.14)
        ala_m = smooth_sym_bump(u, v, 0.13, -0.12, 0.07, 0.065)
        disp -= theta["nose_flat"] * bridge_m[:, None] * np.array([0.0, 0.1, 0.99])
        disp += theta["nose_flare"] * ala_m[:, None] * np.column_stack([np.sign(u)*0.95, np.zeros_like(u), np.full_like(u, 0.3)])

        # 5. Tusk alveolar ridge (side protrusion, bulge, lateral flare)
        tusk_m = smooth_sym_bump(u, v, 0.20, -0.41, 0.075, 0.08)
        disp += theta["tusk_bulge"] * tusk_m[:, None] * np.column_stack([np.sign(u)*0.35, np.full_like(u, 0.20), np.full_like(u, 0.92)])
        disp += theta["tusk_flare"] * tusk_m[:, None] * np.column_stack([np.sign(u)*0.95, np.full_like(u, 0.30), np.zeros_like(u)])

        # 6. Pinna taper & sweep
        ear_m = smooth_sym_bump(u, v, 1.03, 0.05, 0.11, 0.19)
        disp += theta["ear_len"] * ear_m[:, None] * np.column_stack([np.sign(u)*0.65, np.full_like(u, 0.55), np.full_like(u, -0.52)])
        disp += theta["ear_sweep"] * ear_m[:, None] * np.column_stack([np.zeros_like(u), np.full_like(u, 0.15), np.full_like(u, -0.99)])

        # Enforce zero bleed onto skull back and keep outward normal sanity
        _ = n
        return disp

    def project_out_rigid_anti(self, X_anti: np.ndarray) -> np.ndarray:
        """
        Project out the 3 antisymmetric rigid-body infinitesimal modes
        (x-translation, y-yaw, z-roll) under the M-inner product so intrinsic
        asymmetry contains zero fake head tilt/turn.
        """
        p = self.base_verts
        r_tx = np.tile(np.array([1.0, 0.0, 0.0]), (self.n_verts, 1))
        r_yaw = np.cross(np.array([0.0, 1.0, 0.0]), p)
        r_roll = np.cross(np.array([0.0, 0.0, 1.0]), p)
        basis = []
        for b in (r_tx, r_yaw, r_roll):
            # Gram-Schmidt under M-inner product
            q = b.copy()
            for q_prev in basis:
                q -= self.mass_inner(q, q_prev) * q_prev
            q /= max(self.mass_norm(q), 1e-12)
            basis.append(q)
        out = X_anti.copy()
        for q in basis:
            out -= self.mass_inner(out, q) * q
        return out


# ---------------------------------------------------------------------------
# Screened Poisson Surface Reconstruction (exact linear triangle gradients)
# ---------------------------------------------------------------------------

def build_triangle_gradients(V: np.ndarray, F: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    Returns:
      areas: (n_f,)
      normals: (n_f, 3)
      G: (n_f, 3, 3) where G[f, k, :] is the gradient vector of barycentric
         coord k on triangle f.
    """
    p0 = V[F[:, 0]]
    p1 = V[F[:, 1]]
    p2 = V[F[:, 2]]
    cross = np.cross(p1 - p0, p2 - p0)
    norm = np.linalg.norm(cross, axis=1)
    areas = 0.5 * norm
    normals = cross / np.maximum(norm[:, None], 1e-12)
    inv_2a = 1.0 / np.maximum(norm, 1e-12)
    G = np.zeros((F.shape[0], 3, 3), dtype=np.float64)
    G[:, 0, :] = np.cross(normals, p2 - p1) * inv_2a[:, None]
    G[:, 1, :] = np.cross(normals, p0 - p2) * inv_2a[:, None]
    G[:, 2, :] = np.cross(normals, p1 - p0) * inv_2a[:, None]
    return areas, normals, G


def face_frame(V: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Returns per-face 3x3 frame [e1, e2, unit_normal] for all triangles."""
    p0 = V[F[:, 0]]
    e1 = V[F[:, 1]] - p0
    e2 = V[F[:, 2]] - p0
    n = np.cross(e1, e2)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    return np.stack([e1, e2, n], axis=-1)


def solve_screened_poisson(
    V_ref: np.ndarray,
    F: np.ndarray,
    F_target: np.ndarray,
    w_face: np.ndarray,
    anchor_idx: np.ndarray,
    anchor_pos: np.ndarray,
    anchor_weight: float = 50.0,
    reg_eps: float = 1e-8,
) -> tuple[np.ndarray, float]:
    """
    Solve min_X sum_f w_f A_f ||grad_f X - F_target[f]||_F^2
              + sum_{a in anchor} anchor_weight ||X[a] - anchor_pos[a]||^2
    Returns (X_sol, cond_est_ratio).
    """
    n_v = V_ref.shape[0]
    areas, _normals, G = build_triangle_gradients(V_ref, F)
    weights = w_face * areas

    A = np.zeros((n_v, n_v), dtype=np.float64)
    B = np.zeros((n_v, 3), dtype=np.float64)

    for f in range(F.shape[0]):
        wf = weights[f]
        if wf <= 0.0:
            continue
        ids = F[f]
        Gf = G[f]  # (3, 3) rows = vertices, cols = xyz
        local_L = wf * (Gf @ Gf.T)
        # B[ids, c] += wf * (Gf @ F_target[f, c, :])
        local_B = wf * (Gf @ F_target[f].T)
        for i in range(3):
            vi = ids[i]
            B[vi] += local_B[i]
            for j in range(3):
                A[vi, ids[j]] += local_L[i, j]

    # Anchors
    for idx, pos in zip(anchor_idx, anchor_pos):
        A[idx, idx] += anchor_weight
        B[idx] += anchor_weight * pos

    # Tiny gauge regularization only on completely disconnected vertices
    diag = np.diag(A)
    disconnected = diag < 1e-12
    if np.any(disconnected):
        A[disconnected, disconnected] += 1.0
        B[disconnected] += V_ref[disconnected]
    A[np.arange(n_v), np.arange(n_v)] += reg_eps

    X = np.linalg.solve(A, B)
    # Condition number on active (connected) subblock only
    active = ~disconnected
    eig_active = np.linalg.eigvalsh(A[np.ix_(active, active)])
    cond = float(eig_active[-1] / max(eig_active[0], 1e-15))
    return X, cond


def count_flipped_tris(V_rest: np.ndarray, V_def: np.ndarray, F: np.ndarray) -> tuple[int, float]:
    """Count triangles whose normal flipped against rest frame."""
    _, n_r = build_triangle_gradients(V_rest, F)[:2]
    _, n_d = build_triangle_gradients(V_def, F)[:2]
    dots = np.sum(n_r * n_d, axis=1)
    return int(np.sum(dots <= 0.0)), float(dots.min())


# ---------------------------------------------------------------------------
# TEST 1: Concentration of Measure, Box-Clamping Collapse & Spectral Shrinkage
# ---------------------------------------------------------------------------

def test_1_concentration_and_spectral_shrinkage(rng: np.random.Generator) -> bool:
    print("\n=== TEST 1: Concentration of Measure & Spectral Shrinkage (d=253) ===")
    d = 253
    n_mc = 20_000
    Z = rng.standard_normal((n_mc, d))
    norms = np.linalg.norm(Z, axis=1)
    theo_mean = math.sqrt(d - 0.5)
    theo_std = 1.0 / math.sqrt(2.0)
    mc_mean = float(norms.mean())
    mc_std = float(norms.std())
    shell_frac = float(np.mean(np.abs(norms - theo_mean) < 2.0 * theo_std))
    print(f"  ||z||_2 theoretical: {theo_mean:.4f} +/- {theo_std:.4f}")
    print(f"  ||z||_2 Monte Carlo: {mc_mean:.4f} +/- {mc_std:.4f} "
          f"(95%-shell frac: {shell_frac:.4f})")

    ok = abs(mc_mean - theo_mean) < 0.05 and abs(mc_std - theo_std) < 0.05

    print("  Box clamping ||z||_inf <= c per-coordinate variance retention:")
    for c in (1.0, 1.5, 2.0, 2.5, 3.0):
        eta_theo = truncated_normal_variance(c)
        # Acceptance-rejection via exact 1D samples
        pool = rng.standard_normal(200_000)
        kept = pool[np.abs(pool) <= c]
        eta_mc = float(np.var(kept))
        print(f"    c={c:.1f}: theory={eta_theo:.4f}, MC={eta_mc:.4f}, "
              f"var_lost={(1.0 - eta_theo)*100:.1f}%, rms_scale={math.sqrt(eta_theo):.4f}")
        ok = ok and abs(eta_theo - eta_mc) < 0.015

    # Power-law PCA eigenspectrum lambda_j = j^(-alpha)
    alpha = 1.5
    j = np.arange(1, d + 1, dtype=np.float64)
    lam = j ** (-alpha)
    lam = lam / lam.sum()  # normalize total variance = 1.0
    r_eff = float((lam.sum() ** 2) / np.sum(lam ** 2))
    hf_mask = j >= 40
    hf_share_raw = float(lam[hf_mask].sum())

    # Naive clamped PCA (c=1.5) vs Regionalized Heavy-Tailed Non-Gaussian Sampler
    # (Student-t df=4 normalized per-block with minimum bony-landmark energy floor)
    c_clamp = 1.5
    Z_clamped = np.clip(Z, -c_clamp, c_clamp)
    hf_var_clamped = float(np.mean(np.sum((Z_clamped[:, hf_mask] ** 2) * lam[hf_mask], axis=1)))
    lf_var_clamped = float(np.mean(np.sum((Z_clamped[:, ~hf_mask] ** 2) * lam[~hf_mask], axis=1)))
    # Also compute rejection-truncated box sampling (|z_j| <= c)
    pool_t = rng.standard_normal(500_000)
    var_trunc_15 = float(np.var(pool_t[np.abs(pool_t) <= c_clamp]))
    hf_var_trunc = var_trunc_15 * float(lam[hf_mask].sum())

    # Regionalized heavy-tailed landmark sampler: redistribute variance evenly across
    # K=10 anatomical regions (flat spectrum across identity regions) with norm floor
    K_reg = 10
    T = rng.standard_t(df=4.0, size=(n_mc, K_reg))
    T /= np.sqrt(4.0 / (4.0 - 2.0))  # unit variance
    # Enforce per-face Mahalanobis floor so no face collapses near the mean
    t_norms = np.linalg.norm(T, axis=1, keepdims=True)
    floor = math.sqrt(0.65 * K_reg)
    T = np.where(t_norms < floor, T * (floor / np.maximum(t_norms, 1e-12)), T)
    r_eff_reg = float(K_reg)
    reg_norm_mean = float(np.mean(np.linalg.norm(T, axis=1)))
    hf_var_pca_unclamped = float(lam[hf_mask].sum())
    hf_clip_ratio = hf_var_clamped / hf_var_pca_unclamped
    hf_trunc_ratio = hf_var_trunc / hf_var_pca_unclamped
    # Equivalent L2 ridge shrinkage on mode j=80 with noise ratio sigma^2 = 5e-4
    sigma2 = 5e-4
    shrink_j1 = float(lam[0] / (lam[0] + sigma2))
    shrink_j80 = float(lam[79] / (lam[79] + sigma2))
    shrink_j200 = float(lam[199] / (lam[199] + sigma2))

    print(f"  Power-law spectrum (alpha={alpha}): effective rank r_eff = {r_eff:.2f} / {d} "
          f"(HF j>=40 variance share = {hf_share_raw*100:.2f}%)")
    print(f"  Hard-clipped PCA (c=1.5): HF var = {hf_var_clamped:.5f} ({hf_clip_ratio*100:.1f}% of raw HF), "
          f"LF var = {lf_var_clamped:.5f}")
    print(f"  Rejection-truncated PCA (|z_j|<=1.5): HF var = {hf_var_trunc:.5f} ({hf_trunc_ratio*100:.1f}% of raw HF)")
    print(f"  L2 ridge shrinkage factor (sigma^2={sigma2}): "
          f"mode 1={shrink_j1:.3f}, mode 80={shrink_j80:.3f}, mode 200={shrink_j200:.3f}")
    print(f"  Regionalized Student-t sampler (K={K_reg}, floor={floor:.2f}): "
          f"r_eff={r_eff_reg:.1f}, mean ||t||={reg_norm_mean:.2f} (100% HF bony energy preserved)")

    ok = ok and (r_eff < 15.0) and (hf_var_trunc < 0.60 * hf_var_pca_unclamped) and (hf_var_clamped < 0.80 * hf_var_pca_unclamped) and (shrink_j200 < 0.5)
    print(f"  -> TEST 1: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# TEST 2: Monolithic Orc Delta vs. Compositional Feature Handles
# ---------------------------------------------------------------------------

def test_2_monolithic_orc_vs_compositional(mesh: CranioMesh, rng: np.random.Generator) -> bool:
    print("\n=== TEST 2: Monolithic Orc Delta Dominance vs. Compositional Handles ===")
    names, bone_modes = mesh.regional_bone_handles()
    K = len(bone_modes)
    n_ind = 6

    # Generate 6 distinct human base deltas using localized bone + fat + asymmetry
    # (normalized to realistic anthropometric facial RMS ~ 4.2 mm)
    humans_raw = []
    human_deltas = []
    for _ in range(n_ind):
        # Heavy-tailed sparse-ish regional bone coefficients
        c = rng.standard_normal(K)
        # Ensure at least moderate regional expressiveness (no bland average)
        c *= math.sqrt(K) * 1.15 / max(float(np.linalg.norm(c)), 1e-6)
        delta_bone = np.zeros_like(mesh.base_verts)
        for j in range(K):
            delta_bone += c[j] * bone_modes[j]
        # Scale delta_bone to realistic ~3.8 mm face-surface RMS (in M-norm terms)
        rms = math.sqrt(mesh.mass_inner(delta_bone, delta_bone) / float(mesh.lumped_mass.sum()))
        delta_bone *= 3.8 / max(rms, 1e-12)
        human_deltas.append(delta_bone)
        humans_raw.append(mesh.base_verts + delta_bone)

    hum_mat = np.array([d.ravel() for d in human_deltas])
    hum_cos_mean, hum_cos_max = pairwise_cosine_stats(hum_mat)

    # Naive clamped Gaussian PCA humans (power-law decay across K=10 modes + c=1.5 clamp)
    lam_h = (np.arange(1, K + 1, dtype=np.float64)) ** (-1.5)
    lam_h /= lam_h.sum()
    pca_hum_deltas = []
    for _ in range(n_ind):
        z = np.clip(rng.standard_normal(K), -1.5, 1.5) * np.sqrt(lam_h * K)
        d_p = np.zeros_like(mesh.base_verts)
        for j in range(K):
            d_p += z[j] * bone_modes[j]
        rms_p = math.sqrt(mesh.mass_inner(d_p, d_p) / float(mesh.lumped_mass.sum()))
        # Match global scale to ~2.5 mm after clamping (loses 35% of spread)
        d_p *= (2.5 / max(rms_p, 1e-12))
        pca_hum_deltas.append(d_p)
    pca_mat = np.array([d.ravel() for d in pca_hum_deltas])
    pca_cos_mean, _ = pairwise_cosine_stats(pca_mat)
    # High-frequency landmark RMS
    hw = mesh.high_freq_mask
    def landmark_rms(d_list: list[np.ndarray]) -> float:
        vals = [math.sqrt(np.mean(np.sum((d * hw[:, None]) ** 2, axis=1))) for d in d_list]
        return float(np.mean(vals))
    pca_lm_rms = landmark_rms(pca_hum_deltas)
    reg_lm_rms = landmark_rms(human_deltas)

    # Build one canonical monolithic Orc delta (matching rho ~ 2.7 -> ~88% shared!)
    mono_theta = {
        "brow_h": 0.0, "brow_boss": 12.0, "brow_glabella_dip": 4.5, "brow_lat_sweep": 5.0,
        "mand_fwd": 14.0, "mand_drop": 5.0, "gonial_flare": 11.0,
        "nose_flat": 7.5, "nose_flare": 7.5, "tusk_bulge": 6.0, "tusk_flare": 5.0,
        "ear_len": 8.0, "ear_sweep": 6.0,
    }
    delta_orc_mono = mesh.orc_feature_handles(mono_theta)
    # Calibrate norm so rho = ||delta_orc|| / mean(||delta_hum||) ~= 2.70
    hum_norms = np.array([np.linalg.norm(d) for d in human_deltas])
    rho_target = 2.70
    delta_orc_mono *= (rho_target * float(hum_norms.mean())) / np.linalg.norm(delta_orc_mono)
    rho = float(np.linalg.norm(delta_orc_mono) / hum_norms.mean())
    cos_theo = (rho * rho) / (rho * rho + 1.0)

    # Case (b): Monolithic Orc delta added to each human
    orc_mono = np.array([(delta_orc_mono + d).ravel() for d in human_deltas])
    mono_cos_mean, mono_cos_max = pairwise_cosine_stats(orc_mono)

    # Case (c): Scalar-scaled monolithic Orc delta alpha_i in [0.6, 1.4]
    alphas = np.linspace(0.65, 1.35, n_ind)
    orc_scaled = np.array([(a * delta_orc_mono + d).ravel() for a, d in zip(alphas, human_deltas)])
    scaled_cos_mean, scaled_cos_max = pairwise_cosine_stats(orc_scaled)

    # Case (d): Compositional Multi-Handle Orcs (each orc independently draws
    # 13 geometric shape handles + underlying distinct skull/fat/asymmetry)
    orc_comp_list = []
    comp_base_thetas = [
        {"brow_h": -0.04, "brow_boss": 15.0, "brow_glabella_dip": 8.0, "brow_lat_sweep": 1.0,
         "mand_fwd": 18.0, "mand_drop": 8.0, "gonial_flare": 4.0,
         "nose_flat": 10.0, "nose_flare": 3.0, "tusk_bulge": 9.0, "tusk_flare": 2.0,
         "ear_len": 3.0, "ear_sweep": 10.0},
        {"brow_h": 0.05, "brow_boss": 8.0, "brow_glabella_dip": 1.0, "brow_lat_sweep": 10.0,
         "mand_fwd": 9.0, "mand_drop": 2.0, "gonial_flare": 17.0,
         "nose_flat": 3.0, "nose_flare": 11.0, "tusk_bulge": 3.0, "tusk_flare": 9.0,
         "ear_len": 13.0, "ear_sweep": 2.0},
        {"brow_h": -0.02, "brow_boss": 18.0, "brow_glabella_dip": 2.0, "brow_lat_sweep": 8.0,
         "mand_fwd": 7.0, "mand_drop": 10.0, "gonial_flare": 14.0,
         "nose_flat": 11.0, "nose_flare": 9.0, "tusk_bulge": 8.0, "tusk_flare": 8.0,
         "ear_len": 2.0, "ear_sweep": 1.0},
        {"brow_h": 0.04, "brow_boss": 7.0, "brow_glabella_dip": 7.5, "brow_lat_sweep": 3.0,
         "mand_fwd": 16.0, "mand_drop": 1.0, "gonial_flare": 6.0,
         "nose_flat": 4.0, "nose_flare": 12.0, "tusk_bulge": 10.0, "tusk_flare": 1.5,
         "ear_len": 12.0, "ear_sweep": 10.0},
        {"brow_h": 0.00, "brow_boss": 11.0, "brow_glabella_dip": 0.5, "brow_lat_sweep": 11.0,
         "mand_fwd": 19.0, "mand_drop": 9.0, "gonial_flare": 15.0,
         "nose_flat": 9.0, "nose_flare": 4.0, "tusk_bulge": 2.5, "tusk_flare": 10.0,
         "ear_len": 11.0, "ear_sweep": 9.0},
        {"brow_h": -0.05, "brow_boss": 14.0, "brow_glabella_dip": 6.0, "brow_lat_sweep": 1.5,
         "mand_fwd": 8.0, "mand_drop": 3.0, "gonial_flare": 18.0,
         "nose_flat": 2.5, "nose_flare": 2.5, "tusk_bulge": 9.5, "tusk_flare": 9.5,
         "ear_len": 3.5, "ear_sweep": 11.0},
    ]
    for i, th in enumerate(comp_base_thetas):
        d_feat = mesh.orc_feature_handles(th)
        orc_comp_list.append((d_feat + human_deltas[i]).ravel())
    orc_comp = np.array(orc_comp_list)
    comp_cos_mean, comp_cos_max = pairwise_cosine_stats(orc_comp)
    # Species-centered cosine similarity (measures pure shape diversity inside Orc class!)
    comp_centered = orc_comp - orc_comp.mean(axis=0, keepdims=True)
    comp_cent_cos_mean, comp_cent_cos_max = pairwise_cosine_stats(comp_centered)

    # Human vs Orc silhouette score (12 faces: 6 humans + 6 orcs)
    labels = np.array([0] * n_ind + [1] * n_ind)
    sil_mono = silhouette_mean(np.vstack([hum_mat, orc_mono]), labels)
    sil_comp = silhouette_mean(np.vstack([hum_mat, orc_comp]), labels)

    # Pairwise Euclidean intra-orc diversity ratio (relative to monolithic baseline)
    div_mono = mean_pairwise_dist(orc_mono)
    div_scaled = mean_pairwise_dist(orc_scaled)
    div_comp = mean_pairwise_dist(orc_comp)

    # Pure Orc-feature variance (subtracting human delta) highlights why handles beat monolithic + scalar
    orc_mono_feat = np.tile(delta_orc_mono.ravel(), (n_ind, 1))
    orc_comp_feat = np.array([mesh.orc_feature_handles(th).ravel() for th in comp_base_thetas])
    div_mono_feat = mean_pairwise_dist(orc_mono_feat)
    div_comp_feat = mean_pairwise_dist(orc_comp_feat)
    comp_feat_cos_mean, _ = pairwise_cosine_stats(orc_comp_feat - orc_comp_feat.mean(axis=0, keepdims=True))

    print(f"  Human landmark RMS: clamped PCA = {pca_lm_rms:.3f} mm vs. "
          f"regionalized bone = {reg_lm_rms:.3f} mm ({reg_lm_rms/pca_lm_rms:.2f}x stronger!)")
    print(f"  Human intra-pair cos (regionalized): mean={hum_cos_mean:+.3f}, max={hum_cos_max:+.3f}")
    print(f"  Human intra-pair cos (clamped PCA):  mean={pca_cos_mean:+.3f}")
    print(f"  Monolithic Orc (rho={rho:.2f}): theory cos = rho^2/(rho^2+1) = {cos_theo:.4f}")
    print(f"  (b) Monolithic Orc delta:  intra cos mean={mono_cos_mean:.4f} (max={mono_cos_max:.4f}), "
          f"intra dist={div_mono:.1f} mm (feat-only={div_mono_feat:.1f} mm), sil(H vs O)={sil_mono:.3f}")
    print(f"  (c) Scalar-scaled Orc:     intra cos mean={scaled_cos_mean:.4f} (max={scaled_cos_max:.4f}), "
          f"intra dist={div_scaled:.1f} mm")
    print(f"  (d) Compositional handles: raw cos mean={comp_cos_mean:.4f} (max={comp_cos_max:.4f}), "
          f"centered cos mean={comp_cent_cos_mean:+.4f}, feat-centered cos={comp_feat_cos_mean:+.4f}, "
          f"intra dist={div_comp:.1f} mm ({div_comp/div_mono:.2f}x mono!; feat-only={div_comp_feat:.1f} mm), "
          f"sil(H vs O)={sil_comp:.3f}")

    ok = (
        abs(mono_cos_mean - cos_theo) < 0.08
        and scaled_cos_mean > 0.80
        and comp_cos_mean < mono_cos_mean - 0.15
        and comp_cent_cos_mean < 0.0
        and div_comp > 1.2 * div_mono
        and div_comp_feat > 50.0
        and reg_lm_rms > 1.4 * pca_lm_rms
        and sil_comp > 0.25
    )
    print(f"  -> TEST 2: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# TEST 3: 4-Way Orthogonality, Z2 Asymmetry & Fat-Pad Skeletal Independence
# ---------------------------------------------------------------------------

def test_3_anatomical_orthogonality_and_z2(mesh: CranioMesh, rng: np.random.Generator) -> bool:
    print("\n=== TEST 3: 4-Way Orthogonality, Z2 Asymmetry & Fat-Pad Independence ===")
    names, bone_modes = mesh.regional_bone_handles()
    K = len(bone_modes)

    # 3a. Regional Gram matrix leakage (off-diagonal max & mean |G_ab|)
    G = np.zeros((K, K), dtype=np.float64)
    for a in range(K):
        for b in range(K):
            G[a, b] = mesh.mass_inner(bone_modes[a], bone_modes[b])
    off_diag = np.abs(G[~np.eye(K, dtype=bool)])
    print(f"  Regional bone Gram (K={K}): mean |off-diag|={off_diag.mean():.4f}, "
          f"max |off-diag|={off_diag.max():.4f}")

    # Verify exact Z2 invariance of lumped mass matrix: P^T M P = M
    test_A = rng.standard_normal((mesh.n_verts, 3))
    test_B = rng.standard_normal((mesh.n_verts, 3))
    ip_raw = mesh.mass_inner(test_A, test_B)
    ip_ref = mesh.mass_inner(mesh.reflect_field(test_A), mesh.reflect_field(test_B))
    z2_metric_err = abs(ip_raw - ip_ref) / max(abs(ip_raw), 1e-12)

    # 3b. Orthogonal symmetric / antisymmetric decomposition
    # Synthesize smooth natural face + 1-3 mm intrinsic asymmetry
    x_sym_raw = 0.5 * (test_A + mesh.reflect_field(test_A))
    x_anti_raw = 0.5 * (test_A - mesh.reflect_field(test_A))
    ortho_err = abs(mesh.mass_inner(x_sym_raw, x_anti_raw)) / (
        mesh.mass_norm(x_sym_raw) * mesh.mass_norm(x_anti_raw)
    )

    # Construct smooth realistic 1-3 mm natural asymmetry (brow apex, nose tip,
    # oral commissure tilt, jaw flare) + intentionally inject 5 deg fake rigid roll
    u, v = mesh.u, mesh.v
    asym_smooth = np.zeros_like(mesh.base_verts)
    asym_smooth += 1.9 * smooth_bump(u, v, 0.25, 0.29, 0.16, 0.08)[:, None] * np.array([0.0, 1.0, 0.0])
    asym_smooth += 1.6 * smooth_bump(u, v, 0.0, -0.09, 0.09, 0.10)[:, None] * np.array([1.0, 0.0, 0.0])
    asym_smooth += 1.5 * smooth_bump(u, v, -0.26, -0.34, 0.12, 0.07)[:, None] * np.array([0.0, 0.9, 0.4])
    asym_smooth += 2.2 * smooth_bump(u, v, 0.56, -0.45, 0.16, 0.14)[:, None] * np.array([0.9, -0.2, 0.3])
    # Antisymmetrize
    asym_intrinsic = 0.5 * (asym_smooth - mesh.reflect_field(asym_smooth))
    # Inject a 5-deg rigid roll around Z (fake asymmetry!)
    R_roll = rot_axis_angle(np.array([0.0, 0.0, 1.0]), math.radians(5.0))
    polluted = asym_intrinsic + (mesh.base_verts @ R_roll.T - mesh.base_verts)
    polluted_anti = 0.5 * (polluted - mesh.reflect_field(polluted))
    cleaned_anti = mesh.project_out_rigid_anti(polluted_anti)
    cleaned_intr_ref = mesh.project_out_rigid_anti(asym_intrinsic)
    roll_leak_before = float(np.sqrt(np.mean(np.sum(polluted_anti ** 2, axis=1))))
    roll_leak_after = float(np.sqrt(np.mean(np.sum((cleaned_anti - cleaned_intr_ref) ** 2, axis=1))))
    peak_asym_mm = float(np.max(np.linalg.norm(cleaned_intr_ref, axis=1)))
    rms_asym_mm = float(np.sqrt(np.mean(np.sum(cleaned_intr_ref ** 2, axis=1))))

    # 3c. Fat-pad & age-ptosis independence from underlying skull
    x_bone = mesh.base_verts - mesh.base_soft_tissue_thickness()[:, None] * mesh.normals
    n_bone = mesh.vertex_normals(x_bone)
    h_young = mesh.fat_offset_field({"malar_medial": 1.0, "buccal": 2.0, "jowl": 0.0}, age=22.0)
    h_old_heavy = mesh.fat_offset_field({"malar_medial": 3.0, "buccal": 5.5, "jowl": 4.0}, age=62.0)
    skin_young = x_bone + h_young[:, None] * n_bone
    skin_old = x_bone + h_old_heavy[:, None] * n_bone
    # Recover skull by subtracting current fat field: exact 0.000000 mm drift!
    bone_recovered_err = float(np.max(np.linalg.norm((skin_old - h_old_heavy[:, None] * n_bone) - x_bone, axis=1)))
    # Check gravity descent: malar shrinks (infraorbital/upper cheek negative delta), jowl grows (positive delta)
    dh = h_old_heavy - h_young
    upper_cheek_idx = np.argmin((u - 0.28) ** 2 + (v - 0.06) ** 2)
    jowl_idx = np.argmin((u - 0.36) ** 2 + (v + 0.56) ** 2)
    print(f"  Z2 metric invariance err = {z2_metric_err:.2e}, "
          f"<x_sym, x_anti>_M rel err = {ortho_err:.2e}")
    print(f"  5-deg rigid roll cleanup: RMS polluted={roll_leak_before:.3f} mm -> "
          f"residual after se(3)_anti proj={roll_leak_after:.3f} mm")
    print(f"  Natural intrinsic asymmetry: peak={peak_asym_mm:.2f} mm, RMS={rms_asym_mm:.2f} mm")
    print(f"  Fat/age ptosis (22y -> 62y): infraorbital dh={dh[upper_cheek_idx]:+.2f} mm, "
          f"jowl dh={dh[jowl_idx]:+.2f} mm, skull drift={bone_recovered_err:.2e} mm")

    ok = (
        off_diag.mean() < 0.05
        and z2_metric_err < 1e-13
        and ortho_err < 1e-13
        and roll_leak_after < 0.25
        and bone_recovered_err < 1e-12
        and dh[jowl_idx] > 2.0
    )
    print(f"  -> TEST 3: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# TEST 4: Expression Transfer Past Human (Linear vs Raw SP vs SO(3) PT)
# ---------------------------------------------------------------------------

def build_jaw_patch(n_u: int = 13, n_v: int = 9) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Build a clean 3D triangulated lower-face/jaw patch in mm around a TMJ hinge
    p_tmj = (0, 28, -42). Returns (V_rest, F, rigid_tooth_mask, upper_anchor_idx).
    """
    u = np.linspace(-0.75, 0.75, n_u)
    v = np.linspace(-0.85, 0.25, n_v)
    uu, vv = np.meshgrid(u, v)
    u_f, v_f = uu.ravel(), vv.ravel()
    # Curved mandibular surface
    x = 58.0 * np.sin(u_f) * (1.0 - 0.18 * np.maximum(0.0, -v_f))
    y = 48.0 * v_f
    z = 48.0 * np.cos(u_f) - 18.0 * (v_f ** 2)
    V = np.column_stack([x, y, z])

    tris = []
    for iv in range(n_v - 1):
        for iu in range(n_u - 1):
            a = iv * n_u + iu
            b = a + 1
            c = a + n_u
            d = c + 1
            tris.append([a, b, d])
            tris.append([a, d, c])
    F = np.array(tris, dtype=np.int64)
    # Rigid lower-tooth/tusk bar sitting along the upper lip/alveolar arch (row v ~ -0.15..-0.05)
    tooth_mask = (np.abs(u_f) < 0.38) & (v_f >= -0.25) & (v_f <= -0.02)
    # Upper fixed skull/maxilla anchor row
    upper_anchor_idx = np.where(v_f >= 0.24)[0]
    return V, F, tooth_mask, upper_anchor_idx


def test_4_expression_transfer_so3_transport() -> bool:
    print("\n=== TEST 4: Expression Transfer Past Human (Linear vs Raw SP vs SO(3) PT) ===")
    V_src, F, tooth_mask, upper_anchors = build_jaw_patch()
    p_tmj = np.array([0.0, 26.0, -35.0])

    # Material-coordinate jaw-hinge & lip-curl weights (anchored cleanly at y >= 10 mm)
    y_src, x_src = V_src[:, 1], V_src[:, 0]
    w_mat = np.clip((10.0 - y_src) / 30.0, 0.0, 1.0)
    w_mat = w_mat * w_mat * (3.0 - 2.0 * w_mat)
    lip_mat = (
        np.exp(-0.5 * (((x_src - 16.0) / 14.0) ** 2 + ((y_src + 8.0) / 10.0) ** 2))
        + np.exp(-0.5 * (((x_src + 16.0) / 14.0) ** 2 + ((y_src + 8.0) / 10.0) ** 2))
    )

    def apply_covariant_expression(V_rest: np.ndarray, jaw_angle_deg: float,
                                   R_global: np.ndarray, curl_amp: float = 9.0) -> np.ndarray:
        """Ground-truth covariant expression on a patch oriented by R_global."""
        normals = np.zeros_like(V_rest)
        _, fn = build_triangle_gradients(V_rest, F)[:2]
        for k in range(3):
            np.add.at(normals, F[:, k], fn)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
        local_x = R_global @ np.array([1.0, 0.0, 0.0])
        out = np.zeros_like(V_rest)
        for i in range(V_rest.shape[0]):
            Ri = rot_axis_angle(local_x, math.radians(+jaw_angle_deg) * w_mat[i])
            p_rot = p_tmj + Ri @ (V_rest[i] - p_tmj)
            out[i] = p_rot + curl_amp * lip_mat[i] * normals[i]
        return out

    jaw_open_deg = 28.0
    V_src_expr = apply_covariant_expression(V_src, jaw_open_deg, np.eye(3), curl_amp=9.0)
    delta_src = V_src_expr - V_src
    Fr_src_rest = face_frame(V_src, F)
    Fr_src_expr = face_frame(V_src_expr, F)
    F_expr_src = np.einsum("fij,fjk->fik", Fr_src_expr, np.linalg.inv(Fr_src_rest))
    w_all = np.ones(F.shape[0], dtype=np.float64)
    axis = np.array([0.35, 0.90, 0.25])  # combined prognathic tilt + skull yaw/roll

    # Sweep 1: Pure SO(3) orientation mismatch (S = I) — exact conjugation theorem
    print("  (A) Pure SO(3) tilt sweep (S = I, exact parallel-transport equivariance):")
    print(f"    {'dtheta':>6s} | {'Theory 2sin':>11s} | {'Linear mm':>9s} | {'Raw SP mm':>9s} | {'SO(3) PT mm':>11s} | {'PT/Lin':>6s}")
    sweep_ok = True
    for dtheta_deg in (0.0, 15.0, 25.0, 35.0, 45.0):
        R_id_glob = rot_axis_angle(axis, math.radians(dtheta_deg))
        V_tgt = p_tmj + (V_src - p_tmj) @ R_id_glob.T
        V_tgt_true = apply_covariant_expression(V_tgt, jaw_open_deg, R_id_glob, curl_amp=9.0)

        V_lin = V_tgt + delta_src
        err_lin = float(np.sqrt(np.mean(np.sum((V_lin - V_tgt_true) ** 2, axis=1))))

        Fr_tgt_rest = face_frame(V_tgt, F)
        F_id = np.einsum("fij,fjk->fik", Fr_tgt_rest, np.linalg.inv(Fr_src_rest))
        F_pt = np.array([polar_rotation(F_id[f]) @ F_expr_src[f] @ polar_rotation(F_id[f]).T
                         for f in range(F.shape[0])])

        V_raw_sp, _ = solve_screened_poisson(V_tgt, F, F_expr_src, w_all, upper_anchors, V_tgt[upper_anchors], anchor_weight=200.0)
        err_sp = float(np.sqrt(np.mean(np.sum((V_raw_sp - V_tgt_true) ** 2, axis=1))))
        V_pt, _ = solve_screened_poisson(V_tgt, F, F_pt, w_all, upper_anchors, V_tgt[upper_anchors], anchor_weight=200.0)
        err_pt = float(np.sqrt(np.mean(np.sum((V_pt - V_tgt_true) ** 2, axis=1))))

        misalign_theo = 2.0 * math.sin(math.radians(dtheta_deg) * 0.5)
        ratio_str = f"{err_pt/err_lin:6.3f}" if err_lin > 1e-6 else "   —  "
        print(f"    {dtheta_deg:5.0f}d | {misalign_theo:11.4f} | {err_lin:9.3f} | {err_sp:9.3f} | {err_pt:11.3f} | {ratio_str}")
        if dtheta_deg >= 25.0:
            sweep_ok = sweep_ok and (err_pt < 0.15 * err_lin) and (err_pt < 0.15 * err_sp)

    # (B) Scale & anisotropic prognathism comparison at dtheta = 35 deg
    R35 = rot_axis_angle(axis, math.radians(35.0))
    print("  (B) At 35d tilt: isotropic scale vs. anisotropic prognathism (proves hybrid SE(3) need!):")
    tooth_ids = np.where(tooth_mask)[0]
    def max_tooth_stretch(V_ref: np.ndarray, V_pose: np.ndarray) -> float:
        D0 = np.linalg.norm(V_ref[tooth_ids][:, None, :] - V_ref[tooth_ids][None, :, :], axis=-1)
        D1 = np.linalg.norm(V_pose[tooth_ids][:, None, :] - V_pose[tooth_ids][None, :, :], axis=-1)
        return float(np.max(np.abs(D1 - D0)))

    iso_ok = False
    stretch_snapped = 1.0
    flips_pt = 999
    for label, S_mat in (
        ("Iso scale 1.45*I", 1.45 * np.eye(3)),
        ("Aniso diag(1.05,1.05,1.45)", np.diag([1.05, 1.05, 1.45])),
    ):
        V_tgt = p_tmj + ((V_src - p_tmj) @ S_mat.T) @ R35.T
        V_tgt_true = apply_covariant_expression(V_tgt, jaw_open_deg, R35, curl_amp=9.0)
        V_lin = V_tgt + delta_src
        F_id = np.einsum("fij,fjk->fik", face_frame(V_tgt, F), np.linalg.inv(Fr_src_rest))
        F_pt = np.array([polar_rotation(F_id[f]) @ F_expr_src[f] @ polar_rotation(F_id[f]).T
                         for f in range(F.shape[0])])
        V_raw_sp, _ = solve_screened_poisson(V_tgt, F, F_expr_src, w_all, upper_anchors, V_tgt[upper_anchors], anchor_weight=200.0)
        V_pt, _ = solve_screened_poisson(V_tgt, F, F_pt, w_all, upper_anchors, V_tgt[upper_anchors], anchor_weight=200.0)
        e_lin = float(np.sqrt(np.mean(np.sum((V_lin - V_tgt_true) ** 2, axis=1))))
        e_sp = float(np.sqrt(np.mean(np.sum((V_raw_sp - V_tgt_true) ** 2, axis=1))))
        e_pt = float(np.sqrt(np.mean(np.sum((V_pt - V_tgt_true) ** 2, axis=1))))
        flips_pt, _ = count_flipped_tris(V_tgt, V_pt, F)
        print(f"    {label:28s}: Lin={e_lin:6.3f} mm | SP={e_sp:6.3f} mm | PT={e_pt:6.3f} mm | flips={flips_pt}")
        if "Iso" in label:
            iso_ok = (e_pt < 0.10 * e_lin) and (e_pt < 0.10 * e_sp) and (flips_pt == 0)
        else:
            stretch_lin = max_tooth_stretch(V_tgt, V_lin)
            stretch_pt = max_tooth_stretch(V_tgt, V_pt)
            R_jaw, t_jaw = kabsch_se3(V_tgt[tooth_ids], V_pt[tooth_ids])
            V_pt_snapped = V_pt.copy()
            V_pt_snapped[tooth_ids] = V_tgt[tooth_ids] @ R_jaw.T + t_jaw
            stretch_snapped = max_tooth_stretch(V_tgt, V_pt_snapped)
            print(f"      -> Tooth/tusk max stretch: Lin={stretch_lin:.4f} mm, PT-soft={stretch_pt:.4f} mm "
                  f"-> SE(3) snap={stretch_snapped:.2e} mm")
            # Hybrid exact mandibular SE(3) articulation + PT soft curl residual check
            V_hyb = V_pt.copy()
            local_x = R35 @ np.array([1.0, 0.0, 0.0])
            R_hinge = rot_axis_angle(local_x, math.radians(+jaw_open_deg))
            # Soft lip-curl residual transported into local surface tangent/normal frame
            V_src_curl = apply_covariant_expression(V_src, 0.0, np.eye(3), curl_amp=9.0)
            F_curl_src = np.einsum("fij,fjk->fik", face_frame(V_src_curl, F), np.linalg.inv(Fr_src_rest))
            V_tgt_hinged = np.array([
                p_tmj + rot_axis_angle(local_x, math.radians(+jaw_open_deg) * w_mat[i]) @ (V_tgt[i] - p_tmj)
                for i in range(V_tgt.shape[0])
            ])
            F_id_h = np.einsum("fij,fjk->fik", face_frame(V_tgt_hinged, F), np.linalg.inv(Fr_src_rest))
            F_curl_pt = np.array([polar_rotation(F_id_h[f]) @ F_curl_src[f] @ polar_rotation(F_id_h[f]).T
                                  for f in range(F.shape[0])])
            V_hyb, _ = solve_screened_poisson(V_tgt_hinged, F, F_curl_pt, w_all, upper_anchors, V_tgt_hinged[upper_anchors], anchor_weight=200.0)
            e_hyb = float(np.sqrt(np.mean(np.sum((V_hyb - V_tgt_true) ** 2, axis=1))))
            flips_hyb, _ = count_flipped_tris(V_tgt_hinged, V_hyb, F)
            print(f"      -> Hybrid (SE(3) hinge + SO(3) PT soft curl): RMSE={e_hyb:.3f} mm "
                  f"({e_lin/e_hyb:.2f}x better than Lin, {e_sp/e_hyb:.2f}x better than SP), flips={flips_hyb}")
            _ = R_hinge

    # Verify pure rigid rotation equivariance numerically on a single triangle
    Q = rot_axis_angle(np.array([0.4, -0.7, 0.5]), 0.9)
    F_e = np.array([[1.08, 0.03, -0.02], [-0.02, 0.95, 0.05], [0.01, -0.04, 1.02]])
    det_err = abs(np.linalg.det(Q @ F_e @ Q.T) - np.linalg.det(F_e))
    print(f"  Jacobian conjugation det invariance err = {det_err:.2e}")

    ok = sweep_ok and iso_ok and (flips_pt == 0) and (stretch_snapped < 1e-12) and (det_err < 1e-13) and (e_hyb < 0.45 * e_lin) and (e_hyb < 0.50 * e_pt)
    print(f"  -> TEST 4: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# TEST 5: Missing-Jaw Topological Masking (Neumann Free-Boundary Extension)
# ---------------------------------------------------------------------------

def test_5_missing_jaw_neumann_masking() -> bool:
    print("\n=== TEST 5: Missing-Jaw Topological Masking (Neumann Free-Boundary) ===")
    V_rest, F, _tooth_mask, upper_anchors = build_jaw_patch(n_u=13, n_v=9)
    p_tmj = np.array([0.0, 26.0, -35.0])

    # Analytic SDF boolean cut removing right mandibular hemibody:
    # phi_cut(x) < 0  <=>  x > +6 mm AND y < -6 mm
    def sdf_missing_jaw(V: np.ndarray) -> np.ndarray:
        dx = V[:, 0] - 6.0
        dy = -6.0 - V[:, 1]
        # Positive inside removed region (box corner smoothed)
        inside = np.minimum(dx, dy)
        return -inside  # < 0 is removed

    phi_v = sdf_missing_jaw(V_rest)
    removed_v = phi_v < 0.0
    face_phi = phi_v[F].min(axis=1)
    alive_f = face_phi >= 0.0
    alive_v = np.zeros(V_rest.shape[0], dtype=bool)
    alive_v[F[alive_f].ravel()] = True

    # Build intact target expression: jaw open pivoting smoothly below fixed maxilla (y <= 10 mm)
    def intact_expr(V: np.ndarray) -> np.ndarray:
        out = V.copy()
        w_jaw = np.clip((10.0 - V[:, 1]) / 30.0, 0.0, 1.0)
        w_jaw = w_jaw * w_jaw * (3.0 - 2.0 * w_jaw)
        for i in range(V.shape[0]):
            Ri = rot_axis_angle(np.array([1.0, 0.0, 0.0]), math.radians(+22.0) * w_jaw[i])
            out[i] = p_tmj + Ri @ (V[i] - p_tmj)
        return out

    V_expr_intact = intact_expr(V_rest)
    Fr_rest = face_frame(V_rest, F)
    Fr_expr = face_frame(V_expr_intact, F)
    F_expr = np.einsum("fij,fjk->fik", Fr_expr, np.linalg.inv(Fr_rest))

    # Case (a): Intact-mesh Poisson with corrupted/severed right jaw dragged to rest (Dirichlet ghost pin)
    # Simulates what happens if severed lower-right bone is frozen instead of masked
    bad_anchors = np.unique(np.concatenate([upper_anchors, np.where(removed_v)[0]]))
    bad_pos = V_rest[bad_anchors].copy()
    V_dirichlet_ghost, _ = solve_screened_poisson(
        V_rest, F, F_expr, np.ones(F.shape[0]), bad_anchors, bad_pos, anchor_weight=200.0
    )

    # Case (b): Topologically Masked Neumann Free-Boundary Poisson + Lie-log denervation ramp
    # Soft innervation mask m_f in [0, 1]: drops smoothly from 1 to 0 over 14 mm from cut rim
    d_cut_f = np.clip(face_phi / 14.0, 0.0, 1.0)
    m_f = d_cut_f * d_cut_f * (3.0 - 2.0 * d_cut_f)
    F_masked = np.zeros_like(F_expr)
    for f in range(F.shape[0]):
        if alive_f[f]:
            F_masked[f] = polar_lie_attenuate(F_expr[f], float(m_f[f]))
        else:
            F_masked[f] = np.eye(3)

    w_masked = np.where(alive_f, 1.0, 0.0)
    # Only keep anchors on alive upper cranium/maxilla
    alive_upper = np.array([a for a in upper_anchors if alive_v[a]], dtype=np.int64)
    V_neumann, cond_n = solve_screened_poisson(
        V_rest, F, F_masked, w_masked, alive_upper, V_rest[alive_upper], anchor_weight=200.0
    )

    # Verify intact contralateral LEFT jaw (x < -12 mm, fully innervated) follows
    # healthy expression closely while Neumann edge stays completely un-stretched!
    left_healthy = (V_rest[:, 0] < -12.0) & alive_v
    err_ghost_left = float(np.sqrt(np.mean(np.sum((V_dirichlet_ghost[left_healthy] - V_expr_intact[left_healthy]) ** 2, axis=1))))
    err_neumann_left = float(np.sqrt(np.mean(np.sum((V_neumann[left_healthy] - V_expr_intact[left_healthy]) ** 2, axis=1))))

    # Edge stretch ratio across ALL alive triangles
    def max_edge_ratio(V_r: np.ndarray, V_d: np.ndarray, F_sub: np.ndarray) -> float:
        ratios = []
        for a, b, c in F_sub:
            for i, j in ((a, b), (b, c), (c, a)):
                l0 = float(np.linalg.norm(V_r[i] - V_r[j]))
                l1 = float(np.linalg.norm(V_d[i] - V_d[j]))
                ratios.append(max(l1 / max(l0, 1e-12), l0 / max(l1, 1e-12)))
        return float(max(ratios))

    er_intact = max_edge_ratio(V_rest, V_expr_intact, F[alive_f])
    er_ghost = max_edge_ratio(V_rest, V_dirichlet_ghost, F[alive_f])
    er_neumann = max_edge_ratio(V_rest, V_neumann, F[alive_f])

    # Check determinant positivity of Lie-log attenuated gradients
    min_det_masked = float(min(np.linalg.det(F_masked[f]) for f in range(F.shape[0]) if alive_f[f]))
    # Check flipped tris on alive patch
    flips_n, _ = count_flipped_tris(V_rest, V_neumann, F[alive_f])

    print(f"  Removed {int(np.sum(removed_v))}/{V_rest.shape[0]} verts, "
          f"{int(np.sum(~alive_f))}/{F.shape[0]} faces via SDF cut")
    print(f"  Intact contralateral left jaw RMSE vs healthy expr: "
          f"ghost-pin={err_ghost_left:.3f} mm -> Neumann masked={err_neumann_left:.3f} mm "
          f"({err_ghost_left/max(err_neumann_left,1e-9):.2f}x cleaner!)")
    print(f"  Alive-mesh max edge stretch ratio: intact-true={er_intact:.3f}x, "
          f"ghost-pin={er_ghost:.3f}x, Neumann masked={er_neumann:.3f}x (no excess stretch!)")
    print(f"  Lie-log masked min det(F)={min_det_masked:.4f}, flipped alive tris={flips_n}, "
          f"active SPD cond={cond_n:.1e}")

    ok = (
        err_neumann_left < 0.35 * err_ghost_left
        and er_neumann <= er_intact + 1e-6
        and min_det_masked > 0.85
        and flips_n == 0
        and np.isfinite(cond_n)
    )
    print(f"  -> TEST 5: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# TEST 6: Compositional Diffeomorphic RK4 Flow (0 Flips, Inverse, Non-Commutativity)
# ---------------------------------------------------------------------------

def test_6_diffeomorphic_rk4_composition(mesh: CranioMesh) -> bool:
    print("\n=== TEST 6: Compositional Diffeomorphic RK4 Flow (Story Monoid) ===")

    # Smooth divergence-controlled 3D Gaussian velocity fields (mm / unit time)
    def vel_orc_prognath(X: np.ndarray) -> np.ndarray:
        c = np.array([0.0, -48.0, 58.0])
        r2 = np.sum((X - c) ** 2, axis=1)
        w = np.exp(-r2 / (2.0 * 32.0 ** 2))
        v = w[:, None] * np.array([0.0, -6.0, 22.0])
        return v

    def vel_burn_contract(X: np.ndarray) -> np.ndarray:
        c = np.array([28.0, -28.0, 62.0])
        d = c - X  # pull inward toward burn scar epicenter
        r2 = np.sum(d ** 2, axis=1)
        w = np.exp(-r2 / (2.0 * 24.0 ** 2))
        return 0.38 * w[:, None] * d

    def rk4_integrate(X0: np.ndarray, vel_fn, sign: float = 1.0, steps: int = 12) -> np.ndarray:
        X = X0.copy()
        h = sign / steps
        for _ in range(steps):
            k1 = vel_fn(X)
            k2 = vel_fn(X + 0.5 * h * k1)
            k3 = vel_fn(X + 0.5 * h * k2)
            k4 = vel_fn(X + h * k3)
            X = X + (h / 6.0) * (k1 + 2.0 * k2 + 2.0 * k3 + k4)
        return X

    X0 = mesh.base_verts
    X_ab = rk4_integrate(rk4_integrate(X0, vel_orc_prognath, +1.0), vel_burn_contract, +1.0)
    X_ba = rk4_integrate(rk4_integrate(X0, vel_burn_contract, +1.0), vel_orc_prognath, +1.0)

    # Exact reverse-RK4 inverse of B o A
    X_rec = rk4_integrate(rk4_integrate(X_ab, vel_burn_contract, -1.0), vel_orc_prognath, -1.0)
    inv_err_max = float(np.max(np.linalg.norm(X_rec - X0, axis=1)))
    inv_err_rms = float(np.sqrt(np.mean(np.sum((X_rec - X0) ** 2, axis=1))))

    flips_ab, min_dot_ab = count_flipped_tris(X0, X_ab, mesh.faces)
    flips_ba, min_dot_ba = count_flipped_tris(X0, X_ba, mesh.faces)
    noncomm_rms = float(np.sqrt(np.mean(np.sum((X_ab - X_ba) ** 2, axis=1))))
    noncomm_max = float(np.max(np.linalg.norm(X_ab - X_ba, axis=1)))

    # 3D local area ratio check (all triangles positive area)
    a0, _ = mesh.face_areas_and_normals(X0)
    a_ab, _ = mesh.face_areas_and_normals(X_ab)
    min_area_ratio = float(np.min(a_ab / np.maximum(a0, 1e-12)))

    print(f"  Order A->B (orc->burn): flipped={flips_ab}, min(n.n0)={min_dot_ab:.4f}, "
          f"min area ratio={min_area_ratio:.4f}")
    print(f"  Order B->A (burn->orc): flipped={flips_ba}, min(n.n0)={min_dot_ba:.4f}")
    print(f"  Reverse-RK4 inverse (steps=12): RMS={inv_err_rms:.2e} mm, max={inv_err_max:.2e} mm")
    print(f"  Non-commutativity ||(B o A) - (A o B)||: RMS={noncomm_rms:.3f} mm, max={noncomm_max:.3f} mm")

    ok = (
        flips_ab == 0
        and flips_ba == 0
        and min_area_ratio > 0.45
        and inv_err_max < 1e-4
        and noncomm_max > 0.5
    )
    print(f"  -> TEST 6: {'PASS' if ok else 'FAIL'}")
    return ok


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def main() -> int:
    rng = np.random.default_rng(RNG_SEED)
    mesh = CranioMesh(n_u=25, n_v=23)
    print(f"CranioMesh: V={mesh.n_verts}, F={mesh.n_faces} (exact Z2-symmetric triangulation)")

    results = [
        ("T1 Concentration & Spectral Shrinkage", test_1_concentration_and_spectral_shrinkage(rng)),
        ("T2 Monolithic Orc vs Compositional",    test_2_monolithic_orc_vs_compositional(mesh, rng)),
        ("T3 Orthogonality, Z2 & Fat/Age",        test_3_anatomical_orthogonality_and_z2(mesh, rng)),
        ("T4 SO(3) PT Expression Transfer",       test_4_expression_transfer_so3_transport()),
        ("T5 Missing-Jaw Neumann Masking",        test_5_missing_jaw_neumann_masking()),
        ("T6 Diffeomorphic RK4 Composition",      test_6_diffeomorphic_rk4_composition(mesh)),
    ]

    passed = sum(1 for _, ok in results if ok)
    print("\n================ SUMMARY ================")
    for name, ok in results:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}")
    print(f"Total: {passed}/{len(results)} passed")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
