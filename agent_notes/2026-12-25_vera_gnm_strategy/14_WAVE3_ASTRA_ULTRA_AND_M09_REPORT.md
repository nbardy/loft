# 14 — Wave 3 `gpt-6.3-astra --effort ultra` (Lanes 10–15) + M09 Unified Hero Report (S7)

**Date:** 2026-12-27  
**Swarm:** 6× `gpt-6.3-astra --effort ultra` lanes (Lanes 10–15, ~1.47M Ultra tokens; **15 total Astra Ultra lanes / ~4.0M Ultra tokens across S6+S7!**) + M09 Unified Hero Builder (`Gemini Neon High`) + 2× **`claude -p --model opus`** independent audits (M08 v2 & M09 Ship-Gate).  
**Architectural Invariant:** **`0 LOC` in `crates/`**, zero tracked code files modified, all code/tables isolated under gitignored [`out/astra_ultra_wave3/`](../../out/astra_ultra_wave3/), all 23 publication plates & 31 scripts archived in [`paper_figures/`](../2026-12-26_character_engine_master/paper_figures/), canonical same-head frames committed to [`timeline/`](../2026-12-26_character_engine_master/timeline/).

---

## 1. Wave 3 Astra Ultra Scorecard (Lanes 10–15)

| Lane | Focus | Ultra Tokens | Verdict | Headline Verified Result | Archived Plate(s) |
|---|---|---:|---|---|---|
| **Lane 10** | **Paper #1 (SIGGRAPH/TOG): 3D Glossy/Directional Micro-Cavity Operator + Live Loft GPU Demo** | 226,374 | **PASS ALL GATES (LIVE METAL)** | **`1,536/1,536`** 3D doubly-curved glossy cavities certified `<= 2.5 pp` (`0.521 pp` mean, `1.336 pp` worst), **`0`** violations, **`0/720`** negative `f16` diagonals, **`4.16e-17`** raw reciprocity, **`4.73e-7`** white furnace, **`13.42×`** better than blind closure (`1.76×` vs Heitz proxy), **`228 B / cavity`**, bitwise `1,536/1,536` CPU parity. **Live M4 Metal `recolor`: `0.178 ms` min / `0.243 ms` p50** (smashes `<= 0.3 ms`!). | [12_lane10_cavity_3d_glossy_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/12_lane10_cavity_3d_glossy_proof.webp) · [13_lane10_micro_cavity_gpu_1024.webp](../2026-12-26_character_engine_master/paper_figures/plates/13_lane10_micro_cavity_gpu_1024.webp) |
| **Lane 11** | **Paper #2 (SIGGRAPH/SCA — Track R1): Continuous Surface Contact + PD/IPC Baselines + Non-Lip Bench** | 277,183 | **PASS ALL GATES (115 ENDPOINTS)** | Dense 33k-probe continuous contact jumped **`3/15 → 15/15`** (`3.640 mm → 0.000 mm` worst penetration, `0` whole-surface dental/tusk overlaps, `0` flips, `15/15` volume/noncrossing opening). Witness Projection **`15/15` in `1.10 s`** (`2.8×` faster than Surface Barrier Newton `3.08 s`) and Hybrid **`15/15` in `1.97 s`** (lower energy `45,279` vs `48,881`, beating PD `3/15` & Warm PD `9/15`). Both non-lip soft-tissue benchmarks **`2/2` PASS** (4,200-tet Finger Pad `0.145 s`, 4,320-tet Pre-Bent Beam `77.7°` `0.339 s`). | [14_lane11_r1_continuous_baselines_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/14_lane11_r1_continuous_baselines_proof.webp) |
| **Lane 12** | **Paper #3 (EGSR/JCGT — Lane C Standalone): Hodge Phase Charts + Hermite 2-Node + Live `< 1 ms` GPU Demo + `PAPER.md`** | 219,428 | **PASS ALL GATES (SUB-1MS METAL)** | GNM phase discrepancy dropped **`63.12% → 13.40%`** (`26.8° → 5.9°` axial RMS), new **Two-Node Hermite Correction** cut pooled linear RGB RMSE **`99.66%` (`292×`) vs Gaussian** (`0.0158` vs `4.62`; `445×` vs LEAN, `810×` vs Toksvig) across **16/16** material × light cells, dark-skin zoom drift **`0.0171%`**, `0/794,240` rigid activation, `2.71e-8` f32 parity, complete **`PAPER.md`** draft, and **live M4 Metal `buckling_egsr_demo.loft`: `0.935 ms` min (`compress 0.005 ms`, `showcase 0.923 ms`)**! | [15_lane12_buckling_egsr_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/15_lane12_buckling_egsr_proof.webp) · [16_lane12_profile_plate.webp](../2026-12-26_character_engine_master/paper_figures/plates/16_lane12_profile_plate.webp) · [17_lane12_buckling_gpu_1024.webp](../2026-12-26_character_engine_master/paper_figures/plates/17_lane12_buckling_gpu_1024.webp) |
| **Lane 13** | **Hair Engine v3: Sub-4ms M4 Metal Perf Crush + Left-Temple Hair Density & 16-Knot Smoothness** | 282,746 | **PASS ALL GATES (SUB-4MS METAL)** | Left-temple bare-scalp pixels **`1,600 → 0`** (`66,546/66,546` across 5 views/poses), crown-part transmission `47.36% → 6.70%`, `16` knots/lock (`29.50°` max bend), `0/0` buried lashes, **`18.67×` fewer `key_depth` vertices**, **`2.40×` fewer `deep_opacity` visits**, `85/85` `det: true`. **Live M4 Metal standalone hair (excl `key_depth`): `2.578 ms` sum-min / `3.658 ms` sum-p50**; full 21-pass `m08_v3_human.loft`: **`8.267 ms` min (121 FPS!) / `18.59 ms` p50 contended**. | [18_lane13_hair_v3_preview.webp](../2026-12-26_character_engine_master/paper_figures/plates/18_lane13_hair_v3_preview.webp) |
| **Lane 14** | **Codex #2 Frontier Kill-Tests: Rank #4 Certified Visibility Events + Rank #5 Palm Martingale** | 176,045 | **BOTH HONEST KILLS** | **Rank #4:** **KILL** on elapsed time (`0.380×` vs Gaussian continuation: `10.75 ms vs 4.20 ms`, 0/15 wins despite `0` false certs). **Rank #5:** **KILL** on predeclared `144/R` coiled-lock LOD drift (`1.037% > 1.0%`), though refinement identity holds to `3.33e-15` and `240/R` passes (`0.919%`, `475×–4,221×` vs Beer). | [19_lane14_frontier_rank4_rank5_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/19_lane14_frontier_rank4_rank5_proof.webp) |
| **Lane 15** | **M09 Face, Orc Spike, True Geometric Age-70 Sculpt & ALU Surgery** | 287,637 | **PASS ALL GATES (LIVE METAL)** | Orc spike edge `4641–4638` dropped **`22.29 → 2.41 mm`** (`1,109 → 19` visible px), flagged lip triangles **`23 → 0`**, stretch `5.65× → 1.997×`, `0` dental/tusk crossings; true geometric **`Rest_human_aged.bin`** (`4.30 mm` peak, `0` inverted tris); oral occlusion, weathered Orc enamel, softer dark specular, static ALU `2,217 → 1,861` (`-16.1%`), `6/8` actor buffers. **Live M4 Metal Orc: `8.363 ms` min / `12.214 ms` p50 contended (`actor 3.20 ms` min)!** | [20_lane15_orc_spike_fix_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/20_lane15_orc_spike_fix_proof.webp) · [21_lane15_aged_sculpt_proof.webp](../2026-12-26_character_engine_master/paper_figures/plates/21_lane15_aged_sculpt_proof.webp) |

---

## 2. M09 Unified Hero — Live Apple M4 Metal Timings & Claude Opus Audit

M09 Unified Hero (`out/astra_ultra_wave3/m09_unified_hero/`) fused **Lane 15** + **Lane 13 Hair Engine v3** + **all 8 Claude Opus M08 catches** (`6/6` `wgsl-check --forbid-holes`, `4/4` scenes `loft check --offline`, `76/76` `det: true`, peak `8/8` storage, `actor 7/8`, `1,284 B` shmem).

### Live Apple M4 Metal Profile (`1024×1024`, `contended: true`)
- **M09 Unified Human (`21` passes):** **`min = 14.733 ms / p50 = 19.787 ms / p95 = 26.798 ms`** — **`2.18×` faster** than Stage 4 (`43.15 ms` p50) and **`1.46×` faster** than M08 v2 (`28.81 ms` p50). All 7 hair passes (excl. `key_depth`) sum to **`3.107 ms` min / `4.401 ms` p50** (`deep_opacity 1.32 ms`, `resolve_hair_locks 1.49 ms`, `expand_and_bin 0.45 ms`, `prelight 0.36 ms`, `comb_guides 0.08 ms`); `actor` = `4.54 ms` min / `6.23 ms` p50.
- **M09 Unified Weta Orc (`13` passes):** **`min = 8.503 ms (118 FPS!) / p50 = 13.252 ms / p95 = 22.048 ms`** (`actor 3.80 ms` min / `5.30 ms` p50).
- **Lane 10 3D Micro-Cavity Demo (`2` passes):** `recolor = 0.178 ms` min / `0.243 ms` p50 (`<= 0.3 ms` PASS); full 4-material showcase `2.68 ms` min.
- **Lane 12 EGSR Buckling Demo (`2` passes):** **`min = 0.935 ms`** (`compress 0.005 ms`, `showcase 0.923 ms` — `< 1.0 ms` PASS).

### Claude Opus M09 Ship-Gate Calibration (`9/10` = MetaHuman/*Hellblade II* AAA, `10/10` = Photo)
Full audit archived at [`paper_figures/data/CLAUDE_OPUS_M09_AUDIT.md`](../2026-12-26_character_engine_master/paper_figures/data/CLAUDE_OPUS_M09_AUDIT.md); live calibration board at [`23_m09_vs_reference_calibration.webp`](../2026-12-26_character_engine_master/paper_figures/plates/23_m09_vs_reference_calibration.webp).

| Category | M08 v2 (Opus) | **M09 Unified (Opus)** | Delta | Live Pixel Verdict |
|---|---:|---:|---:|---|
| Fair Human Portrait | 5.4 | **6.2** | `+0.8` | Temples/parting filled; left hairline needs single-hair feathering |
| Dark Human Portrait | 5.3 | **6.3** | `+1.0` | Rim temple p99 `115 → 54`, forehead p99 `195 → 156`, `2.5×` two-tone lips |
| Aged 70 Human | 4.6 | **5.4** | `+0.8` | Real geometric folds; needs deeper jowls/hollow temples to read 70 vs 40 |
| **1:1 Macro Eye & Smile** | 6.4 | **7.0** | **`+0.6`** | Seated inner lashes, radial iris/sclera, smooth Vogel nose shadow, oral luma `53 → 13` |
| **Weta-Style Scarred Orc** | 6.2 | **7.1** | **`+0.9`** | Lip shard 100% gone, weathered yellow-ivory teeth, 13.3 ms p50 |
| **Overall** | **5.6** | **6.4** | **`+0.8`** | **Promote to WIP timeline (HOLD final 8.0+ ship gate)** |

### Exact Next Steps for M10 → 8.0/10
1. Fix the two surgical regressions Opus spotted: right-of-frame brow inner-end dark smudge near `(627, 400)` and residual unshadowed fill-light socket glints (`p99 = 69`).
2. Break up broad lock cores into finer sub-lock strand variation + soft feathered single-hair hairline (eliminating hard left hairline edge and straw-white rim chips).
3. Add genuine Duchenne smile cheek raise + lid squint + crow's feet, softer lip transition, and deeper Aged-70 jowls/temple hollowing; capture **`--zero-contention`** M4 Metal timings once exclusive host slots unpause.
