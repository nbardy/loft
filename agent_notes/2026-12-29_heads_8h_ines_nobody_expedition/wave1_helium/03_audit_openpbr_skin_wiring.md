# Helium-H03 — `stdlib/materials/openpbr.wgsl` Skin-Wiring Audit

- **Scope (read-only on code):**
  - [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl) (822 lines; code lines 1–643, license 645–822) + wrapper [openpbr.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.loft) (59 lines)
  - [dfg_lut.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/dfg_lut.wgsl) (14 lines) + bake [dfg_lut.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/dfg_lut.loft) (47 lines)
  - [micro_surface.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/micro_surface.wgsl) (55 lines) + wrapper [micro_surface.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/micro_surface.loft) (26 lines)
  - Reference consumer audited for interface compatibility: [tier3_voronoi_skin.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl) (221 lines)

---

## 1. Template Include Order & Binding Contract

`openpbr.wgsl` has **zero global bindings** and **no `//@import` header**. Callers in draw/dispatch templates must concatenate/include in dependency order and bind `DfgLut`:

1. `stdlib/materials/dfg_lut.wgsl` (defines `dfg_lookup`)
2. `stdlib/materials/openpbr.wgsl` (calls `dfg_lookup`; defines `OP_PI`, `OP_TAU`, `OpenPbrParams`, `OpenPbrBsdf`, `OpenPbrSample`, all `openpbr_*`, `eval_*`, `burley_*`, `op_*`)
3. `stdlib/materials/micro_surface.wgsl` (optional; calls `openpbr_defaults`, `openpbr_frame`, `op_hg_phase`)

In `.loft`, import `use stdlib::materials::dfg_lut::{DfgLut}`, declare `DfgLut: texture_2d<f32>` in a free binding, and list `DfgLut` in pass `reads`.

**Conventions ([openpbr.wgsl:11-15](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L11-L15)):**
- Right-handed tangent frame `openpbr_frame(n, t)` with `N = (0,0,1)`. Transform world directions via `transpose(openpbr_frame(N, T)) * dir_world`.
- Unit `V` and `L` point **away** from the surface.
- `openpbr_eval` / `openpbr_eval_local` / `eval_eon_diffuse` / `eval_multiscatter_ggx` / `eval_sheen` return **`f` in `1/sr` WITHOUT `|N·L|`** (unlike `t3_skin_ggx`, which multiplied by `nl`). Callers must multiply by `max(dot(N_base, L), 0.0)`.
- `openpbr_sample.weight` **includes** `|N·L| / pdf`.
- All roughness fields (`roughness_x`, `roughness_y`, `coat_roughness`, `dfg_lookup(..., roughness)`, `openpbr_fold_slope_variance(roughness, ...)`, `openpbr_specular_aa(n, roughness, ...)`) are **perceptual roughness `r = sqrt(alpha)`** and are squared **once** inside `openpbr.wgsl` (`alpha = r * r`).

---

## 2. Exact Structs & Function Signatures

### 2.1 `stdlib/materials/dfg_lut.wgsl` & `dfg_lut.loft`

- Bake resource ([dfg_lut.loft:9-40](file:///Users/nicholasbardy/git/loft/stdlib/materials/dfg_lut.loft#L9-L40)):
  ```loft
  pub bake_tex DfgLut 64x64 rgba16float on load mips(false) (uv: v2)
  pub fn dfg_sample(n_dot_v: f, roughness: f) -> rgb
  ```
  Channel layout: `.r` = GGX `F0` scale, `.g` = GGX `F90` scale, `.b` = white Charlie sheen directional albedo (Neubelt visibility), `.a` = `1.0`. Internal floor: `alpha = max(rough * rough, 0.001)`.
- WGSL lookup ([dfg_lut.wgsl:6-14](file:///Users/nicholasbardy/git/loft/stdlib/materials/dfg_lut.wgsl#L6-L14)):
  ```wgsl
  fn dfg_lookup(lut: texture_2d<f32>, nv: f32, roughness: f32) -> vec3f
  ```
  Manual bilinear `textureLoad(..., 0)` (no sampler required; compute-safe). Matches exact texel-center grid `[0, textureDimensions(lut) - 1]`.

### 2.2 `stdlib/materials/openpbr.wgsl` — Constants & Structs

```wgsl
const OP_PI = 3.14159265359;
const OP_TAU = 6.28318530718;

struct OpenPbrParams {
    base_color: vec3f, metallic: f32,
    diffuse_roughness: f32, roughness_x: f32, roughness_y: f32, specular_weight: f32,
    ior: f32, transmission: f32, transmission_color: vec3f,
    subsurface_weight: f32, subsurface_color: vec3f, subsurface_radius_m: vec3f,
    sheen_color: vec3f, sheen_weight: f32, sheen_roughness: f32, sheen_ltc: bool,
    coat_weight: f32, coat_roughness: f32, coat_ior: f32, film_ior: f32, film_nm: f32,
    specular_color: vec3f, coat_darkening: f32, coat_normal: vec3f,
    subsurface_anisotropy: f32, opacity: f32, transmission_dispersion: f32,
}
struct OpenPbrBsdf {
    p: OpenPbrParams, v: vec3f, alpha: vec2f, f0: vec3f, compensation: vec3f,
    diffuse_scale: vec3f, coat_pass: vec3f, sheen_pass: vec3f, sheen_scale: vec3f,
    probabilities: vec4f, // (base GGX, coat GGX, transmitted cosine, reflected cosine)
    base_darkening: vec3f, conductor: vec3f,
}
struct OpenPbrSample { wi: vec3f, weight: vec3f, pdf: f32 }
// Aliases: loft_type_OpenPbrParams, loft_type_OpenPbrBsdf, loft_type_OpenPbrSample
```

### 2.3 `stdlib/materials/openpbr.wgsl` — Public / Entry Functions

| Function | Exact WGSL Signature | Line | Exported in `openpbr.loft`? | Notes |
|---|---|---|---|---|
| `openpbr_fold_slope_variance` | `fn openpbr_fold_slope_variance(roughness: f32, slope_var_trace: f32) -> f32` | 41 | **No** (WGSL-only) | Returns `sqrt(sqrt(alpha*alpha + 0.5*slope_var_trace))` where `alpha = roughness*roughness`. No-op if `slope_var_trace <= 0.0`. |
| `openpbr_specular_aa` | `fn openpbr_specular_aa(n: vec3f, roughness: f32, strength: f32) -> f32` | 48 | **No** (WGSL-only) | Fragment-only, **uniform control flow**, unit `n`. Uses `trace = (dot(dpdx(n),dpdx(n)) + dot(dpdy(n),dpdy(n))) / 12.0`, folds `trace * saturate(strength)`. |
| `openpbr_defaults` | `fn openpbr_defaults() -> OpenPbrParams` | 56 | Yes | `base=0.8, rough=0.4, spec_w=1, ior=1.5, sheen_rough=0.5, sheen_ltc=false, coat_w=0, coat_rough=0.15, coat_ior=1.5, film_nm=0, coat_normal=(0,0,1), opacity=1`. |
| `openpbr_frame` | `fn openpbr_frame(n: vec3f, tangent: vec3f) -> mat3x3f` | 62 | **No** (WGSL-only) | Orthonormal `[T, cross(N,T), N]` with fallback axis when projected tangent degenerates (`<= 1e-10`). |
| `eval_eon_diffuse` | `fn eval_eon_diffuse(v: vec3f, l: vec3f, color: vec3f, rough: f32) -> vec3f` | 76 | Yes | Energy-preserving Oren–Nayar (Portsmouth, Kutz & Hill 2024). Tangent-local `v, l`; returns `0` if `min(v.z, l.z) <= 0.0`. Includes `/ OP_PI`. |
| `energy_compensation` | `fn energy_compensation(dfg: vec2f, f0: vec3f) -> vec3f` | 122 | Yes | Filament/Turquin multiscatter factor: `1.0 + f0 * (1.0 / max(dfg.x + dfg.y, 1e-5) - 1.0)`. |
| `eval_multiscatter_ggx` | `fn eval_multiscatter_ggx(v: vec3f, l: vec3f, alpha: vec2f, f0: vec3f, compensation: vec3f) -> vec3f` | 125 | Yes | Expects **`alpha = r*r`** (NOT `r`). Returns `op_dv * op_schlick * compensation` (`1/sr`, no `l.z`). |
| `eval_sheen` | `fn eval_sheen(s: OpenPbrBsdf, l: vec3f) -> vec3f` | 428 | Yes | Zeltner LTC if `s.p.sheen_ltc == true`, else Charlie/Neubelt. Tangent-local `s.v, l`; `0` if `l.z <= 0.0`. Uses `s.sheen_scale` precomputed by `openpbr_prepare`. |
| `burley_diffusion_profile` | `fn burley_diffusion_profile(radius_m: f32, distance_m: vec3f) -> vec3f` | 453 | Yes | Normalized Burley area density (`m^-2`), **metres** (NOT mm). Singular at `r = 0` (`max(r, 1e-12)`). |
| `burley_sample_radius` | `fn burley_sample_radius(distance_m: f32, u: vec2f) -> f32` | 460 | Yes | Samples `2πr R(r)` (`1:3` exponential mixture), **metres**. |
| `openpbr_prepare` | `fn openpbr_prepare(p: OpenPbrParams, v: vec3f, lut: texture_2d<f32>) -> OpenPbrBsdf` | 468 | Yes (auto-binds `DfgLut`) | Prepares DFG, `alpha`, `f0`, `compensation`, `diffuse_scale`, `coat_pass`, `base_darkening`, `sheen_scale`, `sheen_pass`, `probabilities`. |
| `openpbr_eval_local` | `fn openpbr_eval_local(s: OpenPbrBsdf, l: vec3f) -> vec3f` | 527 | Yes | Same-point reflection/transmission (`1/sr`, base projected measure). Excludes `subsurface_weight` diffuse (routed to `op_subsurface_integral`). |
| `openpbr_bssrdf` | `fn openpbr_bssrdf(s: OpenPbrBsdf, l: vec3f, separation_m: f32) -> vec3f` | 589 | Yes | `op_subsurface_integral(s, l) * burley_diffusion_profile(separation_m, s.p.subsurface_radius_m)`. |
| `openpbr_eval` | `fn openpbr_eval(s: OpenPbrBsdf, l: vec3f) -> vec3f` | 594 | Yes | `openpbr_eval_local(s, l) + op_subsurface_integral(s, l)` (angular marginal assuming uniform local irradiance). |
| `openpbr_pdf` | `fn openpbr_pdf(s: OpenPbrBsdf, l: vec3f) -> f32` | 597 | Yes | Solid-angle PDF matching `openpbr_sample` mixture weights (base VNDF, coat VNDF in coat frame, transmitted cosine, reflected cosine). |
| `openpbr_sample` | `fn openpbr_sample(s: OpenPbrBsdf, xi: vec3f) -> OpenPbrSample` | 619 | Yes | `xi in [0,1)^3`. Null sample on below-horizon VNDF reflection (no retry). `weight = eval * (|wi.z| / pdf)`. |

### 2.4 `stdlib/materials/openpbr.wgsl` — Internal Helpers (`op_*`)

All are callable in raw WGSL templates when `openpbr.wgsl` is included (none are exported in `openpbr.loft`):

| Function | Exact WGSL Signature | Line |
|---|---|---|
| `op_eon_albedo` | `fn op_eon_albedo(cosine: f32, rough: f32, a: f32) -> f32` | 68 |
| `op_f0` | `fn op_f0(eta: f32) -> f32` | 87 |
| `op_schlick` | `fn op_schlick(f0: vec3f, vh: f32) -> vec3f` | 91 |
| `op_f82_fresnel` | `fn op_f82_fresnel(f0: vec3f, tint: vec3f, vh: f32) -> vec3f` | 95 |
| `op_base_fresnel` | `fn op_base_fresnel(s: OpenPbrBsdf, vh: f32) -> vec3f` | 101 |
| `op_d` | `fn op_d(h: vec3f, a: vec2f) -> f32` | 111 |
| `op_mask` | `fn op_mask(w: vec3f, a: vec2f) -> f32` | 116 |
| `op_dv` | `fn op_dv(v: vec3f, l: vec3f, h: vec3f, a: vec2f) -> f32` | 117 |
| `op_vndf` | `fn op_vndf(v: vec3f, a: vec2f, u: vec2f) -> vec3f` | 131 |
| `op_vndf_pdf` | `fn op_vndf_pdf(v: vec3f, l: vec3f, a: vec2f) -> f32` | 138 |
| `op_qmc` | `fn op_qmc(i: u32, count: u32) -> vec2f` | 141 |
| `op_ratio` | `fn op_ratio(v: vec3f, l: vec3f, a: vec2f) -> f32` | 144 |
| `op_aniso_dfg` | `fn op_aniso_dfg(v: vec3f, a: vec2f) -> vec2f` | 148 |
| `op_aniso_dfg_fast` | `fn op_aniso_dfg_fast(v: vec3f, a: vec2f, lut: texture_2d<f32>) -> vec2f` | 293 |
| `op_sensitivity` | `fn op_sensitivity(opd_nm: f32) -> vec3f` | 341 |
| `op_interface` | `fn op_interface(n1: f32, n2: f32, c1: f32, c2: f32) -> vec2f` | 352 |
| `op_coat_fresnel` | `fn op_coat_fresnel(p: OpenPbrParams, vh: f32) -> vec3f` | 357 |
| `op_coat_albedo` | `fn op_coat_albedo(p: OpenPbrParams, v: vec3f) -> vec3f` | 374 |
| `op_coat_frame` | `fn op_coat_frame(p: OpenPbrParams) -> mat3x3f` | 388 |
| `op_has_separate_coat` | `fn op_has_separate_coat(p: OpenPbrParams) -> bool` | 391 |
| `op_coat_darkening` | `fn op_coat_darkening(p: OpenPbrParams, lut: texture_2d<f32>, coat_vz: f32) -> vec3f` | 394 |
| `op_hg_phase` | `fn op_hg_phase(cosine: f32, anisotropy: f32) -> f32` | 416 |
| `op_zeltner_albedo` | `fn op_zeltner_albedo(x: f32, y: f32) -> f32` | 421 |
| `op_subsurface_integral` | `fn op_subsurface_integral(s: OpenPbrBsdf, l: vec3f) -> vec3f` | 581 |
| `op_luma` | `fn op_luma(c: vec3f) -> f32` | 464 |
| `op_cosine` | `fn op_cosine(u: vec2f) -> vec3f` | 613 |

### 2.5 `stdlib/materials/micro_surface.wgsl`

```wgsl
struct MicroSurface {
    base_color: vec3f, emission: vec3f, normal: vec3f, height_m: f32,
    roughness: f32, metallic: f32, anisotropy: f32, tangent: vec3f,
    coat: f32, coat_rough: f32, ior: f32,
    sss_weight: f32, sss_color: vec3f, sss_radius_mm: f32, thickness_mm: f32, micro_ao: f32,
    sheen: vec3f, sheen_rough: f32,
    specular_color: vec3f, coat_normal: vec3f, coat_darkening: f32, subsurface_anisotropy: f32,
    back_color: vec3f, opacity: f32, bent_normal: vec3f,
}
// Alias: loft_type_MicroSurface
fn micro_surface_default(base_color: vec3f, normal: vec3f) -> MicroSurface
fn micro_thin_transmission(s: MicroSurface, n: vec3f, v: vec3f, w: vec3f) -> vec3f
fn micro_to_openpbr(s: MicroSurface) -> OpenPbrParams
```

Note on `micro_to_openpbr` ([micro_surface.wgsl:31-55](file:///Users/nicholasbardy/git/loft/stdlib/materials/micro_surface.wgsl#L31-L55)): converts `s.coat_normal` into base tangent space (correct!), sets `p.coat_ior = s.ior` (coupled to base IOR), `p.diffuse_roughness = 0.55 * s.roughness`, `p.subsurface_radius_m = vec3f(0.001 * s.sss_radius_mm)`, `p.sheen_ltc = true`, and clamps `roughness_x/y >= 0.025`. For human skin with independent `coat_ior`, `diffuse_roughness`, and `PEGIM`, construct `OpenPbrParams` directly from `openpbr_defaults()`.

---

## 3. Critical Skin-Wiring Gotchas Found in Audit

1. **Single roughness squaring (`r = sqrt(alpha)`):**
   - `tier3_voronoi_skin.wgsl:126` computes `a2 = r*r*r*r + 0.0036`, turning Nobody's direct `α ∈ [0.22, 0.34]` into `α_eff ∈ [0.048, 0.130]` (2.5×–4.5× too mirror-sharp).
   - **Rule:** Pass `r = sqrt(clamp(alpha, 0.001, 1.0))` into `OpenPbrParams.roughness_x`, `roughness_y`, `coat_roughness`, `openpbr_fold_slope_variance`, and `dfg_lookup`. Only `op_dv` / `eval_multiscatter_ggx` take `alpha = r * r`.
2. **`openpbr_fold_slope_variance` factor of `0.5`:**
   - Line 44: `sqrt(sqrt(alpha*alpha + 0.5*slope_var_trace))`.
   - Nobody's curvature fold (`cizim.wgsl:60`) computes `k = min(0.18, 0.5 * (dot(dn, dn) + dot(dm, dm)))` directly into `alpha^2`. To match Nobody identically, pass `slope_var_trace = min(0.36, dot(dn, dn) + dot(dm, dm))` (before halving).
   - `openpbr_specular_aa` divides by `12.0` instead of `2.0` and requires uniform control flow (`dpdx`/`dpdy`).
3. **`coat_normal` MUST be in the base tangent frame:**
   - Line 496: `if op_has_separate_coat(p) { cv = transpose(op_coat_frame(p)) * v; }`.
   - Always pass `coat_normal_local = normalize(transpose(base_frame) * n_narrow_world)`.
   - `openpbr_eval_local` multiplies the tilted coat lobe by `projection = max(0.0, cl.z) / abs(l.z)` (line 566), returning `f` in the **base projected measure** — multiply by `max(dot(N_broad, L), 0.0)`.
4. **Double-Fresnel trap when mapping Nobody's `pay` mixture onto OpenPBR coat:**
   - OpenPBR layers `coat` *over* `base` (`coat_pass * (diffuse + base_glossy) + coat`). If `coat_weight = pay` AND `specular_weight = 1.0`, normal-incidence reflection doubles.
   - Set `coat_weight = pay` and `specular_weight = (1.0 - pay) / max(1.0 - pay * op_f0(coat_ior), 1e-4)` so total dielectric `F0` stays exactly Nobody's `0.028 * (0.8 + 0.4 * oil)`.
   - Note `coat_ior` for target `F0`: `n = (1.0 + sqrt(F0)) / (1.0 - sqrt(F0))` (`F0 = 0.0224 → 1.352`, `F0 = 0.028 → 1.402`, `F0 = 0.0336 → 1.449`).
5. **Performance flag — `op_coat_albedo` runs 48 QMC iterations per pixel:**
   - `openpbr_prepare` (line 497) calls `op_coat_albedo(p, cv)` (48× `op_vndf` + `op_coat_fresnel` + `op_ratio`) instead of `dfg_lookup`.
   - For film-free skin (`film_nm == 0.0`), the fast adapter below replaces that 48-tap loop with **one `dfg_lookup(lut, cv.z, r_narrow).rg`** while using OpenPBR's exact `op_dv`, `op_schlick`, `energy_compensation`, `eval_eon_diffuse`, and `op_zeltner_albedo` math.
6. **Avoid accidental `op_aniso_dfg_fast` MLP hit:**
   - `openpbr_prepare` (line 473) calls the `7→24→24→2` `tanh` MLP whenever `s.alpha.x != s.alpha.y`. Keep `p.roughness_x = r_broad; p.roughness_y = r_broad;` bit-identical for isotropic skin.
7. **Stop double-SSS & keep specular off the blur buffer:**
   - Do **not** call `t3_skin_wrap` when a screen/UV Burley pass runs, and do **not** put `openpbr_eval` into the blurred diffuse plate (use `s.sheen_pass * s.coat_pass * s.diffuse_scale * s.base_darkening` for `√A`-split irradiance, and `SpecPlate` for coat + base GGX + sheen).
8. **Missing `openpbr.loft` exports:**
   - `openpbr_fold_slope_variance`, `openpbr_specular_aa`, `openpbr_frame`, `op_zeltner_albedo`, `op_hg_phase`, `op_dv`, `op_schlick` are WGSL-only. Call them from raw WGSL skin modules (not pure `.loft` expressions) unless added to `openpbr.loft`.

---

## 4. Exact Copy-Paste Wave 1 Skin Adapter (WGSL)

Include order required: `dfg_lut.wgsl` → `openpbr.wgsl` → this module. Pass `DfgLut` as `lut: texture_2d<f32>`.

```wgsl
// Wave 1 Skin Adapter: Nobody PEGIM=1.6 dual-normal GGX + single roughness squaring
// wired onto stdlib/materials/openpbr.wgsl & dfg_lut.wgsl.
// Unit directions point away from surface. All colors linear. Roughness params are alpha!

struct SkinDualNormalParams {
    N_macro: vec3f,         // Unit geometric/macro normal (world space)
    N_micro: vec3f,         // Unit full micro-relief normal incl. domes/pores (world space)
    T_world: vec3f,         // Tangent in world space (for openpbr_frame)
    V_world: vec3f,         // Unit view dir pointing away from surface
    L_world: vec3f,         // Unit light dir pointing away from surface
    alpha_narrow: f32,      // Nobody direct alpha [0.20, 0.34] (NOT perceptual r!)
    alpha_broad: f32,       // Nobody direct alpha [0.40, 0.58] (NOT perceptual r!)
    oil: f32,               // [0,1] effective oiliness (after smoothstep/wetness)
    film: f32,              // [0,1] grazing oil-film mask (gated by siyirma)
    broad_pore_gain: f32,   // Nobody GNOR: 0.0–0.3 on dry portrait, 1.0 if shared
    wrinkle_mask: f32,      // [0,1] smoothstep(0.08, 0.24, length(N_micro - N_macro))
    curv_dn_dm_sq: f32,     // dot(dn, dn) + dot(dm, dm) from barycentric derivs (0 if unused)
    base_color: vec3f,      // Linear skin diffuse albedo (or √A-scaled externally)
    diffuse_roughness: f32, // EON roughness [0,1] (0.0 for Lambertian Burley exit)
    sheen_weight: f32,      // Vellus peach-fuzz coverage (already hair/oil-suppressed)
    sheen_color: vec3f,     // Linear vellus tint
    sheen_roughness: f32,   // Zeltner LTC roughness [0.05, 1.0]
}

struct SkinEvalOut {
    // Multiply both by incident irradiance (already vis/AO-gated); Spec is NOT blurred.
    diffuse_factor: vec3f,  // Energy-conserving coat/sheen/base debit * EON (1/sr, NO N·L)
    spec_rgb: vec3f,        // Dual-normal GGX + Zeltner sheen (1/sr, base measure, NO N·L)
    coat_pass: vec3f,       // Outgoing transmission through narrow lobe (for √A Burley buffer)
    sheen_pass: vec3f,      // Outgoing transmission through vellus layer
    diffuse_scale: vec3f,   // (1 - F_broad_dir) for external SSS irradiance debit
}

fn skin_f0_to_ior(f0: f32) -> f32 {
    let s = sqrt(clamp(f0, 0.0, 0.98));
    return (1.0 + s) / (1.0 - s);
}

// Builds Nobody's dual normals in world space:
// - Narrow lobe: PEGIM=1.6 micro-slope boost, falling to 1.0 on deep wrinkles.
// - Broad lobe:  GNOR-attenuated pores so temple sheen stays silky instead of shattered.
fn skin_build_dual_normals(
    N_macro: vec3f, N_micro: vec3f, broad_pore_gain: f32, film: f32, wrinkle_mask: f32
) -> mat2x3f {
    let nf = N_micro - N_macro;
    let pegim = mix(mix(1.6, 1.15, saturate(film)), 1.0, saturate(wrinkle_mask));
    let n_narrow = normalize(N_macro + pegim * nf);
    let n_broad = normalize(N_macro + saturate(broad_pore_gain) * nf);
    return mat2x3f(n_broad, n_narrow);
}

// Option A: Exact OpenPBR API wiring (openpbr_prepare + openpbr_eval_local).
// Uses film-free dielectric coat for narrow lobe + base GGX for broad lobe.
// Note: openpbr_prepare runs 48 QMC iterations for op_coat_albedo when coat_weight > 0.
fn skin_eval_openpbr_exact(in: SkinDualNormalParams, lut: texture_2d<f32>) -> SkinEvalOut {
    let pair = skin_build_dual_normals(
        in.N_macro, in.N_micro, in.broad_pore_gain, in.film, in.wrinkle_mask
    );
    let n_broad = pair[0];
    let n_narrow = pair[1];
    let frame = openpbr_frame(n_broad, in.T_world);
    let t_frame = transpose(frame);
    let v_loc = t_frame * in.V_world;
    let l_loc = t_frame * in.L_world;
    let coat_n_loc = normalize(t_frame * n_narrow);

    // Single roughness squaring: alpha -> r = sqrt(alpha), then curvature fold.
    // openpbr_fold_slope_variance multiplies slope_var_trace by 0.5 internally.
    let curv_trace = min(0.36, max(0.0, in.curv_dn_dm_sq));
    let r_narrow = openpbr_fold_slope_variance(sqrt(clamp(in.alpha_narrow, 0.001, 1.0)), curv_trace);
    let r_broad  = openpbr_fold_slope_variance(sqrt(clamp(in.alpha_broad,  0.001, 1.0)), curv_trace);

    // Nobody F0 & mixture share mapped cleanly onto OpenPBR coat-over-base without double Fresnel.
    let f0 = 0.028 * (0.8 + 0.4 * saturate(in.oil));
    let ior = skin_f0_to_ior(f0);
    let pay = mix(mix(0.34 + 0.3 * saturate(in.oil), 0.8, saturate(in.oil)), 0.95, saturate(in.film));

    var p = openpbr_defaults();
    p.base_color = in.base_color;
    p.metallic = 0.0;
    p.diffuse_roughness = in.diffuse_roughness;
    p.roughness_x = r_broad;
    p.roughness_y = r_broad; // Exact equality skips op_aniso_dfg_fast MLP.
    p.ior = ior;
    p.specular_weight = (1.0 - pay) / max(1.0 - pay * f0, 1e-4);
    p.specular_color = vec3f(1.0);
    p.coat_weight = pay;
    p.coat_roughness = r_narrow;
    p.coat_ior = ior;
    p.coat_normal = coat_n_loc; // Base tangent frame (NOT world space!).
    p.coat_darkening = 0.0;     // Set >0 only if desired on heavy wet/oiled film.
    p.subsurface_weight = 0.0;  // Handled by external Burley pass to avoid double-SSS.
    p.sheen_weight = in.sheen_weight;
    p.sheen_color = in.sheen_color;
    p.sheen_roughness = max(0.05, in.sheen_roughness);
    p.sheen_ltc = true;

    let s = openpbr_prepare(p, v_loc, lut);
    var out: SkinEvalOut;
    out.coat_pass = s.coat_pass;
    out.sheen_pass = s.sheen_pass;
    out.diffuse_scale = s.diffuse_scale;
    if (v_loc.z <= 0.0 || l_loc.z <= 0.0) {
        out.diffuse_factor = vec3f(0.0);
        out.spec_rgb = vec3f(0.0);
        return out;
    }
    let eon = eval_eon_diffuse(v_loc, l_loc, in.base_color, in.diffuse_roughness);
    out.diffuse_factor = s.sheen_pass * s.coat_pass * s.diffuse_scale * s.base_darkening * eon;
    out.spec_rgb = openpbr_eval_local(s, l_loc) - out.diffuse_factor;
    return out;
}

// Option B: Fast real-time DfgLut adapter (1 extra dfg_lookup instead of 48-sample op_coat_albedo).
// Reuses openpbr.wgsl's exact op_dv, op_schlick, energy_compensation, eval_eon_diffuse, op_zeltner_albedo.
fn skin_eval_openpbr_fast_dfg(in: SkinDualNormalParams, lut: texture_2d<f32>) -> SkinEvalOut {
    let pair = skin_build_dual_normals(
        in.N_macro, in.N_micro, in.broad_pore_gain, in.film, in.wrinkle_mask
    );
    let n_broad = pair[0];
    let n_narrow = pair[1];
    let base_frame = openpbr_frame(n_broad, in.T_world);
    let coat_frame = openpbr_frame(n_narrow, in.T_world);
    let vb = transpose(base_frame) * in.V_world;
    let lb = transpose(base_frame) * in.L_world;
    let vc = transpose(coat_frame) * in.V_world;
    let lc = transpose(coat_frame) * in.L_world;

    let curv_trace = min(0.36, max(0.0, in.curv_dn_dm_sq));
    let r_narrow = openpbr_fold_slope_variance(sqrt(clamp(in.alpha_narrow, 0.001, 1.0)), curv_trace);
    let r_broad  = openpbr_fold_slope_variance(sqrt(clamp(in.alpha_broad,  0.001, 1.0)), curv_trace);
    let a_narrow = vec2f(max(0.001, r_narrow * r_narrow));
    let a_broad  = vec2f(max(0.001, r_broad  * r_broad));

    let f0 = vec3f(0.028 * (0.8 + 0.4 * saturate(in.oil)));
    let pay = mix(mix(0.34 + 0.3 * saturate(in.oil), 0.8, saturate(in.oil)), 0.95, saturate(in.film));

    // Exact directional-albedo debit from DfgLut (no 48-tap Monte Carlo loop).
    let dfg_broad  = dfg_lookup(lut, saturate(vb.z), r_broad).rg;
    let dfg_narrow = dfg_lookup(lut, saturate(vc.z), r_narrow).rg;
    let comp_broad  = energy_compensation(dfg_broad,  f0);
    let comp_narrow = energy_compensation(dfg_narrow, f0);
    let alb_broad  = saturate((f0 * dfg_broad.x  + dfg_broad.y)  * comp_broad);
    let alb_narrow = saturate((f0 * dfg_narrow.x + dfg_narrow.y) * comp_narrow);

    let coat_pass = 1.0 - pay * alb_narrow;
    let diffuse_scale = 1.0 - saturate((1.0 - pay) * alb_broad);

    var sheen_scale = vec3f(0.0);
    var sheen_pass = vec3f(1.0);
    if (in.sheen_weight > 0.0 && vb.z > 0.0) {
        let sr = max(0.05, in.sheen_roughness);
        sheen_scale = in.sheen_weight * in.sheen_color * op_zeltner_albedo(saturate(vb.z), sr);
        sheen_pass = 1.0 - sheen_scale;
    }

    var out: SkinEvalOut;
    out.coat_pass = coat_pass;
    out.sheen_pass = sheen_pass;
    out.diffuse_scale = diffuse_scale;
    if (vb.z <= 0.0 || lb.z <= 0.0) {
        out.diffuse_factor = vec3f(0.0);
        out.spec_rgb = vec3f(0.0);
        return out;
    }

    let hb = normalize(vb + lb);
    let broad_spec = (1.0 - pay) * op_dv(vb, lb, hb, a_broad) * op_schlick(f0, dot(vb, hb)) * comp_broad;
    var narrow_spec = vec3f(0.0);
    if (vc.z > 0.0 && lc.z > 0.0) {
        let hc = normalize(vc + lc);
        let proj = max(0.0, lc.z) / max(lb.z, 1e-6); // Base projected measure
        narrow_spec = pay * op_dv(vc, lc, hc, a_narrow) * op_schlick(f0, dot(vc, hc)) * comp_narrow * proj;
    }
    var sheen_spec = vec3f(0.0);
    if (in.sheen_weight > 0.0) {
        var fake: OpenPbrBsdf;
        fake.p.sheen_roughness = max(0.05, in.sheen_roughness);
        fake.p.sheen_ltc = true;
        fake.v = vb;
        fake.sheen_scale = sheen_scale;
        sheen_spec = eval_sheen(fake, lb);
    }

    let eon = eval_eon_diffuse(vb, lb, in.base_color, in.diffuse_roughness);
    out.diffuse_factor = sheen_pass * coat_pass * diffuse_scale * eon;
    out.spec_rgb = sheen_pass * (coat_pass * broad_spec + narrow_spec) + sheen_spec;
    return out;
}
```

### Usage in `tier_pyramid_compare.wgsl` / Wave 1 Portrait Pass
- **Diffuse/SSS plate:** accumulate `irradiance * max(dot(N_broad, L), 0.0) * out.coat_pass * out.sheen_pass * out.diffuse_scale` (divided by `√A` before Burley blur, multiplied by `√A` after), OR for unblurred non-SSS fill use `out.diffuse_factor * max(dot(N_broad, L), 0.0) * irradiance`.
- **SpecPlate:** accumulate `out.spec_rgb * max(dot(N_broad, L), 0.0) * irradiance` (note: do **not** apply `N_narrow·L` a second time; `proj = lc.z / lb.z` already converts to base projected measure).
- **Sub-pixel roughness check:** `openpbr_fold_slope_variance` keeps `r_narrow` and `r_broad` bounded under grazing/distant framing without losing micro-relief up close.
