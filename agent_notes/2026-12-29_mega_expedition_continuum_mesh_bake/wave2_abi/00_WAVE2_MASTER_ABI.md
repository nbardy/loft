# Wave 2 Master ABI & 6-Builder Ownership Contract (`00_WAVE2_MASTER_ABI.md`)

> **Author:** Neon-12 — Wave 2 Master ABI Architect  
> **Anchor Commit:** `72e1bb98` (`HEAD -> main`) · **Status:** **FROZEN FOR WAVE 2 PARALLEL EXECUTION**  
> **Synthesized From:** `00_EXPEDITION_LEDGER.md`, `wave1_astra/{03,04}`, `wave2_abi/{01,02,03}`, `wave1_helium/{22,25,26,27,28,30}`, and direct verification of `stdlib/` and `scenes/fern_bank/` source files.

---

## 0. Non-Negotiable Red-Line Constraints (Applies to ALL 6 Builders)

Every Wave 2 deliverable **MUST** satisfy all 8 hard invariants — any violation blocks merge:

| # | Red Line | Hard Gate | Enforcement Command |
|---:|---|---|---|
| **1** | **Zero Rust Core Edits** | **`0 LOC` modified/added in `crates/`** (also never stage pre-existing Dec-21 dirty files in `crates/loft-passes/src/{cache,lib}.rs`) | `git diff --stat crates/` |
| **2** | **Zero Shared Memory** | **`0 B` `var<workgroup>`** across every new & edited `.wgsl` | `loft check --offline --json` (`workgroup_bytes == 0`) |
| **3** | **100% Determinism** | **`100% det: true`**, `0` atomics, `0` subgroup ops, `0` unordered writes | `loft check --offline --json` (`all det == true`) |
| **4** | **Storage Buffers / Stage** | **`<= 6` storage buffers per shader stage** across every fixture and `scenes/fern_bank/main.loft` | `audit_expedition.py --max-storage 6` |
| **5** | **Zero WGSL Holes** | **`0` template `{{...}}` holes** in all Wave 2 `stdlib/` modules | `loft wgsl-check --forbid-holes` |
| **6** | **Derivative Discipline** | **`0 dpdx / dpdy / fwidth`** inside `aniso_footprint.wgsl`, `continuum_nature_bake.wgsl`, `karst_solid_bake.wgsl`, `karst_mesh_bake.wgsl`, `planar_mirror.wgsl`, `packed_vertex.wgsl`, and all `@compute` entry points | Static check + `loft check --offline` |
| **7** | **Backward Compatibility** | **Zero breaking changes** to any frozen struct, constant, binding, or signature in [`30_compat_regression_manifest.md`](../wave1_helium/30_compat_regression_manifest.md) — all **10 regression smoke scenes** pass `loft check --offline --json` | `tests/wave2_fixtures/run_wave2_gate.sh` |
| **8** | **Zero File Collisions** | **Strictly disjoint file ownership** across `Astra-W2-1..6` (§1); no builder may touch another builder's owned files or `scenes/{ravine_loft,north_shore_v7}/` (Wave 3) | Git path check per worktree |

---

## 1. Disjoint 6-Builder File Ownership Table (`Astra-W2-1..6`)

**ZERO two builders edit or create the same file.** All builders branch cleanly from `72e1bb98` in isolated `cambium` worktrees.

| Builder | Mission Scope | NEW Files Created (Exclusive Owner) | EXISTING Files Edited (Strictly Additive / Bug Fix Only) | Explicit Read-Only Boundaries |
|---|---|---|---|---|
| **`Astra-W2-1`** | **Continuum Nature Pyramid + `aniso_2tap`** | `stdlib/materials/aniso_footprint.wgsl`<br>`stdlib/materials/continuum_nature_pages.wgsl`<br>`stdlib/materials/continuum_nature_bake.wgsl` | `stdlib/textures/bark_wood_study.wgsl`<br>`stdlib/materials/bark_observation.wgsl`<br>`stdlib/materials/continuum_bark.wgsl`<br>`stdlib/materials/continuum_granite.wgsl`<br>`stdlib/materials/habitat_pages.wgsl` | `habitat_bake.wgsl`, `river_interface.wgsl`, `continuum.wgsl`, `moss_study.wgsl`, `granite_observation.wgsl`, `karst.wgsl` |
| **`Astra-W2-2`** | **`64³` M5 Carbonate Solid + Habitat/River Fixes** | `stdlib/materials/karst_solid_bake.wgsl` | `stdlib/materials/habitat_bake.wgsl`<br>`stdlib/materials/river_interface.wgsl` | `habitat_pages.wgsl`, `karst.wgsl`, `bcc_field.wgsl`, `shore_resolve.wgsl` |
| **`Astra-W2-3`** | **`on load` Karst Mesh Baker + 16 B Packed Vertex** | `stdlib/render/packed_vertex.wgsl`<br>`stdlib/geometry/karst_mesh_bake.wgsl` | *(none)* | `stdlib/domains/bedded_rock.wgsl`, `stdlib/domains/rock_bridge.wgsl`, `scenes/fern_bank/packed.wgsl` |
| **`Astra-W2-4`** | **Compound PNW Foliage, Stem Clamp & `fern_bank` Adapters** | `stdlib/botany/compound_foliage.wgsl` | `stdlib/botany/rooted_sprays.wgsl`<br>`stdlib/botany/trunk_relief.wgsl` | `stdlib/botany/{understory,epiphytes,maidenhair,river_bamboo,stream_orchid,ribbon_grass,washed_leaf,cuticle,cambered_leaves}.wgsl` |
| **`Astra-W2-5`** | **Planar Mirror Pass + Configurable Backlit Canopy GI** | `stdlib/render/planar_mirror.wgsl` | `stdlib/lighting/canopy_bake.wgsl`<br>`stdlib/lighting/canopy_grid.wgsl` | `stdlib/render/shore_resolve.wgsl`, `stdlib/lighting/ravine_canopy.wgsl` |
| **`Astra-W2-6`** | **`scenes/fern_bank` `7→6` Fix + Offline Wave 2 Fixtures** | `tests/wave2_fixtures/check_continuum_nature.{loft,wgsl}`<br>`tests/wave2_fixtures/check_karst_solid.{loft,wgsl}`<br>`tests/wave2_fixtures/check_karst_mesh.{loft,wgsl}`<br>`tests/wave2_fixtures/check_compound_foliage.{loft,wgsl}`<br>`tests/wave2_fixtures/check_planar_mirror_gi.{loft,wgsl}`<br>`tests/wave2_fixtures/run_wave2_gate.sh` | `scenes/fern_bank/main.loft`<br>`scenes/fern_bank/settings.wgsl`<br>`scenes/fern_bank/view.wgsl`<br>`scenes/fern_bank/water.wgsl` | All `stdlib/` files (read-only contract verification only), `scenes/{ravine_loft,north_shore_v7}/` |

---

## 2. Global WGSL Namespace, Prefix & Binding Slot Allocation

Because Loft's linker (`naga_link.rs`) erases import aliases into **one flat WGSL namespace** per root shader, every Wave 2 module strictly obeys the following disjoint prefix, import-DAG, and binding-slot contracts.

### 2.1 Verified Zero-Collision Symbol Prefix Registry
*(Verified via `rg` across `stdlib/` at `72e1bb98`: 0 pre-existing collisions.)*

| Module | Owner | Struct / Type Prefixes | Function / Const Prefixes | Module-Scope Bindings |
|---|---|---|---|---|
| `stdlib/materials/aniso_footprint.wgsl` | `W2-1` | `Aniso2Tap`, `AnisoWorldFp` | `aniso_*` | **NONE (0)** |
| `stdlib/materials/continuum_nature_pages.wgsl` | `W2-1` | `CnHit`, `CnStem`, `CnSurface` | `CN_*`, `cn_*`, `MAT_TIER` | `@group(1) @binding(2)` (`Nature`) |
| `stdlib/materials/continuum_nature_bake.wgsl` | `W2-1` | *(reuses above)* | `CN_LEVEL`, `cn_deposit`, `cn_reduce_*` | `@group(2) @binding(2)` (`NatureOut`) |
| `stdlib/textures/bark_wood_study.wgsl` *(edit)* | `W2-1` | `WoodObs` | `wood_observe`, `old_growth_cedar_bark_clean` | **NONE (0)** |
| `stdlib/materials/karst_solid_bake.wgsl` | `W2-2` | `KarstVoxel`, `KarstSolidSample` | `KS_*`, `ks_*` | `@group(1) @binding(3)` (`KarstSolid`), `@group(2) @binding(3)` (`KarstSolidOut`) |
| `stdlib/render/packed_vertex.wgsl` | `W2-3` | `PackedMeshVert`, `PackedVertBounds`, `UnpackedMeshVert` | `PV_*`, `pv_*` | **NONE (0)** |
| `stdlib/geometry/karst_mesh_bake.wgsl` | `W2-3` | `KarstRockSpec`, `KarstAnchor` | `KMB_*`, `kmb_*`, `MESH_TIER` *(NEVER `km_` — reserved by `karst.wgsl`!)* | `@group(1) @binding(4)` (`KarstSpecs`), `@group(1) @binding(5)` (`KarstMeshRead`), `@group(2) @binding(4)` (`KarstMeshOut`) |
| `stdlib/botany/compound_foliage.wgsl` | `W2-4` | `CfPinna`, `CfPlume`, `CfOrganSample` | `CF_*`, `cf_*` | **NONE (0)** |
| `stdlib/render/planar_mirror.wgsl` | `W2-5` | `PmPlane`, `PmView`, `PmHit` | `PM_*`, `pm_*` | **NONE (0)** |
| `stdlib/lighting/canopy_bake.wgsl` *(edit)* | `W2-5` | *(frozen)* | `CG_SUN*`, `CG_BACKLIT_TRANS`, `cg_return_eval_dual`, `cg_return_backlit` | `@group(3) @binding(0..6)` *(frozen)* |
| `stdlib/lighting/canopy_grid.wgsl` *(edit)* | `W2-5` | *(frozen)* | `cg_sky_soft`, `cg_sample_biased` | **NONE (0)** |

### 2.2 Global Storage Binding Map (`<= 6` Storage Buffers / Stage Guaranteed)

| Group / Binding | Read-Only (`@group(1)`) | Read-Write Bake (`@group(2)`) | Notes |
|---|---|---|---|
| `binding(0)` | Scene-owned (`FloraRead` / `Controls` / `ContinuumBank`) | Scene-owned (`FloraOut` / `Controls` / `Counter`) | Legacy scenes untouched |
| `binding(1)` | Scene-owned (`InstRead` / `Mesh` / `ContinuumStatus`) | Scene-owned (`InstOut` / `OutMesh`) | Legacy scenes untouched |
| **`binding(2)`** | **`Nature: array<ContinuumRow>`** (`W2-1`) | **`NatureOut: array<ContinuumRow>`** (`W2-1`) | Never bound simultaneously in one pass |
| **`binding(3)`** | **`KarstSolid: array<KarstVoxel>`** (`W2-2`) | **`KarstSolidOut: array<KarstVoxel>`** (`W2-2`) | Disjoint from `Nature` (`2` vs `3`) |
| **`binding(4)`** | **`KarstSpecs: array<KarstRockSpec>`** (`W2-3`) | **`KarstMeshOut: array<PackedMeshVert>`** (`W2-3`) | Scene `Rings` may reuse `binding(4)` if not baking karst |
| **`binding(5)`** | **`KarstMeshRead: array<PackedMeshVert>`** (`W2-3`) | Scene-owned (`ForksOut`) | Total max storage bindings in any pass `<= 6` |

### 2.3 Critical Linker & Import DAG Rules
1. **Zero Circular Imports (`aniso_footprint.wgsl` is a 0-import leaf):** `aniso_footprint.wgsl` takes raw camera vectors (NOT `SrCam` and NOT `MaterialFootprint`) so both `habitat_pages.wgsl` (imported by compute-only `habitat_bake.wgsl`) and `continuum_nature_pages.wgsl` can import it with zero cycles and zero `shore_resolve.wgsl` dependency.
2. **Duplicate `study_native_texel` / `study_fine_origin` Resolution (`W2-1`):** `bark_observation.wgsl` and `granite_observation.wgsl` both define `study_native_texel` and `study_fine_origin`. `W2-1` moves the body of `study_bark_texel` into `wood_observe()` inside `stdlib/textures/bark_wood_study.wgsl`, keeps `bark_observation.wgsl` as a thin wrapper for legacy `continuum_bark.loft` consumers, and imports **ONLY `granite_observation.wgsl`** (never `bark_observation.wgsl`) into `continuum_nature_bake.wgsl` / `continuum_nature_pages.wgsl`.
3. **Single `continuum_load` Definition (`W2-1`):** `continuum_nature_pages.wgsl` supplies the sole `fn continuum_load(i: u32) -> ContinuumRow { return Nature[i]; }`. `continuum_nature_bake.wgsl` imports `continuum_nature_pages.wgsl`, does **NOT** redefine `continuum_load`, and accesses `NatureOut[idx]` directly via `continuum_pack_texel`/`continuum_unpack_texel` so Naga dead-code-strips `Nature` from compute bake entry points (avoiding same-table read+write aliasing).
4. **Compute Derivative Purity (`W2-1`):** `moss_study.wgsl` contains `dpdx`/`dpdy` inside `moss_finish`/`moss_canopy`/`moss_material`. `continuum_nature_bake.wgsl` must **NEVER** call those raster wrappers — call only pure explicit-differential or Voronoi shoot functions (`moss_sprigs`, `moss_bank`, or v6's pure derivative-free `moss_bed` evaluator) so every `@compute` entry point compiles with `0` derivative ops and `det: true`.
5. **No `understory.wgsl` Path Ambiguity (`W2-4`):** `compound_foliage.wgsl` is a pure self-contained leaf importing only `../noise/value3.wgsl` and `rooted_sprays.wgsl` (for `RsPoint`, `RsBlade`, `RsBranchEnd`, `FloraVertex`, `rs_*`). Its `fern_bank` adapters operate on uniform `CfOrganSample` records so scenes can avoid colliding with `scenes/ravine_loft/understory.wgsl`.

---

## 3. Frozen WGSL Struct & Function Signatures (Per Builder)

### 3.1 `Astra-W2-1` — `aniso_footprint.wgsl`, `continuum_nature_pages.wgsl`, `continuum_nature_bake.wgsl` & Additive Material Upgrades

#### A. `stdlib/materials/aniso_footprint.wgsl` *(NEW · 0 imports · 0 bindings · 0 `dpdx`/`dpdy` · `det: true`)*
```wgsl
// SPDX-License-Identifier: Apache-2.0
// Zero dpdx/dpdy/fwidth. Identical in @fragment, @compute, and ray/BVH kernels.

struct Aniso2Tap {
    lod: f32,          // [0, max_lod] isotropic mip matching L_eff = max(L_min, L_maj / max_aniso)
    major_tx: f32,     // L_maj in level-0 texels (for Nyquist / variance accounting)
    eff_tx: f32,       // L_eff in level-0 texels (for minor-anchored slope fade)
    delta_st: vec2f,   // half-offset in [0,1) normalized tile coords along major axis (0 if iso)
}

struct AnisoWorldFp {
    dx_m: vec3f,       // world tangent-plane differential per +1 screen X px
    dy_m: vec3f,       // world tangent-plane differential per +1 screen Y px
    width_m: f32,      // major axis length in metres
    min_axis_m: f32,   // cancellation-free minor axis length in metres (det^2 / lam_max)
}

// Cancellation-free 2x2 SVD + variance-matched 2-tap offset (1/sqrt(12) = 0.28867513).
// At max_aniso == 2.0 (binding), delta_tx == 0.25 * l_maj (exact box-midpoint & Nyquist notch).
fn aniso_ellipse_2tap(tx: vec2f, ty: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32) -> Aniso2Tap

// Form A: exact pixel-to-chart Jacobian from pinhole camera + analytic tangents (Pu, Pv).
// Handles cylindrical/flared/tapered/curved trunks with ZERO atan2 seam discontinuity.
fn aniso_from_tangents(
    cam_eye: vec3f, cam_fwd: vec3f, cam_right: vec3f, cam_up: vec3f,
    tan_half_fov: f32, near_z: f32, view_size: vec2f,
    p: vec3f, pu: vec3f, pv: vec3f,
    tex_per_unit: vec2f, tex_dim: f32, max_aniso: f32, max_lod: f32
) -> Aniso2Tap

// Form B: exact world tangent-plane footprint (Px, Py) for triplanar/biplanar & Continuum.
fn aniso_world_fp(
    cam_eye: vec3f, cam_fwd: vec3f, cam_right: vec3f, cam_up: vec3f,
    tan_half_fov: f32, near_z: f32, view_size: vec2f,
    p: vec3f, n_geo: vec3f
) -> AnisoWorldFp
```

#### B. `stdlib/textures/bark_wood_study.wgsl` & `stdlib/materials/bark_observation.wgsl` *(ADDITIVE EDITS)*
```wgsl
// Added to stdlib/textures/bark_wood_study.wgsl (no collision with granite_observation.wgsl):
struct WoodObs {
    color: vec3f,
    slope: vec2f,
    height_m: f32,
    r4: f32,
    phase: vec2f,
}

// Moss-free cedar face variant (identical to old_growth_cedar_bark_face with crevice moss weight = 0.0)
// so ecological moss is placed exclusively by scene/habitat shading.
fn old_growth_cedar_bark_clean(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace

// Exact body of study_bark_texel returning self-contained WoodObs.
// finish == 0u: old_growth_cedar_bark_face (legacy parity); finish == 4u: old_growth_cedar_bark_clean.
fn wood_observe(uv_m: vec2f, fp_m: f32, finish: u32) -> WoodObs
```
- `stdlib/materials/bark_observation.wgsl`: `study_bark_texel` delegates to `wood_observe(uv_m, fp_m, finish)` and converts `WoodObs -> StudyObservation` identically; `study_native_texel` and `study_fine_origin` remain untouched for legacy `continuum_bark.loft` consumers.
- `stdlib/materials/continuum_bark.wgsl` *(additive)*:
  - Guard `continuum_bark_cylinder(p, radius_m)` cap pole (`let r_xz = length(p.xz);` fallback tangent `(1,0,0)` when `r_xz < 1e-6` — prevents cap `NaN`).
  - Export pure helpers `fn bark_furrows_periodic(uv_m: vec2f, span_m: vec2f, fp_m: f32, seed: u32, depth: f32) -> BarkCut` and `fn bark_cedar_compose_calibrated(fiber: vec3f, f: BarkCut, weather: f32, flakes: vec3f, growth_moss: f32) -> vec4f` (using calibrated PNW bast `(0.135, 0.052, 0.022)..(0.245, 0.098, 0.041)` and silver rind `(0.165, 0.162, 0.156)..(0.265, 0.262, 0.254)` — **fixing the mauve `B > G` bug** without breaking legacy `bark_cut_surface`!).
- `stdlib/materials/continuum_granite.wgsl` *(additive)*:
  - Export pure helper `fn granite_compose_unfolded(obs: ContinuumTexel, ng: vec3f, dressed: bool, quarry_m: f32) -> ContinuumTexel` preserving all 7 existing consumer scenes unchanged.

#### C. `stdlib/materials/habitat_pages.wgsl` *(ADDITIVE EDIT)*
- Add `//@import "aniso_footprint.wgsl"` at top.
- Freeze ALL existing structs (`HpSample`, `HpWorldSample`, `HpChannels`), constants (`HP_MIN_R4`, `HP_PAD`), and signatures (`hp_period`, `hp_footprint`, `hp_uv`, `hp_lookup`, `hp_read`, `hp_read_biplanar`, `hp_habitat`, `hp_fresnel`, `hp_ggx`, `hp_lit`).
- In `hp_lit`: soften binary `step(0.0, dot(n_geo, l))` to `smoothstep(-0.04, 0.06, dot(n_geo, l))` (universal micro-horizon improvement).
- Add strictly additive zero-derivative 2-tap anisotropic readers + dry grazing sheen helper:
```wgsl
fn hp_tap_level(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                kind: u32, level: u32, st_raw: vec2f, delta_st: vec2f) -> HpChannels
fn hp_lookup_aniso2(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                    kind: u32, chart_m: vec2f, tap: Aniso2Tap) -> HpChannels
fn hp_read_aniso2(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                  kind: u32, chart_m: vec2f, tap: Aniso2Tap) -> HpSample
fn hp_read_biplanar_aniso2(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                           kind: u32, p_rest: vec3f, n_geo: vec3f, v_dir: vec3f,
                           fp: AnisoWorldFp, slope_scale: f32) -> HpWorldSample
fn hp_lit_sheen(m: HpSample, n_shaded: vec3f, n_geo: vec3f, v: vec3f, l: vec3f,
                direct_rgb: vec3f, indirect_rgb: vec3f, sky_rgb: vec3f,
                sky_open: f32, wet_shelf: vec3f, sheen_rgb: vec3f, sheen_rough: f32) -> vec3f
```

#### D. `stdlib/materials/continuum_nature_pages.wgsl` *(NEW · runtime reader + material composition)*
**Storage Layout (`MAT_TIER ∈ {0, 1, 2}`):**
- `N = 256u << MAT_TIER` (`256`, `512`, `1024`), `Chain = (4u * N * N - 1u) / 3u` (`87,381`, `349,525`, `1,398,101` rows/slot, `20 B/row`).
- **Standard 4-Slot Atlas (`CN_SLOT_*`):**
  - `CN_SLOT_BARK = 0u` (`1.024 × 1.024 m`, calibrated PNW cedar/redwood bark + doubly-periodic furrows, `GAIN = 0.50`)
  - `CN_SLOT_GRANITE = 1u` (`0.768 × 0.768 m`, coastal/Aji granite crystal + grain moments, `GAIN = 0.50`)
  - `CN_SLOT_KARST = 2u` (`0.512 × 0.512 m`, weathered karst limestone bedding/grit moments, `GAIN = 0.50`)
  - `CN_SLOT_MOSS = 3u` (`0.256 × 0.256 m`, v6 `moss_bed` Voronoi shoot mat over dark humus peat, olive-gold, `GAIN = 0.50`)
- Table capacities: 4-slot full nature (North Shore) = `4u * Chain` (`6.67 MiB` @ T0 / `26.67 MiB` @ T1 / `106.67 MiB` @ T2); 2-slot gorge (Ravine: slots `2,3` remapped or `2u * Chain`) = `3.33 MiB` @ T0 / `13.33 MiB` @ T1.

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Imports: aniso_footprint.wgsl, continuum.wgsl, ../noise/{value3,grad_deriv,ridged_spectra,bcc_field}.wgsl,
//          ../textures/{micro_filter,micro_atoms,study_observation,bark_wood_study,granite_study}.wgsl,
//          dfg_lut.wgsl, openpbr.wgsl, micro_surface.wgsl, granite_observation.wgsl,
//          continuum_bark.wgsl, continuum_granite.wgsl, karst.wgsl, habitat_pages.wgsl
// NEVER import bark_observation.wgsl (avoids study_native_texel/study_fine_origin collision).

override MAT_TIER: u32 = 1u;

const CN_SLOT_BARK: u32 = 0u;
const CN_SLOT_GRANITE: u32 = 1u;
const CN_SLOT_KARST: u32 = 2u;
const CN_SLOT_MOSS: u32 = 3u;
const CN_GAIN: f32 = 0.50;

@group(1) @binding(2) var<storage, read> Nature: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return Nature[i]; }

fn cn_side() -> u32 { return 256u << MAT_TIER; }
fn cn_max_mip() -> u32 { return 8u + MAT_TIER; }
fn cn_chain_len() -> u32 { let n = cn_side(); return (4u * n * n - 1u) / 3u; }
fn cn_mip_offset(slot: u32, mip: u32) -> u32 {
    let n = cn_side();
    let d = n >> mip;
    return slot * cn_chain_len() + (n * n - d * d) * 4u / 3u;
}
fn cn_slot_span_m(slot: u32) -> vec2f // (1.024, 0.768, 0.512, 0.256)
fn cn_world_fp_to_mf(w: AnisoWorldFp) -> MaterialFootprint

struct CnHit {
    p_m: vec3f,
    ng: vec3f,
    fp: MaterialFootprint,
    seed: u32,
    clearance_m: f32,
    moisture: f32,
    retention: f32,
}

struct CnStem {
    lps: vec3f,          // (arc_u_m, height_v_m, local_radius_m)
    d_lps: mat2x3f,      // analytic surface tangents (Pu, Pv) in world metres
    reference_m: f32,    // basal circumference 2*pi*r0 in metres
    columns: u32,        // mesh sector count (for Nyquist safety)
    collar: BarkCut,     // optional macro collar / wound / flute cut
    redwood: bool,       // true = Coast Redwood, false = Western Red Cedar
}

struct CnSurface {
    albedo: vec3f,       // absolute linear RGB
    ao: f32,             // unified single-counted cavity AO (NEVER multiply twice!)
    normal: vec3f,       // world-space unit shading normal
    rough: f32,          // 4th-moment energy-conserving perceptual roughness
    height_m: f32,       // physical relief height in metres
    pore: f32,           // opening / porosity [0, 1]
    moss: f32,           // resolved moss coverage [0, 1]
    flake_n: vec3f,      // granite mica flake normal (ng for non-granite)
    flake_area: f32,     // granite mica flake projected area (0 for non-granite)
}

// 2-tap anisotropic linear-moment reader (zero dpdx/dpdy, exact raw 1st & 2nd moments):
fn cn_read_mip(slot: u32, uv: vec2f, mip: u32) -> ContinuumTexel
fn cn_read(slot: u32, uv: vec2f, dx_tex: vec2f, dy_tex: vec2f) -> ContinuumTexel

// Material evaluators (all outputs in continuum_surface_frame(hit.ng), absolute linear RGB):
fn cn_bark(hit: CnHit, stem: CnStem) -> ContinuumTexel
fn cn_granite(hit: CnHit, dressed: bool, quarry_m: f32) -> ContinuumTexel
fn cn_karst(hit: CnHit, joint: vec4f, d_joint: vec2f) -> ContinuumTexel
fn cn_moss(hit: CnHit, cover: f32) -> ContinuumTexel

// Final linear-moment reconstruction + moss blend + optional OpenPBR Zeltner LTC velvet sheen:
fn cn_finish(hit: CnHit, base: ContinuumTexel, pad: ContinuumTexel,
             cover: f32, flake_area: f32, flake_n: vec3f) -> CnSurface
```

#### E. `stdlib/materials/continuum_nature_bake.wgsl` *(NEW · `on load` compute baker · `0 B` shmem · `100% det: true`)*
```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "continuum_nature_pages.wgsl"
// DO NOT redefine continuum_load; read/write NatureOut directly in compute passes.

override CN_LEVEL: u32 = 1u;   // used by generic cn_reduce_level_cs when specialized
override CN_SLOTS: u32 = 4u;   // 4u = full nature (bark, granite, karst, moss); 2u = karst+moss

@group(2) @binding(2) var<storage, read_write> NatureOut: array<ContinuumRow>;

// Torus-periodic level-0 donor evaluators (pure, 0 dpdx/dpdy):
fn cn_bake_bark_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel
fn cn_bake_granite_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel
fn cn_bake_karst_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel
fn cn_bake_moss_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel   // v6 3x3 Voronoi shoot mat + dark humus peat

// Compute entry points (dispatch z = slot index 0..CN_SLOTS-1):
@compute @workgroup_size(8, 8, 1) fn cn_deposit(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(8, 8, 1) fn cn_reduce_level_cs(@builtin(global_invocation_id) gid: vec3u)

// Fixed-level unrolled reduction entry points (for schedules without per-pass override specialization;
// each checks `dst <= cn_max_mip()` and early-returns cleanly for MAT_TIER = 0/1/2):
@compute @workgroup_size(64, 1, 1) fn cn_reduce_1(@builtin(global_invocation_id) gid: vec3u)
// ... through cn_reduce_10 (covers up to 1024x1024 @ MAT_TIER = 2)
```

---

### 3.2 `Astra-W2-2` — `karst_solid_bake.wgsl` (`64³` M5 Solid) + `habitat_bake.wgsl` & `river_interface.wgsl` Fixes

#### A. `stdlib/materials/karst_solid_bake.wgsl` *(NEW · `2.2857 MiB` packed `vec2u` pyramid · `0 B` shmem · `100% det: true` · `0` `dpdx`/`dpdy`)*
- **Capacity:** `299,593` `KarstVoxel` rows (`262,144 + 32,768 + 4,096 + 512 + 64 + 8 + 1` = `2,396,744 B` = **`2.2857 MiB`**).
- **Bit layout (`64 bits/voxel`):**
  - `w0`: `[31..22: B (10b) | 21..12: G (10b) | 11..0: R_norm (12b, [-0.50, 1.20])]` (`unorm12` cuts wet raking specular noise 9.5× to `0.066°` RMS!)
  - `w1`: `[31..26: lost_q (6b, sqrt(lost_0) ∈ [0,1.5]) | 25..18: ochre (8b) | 17..10: D (8b) | 9..0: I (10b)]`
- **Nyquist-safe periodic `64³` M5 periods:** `B = 4`, `F = 21` (`+0.572`), `S = 29`, `V = 9` (fault ramp `0.004..0.145`, area-attenuated `0.86`), `A = 23` (cement ramp `0.055..0.340`). Preserves M5 duality invariant (`joint -> fill`: `ΔR = +0.44381`, `ΔG = +0.64`).

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "../noise/bcc_field.wgsl"
//@import "karst.wgsl"

const KS_DIM0: u32 = 64u;
const KS_TOTAL_VOXELS: u32 = 299593u;
const KS_DEFAULT_TILE_M: f32 = 0.512; // 8 mm/voxel at mip 0

struct KarstVoxel { w0: u32, w1: u32 }

struct KarstSolidSample {
    r: f32,            // decoded relief height in [-0.50, 1.20]
    g: f32,            // cavity visibility / micro-AO [0, 1]
    b: f32,            // mineral grain / tonal fabric [0, 1]
    inclusion: f32,    // calcite / quartz vein mask I [0, 1]
    dissolution: f32,  // porosity / moisture propensity D [0, 1]
    ochre: f32,        // iron / joint-edge stain [0, 1]
    lost_0: f32,       // base-voxel-normalized unresolved slope variance
    grad_ws: vec3f,    // exact analytic world-space gradient (1/m)
}

@group(1) @binding(3) var<storage, read> KarstSolid: array<KarstVoxel>;
@group(2) @binding(3) var<storage, read_write> KarstSolidOut: array<KarstVoxel>;

fn ks_offset(mip: u32) -> u32
fn ks_idx(c: vec3u, mip: u32) -> u32
fn ks_pack(r_norm: f32, g: f32, b: f32, inclusion: f32, d: f32, ochre: f32, lost_0: f32) -> KarstVoxel
fn ks_unpack(v: KarstVoxel) -> KarstSolidSample // grad_ws = vec3f(0)

// Exact 8-load factored-Horner trilinear value + analytic gradient at integer mip m:
fn ks_sample_mip(u: vec3f, mip: u32, tile_m: f32, basis: mat3x3f) -> KarstSolidSample

// Footprint-filtered single/dual-mip lookup (0.30..0.70 deadzone => avg 11.2 loads/px) +
// optional live bcc_noise C2 micro-relief octave when fp_m < 0.008 m:
fn ks_sample_grad(p_ws: vec3f, origin_ws: vec3f, basis: mat3x3f, tile_m: f32,
                  fp_m: f32, seed: u32) -> KarstSolidSample

// Complete normal + energy-conserving roughness + 0-load micro-horizon occlusion:
fn ks_apply_surface(s: KarstSolidSample, n_geo: vec3f, amp_m: f32, tile_m: f32,
                    base_rough: f32, sun_dir: vec3f) -> vec4f // (n_shaded.xyz, rough)
fn ks_micro_horizon(s: KarstSolidSample, amp_m: f32, sun_dir: vec3f) -> f32

// One-time `on load` compute bake entry points (0 B shmem, 100% det: true):
// Dispatch: ks_bake_l0 -> (16, 16, 16) @ (4, 4, 4) = 64^3
//           ks_reduce_m1 -> 512, m2 -> 64, m3 -> 8, m4 -> 1, m5 -> 1, m6 -> 1 @ (64, 1, 1)
@compute @workgroup_size(4, 4, 4)  fn ks_bake_l0(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m1(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m2(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m3(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m4(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m5(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m6(@builtin(global_invocation_id) id: vec3u)
```

#### B. `stdlib/materials/habitat_bake.wgsl` *(SURGICAL BUG FIXES — Bindings & Entry Points Frozen)*
1. **`hp_moss` (`L109-110`):** Eliminate `3:1` directional smear (`vec2i(96, 32)` / `vec2i(112, 40)`) → isotropic `vec2i(64, 64)` blended with 37°-rotated `vec2i(96, 96)` (`qr = vec2f(0.8*q.x - 0.6*q.y, 0.6*q.x + 0.8*q.y)`).
2. **`hp_karst` (`L66`):** Sharpen mineral grit `0.10*(grit-0.5) + 0.052*(quartz-mica)` → `0.16*(grit-0.5) + 0.095*(quartz-mica)`.
3. **`hp_delta` / `hp_reduce` (`L189-225`):**
   - Fix `2:1` vertical bark slope error by normalizing `hp_delta` derivatives with `hp_period(kind)` (`period.x / period.y` aspect correction).
   - Tighten rock slope damping `k_damp = select(0.009, 0.0035, kind == 0u)` in `hp_m2`.
   - Include `kind == 1u` (bark) in fractal mip retention (`kind <= 2u`).
4. Preserve `@group(3) @binding(0..3)`, `hp_seed`, `hp_filter`, and `2000×272` atlas layout identically.

#### C. `stdlib/materials/river_interface.wgsl` *(SURGICAL BUG FIXES — All Signatures & Structs Frozen)*
1. **`ri_wet_shelf` (`L37`):** Replace hard `step(0.0, h_above_water)` with `smoothstep(0.0, 0.025, h_above_water)` (eliminates the `cam1` pale waterline sliver).
2. **`ri_caustic` (`L165, 178, 191, 206`):**
   - Keep `if (l.y <= 0.0) { return 0.0; }`, split `if (bed.valid == 0.0 || bed.h <= bed_p.y) { return 1.0; }`.
   - Line `178`: return neutral `1.0` (not `0.0`) on steep-ripple/non-converged Newton steps.
   - Line `191`: replace binary `if (dot(n_bed, t) >= 0.0) { return 0.0; }` with smooth `let face = smoothstep(-0.02, 0.08, -dot(n_bed, t));` multiplied into `trust` (returns neutral `1.0` as `trust -> 0`).
   - Line `206`: final fallback `return 1.0;`.

---

### 3.3 `Astra-W2-3` — `packed_vertex.wgsl` & `karst_mesh_bake.wgsl` (`on load` Fixed-Topology Baker)

#### A. `stdlib/render/packed_vertex.wgsl` *(NEW · 0 imports · 0 bindings · 0 `dpdx`/`dpdy` · `det: true`)*
Promotes `scenes/fern_bank/packed.wgsl` into a reusable, scene-parameterized 16-byte vertex codec (`29.7%` VRAM savings on `MESH_TIER = 2`):
- **Bit layout (`PackedMeshVert = vec4u`, 16 bytes):**
  - `x`: `u20` quantized `pos.x` + `u12` octahedral `n.x`
  - `y`: `u20` quantized `pos.y` + `u12` octahedral `n.y`
  - `z`: `u20` quantized `pos.z` + `u11` `uv.x` (`bits 20..30`) + **`tag` bit 20 (`bit 31`)**
  - `w`: `u20` `tag` low 20 bits + `u11` `uv.y` (`bits 20..30`) + **`tag` bit 21 (`bit 31`)** (exact 22-bit tag without `uv.y` bit-10 corruption!)

```wgsl
// SPDX-License-Identifier: Apache-2.0
struct PackedMeshVert { x: u32, y: u32, z: u32, w: u32 }

struct PackedVertBounds {
    origin: vec3f,     // AABB center in world metres (default vec3f(0.0))
    inv_span: f32,     // 1.0 / (2.0 * half_extent_m); e.g. 1.0 / 32.768 => 31.25 um precision
}

struct UnpackedMeshVert {
    p: vec3f,
    n: vec3f,
    uv: vec2f,
    tag: u32,          // 22-bit [0 .. 4,194,303]
}

fn pv_default_bounds() -> PackedVertBounds // origin=(0,0,0), inv_span=1.0/32.768
fn pv_oct_pack12(n: vec3f) -> vec2u        // 12-bit per axis [0..4095]
fn pv_oct_unpack12(q: vec2u) -> vec3f
fn pv_pack(v: UnpackedMeshVert, b: PackedVertBounds) -> PackedMeshVert
fn pv_unpack(raw: PackedMeshVert, b: PackedVertBounds) -> UnpackedMeshVert
```

#### B. `stdlib/geometry/karst_mesh_bake.wgsl` *(NEW · `@compute on load` · `0` atomics · `0 B` shmem · `100% det: true`)*
Wraps read-only `stdlib/domains/bedded_rock.wgsl` + `stdlib/domains/rock_bridge.wgsl` + `stdlib/render/packed_vertex.wgsl`. Uses prefix **`kmb_`** (NEVER `km_`).

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "../domains/bedded_rock.wgsl"
//@import "../domains/rock_bridge.wgsl"
//@import "../render/packed_vertex.wgsl"

override MESH_TIER: u32 = 1u; // 0 = M4-120 (res 6/10), 1 = M4-60 Hero (res 8/12), 2 = Ultra (res 12/24)

const KMB_FLAG_BRIDGE: u32   = 1u; // 0 = bedded_rock cube-sphere boulder, 1 = pierced rock_bridge (96x64)
const KMB_FLAG_OVERHANG: u32 = 2u; // apply det=1 overhang shear Jacobian (`kmb_shear_overhang`)
const KMB_FLAG_HERO: u32     = 4u; // use tier hero resolution vs secondary resolution
const KMB_BRIDGE_VERTS: u32  = 36864u; // 96 * 64 * 6

struct KarstRockSpec {
    center_yaw: vec4f,         // xyz = world center (m), w = yaw (rad)
    radii_form: vec4f,         // xyz = radii/scale (m), w = bedrock form [0..3]
    meta: vec4u,               // x = seed, y = flags (KMB_FLAG_*), z = material_tag, w = vertex_offset
    overhang: vec4f,           // xyz = shear dir & steepness (amp, y0, z_freq), w = overhang_amount
}

struct KarstAnchor {
    p: vec3f,
    n: vec3f,
    joint: vec4f,              // bedrock_joint() or bridge seam mask (for staining & moss gating)
}

@group(1) @binding(4) var<storage, read> KarstSpecs: array<KarstRockSpec>;
@group(1) @binding(5) var<storage, read> KarstMeshRead: array<PackedMeshVert>;
@group(2) @binding(4) var<storage, read_write> KarstMeshOut: array<PackedMeshVert>;

// Tier-aware deterministic resolution (boulder vertices = 36 * res * res):
fn kmb_boulder_res(hero: bool) -> u32      // T0: (6, 10), T1: (8, 12), T2: (12, 24)
fn kmb_spec_vert_count(spec: KarstRockSpec) -> u32

// Pure world-space vertex & exact barycentric flora-seating evaluators (zero table read needed):
fn kmb_shear_overhang(v: BedrockVertex, overhang: vec4f, seed: u32) -> BedrockVertex
fn kmb_eval_boulder_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_bridge_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_spec_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_anchor(spec: KarstRockSpec, face: u32, uv: vec2f) -> KarstAnchor

// One-time `on load` compute baker (writes fixed-topology watertight triangles into KarstMeshOut):
// Dispatch: ceil(total_verts / 64) workgroups. Reads KarstSpecs[spec_id] by linear prefix scan or
// direct 2D dispatch (x = local_v / 64, y = spec_index) — 0 atomics, 0 B shmem!
@compute @workgroup_size(64, 1, 1) fn kmb_bake_packed_cs(@builtin(global_invocation_id) gid: vec3u)
```
*Note on 2D dispatch:* `gid.y` indexes `spec = KarstSpecs[gid.y]` directly (`O(1)` lookup, zero binary search, zero atomics!), `local_v = gid.x`; if `local_v < kmb_spec_vert_count(spec)`, write `KarstMeshOut[spec.meta.w + local_v] = pv_pack(kmb_eval_spec_vertex(local_v, spec), pv_default_bounds())`.

---

### 3.4 `Astra-W2-4` — `compound_foliage.wgsl` + Additive `rooted_sprays.wgsl` & `trunk_relief.wgsl`

#### A. `stdlib/botany/compound_foliage.wgsl` *(NEW · 0 bindings · `0 B` shmem · `100% det: true`)*
Imports ONLY `../noise/value3.wgsl` and `rooted_sprays.wgsl`. Zero diamond leaves (`rs_diamond` / inflated `rs_fold`), zero sub-pixel dotted stems, exact `FloraVertex` (32 B) compatibility.

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "../noise/value3.wgsl"
//@import "rooted_sprays.wgsl"

const CF_FERN_TEETH: f32 = 0.31;
const CF_SALAL_GAMMA: f32 = 0.67846; // exact ovate peak at s = 0.36
const CF_SALAL_BETA: f32  = 0.78;
const CF_STEM_MIN_PX: f32 = 0.75;    // r_draw >= 0.75 * pixel_m (diameter >= 1.50 px > sqrt(2))
const CF_STEM_MAX_R_M: f32 = 0.018;

// --- Prototype A: Serrated Western Sword Fern (Polystichum munitum) ---
// Forward-swept 2-harmonic asymmetric saw teeth (teeth=0.31) + acroscopic basal auricle +
// closed-form analytic partials (1x eval vs 5x in rs_grid).
fn cf_sword_pinna(b: RsBlade, hand: f32, droop: f32, roll: f32, teeth: f32,
                  n_teeth: f32, uv: vec2f) -> RsPoint
// Near (2x6, N=3, 312 q/frond) or Mid (2x2/2x3 curved strip, 60..84 q/frond; zero rs_fold diamonds):
fn cf_sword_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32,
                  cell: u32, corner: vec2f, mid_tier: bool) -> RsPoint
// Fragment/shadow tooth alpha cutout for mid_tier (preserves solid central midrib |x|<0.16):
fn cf_fern_tooth_alpha(uv: vec2f, hand: f32, teeth: f32, n_teeth: f32, aa: f32) -> f32

// --- Prototype B: Drooping Cedar Fan-Plume (Thuja plicata) & Redwood Comb ---
// Exact 37 quads/spray parity (9 stem + 4 * (1 arm + 2x3 catenary drooping fan-plume)):
fn cf_cedar_plume(root: vec3f, axis: vec3f, wing: vec3f, len: f32, hand: f32,
                  seed: u32, uv: vec2f) -> RsPoint
fn cf_cedar_spray(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// Analytic herringbone cedar scale-spray cutout (with distance-compensated dist_fade solid floor):
fn cf_cedar_scale_mask(uv: vec2f, seed: u32, aa: f32) -> f32

// Exact 25 quads/bough parity (9 stem + 8 * 1x2 curved redwood needle strip):
fn cf_redwood_bough(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn cf_redwood_needle_mask(uv: vec2f, aa: f32) -> f32

// --- Prototype C: Ovate Gull-Wing Salal (Gaultheria shallon) ---
// Ovate envelope peaking at s=0.36 + impressed central midrib dip (concave 2-col or gull-wing 4-col):
fn cf_salal_leaf(b: RsBlade, seed: u32, uv: vec2f, four_col: bool) -> RsPoint
fn cf_salal_cane(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// Analytic gull-wing midrib derivative c'(x) for fragment normal perturbation (0 extra verts!):
fn cf_salal_midrib_grad(x: f32) -> f32

// --- Distance-Compensated Anti-Dotting Stem Width Clamp (Zero FloraVertex ABI Breakage) ---
// Recovers true r_phys from ring mate vertex `corner_id ^ 1u` (1/sqrt(3) for 3-side, 1/sqrt(2) for 4-side).
// Returns vec4f(p_clamped.xyz, coverage_ratio in (0, 1]). NEVER call in shadow pass!
fn cf_clamp_stem_width(
    p: vec3f, n: vec3f, axis: vec3f, p_mate: vec3f,
    organ: u32, cam_eye: vec3f, cam_fwd: vec3f, tan_half_fov: f32, near_z: f32, res_y: f32
) -> vec4f

// Explicit r_phys overload (for callers that unpack r_phys from attr.z or analytical tubes):
fn cf_clamp_stem_width_explicit(
    p: vec3f, n: vec3f, axis: vec3f, r_phys: f32,
    cam_eye: vec3f, cam_fwd: vec3f, tan_half_fov: f32, near_z: f32, res_y: f32,
    px_radius_mult: f32
) -> vec4f

// Energy-conserving opaque brightness lift so clamped distant stems never darken into black wires:
fn cf_stem_coverage_lift(rho: vec3f, cov: f32, ambient_fill: vec3f) -> vec3f

// --- Clean Adapters for `fern_bank` Stateless Botany Modules ---
// Uniform shading payload bridging understory/epiphytes/maidenhair/river_bamboo/stream_orchid/
// ribbon_grass/washed_leaf + cuticle into FloraVertex or ProcInst pipelines without naming clashes:
struct CfOrganSample {
    albedo: vec3f,
    transmission: vec3f,
    rough: f32,
    slope: vec2f,       // tangent-space vein/cuticle slope perturbation
    film: f32,          // wet dielectric coat weight [0, 1]
    velvet: f32,        // bryophyte/star-moss velvet rim weight [0, 1]
}

fn cf_pack_proc_vertex(p: vec3f, n: vec3f, axis: vec3f, uv: vec2f,
                       organ: u32, key16: u32, hi8: u32, params: vec4f) -> FloraVertex
fn cf_shade_thin_leaf(s: CfOrganSample, n_s: vec3f, v: vec3f, sun_dir: vec3f,
                      sun_rgb: vec3f, ind_front: vec3f, ind_back: vec3f) -> vec3f
```

#### B. `stdlib/botany/rooted_sprays.wgsl` & `stdlib/botany/trunk_relief.wgsl` *(STRICTLY ADDITIVE EDITS)*
- `rooted_sprays.wgsl`: Add ONLY `fn rs_limb_n(a: RsBranchEnd, b: RsBranchEnd, face: u32, sides: u32, corner: vec2f) -> RsPoint` (enables 6-sided hexagonal primary limbs while leaving `rs_limb` and every other symbol byte-for-byte compatible!).
- `trunk_relief.wgsl`: Add ONLY `fn redwood_fluted_bark_displacement(angle_rad: f32, height_m: f32, radius_m: f32, seed: u32) -> vec2f` (5–7 buttress lobes, anastomosing flat-topped plates + V-clefts strictly band-limited `<= 22` cyc/rev vs 96-sector Nyquist `48`, returning `vec2f(radial_disp_m, v_cleft_mask)`; leaves `cedar_fluted_bark_displacement` unchanged!).

---

### 3.5 `Astra-W2-5` — `planar_mirror.wgsl` & Upgraded `canopy_bake.wgsl` / `canopy_grid.wgsl`

#### A. `stdlib/render/planar_mirror.wgsl` *(NEW · 0 bindings · 0 entry points · 0 `dpdx`/`dpdy` · `0 B` shmem · `100% det: true`)*
Imports ONLY `shore_resolve.wgsl` (reusing `SrCam` and `sr_project`). Supports both `OPTICS_TIER = 1` (`640×360` M4) and `OPTICS_TIER = 2` (`960×540` / `3/4`-res RTX) via the caller's target extent (`view * 0.5` or `view * 0.75`).

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "shore_resolve.wgsl"

const PM_CLIP_MARGIN: f32   = 0.02;
const PM_MAX_UV_OFFSET: f32 = 0.06;
const PM_SKY_DIST: f32      = 24.0;

struct PmPlane { n: vec3f, d: f32 } // unit airward n (n.y > 0), signed dist = dot(n, p) + d
struct PmView  { cam: SrCam, plane: PmPlane, guard: vec2f }
struct PmHit   { rgb: vec3f, confidence: f32, path: f32, error: f32, uv: vec2f }

fn pm_plane_horiz(water_y: f32) -> PmPlane
fn pm_plane_slope_z(b: f32, c: f32) -> PmPlane
fn pm_signed_dist(pl: PmPlane, p: vec3f) -> f32
fn pm_reflect_pos(pl: PmPlane, p: vec3f) -> vec3f
fn pm_reflect_dir(pl: PmPlane, v: vec3f) -> vec3f

// Householder reflection of ALL 3 SrCam axes (det H = -1; requires cull: none).
// Guarantees exact identity: sr_project(pm_mirror_cam(cam, pl), p) == sr_project(cam, R(p)).
fn pm_mirror_cam(cam: SrCam, pl: PmPlane) -> SrCam
fn pm_view(cam: SrCam, pl: PmPlane, guard: vec2f) -> PmView
fn pm_ray(cam: SrCam, uv: vec2f) -> vec3f
fn pm_ray_guarded(v: PmView, uv: vec2f) -> vec3f

// Exact WebGPU StandardZeroToOne [0, 1] Lengyel oblique near-plane projection (no row3 sub!).
// Safely falls back to standard projection when c.w >= -0.15 || cq <= 0.05.
fn pm_project_oblique(m_cam: SrCam, pl: PmPlane, p_world: vec3f, use_oblique: bool) -> vec4f

// Guard-band projection (e.g. guard = vec2f(1.16, 1.22)) for parallax-iterated mirror depth:
fn pm_clip_guarded(v: PmView, p_world: vec3f) -> vec4f

// Depth-gated 2x2 bilinear gather from MirrorHdr (rgba16f: rgb = linear HDR, a = radial dist, 0 = sky):
fn pm_gather_gated(mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane,
                   uv: vec2f, d_water: f32, d_ref: f32) -> vec4f

// Virtual-hit ripple-distorted lookup + unperturbed fallback + plane-residual & border fades:
fn pm_sample_mirror(mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane,
                    p_water: vec3f, n_wave: vec3f, v_to_eye: vec3f, wave_grad: vec2f) -> vec4f

// Optional MirrorDepth iterative parallax tracer (zero dpdx/dpdy) for guarded views:
fn pm_trace_depth(v: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
                  p: vec3f, r: vec3f, iterations: u32) -> PmHit

// Two-leg reflection/mist unity: composites reflected mist/waterfall leg BEFORE Fresnel,
// then applies primary eye-to-water mist leg ONCE after Fresnel.
fn pm_two_leg_composite(water_body_rgb: vec3f, reflected_surf_rgb: vec3f,
                        refl_leg_rgb: vec3f, refl_leg_tr: f32, fresnel: f32,
                        eye_air_rgb: vec3f, eye_air_tr: f32) -> vec3f
```

#### B. `stdlib/lighting/canopy_bake.wgsl` & `stdlib/lighting/canopy_grid.wgsl` *(STRICTLY ADDITIVE / BACKWARD-COMPATIBLE)*
- **`canopy_bake.wgsl`:**
  - Preserve `@group(3) @binding(0..6)` and `cg_reduce`, `cg_return`, `cg_gather` signatures & default numerical output **100% identically** for legacy callers!
  - Add pipeline `override` parameters whose defaults reproduce the exact legacy sun vectors and single-sided return:
    ```wgsl
    override CG_SUN0_X: f32 = 0.28;
    override CG_SUN0_Y: f32 = 0.86;
    override CG_SUN0_Z: f32 = 0.42;
    override CG_SUN1_X: f32 = -0.38;
    override CG_SUN1_Y: f32 = 0.82;
    override CG_SUN1_Z: f32 = -0.42;
    override CG_SUN0_WEIGHT: f32 = 0.50;
    override CG_BACKLIT_TRANS: f32 = 0.0; // 0.0 = legacy single-sided; >0 enables dual-hemisphere backlit leaf return
    ```
  - Factor out pure helper `fn cg_return_eval_dual(vox: vec4f, n_est: vec3f, sky_sum: f32, sun0: vec3f, sun0_vis: f32, sun1: vec3f, sun1_vis: f32, w0: f32, backlit_trans: f32) -> vec4f` (when `backlit_trans > 0.0`, combines front `max(dot(n_est, s), 0.0)` with rear dual-hemisphere transmission `backlit_trans * max(dot(-n_est, s), 0.0)` so backlit foliage glows cleanly into the canopy GI volume!).
  - Expose new compute entry point `@compute @workgroup_size(8, 8, 1) fn cg_return_backlit(@builtin(global_invocation_id) id: vec3u)` (evaluates dual-hemisphere backlit return using `CG_SUN0_*`/`CG_SUN1_*`/`CG_SUN0_WEIGHT`/`max(CG_BACKLIT_TRANS, 0.42)`), while existing `cg_return` uses the overrides with default `CG_BACKLIT_TRANS = 0.0` (bit-identical default!).
- **`canopy_grid.wgsl`:**
  - Freeze all existing constants, `CgLight`, and functions.
  - Add `fn cg_sky_soft(g: CgLight, n: vec3f, floor_gain: f32) -> f32` (`clamp(0.55 * g.opening + 0.85 * dot(rc_safe_norm(n), g.moment), floor_gain * g.opening, 1.0)`).
  - Add `fn cg_sample_biased(bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler, p_world: vec3f, n_geo: vec3f, bias_m: f32) -> CgLight`.

---

### 3.6 `Astra-W2-6` — `scenes/fern_bank/` `7→6` Storage Fix & Wave 2 Offline Verification Suite

#### A. `scenes/fern_bank/` Surgical `7 → 6` Storage-Buffer Fix (Zero Visual Change, `--repeat` Preserved)
Fold the 16-byte `Sample` (`1 × vec4f`) table into `Controls[9]` (`table(Controls, row: Quartet, capacity: 10)`):
1. **`scenes/fern_bank/main.loft`:**
   - L96: `table(Controls, row: Quartet, capacity: 10)` and delete `table(Sample, row: Quartet, capacity: 1)`.
   - L103 (`pass settings`): `writes [Controls]` (remove `Sample`).
   - L179 (`pass open_sample`): `writes [Controls as Counter]` (updates `Counter[9]`).
   - L183 (`pass photograph`): remove `Sample` → drops from **`7 → 6` storage buffers** (`Controls, Mesh, Banks, Probes, Sites as Deposits, Daylight`)!
   - L186 (`pass interface_pass`): remove `Sample` (already reads `Controls`).
   - L189 (`pass integrate`): replace `Sample` with `Controls` (`1` storage buffer).
2. **`scenes/fern_bank/settings.wgsl`:** Delete `@group(2) @binding(1) var<storage,read_write> Sample`, change `Sample[0] = vec4f(0.);` → `Controls[9] = vec4f(0.);`.
3. **`scenes/fern_bank/view.wgsl`:** Delete `@group(1) @binding(5) var<storage,read> Sample`, replace `Sample[0]` → `Controls[9]` at L22, L36, L47.
4. **`scenes/fern_bank/water.wgsl`:** Replace `Counter[0]` → `Counter[9]` at L39, L55 and `Sample[0].z` → `Controls[9].z` at L302.

#### B. Offline Verification Fixtures (`tests/wave2_fixtures/`)
Each fixture exercises ALL new public structs, functions, overrides, and compute entry points of its target builder(s) so `loft check --offline --json --precision f32` proves end-to-end WGSL linkage, Naga typechecking, `det: true`, `0 B` shmem, `0` holes, and `<= 6` storage buffers/stage:

| Fixture | Modules Verified | Tiers / Overrides Tested |
|---|---|---|
| `check_continuum_nature.{loft,wgsl}` | `aniso_footprint`, `continuum_nature_pages`, `continuum_nature_bake`, `bark_wood_study` (`wood_observe`), `habitat_pages` (`hp_read_aniso2`, `hp_lit_sheen`) | `MAT_TIER = 0, 1, 2` |
| `check_karst_solid.{loft,wgsl}` | `karst_solid_bake` (`ks_bake_l0`, `ks_reduce_m1..m6`, `ks_sample_grad`, `ks_apply_surface`), `habitat_bake`, `river_interface` | Full `299,593`-voxel `64³` pyramid |
| `check_karst_mesh.{loft,wgsl}` | `packed_vertex`, `karst_mesh_bake` (`kmb_bake_packed_cs`, `kmb_eval_anchor`, `kmb_shear_overhang`) | `MESH_TIER = 0, 1, 2` |
| `check_compound_foliage.{loft,wgsl}` | `compound_foliage` (ferns, cedar plumes, redwood, salal, stem clamp, `fern_bank` adapters), `rooted_sprays` (`rs_limb_n`), `trunk_relief` (`redwood_fluted_bark_displacement`) | All 3 prototypes + clamp + adapters |
| `check_planar_mirror_gi.{loft,wgsl}` | `planar_mirror` (`pm_mirror_cam`, `pm_project_oblique`, `pm_sample_mirror`, `pm_trace_depth`, `pm_two_leg_composite`), `canopy_bake` (`cg_return`, `cg_return_backlit` + overrides), `canopy_grid` (`cg_sky_soft`, `cg_sample_biased`) | Default + backlit overrides |

`tests/wave2_fixtures/run_wave2_gate.sh` runs (with zero GPU lock required):
1. `git diff --stat crates/` → assert `0` files touched.
2. `target/lab/loft wgsl-check --forbid-holes` on every new/modified Wave 2 `.wgsl` file.
3. `target/lab/loft check --offline --json --precision f32` on:
   - All **5 Wave 2 fixtures** (including `--set MAT_TIER=0/1/2` and `--set MESH_TIER=0/1/2`),
   - **`scenes/fern_bank/main.loft`** (asserting `max_storage_buffers <= 6`, `38/38 det: true`, `0 B` shmem, `0` diagnostics),
   - All **10 backward-compatibility regression smoke scenes** from [`30_compat_regression_manifest.md`](../wave1_helium/30_compat_regression_manifest.md) §4:
     1. `scenes/continuum_granite_bark_sheet/bark.loft`
     2. `scenes/continuum_cedar_tree/main.loft`
     3. `scenes/monolith_golem/bark.loft`
     4. `scenes/continuum_granite_bark_sheet/granite.loft`
     5. `scenes/monolith_golem/granite.loft`
     6. `scenes/continuum_obsidian_sheet/composite.loft`
     7. `scenes/sprint1_materials_ab/granite_zoom_ab.loft`
     8. `scenes/stormwall_100k/main.loft`
     9. `scenes/ravine_loft/ravine_loft.loft`
     10. `scenes/north_shore_v7/north_shore_v7.loft`

---

## 4. Merge & Wave 3 Handoff Protocol

1. **Parallel Build:** `Astra-W2-1..5` build and locally validate their WGSL modules with `loft wgsl-check --forbid-holes`; `Astra-W2-6` lands the `scenes/fern_bank/` `7→6` fix and authors all 5 fixtures + `run_wave2_gate.sh` against the frozen signatures in §3.
2. **Zero-Conflict Merge:** Because §1 is 100% file-disjoint, all 6 branches merge cleanly into the Wave 2 integration worktree with zero manual conflict resolution.
3. **Single Gate Run:** Execute `bash tests/wave2_fixtures/run_wave2_gate.sh`. Once **16/16 scenes/fixtures** pass (`0 LOC crates/`, `100% det: true`, `0 B` shmem, `<= 6` storage/stage, `0` holes, `0` diagnostics), Wave 2 is signed off and Wave 3 scene builders (`ravine_loft` & `north_shore_v7 -> v8`) are cleared to consume the frozen `stdlib/` ABI.
