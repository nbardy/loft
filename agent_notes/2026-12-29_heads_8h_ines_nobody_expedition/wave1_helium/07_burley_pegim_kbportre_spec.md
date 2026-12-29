# Helium-H07 — Single-Pass `√A` Burley SSS, `PEGIM=1.6` Dual-Normal GGX & `kbPortre` / 3D Skin LUT Port Specification

> **Date:** 2026-12-29  
> **Role:** Helium-H07 (READ-ONLY on code; specification & port checklist for `stdlib/` — `0 LOC` in `crates/`)  
> **Primary Sources:**
> - [`01_distillation_and_skin_synthesis.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/01_distillation_and_skin_synthesis.md)
> - [`02_renderer_antiwax_lighting_and_cells.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/02_renderer_antiwax_lighting_and_cells.md)
> - [`05_astra_ultra_architecture_and_gap_audit.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/05_astra_ultra_architecture_and_gap_audit.md)
> - [`07_nobody_complete_technique_catalog.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/07_nobody_complete_technique_catalog.md)
> - Direct read-only verification against `/tmp/ediz_nobody_repo/src/cizici/{temel,yuzey,cizim,isinim,yay,cikis}.wgsl`, `renk.ts`, `src/hucre/kubbe.wgsl`, Loft [`openpbr.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl), and [`tier3_voronoi_skin.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl).

---

## Executive Summary & Provenance Boundary

- **Goal:** Provide copy-paste-ready, unit-verified WGSL equations to fix the three stacked anti-wax failures in Loft's `tier_pyramid_v1` skin path while preserving `stdlib/materials/openpbr.wgsl`'s superior energy-conserving substrate, BioSkin+bilirubin optics, and smooth-windowed 3D Voronoi stencil.
- **License:** Any code/tables adapted from `EddizEge/nobody` must retain MIT attribution (`LICENSE` / `THIRD_PARTY_NOTICES.md`).
- **Strictly excluded 1-actor hacks:** Do **not** port `saten90`, `SAKC`, `alinYer`/`alinIsik`, `delikR`, `biyikKay`, `terBoyun`, `KBSK`/`KBKI`/`kbUcIsik`, `kbKulakOnu`, `YAS_KAT`, or any single-man UV-mm coordinate blobs.

---

## 1. Single-Pass 7-Band `√A`-Split Burley SSS (Zero Diffuse Wrap)

### 1.1 Exact Defect Being Replaced
- In [`tier3_voronoi_skin.wgsl`](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl#L165-L218):
  - `radius = (3.5, 1.2, 0.45) mm` implies Burley `d = R/6 = (0.5833, 0.200, 0.075) mm` — **`1.62×` too wide in R** and **`1.56×` too wide in G** vs. Nobody's `(0.36, 0.128, 0.096) mm`.
  - It applies `t3_skin_wrap(nl, 3.50)` (`w = 0.412`, smearing red light `24°+` past the terminator) **and** `tier_pyramid_compare.wgsl` then runs a screen-space 3-ring Burley gather over already-pigmented, already-transmitted, already-vellus-lit pixels.
- **Invariant:** Diffuse body irradiance is scattered **exactly once**, using **zero Lambert wrap**, **excluding** transmission, specular, and vellus, and **splitting albedo symmetrically as `√A` on entry and `√A` on exit** so thin pigmented features (pores, freckles, beard roots, eyebrows) stay razor sharp.

### 1.2 Diffusion Length `d(B)` (Units: mm; multiply by `1e-3` for `OpenPbrParams.subsurface_radius_m`)

```wgsl
// Source: src/cizici/temel.wgsl:44 (exact)
// B = dermal blood volume fraction; nominal reference B_ref = 0.02 (2%).
// Returns Burley diffusion length d in mm for RGB channels.
fn sss_burley_d_mm(blood_frac: f32) -> vec3f {
    let k = clamp(blood_frac, 0.004, 0.15) / 0.02;
    return vec3f(0.36, 0.128, 0.096) * pow(vec3f(k), vec3f(-0.13, -0.37, -0.27));
}
// OpenPBR contract bridge (metres):
//   p.subsurface_radius_m = sss_burley_d_mm(blood_frac) * 1e-3 * region_scatter_mult;
```

### 1.3 Exact 7-Band Gaussian Basis (`σ = [0, 0.12, 0.25, 0.5, 1.0, 2.0, 4.0] mm`)

Continuous normalized Burley area density (already in [`openpbr.wgsl:455`](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L455-L459)):
$$R(r; d) = \frac{e^{-r/d} + e^{-r/(3d)}}{8\pi d r}, \qquad \mathbb{E}[r^2] = 14 d^2$$

7-band Gaussian table and log-`d` interpolation (source: `src/cizici/yuzey.wgsl:5-10`, exact):

```wgsl
// σ_i (mm): a.x=0.0, a.y=0.12, a.z=0.25 (per-pixel filtered-normal),
//           a.w=0.5, b.x=1.0,  b.y=2.0,  b.z=4.0  (UV separable Gaussian pyramid).
const SSS_WD = array<f32, 7>(0.07, 0.10, 0.14, 0.20, 0.28, 0.36, 0.44);
const SSS_WA = array<vec4f, 7>(
    vec4f(0.248, 0.580, 0.055, 0.117),
    vec4f(0.179, 0.484, 0.114, 0.223),
    vec4f(0.129, 0.393, 0.122, 0.323),
    vec4f(0.091, 0.293, 0.138, 0.326),
    vec4f(0.065, 0.215, 0.134, 0.296),
    vec4f(0.051, 0.169, 0.117, 0.275),
    vec4f(0.041, 0.140, 0.100, 0.255)
);
const SSS_WB = array<vec3f, 7>(
    vec3f(0.000, 0.000, 0.000),
    vec3f(0.000, 0.000, 0.000),
    vec3f(0.027, 0.007, 0.000),
    vec3f(0.138, 0.015, 0.000),
    vec3f(0.226, 0.064, 0.000),
    vec3f(0.249, 0.139, 0.001),
    vec3f(0.250, 0.198, 0.015)
);

struct SssWeights { a: vec4f, b: vec3f }

fn sss_burley_weights(d_mm: f32) -> SssWeights {
    var i = 0;
    for (var k = 1; k < 6; k++) {
        if (d_mm > SSS_WD[k]) { i = k; }
    }
    let t = clamp(log(d_mm / SSS_WD[i]) / log(SSS_WD[i + 1] / SSS_WD[i]), 0.0, 1.0);
    let a = mix(SSS_WA[i], SSS_WA[i + 1], t);
    let b = mix(SSS_WB[i], SSS_WB[i + 1], t);
    let s = dot(a, vec4f(1.0)) + dot(b, vec3f(1.0));
    return SssWeights(a / s, b / s);
}
```

**Verified second-moment check at nominal red `d_R = 0.36 mm`:**
- Normalized weights: `(0.051, 0.169, 0.117, 0.275, 0.249, 0.139, 0.001) / 1.001`.
- Discrete `2 Σ w_i σ_i² = 1.7972 mm²` vs. continuous `14 d² = 1.8144 mm²` (`< 1%` error).
- Compare old Tier ring moment `2.9874 mm²` vs. its own continuous `4.7639 mm²`.

### 1.4 UV-Space Pre-Scatter Entry, Incremental Separable Pyramid & `√A` Exit Combine

**Pass 1 — Entry irradiance (`isinim.wgsl`, NO cavity AO, NO transmission, NO vellus):**
```wgsl
// Input: E_total = E_bounce * hair_ambient_transmittance + Σ_l (L_l * E_rect(l, P, N) * V_l * hair_dir_transmittance_l)
// A_eff = skin_albedo * hair_root_darkening
let sqrt_A = sqrt(max(A_eff, vec3f(0.0)));
textureStore(irrad_out, id.xy, vec4f(sqrt_A * E_total, 1.0));
```
> **Note:** Pore cavity occlusion (`cavity_ao`) is applied **only on exit** (so pores stay crisp dark micro-pits instead of smearing across `4 mm`!).

**Pass 2 — 4-level separable 7-tap Gaussian pyramid (`yay.wgsl`, metric-scaled, validity-normalized):**
- Because variances add, chain **incremental** Gaussian widths:
  - Level 0 (`yay05`, target `0.5 mm`, full chart e.g. `1024²` or area-packed `768²`): `σ_inc = 0.500000 mm`
  - Level 1 (`yay1`,  target `1.0 mm`, half res): `σ_inc = sqrt(1² - 0.5²) = sqrt(0.75) = 0.866025 mm`
  - Level 2 (`yay2`,  target `2.0 mm`, half/quarter res): `σ_inc = sqrt(2² - 1²) = sqrt(3.0) = 1.732051 mm`
  - Level 3 (`yay4`,  target `4.0 mm`, quarter res): `σ_inc = sqrt(4² - 2²) = sqrt(12.0) = 3.464102 mm`
```wgsl
// Source: src/cizici/yay.wgsl:1-7 (exact)
// dP_duv = |∂P/∂u| (axis=0) or |∂P/∂v| (axis=1) in m per UV unit.
const SSS_G7 = array<f32, 4>(0.39894, 0.24197, 0.05399, 0.00443);
let step_uv = (sigma_inc_mm * 1e-3) / max(dP_duv, 1e-3);
let delta = select(vec2f(step_uv, 0.0), vec2f(0.0, step_uv), axis == 1);
var acc = SSS_G7[0] * textureSampleLevel(src, samp, uv, 0.0);
for (var i = 1; i < 4; i++) {
    let k = f32(i) * delta;
    acc += SSS_G7[i] * (textureSampleLevel(src, samp, uv + k, 0.0)
                      + textureSampleLevel(src, samp, uv - k, 0.0));
}
textureStore(dst, id.xy, vec4f(acc.rgb / max(acc.a, 1e-4), select(0.0, 1.0, acc.a > 0.02)));
```
- **Seam-padding map (`dikis.ts`):** Precompute `rg32float` `pay` remapping out-of-island texels to opposite seam UV (`-1` inside, `-2` empty) so diffusion crosses UV cuts seamlessly without bleeding across disconnected lips/eyelids.
- **High-shear metric upgrade (from Audit 05 §2.4):** Per-axis `σ / |∂P/∂u|` cannot fix shear; push/pull physical kernel covariance via `G = Jᵀ J` where UV anisotropy exceeds `1.3×` (central forehead median is already `1.346` / `1.288` on Tier 1 meshes!).

**Pass 3 — Exit radiance feed for next-frame GI (`cikis.wgsl`):**
```wgsl
// Feed √A * yay1 + π * G_transmitted into next frame's multi-bounce GI map (sekme/topla).
let H = textureSampleLevel(yay1, samp, uv, 0.0);
textureStore(exit_out, id.xy, vec4f(sqrt_A * H.rgb / max(H.a, 1e-3) + PI * transmitted_rgb, H.a));
```

**Pass 4 — Final per-pixel combine (`yuzey.wgsl:134-176`, Sigg & Hadwiger 4-tap bicubic for `0.5 mm`):**
```wgsl
// Sigg & Hadwiger 4-tap bicubic B-spline (GPU Gems 2 §20) for yay05 (sharpest UV band).
fn sample_bicubic_arr(t: texture_2d_array<f32>, layer: i32, uv: vec2f, s: sampler) -> vec3f {
    let n = vec2f(textureDimensions(t));
    let x = uv * n - 0.5;
    let i = floor(x);
    let f = x - i;
    let g = 1.0 - f;
    let w0 = g * g * g / 6.0;
    let w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
    let w3 = f * f * f / 6.0;
    let w2 = 1.0 - w0 - w1 - w3;
    let p = w0 + w1;
    let q = w2 + w3;
    let a = (i - 0.5 + w1 / p) / n;
    let b = (i + 1.5 + w3 / q) / n;
    let v = p.y * (p.x * textureSampleLevel(t, s, a, layer, 0.0)
                 + q.x * textureSampleLevel(t, s, vec2f(b.x, a.y), layer, 0.0))
          + q.y * (p.x * textureSampleLevel(t, s, vec2f(a.x, b.y), layer, 0.0)
                 + q.x * textureSampleLevel(t, s, b, layer, 0.0));
    return v.rgb / max(v.a, 1e-3);
}

// Per-pixel 3 local bands (ZERO diffuse wrap — filtered normals ONLY):
//   n0 = full micro normal
//   n2 = 0.45 mm pre-filtered broad relief normal (blended to n0 over fp ∈ [0.17, 0.24] mm)
//   E1 ≈ E(mix(n0, n2, 0.6)) / |mix(n0, n2, 0.6)|  (linear-irradiance shortcut)
//   Also add indirect ambient E_bounce * hair_ambient_transmittance * (w0 + w1 + w2).
let d_mm = sss_burley_d_mm(blood_frac) * scatter_mult;
let wr = sss_burley_weights(d_mm.x);
let wg = sss_burley_weights(d_mm.y);
let wb = sss_burley_weights(d_mm.z);
let w0 = vec3f(wr.a.x, wg.a.x, wb.a.x);
let w1 = vec3f(wr.a.y, wg.a.y, wb.a.y);
let w2 = vec3f(wr.a.z, wg.a.z, wb.a.z);
let w3 = vec3f(wr.a.w, wg.a.w, wb.a.w);
let w4 = vec3f(wr.b.x, wg.b.x, wb.b.x);
let w5 = vec3f(wr.b.y, wg.b.y, wb.b.y);
let w6 = vec3f(wr.b.z, wg.b.z, wb.b.z);

let E_local = w0 * E0 + w1 * E1 + w2 * E2 + (w0 + w1 + w2) * E_ambient;
let E_broad = w3 * sample_bicubic_arr(uv_arr, layer_05, uv, samp)
            + w4 * (y1.rgb / max(y1.a, 1e-3))
            + w5 * (y2.rgb / max(y2.a, 1e-3))
            + w6 * (y4.rgb / max(y4.a, 1e-3));

// Final diffuse — transmission, specular, and vellus stay STRICTLY OUTSIDE E_local/E_broad!
// (1 - alb_spec) = OpenPBR's s.diffuse_scale * s.coat_pass * s.sheen_pass (NOT a static constant).
let L_diff_body = energy_pass * cavity_ao * (sqrt_A * E_local / PI + sqrt_A * E_broad / PI);
// Add separately:
let L_diff = L_diff_body + energy_pass * cavity_ao * L_transmission + L_vellus;
```
> **Constant-field check:** Notice `isinim` stores `√A * E`, `yay` convolves linearly, and `yuzey` multiplies by `√A` again (`kA * (ince + ...) + genis`). For uniform `A` and uniform `E`, `√A * (Σw_i √A E) = A * E` because `Σw_i = 1`! So constant-field gain error is `0%` (`±1%` gate in Audit 05 §4.6). Also keep `G` (transmitted ear/ala/lip glow), specular, and vellus **outside** the `yay` pyramid so pores, freckles, catchlights, and peach fuzz never blur!

*(Note: when porting into `openpbr.wgsl`, preserve `openpbr_eval_local` for same-point reflection/transmission/sheen and replace `op_subsurface_integral` with the 7-band `√A`-split result above — no double-counting of diffuse substrate!)*

---

## 2. Separate-Normal Dual-Lobe GGX (`PEGIM = 1.6`) + Tokuyoshi–Kaplanyan Curvature Folding

### 2.1 Exact Defect Being Replaced
- `tier3_voronoi_skin.wgsl:126,141-142` plugged `sharp ∈ [0.22, 0.36]` into `a2 = r*r*r*r + 0.0036`, producing effective GGX `α = 0.048..0.130` — **`2.5×–4.5×` too mirror-sharp** vs. Nobody's direct `α_narrow ∈ [0.20, 0.34]` (`r_perceptual = √α ∈ [0.447, 0.583]`) and `α_broad ∈ [0.40, 0.54]` (`r_perceptual ∈ [0.632, 0.735]`).
- `tier3_voronoi_skin.wgsl:198` used a static `coat = 1.0 - 0.028 * (0.8 + 0.4 * oil)` instead of directional Fresnel energy conservation `(1 - alb)`.
- Zero Tokuyoshi–Kaplanyan mesh normal-derivative folding (`dn² + dm²`) in `tier3`.

### 2.2 Regional Baseline Roughness (Direct `α` vs. OpenPBR Perceptual `r = √α`)

| Region (`src/cizici/renk.ts:57-64`) | `α_narrow` | `r_narrow = √α` | `α_broad` | `r_broad = √α` | `pay` (narrow share) | `F0_mul` |
|---|---:|---:|---:|---:|---:|---:|
| Forehead (`alin`) | `0.22` | `0.469` | `0.42` | `0.648` | `0.35` | `1.15` |
| Nose tip (`burunucu`) | `0.20` | `0.447` | `0.40` | `0.632` | `0.40` | `1.20` |
| Cheek (`yanak`) | `0.32` | `0.566` | `0.52` | `0.721` | `0.20` | `0.90` |
| Chin (`cene`) | `0.28` | `0.529` | `0.48` | `0.693` | `0.25` | `0.95` |
| Neck (`boyun`) | `0.34` | `0.583` | `0.54` | `0.735` | `0.15` | `0.80` |
| Ear (`kulak`) | `0.32` | `0.566` | `0.52` | `0.721` | `0.20` | `0.90` |
| Lip (`dudak`) | `0.24` | `0.490` | `0.50` | `0.707` | `0.30` | `1.10` |

### 2.3 Exact Dual-Lobe & Dual-Normal Equations (`src/cizici/yuzey.wgsl:21-30, 107-128, 178, 195`)

> **Source fidelity note:** In Nobody's pure age-58 mode (`ortu == false`), both lobes share `nP`. Separate broad normal `nG` activates when `ortu == true` (ages 8/24/90) to prevent "wet plastic" shattered temple sheen. In Loft `stdlib/`, make separate `nG` a **parameterized material option** mapped cleanly onto `openpbr.wgsl`'s existing `coat_normal`!

```wgsl
const PEGIM: f32 = 1.6;    // Fine micro-slope boost on narrow oil lobe
const FILMK: f32 = 1.15;   // Oil film fills fine relief -> softer boost
const FILMD: f32 = 0.30;   // Grazing film attenuates diffuse pass-through
const GRENK: vec3f = vec3f(1.07, 0.985, 0.92); // Specular-veil stratum corneum desat tint

// Per-age reference presets from Nobody (parametrise per character/asset in Loft!):
// order = [age_8, age_24, age_58_unused, age_90]
//   GNOR = (1.6, 0.3, 1.6, 0.0)   fine-relief gain on broad lobe
//   GDER = (1.0, 1.0, 1.0, 0.0)   deep-crease gain on broad lobe
//   GSIR = (0.0, 0.6, 0.0, 0.6)   ridge-slope attenuation on broad lobe
//   GPUR = (0.0, 0.08, 0.0, 0.0)  extra broad-lobe alpha
//   GOYU = (0.0, 0.4, 0.0, 0.8)   fraction of cavity AO ignored by broad lobe
//   DAGR = (1.0, 0.8, 1.0, 0.3)   narrow-lobe weight mult
//   GAGR = (1.0, 1.6, 1.0, 2.7)   broad-lobe weight mult  (NOTE: can exceed 1.0 -> normalize in OpenPBR!)
//   DSRT = (0.0, 0.6, 0.0, 0.8)   narrow-lobe drop on deep-crease walls
//   GREN = (0.0, 0.6, 0.0, 0.6)   desaturation strength of broad specular veil

// Grazing oil gating: turns on above ~52° half-angle, off below ~38°
fn grazing_oil_gate(V: vec3f, P: vec3f, L_pos: vec3f) -> f32 {
    return 1.0 - smoothstep(0.38, 0.62, 0.5 + 0.5 * dot(normalize(L_pos - P), V));
}

struct SkinLobes { alpha: vec2f, pay: f32, F0: f32 } // alpha = (narrow, broad) DIRECT alpha!

fn skin_base_lobes(rough_xy: vec2f, oil: f32, film: f32, spec_mul: f32, scene_oil: f32, world_y_m: f32) -> SkinLobes {
    let a = 0.92 * sqrt(rough_xy.x * rough_xy.y);
    let y = scene_oil * smoothstep(0.1, 0.9, oil); // scene_oil default = 0.5
    var a_narrow = a * (0.92 - 0.27 * y);
    var a_broad  = min(a + 0.16, 0.70);
    // Narrow share 0.15-0.40 read as waxy in blind tests -> raised to 0.34+0.30*oil -> 0.80 -> 0.95!
    let pay = mix(mix(0.34 + 0.30 * oil, 0.80, y), 0.95, film);
    var F0 = 0.028 * (0.8 + 0.4 * oil) * spec_mul;
    // Below collarbone drying (optional body preset: -12.5 cm to -15.5 cm)
    let body_dry = smoothstep(-0.125, -0.155, world_y_m);
    a_narrow = min(a_narrow + 0.10 * body_dry, 0.75);
    a_broad  = min(a_broad  + 0.10 * body_dry, 0.75);
    F0 *= 1.0 - 0.45 * body_dry;
    return SkinLobes(vec2f(a_narrow, a_broad), pay, F0);
}

// Separate normals with deep-crease relaxation (|nf| ∈ [0.08, 0.24])
fn skin_dual_normals(
    N_macro: vec3f, N_broad_base: vec3f, n0_micro: vec3f,
    film: f32, broad_fine_gain: f32, broad_deep_gain: f32
) -> array<vec3f, 2> {
    let nf = n0_micro - N_macro;
    let deep_t = smoothstep(0.08, 0.24, length(nf));
    // Narrow oil lobe: 1.6× micro-slope on pores, relaxing to 1.0× on deep creases (no white lines!)
    let n_narrow = normalize(N_macro + nf * mix(mix(PEGIM, FILMK, film), 1.0, deep_t));
    // Broad skin-sheath lobe: pores attenuated (broad_fine_gain), deep folds retained (broad_deep_gain)
    let n_broad  = normalize(N_broad_base + nf * mix(broad_fine_gain, broad_deep_gain, deep_t));
    return array<vec3f, 2>(n_narrow, n_broad);
}

// Dual-normal height-correlated GGX (Nobody ikiLob, yuzey.wgsl:28)
fn skin_ggx_cos(nl: f32, nv: f32, nh: f32, a: f32) -> f32 {
    let a2 = a * a;
    let d = nh * nh * (a2 - 1.0) + 1.0;
    let g = 0.5 / (nl * sqrt(a2 + (1.0 - a2) * nv * nv)
                 + nv * sqrt(a2 + (1.0 - a2) * nl * nl));
    return a2 / (PI * d * d) * g * nl;
}
fn skin_dual_lobe_eval(
    nD: vec3f, nvD: f32, nG: vec3f, nvG: f32,
    L: vec3f, V: vec3f, F0: f32, a: vec2f, w: vec2f
) -> vec2f {
    let h = normalize(L + V);
    let nd = dot(nD, L);
    let ng = dot(nG, L);
    var r = vec2f(0.0);
    if (nd > 0.0) { r.x = w.x * skin_ggx_cos(nd, nvD, saturate(dot(nD, h)), a.x); }
    if (ng > 0.0) { r.y = w.y * skin_ggx_cos(ng, nvG, saturate(dot(nG, h)), a.y); }
    let F = F0 + (1.0 - F0) * pow(1.0 - clamp(dot(V, h), 0.0, 1.0), 5.0);
    return F * r;
}

// Specular-veil highlight desaturation (yuzey.wgsl:178)
fn apply_specular_veil_desat(diffuse: vec3f, broad_spec: vec3f, cavity_ao: f32, desat_w: f32) -> vec3f {
    let W = vec3f(0.2126, 0.7152, 0.0722);
    let y = dot(diffuse, W);
    let s = dot(broad_spec, W) * cavity_ao;
    let r = s / (s + y + 1e-5);
    return mix(diffuse, y * GRENK, desat_w * smoothstep(0.15, 0.65, r));
}
```

### 2.4 Exact Tokuyoshi–Kaplanyan Curvature Folding + OpenPBR Mapping

From `src/cizici/cizim.wgsl:52-60` (exact):
```wgsl
// Analytic perspective-corrected barycentric normal derivatives (dn, dm)
let k_curv = min(0.18, 0.5 * (dot(dn, dn) + dot(dm, dm)));
alpha = sqrt(alpha * alpha + k_curv);
```
**CRITICAL factor-of-2 conversion when calling [`openpbr_fold_slope_variance`](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L41-L45):**
```wgsl
// openpbr_fold_slope_variance computes: sqrt(sqrt(alpha^2 + 0.5 * slope_var_trace))
// Therefore pass slope_var_trace = min(0.36, dot(dn, dn) + dot(dm, dm)) so 0.5 * trace == k_curv!
let r_narrow = openpbr_fold_slope_variance(sqrt(alpha_narrow), min(0.36, dot(dn, dn) + dot(dm, dm)));
let r_broad  = openpbr_fold_slope_variance(sqrt(alpha_broad),  min(0.36, dot(dn, dn) + dot(dm, dm)));
```
- Also fold unresolved **ear 3D grain** variance (`KMAT = 0.026`):
  `alpha² += ear * 0.026 * (1 - 0.6*ridge) + kk² * (0.25*(1 - w1) + 0.16*(1 - w2) + 0.08*(1 - w3))` (clamped `α ≤ 0.75`).
- **OpenPBR mapping (preserves exact furnace / DFG energy conservation):**
  - **Broad skin-sheath** → `OpenPbrParams` **base specular**: `roughness_x = roughness_y = r_broad`, base normal = `n_broad`.
  - **Narrow oil/sebum lobe** → `OpenPbrParams` **coat lobe**: `coat_normal = n_narrow` (already supported by `op_has_separate_coat(p)`!), `coat_roughness = r_narrow`, `coat_ior = 1.40–1.46`, `coat_weight` driven by `oil` & `grazing_oil_gate`.
  - Keep `openpbr_prepare`'s `s.diffuse_scale * s.coat_pass * s.sheen_pass` instead of static `coat`!

---

## 3. 3-Octave Portrait Micro-Breakup (`kbPortre`) & 31-Band → `64×64×4` 3D Skin LUT

### 3.1 Exact `kbPortre` Equation (`src/hucre/kubbe.wgsl:257-269`)
Why needed: At Loft's default portrait framing (`crop().w = 158 mm` ⇒ `0.3086 mm/px > 0.225 mm`), `t3_skin_footprint` **zeroes out 100% of Voronoi domes and pores**. `kbPortre` bridges `0.21–1.5+ mm/px` in 3D material space with 3 octaves (`0.46 / 1.05 / 2.3 mm`) driving height, chromophore mottle, and **specular breakup**.

```wgsl
// Constants from src/hucre/kubbe.wgsl:257 (exact)
const PDH: vec4f  = vec4f(0.026, 0.100, 0.360, 0.45); // wave heights mm: 0.46, 1.05, 2.3 mm; modulation
const PDR: vec3f  = vec3f(0.12, 0.10, 0.28);          // ln-melanin mottle per octave
const PDRK: f32   = 0.28;                             // ln-blood mottle (2.3 mm octave only)
// Generalizable per-character strengths (Nobody ref [8, 24, 58, 90]):
//   PDKAB = (0.25, 0.30, 0.0, 0.05)  relief clusters
//   PDKAN = (0.60, 0.90, 0.0, 0.0)   red mottle
//   PDMEL = (0.60, 0.60, 0.0, 0.15)  brown/melanin mottle
//   PDPAR = (0.35, 0.20, 0.0, 0.60)  specular breakup (CRITICAL anti-wax term!)

// 3-channel 3D gradient noise returning (v = 3 noises, g = ∂v.x/∂X)
struct BreakupOut { h_mm: f32, grad_3d: vec3f, d_ln_mel_blood: vec2f, spec_mul: f32 }

fn kb_portre_breakup(
    X_mm: vec3f, fp_mm: f32, dome_active: f32, skin_mask: f32,
    relief_gain: f32, kan_gain: f32, mel_gain: f32, spec_gain: f32,
    mottle_weight: f32, seed: u32
) -> BreakupOut {
    // Domain warp eliminates grid alignment
    let X = X_mm + 0.30 * sin(1.7 * X_mm.yzx + 1.9 * sin(0.9 * X_mm.zxy));
    let ten = skin_mask * mix(1.0, 0.4, dome_active); // fades down when 3D domes resolve
    let dig = ten * mix(0.75, 1.15, mottle_weight);
    let freqs = array<f32, 3>(2.3, 1.05, 0.46); // coarsest FIRST (n=0 sets oy!)
    let fades = array<f32, 3>(
        1.0,
        1.0 - smoothstep(0.75, 1.50, fp_mm),
        1.0 - smoothstep(0.30, 0.62, fp_mm)
    );
    var h = 0.0;
    var G = vec3f(0.0);
    var d_col = vec2f(0.0);
    var oy = 1.0;
    var par = 0.0;
    for (var n = 0; n < 3; n++) {
        let f = fades[n];
        if (f < 0.01) { continue; }
        let bo = freqs[n];
        let q = noise3_grad(X / bo, seed ^ (301u + u32(n))); // v in vec3f, g = ∂v.x/∂(X/bo)
        if (n == 0) {
            oy = clamp(1.0 + PDH.w * 3.0 * q.v.z, 0.25, 2.0);
            d_col.y += dig * kan_gain * PDRK * q.v.x; // blood only at 2.3 mm
        }
        // Octave height: n=0 -> 0.360, n=1 -> 0.100, n=2 -> 0.026 mm
        let h_oct = select(select(PDH.z, PDH.y, n == 1), PDH.x, n == 2);
        let H = ten * relief_gain * oy * f * h_oct;
        h += H * q.v.x;
        G += (H / bo) * q.g;
        let mel_oct = select(select(PDR.z, PDR.y, n == 1), PDR.x, n == 2);
        d_col.x += dig * mel_gain * f * mel_oct * q.v.y;
        // Specular breakup: 0.46 mm -> 2.0*q.v.z, 1.05 mm -> 1.6*(q.v.x + 0.6*q.v.z)
        if (n == 2) { par += f * 2.0 * q.v.z; }
        else if (n == 1) { par += f * 1.6 * (q.v.x + 0.6 * q.v.z); }
    }
    return BreakupOut(h, G, d_col, clamp(1.0 + ten * spec_gain * par, 0.25, 2.6));
}
```
- **Companion mip-difference sheen breakup (`kbYasPar`, `kubbe.wgsl:270`):**
  `spec_mul *= exp(pay * clamp(k * (h_tex - h_mip_2_2), -0.8, 0.32))` where `h_mip_2_2` is sampled at mip level `2.2` (`~0.9 mm` neighborhood).
- **Companion ultra-close drying (`kbYasKuru`, `kubbe.wgsl:274`):**
  For `fp ∈ [0.045, 0.13] mm`, increase roughness (`+0.25..0.30`), cut broad glare (`-0.10..0.30`), and cut oil (`-0.55`) so close-up valleys stay matte.
- **Note on compile-time hygiene:** Roll the 4-corner Perlin lookup loop (`gurkisa.wgsl` pattern) — cut Nobody's WGSL compile time by `~25%`.

### 3.2 31-Band BioSkin / Kubelka–Munk → `64×64×4` `rgba16float` 3D LUT (`128 KiB`)

**Recommended Loft design (per Audit 01 & 07):**
- **Keep Loft's superior spectral source** (`continuum_skin_baker.py` / `skin_optics.py`: BioSkin neural spectral + BioSkinRGB 80/20 + PhotochemCAD 119 bilirubin at `450.8 nm` peak, `55,000 M⁻¹cm⁻¹`, `0.000337` holdout MAE).
- **Adopt Nobody's zero-per-fragment-cost runtime LUT container:** `64 × 64 × 4` `rgba16float` 3D texture = `64 × 64 × 4 × 8 B = 131,072 B` (**exactly `128 KiB`**, eliminating the 31-wavelength loop currently running inside `tier_pyramid_compare.wgsl:252-258`!).
- **Exact 2-layer Prahl/Jacques KM reference equation** (`src/cizici/renk.ts:19-33`, 31 bands `λ = 400 + 10i nm`, `i = 0..30`, D65 + CIE 1931):

```text
S(λ)  = 2.3 * (λ / 500)^(-1.421)                       // reduced scattering (cm⁻¹)
K0(λ) = 7.84e7 * λ^(-3.255)                            // baseline dermal/epidermal absorption
Km(λ) = 6.6e10 * λ^(-3.33)                             // melanin absorption
Ke(λ) = 1.6 * (M * Km(λ) + (1 - M) * K0(λ))            // epidermis absorption (thickness 0.06 mm)
Kd(λ) = 1.6 * (B * 5.356e-4 * (O2 * HbO2(λ) + (1 - O2) * Hb(λ)) + (1 - B) * K0(λ))

f  = 1 + Kd / S,    Rs = f - sqrt(f² - 1)              // semi-infinite dermis reflectance
a  = 1 + Ke / S,    q  = sqrt(a² - 1),   x = 0.06 * q * S
p  = a * sinh(x) + q * cosh(x)
R1 = sinh(x) / p,   T1 = q / p
R  = R1 + T1² * Rs / (1 - R1 * Rs)                     // two-layer KM reflectance
R' = 0.47 * R / (1 - 0.53 * R)                         // internal reflection (IOR = 1.4)
// Integrate R' * D65 * CIE_1931 -> XYZ -> linear sRGB, normalize by white (D65=1 -> (1,1,1)).
```
*(Optional upgrade when baking from BioSkin + bilirubin: add a 4th bilirubin slice axis or pack a second `64×64×4` table for fair/jaundiced/fantasy chromophores while keeping the same `128 KiB` per-species budget.)*

**Exact WGSL runtime lookup (`src/cizici/temel.wgsl:38-46`):**
```wgsl
// Axes: mel ∈ [0.005, 0.15] (log), blood ∈ [0.001, 0.15] (log), oxy ∈ [0.30, 0.95] (linear).
// Texture format: rgba16float, dimensions (64, 64, 4) = 131,072 bytes (128 KiB).
fn sample_skin_lut(lut: texture_3d<f32>, samp: sampler, mel: f32, blood: f32, oxy: f32) -> vec3f {
    let t = vec3f(
        log(clamp(mel,   0.005, 0.15) / 0.005) / log(30.0),
        log(clamp(blood, 0.001, 0.15) / 0.001) / log(150.0),
        clamp((oxy - 0.30) / 0.65, 0.0, 1.0)
    );
    let uvw = (t * vec3f(63.0, 63.0, 3.0) + 0.5) / vec3f(64.0, 64.0, 4.0);
    return textureSampleLevel(lut, samp, uvw, 0.0).rgb;
}
```

---

## 4. Exact Port Checklist (Loft `stdlib/` — `0 LOC` in `crates/`)

| # | Target File | Action | Verification Gate |
|---:|---|---|---|
| 1 | `stdlib/materials/skin_lut.wgsl` (new) + offline baker | Bake 31-band **BioSkin+bilirubin** (and KM reference parity check) into shared `64×64×4` `rgba16float` (`128 KiB`); remove per-fragment 31-band loop from `tier_pyramid_compare.wgsl:252-258`. | Max RGB err `< 2e-5` vs. direct 31-band integration; VRAM `== 131,072 B`. |
| 2 | `stdlib/materials/skin_sss_burley.wgsl` (new) | Port `sss_burley_d_mm`, `sss_burley_weights` (`WD/WA/WB`), 7-tap metric-scaled `yay` pyramid (`σ_inc = [0.5, √0.75, √3, √12] mm`), seam-padded `pay` lookup, Sigg–Hadwiger 4-tap `sample_bicubic_arr`, and `√A` entry/exit split. **Delete `t3_skin_wrap(nl, 3.50)` and ring gather on pigmented pixels.** | Constant-field gain `1.00 ± 0.01`; red second moment `1.80 ± 0.05 mm²` (`d=0.36`); pores/freckles/vellus/specular completely unblurred; red-blue terminator tightens `~40–50%`. |
| 3 | `stdlib/materials/openpbr.wgsl` + skin preset | Add optional `skin_dual_normals` (`PEGIM=1.6`, `FILMK=1.15`, `|nf|∈[0.08,0.24]`) feeding `coat_normal` (narrow oil) and base normal (broad sheath), `grazing_oil_gate`, and `apply_specular_veil_desat` (`GRENK`). **Do NOT replace `openpbr_prepare`'s DFG energy conservation.** | White furnace passes; `L*` peak-to-median drops below waxy spike (`< +25 L*`); bright glare desaturates cleanly without orange/yellow shift. |
| 4 | `out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl` | Fix double-squared roughness (`α_narrow ∈ [0.20, 0.34]`, `α_broad ∈ [0.40, 0.54]` ⇒ `r = √α`); replace static `coat` constant with DFG pass factor; call `openpbr_fold_slope_variance(r, min(0.36, dot(dn,dn)+dot(dm,dm)))`. | 4× resolution sweep shows `< 1.5%` integrated specular drift on stationary patch; zero mirror-plastic streaks on forehead. |
| 5 | `stdlib/materials/skin_breakup.wgsl` (new) | Port `kb_portre_breakup` (`0.46 / 1.05 / 2.3 mm`), `kbYasPar` (`mip 2.2` diff), and `kbYasKuru` (`fp < 0.13 mm` drying) using loop-rolled noise (`gurkisa` style, `−25%` compile time). Keep `tier3_voronoi_skin.wgsl`'s smoother cubic stencil window! | Nonzero breakup energy across `0.05 → 0.15 → 0.35 mm/px` crops; smooth cross-scale fade with no popping or waxy smoothing at `crop().w = 158`. |
| 6 | Metric pushforward (`G = Jᵀ J`) | Replace chart-isotropic `σ / |∂P/∂u|` with metric-aware covariance `ACAᵀ` / `A⁻¹ K A⁻ᵀ` in stretched regions (`aspect > 1.3`, e.g., central forehead `1.346`, nose wing, ear). | Re-check forehead circle aspect under `400·uv` stays isotropic (`aspect ≈ 1.0`) in SSS & breakup outputs. |

> **Dependency Note:** For maximum visual gain, pair this spec with `LTC` two-zone rectangular area lights (`0.65` outer + `0.35 × 0.55²` inner core + `2×5` grazing rim quadrature) — Audit 05 §2.3B proves a point light is `6.16×` hotter at highlight center than Nobody's key softbox even with identical roughness.
