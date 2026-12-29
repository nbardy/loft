# Merged Wave 2 `stdlib/` Exact Signatures & Bindings Cheat Sheet

> **Author:** Helium-46 (read-only audit) · **Verified At:** `main` commit `d626db1a`  
> **Scope:** Copy-paste-exact structs, constants, `override`s, `@group/@binding` slots, and function signatures directly from merged `.wgsl`/`.loft` files on `main`, plus every delta vs `00_WAVE2_MASTER_ABI.md` and `Neon-16`'s `beat2_challenger_verdict.md`.

---

## 0. Global Binding Slot Map & `BryoSites` Free Slot

| `@group/@binding` | Read-Only (`@group(1)`) | Read-Write Bake (`@group(2)`) | Owning Module |
|---|---|---|---|
| `binding(0)` | Scene-owned | Scene-owned | *(use here for `ravine_proc_botany.wgsl`!)* |
| `binding(1)` | Scene-owned | Scene-owned | *(legacy)* |
| **`binding(2)`** | `Nature: array<ContinuumRow>` | `NatureOut: array<ContinuumRow>` | `continuum_nature_{pages,bake}.wgsl` |
| **`binding(3)`** | `KarstSolid: array<KarstVoxel>` | `KarstSolidOut: array<KarstVoxel>` | `karst_solid_bake.wgsl` |
| **`binding(4)`** | `KarstSpecs: array<KarstRockSpec>` | `KarstMeshOut: array<PackedMeshVert>` | `karst_mesh_bake.wgsl` |
| **`binding(5)`** | `KarstMeshRead: array<PackedMeshVert>` | Scene-owned | `karst_mesh_bake.wgsl` |

**Canopy Bake (`@group(3)` — `stdlib/lighting/canopy_bake.wgsl`):**
```wgsl
@group(3) @binding(0) var Vox: texture_2d<f32>;
@group(3) @binding(1) var CoarseOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var Coarse: texture_2d<f32>;
@group(3) @binding(3) var ExitantOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(4) var Exitant: texture_2d<f32>;
@group(3) @binding(5) var BounceOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(6) var OpeningOut: texture_storage_2d<rgba16float, write>;
```

> **CRITICAL — `BryoSites` Free Binding Slot (Doc 15 vs `00_WAVE2_MASTER_ABI.md`):**  
> Doc 15 (`15_ns_3d_bryophyte_moss_transplant.md`) originally placed `BryoRead`/`BryoOut` at `@group(1)/(2) @binding(2)` — **HARD COLLISION** with `Nature`/`NatureOut`!
> - **`north_shore_v7`** (no `KarstSolid`): place `BryoSites` (`BryoRead`/`BryoOut`) at **`@group(1)/(2) @binding(3)`**.
> - **`ravine_loft`** (uses `KarstSolid` at `@binding(3)`, and `KarstSpecs`/`KarstMeshRead` at `4`/`5` in B2): place `BryoSites` / `ProcInst` in a **separate `ravine_proc_botany.wgsl` module** at **`@binding(0)`** (`<= 4` storage buffers/stage, zero collision).

---

## 1. Deltas vs `00_WAVE2_MASTER_ABI.md` (MUST READ Before Coding Wave 3)

| Module | `00_WAVE2_MASTER_ABI.md` | **Actual Merged Code on `main` (`d626db1a`)** |
|---|---|---|
| `karst_mesh_bake.wgsl` | `KarstRockSpec.meta: vec4u` | **`KarstRockSpec.meta_u: vec4u`** *(WGSL reserves `meta`!)* |
| `karst_mesh_bake.wgsl` | Only `kmb_eval_anchor` listed | Also exports **`kmb_anchor(spec, face, uv)`** (reads `KarstMeshRead` post-bake), `kmb_packed`, `kmb_lip`, `kmb_yaw`, `kmb_world_vertex`, `kmb_bridge_joint`, `struct kmb_triangle`, `kmb_triangle_at`, `kmb_interpolate`, `KMB_BRIDGE_GRID = vec2u(96, 64)` |
| `continuum_nature_pages.wgsl` | 2-slot remap described generically | Automatic via `arrayLength(&Nature) == 2u * cn_chain_len()` (`bank = select(slot, slot & 1u, compact)`); physical slots `0,1` hold logical `karst(2), moss(3)`. Extra helpers: `cn_tap_level`, `cn_read_taps`, `cn_displace`, `cn_accumulate`, `cn_patches`, `cn_project`. |
| `continuum_nature_bake.wgsl` | `cn_reduce_1..10` mentioned briefly | All 10 exist: **`@compute @workgroup_size(64,1,1) fn cn_reduce_1..10`** — linear 1D dispatch **`(ceil(side*side/64), 1, CN_SLOTS)`** *(NOT 2D `(8,8,1)` like `cn_reduce_level_cs`!)*. `CN_SLOTS == 2u` automatically shifts `slot = gid.z + CN_SLOT_KARST`. `MAT_TIER == 0u` supersamples `2×2` in `cn_deposit`. |
| `karst_solid_bake.wgsl` | `ks_bake_l0` only | Also exports alias **`ks_bake_cs`** (`@workgroup_size(4,4,4)` → identical `ks_deposit(id)`). Also exports **`ks_sample(p_m, n_geo, fp_m)`**. Note `ks_apply_surface(..., sun_dir)` **ignores `sun_dir`** — call `ks_micro_horizon(s, amp_m, sun_dir)` separately! |
| `planar_mirror.wgsl` | `pm_ray_guarded`, `pm_clip_guarded`, `pm_trace_depth` | All exist, PLUS **`pm_clip(m, p)`** (`pm_clip_guarded` alias), full **`pm_trace(m, color, zbuf, p, r, dr, dp, iterations)`** (with `mat2x3f` pixel differentials), **`pm_ssr_fallback(mirror, ssr, ssr_path, environment)`**, and helpers `pm_inside`, `pm_edge`, `pm_view_z`, `pm_world`, `pm_depth_tent`, `pm_pixel_delta`, `pm_filter`. |
| `compound_foliage.wgsl` | Lists `CfPinna`, `CfPlume`, `CfOrganSample` | **ONLY `CfOrganSample` exists** (`CfPinna` and `CfPlume` do NOT exist!). Also exports **`cf_organ_normal(s, n, across, along)`**. Note `cf_sword_frond` comment says `cf_fern_tooth_alpha(..., .31, 4., aa)` while near branch passes `n_teeth = 3.`. |
| `habitat_bake.wgsl` | Rotated `vec2i(96, 96)`, `hp_m2` signature frozen | New `hp_rotated_nap(q)` uses **`80×80` lattice** (`u=(4,-3), v=(3,4), n=400`, exact periodic wrap). **`hp_m2(g: vec2f, scale: f32, k_damp: f32)`** now takes **3 args** (added `k_damp`). |
| `river_interface.wgsl` | `smoothstep(0.0, 0.025, h_above_water)` | Actual code is **`smoothstep(-0.005, 0.025, h_above_water)`**. `ri_caustic`: returns `0.0` only when `l.y <= 0.0`; `1.0` on missing/failed/non-converged paths; `face = smoothstep(-0.02, 0.08, -dot(n_bed, t))`. |
| `agx_postfx.wgsl` | *(display note)* | `agx_punchy(hdr_in, punch)` outputs **perceptual sRGB** (NO `pow(2.2)`!) and hardcodes sat `1.22`. **Do NOT write directly to `Bgra8UnormSrgb` `Swapchain`!** |

---

## 2. Continuum Nature Pages & Bake (`stdlib/materials/`)

### 2.1 `continuum_nature_pages.wgsl`
- **Overrides / Consts:**
  - `override MAT_TIER: u32 = 1u;` *(0, 1, 2 — specialize identically for bake & draw)*
  - `const CN_SLOT_BARK: u32 = 0u;` (`1.024 m`)
  - `const CN_SLOT_GRANITE: u32 = 1u;` (`0.768 m`)
  - `const CN_SLOT_KARST: u32 = 2u;` (`0.512 m`)
  - `const CN_SLOT_MOSS: u32 = 3u;` (`0.256 m`)
  - `const CN_GAIN: f32 = 0.50;`
- **Binding:** `@group(1) @binding(2) var<storage, read> Nature: array<ContinuumRow>;`
- **Structs:**
```wgsl
struct CnHit {
    p_m: vec3f, ng: vec3f, fp: MaterialFootprint, seed: u32,
    clearance_m: f32, moisture: f32, retention: f32,
}
struct CnStem {
    lps: vec3f,       // reference arc U, station V, local radius (all metres)
    d_lps: mat2x3f,   // world tangents dP/dU and dP/dV
    reference_m: f32, // basal circumference, 0 for open sheet
    columns: u32,
    collar: BarkCut,  // slope in unwarped (U,V) chart
    redwood: bool,
}
struct CnSurface {
    albedo: vec3f, ao: f32, normal: vec3f, rough: f32, height_m: f32,
    pore: f32, moss: f32, flake_n: vec3f, flake_area: f32,
}
```
- **Functions:**
```wgsl
fn continuum_load(i: u32) -> ContinuumRow
fn cn_side() -> u32                                               // 256u << MAT_TIER
fn cn_max_mip() -> u32                                            // 8u + MAT_TIER
fn cn_chain_len() -> u32                                          // (4*n*n - 1) / 3
fn cn_mip_offset(slot: u32, mip: u32) -> u32
fn cn_slot_span_m(slot: u32) -> vec2f
fn cn_world_fp_to_mf(w: AnisoWorldFp) -> MaterialFootprint
fn cn_read_mip(slot: u32, uv: vec2f, mip: u32) -> ContinuumTexel
fn cn_tap_level(slot: u32, uv: vec2f, delta: vec2f, mip: u32) -> ContinuumTexel
fn cn_read_taps(slot: u32, uv: vec2f, tap: Aniso2Tap) -> ContinuumTexel
fn cn_read(slot: u32, uv: vec2f, dx_tex: vec2f, dy_tex: vec2f) -> ContinuumTexel
fn cn_displace(t: ContinuumTexel, b: vec2f, height_m: f32) -> ContinuumTexel
fn cn_accumulate(sum: ptr<function,ContinuumTexel>, t: ContinuumTexel, w: f32)
fn cn_patches(slot: u32, q: vec2f, dx: vec2f, dy: vec2f, seed: u32,
              interval: vec2f, period_m: f32, columns: u32) -> ContinuumTexel
fn cn_project(hit: CnHit, slot: u32, interval: vec2f) -> ContinuumTexel
fn cn_bark(hit: CnHit, stem: CnStem) -> ContinuumTexel
fn cn_granite(hit: CnHit, dressed: bool, quarry_m: f32) -> ContinuumTexel
fn cn_karst(hit: CnHit, joint: vec4f, d_joint: vec2f) -> ContinuumTexel
fn cn_moss(hit: CnHit, cover: f32) -> ContinuumTexel
fn cn_finish(hit: CnHit, base: ContinuumTexel, pad: ContinuumTexel,
             cover: f32, flake_area: f32, flake_n: vec3f) -> CnSurface
```
*(Imports `granite_observation.wgsl` only — NEVER import `bark_observation.wgsl` alongside it.)*

### 2.2 `continuum_nature_bake.wgsl`
- **Overrides:**
  - `override CN_LEVEL: u32 = 1u;` *(used only by `cn_reduce_level_cs`)*
  - `override CN_SLOTS: u32 = 4u;` *(`4u` = full atlas, `2u` = karst+moss into physical slots `0,1`)*
- **Binding:** `@group(2) @binding(2) var<storage, read_write> NatureOut: array<ContinuumRow>;` *(size = `CN_SLOTS * cn_chain_len()`)*
- **Entry Points:**
```wgsl
// Dispatch (N/8, N/8, CN_SLOTS). At MAT_TIER==0u supersamples 2x2 internally.
@compute @workgroup_size(8,8,1) fn cn_deposit(@builtin(global_invocation_id) gid: vec3u)

// Generic dispatch (ceil(side/8), ceil(side/8), CN_SLOTS) with CN_LEVEL override.
@compute @workgroup_size(8,8,1) fn cn_reduce_level_cs(@builtin(global_invocation_id) gid: vec3u)

// Fixed 1D dispatch (ceil(side*side/64), 1, CN_SLOTS). Extra levels early-return on smaller tiers.
@compute @workgroup_size(64,1,1) fn cn_reduce_1(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_2(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_3(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_4(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_5(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_6(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_7(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_8(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_9(@builtin(global_invocation_id) gid: vec3u)
@compute @workgroup_size(64,1,1) fn cn_reduce_10(@builtin(global_invocation_id) gid: vec3u)
```
- **Pure Helpers:** `cn_point`, `cn_humus`, `cn_moss_bed`, `cn_shoots`, `cn_mineral`, `cn_granite_sheet`, `cn_sheet`, `cn_periodic_sheet`, `cn_bake_bark_l0`, `cn_bake_granite_l0`, `cn_bake_karst_l0`, `cn_bake_moss_l0`, `cn_deposit_sample`, `cn_reduce_cell`, `cn_reduce_linear`.

### 2.3 Related Additive Helpers Verified on `main`
- `aniso_footprint.wgsl` *(0 imports, 0 bindings)*: `struct Aniso2Tap { lod, major_tx, eff_tx, delta_st }`, `struct AnisoWorldFp { dx_m, dy_m, width_m, min_axis_m }`, `aniso_ellipse_2tap`, `aniso_from_tangents`, `aniso_world_fp`.
- `bark_wood_study.wgsl`: `struct WoodObs { color: vec3f, slope: vec2f, height_m: f32, r4: f32, phase: vec2f }`, `old_growth_cedar_bark_clean(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace`, `wood_observe(uv_m: vec2f, fp_m: f32, finish: u32) -> WoodObs`.
- `continuum_bark.wgsl`: `bark_furrows_periodic(uv_m: vec2f, span_m: vec2f, fp_m: f32, seed: u32, depth: f32) -> BarkCut`, `bark_cedar_compose_calibrated(fiber: vec3f, f: BarkCut, weather: f32, flakes: vec3f, growth_moss: f32) -> vec4f`.
- `continuum_granite.wgsl`: `granite_compose_unfolded(obs: ContinuumTexel, ng: vec3f, dressed: bool, quarry_m: f32) -> ContinuumTexel`.
- `habitat_pages.wgsl`: `hp_tap_level`, `hp_lookup_aniso2`, `hp_read_aniso2`, `hp_read_biplanar_aniso2`, `hp_lit_sheen(m, n_shaded, n_geo, v, l, direct_rgb, indirect_rgb, sky_rgb, sky_open, wet_shelf, sheen_rgb, sheen_rough) -> vec3f`.

---

## 3. `64³` M5 Karst Solid (`stdlib/materials/karst_solid_bake.wgsl`)

- **Consts:** `KS_DIM0: u32 = 64u;`, `KS_TOTAL_VOXELS: u32 = 299593u;` (`2.2857 MiB`), `KS_DEFAULT_TILE_M: f32 = 0.512;`
- **Bindings:**
  - `@group(1) @binding(3) var<storage, read> KarstSolid: array<KarstVoxel>;`
  - `@group(2) @binding(3) var<storage, read_write> KarstSolidOut: array<KarstVoxel>;`
- **Structs:**
```wgsl
struct KarstVoxel { w0: u32, w1: u32 } // w0: R12 G10 B10 | w1: I10 D8 ochre8 sqrt(lost_0)6
struct KarstSolidSample {
    r: f32,           // [-0.50, 1.20] before material amplitude
    g: f32,           // cavity visibility
    b: f32,           // mineral fabric
    inclusion: f32,   // quartz + calcite fill
    dissolution: f32,
    ochre: f32,
    lost_0: f32,      // unresolved tangent slope variance in base voxel units
    grad_ws: vec3f,   // gradient of r, per metre
}
```
- **Functions:**
```wgsl
fn ks_offset(mip: u32) -> u32
fn ks_idx(c: vec3u, mip: u32) -> u32
fn ks_pack(r_norm: f32, g: f32, b: f32, inclusion: f32, d: f32, ochre: f32, lost_0: f32) -> KarstVoxel
fn ks_unpack(v: KarstVoxel) -> KarstSolidSample
fn ks_sample_mip(u: vec3f, mip: u32, tile_m: f32, basis: mat3x3f) -> KarstSolidSample
fn ks_sample_grad(p_ws: vec3f, origin_ws: vec3f, basis: mat3x3f, tile_m: f32,
                  fp_m: f32, seed: u32) -> KarstSolidSample
fn ks_sample(p_m: vec3f, n_geo: vec3f, fp_m: f32) -> KarstSolidSample
fn ks_apply_surface(s: KarstSolidSample, n_geo: vec3f, amp_m: f32, tile_m: f32,
                    base_rough: f32, sun_dir: vec3f) -> vec4f // (n.xyz, rough); sun_dir ignored!
fn ks_micro_horizon(s: KarstSolidSample, amp_m: f32, sun_dir: vec3f) -> f32
```
- **Compute Entry Points** *(base: `(16,16,16)`; `m1..m6`: `(512, 64, 8, 1, 1, 1)` X workgroups)*:
```wgsl
@compute @workgroup_size(4, 4, 4)  fn ks_bake_cs(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(4, 4, 4)  fn ks_bake_l0(@builtin(global_invocation_id) id: vec3u) // alias
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m1(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m2(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m3(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m4(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m5(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m6(@builtin(global_invocation_id) id: vec3u)
```

---

## 4. Karst Mesh Baker & Packed Vertex

### 4.1 `stdlib/render/packed_vertex.wgsl` *(0 imports, 0 bindings)*
- **Consts:** `PV_MASK: u32 = 0xfffffu;`, `PV_STEPS: f32 = 1048576.0;`
- **Structs:**
```wgsl
struct PackedMeshVert { x: u32, y: u32, z: u32, w: u32 } // 16 B: u20 xyz, u12 oct n, u11 uv, u22 tag
struct PackedVertBounds { origin: vec3f, inv_span: f32 }
struct UnpackedMeshVert { p: vec3f, n: vec3f, uv: vec2f, tag: u32 }
```
*(Tag bits: `[19:0]` in `w[19:0]`, bit `20` in `z[31]`, bit `21` in `w[31]`.)*
- **Functions:**
```wgsl
fn pv_default_bounds() -> PackedVertBounds // origin=vec3f(0.), inv_span=1./32.768
fn pv_oct_pack12(n: vec3f) -> vec2u
fn pv_oct_unpack12(q: vec2u) -> vec3f
fn pv_pack(v: UnpackedMeshVert, b: PackedVertBounds) -> PackedMeshVert
fn pv_unpack(raw: PackedMeshVert, b: PackedVertBounds) -> UnpackedMeshVert
```

### 4.2 `stdlib/geometry/karst_mesh_bake.wgsl`
- **Override:** `override MESH_TIER: u32 = 1u;` *(`0`: res 6/10, `1`: res 8/12, `2`: res 12/24)*
- **Consts:** `KMB_FLAG_BRIDGE = 1u`, `KMB_FLAG_OVERHANG = 2u`, `KMB_FLAG_HERO = 4u`, `KMB_BRIDGE_VERTS = 36864u`, `KMB_BRIDGE_GRID = vec2u(96, 64)`
- **Bindings:**
  - `@group(1) @binding(4) var<storage, read> KarstSpecs: array<KarstRockSpec>;`
  - `@group(1) @binding(5) var<storage, read> KarstMeshRead: array<PackedMeshVert>;`
  - `@group(2) @binding(4) var<storage, read_write> KarstMeshOut: array<PackedMeshVert>;`
- **Structs:**
```wgsl
struct KarstRockSpec {
    center_yaw: vec4f, // xyz = world centre (m), w = yaw (rad)
    radii_form: vec4f, // xyz = positive radii (bridge scale), w = bedrock form 0..3
    meta_u: vec4u,     // x = seed, y = flags, z = material tag, w = first vertex (NOTE: NOT "meta"!)
    overhang: vec4f,   // x = signed X throw (m), y = lip height (m), z = Z freq (rad/m), w = amount
}
struct KarstAnchor {
    p: vec3f,
    n: vec3f,
    joint: vec4f,      // signed bed distance, opening, fill, exposure
}
struct kmb_triangle { indices: vec3u, weights: vec3f }
```
- **Functions & Entry Point:**
```wgsl
fn kmb_boulder_res(hero: bool) -> u32
fn kmb_spec_vert_count(spec: KarstRockSpec) -> u32
fn kmb_lip(p: vec3f, overhang: vec4f, seed: u32) -> vec4f
fn kmb_shear_overhang(v: BedrockVertex, overhang: vec4f, seed: u32) -> BedrockVertex
fn kmb_yaw(angle: f32) -> mat3x3f
fn kmb_world_vertex(v: BedrockVertex, local_v: u32, grid: vec2u, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_boulder_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_bridge_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_eval_spec_vertex(local_v: u32, spec: KarstRockSpec) -> UnpackedMeshVert
fn kmb_packed(local_v: u32, spec: KarstRockSpec) -> PackedMeshVert
fn kmb_bridge_joint(p: vec3f, scale: vec3f, seed: u32) -> vec4f
fn kmb_triangle_at(spec: KarstRockSpec, face: u32, uv: vec2f) -> kmb_triangle
fn kmb_interpolate(spec: KarstRockSpec, w: vec3f, a: PackedMeshVert, b: PackedMeshVert, c: PackedMeshVert) -> KarstAnchor
fn kmb_eval_anchor(spec: KarstRockSpec, face: u32, uv: vec2f) -> KarstAnchor // pre-bake (no table)
fn kmb_anchor(spec: KarstRockSpec, face: u32, uv: vec2f) -> KarstAnchor      // post-bake (KarstMeshRead)

// Dispatch (ceil(max_vert_count / 64), spec_count, 1)
@compute @workgroup_size(64, 1, 1) fn kmb_bake_packed_cs(@builtin(global_invocation_id) gid: vec3u)
```

---

## 5. Botany (`stdlib/botany/`)

### 5.1 `compound_foliage.wgsl` *(0 bindings, imports `value3.wgsl` + `rooted_sprays.wgsl`)*
- **Consts:** `CF_FERN_TEETH = 0.31`, `CF_SALAL_GAMMA = 0.67846`, `CF_SALAL_BETA = 0.78`, `CF_STEM_MIN_PX = 0.75`, `CF_STEM_MAX_R_M = 0.018`
- **Struct:** *(sole struct in file — `CfPinna`/`CfPlume` do NOT exist)*
```wgsl
struct CfOrganSample {
    albedo: vec3f, transmission: vec3f, rough: f32,
    slope: vec2f, film: f32, velvet: f32,
}
```
- **Functions:**
```wgsl
fn cf_envelope(t: f32, gamma: f32, beta: f32) -> vec2f
fn cf_tooth(t: f32, teeth: f32, n_teeth: f32) -> vec2f
fn cf_sword_pinna(b: RsBlade, hand: f32, droop: f32, roll: f32, teeth: f32, n_teeth: f32, uv: vec2f) -> RsPoint
fn cf_sword_frond(axis: vec3f, wing: vec3f, len: f32, age: f32, seed: u32, cell: u32, corner: vec2f, mid_tier: bool) -> RsPoint
fn cf_fern_tooth_alpha(uv: vec2f, hand: f32, teeth: f32, n_teeth: f32, aa: f32) -> f32
fn cf_cedar_plume(root: vec3f, axis: vec3f, wing: vec3f, len: f32, hand: f32, seed: u32, uv: vec2f) -> RsPoint
fn cf_cedar_spray(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn cf_cedar_scale_mask(uv: vec2f, seed: u32, aa: f32) -> f32
fn cf_redwood_bough(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn cf_redwood_needle_mask(uv: vec2f, aa: f32) -> f32
fn cf_salal_midrib_grad(x: f32) -> f32
fn cf_salal_leaf(b: RsBlade, seed: u32, uv: vec2f, four_col: bool) -> RsPoint
fn cf_salal_cane(axis: vec3f, wing: vec3f, len: f32, seed: u32, cell: u32, corner: vec2f) -> RsPoint
fn cf_stem_expand(p: vec3f, n: vec3f, axis: vec3f, r_phys: f32, pixel_m: f32, px_radius_mult: f32) -> vec4f
fn cf_clamp_stem_width_explicit(p: vec3f, n: vec3f, axis: vec3f, r_phys: f32,
                                cam_eye: vec3f, cam_fwd: vec3f, tan_half_fov: f32, near_z: f32, res_y: f32,
                                px_radius_mult: f32) -> vec4f
// Gates on organ in {14u, 15u, 18u, 19u}; factor 1/sqrt(2) for 14u, 1/sqrt(3) for 15u/18u/19u.
fn cf_clamp_stem_width(p: vec3f, n: vec3f, axis: vec3f, p_mate: vec3f, organ: u32,
                       cam_eye: vec3f, cam_fwd: vec3f, tan_half_fov: f32, near_z: f32, res_y: f32) -> vec4f
fn cf_stem_coverage_lift(rho: vec3f, cov: f32, ambient_fill: vec3f) -> vec3f
fn cf_pack_proc_vertex(p: vec3f, n: vec3f, axis: vec3f, uv: vec2f,
                       organ: u32, key16: u32, hi8: u32, params: vec4f) -> FloraVertex
fn cf_organ_normal(s: CfOrganSample, n: vec3f, across: vec3f, along: vec3f) -> vec3f
fn cf_gloss(nl: f32, nv: f32, nh: f32, vh: f32, rough: f32, f0: f32) -> f32
fn cf_shade_thin_leaf(s: CfOrganSample, n_s: vec3f, v: vec3f, sun_dir: vec3f,
                      sun_rgb: vec3f, ind_front: vec3f, ind_back: vec3f) -> vec3f
```

### 5.2 `trunk_relief.wgsl` *(0 bindings, imports `value3.wgsl`)* & `rooted_sprays.wgsl` addition
```wgsl
fn cedar_fluted_bark_displacement(angle_rad: f32, height_m: f32, radius_m: f32, seed: u32) -> vec2f
fn deciduous_bark_relief(angle_rad: f32, height_m: f32, radius_m: f32, seed: u32) -> vec2f
fn redwood_fluted_bark_displacement(angle_rad: f32, height_m: f32, radius_m: f32, seed: u32) -> vec2f // (disp_m, v_cleft), <=22 cyc/rev
// In rooted_sprays.wgsl:
fn rs_limb_n(a: RsBranchEnd, b: RsBranchEnd, face: u32, sides: u32, corner: vec2f) -> RsPoint
```

---

## 6. Planar Mirror & Canopy GI

### 6.1 `stdlib/render/planar_mirror.wgsl` *(0 bindings, imports `shore_resolve.wgsl`)*
- **Consts:** `PM_CLIP_MARGIN = 0.02`, `PM_MAX_UV_OFFSET = 0.06`, `PM_SKY_DIST = 24.0`
- **Structs:**
```wgsl
struct PmPlane { n: vec3f, d: f32 }
struct PmView  { cam: SrCam, plane: PmPlane, guard: vec2f }
struct PmHit   { rgb: vec3f, confidence: f32, path: f32, error: f32, uv: vec2f }
```
- **Functions:**
```wgsl
fn pm_plane_horiz(water_y: f32) -> PmPlane
fn pm_plane_slope_z(b: f32, c: f32) -> PmPlane
fn pm_signed_dist(pl: PmPlane, p: vec3f) -> f32
fn pm_reflect_pos(pl: PmPlane, p: vec3f) -> vec3f
fn pm_reflect_dir(pl: PmPlane, v: vec3f) -> vec3f
fn pm_mirror_cam(cam: SrCam, pl: PmPlane) -> SrCam
fn pm_view(cam: SrCam, pl: PmPlane, guard: vec2f) -> PmView
fn pm_ray(cam: SrCam, uv: vec2f) -> vec3f
fn pm_ray_guarded(v: PmView, uv: vec2f) -> vec3f
fn pm_project_oblique(m_cam: SrCam, pl: PmPlane, p_world: vec3f, use_oblique: bool) -> vec4f
fn pm_clip(m: PmView, p: vec3f) -> vec4f
fn pm_clip_guarded(v: PmView, p_world: vec3f) -> vec4f
fn pm_inside(uv: vec2f) -> bool
fn pm_edge(p: vec2f, size: vec2f) -> f32
fn pm_gather_gated(mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane, uv: vec2f, d_water: f32, d_ref: f32) -> vec4f
fn pm_sample_mirror(mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane, p_water: vec3f, n_wave: vec3f, v_to_eye: vec3f, wave_grad: vec2f) -> vec4f
fn pm_view_z(cam: SrCam, depth: f32) -> f32
fn pm_world(m: PmView, uv: vec2f, z: f32) -> vec3f
fn pm_depth_tent(m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d, size: vec2f, px: vec2f, z: f32) -> vec4f
fn pm_pixel_delta(m: PmView, uv: vec2f, size: vec2f, z: f32, dx: vec3f) -> vec2f
fn pm_filter(m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d, size: vec2f, px: vec2f, z: f32, dx: vec2f, dy: vec2f, high: bool) -> vec4f
fn pm_trace(m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d, p: vec3f, r: vec3f, dr: mat2x3f, dp: mat2x3f, iterations: u32) -> PmHit
fn pm_trace_depth(v: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d, p: vec3f, r: vec3f, iterations: u32) -> PmHit
fn pm_ssr_fallback(mirror: PmHit, ssr: vec4f, ssr_path: f32, environment: vec3f) -> vec3f
fn pm_two_leg_composite(water_body_rgb: vec3f, reflected_surf_rgb: vec3f, refl_leg_rgb: vec3f, refl_leg_tr: f32, fresnel: f32, eye_air_rgb: vec3f, eye_air_tr: f32) -> vec3f
```

### 6.2 `stdlib/lighting/canopy_bake.wgsl`
- **Bindings:** `@group(3) @binding(0..6)` (see §0).
- **Overrides:**
```wgsl
override CG_SUN0_X: f32 = 0.28;   override CG_SUN0_Y: f32 = 0.86;  override CG_SUN0_Z: f32 = 0.42;
override CG_SUN1_X: f32 = -0.38;  override CG_SUN1_Y: f32 = 0.82;  override CG_SUN1_Z: f32 = -0.42;
override CG_SUN0_WEIGHT: f32 = 0.50;
override CG_BACKLIT_TRANS: f32 = 0.0;
```
- **Functions & Compute Entry Points:**
```wgsl
fn cg_upper(j: u32) -> vec3f
fn cg_trace(tex: texture_2d<f32>, dims: vec3u, start: vec3f, d: vec3f) -> vec4f
fn cg_opacity(c: vec3i) -> f32
fn cg_return_eval_dual(vox: vec4f, n_est: vec3f, sky_sum: f32, sun0: vec3f, sun0_vis: f32, sun1: vec3f, sun1_vis: f32, w0: f32, backlit_trans: f32) -> vec4f
fn cg_return_voxel(id: vec3u, backlit_trans: f32)
@compute @workgroup_size(8, 8, 1) fn cg_reduce(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(8, 8, 1) fn cg_return(@builtin(global_invocation_id) id: vec3u)
@compute @workgroup_size(8, 8, 1) fn cg_return_backlit(@builtin(global_invocation_id) id: vec3u) // max(CG_BACKLIT_TRANS, 0.42)
@compute @workgroup_size(8, 8, 1) fn cg_gather(@builtin(global_invocation_id) id: vec3u)
```

### 6.3 `stdlib/lighting/canopy_grid.wgsl`
- **Consts:** `CG_ORIGIN = vec3f(-7.2, -2.4, -21.6)`, `CG_PITCH = 0.30`, `CG_DIMS = vec3u(48u, 40u, 96u)`, `CG_COARSE_DIMS = vec3u(24u, 20u, 48u)`
- **Struct:** `struct CgLight { bounce: vec3f, visibility: f32, moment: vec3f, opening: f32 }`
- **Functions:**
```wgsl
fn cg_addr(c: vec3u, dims: vec3u) -> vec2i
fn cg_unaddr(px: vec2u, dims: vec3u) -> vec3u
fn cg_center(c: vec3u) -> vec3f
fn cg_coarse_center(c: vec3u) -> vec3f
fn cg_tri_sample(tex: texture_2d<f32>, sm: sampler, p_world: vec3f, dims: vec3u, pitch: f32) -> vec4f
fn cg_sample(bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler, p_world: vec3f, n_geo: vec3f) -> CgLight
fn cg_sky(g: CgLight, n: vec3f) -> f32
fn cg_indirect_irradiance(g: CgLight, n: vec3f, sky_rgb: vec3f) -> vec3f
fn cg_sky_soft(g: CgLight, n: vec3f, floor_gain: f32) -> f32
fn cg_sample_biased(bounce_tex: texture_2d<f32>, open_tex: texture_2d<f32>, sm: sampler, p_world: vec3f, n_geo: vec3f, bias_m: f32) -> CgLight
```

---

## 7. AgX Linear Output for `Swapchain` (NO Double-Gamma!)

| Source | Signature | Output Space | Safe on `Bgra8UnormSrgb`? |
|---|---|---|---|
| `stdlib/post/agx_postfx.wgsl:191` | `fn agx_punchy(hdr_in: vec3<f32>, punch: f32) -> vec3<f32>` | **Perceptual sRGB** (no `pow(2.2)`!) | **NO** — wrap in `srgb_to_linear(...)` or `postfx_output` with `u.encode_srgb = 0.0`! Also hardcodes sat `1.22`. |
| `stdlib/post/display.loft:12` | `pub fn agx_display(c: rgb) -> rgb` | Linear (`pow(2.2)`) | Yes, **but `punch = 1.0, sat = 1.0`** (washed-out grey!). |
| `stdlib/post/optics.loft:58` | `pub fn agx_punchy_display(c: rgb) -> rgb` | **Linear (`pow(2.2)`)** | **YES** (hardcodes `p = 1.25`, `sat = mix(1.0, 1.22, saturate((p-1.0)/0.35))`). |

### Copy-Paste Linear-Output AgX Punchy (Matches `optics.loft:58-79` & `agx_postfx.wgsl:168-206`)
```wgsl
// Input: linear HDR (already exposed, e.g. hdr * exp2(0.45) for NS, exp2(0.40) for Ravine).
// Output: linear display RGB for Bgra8UnormSrgb Swapchain (NO double-gamma!).
// Recommended Neon-16 B1 params: NS (punch=1.22, sat=1.15), Ravine (punch=1.20, sat=1.16).
fn agx_punchy_linear(hdr_in: vec3f, punch: f32, sat: f32) -> vec3f {
    let inset = mat3x3f(
        vec3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3f(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3f(0.0792237451477643, 0.0791661274605434, 0.879142973793104));
    let outset = mat3x3f(
        vec3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3f(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3f(-0.0990297440797205, -0.0989611768448433, 1.15107367264116));
    let x = clamp((log2(max(inset * max(hdr_in, vec3f(1e-6)), vec3f(1e-6))) + 12.47393) / 16.5, vec3f(0.0), vec3f(1.0));
    let x2 = x * x;
    let x4 = x2 * x2;
    let y = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
    let base = clamp(outset * y, vec3f(0.0), vec3f(1.0));
    let punched = pow(max(base, vec3f(1e-6)), vec3f(max(punch, 0.1)));
    let lum = dot(punched, vec3f(0.2126, 0.7152, 0.0722));
    let vivid = clamp(vec3f(lum) + sat * (punched - vec3f(lum)), vec3f(0.0), vec3f(1.0));
    return pow(max(vivid, vec3f(1e-6)), vec3f(2.2));
}
```
*(In `agx_postfx.wgsl`, `postfx_output` wraps `agx_punchy` via `select(srgb_to_linear(srgb_rgb), srgb_rgb, u.encode_srgb > 0.5)` — note `optics.loft` uses `pow(vivid, 2.2)` rather than piecewise `srgb_to_linear`.)*
