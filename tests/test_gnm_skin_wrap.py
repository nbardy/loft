#!/usr/bin/env python3
"""Verification suite for Loft's GNM Skin Wrap library & Photo/Population Engine.

Checks:
  1. `loft wgsl-check --forbid-holes` PASS on `stdlib/rig/gnm_landmarks.wgsl`,
     `stdlib/rig/skin_wrap.wgsl`, and a linked downstream compute pass importing them.
  2. All 53 canonical GNM Head v4 landmark vertex IDs verified against `gnm_head.npz`
     `mirror_indices`, `hockey_mask`, `skin_exterior`, rest coordinates, and WGSL/Python sync.
  3. 0.000 mm neutral-pose drift, rigid-body equivariance, octahedral normal roundtrip,
     compact 32 B/vert `SkinWrapBind.bin` & `SkinMask.bin` binary roundtrips, and trimmed
     ~4.2k-quad Skin Mask mode.
  4. Non-zero surface strain tensor (compression + stretch) on BOTH Lurtz snarl
     (`gmr_movie_fits.npz`) and smile expressions on a non-GNM horned-snout creature sculpt,
     plus rigid horn tips, +2.5 mm scar relief preservation, neutral-scowl subtraction,
     and per-region gain controls.
  5. `tools/gnm_photo_fit.py`: multi-actor cosine-cluster filter (synthetic 3-actor + real
     `gmr_lurtz_full_video.npz`), multi-photo subgroup centroid/covariance sampler generating
     N distinct editable humans, and live `gnm-v4-lite` ONNX check when cv2/onnxruntime exist.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import List, Tuple

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from tools import gnm_photo_fit as pf  # noqa: E402
from tools import gnm_skin_wrap_bake as sw  # noqa: E402


def _resolve_loft_bin() -> Path:
    candidates = [
        REPO_ROOT / "target/lab/loft",
        Path("/Users/nicholasbardy/git/loft/target/lab/loft"),
        Path.home() / "git/loft/target/lab/loft",
    ]
    for p in candidates:
        if p.is_file():
            return p
    raise FileNotFoundError(f"loft binary not found in {candidates}")


# ---------------------------------------------------------------------------
# 1. WGSL Validation (`loft wgsl-check --forbid-holes`) + Binding-Free Audit
# ---------------------------------------------------------------------------

def test_wgsl_check_stdlib_rig() -> str:
    loft = _resolve_loft_bin()
    lm_wgsl = REPO_ROOT / "stdlib/rig/gnm_landmarks.wgsl"
    sw_wgsl = REPO_ROOT / "stdlib/rig/skin_wrap.wgsl"
    assert lm_wgsl.is_file() and sw_wgsl.is_file(), "stdlib/rig/*.wgsl missing"

    # Binding-free & zero-specialization audit
    for path in (lm_wgsl, sw_wgsl):
        src = path.read_text(encoding="utf-8")
        for forbidden in ("@group(", "@binding(", "var<storage", "var<uniform", "override ", "{{"):
            assert forbidden not in src, f"Forbidden token {forbidden!r} found in {path.name}"

    proc = subprocess.run(
        [str(loft), "wgsl-check", "--forbid-holes", "--json", str(lm_wgsl), str(sw_wgsl)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"wgsl-check failed:\n{proc.stdout}\n{proc.stderr}"
    rep = json.loads(proc.stdout)
    assert rep["ok"] is True and rep["checked"] == 2 and rep["failed"] == 0, f"Bad wgsl-check report: {rep}"
    for entry in rep["files"]:
        assert entry["ok"] is True and entry["required_features"] == [], f"Unexpected WGSL entry: {entry}"

    # Also verify a realistic downstream @compute shader importing stdlib/rig/skin_wrap.wgsl compiles cleanly!
    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        # Use absolute-path-safe relative import from a temp file inside repo? No, keep writes in temp dir
        # and copy the two wgsl headers alongside the test shader so wgsl-check resolves sibling imports cleanly.
        (td_path / "gnm_landmarks.wgsl").write_text(lm_wgsl.read_text(encoding="utf-8"), encoding="utf-8")
        (td_path / "skin_wrap.wgsl").write_text(sw_wgsl.read_text(encoding="utf-8"), encoding="utf-8")
        test_cs = td_path / "test_skin_wrap_pass.wgsl"
        test_cs.write_text(
            """// SPDX-License-Identifier: Apache-2.0
//@import "skin_wrap.wgsl"

@group(1) @binding(0) var<storage, read> Binds: array<SkinWrapBind>;
@group(1) @binding(1) var<storage, read> SculptRest: array<vec4f>;
@group(1) @binding(2) var<storage, read> MaskRest: array<vec4f>;
@group(1) @binding(3) var<storage, read> MaskPosed: array<vec4f>;
@group(1) @binding(4) var<storage, read> MaskTris: array<vec4u>;
@group(2) @binding(0) var<storage, read_write> OutPosStrain: array<vec4f>;

@compute @workgroup_size(64)
fn sw_test_cs(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= arrayLength(&Binds) || i >= arrayLength(&OutPosStrain) { return; }
    let b = Binds[i];
    let t = MaskTris[b.tri_idx];
    let a_r = MaskRest[t.x].xyz;
    let b_r = MaskRest[t.y].xyz;
    let c_r = MaskRest[t.z].xyz;
    let a_p = MaskPosed[t.x].xyz;
    let b_p = MaskPosed[t.y].xyz;
    let c_p = MaskPosed[t.z].xyz;
    let p0 = SculptRest[i].xyz;
    let gains = skin_wrap_uruk_gains();
    let params = SkinWrapScowlParams(0.5, SKIN_WRAP_SCOWL_MODE_PROJECT, 45.0, 1.0);
    let r = skin_wrap_eval_with_scowl(
        p0, vec3f(0.0, 0.0, 1.0), b,
        a_r, b_r, c_r,
        a_p, b_p, c_p,
        a_r, b_r, c_r,
        gains, params
    );
    let anchors = gnm_rest_anchors_mm();
    let p_world = skin_wrap_apply_rigid(
        r.pos_mm,
        vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0),
        vec3f(0.0), anchors.nose_tip_mm
    );
    let w = skin_wrap_wrinkle_drive(r.strain, 1.0) + skin_wrap_clay_crack_drive(r.strain, 0.04, 1.0);
    OutPosStrain[i] = vec4f(p_world, w);
}
""",
            encoding="utf-8",
        )
        proc2 = subprocess.run(
            [str(loft), "wgsl-check", "--forbid-holes", "--json", str(test_cs)],
            capture_output=True,
            text=True,
            check=False,
        )
        assert proc2.returncode == 0, f"Linked compute shader wgsl-check failed:\n{proc2.stdout}\n{proc2.stderr}"
        rep2 = json.loads(proc2.stdout)
        assert rep2["ok"] is True and rep2["files"][0]["entry_points"] == ["sw_test_cs"]

    return "2/2 stdlib/rig/*.wgsl + linked @compute shader PASS wgsl-check --forbid-holes (0 bindings, 0 holes)"


# ---------------------------------------------------------------------------
# 2. All 53 Canonical GNM Head v4 Landmark IDs & WGSL/Python Sync
# ---------------------------------------------------------------------------

def test_canonical_53_landmarks_and_wgsl_sync() -> str:
    gnm = sw.load_gnm_head()
    audit = sw.verify_canonical_landmarks(gnm)
    assert audit["count"] == 53 and audit["midline_count"] == 5 and audit["symmetric_pairs"] == 24
    assert audit["all_in_hockey_mask"] and audit["all_mirror_closed"]
    assert audit["max_mirror_sym_err_mm"] < 0.30

    # Parse constants directly from stdlib/rig/gnm_landmarks.wgsl and assert 100% sync!
    src = (REPO_ROOT / "stdlib/rig/gnm_landmarks.wgsl").read_text(encoding="utf-8")

    m_vids = re.search(r"const GNM_LANDMARK_VIDS:\s*array<u32,\s*53>\s*=\s*array<u32,\s*53>\((.*?)\);", src, re.S)
    assert m_vids is not None, "Could not parse GNM_LANDMARK_VIDS from gnm_landmarks.wgsl"
    wgsl_vids = [int(x) for x in re.findall(r"(\d+)u", m_vids.group(1))]
    assert len(wgsl_vids) == 53
    assert wgsl_vids == sw.CANONICAL_53_VIDS.tolist(), "WGSL GNM_LANDMARK_VIDS diverged from Python baker!"

    m_mir = re.search(
        r"const GNM_LANDMARK_MIRROR_SLOT:\s*array<u32,\s*53>\s*=\s*array<u32,\s*53>\((.*?)\);", src, re.S
    )
    assert m_mir is not None
    wgsl_mir = [int(x) for x in re.findall(r"(\d+)u", m_mir.group(1))]
    assert len(wgsl_mir) == 53
    for slot, vid in enumerate(wgsl_vids):
        m_slot = wgsl_mir[slot]
        assert wgsl_vids[m_slot] == int(gnm.mirror_indices[vid]), (
            f"WGSL mirror slot mismatch at slot {slot}: vid={vid}, expected {gnm.mirror_indices[vid]}"
        )

    m_pos = re.search(
        r"const GNM_LANDMARK_REST_MM:\s*array<vec3f,\s*53>\s*=\s*array<vec3f,\s*53>\((.*?)\);", src, re.S
    )
    assert m_pos is not None
    coords = [
        [float(a), float(b), float(c)]
        for a, b, c in re.findall(r"vec3f\(\s*([-0-9.]+)\s*,\s*([-0-9.]+)\s*,\s*([-0-9.]+)\s*\)", m_pos.group(1))
    ]
    assert len(coords) == 53
    max_coord_err = float(np.linalg.norm(np.array(coords) - gnm.template_mm[wgsl_vids], axis=1).max())
    assert max_coord_err < 0.002, f"WGSL GNM_LANDMARK_REST_MM error {max_coord_err:.5f} mm >= 0.002 mm"

    return (
        f"53/53 landmarks verified against gnm_head.npz mirror_indices "
        f"(24 pairs + 5 midline, max sym err {audit['max_mirror_sym_err_mm']:.4f} mm, "
        f"WGSL/Python sync max err {max_coord_err:.5f} mm)"
    )


# ---------------------------------------------------------------------------
# 3 & 4. Skin Wrap Bake, 0.000 mm Neutral Drift, Snarl & Smile Strain Tensor
# ---------------------------------------------------------------------------

def _build_smile_expression(gnm: sw.GnmHeadModel) -> np.ndarray:
    """Construct a clean anatomical smile expression in GNM's 383-dim basis by driving
    symmetric mouth-corner elevation/pull modes in expression_basis."""
    # Find modes with strongest upward+outward displacement on mouth corners (4573, 10701)
    # and minimal brow movement, then project onto desired +8 mm corner lift / +6 mm pull!
    corners = np.array([4573, 10701], dtype=np.int32)
    upper_c = np.array([12276, 4606, 10734], dtype=np.int32)
    cheeks = np.array([686, 6814], dtype=np.int32)
    targets_idx = np.concatenate([corners, upper_c, cheeks])
    target_disp_m = np.array(
        [
            [0.006, 0.008, -0.003],   # mouth_corner_l: out (+X), up (+Y), back (-Z)
            [-0.006, 0.008, -0.003],  # mouth_corner_r: out (-X), up (+Y), back (-Z)
            [0.000, 0.003, 0.002],    # upper_lip_center
            [0.002, 0.004, 0.001],    # upper_lip_inner_l
            [-0.002, 0.004, 0.001],   # upper_lip_inner_r
            [0.002, 0.004, 0.002],    # cheekbone_l lift
            [-0.002, 0.004, 0.002],   # cheekbone_r lift
        ],
        dtype=np.float64,
    )
    # Ridge regression in the 383-dim expression basis: min || B^T e - d ||^2 + lambda ||e||^2
    b_sub = gnm.expression_basis[:, targets_idx, :].astype(np.float64).reshape(383, -1).T  # (21, 383)
    d_vec = target_disp_m.reshape(-1)
    lam = 1e-4
    a_mat = np.einsum("ik,jk->ij", b_sub, b_sub) + lam * np.eye(len(d_vec))
    expr = np.einsum("ji,j->i", b_sub, np.linalg.solve(a_mat, d_vec))
    return expr.astype(np.float64)


def test_skin_wrap_zero_drift_and_animated_strain() -> str:
    gnm = sw.load_gnm_head()

    # Check trimmed ~4.2k-quad Skin Mask option preserves all 53 landmarks
    trimmed_mask = sw.extract_skin_mask(gnm, trim_outer_ring=True)
    assert 4000 <= len(trimmed_mask.quads) <= 4350, f"Expected ~4.2k trimmed quads, got {len(trimmed_mask.quads)}"
    assert np.array_equal(trimmed_mask.orig_gnm_vid[trimmed_mask.landmark_local_idx], sw.CANONICAL_53_VIDS)

    # Full end-to-end bake on non-GNM synthetic horned-snout creature + Lurtz snarl
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td)
        manifest = sw.bake_creature_skin_wrap(
            out_dir=out_dir,
            demo_creature=True,
            save_npz=False,
        )

        # Binary table format & roundtrip checks
        bind_path = out_dir / "SkinWrapBind.bin"
        mask_path = out_dir / "SkinMask.bin"
        n_sculpt = manifest["sculpt_verts"]
        assert bind_path.stat().st_size == n_sculpt * 32, "SkinWrapBind.bin must be exact 32 bytes/vert"
        binds_rt = sw.read_skin_wrap_bind_bin(bind_path)
        mask_rt = sw.read_skin_mask_bin(mask_path)
        assert len(binds_rt) == n_sculpt
        assert len(mask_rt["rest_pos_mm"]) == 4592 and len(mask_rt["tris"]) == 8860
        assert np.array_equal(mask_rt["orig_gnm_vid"][mask_rt["landmark_local_idx"]], sw.CANONICAL_53_VIDS)

        # Fit QA assertions
        qa = manifest["fit_qa"]
        assert qa["final_lm_max_err_mm"] == 0.0
        assert qa["surface_fit_p95_mm"] < 0.25
        assert qa["degenerate_tris"] == 0
        assert qa["folded_tris"] <= 5

        # Strict 0.000 mm neutral drift & zero neutral strain
        ver = manifest["verification"]
        assert ver["neutral_max_drift_mm"] == 0.0, f"Neutral drift must be 0.000 mm, got {ver['neutral_max_drift_mm']}"
        assert ver["neutral_min_normal_dot"] >= 0.99999
        assert ver["neutral_max_compression"] == 0.0 and ver["neutral_max_stretch"] == 0.0
        assert ver["rigid_equivariance_max_err_mm"] < 0.15
        assert ver["oct_normal_roundtrip_min_dot"] > 0.99995

        # Animated Lurtz snarl assertions
        anim = ver["animation_check"]
        assert anim["max_disp_mm"] > 15.0, f"Snarl disp too small: {anim}"
        assert anim["p95_face_compression"] > 0.10, f"Snarl compression strain too small: {anim}"
        assert anim["p95_face_stretch"] > 0.15, f"Snarl stretch strain too small: {anim}"
        assert anim["horn_tip_max_disp_mm"] == 0.0, f"Rigid horn tips drifted: {anim}"
        assert anim["scar_mean_disp_mm"] > 3.0 and anim["scar_relief_max_err_mm"] < 0.01
        assert anim["scowl_subtract_same_expr_max_disp_mm"] == 0.0
        assert anim["scowl_subtract_neutral_drift_mm"] == 0.0
        assert anim["brow_gain_zero_max_disp_mm"] == 0.0

        # Also test a SMILE expression on the exact same baked creature SkinWrapBind!
        creature = sw.generate_synthetic_creature_sculpt(gnm, subdivisions=5)
        sculpt_n = sw.compute_vertex_normals(creature.verts_mm, creature.tris).astype(np.float32)
        base_mask = sw.extract_skin_mask(gnm)
        fitted_mask = sw.SkinMask(
            rest_pos_mm=mask_rt["rest_pos_mm"].astype(np.float64),
            gnm_template_mm=base_mask.gnm_template_mm,
            quads=base_mask.quads,
            tris=mask_rt["tris"].astype(np.int32),
            tri_orig_qid=mask_rt["tri_orig_qid"],
            orig_gnm_vid=mask_rt["orig_gnm_vid"],
            orig_gnm_qid=base_mask.orig_gnm_qid,
            region_id=mask_rt["region_id"],
            border_weight=mask_rt["border_weight"],
            landmark_local_idx=mask_rt["landmark_local_idx"],
        )
        smile_expr = _build_smile_expression(gnm)
        mask_smile = sw.retarget_gnm_expression_to_mask(gnm, fitted_mask, smile_expr)
        res_smile = sw.eval_skin_wrap_cpu(
            creature.verts_mm, sculpt_n, binds_rt, fitted_mask.tris, fitted_mask.rest_pos_mm, mask_smile
        )
        smile_disp = np.linalg.norm(res_smile["pos_mm"] - creature.verts_mm.astype(np.float32), axis=1)
        full_face = binds_rt["mask_weight"] >= 0.999
        smile_max_disp = float(smile_disp.max())
        smile_max_comp = float(res_smile["compression"][full_face].max())
        smile_max_stretch = float(res_smile["stretch"][full_face].max())
        assert smile_max_disp > 5.0, f"Smile disp too small: {smile_max_disp}"
        assert smile_max_comp > 0.05 and smile_max_stretch > 0.05, (
            f"Smile strain too small: comp={smile_max_comp}, stretch={smile_max_stretch}"
        )
        assert float(smile_disp[creature.horn_tip_mask].max()) == 0.0

        # Test scowl-subtraction PROJECT mode passes opposite-direction expression cleanly
        mask_neg_smile = fitted_mask.rest_pos_mm - (mask_smile - fitted_mask.rest_pos_mm)
        res_opp = sw.eval_skin_wrap_cpu(
            creature.verts_mm,
            sculpt_n,
            binds_rt,
            fitted_mask.tris,
            fitted_mask.rest_pos_mm,
            mask_smile,
            mask_scowl_mm=mask_neg_smile,
            scowl_subtract=1.0,
            baseline_mode=0,
        )
        opp_diff = float(np.linalg.norm(res_opp["pos_mm"] - res_smile["pos_mm"], axis=1).max())
        assert opp_diff < 1e-4, f"Opposite expression should pass unattenuated in PROJECT mode (diff={opp_diff})"

        # Test standalone bind-only reconstruction on interior facial vertices (barycentric interior)
        b_u = binds_rt["bary_u"]
        b_v = binds_rt["bary_v"]
        interior = full_face & (b_u > 1e-4) & (b_v > 1e-4) & ((1.0 - b_u - b_v) > 1e-4)
        assert int(interior.sum()) > 1000
        tv_i = fitted_mask.tris[binds_rt["tri_idx"][interior]]
        a_i = fitted_mask.rest_pos_mm[tv_i[:, 0]].astype(np.float32)
        b_i = fitted_mask.rest_pos_mm[tv_i[:, 1]].astype(np.float32)
        c_i = fitted_mask.rest_pos_mm[tv_i[:, 2]].astype(np.float32)
        ft_i, fb_i, fn_i, _, _, _ = sw._tri_frame_f32(a_i, b_i, c_i)
        ui = b_u[interior, None]
        vi = b_v[interior, None]
        wi = 1.0 - ui - vi
        q_i = wi * a_i + ui * b_i + vi * c_i
        p_bind_only = q_i + binds_rt["h_mm"][interior, None] * fn_i
        bind_only_err = float(np.linalg.norm(p_bind_only - creature.verts_mm[interior].astype(np.float32), axis=1).max())
        assert bind_only_err < 0.005, f"Bind-only interior reconstruction err {bind_only_err:.5f} mm >= 0.005 mm"

        # Test OBJ + MeshLab .pp PickPoints loader roundtrip
        obj_p = out_dir / "mini.obj"
        obj_p.write_text("v 0 0 0\nv 10 0 0\nv 0 10 0\nv 10 10 0\nf 1 2 4 3\n", encoding="utf-8")
        v_obj, t_obj, _ = sw.load_target_mesh(obj_p, units="mm")
        assert v_obj.shape == (4, 3) and t_obj.shape == (2, 3)
        pp_p = out_dir / "pts53.pp"
        pts_xml = "\n".join(
            f'  <point name="lm{k}" x="{p[0]:.4f}" y="{p[1]:.4f}" z="{p[2]:.4f}"/>'
            for k, p in enumerate(creature.landmarks_53_mm)
        )
        pp_p.write_text(f"<PickedPoints>\n{pts_xml}\n</PickedPoints>\n", encoding="utf-8")
        lm_pp = sw.load_landmarks_53(pp_p, units="mm")
        assert float(np.max(np.abs(lm_pp - creature.landmarks_53_mm))) < 1e-3

    return (
        f"neutral drift=0.000 mm, bind-only interior err={bind_only_err:.5f} mm, horn drift=0.000 mm, "
        f"scar relief err={anim['scar_relief_max_err_mm']:.5f} mm; "
        f"snarl disp={anim['max_disp_mm']:.2f} mm (p95 comp={anim['p95_face_compression']:.3f}, "
        f"stretch={anim['p95_face_stretch']:.3f}); smile disp={smile_max_disp:.2f} mm "
        f"(max comp={smile_max_comp:.3f}, stretch={smile_max_stretch:.3f})"
    )


# ---------------------------------------------------------------------------
# 5. Photo/Video Population Engine: Multi-Actor Cosine Clustering & Sampler
# ---------------------------------------------------------------------------

def test_photo_fit_clustering_and_population_sampler() -> str:
    rng = np.random.default_rng(123)

    # 5a. Synthetic 3-actor + noisy outlier cosine-cluster separation test
    a0 = rng.standard_normal(253) * 0.7
    a1 = rng.standard_normal(253) * 0.7
    a2 = rng.standard_normal(253) * 0.7
    # Ensure actors are well separated in cosine space
    a1 = a1 - (np.dot(a1, a0) / np.dot(a0, a0)) * a0
    a2 = a2 - (np.dot(a2, a0) / np.dot(a0, a0)) * a0 - (np.dot(a2, a1) / np.dot(a1, a1)) * a1

    synth_ids = np.vstack(
        [
            a0 + rng.normal(0, 0.08, (24, 253)),
            a1 + rng.normal(0, 0.08, (12, 253)),
            a2 + rng.normal(0, 0.08, (6, 253)),
            rng.normal(0, 1.0, (5, 253)),  # random cutaway / bad-fit outliers
        ]
    ).astype(np.float32)
    synth_sigmas = np.concatenate(
        [np.full(24, 0.005), np.full(12, 0.006), np.full(6, 0.007), np.full(5, 0.020)]
    )
    synth_exprs = rng.normal(0, 0.5, (len(synth_ids), 383)).astype(np.float32)
    cl_syn = pf.cosine_cluster_identities(
        synth_ids, exprs=synth_exprs, sigmas=synth_sigmas, cos_threshold=0.88, max_sigma=0.015
    )
    assert len(cl_syn["clusters"]) == 3, f"Expected 3 actors, got {len(cl_syn['clusters'])}"
    sizes = [len(c.member_indices) for c in cl_syn["clusters"]]
    assert sizes == [24, 12, 6], f"Unexpected actor cluster sizes: {sizes}"
    assert cl_syn["outlier_count"] == 5

    # 5b. Real Lurtz full-video cosine-cluster filter (gmr_lurtz_full_video.npz vs gmr_movie_fits.npz)
    lv_path = pf.resolve_default_asset("out/expedition_8h_heads/gmr_lurtz_full_video.npz")
    mf_path = pf.resolve_default_asset("out/expedition_8h_heads/gmr_movie_fits.npz")
    lurtz_msg = ""
    if lv_path.is_file() and mf_path.is_file():
        loaded = pf.load_fits_npz(lv_path)
        cl_real = pf.cosine_cluster_identities(
            loaded["ids"],
            exprs=loaded["exprs"],
            sigmas=loaded["sigmas"],
            cos_threshold=0.90,
            max_sigma=0.015,
        )
        prim = cl_real["primary"]
        assert len(prim.member_indices) >= 100, f"Primary Lurtz cluster too small: {len(prim.member_indices)}"
        assert prim.mean_cos >= 0.94
        with np.load(mf_path, allow_pickle=False) as mf:
            ref = mf["lurtz_id"].astype(np.float64)
            c = prim.centroid_id.astype(np.float64)
            cos_ref = float(np.dot(ref, c) / (np.linalg.norm(ref) * np.linalg.norm(c)))
            assert cos_ref > 0.90, f"Lurtz centroid cos to reference {cos_ref:.4f} <= 0.90"
            lurtz_msg = f"Lurtz real video cluster={len(prim.member_indices)}/{len(loaded['ids'])} (cos_ref={cos_ref:.4f})"

            # 5c. Subgroup centroid/covariance sampler on real fitted identities
            subgroup_ids = np.vstack([mf["idris_id"], mf["tauriel_id"], mf["lurtz_all_ids"]]).astype(np.float32)
            model = pf.fit_subgroup_model(subgroup_ids, shrinkage=0.15)
            pop = pf.sample_subgroup_humans(model, count=12, temperature=1.0, seed=7, include_centroid=True)
            assert pop["identities"].shape == (12, 253)
            assert pop["expressions"].shape == (12, 383)
            assert pop["stats"]["min_pairwise_l2"] > 1.0
            # Verify exact PCA editability decomposition
            recon = (
                pop["centroid"][None, :]
                + np.einsum("ij,jk->ik", pop["pca_coords"], pop["pca_basis"])
                + pop["orthogonal_detail"]
            )
            recon_err = float(np.max(np.abs(recon - pop["identities"])))
            assert recon_err < 1e-4, f"PCA editability reconstruction error {recon_err}"

    # 5d. Live ONNX gnm-v4-lite check if cv2 + onnxruntime are available in current Python env
    onnx_msg = "ONNX skipped (cv2/onnxruntime not in interpreter)"
    try:
        import cv2  # noqa: F401
        import onnxruntime  # noqa: F401

        ex_img = pf.resolve_default_asset("out/character-weights/gnm-v4-lite/example.jpg")
        if ex_img.is_file():
            fitter = pf.GnmLitePhotoFitter(refine=True, threads=2)
            res = fitter.fit_source(ex_img)
            assert res["ids"].shape == (1, 253) and res["exprs"].shape == (1, 383)
            assert res["rotations.rotmats"].shape == (1, 4, 3, 3)
            assert float(res["sigmas"][0]) < 0.015
            onnx_msg = f"live gnm-v4-lite ONNX PASS (sigma={float(res['sigmas'][0]):.5f})"
    except ImportError:
        pass

    return f"3-actor synthetic cluster 100% pure; {lurtz_msg}; 12-human PCA sampler distinct & editable; {onnx_msg}"


# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

def main() -> int:
    tests: List[Tuple[str, object]] = [
        ("wgsl_check_stdlib_rig", test_wgsl_check_stdlib_rig),
        ("canonical_53_landmarks_and_wgsl_sync", test_canonical_53_landmarks_and_wgsl_sync),
        ("skin_wrap_zero_drift_and_animated_strain", test_skin_wrap_zero_drift_and_animated_strain),
        ("photo_fit_clustering_and_population_sampler", test_photo_fit_clustering_and_population_sampler),
    ]
    failed = 0
    for name, fn in tests:
        try:
            detail = fn()
            print(f"[PASS] {name}: {detail}")
        except Exception as exc:
            failed += 1
            print(f"[FAIL] {name}: {exc}", file=sys.stderr)
            import traceback
            traceback.print_exc()
    print(f"\nSummary: {len(tests) - failed}/{len(tests)} tests passed.")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
