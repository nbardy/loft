# Helium-14 — Scene Forensics: `ravine_loft` Canopy Over-Closure, Missing Backlit Gap & `cam2` Dark Right Third

**Scope:** Read-only forensic audit of `scenes/ravine_loft/{ravine_common.wgsl,ravine_gorge.wgsl,ravine_botany.wgsl,understory.wgsl,ravine_water_and_post.wgsl}` and `stdlib/{lighting/canopy_bake.wgsl,lighting/canopy_grid.wgsl,botany/gorge_flora.wgsl,materials/habitat_pages.wgsl}`, cross-checked against 4B vs 4C `1280×720` renders (`out/astra_4h_ravine_ns/{epoch_4b/renders,final_renders}/ravine_loft_cam*.png`) and `docs/ravine/figures/approach.webp`. No code edited, no GPU commands run.

---

## Executive Summary

1. **Epoch 4C did NOT get darker because of `gorge_light()` shadow fill** (`fill` actually rose from `0.28*(0.40+0.60*op)` in 4B to `0.38*(0.48+0.52*op)` in 4C, and `cam0` `top-L/top-R/bot-R` all brightened `+0.003` to `+0.005`). Instead, **97.3% of the `cam0` luminance drop (`0.2373 → 0.2153`, `Δ = −0.0220`)** came from two deliberate 4C color/botany overrides:
   - **`mid-L` (`ΔL = −0.085`, `ΔRGB = −0.091, −0.088, −0.038`) + `bot-L` (`ΔL = −0.089`, `ΔRGB = −0.091, −0.095, −0.020`)** — **88% of the drop**, caused by `organ==2u||3u` broadleaf plants occluding sunlit 4B moss while applying a **teal-blue multiplier `vec3f(0.52, 0.79, 1.39)`**, `moss_tint(t)` driving shadow moss to **`vec3f(0.40, 0.72, 1.62)`** (4.05× B/R ratio!), and backlit leaf undersides multiplied by **`vec3f(1.13, 1.03, 1.51)`**. `left-2/3-bot` emerald exploded **4.1× (`9.4% → 38.4%`, baseline `1.0%`)**!
   - **`mid-C` (`ΔL = −0.019`, `ΔRGB = −0.030, −0.016, −0.008`)** — **10% of the drop**, from cooling `scatter(f)` to grey-cyan (`vec3f(0.84, 0.95, 0.92)*f.x`) and shrinking the warm core `f.y`.
   - **`cam2` near-black (`13.55% → 15.09%`)** rose because rounding `rock(6)` with the 4-norm (`ravine_gorge.wgsl:164`) dropped its sunlit upper shoulder out of **`top-L` (`ΔL = −0.134`, `26.0%` black)**, while **`cam2`'s right third (`x ≥ 853 px`) was already crushed in both 4B (`L=0.126`, `22.7%` black) and 4C (`L=0.132`, `21.3%` black)**.
2. **`cam0` has NO glowing canopy gap or backlit foliage** for **four independent mathematical reasons**:
   - **Sun is behind the camera (`SUN.z = +0.4396` while `cam0` looks toward `−Z`)** → `-dot(v, SUN) = dot(ray_dir, SUN)` is **`−0.0676` to `+0.0210`** across the entire gap! Both `gf_leaf_light`'s forward-scatter lobe `pow(sat(-dot(v, SUN)), 5.0)` **and** `sky_fs`'s solar bloom `0.20*SOLAR*pow(sat(dot(dir, SUN)), 24.0)` evaluate to **literally `0.000000`**!
   - **All 18 tips of the 9 sightline-closing forks (`fork_at(0..8)`)** tile across `cam0` `px ∈ [480, 695], y ∈ [17, 134]` (`u ∈ [0.375, 0.543], v ∈ [0.024, 0.186]`), sealing the upper-center slot with `crown()` boughs + `448` extra spray instances (`understory.wgsl:64-67`) + `2.4×` denser `canopy_voxel()` green spheres (`0.24` vs `0.09`).
   - **`wall()`'s `brow` pinch** pulls the upper west canyon wall inward from `x = −2.70` to `x = −1.56` at `z = −11.75, y ≥ 6.5`.
   - **Underside leaf tint** (`vec3f(1.13, 1.03, 1.51)`) actively kills warm chlorophyll transmission on any backlit underside.
3. **`cam2`'s dark right third (`top-R: L=0.051, 40.2% < 3%`; `mid-R: L=0.123, 23.7% < 3%`)** is the **east wall recess (`x ∈ [2.0, 5.4], y ∈ [0.0, 3.5], z ∈ [−10.7, −17.4]`) underneath the stone bridge soffit (`spine(t)`, `t ∈ [0.5, 1.0]`)**, starved by:
   - `gorge_light()` dividing `g.bounce` by **`(2.12 + max(g.bounce))`** — cutting indirect bounce **2.12×–3.12×** and completely canceling `cg_gather`'s `2.0–2.4×` multi-scatter recirculation gain (`12/(5+sat(mean.a))`)!
   - `cg_return()` using hardcoded mismatched `suns[]` where `suns[1] = norm(−0.38, 0.82, −0.42)` points away from the sunlit east sandbar (`bar` at `z ≈ −13.65, x ∈ [1.5, 4.5]`), halving direct solar bounce exiting the bright sandbar right beneath the dark bridge soffit.
   - Green-biased, dim shadow fill (`vec3f(0.030, 0.039, 0.027)` linear at `opening=0.05`) + `0.42×` wet albedo darkening (`hp_lit`).

---

## 1. Exact Forensics: Why Epoch 4C Got Darker & Cooler

### 1.1 Measured 4B → 4C 3×3 Regional Delta (`1280×720` PNGs)

| Camera | Metric / Region | Epoch 4B | Epoch 4C | Delta (`4C − 4B`) | Root Cause |
|---|---|---:|---:|---:|---|
| **`cam0`** | Global Mean Luma | `0.2373` | `0.2153` | **`−0.0220`** | 88% `mid-L`+`bot-L`, 10% `mid-C` |
| **`cam0`** | Global Mean RGB | `(0.1945, 0.2619, 0.1194)` | `(0.1693, 0.2393, 0.1127)` | **`(−0.0252, −0.0226, −0.0067)`** | **3.8× more Red lost than Blue!** |
| **`cam0`** | `top-L` / `top-R` / `bot-R` | — | — | `+0.004 / +0.005 / +0.003` | Proves `gorge_light` fill rose slightly |
| **`cam0`** | **`mid-L`** (`x:0–426, y:240–480`) | — | — | **`dL = −0.085`**, `dRGB=(−0.091, −0.088, −0.038)` | Broadleaf `2u/3u` teal + `moss_tint` |
| **`cam0`** | **`bot-L`** (`x:0–426, y:480–720`) | — | — | **`dL = −0.089`**, `dRGB=(−0.091, −0.095, −0.020)` | Same + underside `1.51×` blue tint |
| **`cam0`** | **`mid-C`** (`x:426–853, y:240–480`) | — | — | **`dL = −0.019`**, `dRGB=(−0.030, −0.016, −0.008)` | Cooled mist shaft (`scatter(f)`) |
| **`cam0`** | HSV `warm` / `emerald` (`left-2/3-bot`) | `34.5% / 9.4%` | `26.0% / 38.4%` | **`−8.5 pts / +29.0 pts`** | Baseline: **`61.9% warm / 1.0% emerald`** |
| **`cam1`** | Global Mean Luma | `0.2344` | `0.2088` | **`−0.0256`** | `moss_tint` blue-shift on close moss |
| **`cam2`** | Global Mean Luma | `0.1923` | `0.1811` | **`−0.0112`** | `rock(6)` drop + cool shaft |
| **`cam2`** | Black `< 3%` | `13.55%` | `15.09%` | **`+1.54 pts`** | `top-L` fell **`−0.134`** (`blk=26.0%`) |
| **`cam2`** | **Right third (`x ≥ 853 px`)** | `L=0.1261`, `22.7%` blk | `L=0.1315`, `21.3%` blk | `+0.0054` | **`top-R: L=0.051 (40.2% < 3%)`!** |

*(HSV check used `sat > 0.15, luma > 0.05`, warm `H < 85° | H > 330°`, emerald `H ∈ [105°, 165°]`. Note `GOAL_SCORECARD.md` uses a tighter palette threshold yielding `32.3% → 20.6%` warm and `7.5% → 13.4%` emerald — identical direction and magnitude.)*

### 1.2 Exact Culprit Lines Driving Darkness & Cool/Teal Shift

1. **`scenes/ravine_loft/ravine_botany.wgsl:191-194` — Teal cutout override on broadleaf ferns & taro (`organ 2u, 3u`):**
   ```wgsl
   if organ==2u || organ==3u {
       let gloss=.32*vis*SOLAR*gf_ggx_spec(front,v,SUN,.38,.035);
       return vec4f(lit.rgb*vec3f(.52,.79,1.39)+gloss,range_m);
   }
   ```
   Cuts **Red by 48%** and boosts **Blue by +39%** (**2.67× B/R crush**). These instances sit densely on foreground boulder charts 5 and 7 (`understory.wgsl:49, 64, 74`), turning `mid-L`/`bot-L` dark teal.

2. **`scenes/ravine_loft/ravine_common.wgsl:23` — Blue-teal shadow moss tint:**
   ```wgsl
   fn moss_tint(t:f32) -> vec3f {
       return mix(vec3f(.40,.72,1.62),vec3f(1.22,.88,.61),smoothstep(.31,.84,t));
   }
   ```
   For `t ≤ 0.31` (shaded crevices & `ravine_botany.wgsl:200` moss tufts + `ravine_gorge.wgsl:265` rock moss), Red is multiplied by **`0.40`** while Blue is multiplied by **`1.62`** (**4.05× B/R shift**!). Because `cam0` `bot-L` and `cam1` are mostly moss, this crushed warm yellow-olive into blue-emerald.

3. **`scenes/ravine_loft/ravine_botany.wgsl:205` — Backface/underside blue bias:**
   ```wgsl
   if dot(n,v)<0. { tint *= vec3f(1.13,1.03,1.51); }
   ```
   Any leaf viewed from below (`cam0` overhanging canopy, `cam2` right third) gets **+51% Blue**, turning transmitted foliage cool lavender-teal instead of warm translucent chartreuse/gold.

4. **`scenes/ravine_loft/ravine_botany.wgsl:196` — Hypersaturated emerald bamboo (`organ 15u`):**
   ```wgsl
   tint = mix(vec3f(.84,1.83,.68),vec3f(1.89,2.51,1.54),node);
   ```
   Multiplies culms by `1.83–2.51×` Green vs `0.84` Red.

5. **`scenes/ravine_loft/ravine_water_and_post.wgsl:9-10` — Cooled mist scatter:**
   ```wgsl
   const HAZE_SCALE = .52;
   fn scatter(f:vec2f) -> vec3f { return vec3f(.84,.95,.92)*f.x+vec3f(.16,.015,-.08)*f.y; }
   ```
   Ambient beam `f.x` is cyan-grey (`B=0.92 > R=0.84`), and warm `f.y` only fires where `slit² * smoothstep(3.6, 7.4, p.y)` (`ravine_water_and_post.wgsl:16`). This explains `mid-C`'s `ΔRGB = (−0.030, −0.016, −0.008)`.

6. **`scenes/ravine_loft/ravine_gorge.wgsl:164` — `cam2` `top-L` black jump (`13.55% → 15.09%`):**
   Rounding `rock(6)` with the 4-norm (`sqrt(sqrt(dot(f*f,f*f)))`, mix `0.74`) fixed the hard-edged slab but dropped its sunlit upper shoulder out of `cam2` `top-L`, exposing dark overhanging foliage (`L: 0.264 → 0.130`, `26.0%` black).

7. **`scenes/ravine_loft/ravine_common.wgsl:12-13` — Bounce clamp & dim green shadow fill:**
   ```wgsl
   let fill = vec3f(.028,.036,.025)/.18 * (.93+.17*n.y) * (0.38 * (0.48 + 0.52 * g.opening));
   let bounce = g.bounce/(2.12+max(g.bounce.r,max(g.bounce.g,g.bounce.b)));
   ```
   At `g.opening = 0.05`, `fill` is only **`vec3f(0.0299, 0.0385, 0.0267)`** (green-biased, barely visible). Worse, **`/(2.12 + max)` attenuates voxel bounce by `0.46×` (at `b=0.05`) down to `0.32×` (at `b=1.0`)**, completely erasing `cg_gather`'s `2.0–2.4×` geometric-series recirculation gain (`canopy_bake.wgsl:135`: `gain = 12.0 / (5.0 + saturate(mean.a))`). Notice `solid_fs` passes `indirect = RS_PI * gorge_light(g, n)` (`ravine_gorge.wgsl:297`), which cancels `/PI` in `hp_lit`, so the net bounce irradiance multiplier is strictly `gain / (2.12 + b) ∈ [0.64, 1.13]` — **never** the intended `2.0–2.4×`!

---

## 2. Exact Forensics: Why `cam0` Has No Sunlit Canopy Gap or Backlit Leaves

### 2.1 Sun Vector Geometry: Zero Forward-Scatter & Zero Sky Bloom

Camera `cam0` sits at `eye = (−0.10, 1.40, 4.35)` aiming at `(0.71, 2.63, −14.8)` (`fwd = (+0.042, +0.064, −0.997)`, `tan_half_fov = 0.4557`).  
Meanwhile, `ravine_common.wgsl:3` sets:
```wgsl
const SUN = vec3f(.31974431,.83932881,.43964842); // SUN.z = +0.440 (67 deg BEHIND cam0!)
```
Because `gf_leaf_light` (`stdlib/botany/gorge_flora.wgsl:643`) computes `forward = pow(sat(-dot(v, sun_dir)), 5.0)` where `v = -ray_dir`, **`-dot(v, SUN) = dot(ray_dir, SUN)`**:

| `cam0` Pixel / Feature | `dot(ray, SUN)` | Angle to Sun | `fwd⁵` (leaf backlight) | `sky_fs` sun glow (`0.20·cos²⁴`) |
|---|---:|---:|---:|---:|
| Center `(0.50, 0.50)` | `−0.3711` | `111.8°` | **`0.00000`** | **`0.000000`** |
| Canopy gap `(0.50, 0.12)` | `−0.0676` | `93.9°` | **`0.00000`** | **`0.000000`** |
| Gap top edge `(0.50, 0.00)` | `+0.0210` | `88.8°` | **`0.00000`** | **`0.000000`** |
| Upper-right `(0.85, 0.10)` | `+0.1127` | `83.5°` | **`0.00002`** | **`0.000000`** |
| Waterfall `(0.47, 0.55)` | `−0.4260` | `115.2°` | **`0.00000`** | **`0.000000`** |

**Conclusion:** The sun is ~90°–115° away from every ray entering the canopy gap. Backlit translucent leaves (`forward⁵`) and sky-slot solar bloom (`sky_fs` line 205) are **mathematically zero** everywhere in `cam0`.

### 2.2 All 18 Sightline-Closing Branch Tips Seal the `cam0` Window

Projecting `fork_at(i)`'s hardcoded `tips[]` (`ravine_botany.wgsl:6-11`, forks `i = 0..8`, parents `16..21, 4, 6, 9`) through `cam0` (`1280×720`):

| Fork `i` | Tip 0 World `(x, y, z)` | `cam0` px | Tip 1 World `(x, y, z)` | `cam0` px | Blocks Gap? |
|---:|---|---|---|---|---|
| 0 | `(−1.20, 6.83, −8.2)` | `(539, 75)` | `(−0.62, 6.19, −8.0)` | `(575, 110)` | **YES (core center)** |
| 1 | `(−0.02, 6.80, −7.8)` | `(612, 68)` | `(+0.60, 6.61, −8.1)` | `(650, 88)` | **YES (dead center)** |
| 2 | `(−1.63, 7.76, −9.8)` | `(524, 62)` | `(−0.68, 7.91, −9.9)` | `(576, 58)` | **YES (upper-left rim)** |
| 3 | `(−0.08, 6.82, −10.2)` | `(608, 122)` | `(+0.86, 7.84, −10.2)` | `(658, 70)` | **YES (dead center)** |
| 4 | `(−1.24, 8.02, −12.0)` | `(553, 97)` | `(−0.53, 7.19, −11.9)` | `(587, 134)` | **YES (lower-left core)** |
| 5 | `(+0.11, 8.52, −12.3)` | `(617, 80)` | `(+0.57, 7.87, −12.1)` | `(639, 107)` | **YES (dead center)** |
| 6 | `(−2.06, 7.38, −7.5)` | `(480, 20)` | `(−1.67, 7.98, −8.9)` | `(516, 27)` | Left edge (keep to frame!) |
| 7 | `(−1.04, 8.84, −10.3)` | `(558, 19)` | `(−0.09, 8.15, −9.1)` | `(608, 25)` | **YES (top rim)** |
| 8 | `(+0.69, 7.83, −8.4)` | `(655, 24)` | `(+1.46, 8.43, −9.3)` | `(695, 17)` | Right rim (thin/part) |

Every single ray in the target `cam0` sky window `(x = 640, y = 0..160)` passes through `z = −12` at `(x = +0.59, y ∈ [6.68, 10.16])` and pierces the canopy ceiling `y = 8.4` at `(x ∈ [0.45, 0.82], z ∈ [−8.71, −17.33])`. **Forks `0, 1, 2, 3, 4, 5, 7` sit right on top of that exact corridor**, and each tip also mounts:
- 10 `crown()` boughs of radius `0.59–1.02 m` (`ravine_botany.wgsl:101`)
- `448` extra spray instances (`understory.wgsl:64-67`, `i = 944..1391`)
- **`2.4×` denser `canopy_voxel()` extinction spheres** (`0.24` vs `0.09`, radius `1.18 m`, `ravine_gorge.wgsl:367-368`), shutting off `cg_return`/`cg_gather` sky visibility (`Opening`) directly below!

Meanwhile, `wall()` (`ravine_common.wgsl:35, 39`) pinches the upper west canyon brow from `x = −2.70` inward to **`x = −1.56`** at `z = −11.75, y = 8.4` (`brow = smoothstep(5.4, 8.2, y)*bell((z+11.75)/3.2)`), narrowing the gap right above the waterfall approach (`gap = 6.34 m`, biased far east: `[−1.56, +4.78]`).

---

## 3. Exact Forensics: `cam2` Dark Right Third & Bridge Recess

`cam2` sits at `eye = (+0.16, 0.25, −5.50)` aiming at `(+0.05, 1.52, −16.80)` (`fwd = (−0.010, +0.112, −0.994)`, `tan_half_fov = 0.4877`).

Projecting the stone bridge `spine(t)` (`ravine_gorge.wgsl:140-145`) and right-third rays (`u ∈ [0.70, 0.96], v ∈ [0.20, 0.70]`) into world space:

- **Bridge arch spans the entire upper right third:**
  - `t = 0.5`: `(+1.78, +2.42, −11.03)` → `cam2 px = (856, 161)` (`u = 0.668`)
  - `t = 0.7`: `(+2.79, +3.06, −11.23)` → `cam2 px = (971, 94)` (`u = 0.758`)
  - `t = 0.9`: `(+4.39, +3.40, −11.40)` → `cam2 px = (1152, 64)` (`u = 0.900`)
- **The black hole (`top-R: L=0.051, 40.2% < 3%`; `mid-R: L=0.123, 23.7% < 3%`)** is the **underside of the bridge + recessed east wall (`x ∈ [+2.0, +5.4], y ∈ [0.0, +3.5], z ∈ [−10.7, −17.4]`)** directly above the brightly sunlit east sandbar (`bar` at `z ≈ −13.65, x ∈ [+1.5, +4.5], y ≈ 0.0–0.8`).
- **Why the bright sandbar fails to bounce warm light upward into `top-R`/`mid-R`:**
  1. `cg_return()` (`canopy_bake.wgsl:99`) shoots `suns[0] = norm(0.28, 0.86, 0.42)` and **`suns[1] = norm(−0.38, 0.82, −0.42)`**. That second ray diverges sharply from `SUN` and slams into the dark west/rear cliffs — halving the sunlit sandbar's baked exitance.
  2. `gorge_light()` (`ravine_common.wgsl:13`) then crushes `g.bounce` by **`/(2.12 + max(g.bounce))`**, killing `cg_gather`'s `2.0–2.4×` multi-scatter gain.
  3. `gorge_light()`'s `fill` is green-biased (`(.028,.036,.025)`) and drops to `0.030` linear at `opening = 0.05`.
  4. `CG_ORIGIN = (−7.2, −2.4, −21.6)` + `CG_DIMS = (48, 40, 96)` at `0.30 m` pitch covers `x ∈ [−7.2, +7.2], y ∈ [−2.4, +9.6], z ∈ [−21.6, +7.2]`, so the entire east recess **IS inside the voxel grid** — this is purely a baked-irradiance/divisor problem, NOT a grid-bounds clipping bug.

---

## 4. Exact Coordinates & Equations for the Fix

*(Target: restore `cam0` `L ≈ 0.26–0.28`, `warm% ≈ 32–36%`, `emerald% ≤ 4%`, visible golden sky gap + backlit translucent rim leaves; lift `cam2` right third `top-R` from `0.051 → 0.12–0.16` and drop `cam2` `< 3%` black from `15.1% → ≤ 6%`.)*

### A. Open a Golden Sunlit Canopy Aperture (Centered Along `cam0` Sky Slot)

- **World aperture cylinder (slanted toward `SUN`):** center `(x₀, y, z₀) = (+0.55, 8.4, −11.8)`, half-widths `rx = 1.65 m, rz = 3.20 m` (maps directly to `cam0 px ≈ [560, 740], y ≈ [0, 150]`).
- **1. Re-aim `SUN` slightly behind the gap** (`ravine_common.wgsl:3`) so leaves & sky-slot actually receive forward-scattered transmission:
  ```wgsl
  // Elev 49.3 deg, behind-right of the gap: dot(cam0_gap_ray, SUN) = +0.84..+0.88!
  // Unlocks fwd^5 = 0.41..0.52 (was 0.00000!) AND warm sky bloom through the slot.
  const SUN = vec3f(0.2994, 0.7585, -0.5788); // normalize(vec3f(0.30, 0.76, -0.58))
  ```
  *(Note: update `cg_return` `suns[0]` to match `SUN`, and point `suns[1]` along the sunlit bounce sky axis `normalize(vec3f(0.18, 0.88, -0.15))` — or expose `suns[0]` as a clean param — so `cg_return` solar bounce matches direct shadows.)*
- **2. Clear / part `fork_at(0..8)` tips (`ravine_botany.wgsl:6-11`)** outside `x ∈ [−0.95, +1.85]` at `z ∈ [−14.0, −8.0]` (leaving forks `6` on left and `8` high-right to **frame** the gap like `approach.webp`):
  ```wgsl
  // Part any tip inside the gap aperture smoothly outward in X and upward in Y:
  let g_ap = exp(-wh_sq((p.z + 11.4) / 3.4));
  let side_ap = select(-1.0, 1.0, p.x >= 0.35);
  let clear_x = 0.35 + side_ap * max(abs(p.x - 0.35), 1.45 * g_ap);
  p = vec3f(mix(p.x, clear_x, g_ap), p.y + 0.55 * g_ap, p.z);
  ```
- **3. Cull/thin `crown()` & `understory.wgsl` sprays (`i = 944..1391`) & `canopy_voxel()`** inside the exact same mask `ap = bell((p.x - 0.55)/1.65) * bell((p.z + 11.8)/3.20)`:
  - In `canopy_voxel()` (`ravine_gorge.wgsl:367`): multiply cluster opacity `select(.09, .24, i<9u)` by **`(1.0 - 0.90 * ap)`** so `cg_return` & `cg_gather` actually see **`Opening ≈ 0.65–0.90`** in the corridor!
  - In `wall()` (`ravine_common.wgsl:35`): reduce `brow` pinch on the west lip: `mix(width, 2.05, brow)` (was `1.34`), widening the sky slot from `6.34 m` to `~7.05 m` over the creek.
- **4. Match `shaft()` & warm `scatter(f)` (`ravine_water_and_post.wgsl:10-16`):**
  ```wgsl
  let roof = p.xz + SUN.xz * ((8.4 - p.y) / SUN.y); // auto-aligns with new SUN!
  let slit = bell((roof.x - 0.55) / 1.45) * bell((roof.y + 11.8) / 3.0);
  let rim  = bell((roof.x - 1.35) / 0.85) * bell((roof.y + 10.2) / 2.0);
  let beam = SOLAR.y * (0.34 * slit + 0.16 * rim) * smoothstep(0.03, 1.1, p.y);
  // Warm golden core without dusty brown washout:
  fn scatter(f:vec2f) -> vec3f { return vec3f(0.92, 0.95, 0.88)*f.x + vec3f(0.30, 0.14, -0.06)*f.y; }
  ```
- **5. Brighten `sky_fs` sun-gap bloom (`ravine_water_and_post.wgsl:205`):**
  ```wgsl
  let sun_c = saturate(dot(dir, SUN));
  let sky_rgb = mix(vec3f(0.94, 0.96, 0.86), vec3f(0.68, 0.82, 0.94), saturate(dir.y))
              + SOLAR * (0.45 * pow(sun_c, 10.0) + 0.90 * pow(sun_c, 48.0));
  ```

### B. Remove Teal/Emerald Overrides & Restore Warm Golden Translucency

- **`ravine_common.wgsl:23` (`moss_tint`):**
  ```wgsl
  // Replace cool blue vec3f(.40,.72,1.62) with rich olive-shadow green:
  fn moss_tint(t:f32) -> vec3f {
      return mix(vec3f(0.72, 0.78, 0.44), vec3f(1.26, 0.94, 0.52), smoothstep(0.28, 0.82, t));
  }
  ```
- **`ravine_botany.wgsl:191-194` (`organ 2u || 3u`):**
  Replace `vec3f(0.52, 0.79, 1.39)` with **`vec3f(0.92, 1.02, 0.72)`** (kills the dark teal cutout immediately!).
- **`ravine_botany.wgsl:205` (backlit underside):**
  Replace `vec3f(1.13, 1.03, 1.51)` with **`vec3f(1.28, 1.18, 0.62)`** (warm backlit chartreuse chlorophyll!).
- **`ravine_botany.wgsl:196` (bamboo `organ 15u`):**
  Tone down `G=1.83–2.51` to `mix(vec3f(0.95, 1.28, 0.58), vec3f(1.42, 1.65, 0.95), node)`.
- **Explicit backlit gap boost in `leaf_fs` (`ravine_botany.wgsl:203-206`):**
  Even before `SUN` changes, add a gentle canopy-opening translucent glow for `organ < 11u`:
  ```wgsl
  let sss = pow(saturate(dot(-v, SUN)), 3.0) * vis * (0.25 + 0.75 * a.opening);
  tint += vec3f(0.65, 0.72, 0.16) * sss; // warm golden edge rim on gap-bordering leaves
  ```

### C. Bounce Warm Sandbar Light into `cam2`'s Dark Right Third

- **1. Stop crushing `g.bounce` in `gorge_light()` (`ravine_common.wgsl:10-15`):**
  ```wgsl
  fn gorge_light(g:CgLight, n:vec3f) -> vec3f {
      // Warm-neutral forest canopy fill (not dim green)
      let fill = vec3f(0.052, 0.054, 0.036) / 0.18 * (0.86 + 0.24 * (1.0 - n.y)) * (0.58 + 0.42 * g.opening);
      // Preserve cg_gather's 2.0-2.4x multi-scatter gain! Soft-compress only extreme peaks (>1.5).
      let b_max = max(g.bounce.r, max(g.bounce.g, g.bounce.b));
      let bounce = g.bounce / (1.05 + 0.45 * b_max); // 2.0x–3.0x brighter than /(2.12 + b_max)!
      return fill + bounce + 0.85 * SKY * cg_sky(g, n);
  }
  ```
- **2. Inject a physically-anchored warm sandbar multi-bounce lobe for the east recess (`ravine_gorge.wgsl:297` & `ravine_botany.wgsl:183`):**
  Centered at the sunlit east sandbar **`BAR_SRC = vec3f(2.90, 0.35, -13.65)`** (exact peak of `bar` in `bed_node()`):
  ```wgsl
  fn sandbar_bounce(p:vec3f, n:vec3f) -> vec3f {
      let d = vec3f(2.90, 0.35, -13.65) - p;
      let dist2 = dot(d, d) + 2.2;
      let l = d * inverseSqrt(dist2);
      // Favors downward-facing bridge soffit & west-facing east recess wall (cam2 top-R / mid-R)
      let facing = smoothstep(-0.15, 0.85, dot(n, l)) * smoothstep(-0.3, 0.6, p.y - 0.35);
      return vec3f(0.42, 0.33, 0.18) * (facing * 3.8 / dist2) * smoothstep(0.0, 2.2, p.x);
  }
  ```
  - At `cam2 top-R` bridge soffit `p = (+2.8, +2.8, −11.2), n ≈ (0, −1, 0)`: `dist² ≈ 14.2`, `facing ≈ 0.72` → adds **`vec3f(+0.081, +0.064, +0.035)` warm linear irradiance**, lifting `top-R` from crushed black (`L=0.051`) to sunlit bounced granite (`L ≈ 0.13–0.16`) without flattening the left canyon wall (`smoothstep(0, 2.2, p.x) == 0`).
- **3. Align `rock(6)` shoulder height** (`ravine_gorge.wgsl:164`) — retain the rounded 4-norm contour from 4C while raising `mix(..., 0.55)` or `rock(6).y += 0.18` so it doesn't expose a black void in `cam2 top-L`.

---

## Verification Notes (Read-Only)
- All pixel numbers measured directly from `out/astra_4h_ravine_ns/epoch_4b/renders/ravine_loft_cam{0,1,2}.png` and `out/astra_4h_ravine_ns/final_renders/ravine_loft_cam{0,1,2}.png`.
- All world↔screen projections verified with exact `rav_camera()`/`rav_project()`/`rav_ray()` formulas at `1280×720`.
- Zero source edits and zero GPU commands executed.
