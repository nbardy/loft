# Loft v2.1 Rollout Handoff A — Stdlib `use wgsl`, `fuse { |> }`, Meta-Engines & Serenity Cinema

- **Architect:** Neon-A (Stdlib, Meta-Engine & Serenity Fusion Architect)
- **Target Worktree / Branch:** `/Users/nicholasbardy/git/_wt/loft-v2-integrate` (`feat/loft-v2-integrate`, base HEAD `0e1bb83b`)
- **Workers:** 6 strictly disjoint Helium workers (**He1–He6**) — zero file overlap, safe to execute in parallel and merge cleanly in one integration pass.
- **Architectural Red Lines:**
  - `stdlib/` is uncapped; keep all post/lighting/engine logic in composable `.loft`/`.wgsl` modules.
  - Only **He6** touches `crates/loft-passes/` (~45 LOC surgical hardening + 1 integration test file). **He1–He5** are strictly **0 LOC in `crates/`**.
  - **100% backward compatibility:** every existing `post_pipeline(...)`, `post_pipeline_with_lut(...)`, `film_readout`, `forward_film`, `gtao_gi`, `xegtao`, `froxel_fog`, `realtime_aaa`, `studio_lookdev`, and `scenes/serenity_studies/cinema_looks/cinema.loft` caller continues to compile and render identically.

---

## 0. Verified Compiler Contract (HEAD `0e1bb83b` — Read Before Writing Any Line)

Every rule below was verified directly against `crates/loft-passes/src/{naga_fuse.rs, frame_pass.rs, naga_link.rs, naga_reflect.rs, authored_compute.rs, bundle.rs, pipeline/schedule.rs}` and `crates/loft-check/src/{defaults.rs, source/scope.rs}`:

1. **`use wgsl` files MUST parse and validate standalone under Naga (`loft wgsl-check --forbid-holes`).**
   - `naga_link::link_wgsl_from_graph` does **NOT** inject `stdlib/core/prelude.wgsl`.
   - If a standalone WGSL file uses `frame`, `loft_ray`, or `LOFT_EMPTY`, it must `//@import` a standalone header (`stdlib/core/frame_uniform.wgsl`, created by He3) or avoid them.
   - `//@import "rel/path.wgsl" as alias` is preprocessed by `naga_link.rs`: `alias::sym` is stripped to `sym` and `enable ...;` lines are hoisted. Keep helper function names prefixed (e.g. `optics_*`, `stage_*`, `xe_*`, `froxel_*`) to avoid symbol collisions when two files are linked together.
   - **WGSL `override` rule (CRITICAL):** In WGSL, an `override X: f32 = 1.0;` **CANNOT** be used in a module-scope `const` initializer (`const Y = log2(1.0 + X);` is a Naga parse error!). Always compute derived values inside functions (`let y = log2(1.0 + X);`).
   - **Never use `@id(N)` on `override` declarations** in `fuse` stage files (`naga_link` rejects duplicate `@id(N)` across multi-module clusters). Named `override FOO: f32 = ...;` works everywhere and deduplicates cleanly.
   - **No frame-fact `if aov != beauty` expressions in `use wgsl` overrides:** `eval_override_f64` evaluates via `stage0`, which supports literals, `const`, `param`, and schedule parameters, **not** legacy template facts (`aov`, `drawn`, `edges`, `paper`).
   - **Per-entry `naga::compact` DCE:** `frame_pass.rs` passes `retain_entries: vec![entry]` + `compact: true` for `dispatch(alias::entry, ...)` and `draw(alias::vs, alias::fs, ...)`. Unused globals in multi-entry files are automatically stripped — zero `Unused*` stubs or `{{SRC}}`/`{{DST}}` hacks needed.
   - **Explicit binding aliasing:** `reads [Res as WgslName]` and `writes [Res as WgslName]` work on declared `target`s, `table`s, AND stock stores (`ColorHdr as HdrRd`, `ColorHdr as HdrWr`, `Vis64 as VisRd`, `ShadowMap as ...`).

2. **`fuse { ... |> ... }` grammar & purity contract (`parser.rs`, `frame_pass.rs`, `naga_fuse.rs`):**
   - Syntax:
     ```loft
     fuse {
       let base = SrcHdr |> m::stage_a(PARAM: val) |> m::stage_b
       let halo = base |> m::opaque_compute_barrier(GAIN: g)
       Swapchain = (base + halo) |> m::stage_c |> m::stage_d
     }
     ```
   - Specify the sink **either** via `fuse -> Target { ... }` **or** `Target = ...` on the last line — **never both** (`duplicate output target`).
   - Pointwise stages MUST have signature:
     - `fn stage(p: vec4f) -> vec4f`
     - `fn stage(p: vec4f, ctx: PixelCtx) -> vec4f`
     - `fn stage(a: vec4f, b: vec4f) -> vec4f` (or with trailing `ctx: PixelCtx`)
     where `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }` has that exact struct name and field names.
   - Scalar parameters are **never** passed positionally to a fuse stage; pass them as named override args `alias::stage(EXPOSURE_EV: exposure_ev)` matching `override EXPOSURE_EV: f32 = ...;`. Positional args in `fuse` must be pixel wires (`let` bindings or targets).
   - **Forbidden inside pointwise stages (and transitive callees):** `textureLoad`, `textureSample`, `var<private>`, `var<workgroup>`, `var<storage, read_write>`, writable storage textures, atomics, barriers, `discard`, `ray_query`, subgroup ops.
   - **Opaque neighborhood barriers inside `fuse`:** any `@compute @workgroup_size(8, 8)` entry in a `use wgsl` module. Its sampled `texture_2d<f32>` global(s) bind in declaration order to `node.inputs[0..]`; its `texture_storage_2d<rgba16float, write>` global binds to `node.output`. An opaque stage **cannot** write `Swapchain` directly — bind it to `let x = ...` or a declared target.
   - **`Det` safety:** `PixelCtx.time` is filled with `0.0` (deterministic). Do **not** read `frame.eye.w` inside `Det` fuse stages (use `override SEED: u32 = 17u;` instead) so default `fuse { ... }` stays `Det`.
   - **Cost budget safety (HEAD `0e1bb83b` default: `128 ALU / 24 trans / 48 live_f32 / 2 branches`):** Keep every pointwise fuse stage in He1/He2/He4 **branchless (`branches == 0`, use `select(...)` instead of `if`/`switch`)** and lean (`<= 32 ALU`, `<= 14 live_f32`) so 3–4 stage clusters fuse into **1 pass** even before He6's budget headroom patch!
   - **`Swapchain` color space (CRITICAL):** Loft's `Swapchain` surface performs hardware linear→sRGB encoding (matching `stdlib/post/pipeline.wgsl` L241 and `scenes/serenity_studies/cinema_looks/display.wgsl` L64). Final `Swapchain` stages must apply sRGB-space LUT/print/TPDF dither and then return **`vec4f(optics_srgb_decode(out_srgb), 1.0)`** (linear display light `[0, 1]`, alpha `1.0`). Remember `(base + halo)` adds `.a` too, so always set `.a = 1.0` in the final stage!
   - **Schedule parameter substitution (`defaults.rs` L207–220):** `pub schedule foo(src_hdr, dst, exposure_ev = 0.0) { fuse { dst = src_hdr |> m::stage(EXPOSURE_EV: exposure_ev) } }` is 100% supported by the compiler!
   - **`loft test-gpu` rule (`crates/loft-cli/src/test_gpu.rs`):** `loft test-gpu` feeds raw WGSL directly to `wgpu` without `//@import` preprocessing — so `tests/gpu_fuse_parity.wgsl` MUST be 100% self-contained standalone WGSL using the Seam C `@group(0) @binding(0) test_in` / `@group(0) @binding(1) test_out` ABI.

---

## 1. Strictly Disjoint File Ownership Matrix

| Worker | Owned Files (Create / Edit) | Must NOT Touch |
|---|---|---|
| **He1** | `stdlib/post/stages_grade.wgsl` (NEW)<br>`stdlib/post/stages_halation.wgsl` (NEW)<br>`stdlib/post/stages_lut3d.wgsl` (NEW)<br>`stdlib/post/stages_drt.wgsl` (NEW)<br>`stdlib/post/pipeline_fused.loft` (NEW) | `stdlib/post/{pipeline.loft, pipeline.wgsl, optics.wgsl, grade_aov.wgsl, cinema_looks.wgsl, lut3d.loft, lut.loft, lut.wgsl}` |
| **He2** | `stdlib/engines/film_readout_stages.wgsl` (NEW)<br>`stdlib/engines/film_readout_fused.loft` (NEW)<br>`stdlib/engines/forward_film_stages.wgsl` (NEW)<br>`stdlib/engines/forward_film_fused.loft` (NEW) | `stdlib/engines/{film_readout.loft, forward_film.loft, cinema_pathtrace.loft, realtime_aaa.loft, studio_lookdev.loft, *.wgsl}` |
| **He3** | `stdlib/core/frame_uniform.wgsl` (NEW)<br>`stdlib/lighting/xegtao.wgsl` (MIGRATE)<br>`stdlib/lighting/xegtao.loft` (MIGRATE)<br>`stdlib/lighting/froxel_resolve.wgsl` (NEW)<br>`stdlib/lighting/froxel_fog.loft` (EDIT)<br>`stdlib/lighting/gtao_v2.wgsl` (NEW)<br>`stdlib/lighting/gtao_v2.loft` (NEW) | `stdlib/lighting/{gtao_gi.loft, gtao_gi.wgsl, gtao_blit.wgsl, gtao_half.wgsl, froxel_fog.wgsl, online_nrc.*, ibl_octa.*, local_lights.*}` |
| **He4** | `scenes/serenity_studies/cinema_looks/serenity_fuse_stages.wgsl` (NEW)<br>`scenes/serenity_studies/cinema_looks/cinema_fused.loft` (NEW)<br>`scenes/serenity_studies/cinema_looks/fitted_scene_fused.loft` (NEW) | `scenes/serenity_studies/cinema_looks/{cinema.loft, fitted_scene.loft, display.wgsl, print.wgsl, exposure.wgsl}` |
| **He5** | `scenes/smoke_fuse_post.loft` (NEW)<br>`tests/gpu_fuse_parity.wgsl` (NEW)<br>`tools/loft-verify/bench_fuse_ab.py` (NEW) | `scenes/smoke_fuse_dag.*`, `tests/gpu_post_parity.wgsl` |
| **He6** | `crates/loft-passes/src/frame_pass.rs` (EDIT)<br>`crates/loft-passes/src/naga_fuse.rs` (EDIT)<br>`crates/loft-passes/tests/fuse_stdlib_pipeline.rs` (NEW) | `crates/loft-passes/tests/naga_fuse.rs`, all `stdlib/` and `scenes/` |

---

## 2. Worker Specifications

---

### He1 — `stdlib/post/` Standalone WGSL Stage Library + Fused DI Pipeline

**Goal:** Deliver a zero-hole, `loft wgsl-check --forbid-holes`-clean pointwise & barrier stage library in `stdlib/post/` plus `stdlib/post/pipeline_fused.loft` implementing fused DI cinema pipelines (`post_pipeline_fused`, `post_pipeline_fused_agx`, `post_pipeline_fused_to`) with **0 breaking changes** to `stdlib/post/pipeline.loft`.

#### File 1: `stdlib/post/stages_grade.wgsl` (NEW)
Standalone pure-by-value linear HDR grading stages (0 branches, 0 `@group/@binding`, `wgsl-check --forbid-holes` clean):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 pointwise linear HDR grading stages (zero template holes, branchless).

override EXPOSURE_EV: f32 = 0.0;
override GRADE_GAMMA: f32 = 1.14;
override GRADE_PIVOT: f32 = 0.34;
override SHADOW_COOL: f32 = 0.28;
override VIBRANCE_AMT: f32 = 0.12;

fn grade_luma(c: vec3f) -> f32 {
  return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

// Stage 1: Linear scene-referred exposure trim in EV stops.
fn stage_exposure(p: vec4f) -> vec4f {
  return vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a);
}

// Stage 2: Branchless pivot-anchored linear contrast + cool steel shadow density.
// Matches Stage A tone-shaping intent without branching so clusters stay under cost caps.
fn stage_grade_linear(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let y = max(grade_luma(rgb), 0.0);
  let pivot = max(GRADE_PIVOT, 1e-3);
  let gamma = select(1.0, GRADE_GAMMA, GRADE_GAMMA > 0.0);
  let dark = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
  let rel = max(y, 1e-4) / pivot;
  let target_y = pivot * pow(rel, gamma);
  let scale = clamp(target_y / max(y, 1e-4), 0.40, 1.35);
  let contrasted = rgb * mix(1.0, scale, dark * 0.85 + 0.15);
  let sh_w = 1.0 - smoothstep(0.02, 0.28, y);
  let cool = clamp(max(SHADOW_COOL, 0.0) * sh_w, 0.0, 1.0);
  let graded = contrasted * mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), cool);
  return vec4f(max(graded, vec3f(0.0)), p.a);
}

// Optional Stage: Branchless hue-safe selective vibrance in linear light.
fn stage_vibrance(p: vec4f) -> vec4f {
  let c = max(p.rgb, vec3f(0.0));
  let y = grade_luma(c);
  let hi = max(c.r, max(c.g, c.b));
  let lo = min(c.r, min(c.g, c.b));
  let sat = (hi - lo) / max(hi, 1e-4);
  let hi_guard = 1.0 - 0.58 * smoothstep(0.58, 1.25, y);
  let gain = 1.0 + VIBRANCE_AMT * (1.0 - sat * 0.72) * hi_guard;
  return vec4f(max(mix(vec3f(y), c, gain), vec3f(0.0)), p.a);
}
```

#### File 2: `stdlib/post/stages_halation.wgsl` (NEW)
Standalone Vision3 35mm radial exponential PSF halation `@compute` barrier (reuses `optics.wgsl` via `//@import`):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 Vision3 5x5 radial exponential PSF optical halation barrier.
//@import "optics.wgsl" as opt

override HALO_THRESH: f32 = 0.90;
override HALO_CLAMP: f32 = 16.0;
override HALO_GAIN: f32 = 0.22;
override HALO_GREEN: f32 = 0.24;
override HALO_BLUE: f32 = 0.03;

@group(3) @binding(0) var Src: texture_2d<f32>;
@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(8, 8)
fn stage_halation(@builtin(global_invocation_id) gid: vec3u) {
  let dst_dims = textureDimensions(Dst);
  if gid.x >= dst_dims.x || gid.y >= dst_dims.y {
    return;
  }
  let src_dims = vec2i(textureDimensions(Src));
  let max_px = max(src_dims - vec2i(1), vec2i(0));
  let px = vec2i(gid.xy);
  var accum = vec3f(0.0);
  var w_sum = 0.0;
  for (var dy: i32 = -2; dy <= 2; dy = dy + 1) {
    for (var dx: i32 = -2; dx <= 2; dx = dx + 1) {
      let off = vec2f(f32(dx), f32(dy));
      let w = exp(-length(off) / 1.85);
      let sample_px = clamp(px + vec2i(dx, dy), vec2i(0), max_px);
      let raw = textureLoad(Src, sample_px, 0).rgb;
      accum = accum + opt::optics_halation_energy(raw, HALO_THRESH, HALO_CLAMP) * w;
      w_sum = w_sum + w;
    }
  }
  let energy = accum / max(w_sum, 1e-6);
  let halo = opt::optics_halation_tint(energy, HALO_GAIN, HALO_GREEN, HALO_BLUE);
  textureStore(Dst, px, vec4f(halo, 0.0));
}
```
> Note: `textureStore(Dst, px, vec4f(halo, 0.0))` keeps `.a = 0.0` so `(base + halo).a == base.a`.

#### File 3: `stdlib/post/stages_lut3d.wgsl` (NEW)
Standalone branchless OKLab / print-emulsion stages AND a table-backed 33³ RGB10 lookup stage (`stage_lut3d_table`, reading `Lut3dGrade: array<u32>`, activated by He6):

- Include `override LUT_MIX: f32 = 0.65;`, `override OKLAB_WARM_A: f32 = 0.008;`, `override OKLAB_WARM_B: f32 = 0.014;`.
- Export **branchless** pointwise stages (0 `if`/`switch`):
  1. `fn stage_oklab_print(p: vec4f) -> vec4f` — D65 OKLab gentle perceptual shoulder + subtle warm highlight / cool shadow split-tone (matching `lut.wgsl`'s exact `OKLAB_FROM_SRGB` / `OKLAB_FROM_LMS` / `LMS_FROM_OKLAB` / `SRGB_FROM_OKLAB_LMS` matrices, 0 branches).
  2. `fn stage_print_2383(p: vec4f) -> vec4f` — Branchless Clean Kodak 2383 Orbital print emulsion operating in linear display light `[0, 1]` (distilled from `cinema_looks.wgsl` `lookId == 6`: tight pitch-rich sapphire toe, neutral-ivory highlights, soft shoulder at `0.78`, mixed by `saturate(LUT_MIX)`).
  3. `fn stage_print_dune(p: vec4f) -> vec4f` — Branchless Greig Fraser 35mm Dune print curve in linear display light (restrained desaturation, cool-slate toe, sand-amber highlight shoulder, mixed by `saturate(LUT_MIX)`).
  4. **Table-backed 33³ RGB10 LUT stage** (used with He6's SSBO binding support; `naga::compact` strips `Lut3dGrade` automatically whenever `stage_lut3d_table` is not called!):
     ```wgsl
     @group(1) @binding(0) var<storage, read> Lut3dGrade: array<u32>;
     fn stage_lut3d_cell(p: vec3u) -> vec3f {
       let bits = Lut3dGrade[dot(p, vec3u(1u, 33u, 1089u))];
       return vec3f(vec3u(bits, bits >> 10u, bits >> 20u) & vec3u(1023u)) / 1023.0;
     }
     fn stage_lut3d_table(p: vec4f) -> vec4f {
       let lin = max(p.rgb, vec3f(0.0));
       let s = select(12.92 * lin, 1.055 * pow(max(lin, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055, lin > vec3f(0.0031308));
       let q = clamp(s, vec3f(0.0), vec3f(1.0)) * 32.0;
       let i = min(vec3u(q), vec3u(31u));
       let d = q - vec3f(i);
       let a = mix(stage_lut3d_cell(i), stage_lut3d_cell(i + vec3u(1u, 0u, 0u)), d.x);
       let b = mix(stage_lut3d_cell(i + vec3u(0u, 1u, 0u)), stage_lut3d_cell(i + vec3u(1u, 1u, 0u)), d.x);
       let e = mix(stage_lut3d_cell(i + vec3u(0u, 0u, 1u)), stage_lut3d_cell(i + vec3u(1u, 0u, 1u)), d.x);
       let f = mix(stage_lut3d_cell(i + vec3u(0u, 1u, 1u)), stage_lut3d_cell(i + vec3u(1u, 1u, 1u)), d.x);
       let out_s = mix(s, mix(mix(a, b, d.y), mix(e, f, d.y), d.z), clamp(LUT_MIX, 0.0, 1.0));
       let out_lin = select(out_s / 12.92, pow(max((out_s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4)), out_s > vec3f(0.04045));
       return vec4f(max(out_lin, vec3f(0.0)), p.a);
     }
     ```
   - **NOTE:** Because `stage_lut3d_table` is NOT called by `post_pipeline_fused`, `naga::compact` strips `Lut3dGrade` completely from `post_pipeline_fused` (zero SSBO dependency on HEAD `0e1bb83b`), while He6's `fuse_stdlib_pipeline.rs` tests `stage_lut3d_table` directly!

#### File 4: `stdlib/post/stages_drt.wgsl` (NEW)
Standalone branchless DRT + finish stages (`//@import "optics.wgsl" as opt`):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Standalone Wave 3 branchless DRT (OpenDRT v1.1 / AgX Punchy / ACES) & Swapchain finish stages.
//@import "optics.wgsl" as opt

struct PixelCtx {
  coord: vec2u,
  uv: vec2f,
  dims: vec2u,
  time: f32,
}

override DRT_CONTRAST: f32 = 1.15;
override DRT_PEAK_NITS: f32 = 100.0;
override AGX_PUNCH: f32 = 1.24;
override VIGNETTE_AMT: f32 = 0.10;
override DITHER_SEED: u32 = 17u;

// Branchless OpenDRT v1.1 Michaelis-Menten (exact match to optics_opendrt for m > 0, 0 branches).
fn stage_opendrt(p: vec4f) -> vec4f {
  let rgb = max(p.rgb, vec3f(0.0));
  let m = max(rgb.r, max(rgb.g, rgb.b));
  let lp = max(DRT_PEAK_NITS, 100.0);
  let hdr_ratio = max(lp / 100.0, 1.0);
  let k = clamp(DRT_CONTRAST, 0.5, 2.5);
  let grey_disp = clamp(0.18 * pow(max(hdr_ratio, 1e-6), 0.13) / hdr_ratio, 0.005, 0.5);
  let s_scale = 0.18 * (pow(max(grey_disp, 1e-6), -1.0 / k) - 1.0);
  let ts_in = (m * m) / max(m + 0.003, 1e-6);
  let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), k);
  let chroma = rgb / max(m, 1e-6);
  let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
  let desat = mix(chroma, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
  let luma_c = opt::optics_luma(desat);
  let shadow_guard = smoothstep(0.0, 0.04, ts);
  let final_c = mix(vec3f(luma_c), desat, mix(0.82, 1.0, shadow_guard));
  let toned = select(vec3f(0.0), clamp(final_c * ts, vec3f(0.0), vec3f(1.0)), m > 0.0);
  return vec4f(toned, p.a);
}

// Branchless scene-linear AgX Punchy (returns display-linear [0, 1], 0 branches).
fn stage_agx_punchy(p: vec4f) -> vec4f {
  return vec4f(opt::optics_agx_punchy(p.rgb, AGX_PUNCH), p.a);
}

// Branchless ACES Narkowicz (returns display-linear [0, 1], 0 branches).
fn stage_aces_narkowicz(p: vec4f) -> vec4f {
  let v = max(p.rgb, vec3f(0.0));
  let out_c = clamp((v * (2.51 * v + 0.03)) / max(v * (2.43 * v + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
  return vec4f(out_c, p.a);
}

// Final Swapchain presentation finish: optical vignette + post-DRT sRGB TPDF dither
// + IEC sRGB decode back to linear light for Loft's sRGB Swapchain attachment.
fn stage_finish_swapchain(p: vec4f, ctx: PixelCtx) -> vec4f {
  let ndc = ctx.uv * 2.0 - vec2f(1.0);
  let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
  let lin = max(p.rgb, vec3f(0.0)) * (1.0 - clamp(VIGNETTE_AMT, 0.0, 1.0) * edge);
  let srgb = clamp(opt::optics_srgb_encode(lin) + vec3f(opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), DITHER_SEED)), vec3f(0.0), vec3f(1.0));
  return vec4f(opt::optics_srgb_decode(srgb), 1.0);
}
```

#### File 5: `stdlib/post/pipeline_fused.loft` (NEW)
```loft
# SPDX-License-Identifier: Apache-2.0
# Composable Wave 3 Fused DI Cinema Post-Processing Schedules (0 LOC in crates/, 0 template holes).
# Fuses exposure + linear grade into 1 @compute pass, isolates 5x5 Vision3 halation as an opaque barrier,
# and fuses (base + halo) + DRT + print emulsion + vignette/TPDF finish into 1 @fragment Swapchain pass.
use wgsl "stages_grade.wgsl" as grade
use wgsl "stages_halation.wgsl" as hal
use wgsl "stages_lut3d.wgsl" as lut
use wgsl "stages_drt.wgsl" as drt

# OpenDRT v1.1 + Clean 2383 Orbital fused DI pipeline -> Swapchain (3 passes fused vs 7 passes --no-fuse).
pub schedule post_pipeline_fused(
  src_hdr,
  exposure_ev = 0.0,
  grade_gamma = 1.14,
  halo_gain = 0.22,
  contrast = 1.15,
  lut_mix = 0.65,
  vignette = 0.10,
) {
  fuse {
    let base = src_hdr
      |> grade::stage_exposure(EXPOSURE_EV: exposure_ev)
      |> grade::stage_grade_linear(GRADE_GAMMA: grade_gamma)
    let halo = base |> hal::stage_halation(HALO_GAIN: halo_gain)
    Swapchain = (base + halo)
      |> drt::stage_opendrt(DRT_CONTRAST: contrast)
      |> lut::stage_print_2383(LUT_MIX: lut_mix)
      |> drt::stage_finish_swapchain(VIGNETTE_AMT: vignette)
  }
}

# AgX Punchy + Greig Fraser 35mm Dune fused DI pipeline -> Swapchain (3 passes fused vs 7 passes --no-fuse).
pub schedule post_pipeline_fused_agx(
  src_hdr,
  exposure_ev = 0.0,
  halo_gain = 0.14,
  agx_punch = 1.24,
  lut_mix = 0.75,
  vignette = 0.14,
) {
  fuse {
    let base = src_hdr
      |> grade::stage_exposure(EXPOSURE_EV: exposure_ev)
      |> grade::stage_vibrance
    let halo = base |> hal::stage_halation(HALO_GAIN: halo_gain)
    Swapchain = (base + halo)
      |> drt::stage_agx_punchy(AGX_PUNCH: agx_punch)
      |> lut::stage_print_dune(LUT_MIX: lut_mix)
      |> drt::stage_finish_swapchain(VIGNETTE_AMT: vignette)
  }
}

# Offscreen fused DI pipeline -> arbitrary rgba16f target (all @compute clusters, 0 Swapchain dependency).
pub schedule post_pipeline_fused_to(
  src_hdr,
  dst_hdr,
  exposure_ev = 0.0,
  grade_gamma = 1.14,
  halo_gain = 0.22,
  contrast = 1.15,
  lut_mix = 0.65,
) {
  fuse {
    let base = src_hdr
      |> grade::stage_exposure(EXPOSURE_EV: exposure_ev)
      |> grade::stage_grade_linear(GRADE_GAMMA: grade_gamma)
    let halo = base |> hal::stage_halation(HALO_GAIN: halo_gain)
    dst_hdr = (base + halo)
      |> drt::stage_opendrt(DRT_CONTRAST: contrast)
      |> lut::stage_print_2383(LUT_MIX: lut_mix)
  }
}
```

**He1 Verification Gates:**
- `loft wgsl-check --forbid-holes stdlib/post/stages_grade.wgsl stdlib/post/stages_halation.wgsl stdlib/post/stages_lut3d.wgsl stdlib/post/stages_drt.wgsl` exits 0.
- `post_pipeline_fused` fuses tail `(base + halo) |> stage_opendrt |> stage_print_2383 |> stage_finish_swapchain` into **1** `@fragment` pass (total 3 passes fused vs 7 `--no-fuse`).

---

### He2 — `stdlib/engines/` Meta-Engine `fuse` + `use wgsl` Showcase

**Goal:** Deliver 2 additive, zero-hole, `fuse { |> }` + `use wgsl` meta-engine modules (`film_readout_fused` and `forward_film_fused`) demonstrating real sensor resolve + exposure + glare + display-curve fusion while leaving `film_readout.loft`, `forward_film.loft`, and all existing engines 100% backward-compatible.

#### Pair 1: `stdlib/engines/film_readout_stages.wgsl` (NEW) + `stdlib/engines/film_readout_fused.loft` (NEW)
- **`stdlib/engines/film_readout_stages.wgsl`** (`//@import "../post/optics.wgsl" as opt`, zero template holes, zero `frame` dependency — uses `textureDimensions(Src)` and `PixelCtx`!):
  - `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }`
  - `override FOCUS_M: f32 = 4.0;`, `override PUPIL_M: f32 = 0.02;`, `override FOV_RAD: f32 = 0.785398;`, `override EXPOSURE_EV: f32 = 0.0;`, `override TOE_GAMMA: f32 = 1.06;`, `override DRT_CONTRAST: f32 = 1.15;`, `override VIGNETTE_AMT: f32 = 0.08;`
  - `@group(3) @binding(0) var Src: texture_2d<f32>;`
  - `@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;`
  - **Opaque `@compute @workgroup_size(8, 8) fn stage_coc_resolve`:**
    - Mirrors `stdlib/engines/sensor_resolve.wgsl`'s 5×5 finite-entrance-pupil CoC + dual-variance edge-preserving sensor filter using `textureDimensions(Src)` instead of `frame.size` (`scale = 0.5 * f32(src_dims.y) / tan(0.5 * FOV_RAD)`), writing resolved linear HDR + depth `.w` to `Dst`.
  - **Branchless pointwise stages (`branches == 0`):**
    1. `fn stage_sensor_exposure(p: vec4f) -> vec4f` — `vec4f(max(p.rgb, vec3f(0.0)) * exp2(EXPOSURE_EV), p.a)`.
    2. `fn stage_sensor_toe(p: vec4f) -> vec4f` — branchless photochemical shadow toe compression (`pow(max(y, 1e-4) / 0.18, TOE_GAMMA)` blended smoothly below `0.36`).
    3. `fn stage_sensor_opendrt(p: vec4f) -> vec4f` — branchless OpenDRT v1.1 (no `if m <= 0.0`, uses `select`), returning display-linear `[0, 1]`.
    4. `fn stage_sensor_present(p: vec4f, ctx: PixelCtx) -> vec4f` — optical vignette + `opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), 29u)` in sRGB + `opt::optics_srgb_decode` to linear Swapchain (`alpha = 1.0`).
- **`stdlib/engines/film_readout_fused.loft`:**
  ```loft
  # SPDX-License-Identifier: Apache-2.0
  # Fused Camera Sensor Readout & Display Meta-Engine (0 LOC in crates/, 0 template holes).
  # Companion to `film_readout.loft`: isolates 5x5 CoC aperture filter as a neighborhood barrier,
  # then fuses exposure + toe + OpenDRT + vignette/dither into 1 Swapchain fragment pass.
  use wgsl "film_readout_stages.wgsl" as sensor

  pub schedule sensor_preview_fused(
    src_hdr,
    focus = 4.0,
    pupil = 0.02,
    fov = 0.785398,
    exposure_ev = 0.0,
    contrast = 1.15,
    vignette = 0.08,
  ) {
    fuse {
      let resolved = src_hdr |> sensor::stage_coc_resolve(FOCUS_M: focus, PUPIL_M: pupil, FOV_RAD: fov)
      Swapchain = resolved
        |> sensor::stage_sensor_exposure(EXPOSURE_EV: exposure_ev)
        |> sensor::stage_sensor_opendrt(DRT_CONTRAST: contrast)
        |> sensor::stage_sensor_present(VIGNETTE_AMT: vignette)
    }
  }

  # Pure pointwise 3-stage @compute sensor develop chain -> offscreen target (1 fused pass vs 3 --no-fuse).
  pub schedule sensor_develop_fused(
    src_hdr,
    dst_hdr,
    exposure_ev = 0.0,
    toe_gamma = 1.06,
    contrast = 1.15,
  ) {
    fuse {
      dst_hdr = src_hdr
        |> sensor::stage_sensor_exposure(EXPOSURE_EV: exposure_ev)
        |> sensor::stage_sensor_toe(TOE_GAMMA: toe_gamma)
        |> sensor::stage_sensor_opendrt(DRT_CONTRAST: contrast)
    }
  }
  ```
  - Pass counts: `sensor_preview_fused` = **2 passes fused** (1 opaque CoC compute + 1 fused Swapchain fragment) vs **4 passes `--no-fuse`**; `sensor_develop_fused` = **1 pass fused** vs **3 passes `--no-fuse`**.

#### Pair 2: `stdlib/engines/forward_film_stages.wgsl` (NEW) + `stdlib/engines/forward_film_fused.loft` (NEW)
- **`stdlib/engines/forward_film_stages.wgsl`** (`//@import "../post/optics.wgsl" as opt`, zero template holes):
  - Full-screen MSAA4 dual-plate resolve entry points (`@vertex fn vs_quad`, `@fragment fn fs_resolve_msaa`) reading `@group(1) @binding(0) var PlateA: texture_multisampled_2d<f32>;` and `@group(1) @binding(1) var PlateB: texture_multisampled_2d<f32>;` (exact NaN-safe finite exposure merge from `stdlib/post/forward_film.wgsl` L16–25!).
  - Standalone `fuse` stages (stripped cleanly by `naga::compact` when `vs_quad`/`fs_resolve_msaa` is compiled, and vice versa!):
    - `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }`
    - `override EXPOSURE_EV: f32 = 0.0;`, `override GLARE_GAIN: f32 = 0.14;`, `override GLARE_THRESH: f32 = 0.85;`, `override DRT_CONTRAST: f32 = 1.14;`, `override VIGNETTE_AMT: f32 = 0.08;`
    - `@group(3) @binding(0) var Src: texture_2d<f32>;`
    - `@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;`
    - `fn stage_exposure(p: vec4f) -> vec4f` — linear EV gain (0 branches).
    - `@compute @workgroup_size(8, 8) fn stage_glare_psf` — 5×5 dual-lobe optical glare PSF barrier (exact Jimenez knee from `opt::optics_halation_energy` + warm/neutral lens glare spread).
    - `fn stage_filmic_drt(p: vec4f) -> vec4f` — branchless OpenDRT v1.1 (0 branches).
    - `fn stage_display_dither(p: vec4f, ctx: PixelCtx) -> vec4f` — vignette + sRGB TPDF dither + `opt::optics_srgb_decode` to linear Swapchain (`alpha = 1.0`, 0 branches).
- **`stdlib/engines/forward_film_fused.loft`:**
  ```loft
  # SPDX-License-Identifier: Apache-2.0
  # Fused Forward-Film Resolve + Glare + Filmic Develop Meta-Engine (0 LOC in crates/, 0 template holes).
  # Companion to `forward_film.loft`: replaces 11-pass template mip chain with MSAA4 resolve
  # (`use wgsl` + `reads [X as PlateA, Y as PlateB]`) + fused glare/DRT/dither DAG.
  use wgsl "forward_film_stages.wgsl" as ff

  target FilmFusedHdr: rgba16f view

  pub schedule forward_film_fused(
    plate_a,
    plate_b,
    out_target,
    exposure_ev = 0.0,
    glare_gain = 0.14,
    contrast = 1.14,
    vignette = 0.08,
  ) {
    pass resolve_exposures_fused reads [plate_a as PlateA, plate_b as PlateB] writes [FilmFusedHdr] {
      draw(ff::vs_quad, ff::fs_resolve_msaa, vertices: 3, cull: none)
    }
    fuse {
      let sharp = FilmFusedHdr |> ff::stage_exposure(EXPOSURE_EV: exposure_ev)
      let glare = sharp |> ff::stage_glare_psf(GLARE_GAIN: glare_gain)
      out_target = (sharp + glare)
        |> ff::stage_filmic_drt(DRT_CONTRAST: contrast)
        |> ff::stage_display_dither(VIGNETTE_AMT: vignette)
    }
  }
  ```
  - Pass counts: **4 passes fused** (`resolve` + `sharp` + `glare` + fused `out_target`) vs **6 passes `--no-fuse`** (and down from 11 template passes in legacy `forward_film.loft`), with **0 template holes**!

**He2 Verification Gates:**
- `loft wgsl-check --forbid-holes stdlib/engines/film_readout_stages.wgsl stdlib/engines/forward_film_stages.wgsl` exits 0.
- Legacy `stdlib/engines/film_readout.loft` and `stdlib/engines/forward_film.loft` remain untouched.

---

### He3 — `stdlib/lighting/` `use wgsl` + `//@import` + `naga::compact` Migrations

**Goal:** Create the shared standalone `stdlib/core/frame_uniform.wgsl` ABI header, migrate **2 high-value lighting modules in-place** (`xegtao` fully; `froxel_fog` resolve/integrate passes while preserving `.loft` callback backward-compat), and ship `stdlib/lighting/gtao_v2.{loft,wgsl}` as a clean zero-hole `use wgsl` GTAO+GI v2 module.

#### File 1: `stdlib/core/frame_uniform.wgsl` (NEW)
Exact byte-for-byte standalone match to `stdlib/core/prelude.wgsl` (zero `{{NONCE}}` template holes, `wgsl-check --forbid-holes` clean):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Standalone @group(0) @binding(0) FrameUniform ABI & camera ray helper for `use wgsl` modules.
// Byte-identical to `stdlib/core/prelude.wgsl` (zero template holes).

struct Frame {
  view_proj: mat4x4<f32>,
  inv_view_proj: mat4x4<f32>,
  eye: vec4<f32>,
  sun: vec4<f32>,
  size: vec4<u32>,
  cold: vec4<u32>,
  light_vp: mat4x4<f32>,
}

@group(0) @binding(0) var<uniform> frame: Frame;

const LOFT_EMPTY: u32 = 0xffffffffu;

// Camera ray through pixel coordinates (pixel units, center at +0.5).
// Reads frame.size, frame.inv_view_proj, and frame.eye.xyz (does NOT read frame.eye.w clock -> Det).
fn loft_ray(px: vec2<f32>) -> vec3<f32> {
  let ndc = vec2<f32>(px.x / f32(frame.size.x) * 2.0 - 1.0, 1.0 - px.y / f32(frame.size.y) * 2.0);
  let far = frame.inv_view_proj * vec4<f32>(ndc, 1.0, 1.0);
  return normalize(far.xyz / far.w - frame.eye.xyz);
}
```

#### Migration 1 (In-Place, 100% Backward-Compatible): `stdlib/lighting/xegtao.wgsl` + `stdlib/lighting/xegtao.loft`
- **Why XeGTAO is ideal:** Eliminates the `{{SRC}}` / `{{DST}}` / `{{RADIUS}}` template-hole hack completely with ZERO API changes (`pub target AaaGuide`, `pub target BentVisibility`, `pub schedule xegtao(radius = 1.3)` remain identical, so `stdlib/engines/realtime_aaa.loft` works untouched!).
- **`stdlib/lighting/xegtao.wgsl` changes:**
  1. Preserve the exact MIT license header at top.
  2. Add `//@import "../core/frame_uniform.wgsl" as core`
  3. Replace `@group(1)/@group(2)` templated bindings with clean explicit read/write names (Naga's per-entry `naga::compact` strips unused bindings per entry point):
     ```wgsl
     @group(1) @binding(0) var AaaGuide: texture_2d<f32>;
     @group(1) @binding(1) var DepthHalfRd: texture_2d<f32>;
     @group(1) @binding(2) var DepthQuarterRd: texture_2d<f32>;
     @group(1) @binding(3) var DepthEighthRd: texture_2d<f32>;
     @group(1) @binding(4) var RawHorizon: texture_2d<f32>;
     @group(2) @binding(0) var DepthHalfWr: texture_storage_2d<rgba16float, write>;
     @group(2) @binding(1) var DepthQuarterWr: texture_storage_2d<rgba16float, write>;
     @group(2) @binding(2) var DepthEighthWr: texture_storage_2d<rgba16float, write>;
     override SEARCH_RADIUS: f32 = 1.3;
     ```
  4. **CRITICAL WGSL FIX:** Delete `const search_radius = f32({{RADIUS}});` and use `SEARCH_RADIUS` directly inside `reduce_depth` and `horizons`! (Do NOT assign an `override` to a `const`.)
  5. Update `prefilter` to write `DepthHalfWr`, `DepthQuarterWr`, `DepthEighthWr`; update `sample_depth` to read `DepthHalfRd`, `DepthQuarterRd`, `DepthEighthRd`; call `core::loft_ray(...)` (or `loft_ray(...)` — both work since `core::` is stripped by `naga_link`).
- **`stdlib/lighting/xegtao.loft`:**
  ```loft
  # SPDX-License-Identifier: MIT
  # Intel XeGTAO, Copyright (C) 2016-2021 Intel Corporation. See xegtao.wgsl.
  # Input is world unit normal and positive eye-ray distance in metres (zero = sky).
  use wgsl "xegtao.wgsl" as xe

  pub target AaaGuide: rgba16f view
  target DepthHalf: rgba16f view * 0.5
  target DepthQuarter: rgba16f view * 0.25
  target DepthEighth: rgba16f view * 0.125
  target RawHorizon: rgba16f view * 0.5
  pub target BentVisibility: rgba16f view * 0.5

  pub schedule xegtao(radius = 1.3) {
    pass depth_pyramid reads [AaaGuide] writes [DepthHalf as DepthHalfWr, DepthQuarter as DepthQuarterWr, DepthEighth as DepthEighthWr] {
      dispatch(xe::prefilter, DepthHalf, SEARCH_RADIUS: radius)
    }
    pass horizon_slices reads [FrameUniform, AaaGuide, DepthHalf as DepthHalfRd, DepthQuarter as DepthQuarterRd, DepthEighth as DepthEighthRd] writes [RawHorizon] {
      draw(xe::screen, xe::horizons, vertices: 3, cull: none, SEARCH_RADIUS: radius)
    }
    pass horizon_denoise reads [AaaGuide, RawHorizon] writes [BentVisibility] {
      draw(xe::screen, xe::denoise, vertices: 3, cull: none, SEARCH_RADIUS: radius)
    }
  }
  ```

#### Migration 2 (Hybrid In-Place, 100% Backward-Compatible): `stdlib/lighting/froxel_resolve.wgsl` (NEW) + `stdlib/lighting/froxel_fog.loft` (EDIT)
- **Why hybrid:** `inject_froxels` invokes `.loft` callbacks (`{{MEDIUM}}`, `{{SUNLIGHT}}`, `{{LAMPLIGHT}}`), so `inject_froxels` keeps `"froxel_fog.wgsl"` untouched for 100% compatibility with `realtime_aaa.loft`. Meanwhile `integrate_columns` and `fog_over_opaque` do **not** call `.loft` callbacks and previously relied on the ugly `lut: "FogRead", dest: "FroxelLut"` vs `lut: "FroxelLut", dest: "FogWrite"` dummy-binding hack!
- **`stdlib/lighting/froxel_resolve.wgsl` (NEW):**
  - `//@import "../core/frame_uniform.wgsl" as core`
  - `override FAR: f32 = 40.0;`
  - Bindings (stripped per entry by `naga::compact`!):
    ```wgsl
    @group(1) @binding(0) var FroxelCells: texture_2d<f32>;
    @group(1) @binding(1) var FroxelLutRd: texture_2d<f32>;
    @group(1) @binding(2) var AaaGuide: texture_2d<f32>;
    @group(1) @binding(3) var OpaqueLit: texture_2d<f32>;
    @group(2) @binding(0) var FroxelLutWr: texture_storage_2d<rgba16float, write>;
    ```
  - **CRITICAL WGSL FIX:** Do NOT write `const log_extent = log2(1.0 + FAR);`! Write:
    ```wgsl
    const grid = vec2i(80, 45);
    const slices = 32;
    fn log_extent() -> f32 { return log2(1.0 + FAR); }
    fn depth_face(k: i32) -> f32 { return exp2(f32(k) * log_extent() / f32(slices)) - 1.0; }
    ```
  - Entry points: `@vertex fn screen`, `@compute @workgroup_size(8, 8) fn integrate` (reads `FroxelCells`, writes `FroxelLutWr`), `@fragment fn composite` (reads `AaaGuide`, `OpaqueLit`, `FroxelLutRd`, outputs linear HDR `vec4f`).
- **`stdlib/lighting/froxel_fog.loft` (EDIT):**
  - Add `use wgsl "froxel_resolve.wgsl" as froxel` at top.
  - Keep `inject_froxels` unchanged (calling `"froxel_fog.wgsl"`).
  - Update `integrate_columns` and `fog_over_opaque`:
    ```loft
    pass integrate_columns reads [FrameUniform, FroxelCells] writes [FroxelLut as FroxelLutWr] {
      dispatch(froxel::integrate, [10, 6, 1], FAR: far)
    }
    pass fog_over_opaque reads [FrameUniform, AaaGuide, OpaqueLit, FroxelLut as FroxelLutRd] writes [ColorHdr] {
      draw(froxel::screen, froxel::composite, vertices: 3, cull: none, FAR: far)
    }
    ```

#### Bonus Standalone Module: `stdlib/lighting/gtao_v2.wgsl` (NEW) + `stdlib/lighting/gtao_v2.loft` (NEW)
- Clean zero-hole `use wgsl` + `//@import "../core/frame_uniform.wgsl" as core` + `naga::compact` version of `gtao_gi` + `gtao_blit` in one multi-entry WGSL file (`vs_gtao`, `fs_gtao`, `fs_gtao_blit`), with `override RADIUS`, `STRENGTH`, `GI_BOUNCE`, `SKY_R/G/B`, `GROUND_R/G/B`, `NEIGHBOR_WEIGHT` and `reads [FrameUniform, ColorHdr as HdrRd, Vis64 as VisRd]` / `reads [GtaoV2Hdr, Vis64 as VisRd] writes [ColorHdr]`.
- Leaves `stdlib/lighting/gtao_gi.loft` + `gtao_gi.wgsl` + `gtao_blit.wgsl` 100% untouched for legacy `aov != beauty` callers (`studio_lookdev.loft`).

**He3 Verification Gates:**
- `loft wgsl-check --forbid-holes stdlib/core/frame_uniform.wgsl stdlib/lighting/xegtao.wgsl stdlib/lighting/froxel_resolve.wgsl stdlib/lighting/gtao_v2.wgsl` exits 0.
- Any scene importing `stdlib::engines::realtime_aaa` or `stdlib::lighting::xegtao` or `stdlib::lighting::froxel_fog` passes `loft check --offline`.

---

### He4 — Serenity Cinema `fuse { |> }` + `use wgsl` Look-Dev Scene & Companion

**Goal:** Add a self-contained, Apple M4 Metal-ready Serenity Cinema fused look-dev scene (`scenes/serenity_studies/cinema_looks/cinema_fused.loft`) demonstrating the **Nocturnal Raking Hybrid × Golden Terminator** look through `use wgsl` + `fuse { ... |> ... }` with full `--no-fuse` A/B parity and `--band-rows` compatibility, plus an additive `fitted_scene_fused.loft` for full mesh Serenity renders. Leave `cinema.loft`, `fitted_scene.loft`, and `display.wgsl` completely untouched.

#### File 1: `scenes/serenity_studies/cinema_looks/serenity_fuse_stages.wgsl` (NEW)
Standalone `loft wgsl-check --forbid-holes`-clean module (`//@import "../../../stdlib/post/optics.wgsl" as opt`):
- Declares `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }` and named `override` parameters:
  - `override EXPOSURE_EV: f32 = 0.15;`
  - `override SHIP_GAMMA: f32 = 1.18;`
  - `override SHADOW_COOL: f32 = 0.42;`
  - `override HALO_GAIN: f32 = 0.28;`
  - `override HALO_THRESH: f32 = 0.85;`
  - `override DRT_CONTRAST: f32 = 1.16;`
  - `override LOOK_MIX: f32 = 0.72;`
  - `override VIGNETTE_AMT: f32 = 0.10;`
  - `override GRAIN_SEED: u32 = 2026u;`
- Bindings (`naga::compact` strips unused ones per entry):
  - `@group(3) @binding(0) var PlateOut: texture_storage_2d<rgba16float, write>;`
  - `@group(3) @binding(1) var Src: texture_2d<f32>;`
  - `@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;`
- Entry 1 (`@compute @workgroup_size(8, 8) fn gen_serenity_plate`):
  - Renders a rich, deterministic, self-contained **Nocturnal Raking Hybrid × Golden Terminator** orbital linear HDR test plate into `PlateOut` (encoding foreground ship coverage in `.a` — `1.0` on hull, `0.0` on planet/space!):
    - Deep orbital space backdrop + curved planet horizon limb with subtle O(1S) emerald airglow band + intense golden-amber terminator sunrise flare (`> 5.0` linear) on the upper-left limb + warm ISS-night city light clusters in the shadow hemisphere.
    - Sculpted dark-hull Firefly-class silhouette across center-right with raking metallic rim specular bevels (`> 6.5` linear) and a blazing molten-amber Firefly drive bulb (`vec3f(11.0, 5.2, 1.4)` core, triggering dramatic Vision3 35mm optical halation!).
- Pointwise stages (ALL **branchless**, `branches == 0`, `Det`):
  1. `fn stage_exposure(p: vec4f) -> vec4f` — linear EV exposure scaling preserving `.a` hull mask.
  2. `fn stage_ship_stage_a(p: vec4f) -> vec4f` — branchless Stage A foreground/background contrast split using `p.a` hull mask: applies pivot-anchored `SHIP_GAMMA` contrast + cool steel shadow density (`SHADOW_COOL`) on hull while preserving luminous terminator/planet limb and warm emitters above pivot.
  3. `fn stage_serenity_opendrt(p: vec4f) -> vec4f` — branchless OpenDRT v1.1 Michaelis-Menten (`DRT_CONTRAST`), returning display-linear `[0, 1]`.
  4. `fn stage_nocturnal_terminator_look(p: vec4f) -> vec4f` — branchless **Nocturnal Raking × Golden Terminator** print emulsion (blending deep velvet royal-indigo shadow floor, cool steel hull mid-shadows, blazing rose-gold/amber terminator & Firefly highlights, and photographic soft shoulder at `0.78`, mixed by `LOOK_MIX`).
  5. `fn stage_serenity_finish(p: vec4f, ctx: PixelCtx) -> vec4f` — elliptical optical vignette (`VIGNETTE_AMT`) + post-print sRGB TPDF dither (`opt::optics_tpdf_dither(vec2f(ctx.coord) + vec2f(0.5), GRAIN_SEED)`) + `opt::optics_srgb_decode` back to linear Swapchain (`alpha = 1.0`).
- Opaque `@compute @workgroup_size(8, 8) fn stage_vision3_halation`:
  - 5×5 radial exponential PSF Vision3 optical halation (`opt::optics_halation_energy(raw, HALO_THRESH, 16.0)` + `opt::optics_halation_tint(energy, HALO_GAIN, 0.24, 0.03)`), storing `vec4f(halo, 0.0)` to `Dst`.

#### File 2: `scenes/serenity_studies/cinema_looks/cinema_fused.loft` (NEW)
```loft
# SPDX-License-Identifier: Apache-2.0
# Serenity Cinema — Nocturnal Raking Hybrid x Golden Terminator Fused DI Look-Dev Scene.
# Demonstrates Wave 3 `use wgsl` + `fuse { ... |> ... }` (0 template holes, 0 LOC in crates/):
#   - Fused:     4 passes (1 plate + 1 fused head compute + 1 Vision3 halation barrier + 1 fused 4-stage Swapchain fragment)
#   - --no-fuse: 8 passes (bit-equivalent A/B comparison on Apple M4 Metal; supports --band-rows).
use wgsl "serenity_fuse_stages.wgsl" as ser override {
  EXPOSURE_EV: 0.15,
  SHIP_GAMMA: 1.18,
  HALO_GAIN: 0.28,
  DRT_CONTRAST: 1.16,
  LOOK_MIX: 0.72,
  VIGNETTE_AMT: 0.10,
}

target SerenityHdr: rgba16f view

schedule Main {
  pass render_serenity_plate reads [FrameUniform] writes [SerenityHdr as PlateOut] {
    dispatch(ser::gen_serenity_plate, SerenityHdr)
  }

  fuse {
    let base = SerenityHdr
      |> ser::stage_exposure
      |> ser::stage_ship_stage_a
    let halo = base |> ser::stage_vision3_halation
    Swapchain = (base + halo)
      |> ser::stage_serenity_opendrt
      |> ser::stage_nocturnal_terminator_look
      |> ser::stage_serenity_finish
  }
}
```
- **Cost budget check on 4-node tail cluster** `(base + halo) |> stage_serenity_opendrt |> stage_nocturnal_terminator_look |> stage_serenity_finish`:
  - `CombineAdd` (1 ALU, 4 live) + `stage_serenity_opendrt` (~24 ALU, 3 trans, ~13 live) + `stage_nocturnal_terminator_look` (~28 ALU, 1 trans, ~10 live) + `stage_serenity_finish` (~24 ALU, 2 trans, ~10 live) = **~77 ALU <= 128, 6 trans <= 24, ~37 live <= 48, 0 branches <= 2** -> guaranteed 1-pass fusion!

#### File 3: `scenes/serenity_studies/cinema_looks/fitted_scene_fused.loft` (NEW)
Additive companion to `fitted_scene.loft` exporting `pub schedule print_scene_fused(plate_a, plate_b)` that runs `forward_film(plate_a, plate_b, SceneDepth, Lens, Developed)` followed by a `fuse { ... |> ... }` block (`Developed |> ser::stage_vision3_halation`, `Swapchain = (Developed + halo) |> ser::stage_nocturnal_terminator_look |> ser::stage_serenity_finish`) for full-mesh Serenity look-dev renders without touching `fitted_scene.loft`.

**He4 Verification Gates:**
- `loft wgsl-check --forbid-holes scenes/serenity_studies/cinema_looks/serenity_fuse_stages.wgsl` exits 0.
- `loft check --json scenes/serenity_studies/cinema_looks/cinema_fused.loft` reports **4** passes; `--no-fuse` reports **8** passes.
- `loft render` fused vs `--no-fuse` matches within `<= 1` RGBA u8 ULP.

---

### He5 — Metal GPU A/B Benchmark & Pixel-Parity Suite

**Goal:** Deliver an end-to-end `stdlib/post/pipeline_fused.loft` smoke scene (`scenes/smoke_fuse_post.loft`), a standalone `loft test-gpu` compute invariant & FP32-vs-FP16 fusion parity shader (`tests/gpu_fuse_parity.wgsl`), and a turnkey Python A/B benchmark & pixel-parity harness (`tools/loft-verify/bench_fuse_ab.py`).

#### File 1: `scenes/smoke_fuse_post.loft` (NEW)
```loft
# SPDX-License-Identifier: Apache-2.0
# End-to-end verification scene exercising `stdlib::post::pipeline_fused::post_pipeline_fused`
# (cross-module `use wgsl` + schedule parameter substitution into `fuse { ... |> ... }`).
# Fused: 4 passes (gen_beauty + fused head compute + halation barrier + fused Swapchain fragment).
# --no-fuse: 8 passes, pixel-equivalent output.
use wgsl "smoke_fuse_dag_stages.wgsl" as gen
use stdlib::post::pipeline_fused::{post_pipeline_fused}

target Beauty: rgba16f view

schedule Main {
  pass render_beauty reads [FrameUniform] writes [Beauty as BeautyOut] {
    dispatch(gen::gen_beauty, Beauty)
  }
  post_pipeline_fused(
    Beauty,
    exposure_ev: 0.25,
    grade_gamma: 1.14,
    halo_gain: 0.30,
    contrast: 1.15,
    lut_mix: 0.65,
    vignette: 0.12,
  )
}
```

#### File 2: `tests/gpu_fuse_parity.wgsl` (NEW)
- **CRITICAL:** Must be **100% self-contained standalone WGSL** (zero `//@import`, zero template holes) following `tests/gpu_post_parity.wgsl`'s exact Seam C ABI (`@group(0) @binding(0) var<storage, read> test_in: array<f32>;`, `@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;`, `test_out[0] == 0.0` pass, `test_out[1]` max residual).
- Include 4 `@compute @workgroup_size(1)` test entry points prefixed with `test_`:
  1. `test_fuse_di_chain_fp16_parity`: Evaluates the 5-stage DI chain (`exposure -> grade_linear -> opendrt -> print_2383 -> finish_swapchain`) across 16 synthetic HDR color ramps (black, shadow, 0.18 gray, mid, specular `8.5`, pure R/G/B, near-zero) in **fused FP32 register SSA** vs **unfused RGBA16F-quantized intermediate writes** (`unpack2x16float(pack2x16float(...))` between every stage), asserting all outputs are finite, in `[0, 1]`, and max display difference `< 2.0 / 255.0`.
  2. `test_fuse_opendrt_branchless_parity`: Verifies branchless `stage_opendrt` matches reference `optics_opendrt` to `< 1e-6` across zero, sub-normal, 0.18 mid-gray, and HDR peak `100.0`, with zero NaN/Inf.
  3. `test_fuse_agx_dune_monotonicity`: Verifies `stage_agx_punchy |> stage_print_dune` is strictly finite, bounded `[0, 1]`, and luminance-monotonic across `[0.0, 0.01, 0.18, 1.0, 4.0, 16.0]`.
  4. `test_fuse_combine_add_alpha_invariant`: Verifies `(base + halo)` followed by `stage_finish_swapchain` always yields `alpha == 1.0` and preserves black floor (`vec3f(0.0)` input -> `< 1.0 / 255.0` dithered output).

#### File 3: `tools/loft-verify/bench_fuse_ab.py` (NEW)
- Executable Python 3 script (zero external pip dependencies — include a minimal stdlib `zlib`+`struct` 8-bit RGBA/RGB PNG decoder with automatic Pillow fallback so it works in any `uv`/system Python 3!).
- CLI flags:
  - `--loft BIN` (default `target/lab/loft`)
  - `--scenes ...` (default `scenes/smoke_fuse_dag.loft`, `scenes/smoke_fuse_post.loft`, `scenes/serenity_studies/cinema_looks/cinema_fused.loft`)
  - `--size WxH` (default `1280x720`)
  - `--frames N` (default `60`), `--warmup N` (default `20`)
  - `--max-pixel-diff N` (default `2`, u8 channel abs diff)
  - `--out-json PATH` (optional structured JSON report)
  - `--check-only` (skip GPU `render`/`profile`, run only `check --json` pass-count A/B for offline CI)
- For each scene:
  1. Runs `loft check --json --offline SCENE` and `loft check --json --offline --no-fuse SCENE`; parses `l0_static.passes` count and asserts `fused_passes < no_fuse_passes`.
  2. Unless `--check-only`:
     - Runs `loft render SCENE --size WxH --out <tmp>_fused.png` and `loft render --no-fuse SCENE --size WxH --out <tmp>_nofuse.png`; computes `max_abs_diff`, `mean_abs_diff`, and `pct_exact_match`; fails with non-zero exit if `max_abs_diff > max_pixel_diff`.
     - Runs `loft profile SCENE --size WxH --frames N --warmup W --json <tmp>_fused.json` and `loft profile --no-fuse ...`; extracts `adapter`, `contended`, `p50_ms`, `p95_ms`, `pass_count`, and speedup factor (`nofuse_p50 / fused_p50`).
  3. Prints a clean Markdown comparison table + writes JSON summary if `--out-json` is set.

**He5 Verification Gates:**
- `python3 -m py_compile tools/loft-verify/bench_fuse_ab.py` exits 0.
- `loft wgsl-check --forbid-holes tests/gpu_fuse_parity.wgsl` exits 0.
- `loft test-gpu tests/gpu_fuse_parity.wgsl --json` passes 4/4 tests on Apple M4 Metal.
- `tools/gpu_lock.sh python3 tools/loft-verify/bench_fuse_ab.py --loft target/lab/loft` exits 0 with `fused_passes < no_fuse_passes` and `max_abs_diff <= 1` on all 3 scenes.

---

### He6 — `naga_fuse` / `frame_pass` Hardening & Stdlib Fusion Integration Tests

**Audit Conclusion:** Auditing `crates/loft-passes/src/frame_pass.rs` and `crates/loft-passes/src/naga_fuse.rs` uncovered **two real, small blockers** that prevent table-backed `stdlib/post/` stages (like `Lut3dGrade` / `PostPipelineBuf` / Serenity `Lens`) from fusing smoothly:
1. **`FusePass` (`frame_pass.rs` L726–764, L797–810)** currently ignores `_compute: &AuthoredCompute` in `lower_all` and rejects any non-stock `var<storage, read>` global (`bind_stock_global` returns `E520: unknown resource`), even though `naga_fuse::verify_pointwise_stage` and `bundle.rs` ALREADY support read-only storage buffers!
2. **`FuseCostBudget::default()` (`naga_fuse.rs` L22)** caps `max_alu_ops: 128, max_live_f32_est: 48, max_divergent_branches: 2`, which causes multi-stage DI chains with uniform `if`/`switch` (like `optics_opendrt` + `lut3d_stock_eval` + `cinema_apply_print_look`) to split prematurely.

#### Edit 1: `crates/loft-passes/src/naga_fuse.rs` (~4 LOC)
Raise `FuseCostBudget::default()` while keeping hardware binding limits strict:
```rust
impl Default for FuseCostBudget {
    fn default() -> Self {
        Self {
            max_alu_ops: 256,
            max_transcendentals: 32,
            max_live_f32_est: 96,
            max_sampled_reads: 8,
            max_storage_buffers: 6,
            max_storage_textures: 4,
            max_divergent_branches: 8,
        }
    }
}
```
> All existing tests in `crates/loft-passes/tests/naga_fuse.rs` pass explicit small overrides (e.g. `max_alu_ops: 2`), so zero existing tests are affected.

#### Edit 2: `crates/loft-passes/src/frame_pass.rs` (~35 LOC)
1. Add a 6-line helper to strip `naga_link`'s multi-module `m<digits>__` mangling prefix when matching `compute.tables`:
   ```rust
   fn strip_fuse_module_prefix(name: &str) -> &str {
       if let Some(rest) = name.strip_prefix('m')
           && let Some((digits, tail)) = rest.split_once("__")
           && !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit())
       {
           return tail;
       }
       name
   }
   ```
2. In `FuseBuilder::load_wgsl_module` (after `link_wgsl_from_graph`): record read-only `compute.tables` globals referenced by loaded fuse modules into `self.external_reads` (only if `self.compute.tables.contains_key(name)` and `gv.space == naga::AddressSpace::Storage { access: naga::StorageAccess::LOAD }`) — wait: ONLY record globals that are **actually used** by the stages in `self.nodes` (or validate after `fuse_dag` compacts the module!), so dead `Lut3dGrade` globals stripped by `naga::compact` do NOT spuriously trigger `Lut3dGrade read before it was written`!
   - **Exact safe pattern:** Do **NOT** add dead globals in `load_wgsl_module`. Instead:
     - In `FusePass::lower_all` (rename `_compute` to `compute`): in BOTH `FuseEmitItem::Group` (L755–764) and `FuseEmitItem::Opaque` (L797–809), when encountering a non-group-0 global `gv` that is not `loft_fuse_in_*` / `loft_fuse_out`:
       ```rust
       let base = strip_fuse_module_prefix(gname);
       if let Some(&tid) = compute.tables.get(base) {
           let stride = compute.bundle.tables[tid.0 as usize].stride_bytes;
           let writes = resource_access(&group.linked.module, gname, base, Resource::Table(stride), gv.space, &group.linked.module.types[gv.ty].inner)
               .map_err(|msg| Diag::new(Code::E520, self.decl.label.span, msg, "align the WGSL struct layout (std430) with the Loft table row"))?;
           if writes {
               return fail(Code::E520, self.decl.label.span, format!("fuse pass `{}` cannot write storage table `{base}`", self.decl.label.name), "bind storage tables as `var<storage, read>` inside `fuse`");
           }
           named_bindings.push((rb.group, rb.binding, base.to_owned()));
       } else {
           self.bind_stock_global(gname, rb, &mut bindings)?;
       }
       ```
     - Apply the exact same check in `FuseEmitItem::Opaque` using `&linked.module` and `node.call_site`.
   - Why this is 100% sound: `naga::compact` has ALREADY removed all dead globals (so `stage_lut3d_table`'s `Lut3dGrade` is only bound when `stage_lut3d_table` is actually called!), `resource_access` enforces exact std430 stride verification, writable storage buffers remain forbidden inside `fuse`, and `bundle.rs` L254 automatically provisions every table in `named_bindings`!

#### New Test File: `crates/loft-passes/tests/fuse_stdlib_pipeline.rs` (NEW)
Add comprehensive integration tests (using `loft_passes::{compile, bundle, naga_fuse::with_no_fuse, naga_link::check_wgsl_file, source::Graph}`, `loft_ir::GpuFeatures`, zero GPU device required so they run offline in `cargo test -p loft-passes`):
1. `smoke_fuse_dag_lowers_fused_vs_no_fuse` — compiles `scenes/smoke_fuse_dag.loft` with `with_no_fuse(false)` (4 passes) vs `with_no_fuse(true)` (7 passes) and asserts `bundle::lower` succeeds for both.
2. `stdlib_post_pipeline_fused_lowers_and_reduces_passes` — compiles `scenes/smoke_fuse_post.loft`, asserts fused pass count == 4 vs `--no-fuse` == 8, and `bundle::lower` succeeds.
3. `serenity_cinema_fused_lowers_and_reduces_passes` — compiles `scenes/serenity_studies/cinema_looks/cinema_fused.loft`, asserts fused pass count == 4 vs `--no-fuse` == 8, and `bundle::lower` succeeds.
4. `stdlib_engines_fused_schedules_lower_cleanly` — compiles in-memory scenes via `Graph::text` importing `stdlib::engines::film_readout_fused::{sensor_preview_fused, sensor_develop_fused}` and `stdlib::engines::forward_film_fused::{forward_film_fused}`, asserting fused pass counts < `--no-fuse` pass counts and `bundle::lower` succeeds.
5. `fuse_stage_reads_readonly_storage_table_lut3d` — compiles an in-memory scene via `Graph::text` declaring `table(Lut3dGrade, row: LutRow, capacity: 35937)` and fusing `Beauty |> grade::stage_exposure |> lut::stage_lut3d_table |> drt::stage_finish_swapchain`, asserting **1 fused Swapchain pass** with `"Lut3dGrade"` in `named_bindings` vs **3 passes** under `with_no_fuse(true)`, and `bundle::lower` succeeds.
6. `all_v2_1_standalone_wgsl_pass_wgsl_check_forbid_holes` — calls `check_wgsl_file(path, GpuFeatures::empty(), true)` on all new/migrated standalone WGSL modules from He1–He5 and asserts `report.ok == true` for every single one!

---

## 3. Single Integration Verification Checklist (Post-Merge of He1–He6)

Run once after merging all 6 Helium lanes into `feat/loft-v2-integrate`:

```bash
# 1. Static WGSL zero-hole validation across all new/migrated modules
target/lab/loft wgsl-check --forbid-holes \
  stdlib/core/frame_uniform.wgsl \
  stdlib/post/stages_grade.wgsl \
  stdlib/post/stages_halation.wgsl \
  stdlib/post/stages_lut3d.wgsl \
  stdlib/post/stages_drt.wgsl \
  stdlib/engines/film_readout_stages.wgsl \
  stdlib/engines/forward_film_stages.wgsl \
  stdlib/lighting/xegtao.wgsl \
  stdlib/lighting/froxel_resolve.wgsl \
  stdlib/lighting/gtao_v2.wgsl \
  scenes/serenity_studies/cinema_looks/serenity_fuse_stages.wgsl \
  tests/gpu_fuse_parity.wgsl

# 2. Focused Rust integration test pass (compiles He6 + validates He1-He5 offline)
CARGO_BUILD_JOBS=2 tools/dev.sh test loft-passes --test fuse_stdlib_pipeline --test naga_fuse

# 3. Real Apple M4 Metal GPU parity & A/B benchmark (serialized under gpu_lock.sh)
tools/gpu_lock.sh target/lab/loft test-gpu tests/gpu_fuse_parity.wgsl --json
tools/gpu_lock.sh python3 tools/loft-verify/bench_fuse_ab.py --loft target/lab/loft --size 1280x720 --frames 60 --warmup 20
```
