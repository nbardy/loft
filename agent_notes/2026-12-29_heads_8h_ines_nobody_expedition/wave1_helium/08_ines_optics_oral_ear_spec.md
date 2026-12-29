# 08 — Inés Dark-Skin Optics, Corneal Lid-Flagging, 33-Pt Oral Aperture, Ear Translucency & Wrinkle/Lid WGSL Port Spec

**Author:** Helium-H08 (Inés Optics, Corneal Lid-Flagging & Oral Aperture Auditor)  
**Expedition:** 8-Hour Human Heads Expedition (`wave1_helium`)  
**Primary Source (READ-ONLY audit):** [06_ines_complete_technique_study.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/06_ines_complete_technique_study.md) (active `track4.coils.1` path; **excludes** inactive `#ifdef TRACK4_V6B` code)  
**Loft Cross-References (READ-ONLY):** [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L41-L54), [r2_n03_eyes_oral_v2.wgsl](file:///Users/nicholasbardy/git/loft/out/campaign_5h_hacky_stunning/round_2/shared/eyes_oral_v2/r2_n03_eyes_oral_v2.wgsl#L277-L370)  
**Code Status:** Read-only on repo code (`0` `.rs`/`.loft`/`.wgsl` files modified; `0` GPU runs).

> [!IMPORTANT]
> **Provenance Discipline:** Every constant and equation marked **`[EXACT]`** is quoted verbatim from `06_ines_complete_technique_study.md` (which verified them directly in Inés's unminified `portrait.js`). Where the study summarizes a helper without printing every line of GLSL (e.g., the ray-crossing loop of `oralLight.ts`, exact mip-sample weights in `earLight.ts`, or exact crease anchor centers in `nasalHeight`), the WGSL below explicitly marks those lines **`[RECONSTRUCTED GLUE]`** so downstream implementers never confuse inferred glue with upstream verified constants.

---

## 0. Shared Conventions & Loft Integration Contracts

- **Units:** Head-local metric coordinates in **meters (`m`)** for vertex skinning / WGSL positions, converted to **millimeters (`mm = p_m * 1000.0`)** inside optical/anatomical formulas matching Inés's `mm` constants. (Always explicitly suffix `_m` vs `_mm`.)
- **Color Space Warning (`[EXACT]` §E4):** Inés runs Three.js `NoToneMapping` (`toneMapped: false`) where `skin_dc_4k` + `SH2` + `K=16` add in **sRGB**, while `film.ts` / micro-specular convert `srgbToLinear(col) + addLin -> linearToSrgb`. **Loft renders strictly in linear HDR -> AgX/portrait tone curve**; therefore `sideLight`'s `tanh(lum * 5.75)` and `film.ts`'s `x / (1 + 4.6 * x)` thresholds MUST be documented with their original sRGB/linear calibration domain and exposed as tunable parameters when ported into linear HDR.
- **Determinism Rule (`[EXACT]` AGENTS.md / `openpbr.wgsl:L41-L54`):** Loft's deterministic tier (`100% det: true`) forbids `dpdx`/`dpdy`/`fwidth` inside core shading paths where derivative drift occurs. Every formula below that uses `dFdx`/`dFdy`/`fwidth` in WebGL 2 is provided in two forms: (a) **exact Inés derivative form**, and (b) **deterministic Loft form** using baked/analytic variance or `openpbr_fold_slope_variance`.
- **Target Footprint:** `0 LOC` in `crates/`. All modules belong in `stdlib/` (e.g., `stdlib/skin/ines_optics.wgsl`, `stdlib/eyes/cornea_lid_flag.wgsl`, `stdlib/oral/oral_light.wgsl`, `stdlib/ear/auricle_sss.wgsl`, `stdlib/skin/fold_pair_lid_grain.wgsl`).

---

## 1. Dark-Skin Anti-Ashy Optics, Rational Soft-Clip & Dual-Mip Groove Occlusion

### 1.1 Exact Verified Constants & Equations (`06_ines_complete_technique_study.md` §C2–C7)

| Symbol / Mechanism | Source | Exact Constant / Equation | Domain / Status |
|---|---|---|---|
| **Oblique `sideLight` angle gate** | `web/tissue.ts:L45721–45732` | `dCanon = uHeadRotInv * normalize(worldPos - camPos)`, `abs(dCanon.x) in [0.48, 0.92]` | `[EXACT]` head-local unit vector |
| **`sideLight` luminance** | `web/tissue.ts:L45721–45732` | `brightness = dot(sh, vec3(0.299, 0.587, 0.114))` | `[EXACT]` Rec.601 luma on SH delta |
| **`sideLight` multiplicative gain** | `web/tissue.ts:L45721–45732` | `gain = diffuseBeforeSH * (0.392 * tanh(brightness * 5.75))` | `[EXACT]` replaces additive `col += sh` |
| **Base micro-spec defaults** | `Track4HybridRenderer.ts:L70155–70228` | `max_normal_tilt_deg = 10°`, `F0 = 0.029`, `specScale = 0.64` | `[EXACT]` linear micro-specular |
| **Studio lights (world-stationary)** | `Track4HybridRenderer.ts:L70182` | Key `[-0.35, 0.43, 0.83]` `[1.0, 0.96, 0.92] * 1.24`; Fill `[0.6, 0.18, 0.74]` `[0.89, 0.94, 1.0] * 0.54` | `[EXACT]` rotated by `uHeadRotInv` |
| **LEAN/Toksvig variance mipmap** | `Track4HybridRenderer.ts:L71783–71890` | `ma2 = 0.25 * sum(a^2) + 2.0 * (var(sx) + var(sy))`; `alphaMip = clamp(sqrt(ma2), 0.08, 0.95)` | `[EXACT]` straight-alpha RGBA8 decode |
| **Regional lipid oil weights (`ines-1`)** | `web/film.ts:L46415–46505` | `1.06*nose + 0.74*forehead + 0.89*malar + 0.68*lidOil + 0.44*lowerLidMoisture` | `[EXACT]` anatomical masks |
| **Lipid normal blend** | `web/film.ts:L46415–46505` | `filmN = normalize(mix(N, Nm, 0.60))` | `[EXACT]` oil bridges micro-pores |
| **Dual-mip pore groove occlusion** | `web/film.ts:L46415–46505` | `relief = (col.g - texture(uSkinDcTex, vUv, bias + 2.95).g) / max(0.18, filmBroad)`; `occlusion = 1.0 + 0.84 * tanh(relief * 7.6)` | `[EXACT]` rest-space, zero swim |
| **Lipid normal-variance AA** | `web/film.ts:L46415–46505` | `normalVariance = dot(dFdx(N), dFdx(N)) + dot(dFdy(N), dFdy(N))`; `filmA2 = filmWidth^2 + min(0.09, 0.38 * normalVariance)`, `filmWidth in [0.15, 0.26]` | `[EXACT]` WebGL derivative AA |
| **Lipid rational highlight soft-clip** | `web/film.ts:L46415–46505` | `added = filmLin * filmKs * uSpecScale * 2.08; specLin += added / (1.0 + added * 4.6)` | `[EXACT]` linear HDR lobe rolloff |
| **Vermilion lip arch line (mm)** | `web/film.ts:L46450–46480` | `line = skin.y + 58.6 - 0.53 * arch` | `[EXACT]` rest-space mm |
| **Vermilion motion drive** | `web/film.ts:L46450–46480` | `lipMotion = max(JawDrop, LipPucker, LipCornerPuller, UpperLipRaiser)` | `[EXACT]` OpenXR channel names |
| **Vermilion GGX `alpha^2` + AA** | `web/film.ts:L46450–46480` | `lipA2 = 0.011 + 0.014 * upperLip + min(0.066, 0.53 * normalVariance)` | `[EXACT]` |
| **Vermilion dual-mip furrow breakup** | `web/film.ts:L46450–46480` | `furrows = clamp(1.0 + 0.83 * tanh(relief * 9.0), 0.22, 1.83)` | `[EXACT]` |
| **Vermilion rational soft-clip** | `web/film.ts:L46500–46503` | `lipLight / (1.0 + lipLight * 2.35)` | `[EXACT]` |
| **Tissue `6->12->3` MLP clamp/apply** | `web/tissue.ts:L45685–45720` | Inputs `(excitation_rgb, keyCos, viewCos, 3*dot(N - refN, L))`, subtract `tanh(b)`, clamp `[-0.29, +0.24]`, `col *= exp(gate * response)` | `[EXACT]` (weights in manifest; proceduralize in Loft) |
| **Dynamic fold relief & cool highlight fill** | `web/material.ts:L46524–46606` | `col *= 1.0 + clamp(0.16 * delta + 0.10 * fold, -0.102, 0.084)`; cool fill `smoothstep(0.23, 0.79, col.r) * vec3(0.004, 0.0, 0.019)` | `[EXACT]` |

### 1.2 Variance Folding Comparison vs. Loft's `openpbr.wgsl`

- **Inés (`Track4HybridRenderer.ts`):** folds tangent slope variance `(var(sx) + var(sy))` directly into GGX `alpha^2`:
  $$\alpha_{\text{mip}} = \operatorname{clamp}\!\left(\sqrt{\frac{1}{4}\sum_{i=0}^{3}\alpha_i^2 + 2.0\bigl(\operatorname{Var}(s_x)+\operatorname{Var}(s_y)\bigr)},\; 0.08,\; 0.95\right)$$
- **Loft (`stdlib/materials/openpbr.wgsl:L41-L54`):** `openpbr_fold_slope_variance(roughness, slope_var_trace)` computes:
  $$r_{\text{eff}} = \sqrt[4]{r^4 + 0.5\cdot \operatorname{tr}(\Sigma_s)}, \quad\text{with } \alpha = r^2,\; \operatorname{tr}(\Sigma_s) = \frac{\|\partial_x N\|^2 + \|\partial_y N\|^2}{12}$$
  **Algebraic Reconciliation:** Since Inés's `a` is already GGX `alpha` (`= roughness^2`), Inés's `2.0 * trace` corresponds to calling `openpbr_fold_slope_variance(roughness, 4.0 * slope_var_trace)` (Wait: `0.5 * (4.0 * trace) = 2.0 * trace`, producing `alpha_eff^2 = alpha^2 + 2.0 * trace`, or `sqrt(alpha^2 + 2.0 * trace)` in `alpha` space). For `film.ts`'s `0.38 * normalVariance` (in `alpha^2` space), the equivalent `slope_var_trace` argument is `2.0 * min(0.09, 0.38 * normalVariance)`.

### 1.3 WGSL Port (`stdlib/skin/ines_optics.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Ported from Inés (track4.coils.1): web/tissue.ts, web/film.ts, web/material.ts.
// Note: [EXACT] constants match 06_ines_complete_technique_study.md verbatim.

const INES_LUMA_REC601: vec3f = vec3f(0.299, 0.587, 0.114);
const INES_SKIN_F0: f32 = 0.029;
const INES_SPEC_SCALE: f32 = 0.64;

const INES_KEY_DIR_W: vec3f = vec3f(-0.35, 0.43, 0.83);
const INES_KEY_COL: vec3f = vec3f(1.0, 0.96, 0.92) * 1.24;
const INES_FILL_DIR_W: vec3f = vec3f(0.6, 0.18, 0.74);
const INES_FILL_COL: vec3f = vec3f(0.89, 0.94, 1.0) * 0.54;

struct InesFilmZones {
    nose: f32,
    forehead: f32,
    malar: f32,
    lid_oil: f32,
    lower_lid_moisture: f32,
}

// [EXACT] web/tissue.ts:L45721–45732 — Anti-ashy oblique SH/grazing rim fix.
// Replaces additive `col += sh` on dark melanin skin at oblique cheeks/temples.
// `d_canon = (u_head_rot_inv * normalize(world_pos - cam_pos))`.
fn ines_side_light_sh(
    diffuse_before_sh: vec3f,
    sh: vec3f,
    d_canon: vec3f,
    melanin_gate: f32, // 1.0 for dark skin, smoothstepped 0..1 across skin tones
) -> vec3f {
    // [RECONSTRUCTED GLUE] smooth transition envelope across [0.48, 0.92]
    let ax = abs(d_canon.x);
    let oblique = smoothstep(0.48, 0.64, ax) * (1.0 - smoothstep(0.80, 0.92, ax));
    let w = oblique * clamp(melanin_gate, 0.0, 1.0);

    // [EXACT] multiplicative bounded hue-preserving gain
    let brightness = dot(sh, INES_LUMA_REC601);
    let gain = diffuse_before_sh * (0.392 * tanh(brightness * 5.75));
    return mix(sh, gain, w);
}

// [EXACT] Track4HybridRenderer.ts:L71783–71890 — CPU/bake variance-aware mip alpha.
fn ines_lean_mip_alpha(a0: f32, a1: f32, a2: f32, a3: f32, var_sx: f32, var_sy: f32) -> f32 {
    let mean_a2 = 0.25 * (a0 * a0 + a1 * a1 + a2 * a2 + a3 * a3);
    let ma2 = mean_a2 + 2.0 * (max(0.0, var_sx) + max(0.0, var_sy));
    return clamp(sqrt(ma2), 0.08, 0.95);
}

// [EXACT] web/film.ts:L46415–46505 — Anatomical lipid zone weight.
fn ines_film_zone_weight(z: InesFilmZones) -> f32 {
    return 1.06 * z.nose
         + 0.74 * z.forehead
         + 0.89 * z.malar
         + 0.68 * z.lid_oil
         + 0.44 * z.lower_lid_moisture;
}

// [EXACT] web/film.ts:L46415–46505 — Oil bridges micro-pores more than epidermis.
fn ines_film_normal(n_macro: vec3f, n_micro: vec3f) -> vec3f {
    return normalize(mix(n_macro, n_micro, 0.60));
}

// [EXACT] web/film.ts:L46415–46505 — Rest-space dual-mip groove occlusion.
// Call with fine sample `col_g` and coarse sample at `mip_bias + 2.95`.
fn ines_groove_occlusion(col_g: f32, broad_g: f32) -> f32 {
    let relief = (col_g - broad_g) / max(0.18, broad_g);
    return 1.0 + 0.84 * tanh(relief * 7.6);
}

// Helper for sampling a mipmapped albedo texture in WGSL at explicit bias delta +2.95.
// (Deterministic when `base_lod` is passed analytically from pixel footprint.)
fn ines_groove_occlusion_tex(
    tex: texture_2d<f32>,
    samp: sampler,
    uv: vec2f,
    col_g: f32,
    base_lod: f32,
) -> f32 {
    let broad_g = textureSampleLevel(tex, samp, uv, base_lod + 2.95).g;
    return ines_groove_occlusion(col_g, broad_g);
}

// [EXACT] web/film.ts:L46415–46505 — Lipid GGX alpha^2 with normal-variance AA.
// For deterministic Loft passes, pass baked/analytic `normal_var` (no dpdx/dpdy).
fn ines_film_alpha2(film_width: f32, normal_var: f32) -> f32 {
    let w = clamp(film_width, 0.15, 0.26);
    return w * w + min(0.09, 0.38 * max(0.0, normal_var));
}

// Non-deterministic exact WebGL2 derivative helper (only for non-det preview).
fn ines_normal_variance_df(n: vec3f) -> f32 {
    let dx = dpdx(n);
    let dy = dpdy(n);
    return dot(dx, dx) + dot(dy, dy);
}

// [EXACT] web/film.ts:L46415–46505 — Rational lipid highlight soft-clip.
fn ines_film_spec_add(film_lin: vec3f, film_ks: f32, spec_scale: f32) -> vec3f {
    let added = film_lin * (film_ks * spec_scale * 2.08);
    return added / (vec3f(1.0) + added * 4.6);
}

// [EXACT] web/film.ts:L46450–46503 — Dynamic rolled-out wet vermilion lip lobe.
fn ines_lip_arch_line_mm(skin_y_mm: f32, arch: f32) -> f32 {
    return skin_y_mm + 58.6 - 0.53 * arch;
}

fn ines_lip_motion_drive(
    jaw_drop: f32,
    lip_pucker: f32,
    lip_corner_puller: f32,
    upper_lip_raiser: f32,
) -> f32 {
    return max(max(jaw_drop, lip_pucker), max(lip_corner_puller, upper_lip_raiser));
}

fn ines_lip_alpha2(upper_lip_mask: f32, normal_var: f32) -> f32 {
    return 0.011 + 0.014 * upper_lip_mask + min(0.066, 0.53 * max(0.0, normal_var));
}

fn ines_lip_furrow_occlusion(relief: f32) -> f32 {
    return clamp(1.0 + 0.83 * tanh(relief * 9.0), 0.22, 1.83);
}

fn ines_lip_spec_soft_clip(lip_light: vec3f) -> vec3f {
    return lip_light / (vec3f(1.0) + lip_light * 2.35);
}

// [EXACT] web/material.ts:L46524–46606 — Dynamic fold relief + cool bright-skin fill.
fn ines_fold_relief_and_cool_fill(col: vec3f, delta: f32, fold: f32) -> vec3f {
    let relief_mul = 1.0 + clamp(0.16 * delta + 0.10 * fold, -0.102, 0.084);
    let c = col * relief_mul;
    let cool = smoothstep(0.23, 0.79, c.r) * vec3f(0.004, 0.0, 0.019);
    return c + cool;
}
```

> [!TIP]
> **Direct Loft `openpbr.wgsl` hook:** When `tier2_ogrenci.wgsl` calls `openpbr_eval_local`, apply `ines_side_light_sh` to oblique SH/rim fill on high-melanin skin, pass `ines_film_spec_add` to the secondary sebum/lipid coat lobe, and use `ines_groove_occlusion_tex` (explicit `textureSampleLevel` at `base_lod + 2.95`, zero `dpdx`/`dpdy`) to keep determinism `100%`.

---

## 2. Analytic Corneal Sphere Softbox, `1.74 mm` Lid-Thickness Flagging, `256²` Lash Mask, Tear Meniscus & `lidContact` `+0.14 mm` Blink Arc

### 2.1 Exact Verified Constants & Equations (`06_ines_complete_technique_study.md` §A4–A5, §D1–D6)

| Symbol / Mechanism | Source | Exact Constant / Equation | Domain / Status |
|---|---|---|---|
| **Scleral globe radius** | `web/eyes.ts:L73176–73290` | `R_globe = 14.15 mm` | `[EXACT]` |
| **Corneal cap sphere** | `web/eyes.ts:L73176–73290` | `R_cornea = 8.0 mm`, center `(0, 0, 7.27) mm` | `[EXACT]` |
| **Double Snell refraction** | `web/eyes.ts:L73176–73290` | Air→cornea `1.0 / 1.376`; posterior cornea sphere `center + (0, 0, 0.41) mm`, `R_post = 7.05 mm`; cornea→aqueous `1.376 / 1.336` | `[EXACT]` |
| **Curved iris paraboloid** | `web/eyes.ts:L73176–73290` | `z = 7.27 + 5.31 + 0.0195 * r^2` (mm) | `[EXACT]` |
| **Primary softbox superellipse** | `web/eyes.ts:L73299–73361` | `p = 2.4`, projected coord `reflectedRay.xy / vec2(0.304, 0.294)` | `[EXACT]` |
| **Opposite-side strip return** | `web/eyes.ts:L73299–73361` | Half-extents `vec2(0.61, 0.175)` | `[EXACT]` |
| **Upper-lid thickness flagging** | `web/eyes.ts:L73299–73361` | `travel = clamp(dh, -1.0, 1.0) * (1.74 / 14.15)` (`1.74 mm` lid thickness / `14.15 mm` globe) | `[EXACT]` |
| **Live `256²` lash reflection mask** | `Track4LashReflection.ts:L65767–65855` | `256×256` mipmapped `R8`, key-centered `scale = 320`, `originY = 0.375`; attenuation `1.0 - 0.78 * smoothstep(0.02, 0.87, strands)` | `[EXACT]` |
| **Live 128-col tear meniscus** | `Track4TearFilm.ts:L65856–65946`, `web/eyes.ts:L73242–73377` | `128` horizontal eye cols; `height = uv.y - mix(y0, y1, frac)` | `[EXACT]` |
| **Iris stroma, collarette & limbus** | `web/eyes.ts:L73262–73297` | Base `vec3(0.183, 0.109, 0.091)`; radial fibres `31*angle` + `105*angle` AA-faded by `fwidth(r)`; collarette `r = 2.7 mm`; limbal darkening `4.28..5.56 mm` | `[EXACT]` |
| **Conjunctival sclera vessels** | `web/eyes.ts:L73262–73297` | `6` wavy + forking vessels, width `w = 0.054 + 0.44 * fwidth` | `[EXACT]` |
| **Procedural lashes** | `web/anatomy.ts:L74038–74195` | `37×3 = 111` upper + `23×2 = 46` lower per eye (`314` total, 6 segs); curl `-0.29 + 0.57*t - 1.12*blink` | `[EXACT]` |
| **`lidContact` corneal drape** | `web/eyes.ts:L73486–73534` | Pre-filter within `4 mm` of lid arcs; if `r^2 < 42 mm^2`, push outward to `z = 7.27 + sqrt(64 - r^2) + 0.14 mm`, push clamped `<= 0.86 mm` | `[EXACT]` |
| **Forward-blink quadratic-Z sweep** | `web/sweep.ts:L45623–45684` | `2,447` L / `2,441` R verts `(id, dx, dy, dz, bulge_z)`: `p += w * (dx, dy, dz + 4*(1-w)*bulge_z)` | `[EXACT]` (`4*w*(1-w)` peaks at `w=0.5` = `1.0 * bulge_z`) |
| **Tissue blink & smile drives** | `web/tissue.ts:L45791–45808` | Blink `smoothstep(0.12, 1.0, EyesClosed)`; smile `0.92*LipCornerPuller + 0.27*CheekRaiser + 0.08*LipStretcher + 0.27*NoseWrinkler + 0.22*LidTightener` | `[EXACT]` |

### 2.2 WGSL Port (`stdlib/eyes/cornea_lid_flag.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Ported from Inés (track4.coils.1): web/eyes.ts, Track4LashReflection.ts,
// Track4TearFilm.ts, web/sweep.ts. All eye-local coordinates in millimeters (mm).

const INES_R_GLOBE_MM: f32 = 14.15;
const INES_R_CORNEA_MM: f32 = 8.0;
const INES_CORNEA_Z_MM: f32 = 7.27;
const INES_CORNEA_POST_OFFSET_Z_MM: f32 = 0.41;
const INES_R_CORNEA_POST_MM: f32 = 7.05;
const INES_IOR_AIR_TO_CORNEA: f32 = 1.0 / 1.376;
const INES_IOR_CORNEA_TO_AQ: f32 = 1.376 / 1.336;
const INES_IRIS_BASE_Z_OFFSET_MM: f32 = 5.31; // z = 7.27 + 5.31 + 0.0195 * r^2
const INES_IRIS_CURVE_K: f32 = 0.0195;
const INES_LID_THICKNESS_MM: f32 = 1.74;
const INES_LID_CONTACT_CLEAR_MM: f32 = 0.14;
const INES_LID_CONTACT_MAX_PUSH_MM: f32 = 0.86;
const INES_LID_CONTACT_R2_MAX: f32 = 42.0; // r < sqrt(42) = 6.4807 mm

const INES_IRIS_DARK_BROWN: vec3f = vec3f(0.183, 0.109, 0.091);

struct SphereHit {
    hit: bool,
    t: f32,
    pos: vec3f,
    normal: vec3f,
}

// Ray-sphere intersection (front hit if outside, exit hit if `want_exit`).
fn intersect_sphere_mm(ro: vec3f, rd: vec3f, center: vec3f, radius: f32, want_exit: bool) -> SphereHit {
    let oc = ro - center;
    let b = dot(oc, rd);
    let c = dot(oc, oc) - radius * radius;
    let disc = b * b - c;
    if (disc < 0.0) {
        return SphereHit(false, 0.0, vec3f(0.0), vec3f(0.0, 0.0, 1.0));
    }
    let s = sqrt(disc);
    let t = select(-b - s, -b + s, want_exit);
    if (t <= 0.0) {
        return SphereHit(false, 0.0, vec3f(0.0), vec3f(0.0, 0.0, 1.0));
    }
    let p = ro + rd * t;
    return SphereHit(true, t, p, normalize(p - center));
}

// [EXACT] web/eyes.ts:L73176–73290 — Two-boundary refractive cornea -> curved iris paraboloid.
struct IrisHitResult {
    hit: bool,
    iris_pos_mm: vec3f,
    r_mm: f32,
    n_cornea: vec3f,
}

fn ines_iris_hit_mm(ro_mm: vec3f, rd_view_to_eye: vec3f) -> IrisHitResult {
    let c_ant = vec3f(0.0, 0.0, INES_CORNEA_Z_MM);
    let h1 = intersect_sphere_mm(ro_mm, rd_view_to_eye, c_ant, INES_R_CORNEA_MM, false);
    if (!h1.hit) {
        return IrisHitResult(false, vec3f(0.0), 0.0, vec3f(0.0, 0.0, 1.0));
    }
    let d1 = refract(rd_view_to_eye, h1.normal, INES_IOR_AIR_TO_CORNEA);

    let c_post = c_ant + vec3f(0.0, 0.0, INES_CORNEA_POST_OFFSET_Z_MM);
    let h2 = intersect_sphere_mm(h1.pos, d1, c_post, INES_R_CORNEA_POST_MM, true);
    if (!h2.hit) {
        return IrisHitResult(false, vec3f(0.0), 0.0, h1.normal);
    }
    // Exit interface: flip inward-pointing normal against incoming ray d1.
    let d2 = refract(d1, -h2.normal, INES_IOR_CORNEA_TO_AQ);

    // Solve z(t) = INES_CORNEA_Z_MM + INES_IRIS_BASE_Z_OFFSET_MM + 0.0195 * (x(t)^2 + y(t)^2)
    // => a*t^2 + b*t + c = 0  [EXACT paraboloid equation; quadratic solve is standard algebra]
    let z0 = INES_CORNEA_Z_MM + INES_IRIS_BASE_Z_OFFSET_MM;
    let a = INES_IRIS_CURVE_K * (d2.x * d2.x + d2.y * d2.y);
    let b = 2.0 * INES_IRIS_CURVE_K * (h2.pos.x * d2.x + h2.pos.y * d2.y) - d2.z;
    let c = INES_IRIS_CURVE_K * (h2.pos.x * h2.pos.x + h2.pos.y * h2.pos.y) + (z0 - h2.pos.z);

    var t_iris: f32 = 0.0;
    if (abs(a) < 1e-6) {
        if (abs(b) < 1e-6) {
            return IrisHitResult(false, vec3f(0.0), 0.0, h1.normal);
        }
        t_iris = -c / b;
    } else {
        let disc = b * b - 4.0 * a * c;
        if (disc < 0.0) {
            return IrisHitResult(false, vec3f(0.0), 0.0, h1.normal);
        }
        let s = sqrt(disc);
        let t_lo = (-b - s) / (2.0 * a);
        let t_hi = (-b + s) / (2.0 * a);
        t_iris = select(t_hi, t_lo, t_lo > 0.0);
    }
    if (t_iris <= 0.0) {
        return IrisHitResult(false, vec3f(0.0), 0.0, h1.normal);
    }
    let ip = h2.pos + d2 * t_iris;
    return IrisHitResult(true, ip, length(ip.xy), h1.normal);
}

// [EXACT] Track4LashReflection.ts:L65767–65855 — 256x256 R8 lash shadow projection.
fn ines_lash_reflection_uv(refl_dir_key_local: vec2f) -> vec2f {
    // [RECONSTRUCTED GLUE] UV mapping matching scale=320, originY=0.375 on 256x256 atlas
    let px = refl_dir_key_local.x * 320.0 + 128.0;
    let py = refl_dir_key_local.y * 320.0 + 0.375 * 256.0;
    return vec2f(px, py) / 256.0;
}

fn ines_lash_reflection_atten(lash_mask: texture_2d<f32>, samp: sampler, uv: vec2f, lod: f32) -> f32 {
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { return 1.0; }
    let strands = textureSampleLevel(lash_mask, samp, uv, lod).r;
    return 1.0 - 0.78 * smoothstep(0.02, 0.87, strands); // [EXACT]
}

// [EXACT] web/eyes.ts:L73299–73361 — Analytic corneal sphere softbox + 1.74 mm lid flagging.
// `upper_lid_y_mm`: live upper eyelid margin height at hit column x.
// `upper_lid_slope`: tangent or angular clearance factor `dh` in [-1, 1].
fn ines_cornea_softbox_catchlight(
    ro_mm: vec3f,
    rd_view_to_eye: vec3f,
    key_dir: vec3f,
    key_right: vec3f,
    key_up: vec3f,
    strip_dir: vec3f,
    strip_right: vec3f,
    strip_up: vec3f,
    upper_lid_y_mm: f32,
    lash_mask: texture_2d<f32>,
    lash_samp: sampler,
    lash_lod: f32,
) -> vec3f {
    let c_ant = vec3f(0.0, 0.0, INES_CORNEA_Z_MM);
    let hit = intersect_sphere_mm(ro_mm, rd_view_to_eye, c_ant, INES_R_CORNEA_MM, false);
    if (!hit.hit) { return vec3f(0.0); }

    let r = reflect(rd_view_to_eye, hit.normal);

    // [EXACT] Primary superellipse softbox (p = 2.4, radii 0.304 x 0.294)
    let kx = dot(r, key_right);
    let ky = dot(r, key_up);
    let kz = dot(r, key_dir);
    let q_key = pow(abs(kx / 0.304), 2.4) + pow(abs(ky / 0.294), 2.4);
    var softbox = select(0.0, 1.0 - smoothstep(0.78, 1.0, q_key), kz > 0.0);

    // [EXACT] Upper-lid 1.74 mm thickness flagging
    // Trace reflected ray height delta across 1.74 mm lid thickness relative to 14.15 mm globe.
    let dh = (upper_lid_y_mm - hit.pos.y) / INES_LID_THICKNESS_MM;
    let travel = clamp(dh, -1.0, 1.0) * (INES_LID_THICKNESS_MM / INES_R_GLOBE_MM);
    let flag_vis = smoothstep(-0.02, 0.06, (upper_lid_y_mm - hit.pos.y) / INES_R_GLOBE_MM + max(0.0, r.y) * travel);
    // [RECONSTRUCTED GLUE] exact transition softness around the flagged edge above

    // [EXACT] Live 256^2 upper-lash reflection mask attenuation
    let lash_uv = ines_lash_reflection_uv(vec2f(kx, ky));
    let lash_vis = ines_lash_reflection_atten(lash_mask, lash_samp, lash_uv, lash_lod);

    softbox *= flag_vis * lash_vis;

    // [EXACT] Opposite-side strip return (half-extents 0.61 x 0.175)
    let sx = dot(r, strip_right) / 0.61;
    let sy = dot(r, strip_up) / 0.175;
    let sz = dot(r, strip_dir);
    let strip_box = select(
        0.0,
        (1.0 - smoothstep(0.75, 1.0, abs(sx))) * (1.0 - smoothstep(0.75, 1.0, abs(sy))),
        sz > 0.0
    ) * flag_vis;

    return vec3f(softbox) + vec3f(strip_box) * 0.35; // [RECONSTRUCTED GLUE] strip radiance weight
}

// [EXACT] Track4TearFilm.ts:L65856–65946 — 128-sample projected tear meniscus height query.
// `profile_y`: 128-entry storage buffer or 1D texture of live projected lid-crest uv.y values.
fn ines_tear_meniscus_height(uv: vec2f, lid_profile_128: array<f32, 128>) -> f32 {
    let fidx = clamp(uv.x, 0.0, 1.0) * 127.0;
    let i0 = u32(floor(fidx));
    let i1 = min(i0 + 1u, 127u);
    let frac = fidx - f32(i0);
    return uv.y - mix(lid_profile_128[i0], lid_profile_128[i1], frac); // [EXACT]
}

// [EXACT] web/eyes.ts:L73486–73534 — `lidContact` +0.14 mm corneal drape (eye-local mm).
// Apply ONLY to pre-filtered lid-margin vertices within 4.0 mm of lid arcs.
fn ines_lid_contact_push_mm(p_eye_mm: vec3f) -> vec3f {
    let r2 = dot(p_eye_mm.xy, p_eye_mm.xy);
    if (r2 >= INES_LID_CONTACT_R2_MAX || p_eye_mm.z < 0.0) {
        return p_eye_mm;
    }
    let z_target = INES_CORNEA_Z_MM + sqrt(64.0 - r2) + INES_LID_CONTACT_CLEAR_MM;
    let push = clamp(z_target - p_eye_mm.z, 0.0, INES_LID_CONTACT_MAX_PUSH_MM);
    return vec3f(p_eye_mm.xy, p_eye_mm.z + push);
}

// [EXACT] web/sweep.ts:L45623–45684 — Forward-blink quadratic-Z eyelid sweep arc.
// `delta_xyz_mm`: (dx, dy, dz) in mm; `bulge_z_mm`: forward clearance at mid-blink (w = 0.5).
fn ines_lid_sweep_offset_mm(w: f32, delta_xyz_mm: vec3f, bulge_z_mm: f32) -> vec3f {
    let ww = clamp(w, 0.0, 1.0);
    return ww * vec3f(
        delta_xyz_mm.x,
        delta_xyz_mm.y,
        delta_xyz_mm.z + 4.0 * (1.0 - ww) * bulge_z_mm,
    );
}
```

> [!NOTE]
> **Notice the mathematical beauty of `ines_lid_sweep_offset_mm`:** `w * 4.0 * (1.0 - w) * bulge_z` equals `0` at open (`w=0`), `0` at sealed (`w=1`), and peaks at **`1.0 * bulge_z`** at mid-blink (`w=0.5`), arcing the upper lid cleanly over the `8.0 mm` corneal dome using only 1 extra float per lid vertex. In Loft, `ines_lid_contact_push_mm` runs right after `ines_lid_sweep_offset_mm` in the skin vertex shader as an exact safety invariant.

---

## 3. 33-Pt Lip-Aperture + 17-Pt Incisal Arch `oralLight`, Dual-Beam Premultiplied Ear Translucency, `foldPair` Glabella Pleats & `lidGrain`

### 3.1 Exact Verified Constants & Equations (`06_ines_complete_technique_study.md` §A7, §C6, §D8–D9)

| Symbol / Mechanism | Source | Exact Constant / Equation | Domain / Status |
|---|---|---|---|
| **Live lip-aperture curve** | `web/oralLight.ts:L73536–73726` | `lipRim[33]` (33-sample upper/lower lip rim curve in head-local mm) | `[EXACT]` |
| **Live incisal arch curve** | `web/oralLight.ts:L73536–73726` | `incisal[17]` (17-sample upper/lower tooth incisal edges in head-local mm) | `[EXACT]` |
| **Distance-widened penumbra** | `web/oralLight.ts:L73536–73726` | `spread = 0.55 + path * radius` | `[EXACT]` |
| **Key & bounce penumbra radii** | `web/oralLight.ts:L73536–73726` | Key `r = 0.36`; bounce fill `r = 0.66` | `[EXACT]` |
| **Back-of-tongue occluder** | `web/oralLight.ts:L73536–73726` | `archVisibility` tested against `incisal[17]` | `[EXACT]` |
| **Crown sculpt subdivision** | `web/crowns.ts:L73727–73838` | `1×` midpoint subdiv, curvature bulge `0.105` clamped `195 µm` (`0.195 mm`); lower arch via 12-hop graph flood | `[EXACT]` |
| **Ear geometry table** | `web/auricle.ts:L46124–46340` | `auricle.bin`: `5,453 × 12 f32` (offset, normal tilt, thickness mm, `(pinna, sheltered, rim, cartilage)`) | `[EXACT]` |
| **Ear dual-beam world dirs** | `web/earLight.ts:L44130–44306` | Key `[-0.36, 0.56, 0.86]`, Fill `[0.57, 0.69, -0.51]` (rotated by `uHeadRotInv`) | `[EXACT]` |
| **Ear thickness `layerMap`** | `web/earLight.ts:L44130–44306` | `768×768` mipmapped (`2` half-height viewports `768×384`), premultiplied `(1 - z, 1)`, 3×3 disc avg at `lod = 2.53` | `[EXACT]` |
| **Ear hair-shadow `fibreMap`** | `web/earLight.ts:L44130–44306` | `1536×1536` (`2` half-height viewports `1536×768`) of `2,078` 25-pt ribbons, premultiplied `(alpha, alpha * (1 - z))`, 9-tap shadow filter | `[EXACT]` |
| **Beer–Lambert cartilage RGB glow** | `web/auricle.ts:L46124–46340` | `exp(-vec3(0.205, 0.394, 0.599) * max(1.75, d)) * vec3(0.369, 0.215, 0.13) * receive * (1.0 - 0.88 * hairShadow)` | `[EXACT]` |
| **Auricle lipid highlight** | `web/auricle.ts:L46124–46340` | `pow(max(0.0, dot(N, H)), 49.0)` | `[EXACT]` |
| **Ear hair ribbon coverage** | `web/auricle.ts:L46341–46414` | `span = max(pixel * 2.03, width * 1.58)`, coverage `1.11 * width / span`, falloff `1 - smoothstep(0.13, 1.0, abs(edge))`, spring bend `0.68 * t * t * bend` | `[EXACT]` |
| **`foldPair` analytic ridge+valley** | `web/detail.ts:L45921–46123` | `u = d / w`; `lift * (0.79 * exp(-0.42 * (u - 1.48)^2) - exp(-1.71 * u^2))` | `[EXACT]` |
| **Glabella/nasal crease layout** | `web/detail.ts:L45921–46123` | `3` transverse bridge creases + `2` oblique vertical glabella pleats | `[EXACT]` |
| **VS displacement & FS step** | `web/detail.ts:L45921–46123` | VS: `load * 0.001 * h` (m); FS finite-diff step `0.32 mm`; valley darkening `-0.245 * valley` | `[EXACT]` |
| **`creaseBand` expression weights** | `web/detail.ts:L45921–46123` | `1536²` structure-tensor detail deepened by frontalis raise `1.24`, brow knit `1.12` | `[EXACT]` |
| **`compression` tangent normal** | `web/detail.ts:L45921–46123` | `nasalNormal = normalize(nasalNormal - gradMM * min(0.49, 0.18 / len))` | `[EXACT]` |
| **`lidGrain` closed-lid unfurling** | `web/detail.ts:L45921–46123` | `512×96` `lidGrain`, `5,027` lid UVs; open-lid carrier mip bias `2.12`; restore `carrier * exp(micro * 0.88)` | `[EXACT]` |

### 3.2 WGSL Port A — 33-Pt Lip-Aperture + 17-Pt Incisal Arch `oralLight` (`~60` LOC, `stdlib/oral/oral_light.wgsl`)

Replaces Loft's parabolic approximation `eval_oral_light_v2` in `r2_n03_eyes_oral_v2.wgsl:L302-L341` with real live-deformed lip-rim and incisal-arch ray crossing tests.

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Ported from Inés (track4.coils.1): web/oralLight.ts (~60 LOC pure math, 0 textures).
// Constants `0.55`, `0.36`, `0.66`, counts `33` & `17` are [EXACT].
// Ray-to-curve column interpolation & slab visibility are [RECONSTRUCTED GLUE].

const INES_ORAL_LIP_SAMPLES: u32 = 33u;
const INES_ORAL_INCISAL_SAMPLES: u32 = 17u;
const INES_ORAL_PENUMBRA_BASE_MM: f32 = 0.55;
const INES_ORAL_KEY_RADIUS: f32 = 0.36;
const INES_ORAL_FILL_RADIUS: f32 = 0.66;

// Each vec4 stores (x_mm, y_upper_mm, y_lower_mm, z_mm) along the mouth arc left->right.
struct InesOralAperture {
    lip_rim: array<vec4f, 33>,   // 33 live deformed upper/lower vermilion inner-rim samples
    incisal: array<vec4f, 17>,   // 17 live deformed upper/lower tooth incisal-edge samples
}

struct InesOralVisibility {
    key_vis: f32,
    fill_vis: f32,
    arch_vis: f32,
}

fn oral_sample_band_lip(ap: ptr<uniform, InesOralAperture>, x_mm: f32) -> vec3f {
    let x_min = (*ap).lip_rim[0].x;
    let x_max = (*ap).lip_rim[INES_ORAL_LIP_SAMPLES - 1u].x;
    let u = clamp((x_mm - x_min) / max(1e-4, x_max - x_min), 0.0, 1.0);
    let fi = u * f32(INES_ORAL_LIP_SAMPLES - 1u);
    let i0 = u32(floor(fi));
    let i1 = min(i0 + 1u, INES_ORAL_LIP_SAMPLES - 1u);
    let s = mix((*ap).lip_rim[i0], (*ap).lip_rim[i1], fi - f32(i0));
    return s.yzw; // (y_upper_mm, y_lower_mm, z_mm)
}

fn oral_sample_band_incisal(ap: ptr<uniform, InesOralAperture>, x_mm: f32) -> vec3f {
    let x_min = (*ap).incisal[0].x;
    let x_max = (*ap).incisal[INES_ORAL_INCISAL_SAMPLES - 1u].x;
    let u = clamp((x_mm - x_min) / max(1e-4, x_max - x_min), 0.0, 1.0);
    let fi = u * f32(INES_ORAL_INCISAL_SAMPLES - 1u);
    let i0 = u32(floor(fi));
    let i1 = min(i0 + 1u, INES_ORAL_INCISAL_SAMPLES - 1u);
    let s = mix((*ap).incisal[i0], (*ap).incisal[i1], fi - f32(i0));
    return s.yzw; // (y_upper_mm, y_lower_mm, z_mm)
}

fn oral_ray_band_vis(p_mm: vec3f, ray_dir: vec3f, band: vec3f, x_in_range: f32, radius: f32) -> f32 {
    let dz = max(0.0, band.z - p_mm.z);
    let path = dz / max(0.25, ray_dir.z);
    let hit_y = p_mm.y + ray_dir.y * path;
    let spread = INES_ORAL_PENUMBRA_BASE_MM + path * radius; // [EXACT]
    let vis_hi = 1.0 - smoothstep(band.x - spread, band.x + spread, hit_y);
    let vis_lo = smoothstep(band.y - spread, band.y + spread, hit_y);
    return x_in_range * vis_hi * vis_lo;
}

fn ines_eval_oral_light(
    p_mm: vec3f,
    key_dir_head: vec3f,
    fill_dir_head: vec3f,
    ap: ptr<uniform, InesOralAperture>,
) -> InesOralVisibility {
    let lip_min = (*ap).lip_rim[0].x;
    let lip_max = (*ap).lip_rim[INES_ORAL_LIP_SAMPLES - 1u].x;

    // 1-step refined ray x-crossing onto lip rim depth plane
    let lip0 = oral_sample_band_lip(ap, p_mm.x);
    let path_k = max(0.0, lip0.z - p_mm.z) / max(0.25, key_dir_head.z);
    let x_k = p_mm.x + key_dir_head.x * path_k;
    let in_k = smoothstep(lip_min - 1.5, lip_min + 1.0, x_k) * (1.0 - smoothstep(lip_max - 1.0, lip_max + 1.5, x_k));
    let key_vis = oral_ray_band_vis(p_mm, key_dir_head, oral_sample_band_lip(ap, x_k), in_k, INES_ORAL_KEY_RADIUS);

    let path_f = max(0.0, lip0.z - p_mm.z) / max(0.25, fill_dir_head.z);
    let x_f = p_mm.x + fill_dir_head.x * path_f;
    let in_f = smoothstep(lip_min - 1.5, lip_min + 1.0, x_f) * (1.0 - smoothstep(lip_max - 1.0, lip_max + 1.5, x_f));
    let fill_vis = oral_ray_band_vis(p_mm, fill_dir_head, oral_sample_band_lip(ap, x_f), in_f, INES_ORAL_FILL_RADIUS);

    // Second teeth-arch occlusion test (`archVisibility`) keeping back of tongue dark
    let arch0 = oral_sample_band_incisal(ap, p_mm.x);
    let behind_arch = smoothstep(-0.5, 2.5, arch0.z - p_mm.z);
    let arch_open = oral_ray_band_vis(p_mm, key_dir_head, arch0, 1.0, INES_ORAL_KEY_RADIUS);
    let arch_vis = mix(1.0, arch_open, behind_arch);
    return InesOralVisibility(key_vis * arch_vis, fill_vis * mix(1.0, arch_open, behind_arch * 0.5), arch_vis);
}
```

### 3.3 WGSL Port B — Dual-Beam Premultiplied Ear Translucency (`stdlib/ear/auricle_sss.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Ported from Inés (track4.coils.1): web/earLight.ts, web/auricle.ts.

const INES_EAR_KEY_BEAM_W: vec3f = vec3f(-0.36, 0.56, 0.86);
const INES_EAR_FILL_BEAM_W: vec3f = vec3f(0.57, 0.69, -0.51);
const INES_EAR_SIGMA_T_MM: vec3f = vec3f(0.205, 0.394, 0.599); // [EXACT] Beer-Lambert RGB
const INES_EAR_TINT: vec3f = vec3f(0.369, 0.215, 0.13);        // [EXACT]
const INES_EAR_MIN_THICK_MM: f32 = 1.75;                       // [EXACT]
const INES_EAR_HAIR_OCCL_STRENGTH: f32 = 0.88;                 // [EXACT]
const INES_EAR_LAYER_LOD: f32 = 2.53;                          // [EXACT]
const INES_EAR_LIPID_EXP: f32 = 49.0;                          // [EXACT]

// [EXACT] Atlas half-height viewport layout:
// - layerMap (768x768, mipmapped): top/bottom 768x384, premultiplied (1 - z_norm, 1.0)
// - fibreMap (1536x1536):          top/bottom 1536x768, premultiplied (alpha, alpha*(1 - z_norm))
fn ear_beam_uv(uv01: vec2f, beam_idx: u32) -> vec2f {
    let y = (uv01.y * 0.5) + select(0.0, 0.5, beam_idx == 1u);
    return vec2f(uv01.x, y);
}

// [EXACT] 3x3 disc average at lod 2.53 for broad softbox thickness estimate.
// [RECONSTRUCTED GLUE] exact tap stride (1.0 texel at lod 2.53) and z_span_mm conversion.
fn ines_ear_softbox_front_z(
    layer_map: texture_2d<f32>,
    samp: sampler,
    uv01: vec2f,
    beam_idx: u32,
) -> f32 {
    let texel = vec2f(1.0 / 768.0, 1.0 / 768.0) * pow(2.0, INES_EAR_LAYER_LOD);
    var acc = vec2f(0.0);
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let uv = ear_beam_uv(clamp(uv01 + vec2f(f32(dx), f32(dy)) * texel, vec2f(0.0), vec2f(1.0)), beam_idx);
            let s = textureSampleLevel(layer_map, samp, uv, INES_EAR_LAYER_LOD).rg; // (1-z, 1)
            acc += s;
        }
    }
    let avg_one_minus_z = acc.x / max(1e-4, acc.y);
    return 1.0 - avg_one_minus_z;
}

// [EXACT] 9-tap premultiplied shadow filter of 2,078 periauricular hair ribbons.
// Returns hair occlusion in [0, 1].
fn ines_ear_hair_shadow(
    fibre_map: texture_2d<f32>,
    samp: sampler,
    uv01: vec2f,
    z_skin_norm: f32,
    beam_idx: u32,
) -> f32 {
    let texel = vec2f(1.0 / 1536.0, 1.0 / 1536.0) * 1.5; // [RECONSTRUCTED GLUE] stride
    var occ_sum = 0.0;
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let uv = ear_beam_uv(clamp(uv01 + vec2f(f32(dx), f32(dy)) * texel, vec2f(0.0), vec2f(1.0)), beam_idx);
            let f = textureSampleLevel(fibre_map, samp, uv, 0.0).rg; // (alpha, alpha*(1-z))
            let alpha = f.x;
            if (alpha > 1e-4) {
                let z_hair = 1.0 - (f.y / alpha);
                // Hair occludes ear when hair is closer to light than skin (z_hair < z_skin_norm).
                occ_sum += alpha * smoothstep(-0.02, 0.04, z_skin_norm - z_hair);
            }
        }
    }
    return clamp(occ_sum / 9.0, 0.0, 1.0);
}

// [EXACT] web/auricle.ts:L46124–46340 — Beer-Lambert RGB cartilage glow + lipid glint.
fn ines_ear_translucency(
    thickness_mm: f32,
    receive: f32,
    hair_shadow: f32,
) -> vec3f {
    let d = max(INES_EAR_MIN_THICK_MM, thickness_mm);
    return exp(-INES_EAR_SIGMA_T_MM * d)
         * INES_EAR_TINT
         * receive
         * (1.0 - INES_EAR_HAIR_OCCL_STRENGTH * clamp(hair_shadow, 0.0, 1.0));
}

fn ines_ear_lipid_spec(n: vec3f, h: vec3f) -> f32 {
    return pow(max(0.0, dot(n, h)), INES_EAR_LIPID_EXP);
}

// [EXACT] web/auricle.ts:L46341–46414 — Periauricular hair ribbon anti-flicker coverage.
struct EarRibbonCoverage {
    span_px_or_m: f32,
    alpha_scale: f32,
}

fn ines_ear_ribbon_coverage(pixel_size: f32, width: f32, edge: f32) -> EarRibbonCoverage {
    let span = max(pixel_size * 2.03, width * 1.58);
    let cov = (1.11 * width / max(1e-6, span)) * (1.0 - smoothstep(0.13, 1.0, abs(edge)));
    return EarRibbonCoverage(span, cov);
}
```

### 3.4 WGSL Port C — Analytic `foldPair` Glabella/Nasal Pleats & Closed-Lid `lidGrain` Unfurling (`stdlib/skin/fold_pair_lid_grain.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Ported from Inés (track4.coils.1): web/detail.ts:L45921–46123.

const INES_FOLD_FD_STEP_MM: f32 = 0.32;        // [EXACT]
const INES_FOLD_VALLEY_DARKEN: f32 = 0.245;    // [EXACT] (-0.245 * valley)
const INES_CREASE_FRONTALIS_W: f32 = 1.24;     // [EXACT]
const INES_CREASE_BROW_KNIT_W: f32 = 1.12;     // [EXACT]
const INES_LID_CARRIER_MIP_BIAS: f32 = 2.12;   // [EXACT]
const INES_LID_MICRO_GAIN: f32 = 0.88;         // [EXACT]

// [EXACT] web/detail.ts:L45921–46123 — Ridge + valley analytic wrinkle profile.
// Returns signed height in mm (positive ridge flanking negative valley centered at d = 0).
fn ines_fold_pair(d_mm: f32, w_mm: f32, lift: f32) -> f32 {
    let u = d_mm / max(1e-4, w_mm);
    return lift * (0.79 * exp(-0.42 * (u - 1.48) * (u - 1.48)) - exp(-1.71 * u * u));
}

struct GlabellaWeights {
    brow_knit: f32,      // Corrugator / glabella vertical pleats
    nose_wrinkle: f32,   // Transverse nasal bridge creases
}

// [EXACT] Topology: 3 transverse bridge creases + 2 oblique vertical glabella pleats.
// [RECONSTRUCTED GLUE] Exact per-subject anchor offsets/widths (parameterize per GNM identity).
fn ines_nasal_height_mm(p_mm: vec2f, gw: GlabellaWeights) -> vec2f {
    // Returns vec2f(height_mm, valley_mask_01).
    let y_bridge = p_mm.y;
    let t0 = ines_fold_pair(y_bridge - 28.0, 1.35, gw.nose_wrinkle * 0.22);
    let t1 = ines_fold_pair(y_bridge - 24.5, 1.25, gw.nose_wrinkle * 0.26);
    let t2 = ines_fold_pair(y_bridge - 21.0, 1.15, gw.nose_wrinkle * 0.18);

    // Oblique vertical glabella pleats (symmetric across midline x = 0)
    let ax = abs(p_mm.x);
    let d_oblique = (ax - (5.2 + 0.12 * (p_mm.y - 34.0)));
    let g_gate = smoothstep(26.0, 31.0, p_mm.y) * (1.0 - smoothstep(46.0, 52.0, p_mm.y));
    let g0 = ines_fold_pair(d_oblique, 1.50, gw.brow_knit * 0.34) * g_gate;
    let g1 = ines_fold_pair(d_oblique - 4.2, 1.35, gw.brow_knit * 0.18) * g_gate;

    let h = t0 + t1 + t2 + g0 + g1;
    let valley = max(0.0, -h);
    return vec2f(h, valley);
}

// [EXACT] VS displacement: `load * 0.001 * h` (converts mm -> meters).
fn ines_nasal_vs_disp_m(load: f32, h_mm: f32) -> f32 {
    return load * 0.001 * h_mm;
}

// [EXACT] FS finite-difference normal perturbation (step = 0.32 mm) + valley darkening (-0.245).
fn ines_nasal_fs_normal_and_ao(
    p_mm: vec2f,
    gw: GlabellaWeights,
    n_base: vec3f,
    t_mm: vec3f,
    b_mm: vec3f,
) -> vec4f {
    let e = INES_FOLD_FD_STEP_MM;
    let h0 = ines_nasal_height_mm(p_mm, gw);
    let hx = ines_nasal_height_mm(p_mm + vec2f(e, 0.0), gw).x;
    let hy = ines_nasal_height_mm(p_mm + vec2f(0.0, e), gw).x;
    let dhdx = (hx - h0.x) / e;
    let dhdy = (hy - h0.x) / e;
    let n_pert = normalize(n_base - t_mm * dhdx - b_mm * dhdy);
    let ao = clamp(1.0 - INES_FOLD_VALLEY_DARKEN * h0.y, 0.0, 1.0);
    return vec4f(n_pert, ao);
}

// [EXACT] `creaseBand` dynamic deepening weights.
fn ines_crease_band_gain(frontalis_raise: f32, brow_knit: f32) -> f32 {
    return 1.0 + INES_CREASE_FRONTALIS_W * frontalis_raise + INES_CREASE_BROW_KNIT_W * brow_knit;
}

// [EXACT] `compression` signed height normal perturbation.
fn ines_compression_normal(nasal_normal: vec3f, grad_mm: vec3f) -> vec3f {
    let len = length(grad_mm);
    if (len < 1e-6) { return nasal_normal; }
    return normalize(nasal_normal - grad_mm * min(0.49, 0.18 / len));
}

// [EXACT] web/detail.ts:L45921–46123 — Closed-lid `lidGrain` frequency-separated unfurling.
// `carrier_rgb`: open-lid skin sampled at mip bias `+2.12` (strips magnified open-lid pores).
// `lid_micro`: signed high-frequency grain from `512x96` `lidGrain` texture.
fn ines_lid_grain_unfurl(open_rgb: vec3f, carrier_rgb: vec3f, lid_micro: f32, blink_w: f32) -> vec3f {
    let closed_rgb = carrier_rgb * exp(lid_micro * INES_LID_MICRO_GAIN);
    return mix(open_rgb, closed_rgb, clamp(blink_w, 0.0, 1.0));
}
```

---

## 4. Verification Checklist & Priority Mapping for Wave 2 / Wave 3

| # | Module | Exact Key Constants Verified | Loft Determinism Safe? | Immediate Target |
|---|---|---|---|---|
| **1** | `ines_optics.wgsl` | `0.392`, `5.75`, `[0.48, 0.92]`, `0.60`, `2.95`, `0.84`, `7.6`, `0.38`, `0.09`, `2.08`, `4.6`, `lipA2: 0.011/0.014/0.066/0.53`, `2.35`, `9.0` | **Yes** when using `textureSampleLevel(base_lod + 2.95)` + analytic/baked `normal_var` | Wave 1.2 dark-skin anti-ashy & rational clip |
| **2** | `cornea_lid_flag.wgsl` | `14.15`, `8.0`, `7.27`, `0.41`, `7.05`, `1.376/1.336`, `5.31`, `0.0195`, `p=2.4`, `0.304/0.294`, `0.61/0.175`, `1.74`, `320`, `0.375`, `0.78`, `0.14`, `0.86`, `42.0` | **Yes** (replace `fwidth` iris/vessel AA w/ analytic pixel footprint) | Wave 1.6 catchlight & Wave 2 `lidContact` |
| **3** | `oral_light.wgsl` | `33` lip pts, `17` incisal pts, `0.55`, `0.36`, `0.66` (`~60` LOC) | **Yes** (0 derivatives, 0 textures) | Wave 2.3 open-mouth / laugh realism |
| **4** | `auricle_sss.wgsl` | `768²` / `1536²`, `lod=2.53`, `exp(-[0.205, 0.394, 0.599]*max(1.75,d)) * [0.369, 0.215, 0.13]`, `0.88`, `pow(N·H, 49)`, `2.03/1.58/1.11` | **Yes** (uses explicit `textureSampleLevel`) | Wave 2/3 ear translucency & hair shadow |
| **5** | `fold_pair_lid_grain.wgsl` | `0.79`, `-0.42`, `1.48`, `-1.71`, `0.32 mm`, `-0.245`, `1.24`, `1.12`, `0.49`, `0.18`, `2.12`, `0.88` | **Yes** (finite-diff analytic height, explicit mip bias) | Wave 3 dynamic wrinkles & blink grain |

### Key Implementation Gotchas
1. **Linear HDR vs. sRGB domain:** Inés applies `sideLight` (`tanh(brightness * 5.75)`) in sRGB SH space and `film.ts` rational clip (`x / (1 + 4.6 * x)`) in linear specular space; keep `film_spec_add` strictly in linear HDR before tone mapping, and expose the `5.75` luma slope as a uniform if converting `sh` from linear HDR irradiance.
2. **Don't double-count `openpbr_fold_slope_variance`:** Inés's `ma2` operates on GGX `alpha = r^2`, whereas `openpbr.wgsl` takes `roughness = r` and computes `r_eff^4 = r^4 + 0.5 * slope_var_trace` (`alpha_eff^2 = alpha^2 + 0.5 * trace`). Multiply an `alpha^2`-space delta (like `0.38 * normalVariance`) by `2.0`, or raw slope variance `(var(sx) + var(sy))` by `4.0`, when feeding `openpbr_fold_slope_variance`.
3. **Closed-lip fallback in `oral_light.wgsl`:** When upper/lower lip rim bands touch (`band.x <= band.y`), `vis_hi * vis_lo` smoothly drops interior lighting toward `0` without dividing by zero. Ensure `lip_rim` and `incisal` arrays are sorted strictly monotonically in head-local `x_mm`.
4. **No `1-ACTOR` bakes ported:** Exclude `skin_dc_4k.png`, `skin_sh2_512.bin`, `track4_expr_uv_k16.bin`, `track4_hair.spz`, jaw blue-spill patches, and `NoToneMapping` sRGB composite hacks.
