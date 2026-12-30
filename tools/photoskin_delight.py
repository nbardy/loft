#!/usr/bin/env python3
"""Loft PhotoSkin++ Stage 2: Inverse-lighting delighter & multiscale mark extractor.

Implements:
1. Regularized inverse-lighting fit of a 104x104 6-channel skin material field
   (log_melanin, log_blood, oxygenation, bilirubin, oil, roughness) from aligned
   multi-view linear photo targets and known studio light geometry without ever
   dividing by irradiance in deep shadows.
2. Multiscale Hessian ridge/valley relief crease extractor (up to 12,000 oriented
   even+odd creases) and Difference-of-Gaussians + linked capillary pigment spot
   extractor (up to 17,196 marks), ranked by robust cross-view residual reduction
   per stored byte (6 B/mark).
3. ``region_shuffle_marks(...)`` (and ``region_shuffle_field(...)``) for Astra #5's
   decisive falsification test preserving counts, widths, gains and patch power.
"""

from __future__ import annotations

import argparse
import json
import math
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np
from scipy.ndimage import gaussian_filter, maximum_filter
from scipy.sparse import coo_matrix
from scipy.sparse.linalg import LinearOperator, cg

# Default Nobody age-58 codebooks (kept aligned with tools/photoskin_pack.py).
KAB_SIGMA_MM = np.array([0.30, 0.50, 0.85, 1.45], dtype=np.float64)
KAB_HALF_LEN_MM = np.array([1.30, 2.40, 4.40, 8.00], dtype=np.float64)
KAB_EXP_LO = -4.4622
KAB_EXP_HI = -1.3866

RENK_SIGMA_MM = np.array([0.28, 0.45, 0.80, 1.50], dtype=np.float64)
RENK_LEN_RATIO = np.array([2.65, 5.50, 13.00, 0.00], dtype=np.float64)
RENK_GAIN_SCALE = 1.0606
RENK_ATTEN_K = np.array([0.45, 0.70, 1.35, 1.50], dtype=np.float64)
RENK_ATTEN_LONG_MUL = 0.70

CHANNEL_NAMES = (
    "log_melanin",
    "log_blood",
    "oxygenation",
    "bilirubin",
    "oil",
    "roughness",
)

DEFAULT_FIELD_DIM = 104
DEFAULT_FIELD_BOX = (0.20, 0.27, 0.60, 0.60)
DEFAULT_CHART_MM = 400.0
MAX_RELIEF_MARKS = 12_000
MAX_PIGMENT_MARKS = 17_196
BYTES_PER_MARK = 6

# Spectral extinction proxy vectors for linear RGB (R=620nm, G=540nm, B=460nm).
# These are calibrated rendering proxies, not in-vivo molecular concentrations.
_ABS_MELANIN = np.array([0.55, 1.15, 2.35], dtype=np.float64)
_ABS_OXY_HB = np.array([0.28, 2.25, 1.55], dtype=np.float64)
_ABS_DEOXY_HB = np.array([0.92, 1.75, 2.10], dtype=np.float64)
_ABS_BILIRUBIN = np.array([0.08, 0.62, 2.40], dtype=np.float64)
_BASE_REFLECTANCE = np.array([0.86, 0.80, 0.76], dtype=np.float64)


@dataclass(frozen=True)
class StudioLight:
    """Known studio area/directional light in head space."""

    direction: np.ndarray  # (3,) unit vector pointing from surface toward light
    radiance: np.ndarray  # (3,) linear RGB radiance (already includes solid angle)
    angular_radius: float = 0.08  # radians; softens GGX highlight lobe


@dataclass
class DelightResult:
    """Fitted 104x104x6 material field and per-view nuisance diagnostics."""

    field: np.ndarray  # (field_dim, field_dim, 6) float32
    lo: np.ndarray  # (6,) float32
    hi: np.ndarray  # (6,) float32
    field_box: tuple[float, float, float, float]
    exposures: np.ndarray  # (V,) float32
    white_balance: np.ndarray  # (V, 3) float32
    albedo_diagnostic: np.ndarray  # (field_dim, field_dim, 3) float32
    confidence: np.ndarray  # (field_dim, field_dim) float32
    initial_loss: float
    final_loss: float
    iterations: int
    residual_history: list[float] = field(default_factory=list)


@dataclass
class ExtractedMarks:
    """Quantized marks ready for tools/photoskin_pack.py plus provenance metrics."""

    kind: str  # "kab" or "renk"
    u12: np.ndarray  # uint16 (N,)
    v12: np.ndarray  # uint16 (N,)
    theta6: np.ndarray  # uint8 (N,)
    size4: np.ndarray  # uint8 (N,)
    g0_6: np.ndarray  # uint8 (N,)
    g1_6: np.ndarray  # uint8 (N,)
    cls2: np.ndarray  # uint8 (N,)
    gain_reduction_per_byte: np.ndarray  # float32 (N,)
    region_ids: np.ndarray  # int32 (N,)
    rejected_count: int = 0

    @property
    def count(self) -> int:
        return int(self.u12.shape[0])

    def to_dict(self) -> dict[str, np.ndarray]:
        return {
            "u12": self.u12,
            "v12": self.v12,
            "theta6": self.theta6,
            "size4": self.size4,
            "g0_6": self.g0_6,
            "g1_6": self.g1_6,
            "cls2": self.cls2,
        }


def _normalize_rows(v: np.ndarray, eps: float = 1e-8) -> np.ndarray:
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, eps)


def _huber_weights(residual: np.ndarray, delta: float) -> np.ndarray:
    a = np.abs(residual)
    d = max(float(delta), 1e-8)
    return np.where(a <= d, 1.0, d / np.maximum(a, 1e-12))


def chromophores_to_albedo(
    log_melanin: np.ndarray,
    log_blood: np.ndarray,
    oxygenation: np.ndarray,
    bilirubin: np.ndarray,
) -> tuple[np.ndarray, np.ndarray]:
    """Compute linear diffuse skin reflectance proxy and its derivatives wrt 4 chromophores.

    Uses a smooth Beer-Lambert/KM-inspired two-pass diffuse proxy so dark shadows
    and extreme inputs remain strictly finite and well-conditioned.
    Returns (albedo (..., 3), d_albedo_d_chromo (..., 3, 4)).
    """
    mel = np.exp(np.clip(log_melanin, -8.0, 2.0))
    bld = np.exp(np.clip(log_blood, -8.0, 2.0))
    oxy = np.clip(oxygenation, 0.0, 1.0)
    bili = np.clip(bilirubin, 0.0, 2.0)

    ext_hb = oxy[..., None] * _ABS_OXY_HB + (1.0 - oxy[..., None]) * _ABS_DEOXY_HB
    d_ext_hb_doxy = _ABS_OXY_HB - _ABS_DEOXY_HB

    # Effective dermal optical depth (2-pass diffuse bounce factor).
    tau = (
        mel[..., None] * _ABS_MELANIN
        + bld[..., None] * ext_hb
        + bili[..., None] * _ABS_BILIRUBIN
    )
    tau = np.clip(tau, 0.0, 20.0)
    trans = np.exp(-tau)
    albedo = _BASE_REFLECTANCE * trans

    d_albedo = np.empty(albedo.shape + (4,), dtype=np.float64)
    d_albedo[..., 0] = -albedo * (mel[..., None] * _ABS_MELANIN)
    d_albedo[..., 1] = -albedo * (bld[..., None] * ext_hb)
    d_albedo[..., 2] = -albedo * (bld[..., None] * d_ext_hb_doxy)
    d_albedo[..., 3] = -albedo * _ABS_BILIRUBIN
    return albedo, d_albedo


def _ggx_dual_lobe_spec(
    n_dot_l: np.ndarray,
    n_dot_v: np.ndarray,
    n_dot_h: np.ndarray,
    v_dot_h: np.ndarray,
    oil: np.ndarray,
    roughness: np.ndarray,
    angular_radius: float = 0.08,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (spec_scalar, d_spec_d_oil, d_spec_d_rough) using dual-lobe GGX."""
    r = np.clip(roughness, 0.08, 0.95)
    o = np.clip(oil, 0.0, 1.5)
    # Narrow oil film lobe + broader epidermal lobe (matches Loft skin film split).
    alpha_narrow = np.sqrt(np.clip((0.45 * r) ** 2 + angular_radius**2, 1e-4, 1.0))
    alpha_broad = np.sqrt(np.clip((0.95 * r) ** 2 + angular_radius**2, 1e-4, 1.0))

    def _lobe(alpha: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        a2 = alpha * alpha
        denom = n_dot_h * n_dot_h * (a2 - 1.0) + 1.0
        denom = np.maximum(denom, 1e-6)
        ndf = a2 / (math.pi * denom * denom)
        # Schlick Fresnel for sebum/epidermis F0 ~ 0.04.
        fres = 0.04 + 0.96 * np.power(np.clip(1.0 - v_dot_h, 0.0, 1.0), 5.0)
        # Smith GGX visibility approximation.
        k = alpha * 0.5
        gv = n_dot_v / np.maximum(n_dot_v * (1.0 - k) + k, 1e-5)
        gl = n_dot_l / np.maximum(n_dot_l * (1.0 - k) + k, 1e-5)
        geom = (gv * gl) / np.maximum(4.0 * n_dot_v * n_dot_l, 1e-4)
        active = (n_dot_l > 0.0) & (n_dot_v > 0.0)
        val = np.where(active, ndf * fres * geom * n_dot_l, 0.0)
        # Analytic d(ndf)/d(alpha) dominates roughness sensitivity; keep finite & stable.
        d_ndf_da2 = (1.0 / (math.pi * denom * denom)) - (2.0 * a2 * n_dot_h * n_dot_h) / (
            math.pi * denom * denom * denom
        )
        d_val_da = np.where(active, 2.0 * alpha * d_ndf_da2 * fres * geom * n_dot_l, 0.0)
        return val, d_val_da

    ln, dln_da = _lobe(alpha_narrow)
    lb, dlb_da = _lobe(alpha_broad)
    w_n = 0.55 * o + 0.15
    w_b = 0.45 * (0.6 + 0.4 * o)
    spec = w_n * ln + w_b * lb
    d_oil = 0.55 * ln + 0.18 * lb
    d_an_dr = (0.45 * 0.45 * r) / alpha_narrow
    d_ab_dr = (0.95 * 0.95 * r) / alpha_broad
    d_rough = w_n * dln_da * d_an_dr + w_b * dlb_da * d_ab_dr
    return spec, d_oil, d_rough


def predict_skin_radiance(
    material: np.ndarray,
    normals: np.ndarray,
    view_dirs: np.ndarray,
    lights: list[StudioLight],
    visibility: np.ndarray | None = None,
) -> tuple[np.ndarray, np.ndarray]:
    """Forward Loft-space linear skin radiance and Jacobian wrt 6 material channels.

    Args:
        material: (..., 6) array of [log_mel, log_blood, oxy, bili, oil, rough]
        normals: (..., 3) unit surface normals
        view_dirs: (..., 3) unit vectors toward camera
        lights: list of StudioLight
        visibility: optional (L, ...) shadow visibility in [0, 1]

    Returns:
        rgb: (..., 3) predicted linear radiance
        jac: (..., 3, 6) d(rgb)/d(material)
    """
    n_vec = _normalize_rows(np.asarray(normals, dtype=np.float64))
    v_vec = _normalize_rows(np.asarray(view_dirs, dtype=np.float64))
    albedo, d_albedo = chromophores_to_albedo(
        material[..., 0], material[..., 1], material[..., 2], material[..., 3]
    )
    oil = material[..., 4]
    rough = material[..., 5]
    n_dot_v = np.clip(np.sum(n_vec * v_vec, axis=-1), 0.0, 1.0)

    irrad = np.zeros(albedo.shape, dtype=np.float64)
    spec_rgb = np.zeros(albedo.shape, dtype=np.float64)
    d_spec_oil = np.zeros(albedo.shape, dtype=np.float64)
    d_spec_rough = np.zeros(albedo.shape, dtype=np.float64)

    for li, light in enumerate(lights):
        l_dir = _normalize_rows(np.asarray(light.direction, dtype=np.float64))
        rad = np.asarray(light.radiance, dtype=np.float64)
        vis = 1.0 if visibility is None else np.clip(visibility[li], 0.0, 1.0)
        n_dot_l = np.clip(np.sum(n_vec * l_dir, axis=-1), 0.0, 1.0)
        # Wrapped subsurface-friendly diffuse irradiance (always >= 0, never divided).
        wrap_l = np.clip((np.sum(n_vec * l_dir, axis=-1) + 0.15) / 1.15, 0.0, 1.0)
        diff_w = vis * (0.85 * n_dot_l + 0.15 * wrap_l) / math.pi
        irrad += diff_w[..., None] * rad

        h_vec = _normalize_rows(l_dir + v_vec)
        n_dot_h = np.clip(np.sum(n_vec * h_vec, axis=-1), 0.0, 1.0)
        v_dot_h = np.clip(np.sum(v_vec * h_vec, axis=-1), 0.0, 1.0)
        sp, ds_o, ds_r = _ggx_dual_lobe_spec(
            n_dot_l, n_dot_v, n_dot_h, v_dot_h, oil, rough, light.angular_radius
        )
        vis_sp = vis * (n_dot_l > 0.0)
        spec_rgb += (vis_sp * sp)[..., None] * rad
        d_spec_oil += (vis_sp * ds_o)[..., None] * rad
        d_spec_rough += (vis_sp * ds_r)[..., None] * rad

    rgb = albedo * irrad + spec_rgb
    jac = np.empty(albedo.shape + (6,), dtype=np.float64)
    jac[..., :4] = d_albedo * irrad[..., None]
    jac[..., 4] = d_spec_oil
    jac[..., 5] = d_spec_rough
    return rgb, jac


def _build_laplacian_2d(dim: int) -> Any:
    """Construct sparse 4-neighbor finite-difference operator (edges x dim^2)."""
    idx = np.arange(dim * dim, dtype=np.int32).reshape(dim, dim)
    r_rows: list[np.ndarray] = []
    r_cols: list[np.ndarray] = []
    r_vals: list[np.ndarray] = []
    row_off = 0

    # Horizontal edges
    a = idx[:, :-1].ravel()
    b = idx[:, 1:].ravel()
    e = np.arange(row_off, row_off + a.size, dtype=np.int32)
    r_rows.extend([e, e])
    r_cols.extend([a, b])
    r_vals.extend([np.ones(a.size), -np.ones(a.size)])
    row_off += a.size

    # Vertical edges
    a = idx[:-1, :].ravel()
    b = idx[1:, :].ravel()
    e = np.arange(row_off, row_off + a.size, dtype=np.int32)
    r_rows.extend([e, e])
    r_cols.extend([a, b])
    r_vals.extend([np.ones(a.size), -np.ones(a.size)])
    row_off += a.size

    diff = coo_matrix(
        (np.concatenate(r_vals), (np.concatenate(r_rows), np.concatenate(r_cols))),
        shape=(row_off, dim * dim),
    ).tocsr()
    return (diff.T @ diff).tocsr()


def _bilinear_splat_weights(
    u: np.ndarray,
    v: np.ndarray,
    field_dim: int,
    field_box: tuple[float, float, float, float],
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (valid_mask, cell_indices (M, 4), weights (M, 4)) for bilinear lookup."""
    x0, y0, w, h = field_box
    px = (u - x0) / w
    py = (v - y0) / h
    valid = (px >= 0.0) & (px <= 1.0) & (py >= 0.0) & (py <= 1.0)
    px_c = np.clip(px * field_dim - 0.5, 0.0, field_dim - 1.0001)
    py_c = np.clip(py * field_dim - 0.5, 0.0, field_dim - 1.0001)
    ix = np.floor(px_c).astype(np.int32)
    iy = np.floor(py_c).astype(np.int32)
    fx = px_c - ix
    fy = py_c - iy
    i00 = iy * field_dim + ix
    i10 = i00 + 1
    i01 = i00 + field_dim
    i11 = i01 + 1
    indices = np.stack([i00, i10, i01, i11], axis=-1)
    weights = np.stack(
        [(1.0 - fx) * (1.0 - fy), fx * (1.0 - fy), (1.0 - fx) * fy, fx * fy],
        axis=-1,
    )
    return valid, indices, weights


def fit_skin_material_field(
    images_linear: np.ndarray,
    uv_maps: np.ndarray,
    normals: np.ndarray,
    view_dirs: np.ndarray,
    lights: list[StudioLight],
    *,
    weights: np.ndarray | None = None,
    visibility: np.ndarray | None = None,
    field_dim: int = DEFAULT_FIELD_DIM,
    field_box: tuple[float, float, float, float] = DEFAULT_FIELD_BOX,
    prior_mean: np.ndarray | None = None,
    prior_weights: np.ndarray | None = None,
    smooth_weights: np.ndarray | None = None,
    lo: np.ndarray | None = None,
    hi: np.ndarray | None = None,
    max_iters: int = 8,
    huber_delta: float = 0.06,
    fit_nuisance: bool = True,
    damping: float = 1e-4,
    cg_tol: float = 1e-4,
    cg_maxiter: int = 120,
    clip_threshold: float = 0.995,
) -> DelightResult:
    """Fit a regularized 104x104x6 skin material field without dividing by irradiance.

    Deep shadows naturally have zero forward Jacobian (dI/dtheta ~ 0) and receive
    information strictly from spatial smoothness and regional priors, eliminating
    the 1/E blow-up of naive albedo division.
    """
    imgs = np.asarray(images_linear, dtype=np.float64)
    uvs = np.asarray(uv_maps, dtype=np.float64)
    nrms = np.asarray(normals, dtype=np.float64)
    vds = np.asarray(view_dirs, dtype=np.float64)
    if imgs.ndim != 4 or imgs.shape[-1] != 3:
        raise ValueError(f"images_linear must have shape (V, H, W, 3), got {imgs.shape}")
    n_views, h, w, _ = imgs.shape
    if uvs.shape != (n_views, h, w, 2) or nrms.shape != (n_views, h, w, 3) or vds.shape != (n_views, h, w, 3):
        raise ValueError("uv_maps, normals, and view_dirs must match images_linear spatial shape")
    if not lights:
        raise ValueError("at least one StudioLight is required")

    default_prior = np.array([-3.6, -3.9, 0.72, 0.12, 0.48, 0.36], dtype=np.float64)
    default_lo = np.array([-6.5, -6.0, 0.20, 0.00, 0.00, 0.10], dtype=np.float64)
    default_hi = np.array([-0.5, -0.8, 0.98, 1.20, 1.25, 0.90], dtype=np.float64)
    default_pw = np.array([2e-4, 2e-4, 5e-2, 2e-2, 1e-2, 2e-2], dtype=np.float64)
    default_sw = np.array([2e-3, 2e-3, 1.5e-1, 8e-2, 4e-2, 5e-2], dtype=np.float64)

    mu = default_prior if prior_mean is None else np.asarray(prior_mean, dtype=np.float64)
    lo_v = default_lo if lo is None else np.asarray(lo, dtype=np.float64)
    hi_v = default_hi if hi is None else np.asarray(hi, dtype=np.float64)
    pw = default_pw if prior_weights is None else np.asarray(prior_weights, dtype=np.float64)
    sw = default_sw if smooth_weights is None else np.asarray(smooth_weights, dtype=np.float64)

    # Flatten valid unclipped observations across all views.
    if weights is None:
        obs_w = np.ones((n_views, h, w), dtype=np.float64)
    else:
        obs_w = np.clip(np.asarray(weights, dtype=np.float64), 0.0, None)
    unclipped = np.all(np.isfinite(imgs), axis=-1) & (np.max(imgs, axis=-1) < clip_threshold)
    in_box, cell_idx_all, bilerp_all = _bilinear_splat_weights(
        uvs[..., 0], uvs[..., 1], field_dim, field_box
    )
    n_dot_v_all = np.sum(_normalize_rows(nrms) * _normalize_rows(vds), axis=-1)
    valid = unclipped & in_box & (obs_w > 0.0) & (n_dot_v_all > 0.0) & np.all(np.isfinite(nrms), axis=-1)

    view_id_grid = np.broadcast_to(np.arange(n_views, dtype=np.int32)[:, None, None], (n_views, h, w))
    v_ids = view_id_grid[valid]
    y_obs = imgs[valid]
    w_obs = obs_w[valid] * np.clip(n_dot_v_all[valid], 0.0, 1.0)
    n_obs = nrms[valid]
    vd_obs = vds[valid]
    idx4 = cell_idx_all[valid]
    wt4 = bilerp_all[valid]
    vis_obs = None if visibility is None else np.asarray(visibility, dtype=np.float64)[:, valid]

    n_nodes = field_dim * field_dim
    x = np.broadcast_to(mu[None, :], (n_nodes, 6)).copy()
    exposures = np.ones(n_views, dtype=np.float64)
    wb = np.ones((n_views, 3), dtype=np.float64)

    if y_obs.shape[0] == 0:
        alb, _ = chromophores_to_albedo(x[:, 0], x[:, 1], x[:, 2], x[:, 3])
        return DelightResult(
            field=x.reshape(field_dim, field_dim, 6).astype(np.float32),
            lo=lo_v.astype(np.float32),
            hi=hi_v.astype(np.float32),
            field_box=field_box,
            exposures=exposures.astype(np.float32),
            white_balance=wb.astype(np.float32),
            albedo_diagnostic=alb.reshape(field_dim, field_dim, 3).astype(np.float32),
            confidence=np.zeros((field_dim, field_dim), dtype=np.float32),
            initial_loss=0.0,
            final_loss=0.0,
            iterations=0,
        )

    # Sparse interpolation matrix S: (M, n_nodes) mapping nodal values -> obs.
    m = y_obs.shape[0]
    row_rep = np.repeat(np.arange(m, dtype=np.int32), 4)
    interp = coo_matrix(
        (wt4.ravel(), (row_rep, idx4.ravel())),
        shape=(m, n_nodes),
    ).tocsr()
    lap = _build_laplacian_2d(field_dim)

    def _eval_loss(mat_nodes: np.ndarray, exp_v: np.ndarray, wb_v: np.ndarray) -> tuple[float, np.ndarray, np.ndarray, np.ndarray]:
        mat_obs = interp @ mat_nodes
        pred_raw, jac_raw = predict_skin_radiance(mat_obs, n_obs, vd_obs, lights, vis_obs)
        scale = exp_v[v_ids, None] * wb_v[v_ids]
        pred = pred_raw * scale
        res = pred - y_obs
        hw = _huber_weights(res, huber_delta) * w_obs[:, None]
        data_loss = 0.5 * float(np.sum(hw * res * res))
        reg_prior = 0.5 * float(np.sum(pw[None, :] * (mat_nodes - mu[None, :]) ** 2))
        reg_smooth = 0.0
        for c in range(6):
            dc = mat_nodes[:, c]
            reg_smooth += 0.5 * float(sw[c] * (dc @ (lap @ dc)))
        return data_loss + reg_prior + reg_smooth, res, hw, jac_raw * scale[..., None]

    initial_loss, _, _, _ = _eval_loss(x, exposures, wb)
    cur_loss = initial_loss
    history = [cur_loss]
    conf = np.zeros(n_nodes, dtype=np.float64)
    iters_done = 0

    for it in range(max_iters):
        iters_done = it + 1
        loss_val, res, hw, jac = _eval_loss(x, exposures, wb)

        # Accumulate diagonal-block observation sensitivity for confidence map.
        obs_sens = np.sum(hw[..., None] * jac * jac, axis=(1, 2))
        conf = np.asarray(interp.T @ obs_sens, dtype=np.float64)

        # Solve block-coupled normal equations cleanly per-step using matrix-free CG.
        # Variable ordering: (n_nodes, 6) flattened as (6, n_nodes) -> 6 blocks.
        # Compute gradient g = sum_k J^T W res + prior + smooth.
        w_res = hw * res  # (M, 3)
        grad_obs = np.einsum("mck,mc->mk", jac, w_res)  # (M, 6)
        rhs = -(interp.T @ grad_obs)  # (n_nodes, 6)
        rhs -= pw[None, :] * (x - mu[None, :])
        for c in range(6):
            rhs[:, c] -= sw[c] * (lap @ x[:, c])

        # Compute Gauss-Newton J^T W J entries per observation (M, 6, 6).
        # Build symmetric upper-triangle sparse normal matrix for accurate coupled solve.
        jtj = np.einsum("mcj,mc,mck->mjk", jac, hw, jac)  # (M, 6, 6)
        # Lumped nodal approximation (interp^T diag(jtj) interp) is PSD and well-conditioned;
        # use exact block-diagonal for node-coupling + exact off-diagonal channel coupling at each node.
        # More accurately, assemble the full sparse (6*n_nodes, 6*n_nodes) system using row products.
        # Since each node connects to 4 obs weights, assemble (6, 6) nodal blocks via S^T D_jk S.
        # Use diagonal-lumped channel coupling (exact for node-local terms, zero cross-node leak)
        # with CG on the exact (S^T D S + lap) operator: actually exact matrix-vector product
        # for J^T W J is trivial and exact in matrix-free CG!
        w_flat = np.zeros((6 * n_nodes,), dtype=np.float64)
        rhs_flat = rhs.T.ravel()

        def _matvec(vec: np.ndarray) -> np.ndarray:
            v_mat = vec.reshape(6, n_nodes).T  # (n_nodes, 6)
            v_obs = interp @ v_mat  # (M, 6)
            jv = np.einsum("mjk,mk->mj", jtj, v_obs)  # (M, 6)
            out = (interp.T @ jv)  # (n_nodes, 6)
            out += (pw[None, :] + damping) * v_mat
            for c in range(6):
                out[:, c] += sw[c] * (lap @ v_mat[:, c])
            return out.T.ravel()

        # Jacobi preconditioner from diagonal of (interp^T jtj_kk interp + prior + damp + diag(lap)).
        s_sq = interp.power(2)
        diag_list = []
        lap_diag = lap.diagonal()
        for c in range(6):
            dc = np.asarray(s_sq.T @ jtj[:, c, c]).ravel() + pw[c] + damping + sw[c] * lap_diag
            diag_list.append(1.0 / np.maximum(dc, 1e-8))
        precond_diag = np.concatenate(diag_list)
        lin_op = LinearOperator((6 * n_nodes, 6 * n_nodes), matvec=_matvec, dtype=np.float64)
        m_op = LinearOperator((6 * n_nodes, 6 * n_nodes), matvec=lambda z: z * precond_diag, dtype=np.float64)
        delta_flat, _ = cg(lin_op, rhs_flat, x0=w_flat, rtol=cg_tol, maxiter=cg_maxiter, M=m_op)
        step = delta_flat.reshape(6, n_nodes).T

        # Backtracking line search with box clamping.
        accepted = False
        alpha = 1.0
        for _ in range(6):
            cand = np.clip(x + alpha * step, lo_v[None, :], hi_v[None, :])
            cand_loss, _, _, _ = _eval_loss(cand, exposures, wb)
            if math.isfinite(cand_loss) and cand_loss < loss_val:
                x = cand
                cur_loss = cand_loss
                accepted = True
                break
            alpha *= 0.5

        if fit_nuisance and n_views > 1:
            mat_obs = interp @ x
            pred_raw, _ = predict_skin_radiance(mat_obs, n_obs, vd_obs, lights, vis_obs)
            new_exp = exposures.copy()
            new_wb = wb.copy()
            for v in range(n_views):
                sel = v_ids == v
                if not np.any(sel):
                    continue
                pv = pred_raw[sel]
                yv = y_obs[sel]
                wv = w_obs[sel]
                # Bounded per-view white balance & exposure anchored at mean = 1.0.
                num = np.sum(wv[:, None] * pv * yv, axis=0)
                den = np.sum(wv[:, None] * pv * pv, axis=0)
                gain = np.where(den > 1e-6, num / np.maximum(den, 1e-6), 1.0)
                gain = np.clip(gain, 0.5, 2.0)
                e_v = float(np.clip(np.mean(gain), 0.65, 1.50))
                new_exp[v] = e_v
                new_wb[v] = np.clip(gain / e_v, 0.80, 1.25)
            # Re-anchor mean exposure & chromatic balance to remove scale ambiguity.
            new_exp /= max(float(np.mean(new_exp)), 1e-6)
            new_wb /= np.maximum(np.mean(new_wb, axis=0, keepdims=True), 1e-6)
            nuis_loss, _, _, _ = _eval_loss(x, new_exp, new_wb)
            if math.isfinite(nuis_loss) and nuis_loss < cur_loss:
                exposures = new_exp
                wb = new_wb
                cur_loss = nuis_loss
                accepted = True

        history.append(cur_loss)
        if not accepted or (len(history) >= 2 and abs(history[-2] - history[-1]) / max(history[-2], 1e-9) < 1e-4):
            break

    alb, _ = chromophores_to_albedo(x[:, 0], x[:, 1], x[:, 2], x[:, 3])
    return DelightResult(
        field=x.reshape(field_dim, field_dim, 6).astype(np.float32),
        lo=lo_v.astype(np.float32),
        hi=hi_v.astype(np.float32),
        field_box=field_box,
        exposures=exposures.astype(np.float32),
        white_balance=wb.astype(np.float32),
        albedo_diagnostic=alb.reshape(field_dim, field_dim, 3).astype(np.float32),
        confidence=conf.reshape(field_dim, field_dim).astype(np.float32),
        initial_loss=float(initial_loss),
        final_loss=float(cur_loss),
        iterations=iters_done,
        residual_history=history,
    )


def _canonical_orientation_bin(dx: float, dy: float) -> tuple[int, float, float, bool]:
    """Quantize direction to 6-bit half-turn [0, pi). Returns (theta6, qdx, qdy, flipped)."""
    theta = math.atan2(dy, dx)
    flipped = False
    if theta < 0.0:
        theta += math.pi
        flipped = True
    if theta >= math.pi:
        theta -= math.pi
        flipped = not flipped
    t6 = int(round((theta / math.pi) * 64.0)) % 64
    if t6 == 64:
        t6 = 0
        flipped = not flipped
    qt = (t6 / 64.0) * math.pi
    return t6, math.cos(qt), math.sin(qt), flipped


def _eval_crease_basis(
    dx_mm: np.ndarray,
    dy_mm: np.ndarray,
    qdx: float,
    qdy: float,
    sigma_mm: float,
    half_len_mm: float,
    tb_mm: float,
) -> tuple[np.ndarray, np.ndarray, float]:
    """Evaluate unit-amplitude (even, odd) crease basis profiles and scale factor."""
    se = math.sqrt(sigma_mm * sigma_mm + (tb_mm * tb_mm) / 12.0)
    u = (dx_mm * qdx + dy_mm * qdy) / half_len_mm
    v = (-dx_mm * qdy + dy_mm * qdx) / se
    w = np.maximum(0.0, 1.0 - u * u)
    w = w * w
    q = v * v
    e = np.exp(-0.5 * q)
    scale = sigma_mm / se
    b_even = w * scale * (e - 0.5 * np.exp(-0.125 * q))
    b_odd = w * scale * (v * e)
    return b_even, b_odd, se


def _quantize_kab_gains(g_even: float, g_odd: float) -> tuple[int, int, float, float]:
    """Quantize (even, odd) relief amplitude (mm) into Nobody (p, q) codes."""
    mag = math.hypot(g_even, g_odd)
    if mag <= 1e-9:
        return 0, 0, 0.0, 0.0
    p_f = (math.log(mag) - KAB_EXP_LO) / (KAB_EXP_HI - KAB_EXP_LO) * 27.0
    p = int(np.clip(round(p_f), 0, 27))
    phi = math.atan2(g_odd, g_even)
    if phi < 0.0:
        phi += 2.0 * math.pi
    q = int(round((phi / (2.0 * math.pi)) * 24.0)) % 24
    qm = math.exp(KAB_EXP_LO + (p / 27.0) * (KAB_EXP_HI - KAB_EXP_LO))
    qphi = (q / 24.0) * 2.0 * math.pi
    return p, q, qm * math.cos(qphi), qm * math.sin(qphi)


def _renk_effective_gains(p: int, q: int, iv: int, ib: int) -> tuple[float, float]:
    a = ((p - 31) / 31.0) * RENK_GAIN_SCALE
    b = ((q - 31) / 31.0) * RENK_GAIN_SCALE
    w = float(np.clip((abs(8.4 * a + 8.0 * b) - 2.5) / 4.0, 0.0, 1.0))
    k = float(RENK_ATTEN_K[iv])
    if ib > 0 and iv < 2:
        k *= RENK_ATTEN_LONG_MUL
    sr = w + (1.0 - w) * k
    return a * sr, b * sr


def _quantize_renk_gains(g_mel: float, g_blood: float, iv: int, ib: int) -> tuple[int, int, float, float]:
    """Invert Nobody's renk attenuation approximately to select best (p, q) in [0..62]."""
    k = float(RENK_ATTEN_K[iv])
    if ib > 0 and iv < 2:
        k *= RENK_ATTEN_LONG_MUL
    # Try unattenuated (w=1) and attenuated (w=0) inverses, pick closest after forward decode.
    candidates: list[tuple[int, int]] = []
    for scale in (1.0, k):
        a = g_mel / max(scale, 1e-6)
        b = g_blood / max(scale, 1e-6)
        p = int(np.clip(round(31.0 + (a / RENK_GAIN_SCALE) * 31.0), 0, 62))
        q = int(np.clip(round(31.0 + (b / RENK_GAIN_SCALE) * 31.0), 0, 62))
        candidates.append((p, q))
    best_err = float("inf")
    best_pq = (31, 31)
    best_g = (0.0, 0.0)
    for p0, q0 in set(candidates):
        for dp in (-1, 0, 1):
            for dq in (-1, 0, 1):
                p = int(np.clip(p0 + dp, 0, 62))
                q = int(np.clip(q0 + dq, 0, 62))
                eg0, eg1 = _renk_effective_gains(p, q, iv, ib)
                err = (eg0 - g_mel) ** 2 + (eg1 - g_blood) ** 2
                if err < best_err:
                    best_err = err
                    best_pq = (p, q)
                    best_g = (eg0, eg1)
    return best_pq[0], best_pq[1], best_g[0], best_g[1]


def _robust_reduction(res: np.ndarray, cand: np.ndarray, huber_delta: float) -> float:
    """Robust Huber loss reduction when subtracting `cand` from `res`."""
    def _huber(x: np.ndarray) -> np.ndarray:
        a = np.abs(x)
        return np.where(a <= huber_delta, 0.5 * a * a, huber_delta * (a - 0.5 * huber_delta))

    return float(np.sum(_huber(res) - _huber(res - cand)))


def _hessian_2d(img: np.ndarray, pixel_mm: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    gy, gx = np.gradient(img, pixel_mm)
    gxy, gxx = np.gradient(gx, pixel_mm)
    gyy, _ = np.gradient(gy, pixel_mm)
    return gxx, gxy, gyy


def _estimate_ridge_half_length(
    response: np.ndarray,
    iy: int,
    ix: int,
    dx: float,
    dy: float,
    pixel_mm: float,
    peak_val: float,
) -> float:
    """Trace weak-curvature tangent forward/backward until response drops or bends."""
    h, w = response.shape
    thresh = 0.25 * max(abs(peak_val), 1e-6)
    max_steps = int(math.ceil(8.0 / max(pixel_mm, 1e-4)))
    total_len = 0.0
    for sign in (-1.0, 1.0):
        step = 1
        while step <= max_steps:
            nx = int(round(ix + sign * step * dx))
            ny = int(round(iy + sign * step * dy))
            if nx < 0 or nx >= w or ny < 0 or ny >= h:
                break
            val = abs(response[ny, nx])
            if val < thresh:
                break
            total_len += pixel_mm
            step += 1
    return max(0.5 * total_len, float(KAB_HALF_LEN_MM[0]))


def extract_relief_marks(
    residual_height_mm: np.ndarray,
    *,
    val_residual_mm: np.ndarray | None = None,
    valid_mask: np.ndarray | None = None,
    region_map: np.ndarray | None = None,
    chart_mm: float = DEFAULT_CHART_MM,
    max_marks: int = MAX_RELIEF_MARKS,
    max_candidates: int = 24_000,
    min_gain_per_byte: float = 0.0,
    huber_delta: float = 0.05,
    nms_radius_px: int = 3,
    view_support_weight: np.ndarray | None = None,
) -> ExtractedMarks:
    """Extract up to 12,000 oriented even/odd relief creases via multiscale Hessian.

    Ranks every quantized candidate by robust cross-view residual reduction per
    stored byte (6 B/mark), subtracts accepted marks from the working residual,
    and stops once validation gain turns non-positive or ``max_marks`` is reached.
    """
    res_in = np.asarray(residual_height_mm, dtype=np.float64)
    if res_in.ndim != 2:
        raise ValueError(f"residual_height_mm must be 2D (H, W), got {res_in.shape}")
    h, w = res_in.shape
    max_marks = min(int(max_marks), MAX_RELIEF_MARKS)
    pixel_mm = chart_mm / max(h, w)
    mask = np.ones((h, w), dtype=bool) if valid_mask is None else np.asarray(valid_mask, dtype=bool)
    vw = np.ones((h, w), dtype=np.float64) if view_support_weight is None else np.clip(np.asarray(view_support_weight, dtype=np.float64), 0.0, None)
    work = np.where(mask, res_in, 0.0).copy()
    has_val = val_residual_mm is not None
    val_work = None if val_residual_mm is None else np.where(mask, np.asarray(val_residual_mm, dtype=np.float64), 0.0).copy()
    rmap = np.zeros((h, w), dtype=np.int32) if region_map is None else np.asarray(region_map, dtype=np.int32)

    # Candidate discovery on multiscale Gaussian pyramid via Hessian principal curvature.
    candidates: list[tuple[float, int, int, int, float, float]] = []
    for iv, sigma_mm in enumerate(KAB_SIGMA_MM):
        sig_px = max(sigma_mm / pixel_mm, 0.6)
        smoothed = gaussian_filter(work, sigma=sig_px)
        gxx, gxy, gyy = _hessian_2d(smoothed, pixel_mm)
        # Eigenvalues of symmetric 2x2 Hessian: pick largest-magnitude curvature.
        trace = gxx + gyy
        diff = gxx - gyy
        disc = np.sqrt(diff * diff + 4.0 * gxy * gxy)
        lam1 = 0.5 * (trace + disc)
        lam2 = 0.5 * (trace - disc)
        use_l1 = np.abs(lam1) >= np.abs(lam2)
        lam_dom = np.where(use_l1, lam1, lam2)
        strength = np.abs(lam_dom) * (sigma_mm * sigma_mm) * mask * (vw > 0.0)
        # Non-maximum suppression across each scale.
        local_max = maximum_filter(strength, size=2 * nms_radius_px + 1)
        peaks = (strength == local_max) & (strength > 1e-4)
        ys, xs = np.nonzero(peaks)
        if ys.size == 0:
            continue
        order = np.argsort(-strength[ys, xs])[: max_candidates // len(KAB_SIGMA_MM)]
        for k in order:
            iy = int(ys[k])
            ix = int(xs[k])
            # Dominant eigenvector (across ridge/valley); tangent is perpendicular.
            ld = float(lam_dom[iy, ix])
            vx = float(gxy[iy, ix])
            vy = ld - float(gxx[iy, ix])
            if vx * vx + vy * vy < 1e-18:
                vx, vy = 1.0, 0.0
            norm = math.hypot(vx, vy)
            # Tangent (weak curvature direction) is (-vy, vx)/norm.
            tx, ty = -vy / norm, vx / norm
            candidates.append((float(strength[iy, ix]), iy, ix, iv, tx, ty))

    # Sort strongest multiscale candidates first and greedily fit + subtract.
    candidates.sort(key=lambda c: -c[0])
    out_u: list[int] = []
    out_v: list[int] = []
    out_t: list[int] = []
    out_s: list[int] = []
    out_p: list[int] = []
    out_q: list[int] = []
    out_c: list[int] = []
    out_gpb: list[float] = []
    out_reg: list[int] = []
    rejected = 0

    tb_mm = pixel_mm
    for _, iy, ix, iv, tx, ty in candidates:
        if len(out_u) >= max_marks:
            break
        sigma_mm = float(KAB_SIGMA_MM[iv])
        est_l = _estimate_ridge_half_length(work, iy, ix, tx, ty, pixel_mm, work[iy, ix])
        ib = int(np.argmin(np.abs(KAB_HALF_LEN_MM - est_l)))
        half_len_mm = float(KAB_HALF_LEN_MM[ib])

        cx_mm = (ix + 0.5) * chart_mm / w
        cy_mm = (iy + 0.5) * chart_mm / h
        u12 = int(np.clip(round((cx_mm / chart_mm) * 4096.0 - 0.5), 0, 4095))
        v12 = int(np.clip(round((cy_mm / chart_mm) * 4096.0 - 0.5), 0, 4095))
        qcx_mm = ((u12 + 0.5) / 4096.0) * chart_mm
        qcy_mm = ((v12 + 0.5) / 4096.0) * chart_mm

        t6, qdx, qdy, _ = _canonical_orientation_bin(tx, ty)
        se = math.sqrt(sigma_mm * sigma_mm + (tb_mm * tb_mm) / 12.0)
        rad_px = int(math.ceil((half_len_mm + 6.0 * se) / pixel_mm)) + 1
        y0, y1 = max(0, iy - rad_px), min(h, iy + rad_px + 1)
        x0, x1 = max(0, ix - rad_px), min(w, ix + rad_px + 1)
        yy, xx = np.mgrid[y0:y1, x0:x1]
        dx_patch = ((xx + 0.5) * chart_mm / w) - qcx_mm
        dy_patch = ((yy + 0.5) * chart_mm / h) - qcy_mm
        b_even, b_odd, _ = _eval_crease_basis(dx_patch, dy_patch, qdx, qdy, sigma_mm, half_len_mm, tb_mm)

        m_patch = mask[y0:y1, x0:x1] & (np.abs(b_even) + np.abs(b_odd) > 1e-6)
        if not np.any(m_patch):
            rejected += 1
            continue
        pw = vw[y0:y1, x0:x1][m_patch]
        be = b_even[m_patch]
        bo = b_odd[m_patch]
        y_patch = work[y0:y1, x0:x1][m_patch]

        # Weighted 2x2 least squares for (even, odd) amplitudes.
        a00 = float(np.sum(pw * be * be)) + 1e-9
        a01 = float(np.sum(pw * be * bo))
        a11 = float(np.sum(pw * bo * bo)) + 1e-9
        r0 = float(np.sum(pw * be * y_patch))
        r1 = float(np.sum(pw * bo * y_patch))
        det = a00 * a11 - a01 * a01
        if det <= 1e-18:
            rejected += 1
            continue
        g_even = (a11 * r0 - a01 * r1) / det
        g_odd = (-a01 * r0 + a00 * r1) / det

        p, q, qg_even, qg_odd = _quantize_kab_gains(g_even, g_odd)
        cand_patch = qg_even * b_even + qg_odd * b_odd
        gain = _robust_reduction(y_patch, cand_patch[m_patch], huber_delta)
        gain_per_byte = gain / BYTES_PER_MARK
        if gain_per_byte <= min_gain_per_byte:
            rejected += 1
            continue
        if has_val and val_work is not None:
            v_patch = val_work[y0:y1, x0:x1][m_patch]
            v_gain = _robust_reduction(v_patch, cand_patch[m_patch], huber_delta)
            if v_gain <= 0.0:
                rejected += 1
                continue
            val_work[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cand_patch, 0.0)

        work[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cand_patch, 0.0)
        # Class 0 = valley/crease (even < 0), 1 = ridge (even > 0), 2 = asymmetric fold.
        if abs(qg_odd) > abs(qg_even):
            cls_id = 2
        elif qg_even < 0.0:
            cls_id = 0
        else:
            cls_id = 1
        out_u.append(u12)
        out_v.append(v12)
        out_t.append(t6)
        out_s.append((iv << 2) | ib)
        out_p.append(p)
        out_q.append(q)
        out_c.append(cls_id)
        out_gpb.append(gain_per_byte)
        out_reg.append(int(rmap[iy, ix]))

    return ExtractedMarks(
        kind="kab",
        u12=np.asarray(out_u, dtype=np.uint16),
        v12=np.asarray(out_v, dtype=np.uint16),
        theta6=np.asarray(out_t, dtype=np.uint8),
        size4=np.asarray(out_s, dtype=np.uint8),
        g0_6=np.asarray(out_p, dtype=np.uint8),
        g1_6=np.asarray(out_q, dtype=np.uint8),
        cls2=np.asarray(out_c, dtype=np.uint8),
        gain_reduction_per_byte=np.asarray(out_gpb, dtype=np.float32),
        region_ids=np.asarray(out_reg, dtype=np.int32),
        rejected_count=rejected,
    )


def extract_pigment_marks(
    residual_log_mel: np.ndarray,
    residual_log_blood: np.ndarray,
    *,
    val_log_mel: np.ndarray | None = None,
    val_log_blood: np.ndarray | None = None,
    valid_mask: np.ndarray | None = None,
    region_map: np.ndarray | None = None,
    chart_mm: float = DEFAULT_CHART_MM,
    max_marks: int = MAX_PIGMENT_MARKS,
    max_candidates: int = 32_000,
    min_gain_per_byte: float = 0.0,
    huber_delta: float = 0.08,
    nms_radius_px: int = 3,
    view_support_weight: np.ndarray | None = None,
) -> ExtractedMarks:
    """Extract up to 17,196 pigment spots/freckles (DoG) and capillaries (red ridges).

    Class codes: 0 = compact spot/freckle, 1 = elongated capillary, 2 = broad mottle.
    """
    rmel = np.asarray(residual_log_mel, dtype=np.float64)
    rbld = np.asarray(residual_log_blood, dtype=np.float64)
    if rmel.ndim != 2 or rbld.shape != rmel.shape:
        raise ValueError("residual_log_mel and residual_log_blood must be matching 2D arrays")
    h, w = rmel.shape
    max_marks = min(int(max_marks), MAX_PIGMENT_MARKS)
    pixel_mm = chart_mm / max(h, w)
    mask = np.ones((h, w), dtype=bool) if valid_mask is None else np.asarray(valid_mask, dtype=bool)
    vw = np.ones((h, w), dtype=np.float64) if view_support_weight is None else np.clip(np.asarray(view_support_weight, dtype=np.float64), 0.0, None)
    work_m = np.where(mask, rmel, 0.0).copy()
    work_b = np.where(mask, rbld, 0.0).copy()
    has_val = val_log_mel is not None and val_log_blood is not None
    val_m = None if not has_val else np.where(mask, np.asarray(val_log_mel, dtype=np.float64), 0.0).copy()
    val_b = None if not has_val else np.where(mask, np.asarray(val_log_blood, dtype=np.float64), 0.0).copy()
    rmap = np.zeros((h, w), dtype=np.int32) if region_map is None else np.asarray(region_map, dtype=np.int32)

    candidates: list[tuple[float, int, int, int, int, float, float, int]] = []
    # (score, iy, ix, iv, ib, tx, ty, cls_id)
    for iv, sigma_mm in enumerate(RENK_SIGMA_MM):
        sig_px = max(sigma_mm / pixel_mm, 0.55)
        # 1) DoG compact spots across combined melanin/blood energy.
        g_m1 = gaussian_filter(work_m, sigma=sig_px)
        g_m2 = gaussian_filter(work_m, sigma=sig_px * 1.6)
        g_b1 = gaussian_filter(work_b, sigma=sig_px)
        g_b2 = gaussian_filter(work_b, sigma=sig_px * 1.6)
        dog = np.hypot(g_m1 - g_m2, g_b1 - g_b2) * mask * (vw > 0.0)
        local_max = maximum_filter(dog, size=2 * nms_radius_px + 1)
        peaks = (dog == local_max) & (dog > 1e-4)
        ys, xs = np.nonzero(peaks)
        if ys.size > 0:
            cap = max_candidates // (2 * len(RENK_SIGMA_MM))
            order = np.argsort(-dog[ys, xs])[:cap]
            cls_spot = 2 if iv >= 2 else 0
            for k in order:
                candidates.append((float(dog[ys[k], xs[k]]), int(ys[k]), int(xs[k]), iv, 0, 1.0, 0.0, cls_spot))

        # 2) Elongated red-channel capillary ridges (ib=1 or ib=2).
        if iv < 3:
            gxx, gxy, gyy = _hessian_2d(g_b1, pixel_mm)
            trace = gxx + gyy
            diff = gxx - gyy
            disc = np.sqrt(diff * diff + 4.0 * gxy * gxy)
            lam1 = 0.5 * (trace + disc)
            lam2 = 0.5 * (trace - disc)
            use_l1 = np.abs(lam1) >= np.abs(lam2)
            lam_dom = np.where(use_l1, lam1, lam2)
            lam_oth = np.where(use_l1, lam2, lam1)
            aniso = np.clip(1.0 - np.abs(lam_oth) / np.maximum(np.abs(lam_dom), 1e-8), 0.0, 1.0)
            cap_str = (-lam_dom) * (sigma_mm * sigma_mm) * aniso * mask * (vw > 0.0)
            cap_max = maximum_filter(cap_str, size=2 * nms_radius_px + 1)
            c_peaks = (cap_str == cap_max) & (cap_str > 1e-4) & (aniso > 0.45)
            cys, cxs = np.nonzero(c_peaks)
            if cys.size > 0:
                cap = max_candidates // (2 * len(RENK_SIGMA_MM))
                order = np.argsort(-cap_str[cys, cxs])[:cap]
                for k in order:
                    iy = int(cys[k])
                    ix = int(cxs[k])
                    ld = float(lam_dom[iy, ix])
                    vx = float(gxy[iy, ix])
                    vy = ld - float(gxx[iy, ix])
                    norm = math.hypot(vx, vy)
                    tx, ty = (-vy / norm, vx / norm) if norm > 1e-12 else (1.0, 0.0)
                    est_l = _estimate_ridge_half_length(g_b1, iy, ix, tx, ty, pixel_mm, g_b1[iy, ix])
                    ib = 2 if est_l > sigma_mm * 9.0 else 1
                    candidates.append((float(cap_str[iy, ix]), iy, ix, iv, ib, tx, ty, 1))

    candidates.sort(key=lambda c: -c[0])
    out_u: list[int] = []
    out_v: list[int] = []
    out_t: list[int] = []
    out_s: list[int] = []
    out_p: list[int] = []
    out_q: list[int] = []
    out_c: list[int] = []
    out_gpb: list[float] = []
    out_reg: list[int] = []
    rejected = 0

    tb_mm = pixel_mm
    for _, iy, ix, iv, ib, tx, ty, cls_id in candidates:
        if len(out_u) >= max_marks:
            break
        sigma_mm = float(RENK_SIGMA_MM[iv])
        half_len_mm = max(sigma_mm * float(RENK_LEN_RATIO[ib]), sigma_mm * 2.0)

        cx_mm = (ix + 0.5) * chart_mm / w
        cy_mm = (iy + 0.5) * chart_mm / h
        u12 = int(np.clip(round((cx_mm / chart_mm) * 4096.0 - 0.5), 0, 4095))
        v12 = int(np.clip(round((cy_mm / chart_mm) * 4096.0 - 0.5), 0, 4095))
        qcx_mm = ((u12 + 0.5) / 4096.0) * chart_mm
        qcy_mm = ((v12 + 0.5) / 4096.0) * chart_mm

        t6, qdx, qdy, _ = _canonical_orientation_bin(tx, ty)
        se = math.sqrt(sigma_mm * sigma_mm + (tb_mm * tb_mm) / 12.0)
        rad_px = int(math.ceil((half_len_mm + 6.0 * se) / pixel_mm)) + 1
        y0, y1 = max(0, iy - rad_px), min(h, iy + rad_px + 1)
        x0, x1 = max(0, ix - rad_px), min(w, ix + rad_px + 1)
        yy, xx = np.mgrid[y0:y1, x0:x1]
        dx_patch = ((xx + 0.5) * chart_mm / w) - qcx_mm
        dy_patch = ((yy + 0.5) * chart_mm / h) - qcy_mm
        u_loc = (dx_patch * qdx + dy_patch * qdy) / half_len_mm
        v_loc = (-dx_patch * qdy + dy_patch * qdx) / se
        win = np.maximum(0.0, 1.0 - u_loc * u_loc)
        win = win * win
        basis = win * np.exp(-0.5 * v_loc * v_loc) * (sigma_mm / se)

        m_patch = mask[y0:y1, x0:x1] & (basis > 1e-6)
        if not np.any(m_patch):
            rejected += 1
            continue
        pw = vw[y0:y1, x0:x1][m_patch]
        bp = basis[m_patch]
        denom = float(np.sum(pw * bp * bp)) + 1e-9
        ym = work_m[y0:y1, x0:x1][m_patch]
        yb = work_b[y0:y1, x0:x1][m_patch]
        gm = float(np.sum(pw * bp * ym)) / denom
        gb = float(np.sum(pw * bp * yb)) / denom

        p, q, qgm, qgb = _quantize_renk_gains(gm, gb, iv, ib)
        if abs(qgm) + abs(qgb) < 1e-7:
            rejected += 1
            continue
        cm = qgm * basis
        cb = qgb * basis
        gain = _robust_reduction(ym, cm[m_patch], huber_delta) + _robust_reduction(yb, cb[m_patch], huber_delta)
        gain_per_byte = gain / BYTES_PER_MARK
        if gain_per_byte <= min_gain_per_byte:
            rejected += 1
            continue
        if has_val and val_m is not None and val_b is not None:
            vm = val_m[y0:y1, x0:x1][m_patch]
            vb = val_b[y0:y1, x0:x1][m_patch]
            v_gain = _robust_reduction(vm, cm[m_patch], huber_delta) + _robust_reduction(vb, cb[m_patch], huber_delta)
            if v_gain <= 0.0:
                rejected += 1
                continue
            val_m[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cm, 0.0)
            val_b[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cb, 0.0)

        work_m[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cm, 0.0)
        work_b[y0:y1, x0:x1] -= np.where(mask[y0:y1, x0:x1], cb, 0.0)
        out_u.append(u12)
        out_v.append(v12)
        out_t.append(t6)
        out_s.append((iv << 2) | ib)
        out_p.append(p)
        out_q.append(q)
        out_c.append(cls_id)
        out_gpb.append(gain_per_byte)
        out_reg.append(int(rmap[iy, ix]))

    return ExtractedMarks(
        kind="renk",
        u12=np.asarray(out_u, dtype=np.uint16),
        v12=np.asarray(out_v, dtype=np.uint16),
        theta6=np.asarray(out_t, dtype=np.uint8),
        size4=np.asarray(out_s, dtype=np.uint8),
        g0_6=np.asarray(out_p, dtype=np.uint8),
        g1_6=np.asarray(out_q, dtype=np.uint8),
        cls2=np.asarray(out_c, dtype=np.uint8),
        gain_reduction_per_byte=np.asarray(out_gpb, dtype=np.float32),
        region_ids=np.asarray(out_reg, dtype=np.int32),
        rejected_count=rejected,
    )


def region_shuffle_marks(
    marks: ExtractedMarks | dict[str, np.ndarray],
    *,
    seed: int = 0,
    patch_size_mm: float = 20.0,
    chart_mm: float = DEFAULT_CHART_MM,
    region_ids: np.ndarray | None = None,
    stratify_by_size: bool = False,
) -> ExtractedMarks | dict[str, np.ndarray]:
    """Astra #5 falsification control: shuffle mark positions & orientations inside patches.

    Strictly preserves:
    - total mark count
    - per-patch / per-region mark count and power
    - exact size pair distribution (sigma, L)
    - exact gain code distributions (g0, g1) and class labels

    Permutes (u12, v12) across marks within each comparable patch and draws fresh
    uniform 6-bit half-turn orientations ``theta6 in [0..63]``.
    """
    is_dataclass = isinstance(marks, ExtractedMarks)
    if is_dataclass:
        u12 = marks.u12.copy()
        v12 = marks.v12.copy()
        t6 = marks.theta6.copy()
        s4 = marks.size4.copy()
        g0 = marks.g0_6.copy()
        g1 = marks.g1_6.copy()
        c2 = marks.cls2.copy()
        r_ids = marks.region_ids if region_ids is None else np.asarray(region_ids, dtype=np.int32)
    else:
        u12 = np.asarray(marks["u12"], dtype=np.uint16).copy()
        v12 = np.asarray(marks["v12"], dtype=np.uint16).copy()
        t6 = np.asarray(marks["theta6"], dtype=np.uint8).copy()
        s4 = np.asarray(marks["size4"], dtype=np.uint8).copy()
        g0 = np.asarray(marks["g0_6"], dtype=np.uint8).copy()
        g1 = np.asarray(marks["g1_6"], dtype=np.uint8).copy()
        c2 = np.asarray(marks["cls2"], dtype=np.uint8).copy()
        r_ids = np.zeros_like(u12, dtype=np.int32) if region_ids is None else np.asarray(region_ids, dtype=np.int32)

    n = u12.shape[0]
    if n == 0:
        return marks
    rng = np.random.default_rng(seed)

    cx_mm = ((u12.astype(np.float64) + 0.5) / 4096.0) * chart_mm
    cy_mm = ((v12.astype(np.float64) + 0.5) / 4096.0) * chart_mm
    px = np.floor(cx_mm / max(patch_size_mm, 1e-6)).astype(np.int64)
    py = np.floor(cy_mm / max(patch_size_mm, 1e-6)).astype(np.int64)

    buckets: dict[tuple[int, int, int, int], list[int]] = {}
    for i in range(n):
        key = (int(r_ids[i]), int(px[i]), int(py[i]), int(s4[i]) if stratify_by_size else -1)
        buckets.setdefault(key, []).append(i)

    new_u = u12.copy()
    new_v = v12.copy()
    new_t = t6.copy()
    for indices in buckets.values():
        idx_arr = np.asarray(indices, dtype=np.int64)
        if idx_arr.size > 1:
            perm = rng.permutation(idx_arr.size)
            new_u[idx_arr] = u12[idx_arr[perm]]
            new_v[idx_arr] = v12[idx_arr[perm]]
        # Randomize orientation uniformly over [0..63] half-turns.
        new_t[idx_arr] = rng.integers(0, 64, size=idx_arr.size, dtype=np.uint8)

    if is_dataclass:
        return ExtractedMarks(
            kind=marks.kind,
            u12=new_u,
            v12=new_v,
            theta6=new_t,
            size4=s4,
            g0_6=g0,
            g1_6=g1,
            cls2=c2,
            gain_reduction_per_byte=marks.gain_reduction_per_byte.copy(),
            region_ids=r_ids.copy(),
            rejected_count=marks.rejected_count,
        )
    return {
        "u12": new_u,
        "v12": new_v,
        "theta6": new_t,
        "size4": s4,
        "g0_6": g0,
        "g1_6": g1,
        "cls2": c2,
    }


def region_shuffle_field(
    field_grid: np.ndarray,
    *,
    seed: int = 0,
    patch_cells: int = 8,
) -> np.ndarray:
    """Astra #5 companion control: permute patches of the low-frequency 104x104 field."""
    arr = np.asarray(field_grid).copy()
    h, w = arr.shape[:2]
    rng = np.random.default_rng(seed)
    for y0 in range(0, h, patch_cells):
        y1 = min(h, y0 + patch_cells)
        for x0 in range(0, w, patch_cells):
            x1 = min(w, x0 + patch_cells)
            block = arr[y0:y1, x0:x1].reshape(-1, *arr.shape[2:])
            perm = rng.permutation(block.shape[0])
            arr[y0:y1, x0:x1] = block[perm].reshape(y1 - y0, x1 - x0, *arr.shape[2:])
    return arr


def _cli() -> None:
    parser = argparse.ArgumentParser(description="Loft PhotoSkin++ inverse-lighting delighter & mark extractor")
    parser.add_argument("--input-npz", required=True, help="NPZ with images_linear, uv_maps, normals, view_dirs, lights_json")
    parser.add_argument("--out-npz", required=True, help="Output NPZ path for fitted 104x104x6 field and marks")
    parser.add_argument("--field-dim", type=int, default=DEFAULT_FIELD_DIM)
    parser.add_argument("--max-iters", type=int, default=8)
    args = parser.parse_args()

    data = np.load(args.input_npz, allow_pickle=False)
    lights_raw = json.loads(str(data["lights_json"]))
    lights = [
        StudioLight(
            direction=np.asarray(lt["direction"], dtype=np.float64),
            radiance=np.asarray(lt["radiance"], dtype=np.float64),
            angular_radius=float(lt.get("angular_radius", 0.08)),
        )
        for lt in lights_raw
    ]
    result = fit_skin_material_field(
        data["images_linear"],
        data["uv_maps"],
        data["normals"],
        data["view_dirs"],
        lights,
        weights=data["weights"] if "weights" in data else None,
        visibility=data["visibility"] if "visibility" in data else None,
        field_dim=args.field_dim,
        max_iters=args.max_iters,
    )
    out_dict: dict[str, Any] = {
        "field": result.field,
        "field_lo": result.lo,
        "field_hi": result.hi,
        "field_box": np.asarray(result.field_box, dtype=np.float32),
        "exposures": result.exposures,
        "white_balance": result.white_balance,
        "albedo_diagnostic": result.albedo_diagnostic,
        "confidence": result.confidence,
    }
    if "residual_height_mm" in data:
        rel = extract_relief_marks(data["residual_height_mm"])
        for k, v in rel.to_dict().items():
            out_dict[f"relief_{k}"] = v
    if "residual_log_mel" in data and "residual_log_blood" in data:
        pig = extract_pigment_marks(data["residual_log_mel"], data["residual_log_blood"])
        for k, v in pig.to_dict().items():
            out_dict[f"pigment_{k}"] = v
    Path(args.out_npz).parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(args.out_npz, **out_dict)


if __name__ == "__main__":
    _cli()
