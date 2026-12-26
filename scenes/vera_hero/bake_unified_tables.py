#!/usr/bin/env python3
"""Bake LFAP v1, a 44,650,560-byte little-endian face atlas, and portrait presets.

N retains the four full-UV anatomy slices. S/T and W/D share a cropped UV square.
The relief and fold synthesis here is adapted from Skyrim Max bake_skin.py and
bake_folds.py. Only static rig tables can depend on that checkout at bake time.
"""

from __future__ import annotations

import json
import time
from pathlib import Path
from tempfile import NamedTemporaryFile

import numpy as np
from scipy.ndimage import distance_transform_edt, map_coordinates
from scipy.spatial import cKDTree

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = REPO_ROOT / "out" / "aaa_hero_unified"
TABLES_DIR = OUT_DIR / "tables"
WEIGHTS_DIR = OUT_DIR.parent / "character-weights"
AAA_TABLES = OUT_DIR.parent / "aaa_face_sprint/tables"
LANE02_TABLES = OUT_DIR.parent / "gnm_wave2/lane02_gpu_contact_stack/tables"
LANE03_TABLES = OUT_DIR.parent / "gnm_wave2/lane03_gnm_groom/tables"
STATIC_TABLES = Path("/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables")

N_BASE, S_BASE, T_BASE, W_BASE, D_BASE, TOTAL_WORDS = 16, 5_505_040, 8_290_320, 9_682_960, 11_075_600, 11_162_640
S_SLOPE_MAX, T_BLOOD_MAX, T_BROWN_MAX, T_ROUGH_MAX, W_SLOPE_MAX = 1.2, 0.52, 0.24, 0.10, 5.0
NUM_VERTS = 17821
ATLAS_RES = 1024


def smooth(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def write_local(path: Path, data: bytes | np.ndarray) -> int:
    # Generated presets may already be symlinks into the reference checkout.
    # Rename a fresh local inode over the link without opening its target.
    if path.parent.resolve() != path.parent or not path.is_relative_to(OUT_DIR):
        raise ValueError(f"Non-local output directory: {path.parent}")
    with NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        size = tmp.write(data)
    Path(tmp.name).replace(path)
    return size


def link_static_tables() -> dict[str, str]:
    sources = {
        AAA_TABLES: ["ExprBasis.bin", "OpaqueDraw.bin", "CorneaDraw.bin", "Ring.bin", "Stars.bin",
                     "Rest_human.bin", "Rest_orc_hero.bin", "TissueZone_human.bin", "TissueZone_orc_hero.bin",
                     "Expr_neutral.bin", "Expr_human_smile.bin", "Expr_orc_snarl.bin"],
        LANE03_TABLES: ["Expr_human_blink.bin"],
        LANE02_TABLES: ["RigidMeta.bin", "EyeMeta.bin", "CorneaLUT.bin", "DrapeBasis.bin",
                        "DrapeMeta.bin", "EyeLinks.bin", "Pose_human_smile_after.bin"],
    }
    poses = {f.name for root in (LANE02_TABLES, STATIC_TABLES) for f in root.glob("Pose*.bin")}
    sources[LANE02_TABLES].extend(sorted(poses - set(sources[LANE02_TABLES])))
    linked = {}
    for root, names in sources.items():
        for name in names:
            dst = TABLES_DIR / name
            if not dst.is_file():
                src = root / name
                if not src.is_file():
                    src = STATIC_TABLES / name
                if not src.is_file():
                    raise FileNotFoundError(f"Missing static table {name} in {root} and {STATIC_TABLES}")
                if dst.is_symlink():
                    dst.unlink()  # stale link only
                dst.symlink_to(src)
            linked[name] = str(dst.resolve())
    return linked


def unit3(v: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, 1e-12)


def vertex_normals(pos: np.ndarray, faces: np.ndarray) -> np.ndarray:
    v0, v1, v2 = pos[faces[:, 0]], pos[faces[:, 1]], pos[faces[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    vn = np.zeros_like(pos)
    np.add.at(vn, faces[:, 0], fn)
    np.add.at(vn, faces[:, 1], fn)
    np.add.at(vn, faces[:, 2], fn)
    return unit3(vn)


def smooth_field_1ring(field: np.ndarray, faces: np.ndarray, iters: int = 3) -> np.ndarray:
    m = field.astype(np.float32).copy()
    n = m.shape[0]
    ea = np.concatenate([faces[:, 0], faces[:, 1], faces[:, 2], faces[:, 1], faces[:, 2], faces[:, 0]])
    eb = np.concatenate([faces[:, 1], faces[:, 2], faces[:, 0], faces[:, 0], faces[:, 1], faces[:, 2]])
    deg = np.maximum(np.bincount(ea, minlength=n).astype(np.float32), 1.0)
    for _ in range(iters):
        if m.ndim == 1:
            acc = np.zeros(n, dtype=np.float32)
            np.add.at(acc, ea, m[eb])
            m = 0.45 * m + 0.55 * (acc / deg)
        else:
            acc = np.zeros_like(m, dtype=np.float32)
            np.add.at(acc, ea, m[eb])
            m = 0.45 * m + 0.55 * (acc / deg[:, None])
    return m


def compute_true_thickness_mm(
    pos_cm: np.ndarray,
    nrm: np.ndarray,
    groups: dict[str, np.ndarray],
    faces: np.ndarray,
) -> np.ndarray:
    """Estimate local tissue thickness in mm via opposing-surface inward ray-cone search."""
    pos_mm = pos_cm * 10.0
    skin_idx = np.flatnonzero(groups["skin_exterior"])
    pts = pos_mm[skin_idx]
    ns = nrm[skin_idx]
    tree = cKDTree(pts)

    thick = np.full(len(pos_cm), 18.0, dtype=np.float32)
    probe_dists = [2.5, 6.0, 12.0, 22.0]
    best = np.full(len(skin_idx), 42.0, dtype=np.float32)
    for d0 in probe_dists:
        q = pts - ns * d0
        _, nbrs = tree.query(q, k=16)
        cand_p = pts[nbrs]
        cand_n = ns[nbrs]
        vec = cand_p - pts[:, None, :]
        dist = np.linalg.norm(vec, axis=-1)
        proj = -np.sum(vec * ns[:, None, :], axis=-1)
        cos_cone = proj / np.maximum(dist, 1e-4)
        ndot = np.sum(cand_n * ns[:, None, :], axis=-1)
        valid = (dist > 1.2) & (proj > 1.0) & (cos_cone > 0.76) & (ndot < -0.22)
        d_masked = np.where(valid, dist, 999.0)
        best = np.minimum(best, d_masked.min(axis=1))

    thick[skin_idx] = np.clip(best, 1.8, 45.0)
    ears = groups["ears"].astype(np.float32)
    nose = groups["nose_region"].astype(np.float32)
    eyelids = groups["eye_sockets"].astype(np.float32)
    infra = (groups["left_infraorbital_region"] | groups["right_infraorbital_region"]).astype(np.float32)
    lips = (groups["upper_lip"] | groups["lower_lip"]).astype(np.float32)

    y_cm, x_cm = pos_cm[:, 1], pos_cm[:, 0]
    nasal_wings = nose * np.exp(-(((y_cm - 26.2) / 1.1) ** 2)) * np.clip((np.abs(x_cm) - 0.6) / 1.1, 0.0, 1.0)
    ear_rim = ears * np.clip((np.abs(x_cm) - 6.8) / 2.0, 0.0, 1.0)
    thick = np.minimum(thick, np.where(ear_rim > 0.25, 2.8 + 4.0 * (1.0 - ear_rim), 45.0))
    thick = np.minimum(thick, np.where(nasal_wings > 0.25, 3.6 + 5.0 * (1.0 - nasal_wings), 45.0))
    thick = np.minimum(thick, np.where(eyelids > 0.5, 2.6, 45.0))
    thick = np.minimum(thick, np.where(infra > 0.5, 4.2, 45.0))
    thick = np.minimum(thick, np.where(lips > 0.5, 6.2, 45.0))
    thick = smooth_field_1ring(thick, faces, iters=3)
    return np.clip(thick, 1.8, 45.0).astype(np.float32)


def compute_cavity_ao(pos_cm: np.ndarray, nrm: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Multi-ring mean-curvature cavity occlusion (0 = deep crevice, 1 = open convex)."""
    n = len(pos_cm)
    ea = np.concatenate([faces[:, 0], faces[:, 1], faces[:, 2], faces[:, 1], faces[:, 2], faces[:, 0]])
    eb = np.concatenate([faces[:, 1], faces[:, 2], faces[:, 0], faces[:, 0], faces[:, 1], faces[:, 2]])
    deg = np.maximum(np.bincount(ea, minlength=n).astype(np.float32), 1.0)
    p = pos_cm.copy()
    cav = np.zeros(n, dtype=np.float32)
    for w, it in [(0.55, 2), (0.45, 6)]:
        q = p.copy()
        for _ in range(it):
            acc = np.zeros_like(q)
            np.add.at(acc, ea, q[eb])
            q = acc / deg[:, None]
        conc = np.sum((q - p) * nrm, axis=-1)
        cav += w * np.clip(conc * 3.8, 0.0, 1.0)
    return np.clip(1.0 - cav, 0.15, 1.0).astype(np.float32)


def compute_langer_3d(
    pos_cm: np.ndarray,
    nrm: np.ndarray,
    groups: dict[str, np.ndarray],
    faces: np.ndarray,
) -> np.ndarray:
    """Anatomical 3D Langer skin tension field (unit tangent per vertex)."""
    n = len(pos_cm)
    L = np.tile(np.array([1.0, 0.0, 0.0], dtype=np.float32), (n, 1))

    le_c = pos_cm[groups["left_eye"]].mean(axis=0)
    re_c = pos_cm[groups["right_eye"]].mean(axis=0)
    mouth_c = pos_cm[groups["upper_lip"] | groups["lower_lip"]].mean(axis=0)

    for eye_c, reg in [
        (le_c, groups["left_orbital_region"] | groups["left_infraorbital_region"]),
        (re_c, groups["right_orbital_region"] | groups["right_infraorbital_region"]),
    ]:
        w = smooth_field_1ring(reg.astype(np.float32), faces, iters=3)
        rel = pos_cm - eye_c
        tang = unit3(np.stack([-rel[:, 1], rel[:, 0], np.zeros(n)], axis=-1))
        L = (1.0 - w[:, None]) * L + w[:, None] * tang

    lips = smooth_field_1ring((groups["upper_lip"] | groups["lower_lip"]).astype(np.float32), faces, iters=2)
    rel_m = pos_cm - mouth_c
    radial_m = unit3(np.stack([rel_m[:, 0] * 0.45, rel_m[:, 1], np.zeros(n)], axis=-1))
    L = (1.0 - lips[:, None]) * L + lips[:, None] * radial_m

    for side, reg in [
        (1.0, groups["left_cheek_region"] | groups["left_zygomatic_region"]),
        (-1.0, groups["right_cheek_region"] | groups["right_zygomatic_region"]),
    ]:
        w = smooth_field_1ring(reg.astype(np.float32), faces, iters=3)
        diag = unit3(np.array([side * 0.55, -0.82, 0.12], dtype=np.float32))
        L = (1.0 - w[:, None]) * L + w[:, None] * diag[None, :]

    nose_w = smooth_field_1ring(groups["nose_region"].astype(np.float32), faces, iters=2)
    nose_dir = np.array([0.0, 0.96, 0.28], dtype=np.float32)
    L = (1.0 - nose_w[:, None]) * L + nose_w[:, None] * nose_dir[None, :]

    L = L - nrm * np.sum(L * nrm, axis=-1, keepdims=True)
    return unit3(L).astype(np.float32)


def hash2d_u32(ix: np.ndarray, iy: np.ndarray, seed: int) -> np.ndarray:
    """Fast deterministic integer hash mapped to [0, 1) float32."""
    with np.errstate(over="ignore"):
        h = (ix.astype(np.uint32) * np.uint32(374761393)) ^ (iy.astype(np.uint32) * np.uint32(668265263))
        h = h ^ np.uint32((seed * 1442695041) & 0xFFFFFFFF)
        h = (h ^ (h >> np.uint32(13))) * np.uint32(1274126177)
        h = h ^ (h >> np.uint32(16))
    return (h & np.uint32(0x00FFFFFF)).astype(np.float32) / np.float32(0x01000000)


def value_noise_2d(u: np.ndarray, v: np.ndarray, freq: float, seed: int) -> np.ndarray:
    x = u * np.float32(freq)
    y = v * np.float32(freq)
    ix = np.floor(x).astype(np.int32)
    iy = np.floor(y).astype(np.int32)
    fx = (x - ix).astype(np.float32)
    fy = (y - iy).astype(np.float32)
    sx = fx * fx * (np.float32(3.0) - np.float32(2.0) * fx)
    sy = fy * fy * (np.float32(3.0) - np.float32(2.0) * fy)
    n00 = hash2d_u32(ix, iy, seed)
    n10 = hash2d_u32(ix + 1, iy, seed)
    n01 = hash2d_u32(ix, iy + 1, seed)
    n11 = hash2d_u32(ix + 1, iy + 1, seed)
    nx0 = n00 + (n10 - n00) * sx
    nx1 = n01 + (n11 - n01) * sx
    return nx0 + (nx1 - nx0) * sy


def compute_micro_roughness_var(res: int) -> np.ndarray:
    """High-frequency non-repeating multi-scale rotated fBM skin roughness variation at 1024x1024."""
    coords = (np.arange(res, dtype=np.float32) + 0.5) / np.float32(res)
    uu, vv = np.meshgrid(coords, coords)
    # 5 rotated non-harmonic octaves so zero axis-aligned lattice or repetition ever shows
    octaves = [
        (29.0, 0.34, 0.27, 11),
        (67.0, 0.26, 0.91, 29),
        (139.0, 0.19, 1.54, 47),
        (263.0, 0.13, 2.21, 73),
        (461.0, 0.08, 0.63, 101),
    ]
    acc = np.zeros((res, res), dtype=np.float32)
    wsum = 0.0
    for freq, amp, angle, seed in octaves:
        ca, sa = np.float32(np.cos(angle)), np.float32(np.sin(angle))
        ru = ca * uu - sa * vv + np.float32(1.7 * seed * 0.01)
        rv = sa * uu + ca * vv + np.float32(2.3 * seed * 0.01)
        acc += np.float32(amp) * value_noise_2d(ru, rv, freq, seed)
        wsum += amp
    acc /= np.float32(wsum)
    # Stretch gently around 0.5 while staying safely inside [0.06, 0.94]
    acc = 0.5 + (acc - 0.5) * 1.95
    # Add subtle crisp pixel-scale dermal grain
    iy, ix = np.indices((res, res), dtype=np.int32)
    grain = (hash2d_u32(ix, iy, 193) - 0.5) * 0.10
    return np.clip(acc + grain, 0.05, 0.95).astype(np.float32)


def dist_polyline_2d(px: np.ndarray, py: np.ndarray, pts: list[tuple[float, float]]) -> tuple[np.ndarray, np.ndarray]:
    """Minimum distance and normalized arc parameter [0..1] to a 2D polyline (vectorized)."""
    n_seg = len(pts) - 1
    seg_lens = [float(np.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1])) for i in range(n_seg)]
    total_len = sum(seg_lens)
    best_d2 = np.full(px.shape, np.float32(1e12), dtype=np.float32)
    best_u = np.zeros(px.shape, dtype=np.float32)
    s_acc = 0.0
    for i in range(n_seg):
        ax, ay = np.float32(pts[i][0]), np.float32(pts[i][1])
        bx, by = np.float32(pts[i + 1][0]), np.float32(pts[i + 1][1])
        dx, dy = bx - ax, by - ay
        l2 = float(dx * dx + dy * dy) + 1e-12
        t = np.clip(((px - ax) * dx + (py - ay) * dy) / np.float32(l2), 0.0, 1.0)
        qx = ax + t * dx
        qy = ay + t * dy
        d2 = (px - qx) ** 2 + (py - qy) ** 2
        u = (np.float32(s_acc) + t * np.float32(seg_lens[i])) / np.float32(total_len)
        better = d2 < best_d2
        best_d2 = np.where(better, d2, best_d2)
        best_u = np.where(better, u, best_u)
        s_acc += seg_lens[i]
    return np.sqrt(best_d2), best_u


def compute_pixel_meso_and_tissue_upgrades(
    pos_map: np.ndarray,
    covered: np.ndarray,
    mask_map: np.ndarray,
    groups: dict[str, np.ndarray],
    pos_cm: np.ndarray,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Compute crisp pixel-resolution upgrades on covered texels:
      - blood_boost (Slice 2.x addition)
      - oxy_delta   (Slice 2.z delta: cool tear trough + male jaw tone)
      - mel_boost   (Slice 2.y slight infraorbital warmth)
      - scalp_mask  (Slice 3.x)
      - beard_mask  (Slice 3.y)
      - crease_map  (Slice 3.z)
    mask_map channels: [ear, lip, ulip_r, llip_r, chin, cheek, parotid, nose, eye_sock]
    """
    yy, xx = np.where(covered)
    p = pos_map[yy, xx]
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ax = np.abs(x)

    v_ear = mask_map[yy, xx, 0]
    v_lip = mask_map[yy, xx, 1]
    v_ulip_r = mask_map[yy, xx, 2]
    v_llip_r = mask_map[yy, xx, 3]
    v_chin = mask_map[yy, xx, 4]
    v_cheek = mask_map[yy, xx, 5]
    v_parotid = mask_map[yy, xx, 6]
    v_nose = mask_map[yy, xx, 7]
    v_eye = mask_map[yy, xx, 8]

    # Exact template landmark anchors
    skin = groups["skin_exterior"]
    le_c = pos_cm[groups["left_eye"] & groups["eye_exteriors"]].mean(axis=0)
    re_c = pos_cm[groups["right_eye"] & groups["eye_exteriors"]].mean(axis=0)
    # Symmetric average eye / canthus landmarks in (+X) half-space
    l_sock = pos_cm[skin & groups["eye_sockets"] & (pos_cm[:, 0] > 0)]
    lat_c = l_sock[np.argmax(l_sock[:, 0])]
    med_c = l_sock[np.argmin(l_sock[:, 0])]
    eye_cx = 0.5 * (abs(float(le_c[0])) + abs(float(re_c[0])))
    nose_p = pos_cm[skin & groups["nose_region"]]
    nose_tip = nose_p[np.argmax(nose_p[:, 2])]
    l_ala = nose_p[np.argmax(nose_p[:, 0] * (nose_p[:, 1] < 27.5))]
    lips_p = pos_cm[skin & (groups["upper_lip"] | groups["lower_lip"])]
    l_mc = lips_p[np.argmax(lips_p[:, 0])]

    front_mask = smooth(6.5, 9.2, z)

    # ---- Slice 2 Warm/Cool Tissue Upgrades ----
    # Stronger subtle warm vascular blush on nose tip, nasal bridge, cheekbones, ears, chin
    nose_tip_g = np.exp(-(((ax / 1.15) ** 2) + ((y - float(nose_tip[1])) / 1.05) ** 2 + ((z - float(nose_tip[2])) / 1.45) ** 2))
    nose_bridge_g = np.exp(-(((ax / 0.72) ** 2) + ((y - (float(nose_tip[1]) + 1.9)) / 1.65) ** 2)) * smooth(11.8, 13.4, z)
    cheekbone_g = np.exp(-((((ax - 4.75) / 1.85) ** 2) + ((y - 27.95) / 1.35) ** 2 + ((z - 10.65) / 2.2) ** 2))
    chin_blush_g = np.exp(-(((ax / 1.85) ** 2) + ((y - 19.85) / 1.25) ** 2)) * front_mask
    ear_blush_g = np.clip(v_ear, 0.0, 1.0) * smooth(5.8, 7.6, ax)
    blood_boost = (
        0.16 * nose_tip_g
        + 0.08 * nose_bridge_g
        + 0.13 * cheekbone_g
        + 0.09 * chin_blush_g
        + 0.12 * ear_blush_g
    ) * (1.0 - 0.85 * v_lip)

    # Realistic subtle cool infraorbital tear-trough / under-eye shadow (lower under lower lid!)
    # Sweeps from inner medial canthus down-outward beneath lower eyelid margin
    tt_pts = [
        (float(med_c[0]) - 0.15, float(med_c[1]) - 0.55),
        (float(med_c[0]) + 0.55, float(med_c[1]) - 1.18),
        (eye_cx + 0.20, float(med_c[1]) - 1.45),
        (float(lat_c[0]) + 0.05, float(lat_c[1]) - 1.10),
    ]
    d_tt, u_tt = dist_polyline_2d(ax, y, tt_pts)
    tt_env = smooth(0.0, 0.22, u_tt) * (1.0 - smooth(0.72, 1.0, u_tt))
    tear_trough = np.exp(-((d_tt / 0.58) ** 2)) * tt_env * front_mask * (1.0 - v_eye * 0.5)
    # Subtle cooler male jaw tone along lower cheeks / chin / jaw (outside lips)
    jaw_cool = (
        smooth(0.15, 0.65, np.maximum.reduce([v_chin, v_parotid, v_cheek * (1.0 - smooth(24.0, 26.2, y))]))
        * (1.0 - v_lip)
        * smooth(17.8, 19.6, y)
    )
    oxy_delta = -(0.16 * tear_trough + 0.075 * jaw_cool)
    mel_boost = 0.055 * tear_trough + 0.03 * nose_bridge_g

    # ---- Slice 3.x: Scalp Follicle Under-Coat Mask ----
    # Exact match to lane03_gnm_groom/build_grooms.py hairline + organic micro-feather!
    no_ear = 1.0 - smooth(0.15, 0.55, v_ear)
    no_lip = 1.0 - smooth(0.08, 0.35, v_lip)
    no_lip_hard = np.where(v_lip > 0.22, 0.0, 1.0).astype(np.float32)
    no_nose = 1.0 - smooth(0.20, 0.65, v_nose)
    no_eye = 1.0 - smooth(0.12, 0.45, v_eye)

    hairline_jit = 0.22 * np.sin(ax * 2.1 + 0.4) + 0.11 * np.sin(z * 1.9 - ax * 3.4)
    # Mirror Fix Agent 1 behind-ear hairline fix (Review Item #16): start transition at z = -1.0..2.5
    hairline_y = (
        25.6
        + 9.5 * smooth(-1.0, 2.5, z)
        - 4.4 * smooth(2.6, 5.2, z)
        + 4.2 * smooth(6.2, 10.6, z)
        + 0.7 * smooth(1.5, 4.5, ax) * smooth(6.0, 9.8, z)
        + hairline_jit
    )
    scalp_mask = smooth(hairline_y - 1.05, hairline_y + 0.55, y) * no_ear * no_eye
    # Seamless sideburn bridge connecting temples down to jaw/parotid
    sideburn_bridge = (
        smooth(2.0, 3.6, z)
        * (1.0 - smooth(6.8, 8.2, z))
        * smooth(23.5, 25.0, y)
        * (1.0 - smooth(32.0, 34.5, y))
        * smooth(5.2, 6.2, ax)
        * no_ear
    )
    scalp_mask = np.clip(np.maximum(scalp_mask, sideburn_bridge * 0.92), 0.0, 1.0)

    # ---- Slice 3.y: Beard Follicle Under-Coat Mask (strictly zero inside lip vermilion!) ----
    jaw_jit = 0.16 * np.sin(z * 2.5 + x) + 0.08 * np.cos(ax * 4.3 + z * 1.8)
    jaw_line_y = 22.8 + 0.42 * ax + jaw_jit
    beard_region = np.maximum.reduce([
        v_chin,
        v_llip_r * (1.0 - smooth(23.0, 23.6, y)),
        v_parotid,
        v_cheek * (1.0 - smooth(24.0, 26.5, y)),
    ])
    neck_trim = smooth(17.5, 19.0, y + 0.18 * (10.5 - z))
    beard_main = (
        smooth(0.16, 0.62, beard_region)
        * (1.0 - smooth(jaw_line_y + 0.4, jaw_line_y + 2.1, y))
        * neck_trim
        * no_lip
        * no_ear
        * no_nose
    )
    soul_patch = (
        smooth(0.0, 0.55, 1.0 - ax / 0.95)
        * smooth(21.1, 21.95, y)
        * (1.0 - smooth(22.25, 22.65, y))
        * smooth(11.6, 12.6, z)
    )
    under_lip_dip = (
        (1.0 - smooth(0.85, 1.65, ax))
        * smooth(21.4, 22.1, y)
        * (1.0 - smooth(22.5, 23.05, y))
        * smooth(11.6, 12.6, z)
    )
    beard_main = np.clip(beard_main * (1.0 - 0.62 * under_lip_dip) + 0.55 * soul_patch * no_lip, 0.0, 1.0)
    # Upper sideburn bridge into scalp
    sb_jaw = smooth(0.18, 0.55, v_parotid) * smooth(23.0, 24.5, y) * (1.0 - smooth(27.8, 29.0, y)) * no_ear
    # Upper lip mustache zone
    mustache = (
        smooth(0.22, 0.65, v_ulip_r)
        * smooth(23.45, 23.85, y + 0.14 * ax)
        * (1.0 - smooth(24.75, 25.18, y + 0.12 * ax))
        * (1.0 - smooth(2.55, 3.30, ax))
        * smooth(11.6, 12.5, z)
        * no_lip
        * no_nose
    )
    beard_mask = np.clip(np.maximum.reduce([beard_main, sb_jaw * 0.85, mustache]), 0.0, 1.0) * no_lip_hard

    # ---- Slice 3.z: Sculpted Anatomical Meso-Crease Map (0..1) ----
    # 1. Pretarsal lower-eyelid crease (just beneath lower lash line!)
    pt_pts = [
        (float(med_c[0]) + 0.10, float(med_c[1]) - 0.34),
        (eye_cx - 0.15, float(med_c[1]) - 0.66),
        (eye_cx + 0.48, float(med_c[1]) - 0.68),
        (float(lat_c[0]) - 0.02, float(lat_c[1]) - 0.38),
    ]
    d_pt, u_pt = dist_polyline_2d(ax, y, pt_pts)
    pt_env = smooth(0.0, 0.18, u_pt) * (1.0 - smooth(0.80, 1.0, u_pt))
    pretarsal = np.exp(-((d_pt / 0.115) ** 2)) * pt_env * 0.72 * front_mask

    # 2. Radiating crow's feet (3 delicate fine fan creases radiating outward from left & right lateral canthi!)
    cf = np.zeros_like(x)
    lcx, lcy = float(lat_c[0]), float(lat_c[1])
    for ang_deg, length_cm, width_cm, weight in [
        (24.0, 1.65, 0.085, 0.54),   # upper fan line
        (0.0, 1.95, 0.092, 0.66),    # center fan line
        (-25.0, 1.55, 0.085, 0.52),  # lower fan line
    ]:
        ang = np.deg2rad(ang_deg)
        ca, sa = float(np.cos(ang)), float(np.sin(ang))
        # Subtle organic arc curvature upward for upper, downward for lower
        p0 = (lcx + 0.14, lcy + 0.04 * np.sign(ang_deg))
        p1 = (lcx + 0.14 + 0.52 * length_cm * ca, lcy + 0.52 * length_cm * sa + 0.06 * np.sin(ang))
        p2 = (lcx + 0.14 + length_cm * ca, lcy + length_cm * sa + 0.14 * np.sin(ang))
        d_cf, u_cf = dist_polyline_2d(ax, y, [p0, p1, p2])
        env_cf = smooth(0.0, 0.16, u_cf) * (1.0 - smooth(0.45, 1.0, u_cf))
        cf = np.maximum(cf, np.exp(-((d_cf / width_cm) ** 2)) * env_cf * weight)
    crows_feet = cf * smooth(8.6, 10.3, z)

    # 3. Subtle nasolabial smile fold (nostril wing down-outward past mouth corner!)
    nl_pts = [
        (float(l_ala[0]) - 0.12, float(l_ala[1]) + 0.10),
        (float(l_ala[0]) + 0.68, float(l_ala[1]) - 1.12),
        (float(l_mc[0]) + 0.88, float(l_mc[1]) + 0.08),
        (float(l_mc[0]) + 1.05, float(l_mc[1]) - 1.18),
    ]
    d_nl, u_nl = dist_polyline_2d(ax, y, nl_pts)
    nl_env = smooth(0.0, 0.14, u_nl) * (1.0 - smooth(0.68, 1.0, u_nl))
    nasolabial = np.exp(-((d_nl / 0.22) ** 2)) * nl_env * 0.68 * smooth(10.0, 11.4, z) * (1.0 - v_lip)

    # 4. Subtle horizontal forehead expression lines (3 gently arched fine lines)
    fh = np.zeros_like(x)
    fh_env_x = 1.0 - smooth(2.6, 4.9, ax)
    for y0, arch, width_cm, weight in [
        (33.15, 0.20, 0.12, 0.34),
        (34.05, 0.26, 0.12, 0.42),
        (34.95, 0.22, 0.11, 0.32),
    ]:
        # Gentle subtle bow across forehead center + organic wave break
        y_line = y0 - arch * ((ax / 4.2) ** 2) + 0.08 * np.sin(x * 1.15)
        fade = np.clip(0.75 + 0.25 * np.cos(x * 0.85 + y0), 0.35, 1.0)
        fh = np.maximum(fh, np.exp(-(((y - y_line) / width_cm) ** 2)) * fh_env_x * fade * weight)
    forehead_lines = fh * smooth(9.2, 11.0, z) * (1.0 - scalp_mask)

    # 5. Vertical philtrum dimple (concave trough between nasal base and Cupid's bow!)
    phil_y_env = smooth(23.72, 24.10, y) * (1.0 - smooth(25.18, 25.68, y))
    philtrum = np.exp(-((ax / 0.30) ** 2)) * phil_y_env * 0.56 * smooth(11.6, 12.6, z) * (1.0 - v_lip)

    # Combine smoothly without clipping
    crease_raw = 1.0 - (
        (1.0 - pretarsal)
        * (1.0 - crows_feet)
        * (1.0 - nasolabial)
        * (1.0 - forehead_lines)
        * (1.0 - philtrum)
    )
    crease_map = np.clip(crease_raw, 0.0, 1.0).astype(np.float32)

    return (
        blood_boost.astype(np.float32),
        oxy_delta.astype(np.float32),
        mel_boost.astype(np.float32),
        scalp_mask.astype(np.float32),
        beard_mask.astype(np.float32),
        crease_map,
    )


def bake_unified_gnm_atlas(
    pos_cm: np.ndarray,
    faces: np.ndarray,
    tri_uvs: np.ndarray,
    groups: dict[str, np.ndarray],
    res: int = ATLAS_RES,
) -> tuple[np.ndarray, dict]:
    """Rasterize 4 canonical 1024x1024 RGBA slices with Voronoi gutter dilation."""
    nrm = vertex_normals(pos_cm, faces)
    thick_mm = compute_true_thickness_mm(pos_cm, nrm, groups, faces)
    cavity_ao = compute_cavity_ao(pos_cm, nrm, faces)
    sun_exp = np.clip(np.maximum(nrm[:, 1], 0.0) * 0.72 + np.maximum(nrm[:, 2], 0.0) * 0.45, 0.0, 1.0)
    sun_exp = smooth_field_1ring(sun_exp * cavity_ao, faces, iters=2)
    langer_3d = compute_langer_3d(pos_cm, nrm, groups, faces)

    def sm(mask_bool: np.ndarray, it: int = 4) -> np.ndarray:
        return smooth_field_1ring(mask_bool.astype(np.float32), faces, iters=it)

    nose = sm(groups["nose_region"], 3)
    cheeks = sm(groups["left_cheek_region"] | groups["right_cheek_region"], 5)
    zygo = sm(groups["left_zygomatic_region"] | groups["right_zygomatic_region"], 4)
    forehead = sm(groups["forehead_region"], 4)
    brows = sm(groups["left_brow_region"] | groups["right_brow_region"] | groups["middle_brow_region"], 3)
    infra = sm(groups["left_infraorbital_region"] | groups["right_infraorbital_region"], 3)
    orbital = sm(groups["left_orbital_region"] | groups["right_orbital_region"], 3)
    eyelids = sm(groups["eye_sockets"], 2)
    lips = sm(groups["upper_lip"] | groups["lower_lip"], 2)
    chin = sm(groups["chin_region"], 4)
    ears = sm(groups["ears"], 3)
    temples = sm(groups["left_temple_region"] | groups["right_temple_region"], 4)
    parotid = sm(groups["left_parotid_region"] | groups["right_parotid_region"], 4)
    ulip_r = sm(groups["upper_lip_region"], 2)
    llip_r = sm(groups["lower_lip_region"], 2)
    eye_sock_full = sm(groups["eye_sockets"] | groups["left_orbital_region"] | groups["right_orbital_region"], 1)

    # Vertex biological tissue baselines (enhanced warm vascular blush & cool tear-trough / jaw)
    blood_zone = np.clip(
        0.24 + 0.56 * nose + 0.40 * cheeks + 0.24 * zygo + 0.48 * ears + 0.62 * lips
        + 0.16 * chin + 0.12 * orbital - 0.06 * forehead,
        0.10, 1.0,
    )
    melanin_zone = np.clip(
        0.46 + 0.16 * forehead + 0.20 * brows + 0.14 * nose + 0.19 * infra
        + 0.10 * zygo + 0.08 * orbital - 0.10 * parotid,
        0.15, 0.95,
    )
    oxygen_zone = np.clip(
        0.74 - 0.36 * infra - 0.14 * orbital - 0.07 * chin + 0.12 * lips + 0.08 * cheeks,
        0.26, 0.96,
    )
    pore_scale = np.clip(
        0.18 + 0.78 * nose + 0.48 * cheeks + 0.36 * chin + 0.18 * zygo
        + 0.08 * forehead - 0.12 * temples - 0.18 * eyelids,
        0.08, 1.0,
    )
    pore_scale *= (1.0 - 0.80 * lips) * (1.0 - 0.70 * eyelids)
    oil_baseline = np.clip(
        0.22 + 0.68 * nose + 0.52 * forehead + 0.40 * chin + 0.18 * brows
        + 0.24 * lips - 0.14 * infra - 0.08 * temples,
        0.08, 1.0,
    )
    lip_mask = np.clip(lips, 0.0, 1.0)

    skin_v = groups["skin"]
    skin_tris = np.flatnonzero(skin_v[faces].all(axis=1))

    atlas = np.zeros((4, res, res, 4), dtype=np.float32)
    pos_map = np.zeros((res, res, 3), dtype=np.float32)
    mask_map = np.zeros((res, res, 9), dtype=np.float32)
    covered = np.zeros((res, res), dtype=bool)

    t_faces = faces[skin_tris]
    t_uvs = tri_uvs[skin_tris]
    p0 = pos_cm[t_faces[:, 0]] * 10.0  # mm
    p1 = pos_cm[t_faces[:, 1]] * 10.0
    p2 = pos_cm[t_faces[:, 2]] * 10.0
    dp1 = p1 - p0
    dp2 = p2 - p0
    area_3d = 0.5 * np.linalg.norm(np.cross(dp1, dp2), axis=-1)

    duv1 = t_uvs[:, 1] - t_uvs[:, 0]
    duv2 = t_uvs[:, 2] - t_uvs[:, 0]
    det_uv = duv1[:, 0] * duv2[:, 1] - duv1[:, 1] * duv2[:, 0]
    area_uv = 0.5 * np.abs(det_uv)
    tri_px_per_mm = np.sqrt(np.maximum(area_uv, 1e-12) / np.maximum(area_3d, 1e-8)) * res
    med_px_mm = float(np.median(tri_px_per_mm[area_3d > 0.05]))
    tri_scale_norm = np.clip(tri_px_per_mm / max(med_px_mm, 1e-4), 0.35, 3.0).astype(np.float32)

    inv_det = 1.0 / np.where(np.abs(det_uv) > 1e-12, det_uv, 1e-12)
    t_3d_u = unit3((dp1 * duv2[:, 1:2] - dp2 * duv1[:, 1:2]) * inv_det[:, None])
    t_3d_v = unit3((-dp1 * duv2[:, 0:1] + dp2 * duv1[:, 0:1]) * inv_det[:, None])

    s0_v = np.stack([thick_mm, np.ones(NUM_VERTS, dtype=np.float32), sun_exp, cavity_ao], axis=-1)
    s2_v = np.stack([blood_zone, melanin_zone, oxygen_zone, lip_mask], axis=-1)
    m_v = np.stack([ears, lips, ulip_r, llip_r, chin, cheeks, parotid, nose, eye_sock_full], axis=-1)

    for idx_t in range(len(skin_tris)):
        uv0, uv1, uv2 = t_uvs[idx_t, 0], t_uvs[idx_t, 1], t_uvs[idx_t, 2]
        px0 = uv0 * res - 0.5
        px1 = uv1 * res - 0.5
        px2 = uv2 * res - 0.5

        x0 = max(0, int(np.floor(min(px0[0], px1[0], px2[0]))))
        x1 = min(res - 1, int(np.ceil(max(px0[0], px1[0], px2[0]))))
        y0 = max(0, int(np.floor(min(px0[1], px1[1], px2[1]))))
        y1 = min(res - 1, int(np.ceil(max(px0[1], px1[1], px2[1]))))
        if x1 < x0 or y1 < y0:
            continue

        e1 = px1 - px0
        e2 = px2 - px0
        denom = e1[0] * e2[1] - e1[1] * e2[0]
        if abs(denom) < 1e-8:
            continue
        inv_d = 1.0 / denom

        xs = np.arange(x0, x1 + 1, dtype=np.float32)[None, :] - px0[0]
        ys = np.arange(y0, y1 + 1, dtype=np.float32)[:, None] - px0[1]
        w1 = (xs * e2[1] - ys * e2[0]) * inv_d
        w2 = (e1[0] * ys - e1[1] * xs) * inv_d
        w0 = 1.0 - w1 - w2
        inside = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
        if not np.any(inside):
            continue

        i0, i1, i2 = t_faces[idx_t]
        # The coverage tolerance admits slightly negative edge weights. Project
        # them onto the triangle before interpolation so unit AO stays in range.
        bary = np.stack([w0[inside], w1[inside], w2[inside]], axis=1)
        outside = np.any(bary < 0.0, axis=1)
        if outside.any():
            edge = np.maximum(bary[outside], 0.0)
            bary[outside] = edge / edge.sum(axis=1, keepdims=True)
        b0, b1, b2 = np.split(bary, 3, axis=1)

        val0 = b0 * s0_v[i0] + b1 * s0_v[i1] + b2 * s0_v[i2]
        val0[:, 1] = tri_scale_norm[idx_t]

        l3 = b0 * langer_3d[i0] + b1 * langer_3d[i1] + b2 * langer_3d[i2]
        lu = l3 @ t_3d_u[idx_t]
        lv = l3 @ t_3d_v[idx_t]
        ang = np.arctan2(lv, lu)
        val1 = np.stack([
            np.cos(2.0 * ang),
            np.sin(2.0 * ang),
            b0[:, 0] * pore_scale[i0] + b1[:, 0] * pore_scale[i1] + b2[:, 0] * pore_scale[i2],
            b0[:, 0] * oil_baseline[i0] + b1[:, 0] * oil_baseline[i1] + b2[:, 0] * oil_baseline[i2],
        ], axis=-1)

        val2 = b0 * s2_v[i0] + b1 * s2_v[i1] + b2 * s2_v[i2]
        p_pix = b0 * pos_cm[i0] + b1 * pos_cm[i1] + b2 * pos_cm[i2]
        m_pix = b0 * m_v[i0] + b1 * m_v[i1] + b2 * m_v[i2]

        iy, ix = np.where(inside)
        yy = y0 + iy
        xx = x0 + ix
        atlas[0, yy, xx] = val0
        atlas[1, yy, xx] = val1
        atlas[2, yy, xx] = val2
        pos_map[yy, xx] = p_pix
        mask_map[yy, xx] = m_pix
        covered[yy, xx] = True

    # Pixel-resolution biological accents & Slice 3 MesoAnatomyAtlas!
    blood_boost, oxy_delta, mel_boost, scalp_mask, beard_mask, crease_map = (
        compute_pixel_meso_and_tissue_upgrades(pos_map, covered, mask_map, groups, pos_cm)
    )
    cy, cx = np.where(covered)
    atlas[2, cy, cx, 0] = np.clip(atlas[2, cy, cx, 0] + blood_boost, 0.10, 1.0)
    atlas[2, cy, cx, 1] = np.clip(atlas[2, cy, cx, 1] + mel_boost, 0.15, 0.96)
    atlas[2, cy, cx, 2] = np.clip(atlas[2, cy, cx, 2] + oxy_delta, 0.22, 0.96)

    atlas[3, cy, cx, 0] = scalp_mask
    atlas[3, cy, cx, 1] = beard_mask
    atlas[3, cy, cx, 2] = crease_map
    # Micro roughness variation computed cleanly across full 1024x1024 UV space
    atlas[3, :, :, 3] = compute_micro_roughness_var(res)

    # Exact Voronoi gutter dilation for ALL 4 slices (preserve crisp continuous micro_roughness_var)
    micro_r_full = atlas[3, :, :, 3].copy()
    _, (ny, nx) = distance_transform_edt(~covered, return_indices=True)
    for s in range(4):
        atlas[s] = atlas[s, ny, nx]
    # Keep seamless UV-continuous high-freq fBM inside dilated gutters too
    atlas[3, :, :, 3] = micro_r_full

    # Quantitative sanity checks on Slice 3
    lip_cov = mask_map[cy, cx, 1] > 0.35
    beard_on_lips_max = float(beard_mask[lip_cov].max()) if np.any(lip_cov) else 0.0

    stats = {
        "resolution": res,
        "slices": 4,
        "byte_size": int(atlas.nbytes),
        "covered_pct": round(float(covered.mean() * 100.0), 2),
        "median_px_per_mm": round(med_px_mm, 3),
        "thickness_mm_min_med_max": [
            round(float(thick_mm[groups["skin_exterior"]].min()), 2),
            round(float(np.median(thick_mm[groups["skin_exterior"]])), 2),
            round(float(thick_mm[groups["skin_exterior"]].max()), 2),
        ],
        "slice3_scalp_pct_covered": round(float((scalp_mask > 0.5).mean() * 100.0), 2),
        "slice3_beard_pct_covered": round(float((beard_mask > 0.5).mean() * 100.0), 2),
        "slice3_beard_on_lips_max": round(beard_on_lips_max, 5),
        "slice3_crease_mean_max": [round(float(crease_map.mean()), 4), round(float(crease_map.max()), 4)],
        "slice3_micro_rough_min_mean_max": [
            round(float(atlas[3, :, :, 3].min()), 3),
            round(float(atlas[3, :, :, 3].mean()), 3),
            round(float(atlas[3, :, :, 3].max()), 3),
        ],
    }
    return atlas, stats


def raster(P, F, UV, T, u0, side, attr, res):
    """Rasterize millimetre positions, attributes and UV derivatives with nearest gutters."""
    at = np.zeros((res, res, attr.shape[1]), np.float32)
    pu = np.zeros((res, res, 3), np.float32)
    pv = pu.copy()
    hit = np.zeros((res, res), bool)
    for t in T:
        q = (UV[t] - u0) / side * res - 0.5
        lo = np.maximum(np.floor(q.min(0)).astype(int), 0)
        hi = np.minimum(np.ceil(q.max(0)).astype(int), res - 1)
        E = np.array([q[1] - q[0], q[2] - q[0]]).T  # texel -> barycentric
        if abs(np.linalg.det(E)) < 1e-9:
            continue
        inv = np.linalg.inv(E)
        X, Y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
        b = np.einsum("ij,jyx->iyx", inv, np.stack([X - q[0, 0], Y - q[0, 1]]))
        ok = (b[0] >= -1e-4) & (b[1] >= -1e-4) & (b.sum(0) <= 1 + 1e-4)
        if not ok.any():
            continue
        w = np.stack([1 - b[0] - b[1], b[0], b[1]], -1)[ok].astype(np.float32)
        y, x = Y[ok], X[ok]
        at[y, x] = w @ attr[F[t]]
        d = np.stack([P[F[t][1]] - P[F[t][0]], P[F[t][2]] - P[F[t][0]]]).T @ inv  # mm per texel
        pu[y, x], pv[y, x] = d[:, 0], d[:, 1]
        hit[y, x] = True
    ny, nx = distance_transform_edt(~hit, return_distances=False, return_indices=True)
    return at[ny, nx], pu[ny, nx], pv[ny, nx], hit


def field_noise(q, size, seed, lattice):
    """Smooth 3D noise with cells `size` mm wide. Mean 0, about -1..1. No seams, because it lives in space."""
    # Keep the lattice indices and cubic weights in cache-sized row blocks.
    # A full 2048² grid would retain several extra 3-component intermediates.
    result = np.empty(q.shape[:2], dtype=np.float64)
    for start in range(0, len(q), 64):
        rows = slice(start, start + 64)
        result[rows] = noise_block(q[rows], size, seed, lattice)
    return result


def noise_block(q, size, seed, lattice):
    s = q / size + np.float32(seed * 7.31)
    i = np.floor(s).astype(np.int32)
    f = s - i
    f = f * f * (3 - 2 * f)
    i &= 63
    j = (i + 1) & 63
    out = 0
    for c in range(8):
        k = [(j if c >> d & 1 else i)[..., d] for d in range(3)]
        w = 1
        for d in range(3):
            w = w * (f[..., d] if c >> d & 1 else 1 - f[..., d])
        out = out + w * lattice[k[0], k[1], k[2]]
    return (out - 0.5) * 2.6


def under_eye(ax, y, wander):
    x = ax - 31
    pretarsal = y - (296 - 5.6 + 0.010 * x**2 + 0.04 * x) - 0.6 * wander
    malar = y - (296 - 11.5 + 0.005 * x**2 - 0.12 * x) - 1.2 * wander
    return pretarsal, malar


def bake_relief(P, F, UV, G, T, front, u0, side):
    """Synthesize the 2048² relief and the first 1024² pigment level."""
    R = 2048
    sm = smooth
    N = vertex_normals(P / 10, F)

    def soft(names, it):
        return smooth_field_1ring(np.any([G[n] for n in names], 0).astype(np.float32), F, iters=it)

    zones = dict(
        nose=soft(["nose_region"], 3),
        cheek=soft(["left_cheek_region", "right_cheek_region", "left_zygomatic_region", "right_zygomatic_region"], 5),
        fore=soft(["forehead_region"], 4),
        chin=soft(["chin_region"], 4),
        lip=soft(["upper_lip", "lower_lip"], 1),
        lid=soft(["eye_sockets"], 2),
        infra=soft(["left_infraorbital_region", "right_infraorbital_region"], 3),
        sock=soft(["mouth_sock"], 1),
        philtrum=soft(["upper_lip_region"], 2),
    )
    langer = compute_langer_3d(P / 10, N, G, F)
    edge = smooth_field_1ring(front.astype(np.float32), F, iters=8)
    attr = np.concatenate([P, langer, edge[:, None], np.stack(list(zones.values()), 1)], 1).astype(np.float32)

    A, PU, PV, hit = raster(P, F, UV, T, u0, side, attr, R)
    p = A[..., :3]
    X, Y, Z = p[..., 0], p[..., 1], p[..., 2]
    ax = np.abs(X)
    z = {k: A[..., 7 + i] for i, k in enumerate(zones)}
    mm = np.linalg.norm(PU, axis=-1)
    lattice = np.random.default_rng(11).random((64, 64, 64), dtype=np.float32)

    def noise(q, size, seed):
        return field_noise(q, size, seed, lattice)

    area = (np.linalg.norm(np.cross(PU, PV), axis=-1) * hit).ravel()

    def scatter(spacing, squash, seed):
        """Points on the skin, never closer than `spacing` (a map, mm). `squash` stretches cells up and down."""
        g = np.random.default_rng(seed)
        w = area / spacing.ravel() ** 2
        n = int(w.sum() * 2.2)
        c = np.searchsorted(np.cumsum(w), g.random(n) * w.sum())
        q = p.reshape(-1, 3)[c] * squash
        s = spacing.ravel()[c]
        pairs = cKDTree(q).query_pairs(float(s.max()) * 0.8, output_type="ndarray")
        d = np.linalg.norm(q[pairs[:, 0]] - q[pairs[:, 1]], axis=1)
        pairs = pairs[d < 0.8 * np.minimum(s[pairs[:, 0]], s[pairs[:, 1]])]
        dead = np.zeros(n, bool)
        for i, j in pairs[np.argsort(pairs[:, 0])]:
            if not dead[i]:
                dead[j] = True
        return q[~dead], g.random((int((~dead).sum()), 3)).astype(np.float32)

    def nearest(pts, k, squash):
        d, i = cKDTree(pts).query((p * squash)[hit], k=k, workers=1)
        D = np.full((R, R, k), 9.0, np.float32)
        I = np.zeros((R, R, k), int)
        D[hit], I[hit] = d.reshape(-1, k), i.reshape(-1, k)
        return D, I

    one = np.ones(3, np.float32)
    tall = np.array([1, 0.72, 1], np.float32)
    skin = (1 - z["lip"].clip(0, 1)) * (1 - z["sock"].clip(0, 1))
    lid = z["lid"].clip(0, 1)
    oily = (
        1.0 * z["nose"]
        + 0.55 * z["cheek"] * np.exp(-(((ax - 28) / 16) ** 2))
        + 0.45 * z["chin"]
        + 0.35 * z["fore"] * np.exp(-((X / 30) ** 2))
    ).clip(0, 1)

    # ---- Height, mm ----
    bumps = (
        0.085 * noise(p, 9, 1) + 0.050 * noise(p, 4.5, 2) + 0.022 * noise(p, 2.2, 3)
    )  # flesh is never a smooth dome
    fine = np.zeros((R, R), np.float32)

    plates, _ = scatter(np.full((R, R), 0.90, np.float32), one, 21)  # little diamonds with grooves between
    D, _ = nearest(plates, 2, one)
    fine -= 0.017 * np.exp(-(((D[..., 1] - D[..., 0]) / 0.20) ** 2)) * (1.15 - 0.6 * oily) * skin

    spacing = (1.75 - 0.85 * oily + 0.25 * noise(p, 14, 5)).clip(0.8, 2.4)
    pores, pr = scatter(spacing, tall, 22)
    D, I = nearest(pores, 1, tall)
    D, k = D[..., 0], pr[I[..., 0]]
    rad = 0.15 + 0.15 * k[..., 0] * (0.45 + 0.75 * oily) + 0.05 * oily
    pore = np.exp(-((D / rad) ** 2)) * (0.35 + 0.65 * k[..., 1])
    fine += (
        (-0.120 * pore + 0.014 * np.exp(-(((D - 1.9 * rad) / (0.6 * rad)) ** 2)))
        * (0.22 + 0.78 * oily)
        * skin
        * (1 - 0.85 * lid)
    )

    del D, I, k, pore, rad, spacing

    # Tension lines: smear fine noise along the direction skin is pulled.
    L = A[..., 3:6]
    cu = (L * PU).sum(-1) / (PU**2).sum(-1)
    cv = (L * PV).sum(-1) / (PV**2).sum(-1)
    base = noise(p, 0.75, 6)
    flow = base.copy()
    yy, xx = np.mgrid[0:R, 0:R].astype(np.float32)
    step = 0.45
    for s in (-1, 1):
        y, x = yy.copy(), xx.copy()
        for _ in range(14):
            c = [y, x]
            x = x + s * step * map_coordinates(cu, c, order=1, mode="nearest")
            y = y + s * step * map_coordinates(cv, c, order=1, mode="nearest")
            flow += map_coordinates(base, [y, x], order=1, mode="nearest")
    flow = (flow - flow[hit].mean()) / flow[hit].std()
    fine -= (
        0.030
        * (flow - 0.55).clip(0, 2.2)
        * (0.30 + 0.45 * z["fore"] + 0.35 * z["infra"] + 0.9 * lid + 0.08 * z["cheek"]).clip(0, 1.3)
        * skin
    )

    del base, flow, cu, cv, x, y, xx, yy, c

    # Lines a face earns. x, y in mm on the template.
    wander = 0.9 * noise(p, 16, 7) + 0.35 * noise(p, 5, 8)
    broken = sm(-0.5, 0.5, noise(p, 13, 9))

    def line(dist, width, depth, where):
        return -0.62 * depth * np.exp(-((dist / (1.5 * width)) ** 2)) * where  # soft folds, not scratches

    wr = np.zeros((R, R), np.float32)
    face = sm(75, 100, Z)
    for y0, w, d in [(327, 0.75, 0.075), (335, 0.95, 0.115), (343.5, 0.9, 0.100), (351, 0.7, 0.060)]:
        wr += line(
            Y - y0 + 4.5 * (X / 40) ** 2 - 1.8 * wander, w, d, (1 - sm(30, 50, ax)) * (0.35 + 0.65 * broken) * face
        )
    for ang, ln, d in [
        (38, 13, 0.06),
        (18, 19, 0.095),
        (0, 21, 0.105),
        (-18, 19, 0.085),
        (-36, 14, 0.055),
    ]:  # beside the eye
        t = np.deg2rad(ang)
        dx, dy = ax - 46, Y - 301
        along = dx * np.cos(t) + dy * np.sin(t)
        off = -dx * np.sin(t) + dy * np.cos(t) - 0.012 * along**2 * np.sign(ang) - 0.5 * wander
        wr += line(off, 0.55, d, sm(1, 5, along) * (1 - sm(ln * 0.45, ln, along)))
    # Different curvature, interruptions and taper keep these two arcs from tracking.
    pretarsal, malar = under_eye(ax, Y, wander)
    eye_band = sm(15, 21, ax) * (1 - sm(40, 47, ax)) * face
    wr += line(pretarsal, 0.55, 0.055, eye_band * (0.15 + 0.85 * broken))
    wr += line(malar, 1.1, 0.035, eye_band * sm(-0.45, 0.45, noise(p, 10, 32)))
    wr += line(
        ax - 8.5 - 0.5 * wander, 1.2, 0.02, sm(309, 316, Y) * (1 - sm(326, 334, Y)) * face
    )  # between the brows
    wr *= skin
    del pretarsal, malar, along, off, eye_band, dx, dy, broken

    nl = np.array([[21, 262], [28, 251], [33.5, 238], [35.5, 226]], np.float32)  # nose to mouth corner
    d_nl, t_nl = dist_polyline_2d(ax.ravel(), Y.ravel(), [tuple(q) for q in nl])
    d_nl, t_nl = d_nl.reshape(R, R), t_nl.reshape(R, R)
    fold = (
        -0.16
        * np.exp(-(((d_nl + 0.5 * wander) / 1.7) ** 2))
        * sm(0, 0.15, t_nl)
        * (1 - sm(0.6, 1, t_nl))
        * face
        * skin
    )

    q = np.stack([X * 1.0, Y * 0.22 + 0.02 * ax, Z * 0.22], -1).astype(np.float32)  # lips: upright splits
    liplines = -0.110 * (1 - np.abs(noise(q, 1.15, 10)) * 3.2).clip(0, 1) - 0.05 * (
        1 - np.abs(noise(q, 0.6, 12)) * 3
    ).clip(0, 1)
    liplines *= z["lip"].clip(0, 1) * (1 - z["sock"].clip(0, 1)) * (0.55 + 0.45 * sm(-0.4, 0.4, noise(p, 5, 13)))

    # A few marks nobody designed: spots, flat brown marks, moles.
    spots, sr = scatter(np.full((R, R), 34.0, np.float32), one, 23)
    D, I = nearest(spots, 1, one)
    D, k = D[..., 0], sr[I[..., 0]]
    on = (k[..., 2] < 0.55) * skin * (1 - lid)
    pap = np.exp(-((D / (0.55 + 0.75 * k[..., 0])) ** 2)) * on
    marks, mr = scatter(np.full((R, R), 9.0, np.float32), one, 24)
    D2, I2 = nearest(marks, 1, one)
    D2, k2 = D2[..., 0], mr[I2[..., 0]]
    mark = (
        np.exp(-(((D2 + 0.30 * noise(p, 1.1, 14)) / (0.35 + 0.75 * k2[..., 0] ** 2)) ** 4))
        * (k2[..., 2] < 0.45)
        * (0.3 + 0.7 * k2[..., 1])
        * skin
    )
    moles = np.array([[-37, 262, 0], [24, 231, 0], [47, 285, 0], [-19, 344, 0]], np.float32)
    del D, I, k, D2, I2, k2
    mole = np.zeros((R, R), np.float32)
    contour = 1 + 0.5 * noise(p, 0.9, 31)
    for (mx, my, _), r in zip(moles, (1.15, 0.8, 0.7, 0.9)):
        mole = np.maximum(
            mole, np.exp(-((X - mx) ** 2 + (Y - my) ** 2) / (0.8 * r) ** 2 * contour) * face
        )

    H = (
        bumps * (1 - 0.7 * lid) * (1 - 0.6 * z["lip"].clip(0, 1))
        + fine
        + wr
        + fold
        + liplines
        + 0.10 * pap
        + 0.22 * mole
    ) * (1 - z["sock"].clip(0, 1))
    hu, hv = np.gradient(H, axis=1), np.gradient(H, axis=0)
    lu = np.linalg.norm(PU, axis=-1)
    tu = PU / lu[..., None]
    sh = (PV * tu).sum(-1)
    lv = np.linalg.norm(PV - sh[..., None] * tu, axis=-1)
    su = hu / lu
    sv = (hv - su * sh) / lv  # slope along the shader's own two axes
    where = sm(0.55, 0.97, A[..., 6]) * hit
    cav = (-(fine + 0.25 * wr + 0.6 * liplines) / 0.11).clip(
        0, 1
    )  # a shallow fold is shaded by light, not painted dark
    su *= where
    sv *= where
    del H, hu, hv, tu, lu, sh, lv, bumps, fine, wr, fold, liplines, q, contour, wander

    # ---- Color and shine ----
    veins = (1 - np.abs(noise(p, 3.1, 15) + 0.3 * noise(p, 1.3, 16)) * 7).clip(0, 1) * (
        z["nose"] * sm(8, 16, ax) + 0.5 * z["cheek"]
    ).clip(0, 1)
    ala = np.exp(-(((ax - 18) / 6) ** 2 + ((Y - 259) / 8) ** 2)) * face
    flush = np.exp(-(((ax - 44) / 17) ** 2 + ((Y - 270) / 15) ** 2)) * (0.6 + 0.5 * noise(p, 11, 17)) * face
    eyebag = np.exp(-(((ax - 28) / 13) ** 2 + ((Y - 286) / 6) ** 2)) * face
    blood = (
        0.040 * noise(p, 7, 18) + 0.055 * noise(p, 3, 19) + 0.060 * noise(p, 1.4, 20)
    )  # mottling, not lines, carries the 1 to 8 mm detail
    blood += 0.16 * veins + 0.26 * ala + 0.20 * flush + 0.42 * pap - 0.08 * z["fore"] + 0.06 * eyebag
    brown = (
        0.004 * noise(p, 8, 25)
        + 0.007 * noise(p, 3.4, 26)
        + 0.009 * noise(p, 1.5, 27)
        + 0.055 * mark
        + 0.22 * mole
        + 0.020 * eyebag
        + 0.012 * z["fore"]
        + 0.010 * z["philtrum"] * (1 - z["lip"])
    )
    # Measured slope m by region (Weyrich 2006, Figure 15, read off the plot). Stored as roughness = sqrt(m), less the 0.5215 in the shader.
    m = (
        0.271
        - 0.037 * z["nose"].clip(0, 1)
        - 0.008 * lid
        + 0.014 * z["lip"].clip(0, 1)
        + 0.017 * z["chin"].clip(0, 1)
    )
    rough = (
        np.sqrt(m) - 0.5215 + 0.014 * noise(p, 6, 28) + 0.012 * noise(p, 2.4, 29) + 0.010 * noise(p, 1.1, 30)
    )  # small: big swings made wet patches
    blood *= skin
    brown *= skin
    Tm = np.stack([blood, brown, rough, where], -1).astype(np.float32)
    return (
        su,
        sv,
        cav * where,
        box_down(Tm),
        dict(texel_mm=float(np.median(mm[hit])), pores=len(pores), plates=len(plates)),
    )


def bake_folds(P, F, UV, T, u0, side):
    """Unit-amplitude fold gradients and double-angle axes across the folds.

    A Gaussian groove stores .627 * depth² / width of extra skin length.
    The shader supplies the square root of the fraction of length squeezed.
    """
    R = 1024
    sm = smooth
    attr = np.concatenate([P, vertex_normals(P, F)], axis=1).astype(np.float32)
    at, PU, PV, hit = raster(P, F, UV, T, u0, side, attr, R)
    p = at[..., :3]
    X, Y, Z = p[..., 0], p[..., 1], p[..., 2]
    ax = np.abs(X)
    face = sm(70, 95, Z)
    n = at[..., 3:6]
    n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-9
    tt = np.cross([0, 1, 0], n)
    tt /= np.linalg.norm(tt, axis=-1, keepdims=True) + 1e-9
    bb = np.cross(n, tt)  # same frame as the rig
    LAT = np.random.default_rng(12).random((64, 64, 64), dtype=np.float32)

    def noise(size, seed):
        return field_noise(p, size, seed, LAT)

    wander = 0.8 * noise(15, 1) + 0.35 * noise(5, 2)
    guu, guv, gvv = (PU * PU).sum(-1), (PU * PV).sum(-1), (PV * PV).sum(-1)
    det = (guu * gvv - guv**2).clip(1e-9)

    def across(off):
        fu, fv = np.gradient(off, axis=1), np.gradient(off, axis=0)
        g = ((gvv * fu - guv * fv) / det)[..., None] * PU + ((guu * fv - guv * fu) / det)[..., None] * PV
        x, y = (g * tt).sum(-1), (g * bb).sum(-1)
        m = (x * x + y * y).clip(1e-9)
        return (x * x - y * y) / m, 2 * x * y / m

    Hh = np.zeros((R, R), np.float32)
    deep = Hh.copy()
    D = np.zeros((R, R, 3), np.float32)
    W = np.full((R, R), 1e-4, np.float32)
    names = []

    def folds(name, lines, spacing, width, env, held=0.0):
        """lines: (signed distance to the line in mm, strength along it 0..1)"""
        nonlocal Hh, deep
        d1 = np.sqrt(spacing * width / 0.627)
        for i, (off, along) in enumerate(lines):
            vary = 0.85 + 0.35 * noise(9, 20 + i + len(names) * 7)
            g = np.exp(-(((off + 0.5 * wander) / width) ** 2)) * along * env * vary
            Hh -= d1 * g
            deep = np.maximum(deep, g)
            c, s = across(off)
            w = env * along * np.exp(-((off / (0.8 * spacing)) ** 2)) + 1e-6 * env
            D[..., 0] += c * w
            D[..., 1] += s * w
            D[..., 2] += held * w
            W[...] += w
        names.append(name)

    def band(v, a0, a1, b0, b1):
        return sm(a0, a1, v) * (1 - sm(b0, b1, v))

    broken = 0.55 + 0.45 * sm(-0.5, 0.5, noise(14, 3))
    folds(
        "forehead",
        [
            (Y - y + 4.5 * (X / 40) ** 2, broken * k)
            for y, k in [(326, 0.7), (332.5, 1), (339.5, 1), (347, 0.9), (355, 0.6)]
        ],
        6.8,
        1.25,
        (1 - sm(32, 54, ax)) * face,
    )
    folds(
        "frown",
        [(ax - 7.5 - 0.10 * (Y - 312), 1.0)],
        13,
        1.5,
        band(Y, 300, 307, 319, 328) * band(ax, 1, 4, 13, 18) * face,
    )

    def fan(deg, ln):
        r = np.deg2rad(deg)
        dx, dy = ax - 46, Y - 301
        al = dx * np.cos(r) + dy * np.sin(r)
        return -dx * np.sin(r) + dy * np.cos(r) - 0.012 * al**2 * np.sign(deg), sm(1.5, 6, al) * (
            1 - sm(ln * 0.5, ln, al)
        )

    folds(
        "crow",
        [fan(d, l) for d, l in [(46, 15), (28, 21), (11, 25), (-6, 26), (-23, 24), (-40, 20)]],
        4.6,
        0.85,
        sm(47, 51, ax),
    )
    pretarsal, malar = under_eye(ax, Y, wander)
    folds(
        "under eye",
        [(pretarsal, 0.52 * broken), (malar, 0.29 * sm(-0.45, 0.45, noise(10, 32)))],
        5.9,
        1.05,
        band(ax, 14, 20, 42, 50) * face,
    )
    folds(
        "nose root",
        [((Y - y) * 0.97 - (ax - 8) * 0.26, k) for y, k in [(296, 0.8), (291.5, 1), (287, 0.8)]],
        4.4,
        0.8,
        np.exp(-(((ax - 8) / 5.5) ** 4)) * face,
    )

    def curve(pts):
        d, t = dist_polyline_2d(ax.ravel(), Y.ravel(), [tuple(q) for q in pts])
        return d.reshape(R, R), sm(0, 0.18, t.reshape(R, R)) * (1 - sm(0.7, 1, t.reshape(R, R)))

    folds("smile fold", [curve([(21, 262), (28, 251), (33.5, 238), (36, 226)])], 11, 2.1, face, held=1.0)
    folds("mouth bracket", [curve([(43, 246), (46.5, 234), (46, 221), (41.5, 211)])], 8, 1.7, face, held=0.3)
    folds(
        "above lip",
        [(ax - x, 0.8) for x in (3.2, 7.5, 11.5, 15.5)],
        4.1,
        0.7,
        band(Y, 228, 232, 238, 243) * (1 - sm(15, 20, ax)) * face,
    )
    folds("chin", [(Y - 211 + 0.012 * ax**2, 1.0)], 9, 2.0, (1 - sm(12, 24, ax)) * face)
    hu, hv = np.gradient(Hh, axis=1), np.gradient(Hh, axis=0)
    lu = np.sqrt(guu)
    su = hu / lu
    sh = guv / lu
    sv = (hv - su * sh) / np.sqrt((gvv - sh**2).clip(1e-9))
    ok = hit.astype(np.float32)
    D /= W[..., None]
    m = np.hypot(D[..., 0], D[..., 1]).clip(1e-6)
    D[..., 0] /= m
    D[..., 1] /= m
    wm = np.stack([su * ok, sv * ok, deep.clip(0, 1) * ok, np.zeros_like(ok)], -1)
    dm = np.concatenate([D, ok[..., None]], -1).reshape(256, 4, 256, 4, 4).mean((1, 3))
    return wm, dm


def box_down(field):
    n = field.shape[0] // 2
    return field.reshape(n, 2, n, 2, -1).mean(axis=(1, 3))


def raw_moment_mips(su, sv, cav):
    # Form products in double precision too. Never feed quantized levels back
    # into the pyramid or average central variances across distinct means.
    x, y = su.astype(np.float64), sv.astype(np.float64)
    raw = np.stack((x, y, x * x, x * y, y * y, cav), axis=-1)
    for _ in range(4):
        raw = box_down(raw)
        mx, my, qxx, qxy, qyy, cavity = raw.transpose(2, 0, 1)
        xx = np.maximum(qxx - mx * mx, 0)
        yy = np.maximum(qyy - my * my, 0)
        denom = np.sqrt(xx * yy)
        rho = np.divide(qxy - mx * my, denom, out=np.zeros_like(xx), where=denom > 1e-12)
        yield mx, my, cavity, rho.clip(-1, 1), xx, yy


def bake_packed_atlas(head):
    pos = head["template_vertex_positions"].astype(np.float32)
    faces = head["triangles"].astype(np.int32)
    uv = head["triangle_uvs"].astype(np.float64)
    groups = dict(zip(head["vertex_group_names"].astype(str), head["vertex_groups"] > 0.5))
    mm = pos * 1000
    front = groups["skin"] & (mm[:, 2] > 25) & (mm[:, 1] > 150) & (mm[:, 1] < 392)
    tris = np.flatnonzero(front[faces].all(axis=1))
    u0 = uv[tris].min((0, 1)) - 0.002
    side = float((uv[tris].max((0, 1)) + 0.002 - u0).max())
    scales = dict(
        S_SLOPE_MAX=S_SLOPE_MAX,
        T_BLOOD_MAX=T_BLOOD_MAX,
        T_BROWN_MAX=T_BROWN_MAX,
        T_ROUGH_MAX=T_ROUGH_MAX,
        W_SLOPE_MAX=W_SLOPE_MAX,
    )
    bases = dict(N=N_BASE, S=S_BASE, T=T_BASE, W=W_BASE, D=D_BASE)
    words = np.empty(TOTAL_WORDS, dtype="<u4")
    words[:8] = [0x5041464C, 1, *bases.values(), TOTAL_WORDS]
    words[8:16] = np.array([*u0, side, *scales.values()], dtype="<f4").view("<u4")
    cursor = N_BASE
    saturation = {}

    def check(name, values, low, high):
        # Endpoints are valid (binary masks especially). Count out-of-range
        # samples before encoding, allowing only float32 interpolation roundoff.
        if not np.isfinite(values).all():
            raise ValueError(f"Nonfinite {name}")
        count = np.count_nonzero((values < low - 1e-6) | (values > high + 1e-6))
        saturation[name] = max(saturation.get(name, 0.0), 100.0 * count / values.size)
        if count:
            raise ValueError(f"{name}: {count} saturated samples, range {values.min()}..{values.max()}")

    def pack(name, channels, signed=(), roots=(), stride=1):
        """Byte indices in signed use SNORM. Leading root channels have physical scales."""
        nonlocal cursor
        n = channels[0].size
        dst = words[cursor : cursor + n * stride].view(np.uint8).reshape(n, 4 * stride)
        for j, values in enumerate(channels):
            limit = roots[j] if j < len(roots) else 1.0
            check(f"{name}.{j}", values, -limit if j in signed else 0, limit)
            if j < len(roots):
                values = np.sign(values) * np.sqrt(np.abs(values) / limit)
            if j in signed:
                byte = np.rint(values.clip(-1, 1) * 127).astype(np.int8).view(np.uint8)
            else:
                byte = np.rint(values.clip(0, 1) * 255).astype(np.uint8)
            dst[:, j] = byte.ravel()
        cursor += n * stride

    atlas, stats = bake_unified_gnm_atlas(pos * 100, faces, uv.astype(np.float32), groups)
    for level in range(3):
        if level:
            atlas = np.stack([box_down(layer) for layer in atlas])
            direction = atlas[1, ..., :2]
            norm = np.linalg.norm(direction, axis=-1, keepdims=True)
            np.divide(direction, norm, out=direction, where=norm > 1e-4)
        thick, metric, sun, ao = atlas[0].transpose(2, 0, 1)
        pack("N0", ((thick - 1.5) / 44.0, (metric - 0.35) / 2.65, sun, ao))
        pack("N1", atlas[1].transpose(2, 0, 1), signed=(0, 1))
        pack("N2", atlas[2].transpose(2, 0, 1))
        pack("N3", atlas[3].transpose(2, 0, 1))
    assert cursor == S_BASE

    su, sv, cav, pigment, relief_stats = bake_relief(mm, faces, uv, groups, tris, front, u0, side)
    for mx, my, cavity, rho, xx, yy in raw_moment_mips(su, sv, cav):
        start = cursor
        pack("S", (mx, my, cavity, rho), signed=(0, 1, 3), roots=(S_SLOPE_MAX, S_SLOPE_MAX), stride=2)
        check("S.c_xx", xx, 0, 65504)
        check("S.c_yy", yy, 0, 65504)
        # Interleave the mean word and the little-endian f16 covariance diagonal.
        diag = np.stack((xx, yy), axis=-1).astype("<f2")
        words[start + 1 : cursor : 2] = diag.view("<u4").ravel()
    assert cursor == T_BASE

    def pyramid(layer):
        yield layer.transpose(2, 0, 1)
        for _ in range(3):
            layer = box_down(layer)
            yield layer.transpose(2, 0, 1)

    for channels in pyramid(pigment):
        pack("T", channels, signed=(0, 1, 2), roots=(T_BLOOD_MAX, T_BROWN_MAX, T_ROUGH_MAX))
    assert cursor == W_BASE
    folds, directions = bake_folds(mm, faces, uv, tris, u0, side)
    for channels in pyramid(folds):
        pack("W", channels, signed=(0, 1), roots=(W_SLOPE_MAX, W_SLOPE_MAX))
    assert cursor == D_BASE
    for channels in pyramid(directions):
        pack("D", channels, signed=(0, 1))
    assert cursor == words.size == 11_162_640
    assert words.nbytes == 44_650_560
    stats.update(
        relief_stats,
        version=1,
        byte_size=words.nbytes,
        total_words=cursor,
        word_offsets=bases,
        u0=u0.tolist(),
        side=side,
        scale=scales,
        saturation_pct=saturation,
        header_f32=words[8:16].view("<f4").tolist(),
    )
    return words, stats


def build_style(
    brown: float, red: float, blood: float, oxygen: float,
    orc_blend: float, ash: float, freckle_amt: float, mottle_amt: float,
    iris_hue: float, sclera_blood: float, pupil_r: float, tusk_yellow: float,
    eye_l_cm: np.ndarray, eye_r_cm: np.ndarray,
    rig_id: int = 0,
    rough_base: float = 0.42, coat_gain: float = 1.0,
    pore_gain: float = 1.0, langer_gain: float = 1.0,
    peach_gain: float = 0.75, age: float = 0.25,
    sss_albedo: tuple[float, float, float] = (0.76, 0.42, 0.28),
    sss_radius_mm: tuple[float, float, float] = (3.6, 1.45, 0.72),
    sss_strength: float = 0.72,
    stubble_jaw: float = 0.0,
) -> np.ndarray:
    """12 vec4f style rows (192 B) compatible with gnm_face_aaa.wgsl & gnm_face_unified.wgsl."""
    s = np.zeros((12, 4), dtype=np.float32)
    s[0] = [brown, red, blood, oxygen]
    s[1] = [orc_blend, ash, freckle_amt, mottle_amt]
    s[2] = [iris_hue, sclera_blood, pupil_r, float(rig_id)]
    s[3] = [rough_base, coat_gain, pore_gain, langer_gain]
    s[4] = [eye_l_cm[0], eye_l_cm[1], eye_l_cm[2], 1.46]
    s[5] = [eye_r_cm[0], eye_r_cm[1], eye_r_cm[2], tusk_yellow]
    s[6] = [peach_gain, age, stubble_jaw, 0.85]
    s[7] = [1.0, 1.0, 1.0, 1.0]
    s[8] = [sss_albedo[0], sss_albedo[1], sss_albedo[2], sss_strength]
    s[9] = [sss_radius_mm[0], sss_radius_mm[1], sss_radius_mm[2], 0.0]
    return s


def make_lens(
    yaw: float, aim_y: float, half_h: float, mode: float,
    pitch: float, aim_x: float, aim_z: float, exposure: float,
    groom_enable: float, hair_palette: float,
) -> np.ndarray:
    """3 vec4f lens rows (48 B):
      Lens[0] = (yaw_rad, aim_y_cm, half_h_cm, mode)
      Lens[1] = (pitch_rad, aim_x_cm, aim_z_cm, exposure)
      Lens[2] = (groom_enable, hair_palette, 0.0, 0.0)
    """
    return np.array([
        [yaw, aim_y, half_h, mode],
        [pitch, aim_x, aim_z, exposure],
        [groom_enable, hair_palette, 0.0, 0.0],
    ], dtype="<f4")


def main() -> None:
    t0 = time.time()
    if TABLES_DIR.is_symlink():
        raise ValueError("tables must be a local directory")
    TABLES_DIR.mkdir(exist_ok=True)
    linked = link_static_tables()
    if (TABLES_DIR / "Rest_human.bin").stat().st_size != NUM_VERTS * 3 * 16:
        raise ValueError("Incompatible Rest_human vertex count")
    with np.load(WEIGHTS_DIR / "gnm_head.npz") as head:
        words, atlas_stats = bake_packed_atlas(head)
    atlas_path = TABLES_DIR / "FaceAtlas_packed.bin"
    write_local(atlas_path, words)
    assert atlas_path.stat().st_size == 44_650_560
    print(f"Baked {atlas_path.name} ({words.nbytes / 2**20:.2f} MiB)")

    # Exact sphere-fit eye centers (Review Item #8: eliminates +6.6 mm vertex-average forward bias)
    hum_el = np.array([3.021, 30.314, 9.823], dtype=np.float32)
    hum_er = np.array([-3.004, 30.304, 9.786], dtype=np.float32)
    orc_el = np.array([2.995, 30.234, 9.789], dtype=np.float32)
    orc_er = np.array([-2.998, 30.188, 9.790], dtype=np.float32)

    styles = {
        "Style_human_fair_studio": build_style(
            brown=0.14, red=0.52, blood=0.48, oxygen=0.73,
            orc_blend=0.0, ash=0.0, freckle_amt=0.68, mottle_amt=0.54,
            iris_hue=0.34, sclera_blood=0.36, pupil_r=0.29, tusk_yellow=0.0,
            eye_l_cm=hum_el, eye_r_cm=hum_er, rig_id=0,
            rough_base=0.41, coat_gain=0.95, pore_gain=0.94, langer_gain=0.90,
            peach_gain=0.85, age=0.25,
            sss_albedo=(0.80, 0.44, 0.30), sss_radius_mm=(3.8, 1.50, 0.74), sss_strength=0.76,
            stubble_jaw=0.42,
        ),
        "Style_human_fair_raking": build_style(
            brown=0.14, red=0.52, blood=0.48, oxygen=0.73,
            orc_blend=0.0, ash=0.0, freckle_amt=0.68, mottle_amt=0.54,
            iris_hue=0.34, sclera_blood=0.36, pupil_r=0.29, tusk_yellow=0.0,
            eye_l_cm=hum_el, eye_r_cm=hum_er, rig_id=1,
            rough_base=0.41, coat_gain=0.95, pore_gain=0.94, langer_gain=0.90,
            peach_gain=0.85, age=0.25,
            sss_albedo=(0.80, 0.44, 0.30), sss_radius_mm=(3.8, 1.50, 0.74), sss_strength=0.76,
            stubble_jaw=0.42,
        ),
        "Style_human_fair_daylight": build_style(
            brown=0.14, red=0.52, blood=0.48, oxygen=0.73,
            orc_blend=0.0, ash=0.0, freckle_amt=0.68, mottle_amt=0.54,
            iris_hue=0.34, sclera_blood=0.36, pupil_r=0.29, tusk_yellow=0.0,
            eye_l_cm=hum_el, eye_r_cm=hum_er, rig_id=2,
            rough_base=0.41, coat_gain=0.95, pore_gain=0.94, langer_gain=0.90,
            peach_gain=0.85, age=0.25,
            sss_albedo=(0.80, 0.44, 0.30), sss_radius_mm=(3.8, 1.50, 0.74), sss_strength=0.76,
            stubble_jaw=0.42,
        ),
        "Style_human_dark_studio": build_style(
            brown=0.74, red=0.36, blood=0.44, oxygen=0.71,
            orc_blend=0.0, ash=0.0, freckle_amt=0.12, mottle_amt=0.46,
            iris_hue=0.88, sclera_blood=0.32, pupil_r=0.31, tusk_yellow=0.0,
            eye_l_cm=hum_el, eye_r_cm=hum_er, rig_id=0,
            rough_base=0.38, coat_gain=1.08, pore_gain=0.96, langer_gain=0.92,
            peach_gain=0.65, age=0.30,
            sss_albedo=(0.36, 0.16, 0.09), sss_radius_mm=(1.8, 0.78, 0.42), sss_strength=0.54,
            stubble_jaw=0.52,
        ),
        "Style_orc_hero_studio": build_style(
            brown=0.42, red=0.30, blood=0.42, oxygen=0.68,
            orc_blend=0.90, ash=0.22, freckle_amt=0.30, mottle_amt=0.78,
            iris_hue=0.56, sclera_blood=0.58, pupil_r=0.24, tusk_yellow=0.74,
            eye_l_cm=orc_el, eye_r_cm=orc_er, rig_id=0,
            rough_base=0.46, coat_gain=0.86, pore_gain=1.18, langer_gain=1.15,
            peach_gain=0.35, age=0.55,
            sss_albedo=(0.38, 0.44, 0.18), sss_radius_mm=(2.8, 2.9, 1.05), sss_strength=0.62,
            stubble_jaw=0.40,
        ),
        "Style_orc_hero_raking": build_style(
            brown=0.42, red=0.30, blood=0.42, oxygen=0.68,
            orc_blend=0.90, ash=0.22, freckle_amt=0.30, mottle_amt=0.78,
            iris_hue=0.56, sclera_blood=0.58, pupil_r=0.24, tusk_yellow=0.74,
            eye_l_cm=orc_el, eye_r_cm=orc_er, rig_id=1,
            rough_base=0.46, coat_gain=0.86, pore_gain=1.18, langer_gain=1.15,
            peach_gain=0.35, age=0.55,
            sss_albedo=(0.38, 0.44, 0.18), sss_radius_mm=(2.8, 2.9, 1.05), sss_strength=0.62,
            stubble_jaw=0.40,
        ),
        "Style_orc_hero_daylight": build_style(
            brown=0.42, red=0.30, blood=0.42, oxygen=0.68,
            orc_blend=0.90, ash=0.22, freckle_amt=0.30, mottle_amt=0.78,
            iris_hue=0.56, sclera_blood=0.58, pupil_r=0.24, tusk_yellow=0.74,
            eye_l_cm=orc_el, eye_r_cm=orc_er, rig_id=2,
            rough_base=0.46, coat_gain=0.86, pore_gain=1.18, langer_gain=1.15,
            peach_gain=0.35, age=0.55,
            sss_albedo=(0.38, 0.44, 0.18), sss_radius_mm=(2.8, 2.9, 1.05), sss_strength=0.62,
            stubble_jaw=0.40,
        ),
    }
    # skin_color.json fits brown and blood. Retain red, SSS and rig controls.
    for tone, brown, blood, rigs in [
        ("fair", 0.13301064, 0.39154629, ("studio", "raking", "daylight")),
        ("dark", 0.34637303, 0.72398477, ("studio",)),
    ]:
        for rig in rigs:
            measured = styles[f"Style_human_{tone}_{rig}"].copy()
            measured[0, [0, 2, 3]] = brown, blood, 0.70
            styles[f"Style_human_{tone}M_{rig}"] = measured
    for name, arr in styles.items():
        b = write_local(TABLES_DIR / f"{name}.bin", arr.astype("<f4", copy=False))
        assert b == 192

    # Write all 12 Lens_*.bin presets (single source of truth; Review Items #25, #28, #29)
    # Lens[0] = [yaw, aim_y, half_h, mode], Lens[1] = [pitch, aim_x, aim_z, exposure], Lens[2] = [groom_enable, hair_palette, skin_mode, 0]
    # Human yaw = -0.24 matches lane03_gnm_groom/tables/Lens_human_smile_groomed.bin exact side of head!
    # Orc yaw   = +0.28 matches lane03_gnm_groom/tables/Lens_orc_snarl_groomed.bin exact side of head!
    # Exposure calibrated to 1.02-1.06 (no blown-out skin highlights).
    lenses = {
        "Lens_portrait_groomed":  make_lens(-0.24, 28.5, 16.8, 0.0,  0.04, 0.0,  3.5, 1.02, 1.0, 0.0),
        "Lens_portrait_bald":     make_lens(-0.24, 28.5, 16.8, 0.0,  0.04, 0.0,  3.5, 1.02, 0.0, 0.0),
        "Lens_portrait_dark":     make_lens(-0.24, 28.5, 16.8, 0.0,  0.04, 0.0,  3.5, 1.05, 1.0, 1.0),
        "Lens_portrait_orc":      make_lens( 0.28, 28.6, 17.8, 0.0,  0.03, 0.0,  2.8, 1.04, 1.0, 2.0),
        "Lens_profile_groomed":   make_lens( 1.22, 29.0, 17.8, 0.0,  0.04, 0.0,  2.0, 1.04, 1.0, 0.0),
        "Lens_profile_orc":       make_lens( 1.08, 29.6, 19.0, 0.0,  0.05, 0.0,  1.8, 1.06, 1.0, 2.0),
        "Lens_closeup_hairline":  make_lens(-0.22, 33.4,  6.8, 0.0,  0.03, 0.0,  8.8, 1.04, 1.0, 0.0),
        "Lens_closeup_eye":       make_lens( 0.18, 30.0,  4.6, 0.0,  0.02, 2.6,  9.8, 1.04, 1.0, 0.0),
        "Lens_closeup_mouth":     make_lens(-0.14, 24.4,  5.0, 0.0, -0.04, 0.0, 10.0, 1.04, 1.0, 0.0),
        "Lens_closeup_dark_eye":  make_lens( 0.22, 30.8,  7.4, 0.0,  0.04, 2.2,  8.4, 1.06, 1.0, 1.0),
        "Lens_closeup_orc_scar":  make_lens( 0.60, 28.2,  8.6, 0.0,  0.01, 3.6,  7.2, 1.06, 1.0, 2.0),
        "Lens_closeup_orc_mouth": make_lens( 0.24, 24.0,  5.4, 0.0, -0.05, 0.0, 10.0, 1.06, 1.0, 2.0),
    }
    # Lens[2].z: 0 original, 1 measured, 2 measured with expression folds.
    for name, arr in lenses.items():
        if name.startswith("Lens_closeup_") or name in {
            "Lens_portrait_groomed", "Lens_portrait_dark", "Lens_portrait_bald", "Lens_profile_groomed"
        }:
            arr[2, 2] = 2.0
        b = write_local(TABLES_DIR / f"{name}.bin", arr.astype("<f4", copy=False))
        assert b == 48

    manifest = {
        "atlas_stats": atlas_stats,
        "hum_eye_l_cm": [round(float(x), 3) for x in hum_el],
        "hum_eye_r_cm": [round(float(x), 3) for x in hum_er],
        "orc_eye_l_cm": [round(float(x), 3) for x in orc_el],
        "orc_eye_r_cm": [round(float(x), 3) for x in orc_er],
        "static_tables": linked,
        "styles": list(styles.keys()),
        "lenses": list(lenses.keys()),
    }
    write_local(OUT_DIR / "atlas_manifest.json", (json.dumps(manifest, indent=2) + "\n").encode())
    print(f"Done in {time.time() - t0:.2f}s. Styles={len(styles)}, Lenses={len(lenses)}")


if __name__ == "__main__":
    main()
