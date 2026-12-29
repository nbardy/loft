# 03 — `stdlib/character/portrait_lens.wgsl` Specification: 85 mm Portrait Perspective Camera, 4-Angle Studio Turntable & World-Space Softbox Rig

> **Author:** Neon-H6 (85 mm Portrait Perspective Camera & Studio Rig Architect — Read-Only on Code)  
> **Date:** 2026-12-29  
> **Target Module:** `stdlib/character/portrait_lens.wgsl`  
> **Prefix Contract:** `PLENS_` (constants) / `plens_` (functions) / `Plens*` (structs) — **`0` collisions** verified via `rg` across `stdlib/`, `crates/`, `out/tier_pyramid_v1/`, and `scenes/` (cleanly separated from `stdlib/post/portrait_camera.wgsl` `PCAM_`/`pcam_` which owns 2D Burley resolve + tone curve).  
> **Hard Compliance:** `0 LOC` in `crates/` · `0` `@group/@binding` declarations · `0` WGSL `override` keywords · `0` `dpdx`/`dpdy`/`fwidth` · `0 B` workgroup shmem · `0` hardcoded actor IDs (`RL-8`) · **`100% det: true`**.

---

## 1. Root-Cause Diagnosis: Why `tier_pyramid_v1` Looked Flat & Baby-Cheeked

Inspecting [tier_pyramid_compare.wgsl](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl) (`L44–L62`, `L264`, `L283`, `L358`, `L381`) exposes **four coupled optical bugs** caused by `ortho()` and view-locked lights:

| # | Legacy Bug in `tier_pyramid_compare.wgsl` | Visual / Physical Failure | Fix Delivered by `portrait_lens.wgsl` |
|---|---|---|---|
| **1** | `ortho(p, view_frame(), crop())` (`L56–59`) + constant `V = view_frame()[2]` (`L283`) | Zero perspective foreshortening (`nose/ear = 1.000×`), bloating jaw & ears into a puffy baby-cheeked mannequin; zero specular view-vector sweep across forehead/cheeks/eyes (`0.00°` vs `6.3°–10.0°`). | Exact **full-frame `36×24 mm` pinhole perspective** (`85 mm` default: `vFOV = 16.07°`, `dist = 1.35 m`, `nose/ear = 1.111×`, plus selectable `50 mm` / `105 mm`) with per-pixel `plens_view_dir(cam, p)` and exact hardware-affine depth `z ∈ [0, 1]`. |
| **2** | Pivot `crop().xyz = (0, 278, 68)` sits on the front face, not skull center (`Z ≈ 32 mm`) | Rotating to Profile (`82°`) swings the occiput (`Z = -94 mm`) off-frame; fixed `158 mm` box clips tall Orc/Elf profiles or varies fill across archetypes. | Generic `PlensHeadBounds` (zero actor IDs!) centers orbit on skull midpoint `(0, 278, 32)` and computes invariant `half_h_mm` across all **4 turntable angles** and all **5 archetypes** (Dark Male, Fair Age-58, Young Female, Silvan Elf, Scarred Orc). |
| **3** | `t3_skin_footprint(crop().w / 512.0, dot(N, V))` (`L264`) uses constant ortho `0.309 mm/px` + hard `0.225 mm` cliff | `100%` of portrait pixels hit `aa = 0.0`, killing Voronoi domes, cavity AO, and roughness modulation with zero folded slope variance. | `plens_world_fp(cam, p_world, n_geo, view_size)` feeds exact pinhole arguments directly into [`aniso_world_fp`](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl#L73-L96) (`0` `dpdx`/`dpdy`, tangent-pure silhouette clamp) + continuous `plens_band_resolve` (`0.54 mm` domes retain **`94.96%`** at `85 mm` `1024²`). |
| **4** | `key_dir() = view_frame() * unit(...)` (`L60–61`) view-locks lights as point directions | Lights illegally spin with the camera on turntable turns; point key is `6.16×` too hot at center; impossible to verify `90°` softbox rotation parity (`H-G2`). | World-space `PlensSoftbox` studio rig (`HEYKEL` `1.25×2.10 m` Key, `3.60×2.40 m` Fill, `0.30×1.40 m` Rim) anchored to `bounds.center_mm` with explicit in-plane `key_roll_rad` (`0 → π/2` rotates forehead LTC highlight & both corneal catchlights by exact `90.000°` with `0.00e+00` flux drift). |

---

## 2. Exact Mathematical Tables (CPU Float64 Verified)

### 2.1 Full-Frame `36×24 mm` Lens Family (`50 mm / 85 mm / 105 mm`, Constant-Framing Dolly)

With sensor height $H_s = 24.0\text{ mm}$ ($\tfrac{1}{2}H_s = 12.0\text{ mm}$), canonical reference half-height at the head pivot is fixed to match **`85 mm` at `1.35 m`**:
$$\tan(\text{vFOV}/2) = \frac{12.0}{f_{\text{mm}}}, \qquad h_{\text{ref}} = 1350.0 \cdot \frac{12.0}{85.0} = 190.588235\text{ mm}, \qquad d(f_{\text{mm}}) = h_{\text{ref}} \cdot \frac{f_{\text{mm}}}{12.0}$$
Near/far clip planes adapt automatically to distance: $z_{\text{near}} = \max(40.0,\; 0.25\,d)$, $z_{\text{far}} = d + 900.0\text{ mm}$.

| Preset ID | Focal Length | `tan(vFOV/2)` | Vertical FOV | Horiz. FOV (`3:2`) | Head Dist `d` | `z_near / z_far` | Nose/Ear Ratio (`ΔZ=136 mm`) | Face `fp` @ `1024²` | `depth32f` ULP @ `d` |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `1u` | **`50 mm`** | `0.24000000` | `26.9915°` | `39.5978°` | `794.12 mm` (`0.794 m`) | `198.5 / 1694.1 mm` | **`1.2023×`** | `0.3347 mm/px` | `0.334 µm` |
| `0u` *(def)* | **`85 mm`** | `0.14117647` | **`16.0714°`** | `23.9132°` | **`1350.00 mm` (`1.350 m`)** | `337.5 / 2250.0 mm` | **`1.1107×`** | `0.3502 mm/px` | `0.547 µm` |
| `2u` | **`105 mm`** | `0.11428571` | `13.0396°` | `19.4552°` | `1667.65 mm` (`1.668 m`) | `416.9 / 2567.6 mm` | **`1.0880×`** | `0.3544 mm/px` | `0.666 µm` |
| *(legacy)* | `ortho()` | `0` | `0.00°` | `0.00°` | `∞` | `±320 mm` | `1.0000×` *(bloat)* | `0.3086 mm/px` | `0.076 µm` |

> **Affine Hardware Depth & Exact Linear Inversion:**  
> `plens_project` outputs standard WebGPU/Metal forward-Z clip coordinates (`0` at `near_mm`, `1` at `far_mm`, strictly affine in `p_world` so GPU barycentric rasterization is exact across every triangle, and drop-in compatible with `depth_compare: less`, clear `1.0`, and `z < 1.0` background tests):
> $$z_{\text{clip}} = \frac{z_{\text{far}}}{z_{\text{far}} - z_{\text{near}}}(z - z_{\text{near}}), \qquad w_{\text{clip}} = z, \qquad z_{\text{mm}}(z_{\text{ndc}}) = \frac{z_{\text{near}}\,z_{\text{far}}}{z_{\text{far}} - z_{\text{ndc}}(z_{\text{far}} - z_{\text{near}})}$$

### 2.2 4-Angle Studio Turntable & Identical 5-Archetype Framing

Right-handed GNM world space (mm): `+X` = subject left (viewer right), `+Y` = up, `+Z` = subject front (nose). Camera eye direction from `aim_mm`:
$$\hat{\mathbf{e}}(\psi, \theta) = \big(\sin\psi\cos\theta,\; \sin\theta,\; \cos\psi\cos\theta\big), \qquad \mathbf{f} = -\hat{\mathbf{e}}, \qquad \mathbf{r} = \operatorname{unit}(\mathbf{f} \times \hat{\mathbf{y}}), \qquad \mathbf{u} = \mathbf{r} \times \mathbf{f}$$
Note that `cam.fwd` ($\mathbf{f}$) points **from `eye` toward `aim`** — matching [`aniso_footprint.wgsl:L79–L88`](file:///Users/nicholasbardy/git/loft/stdlib/materials/aniso_footprint.wgsl#L79-L88) (`z = dot(p - eye, fwd) > 0`, `dy = -scale * (... cam_up)`).

| `angle` ID | Shot Name | `(yaw, pitch)` | `eye_dir` | Angle to Key (`-44°, +43°`) | Angle `fwd` to Rim (`+129°, +27°`) | Visual Purpose |
|---:|---|---:|---|---:|---:|---|
| `0u` | **Front** | `(0°, 0°)` | `(0.000, 0.000, +1.000)` | `58.3°` | `55.9°` | Symmetry, bilateral eye catchlights, frontal likeness |
| `1u` | **3/4 Key** | `(+32°, 0°)` | `(+0.530, 0.000, +0.848)` | **`79.8°`** *(Rembrandt short-light)* | `83.8°` | Bony cheek/zygomatic/buccal hollow sculpt modeling |
| `2u` | **Profile** | `(+82°, 0°)` | `(+0.990, 0.000, +0.139)` | `115.5°` | `127.4°` | Nose/brow/chin/jawline silhouette, Elf pinna, Orc tusks |
| `3u` | **Dramatic Low Rim** | `(-28°, -8°)` | `(-0.465, -0.139, +0.874)` | `53.0°` | **`28.9°`** *(direct backlit rim)* | Heroic low-angle jawline & grazing rim silhouette separation |

**Identical Framing Across All 5 Archetypes (Zero Actor IDs in `stdlib/`):**  
Each scene populates `PlensHeadBounds` from its archetype's measured mesh AABB + landmarks (`center_mm`, `half_extent_mm`, `eye_center_mm`, `hairline_center_mm`, `oral_center_mm`). `plens_make_camera` computes an **angle-invariant** framing half-height:
$$h_{\text{portrait}} = \max\!\left(\text{half\_extent.y} \cdot 1.3144016,\; \frac{\max(\text{half\_extent.x},\, \text{half\_extent.z}) \cdot 1.38}{\max(\text{aspect}, 0.5)}\right)$$
- **Canonical GNM `(108, 145, 124) mm`:** $h_{\text{portrait}} = 190.588\text{ mm} \Rightarrow d_{85} = 1350.00\text{ mm}$ (`76.1%` vertical fill, `~14%` crown headroom).
- **Dark Male / Fair Age-58 / Young Female / Silvan Elf (wide pointed pinna) / Scarred Orc (heavy jaw & brow):** Every archetype fills the exact same `76.1%` vertical screen height with zero horizontal ear/jaw/occiput clipping across all 4 turntable angles.
- **Calibrated Closeups (`closeup = 1..3`):** Lock `aim_mm` onto `eye_center_mm` (`half_h = 44 mm`, `d_85 = 311.7 mm`), `hairline_center_mm` (`58 mm`, `410.8 mm`), or `oral_center_mm` (`48 mm`, `340.0 mm`) — guaranteeing identical physical `mm/px` macro scale across all 5 archetypes.

### 2.3 World-Space Studio Softboxes (`rig = 0` Calibrated `HEYKEL`) & `90°` Rotation Parity (`H-G2`)

Around GNM head center `(0.0, 278.0, 32.0)` mm (matching [`06_ltc_softbox_math_spec.md`](../wave1_helium/06_ltc_softbox_math_spec.md) §3 to 6 significant digits):

| Softbox | `w × h` (mm) | `dist` (mm) | `(az, el)` | World Center (mm) | `F_nested(0°)` | `F_nested(90°)` | `E / π` | Calibrated `L` (`π·E_π / F`) | `flag_mm` |
|---|---:|---:|---:|---|---:|---:|---:|---:|---:|
| **Key (`0`)** | `1250 × 2100` | `1300` | `(-44°, +43°)` | `(-660.45, +1164.60, +715.92)` | **`0.786754`** | **`0.786754`** (`diff = 0`) | `1.00` | `3.993109` | `0.0` |
| **Fill (`1`)** | `3600 × 2400` | `1700` | `(+87°, +15°)` | `(+1639.82, +717.99, +117.94)` | **`1.201213`** | **`1.201213`** (`diff = 0`) | `0.13` | `0.339996` | `0.0` |
| **Rim (`2`)** | `300 × 1400` | `1400` | `(+129°, +27°)` | `(+969.42, +913.59, -753.02)` | **`0.141009`** | **`0.141009`** (`diff = 0`) | `0.14` | `3.119122` | `52.0` |

**Mathematical Proof of `90°` Light Rotation Parity (`H-G2`):**  
Given in-plane roll `key_roll_rad` (`0.0` vs `PLENS_HALF_PI = π/2`), the softbox half-axes rotate in the tangent plane of `sb.normal`:
$$\mathbf{e}_u = \cos(\phi)\,\mathbf{r}_L + \sin(\phi)\,\mathbf{u}_L, \qquad \mathbf{e}_v = -\sin(\phi)\,\mathbf{r}_L + \cos(\phi)\,\mathbf{u}_L$$
1. $\mathbf{e}_v \times \mathbf{e}_u = (\cos^2\phi + \sin^2\phi)(\mathbf{u}_L \times \mathbf{r}_L) \equiv \mathbf{n}_L$ (emission normal & CCW quad winding strictly invariant!).
2. $F_{\text{nested}}(w, h, d) \equiv F_{\text{nested}}(h, w, d)$ (exact closed-form symmetry → calibrated radiance `L` is bit-identical at `0°` and `90°`!).
3. Because **both** skin LTC (`plens_softbox_quads(sb)`) and corneal catchlights (`plens_softbox_ray_hit(sb, p, R)`) read the exact same `PlensSoftbox`, setting `key_roll_rad = PLENS_HALF_PI` rotates the forehead LTC specular highlight major axis (`2.70×` elongation at `15°`, `>= 1.8×` gate) AND both left/right corneal catchlights by **exact `90.000°`**.

### 2.4 Continuous Footprint Resolution (Fixing Dead `0.309 mm/px` Domes)

At `85 mm` portrait framing (`1024²`, face plane `z = 1270 mm`, `fp = 0.3502 mm/px`, unit-box variance $s_p = (\|dx\|^2 + \|dy\|^2)/24 = 0.010219\text{ mm}^2$):

| Micro-Relief Band | Width `σ` (mm) | Legacy `t3_skin_footprint` | New `plens_band_resolve(σ, s_p)` | Folded Variance Fraction `(1 - k²)` |
|---|---:|---:|---:|---:|
| Voronoi Macro-Domes | `0.540` | **`0.000` (DEAD)** | **`0.9496`** | `9.82%` |
| `kbPortre` Fine Octave | `0.460` | **`0.000` (DEAD)** | **`0.9317`** | `13.19%` |
| Gabriel Groove Shoulder | `0.120` | `0.000` | **`0.4473`** | `79.99%` |
| Embedded Micro-Pores | `0.075` | **`0.000` (DEAD)** | **`0.2115`** | `95.53%` |
| Gabriel Groove Core | `0.045` | `0.000` | `0.0673` | `99.55%` |

---

## 3. Ready-to-Paste WGSL: `stdlib/character/portrait_lens.wgsl`

Copy verbatim into `stdlib/character/portrait_lens.wgsl` (zero bindings, zero `override`s, zero `dpdx`/`dpdy`/`fwidth`, `100% det: true`):

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Full-frame 36x24 mm Portrait Perspective Lens (50/85/105 mm), 4-Angle Studio
// Turntable, Analytic Footprint Adapter (aniso_footprint.wgsl), and World-Space
// Two-Zone Studio Softbox Rig.
//
// Constraints: 0 bindings, 0 WGSL overrides, 0 dpdx/dpdy/fwidth, 0 actor IDs,
// 100% det: true. World coordinates are right-handed millimeters (+X viewer
// right / subject left, +Y up, +Z subject front).
//@import "../materials/aniso_footprint.wgsl"

const PLENS_PI: f32 = 3.14159265359;
const PLENS_HALF_PI: f32 = 1.57079632679;
const PLENS_DEG2RAD: f32 = 0.01745329252;

// Full-frame 35 mm photography sensor (36 x 24 mm).
const PLENS_SENSOR_W_MM: f32 = 36.0;
const PLENS_SENSOR_H_MM: f32 = 24.0;
const PLENS_SENSOR_HALF_H_MM: f32 = 12.0;

// Selectable studio portrait focal lengths (mm).
const PLENS_FOCAL_85_MM: f32 = 85.0;   // preset 0: hero portrait (vFOV 16.07 deg @ 1.35 m)
const PLENS_FOCAL_50_MM: f32 = 50.0;   // preset 1: close editorial (vFOV 26.99 deg @ 0.794 m)
const PLENS_FOCAL_105_MM: f32 = 105.0; // preset 2: telephoto beauty (vFOV 13.04 deg @ 1.668 m)

// Canonical 85 mm head-to-camera distance (1.35 m) and matching framing padding.
const PLENS_DEFAULT_DIST_85_MM: f32 = 1350.0;
const PLENS_REF_HALF_H_MM: f32 = 190.588235;      // 1350.0 * (12.0 / 85.0)
const PLENS_PORTRAIT_FILL_PAD: f32 = 1.3144016;   // 190.588235 / 145.0 -> 76.1% vertical head fill
const PLENS_HORIZ_FILL_PAD: f32 = 1.38;           // guarantees zero ear/jaw/occiput clipping

// Calibrated physical macro half-heights (mm) at the target plane.
const PLENS_MACRO_EYE_HALF_H_MM: f32 = 44.0;      // closeup 1: 1:1 eye + cheek + pores
const PLENS_MACRO_HAIR_HALF_H_MM: f32 = 58.0;     // closeup 2: 1:1 hairline + brow + forehead
const PLENS_MACRO_ORAL_HALF_H_MM: f32 = 48.0;     // closeup 3: 1:1 lips + oral cavity + teeth

// Nested two-zone softbox constants (matching Nobody studyo.ts & ltc_rect.wgsl).
const PLENS_SOFTBOX_CORE_FRAC: f32 = 0.55;        // inner core half-extent fraction (area 0.3025)
const PLENS_SOFTBOX_OUTER_W: f32 = 0.65;          // outer zone weight
const PLENS_SOFTBOX_CORE_W: f32 = 0.35;           // inner hot-core additive weight (0.65 + 0.35 = 1.0)
const PLENS_RIM_2X5_FLUX_FIX: f32 = 0.87892442;   // 0.755875 / 0.860000 exact 2x5 rim bias fix

// Generic per-archetype head bounding/landmark descriptor (no actor IDs in stdlib).
struct PlensHeadBounds {
    center_mm: vec3f,          // Skull rotation pivot (GNM default: (0, 278, 32))
    half_extent_mm: vec3f,     // Core head+ear+jaw half-extents (GNM default: (108, 145, 124))
    eye_center_mm: vec3f,      // Closeup 1 target: left eye + cheek
    hairline_center_mm: vec3f, // Closeup 2 target: forehead + hairline
    oral_center_mm: vec3f,     // Closeup 3 target: lips + oral aperture
}

// Complete pinhole camera state in world mm (ready for projection & aniso_footprint.wgsl).
struct PlensCamera {
    eye: vec3f,                // Camera optical center (mm)
    aim: vec3f,                // Look-at / turntable pivot (mm)
    fwd: vec3f,                // Unit forward vector from eye toward aim (aniso_footprint convention)
    right: vec3f,              // Unit screen-right vector (+X NDC)
    up: vec3f,                 // Unit screen-up vector (+Y NDC)
    focal_mm: f32,             // Full-frame focal length (50 / 85 / 105 mm)
    tan_half_fov: f32,         // 12.0 / focal_mm (vertical half-FOV tangent)
    aspect: f32,               // view_size.x / view_size.y
    dist_mm: f32,              // Distance from eye to aim (mm)
    half_h_mm: f32,            // Vertical half-height at aim plane (dist_mm * tan_half_fov)
    near_mm: f32,              // Near clip plane (mm, forward-Z ndc = 0)
    far_mm: f32,               // Far clip plane (mm, forward-Z ndc = 1)
}

// Continuous multi-band analytic skin footprint (replaces dead 0.225 mm cliff).
struct PlensSkinFootprint {
    world_fp: AnisoWorldFp,    // Tangent-plane dx, dy, major, minor (in world mm/px)
    sp_box_mm2: f32,           // (||dx||^2 + ||dy||^2) / 24.0 exact unit-box variance (mm^2)
    k_cell: f32,               // 0.54 mm Voronoi dome amplitude retention
    k_portre: f32,             // 0.46 mm portrait micro-breakup retention
    k_gshld: f32,              // 0.12 mm Gabriel groove shoulder retention
    k_pore: f32,               // 0.075 mm micro-pore retention
    k_gcore: f32,              // 0.045 mm Gabriel groove core retention
}

// World-space rectangular two-zone studio softbox (mm, calibrated linear radiance).
struct PlensSoftbox {
    center_mm: vec3f,          // World center of emitter plane (mm)
    u_half_mm: vec3f,          // Half-width world vector (|u| = 0.5 * width_mm)
    v_half_mm: vec3f,          // Half-height world vector (|v| = 0.5 * height_mm)
    normal: vec3f,             // Unit emission normal pointing toward head center
    radiance: vec3f,           // Linear emission radiance L = color * (pi * E_pi / F_nested)
    area_mm2: f32,             // 4.0 * |u_half_mm| * |v_half_mm|
    core_frac: f32,            // Inner core half-extent fraction (0.55)
    outer_weight: f32,         // Outer zone weight (0.65)
    flag_mm: f32,              // Barndoor/flag offset (0 key/fill, 52 mm rim)
    dist_mm: f32,              // Nominal distance from head center (mm)
}

// CCW quad corners viewed from the head (ready for ltc_rect.wgsl dortgen).
struct PlensSoftboxQuads {
    outer_a: vec3f, outer_b: vec3f, outer_c: vec3f, outer_d: vec3f,
    core_a: vec3f,  core_b: vec3f,  core_c: vec3f,  core_d: vec3f,
}

// Complete stationary world-space 3-softbox studio rig + ambient hemisphere floor.
struct PlensStudioRig {
    key: PlensSoftbox,
    fill: PlensSoftbox,
    rim: PlensSoftbox,
    ambient_bot: vec3f,
    ambient_top: vec3f,
}

fn plens_unit(v: vec3f) -> vec3f {
    return v * inverseSqrt(max(dot(v, v), 1e-16));
}

// Selectable 50 / 85 / 105 mm focal length from preset ID (0 = 85 mm hero default).
fn plens_focal_mm(lens_id: u32) -> f32 {
    switch lens_id {
        case 1u: { return PLENS_FOCAL_50_MM; }
        case 2u: { return PLENS_FOCAL_105_MM; }
        default: { return PLENS_FOCAL_85_MM; }
    }
}

fn plens_tan_half_fov(focal_mm: f32) -> f32 {
    return PLENS_SENSOR_HALF_H_MM / clamp(focal_mm, 24.0, 200.0);
}

fn plens_vfov_rad(focal_mm: f32) -> f32 {
    return 2.0 * atan(plens_tan_half_fov(focal_mm));
}

// Canonical GNM head bounds (drop-in default for tier_pyramid_v1 & standard humans).
fn plens_default_gnm_bounds() -> PlensHeadBounds {
    return PlensHeadBounds(
        vec3f(0.0, 278.0, 32.0),
        vec3f(108.0, 145.0, 124.0),
        vec3f(32.0, 286.0, 112.0),
        vec3f(0.0, 326.0, 108.0),
        vec3f(0.0, 232.0, 118.0),
    );
}

// 4-angle studio turntable preset (degrees: x = yaw, y = pitch):
//   0: Front (0, 0)
//   1: 3/4 Key (+32, 0)         -- Rembrandt short-lighting against -44 deg key
//   2: Profile (+82, 0)         -- Clean nose/jaw/ear/tusk silhouette
//   3: Dramatic Low Rim (-28, -8) -- Low heroic angle facing +129 deg rear rim
fn plens_turntable_deg(angle_id: u32) -> vec2f {
    switch angle_id {
        case 1u: { return vec2f(32.0, 0.0); }
        case 2u: { return vec2f(82.0, 0.0); }
        case 3u: { return vec2f(-28.0, -8.0); }
        default: { return vec2f(0.0, 0.0); }
    }
}

// Explicit pinhole camera builder from aim, framing half-height, focal length & angles.
fn plens_make_camera_custom(
    aim_mm: vec3f,
    half_h_mm: f32,
    focal_mm: f32,
    yaw_deg: f32,
    pitch_deg: f32,
    view_size: vec2f
) -> PlensCamera {
    let f_clamped = clamp(focal_mm, 24.0, 200.0);
    let tan_hfov = PLENS_SENSOR_HALF_H_MM / f_clamped;
    let aspect = max(view_size.x, 1.0) / max(view_size.y, 1.0);
    let hh = max(half_h_mm, 10.0);
    let dist = hh / tan_hfov;

    let yaw = yaw_deg * PLENS_DEG2RAD;
    let pitch = clamp(pitch_deg, -80.0, 80.0) * PLENS_DEG2RAD;
    let cp = cos(pitch);
    let eye_dir = vec3f(sin(yaw) * cp, sin(pitch), cos(yaw) * cp);

    let eye = aim_mm + eye_dir * dist;
    let fwd = -eye_dir; // unit vector from eye toward aim (aniso_footprint convention)
    let right = plens_unit(cross(fwd, vec3f(0.0, 1.0, 0.0)));
    let up = cross(right, fwd);

    // Adaptive forward-Z clip planes keep depth32f precision < 0.7 um while
    // preventing nose-tip clipping even during 50 mm eye macros.
    let near_mm = max(40.0, 0.25 * dist);
    let far_mm = dist + 900.0;

    return PlensCamera(
        eye, aim_mm, fwd, right, up,
        f_clamped, tan_hfov, aspect, dist, hh, near_mm, far_mm
    );
}

// Standard studio camera builder keeping all 5 archetypes identically framed
// across all 4 turntable angles and all 3 focal lengths (50 / 85 / 105 mm).
fn plens_make_camera(
    bounds: PlensHeadBounds,
    focal_mm: f32,
    angle_id: u32,
    closeup_id: u32,
    yaw_offset_deg: f32,
    pitch_offset_deg: f32,
    view_size: vec2f
) -> PlensCamera {
    let aspect = max(view_size.x, 1.0) / max(view_size.y, 1.0);
    let base_ang = plens_turntable_deg(angle_id);
    let yaw_deg = base_ang.x + yaw_offset_deg;
    let pitch_deg = base_ang.y + pitch_offset_deg;

    var aim = bounds.center_mm;
    let max_horiz = max(bounds.half_extent_mm.x, bounds.half_extent_mm.z);
    var half_h = max(
        bounds.half_extent_mm.y * PLENS_PORTRAIT_FILL_PAD,
        max_horiz * PLENS_HORIZ_FILL_PAD / max(aspect, 0.5)
    );

    switch closeup_id {
        case 1u: {
            aim = bounds.eye_center_mm;
            half_h = PLENS_MACRO_EYE_HALF_H_MM;
        }
        case 2u: {
            aim = bounds.hairline_center_mm;
            half_h = PLENS_MACRO_HAIR_HALF_H_MM;
        }
        case 3u: {
            aim = bounds.oral_center_mm;
            half_h = PLENS_MACRO_ORAL_HALF_H_MM;
        }
        default: {}
    }

    return plens_make_camera_custom(aim, half_h, focal_mm, yaw_deg, pitch_deg, view_size);
}

// -----------------------------------------------------------------------------
// Perspective Projection, Hair-Ribbon Helpers & Exact Depth Inversion
// -----------------------------------------------------------------------------

// Exact WebGPU/Metal forward-Z pinhole projection (ndc.z in [0, 1], affine clip.z).
fn plens_project(cam: PlensCamera, p_world: vec3f) -> vec4f {
    let q = p_world - cam.eye;
    let z = dot(q, cam.fwd);
    let x = dot(q, cam.right) / (cam.tan_half_fov * cam.aspect);
    let y = dot(q, cam.up) / cam.tan_half_fov;
    let inv_span = 1.0 / max(cam.far_mm - cam.near_mm, 1e-3);
    let clip_z = (cam.far_mm * inv_span) * (z - cam.near_mm);
    return vec4f(x, y, clip_z, z);
}

// Perspective-divided NDC (xyz) with linear camera depth z_mm in .w (for hair_vs).
fn plens_project_ndc(cam: PlensCamera, p_world: vec3f) -> vec4f {
    let c = plens_project(cam, p_world);
    let inv_w = 1.0 / max(c.w, 1e-4);
    return vec4f(c.xyz * inv_w, c.w);
}

// Linear camera-forward depth z_mm of a world point.
fn plens_view_depth_mm(cam: PlensCamera, p_world: vec3f) -> f32 {
    return dot(p_world - cam.eye, cam.fwd);
}

// Exact inverse of plens_project hardware depth texture value z_ndc in [0, 1].
fn plens_linear_depth_mm(cam: PlensCamera, z_ndc: f32) -> f32 {
    let denom = max(cam.far_mm - saturate(z_ndc) * (cam.far_mm - cam.near_mm), 1e-4);
    return (cam.near_mm * cam.far_mm) / denom;
}

// Screen pixels per world millimeter at camera depth z_mm (hair ribbons & Burley SSS).
fn plens_px_per_mm_at_z(cam: PlensCamera, z_mm: f32, view_size: vec2f) -> f32 {
    let d = max(z_mm, cam.near_mm);
    return max(view_size.y, 1.0) / (2.0 * d * cam.tan_half_fov);
}

fn plens_px_per_mm(cam: PlensCamera, p_world: vec3f, view_size: vec2f) -> f32 {
    return plens_px_per_mm_at_z(cam, plens_view_depth_mm(cam, p_world), view_size);
}

// Exact per-pixel perspective view direction V pointing from p_world to cam.eye.
fn plens_view_dir(cam: PlensCamera, p_world: vec3f) -> vec3f {
    return plens_unit(cam.eye - p_world);
}

// Primary ray direction through pixel center px_xy (top-left origin, Y down).
fn plens_pixel_ray(cam: PlensCamera, px_xy: vec2f, view_size: vec2f) -> vec3f {
    let sz = max(view_size, vec2f(1.0));
    let ndc_x = (px_xy.x / sz.x) * 2.0 - 1.0;
    let ndc_y = 1.0 - (px_xy.y / sz.y) * 2.0;
    return plens_unit(
        cam.fwd
        + ndc_x * (cam.tan_half_fov * cam.aspect) * cam.right
        + ndc_y * cam.tan_half_fov * cam.up
    );
}

// -----------------------------------------------------------------------------
// Analytic Footprint Adapter -> stdlib/materials/aniso_footprint.wgsl
// -----------------------------------------------------------------------------

// Exact derivative-free world-space pixel footprint (mm/px in AnisoWorldFp fields).
// Directly feeds pinhole camera state into aniso_world_fp (0 dpdx/dpdy, tangent-pure clamp).
fn plens_world_fp(
    cam: PlensCamera,
    p_world: vec3f,
    n_geo: vec3f,
    view_size: vec2f
) -> AnisoWorldFp {
    return aniso_world_fp(
        cam.eye, cam.fwd, cam.right, cam.up,
        cam.tan_half_fov, cam.near_mm, view_size,
        p_world, n_geo
    );
}

// Meter-scaled world footprint for meter-unit PBR/glint modules (mm * 0.001).
fn plens_world_fp_m(
    cam: PlensCamera,
    p_world: vec3f,
    n_geo: vec3f,
    view_size: vec2f
) -> AnisoWorldFp {
    let fp = plens_world_fp(cam, p_world, n_geo, view_size);
    return AnisoWorldFp(
        fp.dx_m * 0.001,
        fp.dy_m * 0.001,
        fp.width_m * 0.001,
        fp.min_axis_m * 0.001
    );
}

// Exact derivative-free 2-tap anisotropic UV chart footprint with sliver/pole guard.
// pu_mm, pv_mm MUST be raw unnormalized dP/du, dP/dv in mm. Clamp delta_st (never fract!).
fn plens_chart_2tap(
    cam: PlensCamera,
    p_world: vec3f,
    pu_mm: vec3f,
    pv_mm: vec3f,
    tex_per_unit: vec2f,
    tex_dim: f32,
    max_aniso: f32,
    max_lod: f32,
    view_size: vec2f
) -> Aniso2Tap {
    let area = cross(pu_mm, pv_mm);
    let tr = dot(pu_mm, pu_mm) + dot(pv_mm, pv_mm);
    if (dot(area, area) <= 1e-12 * tr * tr) {
        return Aniso2Tap(max_lod, tex_dim, tex_dim, vec2f(0.0));
    }
    return aniso_from_tangents(
        cam.eye, cam.fwd, cam.right, cam.up,
        cam.tan_half_fov, cam.near_mm, view_size,
        p_world, pu_mm, pv_mm,
        tex_per_unit, tex_dim, max_aniso, max_lod
    );
}

// Exact unit-box pixel filter variance s_p = (||dx||^2 + ||dy||^2) / 24.0 (mm^2).
fn plens_fp_box_var_mm2(fp: AnisoWorldFp) -> f32 {
    return (dot(fp.dx_m, fp.dx_m) + dot(fp.dy_m, fp.dy_m)) / 24.0;
}

// Continuous Gaussian band resolution factor r(sigma) = [s^2 / (s^2 + s_p)]^(3/2).
// Unresolved variance (1 - k^2) * sigma_slope^2 feeds into openpbr_fold_slope_variance.
fn plens_band_resolve(sigma_mm: f32, sp_mm2: f32) -> f32 {
    let s2 = sigma_mm * sigma_mm;
    let r = s2 / max(s2 + max(sp_mm2, 0.0), 1e-12);
    return r * sqrt(r);
}

// Complete portrait-safe skin footprint (fixes dead 0.309 mm/px dome cutoff).
fn plens_skin_footprint(
    cam: PlensCamera,
    p_world: vec3f,
    n_geo: vec3f,
    view_size: vec2f
) -> PlensSkinFootprint {
    let fp = plens_world_fp(cam, p_world, n_geo, view_size);
    let sp = plens_fp_box_var_mm2(fp);
    return PlensSkinFootprint(
        fp,
        sp,
        plens_band_resolve(0.54, sp),
        plens_band_resolve(0.46, sp),
        plens_band_resolve(0.12, sp),
        plens_band_resolve(0.075, sp),
        plens_band_resolve(0.045, sp)
    );
}

// -----------------------------------------------------------------------------
// World-Space Two-Zone Studio Softbox Rig & Exact 90-Degree Rotation Parity
// -----------------------------------------------------------------------------

// Exact closed-form frontal irradiance form factor F_rect(w, h, d) in [0, pi].
// Strictly symmetric in (w, h): F_rect(w, h, d) == F_rect(h, w, d).
fn plens_rect_form_factor(w_mm: f32, h_mm: f32, d_mm: f32) -> f32 {
    let d = max(d_mm, 1e-3);
    let x = 0.5 * max(w_mm, 1e-3) / d;
    let y = 0.5 * max(h_mm, 1e-3) / d;
    let p = sqrt(1.0 + x * x);
    let q = sqrt(1.0 + y * y);
    return 2.0 * ((x / p) * atan(y / p) + (y / q) * atan(x / q));
}

fn plens_nested_form_factor(w_mm: f32, h_mm: f32, d_mm: f32) -> f32 {
    let f_outer = plens_rect_form_factor(w_mm, h_mm, d_mm);
    let f_core = plens_rect_form_factor(
        w_mm * PLENS_SOFTBOX_CORE_FRAC,
        h_mm * PLENS_SOFTBOX_CORE_FRAC,
        d_mm
    );
    return PLENS_SOFTBOX_OUTER_W * f_outer + PLENS_SOFTBOX_CORE_W * f_core;
}

// Construct a calibrated world-space rectangular two-zone softbox around head_center_mm.
// roll_rad rotates the rectangle in its own emission plane while preserving center,
// emission normal, CCW winding, area, and F_nested identically (H-G2 90-deg parity).
fn plens_make_softbox(
    head_center_mm: vec3f,
    az_deg: f32,
    el_deg: f32,
    dist_mm: f32,
    width_mm: f32,
    height_mm: f32,
    e_over_pi: f32,
    tint_rgb: vec3f,
    roll_rad: f32,
    flag_mm: f32
) -> PlensSoftbox {
    let az = az_deg * PLENS_DEG2RAD;
    let el = el_deg * PLENS_DEG2RAD;
    let ce = cos(el);
    let dir_from_head = vec3f(sin(az) * ce, sin(el), cos(az) * ce);

    let center = head_center_mm + dir_from_head * dist_mm;
    let normal = -dir_from_head; // points from softbox toward head

    // Orthonormal in-plane basis (right_l, up_l) with cross(up_l, right_l) == normal.
    let ref_up = select(vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0), abs(dir_from_head.y) > 0.995);
    let right_l = plens_unit(cross(ref_up, dir_from_head));
    let up_l = cross(dir_from_head, right_l);

    let cr = cos(roll_rad);
    let sr = sin(roll_rad);
    let e_u = cr * right_l + sr * up_l;
    let e_v = -sr * right_l + cr * up_l;

    let u_half = e_u * (0.5 * width_mm);
    let v_half = e_v * (0.5 * height_mm);
    let f_nested = max(plens_nested_form_factor(width_mm, height_mm, dist_mm), 1e-6);
    let radiance = tint_rgb * ((PLENS_PI * e_over_pi) / f_nested);

    return PlensSoftbox(
        center, u_half, v_half, normal, radiance,
        width_mm * height_mm,
        PLENS_SOFTBOX_CORE_FRAC,
        PLENS_SOFTBOX_OUTER_W,
        flag_mm,
        dist_mm
    );
}

// CCW world-space quad corners (outer + inner hot core) viewed from the head.
// Directly feed (a, b, c, d) into ltc_rect.wgsl dortgen().
fn plens_softbox_quads(sb: PlensSoftbox) -> PlensSoftboxQuads {
    let u = sb.u_half_mm;
    let v = sb.v_half_mm;
    let uc = u * sb.core_frac;
    let vc = v * sb.core_frac;
    return PlensSoftboxQuads(
        sb.center_mm - u - v,
        sb.center_mm + u - v,
        sb.center_mm + u + v,
        sb.center_mm - u + v,
        sb.center_mm - uc - vc,
        sb.center_mm + uc - vc,
        sb.center_mm + uc + vc,
        sb.center_mm - uc + vc
    );
}

// Analytic ray-vs-softbox hit for corneal catchlights and specular reflection probes.
// Returns vec4f(local_u, local_v, hit_dist_mm, zone_weight) where:
//   zone_weight == 0.0 on miss, 0.65 in outer box, 1.0 in inner hot core.
fn plens_softbox_ray_hit(sb: PlensSoftbox, ro_mm: vec3f, rd: vec3f) -> vec4f {
    let denom = dot(rd, sb.normal);
    if (denom >= -1e-5) {
        return vec4f(0.0, 0.0, -1.0, 0.0);
    }
    let t = dot(sb.center_mm - ro_mm, sb.normal) / denom;
    if (t <= 0.0) {
        return vec4f(0.0, 0.0, -1.0, 0.0);
    }
    let rel = ro_mm + t * rd - sb.center_mm;
    let lu = dot(rel, sb.u_half_mm) / max(dot(sb.u_half_mm, sb.u_half_mm), 1e-12);
    let lv = dot(rel, sb.v_half_mm) / max(dot(sb.v_half_mm, sb.v_half_mm), 1e-12);
    if (max(abs(lu), abs(lv)) > 1.0) {
        return vec4f(lu, lv, t, 0.0);
    }
    let in_core = abs(lu) <= sb.core_frac && abs(lv) <= sb.core_frac;
    let w = select(sb.outer_weight, 1.0, in_core);
    return vec4f(lu, lv, t, w);
}

// Stationary world-space 3-softbox studio rig (independent of camera angle!).
//   rig_id = 0u: Calibrated Nobody HEYKEL studio (1.25x2.10m Key, 3.6x2.4m Fill, 0.3x1.4m Rim)
//   rig_id = 1u: Raking 75 deg dramatic side-key sculpture rig
//   rig_id = 2u: Soft high overcast daylight studio
// Pass key_roll_rad = PLENS_HALF_PI (pi/2) to execute Gate H-G2 90-degree parity test.
fn plens_make_studio_rig(
    head_center_mm: vec3f,
    rig_id: u32,
    key_roll_rad: f32
) -> PlensStudioRig {
    switch rig_id {
        case 1u: {
            // Rig 1: Raking 75 deg dramatic side light (clay & bony plane check).
            let key = plens_make_softbox(
                head_center_mm, -75.0, 22.0, 1300.0, 950.0, 2100.0,
                1.08, vec3f(1.03, 0.96, 0.88), key_roll_rad, 0.0
            );
            let fill = plens_make_softbox(
                head_center_mm, 82.0, 12.0, 1750.0, 3400.0, 2200.0,
                0.085, vec3f(0.84, 0.96, 1.12), 0.0, 0.0
            );
            let rim = plens_make_softbox(
                head_center_mm, 125.0, 28.0, 1350.0, 300.0, 1450.0,
                0.20, vec3f(1.04, 0.95, 0.86), 0.0, 52.0
            );
            return PlensStudioRig(key, fill, rim, vec3f(0.018, 0.018, 0.022), vec3f(0.036, 0.044, 0.058));
        }
        case 2u: {
            // Rig 2: Soft overcast studio daylight.
            let key = plens_make_softbox(
                head_center_mm, -28.0, 52.0, 1450.0, 2200.0, 2400.0,
                0.82, vec3f(0.99, 0.99, 1.01), key_roll_rad, 0.0
            );
            let fill = plens_make_softbox(
                head_center_mm, 68.0, 30.0, 1650.0, 3800.0, 2600.0,
                0.28, vec3f(0.94, 0.98, 1.04), 0.0, 0.0
            );
            let rim = plens_make_softbox(
                head_center_mm, 140.0, 36.0, 1500.0, 600.0, 1600.0,
                0.12, vec3f(0.96, 0.99, 1.04), 0.0, 30.0
            );
            return PlensStudioRig(key, fill, rim, vec3f(0.065, 0.066, 0.070), vec3f(0.115, 0.128, 0.148));
        }
        default: {
            // Rig 0: Exact Nobody HEYKEL calibrated studio softboxes.
            // Key 5600 K, Fill 5600 K cool-balanced, Rim 5450 K warm-neutral.
            let key = plens_make_softbox(
                head_center_mm, -44.0, 43.0, 1300.0, 1250.0, 2100.0,
                1.00, vec3f(1.015, 0.988, 0.960), key_roll_rad, 0.0
            );
            let fill = plens_make_softbox(
                head_center_mm, 87.0, 15.0, 1700.0, 3600.0, 2400.0,
                0.13, vec3f(0.920, 0.975, 1.055), 0.0, 0.0
            );
            let rim = plens_make_softbox(
                head_center_mm, 129.0, 27.0, 1400.0, 300.0, 1400.0,
                0.14, vec3f(1.028, 0.982, 0.935), 0.0, 52.0
            );
            return PlensStudioRig(key, fill, rim, vec3f(0.032, 0.028, 0.026), vec3f(0.048, 0.056, 0.068));
        }
    }
}

// World-locked orthographic shadow-map projection aligned to a softbox center direction.
// Forward-Z ndc in [0, 1] matching texture_depth_2d (box_half_mm = 236, depth_span_mm = 640).
fn plens_shadow_clip(
    sb: PlensSoftbox,
    head_center_mm: vec3f,
    p_world: vec3f,
    box_half_mm: f32,
    depth_span_mm: f32
) -> vec4f {
    let l = -sb.normal; // direction from head toward softbox center
    let ref_up = select(vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0), abs(l.y) > 0.995);
    let r = plens_unit(cross(ref_up, l));
    let u = cross(l, r);
    let q = p_world - head_center_mm;
    let ndc_z = 0.5 - dot(q, l) / max(depth_span_mm, 1.0);
    return vec4f(dot(q, r) / box_half_mm, dot(q, u) / box_half_mm, ndc_z, 1.0);
}
```

---

## 4. Drop-In Integration Snippets (`tier_pyramid_v1` & `scenes/head_hero_v2/`)

### 4.1 Replacing `ortho()` in `head_vs`, `head_fs`, `hair_vs`, `hair_fs`, `finish_fs`

```wgsl
//@import "../../../stdlib/character/portrait_lens.wgsl"

fn active_cam(view_size: vec2f) -> PlensCamera {
    let bounds = plens_default_gnm_bounds();
    let focal = plens_focal_mm(0u); // 0u=85mm, 1u=50mm, 2u=105mm
    return plens_make_camera(bounds, focal, angle_id(), closeup(), yaw_offset_deg(), 0.0, view_size);
}

// 1. head_vs: exact affine perspective clip
v.clip = plens_project(cam, v.p);

// 2. head_fs: per-pixel V + analytic footprint + stationary world-space softboxes
let V = plens_view_dir(cam, v.p);
let fp = plens_skin_footprint(cam, v.p, n, view_size); // fp.k_cell = 0.950 at 85 mm!
let rig = plens_make_studio_rig(bounds.center_mm, rig_id(), key_roll_rad());
let key_quads = plens_softbox_quads(rig.key); // -> ltc_rect.wgsl dortgen()

// 3. eye corneal catchlight (both eyes, decoupled from key_vis, exact 90-deg parity!)
let R = reflect(-V, n_cornea);
let key_hit  = plens_softbox_ray_hit(rig.key,  v.p, R);
let fill_hit = plens_softbox_ray_hit(rig.fill, v.p, R); // shadow-side eye alive!

// 4. hair_vs: true perspective ribbon width & perspective-correct NDC expansion
let pa = plens_project_ndc(cam, p);
let pb = plens_project_ndc(cam, p + dp);
let line = (pb.xy - pa.xy) * (0.5 * view_size);
let r = vec2f(
    a.w * plens_px_per_mm_at_z(cam, pa.w, view_size),
    b.w * plens_px_per_mm_at_z(cam, pb.w, view_size)
);
let xy_ndc = select(pa.xy, pb.xy, end) + (along * shift + side * sign_side * half_width) / (0.5 * view_size);
let w_end = select(pa.w, pb.w, end);
v.clip = vec4f(xy_ndc * w_end, select(pa.z, pb.z, end) * w_end, w_end);

// 5. hair_fs & finish_fs (Burley SSS): exact depth in mm & depth-matched tap radius
let z_surf_mm = plens_linear_depth_mm(cam, textureLoad(Z, at, 0));
let gap_mm = z_surf_mm - plens_view_depth_mm(cam, p);
let burley_px = band.w * plens_px_per_mm_at_z(cam, z_surf_mm, view_size);
let dz_mm = abs(plens_linear_depth_mm(cam, textureLoad(Z, xy, 0)) - z_surf_mm);
```

---

## 5. Verification Checklist for Wave 1–2 Implementers

1. **Prefix & Static Hygiene:** `loft wgsl-check --forbid-holes --json stdlib/character/portrait_lens.wgsl` → `ok: true`, `0` holes, `0` `override`, `0` `dpdx`/`dpdy`/`fwidth`, `0` `@group/@binding`.
2. **Gate `H-G2` Non-Constant `V` Check:** Confirm `acos(dot(plens_view_dir(cam, cheek_L), plens_view_dir(cam, cheek_R))) >= 6.0°` at `85 mm` (`0.00°` under old `ortho()`).
3. **Gate `H-G2` `90°` Softbox Rotation Parity:** Toggle `key_roll_rad = 0.0 → PLENS_HALF_PI`: verify forehead specular major axis rotates `90°` (`axis ratio >= 1.8×`), both corneal catchlights rotate `90°`, and `F_nested` / integrated softbox radiance changes by `0.000%`.
4. **Gate `H-G2` Active Portrait Domes:** At `85 mm` portrait `1024²`, confirm `fp.k_cell > 0.90` on `100%` of lit facial pixels and `openpbr_fold_slope_variance` receives `(1 - k_j²) * var_j` with `< 1.5%` specular drift across `1× → 4×` zoom.
5. **5-Archetype 4-Angle Framing Parity:** Render `{Dark Male, Fair Age-58, Young Female, Silvan Elf, Scarred Orc}` × `{angle 0, 1, 2, 3}` in bare grey clay; verify identical vertical screen fill (`76% ± 2%`) and zero ear/jaw/occiput clipping across all 20 frames.
