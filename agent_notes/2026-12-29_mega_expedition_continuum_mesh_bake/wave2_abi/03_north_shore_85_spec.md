# Wave 2 Implementation Spec — North Shore v7 `7.6 → 8.5+/10` Upgrade
**Owner:** Neon-8 (Foliage, Granite, Shrine, Moss, Slope, GI & Creek Spec Lead)  
**Target Scene:** [`scenes/north_shore_v7/`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/) (+ strictly additive `stdlib/` fixes, **`0 LOC` in `crates/`**)  
**Boundary Contract:** Bark & trunk relief (`k == 4u, 5u, 6u`, `hp_bark`, `cedar_fluted_bark_displacement`, `rs_bark_fibers`, `organ == 14u` bark shading) are **owned exclusively by Neon-6**. This spec owns **every other visual element** in `north_shore_v7` across `cam0`, `cam1`, and `cam2`.  
**Non-Regression Invariants:** Keep v7's live `wave_cs` ripples + `fall_vs`/`fall_fs` aerated crests, live `rs_bent` wind sway, dynamic `SunShadow` B-spline PCF, 3-camera rig (`cam ∈ 0..2`), and interactive frame budget.

---

## 0. Executive Upgrade Scorecard (`7.6 → 8.5+/10`)

| # | Pillar | Current v7 Failure (`7.6/10`) | Wave 2 Target (`8.5+/10`) | Primary Files |
|---|---|---|---|---|
| **1A** | Foreground Foliage (`cam2`) | 1-quad `rs_diamond` cedar inflated **1.74× L / 2.52× W** + `rs_fold` redwood ×1.36 hanging in `cam2` | Curved multi-span cedar/redwood sprays + lance/frill alpha-cutout + `cam2` near-lens clearance | `planting.wgsl`, `rooted_sprays.wgsl`, `world_passes.wgsl` |
| **1B** | PNW Ferns, Salal & Alder | `NEAR_BLADE = 0.55` crushes fern area to **0.22–0.45×**, zero teeth, flat 2-quad mid fronds, 7 fronds/clump | Full `1.0×` width curved `cambered_leaf` (`teeth = 0.31`), 10–12 fronds/clump + pedestal bounce, `micro_thin_transmission` + `eval_eon_diffuse` + wax | `planting.wgsl`, `rooted_sprays.wgsl`, `cambered_leaves.wgsl`, `world_passes.wgsl` |
| **1C** | Sub-Pixel Stems | 0.26–4 mm stems drop between opaque non-MSAA samples → dotted lines | Raised taper floors (`≥1.2–3.5 mm`) + **`leaf_vs` screen-space clamp (`r_min ≥ 0.58 px`)** + coverage alpha-fading | `rooted_sprays.wgsl`, `planting.wgsl`, `world_passes.wgsl`, `north_shore_v7.loft` |
| **2A** | Creek Boulders | `hp_karst` 256² noise + `0.34` flat triangle faceting, no joints/runoff/mica | **`stdlib/materials/continuum_granite.wgsl`** (`finish = 0` coastal) — oblique joints, gravity runoff, aplite veins, reciprocal `w_proj` mica glints | `north_shore_v7.loft`, `site_common.wgsl`, `world_passes.wgsl` |
| **2B** | Carved Stone Shrine (`cam1`) | C0 `abs`/`max` roof + `76%` flat `facet_normal` + warm bright beige + red-heavy bounce → **pink pedestal & faceted roof** | **`stdlib/sdf/pagoda_roof.wgsl` (`k = 3.2`)** true 45° hip ribs + `scroll_tip` volutes + `fluted_lock` finial + **bush-hammered Aji granite (`finish = 1`)** + metallic bronze wick + gold-amber localized lantern light (`0%` roof faceting) | `world_passes.wgsl`, `site_common.wgsl`, `north_shore_v7.loft` |
| **3A** | Upper-Right Slope (`cam0`) | Bright `hp_sand` × flat warm `duff()` (`fp ≥ 0.034`), unshaded west-facing wall, moss dies with height | Deep multi-scale humus soil, `retain 0.53 → 0.76`, slower height drying, right-bank outward canopy + uphill fern/salal/sapling dressing | `world_passes.wgsl`, `site_common.wgsl`, `planting.wgsl` |
| **3B** | Olive-Gold Moss & Velvet | Cool dark pine noise (`hp_moss` max `.122,.192,.034`), no sheen, 1,852 tufts, 0 tufts on shrine | Stock v6 **`moss_bed()` + `moss_canopy()`** botanical shoots, olive-gold ramp `(1.28,1.10,.60)`, **OpenPBR Zeltner LTC sheen `(.19,.18,.063)`**, 4,096 tufts incl. shrine | `habitat_bake.wgsl`, `world_passes.wgsl`, `planting.wgsl` |
| **3C** | 48-Dir L2 SH Colored GI | Coarse `0.30 m` L1 voxels, 16 rays, 3 flat donor colors, no glossy sectors, `0.15 m` bias leaks | **`stdlib/lighting/directional_irradiance.wgsl`** 48-dir L2 SH + 24 RGB9E5 glossy sectors baked `on load` on all **58,856 `Rest` sites** + 4,096 fern stem stations (~15.4 MiB), signed barycentric interpolation, Snell's window | `north_shore_v7.loft`, `site_common.wgsl`, `world_passes.wgsl`, new `rest_gi.wgsl` |
| **3D** | Creek Water, Caustics & `transmit()` | Shared high-freq `warp` fingerprint swirls, SSR speckle, `ri_caustic` hard `0.0` black cusps, milky `0.049` scatter floor | Dispersive band-limited ripples, calm-gated SSR + reflected mist, `ri_caustic` neutral `1.0` fallback + smooth grazing, **`transmit()` floor `0.049 → 0.017`** | `water_and_finish.wgsl`, `stdlib/materials/river_interface.wgsl` |

---

## 1. Pillar 1 — Foliage, Curved Compound Ferns & Zero-Dot Stems

### 1.1 Kill `cam2`'s Inflated `rs_diamond × 1.74` Kite Leaves

**Root causes verified in code:**
- [`stdlib/botany/rooted_sprays.wgsl:59-63, 249`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L59-L63): `rs_cedar_spray` emits 1-quad straight-edged `rs_diamond(..., .15*l, .07*l)`.
- [`scenes/north_shore_v7/planting.wgsl:107-111`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L107-L111): `pt.p = base + 1.74*delta + .78*(delta - pt.uv.y*(tip-base))` scales length `1.74×` and width **`2.52×`** (full width `0.434*l`!) — creating flat kite polygons directly in front of `cam2`.
- [`scenes/north_shore_v7/planting.wgsl:121`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L121): redwood `rs_fold` inflated `1.36×` over `.135*l` width (`rooted_sprays.wgsl:218`).

**Exact Wave 2 changes:**
1. **Replace cedar `rs_diamond` with curved 2-span scale-spray fronds (`rooted_sprays.wgsl:245-249` + `planting.wgsl:103-112`):**
   - In `planting.wgsl:107-111`, **delete** the `+ .78*(delta - pt.uv.y*(tip-base))` lateral inflation. Replace with slender axial-dominant scaling:
     ```wgsl
     let axial = pt.uv.y * (tip - base);
     let lateral = delta - axial;
     pt.p = base + 1.28 * axial + 0.68 * lateral;
     ```
   - Upgrade each cedar scale-spray feather (`rooted_sprays.wgsl:245-249`) from 1-quad `rs_diamond` to a **curved 2-quad `rs_grid` lance spray** (`1 × 2` longitudinal spans = 2 quads/feather; `CEDAR` prototype `9 + 4*(1 + 6*2) = 61` quads — or keep 1-quad geometry for distant tiers and **always** apply the curved serrated scale cutout below!).
   - In `planting.wgsl:121`, reduce redwood inflation `1.36 → 1.05`; in `rooted_sprays.wgsl:218`, narrow redwood needle strip `width = .135 → .088` so sprays read as feathery conifer twigs instead of diamond kites.
2. **Analytical curved conifer scale / needle alpha-cutout (`world_passes.wgsl:leaf_fs` & `leaf_shadow_fs`):**
   - Apply a footprint-aware curved feather silhouette `discard` mask on `organ == 9u` (cedar) and `organ == 10u` (redwood) in **both** `leaf_fs` and `leaf_shadow_fs` (passing `uv`, `attr`, `tag` through `leaf_shadow_vs` → `leaf_shadow_fs` so sun shadows match identically):
     ```wgsl
     if organ == 9u || organ == 10u {
         let edge = abs(2.0 * f.uv.x - 1.0);
         let taper = pow(max(0.0, sin(RS_PI * pow(f.uv.y, 0.78))), 0.68) * (1.0 - 0.18 * f.uv.y);
         // Cedar (9u): overlapping scale lobes; Redwood (10u): opposing feathery needle notches.
         let freq = select(34.0, 22.0, organ == 9u);
         let notch = select(0.42, 0.24, organ == 9u);
         let frill = (1.0 - notch) + notch * (0.5 + 0.5 * sin(f.uv.y * freq + f.attr.x * 14.0));
         let soften = smoothstep(0.012, 0.045, fp); // disable cutout at far sub-pixel range to prevent thinning
         if edge > mix(taper * frill, taper, soften) { discard; }
     }
     ```
   - Zero straight rhombus edges remain at any viewing distance; `soften` guarantees distant canopy density never thins out.
3. **`cam2` near-lens corridor clearance (`planting.wgsl:23, 318-325`):**
   - In `hanging_spray()`, check proximity to `cam2`'s eye (`vec3f(-0.80, 1.68, -0.56)`): if `min(distance(p, CAM2_EYE), distance(p + 0.5*span*x, CAM2_EYE)) < 1.25`, gently lift `x.y += 0.28` and cap `size *= smoothstep(0.65, 1.35, dist_cam2)` so overhanging sprays frame the top corners gracefully instead of clipping into the lens.

---

### 1.2 Curved Compound PNW Sword Fern Plumes (`teeth = 0.31`, Full Width!) + Salal & Alder

**Root causes verified in code:**
- [`scenes/north_shore_v7/planting.wgsl:77, 179, 185`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L77): `const NEAR_BLADE = .55;` shrinks every near sword fern pinna to `0.55×`, compounded on `rooted_sprays.wgsl:158-161` (`0.128..0.182` length, `0.13..0.173` width vs v6's `0.148..0.209` and `0.155..0.207`) → **~0.22–0.45× blade area**!
- `rs_grid(..., organ = 1u)` (`rooted_sprays.wgsl:93-112`) omits serrated teeth entirely.
- Mid-bank ferns (`rs_mid_frond`, `planting.wgsl:176`) collapse to flat 2-quad `rs_fold` (`36 quads/frond`).
- Near whorls have only `7` fronds (`planting.wgsl:166`) vs v6's `12` golden-angle fronds with shrine-pedestal reflection.

**Exact Wave 2 changes:**
1. **Restore full pinna width & eliminate `NEAR_BLADE = 0.55` crush:**
   - Set `const NEAR_BLADE = 1.0;` in `planting.wgsl:77` (affecting near ferns, mid ferns, salal, and near alder; tune mid-fern multiplier `1.44 * NEAR_BLADE` → **`1.05`** so mid ferns match near ferns cleanly without oversizing!).
   - In `stdlib/botany/rooted_sprays.wgsl:158-161` (`rs_sword`): restore v6's exact PNW sword fern pinna proportions:
     ```wgsl
     let spread = pow(max(0.0001, sin(RS_PI * pow(t, 0.72))), 0.58) * (1.0 - 0.32 * t);
     let l = len * (0.148 + 0.061 * rnd(seed + 551u)) * (0.86 + 0.25 * rnd(h + 3u)) * spread;
     let w_pinna = l * (0.155 + 0.052 * rnd(h + 4u));
     ```
2. **Import & wire `cambered_leaf()` (`teeth = 0.31`) for BOTH near and mid sword fern pinnae:**
   - Import `../../stdlib/botany/cambered_leaves.wgsl` into `site_common.wgsl` (or add `teeth` parameter directly into `rs_grid_pos` for `organ == 1u` so existing callers of `rs_sword` stay backward-compatible; exact formula from [`cambered_leaves.wgsl:12-16`](file:///Users/nicholasbardy/git/loft/stdlib/botany/cambered_leaves.wgsl#L12-L16)):
     ```wgsl
     // Serrated PNW sword fern pinna (teeth = 0.31 → 4 crisp lobes per margin, cupped V-rib, twist roll)
     let rim = 1.0 - 0.31 * (0.5 + 0.5 * cos(25.13274 * s)) * abs(x);
     let span = b.width * pow(max(0.00004, sin(RS_PI * pow(s, 0.83))), 0.81);
     let ridge = 0.26 * (1.0 - abs(x)) - 0.19 * x * x;
     let q = b.root + d * s - b.len * shape.x * s * s * RS_Y
           + span * (x * across * rim + crown * ridge + rs_unit(d) * (0.11 * x * x + 0.14 * (1.0 - rim)));
     ```
   - **Upgrade tessellation:**
     - **Near hero fronds (`mid == false`, `planting.wgsl:164-213`):** 24 rachis quads + **24 pinnae × (2 wings × 4 longitudinal bands = 8 quads/pinna)** = **216 quads/frond** (samples every tooth crest & trough cleanly at `s ∈ {0, .25, .50, .75, 1.0}` — matching v6's serrated silhouette!).
     - **Mid/bank fronds (`mid == true`, `SWORD` prototype bank):** replace flat 2-quad `rs_fold` with **12 rachis quads + 16 pinnae × (2 wings × 3 longitudinal bands = 6 quads/pinna)** = **108 quads/frond** (3× richer than v7's 36-quad flat diamonds, curved + serrated with `teeth = 0.31`!).
     - Also mirror a subtle serrated tooth edge refinement in `leaf_fs` (`organ == 1u`) for sub-quad close-up crispness:
       ```wgsl
       if organ == 1u {
           let tooth = 1.0 - 0.18 * (0.5 + 0.5 * cos(25.13274 * f.uv.y));
           if abs(2.0 * f.uv.x - 1.0) > tooth && fp < 0.012 { discard; }
       }
       ```
3. **Dense natural fern whorls & shrine choreography (`planting.wgsl:151-175`):**
   - Raise near clump whorl size from `stride = 7u` → **`11u`** fronds/clump (8 hero sites × 11 fronds × 216 quads = `19,008` quads, up from `9,408` quads) with golden-angle `2.399963 rad` azimuths and `12%` spent rust-brown fronds (`(7u*j + 12u*i) % 25u < 3u` → `organ = 16u`, rust-brown `vec3f(.181, .080, .024)`, drooping terminal curl).
   - **Shrine boulder reflection (`i == 2u`, boulder 0):** port v6's exact pedestal-deflection rule (`into = max(0., dot(a, to_pedestal)); a = rs_unit(a + into * (1.10 * outward + hand * sideways))`) so hero fronds cascade Lushly around the shrine base instead of poking into granite.
   - Add 2 dedicated v6-inspired hero rhizomes: a front-ledge hanging fern on boulder 0 (`rock(0u, vec2f(.18, .31))`) and an upturned hero crozier leaning across the boulder shoulder.
4. **Curved Salal & Alder Sprays (`planting.wgsl:215-275`):**
   - `salal()`: with `NEAR_BLADE = 1.0`, scale `1.41 * 0.55 = 0.775` → **`0.98`** (full broad leathery oval blades, 3 longitudinal curved spans + midrib cup via `organ == 4u` in `rs_grid`), slightly pitch upper leaves toward the clearing light (`+0.12 * RS_Y`).
   - `alder()`: remove `mix(NEAR_BLADE, 1., ...)` near shrink → full `1.0` leaf size (`0.14–0.23 m` curved `2×4` `rs_grid` blades) with gentle natural droop (`shape.x = 0.28`) and slight margin serration (`teeth = 0.12`) in `leaf_fs` for `organ == 8u`.
5. **Physical Thin-Leaf Tissue Optics (`world_passes.wgsl:leaf_fs:604-662`):**
   - Import `stdlib/materials/openpbr.wgsl` (`eval_eon_diffuse`) and `stdlib/materials/micro_surface.wgsl` (`micro_thin_transmission`).
   - Replace v7's flat `light += back * vec3f(.73, 1., .52) * leaf.trans` with v6's mm-thickness Beer-Lambert transmission + EON diffuse + wax coat:
     ```wgsl
     let rib = max(midrib, 0.72 * veins);
     let spent = (organ == 16u);
     let tissue_mm = mix(0.22 + 0.08 * u, 1.00 + 0.60 * midrib, rib);
     let absorption = select(vec3f(0.125, 0.445, 0.040), vec3f(0.23, 0.54, 0.062), organ == 4u || organ == 7u || organ == 8u);
     let scatter = select(0.62, 0.33, spent);
     let wax = select(0.39, 0.24, spent);
     var ms = micro_surface_default(rho, n);
     ms.sss_weight = scatter;
     ms.sss_color = absorption;
     ms.sss_radius_mm = 0.71;
     ms.thickness_mm = tissue_mm;
     ms.subsurface_anisotropy = 0.42;
     // Direct backlit sun transmission (angle-dependent optical path!):
     let sun_trans = sun * micro_thin_transmission(ms, n, v, l);
     // Indirect rear bounce transmission:
     let through = 0.32 * scatter * pow(absorption, vec3f(tissue_mm / 0.71));
     let basis_l = openpbr_frame(n, f.axis);
     let wo_l = transpose(basis_l) * v;
     let wi_l = transpose(basis_l) * l;
     let front_sun = sun * eval_eon_diffuse(wo_l, wi_l, rho, 0.31) * max(0.0, nl);
     let diffuse_gi = (rho * indirect_front + through * indirect_back) * (mix(0.61, 1.0, f.attr.y) / RS_PI);
     let spec_wax = wax * (sun * hp_ggx(n, v, l, ns_unit(v + l, n), leaf.rough, 0.031)
                         + sky_gloss_rgb * 0.24);
     let lit = front_sun + sun_trans + diffuse_gi + spec_wax;
     ```

---

### 1.3 Zero Dotted Sub-Pixel Stems (Physical Floors + Screen-Space Clamp + Coverage Filter)

**Exact pixel-size derivation (`1280×720`, `cam0` `tan_half_fov = 0.394`):**  
`1 px = 1.09 mm/m` → `3.3 mm` diameter at 3 m, `6.6 mm` at 6 m, `10.9 mm` at 10 m. Every stem thinner than 1 px currently breaks into dashed dots in the opaque non-MSAA `botany_pass` (`north_shore_v7.loft:67`), and `sr_aa` rejects depth edges (`shore_resolve.wgsl:151`).

**Exact 3-part fix (guarantees ZERO broken/dotted stems at all depths):**

1. **Raise physical taper floors (stop sub-millimetre hairs near the camera):**

   | Stem Organ | Exact File & Line | Current Tip Radius | Wave 2 Floor Radius |
   |---|---|---|---|
   | Sword fern rachis | `rooted_sprays.wgsl:146` | `len*.0044*(1.-.94*t)` (0.26 mm) | `len*.0052*(1.-.68*t)` (**1.6 mm**) |
   | Cedar spray stem | `rooted_sprays.wgsl:234` | `.006*len*(1.-.94*t)` (0.36 mm) | `.0072*len*(1.-.65*t)` (**2.5 mm**) |
   | Cedar lateral arm | `rooted_sprays.wgsl:243` | `len*.013*(1.-.8*c.y)` (flat!) | `len*.017*(1.-.52*c.y)` (**8 mm**, angled cross-rib) |
   | Salal cane | `rooted_sprays.wgsl:253` | `len*vec2f(.010,.0007)` (0.35 mm) | `len*vec2f(.011,.0032)` (**2.2 mm**) |
   | Redwood bough stalk | `planting.wgsl:117` | `.64*` shrink (1.28 mm) | **Remove `.64*` shrink** (`1.0×` → **2.0 mm**) |
   | Vine stem & petiole | `planting.wgsl:289, 295` | `.006-.004*t` / `.002` | `.0075-.0038*t` (**3.7 mm**) / `.0035` (**3.5 mm**) |
   | Litter petiole & bloom stem | `planting.wgsl:486, 504` | `.0012` / `.0017` | `.0032` / `.0035` (**3.5 mm**) |

2. **Exact radius packing in `attr.z` for all stem organs (`planting.wgsl`):**
   - Standardize `attr.z = saturate(r_orig / 0.05)` (resolution `0.2 mm`, covers `0..50 mm`) for `organ ∈ {15u, 18u, 19u}` (and keep `r_orig / 2.5` for thick `organ == 14u` limbs owned by Neon-6 — note `r_orig` decode checks `organ == 14u`).
   - In `bent_vertex()` (`world_passes.wgsl:580`), scale `attr.z *= transform.origin.w` for instanced stems (`q >= CEDAR.x && q < TUFT.x`) — already in place at line `580`!

3. **Screen-space minimum tube radius clamp in `leaf_vs` + coverage attenuation in `leaf_fs` (`world_passes.wgsl:587-660`):**
   - Pass an extra scalar `cov: f32` inside `LeafV` (pack into `f.attr.w` for stem organs `15u, 18u, 19u`, since `f.attr.w` is only read by `organ == 11u` moss!).
   - In `leaf_vs`:
     ```wgsl
     let organ = f.tag & 255u;
     let is_stem = (organ == 15u || organ == 18u || organ == 19u);
     if f.tag != 0u && is_stem {
         let cam = camera();
         let z = max(cam.near_z, dot(f.p - cam.eye, cam.fwd));
         let px_m = 2.0 * cam.tan_half_fov * z / resolution().y;
         let r_orig = max(0.0005, 0.05 * f.attr.z);
         // Guarantee >= 1.24 px silhouette diameter (0.62 px radius) so 3-sided tubes never skip pixel centers!
         let r_min = min(0.014, 0.62 * px_m);
         if r_orig < r_min {
             let rad = ns_unit(f.n - dot(f.n, f.axis) * f.axis, f.n);
             f.p += rad * (r_min - r_orig);
             f.attr.w = saturate(r_orig / r_min); // true sub-pixel geometric coverage
         } else {
             f.attr.w = 1.0;
         }
     }
     ```
   - **Thin-stem coverage anti-aliasing (`north_shore_v7.loft` + `leaf_fs`):**
     - **Option A (Preferred — zero opaque-wire darkening):** Split `botany_pass` into:
       1. `botany_opaque_pass` (`blend: opaque`): leaves, moss tufts, thick limbs (`organ != 15u && organ != 18u && organ != 19u`, or `cov >= 0.99`).
       2. `botany_stem_pass` (`blend: alpha`, depth test against `DepthBuf`, **depth write off** if supported or after terrain/leaves): draws thin sub-pixel stems (`cov < 0.99`) with `alpha = clamp(f.attr.w, 0.28, 1.0)` — producing silky, unbroken antialiased twigs over sunlit mist/sky!
     - **Option B (Single-pass opaque fallback if `botany_stem_pass` depth-write toggle isn't exposed):** Keep single `botany_pass` (`blend: opaque`) and blend `lit` toward local ambient sky/mist GI by `mix(0.55, 1.0, f.attr.w)` so clamped far twigs soften into the atmospheric depth instead of drawing harsh black 1.2 px wires.

---

## 2. Pillar 2 — Continuum Granite Boulders & Sculpted Pagoda Aji Shrine

### 2.1 Wire `stdlib/materials/continuum_granite.wgsl` onto Creek Boulders (`k == 1u, 2u`, optional `3u`)

**Schedule & Table Additions (`scenes/north_shore_v7/north_shore_v7.loft`):**
- Import `stdlib::materials::continuum::{ContinuumRow, ContinuumState, continuum_bank_tables, continuum_study_donors, continuum_reduce_and_publish}` and `stdlib::materials::continuum_granite::{continuum_granite_finish_inputs}`.
- Instantiate **two** `on load` Continuum banks (256² = `3.33 MiB` each; **6.66 MiB total** — or upgrade cleanly to `512²` once Wave 2's parameterized `continuum_bank_tables_sized` lands):
  1. **Bank A — `GraniteBank` / `GraniteStatus`** (boulders `k == 1u, 2u, 3u`):
     - `continuum_granite_finish_inputs(seed: 1u, mafic_ratio: 0.13, finish: 0.0)` — Bank 0 = 46.08 mm intact coastal crystal inset (`0.18 mm/texel`), Bank 1 = 768 mm weathered coastal ledge exposure (`3.0 mm/texel`).
  2. **Bank B — `AjiBank` / `AjiStatus`** (carved shrine `k == 7u, 8u, 9u`):
     - `continuum_granite_finish_inputs(seed: 7u, mafic_ratio: 0.11, finish: 1.0)` — bush-hammered **Aji granite** (`aji_granite_cut`, directional `0.56 rad` chisel marks, crisp mineral grain).
- Bind `GraniteBank`, `GraniteStatus`, `AjiBank`, `AjiStatus` read-only into `terrain_pass` (`north_shore_v7.loft:70`).

**Shader Wiring (`scenes/north_shore_v7/world_passes.wgsl`):**
- Include/inject `stdlib/materials/continuum.wgsl`, `stdlib/textures/study_observation.wgsl`, `stdlib/textures/granite_study.wgsl`, `stdlib/materials/granite_observation.wgsl`, and `stdlib/materials/continuum_granite.wgsl` into `world_passes.wgsl`.
- Supply a `continuum_load(index: u32) -> ContinuumRow` switcher (or bind a private module var `var<private> g_granite_bank_id: u32 = 0u;` read by `continuum_load` to choose `GraniteBank[index]` vs `AjiBank[index]` — **zero edits to `continuum_granite.wgsl`!**).
- In `solid_fs` for **`k == 1u || k == 2u`** (and `3u` cobbles):
  1. **Remove flat boulder triangle faceting (`solid_vs:358`):** change `mix(n, facet_normal(i, p, n), .34)` → **`0.08`** (or `0.0`) so `continuum_granite`'s real joint planes & crystal normals drive the form instead of low-poly quad creases.
  2. Compute exact anisotropic pixel footprint via `continuum_fp_from_grad(dpdx(f.p), dpdy(f.p), n)` (`continuum.wgsl:209`).
  3. Evaluate `let gs = granite_cut_surface(f.p, n, vec3f(0.0, -1.0, 0.0), fp_grad, GraniteStatus[0], vec2f(0.58, 0.68), 1.0);` — delivering:
     - **Two oblique finite-patch joint fracture families** (`granite_joint_set`) with intact rock bridges, dark recessed openings, and chipped banks;
     - **Gravity-projected runoff lanes** (`runoff` with footprint-conserved Gaussian area);
     - **Antiderivative-filtered aplite veins** (`granite_vein_filtered`) + **3D mafic inclusions** (`granite_facies`);
     - **Reciprocal band-gated mica cleavage flakes** (`190–850 cpm`, `gs.flake_normal`, `gs.coverage`).
  4. Apply North Shore's cool coastal slate-granite grade (`gs.albedo *= mix(vec3f(.78, .85, .91), vec3f(1.02, 1.06, 1.10), grain3(3.1 * f.p))` — keeping linear mean ~`0.11–0.14`, never washed out), combine `gs.normal` with `BEDDING_STRENGTH * fault(f.p)` macro bedding seam only subtly (`0.35×` old strength to avoid double-cracking).
  5. **Direct lighting with reciprocal mica micro-glints:** replace `hp_lit`'s isotropic direct specular on bare/damp granite with **`continuum_granite_direct(gs, v, l) * direct`** (which uses `continuum_fast_far_brdf` + `continuum_smooth_ggx_kc` + projected-area clamp `w_proj = min(1, vf.z/nv)*min(1, lf.z/nl)`), modulated by wet-film darkening `(1 - 0.58 * wet.x)` and layered beneath `ri_wet_shelf` air-water coat (`ior = 1.333`, `op_coat_darkening`, smooth coat normal `mix(n, gs.normal, 0.18)`).

---

### 2.2 Sculpted Pagoda Roof (`pagoda_roof.wgsl`, `k = 3.2`), Corner Volutes, Aji Granite & Non-Pink Pedestal (`cam1`)

**Root causes verified in code:**
- [`world_passes.wgsl:128-141`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L128-L141): C0 `abs`/`max` roof + `±7 mm` vertex chip (`line 162`) + **`76%` flat `facet_normal` (`line 357`)** exposes every quad diagonal on the lantern roof in `cam1`.
- [`world_passes.wgsl:386-390, 472, 481`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L386-L390): warm bright pedestal `vec3f(1.02, .99, .95) * 0.21` bathed in unoccluded red-heavy `bounce` (`vec3f(.810, .301, .062)`, R/B = 13.1) + cool blue sky `(.68, .83, 1.02)` → **dusty pink/mauve pedestal**.

**Exact Wave 2 changes:**

1. **Wire `stdlib/sdf/pagoda_roof.wgsl` (`k = 3.2`) + `stdlib/sdf/fluted_lock.wgsl` into `rest_cs` (`world_passes.wgsl`):**
   - Import `../../stdlib/sdf/pagoda_roof.wgsl` and `../../stdlib/sdf/fluted_lock.wgsl`.
   - Upgrade `CHARTS[8]` (shrine roof) resolution from `64 × 18` → **`96 × 28`** (adds only `1,728` vertices to `Rest`, well inside `512 × 232 = 118,784` half-width = `59,392`? Wait — check `Rest` dimensions! `Rest` is `512 × 232`: each vertex occupies 2 texels (`px`, `px+(1,0)`), so `Rest` holds `256 × 232 = 59,392` vertices! Currently `58,856` vertices are used, leaving `536` free slots. Bump `target Rest: rgba32f 512x256` (`65,536` vertex slots, `+0.75 MiB`) so `CHARTS[8]` (`96 × 28 = 2,907` verts) and higher-res shrine posts/pedestal fit with ample headroom!).
   - Define the shrine-local SDF evaluator (rotated by `yaw = 1.265 - 0.25*RS_PI` so the 4 square hips align cleanly with `post(0..3)`):
     ```wgsl
     const SHRINE_ROOF_K: f32 = 3.2;
     const SHRINE_ROOF_Y0: f32 = 0.995; // eave datum above NS_SHRINE_BASE.y
     const SHRINE_ROOF_SPAN: f32 = 0.56;
     const SHRINE_ROOF_RISE: f32 = 0.285;
     const SHRINE_ROOF_TURN: f32 = 0.088;

     fn shrine_roof_sdf(p_local: vec3f) -> vec2f {
         // p_local is in shrine-aligned coordinates with origin at roof eave plane (0, SHRINE_ROOF_Y0, 0).
         let k = SHRINE_ROOF_K;
         let d = pagoda_roof(p_local / k, SHRINE_ROOF_SPAN / k, SHRINE_ROOF_RISE / k, SHRINE_ROOF_TURN / k) * k;
         // Four carved stone warabi-te corner volutes via scroll_tip (folded into +X/+Z quadrant):
         let qv = vec3f(abs(p_local.x), p_local.y, abs(p_local.z));
         // Align volute plane along the 45-deg diagonal hip:
         let diag_r = 0.70710678 * (qv.x + qv.z);
         let diag_t = 0.70710678 * (qv.x - qv.z);
         let vol_center = vec3f(0.70710678 * 2.0 * SHRINE_ROOF_SPAN - 0.022, SHRINE_ROOF_TURN + 0.018, 0.0);
         let volute = scroll_tip(vec3f(diag_r, qv.y, diag_t), vol_center, 0.036, 0.014);
         // Returns vec2f(roof_slab, min(fascia_and_45deg_hip_ribs, corner_volutes))
         return vec2f(d.x, min(d.y, volute));
     }
     ```
   - **Surface projection inside `carving(8u, ...)` (`rest_cs` `on load`):**
     - For roof body rings (`j = 2..20`, mapping square-folded plan radius `r ∈ [0.10, 0.60]` & underside soffit + upper slope), start at the analytical parabolic surface `y = SHRINE_ROOF_Y0 + pitch + tip ± thick` and run **4 damped Newton/ray-projection steps** onto `min(d.x, d.y) == 0` along the local surface ray, producing an **exact watertight mesh** of the concave 4-hip pagoda roof, crisp 45° diagonal hip ribs (`r ≈ 11.2 mm`), rounded stone fascia lip (`r ≈ 17.9 mm`), and upturned corner volutes!
     - For the **lotus finial (`j = 21..27`, `y ∈ [1.28, 1.52]`)**: project onto 8 radially folded **`fluted_lock`** ribs (`r0 = 0.026 m`, `r1 = 0.005 m`, cubic lotus petal curve) so finial ridges stay razor-crisp to the apex with zero bead artifacts.
     - **Analytical SDF normal in `rest_cs`:** for `k == 8u`, compute `normal` directly from a 4-tap tetrahedron gradient of `min(d.x, d.y)` (`eps = 0.0015 m`) blended only subtly with fine continuous 3D fracture (`0.002 m` amp, down from `0.007 m`!). This **completely eliminates faceted triangles** while making the 45° hip ribs and fascia drip edge pop cleanly in `cam1`!
     - **Free trim-vs-slope mask:** pack `trim_mask = smoothstep(0.0, 0.008, d.x - d.y)` into `n.w` (or recompute in `solid_fs` in 12 ALU ops!) so proud dressed hip ribs, fascia lip, and corner volutes stay dry & crisp-rimmed while recessed concave hip slopes accumulate moss & lichen!

2. **Kill Faceting & Add Architectural Craft (`world_passes.wgsl:119-165, 357`):**
   - **`world_passes.wgsl:357`:**
     ```wgsl
     if m.k == 7u { n = rs_unit(mix(n, facet_normal(i, p, n), 0.18)); }
     // m.k == 8u: 0.0 facet_normal! Use exact smooth SDF normals from pagoda_roof + fluted_lock!
     if m.k == 9u { n = rs_unit(mix(n, facet_normal(i, p, n), 0.85)); }
     ```
   - **`k == 9u` corner posts (`world_passes.wgsl:143-151`):** add Stock v6 curved entasis `ring.x *= 1.0 + 0.11 * pow(abs(2.0 * (f32(j) / 8.0) - 1.0), 4.0);` and rounded fillet transitions at cap & plinth.
   - **`k == 7u` firebox cup (`y > 0.527`, `world_passes.wgsl:484`):** replace flat brown multiplier `vec3f(.44, .215, .074)` with Stock v6's **metallic `BRONZE` wick cup** (`base_color = vec3f(.044, .028, .012)`, `f0 = vec3f(.21, .098, .033)`, `rough = 0.37`, `metallic = 0.61`, catching warm amber glints inside the firebox!).

3. **Bush-Hammered Aji Granite + Non-Pink Pedestal (`world_passes.wgsl:386-390, 470-484`):**
   - **Material (`k == 7u, 8u, 9u`):**
     - Sample **`AjiBank`** (`finish = 1.0`) via `granite_cut_surface(f.p, n, vec3f(0., -1., 0.), fp_grad, AjiStatus[0], vec2f(0.18, 0.42), 1.4)` (lower joint density so carved stone isn't split by huge quarry faults, while keeping crisp directional bush-hammered chisel texture!).
     - **Neutral cool Aji granite grade (kills warm pink bias):** regrade `gs.albedo` with cool stone tint **`vec3f(0.86, 0.90, 0.93)`** and target linear luminance **`0.145–0.165`** (matching weathered Japanese Aji granite — down from v7's bright warm beige `vec3f(1.02, .99, .95) * 0.21`).
     - Layer v6's 4 shrine weathering accents:
       1. Fine `168/m` mineral fabric: `albedo *= 1.0 + 0.055 * (grain3(f.p * 168.0) - 0.5) * (1.0 - smoothstep(0.001, 0.006, fp));`
       2. Crustose lichen flecks (only off trim ribs): `let lichen = smoothstep(0.64, 0.79, grain3(f.p * 26.0) + 0.10 * (grain3(3.2 * f.p) - 0.5)) * (1.0 - trim_mask); albedo = mix(albedo, vec3f(0.251, 0.268, 0.204), 0.25 * lichen);`
       3. Underside soffit dark polish: `albedo *= select(1.0, 0.58, k == 8u && n.y < -0.35);`
       4. Recessed slope damp patina: `damp = max(foot, eave) * (1.0 - 0.85 * trim_mask) * smoothstep(0.19, 0.81, grain3(8.5 * f.p));`
   - **Lantern light color & sill bounce fix (`world_passes.wgsl:386-390` — kills the pink/mauve wash!):**
     ```wgsl
     // True candle gold-amber (R/G = 1.83, R/B = 7.92) instead of red-heavy (.810,.301,.062) (R/B = 13.1):
     // Neutralizes cleanly with cool blue skylight into warm stone cream, NEVER pink/mauve!
     let bounce = 0.085 * spill * smoothstep(0.08, 0.18, -d.y) * (1.0 - smoothstep(0.26, 0.42, -d.y));
     let power = (direct + bounce) * flicker() * (1.0 - smoothstep(1.12, 2.40, sqrt(rr)));
     return vec3f(0.95, 0.52, 0.12) * power;
     ```
     Notice that `bounce` now peaks only on the carved stone sill lip (`-d.y ∈ [0.08, 0.30]`) and drops to `0.0` across the middle/lower pedestal (`-d.y > 0.42`), so the lower pedestal reads as authentic cool weathered Aji granite!
   - **Enable shrine moss (`world_passes.wgsl:215`, `planting.wgsl:428`):**
     - Set `retain[7] = 0.16`, `retain[8] = 0.36 * (1.0 - 0.85 * trim_mask)` in `rest_cs` so moss colonizes the plinth crevices and recessed roof hips (staying off dressed hip ribs).
     - In `moss_pose()`, remove the blanket `distance < 0.43` ban and allocate `160` dedicated **47%-scale** `open_air_moss_tuft` placements directly on `CHARTS[7]` plinth ledges and `CHARTS[8]` concave roof hips (`trim_mask < 0.35`).

---

## 3. Pillar 3 — Upper-Right Slope (`cam0`), Olive-Gold Moss, 48-Dir L2 SH GI & Creek Water

### 3.1 Eliminate the Bare Tan Upper-Right Slope (`cam0` & `cam1`)

**Root causes verified in code:**
- `world_passes.wgsl:437`: terrain `k == 0u` samples bright tan `hp_sand` (`0.32–0.63`) and multiplies by warm `duff()` (`(.107,.048,.019)`), whose needle detail hard-cuts off at `fp >= 0.034` (`line 416`).
- `site_common.wgsl:35, 138`: west-facing right wall (`x = 4.5..7.5 m, y = 2.5..5.5 m`) takes direct `NS_SUN_DIR`, right-bank forks all point creekward (`RS_PI`, `planting.wgsl:26`), height moisture dies (`exp(-.78*h)`), and undergrowth stops around `x ≈ 4.2 m`.

**Exact Wave 2 changes:**
1. **Rich PNW forest-floor humus & far-field mottling (`world_passes.wgsl:413-445`):**
   - Darken `duff()` base humus (`line 415`):
     ```wgsl
     let stain = cw_value_noise2(xz * 2.9 + 0.45 * cw_value_noise2(xz * 1.48));
     let macro_mat = cw_value_noise2(xz * 0.72 + 0.35 * cw_value_noise2(xz * 1.9));
     // Deep cool-brown redwood/hemlock humus instead of warm orange clay:
     var body = mix(vec3f(0.015, 0.011, 0.008), vec3f(0.044, 0.028, 0.016), stain);
     // Keep organic duff/root-shadow mottling alive out to fp = 0.35 m (zero flat tan ramp!):
     let far_mottle = mix(0.72, 1.18, macro_mat) * (0.85 + 0.30 * cw_value_noise2(xz * 5.8));
     body *= mix(1.0, far_mottle, 1.0 - smoothstep(0.18, 0.40, fp));
     ```
   - In `substrate()` `case 0u` (`world_passes.wgsl:442`): reduce the bright `hp_sand` height multiplier on dry soil from `duff(f.p.xz, fp) * (.58 + .81 * m.height)` → **`duff(f.p.xz, fp) * (0.74 + 0.34 * m.height)`**, and darken `m.ao` subtly in macro duff hollows (`m.ao *= mix(0.76, 1.0, macro_mat)`). Keep `hp_sand` strictly for wet streambed (`sediment > 0`).
2. **Continuous ravine-wall moss retention (`world_passes.wgsl:215-218`, `site_common.wgsl:138`):**
   - `rest_cs` (`world_passes.wgsl:215`): raise `retain[0]` from `0.53 → 0.76`, and add a right-slope boost `+ 0.20 * smoothstep(2.0, 4.8, a.x) * smoothstep(-14.0, -1.0, a.z)`.
   - `habitat()` (`site_common.wgsl:138`): slow vertical drying from `.53 + .28 * exp(-.78 * max(h, 0.))` → **`.56 + .30 * exp(-.26 * max(h, 0.))`** so cool mossy carpet climbs seamlessly up `y = 2.5..5.5 m`.
   - `valley()` (`site_common.wgsl:178`): gently ease extreme upper wall steepness beyond `bank > 3.2 m` (`bank * (.36 + .046 * min(bank, 4.2))`) so soil doesn't form a vertical sunlit clay cliff above the right bank.
3. **Outward right-bank canopy screening & uphill dressing (`planting.wgsl:26, 304-308, 367-384`):**
   - `branch_fork()` (`planting.wgsl:26`): for `tier >= 1u` on right-bank trees (`tr.base.x > ns_creek_x(tr.base.z)`), replace the creek-only `RS_PI` lock with wide full-circle spread (`yaw = RS_PI * f32((tree + tier) & 1u) + 2.2 * (rnd(key + 1u) - 0.5)`) so upper right-bank limbs fan **uphill** across `x = 4.2..7.5 m`, casting natural dappled shadow over the slope!
   - `bank_patch()` (`planting.wgsl:367-384`): add `48` extra uphill undergrowth clumps (24 sword fern + 24 salal) covering `x = 4.0..7.2 m, z = -0.5..-13.5 m` (on the upper right wall directly visible in `cam0` and `cam1`).
   - `leader()` (`planting.wgsl:304-308`): add **6 uphill second-storey hemlock/cedar saplings** placed along `x = 4.6..6.8 m, z = -1.5..-12.0 m` (`height = 3.2..5.4 m`), framing the upper-right horizon with deep layered conifer foliage instead of bare dirt!

---

### 3.2 Stock v6 Olive-Gold Moss Atlas & OpenPBR Zeltner LTC Velvet Sheen

**Exact Wave 2 changes:**
1. **Replace `hp_moss()` noise with v6's explicit botanical shoot mat (`stdlib/materials/habitat_bake.wgsl:97-113, 163-167`):**
   - Upgrade page 2 (`kind == 2u`) — or bake a dedicated `512×512 @ 0.5 mm/texel` `MossPigment` / `MossRelief` target (`256 mm` periodic, `2.0 MiB` total) — using Stock v6's [`craft_bake.wgsl:34-67`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v6/craft_bake.wgsl#L34-L67) **`78% moss_bed() + 22% moss_canopy()`** over **`humus()`** peat:
     - 3×3 Voronoi shoot field (`9 mm` cells, `6.6 mm` arched rachis, `2.10 mm` curved overlapping leaf ribs).
     - Warm olive-chartreuse lamina `mix(vec3f(.119, .237, .019), vec3f(.293, .354, .057), hue)`, sunlit curved tip edge `vec3f(.364, .435, .110)` (61%).
     - Coherent dark peat fracture slots (`weakness`, carving `1 - 0.90*slot` in height and `1 - 0.94*slot` in pigment simultaneously).
   - Keep `hp_reduce`'s dual-moment variance folding (`r4 = mean.w + 0.5 * variance`) so roughness stays energy-conserving at every distance!
2. **Warm Olive-Gold Pigment Ramp & Ecological Sluice Mask (`world_passes.wgsl:485-492`, `site_common.wgsl:134-146`):**
   - In `solid_fs` (`world_passes.wgsl:485-486`), replace v7's cool dark pine tint `mix((.52,.72,.68), (.93,.88,.74), ...)` with v6's warm olive-gold moisture modulation:
     ```wgsl
     let broad = grain3(1.9 * p);
     let fresh = 0.69 * grain3(p * 4.8 + 0.53 * broad) + 0.31 * grain3(p * 16.0);
     let olive_tint = mix(vec3f(0.49, 0.75, 0.71), vec3f(1.09, 1.04, 0.66), smoothstep(0.31, 0.69, fresh));
     m.albedo = mix(m.albedo, olive_tint * moss.albedo * select(0.92, 1.04, k == 7u || k == 8u), cover);
     ```
   - In `species(11u)` + `leaf_fs` (`world_passes.wgsl:602, 650-656`): replace v7's uniform pine green with v6's wet-olive / dry-old-gold shoot split:
     ```wgsl
     let dry = (f.uv.x > 0.5);
     let tip = smoothstep(0.44, 0.95, f.attr.w);
     let col = select(
         mix(vec3f(0.014, 0.039, 0.007), vec3f(0.201, 0.300, 0.052), tip),  // wet olive
         mix(vec3f(0.039, 0.055, 0.009), vec3f(0.298, 0.285, 0.062), tip),  // dry golden-olive
         dry
     );
     let moisture = grain3(f.p * 6.3 + 0.81 * grain3(f.p * 15.0));
     let hue = mix(vec3f(0.58, 0.72, 0.70), vec3f(1.28, 1.10, 0.60), smoothstep(0.30, 0.69, moisture));
     rho = col * hue * (0.73 + 0.42 * u);
     ```
   - In `habitat()` (`site_common.wgsl:134-146`), add v6's water-washed sluice hollow carving + downslope joint tongues (`joint = grain3(p * vec3f(6.8, 2.1, 6.8) + 1.4 * crack)`) so boulder moss forms organic cushions & joint trails instead of airbrushed green caps.
3. **OpenPBR Zeltner LTC Velvet Sheen (`stdlib/materials/openpbr.wgsl:422-450`):**
   - Apply energy-conserving Zeltner LTC sheen on **both** `solid_fs` moss cover (`velvet = 0.31 * cover`) and `leaf_fs` 3D moss tufts (`velvet = 0.28 + 0.38 * tip`):
     ```wgsl
     fn ns_apply_moss_sheen(base_direct: vec3f, base_indirect: vec3f, n: vec3f, v: vec3f, l: vec3f,
                            direct_rgb: vec3f, indirect_rgb: vec3f, velvet: f32) -> vec3f {
         if velvet <= 0.001 { return base_direct + base_indirect; }
         let basis = openpbr_frame(n, rs_side(n, RS_Y));
         let vl = transpose(basis) * v;
         let ll = transpose(basis) * l;
         let nv = saturate(vl.z);
         var bsdf: OpenPbrBsdf;
         bsdf.p = openpbr_defaults();
         bsdf.p.sheen_ltc = true;
         bsdf.p.sheen_roughness = 0.54;
         bsdf.v = vl;
         let sheen_albedo = op_zeltner_albedo(nv, 0.54);
         bsdf.sheen_scale = vec3f(0.19, 0.18, 0.063) * velvet * sheen_albedo;
         let direct_sheen = direct_rgb * max(0.0, ll.z) * eval_sheen(bsdf, ll);
         // Indirect hemisphere velvet rim (energy-conserving directional albedo):
         let indirect_sheen = (bsdf.sheen_scale / RS_PI) * indirect_rgb;
         return (1.0 - bsdf.sheen_scale) * (base_direct + base_indirect) + direct_sheen + indirect_sheen;
     }
     ```
4. **Raise live 3D moss tuft count (`planting.wgsl:76, 412-442`):**
   - Increase `moss_pose` placements from `1,852` → **`4,096`** hero tufts (3,520 boulders + 416 mossy nurse log + 160 shrine plinth/roof hips). Still only `4,096 × 44 = 180,224` quads (tiny fraction of `botany_pass`!).

---

### 3.3 48-Dir L2 SH Colored Directional Bounce + 24 RGB9E5 Glossy Sectors on `Rest` Sites

**Why this is the single largest lighting leap (`-38%` to `-44%` MAE in v6 benchmarks):**  
v7's `0.30 m` L1 voxel grid (`canopy_bake.wgsl`) has no L2 lobe, no glossy sectors, `0.15 m` normal bias leaks across thin stone/leaves, only 3 flat donor colors in `donor()`, zero leaf transmission bounce, and zero underwater Snell refraction.

**Exact Wave 2 Architecture (reuses `stdlib/lighting/directional_irradiance.wgsl` directly, ~15.4 MiB total!):**

1. **Exact Storage Structs (`scenes/north_shore_v7/north_shore_v7.loft` + new `scenes/north_shore_v7/rest_gi.wgsl`):**
   - Keep `RestLightRow` = **256 bytes** (`64 × u32` / `16 × v4`), matching v6's exact `LightField` ABI:
     ```wgsl
     // Imported directly from ../../stdlib/lighting/directional_irradiance.wgsl:
     //   sector_direction(k, side), DiffuseSH (9 × vec3f), project_irradiance(),
     //   diffuse_irradiance(), pack_radiance(), unpack_radiance()
     struct RestDirectSeed {
         mean: vec4f, // rgb = L1 sky mean, w = sun disk visibility (4-tap soft sun)
         x: vec4f,    // rgb = L1 sky X,    w = exact ray-marched lantern visibility!
         y: vec4f,    // rgb = L1 sky Y,    w = site_material_id (f32)
         z: vec4f,    // rgb = L1 sky Z,    w = submerged_depth (m)
     } // 64 bytes/site
     struct RestLightField {
         sh_mean: vec4f, // .xyz = DiffuseSH.mean, .w = sun_vis
         sh_x: vec4f,    // .xyz = DiffuseSH.x,    .w = lantern_vis
         sh_y: vec4f,    // .xyz = DiffuseSH.y,    .w = depth_m
         sh_z: vec4f,    // .xyz = DiffuseSH.z,    .w = ready
         sh_xx: vec4f,   // .xyz = DiffuseSH.xx
         sh_yy: vec4f,   // .xyz = DiffuseSH.yy
         sh_xy: vec4f,   // .xyz = DiffuseSH.xy
         sh_yz: vec4f,   // .xyz = DiffuseSH.yz
         sh_zx: vec4f,   // .xyz = DiffuseSH.zx
         sectors: array<u32, 24>, // 24 equal-area RGB9E5 glossy radiance sectors (96 B)
         _pad: array<u32, 4>,     // 16 B align → exact 256 bytes total
     }
     ```
   - **Capacity & Memory Ledger:**
     - `Rest` vertices (after `CHARTS[8]` upgrade to `96×28`): `~60,600` sites.
     - Plus `4,096` hero fern/salal stem stations (`4` stations × `1,024` near/mid hero fronds, cutting fern visibility error by ~4× just like v6!).
     - Total `REST_LIGHT_COUNT = 65536`:
       - `RestDirect` (`on load` immutable seed): `65,536 × 64 B` = **4.00 MiB**
       - `RestLight` (persistent L2 SH + 24 RGB9E5): `65,536 × 256 B` = **16.00 MiB** (**6.3× smaller than v6's 100.2 MiB!**)

2. **Two-Pass Immutable `on load` Bake (`north_shore_v7.loft`):**
   - **Upgrade `inject_cs` (`world_passes.wgsl:261-283`) first** so the `Vox` / `Exitant` volume holds **true material albedos + moss cover + olive-green foliage transmission** instead of 3 flat donor colors:
     - Sample `habitat()` + moss olive albedo `(.155, .218, .038)` on mossy rock/bed cells.
     - Add thin-leaf transmission bounce `vec3f(.092, .178, .042)` on canopy/fern foliage cells.
     - Add lantern emission into the firebox voxel cell so nearby moss/boulders receive true colored lantern GI!
   - **`pass rest_direct on load`** (`dispatch(s::rest_direct_cs, 1024)` @ `workgroup_size(64)`):
     - For each `Rest` vertex `i` (with station lift `p += 0.014 * moss * select(1.0, 0.47, k == 7u || k == 8u) * n` per v6 `stations.wgsl:31` so moss pads never self-shadow!):
       - Evaluates 4-tap sun visibility (sampling `SunShadow` or analytical+coarse march), **exact geometric lantern ray occlusion** against the 4 corner posts + sill + roof eaves (eliminating v7's analytic shadow leak!), and 12-dir L1 sky seed.
   - **`pass rest_gather on load`** (`dispatch(s::rest_gather_cs, 1024)` @ `workgroup_size(64)`):
     - Traces **all 48 equal-area `sector_direction(k, f32(side))` rays** (`k = 0..23, side = 0..1`) through `Exitant` + analytical solid SDF refinement (`donor_sdf` near-field 2 cm steps for the first `1.5 m` so thin shrine posts, roof eaves, and boulder crevices occlude cleanly with zero `0.15 m` voxel leakage!).
     - Skips inward hemisphere (`dot(n, d) < 0.0`) on solid `Rest` vertices; traces **both hemispheres** on fern stem stations (for true front + rear leaf bounce!).
     - **Submerged Snell's window (`depth > 0.001`):** applies `exp(-hit_t * creek_extinction(depth, 0.55))`, refracts at the mean water surface (`refract(d, vec3f(0,-1,0), 1.333)` or TIR reflect), multiplies `(1.0 - sr_fresnel_water(|d.y|))`, and continues tracing air-side sky/canopy — bringing v6's authentic underwater blue-green Snell glow to submerged creek boulders and pebbles!
     - Accumulates `project_irradiance(&sh, d, L / 48.0)` and packs `field.sectors[k] = pack_radiance(0.5 * (L0 + L1))`.

3. **Zero-Leak Signed Barycentric Interpolation in `solid_vs` → `solid_fs` (`world_passes.wgsl`):**
   - Pass only **2 extra attributes** from `solid_vs` to `solid_fs`:
     - `@location(6) @interpolate(flat) tri_sites: vec3u` (the 3 `Rest` vertex indices of the triangle)
     - `@location(7) bary: vec2f` (`(1,0)`, `(0,1)`, `(0,0)` for `i%3 == 0,1,2`)
   - In `solid_fs`, reconstruct `w = vec3f(bary.x, bary.y, 1.0 - bary.x - bary.y)`, linearly blend all 9 **signed** `DiffuseSH` coefficients across `RestLight[tri_sites[0..2]]`, and call **`diffuse_irradiance(sh_interp, m.n_shaded)`** (clamping `max(vec3f(0), ...)` **only after interpolation** — zero ringing, zero thin-stone light leaks!).
   - **Directional Glossy Sector Lookup (`glossy_light()` from v6 `cache.wgsl:52-66`):**
     - Filter the interpolated 24 `sectors[k]` around `r = reflect(-v, nc)` using normalized cone kernel `mix(m8*m8, m2, rough*rough)` (`m = max(0, dot(r, sector_dir(k)))`) to drive **wet boulder water-film reflections** (`ior = 1.333`), **moss sheen indirect bounce**, and **granite specular IBL** (replacing flat `NS_SKY_COL * gi.opening`!).
   - **Fallback:** Keep `Bounce`/`Opening` (`cg_sample`) solely for distant airborne tree-crown leaves (`CEDAR`/`REDWOOD` instances) where `RestLight` has no per-leaf vertices; hero ferns (`SWORD`) read their 4 interpolated stem stations in `RestLight[61440 + 4*frond_id + j]`.

---

### 3.4 Creek Water: Eliminate Swirls/Speckle, Fix `ri_caustic` Hard `0.0` Cusps & Milky `transmit()` Floor (`0.049 → 0.017`)

**Exact Wave 2 changes:**

1. **Dispersive, Band-Limited Creek Ripples — Zero Fingerprint Swirls (`water_and_finish.wgsl:40-41, 62-68, 86, 176-184`):**
   - Replace `wave_cs` lines `40-41, 62-68`:
     ```wgsl
     // Lower eddy frequency (3.0 m^-1 = 7 texels/lobe, zero Nyquist aliasing!) and remove curl self-warp:
     let curl = cw_value_noise2(stream * vec2f(1.9, 1.05)) - 0.5;
     let eddy = cw_value_noise2(stream * vec2f(3.0, 1.7) + vec2f(0.0, -0.28 * t)) - 0.5;
     ...
     let base_warp = 0.30 * curl + 0.16 * eddy; // 5x gentler than 1.65*curl + 0.56*eddy!
     var h = wake + 0.011 * chute * eddy;
     for (var i = 0; i < 6; i++) {
         let a = 2.39996 * f32(i) + 0.57;
         let k = 4.2 * exp2(0.49 * f32(i)); // max k = 22.9 rad/m (well below 0.10m mesh Nyquist 31.4!)
         // Independent per-octave phase drift prevents shared S-swirl vortices:
         let oct_warp = base_warp * cos(1.7 * f32(i) + 0.8) + 0.12 * sin(2.3 * stream.x + 1.9 * f32(i));
         let phase = k * dot(stream, vec2f(cos(a), sin(a))) + oct_warp
                   - t * sqrt(k * (CW_G + CW_TENSION_OVER_RHO * k * k));
         let amp = (0.011 + 0.012 * cover) * select(1.0, 0.55, i == 5);
         h += amp * sin(phase) / k;
     }
     ```
   - In `water_fs` (before line `180`): smoothly bound steep wake gradients so grazing wave facets never fold black:
     ```wgsl
     let w_grad = w.grad / (1.0 + 1.4 * length(w.grad));
     ```

2. **Fix `ri_caustic` Hard `0.0` Black Cusps (`stdlib/materials/river_interface.wgsl:165, 178, 191, 206`):**
   - `ri_caustic()` returns a **focusing gain** (`1.0` = neutral flat-surface sunlight, `> 1.0` = bright caustic filament, `< 1.0` = defocused trough). Returning `0.0` on solver non-convergence punches pitch-black craters into sunlit creek boulders!
   - Exact 4-line fix in [`stdlib/materials/river_interface.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/river_interface.wgsl#L161-L207):
     - **Line 165:**
       ```wgsl
       if (l.y <= 0.0) { return 0.0; }
       if (bed.valid == 0.0 || bed.h <= bed_p.y) { return 1.0; }
       ```
     - **Line 178 (Newton overshoot / steep ripple cusp):**
       ```wgsl
       if (w.valid == 0.0 || h <= 0.0 || c <= 0.0 || t.y >= -1e-4) { return 1.0; }
       ```
     - **Line 191 (grazing bed normal — smooth transition, never binary black cut!):**
       ```wgsl
       let face = smoothstep(-0.02, 0.08, -dot(n_bed, t));
       let s2 = 0.013 + 0.0096 * h * h;
       let k = min(4.0, sqrt((1.0 + s2) / (det * det + s2)));
       let eps = max(0.006, 0.5 * foot_m);
       let trust = (1.0 - smoothstep(eps, 3.0 * eps, length(residual))) * smoothstep(0.0, 0.12, det) * face;
       return mix(1.0, k, trust * (1.0 - smoothstep(0.015, 0.05, foot_m)));
       ```
     - **Line 206 (loop exit fallback):** `return 1.0;` (instead of `return 0.0;`).

3. **Fix Milky `transmit()` Scatter Floor (`0.049 → 0.017`) (`scenes/north_shore_v7/water_and_finish.wgsl:97, 139`):**
   - **Line 139 (in-scattering asymptotic floor):**
     ```wgsl
     // Drop milky turquoise scatter floor (G: 0.049 -> 0.017) for clear dark PNW creek water:
     let scatter_floor = vec3f(0.004, 0.017, 0.013) * (0.60 + 0.40 * gi_opening);
     return mix(scatter_floor, sample_path.rgb, tr);
     ```
     (Pass `gi.opening` into `transmit(...)` — 1 extra `f32` argument — so shaded canyon pools drop to authentic dark slate-emerald while sunlit riffles retain subtle clear-water scatter!)
   - **Line 97 (unmatched reprojection miss fallback):**
     ```wgsl
     let color = select(vec3f(0.008, 0.017, 0.015), center.rgb, immersion > 0.0);
     ```
     Eliminates milky teal artifacts whenever steep refraction rays miss the screen-space opaque buffer.

4. **Soften SSR Hit/Miss Speckle + Shared Horizon Sky & Reflected Mist (`water_and_finish.wgsl:75-77, 195-196`):**
   - **Calmness-gated SSR blend (`line 195-196`):**
     ```wgsl
     let calm = 1.0 - smoothstep(0.07, 0.22, length(w_grad));
     let refl_rgb = mix(sky, hit.rgb, hit.a * calm * (0.90 - 0.27 * w.air));
     let canopy_floor = vec3f(0.024, 0.046, 0.041) + 0.42 * sky;
     ```
   - **Richer `ns_sky(r)` (from v6 `surfaces.wgsl:58-74`):** add distant forest horizon `vec3f(0.046, 0.089, 0.075)` at `r.y ∈ [-0.04, 0.14]`, upstream cool teal sky slot `vec3f(0.40, 0.66, 0.72)` along `-Z` creek bend, and soft overhead canopy-aperture brightening along `NS_SUN_DIR`.
   - **Apply `creek_air()` aerial mist to water reflections (`water_fs`):** attenuate `hit.rgb` by `air_refl.z` + `scatter_refl` using reflected hit distance so distant reflected trunks match direct-view aerial perspective.

---

## 4. Exact Buffer, Target & Capacity Contract (`north_shore_v7.loft`)

| Resource | Current v7 | Wave 2 Target | Delta Memory | Owner / Purpose |
|---|---|---|---|---|
| `target Rest` | `rgba32f 512x232` (59,392 verts) | `rgba32f 512x256` (65,536 verts) | `+0.75 MiB` | Upgraded `CHARTS[8]` (`96×28` pagoda roof + volutes) |
| `table Flora` (`FloraRow`, 32 B) | `126,792` verts (~4.06 MiB) | `196,608` verts (~6.00 MiB) | `+1.94 MiB` | Curved 216 q near / 108 q mid ferns + curved cedar sprays |
| `table PlantInst` (`PlantRow`, 48 B) | `10,500` rows (0.48 MiB) | `14,336` rows (0.66 MiB) | `+0.18 MiB` | 4,096 moss tufts + uphill slope ferns/salal/6 saplings |
| `table GraniteBank` + `GraniteStatus` | — | `174,762 × 20 B` + `48 B` | `+3.33 MiB` | `continuum_granite` (`finish = 0`, coastal boulders) |
| `table AjiBank` + `AjiStatus` | — | `174,762 × 20 B` + `48 B` | `+3.33 MiB` | `continuum_granite` (`finish = 1`, bush-hammered shrine) |
| `table RestDirect` (`64 B`) | — | `65,536` rows | `+4.00 MiB` | Immutable `on load` L1 + sun + exact lantern visibility seed |
| `table RestLight` (`256 B`) | — | `65,536` rows | `+16.00 MiB` | **48-dir L2 SH + 24 RGB9E5 glossy sectors** on all `Rest` + 4,096 stem stations |
| `target MossPigment` / `MossRelief` | inside `256²` `Pigment`/`Relief` | `rgba16f 512x512` (or upgraded `hp_moss`) | `+2.00 MiB` | Stock v6 `0.5 mm/texel` botanical `moss_bed` + `moss_canopy` |
| **Total Incremental VRAM** | — | — | **`+31.5 MiB`** | Well under 100 MiB (vs v6's 100.2 MiB GI table alone!) |

**Vertex draw count updates (`north_shore_v7.loft`):**
- `shadow_terrain` / `terrain_pass`: recompute exact total from upgraded `CHARTS[8] = (96, 28)` (`+11,760` tris → `+35,280` verts).
- `shadow_botany` / `botany_pass`: recompute exact total from upgraded `CEDAR`, `SWORD` (`108 q`), near ferns (`11 × 8 × 216 q`), uphill `bank_patch` (`+48` clumps), and `4,096` `TUFT` placements (`~3.45M` verts total; stays fast in `botany_pass`!).
- **Zero conflict with Neon-6:** `CHARTS[4..6]` (trees & nurse log) keep their exact `Rest` vertex ranges; `k == 4u, 5u, 6u` substrate branches and `organ == 14u` bark fibers are untouched by this spec.

---

## 5. Wave 2 Execution Order & Visual Acceptance Gates

### Recommended Sub-Lane Split (Parallel-Safe After ABI Lock)
1. **Lane A (Foliage & Stems):** `rooted_sprays.wgsl`, `planting.wgsl`, `leaf_vs`/`leaf_fs`/`leaf_shadow_fs` in `world_passes.wgsl`.
2. **Lane B (Continuum Granite & Sculpted Pagoda Aji Shrine):** `north_shore_v7.loft` (Granite/Aji Continuum schedules + `Rest` resize), `carving()` + `substrate(1,2,3,7,8,9)` + `ns_lantern_light()` in `world_passes.wgsl`.
3. **Lane C (Slope, Olive-Gold Moss Sheen, 48-Dir L2 SH GI & Creek Water):** `habitat_bake.wgsl`, `rest_gi.wgsl`, `river_interface.wgsl`, `water_and_finish.wgsl`, `solid_fs` GI + moss sheen wiring.

### Mandatory Per-Camera Visual & Quantitative Gates (Target `8.5+/10`)
1. **`cam0` (Hero Ravine Wide):**
   - Upper-right slope (`x = 4.5..7.5 m`) is **100% covered** in deep mottled humus, olive-gold moss, dappled shade, ferns/salal, and uphill saplings — **zero bare tan clay wall**.
   - Boulders show clear oblique granite joint fractures, dark runoff streaks, wet waterline gloss, and sunlit mica micro-glints.
   - Creek water is crystal-dark PNW slate-emerald (zero milky teal haze, zero black caustic craters, zero fingerprint swirls).
2. **`cam1` (Shrine & Moss Hero Close-Up):**
   - Lantern pedestal reads as **cool neutral bush-hammered Aji granite** (zero pink/mauve hue cast!), warm gold-amber glow localized to the firebox & upper sill lip, metallic bronze wick visible inside.
   - Lantern roof shows **true concave 4-hip pagoda geometry** with crisp 45° diagonal hip ribs, upturned `scroll_tip` corner volutes, fluted lotus finial, and **zero faceted quad diagonals**.
   - Moss cushions & 3D tufts glow with warm olive-gold Zeltner LTC velvet sheen on both boulders and shrine plinth/roof hips; foreground sword ferns display full-width curved serrated (`teeth = 0.31`) plumes with backlit Beer-Lambert venation.
3. **`cam2` (Creek & Canopy Canopy Corridor):**
   - **Zero diamond/kite foreground polygons** — overhead cedar & redwood boughs read as feathery curved conifer sprays framing the shot without near-clip intrusions.
   - **Zero dotted/broken thin stems** across left alder twigs, right salal/fern rachises, and hanging vines.
   - Foreground water around boulder 8 is smooth, dispersive, and speckle-free with continuous caustics and clear depth into the submerged cobbles.
4. **Engineering Gates:**
   - `0 LOC` modified in `crates/`.
   - Single-compile hygiene + `tools/gpu_lock.sh` render & FPS/p95 check on all 3 cameras (`cam=0`, `cam=1`, `cam=2`) + `anim=0.5` motion check (verifying live wind sway & water waves remain intact).
