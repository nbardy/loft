# Sprint Ledger, Pending Engineering & Research Tracker + Timelapse Protocol

**Last Updated:** 2026-12-26  
**Hub:** [`README.md`](README.md) · **Timelapse Archive:** [`timeline/`](timeline/)  
**Core Invariant:** `0 LOC` modified in `crates/` across all sprints; all milestones recorded with matched-head renders in [`timeline/frames/`](timeline/frames/).

---

## 1. Completed Sprints (S1 → S5)

| Sprint | Date | Scope & Team | Headline Verified Results | Key Deliverables |
|---|---|---|---|---|
| **S0 — VERA / `glslViewer` & GNM Audit** | 2026-12-25 | Main + Codex 6.3 Astra review | Rejected `glslViewer`/`gsplat` integration (Loft `loft-tools` + WASM/WebGPU ahead); selected Apache 2.0 Google GNM v4 (17.8k verts, 383 raw expressions, 46 vertex groups, 7 UDIMs) over MHR/OpenRigLogic for faces. | [`01_vera_glslviewer_and_loft_tools.md`](../2026-12-25_vera_gnm_strategy/01_vera_glslviewer_and_loft_tools.md), [`02_gnm_mhr_openriglogic_integration.md`](../2026-12-25_vera_gnm_strategy/02_gnm_mhr_openriglogic_integration.md) |
| **S1 — Wave 1 Frontier (12 Exps)** | 2026-12-25 | 12 Neon+Helium agents | First live 249 FPS Loft Metal GPU GNM (`exp06`); answered Claude’s 3 questions (v3→v4 bridge, Jacobian failure order, 88% human-biomechanics proof, Kolmogorov moving-contact barrier). | [`04_12_agent_experiment_results.md`](../2026-12-25_vera_gnm_strategy/04_12_agent_experiment_results.md), [`out/gnm_frontier_12/`](../../out/gnm_frontier_12/) |
| **S2 — Wave 2 Deep Swarm (12 Lanes × 3 = 36 Exps)** | 2026-12-25 | 12 Neon+Helium lanes | `lane02` `0.116 ms` live WGSL rigid jaw/cornea/tusk contact (`0` cornea pokes); `lane03` 48k triangle-bound Marschner groom (`0` root detach, exposed additive see-through skull bug); `lane04` 100-orc `3.45 ms` crowd (`5.79 MB` gz9); `lane06` diffeo RK4 wrap (`0` flips); `lane08` BioSkin inversion; `lane09` `+760`-tri lip subdiv (`-71.7%` bend); `lane11` CoR/DQS skinning. | [`05_wave2_36exp_master_synthesis.md`](../2026-12-25_vera_gnm_strategy/05_wave2_36exp_master_synthesis.md), [`out/gnm_wave2/`](../../out/gnm_wave2/) |
| **S3 — AAA Bald Face Sprint** | 2026-12-25 | 4 iterative look-dev rounds | Built 3 Canonical Flattened `512²` GNM Head Atlases (`AnatomyPrior`, `LangerFlow`, `TissueBaseline`), live expression compression `strain`, BioSkin Beer-Lambert → OpenPBR channels, 3 lighting rigs, ear backlit glow, calibrated teeth (`0` black stripes); **`5.156 ms` steady-state M4 Metal p50** (`1024²`). | [`out/aaa_face_sprint/REPORT.md`](../../out/aaa_face_sprint/REPORT.md), [`before_vs_after_aaa.webp`](../../out/aaa_face_sprint/before_vs_after_aaa.webp) |
| **S4 — Unified Hero + Claude Opus 33-Item Fix Wave** | 2026-12-26 | 6 Helium + `claude -p --model opus` + 5 Helium fixers | Killed ghost skull/chin via depth-tested solid core + front-only fringe; fixed all **33 Opus P0/P1/P2 bugs** (Chiang reflectance albedo, separate `L_key`/`L_env`, 16-CP KD-tree collision `0.00%` buried scalp/topknot/braids, `RimLight` killing nose frosting, pure-Schlick cornea `pupil = 0.00002` linear, sphere-fit `r_iris = 0.356`, 3-mip `1024²` atlas, 3-MRT irradiance-only Burley SSS, Khronos PBR Neutral, `2048²→1024²` linear SSAA). Exposed wirey `0.5` cutout hair & `37.5 ms` hair raster cost. | [`out/aaa_hero_unified/REPORT.md`](../../out/aaa_hero_unified/REPORT.md), [`CLAUDE_OPUS_REVIEW.md`](../../out/aaa_hero_unified/CLAUDE_OPUS_REVIEW.md) |
| **S5 — Astra Ultra Reviews + 5-Lane Frontier Math & P0 Swarm + Opus Merge Gate** | 2026-12-26 | 2× Astra `ultra` + 3× Astra `xhigh` + 2× Helium + `claude -p --model opus` | **2 Ultra Audits:** caught incompatible `exp06`/`lane01`/`lane02` bakes (`6.45 mm` jaw error, `53` Orc dental crossings), `96.8%` buried lashes, Python descending `smooth()`, and produced 8 frontier math bets. **5-Lane Swarm:** **Lane A** proved 2nd-antiderivative `H_θ(u)` lock visibility (`9/9` CPU gates, `0.0028` hairline MAE, `0.109%` Chiang LUT, `0/392` inward lashes, live M4 `comb_guides 0.15 ms`, `resolve 6.1 ms`, exposed `20.5 ms` atomic deep-shadow hotspot); **Lane B** proved Directional Determinant Flesh (`1,514 → 0` flips, `15/15` `< 1%` volume, `1.256×` bulge) & honestly falsified vertex-only Piola kernel (`3.62 mm` tri depth); **Lane C** invented GGX-corrected 2-node arcsine quadrature (`12/12` gates, `0.326%` dark-skin zoom drift `40×` cut, `94.94%` highlight RMSE win) + `0.164 ms` conserved dermal blood PDE (`1.56e-7` drift); **Lanes D & E** authored SHA-256 coherent rig baker, `0.049°` Rodrigues frames, alternating 9-crossing plait, `21 MiB` compact 3-mip atlas, exact RGB Burley CDF (`2.2e-16` invariance). **Opus Merge Gate** logged exact 7 P0 + 11 P1 merge fixes & 7-buffer `actor` packing. | [`10_ASTRA_ULTRA_ENGINEERING_REVIEW.md`](../2026-12-25_vera_gnm_strategy/10_ASTRA_ULTRA_ENGINEERING_REVIEW.md), [`11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md`](../2026-12-25_vera_gnm_strategy/11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md), [`12_FINAL_OPUS_MERGE_GATE_REVIEW.md`](../2026-12-25_vera_gnm_strategy/12_FINAL_OPUS_MERGE_GATE_REVIEW.md), [`out/astra_frontier_sprint/`](../../out/astra_frontier_sprint/) |
| **S6 — 9-Lane Astra Ultra Wave 1+2 + M08 Unified Hero + Paper Kill-Tests** | 2026-12-26 | 9× Astra `ultra` (~2.5M tokens) + 4× Neon/Helium subagents | **E0 + Hair v2 + R4 Continuum + M08 v2 Live M4 Metal:** Lane 1 passed 8/8 E0 gates (`7/8` actor buffers, `21 MiB`, `0.0000 mm` drape, `0` Orc dental crossings, `0.439°` gaze); Lane 2 cut shadow visits `21.43×` (`deep_opacity` `20.52 → 3.05 ms` contended) + built layered chestnut scalp parting & translucent stubble (`0/0` buried lashes); Lane 3 & Lane 7 ran real-photo + official `BioSkin.pt` spectral calibration across 41 crops (`+20.2/+24.1 dB` deficits, `2.47×` dark lip split); Lane 4 built 100% image-free Causal Continuum Face Skin (`85.09%` spectral MSE cut, Weta-grade Orc); **M08 v2 Unified Hero** ran `21/21` `det: true` at **`28.81 ms` p50 contended** (`1.50×` faster than Stage 4 `43.15 ms`; Weta Orc `16.32 ms`), independently audited at **`6.2/10` overall / `7.2/10` 1:1 macro / `6.9/10` Orc** (holding ship gate on Orc lip/tusk polygon spike, left-temple hair gaps, `--zero-contention` timing). **Frontier Paper Gates:** Lane 7 fixed Cook #1's `212 → 0` negative `f16` diagonals + `0/800` within-group violations + `6,400/6,400` Naga WGSL parity; Lane 5 solved R1 convergence (3–8 sweeps, `294 → 0` `e22` flips, proved 3 crossed-lip Orc puckers); Lane 6 killed multi-bounce renewal (`+13.7%` RMSE) while proving NNLS scar/hairline parting (`0` scar roots); **Lane 8 KILLED Vascular Pumping** (`0.0159 ΔE₀₀`, `45×` below visible); **Lane 9 KILLED Cook #3 Gaussian theorem** (**Gardashov 2011** exact prior-art collision to `5.55e-16` + `1/20` non-Gaussian). Archived 11 publication plates + scripts in `paper_figures/`. | [`13_ASTRA_ULTRA_9LANE_COOK_REPORT.md`](../2026-12-25_vera_gnm_strategy/13_ASTRA_ULTRA_9LANE_COOK_REPORT.md), [`paper_figures/`](paper_figures/), [`timeline/`](timeline/), [`out/astra_ultra_cook_6/`](../../out/astra_ultra_cook_6/) |

---

## 2. Pending Engineering Sprints (E0 → E4)

Full technical specs & line-level bug tables live in [`03_ENGINEERING_EXECUTION_PLAN.md`](03_ENGINEERING_EXECUTION_PLAN.md) and [`02_STDLIB_VS_EXPERIMENTAL_ARCHITECTURE.md`](02_STDLIB_VS_EXPERIMENTAL_ARCHITECTURE.md).

| Milestone | Status | Priority | Goal & Hard Exit Gate |
|---|---|---|---|
| **E0 — Merge-Gate Fixes & Single Coherent Baker** | **NEXT UP** | **P0** | Fix all **7 P0 + 11 P1** Opus merge-gate bugs (`duv_dy.x` typo, double-rotated gaze iris, hair linear depth, uncentered drape SVD `y_mean = 0`, specular wrinkle hook, cm→mm scaling, `actor` packed to **7 storage buffers**), run Lane D & E disk bakes under one SHA-256 manifest, and replace Lane A’s `21 ms` global-atomic `deep_min`/`deep_sum` with `< 1 ms` tiled/box deep opacity + per-knot lighting (`59.5k → 33.9k`). **Gate:** `0.000 mm` neutral drape, `0` Orc dental crossings, `20°` gaze pupil-apex `< 0.5°`, `loft check` `ok: true` (`<= 8` storage buffers). |
| **E1 — Real Authored Groom & Hero Human Asset Pipeline** | Pending | **P0 (Visual #1)** | Retire procedural Python hairstyles (`build_grooms_v2.py` scalp/beard); adapt [`tools/loft-verify/mhr/curves.py`](../../tools/loft-verify/mhr/curves.py) to import **one real artist-authored Blender / USC-HairSalon hairstyle** into Lane A’s 3-scale `H_θ(u)` lock engine, splat `--groom-roots` follicle density directly from imported roots, and author one sculpted hero human identity (`0.5–15 mm` asymmetry) + genuine Duchenne smile (eyes/lids crinkling). **Gate:** Passes clay-first silhouette + hairline 1:1 review. |
| **E2 — Certified `< 10 ms` Single Human Hero on M4 Metal** | Pending | **P0** | Unify Lanes A + C + D + E into **one single lit Human Hero** (`9.6 ms` budget @ `1024²`), verify progressive bring-up (bald 3-rig → hair → wrinkles), capture **exclusive `--zero-contention`** Apple M4 Metal profile (`p95 <= 10.0 ms`), append canonical frame **`m08_e2_human_hero.webp`** to `timeline/`, and pass blind quality review. |
| **E3 — Multi-Identity, Orc Hero & `~/git/skyrim_max/` Lip Integration** | Pending | **P1** | Add genuinely distinct 2nd human identity (separate GNM identity PCA + distinct groom + calibrated dark-skin lighting), canonical Orc hero (refitted jaw `0` dental crossings, sharp per-pixel scar, true alternating 3-strand plait), and hand Lane B’s `directional_flesh_teacher.py` to `~/git/skyrim_max/` as post-`e22.py` inversion repair (splitting muscle ring vs. contact first). Append **`m09_e3_hero_roster.webp`** to `timeline/`. |
| **E4 — Clean Promotion to `stdlib/` + `experimental_lib/` on `main`** | Pending | **P1** | Land 4 clean Cambium PRs establishing `stdlib/groom/` + `stdlib/materials/` upgrades + `stdlib/rig/` + `experimental_lib/{gnm,mechanics,hemodynamics,optics}/` + `tools/loft-verify/groom/` with `0 LOC` in `crates/` and green `tools/check.sh full`. |

---

## 3. Pending Research Directions (Flagship Papers & Moonshots)

Full mathematical formulations, ablations, kill criteria, and cross-system Loft synergies live in [`04_FRONTIER_RESEARCH_AND_PAPERS_PLAN.md`](04_FRONTIER_RESEARCH_AND_PAPERS_PLAN.md) and [`11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md`](../2026-12-25_vera_gnm_strategy/11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md).

### Tier 1 — 3 Flagship Publishable Paper Tracks (Post-E2)
1. **R1 (SIGGRAPH / TOG — Mechanics): *Exact Directional Determinant-Constrained Finite-Strain Soft Tissue & Anchor-Feasibility Preprocessing***
   - **Already proved:** `1,514 → 0` inverted tets, `15/15` exact `< 1%` patch volume, `1.256×` lateral expansion, weighted set-cover feasibility for all-held tets.
   - **Next experiment:** Split active orbicularis ring (`:368`) vs. contact (`:374`) in `directional_flesh_teacher.py`, couple as a post-`e22.py` repair stage with `~/git/skyrim_max/` to keep `15/15` mouth opening alongside `0` inversions.
2. **R2 (HPG / EGSR / SIGGRAPH — Real-Time Fiber Optics): *Analytic 2nd-Antiderivative Projected Lock Visibility & Correlated Directional Gap Antialiasing***
   - **Already proved:** `0.0028` hairline MAE, `0.0020–0.0029` CPU joint two-ray directional gap error (`10×` under gate), `0.80%` subpixel drift, live M4 `comb_guides 0.15 ms`, `resolve 6.1 ms`.
   - **Next experiment:** Port the CPU joint same-span $(H, H')$ two-ray estimator to GPU (closing the GPU quadrant-product `0.0864` gap), add **Idea #2 NNLS Inverse Grooming from Correlated Empty Space**, and benchmark across hair, animal fur, grass, and woven threads.
3. **R3 (EGSR / JCGT / SIGGRAPH Talks — Appearance): *Exact-Arclength Micro-Buckling with Analytic GGX-Corrected 2-Node Arcsine Quadrature***
   - **Already proved:** `94.94%` highlight RMSE win over Gaussian, `0.326%` dark-skin zoom drift (`40×` cut), `0.000229%` arclength error, `0` rigid rotation activation, live M4 `min = 2.17 ms`.
   - **Next experiment:** Generalize across Loft Continuum Materials (cloth micro-creases, leather buckling, dark-albedo zoom stability) and verify live GPU float32 complex-pair parity vs. CPU float64.
4. **R4 (Generative-Art / Demoscene × BioSkin Calibration Teacher): *Scan-Calibrated 100% Image-Free Causal Continuum Face Skin***
   - **Core idea:** Invert ~20–50 diverse real portraits/scans offline onto GNM’s flattened `UDIM 1001` space purely as a **statistical calibration teacher** (extracting per-region multi-scale PSDs, cross-channel melanin/blood/pore/oil correlations, two-tone lip ratios, and `0.5–15 mm` asymmetry spectra), then synthesize **100% image-free causal Continuum skin** (meso-anatomy SDFs, branching micro-capillaries, UV photodamage history, sebaceous pore ecology + Lane C buckling, follicle/vellus emergence) calibrated to match real human biology — zero shipped textures at runtime, generalizing natively to Orcs, Elves, aging, and curses!

### Tier 2 — Moonshot Research Backlog
- **M1 — Renewal-Theory Non-Exponential Lock Transport** (`R_λ = D + E S (I - G S)⁻¹ B` from collision-conditioned free paths `X_c = X_u'/X_u'(0)` for translucent blonde & backlit hair edges).
- **M2 — Conserved Exponential-Split Graph Transport Coupled to Real Contact Pressure** (`0.164 ms` GPU solver already proven — couple to real volumetric flesh pressures, plus reuse for cloth sweat/wetness wicking, burn/heat conduction, ink bleed, and magic spread).
- **M3 — Metamer-Aware BioSkin Story Editing** (explicit uncertainty envelopes across dark skin’s `4,126×` blood/melanin nullspace when applying curses, paleness, scars, or narrow-band magic lighting).
- **M4 — Triangle-Level Incompressible Piola Contact Kernels** (revisiting Idea #2 with edge/interior triangle witnesses & smooth fold constraints to eliminate the `3.62 mm` vertex-only failure).
- **M5 — Real-Scan BioSkin Injection (`lane08` → `FaceAtlas_2048`) & MHR→GNM Full-Body Pose-Corrective Distillation** (one public high-res scan inverted into editable biological layers + Apache 2.0 MHR body correctives transferred onto GNM Body Preview).

---

## 4. Canonical Same-Head Timelapse Protocol (`timeline/`)

To guarantee a clean, comparable **quality-over-time timelapse** on the exact same GNM Human & Orc heads across every future commit/milestone:

### Locked Canonical Shot Spec (Use for ALL Future Snapshots `m08+`)
- **Resolution:** `1024×1024` (downsampled from `2048×2048` in linear light if SSAA enabled), sRGB WebP `quality=92`.
- **Canonical Human Portrait Camera:** `yaw = -0.24 rad`, `pitch = 0.04 rad`, `aim = (0.0, 28.5, 3.5) cm`, `half_h = 16.8 cm`, `Rig 0 Studio Softbox`, Human Smile pose.
- **Canonical Orc Portrait Camera:** `yaw = +0.28 rad`, `pitch = 0.03 rad`, `aim = (0.0, 28.6, 2.8) cm`, `half_h = 17.8 cm`, `Rig 0 Studio Softbox`, Orc Snarl pose.
- **Companion 1:1 Native Crop (`512×512` unscaled):** Eye/lash + hairline + smile crop archived alongside each portrait milestone starting at E0.

### How to Append a New Milestone Snapshot (30 Seconds)
1. Copy the new canonical `1024×1024` render into `agent_notes/2026-12-26_character_engine_master/timeline/frames/human_m08_e0_integrated.webp` (and/or `orc_m07_...webp`).
2. Add one entry to `timeline/manifest.json` (`id`, `date`, `sprint`, `label`, `metrics`, `git_sha`, `file`).
3. Run:
   ```sh
   ~/.local/bin/agent-build --light --cpu-cores 1 uv run --no-project --with pillow \
     python agent_notes/2026-12-26_character_engine_master/timeline/build_timelapse.py
   ```
   This regenerates `evolution_human_strip.webp`, `evolution_orc_strip.webp`, `evolution_master_sheet.webp`, `evolution_human_timelapse.webp`, and `evolution_orc_timelapse.webp` deterministically, ready to commit alongside the milestone PR!
