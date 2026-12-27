# Helium #1 — Google GNM Anatomy, Spectrum & Failure-Mode Atlas

**Role:** GNM Anatomy & Failure-Mode Mapper (Helium #1, Hybrid Helium + Neon + Astra Ultra Swarm)  
**Scope:** Read-only empirical audit of `gnm_head.npz` (`version=4.0`, sha256 `89bfb586614cf9baf7afbbe552877d6e96ea9d1877117fb8d01ebca0b0a2fc44`) cross-referenced against Wave A1/A2/A4/B1/B2 metrics (`metrics_a1.json`, `metrics_a2.json`, `metrics_a4.json`, `metrics_b1.json`, `metrics_b2.json`). Zero tracked repo files or `crates/` modified.  
**Units:** `gnm_head.npz` stores positions in **meters** (converted to **mm** below: `255 × 342 × 239 mm` template bbox, `x ∈ [-128, +128]`, `y ∈ [66, 407]`, `z ∈ [-92, +147]`).

---

## Executive Summary

- **Google GNM is an extraordinary low-frequency anatomical & biomechanical scaffold**, not a complete digital human. Keep **100%** of its topology, 46 semantic groups, 383 sparse regional expression modes, rigid eye/dental/tongue anchors, bilateral symmetry map (`0` involution errors), and `skin` UV parameterization.
- **GNM's identity PCA collapses sharply for out-of-distribution faces and creatures.** The 253 modes split into `170 head + 3 eyes + 80 teeth` with an effective rank (participation ratio) of only **4.27** (**3.83** on skin-only); the top **10** modes already absorb **90.07%** of variance (**91.77%** skin-only). On A2 targets, PCA alone leaves **73.5%–93.9%** weighted capture (`1.81–7.49 mm` RMSE, up to `21.43 mm` peak error on Uruk-hai), while **PCA + Continuum Shape SDF bands** lifts capture to **88.8%–99.6%** (`0.60–4.09 mm` RMSE).
- **GNM's raw triangle density cannot resolve meso-scale form (Bands 3–4: `0.3–10 mm`).** On `skin_exterior`, `h_p50 = 4.06 mm`, `h_p95 = 8.09 mm` (Nyquist `2h_p50 = 8.13 mm`). On `forehead_region`, `left_cheek_region`, `left_temple_region`, and `chin_region`, **0.0%** of edges pass even the 2-samples-per-wavelength Nyquist bound for `2–10 mm` wrinkles/creases!
- **GNM ships with hard contact & linear-rig defects** that must be wrapped in B1/B2: **153 / 153** raw template disjoint-parent contacts are `lower_lip × upper_lip`, **952 / 7,660** raw signed expression probes invert triangles, and frozen-Jacobian blink transport under extreme vertical stretch yields **24.42 mm left / 24.89 mm right** paired depth split (`12.03 mm` nominal right-lid front-shell deficit).

---

## GNM Asset Manifest & Exact Singular Value Spectra

**Array Inventory (`out/character-weights/gnm_head.npz`, 53.84 MB compressed):**

| Key | Shape | Dtype | Uncompressed | Notes |
|---|---|---|---:|---|
| `template_vertex_positions` | `(17821, 3)` | `float32` | 0.21 MB | Meters; 8 3D connected components, 53,135 edges, 298 boundary edges |
| `template_joint_positions` | `(4, 3)` | `float32` | <0.01 MB | `neck` (p=`-1`), `head` (`0`), `left_eye` (`1`), `right_eye` (`1`) |
| `vertex_identity_basis` | `(253, 17821, 3)` | `float32` | 54.10 MB | `170 head` `[0..169]` + `3 eyes` `[170..172]` + `80 teeth` `[173..252]` |
| `joint_identity_basis` | `(253, 4, 3)` | `float32` | 0.01 MB | Exact joint offsets coupled to the 253 identity modes |
| `expression_basis` | `(383, 17821, 3)` | `float32` | 81.91 MB | **Sparse:** 19.76% nonzero `(mode,vert)` rows → **23.98 MB** sparse (`head_bases.txt`) |
| `skinning_weights` | `(4, 17821)` | `float32` | 0.29 MB | 4 joints; eyes rigidly bound to `left_eye`/`right_eye` |
| `quads` / `triangles` | `(17662, 4)` / `(35324, 3)` | `int32` | 0.28 / 0.42 MB | Pure quad cage triangulated 2:1 |
| `quad_uvs` / `triangle_uvs` | `(17662, 4, 2)` / `(35324, 3, 2)` | `float32` | 0.57 / 0.85 MB | 41 UV islands across stacked per-material `[0,1]²` tiles |
| `vertex_groups` | `(46, 17821)` | `float32` | 3.28 MB | 43 binary (`0/1`) + 3 soft (`expression_basis_*`) |
| `mirror_indices` | `(17821,)` | `int32` | 0.07 MB | 315 midline self-symmetric verts; **0** involution errors |

**Identity PCA Spectrum (`253` modes; Gram eigendecomposition of raw basis rows):**
- Basis row norms are already σ-scaled (`min=0.0002`, `median=0.0070`, `max=0.5533` m). Family variances: `head` (`170`) = `0.73` m² (`top10=91.6%`, `top50=99.1%`), `teeth` (`80`) = `0.01` m² (`top10=79.6%`, `top50=95.9%`), `eyes` (`3`) = `<0.001` m².
- **Non-orthogonality:** max off-diagonal `|cos| = 0.6129` (median `0.0017`), reflecting separate per-family PCA concatenation (`head`/`eyes`/`teeth`).
- **Effective rank (Participation Ratio):** **4.27** (all 17,821 verts) / **3.83** (skin-only 12,466 verts). Modes for 90% / 95% / 99% / 99.9% variance: **10 / 19 / 67 / 194** (skin-only: **9 / 16 / 47** for 90/95/99%).

| Modes `k` | `σ_k` (m) | `σ_k / σ_1` | Cum. Var (All) | Cum. Var (Skin-only) |
|---:|---:|---:|---:|---:|
| 1 | 0.5533 | 1.0000 | 41.49% | — |
| 3 | 0.2201 | 0.3977 | 70.46% | — |
| 5 | 0.1773 | 0.3204 | 80.89% | — |
| **10** | **0.0991** | **0.1792** | **90.07%** | **91.77%** |
| 20 | 0.0448 | 0.0809 | 95.50% | — |
| 30 | 0.0291 | 0.0527 | 97.22% | — |
| **50** | **0.0167** | **0.0302** | **98.57%** | **99.13%** |
| **100** | **0.0081** | **0.0147** | **99.41%** | **99.81%** |
| 150 | 0.0059 | 0.0107 | 99.74% | 99.98% |
| 170 | 0.0052 | 0.0094 | 99.83% | — |
| 200 | 0.0042 | 0.0077 | 99.92% | 100.00% |
| **253** | **0.0002** | **0.0003** | **100.00%** | **100.00%** |

**Expression Basis Spectrum (`383` modes; full rank `383`):**
- Regional decomposition: `lower_face_region` (**150**, norm `1.49–290.36 mm`), `left_eye_region` (**100**, `0.56–50.08 mm`), `right_eye_region` (**100**, `0.56–50.07 mm`), `tongue` (**31**, `1.37–170.42 mm`), `tongue_mean` (**1**, `147.26 mm`), `pupils` (**1**, `8.01 mm`).
- **Sparsity:** only **19.76%** of `(mode, vert)` entries are nonzero (`min=280`, `median=1,711`, `max=6,825` verts/mode).
- **Effective rank (PR):** **5.24** (all) / **4.99** (skin-only). Modes for 90% / 95% / 99% / 99.9%: **10 / 18 / 61 / 208** (skin-only: **13 / 24 / 81** for 90/95/99%).
- Note: `gnm_openxr_head.npz` (`head_bases.txt`) shares identical topology/template/weights/UVs and stores `68` OpenXR driver modes (`17.34 MB` sparse vs. `23.98 MB` for GNM's 383).

| Modes `k` | `σ_k` (m) | `σ_k / σ_1` | Cum. Var (All) | Cum. Var (Skin-only) |
|---:|---:|---:|---:|---:|
| 1 | 0.2965 | 1.0000 | 36.40% | — |
| 5 | 0.1375 | 0.4638 | 81.04% | — |
| **10** | **0.0493** | **0.1663** | **90.93%** | **88.03%** |
| 20 | 0.0241 | 0.0813 | 95.71% | — |
| **50** | **0.0095** | **0.0319** | **98.68%** | **98.05%** |
| **100** | **0.0042** | **0.0142** | **99.54%** | **99.28%** |
| 150 | 0.0027 | 0.0090 | 99.78% | — |
| 200 | 0.0020 | 0.0067 | 99.89% | 99.85% |
| 300 | 0.0010 | 0.0033 | 99.98% | 99.98% |
| **383** | **0.0002** | **0.0006** | **100.00%** | **100.00%** |

---

## Table 1 — Where GNM Excels (Keep 100%)

| Capability | Quantitative Evidence | Source | Why Keep 100% |
|---|---|---|---|
| **Semantic Anatomical Partition** | **46** named vertex groups (43 binary, 3 soft expression masks) spanning craniofacial regions, eye sub-parts (`scleras`/`irises`/`pupils`), dental arches, gums, tongue, ears, mouth sock, `hockey_mask` (`4,592` v). | `gnm_head.npz` | Zero-cost authoring masks for Continuum Shapes, Surfaces, contact filters, and Groom v5 root placement. |
| **Sparse Regional Biomechanics** | **383** full-rank expression modes (`150` lower-face + `100` L eye + `100` R eye + `31` tongue + `1` tongue mean + `1` pupil), **19.76%** nonzero rows (`23.98 MB` sparse vs. `81.91 MB` dense); OpenXR-compatible subset (`68` modes) shares exact topology. | `gnm_head.npz`, `head_bases.txt` | Best-in-class anatomical parameterization for FACS/OpenXR rigs; verified differentiable through B2 diffeomorphic pushforward (`350/383` skin-supported modes active in A1 relief push). |
| **Exact Bilateral Symmetry** | `left` = `9,068` v, `right` = `9,068` v, `315` midline verts, **0** mirror involution errors (`mirror[mirror[i]] == i`). | `gnm_head.npz` | Guarantees symmetric SDF brush edits, left/right contact checks, and mirrored UV/groom rules without correspondences breaking. |
| **Discrete Rigid Anchors (8 Components)** | Cleanly separated components: `skin` (`12,466` v), `upper_teeth_and_gums` (`1,440` v), `lower_teeth_and_gums` (`1,440` v), `tongue` (`933` v), `left/right_eye` exterior (`386` v each) + interior (`385` v each); `left_eye`/`right_eye` joints directly bound. | `gnm_head.npz` | Keeps corneas, irises, pupils, teeth, and tongue watertight and independently rigid/hinged during extreme non-rigid flesh edits (B2 dental residual & eye radius preserved). |
| **Per-Material UV Charts (`skin` Clean)** | `skin` = 1 primary island (`23,952` of `24,820` tris, `u=[0.010,0.991]`, `v=[0.043,0.989]`, area `0.865`, **0** negative-area tris); `mouth_sock`, `tongue`, `gums`, `scleras`, `irises` each have dedicated clean `[0,1]²` sub-charts (`41` islands total, `0` zero-area tris). | `gnm_head.npz` | Clean parameterization for Continuum Surface mesomaps, pores, creases, and baked cavity/deposit buffers *(caveat: charts stack in `[0,1]²`, see Table 2)*. |
| **Exact Quad Base + Adaptive Carrier Compatibility** | Pure quad cage (`17,662` quads → `35,324` tris, `0` non-manifold edges, `298` boundary edges); pins cleanly to B1 adaptive carrier (`43,580` v / `86,842` f, `450` pins, `0` wrong owners, `0` non-manifold, `10.29 MB` carrier + `1.39 MB` shell). | `metrics_b1.json`, `metrics_a4.json` | Preserves all 17,821 original IDs and seven coarse position passes while halving growth vs. uniform subdiv (`70,956` v). |
| **Ultra-Low Linear-Blend GPU Cost** | Distilled fp16 active-vertex blend (`1,663` verts, rank-16, `166–171 KB`) estimated at **`~0.017 ms/frame`** (`0.002 ms` compute/BW + `~0.015 ms` dispatch) — same order as the `0.02 ms` budget class for vertex-parallel basis eval *(note: full 383-mode base GNM eval has **no** standalone zero-contention M4 Metal timestamp in `out/`; `0.017–0.02 ms` is an estimate/budget figure, not a live benchmark)*. | `exp04_distill/REPORT.md` | Negligible frame-time share compared to Continuum shading (`actor 8.87–21.77 ms`, `resolve 2.79 ms` baseline in `CAMPAIGN_LEDGER.md`), leaving headroom for rich surface/groom passes. |
| **Provenance & Deterministic Verification** | Byte-exact `sha256`, `0.0 mm` A4→B2 replay drift across `43` states & `301` contact arrays, `1.38e-9 mm` max FD derivative error on A1 `raw_push` across all `383` modes. | `metrics_a1.json`, `metrics_b2.json` | Deterministic foundation for regression gates and differential verification. |

---

## Table 2 — Where GNM Struggles (Wrap / Extend with Continuum Shapes & Surfaces)

| Failure Mode | Measured Severity & Exact Threshold | Root Cause | Required Wrapper / Extension |
|---|---|---|---|
| **1. PCA Identity Collapse (Humans & Creatures)** | Only **4.27** effective rank (`3.83` skin-only); `top 10 = 90.07%` variance. A2 weighted capture (PCA-only → **PCA+SDF**): **Idris Elba** `82.0% → 97.1%` (`3.10 → 1.20 mm` RMSE, peak `9.63 → 4.00 mm`, holdout `33.3% → 39.1%`), **Hemsworth** `73.5% → 97.0%` (`1.81 → 0.60 mm`, peak `4.91 → 1.78 mm`, holdout `11.9% → -1.4%`), **Freckles** `71.6% → 88.8%` (`3.05 → 1.40 mm`), **Mordor Orc** `87.0% → 98.2%` (`3.70 → 1.39 mm`, peak `8.11 → 4.01 mm`), **Uruk-hai** `82.0% → 95.3%` (`7.49 → 4.09 mm`, peak `21.43 → 12.54 mm`), **Cave Troll** `93.9% → 99.6%` (`5.88 → 1.34 mm`, peak `18.21 → 3.84 mm`, `max\|code\|=4.16`). | Linear Gaussian prior trained on ordinary human scans; mean GNM template is `16.44 mm` too wide at cheekbones, `20.54 mm` submalar, and `17.75 mm` at jaw vs. Idris Elba (`63 mm` IPD norm). Holdout drops on Hemsworth (`-1.4%`) / Uruk (`32.8%`) prove landmark-only fits still under-constrain 3D likeness. | Wrap with **Continuum Shape Bands 1–3** (global affine + smooth SDF brushes) + **CLIP/Diffusion multi-view guidance** to regularize occluded profile/3⁄4 silhouette depth (`metrics_a2.json`). |
| **2. Nyquist Edge-Length Starvation (Macro/Meso Relief)** | Raw `skin` `h_p50=3.93 mm` (`2h=7.86`), `p95=8.34 mm` (`2h=16.69`). Linear 20%-error rule requires `4.882·h ≤ λ` (`WAVE_B_ADVERSARIAL_SPEC.md`). Measured **2-sample / lin-20%** coverage for **2–10 mm** Band 3: `forehead_region` **0.0% / 0.0%** (`h_p50=4.84`), `left_cheek_region` **0.0% / 0.0%** (`4.79`), `left_brow_region` **0.0% / 0.0%** (`3.16`), `left_temple_region` **0.0% / 0.0%** (`6.64`), `left_parotid_region` **0.0% / 0.0%** (`6.36`), `chin_region` **0.0% / 0.0%** (`4.85`), `ears` **1.3% / 0.0%** (`2.84`), `nose_region` **4.7% / 0.0%** (`2.09`), `upper_lip` **12.0% / 0.0%** (`2.12`), `lower_lip` **11.4% / 1.9%** (`2.29`), `left_orbital_region` **28.4% / 4.7%** (`1.70`), `mouth_sock` **0.5% / 0.0%** (`7.99`). **0.3–2 mm** Band 4: **0.005%** on `skin`. Even A4 pinned subdiv only covers `66.19%` at `10 mm` and `2.82%` at `2 mm` (`p95=1.143 px` front outline error at `5 mm` without residual shell). | Coarse uniform-ish facial topology budgets verts around eyelids (`h_p50=1.45 mm`) and irises (`1.19 mm`) while leaving cheeks, brow, forehead, temples, and ears grossly under-sampled (`h=4–10 mm`). | Route **Band 3 (`2–10 mm`)** & **Band 4 (`0.3–2 mm`)** to **post-subdiv Continuum Shape analytical silhouette shell** (B1 achieved `p95=0.00033 px`, `0` holes on CPU rays) + **Continuum Surface buckling/cavity BRDF** (A3). Never interpolate raw heights pre-subdivision. |
| **3. Raw Template Disjoint Contacts (Labial)** | **153 / 153** disjoint-parent exterior contact pairs on the untouched mean GNM template are **`lower_lip × upper_lip`** (`B1 contacts.npz`: `mean__raw_exterior`, `153` pairs). Ordinary Loop subdivision adds **68** new disjoint contacts (`0` with B1 pinning, which still retains the source `153`). | Mean rest mesh closes the lips into slight overlap; discrete triangulation ignores finite contact thickness. | Enforce **B2 seated neutral registration + contact-free lip margin** (with explicit labeled tangency if sealed) and pin subdivision boundary edges (`450` pins in B1). |
| **4. Frozen-Jacobian Blink & Additive Roar Failures** | Under Troll +20% stretch (`metrics_b2.json` / `metrics_a4.json`): frozen-Jacobian blink yields **24.416 mm left / 24.893 mm right** paired depth mismatch (`18.41 / 18.93 mm` front-shell deficit; nominal Troll: `14.99 / 15.19 mm` paired, **`12.03 mm`** right front deficit, **`465`** external eye pairs); additive roar yields **`63` new lip crossings** + **`148` external dental pairs**; `952 / 7,660` signed unit basis probes invert triangles. Troll seating also needed `14.54 mm` lower-arch retraction. | Linearly adding fixed mean-head expression deltas ignores target-shape Jacobian, curving lid trajectories straight through recessed eye globes and lips through tusks/arches. | Replace additive deltas with **B2 diffeomorphic flow expression transport** (`det ≥ 0.39357`, `0` inversions across `7,660` probes, `24.42 → 0.121 mm` blink depth split, `0.142 mm` max 3D seal distance, `63 → 0` roar lip crossings, `0` dental/inter-arch crossings). Note: **811** internal eye-socket liner events remain open. |
| **5. Stacked UV Charts & Minor Teeth Inversion** | **41** UV islands overlap across `[0,1]²` (`total UV area = 4.6358`, `1,106` overlapping/shared-coord UV edges, `1,482` seam edges); `teeth` contains **2** negative-area UV triangles (`u=[0.005,0.983]`). | Per-material normalized UV tiles share the same `[0,1]²` space instead of one globally packed UDIM/atlas. | Always gate UV lookups by **material/group ID** (never bind one global atlas blindly to all 17,821 verts); fix/exclude the 2 flipped `teeth` tris before tangent-space normal baking. |
| **6. Extreme Non-Local Pinch & Low Curvature Reach** | A4 `skin` has critical vertex `#552`, `focal_below_1mm = 0.99%`, `focal_below_2mm = 3.75%`, min nonlocal tangent witness **`0.200 mm`** (pair `[10693, 10780]` in lips), and ambient `det` lower bound degrades from `0.344` (Elba) to **`0.00023`** (Cave Troll) under naive aggressive warps (B1 `metrics_b1.json`). | High curvature in lip/nostril/canthus folds limits the valid tubular radius of normal-offset charts (`|h|/R ≤ 0.2`). | Restrict smooth normal charts to certified tube regions (B1: `50,327 mm²` smooth vs `221,574 mm²` contact-chart on Elba) and enforce **smooth invertible flows** on creatures rather than raw radial push. |
| **7. Zero Appearance, Hair, or Wardrobe** | `gnm_head.npz` contains **0** albedo/melanin/hemoglobin/roughness/pore/wrinkle maps, **0** hair/lash/brow geometry, **0** neck-to-shoulder/collar/armor geometry (terminates in open neck stump at `y=66 mm`). | Pure geometric morphable model. | Delegate **100%** of optics to **Continuum Surfaces (A3)** (`recipes.bin`, white-furnace `≤0.693`, reciprocity `0`, fold drift `0.0067%`), fibers to **Groom v5 (B3)**, and shoulders/collars/HDR IBL to **B4**. |

---

## Table 3 — Exact Seam Map (All 46 GNM Vertex Groups)

Legend for **Continuum Shape Bands** (from `metrics_a1.json`): **B1** = `30–100 mm` (skull/jaw/brow massing), **B2** = `10–30 mm` (malar/alar/chin planes), **B3** = `2–10 mm` (wrinkles, creases, ridges via post-subdiv residual shell), **B4** = `0.3–2 mm` (micro-pores/furrows via Continuum Surface BRDF/bump).  
**Primary Owner Key:** `GNM` = Lock to GNM Parametric Core · `CS` = Augment with Continuum Shape Bands · `SRF` = Drive Continuum Surface (chromophore / cavity / deposit / buckling) · `GRM` = Anchor Groom v5.

| # | Group Name | `v>0.5` | `tri` | `edge` | `h_p50 / p95` (mm) | `2h_p50` (mm) | Joint / Sym | GNM Core Lock | Continuum Shape Bands | Continuum Surface Zone | Groom v5 Anchor |
|---:|---|---:|---:|---:|---:|---:|---|---|---|---|---|
| 0 | `skin` | 12,466 | 24,820 | 37,285 | 3.93 / 8.34 | 7.86 | `head` / B | Base topology + UV | Superset mask (B1–B4) | Master epidermis/dermis/cavity pass | Root projection host |
| 1 | `skin_exterior` | 11,460 | 22,636 | 34,100 | 4.06 / 8.09 | 8.13 | `head` / B | Collision/silhouette hull | **B1–B3** (contact-guarded) | Full optical/weathering budget | Scalp/neck/beard host |
| 2 | `left` | 9,068 | 17,662 | 26,723 | 3.38 / 7.99 | 6.75 | `head` / L/R | Symmetry half-space | Mirror-paired brush eval | Left asymmetry scars/dirt | L/R seed split |
| 3 | `right` | 9,068 | 17,662 | 26,723 | 3.38 / 8.00 | 6.76 | `head` / L/R | Symmetry half-space | Mirror-paired brush eval | Right asymmetry scars/dirt | L/R seed split |
| 4 | `hockey_mask` | 4,592 | 8,870 | 13,466 | 2.59 / 6.64 | 5.19 | `head` / B | Primary likeness metric mask | **B1–B3** primary edit zone | Highest pore/sebum/blood fidelity | Facial hair mask clip |
| 5 | `upper_lip` | 145 | 224 | 368 | 2.12 / 3.69 | 4.24 | `head` / B | **LOCK** + B2 contact solve | **B2/B3** capped (`\|h\|/R≤0.2`) | Vermilion blood↑, low melanin, wet film | — (hair-free guard) |
| 6 | `lower_lip` | 145 | 224 | 368 | 2.29 / 4.24 | 4.59 | `head` / B | **LOCK** + B2 contact solve | **B2/B3** capped (`\|h\|/R≤0.2`) | Vermilion blood↑, fissures/gloss | — (hair-free guard) |
| 7 | `mouth_sock` | 406 | 752 | 1,157 | 7.99 / 17.35 | 15.98 | `head` / B | **LOCK 100%** (interior liner) | **NO** (0% B3/B4) | Deep cavity AO / wet mucosa | — |
| 8 | `tongue` | 933 | 1,824 | 2,756 | 3.29 / 5.22 | 6.58 | `head` / B | **LOCK 100%** (`31+1` modes) | **NO** (scale-only if creature) | Papillae B4 micro-wet mucosa | — |
| 9 | `gums` | 1,404 | 2,376 | 3,810 | 2.65 / 7.85 | 5.30 | `head` / B | **LOCK 100%** (rigid arch seam) | **NO** (`≤0.02 mm` seam lock) | Vascular gingival mucosa + wet film | — |
| 10 | `teeth` | 1,868 | 3,280 | 5,116 | 2.01 / 3.56 | 4.02 | `head` / B | **LOCK 100%** (`80` ID modes) | Rigid arch / tusk SDF add-on | Enamel/dentin/plaque/staining (fix 2 neg UV tris) | — |
| 11 | `upper_teeth_and_gums` | 1,440 | 2,828 | 4,267 | 2.29 / 5.09 | 4.57 | `head` / B | **LOCK 100%** (maxillary rigid) | Rigid transform only | Upper arch AO + wet film | — |
| 12 | `lower_teeth_and_gums` | 1,440 | 2,828 | 4,267 | 2.14 / 4.84 | 4.28 | `head` / B | **LOCK 100%** (hinged rigid) | Rigid hinge/retraction only | Lower arch AO + wet film | — |
| 13 | `eyes` | 1,542 | 3,024 | 4,560 | 2.53 / 4.80 | 5.05 | `left_eye` / B | **LOCK 100%** (`3` ID modes) | **NO** (radius err `≤0.02 mm`) | Separate ocular shader stack | — |
| 14 | `left_eye` | 771 | 1,512 | 2,280 | 2.53 / 4.80 | 5.05 | `left_eye` / L/R | **LOCK 100%** (rigid joint) | **NO** (IPD translation only) | Cornea clearcoat + iris IBL | Lash clearance hull |
| 15 | `right_eye` | 771 | 1,512 | 2,280 | 2.53 / 4.80 | 5.06 | `right_eye` / L/R | **LOCK 100%** (rigid joint) | **NO** (IPD translation only) | Cornea clearcoat + iris IBL | Lash clearance hull |
| 16 | `eye_sockets` | 608 | 1,132 | 1,738 | 1.45 / 2.84 | 2.90 | `head` / B | **LOCK** + B2 flow transport | **NO** inside liner (guard 811 events) | Deep cavity AO, thin-skin blood/bruise | **Lash root anchor** (`≤0.11 mm` gap) |
| 17 | `eye_interiors` | 770 | 1,488 | 2,256 | 1.75 / 4.78 | 3.50 | `left_eye` / B | **LOCK 100%** | **NO** | Iris/sclera/vessel diffuse | — |
| 18 | `eye_exteriors` | 772 | 1,536 | 2,304 | 2.87 / 4.81 | 5.75 | `left_eye` / B | **LOCK 100%** | **NO** | Corneal refraction, wet Fresnel, tear meniscus | — |
| 19 | `scleras` | 480 | 864 | 1,344 | 3.18 / 4.88 | 6.36 | `left_eye` / B | **LOCK 100%** | **NO** | Fine capillary tint + sub-surface | — |
| 20 | `irises` | 290 | 528 | 816 | 1.19 / 1.50 | 2.39 | `left_eye` / B | **LOCK 100%** | **NO** | Radial stroma + limbal ring | — |
| 21 | `pupils` | 98 | 144 | 240 | 0.99 / 1.38 | 1.99 | `left_eye` / B | **LOCK 100%** (`pupils_000`) | **NO** (dilation mode only) | Pure absorber cavity | — |
| 22 | `ears` | 1,054 | 2,020 | 3,072 | 2.84 / 4.96 | 5.68 | `head` / B | Base attachment + UV | **B1–B3** (creature ears/points) | High SSS, helix AO/grime, **B4** pores | Fade/trailing wisp clearance |
| 23 | `expression_basis_left_eye` | 1,425* | 2,751 | 4,175 | 2.21 / 6.78 | 4.42 | `head` / L/R | **LOCK** soft weights (`1,919` v>0) | Smooth B1/B2 only (keep B2 flow) | Dynamic crow's-feet buckling zone | Brow/lash motion host |
| 24 | `expression_basis_right_eye` | 1,425* | 2,751 | 4,175 | 2.21 / 6.76 | 4.42 | `head` / L/R | **LOCK** soft weights (`1,919` v>0) | Smooth B1/B2 only (keep B2 flow) | Dynamic crow's-feet buckling zone | Brow/lash motion host |
| 25 | `expression_basis_mouth_nose_ears` | 6,989* | 13,676 | 20,665 | 3.79 / 7.58 | 7.57 | `head` / B | **LOCK** soft weights (`8,495` v>0) | Smooth B1–B3 w/ B2 transport | Dynamic nasolabial/glabella buckling | Beard/mustache motion host |
| 26 | `forehead_region` | 371 | 624 | 994 | 4.84 / 7.01 | 9.68 | `head` / B | Base dome | **B1–B3** (heavy ridge/dome, shell req.) | Transverse buckling, sebum↑, **B4** pores | **Hairline / scalp edge** (Uruk paint band) |
| 27 | `left_brow_region` | 152 | 242 | 393 | 3.16 / 4.85 | 6.32 | `head` / L/R | Rig motion carrier | **B1–B3** (supraorbital ridge/boss) | Ridge polish/wear + pore compression | **Left brow root anchor** |
| 28 | `middle_brow_region` | 110 | 180 | 289 | 2.78 / 4.62 | 5.57 | `head` / B | Rig motion carrier | **B2–B3** (glabella furrow shell) | Vertical corrugator buckling + grime | Unibrow / sparse bridge guard |
| 29 | `right_brow_region` | 152 | 242 | 393 | 3.16 / 4.87 | 6.32 | `head` / L/R | Rig motion carrier | **B1–B3** (supraorbital ridge/boss) | Ridge polish/wear + pore compression | **Right brow root anchor** |
| 30 | `left_temple_region` | 62 | 89 | 150 | 6.64 / 9.69 | 13.28 | `head` / L/R | Base skull anchor | **B1–B2** (width/hollows) | Thin skin, veins, **B4** pores | **Left low fade / temple wisps** (B3) |
| 31 | `right_temple_region` | 62 | 89 | 150 | 6.65 / 9.69 | 13.29 | `head` / L/R | Base skull anchor | **B1–B2** (width/hollows) | Thin skin, veins, **B4** pores | **Right low fade / temple wisps** (B3) |
| 32 | `left_orbital_region` | 668 | 1,242 | 1,910 | 1.70 / 3.09 | 3.39 | `head` / L/R | **LOCK** blink kinematics | **B2** soft frame only; **NO** harsh B3 | Thin dermis (blood/melanin), tear sheen | **Left upper/lower lash + brow skirt** |
| 33 | `right_orbital_region` | 668 | 1,242 | 1,910 | 1.70 / 3.09 | 3.39 | `head` / L/R | **LOCK** blink kinematics | **B2** soft frame only; **NO** harsh B3 | Thin dermis (blood/melanin), tear sheen | **Right upper/lower lash + brow skirt** |
| 34 | `left_zygomatic_region` | 105 | 168 | 272 | 3.94 / 6.90 | 7.89 | `head` / L/R | Base malar frame | **B1–B2** (Elba/Troll width fix) | Malar blush, spec polish, freckles, **B4** | Upper beard cheek-line fade |
| 35 | `right_zygomatic_region` | 105 | 168 | 272 | 3.97 / 6.95 | 7.94 | `head` / L/R | Base malar frame | **B1–B2** (Elba/Troll width fix) | Malar blush, spec polish, freckles, **B4** | Upper beard cheek-line fade |
| 36 | `nose_region` | 889 | 1,654 | 2,544 | 2.09 / 3.31 | 4.18 | `head` / B | Base alar/tip frame | **B1–B3** (bridge/snout/crushed troll) | High sebum, deep pore cavity (alæ), **B4** | — (hair-free guard) |
| 37 | `left_parotid_region` | 125 | 203 | 327 | 6.36 / 7.72 | 12.72 | `head` / L/R | Jawline anchor | **B1–B2** (bigonial width/angle) | Transitional melanin/grime, coarse pores | **Sideburn → beard transition** |
| 38 | `right_parotid_region` | 125 | 203 | 327 | 6.33 / 7.69 | 12.66 | `head` / L/R | Jawline anchor | **B1–B2** (bigonial width/angle) | Transitional melanin/grime, coarse pores | **Sideburn → beard transition** |
| 39 | `left_infraorbital_region` | 142 | 233 | 374 | 3.04 / 5.75 | 6.08 | `head` / L/R | Lid-cheek junction | **B2** smooth tear-trough | Thin skin vascular shadow, eye bags, **B4** | — |
| 40 | `right_infraorbital_region` | 142 | 233 | 374 | 3.04 / 5.77 | 6.09 | `head` / L/R | Lid-cheek junction | **B2** smooth tear-trough | Thin skin vascular shadow, eye bags, **B4** | — |
| 41 | `left_cheek_region` | 182 | 307 | 488 | 4.79 / 7.60 | 9.59 | `head` / L/R | Base volume | **B1–B2** (hollows/buccal fat) + **B3** shell | Freckles, scars, war paint, **B4** pores | **Mid-cheek beard density gradient** |
| 42 | `right_cheek_region` | 182 | 307 | 488 | 4.80 / 7.61 | 9.59 | `head` / L/R | Base volume | **B1–B2** (hollows/buccal fat) + **B3** shell | Freckles, scars, war paint, **B4** pores | **Mid-cheek beard density gradient** |
| 43 | `upper_lip_region` | 338 | 592 | 929 | 2.55 / 4.11 | 5.11 | `head` / B | Philtrum + smile frame | **B2–B3** (contact-clamped near `upper_lip`) | Philtrum highlight, lip-margin blood, **B4** | **Mustache root anchor** |
| 44 | `lower_lip_region` | 372 | 660 | 1,031 | 2.67 / 4.40 | 5.34 | `head` / B | Jaw-lip frame | **B2–B3** (contact-clamped near `lower_lip`) | Labiomental crease AO, **B4** pores | **Soul-patch / lower beard anchor** |
| 45 | `chin_region` | 136 | 224 | 359 | 4.85 / 6.71 | 9.70 | `head` / B | Base symphysis | **B1–B2** (chin drop/projection, Troll +25 mm) | Coarse pores, polish/scar, **B4** | **Primary graying beard mass** (20–55% low-pigment) |

*\*Groups 23–25 carry soft `[0,1]` weights; counts shown are `v > 0.5` (`1,919` / `1,919` / `8,495` with `v > 0`).*

---

## Key Pipeline Implications for Neon & Astra

1. **Freeze the GNM Parametric Core (`#5–#21`, `#23–#25`, `#32–#33`)**: Never run unconstrained SDF brushes or CLIP/diffusion vertex warps across eyeballs, eye sockets, teeth, gums, tongue, or raw lip margins. Express **identity** on those groups strictly through GNM's parametric controls + B2 rigid arch/hinge seating, and **motion** through B2 diffeomorphic flow transport (`0` inversions, `0.121 mm` blink split).
2. **Focus Continuum Shape Bands 1–3 on the High-Error Frame (`#4`, `#22`, `#26–#31`, `#34–#45`)**: That is where GNM PCA loses `8–21 mm` (cheeks, jaw, forehead, brow, nose, chin, ears) and where **B1 pinned adaptive subdivision + analytical silhouette shell** fixes the `0%` Nyquist deficit for `2–10 mm` ridges/wrinkles (`0.00033 px` CPU outline error).
3. **Use Group IDs—Not Stacked UVs—for Continuum Surfaces**: Because the 41 UV islands reuse `[0,1]²` per material (and `teeth` has 2 negative-area UV tris), drive chromophores/cavities/deposits/buckling via **material/group routing** (`skin` chart is clean with `0` inversions).
4. **Target CLIP/Diffusion Guidance at the Exact PCA Null-Space**: Because **90.07%** of GNM's identity variance sits in just **10** modes (PR `4.27`), unregularized landmark fitting already gets `97%+` on seen landmarks while regressing on holdouts (Hemsworth `-1.4%`). Feed CLIP/Diffusion **multi-view residual gradients** into the **B1–B3 Continuum Shape parameters** (not raw vertices), anchored by GNM's locked core so identity likeness improves **without** breaking blinks, teeth, or Groom v5 root seats.
5. **Rebind Groom v5 Post-Transport (`#1`, `#16`, `#26–#31`, `#37–#38`, `#41–#45`)**: Store roots in GNM source chart IDs + barycentrics carried through B1 subdivision and B2 expression transport (`≤0.15 mm` seat error; B3 lash gap `0.110 mm`). Remember the neck/shoulder stump (`y=66 mm`) requires **B4** collars/armor outside GNM.
