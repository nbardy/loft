# Beat-1 Counter-Oriented Socratic Challenger Verdict (Neon-4)

**Role:** Fresh-Context Counter-Oriented Challenger (`socratic-expedition` Mode 4 — `COUNTER_ORIENTED_REFLECTION`)  
**Date:** 2026-12-29  
**Audited Inputs:**
- [FINAL_4H_CAMPAIGN_REPORT.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/FINAL_4H_CAMPAIGN_REPORT.md)
- [opus_final_audit.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md), [opus_epoch4b_audit.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4b_audit/opus_epoch4b_audit.md), [opus_epoch4a_audit.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4a_audit/opus_epoch4a_audit.md), [opus_epoch3_audit.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_3_audit/opus_epoch3_audit.md)
- [GOAL_SCORECARD.md](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md) + direct visual inspection of `RAVINE_SIDE_BY_SIDE.webp` & `NORTH_SHORE_SIDE_BY_SIDE.webp`
- Primary WGSL/Loft code: `stdlib/materials/{continuum.loft,continuum.wgsl,continuum_bark.wgsl,continuum_granite.loft,habitat_bake.wgsl,habitat_pages.wgsl}`, `stdlib/geometry/mesh_bake.loft`, `scenes/ravine_loft/*`, `scenes/north_shore_v7/*`, `crates/loft-passes/src/authored_compute.rs`

---

## Executive Verdict: `PROBE_FIRST` (with Mandatory Scope Trim)

**Do NOT greenlight full Wave 2 builder fan-out yet.** The previous 4-hour / 18-worker campaign proved Loft's architectural cleanliness (`0 LOC` in `crates/`, `18/18 det: true`, `< 11 ms` on M4 Metal) and pushed `north_shore_v7` to `7.6/10`, **but stalled `ravine_loft` at `6.5/10` (`+0.2` over R6 — strictly inside `±0.3` reviewer noise, and `-2.0` behind the `8.5` baseline).**

The proposed Wave 1–4 mega-expedition plan is currently **loaded with 3 classic multi-hour engineering traps** (Vast.ai RTX 4080S Vulkan bringup, premature granular hardware tiers, and an unverified full-canyon GPU SDF Surface Nets baker under `det: true` / zero-atomics) AND **1 unprobed integration hazard** (blindly stacking `continuum_bark` + `continuum_granite` onto scenes sitting at `73.7 / 75.0 MiB`, `4,063 / 4,065` LOC, and tight M4 fragment budgets). Run the **5 falsifiable Gate-1 probes** first, cut the time-sinks from the critical path, and stage the 4 guaranteed `+1.0 to +2.0` visual moves cleanly.

---

## 1. Ruthless Autopsy of the Previous Campaign: Confirmation Bias & Math Theatre

### 1.1 Headline Surrogate Glazing vs. Visual Reality (`[REALITY]` Failure)
| What the Campaign Celebrated | What Primary Evidence & Eyes Actually Show |
|---|---|
| `ravine_loft` "Structural Rebuild" across 18 Astra-Ultra workers | Opus progression: `6.3 (R6) → 3.9 (E3) → 6.0 (E4A) → 6.4 (E4B) → 6.5 (Final 4C)`. **Net visual delta = `+0.2` (within `±0.3` noise)**; still **ties Stock North Shore v6 (6.5)** and trails Ravine baseline by **`-2.0`**. |
| "4.6× faster terrain / down from `15.29/17.43 ms` to `8.05/9.22 ms`" | Ravine's final Metal profile is flagged **`contended: True`** (`opus_final_audit.md` §3). Quoting speedups from contended profiles violates our own charter. |
| "6/6 bitwise-identical SHA-256 repeatability" | Opus audit noted only `cam0` had repeat captures at audit time; Epoch 3 previously shipped mislabeled pass timings (`waves` reported as `seed_pages`) and **zero visual inspection** before collapsing Ravine to `3.9/10` pitch-black. |
| "`2.37×` LOC compression" & "`2.48 / 4.35 MiB` VRAM" | `2.37×` counts only 4 shared modules; full transitive unique nonblank union is **`4,063 / 8,130 = 2.00×`** (literally **2 lines under** the `4,065` cap!). Offline `2.48/4.35 MiB` counts tables only; actual 720p descriptor payload is **`73.73 / 73.19 MiB`** (`1.27 MiB` spare under `75 MiB`). |
| "`north_shore_v7` beats Stock v6 by `+1.1` (`7.6 vs 6.5`)" | Real win on depth/water/lantern, but partly confounded: `v7` renders `1280×720` downsampled to `960×540` vs Stock `v6`'s native `960×540` with different framing (`~0.1–0.2` supersampling edge per Opus). |

### 1.2 Specific Math-Theatre & Cargo-Cult Failures Caught in Code
1. **Metric-Gaming Color Hacks (`gf_display_hue_lock` & Duelling Magic Tints):**
   - Epoch 3 shipped `gf_display_hue_lock`, clamping **86% of Ravine cam0 green pixels into `78°–86°`** (vs `25%` in baseline) to chase a scalar hue target — creating plastic molded greens until Opus forced its deletion.
   - Even after deletion, Epoch 4C **regressed Ravine's color and exposure away from baseline** despite a planned shadow fill: `cam0` luma dropped `0.237 → 0.215` (baseline `0.267`), Warm% fell `32.3% → 20.6%` (baseline `33.3%`), Emerald% surged `7.5% → 13.4%` (baseline `2.5%`), and `cam2` near-black pixels rose `13.6% → 15.1%` (baseline `4.8%`). Look at `scenes/ravine_loft/ravine_botany.wgsl#L194-L206` and `ravine_common.wgsl#L19`: ad-hoc RGB multipliers (`vec3f(.52,.79,1.39)`, `vec3f(.40,.72,1.62)`) are still fighting the lighting model.
2. **Reinventing Low-Craft 256² Noise Tiles (`habitat_bake.wgsl`) While Ignoring Existing Continuum Craft:**
   - `stdlib/materials/habitat_bake.wgsl` spent 247 LOC reinventing 5 toy `256²` noise tiles:
     - `hp_bark` (`habitat_bake.wgsl#L82-L94`) is 13 lines of 3-octave value noise + `sin()` pulses over `0.512 m × 1.024 m`, producing the **vertically smeared trunks** in North Shore `cam0`/`cam2`.
     - `hp_karst` (`habitat_bake.wgsl#L51-L71`) produced white-veined crazy paving in E4A and low-contrast blurry plaster in E4C.
     - `hp_footprint` (`habitat_pages.wgsl#L16`) is **isotropic** (`scalar / sqrt(n·v)`), smearing oblique cliff faces (`cam0` upper-left rock, `cam1` bank) in *both* tangent axes — driving `cam1` sharpness down to **`0.0641` vs baseline `0.1543`**!
   - Meanwhile, **`stdlib/materials/continuum_bark.wgsl` (285 LOC + `bark_wood_study.wgsl` 277 LOC)** and **`stdlib/materials/continuum_granite.wgsl` (393 LOC + `granite_study.wgsl` 348 LOC)** already exist in `stdlib/` with cylindrical seam closure, cubic branching furrows, curled outer lamina, quarry joints, interlocking minerals, and exact Jacobian moment pullback!
   - **Counter-Check (Avoiding Reverse Confirmation Bias!):** Don't assume wrapping Continuum is magic or free!
     - `continuum_bark` gives **`+0.0` on `ravine_loft`** (Ravine has no hero bare redwood trunks!).
     - `continuum_granite` under 85%-opaque smeared `hp_moss` on smooth sine-warped UV spheres (`boulder()` in `ravine_gorge.wgsl#L156`) will barely move Ravine `cam1` unless rock silhouette geometry AND moss thickness/coverage are fixed too.
     - Each `continuum_*` schedule allocates `174,762 × 20 B = 3.50 MiB` `ContinuumBank` + `ContinuumStatus` (**2 storage buffers**), adds **12 passes** (2 study deposits + 8 mip reduces + classify + publish), pulls in **`~1,100–1,400` LOC**, and `bark_cut_surface` runs a **`3×3` nested furrow loop with `exp()` + cubic forks per pixel** — unverified on M4 Metal at full-screen trunk coverage!
3. **CPU-Only Algebraic Precision Theatre:**
   - Worker handoffs celebrated `1.88e-9` pebble isotropy error, `5.94e-7` caustic Jacobian error, `0.949 m` CPU waterfall width, `257²` shadow spline phase tests, and `2.99×` moss nap RMS gain — while our direct inspection of `RAVINE_SIDE_BY_SIDE.webp` and `NORTH_SHORE_SIDE_BY_SIDE.webp` immediately shows:
     - **Zero glowing upper-canopy sky gap or backlit translucent foliage** in Ravine `cam0` (the single biggest perceptual gap vs the luminous baseline!).
     - **A rectangular pasted-strip waterfall** with a stiff mirrored strip in `cam2`.
     - **Smooth, blurry, airbrushed boulder cushions** in Ravine `cam1` (`5.9/10`).
     - **Obvious flat diamond polygons & dotted broken stems** in North Shore `cam2` and flat teal leaf cutouts in Ravine `cam0`.

---

## 2. Wave 2 Idea Triage: Multi-Hour Time-Sinks vs. Guaranteed `+1.0 to +2.0` Breakthroughs

### 2.1 High-Risk Time-Sink Traps (Burn `1–4+ Hours` for `0.0 to +0.2` Visual ROI)

| Proposed Idea | Risk & Root Cause (Verified in Codebase) | Expected Visual ROI | Challenger Ruling |
|---|---|---:|---|
| **1. Vast.ai RTX 4080S Vulkan Rendering** | Zero existing turnkey Vast.ai/Vulkan Loft harness in `tools/`. Headless Linux Vulkan ICD + NVIDIA driver + Rust cross-build + SSH asset sync + Vulkan-vs-Metal determinism debugging will burn **2–4+ hours**. Meanwhile M4 Metal ALREADY runs at `8–10 ms` (`>100 FPS`) with `6–8 ms` spare headroom! | **`+0.0`** | **CUT FROM CRITICAL PATH.** Post-expedition benchmark appendix ONLY, after local M4 scenes hit `>= 8.0/10`. |
| **2. Granular Hardware Tiers (`Low/Med/High/Ultra`)** | Premature multi-tier schedules multiply WGSL code paths, LOC count (Ravine is at `4,063 / 4,065`), and silent divergence bugs. Four tiers of a `6.5/10` scene is still a `6.5/10` failure. | **`+0.0`** | **DEFER.** Use 1 clean hero profile + simple numeric density params; add tier presets only AFTER hero look is certified. |
| **3. Full-Canyon GPU `on load` SDF Surface Nets Karst Baker** | `stdlib/geometry/mesh_bake.loft` only has 158 LOC of math helpers — **NO working GPU Surface Nets baker exists**. Under `det: true` (`authored_compute.rs:397`: **no atomics, no subgroups**), variable-count mesh extraction needs deterministic multi-pass prefix-sum compaction (2–3 hrs + fragile bugs). Worse: a `64³` grid over a `10×14×25 m` gorge has **`~0.39 m` voxel pitch — COARSER than existing `120×80` wall charts (`0.18 m`) and `40×33` boulders (`0.10 m`)**! Meanwhile `ravine_loft.loft` ALREADY bakes `86,185` rock vertices (`rest_cs`) and `73,768` botany vertices (`grow_flora`) `on load`! | **`+0.0 to +0.3`** *(high regression risk)* | **PIVOT.** Replace whole-canyon Surface Nets with **fixed-topology high-res subdivided polyhedra / stratified cliff blocks Newton-projected (`project_zero`) onto a sharp Voronoi-cleaved karst SDF** (`on load`, `0` atomics, `100% det: true`, `<= 4 cm` pitch on hero `cam1`/`cam2` rocks). |
| **4. Blindly Stacking Raw `continuum_bark` + `continuum_granite` Schedules** | Adds `24` passes, `~7 MiB` storage buffers (blowing `75 MiB` unless `habitat_bake`'s `10.8 MiB` is retired), extra storage-buffer stage bindings, `~1,400` LOC, and an unprofiled `3×3` per-pixel `bark_furrows` loop — with zero benefit from bark on Ravine. | **`+0.4` NS / `+0.1` Ravine** *(if unprobed: high budget blowup)* | **PROBE FIRST (Gate 1.2).** Measure 1-factor M4 perf/VRAM/bindings first; if `> +2.0 ms` or over storage limits, **bake Continuum donors `on load` into a `512²`/`1024×512` periodic anisotropic moment atlas**! |

### 2.2 The 4 Guaranteed `+1.0 to +2.0` Opus Visual Breakthroughs

Every move below maps **1:1** to the exact primary defects seen in `RAVINE_SIDE_BY_SIDE.webp`, `NORTH_SHORE_SIDE_BY_SIDE.webp`, and `opus_final_audit.md`:

1. **Move 1 — Ravine Luminous Canopy Gap + Backlit Transmissive Foliage + Warm Shadow Bounce + Organic Waterfall (`+0.8 to +1.2` on `ravine_loft`, targeting `6.5 → 7.5+`)**
   - **Target flaw:** Top-left baseline vs top-right `ravine_loft_cam0` shows `ravine_loft`'s closed dark ceiling (`luma 0.215`, `Warm 20.6%`, `Emerald 13.4%`), zero sunlit golden-lime backlit canopy fronds, `cam2`'s pitch-black right third (`15.1% < 3%`), and rectangular pasted-strip waterfall.
   - **Root fix:** Open a true upper-gorge sunlit sky aperture in `ravine_botany.wgsl` + `canopy_bake`; add physically-grounded thin-leaf backlit subsurface transmission (warm chartreuse-gold through sunlit crowns/ferns, eliminating emerald plastic tints); inject real sunlit-sandbar + sky-gap warm bounce into `cam2`'s right wall; reshape the waterfall into a rocky-notched multi-strand cascade with tapered feathered edges, exposed wet dark rock splits, and soft broken plunge reflection.
2. **Move 2 — Sharp Fractured Hero Karst/Granite (`on load` Newton-Projected SDF Meshes) + True 3D Silhouette Moss Depth (`+0.6 to +1.0` on Ravine `cam1`/`cam2`, `+0.3` on NS)**
   - **Target flaw:** Ravine `cam1` (`5.9/10`, sharpness `0.064` vs `0.154`) suffers from smooth sine-warped UV-sphere boulders (`ravine_gorge.wgsl#L156`) coated in smeared isotropic moss paint.
   - **Root fix:** Keep `on load` fixed-topology deterministic baking (`0` atomics, `0 B` shmem), upgrade hero near-field boulders & cliff ledges to high-density subdivided meshes Newton-projected (`project_zero`) onto a sharp **Voronoi-cleaved + stepped-strata rock SDF** (`<= 4 cm` vertex pitch), expose crisp wet rock facets between colonies, and populate rock rims/crests with dense 3D instanced moss tufts/cushions for real silhouette depth.
3. **Move 3 — Curved Compound Botany Blades (Killing Diamond Polygons & Dotted Stems) + Real Continuum Bark on Hero Trunks (`+0.6 to +0.9` on `north_shore_v7`, targeting `7.6 → 8.3–8.5`, plus `+0.3` on Ravine `cam0`)**
   - **Target flaw:** North Shore `cam2`'s obvious flat diamond overhang leaves, broken dotted stems, smeared 256² trunk bark (`cam0`/`cam2`), and faceted pinkish lantern roof (`cam1`); Ravine `cam0`'s flat teal leaf cutouts.
   - **Root fix:** Upgrade `stdlib/botany/rooted_sprays.wgsl` to replace flat diamonds/coarse cards with cambered multi-segment curved compound blades + minimum pixel-safe stem thickness; wrap `stdlib/materials/continuum_bark.wgsl` (either direct or `on load`-baked 1024×512 seamless cylindrical moment map after Gate 1.2) onto North Shore's redwood trunks; double lantern roof angular tessellation with weathered grey granite pigment.
4. **Move 4 — Anisotropic Footprint Filtering + Continuum Granite Donor Integration (`+0.3 to +0.5` on BOTH scenes)**
   - **Target flaw:** `hp_footprint` isotropic blur destroys oblique rock/bank detail (`cam0` upper-left smear, `cam1` sharpness `0.064`).
   - **Root fix:** Replace single isotropic `hp_lookup` on oblique rocks/moss with 2–4 tap anisotropic footprint sampling along the major/minor screen-projected tangent axes, backed by `continuum_granite`'s real mineral/joint donor (or `512²` Continuum-baked page replacing `hp_karst`), reclaiming `habitat_bake` VRAM.

---

## 3. Five Non-Negotiable Falsifiable Gate-1 Criteria (Before Wave 2 Builders Touch Scene Code)

No Wave 2 scene builder launches until **all 5 binary gates** pass with saved receipts in `agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/audits/`:

| Gate | Mandatory Falsifiable Check | Exact PASS Threshold | Hard FAIL Action |
|---|---|---|---|
| **G1.1 — Clean Baseline & Git Lock** | Commit Final-4C `stdlib/` + `scenes/{ravine_loft,north_shore_v7}/` (excluding pre-existing Dec-21 `crates/loft-passes/` diff). Run 1 clean `contended=False` M4 Metal profile (`>= 60 frames`) for `ravine_loft` + back-to-back repeat renders on all 6 cams. | Clean git status for scene/stdlib; `contended=False` profiles for BOTH scenes; `6/6` exact SHA-256 repeats; honest full transitive unique LOC & total descriptor VRAM ledger recorded. | Block Wave 2 until clean baseline receipts exist (never benchmark against `contended=True`). |
| **G1.2 — 1-Factor Continuum Wrapping Probe** | Isolated 1-factor probe wiring `continuum_bark` (NS trunks) and `continuum_granite` (hero rock) checked with `loft check --offline --json` + 1 `contended=False` M4 Metal profile. | `0 LOC` in `crates/`, `100% det: true`, `0 B` shmem, total VRAM `<= 75 MiB` (retiring redundant `habitat_bake` pages if needed), fragment pass delta `<= +2.0 ms`, total frame p95 `<= 14.0 ms`. | If direct per-pixel Continuum blows `ms`, VRAM, or storage-buffer limits, **PIVOT** to `on load` Continuum-donor bake into `512²`/`1024×512` periodic anisotropic moment atlases. |
| **G1.3 — `on load` Karst Mesh Baker Feasibility Proof** | 1-pass `loft check --offline --json` + memory/pitch calculation proving the karst baker design before full implementation. | `100% det: true`, **0 atomics**, **`0 B` shmem**, hero `cam1`/`cam2` rock vertex pitch **`<= 4 cm`**, added table VRAM **`<= 8 MiB`**, raster delta **`<= +1.5 ms`**. | **REJECT** whole-canyon Surface Nets / Marching Cubes; lock **fixed-topology high-res Newton-projected (`project_zero`) Voronoi/stratified SDF hero rock & cliff-slab meshes**. |
| **G1.4 — Scope Firewall & Staged 1-Factor Execution Lock** | Signed Wave 2–4 schedule amendment enforcing scope cuts and staged visual verification (preventing an Epoch-3 blind collapse). | Vast.ai RTX 4080S Vulkan & multi-tier hardware matrices explicitly deferred past `>= 7.8 / >= 8.3` local M4 certification. **Stage A** (Lighting/Canopy-Gap/Waterfall/Curved-Leaves) renders all 6 cams + Opus check BEFORE **Stage B** (Continuum/Karst-Mesh/Aniso-Moss) merges. | Reject any multi-subsystem blind drop that skips intermediate 6-cam visual inspection. |
| **G1.5 — Anti-Math-Theatre Pixel & Opus Acceptance Contract** | Lock quantitative pixel invariants + independent Opus audit on native `1280×720` renders + `220×220→512` crops; ban display hue-locks (`gf_display_hue_lock`). | **Ravine:** `cam0` luma `0.25–0.29`, Warm `>= 28%`, Emerald `<= 6%`; `cam1` sharpness `>= 0.11`; `cam2` Black `<3%` `<= 6.5%`; **Opus `>= 7.8/10`**. **NS v7:** zero diamond leaves / dotted stems / smeared bark / faceted lantern; **Opus `>= 8.3/10`**. M4 Metal `contended=False` p95 `<= 15.0 ms` (Ravine) & `<= 12.0 ms` (NS). | Any arm that gains LOC/math metrics while regressing luma/sharpness/blacks or failing Opus eyes is reverted immediately. |

---

### Bottom Line for the Lead Orchestrator
Cut Vast.ai Vulkan, defer hardware tiers, and drop whole-canyon Surface Nets. Run **G1.1–G1.3** as cheap 1-factor probes (~20 min), then execute **Stage A (Ravine canopy gap + backlit transmission + warm bounce + organic falls + curved compound leaves)** followed by **Stage B (probed Continuum bark/granite + fixed-topology Newton-projected fractured karst + 3D silhouette moss + anisotropic filtering)**. That sequence converts 4 hours of high-risk infra drift into a disciplined **`+1.3` Ravine (`6.5 → 7.8+`)** and **`+0.7–1.0` North Shore (`7.6 → 8.3–8.6`)** breakthrough.
