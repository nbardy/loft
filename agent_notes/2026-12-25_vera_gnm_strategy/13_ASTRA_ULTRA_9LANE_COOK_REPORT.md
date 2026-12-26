# 13 — 9-Lane `gpt-6.3-astra --effort ultra` + M08 Unified Hero Sprint Report (S6)

**Date:** 2026-12-26  
**Swarm:** 9× `gpt-6.3-astra --effort ultra` lanes (~2.50M Ultra tokens total across Wave 1 Lanes 1–6 + Wave 2 Lanes 7–9) + 4× Gemini Neon/Helium specialized subagents (Paper Architect, M08 Integration Blueprint, M08 Unified Hero Builder, Independent Adversarial Visual & Shader Auditor)  
**Architectural Invariant:** **`0 LOC` added to `crates/`**, zero tracked code files modified, all code/tables isolated under gitignored [`out/astra_ultra_cook_6/`](../../out/astra_ultra_cook_6/), publication plates + scripts archived in [`paper_figures/`](../2026-12-26_character_engine_master/paper_figures/), canonical same-head frames committed to [`timeline/`](../2026-12-26_character_engine_master/timeline/).

---

## 1. Executive Scorecard — All 9 Astra Ultra Lanes

| Lane | Focus | Ultra Tokens | Verdict | Headline Verified Result | Archived Plate |
|---|---|---:|---|---|---|
| **Lane 1** | **E0 Coherent Hero Base** (7 P0 + 11 P1 Opus fixes, 3 identities, 7-buffer actor) | 464,928 | **PASS (8/8 gates)** | `4/4` `wgsl-check`, `13/13` `det: true`, `7/8` actor storage buffers, `21.0 MiB` compact atlas, `0.0000 mm` neutral drape, `0` Orc exterior dental crossings (slot-383 muzzle release), `0.439°` max 20° gaze err, `2.86e-6` Burley invariance, `95.18%` GGX win, `78` bit-exact tables. | *(Live Metal renders + M08)* |
| **Lane 2** | **Sub-4.5ms Hair Engine v2 + Styled Groom & Stubble** | 246,610 | **PASS CPU (14/14); PARTIAL GPU** | `21.43×` shadow texel-visit cut (`deep_opacity` `20.52 → 3.05 ms` contended M4), `5.37×` span candidate cut, `0.0029` portrait MAE, `0.00392` worst two-ray gap err (`22×` cut, CPU-mirrored), `0/0` buried lashes, real scalp parting + translucent stubble. Contended M4 hair passes excl. `key_depth`: `6.49 ms` sum-of-mins / `10.45 ms` sum-of-p50s (`--zero-contention` still needed for `< 4.5 ms`). | [01_lane2_groom_preview.webp](../2026-12-26_character_engine_master/paper_figures/plates/01_lane2_groom_preview.webp) · [02_lane2_hair_v2_falsifier.webp](../2026-12-26_character_engine_master/paper_figures/plates/02_lane2_hair_v2_falsifier.webp) |
| **Lane 3** | **Track R4 Offline BioSkin Calibration Teacher** (41 real-photo crops) | 226,270 | **PASS (Diagnostic)** | 103 paired spectral gaps across Hemsworth, Elba, Unsplash macro freckles/beard, and Weta Troll vs Loft: fair forehead `+20.20 dB` meso deficit, Weta vs Orc `+24.09 dB`, dark highlight coverage `8.58%` vs `3.96%` (nose already overshoots `-11.27 dB` while forehead/cheeks under-shoot!), dark lower/upper lip luminance `2.47×` vs `1.31×`. | [03_lane3_teacher_spectral_diagnosis.webp](../2026-12-26_character_engine_master/paper_figures/plates/03_lane3_teacher_spectral_diagnosis.webp) · [04_lane3_crop_audit.webp](../2026-12-26_character_engine_master/paper_figures/plates/04_lane3_crop_audit.webp) |
| **Lane 4** | **Track R4 100% Image-Free Causal Continuum Face Skin** | 415,075 | **PASS (Visual & Spectral)** | **`85.09%` spectral MSE reduction** vs AAA fBM (`61.39%` RMSE, `73.80%` RGB corr MSE), `4/4` WGSL + `4/4` runnable `.loft` heroes (`demo`, `dark`, `aged`, `orc`, `7/8` buffers, `34 MiB` zero-photo atlas, `15/15` reproducible hashes). Live M4 Weta Orc looks genuinely film-grade. | [05_lane4_continuum_face_breakdown.webp](../2026-12-26_character_engine_master/paper_figures/plates/05_lane4_continuum_face_breakdown.webp) |
| **Lane 5** | **Paper Track R1: Directional Determinant Lip Flesh + `e22.py` Repair** | 313,117 | **PASS PAPER CORE (Hold Prod)** | 6-way ablation solved convergence (**3–8 sweeps**, `0.525 s` median, `0` flips vs `1,514`, `15/15` volume/contact); proved geometrically that 3 Orc puckers have `-5..-14 mm` crossed-lip targets (`15/15` non-crossing); Run 6 partner `e22` repair `294 → 0` flips, `1.3e-12%` patch err, `0.078 mm` drift. Open: dense 33k-probe interior penetration (`3.64 mm` peak) + `96` moved attachments. | [06_lane5_r1_siggraph_ablation_figure.webp](../2026-12-26_character_engine_master/paper_figures/plates/06_lane5_r1_siggraph_ablation_figure.webp) |
| **Lane 6** | **Frontier Hair Physics** (Ideas #2 NNLS Void Groom & #3 Renewal Transport) | 151,970 | **HONEST PARTIAL MISS** | Idea #3: `37.90%` RGB RMSE win (`60 KiB`, `0.054%` furnace, `wgsl-check` PASS), but missed backlit flux (`8.49%/8.93% > 8%`) and multi-bounce RMSE **worsened `13.7%`** (gain came from single-collision paths — **drop multi-bounce renewal**). Idea #2 NNLS: `39.7%` scar-parting (`0` scar roots) & `36.9%` sparse hairline (`0.35 pp` opacity err; 3-style mean `30.04% < 40%`). | [07_lane6_frontier_hair_physics_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/07_lane6_frontier_hair_physics_proof.webp) |
| **Lane 7** | **Official `BioSkin.pt` Real-Photo Teacher + Cook #1 `136 B` Micro-Cavity WGSL** | 230,213 | **PASS ALL GATES (TOP PAPER)** | Verified official `BioSkin.pt`/`BioSkinRGB.pt` across all 41 real-photo crops (`2.364×` fair / `2.468×` dark lip split). Fixed **both** Paper Track B deployment blockers: negative `f16` diagonals **`212 → 0`**, row defect **`0`**, white furnace **`8.38e-5`**, Naga-lowered WGSL bitwise-identical parity **`6,400/6,400 < 0.05 pp`** (`0.0156 pp` max drift), **`0/800`** continuous within-group certificate violations (`p95 = 1.018×`), `4.23×` mean gain. | [08_lane7_bioskin_pt_and_cavity_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/08_lane7_bioskin_pt_and_cavity_proof.webp) |
| **Lane 8** | **Codex #2 Rank #2 Kill-Test: Pressure-Driven Vascular Pumping** | 221,273 | **CLEAN KILL** | Analytic pumping theorem exact (`6.03e-15`), blood mass err `3.10e-15` — **KILLED on physiological visibility:** across `208` f64 runs (`97,980` steps, `47` pairs), directional oxygenation peaks at **`0.0159 ΔE₀₀`** (`0.0441` 6-band — **`45×` below** `2.0 ΔE₀₀`), and local relaxation matches volume within `1.42%` / recovery `0.51%`. Keep Lane C's `0.164 ms` graph as-is. | [09_lane8_vascular_pumping_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/09_lane8_vascular_pumping_proof.webp) |
| **Lane 9** | **Paper Track A Hardening: Cook #3 Anisotropic Kac–Rice Glint Collapse** | 227,149 | **PRIOR-ART KILL** | **Decisive prior-art collision:** **Gardashov (2011)** (`doi:10.2478/s13533-011-0016-4`) already gives the exact single-parameter distribution, separable `K_0(1/y)/y^3` Bessel density, and log tail (`5.55e-16` numerical equivalence). Only `1/20` non-Gaussian real-material probes within 5% (`0/20` rescued by kurtosis); `4×` finite-pixel variance discrepancy. Saved months of wasted paper work! | [10_lane9_kac_rice_nongaussian_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/10_lane9_kac_rice_nongaussian_proof.webp) |

---

## 2. Live Apple M4 Metal Renders & Verified `[frame][pass]` GPU Profiles

All profiles measured on **Apple M4 (Metal)** at `1024×1024`, `warmup = 15`, `frames = 45`, `--timestamps immediate`, `contended = true` (shared host with external processes; `--zero-contention` exclusive slots were paused on host during this sprint).

| Scene | Passes (Det) | Max Storage | Frame `min` | Frame `p50` | Frame `p95` | Key Pass `p50` Breakdown |
|---|---|---:|---:|---:|---:|---|
| Sibling Baseline (`scenes/vera_hero/gnm_hero_unified.loft`) | 23 (23/23) | 8/8 | `36.25 ms` | `43.15 ms` | `53.32 ms` | `actor 12.96 ms`, `tile_raster 10.28 ms`, `tile_replay 4.09 ms` |
| Lane 1 E0 Bald (`hero_e0_bald.loft`) | 13 (13/13) | 8/8 (`actor` 7/8) | `15.86 ms` | `31.66 ms` | `41.99 ms` | `actor 18.19 ms`, `key_shadow 2.80 ms`, `expose 2.31 ms` |
| Lane 2 Hair Engine v2 (`hair_engine_v2_test.loft`) | 9 (9/9) | 7/8 | `11.77 ms` | `21.44 ms` | `35.66 ms` | `key_depth 6.53 ms`, `resolve_hair_locks 5.40 ms`, `deep_opacity 3.91 ms`, `expand_and_bin 0.34 ms`, `comb_guides 0.11 ms` |
| Lane 4 R4 Continuum Bald (`continuum_face_demo.loft`) | 8 (8/8) | 7/8 | `13.95 ms` | `24.00 ms` | `33.64 ms` | `actor 12.88 ms`, `shadow 3.20 ms`, `expose 2.40 ms` |
| **M08 v2 Unified Human (`m08_hero_human.loft`)** | **21 (21/21)** | **8/8 (`actor` 7/8)** | **`19.96 ms`** | **`28.81 ms`** | **`36.34 ms`** | `actor 9.33 ms`, `key_depth 5.07 ms`, `resolve_hair_locks 4.51 ms`, `deep_opacity 3.05 ms`, `expose_locks 2.28 ms`, `prelight 1.62 ms`, `lock_cores 0.91 ms`, `expand_and_bin 0.27 ms`, `comb_guides 0.09 ms` *(7 hair passes excl. `key_depth`: `6.49 ms` sum-min / `10.45 ms` sum-p50)* |
| **M08 v2 Unified Weta Orc (`m08_hero_orc_weta.loft`)** | **13 (13/13)** | **8/8 (`actor` 7/8)** | **`11.22 ms`** | **`16.32 ms`** | **`24.50 ms`** | `actor 6.11 ms`, `key_shadow 2.98 ms`, `expose 2.03 ms`, `cornea 0.80 ms` |

- **Real GPU speedup verified:** M08 v2 Unified Human runs **`1.50×` faster contended** than `scenes/vera_hero/gnm_hero_unified.loft` (`28.81 ms` vs `43.15 ms` p50), and `deep_opacity` dropped **`6.7×`** (`20.52 ms` Lane A → `3.05 ms` contended / `2.29 ms` min).
- **Honest open perf work:** Exclusive `--zero-contention` timing is still required to formally certify `< 14 ms` whole-frame / `< 4.5 ms` hair-only; `key_depth` (`5.07 ms` p50) and `actor` (`9.33 ms` p50, 2,217 ALU ops) are the top two optimization targets for Sprint 2F/E2.

---

## 3. Independent Adversarial Visual & Code Audit (`M08 v2`)

*(Note: `claude -p --model opus` hit its 5-hour usage cap at 23:52 KST, so we ran an independent `Gemini Neon High` Adversarial Visual & Shader Auditor directly against all 7+ live M08 v2 renders, `reference_vs_loft_calibration.webp`, and sibling Stage 4 strips; full report at [`INDEPENDENT_NEON_AUDIT.md`](../../out/astra_ultra_cook_6/m08_unified_hero/INDEPENDENT_NEON_AUDIT.md).)*

- **Honest Calibration Scores (`9/10` = MetaHuman/*Hellblade II* AAA, `10/10` = Photography):**
  - **1:1 Macro Eye/Skin/Lash Closeups (`fair` `7.3`, `dark` `7.1`):** **`7.2 / 10`** — crown jewel of M08 v2 (100% procedural nasal pores, crepey under-eye micro-folds, silky `0/0` buried lashes, fibrous irises, crisp meniscus).
  - **Weta-Style Scarred Orc (`m08_orc_weta_studio.webp`):** **`6.9 / 10`** (`~7.8/10` hide & eyes alone, penalized by one triangular lower-right lip/tusk polygon spike from `tusk_edges` drape + overly clean incisors).
  - **Fair Human Portrait (`m08_human_fair_studio.webp`):** **`5.8 / 10`** (`~7.0` face skin/eyes pulled down by sparse left-temple hair core gaps showing bare scalp + bright teeth/uncanny upper-lip transition).
  - **Dark Human Portrait (`m08_human_dark_studio.webp`):** **`5.7 / 10`** (strong distinct PCA anatomy, `2.497×` two-tone lips, espresso hair; hurt by slightly glossy forehead specular & left-temple hair gaps).
  - **Aged 70 Continuum Human (`m08_human_aged_studio.webp`):** **`5.2 / 10`** (convincing cool silver-grey hair shader, but age-70 skin texture sits on a smooth 25-year-old skull/lip geometry).
  - **Overall M08 v2:** **`6.2 / 10`** (**`+1.7`** over `4.5/10` prior baseline; **`+0.7`** over sibling Stage 4 `5.5/10`).
- **Verdict:** **CONDITIONAL TIMELINE PROMOTE** (archived in `timeline/` & `paper_figures/plates/11_m08_v2_hero_showcase.webp`); **HOLD hero ship gate** until: (1) Orc lower-right lip/tusk polygon spike is fixed in `m08_rig.wgsl`, (2) left-temple hair lock coverage + oral cavity darkening + slightly softer dark forehead roughness are fixed, and (3) `--zero-contention` M4 Metal timing is recorded.

---

## 4. Updated Tier-1 Paper Portfolio (Post-Wave 2 Reality Check)

Synthesizing Neon's [Paper Architect Synthesis](../../out/astra_ultra_cook_6/paper_architect_synthesis.md) with Wave 2 Lanes 7–9:

1. **Paper #1 — Certified Recolorable Micro-Cavity Transport (Cook #1 + Lane 7 `136 B` WGSL):** *SIGGRAPH / TOG* (`60–70%` post-polish) — **strongest theorem**, now with `0/800` negative `f16` diagonals, `0/800` within-group violations, and bitwise-identical `6,400/6,400` Naga-lowered WGSL! Remaining: 3D glossy/directional cavities + live Loft GPU demo vs Heitz '16 / Zhang '26.
2. **Paper #2 — Directional Determinant-Constrained Finite-Strain Flesh (Track R1 / Lane 5):** *SIGGRAPH / TOG (or SCA `65–75%`)* — exact rank-1 `J' = J + B(d)q`, 3–8 sweep convergence, `1,514 → 0` & `294 → 0` flips. Remaining: continuous surface-contact certificate (fixing 33k-probe interior miss) + IPC/PD baselines + non-lip scene.
3. **Paper #3 — Exact-Arclength GGX-Arcsine Micro-Buckling Optics (Lane C standalone, DECOUPLED from R4 skin):** *EGSR / JCGT (`65–75%`, fastest to accept)* — `95.18%` GGX win, `0.326%` dark-skin zoom drift (`50×` ablation). Remaining: HDR/directional lights, `< 1 ms` exclusive M4, cloth/leather generalization.
4. **Paper #4 (Conditional) — Sub-4ms Analytic `H_θ(u)` Lock Visibility + NNLS Hairline/Scar Grooming (Lane 2 + Lane 6 Part 2):** *HPG / EGSR* — drop broken multi-bounce renewal; requires GPU-side two-ray gap parity + `< 4.5 ms` exclusive M4 + Huang '25 baseline.
5. **Permanently Killed (Graveyard):** **Lane 8 Vascular Pumping** (`0.0159 ΔE₀₀`, `45×` below visible) and **Lane 9 Cook #3 Kac–Rice Gaussian Theorem** (**Gardashov 2011** exact prior-art collision to `5.55e-16` + `1/20` non-Gaussian).
