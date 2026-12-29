# Wave 1 Audit — Continuum Rock, Karst, Granite & Alluvium (`stdlib/materials/`)

**Auditor:** Helium-06  
**Scope (read-only audit, 0 code edits, 0 GPU commands):**
- [`stdlib/materials/continuum.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl) (+ companion [`continuum.loft`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.loft), [`continuum_reduce.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_reduce.wgsl))
- [`stdlib/materials/continuum_granite.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_granite.wgsl) (+ companion [`continuum_granite.loft`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_granite.loft), [`granite_observation.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/granite_observation.wgsl))
- [`stdlib/materials/continuum_slate.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_slate.wgsl) (+ companion [`continuum_slate.loft`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_slate.loft))
- [`stdlib/materials/karst.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/karst.wgsl)
- [`stdlib/materials/alluvium.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/alluvium.wgsl)
- [`stdlib/materials/stream_sand.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/stream_sand.wgsl)
- Shared noise dependency verified: [`stdlib/noise/bcc_field.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/noise/bcc_field.wgsl)

---

## 1. Executive Matrix

| Module | Mode Today | External Deps | Coord Frame & Units | Energy Ledger / Roughness | Secondary Optical Layers | Primary Target Wrapper |
| --- | --- | --- | --- | --- | --- | --- |
| `continuum.wgsl` | Core 2×256² pyramid ABI (20 B/texel) | Caller supplies `continuum_load(u32) -> ContinuumRow` | Tangent metric slopes (rise/run), `fp` in m | `r⁴ + 0.5·tr(C)` (`C = Q − μμᵀ`, PSD clamped) | DFG tables + Kelemen–Szirmay-Kalos GGX (`continuum_fast_far_brdf`) | Parameterize `dim0`/`max_mip` for `256²/512²/1024²` + 3D `64³` |
| `continuum_granite.wgsl` | 3-scale Continuum (2×256² bank 0 fine 46.08 mm / bank 1 ledge 768 mm) | `continuum.wgsl`, `granite_study.wgsl` (`coastal_joint_mm`, `stone_weather`), `granite_observation.wgsl` (`granite_intact_texel`, `study_fine_origin`), `study_observation.wgsl` (`study_linear`) | Rest/world m; caller passes `gravity: vec3f`; triplanar box basis | Exact moment shift `Q' = Q + μΔμᵀ + Δμ·μᵀ + ΔμΔμᵀ` (L299–303); `r_eff + macro*(r_base−0.69)` | Dielectric mica flake lobe w/ `w_proj` + `continuum_smooth_ggx_kc` | Scalable `256²/512²/1024²` (fix hardcoded `256.`, `mip 5/8`) |
| `continuum_slate.wgsl` | 3-scale Continuum (2×256² bank 0 intact / bank 1 wet 0.512 m tile) | `continuum.wgsl` only (self-contained periodic & 3D noise) | Rest/world m, `+Y` up hardcoded, `ashlar_mode` uses `x+1.6` tower axis | `continuum_fold_residual_variance(m.r_eff, micro_loss)` (wet streak partly overrides) | Dielectric mica flake lobe w/ single-scatter `continuum_smooth_ggx_lobe` | Scalable `256²/512²/1024²` (unlock higher periodic octaves; fix tower/gravity hardcodes) |
| `karst.wgsl` | Live 3D analytic (no bank) | `stdlib/noise/bcc_field.wgsl` | Local object m, `+Y` up; caller passes `joint: vec4f` + `waterline`, `humidity` | `km_rough(base, lost) = (base⁴ + 0.5·lost)^(1/4)` exact match to Continuum | `coat`, `film_normal`, `film_rough`, `cavity`, `moss`, separate `karst_crust` height+grad | **`64³` M5 carbonate solid** (3D moments + live micro bands) |
| `alluvium.wgsl` | Live 3D + 2D (`p.xz`) analytic | `stdlib/noise/bcc_field.wgsl` | World m, `+Y` up, downstream `+Z`, `waterline` signed clearance | `(r⁴ + 0.5·lost)^(1/4)` exact match; clasts replace fine slope energy | `cavity`, `coat` (air film) | `256²/512²/1024²` Meso sand/ripple bank + live macro swash/gravel |
| `stream_sand.wgsl` | Live 3D + 2D (`p.xz`) analytic | `stdlib/noise/bcc_field.wgsl` | World m, `+Y` up, current `+Z`, `waterline` signed clearance | `(r⁴ + 0.5·lost)^(1/4)` exact match; premultiplied `ss_Cover` tracks `E[\|s\|²]` | `wet`, `coat`, `film_normal`, `film_rough`, `cavity` | `256²/512²/1024²` Meso fine bank + live macro coarse `ss_gravel` |

---

## 2. Reusable Function Catalog

### 2.1 `stdlib/materials/continuum.wgsl` (476 lines)
Shared ABI, codec, sampling, moment projection, footprint, and BRDF core.
- **Data types:** `ContinuumRow` (L3, 5×`u32` = 20 B), `ContinuumState` (L4, 48 B header), `ContinuumTexel` (L12), `ContinuumMoments` (L13), `ContinuumAnisoRoughness` (L14), `MaterialFootprint` (L15), `ContinuumMacroState` (L16).
- **Layout helpers (currently hardcoded to 256²):**
  - `continuum_level_dim(mip: u32) -> u32` (L21): `256u >> mip`.
  - `continuum_level_offset(bank: u32, mip: u32) -> u32` (L22): `bank * 87381u + (65536u - dim * dim) * 4u / 3u`.
- **Portable binary16 codec (no `SHADER_FLOAT16_IN_FLOAT32` required):**
  - `continuum_half_bits(x)` (L29), `continuum_from_half(h)` (L46), `continuum_pack_half2(v)` (L54), `continuum_unpack_half2(word)` (L57).
  - `continuum_pack_texel(t, albedo_gain)` (L60), `continuum_unpack_texel(row, albedo_gain)` (L67): `w0 = pack4x8unorm((128 + 127*rgb/gain)/255, a)`; `w1..w4` = half2 pairs `(sx, sy), (h_mm, r4), (uu, uv), (vv, mask)`.
- **Sampling & untiling:**
  - `continuum_mix(a, b, w)` (L73), `continuum_wrap_load(start, dim, xy, gain)` (L77, bitwise `& (dim - 1u)` assumes power-of-two dim), `continuum_sample_mip(bank, uv, mip, gain)` (L82), `continuum_sample_trilinear(bank, uv, lod, gain)` (L94, clamps `lod` to `[0.0, 8.0]`).
  - `continuum_pullback(t, j: mat2x2f)` (L103): transports slope covector `jᵀ·μ` and raw second moment `jᵀ·Q·j` before blending.
  - `continuum_hash(value: u32)` (L109): 32-bit integer avalanche mixer.
  - `continuum_sample_meso_tri(bank, uv, lod, gain, seed, plate_id, allow_rotate)` (L115): equilateral-lattice 3-tap stochastic untiling with optional 90° rotations.
  - `continuum_tri_sample_meso(bank, p_m, ng, fp, pitch_m, gain, seed, plate_id, allow_rotate, prune)` (L278): triplanar wrapper using `continuum_tri_weights(ng, 4.0)` (L265), `continuum_box_basis(axis, ng)` (L270), hardcoded `256.0 * pitch_m` span (L294).
- **Moments, roughness & bandwidth:**
  - `continuum_project_psd(raw: vec3f)` (L142): projects `(uu, uv, vv)` onto PSD cone with f32-safe determinant clamp (`limit = sqrt(c.x*c.z)`).
  - `continuum_reconstruct_moments(t)` (L166): computes `C = Q − μμᵀ`, `r_eff = (r⁴ + 0.5·tr(C))^(1/4)`, `normal_ts = normalize(-μ, 1)`.
  - `continuum_aniso_roughness(t, m, c_lost)` (L173): eigen-decomposition from stored `r⁴` base (avoids double-folding `m.r_eff`).
  - `continuum_fold_residual_variance(r_base, c_loss_trace)` (L194): `((r_base⁴) + 0.5·max(0, c_loss_trace))^(1/4)`.
  - `continuum_surface_frame(ng)` (L199), `continuum_major_axis(xx, xy, yy)` (L204), `continuum_fp_from_grad(dpdx, dpdy, ng)` (L209), `continuum_fp_from_cone(cone_width, ng, view_dir)` (L216), `continuum_advance_cone(cone_width, dist, spread_rad, roughness)` (L227).
  - `continuum_band_active(min_axis_m, f_min_cpm)` (L230), `continuum_band_gain(min_axis_m, f_min_cpm, f_max_cpm)` (L236, Simpson integration of smoothstep cubic).
  - `continuum_compose_albedo(a0, dm, km, du, ku)` (L249), `continuum_rnm(base_ts, detail_ts)` (L252, south-pole Rodrigues fallback).
- **BRDF & energy compensation:**
  - `continuum_smooth_ggx_lobe(v, l, r, f0)` (L306): correlated Smith GGX + Schlick Fresnel (single-scatter).
  - `CONTINUUM_ISO_DFG_PACKED` (L319, 21×21 packed half2) + `CONTINUUM_ISO_DFG_AVG` (L377, 21 vec2f), `continuum_dfg_row` (L403), `continuum_iso_dfg` (L411), `continuum_iso_dfg_avg` (L426).
  - `continuum_ggx_energy(nv, nl, r, f0_c)` (L436): multi-scatter specular compensation + Kelemen–Szirmay-Kalos diffuse transmission.
  - `continuum_smooth_ggx_kc(v, l, r, f0)` (L462), `continuum_fast_far_brdf(v, l, albedo, r, f0)` (L469).

### 2.2 `stdlib/materials/continuum_granite.wgsl` (393 lines)
3-scale dressed/weathered granite using **dual-scale** donors (bank 0 = 46.08 mm fine crystal inset, bank 1 = 768 mm ledge exposure).
- `GraniteJoint` (L1), `granite_offset(k, phase, spacing, amp)` (L5): aperiodic sinusoid-staggered joint plane offsets.
- `granite_joint_set(p, ng, flow, fp, seed, density, family)` (L9): evaluates one oblique joint family (`family 0`: `(-0.343, 0.922, 0.179)`, `family 1`: `(0.613, 0.752, -0.244)`), finite patch masks, intact rock bridges, analytic slope/height, and gravity-projected runoff lanes.
- `granite_facies(p, seed)` (L150): 3D cellular ellipsoidal mafic lens inclusions in fixed rest metres.
- `granite_vein_antideriv(x)` (L166) + `granite_vein_filtered(veins, fp)` (L173): exact periodic-wrap antiderivative box filter for thin aplite veins (`period = 2.9 m`, `w_full = 0.015 m`).
- `continuum_granite_macro(p, ng, gravity, fp, seed, mafic, density, weather) -> ContinuumMacroState` (L189): merges two joint sets, facies, aplite veins, oxide apron, runoff darkening, bench tone (`< 5%`).
- `GraniteSurface` (L221), `granite_chart_weights(ng)` (L223, `k = 6` with `[0.025, 0.095]` smooth prune).
- `granite_mineral_chart(q, width, state)` (L229): hex-lattice untiling with **smooth angle jitter** (full `2π` for intact, `0.56 rad` for Aji finish=1), live re-evaluation of `granite_intact_texel` below pitch (`0.026–0.064 mm`), mip-5 cap, terminal mip-8 fallback.
- `granite_exposure_chart(local, host_q, width, state)` (L278): finite fault-apron overlay from bank 1 (`fine − surround@mip5`), translating raw second moments `Q` properly (no variance doubling).
- `granite_cut_surface(p, ng, gravity, fp, state, exposure, joint_scale)` (L312) & `continuum_granite_surface(...)` (L369).
- `continuum_granite_direct(s, v, l)` (L376): **gold-standard** reciprocal mica flake BRDF blend using `continuum_fast_far_brdf`, `continuum_smooth_ggx_kc`, and projected-area clamping `w_proj = min(1, vf.z/nv) * min(1, lf.z/nl)`.

### 2.3 `stdlib/materials/continuum_slate.wgsl` (508 lines)
Self-contained 3-scale foliated metamorphic slate + optional coursed ashlar mode.
- Constants: `SLATE_TAU` (L16), `SLATE_SPAN_M = 0.512` (L17), `SLATE_PITCH_M = 0.002` (L18), `SLATE_GAIN = 0.22` (L19), `SLATE_F0 = (0.044, 0.045, 0.047)` (L20), `SLATE_QUARTZ_F0 = 0.046` (L21).
- Types: `SlateMacro` (L23), `SlateSurface` (L35), `SlateDonorSample` (L130).
- Noise helpers (reusable for any periodic 2D donor bake):
  - `slate_rand1` (L48), `slate_rand2` (L52), `slate_rand3` (L58).
  - `slate_periodic_noise(uv, period, seed)` (L65): exact integer-period 2D smoothstep value noise (zero wrap seam at every mip).
  - `slate_noise3(p, seed) -> vec4f` (L82): 3D smoothstep value noise + analytic gradient.
  - `slate_fbm2_periodic(uv, base_p, octs, seed)` (L112).
- Donor generators:
  - `slate_eval_donor_raw(uv, seed, dip_deg)` (L138): terraced cleavage lamellae (10 primary beds, 30 sub-laminae), 3 cross-fracture breaks/bed, quartz stringer, mica specks, bruised step lips.
  - `slate_donor_texel(uv, seed, dip_deg)` (L216): central-difference slope (`eps = 1/512`, clamped `[-1.6, 1.6]`), `h_mm`, `r⁴`, `step_edge` in `a`, `mica_mask` in `second_mask.w`.
  - `slate_weathered_donor(intact)` (L236): derives bank 1 directly from bank 0 (glazed wet flat faces, rougher spalled lips, darkened residual).
- Macro & full evaluator:
  - `slate_macro_eval(p_m, ng, seed, dip_deg, wetness, quartz_density, ashlar_mode, overhang_hint)` (L258).
  - `continuum_slate_surface(p_m, ng, fp, controls, ashlar_mode, overhang_hint)` (L370): samples banks 0 & 1 via `continuum_tri_sample_meso(..., allow_rotate = false, prune = true)`, adds band-gated cleavage chatter (24–110 cpm) and mica/quartz facets (65–260 cpm).
  - `slate_eval_brdf(s, v_ws, l_ws)` (L490): dielectric mica blend (uses single-scatter `continuum_smooth_ggx_lobe`).

### 2.4 `stdlib/materials/karst.wgsl` (355 lines)
Pure 3D volumetric weathered limestone & moss evaluator (no pyramid; **ideal M5 carbonate solid source**).
- Types: `Karst` (L6), `km_Mark` (L20: `{ value, grad, lost, variance }`).
- Noise & filtering primitives:
  - `km_tangent(v, n)` (L27), `km_random(ids: vec4u)` (L32), `km_address(p, seed)` (L39), `km_noise(p, seed) -> vec4f` (L45, quintic C² value noise + analytic gradient).
  - `km_band(p, n, freq, seed, fp) -> km_Mark` (L61): auto-switches from quintic `km_noise` (`<= 32 cpm`) to isotropic `bcc_noise` (`> 32 cpm`); tracks exact unresolved slope trace (`0.58471454 * projected * removed`) and field variance (`(181/231)³ / 3 * removed`).
  - `km_cut` (L85): orthonormal oblique rotation matrix; `km_oblique(p, n, freq, seed, fp, rotation)` (L88).
  - `km_profile(d, g, width, variance, lost)` (L96) & `km_vein(d, g, width, fp)` (L107): Gaussian-convolved ribbon PDF **and** exact squared-profile second moment!
  - `km_pocket(a, b, level, width, fp)` (L114): Gaussian-CDF (tanh approx, err `< 0.00018`) filled dissolution vug/crystal mask with exact `second − μ²` slope variance + `area*(1−area)*var/u` value variance.
  - `km_add(dst, amplitude, mark)` (L180), `km_rough(base, lost)` (L186).
- High-level entry points:
  - `karst_crust(p, seed, fp) -> vec4f` (L135): independent ray-query surface relief (`xyz = grad, w = h_m`), 2 noise evals, bedding + oblique crosscut step+foot-groove, footprint-broadened groove area conservation.
  - `karst_habitat(p, n, seed, joint, waterline, humidity) -> f32` (L164): LOD-invariant moss colonization field (uses geometric normal `n` and `waterline`).
  - `karst(p, n, seed, joint, fp, waterline, treatment, humidity) -> Karst` (L194): staged `treatment ∈ [0..3]` (`0` clean stone, `0–1` mineral fabric, `1–2` wetting/capillary/coat, `2–3` moss pads with mixture-variance delta `moss*(1−moss)*|pad.grad − relief.grad|²`).

### 2.5 `stdlib/materials/alluvium.wgsl` (204 lines)
Pure 3D + 2D (`p.xz`) sand bars, silt, asymmetric ripples, and embedded worn gravel.
- Types: `Alluvium` (L4), `av_Band` (L16), `av_Clasts` (L43).
- Helpers:
  - `av_tangent(g, n)` (L12), `av_band(p, n, freq, seed, pixel)` (L24, `bcc_noise` + exact `0.5847` slope trace), `av_drift(d, g, sigma, pixel)` (L37, footprint-convolved ribbon).
  - `av_gravel(xz, n, pitch, turn, seed, abundance, pixel)` (L54): 2×2 site search (`jitter .428 + blurred .464*sqrt(1.39) < 1`), worn elliptical pebbles with planar shoulder chip, optional quartz vein, smooth analytic population-mean fade at far range (`energy = 0.069 * pop * 0.5*(1+n.y²)`).
- Entry point:
  - `alluvium(p, n, waterline, pixel, seed)` (L129): 7 `bcc_noise` bands (1.58 → 1047 cpm), capillary wet band + swash drift line, 2 gravel pitches (`71.3 mm`, `19.7 mm`), asymmetric transverse ripples (`k = (8.21, 2.97, 43.3)` with `exp(-k² fp² / 24)` attenuation & exact `ripple_loss`), contact cavity, air-water `coat`.

### 2.6 `stdlib/materials/stream_sand.wgsl` (222 lines)
High-rigor river sand & 5-octave faceted polygonal gravel using exact Green's-theorem pixel clipping.
- Types: `StreamSand` (L4), `ss_Field` (L9), `ss_Cover` (L52: premultiplied `{ ink, moments, flank }`).
- Helpers:
  - `ss_band(p, n, scale, pixel, seed)` (L11): `bcc_noise` + exact `0.58471454` slope trace.
  - `ss_ribbon(x, g, width, pixel)` (L22): identical Gaussian + second-moment formula to `km_profile`.
  - `ss_edge(a, b)` (L37): exact Green's-theorem area integral of CCW polygon edge clipped to unit pixel `[0,1]²`.
  - `ss_over(front, back)` (L54): premultiplied over-compositor preserving `E[|s|²]` in `moments.w`.
  - `ss_hash(key)` (L59).
  - `ss_crystal(centre, radius, n, key, angle, salt)` (L69): 6-sided faceted mineral grain with tilted cap and exact per-facet slopes (basalt / iron-stained / slate / milky quartz).
  - `ss_gravel(xz, n, turn, pitch, fp, fraction, seed)` (L115): 2×2 site search with projected-footprint culling and exact mean-area / bevel-energy far limit.
- Entry point:
  - `stream_sand(p, n, waterline, pixel, seed)` (L150): 7 `bcc_noise` bands (1.27 → 923 cpm), swash/iron/thread/ripple ribbons, 5 independent gravel octaves (`1.23 mm, 4.4 mm, 14.8 mm, 42 mm, 124 mm`), pore saturation `wet` vs exposed `coat` + dampened `film_normal`/`film_rough`.

---

## 3. Macro-Joint, Runoff & Micro-Grain Mechanisms

| Mechanism | `continuum_granite` | `continuum_slate` | `karst` | `alluvium` | `stream_sand` |
| --- | --- | --- | --- | --- | --- |
| **Macro joints / seams / bedding** | 2 oblique finite-patch joint families w/ intact bridges, chipped lips, dress-bench tone; `granite_vein_filtered` antiderivative aplite veins | Dipping bedding courses (`0.42 m`) or tower ashlar (`0.28 m`), cross joints, en-echelon diagonal quartz veins w/ breccia rim | Caller supplies main `joint: vec4f`; 3D warped early carbonate bands (`0.153–0.188 m`) + younger calcite-filled oblique breaks (`0.198–0.243 m`) | Sorting ribbons & swash contours along warped `waterline` and flow bands | Swash, iron lag, channel thread, and ripple contour ribbons |
| **Runoff / wetting / moisture** | Analytic gravity-projected runoff inverted from joint plane (`travel = d/rate`), 3-lane Gaussian wash conserving area (`eff_r = sqrt(r² + σ_fp²)`), far-field mean coverage blend | 3-octave stretched vertical 3D noise streaks + `under_lip` + `tidal_wet` height fade (hardcoded `+Y` up) | Capillary wet band above `waterline` + open-joint `drain` streaks + separate air-water `coat`/`film_normal`/`film_rough` | Pore saturation `wet` + `air` darkening split + capillary `swash` + `silt` settling in deep/calm/steep zones | `wet` vs `air` darkening split + `silt` + `coat` + `film_normal`/`film_rough` bridging grains |
| **Micro-grain / clasts / pockets** | Meso bank 0 crystals (re-evaluated live `< 64 µm`) + band-gated mica cleavage flakes (`190–850 cpm`) w/ `w_proj` | Meso periodic foliation/lamellae + band-gated chatter (`24–110 cpm`) + mica/quartz facets (`65–260 cpm`) | 7 `km_band`/`km_oblique` octaves (`4.2 → 2863 cpm`), CDF-filtered `km_pocket` vugs & crystals, optional moss felt/crown/fuzz/tips | 7 `bcc_noise` bands (`0.73 → 1047 cpm`) + 2-octave worn elliptical pebbles (`71.3, 19.7 mm`) | 7 `bcc_noise` bands (`0.74 → 923 cpm`) + 5-octave Green's-theorem 6-sided faceted shards (`1.23 → 124 mm`) |

**Key transferable gems across the entire stdlib:**
1. `granite_vein_filtered` (exact periodic antiderivative box filter) — reuse for any thin sedimentary/quartz vein in stone pyramids.
2. `granite_joint_set`'s gravity-inverted lane runoff with footprint-area conservation — vastly cleaner and more physically grounded than `slate_macro_eval`'s stretched 3D noise streaks.
3. `granite_exposure_chart`'s moment-translation identity (`Q' = Q + μΔμᵀ + Δμ·μᵀ + ΔμΔμᵀ`) — reuse whenever layering a macro/fault decal over a Continuum bank.
4. `km_pocket` (CDF-filtered filled islands) and `km_profile` / `ss_ribbon` (exact squared-profile second moment) — gold standard for baking porosity/vugs/veins into both 2D pyramids and the `64³` solid.
5. `ss_edge` + `ss_crystal` + `ss_over` (Green's-theorem exact facet clipping + premultiplied `E[|s|²]`) — superior to `av_gravel` for any angular mineral clast/grit layer.
6. `continuum_granite_direct`'s `w_proj` + `continuum_smooth_ggx_kc` — strictly superior to `slate_eval_brdf`'s single-scatter mica lobe.

---

## 4. Coordinate Conventions & Audit Hazards (Fix Before Wrapping)

1. **Hardcoded `256` across Continuum core & shaders:**
   - `continuum.wgsl`: `continuum_level_dim` (L21), `continuum_level_offset` (`87381u`, `65536u`, L22–24), `continuum_sample_trilinear` clamp `8.0` (L95), `continuum_tri_sample_meso` span `256.0 * pitch_m` (L294).
   - `continuum.loft`: `capacity: 174762` (L29) and exactly 8 `reduce_mip` passes (`mip 1..8`).
   - `continuum_granite.wgsl`: `span = 256.*pitch` (L234), `uv = .5 + local.xy/(256.*pitch)` (L295), `lod = min(5., ...)` (L241), `mip 5u` surround (L297), `mip 8u` terminal fallback (L229, L260).
   - `continuum_slate.wgsl`: `SLATE_PITCH_M = 0.002` tied to `SLATE_SPAN_M = 0.512` (L17–18), `eps = 1/512` (L217).
2. **`continuum_slate.wgsl` hardcoded scene coupling & minor energy quirks:**
   - `ashlar_mode` hardcodes cylinder axis at `x = -1.6` (`atan2(p_m.z, p_m.x + 1.6)`, L315). Parameterize tower center/radius before mesh reuse.
   - `flow_dir` and streaks hardcode world gravity `(0, -1, 0)` (L361) instead of accepting `gravity: vec3f` like `continuum_granite`.
   - Wet streak roughness `mix(rough, 0.12 + 0.09 * m.r_eff, ...)` (L447) overrides covariance folding rather than attenuating in `r⁴` space.
   - `micro_albedo_delta * 6.0` and `meso.pigment_phase.rgb * 2.8` (L431–432) are empirical gain multipliers over `SLATE_GAIN = 0.22`; verify before re-baking at higher bit/texel resolution.
   - `slate_eval_brdf` uses single-scatter `continuum_smooth_ggx_lobe` (L464) without `w_proj` clamping (can leak energy at grazing angles).
   - Double triplanar lookup (`bank 0` + `bank 1`) inside `continuum_slate_surface` (L402–406) = up to 2×3×3×8 = 144 row loads/frag in worst unpruned case.
3. **`continuum_granite.wgsl` specimen-specific offsets:**
   - `quarry_p = p/joint_scale - vec3f(0, .095*aged, 0)` (L321) and `reference` albedo hardcoded for `mafic = 0.13` (L341). Make optional/parameterized for generic mesh rock.
   - `continuum_granite.wgsl` has **implicit include dependencies** (`coastal_joint_mm`, `stone_weather`, `study_fine_origin`, `study_linear`, `granite_intact_texel`) — document or bundle when migrating to a unified rock wrapper.
4. **Horizontal-only clast projection in `alluvium.wgsl` & `stream_sand.wgsl`:**
   - `av_gravel` and `ss_gravel` operate solely on `p.xz` and fade out via `smoothstep(0.57, 0.89, n.y)` / `smoothstep(0.48, 0.89, n.y)`. This is physically right for horizontal bars/beds, **not** for vertical canyon walls — use triplanar projection only if repurposing gravel for steep terrain.
5. **Aperiodic noise in `karst.wgsl`:**
   - `km_noise` and `bcc_noise` are infinite-domain non-periodic hashes. Baking a seamlessly tileable `64³` solid **requires** integer-period lattice wrapping (mirroring `slate_periodic_noise`) or object-local clamp-to-edge baking.
6. **Single-surface-normal limit in `ContinuumTexel`:**
   - Neither `karst` nor `stream_sand`'s secondary water-film (`film_normal`, `film_rough`) has dedicated slots in the 5-word `ContinuumRow`. Derive the meniscus analytically post-lookup from the reconstructed `ContinuumMoments` normal + wetness/coat scalar (exact same `follow` blend `karst.wgsl` L310–313 already uses).
7. **Downstream `p` convention mismatch:**
   - `alluvium.wgsl` and `stream_sand.wgsl` both treat `+Z` as downstream and `+Y` as up; `karst.wgsl` is local `+Y` up; `continuum_granite.wgsl` accepts arbitrary `gravity: vec3f`. Standardize mesh bakers to pass an explicit object-to-metric transform + `gravity` + `flow_axis` vector.

---

## 5. Scaling Blueprint: `256² / 512² / 1024²` Pyramid + `64³` M5 Carbonate Solid

### 5.1 Generalized 2D Continuum Pyramid (`0 LOC` in `crates/`)
For base dimension $D = 2^L$ (mips $0 \dots L$, $L+1$ levels), with `ContinuumRow` = 5×`u32` = **20 bytes/texel**:
- $\text{rows/bank} = \frac{4^{L+1} - 1}{3}$, $\text{offset}(b, m) = b \cdot \text{rows/bank} + \frac{4(D^2 - (D \gg m)^2)}{3}$.

| Tier | $D$ | Mips ($L+1$) | Rows / Bank | 2-Bank Rows | Total Size (2 Banks) | `reduce_mip` Passes | Suggested `pitch` (at `0.512 m` span) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Current | `256²` | 9 (`0..8`) | `87,381` | `174,762` | **3.33 MiB** | 8 (`1..8`) | `2.00 mm/texel` |
| Medium | `512²` | 10 (`0..9`) | `349,525` | `699,050` | **13.33 MiB** | 9 (`1..9`) | `1.00 mm/texel` |
| High | `1024²` | 11 (`0..10`) | `1,398,101` | `2,796,202` | **53.33 MiB** | 10 (`1..10`) | `0.50 mm/texel` |

**Minimal edits needed (all in `stdlib/materials/`):**
1. Add template constants `{{DIM0}}`, `{{MAX_MIP}}`, `{{BANK_STRIDE}}` (or inline WGSL `const CONTINUUM_DIM0: u32 = ...;`) to `continuum.wgsl`, updating `continuum_level_dim`, `continuum_level_offset`, `continuum_sample_trilinear` clamp (`f32(CONTINUUM_MAX_MIP)`), and `continuum_tri_sample_meso` span (`f32(CONTINUUM_DIM0) * pitch_m`).
2. Add `continuum_bank_tables_sized(bank, state, inputs, dim0)` and `continuum_reduce_and_publish_sized(...)` in `continuum.loft` keeping default `dim0 = 256` 100% backward-compatible with existing consumers.
3. Update `continuum_granite.wgsl` to use `f32(CONTINUUM_DIM0) * pitch` for `span`, `CONTINUUM_MAX_MIP` for terminal unresolved lookup, and `CONTINUUM_MAX_MIP - 3u` (`5u/6u/7u`) for the hex-guard `lod` cap and `surround` mip (preserving the exact `1/8` span filter radius!).
4. Update `continuum_slate.wgsl` deposit to take `eps = 0.5 / f32(CONTINUUM_DIM0)` and expose `dim0` so `512²`/`1024²` can add `128`/`256`/`512` periodic grain and mica octaves (currently capped at `64`/`96` for `256²` Nyquist).
5. **Wrapping `alluvium.wgsl` & `stream_sand.wgsl` into 2D pyramids:**
   - **Keep live Macro:** `waterline`, capillary wet band, `swash`/`iron` contours, `silt` mask, coarse `ss_gravel` pitches (`42 mm`, `124 mm` in `stream_sand`; `71.3 mm` in `alluvium`), and `film_normal`/`film_rough` meniscus.
   - **Bake Meso (`512²`/`1024²` tile, e.g. `0.512 m` span = `1.0` or `0.5 mm/texel`):**
     - Bank 0 = dry sorted sand + periodic ripples + fine `ss_gravel` (`1.23 mm, 4.4 mm, 14.8 mm` using exact `ss_edge`/`ss_crystal`/`ss_over` moments!).
     - Bank 1 = wet/silt-settled sand (dampened fine relief + darker pore-saturated residual).
     - Periodicize `bcc_noise` / ripple wavevector to integer cycles per tile (e.g., `k_z = 22` cycles per `0.512 m` ≈ `43.0 cyc/m`, matching `alluvium`'s `43.3`).
   - **Keep live Micro (band-gated):** `sand`/`grain`/`fines` (`> 240 cpm`) analytical slope residual variance fold (`continuum_fold_residual_variance`) when close-up pixels `< 1 mm`.

### 5.2 Designing the `64³` M5 Carbonate Solid (from `karst.wgsl`)
A volumetric `64³` solid is the natural fit for `karst.wgsl` because carbonate bedding, calcite tension fractures, and dissolution vugs are **genuinely 3D** and must stay coherent on overhangs, eroded arches, and arbitrary carved rock meshes with zero triplanar blending seams.

**Exact `64³` 3D Mip Pyramid Geometry (`64³ → 32³ → 16³ → 8³ → 4³ → 2³ → 1³`, 7 levels, $L=6$):**
$$\text{voxels/bank} = \frac{8^7 - 1}{7} = 299{,}593 \quad (\text{level 0 alone} = 64^3 = 262{,}144)$$

**Packed 3D Moment Layout Options:**

| Layout | Bytes / Voxel | Level-0 Only (1 Bank) | Full 3D Mip (1 Bank) | Full 3D Mip (2 Banks) | 3×3 Slope Moment Fidelity |
| --- | --- | --- | --- | --- | --- |
| **A. Lossless M5 Carbonate (8×`u32`, recommended)** | 32 B | 8.00 MiB | **9.14 MiB** | 18.29 MiB | **Exact** symmetric 3×3 `E[∇h ⊗ ∇h]` (`xx, yy, zz, xy, xz, yz`) — projects onto *any* mesh normal `n` via `Tᵀ·C·T`! |
| **B. Dual `ContinuumRow` (10×`u32`, zero new struct)** | 40 B | 10.00 MiB | 11.43 MiB | 22.86 MiB | **Exact** symmetric 3×3 + extra slots for `moss_habitat`, `calcite_fill`, `ochre`, `cavity` |
| **C. Single `ContinuumRow` (5×`u32`, tightest)** | 20 B | 5.00 MiB | **5.71 MiB** | 11.43 MiB | **Lossy** (diagonal-only or scalar trace `tr(Q)`) — cannot preserve anisotropic bedding-vs-fracture variance on arbitrary normals |

**Recommended Option A (32 B/voxel) word mapping (all linear, exact 2×2×2 box reductions):**
- `w0`: `pack4x8unorm((128 + 127·albedo_res/gain)/255, vug_pocket_cov)`
- `w1`: `pack4x8unorm(calcite_fill, ochre_iron, cavity_occ, crystal_mask)`
- `w2`: `half2(grad.x, grad.y)` — mean 3D relief gradient `E[∇h]` (m/m)
- `w3`: `half2(grad.z, height_mm)` — `E[∇h].z` + `karst_crust` / relief height in mm
- `w4`: `half2(Q_xx, Q_yy)` — raw diagonal second moments (including unresolved micro `lost` split isotropically!)
- `w5`: `half2(Q_zz, Q_xy)`
- `w6`: `half2(Q_xz, Q_yz)`
- `w7`: `half2(r4_base, scalar_porosity_var)`

**Scale Partition for `karst.wgsl` into the `64³` M5 Solid (e.g., `span = 0.512 m`, `8 mm/voxel`, Nyquist = `62.5 cpm`):**
- **Bake into `64³` solid (periodic lattice wrap OR object-local clamped):**
  - `beds` (`5.3, 13.4, 4.2 cpm`), `rind` (`16.8, 39.6, 19.2 cpm`), and optional low-pass `chip` (`~56 cpm` clipped to Nyquist) + `vug` / early deposit bands / ore / iron patina / porosity.
  - Bake `karst_crust` base bedding + groove term into `w3` height and `w2..w3` gradient (or keep `karst_crust` live if mesh silhouette displacement is required).
- **Keep live Macro (object/world-space):**
  - Main `joint: vec4f` (distance, strength, calcite fill, wear) + rust fringe + younger oblique calcite-healed breaks + gravity-driven `drain` streaks & `waterline` capillary band + `karst_habitat` moss gating.
- **Keep live Micro (band-gated via `continuum_band_active(fp.min_axis_m, f_min_cpm)`):**
  - `spar` (`117–162 cpm`), `grit` (`316–472 cpm`), `salt` (`823–1257 cpm`), `flour` (`2131–2863 cpm`), `crystal` pocket, and moss `felt`/`crown`/`fuzz`/`tips` (folding lost energy into `r⁴` once via `km_rough`).
- **Derive secondary optical layer post-lookup:**
  - Tangent-project the reconstructed 3×3 covariance `C = Q − g·gᵀ` onto the mesh surface frame `T` (`C_ts = Tᵀ·C·T`), run `continuum_project_psd`, and compute `r_eff` in a single ledger.
  - Reconstruct `film_normal = normalize(n − follow * relief_grad_tan − 0.00081 * streak.grad)` and `film_rough` analytically from `coat` + `porous` (zero extra solid channels needed).
- **3D Mip Reduction Pass:**
  - Replace the 4-tap 2×2 box in `continuum_reduce.wgsl` with an 8-tap `2×2×2` box (`0.125 * sum`) across 6 ordered passes (`mip 1..6`: `32³, 16³, 8³, 4³, 2³, 1³`). Keep `continuum_half_bits`/`continuum_from_half` codec unchanged.
  - Use bitwise `& (dim - 1u)` wrapping for periodic tile mode, or `clamp(xyz, 0, dim-1)` for clamped single-monolith hero bake mode.

---

## 6. Wave 2 Pre-Flight Checklist
- [ ] Confirm whether `64³` M5 carbonate solid should be **periodic tileable** (needs integer-period `km_noise`/`bcc_noise` wrapper) or **hero object-local clamped** (zero noise edits).
- [ ] Parameterize `continuum.wgsl` (`CONTINUUM_DIM0`, `CONTINUUM_MAX_MIP`, `CONTINUUM_BANK_STRIDE`) with `256` default so zero existing scenes break.
- [ ] Upgrade `slate_eval_brdf` to `continuum_smooth_ggx_kc` + `w_proj` clamping (matching `continuum_granite_direct`).
- [ ] Extract `ashlar_mode` cylinder center and `gravity: vec3f` out of `continuum_slate.wgsl` before attaching to arbitrary meshes.
- [ ] Reuse `granite_vein_filtered` + `granite_joint_set` runoff + `granite_exposure_chart` moment-shift + `km_pocket` + `ss_crystal` rather than re-authoring equivalent helpers.
