# Dropsit Skin Wrap Library & GNM Photo/Video Population Engine

Production-grade, reusable Loft library implementing the Julian Dropsit (*"From Google's GNM to a Goat"*, Dec 29, 2026) decoupled facial-driver architecture alongside a `gnm-v4-lite` photo/folder/video fitting, multi-actor cosine-cluster filtering, and subgroup population sampling CLI.

**Zero edits to `crates/`, `scenes/head_hero_v2/`, or `scenes/lurtz_hero/`.** All GPU code lives in binding-free `stdlib/rig/*.wgsl` modules passing `loft wgsl-check --forbid-holes`.

---

## 1. Deliverables & Architecture

| File | Purpose |
| --- | --- |
| [`stdlib/rig/gnm_landmarks.wgsl`](../../stdlib/rig/gnm_landmarks.wgsl) | Canonical 53 GNM Head v4 landmark vertex IDs verified against `gnm_head.npz` `mirror_indices`, involution mirror-slot map, rest-space millimeter coordinates, 7-point mouth seam, 8 anatomical region anchors, and canonical face-coordinate helpers (binding-free). |
| [`stdlib/rig/skin_wrap.wgsl`](../../stdlib/rig/skin_wrap.wgsl) | Binding-free GPU Skin Wrap library (`SkinWrapBind` = exact 32 B/vert) providing (a) delta-form polar tangent-frame wrap with bit-exact `0.000 mm` neutral drift & covariant normal/tangent transport, (b) closed-form 2×2 surface deformation gradient `F` & strain tensor (`compression`, `stretch`, `area_ratio`, `anisotropy`, `compress_dir`) driving dynamic wrinkles & clay cracking, and (c) neutral-scowl subtraction (`PROJECT` & `DIRECT` modes) + 8-region per-region gains + Step 6 rigid-head restore. |
| [`tools/gnm_skin_wrap_bake.py`](../../tools/gnm_skin_wrap_bake.py) | Automated 53-landmark Umeyama Procrustes → 3D biharmonic RBF → fold-safe constrained surface projection & tangential Laplacian relaxation Skin Mask fitter; extracts GNM v4 `hockey_mask` (`4,430` quads / `4,592` verts, or `--trim-outer-ring` `~4.2k` quads) retaining original GNM v4 vertex & quad IDs; bakes `SkinWrapBind.bin` (32 B/vert) + `SkinMask.bin` + `skin_wrap_manifest.json`; verifies `0.000 mm` neutral drift, rigid equivariance, and animated expression transfer. |
| [`tools/gnm_photo_fit.py`](../../tools/gnm_photo_fit.py) | Clean CLI & Python API wrapping `out/character-weights/gnm-v4-lite/` with four subcommands: `fit` (photo/folder/video → 253 identity, 383 expression, 4×3×3 rotations, translation), `cluster` (Lurtz-style quality-weighted multi-actor cosine-cluster filter + diverse expression keyframe extraction), `sample` (multi-photo subgroup centroid + SVD/isotropic-shrinkage covariance sampler generating `N` distinct PCA-editable humans), and `population` (end-to-end pipeline). |
| [`tests/test_gnm_skin_wrap.py`](../../tests/test_gnm_skin_wrap.py) | Automated verification suite testing `loft wgsl-check --forbid-holes` (standalone + linked `@compute` pass), all 53 landmark IDs & WGSL/Python sync, `0.000 mm` neutral drift, binary roundtrips, non-zero strain tensor on Lurtz snarl & smile, rigid horns, `+2.5 mm` relief preservation, scowl subtraction, per-region gains, cosine clustering, subgroup sampling, and live `gnm-v4-lite` ONNX inference. |

---

## 2. Mirror-Index Audit of the 53 Canonical GNM Head v4 Landmarks

Verifying the raw 53 vertex IDs from `03_GNM_TO_ANY_CREATURE_SKIN_WRAP_NOTES.md` directly against `out/character-weights/gnm_head.npz` (`mirror_indices`, `template_vertex_positions`, and `vertex_groups`) exposed **5 off-by-one / adjacent-ring mirror mismatches** in the hand-picked article list. All 5 were corrected so the canonical 53-landmark set is **strictly mirror-closed** (`mirror_indices[v]` is always in the set, max X-reflection symmetry error **`0.2389 mm`**), 100% unique, and 100% inside both `hockey_mask` and `skin_exterior`:

| Landmark Slot | Raw Article Pair | Verified Canonical Pair (`mirror_indices`) | Anatomical / Topological Reason |
| --- | --- | --- | --- |
| Upper lid medial L/R | `1141 / 7268` | **`1141 / 7269`** | `mirror_indices[1141] == 7269` (`7268` mirrors `1140`, 2 mm further lateral). |
| Upper lid lateral L/R | `1151 / 11035` | **`1151 / 7279`** | `mirror_indices[1151] == 7279` (`11035` mirrors `4907`, one ring down). |
| Nostril inner L/R | `1974 / 8103` | **`1974 / 8102`** | `mirror_indices[1974] == 8102` (`8103` mirrors `1975`). |
| Mouth corner L/R | `4572 / 10701` | **`4573 / 10701`** | `mirror_indices[10701] == 4573`; both `4573` and `10701` belong to **both** `upper_lip_region` and `lower_lip_region` (true oral commissure). |
| Lip seam outer L/R | `4659 / 10803` | **`4659 / 10787`** | `mirror_indices[4659] == 10787`; both sit on `lower_lip` wet ring 4 matching `4647 / 10775` (`10803` is on `upper_lip`). |

- **Total:** `53` landmarks = `24` symmetric L/R pairs + `5` midline vertices (`12296` nose tip, `12276` upper lip, `12270` lower lip, `12282` lip seam, `12258` chin).
- **Compact 8-region partition (`0..7`):** GNM's 20 official anatomical vertex groups (`forehead_region` .. `chin_region`) equal `hockey_mask` (`4,592` vertices, `4,430` quads, `0` difference) and map cleanly to `0=forehead_brow`, `1=orbital`, `2=nose`, `3=cheek_malar`, `4=upper_lip`, `5=lower_lip`, `6=jaw_chin`, `7=rigid_shell`.

---

## 3. Binary GPU Table Layout & WGSL Contract

### `SkinWrapBind.bin` (exact `32 B/vert`, zero padding)

| Offset | Field | Type | Meaning |
| ---: | --- | --- | --- |
| `0..3` | `tri_idx` | `u32` | Bound Skin Mask triangle index (`0 .. N_tris-1`) |
| `4..7` | `bary_u` | `f32` | Clamped barycentric weight of vertex B (`v1`) |
| `8..11` | `bary_v` | `f32` | Clamped barycentric weight of vertex C (`v2`); `w = 1 - u - v` for A |
| `12..15` | `h_mm` | `f32` | Signed normal relief `(P_rest - Q_rest) · n_rest` (mm) |
| `16..19` | `tangent_twist` | `f32` | Rest tangent-plane alignment twist (radians) |
| `20..23` | `mask_weight` | `f32` | Smooth `[0, 1]` mask blend (border feather × relief falloff; `0` on horns/neck) |
| `24..27` | `region_id` | `u32` | Anatomical region `0..7` (`7 = rigid_shell` when `mask_weight <= 0.05`) |
| `28..31` | `rest_normal_oct` | `u32` | `snorm16x2` octahedral-encoded rest sculpt normal in rest triangle TBN frame |

### `SkinMask.bin` (64-byte header + 16-byte aligned SSBO sections)
- Header (`<4s15I`): magic `b"SKMK"`, version `1`, `n_verts`, `n_quads`, `n_tris`, `n_landmarks=53`, byte offsets to `rest_pos_vec4` (`xyz_mm, border_weight`), `vid_region_vec2u` (`orig_gnm_vid, region_id`), `tris_vec4u` (`i0, i1, i2, orig_gnm_qid`), and `landmarks_u32[53]`.

### Surface Deformation Gradient & Strain Tensor (`stdlib/rig/skin_wrap.wgsl`)
From rest triangle local 2D edge coordinates $(L_{1,0}, p_0, q_0)$ and posed coordinates $(L_1, p_1, q_1)$, the exact upper-triangular surface deformation gradient is:
$$F = \begin{pmatrix} L_1/L_{1,0} & (p_1 L_{1,0} - L_1 p_0)/(L_{1,0} q_0) \\ 0 & q_1/q_0 \end{pmatrix}$$
yielding closed-form principal stretches $\sigma_{\max}, \sigma_{\min}$ from $\operatorname{tr}(F^T F) \pm 2|\det F|$ (zero eigensolver loops), polar rotation angle $\theta_{\text{polar}} = \operatorname{atan2}(-f_{01}, f_{00} + f_{11})$ (eliminating edge-1 shear rotation bias), compression scalar $\max(0, 1-\sigma_{\min})$ for dynamic wrinkles, stretch scalar $\max(0, \sigma_{\max}-1)$ for clay cracking, and world-space `compress_dir` from the minor eigenvector of $B = F F^T$ (with an `atan2(0, 0)` guard at isotropic rest).

### Neutral-Scowl Subtraction (`SkinWrapScowlParams`)
- **`SKIN_WRAP_SCOWL_MODE_PROJECT` (`0u`):** Removes `scowl_subtract * clamp(dot(d_live, d_scowl) / |d_scowl|^2, 0, 1) * d_scowl`. Preserves bit-exact `0.000 mm` at neutral (`d_live == 0`), prevents double-creasing on baked-scowl sculpts (Orc/Lurtz), and lets opposite expressions (e.g. surprise brow lift) pass through unattenuated.
- **`SKIN_WRAP_SCOWL_MODE_DIRECT` (`1u`):** Linear baseline subtraction `d_live - scowl_subtract * d_scowl` for neutralize-then-relayer workflows.

---

## 4. Verification Evidence (Measured Live)

All checks executed on commit base `37605af3d04c2404226094767eb3637420d3615c`:

| Check | Command / Data | Measured Result |
| --- | --- | --- |
| WGSL validation | `loft wgsl-check --forbid-holes --json stdlib/rig/gnm_landmarks.wgsl stdlib/rig/skin_wrap.wgsl` + linked `@compute` shader | **PASS** (`2/2` stdlib + linked `@compute`, `0` bindings, `0` holes, `0` features) |
| 53 landmark mirror audit | `gnm_head.npz` (`mirror_indices` + `hockey_mask`) + WGSL parser check | **PASS** (`53/53` unique, `24` pairs + `5` midline, max sym err `0.2389 mm`, WGSL/Python max coord err `0.00075 mm`) |
| Synthetic non-GNM creature bake | `tools/gnm_skin_wrap_bake.py --demo-creature` (`10,242`-vert icosphere, `+36 mm` snout, `+58 mm` horns, `+2.5 mm` scar, `1.12×` scale + rot) | **PASS** (`SkinWrapBind.bin` = `327,744 B` = exact `32 B/vert`, `SkinMask.bin` = `252,256 B`, landmark max err `0.0 mm`, surface p95 `0.066 mm`, `0` degenerate tris, `2/8860` minor pocket folds) |
| Neutral-pose zero-drift | `eval_skin_wrap_cpu` at neutral rest + standalone bind-only interior check | **PASS** (`neutral_max_drift_mm = 0.000000 mm`, `neutral_min_normal_dot = 1.0`, `compression = 0.0`, `stretch = 0.0`, bind-only interior err `0.00006 mm`, rigid equivariance `0.07579 mm`, oct normal `min_dot = 1.0`) |
| Lurtz snarl & smile transfer | `gmr_movie_fits.npz` (`lurtz_snarl_expr`) + synthetic GNM smile on baked horned-snout creature | **PASS** (snarl max disp `33.80 mm`, p95 face compression `0.385`, stretch `0.786`; smile max disp `6.52 mm`, max comp `0.890`; horn tips `0.000000 mm`; `+2.5 mm` cheek scar moved `6.96 mm` with `0.00001 mm` relief error; scowl subtract `0.000000 mm` neutral drift; brow gain `0` freezes brow to `0.000000 mm`) |
| Multi-actor cosine clustering | `tools/gnm_photo_fit.py cluster` on synthetic 3-actor + real `gmr_lurtz_full_video.npz` (`182` frames) | **PASS** (synthetic 3-actor 100% pure `[24, 12, 6]` + `5` outliers; real Lurtz primary cluster `128/182`, `mean_cos = 0.96253`, `cos_to_lurtz_id = 0.9254`, `8` keyframes) |
| Subgroup population sampler | `tools/gnm_photo_fit.py sample` / `population` on `gmr_movie_fits.npz` & `refs/01_fair_male/` | **PASS** (`12` distinct editable humans, exact PCA decomposition `< 1e-4`, `min_pairwise_l2 > 1.0`; live ONNX fit on `example.jpg` `sigma = 0.00390`, `01_fair_male` `8`-human cohort generated) |

---

## 5. Quick CLI Recipes

```bash
# 1. Bake GPU SkinWrapBind.bin + SkinMask.bin on any OBJ/NPZ creature with 53 landmarks (.json/.pp/.npy)
python3 tools/gnm_skin_wrap_bake.py --target goat.obj --landmarks goat_53.pp --out-dir out/goat_wrap

# 2. Fit a folder of portraits or multi-actor video with gnm-v4-lite ONNX models
uv run --offline --with numpy --with scipy --with opencv-python-headless --with onnxruntime \
  python tools/gnm_photo_fit.py fit path/to/photos_or_clip.mp4 -o out/fits.npz

# 3. Run Lurtz-style multi-actor cosine-cluster filter on any fitted video .npz
python3 tools/gnm_photo_fit.py cluster out/fits.npz --cos-threshold 0.90 --max-sigma 0.015 -o out/hero_actor.npz

# 4. Sample N distinct PCA-editable humans from a multi-photo subgroup .npz
python3 tools/gnm_photo_fit.py sample out/subgroup_fits.npz --count 16 --include-centroid \
  -o out/population_16.npz --out-json out/population_16.json

# 5. Run the complete verification suite
uv run --offline --with numpy --with scipy --with opencv-python-headless --with onnxruntime \
  python tests/test_gnm_skin_wrap.py
```

---

## 6. Remaining Gaps / Future Integration Hooks

- **Live GPU runtime dispatch & render test:** `stdlib/rig/skin_wrap.wgsl` is verified offline via `loft wgsl-check --forbid-holes` (both standalone and imported into an `@compute` shader) and via bit-exact `float32` CPU parity in `tests/test_gnm_skin_wrap.py`, while live wgpu/RTX scene integration (wiring a creature `.loft` scene to dispatch `SkinWrapBind.bin` + `SkinMask.bin` on GPU and rendering visual contact sheets) is left to downstream scene lanes.
- **2 minor recessed-pocket triangle folds on smooth closed target sculpts:** On the synthetic closed icosphere (which lacks interior eye-socket/nostril cavities), `2/8,860` (`0.02%`) recessed orbital/nostril mask triangles retain slight local crease folding; adding an optional interior-cavity exclusion mask or cotangent-weighted ARAP relaxation pass would eliminate even those 2 triangles on closed sphere-like sculpts.
- **Automatic 2D-to-3D multimodal 53-landmark placement:** `tools/gnm_skin_wrap_bake.py` accepts manual/agent-picked 53 landmarks (`.json`, `.npy`, `.npz`, MeshLab `.pp`); an automated multi-view render + VLM landmark picker for arbitrary untagged creature OBJs is a clean follow-up.
