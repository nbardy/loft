#!/usr/bin/env python3
"""Loft PhotoSkin++ Stage 1B: Coarse-to-Fine Iterative Shape-from-Clay Solver & Binary Geometry Codec.

Implements Astra #5 §3A ("Recover the neutral head before fitting color") and §"The shipping budget":
  - Generalizable to ANY human head or creature mesh: supports Loft's 17,821-cage /
    70,956-refined Catmull-Clark hierarchy as well as arbitrary quad or triangle meshes.
  - Parameterizes the high-resolution rest surface as:
        X = S(X0 + d_cage) + N * h + d_local
    where `S` is the linear subdivision operator (sparse CSR matrix, or identity),
    `d_cage` is 3-axis cage displacement, `h` is signed refined normal displacement,
    and `d_local` holds up to 2,048 sparse XYZ local corrections at rims/undercuts.
  - Minimizes:
        Huber visible landmark reprojection
      + symmetric silhouette & aperture distance transforms
      + multiscale clay luminance & spatial gradient residuals (analytic normal-tilt + MVS Jacobian)
      + local edge-length rigidity & Laplacian regularization on displacement
      + physical barriers (zero flipped triangles, nostril non-collapse, >= 0.14 mm eye clearance)
    using matrix-free damped Gauss-Newton with Jacobi-preconditioned Conjugate Gradients,
    alternating bounded per-view lamp/exposure nuisance fits with mesh updates.
  - Exports quantized cage deltas (`<= 84,368 B`) + signed 8-bit refined heights
    (`<= 70,960 B`) + up to 2,048 sparse XYZ local corrections (`<= 16,384 B`) in a
    16-byte-aligned, checksummed PhotoSkin++ binary container with full round-trip decoding.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
from scipy import sparse
from scipy.ndimage import binary_erosion, distance_transform_edt, gaussian_filter
from scipy.optimize import least_squares
from scipy.spatial import cKDTree

# Support both `from tools.photoskin_capture import ...` and script execution from `tools/`.
_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from photoskin_capture import (  # noqa: E402
    DEFAULT_LIGHT_ANCHOR_MM,
    DEFAULT_PIVOT_MM,
    PLENS_SOFTBOX_CORE_FRAC,
    PLENS_SOFTBOX_OUTER_W,
    PortraitCamera,
    SoftboxLight,
    StudioRig,
    make_studio_rig,
    plens_direction,
)


# ---------------------------------------------------------------------------
# Binary Shipping Budget Constants (Astra #5 §"The shipping budget")
# ---------------------------------------------------------------------------

PSKN_MAGIC: bytes = b"PSKN1\0\0\0"
PSKN_VERSION: int = 1
LFTD1_MAGIC: bytes = b"LFTD1\0\0\0"
LFTD1_ABI: int = 2
LFTD1_HEADER_STRUCT = struct.Struct("<8sBBHI3f4fI16s")  # 64 bytes exact

SECTION_ALIGNMENT: int = 16
BUDGET_HEADER_BYTES: int = 4_096
BUDGET_CAGE_BYTES: int = 84_368
BUDGET_HEIGHTS_BYTES: int = 70_960
BUDGET_SPARSE_XYZ_BYTES: int = 16_384
BUDGET_TOTAL_GEOM_BYTES: int = (
    BUDGET_HEADER_BYTES + BUDGET_CAGE_BYTES + BUDGET_HEIGHTS_BYTES + BUDGET_SPARSE_XYZ_BYTES
)  # 175,808 B

MAX_SPARSE_LOCAL_COUNT: int = 2_048
MAX_VERTEX_ID_17BIT: int = (1 << 17) - 1  # 131,071
SIGNED_15BIT_MIN: int = -(1 << 14)       # -16,384
SIGNED_15BIT_MAX: int = (1 << 14) - 1    # +16,383

DEFAULT_HEIGHT_STEP_MM: float = 0.02
DEFAULT_LOCAL_STEP_MM: float = 0.001

# Loft default human eye-globe constants (mm), overridable for any creature.
DEFAULT_EYE_CLEARANCE_MM: float = 0.14
LOFT_GLOBE_RADIUS_MM: float = 14.600
LOFT_CAP_Z_MM: float = 8.980
LOFT_CORNEA_RADIUS_MM: float = 7.242
LOFT_CAP_R2_MM2: float = 42.001

# Header struct:
# magic(8s), version(I), flags(I), subject_id(I),
# n_cage(I), n_ref(I), n_sparse(I), header_padded_bytes(I),
# cage_off(I), cage_unpadded(I), cage_padded(I),
# heights_off(I), heights_unpadded(I), heights_padded(I),
# sparse_off(I), sparse_unpadded(I), sparse_padded(I),
# height_step_mm(f), local_step_mm(f), cage_sx(f), cage_sy(f), cage_sz(f),
# template_sha256(32s), topology_sha256(32s), payload_sha256(32s)
PSKN_HEADER_STRUCT = struct.Struct("<8s16I5f32s32s32s")


class BudgetExceededError(ValueError):
    """Raised when any PhotoSkin++ section exceeds Astra #5's shipping byte budget."""


class QuantizationSaturationError(ValueError):
    """Raised when quantized height or 15-bit local XYZ correction saturates."""


class ContainerValidationError(ValueError):
    """Raised when a PhotoSkin++ binary container fails structural or checksum validation."""


def _align16(n: int) -> int:
    return ((int(n) + SECTION_ALIGNMENT - 1) // SECTION_ALIGNMENT) * SECTION_ALIGNMENT


# ---------------------------------------------------------------------------
# General Mesh Geometry, Normals, Subdivision & Operators
# ---------------------------------------------------------------------------

def unit_vectors(v: np.ndarray, eps: float = 1e-12) -> np.ndarray:
    arr = np.asarray(v, dtype=np.float64)
    norms = np.linalg.norm(arr, axis=-1, keepdims=True)
    return arr / np.maximum(norms, eps)


def face_cross_products(vertices: np.ndarray, triangles: np.ndarray) -> np.ndarray:
    a = vertices[triangles[:, 0]]
    b = vertices[triangles[:, 1]]
    c = vertices[triangles[:, 2]]
    return np.cross(b - a, c - a)


def _scatter_add_3_inplace(out: np.ndarray, indices: np.ndarray, values: np.ndarray) -> None:
    """In-place fast C-speed scatter-add for `(K, 3)` values into `(N, 3)`."""
    if len(indices) == 0:
        return
    n_out = len(out)
    out[:, 0] += np.bincount(indices, weights=values[:, 0], minlength=n_out)
    out[:, 1] += np.bincount(indices, weights=values[:, 1], minlength=n_out)
    out[:, 2] += np.bincount(indices, weights=values[:, 2], minlength=n_out)


def compute_vertex_normals_with_norms(
    vertices: np.ndarray,
    triangles: np.ndarray,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return `(unit_vertex_normals, unnormalized_sum_norms, face_cross)`."""
    fc = face_cross_products(vertices, triangles)
    n_v = len(vertices)
    acc = np.zeros((n_v, 3), dtype=np.float64)
    for col in range(3):
        _scatter_add_3_inplace(acc, triangles[:, col], fc)
    norms = np.linalg.norm(acc, axis=1)
    safe = np.maximum(norms, 1e-12)
    return acc / safe[:, None], safe, fc


def compute_vertex_normals(vertices: np.ndarray, triangles: np.ndarray) -> np.ndarray:
    n, _, _ = compute_vertex_normals_with_norms(vertices, triangles)
    return n


def compute_vertex_areas(vertices: np.ndarray, triangles: np.ndarray) -> np.ndarray:
    fc = face_cross_products(vertices, triangles)
    tri_areas = 0.5 * np.linalg.norm(fc, axis=1)
    v_areas = np.zeros(len(vertices), dtype=np.float64)
    third = tri_areas / 3.0
    for col in range(3):
        np.add.at(v_areas, triangles[:, col], third)
    return v_areas


def build_unique_edges_and_laplacian(
    n_verts: int,
    triangles: np.ndarray,
) -> Tuple[np.ndarray, sparse.csr_matrix, np.ndarray, np.ndarray]:
    """Extract unique undirected edges, normalized graph Laplacian, and edge-face adjacency.

    Returns:
      - `edges`: `(E, 2)` int32 unique undirected vertex pairs
      - `laplacian`: `(V, V)` CSR matrix with `L[i, i] = 1`, `L[i, j] = -1/deg(i)`
      - `edge_faces`: `(E, 2)` int32 incident face IDs (`-1` in col 1 for boundary edges)
      - `edge_is_boundary`: `(E,)` bool
    """
    t = np.asarray(triangles, dtype=np.int32)
    n_f = len(t)
    half_edges = np.concatenate(
        [t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]], axis=0
    )
    face_ids = np.tile(np.arange(n_f, dtype=np.int32), 3)
    sorted_he = np.sort(half_edges, axis=1)
    edges, inv = np.unique(sorted_he, axis=0, return_inverse=True)
    n_e = len(edges)

    edge_faces = np.full((n_e, 2), -1, dtype=np.int32)
    counts = np.zeros(n_e, dtype=np.int32)
    # Vectorized first/second incident face fill (handles manifold + non-manifold safely).
    order = np.argsort(inv, kind="mergesort")
    inv_s = inv[order]
    f_s = face_ids[order]
    first_mask = np.empty(len(inv_s), dtype=bool)
    first_mask[0] = True
    first_mask[1:] = inv_s[1:] != inv_s[:-1]
    edge_faces[inv_s[first_mask], 0] = f_s[first_mask]
    second_mask = np.zeros(len(inv_s), dtype=bool)
    second_mask[1:] = (inv_s[1:] == inv_s[:-1]) & first_mask[:-1]
    edge_faces[inv_s[second_mask], 1] = f_s[second_mask]
    np.add.at(counts, inv, 1)
    edge_is_boundary = counts == 1

    # Normalized graph Laplacian: (L x)_i = x_i - mean_{j in N(i)} x_j
    a, b = edges[:, 0], edges[:, 1]
    deg = np.zeros(n_verts, dtype=np.float64)
    np.add.at(deg, a, 1.0)
    np.add.at(deg, b, 1.0)
    inv_deg = np.where(deg > 0.0, 1.0 / np.maximum(deg, 1.0), 0.0)
    rows = np.concatenate([np.arange(n_verts, dtype=np.int32), a, b])
    cols = np.concatenate([np.arange(n_verts, dtype=np.int32), b, a])
    vals = np.concatenate(
        [np.where(deg > 0.0, 1.0, 0.0), -inv_deg[a], -inv_deg[b]]
    )
    L = sparse.coo_matrix((vals, (rows, cols)), shape=(n_verts, n_verts)).tocsr()
    return edges.astype(np.int32), L, edge_faces, edge_is_boundary


def build_catmull_clark_matrix(
    quads: np.ndarray,
    n_cage: int,
    crease_edge_weights: Optional[np.ndarray] = None,
) -> Tuple[sparse.csr_matrix, np.ndarray, np.ndarray]:
    """Build exact 1-step Catmull-Clark linear subdivision matrix `S` (`N_ref x N_cage`).

    Matches `scenes/head_hero_v2/bake_bare_clay_5archetypes.py:114-165` exactly:
      - `N_ref = n_cage + n_edges + n_quads`
      - Returns `(S_csr, child_quads, child_triangles)`
      - Boundary edges automatically receive sharpness `1.0`.
    """
    q = np.asarray(quads, dtype=np.int32)
    n_q = len(q)
    ends = np.stack((q, np.roll(q, -1, axis=1)), axis=2).reshape(-1, 2)
    e, ids, count = np.unique(
        np.sort(ends, axis=1), axis=0, return_inverse=True, return_counts=True
    )
    n_e = len(e)
    ids = ids.reshape(n_q, 4)
    center = np.broadcast_to((n_cage + n_e + np.arange(n_q, dtype=np.int32))[:, None], (n_q, 4))
    child_quads = np.stack(
        (q, n_cage + ids, center, n_cage + np.roll(ids, 1, axis=1)), axis=-1
    ).reshape(-1, 4)
    child_tris = np.concatenate((child_quads[:, [0, 1, 2]], child_quads[:, [2, 3, 0]]), axis=0).astype(np.int32)

    sharp = (count == 1).astype(np.float64)
    if crease_edge_weights is not None:
        cw = np.asarray(crease_edge_weights, dtype=np.float64)
        if len(cw) != n_e:
            raise ValueError(f"crease_edge_weights length {len(cw)} != {n_e}")
        sharp = np.maximum(sharp, np.clip(cw, 0.0, 1.0))

    # 1. Face matrix F (n_q x n_cage): face_q = 0.25 * sum_{v in q} v
    f_rows = np.repeat(np.arange(n_q, dtype=np.int32), 4)
    f_cols = q.ravel()
    f_vals = np.full(4 * n_q, 0.25, dtype=np.float64)
    M_face = sparse.coo_matrix((f_vals, (f_rows, f_cols)), shape=(n_q, n_cage)).tocsr()

    # 2. Midpoint matrix M_mid (n_e x n_cage): mid_e = 0.5 * (v_a + v_b)
    a, b = e[:, 0], e[:, 1]
    e_idx = np.arange(n_e, dtype=np.int32)
    M_mid = sparse.coo_matrix(
        (np.full(2 * n_e, 0.5, dtype=np.float64), (np.concatenate([e_idx, e_idx]), np.concatenate([a, b]))),
        shape=(n_e, n_cage),
    ).tocsr()

    # Incident face sum per edge: E_f (n_e x n_q)
    ef_rows = ids.ravel()
    ef_cols = np.repeat(np.arange(n_q, dtype=np.int32), 4)
    E_f = sparse.coo_matrix(
        (np.ones(4 * n_q, dtype=np.float64), (ef_rows, ef_cols)), shape=(n_e, n_q)
    ).tocsr()
    # edge = mid + 0.25*(1 - sharp)*(E_f @ M_face - 2 * M_mid)
    #      = (1 - 0.5*(1 - sharp)) * M_mid + 0.25*(1 - sharp) * (E_f @ M_face)
    one_m_s = 1.0 - sharp
    M_edge = (
        sparse.diags(1.0 - 0.5 * one_m_s) @ M_mid
        + sparse.diags(0.25 * one_m_s) @ (E_f @ M_face)
    ).tocsr()

    # 3. Vertex matrix M_vert (n_cage x n_cage)
    degree = np.bincount(e.ravel(), minlength=n_cage).astype(np.float64)
    safe_deg = np.maximum(degree, 1.0)
    # Face incidence per vertex: V_f (n_cage x n_q)
    V_f = sparse.coo_matrix(
        (np.ones(4 * n_q, dtype=np.float64), (q.ravel(), np.repeat(np.arange(n_q, dtype=np.int32), 4))),
        shape=(n_cage, n_q),
    ).tocsr()
    # Edge incidence per vertex: V_e (n_cage x n_e)
    V_e = sparse.coo_matrix(
        (np.ones(2 * n_e, dtype=np.float64), (np.concatenate([a, b]), np.concatenate([e_idx, e_idx]))),
        shape=(n_cage, n_e),
    ).tocsr()
    inv_d2 = np.where(degree > 0, 1.0 / (safe_deg * safe_deg), 0.0)
    self_w = np.where(degree > 0, 1.0 - 3.0 / safe_deg, 1.0)
    M_smooth = (
        sparse.diags(self_w)
        + sparse.diags(inv_d2) @ (V_f @ M_face + 2.0 * (V_e @ M_mid))
    ).tocsr()

    # Crease/corner blending matching bake_bare_clay_5archetypes.py:157-164.
    tagged_mask = sharp > 0.0
    if np.any(tagged_mask):
        tagged = e[tagged_mask]
        s_tag = sharp[tagged_mask]
        owner = tagged.ravel()
        other = tagged[:, ::-1].ravel()
        n_sharp = np.bincount(owner, minlength=n_cage)
        w_sharp = np.bincount(owner, weights=np.repeat(s_tag, 2), minlength=n_cage)
        blend = np.where(n_sharp >= 2, w_sharp / np.maximum(n_sharp, 1), 0.0)
        is_crease = n_sharp == 2
        # For n == 2: 0.75 * v + 0.125 * (u1 + u2); for n != 2: v
        M_pair = sparse.coo_matrix(
            (np.ones(len(owner), dtype=np.float64), (owner, other)),
            shape=(n_cage, n_cage),
        ).tocsr()
        M_crease = (
            sparse.diags(np.where(is_crease, 0.75, 1.0))
            + sparse.diags(np.where(is_crease, 0.125, 0.0)) @ M_pair
        ).tocsr()
        M_vert = (sparse.diags(1.0 - blend) @ M_smooth + sparse.diags(blend) @ M_crease).tocsr()
    else:
        M_vert = M_smooth

    S = sparse.vstack([M_vert, M_edge, M_face], format="csr")
    return S, child_quads.astype(np.int32), child_tris


@dataclass
class SubdivisionMesh:
    """General cage -> refined surface representation for Shape-from-Clay."""

    cage_vertices: np.ndarray            # (N_cage, 3) float64 mm
    refined_triangles: np.ndarray        # (F_ref, 3) int32
    subdivision_matrix: sparse.csr_matrix  # (N_ref, N_cage) linear operator S
    cage_triangles: Optional[np.ndarray] = None  # optional for cage Laplacian
    cage_quads: Optional[np.ndarray] = None
    region_ids: Optional[np.ndarray] = None      # optional (N_ref,) int32 region labels
    region_names: Dict[int, str] = field(default_factory=dict)

    # Precomputed topology caches populated in __post_init__
    refined_rest: np.ndarray = field(init=False)
    refined_edges: np.ndarray = field(init=False)
    laplacian_ref: sparse.csr_matrix = field(init=False)
    laplacian_cage: sparse.csr_matrix = field(init=False)
    edge_faces: np.ndarray = field(init=False)
    edge_is_boundary: np.ndarray = field(init=False)
    rest_edge_lengths: np.ndarray = field(init=False)
    rest_face_cross: np.ndarray = field(init=False)
    rest_face_area2: np.ndarray = field(init=False)
    rest_face_normal: np.ndarray = field(init=False)
    rest_vertex_areas: np.ndarray = field(init=False)
    cage_rest_normals: np.ndarray = field(init=False)

    def __post_init__(self) -> None:
        self.cage_vertices = np.asarray(self.cage_vertices, dtype=np.float64)
        self.refined_triangles = np.asarray(self.refined_triangles, dtype=np.int32)
        self.subdivision_matrix = self.subdivision_matrix.tocsr()
        self.refined_rest = np.asarray(self.subdivision_matrix @ self.cage_vertices, dtype=np.float64)
        n_ref = len(self.refined_rest)
        n_cage = len(self.cage_vertices)

        (
            self.refined_edges,
            self.laplacian_ref,
            self.edge_faces,
            self.edge_is_boundary,
        ) = build_unique_edges_and_laplacian(n_ref, self.refined_triangles)

        if self.cage_triangles is not None:
            _, self.laplacian_cage, _, _ = build_unique_edges_and_laplacian(n_cage, self.cage_triangles)
        elif self.cage_quads is not None:
            q = np.asarray(self.cage_quads, dtype=np.int32)
            tris_c = np.concatenate((q[:, [0, 1, 2]], q[:, [2, 3, 0]]), axis=0)
            _, self.laplacian_cage, _, _ = build_unique_edges_and_laplacian(n_cage, tris_c)
        elif n_cage == n_ref:
            self.laplacian_cage = self.laplacian_ref
        else:
            # Build cage adjacency from shared refined neighbors via S^T @ S.
            adj = (self.subdivision_matrix.T @ self.subdivision_matrix).tocoo()
            mask = adj.row != adj.col
            r, c = adj.row[mask], adj.col[mask]
            pairs = np.unique(np.sort(np.stack([r, c], axis=1), axis=1), axis=0)
            a, b = pairs[:, 0], pairs[:, 1]
            deg = np.zeros(n_cage, dtype=np.float64)
            np.add.at(deg, a, 1.0)
            np.add.at(deg, b, 1.0)
            inv_d = np.where(deg > 0, 1.0 / np.maximum(deg, 1.0), 0.0)
            self.laplacian_cage = sparse.coo_matrix(
                (
                    np.concatenate([np.where(deg > 0, 1.0, 0.0), -inv_d[a], -inv_d[b]]),
                    (np.concatenate([np.arange(n_cage), a, b]), np.concatenate([np.arange(n_cage), b, a])),
                ),
                shape=(n_cage, n_cage),
            ).tocsr()

        e = self.refined_edges
        self.rest_edge_lengths = np.maximum(
            np.linalg.norm(self.refined_rest[e[:, 0]] - self.refined_rest[e[:, 1]], axis=1),
            1e-9,
        )
        self.rest_face_cross = face_cross_products(self.refined_rest, self.refined_triangles)
        self.rest_face_area2 = np.maximum(np.linalg.norm(self.rest_face_cross, axis=1), 1e-12)
        self.rest_face_normal = self.rest_face_cross / self.rest_face_area2[:, None]
        self.rest_vertex_areas = compute_vertex_areas(self.refined_rest, self.refined_triangles)
        ref_n0 = compute_vertex_normals(self.refined_rest, self.refined_triangles)
        # Pull refined rest normals smoothly onto cage vertices for tangent-gauge regularization.
        self.cage_rest_normals = unit_vectors(np.asarray(self.subdivision_matrix.T @ ref_n0, dtype=np.float64))

    @property
    def n_cage(self) -> int:
        return len(self.cage_vertices)

    @property
    def n_ref(self) -> int:
        return len(self.refined_rest)

    def template_sha256(self) -> bytes:
        h = hashlib.sha256()
        h.update(np.ascontiguousarray(self.cage_vertices, dtype="<f8").tobytes())
        return h.digest()

    def topology_sha256(self) -> bytes:
        h = hashlib.sha256()
        h.update(np.ascontiguousarray(self.refined_triangles, dtype="<i4").tobytes())
        h.update(struct.pack("<II", self.n_cage, self.n_ref))
        return h.digest()

    def evaluate(
        self,
        d_cage: Optional[np.ndarray] = None,
        h: Optional[np.ndarray] = None,
        d_local: Optional[np.ndarray] = None,
    ) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        """Evaluate `X = S(X0 + d_cage) + N_sub * h + d_local` and rebuild normals.

        Returns `(X, N_final, X_sub, N_sub)`.
        """
        cage_pos = self.cage_vertices if d_cage is None else (self.cage_vertices + d_cage)
        X_sub = np.asarray(self.subdivision_matrix @ cage_pos, dtype=np.float64)
        N_sub = compute_vertex_normals(X_sub, self.refined_triangles)
        X = X_sub.copy()
        if h is not None:
            X = X + N_sub * np.asarray(h, dtype=np.float64)[:, None]
        if d_local is not None:
            X = X + np.asarray(d_local, dtype=np.float64)
        N_final = compute_vertex_normals(X, self.refined_triangles)
        return X, N_final, X_sub, N_sub

    @classmethod
    def from_quad_cage(
        cls,
        cage_vertices: np.ndarray,
        quads: np.ndarray,
        crease_edge_weights: Optional[np.ndarray] = None,
        region_ids: Optional[np.ndarray] = None,
        region_names: Optional[Dict[int, str]] = None,
    ) -> "SubdivisionMesh":
        S, _, child_tris = build_catmull_clark_matrix(quads, len(cage_vertices), crease_edge_weights)
        return cls(
            cage_vertices=cage_vertices,
            refined_triangles=child_tris,
            subdivision_matrix=S,
            cage_quads=np.asarray(quads, dtype=np.int32),
            region_ids=region_ids,
            region_names=dict(region_names or {}),
        )

    @classmethod
    def from_triangle_mesh(
        cls,
        vertices: np.ndarray,
        triangles: np.ndarray,
        region_ids: Optional[np.ndarray] = None,
        region_names: Optional[Dict[int, str]] = None,
    ) -> "SubdivisionMesh":
        v = np.asarray(vertices, dtype=np.float64)
        t = np.asarray(triangles, dtype=np.int32)
        S = sparse.eye(len(v), format="csr", dtype=np.float64)
        return cls(
            cage_vertices=v,
            refined_triangles=t,
            subdivision_matrix=S,
            cage_triangles=t,
            region_ids=region_ids,
            region_names=dict(region_names or {}),
        )


# ---------------------------------------------------------------------------
# Calibrated Lambertian Clay Shading & Chunked Vectorized Rasterizer
# ---------------------------------------------------------------------------

@dataclass
class ClayLightParams:
    """Bounded per-view nuisance exposure and 3-lamp studio deviations (Astra #5 §3A).

    Setting `key_only=True, use_area_key=True` matches `hh2_matte` in
    `scenes/head_hero_v2/pass_head.wgsl:341-349` (area-integrated two-zone
    softbox key + hemisphere ambient, no fill/rim).
    """

    exposure: float = 1.0
    lamp_gains: np.ndarray = field(default_factory=lambda: np.ones(3, dtype=np.float64))
    lamp_az_offset_deg: np.ndarray = field(default_factory=lambda: np.zeros(3, dtype=np.float64))
    lamp_el_offset_deg: np.ndarray = field(default_factory=lambda: np.zeros(3, dtype=np.float64))
    ambient_scale: float = 1.0
    albedo: float = 0.50
    key_only: bool = False
    use_area_key: bool = False

    def effective_lights(self, rig: StudioRig) -> Tuple[np.ndarray, np.ndarray, float, float]:
        """Return `(dirs (3,3), weights (3,), amb_bot, amb_top)` in linear luminance."""
        dirs = np.zeros((3, 3), dtype=np.float64)
        weights = np.zeros(3, dtype=np.float64)
        for k, lt in enumerate(rig.lights):
            dirs[k] = plens_direction(lt.az_deg + self.lamp_az_offset_deg[k], lt.el_deg + self.lamp_el_offset_deg[k])
            weights[k] = lt.luminance_weight * float(self.lamp_gains[k])
        return (
            dirs,
            weights,
            rig.ambient_bot_luma * float(self.ambient_scale),
            rig.ambient_top_luma * float(self.ambient_scale),
        )


def _ltc_edge_vec(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Vectorized oriented great-circle edge vector `(a x b) / ||a x b|| * atan2(||a x b||, a.b)`."""
    wedge = np.cross(a, b)
    s = np.linalg.norm(wedge, axis=-1, keepdims=True)
    dot_ab = np.sum(a * b, axis=-1, keepdims=True)
    ang = np.arctan2(s, dot_ab)
    return np.where(s > 1e-12, wedge * (ang / np.maximum(s, 1e-12)), 0.0)


def _quad_irradiance_and_grad(
    normals: np.ndarray,
    center: np.ndarray,
    u_half: np.ndarray,
    v_half: np.ndarray,
) -> Tuple[np.ndarray, np.ndarray]:
    """Exact Lambertian rectangular-emitter form factor `E / (pi L)` & `d(E/(pi L))/dN`.

    Matches `ltc_quad_irradiance` in `stdlib/lighting/ltc_rect.wgsl` exactly,
    using exact Stokes horizon-clipped edge vectors (whose dot with `n` gives
    the irradiance and which equal the exact normal gradient to first order).
    """
    m = len(normals)
    if m == 0:
        return np.empty(0, dtype=np.float64), np.empty((0, 3), dtype=np.float64)
    plane = np.cross(u_half, v_half)  # points away from receiver when facing light
    facing = np.einsum("ij,j->i", center, plane) > 0.0

    # 4 corner vectors from each shading point p to the emitter corners.
    c0 = center - u_half - v_half
    c1 = center + u_half - v_half
    c2 = center + u_half + v_half
    c3 = center - u_half + v_half
    corners = (c0, c1, c2, c3)
    zs = [np.einsum("ij,ij->i", normals, ck) for ck in corners]
    all_neg = (zs[0] <= 0.0) & (zs[1] <= 0.0) & (zs[2] <= 0.0) & (zs[3] <= 0.0)
    all_pos = (zs[0] > 0.0) & (zs[1] > 0.0) & (zs[2] > 0.0) & (zs[3] > 0.0)

    omega = np.zeros((m, 3), dtype=np.float64)
    enter = np.zeros((m, 3), dtype=np.float64)
    leave = np.zeros((m, 3), dtype=np.float64)

    # Unclipped fast path.
    unclip = facing & all_pos
    if np.any(unclip):
        uc = [ck[unclip] for ck in corners]
        omega[unclip] = (
            _ltc_edge_vec(uc[0], uc[1])
            + _ltc_edge_vec(uc[1], uc[2])
            + _ltc_edge_vec(uc[2], uc[3])
            + _ltc_edge_vec(uc[3], uc[0])
        )

    # Horizon-clipped path matching `ltc_clip_edge` exactly.
    clip_mask = facing & (~all_pos) & (~all_neg)
    if np.any(clip_mask):
        idx = np.flatnonzero(clip_mask)
        cc = [ck[idx] for ck in corners]
        zz = [zk[idx] for zk in zs]
        om_c = np.zeros((len(idx), 3), dtype=np.float64)
        en_c = np.zeros((len(idx), 3), dtype=np.float64)
        lv_c = np.zeros((len(idx), 3), dtype=np.float64)
        for k in range(4):
            kn = (k + 1) & 3
            a, b = cc[k], cc[kn]
            za, zb = zz[k], zz[kn]
            vis_edge = (za > 0.0) | (zb > 0.0)
            if not np.any(vis_edge):
                continue
            p_e = np.where((za <= 0.0)[:, None], a * zb[:, None] - b * za[:, None], a)
            q_e = np.where((zb <= 0.0)[:, None], b * za[:, None] - a * zb[:, None], b)
            en_c = np.where(((za <= 0.0) & (zb > 0.0))[:, None], p_e, en_c)
            lv_c = np.where(((za > 0.0) & (zb <= 0.0))[:, None], q_e, lv_c)
            ev = _ltc_edge_vec(p_e, q_e)
            om_c += np.where(vis_edge[:, None], ev, 0.0)
        om_c += _ltc_edge_vec(lv_c, en_c)
        omega[idx] = om_c
        enter[idx] = en_c
        leave[idx] = lv_c

    inv_2pi = 1.0 / (2.0 * math.pi)
    grad = omega * inv_2pi
    raw_val = np.einsum("ij,ij->i", normals, grad)
    active = facing & (~all_neg) & (raw_val > 0.0) & (raw_val < 1.0)
    val = np.where(facing & (~all_neg), np.clip(raw_val, 0.0, 1.0), 0.0)
    grad = np.where(active[:, None], grad, 0.0)
    return val, grad


def loft_softbox_two_zone_irradiance(
    positions: np.ndarray,
    normals: np.ndarray,
    sb: SoftboxLight,
    *,
    az_offset_deg: float = 0.0,
    el_offset_deg: float = 0.0,
) -> Tuple[np.ndarray, np.ndarray]:
    """Exact Python twin of `ltc_softbox_two_zone(key.rect, ltc_lambert(n))`."""
    u_half = sb.u_half_mm
    v_half = sb.v_half_mm
    c_world = sb.center_mm
    if abs(az_offset_deg) > 1e-9 or abs(el_offset_deg) > 1e-9:
        # Rotate emitter axes & offset around the inferred anchor (`center - dist * dir`).
        anchor = sb.center_mm - sb.dist_mm * sb.direction
        new_dir = plens_direction(sb.az_deg + az_offset_deg, sb.el_deg + el_offset_deg)
        az_rad = math.radians(sb.az_deg + az_offset_deg)
        right = np.array([math.cos(az_rad), 0.0, -math.sin(az_rad)], dtype=np.float64)
        right /= max(float(np.linalg.norm(right)), 1e-12)
        up = np.cross(new_dir, right)
        w_half = float(np.linalg.norm(sb.u_half_mm))
        h_half = float(np.linalg.norm(sb.v_half_mm))
        c_world = anchor + sb.dist_mm * new_dir
        u_half = right * w_half
        v_half = up * h_half

    rel_c = c_world[None, :] - np.asarray(positions, dtype=np.float64)
    k = PLENS_SOFTBOX_CORE_FRAC
    ow = PLENS_SOFTBOX_OUTER_W
    core_val, core_grad = _quad_irradiance_and_grad(normals, rel_c, k * u_half, k * v_half)
    outer_val, outer_grad = _quad_irradiance_and_grad(normals, rel_c, u_half, v_half)
    return (1.0 - ow) * core_val + ow * outer_val, (1.0 - ow) * core_grad + ow * outer_grad


def shade_clay_luminance(
    normals: np.ndarray,
    rig: StudioRig,
    light_params: Optional[ClayLightParams] = None,
    *,
    positions: Optional[np.ndarray] = None,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Evaluate calibrated matte Lambertian clay luminance & exact `dI / dN`.

    When `light_params.key_only` is True, uses only the key lamp plus ambient
    (matching `hh2_matte` in `scenes/head_hero_v2/pass_head.wgsl:341-349`). When
    `light_params.use_area_key` is also True and `positions` is provided, evaluates
    the exact nested two-zone LTC softbox rectangle integral.

    Returns:
      - `lum`: `(M,)` linear luminance in `[0, 1]`
      - `dI_dn`: `(M, 3)` exact derivative with respect to unit normal `N`
      - `key_ndotl`: `(M,)` key-light cosine (used to exclude uncertain terminator pixels)
    """
    lp = ClayLightParams() if light_params is None else light_params
    dirs, weights, amb_bot, amb_top = lp.effective_lights(rig)
    n = np.asarray(normals, dtype=np.float64)
    scale = float(lp.exposure * lp.albedo)

    ndotl = n @ dirs.T  # (M, 3)
    amb = 0.5 * (1.0 - n[:, 1]) * amb_bot + 0.5 * (1.0 + n[:, 1]) * amb_top
    dI_dn = np.zeros_like(n)

    if lp.use_area_key and positions is not None:
        key_sb = rig.lights[0]
        luma_rgb = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)
        rad_luma = float(np.dot(key_sb.radiance, luma_rgb)) * float(lp.lamp_gains[0])
        diff_val, diff_grad = loft_softbox_two_zone_irradiance(
            positions,
            n,
            key_sb,
            az_offset_deg=float(lp.lamp_az_offset_deg[0]),
            el_offset_deg=float(lp.lamp_el_offset_deg[0]),
        )
        diffuse = rad_luma * diff_val
        dI_dn += (scale * rad_luma) * diff_grad
        if not lp.key_only:
            pos = ndotl > 0.0
            for k in (1, 2):
                diffuse += np.where(pos[:, k], ndotl[:, k], 0.0) * weights[k]
                dI_dn += (pos[:, k] * (scale * weights[k]))[:, None] * dirs[k][None, :]
    else:
        pos = ndotl > 0.0
        lamp_indices = (0,) if lp.key_only else (0, 1, 2)
        diffuse = np.zeros(len(n), dtype=np.float64)
        for k in lamp_indices:
            diffuse += np.where(pos[:, k], ndotl[:, k], 0.0) * weights[k]
            dI_dn += (pos[:, k] * (scale * weights[k]))[:, None] * dirs[k][None, :]

    lum = scale * (diffuse + amb)
    dI_dn[:, 1] += scale * 0.5 * (amb_top - amb_bot)
    return lum, dI_dn, ndotl[:, 0]


@dataclass
class RasterizedView:
    """Calibrated G-buffer & synthetic clay render from one `PortraitCamera`."""

    camera: PortraitCamera
    image: np.ndarray              # (H, W) float64 linear clay luminance
    mask: np.ndarray               # (H, W) bool foreground mask
    depth: np.ndarray              # (H, W) float64 linear depth mm (inf on bg)
    tri_id: np.ndarray             # (H, W) int32 hit triangle (-1 on bg)
    bary: np.ndarray               # (H, W, 3) float64 perspective-correct barycentrics
    normal_map: np.ndarray         # (H, W, 3) float64 unit shaded normal
    raw_normal_len: np.ndarray     # (H, W) float64 ||w0 n0 + w1 n1 + w2 n2||
    vertex_normals: np.ndarray     # (V, 3) float64 unit vertex normals
    vertex_normal_norms: np.ndarray  # (V,) float64 ||sum face_cross||
    projected_xy: np.ndarray       # (V, 2) float64 screen coords
    projected_z: np.ndarray        # (V,) float64 linear depth
    silhouette_vertices: np.ndarray  # (K,) int32 visible model contour vertex IDs


def rasterize_clay_view(
    vertices: np.ndarray,
    triangles: np.ndarray,
    camera: PortraitCamera,
    rig: StudioRig,
    *,
    light_params: Optional[ClayLightParams] = None,
    edge_faces: Optional[np.ndarray] = None,
    edges: Optional[np.ndarray] = None,
    chunk_pixel_budget: int = 1_500_000,
) -> RasterizedView:
    """Deterministic, chunked vectorized perspective software rasterizer for clay G-buffers."""
    V = np.asarray(vertices, dtype=np.float64)
    T = np.asarray(triangles, dtype=np.int32)
    W, H = int(camera.width), int(camera.height)

    v_norm, v_norm_len, fc = compute_vertex_normals_with_norms(V, T)
    proj_xy, proj_z = camera.project(V)

    # Geometric front-facing test in 3D mm.
    v0_pos = V[T[:, 0]]
    front_face = np.einsum("ij,ij->i", fc, camera.eye_mm[None, :] - v0_pos) > 0.0

    tz = proj_z[T]  # (F, 3)
    in_front = np.all(tz > camera.near_mm, axis=1) & np.all(tz < camera.far_mm, axis=1)
    tx = proj_xy[T, 0]
    ty = proj_xy[T, 1]
    area2 = (tx[:, 1] - tx[:, 0]) * (ty[:, 2] - ty[:, 0]) - (ty[:, 1] - ty[:, 0]) * (tx[:, 2] - tx[:, 0])

    min_x = np.ceil(np.min(tx, axis=1) - 0.5).astype(np.int32)
    max_x = np.floor(np.max(tx, axis=1) - 0.5).astype(np.int32)
    min_y = np.ceil(np.min(ty, axis=1) - 0.5).astype(np.int32)
    max_y = np.floor(np.max(ty, axis=1) - 0.5).astype(np.int32)

    x0 = np.clip(min_x, 0, W)
    x1 = np.clip(max_x, -1, W - 1)
    y0 = np.clip(min_y, 0, H)
    y1 = np.clip(max_y, -1, H - 1)
    bw = np.maximum(0, x1 - x0 + 1)
    bh = np.maximum(0, y1 - y0 + 1)
    cnt = bw.astype(np.int64) * bh.astype(np.int64)

    active_ids = np.flatnonzero(front_face & in_front & (np.abs(area2) > 1e-9) & (cnt > 0))

    z_buf = np.full(H * W, np.inf, dtype=np.float64)
    tri_buf = np.full(H * W, -1, dtype=np.int32)
    bary_buf = np.zeros((H * W, 3), dtype=np.float64)

    if len(active_ids) > 0:
        # Process active triangles in bounded pixel chunks to cap peak memory at all resolutions.
        active_cnt = cnt[active_ids]
        cum = np.cumsum(active_cnt)
        start = 0
        n_act = len(active_ids)
        while start < n_act:
            base_c = 0 if start == 0 else int(cum[start - 1])
            end = int(np.searchsorted(cum, base_c + chunk_pixel_budget, side="right"))
            if end <= start:
                end = start + 1
            f_ids = active_ids[start:end]
            start = end

            c_cnt = cnt[f_ids]
            total_s = int(np.sum(c_cnt))
            if total_s == 0:
                continue

            c_bw = bw[f_ids]
            c_x0 = x0[f_ids]
            c_y0 = y0[f_ids]
            rep_idx = np.repeat(np.arange(len(f_ids), dtype=np.int32), c_cnt)
            offsets = np.cumsum(c_cnt) - c_cnt
            local_k = np.arange(total_s, dtype=np.int64) - np.repeat(offsets, c_cnt)
            bw_rep = c_bw[rep_idx]
            ly = (local_k // bw_rep).astype(np.int32)
            lx = (local_k - ly.astype(np.int64) * bw_rep).astype(np.int32)
            ix = c_x0[rep_idx] + lx
            iy = c_y0[rep_idx] + ly
            px = ix.astype(np.float64) + 0.5
            py = iy.astype(np.float64) + 0.5

            tri_rep = f_ids[rep_idx]
            x_a, y_a = tx[tri_rep, 0], ty[tri_rep, 0]
            x_b, y_b = tx[tri_rep, 1], ty[tri_rep, 1]
            x_c, y_c = tx[tri_rep, 2], ty[tri_rep, 2]
            inv_a2 = 1.0 / area2[tri_rep]

            w0 = ((x_b - px) * (y_c - py) - (y_b - py) * (x_c - px)) * inv_a2
            w1 = ((x_c - px) * (y_a - py) - (y_c - py) * (x_a - px)) * inv_a2
            w2 = 1.0 - w0 - w1
            eps = 1e-7
            inside = (w0 >= -eps) & (w1 >= -eps) & (w2 >= -eps)
            if not np.any(inside):
                continue

            ix_in = ix[inside]
            iy_in = iy[inside]
            tri_in = tri_rep[inside]
            w0_in = np.maximum(w0[inside], 0.0)
            w1_in = np.maximum(w1[inside], 0.0)
            w2_in = np.maximum(w2[inside], 0.0)

            # Perspective-correct interpolation of depth and barycentrics.
            iz0 = 1.0 / tz[tri_in, 0]
            iz1 = 1.0 / tz[tri_in, 1]
            iz2 = 1.0 / tz[tri_in, 2]
            p0 = w0_in * iz0
            p1 = w1_in * iz1
            p2 = w2_in * iz2
            inv_z = p0 + p1 + p2
            depth_hit = 1.0 / np.maximum(inv_z, 1e-12)
            pix_idx = iy_in * W + ix_in

            # Deterministic depth resolution: sort descending by (depth, tri_id) so nearest wins last.
            keep = depth_hit < z_buf[pix_idx]
            if not np.any(keep):
                continue
            pix_k = pix_idx[keep]
            dep_k = depth_hit[keep]
            tri_k = tri_in[keep]
            inv_s = 1.0 / np.maximum(inv_z[keep], 1e-12)
            b0_k = p0[keep] * inv_s
            b1_k = p1[keep] * inv_s
            b2_k = p2[keep] * inv_s

            order = np.lexsort((-tri_k, -dep_k))
            pk = pix_k[order]
            z_buf[pk] = dep_k[order]
            tri_buf[pk] = tri_k[order]
            bary_buf[pk, 0] = b0_k[order]
            bary_buf[pk, 1] = b1_k[order]
            bary_buf[pk, 2] = b2_k[order]

    tri_img = tri_buf.reshape(H, W)
    depth_img = z_buf.reshape(H, W)
    bary_img = bary_buf.reshape(H, W, 3)
    mask_img = tri_img >= 0

    normal_img = np.zeros((H, W, 3), dtype=np.float64)
    raw_len_img = np.ones((H, W), dtype=np.float64)
    clay_img = np.zeros((H, W), dtype=np.float64)

    hit_idx = np.flatnonzero(tri_buf >= 0)
    if len(hit_idx) > 0:
        ht = tri_buf[hit_idx]
        hb = bary_buf[hit_idx]
        tv = T[ht]  # (K, 3)
        n_raw = (
            hb[:, 0:1] * v_norm[tv[:, 0]]
            + hb[:, 1:2] * v_norm[tv[:, 1]]
            + hb[:, 2:3] * v_norm[tv[:, 2]]
        )
        n_len = np.maximum(np.linalg.norm(n_raw, axis=1), 1e-12)
        n_unit = n_raw / n_len[:, None]
        p_hit = None
        if light_params is not None and light_params.use_area_key:
            p_hit = (
                hb[:, 0:1] * V[tv[:, 0]]
                + hb[:, 1:2] * V[tv[:, 1]]
                + hb[:, 2:3] * V[tv[:, 2]]
            )
        lum, _, _ = shade_clay_luminance(n_unit, rig, light_params, positions=p_hit)

        normal_img.reshape(-1, 3)[hit_idx] = n_unit
        raw_len_img.ravel()[hit_idx] = n_len
        clay_img.ravel()[hit_idx] = lum

    # View-dependent visible outer-silhouette vertices.
    sil_verts = _extract_visible_silhouette_vertices(
        T, front_face, proj_xy, proj_z, depth_img, tri_img, mask_img,
        camera.pivot_pitch_mm_per_px, W, H, edge_faces=edge_faces, edges=edges,
    )

    return RasterizedView(
        camera=camera,
        image=clay_img,
        mask=mask_img,
        depth=depth_img,
        tri_id=tri_img,
        bary=bary_img,
        normal_map=normal_img,
        raw_normal_len=raw_len_img,
        vertex_normals=v_norm,
        vertex_normal_norms=v_norm_len,
        projected_xy=proj_xy,
        projected_z=proj_z,
        silhouette_vertices=sil_verts,
    )


def _extract_visible_silhouette_vertices(
    triangles: np.ndarray,
    front_face: np.ndarray,
    proj_xy: np.ndarray,
    proj_z: np.ndarray,
    depth_img: np.ndarray,
    tri_img: np.ndarray,
    mask_img: np.ndarray,
    pitch_mm_per_px: float,
    width: int,
    height: int,
    *,
    edge_faces: Optional[np.ndarray] = None,
    edges: Optional[np.ndarray] = None,
) -> np.ndarray:
    """Identify view-dependent visible outer-silhouette contour vertices.

    A candidate vertex lies on a silhouette edge (front-facing triangle adjacent to a
    back-facing triangle or open boundary). We keep only candidates that sit on the
    visible outer boundary of the rendered mask (adjacent to background within 2 px
    and not occluded behind a much nearer surface).
    """
    if edges is None or edge_faces is None:
        edges, _, edge_faces, _ = build_unique_edges_and_laplacian(len(proj_xy), triangles)
    f0 = edge_faces[:, 0]
    f1 = edge_faces[:, 1]
    is_interior = f1 >= 0
    is_sil = np.where(
        is_interior,
        front_face[f0] != front_face[np.maximum(f1, 0)],
        front_face[f0],
    )
    if not np.any(is_sil):
        return np.empty(0, dtype=np.int32)
    cand = np.unique(edges[is_sil].ravel())
    px = np.rint(proj_xy[cand, 0] - 0.5).astype(np.int32)
    py = np.rint(proj_xy[cand, 1] - 0.5).astype(np.int32)
    in_bounds = (px >= 2) & (px < width - 2) & (py >= 2) & (py < height - 2)
    cand = cand[in_bounds]
    px = px[in_bounds]
    py = py[in_bounds]
    if len(cand) == 0:
        return np.empty(0, dtype=np.int32)

    # Outer contour requirement: must be near a background pixel AND near a foreground pixel.
    touches_bg = np.zeros(len(cand), dtype=bool)
    touches_fg = np.zeros(len(cand), dtype=bool)
    z_max_fg = np.full(len(cand), -np.inf, dtype=np.float64)
    hit_self = np.zeros(len(cand), dtype=bool)
    for dy in (-2, -1, 0, 1, 2):
        for dx in (-2, -1, 0, 1, 2):
            m_nb = mask_img[py + dy, px + dx]
            touches_bg |= ~m_nb
            touches_fg |= m_nb
            d_nb = depth_img[py + dy, px + dx]
            z_max_fg = np.where(m_nb & (d_nb > z_max_fg), d_nb, z_max_fg)
            if abs(dx) <= 1 and abs(dy) <= 1:
                t_nb = tri_img[py + dy, px + dx]
                valid_t = t_nb >= 0
                if np.any(valid_t):
                    tv = triangles[np.maximum(t_nb, 0)]
                    hit_self |= valid_t & (
                        (tv[:, 0] == cand) | (tv[:, 1] == cand) | (tv[:, 2] == cand)
                    )

    # Grazing limbs curve away rapidly in Z: allow generous depth band against local max fg depth.
    z_tol = max(35.0, 14.0 * float(pitch_mm_per_px))
    vis = touches_bg & touches_fg & (hit_self | (proj_z[cand] <= z_max_fg + z_tol))
    return cand[vis].astype(np.int32)


# ---------------------------------------------------------------------------
# Target View Observations & Physical Barriers
# ---------------------------------------------------------------------------

@dataclass
class ClayViewObservation:
    """Calibrated target observation for one camera view."""

    camera: PortraitCamera
    target_clay: np.ndarray                         # (H, W) float64 linear clay luminance
    target_mask: np.ndarray                         # (H, W) bool foreground mask
    exclude_mask: Optional[np.ndarray] = None       # (H, W) bool pixels excluded from dense clay
    aperture_masks: Dict[str, np.ndarray] = field(default_factory=dict)
    landmarks_2d: Dict[int, Tuple[float, float, float]] = field(default_factory=dict)
    # landmarks_2d maps vertex_id -> (px_x, px_y, sigma_px)
    weight: float = 1.0

    def resized(self, target_size: int) -> "ClayViewObservation":
        """Downsample observation cleanly for coarse-to-fine pyramid levels."""
        cur_h, cur_w = self.target_clay.shape
        if cur_h == target_size and cur_w == target_size:
            return self
        scale = float(target_size) / float(cur_h)
        sigma = max(0.5 / max(scale, 1e-6), 0.5) if scale < 1.0 else 0.0
        blurred = gaussian_filter(self.target_clay, sigma=sigma) if sigma > 0.0 else self.target_clay
        # Sample at pixel centers of resized grid.
        ys = np.clip((np.arange(target_size) + 0.5) / scale - 0.5, 0.0, cur_h - 1.0)
        xs = np.clip((np.arange(target_size) + 0.5) / scale - 0.5, 0.0, cur_w - 1.0)
        clay_r = _bilinear_sample_grid(blurred, xs, ys)
        mask_r = _bilinear_sample_grid(self.target_mask.astype(np.float64), xs, ys) >= 0.5
        excl_r = (
            _bilinear_sample_grid(self.exclude_mask.astype(np.float64), xs, ys) >= 0.25
            if self.exclude_mask is not None
            else None
        )
        ap_r = {
            k: (_bilinear_sample_grid(m.astype(np.float64), xs, ys) >= 0.5)
            for k, m in self.aperture_masks.items()
        }
        lm_r = {
            vid: (xy[0] * scale, xy[1] * scale, max(xy[2] * scale, 0.5))
            for vid, xy in self.landmarks_2d.items()
        }
        return ClayViewObservation(
            camera=self.camera.resized(target_size, target_size),
            target_clay=clay_r,
            target_mask=mask_r,
            exclude_mask=excl_r,
            aperture_masks=ap_r,
            landmarks_2d=lm_r,
            weight=self.weight,
        )


def _bilinear_sample_grid(img: np.ndarray, xs: np.ndarray, ys: np.ndarray) -> np.ndarray:
    h, w = img.shape
    x0 = np.floor(xs).astype(np.int32)
    y0 = np.floor(ys).astype(np.int32)
    x1 = np.minimum(x0 + 1, w - 1)
    y1 = np.minimum(y0 + 1, h - 1)
    fx = (xs - x0)[None, :]
    fy = (ys - y0)[:, None]
    i00 = img[np.ix_(y0, x0)]
    i10 = img[np.ix_(y0, x1)]
    i01 = img[np.ix_(y1, x0)]
    i11 = img[np.ix_(y1, x1)]
    return (1.0 - fy) * ((1.0 - fx) * i00 + fx * i10) + fy * ((1.0 - fx) * i01 + fx * i11)


def _bilinear_sample_points(img: np.ndarray, px: np.ndarray, py: np.ndarray) -> np.ndarray:
    """Bilinear sample at screen coords `(px, py)` (pixel centers at `ix + 0.5, iy + 0.5`)."""
    h, w = img.shape
    cx = np.clip(px - 0.5, 0.0, float(w - 1))
    cy = np.clip(py - 0.5, 0.0, float(h - 1))
    x0 = np.floor(cx).astype(np.int32)
    y0 = np.floor(cy).astype(np.int32)
    x1 = np.minimum(x0 + 1, w - 1)
    y1 = np.minimum(y0 + 1, h - 1)
    fx = cx - x0
    fy = cy - y0
    return (
        (1.0 - fy) * ((1.0 - fx) * img[y0, x0] + fx * img[y0, x1])
        + fy * ((1.0 - fx) * img[y1, x0] + fx * img[y1, x1])
    )


@dataclass(frozen=True)
class EyeGlobeSpec:
    """Eye globe specification for >= 0.14 mm lid clearance (human or creature)."""

    center_mm: Tuple[float, float, float]
    lid_vertex_ids: np.ndarray
    globe_radius_mm: float = LOFT_GLOBE_RADIUS_MM
    cap_z_mm: float = LOFT_CAP_Z_MM
    cornea_radius_mm: float = LOFT_CORNEA_RADIUS_MM
    cap_r2_mm2: float = LOFT_CAP_R2_MM2
    min_clearance_mm: float = DEFAULT_EYE_CLEARANCE_MM
    spherical_only: bool = False  # True for non-human creatures with arbitrary eye orientation


@dataclass(frozen=True)
class AnatomicalBarriers:
    """Optional anatomical safety barriers (generalizable to any head or creature)."""

    eye_globes: Tuple[EyeGlobeSpec, ...] = ()
    nostril_pairs: Optional[np.ndarray] = None  # (P, 2) int32 opposing rim vertex pairs
    nostril_min_ratio: float = 0.50
    nostril_min_abs_mm: float = 1.5
    upper_lip_ids: Optional[np.ndarray] = None
    lower_lip_ids: Optional[np.ndarray] = None
    min_area_ratio: float = 0.02


def count_flipped_triangles(
    vertices: np.ndarray,
    mesh: SubdivisionMesh,
    min_area_ratio: float = 0.02,
) -> Tuple[int, float]:
    """Check triangle orientation relative to rest surface; returns `(n_flipped, min_ratio)`."""
    fc = face_cross_products(vertices, mesh.refined_triangles)
    ratio = np.einsum("ij,ij->i", fc, mesh.rest_face_normal) / mesh.rest_face_area2
    return int(np.sum(ratio <= min_area_ratio)), float(np.min(ratio))


def compute_eye_clearances(
    vertices: np.ndarray,
    eye_globes: Sequence[EyeGlobeSpec],
) -> Tuple[float, List[Tuple[np.ndarray, np.ndarray, np.ndarray, float]]]:
    """Evaluate exact Loft lid/eye clearances in mm.

    Returns `(global_min_clearance_mm, details)` where each detail entry is
    `(active_vids, clearances_mm, outward_dirs, min_req_mm)`.
    """
    if not eye_globes:
        return float("inf"), []
    min_clr = float("inf")
    details: List[Tuple[np.ndarray, np.ndarray, np.ndarray, float]] = []
    for spec in eye_globes:
        vids = np.asarray(spec.lid_vertex_ids, dtype=np.int32)
        if len(vids) == 0:
            continue
        c = np.asarray(spec.center_mm, dtype=np.float64)
        q = vertices[vids] - c[None, :]
        if spec.spherical_only:
            dist = np.linalg.norm(q, axis=1)
            clr = dist - spec.globe_radius_mm
            out_dir = q / np.maximum(dist[:, None], 1e-9)
            active = vids
        else:
            r2 = q[:, 0] ** 2 + q[:, 1] ** 2
            near = r2 < spec.cap_r2_mm2
            if not np.any(near):
                continue
            active = vids[near]
            qn = q[near]
            r2n = r2[near]
            front = np.maximum(
                np.sqrt(np.maximum(0.0, spec.globe_radius_mm ** 2 - r2n)),
                spec.cap_z_mm + np.sqrt(np.maximum(0.0, spec.cornea_radius_mm ** 2 - r2n)),
            )
            clr = qn[:, 2] - front
            out_dir = np.zeros_like(qn)
            out_dir[:, 2] = 1.0
        cur_min = float(np.min(clr))
        min_clr = min(min_clr, cur_min)
        details.append((active, clr, out_dir, float(spec.min_clearance_mm)))
    return min_clr, details


def compute_nostril_openings(
    vertices: np.ndarray,
    rest_vertices: np.ndarray,
    barriers: AnatomicalBarriers,
) -> Tuple[float, float, Optional[np.ndarray], Optional[np.ndarray]]:
    """Evaluate nostril pair distances and required floors."""
    if barriers.nostril_pairs is None or len(barriers.nostril_pairs) == 0:
        return float("inf"), 0.0, None, None
    pairs = np.asarray(barriers.nostril_pairs, dtype=np.int32)
    d_rest = np.linalg.norm(rest_vertices[pairs[:, 0]] - rest_vertices[pairs[:, 1]], axis=1)
    d_cur = np.linalg.norm(vertices[pairs[:, 0]] - vertices[pairs[:, 1]], axis=1)
    floor = np.minimum(barriers.nostril_min_abs_mm, barriers.nostril_min_ratio * d_rest)
    margin = d_cur - floor
    return float(np.min(d_cur)), float(np.min(margin)), d_cur, floor


# ---------------------------------------------------------------------------
# Exact Differentiable Multi-View Residual Operator (Matrix-Free J*v & J^T*u)
# ---------------------------------------------------------------------------

@dataclass
class _ViewLinearization:
    """Cached per-view linearization data for exact symmetric J*v and J^T*u."""

    tri_hits: np.ndarray         # (K, 3) vertex indices of active clay pixels
    bary: np.ndarray             # (K, 3) perspective-correct barycentrics
    n_unit: np.ndarray           # (K, 3) unit shaded normal at pixel
    inv_n_len: np.ndarray        # (K,) 1 / ||w0 n0 + w1 n1 + w2 n2||
    dI_dn: np.ndarray            # (K, 3) exact dI_pred / dn
    mvs_gX: np.ndarray           # (K, 3) -(grad I_tgt @ J_proj)
    r_clay: np.ndarray           # (K,) clay residual
    w_clay: np.ndarray           # (K,) sqrt(weight) for clay residual
    # Pixel-neighbor shading gradient pairs inside active clay set
    grad_i1: np.ndarray          # (G,) index into 0..K-1
    grad_i2: np.ndarray          # (G,) index into 0..K-1
    r_grad: np.ndarray           # (G,) gradient residual
    w_grad: np.ndarray           # (G,) sqrt(weight) for gradient residual
    # Symmetric silhouette (Dir 1: model -> target SDF; Dir 2: target contour -> model)
    sil_vids: np.ndarray         # (S,) vertex indices
    sil_jX: np.ndarray           # (S, 3) scalar Jacobian d(r_sil) / dX_v
    r_sil: np.ndarray            # (S,)
    w_sil: np.ndarray            # (S,)
    # Visible 2D landmarks
    lm_vids: np.ndarray          # (L,) vertex indices
    lm_J: np.ndarray             # (L, 2, 3) projection Jacobian / sigma
    r_lm: np.ndarray             # (L, 2)
    w_lm: np.ndarray             # (L,)


@dataclass
class _BarrierLinearization:
    """Linearized soft barrier residuals (eye clearance, nostril, triangle orientation)."""

    # Point-direction barriers: r = margin - (X[vid] - ref) . dir -> dr = -dir . dX[vid]
    pt_vids: np.ndarray          # (B1,)
    pt_dirs: np.ndarray          # (B1, 3)
    pt_r: np.ndarray             # (B1,)
    pt_w: np.ndarray             # (B1,)
    # Pair separation barriers: r = target - ||X[a] - X[b]|| -> dr = -u . (dX[a] - dX[b])
    pair_a: np.ndarray           # (B2,)
    pair_b: np.ndarray           # (B2,)
    pair_u: np.ndarray           # (B2, 3)
    pair_r: np.ndarray           # (B2,)
    pair_w: np.ndarray           # (B2,)
    # Triangle area barriers: r = thresh - (g_f . n0_f) / a0_f
    tri_ids: np.ndarray          # (B3,)
    tri_r: np.ndarray            # (B3,)
    tri_w: np.ndarray            # (B3,)


def _huber_sqrt_weights(residuals: np.ndarray, sigma_fixed: float = 1e-3, k_sigma: float = 1.5) -> np.ndarray:
    """Return `sqrt(w_huber)` for fixed `delta = k_sigma * sigma_fixed` (exact MM majorizer)."""
    if len(residuals) == 0:
        return np.empty(0, dtype=np.float64)
    abs_r = np.abs(residuals)
    delta = max(k_sigma * sigma_fixed, 1e-12)
    w = np.where(abs_r <= delta, 1.0, delta / np.maximum(abs_r, 1e-12))
    return np.sqrt(w)


def _unbiased_mask_sdf(mask: np.ndarray) -> np.ndarray:
    """Subpixel-unbiased signed distance field: +0.5 on first bg px, -0.5 on last fg px, 0 on boundary."""
    d_out = distance_transform_edt(~mask)
    d_in = distance_transform_edt(mask)
    return np.maximum(0.0, d_out - 0.5) - np.maximum(0.0, d_in - 0.5)


def _precompute_target_fields(obs: ClayViewObservation) -> Dict[str, Any]:
    """Precompute target spatial gradients, eroded interior, unbiased SDF & subpixel contours."""
    img = obs.target_clay
    mask = obs.target_mask
    # Central-difference spatial gradients in px^-1 (screen x right, screen y down).
    gy, gx = np.gradient(img)
    eroded = binary_erosion(mask, iterations=2)
    sdf = _unbiased_mask_sdf(mask)
    dsdf_y, dsdf_x = np.gradient(sdf)

    # Target boundary contour pixels shifted +0.5 px outward to exact subpixel zero-crossing.
    contour_mask = mask & ~binary_erosion(mask, iterations=1)
    cy, cx = np.nonzero(contour_mask)
    gn = np.stack([dsdf_x[cy, cx], dsdf_y[cy, cx]], axis=1)
    gn_norm = np.maximum(np.linalg.norm(gn, axis=1, keepdims=True), 1e-9)
    contour_n = gn / gn_norm
    contour_xy = np.stack([cx.astype(np.float64) + 0.5, cy.astype(np.float64) + 0.5], axis=1) + 0.5 * contour_n

    apertures: List[Tuple[str, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]] = []
    for ap_name, ap_mask in obs.aperture_masks.items():
        if not np.any(ap_mask):
            continue
        ap_sdf = _unbiased_mask_sdf(ap_mask)
        ady, adx = np.gradient(ap_sdf)
        ap_rim = ap_mask & ~binary_erosion(ap_mask, iterations=1)
        ay, ax = np.nonzero(ap_rim)
        agn = np.stack([adx[ay, ax], ady[ay, ax]], axis=1)
        agn = agn / np.maximum(np.linalg.norm(agn, axis=1, keepdims=True), 1e-9)
        ap_xy = np.stack([ax.astype(np.float64) + 0.5, ay.astype(np.float64) + 0.5], axis=1) + 0.5 * agn
        apertures.append((ap_name, ap_sdf, adx, ady, ap_xy, agn))

    return {
        "gx": gx,
        "gy": gy,
        "eroded": eroded,
        "sdf": sdf,
        "dsdf_x": dsdf_x,
        "dsdf_y": dsdf_y,
        "contour_xy": contour_xy,
        "contour_n": contour_n,
        "apertures": apertures,
    }


@dataclass
class SolverWeights:
    """Dimensionless uncertainty-normalized term weights for Shape-from-Clay.

    Every residual is divided by its physical uncertainty sigma so all terms are O(1):
      - clay luminance  : sigma_clay = 0.015 (linear luminance)
      - clay gradient   : sigma_grad = 0.010 (linear luminance / px)
      - silhouette      : sigma_sil  = max(1.0, 0.75 * pitch_mm_per_px) mm
      - landmarks       : per-landmark sigma_px
      - laplacian       : sigma_lap_mm = 1.0 mm
      - edge rigidity   : sigma_strain = 0.05 (5% edge strain)
      - damping         : sigma_damp_mm = 10.0 mm
    """

    w_clay: float = 1.2
    w_grad: float = 0.8
    w_silhouette: float = 0.65
    w_landmark: float = 1.0
    w_laplacian: float = 0.25
    w_rigidity: float = 0.12
    w_tangent: float = 0.85
    w_damping: float = 0.04
    w_eye_barrier: float = 30.0
    w_nostril_barrier: float = 20.0
    w_tri_barrier: float = 40.0
    sigma_clay: float = 0.015
    sigma_grad: float = 0.010
    sigma_lap_mm: float = 1.0
    sigma_strain: float = 0.05
    sigma_tangent_mm: float = 0.50
    sigma_damp_mm: float = 10.0


class ClayLinearizedProblem:
    """Exact matrix-free linearized Gauss-Newton system at a fixed mesh state `X`.

    Supports exact `apply_J(dX)` and `apply_JT(u)` across all multi-view terms,
    satisfying `<J dX, u> == <dX, J^T u>` to machine precision.
    """

    def __init__(
        self,
        mesh: SubdivisionMesh,
        X: np.ndarray,
        observations: Sequence[ClayViewObservation],
        target_fields: Sequence[Dict[str, Any]],
        rig: StudioRig,
        light_params: Sequence[ClayLightParams],
        weights: SolverWeights,
        barriers: AnatomicalBarriers,
        *,
        mode: str = "cage",  # "cage", "height", "local"
        X_sub: Optional[np.ndarray] = None,
        N_sub: Optional[np.ndarray] = None,
        d_cage: Optional[np.ndarray] = None,
        h: Optional[np.ndarray] = None,
        d_local: Optional[np.ndarray] = None,
        local_active_ids: Optional[np.ndarray] = None,
        use_mvs_term: bool = True,
    ) -> None:
        self.mesh = mesh
        self.X = np.asarray(X, dtype=np.float64)
        self.T = mesh.refined_triangles
        self.weights = weights
        self.barriers = barriers
        self.mode = mode
        self.X_sub = self.X if X_sub is None else X_sub
        self.N_sub = N_sub
        self.d_cage = np.zeros_like(mesh.cage_vertices) if d_cage is None else d_cage
        self.h = np.zeros(mesh.n_ref, dtype=np.float64) if h is None else h
        self.d_local = np.zeros((mesh.n_ref, 3), dtype=np.float64) if d_local is None else d_local
        self.local_active_ids = (
            np.empty(0, dtype=np.int32)
            if local_active_ids is None
            else np.asarray(local_active_ids, dtype=np.int32)
        )
        self.use_mvs_term = bool(use_mvs_term)

        self.v_norm, self.v_norm_len, self.face_cross = compute_vertex_normals_with_norms(self.X, self.T)
        # Precompute triangle edge vectors for exact normal-derivative adjoint.
        self.e_cb = self.X[self.T[:, 2]] - self.X[self.T[:, 1]]
        self.e_ac = self.X[self.T[:, 0]] - self.X[self.T[:, 2]]
        self.e_ba = self.X[self.T[:, 1]] - self.X[self.T[:, 0]]

        # Edge-length rigidity state
        edges = mesh.refined_edges
        d_edge = self.X[edges[:, 0]] - self.X[edges[:, 1]]
        cur_len = np.maximum(np.linalg.norm(d_edge, axis=1), 1e-9)
        self.edge_u = d_edge / cur_len[:, None]
        self.edge_r = (cur_len - mesh.rest_edge_lengths) / mesh.rest_edge_lengths
        self.edge_inv_l0 = 1.0 / mesh.rest_edge_lengths

        self.rasters: List[RasterizedView] = []
        self.views: List[_ViewLinearization] = []
        self.view_stats: List[Dict[str, float]] = []

        for obs, tf, lp in zip(observations, target_fields, light_params):
            rv = rasterize_clay_view(
                self.X,
                self.T,
                obs.camera,
                rig,
                light_params=lp,
                edge_faces=mesh.edge_faces,
                edges=mesh.refined_edges,
            )
            self.rasters.append(rv)
            vl, vstat = self._build_view_lin(rv, obs, tf, rig, lp)
            self.views.append(vl)
            self.view_stats.append(vstat)

        self.barrier_lin = self._build_barrier_lin()

    def _build_view_lin(
        self,
        rv: RasterizedView,
        obs: ClayViewObservation,
        tf: Dict[str, Any],
        rig: StudioRig,
        lp: ClayLightParams,
    ) -> Tuple[_ViewLinearization, Dict[str, float]]:
        cam = obs.camera
        H, W = rv.image.shape
        ren_eroded = binary_erosion(rv.mask, iterations=1)
        valid = ren_eroded & tf["eroded"]
        if obs.exclude_mask is not None:
            valid &= ~obs.exclude_mask
        # Exclude clipped/saturated pixels from dense clay term.
        valid &= (obs.target_clay > 0.01) & (obs.target_clay < 0.99)

        ys, xs = np.nonzero(valid)
        n_pix = len(xs)
        if n_pix > 0:
            t_ids = rv.tri_id[ys, xs]
            tri_hits = self.T[t_ids]
            bary = rv.bary[ys, xs]
            n_unit = rv.normal_map[ys, xs]
            inv_n_len = 1.0 / np.maximum(rv.raw_normal_len[ys, xs], 1e-12)

            p_world = (
                bary[:, 0:1] * self.X[tri_hits[:, 0]]
                + bary[:, 1:2] * self.X[tri_hits[:, 1]]
                + bary[:, 2:3] * self.X[tri_hits[:, 2]]
            )
            lum, dI_dn, key_ndotl = shade_clay_luminance(
                n_unit, rig, lp, positions=p_world if lp.use_area_key else None
            )

            # Downweight grazing pixels (cos_v^2) & uncertain shadow terminator pixels.
            v_dir = unit_vectors(cam.eye_mm[None, :] - p_world)
            cos_v = np.maximum(0.0, np.einsum("ij,ij->i", n_unit, v_dir))
            # Smoothly mask out uncertain shadow terminator |key_ndotl| < 0.03 for directional key.
            term_ok = np.ones(len(key_ndotl), dtype=bool) if lp.use_area_key else (np.abs(key_ndotl) >= 0.03)
            keep = (cos_v > 0.15) & term_ok

            ys = ys[keep]
            xs = xs[keep]
            tri_hits = tri_hits[keep]
            bary = bary[keep]
            n_unit = n_unit[keep]
            inv_n_len = inv_n_len[keep]
            p_world = p_world[keep]
            lum = lum[keep]
            dI_dn = dI_dn[keep]
            cos_v = cos_v[keep]
            n_pix = len(xs)

        if n_pix > 0:
            r_clay = lum - obs.target_clay[ys, xs]
            huber_s = _huber_sqrt_weights(r_clay, sigma_fixed=self.weights.sigma_clay, k_sigma=1.5)
            # Region normalization: prevent large cheek area from outvoting small regions.
            if self.mesh.region_ids is not None:
                pix_reg = self.mesh.region_ids[tri_hits[:, 0]]
                uniq_r, inv_r, cnt_r = np.unique(pix_reg, return_inverse=True, return_counts=True)
                n_reg = float(len(uniq_r))
                reg_scale = np.sqrt(1.0 / (n_reg * np.maximum(cnt_r[inv_r], 1.0)))
            else:
                reg_scale = np.full(n_pix, 1.0 / math.sqrt(float(n_pix)), dtype=np.float64)
            # Uncertainty-normalized residual weight (cos_v^2 variance weight -> cos_v on residual).
            inv_sig_clay = 1.0 / max(self.weights.sigma_clay, 1e-6)
            w_clay = math.sqrt(max(obs.weight, 0.0)) * self.weights.w_clay * inv_sig_clay * cos_v * huber_s * reg_scale

            if self.use_mvs_term:
                J_proj = cam.projection_jacobian(p_world)  # (K, 2, 3)
                # Symmetric Eulerian/Lagrangian gradient: 0.5 * (grad I_pred + grad I_target).
                ry_g, rx_g = np.gradient(rv.image)
                gx_p = 0.5 * (tf["gx"][ys, xs] + rx_g[ys, xs])
                gy_p = 0.5 * (tf["gy"][ys, xs] + ry_g[ys, xs])
                # Clamp extreme spatial gradient spikes near shadow edges.
                g_mag = np.hypot(gx_p, gy_p)
                g_cap = np.minimum(1.0, 0.30 / np.maximum(g_mag, 1e-12))
                gx_p = gx_p * g_cap
                gy_p = gy_p * g_cap
                mvs_gX = -(gx_p[:, None] * J_proj[:, 0, :] + gy_p[:, None] * J_proj[:, 1, :])
            else:
                mvs_gX = np.zeros((n_pix, 3), dtype=np.float64)

            # Build adjacent-pixel shading gradient pairs inside active set without depth jumps.
            pix_map = np.full((H, W), -1, dtype=np.int32)
            pix_map[ys, xs] = np.arange(n_pix, dtype=np.int32)
            z_p = rv.depth[ys, xs]
            g_i1_list, g_i2_list = [], []
            for dy, dx in ((0, 1), (1, 0)):
                ny = ys + dy
                nx = xs + dx
                in_b = (ny < H) & (nx < W)
                idx1 = np.flatnonzero(in_b)
                idx2 = pix_map[ny[idx1], nx[idx1]]
                ok = idx2 >= 0
                idx1 = idx1[ok]
                idx2 = idx2[ok]
                if len(idx1) > 0:
                    dz_ok = np.abs(z_p[idx2] - z_p[idx1]) < 4.0
                    g_i1_list.append(idx1[dz_ok])
                    g_i2_list.append(idx2[dz_ok])
            if g_i1_list:
                grad_i1 = np.concatenate(g_i1_list).astype(np.int32)
                grad_i2 = np.concatenate(g_i2_list).astype(np.int32)
                r_grad = (
                    (lum[grad_i2] - lum[grad_i1])
                    - (obs.target_clay[ys[grad_i2], xs[grad_i2]] - obs.target_clay[ys[grad_i1], xs[grad_i1]])
                )
                gh = _huber_sqrt_weights(r_grad, sigma_fixed=self.weights.sigma_grad, k_sigma=1.5)
                inv_sig_grad = 1.0 / max(self.weights.sigma_grad, 1e-6)
                w_grad = (
                    math.sqrt(max(obs.weight, 0.0))
                    * self.weights.w_grad
                    * inv_sig_grad
                    * gh
                    * (1.0 / math.sqrt(float(len(r_grad))))
                )
            else:
                grad_i1 = np.empty(0, dtype=np.int32)
                grad_i2 = np.empty(0, dtype=np.int32)
                r_grad = np.empty(0, dtype=np.float64)
                w_grad = np.empty(0, dtype=np.float64)
        else:
            tri_hits = np.empty((0, 3), dtype=np.int32)
            bary = np.empty((0, 3), dtype=np.float64)
            n_unit = np.empty((0, 3), dtype=np.float64)
            inv_n_len = np.empty(0, dtype=np.float64)
            dI_dn = np.empty((0, 3), dtype=np.float64)
            mvs_gX = np.empty((0, 3), dtype=np.float64)
            r_clay = np.empty(0, dtype=np.float64)
            w_clay = np.empty(0, dtype=np.float64)
            grad_i1 = np.empty(0, dtype=np.int32)
            grad_i2 = np.empty(0, dtype=np.int32)
            r_grad = np.empty(0, dtype=np.float64)
            w_grad = np.empty(0, dtype=np.float64)

        # Symmetric Silhouette Distance Transform (bias-canceled SDF difference: exactly 0 at X == X_gt!)
        sil_v_parts, sil_j_parts, sil_r_parts = [], [], []
        sv = rv.silhouette_vertices
        max_sil_search_px = max(12.0, 0.08 * float(W))
        if len(sv) > 0 and self.weights.w_silhouette > 0.0:
            ren_sdf = _unbiased_mask_sdf(rv.mask)
            s_xy = rv.projected_xy[sv]
            J_sv = cam.projection_jacobian(self.X[sv])  # (S, 2, 3)
            # Dir 1: model silhouette -> target SDF minus rendered SDF (eliminates discretization bias!)
            d1_tgt = _bilinear_sample_points(tf["sdf"], s_xy[:, 0], s_xy[:, 1])
            d1_ren = _bilinear_sample_points(ren_sdf, s_xy[:, 0], s_xy[:, 1])
            d1 = d1_tgt - d1_ren
            gx1 = _bilinear_sample_points(tf["dsdf_x"], s_xy[:, 0], s_xy[:, 1])
            gy1 = _bilinear_sample_points(tf["dsdf_y"], s_xy[:, 0], s_xy[:, 1])
            ok1 = np.abs(d1) <= max_sil_search_px
            if np.any(ok1):
                sil_v_parts.append(sv[ok1])
                sil_r_parts.append(d1[ok1])
                sil_j_parts.append(
                    gx1[ok1, None] * J_sv[ok1, 0, :] + gy1[ok1, None] * J_sv[ok1, 1, :]
                )

            # Dir 2: target contour -> rendered SDF minus target SDF (exact zero when masks match!)
            c_xy = tf["contour_xy"]
            c_n = tf["contour_n"]
            if len(c_xy) > 0:
                tree = cKDTree(s_xy)
                dists, nn = tree.query(c_xy, distance_upper_bound=max_sil_search_px)
                ok2 = np.isfinite(dists) & (nn < len(sv))
                if np.any(ok2):
                    nn_idx = nn[ok2]
                    c_ok = c_xy[ok2]
                    cn_ok = c_n[ok2]
                    r2 = (
                        _bilinear_sample_points(ren_sdf, c_ok[:, 0], c_ok[:, 1])
                        - _bilinear_sample_points(tf["sdf"], c_ok[:, 0], c_ok[:, 1])
                    )
                    # Moving silhouette vertex outward (+cn_ok) decreases ren_sdf at c_ok -> -cn_ok @ J_sv
                    j2 = -(
                        cn_ok[:, 0:1] * J_sv[nn_idx, 0, :]
                        + cn_ok[:, 1:2] * J_sv[nn_idx, 1, :]
                    )
                    sil_v_parts.append(sv[nn_idx])
                    sil_r_parts.append(r2)
                    sil_j_parts.append(j2)

        # Optional aperture distance transforms (nostril/mouth/eye openings)
        for _, ap_sdf, adx, ady, ap_xy, ap_n in tf["apertures"]:
            if len(sv) == 0 or len(ap_xy) == 0:
                continue
            s_xy = rv.projected_xy[sv]
            J_sv = cam.projection_jacobian(self.X[sv])
            tree = cKDTree(s_xy)
            dists, nn = tree.query(ap_xy, distance_upper_bound=max(8.0, 0.04 * float(W)))
            ok_ap = np.isfinite(dists) & (nn < len(sv))
            if np.any(ok_ap):
                nn_idx = nn[ok_ap]
                diff = s_xy[nn_idx] - ap_xy[ok_ap]
                r_ap = np.einsum("ij,ij->i", diff, ap_n[ok_ap])
                j_ap = ap_n[ok_ap, 0:1] * J_sv[nn_idx, 0, :] + ap_n[ok_ap, 1:2] * J_sv[nn_idx, 1, :]
                sil_v_parts.append(sv[nn_idx])
                sil_r_parts.append(r_ap)
                sil_j_parts.append(j_ap)

        if sil_v_parts:
            sil_vids = np.concatenate(sil_v_parts).astype(np.int32)
            sil_jX = np.vstack(sil_j_parts)
            r_sil = np.concatenate(sil_r_parts)
            # Uncertainty-normalized silhouette residual in mm / sigma_sil_mm.
            px_scale = cam.pivot_pitch_mm_per_px
            sigma_sil_mm = max(1.0, 0.75 * px_scale)
            r_sil_mm = r_sil * px_scale
            sil_jX_mm = sil_jX * px_scale
            sh = _huber_sqrt_weights(r_sil_mm, sigma_fixed=sigma_sil_mm, k_sigma=1.5)
            w_sil = (
                math.sqrt(max(obs.weight, 0.0))
                * (self.weights.w_silhouette / sigma_sil_mm)
                * sh
                * (1.0 / math.sqrt(float(len(r_sil_mm))))
            )
            r_sil = r_sil_mm
            sil_jX = sil_jX_mm
        else:
            sil_vids = np.empty(0, dtype=np.int32)
            sil_jX = np.empty((0, 3), dtype=np.float64)
            r_sil = np.empty(0, dtype=np.float64)
            w_sil = np.empty(0, dtype=np.float64)

        # Visible 2D Landmarks
        lm_vids_l, lm_J_l, lm_r_l = [], [], []
        if obs.landmarks_2d and self.weights.w_landmark > 0.0:
            for vid, (tx_lm, ty_lm, sig_px) in sorted(obs.landmarks_2d.items()):
                if not (0 <= vid < len(self.X)):
                    continue
                p_v = self.X[vid]
                v_dir = unit_vectors(cam.eye_mm - p_v)
                if float(np.dot(self.v_norm[vid], v_dir)) <= 0.15:
                    continue
                pred_xy = rv.projected_xy[vid]
                ix = int(round(pred_xy[0] - 0.5))
                iy = int(round(pred_xy[1] - 0.5))
                if not (0 <= ix < W and 0 <= iy < H):
                    continue
                z_buf_val = rv.depth[iy, ix]
                if not np.isfinite(z_buf_val) or rv.projected_z[vid] > z_buf_val + 6.0:
                    continue
                sig = max(float(sig_px), 0.25)
                J_l = cam.projection_jacobian(p_v[None, :])[0] / sig
                r_l = (pred_xy - np.array([tx_lm, ty_lm], dtype=np.float64)) / sig
                lm_vids_l.append(int(vid))
                lm_J_l.append(J_l)
                lm_r_l.append(r_l)

        if lm_vids_l:
            lm_vids = np.asarray(lm_vids_l, dtype=np.int32)
            lm_J = np.stack(lm_J_l, axis=0)
            r_lm = np.stack(lm_r_l, axis=0)
            r_lm_norm = np.linalg.norm(r_lm, axis=1)
            lh = _huber_sqrt_weights(r_lm_norm, sigma_fixed=1.0, k_sigma=1.5)
            w_lm = (
                math.sqrt(max(obs.weight, 0.0))
                * self.weights.w_landmark
                * lh
                * (1.0 / math.sqrt(float(len(lm_vids))))
            )
        else:
            lm_vids = np.empty(0, dtype=np.int32)
            lm_J = np.empty((0, 2, 3), dtype=np.float64)
            r_lm = np.empty((0, 2), dtype=np.float64)
            w_lm = np.empty(0, dtype=np.float64)

        clay_rms = float(np.sqrt(np.mean(r_clay * r_clay))) if len(r_clay) > 0 else 0.0
        sil_p95 = float(np.percentile(np.abs(r_sil), 95.0)) if len(r_sil) > 0 else 0.0
        vstat = {
            "view_name": obs.camera.name,
            "n_clay_pixels": float(n_pix),
            "clay_rms": clay_rms,
            "sil_p95_mm": sil_p95,
            "n_landmarks": float(len(lm_vids)),
        }
        vl = _ViewLinearization(
            tri_hits=tri_hits,
            bary=bary,
            n_unit=n_unit,
            inv_n_len=inv_n_len,
            dI_dn=dI_dn,
            mvs_gX=mvs_gX,
            r_clay=r_clay,
            w_clay=w_clay,
            grad_i1=grad_i1,
            grad_i2=grad_i2,
            r_grad=r_grad,
            w_grad=w_grad,
            sil_vids=sil_vids,
            sil_jX=sil_jX,
            r_sil=r_sil,
            w_sil=w_sil,
            lm_vids=lm_vids,
            lm_J=lm_J,
            r_lm=r_lm,
            w_lm=w_lm,
        )
        return vl, vstat

    def _build_barrier_lin(self) -> _BarrierLinearization:
        pt_v_l, pt_d_l, pt_r_l, pt_w_l = [], [], [], []
        # 1. Eye clearance soft barrier activates below req + 0.14 mm cushion.
        _, eye_details = compute_eye_clearances(self.X, self.barriers.eye_globes)
        for active_vids, clr, out_dir, min_req in eye_details:
            margin = min_req + 0.14
            viol = clr < margin
            if np.any(viol):
                pt_v_l.append(active_vids[viol])
                pt_d_l.append(out_dir[viol])
                pt_r_l.append(margin - clr[viol])
                pt_w_l.append(np.full(int(np.sum(viol)), self.weights.w_eye_barrier, dtype=np.float64))

        # 2. Lip seal vertical non-interpenetration barrier (optional).
        if self.barriers.upper_lip_ids is not None and self.barriers.lower_lip_ids is not None:
            up_ids = np.asarray(self.barriers.upper_lip_ids, dtype=np.int32)
            lo_ids = np.asarray(self.barriers.lower_lip_ids, dtype=np.int32)
            n_pair = min(len(up_ids), len(lo_ids))
            if n_pair > 0:
                up_y = self.X[up_ids[:n_pair], 1]
                lo_y = self.X[lo_ids[:n_pair], 1]
                gap = up_y - lo_y
                viol = gap < 0.0
                if np.any(viol):
                    # Push upper lip +Y, lower lip -Y
                    nv = int(np.sum(viol))
                    pt_v_l.append(up_ids[:n_pair][viol])
                    pt_d_l.append(np.tile([0.0, 1.0, 0.0], (nv, 1)))
                    pt_r_l.append(-gap[viol])
                    pt_w_l.append(np.full(nv, 8.0, dtype=np.float64))
                    pt_v_l.append(lo_ids[:n_pair][viol])
                    pt_d_l.append(np.tile([0.0, -1.0, 0.0], (nv, 1)))
                    pt_r_l.append(-gap[viol])
                    pt_w_l.append(np.full(nv, 8.0, dtype=np.float64))

        if pt_v_l:
            pt_vids = np.concatenate(pt_v_l).astype(np.int32)
            pt_dirs = np.vstack(pt_d_l)
            pt_r = np.concatenate(pt_r_l)
            pt_w = np.concatenate(pt_w_l)
        else:
            pt_vids = np.empty(0, dtype=np.int32)
            pt_dirs = np.empty((0, 3), dtype=np.float64)
            pt_r = np.empty(0, dtype=np.float64)
            pt_w = np.empty(0, dtype=np.float64)

        # 3. Nostril non-collapse soft barrier activates below 1.25 * hard floor.
        pair_a, pair_b = np.empty(0, dtype=np.int32), np.empty(0, dtype=np.int32)
        pair_u = np.empty((0, 3), dtype=np.float64)
        pair_r = np.empty(0, dtype=np.float64)
        pair_w = np.empty(0, dtype=np.float64)
        if self.barriers.nostril_pairs is not None and len(self.barriers.nostril_pairs) > 0:
            _, _, d_cur, floor = compute_nostril_openings(self.X, self.mesh.refined_rest, self.barriers)
            assert d_cur is not None and floor is not None
            soft_floor = 1.25 * floor
            viol = d_cur < soft_floor
            if np.any(viol):
                pairs = np.asarray(self.barriers.nostril_pairs, dtype=np.int32)[viol]
                diff = self.X[pairs[:, 0]] - self.X[pairs[:, 1]]
                dist = np.maximum(np.linalg.norm(diff, axis=1, keepdims=True), 1e-9)
                pair_a = pairs[:, 0]
                pair_b = pairs[:, 1]
                pair_u = diff / dist
                pair_r = soft_floor[viol] - d_cur[viol]
                pair_w = np.full(len(pair_a), self.weights.w_nostril_barrier, dtype=np.float64)

        # 4. Triangle orientation barrier activates when signed area ratio < 0.25.
        ratio = np.einsum("ij,ij->i", self.face_cross, self.mesh.rest_face_normal) / self.mesh.rest_face_area2
        t_viol = np.flatnonzero(ratio < 0.25).astype(np.int32)
        if len(t_viol) > 0:
            tri_r = 0.25 - ratio[t_viol]
            tri_w = np.full(len(t_viol), self.weights.w_tri_barrier, dtype=np.float64)
        else:
            tri_r = np.empty(0, dtype=np.float64)
            tri_w = np.empty(0, dtype=np.float64)

        return _BarrierLinearization(
            pt_vids=pt_vids,
            pt_dirs=pt_dirs,
            pt_r=pt_r,
            pt_w=pt_w,
            pair_a=pair_a,
            pair_b=pair_b,
            pair_u=pair_u,
            pair_r=pair_r,
            pair_w=pair_w,
            tri_ids=t_viol,
            tri_r=tri_r,
            tri_w=tri_w,
        )

    def _dX_from_dz(self, dz: np.ndarray) -> np.ndarray:
        if self.mode == "cage":
            return np.asarray(self.mesh.subdivision_matrix @ dz.reshape(self.mesh.n_cage, 3), dtype=np.float64)
        if self.mode == "height":
            assert self.N_sub is not None
            return self.N_sub * dz[:, None]
        # local sparse XYZ mode
        dX = np.zeros((self.mesh.n_ref, 3), dtype=np.float64)
        if len(self.local_active_ids) > 0:
            dX[self.local_active_ids] = dz.reshape(-1, 3)
        return dX

    def _dz_from_gX(self, gX: np.ndarray) -> np.ndarray:
        if self.mode == "cage":
            return np.asarray(self.mesh.subdivision_matrix.T @ gX, dtype=np.float64).ravel()
        if self.mode == "height":
            assert self.N_sub is not None
            return np.einsum("ij,ij->i", self.N_sub, gX)
        if len(self.local_active_ids) > 0:
            return gX[self.local_active_ids].ravel()
        return np.empty(0, dtype=np.float64)

    def _propagate_dX_to_dnorm(self, dX: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        """Exact forward derivative `dX -> (d_face_cross, d_vertex_normal)`."""
        T = self.T
        dg = (
            np.cross(self.e_cb, dX[T[:, 0]])
            + np.cross(self.e_ac, dX[T[:, 1]])
            + np.cross(self.e_ba, dX[T[:, 2]])
        )
        dS = np.zeros_like(dX)
        for col in range(3):
            _scatter_add_3_inplace(dS, T[:, col], dg)
        proj = np.einsum("ij,ij->i", self.v_norm, dS)
        dn = (dS - proj[:, None] * self.v_norm) / self.v_norm_len[:, None]
        return dg, dn

    def _pullback_gnorm_to_gX(self, g_vnorm: np.ndarray, g_face_cross: Optional[np.ndarray] = None) -> np.ndarray:
        """Exact adjoint of `_propagate_dX_to_dnorm`: `(g_vnorm, g_face_cross) -> gX`."""
        T = self.T
        proj = np.einsum("ij,ij->i", self.v_norm, g_vnorm)
        w_v = (g_vnorm - proj[:, None] * self.v_norm) / self.v_norm_len[:, None]
        w_f = w_v[T[:, 0]] + w_v[T[:, 1]] + w_v[T[:, 2]]
        if g_face_cross is not None:
            w_f = w_f + g_face_cross
        gX = np.zeros_like(self.X)
        _scatter_add_3_inplace(gX, T[:, 0], np.cross(w_f, self.e_cb))
        _scatter_add_3_inplace(gX, T[:, 1], np.cross(w_f, self.e_ac))
        _scatter_add_3_inplace(gX, T[:, 2], np.cross(w_f, self.e_ba))
        return gX

    def weighted_residual_vector(self) -> np.ndarray:
        """Return concatenated weighted residual vector `W^{1/2} r`."""
        parts: List[np.ndarray] = []
        for vl in self.views:
            if len(vl.r_clay) > 0:
                parts.append(vl.w_clay * vl.r_clay)
            if len(vl.r_grad) > 0:
                parts.append(vl.w_grad * vl.r_grad)
            if len(vl.r_sil) > 0:
                parts.append(vl.w_sil * vl.r_sil)
            if len(vl.r_lm) > 0:
                parts.append((vl.w_lm[:, None] * vl.r_lm).ravel())

        # Regularization residuals (uncertainty-normalized)
        if self.weights.w_laplacian > 0.0:
            s_lap = self.weights.w_laplacian / max(self.weights.sigma_lap_mm, 1e-6)
            if self.mode == "cage":
                r_lap = self.mesh.laplacian_cage @ self.d_cage
                parts.append((s_lap / math.sqrt(float(self.mesh.n_cage))) * r_lap.ravel())
            elif self.mode == "height":
                r_lap = self.mesh.laplacian_ref @ self.h
                parts.append((s_lap / math.sqrt(float(self.mesh.n_ref))) * r_lap.ravel())
            else:
                r_lap = self.mesh.laplacian_ref @ self.d_local
                parts.append((s_lap / math.sqrt(float(self.mesh.n_ref))) * r_lap.ravel())

        if self.weights.w_rigidity > 0.0:
            s_rig = self.weights.w_rigidity / max(self.weights.sigma_strain, 1e-6)
            parts.append((s_rig / math.sqrt(float(len(self.edge_r)))) * self.edge_r)

        if self.weights.w_tangent > 0.0 and self.mode == "cage":
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            cn = self.mesh.cage_rest_normals
            dc_n = np.einsum("ij,ij->i", self.d_cage, cn)[:, None] * cn
            dc_tan = self.d_cage - dc_n
            parts.append((s_tan / math.sqrt(float(self.mesh.n_cage))) * dc_tan.ravel())
        elif self.weights.w_tangent > 0.0 and self.mode == "local" and len(self.local_active_ids) > 0:
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            rn = self.v_norm[self.local_active_ids]
            dl_a = self.d_local[self.local_active_ids]
            dl_tan = dl_a - np.einsum("ij,ij->i", dl_a, rn)[:, None] * rn
            parts.append((s_tan / math.sqrt(float(len(self.local_active_ids)))) * dl_tan.ravel())

        if self.weights.w_damping > 0.0:
            s_dmp = self.weights.w_damping / max(self.weights.sigma_damp_mm, 1e-6)
            if self.mode == "cage":
                parts.append((s_dmp / math.sqrt(float(self.mesh.n_cage))) * self.d_cage.ravel())
            elif self.mode == "height":
                parts.append((s_dmp / math.sqrt(float(self.mesh.n_ref))) * self.h.ravel())
            elif len(self.local_active_ids) > 0:
                parts.append(
                    (s_dmp / math.sqrt(float(len(self.local_active_ids))))
                    * self.d_local[self.local_active_ids].ravel()
                )

        # Soft barriers
        bl = self.barrier_lin
        if len(bl.pt_r) > 0:
            parts.append(bl.pt_w * bl.pt_r)
        if len(bl.pair_r) > 0:
            parts.append(bl.pair_w * bl.pair_r)
        if len(bl.tri_r) > 0:
            parts.append(bl.tri_w * bl.tri_r)

        return np.concatenate(parts) if parts else np.empty(0, dtype=np.float64)

    def total_cost(self) -> float:
        r = self.weighted_residual_vector()
        return 0.5 * float(np.dot(r, r))

    def apply_J(self, dz: np.ndarray) -> np.ndarray:
        """Exact matrix-free forward Jacobian product `W^{1/2} J dz`."""
        dX = self._dX_from_dz(dz)
        dg_f, dn_v = self._propagate_dX_to_dnorm(dX)

        parts: List[np.ndarray] = []
        for vl in self.views:
            if len(vl.r_clay) > 0:
                th = vl.tri_hits
                b = vl.bary
                dn_raw = (
                    b[:, 0:1] * dn_v[th[:, 0]]
                    + b[:, 1:2] * dn_v[th[:, 1]]
                    + b[:, 2:3] * dn_v[th[:, 2]]
                )
                proj = np.einsum("ij,ij->i", vl.n_unit, dn_raw)
                dn_pix = (dn_raw - proj[:, None] * vl.n_unit) * vl.inv_n_len[:, None]
                dp_pix = (
                    b[:, 0:1] * dX[th[:, 0]]
                    + b[:, 1:2] * dX[th[:, 1]]
                    + b[:, 2:3] * dX[th[:, 2]]
                )
                dr_clay = np.einsum("ij,ij->i", vl.dI_dn, dn_pix) + np.einsum("ij,ij->i", vl.mvs_gX, dp_pix)
                parts.append(vl.w_clay * dr_clay)
                if len(vl.r_grad) > 0:
                    parts.append(vl.w_grad * (dr_clay[vl.grad_i2] - dr_clay[vl.grad_i1]))
            elif len(vl.r_grad) > 0:
                parts.append(np.zeros(len(vl.r_grad), dtype=np.float64))

            if len(vl.r_sil) > 0:
                parts.append(vl.w_sil * np.einsum("ij,ij->i", vl.sil_jX, dX[vl.sil_vids]))
            if len(vl.r_lm) > 0:
                dr_lm = np.einsum("ijk,ik->ij", vl.lm_J, dX[vl.lm_vids])
                parts.append((vl.w_lm[:, None] * dr_lm).ravel())

        if self.weights.w_laplacian > 0.0:
            s_lap = self.weights.w_laplacian / max(self.weights.sigma_lap_mm, 1e-6)
            if self.mode == "cage":
                dl = self.mesh.laplacian_cage @ dz.reshape(self.mesh.n_cage, 3)
                parts.append((s_lap / math.sqrt(float(self.mesh.n_cage))) * dl.ravel())
            elif self.mode == "height":
                dl = self.mesh.laplacian_ref @ dz
                parts.append((s_lap / math.sqrt(float(self.mesh.n_ref))) * dl.ravel())
            else:
                dl = self.mesh.laplacian_ref @ dX
                parts.append((s_lap / math.sqrt(float(self.mesh.n_ref))) * dl.ravel())

        if self.weights.w_rigidity > 0.0:
            s_rig = self.weights.w_rigidity / max(self.weights.sigma_strain, 1e-6)
            e = self.mesh.refined_edges
            dr_rig = np.einsum("ij,ij->i", self.edge_u, dX[e[:, 0]] - dX[e[:, 1]]) * self.edge_inv_l0
            parts.append((s_rig / math.sqrt(float(len(self.edge_r)))) * dr_rig)

        if self.weights.w_tangent > 0.0 and self.mode == "cage":
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            cn = self.mesh.cage_rest_normals
            dz3 = dz.reshape(self.mesh.n_cage, 3)
            dz_tan = dz3 - np.einsum("ij,ij->i", dz3, cn)[:, None] * cn
            parts.append((s_tan / math.sqrt(float(self.mesh.n_cage))) * dz_tan.ravel())
        elif self.weights.w_tangent > 0.0 and self.mode == "local" and len(self.local_active_ids) > 0:
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            rn = self.v_norm[self.local_active_ids]
            dz3 = dz.reshape(len(self.local_active_ids), 3)
            dz_tan = dz3 - np.einsum("ij,ij->i", dz3, rn)[:, None] * rn
            parts.append((s_tan / math.sqrt(float(len(self.local_active_ids)))) * dz_tan.ravel())

        if self.weights.w_damping > 0.0:
            s_dmp = self.weights.w_damping / max(self.weights.sigma_damp_mm, 1e-6)
            if self.mode == "cage":
                parts.append((s_dmp / math.sqrt(float(self.mesh.n_cage))) * dz)
            elif self.mode == "height":
                parts.append((s_dmp / math.sqrt(float(self.mesh.n_ref))) * dz)
            elif len(self.local_active_ids) > 0:
                parts.append((s_dmp / math.sqrt(float(len(self.local_active_ids)))) * dz)

        bl = self.barrier_lin
        if len(bl.pt_r) > 0:
            parts.append(-bl.pt_w * np.einsum("ij,ij->i", bl.pt_dirs, dX[bl.pt_vids]))
        if len(bl.pair_r) > 0:
            parts.append(-bl.pair_w * np.einsum("ij,ij->i", bl.pair_u, dX[bl.pair_a] - dX[bl.pair_b]))
        if len(bl.tri_r) > 0:
            ti = bl.tri_ids
            dr_tri = -np.einsum("ij,ij->i", dg_f[ti], self.mesh.rest_face_normal[ti]) / self.mesh.rest_face_area2[ti]
            parts.append(bl.tri_w * dr_tri)

        return np.concatenate(parts) if parts else np.empty(0, dtype=np.float64)

    def apply_JT(self, u: np.ndarray) -> np.ndarray:
        """Exact matrix-free adjoint product `(W^{1/2} J)^T u`."""
        gX = np.zeros_like(self.X)
        g_vnorm = np.zeros_like(self.X)
        g_fc: Optional[np.ndarray] = None
        off = 0

        for vl in self.views:
            n_c = len(vl.r_clay)
            n_g = len(vl.r_grad)
            if n_c > 0:
                u_clay = vl.w_clay * u[off : off + n_c]
                off += n_c
                if n_g > 0:
                    u_grad = vl.w_grad * u[off : off + n_g]
                    off += n_g
                    # Combine gradient adjoint directly into per-pixel u_clay using fast bincount!
                    u_clay = (
                        u_clay
                        + np.bincount(vl.grad_i2, weights=u_grad, minlength=n_c)
                        - np.bincount(vl.grad_i1, weights=u_grad, minlength=n_c)
                    )

                th = vl.tri_hits
                b = vl.bary
                # Adjoint of shading normal derivative
                g_npix = u_clay[:, None] * vl.dI_dn
                proj = np.einsum("ij,ij->i", vl.n_unit, g_npix)
                g_nraw = (g_npix - proj[:, None] * vl.n_unit) * vl.inv_n_len[:, None]
                for col in range(3):
                    _scatter_add_3_inplace(g_vnorm, th[:, col], b[:, col : col + 1] * g_nraw)
                # Adjoint of MVS spatial correspondence term
                g_p = u_clay[:, None] * vl.mvs_gX
                for col in range(3):
                    _scatter_add_3_inplace(gX, th[:, col], b[:, col : col + 1] * g_p)
            elif n_g > 0:
                off += n_g

            n_s = len(vl.r_sil)
            if n_s > 0:
                u_sil = vl.w_sil * u[off : off + n_s]
                off += n_s
                _scatter_add_3_inplace(gX, vl.sil_vids, u_sil[:, None] * vl.sil_jX)

            n_l = len(vl.r_lm)
            if n_l > 0:
                u_lm = (vl.w_lm[:, None] * u[off : off + 2 * n_l].reshape(n_l, 2))
                off += 2 * n_l
                _scatter_add_3_inplace(gX, vl.lm_vids, np.einsum("ij,ijk->ik", u_lm, vl.lm_J))

        # Direct z-space regularizer adjoint accumulated separately
        g_z_direct = np.zeros(self.n_vars, dtype=np.float64)
        if self.weights.w_laplacian > 0.0:
            s_lap = self.weights.w_laplacian / max(self.weights.sigma_lap_mm, 1e-6)
            if self.mode == "cage":
                n_lp = 3 * self.mesh.n_cage
                scale = s_lap / math.sqrt(float(self.mesh.n_cage))
                u_lp = u[off : off + n_lp].reshape(self.mesh.n_cage, 3)
                off += n_lp
                g_z_direct += scale * (self.mesh.laplacian_cage.T @ u_lp).ravel()
            elif self.mode == "height":
                n_lp = self.mesh.n_ref
                scale = s_lap / math.sqrt(float(self.mesh.n_ref))
                u_lp = u[off : off + n_lp]
                off += n_lp
                g_z_direct += scale * (self.mesh.laplacian_ref.T @ u_lp)
            else:
                n_lp = 3 * self.mesh.n_ref
                scale = s_lap / math.sqrt(float(self.mesh.n_ref))
                u_lp = u[off : off + n_lp].reshape(self.mesh.n_ref, 3)
                off += n_lp
                gX += scale * (self.mesh.laplacian_ref.T @ u_lp)

        if self.weights.w_rigidity > 0.0:
            n_e = len(self.edge_r)
            s_rig = self.weights.w_rigidity / max(self.weights.sigma_strain, 1e-6)
            scale = s_rig / math.sqrt(float(n_e))
            u_rig = (scale * self.edge_inv_l0 * u[off : off + n_e])[:, None] * self.edge_u
            off += n_e
            e = self.mesh.refined_edges
            _scatter_add_3_inplace(gX, e[:, 0], u_rig)
            _scatter_add_3_inplace(gX, e[:, 1], -u_rig)

        if self.weights.w_tangent > 0.0 and self.mode == "cage":
            n_t = 3 * self.mesh.n_cage
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            scale = s_tan / math.sqrt(float(self.mesh.n_cage))
            cn = self.mesh.cage_rest_normals
            u_tan = u[off : off + n_t].reshape(self.mesh.n_cage, 3)
            off += n_t
            # Projection onto tangent plane (I - n n^T) is self-adjoint!
            g_tan = u_tan - np.einsum("ij,ij->i", u_tan, cn)[:, None] * cn
            g_z_direct += (scale * g_tan).ravel()
        elif self.weights.w_tangent > 0.0 and self.mode == "local" and len(self.local_active_ids) > 0:
            n_t = 3 * len(self.local_active_ids)
            s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
            scale = s_tan / math.sqrt(float(len(self.local_active_ids)))
            rn = self.v_norm[self.local_active_ids]
            u_tan = u[off : off + n_t].reshape(len(self.local_active_ids), 3)
            off += n_t
            g_tan = u_tan - np.einsum("ij,ij->i", u_tan, rn)[:, None] * rn
            g_z_direct += (scale * g_tan).ravel()

        if self.weights.w_damping > 0.0:
            s_dmp = self.weights.w_damping / max(self.weights.sigma_damp_mm, 1e-6)
            if self.mode == "cage":
                n_d = 3 * self.mesh.n_cage
                g_z_direct += (s_dmp / math.sqrt(float(self.mesh.n_cage))) * u[off : off + n_d]
                off += n_d
            elif self.mode == "height":
                n_d = self.mesh.n_ref
                g_z_direct += (s_dmp / math.sqrt(float(self.mesh.n_ref))) * u[off : off + n_d]
                off += n_d
            elif len(self.local_active_ids) > 0:
                n_d = 3 * len(self.local_active_ids)
                g_z_direct += (s_dmp / math.sqrt(float(len(self.local_active_ids)))) * u[off : off + n_d]
                off += n_d

        bl = self.barrier_lin
        if len(bl.pt_r) > 0:
            u_pt = -bl.pt_w * u[off : off + len(bl.pt_r)]
            off += len(bl.pt_r)
            _scatter_add_3_inplace(gX, bl.pt_vids, u_pt[:, None] * bl.pt_dirs)
        if len(bl.pair_r) > 0:
            u_pr = -bl.pair_w * u[off : off + len(bl.pair_r)]
            off += len(bl.pair_r)
            vec = u_pr[:, None] * bl.pair_u
            _scatter_add_3_inplace(gX, bl.pair_a, vec)
            _scatter_add_3_inplace(gX, bl.pair_b, -vec)
        if len(bl.tri_r) > 0:
            u_tr = -bl.tri_w * u[off : off + len(bl.tri_r)]
            off += len(bl.tri_r)
            g_fc = np.zeros_like(self.face_cross)
            ti = bl.tri_ids
            g_fc[ti] = (u_tr / self.mesh.rest_face_area2[ti])[:, None] * self.mesh.rest_face_normal[ti]

        gX += self._pullback_gnorm_to_gX(g_vnorm, g_fc)
        return g_z_direct + self._dz_from_gX(gX)

    @property
    def n_vars(self) -> int:
        if self.mode == "cage":
            return 3 * self.mesh.n_cage
        if self.mode == "height":
            return self.mesh.n_ref
        return 3 * len(self.local_active_ids)

    def raw_diag_estimate(self) -> np.ndarray:
        """Cheap positive Jacobi diagonal approximation of `J^T W J` (without LM mu)."""
        dX_diag = np.zeros((self.mesh.n_ref, 3), dtype=np.float64)
        for vl in self.views:
            if len(vl.r_clay) > 0:
                w2 = vl.w_clay * vl.w_clay
                n_scale = np.sum(vl.dI_dn * vl.dI_dn, axis=1) * (vl.inv_n_len ** 2) * 0.25
                mvs2 = vl.mvs_gX * vl.mvs_gX
                per_p = w2[:, None] * (mvs2 + n_scale[:, None])
                th = vl.tri_hits
                b2 = vl.bary * vl.bary
                for col in range(3):
                    _scatter_add_3_inplace(dX_diag, th[:, col], b2[:, col : col + 1] * per_p)
            if len(vl.r_sil) > 0:
                _scatter_add_3_inplace(dX_diag, vl.sil_vids, (vl.w_sil ** 2)[:, None] * (vl.sil_jX ** 2))
            if len(vl.r_lm) > 0:
                _scatter_add_3_inplace(
                    dX_diag,
                    vl.lm_vids,
                    (vl.w_lm ** 2)[:, None] * np.sum(vl.lm_J ** 2, axis=1),
                )

        if self.weights.w_rigidity > 0.0:
            s_rig = self.weights.w_rigidity / max(self.weights.sigma_strain, 1e-6)
            s2 = (s_rig ** 2) / float(len(self.edge_r))
            e = self.mesh.refined_edges
            val = (s2 * (self.edge_inv_l0 ** 2))[:, None] * (self.edge_u ** 2)
            _scatter_add_3_inplace(dX_diag, e[:, 0], val)
            _scatter_add_3_inplace(dX_diag, e[:, 1], val)

        s_lap = self.weights.w_laplacian / max(self.weights.sigma_lap_mm, 1e-6)
        if self.mode == "cage":
            S2 = self.mesh.subdivision_matrix.multiply(self.mesh.subdivision_matrix)
            diag_z = np.asarray(S2.T @ dX_diag, dtype=np.float64)
            if self.weights.w_laplacian > 0.0:
                L2 = self.mesh.laplacian_cage.multiply(self.mesh.laplacian_cage)
                lp_d = np.asarray(L2.sum(axis=0)).ravel()
                diag_z += ((s_lap ** 2) / float(self.mesh.n_cage)) * lp_d[:, None]
            if self.weights.w_tangent > 0.0:
                s_tan = self.weights.w_tangent / max(self.weights.sigma_tangent_mm, 1e-6)
                cn = self.mesh.cage_rest_normals
                diag_z += ((s_tan ** 2) / float(self.mesh.n_cage)) * (1.0 - cn * cn)
            diag_z = diag_z.ravel()
        elif self.mode == "height":
            assert self.N_sub is not None
            diag_z = np.einsum("ij,ij->i", self.N_sub * self.N_sub, dX_diag)
            if self.weights.w_laplacian > 0.0:
                L2 = self.mesh.laplacian_ref.multiply(self.mesh.laplacian_ref)
                diag_z += ((s_lap ** 2) / float(self.mesh.n_ref)) * np.asarray(L2.sum(axis=0)).ravel()
        else:
            diag_z = dX_diag[self.local_active_ids].ravel() if len(self.local_active_ids) > 0 else np.empty(0)
            if len(diag_z) > 0 and self.weights.w_laplacian > 0.0:
                diag_z += (s_lap ** 2) / float(self.mesh.n_ref)
        return diag_z

    def diag_preconditioner(self, lm_mu: float) -> np.ndarray:
        return 1.0 / np.maximum(self.raw_diag_estimate() + lm_mu, 1e-8)


def _solve_pcg(
    prob: ClayLinearizedProblem,
    rhs: np.ndarray,
    lm_mu: float,
    *,
    max_iters: int = 80,
    tol: float = 1e-4,
) -> Tuple[np.ndarray, int]:
    """Jacobi-preconditioned Conjugate Gradients for `(J^T W J + mu I) x = rhs`."""
    n = len(rhs)
    if n == 0:
        return np.empty(0, dtype=np.float64), 0
    rhs_norm = float(np.linalg.norm(rhs))
    if rhs_norm < 1e-14:
        return np.zeros(n, dtype=np.float64), 0

    inv_M = prob.diag_preconditioner(lm_mu)
    x = np.zeros(n, dtype=np.float64)
    r = rhs.copy()
    z = inv_M * r
    p = z.copy()
    rz = float(np.dot(r, z))
    target = tol * rhs_norm

    iters = 0
    for iters in range(1, max_iters + 1):
        Jp = prob.apply_J(p)
        Ap = prob.apply_JT(Jp) + lm_mu * p
        pAp = float(np.dot(p, Ap))
        if pAp <= 1e-18:
            break
        alpha = rz / pAp
        x += alpha * p
        r -= alpha * Ap
        if float(np.linalg.norm(r)) <= target:
            break
        z = inv_M * r
        rz_new = float(np.dot(r, z))
        beta = rz_new / max(rz, 1e-30)
        p = z + beta * p
        rz = rz_new
    return x, iters


# ---------------------------------------------------------------------------
# Alternating Bounded Per-View Lamp & Exposure Fit
# ---------------------------------------------------------------------------

def fit_bounded_view_lighting(
    raster: RasterizedView,
    obs: ClayViewObservation,
    tf: Dict[str, Any],
    rig: StudioRig,
    current: ClayLightParams,
) -> ClayLightParams:
    """Estimate bounded per-view exposure & small 3-lamp deviations around recorded rig."""
    valid = binary_erosion(raster.mask, iterations=1) & tf["eroded"]
    if obs.exclude_mask is not None:
        valid &= ~obs.exclude_mask
    valid &= (obs.target_clay > 0.02) & (obs.target_clay < 0.98)
    ys, xs = np.nonzero(valid)
    if len(xs) < 64:
        return current
    # Deterministic subsample up to 4,096 pixels for fast bounded least squares.
    if len(xs) > 4096:
        step = max(1, len(xs) // 4096)
        ys, xs = ys[::step], xs[::step]
    n_pix = raster.normal_map[ys, xs]
    tgt = obs.target_clay[ys, xs]
    p_pix = None
    if current.use_area_key:
        cam = obs.camera
        px_xy = np.stack([xs.astype(np.float64) + 0.5, ys.astype(np.float64) + 0.5], axis=1)
        rays = cam.pixel_rays(px_xy)
        z_fwd = raster.depth[ys, xs]
        denom = np.maximum(rays @ cam.forward, 1e-6)
        p_pix = cam.eye_mm[None, :] + (z_fwd / denom)[:, None] * rays

    x0 = np.array(
        [
            current.exposure,
            current.lamp_gains[0],
            current.lamp_gains[1],
            current.lamp_gains[2],
            current.lamp_az_offset_deg[0],
            current.lamp_el_offset_deg[0],
            current.lamp_az_offset_deg[1],
            current.lamp_el_offset_deg[1],
            current.lamp_az_offset_deg[2],
            current.lamp_el_offset_deg[2],
            current.ambient_scale,
        ],
        dtype=np.float64,
    )
    lb = np.array([0.82, 0.85, 0.85, 0.85, -6.0, -6.0, -6.0, -6.0, -6.0, -6.0, 0.80], dtype=np.float64)
    ub = np.array([1.22, 1.15, 1.15, 1.15, 6.0, 6.0, 6.0, 6.0, 6.0, 6.0, 1.20], dtype=np.float64)
    prior_center = np.array([1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0], dtype=np.float64)
    prior_scale = np.array([0.15, 0.12, 0.12, 0.12, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 0.15], dtype=np.float64)
    inv_sqrt_n = 1.0 / math.sqrt(float(len(tgt)))

    def residual_fn(p: np.ndarray) -> np.ndarray:
        lp = ClayLightParams(
            exposure=float(p[0]),
            lamp_gains=p[1:4].copy(),
            lamp_az_offset_deg=np.array([p[4], p[6], p[8]], dtype=np.float64),
            lamp_el_offset_deg=np.array([p[5], p[7], p[9]], dtype=np.float64),
            ambient_scale=float(p[10]),
            albedo=current.albedo,
            key_only=current.key_only,
            use_area_key=current.use_area_key,
        )
        lum, _, _ = shade_clay_luminance(n_pix, rig, lp, positions=p_pix)
        r_data = (lum - tgt) * inv_sqrt_n
        r_prior = 0.004 * (p - prior_center) / prior_scale
        return np.concatenate([r_data, r_prior])

    res = least_squares(
        residual_fn,
        np.clip(x0, lb, ub),
        bounds=(lb, ub),
        loss="huber",
        f_scale=0.02 * inv_sqrt_n,
        max_nfev=120,
    )
    p = res.x
    return ClayLightParams(
        exposure=float(p[0]),
        lamp_gains=p[1:4].copy(),
        lamp_az_offset_deg=np.array([p[4], p[6], p[8]], dtype=np.float64),
        lamp_el_offset_deg=np.array([p[5], p[7], p[9]], dtype=np.float64),
        ambient_scale=float(p[10]),
        albedo=current.albedo,
        key_only=current.key_only,
        use_area_key=current.use_area_key,
    )


# ---------------------------------------------------------------------------
# Binary Geometry Codec (Exact Astra #5 Section Budgets)
# ---------------------------------------------------------------------------

def _encode_signed_15bit(val: int) -> int:
    if val < SIGNED_15BIT_MIN or val > SIGNED_15BIT_MAX:
        raise QuantizationSaturationError(
            f"15-bit local XYZ delta {val} outside [{SIGNED_15BIT_MIN}, {SIGNED_15BIT_MAX}]"
        )
    return val & 0x7FFF


def _decode_signed_15bit(bits: int) -> int:
    v = bits & 0x7FFF
    return v - (1 << 15) if (v & (1 << 14)) else v


def pack_sparse_local_xyz(
    vertex_ids: np.ndarray,
    deltas_mm: np.ndarray,
    *,
    flags: Optional[np.ndarray] = None,
    step_mm: float = DEFAULT_LOCAL_STEP_MM,
    n_ref: Optional[int] = None,
) -> bytes:
    """Pack up to 2,048 sparse XYZ records (8 B each, `<= 16,384 B`).

    Exact Astra #5 bit layout (64-bit little-endian):
      bits [0..16]  : 17-bit vertex index
      bits [17..31] : 15-bit signed dx (in `step_mm` units, default 0.001 mm)
      bits [32..46] : 15-bit signed dy
      bits [47..61] : 15-bit signed dz
      bits [62..63] : 2-bit flags
    """
    vids = np.asarray(vertex_ids, dtype=np.int64).ravel()
    d = np.asarray(deltas_mm, dtype=np.float64).reshape(-1, 3)
    if len(vids) != len(d):
        raise ValueError("vertex_ids and deltas_mm length mismatch")
    if len(vids) > MAX_SPARSE_LOCAL_COUNT:
        raise BudgetExceededError(
            f"Sparse local XYZ count {len(vids)} exceeds max {MAX_SPARSE_LOCAL_COUNT}"
        )
    if step_mm <= 0.0 or not math.isfinite(step_mm):
        raise ValueError(f"Invalid local step_mm: {step_mm}")
    fl = np.zeros(len(vids), dtype=np.int64) if flags is None else np.asarray(flags, dtype=np.int64).ravel()
    if len(fl) != len(vids):
        raise ValueError("flags length mismatch")

    words = np.zeros(len(vids), dtype="<u8")
    q = np.rint(d / float(step_mm)).astype(np.int64)
    for i in range(len(vids)):
        vid = int(vids[i])
        if vid < 0 or vid > MAX_VERTEX_ID_17BIT or (n_ref is not None and vid >= n_ref):
            raise ValueError(f"Sparse vertex ID {vid} out of 17-bit/mesh range")
        f_bits = int(fl[i])
        if f_bits < 0 or f_bits > 3:
            raise ValueError(f"Sparse flag bits {f_bits} outside [0, 3]")
        qx = _encode_signed_15bit(int(q[i, 0]))
        qy = _encode_signed_15bit(int(q[i, 1]))
        qz = _encode_signed_15bit(int(q[i, 2]))
        word = (vid & 0x1FFFF) | (qx << 17) | (qy << 32) | (qz << 47) | ((f_bits & 0x3) << 62)
        words[i] = word
    raw = words.tobytes()
    if len(raw) > BUDGET_SPARSE_XYZ_BYTES:
        raise BudgetExceededError(f"Sparse XYZ section {len(raw)} B > {BUDGET_SPARSE_XYZ_BYTES} B")
    return raw


def unpack_sparse_local_xyz(
    raw: bytes,
    n_records: int,
    *,
    step_mm: float = DEFAULT_LOCAL_STEP_MM,
    n_ref: Optional[int] = None,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Decode packed 8-byte sparse XYZ records -> `(vertex_ids, deltas_mm, flags)`."""
    if n_records > MAX_SPARSE_LOCAL_COUNT or n_records * 8 > len(raw):
        raise ContainerValidationError(f"Invalid sparse XYZ record count {n_records} for {len(raw)} bytes")
    if n_records == 0:
        return (
            np.empty(0, dtype=np.int32),
            np.empty((0, 3), dtype=np.float64),
            np.empty(0, dtype=np.uint8),
        )
    words = np.frombuffer(raw[: n_records * 8], dtype="<u8")
    vids = (words & np.uint64(0x1FFFF)).astype(np.int32)
    if n_ref is not None and np.any((vids < 0) | (vids >= n_ref)):
        raise ContainerValidationError("Decoded sparse vertex ID out of range")
    flags = ((words >> np.uint64(62)) & np.uint64(0x3)).astype(np.uint8)
    deltas = np.zeros((n_records, 3), dtype=np.float64)
    for i, w in enumerate(words.tolist()):
        qx = _decode_signed_15bit((w >> 17) & 0x7FFF)
        qy = _decode_signed_15bit((w >> 32) & 0x7FFF)
        qz = _decode_signed_15bit((w >> 47) & 0x7FFF)
        deltas[i, 0] = qx * step_mm
        deltas[i, 1] = qy * step_mm
        deltas[i, 2] = qz * step_mm
    return vids, deltas, flags


def quantize_cage_lftd1(
    d_cage: np.ndarray,
    *,
    subject_id: int = 0,
    has_tusks: bool = False,
    controls_bytes: bytes = b"",
) -> Tuple[bytes, np.ndarray, np.ndarray]:
    """Quantize cage delta `(N_cage, 3)` into an unpadded LFTD1-compatible byte slice.

    Returns `(unpadded_bytes, decoded_d_cage_mm, scales_xyz)`.
    """
    dc = np.asarray(d_cage, dtype=np.float64)
    if dc.ndim != 2 or dc.shape[1] != 3 or not np.all(np.isfinite(dc)):
        raise ValueError("d_cage must be finite (N_cage, 3)")
    n_cage = len(dc)
    max_abs = np.max(np.abs(dc), axis=0)
    scales = np.maximum(max_abs / 127.0, 1e-4).astype(np.float32)
    scales64 = scales.astype(np.float64)
    q = np.clip(np.rint(dc / scales64[None, :]), -127, 127).astype(np.int8)
    payload = q.tobytes()
    digest16 = hashlib.sha256(payload).digest()[:16]
    header = LFTD1_HEADER_STRUCT.pack(
        LFTD1_MAGIC,
        1,
        int(subject_id) & 0xFF,
        int(bool(has_tusks)),
        n_cage,
        float(scales[0]),
        float(scales[1]),
        float(scales[2]),
        0.0,
        0.0,
        0.0,
        0.0,
        LFTD1_ABI,
        digest16,
    )
    unpadded = header + payload + controls_bytes
    if _align16(len(unpadded)) > BUDGET_CAGE_BYTES:
        raise BudgetExceededError(
            f"Cage section padded size {_align16(len(unpadded))} B > {BUDGET_CAGE_BYTES} B"
        )
    decoded = q.astype(np.float64) * scales64[None, :]
    return unpadded, decoded, scales64


def decode_cage_lftd1(unpadded: bytes, expected_n_cage: Optional[int] = None) -> Tuple[np.ndarray, np.ndarray, bytes]:
    """Decode an unpadded LFTD1 cage slice -> `(d_cage_mm, scales_xyz, trailing_controls)`."""
    if len(unpadded) < LFTD1_HEADER_STRUCT.size:
        raise ContainerValidationError("Truncated LFTD1 cage header")
    magic, ver, _sid, _flags, n_cage, sx, sy, sz, _, _, _, _, abi, digest16 = LFTD1_HEADER_STRUCT.unpack_from(unpadded)
    if magic != LFTD1_MAGIC or ver != 1 or abi != LFTD1_ABI:
        raise ContainerValidationError(f"Invalid LFTD1 header: magic={magic!r}, ver={ver}, abi={abi}")
    if expected_n_cage is not None and n_cage != expected_n_cage:
        raise ContainerValidationError(f"LFTD1 vertex count {n_cage} != expected {expected_n_cage}")
    scales = np.array([sx, sy, sz], dtype=np.float64)
    if not np.all(np.isfinite(scales) & (scales > 0.0)):
        raise ContainerValidationError("Invalid LFTD1 scales")
    start = LFTD1_HEADER_STRUCT.size
    end = start + 3 * n_cage
    if end > len(unpadded):
        raise ContainerValidationError("Truncated LFTD1 cage payload")
    payload = unpadded[start:end]
    if hashlib.sha256(payload).digest()[:16] != digest16:
        raise ContainerValidationError("LFTD1 cage checksum mismatch")
    q = np.frombuffer(payload, dtype=np.int8).reshape(n_cage, 3)
    return q.astype(np.float64) * scales[None, :], scales, unpadded[end:]


def quantize_refined_heights(
    h_mm: np.ndarray,
    *,
    step_mm: float = DEFAULT_HEIGHT_STEP_MM,
    allow_adaptive_step: bool = False,
) -> Tuple[bytes, np.ndarray, float]:
    """Quantize refined signed normal heights into int8 bytes (`<= 70,960 B` padded)."""
    h = np.asarray(h_mm, dtype=np.float64).ravel()
    if not np.all(np.isfinite(h)):
        raise ValueError("Refined heights contain non-finite values")
    if _align16(len(h)) > BUDGET_HEIGHTS_BYTES:
        raise BudgetExceededError(
            f"Refined height padded size {_align16(len(h))} B > {BUDGET_HEIGHTS_BYTES} B"
        )
    max_abs = float(np.max(np.abs(h))) if len(h) > 0 else 0.0
    eff_step = float(step_mm)
    if max_abs > 127.0 * eff_step:
        if allow_adaptive_step:
            eff_step = max_abs / 127.0
        else:
            raise QuantizationSaturationError(
                f"Refined height max {max_abs:.4f} mm saturates int8 at step {eff_step:.4f} mm"
            )
    eff_step_f32 = float(np.float32(eff_step))
    q = np.rint(h / eff_step_f32).astype(np.int64)
    if np.any((q < -127) | (q > 127)):
        raise QuantizationSaturationError("Refined height rounded outside [-127, 127]")
    q_i8 = q.astype(np.int8)
    return q_i8.tobytes(), q_i8.astype(np.float64) * eff_step_f32, eff_step_f32


@dataclass(frozen=True)
class PhotoSkinGeometrySectionStats:
    """Exact byte-budget accounting for the exported PhotoSkin++ geometry container."""

    header_padded_bytes: int
    cage_unpadded_bytes: int
    cage_padded_bytes: int
    heights_unpadded_bytes: int
    heights_padded_bytes: int
    sparse_unpadded_bytes: int
    sparse_padded_bytes: int
    total_bytes: int
    n_cage: int
    n_ref: int
    n_sparse: int
    height_step_mm: float
    local_step_mm: float

    def assert_within_budget(self) -> None:
        if self.header_padded_bytes > BUDGET_HEADER_BYTES:
            raise BudgetExceededError(f"Header {self.header_padded_bytes} > {BUDGET_HEADER_BYTES}")
        if self.cage_padded_bytes > BUDGET_CAGE_BYTES:
            raise BudgetExceededError(f"Cage {self.cage_padded_bytes} > {BUDGET_CAGE_BYTES}")
        if self.heights_padded_bytes > BUDGET_HEIGHTS_BYTES:
            raise BudgetExceededError(f"Heights {self.heights_padded_bytes} > {BUDGET_HEIGHTS_BYTES}")
        if self.sparse_padded_bytes > BUDGET_SPARSE_XYZ_BYTES:
            raise BudgetExceededError(f"Sparse XYZ {self.sparse_padded_bytes} > {BUDGET_SPARSE_XYZ_BYTES}")
        if self.n_sparse > MAX_SPARSE_LOCAL_COUNT:
            raise BudgetExceededError(f"Sparse count {self.n_sparse} > {MAX_SPARSE_LOCAL_COUNT}")

    def to_dict(self) -> Dict[str, Any]:
        return {
            "header_padded_bytes": self.header_padded_bytes,
            "cage_unpadded_bytes": self.cage_unpadded_bytes,
            "cage_padded_bytes": self.cage_padded_bytes,
            "heights_unpadded_bytes": self.heights_unpadded_bytes,
            "heights_padded_bytes": self.heights_padded_bytes,
            "sparse_unpadded_bytes": self.sparse_unpadded_bytes,
            "sparse_padded_bytes": self.sparse_padded_bytes,
            "total_bytes": self.total_bytes,
            "budget_cage_bytes": BUDGET_CAGE_BYTES,
            "budget_heights_bytes": BUDGET_HEIGHTS_BYTES,
            "budget_sparse_xyz_bytes": BUDGET_SPARSE_XYZ_BYTES,
            "n_cage": self.n_cage,
            "n_ref": self.n_ref,
            "n_sparse": self.n_sparse,
            "height_step_mm": self.height_step_mm,
            "local_step_mm": self.local_step_mm,
        }


@dataclass(frozen=True)
class DecodedPhotoSkinGeometry:
    """Decoded PhotoSkin++ geometry sections reconstructed solely from binary bytes."""

    subject_id: int
    d_cage_mm: np.ndarray            # (N_cage, 3) float64
    h_mm: np.ndarray                 # (N_ref,) float64
    sparse_vertex_ids: np.ndarray    # (K,) int32
    sparse_deltas_mm: np.ndarray     # (K, 3) float64
    sparse_flags: np.ndarray         # (K,) uint8
    d_local_full_mm: np.ndarray      # (N_ref, 3) float64
    controls_bytes: bytes
    template_sha256: bytes
    topology_sha256: bytes
    stats: PhotoSkinGeometrySectionStats


def encode_photoskin_geometry(
    d_cage_mm: np.ndarray,
    h_mm: np.ndarray,
    sparse_vertex_ids: np.ndarray,
    sparse_deltas_mm: np.ndarray,
    *,
    sparse_flags: Optional[np.ndarray] = None,
    subject_id: int = 0,
    has_tusks: bool = False,
    controls_bytes: bytes = b"",
    height_step_mm: float = DEFAULT_HEIGHT_STEP_MM,
    allow_adaptive_height_step: bool = False,
    local_step_mm: float = DEFAULT_LOCAL_STEP_MM,
    template_sha256: bytes = b"\x00" * 32,
    topology_sha256: bytes = b"\x00" * 32,
) -> Tuple[bytes, PhotoSkinGeometrySectionStats]:
    """Encode cage + refined heights + sparse XYZ corrections into a 16-byte-aligned binary container."""
    cage_raw, _, cage_scales = quantize_cage_lftd1(
        d_cage_mm, subject_id=subject_id, has_tusks=has_tusks, controls_bytes=controls_bytes
    )
    heights_raw, _, eff_h_step = quantize_refined_heights(
        h_mm, step_mm=height_step_mm, allow_adaptive_step=allow_adaptive_height_step
    )
    n_ref = len(heights_raw)
    sparse_raw = pack_sparse_local_xyz(
        sparse_vertex_ids,
        sparse_deltas_mm,
        flags=sparse_flags,
        step_mm=local_step_mm,
        n_ref=n_ref,
    )

    header_padded = _align16(PSKN_HEADER_STRUCT.size)
    cage_padded = _align16(len(cage_raw))
    heights_padded = _align16(len(heights_raw))
    sparse_padded = _align16(len(sparse_raw))

    cage_off = header_padded
    heights_off = cage_off + cage_padded
    sparse_off = heights_off + heights_padded
    total_bytes = sparse_off + sparse_padded

    stats = PhotoSkinGeometrySectionStats(
        header_padded_bytes=header_padded,
        cage_unpadded_bytes=len(cage_raw),
        cage_padded_bytes=cage_padded,
        heights_unpadded_bytes=len(heights_raw),
        heights_padded_bytes=heights_padded,
        sparse_unpadded_bytes=len(sparse_raw),
        sparse_padded_bytes=sparse_padded,
        total_bytes=total_bytes,
        n_cage=len(d_cage_mm),
        n_ref=n_ref,
        n_sparse=len(sparse_vertex_ids),
        height_step_mm=eff_h_step,
        local_step_mm=float(np.float32(local_step_mm)),
    )
    stats.assert_within_budget()

    body = (
        cage_raw + b"\x00" * (cage_padded - len(cage_raw))
        + heights_raw + b"\x00" * (heights_padded - len(heights_raw))
        + sparse_raw + b"\x00" * (sparse_padded - len(sparse_raw))
    )
    payload_sha = hashlib.sha256(body).digest()
    t_sha = bytes(template_sha256).ljust(32, b"\x00")[:32]
    topo_sha = bytes(topology_sha256).ljust(32, b"\x00")[:32]

    header_raw = PSKN_HEADER_STRUCT.pack(
        PSKN_MAGIC,
        PSKN_VERSION,
        int(bool(has_tusks)),
        int(subject_id),
        stats.n_cage,
        stats.n_ref,
        stats.n_sparse,
        header_padded,
        cage_off,
        stats.cage_unpadded_bytes,
        stats.cage_padded_bytes,
        heights_off,
        stats.heights_unpadded_bytes,
        stats.heights_padded_bytes,
        sparse_off,
        stats.sparse_unpadded_bytes,
        stats.sparse_padded_bytes,
        float(stats.height_step_mm),
        float(stats.local_step_mm),
        float(cage_scales[0]),
        float(cage_scales[1]),
        float(cage_scales[2]),
        t_sha,
        topo_sha,
        payload_sha,
    )
    blob = header_raw + b"\x00" * (header_padded - len(header_raw)) + body
    assert len(blob) == total_bytes
    return blob, stats


def decode_photoskin_geometry(
    blob: bytes,
    *,
    expected_template_sha256: Optional[bytes] = None,
    expected_topology_sha256: Optional[bytes] = None,
) -> DecodedPhotoSkinGeometry:
    """Validate and decode a PhotoSkin++ geometry binary container."""
    if len(blob) < PSKN_HEADER_STRUCT.size:
        raise ContainerValidationError("Truncated PSKN1 header")
    fields = PSKN_HEADER_STRUCT.unpack_from(blob)
    (
        magic,
        version,
        _flags,
        subject_id,
        n_cage,
        n_ref,
        n_sparse,
        header_padded,
        cage_off,
        cage_unpadded,
        cage_padded,
        heights_off,
        heights_unpadded,
        heights_padded,
        sparse_off,
        sparse_unpadded,
        sparse_padded,
        height_step_mm,
        local_step_mm,
        _csx,
        _csy,
        _csz,
        t_sha,
        topo_sha,
        payload_sha,
    ) = fields

    if magic != PSKN_MAGIC or version != PSKN_VERSION:
        raise ContainerValidationError(f"Unsupported PSKN container: magic={magic!r}, version={version}")

    # Validate alignment, budgets, finite scales, and disjoint ranges BEFORE allocating.
    for name, val in (
        ("header_padded", header_padded),
        ("cage_off", cage_off),
        ("cage_padded", cage_padded),
        ("heights_off", heights_off),
        ("heights_padded", heights_padded),
        ("sparse_off", sparse_off),
        ("sparse_padded", sparse_padded),
    ):
        if val % SECTION_ALIGNMENT != 0:
            raise ContainerValidationError(f"Unaligned {name}={val}")

    if not (math.isfinite(height_step_mm) and height_step_mm > 0.0 and math.isfinite(local_step_mm) and local_step_mm > 0.0):
        raise ContainerValidationError("Non-finite quantization step")

    stats = PhotoSkinGeometrySectionStats(
        header_padded_bytes=header_padded,
        cage_unpadded_bytes=cage_unpadded,
        cage_padded_bytes=cage_padded,
        heights_unpadded_bytes=heights_unpadded,
        heights_padded_bytes=heights_padded,
        sparse_unpadded_bytes=sparse_unpadded,
        sparse_padded_bytes=sparse_padded,
        total_bytes=sparse_off + sparse_padded,
        n_cage=n_cage,
        n_ref=n_ref,
        n_sparse=n_sparse,
        height_step_mm=float(height_step_mm),
        local_step_mm=float(local_step_mm),
    )
    stats.assert_within_budget()

    if (
        header_padded < PSKN_HEADER_STRUCT.size
        or cage_off < header_padded
        or cage_unpadded > cage_padded
        or heights_off < cage_off + cage_padded
        or heights_unpadded > heights_padded
        or heights_unpadded != n_ref
        or sparse_off < heights_off + heights_padded
        or sparse_unpadded > sparse_padded
        or sparse_unpadded != 8 * n_sparse
        or sparse_off + sparse_padded > len(blob)
    ):
        raise ContainerValidationError("Invalid or overlapping section bounds")

    if expected_template_sha256 is not None and t_sha != expected_template_sha256:
        raise ContainerValidationError("Template SHA-256 mismatch")
    if expected_topology_sha256 is not None and topo_sha != expected_topology_sha256:
        raise ContainerValidationError("Topology SHA-256 mismatch")

    body = blob[header_padded : sparse_off + sparse_padded]
    if hashlib.sha256(body).digest() != payload_sha:
        raise ContainerValidationError("PSKN1 payload SHA-256 checksum mismatch")

    d_cage_mm, _, controls_bytes = decode_cage_lftd1(
        blob[cage_off : cage_off + cage_unpadded], expected_n_cage=n_cage
    )
    h_q = np.frombuffer(blob[heights_off : heights_off + heights_unpadded], dtype=np.int8)
    h_mm = h_q.astype(np.float64) * float(height_step_mm)
    s_vids, s_deltas, s_flags = unpack_sparse_local_xyz(
        blob[sparse_off : sparse_off + sparse_unpadded],
        n_sparse,
        step_mm=float(local_step_mm),
        n_ref=n_ref,
    )
    d_local_full = np.zeros((n_ref, 3), dtype=np.float64)
    if len(s_vids) > 0:
        d_local_full[s_vids] = s_deltas

    return DecodedPhotoSkinGeometry(
        subject_id=subject_id,
        d_cage_mm=d_cage_mm,
        h_mm=h_mm,
        sparse_vertex_ids=s_vids,
        sparse_deltas_mm=s_deltas,
        sparse_flags=s_flags,
        d_local_full_mm=d_local_full,
        controls_bytes=controls_bytes,
        template_sha256=t_sha,
        topology_sha256=topo_sha,
        stats=stats,
    )


# ---------------------------------------------------------------------------
# Coarse-to-Fine Iterative Shape-from-Clay Solver
# ---------------------------------------------------------------------------

@dataclass
class ClayFitConfig:
    """Configuration for coarse-to-fine iterative Shape-from-Clay fitting."""

    # Pyramid resolutions automatically clamped to native observation size.
    pyramid_sizes: Tuple[int, ...] = (128, 256, 256)
    max_outer_iters_per_stage: int = 12
    cg_max_iters: int = 45
    cg_tol: float = 2e-3
    initial_lm_mu: float = 2e-3
    min_rel_improvement: float = 1e-3  # 0.1% Astra #5 stopping criterion
    stall_patience: int = 3
    fit_nuisance_lighting: bool = False
    use_mvs_term: bool = True
    max_sparse_local: int = MAX_SPARSE_LOCAL_COUNT
    sparse_local_min_residual_mm: float = 0.05
    height_step_mm: float = DEFAULT_HEIGHT_STEP_MM
    allow_adaptive_height_step: bool = True
    local_step_mm: float = DEFAULT_LOCAL_STEP_MM
    weights_stage0: SolverWeights = field(
        default_factory=lambda: SolverWeights(
            w_clay=1.5, w_grad=1.0, w_silhouette=0.55, w_landmark=1.2,
            w_laplacian=0.22, w_rigidity=0.14, w_tangent=2.4, w_damping=0.03,
        )
    )
    weights_stage1: SolverWeights = field(
        default_factory=lambda: SolverWeights(
            w_clay=1.8, w_grad=1.2, w_silhouette=0.45, w_landmark=1.0,
            w_laplacian=0.08, w_rigidity=0.08, w_tangent=2.0, w_damping=0.015,
        )
    )
    weights_stage2_height: SolverWeights = field(
        default_factory=lambda: SolverWeights(
            w_clay=2.0, w_grad=1.3, w_silhouette=0.30, w_landmark=0.9,
            w_laplacian=0.04, w_rigidity=0.03, w_tangent=0.0, w_damping=0.008,
        )
    )
    weights_stage2_local: SolverWeights = field(
        default_factory=lambda: SolverWeights(
            w_clay=1.2, w_grad=0.8, w_silhouette=0.40, w_landmark=1.1,
            w_laplacian=0.12, w_rigidity=0.08, w_tangent=1.5, w_damping=0.06,
        )
    )


@dataclass
class ClayFitResult:
    """Complete output of Shape-from-Clay fitting and shipping-decoder round-trip."""

    d_cage_mm: np.ndarray
    h_mm: np.ndarray
    sparse_vertex_ids: np.ndarray
    sparse_deltas_mm: np.ndarray
    decoded_vertices_mm: np.ndarray
    decoded_normals: np.ndarray
    container_bytes: bytes
    section_stats: PhotoSkinGeometrySectionStats
    light_params: List[ClayLightParams]
    flipped_triangles: int
    min_area_ratio: float
    min_eye_clearance_mm: float
    min_nostril_opening_mm: float
    stage_history: List[Dict[str, Any]]
    stalled_regions: List[str]
    held_out_metrics: List[Dict[str, float]]

    def to_summary_dict(self) -> Dict[str, Any]:
        return {
            "section_stats": self.section_stats.to_dict(),
            "flipped_triangles": self.flipped_triangles,
            "min_area_ratio": self.min_area_ratio,
            "min_eye_clearance_mm": self.min_eye_clearance_mm,
            "min_nostril_opening_mm": self.min_nostril_opening_mm,
            "stalled_regions": list(self.stalled_regions),
            "held_out_metrics": list(self.held_out_metrics),
            "stage_history": list(self.stage_history),
        }


def _check_hard_constraints(
    X_cand: np.ndarray,
    mesh: SubdivisionMesh,
    barriers: AnatomicalBarriers,
) -> Tuple[bool, str]:
    n_flip, min_ratio = count_flipped_triangles(X_cand, mesh, min_area_ratio=barriers.min_area_ratio)
    if n_flip > 0:
        return False, f"flipped_triangles:{n_flip}(min_ratio={min_ratio:.4f})"
    min_eye, eye_details = compute_eye_clearances(X_cand, barriers.eye_globes)
    for _, clr, _, min_req in eye_details:
        if float(np.min(clr)) < min_req:
            return False, f"eye_clearance:{float(np.min(clr)):.4f}<{min_req:.4f}"
    if barriers.nostril_pairs is not None and len(barriers.nostril_pairs) > 0:
        _, min_margin, _, _ = compute_nostril_openings(X_cand, mesh.refined_rest, barriers)
        if min_margin < 0.0:
            return False, f"nostril_collapse:{min_margin:.4f}"
    return True, "ok"


def _project_eye_clearance_safe(
    X: np.ndarray,
    barriers: AnatomicalBarriers,
    safety_pad_mm: float = 0.01,
) -> np.ndarray:
    """Minimal outward projection ensuring >= min_clearance_mm after quantization if needed."""
    if not barriers.eye_globes:
        return X
    out = X.copy()
    _, details = compute_eye_clearances(out, barriers.eye_globes)
    for active_vids, clr, out_dir, min_req in details:
        deficit = (min_req + safety_pad_mm) - clr
        bad = deficit > 0.0
        if np.any(bad):
            out[active_vids[bad]] += deficit[bad, None] * out_dir[bad]
    return out


def _run_gn_stage(
    stage_name: str,
    mesh: SubdivisionMesh,
    observations: Sequence[ClayViewObservation],
    rig: StudioRig,
    light_params: List[ClayLightParams],
    weights: SolverWeights,
    barriers: AnatomicalBarriers,
    cfg: ClayFitConfig,
    *,
    mode: str,
    d_cage: np.ndarray,
    h: np.ndarray,
    d_local: np.ndarray,
    local_active_ids: Optional[np.ndarray] = None,
    max_iters: int,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, List[ClayLightParams], Dict[str, Any]]:
    """Run one damped Gauss-Newton stage with matrix-free PCG & hard barrier acceptance."""
    target_fields = [_precompute_target_fields(obs) for obs in observations]
    lm_mu = cfg.initial_lm_mu
    small_gain_streak = 0
    accepted_steps = 0
    rejected_steps = 0
    costs: List[float] = []

    X_cur, _, X_sub, N_sub = mesh.evaluate(d_cage, h, d_local)
    prob = ClayLinearizedProblem(
        mesh, X_cur, observations, target_fields, rig, light_params, weights, barriers,
        mode=mode, X_sub=X_sub, N_sub=N_sub, d_cage=d_cage, h=h, d_local=d_local,
        local_active_ids=local_active_ids, use_mvs_term=cfg.use_mvs_term,
    )
    cur_cost = prob.total_cost()
    costs.append(cur_cost)

    for it in range(max_iters):
        r = prob.weighted_residual_vector()
        grad = prob.apply_JT(r)
        if len(grad) == 0 or float(np.linalg.norm(grad)) < 1e-10:
            break

        # Scale-invariant LM damping anchored to the active Hessian diagonal.
        raw_d = prob.raw_diag_estimate()
        pos_d = raw_d[raw_d > 1e-12]
        diag_scale = float(np.median(pos_d)) if len(pos_d) > 0 else 1.0
        eff_mu = lm_mu * diag_scale

        dz, _ = _solve_pcg(prob, -grad, eff_mu, max_iters=cfg.cg_max_iters, tol=cfg.cg_tol)
        step_norm = float(np.linalg.norm(dz))
        if not np.all(np.isfinite(dz)) or step_norm < 1e-9:
            break

        # Cap single-step vertex move to prevent jumping across silhouette folds.
        max_step_mm = 1.5 if mode == "cage" else 0.75
        if mode in ("cage", "local"):
            per_v = np.linalg.norm(dz.reshape(-1, 3), axis=1)
            mx = float(np.max(per_v)) if len(per_v) > 0 else 0.0
        else:
            mx = float(np.max(np.abs(dz)))
        if mx > max_step_mm:
            dz *= max_step_mm / mx

        accepted = False
        for alpha in (1.0, 0.5, 0.25, 0.125, 0.0625):
            dc_try = d_cage
            h_try = h
            dl_try = d_local
            if mode == "cage":
                dc_try = d_cage + alpha * dz.reshape(mesh.n_cage, 3)
            elif mode == "height":
                h_try = h + alpha * dz
            else:
                dl_try = d_local.copy()
                dl_try[local_active_ids] += alpha * dz.reshape(-1, 3)

            X_try, _, X_sub_try, N_sub_try = mesh.evaluate(dc_try, h_try, dl_try)
            ok, _ = _check_hard_constraints(X_try, mesh, barriers)
            if not ok:
                continue

            prob_try = ClayLinearizedProblem(
                mesh, X_try, observations, target_fields, rig, light_params, weights, barriers,
                mode=mode, X_sub=X_sub_try, N_sub=N_sub_try,
                d_cage=dc_try, h=h_try, d_local=dl_try,
                local_active_ids=local_active_ids, use_mvs_term=cfg.use_mvs_term,
            )
            cost_try = prob_try.total_cost()
            if cost_try < cur_cost:
                rel_impr = (cur_cost - cost_try) / max(cur_cost, 1e-12)
                d_cage, h, d_local = dc_try, h_try, dl_try
                X_cur, X_sub, N_sub = X_try, X_sub_try, N_sub_try
                prob = prob_try
                cur_cost = cost_try
                costs.append(cur_cost)
                accepted = True
                accepted_steps += 1
                lm_mu = max(lm_mu * 0.5, 1e-5)
                if rel_impr < cfg.min_rel_improvement:
                    small_gain_streak += 1
                else:
                    small_gain_streak = 0
                break

        if not accepted:
            rejected_steps += 1
            lm_mu = min(lm_mu * 5.0, 1e3)
            if lm_mu >= 1e3:
                break
            continue

        # Alternating bounded per-view nuisance lamp/exposure fit (mean exposure anchored to 1.0).
        if cfg.fit_nuisance_lighting and (it + 1) % 3 == 0:
            updated_lp = [
                fit_bounded_view_lighting(rv, obs, tf, rig, lp)
                for rv, obs, tf, lp in zip(prob.rasters, observations, target_fields, light_params)
            ]
            mean_exp = float(np.mean([lp.exposure for lp in updated_lp]))
            if mean_exp > 1e-6:
                for lp in updated_lp:
                    lp.exposure = float(np.clip(lp.exposure / mean_exp, 0.82, 1.22))
            light_params = updated_lp
            prob = ClayLinearizedProblem(
                mesh, X_cur, observations, target_fields, rig, light_params, weights, barriers,
                mode=mode, X_sub=X_sub, N_sub=N_sub, d_cage=d_cage, h=h, d_local=d_local,
                local_active_ids=local_active_ids, use_mvs_term=cfg.use_mvs_term,
            )
            cur_cost = prob.total_cost()

        if small_gain_streak >= cfg.stall_patience:
            break

    summary = {
        "stage": stage_name,
        "mode": mode,
        "resolution": int(observations[0].camera.width),
        "initial_cost": float(costs[0]),
        "final_cost": float(costs[-1]),
        "accepted_steps": accepted_steps,
        "rejected_steps": rejected_steps,
        "view_stats": prob.view_stats,
    }
    return d_cage, h, d_local, light_params, summary


def _select_sparse_local_vertices(
    mesh: SubdivisionMesh,
    X: np.ndarray,
    observations: Sequence[ClayViewObservation],
    rig: StudioRig,
    light_params: Sequence[ClayLightParams],
    max_count: int,
    barriers: AnatomicalBarriers,
) -> np.ndarray:
    """Rank refined vertices by multi-view shading/silhouette/rim residual for sparse XYZ budget."""
    if max_count <= 0:
        return np.empty(0, dtype=np.int32)
    scores = np.zeros(mesh.n_ref, dtype=np.float64)
    counts = np.zeros(mesh.n_ref, dtype=np.float64)
    for obs, lp in zip(observations, light_params):
        tf = _precompute_target_fields(obs)
        rv = rasterize_clay_view(
            X, mesh.refined_triangles, obs.camera, rig, light_params=lp,
            edge_faces=mesh.edge_faces, edges=mesh.refined_edges,
        )
        valid = binary_erosion(rv.mask, iterations=1) & tf["eroded"]
        ys, xs = np.nonzero(valid)
        if len(xs) > 0:
            res = np.abs(rv.image[ys, xs] - obs.target_clay[ys, xs])
            tv = mesh.refined_triangles[rv.tri_id[ys, xs]]
            for col in range(3):
                np.add.at(scores, tv[:, col], res)
                np.add.at(counts, tv[:, col], 1.0)
        if len(rv.silhouette_vertices) > 0:
            sv = rv.silhouette_vertices
            s_xy = rv.projected_xy[sv]
            d_sil = np.abs(_bilinear_sample_points(tf["sdf"], s_xy[:, 0], s_xy[:, 1])) * obs.camera.pivot_pitch_mm_per_px
            np.add.at(scores, sv, 0.5 * d_sil)
            np.add.at(counts, sv, 1.0)

    mean_score = scores / np.maximum(counts, 1.0)
    # Always prioritize nostril rim or landmark vertices if present.
    if barriers.nostril_pairs is not None and len(barriers.nostril_pairs) > 0:
        mean_score[barriers.nostril_pairs.ravel()] += 0.25
    for obs in observations:
        for vid in obs.landmarks_2d.keys():
            if 0 <= vid < mesh.n_ref:
                mean_score[vid] += 0.25

    nonzero = np.flatnonzero(mean_score > 1e-4)
    if len(nonzero) == 0:
        return np.empty(0, dtype=np.int32)
    k = min(int(max_count), len(nonzero))
    top_local = nonzero[np.argsort(-mean_score[nonzero])[:k]]
    return np.sort(top_local.astype(np.int32))


def _detect_stalled_regions(
    mesh: SubdivisionMesh,
    X_decoded: np.ndarray,
    observations: Sequence[ClayViewObservation],
    rig: StudioRig,
    light_params: Sequence[ClayLightParams],
    stall_rms_threshold: float = 0.08,
) -> List[str]:
    """Identify any named regions whose residual clay shading remains stalled above threshold."""
    if mesh.region_ids is None:
        return []
    reg_sq: Dict[int, float] = {}
    reg_cnt: Dict[int, int] = {}
    for obs, lp in zip(observations, light_params):
        tf = _precompute_target_fields(obs)
        rv = rasterize_clay_view(
            X_decoded, mesh.refined_triangles, obs.camera, rig, light_params=lp,
            edge_faces=mesh.edge_faces, edges=mesh.refined_edges,
        )
        valid = binary_erosion(rv.mask, iterations=1) & tf["eroded"]
        ys, xs = np.nonzero(valid)
        if len(xs) == 0:
            continue
        r2 = (rv.image[ys, xs] - obs.target_clay[ys, xs]) ** 2
        regs = mesh.region_ids[mesh.refined_triangles[rv.tri_id[ys, xs], 0]]
        for rid in np.unique(regs):
            m = regs == rid
            reg_sq[int(rid)] = reg_sq.get(int(rid), 0.0) + float(np.sum(r2[m]))
            reg_cnt[int(rid)] = reg_cnt.get(int(rid), 0) + int(np.sum(m))

    stalled: List[str] = []
    for rid, cnt in sorted(reg_cnt.items()):
        if cnt == 0:
            continue
        rms = math.sqrt(reg_sq[rid] / float(cnt))
        if rms > stall_rms_threshold:
            stalled.append(mesh.region_names.get(rid, f"region_{rid}"))
    return stalled


def fit_shape_from_clay(
    mesh: SubdivisionMesh,
    observations: Sequence[ClayViewObservation],
    rig: StudioRig,
    *,
    barriers: Optional[AnatomicalBarriers] = None,
    config: Optional[ClayFitConfig] = None,
    subject_id: int = 0,
    has_tusks: bool = False,
    controls_bytes: bytes = b"",
    initial_light_params: Optional[ClayLightParams] = None,
) -> ClayFitResult:
    """End-to-end coarse-to-fine Shape-from-Clay solver with shipping-decoder quantization.

    Automatically separates training views from sealed `held_out` views (`±30 deg`),
    fits `d_cage` -> quantizes/decodes cage -> fits `h` -> quantizes/decodes `h` ->
    fits sparse `d_local` (`<= 2,048` vertices) -> packs and round-trips through the
    binary PhotoSkin++ decoder, then evaluates final constraints and held-out views.
    """
    cfg = ClayFitConfig() if config is None else config
    bar = AnatomicalBarriers() if barriers is None else barriers

    train_obs = [o for o in observations if not o.camera.held_out]
    held_obs = [o for o in observations if o.camera.held_out]
    if not train_obs:
        train_obs = list(observations)

    native_res = min(o.camera.width for o in train_obs)
    pyr = [min(int(sz), native_res) for sz in cfg.pyramid_sizes]
    while len(pyr) < 3:
        pyr.append(native_res)

    d_cage = np.zeros((mesh.n_cage, 3), dtype=np.float64)
    h = np.zeros(mesh.n_ref, dtype=np.float64)
    d_local = np.zeros((mesh.n_ref, 3), dtype=np.float64)
    def _clone_lp(src: ClayLightParams) -> ClayLightParams:
        return ClayLightParams(
            exposure=src.exposure,
            lamp_gains=src.lamp_gains.copy(),
            lamp_az_offset_deg=src.lamp_az_offset_deg.copy(),
            lamp_el_offset_deg=src.lamp_el_offset_deg.copy(),
            ambient_scale=src.ambient_scale,
            albedo=src.albedo,
            key_only=src.key_only,
            use_area_key=src.use_area_key,
        )

    base_lp = ClayLightParams() if initial_light_params is None else initial_light_params
    light_params = [_clone_lp(base_lp) for _ in train_obs]
    history: List[Dict[str, Any]] = []

    # Stage 0: Coarse cage alignment (silhouette + landmarks + broad clay form).
    obs_s0 = [o.resized(pyr[0]) for o in train_obs]
    d_cage, h, d_local, light_params, sum0 = _run_gn_stage(
        "stage0_coarse_cage", mesh, obs_s0, rig, light_params,
        cfg.weights_stage0, bar, cfg, mode="cage",
        d_cage=d_cage, h=h, d_local=d_local, max_iters=cfg.max_outer_iters_per_stage,
    )
    history.append(sum0)

    # Stage 1: Full cage refinement at medium/fine resolution.
    obs_s1 = [o.resized(pyr[1]) for o in train_obs]
    d_cage, h, d_local, light_params, sum1 = _run_gn_stage(
        "stage1_full_cage", mesh, obs_s1, rig, light_params,
        cfg.weights_stage1, bar, cfg, mode="cage",
        d_cage=d_cage, h=h, d_local=d_local, max_iters=cfg.max_outer_iters_per_stage,
    )
    history.append(sum1)

    # Fit through the shipping decoder: quantize & decode cage BEFORE refined height stage!
    _, d_cage_q, _ = quantize_cage_lftd1(
        d_cage, subject_id=subject_id, has_tusks=has_tusks, controls_bytes=controls_bytes
    )
    # Guard against quantization pushing any constraint over threshold.
    X_after_cage, _, _, _ = mesh.evaluate(d_cage_q, h, d_local)
    ok_cage, _ = _check_hard_constraints(X_after_cage, mesh, bar)
    if not ok_cage:
        d_cage_q = d_cage  # fall back if unquantized is strictly needed until local fix

    # Stage 2a: Refined signed normal heights `h` on decoded cage.
    obs_s2 = [o.resized(pyr[2]) for o in train_obs]
    d_cage_q, h, d_local, light_params, sum2a = _run_gn_stage(
        "stage2a_refined_heights", mesh, obs_s2, rig, light_params,
        cfg.weights_stage2_height, bar, cfg, mode="height",
        d_cage=d_cage_q, h=h, d_local=d_local, max_iters=cfg.max_outer_iters_per_stage,
    )
    history.append(sum2a)

    # Quantize & decode refined heights before sparse local XYZ pass.
    _, h_q, eff_h_step = quantize_refined_heights(
        h, step_mm=cfg.height_step_mm, allow_adaptive_step=cfg.allow_adaptive_height_step
    )
    X_after_h, _, X_sub_q, N_sub_q = mesh.evaluate(d_cage_q, h_q, d_local)

    # Stage 2b: Sparse local XYZ corrections (up to 2,048 vertices at sliding rims/undercuts).
    sparse_vids = _select_sparse_local_vertices(
        mesh, X_after_h, obs_s2, rig, light_params,
        max_count=min(cfg.max_sparse_local, MAX_SPARSE_LOCAL_COUNT),
        barriers=bar,
    )
    if len(sparse_vids) > 0:
        d_cage_q, h_q, d_local, light_params, sum2b = _run_gn_stage(
            "stage2b_sparse_local_xyz", mesh, obs_s2, rig, light_params,
            cfg.weights_stage2_local, bar, cfg, mode="local",
            d_cage=d_cage_q, h=h_q, d_local=d_local,
            local_active_ids=sparse_vids,
            max_iters=max(6, cfg.max_outer_iters_per_stage // 2),
        )
        history.append(sum2b)

    # Keep only genuinely non-negligible sparse corrections (<= 2,048).
    if len(sparse_vids) > 0:
        mags = np.linalg.norm(d_local[sparse_vids], axis=1)
        keep_mask = mags >= max(cfg.local_step_mm, 1e-4)
        sparse_vids = sparse_vids[keep_mask]
        sparse_deltas = d_local[sparse_vids].copy()
    else:
        sparse_deltas = np.empty((0, 3), dtype=np.float64)

    # Final safety projection into sparse local corrections if quantization nudged eye clearance.
    X_pre_pack = X_sub_q + N_sub_q * h_q[:, None]
    if len(sparse_vids) > 0:
        X_pre_pack[sparse_vids] += sparse_deltas
    X_safe = _project_eye_clearance_safe(X_pre_pack, bar)
    eye_corr = X_safe - X_pre_pack
    corr_ids = np.flatnonzero(np.linalg.norm(eye_corr, axis=1) > 1e-6).astype(np.int32)
    if len(corr_ids) > 0:
        d_local_all = np.zeros((mesh.n_ref, 3), dtype=np.float64)
        if len(sparse_vids) > 0:
            d_local_all[sparse_vids] = sparse_deltas
        d_local_all[corr_ids] += eye_corr[corr_ids]
        all_ids = np.flatnonzero(np.linalg.norm(d_local_all, axis=1) >= max(cfg.local_step_mm, 1e-4))
        if len(all_ids) > MAX_SPARSE_LOCAL_COUNT:
            # Always preserve safety-corrected vertices first, then largest magnitude residuals.
            corr_set = set(corr_ids.tolist())
            other_ids = np.array([i for i in all_ids if int(i) not in corr_set], dtype=np.int32)
            rem = max(0, MAX_SPARSE_LOCAL_COUNT - len(corr_ids))
            if rem > 0 and len(other_ids) > 0:
                order = np.argsort(-np.linalg.norm(d_local_all[other_ids], axis=1))[:rem]
                all_ids = np.sort(np.concatenate([corr_ids, other_ids[order]]))
            else:
                all_ids = np.sort(corr_ids[:MAX_SPARSE_LOCAL_COUNT])
        sparse_vids = all_ids.astype(np.int32)
        sparse_deltas = d_local_all[sparse_vids]

    # Encode and round-trip decode through the shipping binary container!
    blob, stats = encode_photoskin_geometry(
        d_cage_q,
        h_q,
        sparse_vids,
        sparse_deltas,
        subject_id=subject_id,
        has_tusks=has_tusks,
        controls_bytes=controls_bytes,
        height_step_mm=eff_h_step,
        allow_adaptive_height_step=cfg.allow_adaptive_height_step,
        local_step_mm=cfg.local_step_mm,
        template_sha256=mesh.template_sha256(),
        topology_sha256=mesh.topology_sha256(),
    )
    decoded = decode_photoskin_geometry(
        blob,
        expected_template_sha256=mesh.template_sha256(),
        expected_topology_sha256=mesh.topology_sha256(),
    )
    X_dec, N_dec, _, _ = mesh.evaluate(decoded.d_cage_mm, decoded.h_mm, decoded.d_local_full_mm)

    n_flip, min_ratio = count_flipped_triangles(X_dec, mesh, min_area_ratio=bar.min_area_ratio)
    min_eye, _ = compute_eye_clearances(X_dec, bar.eye_globes)
    min_nos, _, _, _ = compute_nostril_openings(X_dec, mesh.refined_rest, bar)
    stalled = _detect_stalled_regions(mesh, X_dec, obs_s2, rig, light_params)

    # Evaluate sealed held-out views (`±30 deg`) on the decoded surface.
    held_metrics: List[Dict[str, float]] = []
    for h_obs in held_obs:
        ho = h_obs.resized(pyr[2])
        tf_h = _precompute_target_fields(ho)
        rv_h = rasterize_clay_view(
            X_dec, mesh.refined_triangles, ho.camera, rig,
            edge_faces=mesh.edge_faces, edges=mesh.refined_edges,
        )
        valid_h = binary_erosion(rv_h.mask, iterations=1) & tf_h["eroded"]
        ys, xs = np.nonzero(valid_h)
        c_rms = float(np.sqrt(np.mean((rv_h.image[ys, xs] - ho.target_clay[ys, xs]) ** 2))) if len(xs) > 0 else 0.0
        sv = rv_h.silhouette_vertices
        s_p95 = (
            float(
                np.percentile(
                    np.abs(_bilinear_sample_points(tf_h["sdf"], rv_h.projected_xy[sv, 0], rv_h.projected_xy[sv, 1]))
                    * ho.camera.pivot_pitch_mm_per_px,
                    95.0,
                )
            )
            if len(sv) > 0
            else 0.0
        )
        held_metrics.append(
            {
                "view_name": ho.camera.name,
                "clay_rms": c_rms,
                "silhouette_p95_mm": s_p95,
            }
        )

    return ClayFitResult(
        d_cage_mm=decoded.d_cage_mm,
        h_mm=decoded.h_mm,
        sparse_vertex_ids=decoded.sparse_vertex_ids,
        sparse_deltas_mm=decoded.sparse_deltas_mm,
        decoded_vertices_mm=X_dec,
        decoded_normals=N_dec,
        container_bytes=blob,
        section_stats=stats,
        light_params=light_params,
        flipped_triangles=n_flip,
        min_area_ratio=min_ratio,
        min_eye_clearance_mm=min_eye,
        min_nostril_opening_mm=min_nos,
        stage_history=history,
        stalled_regions=stalled,
        held_out_metrics=held_metrics,
    )


# ---------------------------------------------------------------------------
# Area-Weighted 3D Recovery Error Evaluation (Astra #5 §3A "Define 0.5 mm")
# ---------------------------------------------------------------------------

def area_weighted_percentile(values: np.ndarray, weights: np.ndarray, q: float) -> float:
    """Exact continuous area-weighted quantile `q in [0, 100]`."""
    v = np.asarray(values, dtype=np.float64).ravel()
    w = np.asarray(weights, dtype=np.float64).ravel()
    if len(v) == 0:
        return 0.0
    w_sum = float(np.sum(w))
    if w_sum <= 1e-15:
        return float(np.percentile(v, q))
    order = np.argsort(v)
    vs = v[order]
    ws = w[order]
    cdf = (np.cumsum(ws) - 0.5 * ws) / w_sum
    return float(np.interp(q / 100.0, cdf, vs))


def compute_area_weighted_3d_error(
    pred_vertices_mm: np.ndarray,
    gt_vertices_mm: np.ndarray,
    triangles: np.ndarray,
    *,
    region_masks: Optional[Mapping[str, np.ndarray]] = None,
) -> Dict[str, Any]:
    """Compute area-weighted p50, p95, mean, RMS, and max 3D correspondence error in mm."""
    pred = np.asarray(pred_vertices_mm, dtype=np.float64)
    gt = np.asarray(gt_vertices_mm, dtype=np.float64)
    err = np.linalg.norm(pred - gt, axis=1)
    areas = compute_vertex_areas(gt, triangles)

    def _stats(mask: np.ndarray) -> Dict[str, float]:
        e = err[mask]
        a = areas[mask]
        a_sum = max(float(np.sum(a)), 1e-12)
        return {
            "vertices": int(np.sum(mask)),
            "area_mm2": float(np.sum(a)),
            "p50_mm": area_weighted_percentile(e, a, 50.0),
            "p95_mm": area_weighted_percentile(e, a, 95.0),
            "mean_mm": float(np.sum(a * e) / a_sum),
            "rms_mm": float(math.sqrt(np.sum(a * e * e) / a_sum)),
            "max_mm": float(np.max(e)) if len(e) > 0 else 0.0,
        }

    all_mask = np.ones(len(gt), dtype=bool)
    out: Dict[str, Any] = {"global": _stats(all_mask), "regions": {}}
    if region_masks:
        for name, mask in region_masks.items():
            m = np.asarray(mask, dtype=bool)
            if np.any(m):
                out["regions"][name] = _stats(m)
    return out


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------

def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Loft PhotoSkin++ Shape-from-Clay fitter & binary geometry inspector.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_inspect = sub.add_parser("inspect", help="Validate and inspect a packed PSKN1 geometry container.")
    p_inspect.add_argument("bin_path", type=Path)

    args = parser.parse_args(argv)
    if args.cmd == "inspect":
        dec = decode_photoskin_geometry(args.bin_path.read_bytes())
        print(json.dumps(dec.stats.to_dict(), indent=2))
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
