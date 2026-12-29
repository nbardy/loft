# Wave 1 Compatibility & Regression Manifest (Helium-30)

**Scope:** Pre-edit backward-compatibility audit of the 7 target `stdlib/` WGSL modules and all direct/transitive consumers across `scenes/` and `stdlib/`.
**Method:** `rg` across `scenes/` and `stdlib/` (plus cross-check of `tests/`, `corpus/`, `engines/`, `tools/`, `docs/`), full read of all 7 target `.wgsl` files, paired `.loft` wrappers, transitive bake shaders, and consumer call sites.
**Code changes:** None (read-only audit).

---

## 1. Executive Summary & Hard Wave 2 Rules

| Target WGSL | `.loft` / Bake Pair | Direct `scenes/` Consumers | Transitive `stdlib/` Importers | Total Scenes Affected |
|---|---|---:|---:|---:|
| `stdlib/materials/continuum_bark.wgsl` | `continuum_bark.loft` | 3 | 0 | **3** |
| `stdlib/materials/continuum_granite.wgsl` | `continuum_granite.loft` | 6 | 1 (`granite_obsidian.wgsl` uses `GraniteSurface`) | **7** (incl. `monolith_golem/main.loft`) |
| `stdlib/botany/rooted_sprays.wgsl` | — | 2 (`ravine_loft`, `north_shore_v7`) | 0 | **2** |
| `stdlib/materials/habitat_pages.wgsl` | `habitat_bake.wgsl` | 2 (`ravine_loft`, `north_shore_v7`) | 1 (`habitat_bake.wgsl`) | **2** |
| `stdlib/lighting/canopy_grid.wgsl` | `canopy_bake.wgsl` | 2 (`ravine_loft`, `north_shore_v7`) | 1 (`canopy_bake.wgsl`) | **2** |
| `stdlib/materials/river_interface.wgsl` | — | 0 | 1 (`shore_resolve.wgsl`) | **2** (via `shore_resolve.wgsl`) |
| `stdlib/render/shore_resolve.wgsl` | — | 2 (`ravine_loft`, `north_shore_v7`) | 0 | **2** |

### Global Non-Negotiable Invariants for Wave 2
1. **Additive only:** Do NOT rename, remove, reorder parameters, or change return types of any symbol listed in Section 3 (including *internal* helpers such as `bark_field`, `bark_cut_surface`, `granite_chart_weights`, and `granite_cut_surface`, which scenes call directly!).
2. **Freeze all struct layouts & field orders:** Consumers construct structs positionally (`BarkChart(...)`, `GraniteSurface(...)`, `RsPoint(...)`, `RsBlade(...)`, `RsBranchEnd(...)`, `HpSample(...)`, `HpWorldSample(...)`, `SrCam(...)`). Adding or reordering fields breaks positional constructors. `FloraVertex` is also ABI-locked to `struct FloraRow { a: v4, b: v4 }` (32 bytes) in both `ravine_loft.loft` and `north_shore_v7.loft`.
3. **Zero module-scope `@group(...) @binding(...)` additions inside the 7 target `.wgsl` files:**
   - `habitat_pages.wgsl` is imported into `habitat_bake.wgsl` (`@group(3) @binding(0..3)`), `ravine_loft.wgsl` (`@group(3) @binding(0..15)`), and `site_common.wgsl` (`@group(3) @binding(0..15)`).
   - `canopy_grid.wgsl` is imported into `canopy_bake.wgsl` (`@group(3) @binding(0..6)`), `ravine_loft.wgsl`, and `site_common.wgsl`.
   - `continuum_bark.wgsl` / `continuum_granite.wgsl` are template-inlined alongside `bank.wgsl` (`@group(1) @binding(0..1)`).
4. **Preserve atlas/grid constants & bit layouts:**
   - `HP_PAD` + `2000×272` (`400×272` per `kind` 0..4) match `target Pigment: rgba16f 2000x272`, `target Relief: rgba16f 2000x272`, `target Raw: rgba16f 1280x256`.
   - `CG_ORIGIN`, `CG_PITCH`, `CG_DIMS (48,40,96)`, `CG_COARSE_DIMS (24,20,48)` match `Vox/Exitant/Bounce/Opening: rgba16f 384x480` and `Coarse: rgba16f 192x120`.
   - `ContinuumState.p0`/`p1` bitcasts (`mafic_ratio`, `finish`/`timber` variant) match `continuum_bark.loft` and `continuum_granite.loft`.
5. **Respect `//@import` transitive graph & flat WGSL namespace:**
   - `rooted_sprays.wgsl` → `//@import "../noise/value3.wgsl"` (`rnd`, `hash_u`)
   - `habitat_pages.wgsl` → `//@import "wet_habitat.wgsl"` (`wh_*`, `ravine_moss_habitat`)
   - `canopy_grid.wgsl` → `//@import "ravine_canopy.wgsl"` (`ravine_merge_octant_12path`, `rc_safe_norm`)
   - `shore_resolve.wgsl` → `//@import "../materials/river_interface.wgsl"` → `//@import "creek_waterfall.wgsl"` (`cw_*`, `CW_*`)
   - Both `ravine_loft.wgsl` and `site_common.wgsl` import `rooted_sprays`, `canopy_grid`, `habitat_pages`, and `shore_resolve` into **one flat shader namespace**. Keep new helper prefixes distinct (e.g. avoid colliding with existing `bark_`, `granite_`, `rs_`, `hp_`, `cg_`, `ri_`, `sr_`, `cw_`, `wh_`, `ns_`, `rav_` names).
6. **External tooling & gate status:**
   - None of the affected scenes are currently registered in `engines/gates.json` (checked via `rg`).
   - `scenes/continuum_granite_bark_sheet/capture_bark_aaa.py` lists `stdlib/materials/continuum_bark.loft`, `stdlib/materials/continuum_bark.wgsl`, `bark.loft`, `bark_view.wgsl`, and `scenes/monolith_golem/bark_part.wgsl` as tracked source files.
   - `scenes/continuum_granite_bark_sheet/capture_granite_aaa.py` tracks `stdlib/` and `scenes/continuum_granite_bark_sheet/*.{loft,wgsl}`.
   - `tools/fanout_continuum_scenes.py` references `stdlib/materials/continuum_granite.loft` and `scenes/continuum_granite_bark_sheet/granite.loft` as example template references.

---

## 2. Scene-by-Scene Import Matrix

### A. `stdlib/materials/continuum_bark.wgsl` (285 LOC) + `continuum_bark.loft` (24 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders | Symbols Used |
|---|---|---|---|
| `scenes/continuum_granite_bark_sheet/bark.loft` | `use stdlib::materials::continuum_bark::{continuum_bark, continuum_bark_finish_inputs, continuum_bark_growth}` + template slot `material: "../../stdlib/materials/continuum_bark.wgsl"` via `view.loft` | `scenes/continuum_granite_bark_sheet/bark_view.wgsl` | `.loft`: `continuum_bark`, `continuum_bark_finish_inputs`, `continuum_bark_growth`<br>`.wgsl`: `BarkChart` (ctor), `BarkSurface` (var/ret), `continuum_bark_cylinder`, `continuum_bark_surface`, `bark_field`, `bark_cut_surface` |
| `scenes/continuum_cedar_tree/main.loft` | `use stdlib::materials::continuum_bark::{continuum_bark, continuum_bark_inputs}` + template slot `bark: "../../stdlib/materials/continuum_bark.wgsl"` | `scenes/continuum_cedar_tree/finish.wgsl` | `.loft`: `continuum_bark`, `continuum_bark_inputs`<br>`.wgsl`: `bark_field` (4 call sites; local `fn bark_axis` — do not collide!) |
| `scenes/monolith_golem/bark.loft` | `use stdlib::materials::continuum_bark::{continuum_bark, continuum_bark_finish_inputs}` + `render_monolith(..., "../../stdlib/materials/continuum_bark.wgsl", ...)` | `scenes/monolith_golem/bark_part.wgsl` | `.loft`: `continuum_bark`, `continuum_bark_finish_inputs`<br>`.wgsl`: `BarkSurface`, `BarkChart` (positional ctor), `bark_cut_surface(..., true, false)` |

**Ambient symbols `continuum_bark.wgsl` expects from the host template (must remain compatible):**
`ContinuumState` (`.seed`, `.p1`), `MaterialFootprint` (`.width_m`, `.dx_m`, `.dy_m`), `continuum_hash`, `continuum_major_axis`, `continuum_reconstruct_moments`, `continuum_pullback`, `study_chart`.

---

### B. `stdlib/materials/continuum_granite.wgsl` (393 LOC) + `continuum_granite.loft` (22 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders | Symbols Used |
|---|---|---|---|
| `scenes/continuum_granite_bark_sheet/granite.loft` | `use stdlib::materials::continuum_granite::{continuum_granite, continuum_granite_finish_inputs, continuum_granite_exposure}` + template slot `material:` via `view.loft` | `scenes/continuum_granite_bark_sheet/granite_view.wgsl` | `.loft`: `continuum_granite`, `continuum_granite_finish_inputs`, `continuum_granite_exposure`<br>`.wgsl`: `granite_chart_weights`, `continuum_granite_surface` |
| `scenes/continuum_obsidian_sheet/composite.loft` | `use stdlib::materials::continuum_granite::{continuum_granite}` + template slot `material:` + `granite_obsidian.wgsl` | `scenes/continuum_obsidian_sheet/composite_studio.wgsl` | `.loft`: `continuum_granite` (plus `quarry_inputs` from `granite_obsidian.loft`)<br>`.wgsl`: `GraniteSurface` (constructed by `granite_obsidian.wgsl:31`) |
| `scenes/monolith_golem/granite.loft` | `use stdlib::materials::continuum_granite::{continuum_granite, continuum_granite_finish_inputs}` + `render_monolith(..., "../../stdlib/materials/continuum_granite.wgsl", ...)` | `scenes/monolith_golem/granite_part.wgsl` | `.loft`: `continuum_granite`, `continuum_granite_finish_inputs`<br>`.wgsl`: `granite_cut_surface` (reads `.albedo`, `.normal`, `.roughness`, `.flake_normal`, `.coverage`) |
| `scenes/monolith_golem/composite.loft` | `use stdlib::materials::continuum_granite::{continuum_granite}` + `render_monolith(..., "../../stdlib/materials/continuum_granite.wgsl", ...)` + `granite_obsidian.loft` | `scenes/monolith_golem/composite_part.wgsl` | `.loft`: `continuum_granite`<br>`.wgsl`: `GraniteSurface` (via `granite_obsidian.wgsl:31`) |
| `scenes/monolith_golem/main.loft` *(indirect)* | `use stdlib::materials::granite_obsidian::{...}` + conditional `composite: "../../stdlib/materials/granite_obsidian.wgsl"` | `granite_obsidian.wgsl` | `GraniteSurface` (positional 6-arg ctor in `granite_obsidian.wgsl:31`) |
| `scenes/sprint1_materials_ab/granite_zoom_ab.loft` | `use stdlib::materials::continuum_granite::{continuum_granite, continuum_granite_finish_inputs, continuum_granite_exposure}` + template slot `material:` | `scenes/sprint1_materials_ab/granite_zoom_ab.wgsl` | `.loft`: `continuum_granite`, `continuum_granite_finish_inputs`, `continuum_granite_exposure`<br>`.wgsl`: `continuum_granite_surface`, `continuum_granite_direct` |
| `scenes/stormwall_100k/main.loft` | `use stdlib::materials::continuum_granite::{continuum_granite, continuum_granite_finish_inputs, continuum_granite_exposure}` + template slot `granite:` | `scenes/stormwall_100k/world.wgsl` | `.loft`: `continuum_granite`, `continuum_granite_finish_inputs`, `continuum_granite_exposure`<br>`.wgsl`: `continuum_granite_surface` (lines 222, 230) |

**Ambient symbols `continuum_granite.wgsl` expects from the host template:**
`ContinuumState` (`.seed`, `.p0`, `.p1`, `.gain_bits`, `.pitch0_bits`, `.pitch1_bits`), `ContinuumMacroState`, `ContinuumTexel`, `MaterialFootprint`, `continuum_hash`, `continuum_tri_weights`, `continuum_sample_mip`, `continuum_sample_trilinear`, `continuum_mix`, `continuum_pullback`, `continuum_reconstruct_moments`, `continuum_surface_frame`, `continuum_box_basis`, `continuum_major_axis`, `continuum_rnm`, `continuum_band_gain`, `continuum_fast_far_brdf`, `continuum_smooth_ggx_kc`, `study_fine_origin`, `study_linear`, `granite_intact_texel`, `coastal_joint_mm`, `stone_weather`.

**Note:** `scenes/monolith_golem/studio.wgsl` defines a local `fn granite_ledge(...)` — do not add that name to `continuum_granite.wgsl`.

---

### C. `stdlib/botany/rooted_sprays.wgsl` (316 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders |
|---|---|---|
| `scenes/ravine_loft/ravine_loft.loft` | `ravine_loft.wgsl:3` `//@import "../../stdlib/botany/rooted_sprays.wgsl"` | `ravine_loft.wgsl`, `ravine_common.wgsl`, `ravine_gorge.wgsl`, `ravine_botany.wgsl`, `understory.wgsl` |
| `scenes/north_shore_v7/north_shore_v7.loft` | `site_common.wgsl:4` `//@import "../../stdlib/botany/rooted_sprays.wgsl"` (imported by `world_passes.wgsl`, `planting.wgsl`, `water_and_finish.wgsl`) | `site_common.wgsl`, `world_passes.wgsl`, `planting.wgsl`, `water_and_finish.wgsl` |

**Exact symbols consumed:**
- **Constants:** `RS_Y`, `RS_PI`, `RS_TAU`
- **Structs (layout-locked):** `FloraVertex` (bound at `@group(1/2) @binding(0)` as `array<FloraVertex>`, paired with `FloraRow { a: v4, b: v4 }` in `.loft`), `RsPoint`, `RsBlade`, `RsBranchEnd` (used positionally & field-assigned `.seam`/`.axis`/`.radius`)
- **Functions:** `rs_unit`, `rs_side`, `rs_turn`, `rs_across`, `rs_hand`, `rs_corner`, `rs_oct_unpack`, `rs_pack_tag`, `rs_pack`, `rs_empty_vertex`, `rs_bent`, `rs_fold`, `rs_tube`, `rs_limb`, `rs_grid`, `rs_nest`, `rs_taro`, `rs_curled_leaf`, `rs_frond`, `rs_mid_frond`, `rs_chord`, `rs_moss_leafy`, `rs_shoot`, `rs_bough`, `rs_cedar_spray`, `rs_salal_cane`, `rs_bark_fibers`, `rs_moss_edge`
- **Untouched by current scenes (keep signatures intact anyway):** `RsBent`, `rs_oct_pack`, `rs_diamond`, `rs_litter_section`, `rs_grid_pos`, `rs_spine`, `rs_sword`, `rs_stalk`, `rs_cedar_spine`, `rs_site_hash`, `rs_field`

---

### D. `stdlib/materials/habitat_pages.wgsl` (125 LOC) + `habitat_bake.wgsl` (247 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders |
|---|---|---|
| `scenes/ravine_loft/ravine_loft.loft` | `use wgsl "../../stdlib/materials/habitat_bake.wgsl" as pg` + `ravine_loft.wgsl:6` `//@import "../../stdlib/materials/habitat_pages.wgsl"` | Compute: `pg::hp_seed`, `pg::hp_filter`<br>Render: `ravine_gorge.wgsl`, `ravine_botany.wgsl` |
| `scenes/north_shore_v7/north_shore_v7.loft` | `use wgsl "../../stdlib/materials/habitat_bake.wgsl" as pg` + `site_common.wgsl:6` `//@import "../../stdlib/materials/habitat_pages.wgsl"` | Compute: `pg::hp_seed`, `pg::hp_filter`<br>Render: `world_passes.wgsl`, `water_and_finish.wgsl` |

**Exact symbols consumed:**
- **Structs (layout-locked):** `HpSample` (positional 5-arg ctor in both scenes), `HpWorldSample` (positional 5-arg ctor in both scenes), `HpChannels` (used by `habitat_bake.wgsl`)
- **Constants (atlas-locked):** `HP_MIN_R4`, `HP_PAD` (used by `habitat_bake.wgsl`)
- **Functions:** `hp_footprint`, `hp_read`, `hp_read_biplanar`, `hp_ggx` (used directly by `world_passes.wgsl:650,652` and `water_and_finish.wgsl:200`), `hp_lit`; compute entry points in `habitat_bake.wgsl`: `hp_seed`, `hp_filter`
- **Note:** `hp_habitat`, `hp_period`, `hp_uv`, `hp_lookup`, `hp_fresnel` are part of the public/internal module contract — keep signatures unchanged.
- **Binding contract in `habitat_bake.wgsl`:** `@group(3) @binding(0) RawOut`, `@binding(1) Raw`, `@binding(2) PigmentOut`, `@binding(3) ReliefOut`.

---

### E. `stdlib/lighting/canopy_grid.wgsl` (82 LOC) + `canopy_bake.wgsl` (138 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders |
|---|---|---|
| `scenes/ravine_loft/ravine_loft.loft` | `use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi` + `ravine_loft.wgsl:5` `//@import "../../stdlib/lighting/canopy_grid.wgsl"` | Compute: `gi::cg_reduce`, `gi::cg_return`, `gi::cg_gather`<br>Render: `ravine_common.wgsl`, `ravine_gorge.wgsl`, `ravine_botany.wgsl`, `ravine_water_and_post.wgsl` |
| `scenes/north_shore_v7/north_shore_v7.loft` | `use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi` + `site_common.wgsl:5` `//@import "../../stdlib/lighting/canopy_grid.wgsl"` | Compute: `gi::cg_reduce`, `gi::cg_return`, `gi::cg_gather`<br>Render: `world_passes.wgsl`, `water_and_finish.wgsl` |

**Exact symbols consumed:**
- **Constants (grid/atlas-locked):** `CG_ORIGIN`, `CG_PITCH`, `CG_DIMS`, `CG_COARSE_DIMS`
- **Structs (layout-locked):** `CgLight` (fields `.bounce`, `.visibility`, `.moment`, `.opening`)
- **Functions:** `cg_addr` (`canopy_bake.wgsl`), `cg_unaddr` (both scenes + `canopy_bake.wgsl`), `cg_center` (both scenes), `cg_sample` (both scenes), `cg_sky` (both scenes), `cg_indirect_irradiance` (`world_passes.wgsl:411`); compute entry points in `canopy_bake.wgsl`: `cg_reduce`, `cg_return`, `cg_gather`
- **Binding contract in `canopy_bake.wgsl`:** `@group(3) @binding(0) Vox`, `@binding(1) CoarseOut`, `@binding(2) Coarse`, `@binding(3) ExitantOut`, `@binding(4) Exitant`, `@binding(5) BounceOut`, `@binding(6) OpeningOut`.

---

### F. `stdlib/materials/river_interface.wgsl` (258 LOC)

*Zero direct `scenes/` imports; always pulled in transitively via `stdlib/render/shore_resolve.wgsl:1`.*

| Scene Entry | Inclusion Mechanism | Consumer Shaders |
|---|---|---|
| `scenes/ravine_loft/ravine_loft.loft` | Transitive: `ravine_loft.wgsl:7` → `shore_resolve.wgsl:1` | `ravine_common.wgsl`, `ravine_gorge.wgsl`, `ravine_water_and_post.wgsl` |
| `scenes/north_shore_v7/north_shore_v7.loft` | Transitive: `site_common.wgsl:3` → `shore_resolve.wgsl:1` | `site_common.wgsl`, `world_passes.wgsl`, `water_and_finish.wgsl` |

**Exact symbols consumed:**
- **Functions:** `ri_bank`, `ri_contact_ao`, `ri_wet_shelf`, `ri_meniscus_slope`, `ri_pebble3d` (reads `.n_shaded`, `.albedo`), `ri_level`, `ri_eval_field` (reads `.h`, `.grad`, `.cover`, `.air`, `.valid`), `ri_caustic`, `ri_fall_pos`, `ri_fall_tau`
- **Structs (layout-locked):** `RiWaterField`, `RiPebble3D`
- **Untouched by current scenes (keep signatures intact):** `RI_FRAMES`, `ri_cubic`, `ri_dimple`, `ri_impact_ring`

---

### G. `stdlib/render/shore_resolve.wgsl` (164 LOC)

| Scene Entry | Inclusion Mechanism | Consumer Shaders |
|---|---|---|
| `scenes/ravine_loft/ravine_loft.loft` | `ravine_loft.wgsl:7` `//@import "../../stdlib/render/shore_resolve.wgsl"` | `ravine_common.wgsl`, `ravine_gorge.wgsl`, `ravine_water_and_post.wgsl` |
| `scenes/north_shore_v7/north_shore_v7.loft` | `site_common.wgsl:3` `//@import "../../stdlib/render/shore_resolve.wgsl"` | `site_common.wgsl`, `world_passes.wgsl`, `water_and_finish.wgsl` |

**Exact symbols consumed:**
- **Structs (layout-locked):** `SrCam` (positional 8-arg ctor in both scenes)
- **Functions:** `sr_project`, `sr_solid`, `sr_ssr_hit`, `sr_fall_reflect_hit`, `sr_fresnel_water`, `sr_apparent_lift_y`, `sr_aa`

---

## 3. Exact Existing Public & Scene-Called Signatures (Frozen ABI)

Do not alter any signature below in Wave 2; add new functions/structs with distinct names (e.g. `_bake`, `_mesh`, or new `stdlib/` files) instead.

### `continuum_bark.wgsl`
```wgsl
struct BarkChart { uv: vec2f, circumference_m: f32, frame_ws: mat3x3f, u_per_m: f32 }
struct BarkSurface { albedo: vec3f, normal: vec3f, roughness: f32, height_m: f32 }
struct BarkCut { height: f32, slope: vec2f, opening: f32, shoulder: f32, damp: f32 }
fn continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart
fn bark_field(uv: vec2f, period: f32, spacing: vec2f, seed: u32) -> vec3f
fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint, state: ContinuumState, growth: vec3f, billet: bool, hand_lens: bool) -> BarkSurface
fn continuum_bark_surface(chart: BarkChart, fp: MaterialFootprint, state: ContinuumState, growth: vec3f) -> BarkSurface
```
*(Paired `continuum_bark.loft`: `continuum_bark_inputs(seed: u)`, `continuum_bark_finish_inputs(seed: u, finish: f)`, `continuum_bark_growth(furrow_depth: f, moss_amount: f, wound_density: f)`, `schedule continuum_bark(inputs)`.)*

### `continuum_granite.wgsl`
```wgsl
struct GraniteSurface { albedo: vec3f, normal: vec3f, roughness: f32, flake_normal: vec3f, coverage: f32, height_m: f32 }
fn granite_chart_weights(ng: vec3f) -> vec3f
fn granite_cut_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint, state: ContinuumState, exposure: vec2f, joint_scale: f32) -> GraniteSurface
fn continuum_granite_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint, state: ContinuumState, exposure: vec2f) -> GraniteSurface
fn continuum_granite_direct(s: GraniteSurface, v: vec3f, l: vec3f) -> vec3f
fn continuum_granite_macro(p: vec3f, ng: vec3f, gravity: vec3f, fp: f32, seed: u32, mafic: f32, density: f32, weather: f32) -> ContinuumMacroState
```
*(Paired `continuum_granite.loft`: `continuum_granite_inputs(seed: u, mafic_ratio: f)`, `continuum_granite_finish_inputs(seed: u, mafic_ratio: f, finish: f)`, `continuum_granite_exposure(joint_density: f, weathering: f)`, `schedule continuum_granite(inputs)`.)*

### `rooted_sprays.wgsl`
```wgsl
struct FloraVertex { p:vec3f, tag:u32, normal_oct:u32, axis_oct:u32, uv16:u32, attr:u32 }
struct RsPoint { p:vec3f, n:vec3f, uv:vec2f }
struct RsBlade { root:vec3f, tip:vec3f, wing:vec3f, up:vec3f, len:f32, width:f32 }
struct RsBranchEnd { center:vec3f, axis:vec3f, seam:vec3f, radius:f32, arc:f32 }
struct RsBent { p:vec3f, n:vec3f, axis:vec3f }
const RS_Y = vec3f(0,1,0); const RS_PI = 3.14159265; const RS_TAU = 6.28318531;
// Key scene-called functions:
fn rs_unit(v:vec3f) -> vec3f
fn rs_side(t:vec3f, hint:vec3f) -> vec3f
fn rs_turn(side:vec3f, normal:vec3f, a:f32) -> vec3f
fn rs_across(up:vec3f, d:vec3f) -> vec3f
fn rs_hand(k:u32) -> f32
fn rs_corner(c:vec2f) -> u32
fn rs_oct_pack(n:vec3f) -> u32
fn rs_oct_unpack(packed:u32) -> vec3f
fn rs_pack_tag(organ:u32, key16:u32, hi8:u32) -> u32
fn rs_pack(pt:RsPoint, axis:vec3f, tag:u32, params:vec4f) -> FloraVertex
fn rs_empty_vertex() -> FloraVertex
fn rs_bent(p:vec3f, n:vec3f, axis:vec3f, amplitude:f32, seconds:f32) -> RsBent
fn rs_fold(b:RsBlade, side:u32, corner:u32) -> RsPoint
fn rs_tube(p:vec3f, axis:vec3f, wing:vec3f, r:f32, t:f32, cell:u32, c:vec2f) -> RsPoint
fn rs_limb(a:RsBranchEnd, b:RsBranchEnd, face:u32, corner:vec2f) -> RsPoint
fn rs_grid(b:RsBlade, organ:u32, shape:vec2f, seed:u32, uv:vec2f, rows:f32) -> RsPoint
fn rs_nest(axis:vec3f, wing:vec3f, len:f32, age:f32, seed:u32, uv:vec2f) -> RsPoint
fn rs_taro(axis:vec3f, wing:vec3f, len:f32, uv:vec2f) -> RsPoint
fn rs_curled_leaf(up_n:vec3f, tangent:vec3f, len:f32, seed:u32, uv:vec2f) -> RsPoint
fn rs_frond(axis:vec3f, wing:vec3f, len:f32, age:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_mid_frond(axis:vec3f, wing:vec3f, len:f32, age:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_chord(v:vec3f, q:vec3f, t:f32) -> vec3f
fn rs_moss_leafy(up_n:vec3f, tangent:vec3f, len:f32, edge:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_shoot(up_n:vec3f, tangent:vec3f, len:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_bough(axis:vec3f, wing:vec3f, len:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_cedar_spray(axis:vec3f, wing:vec3f, len:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_salal_cane(axis:vec3f, wing:vec3f, len:f32, seed:u32, cell:u32, corner:vec2f) -> RsPoint
fn rs_bark_fibers(u_wrap:f32, z_arc:f32, r_local:f32, r0_ref:f32, footprint_m:f32, key:u32) -> vec3f
fn rs_moss_edge(p_rest:vec3f, n_geo:vec3f, h_mean_water:f32, sky_open:f32, moisture:f32, retention:f32) -> vec4f
```

### `habitat_pages.wgsl`
```wgsl
struct HpSample { albedo: vec3f, ao: f32, slope: vec2f, rough: f32, height: f32 }
struct HpWorldSample { albedo: vec3f, ao: f32, n_shaded: vec3f, rough: f32, height: f32 }
struct HpChannels { pigment: vec4f, relief: vec4f }
const HP_MIN_R4 = 0.00004096;
const HP_PAD = array<vec2i, 6>(...);
fn hp_footprint(z_eye: f32, tan_half_fov: f32, view_h: f32, n_dot_v: f32) -> f32
fn hp_read(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler, kind: u32, chart_m: vec2f, footprint_m: f32) -> HpSample
fn hp_read_biplanar(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler, kind: u32, p_rest: vec3f, n_geo: vec3f, v_dir: vec3f, footprint_m: f32, slope_scale: f32) -> HpWorldSample
fn hp_habitat(p_rest: vec3f, n_geo: vec3f, h_mean_water: f32, opening: f32, moisture: f32, retention: f32) -> f32
fn hp_ggx(n: vec3f, v: vec3f, l: vec3f, h: vec3f, rough: f32, f0: f32) -> f32
fn hp_lit(m: HpSample, n_shaded: vec3f, n_geo: vec3f, v: vec3f, l: vec3f, direct_rgb: vec3f, indirect_rgb: vec3f, sky_rgb: vec3f, sky_open: f32, wet_shelf: vec3f) -> vec3f
```

### `canopy_grid.wgsl`
```wgsl
const CG_ORIGIN: vec3f = vec3f(-7.2, -2.4, -21.6);
const CG_PITCH: f32 = 0.30;
const CG_DIMS: vec3u = vec3u(48u, 40u, 96u);
const CG_COARSE_DIMS: vec3u = vec3u(24u, 20u, 48u);
struct CgLight { bounce: vec3f, visibility: f32, moment: vec3f, opening: f32 }
fn cg_addr(c: vec3u, dims: vec3u) -> vec2i
fn cg_unaddr(px: vec2u, dims: vec3u) -> vec3u
fn cg_center(c: vec3u) -> vec3f
fn cg_coarse_center(c: vec3u) -> vec3f
fn cg_tri_sample(tex: texture_2d<f32>, sm: sampler, p_world: vec3f, dims: vec3u, pitch: f32) -> vec4f
fn cg_sample(bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler, p_world: vec3f, n_geo: vec3f) -> CgLight
fn cg_sky(g: CgLight, n: vec3f) -> f32
fn cg_indirect_irradiance(g: CgLight, n: vec3f, sky_rgb: vec3f) -> vec3f
```

### `river_interface.wgsl`
```wgsl
struct RiWaterField { h: f32, grad: vec2f, hess: vec3f, cover: f32, young: f32, air: f32, valid: f32 }
struct RiPebble3D { albedo: vec3f, n_shaded: vec3f, rough: f32, cover: f32 }
fn ri_bank(xz: vec2f, center: vec2f, radius: vec2f, flow: vec2f) -> f32
fn ri_contact_ao(xz: vec2f, center: vec2f, radius: vec2f) -> f32
fn ri_wet_shelf(h_above_water: f32, grain: f32, spray: f32, connected: f32) -> vec3f
fn ri_meniscus_slope(dist_into_water: f32, pixel_m: f32) -> f32
fn ri_pebble3d(p_world: vec3f, n_geo: vec3f, foot_m: f32, sediment_mask: f32, sand_albedo: vec3f) -> RiPebble3D
fn ri_level(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32) -> f32
fn ri_eval_field(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32) -> RiWaterField
fn ri_caustic(w_tex: texture_2d<f32>, bed_p: vec3f, n_bed: vec3f, l_sun: vec3f, origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32, foot_m: f32) -> f32
fn ri_fall_pos(lip_p: vec3f, lip_vel: vec3f, tau: f32) -> vec3f
fn ri_fall_tau(drop_y: f32, v_down: f32) -> f32
fn ri_impact_ring(r: f32, age: f32, r_drop: f32, v_impact: f32, air: f32, cover: f32) -> vec2f
```

### `shore_resolve.wgsl`
```wgsl
struct SrCam { eye: vec3f, fwd: vec3f, right: vec3f, up: vec3f, tan_half_fov: f32, aspect: f32, near_z: f32, far_z: f32 }
fn sr_project(cam: SrCam, p: vec3f) -> vec3f
fn sr_solid(img: texture_2d<f32>, cam: SrCam, res: vec2f, px: vec2i, water_y: f32) -> vec4f
fn sr_ssr_hit(opaque_tex: texture_2d<f32>, cam: SrCam, res: vec2f, p_water: vec3f, dir_refl: vec3f, max_dist: f32, water_y: f32) -> vec4f
fn sr_fall_reflect_hit(p_water: vec3f, dir_refl: vec3f, lip_center: vec3f, lip_width: f32, lip_vel: vec3f, drop_height: f32) -> vec4f
fn sr_fresnel_water(cos_theta: f32) -> f32
fn sr_apparent_lift_y(eye_y: f32, bed_y: f32, horiz_r: f32) -> f32
fn sr_aa(c: vec3f, w: vec3f, e: vec3f, n: vec3f, s: vec3f, range_c: f32, range_nb: vec4f, med_c: f32, med_nb: vec4f) -> vec3f
```

---

## 4. Recommended Post-Wave-2 Regression Smoke Set

When Wave 2 modifies any of the 7 modules (even additively), re-compile/check this minimal covering set (10 scenes covers 100% of direct and transitive consumers; `monolith_golem/composite.loft` and `monolith_golem/main.loft` share `granite_obsidian.wgsl` with #6):
1. `scenes/continuum_granite_bark_sheet/bark.loft` (`continuum_bark`, `bark_field`, `bark_cut_surface`)
2. `scenes/continuum_cedar_tree/main.loft` (`continuum_bark`, `bark_field`, local `bark_axis` collision check)
3. `scenes/monolith_golem/bark.loft` (`BarkChart` positional ctor, `bark_cut_surface(..., true, false)`)
4. `scenes/continuum_granite_bark_sheet/granite.loft` (`continuum_granite`, `granite_chart_weights`, `continuum_granite_surface`)
5. `scenes/monolith_golem/granite.loft` (`granite_cut_surface`)
6. `scenes/continuum_obsidian_sheet/composite.loft` (`GraniteSurface` via `granite_obsidian.wgsl`)
7. `scenes/sprint1_materials_ab/granite_zoom_ab.loft` (`continuum_granite_surface`, `continuum_granite_direct`)
8. `scenes/stormwall_100k/main.loft` (`continuum_granite_surface` in `world.wgsl`)
9. `scenes/ravine_loft/ravine_loft.loft` (`rooted_sprays`, `habitat_pages` + `habitat_bake`, `canopy_grid` + `canopy_bake`, `shore_resolve`, `river_interface`)
10. `scenes/north_shore_v7/north_shore_v7.loft` (`rooted_sprays`, `habitat_pages` + `habitat_bake`, `canopy_grid` + `canopy_bake`, `shore_resolve`, `river_interface`)
