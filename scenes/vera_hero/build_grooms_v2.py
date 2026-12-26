#!/usr/bin/env python3
"""Sprint 2E human and orc grooms. Model units and diameters are centimetres.

The legacy root row (face, b1, b2, group) implicitly starts on skin. Adaptive
metadata adds (offset, segments, diameter, seed) and references segments+1
explicit (rest displacement.xyz, diameter) rows, including the lifted lash root.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = REPO_ROOT / "out" / "aaa_hero_unified"
OUT_TABLES = OUT_DIR / "tables"
FACE_TABLES = OUT_TABLES
WEIGHTS_DIR = REPO_ROOT / "out" / "character-weights"

NUM_VERTS = 17821
NUM_STRANDS = 48000
NUM_ROWS = 16
NUM_SEGS = NUM_ROWS - 1  # 15 smooth segments
EXPECTED_BYTES = NUM_STRANDS * NUM_ROWS * 4 * 4  # 12,288,000 bytes

# Item #17: exact analytical Orc scar suppression threshold matching gnm_shared_scene.wgsl
SCAR_SUPPRESS_THRESHOLD = 0.25

MIN_CLEARANCE_CM = 0.06
MIN_SEG_MM_GATE = 0.15
LASH_OFFSET = 0.035
CAPACITY = 520_000
SIGMA_LN = 0.22
DIAMETERS = {
    "human": [(0.0074, 0.0023), (0.0090, 0.0026), (0.0080, 0.0024),
              (0.0066, 0.0020), (0.0068, 0.0018)],
    "orc": [(0.0088, 0.0026), (0.0102, 0.0030), (0.0092, 0.0027),
            (0.0078, 0.0023), (0.0072, 0.0020)],
}
# Minimum and maximum segments, maximum source-to-chord error (cm).
PACKING = {1: (12, 15, 0.025), 2: (4, 6, 0.025), 3: (4, 6, 0.025),
           4: (3, 5, 0.020), 5: (3, 5, 0.015)}

HUMAN_COUNTS = {
    "scalp": 29500,
    "beard": 14260,
    "mustache": 1900,
    "eyebrows": 1900,
    "eyelashes": 440,
}
ORC_COUNTS = {
    "topknot": 9000,
    "braids": 6500,
    "beard": 27060,
    "mustache": 1400,
    "eyebrows": 3600,
    "eyelashes": 440,
}


def smooth(a: float | np.ndarray, b: float | np.ndarray, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / np.maximum(b - a, 1e-8), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def basis(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> np.ndarray:
    """Exact mirror of stdlib/groom/curve.wgsl basis(a, b, c) -> (..., 3, 3)."""
    t = unit(b - a)
    use_z = np.abs(t[..., 1:2]) > 0.9
    axis = np.where(use_z, np.array([0.0, 0.0, 1.0]), np.array([0.0, 1.0, 0.0]))
    cross_tc = np.cross(t, c - a)
    fallback_n = unit(np.cross(t, axis))
    n_len2 = (cross_tc * cross_tc).sum(axis=-1, keepdims=True)
    n = np.where(n_len2 > 1e-16, cross_tc / np.sqrt(np.maximum(n_len2, 1e-16)), fallback_n)
    bit = np.cross(n, t)
    return np.stack([t, bit, n], axis=-1)


def write_f32(path: Path, data: np.ndarray) -> int:
    arr = np.ascontiguousarray(data, dtype="<f4")
    if path.is_symlink():
        path.unlink()
    arr.tofile(path)
    return int(arr.nbytes)


def smooth_vert_mask(mask: np.ndarray, faces: np.ndarray, iters: int = 2) -> np.ndarray:
    m = mask.astype(np.float32).copy()
    n = len(m)
    ea = np.concatenate([faces[:, 0], faces[:, 1], faces[:, 2], faces[:, 1], faces[:, 2], faces[:, 0]])
    eb = np.concatenate([faces[:, 1], faces[:, 2], faces[:, 0], faces[:, 0], faces[:, 1], faces[:, 2]])
    deg = np.maximum(np.bincount(ea, minlength=n).astype(np.float32), 1.0)
    for _ in range(iters):
        acc = np.zeros(n, dtype=np.float32)
        np.add.at(acc, ea, m[eb])
        m = 0.5 * m + 0.5 * (acc / deg)
    return m


def compute_bary_vertex_weights(
    v_weights: np.ndarray,
    faces: np.ndarray,
    tri_idx: np.ndarray,
    uv: np.ndarray,
) -> np.ndarray:
    b0 = 1.0 - uv[:, 0] - uv[:, 1]
    b1 = uv[:, 0]
    b2 = uv[:, 1]
    f = faces[tri_idx]
    return b0 * v_weights[f[:, 0]] + b1 * v_weights[f[:, 1]] + b2 * v_weights[f[:, 2]]


def orc_scar_eval(q_cm: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Exact mirror of gnm_shared_scene.wgsl::orc_scar_eval(q_cm) -> (scar_core, scar_rim)."""
    qx = q_cm[:, 0].astype(np.float64)
    qy = q_cm[:, 1].astype(np.float64)
    qz = q_cm[:, 2].astype(np.float64)
    front = smooth(5.8, 7.6, qz)
    active = (front > 0.001) & (qx >= 1.2)
    core = np.zeros(len(q_cm), dtype=np.float64)
    rim = np.zeros(len(q_cm), dtype=np.float64)
    if not active.any():
        return core, rim

    qa_x, qa_y, qa_z = qx[active], qy[active], qz[active]
    jag = 0.075 * np.sin(qa_y * 4.3 + qa_x * 2.7) + 0.045 * np.cos(qa_y * 9.1 - qa_x * 5.2)
    px = qa_x + jag
    py = qa_y - jag * 0.55

    def seg_dist_2d(ax: float, ay: float, bx: float, by: float) -> tuple[np.ndarray, np.ndarray]:
        abx, aby = bx - ax, by - ay
        denom = max(abx * abx + aby * aby, 1e-6)
        tt = np.clip(((px - ax) * abx + (py - ay) * aby) / denom, 0.0, 1.0)
        return np.hypot(px - (ax + abx * tt), py - (ay + aby * tt)), tt

    # Primary cheek slash: (+5.9, 29.0) -> (+4.1, 26.2) -> (+2.5, 23.7)
    d1, t1 = seg_dist_2d(5.9, 29.0, 4.1, 26.2)
    d2, t2 = seg_dist_2d(4.1, 26.2, 2.5, 23.7)
    d_cheek = np.minimum(d1, d2)
    t_cheek = np.where(d1 <= d2, 0.5 * t1, 0.5 + 0.5 * t2)
    w_cheek = 0.24 * (0.28 + 0.72 * np.sin(np.clip(t_cheek, 0.0, 1.0) * np.pi))
    core_c = np.exp(-np.power(d_cheek / np.maximum(w_cheek, 0.04), 2.2))
    rim_c = np.exp(-np.power((d_cheek - w_cheek * 1.35) / np.maximum(w_cheek * 0.78, 0.05), 2.0)) * (1.0 - core_c * 0.85)

    # Secondary brow slash: (+2.7, 33.4) -> (+3.5, 31.1)
    db, tb = seg_dist_2d(2.7, 33.4, 3.5, 31.1)
    brow_z = smooth(7.8, 9.4, qa_z)
    w_brow = 0.19 * (0.30 + 0.70 * np.sin(np.clip(tb, 0.0, 1.0) * np.pi))
    core_b = np.exp(-np.power(db / np.maximum(w_brow, 0.04), 2.2)) * brow_z
    rim_b = np.exp(-np.power((db - w_brow * 1.35) / np.maximum(w_brow * 0.78, 0.05), 2.0)) * (1.0 - core_b * 0.85) * brow_z

    fa = front[active]
    core[active] = np.clip(np.maximum(core_c, core_b) * fa, 0.0, 1.0)
    rim[active] = np.clip(np.maximum(rim_c, rim_b) * fa, 0.0, 1.0)
    return core, rim


class HeadSurfaceCollider:
    """Oriented surface samples on UDIM 1001 including ears vertices, edge midpoints, centroids & area samples."""

    def __init__(
        self,
        rest_v: np.ndarray,
        opaque_faces: np.ndarray,
        udim: np.ndarray,
        *,
        independent: bool = False,
        n_area_samples: int = 260_000,
        seed: int = 202612,
    ) -> None:
        tri_mask = (udim[opaque_faces] == 1001).all(axis=1)
        skin_tris = opaque_faces[tri_mask]
        a = rest_v[skin_tris[:, 0]].astype(np.float64)
        b = rest_v[skin_tris[:, 1]].astype(np.float64)
        c = rest_v[skin_tris[:, 2]].astype(np.float64)
        fn = np.cross(b - a, c - a)
        area = np.linalg.norm(fn, axis=1)
        fn_u = unit(fn)

        # Smooth area-weighted outward vertex normals
        vn = np.zeros_like(rest_v, dtype=np.float64)
        for k in range(3):
            np.add.at(vn, skin_tris[:, k], fn)
        vn = unit(vn)
        self.vert_normals = vn

        # All skin vertices + triangle centroids + triangle edge midpoints + dense area samples
        skin_vid = np.unique(skin_tris)
        pts_v = rest_v[skin_vid].astype(np.float64)
        nrm_v = vn[skin_vid]

        pts_c = (a + b + c) / 3.0
        nrm_c = fn_u

        pts_e = np.concatenate([0.5 * (a + b), 0.5 * (b + c), 0.5 * (c + a)], axis=0)
        nrm_e = np.concatenate([fn_u, fn_u, fn_u], axis=0)

        rng = np.random.default_rng(seed)
        prob = area / np.maximum(area.sum(), 1e-12)
        ti = rng.choice(len(skin_tris), size=n_area_samples, p=prob)
        r = rng.random((n_area_samples, 2))
        flip = r.sum(axis=1) > 1.0
        r[flip] = 1.0 - r[flip]
        pts_s = a[ti] + (b - a)[ti] * r[:, :1] + (c - a)[ti] * r[:, 1:]
        nrm_s = fn_u[ti]

        self.sp = np.concatenate([pts_v, pts_c, pts_e, pts_s], axis=0).astype(np.float64)
        self.sn = unit(np.concatenate([nrm_v, nrm_c, nrm_e, nrm_s], axis=0))
        if independent:
            # The independent tests/g.py audit uses only 400k uniform area samples.
            self.sp, self.sn = pts_s, nrm_s
        self.tree = cKDTree(self.sp, compact_nodes=True, balanced_tree=True)

    def signed_distance(self, pts: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        flat = pts.reshape(-1, 3)
        _, idx = self.tree.query(flat, workers=4)
        nearest_p = self.sp[idx]
        nearest_n = self.sn[idx]
        sd = ((flat - nearest_p) * nearest_n).sum(axis=-1)
        return sd.reshape(pts.shape[:-1]), nearest_p.reshape(pts.shape), nearest_n.reshape(pts.shape)

    def root_normals(self, face_idx: np.ndarray, opaque_faces: np.ndarray, rest_v: np.ndarray, uv: np.ndarray) -> np.ndarray:
        """Compute reliable outward surface normal at each strand root."""
        f = opaque_faces[face_idx]
        ra = rest_v[f[:, 0]].astype(np.float64)
        rb = rest_v[f[:, 1]].astype(np.float64)
        rc = rest_v[f[:, 2]].astype(np.float64)
        fn_u = unit(np.cross(rb - ra, rc - ra))
        b1 = uv[:, :1].astype(np.float64)
        b2 = uv[:, 1:2].astype(np.float64)
        b0 = 1.0 - b1 - b2
        vn_i = unit(b0 * self.vert_normals[f[:, 0]] + b1 * self.vert_normals[f[:, 1]] + b2 * self.vert_normals[f[:, 2]])
        # Prefer face normal if smooth vertex normal disagrees strongly on a tight crease
        agree = (vn_i * fn_u).sum(axis=-1, keepdims=True) > 0.25
        return np.where(agree, vn_i, fn_u)


def dot(a, b):
    return (a * b).sum(axis=-1)


def triangle_roots(vertices, faces, ids, uv):
    a, b, c = vertices[faces[ids]].transpose(1, 0, 2)
    return a + (b - a) * uv[:, :1] + (c - a) * uv[:, 1:], basis(a, b, c)


def build_width_taper(rng, diameters, zone):
    root, tip = diameters
    n = len(zone)
    scale = np.exp(rng.normal(0.0, SIGMA_LN, (n, 1))).clip(0.55, 1.75)
    # The fixed shader also reads row 1 for its implicit u=0 point.
    u = np.linspace(0, 1, NUM_SEGS)
    return scale * (0.60 + 0.40 * zone[:, None]) * (root + (tip - root) * u**1.45)


def pack_strand_group(
    tri_ids: np.ndarray,
    uv: np.ndarray,
    group_id: float,
    disp: np.ndarray,
    widths: np.ndarray,
) -> np.ndarray:
    n = len(tri_ids)
    out = np.empty((n, NUM_ROWS, 4), dtype="<f4")
    out[:, 0, 0] = tri_ids.astype(np.float32)
    out[:, 0, 1:3] = uv.astype(np.float32)
    out[:, 0, 3] = group_id
    out[:, 1:, :3] = disp.astype(np.float32)
    out[:, 1:, 3] = widths.astype(np.float32)
    return out


def sample_candidate_pool(
    rng: np.random.Generator,
    rest_v: np.ndarray,
    opaque_faces: np.ndarray,
    groups: dict[str, np.ndarray],
    udim: np.ndarray,
    pool_n: int,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Uniform-area candidate roots strictly on UDIM 1001 exterior head skin."""
    tri_is_1001 = (udim[opaque_faces] == 1001).all(axis=1)
    tri_ok = (
        tri_is_1001
        & groups["skin_exterior"][opaque_faces].all(axis=1)
        & (~groups["mouth_sock"][opaque_faces].any(axis=1))
        & (~groups["upper_lip"][opaque_faces].all(axis=1))
        & (~groups["lower_lip"][opaque_faces].all(axis=1))
    )
    a, b, c = rest_v[opaque_faces[:, 0]], rest_v[opaque_faces[:, 1]], rest_v[opaque_faces[:, 2]]
    area = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)
    cy = (a[:, 1] + b[:, 1] + c[:, 1]) / 3.0
    weight = np.where(tri_ok & (area > 0.002) & (cy > 16.5), area, 0.0)

    tri_idx = rng.choice(len(opaque_faces), size=pool_n, p=weight / weight.sum())
    uv = rng.random((pool_n, 2))
    flip = uv.sum(axis=1) > 1.0
    uv[flip] = 1.0 - uv[flip]
    uv = np.clip(uv, 1e-4, 0.9997)
    ov = uv.sum(axis=1) > 0.9997
    uv[ov] *= 0.9995 / uv[ov].sum(axis=1, keepdims=True)
    uv = uv.astype("<f4").astype(np.float64)
    p = a[tri_idx] + (b - a)[tri_idx] * uv[:, :1] + (c - a)[tri_idx] * uv[:, 1:]
    return tri_idx, uv, p



def pick(rng, available, prob, count):
    # Weighted sampling without replacement retains sparse feathering even
    # when the requested count exceeds the expected Bernoulli acceptances.
    candidates = np.flatnonzero(available & (prob > 0))
    if len(candidates) < count:
        raise ValueError(f"Only {len(candidates)} candidate roots for {count} strands")
    keys = rng.exponential(size=len(candidates)) / prob[candidates]
    chosen = candidates[np.argpartition(keys, count - 1)[:count]]
    rng.shuffle(chosen)
    available[chosen] = False
    return chosen


def bends(tangent):
    return np.degrees(np.arccos(dot(tangent[:, 1:], tangent[:, :-1]).clip(-1, 1)))


def relax(roots, normals, steps, colliders):
    """Steer unit tangents, then spread contact corrections over arc length.

    Translating just CP1 can reverse CP2. Instead change the derivative over
    the whole contact interval. The displacement vanishes at the root and
    saturates smoothly, with zero transverse derivative at the root.
    """
    size = np.linalg.norm(steps, axis=2).clip(min=0.016)
    d = unit(steps)
    # A forward sweep bounds angular velocity even at the gathering point of
    # a braid. Keep the incoming tangent when relaxing the outgoing one.
    d[:, 0] = unit(d[:, 0] + np.maximum(0, 0.34 - dot(d[:, 0], normals))[:, None] * normals)
    for j in range(1, NUM_SEGS):
        prev, target = d[:, j - 1], d[:, j]
        cos = dot(prev, target)
        angle = np.minimum(np.arccos(cos.clip(-1, 1)), np.deg2rad(18.5))
        turn = unit(target - cos[:, None] * prev)
        d[:, j] = np.cos(angle[:, None]) * prev + np.sin(angle[:, None]) * turn

    size[:, 0] = np.maximum(size[:, 0], 0.14 / np.maximum(0.28, dot(d[:, 0], normals)))
    curve = np.cumsum(d * size[..., None], axis=1)
    arc = np.cumsum(size, axis=1)
    valid = np.ones(len(roots), bool)
    changed = np.zeros(len(roots), bool)
    for collider in colliders:
        active = np.flatnonzero(valid)
        for iteration in range(6):
            if not len(active):
                break
            cp = curve[active]
            mid = 0.5 * (cp + np.pad(cp[:, :-1], ((0, 0), (1, 0), (0, 0))))
            samples = np.concatenate([cp, mid], axis=1)
            sd, _, normal = collider.signed_distance(roots[active, None] + samples)
            worst = sd.argmin(axis=1)
            hit = np.flatnonzero(sd.min(axis=1) < MIN_CLEARANCE_CM + 0.0001)
            active = active[hit]
            if iteration == 5:
                valid[active] = False
                break
            changed[active] = True
            j = worst[hit]
            axis = normal[hit, j]
            depth = 0.075 - sd[hit, j]
            # Root contacts lift along the emergence normal. Distal contacts
            # have a broad cubic ramp, preserving the initial tangent.
            root_hit = j % NUM_SEGS == 0
            axis[root_hit] = normals[active[root_hit]]
            s = arc[active]
            index = j % NUM_SEGS
            at = s[np.arange(len(s)), index]
            at -= (j >= NUM_SEGS) * 0.5 * size[active, index]
            weight = smooth(0, 1.55 * at[:, None], s) / smooth(0, 1.55, 1.0)
            weight[root_hit] = np.minimum(s[root_hit] / at[root_hit, None], 2.0)
            curve[active] += (depth[:, None] * weight)[..., None] * axis[:, None]

    # A correction against the second tree may move an earlier contact.
    idx = np.flatnonzero(changed & valid)
    if len(idx):
        cp = roots[idx, None] + curve[idx]
        mid = (cp + np.concatenate([roots[idx, None], cp[:, :-1]], axis=1)) * 0.5
        sd = colliders[0].signed_distance(np.concatenate([cp, mid], axis=1))[0]
        valid[idx] &= sd.min(1) > MIN_CLEARANCE_CM + 0.0001
    delta = np.diff(curve, axis=1, prepend=np.zeros_like(curve[:, :1]))
    valid &= (np.linalg.norm(delta, axis=-1).min(1) > 0.0151)
    valid &= (bends(unit(delta)).max(1) < 40)
    valid &= dot(unit(delta[:, 0]), normals) > 0.1
    return curve, valid


def lock_guides(rng, roots, side, count):
    """Shared lock, smaller tuft, individual strand. Break ties with root jitter."""
    cloud = np.c_[roots, side * 50]
    # Weighted farthest sampling creates both tight clusters and broad locks.
    pool = rng.choice(len(cloud), min(len(cloud), 2400), replace=False)
    centers = cloud[pool]
    spacing = rng.uniform(0.5, 1.65, len(pool))
    nearest = np.full(len(pool), 1e6)
    guides = []
    for _ in range(count):
        i = np.argmax(nearest * spacing)
        guides.append(pool[i])
        nearest = np.minimum(nearest, dot(centers - centers[i], centers - centers[i]))
    jitter = np.c_[rng.normal(0, 0.07, roots.shape), np.zeros(len(roots))]
    dist, idx = cKDTree(cloud[guides]).query(cloud + jitter, k=8)
    radius = rng.uniform(0.66, 1.45, count)
    parent = idx[np.arange(len(roots)), (dist / radius[idx]).argmin(1)]
    tuft = 5 * parent + rng.integers(0, 5, len(roots))
    fly = rng.random(len(roots)) < 0.06
    return np.array(guides)[parent], tuft, fly


# Midpoint quadrature of the unit tangent, with no moving "up" switch.
U = (np.arange(NUM_SEGS) + 0.5) / NUM_SEGS


def scalp_steps(rng, roots, normal, zone):
    x, y, z = roots.T
    part = -2.8 + 0.25 * np.sin(0.22 * z + 0.3)
    # Smooth hyperbolic-tangent part transition prevents bare splits & sticking-out horns
    side_smooth = np.tanh((x - part) / 1.15)
    side_tag = np.sign(x - part)
    crown = smooth(31.5, 36.2, y) * (1 - smooth(5.4, 8.0, abs(x)))
    front = smooth(3.4, 7.2, z) * smooth(30.2, 34.0, y)
    temple_l = smooth(-3.0, -5.5, x) * (1 - crown)
    top = np.maximum(crown, front)
    # Natural modern side-part drape: crown sweeps smoothly back-and-over, sides drape sleekly down-and-back
    comb = np.c_[
        side_smooth * (0.14 + 0.42 * crown + 0.28 * front) - 0.12 * temple_l,
        -0.88 + 1.28 * crown + 0.72 * front - 0.32 * temple_l,
        -0.55 - 0.62 * top - 0.22 * temple_l,
    ]
    parent, tuft, fly = lock_guides(rng, roots, side_tag, 180)
    # Dense 45% close-hugging under-layer eliminates ghost skull across crown & part
    under = rng.random(len(x)) < 0.45
    strength = np.where(fly, 0.08, np.where(under, 0.45, 0.78))
    guide = comb + strength[:, None] * (comb[parent] - comb)
    tangent = unit(guide - normal * dot(guide, normal)[:, None])
    lateral = unit(np.cross(normal, tangent))
    # Longer overlapping locks (6.5-10.8 cm crown) build physical 20-30x strand overlap at 0.07 mm!
    length = 4.6 + 5.6 * crown + 2.2 * front + 1.4 * smooth(0, 5, -z)
    length += strength * (length[parent] - length)
    length *= np.where(under, 0.78, 1.08) * rng.uniform(0.88, 1.15, len(x))
    length *= 0.38 + 0.62 * zone
    phase = rng.uniform(-np.pi, np.pi, len(x))[parent]
    phase += rng.normal(0, 0.24, 900)[tuft] + rng.normal(0, np.where(fly, 1.1, 0.08))
    freq = rng.uniform(4.8, 8.0, len(x))[parent]
    wave = phase[:, None] + freq[:, None] * U
    amp = (0.07 + 0.22 * U) * np.where(fly, 1.25, np.where(under, 0.55, 1.0))[:, None]
    # Controlled skull-hugging Cosserat drape: modest lift at root, bends around cranium with soft waves
    lift_root = np.where(under, 0.22 + 0.09 * top, 0.34 + 0.16 * crown + 0.14 * front + 0.14 * fly)
    bend_down = np.where(under, 0.42 + length / 10.5, 0.52 + length / 9.2)
    pitch = lift_root[:, None] - bend_down[:, None] * U
    pitch += amp * 0.48 * np.cos(wave)
    pitch = np.maximum(pitch, -0.95)
    flow = np.cos(pitch)[..., None] * tangent[:, None] + np.sin(pitch)[..., None] * normal[:, None]
    flow += (amp * np.sin(wave))[..., None] * lateral[:, None]
    flow[:, :, 1] -= 0.34 * U**2
    pull = roots[parent] - roots
    flow += (strength / length)[:, None, None] * (1.8 * U)[None, :, None] * pull[:, None]
    mask = front > 0.35
    flow[mask, :, 1] = np.maximum(0.012, flow[mask, :, 1])
    return unit(flow) * (length / NUM_SEGS)[:, None, None], fly, under, mask


def facial_steps(rng, roots, normal, zone, group, orc):
    x, y, z = roots.T
    ax = abs(x)
    n = len(x)
    if group == 2:
        chin = (y < 21) & (ax < 2.6) & (z > 9.5)
        cheek = smooth(21.2, 25, y) * smooth(1.6, 5.2, ax)
        if orc:
            length = np.where(chin, rng.uniform(1.25, 1.95, n), rng.uniform(0.47, 0.72, n))
        else:
            length = (1.38 + 0.52 * chin - 0.76 * cheek) * rng.uniform(0.84, 1.16, n)
        grain = np.c_[-0.052 * x, -np.ones(n), 0.16 * np.sin(1.25 * x + z)]
        sweep = rng.uniform(1.55, 1.98, n)
        roll = 0.21
    elif group == 3:
        length = rng.uniform(0.48, 0.72, n) * (1.08 if orc else 1)
        grain = np.c_[np.tanh(x / 0.88), -0.76 * np.ones(n), 0.1 * np.cos(x)]
        sweep = rng.uniform(1.05, 1.42, n)
        roll = 0.12
    else:
        medial = 1 - smooth(1.1, 2.6, ax)
        tail = smooth(3.2, 5.3, ax)
        length = (1 - 0.26 * tail) * rng.uniform(0.8, 1.12, n) * (1.26 if orc else 1)
        slope = 0.38 + 0.78 * medial - 0.69 * tail + 0.12 * np.sin(3 * x + y)
        grain = np.c_[np.sign(x) * (1 - 0.6 * medial), slope, -0.22 * tail]
        sweep = rng.uniform(1.13, 1.51, n)
        roll = 0.065

    grain += rng.normal(0, 0.16 if group == 4 else 0.12, roots.shape)
    tangent = unit(grain - dot(grain, normal)[:, None] * normal)
    lateral = unit(np.cross(normal, tangent))
    lateral *= np.where(lateral[:, 1:2] < 0, -1, 1)
    phase = (1.9 * x + y - 0.7 * z + rng.normal(0, 0.45, n))[:, None]
    pitch = rng.uniform(1.10, 1.24, (n, 1)) - sweep[:, None] * U
    twist = roll * np.sin(phase + U * 6.5)
    if group == 4:
        twist += 0.37 - 0.82 * U
        pitch -= 0.18 * U
    direction = np.cos(twist)[..., None] * tangent[:, None] + np.sin(twist)[..., None] * lateral[:, None]
    flow = np.cos(pitch)[..., None] * direction + np.sin(pitch)[..., None] * normal[:, None]
    # Reserve the emerged first step before allocating the remaining length.
    size = np.full((n, NUM_SEGS), 0.0)
    size[:, 0] = 0.14 / np.sin(pitch[:, 0])
    size[:, 1:] = np.maximum(0.016, (length * (0.4 + 0.6 * zone) - size[:, 0]) / 14)[:, None]
    return flow * size[..., None]


def adaptive_curve(source, group):
    """Maximum distance to each chord occurs at a source vertex on its span."""
    base, cap, limit = PACKING[group]
    n = len(source)
    positions = source[:, :, :3].astype(float)
    # Facial hair has an extended first step for emergence. Use arc length
    # there, and the authored 15-step parameter for long locks and braids.
    u = np.broadcast_to(np.arange(NUM_ROWS) / NUM_SEGS, (n, NUM_ROWS))
    if group != 1:
        arc = np.cumsum(np.linalg.norm(np.diff(positions, axis=1), axis=2), axis=1)
        u = np.column_stack([np.zeros(n), arc / arc[:, -1:]])
        if group != 5:
            # Never shorten the first emerged step when packing short stubble.
            first = u[:, 1:2].copy()
            start = np.minimum(first, 1 / cap)
            u[:, 1:] = start + (u[:, 1:] - first) * (1 - start) / (1 - first)
            u[:, -1] = 1.
    counts = np.empty(n, int)
    errors = np.empty(n)
    sampled = np.zeros((n, cap + 1, 4), dtype="<f4")
    active = np.arange(n)
    for count in range(base, cap + 1):
        if not len(active):
            break
        if count == NUM_SEGS:
            cp = source[active]
            error = np.zeros(len(active))
        else:
            t = np.linspace(0., 1., count + 1)
            src = u[active]
            row = np.arange(len(active))[:, None]
            if group == 1:
                i = np.minimum((t * NUM_SEGS).astype(int), NUM_SEGS - 1)
            else:
                i = (src[:, 1:, None] < t).sum(1).clip(max=NUM_SEGS - 1)
            w = (t - src[row, i]) / (src[row, i + 1] - src[row, i])
            a, b = source[active[:, None], i], source[active[:, None], i + 1]
            cp = (a + w[..., None] * (b.astype(float) - a)).astype("<f4")
            j = np.minimum((src * count).astype(int), count - 1)
            start = cp[row, j, :3].astype(float)
            chord = cp[row, j + 1, :3] - start
            diff = positions[active] - start
            alpha = (dot(diff, chord) / dot(chord, chord)).clip(0, 1)
            error = np.linalg.norm(diff - alpha[..., None] * chord, axis=2).max(1)
        if count == base:
            initial = error.copy()
        sampled[active, :count + 1] = cp
        counts[active], errors[active] = count, error
        active = active[error > limit]
    assert np.all((counts == base) == (initial <= limit))
    assert np.all((errors <= limit) | (counts == cap))
    return sampled, counts, initial, errors


def pack_adaptive(groom, offsets, rng):
    meta = np.empty((NUM_STRANDS, 2, 4), dtype="<f4")
    meta[:, 0] = groom[:, 0]
    meta[:, 1, 2] = groom[:, 1, 3]
    meta[:, 1, 3] = rng.random(NUM_STRANDS, dtype=np.float32)
    groups = groom[:, 0, 3].astype(int)
    source = groom.copy()
    source[:, 0, :3] = offsets
    source[:, 0, 3] = meta[:, 1, 2]
    packed = np.zeros((CAPACITY, 4), dtype="<f4")
    stats = {}
    cursor = 0
    for group, (base, cap, limit) in PACKING.items():
        idx = np.flatnonzero(groups == group)
        assert idx[0] == 0 or groups[idx[0] - 1] == group - 1
        assert (np.diff(idx) == 1).all()
        cp, segs, initial, err = adaptive_curve(source[idx], group)
        assert (err <= limit).all(), (group, err.max())
        size = int((segs + 1).sum())
        assert cursor + size <= CAPACITY, f"Adaptive CP overflow at group {group}: {cursor + size}"
        meta[idx, 1, 0] = cursor + np.cumsum(segs + 1) - (segs + 1)
        meta[idx, 1, 1] = segs
        packed[cursor:cursor + size] = cp[np.arange(cap + 1) <= segs[:, None]]
        cursor += size
        stats[group] = {
            "segment_histogram": {j: int((segs == j).sum()) for j in range(base, cap + 1)},
            "total_cps": size, "threshold_cm": limit,
            "base_max_error_cm": float(initial.max()),
            "subdivided": int((initial > limit).sum()),
            "mean_error_cm": float(err.mean()), "p95_error_cm": float(np.percentile(err, 95)),
            "max_error_cm": float(err.max()), "over_threshold_at_cap": int((err > limit).sum()),
        }
    first, count = meta[:, 1, :2].astype(int).T
    assert first[0] == 0 and np.array_equal(first[1:], (first + count + 1)[:-1])
    assert first[-1] + count[-1] + 1 == cursor and not packed[cursor:].any()
    assert np.array_equal(packed[first], source[:, 0])
    assert np.array_equal(packed[first + count], source[:, -1])
    assert (packed[:cursor, 3] > 0).all() and np.isfinite(packed).all() and np.isfinite(meta).all()
    assert meta.nbytes == 1_536_000 and packed.nbytes == 8_320_000
    return meta, packed, {"total_cps": cursor, "capacity": CAPACITY, "groups": stats}


def expression_poses(rest, species):
    """Mirror gnm_unified_rig.wgsl morph, including ordered f32 CSR sums."""
    raw = rest[:, 0, :3]
    entries = np.fromfile(FACE_TABLES / "ExprBasis.bin", "<f4").reshape(-1, 4)
    count = rest[:, 1, 0].astype(int)
    assert np.array_equal(rest[:, 0, 3], np.cumsum(count) - count)
    vertex = np.repeat(np.arange(NUM_VERTS), count)
    assert len(vertex) == len(entries)
    modes = entries[:, 3].astype(int)
    yield "Rest", raw.astype(float)
    expressions = ["neutral"]
    if species == "human":
        expressions += ["human_smile", "human_blink", "human_half_blink"]
    else:
        expressions += ["orc_blink", "orc_snarl_blink"]
    for expression in expressions:
        half = expression == "human_half_blink"
        name = "human_blink" if half else expression
        weights = np.fromfile(FACE_TABLES / f"Expr_{name}.bin", "<f4")
        assert len(weights) == 384 and modes.min() >= 0 and modes.max() < len(weights)
        if half:
            weights *= 0.5
        disp = np.zeros_like(raw)
        np.add.at(disp, vertex, entries[:, :3] * weights[modes, None])
        assert np.isfinite(disp).all()
        if expression != "neutral":
            assert np.max(np.abs(disp)) > 0
        yield "Expr_" + expression, (raw + disp).astype(float)


def find_eyelid_rim_tris(vertices, faces, groups, udim, side, upper, species="human"):
    """Walk from the mixed crease to the anterior edge of the tarsal plate."""
    skin = (udim[faces] == 1001).all(1)
    exterior = groups["skin_exterior"][faces]
    crease = skin & groups[side + "_orbital_region"][faces].any(1) & exterior.any(1) & ~exterior.all(1)
    boundary = np.unique(faces[crease][exterior[crease]])
    remaining = skin & exterior.all(1)
    # The first fully exterior strip still faces *into* the eye. On the
    # shared GNM topology the anterior lip is 6 strips up, 5 down (7 down on
    # orc so the lower margin clears the overhanging upper lid in snarl-blink).
    n_steps = 6 if upper else (7 if species == "orc" else 5)
    for _ in range(n_steps):
        on_edge = np.isin(faces, boundary)
        strip = remaining & on_edge.any(1)
        remaining[strip] = False
        edge = on_edge[strip]
        boundary = np.unique(faces[strip][~edge])
    # A triangle closing a corner can have all three vertices on the old
    # boundary. It does not cross the strip and has no unique along-lid edge.
    crossing = ~edge.all(1)
    ids = np.flatnonzero(strip)[crossing]
    edge = edge[crossing]
    tri = vertices[faces[ids]]
    center = tri.mean(1)
    eye = vertices[groups[side + "_eye"] & groups["eye_exteriors"]].mean(0)
    sign = np.sign(eye[0])
    lateral = (center[:, 0] - eye[0]) * sign
    # Use the edge along the strip, never the cross-lid triangle diagonal.
    pair = np.where((edge.sum(1) == 2)[:, None], edge, ~edge)
    assert (pair.sum(1) == 2).all()
    a, b = tri[pair].reshape(-1, 2, 3).transpose(1, 0, 2)
    t = unit(b - a) * np.sign((b - a)[:, :1] * sign)
    n = unit(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]))
    use = (lateral > -1.02) & (lateral < 1.42) & (n[:, 2] > 0.45)
    # Leave the canthi bare. The orc upper rim slopes through eye.y - 0.22
    # near the lateral corner and must never join the lower-lid sequence.
    height = center[:, 1] - eye[1]
    use &= (height > -0.22) if upper else (height < -0.39)
    use &= (dot(n, center - eye) > 0) & (abs(t[:, 0]) > 0.25)
    rows = np.flatnonzero(use)
    rows = rows[np.argsort(lateral[rows])]
    if len(rows) < 4:
        raise ValueError(f"Insufficient anterior margin on {side} upper={upper}")
    return ids[rows], t[rows], eye


def lash_clearance(groom, cp0, adaptive, counts, rest_v, faces, pose):
    """Audit the actual f32 offsets of both layouts after triangle transport."""
    vertices, colliders = pose
    ids = groom[:, 0, 0].astype(int)
    uv = groom[:, 0, 1:3].astype(float)
    _, reference = triangle_roots(rest_v, faces, ids, uv)
    roots, frame = triangle_roots(vertices, faces, ids, uv)
    rotate = frame @ reference.transpose(0, 2, 1)
    normal = frame[:, :, 2]
    offset = (rotate @ cp0[..., None])[..., 0]
    assert np.allclose(offset, LASH_OFFSET * normal, atol=1e-7)
    fixed = groom[:, 1:, :3].astype(float) @ rotate.transpose(0, 2, 1)
    mobile = adaptive[:, :, :3].astype(float) @ rotate.transpose(0, 2, 1)
    # Repeat the final CP in unused columns only for rectangular reductions.
    mobile = mobile[np.arange(len(mobile))[:, None], np.minimum(np.arange(mobile.shape[1]), counts[:, None])]
    valid = np.ones(len(roots), bool)
    metrics = {}
    for collider in colliders:
        skin_sd, _, nearest = collider.signed_distance(roots)
        start_sd = collider.signed_distance(roots + offset)[0]
        gain = start_sd - skin_sd
        valid &= (gain > 0) & (start_sd > 0.001)
        legacy = np.concatenate([np.zeros_like(fixed[:, :1]), fixed], axis=1)
        for label, curve in (("legacy", legacy), ("adaptive", mobile)):
            tangent = unit(curve[:, 1] - curve[:, 0])
            emergence = dot(tangent, normal)
            mid = 0.5 * (curve[:, 1:] + curve[:, :-1])
            samples = np.concatenate([curve[:, 1:], mid], axis=1)
            sd = collider.signed_distance(roots[:, None] + samples)[0]
            valid &= (sd.min(1) > 0.001) & (dot(tangent, nearest) > 0)
            valid &= emergence >= (np.sqrt(0.5) if label == "legacy" else 0.)
            # The legacy attachment is exactly on the source triangle. Its
            # signed plane distance is zero, regardless of KD sample error.
            plane_sd = dot(roots - vertices[faces[ids, 0]], normal)
            buried = start_sd < 0 if label == "adaptive" else plane_sd < -1e-10
            valid &= ~buried
            size = curve.shape[1] - 1
            report = {
                "buried_roots_pct": float(buried.mean() * 100),
                "buried_seg0_midpoints_pct": float((sd[:, size] < 0).mean() * 100),
                "buried_control_points_pct": float((sd[:, :size] < 0).mean() * 100),
                "negative_emergence_pct": float((emergence < 0).mean() * 100),
                "min_emergence_deg": float(np.degrees(np.arcsin(emergence.clip(-1, 1))).min()),
                "min_cp_and_midpoint_sd_cm": float(sd.min()),
                "min_offset_gain_cm": float(gain.min()),
                "min_offset_sd_cm": float(start_sd.min()),
            }
            if label in metrics:
                for key, value in report.items():
                    reduce = max if key.endswith("_pct") else min
                    report[key] = reduce(value, metrics[label][key])
            metrics[label] = report
    return valid, metrics


def build_eyelash_strands(rng, species, faces, groups, udim, poses):
    vertices = poses["Rest"][0]
    chunks, offsets = [], []
    suppressed = 0
    for side in ("left", "right"):
        for upper, count in ((True, 150), (False, 70)):
            rim, along, eye = find_eyelid_rim_tris(vertices, faces, groups, udim, side, upper, species=species)
            # Oversample, then stratify the surviving follicles along each lid.
            m = count * 8
            pick_tri = rng.integers(len(rim), size=m)
            ids = rim[pick_tri]
            uv = rng.dirichlet([1.5] * 3, size=m)[:, 1:].astype("<f4").astype(float)
            roots, frame = triangle_roots(vertices, faces, ids, uv)
            n = frame[:, :, 2]
            t = along[pick_tri]
            b = unit(np.cross(n, t))
            b *= np.sign(b[:, 1:2]) * (1 if upper else -1)
            axes = np.stack([t, n, b], axis=1)
            assert np.allclose(axes @ axes.transpose(0, 2, 1), np.eye(3), atol=1e-7)
            assert (t[:, 0] * eye[0] > 0).all() and (b[:, 1] * (1 if upper else -1) > 0).all()
            keep = dot(n, roots - eye) > 0
            if species == "orc":
                scar = orc_scar_eval(roots)[0] > SCAR_SUPPRESS_THRESHOLD
                suppressed += int(scar.sum())
                keep &= ~scar

            lateral = roots[:, 0] * np.sign(eye[0])
            u = (lateral - lateral.min()) / np.ptp(lateral)
            k = 16 if upper else 10
            edges = np.r_[0., np.cumsum(rng.lognormal(0, 0.48, k))]
            edges /= edges[-1]
            clump = np.searchsorted(edges[1:], u).clip(max=k - 1)
            center = (edges[clump] + edges[clump + 1]) / 2
            splay = 0.06 + 0.13 * u + rng.normal(0, 0.045, m) + rng.normal(0, 0.065, k)[clump]
            tilt = splay[:, None] + (center - u)[:, None] * (2.8 * U)
            length = (0.58 + 0.46 * u if upper else 0.42 + 0.18 * u)
            length *= rng.uniform(0.89, 1.11, k)[clump] * rng.uniform(0.90, 1.10, m)
            length *= 0.9 if species == "orc" else 1.
            curl = (1.04 if upper else 0.67) * rng.uniform(0.84, 1.12, k)[clump]
            pitch = 0.24 + rng.normal(0, 0.035, (m, 1)) + curl[:, None] * U**1.75
            flow = np.cos(pitch)[..., None] * n[:, None] + np.sin(pitch)[..., None] * b[:, None]
            flow = unit(flow + tilt[..., None] * t[:, None])
            start = (LASH_OFFSET * n).astype("<f4")
            disp = start[:, None] + np.cumsum(flow, axis=1) * (length / NUM_SEGS)[:, None, None]
            widths = build_width_taper(rng, DIAMETERS[species][4], np.ones(m))
            groom = pack_strand_group(ids, uv, 5, disp, widths)
            source = groom.copy()
            source[:, 0, :3] = start
            source[:, 0, 3] = widths[:, 0]
            adaptive, counts, _, error = adaptive_curve(source, 5)
            keep &= error <= PACKING[5][2]
            for pose in poses.values():
                keep &= lash_clearance(groom, start, adaptive, counts, vertices, faces, pose)[0]
            choices = np.flatnonzero(keep)
            if len(choices) < count:
                raise ValueError(f"{species} {side} upper={upper}: only {len(choices)} verified lashes")
            choices = choices[np.argsort(lateral[choices])]
            bins_i = np.linspace(0, len(choices), count + 1, dtype=int)
            order = np.array([rng.integers(bins_i[i], max(bins_i[i] + 1, bins_i[i + 1])) for i in range(count)], dtype=int)
            chosen = choices[order]
            chunks.append(groom[chosen])
            offsets.append(start[chosen])
    return np.concatenate(chunks), np.concatenate(offsets), suppressed


def orc_steps(rng, roots, normals, zone, group, anchor, knot):
    x, y, z = roots.T
    n = len(x)
    u = np.arange(1, NUM_ROWS)[None, :, None] / NUM_SEGS
    if group == "topknot":
        parent, tuft, fly = lock_guides(rng, roots, np.zeros(n), 96)
        scatter = rng.normal(size=roots.shape)
        spread = 0.8 * scatter[parent] + rng.normal(0, 0.18, (480, 3))[tuft]
        spread += scatter * np.where(fly, 0.85, 0.14)[:, None]
        # Lift the first Bezier handle along the scalp before gathering.
        p1 = roots + 3.5 * normals + 0.58 * (knot - roots)
        p1[:, 1] += 2.5
        p2 = knot + [0, 2.6, -5.5] + spread * [0.64, 0.22, 0.48]
        p3 = knot + [0, -6.8, -11.7] + spread * [1.42, 0.61, 1.62]
        world = ((1-u)**3 * roots[:, None] + 3*(1-u)**2*u * p1[:, None]
                 + 3*(1-u)*u**2 * p2[:, None] + u**3 * p3[:, None])
        phase = rng.uniform(-np.pi, np.pi, n)[parent, None] + rng.uniform(5, 8, n)[parent, None] * u[:, :, 0]
        world[:, :, 0] += 0.4 * np.sin(phase) * u[:, :, 0]**2
        world[:, :, 1] += 0.23 * np.cos(phase) * u[:, :, 0]**2
        # Only the frontal transition grows short vellus hairs.
        scale = 1 - 0.6 * (1 - zone) * smooth(3.5, 7, z)
        steps = np.diff(world, axis=1, prepend=roots[:, None]) * scale[:, None, None]
        return steps, fly

    sign = np.sign(x)
    tie = anchor + [2.9, -1.35, -2.3]
    center = np.tile(tie, (n, NUM_SEGS, 1))
    center[:, :, 0] *= sign[:, None]
    t = u[:, :, 0]
    # A C1 blend avoids stalling where the separate locks join the plait.
    drape = np.maximum(t - 0.18, 0) / 0.82
    center[:, :, 0] += sign[:, None] * (0.84 * np.sin(drape * 2.7) - 0.25 * drape)
    center[:, :, 1] -= 15.8 * drape
    center[:, :, 2] += 4.8 * drape**1.55 - 1.12 * np.sin(2.3 * drape)
    phase = rng.integers(0, 3, (n, 1)) * (2 * np.pi / 3) + 4 * np.pi * t
    envelope = smooth(0.16, 0.43, t) * (1 - 0.44 * np.exp(-((t - 0.86) / 0.075)**2))
    center[:, :, 0] += envelope * (0.36 * np.cos(phase) + rng.normal(0, 0.12, (n, 1)))
    center[:, :, 2] += envelope * (0.25 * np.sin(phase) + rng.normal(0, 0.11, (n, 1)))
    glide = roots[:, None] + 2.4 * normals[:, None] * np.sin(np.minimum(u * 5, np.pi / 2))
    world = glide + smooth(0., 0.39, u) * (center - glide)
    return np.diff(world, axis=1, prepend=roots[:, None]), np.zeros(n, bool)


def root_zones(rng, rest_v, opaque_faces, groups, udim, orc):
    pool_n = 1_450_000 if orc else 1_250_000
    tri_idx, uv, p = sample_candidate_pool(rng, rest_v, opaque_faces, groups, udim, pool_n)
    m_ear = smooth_vert_mask(groups["ears"], opaque_faces, 1)
    m_lip_in = smooth_vert_mask(groups["upper_lip"] | groups["lower_lip"], opaque_faces, 1)
    m_ulip_r = smooth_vert_mask(groups["upper_lip_region"], opaque_faces, 1)
    m_llip_r = smooth_vert_mask(groups["lower_lip_region"], opaque_faces, 1)
    m_chin = smooth_vert_mask(groups["chin_region"], opaque_faces, 2)
    m_cheek = smooth_vert_mask(groups["left_cheek_region"] | groups["right_cheek_region"], opaque_faces, 2)
    m_parotid = smooth_vert_mask(groups["left_parotid_region"] | groups["right_parotid_region"], opaque_faces, 2)
    m_nose = smooth_vert_mask(groups["nose_region"], opaque_faces, 1)
    m_eye = smooth_vert_mask(groups["eye_sockets"] | groups["left_orbital_region"] | groups["right_orbital_region"], opaque_faces, 1)
    m_brow = smooth_vert_mask(groups["left_brow_region"] | groups["right_brow_region"] | groups["middle_brow_region"], opaque_faces, 1)

    v_ear = compute_bary_vertex_weights(m_ear, opaque_faces, tri_idx, uv)
    v_lip = compute_bary_vertex_weights(m_lip_in, opaque_faces, tri_idx, uv)
    v_ulip_r = compute_bary_vertex_weights(m_ulip_r, opaque_faces, tri_idx, uv)
    v_llip_r = compute_bary_vertex_weights(m_llip_r, opaque_faces, tri_idx, uv)
    v_chin = compute_bary_vertex_weights(m_chin, opaque_faces, tri_idx, uv)
    v_cheek = compute_bary_vertex_weights(m_cheek, opaque_faces, tri_idx, uv)
    v_parotid = compute_bary_vertex_weights(m_parotid, opaque_faces, tri_idx, uv)
    v_nose = compute_bary_vertex_weights(m_nose, opaque_faces, tri_idx, uv)
    v_eye = compute_bary_vertex_weights(m_eye, opaque_faces, tri_idx, uv)
    v_brow = compute_bary_vertex_weights(m_brow, opaque_faces, tri_idx, uv)

    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ax = np.abs(x)
    no_ear = 1.0 - smooth(0.14, 0.50, v_ear)
    no_lip = 1.0 - smooth(0.12, 0.45, v_lip)
    no_nose = 1.0 - smooth(0.20, 0.62, v_nose)
    no_eye = 1.0 - smooth(0.10, 0.42, v_eye)


    patch = (0.55 * np.sin(1.15*x + 0.77*y) * np.cos(1.31*z - 0.65*x)
             + 0.30 * np.sin(2.6*x - 1.48*y + 1.57*z) + 0.15 * np.cos(6.3*x + 3.6*y - 4.2*z))
    bays = (0.80 + 0.14 * np.tanh(x)) * np.exp(-((ax - 4.25) / 1.22)**2)
    peak = -0.46 * np.exp(-((x - 0.18) / 0.86)**2)
    wave = 0.32 * np.sin(1.42*x + 0.57*z) + 0.15 * np.sin(3.26*x - 0.74*z + 1.1)
    wave += 0.083 * np.cos(7.48*x + 1.3*z)
    fringe = (bays + peak + wave) * smooth(4.2, 8.5, z)
    neck = smooth(17.75, 19.25, y + 0.16 * (10.6 - z) + 0.35 * patch)
    beard_zone = np.maximum.reduce([
        v_chin * 1.15, v_llip_r * (1 - smooth(22.6, 23.25, y)), v_parotid, v_cheek,
    ])
    cheek = (24.65 if orc else 22.35) + 0.45 * ax + 0.68 * patch
    fade = 1 - smooth(cheek - 1.35, cheek + 1.25, y)
    sideburn = smooth(0.20, 0.68, v_parotid) * (1 - smooth(27.65, 29.15, y - 0.43 * patch))
    beard = smooth(0.14, 0.53, beard_zone) * np.maximum(fade, sideburn) * neck * no_lip * no_ear * no_nose
    beard *= np.clip(0.90 + 0.42 * patch, 0, 1)
    anchor = knot = None
    if orc:
        ears = rest_v[groups["ears"] & (rest_v[:, 0] > 0)]
        anchor = np.array([np.clip(np.percentile(ears[:, 0], 18) - 1.1, 4, 5.2),
                           np.clip(np.percentile(ears[:, 1], 90) - 0.4, 31.8, 34.4),
                           min(np.percentile(ears[:, 2], 25) - 0.5, -0.2)])
        knot = np.array([0., rest_v[groups["skin"], 1].max() + 1.65, -2.5])
        width = 4.6 + 1.8 * (1 - smooth(-3.5, 2.5, z))
        crest = (1 - smooth(width - 0.85, width + 0.55, ax)) * smooth(35.1, 36.3, y + 0.52 * (6.2 - z) - fringe)
        rear = smooth(27., 29.8, y) * (1 - smooth(-0.4, 2.4, z)) * (1 - smooth(5.8, 7.2, ax))
        weights = {"topknot": np.maximum(crest, rear) * no_ear}
        braid = np.exp(-(((ax - anchor[0]) / 1.75)**2 + ((y - anchor[1]) / 2.05)**2 + ((z - anchor[2]) / 2.25)**2))
        weights["braids"] = braid * no_ear * (1 - smooth(1., 2.2, z)) * smooth(0.002, 0.028, braid)
        stache = (smooth(0.18, 0.55, v_ulip_r) * smooth(23.62, 24.15, y)
                  * (1 - smooth(25.10, 25.52, y)) * smooth(0.75, 1.80, ax)
                  * (1 - smooth(3.75, 4.42, ax)) * smooth(11., 12.2, z))
        arch = 31.12 - 0.4 * np.exp(-(ax / 1.85)**2) + 0.56 * smooth(1, 4.8, ax)
        height = 0.72 - 0.24 * smooth(4.1, 6.1, ax)
        inner, outer = 0.38, 6.3
    else:
        line = (25.8 + 9.5 * smooth(-1, 2.5, z) - 4.6 * smooth(2.2, 5.2, z)
                + 4.4 * smooth(6.2, 10.6, z) + fringe)
        scalp = smooth(line - 0.60, line + 0.60, y) * no_ear * no_eye
        bridge = (smooth(1.2, 3., z) * (1 - smooth(6.8, 8.6, z)) * smooth(23.2, 25., y)
                  * (1 - smooth(32.5, 35.5, y)) * smooth(4.6, 5.8, ax) * no_ear)
        weights = {"scalp": np.maximum(scalp, bridge) * (1 - (1 - smooth(32.8, 34., y)) * smooth(7.4, 9.2, z))}
        dip = ((1 - smooth(0.85, 1.65, ax)) * smooth(21.2, 22., y)
               * (1 - smooth(22.5, 23., y)) * smooth(11.6, 12.5, z))
        beard *= 1 - 0.62 * dip
        stache = (smooth(0.22, 0.60, v_ulip_r) * smooth(23.60, 23.92, y + 0.12 * ax)
                  * (1 - smooth(24.75, 25.10, y + 0.11 * ax))
                  * (1 - smooth(2.55, 3.28, ax)) * smooth(11.5, 12.4, z))
        arch = 31.52 + 0.56 * np.sin(np.clip((ax - 1.02) / 3.45, 0, 1) * 2.38)
        height = 0.47 - 0.17 * smooth(3.4, 5.1, ax)
        inner, outer = 0.86, 5.48
    arch += 0.10 * patch + 0.048 * np.sin(5.3 * x + z)
    edge = ax + 0.12 * patch
    brow = (smooth(0.10, 0.4, v_brow) * smooth(inner, inner + 0.78, edge)
            * (1 - smooth(outer - 1.12, outer, edge)) * smooth(9.4, 10.8, z)
            * (1 - smooth(0.19 * height, 1.32 * height, abs(y - arch))) * no_eye)
    weights.update(beard=beard, mustache=stache * no_lip * no_nose, eyebrows=brow)
    suppression = {}
    if orc:
        scar = orc_scar_eval(p)[0]
        for name, prob in weights.items():
            suppression[name] = int(((prob > 0.15) & (scar > SCAR_SUPPRESS_THRESHOLD)).sum())
            prob *= 1 - smooth(0.08, SCAR_SUPPRESS_THRESHOLD, scar)
    return tri_idx, uv, p, weights, anchor, knot, suppression


def build_groom(species, faces, groups, udim, poses):
    orc = species == "orc"
    rng = np.random.default_rng(202602 if orc else 202601)
    rest, colliders = poses["Rest"]
    counts = ORC_COUNTS if orc else HUMAN_COUNTS
    tri, uv, pool, weights, anchor, knot, suppression = root_zones(rng, rest, faces, groups, udim, orc)
    available = np.ones(len(pool), bool)
    curves, slices = [], []
    stats = {"counts": dict(counts, eyelashes_per_eye={"upper": 150, "lower": 70}), "zones": {}}
    cursor = 0
    for name, prob in weights.items():
        count = counts[name]
        print(f"  {name} ({count})", flush=True)
        n = int(count * 1.13)
        group = {"scalp": 1, "topknot": 1, "braids": 1, "beard": 2, "mustache": 3, "eyebrows": 4}[name]
        if name == "braids":
            k = np.concatenate([pick(rng, available, prob * (pool[:, 0] * side > 0), n // 2) for side in (1, -1)])
        else:
            k = pick(rng, available, prob, n)
        roots = pool[k]
        normal = colliders[0].root_normals(tri[k], faces, rest, uv[k])
        zone = prob[k].clip(0, 1) if name not in ("mustache", "braids") else np.ones(len(k))
        if name == "scalp":
            steps, fly, under, front = scalp_steps(rng, roots, normal, zone)
        elif group == 1:
            steps, fly = orc_steps(rng, roots, normal, zone, name, anchor, knot)
        else:
            steps = facial_steps(rng, roots, normal, zone, group, orc)
        disp, good = relax(roots, normal, steps, colliders)
        # Coarser chords can graze a surface between the original samples.
        # Check their actual f32 CPs and midpoints before accepting a root.
        source = np.zeros((len(k), NUM_ROWS, 4), dtype="<f4")
        source[:, 1:, :3] = disp
        cp, segs, _, errors = adaptive_curve(source, group)
        good &= errors <= PACKING[group][2]
        check = np.flatnonzero(good & (segs < NUM_SEGS))
        rows, cols = np.nonzero(np.arange(cp.shape[1] - 1) < segs[check, None])
        strands = check[rows]
        end = cp[strands, cols + 1, :3].astype(float)
        mid = (end + cp[strands, cols, :3]) / 2
        samples = roots[strands, None] + np.stack([end, mid], axis=1)
        for collider in colliders:
            sd = collider.signed_distance(samples)[0]
            good[strands[sd.min(1) < MIN_CLEARANCE_CM]] = False
        _, frame = triangle_roots(rest, faces, tri[k], uv[k])
        good &= dot(disp[:, 0], frame[:, :, 2]) > 0
        if name == "scalp":
            good &= ~front | (disp[:, :, 1].min(1) >= -0.02)
        if name == "braids":
            sides = [np.flatnonzero(good & (roots[:, 0] * side > 0))[:count // 2] for side in (1, -1)]
            chosen = np.concatenate(sides)
            stats["braid_anchor_cm"] = anchor.tolist()
            stats["braid_twist_total_rad"] = 4 * np.pi
            stats["braid_roots_in_front_of_ear_z_gt_2_4"] = int((roots[chosen, 2] > 2.4).sum())
        else:
            chosen = np.flatnonzero(good)[:count]
        if len(chosen) != count:
            raise ValueError(f"{species}/{name}: {len(chosen)} clean curves for {count} roots")
        if name in ("scalp", "topknot"):
            stats["flyaway_fraction_measured"] = float(fly[chosen].mean())
        if name == "scalp":
            stats["counts"]["scalp_under_layer"] = int(under[chosen].sum())
            stats["forehead_downward_dip_strands"] = int((disp[chosen[front[chosen]], :, 1].min(1) < -0.02).sum())
        if name == "topknot":
            stats["knot_pos_cm"] = knot.tolist()
        ids = k[chosen]
        widths = build_width_taper(rng, DIAMETERS[species][group - 1], zone[chosen])
        if name == "scalp":
            # Close-hugging under-layer has slightly fuller natural shaft (~0.083 mm) while outer locks stay 0.068 mm silky!
            widths *= np.where(under[chosen], 1.16, 0.94)[:, None]
        curves.append(pack_strand_group(tri[ids], uv[ids], group, disp[chosen], widths))
        stats["zones"][name] = {"transition_strands": int((zone[chosen] < 0.95).sum()),
                                "collision_rejections": int((~good).sum())}
        slices.append(("braid" if name == "braids" else name, cursor, cursor + count))
        cursor += count

    lashes, start, suppressed = build_eyelash_strands(rng, species, faces, groups, udim, poses)
    assert len(lashes) == counts["eyelashes"]
    if orc:
        suppression["eyelashes"] = suppressed
        stats["scar_suppression"] = {"threshold": SCAR_SUPPRESS_THRESHOLD, "suppressed_candidates": suppression}
    offsets = np.zeros((NUM_STRANDS, 3), dtype="<f4")
    offsets[cursor:] = start
    slices.append(("eyelashes", cursor, NUM_STRANDS))
    return np.concatenate([*curves, lashes]), offsets, slices, stats


def verify_groom(
    name: str,
    groom: np.ndarray,
    rest_v: np.ndarray,
    opaque_faces: np.ndarray,
    udim: np.ndarray,
    slices: list[tuple[str, int, int]],
    groups: dict,
    poses: dict,
    meta: np.ndarray,
    packed: np.ndarray,
    is_orc: bool,
) -> dict:
    assert groom.shape == (NUM_STRANDS, NUM_ROWS, 4), f"{name}: bad shape {groom.shape}"
    assert groom.dtype == np.dtype("<f4"), f"{name}: bad dtype {groom.dtype}"
    assert groom.nbytes == EXPECTED_BYTES, f"{name}: bad byte count {groom.nbytes} != {EXPECTED_BYTES}"
    assert np.isfinite(groom).all(), f"{name}: NaN/Inf detected!"

    tri_idx = groom[:, 0, 0].astype(np.int32)
    assert int(tri_idx.min()) >= 0 and int(tri_idx.max()) < len(opaque_faces), f"{name}: tri_idx OOB"
    b1 = groom[:, 0, 1].astype(np.float64)
    b2 = groom[:, 0, 2].astype(np.float64)
    b0 = 1.0 - b1 - b2
    grp = groom[:, 0, 3].astype(np.int32)

    all_udim_1001 = bool((udim[opaque_faces[tri_idx]] == 1001).all())
    all_inside = bool((b0 >= 0.0).all() and (b1 >= 0.0).all() and (b2 >= 0.0).all())
    unique_roots = len(set(zip(tri_idx.tolist(), groom[:, 0, 1].tolist(), groom[:, 0, 2].tolist())))
    all_distinct = unique_roots == NUM_STRANDS

    deltas = groom[:, 1:, :3].astype(np.float64)
    prev_d = np.zeros_like(deltas)
    prev_d[:, 1:, :] = deltas[:, :-1, :]
    seg_len_mm = np.linalg.norm(deltas - prev_d, axis=-1) * 10.0
    min_seg_mm = float(seg_len_mm.min())
    taper_ok = bool((groom[:, NUM_ROWS - 1, 3] < groom[:, 1, 3]).all())
    widths_pos = bool((groom[:, 1:, 3] > 0.0).all())

    assert all_udim_1001, f"{name}: non-UDIM-1001 triangles found!"
    assert all_inside, f"{name}: barycentric out of bounds!"
    assert all_distinct, f"{name}: duplicate roots ({unique_roots}/{NUM_STRANDS})!"
    assert min_seg_mm > MIN_SEG_MM_GATE, f"{name}: min seg {min_seg_mm:.4f} mm <= {MIN_SEG_MM_GATE} mm!"
    assert taper_ok, f"{name}: tip taper violated!"
    assert widths_pos, f"{name}: non-positive widths!"

    # Verify root recomputation & rigid orthonormal frame preservation
    f = opaque_faces[tri_idx]
    ra = rest_v[f[:, 0]].astype(np.float64)
    rb = rest_v[f[:, 1]].astype(np.float64)
    rc = rest_v[f[:, 2]].astype(np.float64)
    r_edge = ra + (rb - ra) * b1[:, None] + (rc - ra) * b2[:, None]
    r_bary = ra * b0[:, None] + rb * b1[:, None] + rc * b2[:, None]
    root_err_mm = float(np.linalg.norm(r_edge - r_bary, axis=-1).max() * 10.0)
    fr = basis(ra, rb, rc)
    ortho_err = float(np.abs(np.matmul(np.swapaxes(fr, -1, -2), fr) - np.eye(3)).max())

    assert (groups["skin_exterior"][f]).all()
    assert np.array_equal(meta[:, 0], groom[:, 0])
    first, count = meta[:, 1, :2].astype(int).T
    lashes = grp == 5
    assert lashes.sum() == 440 and not packed[first[~lashes], :3].any()
    starts = packed[first[lashes], :3]
    cp = packed[first[lashes, None] + np.minimum(np.arange(6), count[lashes, None])]
    audit = {}
    for label, pose in poses.items():
        ok, report = lash_clearance(groom[lashes], starts, cp, count[lashes], rest_v, opaque_faces, pose)
        assert ok.all(), f"{name}/{label}: {(~ok).sum()} lash violations: {report}"
        assert all(value == 0 for layout in report.values() for k, value in layout.items() if k.endswith("_pct"))
        audit[label] = report

    collider, independent = poses["Rest"][1]
    world_c = np.concatenate([r_edge[:, None], r_edge[:, None] + deltas], axis=1)
    mid = 0.5 * (world_c[:, :-1] + world_c[:, 1:])
    sd_cp = independent.signed_distance(world_c[:, 1:])[0]
    sd_mid = independent.signed_distance(mid)[0]
    primary_cp = collider.signed_distance(world_c[:, 1:])[0]
    primary_mid = collider.signed_distance(mid)[0]
    buried_seg0_pct = float((sd_mid[:, 0] < 0).mean() * 100)
    buried_pts_pct = float((sd_cp < 0).mean() * 100)
    dt_all = unit(np.diff(world_c, axis=1))
    bend_all = bends(dt_all)
    emergence = dot(dt_all[:, 0], fr[:, :, 2])
    assert (emergence > 0).all(), f"{name}: negative emergence {(emergence <= 0).sum()}"
    per_slice = {}
    for sname, s0, s1 in slices:
        s = slice(s0, s1)
        q = r_edge[s, None] + deltas[s, :1] * np.linspace(0.125, 1., 8)[None, :, None]
        first_sd = independent.signed_distance(q)[0]
        bend = bend_all[s]
        lengths = seg_len_mm[s].sum(axis=1) / 10
        straight = np.linalg.norm(deltas[s, -1], axis=1) / lengths
        widths = meta[s, 1, 2].astype(float)
        tips = groom[s, -1, 3].astype(float)
        em_deg = np.degrees(np.arcsin(emergence[s].clip(-1, 1)))
        clearance = min(float(field[s].min()) for field in (sd_cp, sd_mid, primary_cp, primary_mid))
        assert clearance >= (0 if sname == "eyelashes" else MIN_CLEARANCE_CM), (name, sname, clearance)
        p50, p95 = np.percentile(bend, [50, 95])
        assert bend.max() < 45 and p95 < 20, (name, sname, p50, p95, bend.max())
        if sname == "beard":
            assert 5 <= p50 <= 12 and 0.82 <= straight.mean() <= 0.91, (name, p50, straight.mean())
        if sname == "eyebrows":
            assert 4 <= p50 <= 9, (name, p50)
        per_slice[sname] = {
            "count": s1 - s0,
            "mean_root_width_cm": float(widths.mean()), "median_root_width_cm": float(np.median(widths)),
            "mean_tip_width_cm": float(tips.mean()), "median_tip_width_cm": float(np.median(tips)),
            "root_width_cv": float(widths.std() / widths.mean()),
            "root_log_std": float(np.log(widths).std()),
            "root_width_p05_p95_cm": np.percentile(widths, [5, 95]).tolist(),
            "mean_arc_len_cm": float(lengths.mean()), "mean_straightness": float(straight.mean()),
            "min_seg_mm": float(seg_len_mm[s].min()), "min_clearance_cm": clearance,
            "seg0_mid_buried_pct": float((sd_mid[s, 0] < 0).mean() * 100),
            "gt50_seg0_buried_pct": float(((first_sd < 0).mean(1) > 0.5).mean() * 100),
            "median_seg0_min_depth_mm": float(np.median(first_sd.min(1)) * 10),
            "pts_buried_pct": float((sd_cp[s] < 0).mean() * 100),
            "cv_buried_gt_0_5mm_any_pct": float((sd_cp[s] < -0.05).any(1).mean() * 100),
            "emergence_med_deg": float(np.median(em_deg)), "emergence_neg_pct": float((em_deg < 0).mean() * 100),
            "bend_p50_deg": float(p50), "bend_p95_deg": float(p95), "bend_max_deg": float(bend.max()),
        }
    assert buried_seg0_pct == 0 and buried_pts_pct == 0
    scar_info = None
    if is_orc:
        sc, _ = orc_scar_eval(r_edge)
        above = int((sc > SCAR_SUPPRESS_THRESHOLD).sum())
        assert above == 0, f"{name}: orc_scar_core_strands={above} > 0!"
        scar_info = {
            "source": "gnm_shared_scene.wgsl::orc_scar_eval",
            "threshold": SCAR_SUPPRESS_THRESHOLD,
            "orc_scar_core_strands": above,
            "max_scar_core": round(float(sc.max()), 5),
        }

    return {
        "exact_byte_size": int(groom.nbytes),
        "all_finite": True,
        "all_udim_1001": all_udim_1001,
        "all_barycentrics_inside": all_inside,
        "unique_roots": unique_roots,
        "all_roots_distinct": all_distinct,
        "min_seg_mm": round(min_seg_mm, 4),
        "p01_seg_mm": round(float(np.percentile(seg_len_mm, 1)), 4),
        "tip_taper_ok": taper_ok,
        "max_root_bary_err_mm": root_err_mm,
        "max_basis_ortho_err": ortho_err,
        "buried_seg0_pct": round(buried_seg0_pct, 4),
        "buried_pts_pct": round(buried_pts_pct, 4),
        "scar_check": scar_info,
        "eyelash_pose_audit": audit,
        "per_slice": per_slice,
    }



def build_species(species, faces, groups):
    rest_path = FACE_TABLES / ("Rest_human.bin" if species == "human" else "Rest_orc_hero.bin")
    rest = np.fromfile(rest_path, "<f4").reshape(NUM_VERTS, 3, 4)
    udim = rest[:, 1, 1].astype(int)
    assert np.array_equal(udim == 1001, groups["skin"])
    poses = {}
    for name, vertices in expression_poses(rest, species):
        if name == "Rest":
            colliders = (
                HeadSurfaceCollider(vertices, faces, udim, seed=202611 if species == "human" else 202612),
                HeadSurfaceCollider(vertices, faces, udim, independent=True, n_area_samples=400_000, seed=0),
            )
        else:
            # Non-Rest poses audit eyelash clearance; restrict to upper-face triangles (y > 24, z > 3) for 10x faster exact queries.
            tri_c = vertices[faces].mean(axis=1)
            eye_zone = (tri_c[:, 1] > 24.0) & (tri_c[:, 2] > 3.0)
            eye_faces = faces[eye_zone]
            colliders = (
                HeadSurfaceCollider(vertices, eye_faces, udim, n_area_samples=80_000, seed=202611 if species == "human" else 202612),
                HeadSurfaceCollider(vertices, eye_faces, udim, independent=True, n_area_samples=120_000, seed=0),
            )
        poses[name] = vertices, colliders
    groom, offsets, slices, stats = build_groom(species, faces, groups, udim, poses)
    meta, cp, adaptive = pack_adaptive(groom, offsets, np.random.default_rng(20261226))
    verified = verify_groom(species, groom, poses["Rest"][0], faces, udim, slices, groups, poses, meta, cp, species == "orc")
    base = "Groom_" + species
    files = {OUT_TABLES / (base + suffix + ".bin"): data for suffix, data in
             (("_v2", groom), ("_adaptive_meta", meta), ("_adaptive_cps", cp))}
    paths = list(files)
    adaptive.update(meta_path=str(paths[1]), cps_path=str(paths[2]), meta_bytes=meta.nbytes, cps_bytes=cp.nbytes)
    return files, {"path": str(paths[0]), "bytes_written": groom.nbytes, "rest_source": str(rest_path),
                   "build_stats": stats, "verification": verified, "adaptive": adaptive}


def main():
    OUT_TABLES.mkdir(parents=True, exist_ok=True)
    with np.load(WEIGHTS_DIR / "gnm_head.npz", allow_pickle=False) as head:
        groups = dict(zip(head["vertex_group_names"], head["vertex_groups"] > 0.5))
    faces = np.fromfile(FACE_TABLES / "OpaqueFaces.bin", "<f4").astype(int).reshape(-1, 3)
    manifest = {"schema": {
        "num_strands": NUM_STRANDS, "rows_per_strand": NUM_ROWS, "num_segments": NUM_SEGS,
        "dtype": "vec4<f32> little-endian", "expected_bytes": EXPECTED_BYTES,
        "groups": {1: "scalp/topknot/braids", 2: "beard/stubble", 3: "mustache", 4: "eyebrows", 5: "eyelashes"},
        "sigma_ln": SIGMA_LN, "scale_range": [0.55, 1.75], "median_root_tip_cm": DIAMETERS,
        "lash_offset_cm": LASH_OFFSET, "adaptive_meta_rows": 2, "adaptive_cp_capacity": CAPACITY,
    }}
    outputs = {}
    for species in DIAMETERS:
        print(f"Building and verifying {species}...", flush=True)
        files, manifest[species + "_v2"] = build_species(species, faces, groups)
        outputs.update(files)
    # Publish only after both species pass, never through a worktree symlink.
    document = json.dumps(manifest, indent=2, allow_nan=False)
    for path, data in outputs.items():
        write_f32(path, data)
        assert path.stat().st_size == data.nbytes
    manifest_path = OUT_DIR / "groom_v2_manifest.json"
    if manifest_path.is_symlink():
        manifest_path.unlink()
    manifest_path.write_text(document + "\n")
    print(document)


if __name__ == "__main__":
    main()

