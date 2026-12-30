# 01 — Ravine Wind/Aquatic Motion, Correlated Filtered Materials & 3D Canopy Radiance Transport (Modules M0–M6)

**Scope:** Modules **M0–M6** (`gpu0.wgsl`–`gpu6.wgsl`, `38,614 B` total WGSL) + consumer interfaces in `gpu20.wgsl`–`gpu23.wgsl` + exact GPU pipeline/texture/dispatch receipts from `out/studies/ravine-20261228/flight.json`.  
**Sources:** `out/studies/ravine-20261228/{modules.tsv,flight.json,wgsl/gpu0..6.wgsl,wgsl/gpu20..23.wgsl}` and `agent_notes/2026-12-28_ravine.md`.

---

## 1. Level 0 — Top-Level Architecture & Execution Cadence (M0–M6)

Modules **M0–M6** form Ravine's **pre-optics environmental foundation**: one lightweight per-frame 3D air/water forcing volume (`M0`) paired with six load-time GPU procedural synthesis & global illumination bakes (`M1–M6`) that execute once at startup (`frame 0`) and remain read-only for the rest of the session.

```mermaid
flowchart LR
    subgraph Startup["Startup Once (Frame 0, 40 M1–M6 Compute Dispatches)"]
        M1["M1 Material Pages<br/>15 slices 1024²"] --> M3["M3 Filtered Pages<br/>10× 2×2 mip reductions"]
        M1 --> M2["M2 Slope at Each Mip<br/>11× mip-scale gradients (slices 15..19)"]
        M3 --> M2
        M4["M4 Turbulent Volume<br/>96³ periodic 3D noise"]
        M5["M5 Carbonate Grains<br/>128³ solid rock + 7× 3D mips"]
        SMap["sunMap + skyMap<br/>+ Reflectance 80×88×272"] --> M6A["M6 inject<br/>Direct + Beach + Whitewater"]
        M6A --> M6B["M6 mergeCells ×3<br/>12-path axial mip pyramid"]
        M6B --> M6C["M6 returnLight<br/>32-dir first diffuse bounce"]
        M6C --> M6D["M6 mergeCells ×3<br/>Re-filter with bounce"]
        M6D --> M6E["M6 gather<br/>72-dir -> 480×88×272 (6 panels)"]
    end
    subgraph PerFrame["Per Frame (Every Frame 0..97, 1 Dispatch)"]
        Sh["shelter 64×80×224"] --> M0["M0 gusts<br/>64×80×224 wind + aquatic current"]
    end
    M0 --> C20["M20 Botany & Shadows<br/>(gustNow + gustLast)"]
    M2 --> C20
    M5 --> C20
    M6E --> C20
    M4 --> C23["M21–M23 Spray, Mist & Volumes"]
```

### 1.1 Exact Pipeline, Dispatch & Texture Footprint (`flight.json`)

| Mod | Pipeline(s) & Entry | Workgroup | Startup Dispatches (`frame 0`) | Per-Frame (`1..97`) | Output Texture (`flight.json`) | Exact Mip-Inclusive Size |
|---|---|---|---:|---:|---|---:|
| **M0** | `pipe[0]` `gusts` | `4×4×4` | `1` (`[16,20,56]`) | **`1`/frame** | `tex[1,2]` `64×80×224` `rgba16float` (×2 ping-pong) + `tex[0]` `shelter` `rgba8unorm` | `4.38 + 2×8.75 =` **`21.88 MiB`** |
| **M1** | `pipe[1]` `main` | `8×8×1` | `1` (`[128,128,15]`) | `0` | `tex[7]` `1024×1024×20` `rgba8unorm`, `11` mips (slices `0..14` authored) | **`106.67 MiB`** (shared w/ M2–M3) |
| **M2** | `pipe[2]` `main` | `8×8×1` | `11` (`[128,128,5]..[1,1,5]`) | `0` | Writes slices `15..19` of `tex[7]` at every mip `0..10` | *(included in `tex[7]`)* |
| **M3** | `pipe[3]` `main` | `8×8×1` | `10` (`[64,64,15]..[1,1,15]`) | `0` | Downsamples slices `0..14` of `tex[7]` for mips `1..10` | *(included in `tex[7]`)* |
| **M4** | `pipe[4]` `main` (`Eddies`) | `4×4×4` | `1` (`[24,24,24]`) | `0` | `tex[8]` `96×96×96` `rgba8unorm`, `1` mip (`Turbulent volume`) | **`3.38 MiB`** |
| **M5** | `pipe[5]` `minerals`, `pipe[6]` `reduce` | `4×4×4` | `1` (`[32,32,32]`) + `7` (`[16³..1³]`) | `0` | `tex[9]` `128×128×128` `rgba8unorm`, `8` mips (`Carbonate sample`) | **`9.14 MiB`** |
| **M6** | `pipe[7]` `inject`, `pipe[8]` `mergeCells`, `pipe[9]` `returnLight`, `pipe[10]` `gather` | `4×4×4` | `1` + `3` + `1` + `3` + `1` = `9` | `0` | `tex[10]` `80×88×272` `rgba8unorm` (`7.30 MiB`), `tex[11,12]` `80×88×272` `rgba16float` m4 (`2×16.69 MiB`), `tex[13]` `480×88×272` `rgba16float` (`87.66 MiB`) | **`128.35 MiB`** |
| **Total M0–M6** | **11 compute pipelines** | — | **41 dispatches on frame 0 (`40` M1–M6 + `1` M0)** | **1 dispatch/frame** | **10 textures (`tex[0..2, 7..13]`)** | **`269.41 MiB`** |

---

## 2. Module M0 — Sheltered Wind & Aquatic Motion (`gpu0.wgsl`)

### 2.1 Subsystem Architecture & Data Structures
- **Volume Geometry (`gpu0.wgsl:L56–62, L80`):** `64 × 80 × 224` quarter-meter (`0.25 m`) voxels (`1,146,880` cells covering a **`16.0 × 20.0 × 56.0 m`** world box anchored at `g.windOrigin.xyz` with voxel spacing `g.windOrigin.w = 0.25`).
- **Inputs & Outputs:**
  - `shelter` (`tex[0]`, `rgba8unorm`, `4.38 MiB`): Static per-voxel topographic & structural metadata baked from the ravine geometry:
    - `site.r` — **lee exposure / clearance** (0 in sheltered cliff lee, 1 in open corridor)
    - `site.g` — **canopy sail / exposure**
    - `site.b` — **wood stiffness** (damps trunk/branch excursion)
    - `site.a` — **free height / limb suspension** (separates freely suspended limbs from rock-hugging crevices)
  - `windField` (`tex[1,2]`, `rgba16float`, `8.75 MiB` × 2 ping-ponged as `gustNow` / `gustLast`):
    - `xyz`: **Shared low-frequency branch/trunk displacement** (in metres) carried coherently by a limb and all its dependent petioles/leaves.
    - `w`: **High-frequency local aerodynamic / hydrodynamic load** (`air` or `share * curl`) driving individual leaf flutter and twist.

### 2.2 Granular Math & WGSL Line Citations

#### A. Submerged Aquatic Current (`p.y < 0`, `gpu0.wgsl:L64–76, L83–86`)
Below the water surface (`p.y < 0`), `gusts` branches cleanly to `currentLoad(p, t, site)` so underwater reeds and submerged leaves stream with the plunge-pool recirculation instead of wind:
```wgsl
let nearFall = ramp(5.1, 0.87, length(p.xz - g.impact));
let surge    = 0.76 * sin(1.74*p.z - 1.82*t + 1.66*p.x) + 0.34 * sin(0.82*p.z + 2.86*p.y - 0.64*t);
let wave     = 3.1*p.z + 3.46*p.y - 2.57*t + 0.81*surge;
let roll     = sin(1.83*p.x + 0.93*p.z - 1.21*t + 0.52*sin(wave));
let curl     = sin(wave + 1.14*nearFall);
let share    = 0.78 + 0.22*site.r + 0.36*nearFall;
let flow     = vec3f(0.067*curl + 0.046*roll, -0.032*curl - 0.021*surge, 0.118*surge + 0.029*roll);
return vec4f(share * flow, share * curl);
```
Notice how proximity to the waterfall impact (`g.impact`, ramp `5.1 m -> 0.87 m`) both phase-shifts the crosswise curl (`+1.14 * nearFall`) and amplifies motion amplitude by `+36%`.

#### B. Aerial Sheltered Gust Field (`p.y >= 0`, `gpu0.wgsl:L87–115`)
Let `t = g.breeze.x`, prevailing horizontal wind axis $\hat{\mathbf{b}} = (b_y, b_z) = \text{g.breeze.yz}$, and speed $v_w = \text{g.breeze.w}$ (`~2.4 m/s` along the `+Z` reach per comment at `L58`):
1. **Directional coordinates (`L87–88`):**
   $$\text{down} = \mathbf{p}_{xz}\cdot \hat{\mathbf{b}}, \qquad \text{across} = p_x b_z - p_z b_y$$
2. **Topographic shelter & stiffness envelope (`L91–95`):**
   $$\text{clear} = \text{ramp}(0.057, 0.815, \text{site}.r), \quad h = \text{ramp}(2.84, 14.4, p_y)$$
   $$\text{sail} = (0.556 + 0.444\,\text{site}.g)(0.872 + 0.128\,h), \quad \text{suspended} = (0.24 + 0.76\,\text{site}.a)\,\text{clear}$$
3. **Travelling gust wave packet & vertical shear (`L96–101`):**
   - Phase coordinate shears upward with altitude: $\text{travel} = \text{down} - v_w t - 0.182\,p_y$.
   - Squared envelope wave packet: $\text{packet} = \tfrac{1}{2} + \tfrac{1}{2}\sin(0.347\,\text{travel} + 0.41\sin(0.63\,\text{across} + 0.424\,t))$, $\text{surge} = 0.618 + 0.593\,\text{packet}^2$.
   - Secondary sheared eddies: $\text{eddy} = 0.71\,\text{across} + 0.83\,\text{down} + 0.383\,p_y - 2.19\,t$, plus `slow` (`0.596*travel`) and `front` (`0.846*travel + 0.146*p.y + 0.528*sin(0.76*eddy)`).
4. **Coherent branch excursion `offset` (`xyz`, `L104–110`):**
   $$\text{stroke} = (0.004 + 0.052\,h^2)(1 - 0.9\,\text{site}.b)$$
   $$\text{offset} = \text{sail}\cdot\text{surge}\cdot\text{suspended}\cdot\text{stroke}\cdot\bigl(\mathbf{e}_{\parallel}\,\text{bend} + \mathbf{e}_{\perp}\,\text{sweep}\bigr)$$
   where $\mathbf{e}_{\parallel} = (b_y, 0.037, b_z)$ and $\mathbf{e}_{\perp} = (b_z, 0.074, -b_y)$ include gentle upward lift (`0.037`, `0.074`) and `stiffness` damps excursion up to `90%` without phase-twisting neighboring limbs.
5. **High-frequency local load `air` (`w`, `L110–114`):**
   $$\text{falls} = \text{ramp}(4.5, 0.51, \|\mathbf{p}_{xz} - \mathbf{g.impact}\|)\,\text{ramp}(5.6, 0.15, p_y)$$
   $$\text{whorl} = \sin(2.6\,\text{across} + 1.74\,\text{down} + 0.928\,p_y - 4.17\,t + 0.73\sin(\text{eddy}))$$
   $$\text{air} = \text{surge}\cdot\text{sail}\cdot(0.146 + 0.804\sin(\text{slow}) + 0.428\sin(\text{front}) + 0.28\,\text{whorl} + 0.223\sin(\text{eddy})) + 0.35\,\text{falls}\cdot\text{whorl}$$
   Crucially, `air` is **not** multiplied by `suspended` or `clear`, so even leaves sheltered in rock crevices can still flutter locally while their parent limb stays still (`L89–90`), and the waterfall apron injects turbulent `0.35 * falls * whorl` downdrafts!

#### C. Waterline-Isolated Sampling & Motion-Vector Reprojection (`gpu20.wgsl:L872–950`)
When `gpu20.wgsl` evaluates plant bending (`branch()` / `blade()`), it applies two critical invariants:
1. **Half-voxel waterline clamping (`windUVW`, `gpu20.wgsl:L872–879`):**
   ```wgsl
   let centre = g.windOrigin.w * 0.5; // 0.125 m
   let y = select(max(centre, p.y), min(-centre, p.y), aquatic);
   ```
   Trilinear sampling across `y = 0` would otherwise bleed submerged current (`y < 0`) into dry bank ferns (`y > 0`). Clamping `y` to `±0.5` voxel completely eliminates cross-medium filter leakage.
2. **Dual-time exact reprojection (`gpu20.wgsl:L896–950`):** Every woody branch and leaf evaluates `leafLoad(p, w, code, eye, air)` identically against `gustNow` + current `eye` AND `gustLast` + `g.priorEye` (including camera push deflection `ramp(0.597, 0.094, d)`), feeding exact per-vertex motion vectors to temporal reprojection (`M24`) and depth-only foliage shadow passes (`shadowLeaves`).

---

## 3. Modules M1–M5 — Correlated Filtered Materials, Mip-Scale Slopes & 3D Volumes

### 3.1 M1 (`gpu1.wgsl`): Periodic Correlated Material Pages (`1024×1024×20`)

**Design Philosophy:** Rather than evaluating expensive multi-octave procedural noise + Voronoi cells per fragment at runtime, `M1` bakes **15 periodic, resolution-independent `1024²` material pages** (`tex[7]` slices `0..14`) once at startup (`dispatchWorkgroups(128, 128, 15)`). Every slice packs **4 physically correlated channels** (e.g., height, cavity/AO, pigment/grain, and secondary mask/inclusion) so runtime surface shaders (`gpu20.wgsl`) need only 1–2 biplanar filtered lookups per material layer.

#### Core Mathematical Primitives (`gpu1.wgsl:L5–145`)
- **Periodic lattice hash (`L5–13`):** 32-bit integer avalanche mix (`1597334677u`, `3812015801u`, `0x7feb352du`, `0x846ca68bu`, `0x9e3779b9u`) wrapped modulo integer period `n` (`(p + n*8) % n`), guaranteeing seamless tiling across `[0, 1)²` at every octave!
- **5-octave periodic value FBM (`fbm`, `L22–24`):** Weights `0.465, 0.263, 0.147, 0.080, 0.045` (sum = `1.000`) at frequencies `n, 2n, 4n, 8n, 16n`.
- **3×3 Voronoi `cells(st, n)` (`L25–41`):** Jitter `0.1 + 0.8*u`, returning `(d1, d2 - d1, seed.y, 0.8*dy + 0.6*dx)`.
- **Laguerre Power-Diagram `foamCells(st, n)` (`L45–71`):** Minimizes weighted power distance $w = \|\mathbf{d}\|^2 - r^2$ with random bubble radii $r = 0.22 + 0.41\,\text{span}$; computes rounded bubble-cap slope $\mathbf{d}/\sqrt{0.026 + \|\mathbf{d}\|^2 + 0.48(w_2 - w_1)}$ that flattens smoothly before touching neighboring films, plus plateau-border film mask `1 - smoothstep(0, 0.193, gap)`.
- **Domain-warped `flowField(st)` (`L74–88`):** Double-warped eddy sheet (`q = st + 0.106*low`, `curl = q + 0.042*(a-0.5, b-0.5)`) combining `n=17` and `n=71` Voronoi ridges into `(height, spray, micro+filaments+ridge)`.
- **Radial Moss Rosettes `shoots(p)` (`L91–114`):** `64×64` grid (`~16 texels`/tuft), dual azimuthally offset leaf whorls `cos(7*th + 2.6*r + 0.333*sin(5*th))` (outer) and `cos(5*th + 0.47 - 1.6*r)` (younger interior), retaining max-height tuft `(h, glow, kind)`.
- **Oriented Cleaved Pebbles `gravel(st, n)` (`L117–145`):** Per-cell rotated anisotropic pebbles with faceted cleavage metric `max(len*(0.78+0.23*s), max(|0.69*qx + 0.48*side|, |side|))`, hemispherical height $\sqrt{1 - r^2}$, and quartz veins (`step(0.74, kind.x)`).

#### Complete 20-Slice Layout of `tex[7]` (`cache`, `1024×1024×20`, `11` mips, `106.67 MiB`)

| Slice (`id.z`) | Author | Material / Role | Channel Layout `(R, G, B, A)` |
|---:|---|---|---|
| `0` | M1 (`L159–160`) | General multi-scale noise & dapple | `(fbm_6, fbm_23, noise_107, hash)` |
| `1` | M1 (`L161–179`) | **Fractured cliff rock** (macro fissures, crust, pocks, flakes) | `(height, value*(0.39+0.61*shadow), flakes, shadow)` |
| `2` | M1 (`L180–196`) | **Moss cushions & radial leaf rosettes** (`shoots`) | `(bed_height, tips_glow, freshness, island_mask)` |
| `3` | M1 (`L197–202`) | **Dual-scale Voronoi cracks / web** (`n=15, 71`) | `(fbm_21, fbm_53, coarse_ridge, fine_ridge)` |
| `4` | M1 (`L203–207`) | **Advected flow/eddy sheet** (`flowField` + finite-diff grad) | `(0.5 + 7.7*dh/dx, 0.5 + 7.7*dh/dy, spray, micro_filament)` |
| `5` | M1 (`L208–220`) | **Bimodal water foam** (`n=39` primary + `n=117` interstitial) | `(broad, body, bubbles, grain_mix)` |
| `6` | M1 (`L221–237`) | **Alluvial soil / sand / shale clasts** | `(body_height, shade, tint, shale_lump)` |
| `7` | M1 (`L238–250`) | **Fibrous bark / timber** (knotted fissures) | `(groove_height, fibre_shade, aged, crack_seed)` |
| `8` | M1 (`L251–260`) | **3-scale river gravel bed** (`n=27` shingle / `63` coarse / `137` grains) | `(height + 0.07*warp.y, shade, color, stone_coverage)` |
| `9` | M1 (`L336–353`, `else`!) | **Karst limestone solution pits & iron/carbonate veins** | `(mantle - pits + 0.07*vein, 1 - 1.55*pits, mantle, vein)` |
| `10` | M1 (`L261–266`) | **Power-diagram micro-foam** (`n=48` large + `n=122` small) | `(0.5+0.5*slope_x, 0.5+0.5*slope_y, film, bubble_size)` |
| `11` | M1 (`L267–280`) | **Leaf venation & areoles** (`n=37` capillary + `n=93` fine loops) | `(relief, vein, pigment, cell_edge)` |
| `12` | M1 (`L281–298`) | **Leaf cuticle water beads & dry lesions** | `(drop_height*wet, wet_patch, lesion, pattern)` |
| `13` | M1 (`L299–317`) | **Crystalline aggregate / weathered cobble** (`n=83, 187`) | `(relief, shade, grain, quartz)` |
| `14` | M1 (`L318–335`) | **Calcite-filled rock fractures** (proud veins vs. recessed joints) | `(deposit + 0.18*vein - 0.26*joint, 1 - 0.74*joint, deposit, vein)` |
| `15..19` | **M2** (`gpu2.wgsl:L21`) | **Mip-reconstructed slope pairs** (`rockSlopes=15` `[1,2]`, `soilSlopes=16` `[6,7]`, `gravelSlopes=17` `[8,9]`, `leafSlopes=18` `[11,12]`, `cobbleSlopes=19` `[13,14]`) | `(dx_base, dy_base, dx_{base+1}, dy_{base+1})` encoded in `[0,1]` around `0.5` |

> **Verification note:** In `gpu1.wgsl`, `id.z` is dispatched for `0..14` (`[128, 128, 15]`). The `if/else if` ladder explicitly handles `0..8` and `10..14`; slice **`9`** (`karst` limestone solution pits, sampled at `gpu20.wgsl:L1504, L1582, L1866`) falls into the final `else` branch (`L336–353`), which is why `gpu2.wgsl:L13` explicitly includes `i==9` in its `stone` predicate!

---

### 3.2 M2 & M3 (`gpu2.wgsl`, `gpu3.wgsl`): Scale-Aware Mip Slope Reconstruction

Instead of computing a tangent-space normal map at mip 0 and naively box-filtering it down (which averages opposing slopes to `(0, 0)` and flattens distant stone into plastic), Ravine **interleaves M3 and M2 across all 11 mip levels** (`flight.json` frame 0):
1. `pipe[1]` (`M1`) generates mip 0 of slices `0..14` (`[128, 128, 15]`).
2. `pipe[2]` (`M2`) computes mip 0 slopes for slices `15..19` (`[128, 128, 5]`).
3. For each mip $m = 1 \dots 10$:
   - `pipe[3]` (`M3`, `gpu3.wgsl:L1–9`) applies an exact 2×2 box average over mip $m-1$ of slices `0..14`.
   - `pipe[2]` (`M2`, `gpu2.wgsl:L1–23`) **re-differentiates the already-filtered height field at mip $m$**!

#### Exact M2 Slope Equation (`gpu2.wgsl:L5–16`)
For each paired slice $i \in \{1,2,6,7,8,9,11,12,13,14\}$ (with moss slice `2` blending `0.63*t.r + 0.37*t.g` so both cushion bed and shoot tips contribute height):
$$\mathbf{g} = \bigl(h(u+1,v) - h(u-1,v),\; h(u,v+1) - h(u,v-1)\bigr)$$
$$\text{foot} = \frac{1024}{\text{width}_m} = 2^m, \qquad \text{scale}(i, m) = \begin{cases} 0.009\cdot \text{foot}^{0.59} & \text{if } i \in \{1, 2, 9, 13, 14\} \text{ (stone/moss)}\\ 0.009\cdot \text{foot}^{2} & \text{otherwise (soil/timber/gravel/leaves)} \end{cases}$$
$$\text{stored}(\mathbf{g}) = 0.5 + 0.49\,\frac{\mathbf{g}}{\sqrt{\text{scale}(i,m) + \|\mathbf{g}\|^2}}$$

**Why the `0.59` vs `2.0` exponent split is genius:**
- Under a 2×2 box filter of an uncorrelated heightfield, finite-difference magnitudes scale roughly inversely with footprint, while physical tangent step $\Delta x$ doubles at each mip (`foot = 2^m`), so true geometric slope $\mathbf{g}/\Delta x$ scales like $\mathbf{g}/\text{foot}$ — corresponding to `scale ∝ foot^2` in the denominator (`0.009 * foot^2`), which naturally flattens fine leaves and gravel as they recede.
- For **cliff rock, moss cushions, karst, cobble, and calcite fractures** (`stone`), Ravine intentionally uses a much gentler denominator growth **`foot^0.59`**, preserving crisp macroscopic relief and angular rocky facets at mid/far distances without ringing or vanishing into smooth grey!
- **Consumer Biplanar Cone-Footprint Decoding (`gpu20.wgsl:L1230–1276`):** Rather than relying on screen-space `dpdx/dpdy` (which explodes across depth discontinuities at pebble/twig silhouettes), `gpu20.wgsl` projects a camera pixel cone onto the tangent plane (`footprint(p, n, v)` using `oblique = pow(max(0.11, |N·V|), -0.38)`), drops the weakest cardinal axis (`axes(n)` using $n^4$ weights with smooth zero-crossing subtraction), and samples both pigment (`biplanar`) and paired gradient pages (`materialSlope`, pages `15..19`) at the exact shared explicit LOD `f.level + log2(scale)`.

---

### 3.3 M4 (`gpu4.wgsl`): 3D Periodic Turbulent Volume (`96×96×96`)

- **Allocation & Dispatch:** `tex[8]` (`96×96×96`, `rgba8unorm`, `1` mip, **`3.38 MiB`**), single startup dispatch `pipe[4]` (`[24, 24, 24]` × `4×4×4`).
- **Math (`gpu4.wgsl:L4–37`):**
  - Seamless 3D periodic hash (`cell = p % n`, primes `1597334677u`, `3812015801u`, `2798796415u`) + trilinear cubic Hermite `noise(st, n)`.
  - 4-octave `fbm(p)` at periods `5, 10, 20, 40` with weights `0.51, 0.275, 0.145, 0.07` (sum = `1.000`).
  - Evaluates 3 independent cyclic channels $a = \text{fbm}(\mathbf{s})$, $b = \text{fbm}(\mathbf{s}_{yzx} + 0.374)$, $c = \text{fbm}(\mathbf{s}_{zxy} + 0.628)$, domain-warps $\mathbf{q} = \mathbf{s} + 0.263(a,b,c)$, and stores:
    $$\text{eddies}(\mathbf{s}) = \bigl(a,\; b,\; c,\; 0.64\,\text{fbm}(\mathbf{q}) + 0.245\,\text{noise}(\mathbf{q}, 18) + 0.115\,\text{noise}(\mathbf{s}, 46)\bigr)$$
- **Runtime Role (`gpu21–23.wgsl`):** Bound as `structureField` via `cloud(st)` (`gpu23.wgsl:L1029–1102`) for multi-octave flow-advected spray billows, lacey foam filaments, waterfall boil, and mist eddy deflection — all at the cost of hardware trilinear `rgba8unorm` fetches.

---

### 3.4 M5 (`gpu5.wgsl`): Solid 3D Carbonate Mineral Block (`128×128×128`)

- **Design Philosophy (`gpu5.wgsl:L1–2`):** *"Cutting a surface through a solid volume exposes the interior of each grain, including along sharp fractures."* Instead of UV-mapping 2D rock textures (which stretch and seam across overhangs and fractures), `M5` synthesizes a **seamless 3D solid crystal aggregate** (`tex[9]`, `128³`, `rgba8unorm`, `8` mips, **`9.14 MiB`**).
- **Stage 1 (`minerals`, `pipe[5]`, `[32,32,32]` × `4×4×4`, `gpu5.wgsl:L58–84`):**
  - 3-scale periodic 3D value noise `grain(p, n)` at `n = 4` (`base`), `21` (`fine`), `69` (`sand`), domain-warping $\mathbf{u} = \mathbf{p} + 0.054\,\text{base} + 0.012\,\text{fine} + 0.0038\,\text{sand}$.
  - Dual 27-neighbor 3D Voronoi `crystal` (`L31–56`, jitter `0.135 + 0.73*seed`, returning `(d1, d2 - d1, rand.x, rand.y)`):
    - `vein = crystal(u, 9)` → macro fractures (`fault = 1 - smoothstep(0.001, 0.062, vein.g)`), split into proud calcite `filling` (`smoothstep(0.438, 0.611, base.z)`) vs. open recessed `joint = split - filling`.
    - `shard = crystal(u + 0.006*fine.zyx, 31)` → crystal grain boundaries (`cement`), weathered dissolution `pore` modulated by `dissolution = smoothstep(0.348, 0.62, 0.56*base.y + 0.29*fine.y + 0.15*sand.y)`, and bright crystalline `quartz = smoothstep(0.671, 0.923, shard.z) * (1 - cement)`.
  - Packs 4 correlated channels into `sampleBlock`:
    - `R`: `height = fabric - (0.35*joint + 0.12*cement*dissolution + 0.54*pore) + 0.159*(0.56*quartz + 0.59*filling)`
    - `G`: `cavity = 1 - 0.79*pore - 0.64*joint - 0.39*cement*dissolution`
    - `B`: `albedo = 0.374*shard.z + 0.219*vein.z + 0.165*base.x + 0.161*fine.z + 0.081*salt.y`
    - `A`: `inclusion = 0.56*quartz + 0.59*filling`
- **Stage 2 (`reduce`, `pipe[6]`, `7` dispatches `[16³..1³]`, `gpu5.wgsl:L86–97`):** Exact 2×2×2 8-tap box filter (`* 0.125`) generating all 7 coarser 3D mip levels (`64³ -> 1³`).
- **Runtime Consumers (`gpu20.wgsl:L1326–1392`):**
  - `crystalSlope(st, l)`: **4-tap tetrahedral gradient** (`(1,-1,-1), (-1,1,-1), (-1,-1,1), (1,1,1)` at radius `0.00543 * 2^max(0, l)`), spanning a full 3D normal on arbitrary cliff orientations with half the taps of 6-tap central differences.
  - `etchedPoint(p, n, v, scale, l)`: **22 linear steps + 4 binary bisection steps** ray-marching the actual view ray into `carbonate().r` to resolve sub-triangle millimetre rock dissolution relief!
  - `rockHorizon`: 4 tangent-direction horizon samples + 9-step direct-sun raymarch (`(top - h - dt)/(dt + 0.052)`) for micro-grain self-shadowing!

---

## 4. Module M6 — 3D Canopy Radiance Transport (`gpu6.wgsl`)

**M6** is arguably Ravine's crowning global-illumination engineering breakthrough: a startup-only voxel cone-tracing & directional-moment bake that runs in **9 compute dispatches** and produces an **`87.66 MiB`** directional irradiance field preserving **both** colored bounce directionality (green foliage vs. warm sunlit sand) **and** uncontaminated 2nd-order sky-opening visibility!

### 4.1 Grid Geometry & 4-Texture Memory Layout

- **World Volume (`gpu6.wgsl:L81`, `gpu20.wgsl:L125–128`):**
  $$\mathbf{p}(\text{id}) = (\text{id} + 0.5)\cdot 0.20 - (8.0,\; 4.0,\; 30.0)\;\text{m}$$
  - Dimensions: **`80 × 88 × 272`** voxels at **`20 cm` (`0.20 m`)** spacing → **`16.0 m × 17.6 m × 54.4 m`** world extent (`1,914,880` cells).
- **Textures (`flight.json`):**
  1. `tex[10]` (`reflectance`, `80×88×272`, `rgba8unorm`, `1` mip, **`7.30 MiB`**): Static voxelized scene albedo (`rgb`) and cell opacity (`a`).
  2. `tex[11]` (`Incident sunlight and sky`, `80×88×272`, `rgba16float`, `4` mips, **`16.69 MiB`**): Opacity-premultiplied direct radiance (`inject` → 3 levels of `mergeCells`).
  3. `tex[12]` (`Reflected diffuse light`, `80×88×272`, `rgba16float`, `4` mips, **`16.69 MiB`**): Direct + 1st diffuse bounce (`returnLight` → 3 levels of `mergeCells`).
  4. `tex[13]` (`Directional irradiance field`, **`480 × 88 × 272`**, `rgba16float`, `1` mip, **`87.66 MiB`**): **6 side-by-side `80×88×272` panels along X** (`6 × 80 = 480`), storing 6 RGBA16F texels (`48 bytes`) per 20 cm cell!

### 4.2 Stage 1 — Direct Injection, Beach Boost & Ballistic Whitewater (`inject`, `gpu6.wgsl:L29–105`)

Dispatched once (`pipe[7]`, `[20, 22, 68]` × `4×4×4`):
1. **Surface classification & offset (`L55–62, L84–87`):** Estimates 3D inward opacity gradient $\mathbf{g} = \text{normal}(\text{cells}, \text{st})$ via 6-tap central differences (`a - b`), normalizes $\hat{\mathbf{n}}$, and classifies solid cliff walls vs. volumetric foliage:
   $$\text{wall} = \text{smoothstep}(0.39, 0.93, \|\mathbf{g}\|)\cdot\text{smoothstep}(0.34, 0.89, \alpha)$$
   Shifts shadow lookup outward along wall normal by `0.094 m * wall` to eliminate self-shadowing on cliffs.
2. **12-tap Vogel-disk PCF direct shadows (`L63–76, L88–93`):** Samples both `sun` (`4096²` depth32f) and `sky` (`1792²` depth32f) with golden-angle spiral (`2.39996323 rad`, radius `(0.102/32, 0.102/56)`). Blends volumetric foliage incidence (`0.44` isotropic average) with one-sided cliff cosine (`0.093 + 0.88 * max(0, L·N)`):
   $$\text{outgoing} = (4.14, 3.74, 2.79)\,s\cdot\text{incidence} + (0.107, 0.135, 0.160)\,y$$
   Applies underwater Beer–Lambert depth attenuation $\exp(\min(0, p_y)\cdot(0.71, 0.28, 0.40))$ (`L92`).
3. **Warm shoreline sand boost (`L96–100`):** Sun-facing upward-normal warm cells (`n.y in [0.3, 0.81]`, `r - b in [0.03, 0.09]`) near the waterline (`p.y in [-0.2, 0.61] m`) re-test sun visibility at `+0.189*n` and inject warm beach bounce `vec3f(1.14, 0.939, 0.657) * section * coast` — giving the ravine its signature warm sandy bounce light under overhanging banks!
4. **Analytic ballistic aerated waterfall emitter (`whitewater`, `L29–53, L103–104`):** Injects time-averaged diffuse scattering from the waterfall curtain and plunge apron directly into empty/semi-transparent air cells! Uses exact free-fall kinematics from brink height `g.lipHeight`:
   $$v_y = \sqrt{0.0441 + 19.62\,\Delta y}, \quad u = \text{clamp}\!\left(\frac{v_y - 0.21}{9.81\,T_{\text{flight}}},\, 0,\, 1\right)$$
   computes cross-stream jet Gaussian `jet` + asymmetric plunge-apron ellipsoid `foam` (shifted underwater color via `exp(min(0, p.y)*(2.84, 1.35, 1.68))`), and composites behind solid cell opacity: `vec4f(light * a, a) + reflected * (1 - a)`.

### 4.3 Stage 2 — The 12-Path Axial Voxel-Pair Reduction (`mergeCells`, `gpu6.wgsl:L109–128`)

Dispatched 3 times after `inject` (`[10,11,34]`, `[5,6,17]`, `[3,3,9]`) and 3 times after `returnLight` to build the 4-level cone-tracing mip pyramid (`80×88×272` → `40×44×136` → `20×22×68` → `10×11×34`).

#### Exact Pair-Traversal Formula (`gpu6.wgsl:L109–127`)
Given a `2×2×2` block of premultiplied-alpha children $\{a,b,c,d,e,f,h,k\}$, an axial ray traversing adjacent pair $(u, v)$ in the forward direction sees premultiplied emission $u + (1 - u_\alpha)v$ and opacity $u_\alpha + v_\alpha - u_\alpha v_\alpha$. Averaging both traversal directions $(u \to v)$ and $(v \to u)$ yields the **exact symmetric pair operator**:
$$\text{traverse}(u, v) = \frac{\bigl[u + (1 - u_\alpha)v\bigr] + \bigl[v + (1 - v_\alpha)u\bigr]}{2} = u\,(1 - 0.5\,v_\alpha) + v\,(1 - 0.5\,u_\alpha)$$
For the alpha channel this gives the exact combined two-cell opacity $u_\alpha + v_\alpha - u_\alpha v_\alpha = 1 - (1 - u_\alpha)(1 - v_\alpha)$. `mergeCells` sums all **12 axial pairs** (4 along X, 4 along Y, 4 along Z) and divides by `12`:
$$\text{result} = \frac{1}{12}\Bigl(\underbrace{\text{tr}(a,b)+\text{tr}(c,d)+\text{tr}(e,f)+\text{tr}(h,k)}_{X\text{ pairs}} + \underbrace{\text{tr}(a,c)+\text{tr}(b,d)+\text{tr}(e,h)+\text{tr}(f,k)}_{Y\text{ pairs}} + \underbrace{\text{tr}(a,e)+\text{tr}(b,f)+\text{tr}(c,h)+\text{tr}(d,k)}_{Z\text{ pairs}}\Bigr)$$

#### Equivalent Algebraic Form & Direct Comparison with Loft (`agent_notes/2026-12-28_ravine.md §5`)
Since each child $c_i$ participates in exactly 3 face-adjacent pairs, expanding the sum gives the exact equivalent single-pass weighting:
$$\text{result} = \sum_{i=1}^{8} c_i\,\frac{6 - \sum_{j \in \mathcal{N}_{\text{face}}(i)} \alpha_j}{24}$$
Whereas Loft's current `stdlib/lighting/radiance_volume.wgsl` averages all 8 children and scales by $(2 - \bar{\alpha})$ (which ignores spatial topology!), Ravine's 12-path pair reduction distinguishes slabs from checkerboards exactly:
- **4 opaque children in 1 solid slab:** Ravine = **`0.667`** (4/12 parallel rays blocked, 8/12 half-blocked) vs. Loft = `0.750`.
- **4 opaque children in alternating 3D checkerboard:** Ravine = **`1.000`** (all 12 axial pairs hit an opaque cell!) vs. Loft = `0.750`.
- Across all 256 binary occupancy masks, Loft's formula differs on 222 masks (MAE `0.048828125`, worst error `0.25`).

### 4.4 Stage 3 — First Diffuse Bounce (`returnLight`, `gpu6.wgsl:L130–205`)

Dispatched once (`pipe[9]`, `[20, 22, 68]` × `4×4×4`):
1. **Voxel Cone Tracer `follow(origin, ray, spread)` (`L135–156`):**
   - Marches up to `24` adaptive steps starting at `start = 0.46` cells: $\text{step} = \text{clamp}(\text{spread}\cdot(\text{start} + 0.5), 1, 8)$, sampling `cells` at `lod = log2(step)`.
   - Front-to-back premultiplied accumulation: `color += medium.rgb * trans; trans *= (1 - medium.w)`.
   - **Records near-field visibility** at step `i == 4` (or earlier if `at.y >= 1.0`, exiting the top of the canopy volume).
   - **Early-outs** immediately upon exiting the top (`at.y >= 1.0`) or when `trans < 0.008` (clamping `trans = 0`).
2. **Per-voxel jittered Fibonacci spiral (`rotation` + `spiral`, `L159–170`):** 32-bit voxel hash rotates an equal-area Fibonacci spiral (`gold = 2.39996323 rad`, `y` jittered within `[0.203, 0.797]/n`) so neighboring leaves do not alias into the same discrete angular gaps.
3. **Interior & empty-air early-out (`L182–185`):** Skips completely empty cells (`coat.a < 0.002`) AND buried rock interiors (`coat.a > 0.996 && length(gradient) < 0.026`), writing `direct` unchanged!
4. **Wall vs. Foliage 1st-Bounce Integration (`L186–205`):**
   - Traces **`32` cones** (`spread = 0.312`), skipping back-facing wall rays (`turn < 0.002`).
   - Weight `turn = mix(0.926, 4.0 * max(0, dot(ray, normal)), wall)`: cliffs get a one-sided cosine hemisphere (`4/32` normalized over the visible hemisphere), while translucent foliage voxels integrate **both** sides (`0.926`) to capture backlit leaf transmission!
   - Adds sky return `vec3f(0.54, 0.63, 0.711) * skylight * exp(vec3f(0.91, 0.39, 0.51) * min(0, (origin.y - 20)*0.2))` (note: cell `y = 20` is `y = 0 m` waterline!) and stores `direct.rgb + coat.rgb * light * (coat.a / 32)` before running 3 more `mergeCells` passes (`tex[12]`).

### 4.5 Stage 4 — Separated Colored-Bounce & 2nd-Order Sky-Opening Gather (`gather`, `gpu6.wgsl:L210–257`)

Dispatched once (`pipe[10]`, `[20, 22, 68]` × `4×4×4`), writing all 6 side-by-side panels into `tex[13]` (`480 × 88 × 272`, `rgba16float`, `87.66 MiB`):
- **Buried-rock fast early-out (`L216–221`):** If `here.a > 0.996`, writes muted interior ambient (`here.rgb * 0.19, 0`), neutral direction `(0.5, 0.5, 0.5, 0)`, and zeros panels `2..5` without tracing a single cone!
- **72-Direction Hemispherical/Spherical Gather (`L232–246`):** Traces `72` jittered Fibonacci cones (`spread = 0.201`, `norm = 1/72`, `flux = 5.91/72`), **cleanly separating two physical distributions**:
  1. **Colored Diffuse Bounce (4 spherical moments × RGB):**
     - Mean: $\mathbf{c}_0 = \sum_i \mathbf{L}_i$
     - Directional vector moments: $\mathbf{b}_x = \sum_i d_x \mathbf{L}_i,\; \mathbf{b}_y = \sum_i d_y \mathbf{L}_i,\; \mathbf{b}_z = \sum_i d_z \mathbf{L}_i$
  2. **Upper-Hemisphere Sky Visibility ($T_i = \text{select}(0, \text{open}_i, d_y > 0)$, 9 directional moments + local near-visibility):**
     - 0th moment (solid-angle mass): $M_0 = \sum_i T_i$
     - 1st moment (mean opening vector): $\mathbf{M}_1 = \sum_i \mathbf{d}_i T_i$
     - 2nd moment symmetric tensor: diagonal $(d_x^2, d_y^2, d_z^2) T_i$ + off-diagonal $(d_x d_y, d_x d_z, d_y d_z) T_i$
     - Cosine-weighted sky opening & blended near-field visibility: $\text{open} = \tfrac{4}{72} M_{1,y}$, $\text{vis} = \text{mix}(\text{open}, \tfrac{4}{72}\sum \max(0, d_y)\,\text{near}_i, 0.4)$

#### Exact 6-Panel Packing of `tex[13]` (`480 × 88 × 272`, `gpu6.wgsl:L251–256`)

| Panel (`st + i*dx`) | `RGB` Channels | `A` Channel |
|---:|---|---|
| **Panel 0** (`probe`) | `flux * diffuse` (mean colored bounce RGB) | `vis` (60% full sky opening + 40% near-field canopy visibility) |
| **Panel 1** (`direction`) | `0.5 + 0.5 * axes / max(1e-4, mass)` (normalized sky-opening unit/centroid direction) | `open` (full-depth cosine sky opening `4*norm*axes.y`) |
| **Panel 2** (`x`) | `flux * bx` (X directional colored bounce RGB) | `2 * norm * crossTerms.x` ($2\langle d_x d_y T\rangle$) |
| **Panel 3** (`y`) | `flux * by` (Y directional colored bounce RGB) | `2 * norm * crossTerms.y` ($2\langle d_x d_z T\rangle$) |
| **Panel 4** (`z`) | `flux * bz` (Z directional colored bounce RGB) | `2 * norm * crossTerms.z` ($2\langle d_y d_z T\rangle$) |
| **Panel 5** (`span`) | `norm * diagonal` ($\langle d_x^2 T\rangle, \langle d_y^2 T\rangle, \langle d_z^2 T\rangle$) | `norm * mass` ($\langle T\rangle$) |

#### Exact Runtime Consumer Reconstruction (`gpu20.wgsl:L125–128, L1181–1225`)
1. **Cross-panel leak-free UV (`probeUV`, `L125–128`):** Offsets sample point by `+0.204 * n` (1 voxel outward!), clamps normalized `uvw.x` to `[0.00625, 0.99375]` (`[0.5/80, 79.5/80]`) before dividing by `6`, then steps by `+i/6.0` along X so hardware trilinear interpolation never crosses panel seams!
2. **2nd-order clamped-cosine sky convolution (`L1193–1196`):**
   $$\text{square} = \mathbf{n}^2 \cdot \text{span}_{xyz} + (n_x n_y, n_x n_z, n_y n_z)\cdot(x_a, y_a, z_a)$$
   $$\text{irradiance} = \text{span}_w\bigl(0.375 + 2\,\mathbf{n}\cdot\text{opening}\bigr) + 1.875\,\text{square}$$
   $$\text{visible} = \frac{\max(0.068\,\text{span}_w,\; \text{irradiance})}{1 + 0.86\,\max(0,\; \text{irradiance})}$$
   Because the second-order tensor is stored independently of RGB bounce, Ravine resolves the **elongated canyon sky slit along the river** separately from the narrow cross-bank horizon!
3. **Un-mixing near-field vs. full-canopy sky (`L1199`):** Recovers `near = sat((probe.a - 0.6 * direction.a) * 2.5)` to separate bright direct sky windows (`window = visible * (2.95, 3.61, 4.17)`) from scattered local foliage skylight (`haze = (0.34, 0.391, 0.331) * near`).
4. **Independent colored directional bounce (`L1212–1213`):**
   $$\text{moment} = x_{rgb}\,n_x + y_{rgb}\,n_y + z_{rgb}\,n_z, \qquad \text{bounce} = \max(0.116\,\text{probe}_{rgb},\; \text{probe}_{rgb} + 1.79\,\text{moment})$$
   Because `bounce` uses independent per-channel vector moments (`x.rgb, y.rgb, z.rgb`), warm light reflected from sunlit sand hits one face of a rock while green foliage bounce hits the opposite face — **and neither can tilt the bright blue sky opening overhead!**

---

## 5. What Ravine Does Exceptionally Well (Design Principles → Loft Takeaways)

| Principle | Ravine Implementation (M0–M6) | Why It Matters & Direct Loft Transfer (`0 LOC` in `crates/`) |
|---|---|---|
| **1. Separate Sky Geometry from Colored Bounce** | `M6 gather` (`gpu6.wgsl:L210–257`) packs 9 upper-hemisphere sky-visibility moments (0th + 1st + 2nd order tensor) completely independently from 4 RGB bounce moments (`probe`, `bx, by, bz`). | Merging bounce and sky into a single SH vector lets bright green/warm bounce from below corrupt the overhead sky opening direction. In Loft (`north_shore_v6`), retaining even the 4 cast sky-ray directions before interpolation immediately restores opposing-leaf directional contrast (`agent_notes/2026-12-28_ravine.md §2`). |
| **2. Topology-Aware 12-Path Voxel Reduction** | `M6 mergeCells` (`gpu6.wgsl:L109–128`): `traverse(a,b) = a*(1-0.5*b.a) + b*(1-0.5*a.a)` averaged over 12 axial pairs = $\sum c_i (6 - \sum_{\mathcal{N}}\alpha_j)/24$. | Same 8 loads as Loft's `stdlib/lighting/radiance_volume.wgsl`, yet exact on slabs (`0.667`) and checkerboards (`1.000`) instead of `0.750` for both — eliminates light leaks through thin walls and preserves narrow canopy gaps. |
| **3. Re-Differentiate Slopes at Every Mip Level** | `M2–M3` (`gpu2.wgsl:L9–16`): interleaves 2×2 box filtering of heightfields with mip-local slope reconstruction regularized by `foot^0.59` (stone) vs. `foot^2` (foliage/gravel). | Prevents distant rock faces from washing out into flat plastic while avoiding normal-map shimmering; pairs cleanly with `gpu20.wgsl`'s cone-projected biplanar LOD (zero `dpdx/dpdy` silhouette overfiltering!). |
| **4. Solid 3D Procedural Rock Volume + Tetrahedral Normals** | `M5` (`gpu5.wgsl`): `128³` periodic 3D Voronoi crystal/vein/pore block (`9.14 MiB`) + 4-tap tetrahedral `crystalSlope` + 3D ray-marched `etchedPoint`. | Completely eliminates UV seams and stretching across overhangs and cliff fractures, exposing realistic crystal grain interiors along every cut plane. |
| **5. Coupled Single-Field Wind/Current with Waterline Clamp & Dual-Time Motion** | `M0` (`gpu0.wgsl`): 1 dispatch/frame (`64×80×224`, `rgba16float`) driving both aerial gusts (`y >= 0`) and plunge-pool currents (`y < 0`), clamped at `±0.5` voxel (`windUVW`) and evaluated at both `gustNow` and `gustLast`. | Gives trunks, petioles, leaves, foliage shadows, and TAA motion vectors one coherent physical motion source — zero detached shadows, zero waterline filter bleed, and zero geometry rebuilds. |
| **6. Bake Static Complexity Once, Keep Per-Frame Work Tiny** | `40` startup-only compute dispatches build `247.53 MiB` of rich correlated textures (`M1–M6`); steady-state per-frame cost across all of `M0–M6` is **just 1 dispatch (`pipe[0]` `gusts`)**! | Maps directly to Loft's `on dirty(...)` / load-time bake architecture (`bake_tier2`, `on_dirty` skies) — keep Ravine's clever mathematical kernels while keeping Loft's tighter VRAM footprint. |
