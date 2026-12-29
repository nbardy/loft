# Opus Stage-A Correction Addendum for Wave 3 Stage-B Builders (`16_opus_stageA_corrections_for_stageB.md`)

> **Author:** Neon-17 — Opus Stage-A to Stage-B Surgical Correction Lead  
> **Date:** 2026-12-29 · **Mode:** Read-only forensic audit (`0 LOC` code modified)  
> **Applies To:** `Astra-W3-NS` (`scenes/north_shore_v7/`) and `Astra-W3-Ravine` (`scenes/ravine_loft/`)  
> **Supersedes conflicting constants in:** [`14_wave3_stageB_master_blueprints.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/14_wave3_stageB_master_blueprints.md) (specifically Ravine `SUN`, `gorge_light`, `sky_eval`, `part_gap_tip`, `shaft`, and NS water/lantern-pool/bark-seam details)  
> **Evidence:** [`opus_stageA_audit.md`](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/eval_stageA/opus_stageA_audit.md) (`NS 7.6 → 7.8`, `Ravine 6.5 → 6.4`, `fern_bank cam0 = 8.5/10`), direct inspection of all 6 Stage-A renders (`out/expedition_4h_nature/eval_stageA/{ns_v7,ravine_loft}_cam{0,1,2}.png`), and exact WGSL line diffs at `ee7fba87`.

---

## Executive Priority Rule

Opus's audit proves two critical truths before Stage B begins:
1. **Ravine MUST fix lighting, sky, mist, and foliage chroma FIRST** — Stage A's `SUN` flip (`Z = -0.58`) + `5.3×` ambient fill inflation + clipped white `sky_eval` were copied verbatim into `14_wave3_stageB_master_blueprints.md` Pillar RAV-D. **Do NOT copy Pillar RAV-D's `SUN`, `gorge_light`, `sky_eval`, or `part_gap_tip` blindly — apply the exact overrides in §2 below.**
2. **North Shore is already at `7.8/10`** — fixing (a) murky olive water + broken lantern reflection at `(780,692)`, (b) painted bark + seams + ruler-smooth silhouette, (c) `cam2` ribbons/wedge `(1140,100)`/`(960,95)` + `cam1` wire shrubs, and (d) chiseled Aji lantern + real warm moss/water light pool puts **`8.5+`** squarely in reach.

---

# 1. `Astra-W3-NS` (`scenes/north_shore_v7/`) — Exact Stage-A Defect Forensics & Stage-B Fixes

## NS-1: Murky Drab-Olive Water & Broken Rectangular Lantern Reflection + Detached Flame `(780, 692)`

### Exact Code Root Causes
- **Broken rectangles & detached flame `(780, 692)`** (`scenes/north_shore_v7/water_and_finish.wgsl:148-165, 194-205`):
  - `sr_ssr_hit` misses the narrow `4.5 cm` wick between screen-space march steps and hits coarse boulder/post backface slabs on neighboring pixels (creating dark stepped rectangles). On the few pixels where `hit.a == 0.`, `wick_hit()` (`L148-165`) fires and stamps an isolated orange flame triangle at `(780, 692)` completely detached from the lantern body.
  - Stage A's `calm = 1. - smoothstep(.07, .22, length(w_grad))` (`L199`) further slices the reflection off mid-lantern wherever a ripple slope exceeds `0.07`.
- **Murky drab-olive color** (`water_and_finish.wgsl:140-144, 197-203`, `world_passes.wgsl:596-604`):
  - `creek_extinction` uses `cw_absorption(tint)` with `tint = .42 + .19*smoothstep(.1,.6,path)`, absorbing blue strongly relative to green/red → stagnant yellow-olive cast.
  - `sky = ns_sky(r)*ns_cg_sky(gi,r) + gi.bounce` plus high floor `canopy_floor = vec3f(.024,.046,.041) + .42*sky` (`L197-202`) floods the entire creek with grey-olive ambient bounce.
  - Submerged streambed (`world_passes.wgsl:601`) mixes pebbles toward muddy warm tan `vec3f(.172,.163,.144)`.

### Mandatory Stage-B Fixes
1. **Replace SSR + `wick_hit` + `calm` completely with Wave 2 `planar_mirror.wgsl` (`640×360` `MirrorColor`/`MirrorZ`):**
   - **CRITICAL:** `mirror_terrain` **MUST draw all `485,472` solid vertices including `k == 10u` (the glowing flame!)**, `k = 7, 8, 9` (shrine), `k = 1, 2` (boulders), and `k = 4, 5, 6` (trunks), with **`cull: none`** (`det(H) = -1`). Never use the flame-less shadow count `484,032` for `mirror_terrain`!
   - Delete `wick_hit()`, `sr_ssr_hit`, `calm`, and `canopy_floor` (`L200-202`) from `water_fs`.
   - Use `pm_plane_slope_z(-0.022, 0.08)` (exact match to `ns_water_mean_y(z)` at the lantern pool `z = 0.14`) and damp `wave_grad` by `0.40×` for `pm_sample_mirror` UV perturbation so the reflected shrine and golden flame shimmer as one continuous, vertically connected column.
2. **Switch water optical column to cool glacial-emerald + clear shallows (`water_and_finish.wgsl` + `world_passes.wgsl`):**
   - Tune `water_column()` to **`EXTINCTION = vec3f(1.65, 0.72, 0.88)`** (absorbs red faster than blue → cool emerald-slate deep channel, NEVER drab olive!), `DOWNWELLING = vec3f(0.72, 0.34, 0.42)`, and cool deep scatter floor **`vec3f(0.003, 0.014, 0.019)`** (`B > G > R`).
   - On submerged streambed (`k == 0u`), use `stream_sand()` graded cool coastal granite (`* vec3f(0.76, 0.84, 0.92)` — delete muddy tan `(.172,.163,.144)`!).
   - Keep shallow `depth < 0.22 m` optically crisp (`tr` clear to pebbles) and add subtle flow-aligned current streaks (`stream_coord(p.xz) * vec2f(14.0, 2.2)`) plus delicate downstream foam threads off boulders `0, 1, 2, 8`.

---

## NS-2: Streaky Painted Bark, Black Teardrop Blotches, Thin Vertical Seam Lines & Ruler-Smooth Silhouette

### Exact Code Root Causes
- **Ruler-smooth silhouette** (`site_common.wgsl:194`, `world_passes.wgsl:109`, `stdlib/botany/trunk_relief.wgsl:15-26`):
  - `CHARTS[4]` is only `72 × 20` (`85 cm` vertical ring spacing on a `17 m` redwood!).
  - `cedar_fluted_bark_displacement` clamps radial plate displacement to `±0.055 m` and incision to `0.018..0.030 m` (`~3.5%` of `r = 0.56 m`), leaving the hero left trunk silhouette (`cam0`) ruler-straight.
- **Black teardrop blotches & thin vertical seam lines** (`world_passes.wgsl:353, 551-575`):
  - Legacy `256²` `Pigment/Relief` page `1u` (`hp_bark`) stretches dark furrow pits vertically into black teardrop blotches.
  - `circ = 2π * 0.56 = 3.518 m` is NOT an integer multiple of `hp_period(1u).x = 0.512 m` (`6.87×`), so the `smoothstep(.88, 1., f.uv.x)` wrap blend (`L555-561`) paints a ghosted vertical seam band, while `facet_normal(i, p, n)` mixed at `0.28` (`L353`) creases every longitude column.
- **Zero basal moss or weathered grey base** (`world_passes.wgsl:236, 571-574`):
  - `rest_cs` sets `retain[4] = 0.0` and `retain[5] = 0.0` — literally disabling moss on all standing trunks!

### Mandatory Stage-B Fixes
1. **Silhouette-breaking `96 × 48` fluted trunks (`site_common.wgsl:CHARTS[4]`, `world_passes.wgsl:timber_node`):**
   - Upgrade `CHARTS[4]` to `96 × 48` with cubic basal clustering `s = v * (0.14 + 0.86 * v * v)` (`~11–14 cm` vertical spacing in `0–4 m`).
   - Drive `redwood_fluted_bark_displacement(a, h, t.radius, id)` with bold radial relief (**`±0.055..0.085 m`** plate-to-furrow depth, deep `-0.065 m` V-clefts, and flared basal root buttresses `+0.28 * t.radius` below `h = 2.2 m`) so the left trunk's edge against the misty creek visibly notches and steps!
2. **Zero vertical seam lines (`world_passes.wgsl:solid_vs, bark_surface`):**
   - **Remove `facet_normal(..., 0.28)` on trunk sidewalls (`k == 4u`)** (`L353`) — rely on quarter-sector azimuthal finite-difference normals in `rest_cs` + `cn_bark` linear-moment micro-normals (keep `facet_normal` ONLY on the fractured snag cap `id == 5u && v == 1.`).
   - Snap cylindrical Continuum bark tiling to an **exact integer wrap**:
     ```wgsl
     let span_u = cn_slot_span_m(CN_SLOT_BARK).x; // 1.024 m
     let n_tiles = max(1.0, round(f.metric.x / span_u));
     let arc_u_m = f.uv.x * (n_tiles * span_u);   // exact integer period => 0 seam, delete smoothstep(.88,1.)!
     ```
   - Keep `tu = rs_unit(cross(n, ax))`, `tv = rs_unit(cross(tu, n))` (verified right-handed sign!).
3. **Weathered silver-grey rind + basal moss collar + 3D root tufts:**
   - Use Wave 2's calibrated `cn_bark(hit, stem)` (silver-grey outer ridge plates `(0.17, 0.17, 0.165)` on convex crests, warm fibrous cinnamon bast `(0.13, 0.052, 0.022)` in clefts, zero mauve `B > G`!).
   - Set `retain[4] = 0.55` (modulated by `exp(-0.75 * h_ground)` in `rest_cs`) + fragment-level basal moss skirt (`h_ground < 1.85 m`, furrow moss to `4.2 m`) + silver-grey lichen weathering near the base (`h_ground < 2.5 m`) + **350–450 3D moss tufts (`fibres` + `bryophyte`) rooted onto the basal buttresses of hero trunks `tree 0` and `tree 6`**!

---

## NS-3: Close Foliage — `cam2` Huge Blade `(1140, 100)`, Dark Faceted Wedge `(960, 95)` & `cam1` Wire Shrubs

### Exact Code Root Causes
- **Huge flat ribbon at `cam2 (1140, 100)`** (`planting.wgsl:106-127, 307-357`, `world_passes.wgsl:693-698`):
  - `spray()` (`L115-119`) stretched `rs_diamond` `1.28×` axially (`0.68×` laterally), and `rs_bough` (`L121-125`) emits giant `rs_fold` folded blades (`0.12..0.24 m * size`, where `crown()` scales `size` up to `1.66 * 1.22 = 2.0 m` → **`30–48 cm` single-quad blades!**).
  - `hanging_spray()` (`L309`) only pushed sprays within `d_cam2 < 1.25 m`, so `1.6 m`-wide sprays rooted `1.5–2.2 m` from `NS_CAM2_EYE` hang giant ribbons `0.4 m` in front of the top-right lens.
- **Dark faceted wedge at `cam2 (960, 95)`** (`planting.wgsl:67-84`, `world_passes.wgsl:769-775`):
  - Primary branch `limb()` is a **4-sided square prism** (`rs_limb`, `q % 4u`) whose collar radius was inflated `+36%` (`1. + .36*flare`, `L69`). On `tree 16` `(0.91, -4.85)`, that thick 4-sided collar exits right at `(960, 95)` and shades nearly black in direct shadow against the sunlit trunk.
- **`cam1` right-hand wire shrubs with bright aliased edges** (`planting.wgsl:224-277`, `world_passes.wgsl:724-733, 804`):
  - `salal()` has `9` bare stem quads for only `6` small blades (`0.06..0.14 m`), and `alder()` has `60` bare twig quads behind the lantern (`x > 0.8, z ∈ [-2.5, +1.0]`).
  - `leaf_vs` clamps stems to `r_min = 0.58 * px_m` (`1.16 px < √2` → aliases!), and `leaf_fs:804` mixes clamped stems toward bright **`ambient * vec3f(.38, .44, .40)`** — making bare twigs glow as bright aliased wire filaments against shaded foliage!

### Mandatory Stage-B Fixes
1. **Replace `spray()` with Wave 2 `cf_cedar_spray` + `cf_redwood_bough` & protect `cam2` lens:**
   - Use `cf_cedar_spray` (`cf_cedar_scale_mask`) and `cf_redwood_bough` (`cf_redwood_needle_mask` — short distinct `1.5–2.5 cm` needles up close!) in both `leaf_fs` and `leaf_shadow_fs`.
   - In `hanging_spray()`, expand `cam2` clearance from `1.25 m → 2.35 m` (lift `x` smoothly and cap spray `size <= 0.68` when `d_cam2 < 3.5 m`) so ZERO oversized blades intrude at `(1140, 100)`.
2. **Eliminate the dark faceted wedge at `(960, 95)`:**
   - Upgrade primary limbs to **6-sided hexagonal tubes (`rs_limb_n(..., 6u, ...)`)**, cut collar flare from `+36% → +14%`, and shade `organ == 14u` with trunk-matched bark albedo + dry grazing sky-sheen (`hp_lit_sheen` / `n_ind`) so branch exits blend organically into the redwood trunk.
3. **Replace `cam1` wire shrubs with lush short-stem foliage & clean anti-aliasing:**
   - Upgrade `salal()` to **`cf_salal_cane`** with `1.35×` larger ovate gull-wing leaves and `25%` shorter bare cane span so dense leaves conceal the stems.
   - Thin/relocate `alder` bare twigs directly behind the right-hand lantern frame (`z ∈ [-2.4, +1.2], x > 0.8`), filling that pocket with full-width serrated `cf_sword_frond` (`teeth = 0.31`) and lush salal.
   - Switch stem widening in `leaf_vs` to **`cf_clamp_stem_width`** (`CF_STEM_MIN_PX = 0.75` → `1.50 px` diameter, zero pixel skips), and in `leaf_fs:804` **DELETE `ambient * vec3f(.38,.44,.40)`** — use **`cf_stem_coverage_lift(rho, cov, dark_wood_fill)`** so far twigs never flash as bright aliased wires!
   - Replace harsh leaf grazing highlights with `cuticle.wgsl` softer satin GGX (`rough >= 0.38`, `aspect = 1.51`) + Beer-Lambert thickness transmission (`0.42 * exp(-vec3f(7.7, 4.15, 11.8)*mm)`).

---

## NS-4: Soft Melted-Clay Lantern, Smooth-Potato Boulders & Zero Warm Light Pool on Moss/Water

### Exact Code Root Causes
- **Melted-clay lantern & potato boulders** (`world_passes.wgsl:122-160, 364-366, 616-628`):
  - `carving()` perturbs smooth lathe rings with low-frequency `grain3(p*19.)` and uses `0.0` facet crispness on the roof + low-contrast `256²` `hp_granite` (`tone ∈ [0.12, 0.19]`) with zero lichen or chisel bevels.
  - Boulders (`k = 1, 2`) have smooth `32×19` spheres (`facet_normal` = `0.08`) + blurry `256²` granite.
- **Zero warm light pool on moss or water (`world_passes.wgsl:370-399`, `water_and_finish.wgsl:168-221`):**
  - On the moss ring around boulder 0 (`r_xz ≈ 0.55 m, d.y ≈ -0.68 m`), `slope * radius = (0.156/0.68)*0.55 = 0.126 < rim (0.295)` → **`escape = 0.0` (`vis = 0.0`)**!
  - Meanwhile `bounce` (`L397`) cuts off completely at `-d.y = 0.42 m`, whereas the boulder moss sits at `-d.y = 0.60..0.85 m` → **`bounce = 0.0` TOO!**
  - And `water_fs` **never evaluates any lantern specular or spill light** at all! Total lantern warmth on moss + water = **`0.000`**!

### Mandatory Stage-B Fixes
1. **Crisp chiseled Pagoda Aji Granite Shrine (`k = 7, 8, 9`):**
   - Project `CHARTS[8] = 96×28` onto `stdlib/sdf/pagoda_roof.wgsl` + `stdlib/sdf/fluted_lock.wgsl` with crisp 45° diagonal hip ribs, sharp eave fascia edges, stepped octagonal plinth bevels (`k=7`), and sharp chamfered firebox posts (`k=9`, `facet_normal = 0.90`).
   - Shade with **`cn_granite(hit, true, 0.18)`** (bush-hammered Aji granite at `512²/1024²`), adding crisp micro-chisel chips, reciprocal `w_proj` mica glints (`surf.flake_n`/`surf.flake_area`), dark rain streaks under the eaves, distinct pale sage-grey **crustose lichen medallions**, and `160` short `5–10 mm` 3D moss tufts (`fibres`) in the roof hip recesses and plinth joints.
2. **Crisp fractured coastal granite boulders (`k = 1, 2`):**
   - Layer `cn_granite(hit, false, 0.58)` oblique finite-patch rock joints + dark fissure AO + mica glints + 3-layer 3D moss cushions (`star_moss` + `bryophyte` + `fibres`) so boulders read as angular glacial granite, never smooth potatoes.
3. **Visible warm golden-amber light pool on moss, ferns, AND creek water (`world_passes.wgsl:370-400` + `water_fs`):**
   - Keep waist bounce subtle (`0.06`, `y ∈ [-0.42, -0.08]`) so the pedestal stays cool Aji granite (ZERO pink return!), AND add physically motivated open-window + firebox-lip scatter onto the surrounding moss collar & ferns (`r_xz ∈ [0.28, 1.65 m]`, `d.y ∈ [-1.05, -0.35 m]`):
     ```wgsl
     let moss_pool = exp(-rr * 1.10) * smoothstep(-.10, .65, n.y)
                     * smoothstep(.24, .46, radius) * smoothstep(-1.10, -.42, d.y)
                     * (1. - smoothstep(-.36, -.12, d.y));
     let power = (direct + bounce + .72 * moss_pool) * flicker() * (1. - smoothstep(1.35, 3.30, sqrt(rr)));
     return vec3f(1.05, 0.56, 0.13) * (power * 2.35);
     ```
   - In `water_fs`, alongside the continuous `planar_mirror` flame reflection, add a warm golden water-surface specular & ripple glint from `NS_FLAME_POS` around boulder 0 (`lan_spec = hp_ggx(n, v, lan_l, h_lan, 0.11, 0.02037) * vec3f(1.05, 0.56, 0.13) * 2.8 / (0.25 + dot(p - NS_FLAME_POS, p - NS_FLAME_POS))`).

---
---

# 2. `Astra-W3-Ravine` (`scenes/ravine_loft/`) — Exact Stage-A Defect Forensics & Mandatory Stage-B Overrides

> **CRITICAL STOP-SHIP WARNING:** `14_wave3_stageB_master_blueprints.md` Pillar RAV-D inherited Stage A's `SUN = (0.2994, 0.7585, -0.5788)`, `gorge_light` 5.3× fill, bright `sky_eval`, and wide `part_gap_tip`. **Apply ALL 4 overrides below FIRST before tuning materials!**

## RAV-1: Dead Key Light + `5.3×` Green Ambient Fill (`ravine_common.wgsl:31, 39-44, 79`, `ravine_loft.loft`)

### Exact Code Root Causes
- **`SUN` behind the falls (`ravine_common.wgsl:31`):** Flipping `SUN` from 4C's `normalize(0.32, 0.84, +0.44)` to `normalize(0.30, 0.76, -0.58)` placed the sun behind the `9.65 m` rear cliff (`z = -17.4`), putting **every camera-facing rock face (`n.z > 0`) in shade** (`dot(n, SUN) < 0`) and blocking direct sun from reaching the `cam2` boulder and east sandbar (`dz/dy = -0.763` hits the rear cliff at `y = 5.26 m`!).
- **`5.3×` ambient fill explosion (`ravine_common.wgsl:40-44`):**
  - 4C had `fill = vec3f(.028,.036,.025)/.18 * (.93+.17*n.y) * (0.38 * (.48+.52*g.opening))` (`= 0.0413` on shaded vertical rock).
  - Stage A dropped `* 0.38`, nearly doubled the vector to `(.052,.054,.036)`, flipped `(.93+.17*n.y)` → `(.86+.24*(1.-n.y))`, and cut the `g.bounce` denominator from `2.12 → 1.05` → **`fill = 0.2191` (`5.3×` higher!)** plus doubled green bounce, wiping out all shadow modeling!

### Mandatory Stage-B Override (Supersedes Pillar RAV-D §1–2)
1. **Restore Raking Cross-Canyon Key Sun (`ravine_common.wgsl:31` + `ravine_loft.loft` `gi` overrides):**
   ```wgsl
   // Raking upper-east-front cross-light: carves hard shadow/light contrast across
   // every boulder ledge and puts crisp sunlit pools on left boulders, moss & east sandbar!
   const SUN   = vec3f(0.3798, 0.8196, 0.4298); // normalize(vec3f(0.38, 0.82, 0.43)), dx/dy = 0.463
   const SOLAR = vec3f(6.60, 5.90, 4.55);
   ```
   - Open east wall flare (`ravine_common.wgsl:79`) from `2.88 + .405*y` → **`2.88 + .49*y`** (matching `dx/dy = 0.463`) so hard sun beams clear the east canyon rim onto the sandbar AND `cam2`'s foreground boulder!
   - Update `ravine_loft.loft` `canopy_bake.wgsl` overrides to match:
     ```loft
     CG_SUN0_X: 0.3798, CG_SUN0_Y: 0.8196, CG_SUN0_Z: 0.4298,
     CG_SUN1_X: -0.18,  CG_SUN1_Y: 0.90,   CG_SUN1_Z: -0.39,
     CG_SUN0_WEIGHT: 0.78, CG_BACKLIT_TRANS: 0.35
     ```
2. **Cut Ambient Fill by `> 4×` back to Deep Sculpted Shadow Contrast (`ravine_common.wgsl:39-44`):**
   ```wgsl
   fn gorge_light(g: CgLight, n: vec3f) -> vec3f {
       // Shaded vertical rock ~0.052 (4.2x below Stage A's 0.219; preserves readable shadows without flatness)
       let fill = vec3f(.024, .028, .025) / .18 * (.82 + .18 * max(n.y, 0.)) * (.32 + .42 * g.opening);
       let b_max = max(g.bounce.r, max(g.bounce.g, g.bounce.b));
       let bounce = g.bounce / (1.65 + .75 * b_max);
       return fill + bounce + .68 * SKY * cg_sky(g, n);
   }
   ```
   - Keep `sandbar_bounce` moderate (`* 2.2` instead of `3.8`, strictly on `p.x > 0.6` facing the sunlit sandbar) so `cam2 top-R` arch soffit stays readable (~4–6% black floor) without flattening the west wall.

---

## RAV-2: Blinding White Paper-Cutout Sky & Vanished Mist Column (`ravine_water_and_post.wgsl:12-18, 206-210, 232-246`, `ravine_common.wgsl:94-98`, `understory.wgsl:79`)

### Exact Code Root Causes
- **Blinding white cutout sky (`ravine_water_and_post.wgsl:206-210`):** `sky_eval` added `SOLAR * (.45*pow(sun_c,10.) + .95*pow(sun_c,48.))` on top of `(.94,.96,.86)`. With `SUN` inside the sky slot, HDR hit `3.0–6.0+` and clipped to solid paper-white, overpowering the waterfall.
- **Bare geometric hole (`ravine_common.wgsl:94-98`, `understory.wgsl:79`):** `part_gap_tip` shoved all 9 framing forks outward `1.55 m` and `understory.wgsl:79` shrank overhead sprays by `1 - 0.85*ap`, erasing all crossing branches.
- **Vanished mist column (`ravine_water_and_post.wgsl:12-18`):** `roof = p.xz + SUN.xz * ((8.4 - p.y) / SUN.y)` moved `6 m` behind the rear cliff (`roof.y ≈ -20` vs `slit` center `-11.8`) when `SUN.z` flipped negative → `bell(8.2/3.1) ≈ 0.0009`, extinguishing the mist shaft completely!

### Mandatory Stage-B Override (Match `fern_bank`'s Misty Gap DNA)
1. **Replace `sky_eval(dir)` with soft atmospheric hazy gap + distant misted mountain ridge (`ravine_water_and_post.wgsl:206-210`):**
   ```wgsl
   fn sky_eval(dir: vec3f) -> vec3f {
       let sun_c = saturate(dot(dir, SUN));
       let ridge_h = .18 + .055 * sin(3.4 * dir.x + .8) + .028 * cos(7.8 * dir.x - 1.2);
       let sky_base = mix(vec3f(.34, .41, .39), vec3f(.26, .37, .48), smoothstep(.08, .68, dir.y));
       let sky = sky_base + vec3f(.28, .26, .19) * pow(sun_c, 6.) + vec3f(.22, .19, .14) * pow(sun_c, 24.);
       let ridge_col = vec3f(.15, .20, .18) + vec3f(.10, .13, .11) * smoothstep(.0, .25, dir.y);
       let ridge_m = 1. - smoothstep(ridge_h - .015, ridge_h + .025, dir.y);
       return mix(sky, ridge_col, ridge_m * .85);
   }
   ```
   *(Never exceeds ~`0.75` sRGB under `agx_display` — the waterfall and sunlit rock reclaim visual hierarchy!)*
2. **Re-cross the sky gap with lacy overhanging branches & vines (`ravine_common.wgsl:94-98`, `understory.wgsl:79`):**
   - Cut `part_gap_tip` lateral push from `1.55*gap` → **`0.62*gap`** and leave 2–3 thin crossing limbs + hanging vines spanning across the upper sky slot; relax `understory.wgsl:79` spray thinning from `1 - 0.85*ap` → `1 - 0.42*ap`.
3. **Restore the luminous mist column above the waterfall (`ravine_water_and_post.wgsl:12-18, 232-246`):**
   - With `SUN = (0.3798, 0.8196, 0.4298)`, `roof.y` above the falls (`z = -16, y = 3..7`) lands directly at `-13.2..-15.3`. Re-center `shaft(p)` at `roof = (0.35, -13.4)` with `(1.45, 2.8)` widths, AND add a vertical waterfall-riser mist plume (`plume = .34 * exp(-dot((p.xz - plunge().xz)/vec2f(1.5, 1.7), (p.xz - plunge().xz)/vec2f(1.5, 1.7)) - max(0., p.y - .3) * .30)`) shadow-tested by `rav_vis(p, UP)` in `moist_air` so a soft sunlit mist column rises cleanly above the plunge pool!

---

## RAV-3: Clay Rock/Moss & Straight Texture Seams on `cam1` `(317, 485)` and `(745, 369)`

### Exact Code Root Cause
- **`ravine_gorge.wgsl:232-249`:** Stage A fed the **discontinuous flat per-triangle normal `n_tri = cross(dpdx(p), dpdy(p))`** directly into `hp_read_biplanar(..., n_tri, ...)` (`L238, 249`) AND moss `cover` (`L242`)! Across every `40×33` sphere triangle edge (and the `u = 0` seam facing `cam1`), triplanar weights `abs(n_tri)^2.5` snap discontinuously — drawing razor-straight seams at `(317, 485)` and `(745, 369)`.

### Mandatory Stage-B Fixes
1. **ZERO `n_tri` in material/moss evaluation:** Always pass the **smooth interpolated surface normal `n`** into `ks_sample_grad`, `cn_karst`, `cn_moss`, and moss `cover`. Let `karst_mesh_bake` (`bedded_rock`), `karst_solid_bake` (`64³` M5 analytic world gradient), `bedrock_joint`, and foreground `trace_relief` (`fp < 0.012 m`) supply all crisp layered fractures and ledges seamlessly!
2. **Dark wet waterline bands + raised 3D moss tufts within `3 m` of `cam1`:**
   - Apply a distinct dark wet splash band (`h < 0.30 m`: albedo darkened `0.38×`, wet glossy `rough = 0.08..0.14`, feathered cleanly over `0..0.025 m` via Wave 2's fixed `ri_wet_shelf`).
   - Dedicate **`40%`** of all 3-layer 3D moss tufts (`star_moss` + `bryophyte` + `fibres`) directly onto **`cam1`'s actual facing quads** (`rock 1` `u ∈ [0.75, 0.95]`, `rock 2` `v ∈ [0.45, 0.72]`, and the `rock 1 → 3` junction at `(337, 484)`), anchored via exact `kmb_eval_anchor`.

---

## RAV-4: `43%` Neon Plastic Green Foliage, Orange-Brown Bamboo & Flat Orange Cutout Fronds

### Exact Code Root Causes
1. **Why bamboo turned orange-brown (`understory.wgsl:21`, `stdlib/botany/gorge_flora.wgsl:624-627`, `ravine_botany.wgsl:193`):**
   - Bamboo culms use `organ == 15u`, which `gorge_flora.wgsl:624` shades with **BROWN WOOD** `albedo = (0.122, 0.071, 0.039)` (`R/G = 1.72`).
   - 4C rescued this with `tint = (.84, 1.83, .68)`. Stage A changed `ravine_botany.wgsl:193` to `tint = (.95, 1.28, .58)` → `wood * tint = (.116, .091, .023)` (**`R > G` = rust/orange-brown bamboo!**).
2. **Why foliage hit `43%` neon plastic green (`ravine_botany.wgsl:197-203`, `gorge_flora.wgsl:617-622`):**
   - `gorge_flora.wgsl` base greens have `G/B = 6.2×` (reaching `~10×` after Beer-Lambert), amplified by `5.3×` green ambient fill, PLUS Stage A's `if dot(n,v)<0 { tint *= (1.26, 1.16, .64); }` (cutting blue another 36%) AND `tint += vec3f(.65, .72, .16) * sss` (`L202` — pure electric-lime addition!).
3. **Why flat orange cutout fronds appear (`ravine_botany.wgsl:195`, `understory.wgsl:101, 130, 146`):**
   - `organ == 16u` multiplies `(.116, .060, .021)` by up to **`vec3f(2.24, 2.31, 1.57)`** (`L195`) on coarse `rs_fold` dry palm/fern triangles!

### Mandatory Stage-B Fixes
1. **Restore crisp sage-green bamboo:** Migrate to `river_bamboo_vertex` with direct culm green albedo **`vec3f(0.055, 0.112, 0.038)`** + pale cream-ochre nodal rings `vec3f(0.17, 0.19, 0.11)` + waxy cuticle gloss `rough = 0.34`. (If any legacy `organ == 15u` remains, override `tint = mix(vec3f(.46, 1.68, .56), vec3f(1.15, 1.80, .95), node)` so `G` strongly dominates `R`!)
2. **Cut foliage saturation in half (`43% → ~18–22%`, matching `fern_bank`):**
   - **DELETE `tint += vec3f(.65, .72, .16) * sss`** (`ravine_botany.wgsl:202`) and cap underside warm shift to `vec3f(1.06, 1.04, 0.86)`!
   - Enforce realistic **species hue & value separation** (`G/B <= 3.2–4.2`, never `6–10×`):
     - *Sword ferns:* cool deep forest olive `(.038, .066, .022) → (.092, .128, .038)`.
     - *Taro / epiphytes:* deep blue-green jade `(.026, .056, .028) → (.052, .088, .038)` with crisp `cuticle.wgsl` satin sheen.
     - *Maidenhair:* soft sage-chartreuse `(.062, .108, .036)` on ebony stalks `(.018, .012, .008)`.
     - *Canopy boughs:* dark shaded woodland green `(.028, .050, .021)` framing the misty gap.
     - *Hero `stream_orchid_vertex`:* `12–16` rose-pink & cream blossom clumps (`(.569,.132,.249) → (.741,.462,.533)`) on `rock 1/2/3` ledges for warm organic contrast.
3. **Eliminate flat orange cutout fronds:** Replace coarse `rs_fold` dry fronds with `epiphytes.wgsl` / serrated `cf_sword_frond`, and tone `organ == 16u` dry foliage down to damp umber-chestnut `tint = mix(vec3f(.56,.48,.38), vec3f(.82,.70,.50), rnd(key+3u))`.
4. **Waterfall & sandbar polish (Opus's "Next in line"):**
   - Replace rectangular curtain with Stage B's volumetric **`plunge.wgsl`** + asymmetric rock-split brink profile (`brink(x)` notch variation) + aerated `plunge_foam` + capillary rings.
   - Replace smooth bare sandbar with Stage B's faceted **`stream_sand()`** + `sphere_occlusion` cobbles + `washed_leaf.wgsl` + 2–3 low fern/driftwood accents along the wet margin.

---

# 3. Quick-Check Verification Gate for Both Stage-B Builders

| Scene | Quantitative & Visual Pass Criteria After Stage B |
|---|---|
| **North Shore (`Astra-W3-NS`)** | 1. Continuous shimmering lantern+flame reflection in `cam0` (`planar_mirror` includes `k=10u`, zero detached flame at `(780,692)`).<br>2. Cool emerald-slate deep channel + clear pebble shallows + visible flow lines.<br>3. Left trunk silhouette visibly notched (`96×48`, `±6–8 cm` flutes), zero black teardrops or vertical seam lines, weathered grey rind + mossy basal buttresses.<br>4. Zero ribbons at `cam2 (1140,100)`, zero dark wedge at `(960,95)`, zero bright aliased wire stems in `cam1`.<br>5. Crisp chiseled Aji pagoda shrine with lichen + unmistakable warm golden light pool on boulder moss & nearby water (zero pink waist!). |
| **Ravine (`Astra-W3-Ravine`)** | 1. Hard raking sunlit pools on left boulders, moss, and east sandbar (`SUN = normalize(0.38,0.82,0.43)`, `gorge_light` fill cut `4.2×`).<br>2. Soft hazy sky + distant ridge (`< 0.78` sRGB, zero paper-white clip) crossed by lacy branches + visible luminous mist column above falls.<br>3. Zero `n_tri` texture seams on `cam1 (317,485)/(745,369)`, layered `bedded_rock` + `64³` M5 karst + dark wet waterline + 3D moss tufts within `3 m` of `cam1`.<br>4. Saturated green area drops `43% → 18–24%`, bamboo restored to crisp sage-green, flat orange cutouts gone, volumetric `plunge.wgsl` + faceted `stream_sand()` sandbar landed. |
