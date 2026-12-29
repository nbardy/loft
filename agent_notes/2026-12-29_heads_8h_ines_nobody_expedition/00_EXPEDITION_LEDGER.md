# `L0` Master Living Expedition Ledger — 8-Hour Human Heads Expedition (`Inés × Nobody × Loft` → `9.0–9.5/10`)

> **Layer:** `L0` Living Root Router, Baseline Contract & Wave Schedule · **Maintainer:** `Neon-H1` (Chief `L0` Living Ledger & Head Baseline Architect)  
> **Expedition Window:** 8 Hours (`T+0:00 → T+8:00`, Waves 1 → 4) · **Date:** `2026-12-29`  
> **Git Anchor:** `aee3fe73` (`HEAD -> main`, `exp/h1-optics`, `exp/h2-skin`, `exp/h3-shape-eye`, `research/loft-expedition-1229`)  
> **Mission:** Fuse **Nobody** (LTC two-zone softboxes, `PEGIM=1.6` dual-normal GGX, single-pass `√A` Burley SSS, 3D wet-eye meshes, `512²` UV BVH GI, `142` CC creases, bony macro sculpt, `8→90` aging), **Inés** (anti-ashy dark-skin `sideLight` SH, `film.ts` rational clip, lid-flagged softbox catchlight, 33-pt `oralLight`, min-width coil AA + 10-step `scatterCurl` zero-splat scalp fusion), and **Loft** (`0 LOC` in `crates/`, GNM multi-race/archetype generality, `< 500 KiB`/hero `0`-PNG tables, `stdlib/materials/openpbr.wgsl`, `stdlib/groom/tile.wgsl` `K=8+Tail`, RGB dispersive corneal caustic LUT, SIGGRAPH Tracks A & B) to take our **4-Archetype Head Suite** from **`6.3–7.6/10` → `9.0–9.5/10`** at **`<= 8–10 ms` (`1024²`, M4 Metal `f32` `det-only`)**.  
> **Non-Negotiable Red Lines:** `0 LOC` in `crates/` · `100% det: true` · `<= 6` SSBOs/stage · `< 500 KiB`/hero (`0` PNGs, `0` neural splats) · **Zero WGSL `override` keywords** (`wgpu 30` Vulkan crash guard) · **Fail-closed Vast.ai RTX spurt teardown (`$0.00/hr`)**.

---

## 1. Frozen Baseline Inventory (`T+0:00`, Verified Against Repo & Receipts)

### 1.1 Git Ancestry, Active Worktrees & Tree Hygiene

| Path / Branch | Commit | Role | Hygiene Note |
|---|---|---|---|
| `/Users/nicholasbardy/git/loft` (`main`) | `aee3fe73` | Primary checkout (`0 LOC` `crates/` discipline) | **WARNING:** Pre-existing uncommitted Dec-21 edits in `crates/loft-passes/src/{cache,lib}.rs` exist in root checkout. **Never stage, touch, or mix them into commits.** |
| `/Users/nicholasbardy/git/_wt/exp_h1_optics` (`exp/h1-optics`) | `aee3fe73` | Isolated Cambium lane — Wave 1/2 Optics, LTC, Eyes, Hair | Clean branch from `aee3fe73` (`arrayLength` auto-detect, zero WGSL `override`s). |
| `/Users/nicholasbardy/git/_wt/exp_h2_skin` (`exp/h2-skin`) | `aee3fe73` | Isolated Cambium lane — Wave 1/2/3 Skin, OpenPBR, KM LUT, Aging | Clean branch from `aee3fe73`. |
| `/Users/nicholasbardy/git/_wt/exp_h3_shape_eye` (`exp/h3-shape-eye`) | `aee3fe73` | Isolated Cambium lane — Wave 2/3 Shape, Creases, Photo Teacher, Eyes | Clean branch from `aee3fe73`. |

### 1.2 Active Head Pipeline Inventory (Files, Binary Tables & Disk/VRAM Footprints)

> **CRITICAL OPERATIONAL NOTICE (Pruned `.bin` Tables):** As of `T+0:00`, all `.bin` files under `out/tier_pyramid_v1/` and `out/aaa_hero_unified/tables/` have been cleaned/pruned from disk (`0` `.bin` files present on disk), while **all deterministic Python bakers, WGSL shaders, `.loft` schedules, SHA-256 manifests, and live Metal profile/render receipts are 100% intact**. Wave 1 lanes MUST re-run the 4 deterministic bakers (`build_tier1_geom.py` → `distill_portrait_table.py` → `bake_cornea_caustic_lut.py` → `build_tier3_hair.py`) before invoking `loft render` or `loft profile`, and verify output SHA-256s against the manifests below.

#### A. Primary Expedition Foundation — `out/tier_pyramid_v1/` (4-Tier Pyramid Vertical Slice, `0` PNGs)
- **Scene & Shaders:**
  - [tier_pyramid_compare.loft](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft) (53 LOC; 5 passes: `bake_tier2` `on dirty(subject)`, `key_depth`, `head_pass`, `hair_pass`, `finish`; `5/5 det: true`, `0 B` shmem, **`max_storage_per_stage = 6`**, **`32.3 MiB`** steady VRAM tables)
  - [tier_pyramid_compare.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl) (`20,343 B`), [tier2_ogrenci.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/tier2_ogrenci.wgsl) (`9,210 B`), [tier3_voronoi_skin.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl) (`10,183 B`), [tier3_caustic_eye.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_caustic_eye.wgsl) (`11,398 B`), [tier3_hair_k3.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier3_hair_k3.wgsl) (`6,910 B`)
- **Deterministic Bakers & Manifests:**
  - `tier1_geom/` — [build_tier1_geom.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py) (`40,231 B`), [tier1_manifest.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier1_geom/tier1_manifest.json)
  - `tier2_tables/` — [distill_portrait_table.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py) (`37,454 B`), [bake_cpu.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/bake_cpu.py) (`8,488 B`), [tier2_manifest.json](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/tier2_manifest.json)
  - `tier3_optics/` — [bake_cornea_caustic_lut.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py) (`9,928 B`)
  - `tier3_hair_and_scene/` — [build_tier3_hair.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py) (`21,473 B`)
- **Per-Hero Compact Archive Size (`0` PNGs):**
  - `Tier1SculptDelta_s{0,1}.bin`: **`149,253 B` (`145.75 KiB`)** (`i8` N/T/B delta vs. 1-step CC limit, `0.0035–0.0042 mm` RMSE, `0` degen tris, `0` normal flips across `expr ∈ [0,1]`)
  - `OgrenciCompact_s{0,1}.bin` (`OGRENCI1` format: `220 B` hdr + `147,456 B` grid + `131,072 B` atoms): **`278,748 B` (`272.21 KiB`)**
  - **Total Compact Per-Hero Archive:** **`428,001 B` = `417.96 KiB`** *(budget cap: `< 500 KiB`)*
- **Runtime GPU Binary Tables (2 Subjects Combined = `32.3 MiB`, Regenerable to Bit-Exact SHA-256):**

| Table | Layout / Rows | Exact Bytes | MiB | Manifest SHA-256 (Prefix) | Baker |
|---|---|---:|---:|---|---|
| `MeshTier0.bin` | `142,568 Quad` | `2,281,088` | `2.18` | `a8e3035a639a07f3…` | `build_tier1_geom.py` |
| `FacetTier0.bin` | `105,972 Quad` | `1,695,552` | `1.62` | `45b057c154a06531…` | `build_tier1_geom.py` |
| `MeshTier1.bin` | `576,000 Quad` | `9,216,000` | `8.79` | `0e32f29eaa3a64fc…` | `build_tier1_geom.py` |
| `FacetTier1.bin` | `423,888 Quad` | `6,782,208` | `6.47` | `838af7b0b92f09e4…` | `build_tier1_geom.py` |
| `OgrenciGrid.bin` | `73,728 Quad` | `1,179,648` | `1.13` | `4c1284510c48c5f2…` | `distill_portrait_table.py` |
| `OgrenciCreases.bin` | `32,768 Quad` | `524,288` | `0.50` | `c6aa657f6688d9df…` | `distill_portrait_table.py` |
| `OgrenciSpots.bin` | `32,768 Quad` | `524,288` | `0.50` | `141e7441e0a78c53…` | `distill_portrait_table.py` |
| `OgrenciTileBin.bin` | `557,056 Word` | `2,228,224` | `2.13` | `4e1e9e798f63fd21…` | `distill_portrait_table.py` |
| `CorneaCausticLUT.bin` | `65,536 Quad` (`64×64×16`) | `1,048,576` | `1.00` | *(flux err `2.17e-9`)* | `bake_cornea_caustic_lut.py` |
| `HairStrands.bin` | `294,912 Quad` (`24,576`/subj) | `4,718,592` | `4.50` | `03351b691598ebe1…` | `build_tier3_hair.py` |
| `HairRootMap.bin` | `131,072 Quad` (`256²×2`) | `2,097,152` | `2.00` | `6a3bd33d403d795d…` | `build_tier3_hair.py` |
| `HairBind.bin` | `393,216 Word` | `1,572,864` | `1.50` | `289b06da2755a3ef…` | `build_tier3_hair.py` |
| **Total Runtime Tables** | **12 tables (`2` subjects)** | **`33,868,480`** | **`32.30`** | — | **All pruned; rebuild required** |

#### B. Tracked Legacy / Reference Head Assets (`scenes/vera_hero/` & `out/campaign_5h_hacky_stunning/`)
- **`scenes/vera_hero/`** (Promoted Sprint 2A–E Unified Hero — `gnm_hero_unified.loft`, `gnm_face_unified.wgsl`, `gnm_hair_solid.wgsl`, `gnm_unified_rig.wgsl`, `gnm_unified_post.wgsl`, `gnm_shared_scene.wgsl`, `bake_unified_tables.py`, `build_grooms_v2.py`, `atlas_manifest.json`, `groom_v2_manifest.json`, `REPORT.md`):
  - `23/23` passes `det: true`, **`max_storage_per_stage = 8`** *(exceeds our new `<= 6` SSBO red line — do NOT copy 8-SSBO bindings into expedition scenes!)*, `max_workgroup_shmem_bytes = 5,132 B` (from `stdlib/groom/tile.wgsl`), `vram_tables_mib = 172.89 MiB` (`FaceAtlas_packed.bin` `LFAP v1` = `44,650,560 B` / `42.58 MiB`; `DrapeBasis.bin` = `491,504 B` with mandatory `has_tusks` guard; `48k` adaptive Cosserat strands = `453k` human / `363k` orc segs).
  - Source tables live under `~/git/skyrim_max/output/human-plan/...` (`out/aaa_hero_unified/tables/` is currently empty and regenerated via `bake_unified_tables.py` + `build_grooms_v2.py`).
- **`out/campaign_5h_hacky_stunning/round_4/stdlib_hacky_pack/`** (Staged Reusable Stylized & Coil Modules, `2,499` LOC total, `0` bindings, `0` landmarks):
  - `groom/clump_and_coil_shade.wgsl` + `R4-N06` **`17,700` 8-segment ribbon coils + `96×88×64` `HairVol` (`2.06 MiB`, `0` splats)** → **`0.749 ms` `coil_hair`** on M4 Metal (only caveat: `5.99%` flicker at `0.5°/f`, fixed in Wave 2 via Inés min-width AA!).
  - `styles/sculpture_museum.wgsl`, `post/ink_and_motion.wgsl`, `styles/comic_spiderverse.wgsl` (rename neutrally to `comic_halftone.wgsl`, move lips inside), `styles/painterly_arcane.wgsl` (rename to `painterly_gouache.wgsl`, parameterize hair hue & reduce 3-dir triplanar cost). **Do NOT promote `clump_hair_v4.bin`** (crown parting shards & temple step).
- **Ready `stdlib/` Building Blocks Already Verified on `main` (`aee3fe73`):**
  - [stdlib/materials/openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl) (`43,476 B`; `DfgLut`, `openpbr_fold_slope_variance`, `op_aniso_dfg_fast` `7→24→24→2` MLP `p95=0.00412`)
  - [stdlib/materials/aniso_footprint.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl) (0-import, 0-binding, 0-`dpdx`/`dpdy` 2-tap SVD anisotropic footprint — directly cross-usable for Continuum Skin!)
  - [stdlib/materials/glint_ggx.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl) + [stdlib/materials/continuum.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl) (Track A Kac–Rice / moment foundation)
  - [stdlib/groom/tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) + [stdlib/groom/tile.loft](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.loft) + [stdlib/groom/curve.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/curve.wgsl) (`K=8` SoA + Pass-B 8-bin ordered tail, `5,132 B` shmem, `0` overflow tiles, `0` dropped refs, `0.985` sRGB codes on adversarial bundle — already beats Nobody's `K=3`!)
  - [stdlib/materials/hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl) + [stdlib/motion/cosserat.loft](file:///Users/nicholasbardy/git/loft/stdlib/motion/cosserat.loft)

### 1.3 Live Apple M4 Metal Timings Baseline (`1024×1024`)

| Pipeline / Run | Precision / Variant | Total p50 | Total p95 | Contended? | Key Pass Breakdown (ms) | Source Receipt |
|---|---|---:|---:|:---:|---|---|
| **`tier_pyramid_v1` Subj 0 (Elba, `tier_mode=0`)** | `f32` `det-only` | **3.26 ms** | 4.10 ms | `False` | `key_depth 0.09 · head 0.88 · hair 1.85 · finish 0.34` | `out/tier_pyramid_v1/metal_live/prof_s0_t0.json` |
| **`tier_pyramid_v1` Subj 0 (Elba, `tier_mode=1`)** | `f32` `det-only` | **7.85 ms** | 75.80 ms* | `False` | `bake_tier2 0.00 · key_depth 0.43 · head 3.61 · hair 2.61 · finish 1.17` | `out/tier_pyramid_v1/metal_live/prof_s0_t1.json` |
| **`tier_pyramid_v1` Subj 1 (Fair-58, `tier_mode=0`)** | `f32` `det-only` | **3.29 ms** | 4.34 ms | `False` | `key_depth 0.09 · head 0.83 · hair 2.01 · finish 0.34` | `out/tier_pyramid_v1/metal_live/prof_s1_t0.json` |
| **`tier_pyramid_v1` Subj 1 (Fair-58, `tier_mode=1`)** | `f32` `det-only` | **8.07 ms** | 53.70 ms* | `True` | `bake_tier2 0.00 · key_depth 0.40 · head 3.22 · hair 3.16 · finish 1.14` | `out/tier_pyramid_v1/metal_live/prof_s1_t1.json` |
| **`R4` Male Neon v4 (Closed Elba + 17.7k Coils)** | `f32` `det-only` | **3.58 ms** | **3.94 ms** | Prov. | `coil_hair 0.749 ms` (`17.7k` 8-seg coils + `96×88×64` `HairVol`) | `out/campaign_5h_hacky_stunning/CAMPAIGN_EXECUTIVE_SUMMARY.md` |
| **`R4` Stylized Pack (Spider-Verse / Arcane / Clay)** | `f32` `det-only` | — | **2.49 / 3.20 / 1.48 ms** | Prov. | Arcane Orc/Elba fail `5 ms` (`5.05–6.65 ms` 3-dir triplanar) | `FINAL_5H_CLAUDE_OPUS_AUDIT.md` |
| **`scenes/vera_hero/gnm_hero_unified.loft` (48k `K=8`)** | `half` | 43.15 ms | 53.32 ms | `True` (~2×) | Normalized est. `~17.51 ms` whole / **`~8.42 ms` hair marginal** (`comb 0.99 · raster 5.93 · replay 2.38`) | `out/aaa_hero_unified/profile_combined.json` |
| **`R06` Brief Gallery (Man / Silvan / Orc / Elder)** | `half` | 6.71–7.78 ms | 7.53–8.89 ms | `True` | `Man 6.77/7.91 · Silvan 7.78/8.89 · Orc 6.71/7.53 · Elder 6.92/7.80` | `EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md` |

*\*Note: Late-burst host GPU spikes lifted 60f p95 in `tier_pyramid_v1` `--gpu-burst`; clean steady-state p50 is `7.85–8.07 ms` (`~125 FPS` at `1024²`). Wave 4 requires quiet/uncontended 300-frame `f32` `det-only` blocks.*

### 1.4 Current Quality Scores Across the 4 Canonical Head Archetypes

> **Scoring Discipline:** Independent blind/adversarial **Claude Opus** scores (`10` = indistinguishable from photo, `9` = Hellblade II / MetaHuman close-up, `7.5` = strong real-time game still, `6` = clearly CG) are separated explicitly from internal art-direction rubric anchors.

| Archetype | Current Baseline Score | Score Provenance | Best Verified Baseline Assets | Exact Blocking Flaws Holding Back `9.0–9.5/10` |
|---|---|---|---|---|
| **1. Fair Age-58 (Weathered Mature Male)** | **`~7.5/10`** *(rubric)* / **`7.0–7.2/10`** *(Opus E6 R06 Elder `7.2`, S02 `7.0`, Q01 64-spp `7.2`)* | `05_SIDE_BY_SIDE_REPORT.md` + `EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md` | `tier_pyramid_v1` Subj 1 (`417.96 KiB`, `8.07 ms` p50) + `R06` Slot 3 (`7.2`) | Waxy `r^4` specular; dead `0.309 mm/px` domes; double-SSS washed terminator; **baby-cheeked lower face/jaw** underneath aged brow (no bony hollow sculpt); dim shadow-side eye; uniform combed swept hair; flat mouth. |
| **2. Dark Idris-like Male (Fitzpatrick V–VI)** | **`7.6/10`** *(Opus E6 `elba_v` `7.6`, R4 Male Neon `7.6`, Male Studio `7.4`)* / **`~7.5/10`** *(tier_pyramid_v1 Subj 0)* | `EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md` + `FINAL_5H_CLAUDE_OPUS_AUDIT.md` | `tier_pyramid_v1` Subj 0 (`417.96 KiB`, `7.85 ms` p50) + `R4` Male Neon (`3.94 ms` p95) | Oblique grazing light turns dark skin slightly ashy/waxy (needs Inés `sideLight` SH + rational clip); straight forehead edge-up hairline; `R4` coils suffer **`5.99%` flicker at `0.5°/f`** (needs min-width AA + `scatterCurl`); parted mouth slit / flat oral cavity; shadow-side eye catchlight killed by `key_vis`. |
| **3. Silvan Elf Tauriel (Slender Elven Female)** | **`6.3–6.4/10`** *(Opus E6 `R06` Silvan `6.3`, `W06` portrait `6.4`; E5 `V04` hero `5.9`, `R05` `5.3`)* | `EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md` + `EPOCH5_ADVERSARIAL_VISUAL_AUDIT.md` | `R06` Slot 1 (`7.78 / 8.89 ms` half) + `W06` portrait (`6.84 / 7.75 ms` half) | **Weakest archetype — biggest gain potential (`+2.7–3.2` pts)!** Shared male GNM skull shows through ("four of six look like brothers"); sullen mouth corner & hard dark lip line; thin pointed pinna lacks dual-beam Beer–Lambert ear translucency; nape hair separates into clumps / rope-braid look; needs delicate bony cheek/canthus sculpt + swept `K=8` silky hair + `tutamKod` tufts. |
| **4. Scarred Orc (Non-Human Warlord)** | **`6.7–6.9/10`** *(Opus E6 `R06` Orc `6.7`; R4 Spider-Verse Orc `6.9`, Arcane `6.6`; `scenes/vera_hero` `0` scar-strand hits)* | `EPOCH6_FINAL_CLAUDE_OPUS_AUDIT.md` + `FINAL_5H_CLAUDE_OPUS_AUDIT.md` + `scenes/vera_hero/REPORT.md` | `R06` Slot 2 (`6.71 / 7.53 ms` half) + `scenes/vera_hero` Orc (`48k` topknot/braids, `has_tusks` guard) | Angular exposed tusk bases in profile; olive/chlorophyll pigment needs multi-archetype spectral LUT (not human-only KM); battle scar needs real recessed micro-cavity / `Tier1Crease` bevel + follicle suppression; `DrapeBasis.bin` (`1.912 mm` orc residual) MUST remain strictly isolated from human/elf bases via `has_tusks`! |

### 1.5 Confirmed Six Root Causes of the `~7.5/10` Plateau (`05_` & `08_` Audits)

1. **`RC1` — `r^4` Roughness Squaring & Unwired OpenPBR:** `tier3_voronoi_skin.wgsl:L124` computes `a2 = r^4 + 0.0036` on `sharp ∈ [0.22, 0.36]` → `α = 0.048..0.130` (**`2.5–4.5×` too mirror-sharp**), sharp weight only `30.8%` vs Nobody `~61%`, static `coat` debit instead of `openpbr.wgsl` `DfgLut`, missing `PEGIM = 1.6` micro-slope boost.
2. **`RC2` — Double-SSS:** `t3_skin_wrap(nl, 3.50)` (`w = 0.412`) stacked with 3-ring screen blur (`d_R = 0.583 mm`, **`1.62×`** wider than Nobody `0.36 mm`) directly on pigmented `Plate` smears freckles/pores and washes terminators.
3. **`RC3` — Dead Portrait Domes & Zero Folded Variance:** Portrait framing (`0.3086 mm/px`) exceeds the `0.225 mm` dome cutoff → **`0%` dome activation on 100% of portrait pixels**, with zero LEAN/Toksvig variance folding or `kbPortre` breakup.
4. **`RC4` — Point-Light Specular Geometry (`6.16×` Error):** Single orthographic directional key + diffuse-only fill/rim yields **`6.16×` too hot** at highlight peak and **`4.56×` too dim** at `15°` along softbox long axis vs. Nobody's `1.25 × 2.10 m` nested LTC softbox.
5. **`RC5` — Baby-Cheeked GNM Form & Statistical Tier 2:** Silhouette-only PCA + normal pushes lack shading-solved bony planes (`golge`/`cukur`/`boyun`/`burun`); `1.346× / 1.288×` forehead UV stretch distorts atoms; 2-bit roughness; only `1.14–3.83%` photo-detected peaks.
6. **`RC6` — Coupled Dead Eye Catchlights, Flat Mouth, Unwired `K=8` Hair & Per-Frag 31-Band KM:** `key_vis` kills opposite-side fill catchlight and tear line on shadow-side eye; zero 3D tear/caruncle/waterline meshes; flat 2-color mouth; OIT hair approximation instead of `stdlib/groom/tile.wgsl` `K=8`; per-fragment 31-band KM burns **`~1.2–1.5 ms`** in `head`.

### 1.6 SIGGRAPH Paper Tracks A & B + Frontier Backlog Status (`07_SPRINT_STATUS_AND_PENDING_ROADMAP.md`)

- **Paper Track A — Narrow Anisotropic Gaussian Kac–Rice Glint Collapse (`COOK_03` PASS):** Exact $\rho(s) = p_{\nabla h}(s)\sqrt{H_4}\,c(27\Delta_4^2/H_4^3)$ with $c(\eta) \in [2/\pi, 2/3]$, $c'(\eta) > 0$ (`1.11e-16` endpoint err, `103/103` monotone). **Wave 3 target:** Non-Gaussian pore/skin micro-glint departure test + real-time Metal showcase in `stdlib/materials/glint_ggx.wgsl`. *(Never revive refuted universal `4/(3y^3)` claim!)*
- **Paper Track B — Certified Recolorable Micro-Cavity Transport (`COOK_01` PASS):** $0 \preceq S_\rho - S_c \preceq C^\top K C$, `6,400/6,400 <= 2.5 pp`, `4.238×` mean / `5.051×` p95 gain vs blind closures (`16.49×` on narrow necks), `136 B` `f16` payload. **Wave 3 target:** Fix strictly nonnegative `f16` self-exchange projection (`212/800` `-3.51e-4` defect) + within-group variance bound $\Delta_{\text{intra}}$ + port to `stdlib/materials/` WGSL for deep skin pores/wrinkles/scars (`<= 0.3 ms` M4).
- **Explicit Graveyard (Permanently Killed — NEVER Revive):** Cook #2 Rotational PDE CV (`1.994×` CPU `< 3×`, `238×` jump blowup), T09 Volterra–Smith `24.5×–41.5×` visibility claim ($\partial/\partial\beta \equiv 0$), removing `has_tusks` guard on orc-trained `DrapeBasis.bin`, T01 Hybrid RTE–WoS shell in real-time portraits, `online_nrc` $C^0$ HashGrid CV, universal `4/(3y^3)` glint law, linear albedo–slope covariance, logit-Gaussian albedo filtering, Jacobi–Anger warp damping, skin sebum thin-film interference (`0.04 ΔE_00`), studio hair cuticle diffraction (`< 0.8 ΔE_00`), T14 runtime hair/wrinkle MLPs.

---

## 2. The 8-Hour Wave Schedule (`T+0:00 → T+8:00`)

```mermaid
flowchart LR
    W0["Baseline T+0:00<br/>6.3-7.6/10 · 7.85-8.07 ms<br/>418 KiB/hero"] --> W1["Wave 1 (T+0:00-2:00)<br/>Anti-Wax & LTC Softbox<br/>7.5 → 8.5/10 · <= 8.0 ms"]
    W1 --> W2["Wave 2 (T+2:00-4:30)<br/>3D Wet-Eyes, Oral, Dual-Groom K=8<br/>+ Zero-Splat Coils & UV GI<br/>8.5 → 9.0/10 · 6.4-9.2 ms"]
    W2 --> W3["Wave 3 (T+4:30-6:45)<br/>Continuum Shape Bony Layers + 142 CC<br/>Photo Teacher + Tracks A/B + 8-90 Aging<br/>+ Dual-Style Photoreal/Anime<br/>9.0 → 9.5/10 · <500 KiB · <=10 ms"]
    W3 --> W4["Wave 4 (T+6:45-8:00)<br/>Blind Opus Polish &<br/>Multi-Hardware Cert<br/>9.0-9.5/10 Certified"]
```

### Wave 1 (`T+0:00 → T+2:00`): Anti-Wax & Studio LTC Softbox (`7.5 → 8.5/10`, M4 `<= 8.0 ms`)
- **Primary Goal:** Eliminate all six `tier_pyramid_v1` waxy regressions, reclaim `~1.35 ms` via KM LUT, and lock down clean reusable `stdlib/` optical primitives (`0 LOC` in `crates/`).
- **Concrete Deliverables:**
  1. **Rebuild & Lock Baseline Tables:** Run `build_tier1_geom.py`, `distill_portrait_table.py`, `bake_cornea_caustic_lut.py`, `build_tier3_hair.py`; verify exact SHA-256 parity with `tier1_manifest.json` & `tier2_manifest.json`.
  2. **`stdlib/lighting/ltc_rect.wgsl` (`16×16` `rgba16f` = `2 KiB`):** Loop-free clipped spherical quad integral (`dortgen`) evaluating calibrated nested two-zone softboxes (`0.65` outer + `0.35 × 0.55²` core) for key & fill across skin/eyes/lips + fixed **`2×5` GGX quadrature** for narrow rear rim.
  3. **`stdlib/skin/km_lut.wgsl` (`64×64×4` 3D LUT = `128 KiB`):** Bake 31-band Kubelka–Munk + Loft BioSkin/PhotochemCAD bilirubin (plus archetype-parameterized olive/elf pigment basis) `on_dirty`, replacing per-fragment 31-band loop (**saves `~1.2–1.5 ms` in `head`**).
  4. **OpenPBR + `PEGIM=1.6` + Portrait Breakup (`stdlib/skin/micro_breakup.wgsl`):** Wire `stdlib/materials/openpbr.wgsl` (`DfgLut`, `openpbr_fold_slope_variance`); fix `r^4` via single-squared `r = sqrt(α)` (`α_narrow ∈ [0.22, 0.34]`, `α_broad ∈ [0.42, 0.54]`); amplify fine micro-slopes `1.6×` on sharp lobe (relaxing to `1.0×` on deep creases `|nf| ∈ [0.08, 0.24]`); bake Tier-2 second slope moments `(E[px²], E[py²])` in `bake_tier2` (`0.00 ms` steady) + curvature folding (`k <= 0.18`) + 3-octave `kbPortre` (`0.46 / 1.05 / 2.3 mm`) + `>= 6-bit` roughness storage; port Inés **`sideLight` multiplicative oblique dark-skin SH/rim** (zero ashy veil!) + **`film.ts` rational clip `x/(1+4.6x)`** + dual-mip groove occlusion.
  5. **Kill Double-SSS (`√A` Single-Pass Burley):** Delete `t3_skin_wrap(nl, 3.50)`; tighten screen Burley to `d = (0.36, 0.128, 0.096) mm × (B/0.02)^(-0.13,-0.37,-0.27)` with `√A * (G * (√A E))` split; exclude `through` transmission from diffuse blur.
  6. **Decoupled Eye Catchlights + `stdlib/post/portrait_camera.wgsl`:** Decouple opposite fill/rim catchlight & tear sheen from `key_vis`; reflect Wave 1 LTC softbox with Inés `1.74 mm` lid-thickness upper-edge flagging; swap ACES for Nobody portrait tone curve (`1.35` power, `0.006` toe, `0.35/0.65` shoulder, `2.8%` bloom, luma-only unsharp).
- **Wave 1 Exit Gate (`Beat-1 Challenger` at `T+2:00`):**
  - White-furnace constant-albedo error `<= ±1%` (zero double-SSS gain drift).
  - Rotating `1.25 × 2.10 m` softbox `90°` rotates forehead highlight & corneal catchlight `90°`.
  - Non-zero folded slope variance at `0.309 mm/px` portrait framing and `< 1.5%` specular drift over `4×` zoom.
  - Subject 0 oblique cheek retains rich mahogany chroma; both subjects have crisp shadow-side eye catchlights.
  - `wgsl-check --forbid-holes` (`0` holes), `check --offline` (`100% det: true`, `<= 6` SSBOs/stage, `0` WGSL `override`s), M4 Metal `1024²` `f32` `det-only` p50 **`<= 8.0 ms`** (target `~7.1–7.8 ms`).

### Wave 2 (`T+2:00 → T+4:30`): 3D Wet-Eyes, Oral Light, Dual-Groom `K=8` + Zero-Splat Coils & UV GI (`8.5 → 9.0/10`, M4 `6.4–9.2 ms`)
- **Primary Goal:** Close every close-up anatomical/optical gap across all 4 archetypes (eyes, mouth, both straight/swept and afro coiled grooms, multi-bounce UV GI, ear translucency, meso-skin).
- **Concrete Deliverables:**
  1. **3D Wet-Eye Suite (`stdlib/eye/`):** Lid-bound 3D tear meniscus (`siviAg`, `192×7`, `gzYasYay` concave glint), 3D caruncle/plica (`pinarAg`, `80×48`), 3D wet waterline (`rafAg`, `192×10`), and Inés `lidContact` (`+0.14 mm` corneal push). Extend Loft's chromatic RGB `(1.372/1.376/1.384)` `64×64×16` caustic LUT with paired `rg16f` `(entry_x_mm, entry_y_mm)` (`+256 KiB`) for true entry-point lid/lash occlusion; add `on_dirty` `2048×512` procedural Fuchs-crypt fibrous parallax iris (`0` PNGs, 8+4-step relief march at `fp < 0.08 mm`) + `1024×128×2` (`256 KiB`) shared lash shadow/reflection atlas.
  2. **Analytic Oral Light & Dental Optics (`stdlib/oral/`):** Port Inés `oralLight` (~60 LOC WGSL: 33-pt live lip rim + 17-pt incisal arch) + Nobody `disi`/`eti`/`dili` (`F0=0.056`, `1.55 mm` translucent incisal band, gingival saliva meniscus, `0.45 mm` Voronoi filiform tongue papillae, geometric-series red cavity bounce). Keep Orc tusk collision strictly segregated via `has_tusks`.
  3. **Dual-Groom Engine (`stdlib/groom/`, `0` Neural Splats):**
     - *Path A — Straight / Wavy / Silvan Swept / Beard / Orc Braids:* Wire strands into Loft's **`stdlib/groom/tile.wgsl` (`K=8` SoA + Pass-B 8-bin tail, `<= 5,132 B` shmem)**, upgrading with Nobody's `tutamKod` (`2 B/strand` 3D Voronoi lock clumping), `kapsama` trapezoidal coverage, `tuy` vellus slot-guard + same-strand joint dedup, `ayvaUret` (`<= 24k` live GPU silhouette-culled 3D peach fuzz + optical-depth-conserving analytic fallback), Chiang/Marschner `64×32×32` `Np` LUT, and Pass-B trigger fix for `20×` step-jumps (`< 2.0` mean / `< 6.0` p95 codes).
     - *Path B — Coiled / Afro Groom (Zero Splats!):* Keep `R4-N06` `17.7k` 8-seg ribbon coils (`0.75 ms`) + `96×88×64` `HairVol` (`2.06 MiB`), add **Inés minimum screen-width coverage conservation** (`span = max(px * 2.03, width * 1.58)`, `alpha *= width / span`) + grazing ellipsoid fade (**target: cut `5.99%` flicker to `<= 1.5%`**), port **Inés 10-step `scatterCurl` scalp/nape raymarch** (replaces `142k` SPZ splats cleanly!), and add guard-hair sparkle + quadratic tip-bend spring.
  4. **`512²` UV BVH Multi-Bounce GI (`sekme`), Metric UV Burley, Ears & Meso-Skin:**
     - `512²` 16-slot UV hit ring (`sekme`/`topla`, 1 stratified cosine ray/texel/frame vs coarse L0/L1 proxy BVH, alternating frames with 4-band metric-scaled `0.5/1/2/4 mm` UV Burley with `dikis` seam padding & `√A` split).
     - `3D RBF` ear color (`σ = 2.6 mm`, `~6 KiB`) + Inés dual-beam premultiplied `512²` ear thickness + Beer–Lambert RGB glow (crucial for **Silvan Elf Tauriel** thin pointed ears!).
     - `kizarik` `3–20 mm` warped meso-mottling + `filmYumru` anti-vaseline wetness (`0.62 & 1.25 mm` sweat bumps, `9 mm` shoreline feather) + `stdlib/materials/aniso_footprint.wgsl` for oblique UV-stretched cheek/forehead sampling.
- **Wave 2 Exit Gate (`Beat-2 Challenger` at `T+4:30`):**
  - All 4 archetypes render live on M4 Metal (`1024²`, `f32`, `det-only`): Afro path **`<= 7.2 ms`** p50, Straight `K=8` + Vellus path **`<= 9.5 ms`** p50, `<= 6` SSBOs/stage, `0` buried lashes/roots, `0` hair tile overflows.
  - Afro coil motion flicker drops from **`5.99%` → `<= 1.5%`** at `0.5°/f`.
  - Eye macro (`closeup=1`) shows crisp parallax crypts, corneal entry-point lash shadow, 3D tear meniscus & caruncle; smile (`expr=1`) shows real lip-aperture oral shadow & translucent tooth incisal edge.

### Wave 3 (`T+4:30 → T+6:45`): Continuum Shape Bony Layers + `142` CC Creases + Multi-View Photo Teacher + SIGGRAPH Tracks A/B + Continuous `8→90` Aging & Dual-Style Photoreal/Anime (`9.0 → 9.5/10`, `< 500 KiB`/hero)
- **Primary Goal:** Break the "young-face-with-aged-lines" & "shared-GNM-skull" geometry ceilings, promote SIGGRAPH Paper Tracks A & B into real-time head optics, unlock continuous `8→90` aging & living micro-motion, and prove **Dual-Style Photoreal / Stylized-Anime** sharing one rigged `< 500 KiB` hero.
- **Concrete Deliverables:**
  1. **Continuum Shape Mesoscale Bony Layers + `142` Semi-Sharp CC Creases:**
     - Tag GNM Tier 0→1 Catmull–Clark with **`142` semi-sharp creases** (lid shelf `1.0`, upper lid crease `0.9`, vermilion `0.35`, alar base `0.6`, nostril rim `0.4`, Elf pinna helix, Orc brow/scar bevel).
     - Split Tier 1 into **`Tier1Macro`** (L0/L1 `XYZ` bony/hollow deltas — distinct orbital socket, zygomatic plane, buccal hollow, jaw angle, SCM/neck for Fair-58, Idris-like Male, Silvan Elf Tauriel's slender jaw/outer-canthus/pointed pinna, and Scarred Orc's projecting lower arch/brow/scar) + **`Tier1Crease`** (L1/L2 normal-space permanent folds, causal-context range-coded `< 150 KiB`).
     - Add Inés 5-float/vert quadratic-Z forward-blink **`lid-sweep`** (`w*(dx, dy, dz + 4*(1-w)*bulge_z)`).
  2. **Two-Stage Multi-View Photo-to-Table Teacher (`< 500 KiB`/hero, `0` PNGs):**
     - *Stage A (Clay Form):* Solve `Tier1Macro` (`~140–160 KiB`) on bare clay under calibrated Wave 1 LTC lights from multi-view silhouettes + shading normals (strictly clean-room / CC0 / synthetic references — zero banned datasets).
     - *Stage B (Metric-Corrected Chromophore + Relief):* Invert surface-metric-corrected (`ds² = du^T G du`, eliminating `1.35×` forehead UV stretch!) linear residuals into `OGRENCI1` (`~250–320 KiB`, raising photo-detected peak hit rate far above `1–4%`, plus `52²` oil/roughness, `64²` `yanharita` hairline clean fill, 3D RBF ear cloud). Total per hero: **`~450 KiB < 500 KiB`**.
  3. **SIGGRAPH Paper Tracks A & B Integration (`stdlib/materials/`):**
     - *Track A (Anisotropic Kac–Rice `COOK_03`):* Wire narrow `c(η) ∈ [2/π, 2/3]` micro-glint density into `stdlib/materials/glint_ggx.wgsl` and verify non-Gaussian skin-pore glint parity across `0.08 → 0.5 mm/px` zoom.
     - *Track B (Certified Micro-Cavity Operator `COOK_01`):* Land strictly nonnegative `f16` (`G_gg >= 0`) `136 B` 8-group/4-port recolorable cavity operator + within-group bound $\Delta_{\text{intra}}$ in `stdlib/materials/micro_cavity.wgsl`, applied to deep pores, wrinkles, and Orc battle scar (`<= 0.3 ms` M4, `< 0.05 pp` vs `f64` oracle).
  4. **Continuous `8 → 90` Aging, Dynamic Strain & `huy` Micro-Life (`stdlib/rig/aging.wgsl`):**
     - Anchor all age deltas to de-wrinkled smooth GNM neutral template `S` (zero fold bleed into young faces!), with `kabaRenk` `>8/<8 mm` frequency split, `1/√Σw²` variance-preserving patch morph, per-texel `yKir` onset, coupled `arcus senilis` (`smoothstep(60,76,age)`), sclera yellowing, and `OZ=0.42` greying.
     - Add `kivrim` synthetic compressive Green-strain injection (`512²` `gerinimH`) + `512²` `rgba16f` capillary perfusion PDE (`kanH`) + Inés `foldPair`/`lidGrain` + `1/120 s` deterministic `huy` staggered life (eyes → brows `+45 ms` → mouth `+95 ms`, VOR, Watson–Yellott pupil reflex, Bell's blink).
  5. **Dual-Style Photoreal / Stylized-Anime Switch (`stdlib/styles/`):**
     - Promote cleaned `R4` pack modules (`comic_halftone.wgsl`, `painterly_gouache.wgsl` with parameterized hair color + optimized `<= 5 ms` brush, `sculpture_museum.wgsl`, `ink_and_motion.wgsl`) + a crisp cel/anime portrait mode (`anime_portrait.wgsl`, smooth face-shadow plane terminator + clean lip/eye highlight + zero subpixel noise) driven by the **exact same `< 500 KiB` rigged Tier 1+2 hero** (`style_mode` switch, `0` extra character assets!).
- **Wave 3 Exit Gate (`Beat-3 Challenger` at `T+6:45`):**
  - All 4 archetypes unmistakably distinct in **bare clay** (zero "brother skull" leak on Tauriel or Fair-58), `0` eye/tusk/lip collisions across smile/blink/snarl, `< 500 KiB` per hero (`0` PNGs), M4 Metal `1024²` `f32` `det-only` **`<= 10.0 ms`** (`~6.9–7.4 ms` Afro / `~8.9–9.9 ms` Straight `K=8`).
  - Continuous `8 → 24 → 58 → 90` strip shows zero wrinkle bleed at age `8`/`24` and real bony hollowing + creases + `arcus senilis` at `58`/`90`.
  - Track B `f16` cavity shader passes `0` negative `G_gg`, `< 0.05 pp` vs `f64`, `<= 0.3 ms` M4.

### Wave 4 (`T+6:45 → T+8:00`): Blind Opus Polish & Multi-Hardware Cert (`9.0–9.5/10` Certified)
- **Primary Goal:** Independent zero-inflation blind verification, targeted defect polish, and multi-hardware determinism & performance certification.
- **Concrete Deliverables:**
  1. **Blind Randomized Claude Opus Audit (`claude -p --model opus`):** Locked 10-shot matrix across all 4 archetypes (**Fair Age-58, Dark Idris-like Male, Silvan Elf Tauriel, Scarred Orc**) + `8→90` age strip + Dual-Style Photoreal/Anime + unscaled 1:1 native `512×512` eye/skin/hairline macros + `0.5°/f` motion flicker audit (`<= 1.5%` target). Zero self-scoring!
  2. **Final Surgical Polish Loop:** Fix every P0/P1 visual or temporal defect flagged by Opus without breaking budgets or adding any `crates/` LOC.
  3. **Multi-Hardware Certification:**
     - **Apple M4 Metal (Primary):** Quiet/uncontended (`contended: False`, `load_control_* <= 1.10 ms`) 300-frame `1024²` `f32` `det-only` profiles + bit-exact `SHA-256` repeatability across all 4 archetypes + Dual-Style modes (`<= 10.0 ms` p50/p95).
     - **Vast.ai NVIDIA RTX 4080S / 4090 Headless Vulkan (Optional Cross-Backend Cert):** Only invoked AFTER local M4 clears Opus `>= 9.0/10`, using the fail-closed spurt harness (`trap cleanup EXIT`, `/etc/vulkan/icd.d/nvidia_egl_icd.json`, zero WGSL `override`s, verified `$0.00/hr` teardown receipt!).
  4. **Final `L0` Closeout & `stdlib/` Promotion Check:** `tools/check.sh static`, `loft wgsl-check --forbid-holes`, `loft check --offline --json` across all scenes and promoted `stdlib/` modules; update this ledger with final hashes, scores, and receipts.

---

## 3. Non-Negotiable Red Lines & Enforcement Matrix

| # | Red Line | Hard Quantitative Threshold | Automated Enforcement Gate |
|---:|---|---|---|
| **RL-1** | **Zero Rust Core Bloat** | **`0 LOC` modified/added in `crates/`** (never stage Dec-21 `crates/loft-passes/` dirty files!) | `git diff --stat crates/` must be empty in every Cambium lane and merge commit. |
| **RL-2** | **100% Determinism** | **`100% det: true`** across every pass; **`0`** `fwidth`/`dpdx`/`dpdy` in deterministic passes; **`0`** atomics in bakers; bit-exact RGBA `SHA-256` repeatability. | `loft check --offline --json` (`all det == true`) + 2-run SHA-256 match + `rg 'fwidth\|dpdx\|dpdy'`. |
| **RL-3** | **Storage Buffer Cap** | **`<= 6` SSBOs per shader stage** (Metal/Vulkan portable tier; strictly tighter than legacy `vera_hero`'s `8`). | `loft check --offline --json` (`max_storage_per_stage <= 6`). |
| **RL-4** | **Compact Per-Hero Size & Zero Splats** | **`< 500 KiB`** per rigged hero archive (`Tier1Macro` + `Tier1Crease` + `OGRENCI1` + 3D RBF ear); **`0` PNG textures**; **`0` Gaussian/SPZ splats**. | Manifest byte audit (`<= 512,000 B`/hero) + zero `.png`/`.spz` asset bindings. |
| **RL-5** | **Zero WGSL `override` Keywords** | **`0` occurrences of WGSL `override`** anywhere in `.wgsl` files (prevents `wgpu 30.0.1` / `naga 29` `process_overrides` crash on Linux Vulkan). Use `arrayLength(&Table)` auto-detection (`aee3fe73`). | `rg '^\s*override\b' stdlib/ out/ scenes/` must return `0` matches; `loft wgsl-check --forbid-holes` (`0` holes). |
| **RL-6** | **Fail-Closed Vast.ai RTX Teardown (`$0.00/hr`)** | Any remote Vast.ai RTX spurt MUST run inside a single fail-closed script with `trap 'vastai destroy instance "$ID"' EXIT`, `nvidia_egl_icd.json` (`libEGL_nvidia.so.0`), hard wall timeout, and a post-run `vastai show instances` receipt confirming **`0` running instances / `$0.00/hr`**. | Playbook in [16_vast_rtx_vulkan_playbook.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/16_vast_rtx_vulkan_playbook.md) + `FINAL_NATURE_HANDOFF.md` §2.4. |
| **RL-7** | **Workgroup Shmem & `has_tusks` Safety** | **`0 B` shmem** in all skin/eye/bake/GI passes; **`<= 5,132 B` (`<= 16 KiB`)** strictly for verified `stdlib/groom/tile.wgsl` `K=8+Tail`. **Never** remove `has_tusks` guard on orc-trained `DrapeBasis.bin` (`1.912 mm` leak!). | `loft check --offline --json` + CPU contact & burial proof (`0.000%` buried roots/lashes, `0` eye/tusk poke-through). |
| **RL-8** | **Zero 1-Actor Hacks & Clean-Room IP** | **`0`** hardcoded actor IDs or UV-mm magic blobs in shared `stdlib/`; **HARD BAN** on MetaHuman assets/curves, Digital Emily, USC-HairSalon, Hair20k, DiffLocks, CT2Hair. | `rg` review + clean-room license manifest per asset; `[1-ACTOR HACK -> reject]` gate from `07_` & `08_`. |

---

## 4. Hierarchical Research Memory (`L0–L4`) & Active Handoff Pointers

- **`L0` (`00_EXPEDITION_LEDGER.md`):** This file — root baseline inventory, 8-hour wave schedule, red lines, and active handoff pointers.
- **`L1` (Upstream Study Hubs — Read-Only Truth):**
  - [00_INDEX.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/00_INDEX.md) & [08_INES_X_NOBODY_X_LOFT_ROADMAP.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/08_INES_X_NOBODY_X_LOFT_ROADMAP.md) (Inés × Nobody × Loft synthesis & Wave 1–3 equations)
  - [05_SIDE_BY_SIDE_REPORT.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_tier_pyramid_vertical_slice/05_SIDE_BY_SIDE_REPORT.md) & [00_CONTRACT_AND_COORDINATES.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_tier_pyramid_vertical_slice/00_CONTRACT_AND_COORDINATES.md) (Tier Pyramid contract & M4 receipts)
  - [07_SPRINT_STATUS_AND_PENDING_ROADMAP.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/07_SPRINT_STATUS_AND_PENDING_ROADMAP.md) (SIGGRAPH Tracks A & B, Codex #2 backlog, Graveyard)
  - [CAMPAIGN_EXECUTIVE_SUMMARY.md](file:///Users/nicholasbardy/git/loft/out/campaign_5h_hacky_stunning/CAMPAIGN_EXECUTIVE_SUMMARY.md) & [FINAL_5H_CLAUDE_OPUS_AUDIT.md](file:///Users/nicholasbardy/git/loft/out/campaign_5h_hacky_stunning/FINAL_5H_CLAUDE_OPUS_AUDIT.md) (`R4` coils & Dual-Style stylized pack)
- **`L2` (`wave2_abi/`, `audits/`):** Frozen Wave 2 ABI contracts, Beat-1..3 Challenger verdicts, and blind Claude Opus scorecards.
- **`L3` (`wave1_astra/`, `wave1_neon/`, `wave1_helium/`):** Immutable per-lane technical audits, numerical proofs, and M4/RTX JSON receipts.
- **`L4` (`~/git/_wt/exp_h{1,2,3}_*`):** Isolated Cambium build worktrees (preserve ignored outputs under `out/` before `cambium remove --safe`).

| Consuming Lane | Active Worktree / Directory | Current Assignment | Status |
|---|---|---|---|
| **Wave 1 Optics & LTC (`exp/h1-optics`)** | `/Users/nicholasbardy/git/_wt/exp_h1_optics` | `stdlib/lighting/ltc_rect.wgsl`, `stdlib/post/portrait_camera.wgsl`, decoupled lid-flagged eye catchlights, `tier_pyramid_v1` table rebuild | **ACTIVE (WAVE 1)** |
| **Wave 1 Skin & Anti-Wax (`exp/h2-skin`)** | `/Users/nicholasbardy/git/_wt/exp_h2_skin` | `stdlib/skin/km_lut.wgsl`, `stdlib/skin/micro_breakup.wgsl`, OpenPBR + `PEGIM=1.6` + `√A` single-pass Burley + Inés `sideLight`/rational clip | **ACTIVE (WAVE 1)** |
| **Wave 2/3 Shape & Wet-Eyes (`exp/h3-shape-eye`)** | `/Users/nicholasbardy/git/_wt/exp_h3_shape_eye` | Wave 2 ABI prep (`wave2_abi/`): 3D wet-eye meshes, `oralLight`, Dual-Groom `K=8` + coil AA, `142` CC creases, `Tier1Macro` 4-archetype bony sculpts | **ACTIVE (WAVE 1→2)** |
| **Challenger & Opus Audits (`audits/`)** | `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/audits/` | Beat-1 (`T+2:00`), Beat-2 (`T+4:30`), Beat-3 (`T+6:45`) Challengers + Wave 4 blind Claude Opus cert | **SCHEDULED** |
