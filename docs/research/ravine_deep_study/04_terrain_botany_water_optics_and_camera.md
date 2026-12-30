# Ravine Deep Study — Part 4: Terrain & Botany Shading, Water Optics, Temporal History, Camera Lens & Runtime DAG (M20, M23–M28)

> **Scope:** Captured WGSL modules **M20** (`Rock, vegetation and shadows`, 138,702 B, 2,828 lines), **M23** (`Water optics and volumes`, 116,162 B, 2,553 lines), **M24** (`History and lens`, 59,290 B, 1,332 lines), **M25** (`Exposure meter`, 1,628 B, 37 lines), **M26** (`Lens drainage`, 3,341 B, 79 lines), JavaScript/WASM runtime **M27** (`main.js`, 8,895 B, 242 lines) and **M28** (`ravine.js`, 66,048 B, 1,505 lines), plus execution telemetry in [`flight.json`](../../../out/studies/ravine-20261228/flight.json), [`modules.tsv`](../../../out/studies/ravine-20261228/modules.tsv), and [`2026-12-28_ravine.md`](../../../agent_notes/2026-12-28_ravine.md).
>
> **Companion parts:** [Part 1: Materials, Canopy GI & Wind (M0–M6)](./01_materials_canopy_gi_and_wind.md) · [Part 2: Hydrodynamics, Plunge & Waves (M7–M14)](./02_hydrodynamics_plunge_and_waves.md) · [Part 3: Impacts, Spray, Bubbles & Filaments (M15–M19, M21–M22)](./03_impacts_spray_bubbles_and_filaments.md) · [Master Index](./README.md)

---

## Tier 0 — Top-Level Architecture

Modules **M20** and **M23–M28** form the **view-dependent shading, optical transport, temporal reconstruction, wet-camera optics, and browser/WASM execution engine** of Ravine. Rather than treating rock, foliage, water, spray, underwater caustics, and temporal antialiasing as disconnected effects, Ravine threads **five shared physical invariants** across every pass in this half of the pipeline:

1. **One Unified Air/Water Boundary on a Curved 67 mm Port:** `rimHeight(d)` / `mediumBoundary(d)` ([`gpu24.wgsl#L721-L741`](../../../out/studies/ravine-20261228/wgsl/gpu24.wgsl#L721-L741)) evaluates the exact signed height above the rippled water surface at a curved glass port `0.067 m` in front of the pupil. The **identical** sign predicate governs `volume`, `jetVolume`, `continuous`, `dispersed`, `composite`, `temporal` (signed-range medium tag), and `lens` (curved capillary meniscus).
2. **One Shared Physical State Driving Geometry, Shading, Reflections & Motion:**
   - **Wind:** `gustNow`/`gustLast` (`64×80×224` RGBA16F) displace branches, leaves, moss shoots, and depth-only shadows identically at $t$ and $t - \Delta t$, while rock/bark/moss materials evaluate at **rest position** `rest = p - shift` so textures never swim across moving limbs.
   - **Water level & habitat:** `riverHeight`, `channelShore`, and `feederState` from the `torrent` atlas (`2048×3648` RGBA16F) drive rock wetness, shoreline borrowing, and the `habitat()` formula shared verbatim by rock-surface velvet (`shadeRock`) and instanced 3D moss geometry (`shoot`).
   - **Ballistic folds:** `launch(inlet.x, born)` and `attached(...)` reconstruct waterfall surface velocity and previous-frame position analytically from birth time, keeping temporal reprojection and shutter blur locked to the actual falling water.
3. **Hybrid Deferred Geology + Forward Foliage/Moss + 7-Slice Interface G-Buffer (`surfaces[0..6]`):** Subpixel rock/cobble/bark meshes write compact attributes (`terrain`) and shade once in `geology`, whereas leaves (`botany`, `drift`) and 3D moss (`moss`) shade forward (bypassing `geology` via `material.a == 0`). Transparent water surfaces, waterfall curtains, additive spray filaments, and clean un-foamed scene radiance pack into a 7-layer `960×540×7` RGBA16F array (`T54`, `surfaces`), allowing `continuous`, `dispersed`, `composite`, `temporal`, and `lens` to compose multi-layer optical paths without losing underlying depth or parallax.
4. **Medium-Aware, Multi-Layer Temporal History & Optical Post-Processing:** `temporal` (`M24`) tracks four distinct motion regimes (rigid + wind-displaced solids, ballistic waterfall sheets, airborne filament clouds, dominant foreground droplets) while encoding the camera-side medium in the **sign of retained range** (`±distance`), completely preventing cross-waterline history leaks. `meter` (`M25`) runs a 2,048-tap linear exposure reduction on GPU, and `lens` (`M24`) integrates meniscus refraction, droplet beads (`cap`), dual-conjugate bokeh (`surfaces[6]`), filmic tone mapping, and optional port-film drainage (`M26`).
5. **Four-Cadence WebGPU Execution Driven by Hysteresis Resolution Control:** `ravine.js` (`M28`) exposes 5 WASM entry points (`create`, `frame`, `frame_pending`, `latency_ms`, `resize`) over 278 WebGPU bindings, while `main.js` (`M27`) paces a non-accumulating 60 Hz clock and adapts pixel budget across 7 tiers (`720p`–`2160p`) with fast burst shedding and slow promotion.

```mermaid
flowchart TD
    subgraph S0["Shared World & Hydrodynamic Atlases (M0–M19)"]
        GUST["gustNow / gustLast<br/>64x80x224 RGBA16F"]
        PROBES["probes (M6)<br/>480x88x272 RGBA16F"]
        TORRENT["torrent atlas (T17)<br/>2048x3648 RGBA16F<br/>channel/shore/foam/rings/12 cubes"]
        PHOTONS["photons (T18, M8)<br/>1024x1536 RGBA16F"]
        DEEPSHADOW["deepShadow (T42, M14/M15)<br/>128x272x128 RGBA8"]
        CACHE["cache (T07, M1–M3)<br/>1024x1024x20 + carbonate T09"]
    end

    subgraph S1["M20: Shadows, Mirrors, Geometry & World Shading"]
        SH["P42/P43: shadow & shadowLeaves<br/>4096x4096 depth32F (g.light.w=2)"]
        MIR["P47/P51/P52: mirroredTerrain/Botany/sky<br/>Planar mirror (w=1) & Upward dome (w=4)"]
        GBUF["P44/P45/P48/P49/P50: terrain/opening/botany/moss/drift<br/>4x RGBA16F Opaque MRT + depth"]
        GEO["P46: geology<br/>Deferred rock/sand/cobble/bark shading"]
    end

    subgraph S2["M22 & M21: Water & Dispersed Interfaces (surfaces[0..6])"]
        SURF["P53/P54/P59: surface / curtain / filaments<br/>Writes surfaces[0..4] & spray moments"]
        MIST["P57/P58: mist (particle / sorted)<br/>Dual-target RGB + motion/coverage"]
    end

    subgraph S3["M23: Water Optics & Participating Volumes"]
        VOL["P60: volume (480x270)<br/>48-step air shafts / 24-step UW beams"]
        JVOL["P61: jetVolume (480x270)<br/>Up to 301 steps: spindrift vs entrained"]
        CONT["P62: continuous<br/>river / fallingWater / under (TIR+Snell)<br/>Writes color+range & surfaces[6] clean"]
        DISP["P63: dispersed<br/>clearSpray (2(i-j)) + beads -> surfaces[5]"]
        COMP["P64: composite<br/>apertureSpray (88t) + aerialPerspective (3x3) + scatterJet"]
    end

    subgraph S4["M24–M26: History, Metering & Wet Lens"]
        METER["P68 (M25): meter<br/>2048-tap center-weighted -> 16B state"]
        TEMP["P65 (M24): temporal<br/>5-tap Hermite + 4 motion modes + signed medium tag"]
        CAP["P66 (M24): bead / cap (additive)<br/>+ M26 flow (160x96 drainage PDE, standby)"]
        LENS["P67 (M24): lens -> bgra8unorm<br/>Meniscus + beads + 65t dual bokeh + ACES film"]
    end

    GUST & PROBES & TORRENT & PHOTONS & CACHE --> SH & MIR & GBUF & GEO
    GBUF --> GEO --> CONT
    MIR & SURF & DEEPSHADOW --> VOL & JVOL & CONT & DISP
    VOL & JVOL & CONT & DISP --> COMP --> MIST --> METER
    COMP & MIST --> TEMP --> LENS
    METER & CAP --> LENS
```

### Shared Uniform Contract (`Globals`) & View-Mode Multiplexer (`g.light.w`)

All view-dependent shaders (M20, M23, M24) bind identical `Globals` (`1,248 B` uniform buffer, [`gpu20.wgsl#L5-L13`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L5-L13)):
- Matrices: `vp`, `inv`, `sun`, `sky`, `history`, `mirror` (`mat4x4f` each), plus `windows: array<mat4x4f, 6>` (6 directional sunlight shaft shadow cameras).
- Camera & timing: `eye` (`xyz` position, `w` simulation time $t$ in seconds), `light` (`xyz` sun unit direction, `w` **render-pass mode flag**), `res` (`xy` shade resolution, `z` frame counter, `w` frame $\Delta t$), `motion` (`xyz` camera velocity, `w` time since surfacing), `wake` (`xz` wake center, `y` wake age, `w` port wetness bitmask: bit 0 = beads, $\ge 2$ = running film), `sampleOffset` (`xy` subpixel TAA jitter undo, `zw` display inverse texel size), `domeShift` (`xyz` displacement since dome capture, `w` validity flag), `priorEye` (`xyz` previous camera position, `w` previous wind time), `windOrigin` (`xyz` grid min, `w` voxel size), `breeze` (`x` wind clock).
- Waterfall & probe metadata: `brink`, `impact` (`vec2f`), `lipWidth`, `lipHeight`, `jetSpeed`, `flightTime`, `sources: array<vec4f, 6>`, `rockPools: array<vec4f, 12>` (12 static cube probe positions: `0..3` upstream channel, `4..7` downstream channel, `8..11` vertical waterfall axis).

The single scalar `g.light.w` multiplexes **five distinct render roles** across M20 shaders:

| `g.light.w` | Pass Role | Vertex Projection | Clipping / Filtering Behavior |
|---:|---|---|---|
| `0.` | Main camera (`terrain`, `botany`, `moss`, `drift`) | `projectPoint` lifts submerged bed ($y<0$) when `eye.y > 0.041` | Tracks wind motion (`trackWind() == true` when `res.w > 0`) |
| `1.` | Planar reflection (`mirroredTerrain`, `mirroredBotany`, `sky`) | Standard `g.vp` from mirrored eye | Clips $y < -0.019$ (above water) or $y > 0.019$ (underwater); dual-side when `abs(eye.y) <= 0.087`; `2.44×` wider footprint mip bias ([`gpu20.wgsl#L1253`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1253)) |
| `2.` | Sun shadow map (`shadow`, `shadowLeaves`) | Applies `branch`/`blade` wind + `solarPoint` Snell projection | Moving casters only per frame; static geometry baked at startup |
| `4.` | Upward stereographic canopy dome (`1080×1080`) | `windowClip(p)` stereographic Snell-window projection | `surfaceObserver(p)` computes air-leg specular vector; clips $y < -0.23$ |
| `8.` | Startup static cube probes (12 × 6 faces) | Standard `g.vp` | Lightweight shading branch in `mirroredTerrain`/`mirroredBotany` |

---

## 1. M20 — Rock, Geology, Wetness/Habitat, Moss, Botany, Rooted Wind Bends & Shadows

- **Source:** [`gpu20.wgsl`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl) (`138,702 B`, `2,828` lines)
- **Entry points (15):** `fullscreen` (L52), `shadow` (L970), `shadowLeaves` (L977), `solid` (L1001), `drift` (L1031), `geometry` (L1070), `sky` (L1077), `mirroredTerrain` (L2033), `terrain` (L2064), `opening` (L2074), `geology` (L2080), `mirroredBotany` (L2094), `botany` (L2131), `shoot` (L2697), `moss` (L2786).
- **Pipelines:** `P42` (`shadow`), `P43` (`shadowLeaves`), `P44` (`solid`/`terrain`), `P45` (`fullscreen`/`opening`), `P46` (`fullscreen`/`geology`), `P47` (`solid`/`mirroredTerrain`), `P48` (`geometry`/`botany`), `P49` (`shoot`/`moss`), `P50` (`drift`/`botany`), `P51` (`geometry`/`mirroredBotany`), `P52` (`fullscreen`/`sky`).

### 1.1 Deferred Geology vs. Forward Foliage/Moss & Snell-Refracted Projection

Ravine splits opaque rendering into a **4-attachment `Opaque` MRT** (`RGBA16F × 4` + `depth32float`, [`gpu20.wgsl#L2058-L2075`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2058-L2075)):
- `@location(0) data`: For `terrain`, packed normal `n` (with `length(n) = 1 + a.uv.y` on `mat >= 7` or `mat < 0.5` to smuggle contact/runoff without an extra channel) and true world `p.y` in `.w`. For forward `botany`/`moss`/`opening`, pre-shaded linear RGB + world `p.y` (or `1.` for sky).
- `@location(1) pigment`: For `terrain`, `vec4f(rgb, mat + 1.0)`. For `botany`/`moss`/`opening`, `vec4f(0.)` — signaling `geology` ([`gpu20.wgsl#L2084`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2084)) to pass `@location(0)` through untouched (`if (material.a < 0.5) return surface;`).
- `@location(2) displacement`: World-space backward motion vector `a.previous` (consumed later in `temporal` via the recycled `canopy` binding slot, [`gpu24.wgsl#L1018`](../../../out/studies/ravine-20261228/wgsl/gpu24.wgsl#L1018)).
- `@location(3) shift`: Current wind displacement `a.shift` so `geology` recovers exact **rest position** `rest = p - shift` ([`gpu20.wgsl#L2088`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2088)) before evaluating procedural strata and bark.

**Snell-Refracted Vertex Lift (`projectPoint`, [`gpu20.wgsl#L988-L1000`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L988-L1000)):**
When viewing from air (`g.light.w == 0.`, `g.eye.y > 0.041`), submerged geometry ($p_y < 0, p_z < 10$) is lifted *before* rasterization to its flat-interface apparent depth using `airLeg(r, h, -p.y)` (4-iteration Newton solve, §2.3):
$$y_{\text{apparent}} = \eta \frac{h}{\sqrt{h^2 + (1 - \eta^2)\,\ell^2}}\,p_y, \qquad \eta = 0.75019, \; 1 - \eta^2 \approx 0.43722$$
blended smoothly by $k = \text{ramp}(0.04, 0.32, h)\,\text{ramp}(10, 8.34, p_z)$. Because `terrain` stores the true unlifted $p_y$ in `data.w`, `geology` restores `p.y = surface.a` before shading ([`gpu20.wgsl#L2086-L2087`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2086-L2087)), while `river` in M23 applies only the *residual* wave-normal perturbation on top of the already-Snell-lifted bed!

### 1.2 Shared Lighting, Two-Band Shadows & Directional Canopy Radiance

1. **Snell-Projected Sun Shadow (`solarPoint` & `sunDisk`, [`gpu20.wgsl#L59-L124`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L59-L124)):**
   Submerged receivers shift horizontally onto the air-side refracted solar line:
   $$\mathbf{p}_{\text{sun}} = \mathbf{p} + \max(0, -p_y)\left(\frac{\mathbf{w}_{xz}}{w_y} - \frac{\mathbf{s}_{xz}}{s_y}\right), \qquad \mathbf{w} = \text{refract}(-\mathbf{s}, \hat{\mathbf{y}}, 0.75019)$$
   `sunDisk` separates **near contact occlusion** from **high canopy penumbra** using the same `4096×4096` depth map (`sunMap`):
   - **4-tap local band** compares PCF at `z = clip.z - 6.7e-5` vs `near = min(z - 1.42/63, mix(z, opening.z - 0.037/63, ramp(0, 0.19, depth)))` with fixed light-space step `vec2f(1/32, 1/56) * vec2f(0.00419, 0.00332)` (no frame jitter so sun flecks never swim): $\text{contact} = \text{sat}(1 - 0.25(\text{far} - \text{mask}))$. Early-outs if `< 1e-4`.
   - **8-tap 3-slice blocker search** along a Vogel spiral rotated by $(-0.73737, 0.67549)$ (golden angle $\approx 2.39996\text{ rad}$) evaluates depth bands `[near, near - 3.63/63, near - 8.51/63]` to estimate blocker distance:
     $$d_{\text{blocker}} = \frac{7.1 \cdot 0.72 + 1.81 S_0 + 6.14 S_1 + 11.38 S_2}{0.72 + S_0 + S_1 + S_2}$$
   - **28-tap variable penumbra PCF** over cone radius `step * 0.00465 * (d_blocker + standOff)` returns `contact * canopyLight / 28`.
2. **6 Depth-Buffered Sunlight Shaft Portals (`shaftLight` & `windowLight`, [`gpu20.wgsl#L1108-L1178`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1108-L1178)):**
   Six directional light windows (`g.windows[0..5]`, `g.sources[0..5]`, depth stored in layers `1..6` of `skyMap` `1792×1792×7`) inject sunlit gorge bounce and warm sand bounce. Each runs a 22-tap golden-angle PCF filter (with an 8-tap blocker search for wide sand emitters `id >= 4`) and combines main + local sources by first-moment direction averaging.
3. **Separated Directional Sky + RGB Bounce (`ambient`, [`gpu20.wgsl#L1182-L1221`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1182-L1221)):**
   Reads 6 RGBA16F texels packed horizontally across `probes` (`480×88×272` = `6 × 80 × 88 × 272`, 20 cm cells, domain `[-8, 8] × [-4, 13.6] × [-30, 24.4]` m, [`gpu20.wgsl#L125-L128`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L125-L128)):
   - Texel `0` (`probe`): `.rgb` = RGB bounce mean, `.a` = local broad visibility.
   - Texel `1` (`direction`): `.xyz*2 - 1` = sky-opening first moment $\mathbf{o}$, `.a` = sky through-visibility.
   - Texels `2, 3, 4` (`x, y, z`): `.rgb` = directional RGB bounce first moments $(\mathbf{m}_x, \mathbf{m}_y, \mathbf{m}_z)$; `.a` = off-diagonal sky second moments $(M_{xy}, M_{xz}, M_{yz})$.
   - Texel `5` (`span`): `.xyz` = diagonal sky second moments $(M_{xx}, M_{yy}, M_{zz})$, `.w` = sky scalar weight $S_0$.

   Evaluating against normal $\mathbf{n}$:
   $$E_{\text{sky}}(\mathbf{n}) = S_0\bigl(0.375 + 2\,\mathbf{n}\cdot\mathbf{o}\bigr) + 1.875\Bigl(\sum_i n_i^2 M_{ii} + n_x n_y M_{xy} + n_x n_z M_{xz} + n_y n_z M_{yz}\Bigr)$$
   $$\text{visible} = \frac{\max(0.068\,S_0, E_{\text{sky}})}{1 + 0.86\max(0, E_{\text{sky}})}, \qquad \mathbf{B}_{\text{bounce}}(\mathbf{n}) = \max\bigl(0.116\,\mathbf{B}_0,\; \mathbf{B}_0 + 1.79(n_x\mathbf{m}_x + n_y\mathbf{m}_y + n_z\mathbf{m}_z)\bigr)$$
   Because sky moments and colored bounce moments live in separate channels, green light bouncing up from foliage **never tilts the inferred overhead sky opening**.
4. **Volumetric Cumulus Sky (`daylight`, [`gpu20.wgsl#L138-L170`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L138-L170)):**
   Combines Rayleigh air-mass scatter `1 - exp(-vec3f(0.095, 0.228, 0.491) / max(0.052, d.y))`, Henyey-Greenstein-like forward phase `0.0059 / pow(1.72 - 1.687*mu, 1.5)`, an 8-step raymarch through 3D turbulent `structureField` (`T08`, `96³`) with a secondary sun-extinction tap (`p + sun * 0.062`), and solar disc `60*ramp(0.999978, 0.999993, forward) + 6*pow(forward, 1042)`.

### 1.3 Rooted Wind Bending, Contact Push & Exact Motion Vectors (`M20` L871–987)

Every dynamic plant part samples `gustNow` and `gustLast` (`64×80×224` RGBA16F, `.xyz` = trunk/current displacement, `.w` = leaf gust loading) with a **waterline-isolated UV clamp** (`windUVW`, [`gpu20.wgsl#L878-L885`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L878-L885)):
$$y_{\text{clamped}} = \begin{cases} \min(-\tfrac{1}{2}\Delta_w, p_y) & \text{aquatic} \\ \max(+\tfrac{1}{2}\Delta_w, p_y) & \text{aerial} \end{cases}, \qquad \mathbf{uvw} = \frac{(p_x, y_{\text{clamped}}, p_z) - \mathbf{o}_{\text{wind}}}{\mathbf{N}_{\text{grid}}\,\Delta_w}$$
preventing trilinear filtering from leaking underwater current agitation onto dry bank ferns (or air gusts onto submerged fronds).

- **Woody trunks & limbs (`branch`, L906–913):** Active for `id ∈ {2, 5, 6, 7, 10}`. Displacement `at = windSample(uvw).xyz`; exact backward motion delta `delta = lastWind(uvw).xyz - at` when `trackWind()` is true (`g.light.w == 0 && g.res.w > 0`).
- **Rooted leaves, ferns & aquatic blades (`leafLoad` & `blade`, L918–952):** Parameterized by flexibility weight $w = \text{a.n.w} \in [0,1]$ ($k = w^2$, so displacement is identically **zero at the root node**) and `kind = code & 7`:
  - **Aquatic (`kind == 2`):** Camera wake drag `ramp(0.46, 0.074, d) * 1.14 * (p - eye)` + wave ripple `sin(p·(7.84, 5.57, 3.54) - 4.04*t + air.w)` scaled by $k = w^2$; rotational twist `w * (0.092*air.w + 0.087*ripple)`.
  - **Aerial (`kind != 2, 7`):**
    - Camera brush-aside push: `push = ramp(0.597, 0.094, d) * vec3f(1.58*dx, dy - 0.569, 1.58*dz)`.
    - Out-of-phase flutter (for broadleaf `kind == 3`, `phase = 2.4 * f32(code >> 3)`):
      $$\text{flutter} = \sin\bigl(\mathbf{p}\cdot(6.13, 7.23, 5.81) - 6.415\,t + 1.273\,a_w + \phi\bigr)$$
      $$\text{twist} = \sin\bigl(\mathbf{p}\cdot(7.44, -4.78, 8.38) - 9.15\,t + 0.622\,\text{flutter} - \phi\bigr)$$
    - Flexibility profile: `flex = k` for broadleaf, `0.661*k + 0.339*w` for fronds/palms; shift $\Delta\mathbf{p} = \mathbf{a}_{xyz} + \text{flex}\cdot(\text{wave} + (-0.002, 0.012, 0.004)\,\text{twist}) + k\,\text{push}$, and normal rotation vector `turn = vec3f(0.781, -0.239, -0.576) * at.w` applied in `geometry` as `n = normalize(a.n.xyz + cross(turn, a.n.xyz))` ([`gpu20.wgsl#L1074`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1074)).
  - **Exact Dual-Time Evaluation:** `blade` calls `leafLoad` twice — once with `(observer(), g.breeze.x, gustNow)` and once with `(g.priorEye, gustLast)` — returning `delta = prev - now` so camera contact pushes and fast gusts produce exact motion vectors with zero lag.
  - **Shadow Synchronization (`shadow` / `shadowLeaves`, L970–984):** When `g.light.w == 2.`, moving woody geometry applies `branch(p, id).shift` and moving foliage applies `blade(p, a.n.w, code).shift` before `solarPoint(...)`, keeping moving shadows locked to swaying silhouettes.

### 1.4 Rock Geology, Shore-Height Borrowing, Wetness & Shared Moss Habitat

#### Derivative-Free Biplanar Projection (`footprint`, `axes`, `biplanar`, `materialSlope`, L1233–1281)
Rather than `dpdx`/`dpdy` (which blow out mip levels across pebble/twig depth silhouettes), M20 projects a pixel cone onto the tangent plane:
$$\ell = \log_2\Bigl(\max\bigl(0.001,\; 1024 \cdot r_{\text{px}} \cdot \max(0.11, |\mathbf{n}\cdot\mathbf{v}|)^{-0.38}\bigr)\Bigr) - 0.66, \qquad r_{\text{px}} = \frac{|(\mathbf{VP}\,\mathbf{p})_w|\cdot 1.1547}{\text{res}_y}\cdot \begin{cases}2.44 & \text{mirror}\\1 & \text{else}\end{cases}$$
`axes(n, level)` computes $q = n^4$, drops the smallest axis, subtracts $\min(q_x, q_y, q_z)$ from the remaining two so the departing axis fades cleanly to zero before switching, and evaluates **only 2 planar taps** (`biplanar`) instead of 3, reading paired pre-filtered slope pages (`rockSlopes=15`, `soilSlopes=16`, `gravelSlopes=17`, `leafSlopes=18`, `cobbleSlopes=19`) at matching mip `f.level + log2(scale)`.

#### Shore-Height Borrowing, Rainfall & Shared Moss Habitat (`rainfall`, `habitat`, `shadeRock`, L1416–1500)
`shadeRock` computes local `waterline = p.y - h_water(p.xz)` by blending three hydrodynamic water-height sources so exposed rock wets identically to the live water level:
1. Default downstream/pool surface: `riverHeight(p.xz) = channelState(p.xz).x * ramp(7.21, 8.29, p.z)` (`0` in the pool).
2. **Shore-height borrowing (`p.z > 8.13`):** Blends smoothly to `p.y - channelShore(p.xz).x` via `ramp(8.13, 9.81, p.z)` ([`gpu20.wgsl#L1479-L1482`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1479-L1482)), where `channelShore` (packed by M7) carries the level of neighboring wet channel cells onto dry bank rock.
3. **Upper feeder stream (`p.z < -24.79, p.y > 4, |p.x + 1.42| < 1.36`):** Blends to `p.y - feederState(p.xz).x` by $\sqrt{\text{stream}}$.

From `substrate(rest, f)` (5 biplanar geological scales: `weather` at `0.163`, `large` strata at `0.481`, `ridges` at `1.14`, `micro` at `1.55`, `breakup` at `3.86`), `rainfall` (L1435–1444) computes:
- Spray mist: $\text{mist} = \text{ramp}(4.21, 1.02, \|(\mathbf{p}_{xz}-\mathbf{p}_{\text{impact}})\odot(0.92,0.83)\| + 0.34\,w_r)\cdot\text{ramp}(5.73, 3.49, p_y)$
- Vertical drip streaks: `drips = biplanar((0.92x, 0.085y, 0.92z), f, 0.84, 0)`
- Tide band: $\text{tide} = 0.22 + 0.11\,w_g + 0.19\,(d_r - 0.5)$
- Creek outwash: $\text{outwash} = \text{ramp}(6.39, 11.31, p_z)\,\text{ramp}(2.84, 1.58, |p_x|)\,\text{ramp}(0.86, 0.047, \text{waterline} + 0.27(w_r - 0.47))$
- Base wetness: $\text{wet}_{\text{rain}} = \max\bigl(\text{ramp}(\text{tide}, -0.038, \text{waterline}),\; \text{ramp}(0.24, 0.83, \text{mist} + 0.32\,d_r),\; \text{outwash}\bigr)$, further augmented on limestone (`mat < 0.5`) by seepage `seep = sat(2.34*tint.b + 0.54*contact)` and joint wicking `wick = ramp(0.062, 0.384, waterline) * joint`.

**Shared Habitat Equation (`habitat`, [`gpu20.wgsl#L1446-L1456`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1446-L1456)):** Called with identical substrate and rainfall formulas by both `shadeRock` (L1562) and 3D moss vertex shader `shoot` (L2770):
$$\text{potential} = \text{moisture} + 0.51(w_r-0.5) + 0.43(w_g-0.5) + 0.32(L_g-0.48) + 0.47(m_r-0.5) + 0.16(m_g-0.51) + 0.112\,g$$
$$\text{scour} = \text{outwash}\bigl(0.059 + 0.276\,\text{ramp}(0.73, 0.19, n_y) + 0.181\,d_r\bigr), \qquad \text{shear} = 0.13\,\text{ramp}(0.34, 0.74, L_g) + 0.47(R_b - 0.48)$$
$$\text{habitat} = \text{ramp}\bigl(0.286, 0.479,\; \text{potential} - 0.107\,\text{wet} - \text{scour} - \text{shear}\bigr)\cdot\text{ramp}\bigl(-0.057, 0.207 + 0.09\,\text{creek},\; \text{waterline} + 0.078\,w_g\bigr)$$
Because rock velvet and 3D shoot height both evaluate `habitat(...)`, individual 3D moss rosettes appear *only* where the underlying stone moss mat thrives, thinning smoothly into scoured creek beds and flooded margins.

#### Close-Range Micro-Geometry & Material Branches (`shadeRock`, L1501–2031)
- **Material dispatch by `mat` (`a.tint.a`):**
  - `mat < 0.5`: Stratified karst limestone + calcite veins + iron oxide bleed + crustose lichen + velvet moss + biofilm below `p.y < -0.046` + animated wet runoff film (`wetWall` reflecting the glowing waterfall axis via analytical closest-point Gaussian cone integral, L1396–1414).
  - `0.5 <= mat < 1.5`: Alluvial sand, silt, high-water detritus bands, `alluvium` (`1280×4096` R8) contact AO, plus close-range **`resolveGravel`** (L1284–1322): 32 linear + 4 bisection parallax heightfield steps against page 8, 8-step sun micro-shadowing, and 4-tap gravel-cavity sky horizon.
  - `mat < 1.5` close-range dissolution (**`etchedPoint`** & **`rockHorizon`**, L1326–1394, active within `5.83 m`): Ray-marches 22 linear + 4 bisection steps directly into the 3D cyclic `carbonate` volume (`T09`, `128³`), computes 4-corner tetrahedral gradients (`crystalSlope`) across 3 scales (`1.743×`, `5.953×`, `21.431×`), and evaluates 4-direction sky horizon + 9-step direct sun occlusion.
  - `4 <= mat < 5`: Submerged driftwood (`atan2` radial bark + algae film).
  - `7 <= mat < 7.93`: Growing tree trunks/boughs using unit-vector ring angle (`tint.xy`, wrapped cleanly across seam via `atan2`) + longitudinal meter coordinate `tint.z` (wrapped `fract(z*0.531+0.5)-0.5` in `terrain` before FP16 storage), reconstructing screen-space tangent frames via `dpdx`/`dpdy`.
  - `mat > 7.93` (from `id == 10`): Exposed wood wound end-grain with growth rings and radial cracks.
  - `mat > 8.5` (from `id == 9`): Individual water-polished cobbles; fractional part encodes 7-bit stone ID (`round(fract(mat)*128)`) seeding a per-stone bedding plane and orthonormal 3D `carbonate` cut matrix (`basis`) so mineral veins never cross cobble seams.
- **Wet darkening & underwater caustics (L1960–2029):** Wetness darkens albedo by `1 - wet * (0.41 - 0.156*submerged)` and lowers roughness toward `0.28` (rock) or `0.53 -> 0.283` (sediment). Below `waterline < 0`, direct light samples `waveBundle(p)` (combining coarse and camera-snapped fine caustic grids from `photons` + 16-slice depth-focused `beamFocus`) with Beer attenuation `exp(waterline * vec3f(0.46, 0.193, 0.253))` and Snell-exit `sunDisk(p, n0, hit, -waterline)`.

### 1.5 Botany, Floating Leaves (`drift`), Anisotropic Cuticle & 3D Moss (`shoot`/`moss`)

1. **Botany (`leafColor`, [`gpu20.wgsl#L2134-L2587`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2134-L2587)):**
   `code = u32(round(a.tint.a)) & 255` packs material class (`0`=palm, `1`=tropical/broad, `2`=aquatic/epiphyte, `3`=broadleaf, `4`=bamboo when `(code & 135) == 129`, `5`=Asplenium fern with abaxial spore rows `sori`, `6`=flower petal, `7`=submerged litter) + 4–5 bit per-leaf `seed`. Offset `+256` marks floating leaf lamina; `+512` marks floating petiole (`drift`, L1031–1068, generating `400` lamina quads + `36` petiole quads = `2,616` vertices per floating leaf instance for `192` instances!).
   - **Two-sided canopy transmission:** Evaluates `ambient` on both `+facing` and `-facing` normals (`p ± 0.17*facing`), filtering back-side light through chlorophyll (`vec3f(1.31, 1.11, 0.61)`) and thickness-dependent Beer absorption `exp2(-vec3f(1.43, 0.787, 1.52) * (wall + 0.32*necrosis) * fade)`.
   - **Anisotropic `cuticle` (L2109–2125):** Integrates 3 sky-slit samples along the gorge axis with anisotropic Gaussian microfacet width `vec2f(4.46, 1.734)` (sharp along longitudinal fibers, broad across the folded blade) for palm, bamboo, and fern cuticles.
   - **Camera-contact normal tilt (L2400–2410):** Projects the camera push vector onto the blade axis so specular highlights bend smoothly as a frond brushes past the lens.
2. **Procedural 3D Moss (`shoot` / `feather` / `spore` / `moss`, [`gpu20.wgsl#L2588-L2828`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L2588-L2828)):**
   Each root point in `B036` (`Moss roots`, 89.43 MiB vertex buffer) expands into one of three procedural morphologies selected by `vertex_index`:
   - `i < 108`: 9-leaf spiral rosette (12 vertices/leaf), switching to submerged oscillating algae filaments when `a.p.y < -0.07` (driven by `windSample(windUVW(a.p, true))`), or dry-rock habitat-scaled rosette above water.
   - `108 <= i < 339`: Feathered moss shoot (`feather`, 39-vertex tapered rachis + opposing pairs of leaf pinnae).
   - `i >= 339`: Fruiting sporophyte capsule (`spore`, curved stalk + 8-ring urn with pointed operculum lid).
   All three wind-bend via `mossWind` (`q = p + at.xyz + vec3f(0.041, 0.011, 0.057)*flex*at.w`) with exact `previous` motion deltas, and shade in `moss` with dual-mode underwater caustics (`p.y < -0.052`) or translucent backlit moss hair/rim highlights above water.

### 1.6 Sky, Opening & Mirrored Terrain/Botany Reflections

- `sky` ([`gpu20.wgsl#L1077-L1093`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L1077-L1093)) adapts by `g.light.w`: stereographic horizon blend for the upward dome (`w == 4`), low dark bank blend for cube probes (`w == 8`), deep blue-green `(0.006, 0.041, 0.034)` when mirroring underwater (`w == 1` with `eye.y > 0.087` or downward ray in the dual band `|eye.y| <= 0.087`), and full `daylight(d)` otherwise.
- `mirroredTerrain` (L2033–2054) and `mirroredBotany` (L2094–2105) execute **full** `shadeRock`/`leafColor` for planar reflections (`w == 1`) and the stereographic upward dome (`w == 4`), while falling back to a cheap single-probe + `sunVisibility` approximation for the 72 static cube-probe faces (`w == 8`). In the near-waterline band `|g.eye.y| <= 0.087`, `mirroredTerrain` switches clipping per-fragment (`a.p.y < 0` vs `> 0`) so a single reflection pass supports both above-water reflection and underwater TIR!

---

## 2. M23 — Water Optics, Underwater/Above-Water/TIR & Volumes

- **Source:** [`gpu23.wgsl`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl) (`116,162 B`, `2,553` lines)
- **Entry points (6):** `fullscreen` (L52), `jetVolume` (L1122), `volume` (L1536), `continuous` (L2375), `dispersed` (L2442), `composite` (L2533).
- **Pipelines:** `P60` (`volume`, 2×RGBA16F @ `480×270`), `P61` (`jetVolume`, 1×RGBA16F @ `480×270`), `P62` (`continuous`, 2×RGBA16F @ `960×540`), `P63` (`dispersed`, 1×RGBA16F @ `960×540`), `P64` (`composite`, 2×RGBA16F @ `960×540`).

### 2.1 The 7-Slice `surfaces` Array & Multi-Pass Optical Composition

`T54` (`960×540×7` RGBA16F, 27.69 MiB) acts as the shared optical bus between M22, M23, and M24:

| Slice | Writer | Contents | Consumers |
|---:|---|---|---|
| `0` (`poolAt`) | M22 `surface` | `.xy` octahedral water normal, `.z` signed leaf-contact shadow, `.w` distance $t_w$ | M23 `volume`/`jetVolume`/`continuous`, M24 `temporal`/`portCircle` |
| `1` (`jetAt`) | M22 `curtain` | `.xy` octahedral waterfall normal, `.z` `jetPhase(air, fill)` in `[2,4)`, `.w` distance $t_j$ | M23 `continuous`/`jetVolume`, M24 `temporal` |
| `2` | M22 `filaments` | Additive accumulated clear-sheet normal `.xyz` & cylindrical tube weight `.w` | M23 `dispersed` (`clearSpray`) |
| `3` | M22 `filaments` | Additive isolated refracted bead radiance `.rgb` & weight `.w` | M23 `dispersed` |
| `4` (`inletAt`) | M22 `curtain` | `.x` sill coordinate $x$, `.y` parcel age, `.z` discharge rate, `.w` entrained air | M23 `jetRadiance`, M24 `temporal` (birth-time reprojection) |
| `5` | M23 `dispersed` | Premultiplied dispersed spray & clear-ligament radiance `.rgba` | M23 `composite` (`apertureSpray` 88-tap bokeh) |
| `6` | M23 `continuous` | Clean un-foamed scene radiance `.rgb` + foam transmission `.a` (`behind`) | M24 `lens` (65-tap dual-conjugate aperture gather) |

### 2.2 Curved 67 mm Lens Port & Exact Waterline Classification

Defined in the shared header ([`gpu24.wgsl#L721-L741`](../../../out/studies/ravine-20261228/wgsl/gpu24.wgsl#L721-L741), identical in M20/M23):
- **Constants:** `portRadius = 0.067` m (67 mm virtual dome port), `capillaryLength = 0.002715` m ($\sqrt{\sigma/(\rho g)}$ for clean water at 20 °C).
- **`rimHeight(d)`:**
  1. Fast-path far from surface: if $|e_y| \ge 0.31\text{ m}$, returns `(e_y, 0)`.
  2. Evaluates port point $\mathbf{p}_{\text{near}} = \mathbf{e} + 0.067\,\mathbf{d}$ and gravity-wave clearance $h = p_{\text{near},y} - \text{gravityHeight}(p_{\text{near},xz})$. If $|h| > 0.013\text{ m}$, returns `(h, 0)`.
  3. Within $\pm 13\text{ mm}$ of the surface, adds the **exact same capillary wave train** (`capillaries(point, d.xz, 0, 1, 0).z`) plus a pinned meniscus climb:
     $$\text{pull} = 0.41 + 0.421\,\text{clamp}(v_{\text{cam},y}, -0.51, 1.42), \qquad h_{\text{cap}} = 0.002715\,\text{clamp}\bigl(\text{pull} + 1.69(\text{pin}_r - 0.49) + 1.04(\text{pin}_g - 0.5),\; 0.043, 1.387\bigr)$$
     $$\text{rimHeight}(\mathbf{d}) = \Bigl(h - \text{ramp}(0.013, 0.007, |h|)\,(\text{ripple} + h_{\text{cap}}),\; h_{\text{cap}}\Bigr)$$
- **`mediumBoundary(d) = rimHeight(d).x`:** Positive = ray starts in **air**; negative = ray starts **underwater**. One frame can seamlessly straddle the curved waterline!
- **Lossless FP16 Packing (`jetPhase` / `jetMixture`, L744–750):** Encodes two 5-bit values `(air, fill)` into `[2, 4)` as `2. + (round(air*31) + 32*round(fill*31)) / 512`, exploiting the exact $1/512$ mantissa step of IEEE-754 half-float in $[2, 4)$, while keeping $[0, 1]$ free for pool foam/shadow flags.

### 2.3 Dielectric Fresnel, Snell Refraction, TIR & Stereographic Snell's Window

1. **Exact Unpolarized Dielectric Reflectance (`dielectric(i, eta)`, [`gpu23.wgsl#L1397-L1403`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L1397-L1403)):**
   $$k = 1 - \eta^2(1 - \cos^2\theta_i), \qquad r = \sqrt{\max(0, k)}$$
   $$R_s = \frac{\eta\cos\theta_i - r}{\eta\cos\theta_i + r}, \qquad R_p = \frac{\cos\theta_i - \eta r}{\cos\theta_i + \eta r}, \qquad F(\cos\theta_i, \eta) = \begin{cases} \tfrac{1}{2}(R_s^2 + R_p^2) & k > 0 \\ 1 & k \le 0 \text{ (TIR)} \end{cases}$$
   Used in both directions: air$\to$water ($\eta = 1/1.333 \approx 0.75019$) and water$\to$air ($\eta = 1.333$, critical angle $\theta_c = \arcsin(0.75019) \approx 48.6^\circ$).
2. **Flat-Interface Snell Ray Solver (`airLeg(r, h, d)`, [`gpu20.wgsl#L410-L420`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L410-L420)):**
   Given horizontal separation $r$, height $h$ above water, and depth $d$ below water, solves $\ell + \frac{d\eta\ell}{\sqrt{h^2 + (1-\eta^2)\ell^2}} = r$ via **4 monotone Newton steps** starting from the critical-angle lower bound $\ell_0 = \max(0, r - 1.1347\,d)$ (since $\tan\theta_c \approx 1.1347$).
3. **Stereographic Upward Hemisphere (`windowClip` / `windowUV` / `windowDir`, [`gpu20.wgsl#L434-L454`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L434-L454)):**
   Because an underwater diver's Snell's window compresses the entire $180^\circ$ upper hemisphere into a $\pm 48.6^\circ$ cone, Ravine renders a `1080×1080` stereographic dome (`T52/T53`):
   $$\mathbf{uv}_{\text{win}}(\mathbf{a}) = \frac{1}{2} + \frac{1}{2}\left(\frac{a_x}{1 + \max(0, a_y)},\; -\frac{a_z}{1 + \max(0, a_y)}\right)$$
   When reading `canopy` in `transmittedLight(air)` ([`gpu23.wgsl#L2149-L2167`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L2149-L2167)), if the camera has moved since the dome was rendered (`g.domeShift.w >= 1e-7`), it intersects the refracted ray against the recorded range sphere `sample.a` and re-solves `airLeg` for the old eye position — eliminating stale-dome parallax!

### 2.4 Continuous Interface Optics (`continuous`, `river`, `under`, `fallingWater`)

`continuous` ([`gpu23.wgsl#L2375-L2410`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L2375-L2410)) evaluates the primary intact surfaces at full resolution:
- Applies 9-tap screen-space `ambientOcclusion` (L1670–1688) on exposed solids (`!water && t < 48`).
- **Air branch (`mediumBoundary(d) >= 0`):**
  - **`river` (L1990–2103):**
    1. **Shallow-wedge damping:** Flattens `n` toward $\hat{\mathbf{y}}$ in sheltered zones and shallow margins (`shore`, `loss`).
    2. **Residual refraction:** Since `projectPoint` already applied flat-surface Snell lift, `river` bends `uv` only by the *difference* `refract(d, n, 0.75019)/(-through.y) - refract(d, y, 0.75019)/(-flat.y)`, clamped to `±0.09` UV and depth-validated against foreground disocclusions.
    3. **Submerged bed transmission & in-scattering (`inWater`, L1700–1765):**
       - Base water extinction `vec3f(0.811, 0.472, 0.73)` + western cove eddy silt `coveExtinction = vec3f(0.526, 0.249, 0.373)` (`coveScatter = vec3f(0.001, 0.024, 0.0026)`) + eastern shoal sediment.
       - **Radiance $n^{-2}$ invariance across the water$\to$air interface** (L1747): scales returned bed radiance by `clear = mix(1., sq(0.75019), ramp(0., 0.051, h))` ($\approx 0.5628$).
       - **10-step refracted sun-shaft & probe scattering loop:** Marches up to `4.81 m` along `through`, evaluating `incident(...)` caustic focusing, `sunVisibility`, Henyey-Greenstein + Rayleigh phase `0.391/(1.13 - 0.73*mu)^1.5 + 0.29*(1 + mu^2)`, and `waterVolume` (`probes`) indirect in-scatter.
    4. **Multi-layer reflection:** Parallax-reprojected planar reflection (`mirrorRay`, L2104–2129, with 5-tap distance-scaled footprint blur) + `mirrorSpray` (28-step reflected waterfall spray march, L1869–1891) + `canopyGlints` (gorge sky-gap sparkles, L1768–1788) + Gaussian mist-plume reflection + analytic ray-marched floating leaf underside reflection (`leafImage`, L1903–1988, 24-step lamina root bracketing + 2-segment petiole cylinder) + exact BVH cliff-overhang ray intersection (`cliffLight` / `sweepSheet`, L1221–1259, L1833–1865, stackless traversal of `B022` `Overhang triangles`, 17.99 MiB).
    5. **Zone-specific finishes:** Upstream boulder cascade (`p.z > 7.24`) blends 12 parallax-corrected cube probes (`gorgeLight` / `streamReflection`, L1408–1445) + `whitewater` (L1300–1342) + close-range micro-bubble `foamFilm` (L1280–1298). Plunge pool (`p.z < -9.75`) overlays `surfaceFoam` (L1348–1394, preserving clean scene `behind` in `surfaces[6]`). Shallow strand line (`depth <= 0.055`) adds a `2 mm` capillary meniscus air-lace rim.
  - **`fallingWater` & `jetRadiance` (L1468–1529, L2347–2369):**
    Composites the waterfall curtain (`jetAt`) using `jetMixture(jet.z)` (`air`, `fill`). Refracts background (`scene` or `river` behind the sheet), then integrates **6 interior steps** through the column thickness $h = 0.323\,\text{rate}/\text{speed}$ with bubble extinction $k = 1.5\,V_{\text{air}}/r_{\text{mean}}$ ($r_{\text{mean}}: 0.81 \to 0.46\text{ mm}$ as the sheet tears), sampling `jetField(q)` (oblique sheared `deepShadow` transmittance) and vertical waterfall cube probes (`plungeLight` indices `8..11`). Transitions smoothly into `feederColor` (L2292–2345) behind the brink (`p.z < -24.59`).
- **Underwater branch (`mediumBoundary(d) < 0`, `under`, L2237–2291):**
  1. **Internal reflection (`fresnel` with $\eta = 1.333$):** Traces `reflected = reflect(dir, -n)` through `mirrorRay`, `submergedPath`, `cliffLight`, and `nearBank` (11 exponential steps × 1.686 + 4 bisections against camera depth, L2172–2210).
  2. **Snell's Window transmission (`fresnel < 1`):** Traces `bent = refract(dir, -n, 1.333)` into `transmittedLight(bent)` (parallax-corrected `1080×1080` dome) + 14-tap shadowed `visibleSun(bent, p)` (`pow(cos, 893)` disc + `pow(cos, 108)` glow), clipped by `cliffLight` and `nearBank`.
  3. **Wetted floating-leaf underside (`wetUnderside`, L2213–2235):** Displaces the air gap where a floating leaf lamina touches the water, making wet leaves visible *even outside Snell's window* where TIR would otherwise mirror the bed!
  4. **Submerged attenuation & in-scattering (`poolLight` & `submergedPath`, L1795–1831):**
     Marches **28 quadratically spaced steps** $t_i = \min(\text{path}, 21)\,u_i(0.446 + 0.554\,u_i)$ using `poolAbsorption = vec3f(0.424, 0.194, 0.229)` + `eddy * coveExtinction` and `waterVolume` (`probes`), blended `87.3%` with analytical `waterPath` ([`gpu20.wgsl#L456-L464`](../../../out/studies/ravine-20261228/wgsl/gpu20.wgsl#L456-L464)). Adds a 5-tap depth-bilateral underwater sun-shaft gather from `rays` (`volume` output) and subtle cyan-blue dye `vec3f(1.05, 1.1, 1.278)`.

### 2.5 Participating Volumes, Dispersed Ligaments & Final Composite

1. **`volume` (`480×270`, 2×RGBA16F, [`gpu23.wgsl#L1536-L1669`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L1536-L1669)):**
   Clips ray distance $t \le 42\text{ m}$ to the rippled interface `interfaceAt` (or plane intersection from the `0.067 m` port). Interleaves starting offset via Interleaved Gradient Noise + golden-ratio temporal rotation (`0.618034 * frame`).
   - **Underwater (`boundary < 0`):** **24 exponential importance-sampled steps** with rate $k = 0.39 - 0.31\,d_y$ over $\min(t, 10)$:
     $$s_i = -\frac{1}{k}\ln\Bigl(1 - (1 - e^{-k\min(t,10)})\frac{i + \text{start}}{24}\Bigr)$$
     so the inverse PDF cancels eye-path extinction analytically! Evaluates `incident` caustic focus + `sunVisibility` + underwater forward phase `0.075 / pow(1.171 - 0.826*mu, 1.5)`.
   - **Above water (`boundary >= 0`):** **48 uniform steps** integrating sunlight shafts through canopy gaps, bamboo-stand haze, boulder-train mist, and waterfall undercut spray, using midpoint Beer integration `exp(-tau - 0.5*depth)*(1 + depth^2/24)`. **Key innovation:** `@location(1) medium` stores `vec4f(tau, M1, M2, 1)` where $M_1 = \sum w_i u_i / \sum w_i$ and $M_2 = \sum w_i u_i^2 / \sum w_i$ are the **first two depth moments of the radiance along the ray**.
2. **`jetVolume` (`480×270`, 1×RGBA16F, [`gpu23.wgsl#L1122-L1183`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L1122-L1183)):**
   Marches inside the plunge/waterfall AABB `[-3.87, -2.61, -25.58]` to `[0.77, 4.81, -21.17]` up to **301 adaptive steps** (terminating when `trans < 0.015`), with a `2×2` pixel-parity stratified jitter (`0.125 + 0.25*py + 0.5*(px^py)`) blended near the glass to prevent noise holes in thick spray.
   - `air == true`: evaluates `spindrift(p, t)` (L1063–1118) — turbulent waterfall aerosol (`jetField` + near-glass optical-depth conservation within `0.534 m`) + plunge crown & splash mist (`splashField`, `impactFlux`).
   - `air == false`: evaluates `entrained(p, t)` (L1016–1061) — two-phase flow-advected underwater bubble clouds (`flowAt` velocity + `0.235 + 0.142*air` buoyancy, `clusterAt` from `deepShadow` cloud region `128×80×120`, plus fine 8.7 Hz advection inside `2.8 m`).
   - Stores `vec4f(light, 1 - trans, weightedDepth, ±(1 - trans))` — again **signing the 4th component by `air`** so `scatterJet` never blurs across the waterline!
3. **`dispersed` (`960×540` -> `surfaces[5]`, [`gpu23.wgsl#L2416-L2467`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L2416-L2467)):**
   Resolves additive spray filaments from M22 (`image` + `surfaces[2]` normals + `surfaces[3]` beads) when `mediumBoundary(d) >= 0`. For coherent clear sheets and cylindrical ligaments (`clearSpray`, L2416–2440), computes **exact double-refraction turning angle $2(i - j)$** through a cylinder and **infinite-bounce slab Fresnel** $F_{\text{slab}} = \frac{2R}{1+R}$, sampling `reflection` (holding `continuous`) with `plungeLight` fallback. Cover is `1 - exp(-1.36 * jets.x)`.
4. **`composite` (`960×540`, 2×RGBA16F, [`gpu23.wgsl#L2473-L2553`](../../../out/studies/ravine-20261228/wgsl/gpu23.wgsl#L2473-L2553)):**
   - **`apertureSpray` (L2476–2496):** When near the waterfall (`g.eye.z <= -20.6`), gathers `surfaces[5]` over **88 spiral taps** weighted by each source pixel's circle of confusion `sprayCircle(q) = sat((q.a/q.z - 0.25) / 12.1)` with max radius `0.866 * 0.00256 * 12.1` ($\approx 0.0268$ image height), keeping defocused spray independent of the sharp background.
   - **`aerialPerspective` (L2502–2531):** Bilateral `3×3` gather of `volume` (`rays` + `scene` medium moments) at identical half-res texel centers. Uses the stored radiance mean $\mu = M_1$ and standard deviation $\sigma = \sqrt{\max(0.0009, M_2 - M_1^2)}$ to truncate shafts behind a foreground silhouette via a smooth hyperbolic-tangent CDF:
     $$\text{portion} = \text{sat}\left(\frac{1 + \tanh\bigl(0.807\,(f - \mu)/\sigma\bigr)}{1 + \tanh\bigl(0.807\,(1 - \mu)/\sigma\bigr)}\right), \qquad f = \text{sat}\left(\frac{\min(42, t)}{t_{\text{beam}}}\right)$$
     blended toward linear $f$ when $\sigma \in [0.195, 0.281]$. Thus a single-pixel leaf or droplet crossing a narrow sun shaft accurately clips only the portion of the shaft *behind* it!
   - **`scatterJet` (L1184–1211):** Composites `jetVolume` (with medium-sign clip `ramp(0, 0.78, ±q.a / q.y)` and 4-tap block smoothing for close air spray) and outputs `Composite(vec4f(c, t), vec4f(0.))` — ready for M21 `mist` to alpha-blend RGB while preserving range `t` in `.a` and accumulating droplet motion/coverage in `@location(1)`.

---

## 3. M24–M26 — Medium-Tagged Temporal History, Metering & Wet Lens Optics

### 3.1 M24 `temporal` — 4-Regime Motion Vectors, Signed Medium Tag & Shutter Blur

- **Source:** [`gpu24.wgsl#L866-L1092`](../../../out/studies/ravine-20261228/wgsl/gpu24.wgsl#L866-L1092) (`P65`, full display resolution `RGBA16F`).

1. **Subpixel Unjitter & 5-Tap Cubic Hermite Reprojection (`reproject`, L932–952):**
   The history buffer lives at **display resolution** (`output` up to `1.43×` shaded pixel count, §4.1), while `image` is shaded at jittered subpixel `uv = a.uv + g.sampleOffset.xy`. When history shifts by $> 0.047$ px on solid geometry, `reproject(q)` implements a **5-tap merged-bilinear Catmull-Rom / cubic Hermite** filter ($t = 0.704\,f(1-f)$, omitting the 4 outer corners which carry $\le 3.1\%$ weight, dividing by $1 - t_x t_y$) and clamps negative ringing lobes with a **non-black floor** `max(c, 0.302 * sample.rgb)` so bright sky slits never halo dark branches.
2. **Four-Regime Motion & Carry Selection (`temporal`, L954–1034):**
   - **Regime A — Rigid & Wind-Displaced Solids (`!jet && !water`):** Starts from world point `p = eye + c.a * direction`, adds surface backward displacement `textureLoad(canopy, pixel, 0).xyz` (written by M20 `Opaque.@location(2)`), reprojects via `g.history`. Base carry `min(0.964, 0.865 + 0.214 * dot(delta, delta))`.
   - **Regime B — Water Surface (`water`, `surface.w > 0.065 && surface.w < c.a + 0.19`):** Fixed world reprojection, lower carry `0.51`, bilinear history tap.
   - **Regime C — Falling Waterfall & Spray Filaments (`jet = (surface.z > 1 && surface.w < c.a + 0.56) || film`):**
     - **Filament cloud (`film`):** Reads weighted world velocity & rebound factor from `reflection / cloud.a`, backtraces ballistically `last = flowPos - dt * (velocity + vec3f(0, 4.905*dt, 0))`.
     - **Coherent waterfall fold (`!film`, `inlet = inletAt(pixel)`):** If `age = inlet.y > 0`, reconstructs birth time `born = g.eye.w - age`, queries `spill = launch(inlet.x, born)`, and evaluates `attached(inlet.x, born, ...)` at `age`, `max(0, age - dt)`, and `age + 0.001`! This gives **exact ballistic velocity** `velocity = (future - now) * 1000` and **exact previous fold position** `last = flowPos + (earlier - now)` (extrapolating backwards over the brink if `dt > age`). If `age <= 0`, uses `feederState(flowPos.xz)` current.
     - Carry reduces dynamically: `mix(mix(0.24, 0.612, down), 0.452, rebound)`.
   - **Regime D — Dominant Foreground Droplets (L1022–1034):**
     Reads M21 `mist` dual-output moments from `scene` (`alpha = sat(moments.a)`, `particle = moments.xyz / max(0.001, alpha)` where `.xy` = screen-space droplet motion, `.z` = droplet range).
     - Switches UV & depth to the droplet when **`follow = alpha > 0.51 && particle.z > 0.038`**.
     - Computes screen-space velocity disagreement `separation = length((fixedUV - movingUV) * g.res.xy)` and cuts history reuse on semi-transparent crossing edges: `carry = mix(carry, 0.548 - 0.296*rate - 0.19*mixed, crossingMotion)`.
3. **Signed-Range Medium Tag & Parallax-Aware Rejection (L1045–1091):**
   - **Medium encoding:** History alpha stores `select(distanceNow, -distanceNow, below)` where `below = mediumBoundary(ray(sampleUV)) < 0.`.
   - **Hard waterline barrier:** `same = (below == (h.a < 0.))`. If the camera-side medium flipped (e.g., a wave crest exposed rock at the *exact same distance* as an underwater bank on the previous frame), `valid` is immediately `false` — **zero cross-waterline taps are ever accepted**.
   - **Rotation vs. Translation Disambiguation (L1060–1065):** Projects the ray direction at infinity (`infinity = g.history * vec4f(direction, 0.)`) to compute parallax `shift * abs(1 - distanceNow / max(range, 0.038))`. Pure camera rotation produces zero parallax even across oscillating fine twig/sky edges, preserving temporal stability, while camera translation rejects disoccluded silhouettes via `still = ramp(1.09, 0.051, parallax)`.
   - **Fractional-Pixel Phase-Blur Compensation (L1069–1077):** Measures sub-texel shift `phase = fract((q - a.uv) * historySize)` and reduces history limit when fractional panning would soften texture (`loss = sat(3.21 * dot(phase, 1 - phase)) * ramp(0.03, 0.31, motion)`).
   - **Neighborhood Clamp:** 5-tap cross (`c, w, e, n, s`) with slack `(hi - lo) * select(0.34, 0.26, water || jet) + 0.0014`.
4. **Physical Shutter Motion Blur (`shutter`, `jetBlur`, `crossing`, L869–930):**
   Exposure time adapts from `1.76 ms` (`distance >= 2.61 m`) down to `0.94 ms` (`distance <= 0.21 m`), capped to `37 px` screen streak. On `jet` pixels, `jetBlur` averages 12 golden-jittered taps along the projected velocity vector (`w = 1 - 2.4*f^2`). On non-jet, non-water pixels near the waterfall (`eye.z < -15 && eye.y > 0`), `crossing` tests the waterfall AABB and runs 8 taps to streak fast-falling silhouettes onto adjacent dark rock pixels without bleeding onto nearer solids.

### 3.2 M24 `bead`/`cap` & `lens` — Meniscus, Droplet Caps, Dual-Conjugate Bokeh & Filmic Grade

- **Source:** [`gpu24.wgsl#L1093-L1332`](../../../out/studies/ravine-20261228/wgsl/gpu24.wgsl#L1093-L1332) (`P66` `bead`/`cap` additive `RGBA16F`, `P67` `lens` -> `bgra8unorm`).

1. **Port Droplet Beads (`bead` & `cap`, L1098–1128):**
   Renders instanced quads from `B058` (`Lens port`, 48,960 B) stretched downward by sliding speed `fall = tilt.z` (`mix(-1.26 - 2.17*fall, 1.28, st.y)`). Fragment `cap` evaluates a pinned spherical cap (`slope = r / sqrt(max(0.19, 1.29 - dot(r, r)))`) plus an elongated trailing wake fillet `speed * exp(-12*shift^2) * trail`, additively accumulating `vec4f(radialSlope, radius*(body+fillet), body + 0.64*fillet)` into the `rays` slot. `port(uv)` (L1129–1151) smooths it with a 5-tap kernel (`0.28` center + `0.18` × 4 neighbors), bends `uv` by `-skew * (0.043 + 2.67*r)`, and computes sun (`pow(..., 41)`) and overhead sky (`pow(..., 18)`) glints.
2. **Double-Interface Running Port Film (`runningWater`, L1153–1173):**
   Computes central-difference thickness slope of the `M26` port film (`image`), adds animated capillary ripples, and ray-traces **both** interfaces of the water sheet on flat glass:
   $$\mathbf{w}_{\text{wet}} = \text{refract}(\mathbf{d}, (0, 0, -1), 0.75019), \qquad \mathbf{w}_{\text{out}} = \text{refract}(\mathbf{w}_{\text{wet}}, \mathbf{n}, 1.333) \text{ (or } \text{reflect} \text{ on TIR)}$$
   Because the inner face is planar, a flat film yields zero angular deviation while beads/rivulets refract and glint (`gloss = pow(..., 16)`). Active when `g.wake.w >= 2.`.
3. **Final Display Shader (`lens`, L1180–1332):**
   - **Asymmetric Capillary Meniscus (`|g.eye.y| < 0.31`, L1189–1205):** Evaluates `contact = rimHeight(d)` and screen-space gradient `axis = normalize(vec2f(dpdxFine(h), dpdyFine(h)))`. Uses a wider Gaussian on the water side (`0.794*width`) than the steep air side (`0.439*width`), refracts `uv -= axis * aspect * wet * (0.0043 + 0.031*clamp(-h/width, -1, 1))`, darkens the meniscus trough (`1 - meniscus*0.318`), and adds a sharp specular glint at `h = +0.283*width`.
   - **Surfacing Peel Sheet (`g.motion.w < 0.42 && g.eye.y > 0`, L1206–1215):** Gravity-draining water curtain peeling off the port immediately after rising out of the pool (`peel = ramp(0.42, 0.014, t)`).
   - **Stop-Domain Unsharp Restore (L1231–1242):** Restores subpixel crispness in log-luminance (`c * exp2(1.197 * (Y_c - Y_rim)/(0.008 + Y_rim + Y_c))`) above water so bright highlights near silhouettes cannot push neighbors below zero.
   - **Near-Field Focus Blur (`focus.a < 0.64`, L1245–1253):** 8-tap golden spiral blur when leaves or banks approach closer than the lens's `0.64 m` minimum focus distance.
   - **65-Tap Dual-Conjugate Aperture Gather (`|g.eye.y| < 0.43`, L1254–1294):** Separates **foreground foam/bubbles** (which have a large CoC `portCircle(spot) = sat((1/max(0.067, depth) - 3.1) / 11.83)`) from the **clean reflected/refracted scene behind them** (`surfaces[6]`, `clean.rgb` & `transmit = clean.a`), gathering foam over the full aperture while keeping `sceneColor` on a `0.306×` tighter kernel so foreground out-of-focus bubbles do not smear sharp background rocks!
   - **Wet-Film Diffusion (10 taps, L1295–1306), Local Contrast & Bloom (9 taps, L1307–1318), Exposure & Grading (L1319–1331):** Multiplies by `exposureMeter.y * (1.09 - 0.089*radius)`, applies ACES-Narkowicz curve `film(x) = pow(sat((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14)), 0.4545)` with air/underwater white balance (`(1.121, 1.083, 1.019)` vs `(1.03, 0.98, 1.06)`), midtone contrast lift (`+0.113*mid`), canopy shadow toe crush (`-air*(0.032, 0.035, 0.046)`), subtle desaturation (`0.932 - 0.046*air`), and triangular-like hash dither `±0.006`.

### 3.3 M25 `meter` — 2,048-Tap GPU-Resident Linear Exposure Meter

- **Source:** [`gpu25.wgsl`](../../../out/studies/ravine-20261228/wgsl/gpu25.wgsl) (`1,628 B`, `37` lines, `P68`, dispatched `1×1×1` workgroup of `16×16 = 256` threads every frame).
- **Sampling & Reduction:** Each of the 256 lanes iterates `i = 0..7` over a stratified **`64 × 32 = 2,048`-tap** grid on the linear `frame` texture (`composite` + `mist` output) with center-weighted radial vignette:
  $$w(\mathbf{uv}) = 1.02 - 1.6\,\|\mathbf{uv} - (0.5, 0.5)\|^2, \qquad Y = \mathbf{L}\cdot(0.25, 0.65, 0.10)$$
  Accumulates `w * vec4f(clamp(log2(max(0.001, Y)), -7.2, 0.96), smoothstep(0.73, 2.0, Y), min(1.0, Y), 1.0)`, then executes an 8-stage shared-memory binary tree reduction (`stride = 128 >> 1`).
- **Exposure Law & Asymmetric Adaptation (L27–36):** Lane 0 writes 16 bytes (`B028`, persisted across resolution changes):
  $$\text{midtone} = \text{clamp}\bigl((-4.48 - \bar{\ell})\cdot 0.224,\; -0.52,\; 0.79\bigr), \qquad \text{highlights} = \text{smoothstep}(0.014, 0.32, \bar{h})$$
  $$\text{desired} = \text{midtone} - 1.14\,\text{highlights}, \qquad \lambda = \begin{cases} 4.71\text{ s}^{-1} & \text{darkening } (s_{\text{old}} > \text{desired}) \\ 1.84\text{ s}^{-1} & \text{brightening } (s_{\text{old}} \le \text{desired}) \end{cases}$$
  $$s_{\text{new}} = \text{mix}\bigl(s_{\text{old}}, \text{desired},\; 1 - e^{-\Delta t\,\lambda}\bigr), \qquad \text{state} = \bigl(s_{\text{new}},\; 2^{s_{\text{new}}},\; \bar{\ell},\; 1\bigr)$$
  Zero CPU readback; fast highlight protection (`4.71 s^-1`) prevents blowouts when emerging into the sky slit, while slower recovery (`1.84 s^-1`) feels natural when entering shade.

### 3.4 M26 `flow` — Port Film Drainage PDE

- **Source:** [`gpu26.wgsl`](../../../out/studies/ravine-20261228/wgsl/gpu26.wgsl) (`3,341 B`, `79` lines, `P69`, `@workgroup_size(8, 8, 1)` over `T45`/`T46` `Port film` `160×96` RGBA16F ping-pong).
- **State per texel:** `vec4f(h, v_x, v_y, foam)` — film thickness $h$ in mm, velocity $\mathbf{v}$ in port-heights/s, air/foam fraction. Open boundary conditions (`load` returns `0` outside `[0, size)` so water drains off every edge, multiplied by `glass.retain`).
- **Conservative Semi-Lagrangian / Bilinear Gather Advection (L31–47):**
  Gathers from all 9 neighbors $r \in \{-1,0,1\}^2$ with CFL-clamped displacement `disp = clamp(q.yz * dt / cell, -0.997, 0.997)` and bilinear footprint `width = max(0, 1 - abs(vec2f(r) + disp))`. Because the four destination weights of every source parcel sum to 1, mass (`oldMass`) and momentum (`momentum = amount.yzw / max(1e-5, oldMass)`) are strictly conserved while computing the 4-neighbor Laplacian `average - here.x` and height gradient `slope`.
- **Impinging Spray Forcing, Contact-Line Pinning & Drainage (L48–78):**
  - Procedural impinging spray jets (`shot = exp(-28*dot(q, q)) * pulse * shape.x`) + power-law fine mist (`5.33 * filmNoise.r^7`) add `incident = glass.flux * dt * spray * (0.181 + 34.89*shot + 5.33*noise^7)`.
  - Height update with surface-tension smoothing (`6.92`) and drainage/evaporation loss:
    $$h_{\text{new}} = \text{clamp}\bigl(m_{\text{old}} + \text{incident} + 6.92\,\Delta t\,(\bar{h}_4 - h_{\text{here}}) - \Delta t\,(0.091 + 1.77\,m_{\text{old}}),\; 0,\; 1.16\bigr)$$
  - **Contact-line pinning & gravity slide:** Thin films pin (`mobility = smoothstep(0.035, 0.296, h)`), while thicker beads accelerate nonlinearly under gravity against surface slope and viscous drag:
    $$\text{slide} = 2.081\,g\,(1 - e^{-11.1\,h^2}), \qquad \mathbf{v}_{\text{eq}} = (0, \text{slide}) - 1.41\,\nabla h, \qquad \gamma = e^{-\Delta t\,(17.3 - 7.1\,\text{mobility})}$$
    $$\mathbf{v}_{\text{new}} = \text{mix}(\mathbf{v}_{\text{eq}}, \mathbf{v}_{\text{impact}}, \gamma)\cdot(0.82 + 0.18\,\text{mobility}), \qquad \text{foam}_{\text{new}} = \text{mix}(\text{foam}_{\text{old}}, 0.28 + 0.64\,\xi, \text{release})\,e^{-5.43\,\Delta t}$$
- **Trace Status:** Allocated (`P69`, `T45`/`T46`) and wired into `M24:lens` (`g.wake.w >= 2.`), but **not dispatched** during the 98-frame flight capture (the second flight toward the waterfall splash zone did not clear the host memory gate).

---

## 4. M27–M28 & `flight.json` — Runtime Frame DAG, Dynamic Resolution & Resource Footprint

### 4.1 M27 (`main.js`, 242 lines) — Clock Pacing & Dynamic Resolution Hysteresis

1. **Resolution Ladder & Temporal Upscaling Headroom (`resize`, L6–41):**
   - 7 height tiers (`16:9` pixel budgets): `resolution = [720, 864, 1080, 1296, 1440, 1800, 2160]`, starting at `baseline = 2` (`1080p`, or manual override via `?height=240..2160`).
   - Separates **shaded pixel budget** from **display canvas output**:
     $$\text{budget} = \text{round}\!\left(\frac{16}{9}H_{\text{tier}}^2\right), \qquad \text{output} = \min\bigl(\text{native},\; 1.43\cdot\text{budget},\; \text{pixels}(2160)\bigr)$$
     Passing `scale = min(1, sqrt(budget / (w * h)))` into `world.resize(w, h, scale)` leaves up to **`1.43×` output pixels** (linear scale $\approx 1/\sqrt{1.43} \approx 0.836$) for `M24:temporal` to reconstruct at display resolution!
2. **Asymmetric Burst-Aware Hysteresis Controller (`sampleLoad`, L43–79):**
   - Target frame time `targetMs = 30` ms (33.3 FPS floor), 12-frame initial `settle` (10 frames after any tier change).
   - Per-frame pressure accumulator `pressure = max(0, pressure + delta)` driven by GPU `queued` return from `world.frame(...)`, wall `dt`, and `cost = min(world.latency_ms(), 80)`:
     $$\Delta_{\text{pressure}} = \begin{cases} +2.4 & \text{queued} = 0 \text{ or } 1000\,\Delta t > 46.8\text{ ms } (1.56\times) \\ +1.5 & \text{cost} > 52.2\text{ ms } (1.74\times) \\ +1.0 & \text{cost} > 42.9\text{ ms } (1.43\times) \\ -0.81 & \text{otherwise} \end{cases}$$
   - **Fast Drop:** Triggers immediately on `burst = (pressure >= 8.5)` (as little as 4 consecutive dropped/stalled frames!) or after 60 samples if `fps < 30` or `avgMs > 35.7` ms (`1.19 * targetMs`). Drops 2 tiers at once if `avgMs > 57.6` ms (`1.92 * targetMs`), skipping tiers exceeding native pixels.
   - **Slow Promote:** Requires sustained `headroom = (fps > 44 && avgMs < 17.4)` across **2 consecutive 60-sample windows** below `1080p` (`tier < baseline`), or **3 consecutive windows** (`180` frames) above `1080p`.
3. **60 Hz Non-Accumulating Pacing & Edge-Turn Navigation (L90–227):**
   `render(now)` skips `requestAnimationFrame` callbacks when `now < next - 1.65` ms and advances `next = Math.max(next + 1000/60, now + 5)`, locking to 60 Hz even on 120/144 Hz displays without spiral-of-death catch-up queues. Supports pointer-lock WASD+Space/Shift flight plus non-locked `edgeTurn` rotation (`edgeSpeed = 2.4 rad/s` within `min(24, size/10)` px viewport margin).

### 4.2 M28 (`ravine.js`, 1,505 lines, 66,048 B) — Rust/WASM Bindings

Auto-generated `wasm-bindgen` glue exposing the `Ravine` class (`L25–L64`):
- `Ravine.create(canvas, on_progress) -> Promise<Ravine>` (async WebGPU setup + 89-pass startup bake)
- `frame(dt, strafe, lift, forward, yaw, pitch) -> u32` (returns `1` when submitted, `0` when skipped due to queue backpressure)
- `frame_pending() -> bool`, `latency_ms() -> f32`, `resize(w, h, scale)`
- Wraps **278 WebGPU/DOM imports** across 68 unique JS APIs (`beginComputePass`, `beginRenderPass`, `clearBuffer`, `copyTextureToTexture`, `drawIndexed`, `drawIndirect`, `mapAsync`, etc.).

### 4.3 Startup vs. Per-Frame Pass Schedule (`flight.json`)

Measured on Chrome 159 / Apple Metal 3 at fixed `960×540` across **98 frames** (Frame 0 startup + 97 post-startup frames, **0 device errors**, **69 of 70 pipelines executed**; `P69` `M26:flow` standby):

#### A. Startup Frame 0 (89 passes = 65 Compute + 24 Render, 11 `queue.submit`, 17,148 commands)
1. **Load-Time Procedural Textures & Volumes:** `M1:main` (1) + `M2:main` (11 mips) + `M3:main` (10 mips) -> `1024×1024×20` material cache; `M4:main` -> `96³` turbulent volume; `M5:minerals` (1) + `M5:reduce` (7 mips) -> `128³` carbonate volume.
2. **Hydrodynamic & Wave Pre-Warm:** `M10:propagate` × **1,440** startup steps (shelf wave equilibrium); `M17:modes` + `M17:integrate` -> `288×384` ring-wave LUT; `M7:initial` (1) + `M7:advance` × **76** + `M7:pack` (1).
3. **Static Shadow Maps, 12 Cube Probes & Canopy GI:**
   - Static solar (`4096×4096` × 2) & sky-visibility (`1792×1792×7`) depth bakes: `P42:shadow` (1,931 draws), `P43:shadowLeaves` (1,501 draws).
   - 12 static cube probes (`12 × 6 = 72` faces packed into `T66` `1536×768` -> `torrent`): `P47:mirroredTerrain` (7,032 draws incl. frame-0 mirror), `P51:mirroredBotany` (4,624 draws), `P52:sky` (73 draws = 72 cube faces + 1 mirror).
   - Canopy radiance volume: `M6:inject` (1) + `M6:mergeCells` (6) + `M6:returnLight` (1) + `M6:gather` (1) -> `480×88×272` directional irradiance field.
4. **First Full Frame:** Executes the complete per-frame pipeline ending in `temporal` and `lens`.

#### B. Per-Frame Schedule (Frames 1–97: 1 `queue.submit`/frame, 31–35 passes)

| Stage | Passes | Pipelines & Exact Per-Frame Cadence |
|---|---|---|
| **1. Wind & Fixed-Step Hydrodynamics** | 16 Compute + 1 Render (`P40`) | `P00` wind (`16×20×56`); `P12` shallow water (`14×34`, 8 substeps) + `P13` pack; `P17` whitecaps (×4); `P30–P32` waterfall deposit/spread/transmit; `P16` surge (×4), `P18` foam (×2), `P19` riffles (×2), `P20` shelf (×2), `P21` rebound, `P22` capillarity; `P33–P34` loft/overhead; `P37` overhang collision; **`P40` ring-wave render** (`draw(6, 14485)` additive into `1536×2304`); `P23–P26` entrained air + `64×40×60` pressure projection (5 relax sweeps) × 2 substeps; `P41` breaking spray; **[Cond. +1C]** `P27–P29` 4,096-bin bubble sort (2/97 frames: F70–F71); `P35–P36` bubble light; `P14–P15` refracted sun caustics. |
| **2. Moving Shadows & Mirrors** | 1–3 Render | Dynamic shadow casters: `P42:shadow` (12 draws) + `P43:shadowLeaves` (7 draws). **[Cond. +1R]** Planar reflection (`P47/P51/P55/P52/P56` -> `960×540`, 92/97 frames; skipped on F1, F6, F41, F44, F48). **[Cond. +1R]** Upward stereographic dome (`1080×1080`, active diving/surfacing e.g. F59–F71). |
| **3. Primary Scene & Deferred Geology** | 2 Render | MRT pass: `P44` terrain + `P48` botany + `P49` moss + `P50` floating drift (`draw(2616, 192)`) + `P45` opening. Followed by fullscreen `P46` `geology`. |
| **4. Water Surfaces & Filaments** | 3 Render | `P53` water `surface` (up to **15,800,736 indices** in one draw on F0–F2!), `P54` waterfall `curtain`, `P59` additive `filaments` (32/97 frames). |
| **5. Volumes, Optics & Mist** | 6 Render | `P60` `volume` (`480×270`), `P61` `jetVolume` (`480×270`), `P62` `continuous` (`960×540`), `P63` `dispersed` (`960×540`), `P64` `composite` (`960×540`), `P57` `mist` (+ `P58` indirect sorted bubbles on F70–F71). |
| **6. Meter, Temporal & Wet Lens** | 1 Compute + 2–3 Render | `P68` exposure `meter` (`1×1×1` compute); `P65` `temporal`; **[Cond. +1R]** `P66` lens bead `cap` (27/97 frames: F71–F97); `P67` `lens` -> swapchain. |

**Pass-count distribution across Frames 1–97:** `31` passes (5 frames: mirror skipped), `32` passes (53 frames: standard above/below water), `33` passes (37 frames: +dome OR +lens bead `cap`), `34` passes (1 frame, F70: +dome +`binGas`), `35` passes (1 frame, F71: +dome +`binGas` +`cap`).

| Captured Viewpoint | Frame(s) | Passes (C+R) | Draws | Dispatches | Notes |
|---|---:|---:|---:|---:|---|
| Approach (`approach.webp`) | F3, F5 | 32 (17+15) | 800 | 75 | Opening view; single water draw = `15,800,736` indices |
| Underwater (`bank.webp`) | F25 | 32 (17+15) | 663 | 75 | Submerged bed + Snell's window |
| In the reeds (`pool.webp`) | F47 | 32 (17+15) | 554 | 92 | Dense foreground leaves, `2×` plunge substeps |
| Canopy (`swim.webp`) | F75 | 33 (17+16) | 476 | 92 | Emerging + active `P66` lens bead `cap` |
| Looking up (`rise.webp`) | F97 | 33 (17+16) | 247 | 90 | Sky slit + active `P66` lens bead `cap` |

### 4.4 Complete Buffer & Texture Resource Footprint (`flight.json`)

**1. GPU Buffers — 131 allocations, `2,547,331,780 B` (`2.3724 GiB` / `2,429.32 MiB`):**

| Usage Category | Count | Bytes | MiB | Share | Key Contents |
|---|---:|---:|---:|---:|---|
| `VERTEX` | 10 | 1,329,443,736 | 1,267.86 | 52.19% | 9 unnamed static mesh VBs + `B036 Moss roots` (`89.43 MiB`) |
| `INDEX` | 18 | 1,113,008,832 | 1,061.45 | 43.69% | 17 unnamed static mesh IBs + `B037 Moss spiral` (`2,832 B`) |
| `STORAGE` | 9 | 68,950,076 | 65.76 | 2.71% | `B014 Resolved bubbles` (`30.32 MiB`), `B022 Overhang triangles` (`17.99 MiB`), `B013 Wave speeds` (`7.59 MiB`), `B017 Discharge parcels` (`6.16 MiB`), `B023 Splash flights` (`1.75 MiB`), `B024 Wave modes` (`1.12 MiB`), `B025 Breaking spray` (`0.57 MiB`), `B011 Spill history` (`0.13 MiB`), `B021 Overhangs` (`0.12 MiB`) |
| `COPY_DST\|STORAGE` | 5 | 33,849,344 | 32.28 | 1.33% | `B012 Caustic energy` (`18.00 MiB`), `B018 Water volume` (`6.00 MiB`), `B020 Bubble area` (`4.69 MiB`), `B015 Bubble bins` (`3.53 MiB`), `B019 Impact momentum` (`0.06 MiB`) |
| `VERTEX\|STORAGE\|INDIRECT` | 1 | 1,843,216 | 1.76 | 0.07% | `B016 Bubble draw order` |
| `UNIFORM` / `COPY_DST` / Other | 88 | 236,576 | 0.23 | 0.01% | 72 × `1,248 B` `Radiance face` + 11 × `1,248 B` `Globals` + `B026 Drifting litter` (`83,968 B`) + `B058 Lens port` (`48,960 B`) + `B027/B028 Light meter` (`16 B` × 2) + `B029 Sheet impact` (`32 B`) |

> **95.88% of all buffer bytes (`2.275 GiB`) are static vertex and index buffers!**

**2. GPU Textures — 68 allocations, `763,639,924 B` (`728.26 MiB`):**

| Subsystem | Count | MiB | Notable Allocations |
|---|---:|---:|---|
| **Shadow & Sky Visibility Maps (T04–T06)** | 3 | 213.75 | `T04/T05 Solar visibility` (`4096²` depth32F × 2 = `128.00 MiB`), `T06 Sky visibility` (`1792²×7` depth32F = `85.75 MiB`) |
| **Hydrodynamics, Atlases & Rings (T14–T44)** | 31 | 136.89 | `T17 torrent` (`2048×3648` RGBA16F = `57.00 MiB`), `T44 Ring ripples` (`1536×2304` = `27.00 MiB`), `T42 deepShadow` (`128×272×128` = `17.00 MiB`), `T18 photons` (`1024×1536` = `12.00 MiB`), `T19–T35` + `T41` waves/foam/rims/footprint (`17.05 MiB`), `T36–T40` plunge `64×40×60` (`4.83 MiB`), `T14–T16` channel (`1.16 MiB`), `T43` impulse LUT (`0.84 MiB`) |
| **Canopy Irradiance & Transport (T10–T13, M6)** | 4 | 128.35 | `T13 Directional irradiance` (`480×88×272` RGBA16F = `87.66 MiB`), `T11/T12` (`80×88×272` 4 mips × 2 = `33.38 MiB`), `T10` (`7.30 MiB`) |
| **Procedural Materials & Volumes (T03, T07–T09, M1–M5)** | 4 | 124.18 | `T07 Material cache` (`1024²×20`, 11 mips = `106.67 MiB`), `T09 Carbonate` (`128³`, 8 mips = `9.14 MiB`), `T03 Alluvium` (`5.00 MiB`), `T08 Turbulent` (`3.38 MiB`) |
| **Screen-Space, Mirrors, Dome, Probes & Port (T45–T67)** | 23 | 103.22 | 13 × `960×540` color/depth (`45.48 MiB`), `T54 surfaces` (`960×540×7` = `27.69 MiB`), `T66/T67` 12 cube probes (`1536×768` = `13.50 MiB`), `T52/T53` upward dome (`1080²` = `13.35 MiB`), 3 × `480×270` volumes (`2.97 MiB`), `T45/T46` port film (`0.23 MiB`) |
| **Wind Fields (T00–T02, M0)** | 3 | 21.88 | `T00` (`64×80×224` RGBA8 = `4.38 MiB`), `T01/T02 gustNow/gustLast` (`8.75 MiB` × 2) |

---

## 5. What Ravine Does Exceptionally Well & Key Lessons for Loft

### A. High-Leverage Breakthroughs to Transfer to Loft (Scene / `stdlib/` WGSL)

1. **Signed-Range Medium Tagging in Temporal Reconstruction (`M24:temporal`):**
   Storing `select(distance, -distance, below)` in history alpha and rejecting taps whenever `below != (h.a < 0.)` costs **zero extra memory** and completely eliminates cross-waterline ghosting where depth alone is ambiguous. Equally transferable: checking the rotation-only infinity projection (`g.history * vec4f(d, 0)`) to distinguish pure camera rotation (safe to keep fine foliage coverage) from translation parallax (must reject), and clipping negative cubic-Hermite lobes with a positive floor (`0.302 * sample.rgb`).
2. **Unified Curved-Port Waterline & Shared Shore-Height Wetness (`M20` + `M23` + `M24`):**
   One `rimHeight(d)` function (`portRadius = 0.067 m`, `capillaryLength = 0.002715 m`) aligns air/water raymarching, TIR/Snell's window, temporal rejection, and lens meniscus. Similarly, sharing `waterline` (with shore-height borrowing) and the exact `habitat(...)` equation between rock surface shading and 3D moss placement prevents detached wet coats or floating moss patches.
3. **Analytic Dual-Time Rooted Wind Bends & Rest-Space Material Shading (`M20`):**
   Evaluating `blade(p, w, code)` at both `t` and `t - dt` (including camera-push contact and waterline-clamped 3D gust sampling) produces exact foliage motion vectors without rebuilding meshes, while `geology` reconstructs `rest = p - shift` so bark/strata/epiphytes stay anchored to moving limbs.
4. **Moment-Clipped Bilateral Aerial Scattering (`M23:volume` + `aerialPerspective`):**
   Recording the first two depth moments `(M1, M2)` of volumetric radiance alongside optical depth `tau` lets a `3×3` upsample truncate a narrow sun shaft cleanly at a single-pixel foreground leaf via a smooth `tanh` CDF — high visual precision at quarter resolution (`480×270`).
5. **GPU-Resident 2,048-Tap Exposure Meter & Dual-Output Transparent Moments (`M25` + `M21`/`M24`):**
   A single `16×16` compute workgroup + 16 B storage state gives zero-readback asymmetric exposure adaptation (`4.71 s^-1` down / `1.84 s^-1` up). Tracking dominant foreground droplets via a second MRT attachment (while preserving background range in attachment 0's alpha) directly motivates exposing Loft's existing per-target write masks (`crates/loft-runner/src/command.rs#L270`) to authored passes.
6. **Derivative-Free Biplanar Projection & Stop-Domain Unsharp Restore (`M20` + `M24`):**
   Cone-projected `footprint()` + 2-tap `biplanar()` avoids mip blow-outs at pebble silhouettes while cutting triplanar cost by 33%, and `lens`'s log-ratio unsharp filter sharpens foliage without ringing highlights below zero.

### B. Single-Scene Brute-Force Overhead Loft Must NOT Copy

| Ravine Overhead | Measured Cost (`flight.json`) | Why Loft Must Stay Economical |
|---|---|---|
| **Static pre-tessellated mesh explosion** | `2.275 GiB` in 28 static vertex/index buffers (`95.9%` of buffer RAM); single water draw = **`15,800,736` indices** (`P53`), single reflection pass = **`136M+` indices** (`F71`) | Loft's compact procedural/SDF/parametric representations achieve rich detail at orders-of-magnitude smaller VRAM and triangle throughput. |
| **Hardcoded world-space coordinates everywhere** | Hundreds of magic site AABBs and coordinates (`z < -24.79`, `vec3f(-3.87, -2.61, -25.58)`, 6 fixed `shaftLight` zone masks, hardcoded cove/shoal coordinates) baked directly into shading WGSL | Violates Loft's composable `stdlib/` + scene-authoring separation; keep site masks parameterized or data-driven per scene. |
| **Massive static shadow & visibility texture budget** | `213.75 MiB` for two `4096²` sun maps + `1792²×7` sky depth array + `87.66 MiB` `480×88×272` irradiance volume | Start with Loft's compact directional bit-retention in existing probes and bounded 2D/froxel budgets before allocating `>200 MiB` static visibility caches. |
| **Unmeasured standby passes & heavy per-frame draw counts** | `P69` (`M26` drainage) allocated but never triggered; `247–800` draws/frame across 31–35 passes; `27 MiB` ring-wave atlas | Keep fixed-resolution, deterministic, minimal-pass pipelines in Loft benchmarks; add wet-lens PDEs or multi-pass bokeh only when an authored shot specifically needs them. |
