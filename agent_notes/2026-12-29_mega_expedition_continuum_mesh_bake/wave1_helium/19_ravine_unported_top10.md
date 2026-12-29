# Helium-19 — Ravine Reference Gap-Equation Audit (Top 10 Unported)

> **Scope:** Cross-audit of [`docs/ravine/{materials,light,optics,water,falls,camera}.md`](../../../docs/ravine/) against current `stdlib/` and [`scenes/ravine_loft/`](../../../scenes/ravine_loft/).  
> **Ranking criterion:** Visual impact on **`cam0`** (wide approach `(-0.10, 1.40, 4.35)` → arch/waterfall/pool), **`cam1`** (low close-up `(0.68, 0.92, 2.05)` → mossy boulders/waterline/fern/cobbles), and **`cam2`** (low pool skimmer `(0.16, 0.25, -5.50)` → pool reflection/waterfall/arch/canopy).

---

## Baseline: Already Ported (Do Not Duplicate)

| Ravine Feature | Loft Status | Exact File | Gap Remaining |
|---|---|---|---|
| M1/M2 planar material atlas (5 pages: karst, bark, moss, sand, gravel) | **Ported (reduced)** | [`habitat_bake.wgsl`](../../../stdlib/materials/habitat_bake.wgsl), [`habitat_pages.wgsl`](../../../stdlib/materials/habitat_pages.wgsl) | 256² (not 1024²); missing L11 leaf tissue, L12 wet cuticle beads/lesions, L14 dual joint/vein seam, L8 oriented faceted gravel, L7 knots/cracks, and M5 3D carbonate solid |
| M6 canopy voxel GI (12-path octant merge) | **Simplified** | [`canopy_bake.wgsl`](../../../stdlib/lighting/canopy_bake.wgsl), [`canopy_grid.wgsl`](../../../stdlib/lighting/canopy_grid.wgsl) | `48×40×96` @ 0.30 m, 1 merge level (vs 3), 9/16 rays (vs 32/72), **1st-moment sky only**. `ravine_eval_canopy_light_2nd` exists **unwired** in [`ravine_canopy.wgsl#L153`](../../../stdlib/lighting/ravine_canopy.wgsl#L153) |
| M20 leaf two-sided Beer transmission & anisotropic cuticle | **Ported (core)** | [`gorge_flora.wgsl`](../../../stdlib/botany/gorge_flora.wgsl), [`rooted_sprays.wgsl`](../../../stdlib/botany/rooted_sprays.wgsl) | Missing droplet beads (L12), 3-opening sky-gap reflections, nested tissue loops (L11), aerial-root/knot bark (L7), and localized window/shaft bounce |
| M11/M18 ripple surface, static meniscus, broad Jacobian caustic | **Ported (core)** | [`river_interface.wgsl`](../../../stdlib/materials/river_interface.wgsl), [`creek_waterfall.wgsl`](../../../stdlib/materials/creek_waterfall.wgsl) | Missing forward atomic caustic folds (M8), regional `inWater` raymarch, floating-leaf meniscus, 2-phase advected foam UVs |
| M23 screen-space water reflection + analytic fall hit | **Ported (SSR only)** | [`shore_resolve.wgsl`](../../../stdlib/render/shore_resolve.wgsl) | Fails offscreen & behind foreground rocks; no planar mirror, no `cliffLight`, no 12-probe corridor |
| M24 temporal AA & film chain | **Missing in ravine** | [`ravine_water_and_post.wgsl#L238`](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L238) | Uses single-frame 4-tap `sr_aa` + fixed `1.08×` ACES only. [`pbr_taa_tonemap.wgsl`](../../../stdlib/render/pbr_taa_tonemap.wgsl) exists for another pipeline and lacks Ravine's parallax/medium/shutter/reproject terms |

---

## Top 10 Unported Equations & Techniques (Ranked by `cam0 / cam1 / cam2` Visual Impact)

### 1. Planar Mirror Reflection Pass + Parallax `mirrorRay`, `cliffLight` & 12-Cube-Probe Corridor
- **Ravine source:** `optics.md` §3.1–3.2 (M22/M23 `mirrorRay`, `cliffLight`, `gorgeLight`, `incidentLight`, `leafImage`, `mirrorSpray`).
- **Why #1:** In **`cam2`** (`y = 0.25 m`, pool fills ~half the frame) and **`cam0`** (central pool mirroring arch bridge, gorge cliffs, waterfall & sky slit), current [`sr_ssr_hit`](../../../stdlib/render/shore_resolve.wgsl#L25) drops to flat `crown + 0.26*g.bounce` whenever the reflected ray leaves the viewport or gets occluded by foreground boulders.
- **Exact equations to port:**
  1. **Planar mirror target** (rendered about `y = 0`) with range-corrected parallax lookup: use stored range `r` (default `13` if empty) minus eye-to-surface distance `t` to project a second point along the reflected ray with Y inverted; clamp UV correction to `±0.25` and fade at borders/behind camera.
  2. **5-tap travel-ratio softness** (`0.38` center + `4 × 0.155` neighbors):
     `footprint = (0.0024 + 0.0043 * R(2.8, 13.2, t)) * path / (path + t)` (aspect-corrected). Slopes blur reflections more when travel happens *after* reflection.
  3. **Near-impact wall fix (`cliffLight`)**: short `1.36 m` sweep comparing world hit vs current view and mirror range; fall back to local probe where both disagree.
  4. **12-probe corridor (`gorgeLight`)**: two sets of 6 cube probes (`128²` RGB+range) reprojected via `d * sqrt(max(0.52 r², r² - b·b)) + b` (min `r = 0.26`, or `9` for sky) so ripples under the low limestone arch reflect the roof accurately.
- **Target:** New `stdlib/render/planar_mirror.wgsl` + mirror pass in `scenes/ravine_loft/ravine_loft.loft`.
- **Impact:** **cam0: Critical · cam1: High · cam2: Critical.**

---

### 2. M6 6-Slab 2nd-Moment Sky-Opening Tensor + 3-Level Merge + Live Sun/Whitewater Injection (`& shaftLight`)
- **Ravine source:** `light.md` §1.1–1.3 (M6 `inject`, `mergeCells`, `returnLight`, `gather`, M20 `ambient`, `angular`) and §2.2 (`shaftLight`/`windowLight`).
- **Why #2:** Drives **all** indirect color and contrast on every rock, moss bank, arch overhang, and blade across `cam0/cam1/cam2`. Current [`canopy_bake.wgsl`](../../../stdlib/lighting/canopy_bake.wgsl) only stores 1st-moment `Opening` (`0.5*opening + dot(n, moment)`), 1 coarse merge level, 9/16 rays, no near/far opening separation (`N` vs `O`), no sand-return bounce, and no waterfall emission trajectory. Worse, `ravine_eval_canopy_light_2nd` already exists unused in [`ravine_canopy.wgsl#L153`](../../../stdlib/lighting/ravine_canopy.wgsl#L153).
- **Exact equations to port:**
  1. **6-slab RGBA16F output** (scaled grid, e.g. `64×64×192` or full `80×88×272` @ `0.2 m`, 3-level 12-path octant merge):
     - Slab 0: `(5.91⟨L⟩, 0.6 O + 0.4 N)` where `O = 4⟨V d_y⟩`, `N = 4⟨T_near max(0, d_y)⟩`
     - Slab 1: `(0.5 + 0.5 D, O)` where `D = ⟨V d⟩ / max(M, 0.0001/72)`
     - Slabs 2–4: `(5.91⟨L d_i⟩, 2⟨V d_i d_j⟩)` for `XY, XZ, YZ`
     - Slab 5: `(⟨V (d_x², d_y², d_z²)⟩, M)` where `M = ⟨V⟩`
  2. **Receiver evaluation (`M20 ambient`):**
     - `I = M(0.375 + 2 n·D) + 1.875 nᵀ Q n` → `vis = max(0.068 M, I) / (1 + 0.86 max(0, I))`
     - Recover `N = sat(2.5 * (slab0.a - 0.6 O))` so leaves under a local gap with closed canopy beyond still receive diffuse sky.
     - Directional bounce: `max(0.116 B₀, B₀ + 1.79 (n_x B₁ + n_y B₂ + n_z B₃))`.
  3. **Direct injection upgrades:** wall-normal shadow offset `94W mm` (`W = S(.39,.93,|∇α|) S(.34,.89,α)`), warm sand-return `(1.14, .939, .657)` near `y ∈ [-0.20, 0.61]`, and ballistic whitewater emission curve (`age = (√(.0441 + 19.62 drop) - .21)/9.81`).
  4. **Bonus (§2.2):** 6 localized `shaftLight`/`windowLight` depth layers with aperture masks and `S(13.31,6.17,d) S(.43,3.98,d)/(.41 + .0132 d²)` falloff for illuminated air/sand bounce.
- **Target:** Upgrade `stdlib/lighting/canopy_bake.wgsl` + `canopy_grid.wgsl` to 6 slabs (and wire `ravine_eval_canopy_light_2nd`).
- **Impact:** **cam0: Critical · cam1: High · cam2: Critical.**

---

### 3. M20 Relief Self-Shadowing (`rockHorizon`) + Weeping-Wall Area-Strip Reflection (`wetWall`)
- **Ravine source:** `light.md` §3.1 (M20 `rockHorizon`, `specular`, `wetWall`, `shadeRock`, `drainage`).
- **Why #3:** Immediately separates CGI-flat lit cliff faces from photographed wet karst rock in **`cam1`** (foreground boulders/crevices) and **`cam0`/`cam2`** (wet flanking gorge walls beside the waterfall). Currently [`solid_fs`](../../../scenes/ravine_loft/ravine_gorge.wgsl#L288) only checks macro `SunShadow` + `hp_lit`—zero micro-horizon shadowing from relief height, zero curved waterfall reflection on wet walls.
- **Exact equations to port:**
  1. **`rockHorizon` diffuse & sun self-occlusion:** sample relief height in 4 tangent directions at radius `0.369` with `0.172` lift (diffuse floor `1 - 4 × 0.071 = 0.716`), plus **9 steps toward `SUN`** tracking max excess height above the ray (removes up to `0.821` of direct solar beam!).
  2. **`wetWall` waterfall area-light reflection:** for reflected ray distance `t`, curved-sheet width `w`, and perpendicular miss `b`:
     `L_strip = w * exp(-b² / C) / sqrt(C)`, `C = (roughness * t)² + w²`.
     Runoff reduces `roughness` from `0.218 → 0.067` and dims substrate up to `44.6%`.
  3. **Bounded GGX + dual sky-opening gloss:** `min(1.7, F r⁴ / (4 D² max(0.15, n·v)))` with moss suppressing solar gloss up to `89%`; broad/narrow opening powers `5` and `23` plus water-facing sky power `17`.
- **Target:** Add to `stdlib/materials/habitat_pages.wgsl` + call in `scenes/ravine_loft/ravine_gorge.wgsl`.
- **Impact:** **cam0: High · cam1: Critical · cam2: High.**

---

### 4. M14/M22 Optical-Thickness Waterfall Sheet, Fixed-Time Fold Normals & Clear-Spray Ligaments
- **Ravine source:** `falls.md` §1.2–1.3, §2.2, §3.2–3.3 and `optics.md` §5 (`foldSheet`, `sheetNormal`, `filmThickness`, `transmit`, `clearSpray`, `dispersed`).
- **Why #4:** The waterfall is the focal centerpiece of **`cam0`** and **`cam2`**. Right now [`veil()`](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L73) evaluates 2D `cw_value_noise2` on a flat 32×64 ribbon—no real ballistic sheet thickness, no near/far light attenuation through overlapping folds, no screen-space thinning tears, no refracted droplets/ligaments.
- **Exact equations to port:**
  1. **Ballistic column depth & fixed-time fold normal:**
     `H(a) = q / sqrt(w² + (0.21 + 9.81 a)²)` along drop `0.21a + 4.905a²`. Normal differentiates **at one instant** (`±0.0087` transverse, `±5.8 ms` age) so overlapping folds catch raking highlights.
  2. **Screen-space local thinning:**
     `T = min(1.37, S * W * s * |det ∂(x,a)/∂(i,j)| / max(1e-14, |∂ᵢp × ∂ⱼp|))`, discarding `< 0.018` to tear open authentic lacy windows in falling sheets.
  3. **Sheared optical-thickness volume (`M14 transmit`):** `64×192×48` storing `(e^-1.56 N, √d_c, e^-1.46 F, 1 - e^-0.47(N+F))` (near/far depth + churned density) plus `192×64×128` overhead fan shadow (`e^-2.51 A`) so thin sunlit edges glow while the thick core turns shadowed and dense.
  4. **Clear-spray cylindrical ligament optics (`optics.md` §5):** ray turn `2(i - j)` via angle-free trig, incoherent two-interface Fresnel `2F / (1 + F)` (~`0.040` at normal incidence), visibility `1 - exp(-1.36 * density)`.
- **Target:** Extend `stdlib/domains/plunge.wgsl` + replace `fall_vs`/`fall_fs`/`veil()` in `scenes/ravine_loft/ravine_water_and_post.wgsl`.
- **Impact:** **cam0: High · cam1: Low · cam2: Critical.**

---

### 5. M5 3D Carbonate Solid Volume (`64³`–`128³`) for Seamless 3D Karst Cuts
- **Ravine source:** `materials.md` §3.2 (M5 3D 27-neighbor Worley + mineral bake + 8-voxel mip reduce).
- **Why #5:** Replaces flat 2D repeating `habitat_pages` biplanar projections on sheer cliffs, rounded boulders, and the curved arch bridge across **`cam0/cam1/cam2`**. Eliminates visible 1.024 m tiling seams and allows **true 3D tangent/view/light offset sampling** for `rockHorizon` (#3) and parallax cracks. Note: baking `128³` on load and keeping its 8-voxel-reduced `64³` (or baking `64³` directly, 262k voxels ≈ 1 MiB RGBA8!) fits cleanly in a Loft `on load` compute pass.
- **Exact equations to port:**
  1. Smooth wrapped 3D vectors `B, F, S` (periods `4, 21, 69`, `F` offset `0.572`), warped coordinate `u = p + 0.054 B + 0.012 F + 0.0038 S`.
  2. 27-neighbor 3D Worley crystals `V` (`9` cells across `u`) and shards `A` (`31` cells across `u + 0.006 F.zyx`, sites at `0.135 + 0.73 seed`).
  3. **Coupled open-joint ↔ filled-vein duality:**
     ```text
     fault = 1 - R(.001,.062,V.gap)     split = fault * R(.142,.79,V.w)
     fill  = split * R(.438,.611,B.z)   joint = split - fill
     cement = 1 - R(.032,.279,A.gap)    D = R(.348,.62, .56 B.y + .29 F.y + .15 S.y)
     pore = (1 - R(.14,.493,A.dist)) * R(.68,.931,A.w) * D
     quartz = R(.671,.923,A.z) * (1 - cement)
     I = 0.56 quartz + 0.59 fill
     R = fabric - 0.35 joint - 0.12 cement*D - 0.54 pore + 0.159 I
     G = 1 - 0.79 pore - 0.64 joint - 0.39 cement*D
     ```
     Filling a split swings relief by `0.35 + 0.159 × 0.59 = 0.44381` and cavity visibility by `0.64` seamlessly in 3D.
- **Target:** New `stdlib/materials/carbonate_solid.wgsl` (compute bake + 3D atlas reader + mip reduce) wired into `ravine_gorge.wgsl`.
- **Impact:** **cam0: High · cam1: Critical · cam2: High.**

---

### 6. M20 Botanical Detail Gaps: Wet Cuticle Droplet Caps (L12), Nested Vein Relief (L11), 3-Opening Specular & Bark Cracks/Knots (L7)
- **Ravine source:** `materials.md` §1.1, §2.4 (L7 timber, L11 tissue, L12 wet cuticle) and `light.md` §3.2 (M20 `leafColor`, `cuticle`).
- **Why #6:** Note that [`gorge_flora.wgsl`](../../../stdlib/botany/gorge_flora.wgsl) **already** ports core Beer-law backlit transmission (`max(.061, .86 - .36τ)`), forward scatter (`sat(-v·l)⁵`), and anisotropic cuticle GGX (`4.46, 1.734`). What is **still missing** shows up strongly in **`cam1`** close-up blades/moss/roots and **`cam0`/`cam2`** canopy highlights:
  1. **M1 Layer 12 wet cuticle droplet beads & lesions:** spherical caps `sqrt(max(0, 1 - d²/r²))` with cubic-skewed radius `r = 0.067 + 0.169 seed³` (so most droplets stay tiny while rare large beads catch razor-bright sun/sky glints), plus wobbly lesion sites.
  2. **M1 Layer 11 nested vein loops (37 & 93):** attenuate fine veins near primary veins via `R(0.012, 0.22, coarseGap)` (`.533` gate to vein, `.105` vein to relief) so veins stay legible at crossings and perturb specular normals.
  3. **M20 3-opening sky-gap reflection sampling:** palm, bamboo, and fern sample 3 canopy opening directions spaced `4.68 m` along Z, creating long wet sky ribbons across arched fronds.
  4. **M1 Layer 7 timber/aerial-root bark cracks, knots & torn patches:** replace pure-sine `rs_bark_fibers` with warped knots/cracks (14 cells) where a torn patch removes `0.12` groove height and up to `79%` fibre value—plus moss-collar wrapping on overhanging roots/limbs.
- **Target:** Extend `stdlib/botany/gorge_flora.wgsl` + `rooted_sprays.wgsl` (`rs_bark_fibers`) + `ravine_botany.wgsl`.
- **Impact:** **cam0: Medium-High · cam1: Critical · cam2: High.**

---

### 7. M24 Temporal AA + Rotation-Invariant Parallax, 5-Tap Catmull-Rom Reprojection & Parcel Shutter Blur
- **Ravine source:** `camera.md` §2.1–2.3, §3.1–3.3 (M24 `temporal`, `reproject`, `shutter`, `jetBlur`, `crossing`).
- **Why #7:** Subpixel fern pinnae, moss shoots, ripple glints, and lacy waterfall threads shimmer/alias heavily under single-frame 4-tap [`sr_aa`](../../../stdlib/render/shore_resolve.wgsl#L146). Adding Ravine's exact motion/history pipeline buys dramatic edge clarity and temporal stability across **all three cameras** (and enables sub-pixel super-resolution / jittered sampling).
- **Exact equations to port:**
  1. **5-tap Catmull-Rom bilinear reproject** (moving solid pixels): per-axis `t = 0.704 f(1 - f)`, omit 4 outer corners, renormalize by `1 - tₓ tᵧ`, floor RGB at `0.302 × center`.
  2. **4-neighbor extrema clamp:** expand by `+0.34` (land) or `+0.26` (water/jet) `+ 0.0014`; invalidate on **medium sign flip** (negative alpha = underwater) or border/clip-W failure.
  3. **Rotation-invariant parallax check:** compare `q` to infinite-distance reprojection `q∞` (W=0):
     `parallax = H |q - q∞| * |1 - d / max(r, 0.038)|`.
     Land agreement = `max(S(.17, .011, err), 0.98 * S(1.09, .051, parallax))` — prevents ghosting AND protects thin twigs against sky during camera rotation!
  4. **Half-texel phase-loss damping:** `loss = sat(3.21 Σ fᵢ(1 - fᵢ)) * S(.03, .31, m)` avoids softening static texture during slow pans.
  5. **Velocity-projected shutter blur (`jetBlur`):** 12 jittered taps (`1 - 2.4 f²`) over `0.94–1.76 ms` (capped `37 px`) for fast waterfall filaments.
- **Target:** New `stdlib/post/ravine_taa.wgsl` wired into `scenes/ravine_loft/ravine_loft.loft` between `mist_pass` and `finish_pass`.
- **Impact:** **cam0: High · cam1: High · cam2: High (Critical in motion).**

---

### 8. M8 Forward Atomic-Deposit Caustic Atlas + 10-Step Regional `inWater` Volume Scattering
- **Ravine source:** `optics.md` §1.3–1.4 (M8 `deposit`, `exposeLayer`) and §2.3 (M23 `inWater`).
- **Why #8:** Current [`ri_caustic`](../../../stdlib/materials/river_interface.wgsl#L161) evaluates only a local Jacobian inverse (`1/√(det² + s²)`), so overlapping wave-focus folds **cannot add together** into crisp bright caustic webs. Meanwhile [`transmitted`](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L112) uses a flat single-color Beer-Lambert curve—losing Ravine's signature contrast between **warm amber sunlit right-bank shallows** and **deep emerald-jade pool center**.
- **Exact equations to port:**
  1. **Sum-preserving forward packet scatter (`M8 deposit`):** launch `768² × 2` rays (4 per cell over 2 tiles: `4 m` inner & `9.6 m` outer) across 16 depth planes (`0.21875 m` spacing). Split integer flux `Q = round(1024 * flux)` across 4 cells via `D = round(Q y)`, `U = Q - D`, `A = round(U(1 - x))`, `B = round(D(1 - x))` → `(A, U-A, B, D-B)` with `atomicAdd`.
  2. **Depth-widening solar-disk blur (`exposeLayer`):** separable 3×3 outer product `[a, 1 - 2a, a]` with `a = min(0.319, 0.089 + c h²)` (`c = 0.023` inner, `0.0084` outer), divided by `4096`.
  3. **10-step `inWater` raymarch** (up to `4.81 m`, spatial-hash jittered): regional shoal/silt extinction `T = exp(-t [(.811, .472, .73) + (.217, .431, .268) silt])`, telescoping diffuse weights `exp(-σ i Δ)(1 - exp(-σ Δ))`, and anisotropic phase `.391 / (1.13 - 0.73 μ)^1.5 + 0.29(1 + μ²)`.
- **Target:** New `stdlib/lighting/caustic_deposit.wgsl` + upgrade `transmitted()` in `scenes/ravine_loft/ravine_water_and_post.wgsl`.
- **Impact:** **cam0: High · cam1: Critical · cam2: Medium.**

---

### 9. M20 Two-Band PCSS Canopy Shadows (`sunDisk`, 60-tap contact + blocker search)
- **Ravine source:** `light.md` §2.1 (M20 `sunDisk`).
- **Why #9:** Current [`rav_vis`](../../../scenes/ravine_loft/ravine_gorge.wgsl) (in `ravine_common.wgsl#L93`) uses a fixed 3×3 quadratic B-spline filter—giving boulders, stems, and high canopy leaves the exact same blur width. PCSS locks sharp dark contact shadows at rock-to-sand/moss bases while softening overhead canopy dapples dramatically across sunlit rocks and the beach in **`cam0/cam1/cam2`**.
- **Exact equations to port (using `SunShadow`):**
  1. **Contact band:** offset `11 mm` along normal (`-0.000067` map bias), test 4 rotated taps (`5.35 mm` radius) at `z` and `z - 1.42/63`. `contact = 1 - (vis_shallow - vis_z)`. Early-out when `< 0.0001`.
  2. **Multi-depth blocker search:** 8 spiral taps within `39.1 mm` × 3 depths (`split`, `+3.63 m`, `+8.51 m`) → fractional counts at representative distances `1.81, 6.14, 11.38 m`, stabilized by prior `0.72` samples at `7.1 m`.
  3. **Variable-radius PCF:** `radius = (d_blocker + 1.42) * 0.00465` rad projected by shadow spans (`32 m × 56 m` or Loft's `30 m × 30 m`), averaged over 28 spiral comparisons × `contact`.
- **Target:** Replace/upgrade `rav_vis()` in `scenes/ravine_loft/ravine_common.wgsl` (shared `stdlib/lighting/pcss_canopy.wgsl`).
- **Impact:** **cam0: High · cam1: High · cam2: Medium.**

---

### 10. M23/M4 Moment-Occluded Volumetric Sunbeams, `96³` Mist Turbulence, Bilateral Resolve & SSAO
- **Ravine source:** `light.md` §4.2–4.3 (M23 `volume`, `ambientOcclusion`, `aerialPerspective`) and `materials.md` §3.1 (M4 `96³` turbulence).
- **Why #10:** Current [`mist_fs`](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L204) marches 24 **unjittered** steps through smooth analytic `bell()` slits with **no** live shadow-map visibility, **no** 3D turbulence wisps, **no** depth-moment `tanh` occlusion behind the arch/foliage, and **no** screen-space AO. Note that `ravine_apply_aerial_mist` already exists unused in [`ravine_canopy.wgsl#L317`](../../../stdlib/lighting/ravine_canopy.wgsl#L317).
- **Exact equations to port:**
  1. **`M4` `96³` curl-warped turbulence volume** (`on load`): lattice `5/10/20/40` weights `.51/.275/.145/.07`, warp `q = p + 0.263(a, b, c)`, 4th channel `.64 B(q) + .245 N(q, 18) + .115 N(p, 46)`.
  2. **48-step interleaved march** (`hash + 0.618034 * frame`) sampling the live `SunShadow` map + `M4` volume, midpoint scatter `a exp(-τ - b/2)(1 + b²/24)`, accumulating green-weighted depth moments `(m1, m2)`.
  3. **Moment-based `tanh` clipping & `3×3` bilateral resolve:** clip beam radiance & optical depth before the hit via `tanh(0.807 x)` (blended to linear fraction over spread `[0.195, 0.281]`), then bilateral weights `exp(-1.064 d²) / (1 + gap²)` normalized by `0.074 + 0.096 t`.
  4. **9-tap rotating SSAO:** radius `min(0.52, 0.085 t)`, attenuation `exp(-0.381 * occlusion)` for crisp rock/fern/branch grounding.
- **Target:** Add `M4` bake + upgrade `mist_pass`/`finish_pass` in `scenes/ravine_loft/ravine_water_and_post.wgsl` (calling `ravine_apply_aerial_mist`).
- **Impact:** **cam0: High · cam1: Medium · cam2: High.**

---

## High-ROI Runner-Ups (Not in Top 10, Easy / Specialized Wins)

| Item | Doc Ref | Why Worth Doing Next |
|---|---|---|
| **M25 Auto-Exposure Meter + M24 Film Grade/Bloom/Local Contrast** | `camera.md` §4, §6 | Very small (~60 LOC), affects 100% of pixels: `log₂ Y ∈ [-7.2, .96]` + highlight area `S(.73,2,Y)` (`4.71/s` down, `1.84/s` up), local contrast `2^(1.197(C-R)/(.008+R+C))`, 9-tap spiral bloom `2 + 39(i/9)²`, vignette `1.09 - .089|2uv-1|²`, per-medium gains `(1.03,.98,1.06) → (1.121,1.083,1.019)`, chroma `.932-.886`, ±`.006` dither |
| **M1 L14 Open-Joint/Raised-Vein Seam + L8 Faceted Oriented Gravel** | `materials.md` §2.1–2.2 | Upgrades 2D material fallback: `height = deposit + .18 vein - .26 joint` (`0.44` swing), beveled pebbles `r = max(length(u,s)(.78+.23 shape.y), |.69u+.48s|, |s|)` |
| **M22 Floating-Leaf Capillary Meniscus + M7 Shore Occlusion** | `water.md` §2.3, §6.2 | Scale-invariant meniscus `(l_c / w) exp(-d / w)` (`w = l_c + 0.41p`), wet shore darkening `exp(-2.39 B_broad - 1.11 B_contact)` |
| **M24 Underwater Port Meniscus, Running Film & Foam Defocus (`portCircle`)** | `camera.md` §5 | Needed only when adding underwater/waterline cameras (`y ≈ 0`) beyond `cam0/cam1/cam2` |
| **M7–M19 Coupled Dynamic SWE, Surge, Plume Pressure Solve, Bubbles & Drop Rings** | `water.md` §2–5, `falls.md` §2–7 | Huge for **animation/time evolution**; lower ROI for static stills of `cam0/cam1/cam2` compared to optical/lighting gaps #1–#10 |

---

## Suggested Implementation Order (Wave-2 Packaging)
1. **Quick global wins (single pass each):** #3 (`rockHorizon` + `wetWall`), #9 (`sunDisk` PCSS), Runner-up M24/M25 film/meter.
2. **Hero light & reflections (transform `cam0`/`cam2`):** #1 (planar mirror + `mirrorRay`/`gorgeLight`), #2 (M6 6-slab 2nd-moment sky tensor), #10 (M4/M23 moment-occluded shafts + SSAO).
3. **Hero close-up & surface fidelity (transform `cam1` + arch/falls):** #5 (M5 `64³`–`128³` carbonate solid), #6 (L12 droplets + L11 veins + 3-opening spec + L7 bark), #4 (M14/M22 volumetric waterfall sheet + clear spray), #8 (M8 atomic caustics + `inWater`), #7 (M24 TAA + shutter).
