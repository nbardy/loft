# Audit 18 — Ecology Surface-Field Solver (`stdlib/ecology/`)

**Auditor:** Helium-18  
**Date:** 2026-12-29  
**Files audited:**
- [surface_bake.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/ecology/surface_bake.wgsl) (33 lines)
- [surface_fields.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/ecology/surface_fields.wgsl) (24 lines)
- [surface_fields.loft](file:///Users/nicholasbardy/git/loft/stdlib/ecology/surface_fields.loft) (5 lines)
- [weathered_coat_bake.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/weathered_coat_bake.wgsl) (103 lines)
- Consumer context: [bake_ecology.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_showcase/bake_ecology.wgsl), [ravine_loft.loft](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft), [ravine_gorge.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_gorge.wgsl), [north_shore_v7.loft](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft), [world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl), [site_common.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/site_common.wgsl)

---

## Executive Verdict

**Conditional NO as-is — YES after 4 targeted upgrades.**

The finite-volume kernel in `surface_fields.wgsl` is **mass-conserving, positivity-preserving, and physically grounded** (Poiseuille/Nusselt thin-film runoff + pore storage + evaporation + logistic bryophyte growth). However, baking it **`on load` directly via `surface_bake.wgsl`** will **NOT** produce convincing causal moss/dampness/tannin streaks on **Ravine cliffs** or **North Shore boulders** yet because of four concrete defects:

1. **Hard 16×16 tile-edge dams (checkerboard seams):** `surface_bake.wgsl` uses **9,216 B** of workgroup shmem (not `0 B`) and isolates every `16×16` workgroup with no-flow edges — splitting a `120×80` Ravine cliff into 40 isolated boxes and `40×33` boulders into 9 isolated boxes.
2. **Tannin does not advect downhill:** `tannin_stain` accumulates *only* locally from `biomass` at the same texel (`0.015*(pore+film*80)*biomass`). Bare cliff faces *below* moss lips receive **zero** causal tannin streaks.
3. **Anisotropic / spherical chart topology mismatch:** Scalar `dx` treats non-square cliff cells, boulder longitude wraps (`x=0 ↔ x=W-1`), and polar caps as flat Cartesian no-flow squares.
4. **Uniformity / Naga validation risk & time-scale mismatch:** `if surface_tile_done(...) { return; }` lacks `workgroupUniformLoad` (unlike `weathered_coat_bake.wgsl`), and `STEPS=40, dt=1` leaves runoff short of cliff height (80 cells) and biomass/tannin far from equilibrium.

---

## 1. Exact Shared Memory & Concurrency Audit

| Shader | Workgroup | Declared `var<workgroup>` | Exact Shmem | Inter-WG Sync | Uniformity Safe? |
|---|---|---|---:|---|---|
| [surface_bake.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/ecology/surface_bake.wgsl) | `16×16` (256 threads) | `bed: array<f32,256>` (1,024 B) + `state: array<vec4f,256>` (4,096 B) + `outflow: array<vec4f,256>` (4,096 B) | **9,216 B** (9.0 KiB) | None (no-flow tile walls) | **Fragile** — `if surface_tile_done(...) { return; }` before `workgroupBarrier()` needs `workgroupUniformLoad` |
| [weathered_coat_bake.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/weathered_coat_bake.wgsl) | `8×8` (64 threads) | `ready: u32` (4 B) + `relief: array<vec2f,100>` (800 B) + `tile: array<vec4f,64>` (1,024 B) | **1,828 B** (~1.8 KiB) | 2-pass (`deposit_wear` → `reduce_wear`) + `WearMoments[4096]` flag | **Yes** — uses `workgroupUniformLoad(&ready)` |
| [bake_ecology.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_showcase/bake_ecology.wgsl) | Single WG `256` threads | None | **0 B** | `storageBarrier()` over global `HydroWork` (4096 cells, ~192 KiB) | Yes (single WG, **no** multi-WG parallelism) |

### Intra-workgroup barrier audit of `surface_bake.wgsl`
- All 3 `workgroupBarrier()` calls inside the step loop (lines 23, 28, 30) plus the initial barrier (line 18) properly separate `bed`/`state` init → `outflow` write → `outflow`/`state` read → `state` write. **No intra-tile data races.**
- Edge clamping via `ids = vec4u(i-min(1u,ix), ...)` makes `head - neighbor == 0` at `ix ∈ {0,15}` and `iz ∈ {0,15}`, so outflow to clamped self is `0` and `incoming` masks out border reads (`f32(ix>0u)` etc.). Mass is conserved *per tile*, **at the cost of invisible dams every 16 cells**.
- **Edge bug:** If `{{STEPS}} == 0u`, `fields` at line 19 is read uninitialized by `publish_surface`.
- **Template dependency:** Requires raw text substitution for `{{STEPS}}` and `{{STEP}}` (violates the no-surgery preference for new `use wgsl` module imports; prefer direct `surface_fields(...)` call in native WGSL modules).

### Why `weathered_coat_bake.wgsl`'s halo pattern cannot just be copied for PDEs
- `weathered_coat_bake.wgsl` recomputes a **1-texel halo** (`10×10` for `8×8`) in shmem because central differences have stencil radius `R = 1`.
- For an `S`-step explicit finite-volume solve (`S = 40–160`), the halo radius is `R = S`, which blows past shmem budgets immediately.
- **What *should* be copied from `weathered_coat_bake.wgsl`:**
  1. `if lane == 0u { ready = ...; } if workgroupUniformLoad(&ready) != 0u { return; }` (only needed if not using Loft's native `on load`).
  2. Float-precision intermediate storage (`rgba32f` or `rgba16f` ping-pong) with packed output written only at publish time.
  3. Splitting work into full-grid parallel dispatches instead of stalling on a single workgroup (`bake_ecology.wgsl`).

---

## 2. Physics, Units & Causal Streak Evaluation (`surface_fields.wgsl`)

### What is genuinely good
1. **Laminar thin-film runoff law:** `flux = downhill * (9.81 * film² * dt / (3.0e-6 * dx²))` matches Poiseuille/Nusselt free-surface flow $q = \frac{gh^3}{3\nu}\nabla H$ with $\nu = 10^{-6}\text{ m}^2/\text{s}$ (water at 20 °C). Dividing by `max(1.0, dot(flux, 1))` guarantees unconditional positivity and CFL stability for any `dt`.
2. **Pore-water bucket coupling:** `storage = 0.0025 + 0.0035 * biomass` physically models bryophyte water retention (~2.5 mm bare rock → 6.0 mm mossy cushion), capped infiltration `0.00012 * dt`, and sky-modulated evaporation (`0.000006 + 0.000017 * sky` pore, `0.000008 * sky` film).
3. **Shade/aspect habitat gating:** `smoothstep(0.005, 0.09, sky) * (1 - 0.58 * sky) * max(up, 0.12)` rewards shaded, wet ledges and still permits clinging bryophytes on vertical cliff walls (`up == 0`).
4. **Flood scour:** `scour = 1 - smoothstep(flood - 0.08, flood + 0.12, height)` clears moss and tannin cleanly in the splash/flood zone.

### Real physical gaps that weaken Ravine cliff & North Shore boulder streaks
1. **Flux limiter collapses to proportional D4 routing at typical wet films:**
   - At `film = 0.0007 m`, `dx = 0.5 m`, `dt = 1 s`, the prefactor is $9.81 \times 4.9\times 10^{-7} / (3\times 10^{-6} \times 0.25) = 6.41\text{ m}^{-1}$. Any `downhill > 0.16 m` saturates `dot(flux,1) > 1.0`, draining 100% of the film per step purely by `ΔH / ΣΔH`.
   - On steep cliffs this is actually helpful (sharp vertical drainage chutes), transitioning back to viscous creep as film thins below `~100 µm` (`prefactor ≈ 0.82 m⁻¹` at `dx = 0.2 m`).
   - **Missing:** No surface-tension/micro-roughness retention threshold (films drain to zero smoothly rather than pinning in rock pockets) and no sub-grid micro-channel perturbation.
2. **Tannin stain does NOT advect (biggest visual realism miss):**
   - Line 22: `let stain = saturate(state.w + dt * (0.015 * (pore + film * 80) * biomass - 0.04 * scour * state.w));`
   - Real cliff/boulder dark vertical streaks happen when tannins leached from *upslope* moss lips, conifer litter, and root zones are **carried downward by `outflow` onto bare rock below**. Without advecting dissolved tannin with `runoff_fraction`, bare rock faces beneath moss crowns stay unstained.
3. **Instantaneous `incoming` used as TWI `area`:**
   - `surface_bake.wgsl` passes `area = 1 + incoming * site.flow_area_scale`. On a `120×80` cliff, water takes ~80 steps to traverse from top rim to creek; stopping at `STEPS = 40` starves lower walls of both film and TWI habitat signal.
   - `sqrt(max(0.0, 1 - up*up))` caps at `1.0` on vertical walls and overhangs, flattening `twi` contrast on steep rock.
4. **Slow `tannin_stain` and `biomass` kinetics vs `40` steps:**
   - At `pore=0.6, film=0.0005, biomass=0.5`, `d(stain)/dt ≈ 0.0048 s⁻¹` (~0.19 gain in 40 s at `dt=1`).
   - At `habitat=0.4`, net biomass growth `~0.037 s⁻¹` needs ~100–200 s to reach mature equilibrium.
   - Fix cleanly by **decoupling fast hydrology `dt_h` from slow ecology/stain `dt_e`** (or running `~128` fast runoff steps once to establish steady film + tannin flux, then advancing biomass/stain with a larger `dt_e` and clamped logistic step).
5. **Scalar `dx` on non-uniform charts:**
   - Ravine cliffs (`120×80` over `25.4 m × 12 m`) have `dz ≈ 0.212 m` vs `dy ≈ 0.15 m`. Passing a 4-component edge length `dx4: vec4f` (or computing `ds = distance(p_self, p_nbr)` from `Rest`) makes both runoff and Laplacian isotropic on stretched walls, arches, and boulder spheres.
6. **Current `ravine_loft` / `north_shore_v7` consumers drop vertical moss and wet streaks:**
   - In [ravine_gorge.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_gorge.wgsl#L193-L201), `moss()` and `solid_fs` use only radial `bell()` spray around `plunge()`/`LIP` plus local `curve` and `rs_moss_edge`.
   - In [world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L221), `if retain > 0. && normal.y > 0.` hard-zeroes moss on vertical/overhanging boulder faces, and `solid_fs` (line 518) passes `spray = 0.` to `ri_wet_shelf`, giving zero rain/runoff streaks above the capillary band.

---

## 3. Recommended `0 B` Shmem, Deterministic `on load` Architecture

**Drop the 16×16 shmem tile loop.** Instead, run **full-chart, `0 B`-shmem, deterministic ping-pong passes `on load`** into an auxiliary `EcoFields` atlas matching `Rest` chart coordinates:

### Step 1 — Topology-aware chart stencil (eliminates seams & sphere splits)
For any chart record `(id, x, y)` in `Rest`:
- **Flat/open charts** (`Ravine` bed `176×224`, cliffs `120×80`, rear wall `64×64`, arch `48×32`; `North Shore v7` bed `k=0`): clamp at chart edges (no-flow boundary), using true 3D chord length `ds_k = max(0.02, length(p_k - p_self))` for each of the 4 neighbors.
- **Spherical boulder charts** (`Ravine` ids `5..22`, `40×33` & `32×17`; `North Shore v7` `k=1,2`): **wrap longitude** `x = (x + W) % W` and route polar rows (`y == 0` / `y == H`) through the shared pole record (or accumulate polar inflow evenly across the ring). **Zero vertical seams on boulders.**
- **Cross-chart coupling (optional high-value seam):** Transfer top-row inflow onto `Ravine` cliffs (`id=1,2`) from overhang/lip seep sources (seeded deterministically from world `p`, canopy opening `Opening`, and local curvature/strata ledges) so streaks originate at real rock shelves and fissures.

### Step 2 — Ping-pong `on load` layout (`0 B` shmem, fully parallel)
Pack two `rgba16f` ping-pong targets (`EcoA`, `EcoB`) sized to **half of `Rest`'s width** (since `Rest` packs 2 texels per record; e.g., `256×340` for `ravine_loft`, `256×232` for `north_shore_v7` — **< 0.7 MiB each**):
- `.r = wet_film` (metres, scaled ×1000 as mm if storing in `rgba16f` to preserve sub-10 µm precision without underflow — **recommended!**)
- `.g = pore_water` (`[0, 1]`)
- `.b = biomass` (`[0, 1]`)
- `.a = tannin_stain` (`[0, 1]`)

Add two lightweight `on load` compute entry points in `stdlib/ecology/surface_fields_pingpong.wgsl` (0 LOC in `crates/`, `0 B` shmem, no `{{STEP}}` string templating):
1. `eco_flux_step`: reads `Rest`, `Opening`, `EcoSrc` → writes 4-channel `EcoFlux` (`rgba16f`, `.xyzw = outflow_to_4_neighbors`, **100% deterministic**).
2. `eco_state_step`: reads `Rest`, `Opening`, `EcoSrc`, `EcoFlux` → computes neighbor `incoming`, advected `tannin_in`, `lap_b`, calls `surface_fields(...)` (upgraded with `tannin_delta` and `dx4`), writes `EcoDst`.

> **Schedule note:** Loft Execution v4 supports `repeat steps as step` (used in [online_nrc.loft](file:///Users/nicholasbardy/git/loft/stdlib/lighting/online_nrc.loft#L43-L45)). Verify in the parser/compiler whether `repeat` can wrap `on load` passes directly; if not, unroll two-stage `EcoA`/`EcoB` into a single `eco_bake_once` fallback guarded by `workgroupUniformLoad(&ready)` OR expand a fixed `N`-step `on load` sequence via a `bake` sub-schedule (keeping warm frames strictly **0 ms**!).
>
> **Note on `rgba16f` precision:** Storing `wet_film` in **mm** (`0.001 m → 1.0`) gives ~1 µm precision down to sub-micron films; storing in metres risks precision loss near `1e-5 m` if ever converted to `f16`.

### Step 3 — Minimal WGSL upgrades to `surface_fields.wgsl`
Keep backward compatibility by leaving `surface_fields(...)` intact for `north_shore_showcase` / `v4` / `v5` / `v6`, and adding an additive `surface_fields_v2(...)`:
1. **`runoff_fraction_aniso(head, nbr_heads, film, dx4, dt)`**: divides each face flux by `dx4[k] * dx4[k]` (or `dx_cell * dx4[k]`) using real 3D chord lengths from `Rest`.
2. **Dissolved tannin advection:**
   - Outgoing dissolved tannin = `dot(outflow, 1) * tannin_mobile_conc` where `tannin_mobile_conc = k_leach * biomass * pore + k_carry * state.w`.
   - Incoming dissolved tannin = `sum_k(nbr_outflow[k^1] * nbr_mobile_conc)`.
   - `stain = saturate(state.w + dt_e * (k_dep * (tannin_in - tannin_out) + k_bio * (pore + film*80) * biomass - 0.04 * scour * state.w))`.
   - **Result:** Bare vertical cliff stone and boulder shoulders *below* overhanging moss lips develop real, gravity-aligned dark-amber/brown tannin streaks even where `biomass == 0`.
3. **Decoupled `dt_hydro` / `dt_eco`:** Fast `dt_hydro = 1.0 s` for runoff stability; slow `dt_eco = 4.0–8.0 s` for biomass & stain equilibration within ~48–64 steps.
4. **Micro-roughness film pinning (optional):** Subtract a small capillary retention floor `h_ret = 0.000015 * (1.0 + 2.0 * biomass)` inside `runoff_fraction_aniso` so damp films cling slightly longer in rough rock seams and moss edges without breaking mass conservation.

---

## 4. Scene-Specific Integration Notes

### `ravine_loft`
- **Target size:** `EcoA`, `EcoB`, `EcoFlux`: `rgba16f 256x340` (~0.70 MiB each, 1:1 with `Rest` records).
- **Schedule ordering in [ravine_loft.loft](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft#L36-L52):**
  Insert `eco_bake` **after** `rest_sites` and `gather` (so real baked `Opening` sky visibility feeds `sky` instead of heuristic approximations!) and **before** `grow_flora` (or write final `biomass` back into `Rest.w` so `grow_flora` plants moss tufts causally on damp ledges!). Note: if `eco_bake` uses `Opening`, move `eco_bake` after `gather` and either run `grow_flora` after `eco_bake` or have `grow_flora` read `EcoA` directly.
- **Seed sources:**
  - `id=1,2` (cliffs `120×80`): canopy drip/seep rate modulated by `strata` bedding joints + `Opening` (shaded recesses stay wet longer).
  - `id=3` (rear wall `64×64`): heavy waterfall spray halo around `LIP`/`plunge()` fed directly into `rain`/source term (replaces ad-hoc `bell()`).
  - `id=5..22` (boulders `40×33`, `32×17`): rain + spray with **longitude wrap** + polar average.
- **Fragment shader wiring ([ravine_gorge.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_gorge.wgsl#L261-L320)):**
  - Read `eco = textureLoad(Eco, ...)` interpolated per triangle (same `weights(f)` barycentric helper as `support()`).
  - Drive moss cover from `eco.b` (keep `hp_read_biplanar` height edge detail).
  - **Tannin darkening:** multiply bare rock `m.albedo` by `mix(vec3f(1.0), vec3f(0.42, 0.34, 0.24), eco.a * 0.72)` and raise roughness slightly where dry tannin coats stone.
  - **Causal wetness:** pass `wet = max(ri_wet_shelf(h, m.height, spray, 1.), vec3f(saturate(eco.g * 0.85 + eco.r * 120.), saturate(eco.r * 65. * (1. - cover)), 0.08))` into `hp_lit(...)` — giving crisp dark dampness + glossy specular film streaks *strictly* along real runoff paths, attenuated under absorbent moss!

### `north_shore_v7`
- **Target size:** `EcoA`, `EcoB`, `EcoFlux`: `rgba16f 256x232` (~0.48 MiB each, matching `Rest`'s `512×232` record grid).
- **Schedule ordering in [north_shore_v7.loft](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft#L36-L52):**
  `rest_sites` → `inject` → `reduce` → `return_light` → `gather` → **`eco_bake` (`on load`)** → `grow_flora`. (Currently `grow_flora` runs *before* `inject` because `inject` reads `PlantInst`; so keep `grow_flora` before `inject`, and add `Eco` as a read input to `terrain_pass` — or run a **rock/terrain-only** `eco_bake` after `gather` since boulders don't move.)
- **Fix vertical boulder cutoff:** In [world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L221), remove the hard `normal.y > 0.` gate for `k=1u,2u` (boulders) once `Eco` drives cover; let `surface_fields_v2`'s `max(up, 0.12)` + `pore_water` allow wet hanging moss edges and damp vertical fissures naturally.
- **Fragment shader wiring ([world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L494-L545)):**
  - Interpolate `eco` across the chart triangle.
  - Combine creek capillary `ri_wet_shelf(h, m.height, 0., tide)` with runoff film/pore `eco.rg` so boulders show dark damp drainage streaks and specular rain films below moss lips even far above the creek waterline.
  - Apply tannin stain tint (`eco.a`) on bare stone and lower boulder aprons (and even weathered cedar log `k=6u` bark flutes if included in `Eco`).

---

## 5. Summary of Required Changes (Zero Edits Made in This Audit)

| Priority | Action | Location | Shmem |
|---|---|---|---|
| **P0** | Add `0 B`-shmem ping-pong `eco_flux_step` / `eco_state_step` with chart-edge wrapping for spheres and `ds` chord lengths | New `stdlib/ecology/surface_fields_pingpong.wgsl` | `0 B` |
| **P0** | Add `surface_fields_v2` with **tannin advection**, anisotropic `dx4`, and decoupled `dt_hydro`/`dt_eco` (preserve v1 for `north_shore_showcase`..`v6`) | `stdlib/ecology/surface_fields.wgsl` & `.loft` | `0 B` |
| **P1** | Fix `surface_tile_done` uniformity hazard with `workgroupUniformLoad` (matching `weathered_coat_bake.wgsl`) + guard `STEPS == 0u` | `stdlib/ecology/surface_bake.wgsl` | `9,216 B` (legacy) |
| **P1** | Wire `EcoA/EcoB/EcoFlux` `on load` passes + bare-rock tannin & runoff-film `hp_lit` modulation; remove `normal.y > 0.` boulder cutoff in `v7` | `ravine_loft` & `north_shore_v7` | `0 B` |
| **P2** | Confirm Loft parser/compiler support for `repeat N { pass ... on load ... }` (or emit fixed `N`-step bake sub-schedule); store `wet_film` in mm in `rgba16f` | `stdlib/ecology/` + scene `.loft` | `0 B` |
