# Wave 4 (Lanes 16–21), M10 Unified Hero, Lane 22 & Overnight Wave A (Lanes 23–26) Checkpoint Report

**Date:** 2026-12-27  
**Constraint Compliance:** `0 LOC` in `crates/`; zero edits to `stdlib/`, `scenes/`, or any unrelated tracked file.  
**Live GPU Platform:** Apple M4 Metal (`target/lab/loft`), every scene offline-checked (`wgsl-check --forbid-holes`, `loft check --offline --json`, 100% `det: true`, `<= 8` storage buffers/stage).

---

## 1. Wave 4 Completed (6 Astra Ultra Lanes `16–21` + 3 Complete Paper Manuscripts)

| Lane | Focus | Headline Verified Result | Archived Deliverables |
|---:|---|---|---|
| **16** | Hair Engine v4 (`m10_unified_hero`) | `680` single hairline hairs (`1.99 → 5.65 mm` feather), right-brow smudge `0%`, `768/768` full-arch upper lashes `<= 0.199 mm` (`0/0` pokes), rim p99 cut `3.3×` (`0.604 → 0.183`), `73/73` `det: true`. | Integrated in M10 (`29_m10_hero_showcase.webp`) |
| **17** | M10 Duchenne Skin, Fill Shadows & Age-70 v2 | Lower-lid Duchenne rise `0.27 → 1.30 mm`, Dark forehead p99 `157.5 → 110.5`, real `1536²` fill-shadow pass, Fair cheek bullseye `2.82 → 0.69`, `9.34 mm` Age-70 geometry (`temple 4.41 / jowl 7.22 / chin 5.91 mm`), Orc midline seam `34.28 → 0.21`. | Integrated in M10 (`29_m10_hero_showcase.webp`) |
| **18** | **Paper #1 Manuscript (SIGGRAPH/TOG)** | Complete `54 KB` manuscript + `8` verified tables (`233/233` numbers) + **live M4 Metal 3D GNM Orc A/B** (`recolor = 0.170 ms` min / `0.228 ms` p50). | [PAPER_1_MICRO_CAVITY.md](../2026-12-26_character_engine_master/papers/PAPER_1_MICRO_CAVITY.md), [24_lane18_cavity_hero_ab_metal.webp](../2026-12-26_character_engine_master/paper_figures/plates/24_lane18_cavity_hero_ab_metal.webp) |
| **19** | **Paper #2 Manuscript (SIGGRAPH/SCA)** | Complete `59 KB` manuscript + `PARTNER_HANDOFF_V2.md` + Run 6 continuous-contact repair (`294 → 0` flips, `15/15` vol, `0.898 → 0.000 mm` dense depth, `208 → 0` lip crossings, Hybrid `-6.93%` energy). | [PAPER_2_DIRECTIONAL_FLESH.md](../2026-12-26_character_engine_master/papers/PAPER_2_DIRECTIONAL_FLESH.md), [PAPER_2_PARTNER_HANDOFF_V2.md](../2026-12-26_character_engine_master/papers/PAPER_2_PARTNER_HANDOFF_V2.md), [25_lane19_r1_partner_visual_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/25_lane19_r1_partner_visual_proof.webp) |
| **20** | **Paper #3 Manuscript (EGSR/JCGT)** | Complete `27 KB` manuscript; Clamped 2-Node Hermite crushed opposed `±75°` grazing drift `5.73% → 0.00231%`, `24/24` HDR cells `99.9981%` RMSE win vs Gaussian, **live M4 Metal `0.340 ms` min / `0.713 ms` p50**. | [PAPER_3_BUCKLING_EGSR.md](../2026-12-26_character_engine_master/papers/PAPER_3_BUCKLING_EGSR.md), [27_lane20_buckling_v2_metal_1024.webp](../2026-12-26_character_engine_master/paper_figures/plates/27_lane20_buckling_v2_metal_1024.webp) |
| **21** | **Frontier Bets #6 & #7 Kill-Tests** | **Rank #6 Self-Contacting Skin-Fold Material Transport = PASS** (`6/6` gates, `8` states `0.21 µm` RMS `>= 69×` vs pose-only; `16` states `0.06 µm` `>= 300.3×`); **Rank #7 Tear-Film Caustics = KILL** (`0.763%` visibility `< 20%`). | [28_lane21_rank6_pass_rank7_kill.webp](../2026-12-26_character_engine_master/paper_figures/plates/28_lane21_rank6_pass_rank7_kill.webp) |

---

## 2. M10 Unified Hero Live Apple M4 Metal & Claude Opus Audit

- **Live M4 Metal (`1024×1024`, contended):** M10 Human `12.73 ms` min / `20.43 ms` p50 (`22` passes, `actor = 5.13 ms` min); M10 Orc `6.24 ms` min / `13.39 ms` p50 (`14` passes, `actor = 3.74 ms` min).
- **Claude Opus Audit ([CLAUDE_OPUS_M10_AUDIT.md](CLAUDE_OPUS_M10_AUDIT.md)):** **`6.7 / 10` overall (`+0.3` vs M09 `6.4/10`)**:
  - Fair Studio `6.5` (`+0.3`), Dark Studio `6.7` (`+0.4`), Aged 70 `6.0` (`+0.6`), **1:1 Macro Eye/Smile `7.3` (`+0.3`)**, Orc Weta `6.9` (`-0.2` regression on smooth Orc lips).
  - **Hold blockers fed directly into Wave B:** Crown/ear scalp holes (`B3`), Orc smooth pool-ring lips (`B2`/`C1`), identical round PCA human skulls (`B1`), single swept groom reused across all men (`B3`), bare floating neck stump & synthetic 3-point viewer box (`B4`).

---

## 3. Lane 22 & Overnight Wave A (4 Astra Ultra Lanes `23–26` — Continuum Shapes & General Surface Engine)

| Lane | Focus | Headline Verified Findings | Archived Plates |
|---:|---|---|---|
| **22** | 4-Scale Causal Continuum Shape Engine (6 targets) | `4/4` WGSL, `6/6` standalone `.loft` scenes (`48/48` `det: true`, max `7` buffers, `0` inverted tris / pokes / crossings), `4.45–46.15×` Band 2 & `3.17–24.07×` Band 3 shape-power gain. Live M4 Metal (`contended=False`): Dark Lean `20.35 ms` min, Cave Troll `23.61 ms` min; visual audit caught Band-4 cross-hatch relief, flared male jaws, and rectangular creature mouths for Wave B. | [30_lane22_continuum_shape_roster_clay.webp](../2026-12-26_character_engine_master/paper_figures/plates/30_lane22_continuum_shape_roster_clay.webp) |
| **A1 (#23)** | Multi-Scale Tubular-Neighborhood SDF Shape Math | `5 × 4` archetypes/expressions (`496,400` skin tri cases in `f64`): direct offset **`17,654` reversals → `0` guarded reversals**, `0` foldovers, `min det = 0.7942`, `||∇Φ|| ∈ [1.000, 1.0054]`, normal err `3.60e-16`, curvature err `1.07e-14/mm`, `96/96` SDF-coupled `228 B` cavity replays PASS. | [31_wave_a1_sdf_surface_math_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/31_wave_a1_sdf_surface_math_proof.webp) |
| **A2 (#24)** | Inverse Reference Shape Fit (All 7 Real References) | Diagnosed why M09/M10 Dark missed Idris Elba (**`+16.44 mm` cheekbones, `+20.54 mm` submalar, `+17.75 mm` jaw too wide** at 63 mm IPD); PCA + Multi-Scale SDF cut errors to **`-0.12 / +0.24 / +0.14 mm`** (`8.83 → 1.20 eq. mm`, `82.0% → 97.1%`). Gains across all 6: Hemsworth `73.5% → 97.0%`, Freckled `71.6% → 88.8%`, Mordor Orc `87.0% → 98.2%`, Uruk-hai `82.1% → 95.3%`, Cave Troll `94.0% → 99.6%`. | [32_wave_a2_ref_shape_fit.webp](../2026-12-26_character_engine_master/paper_figures/plates/32_wave_a2_ref_shape_fit.webp), [33_wave_a2_dark_elba_diagnosis.webp](../2026-12-26_character_engine_master/paper_figures/plates/33_wave_a2_dark_elba_diagnosis.webp) |
| **A3 (#25)** | General Species-Agnostic Continuum Surface Engine | **ONE WGSL shader (`0` species tokens, `2/2` `det: true`, max `2` scheduled storage buffers)** renders **9 materials** (Velvet Dark `p99=93.31`, Fair Freckles, Mordor Ash, Uruk-hai flaking White Hand chalk, damp Cave Troll rhino fissures, Hammered Riveted Iron over Leather, Aged Skin, Worn Bronze, Stone). White-furnace max `0.6928 <= 1.00`, reciprocity `0` across `68,160` pairs, `228 B` parity `3.07e-6 pp`, grazing drift `0.00674%`. **Live M4 Metal (`1536×1024`): all 27 RGB Cholesky cavity solves `recolor = 0.134 ms` min / `0.167 ms` p50.** | [34_wave_a3_general_surface_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/34_wave_a3_general_surface_proof.webp), [35_wave_a3_general_surface_metal.webp](../2026-12-26_character_engine_master/paper_figures/plates/35_wave_a3_general_surface_metal.webp) |
| **A4 (#26)** | Adversarial Red-Team Auditor & `WAVE_B_ADVERSARIAL_SPEC.md` | Pinned adaptive Loop (`43,580` verts vs `70,956` uniform) yields **`0` new disjoint contacts vs `68` ordinary Loop** (`14.1% → 66.2%` 10 mm fidelity; proves why `2–10 mm` needs a GPU silhouette shell); discovered **linearized Jacobian Troll blink hides `12.03–24.42 mm` depth split whereas finite diffeomorphic warp `F(p+d)` gives `0.00 mm`**; caught `63` additive Troll roar lip contacts and Hair v4's `32,329/32,768` span cliff (`439` spare). | [WAVE_B_ADVERSARIAL_SPEC.md](WAVE_B_ADVERSARIAL_SPEC.md), [36_wave_a4_redteam_audit.webp](../2026-12-26_character_engine_master/paper_figures/plates/36_wave_a4_redteam_audit.webp), [37_wave_a4_seven_references_evidence.webp](../2026-12-26_character_engine_master/paper_figures/plates/37_wave_a4_seven_references_evidence.webp) |

---

## 4. Next Up (Running Now): Wave B (`Lanes 27–30`) → Wave C (`Lanes 31–34`)

- **Wave B (4 parallel Astra Ultras running now):**
  - `B1 (#27)`: Pinned Adaptive Loop `43.6k` + Ambient Diffeomorphic Macro/Meso Shapes (fixing all Opus mm-level critiques) + Conservative-Coverage GPU Silhouette Residual Shell (`<= 0.20 px` p95 at `λ = 2..100 mm`).
  - `B2 (#28)`: Finite Diffeomorphic Expression Transport `F(p+d)` + Rigid SE(3) Arches + Active Contact Seal (`24.42 → <= 0.25 mm` Troll blink depth, `63 → 0` Troll roar lip crossings, smooth teeth + gums + vertical lip creases).
  - `B3 (#29)`: General Multi-Style Groom Engine v5 (dynamic span paging past `32,768`, `0` scalp holes, 5 genuinely opposed silhouettes: Afro fade + silver beard, choppy Fair, wavy Heroine, straggly Mordor Orc, matted Uruk-hai locks + flush seated lashes).
  - `B4 (#30)`: Procedural Clothed/Armored Bust Collars (White crew tee, Dark jacket, Forged-iron/leather LOTR armor, Cave Troll shoulder hump) + 6-Lobe Structured HDR IBL with locked corneal reflections & reference framing.
- **Wave C (`Lanes 31–34` after Wave B live Metal verification):** M11/M12 Grand Unified 6-Hero Roster (`C1`), Complete Submission-Grade **Paper #4: Multi-Scale Continuum Shapes** (`C2`), `stdlib/` vs `experimental_lib/` Generalization Blueprint (`C3`), and Final Adversarial Red-Team + Claude Opus Calibration Audit (`C4`).
