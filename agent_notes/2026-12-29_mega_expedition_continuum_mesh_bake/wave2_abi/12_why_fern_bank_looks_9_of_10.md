# 12 — Why `fern_bank` Looks 9/10: Surgical Visual DNA Extraction & Transfer Guide

**Author:** Neon-14 (`fern_bank` 9/10 Visual DNA Extractor)  
**Date:** 2026-12-29  
**Mode:** Read-only on code (`0 LOC` touched in `crates/`, `stdlib/`, or `scenes/`).  
**Visual Evidence Audited:**
- [`fern_bank_cam0.png`](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/rtx_baseline/fern_bank_cam0.png) (**8.8–9.0/10** — photographic AAA reference in pure Loft, `0 LOC` in `crates/`)
- [`ravine_cam0.png`](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/rtx_baseline/ravine_cam0.png) (**6.5/10** — same canyon concept, 2.5 points softer/flatter/more plastic)
- [`ns_v7_cam0.png`](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/rtx_baseline/ns_v7_cam0.png) (**7.6/10** — strong composition & lantern, held back by coarse bark/granite, cool flat moss, ACES green/highlight skew, and milky creek floor)

**Companion Specs Aligned With:**
- [`02_ravine_85_rescue_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/02_ravine_85_rescue_spec.md) (Neon-7 Ravine Rescue Spec)
- [`03_north_shore_85_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/03_north_shore_85_spec.md) (Neon-8 North Shore v7 Upgrade Spec)
- [`06_pixel_target_gap_table.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/06_pixel_target_gap_table.md) (Helium-33 Quantitative Gap Forensics)
- [`11_fern_bank_6buf_patch.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/11_fern_bank_6buf_patch.md) (Helium-36 VRAM & Buffer Profile)

---

## 0. Side-by-Side Visual Forensics Summary

Direct visual inspection of the three RTX 4080 Super baseline plates reveals **why** `fern_bank_cam0.png` immediately reads as a film still while `ravine_cam0.png` reads as a mid-2010s game engine and `ns_v7_cam0.png` sits halfway between:

| Visual Axis | `fern_bank_cam0.png` (**8.9/10**) | `ravine_cam0.png` (**6.5/10**) | `ns_v7_cam0.png` (**7.6/10**) |
|---|---|---|---|
| **Foreground Micro-Scale** | True 3D multi-scale bryophyte fuzz (`4–37 mm` shoots + rosettes + fibres) catching golden sidelight & deep crevice AO; delicate rose-pink orchids & hanging vines break up green mass | Chunky solid-green `taro`/`nest` triangles (`0.3–0.7 m`), smooth plastic shading, blurry 256² `hp_moss` blobs, cool blue-green tint on left wall | Sparse foreground twigs + flat green `hp_moss` paint over smooth faceted granite boulders; no 3D moss fuzz on foreground boulders or lantern roof |
| **Rock & Overhangs** | Stratified horizontal karst beds (`split_bed` + 144 overhanging `small_shelf` ledges) + 9-step ray-marched `karst_crust` pores + dual-scale `87 mm / 276 mm` crevice AO | Smooth sinusoidal `wall()`/`stratum()` slopes, blurry `256²` `hp_karst`, zero physical overhanging shelves, zero crevice AO | Smooth `0.34` flat-faceted boulders, `256²` `hp_karst` noise, no horizontal joints/runoff/mica |
| **Canopy Light & Mist** | Luminous golden-cream canopy gap mist (`moist_air`, `g = 0.53`) with shadow-tested god-rays, chlorophyll-tinted leaf-transmitted sunlight (`LeafTint`), and warm ochre sandbar bounce (`from_bar`) | Dark sealed mono-green ceiling (`SUN.z = +0.44` behind camera, `rear_height = 18 m`), unshadowed cool-cyan haze (`(.84,.95,.92)`), GI crushed by `/(2.12 + max)` | Nice hazy mist upstream, but cool cyan scatter (`(.59,.78,1.04)`) and no sunlit canopy-gap shafts or indirect crevice AO |
| **Sandbar & Creek Bed** | Warm cream-ochre sunlit sandbar with 5-octave faceted quartz/basalt gravel (`1.23–124 mm`) + exact analytical `sphere_occlusion` grounding every river cobble | Dim smooth tan ramp with faint `ri_pebble3d`, pebbles look pasted on without crisp contact shadows, sandbar sits in shadow | Milky green-grey water (`transmit()` scatter floor `0.049`) + soft blurry submerged pebbles |
| **Waterfall & Pool** | Silky 3D volumetric ray-marched ballistic curtain (`plunge_density` + 3-tap `spray_light`), mirrored *with* mist in planar reflection; crystal emerald water column with caustic shafts | Flat opaque-looking white alpha-mesh (`fall_vs`/`fall_fs`), harsh bright-white reflection band, SSR smears near horizon | Live riffle ripples & foam crests (strong), but milky `0.049` scatter floor hides creek-bed crispness |
| **Film & Color Science** | **AgX (`agx_display`)**: creamy desaturated sunlit highlights, rich natural olive-amber greens, velvety deep shadows with zero neon clipping | **Narkowicz ACES (`1.08×`)**: radioactive neon-emerald foliage (`13.4%` emerald), crushed blacks (`15.1%` in `cam2`), harsh mid-contrast | **Narkowicz ACES (`1.42×`)**: oversaturated grass-green moss highlights, slightly warm-clipped lantern & bark |

---

## 1. The Exact 6 Shaders / Math Choices Behind `fern_bank`'s +2.5-Point Photorealism Jump

Every one of these six mechanisms lives in `scenes/fern_bank/*.wgsl` and `stdlib/**/*.wgsl` (`0 LOC` in `crates/`).

### Choice 1 — Multi-Scale 3D Foreground Bryophyte Carpet + High-Value Warm Botanical Accents
**Files:** [`grow.wgsl:52-63, 141-155, 526-566`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L52-L63), [`banks.wgsl:112-186, 232-254`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/banks.wgsl#L112-L186), [`stdlib/botany/understory.wgsl:175-303, 376-412`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl#L175-L303), [`stdlib/botany/stream_orchid.wgsl:1-334`](file:///Users/nicholasbardy/git/loft/stdlib/botany/stream_orchid.wgsl#L1-L334), [`surface.wgsl:317-339`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L317-L339)

`fern_bank` never treats moss as a single flat texture layer. It stacks **four physically coupled spatial scales** sharing one triangle-interpolated habitat scalar `H = karst_habitat(...)` so silhouettes break up into millions of light-catching tips:
1. **Macro Cushion Silhouette Displacement** (`grow.wgsl:56-62`): `living_rock()` physically inflates rock vertices outward along `v.n` by `pad * (0.012 + crest * (1. + mat.value))` (`crest = 0.039 m` on hero boulder `id == 1`) and bends the macro normal by `-crest * pad * mat.grad`.
2. **Foreground Star-Moss Rosettes** (`banks.wgsl:112-125`, `understory.wgsl:376-412`): `3,840` hero-boulder `star_moss_vertex` tufts (`192 v` each, `6.3–17.3 mm` tall, 6 folded costa leaves emerging from two stem rings) concentrated on the visible foreground crown (`uv ∈ [0.683..1.0, 0.115..0.591]`).
3. **3-Habit Bryophyte Gametophytes + Fruiting Sporophytes** (`grow.wgsl:141-155`, `understory.wgsl:175-303`): `1,536` `NEAR_MOSS` tufts (`252 v` each, `12–36 mm` tall) split by `type_roll` into `77%` upright rosettes (`us_rosette`), `19.2%` creeping feather shoots (`us_feather`), and `3.8%` amber-capped fruiting capsules (`us_capsule`) — giving subtle bronze-amber highlights inside the green velvet.
4. **Grazing-Angle Micro-Fibre Pile** (`grow.wgsl:526-566`, `banks.wgsl:141-186, 232-254`): `21,504` `fibres` (`18 v`, `4–15 mm` 3-phyllid diamonds) + `92,160` `wall_tip` shoots (`12 v`, `11–37 mm` paired curved blades) carpeting ledges, bridge, and boulders.

**Crucial Shading Math** (`surface.wgsl:317-339`): Every moss blade (`kind == 2u`) computes **tip-to-base self-occlusion** and an **olive-to-warm-amber senescence ramp**:
```wgsl
let opening = smoothstep(.041, .984, uv.y);
let occlusion = mix(.261, 1., opening) * (.746 + .254 * tone);   // dark velvety roots, glowing tips
let shift = mix(vec3f(.713,.51,.31), vec3f(1.06,.855,.48), tone); // kills neon green
let warm = mix(vec3f(.062,.028,.008), vec3f(.196,.109,.024), opening);
let green = mix(base.albedo * shift * lift, warm, .74 * ripe) * (1. + fleck);
// Plus wet tip sheen: coat = .191 * opening, transmission = base.transmission * (.371 + .612 * opening)
```
**Focal Color Breakup:** `24` `stream_orchid_vertex` clumps (`banks.wgsl:88-111`, `stream_orchid.wgsl:267-334`) place tiny rose-pink (`(.569,.132,.249) → (.741,.462,.533)`) and gold-freckled blossoms on the foreground moss ledge and upper-left karst crevices, flanked by `maidenhair_vertex` (hair-thin black stalks `(.018,.012,.008)` + lacy fan pinnae) and `fine_trailer` vines (`grow.wgsl:465-490`, 20-span `2–5 mm` stems with `4–11 cm` folded leaves).

**Why `ravine_cam0.png` loses here:** `ravine_botany.wgsl:188-204` uses flat-tinted `rs_taro`/`rs_nest` triangles multiplied by cool-blue `vec3f(.52,.79,1.39)`, and `ravine_common.wgsl:20` tints moss toward blue-cyan (`vec3f(.40,.72,1.62)`), with zero millimeter-scale fibre fuzz and invisible tiny blooms.

---

### Choice 2 — Stratified Karst Overhang Geometry + Ray-Marched Micro-Relief + Dual-Scale Indirect-Only Crevice AO
**Files:** [`cliffs.wgsl:4-121`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/cliffs.wgsl#L4-L121), [`banks.wgsl:31-78`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/banks.wgsl#L31-L78), [`stdlib/materials/karst.wgsl:126-355`](file:///Users/nicholasbardy/git/loft/stdlib/materials/karst.wgsl#L126-L355), [`surface.wgsl:97-153`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L97-L153), [`water.wgsl:76-111, 280-285`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl#L76-L111)

`fern_bank`'s cliff walls look like real wet limestone rather than displaced heightfields for three stacked reasons:
1. **True Geological Overhangs & Strata:** `split_bed()` (`cliffs.wgsl:4-17`) slices the entire canyon with a single tilted formation (`dip = dot(p, vec3f(.121, 1., -.168))`, 3 repeating bed joints per `2.445 m` cycle). `face_cut()` (`cliffs.wgsl:34-47`) carves asymmetric undercut `lips` + cross-cutting buttress `slot` faults + clamped horizontal `shelf` ledges. `cut_shoulder()` (`cliffs.wgsl:93-121`) applies a **determinant-1 volume-preserving shear** (`n → n - n.x * ∇h`) to foreground cliff shoulders (`id = 173, 174, 177`). Crucially, `banks.wgsl:56-78` spawns **144 explicit 3D `small_shelf` rock blocks** jutting out of the walls (`Ledges`), giving true physical overhangs whose undersides host maidenhair ferns, orchids, and hanging roots!
2. **9-Step Parallax Relief + Micro-Self-Shadowing + Toksvig Variance Folding:** `trace_relief()` (`surface.wgsl:97-153`) ray-marches `karst_crust()` (`karst.wgsl:126-156`, a stepped bedding + crosscut groove heightfield) along the view ray's tangent plane (9 steps + bracketed secant), casts a **4-step micro-shadow** (`dist = 3.9 mm .. 31 mm`) toward the sun, and samples a **4-tap 14 mm pore bowl AO**. `karst()` (`karst.wgsl:185-355`) evaluates 7 octaves of oblique BCC/quintic noise (up to `2863 m⁻¹` feldspar flour) and folds unresolved sub-pixel slope variance `lost` directly into GGX roughness (`km_rough: (α⁴ + 0.5*lost)^0.25`) — **100% shimmer-free micro-contrast at every distance**.
3. **Dual-Scale Indirect-Only Horizon Contact AO (`water.wgsl:76-111, 280-285`):**
   - Pass 1 (16 golden-angle taps, `87 mm` world radius): darkens tight moss/leaf/pebble contacts (`max |z - t| = 113 mm`, so a foreground trunk *never* halos a background leaf).
   - Pass 2 (16 taps, **`276 mm` world radius**): captures deep crevices between overhanging limestone plates (`1. - min(.88, max(near*1.33, middle*2.276/16.))`).
   - **Critical Trick (`water.wgsl:284`):** `rgb = max(vec3f(0.), rgb - (1. - ao) * surf.rgb);` — `Surface` stores **only indirect radiance** (`ambient = l.fill`), so crevice AO darkens ambient cavities deeply *without* smudging or graying out direct sunlit highlights!

**Why `ravine_cam0.png` loses here:** `ravine_gorge.wgsl:134-140` uses smooth sine waves (`wall()`/`stratum()`), reads blurry `256²` `hp_karst` texture pages (cutting `LapVar@960` sharpness by `-62.6%` to `-89.8%` per `06_pixel_target_gap_table.md`), has zero overhanging shelf meshes, and zero screen-space crevice AO.

---

### Choice 3 — Two-Layer Leaf-Transmitted Sunlight + 2-Bounce 48-Dir L2 SH GI + 6 Directional Apertures (Including Sandbar Bounce!)
**Files:** [`view.wgsl:106-160`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/view.wgsl#L106-L160), [`surface.wgsl:48-55, 456-565`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L48-L55), [`transport.wgsl:23-166`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/transport.wgsl#L23-L166), [`openings.wgsl:3-164`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/openings.wgsl#L3-L164)

Lighting in `fern_bank` has **four distinct physical channels** working in concert instead of one sun + flat ambient:
1. **Single-Leaf Transmitted Sunlight (`LeafTint` + `SecondZ`, `view.wgsl:106-123`):** `sun` writes the first sunlit leaf's Beer-Lambert `a.transmission` into `LeafTint`; `second_layer` writes the depth of the *second* surface behind it (`SecondZ`). When `sun_path()` tests a receiver between `SunDepth` and `SecondZ`, it passes warm yellow-green **transmitted sunlight** (`leaf_flux`) onto rocks, moss, and mist — turning flat shadow blocks into luminous dappled forest shade! Plus 8-tap blocker-search PCSS (`view.wgsl:135-150`) gives crisp near contact shadows and soft overhead canopy penumbrae.
2. **2-Bounce `80×48×80` Voxel Cone-Traced 48-Dir L2 SH GI (`transport.wgsl:23-166`):** Every triangle projects fixed-point area into `Footprints` (with tie-breaking by triangle ID for determinism); `inject` adds direct sun + leaf-transmitted sun + **volumetric waterfall `water_donor`** (`transport.wgsl:66-78`); `return_light` adds a second bounce including **leaf back-side transmission (`+0.42 * diffuse_irradiance(light, -a.n)`)**; `gather` integrates 48 cone directions through 4 mip levels (`ravine_merge_octant_12path`) into 9-band `DiffuseSH`, used for **both** diffuse and directionally-filtered glossy sky/foliage reflections (`glossy()`, `surface.wgsl:421-426`).
3. **6 Shadowed Area-Light Apertures (`openings.wgsl:3-164`):** Five canopy sky openings (`to_wall`, `to_bar`, `to_passage`, `to_crown`, `to_glade`) plus **Aperture #3 (`from_bar`)**: a `1.03 m`-radius area light sitting `38 mm` above the sunlit sandbar (`scale = 7.914`) that collects actual sunlit ochre radiance `mix((.217,.124,.057), (.407,.286,.148)) * (sun + sky)` and bounces it with soft PCSS shadows right up onto the mossy rock arch soffit and shaded east/west walls!

**Why `ravine_cam0.png` loses here:** `ravine_common.wgsl:3` places `SUN = (.32, .84, +.44)` *behind* the camera (zero backlit foliage glow!), `rear_height = 18.05 m` seals the rear sky gap (`top-C` is `-74.2%` too dark), `gorge_light()` divides bounce by `/(2.12 + max)` (erasing multi-scatter GI), and there is zero sandbar bounce light or leaf-transmitted shadow tint.

---

### Choice 4 — Warm Sunlit Sandbar + 5-Octave Analytic Faceted Gravel + Analytical Pebble Contact Occlusion
**Files:** [`stdlib/materials/stream_sand.wgsl:58-222`](file:///Users/nicholasbardy/git/loft/stdlib/materials/stream_sand.wgsl#L58-L222), [`surface.wgsl:158-179, 198-225, 236-240`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L158-L179), [`valley.wgsl:24-155`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/valley.wgsl#L24-L155)

Look at the bottom-right sandbar in `fern_bank_cam0.png`: it glows warm cream-gold with razor-sharp wet/dry grading and pebbles that feel physically embedded in damp sand:
1. **5-Octave Analytic Faceted Crystal Gravel (`stream_sand.wgsl:64-136, 189-207`):** Instead of blurry noise pebbles, `ss_gravel` layers 5 rotated grids at pitches **`1.23 mm, 4.4 mm, 14.8 mm, 42 mm, 124 mm`**, projecting each 6-sided tilted crystal (`ss_crystal`) into the pixel footprint and computing **exact clipped polygon coverage via Green's theorem (`ss_edge`)**! Each shard carries basalt, iron-stained chip, slate, or milky quartz albedo and exact second-moment slope energy folded into GGX roughness (`(r⁴ + 0.5*lost)^0.25`).
2. **Hydrological Swash & Iron-Stain Contour Ribbons (`stream_sand.wgsl:149-174`):** Analytically filtered Gaussian contour ribbons (`ss_ribbon`) trace retreating waterline gravel trains (`swash`), dark mineral lines (`iron`), and quiet-pool `silt` over warm dry ochre sand (`(.432,.219,.062) → (.703,.494,.221)`), darkening smoothly across the capillary `wet` fringe (`1. - wet * (.185 + .354 * air)`) with a thin water-film specular coat (`film_r = .172`).
3. **Exact Ellipsoid Contact Shadowing (`surface.wgsl:158-179`):** `sand_visibility()` loops over all 192 sorted river clasts (`Deposits[DEPOSITS..+192]`) and multiplies exact analytical `sphere_occlusion` caps onto both the sandbar (`a.cavity * shadow`) and neighboring cobbles — grounding every stone with clean, zero-noise contact shadows! Plus `bed_load` cobbles (`surface.wgsl:198-225`) get abraded quartz-fleck schist shading with wet dark toes and zero moss.

**Why `ravine_cam0.png` loses here:** Ravine's sandbar sits under a dark shadow, uses blurry `hp_sand` + shallow `ri_pebble3d`, and lacks `sphere_occlusion` between its 72 cobbles and the sandbar (`bot-R` `LapVar@960` is `-72.1%` lower than ref!).

---

### Choice 5 — Volumetric Ballistic Waterfall (`plunge`) + Golden Shadow-Mapped Canopy Mist (`moist_air`) + Refracted Emerald Water Column
**Files:** [`stdlib/domains/plunge.wgsl:115-342`](file:///Users/nicholasbardy/git/loft/stdlib/domains/plunge.wgsl#L115-L342), [`spray.wgsl:7-175`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl#L7-L175), [`pool.wgsl:1-51`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/pool.wgsl#L1-L51), [`shaft.wgsl:60-108`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/shaft.wgsl#L60-L108), [`swim.wgsl:85-120`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/swim.wgsl#L85-L120), [`water.wgsl:164-205`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl#L164-L205)

1. **Volumetric Silky Waterfall (`plunge.wgsl` + `spray.wgsl:7-62`):** `stream_in_air()` ray-marches a tight world-space AABB around the waterfall (`step_m = 0.031 m`, up to 128 steps). `plunge_density()` decomposes the fall into a ballistic parabolic `sheet` (front + rear overtaking filament threads convolved with pixel footprint `fp` so delicate silk threads widen & soften rather than aliasing), breakaway `spray` droplet packets (`pl_drops`), and `pl_rebound` splash wisps. `spray_light()` takes **3 directional optical-depth taps (`21, 56, 133 mm`)** along `UP + 0.43*sunlight()` so thick water ropes shade blue-grey inside (`(.137,.243,.336)`) while thin backlit tendrils glow warm white (`(1.121,1.097,1.06)`). At the pool surface, `plunge_foam()` adds downstream-sheared bubble lace and capillary-gravity ring waves (`pl_wave`).
2. **Golden Canopy Mist & Waterfall Plume (`moist_air`, `spray.wgsl:140-175`):** Marches `12–84` steps with **Henyey-Greenstein forward scatter (`g = 0.53`)** and **2-tap shadow-mapped `beam_transmission()`** (so canopy shafts actually carve warm sunlit rays through the canyon air!). Extinction sums four physical layers: ambient valley `humid` + wind-sheared waterfall `spray` + upper `gorge` haze + a backlit `upper * plume` cloud (`+0.031`) lit by `(.346 + .323*cloud) * key_rgb() * phase * visibility` and foliage-green `crown` sky bounce. Critically, `river_mirror()` (`spray.wgsl:136-137`) integrates **both `stream_in_air` and `moist_air` along the reflected ray** too!
3. **Crystal Refracted Emerald Pool (`pool.wgsl`, `shaft.wgsl`, `swim.wgsl:85-120`):** `river_bed()` ray-marches the bent refracted ray in world space against the `1152×2304` `Underwater` bed plate (`14` steps + `5` bisections, immune to foreground air occluders). `column_image()` integrates `water_column()` (`EXTINCTION = (1.43,.814,1.61)`, `DOWNWELLING = (.674,.352,.71)`) through `ColumnLight` caustic shafts (`ripple_focus` + `wet_shadow`), mixing jade water scatter with golden sediment fines near `bar_line(p.z)` and dividing submerged radiance by `WATER_IOR²` (`1.777`, exact Fresnel/etendue radiance conservation).

**Why `ravine_cam0.png` loses here:** `ravine_water_and_post.wgsl:173-194` draws a thin alpha-blended mesh strip (`fall_vs`/`fall_fs`, looks like a flat white ribbon), `mist_fs` (`226-248`) uses unshadowed analytic `shaft(p)` with cool cyan scatter `vec3f(.84,.95,.92)`, and `reflected()` uses SSR with a synthetic `veil()` overlay.

---

### Choice 6 — AgX Filmic Display Transform + Anisotropic Cuticle GGX & Beer-Lambert Leaf Optics
**Files:** [`film.wgsl:1-17`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/film.wgsl#L1-L17), [`stdlib/post/display.loft:11-24`](file:///Users/nicholasbardy/git/loft/stdlib/post/display.loft#L11-L24), [`stdlib/botany/cuticle.wgsl:1-276`](file:///Users/nicholasbardy/git/loft/stdlib/botany/cuticle.wgsl#L1-L276), [`stdlib/botany/understory.wgsl:342-347`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl#L342-L347), [`surface.wgsl:383-411, 515-528`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L383-L411)

1. **`agx_display` (`stdlib/post/display.loft:11-24`):**
   ```wgsl
   // 3x3 inset matrix rotates primaries inward before the 16.5-stop log2 shaper
   // and 6th-order sigmoid, then outset restores midtone chromaticity cleanly:
   let x = clamp((log2(max(inset * c, vec3f(1e-8))) + 12.47393) / 16.5, vec3f(0.), vec3f(1.));
   let y = (((((15.5*x - 40.14)*x + 31.96)*x - 6.868)*x + 0.4298)*x + 0.1191)*x - 0.00232;
   return clamp(pow(max(outset * y, vec3f(0.)), vec3f(2.2)), vec3f(0.), vec3f(1.));
   ```
   **Why this single 10-line function is worth ~0.6–0.8 points on its own:** Narkowicz ACES (`x*(2.51*x+.03)/(x*(2.43*x+.59)+.14)` in both `ravine_water_and_post.wgsl:279` and `water_and_finish.wgsl:320`) has a high-contrast toe that crushes shadows (`15.1%` black in `ravine cam2`) and rotates bright greens toward neon cyan-emerald while clipping warm sand/highlights harshly. **AgX** compresses `16.5` stops smoothly: bright sunlit sand, waterfall mist, and backlit foliage roll off to creamy warm-gold highlights while shadows retain deep, legible botanical texture.
2. **Physical Leaf Cuticle & Anisotropic Specular (`cuticle.wgsl` + `surface.wgsl:383-411, 515-528`):** Every leaf combines Beer-Lambert thickness transmission `0.52 * exp(-vec3f(7.7, 4.15, 11.8) * mm)` (thick veins block red/blue more strongly, glowing warm yellow-green when backlit), vascular `cu_areoles` pillowing, `cu_lesion` dry spots, pinned `cu_bead` dew droplets (`film` dielectric coat), and **anisotropic Trowbridge-Reitz GGX** (`aspect = 1.51` stretched across the vein axis `f.across`, plus separate air/water dual-lobe Fresnel energy conservation `energy = 1. - mix(f0, mix(.022, sheen, .72), m.film)`).

---

## 2. Exact 4 `fern_bank` Ingredients to Transplant into `scenes/north_shore_v7/`

Designed to plug cleanly alongside **Neon-6's Continuum Redwood Bark** (`k = 4, 5, 6`) and **Neon-8's Continuum Granite & Pagoda Shrine** (`03_north_shore_85_spec.md`), keeping `0 LOC` in `crates/` and preserving v7's interactive frame budget (`~60+ fps` on RTX 4080 Super):

| # | `fern_bank` Ingredient | Source Files | Exact Target in `scenes/north_shore_v7/` | Visual Impact | Cost |
|---|---|---|---|---|---|
| **NS-1** | **3-Layer 3D Bryophyte Moss Carpet + Tip-to-Base AO & Olive-Amber Ramp** | `stdlib/botany/understory.wgsl` (`star_moss_vertex`, `bryophyte_vertex`), `grow.wgsl:526-566` (`fibres`), `surface.wgsl:317-339` | `planting.wgsl:382-426` (`moss_pose`, `tuft`) + `world_passes.wgsl:505-516, 650-658` (`organ == 11u`) | Turns flat green painted boulders (`0, 1, 2, 3, 15`), fallen log, and shrine base into velvety 3D sunlit moss cushions with fuzzy silhouettes & warm olive-gold tips | `~3,500–4,096` instanced prototypes in `PlantInst` (`< 2 MB` VRAM) |
| **NS-2** | **`agx_display` Filmic Tone Curve + Beer-Lambert Backlit Leaf Cuticle & Anisotropic Vein GGX** | `stdlib/post/display.loft:11-24`, `stdlib/botany/cuticle.wgsl`, `surface.wgsl:383-411, 515-528` | `water_and_finish.wgsl:319-321` (`finish_fs`) + `world_passes.wgsl:604-662` (`leaf_fs`) + `north_shore_v7.loft` (`display: agx_display`) | Kills ACES neon-green fern/moss distortion & warm-clipped lantern halo; adds realistic translucent backlit sword ferns/salal/alder with silky across-vein sheen & micro-dew | `0 MB` VRAM, `~0.10 ms` |
| **NS-3** | **`stream_sand()` 5-Octave Analytic Faceted Creek-Bed Micro-Detail + `sphere_occlusion` Boulder/Cobble Contact + `water_column()` Clear Extinction** | `stdlib/materials/stream_sand.wgsl`, `stdlib/lighting/sphere_occlusion.wgsl`, `stdlib/lighting/water_column.wgsl` | `world_passes.wgsl:447-468` (`substrate k == 0u`), `water_and_finish.wgsl:106-148` (`transmit`) | Replaces blurry `ri_pebble3d` + milky `0.049` water scatter floor with crisp millimeter-to-decimeter faceted PNW river gravel, dark wet stone contact collars, and crystal clear creek depth | `0 MB` VRAM, `~0.20 ms` |
| **NS-4** | **Shadow-Mapped Golden Canopy-Gap Mist Shafts (`moist_air`) + Dual-Scale Indirect Crevice AO (`contact()`)** | `spray.wgsl:140-175` (`moist_air`), `water.wgsl:76-111` (`contact`) | `water_and_finish.wgsl:257-318` (`creek_air`, `mist_cs`, `finish_fs`) | Replaces cool cyan creek fog (`(.59,.78,1.04)`) with warm sunlit god-ray shafts pouring through `gap(p)` over the upstream riffles, and grounds boulders & lantern foot with `87 mm / 276 mm` crevice shadows | `0 MB` VRAM, `~0.25 ms` |

### Surgical Transplant Notes for `north_shore_v7`

1. **NS-1 (Bryophyte Moss Carpet):**
   - Replace `tuft()`'s 44-quad `rs_moss_leafy` (`planting.wgsl:416-426`) with **3 prototype families** in `Flora`: `star_moss_vertex` (compact 6-leaf hero rosettes for boulders `0, 1, 3, 15` closest to `cam0`/`cam1`), `bryophyte_vertex` (rosette + creeping feather + occasional amber `us_capsule` sporophyte), and 18-v `fibres` (dense grazing-angle halo pile on silhouette rims).
   - In `world_passes.wgsl:leaf_fs` (`organ == 11u`), port `surface.wgsl:317-339` verbatim: multiply diffuse by `mix(.261, 1., opening)` (using `f.attr.w` as `opening`), apply olive-gold shift `mix(vec3f(.713,.51,.31), vec3f(1.06,.855,.48), tone)` + warm amber senescence on `ripe` tips, and add tip sheen (`coat = .191 * opening`) alongside Neon-8's OpenPBR Zeltner LTC moss velvet sheen.
   - **Shrine Synergy:** Place 160 short `fibres` tufts (`5–10 mm`) along the damp pagoda eave lip & pedestal base (`k = 7, 8`) where `damp > 0.35`, seamlessly bridging Continuum Aji granite to living forest moss.
2. **NS-2 (`agx_display` + Leaf Cuticle Optics):**
   - In `north_shore_v7.loft`, add `use stdlib::post::display::{agx_display}` and wire `display: agx_display` into `finish_pass` (or call `agx_display(rgb * exp2(0.25))` directly in `water_and_finish.wgsl:319-321`, deleting lines 319–320 Narkowicz ACES). Because AgX rolls off bright orange smoothly toward warm gold-cream, the lantern flame (`flame()`, `world_passes.wgsl:403-419`) gains photographic core-to-mantle warmth without ugly red-channel clipping.
   - In `world_passes.wgsl:leaf_fs`, replace flat `back * vec3f(.73, 1., .52) * leaf.trans` with Beer-Lambert `exp(-vec3f(7.7, 4.15, 11.8) * mm)` (using `rib` thickness) + `surface.wgsl:383-411` anisotropic `ggx(..., aspect = 1.51)` across the leaf blade + `cuticle()` (`cu_areoles` + `cu_bead` wet dew droplets gated on `fp < 0.015`).
3. **NS-3 (`stream_sand()` + `sphere_occlusion` + `water_column()`):**
   - In `world_passes.wgsl:substrate` (`k == 0u`), call `stream_sand(f.p, n, h, fp, 17u)` for the creek bed (`sediment > 0`), shifting `ss_crystal` / `body` palette slightly cooler/slate-rich for PNW coastal granite gravel (`mix(body, body * vec3f(.72, .76, .82), .45)`) while keeping the 5-octave Green's-theorem faceted quartz/basalt chips and variance-folded roughness.
   - Replace `ri_contact_ao` on cobbles with exact `sphere_occlusion` (`stdlib/lighting/sphere_occlusion.wgsl`) over the nearby `cobble(i)` reach (`end - start` loop already exists in `ground()`!) and the 18 `ns_boulder` ellipsoids.
   - In `water_and_finish.wgsl:146-147` (`transmit`), lower the milky scatter floor `vec3f(.012, .049, .037) → vec3f(.005, .016, .014)` and use `water_column()` exponential integral scattering with `EXTINCTION = vec3f(1.35, .78, 1.48)` and `DOWNWELLING = vec3f(.62, .34, .68)` so submerged pebbles stay crystal clear in shallow water and transition smoothly to deep cedar-tea emerald in the pools.
4. **NS-4 (Golden Canopy Mist Shafts + Indirect Crevice AO):**
   - In `water_and_finish.wgsl:257-272` (`creek_air`), replace constant `ravine_mist_phase` + blue scatter `vec3f(.59, .78, 1.04)` with `fern_bank/spray.wgsl:145-172`'s HG forward phase (`g = 0.53`), warm solar tint `NS_SUN_COL * phase * shadow(p, vec3f(0))`, and canopy-gap plume boost `smoothstep(2.2, 0.4, gap(p))` so golden sunbeams slice cleanly through the upstream redwood mist behind the lantern.
   - Add an 8+8 tap horizon `contact()` AO pass in `finish_fs` using `Opaque.a` distance (attenuating shadow-side / indirect luminance only, `max_delta = 0.11 m / 0.28 m`) to anchor the foreground boulders and shrine pedestal into the moss and water edge.

---

## 3. Exact 5 `fern_bank` Ingredients to Transplant into `scenes/ravine_loft/` (`8.5+/10` at ≤ 1/4th VRAM & 3× Speed!)

### Why `fern_bank` is Heavy — and How `ravine_loft` Gets 95% of Its Look at ≤ 1/4th VRAM & 3–4× Speed

| Budget Metric | `scenes/fern_bank/` (Baseline) | `scenes/ravine_loft/` (Upgraded w/ 5 Transplants) | Savings |
|---|---:|---:|---|
| **Geometry Storage (Tables)** | **296.6 MiB** (`12.58M` uninstanced verts in `Mesh`+`Banks` + `41 MiB` `ColumnLight`) | **~10–14 MiB** (instanced `Flora`+`Instances` + `Rest` + compact `Ledges`) | **~22× smaller tables** |
| **Render Targets / Maps** | **~265 MiB** (`3072²` `SunDepth`+`LeafTint`+`SecondZ` = `144 MiB`; `6× 1024²` aperture depths = `24 MiB`; `Underwater`/`WaterZ`/`BottomZ` = `48 MiB`; `6×` full-res view buffers = `49 MiB`) | **~72–88 MiB** (`1664²` `SunShadow` `11 MiB`, `384×480` GI `6.6 MiB`, `640×360` planar `Mirror`+`MirrorZ` `3.6 MiB`, `640×360` `Air`, `ColorHdr`/`WaterLayer`; retiring `Raw`/`Pigment`/`Relief` saves `-20 MiB`!) | **~3.3× smaller targets** |
| **Total GPU VRAM** | **~562 MiB** | **~85–102 MiB** (**~1/6th of total**, **~1/3rd of tables**) | **> 4× VRAM reduction** |
| **Vertex Invocations / Frame** | **~138M** (`12.58M` verts drawn in `11` passes) | **~6.8M** (`~3.1M` instanced verts in `shadow` + `main`, `~0.6M` in half-res `mirror`) | **~20× fewer vertices** |
| **Expected Render Speed (RTX 4080 Super / Metal)** | 1.0× baseline (`38` passes, multi-sample `--repeat`) | **3.0–4.5× faster** (`~16` passes, single-pass `sr_aa` + half-res mist & mirror) | **≥ 3× faster** |

### The Exact 5 Transplants for `scenes/ravine_loft/`

| # | `fern_bank` Ingredient | Source Files | Exact Target in `scenes/ravine_loft/` | VRAM / Speed Delta | Expected Score Lift |
|---|---|---|---|---|---|
| **RAV-1** | **`agx_display` Filmic Curve + Shadow-Mapped Golden `moist_air` Canopy Mist + Indirect-Only Dual-Scale `contact()` Crevice AO** | `stdlib/post/display.loft`, `spray.wgsl:140-175`, `water.wgsl:76-111` | `ravine_loft.loft` (`display: agx_display`), `ravine_water_and_post.wgsl:225-281` (`mist_fs`, `finish_fs`) | **`+0 MiB`**, `+0.40 ms` | **+0.7 pts** (fixes `15.1%` crushed black, `13.4%` neon emerald, dead cyan haze, flat rock joints) |
| **RAV-2** | **Volumetric Ballistic `plunge` Waterfall (Screen-AABB Ray-March) + `plunge_foam` + Half-Res `640×360` Planar Mirror w/ Reflected Waterfall & Mist** | `stdlib/domains/plunge.wgsl`, `spray.wgsl:7-62, 134-137` | `ravine_loft.loft` (add `Mirror`/`MirrorZ` `640×360`), `ravine_water_and_post.wgsl:78-194` (`fall_vs`/`fall_fs`, `reflected`, `water_fs`) | **`+3.6 MiB`**, `+0.55 ms` | **+0.5 pts** (replaces flat white ribbon waterfall & broken SSR horizon with silky volumetric curtain + true reflection) |
| **RAV-3** | **Instanced 3D Foreground Bryophyte Moss (`star_moss` + `bryophyte` + `fibres`) + 12 Hero Pink `stream_orchid` + `maidenhair` / Fine `trailer` Vines + `cuticle()` Leaf Optics** | `stdlib/botany/{understory,stream_orchid,maidenhair,cuticle}.wgsl`, `grow.wgsl:465-490, 526-566`, `surface.wgsl:317-339, 383-411` | `understory.wgsl` (`grow_pair`, `place`), `ravine_botany.wgsl` (`leaf_fs`), `ravine_common.wgsl:20` (`moss_tint`) | **`+4.5 MiB`** (`Flora` prototypes), `+0.60 ms` | **+0.7 pts** (destroys chunky plastic `taro`/`nest` triangles, adds 3D mossy foreground velvet + warm rose orchid accents) |
| **RAV-4** | **Stratified `split_bed`/`face_cut` Karst Overhangs + 40 Instanced `small_shelf` Ledges + Procedural `karst()` & Foreground `trace_relief()` (Retiring Blurry `256²` `hp_karst`)** | `cliffs.wgsl:4-47, 93-121`, `banks.wgsl:56-78`, `stdlib/materials/karst.wgsl`, `surface.wgsl:97-153` | `ravine_gorge.wgsl:134-184, 240-310` (`stratum`, `surface`, `solid_fs`), `ravine_common.wgsl:30-49` (`wall`, `rear_height`) | **`−16 MiB` net** (retiring `Raw`/`Pigment`/`Relief` if unused, or `+0.8 MiB` for shelves), `+0.50 ms` | **+0.5 pts** (boosts `LapVar@960` sharpness `2.5–3×` on walls & boulders; creates true layered limestone shelves) |
| **RAV-5** | **`stream_sand()` 5-Octave Faceted Sunlit Sandbar + Analytical `sphere_occlusion` Pebble Contact + Backlit `SUN` Flip + Analytic Sandbar Bounce & Chlorophyll Leaf-Transmitted Shade** | `stdlib/materials/stream_sand.wgsl`, `stdlib/lighting/sphere_occlusion.wgsl`, `openings.wgsl:73-77, 134-164` | `ravine_common.wgsl:3, 10-15, 48` (`SUN`, `gorge_light`, `rear_height`), `ravine_gorge.wgsl:255-275` (`solid_fs`), `ravine_gi.wgsl` | **`+0 MiB`**, `+0.15 ms` | **+0.5 pts** (turns shadowed dead beach into sunlit golden pebble bar bouncing warm ochre into the arch & walls — **skipping `fern_bank`'s `132 MiB` of extra shadow maps!**) |

**Total Projected Lift on `ravine_loft`:** `6.5/10` → **`8.5–8.8/10`** across `cam0`/`cam1`/`cam2` (with ~`85–102 MiB` VRAM, **≥ 3× faster** than `fern_bank`, and **`0 LOC` in `crates/`**).

### Key Efficiency Shortcuts That Preserve `fern_bank`'s 9/10 Look Without Its 562 MiB Cost

1. **Skip `LeafTint` + `SecondZ` (`-108 MiB` VRAM, `-2` full-scene draws):** Instead of rasterizing `12.58M` vertices twice more at `3072²`, approximate `fern_bank`'s warm chlorophyll-transmitted dapple directly in `solid_fs`/`mist_fs` using `ravine_loft`'s existing `SunShadow` + `Opening` voxel texture: when `vis < 1.0` and `g.opening > 0.15` (under canopy foliage, not deep solid rock), inject warm yellow-green transmitted sun `vec3f(.14, .22, .035) * SOLAR * (1. - vis) * smoothstep(.15, .65, g.opening)`!
2. **Skip 6× `1024²` Aperture Depth Maps (`-24 MiB` VRAM, `-6` full-scene draws):** Keep `ravine_loft`'s existing `canopy_bake` GI (with `02_ravine_85_rescue_spec.md`'s aligned `ravine_gi.wgsl` + un-crushed `gorge_light()`), and replace Aperture #3 (`from_bar`) with an **analytic warm-ochre hemisphere bounce** (`sandbar_bounce(p, n)` from `vec3f(2.90, 0.35, -13.65)` modulated by `rav_vis` at the sandbar center — `0 MiB` VRAM, `10` ALU ops!).
3. **Skip `1152×2304` `Underwater` + `41 MiB` `ColumnLight` (`-89 MiB` VRAM):** Keep `ravine_loft`'s fast `sr_apparent_lift_y` + `transmitted()` refracted bed lookup + `ri_caustic`, upgrading only the absorption spectrum to `fern_bank`'s `EXTINCTION = vec3f(1.43, .814, 1.61)` + warm shallow sediment tint near `beach(p.xz)` and replacing `ravine_water_and_post.wgsl:78-96` SSR fallback with a single `640×360` planar mirror (`3.6 MiB` VRAM) that composites `stream_in_air` + `moist_air`.
4. **Instance Instead of Baking Uninstanced Foliage (`-240 MiB` VRAM):** `fern_bank` bakes `6.99M` `Banks` + `5.59M` `Mesh` uninstanced vertices because it targets offline multi-sample stills. `ravine_loft` already has `Flora` + `Instances` (`ravine_botany.wgsl:117-148`)! Storing **1 prototype each** of `stream_orchid` (`6,912 v`), `maidenhair` (`9,216 v`), `star_moss` (`192 v`), `bryophyte` (`252 v`), `fibres` (`18 v`), and `trailer` (`576 v`) costs under **`0.6 MiB`** in `Flora` and lets `Instances` stamp thousands of foreground moss tufts, hanging vines, and 12 hero orchids at virtually zero VRAM!
5. **Gate `trace_relief()` to Foreground (`fp < 0.012 m`):** `karst_crust` ray-marching automatically early-outs via `scale = amount * (1. - smoothstep(.006, .022, fp))` (`surface.wgsl:99`). On `ravine_loft`, capping the secant loop to **5 steps** and gating `fp < 0.012 m` gives full razor-sharp porous limestone relief on `cam1` and foreground `cam0` boulders while costing `0` extra instructions on mid/far canyon walls!

---

## 4. Recommended Implementation Order (Wave 2 Execution Checklist)

1. **Instant Global Win (15 min, `0 MiB`, both scenes):** Swap Narkowicz ACES → `stdlib/post/display.loft::agx_display` in both `scenes/north_shore_v7/water_and_finish.wgsl:319` and `scenes/ravine_loft/ravine_water_and_post.wgsl:279`; flip `ravine_common.wgsl:SUN` forward (`z = -0.58`), carve `rear_height()` saddle, and un-crush `gorge_light()`.
2. **Atmosphere & Water (30 min, `+3.6 MiB` Ravine / `0 MiB` NS):** Port `moist_air` (`g = 0.53`, warm sunlit canopy shafts) + indirect-only `contact()` AO into both scenes; wire `plunge_density`/`stream_in_air` screen-AABB + `640×360` planar mirror into `ravine_loft`; wire `water_column()` + `stream_sand()` + `sphere_occlusion` into both creek beds.
3. **Foreground 3D Bryophyte Moss + Botanical Optics (45 min, `+4.5 MiB`):** Drop `star_moss_vertex` + `bryophyte_vertex` + `fibres` + `surface.wgsl:317-339` olive-amber moss shading + `cuticle.wgsl` anisotropic GGX into both scenes; add 12 instanced `stream_orchid` + `maidenhair` + `trailer` vines into `ravine_loft` (retiring `rs_taro`/`rs_nest`).
4. **Karst Rock & Overhangs (Ravine, 30 min, `−16 MiB` net):** Port `split_bed`/`face_cut` + 40 instanced `small_shelf` ledges + procedural `karst()` + 5-step foreground `trace_relief()` into `ravine_gorge.wgsl`, pairing with Neon-6/Neon-8's Continuum Bark & Continuum Granite on `north_shore_v7`.
