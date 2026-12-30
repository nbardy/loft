#!/usr/bin/env python3
"""Automated GNM Head v4 -> Any Creature Skin Mask Fit & GPU Skin Wrap Baker.

Implements the Dropsit ("From Google's GNM to a Goat") 6-step architecture for Loft:
  1. Loads GNM Head v4 (`gnm_head.npz`) and verifies the canonical 53 mirror-closed landmarks.
  2. Fits the GNM facial Skin Mask (~4.4k quads, preserving original GNM v4 vertex & quad IDs)
     onto ANY target creature sculpt (.obj / .npz / built-in synthetic horned-snout creature)
     via Umeyama similarity Procrustes -> biharmonic RBF warp -> constrained surface projection
     + tangential Laplacian relaxation.
  3. Bakes compact GPU tables matching `stdlib/rig/skin_wrap.wgsl` byte-for-byte:
       - `SkinWrapBind.bin` (exact 32 bytes/vertex: tri_idx, bary_u, bary_v, h_mm,
         tangent_twist, mask_weight, region_id, rest_normal_oct)
       - `SkinMask.bin` (64-byte header + rest positions/border weights, original GNM IDs,
         triangle topology, and 53 local landmark indices)
       - `skin_wrap_manifest.json` (hashes, wireframe QA, drift & animation verification)
  4. Runs strict 0.000 mm neutral-pose zero-drift verification, rigid-body equivariance check,
     and animated expression retargeting check (including Lurtz snarl from `gmr_movie_fits.npz`).

Usage examples:
  # Run built-in synthetic horned-snout creature demo + Lurtz snarl verification:
  python3 tools/gnm_skin_wrap_bake.py --demo-creature --out-dir /tmp/creature_wrap

  # Bake an arbitrary OBJ/NPZ creature sculpt with 53 picked landmarks (JSON/NPY/MeshLab .pp):
  python3 tools/gnm_skin_wrap_bake.py --target sculpt.obj --landmarks pts53.pp --out-dir out/goat_wrap
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from scipy.spatial import cKDTree


# ---------------------------------------------------------------------------
# Canonical 53 GNM Head v4 Facial Landmarks (100% synced with gnm_landmarks.wgsl)
# ---------------------------------------------------------------------------

REGION_NAMES: Tuple[str, ...] = (
    "forehead_brow",  # 0
    "orbital",        # 1
    "nose",           # 2
    "cheek_malar",    # 3
    "upper_lip",      # 4
    "lower_lip",      # 5
    "jaw_chin",       # 6
    "rigid_shell",    # 7
)

# Maps each of GNM Head v4's 20 official anatomical vertex groups to compact region_id (0..6).
GNM_GROUP_TO_REGION: Dict[str, int] = {
    "forehead_region": 0,
    "left_brow_region": 0,
    "middle_brow_region": 0,
    "right_brow_region": 0,
    "left_temple_region": 0,
    "right_temple_region": 0,
    "left_orbital_region": 1,
    "right_orbital_region": 1,
    "nose_region": 2,
    "left_zygomatic_region": 3,
    "right_zygomatic_region": 3,
    "left_infraorbital_region": 3,
    "right_infraorbital_region": 3,
    "left_cheek_region": 3,
    "right_cheek_region": 3,
    "upper_lip_region": 4,
    "lower_lip_region": 5,
    "left_parotid_region": 6,
    "right_parotid_region": 6,
    "chin_region": 6,
}

# Tuple: (landmark_name, gnm_v4_vertex_id, region_id)
CANONICAL_53_LANDMARKS: Tuple[Tuple[str, int, int], ...] = (
    # Brow ridges (6): slots 0..5
    ("brow_medial_l", 1440, 0),
    ("brow_medial_r", 7568, 0),
    ("brow_mid_l", 965, 0),
    ("brow_mid_r", 7093, 0),
    ("brow_lateral_l", 1450, 0),
    ("brow_lateral_r", 7578, 0),
    # Inner eye corners (2): slots 6..7
    ("eye_inner_l", 1287, 1),
    ("eye_inner_r", 7415, 1),
    # Outer eye corners (2): slots 8..9
    ("eye_outer_l", 1297, 1),
    ("eye_outer_r", 7425, 1),
    # Upper eyelids (6): slots 10..15 (mirror-verified: 1141<->7269, 1144<->7272, 1151<->7279)
    ("upper_lid_inner_l", 1141, 1),
    ("upper_lid_inner_r", 7269, 1),
    ("upper_lid_mid_l", 1144, 1),
    ("upper_lid_mid_r", 7272, 1),
    ("upper_lid_outer_l", 1151, 1),
    ("upper_lid_outer_r", 7279, 1),
    # Lower eyelids (6): slots 16..21
    ("lower_lid_inner_l", 612, 1),
    ("lower_lid_inner_r", 6740, 1),
    ("lower_lid_mid_l", 604, 1),
    ("lower_lid_mid_r", 6732, 1),
    ("lower_lid_outer_l", 594, 1),
    ("lower_lid_outer_r", 6722, 1),
    # Nose tip (1): slot 22
    ("nose_tip", 12296, 2),
    # Nostrils (4): slots 23..26 (mirror-verified: 1974<->8102, 472<->6600)
    ("nostril_inner_l", 1974, 2),
    ("nostril_inner_r", 8102, 2),
    ("nostril_outer_l", 472, 2),
    ("nostril_outer_r", 6600, 2),
    # Mouth corners (2): slots 27..28 (mirror-verified: 4573<->10701, true upper/lower commissure)
    ("mouth_corner_l", 4573, 4),
    ("mouth_corner_r", 10701, 4),
    # Upper lip (5): slots 29..33
    ("upper_lip_inner_l", 4606, 4),
    ("upper_lip_inner_r", 10734, 4),
    ("upper_lip_outer_l", 4605, 4),
    ("upper_lip_outer_r", 10733, 4),
    ("upper_lip_center", 12276, 4),
    # Lower lip (5): slots 34..38
    ("lower_lip_inner_l", 4585, 5),
    ("lower_lip_inner_r", 10713, 5),
    ("lower_lip_outer_l", 4595, 5),
    ("lower_lip_outer_r", 10723, 5),
    ("lower_lip_center", 12270, 5),
    # Lip seam (5): slots 39..43 (mirror-verified: 4647<->10775, 4659<->10787, midline 12282)
    ("lip_seam_inner_l", 4647, 5),
    ("lip_seam_inner_r", 10775, 5),
    ("lip_seam_outer_l", 4659, 5),
    ("lip_seam_outer_r", 10787, 5),
    ("lip_seam_center", 12282, 4),
    # Cheekbones (2): slots 44..45
    ("cheekbone_l", 686, 3),
    ("cheekbone_r", 6814, 3),
    # Jawline (6): slots 46..51
    ("jaw_gonion_l", 711, 6),
    ("jaw_gonion_r", 6839, 6),
    ("jaw_mid_l", 3899, 6),
    ("jaw_mid_r", 10027, 6),
    ("jaw_front_l", 3857, 6),
    ("jaw_front_r", 9985, 6),
    # Chin (1): slot 52
    ("chin_center", 12258, 6),
)

CANONICAL_53_NAMES: Tuple[str, ...] = tuple(x[0] for x in CANONICAL_53_LANDMARKS)
CANONICAL_53_VIDS: np.ndarray = np.array([x[1] for x in CANONICAL_53_LANDMARKS], dtype=np.int32)
CANONICAL_53_REGIONS: np.ndarray = np.array([x[2] for x in CANONICAL_53_LANDMARKS], dtype=np.uint32)

SKIN_WRAP_BIND_DTYPE = np.dtype(
    [
        ("tri_idx", "<u4"),
        ("bary_u", "<f4"),
        ("bary_v", "<f4"),
        ("h_mm", "<f4"),
        ("tangent_twist", "<f4"),
        ("mask_weight", "<f4"),
        ("region_id", "<u4"),
        ("rest_normal_oct", "<u4"),
    ]
)
assert SKIN_WRAP_BIND_DTYPE.itemsize == 32, "SkinWrapBind record must be exactly 32 bytes"

SKIN_MASK_MAGIC = b"SKMK"
SKIN_MASK_VERSION = 1


# ---------------------------------------------------------------------------
# Path Resolution & GNM Asset Loading
# ---------------------------------------------------------------------------

def resolve_default_asset(rel_path: str) -> Path:
    """Resolve an out/ asset against this checkout first, then the primary ~/git/loft checkout."""
    repo_root = Path(__file__).resolve().parents[1]
    candidates = [
        repo_root / rel_path,
        Path("/Users/nicholasbardy/git/loft") / rel_path,
        Path.home() / "git/loft" / rel_path,
    ]
    for p in candidates:
        if p.exists():
            return p
    return candidates[0]


@dataclass
class GnmHeadModel:
    template_mm: np.ndarray       # (17821, 3) float64 mm
    quads: np.ndarray             # (17662, 4) int32
    mirror_indices: np.ndarray    # (17821,) int32
    vertex_group_names: List[str]
    vertex_groups: np.ndarray     # (46, 17821) float32
    expression_basis: np.ndarray  # (383, 17821, 3) float32 meters
    identity_basis: np.ndarray    # (253, 17821, 3) float32 meters
    source_path: Path

    def group_mask(self, name: str) -> np.ndarray:
        idx = self.vertex_group_names.index(name)
        return self.vertex_groups[idx] > 0.5


def load_gnm_head(gnm_npz: Optional[Path] = None) -> GnmHeadModel:
    path = Path(gnm_npz) if gnm_npz is not None else resolve_default_asset("out/character-weights/gnm_head.npz")
    if not path.is_file():
        raise FileNotFoundError(f"GNM Head v4 weights not found at {path}")
    with np.load(path, allow_pickle=False) as d:
        return GnmHeadModel(
            template_mm=d["template_vertex_positions"].astype(np.float64) * 1000.0,
            quads=d["quads"].astype(np.int32),
            mirror_indices=d["mirror_indices"].astype(np.int32),
            vertex_group_names=[str(x) for x in d["vertex_group_names"]],
            vertex_groups=d["vertex_groups"].astype(np.float32),
            expression_basis=d["expression_basis"].astype(np.float32),
            identity_basis=d["vertex_identity_basis"].astype(np.float32),
            source_path=path,
        )


def verify_canonical_landmarks(gnm: GnmHeadModel) -> Dict[str, object]:
    """Verify all 53 canonical landmark IDs against gnm_head.npz mirror_indices & masks."""
    vids = CANONICAL_53_VIDS
    n_verts = len(gnm.template_mm)
    assert len(vids) == 53, f"Expected 53 landmarks, got {len(vids)}"
    assert len(set(vids.tolist())) == 53, "Duplicate vertex IDs in canonical 53 landmarks"
    assert int(vids.min()) >= 0 and int(vids.max()) < n_verts, "Landmark ID out of bounds"

    hm = gnm.group_mask("hockey_mask")
    skin_ext = gnm.group_mask("skin_exterior")
    assert bool(hm[vids].all()), "All 53 landmarks must belong to hockey_mask"
    assert bool(skin_ext[vids].all()), "All 53 landmarks must belong to skin_exterior"

    vid_to_slot = {int(v): i for i, v in enumerate(vids)}
    max_sym_err_mm = 0.0
    midline_count = 0
    pair_count = 0
    for slot, vid in enumerate(vids):
        mvid = int(gnm.mirror_indices[vid])
        if mvid not in vid_to_slot:
            raise ValueError(f"Landmark slot {slot} ({CANONICAL_53_NAMES[slot]}, v={vid}) mirror {mvid} missing")
        p = gnm.template_mm[vid]
        mp = gnm.template_mm[mvid]
        sym_err = float(np.linalg.norm(np.array([-p[0], p[1], p[2]]) - mp))
        max_sym_err_mm = max(max_sym_err_mm, sym_err)
        if mvid == int(vid):
            midline_count += 1
            if abs(p[0]) > 0.25:
                raise ValueError(f"Midline landmark v={vid} has |x|={abs(p[0]):.3f}mm > 0.25mm")
        else:
            pair_count += 1
            if int(gnm.mirror_indices[mvid]) != int(vid):
                raise ValueError(f"mirror_indices not an involution at {vid} <-> {mvid}")
            if sym_err > 0.35:
                raise ValueError(f"Mirror symmetry error {sym_err:.3f}mm > 0.35mm for {vid} <-> {mvid}")

    assert midline_count == 5 and pair_count == 48, f"Expected 5 midline + 24 pairs, got {midline_count}/{pair_count}"
    return {
        "count": 53,
        "midline_count": midline_count,
        "symmetric_pairs": pair_count // 2,
        "max_mirror_sym_err_mm": round(max_sym_err_mm, 4),
        "all_in_hockey_mask": True,
        "all_mirror_closed": True,
    }


# ---------------------------------------------------------------------------
# Facial Skin Mask Extraction (~4.4k Quads Retaining Original GNM v4 IDs)
# ---------------------------------------------------------------------------

@dataclass
class SkinMask:
    rest_pos_mm: np.ndarray        # (M, 3) float64 fitted (or template) rest positions in mm
    gnm_template_mm: np.ndarray    # (M, 3) float64 original GNM rest template positions in mm
    quads: np.ndarray              # (Q, 4) int32 local vertex indices
    tris: np.ndarray               # (2*Q, 3) int32 local vertex indices (CCW outward)
    tri_orig_qid: np.ndarray       # (2*Q,) uint32 original GNM quad index for each triangle
    orig_gnm_vid: np.ndarray       # (M,) uint32 original GNM vertex IDs
    orig_gnm_qid: np.ndarray       # (Q,) uint32 original GNM quad IDs
    region_id: np.ndarray          # (M,) uint32 compact anatomical region ID (0..6)
    border_weight: np.ndarray      # (M,) float32 [0, 1] outer-perimeter feathering (1 inside & eyes/lips)
    landmark_local_idx: np.ndarray # (53,) uint32 local mask vertex indices for the 53 landmarks


def _extract_outer_boundary_weights(n_verts: int, quads: np.ndarray, feather_rings: float = 3.5) -> np.ndarray:
    """Compute smooth [0, 1] fade from the outer facial mask perimeter while keeping interior
    eyelid/mouth loops at 1.0."""
    # Directed half-edges from CCW quads; boundary edges have no reverse half-edge.
    edges = np.concatenate(
        [
            quads[:, [0, 1]],
            quads[:, [1, 2]],
            quads[:, [2, 3]],
            quads[:, [3, 0]],
        ],
        axis=0,
    )
    edge_set = set(map(tuple, edges.tolist()))
    boundary_next: Dict[int, List[int]] = {}
    adj: List[List[int]] = [[] for _ in range(n_verts)]
    for u, v in edges.tolist():
        adj[u].append(v)
        adj[v].append(u)
        if (v, u) not in edge_set:
            boundary_next.setdefault(u, []).append(v)
            boundary_next.setdefault(v, []).append(u)

    # Partition boundary vertices into connected loops; the largest loop is the outer face border.
    visited = set()
    loops: List[List[int]] = []
    for start in boundary_next:
        if start in visited:
            continue
        comp: List[int] = []
        stack = [start]
        visited.add(start)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for nb in boundary_next.get(cur, ()):
                if nb not in visited:
                    visited.add(nb)
                    stack.append(nb)
        loops.append(comp)

    if not loops:
        return np.ones(n_verts, dtype=np.float32)

    outer_loop = max(loops, key=len)
    hop = np.full(n_verts, 10**6, dtype=np.int32)
    frontier = list(outer_loop)
    for v in frontier:
        hop[v] = 0
    cur_hop = 0
    while frontier and cur_hop < int(np.ceil(feather_rings)) + 1:
        nxt: List[int] = []
        cur_hop += 1
        for u in frontier:
            for v in adj[u]:
                if hop[v] > cur_hop:
                    hop[v] = cur_hop
                    nxt.append(v)
        frontier = nxt

    t = np.clip(hop.astype(np.float64) / max(feather_rings, 1e-3), 0.0, 1.0)
    # Cubic smoothstep: 0 at outer border ring, 1 at >= feather_rings inward, 1 on eye/lip holes.
    return (t * t * (3.0 - 2.0 * t)).astype(np.float32)


def extract_skin_mask(gnm: GnmHeadModel, trim_outer_ring: bool = False) -> SkinMask:
    """Extract the GNM Head v4 facial Skin Mask (~4,430 quads, or ~4,224 if trim_outer_ring=True)
    retaining original GNM vertex & quad IDs."""
    hm = gnm.group_mask("hockey_mask")
    keep_quad = hm[gnm.quads].all(axis=1)

    if trim_outer_ring:
        # Optional 1-ring outer perimeter trim to ~4.2k quads while never dropping any of the 53 landmarks.
        q_init = gnm.quads[keep_quad]
        verts_init = np.unique(q_init)
        remap_tmp = np.full(len(gnm.template_mm), -1, dtype=np.int32)
        remap_tmp[verts_init] = np.arange(len(verts_init), dtype=np.int32)
        bw_tmp = _extract_outer_boundary_weights(len(verts_init), remap_tmp[q_init], feather_rings=1.0)
        outer_global = set(verts_init[bw_tmp < 0.01].tolist()) - set(CANONICAL_53_VIDS.tolist())
        touch_outer = np.isin(gnm.quads, list(outer_global)).any(axis=1)
        keep_quad = keep_quad & ~touch_outer

    orig_qid = np.flatnonzero(keep_quad).astype(np.uint32)
    q_global = gnm.quads[keep_quad]
    orig_vid = np.unique(q_global).astype(np.uint32)

    global_to_local = np.full(len(gnm.template_mm), -1, dtype=np.int32)
    global_to_local[orig_vid] = np.arange(len(orig_vid), dtype=np.int32)
    q_local = global_to_local[q_global].astype(np.int32)

    # Split each CCW outward quad (q0, q1, q2, q3) into (q0, q1, q2) and (q0, q2, q3).
    n_q = len(q_local)
    tris = np.empty((2 * n_q, 3), dtype=np.int32)
    tris[0::2] = q_local[:, [0, 1, 2]]
    tris[1::2] = q_local[:, [0, 2, 3]]
    tri_orig_qid = np.repeat(orig_qid, 2).astype(np.uint32)

    # Assign compact region ID (0..6) from GNM's 20 official anatomical groups.
    # Priority ordering resolves overlap at borders cleanly (lips > orbital > nose > brow > cheek > jaw).
    region_priority = [6, 3, 0, 2, 1, 5, 4]
    region_id = np.zeros(len(orig_vid), dtype=np.uint32)
    for rid in region_priority:
        for gname, mapped_rid in GNM_GROUP_TO_REGION.items():
            if mapped_rid == rid:
                gmask = gnm.group_mask(gname)[orig_vid]
                region_id[gmask] = rid

    lm_local = global_to_local[CANONICAL_53_VIDS]
    if (lm_local < 0).any():
        missing = CANONICAL_53_VIDS[lm_local < 0].tolist()
        raise RuntimeError(f"Canonical landmarks excluded from Skin Mask: {missing}")

    border_weight = _extract_outer_boundary_weights(len(orig_vid), q_local, feather_rings=3.5)
    tpl = gnm.template_mm[orig_vid].copy()
    return SkinMask(
        rest_pos_mm=tpl.copy(),
        gnm_template_mm=tpl,
        quads=q_local,
        tris=tris,
        tri_orig_qid=tri_orig_qid,
        orig_gnm_vid=orig_vid,
        orig_gnm_qid=orig_qid,
        region_id=region_id,
        border_weight=border_weight,
        landmark_local_idx=lm_local.astype(np.uint32),
    )


# ---------------------------------------------------------------------------
# Geometry Helpers (Normals, Closest-Point-on-Triangles, Mesh Loaders)
# ---------------------------------------------------------------------------

def compute_vertex_normals(verts: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """Area-weighted smooth vertex normals (unit vectors)."""
    v0 = verts[tris[:, 0]]
    v1 = verts[tris[:, 1]]
    v2 = verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    vn = np.zeros_like(verts, dtype=np.float64)
    np.add.at(vn, tris[:, 0], fn)
    np.add.at(vn, tris[:, 1], fn)
    np.add.at(vn, tris[:, 2], fn)
    lens = np.linalg.norm(vn, axis=1, keepdims=True)
    return np.where(lens > 1e-12, vn / np.maximum(lens, 1e-12), np.array([0.0, 0.0, 1.0]))


def compute_tri_normals_and_centroids(verts: np.ndarray, tris: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
    fn = np.cross(b - a, c - a)
    lens = np.linalg.norm(fn, axis=1, keepdims=True)
    n = np.where(lens > 1e-12, fn / np.maximum(lens, 1e-12), np.array([0.0, 0.0, 1.0]))
    centroids = (a + b + c) / 3.0
    return n, centroids


def closest_points_on_triangles_batch(
    pts: np.ndarray, a: np.ndarray, b: np.ndarray, c: np.ndarray
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Exact Ericson Voronoi-region closest point on triangle (a, b, c) for batched (N, K, 3) arrays.

    Returns: (closest_pts, bary_u, bary_v, dist_sq) where closest_pts = (1-u-v)*a + u*b + v*c.
    """
    ab = b - a
    ac = c - a
    ap = pts - a

    d1 = np.einsum("...i,...i->...", ab, ap)
    d2 = np.einsum("...i,...i->...", ac, ap)

    bp = pts - b
    d3 = np.einsum("...i,...i->...", ab, bp)
    d4 = np.einsum("...i,...i->...", ac, bp)

    cp = pts - c
    d5 = np.einsum("...i,...i->...", ab, cp)
    d6 = np.einsum("...i,...i->...", ac, cp)

    vc = d1 * d4 - d3 * d2
    vb = d5 * d2 - d1 * d6
    va = d3 * d6 - d5 * d4

    # Default: inside triangle face (Voronoi region ABC)
    denom_face = np.maximum(va + vb + vc, 1e-18)
    u = vb / denom_face
    v = vc / denom_face

    # Region A (vertex a)
    m_a = (d1 <= 0.0) & (d2 <= 0.0)
    u = np.where(m_a, 0.0, u)
    v = np.where(m_a, 0.0, v)

    # Region B (vertex b)
    m_b = (~m_a) & (d3 >= 0.0) & (d4 <= d3)
    u = np.where(m_b, 1.0, u)
    v = np.where(m_b, 0.0, v)

    # Region AB (edge a-b)
    m_ab = (~m_a) & (~m_b) & (vc <= 0.0) & (d1 >= 0.0) & (d3 <= 0.0)
    u_ab = d1 / np.maximum(d1 - d3, 1e-18)
    u = np.where(m_ab, u_ab, u)
    v = np.where(m_ab, 0.0, v)

    # Region C (vertex c)
    m_c = (~m_a) & (~m_b) & (~m_ab) & (d6 >= 0.0) & (d5 <= d6)
    u = np.where(m_c, 0.0, u)
    v = np.where(m_c, 1.0, v)

    # Region AC (edge a-c)
    m_ac = (~m_a) & (~m_b) & (~m_ab) & (~m_c) & (vb <= 0.0) & (d2 >= 0.0) & (d6 <= 0.0)
    v_ac = d2 / np.maximum(d2 - d6, 1e-18)
    u = np.where(m_ac, 0.0, u)
    v = np.where(m_ac, v_ac, v)

    # Region BC (edge b-c)
    m_bc = (
        (~m_a)
        & (~m_b)
        & (~m_ab)
        & (~m_c)
        & (~m_ac)
        & (va <= 0.0)
        & ((d4 - d3) >= 0.0)
        & ((d5 - d6) >= 0.0)
    )
    w_bc = (d4 - d3) / np.maximum((d4 - d3) + (d5 - d6), 1e-18)
    u = np.where(m_bc, 1.0 - w_bc, u)
    v = np.where(m_bc, w_bc, v)

    u = np.clip(u, 0.0, 1.0)
    v = np.clip(v, 0.0, 1.0 - u)
    w = 1.0 - u - v
    closest = w[..., None] * a + u[..., None] * b + v[..., None] * c
    diff = pts - closest
    dist_sq = np.einsum("...i,...i->...", diff, diff)
    return closest, u, v, dist_sq


def query_closest_surface_points(
    query_pts: np.ndarray,
    surf_verts: np.ndarray,
    surf_tris: np.ndarray,
    k_candidates: int = 24,
    query_normals: Optional[np.ndarray] = None,
    normal_weight_mm: float = 0.0,
    chunk_size: int = 4096,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Find closest triangle and clamped barycentric (u, v) on a triangle mesh for each query point.

    Returns: (tri_idx, closest_pts, bary_u, bary_v, dist_mm)
    """
    tri_n, tri_c = compute_tri_normals_and_centroids(surf_verts, surf_tris)
    tree = cKDTree(tri_c)
    k = min(k_candidates, len(surf_tris))

    n_q = len(query_pts)
    out_tri = np.empty(n_q, dtype=np.int32)
    out_pts = np.empty((n_q, 3), dtype=np.float64)
    out_u = np.empty(n_q, dtype=np.float64)
    out_v = np.empty(n_q, dtype=np.float64)
    out_dist = np.empty(n_q, dtype=np.float64)

    for start in range(0, n_q, chunk_size):
        end = min(start + chunk_size, n_q)
        p = query_pts[start:end]
        _, cand = tree.query(p, k=k)
        if k == 1:
            cand = cand[:, None]
        a = surf_verts[surf_tris[cand, 0]]
        b = surf_verts[surf_tris[cand, 1]]
        c = surf_verts[surf_tris[cand, 2]]
        cp, u, v, dsq = closest_points_on_triangles_batch(p[:, None, :], a, b, c)
        dist = np.sqrt(np.maximum(dsq, 0.0))

        if query_normals is not None and normal_weight_mm > 0.0:
            qn = query_normals[start:end, None, :]
            cn = tri_n[cand]
            ndot = np.einsum("ijk,ijk->ij", qn, cn)
            score = dist + normal_weight_mm * np.maximum(0.0, 0.35 - ndot)
        else:
            score = dist

        best = np.argmin(score, axis=1)
        rows = np.arange(end - start)
        out_tri[start:end] = cand[rows, best]
        out_pts[start:end] = cp[rows, best]
        out_u[start:end] = u[rows, best]
        out_v[start:end] = v[rows, best]
        out_dist[start:end] = dist[rows, best]

    return out_tri, out_pts, out_u, out_v, out_dist


def load_obj_mesh(path: Path, scale: float = 1.0) -> Tuple[np.ndarray, np.ndarray]:
    verts: List[List[float]] = []
    tris: List[List[int]] = []
    with path.open("r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("v "):
                parts = line.split()
                verts.append([float(parts[1]) * scale, float(parts[2]) * scale, float(parts[3]) * scale])
            elif line.startswith("f "):
                parts = line.split()[1:]
                idx = []
                for tok in parts:
                    vi = int(tok.split("/")[0])
                    idx.append(vi - 1 if vi > 0 else len(verts) + vi)
                for k in range(1, len(idx) - 1):
                    tris.append([idx[0], idx[k], idx[k + 1]])
    return np.asarray(verts, dtype=np.float64), np.asarray(tris, dtype=np.int32)


def load_target_mesh(path: Path, units: str = "mm") -> Tuple[np.ndarray, np.ndarray, Optional[np.ndarray]]:
    scale = 1000.0 if units == "m" else 1.0
    suffix = path.suffix.lower()
    if suffix == ".obj":
        v, t = load_obj_mesh(path, scale=scale)
        return v, t, None
    if suffix == ".npz":
        with np.load(path, allow_pickle=False) as d:
            v_key = next(k for k in ("vertices", "positions", "verts", "template_vertex_positions") if k in d)
            v = d[v_key].astype(np.float64) * scale
            if "triangles" in d:
                t = d["triangles"].astype(np.int32)
            elif "tris" in d:
                t = d["tris"].astype(np.int32)
            elif "quads" in d:
                q = d["quads"].astype(np.int32)
                t = np.vstack([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])
            else:
                raise KeyError(f"NPZ {path} has neither triangles nor quads")
            lm = d["landmarks_53"].astype(np.float64) * scale if "landmarks_53" in d else None
            return v, t, lm
    raise ValueError(f"Unsupported sculpt format: {path} (expected .obj or .npz)")


def load_landmarks_53(path: Path, units: str = "mm") -> np.ndarray:
    scale = 1000.0 if units == "m" else 1.0
    suffix = path.suffix.lower()
    if suffix == ".json":
        obj = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(obj, dict):
            if "landmarks_53" in obj:
                pts = np.asarray(obj["landmarks_53"], dtype=np.float64)
            else:
                pts = np.asarray([obj[name] for name in CANONICAL_53_NAMES], dtype=np.float64)
        else:
            pts = np.asarray(obj, dtype=np.float64)
    elif suffix == ".pp":
        # MeshLab PickPoints XML (.pp)
        root = ET.parse(path).getroot()
        pts_list = []
        for elem in root.findall(".//point"):
            pts_list.append([float(elem.attrib["x"]), float(elem.attrib["y"]), float(elem.attrib["z"])])
        pts = np.asarray(pts_list, dtype=np.float64)
    elif suffix == ".npy":
        pts = np.load(path).astype(np.float64)
    elif suffix == ".npz":
        with np.load(path, allow_pickle=False) as d:
            key = next(k for k in ("landmarks_53", "landmarks", "points") if k in d)
            pts = d[key].astype(np.float64)
    else:
        raise ValueError(f"Unsupported landmark file format: {path}")
    if pts.shape != (53, 3):
        raise ValueError(f"Expected 53x3 landmarks, got {pts.shape} from {path}")
    return pts * scale


# ---------------------------------------------------------------------------
# Synthetic Non-GNM Creature Sculpt (Exaggerated Snout + Horns + Relief Scars)
# ---------------------------------------------------------------------------

def _make_icosphere(subdivisions: int = 5) -> Tuple[np.ndarray, np.ndarray]:
    """Generate a watertight unit icosphere (subdiv=5 -> 10,242 verts, 20,480 CCW tris)."""
    phi = (1.0 + np.sqrt(5.0)) * 0.5
    verts = np.array(
        [
            [-1, phi, 0], [1, phi, 0], [-1, -phi, 0], [1, -phi, 0],
            [0, -1, phi], [0, 1, phi], [0, -1, -phi], [0, 1, -phi],
            [phi, 0, -1], [phi, 0, 1], [-phi, 0, -1], [-phi, 0, 1],
        ],
        dtype=np.float64,
    )
    verts /= np.linalg.norm(verts, axis=1, keepdims=True)
    tris = np.array(
        [
            [0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
            [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
            [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
            [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
        ],
        dtype=np.int32,
    )
    for _ in range(subdivisions):
        edge_mid: Dict[Tuple[int, int], int] = {}
        new_verts = verts.tolist()
        new_tris = []

        def midpoint(i: int, j: int) -> int:
            key = (i, j) if i < j else (j, i)
            idx = edge_mid.get(key)
            if idx is None:
                m = 0.5 * (verts[i] + verts[j])
                m /= np.linalg.norm(m)
                idx = len(new_verts)
                new_verts.append(m.tolist())
                edge_mid[key] = idx
            return idx

        for a, b, c in tris.tolist():
            ab = midpoint(a, b)
            bc = midpoint(b, c)
            ca = midpoint(c, a)
            new_tris.extend([[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]])
        verts = np.asarray(new_verts, dtype=np.float64)
        tris = np.asarray(new_tris, dtype=np.int32)
    return verts, tris


def _creature_warp_field(p_mm: np.ndarray) -> np.ndarray:
    """Smooth analytic beast/goat facial warp applied in GNM mm space:
    protruding snout (+36 mm Z), double-curved upper lip, wide brow shelf, sculpted cheek relief."""
    x, y, z = p_mm[:, 0], p_mm[:, 1], p_mm[:, 2]
    anterior = np.clip((z - 65.0) / 55.0, 0.0, 1.0)
    anterior = anterior * anterior * (3.0 - 2.0 * anterior)

    # 1. Exaggerated goat/beast muzzle & protruding snout (+36 mm Z, slight downward tilt)
    snout_env = np.exp(-((x / 36.0) ** 2 + ((y - 248.0) / 34.0) ** 2)) * anterior
    dz_snout = 36.0 * snout_env
    dy_snout = -6.5 * snout_env
    dx_snout = -0.14 * x * snout_env  # taper into a protruding muzzle

    # 2. Double-curved goat upper lip ridge
    lip_cleft = np.exp(-((y - 238.0) / 8.0) ** 2) * (
        np.exp(-((abs(x) - 11.0) / 7.5) ** 2) - 0.65 * np.exp(-(x / 4.2) ** 2)
    ) * anterior
    dz_lip = 4.5 * lip_cleft

    # 3. Heavy supraorbital brow shelf (+10.5 mm forward, +4 mm wider)
    brow_env = np.exp(-(((abs(x) - 27.0) / 26.0) ** 2 + ((y - 318.0) / 13.0) ** 2)) * anterior
    dz_brow = 10.5 * brow_env
    dy_brow = 3.2 * brow_env

    # 4. Sculpted high-frequency cheek scar / ridge (+2.5 mm local relief on +X cheek)
    scar_dist = np.abs((x - 36.0) + 0.35 * (y - 266.0))
    scar_len = np.exp(-((y - 266.0) / 18.0) ** 2)
    dz_scar = 2.5 * np.exp(-(scar_dist / 3.2) ** 2) * scar_len * anterior

    # 5. Angular beast jaw flare
    jaw_env = np.exp(-(((abs(x) - 52.0) / 20.0) ** 2 + ((y - 210.0) / 22.0) ** 2))
    dx_jaw = np.sign(x) * 6.0 * jaw_env
    dy_jaw = -4.0 * np.exp(-((x / 24.0) ** 2 + ((y - 194.0) / 16.0) ** 2))

    out = p_mm.copy()
    out[:, 0] += dx_snout + dx_jaw
    out[:, 1] += dy_snout + dy_brow + dy_jaw
    out[:, 2] += dz_snout + dz_lip + dz_brow + dz_scar
    return out


def _add_cranial_horns(verts: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Extrude two dramatic curved horns (+58 mm) off the upper cranium above the brows.
    Returns (horned_verts, horn_mask_bool)."""
    out = verts.copy()
    horn_mask = np.zeros(len(verts), dtype=bool)
    for side in (-1.0, 1.0):
        base = np.array([side * 42.0, 354.0, 68.0], dtype=np.float64)
        rel = out - base
        # Radial footprint in plane perpendicular to horn launch axis
        axis0 = np.array([side * 0.42, 0.84, -0.34], dtype=np.float64)
        axis0 /= np.linalg.norm(axis0)
        proj = np.einsum("ij,j->i", rel, axis0)
        perp = rel - proj[:, None] * axis0
        r = np.linalg.norm(perp, axis=1)
        # Smooth cone-horn profile only on the upper cranial dome facing outward
        t = np.clip(1.0 - r / 20.0, 0.0, 1.0)
        cone = (t * t) * (proj > -18.0)
        # Curved horn sweep: up + out + sweeping backward at the tip
        length_mm = 58.0 * (cone ** 0.85)
        curve_dir = np.column_stack(
            [
                np.full(len(verts), side * 0.48),
                0.86 - 0.35 * cone,
                -0.25 - 0.48 * cone,
            ]
        )
        curve_dir /= np.linalg.norm(curve_dir, axis=1, keepdims=True)
        out += length_mm[:, None] * curve_dir
        horn_mask |= length_mm > 22.0
    return out, horn_mask


@dataclass
class SyntheticCreatureSculpt:
    verts_mm: np.ndarray          # (N_sculpt, 3) float64 mm (non-GNM icosphere topology!)
    tris: np.ndarray              # (T_sculpt, 3) int32
    landmarks_53_mm: np.ndarray   # (53, 3) float64 mm on creature surface
    horn_tip_mask: np.ndarray     # (N_sculpt,) bool (verts on protruding rigid horns)
    scar_relief_mask: np.ndarray  # (N_sculpt,) bool (verts on +2.5 mm sculpted cheek scar)
    rigid_scale: float
    rigid_rot: np.ndarray         # (3, 3)
    rigid_trans: np.ndarray       # (3,)


def generate_synthetic_creature_sculpt(
    gnm: GnmHeadModel, subdivisions: int = 5
) -> SyntheticCreatureSculpt:
    """Create a completely non-GNM-topology creature sculpt (10,242-vert subdivided icosphere)
    with an exaggerated +36 mm snout, +58 mm curved horns, +10.5 mm brow shelf, +2.5 mm cheek
    scar relief, and non-trivial rigid pose (scale 1.12x, yaw +8 deg, pitch -5 deg, shift)."""
    sphere_dirs, tris = _make_icosphere(subdivisions=subdivisions)

    # Wrap the unit icosphere tightly around GNM's exterior skin hull via spherical ray/nearest envelope,
    # creating a clean watertight head mesh with ZERO topological correspondence to GNM!
    ext_mask = gnm.group_mask("skin_exterior")
    ext_pts = gnm.template_mm[ext_mask]
    center = np.array([0.0, 265.0, 32.0], dtype=np.float64)
    ext_rel = ext_pts - center
    ext_r = np.linalg.norm(ext_rel, axis=1)
    ext_dir = ext_rel / np.maximum(ext_r[:, None], 1e-8)

    dir_tree = cKDTree(ext_dir)
    dists, nn_idx = dir_tree.query(sphere_dirs, k=8)
    w = 1.0 / np.maximum(dists, 1e-4) ** 2
    w /= w.sum(axis=1, keepdims=True)
    base_r = np.sum(w * ext_r[nn_idx], axis=1)
    base_verts = center + sphere_dirs * base_r[:, None]

    # Apply exaggerated creature facial warp + protruding cranial horns
    warped = _creature_warp_field(base_verts)
    horned, horn_tip_mask = _add_cranial_horns(warped)

    # Mark sculpted cheek-scar relief vertices before global rigid transform
    x0, y0, z0 = base_verts[:, 0], base_verts[:, 1], base_verts[:, 2]
    scar_dist = np.abs((x0 - 36.0) + 0.35 * (y0 - 266.0))
    scar_mask = (scar_dist < 2.2) & (np.abs(y0 - 266.0) < 12.0) & (z0 > 95.0)

    # Compute exact ground-truth 53 target landmarks through the SAME creature warp
    lm_gnm = gnm.template_mm[CANONICAL_53_VIDS]
    lm_warped = _creature_warp_field(lm_gnm)
    # Snap landmarks cleanly onto the creature mesh surface
    _, lm_snapped, _, _, _ = query_closest_surface_points(lm_warped, horned, tris, k_candidates=16)

    # Apply a non-trivial global similarity transform (scale=1.12, yaw=+8°, pitch=-5°, shift)
    # so Procrustes similarity alignment is genuinely tested!
    scale = 1.12
    yaw = np.deg2rad(8.0)
    pitch = np.deg2rad(-5.0)
    cy, sy = np.cos(yaw), np.sin(yaw)
    cp, sp = np.cos(pitch), np.sin(pitch)
    r_yaw = np.array([[cy, 0.0, sy], [0.0, 1.0, 0.0], [-sy, 0.0, cy]], dtype=np.float64)
    r_pitch = np.array([[1.0, 0.0, 0.0], [0.0, cp, -sp], [0.0, sp, cp]], dtype=np.float64)
    rot = r_yaw @ r_pitch
    trans = np.array([14.0, -22.0, 9.0], dtype=np.float64)

    verts_final = scale * np.einsum("ij,kj->ik", horned, rot) + trans
    lm_final = scale * np.einsum("ij,kj->ik", lm_snapped, rot) + trans

    return SyntheticCreatureSculpt(
        verts_mm=verts_final,
        tris=tris,
        landmarks_53_mm=lm_final,
        horn_tip_mask=horn_tip_mask,
        scar_relief_mask=scar_mask,
        rigid_scale=scale,
        rigid_rot=rot,
        rigid_trans=trans,
    )


# ---------------------------------------------------------------------------
# Step 3: Automated 53-Landmark Procrustes + RBF + Projection + Relaxation Fit
# ---------------------------------------------------------------------------

def fit_similarity_procrustes(
    src_pts: np.ndarray, dst_pts: np.ndarray
) -> Tuple[float, np.ndarray, np.ndarray]:
    """Umeyama optimal similarity transform (scale s > 0, proper rotation R in SO(3), t)
    minimizing sum || s * R @ src_i + t - dst_i ||^2."""
    src_mean = src_pts.mean(axis=0)
    dst_mean = dst_pts.mean(axis=0)
    x = src_pts - src_mean
    y = dst_pts - dst_mean
    cov = (y.T @ x) / len(src_pts)
    u, singular, vt = np.linalg.svd(cov)
    s_sign = np.ones(3, dtype=np.float64)
    if np.linalg.det(u) * np.linalg.det(vt) < 0.0:
        s_sign[2] = -1.0
    rot = u @ np.diag(s_sign) @ vt
    var_x = float(np.sum(x * x) / len(src_pts))
    scale = float(np.sum(singular * s_sign) / max(var_x, 1e-12))
    trans = dst_mean - scale * (rot @ src_mean)
    return scale, rot, trans


def fit_rbf_warp(
    src_ctrl: np.ndarray,
    dst_ctrl: np.ndarray,
    query_pts: np.ndarray,
    reg: float = 1e-2,
) -> np.ndarray:
    """3D biharmonic polyharmonic spline RBF warp phi(r) = r with affine polynomial reproduction."""
    k = len(src_ctrl)
    # Pairwise distances between control points
    diff_cc = src_ctrl[:, None, :] - src_ctrl[None, :, :]
    phi_cc = np.linalg.norm(diff_cc, axis=2) + reg * np.eye(k, dtype=np.float64)
    poly_c = np.hstack([np.ones((k, 1), dtype=np.float64), src_ctrl])

    lhs = np.zeros((k + 4, k + 4), dtype=np.float64)
    lhs[:k, :k] = phi_cc
    lhs[:k, k:] = poly_c
    lhs[k:, :k] = poly_c.T

    rhs = np.zeros((k + 4, 3), dtype=np.float64)
    rhs[:k] = dst_ctrl - src_ctrl
    weights = np.linalg.solve(lhs, rhs)
    w_rbf = weights[:k]
    w_aff = weights[k:]

    diff_qc = query_pts[:, None, :] - src_ctrl[None, :, :]
    phi_qc = np.linalg.norm(diff_qc, axis=2)
    poly_q = np.hstack([np.ones((len(query_pts), 1), dtype=np.float64), query_pts])
    disp = np.einsum("ij,jk->ik", phi_qc, w_rbf) + np.einsum("ij,jk->ik", poly_q, w_aff)
    return query_pts + disp


def _build_uniform_laplacian_neighbors(n_verts: int, quads: np.ndarray) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Build CSR adjacency arrays for fast vectorized uniform Laplacian relaxation."""
    adj: List[set] = [set() for _ in range(n_verts)]
    for q in quads.tolist():
        for k in range(4):
            a, b = q[k], q[(k + 1) % 4]
            adj[a].add(b)
            adj[b].add(a)
    src_list = []
    dst_list = []
    deg = np.zeros(n_verts, dtype=np.float64)
    for u, nbs in enumerate(adj):
        deg[u] = max(len(nbs), 1)
        for v in nbs:
            src_list.append(u)
            dst_list.append(v)
    return (
        np.asarray(src_list, dtype=np.int32),
        np.asarray(dst_list, dtype=np.int32),
        deg,
    )


def fit_skin_mask_to_sculpt(
    mask: SkinMask,
    target_verts: np.ndarray,
    target_tris: np.ndarray,
    target_landmarks_53: np.ndarray,
    relax_iters: int = 6,
    capture_radius_mm: float = 28.0,
) -> Tuple[SkinMask, Dict[str, object]]:
    """Step 3: Non-rigid fit of GNM facial Skin Mask onto any target sculpt.

    Pipeline:
      1. Umeyama similarity Procrustes on the 53 landmark pairs.
      2. Smooth 3D biharmonic RBF landmark warp.
      3. Constrained surface projection + tangential Laplacian relaxation (53 landmarks pinned).
    """
    src_lm = mask.gnm_template_mm[mask.landmark_local_idx]
    scale, rot, trans = fit_similarity_procrustes(src_lm, target_landmarks_53)

    # 1. Similarity alignment
    pos = scale * np.einsum("ij,kj->ik", mask.gnm_template_mm, rot) + trans
    lm_rigid = pos[mask.landmark_local_idx]
    rigid_lm_rmse = float(np.sqrt(np.mean(np.sum((lm_rigid - target_landmarks_53) ** 2, axis=1))))

    # 2. Biharmonic RBF warp
    pos = fit_rbf_warp(lm_rigid, target_landmarks_53, pos, reg=1e-2)
    lm_rbf = pos[mask.landmark_local_idx]
    rbf_lm_rmse = float(np.sqrt(np.mean(np.sum((lm_rbf - target_landmarks_53) ** 2, axis=1))))

    # 3. Fold-safe constrained surface projection + tangential Laplacian relaxation
    pinned = np.zeros(len(pos), dtype=bool)
    pinned[mask.landmark_local_idx] = True
    free = ~pinned
    nb_src, nb_dst, deg = _build_uniform_laplacian_neighbors(len(pos), mask.quads)
    target_tri_n, _ = compute_tri_normals_and_centroids(target_verts, target_tris)
    ref_tri_n, _ = compute_tri_normals_and_centroids(pos, mask.tris)

    for it in range(relax_iters):
        prev_pos = pos.copy()
        mask_n = compute_vertex_normals(pos, mask.tris)
        tri_idx, closest, _, _, dist = query_closest_surface_points(
            pos,
            target_verts,
            target_tris,
            k_candidates=20,
            query_normals=mask_n,
            normal_weight_mm=6.0,
        )
        # Smooth alignment gate: project exterior-facing facial vertices cleanly while
        # avoiding snapping recessed eyelid/nostril interior pockets across creases.
        ndot = np.einsum("ij,ij->i", mask_n, target_tri_n[tri_idx])
        align_t = np.clip((ndot - 0.35) / 0.40, 0.0, 1.0)
        align_w = align_t * align_t * (3.0 - 2.0 * align_t)
        valid_proj = free & (dist <= capture_radius_mm * max(scale, 1.0)) & (align_w > 0.0)
        alpha_base = 0.55 if it < relax_iters - 1 else 0.78
        w_proj = (alpha_base * align_w[valid_proj])[:, None]
        pos[valid_proj] = (1.0 - w_proj) * pos[valid_proj] + w_proj * closest[valid_proj]

        # Tangential Laplacian relaxation on free vertices to preserve even quad flow
        nb_sum = np.zeros_like(pos)
        np.add.at(nb_sum, nb_src, pos[nb_dst])
        lap = nb_sum / deg[:, None] - pos
        n_cur = compute_vertex_normals(pos, mask.tris)
        lap_tan = lap - np.einsum("ij,ij->i", lap, n_cur)[:, None] * n_cur
        relax_step = 0.38 if it < relax_iters - 1 else 0.22
        pos[free] += relax_step * lap_tan[free]

        # Keep 53 landmarks exact
        pos[mask.landmark_local_idx] = target_landmarks_53

        # Fold-guard: revert any free vertex whose move would invert an incident triangle
        cur_tri_n, _ = compute_tri_normals_and_centroids(pos, mask.tris)
        cur_vn = compute_vertex_normals(pos, mask.tris)
        tri_avg = cur_vn[mask.tris[:, 0]] + cur_vn[mask.tris[:, 1]] + cur_vn[mask.tris[:, 2]]
        tri_avg /= np.maximum(np.linalg.norm(tri_avg, axis=1, keepdims=True), 1e-12)
        bad_tris = (np.einsum("ij,ij->i", cur_tri_n, tri_avg) < 0.05) | (
            np.einsum("ij,ij->i", cur_tri_n, ref_tri_n) < 0.0
        )
        if bad_tris.any():
            bad_verts = np.unique(mask.tris[bad_tris])
            bad_free = bad_verts[free[bad_verts]]
            pos[bad_free] = prev_pos[bad_free]

    # Final surface QA + wireframe fold audit
    _, final_cp, _, _, final_dist = query_closest_surface_points(
        pos, target_verts, target_tris, k_candidates=16
    )
    a, b, c = pos[mask.tris[:, 0]], pos[mask.tris[:, 1]], pos[mask.tris[:, 2]]
    areas = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)
    degenerate_tris = int((areas <= 1e-6).sum())

    # Check normal consistency vs smooth vertex normals (detects folded triangles)
    tri_n, _ = compute_tri_normals_and_centroids(pos, mask.tris)
    v_n = compute_vertex_normals(pos, mask.tris)
    tri_avg_vn = v_n[mask.tris[:, 0]] + v_n[mask.tris[:, 1]] + v_n[mask.tris[:, 2]]
    tri_avg_vn /= np.maximum(np.linalg.norm(tri_avg_vn, axis=1, keepdims=True), 1e-12)
    folded_tris = int((np.einsum("ij,ij->i", tri_n, tri_avg_vn) < 0.0).sum())

    lm_err = np.linalg.norm(pos[mask.landmark_local_idx] - target_landmarks_53, axis=1)

    fitted = SkinMask(
        rest_pos_mm=pos,
        gnm_template_mm=mask.gnm_template_mm,
        quads=mask.quads,
        tris=mask.tris,
        tri_orig_qid=mask.tri_orig_qid,
        orig_gnm_vid=mask.orig_gnm_vid,
        orig_gnm_qid=mask.orig_gnm_qid,
        region_id=mask.region_id,
        border_weight=mask.border_weight,
        landmark_local_idx=mask.landmark_local_idx,
    )
    qa = {
        "procrustes_scale": round(scale, 6),
        "procrustes_lm_rmse_mm": round(rigid_lm_rmse, 4),
        "rbf_lm_rmse_mm": round(rbf_lm_rmse, 4),
        "final_lm_max_err_mm": round(float(lm_err.max()), 6),
        "surface_fit_rmse_mm": round(float(np.sqrt(np.mean(final_dist ** 2))), 4),
        "surface_fit_p95_mm": round(float(np.percentile(final_dist, 95)), 4),
        "mask_verts": int(len(pos)),
        "mask_quads": int(len(mask.quads)),
        "mask_tris": int(len(mask.tris)),
        "degenerate_tris": degenerate_tris,
        "folded_tris": folded_tris,
        "min_tri_area_mm2": round(float(areas.min()), 6),
    }
    return fitted, qa


# ---------------------------------------------------------------------------
# Step 5: GPU Skin Wrap Bind & Octahedral Encoding (Exact WGSL Parity)
# ---------------------------------------------------------------------------

def _safe_unit_f32(v: np.ndarray, fallback: Tuple[float, float, float]) -> np.ndarray:
    v32 = np.asarray(v, dtype=np.float32)
    l2 = np.sum(v32 * v32, axis=-1, keepdims=True)
    fb = np.broadcast_to(np.array(fallback, dtype=np.float32), v32.shape)
    return np.where(l2 > 1e-16, v32 / np.sqrt(np.maximum(l2, 1e-16)), fb).astype(np.float32)


def pack_oct_snorm16x2(normals_local: np.ndarray) -> np.ndarray:
    """Exact bit-for-bit match to `skin_wrap_oct_encode` in `stdlib/rig/skin_wrap.wgsl`."""
    n = _safe_unit_f32(normals_local, (0.0, 0.0, 1.0))
    denom = np.abs(n[:, 0]) + np.abs(n[:, 1]) + np.abs(n[:, 2])
    p = n[:, :2] / np.maximum(denom[:, None], np.float32(1e-8))
    neg = n[:, 2] < 0.0
    sx = np.where(p[:, 0] >= 0.0, 1.0, -1.0)
    sy = np.where(p[:, 1] >= 0.0, 1.0, -1.0)
    px = np.where(neg, (1.0 - np.abs(p[:, 1])) * sx, p[:, 0])
    py = np.where(neg, (1.0 - np.abs(p[:, 0])) * sy, p[:, 1])
    px = np.clip(px, -1.0, 1.0)
    py = np.clip(py, -1.0, 1.0)
    ix = np.rint(px * 32767.0).astype(np.int16).view(np.uint16).astype(np.uint32)
    iy = np.rint(py * 32767.0).astype(np.int16).view(np.uint16).astype(np.uint32)
    return (ix | (iy << 16)).astype(np.uint32)


def unpack_oct_snorm16x2(packed: np.ndarray) -> np.ndarray:
    """Exact bit-for-bit match to `skin_wrap_oct_decode` in `stdlib/rig/skin_wrap.wgsl`."""
    p_u32 = np.asarray(packed, dtype=np.uint32)
    ix = (p_u32 & 0xFFFF).astype(np.uint16).view(np.int16).astype(np.float32)
    iy = ((p_u32 >> 16) & 0xFFFF).astype(np.uint16).view(np.int16).astype(np.float32)
    px = np.clip(ix / 32767.0, -1.0, 1.0)
    py = np.clip(iy / 32767.0, -1.0, 1.0)
    nz = 1.0 - np.abs(px) - np.abs(py)
    neg = nz < 0.0
    sx = np.where(px >= 0.0, 1.0, -1.0)
    sy = np.where(py >= 0.0, 1.0, -1.0)
    nx = np.where(neg, (1.0 - np.abs(py)) * sx, px)
    ny = np.where(neg, (1.0 - np.abs(px)) * sy, py)
    return _safe_unit_f32(np.column_stack([nx, ny, nz]), (0.0, 0.0, 1.0))


def _tri_frame_f32(a: np.ndarray, b: np.ndarray, c: np.ndarray):
    """Exact float32 mirror of `skin_wrap_tri_frame` in `stdlib/rig/skin_wrap.wgsl`."""
    a = np.asarray(a, dtype=np.float32)
    b = np.asarray(b, dtype=np.float32)
    c = np.asarray(c, dtype=np.float32)
    e1 = b - a
    e2 = c - a
    e1_len = np.sqrt(np.sum(e1 * e1, axis=-1))
    t = _safe_unit_f32(e1, (1.0, 0.0, 0.0))
    n = _safe_unit_f32(np.cross(e1, e2), (0.0, 0.0, 1.0))
    bn = _safe_unit_f32(np.cross(n, t), (0.0, 1.0, 0.0))
    e2_t = np.sum(e2 * t, axis=-1)
    e2_b = np.sum(e2 * bn, axis=-1)
    return t, bn, n, np.maximum(e1_len, np.float32(1e-8)), e2_t, e2_b


def bake_skin_wrap_bind(
    sculpt_verts_mm: np.ndarray,
    sculpt_tris: np.ndarray,
    mask: SkinMask,
    relief_falloff_start_mm: float = 18.0,
    relief_falloff_end_mm: float = 34.0,
) -> Tuple[np.ndarray, np.ndarray]:
    """Bind every sculpt vertex onto the fitted Skin Mask in local tangent frames.

    Returns:
      binds: structured numpy array of dtype SKIN_WRAP_BIND_DTYPE (exact 32 bytes/vertex)
      sculpt_normals: (N_sculpt, 3) float32 unit normals at rest
    """
    sculpt_n = compute_vertex_normals(sculpt_verts_mm, sculpt_tris)
    tri_idx, closest, bary_u, bary_v, dist_mm = query_closest_surface_points(
        sculpt_verts_mm,
        mask.rest_pos_mm,
        mask.tris,
        k_candidates=24,
        query_normals=sculpt_n,
        normal_weight_mm=4.0,
    )

    t_v = mask.tris[tri_idx]
    a_r = mask.rest_pos_mm[t_v[:, 0]].astype(np.float32)
    b_r = mask.rest_pos_mm[t_v[:, 1]].astype(np.float32)
    c_r = mask.rest_pos_mm[t_v[:, 2]].astype(np.float32)
    ft, fb, fn, _, _, _ = _tri_frame_f32(a_r, b_r, c_r)

    u32 = bary_u.astype(np.float32)
    v32 = bary_v.astype(np.float32)
    w32 = (1.0 - u32 - v32).astype(np.float32)
    q_r = w32[:, None] * a_r + u32[:, None] * b_r + v32[:, None] * c_r
    d_r = sculpt_verts_mm.astype(np.float32) - q_r
    h_mm = np.sum(d_r * fn, axis=1).astype(np.float32)

    # Smooth mask weight = border_weight(tri) * radial distance falloff (keeps horns/neck rigid)
    bw = (
        w32 * mask.border_weight[t_v[:, 0]]
        + u32 * mask.border_weight[t_v[:, 1]]
        + v32 * mask.border_weight[t_v[:, 2]]
    )
    t_dist = np.clip(
        (dist_mm - relief_falloff_start_mm) / max(relief_falloff_end_mm - relief_falloff_start_mm, 1e-3),
        0.0,
        1.0,
    )
    dist_fade = 1.0 - (t_dist * t_dist * (3.0 - 2.0 * t_dist))
    mask_weight = np.clip(bw * dist_fade, 0.0, 1.0).astype(np.float32)

    # Region ID from the dominant barycentric vertex of the bound mask triangle (or 7 if rigid)
    bary_stack = np.column_stack([w32, u32, v32])
    dom_corner = np.argmax(bary_stack, axis=1)
    dom_vid = t_v[np.arange(len(tri_idx)), dom_corner]
    region_id = np.where(mask_weight > 0.05, mask.region_id[dom_vid], np.uint32(7)).astype(np.uint32)

    # Continuous rest tangent_twist: align local tangent with canonical head horizontal (+X projected
    # into the triangle tangent plane, fallback +Z near vertical side faces).
    ref_x = np.broadcast_to(np.array([1.0, 0.0, 0.0], dtype=np.float32), fn.shape)
    ref_z = np.broadcast_to(np.array([0.0, 0.0, 1.0], dtype=np.float32), fn.shape)
    use_z = np.abs(np.sum(ref_x * fn, axis=1, keepdims=True)) > 0.92
    ref_axis = np.where(use_z, ref_z, ref_x)
    ref_tan = _safe_unit_f32(ref_axis - np.sum(ref_axis * fn, axis=1, keepdims=True) * fn, (1.0, 0.0, 0.0))
    tangent_twist = np.arctan2(
        np.sum(ref_tan * fb, axis=1), np.sum(ref_tan * ft, axis=1)
    ).astype(np.float32)

    # Pack rest sculpt normal expressed in the rest triangle's local (t, b, n) frame.
    n0 = _safe_unit_f32(sculpt_n.astype(np.float32), (0.0, 0.0, 1.0))
    n_local = np.column_stack(
        [np.sum(n0 * ft, axis=1), np.sum(n0 * fb, axis=1), np.sum(n0 * fn, axis=1)]
    )
    rest_normal_oct = pack_oct_snorm16x2(n_local)

    binds = np.zeros(len(sculpt_verts_mm), dtype=SKIN_WRAP_BIND_DTYPE)
    binds["tri_idx"] = tri_idx.astype(np.uint32)
    binds["bary_u"] = u32
    binds["bary_v"] = v32
    binds["h_mm"] = h_mm
    binds["tangent_twist"] = tangent_twist
    binds["mask_weight"] = mask_weight
    binds["region_id"] = region_id
    binds["rest_normal_oct"] = rest_normal_oct
    return binds, n0


# ---------------------------------------------------------------------------
# Binary GPU Table Writers & Readers (`SkinWrapBind.bin` + `SkinMask.bin`)
# ---------------------------------------------------------------------------

def write_skin_wrap_bind_bin(path: Path, binds: np.ndarray) -> str:
    assert binds.dtype == SKIN_WRAP_BIND_DTYPE and binds.dtype.itemsize == 32
    raw = np.ascontiguousarray(binds).tobytes()
    path.write_bytes(raw)
    return hashlib.sha256(raw).hexdigest()


def read_skin_wrap_bind_bin(path: Path) -> np.ndarray:
    raw = path.read_bytes()
    if len(raw) % 32 != 0:
        raise ValueError(f"Invalid SkinWrapBind.bin size {len(raw)} (not a multiple of 32)")
    return np.frombuffer(raw, dtype=SKIN_WRAP_BIND_DTYPE).copy()


def write_skin_mask_bin(path: Path, mask: SkinMask) -> str:
    """Write 16-byte-aligned binary SkinMask.bin:
      Header (64 bytes):
        magic (4s = b"SKMK"), version (u32), n_verts (u32), n_quads (u32),
        n_tris (u32), n_landmarks (u32=53),
        off_rest_pos_vec4 (u32), off_vid_region_vec2u (u32),
        off_tris_vec4u (u32), off_landmarks_u32 (u32), reserved (6 x u32 = 24 bytes)
      Sections:
        rest_pos_vec4:     n_verts x vec4<f32> (x_mm, y_mm, z_mm, border_weight)
        vid_region_vec2u:  n_verts x vec2<u32> (orig_gnm_vid, region_id)  [padded to 16B]
        tris_vec4u:        n_tris  x vec4<u32> (i0, i1, i2, orig_gnm_qid)
        landmarks_u32:     53      x u32       (local mask vertex index)  [padded to 16B]
    """
    n_verts = len(mask.rest_pos_mm)
    n_quads = len(mask.quads)
    n_tris = len(mask.tris)
    n_lm = len(mask.landmark_local_idx)

    sec_pos = np.column_stack(
        [mask.rest_pos_mm.astype("<f4"), mask.border_weight.astype("<f4")]
    ).astype("<f4")
    sec_vr = np.column_stack(
        [mask.orig_gnm_vid.astype("<u4"), mask.region_id.astype("<u4")]
    ).astype("<u4")
    sec_tris = np.column_stack(
        [mask.tris.astype("<u4"), mask.tri_orig_qid.astype("<u4")]
    ).astype("<u4")
    sec_lm = mask.landmark_local_idx.astype("<u4")

    def pad16(b: bytes) -> bytes:
        rem = len(b) % 16
        return b if rem == 0 else b + b"\x00" * (16 - rem)

    b_pos = pad16(sec_pos.tobytes())
    b_vr = pad16(sec_vr.tobytes())
    b_tris = pad16(sec_tris.tobytes())
    b_lm = pad16(sec_lm.tobytes())

    off_pos = 64
    off_vr = off_pos + len(b_pos)
    off_tris = off_vr + len(b_vr)
    off_lm = off_tris + len(b_tris)

    header = struct.pack(
        "<4s15I",
        SKIN_MASK_MAGIC,
        SKIN_MASK_VERSION,
        n_verts,
        n_quads,
        n_tris,
        n_lm,
        off_pos,
        off_vr,
        off_tris,
        off_lm,
        0, 0, 0, 0, 0, 0,
    )
    assert len(header) == 64
    raw = header + b_pos + b_vr + b_tris + b_lm
    path.write_bytes(raw)
    return hashlib.sha256(raw).hexdigest()


def read_skin_mask_bin(path: Path) -> Dict[str, np.ndarray]:
    raw = path.read_bytes()
    vals = struct.unpack("<4s15I", raw[:64])
    magic, version, n_verts, n_quads, n_tris, n_lm, off_pos, off_vr, off_tris, off_lm = vals[:10]
    if magic != SKIN_MASK_MAGIC or version != SKIN_MASK_VERSION:
        raise ValueError(f"Invalid SkinMask.bin header: magic={magic!r}, version={version}")
    pos_bw = np.frombuffer(raw, dtype="<f4", count=n_verts * 4, offset=off_pos).reshape(n_verts, 4).copy()
    vr = np.frombuffer(raw, dtype="<u4", count=n_verts * 2, offset=off_vr).reshape(n_verts, 2).copy()
    tris_q = np.frombuffer(raw, dtype="<u4", count=n_tris * 4, offset=off_tris).reshape(n_tris, 4).copy()
    lm = np.frombuffer(raw, dtype="<u4", count=n_lm, offset=off_lm).copy()
    return {
        "rest_pos_mm": pos_bw[:, :3],
        "border_weight": pos_bw[:, 3],
        "orig_gnm_vid": vr[:, 0],
        "region_id": vr[:, 1],
        "tris": tris_q[:, :3],
        "tri_orig_qid": tris_q[:, 3],
        "landmark_local_idx": lm,
    }


# ---------------------------------------------------------------------------
# Step 6: Local-Frame GNM Expression Retargeting & Exact GPU Skin Wrap Mirror
# ---------------------------------------------------------------------------

def _vertex_tangent_frames_and_scale(verts: np.ndarray, tris: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    """Compute per-vertex orthonormal frame (N, 3, 3) [t, b, n] and mean incident edge length."""
    n = compute_vertex_normals(verts, tris)
    # Pick deterministic first incident neighbor per vertex to build a consistent tangent axis
    first_nb = np.full(len(verts), -1, dtype=np.int32)
    edge_sum = np.zeros(len(verts), dtype=np.float64)
    edge_cnt = np.zeros(len(verts), dtype=np.float64)
    for c0, c1 in ((0, 1), (1, 2), (2, 0)):
        u, v = tris[:, c0], tris[:, c1]
        elen = np.linalg.norm(verts[v] - verts[u], axis=1)
        np.add.at(edge_sum, u, elen)
        np.add.at(edge_cnt, u, 1.0)
        np.add.at(edge_sum, v, elen)
        np.add.at(edge_cnt, v, 1.0)
        unset = first_nb[u] < 0
        first_nb[u[unset]] = v[unset]

    nb_vec = verts[np.maximum(first_nb, 0)] - verts
    t = nb_vec - np.einsum("ij,ij->i", nb_vec, n)[:, None] * n
    t_len = np.linalg.norm(t, axis=1, keepdims=True)
    # Fallback axis if degenerate
    alt = np.where(np.abs(n[:, :1]) < 0.9, np.array([1.0, 0.0, 0.0]), np.array([0.0, 1.0, 0.0]))
    alt = alt - np.einsum("ij,ij->i", alt, n)[:, None] * n
    alt /= np.maximum(np.linalg.norm(alt, axis=1, keepdims=True), 1e-12)
    t = np.where(t_len > 1e-8, t / np.maximum(t_len, 1e-8), alt)
    b = np.cross(n, t)
    b /= np.maximum(np.linalg.norm(b, axis=1, keepdims=True), 1e-12)
    frames = np.stack([t, b, n], axis=2)  # columns are [t, b, n]
    mean_edge = edge_sum / np.maximum(edge_cnt, 1.0)
    return frames, mean_edge


def retarget_gnm_expression_to_mask(
    gnm: GnmHeadModel,
    mask: SkinMask,
    expr_383: np.ndarray,
    neutral_expr_383: Optional[np.ndarray] = None,
    scale_clamp: Tuple[float, float] = (0.5, 2.5),
) -> np.ndarray:
    """Retarget a 383-dim GNM expression vector onto the fitted creature Skin Mask via
    local surface tangent frames and clamped local edge-length scale adaptation."""
    e_net = np.asarray(expr_383, dtype=np.float64)
    if neutral_expr_383 is not None:
        e_net = e_net - np.asarray(neutral_expr_383, dtype=np.float64)
    if np.allclose(e_net, 0.0):
        return mask.rest_pos_mm.copy()

    basis_sub = gnm.expression_basis[:, mask.orig_gnm_vid, :].astype(np.float64)
    delta_gnm_mm = np.einsum("e,evc->vc", e_net, basis_sub) * 1000.0

    # Local frame & scale transfer from GNM template -> fitted creature Skin Mask
    f_gnm, s_gnm = _vertex_tangent_frames_and_scale(mask.gnm_template_mm, mask.tris)
    f_fit, s_fit = _vertex_tangent_frames_and_scale(mask.rest_pos_mm, mask.tris)
    ratio = np.clip(s_fit / np.maximum(s_gnm, 1e-3), scale_clamp[0], scale_clamp[1])

    # Express GNM delta in GNM vertex frame, rotate into creature vertex frame, scale by local ratio
    local_coords = np.einsum("nji,nj->ni", f_gnm, delta_gnm_mm)
    delta_fit = np.einsum("nij,nj->ni", f_fit, local_coords) * ratio[:, None]
    return mask.rest_pos_mm + delta_fit


def eval_skin_wrap_cpu(
    rest_pos_mm: np.ndarray,
    rest_normal: np.ndarray,
    binds: np.ndarray,
    mask_tris: np.ndarray,
    mask_rest_mm: np.ndarray,
    mask_posed_mm: np.ndarray,
    mask_scowl_mm: Optional[np.ndarray] = None,
    region_gains: Sequence[float] = (1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0),
    scowl_subtract: float = 0.0,
    baseline_mode: int = 0,
    max_delta_mm: float = 0.0,
    twist_gain: float = 1.0,
) -> Dict[str, np.ndarray]:
    """Exact float32 vectorized Python mirror of `skin_wrap_eval_with_scowl` in
    `stdlib/rig/skin_wrap.wgsl`."""
    gains_lut = np.asarray(region_gains, dtype=np.float32)
    tri_idx = binds["tri_idx"]
    t_v = mask_tris[tri_idx]

    a_r = mask_rest_mm[t_v[:, 0]].astype(np.float32)
    b_r = mask_rest_mm[t_v[:, 1]].astype(np.float32)
    c_r = mask_rest_mm[t_v[:, 2]].astype(np.float32)

    a_p = mask_posed_mm[t_v[:, 0]].astype(np.float32)
    b_p = mask_posed_mm[t_v[:, 1]].astype(np.float32)
    c_p = mask_posed_mm[t_v[:, 2]].astype(np.float32)

    if mask_scowl_mm is None:
        a_s, b_s, c_s = a_r, b_r, c_r
    else:
        a_s = mask_scowl_mm[t_v[:, 0]].astype(np.float32)
        b_s = mask_scowl_mm[t_v[:, 1]].astype(np.float32)
        c_s = mask_scowl_mm[t_v[:, 2]].astype(np.float32)

    gain = gains_lut[np.minimum(binds["region_id"], 7)][:, None]
    alpha = np.float32(np.clip(scowl_subtract, 0.0, 1.0))

    def drive_vert(rv: np.ndarray, pv: np.ndarray, sv: np.ndarray) -> np.ndarray:
        d_live = pv - rv
        if alpha > 0.0:
            d_scowl = sv - rv
            if baseline_mode == 1:
                d_net = d_live - alpha * d_scowl
            else:
                l2 = np.sum(d_scowl * d_scowl, axis=1, keepdims=True)
                proj = np.where(
                    l2 > 1e-10,
                    np.clip(np.sum(d_live * d_scowl, axis=1, keepdims=True) / np.maximum(l2, 1e-10), 0.0, 1.0),
                    0.0,
                )
                d_net = d_live - (alpha * proj) * d_scowl
        else:
            d_net = d_live
        delta = d_net * gain
        if max_delta_mm > 0.0:
            mag = np.linalg.norm(delta, axis=1, keepdims=True)
            delta = np.where(mag > max_delta_mm, delta * (max_delta_mm / np.maximum(mag, 1e-8)), delta)
        return (rv + delta).astype(np.float32)

    a_eff = drive_vert(a_r, a_p, a_s)
    b_eff = drive_vert(b_r, b_p, b_s)
    c_eff = drive_vert(c_r, c_p, c_s)

    fr_t, fr_b, fr_n, fr_e1, fr_e2t, fr_e2b = _tri_frame_f32(a_r, b_r, c_r)
    fp_t, fp_b, fp_n, fp_e1, fp_e2t, fp_e2b = _tri_frame_f32(a_eff, b_eff, c_eff)

    q0 = np.where(np.abs(fr_e2b) < 1e-8, np.float32(1e-8), fr_e2b)
    f00 = (fp_e1 / fr_e1).astype(np.float32)
    f11 = (fp_e2b / q0).astype(np.float32)
    f01 = ((fp_e2t * fr_e1 - fp_e1 * fr_e2t) / (fr_e1 * q0)).astype(np.float32)

    tr_c = f00 * f00 + f01 * f01 + f11 * f11
    det_f = f00 * f11
    s_plus = np.sqrt(np.maximum(0.0, tr_c + 2.0 * np.abs(det_f))).astype(np.float32)
    s_minus = np.sqrt(np.maximum(0.0, tr_c - 2.0 * np.abs(det_f))).astype(np.float32)
    sigma_max = 0.5 * (s_plus + s_minus)
    sigma_min = 0.5 * (s_plus - s_minus)
    polar_twist = np.arctan2(-f01, np.maximum(f00 + f11, np.float32(1e-8))).astype(np.float32)

    b00 = f00 * f00 + f01 * f01
    b01 = f01 * f11
    b11 = f11 * f11
    diff_b = b00 - b11
    has_aniso = (4.0 * b01 * b01 + diff_b * diff_b) > 1e-12
    ang_max = np.where(has_aniso, 0.5 * np.arctan2(2.0 * b01, diff_b), 0.0).astype(np.float32)
    ang_min = ang_max + np.float32(0.5 * np.pi)
    compress_dir = _safe_unit_f32(
        np.cos(ang_min)[:, None] * fp_t + np.sin(ang_min)[:, None] * fp_b, (1.0, 0.0, 0.0)
    )

    theta_polar = (polar_twist * np.float32(twist_gain))[:, None]
    c_th, s_th = np.cos(theta_polar), np.sin(theta_polar)
    tp_polar = c_th * fp_t + s_th * fp_b
    bp_polar = -s_th * fp_t + c_th * fp_b

    u = binds["bary_u"].astype(np.float32)[:, None]
    v = binds["bary_v"].astype(np.float32)[:, None]
    w = (1.0 - u - v).astype(np.float32)
    q_rest = w * a_r + u * b_r + v * c_r
    q_posed = w * a_eff + u * b_eff + v * c_eff

    p0 = np.asarray(rest_pos_mm, dtype=np.float32)
    d_rest = p0 - q_rest
    d_t = np.sum(d_rest * fr_t, axis=1, keepdims=True)
    d_b = np.sum(d_rest * fr_b, axis=1, keepdims=True)
    d_n = np.sum(d_rest * fr_n, axis=1, keepdims=True)

    delta_q = q_posed - q_rest
    delta_r = d_t * (tp_polar - fr_t) + d_b * (bp_polar - fr_b) + d_n * (fp_n - fr_n)
    wm = np.clip(binds["mask_weight"].astype(np.float32), 0.0, 1.0)[:, None]
    pos_mm = (p0 + wm * (delta_q + delta_r)).astype(np.float32)

    n0 = _safe_unit_f32(rest_normal.astype(np.float32), (0.0, 0.0, 1.0))
    nt = np.sum(n0 * fr_t, axis=1, keepdims=True)
    nb = np.sum(n0 * fr_b, axis=1, keepdims=True)
    nn = np.sum(n0 * fr_n, axis=1, keepdims=True)
    f00_c = np.clip(f00, 0.25, 4.0)[:, None]
    f11_c = np.clip(f11, 0.25, 4.0)[:, None]
    f01_c = np.clip(f01, -2.5, 2.5)[:, None]
    cof_n = _safe_unit_f32(
        (f11_c * nt) * fp_t + (-f01_c * nt + f00_c * nb) * fp_b + (f00_c * f11_c * nn) * fp_n,
        (0.0, 0.0, 1.0),
    )
    normal = _safe_unit_f32((1.0 - wm) * n0 + wm * cof_n, (0.0, 0.0, 1.0))

    tw = binds["tangent_twist"].astype(np.float32)[:, None]
    t0 = np.cos(tw) * fr_t + np.sin(tw) * fr_b
    t1 = np.cos(tw) * tp_polar + np.sin(tw) * bp_polar
    t_raw = (1.0 - wm) * t0 + wm * t1
    tangent = _safe_unit_f32(t_raw - normal * np.sum(t_raw * normal, axis=1, keepdims=True), (1.0, 0.0, 0.0))

    wm1 = wm[:, 0]
    area_ratio = np.maximum(np.abs(det_f), np.float32(1e-4))
    compression = np.maximum(np.float32(0.0), np.float32(1.0) - sigma_min) * wm1
    stretch = np.maximum(np.float32(0.0), sigma_max - np.float32(1.0)) * wm1
    signed_strain = (0.5 * np.log(area_ratio) * wm1).astype(np.float32)
    anisotropy = (np.maximum(np.float32(0.0), sigma_max - sigma_min) * wm1).astype(np.float32)

    return {
        "pos_mm": pos_mm,
        "normal": normal,
        "tangent": tangent,
        "sigma_max": ((1.0 - wm1) + wm1 * sigma_max).astype(np.float32),
        "sigma_min": ((1.0 - wm1) + wm1 * sigma_min).astype(np.float32),
        "area_ratio": ((1.0 - wm1) + wm1 * area_ratio).astype(np.float32),
        "compression": compression.astype(np.float32),
        "stretch": stretch.astype(np.float32),
        "signed_strain": signed_strain,
        "anisotropy": anisotropy,
        "polar_twist_rad": (polar_twist * wm1).astype(np.float32),
        "compress_dir": compress_dir,
    }


def verify_skin_wrap_bake(
    gnm: GnmHeadModel,
    sculpt_verts_mm: np.ndarray,
    sculpt_normals: np.ndarray,
    mask: SkinMask,
    binds: np.ndarray,
    expr_383: Optional[np.ndarray] = None,
    horn_tip_mask: Optional[np.ndarray] = None,
    scar_relief_mask: Optional[np.ndarray] = None,
) -> Dict[str, object]:
    """Run strict 0.000 mm neutral-drift, rigid-body equivariance, and animated expression checks."""
    # 1. Neutral-pose zero-drift check
    res_neutral = eval_skin_wrap_cpu(
        sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask.rest_pos_mm
    )
    drift = np.linalg.norm(res_neutral["pos_mm"] - sculpt_verts_mm.astype(np.float32), axis=1)
    max_drift_mm = float(drift.max())
    n_dot = np.sum(res_neutral["normal"] * sculpt_normals.astype(np.float32), axis=1)
    min_ndot = float(n_dot.min())
    max_neutral_comp = float(res_neutral["compression"].max())
    max_neutral_stretch = float(res_neutral["stretch"].max())

    if max_drift_mm > 1e-6:
        raise AssertionError(f"Neutral-pose zero-drift FAILED: max_drift={max_drift_mm:.6f} mm")
    if max_neutral_comp > 1e-5 or max_neutral_stretch > 1e-5:
        raise AssertionError(
            f"Neutral strain non-zero: comp={max_neutral_comp:.6f}, stretch={max_neutral_stretch:.6f}"
        )

    # 2. Rigid-body equivariance check (arbitrary rotation + translation of the Skin Mask)
    ang = np.deg2rad(17.5)
    r_rigid = np.array(
        [[np.cos(ang), -np.sin(ang), 0.0], [np.sin(ang), np.cos(ang), 0.0], [0.0, 0.0, 1.0]],
        dtype=np.float64,
    )
    t_rigid = np.array([12.5, -7.25, 4.75], dtype=np.float64)
    mask_rigid = np.einsum("ij,kj->ik", mask.rest_pos_mm, r_rigid) + t_rigid
    res_rigid = eval_skin_wrap_cpu(
        sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask_rigid,
        region_gains=(1.0,) * 8,
    )
    full_face = binds["mask_weight"] >= 0.999
    expected_rigid = (np.einsum("ij,kj->ik", sculpt_verts_mm, r_rigid) + t_rigid).astype(np.float32)
    rigid_err_mm = float(
        np.linalg.norm(res_rigid["pos_mm"][full_face] - expected_rigid[full_face], axis=1).max()
    ) if full_face.any() else 0.0
    rigid_strain_err = float(
        max(res_rigid["compression"][full_face].max(), res_rigid["stretch"][full_face].max())
    ) if full_face.any() else 0.0

    # 3. Animated expression transfer check (default: Lurtz snarl from gmr_movie_fits.npz)
    anim_report: Dict[str, object] = {}
    if expr_383 is not None:
        mask_posed = retarget_gnm_expression_to_mask(gnm, mask, expr_383)
        res_anim = eval_skin_wrap_cpu(
            sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask_posed
        )
        disp = np.linalg.norm(res_anim["pos_mm"] - sculpt_verts_mm.astype(np.float32), axis=1)

        # Verify relief height preservation on interior facial vertices (and scar vertices if provided)
        t_v = mask.tris[binds["tri_idx"]]
        a_p = mask_posed[t_v[:, 0]].astype(np.float32)
        b_p = mask_posed[t_v[:, 1]].astype(np.float32)
        c_p = mask_posed[t_v[:, 2]].astype(np.float32)
        _, _, fp_n, _, _, _ = _tri_frame_f32(a_p, b_p, c_p)
        u = binds["bary_u"][:, None]
        v = binds["bary_v"][:, None]
        w = 1.0 - u - v
        q_p = w * a_p + u * b_p + v * c_p
        h_posed = np.sum((res_anim["pos_mm"] - q_p) * fp_n, axis=1)
        relief_err = np.abs(h_posed - binds["h_mm"])
        relief_check_mask = full_face & (np.abs(binds["h_mm"]) < 15.0)
        relief_p95_err = float(np.percentile(relief_err[relief_check_mask], 95)) if relief_check_mask.any() else 0.0

        # Verify neutral-scowl subtraction (using the same snarl as baked scowl baseline -> damped)
        res_scowl_sub = eval_skin_wrap_cpu(
            sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask_posed,
            mask_scowl_mm=mask_posed, scowl_subtract=1.0, baseline_mode=0,
        )
        scowl_sub_max_disp = float(
            np.linalg.norm(res_scowl_sub["pos_mm"] - sculpt_verts_mm.astype(np.float32), axis=1).max()
        )
        # Verify neutral-scowl projection preserves 0.000 mm at neutral pose!
        res_scowl_neutral = eval_skin_wrap_cpu(
            sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask.rest_pos_mm,
            mask_scowl_mm=mask_posed, scowl_subtract=1.0, baseline_mode=0,
        )
        scowl_neutral_drift = float(
            np.linalg.norm(res_scowl_neutral["pos_mm"] - sculpt_verts_mm.astype(np.float32), axis=1).max()
        )

        # Verify per-region gain gating (zeroing region 0 forehead_brow freezes brow vertices)
        res_brow_off = eval_skin_wrap_cpu(
            sculpt_verts_mm, sculpt_normals, binds, mask.tris, mask.rest_pos_mm, mask_posed,
            region_gains=(0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0),
        )
        brow_verts = binds["region_id"] == 0
        brow_off_max_disp = float(
            np.linalg.norm(res_brow_off["pos_mm"][brow_verts] - sculpt_verts_mm.astype(np.float32)[brow_verts], axis=1).max()
        ) if brow_verts.any() else 0.0

        anim_report = {
            "max_disp_mm": round(float(disp.max()), 4),
            "p95_face_disp_mm": round(float(np.percentile(disp[full_face], 95)) if full_face.any() else 0.0, 4),
            "max_compression": round(float(res_anim["compression"].max()), 5),
            "p95_face_compression": round(float(np.percentile(res_anim["compression"][full_face], 95)) if full_face.any() else 0.0, 5),
            "max_stretch": round(float(res_anim["stretch"].max()), 5),
            "p95_face_stretch": round(float(np.percentile(res_anim["stretch"][full_face], 95)) if full_face.any() else 0.0, 5),
            "relief_preservation_p95_err_mm": round(relief_p95_err, 5),
            "scowl_subtract_same_expr_max_disp_mm": round(scowl_sub_max_disp, 6),
            "scowl_subtract_neutral_drift_mm": round(scowl_neutral_drift, 6),
            "brow_gain_zero_max_disp_mm": round(brow_off_max_disp, 6),
        }
        if horn_tip_mask is not None and horn_tip_mask.any():
            anim_report["horn_tip_max_disp_mm"] = round(float(disp[horn_tip_mask].max()), 6)
        if scar_relief_mask is not None and scar_relief_mask.any():
            anim_report["scar_mean_disp_mm"] = round(float(disp[scar_relief_mask].mean()), 4)
            anim_report["scar_relief_max_err_mm"] = round(float(relief_err[scar_relief_mask].max()), 5)

    # Verify octahedral normal roundtrip accuracy against original rest local normals
    tv_all = mask.tris[binds["tri_idx"]]
    ft_r, fb_r, fn_r, _, _, _ = _tri_frame_f32(
        mask.rest_pos_mm[tv_all[:, 0]],
        mask.rest_pos_mm[tv_all[:, 1]],
        mask.rest_pos_mm[tv_all[:, 2]],
    )
    n0_f32 = _safe_unit_f32(sculpt_normals.astype(np.float32), (0.0, 0.0, 1.0))
    n_local_orig = _safe_unit_f32(
        np.column_stack(
            [np.sum(n0_f32 * ft_r, axis=1), np.sum(n0_f32 * fb_r, axis=1), np.sum(n0_f32 * fn_r, axis=1)]
        ),
        (0.0, 0.0, 1.0),
    )
    n_local_dec = unpack_oct_snorm16x2(binds["rest_normal_oct"])
    oct_min_dot = float(np.sum(n_local_orig * n_local_dec, axis=1).min())

    return {
        "neutral_max_drift_mm": max_drift_mm,
        "neutral_min_normal_dot": round(min_ndot, 6),
        "neutral_max_compression": max_neutral_comp,
        "neutral_max_stretch": max_neutral_stretch,
        "rigid_equivariance_max_err_mm": round(rigid_err_mm, 5),
        "rigid_max_strain_err": round(rigid_strain_err, 6),
        "oct_normal_roundtrip_min_dot": round(oct_min_dot, 6),
        "animation_check": anim_report,
    }


# ---------------------------------------------------------------------------
# End-to-End Orchestrator & CLI
# ---------------------------------------------------------------------------

def bake_creature_skin_wrap(
    out_dir: Path,
    gnm_npz: Optional[Path] = None,
    target_path: Optional[Path] = None,
    landmarks_path: Optional[Path] = None,
    units: str = "mm",
    demo_creature: bool = False,
    movie_fits_npz: Optional[Path] = None,
    trim_outer_ring: bool = False,
    relax_iters: int = 6,
    relief_falloff_start_mm: float = 18.0,
    relief_falloff_end_mm: float = 34.0,
    save_npz: bool = True,
) -> Dict[str, object]:
    gnm = load_gnm_head(gnm_npz)
    lm_audit = verify_canonical_landmarks(gnm)
    base_mask = extract_skin_mask(gnm, trim_outer_ring=trim_outer_ring)

    horn_tip_mask = None
    scar_relief_mask = None
    if demo_creature or target_path is None:
        creature = generate_synthetic_creature_sculpt(gnm, subdivisions=5)
        sculpt_verts = creature.verts_mm
        sculpt_tris = creature.tris
        target_lm = creature.landmarks_53_mm
        horn_tip_mask = creature.horn_tip_mask
        scar_relief_mask = creature.scar_relief_mask
        target_desc = "synthetic_horned_snout_creature_icosphere5"
    else:
        sculpt_verts, sculpt_tris, embedded_lm = load_target_mesh(target_path, units=units)
        if landmarks_path is not None:
            target_lm = load_landmarks_53(landmarks_path, units=units)
        elif embedded_lm is not None:
            target_lm = embedded_lm
        else:
            raise ValueError("Target sculpt has no embedded landmarks_53; pass --landmarks PATH")
        target_desc = str(target_path)

    fitted_mask, fit_qa = fit_skin_mask_to_sculpt(
        base_mask, sculpt_verts, sculpt_tris, target_lm, relax_iters=relax_iters
    )
    binds, sculpt_normals = bake_skin_wrap_bind(
        sculpt_verts,
        sculpt_tris,
        fitted_mask,
        relief_falloff_start_mm=relief_falloff_start_mm,
        relief_falloff_end_mm=relief_falloff_end_mm,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    bind_path = out_dir / "SkinWrapBind.bin"
    mask_path = out_dir / "SkinMask.bin"
    bind_sha = write_skin_wrap_bind_bin(bind_path, binds)
    mask_sha = write_skin_mask_bin(mask_path, fitted_mask)

    # Load Lurtz snarl expression if available for live animation verification
    expr_383 = None
    fits_path = (
        Path(movie_fits_npz)
        if movie_fits_npz is not None
        else resolve_default_asset("out/expedition_8h_heads/gmr_movie_fits.npz")
    )
    if fits_path.is_file():
        with np.load(fits_path, allow_pickle=False) as mf:
            if "lurtz_snarl_expr" in mf:
                expr_383 = mf["lurtz_snarl_expr"].astype(np.float64)

    verify_report = verify_skin_wrap_bake(
        gnm,
        sculpt_verts,
        sculpt_normals,
        fitted_mask,
        binds,
        expr_383=expr_383,
        horn_tip_mask=horn_tip_mask,
        scar_relief_mask=scar_relief_mask,
    )

    if save_npz:
        np.savez_compressed(
            out_dir / "skin_wrap_debug.npz",
            sculpt_verts_mm=sculpt_verts.astype(np.float32),
            sculpt_tris=sculpt_tris.astype(np.int32),
            sculpt_normals=sculpt_normals.astype(np.float32),
            mask_rest_pos_mm=fitted_mask.rest_pos_mm.astype(np.float32),
            mask_tris=fitted_mask.tris.astype(np.int32),
            mask_orig_gnm_vid=fitted_mask.orig_gnm_vid,
            landmarks_53_mm=target_lm.astype(np.float32),
            bind_tri_idx=binds["tri_idx"],
            bind_h_mm=binds["h_mm"],
            bind_mask_weight=binds["mask_weight"],
            bind_region_id=binds["region_id"],
        )

    manifest = {
        "schema": "loft.skin_wrap.v1",
        "target": target_desc,
        "gnm_source": str(gnm.source_path),
        "sculpt_verts": int(len(sculpt_verts)),
        "sculpt_tris": int(len(sculpt_tris)),
        "landmark_audit": lm_audit,
        "fit_qa": fit_qa,
        "tables": {
            "SkinWrapBind.bin": {
                "bytes": int(bind_path.stat().st_size),
                "bytes_per_vert": 32,
                "sha256": bind_sha,
            },
            "SkinMask.bin": {
                "bytes": int(mask_path.stat().st_size),
                "sha256": mask_sha,
            },
        },
        "verification": verify_report,
    }
    (out_dir / "skin_wrap_manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    return manifest


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Fit GNM Head v4 facial Skin Mask onto any creature sculpt and bake GPU SkinWrapBind.bin + SkinMask.bin."
    )
    p.add_argument("--target", type=Path, help="Target sculpt mesh (.obj or .npz)")
    p.add_argument("--landmarks", type=Path, help="53 target landmarks (.json, .pp MeshLab PickPoints, .npy, or .npz)")
    p.add_argument("--units", choices=("mm", "m"), default="mm", help="Units of target mesh & landmarks (default: mm)")
    p.add_argument("--demo-creature", action="store_true", help="Generate & test on built-in non-GNM horned-snout creature sculpt")
    p.add_argument("--gnm-npz", type=Path, help="Path to gnm_head.npz (auto-resolved if omitted)")
    p.add_argument("--movie-fits-npz", type=Path, help="Path to gmr_movie_fits.npz for live Lurtz snarl animation test")
    p.add_argument("--out-dir", type=Path, required=True, help="Output directory for SkinWrapBind.bin, SkinMask.bin, and manifest")
    p.add_argument("--trim-outer-ring", action="store_true", help="Trim 1 outer boundary ring (~4.2k quads) instead of full 4,430-quad hockey_mask")
    p.add_argument("--relax-iters", type=int, default=6, help="Surface projection + tangential relaxation iterations")
    p.add_argument("--relief-falloff-start", type=float, default=18.0, help="Surface distance (mm) where horn/shell mask weight begins falling off")
    p.add_argument("--relief-falloff-end", type=float, default=34.0, help="Surface distance (mm) where mask weight reaches 0.0 (rigid)")
    p.add_argument("--no-npz", action="store_true", help="Skip writing skin_wrap_debug.npz")
    return p


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = build_arg_parser().parse_args(argv)
    if not args.demo_creature and args.target is None:
        print("Error: specify either --demo-creature or --target PATH", file=sys.stderr)
        return 2
    manifest = bake_creature_skin_wrap(
        out_dir=args.out_dir,
        gnm_npz=args.gnm_npz,
        target_path=args.target,
        landmarks_path=args.landmarks,
        units=args.units,
        demo_creature=args.demo_creature,
        movie_fits_npz=args.movie_fits_npz,
        trim_outer_ring=args.trim_outer_ring,
        relax_iters=args.relax_iters,
        relief_falloff_start_mm=args.relief_falloff_start,
        relief_falloff_end_mm=args.relief_falloff_end,
        save_npz=not args.no_npz,
    )
    print(json.dumps(manifest, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
