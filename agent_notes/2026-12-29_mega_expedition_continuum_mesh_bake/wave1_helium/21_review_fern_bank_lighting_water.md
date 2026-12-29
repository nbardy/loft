# Helium-21 Audit: `scenes/fern_bank/` Material, Lighting & Water Quality vs `scenes/ravine_loft/`

**Scope:** Read-only code audit of `scenes/fern_bank/{surface,transport,water,pool,shaft,film,openings}.wgsl` (with companion constant checks in `valley.wgsl`, `view.wgsl`, `field.wgsl`, `spray.wgsl`, `swim.wgsl`, `main.loft`) compared against `scenes/ravine_loft/` and `stdlib/lighting/{canopy_bake,canopy_grid,ravine_canopy,directional_irradiance,glossy_irradiance,water_column,sphere_occlusion,ripple_focus}.wgsl`.
**Goal:** Extract the exact constants, equations, and structural upgrades that give `fern_bank` superior backlit foliage, water-column optics, and 2-bounce L2 SH GI so Wave 2 builders can port the cleanest generic pieces into `stdlib/` with zero scene-name hardcoding.

---

## 0. Executive Summary Matrix (`fern_bank` vs `ravine_loft`)

| Subsystem | `scenes/ravine_loft/` | `scenes/fern_bank/` | Why `fern_bank` Wins |
|---|---|---|---|
| **Backlit foliage & canopy transmission** | Single `SunShadow` depth map (1664²), 9-tap B-spline PCF; no transmitted sun spectrum; flat `tint` boost on backface (`vec3f(1.13,1.03,1.51)`); isotropic `gf_ggx_spec` | **3-target sun pass** (`SunDepth` + `LeafTint` + `SecondZ`, 3072²); single-leaf transmitted sun tint added as diffuse-only term; **anisotropic cuticle GGX** widened across veins; dual-sided SH probe separation | Leaves glow with real warm-green/amber *transmitted* spectra behind one canopy layer without blowing out silhouettes or faking solar glints; wood/rock in `SecondZ` cleanly stops light behind two blockers |
| **GI Representation & Multi-Bounce** | 48×40×96 (`0.30 m`) 2D-tiled `Bounce` (L0 RGB + visibility) + `Opening` (L1 sky moment); 16-ray DDA; **analytic recirculation hack** `gain = 12.0 / (5.0 + saturate(mean.a))` (2.0–2.4×) | 80×48×80 (`0.24 m`) voxel pyramid (4 mips via `ravine_merge_octant_12path`) → 40×24×40 **38,400 true L2 `DiffuseSH` probes** (9 `vec3f` coeffs); 48 exact symmetric directions; **explicit 2nd bounce** (`return_light` reads `Bounce` probes, adds to `OutCells`, re-gathers `Probes`) | Physically grounded L2 directionality + true colored green-leaf/sand/water-spray second bounce + glossy SH recovery (`glossy_radiance`) with zero synthetic enclosure multiplier |
| **Local Skylight & Bounce Portals** | None (relies solely on coarse voxel sky-opening moment) | **6 perspective portal shadow maps** (`openings.wgsl`, 1024²): 5 canopy gaps + 1 sandbar bounce portal with 6-tap PCSS blocker search & 8/24 receiver-plane PCF | Crisp dappled pools, soft penumbras that tighten at contact, and warm ochre bounce from the sunlit sandbar onto overhanging wet rock & ferns |
| **Water Column Optics** | Single `cw_absorption` coefficient along refracted screen-space ray; flat teal scatter `vec3f(.013,.044,.021)`; no caustic volume; no underwater view | **Separated `DOWNWELLING` (`Kd`) vs `EXTINCTION` (`c`)**; exact homogeneous `water_column()` integration; **4 cm 3D `ColumnLight` caustic volume** (`160×40×400`); **world-space `Underwater` atlas** (14-step march + 5-step bisection); `1/n²` radiance invariance; dual-band forward sky + mineral fines backscatter | Clear shallow water with crisp refracted pebbles, authentic depth-hue shift, oblique volumetric sun shafts, no screen-space bank holes, and physically valid air↔water crossing |
| **Water Shadows & Contact AO** | No dedicated refracted-sun blocker map; single-scale depth-aware AA | Dedicated `WaterZ` (1536×3072) along mean refracted slope; **4 tangent-plane coverage tests** (never blends depths) + 2-step parallax slope correction; **dual-scale contact AO** (`0.087 m` + `0.276 m`) merged via `max()` subtracting **indirect `surf.rgb` only** | Sharp wet contact shadows under submerged stones & leaves, plus deep rock-plate crevices that never crush direct sunlit highlights |
| **Surface Micro-Relief & Clasts** | Baked `Pigment`/`Relief` habitat atlas | 9-step secant-bracketed `trace_relief` (±15 mm) + 4-tap exp2 micro-shadow + 4-tap bowl AO; exact `sphere_occlusion` over 192 ellipsoid clasts | Glancing pores reveal their far walls; tumbled bed gravel casts soft analytic contact shadows onto stream sand |
| **Display Transform & Diagnostics** | Hardcoded ACES fit `(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14)` × `1.08` | Parameterized `{{DISPLAY}}` → **`agx_display`** with stop exposure `exp2(Controls[3].w)`; 22 clean AOV channels (0–21) | Preserves vivid backlit greens and highlights without ACES hue-skewing greens to neon yellow; built-in linear diagnostics |

### Already Shared in `stdlib/` (Do NOT Re-Port)
- `stdlib/lighting/directional_irradiance.wgsl` — `sector_direction`, `DiffuseSH`, `project_irradiance`, `diffuse_irradiance`, `pack_radiance`/`unpack_radiance`
- `stdlib/lighting/glossy_irradiance.wgsl` — `glossy_radiance` (Gaussian-filtered L1/L2 radiance recovery)
- `stdlib/lighting/ravine_canopy.wgsl` — `ravine_merge_octant_12path` (12-path axial voxel-pair mip reducer)
- `stdlib/lighting/water_column.wgsl` — `water_column` (cancellation-free exact homogeneous segment integral)
- `stdlib/lighting/sphere_occlusion.wgsl` — `sphere_occlusion` (exact spherical cap projected cosine integral)
- `stdlib/lighting/ripple_focus.wgsl` — `ripple_focus`, `ripple_footprint`, `ripple_crossing`, `dielectric_fresnel`
- `stdlib/post/display.loft` (`agx_display`) — display transform used by `film.wgsl`

---

## 1. Backlit Foliage, Anisotropic Cuticle & Surface Micro-Optics (`surface.wgsl`, `view.wgsl`)

### 1.1 Single-Layer Sun Leaf Transmission (`LeafTint` + `SecondZ`)
Rather than approximating canopy glow with a screen/normal hack, `fern_bank` captures two depth layers plus one colour layer from the orthographic sun camera (`3072×3072`, `solar_span = 22.8 m`, `solar_range = 36.0 m`):
- **`after_first` discard tolerance** (`surface.wgsl:39`):
  ```wgsl
  if p.z <= textureLoad(SunDepth, vec2i(p.xy), 0) + .000002 { discard; } // 72 µm at 36 m
  ```
- **`first_surface` payload** (`surface.wgsl:58`):
  Stores `vec4f(a.transmission, 1.)` into `LeafTint` for leaf tags (`BLADE <= tag < 25*BLADE`); `vec4f(0.)` otherwise.
- **`leaf_flux` gating** (`view.wgsl:110-115`):
  ```wgsl
  fn leaf_flux(ij: vec2i, z: f32, nearest: f32) -> vec3f {
      if !wilderness() || Controls[8].x <= 0. || z <= nearest { return vec3f(0.); }
      if z > textureLoad(SecondZ, ij, 0) { return vec3f(0.); }
      return Controls[8].x * textureLoad(LeafTint, ij, 0).rgb;
  }
  ```
- **PCSS Blocker-Height Penumbra** (`view.wgsl:135-153`):
  8-tap golden-angle search (`2.62 * sqrt(k)` texels, `blocked = smoothstep(.01, .07, distance_m)`), solar angular radius `0.00465 rad`, clamped filter radius `clamp(sqrt(1.08 + disk²/step_m²), 1.06, 9.2)` texels, receiver-plane bias `z += dot(b, tangent) * step_m / solar_range()`.
  - `sun_path()` returns `vec4f(transmitted_rgb, direct_vis)`.
  - **Key physical rule** (`surface.wgsl:489-490`): `transmitted = beam * tint * key * (energy * m.cavity)` illuminates diffuse tissue only — **never** feeds GGX specular glint.

### 1.2 Anisotropic Cuticle GGX & Energy Split (`surface.wgsl:347-376, 466-477`)
Separable Trowbridge-Reitz with correlated Smith masking, preserving `αx · αy = r⁴`:
```wgsl
let a2 = r*r*r*r;
let scale = r*r*vec2f(aspect, 1./aspect);
let stretched = (axes*h)/scale;
let term = dot(stretched, stretched) + nh*nh;
d_pi = 1. / max(.000001, a2 * term * term);
let vs = axes*v*scale;
let ds = axes*d*scale;
vis = nl*sqrt(nv*nv + dot(vs,vs)) + nv*sqrt(nl*nl + dot(ds,ds));
let f = f0 + (1. - f0) * fifth(1. - vh);
return f * nl * d_pi * .5 / max(.00001, vis);
```
Exact cuticle constants (`surface.wgsl:462-477`):
- Base `f0`: `.034` (rock/bark/sand), `.027` (thin foliage/fish).
- Cuticle anisotropy: `aspect = select(1., 1. + .51*cuticle_weight, thin)` (widens highlight across veins).
- Water/wax film: `f0_coat = .021`, `sheen = .021 + .979 * fifth(1. - nv_film)`, `aspect_coat = mix(1., aspect, .32)`, `r_base = max(.21, m.rough)`, `r_coat = max(.145, m.water_rough)`.
- Diffuse/transmitted energy gate: `energy = 1. - mix(f0, mix(.022, sheen, .72), m.film)`.
- Specular horizon taper: `finish * smoothstep(-.05, .115, dot(n, d))`.
- Wrap front / back key split:
  ```wgsl
  let front = max(0., nl) * smoothstep(-.14, .08, dot(n, d));
  let back  = max(0., -nl);
  let key   = m.body * front + m.transmission * back;
  ```
- Indirect glossy IBL (`surface.wgsl:385-391`): `directional = max(.072*sh.mean, glossy_radiance(sh, r, rough))` (nonnegative floor prevents ringing from bright sky openings), `air_side = (f0 + max(0., 1.-m.rough-f0)*edge) * (1. - .62*m.rough*m.rough)`.

### 1.3 Dual-Sided Leaf SH Gathering & Submerged Window Fill (`surface.wgsl:415-486`)
- **Two-probe offset for thin tissue:** `separation = cell_width() * .726` (`0.174 m` in gorge, `.052 m` close study, `.016 m` fish):
  - Front diffuse reads `incident_probe(p + n * separation)`
  - Back transmission reads `incident_probe(p - n * separation)` → `through = m.transmission * angular(back_light, -m.normal, p, w)`
  *(Prevents a leaf pinned against a dark cliff from borrowing front-facing sky energy for its backface.)*
- **Submerged foliage/fish Snell-window fill** (`below_plane` / `window_fill`):
  ```wgsl
  let cone = sphere_occlusion(clamp(n.y, -1., 1.), 1./WATER_IOR);
  let k = mix(.289, cone, directionality);
  let sky_sub = .937 * sky_above * (WATER_IOR * WATER_IOR); // n² radiance scaling
  let sand_bounce = mix(vec3f(.312,.239,.144), vec3f(.093,.081,.057), smoothstep(.14,.89,depth+clearance));
  let bed_sub = bounce_w * exp(-clearance*(DOWNWELLING+EXTINCTION)) * sand_bounce * (.962*beam + sky_above);
  return mix(bed_sub, sky_sub, k);
  ```
  Blended across the waterline via `smoothstep(.002, .062, h) * .846` (no divergent branch on height).
- **Fish silver-platelet sheen** (`tag/BLADE == 25u`, `h > 0.`): `window = smoothstep(.18, .919, reflect(-v, m.normal).y)`, `sheen_rgb = vec3f(.848,.953,1.23) * smoothstep(.047,.31, m.body.g) * .193`.

### 1.4 Notable Botanical Surface Tuning (`surface.wgsl:234-315`)
- **Moss-carpet pigment saturation** (`surface.wgsl:196-197`): `s.albedo * mix(vec3f(1.), vec3f(1.158, 1.319, .563), s.moss * moisture)`.
- **Shoot-base self-occlusion** (`kind == 2u`, fern/shoot): `opening = smoothstep(.041, .984, uv.y)`, `occlusion = mix(.261, 1., opening) * (.746 + .254*tone)`, `transmission *= (.371 + .612*opening)`.
- **Aging leaf transmission loss** (`kind == 4u`): `transmission = flux * (1. - .716*vein) * amber * max(.361, 1.+.581*marks) * (.514+.468*rich)` (older mottled tissue absorbs more before returning diffuse).
- **Rock relief raymarch** (`trace_relief`, `surface.wgsl:91-138`):
  - Active below `fp < .022 m` (travel fades `.003..012 m`, grazing fade `smoothstep(.04,.30,nv)`).
  - 9-step secant-bracketed search over `h ∈ [-.015, +.015] m` (keeps *first* crossing from the eye).
  - 4-tap micro-shadow along tangent-projected light at `dist = .0039 * exp2(j)` (`j=0..3`), `excess = (x-crust.w)*scale - dist*cosine`, penumbra `1. - smoothstep(.00035, .0013 + .68*fp, excess)`.
  - 4-tap bowl AO at `±.014 m` orthogonal tangents, capped at `1. - min(.57, bowl*.88) * fade`.
- **Ellipsoid gravel occlusion** (`sand_visibility`, `surface.wgsl:142-162`):
  Exact `sphere_occlusion(dot(n,d), min(1., radius * inverseSqrt(q)))` over 192 clasts with `radius = mix(r, area, smoothstep(1., 3.4, sqrt(q)/r))` and smooth range cutoff `1. - smoothstep(3.25, 6., sqrt(q)/bound)`.

---

## 2. Two-Bounce L2 SH Voxel-Cone GI (`transport.wgsl`, `field.wgsl`)

### 2.1 Grid, Deterministic Cover & Donor Optical Properties
- **Voxel grid:** `DIM = vec3u(80, 48, 80)` = 307,200 cells. Wilderness pitch = `0.24 m` (`19.2 × 11.52 × 19.2 m` at `cell_base = (-9.6, -1.44, -14.6)`); close study pitch = `0.0525 m` (`4.2 × 2.52 × 4.2 m`).
- **Probe grid:** `DIM / 2 = vec3u(40, 24, 40)` = **38,400** trilinearly interpolated `DiffuseSH` probes (9 `vec3f` = 108 B/probe ≈ 4.15 MB per bounce buffer).
- **Order-independent voxelization (`cover`, `transport.wgsl:23-47`):**
  ```wgsl
  let span = sqrt(max(dot(x,x), max(dot(y,y), dot(x-y,x-y))));
  let r = u32(clamp(ceil(1.46 * span), 1., 12.));
  let mass = u32(max(1., round(8192. * area / f32(r * r))));
  let rank = (min(1023u, mass) << 22u) | (g.x + 1u); // deterministic tie-break on triangle id
  ```
  `atomicAdd` accumulates projected area mass; `atomicMax` deterministically picks the highest-mass representative triangle (breaking ties by `tri_id`).
- **Donor opacity & albedo table (`donor`, `transport.wgsl:49-65`):**
  - `opacity = 1. - exp(-amount * select(2.85, 1.02, leaf))` (leaves are semi-porous!).
  - Rock: `(.154,.138,.119)` ↔ moss `(.085,.128,.029)` (`green = step(2.5, finish)*smoothstep(.28,.86,n.y)`).
  - Bed sand: `(.184,.139,.088)` · Wood: `(.091,.061,.04)` · Leaf: `(.118,.232,.04)` · Fish: `(.134,.149,.138)`.

### 2.2 Bounce 1, Secondary Waterfall Emitter & Explicit Bounce 2
1. **Direct injection (`inject`, `transport.wgsl:82-91`):**
   - Includes **both** direct sun (`solar.w`) and single-leaf transmitted sun (`solar.rgb`), plus leaf backface injection:
     ```wgsl
     let cosine = max(select(0., -.52 * facing, a.leaf), facing);
     let sun = solar.w + solar.rgb;
     OutCells[g.x] = vec4f(a.tint * key_rgb() * (cosine * sun * bounce_w * a.opacity), a.opacity);
     ```
   - Empty cells within the plunge bounding box invoke `water_donor()` (`transport.wgsl:69-81`):
     ```wgsl
     let intercept = 1. - exp(-cell_width() * dot(density, vec3f(1.)));
     let flux = outside(p, UP) * .542 + key_rgb() * sun * .287;
     return vec4f(flux * intercept * bounce_w, intercept);
     ```
     *(Turns the sunlit waterfall into a real colored secondary emitter in the canyon GI!)*
2. **Mip pyramid:** 4 levels (`MIP_START = [0, 307200, 345600, 350400]`) built with `ravine_merge_octant_12path` (already in `stdlib/`).
3. **Cone march + 48-direction exact L2 projection (`transport.wgsl:133-155`):**
   ```wgsl
   var t = .78; var tr = 1.;
   for (var step_i = 0u; step_i < 24u; step_i++) {
       if any(pos < vec3f(0.)) || any(pos >= vec3f(DIM)) || tr < .008 { break; }
       let depth = u32(clamp(round(log2(.362 * t)), 0., 3.));
       let s = cell_sample(pos, depth);
       color += tr * s.rgb;
       tr *= 1. - s.a;
       t += f32(1u << depth);
   }
   return color + tr * outside(cell_base() + origin * cell_width(), d);
   ```
   Integrates 48 symmetric directions (`sector_direction(j/2u, f32(j&1u))`, `rgb / 48.`) into `Bounce`.
4. **Explicit Bounce 2 (`return_light`, `transport.wgsl:92-100`):**
   ```wgsl
   let light = incident_probe(a.p + a.n * (.94 * cell_width()));
   var fill = diffuse_irradiance(light, a.n);
   if a.leaf { fill += .42 * diffuse_irradiance(light, -a.n); }
   OutCells[g.x] += vec4f(a.tint * (bounce_w * a.opacity) * fill, 0.);
   ```
   Then re-runs the 3 mip reductions + `final_gather` into `Probes`.
5. **Boundary blending (`field.wgsl:34-43`):** `probe_mix = smoothstep(.5, 4., min_border_cells)` fades smoothly to `sky_cosine(p, n)` at grid edges, eliminating hard box seams.

> **Why this beats `ravine_loft`'s `canopy_bake.wgsl`:** `canopy_bake` uses only 16 rays, stores L0+L1 sky without RGB quadratic lobes, skips leaf transmission during injection, omits aerated waterfall emission, and multiplies bounce by the heuristic `12 / (5 + saturate(mean.a))`. Note one tradeoff to keep in mind for Wave 2: `fern_bank`'s `OutCells` + `Bounce` + `Probes` costs ~15.4 MB total (vs `canopy_bake`'s compact 2D atlas) and runs `gather` twice — Wave 2 builders can offer a `L2_PROBES` tier (high quality) alongside a single-bounce or half-res 32³ mode for tight VRAM/frame budgets.

---

## 3. Water Column Optics, Refracted Shadows & Contact AO (`water.wgsl`, `pool.wgsl`, `shaft.wgsl`, `valley.wgsl`, `swim.wgsl`, `spray.wgsl`)

### 3.1 Optical Constants (`valley.wgsl:9-11`)
```wgsl
const WATER_IOR   = 1.333;
const DOWNWELLING = vec3f(.674, .352, .710); // Kd: diffuse irradiance attenuation [1/m]
const EXTINCTION  = vec3f(1.43, .814, 1.61); // c:  beam image-contrast loss [1/m]
```
Separating `Kd` from `c` (`c ≈ 2.1–2.3 × Kd`) is why shallow water remains crisp and vivid while deeper pools turn emerald-teal instead of murky flat soup.

### 3.2 Refracted Underwater Shadow & 4 cm Caustic Volume (`shaft.wgsl`)
- **`WaterZ` target** (`1536×3072`, `depth32f`): orthographic depth measured downward from the water plane along the mean refracted sun slope `refracted_slope() = flat.xz / flat.y`, mapped to `[0, 4 m]` (`4. * textureLoad(WaterZ, ...)`).
- **`wet_coverage` tangent-plane PCF** (`shaft.wgsl:15-28`):
  Computes bilinear weights **after** testing each texel on the receiver's tangent plane (`step(t, visited)`), never interpolating raw depths across submerged leaves.
- **`wet_shadow` 2-step slope parallax correction** (`shaft.wgsl:34-61`):
  ```wgsl
  for (var i = 0u; i < 2u; i++) {
      let candidate = h - water_z(offset);
      if candidate <= 0. { break; } // clears blocker; don't pull back into shadow
      span = candidate;
      offset = centre + span * (ray - plane);
  }
  let z = h - (.0037 + .004 * length(deriv));
  let r = sqrt(.000038 + .000166 * span * span);
  ```
- **Participating-medium caustic light volume (`ColumnLight`, `shaft.wgsl:66-98`):**
  - `WET_DIMS = vec3u(160, 40, 400)` (2.56M texels, **`0.04 m` isotropic pitch**), `wet_corner = vec3f(-3.2, level()-1.6, -11.8)`.
  - Evaluates `ripple_focus(p, sun, h, .0226, clock_s())` once per 4 cm cell and stores:
    ```wgsl
    let slant = exp(-h * (1./ray.y - 1.) * DOWNWELLING); // oblique excess ONLY (vertical is in water_column!)
    let diffuse = dot(diffuse_irradiance(light, UP), vec3f(.193, .672, .135));
    OutColumn[g.x] = vec4f(tint * density * bed * slant, diffuse);
    ```
  - Crucially avoids double-counting vertical `Kd` decay.

### 3.3 Exact Water Column Integration & Air↔Water Crossing (`swim.wgsl:86-123`, `water.wgsl:183-216`)
- **In-scattering volume model (`column_image`):**
  - Forward HG phase: `g = .628`, `sky = vec3f(.008,.026,.048)`, `beam = key_rgb() * vec3f(.0036,.018,.039) * (.116 + .544 * phase)`.
  - Mineral-fines backscatter lobe near sandbar: `back = max(0., -c)`, `fines = key_rgb() * (.017 + .366 * back * back)`, `near_bar = 1. - smoothstep(.329, 3.173, bar_line(p.z) - p.x)`, `tint = mix(vec3f(.039,.162,.027), vec3f(.251,.202,.008), near_bar)`.
  - Step size `0.043 m` (clamped `1..114` steps, max `9 m`), stratified start `.5 + .91 * Sample[0].x` (zero white noise).
  - Uses `water_column(depth, d.y, a, a+step_m, EXTINCTION, DOWNWELLING)` from `stdlib/`.
  - **Air interface radiance invariance:** `under = column_image(...) / (WATER_IOR * WATER_IOR)` (and `incoming * (WATER_IOR * WATER_IOR)` when looking up from underwater).
- **World-space refracted bed trace (`pool.wgsl:17-48`):**
  - Orthographic `Underwater` atlas (`1152×2304` over `9.6×19.2 m` = **`8.33 mm/texel`**), storing `vec4f(bed_rgb, vertical_depth + .012)`.
  - 14-step adaptive march (`stride = clamp(.734 * gap / max(.152, -d.y), .013, .32)`) + 5-step bisection on vertical steps. Eliminates the classic screen-space artifact where a dry bank occludes the true refracted bed pixel.
- **Solar water glint (`water.wgsl:209`):** `pow(saturate(dot(reflect(d,n), sunlight())), 915.) * sun * .63`.
- **Dual-crest mirror reflection (`spray.wgsl:68-145`, `swim.wgsl:130-156`):**
  `return_through_wave` handles a secondary wave-crest bounce (48 steps × `0.006 m` + 7-step bisection) before a 7-step parallax `RearZ` search and 7-tap golden-angle filter with horizon renormalization (`1. - smoothstep(.033, .264, d.y)`).

### 3.4 Dual-Scale Indirect-Only Contact AO (`water.wgsl:77-112, 256-260`)
```wgsl
// Near (87 mm ball, max 56 px, dz <= 0.113 m):
dark += saturate(cos_n - .077) * (1. - smoothstep(.006, .094, len));
let near = dark * (1.94 / 16.);
// Mid (276 mm rock crevices, max 91 px, dz <= 0.364 m):
middle += saturate(cosine - .071) * (1. - smoothstep(.154, .362, len));
return 1. - min(.88, max(near * 1.33, middle * (2.276 / 16.)));
```
Applied **strictly to indirect light** (`rgb = max(vec3f(0.), rgb - (1. - ao) * surf.rgb)`), preserving crisp sunlight pools and wet specular hits in crevices. Using `max()` instead of multiplying avoids double-counting the same nearby ledge lip.

### 3.5 Sky, Mist & `moist_air` (`water.wgsl:60-74`, `spray.wgsl:147-182`)
- Wilderness sky: zenith `(.389,.868,1.524)` ↔ horizon `(.967,1.318,1.691)`, solar aureole `.27*l^4 + 2.741*l^26`.
- `moist_air`: up to `24 m`, `12..84` steps (`dt ≈ .232 m`), HG `g = .53`, height-sheared spray plume + crown green bounce `vec3f(.255,.376,.247)`, dual-offset `beam_transmission` (`±(.00063, -.00034, 0)`), frame-quartet quadrature jitter (no per-pixel noise).

---

## 4. Local Skylight & Sandbar-Bounce Portals (`openings.wgsl`)

6 perspective shadow maps (`1024×1024`, near plane `.07 m`, linear depth `.07 / max(.00001, 1.-z)`):
- Slots 0, 1, 2, 4, 5: sky canopy gaps integrating `green_tint * outside(p, UP) + sun * vec3f(.523,.594,.241)` over 64 golden-angle samples (`green_tint = (.703,.828,.673)` or `(.90,.917,.693)`).
- Slot 3 (**secondary bounce portal**): sandbar strip clamped to `[level(), level()+.729]`, integrating `ochre * (sun + sky_from_probe)` where `ochre = mix(vec3f(.217,.124,.057), vec3f(.407,.286,.148), smoothstep(.035,.191, p.y - level()))`.
- **PCSS soft shadow** (`openings.wgsl:104-135`):
  - 6-tap blocker search at `0.00391` UV scale; `spread = .176 * a.radius * (sum / hits) / (a.slope * clip.w)`, clamped `[.00147, .0213]`.
  - 8 (secondary) or 24 (primary) receiver-plane-biased PCF taps (`z = clip.w * (1. + 2.*a.slope*dot(tilt,q)) - .012`).
- **Disk-solid-angle BRDF** (`openings.wgsl:138-163`):
  - `projected = area / (area + r²)`, `falloff = smoothstep(.17, 1.206, r) * (1. - smoothstep(3.772, 6.643, r))`.
  - Disk-broadened GGX roughness: `disk_width = clamp(sqrt(rough*rough + sqrt(projected)*.601), .32, 1.)`, `f0 = .027`.
  - Double-sided: `lambert = m.body*max(0., cosine) + m.transmission*max(0., -cosine)`.

**Porting caveat:** `origins`, `aim`, `radii`, `slope`, `scale`, and slot-3's `valley_floor` test are hardcoded to Fern Bank's gorge. In `stdlib/`, represent each portal as a generic `Aperture` uniform/storage record with a `kind: u32` (`SKY_GAP` vs `BOUNCE_PATCH` with explicit albedo/normal).

---

## 5. Film & Display Transform (`film.wgsl`)

- `film.wgsl` is **17 lines** and already delegates tonemapping to `stdlib::post::display::agx_display` via `{{DISPLAY}}(c * exp2(Controls[3].w))`.
- Only linear-radiance modes (`0, 2, 6, 7, 15, 18`) are display-mapped.
- Mode `16u` (surface ID + 16-bit quantized distance) applies exact byte-preserving sRGB encoding (`round(c*255.)/255.`), avoiding half-float mantissa loss.
- Diagnostic modes (`1, 3..5, 9..14, 17, 19..21`) pass raw linear values straight through.
- **vs `ravine_loft`:** Replacing `ravine_loft`'s hardcoded ACES curve `(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14)` × `1.08` with `agx_display` + exposure stops immediately fixes ACES's yellow-shifting of bright backlit greens and clipped waterfall highlights.

---

## 6. Recommended Wave 2 `stdlib/` Extraction Plan (Priority Order)

All targets are pure WGSL (zero scene-specific names, zero hardcoded world coordinates, parameterized structs):

1. **`stdlib/lighting/cuticle_brdf.wgsl`** *(Highest visual ROI, lowest effort, ~90 LOC)*
   - Extract `ggx_aniso`, `leaf_energy_split`, `shade_tissue_direct` (wrap front/back + transmitted-sun diffuse-only channel + anisotropic cuticle + wet coat sheen), and `indirect_specular_sh` (floored `glossy_radiance`).
   - Parameterize `f0_dielectric`, `f0_leaf`, `aniso_aspect`, `coat_rough_floor`, `specular_floor` (`0.072`).
2. **`stdlib/lighting/sun_leaf_depth.wgsl`** *(Backlit canopy core, ~70 LOC)*
   - Generic helpers for 2-layer depth + `LeafTint` sampling (`after_first_bias`, `leaf_flux_between_layers`, `pcss_sun_path` with `0.00465 rad` solar disk and receiver-plane slope bias).
3. **`stdlib/lighting/sh_voxel_gi.wgsl`** *(2-bounce L2 SH GI, ~180 LOC)*
   - Parameterize `GridBounds { origin, cell_width, dims, mip_offsets }`, `DonorStyle { rock, moss, sand, wood, leaf, opacity_solid, opacity_leaf, back_leaf_inject, back_leaf_return }`.
   - Reuse existing `ravine_merge_octant_12path` and `sector_direction` / `DiffuseSH`.
   - Provide optional toggle between 1-bounce (cheap) and 2-bounce (full `return_light` + re-gather). Keep `water_donor` as an optional hook callback/buffer.
4. **`stdlib/lighting/water_optics.wgsl`** *(Water column + wet shadow + submerged fill, ~160 LOC)*
   - Parameterize `WaterMedium { ior, downwelling_kd, extinction_c, sky_scatter, beam_scatter, hg_g, fines_backscatter, fines_near_tint, fines_far_tint }`.
   - Reuse `water_column()` and `sphere_occlusion()`.
   - Export `wet_coverage_plane_pcf`, `wet_shadow_parallax`, `column_volume_sample`, `column_integrate`, `below_plane_fill`, `trace_orthographic_bed` (14-step + 5-step bisection), and `dual_scale_contact_ao`.
5. **`stdlib/lighting/aperture_portals.wgsl`** *(Local skylight & bounce portals, ~120 LOC)*
   - Generalize `openings.wgsl` to read `array<Aperture>` + `aperture_count` from storage/uniform buffer (removing all 6 hardcoded coordinates and `valley_floor`).
   - Preserve PCSS 6-tap blocker search, receiver-plane PCF, solid-angle disk GGX broadening, and double-sided transmission.
6. **`stdlib/post/display.loft` (already exists!)**:
   - Switch `ravine_loft` and new scenes off the hardcoded ACES fit in `ravine_water_and_post.wgsl:279` to `agx_display` + exposure stop.

### Subtle Traps Wave 2 Builders Must Avoid
- **Never apply `contact_ao` to direct sunlight** — subtract `(1. - ao) * indirect_rgb` (as `water.wgsl:260` does).
- **Never multiply vertical `Kd` twice** — `ColumnLight` stores *only* the oblique excess `exp(-h*(1/ray.y - 1)*Kd)`; `water_column()` integrates the vertical leg.
- **Never forget `n²` radiance scaling** across the water plane (`/(n*n)` air-side looking in, `*(n*n)` underwater looking out).
- **Never branch divergently on height across a leaf straddling the waterline** — blend dry/submerged fill smoothly with `smoothstep(.002, .062, h)` (documented Metal bug workaround in `surface.wgsl:493-496`).
- **Never feed `LeafTint` forward scatter into specular GGX** — leaf transmission is diffuse/subsurface only.
- **Never interpolate raw `WaterZ` depths before testing** — evaluate tangent-plane `step()` per texel, then bilinearly blend the 4 binary/coverage tests.
