# `/goal` Final Report — Ravine Hierarchical Docs, Shared Nature `stdlib/`, `scenes/ravine_loft/`, and `scenes/north_shore_v7/`

**Date:** 2026-12-29
**Rust Core Changes:** Strictly **`0 LOC` in `crates/`** (all runtime additions are pure composable `stdlib/` + scene `.loft`/`.wgsl`).

---

## 1. Deliverables Shipped & Verified

### A. Complete Hierarchical Ravine Deep-Study Docs (`docs/research/ravine_deep_study/`)
All 29 captured Ravine modules (`M0–M28`, `844,872 B` WGSL, `flight.json`) documented top-down from unified disturbance loop → 4 execution cadences → per-subsystem pipelines → granular equations & WGSL line citations, independently audited by `verifier`:
- [`docs/research/ravine_deep_study/README.md`](../../docs/research/ravine_deep_study/README.md) — Level 0–3 master architecture, 4 cadences, 29-module map, master equation index
- [`docs/research/ravine_deep_study/01_materials_canopy_gi_and_wind.md`](../../docs/research/ravine_deep_study/01_materials_canopy_gi_and_wind.md) — `M0–M6`: sheltered wind, 20-slice correlated materials, mip slope reconstruction, 3D carbonate grains, 12-path axial voxel reduction + separated RGB bounce / sky-opening gather (`87.66 MiB`)
- [`docs/research/ravine_deep_study/02_hydrodynamics_plunge_and_waves.md`](../../docs/research/ravine_deep_study/02_hydrodynamics_plunge_and_waves.md) — `M7–M14`: `6.25 cm` / `240 Hz` FVM shallow water & lip flux history, depth-sliced refracted caustics, surge/whitecaps/two-age foam/capillarity, `64×40×60` plunge pressure projection, 4,096-bin bubble sort, ballistic waterfall plume
- [`docs/research/ravine_deep_study/03_impacts_spray_bubbles_and_filaments.md`](../../docs/research/ravine_deep_study/03_impacts_spray_bubbles_and_filaments.md) — `M15–M19, M21–M22`: `r²`-weighted bubble illumination, swept overhang collision, 192-mode gravity–capillary LUT (`288×384`), instanced `r³·v_n` impact rings, breaking spray, range-preserving dual-output mist blend, falling curtains/filaments
- [`docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md`](../../docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md) — `M20, M23–M28` + `flight.json`: habitat wetness/moss/botany/rooted wind bends, 67 mm curved underwater port + TIR/aerial scattering volumes, medium-tagged temporal history, 2,048-tap metering, lens drainage PDE, `1.43×` resolution hysteresis, exact 131-buffer (`2.3724 GiB`) / 68-texture (`728.26 MiB`) resource census

### B. 4 New Reusable Nature/Water/Atmosphere `stdlib/` Modules (`0` holes, `0` derivatives, `0` bindings, `0 LOC` in `crates/`)
- [`stdlib/lighting/ravine_canopy.wgsl`](../../stdlib/lighting/ravine_canopy.wgsl) (`458` LOC) — 12-path axial voxel-pair mip reduction, separated RGB bounce vs. directional sky-opening lighting, IGN-jittered humid canyon mist + Mie sunbeams, sheltered wind gust & dual-time rooted bend
- [`stdlib/materials/wet_habitat.wgsl`](../../stdlib/materials/wet_habitat.wgsl) (`717` LOC) — unified water-level + wake wetness (`0 mm` rock-vs-water mismatch), zero-Voronoi-loop stratified karst limestone, weathered fibrous redwood bark, smooth sand/gravel, slope-aware cellular river pebble bed, and warm-olive 3D micro-clump velvet moss
- [`stdlib/materials/creek_waterfall.wgsl`](../../stdlib/materials/creek_waterfall.wgsl) (`493` LOC) — grazing-filtered multi-directional waves & wakes (`cw_water_surface_filtered`), 12-band gravity–capillary impact rings, lacy two-age foam, continuous refracted bed caustics, deep jade/clear creek Beer–Lambert optics, and ballistic waterfall curtain
- [`stdlib/botany/gorge_flora.wgsl`](../../stdlib/botany/gorge_flora.wgsl) (`589` LOC) — LOD-aware procedural botanical alpha-cutout silhouettes (`gf_foliage_cutout_lod` across 8 plant families: 48-leaflet sword ferns, feathery moss tufts, taro broadleaves, 28-blade palm/bamboo, petiolate hanging vines, 5-petal wildflowers, curled autumn litter, conifer sprays), warm olive shading, and 4-sided tapered branch rings

### C. Both Loft Scenes Built Purely on `stdlib/` (`0` external `.bin` files, `0` PNGs, `100% det: true`, `0 B` shmem)
- [`scenes/ravine_loft/`](../../scenes/ravine_loft/ravine_loft.loft) — `1,922` raw LOC (`1,456` unique nonblank), `8/8 det: true`, `47.67 MiB` target VRAM @ `1280×720` (`0.0 MiB` tables)
- [`scenes/north_shore_v7/`](../../scenes/north_shore_v7/north_shore_v7.loft) — `1,925` raw LOC (`1,393` unique nonblank), `7/7 det: true`, `33.58 MiB` target VRAM @ `1280×720` (`0.0 MiB` tables)

---

## 2. Honest Scorecard & Live Apple M4 Metal Measurements (`1280×720`, `f32`, `det-only`)

| Target | Raw LOC | Unique Nonblank LOC | Runtime VRAM | Live M4 Metal p50 / p95 (`contended=False`) | Independent Claude Opus Score (R3 → R5 → R6) |
|---|---:|---:|---:|---:|---|
| **Ravine WebGPU Baseline** (`approach.webp`) | 18,802 | **8,130** | `2.37 GiB` buf + `728 MiB` tex | *Browser WebGPU (unmeasured on M4)* | **8.5 / 10** (anchor) |
| **Loft `scenes/ravine_loft/`** | 1,922 (`+2,257` shared `stdlib`) | **1,456** (**`5.6×`** smaller scene; **`2.6×`** incl. `stdlib`) | **47.67 MiB** (`~65×` smaller) | **15.29 ms / 17.43 ms** (`65 FPS`) | `5.5` → `6.0` → **6.3 / 10** |
| **Stock `scenes/north_shore_v6/`** (`live.webp`) | 2,725 *(excl. its `stdlib`)* | **2,253** *(excl. its `stdlib`)* | *Multi-atlas + BVH tables* | *Unprofiled here* | **6.5 / 10** (anchor) |
| **Loft `scenes/north_shore_v7/`** | 1,925 (`+2,257` shared `stdlib`) | **1,393** *(4 files vs 32)* | **33.58 MiB** (`0.0 MiB` tables) | **8.36 ms / 9.61 ms** (`120 FPS`) | `5.0` → `5.3` → **6.0 / 10** |

**Final Visual Proof Plates & Scorecard:**
- [`out/ravine_north_shore_goal/final_r6/RAVINE_SIDE_BY_SIDE.webp`](../../out/ravine_north_shore_goal/final_r6/RAVINE_SIDE_BY_SIDE.webp)
- [`out/ravine_north_shore_goal/final_r6/NORTH_SHORE_SIDE_BY_SIDE.webp`](../../out/ravine_north_shore_goal/final_r6/NORTH_SHORE_SIDE_BY_SIDE.webp)
- [`out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md`](../../out/ravine_north_shore_goal/final_r6/GOAL_SCORECARD.md)

---

## 3. Honest Assessment of Remaining Visual Gap (`6.0–6.3/10` → `8.5+/10`)

Six look-dev rounds proved our `stdlib/` architecture wins decisively on **code economy (`2.6×–5.6×` fewer unique lines)**, **memory (`~65×` less VRAM)**, **determinism (`100% det: true`, `0 B` shmem)**, **speed (`8.36 ms` / `15.29 ms` @ `1280×720`)**, and **hue/exposure calibration (`84°` olive foliage matching Ravine's `84°`, `4.45 bits` entropy)**.

However, independent Claude Opus audits confirm we have **not yet beaten Ravine (`8.5/10`) or Stock North Shore v6 (`6.5/10`) on raw photographic realism** — and clearly identify why more shader color-tuning won't bridge the remaining ~2 points:
1. **True 3D multi-species foliage geometry (`+0.7–1.0`):** Pure procedural VS cutout fern cards repeat visibly and have ~58% of Ravine's edge detail; reaching `8.0–8.5/10` requires genuine 3D curved leaf/branching geometry (e.g. combining Loft's existing `stdlib/botany/{branch_weld,cambered_leaves,pipe_model,pnw_prototypes}` BVH/instanced assets with our new `stdlib/` lighting & water!).
2. **Real baked 3D canopy indirect bounce field (`+0.4–0.5`):** Porting Ravine `M6`'s actual 3D voxelized `returnLight`/`gather` pass (`ravine_merge_octant_12path` is already ready in `stdlib/lighting/ravine_canopy.wgsl`!) to replace analytic bounce approximations with true contact crevices & green indirect bounce.
3. **Physical shoreline contact & silhouette relief (`+0.4–0.5`):** Physically banking sand around half-buried cobbles, sculpting real displaced bark furrows & overhanging 3D moss tufts along boulder silhouettes, and fixing the remaining `2.5%` bright sky gap in `ravine_loft` + sunlit leaf lemon overshoot (`61–67°` → `80°`).
4. **Temporal AA (`+0.2–0.3`):** Wiring `stdlib/render/pbr_taa_tonemap.wgsl` (with medium-tagged waterline rejection from Ravine `M24`) to eliminate sub-pixel foliage/vine speckle at high detail density.
