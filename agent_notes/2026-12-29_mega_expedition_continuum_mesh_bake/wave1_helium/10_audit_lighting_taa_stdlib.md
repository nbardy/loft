# Stdlib Audit: Lighting, Water Column, Ripple Focus, Froxel Fog & TAA

**Auditor:** Helium-10  
**Scope:** `stdlib/lighting/{directional_irradiance,glossy_irradiance,ripple_focus,sphere_occlusion,water_column,froxel_fog}.wgsl`, `stdlib/render/pbr_taa_tonemap.wgsl`  
**Mode:** Read-only code audit (no code edits, no GPU runs).

---

## 1. Executive Inventory Matrix

| File | LOC | Type | Template Holes | Bindings / Globals | Dependencies | Deterministic? |
|---|---:|---|---|---|---|---|
| `stdlib/lighting/directional_irradiance.wgsl` | 52 | Pure library | None | None | None | Yes |
| `stdlib/lighting/glossy_irradiance.wgsl` | 13 | Pure library | None | None | Concatenate after `directional_irradiance.wgsl` (`DiffuseSH`) | Yes |
| `stdlib/lighting/ripple_focus.wgsl` | 241 | Pure library | None | None | None | Yes |
| `stdlib/lighting/sphere_occlusion.wgsl` | 18 | Pure library | None | None | None | Yes |
| `stdlib/lighting/water_column.wgsl` | 42 | Pure library | None | None | None | Yes |
| `stdlib/lighting/froxel_fog.wgsl` | 70 | Multi-pass shader template | **7** (`{{DEST}}`, `{{LUT}}`, `{{FAR}}`, `{{G}}`, `{{MEDIUM}}`, `{{SUNLIGHT}}`, `{{LAMPLIGHT}}`) | `@group(1) @binding(0..5)` + undeclared `frame.{size,eye}` and `loft_ray()` | Host/preamble uniforms + `OctaRadiance` 6-face atlas | Yes (no temporal jitter/reprojection) |
| `stdlib/render/pbr_taa_tonemap.wgsl` | 322 | Multi-pass shader module | None | `@group(1) @binding(0..1)`, `@group(2) @binding(0..1)`, `@group(3) @binding(0..6)` | Host `FrameRow` ABI + `limits.w` bitfield + `PbrHistory` / `PbrRtHistory` / `PbrHiZ` | Yes (fixed Halton-like 8-tap jitter, zero RNG) |

**Key takeaway:** Five of the seven files are completely binding-free, template-free, deterministic WGSL math modules ready for direct concatenation into any shader pipeline. The remaining two (`froxel_fog.wgsl` and `pbr_taa_tonemap.wgsl`) carry hard resource-layout contracts (`froxel_fog.wgsl` additionally relies on 7 `{{...}}` string substitutions and undeclared globals).

---

## 2. Per-File Catalog & Edge-Case Audit

### 2.1 [directional_irradiance.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/directional_irradiance.wgsl) (52 lines)

Pure WGSL library. Zero bindings, zero template holes.

- **`struct DiffuseSH { mean, x, y, z, xx, yy, xy, yz, zx: vec3f }`**
  - Real L2 spherical harmonics in polynomial form with the Lambert kernel divided by `π` already folded into the coefficients.
  - Uses the traceless identity `w.x² + w.y² + w.z² = 1` to drop the `zz` coefficient (`(w.x² - w.z²)(n.x² - 1/3) + (w.y² - w.z²)(n.y² - 1/3)` reproduces the full quadratic form).
  - *Alignment note:* `vec3f` has 16-byte alignment in WGSL storage/uniform buffers (`DiffuseSH` is 144 bytes padded, 108 bytes logical). For compact probe buffers, pack coefficients with `pack_radiance` or keep `DiffuseSH` in function scope.
- **`sector_direction(k: u32, side: f32) -> vec3f`**
  - Equal-area 48-point sphere quadrature (`k ∈ [0, 23]`, `side ∈ {0.0, 1.0}`), generating 24 sectors × symmetric pair. Guarantees zero odd moments, `E[x²] = 1/3`, `E[x⁴] = 1/5`, `E[x²y²] = 1/15` — integrates products of all 9 SH basis functions exactly.
  - *Edge case:* Only `side == 0.0` and `side == 1.0` lie on the unit sphere (`0.860376165² + 0.474897731² + 0.185² ≈ 1.0`); intermediate `side` values are slightly sub-unit.
- **`project_irradiance(sh: ptr<function, DiffuseSH>, w: vec3f, weighted: vec3f)`**
  - Accumulates one sample into `sh`. `w` must be unit length; `weighted` must already carry its quadrature weight (e.g., `L(w) / N`, **not** multiplied by `4π` or `cos(θ)/π`).
- **`diffuse_irradiance(sh: DiffuseSH, n: vec3f) -> vec3f`**
  - Evaluates irradiance for unit normal `n`. Clamps negative sidelobes (`max(vec3f(0), ...)`) **after** evaluation/interpolation so opposing signed probe moments cancel cleanly prior to clamping.
- **`pack_radiance(rgb: vec3f) -> u32` / `unpack_radiance(bits: u32) -> vec3f`**
  - Software RGB9E5 codec clamping to `[0, 65408]`. Rounds mantissas and bumps shared exponent if `round(peak * exp2(24 - e)) >= 512`. `0` packs to `0u`; peak `65408` fits cleanly in exponent `31`.

### 2.2 [glossy_irradiance.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/glossy_irradiance.wgsl) (13 lines)

Pure WGSL library fragment. Zero bindings, zero template holes. **Import order constraint:** requires `DiffuseSH` from `directional_irradiance.wgsl`.

- **`glossy_radiance(sh: DiffuseSH, r: vec3f, rough: f32) -> vec3f`**
  - Recovers incident radiance by dividing out Lambert factors (`1.5×` for `l=1`, `4.0×` for `l=2`), then applies a spherical Gaussian band filter `exp(-l(l+1)σ²/2)` with `σ ≈ 1.95 · rough²` (`keep = exp(-3.8 * rough⁴)`, `l=2` gets `keep³`).
  - Evaluates at unit reflection vector `r`, clamped to `>= 0`.
  - *Scope limitation:* Low-frequency L2 fill only — mirrors and crisp highlights still require direct lighting or raytracing. Outputs radiance, not shaded BRDF (caller multiplies by Fresnel / specular environment BRDF).

### 2.3 [ripple_focus.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/ripple_focus.wgsl) (241 lines)

Pure WGSL library. Zero bindings, zero template holes. Units: metres, seconds, **Y up**.

- **`struct RippleFocus { light: vec3f, entry: vec3f, path: f32, gain: f32 }`**
  - `light`: unit direction to sun in water; `entry`: mean water-plane intercept; `path`: receiver→entry distance; `gain`: caustic energy redistribution factor (before Fresnel & absorption).
- **Internal spectrum & warp (`rf_Mode`, `rf_random`, `rf_mode`, `rf_Current`, `rf_current`)**
  - 9-mode gravity-capillary dispersion `ω = sqrt(9.81 k + 7.4e-5 k³)`.
  - `curved = true`: fixed hand-tuned azimuths/wavenumbers/amplitudes + 3-mode shear-current warp whose Jacobian operator norm stays `≤ 0.424 < 1` (guaranteed non-folding).
  - `curved = false`: PCG-randomized azimuths, geometric `k = 13 * 1.594^i`, exponential amplitudes `0.042 * exp(-0.129 i)`, constant drift only.
- **`ripple_surface(xz: vec2f, pixel: f32, t: f32, curved: bool) -> vec3f`**
  - Returns `(height, dh/dx, dh/dz)` with isotropic filter `1 - smoothstep(1.27, 3.86, pixel * k)`. Normal is `normalize(vec3f(-w.y, 1.0, -w.z))`.
- **`ripple_footprint(xz: vec2f, footprint: mat2x2f, t: f32) -> vec3f`**
  - Anisotropic footprint-filtered `(height, dh/dx, dh/dz)` (always `curved = true`). Projects pixel-center XZ displacement columns onto local covector `k = m.d * flow.jacobian`, keeping cross-crest slopes crisp under grazing views.
- **`ripple_crossing(e: vec3f, d: vec3f, footprint: mat2x2f, time: f32, waves: f32) -> f32`**
  - Ray intersection against displaced surface around `y = 0` (`d` points toward plane, `footprint` is per metre of range, `waves` scales amplitude; `0.0` fast-paths to flat plane).
  - Slab half-height `0.00512 * waves` (`Σ a/k = 5.11671 mm`). Uses 4-iter safeguarded Newton when `abs(d.y) > 0.217`; otherwise marches at 7 mm steps with 3-iter parabolic minimum refinement to catch grazing crests, then 13-iter bisection.
  - *Hazards:* (1) No guard for `d.y == 0.0` (divides by zero / NaN). (2) At very small `abs(d.y)` (e.g. `1e-4`), grazing step count `n = ceil((hi - lo) / 0.007)` explodes (~14,600 iterations). Callers must clamp or fall back to flat plane below a grazing threshold.
- **`dielectric_fresnel(cosine: f32, eta: f32) -> f32`**
  - Exact unpolarized dielectric Fresnel (S/P average) with total internal reflection (`square <= 0 -> 1.0`). Convention: `eta = n_incident / n_transmitted` (`1/1.333` air→water, `1.333` water→air).
- **`ripple_focus(p: vec3f, sun: vec3f, depth: f32, pixel: f32, t: f32) -> RippleFocus`**
  - Analytical submerged sun caustic gain, refracted light vector, entry intercept, and slant path. Accounts for solar angular disk (`0.00465 rad` radius) + unresolved tail slope variance (`0.001217`), Bessel `2 J1(ξ)` fold roll-off, and multi-band phase advection (no derivative stencil required).
  - Gain `0.05 + 0.95 * crest³ / (1 + Var/3)` is strictly positive and variance-capped.
  - *Coupling & assumptions:* Hardcodes `eta = 1.0/1.333` and `curved = true`; requires `sun.y > 0` and `depth >= 0`. Shares exact modes/phases/warp with `ripple_crossing` and `ripple_surface(..., curved=true)` so surface ripples and underwater caustics stay phase-locked automatically.

### 2.4 [sphere_occlusion.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/sphere_occlusion.wgsl) (18 lines)

Pure WGSL library. Zero bindings, zero template holes.

- **`sphere_occlusion(a: f32, s: f32) -> f32`**
  - Exact analytical diffuse sky/hemisphere occlusion fraction from one sphere: `a = dot(n, normalize(center - p))`, `s = min(radius / distance, 1.0)`.
  - Handles contact (`s >= 1 -> 0.5 + 0.5 * a`, bypassing `-0.0` `atan2` backend divergence), below-horizon (`a <= -s -> 0`), unclipped (`a >= s -> a * s²`), and horizon-clipped cap contour integral.

### 2.5 [water_column.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/water_column.wgsl) (42 lines)

Pure WGSL library. Zero bindings, zero template holes.

- **`struct WaterColumn { transmission: vec3f, scatter: vec3f }`**
  - `transmission`: eye → `end` transmittance (independent of `start`).
  - `scatter`: eye-weighted integral over `[start, end]`.
- **`water_column(depth: f32, dy: f32, start: f32, end: f32, extinction: vec3f, downwelling: vec3f) -> WaterColumn`**
  - Closed-form homogeneous water-column optics along a straight ray (`depth = surface_Y - eye_Y`, `dy = unit_ray.y`, nonnegative per-metre RGB `extinction` and `downwelling`).
  - Clips `[0, end]` against the mean water plane (`y = surface_Y`): handles both above-water (`depth < 0`) and submerged (`depth >= 0`) cameras; air adds zero loss or scatter. Division `depth / dy` only executes on strict crossing branches (cannot divide by zero).
  - Cancellation-free formulation keeps exponential arguments `<= 0` and uses a 6-term Taylor series for `(1 - exp(-x)) / x` when `x < 0.25` (truncation error `< 4.85e-8`).
  - *Caller contract:* `scatter` intentionally omits scattering albedo, phase function, and surface irradiance. Caller must compute `source = albedo * phase * E_surface` and sum `scatter * source` across consecutive intervals, then add `endpoint_radiance * last_transmission`.

### 2.6 [froxel_fog.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/lighting/froxel_fog.wgsl) (70 lines)

Multi-pass volumetric fog shader template (SPDX Apache-2.0). Wronski (2014) frustum-aligned grid (`80 × 45 × 32`, atlas packed vertically as `80 × 1440`).

- **7 Template Holes (`{{...}}`)**
  1. `{{DEST}}` — write-only storage texture identifier at `@group(1) @binding(1)` (`rgba16float`)
  2. `{{LUT}}` — sampled fog LUT texture identifier at `@group(1) @binding(2)` (`texture_2d<f32>`)
  3. `{{FAR}}` — far-plane distance (metres) used in `log_extent` and `composite`
  4. `{{G}}` — Henyey-Greenstein anisotropy `g`, clamped to `[-0.95, 0.95]`
  5. `{{MEDIUM}}` — callable `(vec3f) -> f32` returning local extinction `σ_t`
  6. `{{SUNLIGHT}}` — callable `(vec3f) -> loft_type_FogLight`
  7. `{{LAMPLIGHT}}` — callable `(vec3f) -> loft_type_FogLight`
- **Hardcoded Bindings (`@group(1)`)**
  - `@binding(0) FroxelCells: texture_2d<f32>` (written via render target in `inject`, read in `integrate`)
  - `@binding(1) {{DEST}}: texture_storage_2d<rgba16float, write>` (written in `integrate`)
  - `@binding(2) {{LUT}}: texture_2d<f32>` (read in `composite`)
  - `@binding(3) AaaGuide: texture_2d<f32>` (`.w` = positive ray distance; `<= 0` clamps to `{{FAR}}`)
  - `@binding(4) OpaqueLit: texture_2d<f32>` (pre-fog scene color)
  - `@binding(5) OctaRadiance: texture_2d<f32>` (assumes `6 × side` horizontal octahedral strip; samples poles at `(5*side + side/2, 0)` and `(..., side-1)`)
- **Undeclared Preamble Dependencies**
  - `frame.size` and `frame.eye`
  - `loft_ray(pixel_xy: vec2f) -> vec3f`
- **Structs & Entry Points**
  - `struct loft_type_FogLight { direction: vec3f, radiance: vec3f }` (Loft compiler mangled type name).
  - `screen` (`@vertex`), `inject` (`@fragment`, hardcodes single-scattering albedo `0.92`), `integrate` (`@compute @workgroup_size(8, 8)`), `composite` (`@fragment`, bilinear XY + linear slice Z interpolation).
- **Red-line / Integration Notes**
  - Requires WGSL string substitution for its 7 `{{...}}` holes — must be expanded in `stdlib/` / author-side composition (never via Rust `.replace(...)` in `crates/`).
  - `80 × 45 × 32` has no temporal jitter or reprojection; deterministic per frame, though thin volumetric edges may alias/step.
  - Strictly tied to `AaaGuide` / `OctaRadiance` naming and atlas layouts.

### 2.7 [pbr_taa_tonemap.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/render/pbr_taa_tonemap.wgsl) (322 lines)

Multi-pass TAA, tonemap, half-res RT reflection denoiser, and HiZ depth-max writer. Zero template holes, strict host/binding ABI.

- **Structs & Host Buffer ABI**
  - `FrameUniform` (256 B): `view_proj`, `prev_view_proj`, `inv_view_proj`, `eye_time`, `sun_dir_intensity`, `sun_color_wetness`, `sky_zenith_exposure`, `sky_horizon_pad`.
  - `FrameRow` (336 B): `uniforms`, `light_view_proj`, `limits: vec4u` (`.z` = `epoch`, `0u` disables history; `.w` = flags).
  - **`limits.w` Flag Bitfield:**
    - Bit `0` (`0x1`): sRGB attachment (skip `srgb()` in `fs_tonemap`)
    - Bit `1` (`0x2`): enable 8-tap jitter compensation
    - Bits `2..4`: previous jitter index (`0..7`)
    - Bits `5..7`: current jitter index (`0..7`)
    - Bit `11` (`0x800`): hue-preserving ray-to-box variance clip (`clip_history`)
    - Bit `16` (`0x10000`): HDR passthrough in `fs_tonemap` (bypass vignette, exposure, ACES, sRGB)
    - Bit `17` (`0x20000`): `fixed_grid` — motion vectors already exclude jitter; skips jitter offset and enables stationary sign-bit bypass
- **Hardcoded Bindings**
  - `@group(1) @binding(0) PbrFrame: array<FrameRow>` (`storage, read`)
  - `@group(1) @binding(1) PbrRtHistory: array<vec2u>` (`storage, read`, half-res RGBA f16x2, header `[0] = (dims_tag(full_size), epoch)`)
  - `@group(2) @binding(0) PbrHistory: array<vec2u>` (`storage, read_write`, full-res packed `(RG_f16x2, B_f16 | (|log_depth|_f16 << 16) | (still_sign << 31))`, header `[0] = (dims_tag(size), epoch)`)
  - `@group(2) @binding(1) PbrHiZ: array<u32>` (`storage, read_write`, `[0..15] = view_proj`, `[16..17] = size`, `[18..] = 8×8 tile max depth` as unsigned IEEE bits)
  - `@group(3) @binding(0) HdrColor: texture_2d<f32>` (`.a` = glass/translucency damping mask `smoothstep(0.28, 0.72, a)`)
  - `@group(3) @binding(1) MotionVec: texture_2d<f32>` (`.xy` = UV delta to prev frame, `.z` = expected prev `log2(1 + 1/w)`; `<= 0` = disoccluded)
  - `@group(3) @binding(2) SceneDepth: texture_depth_2d` (standard 0..1 depth, `>= 1.0` = sky)
  - `@group(3) @binding(3) HistoryColor: texture_2d<f32>` (output of `fs_temporal`, consumed by `save_history*` & `fs_tonemap`)
  - `@group(3) @binding(4) RawReflection: texture_2d<f32>` (half-res, `.a` = hit dist)
  - `@group(3) @binding(5) GBufferNormal: texture_2d<f32>` (full-res normal `.xyz`, roughness `.w`)
  - `@group(3) @binding(6) RtReflectColor: texture_storage_2d<rgba16float, write>` (half-res output)
- **Entry Points (6 including vertex)**
  - `vs_screen` (`@vertex`), `fs_temporal` (`@fragment`), `fs_tonemap` (`@fragment`), `rt_reflect_denoise` (`@compute 8×8`), `save_history` (`@compute 8×8`), `save_history_cull` (`@compute 8×8`).
- **Reusable Pure Helpers**
  - `f32_to_f16` / `f16_to_f32` (clamps `[0, 65504]`, truncates toward zero — no rounding, no Inf/NaN), `pack_f16x2` / `unpack_f16x2`, `dimensions_tag`, `rgb_to_ycocg` / `ycocg_to_rgb`, `clip_history`, `aces_fit`, `srgb`.
- **Subtle Issues / Edge Cases Found**
  1. **`fixed_grid` asymmetry:** `fs_temporal` checks `limits.w & 0x20000u` before adding `jitter_delta_pixels()`, whereas `rt_reflect_denoise` (line 266) **unconditionally** adds `jitter_delta_pixels()`.
  2. **Sky pixels bypass TAA:** `z >= 1.0` returns `vec4f(now.rgb, 0.0)` directly (zero ghosting, zero temporal stabilization on sky).
  3. **HiZ depth sign assumption:** `save_history_cull` uses `atomicMax` on raw `bitcast<u32>(depth)` — valid only for non-negative IEEE floats (standard `[0, 1]` depth).
  4. **Sign-bit reuse in `PbrHistory`:** `still` flag is packed into bit 31 of the `depth` f16 word via `bitcast<u32>(color.a) & 0x80000000u` (cleanly preserves sign even if `log_depth` is tiny, and `abs(color.a)` keeps `pack_f16x2` positive).
  5. **Co-located entry points:** Anyone using only `fs_temporal` + `save_history` + `fs_tonemap` still compiles `rt_reflect_denoise` and `save_history_cull` unless split, pulling in unused `@group(1) @binding(1)`, `@group(2) @binding(1)`, and `@group(3) @binding(4..6)` layout declarations if a pipeline layout isn't automatically pruned per entry point.

---

## 3. Clean Integration Blueprint (Continuum Mesh-Bake Pipeline)

### 3.1 Pass Order & Module Composition

1. **Pure Lighting/Optics Library Bundle (zero bindings, zero template holes):**
   Concatenate in order:
   1. `directional_irradiance.wgsl`
   2. `glossy_irradiance.wgsl` (depends on `DiffuseSH`)
   3. `sphere_occlusion.wgsl`
   4. `ripple_focus.wgsl`
   5. `water_column.wgsl`
   This single pure bundle gives mesh-bake shading, probe projection/evaluation, contact AO, phase-locked water ripples + caustics, and closed-form water-column optics with **zero** host ABI coupling.

2. **Baked / Direct Scene Shading Pass (outputs linear `HdrColor`, `MotionVec`, `SceneDepth`):**
   - **Directional irradiance probes:** Bake probes using 48 calls to `sector_direction(k, side)` (`k ∈ 0..23`, `side ∈ {0, 1}`) + `project_irradiance(&sh, w, L(w) / 48.0)`. Store as RGB9E5 via `pack_radiance` if memory-bound. Interpolate signed `DiffuseSH` moments across probes, then evaluate `diffuse_irradiance(sh, n)` (clamping happens last) and `glossy_radiance(sh, r, rough)` for broad specular fill.
   - **Analytical contact AO:** Multiply diffuse probe term by `1.0 - max/combined(sphere_occlusion(a, s))` for nearby proxy spheres/boulders/feet.
   - **Water surface & submerged receivers:**
     - Intersect eye ray with water using `ripple_crossing` (guarded against `abs(d.y) < 0.02` → flat plane fallback to bound loop iterations).
     - Shade water normal via `ripple_footprint` (anisotropic anti-aliasing) and `dielectric_fresnel`.
     - Shade submerged bed using `ripple_focus(p, sun_dir, depth, pixel_size, t)` — apply `focus.gain` to direct sunlight term before water absorption (phase-locked automatically to the surface ripples).
     - Apply `water_column(depth, rd.y, 0.0, dist, sigma_t, k_d)` to attenuate hit radiance by `col.transmission` and add `col.scatter * (omega_0 * phase * E_sun)`.
     - Set `HdrColor.a` to `0.0` on opaque/terrain/underwater surfaces and `0.3..1.0` on heavily reflective exterior glass so TAA preserves sharpness behind windshields while suppressing ghosting.

3. **Optional Froxel Fog Pass (only when heterogeneous media are required):**
   - Prefer analytical `water_column` for homogeneous water/pools/lakes — faster, exact, zero aliasing, zero bindings.
   - Use `froxel_fog.wgsl` only for heterogeneous volumetric media (shafts, local mist, lamps). Keep the 7 `{{...}}` substitutions in author-side Loft/stdlib shader assembly (never in `crates/`). Ensure `frame.{size,eye}`, `loft_ray`, and the 6-face `OctaRadiance` strip match its contract.

4. **Deterministic TAA + Tonemap Pass:**
   - **Option A (zero-edit fast path):** Conform host buffers to `FrameRow` (`@group(1) @binding(0)`), `PbrHistory` (`@group(2) @binding(0)`), and `@group(3) @binding(0..3)` verbatim, and run `fs_temporal` → `save_history` (or `save_history_cull` if HiZ culling is active) → `fs_tonemap`.
     - Recommended `limits.w` flags for crisp deterministic mesh-bake renders: set bit `1` (jitter), bit `11` (`0x800`, hue-preserving `clip_history`), bit `17` (`0x20000`, jitter-free `MotionVec` + stationary exact-history lock), and bit `0` (`0x1`) if rendering to an sRGB attachment (or bit `16` `0x10000` for HDR downstream bloom/capture).
   - **Option B (recommended clean refactor in `stdlib/render/`):** Split `pbr_taa_tonemap.wgsl` into:
     - `taa_core.wgsl` (binding-free pure helpers: `f32_to_f16`/`f16_to_f32`, `pack_f16x2`/`unpack_f16x2`, `rgb_to_ycocg`/`ycocg_to_rgb`, `clip_history`, `aces_fit`, `srgb`, `jitter_offset(index)`), and
     - thin binding wrappers preserving exact existing entry points (`fs_temporal`, `save_history`, `save_history_cull`, `fs_tonemap`, `rt_reflect_denoise`) for backward compatibility.
     Fix the `fixed_grid` check in `rt_reflect_denoise` when Option B is performed so RT reflections respect bit `17` consistently.

### 3.2 Determinism & Quality Checklist

- Reset `PbrFrame[0].limits.z` (`epoch`) whenever camera cuts, resolution changes, or baked assets reload so stale `PbrHistory` never leaks across shots.
- Guarantee `MotionVec` contains true jitter-free UV delta `(prev_uv - curr_uv)` and exact previous `log2(1 + 1/w)` in `.z` whenever enabling bit `17` (`fixed_grid`).
- Ensure `HdrColor.a` is never accidentally left at `1.0` on opaque surfaces (default opaque shader outputs often write `alpha = 1.0`, which would trigger maximum `glass_damp = 1.0` in `fs_temporal` and slash TAA history weight by 88%!).
- Verify `directional_irradiance` accumulation passes `side = 0.0` and `side = 1.0` only, and normalizes weights cleanly (`1/48`).
- Clamp `abs(d.y)` in callers of `ripple_crossing` to avoid grazing-angle iteration blowup or `d.y == 0` NaNs.
- Keep `water_column` `scatter` multiplied by scattering albedo × phase × surface irradiance; do not mistake `col.scatter` for final in-scattered radiance.
