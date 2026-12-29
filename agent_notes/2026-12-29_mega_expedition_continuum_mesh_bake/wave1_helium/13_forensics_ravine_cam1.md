# Helium-13 Forensics — `ravine_loft` `cam1` Smeared Moss, Rock Crease, Waterline Sliver, Flat Broadleaves & Blurry Upper-Left Rock

**Scope:** Read-only forensic audit of `scenes/ravine_loft/{ravine_gorge.wgsl,ravine_botany.wgsl,understory.wgsl,ravine_common.wgsl,ravine_water_and_post.wgsl}`, `stdlib/materials/{habitat_pages.wgsl,habitat_bake.wgsl,river_interface.wgsl}`, `stdlib/botany/{rooted_sprays.wgsl,gorge_flora.wgsl}`, and `stdlib/render/shore_resolve.wgsl`, verified visually against `out/astra_4h_ravine_ns/final_plates/RAVINE_SIDE_BY_SIDE.webp` and numerically via exact camera/chart projection.

**Camera & Rock Mapping (`ravine_common.wgsl:64-82`, 1280×720, `fov=43°` on `cam1`):**
| Rock | Chart ID | `rock_slot` / Chart | World Pos & `w` | `cam1` Dist / Screen `(x, y)` | Quad Spacing `(lon × lat)` |
|---|---|---|---|---|---|
| `rock[2]` | `id=7` | slot `2` / `40×33` | `(-2.62, 1.12, 1.18), 1.44` | `1.16 m` front / upper-left `(-0.29..0.22, 0.01..0.68)` | **`26.2 × 9.9 cm`** |
| `rock[3]` | `id=8` | slot `3` / `40×33` | `(-1.58, 0.04, 0.12), 0.94` | `2.82 m` center / `(0.21, 0.75)`, `~305 px` rad | **`17.1 × 6.4 cm`** |
| `rock[4]` | `id=9` | slot **`11`** / **`32×17`** | `(-2.12, 0.28, -2.25), 1.16` | `5.14 m` center / `(0.42, 0.51)`, `~206 px` rad | **`26.4 × 15.4 cm`** |
| `rock[6]` | `id=11` | slot `5` / `40×33` | `(-2.22, 0.22, -7.90), 1.22` | `1.48 m` front in **`cam2`** / left edge | `22.2 × 8.4 cm` |
| `wall(-1)` | `id=1` | `120×80` | `25.4 × 14.0 m` | `3.8–4.4 m` upper-left `cam1` | `21.2 × 17.5 cm` |

---

## (1) Smeared / Stretched Moss on `cam1` Foreground Boulder (`rock[3]`, `id=8`)

### Exact Root Causes
1. **3:1 anisotropic moss noise baked directly into `hp_moss` (`stdlib/materials/habitat_bake.wgsl:109-110`):**
   ```wgsl
   let nap = mix(hp_noise(q, vec2i(96, 32)), hp_noise(q.yx + 0.37, vec2i(112, 40)),
                 smoothstep(-0.18, 0.18, warp.x)) - 0.5;
   ```
   `96×32` is **3.0:1** anisotropic and `112×40` is **2.8:1** anisotropic. When projected onto the curved boulder shoulder via biplanar/triplanar axes, fine shoots collapse into elongated directional streaks.
2. **Mip over-selection on grazing boulder shoulders (`stdlib/materials/habitat_pages.wgsl:17-19, 34`):**
   - `hp_period(2u) = 0.256 m` over `256×256` (`1.0 mm/texel`).
   - At `cam1` `rock[3]` (`z_eye = 2.82 m`, `fov = 43°`, `720p`): face-on `fp = 3.45 mm` (`width = 3.45`, **`lod = 1.24`**); grazing `n_dot_v = 0.15` gives `fp = 7.97 mm` (`width = 7.97`, **`lod = 2.44`** — sampling mips `2` and `3`, i.e., `64×64` and `32×32` texels = `4–8 mm/texel`).
   - The `96`-cycle U axis blurs/aliases away before the `32`-cycle V axis, leaving coarse smeared bands.
3. **Biplanar/triplanar weights use interpolated vertex normal `i.n` with sharp `n⁴ - min` suppression (`scenes/ravine_loft/ravine_gorge.wgsl:230, 237` & `stdlib/materials/habitat_pages.wgsl:58-66`):**
   - `solid_fs` passes `n = unit(i.n.xyz)` interpolated linearly across `17.1 × 6.4 cm` quads (`rock[3]`) bent by the hard L∞ crease (see Defect 2).
   - `hp_read_biplanar` computes `q = n⁴; w = q - min(q.x, q.y, q.z)`, producing sharp projection handoffs where the interpolated vertex normal sweeps across the bent shoulder.
4. **Vertex-only moss cover (`scenes/ravine_loft/ravine_gorge.wgsl:164-174, 198, 239`):**
   - `moss()` is evaluated only in `bake_corner()` and stored in `Rest.p.w`. `solid_fs:239` blends `cover = smoothstep(.28, .73, i.p.w + .72*(colony-.5) + .54*(m.height-.5))`, where `m.height` itself comes from the smeared/anisotropic/mipped `hp_moss` lookup and `i.p.w` interpolates linearly across `17 cm` quads.

### Exact Fix Recipe
- **`stdlib/materials/habitat_bake.wgsl:109-110`:** Replace anisotropic frequencies with isotropic/quasi-isotropic shoot frequencies (plus a fine rotated octave so no axis smears):
  ```wgsl
  let qr = vec2f(0.8 * q.x - 0.6 * q.y, 0.6 * q.x + 0.8 * q.y);
  let nap = mix(hp_noise(q, vec2i(64, 64)), hp_noise(qr + 0.37, vec2i(96, 96)),
                smoothstep(-0.18, 0.18, warp.x)) - 0.5;
  ```
  (Keep `hp_reduce` line 220 `kind == 2u` exponent tuned to `0.59`–`0.65` only after verifying roughness variance on the isotropic page.)
- **`stdlib/materials/habitat_pages.wgsl:58-66`:** Soften triplanar blend exponent from `n⁴ - min` to `pow(abs(n), vec3f(2.5))` (or `n*n` normalized without subtracting `min`), and prefer `dpdx(p_rest)`/`dpdy(p_rest)` geometric normal or higher-resolution vertex chart when available.
- **`scenes/ravine_loft/ravine_gorge.wgsl:233, 237`:** Clamp moss LOD bias slightly tighter or add a screen-space-filtered isotropic micro-clump term `(grain3(p * 38.0) - 0.5)` into `m.height` / `m.n_shaded` for `fp < 0.008`, and pass `dpdx`/`dpdy`-derived geometric normal `unit(cross(dpdx(p), dpdy(p)))` (sign-aligned to `i.n.xyz`) into `hp_read_biplanar` weights for boulders.
- **`scenes/ravine_loft/ravine_gorge.wgsl:239`:** Evaluate colony/edge eligibility using `n_geo.y` + isotropic `grain3` instead of letting coarse `m.height` mip-bands steer the moss boundary.

---

## (2) Hard Crease Crossing the Foreground Rock (`rock[3]`, `id=8`)

### Exact Root Causes
Exact projection of `boulder(3, d)` into `cam1` (`eye=(0.68,0.92,2.05)`, `aim=(-1.28,0.42,-1.85)`, `angle=37.6°`) shows the L∞ crease planes land **directly on the visible face of `rock[3]`**:
- `fx = fz`: `screen_x = [0.01, 0.43]`, `screen_y = [0.63, 0.70]` (**exact match** to the horizontal/diagonal crease across the foreground boulder!)
- `fx = fy`: `screen_x = [0.43, 0.46]`, `screen_y = [0.65, 0.75]`
- `fy = fz`: `screen_x = [0.43, 0.43]`, `screen_y = [0.57, 0.61]`
- `fz = 0`: `screen_x = [0.46, 0.48]`, `screen_y = [0.81, 0.83]`

And on `rock[4]` (`id=9`, mid-left, `32×17` low-res chart): `fx=fy` spans `screen_x=[0.28,0.59], screen_y=[0.43,0.65]`, `fx=fz` spans `[0.29,0.57], [0.40,0.43]`, `fz=0` spans `[0.25,0.61], [0.55,0.61]`, `k=.65` spans `[0.31,0.59], [0.59,0.65]`.

1. **L∞ `max()` norm was only fixed for `i == 6u` (`scenes/ravine_loft/ravine_gorge.wgsl:140-144`):**
   ```wgsl
   let f = abs(vec3f(a+.24*d.y,dot(cross(t,UP),d)-.16*d.y,max(0.,1.31*d.y+.18*a)));
   // Round the shoulder's plane intersections with the fourth norm before carving strata.
   let k = select(max(f.x,max(f.y,f.z)),sqrt(sqrt(dot(f*f,f*f))),i==6u);
   let fractured = mix(1.,1./max(.65,k),.73)+.25*(grain3(2.85*d+b.xyz)-.5);
   let p = b.xyz+r*d*mix(1.,fractured,select(1.,.74,i==6u)*smoothstep(.04,.32,abs(b.y+r.y*d.y)));
   ```
   - `rock[3]` (`i=3`) and every rock except `i=6` still uses **`max(f.x, max(f.y, f.z))`** (hard `C0`-only knife edge where `fx==fy`, `fx==fz`, `fy==fz`).
   - `max(0., 1.31*d.y + 0.18*a)` creates an additional crease plane where the top cap meets the flanks.
   - `1./max(.65, k)` adds another hard `C0` kink along the contour `k == 0.65`.
   - `smoothstep(.04, .32, abs(b.y + r.y*d.y))` creates a flat pinch band across `y ∈ [-0.04, +0.04]` (mapped to `cam1` `screen_y = 0.93..0.98` on `rock[3]`).
2. **Sharp sawtooth joint in `stratum()` (`scenes/ravine_loft/ravine_gorge.wgsl:115-120`):**
   - `let joint = max(0., 1. - 4.2*abs(2.*fract(.5*phase) - 1.));` carves a hard triangular notch every `phase = 2n` (`~0.60 m` vertical period), clamped by `clamp(h, -.083, .057)` and gated by `smoothstep(.04, .32, abs(p.y))`.
3. **Hard sun terminator & lift kink (`stdlib/materials/habitat_pages.wgsl:109`, `scenes/ravine_loft/ravine_gorge.wgsl:221`):**
   - `hp_lit:109`: `step(0.0, dot(n_geo, l))` hard-clips direct sun along the crease.
   - `solid_vs:221`: `sr_apparent_lift_y` bends submerged vertices (`p.y < 0`) vertically relative to `p.y >= 0`, introducing a small crease on triangles straddling `y = 0`.

### Exact Fix Recipe
- **`scenes/ravine_loft/ravine_gorge.wgsl:140-144`:** Apply the L4 (or L6) norm + smooth `smax` to **all** boulders, not just `i == 6u`, replace `max(0., z)` with smooth softplus, and replace `max(.65, k)` with smooth lower-bound clamping:
  ```wgsl
  let z_raw = 1.31 * d.y + 0.18 * a;
  let z_pos = 0.5 * (z_raw + sqrt(z_raw * z_raw + 0.04)); // C-inf softplus
  let f = abs(vec3f(a + 0.24 * d.y, dot(cross(t, UP), d) - 0.16 * d.y, z_pos));
  let k = sqrt(sqrt(dot(f * f, f * f) + 1e-6)); // L4 rounded for all boulders
  let k_clamped = 0.5 * (k + 0.65 + sqrt((k - 0.65) * (k - 0.65) + 0.008));
  let fractured = mix(1.0, 1.0 / k_clamped, 0.73) + 0.25 * (grain3(2.85 * d + b.xyz) - 0.5);
  let y_fade = smoothstep(0.02, 0.36, sqrt(wh_sq(b.y + r.y * d.y) + 0.002));
  let p = b.xyz + r * d * mix(1.0, fractured, 0.78 * y_fade);
  ```
- **`scenes/ravine_loft/ravine_gorge.wgsl:117-119`:** Replace the hard sawtooth `joint` with a smooth rounded groove (`smoothstep`) and soft-compress `h` with `0.075 * tanh(h / 0.075)` (or `h / sqrt(1.0 + (h/0.075)^2)`), removing the hard `clamp(h, -.083, .057)`.
- **`stdlib/materials/habitat_pages.wgsl:109`:** Replace `step(0.0, dot(n_geo, l))` with `smoothstep(-0.04, 0.06, dot(n_geo, l))` to avoid a razor terminator along faceted boulder edges.

---

## (3) Pale Sliver at the Waterline

### Exact Root Causes
1. **Hard `step(0.0, h_above_water)` air-coat + unoccluded flat `SKY` Fresnel glare (`stdlib/materials/river_interface.wgsl:37`, `stdlib/materials/habitat_pages.wgsl:119-121`, `scenes/ravine_loft/ravine_gorge.wgsl:252, 269`):**
   ```wgsl
   // river_interface.wgsl:37
   let coat = tide * step(0.0, h_above_water) * (1.0 - smoothstep(0.08, 0.22, h_mod));
   // habitat_pages.wgsl:119-121
   let fv = hp_fresnel(0.02037, dot(nc, v));
   let coated = (1.0 - fv) * ((1.0 - fl) * base + bounce) + sun * glint + sky_rgb * (sky_open * fv);
   ```
   - `solid_fs:269` passes raw `SKY = vec3f(0.60, 0.78, 0.94)` (`ravine_common.wgsl:5`) and `g.opening` into `hp_lit`.
   - At grazing angles on near-vertical boulders (`dot(nc, v) -> 0`), **`fv -> 1.0`**, adding **`SKY * g.opening * fv ≈ vec3f(0.27–0.45, 0.35–0.58, 0.42–0.70)` linear** (`~0.60–0.78` sRGB pale cyan-white!) — **10–20× brighter** than the wet shaded rock (`rho ≈ 0.04`, linear `0.01–0.04`).
   - It ignores canopy reflection direction, shadow visibility (`vis`), and contact AO (`m.ao * i.n.w`), and cuts off **instantaneously** at `h = 0.0` via `step(0.0, h_above_water)`, creating a razor-sharp pale sliver directly above the water edge.
   - Immediately below `h = 0.0`, `solid_fs:257-266` simultaneously switches `flux` from `SOLAR` to `transmitted_sun * caustic` and sets `coat = 0.0`.
2. **Coarse `water_vs` grid + bed-only depth discard/meniscus (`scenes/ravine_loft/ravine_water_and_post.wgsl:69, 145-149, 154`):**
   - `water_vs:69` steps `2 * ij` = **`10 cm` grid spacing** (2× coarser than the `5 cm` `Wave` field).
   - `water_fs:147-149` discards only against `bed_at(p.xz)` (ignoring boulders completely), relying on `raw.a <= dist` (`line 145`) for rock edges.
   - `water_fs:154` feeds `depth / d` from `bed_at` into `ri_meniscus_slope` — **no meniscus forms against boulders**, and on shallow bed shores the `2 mm` meniscus reflects `SKY` as a bright rim.
3. **Media-boundary AA skip (`stdlib/render/shore_resolve.wgsl:150`, `scenes/ravine_loft/ravine_water_and_post.wgsl:259`):**
   - `sr_aa` enforces `med_nb == vec4f(med_c)`, so any bright 1–2 px cyan-white sliver on the rock side of the `gorge_pass`/`water_pass` seam is left completely un-smoothed.
4. **Moss cutoff exposes bare gray karst directly above the sliver (`scenes/ravine_loft/ravine_gorge.wgsl:167, 250`):**
   - `land = smoothstep(.01, .19, p.y)` strips moss right where the bright `wet_shelf` coat turns on (`h ∈ [0, 0.22]`).
   - Minor secondary step: `solid_fs:250` gates wave subtraction at `if h < .49`.

### Exact Fix Recipe
- **`stdlib/materials/river_interface.wgsl:37`:** Replace the hard `step(0.0, h_above_water)` with a smooth waterline feather so the film rolls continuously into water without a razor step:
  ```wgsl
  let coat = tide * smoothstep(0.0, 0.025, h_above_water) * (1.0 - smoothstep(0.08, 0.22, h_mod));
  ```
- **`stdlib/materials/habitat_pages.wgsl:121` & `scenes/ravine_loft/ravine_gorge.wgsl:268-269`:** Do **not** pass raw `SKY` as the wet-coat reflection environment. Reflect `r = reflect(-v, nc)` through the actual green canyon environment (`cg_sky(g, r)` + canopy bounce + `crown` tint, matching `reflected()` in `ravine_water_and_post.wgsl:93-95`), and multiply the water-film reflection by `m.ao` (local rock/contact AO) and cap grazing boost smoothly with `smoothstep(-0.05, 0.20, reflect(-v, nc).y)`.
- **`scenes/ravine_loft/ravine_gorge.wgsl:250`:** Feather the `h < .49` wave-level check: `h -= ri_level(Wave, p.xz, ORIGIN, STEP, 0.) * (1.0 - smoothstep(0.35, 0.49, h));`.
- **`scenes/ravine_loft/ravine_water_and_post.wgsl:145, 154`:** Guard `ri_meniscus_slope` against steep/tiny-`d` spikes by clamping `d = max(0.05, length(slope))` and computing boulder-waterline meniscus or attenuating the shore rim with `smoothstep(0.0, 0.015, depth)`. If vertex budget allows, sample `water_vs` at full `5 cm` step (`1 * ij`) near foreground boulders.
- **`scenes/ravine_loft/ravine_gorge.wgsl:269`:** At `h < 0.02`, smoothly blend `sr_fresnel_water` sky reflection toward the water surface's own `ambient + canopy` value so adjacent solid/water pixels converge to the same luminance instead of jumping across `sr_aa`'s media wall.

---

## (4) Flat Teal Broadleaf Cutouts in `cam0`

### Exact Root Causes
In `cam0` lower-left (`sx ≈ 0.05..0.38, sy ≈ 0.55..0.95`) and the `Foreground Moss & Ferns` detail crop, `understory.wgsl:104-115` places bird's-nest fern (`organ=2u`, `i ∈ [320, 330)`) and taro (`organ=3u`, `i ∈ [448, 456)`) directly on `shelf_site` (`rock[0]`/`rock[2]`).

1. **Smoking gun — hardcoded cold-teal multiplier + unmodulated white gloss (`scenes/ravine_loft/ravine_botany.wgsl:189-192`):**
   ```wgsl
   if organ==2u || organ==3u {
       let gloss=.32*vis*SOLAR*gf_ggx_spec(front,v,SUN,.38,.035);
       return vec4f(lit.rgb*vec3f(.52,.79,1.39)+gloss,range_m);
   }
   ```
   - `vec3f(0.52, 0.79, 1.39)` crushes red **48%**, drops green **21%**, and boosts blue **+39%** — turning `organ=2u` (`(0.038, 0.092, 0.016)`) into **`(0.020, 0.073, 0.022)`** and `organ=3u` (`(0.042, 0.102, 0.022)`) into **`(0.022, 0.081, 0.031)`** (`B = 1.4 × R`, pure flat cyan-teal!).
   - It is applied **after** `gf_leaf_light`, so it also turns warm yellow-green Beer-Lambert backlit transmission teal.
   - Early return **bypasses** the per-leaf warm/cool `gold` variation on `ravine_botany.wgsl:199-203` — every broadleaf gets the exact same uniform teal tint!
   - `gloss = .32 * vis * SOLAR * gf_ggx_spec(front, v, SUN, .38, .035)` adds a flat, broad, un-tinted sheen across the entire smooth quad surface.
   - Secondary cool bias elsewhere: `ravine_botany.wgsl:202` boosts every leaf backface blue by `1.51×` (`vec3f(1.13, 1.03, 1.51)`), and `ravine_common.wgsl:23` `moss_tint` boosts cool moss blue by `1.62×` (`vec3f(0.40, 0.72, 1.62)`).
2. **Flat low-poly geometry & smeared finite-difference normals (`stdlib/botany/rooted_sprays.wgsl:93-124`, `scenes/ravine_loft/understory.wgsl:135-136, 146-147`):**
   - `rs_taro` (`rooted_sprays.wgsl:123`) hardcodes `seed = 0u` and `rows = 6.` (`4×6` quads for blades up to `0.71 × 0.62 m`!), so every taro leaf has an identical smooth plastic silhouette.
   - `rs_grid` (`rooted_sprays.wgsl:111`) computes normals with **`dx = 0.25`** (taro) and **`dx = 0.50`** (nest fern — **half the entire leaf width!**). That completely erases the `abs(x)` central midrib relief (`rooted_sprays.wgsl:95`).
   - `rs_nest` uses only `2×8` quads (`understory.wgsl:135`).
3. **Zero vein normal perturbation (`stdlib/botany/gorge_flora.wgsl:645-654`):**
   - `vein` only modulates `tau` and `rho` (±12%); `normal` stays purely geometric so specular gloss washes uniformly across flat leaves.
   - For `species == 2u`, `freq = 41.4 + 19.2 * h` fades out via `visible` (`line 650`) at `cam0` distance, leaving zero visible vein contrast.

### Exact Fix Recipe
- **`scenes/ravine_loft/ravine_botany.wgsl:189-192`:** Remove the `vec3f(0.52, 0.79, 1.39)` teal multiply and let `organ==2u || organ==3u` inherit per-leaf warm/cool variation (plus subtle chlorophyll-rich sheen only on the bumped normal):
  ```wgsl
  if organ==2u || organ==3u {
      let leaf_h = rnd(key + 6u);
      let warm = mix(vec3f(.86, 1.04, .78), vec3f(1.16, 1.05, .74), saturate(.45*leaf_h + .25*age));
      let vein_rib = 1.0 - smoothstep(.02, .12, abs(2.0*i.uv.x - 1.0));
      let rough_leaf = mix(.26, .48, vein_rib * .5 + .5 * i.uv.y);
      let gloss = .14 * vis * SOLAR * gf_ggx_spec(normal, v, SUN, rough_leaf, .028);
      return vec4f(lit.rgb * warm + gloss * (1.0 - .5*vein_rib), range_m);
  }
  ```
  (Also tone down `ravine_botany.wgsl:202` backface blue from `1.51` to `~1.05` and `ravine_common.wgsl:23` `moss_tint` cool blue from `1.62` to `~0.92`.)
- **`stdlib/botany/rooted_sprays.wgsl:111`:** Shrink `rs_grid` finite-difference step from `dx = select(.5, .25, organ==3u)` to **`dx = 0.04`**, `dy = 1.0 / (rows * 4.0)` so midrib camber and blade curvature stay crisp instead of averaging across half the leaf.
- **`stdlib/botany/rooted_sprays.wgsl:93-97, 121-124`:** Pass a per-leaf `seed` into `rs_taro` (instead of `0u`) and add subtle asymmetric edge ruffle (`sin(5.*RS_PI*s + seed_phase)`) + smooth `sqrt(x*x + 0.02)` midrib trough so taro leaves stop reading as stamped cutouts.
- **`stdlib/botany/gorge_flora.wgsl:645-664`:** Lower `species == 2u` primary vein frequency to `18.0 + 8.0 * h` so lateral veins survive `cam0` anti-aliasing, and tilt `normal` by the analytic derivative of `rib` + `vein` before computing diffuse/cuticle specular.

---

## (5) Blurry Upper-Left Rock (`cam1` `rock[2]`, `id=7` & `wall(-1)`, `id=1`)

### Exact Root Causes
1. **`hp_karst` texel density is too coarse for close `cam1` rock (`stdlib/materials/habitat_pages.wgsl:13, 23`):**
   - `hp_period(0u) = 1.024 m` across `256×256` texels = **`4.00 mm/texel`**.
   - At `cam1` upper-left `rock[2]` (`z_eye ≈ 1.16 m`, `fov = 43°`, `720p`): `fp = 1.34 mm/px` → `width = 0.33` (**`2.99×` bilinear magnification** of mip 0!). Even `cam2` `rock[6]` (`z_eye = 1.48 m`) is **`2.21×` magnified**, and `cam1` `rock[3]` (`z_eye = 2.82 m`) is **`1.16×` magnified**.
   - At `cam1` `wall(-1)` grazing (`z_eye = 3.8 m, n_dot_v = 0.25`): `fp = 8.32 mm` → `lod = 0.51` (softened further by isotropic filtering).
2. **`hp_seed` + `hp_delta` + `hp_m2` soften rock normal relief (`stdlib/materials/habitat_bake.wgsl:153-161, 185-194`):**
   - `hp_seed:156-160` averages a `2×2` sub-texel grid per texel.
   - `hp_delta:185-191` takes a `±1` texel central difference (effective `~12 mm` span on `hp_karst`).
   - `hp_m2:192-194` damps small/medium rock micro-slopes with `inverseSqrt(0.009 * scale + dot(g, g))`.
3. **Low-frequency-heavy `hp_karst` spectrum (`stdlib/materials/habitat_bake.wgsl:53-71`):**
   - Height is dominated by `0.36*fold + 0.22*bed + 0.15*ledge + 0.15*mineral + 0.12*chip`, while the finest `grit` (`vec2i(128)`, `8 mm` period — Nyquist limit of `256²`!) has only **`0.10`** weight (`line 66`). No higher-frequency 3D mineral/micro-crack detail octave exists in `solid_fs`.
4. **Coarse rock/wall mesh charts with vertex-only normals (`scenes/ravine_loft/ravine_gorge.wgsl:6-18, 230`):**
   - `rock[2]` (`40×33` chart) has **`26.2 × 9.9 cm`** quads (`~200 × 75 px` each at `1.16 m`!).
   - `rock[4]` (mid-left, `rock_slot(4) = 11 >= 6`!) drops to **`32×17`** (**`26.4 × 15.4 cm`** quads!).
   - `wall(-1)` (`120×80` over `25.4 × 14 m`) has **`21.2 × 17.5 cm`** quads, with `stratum()` evaluated only at vertices.

### Exact Fix Recipe
- **`scenes/ravine_loft/ravine_gorge.wgsl:242` (`solid_fs`):** Layer a cheap isotropic 3D micro-detail octave (`1–4 mm` scale, faded out smoothly by `1.0 - smoothstep(0.002, 0.008, fp)`) onto `base.n_shaded`, `base.albedo`, and `base.rough` when magnified (`fp < 0.008`):
  ```wgsl
  let micro_fade = 1.0 - smoothstep(0.002, 0.008, fp);
  if micro_fade > 0.0 && !bed {
      let f1 = grain3(p * 64.0) - 0.5;
      let f2 = grain3(p * 140.0 + 7.3) - 0.5;
      let d_h = 0.08 * f1 + 0.045 * f2;
      base.albedo *= 1.0 + micro_fade * (0.22 * f1 + 0.14 * f2);
      base.rough = saturate(base.rough - micro_fade * 0.08 * f2);
      let g_micro = vec3f(dpdx(d_h), dpdy(d_h), 0.0); // or analytic grad of grain3
      // Perturb base.n_shaded with analytic 3D noise gradient scaled by micro_fade
  }
  ```
- **`stdlib/materials/habitat_pages.wgsl:13`:** Halve `hp_period(0u)` from `1.024` to **`0.512 m`** (`2.0 mm/texel`, eliminating `2×` of the `2.99×` magnification on `rock[2]` and all magnification on `rock[3]`/`rock[6]`) **or** upgrade `Pigment`/`Relief` page size from `256` to `512` (`habitat_pages.wgsl:23`, `habitat_bake.wgsl:154`, `ravine_loft.loft:12-13`).
- **`stdlib/materials/habitat_bake.wgsl:66, 193`:** Boost `grit` and `quartz - mica` relief weights in `hp_karst` (`0.10 -> 0.16`, `0.052 -> 0.095`) and reduce `hp_m2` slope damping constant from `0.009` to `0.003` for `kind == 0u` so rock fractures and mineral facets stay crisp instead of muddy.
- **`scenes/ravine_loft/ravine_gorge.wgsl:6-8`:** Give `rock[4]` (visible mid-left in `cam1`, currently `rock_slot(4)=11` → `32×17`) one of the `40×33` slots (swapping with an off-camera far boulder such as `rock[0]` or `rock[1]`).
- **`scenes/ravine_loft/ravine_gorge.wgsl:233` (`hp_footprint`):** Use `hp_footprint` for rock mip selection with a tighter negative bias (`-0.85` vs `-0.55` in `habitat_pages.wgsl:34`) when `kind == 0u` and `width < 2.0`.

---

## Priority Fix Order (Highest Visual Impact / Lowest Risk)
1. **Teal cutout fix** (`ravine_botany.wgsl:189-192` — 4 lines, instant massive `cam0` win)
2. **All-boulder L4 norm + smooth `stratum()`** (`ravine_gorge.wgsl:117-119, 140-144` — eliminates `cam1` foreground crease)
3. **Waterline wet-coat feather + canyon reflection** (`river_interface.wgsl:37`, `habitat_pages.wgsl:121`, `ravine_gorge.wgsl:269` — removes pale waterline sliver)
4. **Isotropic `hp_moss` + softer triplanar weights** (`habitat_bake.wgsl:109-110`, `habitat_pages.wgsl:58-66` — removes smeared moss)
5. **`hp_karst` `0.512 m` period / 3D micro-detail + sharper `hp_m2` + `rs_grid` `dx=0.04`** (`habitat_pages.wgsl:13`, `habitat_bake.wgsl:66,193`, `ravine_gorge.wgsl:242`, `rooted_sprays.wgsl:111`)
