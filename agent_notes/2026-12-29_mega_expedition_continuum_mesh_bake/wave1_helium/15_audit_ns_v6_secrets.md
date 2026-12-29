# Helium-15 — North Shore v6 (`study/shore-clearing`) Secret-Sauce Audit

**Scope:** Read-only code & note comparison of merged `scenes/north_shore_v6/` (plus `craft_bake.wgsl`, `cache.wgsl`, `bake_direct.wgsl`, `incident.wgsl`, `stations.wgsl`, `colonies.wgsl`, `cinema.wgsl`, `coverage.wgsl`, `impostor.wgsl`, `stdlib/lighting/directional_irradiance.wgsl`, `stdlib/botany/{cambered_leaves,forest_litter}.wgsl`) and `agent_notes/2026-12-28_north_shore_{clearing,light,rgb}.md` against `scenes/north_shore_v7/`.  
**Goal:** Capture every exact visual, geometric, material, and lighting technique where Stock v6 STILL beats `north_shore_v7`, so wave-2 merges every winning piece into `north_shore_v7` **without** regressing v7's real-time animation, dynamic wind/water, or `crates/` red lines.

---

## Executive Gap Matrix (v6 vs v7)

| Pillar | Stock v6 (`study/shore-clearing`) | Current `north_shore_v7` | Severity |
| --- | --- | --- | --- |
| **Moss Hue & Velvet** | Warm olive-chartreuse ramp (`(.201,.300,.052)` wet / `(.298,.285,.062)` dry) + golden-dry moisture modulation `(1.28,1.10,.60)` + **OpenPBR Zeltner LTC sheen** on shoots & moss cover | Cool pine ramp (max `(.122,.192,.034)` in `hp_moss`, `(.93,.88,.74)` tint); no LTC sheen on `solid_fs` moss | **Critical** |
| **Moss Micro-Structure** | `512×512 @ 0.5 mm/texel` **explicit botanical shoot mat** (`moss_bed()` in `craft_bake.wgsl`, 78% shoots / 22% `moss_canopy`) with curved leaf ribs & peat fracture slots | `256×256 @ 1.0 mm/texel` pure noise (`hp_moss()` in `habitat_bake.wgsl`); no shoot geometry or fracture slots | **Critical** |
| **Moss 3D Density** | `196,608` candidate rock tufts + `16,384` `BANK_MOSS` + `1,920` `FACE_MOSS` + `TIMBER` moss + lantern tufts (`i%32==0`, 47% scale); live draws 4,096 hero tufts + 4,096 bank pairs | `1,852` total tufts (`moss_pose`); explicitly skips lantern (`distance < .43`) | **High** |
| **Fern Silhouette & Area** | `cambered_leaf()` with **`teeth = 0.31` serrations**, twist roll, V-rib cupping; **36 pinnae × 12 quads** (offline 456 q; live **240 q** on 84 hero fronds), full pinna width `(.155+.052*rnd)` | Smooth `rs_grid` (no teeth!), **`NEAR_BLADE = 0.55`** compounded with narrower base `(.128+.054*rnd)` (**~0.45× blade area!**); mid fronds collapse to **2-quad flat folds** (36 q/frond) | **Critical** |
| **Fern Placement & Optics** | 12 fronds/clump, golden-angle + pedestal-reflection stacking, hanging ledge (`id==47`), upturned hero crozier (`id==49`), 4 crevice rhizomes, **14% spent brown fronds**; **mm-thickness Beer-Lambert `micro_thin_transmission`** + `eval_eon_diffuse` + wax coat | 7 fronds/clump near (1 spent, 26% dropped pinnae), 8 mid; flat constant `trans=.59 × (.73,1.,.52)` with no thickness path or EON diffuse | **High** |
| **Weathered Lantern Stone** | `128×12` rings, entasis posts, fluted lotus finial, continuous `0.012 m` 3D fracture chip displacement, **metallic bronze wick (`piece==7`)**, `512×512` `weathered_coastal_granite` + 23% `chiselled_aji_granite` (or CC0 `rock_pitted_mossy` scan), `168/m` mineral fabric, crustose lichen, underside polish `0.58`, wet film + **mica glints** + `op_coat_darkening`, real **3D moss on lantern**, ray-traced lamp shadow | `64`-sector rings (`12` on posts), `0.003–0.007 m` chip, **no bronze wick**, `256×256` `hp_karst()` noise, flat `.17–.24` tone clamp, no lichen, no mica glints, no `op_coat_darkening`, **0 moss tufts on lantern**, analytic post shadow approximation | **Critical** |
| **Colored Directional GI** | **328,377 exact vertex + 4-station sprig sites**, **48-dir L2 SH** (exact through deg 4, 144 B/site), immutable L1 direct seed, true `shade_material()` + **thin-leaf RGB bounce**, **24 RGB9E5 glossy sectors** for wet film/coat, signed barycentric interpolation before clamp, **submerged Snell's window + 2-way water absorption** | **`48×40×96` @ `0.30 m` voxel grid** (coarse `0.60 m`), **16 rays**, **L1 sky only** (no L2, no RGB bounce color from real materials — 3 hardcoded flat colors in `donor()`), no glossy sector array, `0.15 m` normal bias leaks across thin stone/leaves, no Snell's window | **Critical** |
| **Sky / Aperture / Air** | Single world-space canopy opening (`CROWN_HEIGHT=8.7`, `CLEARING_CENTER=(-3.32,-3.76)`, `CLEARING_RADIUS=(1.53,1.94)`) shared by sun, sky dome, mist shafts, & Cinema ellipse MIS; `creek_air` **also applied to water reflections**; upstream cool bend sky slot | Analytic distance `gap()` without shared canopy ellipse radiance; `ns_sky` is a plain gradient (no distant trees / overhead canopy storey / upstream cool sky slot) | **High** |

> **Keep v7's wins (do NOT regress):** dynamic `wave_cs` ripples + `fall_vs`/`fall_fs` aerated waterfall crests, real-time wind sway (`rs_bent`), dynamic `SunShadow` B-spline PCF, and GPU-budgeted live frame cost vs v6's 100.2 MiB static vertex-bake table.

---

## 1. Natural Olive Moss (Exact v6 Recipes)

### 1.1 Warm Olive-Gold Pigment Ramp (vs v7 Cool Pine Green)
- **3D moss colonies (`scenes/north_shore_v6/surfaces.wgsl:164-171`):**
  ```wgsl
  let dry = uv.x > .5;
  let tip = smoothstep(.44, .95, uv.y);
  let col = select(
      mix(vec3f(.014,.039,.007), vec3f(.201,.300,.052), tip),   // wet olive
      mix(vec3f(.039,.055,.009), vec3f(.298,.285,.062), tip),   // dry golden-olive
      dry
  );
  let moisture = grain3(p*6.3 + .81*grain3(p*15.));
  let hue = mix(vec3f(.58,.72,.70), vec3f(1.28,1.10,.60), smoothstep(.30,.69,moisture));
  (*finish).velvet = .28 + .38*tip;
  return surface_closure(n, col*hue*(.73+.42*rnd(organ)), .69, .29, .08, .43, .22);
  ```
  Why it looks alive: **R:G ratio rises to `0.67–1.05` at sunlit/dry tips** (olive & old-gold, never blue-green), modulated by low/mid-frequency moisture patches and `±21%` per-tuft variation.
- **Substrate moss cover (`surfaces.wgsl:280-284`):**
  ```wgsl
  let fresh = .69*grain3(p*4.8 + .53*broad) + .31*grain3(p*16.);
  let velvet = moss.color * mix(vec3f(.49,.75,.71), vec3f(1.09,1.04,.66), smoothstep(.31,.69,fresh)) * moss.sky;
  col = mix(col, velvet * select(.76, .93, lamp), cover);
  ```
  Compare v7 (`world_passes.wgsl:485-486`): `mix(vec3f(.52,.72,.68), vec3f(.93,.88,.74), ...)` over `hp_moss()` which tops out at `(.122,.192,.034)` (`habitat_bake.wgsl:164-166`). v7 is both **~2.5× darker** and **dramatically cooler/less golden** than v6!

### 1.2 Baked 0.5 mm Botanical Shoot Atlas (`scenes/north_shore_v6/craft_bake.wgsl:34-67, 108-112`)
- Tile 2 of v6's **512×512 @ 0.5 mm/texel** atlas (256 mm periodic) is **NOT noise** — it blends **78% `moss_bed()` + 22% `moss_canopy()`** (`stdlib/textures/moss_study.wgsl`):
  - `moss_bed()` evaluates a **3×3 Voronoi shoot field** (`9 mm` cells, `6.6 mm` arched rachis, `2.10 mm` curved overlapping leaf ribs, scale `0.80–1.27`).
  - Leaf pigment: `lamina = mix(vec3f(.119,.237,.019), vec3f(.293,.354,.057), hue)`, edge highlights `vec3f(.364,.435,.110)` at `61%` on curved tips.
  - **Coherent fracture slots** (`weakness = noised2(chart/28.+11.).x + .25*(noised2(chart/8.9-1.3).x-.5)`) carve **both** pigment (down to dark `humus()` peat `(.026,.015,.009)–(.244,.210,.151)`) **and** height (`1 - .90*slot`) simultaneously, giving real dark cushion seams.
  - `moss_canopy()` adds multi-scale cushion pillows (`77 mm` spacing), 3 generations of curved sprig shoots (`9.2 / 4.6 / 2.6 mm`), sporophyte seta capsules (`(.148,.057,.021)`), and subtle SSS (`(.30,.67,.125)`).
- **Merge action for v7:** Replace `hp_moss()` in `habitat_bake.wgsl` (or add a 512×512 page) with `moss_bed()` + `humus()` + `moss_canopy()` blend, keeping the periodic slope/2nd-moment variance filter (`hp_reduce`).

### 1.3 OpenPBR Zeltner LTC Velvet Sheen (`surfaces.wgsl:342-348`)
- Both 3D moss tufts (`velvet = .28 + .38*tip`) and rock/soil moss cover (`velvet = .31*cover`) pass through energy-conserving **Zeltner LTC sheen**:
  ```wgsl
  sheen.p.sheen_ltc = true; sheen.p.sheen_roughness = .54;
  sheen.sheen_scale = vec3f(.19,.18,.063) * finish.velvet * op_zeltner_albedo(sheen.v.z, .54);
  return (1. - sheen.sheen_scale) * surface_eval(s,v,l) + dot(s.n,l) * eval_sheen(sheen, basis*l);
  ```
- Note the olive-gold tint `(.19,.18,.063)` (blue channel is 1/3 of red/green!). That gives mossy boulders and cushions their unmistakable velvety sunlit rim without washing them into neon green.

### 1.4 Ecologically Structured Colony Boundary & Station Lift (`colonies.wgsl:1-31`, `stations.wgsl:26-33`)
- `stone_cover()` carves **water-washed sluice hollows** (`sluice`) out of steep rock faces and grows **downslope joint tongues** (`joint = grain3(p*vec3f(6.8,2.1,6.8)+1.4*f)`), avoiding uniform "airbrushed green cap" moss.
- `face_mat()` explicitly anchors two old-growth patches on the shrine boulder joints; **both** displaced substrate vertices, rooted moss rosettes, and shading share this exact function.
- `stations.wgsl:31`: lifts the light-bake station outward along `n` by `.014 * cover * select(1., .47, m==CARVED)` (midpoint of the 6–22 mm `open_air_moss_tuft` height) so omitted distant tufts never self-shadow their own proxy.
- **Note from `2026-12-28_north_shore_rgb.md`:** Even in v6, the live `moss/beard/turf` mask was still dark vs Cinema (`0.0269` vs `0.1082`) because live draws fewer shoots (`4,096` of `196,608` rock tufts + `4,096` of `16,384` bank tufts). When merging into v7, **increase live tuft count OR boost `solid_fs` moss diffuse/sheen albedo to match the canopy mean** of the full tuft mat!

---

## 2. Dense Natural Fern Shapes (Exact v6 Recipes)

### 2.1 Root Cause of v7 Spindly Ferns (Exact Area Math!)
Compare `scenes/north_shore_v6/prototypes.wgsl:29-42` + `stdlib/botany/cambered_leaves.wgsl` against `scenes/north_shore_v7/planting.wgsl:164-187` + `stdlib/botany/rooted_sprays.wgsl:139-165`:
1. **Compounded pinna narrowing (~0.45× area in v7!):**
   - v6 `blade()`: `len = (.148+.061*rnd)*(.86+.25*rnd)*spread`, `width = len*(.155+.052*rnd)`. **No shrink multiplier.**
   - v7 `rs_sword()`: `l = len*(.128+.054*rnd)*(.86+.25*rnd)*spread`, `width = l*(.13+.043*rnd)` — **already narrower & shorter** — AND `planting.wgsl:77,185` multiplies **every near pinna by `NEAR_BLADE = 0.55`** (`pt.p = base + 0.55*(pt.p-base)`), and mid pinnae by `1.44 * 0.55 = 0.792` (`planting.wgsl:179`). Total near pinna blade area is roughly **`(0.55 × 0.85)² ≈ 0.22–0.45×` of v6**, leaving huge bare gaps along the rachis!
2. **Missing serrated teeth & natural camber (`cambered_leaves.wgsl:5-19`):**
   - v6 passes `teeth = 0.31` to `cambered_leaf()`:
     ```wgsl
     let rim = 1. - teeth*(.5 + .5*cos(25.13274*t))*abs(x);   // 4 serrated lobes per side!
     let span = width_m * pow(max(.00004, sin(PI*pow(t,.83))), .81);
     let ridge = .26*(1. - abs(x)) - .19*x*x;
     let q = root + length_m*(ax*t + vec3f(0,-droop*t*t,0))
           + span*(x*across*rim + crown*ridge + ax*(.11*x*x + .14*(1.-rim)));
     ```
     Plus **progressive blade twist** `roll = (rnd - .5)*1.40`, `phase = roll*(t - .20)` and **3D rachis roll wave** `roll = .28 + .56*sin(3.4*t + 6.*rnd)`.
   - v7 `rs_grid(..., organ=1u)` (`rooted_sprays.wgsl:93-112`) omits `rim`/`teeth` entirely (smooth paddle-like ovals).
3. **Tessellation density:**
   - v6 offline: **36 pinnae × (2 wings × 6 bands) + 24 rachis = 456 quads/frond**.
   - v6 live (`coverage.wgsl:17,46-54`): keeps **84 hero fronds at `FERN_LOD_QUADS = 240` quads** (24 rachis + 36 pinnae × 2 wings × 3 bands, preserving true serrated tip corners!). All other sprays/fronds use **40-view ray-traced 160×160 `SprayAtlas` impostors** (`impostor.wgsl`).
   - v7 mid/bank fronds (`rs_mid_frond`, `planting.wgsl:176`): collapse to **2-quad flat diamond folds** (`rs_fold`, only **36 quads/frond** total, 6.7× coarser than v6's 240 q).

### 2.2 Natural Growth, Placement & Spent Fronds (`scenes/north_shore_v6/geometry.wgsl:297-387`)
- **Cantilever age curve (`prototypes.wgsl:11-18`):** 8 discrete age prototypes integrating an elastic rod under gravity (`theta = 1.40 - .72*age`, `load = 1.7 + 4.*age`, 8 Euler steps). Mature fronds droop naturally **below** their rhizome.
- **Golden-angle whorls of 12 fronds** (`2.399963 rad` per frond) vs v7's 7 near / 8 mid.
- **Hero rock-hugging choreography:**
  - `id/12 == 3` (shrine boulder): fronds pointing into the pedestal **reflect sideways/outward** (`into*(1.10*outward + hand*sideways)`), stacking a lush cascade across the front ledge instead of clipping inside rock.
  - `id == 47`: dedicated front-ledge hanging rhizome seated directly via `crevice_support()` onto the rock triangle.
  - `id == 49`: upturned hero crozier clearing the shoulder and leaning across the dark stone face (`dir = (-.60,0,.80), span = .66`).
  - `id == 24`: creek-stone juvenile whose metric span is solved from its rooting triangle to free overhang tip `(-.023, 1.65, 2.69)`.
  - `5376+744..6144`: **4 crevice mini-rhizomes** fanned strictly within the air-facing half-space (`turn = 1.20*hand`).
  - **9 bank-edge repeat rhizomes** (`clump 5..13`) breaking up bare soil edges.
- **Spent fronds (`surfaces.wgsl:185-190`):** `(7u*organ+12u)%25u < 3u` (**12%**) turn warm rust-brown `vec3f(.181,.080,.024)` with reduced scatter (`0.33` vs `0.62`) and wax (`0.24` vs `0.39`).

### 2.3 Physical Thin-Leaf Tissue Optics (`surfaces.wgsl:192-204, 323-329, 349-354`)
- **True thickness-driven Beer-Lambert transmission:**
  ```wgsl
  let rib = max(mid, .72*side); // lateral veins fade smoothly with footprint `fp`!
  (*finish).tissue_mm = mix(.22+.08*tone, 1.0+.60*mid, rib);
  (*finish).absorption = vec3f(.125,.445,.040); // FERN / FAN (broadleaf: .23,.54,.062)
  (*finish).radius_mm = .71;
  (*finish).scatter = select(.62, .33, spent);
  let wax = select(.24, .39, !spent);
  s.through = .32 * scatter * pow(absorption, vec3f(tissue_mm / radius_mm));
  ```
  Direct sun/lantern rays call `micro_thin_transmission(tissue, s.n, v, l)` (true angle-dependent path through the blade!), and front hits blend **`eval_eon_diffuse(wo, wi, s.body, .31)`** + **`eval_multiscatter_ggx` wax coat (`0.39`)**.
- **Per-stem 4-station lighting (`incident.wgsl:7-13`, `stations.wgsl:4-11`):** storing the attachment coordinate along the stem (`local.x`) and interpolating 4 stations cut fern visibility error from **40.88% → 10.91%** (`2026-12-28_north_shore_light.md`).
- **Merge action for v7:** Remove/raise `NEAR_BLADE = 0.55` to `1.0`, switch `rs_sword` near/mid pinnae to `cambered_leaf` with `teeth = 0.31` & full `0.155–0.207` width, bump whorls to 10–12 fronds with shrine-pedestal reflection, add `micro_thin_transmission` + `eval_eon_diffuse` + wax coat, and give ferns a stem-local light lookup (at least base + mid + tip samples!).

---

## 3. Weathered Lantern Stone (Exact v6 Recipes)

### 3.1 Masonry Silhouette, Entasis & Continuous 3D Fracture (`scenes/north_shore_v6/geometry.wgsl:64-93`)
- **Ring resolution:** `CHARTS[10] = (178304, 128, 12, 20)` — **128 radial × 12 longitudinal** per piece (vs v7's 64 sectors base/roof, 12 sectors posts).
- **Architectural details v7 lacks:**
  1. **Corner posts with curved entasis:** `taper = 1. + .11*pow(abs(2.*t-1.), 4.)`, subtle radial grain `+.004*(grain3(p*36.)-.5)`.
  2. **Rounded fillet joins** between consecutive profile segments (`piece!=0 && piece!=8 && t<.13`, `profile += .028*(prev-low+high-low)*pow(1.-t/.13, 2.)`).
  3. **Fluted lotus finial:** `fluted = smoothstep(1.34,1.43,profile.x); p += radial*.004*cos(10.*a+.42)*fluted`.
  4. **Continuous welded 3D chipping** (zero seam cracks across moulding creases):
     ```wgsl
     let fracture = grain3(p*18.3) + .39*grain3(p*56.7) - .695;
     return p + .012*fracture*radial + UP*(.012*fracture + .004*(grain3(p*93.)-.5))*max(.16, eaves);
     ```
     **2–4× stronger relief** than v7's `0.003–0.007 m` (`world_passes.wgsl:155`).
  5. **Real metallic bronze firebox wick/cup (`piece == 7`, `surfaces.wgsl:149`):** `BRONZE` closure with conductor `f0 = vec3f(.21,.098,.033)`, base `(.044,.028,.012)`, rough `0.37`, metallic `0.61`. v7 only darkens the top of `k==7` by `(.44,.215,.074)` (`world_passes.wgsl:447`).

### 3.2 Weathered Granite Atlas, CC0 Scan Hook, Lichen & Wet Film (`craft_bake.wgsl:69-106`, `surfaces.wgsl:250-309`)
- **Atlas tile 1 (`512×512`, `1.8 m` span = `3.5 mm/texel`):**
  - Procedural path: **`77% weathered_coastal_granite + 23% chiselled_aji_granite`** (preserving chisel marks + pitted coastal micro-relief).
  - Optional CC0 upgrade hook (`cc0_pack.wgsl`): `rock_pitted_mossy` regraded to neutral granite mean `0.215` linear (`desaturate to 24%`, tint `(.94,.985,1.03)`), `30 mm` real pitting height in chart units.
- **Shader weathering layers stacked on top of the stone atlas (`surfaces.wgsl:257-309`):**
  1. **Fine mineral fabric** (fades cleanly by `fp` to zero alias): `col *= 1. + .055*(grain3(p*168.) - .5)*(1. - smoothstep(.001,.006,fp))`.
  2. **Cool weathered stone glaze** (`0.22` weight on lantern vs `0.06` boulders): `mix(col, vec3f(.224,.219,.197)*(.80+.30*broad), .22)`.
  3. **Crustose lichen flecks:** `smoothstep(.64,.79, grain3(p*26.) + .10*(broad-.5))` → `vec3f(.251,.268,.204)` at `25%`.
  4. **Underside dark polish on lantern eaves/soffits:** `polish = select(1., .58, lamp && n0.y < -.35)`.
  5. **Rooted lantern moss tufts (`geometry.wgsl:404-408`):** `i%32u == 0u` places 47%-scale `open_air_moss_tuft` colonies directly onto pieces `{1,2,3,5,9,10,11,12,13}` (plus `stone_cover(lamp=true)` damp mask `.69*damp*smoothstep(.669,.763, .30*max(0.,n.y) + .79*f + .17*(grain3(p*26.)-.5))`).
  6. **Wet boulder water film + mica glints + coat darkening:** `openpbr` `op_coat_darkening(coat, DfgLut, nv)` (`ior = 1.333`), smoother coat normal (`0.08 * grad`), and micro-glints `glint_eval(GlintParams(.36, 19., .09, vec3f(.12)), wo, wi, mica_uv, fp)`.
  7. **Single-step relief parallax** in `chart_map()` (`surfaces.wgsl:119-121`), faded out smoothly between `3 mm` and `15 mm` ray footprint.
- **Exact lantern visibility (`bake_direct.wgsl:14-18`) vs v7 analytic leak:** v6 traces a real occlusion ray to `firelight()` (bias `0.082 m` inside firebox) with clean inverse-square falloff `vec3f(.376,.143,.025)/max(.009, rr)`. Replace v7's approximate post cylinders + sill rim hack (`world_passes.wgsl:347-370`) with baked occlusion (or shadow map cube/spot)!

---

## 4. Colored Directional Irradiance (Exact v6 Recipes)

### 4.1 48-Direction L2 Spherical Harmonics + 24 RGB9E5 Specular Sectors
- **Quadrature (`stdlib/lighting/directional_irradiance.wgsl:1-52`):**
  - 24 equal-area sectors × symmetric pair = **48 directions**: signed permutations of `(.860376165, b, .659897731 - b)` with `b ∈ {.474897731, .185}`. Zero odd moments, `E[x²]=1/3`, `E[x⁴]=1/5`, `E[x²y²]=1/15` → **integrates all 9 real L2 SH basis products exactly through degree 4** (Lambertian gains `1`, `2/3`, `1/4`).
  - Polynomial kernel: `1 + 2t + 1.875*(t² - 1/3)` where `t = dot(n, w)`.
  - **Signed interpolation before clamping:** `diffuse_irradiance()` applies `max(vec3f(0), ...)` **only after** barycentric interpolation across the receiving triangle corners (`incident.wgsl:26-29`), eliminating ringing artifacts and light leaks across thin surfaces.
- **Two-pass immutable bake (`bake_direct.wgsl` → `bake_light.wgsl`):**
  1. `DirectLight` (64 B/site, **immutable** during gather so workgroup order can never bias bounce color!): 4 sun-disk rays + 1 lantern ray + 12-sector L1 sky seed for donors.
  2. `ForestLight` (256 B/site: 144 B `DiffuseSH` + 16 B sources/ready/depth + 96 B `array<u32,24>` RGB9E5 sectors). Traces up to 48 rays against the real BVH (`trace_forest`), **skipping inward hemisphere on solids** and **sampling both sides on plant stem stations**.
  3. **True colored bounce (`bake_light.wgsl:10-31`):** evaluates donor's real `shade_material(h.id, h.material, ..., fp=max(.003,.28*h.t))` and returns `(1.-s.coat)*(s.body*front + s.through*back)` — capturing warm cedar bounce, lush **olive-green leaf transmission bounce**, and dark slate occlusion!
  4. **Directional glossy reflection (`cache.wgsl:52-66`):** `glossy_light()` filters the 24 RGB9E5 sectors around `reflect(-v, n)` with `kernel = mix(m8*m8, m2, width*width)` (normalized!), driving both waxy coat and wet-stone `ior=1.333` film reflections.
  5. **Submerged Snell's window (`bake_light.wgsl:44-66`):** rays leaving submerged stations (`depth > .001`) apply `creek_transmittance(h.t)`, refract at `WATER` (`η=1.333`, or TIR), multiply `(1 - water_fresnel)`, and apply air-side water absorption on return.
- **Verified quantitative gains (`agent_notes/2026-12-28_north_shore_rgb.md`):**
  - **8×8 block MAE vs 128-spp Cinema:** Creek `0.03210 → 0.01980` (**−38.3%**); Orbit `0.02903 → 0.01619` (**−44.2%**). Gains in `3,009/3,600` (creek) and `3,057/3,600` (orbit) blocks.
  - Per-material pixel error drops: **lantern −39%, stone −22%, timber −14%, fern −13%**.
  - Pure colored bounce contribution (isolated control): mean linear RGB **`(+0.00371, +0.00548, +0.00133)`** (unmistakably warm green-olive forest fill!).
  - Wet-stone mirror directionality: rotating reflection by 18° changes luminance `>0.001` at **`2,826 / 3,109`** points.
  - Analytic GPU unit test residual: **`4.77 × 10⁻⁷`** (`tests/directional_irradiance.sh`).
- **Why v7's `canopy_bake.wgsl` falls far short:** `0.30 m` voxels (`0.60 m` coarse!) + `0.15 m` normal bias smear/leak light across the lantern roof, thin ferns, and crevices; 16 rays are L1-only with **no L2 lobe**, **no glossy sectors**, **3 hardcoded flat colors** in `donor()` (`earth (.096,.071,.049)`, `stone (.17,.159,.141)`, `wood (.096,.052,.028)`), zero leaf transmission bounce, zero lantern GI, and zero underwater Snell refraction.
- **Practical merge path for v7 (budget-conscious!):**
  - Reuse `stdlib/lighting/directional_irradiance.wgsl` **directly** (already in `stdlib/`!).
  - Replace v7's `canopy_bake` **at minimum** on hero surfaces (terrain bed, boulders, lantern, boles, hero ferns) with per-vertex **or** higher-res cascade-probe **L2 SH + 8–24 RGB9E5 glossy sectors**, seeded from v7's real albedo & leaf transmission (not hardcoded flat colors!).
  - Add the 2-way underwater absorption + Snell window correction to submerged bed lighting.
  - **Budget note:** v6's full vertex table is `100.2 MiB` (328,377 × 256 B + 64 B) with up to 21.3M initial rays and requires reload on geometry edits. Using **L2 SH (144 B) + 12 or 24 RGB9E5 sectors (48–96 B)** only on v7's `58,856` `Rest` sites (plus `~4,000` fern stem stations) shrinks v7's exact vertex-bake footprint to **~12–16 MiB** — **6× smaller than v6** while keeping **100% of the visual magic!**

---

## 5. Additional High-Leverage v6 Secrets Worth Porting

1. **Shared single-aperture clearing (`surfaces.wgsl:34-92`):** `CROWN_HEIGHT=8.7`, `CLEARING_CENTER=(-3.32,-3.76)`, `CLEARING_RADIUS=(1.53,1.94)` with torn bank notch & hanging rim lace (`fb(q*1.37)`, `fb(q*2.41)`). Sun, sky dome (`crown_gap(q)*vec3f(2.72,2.94,3.03)`), warm mist shafts (`(.63,.48,.25)`), AND Cinema's 50/50 ellipse-area importance sampler (`cinema.wgsl:11-28`, **−52.35% RMS noise at equal 32 spp!**) all share the exact same world-space hole.
2. **Distant-forest horizon & upstream cool water sky slot (`surfaces.wgsl:58-74`):** grazing misses fade to distant trees `(.046,.089,.075)`, overhead rays filter through a second canopy storey (`fb(8.6*d.xz/...)`), and upstream water reflects a cooler teal slot `(.40,.66,.72)`.
3. **Mist on water reflections (`cache.wgsl:97-109`):** `reflected_hit()` applies `creek_air()` up to the first reflected hit (never through the bed!), matching the direct camera ray's aerial perspective.
4. **Dual-moment periodic atlas filtering + relief parallax (`surfaces.wgsl:99-125`):** stores `(slope.xy, second_moment, height)` and blends moments with identical coverage weights so `width4 = g.z - .5*dot(g.xy,g.xy)` is guaranteed non-negative and roughness stays energy-conserving.
5. **Creek red-first Beer-Lambert + constant-source in-scattering (`surfaces.wgsl:30-35`, `bake_bed.wgsl`):** `exp(-d*vec3f(1.08,.48,.59))` + `(.019,.111,.079)*(1-tr)` applied to both incoming sun and camera ray, plus lit foam in both renderers and upward bed fallback (0 black shoreline pixels out of 41,376).
6. **40-view ray-traced `SprayAtlas` impostors (`impostor.wgsl`, `coverage.wgsl:133-150`):** 8 az × 5 el orthogonal projections packing octahedral normal, blade UV, material ID, and stem light station `local.x` with subpixel-coverage reconstruction.
7. **Micro-litter & cedar bark relief (`prototypes.wgsl`, `geometry.wgsl:447-513`):** 3-leaflet wood sorrel (`Oxalis`), shed cedar fans, fallen needles/twigs, peeling bark ribbons, gas bubbles (`BUBBLES`), and sculpted cedar fissure cavity coloring (cinnamon inner bark `(.065,.030,.016)–(.123,.061,.031)` vs weathered silver outer ridges `(.255,.194,.147)`).
8. **Avoid v6's known bug:** `2026-12-28_north_shore_clearing.md` notes a Sobol block-scrambling fix across 256-sample blocks; keep v6's scrambled Sobol if running any v7 offline Cinema print.

---

## Priority Merge Checklist for `north_shore_v7`

1. **P0 — Fern blade width & serration:** Delete/raise `NEAR_BLADE = 0.55` → `1.0`, port `cambered_leaf()` (`teeth = 0.31`, twist roll, `0.155–0.207` width) + 10–12 fronds/clump + shrine-pedestal reflection + spent brown fronds + `micro_thin_transmission` / `eval_eon_diffuse` / wax coat.
2. **P0 — Natural olive moss:** Port `craft_bake.wgsl`'s `moss_bed()` + `humus()` + `moss_canopy()` (512×512 @ 0.5 mm), warm olive/old-gold moisture ramp `(1.28,1.10,.60)`, **Zeltner LTC sheen** `(.19,.18,.063)`, `stone_cover()` sluice/joint mask, and add 3D tufts back onto the lantern + raise live moss tuft density.
3. **P0 — Weathered lantern stone:** Port `stone_point()` 128-radial entasis posts + fluted finial + `0.012 m` continuous 3D fracture, metallic `BRONZE` wick cup, `weathered_coastal_granite` + 23% `chiselled_aji_granite` (with optional CC0 scan hook), `168/m` mineral fabric, lichen flecks, underside polish `0.58`, wet-film mica glints + `op_coat_darkening`.
4. **P0 — Colored directional irradiance:** Import `stdlib/lighting/directional_irradiance.wgsl` into v7, replace coarse `0.30 m` L1 voxel GI with per-vertex **48-dir L2 SH + 24 RGB9E5 glossy sectors** on v7's `58,856` `Rest` vertices + fern stem stations (~12–16 MiB total!), seeded by real albedo + leaf transmission + ray-traced lantern occlusion + underwater Snell refraction.
5. **P1 — Shared canopy aperture, horizon sky & reflected mist:** Unify `clearing()` across sun/sky/mist/Cinema MIS, add distant-tree horizon & cool upstream bend slot to `ns_sky()`, and apply `creek_air()` to water reflections.
