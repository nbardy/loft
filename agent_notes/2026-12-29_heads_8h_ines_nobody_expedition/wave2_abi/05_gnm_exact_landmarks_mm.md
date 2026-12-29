# 05 — GNM v4.0 Exact Sub-Millimeter Anatomical Landmarks (WGSL Constants)

**Author:** Helium-H28 (GNM Exact Sub-Millimeter Anatomical Landmark Extractor — read-only inspection)  
**Sources:** `out/character-weights/gnm_head.npz` (PCA-383) & `out/character-weights/gnm_openxr_head.npz` (OpenXR-68)  
**Date:** 2026-12-29  
**Targets:** `stdlib/character/wet_eye_optics.wgsl` (`WEYE_`/`weye_`), `stdlib/character/oral_aperture.wgsl` (`ORAL_`/`oral_`), `stdlib/character/continuum_shape_macro.wgsl` (`SHPM_`/`shpm_` — *never `CSM_`, which collides with `stdlib/lighting/csm.loft` per `00_HEADS_BINDING_PREFIX_REGISTRY.md`*)

---

## 1. Canonical Coordinate Frame & Dataset Verification

All 15 template geometry/topology/rigging arrays are **bit-identical** (`np.array_equal == True`) between `gnm_head.npz` and `gnm_openxr_head.npz`:
`template_vertex_positions`, `template_joint_positions`, `joint_parent_indices`, `joint_names`, `joint_regressor`, `bone_aligned_template_joint_orientations`, `mesh_component_names`, `mirror_indices`, `quads`, `quad_uvs`, `triangles`, `triangle_uvs`, `skinning_weights`, `vertex_group_names`, `vertex_groups`.

| Property | Value | Notes |
|---|---|---|
| **GNM Version** | `4.0` | `17,821` vertices, `17,662` quads, `35,324` triangles, `46` vertex groups, `6` mesh components |
| **Raw `.npz` Units** | **meters (`m`)** | Convert inside shading/optical code via **`p_mm = p_m * 1000.0`** (or `p_cm = p_m * 100.0`) |
| **Handedness / Axes** | Right-handed: **`+X` = subject's LEFT**, **`+Y` = UP**, **`+Z` = FRONT (anterior)** | Viewer looking at face sees subject's LEFT (`+X`) on viewer's RIGHT |
| **Origin** | Below neck base on midline (`x≈0, y=0, z≈0`) | Neck joint sits at `y = +133.82 mm`, head joint at `y = +209.93 mm`, eyes at `y ≈ +303.14 mm` |
| **Bounding Box (all verts, mm)** | `min = (-127.774, 65.562, -92.210)`<br>`max = (+127.636, 407.110, +146.502)` | Span: `255.41 mm (W) × 341.55 mm (H) × 238.71 mm (D)` |
| **Mirror Asymmetry (mm)** | `max |x+x_m|=1.733 (rms 0.452)`, `max |y-y_m|=2.138 (rms 0.415)`, `max |z-z_m|=0.620 (rms 0.148)` | GNM neutral is slightly asymmetric (scan template). Both exact `L`/`R` and symmetrized half-face `SYM` values are provided below. |
| **UV Atlas Space** | `[0.0049, 0.9980]²` (`614` seam vertices share >1 UV) | Skin UVs below are extracted strictly from `skin_exterior` triangles to avoid `mouth_sock` seam contamination (e.g. `v=12275` stomion inferius has `skin_exterior` UV `(0.50000, 0.47285)`, NOT `mouth_sock` UV `(0.99052, 0.93525)`). |
| **Joint Orientations** | Identity `I₃` for all 4 joints | `neck (parent -1)`, `head (0)`, `left_eye (1)`, `right_eye (1)` |
| **Interpupillary Distance (IPD)** | `61.705 mm` (joints) / `61.751 mm` (pupil centers) | Left `(+30.839, 303.165, 98.888) mm`, Right `(-30.866, 303.113, 98.978) mm` |

### Joint Positions (Copy-Paste WGSL, mm)

```wgsl
// Canonical GNM v4.0 template joints (mm = raw_m * 1000.0). +X = subject LEFT, +Y = UP, +Z = FRONT.
const GNM_BBOX_MIN_MM: vec3f = vec3f(-127.774, 65.562, -92.210);
const GNM_BBOX_MAX_MM: vec3f = vec3f(127.636, 407.110, 146.502);
const GNM_NECK_JOINT_MM: vec3f = vec3f(-0.077, 133.824, -6.859);
const GNM_HEAD_JOINT_MM: vec3f = vec3f(-0.038, 209.927, 17.556);
const GNM_EYE_JOINT_L_MM: vec3f = vec3f(30.839, 303.165, 98.888);
const GNM_EYE_JOINT_R_MM: vec3f = vec3f(-30.866, 303.113, 98.978);
const GNM_IPD_JOINTS_MM: f32 = 61.705;
const GNM_IPD_PUPILS_MM: f32 = 61.751;
```

---

## 2. Eyes, Cornea & Palpebral Aperture (`wet_eye_optics.wgsl` — prefix `WEYE_`)

> [!IMPORTANT]
> **Critical GNM vs. Inés optical delta caught!**
> - **GNM v4.0 outer eyeball shell (`eye_exteriors`) posterior globe radius is `14.600 mm`** (`rms = 0.0005 mm`!) — **`+0.450 mm` larger** than Inés's `14.150 mm` globe!
> - **GNM inner sclera mesh (`scleras`) median radius is `14.504 mm`** (0.10 mm shell inset inside `eye_exteriors`), with limbus radius `5.253–5.258 mm` (Ø `10.51 mm`) and pupil radius `2.623–2.627 mm` (Ø `5.25 mm`).
> - **GNM anterior corneal cap (`axial > 14.5 mm`) fits a sphere of radius `7.242 mm`** (`rms = 0.0135 mm`) centered `+8.980 mm` anterior to the globe center (`+9.008 mm` anterior to the joint center), with **apex at `axial = +16.223 mm`** from the joint center (`+1.623 mm` corneal protrusion).
> - **Closed-blink gap:** under OpenXR `eyes_closed_l/r = 1.0`, GNM leaves a **`0.704 mm` (L) / `0.717 mm` (R)** residual gap between upper & lower lid apex/nadir — `weye_lid_contact_push` must clamp against the GNM `14.600 mm` globe + `7.242 mm` cornea (not Inés's `14.15 / 8.0`!).
> - **Neutral lateral canthus clearance (real mesh vs. Beat-1 black corner gap):** signed distance from the 40-pt `skin_exterior` eyelid rim to actual `eye_exteriors` triangles is:
>   - **Left eye:** medial `+0.015 mm`, lateral `-0.023 mm`, upper apex `-0.550 mm`, lower nadir `-0.214 mm` (socket-deep rim: med `+0.100 mm`, lat `-0.098 mm`).
>   - **Right eye:** medial `-0.145 mm`, lateral `-0.148 mm`, upper apex `-0.572 mm`, lower nadir `-0.333 mm` (socket-deep rim: med `+0.024 mm`, lat `-0.129 mm`).
>   - Negative values mean the eyelid mesh **overlaps/tucks inside** the outer eyeball shell cleanly (zero geometric hole at neutral!). The Beat-1 black triangular void at the lateral canthus is caused by missing socket-interior / caruncle / tear-meniscus fill when lid rim normals flip backward (`n_z = -0.38`) and the sclera goes unlit.

### Exact Eye Optical Constants (Copy-Paste WGSL, mm)

```wgsl
// ---- GNM v4.0 Exact Eye Sphere / Cornea / Iris / Pupil Fit (mm) ----
const WEYE_GNM_JOINT_L_MM: vec3f = vec3f(30.839, 303.165, 98.888);
const WEYE_GNM_JOINT_R_MM: vec3f = vec3f(-30.866, 303.113, 98.978);
const WEYE_GNM_GLOBE_CENTER_L_MM: vec3f = vec3f(30.839, 303.164, 98.915);
const WEYE_GNM_GLOBE_CENTER_R_MM: vec3f = vec3f(-30.867, 303.113, 99.006);
const WEYE_GNM_GLOBE_RADIUS_EXT_MM: f32 = 14.5993; // fit rms=0.0005 mm (+0.45 mm vs Ines 14.15)
const WEYE_GNM_SCLERA_RADIUS_INT_MM: f32 = 14.5040; // median inner sclera radius (0.096 mm shell thickness)

const WEYE_GNM_CORNEA_CENTER_L_MM: vec3f = vec3f(30.839, 303.163, 107.898);
const WEYE_GNM_CORNEA_CENTER_R_MM: vec3f = vec3f(-30.866, 303.112, 107.983);
const WEYE_GNM_CORNEA_RADIUS_MM: f32 = 7.2420; // anterior cap (axial>14.5), rms=0.0135 mm
const WEYE_GNM_CORNEA_OFFSET_FROM_GLOBE_Z_MM: f32 = 8.9799; // vs Ines 7.27 mm
const WEYE_GNM_CORNEA_APEX_L_MM: vec3f = vec3f(30.841, 303.046, 115.110); // axial +16.223 mm from joint
const WEYE_GNM_CORNEA_APEX_R_MM: vec3f = vec3f(-30.888, 302.991, 115.201); // axial +16.223 mm from joint
const WEYE_GNM_CORNEA_APEX_AXIAL_MM: f32 = 16.2229;
const WEYE_GNM_CORNEA_BULGE_HEIGHT_MM: f32 = 1.623; // apex - globe_radius

const WEYE_GNM_OPTICAL_AXIS_L: vec3f = vec3f(+0.00116, -0.00549, +0.99998); // yaw +0.066 deg, pitch -0.314 deg
const WEYE_GNM_OPTICAL_AXIS_R: vec3f = vec3f(-0.00238, -0.00570, +0.99998); // yaw -0.136 deg, pitch -0.326 deg
const WEYE_GNM_IRIS_CENTER_L_MM: vec3f = vec3f(30.853, 303.078, 111.959);
const WEYE_GNM_IRIS_CENTER_R_MM: vec3f = vec3f(-30.897, 303.024, 112.049);
const WEYE_GNM_PUPIL_CENTER_L_MM: vec3f = vec3f(30.854, 303.094, 111.753);
const WEYE_GNM_PUPIL_CENTER_R_MM: vec3f = vec3f(-30.897, 303.040, 111.843);
const WEYE_GNM_LIMBUS_RADIUS_MM: f32 = 5.2555; // L=5.2526, R=5.2584
const WEYE_GNM_PUPIL_RADIUS_MM: f32 = 2.6249;   // L=2.6234, R=2.6265
// Eye UV atlas (shared [0..1]^2 per eye, centered at (0.5, 0.5))
const WEYE_GNM_UV_LIMBUS_MIN: f32 = 0.31508; // iris UV box [0.31508, 0.68492]^2 -> radius 0.18492
const WEYE_GNM_UV_LIMBUS_MAX: f32 = 0.68492;
const WEYE_GNM_UV_PUPIL_MIN: f32  = 0.45015; // pupil UV box [0.45015, 0.54985]^2 -> radius 0.04985
const WEYE_GNM_UV_PUPIL_MAX: f32  = 0.54985;

// ---- GNM v4.0 Exact Canthi, Lid Apex/Nadir & Caruncle/Waterline Anchors (mm & skin_exterior UV) ----
const WEYE_GNM_CANTHUS_MED_L_MM: vec3f = vec3f(20.630, 300.369, 108.912);   // v=6093, sd=+0.015 mm
const WEYE_GNM_CANTHUS_LAT_L_MM: vec3f = vec3f(43.617, 300.850, 105.259);   // v=6126, sd=-0.023 mm
const WEYE_GNM_LID_APEX_L_MM: vec3f    = vec3f(32.569, 306.602, 113.313);   // v=6118, sd=-0.550 mm
const WEYE_GNM_LID_NADIR_L_MM: vec3f   = vec3f(32.526, 297.192, 111.995);   // v=6106, sd=-0.214 mm
const WEYE_GNM_SOCK_MED_L_MM: vec3f    = vec3f(20.788, 300.715, 109.251);  // v=555 deep socket inner corner
const WEYE_GNM_SOCK_LAT_L_MM: vec3f    = vec3f(43.287, 300.533, 105.704);  // v=1041 deep socket outer corner

const WEYE_GNM_CANTHUS_MED_R_MM: vec3f = vec3f(-20.692, 300.429, 108.821);  // v=12221, sd=-0.145 mm
const WEYE_GNM_CANTHUS_LAT_R_MM: vec3f = vec3f(-43.567, 300.933, 105.252);  // v=12254, sd=-0.148 mm
const WEYE_GNM_LID_APEX_R_MM: vec3f    = vec3f(-32.554, 306.640, 113.335);  // v=12246, sd=-0.572 mm
const WEYE_GNM_LID_NADIR_R_MM: vec3f   = vec3f(-32.506, 297.218, 112.005);  // v=12234, sd=-0.333 mm
const WEYE_GNM_SOCK_MED_R_MM: vec3f    = vec3f(-20.795, 300.749, 109.221); // v=6683 deep socket inner corner
const WEYE_GNM_SOCK_LAT_R_MM: vec3f    = vec3f(-43.314, 300.598, 105.759); // v=7169 deep socket outer corner

const WEYE_GNM_CANTHUS_MED_L_UV: vec2f = vec2f(0.55248, 0.62143);
const WEYE_GNM_CANTHUS_LAT_L_UV: vec2f = vec2f(0.59462, 0.63214);
const WEYE_GNM_LID_APEX_L_UV: vec2f    = vec2f(0.56854, 0.64422);
const WEYE_GNM_LID_NADIR_L_UV: vec2f   = vec2f(0.57623, 0.61272);
const WEYE_GNM_CANTHUS_MED_R_UV: vec2f = vec2f(0.44751, 0.62143);
const WEYE_GNM_CANTHUS_LAT_R_UV: vec2f = vec2f(0.40537, 0.63214);
const WEYE_GNM_LID_APEX_R_UV: vec2f    = vec2f(0.43145, 0.64422);
const WEYE_GNM_LID_NADIR_R_UV: vec2f   = vec2f(0.42376, 0.61272);

// Palpebral fissure metrics & UV bounding boxes
const WEYE_GNM_FISSURE_WIDTH_MM: f32  = 23.219; // avg L=23.280, R=23.157
const WEYE_GNM_FISSURE_HEIGHT_MM: f32 = 9.416;  // avg L=9.409, R=9.423
const WEYE_GNM_CANTHAL_TILT_DEG: f32  = 1.23;   // slight upward lateral tilt (+L=1.20, +R=1.26)
const WEYE_GNM_LID_UV_MIN_L: vec2f = vec2f(0.55161, 0.61219);
const WEYE_GNM_LID_UV_MAX_L: vec2f = vec2f(0.59462, 0.64485);
const WEYE_GNM_LID_UV_MIN_R: vec2f = vec2f(0.40537, 0.61219);
const WEYE_GNM_LID_UV_MAX_R: vec2f = vec2f(0.44839, 0.64485);
const WEYE_GNM_BLINK_RESIDUAL_GAP_MM: f32 = 0.710; // OpenXR eyes_closed=1.0 (L=0.704, R=0.717)
```

### Complete 40-Vertex Left Eyelid Rim Profile (Neutral, `skin_exterior`)
Right eye mirrors symmetrically (`-x`, `u' = 1 - u`, rms asymmetry `< 0.25 mm`). Key cardinal indices: `[18]` medial canthus, `[28..29]` upper apex, `[38]` lateral canthus, `[7..8]` lower nadir.

| idx | vert | `pos_mm` (X, Y, Z) | `skin_exterior` UV | `n` (normal) |
|---|---|---|---|---|
|  0 | `6089` | `(42.860, 299.398, 105.865)` | `(0.59395, 0.62832)` | `(-0.75, +0.49, -0.44)` |
|  3 | `6110` | `(39.866, 298.271, 108.994)` | `(0.58982, 0.62132)` | `(-0.56, +0.69, -0.45)` |
|  7 **INF** | `6106` | `(32.526, 297.192, 111.995)` | `(0.57623, 0.61272)` | `(-0.08, +0.83, -0.56)` |
|  8 | `6105` | `(30.336, 297.240, 112.149)` | `(0.57187, 0.61219)` | `(+0.06, +0.83, -0.56)` |
| 12 | `6101` | `(23.580, 298.351, 110.564)` | `(0.55772, 0.61592)` | `(+0.45, +0.73, -0.52)` |
| 16 | `6091` | `(21.134, 299.411, 108.962)` | `(0.55324, 0.61948)` | `(+0.74, +0.66, -0.12)` |
| 18 **MED** | `6093` | `(20.630, 300.369, 108.912)` | `(0.55248, 0.62143)` | `(+0.96, +0.15, -0.23)` |
| 20 | `6095` | `(20.922, 301.566, 109.370)` | `(0.55173, 0.62444)` | `(+0.89, -0.11, -0.45)` |
| 24 | `6123` | `(23.734, 304.169, 111.436)` | `(0.55344, 0.63324)` | `(+0.56, -0.45, -0.70)` |
| 28 | `6119` | `(30.513, 306.566, 113.555)` | `(0.56478, 0.64307)` | `(+0.08, -0.85, -0.52)` |
| 29 **SUP** | `6118` | `(32.569, 306.602, 113.313)` | `(0.56854, 0.64422)` | `(-0.19, -0.79, -0.58)` |
| 32 | `6115` | `(37.847, 305.245, 111.181)` | `(0.58009, 0.64431)` | `(-0.54, -0.58, -0.61)` |
| 36 | `6124` | `(42.546, 301.992, 107.223)` | `(0.59240, 0.63737)` | `(-0.84, -0.14, -0.53)` |
| 38 **LAT** | `6126` | `(43.617, 300.850, 105.259)` | `(0.59462, 0.63214)` | `(-0.91, +0.15, -0.38)` |

---

## 3. Oral Aperture, Vermilion Margin & Incisal Arches (`oral_aperture.wgsl` — prefix `ORAL_`)

> [!NOTE]
> - **Exact ABI match:** arrays below are packed **`vec4f(x_mm, y_upper_mm, y_lower_mm, z_mm)`** ordered from `x_min` (right commissure, `-X`) to `x_max` (left commissure, `+X`), matching `oral_aperture.wgsl` (`08_ines_optics_oral_ear_spec.md:478-508`).
> - **Subtle inner-stomion overbite fold:** on GNM's 58-vert `skin_exterior` mouth loop, the midline has a **`+0.810 mm`** inner opening (`232.863 - 232.053`), whereas near the commissures (`|x| ∈ [19.2, 23.0] mm`) the inner upper-lip edge tucks **`0.13–0.81 mm` below** the lower-lip inner edge. Use `ORAL_GNM_LIP_RIM_33` directly for exact geometry, or `max(s.y, s.z)` where a non-negative opening height is required. The **outer vermilion border** (`ORAL_GNM_VERMILION_OUTER_33`) has `y_upper > y_lower` strictly everywhere (`16.318 mm` tall at midline).
> - **Resting teeth occlusion:** upper central incisal edge `(y=231.20 mm, z=125.47 mm; labial max z=126.08 mm)` vs. lower central incisal edge `(y=230.76 mm, z=123.22 mm; labial max z=123.80 mm)` → **`+2.25 mm` overjet**, **`+0.44 mm` inter-incisal vertical clearance**.

```wgsl
// ---- GNM v4.0 Key Oral Landmarks (mm & skin_exterior UV) ----
const ORAL_GNM_COMMISSURE_R_MM: vec3f       = vec3f(-23.539, 230.746, 117.284); // v=10736 chelion R (-X)
const ORAL_GNM_COMMISSURE_L_MM: vec3f       = vec3f(23.675, 230.727, 117.251);  // v=4608 chelion L (+X)
const ORAL_GNM_STOMION_SUPERIUS_MM: vec3f   = vec3f(-0.032, 232.862, 129.355);   // v=12281 inner upper lip mid
const ORAL_GNM_STOMION_INFERIUS_MM: vec3f   = vec3f(0.050, 232.053, 129.384);   // v=12275 inner lower lip mid
const ORAL_GNM_LABIALE_SUPERIUS_MM: vec3f   = vec3f(0.018, 239.609, 134.806);   // v=12276 outer upper vermilion mid
const ORAL_GNM_LABIALE_INFERIUS_MM: vec3f   = vec3f(0.008, 223.305, 133.194);   // v=12270 outer lower vermilion mid
const ORAL_GNM_CUPIDS_BOW_R_MM: vec3f       = vec3f(-6.336, 240.543, 133.870);  // v=10734 christa philtri R
const ORAL_GNM_CUPIDS_BOW_L_MM: vec3f       = vec3f(6.374, 240.501, 133.888);   // v=4606 christa philtri L
const ORAL_GNM_TONGUE_TIP_MM: vec3f         = vec3f(-0.165, 218.039, 117.890);  // v=14831
const ORAL_GNM_MOUTH_SOCK_BACK_MM: vec3f    = vec3f(-0.005, 247.145, 56.900);   // v=12378 posterior cavity wall
const ORAL_GNM_FISSURE_WIDTH_MM: f32        = 47.214;
const ORAL_GNM_VERMILION_HEIGHT_MID_MM: f32 = 16.304; // upper 6.747 + inner 0.809 + lower 8.748
const ORAL_GNM_INCISOR_OVERJET_MM: f32      = 2.245;  // upper 125.469 - lower 123.224 (labial max 2.277)
const ORAL_GNM_INCISOR_GAP_Y_MM: f32        = 0.436;  // upper 231.197 - lower 230.761

const ORAL_GNM_COMMISSURE_R_UV: vec2f     = vec2f(0.45978, 0.47348);
const ORAL_GNM_COMMISSURE_L_UV: vec2f     = vec2f(0.54021, 0.47348);
const ORAL_GNM_STOMION_SUPERIUS_UV: vec2f = vec2f(0.50000, 0.47187);
const ORAL_GNM_STOMION_INFERIUS_UV: vec2f = vec2f(0.50000, 0.47285); // skin_exterior UV (NOT mouth_sock)
const ORAL_GNM_LABIALE_SUPERIUS_UV: vec2f = vec2f(0.50000, 0.48661);
const ORAL_GNM_LABIALE_INFERIUS_UV: vec2f = vec2f(0.50000, 0.45752);
const ORAL_GNM_CUPIDS_BOW_R_UV: vec2f     = vec2f(0.48820, 0.48603);
const ORAL_GNM_CUPIDS_BOW_L_UV: vec2f     = vec2f(0.51179, 0.48603);

// ---- 33-pt Inner Stomion Oral Aperture: vec4f(x_mm, y_upper_mm, y_lower_mm, z_mm) ----
// Source: skin_exterior 58-vert mouth boundary loop, resampled uniformly in X from chelion R to L.
const ORAL_GNM_LIP_RIM_33: array<vec4f, 33> = array<vec4f, 33>(
    vec4f(-23.539, 230.746, 230.746, 117.284), // [ 0]
    vec4f(-22.063, 230.505, 231.308, 118.399), // [ 1]
    vec4f(-20.588, 230.914, 231.410, 119.573), // [ 2]
    vec4f(-19.112, 231.358, 231.534, 120.788), // [ 3]
    vec4f(-17.637, 231.791, 231.643, 122.039), // [ 4]
    vec4f(-16.161, 232.114, 231.776, 123.245), // [ 5]
    vec4f(-14.686, 232.400, 231.893, 124.373), // [ 6]
    vec4f(-13.211, 232.613, 231.995, 125.386), // [ 7]
    vec4f(-11.735, 232.765, 232.062, 126.287), // [ 8]
    vec4f(-10.260, 232.868, 232.097, 127.072), // [ 9]
    vec4f( -8.784, 232.906, 232.114, 127.722), // [10]
    vec4f( -7.309, 232.924, 232.116, 128.272), // [11]
    vec4f( -5.833, 232.925, 232.098, 128.687), // [12]
    vec4f( -4.358, 232.909, 232.080, 128.987), // [13]
    vec4f( -2.883, 232.891, 232.064, 129.217), // [14]
    vec4f( -1.407, 232.876, 232.056, 129.306), // [15]
    vec4f(  0.068, 232.863, 232.053, 129.367), // [16]
    vec4f(  1.544, 232.875, 232.055, 129.302), // [17]
    vec4f(  3.019, 232.888, 232.060, 129.204), // [18]
    vec4f(  4.495, 232.906, 232.074, 128.972), // [19]
    vec4f(  5.970, 232.919, 232.088, 128.661), // [20]
    vec4f(  7.445, 232.923, 232.103, 128.243), // [21]
    vec4f(  8.921, 232.903, 232.095, 127.682), // [22]
    vec4f( 10.396, 232.865, 232.074, 127.032), // [23]
    vec4f( 11.872, 232.763, 232.035, 126.243), // [24]
    vec4f( 13.347, 232.611, 231.968, 125.334), // [25]
    vec4f( 14.823, 232.398, 231.868, 124.313), // [26]
    vec4f( 16.298, 232.119, 231.751, 123.183), // [27]
    vec4f( 17.773, 231.798, 231.614, 121.979), // [28]
    vec4f( 19.249, 231.368, 231.500, 120.730), // [29]
    vec4f( 20.724, 230.930, 231.374, 119.515), // [30]
    vec4f( 22.200, 230.504, 231.275, 118.355), // [31]
    vec4f( 23.675, 230.727, 230.727, 117.251) // [32]
);

// ---- 33-pt Outer Vermilion Margin: vec4f(x_mm, y_upper_mm, y_lower_mm, z_mm) ----
// Source: upper_lip & lower_lip outer vermilion boundary loops (strictly y_upper >= y_lower).
const ORAL_GNM_VERMILION_OUTER_33: array<vec4f, 33> = array<vec4f, 33>(
    vec4f(-24.285, 230.871, 230.562, 119.506), // [ 0]
    vec4f(-22.760, 232.018, 228.639, 120.501), // [ 1]
    vec4f(-21.236, 233.064, 227.777, 122.162), // [ 2]
    vec4f(-19.711, 234.179, 226.968, 124.009), // [ 3]
    vec4f(-18.187, 235.269, 226.296, 125.704), // [ 4]
    vec4f(-16.663, 236.287, 225.652, 127.213), // [ 5]
    vec4f(-15.138, 237.223, 225.135, 128.529), // [ 6]
    vec4f(-13.614, 238.088, 224.615, 129.693), // [ 7]
    vec4f(-12.089, 238.860, 224.291, 130.661), // [ 8]
    vec4f(-10.565, 239.512, 223.990, 131.496), // [ 9]
    vec4f( -9.040, 240.078, 223.698, 132.232), // [10]
    vec4f( -7.516, 240.340, 223.564, 132.771), // [11]
    vec4f( -5.992, 240.502, 223.445, 133.262), // [12]
    vec4f( -4.467, 240.317, 223.357, 133.560), // [13]
    vec4f( -2.943, 240.117, 223.285, 133.819), // [14]
    vec4f( -1.418, 239.855, 223.295, 133.913), // [15]
    vec4f(  0.106, 239.621, 223.303, 133.994), // [16]
    vec4f(  1.631, 239.838, 223.283, 133.903), // [17]
    vec4f(  3.155, 240.056, 223.262, 133.812), // [18]
    vec4f(  4.679, 240.267, 223.333, 133.526), // [19]
    vec4f(  6.204, 240.477, 223.408, 133.226), // [20]
    vec4f(  7.728, 240.298, 223.515, 132.707), // [21]
    vec4f(  9.253, 240.060, 223.654, 132.151), // [22]
    vec4f( 10.777, 239.495, 223.929, 131.414), // [23]
    vec4f( 12.301, 238.847, 224.216, 130.563), // [24]
    vec4f( 13.826, 238.092, 224.550, 129.591), // [25]
    vec4f( 15.350, 237.225, 225.064, 128.433), // [26]
    vec4f( 16.875, 236.293, 225.571, 127.114), // [27]
    vec4f( 18.399, 235.275, 226.233, 125.600), // [28]
    vec4f( 19.924, 234.195, 226.898, 123.909), // [29]
    vec4f( 21.448, 233.082, 227.722, 122.062), // [30]
    vec4f( 22.972, 232.056, 228.589, 120.415), // [31]
    vec4f( 24.497, 230.943, 230.637, 119.484) // [32]
);

// ---- 17-pt Incisal Arch: vec4f(x_mm, y_upper_edge_mm, y_lower_edge_mm, z_mid_mm) ----
// Source: occlusal crown edge verts of upper_teeth_and_gums & lower_teeth_and_gums across [-23.5, +23.5] mm.
// Upper/lower exact Z stored in companion arrays below (overjet ~2.25 mm at central incisors).
const ORAL_GNM_INCISAL_17: array<vec4f, 17> = array<vec4f, 17>(
    vec4f(-23.500, 233.690, 225.900, 106.222), // [ 0] z_u=107.03 z_l=105.41
    vec4f(-20.562, 233.253, 229.120, 110.752), // [ 1] z_u=111.52 z_l=109.99
    vec4f(-17.625, 231.595, 230.048, 114.778), // [ 2] z_u=116.03 z_l=113.53
    vec4f(-14.688, 232.452, 231.116, 117.805), // [ 3] z_u=118.68 z_l=116.93
    vec4f(-11.750, 232.674, 231.009, 120.822), // [ 4] z_u=121.52 z_l=120.13
    vec4f( -8.812, 232.257, 230.927, 122.903), // [ 5] z_u=123.32 z_l=122.49
    vec4f( -5.875, 231.376, 230.268, 123.780), // [ 6] z_u=124.72 z_l=122.84
    vec4f( -2.938, 231.291, 230.620, 124.295), // [ 7] z_u=125.43 z_l=123.16
    vec4f(  0.000, 231.997, 230.188, 124.191), // [ 8] z_u=125.32 z_l=123.06
    vec4f(  2.938, 231.077, 230.745, 124.160), // [ 9] z_u=125.33 z_l=122.99
    vec4f(  5.875, 231.040, 230.741, 123.761), // [10] z_u=124.47 z_l=123.05
    vec4f(  8.812, 232.946, 231.007, 122.233), // [11] z_u=122.86 z_l=121.60
    vec4f( 11.750, 231.968, 231.440, 119.863), // [12] z_u=120.99 z_l=118.73
    vec4f( 14.688, 231.397, 229.826, 115.805), // [13] z_u=117.98 z_l=113.63
    vec4f( 17.625, 230.755, 230.871, 113.551), // [14] z_u=114.92 z_l=112.18
    vec4f( 20.562, 232.218, 227.866, 109.017), // [15] z_u=110.38 z_l=107.65
    vec4f( 23.500, 232.279, 224.897, 104.790) // [16] z_u=106.44 z_l=103.14
);
const ORAL_GNM_INCISAL_UPPER_17: array<vec3f, 17> = array<vec3f, 17>(
    vec3f(-23.500, 233.690, 107.034),
    vec3f(-20.562, 233.253, 111.518),
    vec3f(-17.625, 231.595, 116.028),
    vec3f(-14.688, 232.452, 118.680),
    vec3f(-11.750, 232.674, 121.515),
    vec3f( -8.812, 232.257, 123.321),
    vec3f( -5.875, 231.376, 124.721),
    vec3f( -2.938, 231.291, 125.429),
    vec3f(  0.000, 231.997, 125.323),
    vec3f(  2.938, 231.077, 125.335),
    vec3f(  5.875, 231.040, 124.473),
    vec3f(  8.812, 232.946, 122.864),
    vec3f( 11.750, 231.968, 120.992),
    vec3f( 14.688, 231.397, 117.983),
    vec3f( 17.625, 230.755, 114.920),
    vec3f( 20.562, 232.218, 110.380),
    vec3f( 23.500, 232.279, 106.443)
);
const ORAL_GNM_INCISAL_LOWER_17: array<vec3f, 17> = array<vec3f, 17>(
    vec3f(-23.500, 225.900, 105.411),
    vec3f(-20.562, 229.120, 109.987),
    vec3f(-17.625, 230.048, 113.527),
    vec3f(-14.688, 231.116, 116.930),
    vec3f(-11.750, 231.009, 120.129),
    vec3f( -8.812, 230.927, 122.486),
    vec3f( -5.875, 230.268, 122.838),
    vec3f( -2.938, 230.620, 123.162),
    vec3f(  0.000, 230.188, 123.060),
    vec3f(  2.938, 230.745, 122.986),
    vec3f(  5.875, 230.741, 123.049),
    vec3f(  8.812, 231.007, 121.603),
    vec3f( 11.750, 231.440, 118.733),
    vec3f( 14.688, 229.826, 113.628),
    vec3f( 17.625, 230.871, 112.181),
    vec3f( 20.562, 227.866, 107.654),
    vec3f( 23.500, 224.897, 103.137)
);
```

---

## 4. Macro Cranial, Nasal, Cheek, Jaw & Ear Landmarks (`continuum_shape_macro.wgsl` — prefix `SHPM_`)

> [!TIP]
> Use prefix **`SHPM_` / `shpm_`** (NOT `CSM_`) per `00_HEADS_BINDING_PREFIX_REGISTRY.md` — `CSM_` belongs to `stdlib/lighting/csm.loft`.
> All bilateral pairs below are **true topological mirror pairs (`mirror_indices[v_L] == v_R`)** with `skin_exterior` UVs. Where a symmetric half-face constant is desired, use `abs(x)` with `SHPM_GNM_*_SYM_MM`.

```wgsl
// ---- Midline Cranial, Nasal, Lip & Chin Anchors (mm) ----
const SHPM_GNM_VERTEX_CROWN_MM              : vec3f = vec3f(-0.035, 407.110, 20.884); // v=12398 uv=(0.60673, 0.94121)
const SHPM_GNM_OPISTHOCRANION_MM            : vec3f = vec3f(-0.089, 315.189, -68.807); // v=12460 uv=(0.95235, 0.83100)
const SHPM_GNM_TRICHION_APPROX_MM           : vec3f = vec3f(-0.105, 359.714, 114.109); // v=12354 uv=(0.50000, 0.76356)
const SHPM_GNM_METOPION_MM                  : vec3f = vec3f(-2.743, 332.585, 123.541); // v= 7698 uv=(0.49413, 0.69244)
const SHPM_GNM_GLABELLA_MM                  : vec3f = vec3f(0.009, 321.345, 125.074); // v=12337 uv=(0.50000, 0.66635)
const SHPM_GNM_NASION_MM                    : vec3f = vec3f(-1.969, 305.647, 123.345); // v= 9970 uv=(0.49554, 0.63541)
const SHPM_GNM_RHINION_MM                   : vec3f = vec3f(0.072, 282.604, 137.723); // v=12309 uv=(0.50000, 0.58031)
const SHPM_GNM_PRONASALE_MM                 : vec3f = vec3f(0.098, 268.344, 146.502); // v=12296 uv=(0.50000, 0.55324)
const SHPM_GNM_SUBNASALE_MM                 : vec3f = vec3f(0.033, 252.448, 131.817); // v=12297 uv=(0.50000, 0.50627)
const SHPM_GNM_LABIALE_SUPERIUS_MM          : vec3f = vec3f(0.018, 239.609, 134.806); // v=12276 uv=(0.50000, 0.48661)
const SHPM_GNM_STOMION_SUPERIUS_MM          : vec3f = vec3f(-0.032, 232.862, 129.355); // v=12281 uv=(0.50000, 0.47187)
const SHPM_GNM_STOMION_INFERIUS_MM          : vec3f = vec3f(0.050, 232.053, 129.384); // v=12275 uv=(0.50000, 0.47285)
const SHPM_GNM_LABIALE_INFERIUS_MM          : vec3f = vec3f(0.008, 223.305, 133.194); // v=12270 uv=(0.50000, 0.45752)
const SHPM_GNM_LABIOMENTAL_SULCUS_MM        : vec3f = vec3f(0.011, 214.230, 127.426); // v=12266 uv=(0.50000, 0.43848)
const SHPM_GNM_POGONION_MM                  : vec3f = vec3f(0.005, 200.357, 128.658); // v=12260 uv=(0.50000, 0.41102)
const SHPM_GNM_GNATHION_MM                  : vec3f = vec3f(0.058, 185.312, 111.049); // v=12346 uv=(0.50000, 0.36394)
const SHPM_GNM_MENTON_MM                    : vec3f = vec3f(0.063, 179.758, 90.147); // v=12343 uv=(0.50000, 0.32893)
const SHPM_GNM_CERVICOMENTAL_MM             : vec3f = vec3f(0.039, 177.017, 80.368); // v=12374 uv=(0.50000, 0.31322)

// ---- Bilateral Facial & Ear Anchors (exact Left +X, symmetric half-face) ----
// Mirror right side by negating .x (exact L/R scan asymmetry < 0.25 mm; full L/R table below).
const SHPM_GNM_ALARE_WING_APEX_L_MM           : vec3f = vec3f(18.386, 262.303, 125.454); // vL= 3986 vR=10114 uvL=(0.54279, 0.53653)
const SHPM_GNM_SUBALARE_CREASE_L_MM           : vec3f = vec3f(21.214, 259.620, 120.286); // vL= 3793 vR= 9921 uvL=(0.55454, 0.53336)
const SHPM_GNM_BROW_RIDGE_MEDIAL_L_MM         : vec3f = vec3f(13.049, 324.320, 124.619); // vL= 1549 vR= 7677 uvL=(0.52689, 0.67496)
const SHPM_GNM_BROW_RIDGE_MID_ARCH_L_MM       : vec3f = vec3f(26.956, 319.820, 121.682); // vL=  963 vR= 7091 uvL=(0.55236, 0.67241)
const SHPM_GNM_BROW_RIDGE_LATERAL_L_MM        : vec3f = vec3f(42.526, 315.245, 114.837); // vL= 1453 vR= 7581 uvL=(0.58328, 0.66993)
const SHPM_GNM_FRONTAL_EMINENCE_L_MM          : vec3f = vec3f(17.312, 335.340, 121.428); // vL= 2008 vR= 8136 uvL=(0.53486, 0.70376)
const SHPM_GNM_TEMPLE_CENTER_L_MM             : vec3f = vec3f(73.069, 282.282, 64.214); // vL= 4989 vR=11117 uvL=(0.70155, 0.61029)
const SHPM_GNM_INFRAORBITAL_RIM_L_MM          : vec3f = vec3f(30.838, 286.122, 113.443); // vL= 4752 vR=10880 uvL=(0.57328, 0.59147)
const SHPM_GNM_MALAR_EMINENCE_L_MM            : vec3f = vec3f(41.780, 261.685, 116.151); // vL= 1412 vR= 7540 uvL=(0.59128, 0.54355)
const SHPM_GNM_MALAR_ANTERIOR_L_MM            : vec3f = vec3f(35.833, 261.046, 118.796); // vL= 1408 vR= 7536 uvL=(0.57973, 0.54167)
const SHPM_GNM_ZYGION_ARCH_L_MM               : vec3f = vec3f(75.287, 295.301, 39.318); // vL= 2713 vR= 8841 uvL=(0.74481, 0.65989)
const SHPM_GNM_BUCCAL_HOLLOW_L_MM             : vec3f = vec3f(58.485, 233.125, 90.172); // vL=  706 vR= 6834 uvL=(0.64997, 0.47474)
const SHPM_GNM_GONION_MANDIBLE_ANGLE_L_MM     : vec3f = vec3f(57.081, 213.409, 49.844); // vL= 2294 vR= 8422 uvL=(0.70914, 0.40976)
const SHPM_GNM_EAR_SUPERAURALE_L_MM           : vec3f = vec3f(77.795, 301.902, 19.744); // vL= 2930 vR= 9058 uvL=(0.79933, 0.69085)
const SHPM_GNM_EAR_SUBAURALE_L_MM             : vec3f = vec3f(71.322, 242.243, 33.014); // vL= 2485 vR= 8613 uvL=(0.78905, 0.51464)
const SHPM_GNM_EAR_POSTAURALE_L_MM            : vec3f = vec3f(86.000, 280.632, 1.168); // vL= 2374 vR= 8502 uvL=(0.83379, 0.62145)
const SHPM_GNM_EAR_HELIX_LATERAL_L_MM         : vec3f = vec3f(91.422, 292.222, 6.081); // vL= 2441 vR= 8569 uvL=(0.82218, 0.64084)
const SHPM_GNM_EAR_PREAURALE_L_MM             : vec3f = vec3f(75.221, 285.781, 35.225); // vL= 4974 vR=11102 uvL=(0.74950, 0.63632)
const SHPM_GNM_EAR_ANTIHELIX_L_MM             : vec3f = vec3f(85.568, 291.837, 12.476); // vL= 2957 vR= 9085 uvL=(0.80572, 0.64212)
const SHPM_GNM_EAR_TRAGUS_L_MM                : vec3f = vec3f(73.970, 275.536, 34.051); // vL= 2998 vR= 9126 uvL=(0.74635, 0.60219)
const SHPM_GNM_EAR_CONCHA_MEATUS_L_MM         : vec3f = vec3f(69.110, 270.217, 24.604); // vL= 4434 vR=10562 uvL=(0.76782, 0.58676)

// ---- Nostril Rim Centers (22-vert skin_exterior boundary loops, mm) ----
const SHPM_GNM_NOSTRIL_CENTER_L_MM          : vec3f = vec3f(7.386, 259.448, 134.002); // x=[4.26,11.78] y=[257.54,262.21] z=[128.92,138.69]
const SHPM_GNM_NOSTRIL_CENTER_R_MM          : vec3f = vec3f(-7.293, 259.473, 133.980); // x=[-11.69,-4.16] y=[257.55,262.26] z=[128.87,138.69]

// ---- Key Bilateral skin_exterior UV Constants (L side; mirror u' = 1 - u for R) ----
const SHPM_GNM_ALARE_WING_APEX_L_UV           : vec2f = vec2f(0.54279, 0.53653);
const SHPM_GNM_SUBALARE_CREASE_L_UV           : vec2f = vec2f(0.55454, 0.53336);
const SHPM_GNM_BROW_RIDGE_MEDIAL_L_UV         : vec2f = vec2f(0.52689, 0.67496);
const SHPM_GNM_BROW_RIDGE_MID_ARCH_L_UV       : vec2f = vec2f(0.55236, 0.67241);
const SHPM_GNM_BROW_RIDGE_LATERAL_L_UV        : vec2f = vec2f(0.58328, 0.66993);
const SHPM_GNM_FRONTAL_EMINENCE_L_UV          : vec2f = vec2f(0.53486, 0.70376);
const SHPM_GNM_TEMPLE_CENTER_L_UV             : vec2f = vec2f(0.70155, 0.61029);
const SHPM_GNM_INFRAORBITAL_RIM_L_UV          : vec2f = vec2f(0.57328, 0.59147);
const SHPM_GNM_MALAR_EMINENCE_L_UV            : vec2f = vec2f(0.59128, 0.54355);
const SHPM_GNM_MALAR_ANTERIOR_L_UV            : vec2f = vec2f(0.57973, 0.54167);
const SHPM_GNM_ZYGION_ARCH_L_UV               : vec2f = vec2f(0.74481, 0.65989);
const SHPM_GNM_BUCCAL_HOLLOW_L_UV             : vec2f = vec2f(0.64997, 0.47474);
const SHPM_GNM_GONION_MANDIBLE_ANGLE_L_UV     : vec2f = vec2f(0.70914, 0.40976);
const SHPM_GNM_EAR_SUPERAURALE_L_UV           : vec2f = vec2f(0.79933, 0.69085);
const SHPM_GNM_EAR_SUBAURALE_L_UV             : vec2f = vec2f(0.78905, 0.51464);
const SHPM_GNM_EAR_POSTAURALE_L_UV            : vec2f = vec2f(0.83379, 0.62145);
const SHPM_GNM_EAR_HELIX_LATERAL_L_UV         : vec2f = vec2f(0.82218, 0.64084);
const SHPM_GNM_EAR_PREAURALE_L_UV             : vec2f = vec2f(0.74950, 0.63632);
const SHPM_GNM_EAR_ANTIHELIX_L_UV             : vec2f = vec2f(0.80572, 0.64212);
const SHPM_GNM_EAR_TRAGUS_L_UV                : vec2f = vec2f(0.74635, 0.60219);
const SHPM_GNM_EAR_CONCHA_MEATUS_L_UV         : vec2f = vec2f(0.76782, 0.58676);
```

### Full Bilateral Mirror Verification Table (Exact L, Exact R, Asymmetry Δ)

| Landmark | `v_L` | `pos_L` (mm) | `pos_R` (mm) | `uv_L` (`skin_ext`) | Asym `(Δx, Δy, Δz)` mm |
|---|---|---|---|---|---|
| `eye_medial_canthus` | `6093` | `(20.630, 300.369, 108.912)` | `(-20.692, 300.429, 108.821)` | `(0.55248, 0.62143)` | `(-0.062, -0.060, +0.091)` |
| `eye_lateral_canthus` | `6126` | `(43.617, 300.850, 105.259)` | `(-43.567, 300.933, 105.252)` | `(0.59462, 0.63214)` | `(+0.050, -0.083, +0.007)` |
| `eye_upper_lid_apex` | `6118` | `(32.569, 306.602, 113.313)` | `(-32.554, 306.640, 113.335)` | `(0.56854, 0.64422)` | `(+0.015, -0.039, -0.022)` |
| `eye_lower_lid_nadir` | `6106` | `(32.526, 297.192, 111.995)` | `(-32.506, 297.218, 112.005)` | `(0.57623, 0.61272)` | `(+0.021, -0.025, -0.010)` |
| `eye_socket_med_deep` | `555` | `(20.788, 300.715, 109.251)` | `(-20.795, 300.749, 109.221)` | `(0.55134, 0.62262)` | `(-0.008, -0.035, +0.029)` |
| `eye_socket_lat_deep` | `1041` | `(43.287, 300.533, 105.704)` | `(-43.314, 300.598, 105.759)` | `(0.59564, 0.63235)` | `(-0.027, -0.066, -0.055)` |
| `oral_commissure` | `4608` | `(23.675, 230.727, 117.251)` | `(-23.539, 230.746, 117.284)` | `(0.54021, 0.47348)` | `(+0.137, -0.019, -0.033)` |
| `cupids_bow_peak` | `4606` | `(6.374, 240.501, 133.888)` | `(-6.336, 240.543, 133.870)` | `(0.51179, 0.48603)` | `(+0.037, -0.043, +0.019)` |
| `vermilion_outer_ul_corner` | `4573` | `(24.335, 230.943, 119.577)` | `(-24.108, 230.871, 119.595)` | `(0.54720, 0.47060)` | `(+0.227, +0.072, -0.019)` |
| `vermilion_outer_ll_corner` | `5155` | `(24.497, 230.637, 119.392)` | `(-24.285, 230.562, 119.416)` | `(0.54712, 0.46914)` | `(+0.212, +0.075, -0.024)` |
| `alare_wing_apex` | `3986` | `(18.386, 262.303, 125.454)` | `(-18.298, 262.315, 125.413)` | `(0.54279, 0.53653)` | `(+0.088, -0.012, +0.040)` |
| `subalare_crease` | `3793` | `(21.214, 259.620, 120.286)` | `(-21.207, 259.581, 120.322)` | `(0.55454, 0.53336)` | `(+0.007, +0.040, -0.036)` |
| `brow_ridge_medial` | `1549` | `(13.049, 324.320, 124.619)` | `(-13.085, 324.327, 124.609)` | `(0.52689, 0.67496)` | `(-0.036, -0.008, +0.010)` |
| `brow_ridge_mid_arch` | `963` | `(26.956, 319.820, 121.682)` | `(-26.930, 319.896, 121.666)` | `(0.55236, 0.67241)` | `(+0.025, -0.076, +0.016)` |
| `brow_ridge_lateral` | `1453` | `(42.526, 315.245, 114.837)` | `(-42.480, 315.191, 114.808)` | `(0.58328, 0.66993)` | `(+0.045, +0.054, +0.028)` |
| `frontal_eminence` | `2008` | `(17.312, 335.340, 121.428)` | `(-17.436, 335.362, 121.455)` | `(0.53486, 0.70376)` | `(-0.125, -0.022, -0.026)` |
| `temple_center` | `4989` | `(73.069, 282.282, 64.214)` | `(-73.147, 282.271, 64.016)` | `(0.70155, 0.61029)` | `(-0.078, +0.012, +0.197)` |
| `infraorbital_rim` | `4752` | `(30.838, 286.122, 113.443)` | `(-30.764, 286.152, 113.503)` | `(0.57328, 0.59147)` | `(+0.074, -0.031, -0.060)` |
| `malar_eminence` | `1412` | `(41.780, 261.685, 116.151)` | `(-41.831, 261.532, 116.213)` | `(0.59128, 0.54355)` | `(-0.051, +0.152, -0.062)` |
| `malar_anterior` | `1408` | `(35.833, 261.046, 118.796)` | `(-35.875, 260.909, 118.891)` | `(0.57973, 0.54167)` | `(-0.042, +0.137, -0.095)` |
| `zygion_arch` | `2713` | `(75.287, 295.301, 39.318)` | `(-75.370, 295.326, 39.145)` | `(0.74481, 0.65989)` | `(-0.083, -0.025, +0.173)` |
| `buccal_hollow` | `706` | `(58.485, 233.125, 90.172)` | `(-58.531, 232.925, 90.114)` | `(0.64997, 0.47474)` | `(-0.046, +0.200, +0.058)` |
| `gonion_mandible_angle` | `2294` | `(57.081, 213.409, 49.844)` | `(-57.082, 213.397, 49.805)` | `(0.70914, 0.40976)` | `(-0.001, +0.011, +0.039)` |
| `ear_superaurale` | `2930` | `(77.795, 301.902, 19.744)` | `(-77.844, 301.947, 19.561)` | `(0.79933, 0.69085)` | `(-0.049, -0.045, +0.184)` |
| `ear_subaurale` | `2485` | `(71.322, 242.243, 33.014)` | `(-71.417, 242.279, 32.935)` | `(0.78905, 0.51464)` | `(-0.095, -0.036, +0.079)` |
| `ear_postaurale` | `2374` | `(86.000, 280.632, 1.168)` | `(-85.937, 280.665, 0.967)` | `(0.83379, 0.62145)` | `(+0.063, -0.032, +0.202)` |
| `ear_helix_lateral` | `2441` | `(91.422, 292.222, 6.081)` | `(-91.354, 292.272, 5.935)` | `(0.82218, 0.64084)` | `(+0.068, -0.049, +0.146)` |
| `ear_preaurale` | `4974` | `(75.221, 285.781, 35.225)` | `(-75.361, 285.784, 35.076)` | `(0.74950, 0.63632)` | `(-0.140, -0.003, +0.149)` |
| `ear_antihelix` | `2957` | `(85.568, 291.837, 12.476)` | `(-85.540, 291.814, 12.271)` | `(0.80572, 0.64212)` | `(+0.028, +0.023, +0.205)` |
| `ear_tragus` | `2998` | `(73.970, 275.536, 34.051)` | `(-74.099, 275.543, 33.928)` | `(0.74635, 0.60219)` | `(-0.129, -0.007, +0.123)` |
| `ear_concha_meatus` | `4434` | `(69.110, 270.217, 24.604)` | `(-69.177, 270.212, 24.514)` | `(0.76782, 0.58676)` | `(-0.067, +0.005, +0.091)` |

---

## 5. Quick Reference: UV Atlas Island Bounds (`gnm_head.npz` / `gnm_openxr_head.npz`)

| Vertex Group | Verts | `u` range | `v` range | Notes |
|---|---|---|---|---|
| `skin_exterior` | `11460` | `[0.0104, 0.9896]` | `[0.0427, 0.9692]` | Main head/face/neck/ear atlas (symmetric across `u=0.5`) |
| `left_eye` | `771` | `[0.0116, 0.9887]` | `[0.0128, 0.9885]` | Shared eye UV `[0..1]²`; iris `[0.315,0.685]²`, pupil `[0.450,0.550]²` |
| `right_eye` | `771` | `[0.0116, 0.9887]` | `[0.0128, 0.9885]` | Identical UV space to `left_eye` |
| `ears` | `1054` | `[0.1454, 0.8545]` | `[0.5105, 0.6909]` | Symmetric lateral islands; `L: u∈[0.746,0.855]`, `R: u∈[0.145,0.254]` |
| `nose_region` | `889` | `[0.4446, 0.5553]` | `[0.5063, 0.6355]` | Centered on `u=0.5`, `v∈[0.506,0.635]` |
| `forehead_region` | `371` | `[0.3007, 0.6993]` | `[0.6480, 0.7636]` | Centered on `u=0.5`, `v∈[0.648,0.764]` |
| `left_brow_region` | `152` | `[0.5210, 0.6470]` | `[0.6334, 0.6957]` | `u∈[0.521,0.647]`, `v∈[0.633,0.696]` |
| `right_brow_region` | `152` | `[0.3530, 0.4790]` | `[0.6334, 0.6957]` | `u∈[0.353,0.479]`, `v∈[0.633,0.696]` |
| `mouth_sock` | `406` | `[0.8690, 0.9898]` | `[0.9170, 0.9889]` | Packed corner island `u∈[0.869,0.990]`, `v∈[0.917,0.989]` |
| `tongue` | `933` | `[0.0117, 0.9883]` | `[0.0108, 0.6066]` | Separate island `u∈[0.012,0.988]`, `v∈[0.011,0.607]` |
| `upper_teeth_and_gums` | `1440` | `[0.0049, 0.9825]` | `[0.0072, 0.9837]` | Full UV tile `[0.005,0.983]×[0.007,0.984]` |
| `lower_teeth_and_gums` | `1440` | `[0.0049, 0.9806]` | `[0.0072, 0.9980]` | Full UV tile `[0.005,0.981]×[0.007,0.998]` |

---

## 6. Key Anatomical Dimensions Summary (for `142` CC Creases & Sanity Checks)

| Metric | GNM v4.0 Neutral Value |
|---|---|
| Cranial height (menton → vertex) | `227.352 mm` (`407.110 - 179.758`) |
| Morphological face height (nasion → menton) | `125.889 mm` (`305.647 - 179.758`) |
| Head AP depth (opisthocranion → glabella / pronasale) | `193.881 mm` / `215.309 mm` |
| Bizygomatic breadth (`zygion L ↔ R`) | `150.657 mm` |
| Bigonial breadth (`gonion L ↔ R`, mid-ramus corner) | `~114.2 mm` (`±57.1 mm`) |
| Biocular / inner-canthal width (`med L ↔ R`) | `41.322 mm` |
| Outer-canthal width (`lat L ↔ R`) | `87.184 mm` |
| IPD (joints / pupil centers) | `61.705 mm` / `61.751 mm` |
| Eyeball outer globe Ø / cornea R / limbus Ø / pupil Ø | `29.20 mm` / `7.24 mm` / `10.51 mm` / `5.25 mm` |
| Nose height (nasion → subnasale) / width (`alare L ↔ R`) | `53.197 mm` / `~36.78 mm` |
| Oral fissure width (`chelion L ↔ R`) | `47.214 mm` |
| Ear height / AP width / lateral protrusion (avg L/R) | `59.66 mm` / `34.08 mm` / `25.11 mm` |

*All measurements computed directly from `out/character-weights/gnm_head.npz` and verified identical to `gnm_openxr_head.npz` via Python/NumPy on 2026-12-29. Zero source code modified.*
