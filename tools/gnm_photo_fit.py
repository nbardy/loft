#!/usr/bin/env python3
"""GNM Head v4 Photo/Folder/Video Fitting, Multi-Actor Cosine Clustering & Population Sampler.

Clean CLI & library wrapping `out/character-weights/gnm-v4-lite/` for Loft:
  - `fit`:        Photo, folder of photos, or video -> GNM v4 253 identity + 383 expression +
                  4x3x3 joint rotations + camera translation (.npz + JSON summary).
  - `cluster`:    Lurtz-style multi-actor cosine-cluster filter on any fitted .npz (separates
                  primary hero actor from cutaways/outliers, computes robust quality-weighted
                  identity centroid, and extracts neutral/peak/diverse expression keyframes).
  - `sample`:     Multi-photo subgroup centroid & regularized SVD/Ledoit-Wolf covariance sampler
                  generating N distinct, anatomically bounded, PCA-editable humans!
  - `population`: End-to-end pipeline: photo folder / video -> fit -> cosine-cluster -> sample N.

Pure NumPy/SciPy is sufficient for `cluster` and `sample` on existing .npz files.
Image/video ONNX inference (`fit`, `population`) lazily imports `cv2` and `onnxruntime`
(e.g. via `uv run --offline --with numpy --with scipy --with opencv-python-headless --with onnxruntime`).
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np


IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".bmp", ".webp", ".tif", ".tiff"}
VIDEO_EXTS = {".mp4", ".mov", ".mkv", ".avi", ".webm", ".m4v"}


# ---------------------------------------------------------------------------
# Path Resolution & Safe Math Helpers
# ---------------------------------------------------------------------------

def resolve_default_asset(rel_path: str) -> Path:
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


def _l2_normalize_rows(x: np.ndarray, eps: float = 1e-12) -> Tuple[np.ndarray, np.ndarray]:
    x64 = np.asarray(x, dtype=np.float64)
    norms = np.linalg.norm(x64, axis=1)
    safe = np.maximum(norms, eps)
    return x64 / safe[:, None], norms


def _cosine_matrix(u: np.ndarray, v: Optional[np.ndarray] = None) -> np.ndarray:
    """Float64 cosine similarity matrix via einsum (avoids Apple Accelerate float32 BLAS warnings)."""
    b = u if v is None else v
    return np.clip(np.einsum("ik,jk->ij", u, b), -1.0, 1.0)


# ---------------------------------------------------------------------------
# 1. GNM-v4-Lite ONNX Photo / Folder / Video Fitter (Lazy cv2 / onnxruntime)
# ---------------------------------------------------------------------------

class GnmLitePhotoFitter:
    """Clean wrapper around `out/character-weights/gnm-v4-lite/` ONNX estimator + refiner."""

    def __init__(
        self,
        weights_dir: Optional[Path] = None,
        refine: bool = True,
        threads: int = 4,
    ) -> None:
        self.weights_dir = (
            Path(weights_dir)
            if weights_dir is not None
            else resolve_default_asset("out/character-weights/gnm-v4-lite")
        )
        if not (self.weights_dir / "predict.py").is_file():
            raise FileNotFoundError(f"gnm-v4-lite predict.py not found under {self.weights_dir}")

        try:
            import cv2  # noqa: F401
            import onnxruntime  # noqa: F401
        except ImportError as exc:
            raise RuntimeError(
                "Image/video ONNX fitting requires `opencv-python-headless` and `onnxruntime`. "
                "Run with `uv run --offline --with numpy --with scipy "
                "--with opencv-python-headless --with onnxruntime python tools/gnm_photo_fit.py ...`"
            ) from exc

        # Load predict.py cleanly with weights_dir on sys.path for its sibling `refine.py`
        wdir_str = str(self.weights_dir)
        inserted = False
        if wdir_str not in sys.path:
            sys.path.insert(0, wdir_str)
            inserted = True
        try:
            spec = importlib.util.spec_from_file_location(
                "_gnm_v4_lite_predict", self.weights_dir / "predict.py"
            )
            assert spec is not None and spec.loader is not None
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
        finally:
            if inserted and sys.path and sys.path[0] == wdir_str:
                sys.path.pop(0)

        self._predict_mod = mod
        self._estimator = mod.Estimator(refine=refine, threads=threads)

    def reset(self) -> None:
        self._estimator.reset()

    def fit_bgr(self, bgr: np.ndarray, fov: float = 60.0, reset: bool = True) -> Optional[Dict[str, np.ndarray]]:
        if reset:
            self._estimator.reset()
        h, w = bgr.shape[:2]
        cam = self._predict_mod.camera_matrix(w, h, fov)
        res = self._estimator(bgr, cam)
        if res is None:
            return None
        sigma = np.asarray(res["sigma"], dtype=np.float32)
        return {
            "identity.coefficients": np.asarray(res["identity.coefficients"], dtype=np.float32),
            "expression.coefficients": np.asarray(res["expression.coefficients"], dtype=np.float32),
            "rotations.rotmats": np.asarray(res["rotations.rotmats"], dtype=np.float32),
            "translation.camera": np.asarray(res["translation.camera"], dtype=np.float32),
            "points": np.asarray(res["points"], dtype=np.float32),
            "sigma": sigma,
            "sigma_median": np.float64(np.median(sigma)),
            "camera_to_image": np.asarray(res["camera_to_image"], dtype=np.float32),
        }

    def fit_source(
        self,
        source: Path,
        fov: float = 60.0,
        stride: int = 1,
        target_fps: Optional[float] = None,
        max_frames: Optional[int] = None,
        video_mode: str = "multi-actor",
        recursive: bool = False,
    ) -> Dict[str, np.ndarray]:
        import cv2

        source = Path(source)
        rows: List[Dict[str, np.ndarray]] = []
        frame_indices: List[int] = []
        timestamps_s: List[float] = []
        source_names: List[str] = []

        if source.is_dir():
            pattern = "**/*" if recursive else "*"
            files = sorted(
                p for p in source.glob(pattern) if p.is_file() and p.suffix.lower() in IMAGE_EXTS
            )
            if not files:
                raise FileNotFoundError(f"No image files found in directory {source}")
            for idx, img_path in enumerate(files):
                if max_frames is not None and len(rows) >= max_frames:
                    break
                data = np.fromfile(img_path, dtype=np.uint8)
                bgr = cv2.imdecode(data, cv2.IMREAD_COLOR)
                if bgr is None:
                    continue
                res = self.fit_bgr(bgr, fov=fov, reset=True)
                if res is None:
                    continue
                rows.append(res)
                frame_indices.append(idx)
                timestamps_s.append(float(idx))
                source_names.append(str(img_path.relative_to(source)))
        elif source.is_file() and source.suffix.lower() in IMAGE_EXTS:
            data = np.fromfile(source, dtype=np.uint8)
            bgr = cv2.imdecode(data, cv2.IMREAD_COLOR)
            if bgr is None:
                raise RuntimeError(f"Cannot decode image {source}")
            res = self.fit_bgr(bgr, fov=fov, reset=True)
            if res is not None:
                rows.append(res)
                frame_indices.append(0)
                timestamps_s.append(0.0)
                source_names.append(source.name)
        elif source.is_file():
            cap = cv2.VideoCapture(str(source))
            if not cap.isOpened():
                raise RuntimeError(f"Cannot open video {source}")
            fps = float(cap.get(cv2.CAP_PROP_FPS) or 30.0)
            eff_stride = max(1, int(stride))
            if target_fps is not None and target_fps > 0.0 and fps > 0.0:
                eff_stride = max(1, int(round(fps / target_fps)))
            per_frame_reset = video_mode == "multi-actor"
            self.reset()
            f_idx = 0
            try:
                while True:
                    ok, bgr = cap.read()
                    if not ok:
                        break
                    if f_idx % eff_stride == 0:
                        res = self.fit_bgr(bgr, fov=fov, reset=per_frame_reset)
                        if res is not None:
                            rows.append(res)
                            frame_indices.append(f_idx)
                            timestamps_s.append(f_idx / max(fps, 1e-3))
                            source_names.append(f"{source.name}#{f_idx}")
                            if max_frames is not None and len(rows) >= max_frames:
                                break
                    f_idx += 1
            finally:
                cap.release()
        else:
            raise FileNotFoundError(f"Source not found: {source}")

        if not rows:
            raise RuntimeError(f"No usable faces detected in {source}")

        ids = np.stack([r["identity.coefficients"] for r in rows]).astype(np.float32)
        exprs = np.stack([r["expression.coefficients"] for r in rows]).astype(np.float32)
        rots = np.stack([r["rotations.rotmats"] for r in rows]).astype(np.float32)
        trans = np.stack([r["translation.camera"] for r in rows]).astype(np.float32)
        sigmas = np.array([float(r["sigma_median"]) for r in rows], dtype=np.float64)
        return {
            "identity.coefficients": ids,
            "expression.coefficients": exprs,
            "rotations.rotmats": rots,
            "translation.camera": trans,
            "ids": ids,
            "exprs": exprs,
            "sigmas": sigmas,
            "sigma_median": sigmas,
            "frame_index": np.asarray(frame_indices, dtype=np.int32),
            "times": np.asarray(timestamps_s, dtype=np.float64),
            "source_name": np.asarray(source_names),
        }


# ---------------------------------------------------------------------------
# NPZ Compatibility Loader (GMR, gmr_lurtz_full_video, gmr_movie_fits, custom)
# ---------------------------------------------------------------------------

def load_fits_npz(path: Path) -> Dict[str, Optional[np.ndarray]]:
    """Load identity/expression/rotation/sigma arrays from any Loft/GMR fit .npz."""
    with np.load(path, allow_pickle=True) as d:
        keys = set(d.files)
        if "identity.coefficients" in keys:
            ids = d["identity.coefficients"].astype(np.float32)
        elif "ids" in keys:
            ids = d["ids"].astype(np.float32)
        elif "identities" in keys:
            ids = d["identities"].astype(np.float32)
        elif "lurtz_all_ids" in keys:
            ids = d["lurtz_all_ids"].astype(np.float32)
        else:
            # Collect any 253-dim 1D vectors (e.g., gmr_movie_fits.npz archetype dict)
            vecs = [d[k].astype(np.float32) for k in sorted(d.files) if d[k].shape == (253,)]
            if not vecs:
                raise KeyError(f"No 253-dim identity arrays found in {path} (keys={sorted(keys)})")
            ids = np.stack(vecs)

        if ids.ndim == 1:
            ids = ids[None, :]

        exprs = None
        for k in ("expression.coefficients", "exprs", "expressions", "lurtz_all_exprs"):
            if k in keys:
                exprs = d[k].astype(np.float32)
                if exprs.ndim == 1:
                    exprs = exprs[None, :]
                break

        rots = d["rotations.rotmats"].astype(np.float32) if "rotations.rotmats" in keys else None
        trans = d["translation.camera"].astype(np.float32) if "translation.camera" in keys else None

        sigmas = None
        for k in ("sigma_median", "sigmas"):
            if k in keys:
                sigmas = d[k].astype(np.float64)
                break
        if sigmas is None and "sigma" in keys:
            s_raw = d["sigma"]
            sigmas = np.median(s_raw, axis=1).astype(np.float64) if s_raw.ndim == 2 else s_raw.astype(np.float64)

        times = d["times"].astype(np.float64) if "times" in keys else None
        names = d["source_name"] if "source_name" in keys else None

    return {
        "ids": ids,
        "exprs": exprs,
        "rots": rots,
        "trans": trans,
        "sigmas": sigmas,
        "times": times,
        "names": names,
    }


# ---------------------------------------------------------------------------
# 2. Lurtz-Style Multi-Actor Cosine-Cluster Filter
# ---------------------------------------------------------------------------

@dataclass
class ActorCluster:
    cluster_id: int
    member_indices: np.ndarray     # indices into original input array
    centroid_id: np.ndarray        # (253,) robust quality-weighted identity centroid
    mean_cos: float
    min_cos: float
    median_sigma: float
    best_frame_idx: int            # highest cos / lowest sigma representative
    neutral_frame_idx: Optional[int]
    peak_expr_frame_idx: Optional[int]
    keyframe_indices: np.ndarray


def _select_farthest_keyframes(exprs: np.ndarray, indices: np.ndarray, max_k: int = 8) -> np.ndarray:
    """Pick up to max_k maximally diverse expression keyframes within a cluster."""
    if len(indices) == 0:
        return np.empty(0, dtype=np.int32)
    e = exprs[indices].astype(np.float64)
    k = min(max_k, len(indices))
    norms = np.linalg.norm(e, axis=1)
    # Start with neutral-most frame (min ||expr||), then peak expression, then farthest-point
    chosen = [int(np.argmin(norms))]
    if k >= 2:
        peak = int(np.argmax(norms))
        if peak != chosen[0]:
            chosen.append(peak)
    while len(chosen) < k:
        c_mat = e[chosen]
        diff = e[:, None, :] - c_mat[None, :, :]
        min_d = np.linalg.norm(diff, axis=2).min(axis=1)
        min_d[chosen] = -1.0
        nxt = int(np.argmax(min_d))
        if min_d[nxt] <= 1e-8:
            break
        chosen.append(nxt)
    return indices[np.asarray(chosen, dtype=np.int32)]


def cosine_cluster_identities(
    ids: np.ndarray,
    exprs: Optional[np.ndarray] = None,
    sigmas: Optional[np.ndarray] = None,
    cos_threshold: float = 0.88,
    max_sigma: float = 0.015,
    min_cluster_size: int = 2,
    anchor_id: Optional[np.ndarray] = None,
    trim_fraction: float = 0.10,
    max_keyframes: int = 8,
) -> Dict[str, object]:
    """Lurtz-style multi-actor cosine-cluster filter in 253D GNM identity space.

    Separates actors in multi-actor videos or noisy photo dumps:
      - Gates out high-uncertainty frames (`sigma > max_sigma`) and zero/NaN rows.
      - Weights frames by inverse landmark variance `1 / (sigma^2 + 1e-6)`.
      - Greedily extracts highest quality-weighted density clusters with cosine >= threshold
        (or anchors Cluster 0 to `anchor_id` when supplied), refines each cluster centroid
        iteratively, and computes a trimmed robust 253D identity centroid.
    """
    ids64 = np.asarray(ids, dtype=np.float64)
    n = len(ids64)
    if n == 0:
        raise ValueError("Cannot cluster empty identity array")

    unit_ids, norms = _l2_normalize_rows(ids64)
    sig = np.full(n, 0.006, dtype=np.float64) if sigmas is None else np.asarray(sigmas, dtype=np.float64)
    valid = np.isfinite(ids64).all(axis=1) & (norms > 1e-4) & np.isfinite(sig) & (sig <= max_sigma)
    weights = np.where(valid, 1.0 / (sig * sig + 1e-6), 0.0)

    sim_all = _cosine_matrix(unit_ids)
    unassigned = valid.copy()
    cluster_ids = np.full(n, -1, dtype=np.int32)
    clusters: List[ActorCluster] = []

    def finalize_cluster(cid: int, member_mask: np.ndarray) -> ActorCluster:
        idx = np.flatnonzero(member_mask)
        w = weights[idx]
        # Compute trimmed robust centroid (drop worst cosine tail inside cluster)
        u_sub = unit_ids[idx]
        c_dir = np.einsum("i,ij->j", w, u_sub)
        c_dir /= max(np.linalg.norm(c_dir), 1e-12)
        cos_c = np.einsum("ij,j->i", u_sub, c_dir)
        keep_n = max(1, int(round(len(idx) * (1.0 - np.clip(trim_fraction, 0.0, 0.45)))))
        top_local = np.argsort(cos_c)[-keep_n:]
        w_keep = w[top_local]
        w_keep /= max(w_keep.sum(), 1e-12)
        centroid = np.einsum("i,ij->j", w_keep, ids64[idx[top_local]])
        c_unit = centroid / max(np.linalg.norm(centroid), 1e-12)
        cos_final = np.einsum("ij,j->i", u_sub, c_unit)

        # Best frame combines high cosine similarity with low landmark sigma
        best_score = cos_final - 4.0 * sig[idx]
        best_frame = int(idx[int(np.argmax(best_score))])

        neutral_idx = None
        peak_idx = None
        kf_idx = np.empty(0, dtype=np.int32)
        if exprs is not None and len(exprs) == n:
            e_norms = np.linalg.norm(exprs[idx].astype(np.float64), axis=1)
            neutral_idx = int(idx[int(np.argmin(e_norms))])
            peak_idx = int(idx[int(np.argmax(e_norms))])
            kf_idx = _select_farthest_keyframes(exprs, idx, max_k=max_keyframes)

        return ActorCluster(
            cluster_id=cid,
            member_indices=idx.astype(np.int32),
            centroid_id=centroid.astype(np.float32),
            mean_cos=float(cos_final.mean()),
            min_cos=float(cos_final.min()),
            median_sigma=float(np.median(sig[idx])),
            best_frame_idx=best_frame,
            neutral_frame_idx=neutral_idx,
            peak_expr_frame_idx=peak_idx,
            keyframe_indices=kf_idx,
        )

    # Optional anchored primary actor cluster
    if anchor_id is not None:
        a = np.asarray(anchor_id, dtype=np.float64).ravel()
        a_unit = a / max(np.linalg.norm(a), 1e-12)
        cos_a = np.einsum("ij,j->i", unit_ids, a_unit)
        mem = unassigned & (cos_a >= cos_threshold)
        if int(mem.sum()) >= 1:
            c0 = finalize_cluster(0, mem)
            clusters.append(c0)
            cluster_ids[mem] = 0
            unassigned[mem] = False

    # Unsupervised quality-weighted density-medoid extraction for remaining frames
    while int(unassigned.sum()) >= min_cluster_size:
        u_idx = np.flatnonzero(unassigned)
        sub_sim = sim_all[np.ix_(u_idx, u_idx)]
        sub_w = weights[u_idx]
        # Weighted neighbor support for every candidate medoid
        support = np.einsum("ij,j->i", (sub_sim >= cos_threshold).astype(np.float64), sub_w)
        counts = (sub_sim >= cos_threshold).sum(axis=1)
        if int(counts.max()) < min_cluster_size:
            break
        seed_local = int(np.argmax(support))
        mem_local = sub_sim[seed_local] >= cos_threshold

        # Iterative weighted centroid re-centering (3 passes)
        for _ in range(3):
            c_vec = np.einsum("i,ij->j", sub_w[mem_local], unit_ids[u_idx[mem_local]])
            c_vec /= max(np.linalg.norm(c_vec), 1e-12)
            cos_to_c = np.einsum("ij,j->i", unit_ids[u_idx], c_vec)
            new_mem = cos_to_c >= cos_threshold
            if int(new_mem.sum()) >= min_cluster_size:
                mem_local = new_mem

        if int(mem_local.sum()) < min_cluster_size:
            break

        mem_global = np.zeros(n, dtype=bool)
        mem_global[u_idx[mem_local]] = True
        cid = len(clusters)
        clusters.append(finalize_cluster(cid, mem_global))
        cluster_ids[mem_global] = cid
        unassigned[mem_global] = False

    # Fallback if threshold was too strict and no cluster formed
    if not clusters and valid.any():
        clusters.append(finalize_cluster(0, valid))
        cluster_ids[valid] = 0

    # Sort unsupervised clusters by total quality-weighted support (keep anchor first if used)
    if anchor_id is None and len(clusters) > 1:
        clusters.sort(key=lambda c: float(weights[c.member_indices].sum()), reverse=True)
        cluster_ids[:] = -1
        for new_cid, cl in enumerate(clusters):
            cl.cluster_id = new_cid
            cluster_ids[cl.member_indices] = new_cid

    primary = clusters[0]
    p_unit = primary.centroid_id.astype(np.float64)
    p_unit /= max(np.linalg.norm(p_unit), 1e-12)
    cos_to_primary = np.einsum("ij,j->i", unit_ids, p_unit).astype(np.float32)

    return {
        "clusters": clusters,
        "cluster_ids": cluster_ids,
        "primary": primary,
        "cos_to_primary": cos_to_primary,
        "valid_count": int(valid.sum()),
        "total_count": n,
        "outlier_count": int((cluster_ids < 0).sum()),
    }


# ---------------------------------------------------------------------------
# 3. Multi-Photo Subgroup Centroid / Covariance Sampler (N Distinct Humans)
# ---------------------------------------------------------------------------

@dataclass
class SubgroupModel:
    centroid: np.ndarray        # (253,) float64 subgroup identity centroid
    pca_basis: np.ndarray       # (r, 253) float64 orthonormal empirical principal axes
    pca_std: np.ndarray         # (r,) float64 empirical principal standard deviations
    iso_std: float              # isotropic orthogonal shrinkage std
    shrinkage: float            # shrinkage weight in [0, 1]
    n_source: int
    expr_mean: Optional[np.ndarray]
    expr_basis: Optional[np.ndarray]
    expr_std: Optional[np.ndarray]


def fit_subgroup_model(
    identities: np.ndarray,
    expressions: Optional[np.ndarray] = None,
    weights: Optional[np.ndarray] = None,
    shrinkage: float = 0.15,
    prior_std: float = 0.65,
) -> SubgroupModel:
    """Fit a regularized centroid + low-rank SVD + isotropic shrinkage covariance model
    on K >= 1 fitted subgroup identity vectors (K, 253)."""
    x = np.asarray(identities, dtype=np.float64)
    if x.ndim == 1:
        x = x[None, :]
    k, dim = x.shape
    if k < 1 or dim != 253:
        raise ValueError(f"Expected (K>=1, 253) identities, got {x.shape}")

    if weights is None:
        w = np.full(k, 1.0 / k, dtype=np.float64)
    else:
        w = np.asarray(weights, dtype=np.float64)
        w = np.maximum(w, 0.0)
        w /= max(w.sum(), 1e-12)

    centroid = np.einsum("i,ij->j", w, x)
    alpha = float(np.clip(shrinkage, 0.0, 1.0))

    if k >= 2:
        xc = x - centroid[None, :]
        # Weighted centered matrix for exact thin SVD
        xw = xc * np.sqrt(w)[:, None]
        _, s, vt = np.linalg.svd(xw, full_matrices=False)
        # Unbiased scaling factor for weighted covariance
        denom = max(1.0 - float(np.sum(w * w)), 1.0 / max(k, 2))
        stds = s / np.sqrt(denom)
        keep = stds > 1e-7
        pca_basis = vt[keep]
        pca_std = stds[keep]
        # Blend empirical per-axis RMS variance with GNM prior floor for orthogonal directions
        emp_rms_var = float(np.sum(pca_std ** 2) / dim)
        iso_std = float(np.sqrt(max(emp_rms_var, prior_std ** 2 * 0.25)))
    else:
        pca_basis = np.zeros((0, dim), dtype=np.float64)
        pca_std = np.zeros((0,), dtype=np.float64)
        iso_std = float(prior_std)
        alpha = 1.0

    # Optional subgroup expression distribution
    expr_mean = expr_basis = expr_std = None
    if expressions is not None and len(expressions) == k:
        e = np.asarray(expressions, dtype=np.float64)
        expr_mean = np.einsum("i,ij->j", w, e)
        if k >= 2:
            ec = (e - expr_mean[None, :]) * np.sqrt(w)[:, None]
            _, es, evt = np.linalg.svd(ec, full_matrices=False)
            denom = max(1.0 - float(np.sum(w * w)), 1.0 / max(k, 2))
            estds = es / np.sqrt(denom)
            ekeep = estds > 1e-7
            expr_basis = evt[ekeep]
            expr_std = estds[ekeep]

    return SubgroupModel(
        centroid=centroid,
        pca_basis=pca_basis,
        pca_std=pca_std,
        iso_std=iso_std,
        shrinkage=alpha,
        n_source=k,
        expr_mean=expr_mean,
        expr_basis=expr_basis,
        expr_std=expr_std,
    )


def sample_subgroup_humans(
    model: SubgroupModel,
    count: int,
    temperature: float = 1.0,
    max_mahalanobis: float = 2.5,
    seed: int = 42,
    include_centroid: bool = False,
    sample_expressions: bool = False,
    expr_scale: float = 0.35,
) -> Dict[str, np.ndarray]:
    """Generate `count` distinct, anatomically bounded, PCA-editable GNM v4 humans from a
    subgroup centroid + regularized covariance model via farthest-point diversity selection."""
    if count < 1:
        raise ValueError("count must be >= 1")
    rng = np.random.default_rng(seed)
    dim = len(model.centroid)
    r = len(model.pca_std)
    temp = float(max(temperature, 1e-3))

    # Oversample candidate pool, then select maximally distinct humans via greedy farthest-point
    pool_size = max(count * 6, count + 32)
    w_emp = np.sqrt(max(1.0 - model.shrinkage, 0.0)) * temp
    w_iso = np.sqrt(max(model.shrinkage, 0.0)) * temp

    # Draw PCA coordinates (in standardized units) truncated inside max_mahalanobis sphere
    if r > 0:
        z_pca = rng.standard_normal((pool_size, r))
        z_pca_norm = np.linalg.norm(z_pca, axis=1, keepdims=True)
        cap = np.sqrt(r) * (max_mahalanobis / max(np.sqrt(min(r, 4)), 1.0))
        z_pca = np.where(z_pca_norm > cap, z_pca * (cap / np.maximum(z_pca_norm, 1e-8)), z_pca)
        pca_coords = z_pca * (w_emp * model.pca_std[None, :])
        emp_delta = np.einsum("ij,jk->ik", pca_coords, model.pca_basis)
    else:
        z_pca = np.zeros((pool_size, 0), dtype=np.float64)
        pca_coords = np.zeros((pool_size, 0), dtype=np.float64)
        emp_delta = np.zeros((pool_size, dim), dtype=np.float64)

    # Orthogonal isotropic detail (projected orthogonal to pca_basis so PCA edits stay orthogonal!)
    if w_iso > 0.0:
        eps = rng.standard_normal((pool_size, dim))
        if r > 0:
            proj = np.einsum("ij,kj->ik", eps, model.pca_basis)
            eps = eps - np.einsum("ij,jk->ik", proj, model.pca_basis)
        # Scale down higher GNM identity modes smoothly (GNM PCA variances decay with mode index)
        mode_decay = np.exp(-np.arange(dim, dtype=np.float64) / 64.0)
        eps *= mode_decay[None, :]
        # Truncate orthogonal radius cleanly
        eps_norm = np.linalg.norm(eps, axis=1, keepdims=True)
        target_rms = np.sqrt(float(np.sum(mode_decay ** 2)))
        max_orth = max_mahalanobis * target_rms
        eps = np.where(eps_norm > max_orth, eps * (max_orth / np.maximum(eps_norm, 1e-8)), eps)
        orth_delta = eps * (w_iso * model.iso_std)
    else:
        orth_delta = np.zeros((pool_size, dim), dtype=np.float64)

    candidates = model.centroid[None, :] + emp_delta + orth_delta
    if include_centroid:
        candidates[0] = model.centroid
        if r > 0:
            pca_coords[0] = 0.0
        orth_delta[0] = 0.0

    # Farthest-point selection guarantees every human in the generated cohort is distinct
    selected: List[int] = [0]
    min_dists = np.linalg.norm(candidates - candidates[0:1], axis=1)
    min_dists[0] = -1.0
    while len(selected) < count:
        nxt = int(np.argmax(min_dists))
        selected.append(nxt)
        d_new = np.linalg.norm(candidates - candidates[nxt : nxt + 1], axis=1)
        min_dists = np.minimum(min_dists, d_new)
        min_dists[selected] = -1.0

    sel = np.asarray(selected, dtype=np.int32)
    out_ids = candidates[sel].astype(np.float32)
    out_pca_coords = pca_coords[sel].astype(np.float32)
    out_orth = orth_delta[sel].astype(np.float32)

    # Compute effective Mahalanobis radius in empirical subspace
    if r > 0:
        mahal = np.linalg.norm(z_pca[sel], axis=1).astype(np.float32)
    else:
        mahal = np.linalg.norm(out_orth, axis=1).astype(np.float32) / max(model.iso_std, 1e-6)

    # Expressions: neutral zeros by default, or subtle subgroup expression samples
    out_exprs = np.zeros((count, 383), dtype=np.float32)
    if sample_expressions and model.expr_mean is not None:
        base_e = model.expr_mean * expr_scale
        out_exprs[:] = base_e.astype(np.float32)
        if model.expr_basis is not None and len(model.expr_std) > 0:
            ze = rng.standard_normal((count, len(model.expr_std)))
            ze = np.clip(ze, -2.0, 2.0)
            de = np.einsum("ij,jk->ik", ze * (expr_scale * model.expr_std[None, :]), model.expr_basis)
            out_exprs += de.astype(np.float32)
        if include_centroid:
            out_exprs[0] = 0.0

    # Pairwise distinctness diagnostics
    if count >= 2:
        diff = out_ids.astype(np.float64)[:, None, :] - out_ids.astype(np.float64)[None, :, :]
        pdist = np.linalg.norm(diff, axis=2)
        iu = np.triu_indices(count, 1)
        min_pair_l2 = float(pdist[iu].min())
        mean_pair_l2 = float(pdist[iu].mean())
        u_out, _ = _l2_normalize_rows(out_ids)
        psim = _cosine_matrix(u_out)
        max_pair_cos = float(psim[iu].max())
        mean_pair_cos = float(psim[iu].mean())
    else:
        min_pair_l2 = mean_pair_l2 = 0.0
        max_pair_cos = mean_pair_cos = 1.0

    return {
        "identities": out_ids,
        "expressions": out_exprs,
        "centroid": model.centroid.astype(np.float32),
        "pca_basis": model.pca_basis.astype(np.float32),
        "pca_std": model.pca_std.astype(np.float32),
        "pca_coords": out_pca_coords,
        "orthogonal_detail": out_orth,
        "mahalanobis_r": mahal,
        "stats": {
            "count": int(count),
            "n_source": int(model.n_source),
            "pca_rank": int(r),
            "shrinkage": float(model.shrinkage),
            "temperature": float(temp),
            "min_pairwise_l2": round(min_pair_l2, 4),
            "mean_pairwise_l2": round(mean_pair_l2, 4),
            "max_pairwise_cos": round(max_pair_cos, 5),
            "mean_pairwise_cos": round(mean_pair_cos, 5),
        },
    }


def export_population_json(path: Path, sampled: Dict[str, np.ndarray], prefix: str = "human") -> None:
    """Write a human-readable, editable JSON catalog for downstream Loft scenes."""
    ids = sampled["identities"]
    pca_coords = sampled["pca_coords"]
    mahal = sampled["mahalanobis_r"]
    entries = []
    for i in range(len(ids)):
        entries.append(
            {
                "name": f"{prefix}_{i:03d}",
                "index": i,
                "mahalanobis_r": round(float(mahal[i]), 4),
                "pca_coords": [round(float(x), 5) for x in pca_coords[i].tolist()],
                "identity_l2_norm": round(float(np.linalg.norm(ids[i])), 4),
            }
        )
    doc = {
        "schema": "loft.gnm_population.v1",
        "stats": sampled["stats"],
        "pca_std": [round(float(x), 5) for x in sampled["pca_std"].tolist()],
        "humans": entries,
    }
    path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------
# CLI Entrypoints
# ---------------------------------------------------------------------------

def _cmd_fit(args: argparse.Namespace) -> int:
    fitter = GnmLitePhotoFitter(
        weights_dir=args.weights_dir,
        refine=not args.no_refine,
        threads=args.threads,
    )
    out = fitter.fit_source(
        args.source,
        fov=args.fov,
        stride=args.stride,
        target_fps=args.target_fps,
        max_frames=args.max_frames,
        video_mode=args.video_mode,
        recursive=args.recursive,
    )
    out_path = args.output or args.source.with_suffix(".gnm.npz")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(out_path, **out)
    summary = {
        "command": "fit",
        "source": str(args.source),
        "output": str(out_path),
        "frames_fitted": int(len(out["ids"])),
        "identity_shape": list(out["ids"].shape),
        "expression_shape": list(out["exprs"].shape),
        "rotations_shape": list(out["rotations.rotmats"].shape),
        "median_sigma": round(float(np.median(out["sigmas"])), 6),
    }
    if args.summary_json:
        args.summary_json.parent.mkdir(parents=True, exist_ok=True)
        args.summary_json.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, indent=2))
    return 0


def _cmd_cluster(args: argparse.Namespace) -> int:
    loaded = load_fits_npz(args.input)
    anchor_id = None
    if args.anchor_npz is not None:
        with np.load(args.anchor_npz, allow_pickle=True) as ad:
            key = args.anchor_key or next(k for k in ad.files if ad[k].shape == (253,))
            anchor_id = ad[key].astype(np.float64)

    res = cosine_cluster_identities(
        loaded["ids"],
        exprs=loaded["exprs"],
        sigmas=loaded["sigmas"],
        cos_threshold=args.cos_threshold,
        max_sigma=args.max_sigma,
        min_cluster_size=args.min_cluster_size,
        anchor_id=anchor_id,
        trim_fraction=args.trim_fraction,
        max_keyframes=args.max_keyframes,
    )
    primary: ActorCluster = res["primary"]
    clusters: List[ActorCluster] = res["clusters"]

    save_dict: Dict[str, np.ndarray] = {
        "primary_identity": primary.centroid_id,
        "primary_indices": primary.member_indices,
        "cluster_ids": res["cluster_ids"],
        "cluster_centroids": np.stack([c.centroid_id for c in clusters]).astype(np.float32),
        "cluster_sizes": np.array([len(c.member_indices) for c in clusters], dtype=np.int32),
        "cos_to_primary": res["cos_to_primary"],
        "primary_ids": loaded["ids"][primary.member_indices],
    }
    if loaded["exprs"] is not None:
        save_dict["primary_expressions"] = loaded["exprs"][primary.member_indices]
        if primary.neutral_frame_idx is not None:
            save_dict["neutral_expr"] = loaded["exprs"][primary.neutral_frame_idx]
        if primary.peak_expr_frame_idx is not None:
            save_dict["peak_expr"] = loaded["exprs"][primary.peak_expr_frame_idx]
        if len(primary.keyframe_indices) > 0:
            save_dict["keyframe_indices"] = primary.keyframe_indices
            save_dict["keyframe_exprs"] = loaded["exprs"][primary.keyframe_indices]
    if loaded["rots"] is not None:
        save_dict["primary_rotations"] = loaded["rots"][primary.member_indices]
    if loaded["trans"] is not None:
        save_dict["primary_translations"] = loaded["trans"][primary.member_indices]

    if args.output is not None:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(args.output, **save_dict)

    summary = {
        "command": "cluster",
        "input": str(args.input),
        "output": str(args.output) if args.output else None,
        "total_frames": res["total_count"],
        "valid_frames": res["valid_count"],
        "outlier_frames": res["outlier_count"],
        "num_clusters": len(clusters),
        "clusters": [
            {
                "cluster_id": c.cluster_id,
                "size": int(len(c.member_indices)),
                "mean_cos": round(c.mean_cos, 5),
                "min_cos": round(c.min_cos, 5),
                "median_sigma": round(c.median_sigma, 6),
                "best_frame_idx": c.best_frame_idx,
                "neutral_frame_idx": c.neutral_frame_idx,
                "peak_expr_frame_idx": c.peak_expr_frame_idx,
                "num_keyframes": int(len(c.keyframe_indices)),
            }
            for c in clusters
        ],
    }
    print(json.dumps(summary, indent=2))
    return 0


def _cmd_sample(args: argparse.Namespace) -> int:
    loaded = load_fits_npz(args.input)
    ids = loaded["ids"]
    exprs = loaded["exprs"]
    weights = None
    if loaded["sigmas"] is not None:
        s = loaded["sigmas"]
        weights = 1.0 / (s * s + 1e-6)

    model = fit_subgroup_model(
        ids,
        expressions=exprs,
        weights=weights,
        shrinkage=args.shrinkage,
        prior_std=args.prior_std,
    )
    sampled = sample_subgroup_humans(
        model,
        count=args.count,
        temperature=args.temperature,
        max_mahalanobis=args.max_mahalanobis,
        seed=args.seed,
        include_centroid=args.include_centroid,
        sample_expressions=args.sample_expressions,
        expr_scale=args.expr_scale,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(
        args.output,
        identities=sampled["identities"],
        expressions=sampled["expressions"],
        centroid=sampled["centroid"],
        pca_basis=sampled["pca_basis"],
        pca_std=sampled["pca_std"],
        pca_coords=sampled["pca_coords"],
        orthogonal_detail=sampled["orthogonal_detail"],
        mahalanobis_r=sampled["mahalanobis_r"],
    )
    if args.out_json:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        export_population_json(args.out_json, sampled, prefix=args.prefix)

    print(json.dumps({"command": "sample", "output": str(args.output), **sampled["stats"]}, indent=2))
    return 0


def _cmd_population(args: argparse.Namespace) -> int:
    if args.source.suffix.lower() == ".npz":
        loaded = load_fits_npz(args.source)
        ids, exprs, sigmas = loaded["ids"], loaded["exprs"], loaded["sigmas"]
    else:
        fitter = GnmLitePhotoFitter(
            weights_dir=args.weights_dir,
            refine=not args.no_refine,
            threads=args.threads,
        )
        fitted = fitter.fit_source(
            args.source,
            fov=args.fov,
            stride=args.stride,
            target_fps=args.target_fps,
            max_frames=args.max_frames,
            video_mode="multi-actor",
            recursive=args.recursive,
        )
        ids, exprs, sigmas = fitted["ids"], fitted["exprs"], fitted["sigmas"]

    cluster_info = None
    if args.filter_primary_cluster and len(ids) >= 3:
        cl_res = cosine_cluster_identities(
            ids,
            exprs=exprs,
            sigmas=sigmas,
            cos_threshold=args.cos_threshold,
            max_sigma=args.max_sigma,
            min_cluster_size=2,
        )
        p_idx = cl_res["primary"].member_indices
        ids = ids[p_idx]
        exprs = exprs[p_idx] if exprs is not None else None
        sigmas = sigmas[p_idx] if sigmas is not None else None
        cluster_info = {
            "primary_size": int(len(p_idx)),
            "num_clusters": len(cl_res["clusters"]),
            "outlier_frames": cl_res["outlier_count"],
        }

    weights = None if sigmas is None else 1.0 / (sigmas * sigmas + 1e-6)
    model = fit_subgroup_model(
        ids, expressions=exprs, weights=weights, shrinkage=args.shrinkage, prior_std=args.prior_std
    )
    sampled = sample_subgroup_humans(
        model,
        count=args.count,
        temperature=args.temperature,
        max_mahalanobis=args.max_mahalanobis,
        seed=args.seed,
        include_centroid=args.include_centroid,
        sample_expressions=args.sample_expressions,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(
        args.output,
        identities=sampled["identities"],
        expressions=sampled["expressions"],
        centroid=sampled["centroid"],
        pca_basis=sampled["pca_basis"],
        pca_std=sampled["pca_std"],
        pca_coords=sampled["pca_coords"],
        orthogonal_detail=sampled["orthogonal_detail"],
        mahalanobis_r=sampled["mahalanobis_r"],
    )
    if args.out_json:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        export_population_json(args.out_json, sampled, prefix=args.prefix)

    print(
        json.dumps(
            {
                "command": "population",
                "source": str(args.source),
                "output": str(args.output),
                "cluster_filter": cluster_info,
                **sampled["stats"],
            },
            indent=2,
        )
    )
    return 0


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="GNM Head v4 photo/folder/video fitter, multi-actor cosine-cluster filter, and subgroup population sampler."
    )
    sub = p.add_subparsers(dest="command", required=True)

    # fit
    pf = sub.add_parser("fit", help="Fit photo, folder of photos, or video using gnm-v4-lite ONNX models.")
    pf.add_argument("source", type=Path, help="Image file, folder of images, or video file")
    pf.add_argument("--output", "-o", type=Path, help="Output .npz path")
    pf.add_argument("--weights-dir", type=Path, help="Path to out/character-weights/gnm-v4-lite")
    pf.add_argument("--fov", type=float, default=60.0, help="Diagonal FOV in degrees (default: 60)")
    pf.add_argument("--no-refine", action="store_true", help="Disable landmark refiner")
    pf.add_argument("--threads", type=int, default=4, help="ONNX Runtime intra-op CPU threads")
    pf.add_argument("--stride", type=int, default=1, help="Frame stride for videos")
    pf.add_argument("--target-fps", type=float, help="Target sampling FPS for videos (overrides --stride)")
    pf.add_argument("--max-frames", type=int, help="Maximum number of fitted frames/images")
    pf.add_argument(
        "--video-mode",
        choices=("multi-actor", "single-actor"),
        default="multi-actor",
        help="multi-actor resets identity accumulator per sampled frame; single-actor averages across clip",
    )
    pf.add_argument("--recursive", action="store_true", help="Recursively scan folders")
    pf.add_argument("--summary-json", type=Path, help="Optional JSON summary output")
    pf.set_defaults(func=_cmd_fit)

    # cluster
    pc = sub.add_parser("cluster", help="Lurtz-style multi-actor cosine-cluster filter on a fitted .npz.")
    pc.add_argument("input", type=Path, help="Input fitted .npz (e.g. gmr_lurtz_full_video.npz)")
    pc.add_argument("--output", "-o", type=Path, help="Output filtered .npz")
    pc.add_argument("--cos-threshold", type=float, default=0.88, help="Cosine similarity threshold (default: 0.88)")
    pc.add_argument("--max-sigma", type=float, default=0.015, help="Max median landmark uncertainty sigma (default: 0.015)")
    pc.add_argument("--min-cluster-size", type=int, default=2, help="Minimum frames per cluster")
    pc.add_argument("--anchor-npz", type=Path, help="Optional reference actor identity .npz")
    pc.add_argument("--anchor-key", type=str, help="Key name inside --anchor-npz (e.g. lurtz_id)")
    pc.add_argument("--trim-fraction", type=float, default=0.10, help="Trim worst cosine fraction for robust centroid")
    pc.add_argument("--max-keyframes", type=int, default=8, help="Max diverse expression keyframes to extract")
    pc.set_defaults(func=_cmd_cluster)

    # sample
    ps = sub.add_parser("sample", help="Generate N distinct editable humans from a multi-photo subgroup .npz.")
    ps.add_argument("input", type=Path, help="Input fitted subgroup .npz")
    ps.add_argument("--output", "-o", type=Path, required=True, help="Output population .npz")
    ps.add_argument("--out-json", type=Path, help="Optional editable JSON catalog")
    ps.add_argument("--count", "-n", type=int, default=8, help="Number of distinct humans to generate")
    ps.add_argument("--temperature", type=float, default=1.0, help="Sampling std scale factor (default: 1.0)")
    ps.add_argument("--shrinkage", type=float, default=0.15, help="Orthogonal isotropic covariance shrinkage in [0, 1]")
    ps.add_argument("--prior-std", type=float, default=0.65, help="Fallback GNM prior std for orthogonal directions")
    ps.add_argument("--max-mahalanobis", type=float, default=2.5, help="Truncation radius preventing freakish outliers")
    ps.add_argument("--seed", type=int, default=42, help="Deterministic RNG seed")
    ps.add_argument("--include-centroid", action="store_true", help="Include exact subgroup centroid as human #0")
    ps.add_argument("--sample-expressions", action="store_true", help="Also sample subtle expressions from subgroup")
    ps.add_argument("--expr-scale", type=float, default=0.35, help="Scale for sampled expressions")
    ps.add_argument("--prefix", type=str, default="human", help="Name prefix in JSON catalog")
    ps.set_defaults(func=_cmd_sample)

    # population
    pp = sub.add_parser("population", help="End-to-end photo/folder/video/npz -> optional cluster -> N distinct humans.")
    pp.add_argument("source", type=Path, help="Photo, folder of photos, video, or fitted .npz")
    pp.add_argument("--output", "-o", type=Path, required=True, help="Output population .npz")
    pp.add_argument("--out-json", type=Path, help="Optional editable JSON catalog")
    pp.add_argument("--weights-dir", type=Path, help="Path to out/character-weights/gnm-v4-lite")
    pp.add_argument("--count", "-n", type=int, default=8, help="Number of distinct humans to generate")
    pp.add_argument("--fov", type=float, default=60.0)
    pp.add_argument("--no-refine", action="store_true")
    pp.add_argument("--threads", type=int, default=4)
    pp.add_argument("--stride", type=int, default=1)
    pp.add_argument("--target-fps", type=float)
    pp.add_argument("--max-frames", type=int)
    pp.add_argument("--recursive", action="store_true")
    pp.add_argument("--filter-primary-cluster", action="store_true", help="Filter to dominant cosine cluster before sampling")
    pp.add_argument("--cos-threshold", type=float, default=0.88)
    pp.add_argument("--max-sigma", type=float, default=0.015)
    pp.add_argument("--temperature", type=float, default=1.0)
    pp.add_argument("--shrinkage", type=float, default=0.15)
    pp.add_argument("--prior-std", type=float, default=0.65)
    pp.add_argument("--max-mahalanobis", type=float, default=2.5)
    pp.add_argument("--seed", type=int, default=42)
    pp.add_argument("--include-centroid", action="store_true")
    pp.add_argument("--sample-expressions", action="store_true")
    pp.add_argument("--prefix", type=str, default="human")
    pp.set_defaults(func=_cmd_population)

    return p


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = build_arg_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
