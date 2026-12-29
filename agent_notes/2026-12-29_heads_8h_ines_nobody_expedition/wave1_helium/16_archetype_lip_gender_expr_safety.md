# 16 — Multi-Race Lip Vermilion, Female/Elder Craniofacial Dimorphism & Eyelid-Aperture Expression Safety

**Author:** Helium-H16 (Multi-Race Lip Vermilion, Female/Elder Craniofacial & Expression-Safety Specialist)  
**Expedition:** 8-Hour Human Heads Expedition (`wave1_helium`)  
**Code Status:** Read-only on repo code (`0` `.rs`/`.loft`/`.wgsl` files modified; `0` GPU runs). All new WGSL modules below belong in `stdlib/` (`0 LOC` in `crates/`).  
**Target Directory Note:** `stdlib/character/` does **not** exist on disk yet; proposed paths below (`stdlib/character/{lip_vermilion,macro_anatomy,lid_aperture_guard}.wgsl`) are recommended additions alongside existing `stdlib/materials/openpbr.wgsl` and `stdlib/domains/skin_eyes.wgsl`.

**Primary Sources Audited (Read-Only):**
- [`13_skyrim_max_handoff_lessons.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/13_skyrim_max_handoff_lessons.md)
- [`06_ines_complete_technique_study.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_nobody_deep_study/06_ines_complete_technique_study.md) (`web/film.ts:L46450–46503`)
- [`08_ines_optics_oral_ear_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/08_ines_optics_oral_ear_spec.md)
- [`gnm_face_unified.wgsl`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/hero/loft_out/aaa_hero_unified/gnm_face_unified.wgsl#L364-L388) (`bioskin_reflectance`, line 1076 lip formula)
- [`hero/person.py`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/hero/person.py#L51-L53), [`hero/fit_color.py`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/hero/fit_color.py), [`hero/skin_color.json`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/hero/skin_color.json)
- [`people/people.py`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/people/people.py), [`people/cast.txt`](file:///Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/people/cast.txt)
- Direct NumPy measurements over `gnm_head.npz` (`17,821` verts, `383` expressions), `Rest_{human,marta,tobias,bram}.bin`, and all `Expr_*.bin` files in `skyrim_max/output/human-plan/experiments/hero/loft_out/aaa_hero_unified/tables/`.

> [!NOTE]
> **Provenance Correction (`Tobias` vs `Bram`):** In `person.py:51-53` and `cast.txt`, `tobias` is actually configured as `Man, 19, gaunt, skin='fairest'` (`brown = 0.081`), while `bram` is `Man, 45, heavy, skin='dark'` (`brown = 0.346`). **Both** identities fail under the legacy lip shader (`gnm_face_unified.wgsl:1076`): Tobias has `ΔE = 2.4` vs cheek (`#c19588`), Bram has `ΔE = 2.0` vs cheek (`#745042`), and deep Fitz VI has `ΔE = 1.8` — while naive `0.56×` melanin scaling turns dark lips bright peach/orange (`ΔL* = +13.2`, `h = 40.5°–47.6°`). The unified dual-compartment model in §1 fixes **all** Fitzpatrick types I–VI simultaneously.

---

## Executive Summary of Verified Root Causes & Fixes

| Partner Bug | Measured Root Cause (Verified on Data) | Quantitative Solution |
|---|---|---|
| **1. Lips match cheek OR turn orange** | Legacy `gnm_face_unified.wgsl:1076` collapses lip-cheek contrast to **`ΔE = 1.8–2.4`** on Fitz I (`Tobias`), V+ (`Bram`), and VI; naive `0.56×` melanin scaling jumps dark lips **`+11.3 to +13.7 L*` brighter** at orange hue `h = 40.5°–47.6°`. | **Dual-compartment upper/lower vermilion chromophore model** (§1): upper lip retains/raises eumelanin (`1.20–1.34×` cheek on Fitz V–VI, cool plum-umber) while lower lip has thinner SC (`2.8 mm`), elevated arterialized capillary Hb, Q-band green-dip, and dual-lobe wet sheen. **All Fitz I–VI achieve `ΔE = 7.7–12.8`, `h ≤ 35.1°`, and `ΔL*(U−L) = -7.4 to -11.9` on Fitz V–VI.** |
| **2. Marta (74F) reads as a man** | Measured directly on `Rest_marta.bin`: **`go/zy = 0.883`** (wider/squarer jaw than **all three men**: Human `0.872`, Bram `0.855`, Tobias `0.829`), **`brow-sel_z = -2.4 mm`** (virtually identical to Bram's **`-2.1 mm`**, `+7.7 mm` heavier than Tobias's `-10.1 mm`), plus age-lengthened `15.0 mm` philtrum. | **Rest-space mesoscale `csm_eval_macro_anatomy`** (§2): continuous sexual-dimorphism (`fem ∈ [-1, +1]`) + age (`age_01 ∈ [0, 1]`) offsets applied in GNM rest mm **before** expressions/LBS — softening supraorbital brow/glabella, tapering gonial jaw (`go/zy → 0.78–0.83`), raising malar arch, refining chin width, while `rim_guard` protects eye/lip/ear seams. |
| **3. Big grins half-shut Tobias's eyes** | Measured directly on `Expr_x_grin.bin`: **`d_up = -2.54 mm` (72.8%!)**, **`d_lo = +0.96 mm` (27.2%)**, total `d_gap = -3.49 mm`. Tobias starts with the narrowest rest fissure (**`7.47 mm`** vs Bram `9.83 mm`), so unscaled additive `Expr_x_grin` leaves only **`3.98 mm` (53%)**! | **Per-identity `eval_eyelid_safe_expr` aperture clamp** (§3): decouples voluntary blink from parasitic upper-lid drop inside `AU6+AU12`, scales upper-lid drop by `rest_gap / 9.0 mm`, preserves authentic Duchenne lower-lid raise + crow's-feet squeeze, enforces hard floor **`≥ 72%` of rest aperture** during non-blink grins (`≥ 5.38 mm` on Tobias), and smoothly releases under `blink_drive > 0.08` so full blinks still seal cleanly. |

---

## 1. Multi-Race Dual-Compartment Lip Vermilion Chromophore Model (Fitzpatrick I–VI)

### 1.1 Exact Root-Cause Audit of Legacy Shader (`gnm_face_unified.wgsl:1076`)

Legacy code:
```wgsl
// gnm_face_unified.wgsl:1076 (FAILS on both Fitz I and Fitz V-VI)
let lip_human = bioskin_reflectance(
    brown_eff * mix(0.56, mix(0.56, 0.90, smoothstep(0.18, 0.34, base_brown)), sk_on),
    red_eff * 0.52,
    clamp(blood_eff + 0.36, 0.36, 0.94),
    oxygen_eff * 0.95,
    4.0,
    0.0
);
albedo = mix(albedo, mix(lip_human, lip_orc, orc * 0.80), lip_w * 0.82 * (1.0 - 0.35 * smoothstep(0.30, 0.80, age_cfg)));
```

Three physical failures occur simultaneously:
1. **No upper-vs-lower compartment split:** Treats upper and lower vermilion identically even though Fitzpatrick IV–VI lips show pronounced physiological divergence (upper lip noticeably darker, cooler plum-umber; lower lip lighter, more translucent, richer capillary hemoglobin).
2. **Beer–Lambert orange trap:** Using fitted melanin `σ_m = (18.51, 22.19, 25.44)` + Hb `σ_hb = (6.45, 17.16, 10.53)` attenuates Blue far more than Red, and `epi_floor = (0.0540, 0.0322, 0.0228)` itself has orange hue `h ≈ 30°`. Under naive `0.56×` melanin scaling on dark skin:
   - **Fitz V (Brown):** Cheek `L* = 46.7, h = 54.9°` → Naive lip **`L* = 58.0 (+11.3!), h = 47.6°`** (`#ab8272`, peach-tan).
   - **Fitz V+ (Bram):** Cheek `L* = 37.5, h = 46.6°` → Naive lip **`L* = 50.7 (+13.2!), h = 40.5°`** (`#9a6e62`, salmon-orange).
   - **Fitz VI (Deep):** Cheek `L* = 30.0, h = 50.5°` → Naive lip **`L* = 43.6 (+13.7!), h = 43.9°`** (`#865e50`, rust-orange).
3. **Over-clamping melanin toward `0.90×` collapses contrast to cheek:** To hide the orange trap, the partner pushed `lip_brown` back up to `0.90 × brown_eff`, leaving `ΔE = 2.0` on Bram and `1.8` on Fitz VI. Meanwhile, `lip_w * 0.82` + `age` fade diluted fair Tobias down to `ΔE = 2.4`.

### 1.2 Numerically Verified Fitzpatrick I–VI Comparison Table

All values computed via exact linear sRGB → XYZ (D65) → CIELAB using `hero/skin_color.json` fitted constants (`dermis = [0.8030, 0.5683, 0.4440]`, `melanin = [18.5113, 22.1943, 25.4390]`, `epi_floor = [0.0540, 0.0322, 0.0228]`):

| Archetype (`brown, blood, age`) | Cheek (`L*, h°, hex`) | Old Bug `ΔE, h°` | **New Upper** (`L*, ΔE, h°, hex`) | **New Lower** (`L*, ΔE, h°, hex`) | `ΔL*(U−L)` |
|---|---|---|---|---|---|
| **Fitz I — Tobias** (`0.081, 0.501, 19`) | `L*65.5, 43.0° #c19588` | `ΔE=2.4, 36.6°` | `L*64.2, ΔE=9.1, 24.0° #c98c8b` | `L*63.4, ΔE=12.2, 19.8° #cb888a` | `+0.8` |
| **Fitz II — Fair** (`0.133, 0.392, 30`) | `L*60.9, 47.6° #b38a7a` | `ΔE=4.0, 40.4°` | `L*62.1, ΔE=9.0, 27.5° #c28883` | `L*62.1, ΔE=12.2, 22.4° #c58585` | `0.0` |
| **Fitz III — Marta** (`0.180, 0.274, 74`) | `L*56.6, 51.5° #a67f6e` | `ΔE=5.9, 44.2°` | `L*60.9, ΔE=8.0, 35.1° #ba877d` | `L*62.0, ΔE=10.8, 29.7° #c08882` | `-1.1` |
| **Fitz IV — Olive** (`0.225, 0.320, 30`) | `L*51.2, 51.2° #987260` | `ΔE=6.3, 44.5°` | `L*53.9, ΔE=9.0, 31.0° #a9736d` | `L*57.0, ΔE=12.8, 26.3° #b67976` | `-3.1` |
| **Fitz V — Brown** (`0.279, 0.144, 30`) | `L*46.7, 54.9° #8a6754` | `ΔE=3.9, 50.0°` | `L*45.2, ΔE=8.4, 33.3° #8f5f57` | `L*52.6, ΔE=12.1, 30.9° #a76f69` | `-7.4` |
| **Fitz V+ — Bram** (`0.346, 0.724, 45`) | `L*37.5, 46.6° #745042` | **`ΔE=2.0, 45.1°`** | `L*30.8, ΔE=9.0, 29.2° #663e3a` | `L*42.6, ΔE=9.4, 31.4° #8c5750` | **`-11.9`** |
| **Fitz VI — Deep** (`0.480, 0.550, 30`) | `L*30.0, 50.5° #5d4033` | **`ΔE=1.8, 48.4°`** | `L*21.0, ΔE=11.6, 25.0° #472b2a` | `L*32.0, ΔE=7.7, 34.4° #6b4039` | **`-11.0`** |

**Verified Properties:**
- Every single Fitzpatrick type I–VI passes **`ΔE ≥ 7.7`** against cheek skin (up to `12.8`), eliminating the match-to-cheek defect on both fair **Tobias** and dark **Bram / Fitz VI**.
- **Zero orange hues:** all upper lips sit cleanly in `h ∈ [24.0°, 35.1°]` (rose on fair → cool plum-umber on Fitz V–VI); all lower lips sit in `h ∈ [19.8°, 34.4°]`.
- **Upper/lower physiological divergence** scales smoothly from `+0.8 L*` (Fitz I) → `-3.1` (Fitz IV) → **`-7.4` to `-11.9 L*` (Fitz V–VI)**.
- **Age realism (Porcheron 2013):** Marta (`74F`) retains natural age-reduced redness without vanishing into cheek skin.

### 1.3 GNM Mask Contract (Topology-Attached, Zero Hardcoded UVs)

From verified `gnm_head.npz` vertex groups:
- `upper_lip`: **`145` verts** (`y ∈ [230.5, 240.5] mm`, `x ∈ [-24.1, 24.3] mm`, `z ∈ [117.2, 134.8] mm`).
- `lower_lip`: **`145` verts** (`y ∈ [223.3, 232.9] mm`, `x ∈ [-24.3, 24.5] mm`, `z ∈ [117.3, 133.9] mm`).
- Pack `is_upper` (`1.0` on `upper_lip`, `0.0` on `lower_lip`, `0.5` along the commissure seam smoothed 1-ring) into the existing vertex/atlas mask without allocating a new table slot! (Remember `13_skyrim_max_handoff_lessons.md` §2.3: never hijack an existing `TissueZone` / `tear_mask` slot.)
- `lip_w = saturate(max(tbase.w, vertex_lip_mask))` (`[0, 1]`).

### 1.4 WGSL-Ready Implementation (`stdlib/character/lip_vermilion.wgsl`)

Integrates directly with Loft's existing `bioskin_reflectance` constants and Inés's `web/film.ts:L46450–46503` wet vermilion GGX specular + rational soft-clip (`08_ines_optics_oral_ear_spec.md` §1):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Proposed module: stdlib/character/lip_vermilion.wgsl (0 LOC in crates/)
// Dual-compartment (upper vs lower) Fitzpatrick I-VI vermilion chromophore + dual-lobe wet sheen.

const LIP_DERMIS: vec3f = vec3f(0.80297617, 0.56830751, 0.44395875);
const LIP_MEL_SIGMA: vec3f = vec3f(18.511331, 22.194294, 25.438983);
const LIP_EPI_FLOOR: vec3f = vec3f(0.0540, 0.0322, 0.0228);

struct LipParams {
    brown: f32,           // Identity cheek melanin [0.06..0.75] (skin_color.json scale)
    red: f32,             // Identity pheomelanin [0.02..0.35]
    blood: f32,           // Identity dermal blood [0.10..0.90]
    oxygen: f32,          // Arterial oxygenation [0.45..0.90] (nominal 0.70)
    age_01: f32,          // age_years / 100.0
    lip_mel_bias: f32,    // Optional per-person lip melanin override delta [-0.15..+0.20]
    moisture: f32,        // Dynamic moisture / saliva coat [0.0..1.0] (default 0.65 lower, 0.40 upper)
    lip_motion: f32,      // max(JawDrop, LipPucker, LipCornerPuller, UpperLipRaiser) [Ines web/film.ts]
}

struct LipEval {
    albedo: vec3f,        // Linear RGB vermilion base reflectance (no white-roll blend)
    white_roll_gain: f32, // Subtle border multiplier [1.0..1.07] (stronger on dark skin for crisp border)
    wet_alpha2: f32,      // Tight wet-film GGX alpha^2 (matches Ines lipA2 calibration)
    wet_weight: f32,      // Second specular lobe weight (higher on lower lip & wet inner border)
    rough_base: f32,      // Base epidermal lip roughness r = sqrt(alpha) (for OpenPBR)
}

fn lip_bioskin(brown: f32, red: f32, blood: f32, oxygen: f32, thick_mm: f32, eu_bias: f32) -> vec3f {
    let m_tot = clamp(0.006 + 0.345 * pow(clamp(brown, 0.0, 1.0), 1.32), 0.004, 0.42);
    let eu_ratio = clamp(0.74 + 0.24 * (clamp(brown, 0.0, 1.0) - clamp(red, 0.0, 1.0)) + eu_bias, 0.36, 0.98);
    let sigma_mel = LIP_MEL_SIGMA + vec3f(3.2, 0.45, -4.1) * (0.74 - eu_ratio);
    let hb_tot = clamp(0.002 + 0.032 * pow(clamp(blood, 0.0, 1.0), 1.15), 0.001, 0.048);
    let sigma_hb = vec3f(6.4497, 17.1589, 10.5306) + vec3f(-11.5, -1.2, 3.2) * (clamp(oxygen, 0.25, 1.0) - 0.70);
    let thick_f = clamp(thick_mm / 15.0, 0.16, 1.45);
    let e = exp(-m_tot * sigma_mel);
    let d = exp(-hb_tot * sigma_hb * (0.68 + 0.32 * thick_f));
    return clamp(e * LIP_DERMIS * d + LIP_EPI_FLOOR * (vec3f(1.0) - e), vec3f(0.008), vec3f(0.96));
}

// `is_upper` in [0, 1]: 1 = upper lip (GNM upper_lip), 0 = lower lip (GNM lower_lip).
// `inner_wet` in [0, 1]: 1 = wet mucosal inner rim (rolled out during speech/smile), 0 = dry outer border.
// `slope_var_trace`: baked/analytic variance (deterministic) OR (dot(dpdx(N),dpdx(N))+dot(dpdy(N),dpdy(N)))/12.0.
fn eval_vermilion_dual(p: LipParams, is_upper: f32, inner_wet: f32, slope_var_trace: f32) -> LipEval {
    let dark_s = smoothstep(0.16, 0.42, p.brown);
    let deep_s = smoothstep(0.30, 0.60, p.brown);
    let age_desat = 0.28 * smoothstep(0.35, 0.80, p.age_01); // Porcheron 2013

    // 1. Divergent upper vs lower melanin multiplier:
    //    - Fair (Fitz I-II): lower 0.50x, upper 0.62x -> rosy pink even on Tobias (0.081).
    //    - Dark (Fitz V-VI): upper 1.20-1.34x (darker plum-umber), lower 0.80-0.84x (capillary rose-umber).
    let k_lower = 0.50 + 0.30 * dark_s + 0.04 * deep_s;
    let k_upper = 0.62 + 0.58 * dark_s + 0.14 * deep_s;
    let k_mel = mix(k_lower, k_upper, is_upper);
    let lip_brown = clamp(p.brown * k_mel + p.lip_mel_bias, 0.01, 0.96);

    // 2. Suppress pheomelanin (red) and push eumelanin up to prevent orange rotation.
    let lip_red = p.red * mix(0.28, 0.18, is_upper);
    let eu_bias = 0.12 + 0.14 * dark_s + 0.06 * is_upper;

    // 3. Stratum corneum thickness (mm) & superficial capillary hemoglobin:
    //    Lower lip has thinner SC (2.8 mm vs 3.8 mm) and stronger capillary plexus (+0.48 vs +0.32).
    let sc_thick_mm = mix(2.8, 3.8, is_upper);
    let hb_boost = mix(0.48, 0.32, is_upper) * (1.0 - 0.55 * age_desat);
    let lip_blood = clamp(p.blood * (0.72 + 0.28 * (1.0 - age_desat)) + hb_boost, 0.42, 0.98);

    // 4. Arterial (lower) vs slightly venous plum (dark upper) oxygen split.
    let lip_oxy = clamp(
        p.oxygen * (0.98 - 0.16 * is_upper * dark_s) + 0.06 * (1.0 - is_upper) - 0.08 * is_upper * dark_s,
        0.42, 0.92
    );

    var col = lip_bioskin(lip_brown, lip_red, lip_blood, lip_oxy, sc_thick_mm, eu_bias);

    // 5. Capillary Q-band (540-577 nm) green suppression -> rose/plum instead of orange/rust.
    let mu_w = (1.0 - age_desat) * mix(0.95, 0.78 + 0.22 * dark_s, is_upper);
    let q_band = vec3f(1.05, 0.68, 0.95);
    let upper_plum = vec3f(0.80, 0.72, 0.90);
    let tint = mix(q_band, q_band * upper_plum, is_upper * dark_s);
    col = col * (vec3f(1.0) - vec3f(mu_w * 0.58) + tint * (mu_w * 0.58));

    // 6. Cool the orange-biased epi_floor contribution on high melanin (especially upper lip).
    let cool_floor = vec3f(0.78, 0.78, 1.06);
    let cf_w = (0.14 + 0.22 * is_upper) * dark_s;
    col = clamp(col * (vec3f(1.0) - vec3f(cf_w) + cool_floor * cf_w), vec3f(0.008), vec3f(0.96));

    // 7. Dual-lobe wet sheen calibrated to Ines web/film.ts:L46450-46503.
    //    Lower lip rolls outward more when smiling/speaking -> tighter wet GGX highlight!
    let wet_drive = clamp(p.moisture * mix(1.0, 0.62, is_upper) + 0.28 * inner_wet + 0.20 * p.lip_motion * (1.0 - is_upper), 0.0, 1.0);
    let base_a2 = 0.011 + 0.014 * is_upper;                          // [EXACT Ines web/film.ts]
    let wet_alpha2 = base_a2 + min(0.066, 0.53 * 12.0 * max(0.0, slope_var_trace));
    let rough_base = clamp(mix(0.36, 0.48, is_upper) + 0.08 * age_desat - 0.12 * inner_wet, 0.24, 0.62);

    // Subtle pale anatomical white-roll rim highlight (keeps vermilion edge legible on all tones)
    let white_roll_gain = 1.0 + mix(0.045, 0.065, dark_s);
    return LipEval(col, white_roll_gain, wet_alpha2, wet_drive, rough_base);
}

// Deterministic vertical-furrow specular breakup + rational highlight soft-clip (Ines web/film.ts:L46450-46503).
// `relief`: signed groove height normalized by broad lip luma (dual-mip or analytic vertical furrow noise).
fn lip_wet_specular_rolloff(lip_ggx_lin: f32, relief: f32, wet_weight: f32) -> f32 {
    let furrows = clamp(1.0 + 0.83 * tanh(relief * 9.0), 0.22, 1.83); // [EXACT Ines]
    let raw = max(0.0, lip_ggx_lin) * furrows * wet_weight;
    return raw / (1.0 + raw * 2.35);                                  // [EXACT Ines soft-clip]
}

// Blend helper replacing gnm_face_unified.wgsl:1079 (keep full 0.92 vermilion strength so edges stay crisp!)
fn lip_blend_into_skin(cheek_albedo: vec3f, lip: LipEval, lip_w: f32) -> vec3f {
    let white_roll = smoothstep(0.05, 0.26, lip_w) * (1.0 - smoothstep(0.26, 0.58, lip_w));
    let bordered = cheek_albedo * mix(1.0, lip.white_roll_gain, white_roll);
    return mix(bordered, lip.albedo, saturate(lip_w) * 0.92);
}
```

> **Color-Space Note (`08_ines_optics_oral_ear_spec.md` §0):** Loft renders in linear HDR before AgX/portrait tone curve. Tune the `2.35` soft-clip denominator if key-light luminance exceeds Inés's `1.24` linear studio key.

---

## 2. Mesoscale Craniofacial Sexual-Dimorphism & Age Offsets (`csm_eval_macro_anatomy`)

### 2.1 Measured Evidence: Why `Marta (74F)` Read as a Man

Measured directly on `skyrim_max`'s shipped `Rest_*.bin` meshes in GNM millimeter rest space:

| Identity | Sex / Age | Bizygomatic `zy` (mm) | Bigonial `go` (mm) | **`go / zy` Taper Ratio** | **`brow − sellion` Z (mm)** | `glabella − sellion` Z (mm) | `chin − subnasale` Z (mm) | Philtrum (mm) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `human` | Ref | `127.7` | `111.3` | `0.872` | `-3.5` | `+1.0` | `-12.1` | `13.3` |
| **`marta`** | **F, 74** | **`120.3`** | **`106.1`** | **`0.883` (widest!)** | **`-2.4` (heavy!)** | **`+0.4`** | **`-9.2`** | **`15.0`** |
| `tobias` | M, 19 | `118.2` | `98.0` | `0.829` | `-10.1` | `-0.4` | `-4.4` | `15.4` |
| `bram` | M, 45 | `142.0` | `121.5` | `0.855` | `-2.1` | `+0.8` | `-6.1` | `14.2` |

**Diagnosis:**
- **Jaw taper inversion:** Marta's lower jaw (`go/zy = 0.883`) is **proportionally wider and squarer than all three male heads**. Anthropometric female norms sit around **`0.78–0.83`**, male around **`0.85–0.92`**.
- **Supraorbital brow bossing:** Marta's brow projects **`+7.7 mm` further forward** relative to her sellion than Tobias and matches heavy male **Bram (`-2.1 mm` vs `-2.4 mm`)**.
- **Compounded elder cues:** Long philtrum (`15.0 mm`), hollow sub-malar cheeks, flat zygomatic arch, and baldness strip away hair framing cues — small post-hoc tweaks fail because the *underlying skeletal proportions* remain masculine.
- **Warning (`13_skyrim_max_handoff_lessons.md` §2.2):** Do **not** use a GNM-trained gender classifier as a gate — it misclassified **Inés** (unambiguously female) as male. Gate on **explicit anthropometric ratios** + paired blind human review.

### 2.2 Architecture: Apply Before `expression_basis` & `LBS`

`csm_eval_macro_anatomy` runs **once per identity bake** (or as a cheap `17,821`-vert compute pass on rest vertices **before** adding `expression_basis` and running 4-joint LBS):
1. Vertex ordering (`0..17,820`) is **strictly invariant** → all **383 GNM expressions**, `DrapeBasis`, teeth, brows, and lashes transfer with zero remaking.
2. `rim_guard = skin_ext * smoothstep(0.8, 4.8, dist_to_eye_lip_rim_mm)` **zeros displacement on eyelid margins, cornea contact rims, and lip inner-seams** (`people.py:72`).
3. **Ear thickness protection (`people.py:114`):** Never apply independent front/back pushes to `ears` (`1,054` verts); mirror/average any lobe elongation across opposing pinna surfaces so front never punches through back.

### 2.3 WGSL-Ready Implementation (`stdlib/character/macro_anatomy.wgsl`)

Coordinates match verified GNM canonical rest frame (**mm**, `Y` up, `+Z` forward, `+X` subject's left eye):
- `sellion ≈ (0, 307.8, 122)`, `glabella ≈ (0, 322, 125)`, `brow_arch ≈ (±30, 320, 114)`
- `zygoma ≈ (±66, 279, 83)`, `gonion ≈ (±56, 215, 47)`, `chin_corner ≈ (±16, 194, 114)`, `menton ≈ (0, 188, 119)`
- `subnasale ≈ (0, 252.4, 131.8)`, `upper_lip ≈ (0, 239, 133)`, `lobes ≈ (±78, 246, 33)`

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Proposed module: stdlib/character/macro_anatomy.wgsl (0 LOC in crates/)
// Mesoscale craniofacial sexual-dimorphism & age offsets in GNM rest space (mm).
// Applied ONCE to rest_mm BEFORE expression_basis and 4-joint LBS.

struct MacroAnatomyParams {
    fem: f32,           // -1.0 = masculine, 0.0 = neutral, +1.0 = feminine (default 0.0)
    age_01: f32,        // age_years / 100.0 (anchor: 0.30 = 30 yrs zero-offset)
    brow_strength: f32, // Override scale [0.0..2.0], default 1.0
    jaw_strength: f32,  // Override scale [0.0..2.0], default 1.0
    malar_strength: f32,// Override scale [0.0..2.0], default 1.0
    max_disp_mm: f32,   // Jacobian/flip-safety soft clamp in mm (default 9.5 mm)
    _pad0: f32,
    _pad1: f32,
}

fn csm_gauss_seg(p: vec3f, a: vec3f, b: vec3f, sigma_mm: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    let d = p - (a + t * ab);
    return exp(-dot(d, d) / (2.0 * sigma_mm * sigma_mm));
}

fn csm_gauss_seg_sym(p: vec3f, a: vec3f, b: vec3f, sigma_mm: f32) -> f32 {
    let ps = vec3f(abs(p.x), p.y, p.z);
    return csm_gauss_seg(ps, a, b, sigma_mm);
}

// Returns rest-space displacement in MILLIMETERS (multiply by 0.1 for cm Rest_*.bin, 0.001 for meters).
// `rim_guard` in [0, 1]: 0 on eye_sockets / eyes / mouth_sock inner rims, fading to 1 over 4 mm (prevents lid/lip tear).
// `is_ear` in [0, 1]: 1 on ear vertices (use paired front/back smoothing separately for ear lobes).
fn csm_eval_macro_anatomy(
    p_mm: vec3f,
    n_unit: vec3f,
    rim_guard: f32,
    is_ear: f32,
    cfg: MacroAnatomyParams,
) -> vec3f {
    let fem = clamp(cfg.fem, -1.0, 1.0);
    let dec = (clamp(cfg.age_01, 0.18, 0.95) - 0.30) * 10.0; // decades from age 30 [-1.2..+6.5]
    let pos_dec = max(dec, 0.0);
    let side_x = sign(p_mm.x);
    let ps = vec3f(abs(p_mm.x), p_mm.y, p_mm.z);
    var disp = vec3f(0.0);

    // ---- A. SEXUAL DIMORPHISM OFFSETS (symmetric around neutral, mm per |fem|=1.0) ----

    // 1. Supraorbital brow ridge & glabella bossing:
    //    Feminine: -3.2 mm posterior bossing reduction + +1.0 mm softer lateral arch lift.
    //    Masculine: +3.2 mm heavier brow ridge, -0.8 mm lower glabellar shelf.
    let w_brow_inner = csm_gauss_seg_sym(p_mm, vec3f(6.0, 319.0, 120.0), vec3f(25.0, 322.0, 118.0), 8.5);
    let w_brow_outer = csm_gauss_seg_sym(p_mm, vec3f(25.0, 322.0, 118.0), vec3f(48.0, 314.0, 102.0), 9.0);
    let w_glabella   = csm_gauss_seg(p_mm, vec3f(0.0, 312.0, 123.0), vec3f(0.0, 324.0, 125.0), 9.5);
    let brow_z = (-3.2 * w_brow_inner - 2.2 * w_brow_outer - 1.8 * w_glabella) * fem * cfg.brow_strength;
    let brow_y = (1.1 * w_brow_outer + 0.5 * w_brow_inner) * fem * cfg.brow_strength;
    disp += vec3f(0.0, brow_y, brow_z);

    // 2. Forehead slope (subtle upright feminine brow-to-frontal vs sloping masculine forehead):
    let w_front = csm_gauss_seg(p_mm, vec3f(0.0, 340.0, 118.0), vec3f(0.0, 372.0, 96.0), 26.0)
                * smoothstep(70.0, 105.0, ps.z);
    disp += vec3f(0.0, 0.0, 1.8 * w_front * fem * cfg.brow_strength);

    // 3. Bigonial jaw corner width & mandibular angle taper (drives go/zy from 0.883 -> ~0.81!):
    //    Feminine: -5.4 mm medial taper + +2.0 mm softer vertical angle lift + -1.2 mm posterior tuck.
    let w_gonion = csm_gauss_seg_sym(p_mm, vec3f(50.0, 212.0, 56.0), vec3f(58.0, 224.0, 42.0), 15.0);
    let w_ramus  = csm_gauss_seg_sym(p_mm, vec3f(44.0, 200.0, 74.0), vec3f(54.0, 214.0, 52.0), 14.0);
    let jaw_x = (-5.4 * w_gonion - 2.6 * w_ramus) * fem * cfg.jaw_strength * side_x;
    let jaw_y = (2.0 * w_gonion + 1.1 * w_ramus) * fem * cfg.jaw_strength;
    let jaw_z = (-1.2 * w_gonion) * fem * cfg.jaw_strength;
    disp += vec3f(jaw_x, jaw_y, jaw_z);

    // 4. Chin squareness vs pointed feminine taper (without lengthening face!):
    let w_chin_lat = csm_gauss_seg_sym(p_mm, vec3f(14.0, 195.0, 113.0), vec3f(22.0, 199.0, 108.0), 8.5);
    let w_chin_mid = csm_gauss_seg(p_mm, vec3f(0.0, 189.0, 118.0), vec3f(0.0, 198.0, 120.0), 8.5);
    disp += vec3f(-2.5 * w_chin_lat * fem * cfg.jaw_strength * side_x, 0.0,
                  (-1.0 * w_chin_lat + 0.6 * w_chin_mid) * fem * cfg.jaw_strength);

    // 5. Zygomatic / malar arch height & prominence (counterbalances narrower jaw -> heart/oval ratio):
    //    Feminine: +2.4 mm higher, fuller lateral-anterior malar pad + +1.4 mm lateral zygoma lift.
    let w_malar = csm_gauss_seg_sym(p_mm, vec3f(34.0, 276.0, 108.0), vec3f(54.0, 282.0, 86.0), 13.0);
    let w_zyg   = csm_gauss_seg_sym(p_mm, vec3f(54.0, 280.0, 84.0), vec3f(67.0, 281.0, 68.0), 11.0);
    disp += vec3f(1.6 * w_zyg * fem * cfg.malar_strength * side_x,
                  1.4 * w_malar * fem * cfg.malar_strength,
                  2.4 * w_malar * fem * cfg.malar_strength);

    // 6. Nasal dorsum & tip refinement (softer bridge on female; preserves authored hooked-nose deltas):
    let w_bridge = csm_gauss_seg(p_mm, vec3f(0.0, 298.0, 126.0), vec3f(0.0, 280.0, 134.0), 7.5);
    let w_alar   = csm_gauss_seg_sym(p_mm, vec3f(15.0, 261.0, 126.0), vec3f(19.0, 264.0, 122.0), 5.5);
    disp += vec3f(-0.9 * w_alar * fem * side_x, 0.6 * w_alar * fem, -1.1 * w_bridge * fem);

    // 7. Neck taper (subtle sternocleidomastoid width separation):
    let w_neck = (1.0 - smoothstep(145.0, 190.0, p_mm.y)) * smoothstep(-20.0, 40.0, ps.z);
    disp += vec3f(-2.8 * w_neck * fem * side_x, 0.0, -1.4 * w_neck * fem);

    // ---- B. AGE-COUPLED SOFT-TISSUE OFFSETS (decades after age 30, subtle & flip-safe) ----
    // Note: keep magnitude gentle when age_01 ~ 0.74 (pos_dec = 4.4) so elder faces age gracefully.
    let w_hood    = csm_gauss_seg_sym(p_mm, vec3f(20.0, 312.0, 114.0), vec3f(43.0, 311.0, 102.0), 5.5);
    let w_bags    = csm_gauss_seg_sym(p_mm, vec3f(20.0, 290.0, 113.0), vec3f(42.0, 290.0, 104.0), 5.2);
    let w_trough  = csm_gauss_seg_sym(p_mm, vec3f(18.0, 285.0, 115.0), vec3f(36.0, 281.0, 109.0), 5.0);
    let w_jowl    = csm_gauss_seg_sym(p_mm, vec3f(36.0, 206.0, 88.0),  vec3f(50.0, 214.0, 68.0), 11.0);
    let w_temple  = csm_gauss_seg_sym(p_mm, vec3f(60.0, 326.0, 76.0),  vec3f(65.0, 314.0, 64.0), 13.0);
    let w_philtr  = csm_gauss_seg(p_mm, vec3f(0.0, 241.0, 132.0), vec3f(0.0, 250.0, 132.0), 9.0);
    let w_submal  = csm_gauss_seg_sym(p_mm, vec3f(42.0, 246.0, 96.0),  vec3f(50.0, 258.0, 88.0), 12.0);

    // Gentle per-decade soft-tissue drift (attenuated gently above 65 so 80s don't over-collapse)
    let age_t = min(pos_dec, 3.8) + 0.35 * max(pos_dec - 3.8, 0.0);
    disp += vec3f(0.0, -0.35 * w_hood * age_t, 0.22 * w_hood * age_t);     // Upper-lid hooding
    disp += vec3f(0.0, -0.15 * w_bags * age_t, 0.28 * w_bags * age_t);     // Suborbital pad
    disp += -n_unit * (0.20 * w_trough * age_t);                           // Tear trough hollow
    disp += vec3f(0.0, -0.42 * w_jowl * age_t, 0.30 * w_jowl * age_t);     // Mild jowl descent
    disp += -n_unit * (0.45 * w_temple * age_t);                           // Temporal hollowing
    disp += -n_unit * (0.30 * w_submal * age_t * (1.0 - 0.3 * max(fem, 0.0))); // Softened cheek loss on elder F
    disp += vec3f(0.0, -0.25 * w_philtr * age_t, 0.0);                     // Mild philtrum elongation

    // Mask out eye-lid margins, lip seams, and ears (ear thickness handled by paired front/back pass!)
    disp *= rim_guard * (1.0 - is_ear);

    // Smooth soft-cap preventing extreme combined fem + age + sculpted deltas from folding triangles
    let len = length(disp);
    if len > 1e-6 {
        let max_d = max(cfg.max_disp_mm, 1.0);
        disp *= (max_d * tanh(len / max_d)) / len;
    }
    return disp;
}
```

> **Predicted Quantitative Shift on `Marta (74F, fem = +1.0, age_01 = 0.74)`:**
> - `go/zy`: **`0.883` → `~0.805`** (squarely inside female anthropometric `[0.78, 0.83]`).
> - `brow − sellion` Z: **`-2.4 mm` → `~-5.6 mm`** (softened orbital rim, matching female profile).
> - `malar` cheek arch lifted `+1.4 mm` Y / `+2.4 mm` Z to restore feminine heart/oval midface balance without erasing Marta's authored hooked nose or age lines.
> - **Remember:** pair with soft feminine hairline/volume (Wave 2 hair lane) — `13_skyrim_max_handoff_lessons.md` §2.1 notes hair framing is the second half of elder-female gender perception.

---

## 3. Eyelid-Aperture Preservation Clamp (`AU6 + AU12` / Grin Safety)

### 3.1 Measured Evidence: Why Big Grins Half-Shut Tobias's Eyes

Measured directly on `gnm_head.npz` central 3-vertex eyelid apex bands (left eye center `[30.84, 303.13, 104.71] mm`) across all shipped `Rest_*.bin` and `Expr_*.bin` tables:

| Identity | Rest Aperture `gap_0` (mm) | `Expr_x_grin` (`d_up = -2.54`, `d_lo = +0.96`) | Remaining % | **With §3.2 Clamp** |
|---|---:|---:|---:|---:|
| `human` | `9.06` | `5.57 mm` | `61%` | **`≥ 6.52 mm` (72%)** |
| **`tobias`** | **`7.47` (narrowest!)** | **`3.98 mm`** | **`53%` (half-shut!)** | **`≥ 5.38 mm` (72%)** |
| `marta` | `8.95` | `5.45 mm` | `61%` | **`≥ 6.44 mm` (72%)** |
| `bram` | `9.83` | `6.34 mm` | `64%` | **`≥ 7.08 mm` (72%)** |

**Key Structural Discovery:**
In `Expr_x_grin.bin`, **`72.8%`** of the aperture loss (`-2.54 mm` of `-3.49 mm`) comes from the **upper lid dropping downward**, while only `27.2%` (`+0.96 mm`) comes from the authentic Duchenne **AU6 lower-lid orbicularis raise**! Applying that fixed `-3.49 mm` vector to Tobias (whose rest fissure is already `24%` narrower than Bram's) collapses his visible eye by **47%**, making a grin look drowsy/squinting.

*(Note: on the raw `eye_sockets` band, `Expr_human_blink` measures `2.81 mm` residual only because inner-socket vertices sit just behind the outer tarsal lash margin; blink seal itself is guaranteed by `eyelid_cornea` / `CorneaLUT` + Inés's `lid-sweep.bin` forward quadratic-Z arc.)*

### 3.2 Design Principle: Decouple Voluntary Blink from Smile/AU6 Upper-Lid Drop

1. **Measure per-identity rest aperture** `rest_gap_mm[side]` (`side ∈ {L, R}`) once at head bake (using the 3 central upper & lower tarsal-margin vertices above/below the eye sphere center).
2. **Compute exact raw expression aperture delta** `(d_up_raw, d_lo_raw)` along head-local `+Y` at those same central apexes.
3. **Separate voluntary blink/tight-squint** (`blink_drive ∈ [0, 1]`, sourced from the blink rig channel or AU43/AU45/winking weights; **`0.0` during open-eyed smiles/grins**!).
4. **Scale & clamp non-blink closure proportionally:**
   - **Lower lid (authentic AU6 Duchenne smile!):** scale by `s_lo = clamp(rest_gap_mm / 9.0, 0.72, 1.15)` and cap upward lift at **`min(0.22 * rest_gap_mm, 1.90 mm)`** so big grins still show joyful lower-lid raise + **crow's-feet squeeze**!
   - **Upper lid (parasitic smile drop!):** scale by `s_up = (rest_gap_mm / 9.0)^1.25` **AND** enforce hard minimum fissure floor **`min_gap_mm = min_open_frac * rest_gap_mm`** (`min_open_frac = 0.72` default for grins; `0.65` max squint allowance on fierce snarls). Any excess parasitic `d_up < 0` is counter-lifted cleanly across a smooth upper-lid orbital falloff `w_upper_lid(v)` (zero crease kinking!).
5. **Blink Override:** Multiply the counter-lift by `(1.0 - smoothstep(0.08, 0.25, blink_drive))` so **100% of blinks still seal to `0.0 mm²`**.
6. **Preserve lateral crow's-feet squeeze:** Feed the original **unclamped** `au6_drive` into the fold/wrinkle shader's lateral canthus squeeze so smiles stay genuine and warm even with bright, open eyes!

### 3.3 WGSL-Ready Implementation (`stdlib/character/lid_aperture_guard.wgsl`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Proposed module: stdlib/character/lid_aperture_guard.wgsl (0 LOC in crates/)
// Per-identity palpebral-fissure preservation during AU6+AU12 smiles/grins.
// Runs in the rig compute pass immediately AFTER expression_basis sum and BEFORE eyelid_cornea.

struct LidApertureGuard {
    rest_gap_l_mm: f32,    // Identity rest central tarsal gap, left eye (mm; ref 9.06, Tobias 7.47)
    rest_gap_r_mm: f32,    // Identity rest central tarsal gap, right eye (mm)
    d_up_raw_l_mm: f32,    // Raw expr upper-lid central apex dy (mm, negative = closing)
    d_lo_raw_l_mm: f32,    // Raw expr lower-lid central apex dy (mm, positive = raising AU6)
    d_up_raw_r_mm: f32,
    d_lo_raw_r_mm: f32,
    blink_l: f32,          // Voluntary blink / AU43 / AU45 weight [0..1] (0 during open-eyed smile)
    blink_r: f32,
    min_open_frac: f32,    // Hard minimum fraction of rest gap in non-blink smiles (default 0.72)
    lower_cap_frac: f32,   // Max authentic AU6 lower-lid rise as fraction of rest gap (default 0.22)
    au6_raw_l: f32,        // Pass-through unclamped AU6 cheek-raiser weight for crow's-feet folds
    au6_raw_r: f32,
}

// Compute the corrective vertical shift (mm) for ONE eye's upper & lower lid margin.
// Returns vec2f(corr_up_mm, corr_lo_mm) to add onto the deformed lid-region vertices.
fn lid_aperture_correction_mm(
    rest_gap_mm: f32,
    d_up_raw_mm: f32,
    d_lo_raw_mm: f32,
    blink_w: f32,
    min_open_frac: f32,
    lower_cap_frac: f32,
) -> vec2f {
    // Release completely during voluntary blink / AU45 / wink so blinks seal to 0.0 mm^2!
    let guard_on = 1.0 - smoothstep(0.08, 0.25, clamp(blink_w, 0.0, 1.0));
    if guard_on <= 1e-4 {
        return vec2f(0.0);
    }

    let gap0 = max(rest_gap_mm, 3.0);
    let scale_lo = clamp(gap0 / 9.0, 0.72, 1.15);

    // 1. Keep authentic Duchenne lower-lid rise, scaled proportionally and capped softly.
    let lo_target = min(max(d_lo_raw_mm, 0.0) * scale_lo, min(lower_cap_frac * gap0, 1.90));
    let corr_lo = select(0.0, lo_target - d_lo_raw_mm, d_lo_raw_mm > 0.0);

    // 2. Compute remaining budget for upper-lid drop above the hard fissure floor.
    let min_gap = clamp(min_open_frac, 0.55, 0.90) * gap0;
    let lo_final = d_lo_raw_mm + corr_lo;
    let max_up_drop = max(0.0, (gap0 - lo_final) - min_gap);

    // 3. Scale parasitic upper-lid drop gently by (gap0 / 9.0)^1.25 AND clamp to floor.
    let scale_up = clamp(pow(gap0 / 9.0, 1.25), 0.58, 1.10);
    let up_target = select(
        d_up_raw_mm,
        -min(abs(d_up_raw_mm) * scale_up, max_up_drop),
        d_up_raw_mm < 0.0
    );
    let corr_up = up_target - d_up_raw_mm;

    return vec2f(corr_up, corr_lo) * guard_on;
}

// Per-vertex application in rig compute pass (in millimeters; multiply by 0.1 for cm, 0.001 for m).
// `w_upper_lid`, `w_lower_lid` in [0, 1]: smooth orbital weights peaking at central tarsal margin,
// fading smoothly to 0 at medial/lateral canthi (prevents tearing corners) and above brow / below malar.
fn apply_lid_aperture_guard_mm(
    side_right: bool,       // false = left eye (+X), true = right eye (-X)
    w_upper_lid: f32,
    w_lower_lid: f32,
    g: LidApertureGuard,
) -> vec3f {
    let corr = select(
        lid_aperture_correction_mm(g.rest_gap_l_mm, g.d_up_raw_l_mm, g.d_lo_raw_l_mm, g.blink_l, g.min_open_frac, g.lower_cap_frac),
        lid_aperture_correction_mm(g.rest_gap_r_mm, g.d_up_raw_r_mm, g.d_lo_raw_r_mm, g.blink_r, g.min_open_frac, g.lower_cap_frac),
        side_right
    );
    let dy_mm = corr.x * clamp(w_upper_lid, 0.0, 1.0) + corr.y * clamp(w_lower_lid, 0.0, 1.0);
    return vec3f(0.0, dy_mm, 0.0);
}
```

**Trace on `Tobias` (`rest_gap = 7.47 mm`) with `Expr_x_grin` (`d_up = -2.54 mm, d_lo = +0.96 mm, blink = 0`):**
- `lo_target = min(0.96 * 0.83, min(1.64, 1.90)) = +0.80 mm` (`corr_lo = -0.16 mm`).
- `min_gap = 0.72 * 7.47 = 5.38 mm`.
- `max_up_drop = (7.47 - 0.80) - 5.38 = 1.29 mm`.
- `scale_up = (7.47/9.0)^1.25 = 0.793`; `|-2.54 * 0.793| = 2.01 mm > 1.29 mm` → clamped to **`up_target = -1.29 mm`** (`corr_up = +1.25 mm`).
- **Resulting grin fissure:** `7.47 - 1.29 - 0.80 =` **`5.38 mm` (`72.0%` open!)** — up from **`3.98 mm` (`53%`)**, while keeping `+0.80 mm` authentic lower-lid Duchenne smile lift and **100% unclamped crow's-feet squeeze**!
- *(Note: `corr_up = +1.25 mm` is applied BEFORE `eyelid_cornea` / `lidContact`, so the lid glides cleanly on the `12.67 mm` globe surface with zero eyeball poke-through.)*

---

## 4. Pipeline Order, Slot Safety & Quantitative Falsification Gates

### 4.1 Execution Order (Zero Rust Core Changes — `0 LOC` in `crates/`)
1. **Identity Bake (CPU/One-shot):** Base GNM template → identity solver → **`csm_eval_macro_anatomy`** (§2, rest mm, `rim_guard`, ear thickness preservation) → record `rest_gap_{l,r}_mm` for §3.
2. **Per-Frame Rig Compute:** Sum `expression_basis` → **`apply_lid_aperture_guard_mm`** (§3, before `eyelid_cornea`!) → `eyelid_cornea` / `lidContact` → 4-joint LBS.
3. **Per-Frame Skin Fragment:** `bioskin_reflectance` → **`eval_vermilion_dual` + `lip_blend_into_skin`** (§1) → single-pass Burley SSS + OpenPBR GGX + `lip_wet_specular_rolloff` (§1.4).
4. **Slot Hygiene (`13_skyrim_max_handoff_lessons.md` §2.3):** Store `is_upper` in the lip mask channel or a dedicated vertex byte — **never** overload `TissueZone` row 0 or the tear/scar slot.

### 4.2 Measurable Pass / Fail Gates

| Area | Gate Metric | Threshold (PASS) | Test Cast |
|---|---|---|---|
| **Lip vs. cheek contrast** | CIELAB `ΔE76` (upper & lower vs cheek) | **`≥ 7.0`** on all Fitz I–VI | Tobias (I), Marta (III), Bram (V+), Fitz VI |
| **No orange lips** | CIELAB hue angle `h°` | **`≤ 36.0°`** (upper & lower, Fitz I–VI) | Same + `0.56×` naive regression check |
| **Dark-skin upper/lower split** | `ΔL*(upper − lower)` | **`≤ -6.0`** on Fitz V–VI | Fitz V, Bram (V+), Fitz VI |
| **Lip wet sheen** | Neutral & smile side-light close-up | Dual-lobe lower highlight with vertical furrow breakup; zero clipped white band | Tobias & Bram |
| **Marta craniofacial sex cues** | `go / zy` & `brow − sellion` Z | **`go/zy ≤ 0.83`**, **`brow-sel_z ≤ -5.0 mm`** | Marta (74F) + paired blind vote (with hair) |
| **Mesh flip safety** | Inverted/folded triangles after §2 | **`0` new flipped triangles**; ear thickness `≥ 0.5×` rest | All 12 `cast.txt` archetypes |
| **Grin eyelid preservation** | Central fissure % of `rest_gap_mm` | **`≥ 72%`** on `Expr_x_grin` (`≥ 5.38 mm` Tobias) | Tobias, Human, Marta, Bram |
| **Blink seal preserved** | Visible eyeball area at `blink = 1.0` | **`0.0 mm²`** (guard cleanly bypassed for `blink ≥ 0.25`) | All 12 `cast.txt` archetypes |
| **GPU cost** | Added fragment/compute overhead | `< 0.05 ms` (pure ALU, `0` extra texture fetches, `0` new `.bin` tables!) | M4 Metal `1024²` |
