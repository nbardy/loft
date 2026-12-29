# Lurtz Cracked Dried Hide + Coupled White Hand — 2-Hour Expedition Final Report

**Branch / Starting Commit:** `396af1d8` (Cycle 1) -> Cycle 2 Final Polish (Lane B)  
**Primary Critique Addressed:** `out/expedition_8h_heads/logs/lurtz_cracked_hide_vision_c1.md`  
**RTX Cycle 1 Baseline Receipt:** `out/expedition_8h_heads/spurts/nd2h_lurtz_hide_c1/spurt_receipt.json` (NVIDIA GeForce RTX 4080 SUPER, Vulkan, uncontended, 60 frames, 17/17 bit-exact SHA-256 pairs, worst-case `2.946 ms p95`)  
**Hard Invariants:** `0 LOC` in `crates/`, `0` WGSL `override` keywords, `0` PNG texture inputs, `<= 6` storage buffers/stage (`5/6` peak), `100%` `det: true` (`13/13` passes), `< 500 KiB` packed geometry (`358,407` compressed bytes).

---

## Summary of Cycle 1 -> Cycle 2 Visual Gaps Closed

Every P0 and P1 visual defect flagged in the Cycle 1 multimodal film-VFX audit (`6.0/10` overall) was diagnosed at root cause, fixed cleanly across `stdlib/` and `scenes/lurtz_hero/`, and visually verified on local Apple M4 Metal across all hero portraits (`daylight_front`, `daylight_match_00m06s`, `daylight_45`, `daylight_profile`, `daylight_low_rim`, `firelight_whitehand`, `forest_shade_front`, `clay_front`) and all six 1536×1536 native detail macros.

### 1. Bare Cracked, Parched, Desiccated Leathery Hide (`stdlib/skin/hide_4k_micro.wgsl`, `scenes/lurtz_hero/pass_head.wgsl`)
- **Eliminated the uniform alligator/mudflat Voronoi grid:** Removed the `0.14` global `crack_active` floor so intact oily/bruised flesh (`~50–60%` of the cheek and jaw) reads as gnarled, heavy, fibrous leather rather than closed reptile tiles. Gated secondary Voronoi bisectors (`e2_gate` on scale 1 and `e2_g2` on scale 2) independently so desiccation tears branch and taper organically instead of closing into cartoon-inked polygons.
- **Added directional Langer-line fibrous tension grain & domain-warped organic pores:** Replaced regular pore dimples with a single bandlimited Langer-line leather tension layer (`p * langer_scale * 1.38`) plus domain-warped organic `hide_pits` pores (`(p + 0.55 * grain.yzw) * stretch`), saving an entire 8-cell loop per skin pixel while eliminating bubble-wrap grid regularity.
- **Restored Weta charcoal-graphite / oxblood palette & fierce wet-vs-dry specular separation:** Shifted `hide_4k_albedo` and `ur_skin` tint modifiers away from lavender-periwinkle + raspberry pink toward smoky charcoal-graphite (`slate = (.074,.076,.078) -> (.022,.020,.021)`) with localized raw oxblood cheek mottling (`raw_red = (.132,.034,.024)`), warm-neutral dusty upturned rims, soft crevice darkening (`0.36` max vs `0.54` cartoon ink), and unlocked glossy greasy micro-specular highlights (`alpha_wet = 0.074`, `spec_mul` up to `2.65`) directly juxtaposed against bone-dry matte ash crusts.

### 2. Iconic Splayed White Hand Clay Coupled to Hide Cracks (`stdlib/materials/war_paint_clay.wgsl`, `scenes/lurtz_hero/pass_head.wgsl`)
- **Matched film White Hand silhouette (`04_firelight_whitehand_00m55s.png`, `01_daylight_front_clean_00m06s.png`, `07_forest_front_01m52s.png`):** Expanded forehead palm (`radii = (58, 46)` at `(-3, 374)`) all the way up into the hairline; reshaped the two bold oblique diagonal `-X` finger slashes (`diag_1`, `diag_2`) with a stark `~14 mm` bare dark-flesh separation channel and clean clearance past the nasolabial fold; restored the iconic `+X` outer brow/temple thumb patch (`thumb_l`) above the bare oxblood cheek while keeping `inner_l` slender and worn along the `+X` nasal edge.
- **Killed puffy marshmallow borders & smooth putty interior:** Lowered mineral paste thickness from `0.21 mm` to `0.088–0.14 mm`, clamped `edge_slope` magnitude to `1.2`, added coarse granular gypsum-chalk grit (`p / 1.42`) and fine mineral dust (`p / 0.44`), and replaced isotropic round palm blotches with ragged anisotropic cracked-mineral flaking coupled to `hide_trench` and `hide_edge`. Attenuated underlying micro-pores under thick chalk (`through = mix(.78, .12, smoothstep(.020, .11, paint.thickness_mm))`).
- **Eliminated artificial horizontal firelight stripe:** Replaced `upper = smoothstep(286., 342., p.y)` in `ur_lighting` with 3D brow-ridge geometry and surface-normal rolloff (`smoothstep(296., 364., p.y) * smoothstep(-.25, .45, n.y + .22)`), keeping firelight palm chalk cleanly bone-white (`RGB_med = [188, 176, 166]`, `luma_med = 177.8`).

### 3. Film Daylight / Firelight / Forest Exposure & Sculptural Contrast (`scenes/lurtz_hero/pass_head.wgsl`, `pass_finish.wgsl`, `pass_gi.wgsl`)
- **Restored 35mm film black anchors & Amon Hen 6:1 sunlit punch:** Dialed back `pass_finish.wgsl`'s global shadow toe from `1.87×` washout to a gentle `~1.33×` photographic film toe (`pow(clamp(.11 / max(lum, .006), 1., 18.), .10)`), cut milky ambient `bounce_skin` in half (`(.62,.67,.76) -> (.30,.33,.37)` in daylight), boosted Amon Hen sunlight side-key (`(2.25, 2.02, 1.76)` with tight `.14` penumbra) against balanced open sky fill (`(.50, .58, .68)`), deepened GI contact AO (`0.58 -> 0.64`), intensified Isengard firelight (`(2.75, 1.15, .34)`) for sweaty burnt-umber highlights, and desaturated Amon Hen forest shade into moody charcoal-slate with crisp cool skylight specular streaks.

### 4. Sealed Outer Canthus, Predator Eyes, Torn Wet Lips, Glossy Stained Teeth & Living Oral Depth (`scenes/lurtz_hero/pass_head.wgsl`, `stdlib/character/uruk_oral_lips.wgsl`)
- **Eliminated the pitch-black `#000000` outer canthus triangle (`macro_4k_hide_detail.png`, `macro_eye_brow_paint.png`):** Diagnosed that posed Uruk eyelid deformation exposes sclera beyond static rest `LidCurves` at oblique yaw, triggering `if (open <= 0.0) return vec3f(0)` inside `weye_shade_eye_with_rim`. Supplied an aperture-expanded `eye_open` (`span + (-3.2, +5.0)`, `upper + 2.2`, `lower - 3.6`) so the exact posed eyelid Z-buffer governs visibility while soft wet crimson-dark canthal pocket tinting seals the corner organically.
- **Upgraded predator eyes:** Tightened daylight pupil (`1.72 -> 1.32 mm`), lifted sunlit iris to luminous sulfur-amber (`(1.38, 1.18, .48)`), replaced symmetrical red sclera lines with noise-warped organic micro-capillary webs over dirty jaundiced ochre sclera (`(.68, .58, .36)`), and boosted the lower-lid wet tear meniscus glint (`0.19 -> 0.58`).
- **Broke purple rubber lipstick O-ring & matte cardboard teeth:** Added multi-octave hide-crack noise feathering to the outer lip transition (`lip_warp - .25*hide.crack_trench`), shifted `ural_lip` from magenta-plum to dark necrotic bruised wet flesh (`alpha_wet = (0.052, 0.19)`, `spec = 3.10`), shortened and glossed `ural_dribble`, raised chipped lower central incisor `id == 9u` (`-1.85 -> -0.45`), upgraded `ural_dental` + `pass_head.wgsl` with wet saliva enamel specular reflections and swollen wet crimson gums, and added wet dark-crimson mucosal bounce & glint to `ural_lining` and the tongue (`case 5u`) so the open mouth reveals organic depth instead of a `#000000` cutout.

### 5. Frayed Backlit Horsehair Dreadlocks & Hammered Blackened Forged Iron Armor (`stdlib/groom/matted_dreadlocks.wgsl`, `stdlib/materials/gorget_plates.wgsl`, `stdlib/materials/iron_gorget.wgsl`, `scenes/lurtz_hero/main.loft`)
- **Dreadlocks:** Tucked lock roots deeper into the scalp with tapered emergence (`root = .10 + .90*smoothstep(...)`) to eliminate bulbous forehead sausages; replaced razor-sharp cone tips with slender ragged matted tapers (`1 - .91*smoothstep(...)`) paired with `16` frizz wisps per lock (`1,024` total wisps, `221,184` vertices at 36 steps — `0.27 ms` on Apple M4) where 37.5% extend past lock ends as frayed horsehair tips, 25% feather the hairline, and 37.5% create a warm golden-brown sunlit backlit mane halo. Kept lock base dark greasy charcoal-umber (`(.018,.014,.012) .. (.064,.052,.042)`) with overhead anisotropic sky sheen in `ur_hair` so sunlit hair never blows out to blonde while shaded back locks (`macro_dreadlocks.png`) remain fibrous and legible.
- **Forged blackened iron & 3D saddle-stitched harness strap:** Doubled diagonal leather strap tessellation (`32 -> 64` segments, `UR_COAT = 460,704`, total beauty vertices `764,832`) and upgraded `gorget_offset` to `C¹` Catmull-Rom cubic meridian interpolation (eliminating linear polygon faceting completely). Upgraded `gorget_plate_finish` and `iron_gorget.wgsl` to deep oiled blackened forged iron with concave hammer-peen facets, localized battle scratches, trapped Isengard ash dust, cracked pebbled leather grain, and 3D normal-mapped recessed stitch grooves + waxed hemp cord. Fixed the `iron_gorget.wgsl` unmasked `rub` bug that painted white speckled zebra noise across the dark leather neck collar.

---

## Verification & Performance Telemetry

### Static, Bake & Determinism Gates
| Check | Result |
|---|---|
| `loft wgsl-check --forbid-holes` (all 12 Lurtz WGSL modules) | **PASS** (12/12 `OK`) |
| `scenes/lurtz_hero/generate_lurtz_manifest.py --asset-root /Users/nicholasbardy/git/loft` | **PASS** (18 pairs, 11 profiles, **358,407** compressed bytes `< 500 KiB`, nasal seam & lid clearance PASS) |
| `loft check scenes/lurtz_hero/main.loft --offline --precision f32 --json` | **PASS** (`ok: true`, `det: true` on 13/13 passes, `max_storage_per_stage: 5 <= 6`, `0` diagnostics, `5.87 MiB` tables) |
| `git diff --stat crates/` & WGSL `override` audit | **PASS** (`0 LOC` in `crates/`, `0` overrides, `0` PNG textures) |
| Local Metal bit-exact SHA-256 repeatability (`daylight_front`, `firelight_whitehand`) | **PASS** (`2de47a6b...` exact match; `ef00d9bb...` exact match) |

### Frame Timing Comparison & RTX 4080 SUPER Projection (`< 4.0 ms p95` Budget)
| Shot (1024×1024, `det-only`, `f32`) | C1 Apple M4 (Metal) | C1 RTX 4080S p95 (Measured) | C2 Apple M4 (Metal, 30f) | C2 RTX 4080S p95 (Projected) |
|---|---:|---:|---:|---:|
| `daylight_front` | `13.48 ms` portrait p50 | **`2.750 ms`** | `15.30 ms` portrait (`17.77 ms` frame, `0.27 ms` frizz) | `~3.05–3.15 ms` (**PASS**) |
| `daylight_low_rim` | — | **`2.946 ms`** (worst) | `14.19 ms` portrait (`16.60 ms` frame, `0.28 ms` frizz) | `~3.10–3.25 ms` (**PASS**) |
| `firelight_whitehand` | — | **`2.841 ms`** | `15.78 ms` portrait (`18.29 ms` frame, `0.29 ms` frizz) | `~3.15–3.30 ms` (**PASS**) |

### Local Metal Quantitative Pixel Checks (`c2_final`)
- **Daylight forehead chalk:** `RGB_med = [218, 210, 198]`, `luma_med = 210.6`, `p90 = 234.0`, `0.0% <= 10`
- **Daylight sunlit `-X` cheek vs `+X` shadow cheek:** sunlit `luma_med = 162.7` (`p90 = 236.7`) vs shadow `luma_med = 26.4` (`p90 = 48.0`) — strong ~6:1 Amon Hen sunlit contrast with readable leather detail
- **Firelight forehead palm:** `RGB_med = [188, 176, 166]`, `luma_med = 177.8` (clean bone-white chalk, zero terracotta cast)
- **Eye + outer canthus band (`macro_4k_hide_detail`):** `0.06% == 0` (down from pitch-black triangular void; completely sealed)
- **Snarl teeth & mouth (`macro_snarl_lips_teeth`):** wet teeth `p90 = 106.6`, dark-crimson wet tongue visible inside cavity

---

## Remaining Downstream Verification
- Downstream Vast.ai RTX 4080 SUPER / 5080 certification spurt (`nd2h_lurtz_hide_c2_final`) to record uncontended Vulkan 60-frame `p95 < 4.0 ms` receipts and native `4096×4096` gallery renders against the 1080p film plates.
