# Frozen Epoch 2 Shared `stdlib/` ABI & Ownership Contract

**Campaign:** 4-Hour Multi-Epoch Astra 6.3 Ultra Structural Rebuild (`scenes/ravine_loft/` & `scenes/north_shore_v7/`)
**Reconciles:**
- `epoch_1_review/01_foliage_moss_bark_silhouette_blueprint.md` (Astra-E1-1)
- `epoch_1_review/02_canopy_gi_and_material_bake_blueprint.md` (Astra-E1-2)
- `epoch_1_review/03_water_contact_caustics_aa_blueprint.md` (Astra-E1-3)
- `epoch_1_review/04_master_epoch2_4_execution_blueprint.md` (Astra-E1-4)

---

## 0. Hard Invariants (Mandatory for ALL Epoch 2 & 3 Workers)

1. **`0 LOC` in `crates/`** — never touch any Rust file, pre-existing dirty file, or `scenes/north_shore_v6/`.
2. **`100% det: true`, `0 B` workgroup memory (`var<workgroup>`), `0` atomics, `0` WGSL template holes (`{{...}}`), `0` screen-space derivatives (`dpdx*`, `dpdy*`, `fwidth*`), `0` implicit-LOD `textureSample` calls** (always `textureSampleLevel(..., 0.0)` or `textureLoad`).
3. **No GPU commands inside workers** — run ONLY CPU validation:
   - `target/lab/loft wgsl-check --forbid-holes --json <file>`
   - `target/lab/loft check <fixture.loft> --offline --json --precision f32`
4. **Backward compatibility:** Preserve ALL existing public function signatures in `stdlib/botany/gorge_flora.wgsl`, `stdlib/materials/wet_habitat.wgsl`, `stdlib/materials/creek_waterfall.wgsl`, and `stdlib/lighting/ravine_canopy.wgsl` so R6 and unrelated consumers remain intact.
5. **No reversed `smoothstep(a, b, x)`** — always use ascending `smoothstep(lo, hi, x)` and `1.0 - smoothstep(lo, hi, x)` for descending ramps. Guard every `normalize` / reciprocal length (`max(dot(v,v), 1e-12)`). Never use `pow(negative, frac)`.
6. **Pure vs. Entry module split:** Pure library modules declare **ZERO** `@group/@binding` globals. Only compute bake entry modules (`habitat_bake.wgsl`, `canopy_bake.wgsl`) and scene roots declare `@group/@binding` globals.
7. **Storage buffer ceiling:** Max **`<= 4`** storage buffers per stage INCLUDING Loft's 2 fixed group-0 slots (`<= 6` hard limit).
8. **Unique nonblank LOC discipline:** Keep each new Epoch 2 module lean, crisp, and deduplicated (~220–380 unique nonblank LOC per builder) so each full scene dependency union stays **`<= 4,065`** unique nonblank lines (`<= 50%` of Ravine's `8,130` unique WGSL lines).

---

## 1. Non-Overlapping File Ownership (4 Parallel Epoch 2 Builders)

| Builder | Exclusive Write Files | Read-Only Imports Allowed | Fixture Dir (for CPU check) |
|---|---|---|---|
| **Astra-E2-A** (Botany, Moss Silhouettes, Furrowed Bark & Hue-Locked Shading) | `stdlib/botany/rooted_sprays.wgsl` (NEW)<br>`stdlib/botany/gorge_flora.wgsl` (ADDITIVE extension at bottom only) | `stdlib/noise/value3.wgsl`<br>`stdlib/botany/cambered_leaves.wgsl`<br>`stdlib/botany/trunk_relief.wgsl`<br>`stdlib/botany/micro_sprigs.wgsl` | `out/astra_4h_ravine_ns/epoch_2/lane_a/` |
| **Astra-E2-B** (3D Voxel Canopy Radiance & Directional Sky Transport) | `stdlib/lighting/canopy_grid.wgsl` (NEW, pure)<br>`stdlib/lighting/canopy_bake.wgsl` (NEW, compute entries) | `stdlib/lighting/ravine_canopy.wgsl` | `out/astra_4h_ravine_ns/epoch_2/lane_b/` |
| **Astra-E2-C** (Load-Time Correlated Periodic Material Pages & Roughness Moments) | `stdlib/materials/habitat_pages.wgsl` (NEW, pure)<br>`stdlib/materials/habitat_bake.wgsl` (NEW, compute entries) | `stdlib/materials/wet_habitat.wgsl` | `out/astra_4h_ravine_ns/epoch_2/lane_c/` |
| **Astra-E2-D** (Shoreline Contact, 3D Pebbles, Differentiable Wave, Caustics, SSR & AA) | `stdlib/materials/river_interface.wgsl` (NEW, pure)<br>`stdlib/render/shore_resolve.wgsl` (NEW, pure) | `stdlib/materials/creek_waterfall.wgsl` | `out/astra_4h_ravine_ns/epoch_2/lane_d/` |

**Zero file overlap.** Nobody touches `stdlib/INDEX.md` or `scenes/` in Epoch 2.

---

## 2. Exact Frozen WGSL Contracts

### 2.1 Lane A — `stdlib/botany/rooted_sprays.wgsl` + `stdlib/botany/gorge_flora.wgsl`

**Core rule:** All Epoch 3 near/mid foliage, crown sprays, moss shoots, vines, boughs, and trunks are **TRUE 3D OPAQUE GEOMETRY** (with explicit midrib/fold/camber vertices) packed into a compact 32-byte `FloraVertex` table at `on load` (`grow_flora`) — eliminating the 64.65% collapsed-sliver bug, eliminating binary alpha-cutout discard in shadows and beauty, and eliminating single-pixel canopy speckle!

```wgsl
// === stdlib/botany/rooted_sprays.wgsl (pure, ZERO bindings) ===
struct FloraVertex {
    p: vec3f,
    tag: u32,        // bits 0..7: organ (0=EMPTY, 1..10 living foliage, 11=moss, 12..15 wood/culm, 16=dry, 17=bloom, 18=rachis, 19=vine_rope, 20=mineral)
                     // bits 8..23: 16-bit stable organ seed key
                     // bits 24..31: quantized age [0..255] or wood R0 (m * 255)
    normal_oct: u32, // pack2x16snorm octahedral unit normal
    axis_oct: u32,   // pack2x16snorm octahedral growth tangent or moss substrate normal
    uv16: u32,       // pack2x16unorm blade UV or wood (u, arc/32)
    attr: u32,       // pack4x8unorm (wind_amp, ao_or_furrow, len_or_r_norm, width_or_join)
}

struct RsPoint { p: vec3f, n: vec3f, uv: vec2f }
struct RsBlade { root: vec3f, tip: vec3f, wing: vec3f, up: vec3f, len: f32, width: f32 }
struct RsBranchEnd { center: vec3f, axis: vec3f, seam: vec3f, radius: f32, arc: f32 }

// Octahedral pack/unpack (matching scenes/north_shore_v6/types.wgsl, +1 sign at 0)
fn rs_oct_pack(n: vec3f) -> u32
fn rs_oct_unpack(packed: u32) -> vec3f
fn rs_pack_tag(organ: u32, key16: u32, hi8: u32) -> u32
fn rs_pack(pt: RsPoint, axis: vec3f, tag: u32, params: vec4f) -> FloraVertex
fn rs_empty_vertex() -> FloraVertex

// Deterministic wind Jacobian & inverse-transpose normal (shared by shadow & beauty!)
// Returns mat-free deformed position + tangent + normal
struct RsBent { p: vec3f, n: vec3f, axis: vec3f }
fn rs_bent(p: vec3f, n: vec3f, axis: vec3f, amplitude: f32, seconds: f32) -> RsBent

// 3D True-Form Geometry Generators (all positions root-relative at rest except rs_limb)
// Corner convention: 0=(0,0), 1=(1,0), 2=(1,1), 3=(0,1); triangles (0,1,2) & (0,2,3)
fn rs_fold(b: RsBlade, side: u32, corner: u32) -> RsPoint
fn rs_diamond(root: vec3f, tip: vec3f, wing: vec3f, up: vec3f, width: f32, lift: f32, corner: u32) -> RsPoint
// Near sword fern: 24 rachis pairs [0,24) + 24 pinnae * 6 pairs [24,168) = 168 pairs
fn rs_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// Mid sword fern: 12 rachis pairs [0,12) + 12 pinnae * 2 folded pairs [12,36) = 36 pairs
fn rs_mid_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// Bird's-nest Asplenium uncut strap blade (2 wings x 8 rows = 16 pairs)
fn rs_nest(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, uv: vec2f) -> RsPoint
// Cupped Taro heart blade (4 across x 6 along = 24 pairs, or petiole + blade)
fn rs_taro(axis: vec3f, wing: vec3f, len: f32, uv: vec2f) -> RsPoint
// 3D Silhouetted Moss Shoots:
// - rs_moss_leafy: 9 pairs (3 stem faces + 6 phyllotactic leaf diamonds)
// - rs_shoot: 17 pairs (3 tapered stem pairs + 8 opposing feather leaf pairs, M20 feather profile)
fn rs_moss_leafy(up_n: vec3f, tangent: vec3f, len: f32, edge: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn rs_shoot(up_n: vec3f, tangent: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// 25-pair Crown / Canopy / Bamboo / Redwood Spray (9 stem pairs + 8 folded blades * 2 pairs)
fn rs_bough(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// 37-pair PNW Cedar Spray (9 spine pairs + 4 arms * 7 pairs: 1 wood strip + 6 angled scale pairs)
fn rs_cedar_spray(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// 33-pair PNW Salal Cane (9 stem pairs + 6 alternating cambered 2x2 leaves = 24 pairs)
fn rs_salal_cane(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
// 4-sided Bishop-transported limb segment between world-space station endpoints
fn rs_limb(a: RsBranchEnd, b: RsBranchEnd, face: u32, corner: vec2f) -> RsPoint
// Curled grounded dead leaf (2 wings x 4 rows = 8 pairs)
fn rs_curled_leaf(up_n: vec3f, tangent: vec3f, len: f32, seed: u32, uv: vec2f) -> RsPoint
// Shredded vertical redwood/bark fiber gradient (gB, gT, fiber_val E0) — ZERO knots or pale flecks!
fn rs_bark_fibers(u_wrap: f32, z_arc: f32, r_local: f32, r0_ref: f32, footprint_m: f32, key: u32) -> vec3f
// Unified organic moss habitat (returns vec4f(H, cover, crown_m, micro_g))
fn rs_moss_edge(p_rest: vec3f, n_geo: vec3f, h_mean_water: f32, sky_open: f32, moisture: f32, retention: f32) -> vec4f
```

```wgsl
// === Additive extension at bottom of stdlib/botany/gorge_flora.wgsl ===
struct GfLight {
    eye_dir: vec3f, sun_dir: vec3f, sun_rgb: vec3f, vis: f32,
    sky_dir: vec3f, sky_rgb: vec3f, opening: f32,
    front: vec3f, back: vec3f, footprint_m: f32,
}
// Calibrated 2-sided chlorophyll/cuticle/moss/wood/litter shading (NO cutout, NO forced sun floor, NO amber tip!)
// Returns vec4f(linear_rgb, sun_load_q) where living tissue has sun_load_q >= 0.0 and non-living returns -1.0 in .w
fn gf_leaf_light(organ: u32, key16: u32, age: f32, uv: vec2f, n: vec3f, axis: vec3f, params: vec4f, light: GfLight) -> vec4f

// Range-in-alpha living-tissue sign-bit encode/decode (compatible with Opaque.a = metric range!)
// Encodes: blue negative = living tissue; red negative = sunlit living (q >= 0.5).
fn gf_encode_live_hdr(rgb: vec3f, is_live: bool, q_sun: f32) -> vec3f
fn gf_decode_live_rgb(raw_rgb: vec3f) -> vec3f
// Returns -1.0 if non-living, or 2.0 + q_bin (2.0 shade / 3.0 sun) if living
fn gf_decode_live_tag(raw_rgb: vec3f) -> f32

// Final gamut-preserving sRGB HSV chlorophyll hue lock (78°–86° in BOTH shade and sun!)
// Applied AFTER tonemap/grade/dither on living pixels ONLY; outputs linear RGB for Rgba8UnormSrgb swapchain.
fn gf_display_hue_lock(mapped_linear: vec3f, live_tag: f32) -> vec3f
```

---

### 2.2 Lane B — `stdlib/lighting/canopy_grid.wgsl` + `stdlib/lighting/canopy_bake.wgsl`

**Exact Volume Spec:**
- Logical grid: **`48 × 40 × 96`** cells (`184,320` fine cells), pitch **`0.30 m`**, default world origin **`CG_ORIGIN = vec3f(-7.2, -2.4, -21.6)`** (covers `x ∈ [-7.2, +7.2], y ∈ [-2.4, +9.6], z ∈ [-21.6, +7.2]`).
- Coarse grid: **`24 × 20 × 48`** cells (`23,040` coarse cells), pitch **`0.60 m`**.
- 2D Slice Tiling (8 columns × 12 rows of Z slices):
  - Fine `48×40×96`: **`384 × 480`** `rgba16f` (`addr = vec2i(x + 48*(z%8), y + 40*(z/8))`, workgroups `[48, 60, 1]` at `8×8×1`).
  - Coarse `24×20×48`: **`192 × 120`** `rgba16f` (`addr = vec2i(x + 24*(z%8), y + 20*(z/8))`, workgroups `[24, 15, 1]` at `8×8×1`).
- Targets: `Vox` (`384×480`), `Coarse` (`192×120`), `Exitant` (`384×480`), `Bounce` (`384×480`), `Opening` (`384×480`) — total **`5.80 MiB`**, **0 storage buffers**!

```wgsl
// === stdlib/lighting/canopy_grid.wgsl (pure, ZERO bindings; imports ravine_canopy.wgsl) ===
const CG_ORIGIN: vec3f = vec3f(-7.2, -2.4, -21.6);
const CG_PITCH: f32 = 0.30;
const CG_DIMS: vec3u = vec3u(48u, 40u, 96u);
const CG_COARSE_DIMS: vec3u = vec3u(24u, 20u, 48u);

struct CgLight {
    bounce: vec3f,     // linear indirect bounce radiance from lit foliage/rock/sand/waterfall donors
    visibility: f32,   // omnidirectional mean openness [0,1]
    moment: vec3f,     // directional upper-hemisphere sky-opening first moment (linear, unnormalized!)
    opening: f32,      // upper-hemisphere sky opening [0,1]
}

fn cg_addr(c: vec3u, dims: vec3u) -> vec2i
fn cg_unaddr(px: vec2u, dims: vec3u) -> vec3u
fn cg_center(c: vec3u) -> vec3f
fn cg_coarse_center(c: vec3u) -> vec3f
// Safe slice-clamped trilinear lookup (NEVER bleeds across Z-tile seams!)
fn cg_tri_sample(tex: texture_2d<f32>, sm: sampler, p_world: vec3f, dims: vec3u, pitch: f32) -> vec4f
// Main steady-state reader (4 hardware bilinear taps total!) with smooth exterior boundary blend
fn cg_sample(bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler, p_world: vec3f, n_geo: vec3f) -> CgLight
// Directional sky factor along normal N (cleanly decoupled from donor RGB!)
fn cg_sky(g: CgLight, n: vec3f) -> f32
// Convenience full indirect irradiance for opaque surfaces (albedo * bounce + sky_rgb * cg_sky)
fn cg_indirect_irradiance(g: CgLight, n: vec3f, sky_rgb: vec3f) -> vec3f
```

```wgsl
// === stdlib/lighting/canopy_bake.wgsl (compute entries; imports canopy_grid.wgsl) ===
// Group 3 bindings (0-based, matching master schedule):
// @group(3) @binding(0) var Vox: texture_2d<f32>;
// @group(3) @binding(1) var CoarseOut: texture_storage_2d<rgba16float, write>;
// @group(3) @binding(2) var Coarse: texture_2d<f32>;
// @group(3) @binding(3) var ExitantOut: texture_storage_2d<rgba16float, write>;
// @group(3) @binding(4) var Exitant: texture_2d<f32>;
// @group(3) @binding(5) var BounceOut: texture_storage_2d<rgba16float, write>;
// @group(3) @binding(6) var OpeningOut: texture_storage_2d<rgba16float, write>;

// 1. Reduce 2x2x2 fine Vox octants via ravine_merge_octant_12path (exact 12-path opacity + premul RGB!)
@compute @workgroup_size(8, 8, 1) fn cg_reduce(@builtin(global_invocation_id) id: vec3u)
// 2. For occupied donors (Vox.a > 0.002), trace 8 upper-hemisphere cones through Coarse + 1 zenith/sun proxy
//    to emit premultiplied outgoing donor radiance in Exitant.rgb and fine opacity in Exitant.a.
//    (Note: Vox.rgb holds premultiplied linear donor reflectance*alpha; scenes may also inject self-emissive whitewater in Vox!)
@compute @workgroup_size(8, 8, 1) fn cg_return(@builtin(global_invocation_id) id: vec3u)
// 3. 16-direction antipodal voxel DDA (8 upper equal-solid-angle + 8 lower) from Exitant:
//    Accumulates premultiplied donor bounce in Bounce.rgb, mean transmittance in Bounce.a,
//    upper directional sky moment in Opening.rgb, and upper sky opening in Opening.a.
@compute @workgroup_size(8, 8, 1) fn cg_gather(@builtin(global_invocation_id) id: vec3u)
```

---

### 2.3 Lane C — `stdlib/materials/habitat_pages.wgsl` + `stdlib/materials/habitat_bake.wgsl`

**Exact Atlas Spec (5 Periodic Correlated Pages with 1-Texel Gutters & Mips 0..5):**
- Page kinds (`kind: u32`):
  - `0u`: **Karst / Limestone & Carved Granite** (period `1.024 m`, pits/joints/calcite veins/bedding)
  - `1u`: **Furrowed Shredded Redwood / Timber Bark** (period `0.512 m` across × `1.024 m` along, vertical shredded fibers — ZERO round knots or pale lichen polka dots!)
  - `2u`: **Moss Velvet Cushion & Micro-Shoots** (period `0.256 m`, dense 32² micro-rosette domes + golden-olive crowns + dark foot cavities)
  - `3u`: **Wet Creek Sand & Fine Silt Ripples** (period `0.512 m`, warm granite/quartz grains + gentle flow ripples)
  - `4u`: **Alluvial Gravel & Creek Cobble Bed** (period `1.024 m`, multi-scale rounded granite/basalt/quartz clasts with dark interstitial silt)
- Targets (`10.80 MiB` total, **0 storage buffers**, **2 `on load` dispatches**):
  - `Raw: rgba16f 1280x256` (`5 × 256×256` side-by-side: `(H_norm, pigment_driver, cavity_ao, rough4_dry)`).
  - `Pigment: rgba16f 2000x272` (`5 × 400×272` slots: linear `(R, G, B, cavity_ao)`).
  - `Relief: rgba16f 2000x272` (`5 × 400×272` slots: `(dH_du, dH_dv, r4_plus_slope_var, mean_H)`).
  - Relative padded tile origins inside each `400×272` slot (each tile has `1`-texel periodic wrap gutter on all 4 sides):
    - Level 0 (`256`, padded `258×258`): `(0, 0)`
    - Level 1 (`128`, padded `130×130`): `(260, 0)`
    - Level 2 (`64`,  padded `66×66`):   `(260, 130)`
    - Level 3 (`32`,  padded `34×34`):   `(260, 196)`
    - Level 4 (`16`,  padded `18×18`):   `(260, 230)`
    - Level 5 (`8`,   padded `10×10`):   `(260, 248)`

```wgsl
// === stdlib/materials/habitat_pages.wgsl (pure, ZERO bindings; imports wet_habitat.wgsl) ===
struct HpSample {
    albedo: vec3f, // linear dry base albedo
    ao: f32,       // micro-cavity occlusion [0,1] (apply to indirect ONLY!)
    slope: vec2f,  // filtered (dH/du, dH/dv) height gradient in dimensionless relief units
    rough: f32,    // variance-preserving effective perceptual roughness [0.08, 0.96]
    height: f32,   // mean normalized height [0,1]
}

fn hp_period(kind: u32) -> vec2f
fn hp_footprint(z_eye: f32, tan_half_fov: f32, view_h: f32, n_dot_v: f32) -> f32
// Hardware-bilinear footprint-filtered page lookup (1-2 taps plateau, 2-4 taps mip-transition!)
fn hp_read(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler, kind: u32, chart_m: vec2f, footprint_m: f32) -> HpSample
// Biplanar/triplanar rock/cliff lookup using N^4 weights with tie-guard (re-orients slopes into world normal!)
struct HpWorldSample { albedo: vec3f, ao: f32, n_shaded: vec3f, rough: f32, height: f32 }
fn hp_read_biplanar(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler, kind: u32, p_rest: vec3f, n_geo: vec3f, v_dir: vec3f, footprint_m: f32, slope_scale: f32) -> HpWorldSample
// Fast shared moss habitat prior (matches Botany lane rs_moss_edge!)
fn hp_habitat(p_rest: vec3f, n_geo: vec3f, h_mean_water: f32, opening: f32, moisture: f32, retention: f32) -> f32
// Fast calibrated physically-based wet-dielectric + GGX + glossy 18cm capillary coat evaluator
// (NO per-pixel DFG LUT or 27-cell Voronoi — replaces OpenPBR in gorge_pass/terrain_pass!)
fn hp_lit(m: HpSample, n_shaded: vec3f, n_geo: vec3f, v: vec3f, l: vec3f, direct_rgb: vec3f, indirect_rgb: vec3f, sky_rgb: vec3f, sky_open: f32, wet_shelf: vec3f) -> vec3f
// wet_shelf = vec3f(wet_dark_W, glossy_coat_C, coat_rough_rc) from ri_wet_shelf or scene wetness!
```

```wgsl
// === stdlib/materials/habitat_bake.wgsl (compute entries; imports habitat_pages.wgsl) ===
// Group 3 bindings (0-based):
// @group(3) @binding(0) var RawOut: texture_storage_2d<rgba16float, write>;
// @group(3) @binding(1) var Raw: texture_2d<f32>;
// @group(3) @binding(2) var PigmentOut: texture_storage_2d<rgba16float, write>;
// @group(3) @binding(3) var ReliefOut: texture_storage_2d<rgba16float, write>;

// 1. Seed 5 periodic 256x256 raw material fields in parallel ([160, 32, 1] at 8x8x1)
@compute @workgroup_size(8, 8, 1) fn hp_seed(@builtin(global_invocation_id) id: vec3u)
// 2. Directly box-reduce from Raw for levels 0..5 with exact 1-texel periodic gutters,
//    re-differentiated M2 slopes, and variance-preserving (r^4 + 0.5*slope_var) moments ([250, 34, 1] at 8x8x1)
@compute @workgroup_size(8, 8, 1) fn hp_filter(@builtin(global_invocation_id) id: vec3u)
```

---

### 2.4 Lane D — `stdlib/materials/river_interface.wgsl` + `stdlib/render/shore_resolve.wgsl`

```wgsl
// === stdlib/materials/river_interface.wgsl (pure, ZERO bindings; imports creek_waterfall.wgsl) ===
struct RiWaterField {
    h: f32,         // exact reconstructed water surface elevation (m)
    grad: vec2f,    // exact analytic (dW/dx, dW/dz)
    hess: vec3f,    // exact analytic (d2W/dx2, d2W/dxdz, d2W/dz2)
    cover: f32,     // advected foam cover [0,1]
    young: f32,     // luminous young foam [0,1]
    air: f32,       // entrained air fraction [0,1]
    valid: f32,     // 1.0 inside valid domain, 0.0 outside
}

struct RiPebble3D {
    albedo: vec3f,  // linear multi-lithology stone + interstitial sand blend
    n_shaded: vec3f,// zero-stretch 3D radial lens normal
    rough: f32,
    cover: f32,     // gravel vs sand fraction [0,1]
}

// 1. Shoreline contact, sand banking, cobble burial & crisp 18 cm glossy wet meniscus
// Returns metric bed height delta (+upstream sand collar, -downstream scour, compact support 1.6r)
fn ri_bank(xz: vec2f, center: vec2f, radius: vec2f, flow: vec2f) -> f32
// Compact cobble contact AO (zero outside footprint — eliminates fake noise AO!)
fn ri_contact_ao(xz: vec2f, center: vec2f, radius: vec2f) -> f32
// Sharp physical wet shoreline shelf:
// Returns vec3f(W_dark [1 for 0..18cm -> 0 at 35cm], C_coat [1 for 0..18cm -> 0 at 19.5cm], rc_rough [0.06..0.12])
fn ri_wet_shelf(h_above_water: f32, grain: f32, spray: f32, connected: f32) -> vec3f
// Millimetre capillary meniscus slope boost along wet bank edge (footprint-integrated)
fn ri_meniscus_slope(dist_into_water: f32, pixel_m: f32) -> f32

// 2. Slope-independent 3D compact radial pebble field (ZERO stretching on ANY bank slope!)
// Two rotated 3D lattices (0.140m & 0.054m), 16 candidates total, smooth 4th-power blend + footprint fade.
fn ri_pebble3d(p_world: vec3f, n_geo: vec3f, foot_m: f32, sediment_mask: f32, sand_albedo: vec3f) -> RiPebble3D

// 3. Differentiable single-source Wave texture reconstruction (256x512 rgba16f, origin & pitch explicit)
// Wave texel stores (h_minus_mean, cover, young, air).
// Exact shared-diagonal triangulated height matching water mesh vertices (00->11 diagonal)
fn ri_level(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32) -> f32
// Exact cubic B-spline height, gradient (dW/dx, dW/dz), and Hessian (Wxx, Wxz, Wzz) from same 16 taps!
fn ri_eval_field(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32) -> RiWaterField

// 4. Receiver-side refracted sunlight Jacobian caustics (continuous across underwater bed & boulder flanks!)
// Single bounded Newton step solving q + (W(q)-By)*D(q) = Bxz; returns focused irradiance gain K (1.0 on flat water, 0 on invalid).
fn ri_caustic(w_tex: texture_2d<f32>, bed_p: vec3f, n_bed: vec3f, l_sun: vec3f, origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32, foot_m: f32) -> f32

// 5. Unified waterfall parcel clock & damped gravity-capillary plunge ring impulse
fn ri_fall_pos(lip_p: vec3f, lip_vel: vec3f, tau: f32) -> vec3f
fn ri_fall_tau(drop_y: f32, v_down: f32) -> f32
// Returns vec2f(height_delta_m, radial_slope) for one damped plunge/drop ring
fn ri_impact_ring(r: f32, age: f32, r_drop: f32, v_impact: f32, air: f32, cover: f32) -> vec2f
```

```wgsl
// === stdlib/render/shore_resolve.wgsl (pure, ZERO bindings) ===
struct SrCam {
    eye: vec3f, fwd: vec3f, right: vec3f, up: vec3f,
    tan_half_fov: f32, aspect: f32, near_z: f32, far_z: f32,
}

// Project world point to UV [0,1]^2 and forward view depth z (>0 in front of camera)
fn sr_project(cam: SrCam, p: vec3f) -> vec3f
// 12-step perspective-correct + 4-step bisection SSR against Opaque (rgb=signed/abs HDR, a=metric range, 0=sky)
// Returns vec4f(hit_linear_rgb, confidence [0..1]); decodes abs(raw.rgb) safely!
fn sr_ssr_hit(opaque_tex: texture_2d<f32>, cam: SrCam, res: vec2f, p_water: vec3f, dir_refl: vec3f, max_dist: f32, water_y: f32) -> vec4f
// Analytic reflected intersection against a vertical ballistic waterfall curtain (for pool shimmer!)
// Returns vec4f(hit_uv_x, fall_tau, hit_dist, valid_0_or_1)
fn sr_fall_reflect_hit(p_water: vec3f, dir_refl: vec3f, lip_center: vec3f, lip_width: f32, lip_vel: vec3f, drop_height: f32) -> vec4f
// Exact physical dielectric Fresnel (IOR 1.333, NO artificial cap!)
fn sr_fresnel_water(cos_theta: f32) -> f32
// Apparent-depth Newton lift for Ravine cam=2 underwater view projection (4 steps, continuous at d=0)
fn sr_apparent_lift_y(eye_y: f32, bed_y: f32, horiz_r: f32) -> f32
// Deterministic depth- & medium-aware 5-tap anti-aliasing resolve (0 fwidth, 100% det: true)
// Decodes abs() on neighbors, rejects cross-depth & cross-medium bleeds, smooths thin silhouette edges!
fn sr_aa(c: vec3f, w: vec3f, e: vec3f, n: vec3f, s: vec3f, range_c: f32, range_nb: vec4f, med_c: f32, med_nb: vec4f) -> vec3f
```

---

## 3. Shared Epoch 3 Scene Schedule Summary (for Context)

Both `scenes/ravine_loft/ravine_loft.loft` and `scenes/north_shore_v7/north_shore_v7.loft` will share the identical clean DAG in Epoch 3:
1. **`on load` (8 passes, 0 ms steady-state):**
   - `seed_pages` (`habitat_bake::hp_seed`) → `Raw`
   - `filter_pages` (`habitat_bake::hp_filter`) → `Pigment`, `Relief`
   - `rest_sites` (`s::rest_cs`) → `Rest` (cached static geology/rock/shrine/arch vertices + proxies)
   - `inject` (`s::inject_cs`) → `Vox` (true geometry-derived rest occupancy + linear donor reflectance)
   - `reduce` (`canopy_bake::cg_reduce`) → `Coarse`
   - `return_light` (`canopy_bake::cg_return`) → `Exitant`
   - `gather` (`canopy_bake::cg_gather`) → `Bounce`, `Opening`
   - `grow_flora` (`s::grow_flora`) → `Flora` (`table` of 32-byte rest `FloraVertex`, 100% opaque 3D geometry!)
2. **`every_frame` (9 passes, target `<= 14–15 ms` p95 Ravine / `<= 11–12 ms` p95 North Shore):**
   - `waves` (`s::wave_cs`) → `Wave` (`256×512 rgba16f`)
   - `shadow_terrain` → `SunShadow` (`1536²` or `1792² depth32f`)
   - `shadow_botany` (`FloraRead`, empty depth FS!) → `SunShadow`
   - `sky` → `ColorHdr` (`(sky_rgb, 0.0)`)
   - `gorge_pass` / `terrain_pass` (reads `Rest`, `Pigment`, `Relief`, `Bounce`, `Opening`, `Wave`, `SunShadow`, `Linear`) → `ColorHdr` (`(rgb_live_tagged, metric_range)`), `DepthBuf`
   - `botany_pass` (reads `FloraRead`, `Bounce`, `Opening`, `SunShadow`, `Pigment`, `Relief`, `Wave`, `Linear`) → `ColorHdr`, `DepthBuf`
   - `water_pass` (reads `ColorHdr as Opaque`, `Wave`, `Bounce`, `Opening`, `SunShadow`, `Linear`) → `WaterLayer`, `FlowZ`
   - `waterfall_pass` (reads `ColorHdr as Opaque`, `Wave`, `SunShadow`) → `WaterLayer`, `FlowZ`
   - `finish_pass` (reads `ColorHdr as Opaque`, `WaterLayer`, `FlowZ`, `SunShadow`) → `Swapchain` (exact `sr_aa` + linear mist + tonemap + `gf_display_hue_lock` on living pixels!)

**Total image + `Flora` table payload:** `~74 MiB` per scene (`< 75 MiB` budget!), max `3 <= 6` storage buffers per stage, `0 B` shmem, `100% det: true`, **`0 LOC` in `crates/`**!
