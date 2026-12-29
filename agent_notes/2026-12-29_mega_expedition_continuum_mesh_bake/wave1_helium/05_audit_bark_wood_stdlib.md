# Helium-05 Audit: Stdlib Bark & Wood Materials

**Scope (read-only audit):**
- [continuum_bark.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.wgsl) (+ [continuum_bark.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.loft))
- [bark_wood_study.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl) (+ [bark_wood_study.loft](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.loft))
- [bark_observation.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/bark_observation.wgsl)
- [tree_bark.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/tree_bark.wgsl)
- [continuum_driftwood.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_driftwood.wgsl) (+ [continuum_driftwood.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_driftwood.loft), [continuum_driftwood_deposit.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_driftwood_deposit.wgsl))

**Cross-checked integration targets:**
- [north_shore_v7.loft](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft), [world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl), [site_common.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/site_common.wgsl)
- [ravine_loft.loft](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft), [ravine_botany.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_botany.wgsl), [ravine_gorge.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_gorge.wgsl)
- Reference consumers: [continuum_cedar_tree/main.loft](file:///Users/nicholasbardy/git/loft/scenes/continuum_cedar_tree/main.loft), [bark_view.wgsl](file:///Users/nicholasbardy/git/loft/scenes/continuum_granite_bark_sheet/bark_view.wgsl)

---

## 1. Executive Summary Matrix

| File | Primary Entry Point(s) | Coord Units | Topology / Wrap | Physical Channels Returned | Uses Continuum Bank? | Fragment `dpdx`/`dpdy`? |
|---|---|---|---|---|---|---|
| `continuum_bark.wgsl` | `continuum_bark_cylinder`, `continuum_bark_surface`, `bark_cut_surface`, `bark_furrows`, `bark_wound`, `bark_field` | **Metres** (`uv` in m, `radius_m`, `fp: MaterialFootprint`) | **Wrapped cylinder** when `circumference_m > 0`, **open sheet** when `circumference_m == 0` | `BarkSurface { albedo, normal, roughness, height_m }` | **Yes** (`ContinuumBank` 2×256² @ 0.102 mm & 4 mm/texel via `study_chart`) | **No** (caller builds `MaterialFootprint`) |
| `bark_wood_study.wgsl` | `old_growth_cedar_bark_face`, `knotted_burl_heartwood_face`, `burnished_ash_staff_face`, `weathered_split_timber_face`, `wood_face`, `wood_charts`, `wood_raster_face`, `wood_finish` | **Millimetres** (`mm: vec2f`), **`fp` in metres**; `wood_finish` converts `p` (m) → mm | **Open sheet** (unbounded 2D noise/cell planes; **not** periodic in U) | `WoodFace { color, height (mm), rough, fibre, micro_mm, oil, fabric_chart, detail_charts[4] }`; `wood_finish` → `MicroSurface` | **No** (pure analytic procedural) | `wood_finish` & `wood_raster_face` **Yes**; `*_face` & `wood_charts` **No** |
| `bark_observation.wgsl` | `study_bark_texel`, `study_native_texel`, `study_fine_origin` | **Metres** (`uv_m`, `fp_m`) → internally ×1000 to mm | **Open sheet** | `StudyObservation { color, slope (m/m), height_m, r4, phase }` | **No** (feeds `continuum_study_deposit.wgsl` & `study_chart` hand-lens) | **No** (3-tap finite diff) |
| `tree_bark.wgsl` | `tree_bark`, `tb_band`, `tb_line`, `tb_plates` | **Metres** (`p`, `radius`, `length_m`, `pixel`), `uv` normalized `[0,1)²` | **Wrapped cylinder** (3D BCC noise on `(r cos θ, r sin θ, v·L)` + integer-wrapped Voronoi `column = (x%count+count)%count`) | `TreeBark { albedo, normal, cavity, rough, moss }` | **No** (pure analytic, BCC 3D) | **No** (caller supplies `pixel` in m) |
| `continuum_driftwood.wgsl` | `continuum_driftwood_surface`, `continuum_driftwood_eval_brdf`, `driftwood_macro`, `driftwood_donor_texel`, `driftwood_weathered_donor` | **Metres** (`wood_uv`: x across grain, y along fiber; `p_ws`, `waterline_y`) | **Donor is periodic** on `[0,1)²` = `0.512 × 0.512 m`; **macro is open 2D/3D** (not wrapped) | `DriftwoodSurface` (12 fields incl. aniso `rough_along`/`rough_across`, `fiber_tangent`, `f0`, `wetness`, `water_film`, `sheen`, `check_open`, `algae`) | **Yes** (`ContinuumBank` 2×256² @ 2 mm/texel, `gain=0.26`) | **No** (caller supplies `MaterialFootprint`) |

---

## 2. File-by-File Complete Function & Channel Catalog

### 2.1 `stdlib/materials/continuum_bark.wgsl` (285 lines)

**Companion Loft API ([continuum_bark.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.loft)):**
- `continuum_bark_inputs(seed: u) -> ContinuumState` — calls `continuum_bark_finish_inputs(seed, 0)`.
- `continuum_bark_finish_inputs(seed: u, finish: f) -> ContinuumState` — `continuum_inputs([0, finish, 0, 0], seed, 4, 0.5, [0.000102, 0.004])`:
  - `recipe_rev = 4`, `gain = 0.5`
  - Bank 0 (fine inset): `pitch0 = 0.000102 m/texel` → `256 × 0.000102 = 26.112 mm` span (stores broad-subtracted residual because `subtract_broad = 1`).
  - Bank 1 (broad face): `pitch1 = 0.004 m/texel` → `256 × 0.004 = 1.024 m` span.
- `continuum_bark_growth(furrow_depth: f, moss_amount: f, wound_density: f) -> v3` — defaults `(1.0, 0.48, 0.23)`.
  - `furrow_depth`: 0.25–2.0 (scales furrow relief).
  - `moss_amount`: 0–1 (crevice moss colonization).
  - `wound_density`: 0–1 (branch-wound occupancy; hard-core spacing `0.84 m` pitch, disabled when `0 < period < 0.34 m`).
- `schedule continuum_bark(inputs)` — allocates `ContinuumBank` (174,762 × `ContinuumRow`) + `ContinuumStatus` (1 × `ContinuumState`), dispatches `continuum_study_donors` with `study = "../textures/bark_wood_study.wgsl"`, `observer = "bark_observation.wgsl"`, `face = "study_bark_texel"`, `fine = "study_bark_texel"`, `subtract_broad = 1`, then `continuum_reduce_and_publish`.

**Structs:**
- `BarkChart { uv: vec2f, circumference_m: f32, frame_ws: mat3x3f, u_per_m: f32 }`
  - `uv.x` = arc length around circumference (m); `uv.y` = axial height/length along stem (m).
  - `circumference_m == 0.0` selects an **open sheet**; `> 0.0` wraps integer column counts seamlessly.
  - `frame_ws` columns: `[tangent_u, tangent_v_axial, normal_radial]` (world space, unit orthonormal).
  - `u_per_m` = chart-to-surface circumference stretch factor (`1.0` on true cylinder of radius `radius_m`; `r_chart / r_actual` on tapered/fluted stems so slopes & footprints stay metric).
- `BarkSurface { albedo: vec3f, normal: vec3f, roughness: f32, height_m: f32 }`
- `BarkCut { height: f32, slope: vec2f, opening: f32, shoulder: f32, damp: f32 }`

**Functions:**
1. `continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart`
   - Y-up cylinder centered on `(0, *, 0)` in local metres.
   - `angle = 2π * fract(atan2(n.x, n.z) / 2π)` ∈ `[0, 2π)`.
   - `uv = (angle * radius_m, p.y)`, `circumference_m = 2π * radius_m`, `frame_ws = mat3x3f((n.z,0,-n.x), (0,1,0), n)`, `u_per_m = 1.0`.
   - **Caution:** Zero-radius / pole (`p.x == p.z == 0`) produces NaN in `normalize(vec3f(p.x,0,p.z))`. Guard before calling on capped poles or tapered tips.
2. `bark_wrap(i: i32, count: i32) -> i32` — positive modulo wrap when `count > 0`, passthrough when `count <= 0`.
3. `bark_columns(period: f32, pitch: f32) -> i32` — `max(1, i32(round(period/pitch)))` if `period > 0`, else `0`.
4. `bark_pitch(period: f32, count: i32, nominal: f32) -> f32` — Metal-safe numerator select avoiding `/0` on open sheets.
5. `bark_event(key: vec2i, count: i32, seed: u32) -> u32` — wrapped-X hash via `continuum_hash`.
6. `bark_jet(x: f32, width: f32, speed: f32, a: f32, da: f32) -> vec3f` — Gaussian ridge `(val, du, dv)`.
7. `bark_taper(x: f32, inner: f32, outer: f32) -> vec2f` — C¹ smoothstep window + derivative.
8. `bark_furrows(uv: vec2f, period: f32, fp: f32, seed: u32, depth: f32, cedar: bool) -> BarkCut`
   - `cedar = true`: overlapping short scales (`spacing = 0.108 m`, `rise = 0.214 m`), skirt taper inside 3-column neighborhood (safe on small billets), raised curled outer lip + broad flank, tangent cubic secondary forks.
   - `cedar = false`: long continuous furrows (`spacing = 0.29 m`, `rise = 0.73 m`), wider width & half-length, secondary forks (note: passes `0.` instead of `de*amp+end*derivative` for child `da` when `!cedar`).
   - Units: `uv`, `period`, `fp` in metres; `height` in metres; `slope` in m/m.
9. `bark_wound(uv: vec2f, period: f32, fp: f32, seed: u32, density: f32) -> BarkCut`
   - `0.84 m` grid with `0.60 m` hard-core spacing; disabled if `0 < period < 0.34 m`.
   - Returns oblique callus-rimmed seam in metres / m/m.
10. `bark_field(uv: vec2f, period: f32, spacing: vec2f, seed: u32) -> vec3f`
    - Smoothstep-interpolated value noise + analytic `(du, dv)` gradient in wrapped chart metres.
11. `bark_cut_surface(chart: BarkChart, fp: MaterialFootprint, state: ContinuumState, growth: vec3f, billet: bool, hand_lens: bool) -> BarkSurface`
    - Centers `uv.x` safely near back branch (`anchor = select(1., 2., centered < -0.4375*period)`) to preserve float precision across the seam.
    - Reads `timber = bitcast<f32>(state.p1)` → `cedar = timber < 0.5`.
    - **Cedar path (`finish < 0.5`, i.e., `old_growth_cedar_bark_face` donor):**
      - Applies smooth multi-scale cambium drift (`bark_field` at `(0.210, 0.285)` and `(0.410, 0.590)`), pulls both slope moments and footprint through exact Jacobian `j`.
      - Calls `study_chart(warped, period, major, state, false, cedar_gain, hand_lens)` (note: `rotate = false` preserves axial fiber direction!).
      - Blends oxidized bast (`fiber * (0.48, 0.34, 0.35)`), weathered silver-grey rind (`fiber * (0.58, 0.63, 0.72) + (0.025, 0.024, 0.026)`), dark split recesses, micro-flake lattice (`0.014 × 0.047 m`, LOD-folded variance `(13/175)·0.0035²`), and crevice moss (`(0.051, 0.069, 0.035)`).
      - Roughness clamped `[0.57, 1.0]`, height scaled `0.84 * donor_h + f.height + wound.height + flake`.
    - **Non-cedar path (`finish >= 0.5`):**
      - Applies sparse axial shear outside `|uv.y| ∈ [0.22, 0.59]` (leaving central 480 mm chart unbent).
      - Uses `macro_weight = 0.36` to add subtle furrow/wound relief, wet darkening, bast tint, and moss `(0.062, 0.079, 0.034)`.
      - Roughness clamped `[0.18, 1.0]`.
12. `continuum_bark_surface(chart, fp, state, growth) -> BarkSurface` — thin wrapper calling `bark_cut_surface(..., false, false)`.

**Dependencies:**
- `stdlib/materials/continuum.wgsl` (`ContinuumState`, `ContinuumTexel`, `MaterialFootprint`, `continuum_hash`, `continuum_major_axis`, `continuum_pullback`, `continuum_reconstruct_moments`)
- `stdlib/textures/study_observation.wgsl` (`study_chart`, `StudyObservation` — which transitively requires `study_native_texel`!)
- `stdlib/materials/bark_observation.wgsl` (`study_bark_texel`, `study_native_texel`, `study_fine_origin`)
- `stdlib/textures/bark_wood_study.wgsl` (and its transitive stack: `noise/value3.wgsl`, `noise/grad_deriv.wgsl`, `noise/ridged_spectra.wgsl`, `textures/micro_filter.wgsl`, `textures/micro_atoms.wgsl`, `materials/dfg_lut.wgsl`, `materials/openpbr.wgsl`, `materials/micro_surface.wgsl`)
- Consumer must bind `ContinuumBank` + `ContinuumStatus` and define `fn continuum_load(i: u32) -> ContinuumRow`.
- Note: `study_observation.wgsl` unconditionally references `study_native_texel(...)` inside `if hand_lens && ...`, so WGSL compiles that dependency even when `hand_lens = false`. Keep the study stack included (just like `scenes/continuum_cedar_tree/main.loft`).

---

### 2.2 `stdlib/textures/bark_wood_study.wgsl` (277 lines)

**Coordinate convention:**
- `WoodPitches = array<f32, 7>` (filter pitches in cycles per tap / chart-space derivatives scaled by `fp`).
- `*_face(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace`:
  - `mm` is **millimetres** (`x` = across fiber/circumferential, `y` = along axial stem).
  - `fp` is **metres** (used explicitly in `burnished_ash_staff_face` as `1000. * fp / 0.59`).
  - **Open sheet** (unbounded 2D noise/cell lattices; **NOT** periodic in U — wrapping around a cylinder requires either `study_chart` overlapping patches inside `continuum_bark`, or seamless tiling externally).
- `wood_mm(p: vec3f) -> vec2f` = `1000. * vec2f(p.x + 0.58 * p.z, p.y - 0.16 * p.z)` (slanted studio-bevel projection, m → mm).

**Output struct `WoodFace`:**
- `color: vec3f` — linear albedo (may be slightly `< 0.003` before caller clamps with `max(f.color, vec3f(0.003))`).
- `height: f32` — **millimetres** (multiply by `0.001` for metres!).
- `rough: f32` — base isotropic roughness (before microrelief variance folding).
- `fibre: vec2f` — dimensionless chart for `mc_microrelief` / `mc_microrelief_differentials`.
- `micro_mm: f32` — microrelief amplitude in mm (`0.021` cedar, `0.010` burl, `0.0028` ash, `0.012` timber).
- `oil: f32` — `[0, 1]` hand-oil / coat mask (nonzero only on `burnished_ash_staff_face`).
- `fabric_chart: vec2f` — base chart for pitch entries `[0..2]`.
- `detail_charts: array<vec2f, 4>` — charts for pitch entries `[3..6]`.

**Functions:**
- `wood_mm(p: vec3f) -> vec2f`
- `wood_noise(q: vec2f) -> f32` — signed `[-1, 1]` via `noised2`.
- `wood_wave(t: f32) -> f32` — `sin(2π·t)`.
- `wood_band(q: vec2f, pitch: f32) -> f32` — bandlimited noise.
- `wood_check(q: vec2f, pitch: vec2f, width: f32, seed: f32) -> WoodCheck { opening, bank, step }` — finite cell-local drying check.
- `wood_fabric(q: vec2f, sc: WoodPitches) -> f32` — 3-band longitudinal tissue (`sc[0..2]`).
- `wood_slip(q: vec2f, pitch: vec2f, seed: i32) -> vec2f` — ragged lamination tooth (`(mask, lifted_height)`).
- `old_growth_cedar_bark_face(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace` (id `0u`)
  - 87 mm / 49 mm sinuous furrows, ragged slips (`13×83 mm`, `5.3×34 mm`), `mc_packet_at_pitch` fiber packets (`sc[3]`), cross-grain abrasion chips (`sc[4..6]`), frayed raw edges, drying checks (`47×171 mm`).
  - Channels: `rough = 0.76 - 0.12*trough` (range `[0.64, 0.76]`), `micro_mm = 0.021`, `oil = 0`, crevice moss `(0.077, 0.092, 0.040)` baked directly into `color`!
  - Bast `(0.065, 0.020, 0.009) → (0.232, 0.080, 0.029)` vs. silver-brown rind `(0.215, 0.146, 0.094) → (0.378, 0.350, 0.307)`.
  - `height` spans roughly `[-9, +10] mm` (plus `0.46*moss`).
- `knotted_burl_heartwood_face(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace` (id `1u`) — buried branch knots, annual rings (`3.9 mm`), pores, checks, `rough = 0.51..0.69`, `micro_mm = 0.010`.
- `burnished_ash_staff_face(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace` (id `2u`) — crown rings, vessel pores, grip oil darkening, `rough = 0.268..0.342`, `micro_mm = 0.0028`, `oil ∈ [0,1]` (coat + anisotropy `0.57` applied in `wood_finish`).
- `weathered_split_timber_face(mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace` (id `3u`) — silvered split planes, ragged crosscut tears, checks (`82×231 mm`), `rough = 0.638..0.742`, `micro_mm = 0.012`.
- `wood_face(id: u32, mm: vec2f, sc: WoodPitches, fp: f32) -> WoodFace` — switch `0..2`, default `3`.
- `wood_charts(id: u32, mm: vec2f, fp: f32) -> array<vec2f, 7>` — probes coordinate fields with zero pitches.
- `wood_raster_face(id: u32, mm: vec2f, scale: f32, fp: f32) -> WoodFace` — uses `dpdx`/`dpdy` via `mc_pitch`.
- `wood_finish(id: u32, p: vec3f, n: vec3f, fp: f32) -> MicroSurface` — fragment-only wrapper returning `MicroSurface` (`height_m` in m, folded `roughness`, normal via `mc_reconstruct_normal`, anisotropy/coat for `id == 2u`).

**Dependencies:**
- `stdlib/noise/value3.wgsl` (`lattice`)
- `stdlib/noise/grad_deriv.wgsl` (`noised2`, `NOISE_ROT`)
- `stdlib/noise/ridged_spectra.wgsl` (`bandlimit_weight`)
- `stdlib/textures/micro_atoms.wgsl` (`mc_packet_at_pitch`)
- `stdlib/textures/micro_filter.wgsl` (`mc_pitch`, `mc_microrelief`, `mc_reconstruct_normal`, `mc_fold_roughness`)
- `stdlib/materials/micro_surface.wgsl` (`MicroSurface`, `micro_surface_default`) — only for `wood_finish`

**Direct-call note:** If calling `old_growth_cedar_bark_face` directly in Wave 2 **without** `continuum_bark`, note that:
1. It is **not** wrapped across cylinder seams (only `study_chart` inside `continuum_bark` hides seams via overlapping inset patches).
2. It evaluates **3× `wood_face` + 3× `wood_charts`** per pixel if called via `study_bark_texel` (expensive vs. one `continuum_bark` bank lookup!).
3. You **cannot** use `wood_finish` on curved trunks without distortion because `wood_mm(p)` is a planar `(x+0.58z, y-0.16z)` projection, not cylindrical `(u, v)`.

---

### 2.3 `stdlib/materials/bark_observation.wgsl` (33 lines)

- `study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation`
  - **Quirk / bug:** Line 5: `let id = select(finish, 3u, finish == 2u);` — remaps `finish == 2u` to `3u` (`weathered_split_timber_face`), so `burnished_ash_staff_face` (`id = 2u`) is unreachable via `study_bark_texel` / `continuum_bark`. (`finish == 0u` → `old_growth_cedar_bark_face`, `1u` → `knotted_burl_heartwood_face`, `2u` or `3u` → `weathered_split_timber_face`.)
  - Converts `uv_m * 1000` (mm), computes `step = max(0.065, 0.18 * pitch)` (mm), calls `wood_charts` 3× to compute 7 `WoodPitches`, calls `wood_face` 3× for finite-diff height slopes, adds `mc_microrelief_differentials` residual jet.
  - Returns `StudyObservation { color: max(0.003, f.color), slope (m/m), height_m: 0.001*(f.height + jet.x), r4: pow(f.rough, 4) + jet.w, phase: vec2f(0) }`.
- `study_native_texel(q: vec2f, fp: f32, finish: u32) -> StudyObservation` — delegates to `study_bark_texel`.
- `study_fine_origin() -> vec2f` — returns `vec2f(0)`.
- **Dependencies:** `bark_wood_study.wgsl`, `study_observation.wgsl`, `micro_filter.wgsl`. No `dpdx`/`dpdy` — safe in compute/raytrace/non-uniform flow.

---

### 2.4 `stdlib/materials/tree_bark.wgsl` (142 lines)

- **Self-contained wrapped-cylinder analytic bark** (ideal lightweight fallback for small branches, twigs, or distant trunks where allocating a `ContinuumBank` isn't warranted!).
- Structs: `TreeBark { albedo: vec3f, normal: vec3f, cavity: f32, rough: f32, moss: f32 }`, internal `tb_Plates`.
- Functions:
  - `tb_band(p: vec3f, j: mat2x2f, rate: vec2f, pixel: f32, seed: u32) -> vec4f` — bandlimited 3D BCC noise on embedded cylinder `(x, y, z) = (r cos θ, r sin θ, v·L)`, returning `(val, du, dv, lost_slope_var)`.
  - `tb_line(x, w2, variance) -> vec3f` — footprint-convolved Gaussian groove/shoulder + 2nd moment.
  - `tb_plates(...) -> tb_Plates` — Voronoi bark strips with wrapped column modulo `((row.x%count)+count)%count`, exact linear bisector distance, opposed groove+shoulder 2nd moment energy conservation.
  - `tree_bark(p: vec3f, n: vec3f, axis: vec3f, uv: vec2f, radius: f32, length_m: f32, pixel: f32, seed: u32) -> TreeBark`
    - `p`: world-space pos (only `p.y` is used for ground-damp wetness gradient `0.19..3.68 m` and moss cutoff `-0.04..0.11 m`!).
    - `n`, `axis`: unit normal and branch axis (U winds along `cross(axis, n)` — note sign/handedness!).
    - `uv`: **normalized `[0, 1)²`**, NOT metres! Multiplied internally by `(2π·r, length_m)`.
    - `radius`: base radius (m, clamped `>= 0.0005`); `age = smoothstep(0.012, 0.157, r)` auto-scales from smooth twig bark to mature furrowed plates!
    - `pixel`: projected pixel footprint (m).
    - Outputs: `albedo` (includes bark, wetness darkening, lichen, moss), `normal` (world-space perturbed), `cavity` (`1 - 0.59*opening`, `0.88` on moss), `rough` (variance-folded), `moss` (`[0, 1]`).
- **Dependencies:** **Only** `stdlib/noise/bcc_field.wgsl` (`bcc_noise`). Zero continuum bank, zero `dpdx`/`dpdy`.
- **Caveat for `north_shore_v7` / `ravine_loft`:** Both scenes put water/ground below `p.y = 0` in places; `p.y` in `tree_bark` assumes Y=0 is damp ground/water plane.

---

### 2.5 `stdlib/materials/continuum_driftwood.wgsl` (626 lines)

- **Physical substrate:** sun-bleached coastal conifer driftwood with raised latewood ridges, eroded earlywood troughs, longitudinal sun-checks, intertidal algae staining, and optional peeling paint.
- **Constants:** `DRIFTWOOD_GAIN = 0.26`, `DRIFTWOOD_SPAN_M = 0.512`, `DRIFTWOOD_PITCH_M = 0.002` (256² @ 2 mm/texel).
- **Companion Loft API ([continuum_driftwood.loft](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_driftwood.loft)):**
  - `pub param seed = 73`, `grain_relief = 1.25`, `check_density = 0.72`, `wetness = 0.85`, `algae_tint = 0.78`.
  - `continuum_driftwood_inputs(seed_val, relief, checks, wet) -> ContinuumState` (`recipe_rev = 1`, `gain = 0.26`, `pitch = [0.002, 0.002]`).
  - `schedule bake_continuum_driftwood(inputs)` — uses `continuum_driftwood_deposit.wgsl` (Donor 0 = intact dry silver, Donor 1 = weathered eroded).
- **Key functions:**
  - `dw_donor_height`, `driftwood_donor_texel`, `driftwood_weathered_donor` — periodic `[0,1)²` = `0.512 m` donor bake.
  - `driftwood_macro(wood_uv, p_ws, ng, plate_id, seed, check_density, waterline_y, wet_scale, algae_scale) -> DriftwoodMacroState`
    - `wood_uv`: metric metres (`x` = across rings, `y` = along fiber).
    - Sparse buried knots (`0.42 × 1.35 m` cells), macro sun-checks (`0.095 × 1.45 m` cells), tidal wetness/algae band relative to `waterline_y`.
    - **Caution:** Macro cells are **open** (non-periodic in `wood_uv.x`), so on a closed cylindrical fallen log (`k == 6u` in `north_shore_v7`), wrapping `wood_uv.x` produces a seam along `u = 0/2π`!
  - `continuum_driftwood_surface(wood_uv, p_ws, ng, t_across, t_along, fp, plate_id, controls, extra, waterline_y, paint_wear_mask, paint_col_linear) -> DriftwoodSurface`
    - Samples `ContinuumBank` with `allow_rotate = false` (mandatory for wood grain!).
    - Returns rich anisotropic dielectric surface (`albedo`, `normal`, `fiber_tangent`, `rough_along`, `rough_across`, `roughness`, `f0`, `wetness`, `water_film`, `sheen`, `check_open`, `algae`).
  - `continuum_driftwood_eval_brdf(s, v, l, fp_min_axis_m) -> vec3f` — anisotropic GGX + cellulose sheen + wet clearcoat (with isotropic far-hit fast path at `fp_min_axis_m >= 0.045 m`).
- **Dependencies:** `continuum.wgsl` + consumer `ContinuumBank`/`ContinuumStatus`/`continuum_load`. No `dpdx`/`dpdy`.
- **Table name collision warning:** Both `continuum_bark` and `bake_continuum_driftwood` default to table names `ContinuumBank` and `ContinuumStatus`! To use **both** in one scene (e.g., cedar trunks + driftwood fallen log), pass alternate names (`bank_name`/`state_name`) to `continuum_bank_tables` / `continuum_reduce_and_publish` for driftwood, or note `continuum_bark.loft` hardcodes `ContinuumBank`/`ContinuumStatus` inside `continuum_study_donors`. **Therefore keep `continuum_bark` on `ContinuumBank`/`ContinuumStatus` and rename driftwood's bank if both are ever active together.**

---

## 3. Exact Wave 2 Integration Blueprint

### 3.1 Target A: `scenes/north_shore_v7`

**Current wood/bark inventory in [world_passes.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl) & [site_common.wgsl](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/site_common.wgsl):**
1. **`k == 4u` — 4 hero cedar trunks** (`TREES[0..3]` = tree IDs `0, 1, 6, 16`; basal radii `0.56, 0.53, 0.49, 0.46 m`; heights `17, 19, 18, 17 m`). Already displaced geometrically by `cedar_fluted_bark_displacement(a, h, t.radius, id)` in `timber_node`!
2. **`k == 5u` — 16 secondary trunks/snags** (`TREES[4..19]` = IDs `2,3,4,5,7,8,9,10,11,12,13,14,15,17,18,19`; radii `0.12..0.39 m`; heights `4.65..18 m`; `id == 5` is a snapped snag).
3. **`k == 6u` — 1 fallen mossy log** (`LOG_START = (-3.73, 0.63, -2.38)` → `LOG_END = (-2.08, 0.224, -5.58)`, length `~3.62 m`, radius `0.28 → 0.21 m`).
4. **`organ == 14u` in `leaf_fs` (botany_pass)** — canopy limbs/twigs currently shaded with `rs_bark_fibers(f.uv.x, 32.*f.uv.y, 2.5*f.attr.z, age, fp, key)`.

**Current shading seam (`solid_fs` → `substrate`, lines 429-435):**
```wgsl
if k>=4u && k<=6u {
    let m=hp_read(Pigment,Relief,Linear,1u,f.uv,fp);
    let t=rs_side(n,f.axis);
    let shade=rs_unit(n-cross(n,t)*m.slope.x-t*m.slope.y);
    return HpWorldSample(m.albedo*mix(.71,1.09,f.mask.y),m.ao,shade,m.rough,m.height);
}
```
After `substrate(...)`, `solid_fs` blends **scene moss** via `f.mask.x`, applies creek wetness via `ri_wet_shelf(h, m.height, 0., tide)`, and lights via `hp_lit(...)` using `Bounce`, `Opening`, `SunShadow`, and `ns_lantern_light`.

**Critical integration gotchas in `north_shore_v7`:**
1. **`f.uv.x` is NOT exact circumference!** In `solid_vs` (line 353):
   ```wgsl
   uv.x *= .512 * max(1., round(RS_TAU * radius / .512));
   ```
   This rounds circumference to multiples of `0.512 m` for the old `habitat_bake` page. Passing this `f.uv.x` with `period = 2π * radius` will **break seam closure**.
   - **Fix:** Either add a `@location(...) @interpolate(flat) circum_m: f32` (or recompute exact `circum = RS_TAU * radius` in `solid_vs` and pass raw `m.uv.x * circum`, or use `period = 0.512 * max(1., round(RS_TAU * radius / 0.512))` with `u_per_m = period / max(0.05, RS_TAU * r_local)`). Passing exact `period = RS_TAU * radius` and `uv.x = m.uv.x * period` is cleanest and matches `continuum_bark_cylinder` directly!
   - Also compute `u_per_m` accounting for taper `r(s) ≈ radius * (1 - 0.75 * s)` so narrow upper trunks don't compress circumferential bark plates artificially.
2. **Don't double-apply moss or crevice darkening:**
   - `solid_fs` already applies a 3D moss layer controlled by `f.mask.x`! Pass `moss_amount = 0.0` (or very low, e.g., `0.12`) in `continuum_bark_growth(1.0, 0.12, 0.23)` so `continuum_bark` adds fine fissure moss without fighting `north_shore_v7`'s world-space moss mask.
   - Note `old_growth_cedar_bark_face` already bakes subtle `moss` inside deep troughs (`bark_wood_study.wgsl` line 107). That stays subtle and harmonizes well with the forest habitat.
   - For `HpWorldSample.ao`, keep `m.ao = mix(0.65, 1.0, f.mask.y)` (or preserve cavity from trunk displacement) because `BarkSurface` does not return a separate AO channel.
   - For `HpWorldSample.height`, note `ri_wet_shelf` expects normalized `[0, 1]` height (`habitat_pages`), whereas `BarkSurface.height_m` is signed metres (`~[-0.03, +0.03] m`). Remap: `clamp(0.5 + bark.height_m * 16.0, 0.0, 1.0)`!
3. **Uniform control flow for `dpdx`/`dpdy`:**
   - Compute `let fp_mat = continuum_fp_from_grad(dpdx(p), dpdy(p), n);` **at the top of `solid_fs`**, *before* `if f.key.x == 10u` and *before* `substrate(...)` branches on `k >= 4u && k <= 6u`!
4. **Build `BarkChart.frame_ws` accurately for tilted/bowed trunks and the fallen log (`k == 6u`):**
   ```wgsl
   let ax = rs_unit(f.axis);
   let tu = rs_unit(cross(ax, n));   // check winding matches solid_vs m.uv.x increasing direction!
   let tv = rs_unit(cross(n, tu));
   let chart = BarkChart(f.uv, period_m, mat3x3f(tu, tv, n), u_per_m);
   ```
   - Verify winding sign of `tu`: in `timber_node`, `du` steps `+a` (azimuthal); in `rest_cs`, `normal = sign_v * cross(dv, du)` with `sign_v = +1` for `k >= 4u`. Therefore `+du` aligns with `cross(dv, n)` = `cross(ax, n)`. Matches!
5. **Hero cedar (`k == 4u`) vs. redwood/secondary (`k == 5u`) vs. fallen log (`k == 6u`):**
   - `k == 4u` (cedars): `continuum_bark_surface(chart, fp_mat, state, vec3f(1.0, 0.12, 0.23))` where `state = ContinuumStatus[0]` (`finish = 0.0` → `old_growth_cedar_bark_face` donor). Remember per-tree seed offset? Do **not** overwrite `state.seed` per-tree naively — wait, `bark_cut_surface` uses `state.seed` in `bark_furrows`/`bark_wound`/`study_chart`! You *can* pass a local copy `var st = ContinuumStatus[0]; st.seed ^= hash_u(f.key.y + 1u);` because `study_chart` only reads `state.seed` for patch placement/rotation hashes (the baked donor bank stays valid!). Only `state.seed == 1u` has a special centered patch shortcut (`study_observation.wgsl` line 40); using `hash_u` avoids it safely.
   - `k == 5u` (other trunks): same `ContinuumBank` with modified local `st.seed`, or slightly lower `furrow_depth = 0.85` (keeping `timber < 0.5` for fibrous cedar/redwood bark; note `finish = 1.0` would require a second bank bake).
   - `k == 6u` (fallen log): `continuum_bark` works cleanly on the log with exact `period = RS_TAU * 0.245` (`0.28..0.21 m` mean) and `moss_amount = 0.25`. (If coastal driftwood look is wanted instead, `continuum_driftwood` requires a separate renamed bank — see §2.5.)
   - **Cap poles (`xy.y == 0` or `xy.y == g.w + 2`):** On `id == 5u` snag top or log ends, `n` is parallel to `axis` so `cross(ax, n) == 0`! Guard with `let cap = smoothstep(0.65, 0.90, abs(dot(n, ax)));` and fall back to end-grain tint (as in [continuum_cedar_tree/finish.wgsl](file:///Users/nicholasbardy/git/loft/scenes/continuum_cedar_tree/finish.wgsl)) or avoid calling `continuum_bark` on cap triangles.
6. **Schedule wiring in [north_shore_v7.loft](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft):**
   - `use stdlib::materials::continuum::{ContinuumState}`
   - `use stdlib::materials::continuum_bark::{continuum_bark, continuum_bark_inputs}`
   - Call `continuum_bark(bark_inputs)` inside `schedule Main` (before `terrain_pass`).
   - Add `ContinuumBank, ContinuumStatus` to `terrain_pass reads [...]`.
   - Note: `north_shore_v7.loft` currently uses `use wgsl "world_passes.wgsl" as s` (module-style `//@import` WGSL), whereas `continuum_bark.loft` dispatches template-substituted shaders (`{{CORE}}`, etc.). In Wave 2, **verify** whether `world_passes.wgsl` can bind `ContinuumBank` (`@group(1) @binding(0)`?) and `ContinuumStatus` (`@group(1) @binding(1)`?) without colliding with existing `terrain_pass` bindings (`terrain_pass` currently has **zero** storage buffers, only `FrameUniform` + textures in `@group(3)` — so `@group(1) @binding(0/1)` is free!).
   - Define `fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }` in `world_passes.wgsl` (and import `continuum.wgsl`, `study_observation.wgsl`, `bark_wood_study.wgsl`, `bark_observation.wgsl`, `continuum_bark.wgsl` + noise/micro transitive files in dependency order — see §4).
   - `terrain_pass` also keeps `Pigment, Relief` for terrain, boulders, shrine, and moss — zero conflict!
7. **Botany twigs (`organ == 14u` in `leaf_fs`):**
   - Recommended: **do NOT** route tiny canopy twigs through `continuum_bark` (heavy, unnecessary overhead for < 2 cm branches). Either keep `rs_bark_fibers`, OR swap in `tree_bark(...)` (`stdlib/materials/tree_bark.wgsl`, only needs `noise/bcc_field.wgsl`, zero continuum bank, auto-smooths when `radius < 0.012 m`).

---

### 3.2 Target B: `scenes/ravine_loft`

**Current wood/bark inventory in [ravine_loft](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/):**
- **There are NO cylindrical tree trunk meshes in `ravine_loft`!**
- Wood exists in **only two places**:
  1. [ravine_botany.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_botany.wgsl) lines 185–189 (`organ == 14u` in `leaf_fs`): canopy forks/branches overhanging the ravine (`fork_at(i)` builds 22 forks, tapered segments). Currently:
     ```wgsl
     if organ==14u {
         let g = rs_bark_fibers(i.uv.x, 32.*i.uv.y, 2.5*i.attr.z, age, fp, key);
         normal = unit(n - (1.-i.attr.w)*(g.x*cross(n, i.axis) + g.y*i.axis));
         tint *= .91 + .18*g.z;
     }
     ```
     Passed into `gf_leaf_light(organ, key, age, i.uv, normal, unit(i.axis), i.attr, light)`.
  2. [ravine_gorge.wgsl](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_gorge.wgsl) lines 378–396 (`canopy_voxel`): coarse 30 cm GI voxel injection using flat wood albedo `vec3f(0.105, 0.061, 0.024)`. Leave as-is (voxel GI doesn't need bark relief).

**Exact Wave 2 recommendation for `ravine_loft`:**
1. **`organ == 14u` branch shading (`ravine_botany.wgsl`):**
   - `i.attr.z` carries scaled radius (`attr.z *= scale` in `plant_vertex`, line 157); `i.attr.w` is scaled end/tip weight.
   - `i.uv` is normalized `[0, 1)²`!
   - **Best fit (zero extra pass/bank):** Use `continuum_bark` **only if** Wave 2 adds hero trunks or wants pixel-matched cedar bark across `north_shore_v7` + `ravine_loft`. If wrapping `continuum_bark` directly on `organ == 14u`:
     - Compute `let fp_mat = continuum_fp_from_grad(dpdx(i.p), dpdy(i.p), n);` at top of `leaf_fs` (before `if organ == 14u`).
     - Compute `let r_m = max(0.015, i.attr.z);`, `let period_m = RS_TAU * r_m;`, `let len_m = 3.0;` (match approximate fork segment span in metres; note `32. * i.uv.y` was scaled for `rs_bark_fibers`).
     - Build `BarkChart(vec2f(i.uv.x * period_m, i.uv.y * len_m), period_m, mat3x3f(tu, tv, n), 1.0)` where `ax = unit(i.axis)`, `tu = unit(cross(ax, n))`, `tv = unit(cross(n, tu))`.
     - Note `leaf_fs` binds `FloraRead` (`@group(1) @binding(0)`) and `InstRead` (`@group(1) @binding(1)`), so `ContinuumBank` and `ContinuumStatus` must be bound at `@group(1) @binding(2)` and `@binding(3)` (or declare bindings cleanly via Loft's schedule `reads [...]` order).
     - Override the `gf_leaf_light` bark branch directly with `BarkSurface { albedo, normal, roughness }` into `gorge_light` + sun GGX so `continuum_bark`'s albedo/roughness aren't overwritten by `gf_leaf_light`'s flat `organ == 14u` wood color!
     - Fade bark furrow depth toward tips using `(1. - i.attr.w)` so thin terminal twigs stay clean.
   - **Lighter alternative for `organ == 14u`:** `tree_bark(i.p, n, unit(i.axis), i.uv, r_m, len_m, fp, key)` needs **zero** storage buffers, handles `[0, 1)²` UVs natively, and auto-reduces plate relief on young twigs via `smoothstep(0.012, 0.157, r)`.
2. **Schedule wiring in [ravine_loft.loft](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft):**
   - If using `continuum_bark`: add `continuum_bark(bark_inputs)` before `botany_pass` and add `ContinuumBank, ContinuumStatus` to `botany_pass reads [...]`.
   - `gorge_pass` does not touch wood geometry — no change needed there.

---

## 4. Exact WGSL Include Order & Dependency Graph (`continuum_bark` + `old_growth_cedar_bark_face`)

Matches [continuum_cedar_tree/main.loft](file:///Users/nicholasbardy/git/loft/scenes/continuum_cedar_tree/main.loft#L53-L64) and [continuum_study_deposit.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_study_deposit.wgsl):

1. `stdlib/materials/continuum.wgsl` *(declares `ContinuumRow`, `ContinuumState`, `ContinuumTexel`, `MaterialFootprint`; expects `continuum_load(u32)` in consumer)*
2. `stdlib/noise/value3.wgsl` *(only `hash_u`, `rnd`, `lattice`, `grain3` — **check for duplicate symbols** against `site_common.wgsl` / `ravine_common.wgsl` / `rooted_sprays.wgsl`!)*
3. `stdlib/noise/grad_deriv.wgsl` *(`noised2`, `NOISE_ROT`)*
4. `stdlib/noise/ridged_spectra.wgsl` *(`bandlimit_weight`)*
5. `stdlib/textures/micro_filter.wgsl` *(`mc_pitch`, `mc_microrelief`, `mc_microrelief_differentials`, `mc_reconstruct_normal`, `mc_fold_roughness`)*
6. `stdlib/textures/micro_atoms.wgsl` *(`mc_packet_at_pitch`)*
7. `stdlib/materials/dfg_lut.wgsl` *(for `openpbr.wgsl`)*
8. `stdlib/materials/openpbr.wgsl` *(for `micro_surface.wgsl`)*
9. `stdlib/materials/micro_surface.wgsl` *(`MicroSurface` — for `bark_wood_study.wgsl::wood_finish`)*
10. `stdlib/textures/study_observation.wgsl` *(`StudyObservation`, `study_chart`)*
11. `stdlib/textures/bark_wood_study.wgsl` *(`old_growth_cedar_bark_face`, `wood_face`, `wood_charts`, `wood_finish`)*
12. `stdlib/materials/bark_observation.wgsl` *(`study_bark_texel`, `study_native_texel`, `study_fine_origin`)*
13. `stdlib/materials/continuum_bark.wgsl` *(`BarkChart`, `BarkSurface`, `continuum_bark_cylinder`, `bark_cut_surface`, `continuum_bark_surface`)*
14. Consumer defines `fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }`

> **Duplicate-symbol check before Wave 2 compile:** `north_shore_v7` and `ravine_loft` already import `rooted_sprays.wgsl` and `habitat_pages.wgsl`. Verify `hash_u`, `rnd`, `lattice`, `grain3`, `noised2`, and `NOISE_ROT` aren't doubly defined when adding `stdlib/noise/*.wgsl`.

---

## 5. Known Bugs / Gotchas Found During Audit

1. **`bark_observation.wgsl:5`** — `let id = select(finish, 3u, finish == 2u);` remaps `finish = 2u` to `weathered_split_timber_face` (`3u`), making `burnished_ash_staff_face` (`2u`) unreachable through `continuum_bark`.
2. **`continuum_bark.wgsl:7-12`** — `continuum_bark_cylinder` divides by `length(vec3f(p.x,0,p.z))` without guard; pole vertices (`p.x == p.z == 0`) yield NaN. Always guard cap/pole triangles.
3. **`north_shore_v7/world_passes.wgsl:353`** — `uv.x` is rounded to multiples of `0.512 m`, not exact `2π * radius`; passing exact circumference as `period` will create a visible seam. Pass exact `period = 2π * radius` and unrounded `m.uv.x * period`.
4. **`continuum_driftwood.wgsl`** — macro sun-check cells (`0.095 m` lanes) are **open** (non-periodic in `wood_uv.x`), so wrapping them on cylindrical trunks/logs produces a seam. Also defaults to table names `ContinuumBank`/`ContinuumStatus`, colliding with `continuum_bark` unless renamed via `bank_name`/`state_name`.
5. **`bark_wood_study.wgsl::old_growth_cedar_bark_face`** — takes `mm` (not metres!) and `height` is returned in mm (not metres!). `wood_finish` uses a planar studio projection (`wood_mm`) and is unsuitable for cylindrical trunks.
6. **`ravine_loft`** — contains **no trunk meshes** (`organ == 14u` overhanging canopy forks only, plus `canopy_voxel`).
7. **`tree_bark.wgsl`** — hardcodes `p.y` wetness/moss thresholds relative to `Y = 0` ground/water plane.
8. **Shared `ContinuumBank` per-tree variation** — `continuum_bark` stores `state.seed` in `ContinuumStatus[0]`. Modifying a **local copy** `st.seed ^= hash_u(tree_id)` for furrow/wound/patch variation is valid without rebaking, because the donor bank (`ContinuumBank`) stores translation-invariant patches. Avoid `st.seed == 1u` so the centered patch shortcut isn't accidentally triggered.
