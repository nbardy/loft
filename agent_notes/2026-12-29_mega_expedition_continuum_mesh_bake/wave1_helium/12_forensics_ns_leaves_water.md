# Helium-12 — Scene Forensics: `north_shore_v7`

**Scope:** Read-only code + render forensics on `scenes/north_shore_v7/{world_passes.wgsl,water_and_finish.wgsl,planting.wgsl,site_common.wgsl,north_shore_v7.loft}` and `stdlib/{botany/rooted_sprays.wgsl,materials/habitat_bake.wgsl,materials/river_interface.wgsl,render/shore_resolve.wgsl}`, corroborated against `out/astra_4h_ravine_ns/final_renders/ns_v7_cam{0,1,2}.png`.  
**No code edited; no GPU commands run.**

---

## Summary Table

| # | Symptom | Primary Root Cause | Exact File & Lines |
|---|---------|--------------------|--------------------|
| 1 | Diamond-shaped polygon foreground leaves in `cam2` | 1-quad `rs_diamond` (cedar) inflated **1.74× length / 2.52× width** (half-width `0.15l → 0.217l`, full width `0.434l`!) + 2-quad `rs_fold` (redwood ×1.36, mid-fern ×1.44) hanging in front of `cam2` | `stdlib/botany/rooted_sprays.wgsl:50-63,159,223,249`; `scenes/north_shore_v7/planting.wgsl:107-121,183-188,318-362` |
| 2 | Thin stems breaking into dotted pixels | Sub-pixel physical radii (0.26–4 mm vs 1 px = 3.3 mm at 3 m, 6.6 mm at 6 m) in an **opaque, non-MSAA** pass (`blend: opaque`) with 3-sided `rs_tube` prisms; `sr_aa` rejects depth edges and cannot bridge gaps | `scenes/north_shore_v7/planting.wgsl:59,117,224,254,267,289,295,315,467,486,504`; `stdlib/botany/rooted_sprays.wgsl:64-68,146,209,234,243,253`; `scenes/north_shore_v7/north_shore_v7.loft:67`; `stdlib/render/shore_resolve.wgsl:147-163` |
| 3 | Bare tan upper-right slope in `cam0` (& `cam1`) | Terrain (`k==0`) samples **`hp_sand`** (page 3, linear `0.32–0.63`), mixes warm `duff()` whose needle detail cuts off at `fp>=0.034`, faces sun (`NS_SUN_DIR.x=-0.465`) directly while right-bank tree forks only grow creekward (`RS_PI`), moisture dies off with height, and undergrowth ends/thins on the high right wall (`x=4.5..7.5 m, y=2.5..5.5 m`) | `scenes/north_shore_v7/world_passes.wgsl:215-218,413-416,437-445`; `stdlib/materials/habitat_bake.wgsl:116,181`; `scenes/north_shore_v7/site_common.wgsl:35,134-146,171-189`; `scenes/north_shore_v7/planting.wgsl:26,136-143,304-308,367-384` |
| 4 | Pinkish lantern pedestal & faceted lantern roof in `cam1` | **Pink pedestal:** warm stone albedo `vec3f(1.02,.99,.95)` at ~2× boulder brightness (`tone=.17..24`) + unoccluded red-heavy `bounce` `vec3f(.810,.301,.062)` (R/G=2.7, R/B=13.1) over cool blue sky (`NS_SKY_COL=(.68,.83,1.02)`) → `R >> G ≈ B` (pink/mauve). **Faceted roof:** `solid_vs` blends **76%** toward hard per-triangle `facet_normal()` on `k==7,8` (**94%** on `k==9`), on top of C0 `abs`/`max` hip creases and ±7 mm eave vertex jitter | `scenes/north_shore_v7/world_passes.wgsl:130-141,162,327-333,357,386-390,470-484`; `scenes/north_shore_v7/site_common.wgsl:36-37,194-198` |
| 5 | Dark water swirl / speckle | Identical high-amplitude domain warp `warp = 1.65*curl + 0.56*eddy` (eddy freq `6.8 m⁻¹` ≈ 3 texels on the 5 cm `Wave` grid!) fed into **all 6 wave octaves**, subsampled 2× (`0.10 m`) in `water_vs`; steep swirl normals drive `sr_ssr_hit` binary hit/miss flips (dark trunk vs sky), `ri_caustic` hard `return 0.0` cusps, and `transmit()` dark floor clamp | `scenes/north_shore_v7/water_and_finish.wgsl:40-41,62-68,86,97,139,176-200`; `stdlib/materials/river_interface.wgsl:165,178,191,206`; `stdlib/render/shore_resolve.wgsl:25-99`; `scenes/north_shore_v7/world_passes.wgsl:530` |

---

## (1) Diamond-Shaped Polygon Foreground Leaves in `cam2`

Corroborated in `ns_v7_cam2.png` (top-center overhang directly in front of `cam2` at `eye = (-0.80, 1.68, -0.56)` looking toward `(-0.72, 1.07, -9.6)`).

### Exact Cause Lines
1. **1-quad straight-edged rhombus primitive** — `stdlib/botany/rooted_sprays.wgsl:59-63`:
   ```wgsl
   fn rs_diamond(root:vec3f,tip:vec3f,wing:vec3f,up:vec3f,width:f32,lift:f32,corner:u32) -> RsPoint {
       let d=tip-root; let x=select(0.,2.-f32(corner),(corner&1u)!=0u);
       let s=select(.48,.5*f32(corner),x==0.); let b=width*wing+x*lift*up;
       return RsPoint(mix(root,tip,s)+x*b,rs_unit(cross(rs_unit(d),b)),vec2f(.5+.5*x,s));
   }
   ```
   Four vertices (`s = 0.0, 0.48, 1.0, 0.48`), zero curved edges, flat tented crease down the midrib. Used for every cedar feather at `stdlib/botany/rooted_sprays.wgsl:249`:
   ```wgsl
   return rs_diamond(o,o+l*(dir-.18*y),w,cross(dir,w),.15*l,.07*l,rs_corner(corner));
   ```
   (Also used for tiny boulder moss scales in `rs_moss_leafy` at `stdlib/botany/rooted_sprays.wgsl:188`.)

2. **Extreme width + length blow-up of cedar diamonds** — `scenes/north_shore_v7/planting.wgsl:107-111`:
   ```wgsl
   let base=rs_cedar_spray(d,wing,1.,key,k,vec2f(0)).p;
   let delta=pt.p-base;
   let tip=rs_cedar_spray(d,wing,1.,key,k,vec2f(1)).p;
   pt.p=base+1.74*delta+.78*(delta-pt.uv.y*(tip-base));
   ```
   Because `rs_corner(vec2f(0)) == 0` (`root`), `rs_corner(vec2f(1)) == 2` (`tip`), and the side vertices sit at `s = pt.uv.y = 0.48`, the term `delta - pt.uv.y*(tip-base)` is the **pure lateral + lift vector `±b`**. Adding `0.78 * (±b)` on top of `1.74 * delta` scales:
   - **Length:** `1.74×`
   - **Width & lift:** `1.74 + 0.78 = 2.52×`  
   That widens the base half-width from `0.15*l` (`0.30*l` full width) to **`0.217*l` (`0.434*l` full width)** — fat, razor-straight diamond kites hanging right above `cam2` when instanced at `size ~ 0.93–2.0` (`planting.wgsl:362`).

3. **2-quad straight-edged `rs_fold` diamonds on redwood boughs & mid-range ferns**:
   - Primitive: `stdlib/botany/rooted_sprays.wgsl:50-57` (`fn rs_fold`).
   - Redwood leaflets: `stdlib/botany/rooted_sprays.wgsl:223` (`rs_bough` calls `rs_fold(..., width=.135)`), inflated `1.36×` at `scenes/north_shore_v7/planting.wgsl:121` (`pt.p=base+1.36*(pt.p-base);`), with crown tips reaching `1.44×` (`rooted_sprays.wgsl:221`).
   - Mid-range sword fern pinnae: `stdlib/botany/rooted_sprays.wgsl:159` (`if mid { return rs_fold(..., .21*l, ...); }`), inflated `1.44 * NEAR_BLADE` at `scenes/north_shore_v7/planting.wgsl:183-188`.
   - Note: `planting.wgsl:23` starts lowest `branch_fork` tier at `height = 2.34 + 0.93*rnd`, and `hanging_spray` (`planting.wgsl:318-325`) pitches sprays down by `(.11 - .45*rnd)*RS_Y`, dropping these enlarged diamond polygons straight into `cam2`'s top frame. (By contrast, `alder` and `salal` already use rounded `rs_grid` blades: `planting.wgsl:228-235, 239-244`.)

### Exact Fix Recipe
1. **`scenes/north_shore_v7/planting.wgsl:110`:** Remove the `.78*(delta - pt.uv.y*(tip-base))` lateral inflation (or replace with a slight *narrowing* for conifer sprays), e.g.:
   ```wgsl
   // Slender scale-leaf silhouette instead of 2.52x widened rhombus:
   let axial = pt.uv.y * (tip - base);
   let lateral = delta - axial;
   pt.p = base + 1.38 * axial + 0.72 * lateral;
   ```
   Wait: also reduce `planting.wgsl:121` redwood `1.36 → 1.05` (and consider narrowing `width=.135 → .085` in `rooted_sprays.wgsl:218`) so redwood needles stay feathery rather than spear-shaped diamonds.
2. **`stdlib/botany/rooted_sprays.wgsl:249` (and `223` / `159`):** Replace single-quad `rs_diamond` on `rs_cedar_spray` (and optionally `rs_fold` on foreground `rs_bough` / `rs_mid_frond`) with **at least a 2-span curved `rs_grid` strip** (`pow(sin(pi*s), .65)` taper, zero straight kite corners) **or** apply a procedural serrated/needle **alpha-cutout mask** in `world_passes.wgsl:leaf_fs` using `f.uv` for organs `9u` (cedar), `10u` (redwood), and `1u` (mid-fern) — note: alpha cutout requires `discard` (or alpha-to-coverage) in `leaf_fs` and matching `leaf_shadow_fs`.
   - Zero-vertex-budget fast path (works immediately with current `FloraWrite = 126792` capacity): narrow `planting.wgsl:110` as above **and** add an analytical lance/spray `discard` mask on `f.uv` in `world_passes.wgsl:leaf_fs` for `organ == 9u || organ == 10u`:
     ```wgsl
     let edge = abs(2. * f.uv.x - 1.);
     let prof = pow(max(0., sin(RS_PI * f.uv.y)), 0.72) * (1. - 0.15 * f.uv.y);
     let frill = 0.78 + 0.22 * sin(f.uv.y * 28. + f.attr.x * 12.);
     if (organ == 9u || organ == 10u) && edge > prof * frill { discard; }
     ```
     (Mirrored in `leaf_shadow_fs` so shadows match.)
3. **`scenes/north_shore_v7/planting.wgsl:23,318-325`:** Slightly raise `tier == 0` fork clearance above the creek corridor (or add a gentle `cam2` corridor bias analogous to `bank_site:132`) if overhanging fronds still sit `<1.0 m` from `cam2`'s lens.

---

## (2) Thin Stems Breaking Into Dotted Pixels

Corroborated in `ns_v7_cam0.png` (lower-left bush/fern stems, background vertical twigs) and `ns_v7_cam2.png` (left alder/sapling twigs, right salal/fern stems, dangling vines).

### Exact Cause Lines
1. **Sub-pixel physical radii** — At `cam0` (`tan_half_fov = tan(21.5°) = 0.394`, `site_common.wgsl:55`) and `1280×720`, `1 px = 2 * 0.394 / 720 = 1.09 mm/m`:
   - `3 m` depth → **1 px = 3.3 mm diameter**
   - `6 m` depth → **1 px = 6.6 mm diameter**
   - `10 m` depth → **1 px = 10.9 mm diameter**

   Every stem below these diameters drops between single-sample pixel centers:
   - **Sword fern rachis:** `stdlib/botany/rooted_sprays.wgsl:146` — `len*.0044*(1.-.94*t)` → **0.26 mm tip radius (0.5 mm dia)**
   - **Cedar spray stem:** `stdlib/botany/rooted_sprays.wgsl:234` — `.006*len*(1.-.94*t)` → **0.36 mm tip radius**
   - **Cedar lateral arm:** `stdlib/botany/rooted_sprays.wgsl:243` — `len*.013*(1.-.8*corner.y)` → **2.6 mm tip width** (single flat ribbon, edge-on = 0 px!)
   - **Salal cane:** `stdlib/botany/rooted_sprays.wgsl:253` — `len*vec2f(.010,.0007)` → **0.35 mm tip radius** (even after `planting.wgsl:224` `+.0016-.0008*v` → **1.15 mm**)
   - **Redwood bough stalk:** `stdlib/botany/rooted_sprays.wgsl:209` — `vec2f(.011,.002)` **shrunk to 64%** at `scenes/north_shore_v7/planting.wgsl:117` (`pt.p=axis+.64*(pt.p-axis);`) → **1.28 mm tip radius**
   - **Litter petiole:** `scenes/north_shore_v7/planting.wgsl:486` — `.004-.0028*t` → **1.2 mm tip radius**
   - **Bloom stem:** `scenes/north_shore_v7/planting.wgsl:504` — `.0017` → **1.7 mm radius (3.4 mm dia)**
   - **Vine stem & petiole:** `scenes/north_shore_v7/planting.wgsl:289` (`.006-.004*t` → **2 mm**), line `295` (`.002` → **2 mm**)
   - **Alder arms & main stem:** `scenes/north_shore_v7/planting.wgsl:267` (`.011-.007*s` → **4 mm**), line `254` (`.019-.014*t` → **5 mm**)
   - **Deadfall twigs, sapling leaders, limb tips:** `planting.wgsl:467` (**4.4 mm**), `315` (**6 mm**), `59` (**8 mm**)

2. **3-sided triangular prism tubes** — `stdlib/botany/rooted_sprays.wgsl:64-68` (`rs_tube`) uses only 3 faces around the circumference (`u = (f32(cell%3u)+c.x)/3.`), causing strong view-angle width pulsing (`0.5r..1.0r`).
3. **Opaque, single-sample rasterization + depth-gated `sr_aa`:**
   - `scenes/north_shore_v7/north_shore_v7.loft:67`: `pass botany_pass ... blend: opaque` (no MSAA, no alpha-to-coverage).
   - `stdlib/render/shore_resolve.wgsl:147-163` (`sr_aa`, invoked from `water_and_finish.wgsl:311`): rejects neighbors with range difference `> tol = max(0.015, 0.025*range_c)` (line `151`) and only blends `0.35 * smoothstep(...)`, so isolated dotted stem pixels have `valid == 0` against background and background gap pixels have `valid == 0` against the stem — **gaps can never be filled**. (Comment at `water_and_finish.wgsl:288` confirms: `// One-pixel twigs have no compatible neighbour in the reduced image.`)

### Exact Fix Recipe
1. **Screen-space minimum tube radius clamp in `scenes/north_shore_v7/world_passes.wgsl:587` (`leaf_vs`)** (zero extra geometry, guaranteed continuous ≥1.1 px silhouettes):
   - For stem organs (`let organ = f.tag & 255u; if organ==14u || organ==15u || organ==18u || organ==19u`), compute eye-space pixel size `px_m = 2. * cam.tan_half_fov * z / resolution().y` and radial direction `rad = rs_unit(f.n - dot(f.n, f.axis) * f.axis)`.
   - Compute minimum half-width `r_min = min(0.016, 0.58 * px_m)` (≥1.16 px diameter, capped so far twigs don't bloat into trunks). Where `r_orig < r_min` (stored or derived from `f.attr.z`: remember `planting.wgsl` packs `size.x` / `radius/2.5` in `attr.z`), push `f.p += rad * (r_min - r_orig)` before `project(camera(), f.p)`.
   - *Best visual quality:* also route thin stems through an `alpha` or A2C pass and multiply alpha by `saturate(r_orig / r_drawn)` so 1.2 px clamped distant twigs fade softly instead of darkening to solid black wires; while staying opaque-only, attenuate `rho` slightly by `mix(0.45, 1., saturate(r_orig / r_min))`.
2. **Raise physical taper floors** so close-up stems don't vanish into 0.25 mm hairs:
   - `stdlib/botany/rooted_sprays.wgsl:146` (`rs_sword`): `1. - .94*t` → `1. - .72*t` (floor `1.2 mm` radius)
   - `stdlib/botany/rooted_sprays.wgsl:234` (`rs_cedar_spray`): `1. - .94*t` → `1. - .70*t`
   - `stdlib/botany/rooted_sprays.wgsl:243` (cedar arm): `.013*(1.-.8*corner.y)` → `.016*(1.-.55*corner.y)`
   - `stdlib/botany/rooted_sprays.wgsl:253` (`rs_salal_cane`): `vec2f(.010,.0007)` → `vec2f(.010,.0030)`
   - `scenes/north_shore_v7/planting.wgsl:117`: remove the `.64*` shrink on redwood stalks (keep `1.0×`).
   - `scenes/north_shore_v7/planting.wgsl:289,295,504`: raise min vine/bloom radii to `>= .0035`.

---

## (3) Bare Tan Upper-Right Slope in `cam0` (and `cam1`)

Corroborated in `ns_v7_cam0.png` upper-right and `ns_v7_cam1.png` top-right behind the lantern roof (`x ≈ 4.5..7.5 m, z ≈ -1..-12 m, y ≈ 2.5..5.5 m`).

### Exact Cause Lines
1. **Terrain (`k == 0u`) samples bright beach sand (`hp_sand`, page 3):**
   - `scenes/north_shore_v7/world_passes.wgsl:437`: `let page = select(0u, 3u, k == 0u);`
   - `stdlib/materials/habitat_bake.wgsl:181`: `case 3u: { return mix(vec3f(0.32, 0.228, 0.145), vec3f(0.63, 0.51, 0.34), p); }` (warm tan sand, smooth `ripple` relief from `hp_sand` at line `116`).
2. **Warm, flat `duff()` with needle detail cut off at distance:**
   - `scenes/north_shore_v7/world_passes.wgsl:413-416`:
     ```wgsl
     let body=mix(vec3f(.029,.016,.009),vec3f(.107,.048,.019),stain);
     if fp>=.034 { return body; }
     ```
   - `scenes/north_shore_v7/world_passes.wgsl:442-445`: `humus = duff(f.p.xz, fp) * (.58 + .81 * m.height)` and `m.rough = mix(.86, m.rough, sediment)`. Above the creek (`sediment == 0`), multiplying warm orange-brown `body` by sand `m.height` (`~0.5..0.9` → factor `1.0..1.3`) under direct `NS_SUN_COL = (6.45, 5.8, 4.7)` (`site_common.wgsl:36`) and `1.42×` ACES exposure (`water_and_finish.wgsl:319`) produces a smooth, bright **tan/clay slope** with zero needles (`fp >= 0.034`).
3. **West-facing slope blasted by direct sun because right-bank trees only branch left:**
   - `site_common.wgsl:35`: `NS_SUN_DIR = vec3f(-.46485723, .7747654, -.4285398)` shines directly onto the right-bank west-facing valley wall (`valley()` steepens to `bank*(.36 + .065*bank)` at `site_common.wgsl:171-179`).
   - `scenes/north_shore_v7/planting.wgsl:26`: `let yaw = select(RS_PI, 0., tr.base.x < ns_creek_x(tr.base.z)) + ...` — every right-bank tree directs its main fork **creekward (`-X`, `RS_PI`)**, leaving the steep slope behind trunks `id=6,7,9` (`x = 3.15..4.24`, `site_common.wgsl:182-189`) completely unshaded.
4. **Moss habitat dies out at bank height `y = 2.5..5.5 m`:**
   - `world_passes.wgsl:215-218`: `retain = 0.53` on terrain; the `+0.45` bench boost only covers `vec2f(2.76, -.40)`.
   - `site_common.wgsl:138`: moisture `= .53 + .28 * exp(-.78 * max(h, 0.))` collapses from `0.81` near the water to `0.53` up on the slope, pushing `rs_moss_edge` (`rooted_sprays.wgsl:308`) below threshold so `f.mask.x ≈ 0`.
5. **Sparse/missing foliage on the high right wall (`x = 4.5..7.5 m`):**
   - `planting.wgsl:136-143` (`thicket`): 96 salal clumps / 120 fern clumps spread across 2 banks × 4 layers × `22.85 m` → only ~`1.5–1.9 m` spacing per layer, and `reach` caps around `4.18..5.44 m` (low ground cover can't hide a steep `2.5–5.5 m` cliff wall).
   - `planting.wgsl:304-308` (`leader`): saplings stop at `extra = 1.52 + 2.73*rnd = 4.25 m`.
   - `planting.wgsl:367-384` (`bank_patch`): only patches the low bench (`z = -0.67..0.49`), boulder 16, near rock gardens, and `z = -1.07..-6.51` out to `extra ~ 3–4 m`. No background trees exist past `x = 4.24 m`.

### Exact Fix Recipe
1. **Material (`scenes/north_shore_v7/world_passes.wgsl:413-416, 437-445`):**
   - For dry forest floor (`sediment < 0.5`), blend/switch away from `hp_sand` (page `3u`) toward darker earthy forest soil / karst+moss relief (or darken `duff()` `body` from `(.107,.048,.019)` down to cool deep humus `mix(vec3f(.018,.014,.010), vec3f(.048,.032,.019), stain)` and drop the `(.58 + .81*m.height)` sand multiplier to `(.72 + .42*m.height)`).
   - Keep macroscopic litter/fern-mat mottling active past `fp >= 0.034` (e.g., multi-octave humus + dark root-shadow FBM out to `fp = 0.25`) instead of cutting straight to flat `body`.
2. **Moss (`scenes/north_shore_v7/world_passes.wgsl:215-218` + `site_common.wgsl:138`):**
   - Raise base terrain `retain` from `0.53 → 0.72` (or boost retention on the sunlit upper-right slope), and slow the height moisture decay in `habitat()` (`exp(-.78*max(h,0.)) → exp(-.28*max(h,0.))`) so the shaded/redwood ravine wall retains mossy duff up to `y = 5 m`.
3. **Canopy & slope dressing (`scenes/north_shore_v7/planting.wgsl:26, 304-308, 367-384`):**
   - Allow `tier >= 1` branches (`planting.wgsl:26`) on right-bank trees (`id = 6, 7, 9`) to widen yaw spread outward (e.g., remove creek-only `RS_PI` lock for `tier >= 1`) so foliage shades and screens the upper-right wall.
   - Extend `bank_patch()` / `leader()` saplings to cover `x = 4.5..7.2 m, z = -1.5..-12 m` with a backdrop cluster of ferns, salal, and 2–3 uphill saplings/trunks (and/or slightly lower the steep `bank*(.36+.065*bank)` wall rise in `site_common.wgsl:178` past `bank > 3.0 m`).

---

## (4) Pinkish Lantern Pedestal & Faceted Lantern Roof in `cam1`

Corroborated clearly in `ns_v7_cam1.png`.

### (4a) Pinkish Pedestal — Exact Cause Lines
1. **Warm bright stone albedo contrasted against cool slate boulders:**
   - `scenes/north_shore_v7/world_passes.wgsl:472,481`:
     ```wgsl
     let tone=clamp(.205+.13*(m.height-.5)+.071*chip,.17,.24);
     ...
     m.albedo=mix(vec3f(1.02,.99,.95),vec3f(.76,.84,.56),damp)*tone;
     ```
     R/B = `1.074` (warm beige), and `tone` (`0.17–0.24`) is **~2× brighter** than the boulders' granite page (`~0.099` linear, comment line `463`), which are tinted **cool blue-slate** (`vec3f(.71,.82,.91)`..`vec3f(1.10,1.21,1.30)`, R/B = `0.78–0.85`, line `464`).
   - Line `484` also adds rust-brown `vec3f(.44,.215,.074)` above `y > .527` on the firebox sill.
2. **Unoccluded red-heavy `bounce` + cool blue skylight = dusty pink:**
   - `scenes/north_shore_v7/world_passes.wgsl:386-390` (`ns_lantern_light`):
     ```wgsl
     let edge=vec3f(d.x,0,d.z)*(.285/max(.001,radius))-.15*RS_Y-d;
     let spill=(.24+.76*saturate(dot(n,rs_unit(edge))))/(.18+dot(edge,edge));
     let bounce=.246*spill*smoothstep(.08,.34,-d.y);
     let power=(direct+bounce)*flicker()*(1.-smoothstep(1.12,2.40,sqrt(rr)));
     return vec3f(.810,.301,.062)*power;
     ```
   - `bounce` completely bypasses `vis` (sill/post occlusion) and bathes the entire pedestal (`d.y = -0.34..-0.68`) in **`vec3f(.810, .301, .062)`** (R/G = **2.69**, R/B = **13.06** — very red-orange).
   - Mixed with cool blue sky fill (`NS_SKY_COL = vec3f(.68, .83, 1.02)`, `site_common.wgsl:37`) on the bright warm pedestal (`0.21, 0.20, 0.195`), the lit ratio lands around **`R ≈ 0.195, G ≈ 0.130, B ≈ 0.111`** (`R >> G ≈ B`) — textbook **pink / mauve / salmon** stone under ACES!

### (4b) Faceted Lantern Roof — Exact Cause Lines
1. **76% hard flat per-triangle normal blend on roof & pedestal (94% on posts):**
   - `scenes/north_shore_v7/world_passes.wgsl:327-333`: `fn facet_normal(i, p, n)` computes a discontinuous flat triangle normal from `Rest`.
   - `scenes/north_shore_v7/world_passes.wgsl:357`:
     ```wgsl
     if m.k>=7u && m.k<=9u { n=rs_unit(mix(n,facet_normal(i,p,n),select(.76,.94,m.k==9u))); }
     ```
   - Because `CHARTS[8]` (`site_common.wgsl:197`) is `64 sectors × 18 profile rings` (with radial steps up to **14.2 cm** across `(.450,1.076) → (.308,1.144)` at `world_passes.wgsl:132`), blending **76%** toward flat `facet_normal` exposes **every individual quad diagonal and ring step** on the curved roof and finial in `cam1`!
2. **C0 hip creases & ±7 mm eave vertex jitter:**
   - `scenes/north_shore_v7/world_passes.wgsl:136,140`:
     ```wgsl
     let ridge=1.-abs(2.*fract(2.*a/RS_PI)-1.);
     ...
     ring.x*=mix(1.,.795/max(abs(cos(a)),abs(sin(a))),hip);
     ```
     Both `abs(...)` and `max(abs(cos), abs(sin))` produce razor-sharp C0 kinks with zero corner bevel.
   - `scenes/north_shore_v7/world_passes.wgsl:162`: `chip * select(.003, .007, k==8u && ring.x>.42)` perturbs eave vertices by up to ±7 mm; combined with `76%` `facet_normal`, neighboring eave triangles visibly tilt at different flat angles.

### Exact Fix Recipe
- **Pedestal color (`world_passes.wgsl`):**
  1. Line `481`: cool & match stone to weathered granite: `vec3f(1.02, .99, .95) → vec3f(.86, .90, .93)` and `tone` (line `472`) `.205 → .155` (clamp `.12..19`). Optionally enable subtle moss/lichen retention on `k==7u` (line `215`: `0. → 0.14`).
  2. Line `390`: shift lantern light from red-heavy orange to true candle gold-amber: `vec3f(.810, .301, .062) → vec3f(.95, .52, .12)` so `amber + blue sky` neutralizes to warm cream instead of pink.
  3. Line `388`: cut and localize unoccluded sill bounce: `let bounce = .09 * spill * smoothstep(.08, .20, -d.y) * (1. - smoothstep(.30, .48, -d.y));` so only the stone lip beneath the firebox glows, not the whole pedestal.
- **Roof faceting (`world_passes.wgsl`):**
  1. Line `357`: keep sharp bevels on posts (`k==9u`) if desired, drop `facet_normal` to **`0.0` (smooth vertex normals) on `k==8u`**, and `<= 0.25` on `k==7u`:
     ```wgsl
     if m.k==7u { n=rs_unit(mix(n,facet_normal(i,p,n),.22)); }
     if m.k==9u { n=rs_unit(mix(n,facet_normal(i,p,n),.85)); }
     ```
  2. Line `140`: round the square roof corner with an L8 p-norm instead of `max`:
     ```wgsl
     let sq = pow(pow(abs(cos(a)), 8.) + pow(abs(sin(a)), 8.), 0.125);
     ring.x *= mix(1., .795 / sq, hip);
     ```
     and smooth the hip ridge kink (`ridge = ridge * ridge * (3. - 2. * ridge)` or `cos(2.*a)` basis).
  3. Line `162`: cut vertex `chip` on `k==8u` from `.007 → .002` and keep micro-pitting in the fragment normal/relief map (line `471`).

---

## (5) Dark Water Swirl / Speckle

Corroborated in `ns_v7_cam2.png` bottom-center (distinct grey-blue S-curl/fingerprint swirl right in front of the central mossy boulder `boulder 8`) and `ns_v7_cam0.png` foreground water.

### Exact Cause Lines
1. **High-frequency identical domain warp driving all 6 wave octaves (fingerprint swirls):**
   - `scenes/north_shore_v7/water_and_finish.wgsl:40-41, 62-68`:
     ```wgsl
     let curl=cw_value_noise2(stream*vec2f(2.4,1.3))-.5;
     let eddy=cw_value_noise2(stream*vec2f(6.8,3.4)+vec2f(curl,-.32*t));
     ...
     let warp=1.65*curl+.56*eddy;
     ...
     for(var i=0;i<6;i++) {
         let a=2.39996*f32(i)+.57;
         let k=4.4*exp2(.53*f32(i));
         let phase=k*dot(stream,vec2f(cos(a),sin(a)))+warp-t*sqrt(k*(CW_G+CW_TENSION_OVER_RHO*k*k));
         h+=(.018+.023*cover)*sin(phase)/k;
     }
     ```
   - `Wave` pitch is **`0.05 m`** (`north_shore_v7.loft:20`, Nyquist `k_nyq = 62.8 rad/m`).
   - `eddy` runs at **`6.8 m⁻¹`** (~`15 cm` = only **3 texels per lobe**!) warped by `curl`. Adding `warp = 1.65*curl + 0.56*eddy` (phase swing `> ±1.6 rad`, spatial gradient `|∇warp| ≈ 5–8 rad/m`) **identically to all 6 octaves** bends plane waves into tight **fingerprint vortices / S-swirls**!
   - Even worse, `water_vs` (`water_and_finish.wgsl:86`) subsamples `Wave` at **`2×` stride (`0.10 m`, `k_nyq = 31.4 rad/m`)**, so octaves `i = 4` (`k = 19.1`) and `i = 5` (`k = 27.6`) **alias on the water mesh** while `water_fs` (`ri_eval_field`) cubic-samples the 5 cm grid.
   - Line `68` also doubles amplitude inside wakes (`+.023*cover`).
2. **Dark SSR hit/miss speckle & low downward reflection floor:**
   - `scenes/north_shore_v7/water_and_finish.wgsl:189-196` calling `stdlib/render/shore_resolve.wgsl:25-99` (`sr_ssr_hit`):
     - When swirled wave normals tilt `r = reflect(-v, n)` rapidly across neighboring pixels, `sr_ssr_hit` flips binary confidence (`support` threshold `smoothstep(1.0, 2.0, support)` at `shore_resolve.wgsl:97`) between **dark shadowed tree trunks/banks** and **bright analytic sky (`ns_sky(r)*cg_sky(gi,r)+gi.bounce`)**.
     - `ns_sky` (`water_and_finish.wgsl:76`) drops to dark `vec3f(.043,.082,.084)` for `r.y <= -.025`, and `canopy_floor` (line `196`) is only `vec3f(.018,.038,.034) + .30*sky`, allowing steep ripple faces to turn near-black right beside bright sky reflections.
3. **Hard `return 0.0` black caustic cusps + dark `transmit()` fallback:**
   - `scenes/north_shore_v7/world_passes.wgsl:530` calls `ri_caustic(...)` on submerged rock/bed.
   - `stdlib/materials/river_interface.wgsl:165,178,191,206`: **four early-return `return 0.0` paths** (e.g. `if (w.valid == 0.0 || h <= 0.0 || c <= 0.0 || t.y >= -1e-4) { return 0.0; }` and `if (dot(n_bed, t) >= 0.0) { return 0.0; }`) kill direct sun completely to **pitch black** inside steep eddy-warp cusps where the 2-step Newton solver misses or grazing normal flips sign!
   - `scenes/north_shore_v7/water_and_finish.wgsl:97,139`: when refracted `transmit()` probes miss valid submerged pixels (e.g. steep ripple deflection off-screen or into shadow), `color` falls back to dark `vec3f(.024,.049,.044)` and extinguishes toward `vec3f(.012,.049,.037)`.

### Exact Fix Recipe
1. **Replace identical phase warp with dispersive, band-limited creek ripples (`scenes/north_shore_v7/water_and_finish.wgsl:40-41, 62-68`):**
   - Lower `eddy` frequency (`vec2f(6.8,3.4) → vec2f(3.2,1.9)`), remove `curl` self-warping inside `eddy`, and drastically damp `warp` (`1.65*curl + 0.56*eddy → (0.35*curl + 0.18*eddy)`) with per-octave independent phase offset (not one shared vortex field).
   - Damp wave steepness slightly (`0.018 → 0.011`, `0.023*cover → 0.012*cover`) and attenuate `i == 5` (`k = 27.6`) in the vertex mesh (`water_vs` at `0.10 m` pitch) — or sample `Wave` at `1×` pitch (`0.05 m`) inside the near foreground box so mesh and shading normals agree.
   - Gently clamp `w.grad` amplitude in `water_fs` (`let w_grad = w.grad / (1. + 1.5 * length(w.grad));`) before line `180` to eliminate grazing dark facets on steep wakes.
2. **Prevent black caustic dropouts (`stdlib/materials/river_interface.wgsl:165,178,191,206`):**
   - Change the solver failure / non-convergence early returns (`line 178`, `line 206`) from `return 0.0;` to **`return 1.0;`** (neutral un-focused sunlight — only keep `0.0` when truly self-occluded, `l.y <= 0.0` or `dot(n_bed, t) >= 0.0` where a smooth `smoothstep(-0.08, 0.0, -dot(n_bed, t))` is far cleaner than a binary cut).
3. **Soften SSR hit/miss speckle (`scenes/north_shore_v7/water_and_finish.wgsl:195-196` & `stdlib/render/shore_resolve.wgsl:97`):**
   - Raise `canopy_floor` slightly to match ambient creek GI (`vec3f(.028,.055,.049) + .45*sky`) and soften `hit.a` blend with local ripple curvature/slope (`let calm = 1. - smoothstep(0.08, 0.25, length(w.grad)); let refl_rgb = mix(sky, hit.rgb, hit.a * calm * (.88 - .25*w.air));`) so tight swirling ripples gracefully fall back to smooth canopy GI instead of flickering between black trunks and bright sky.
