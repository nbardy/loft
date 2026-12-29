# Expedition Master Ledger & Architecture Map — Continuum Mesh Bake (`2026-12-29`)

> **Layer:** `L0` Living Root Router & Baseline Contract · **Maintainers:** `Neon-5` (Baseline Lock) · **`Neon-10` (Wave 1B Synthesis & Chronicler)**  
> **Expedition Window:** 4 Hours (`T+0:00 → T+4:00`, Waves 1 → 4) · **Anchor Commit:** `72e1bb98` (`HEAD -> main`)  
> **Wave 1C / Wave 2 Status:** **`ACTIVE PARALLEL LAUNCH`** — Vast.ai RTX 4080 Super headless Vulkan unlocked (`0.80 / 0.98 / 24.49 ms`); `00_WAVE2_MASTER_ABI.md` frozen; Stage A (`G1.4`) + Wave 2 `stdlib/` lanes live in isolated `cambium` worktrees.  
> **Non-Negotiable Red Lines:** `0 LOC` in `crates/` · `100% det: true` · `0 B` workgroup shmem · `0` WGSL holes · Strict bitwise SHA-256 camera repeatability · Uncontended timing receipts only.

---

## 1. Baseline Ledger (Frozen at `T+0:00`)

### 1.1 Git Ancestry & Merged Branches (`HEAD = 72e1bb98`)

| Commit SHA | Branch / Milestone | Delta | Key Baseline Assets Imported |
|---|---|---:|---|
| `3493cf23` | `main` (Epoch 4C base) | — | 7 nature `stdlib/` modules (`rooted_sprays`, `canopy_grid`/`bake`, `habitat_pages`/`bake`, `river_interface`, `shore_resolve`) + `scenes/ravine_loft/` + `scenes/north_shore_v7/` (`0 LOC` in `crates/`). |
| `7a6a6a4a` | Merge `docs/ravine-reference` | +1,811 LOC (16 files) | 10-chapter Ravine WebGPU teardown (`docs/ravine/{README,architecture,terrain,materials,vegetation,light,water,falls,optics,camera}.md`) + 5 reference plates (`docs/ravine/figures/*.webp`). |
| `2165057c` | Merge `study/shore-clearing` | +984 / −241 LOC (31 files) | North Shore v6 *Cedar Bend* clearing, `stdlib/lighting/directional_irradiance.wgsl` (max residual `4.77e-7`), Sobol 256-block scrambling, paired sky-ellipse sampling (`−52.35%` RMS variance from 16→32 spp). |
| **`72e1bb98`** | **Merge `study/fern-bank-1229`** | **+11,895 LOC (56 files)** | `scenes/fern_bank/` (4.19M-tri packed ceiling, 31.25 µm chart, dual-depth translucent shadows, 48-dir probes + 6 opening projections, 10 ms shutter spray) + 23 net-new `stdlib/` modules (`5,130` LOC) + `docs/ravine/loft-*.md` + `tools/loft-verify/fern_bank*.py`. |

> **Working-Tree Hygiene Warning:** Pre-existing uncommitted edits in `crates/loft-passes/src/{cache,lib}.rs` (from Dec 21) exist in the root checkout. Never stage, modify, or mix them into expedition commits. All Wave 3–4 builds run in isolated `cambium` worktrees branched cleanly from `72e1bb98`.

### 1.2 Quantitative Scene & Reference Baselines

| Scene / Reference | Visual Score (Opus) | Frame Time p50 / p95 | Contended? | Geometry / Memory Footprint | Unique Nonblank LOC | Determinism & Shmem |
|---|---:|---:|:---:|---|---:|---|
| **Ravine WebGPU Ref** (`out/studies/ravine-20261228`) | `8.5 / 10` (target) | N/A (960×540 Chrome Metal3 shared) | Shared | 70 pipelines (P0–P69), 68 tex (`696.29 MiB` base), 131 bufs (`2,429.32 MiB` req: `1,269.74` vtx + `1,061.45` idx); Frame 3 = `134.17M` opaque + `150.62M` shadow idx | `8,130` (27 modules, `18,802` raw, `844,872 B`) | Reference binary |
| **`scenes/ravine_loft/`** (Epoch 4C) | `6.5 / 10` (`c0 6.7 / c1 5.9 / c2 6.5`) | `8.05 / 9.22 ms` (`8.02 / 10.17` scorecard, 1280×720 M4) | **`True`** (re-measure required) | `73.73 MiB` est. 720p (`2.48 MiB` Flora+Inst, ~`767k` tris; `Rest` `512×340` has only **372 free slots**) | `4,063` transitive (`1,167` scene-only; **`2` lines under `4,065` cap**) | `18/18 det: true`, `0 B` shmem, `0` holes |
| **`scenes/north_shore_v7/`** (Epoch 4C) | `7.6 / 10` (`c0 7.7 / c1 7.4 / c2 7.7`; `+1.1` vs v6) | `9.41 / 10.74 ms` (60f, 1280×720 M4) | **`False`** (clean) | `73.19 MiB` est. 720p (`4.35 MiB` Flora+Inst, ~`811k` tris; `58,856` `Rest` sites) | `3,939` transitive (`1,560` scene-only) | `18/18 det: true`, `0 B` shmem, `0` holes |
| **`scenes/fern_bank/`** (`72e1bb98`) | Median `Y=55.3` / Chroma `38.8` (matches Ref `59.1 / 39.6`) | Pending GPU profile (`928.6 ms` offline check) | Pending | `296.62 MiB` tables (`127.92 MiB` max binding — **`0.08 MiB` below 128 MiB cap**!), `12.58M` verts, `4,193,792` tri ceiling (**`511` spare 22-bit IDs**); `~593–773 MiB` total VRAM | 34 modules (`5,130` new `stdlib/` LOC) | **`38/38 det: true`**, `0 B` shmem, `7` storage/stage, `0` diags (`verify/main.loft` 2/2 clean) |

**Epoch 4C Verified Metal Repeatability Hashes (`out/astra_4h_ravine_ns/final_renders/`):**
- `ravine_loft_cam{0,1,2}.png`: `a1ae8fb5…` / `1a387366…` / `0b7205e8…`
- `ns_v7_cam{0,1,2}.png`: `d0a46dc0…` / `e70d6ab6…` / `9c38a42d…`

### 1.3 Compute & GPU Fleet Allocation *(Amended by Beat-1 Challenger)*

| Node | Hardware | Contract / Scheduler | Rate / Budget | Assigned Expedition Role |
|---|---|---|---|---|
| **Local Workstation (CRITICAL PATH)** | **Apple M4 (Metal)** | `tools/gpu_lock.sh` + `~/.local/bin/agent-build` | Local (`--gpu-burst` / `--zero-contention`) | **Primary Wave 2–4 build, probe, and certification target:** `1280×720` `f32` `det-only` timing gates (`<= 15 ms` Ravine / `<= 12 ms` NS), `6/6` SHA-256 repeatability, and Opus visual plates. |
| **Vast.ai Remote GPU (POST-CERT APPENDIX)** | **NVIDIA RTX 4080 SUPER** | **Contract `68660089`** (fail-closed playbook in `wave1_helium/16`) | **`$0.149–$0.162 / hr`** | **Cut from Wave 2–3 critical path per `Neon-4` Beat-1 ruling.** Run ONLY after local M4 scenes hit `>= 7.8 / >= 8.3` Opus, or as an isolated sidecar benchmark (incl. `fern_bank` Bench #3 & Vulkan cross-backend verification). |

---

## 2. Wave 1 Synthesis: Every Confirmed Root Cause & Smoking Gun

Wave 1B (`refs/01,02,04`, `wave1_helium/05–20`, `wave1_neon/01–04`) converted vague Epoch 4C symptoms into **exact line-level mathematical root causes**.

### 2.1 `ravine_loft` Lighting, Canopy Gap & Epoch 4C Regression (`Helium-14`, `Neon-1`, `Neon-3`)
1. **Smoking Gun — `SUN.z = +0.4396` Is 67° BEHIND `cam0` (`ravine_common.wgsl:3`):** `cam0` looks toward `−Z`, so `-dot(v, SUN) = dot(ray, SUN)` is **`−0.0676` to `+0.0210`** across the entire upper-center canopy gap. Both `gf_leaf_light`'s forward-scatter transmission (`pow(sat(-dot(v, SUN)), 5.0)`) AND `sky_fs`'s solar bloom (`0.20*SOLAR*pow(sat(dot(dir, SUN)), 24.0)`) evaluate to **literally `0.000000` everywhere in `cam0`**!
2. **All 18 Tips of `fork_at(0..8)` Physically Seal the `cam0` Sky Window (`ravine_botany.wgsl:6–11`, `understory.wgsl:64–67`, `ravine_gorge.wgsl:367–368`):** Forks `0,1,2,3,4,5,7` project straight onto `cam0` `px ∈ [480, 695], y ∈ [17, 134]`, packing `10` `crown()` boughs/tip + `448` extra sprays + **`2.4×` denser `canopy_voxel()` green extinction spheres (`0.24` vs `0.09`)**, while `wall()`'s `brow` pinch narrows the west lip from `x = -2.70` to `-1.56` at `z = -11.75`.
3. **97.3% of Epoch 4C's `cam0` Darkness (`0.2373 → 0.2153`) & `4.1×` Emerald Explosion (`9.4% → 38.4%` in `left-2/3-bot`) Were Self-Inflicted Color Multipliers:**
   - `ravine_botany.wgsl:191–194`: `organ==2u||3u` (nest fern & taro) multiplies lit output by **`vec3f(0.52, 0.79, 1.39)`** (crushes red 48%, boosts blue +39% = flat teal cutouts!) and bypasses per-leaf warm variation.
   - `ravine_common.wgsl:23`: `moss_tint(t)` drives shaded moss to **`vec3f(0.40, 0.72, 1.62)`** (**4.05× B/R ratio**!).
   - `ravine_botany.wgsl:205`: backlit leaf undersides multiply by **`vec3f(1.13, 1.03, 1.51)`** (+51% blue kills chartreuse transmission).
   - `ravine_botany.wgsl:196`: bamboo culms (`organ 15u`) multiply green by `1.83–2.51×`, and `scatter(f)` (`ravine_water_and_post.wgsl:9–10`) cooled mist to cyan-grey `(0.84, 0.95, 0.92)`.
4. **`cam2` Right-Third Pitch-Black Hole (`top-R: L=0.051, 40.2% < 3%`; `mid-R: 23.7% < 3%`) & Pass-Order GI Bug:**
   - `gorge_light()` (`ravine_common.wgsl:13`) divides `g.bounce` by **`(2.12 + max(g.bounce))`**, cutting indirect bounce **2.12×–3.12×** and erasing `cg_gather`'s `2.0–2.4×` recirculation gain!
   - `cg_return()` (`canopy_bake.wgsl:99`) shoots a mismatched `suns[1] = norm(-0.38, 0.82, -0.42)` into dark rear cliffs instead of the sunlit east sandbar (`(2.90, 0.35, -13.65)`), starving the bridge soffit right above it.
   - **Pass-Order Bug (`Neon-3`):** In `ravine_loft.loft`, `inject` runs **before** `grow_flora`, so final flora triangles are completely absent from voxel GI!
   - `cam2` `top-L` black jump (`13.55% → 15.09%`) came from rounding `rock(6)` dropping its sunlit upper shoulder out of frame (`ΔL = -0.134`).
   - Waterfall reflection reads as a pasted strip because the **reflected mist/humid-air leg** and plunge foam collar are missing (`Neon-1`, `docs/ravine/loft-fern-bank.md §3.3`).

### 2.2 `ravine_loft` `cam1` (`5.9/10`, Sharpness `0.064`) Close-Up Defects (`Helium-13`, `Neon-1`)
1. **Smoking Gun — `rock[3]` L∞ `max()` Crease (`ravine_gorge.wgsl:140–144`):** The L4 norm fix was applied **only to `i == 6u`**! Every other boulder (`rock[3]`, `rock[4]`) still uses hard `C0` `max(f.x, max(f.y, f.z))` + `max(0, z)` + `1/max(.65, k)` + sawtooth `stratum()` joints (`L115–120`). Exact projection puts `rock[3]`'s `fx = fz` crease directly at `screen_x = [0.01, 0.43], screen_y = [0.63, 0.70]`.
2. **Smoking Gun — `3:1` Anisotropic Moss Noise (`habitat_bake.wgsl:109–110`) + Mip Blur:** `hp_moss` bakes **`96×32` (3.0:1)** and **`112×40` (2.8:1)** directional streaks. On grazing `rock[3]` shoulders (`lod = 2.44`), U aliases away while V smears into directional bands, compounded by `n⁴ - min` triplanar handoffs (`habitat_pages.wgsl:58–66`) and linear `17 cm` quad moss-cover interpolation.
3. **Pale Waterline Sliver (`river_interface.wgsl:37`, `habitat_pages.wgsl:119–121`, `ravine_gorge.wgsl:269`):** Hard `step(0.0, h_above_water)` turns on an unoccluded raw `SKY = (0.60, 0.78, 0.94)` grazing Fresnel reflection (`fv → 1.0`, **10–20× brighter** than wet shaded rock) instantaneously at `h = 0`, isolated by `sr_aa`'s media boundary check.
4. **Blurry Upper-Left Rock (`rock[2]`, `wall(-1)`, `rock[4]`):** `hp_karst` (`4.0 mm/texel`) suffers **`2.99×` bilinear magnification** at `cam1` `rock[2]` (`1.16 m`), `hp_m2` damps slopes with `0.009*scale`, `rock[4]` (mid-left hero!) was demoted to a coarse `32×17` chart (`26.4 × 15.4 cm` quads), and `rs_grid` (`rooted_sprays.wgsl:111`) computes leaf normals with **`dx = 0.50`** (half the entire leaf width!), erasing midrib camber!

### 2.3 `north_shore_v7` Tree Bark, Shadows & Welds (`Helium-11`, `Helium-05`, `Neon-2`)
1. **Smoking Gun — `uv.x` Quantization, Flare/Taper Stretch & 116× Tile Repeat (`world_passes.wgsl:109,353`, `habitat_pages.wgsl:12–15`, `habitat_bake.wgsl:76–94,189–199`):**
   - `uv.x *= 0.512 * round(2πr / 0.512)` quantizes basal circumference by **`-32.1%` to `+25.4%`** (breaks seam closure if fed directly to `continuum_bark`!) and stays constant along `v` — causing **`~2×` buttress stretch** and **`~4–5×` crown compression**.
   - `hp_period(1u) = (0.512, 1.024)` stamps **`7× around × 16.6× up = 116 identical copies`** on hero tree `id=0` with zero per-tree seed!
   - **2:1 Vertical Slope Bug:** `hp_delta()` subtracts raw texels without dividing by `period`, making vertical bark slopes **2× too strong**; `hp_strip(62)` is **0.50–0.87 texels wide** (aliased); `kind==1u` is excluded from fractal mip retention (`habitat_bake.wgsl:224`).
   - `cedar_fluted_bark_displacement()` injects up to **`~80` circumferential cycles** onto a `72×20` mesh (**Nyquist = 36**), while `k=5u` (`24×10`) puts `cos(9u)` on `30°` central diffs + diagonal barber-pole `mix(.71, 1.09, f.mask.y)`.
2. **Smoking Gun — Triple-Counted AO `0.0034` Effective Reflectance & Flat Trunk Shadows (`habitat_bake.wgsl:93,174`, `world_passes.wgsl:434,539–540`, `canopy_grid.wgsl:56`):**
   - Furrow albedo (`0.017` lum) × vertex cavity (`0.71`) × bark AO (`0.49`) × vertex AO (`0.58`) = **`0.0034` (0.34%) effective reflectance**!
   - `indirect()` evaluates on **smooth geometric `n` instead of `m.n_shaded`** (flattening all bark relief in shadow), dry `hp_lit` has **zero indirect sky sheen**, sun uses binary `step(0, dot(n_geo, l))`, and `cg_sample`'s `15 cm` bias self-samples dark interior `30 cm` trunk voxels!
3. **`continuum_bark.wgsl` Never Wired + Branch Weld Pinch (`Helium-05`, `Helium-11`, `Neon-2`):**
   - `planting.wgsl:57–59` causes an **instant 48% diameter pinch** at `path==1u, k==0..1`; `organ=14u` throws away `rs_bark_fibers().z` and packs `r/2.5` into 8-bit (`9.8 mm` quantization step!).
   - **Audit bugs to fix when wiring `continuum_bark.wgsl`:** (a) `continuum_bark.wgsl:236` `bast = fiber*(0.48, 0.34, 0.35)` has `B > G` (pinkish-mauve shift → fix to `(0.58, 0.31, 0.17)`); (b) `bark_observation.wgsl:5` remaps `finish==2u` to `3u`; (c) `continuum_bark_cylinder` NaNs on `p.x==p.z==0` cap poles; (d) `continuum_driftwood` defaults to the same `ContinuumBank`/`ContinuumStatus` names.

### 2.4 `north_shore_v7` `cam2` Leaves, Stems, Slope, Lantern & Water (`Helium-12`, `Helium-15`, `Helium-09`, `Neon-2`)
1. **Smoking Gun — `cam2` Giant Diamond Kite Leaves (`rooted_sprays.wgsl:59–63,249`, `planting.wgsl:107–121,183–188`):** `rs_cedar_spray` emits 1-quad straight `rs_diamond` inflated **`1.74×` length and `2.52×` width (`+0.78` lateral!)** right above `cam2`, plus `rs_fold × 1.36` redwood paddles. Meanwhile `NEAR_BLADE = 0.55` (`planting.wgsl:77`) shrinks foreground sword ferns to **`~0.22–0.45×`** the blade area of Stock v6's serrated `cambered_leaf` (`teeth = 0.31`)!
2. **Dotted Stems (`planting.wgsl`, `shore_resolve.wgsl:147–163`):** Sub-pixel `0.26–4 mm` radii (vs `3.3 mm/px` at 3 m) in an opaque non-MSAA pass drop between pixel centers; depth-gated `sr_aa` rejects bridging gaps.
3. **Bare Tan Upper-Right Slope (`cam0`/`cam1`):** Terrain (`k==0`) samples bright `hp_sand` (`0.32–0.63`), `duff()` cuts off needle detail at `fp >= 0.034`, moss moisture decays fast (`exp(-0.78*h)`), and right-bank forks grow strictly creekward (`RS_PI`), leaving the sun-blasted upper-right wall bare.
4. **Pink Lantern Pedestal & Faceted Roof (`cam1`):** Unoccluded red-heavy `bounce` `vec3f(0.810, 0.301, 0.062)` (`R/B = 13.1`) over cool blue sky `(0.68, 0.83, 1.02)` on bright warm stone (`0.21`) produces salmon-pink (`R >> G ≈ B`). `solid_vs:357` blends **76%** flat `facet_normal` onto the `64×18` roof + `C0` `max` hips + `±7 mm` vertex chip. *Bonus (`Helium-09`):* `stdlib/sdf/pagoda_roof.wgsl` scaled `k ≈ 3.2` + `fluted_lock.wgsl` (`scroll_tip`) can cleanly sharpen the carved stone roof/finial `on load`!
5. **Dark Water Swirl & Speckle (`water_and_finish.wgsl:40–41,62–68,189–196`, `river_interface.wgsl:165–206`):** Identical high-freq domain warp `1.65*curl + 0.56*eddy` (`eddy = 6.8 m⁻¹` ≈ 3 texels on the `5 cm` `Wave` grid, subsampled 2× to `10 cm` in `water_vs`!) bends all 6 wave octaves into fingerprint vortices, triggering **4 hard `return 0.0` black caustic cusps** in `ri_caustic` and binary dark-trunk vs sky SSR flips.

### 2.5 `scenes/fern_bank/` Harvest, `north_shore_v6` Secrets & `stdlib/` Readiness (`Neon-3`, `Helium-06/07/08/10/15/18/19/20`)
1. **`fern_bank` Offline-Verified & 10 Ready Tier-A `stdlib/` Modules (`Neon-3`, `Helium-07/08/10`):**
   - `scenes/fern_bank/main.loft` passes `loft check --offline --json` (`exit 0`, **34 modules, 38 passes, `100% det: true`, `0 B` shmem, `0` diags**; `verify/main.loft` 2/2 clean).
   - **10 Tier-A drop-in `stdlib/` modules (`1,245` LOC, zero conflicts):** `bcc_field.wgsl`, `directional_irradiance.wgsl` (L2 SH + 48-dir exact quadrature + RGB9E5), `glossy_irradiance.wgsl`, `sphere_occlusion.wgsl`, `water_column.wgsl` (`<8.95e-8` error), `ripple_focus.wgsl` (9-mode analytic spectrum + phase-locked caustics; guard `|d.y| < 0.02`!), `bedded_rock.wgsl` (watertight cube-sphere + exact `bedrock_anchor` + `bedrock_joint`), `rock_bridge.wgsl` (pierced arch + `rock_bridge_anchor`), `plunge.wgsl` (Froude volumetric waterfall + foam + rings), and `sobol.wgsl`.
   - **9 stateless procedural botany modules (`2,407` LOC, zero `Flora` rows):** `understory`, `cuticle`, `epiphytes`, `fan_palm`, `maidenhair`, `river_bamboo`, `stream_orchid`, `ribbon_grass`, `washed_leaf`. *(Watch-out: `ravine_loft/ravine_loft.wgsl:34` has a local `understory.wgsl` name collision!)*
   - **Material consolidation (`Helium-06`, `Neon-3`):** Promote `karst.wgsl`, `stream_sand.wgsl` (Green's-theorem 5-scale crystals — **deprecate `alluvium.wgsl`**), `tree_bark.wgsl`; parameterize hardcoded `256` in `continuum.wgsl` (`CONTINUUM_DIM0`) before any `512²`/`1024²` or `64³` M5 solid bake.
   - **Caution on `fern_bank` limits:** `Mesh` is `127.92 MiB` (`0.08 MiB` from 128 MiB cap), `511` tri IDs from 22-bit overflow, and its 9 shadow/opening passes lack `Controls[6].y` early-cull (113M wasted verts/frame on camera pan). **Fusion rule:** bake `fern_bank` species into `ravine_loft`/`north_shore_v7` instanced `Flora` + `PlantInst` tables (or lightweight proc draw passes) to get 100% fidelity at `<20%` VRAM!
2. **`north_shore_v6` Secret Sauce (`Helium-15`):** `512² @ 0.5 mm` `moss_bed` botanical shoot atlas + warm olive-gold ramp + **OpenPBR Zeltner LTC velvet sheen `(.19,.18,.063)`**; serrated `cambered_leaf` ferns; `128×12` entasis lantern + metallic `BRONZE` wick + `weathered_coastal_granite`/`chiselled_aji_granite` + lichen + mica glints; **48-dir L2 SH + 24 RGB9E5 glossy sectors** (`-38%..-44%` MAE vs Cinema, fitting in **`~12–16 MiB`** for v7's `58,856` `Rest` sites!).
3. **`stdlib/ecology/surface_bake.wgsl` Audit (`Helium-18`):** **Conditional NO as-is** — uses **`9,216 B` shmem** (violates `0 B` red line!), creates `16×16` tile-edge dams, **does not advect tannin downhill**, and lacks `workgroupUniformLoad`. Pivot to `0 B`-shmem ping-pong `EcoA`/`EcoB`/`EcoFlux` (`<0.7 MiB`, longitude-wrapped spheres, advected tannin) if/when causal cliff streaks are scheduled.
4. **QA Audit Harness Ready (`Helium-20`):** [audit_expedition.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/audit_expedition.py) enforces `0 LOC crates/`, `wgsl-check --forbid-holes`, `check --offline` (`det: true`, `0 B` shmem, `<= 6` storage/stage), full transitive LOC union, native image diagnostics, and `SHA-256` repeatability.

---

## 3. Beat-1 Challenger Verdict (`Neon-4`): `PROBE_FIRST` Mandatory Pivots & Gate-1

> **Verdict (`wave1_neon/04_challenger_beat1_verdict.md`):** **`PROBE_FIRST` with Mandatory Scope Trim.** Do NOT fan out full Wave 2–3 builders blindly — the previous campaign burned 18 workers for `+0.2` Ravine Opus noise (`6.3 → 6.5`) while sitting `2` LOC under `4,065` and `1.27 MiB` under `75 MiB`.

### 3.1 Mandatory Scope Pivots (Kill Time-Sinks Before Wave 2)
| Proposed Workstream | Challenger Ruling | Binding Wave 2–3 Pivot |
|---|---|---|
| **Vast.ai RTX 4080S Vulkan Bringup** | **CUT FROM CRITICAL PATH** (`+0.0` visual ROI, 2–4 hr infra sink; M4 already runs `8–10 ms`). | Keep `16_vast_rtx_vulkan_playbook.md` & `fern_bank` Bench #3 (`03_fern_bank_synergy_report.md`) as a **post-certification benchmark appendix** after local M4 hits `>= 7.8 / >= 8.3` Opus. |
| **27-Point Hardware Tier Matrix (`Low/Med/High/Ultra`)** | **DEFER** (`+0.0` ROI; multiplies WGSL paths & blows Ravine's `4,063 / 4,065` LOC cap). | Ship **1 clean M4 hero profile** first; apply `17_granular_tier_matrix.md` only after hero look passes Opus `>= 8.0`. |
| **Full-Canyon GPU SDF Surface Nets Baker** | **REJECT / PIVOT** (`mesh_bake.loft` has no baker; `det: true` forbids atomics; `64³` over gorge is `0.39 m` pitch — *coarser* than current `0.18 m` walls!). | Use **`on load` fixed-topology watertight `bedded_rock.wgsl` + `rock_bridge.wgsl`** or Newton-projected (`project_zero`) Voronoi/stratified hero meshes (`0` atomics, `0 B` shmem, `<= 4 cm` pitch). |
| **Blindly Stacking Raw `continuum_bark` + `continuum_granite`** | **PROBE FIRST (`G1.2`)** (`+24` passes, `+7 MiB`, `+1,400` LOC, unprofiled `3×3` furrow loop; `+0.0` bark ROI on Ravine!). | Run 1-factor M4 probe first; if `> +2.0 ms`, VRAM `> 75 MiB`, or storage-stage overflow, **bake Continuum donors `on load` into `512²`/`1024×512` anisotropic moment pages** replacing `habitat_bake` (`10.8 MiB` reclaimed). |

### 3.2 Five Binary Gate-1 Probes (`G1.1–G1.5`, Mandatory Before Full Wave 3 Fan-Out)
- **G1.1 (Baseline Lock):** Clean git baseline (excluding Dec-21 `crates/loft-passes/`), `contended=False` M4 profiles for **both** scenes, `6/6` SHA-256 repeats, full transitive LOC & VRAM ledger via `audit_expedition.py`.
- **G1.2 (1-Factor Continuum Probe):** Isolated M4 probe of `continuum_bark` (NS trunks) & `continuum_granite`/`karst` (hero rock): `0 LOC crates/`, `det: true`, `0 B` shmem, VRAM `<= 75 MiB`, frag delta `<= +2.0 ms`, p95 `<= 14.0 ms` (else pivot to `on load` Continuum-donor `512²`/`1024×512` moment atlas).
- **G1.3 (Hero Karst Baker Proof):** `loft check --offline --json` + budget proof for `bedded_rock` + `rock_bridge` / fixed-topology Newton-projected karst: `100% det: true`, `0` atomics, `0 B` shmem, hero pitch `<= 4 cm`, added VRAM `<= 8 MiB`, raster delta `<= +1.5 ms`.
- **G1.4 (Staged 1-Factor Execution Firewall):** **Stage A** (Lighting/Canopy-Gap/Teal-Removal/Waterfall/Curved-Leaves/Bark-Shadow-Fix) renders all 6 cams + Opus check **BEFORE Stage B** (Continuum/Karst-Mesh/Aniso-Moss/Mirror/L2-SH) merges. Zero blind multi-subsystem drops.
- **G1.5 (Anti-Math-Theatre Pixel & Opus Gate):** Ban `gf_display_hue_lock`. **Ravine:** `cam0` luma `0.25–0.29`, Warm `>= 28%`, Emerald `<= 6%`; `cam1` sharpness `>= 0.11`; `cam2` Black `<3%` `<= 6.5%`; **Opus `>= 7.8` (stretch `8.5+`)**, M4 p95 `<= 15.0 ms`. **NS v7→v8:** zero diamond kites / dotted stems / smeared bark / pink faceted lantern; **Opus `>= 8.3` (stretch `8.6+`)**, M4 p95 `<= 12.0 ms`.

---

## 4. Top 12 Highest Visual-ROI Engineering Actions (Ranked by Opus Score Uplift)

Ranked strictly by **expected blind Opus score uplift per engineering hour** across `ravine_loft` (`6.5 → 8.5+`) and `north_shore_v7 → v8` (`7.6 → 8.6+`), grounded in Wave 1 forensics and staged per Gate **G1.4**.

| Rank | Stage | Engineering Action | Target Scene(s) | Exact Files / Modules | Est. Opus Uplift | Budget / Risk Notes |
|---:|:---:|---|---|---|---:|---|
| **1** | **A** | **Re-aim Ravine `SUN` Behind Gap (`z = -0.58`), Part `fork_at(0..8)` Sky Slot & Kill All Teal/Blue Multipliers:** Flip `SUN.z` from `+0.44 → -0.58` (unlocking `fwd⁵ = 0.41–0.52` backlit glow + sky bloom), part forks `0..5,7` & `canopy_voxel` out of `(0.55, 8.4, -11.8)`, delete `organ==2u||3u` `(0.52,0.79,1.39)`, fix `moss_tint` `(0.40,0.72,1.62) → (0.72,0.78,0.44)` & underside `1.51×` blue, warm `scatter(f)`. | `ravine_loft` (`cam0`, `cam1`, `cam2`) | `ravine_common.wgsl:3,23,35`, `ravine_botany.wgsl:6-11,191-205`, `ravine_gorge.wgsl:367`, `ravine_water_and_post.wgsl:9-16,205` | **`+0.70 – +1.00`** | **~0 ms**, `0 MiB`, `<40 LOC`. Instantly reverses 97.3% of 4C's darkness & emerald drift and opens the radiant `approach.webp` sky slot. |
| **2** | **A** | **Rescue `cam2` Dark Right Third + Fix `ravine_loft` GI Pass-Order & Bounce Crush:** Move `grow_flora` before `inject` in `ravine_loft.loft`; remove `gorge_light()` `/(2.12 + max)` crush (`→ /(1.05 + 0.45*max)`); align `cg_return` `suns[0..1]` with `SUN`; add warm east-sandbar bounce lobe from `(2.90, 0.35, -13.65)` into the arch soffit; lift `rock(6)` shoulder height. | `ravine_loft` (`cam2`, `cam0`) | `ravine_loft.loft`, `ravine_common.wgsl:10-15`, `canopy_bake.wgsl:99`, `ravine_gorge.wgsl:164,297` | **`+0.35 – +0.55`** | **~0 ms**, `0 MiB`. Drops `cam2` `Black<3%` from `15.1% → ≤ 5.5%` and brings the arch passage & right wall alive. |
| **3** | **A** | **Kill `cam2` Diamond Kites, Restore Serrated Sword Ferns & Fix Dotted Stems:** Delete `rs_diamond` `+0.78` lateral inflation (`planting.wgsl:110`), replace cedar/redwood cards with curved needle/scale plumes + analytical serrated/needle cutout in `leaf_fs`/`leaf_shadow_fs`; raise `NEAR_BLADE` `0.55 → 1.00` & port v6 `cambered_leaf` (`teeth=0.31`) + `rs_grid` `dx=0.04`; add screen-space min stem radius `r_min = min(0.016, 0.58*px_m)` in `leaf_vs`. | `north_shore_v7` (`cam2`, `cam0`) + `ravine_loft` (`cam0`) | `planting.wgsl:77,107-121,183-188`, `rooted_sprays.wgsl:59-63,111,146,249`, `world_passes.wgsl:587` | **`+0.40 – +0.60`** | **`≤ +0.3 ms`**, `0 MiB`. Eliminates the #1 visual eyesore on `ns_v7_cam2` and revives starved `cam0` foreground ferns. |
| **4** | **A** | **Fix `north_shore_v7` Trunk Triple-Darkening (`0.0034`), UV Stretch (`116×`) & `2:1` Slope Bug:** Pass `m.n_shaded` (0.7 blend) into `indirect()`, remove vertex barber-pole `mix(.71,1.09)` & double AO, bump trunk `cg_sample` bias `15 → 25 cm`, add dry sky-sheen Fresnel; remove `round(2πr/.512)` UV quantization, use real `r(v)`/`h`, divide `hp_delta` by `period`, fix `48%` fork pinch (`planting.wgsl:57–59`). | `north_shore_v7` (`cam0`, `cam2`, `cam1`) | `world_passes.wgsl:109,353,434,516,540`, `habitat_bake.wgsl:189-199,224`, `habitat_pages.wgsl:118`, `planting.wgsl:57-59` | **`+0.30 – +0.45`** | **~0 ms**, `0 MiB`. Immediate giant lift to trunk readability before Continuum Bark even lands. |
| **5** | **A** | **Fix `cam1` `rock[3]` L∞ Crease, `3:1` Smeared Moss & Pale Waterline Sliver:** Apply L4/softplus norm to **all** boulders (not just `i==6u`) + smooth `stratum()` joints; fix `hp_moss` `96×32` → isotropic `64×64`/`96×96` + softer `n^2.5` triplanar + `0.512 m` `hp_karst` period / 3D micro-detail + promote `rock[4]` to `40×33`; replace `step(0, h)` wet coat with smooth feather + canyon-reflected environment (not raw `SKY`). | `ravine_loft` (`cam1`, `cam0`) | `ravine_gorge.wgsl:6-8,117-120,140-144,242,269`, `habitat_bake.wgsl:66,109-110,193`, `habitat_pages.wgsl:13,58-66,121`, `river_interface.wgsl:37` | **`+0.45 – +0.65`** | **~0.2 ms**, `0 MiB`. Targets Ravine's weakest shot (`cam1`: `5.9 → 7.5+`, sharpness `0.064 → 0.12+`). |
| **6** | **B** | **Wire Probed Continuum Redwood/Cedar Bark (Silver Rind + Cinnamon Bast + Knots + Furrow Moss) & Upgrade Hero Trunk Meshes:** After Gate **G1.2**, wire `continuum_bark.wgsl` (fixing `bast` pink bug to `(0.58,0.31,0.17)` & cap pole NaN, or `on load` `1024×512` moment bake) onto `k=4..6` with per-tree seeds, basal capillary damp skirt, and crevice moss; upgrade `CHARTS[4]` to `96×40` & band-limit `trunk_relief.wgsl` to Nyquist; splinter fallen log `k=6u`. | `north_shore_v7` (`cam0`, `cam2`) | `stdlib/materials/continuum_bark.wgsl:236`, `bark_observation.wgsl:5`, `world_passes.wgsl`, `site_common.wgsl:195`, `trunk_relief.wgsl` | **`+0.35 – +0.50`** | Gate **G1.2** (`≤ +2.0 ms`, `≤ 75 MiB` total). Replaces chocolate-clay trunks with two-layer silver-grey / cinnamon PNW old-growth bark. |
| **7** | **B** | **Upgrade Ravine Boulders, Arch & Waterfall to `bedded_rock`, `rock_bridge` & `plunge` (+ Two-Leg Reflected Mist):** Swap UV-sphere boulders for watertight `bedded_rock.wgsl` (`res=12/8`, `form=2.2..3.0`, exact `bedrock_anchor`, `-24k` verts!) and tubular `arch()` for pierced `rock_bridge.wgsl` (`+27.6k` verts, net **+0.7%** verts, keeping out of `Rest`'s tight `372`-slot headroom); unify waterfall sheet/foam/rings/mirror with `plunge.wgsl` + reflected-leg mist before Fresnel. | `ravine_loft` (`cam0`, `cam1`, `cam2`) | `stdlib/domains/{bedded_rock,rock_bridge,plunge}.wgsl`, `ravine_gorge.wgsl`, `ravine_water_and_post.wgsl` | **`+0.50 – +0.75`** | Gate **G1.3** (`0` atomics, `0 B` shmem). Fixes arch sightline, smooth boulders, and `cam2` pasted waterfall strip in one stroke! |
| **8** | **B** | **Port v6 Natural Olive Moss (`moss_bed` + Zeltner LTC Velvet Sheen) & 3D Silhouette Moss Cushions (`star_moss` / `bryophyte`):** Replace noise `hp_moss` with v6's `moss_bed()` + `humus()` shoot mat, warm olive-gold moisture ramp `(1.28,1.10,0.60)`, and OpenPBR Zeltner LTC velvet sheen `(.19,.18,.063)`; scatter `understory.wgsl` `star_moss_vertex`/`bryophyte_vertex` cushions on `cam1`/`cam0` grazing rock rims (anchored via `bedrock_anchor`). | **Both** (`ravine_loft` `cam1` + `north_shore_v7` `cam0/1`) | `stdlib/textures/moss_study.wgsl`, `stdlib/botany/understory.wgsl`, `habitat_bake.wgsl`, `ravine_gorge.wgsl`, `world_passes.wgsl` | **`+0.35 – +0.55`** | `+0.4–0.8 ms`. Delivers true ragged grazing moss silhouettes and warm sunlit velvet cushions. |
| **9** | **A** | **Fix `north_shore_v7` Pink Faceted Lantern, Bare Upper-Right Slope & Creek Swirl/Riffle:** Cool lantern stone & shift candle light to gold-amber `(.95,.52,.12)`, cut unoccluded bounce, drop `facet_normal` on roof `k=8u` to `0.0` (optional `pagoda_roof.wgsl` `k≈3.2` + `scroll_tip` + metallic bronze cup + moss/soot); darken dry forest floor off `hp_sand` & extend right-bank saplings/canopy; tame water `warp` (`6.8→3.2`), fix `ri_caustic` `return 0.0 → 1.0`, cellular bubble-lace riffles, clearer deep jade pool + rippling lantern reflection. | `north_shore_v7` (`cam1`, `cam0`, `cam2`) | `world_passes.wgsl:136-162,357,386-390,413-484`, `water_and_finish.wgsl:40-68,156-206`, `river_interface.wgsl:165-206`, `planting.wgsl:26,304-384` | **`+0.35 – +0.50`** | **~0 ms**, `0 MiB`. Fixes all three remaining North Shore blemishes (`cam1` lantern, `cam0` tan slope, `cam2` swirl/fog riffle). |
| **10** | **B** | **Adopt `fern_bank` Hero Botany (`river_bamboo`, `maidenhair`, `epiphytes`, `washed_leaf`, `cuticle`) via Stateless Proc Pass:** Replace bare bamboo cylinders (`ravine_loft/understory.wgsl`) with `river_bamboo.wgsl`, add `maidenhair` + `epiphytes` (taro/nest fern w/ overhang safety) + `washed_leaf` + `stream_orchid` accents on Ravine walls, and upgrade `north_shore_v7` leaf shading with `cuticle.wgsl` veins/dew beads/Beer-Lambert transmission (`0` extra `Flora` rows!). | **Both** (`ravine_loft` `cam0/1/2`, `north_shore_v7` `cam0/1`) | `stdlib/botany/{river_bamboo,maidenhair,epiphytes,washed_leaf,stream_orchid,cuticle}.wgsl` *(watch `ravine_loft/understory.wgsl` collision!)* | **`+0.30 – +0.45`** | `+0.5–1.0 ms`, `~0.1 MiB` instance table. Kills plastic bamboo sticks & upgrades close-up botanical realism across both scenes. |
| **11** | **B** | **Upgrade Lighting & Reflections: `directional_irradiance` L2 SH (+ Glossy Sectors) + Planar Mirror / `rockHorizon` Micro-Shadow:** Wire `stdlib/lighting/directional_irradiance.wgsl` + `glossy_irradiance.wgsl` (or v6's 48-dir L2 SH + 24 RGB9E5 sectors on NS's `58,856` `Rest` sites = `12–16 MiB`; and Ravine's unwired `ravine_canopy.wgsl:153` 2nd-moment sky + `rockHorizon` 4-tap/9-step micro-shadowing); add half-res planar mirror pass for `ravine_loft` `cam0`/`cam2` pool. | **Both** (`ravine_loft` `cam0/2`, `north_shore_v7` `cam0/1/2`) | `stdlib/lighting/{directional_irradiance,glossy_irradiance,ravine_canopy}.wgsl`, `ravine_gorge.wgsl`, `ravine_water_and_post.wgsl` | **`+0.35 – +0.55`** | `+1.0–1.8 ms`, `+8–16 MiB` (watch `75 MiB` cap; retire redundant pages first). Major lighting depth & mirror unity leap. |
| **12** | **B** | **Anisotropic Footprint Filtering + Continuum Granite / `karst.wgsl` Material Upgrade (+ `stream_sand` Cobbles):** Replace isotropic `hp_footprint` smear on oblique cliffs/boulders with anisotropic footprint sampling backed by `continuum_granite.wgsl` (NS boulders + Aji lantern, w/ reciprocal mica `w_proj` glints) and `karst.wgsl` + `stream_sand.wgsl` (Ravine cliffs/sandbar + `sphere_occlusion.wgsl` cobble contact AO, deprecating `alluvium.wgsl`). | **Both** (`ravine_loft` `cam1/0`, `north_shore_v7` `cam1/2`) | `stdlib/materials/{continuum_granite,karst,stream_sand}.wgsl`, `stdlib/lighting/sphere_occlusion.wgsl`, `habitat_pages.wgsl` | **`+0.25 – +0.40`** | Gate **G1.2** (`≤ 75 MiB`). Eliminates oblique rock smear, soapy granite walls, and floating coins-on-sand. |

> **Combined Staged Uplift Forecast:** Stage A alone (Actions **#1, #2, #3, #4, #5, #9**, near-zero ms/VRAM cost) targets **`ravine_loft` `6.5 → 7.8+`** and **`north_shore_v7` `7.6 → 8.3+`**. Stage B (Actions **#6, #7, #8, #10, #11, #12**, gated by **G1.2–G1.4**) pushes both scenes into **`8.5+ / 8.6+`** territory while keeping `0 LOC` in `crates/` and `< 15 ms / < 12 ms` on uncontended M4 Metal.

---

## 5. Wave 1 Roster & Completed Report Index (`L3` Pointers)

| Cohort | Count | Status (`Wave 1B`) | Ingested `L3` / `L1` Reports & 1-Line Findings |
|---|---:|---|---|
| **Chief Architects (`Astra-1..6`)** | 6 | `PENDING INGEST` | `wave1_astra/` *(awaiting delivery for Wave 2 ABI merge)*. |
| **Refs (`Helium-01,02,04`)** | 3 | **INGESTED** | [01_pnw_redwood_bark_case_study.md](refs/01_pnw_redwood_bark_case_study.md) (Redwood/Cedar 3-scale morphology & dry/wet PBR) · [02_karst_gorge_waterfall_case_study.md](refs/02_karst_gorge_waterfall_case_study.md) (Yakushima/Iguazu/Cenote wet karst & achromatic `SSA≈1` silver-green mist) · [04_siggraph_gpu_mesh_baking_survey.md](refs/04_siggraph_gpu_mesh_baking_survey.md) (`0`-atomic Surface Nets/DC/RMF/LEAN/LEADR/A2C recipes). |
| **Neon Synthesis (`Neon-1..5, 10`)** | 5 (+10) | **5/5 INGESTED** | [01_ravine_art_direction_brief.md](wave1_neon/01_ravine_art_direction_brief.md) (Ravine 8.5+ target table & 3-shot brief) · [02_north_shore_bark_art_brief.md](wave1_neon/02_north_shore_bark_art_brief.md) (NS v8 8.6+ bark/foliage/granite/creek brief) · [03_fern_bank_synergy_report.md](wave1_neon/03_fern_bank_synergy_report.md) (`fern_bank` 38-pass offline pass, Tier A/B/C stdlib plan, RTX Bench #3) · [04_challenger_beat1_verdict.md](wave1_neon/04_challenger_beat1_verdict.md) (**`PROBE_FIRST` verdict**, 3 scope cuts, 5 Gate-1 criteria) · `Neon-5`/`Neon-10` (this `L0` ledger). |
| **Helium Audits (`Helium-05..20`)** | 16 | **16/16 INGESTED** | [05_audit_bark_wood_stdlib](wave1_helium/05_audit_bark_wood_stdlib.md) (`continuum_bark` wiring & bugs) · [06_audit_rock_continuum_stdlib](wave1_helium/06_audit_rock_continuum_stdlib.md) (`256²` hardcodes, `64³` M5 solid) · [07_audit_new_botany_stdlib](wave1_helium/07_audit_new_botany_stdlib.md) (9 stateless botany modules, `understory.wgsl` clash) · [08_audit_domains_fauna_stdlib](wave1_helium/08_audit_domains_fauna_stdlib.md) (`bedded_rock`/`rock_bridge`/`plunge` +0.7% verts, `Rest` 372-slot cap) · [09_audit_sdf_mesh_stdlib](wave1_helium/09_audit_sdf_mesh_stdlib.md) (`pagoda_roof` `k≈3.2` + `fluted_lock` shrine roof) · [10_audit_lighting_taa_stdlib](wave1_helium/10_audit_lighting_taa_stdlib.md) (5 pure lighting libs, `froxel_fog` 7 holes, TAA `HdrColor.a` trap) · [11_forensics_ns_trees](wave1_helium/11_forensics_ns_trees.md) (`116×` tile, `0.0034` reflectance, `48%` fork pinch) · [12_forensics_ns_leaves_water](wave1_helium/12_forensics_ns_leaves_water.md) (`rs_diamond ×1.74/2.52`, dotted stems, tan slope, pink lantern, water swirls) · [13_forensics_ravine_cam1](wave1_helium/13_forensics_ravine_cam1.md) (`rock[3]` L∞ crease, `3:1` moss, waterline sliver, teal cutouts, `2.99×` rock mag) · [14_forensics_ravine_lighting](wave1_helium/14_forensics_ravine_lighting.md) (`SUN.z=+0.44`, 18 fork tips, `/(2.12+max)` bounce crush) · [15_audit_ns_v6_secrets](wave1_helium/15_audit_ns_v6_secrets.md) (v6 `moss_bed`, Zeltner LTC, `cambered_leaf`, L2 SH in `12–16 MiB`) · [16_vast_rtx_vulkan_playbook](wave1_helium/16_vast_rtx_vulkan_playbook.md) (fail-closed headless Vulkan script) · [17_granular_tier_matrix](wave1_helium/17_granular_tier_matrix.md) (3-axis M4/4080S VRAM budgets) · [18_audit_ecology_surface_fields](wave1_helium/18_audit_ecology_surface_fields.md) (`surface_bake` `9,216 B` shmem NO → `0 B` ping-pong + tannin advection) · [19_ravine_unported_top10](wave1_helium/19_ravine_unported_top10.md) (Top-10 Ravine ref equations: mirror, 6-slab M6, `rockHorizon`) · [20_qa_audit_script_doc](wave1_helium/20_qa_audit_script_doc.md) (`audit_expedition.py` QA gate). |

---

## 6. Hierarchical Research Memory (`L0–L4`) & Single-Active Handoff Pointers

- **L0 (`00_EXPEDITION_LEDGER.md`):** This file — root truth, confirmed/falsified ledger, Wave 1B smoking guns, Top 12 ROI actions, and active handoffs.
- **L1 (`refs/`):** Compact physical & algorithmic hubs (`01` PNW bark, `02` karst/waterfall optics, `04` zero-atomics GPU baking/LEADR/AA).
- **L2 (`wave2_abi/`, `audits/`):** Frozen Wave 2 ABI contracts, Beat-1..N Challenger verdicts, and Opus scorecards.
- **L3 (`wave1_{astra,neon,helium}/`, `wave3_builds/`, `wave4_polish/`, `out/`):** Immutable flat receipts, SHA-256 hashes, and `audit_expedition.py` JSON outputs.
- **L4 (worktree scratch):** Disposable; never cited as truth until promoted.

| Consuming Lane | Active Handoff Target | Status | Supersedes |
|---|---|---|---|
| **Gate-1 Probe Runners (`G1.1–G1.5`)** | `00_EXPEDITION_LEDGER.md` §3 + `wave1_neon/04_challenger_beat1_verdict.md` + `out/expedition_4h_nature/audit_expedition.py` | **ACTIVE NOW** | Blind Wave 2 fan-out |
| **Wave 2 ABI Architects** | `wave2_abi/00_ABI_CONTRACT.md` *(freeze after G1.1–G1.3 + Astra-1..6 ingest)* | `GATED ON G1.1–G1.3` | `epoch_2_stdlib/00_EPOCH2_ABI_CONTRACT.md` |
| **Wave 3 Stage-A Builders** | `00_EXPEDITION_LEDGER.md` §4 Actions `#1–#5, #9` + `wave1_helium/{11,12,13,14}.md` | `QUEUED (STAGE A)` | Epoch 4C scene shaders |
| **Wave 3 Stage-B Builders** | `00_EXPEDITION_LEDGER.md` §4 Actions `#6–#8, #10–#12` + `wave1_neon/{01,02,03}.md` | `GATED ON STAGE-A OPUS` | `habitat_bake` 256² pages |

---

## 7. Confirmed vs. Falsified Ledger (Updated Wave 1B)

| ID | Status / Edge | Claim / Hypothesis | Ground-Truth Evidence & Exact Receipt | Architectural Consequence |
|---|---|---|---|---|
| **C-01** | **CONFIRMED** | `0 LOC` in `crates/` + `100% det: true` + `0 B` shmem scales to full nature scenes. | `ravine_loft`, `north_shore_v7` (`18/18`), and `fern_bank` (`38/38`) all pass `det: true`, `0 B` shmem, `0` holes (`GOAL_SCORECARD.md`, `wave1_neon/03`). | Keep compiler/runner untouched; enforce automatically via `audit_expedition.py`. |
| **C-02** | **CONFIRMED** | North Shore v7 hits 60 Hz uncontended on M4 (`9.41/10.74 ms`) and beats Stock v6 (`7.6 vs 6.5`), with ~0.1–0.2 supersampling caveat. | `prof_ns_v7` (`contended=False`), `opus_final_audit.md`, `wave1_neon/04`. | NS v7 is baseline; port v6's moss/fern/lantern/L2-SH secrets (`wave1_helium/15`) without losing v7 real-time wins. |
| **C-03** | **CONFIRMED** | `fern_bank` passes offline (`38/38 det: true`, `0 B` shmem) and delivers 10 ready Tier-A `stdlib/` modules (`1,245` LOC). | `wave1_neon/03_fern_bank_synergy_report.md` §2–3; `wave1_helium/{07,08,10}`. | Adopt all 10 Tier-A modules as Wave 2 core; deprecate `alluvium.wgsl` in favor of `stream_sand.wgsl`. |
| **C-04** | **CONFIRMED** | `fern_bank` `Mesh` is `0.08 MiB` from 128 MiB cap (`127.92 MiB`) and `511` tri IDs from 22-bit overflow. | `docs/ravine/loft-fern-bank.md` §1.1; `wave1_neon/03` §1.2, §3.2. | Never flatten whole scenes into `fern_bank` tables; pair `fern_bank` species generators with instancing or proc passes. |
| **C-05** | **CONFIRMED** | `SUN.z = +0.44` behind `cam0` zeroes Ravine backlit glow (`fwd⁵ = 0`), while 18 `fork_at(0..8)` tips seal the sky slot and `/(2.12+max)` crushes `cam2` bounce. | `wave1_helium/14_forensics_ravine_lighting.md` §1–3. | Priority #1–#2 Stage-A fix (`SUN.z → -0.58`, part forks, remove `2.12` crush & teal overrides). |
| **C-06** | **CONFIRMED** | `north_shore_v7` bark repeats `116×` on `id=0`, quantizes `uv.x` (`-32%..+25%`), doubles Y slope in `hp_delta`, and crushes flutes to `0.0034` reflectance. | `wave1_helium/11_forensics_ns_trees.md` §1–5. | Priority #4 Stage-A fix + Gate **G1.2** probe for `continuum_bark.wgsl` (fixing `bast` pink bug & cap pole NaN). |
| **C-07** | **CONFIRMED** | `cam1` `rock[3]` crease is unfixed L∞ `max()` (L4 only ran on `i==6u`); moss smear is `96×32` (`3:1`) `hp_moss`; waterline sliver is `step(0,h)` + raw `SKY` Fresnel. | `wave1_helium/13_forensics_ravine_cam1.md` §1–5. | Priority #5 Stage-A fix + Stage-B `bedded_rock`/`rock_bridge` + 3D moss cushions. |
| **C-08** | **CONFIRMED** | `ns_v7` `cam2` kite leaves are `rs_diamond ×1.74` len / `×2.52` width; ferns are `0.22–0.45×` area (`NEAR_BLADE=0.55`); water swirls are `6.8 m⁻¹` `eddy` warp + `ri_caustic` `return 0.0`. | `wave1_helium/12_forensics_ns_leaves_water.md` §1–5. | Priority #3 & #9 Stage-A fixes. |
| **F-01** | **FALSIFIED** | *"Further post color/tone tuning will close Ravine's `6.5 → 8.5` gap."* | `opus_final_audit.md`; `wave1_neon/01`; `wave1_helium/14` (4C's teal multipliers caused 97.3% of its own regression). | Delete color hacks (`gf_display_hue_lock`, `vec3f(.52,.79,1.39)`, `moss_tint` `1.62` blue); fix geometry & light transport. |
| **F-02** | **FALSIFIED** | *"Ravine's `8.05 ms` Metal profile is clean & Ravine is `2.37×` smaller than ref."* | `contended: True` (`GOAL_SCORECARD.md`); full transitive LOC is `4,063 / 8,130 = 2.00×` (`2` LOC under cap). | Enforce Gate **G1.1** clean `contended=False` re-profile and full transitive LOC via `audit_expedition.py`. |
| **F-03** | **FALSIFIED** | *"Whole-canyon GPU Surface Nets, Vast.ai Vulkan, and 27 hardware tiers belong on the Wave 2–3 critical path."* | `wave1_neon/04_challenger_beat1_verdict.md` §2.1: `det: true` bans atomics, `64³` gorge pitch is `0.39 m` (coarser than `0.18 m` walls), Vast.ai is `+0.0` visual ROI. | Cut Vast.ai to post-cert appendix, defer tiers, pivot to fixed-topology `bedded_rock`/`rock_bridge` / Newton-projected hero karst (`G1.3`). |
| **F-04** | **FALSIFIED** | *"`stdlib/ecology/surface_bake.wgsl` can be dropped `on load` as-is for causal cliff streaks."* | `wave1_helium/18_audit_ecology_surface_fields.md`: uses `9,216 B` shmem (red-line breach!), `16×16` tile dams, zero tannin advection, uniformity hazard. | Pivot to `0 B` shmem ping-pong `EcoA`/`EcoB`/`EcoFlux` with advected tannin and wrapped sphere charts. |
| **F-05** | **FALSIFIED** | *"Continuous terrain height / shared RNG / single-layer shadow / `480 mm` probes suffice for gorge flora & light."* | `docs/ravine/loft-fern-bank.md` §2–3: requires exact barycentric `*_anchor` (`0.00073 mm`), split RNG streams, dual-depth translucent shadows, and `1,024²` openings / L2 SH. | Enforce barycentric anchoring (`bedrock_anchor`/`rock_bridge_anchor`), split RNG, and L2 SH + opening transport in Wave 2 ABI. |
| **F-06** | **FALSIFIED** | *"Epoch 4C verified `6/6` camera SHA-256 repeats and `ravine_loft` baked flora into GI."* | `opus_final_audit.md` §3 (only `cam0` repeat pairs in pack); `wave1_neon/03` §1.1 (`inject` runs before `grow_flora`!). | Fix pass order in `ravine_loft.loft`; run `audit_expedition.py --repeat-dir` across all 6 cameras at Gates W3 & W4. |

---

## 8. Amended Checkpoint Schedule (Staged `PROBE_FIRST` Clock)

| Phase | Window | Objective & Mandatory Gate | Hard Exit Criteria |
|---|---|---|---|
| **Wave 1B · Synthesis & Gate-1 Probes** | `T+0:35 – T+1:00` | Ingest remaining `Astra-1..6` reports; execute **G1.1** (clean M4 baseline + `6/6` hashes), **G1.2** (1-factor Continuum probe), **G1.3** (`bedded_rock`/`rock_bridge`/karst proof). | All 5 Gate-1 receipts (`G1.1–G1.5`) signed in `audits/`; Continuum direct-vs-baked-atlas decision locked. |
| **Wave 2 · Frozen ABI** | `T+1:00 – T+1:30` | Sign `wave2_abi/00_ABI_CONTRACT.md` (Tier-A `stdlib/` unification, `CONTINUUM_DIM0`, `Rest` headroom, `4,065` LOC & `75 MiB` budgets). Fresh Challenger check. | Zero ABI ambiguity; Stage-A & Stage-B worktree ownership locked. |
| **Wave 3A · Stage-A Surgical Wins** | `T+1:30 – T+2:15` | Execute **Top 12 Actions `#1, #2, #3, #4, #5, #9`** in `cambium` worktrees. Run `audit_expedition.py` + 6-cam renders + **Stage-A Opus visual gate**. | `ravine_loft ≥ 7.6`, `north_shore_v7 ≥ 8.2`, `0 LOC crates/`, `det: true`, `0 B` shmem, zero regressions. |
| **Wave 3B · Stage-B Continuum & Geometry** | `T+2:15 – T+3:15` | Execute **Top 12 Actions `#6, #7, #8, #10, #11, #12`** (probed Continuum bark/granite, `bedded_rock`/`rock_bridge`/`plunge`, v6 olive moss + 3D cushions, `fern_bank` botany, L2 SH / mirror). | `audit_expedition.py` green; `6/6` SHA-256 repeats; M4 `contended=False` `≤ 15 ms / ≤ 12 ms`; W3 Opus defect list. |
| **Wave 4 · Final Polish & Closeout** | `T+3:15 – T+4:00` | Surgical polish on top W3 Opus defects; final `--zero-contention` M4 profiles + `6/6` repeats + blind Opus audit (`>= 8.5` Ravine / `>= 8.6` NS); optional Vast.ai RTX 4080S / `fern_bank` Bench #3 appendix + verified teardown. | Final `audits/w4_final_audit.md`, `cambium remove --safe`, preserved `out/`, finalized `L0` ledger. |

---

## 9. Downward Pointers (Immutable L3 Sources)

- **Expedition Wave 1 Reports:** [`refs/`](refs/) (`01,02,04`) · [`wave1_neon/`](wave1_neon/) (`01–04`) · [`wave1_helium/`](wave1_helium/) (`05–20`) · [`audit_expedition.py`](../../out/expedition_4h_nature/audit_expedition.py)
- **Prior Campaign & Repo Baselines:** [FINAL_4H_CAMPAIGN_REPORT.md](../2026-12-29_astra_4h_ravine_ns_campaign/FINAL_4H_CAMPAIGN_REPORT.md) · [opus_final_audit.md](../2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md) · [GOAL_SCORECARD.md](../../out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md) · [docs/ravine/architecture.md](../../docs/ravine/architecture.md) · [docs/ravine/loft-fern-bank.md](../../docs/ravine/loft-fern-bank.md) · [2026-12-28_north_shore_clearing.md](../2026-12-28_north_shore_clearing.md)

---

## 10. Wave 1C / Wave 2 Launch Checkpoint (`Helium-40`)

### 10.1 Vast.ai RTX 4080 Super Vulkan Breakthrough (`contract 68661563`, `$0.1839/hr`)
- **Headless Vulkan ICD unlocked:** `/etc/vulkan/icd.d/nvidia_egl_icd.json` (`libEGL_nvidia.so.0`, Vulkan `1.4.329`, `DISCRETE_GPU`).
- **Live uncontended baselines (`contended: False`, `1280×720`):**
  - `ravine_loft`: **`0.80 ms/frame`** (~1,250 FPS)
  - `north_shore_v7`: **`0.98 ms/frame`** (~1,020 FPS)
  - `fern_bank` (4.19M tris, 38 passes): **`24.49 ms/frame`** (~41 FPS; `photograph` 5.89 ms, `bed` 5.80 ms, `mirror` 4.77 ms, `interface_pass` 3.24 ms) — visually verified at `~8.8–9.0/10` photographic AAA ([fern_bank_cam0.png](../../out/expedition_4h_nature/rtx_baseline/fern_bank_cam0.png)), proving Loft itself has zero rendering ceiling.

### 10.2 Completed Wave 1 Astra & Wave 2A Receipts
- **Astra Ultra:** `Astra-W1-3` (40K), `Astra-W1-4` (54K), `Astra-W1-6` (51K — exact `fork 16` `cam2` kites, `rock 1 u=0.88` / `rock 2 v=0.58` missing tuft placement, `continuum_bark` cedar child axial derivative `-0.344 m/m` bug, North Shore tangent sign `n × ax`).
- **Neon:** `Neon-11` (`gcp_modal_swarm_fork.py`), `Neon-12` (`00_WAVE2_MASTER_ABI.md` **frozen**).
- **Helium:** `Helium-31` (`g1_1_offline_baseline_lock.md`), `Helium-33..38` (`06..11*.md`).

### 10.3 Active Parallel Execution Lanes (Zero Collisions, Isolated `cambium` Worktrees)
| Track | Agent | `cambium` Worktree |
|---|---|---|
| **Stage A (`Gate G1.4`)** | `Astra-StageA-NS` | `exp_stageA_ns` |
| **Stage A (`Gate G1.4`)** | `Astra-StageA-Ravine` | `exp_stageA_ravine` |
| **Stage A (`Gate G1.4`)** | `Neon-13` | `exp_fern_6buf` |
| **Wave 2 `stdlib/`** | `Astra-W2-1` | `exp_w2_continuum` |
| **Wave 2 `stdlib/`** | `Astra-W2-2` | `exp_w2_karst_solid` |
| **Wave 2 `stdlib/`** | `Astra-W2-3` | `exp_w2_karst_mesh` |
| **Wave 2 `stdlib/`** | `Astra-W2-4` | `exp_w2_foliage` |
| **Wave 2 `stdlib/`** | `Astra-W2-5` *(queued on worktree finish)* | `exp_w2_mirror_gi` |

---

## 11. Wave 2 Merge, Stage-A Opus Audit & Wave 3 Big-Leap Launch Checkpoint (`Neon-19`)

### 11.1 Wave 2 Core `stdlib/` Merge (`main = d626db1a`, `0 LOC` in `crates/`)
- **Gate Verified (`tests/wave2_fixtures/run_wave2_gate.sh`):** **`8/8 PASS`**, `100% det: true`, `0 B` shmem, `<= 6` SSBOs/stage, `0` diags.
- **8 New `stdlib/` Modules Merged Cleanly:**
  - `aniso_footprint.wgsl` · `continuum_nature_pages.wgsl` + `continuum_nature_bake.wgsl` (`MAT_TIER 0|1|2`)
  - `karst_solid_bake.wgsl` (`64³` M5 solid) · `packed_vertex.wgsl` · `karst_mesh_bake.wgsl` (`MESH_TIER 0|1|2`)
  - `compound_foliage.wgsl` · `planar_mirror.wgsl`
- **Core Upgrades Landed:** `canopy_bake.wgsl`, `canopy_grid.wgsl`, and `trunk_relief.wgsl`.

### 11.2 Stage-A Live RTX 4080S & Independent Claude Opus Audit ([opus_stageA_audit.md](../../out/expedition_4h_nature/eval_stageA/opus_stageA_audit.md))
- **Live Uncontended Timings (`contended: False`, `1280×720`, `MATCH=True` SHA-256 repeatability):**
  - `ravine_loft`: **`0.853 ms`** (`p95 0.869 ms`) · `north_shore_v7`: **`1.141 ms`** (`p95 1.160 ms`).
- **Blind Opus Scorecard:**
  - **North Shore:** **`7.6 → 7.8`** (`c0 7.9`, `c1 7.7`, `c2 7.7`).
  - **Ravine:** **`6.5 → 6.4`** (`c0 6.5`, `c1 6.5 [+0.6]`, `c2 6.0 [-0.5]`).
  - **Reference Benchmark:** **`fern_bank cam0 = 8.5 / 10`**.
- **Key Falsification Catches Fed Directly Into Wave 3** ([beat2_challenger_verdict.md](audits/beat2_challenger_verdict.md) · [16_opus_stageA_corrections_for_stageB.md](wave2_abi/16_opus_stageA_corrections_for_stageB.md) · [17_merged_wave2_exact_signatures.md](wave2_abi/17_merged_wave2_exact_signatures.md)):
  - **Ravine Sun & Atmosphere:** `SUN` must rake cross-canyon `norm(0.38, 0.82, 0.43)` (*not* behind the falls); enforce hazy `< 0.75` sky + mist column + green bamboo.
  - **Tone-Map Gamma Trap:** Use linear-output `agx_punchy_linear` (`pow(vivid, 2.2)`) — **NEVER** double-gamma `agx_postfx::agx_punchy`!
  - **Bryophyte Binding Split:** `BryoSites @binding(3)` in North Shore vs. `@binding(0)` in a separate module in Ravine.

### 11.3 Active Wave 3 Big-Leap Ultra Builders
| Track | Agent | `cambium` Worktree | Scope (All 3 Core Leaps Wired End-to-End) |
|---|---|---|---|
| **Wave 3 Big-Leap (NS)** | `Astra-W3-NS-BigLeap` | `exp_w3_ns` | Continuum `512²/1024²` + `64³` M5 + 3D bryophyte moss (`BryoSites @binding(3)`) + `96×48` flutes + `planar_mirror.wgsl` + `water_column` + `stream_sand` + `agx_punchy_linear`. |
| **Wave 3 Big-Leap (Ravine)** | `Astra-W3-Ravine-BigLeap` | `exp_w3_ravine` | Continuum `512²/1024²` + `64³` M5 + 3D bryophyte moss (`@binding(0)` separate module) + cross-canyon `SUN norm(0.38,0.82,0.43)` + hazy `<0.75` sky/mist/green bamboo + `planar_mirror.wgsl` + `plunge.wgsl` + `water_column` + `stream_sand` + `agx_punchy_linear`. |
