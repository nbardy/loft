# Loft v2.1 Optics, Dispersive Glass & Light-Wrap — API, Meta-Engine Integration & Visual Proof Library Spec

> Historical proposal. See the [Gate 2 audit](ASTRA_GATE2_CODE_AUDIT.md) for the implemented contract.

- **Status:** Stage 1 Proposal (pre-Astra 6.3 Architectural & API Critique Gate)
- **Branch / Worktree:** `feat/stdlib-optics-glass` (`/Users/nicholasbardy/git/_wt/stdlib-optics-glass`)
- **Author:** `@optics-api` (paired with `@optics-math`'s `design_docs/optics_glass_math_proposal.md`)
- **Architectural Red Lines:** **0 LOC in `crates/`**, **0 template holes**, **0 `Unused*` stubs**, **strict `@group(1/2/3)` discipline**, **0 regression on existing frame hashes**.

---

## 0. Verified Compiler & Branch Prerequisites (Must Land First)

Before Stage 2 edits any file under `stdlib/`:

1. **Worktree Rebase/Merge Prerequisite (Critical Finding):**
   - `feat/stdlib-optics-glass` is currently rooted at `fcaf41e6` (`feat/serenity-astra-v4`), which is **90 commits behind `main` (`b83b4195`)** and **2 commits ahead** (`2cf851cc`, `fcaf41e6`).
   - All Loft v2.1 infrastructure (`use wgsl`, `//@import`, `override`, `fuse { |> }`, `loft wgsl-check --forbid-holes`, `stdlib/post/{pipeline_fused,pipeline,optics,looks}.loft`, `stdlib/post/stages_*.wgsl`, `stdlib/engines/{forward_film_fused,film_readout_fused}.loft`, `corpus/seeds_v2/`) lives on `main` (`b83b4195`).
   - **Required Step 0 of Stage 2:** Merge `main` (`b83b4195`) into `feat/stdlib-optics-glass` (preserving Serenity v4's `scenes/serenity_studies/inserts/{surface,finish}.wgsl` commits) before authoring the new `stdlib/` modules.

2. **Verified Compiler Capabilities (0 LOC in `crates/`):**
   - **Multi-input opaque `@compute` stages inside `fuse { |> }`:** Confirmed in `crates/loft-passes/src/frame_pass.rs` (`flatten_fuse_body` lines 614–624 & `FuseEmitItem::Opaque` lines 773–801). Positional target arguments after the piped input (`let wrap = base |> lw::stage_light_wrap_depth(depth_tex, WRAP_GAIN: light_wrap_gain)`) bind sequentially to sampled/depth `@group(3)` handles (`in_cursor = 0, 1, ...`), while named args map to WGSL `override` constants.
   - **Multi-operand additive fuse wires:** Confirmed in `frame_pass.rs` (`FuseInput::Add`, lines 599–609). `(base + halo + wrap) |> ...` lowers cleanly into chained `CombineAdd` nodes fused into the final fragment cluster.
   - **Per-entry `naga::compact` dead-binding stripping:** Confirmed in `frame_pass.rs` line 776 (`compact: true`). A multi-entry WGSL file (like `stages_light_wrap.wgsl`) can declare separate `@group(3)` texture handles (`DepthTex`, `GuideTex`, `VisTex`), and each entry point retains **only** the handles it references — zero `Unused*` stubs needed.
   - **Stock store binding constraint (important!):** Confirmed in `crates/loft-passes/src/program.rs` (`FrameView`, line 66) and `frame_pass.rs` (`stock_alias_view`, lines 494–500 & `bind_wire`, lines 682–689):
     - There is **no** `FrameView::DepthBuf` (stock `DepthBuf` is an internal render-pass attachment, not a sampleable `FrameView`).
     - Sampleable depth in Loft exists in **exactly three real representations**:
       1. Declared `target <Name>: depth32f view` (`texture_depth_2d`, e.g., `SceneDepth` in `RasterPbr`, `forward_film`, Serenity `inserts`).
       2. Declared `target <Name>: rgba16f view` storing linear distance in `.w` (`texture_2d<f32>`, e.g., `AaaGuide` in `realtime_aaa`, `SensorInput` in `film_readout`, `NormalDepth` in `studio_pathtrace_4k`).
       3. Stock `Vis64` (`texture_2d<u32>`, via `FrameView::Visibility` / `reads [Vis64 as VisTex]`, encoding `hit.x == 0xffffffffu` for sky and `bitcast<f32>(hit.y)` for linear ray distance in metres — used by `Realtime` and `post_pipeline`).
     - Our `light_wrap` API therefore explicitly supports all three real formats with **zero** `crates/` changes.
   - **WGSL stage legality for `dpdx`/`dpdy`:** Hardware screen derivatives (`dpdx`, `dpdy`) are **fragment-only** in WebGPU/Naga and MUST execute in uniform control flow (before any `discard`). Core compute/path-tracer libraries (`edge_optics.wgsl`) MUST NOT contain `dpdx`/`dpdy`; fragment derivative wrappers live in a dedicated 2-function companion (`edge_optics_frag.wgsl`) that `//@import`s `edge_optics.wgsl`.
   - **Linter & Validator Gates (all new files must pass):**
     - `python3 tools/wgsl_lint.py --forbid-holes --strict-groups stdlib/materials/edge_optics* stdlib/materials/glass* stdlib/post/light_wrap* stdlib/post/stages_light_wrap.wgsl`
     - `target/lab/loft wgsl-check --forbid-holes stdlib/materials/edge_optics.wgsl stdlib/materials/edge_optics_frag.wgsl stdlib/materials/glass.wgsl stdlib/post/light_wrap.wgsl stdlib/post/stages_light_wrap.wgsl`
     - `uv run --script tools/check_loft_grammar.py stdlib/materials/edge_optics.loft stdlib/materials/glass.loft stdlib/post/light_wrap.loft stdlib/post/pipeline_fused.loft stdlib/post/pipeline.loft stdlib/post/looks.loft stdlib/post/optics.loft`

---

## 1. Exact Loft v2.1 Module Layout & Public Signatures

Every new module follows a clean two-layer v2.1 split:
- **Pure WGSL libraries** (`0` `@group/@binding`, `0` entry points, `0` template holes, `0` `frame` globals) imported via `//@import` by any authored WGSL pass, rasterizer, or path tracer.
- **Standalone v2.1 WGSL stage/entry modules** (`//@import`, `override`, strict `@group(1/2/3)` discipline) consumed via `use wgsl` and `fuse { |> }`.
- **Pure `.loft` modules** providing `std430`-aligned `// loft-struct:` paired records, preset builders, pure-`.loft` SDF/material `fn` & `lobe` helpers (directly callable inside `kind { material(p, n) { ... } }` with zero templates), and composable v2.1 `pub schedule` entry points.

### 1.1 `stdlib/materials/edge_optics` (Metal Tubes, Chamfers, Corners & Curvature Edges)

**Files:**
- `stdlib/materials/edge_optics.wgsl` — Pure compute+fragment+path-tracer WGSL library (`//@import "pbr_layers.wgsl" as pbr`; zero `dpdx`/`dpdy`, zero bindings, zero entry points).
- `stdlib/materials/edge_optics_frag.wgsl` — Fragment-only derivative convenience wrappers (`//@import "edge_optics.wgsl" as eo`; calls `dpdx`/`dpdy` in uniform control flow).
- `stdlib/materials/edge_optics.loft` — Paired structs, material presets, pure-`.loft` cone-AA / F82 / curvature-rim helpers, and `pub lobe ggx_edge` (prelude-safe: 0 kinds, 0 builds, 0 schedules).

#### Aligned Struct Layouts (`std430`, 16-byte multiples, `// loft-struct:` paired)

| Struct | Stride / Align | Fields (exact Loft ↔ WGSL layout) | Field Semantics |
| --- | --- | --- | --- |
| `EdgeOpticsParams` | **48 B** / 16 B | `aa: v4` (`vec4f`) @0<br>`grazing: v4` (`vec4f`) @16<br>`crevice: v4` (`vec4f`) @32 | `aa = (variance_scale, variance_cap, min_rough, max_rough)` (Kaplanyan-Hill / Toksvig scale, variance clamp, roughness bounds)<br>`grazing = (ms_gain, f82_weight, rim_gain, rim_power)` (Turquin multi-scatter gain `[0,1]`, F82 grazing dip weight `[0,1]`, analytic bevel rim gain, grazing exponent)<br>`crevice = (bevel_radius_m, crevice_strength, contact_bias, aniso_cap)` (micro-bevel radius in m, concave darkening `[0,1]`, contact bias, max aniso aspect) |
| `EdgeOpticsEval` | **32 B** / 16 B | `fresnel_ms: v4` (`vec4f`) @0<br>`aa_occ: v4` (`vec4f`) @16 | `fresnel_ms = (f_ms.r, f_ms.g, f_ms.b, grazing_rim)` (energy-conserving F82 × Turquin multi-scatter Fresnel RGB + `[0,1]` curvature bevel rim catch)<br>`aa_occ = (rough_x_aa, rough_y_aa, crevice_atten, bevel_boost)` (filtered roughness `(rx, ry)`, concave/contact attenuation `[0,1]`, micro-bevel highlight weight) |

#### Public WGSL Signatures (`stdlib/materials/edge_optics.wgsl`)

```wgsl
//@import "pbr_layers.wgsl" as pbr

// loft-struct: EdgeOpticsParams
struct EdgeOpticsParams { aa: vec4f, grazing: vec4f, crevice: vec4f }
// loft-struct: EdgeOpticsEval
struct EdgeOpticsEval { fresnel_ms: vec4f, aa_occ: vec4f }

fn edge_optics_defaults() -> EdgeOpticsParams;

// Isotropic Kaplanyan-Hill / Toksvig normal-derivative roughness variance AA (compute + fragment safe).
fn edge_spec_aa_deriv(dn_dx: vec3f, dn_dy: vec3f, rough: f32, params: EdgeOpticsParams) -> f32;

// Anisotropic tangent-frame slope-covariance AA for turned/brushed tubes & cylindrical shafts.
fn edge_spec_aa_aniso(
  dn_dx: vec3f, dn_dy: vec3f,
  tangent: vec3f, bitangent: vec3f,
  rough_xy: vec2f, params: EdgeOpticsParams
) -> vec2f;

// Ray-cone / curvature roughness AA for @compute path tracers & SDF raymarchers (no dpdx/dpdy).
// mean_curv = H (1/m), gauss_curv = K (1/m^2), cone_width_m = pixel footprint at hit in metres.
fn edge_spec_aa_cone(
  rough: f32, mean_curv: f32, gauss_curv: f32,
  cone_width_m: f32, params: EdgeOpticsParams
) -> f32;

// Conductor F82 grazing Fresnel + Turquin multi-scatter energy conservation (via pbr::pbr_ggx_multiscatter).
// Guarantees bounded response with zero dark-edge energy loss or blown-out grazing strips.
fn edge_grazing_fresnel(
  f0: vec3f, edge_tint: vec3f, metal: f32,
  ndotv: f32, rough: f32, params: EdgeOpticsParams
) -> vec3f;

// Geometry-agnostic micro-bevel grazing rim response from SDF Hessian (H, K) or mesh curvature.
fn edge_curvature_rim(
  n: vec3f, v: vec3f,
  mean_curv: f32, gauss_curv: f32,
  params: EdgeOpticsParams
) -> f32;

// Concave crevice & contact darkening hook returning attenuation multiplier in [0, 1].
fn edge_crevice_darken(concave_curv: f32, contact_occ: f32, params: EdgeOpticsParams) -> f32;

// Single-call composite edge-optics evaluation (takes explicit derivatives or zero vectors + curvature).
fn edge_optics_eval_full(
  n: vec3f, v: vec3f, f0: vec3f, edge_tint: vec3f, metal: f32,
  rough_xy: vec2f, dn_dx: vec3f, dn_dy: vec3f, tangent: vec3f,
  mean_curv: f32, gauss_curv: f32, contact_occ: f32,
  params: EdgeOpticsParams
) -> EdgeOpticsEval;
```

#### Fragment-Only Derivative Wrappers (`stdlib/materials/edge_optics_frag.wgsl`)

```wgsl
//@import "edge_optics.wgsl" as eo

// MUST be called in uniform fragment control flow BEFORE any `discard`!
fn edge_spec_aa(n: vec3f, rough: f32, params: EdgeOpticsParams) -> f32 {
  let dn_dx = dpdx(n);
  let dn_dy = dpdy(n);
  return eo::edge_spec_aa_deriv(dn_dx, dn_dy, rough, params);
}

fn edge_spec_aa_vec2(n: vec3f, tangent: vec3f, rough_xy: vec2f, params: EdgeOpticsParams) -> vec2f {
  let dn_dx = dpdx(n);
  let dn_dy = dpdy(n);
  let bitangent = normalize(cross(n, tangent));
  return eo::edge_spec_aa_aniso(dn_dx, dn_dy, tangent, bitangent, rough_xy, params);
}
```

#### Public Pure-Loft Signatures (`stdlib/materials/edge_optics.loft`)

```loft
pub struct EdgeOpticsParams { aa: v4, grazing: v4, crevice: v4 }
pub struct EdgeOpticsEval { fresnel_ms: v4, aa_occ: v4 }

pub fn edge_optics_defaults() -> EdgeOpticsParams
pub fn edge_optics_machined_steel() -> EdgeOpticsParams
pub fn edge_optics_brushed_brass() -> EdgeOpticsParams
pub fn edge_optics_painted_hull() -> EdgeOpticsParams

# Pure-Loft helpers callable directly inside `kind { material(p, n) { ... } }`:
pub fn edge_spec_aa_cone(rough: f, mean_curv: f, cone_width_m: f) -> f
pub fn edge_grazing_fresnel(f0: rgb, edge_tint: rgb, metal: f, ndotv: f, rough: f) -> rgb
pub fn edge_curvature_rim(n: rgb, v: rgb, mean_curv: f, bevel_radius_m: f) -> f
pub fn edge_crevice_darken(concave_curv: f, contact_occ: f, strength: f) -> f

# Drop-in curvature-AA + F82 + Kulla-Conty upgrade to `stdlib::materials::bsdf::ggx`:
pub lobe ggx_edge(
  albedo: rgb, edge_tint: rgb, rough: f, metal: f,
  mean_curv: f, cone_width_m: f,
  n: rgb, v: rgb, l: rgb
)
```

---

### 1.2 `stdlib/materials/glass` (Dispersive Dielectric Refraction, BSDF & Screen-Space Glass)

**Files:**
- `stdlib/materials/glass.wgsl` — Pure WGSL library (0 `@group/@binding`, 0 entry points, 0 template holes, compute+fragment+path-tracer safe). Screen-space refraction functions take caller-owned `texture_2d<f32>` / `texture_depth_2d` handles by parameter so any rasterizer or SDF renderer can call them without binding conflicts.
- `stdlib/materials/glass.loft` — Paired structs, calibrated optical presets (`crown`, `quartz`, `laminated_windscreen`, `flint_prism`, `emerald_thick`), pure-`.loft` optical helpers, and `pub lobe glass_thin` (prelude-safe: 0 kinds, 0 builds, 0 schedules).

#### Aligned Struct Layouts (`std430`, 16-byte multiples, `// loft-struct:` paired)

| Struct | Stride / Align | Fields (exact Loft ↔ WGSL layout) | Field Semantics |
| --- | --- | --- | --- |
| `GlassParams` | **64 B** / 16 B | `optical: v4` (`vec4f`) @0<br>`absorption: v4` (`vec4f`) @16<br>`laminate: v4` (`vec4f`) @32<br>`screen: v4` (`vec4f`) @48 | `optical = (ior_d, abbe_number, roughness, thickness_m)` (`abbe_number <= 0.0` disables dispersion)<br>`absorption = (sigma_a_r, sigma_a_g, sigma_a_b, scatter_albedo)` ($\sigma_a$ in $\text{m}^{-1}$ for $T(\lambda)=e^{-\sigma_a d}$)<br>`laminate = (frost_width_m, frost_rough_add, dust_density, inner_reflect_cap)` (generic edge/gasket perimeter scatter; `frost_width_m <= 0.0` disables)<br>`screen = (refract_scale, depth_guard_m, edge_fade_uv, dispersion_px_max)` (depth-thickness anti-leak guard & UV safety bounds for `glass_screen_refract`) |
| `GlassDispersionIor` | **16 B** / 16 B | `ior_rgb: v3` (`vec3f`) @0<br>`abbe: f` (`f32`) @12 | Cauchy-fitted Fraunhofer C/d/F indices `(n_656nm, n_588nm, n_486nm)` + clamped Abbe $V_d$ |
| `GlassBsdfSample` | **48 B** / 16 B | `wi_pdf: v4` (`vec4f`) @0<br>`weight_tir: v4` (`vec4f`) @16<br>`meta: v4` (`vec4f`) @32 | `wi_pdf = (wi.x, wi.y, wi.z, pdf)` (sampled tangent-frame direction + solid-angle PDF)<br>`weight_tir = (weight.r, weight.g, weight.b, is_transmission)` (`1.0` transmitted, `0.0` reflected/TIR)<br>`meta = (eta_used, fresnel_r, wavelength_nm, lobe_flags)` (bit 0 = TIR, bit 1 = hero-dispersive) |
| `GlassScreenResult` | **32 B** / 16 B | `radiance_alpha: v4` (`vec4f`) @0<br>`refract_info: v4` (`vec4f`) @16 | `radiance_alpha = (radiance.rgb, alpha)` (pre-tonemap linear HDR glass output + alpha)<br>`refract_info = (uv_g.x, uv_g.y, fresnel_r, tir_mask)` (green-channel refracted UV, Fresnel reflectance, `[0,1]` TIR bevel indicator) |

#### Public WGSL Signatures (`stdlib/materials/glass.wgsl`)

```wgsl
// loft-struct: GlassParams
struct GlassParams { optical: vec4f, absorption: vec4f, laminate: vec4f, screen: vec4f }
// loft-struct: GlassDispersionIor
struct GlassDispersionIor { ior_rgb: vec3f, abbe: f32 }
// loft-struct: GlassBsdfSample
struct GlassBsdfSample { wi_pdf: vec4f, weight_tir: vec4f, meta: vec4f }
// loft-struct: GlassScreenResult
struct GlassScreenResult { radiance_alpha: vec4f, refract_info: vec4f }

// --- 1. Core Optical Primitives (shared by both path tracer and rasterizer) ---
fn glass_defaults() -> GlassParams;
fn glass_cauchy_ior_rgb(ior_d: f32, abbe_v: f32) -> GlassDispersionIor;
fn glass_cauchy_ior_lambda(ior_d: f32, abbe_v: f32, lambda_nm: f32) -> f32;
fn glass_fresnel_dielectric(cos_i: f32, eta_i: f32, eta_t: f32) -> f32;
// Returns vec4f(wt.xyz, 1.0) on valid refraction, or vec4f(reflect_dir, 0.0) on TIR.
fn glass_refract_snell(wi_toward_surf: vec3f, n: vec3f, eta_i_over_t: f32) -> vec4f;
fn glass_beer_lambert(sigma_a: vec3f, dist_m: f32) -> vec3f;
// Generic perimeter/gasket scatter (generalizes Serenity 32 mm dust with 0 hardcoded coords).
// Returns vec3f(scatter_mask, rough_delta, transmit_atten).
fn glass_laminate_edge(
  edge_dist_m: f32, ndotv: f32, grit_noise: f32, params: GlassParams
) -> vec3f;

// --- 2. Path-Tracer Walter 2007 GGX Transmission BSDF (Local +Z = N, wo.z > 0) ---
fn eval_glass_bsdf(
  wo: vec3f, wi: vec3f, eta_i: f32, eta_t: f32, rough: f32, params: GlassParams
) -> vec3f;

fn pdf_glass_bsdf(wo: vec3f, wi: vec3f, eta_i: f32, eta_t: f32, rough: f32) -> f32;

// Samples VNDF microfacet reflection or rough Snell refraction + optional hero-wavelength Cauchy dispersion.
// xi.xy = microfacet VNDF uniform, xi.z = Fresnel reflect/refract uniform, hero_u = wavelength uniform in [0,1).
fn sample_glass_bsdf(
  wo: vec3f, entering: bool, xi: vec3f, hero_u: f32, params: GlassParams
) -> GlassBsdfSample;

// --- 3. Fast Raster & SDF Screen-Space Refraction (0 global bindings; caller passes textures) ---
// Depth-buffer (NDC depth32f) variant — for RasterPbr, forward_film, Serenity, custom raster scenes.
fn glass_screen_refract(
  opaque_tex: texture_2d<f32>,
  depth_tex: texture_depth_2d,
  pixel: vec2i,
  screen_uv: vec2f,
  world_pos: vec3f,
  n_world: vec3f,
  v_world: vec3f,
  view_proj: mat4x4f,
  inv_view_proj: mat4x4f,
  front_facing: bool,
  refl_radiance: vec3f,
  edge_dist_m: f32,
  grit_noise: f32,
  params: GlassParams
) -> GlassScreenResult;

// Linear-depth (rgba16f where .w = linear ray distance m, <= 0 = sky) variant — for realtime_aaa / SDFs.
fn glass_screen_refract_linear(
  opaque_tex: texture_2d<f32>,
  guide_tex: texture_2d<f32>,
  pixel: vec2i,
  screen_uv: vec2f,
  world_pos: vec3f,
  ray_depth_m: f32,
  n_world: vec3f,
  v_world: vec3f,
  view_proj: mat4x4f,
  front_facing: bool,
  refl_radiance: vec3f,
  edge_dist_m: f32,
  grit_noise: f32,
  params: GlassParams
) -> GlassScreenResult;
```

**Anti-Leak Depth Guard & Fallback Contract for `glass_screen_refract`:**
- For each spectral channel $c \in \{R, G, B\}$, compute the double-refracted exit point `p_exit_c = world_pos + wt_c * (thickness / max(abs(dot(n, wt_c)), 0.25))`, project to `uv_c`, clamp pixel delta to `params.screen.w` (`dispersion_px_max`).
- Sample `depth_tex` at `uv_c`, unproject to view/world distance `d_tap`, and reject the tap whenever `d_tap < d_glass - params.screen.y` (a foreground occluder is in front of the glass) OR `uv_c` exits the screen border (`edge_fade_uv`). Rejected taps smoothly fall back to unperturbed `screen_uv` so foreground silhouettes NEVER bleed into refracted glass!

#### Public Pure-Loft Signatures (`stdlib/materials/glass.loft`)

```loft
pub struct GlassParams { optical: v4, absorption: v4, laminate: v4, screen: v4 }
pub struct GlassDispersionIor { ior_rgb: v3, abbe: f }
pub struct GlassBsdfSample { wi_pdf: v4, weight_tir: v4, meta: v4 }
pub struct GlassScreenResult { radiance_alpha: v4, refract_info: v4 }

pub fn glass_crown_clear() -> GlassParams
pub fn glass_fused_quartz() -> GlassParams
pub fn glass_laminated_windscreen() -> GlassParams
pub fn glass_flint_prism() -> GlassParams
pub fn glass_emerald_thick() -> GlassParams

pub fn glass_fresnel_dielectric(cos_i: f, eta_i: f, eta_t: f) -> f
pub fn glass_cauchy_ior(ior_d: f, abbe_v: f) -> rgb
pub fn glass_beer_lambert(sigma_a: rgb, dist_m: f) -> rgb
pub lobe glass_thin(tint: rgb, ior: f, rough: f, thickness_m: f, n: rgb, v: rgb, l: rgb)
```

---

### 1.3 `stdlib/post/light_wrap` (Depth-Gated Optical Edge Light-Wrap & Veiling Glare)

**Files (mirroring `optics.wgsl` + `stages_halation.wgsl` + `optics.loft`):**
- `stdlib/post/light_wrap.wgsl` — Pure WGSL library (`//@import "optics.wgsl" as opt`, 0 `@group/@binding`, 0 entry points). Provides the exact 2-scale depth-gated optical PSF for all 3 Loft depth representations (`texture_depth_2d`, linear `texture_2d<f32>.w`, and `Vis64` `texture_2d<u32>`).
- `stdlib/post/stages_light_wrap.wgsl` — Standalone v2.1 `fuse { |> }` opaque `@compute @workgroup_size(8, 8)` barrier stages + standalone pass entry points (`//@import "light_wrap.wgsl" as lw`, `override` constants, strict `@group(3)` bindings).
- `stdlib/post/light_wrap.loft` — `LightWrapRow` struct, calibrated presets, and composable standalone schedules (`light_wrap_depth`, `light_wrap_linear`, `light_wrap_vis64`) using `use wgsl "stages_light_wrap.wgsl" as lw` and `reads [X as Y] / writes [X as Y]`.

#### Aligned Struct Layout (`std430`, `// loft-struct:` paired)

| Struct | Stride / Align | Fields | Semantics |
| --- | --- | --- | --- |
| `LightWrapRow` | **48 B** / 16 B | `params_a: v4` (`vec4f`) @0<br>`params_b: v4` (`vec4f`) @16<br>`spectral: v4` (`vec4f`) @32 | `params_a = (gain, depth_thresh, inner_radius_px, outer_radius_px)` (`gain <= 0.0` guarantees exact `vec3f(0.0)` identity)<br>`params_b = (knee_thresh, peak_clamp, inner_weight, outer_weight)` (`inner_weight + outer_weight <= 1.0`, Jimenez C1 knee via `opt::optics_halation_energy`)<br>`spectral = (tint_r, tint_g, tint_b, chroma_spread_px)` (wavelength-dependent edge dispersion/halation bleed) |

#### Public WGSL Library (`stdlib/post/light_wrap.wgsl`)

```wgsl
//@import "optics.wgsl" as opt

// loft-struct: LightWrapRow
struct LightWrapRow { params_a: vec4f, params_b: vec4f, spectral: vec4f }

fn light_wrap_defaults() -> LightWrapRow;        // gain = 0.0 (identity)
fn light_wrap_orbital_preset() -> LightWrapRow;  // gain = 0.18, depth_thresh = 0.12, 2.0 / 6.5 px

// Strict one-way background-over-foreground discontinuity gate:
// Returns 0.0 when center pixel is sky/background OR tap is closer/coplanar (z_tap <= z_center).
// Ramps smoothly 0 -> 1 ONLY when z_tap >> z_center beyond depth_thresh.
fn light_wrap_depth_gate_ndc(z_center: f32, z_tap: f32, depth_thresh: f32) -> f32;
fn light_wrap_depth_gate_linear(d_center: f32, d_tap: f32, depth_thresh: f32) -> f32;

// 2-scale radial/golden-angle PSF evaluators returning pure additive wrap radiance (0.0 when gain <= 0).
fn light_wrap_eval_depth(
  src_tex: texture_2d<f32>, depth_tex: texture_depth_2d, px: vec2i, cfg: LightWrapRow
) -> vec3f;

fn light_wrap_eval_linear(
  src_tex: texture_2d<f32>, guide_tex: texture_2d<f32>, px: vec2i, cfg: LightWrapRow
) -> vec3f;

fn light_wrap_eval_vis64(
  src_tex: texture_2d<f32>, vis_tex: texture_2d<u32>, px: vec2i, cfg: LightWrapRow
) -> vec3f;
```

#### Standalone `fuse { |> }` & Pass Stages (`stdlib/post/stages_light_wrap.wgsl`)

```wgsl
//@import "light_wrap.wgsl" as lw

override WRAP_GAIN: f32 = 0.0;
override WRAP_DEPTH_THRESH: f32 = 0.12;
override WRAP_INNER_PX: f32 = 2.0;
override WRAP_OUTER_PX: f32 = 6.5;
override WRAP_KNEE: f32 = 0.45;
override WRAP_CLAMP: f32 = 16.0;
override WRAP_INNER_W: f32 = 0.58;
override WRAP_OUTER_W: f32 = 0.42;
override WRAP_TINT_R: f32 = 1.00;
override WRAP_TINT_G: f32 = 1.00;
override WRAP_TINT_B: f32 = 1.00;
override WRAP_CHROMA_PX: f32 = 0.35;

// Strict @group(3) handle-only discipline; naga::compact retains only handles used per entry point!
@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var DepthTex: texture_depth_2d;
@group(3) @binding(2) var GuideTex: texture_2d<f32>;
@group(3) @binding(3) var VisTex: texture_2d<u32>;
@group(3) @binding(4) var Dst: texture_storage_2d<rgba16float, write>;

// --- Fuse barrier entries: write pure additive delta `vec4f(wrap_rgb, 0.0)` ---
// So `(base + halo + wrap).a == base.a` and `WRAP_GAIN == 0.0` is a bit-exact `+ 0.0` identity!
@compute @workgroup_size(8, 8)
fn stage_light_wrap_depth(@builtin(global_invocation_id) gid: vec3u);  // binds Src (0), DepthTex (1), Dst (4)

@compute @workgroup_size(8, 8)
fn stage_light_wrap_linear(@builtin(global_invocation_id) gid: vec3u); // binds Src (0), GuideTex (2), Dst (4)

// Packed-alpha linear depth variant (e.g. SensorInput where Src.w == linear depth m):
@compute @workgroup_size(8, 8)
fn stage_light_wrap_packed(@builtin(global_invocation_id) gid: vec3u); // binds Src (0), Dst (4)

// --- Standalone compositing entries: write `vec4f(src.rgb + wrap_rgb, src.a)` ---
@compute @workgroup_size(8, 8)
fn apply_light_wrap_depth(@builtin(global_invocation_id) gid: vec3u);  // binds Src, DepthTex, Dst

@compute @workgroup_size(8, 8)
fn apply_light_wrap_linear(@builtin(global_invocation_id) gid: vec3u); // binds Src, GuideTex, Dst

@compute @workgroup_size(8, 8)
fn apply_light_wrap_vis64(@builtin(global_invocation_id) gid: vec3u);  // binds Src, VisTex, Dst
```

#### Public Loft Schedules (`stdlib/post/light_wrap.loft`)

```loft
use wgsl "stages_light_wrap.wgsl" as lw

pub struct LightWrapRow { params_a: v4, params_b: v4, spectral: v4 }

pub fn light_wrap_defaults() -> LightWrapRow
pub fn light_wrap_orbital() -> LightWrapRow
pub fn light_wrap_studio_rim() -> LightWrapRow

# Standalone drop-in pass for raster/depth32f engines (zero template holes, explicit aliases):
pub schedule light_wrap_depth(
  src_hdr, depth_tex, dst_hdr,
  gain = 0.0, depth_thresh = 0.12, inner_px = 2.0, outer_px = 6.5,
  knee = 0.45, chroma_px = 0.35
) {
  pass light_wrap reads [src_hdr as Src, depth_tex as DepthTex] writes [dst_hdr as Dst] {
    dispatch(lw::apply_light_wrap_depth, dst_hdr,
      WRAP_GAIN: gain, WRAP_DEPTH_THRESH: depth_thresh,
      WRAP_INNER_PX: inner_px, WRAP_OUTER_PX: outer_px,
      WRAP_KNEE: knee, WRAP_CHROMA_PX: chroma_px)
  }
}

# Standalone drop-in pass for linear-depth guide engines (AaaGuide, SensorInput, NormalDepth):
pub schedule light_wrap_linear(
  src_hdr, guide_tex, dst_hdr,
  gain = 0.0, depth_thresh = 0.12, inner_px = 2.0, outer_px = 6.5,
  knee = 0.45, chroma_px = 0.35
) {
  pass light_wrap reads [src_hdr as Src, guide_tex as GuideTex] writes [dst_hdr as Dst] {
    dispatch(lw::apply_light_wrap_linear, dst_hdr,
      WRAP_GAIN: gain, WRAP_DEPTH_THRESH: depth_thresh,
      WRAP_INNER_PX: inner_px, WRAP_OUTER_PX: outer_px,
      WRAP_KNEE: knee, WRAP_CHROMA_PX: chroma_px)
  }
}

# Standalone drop-in pass for stock Realtime (Vis64 + ColorHdr) via stock_alias_view:
pub schedule light_wrap_vis64(
  dst_hdr,
  gain = 0.0, depth_thresh = 0.12, inner_px = 2.0, outer_px = 6.5,
  knee = 0.45, chroma_px = 0.35
) {
  pass light_wrap reads [ColorHdr as Src, Vis64 as VisTex] writes [dst_hdr as Dst] {
    dispatch(lw::apply_light_wrap_vis64, dst_hdr,
      WRAP_GAIN: gain, WRAP_DEPTH_THRESH: depth_thresh,
      WRAP_INNER_PX: inner_px, WRAP_OUTER_PX: outer_px,
      WRAP_KNEE: knee, WRAP_CHROMA_PX: chroma_px)
  }
}
```

---

## 2. Meta-Engine & Prelude Integration Plan

### 2.1 Post-Processing Pipelines (`pipeline_fused.loft`, `pipeline.loft`, `looks.loft`, `optics.loft`)

1. **`stdlib/post/pipeline_fused.loft` (0 regression on `smoke_fuse_post.loft` + depth-gated fused siblings):**
   - **Backward-compatibility guarantee:** Existing 1-input schedules (`post_pipeline_fused(src_hdr, ...)`, `post_pipeline_fused_agx(src_hdr, ...)`, `post_pipeline_fused_to(src_hdr, dst_hdr, ...)`) do **not** have a depth input and are asserted for exact 3-pass fused / 7-pass `--no-fuse` counts by `scenes/smoke_fuse_post.loft`. They remain **100% untouched** (zero hash change, zero extra pass overhead, and never fake depth-less wrap!).
   - **Depth-coupled fused schedules (added to `stdlib/post/pipeline_fused.loft`, importing `use wgsl "stages_light_wrap.wgsl" as lw`):**
     - `post_pipeline_fused_depth(src_hdr, depth_tex, exposure_ev = 0.0, grade_gamma = 1.14, halo_gain = 0.22, light_wrap_gain = 0.0, wrap_depth_thresh = 0.12, contrast = 1.15, lut_mix = 0.65, vignette = 0.10)`
     - `post_pipeline_fused_agx_depth(src_hdr, depth_tex, exposure_ev = 0.0, halo_gain = 0.14, light_wrap_gain = 0.0, wrap_depth_thresh = 0.12, agx_punch = 1.24, lut_mix = 0.75, vignette = 0.14)`
     - `post_pipeline_fused_linear(src_hdr, guide_tex, exposure_ev = 0.0, grade_gamma = 1.14, halo_gain = 0.22, light_wrap_gain = 0.0, wrap_depth_thresh = 0.12, contrast = 1.15, lut_mix = 0.65, vignette = 0.10)`
     - `post_pipeline_fused_to_depth(src_hdr, depth_tex, dst_hdr, ...)`
   - **Exact fused topology (4 passes fused vs 9 `--no-fuse`):**
     ```loft
     fuse {
       let base = src_hdr
         |> grade::stage_exposure(EXPOSURE_EV: exposure_ev)
         |> grade::stage_grade_linear(GRADE_GAMMA: grade_gamma)
       let halo = base |> hal::stage_halation(HALO_GAIN: halo_gain)
       let wrap = base |> lw::stage_light_wrap_depth(
         depth_tex,
         WRAP_GAIN: light_wrap_gain,
         WRAP_DEPTH_THRESH: wrap_depth_thresh
       )
       Swapchain = (base + halo + wrap)
         |> drt::stage_opendrt(DRT_CONTRAST: contrast)
         |> lut::stage_print_2383(LUT_MIX: lut_mix)
         |> drt::stage_finish_swapchain(VIGNETTE_AMT: vignette)
     }
     ```
   - When `light_wrap_gain = 0.0` (the default), `stage_light_wrap_depth` returns immediately with `vec4f(0.0)`, so `(base + halo + wrap)` is bit-exact identical to `(base + halo)`.

2. **`stdlib/post/pipeline.loft`, `pipeline.wgsl`, `looks.loft`, `optics.loft`:**
   - **`PostPipelineRow` (`looks.loft` + `pipeline.wgsl`):** Extend from 96 B (6 × `v4`) to **112 B** (7 × `v4`) by appending `wrap: v4` = `(wrap_gain, depth_thresh, outer_px, chroma_spread)` (verified zero external binary consumers hardcode 96 B; `// loft-struct: PostPipelineRow` keeps `wgsl_lint.py` checking ABI parity).
   - **Bit-exact preset preservation:** Existing presets `0..5` (`look_neutral_opendrt`, `look_agx_punchy`, `look_vision3_orbital`, `look_dune_35mm`, `look_imax_65mm`, `look_storm_amber`) set `wrap = v4(0.0, 0.12, 6.5, 0.35)` — **0.0 gain default ⇒ 0 hash regression**.
   - **Opt-in cinema preset & combinator:**
     - Add `pub fn look_vision3_orbital_wrap() -> PostPipelineRow` (preset `6` in `post_preset_row`: identical to `look_vision3_orbital()` with `wrap = v4(0.18, 0.12, 6.5, 0.35)`).
     - Add `pub fn with_light_wrap(row: PostPipelineRow, gain: f, depth_thresh: f, outer_px: f, chroma_px: f) -> PostPipelineRow` so ANY look (`look_dune_35mm`, `look_imax_65mm`, etc.) enables light-wrap in one expression.
   - **`pipeline.wgsl` + `pipeline.loft`:** Pass `light_wrap: "light_wrap.wgsl"` into `post_di_present` (which already binds `hdr_tex` and `vis_tex` / `Vis64`). Immediately after halation, if `cfg.wrap.x > 1e-4`, add `light_wrap_eval_vis64(hdr_tex, vis_tex, px, ...)`. When `cfg.wrap.x <= 1e-4`, branch skips completely.
   - **`stdlib/post/optics.loft` (`OpticalFilmRow`, 64 B unchanged):** Assign currently unused `misc.w` to `light_wrap_gain` (`0.0` in `optical_film_neutral`, `optical_film_vision3_500t`, `optical_film_imax_65mm`; add `optical_film_vision3_orbital()` with `misc.w = 0.18` and `optical_film_with_light_wrap(row, gain)`).

### 2.2 Meta-Engine Consumption (`stdlib/engines/` & `stdlib/render/`)

| Meta-Engine / Pipeline | How It Consumes `edge_optics`, `glass` & `light_wrap` | Hash-Safety / Opt-In Mechanism |
| --- | --- | --- |
| **`RasterPbr`, `RasterPbrRt`, `RasterPbrInstanced`** (`stdlib/engines/raster_pbr.loft`, `stdlib/render/pbr_{gbuffer,glass_forward,reflect_resolve}.wgsl`) | • `pbr_gbuffer.wgsl`: `//@import "../materials/edge_optics_frag.wgsl"` → `edge_spec_aa(n, roughness, params)` in uniform control flow **before** masked `discard`.<br>• `pbr_reflect_resolve.wgsl`: `//@import "../materials/edge_optics.wgsl"` → `edge_grazing_fresnel` (Turquin multi-scatter + F82) for conductors.<br>• `pbr_glass_forward.wgsl`: `//@import "../materials/edge_optics_frag.wgsl"` + `//@import "../materials/glass.wgsl"` → replaces flat unrefracted `OpaqueColor` load with `glass_screen_refract(OpaqueColor, SceneDepth, ...)` (Cauchy RGB dispersion, Beer-Lambert absorption, TIR bevel rim, anti-leak depth guard).<br>• Optional fused display recipe `raster_pbr_post_fused(light_wrap_gain = 0.0)` wrapping `post_pipeline_fused_depth(HistoryColor, SceneDepth, ...)`. | Opt-in via `PbrFrame[0].limits.w` feature bits (bit 8 = `edge_optics` AA+MS, bit 9 = dispersive `glass_screen_refract`); `0` default keeps every existing GLB/mesh hash bit-exact. |
| **`cinema_pathtrace` + `cinema_surface.wgsl`** (`stdlib/engines/cinema_pathtrace.loft`, `stdlib/engines/cinema_surface.wgsl`) | • `CINE_ALLOY`: `//@import "../materials/edge_optics.wgsl"` → feeds existing `CineRay.{width, spread}` (`span = ray.width + hit.distance * ray.spread`) into `edge_spec_aa_cone` and upgrades `cineFresnel` with `edge_grazing_fresnel` (Turquin MS + F82).<br>• **New additive event `const CINE_GLASS = 3u;`**: invokes `glass::sample_glass_bsdf(wo, entering, xi, hero_u, glass_params)` (Walter 2007 rough GGX transmission + hero-wavelength Cauchy dispersion + TIR) and applies `glass::glass_beer_lambert` along internal ray segments. | Strictly additive: `CINE_END=0u`, `CINE_ALLOY=1u`, `CINE_SHEET=2u` keep exact legacy behavior when `CINE_GLASS` is not emitted and `ms_gain == 0.0`. |
| **`forward_film_fused.loft`** (`stdlib/engines/forward_film_fused.loft` + `forward_film_stages.wgsl`) | • Add `pub schedule forward_film_fused_depth(plate_a, plate_b, scene_depth, out_target, ..., light_wrap_gain = 0.0)` adding `let wrap = sharp |> lw::stage_light_wrap_depth(scene_depth, WRAP_GAIN: light_wrap_gain)` and fusing `(sharp + glare + wrap) |> ff::stage_filmic_drt |> ff::stage_display_dither`. Directly generalizes Serenity's bespoke `watchVeil`. | Existing `forward_film_fused(plate_a, plate_b, out_target, ...)` unchanged; new sibling defaults `light_wrap_gain = 0.0`. |
| **`film_readout_fused.loft`** (`stdlib/engines/film_readout_fused.loft` + `film_readout_stages.wgsl`) | • `SensorInput` already carries linear distance in `.w` (`c.w`, preserved by `stage_coc_resolve`). Add optional `light_wrap_gain = 0.0` parameter to `sensor_preview_fused` using `lw::stage_light_wrap_packed(WRAP_GAIN: light_wrap_gain)` (or dedicated `sensor_preview_fused_wrap` to preserve exact 2-pass count of `sensor_preview_fused`). | Dedicated sibling `sensor_preview_fused_wrap` keeps existing `sensor_preview_fused` pass count & hashes untouched; defaults `light_wrap_gain = 0.0`. |
| **`realtime_aaa.loft`** (`stdlib/engines/realtime_aaa.loft`) | • `AaaGuide` stores `(world_N.xyz, linear_dist)` with `0 = sky`. Any scene calling `realtime_aaa` can invoke `light_wrap_linear(ColorHdr, AaaGuide, WrapHdr, gain: 0.16)` or swap `bloom_kawase` for `post_pipeline_fused_linear(ColorHdr, AaaGuide, light_wrap_gain: 0.16)`. | Zero breaking changes to `realtime_aaa(...)` signature. |
| **`Realtime` / `RealtimeMatched` / `Reference` (`kind` SDFs)** | • Auto-loaded prelude exports `ggx_edge`, `glass_thin`, `edge_spec_aa_cone`, `edge_grazing_fresnel`, `glass_cauchy_ior`, `glass_beer_lambert` directly into every `kind { material(p, n) { ... } }`.<br>• Schedule appends `light_wrap_vis64(WrapHdr, gain: 0.18)` or `post_pipeline(sky: ..., preset: 6)`. | Purely additive; existing `ggx` / `tonemap_aces` scenes unaffected. |

### 2.3 Prelude (`stdlib/core.loft`) & Documentation Discoverability

1. **`stdlib/core.loft` (strictly honoring line 14: *"Modules with kinds, builds or schedules stay opt-in"*):**
   - Add two pure-function/lobe prelude imports (zero kinds, zero builds, zero schedules, verified zero bare-name collisions with existing prelude):
     ```loft
     use stdlib::materials::edge_optics
     use stdlib::materials::glass
     ```
   - Keep `stdlib/post/light_wrap.loft` **opt-in** via `use stdlib::post::light_wrap` (because it declares `pub schedule`s and `use wgsl`, matching `stdlib/post/{bloom,optics,pipeline,pipeline_fused}.loft`), while making it automatically reachable through `post_pipeline_fused_depth` / `post_pipeline`.

2. **`stdlib/INDEX.md` exact additions:**
   - Update auto-loaded prelude callout to include `materials::edge_optics` and `materials::glass`.
   - Under **Materials, BSDFs & Procedural Noise**, add rows for:
     - `materials/edge_optics.loft` (`EdgeOpticsParams`, `EdgeOpticsEval`, `edge_spec_aa_deriv/aniso/cone`, `edge_grazing_fresnel`, `edge_curvature_rim`, `edge_crevice_darken`, `ggx_edge`; WGSL: `edge_optics.wgsl`, fragment wrapper `edge_optics_frag.wgsl`).
     - `materials/glass.loft` (`GlassParams`, `GlassDispersionIor`, `GlassBsdfSample`, `GlassScreenResult`, `glass_cauchy_ior_rgb/lambda`, `glass_fresnel_dielectric`, `glass_refract_snell`, `glass_beer_lambert`, `glass_laminate_edge`, `eval/pdf/sample_glass_bsdf`, `glass_screen_refract(_linear)`, `glass_thin`, calibrated presets; WGSL: `glass.wgsl`).
   - Under **Lighting, Sky, Integrators & Post**, add rows for:
     - `post/light_wrap.loft` (`LightWrapRow`, `light_wrap_depth`, `light_wrap_linear`, `light_wrap_vis64`; WGSL: `light_wrap.wgsl`, fused barriers `stages_light_wrap.wgsl`).
   - Update `post/pipeline_fused.loft`, `post/pipeline.loft`, `post/looks.loft`, `post/optics.loft` rows with `light_wrap_gain` / `look_vision3_orbital_wrap`.

3. **`docs/LOFT_CONSUMER_CONTEXT.md` exact additions:**
   - Add **Section 1.E: Edge Optics, Dispersive Glass & Depth-Gated Light-Wrap (`stdlib/materials/{edge_optics,glass}`, `stdlib/post/light_wrap`)** with:
     - Clear *"Never write bespoke scene-local specular-AA, glass refraction, or edge-veil hacks"* rule.
     - 4 copy-pasteable v2.1 usage patterns: (1) SDF `kind` using prelude `ggx_edge` + `glass_thin`, (2) Raster WGSL `//@import` of `edge_optics_frag.wgsl` + `glass.wgsl` (`glass_screen_refract` with uniform-control-flow rule), (3) Cinema path tracer `CINE_GLASS` (`sample_glass_bsdf`) + `edge_spec_aa_cone`, (4) `post_pipeline_fused_depth(..., light_wrap_gain: 0.18)` and `with_light_wrap(look_vision3_orbital(), ...)`.

---

## 3. Visual Proof Library Plan (`out/loft-optics-library/index.html`)

A self-contained interactive proof gallery (`tools/build_optics_library.py` → `out/loft-optics-library/index.html`, with embedded WebP stills, 1:1 native crops, split-view A/B sliders, and JSON metric badges) proving universal value across **both Serenity and arbitrary general shapes/meshes**:

| Plate | Scene Path (v2.1, 0 holes) | Geometry & Engine | A/B & Diagnostic Comparisons | Pass / Quantitative Gate |
| --- | --- | --- | --- | --- |
| **1. Serenity Bridge & Laminated Windscreen** | `scenes/optics_library/01_serenity_bridge_windscreen.loft` (+ Serenity v4 `inserts` comparison harness) | Bridge mullions, raked windscreen, overhead chrome grab bars, orbital limb backdrop (`forward_film_fused_depth` / `inserts`) | **A:** Baseline (no wrap / raw glass / raw metal)<br>**B:** Upstream `light_wrap_depth` + `edge_optics` + `glass_laminated_windscreen()`<br>**C:** Serenity v4 bespoke `inserts/{surface,finish}.wgsl` + 4× 1:1 crops (32 mm gasket dust, mullion silhouette wrap, chrome grab bar AA) | 0 hardcoded bridge coords in `stdlib/`; 0 wrap bleed onto sky/stars (`z >= 1.0`); visual parity/upgrade vs v4 prototype |
| **2. Serenity Hull / Collar / Tubes & Quartz Feed Tube** | `scenes/optics_library/02_serenity_hull_quartz.loft` | Turned metallic hull collar, curved exhaust tubes, cylindrical fused-quartz feed tube over glowing embers (`RasterPbr` / forward raster + `cinema_pathtrace`) | **A:** Unfiltered GGX + achromatic flat quartz<br>**B:** `edge_spec_aa` + `edge_grazing_fresnel` (Turquin MS + F82) + `glass_fused_quartz()` (`ior=1.458, abbe=67.8`, double-wall refraction) + orbit temporal stability strip | Zero 1-px specular shimmer on narrow collar tubes; visible curved quartz wall refraction offset; energy-conserving metallic grazing rims |
| **3. Arbitrary SDF Crystal Lens & Dispersive Prism** | `scenes/optics_library/03_sdf_crystal_prism.loft` | Pure arbitrary analytic SDFs (biconvex lens, 60° triangular prism, chamfered emerald crystal block over high-contrast grid & slit lamp; **0 Serenity assets**) | **4-way grid:** (1) Achromatic (`abbe=0`), (2) Crown (`ior=1.52, abbe=64`), (3) Flint Prism (`ior=1.62, abbe=36` — Cauchy R/G/B angular split), (4) Thick Emerald (`sigma_a=(1.8,0.25,0.65)` — Beer-Lambert thickness saturation + crisp TIR bevel rim) | Clear spectral RGB fringe separation through prism; measurable Beer-Lambert thickness darkening; bright TIR total-internal-reflection chamfer rim; 0 NaNs near critical angle |
| **4. Arbitrary Machined Metal Tubes & Chamfered Corners** | `scenes/optics_library/04_machined_tubes_chamfers.loft` | Pure arbitrary hard-surface rig (turned steel/brass/copper cylinders of radii 4–40 mm, 45° `chamfer_union` brackets, recessed seam grooves, bright HDR backlight card) | **2×2 progression:** (A) Raw GGX → (B) `+ edge_spec_aa` (isotropic + anisotropic) → (C) `+ edge_grazing_fresnel + edge_curvature_rim + edge_crevice_darken` → (D) `+ post_pipeline_fused_depth(light_wrap_gain: 0.20)` + 1:1 edge crops | Specular variance reduced across sub-pixel tube silhouettes; grazing F82 metallic color preserved; light-wrap strictly confined to backlit foreground rims (0 interior washout, 0 bleed onto backlight) |
| **5. Meta-Engine Parity Plate** | `scenes/optics_library/05_meta_engine_parity.loft` | Shared test stage (glass lens + chamfered glass block + machined steel cylinder + **foreground occluder rod in front of glass** + HDR backlight) | **Left:** Cinema Path Tracer (`sample_glass_bsdf` + `edge_spec_aa_cone` + `post_pipeline_fused_linear`) @ 128 spp<br>**Right:** Fast Raster (`glass_screen_refract` + `edge_spec_aa` + `post_pipeline_fused_depth`) @ 1 spp<br>**Bottom:** Depth-guard leak test + `|PT - Raster|` diff + `light_wrap_gain = 0.0` SHA-256 bit-exact badge | Foreground occluder rod produces **0** refraction leak into glass (`depth_guard_m`); consistent Fresnel, Beer-Lambert tint & Cauchy dispersion sign across both engines; `light_wrap_gain == 0.0` hash matches baseline bit-for-bit |

### Automated GPU Parity & Invariant Test Suite (`tests/gpu_optics_glass_parity.wgsl`)

Executed via `loft test-gpu tests/gpu_optics_glass_parity.wgsl --json` (Seam C `test_in`/`test_out` ABI, matching `tests/gpu_post_parity.wgsl` and Seed 09):
1. **Energy conservation & white furnace:** `edge_grazing_fresnel` and `eval_glass_bsdf` satisfy $0 \le R \le 1$, $R + T \le 1$, and non-negative finite outputs across $\mu \in [0, 1]$, $\alpha \in [0.002, 1]$, $\eta \in [1.0, 2.5]$.
2. **Helmholtz reciprocity:** `eval_glass_bsdf(wo, wi)` vs `eval_glass_bsdf(wi, wo)` adjoint/reciprocity check ($\eta_t^2 / \eta_i^2$ scaling for radiance transport).
3. **Singularity & NaN immunity:** Exact critical angle ($\sin\theta_i = \eta_t/\eta_i$), grazing incidence ($\cos\theta_i = 0$), `abbe_v = 0`, `rough = 0`, `thickness = 0`, `depth = 0 / 1.0`.
4. **Light-wrap invariants:** `gain == 0.0` yields exact `0.0` (0 ULP); `z_tap <= z_center` yields exact `0.0`; `z_center == sky` yields exact `0.0`; `z_tap >> z_center` yields strictly bounded positive wrap $\le$ energy cap.
5. **Loft ↔ WGSL parity & static lint:** `wgsl_lint.py --forbid-holes --strict-groups` (0 errors, exact byte-for-byte struct layouts) + `loft wgsl-check --forbid-holes` (all modules pass Naga validation).
