# Ravine Deep Study 02 — Hydrodynamics, Shallow Water, Refracted Caustics, Waves, Plunge & Waterfall Transfer (Modules M7–M14)

> **Scope:** Deep, hierarchical, equation- and line-cited technical manual covering Ravine's coupled fluid and optical-surface simulation stack (**Modules M7–M14**, **24 compute pipelines `P11–P34`**).  
> **Primary Sources:**
> - [`modules.tsv`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/modules.tsv) & [`flight.json`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/flight.json) (Chrome 159 / Apple Metal 3 capture, startup frame `f0` + 97 post-startup frames `f1..f97`)
> - Captured WGSL modules: [`gpu7.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu7.wgsl), [`gpu8.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu8.wgsl), [`gpu9.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu9.wgsl), [`gpu10.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu10.wgsl), [`gpu11.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu11.wgsl), [`gpu12.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu12.wgsl), [`gpu13.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu13.wgsl), [`gpu14.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu14.wgsl)
> - Context study: [`2026-12-28_ravine.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-28_ravine.md)

---

## Level 0 — Top-Level Architecture & Unified Disturbance Loop

Ravine's hydrodynamics stack does **not** treat a creek, a waterfall, splash curtains, plunge bubbles, foam rafts, bank wetness, and underwater caustics as separate visual effects. Instead, **one causal physical disturbance flows monotonically across 8 coupled compute modules (`M7–M14`) packed into three master GPU atlases (`T17` `torrent`, `T18` `photons`, `T42` `deepShadow`)**:

1. **Upstream Channel & Lip History (`M7` @ `240 Hz`):** A finite-volume shallow-water solver advances two river reaches on a `6.25 cm` grid (`112×272`), records a `1.07 s` (`256`-sample × `32`-column) ring buffer right at the waterfall brink, computes a **pre-filter discharge gauge** so rock interpolation never invents water, and borrows nearby wet-cell levels (`shoreState`) so exposed bank rocks receive exact waterline wetness and horizon occlusion.
2. **Ballistic Waterfall & Plunge Impact (`M14` @ `1×/frame`):** `230,577` Lagrangian discharge parcels sample the `M7` lip history at each parcel's **birth time** (`g.eye.w - age`), fold into a volume-conserving sheet ($h(t) = q / v(t)$), simultaneously deposit oblique optical density into `T42` (`transmit`) and integrate mass, horizontal momentum, and entrained air across the moving plunge-pool surface (`intercept` → `spread`), publishing `impactFlux` (`64×64`) into `T17`.
3. **Coupled Plunge Waves, Two-Age Foam, Rim Capillarity & Shelf Waves (`M9` @ `120 / 60 / frame`, `M10` @ `60 Hz`):** `impactFlux` directly depresses and rebounds the plunge-pool wave equation (`M9.surge`), launches reservoir-sampled splash fans (`M9.rebound`) whose free rims evolve under a 64-step Lagrangian surface-tension solver (`M9.capillarity` → `M14.loft`/`overhead`), and seeds a **two-age foam field** (`M9.carryFoam`, `M9.riffles`) distinguishing fresh bright white bubbles from draining, shear-tearing old rafts. Upstream rapids feed a conservative two-band wave PDE (`M10.propagate`) across the rock shelf.
4. **3D Two-Phase Plunge Volume, Pressure Projection & Bubble Sorting (`M11–M13` @ `60 Hz` + conditional sort):** `M11.entrain` injects `impactFlux` into a `64×40×60` (`6.25 cm`) 3D mixture grid and advances `496,800` bubble/cap slots (including closed-form capillary spheroid oscillations and Weber shear fragmentation). `M12` enforces incompressibility via 5 warm-started weighted-Jacobi sweeps per `60 Hz` tick. When the camera is underwater near bubbles (`2/97` frames), `M13` radix-bins `460,800` submerged bubbles into `4,096` logarithmic perspective slices and emits an indirect draw command.
5. **Dual-Filter Shared-Surface Solar Caustics (`M8` @ `1×/frame`):** Reads the exact same height field (`swellHeight` + `shelfBands` + `ringWaves` + `14`-mode `capillaries`) as the camera normals, but filters it with an isotropic sun-cell footprint rather than a grazing view cone — splatting integer-conserved photon packets across 16 depth slices (`3.50 m`) in two world-snapped cascades while precomputing analytic surface Jacobians (`tr(J)`, `det(J)`) for deep/vertical receivers.

```mermaid
flowchart TD
    subgraph FIXED["Fixed-Step Hydrodynamics (4 : 2 : 1 Substep Ratio)"]
        M7A["M7.advance (240 Hz, 112x272)<br/>Well-balanced FVM + 256x32 lip ring"]
        M7P["M7.pack (1x/frame)<br/>wetState + shoreState + pre-filter gauge"]
        M9W["M9.whitecaps (120 Hz, 256x256)<br/>Feeder waves + 120 Hz lip wave ring"]
        M9S["M9.surge (120 Hz, 256x256)<br/>Plunge wave PDE + core/rim forcing"]
        M9F["M9.carryFoam (60 Hz, 384x768)<br/>Two-age foam + staggered UV departure"]
        M9R["M9.riffles (60 Hz, 480x224)<br/>Boulder-step surface foam & shear"]
        M10["M10.propagate (60 Hz, 288x576)<br/>2-band shelf wave leapfrog"]
        M11["M11.entrain (60 Hz, 64x40x60)<br/>Mixture advect + 496.8k bubbles/caps"]
        M12["M12.div -> relax x5 -> project (60 Hz)<br/>Incompressible plunge velocity"]
    end

    subgraph FRAME["Per-Frame Waterfall, Splash & Optical Bakes (1x/frame)"]
        M14D["M14.deposit (230,577 parcels)<br/>Ballistic sheet -> density + impulse"]
        M14S["M14.spread (64x64)<br/>6 cm Gaussian -> impactFlux"]
        M14T["M14.transmit (64x192x48)<br/>Fwd/Rev Beer-Lambert jet light"]
        M9RB["M9.rebound (128x2) -> M9.capillarity (128x256)<br/>Reservoir fans + 64-step surface tension"]
        M14L["M14.loft (127x32x40) -> M14.overhead (192x64x128)<br/>Splash fan opacity + sky transmission"]
        M8["M8.deposit (96x96x2) -> M8.focus (64x192)<br/>16-slice photon splat + Jacobian atlas"]
        M13["M13.binGas -> scanGas -> scatterGas<br/>Conditional 4,096-bin log depth sort (2/97 fr)"]
    end

    M7A --> M7P
    M7P -->|"T17: feederState"| M9W
    M7P -->|"T17: channelState & channelShore"| M9R
    M7P -->|"T17: spill & gauge history"| M14D
    M9W -->|"T17: 120 Hz lip crest ring"| M14D
    M14D --> M14S
    M14D --> M14T
    M14S -->|"T17: impactFlux (64x64)"| M9S
    M14S -->|"T17: impactFlux"| M9F
    M14S -->|"T17: impactFlux"| M9RB
    M14S -->|"T17: impactFlux"| M11
    M9S -->|"T17: plungeState"| M9F
    M9S -->|"T17: plungeState"| M9RB
    M9S -->|"T17: plungeState"| M14D
    M9S -->|"T17: plungeState"| M11
    M9S -->|"T17: plungeState"| M8
    M9RB --> M9L_CAP["M9.capillarity"]
    M9L_CAP --> M14L
    M10 -->|"T17: shelfBands"| M8
    M11 --> M12
    M12 -->|"T37: waterVolume"| M11
    M11 -->|"B14: 460.8k bubbles"| M13
```

---

## Level 1 — Execution Cadences, Dispatch Census & Atlas Memory Layout

### 1.1 Exact Pipeline Execution Census (`flight.json`, `P11–P34`)

Across the 97 post-startup frames (`f1..f97`), Ravine locks its fixed-step hydrodynamics to an exact **`4 : 2 : 1`** substep ratio (`1,260 : 630 : 315` total dispatches, scaling proportionally with frame delta as 2–4 `60 Hz` ticks per rendered frame):

| Pipe | Module & Stage | Cadence / `dt` | Workgroup Size | Dispatch Grid | Startup (`f0`) | Post (`f1..97`) | Typical / Frame |
|---:|---|---|---|---:|---:|---:|---|
| `P11` | `M7.initial` | Load-time | `(8, 8, 1)` | `(14, 34, 1)` | `1` | `0` | `0` (once) |
| `P12` | `M7.advance` | `240 Hz` (`1/240 s`) | `(8, 8, 1)` | `(14, 34, 1)` | `76` (`0.317 s`) | `1,260` | `8–16` (`14×50`) |
| `P13` | `M7.pack` | `1×/frame` | `(8, 8, 1)` | `(14, 34, 1)` | `1` | `97` | `1` |
| `P14` | `M8.deposit` | `1×/frame` | `(8, 8, 1)` | `(96, 96, 2)` | `1` | `97` | `1` |
| `P15` | `M8.focus` | `1×/frame` | `(16, 8, 1)` | `(64, 192, 1)` | `1` | `97` | `1` |
| `P16` | `M9.surge` | `120 Hz` (`1/120 s`) | `(8, 8, 1)` | `(32, 32, 1)` | `2` | `630` | `4–8` (`8×48`) |
| `P17` | `M9.whitecaps` | `120 Hz` (`1/120 s`) | `(8, 8, 1)` | `(32, 32, 1)` | `2` | `630` | `4–8` (`8×48`) |
| `P18` | `M9.carryFoam` | `60 Hz` (`1/60 s`) | `(8, 8, 1)` | `(48, 96, 1)` | `1` | `315` | `2–4` (`4×48`) |
| `P19` | `M9.riffles` | `60 Hz` (`1/60 s`) | `(8, 8, 1)` | `(60, 28, 1)` | `1` | `315` | `2–4` (`4×48`) |
| `P20` | `M10.propagate` | `60 Hz` (`1/60 s`) | `(8, 8, 1)` | `(36, 72, 1)` | **`1,441`** (`24.0 s` spin-up!) | `315` | `2–4` (`4×48`) |
| `P21` | `M9.rebound` | `1×/frame` | `(8, 1, 1)` | `(16, 1, 1)` | `1` | `97` | `1` |
| `P22` | `M9.capillarity` | `1×/frame` | `(256, 1, 1)` | `(128, 1, 1)` | `1` | `97` | `1` |
| `P23` | `M11.entrain` | `60 Hz` (`1/60 s`) | `(4, 4, 4)` | `(16, 10, 15)` | `1` | `315` | `2–4` (`4×48`) |
| `P24` | `M12.divergence` | `60 Hz` (`1/60 s`) | `(4, 4, 4)` | `(16, 10, 15)` | `1` | `315` | `2–4` (`4×48`) |
| `P25` | `M12.relax` | `5× per 60 Hz` | `(4, 4, 4)` | `(16, 10, 15)` | `5` | `1,575` | `10–20` (`20×48`) |
| `P26` | `M12.project` | `60 Hz` (`1/60 s`) | `(4, 4, 4)` | `(16, 10, 15)` | `1` | `315` | `2–4` (`4×48`) |
| `P27` | `M13.binGas` | Conditional | `(128, 1, 1)` | `(3600, 1, 1)` | `0` | `2` | `0` (`2/97` frames) |
| `P28` | `M13.scanGas` | Conditional | `(256, 1, 1)` | `(1, 1, 1)` | `0` | `2` | `0` (`2/97` frames) |
| `P29` | `M13.scatterGas` | Conditional | `(128, 1, 1)` | `(3600, 1, 1)` | `0` | `2` | `0` (`2/97` frames) |
| `P30` | `M14.deposit` | `1×/frame` | `(128, 1, 1)` | `(1802, 1, 1)` | `1` | `97` | `1` |
| `P31` | `M14.transmit` | `1×/frame` | `(8, 4, 8)` | `(8, 48, 1)` | `1` | `97` | `1` |
| `P32` | `M14.spread` | `1×/frame` | `(8, 8, 1)` | `(8, 8, 1)` | `1` | `97` | `1` |
| `P33` | `M14.loft` | `1×/frame` | `(8, 8, 1)` | `(4, 5, 127)` | `1` | `97` | `1` |
| `P34` | `M14.overhead` | `1×/frame` | `(8, 8, 4)` | `(24, 16, 1)` | `1` | `97` | `1` |

### 1.2 Complete Resource & Master Atlas Memory Map (`T14–T42`, `B11–B19`)

To stay within WebGPU's per-stage sampled-texture binding budget, Ravine packs **13 distinct simulation outputs** into one `2048×3648` `rgba16float` master atlas (`T17`, bound everywhere as `torrent`), packs both caustic cascades and Jacobian maps into `T18` (`photons`), and packs three 3D light-transmission volumes into `T42` (`deepShadow`).

| ID | Label in `flight.json` | Dimensions / Element Count | Format / Stride | Exact Size | Owner / Role |
|---|---|---|---|---:|---|
| `T14` | `Bathymetry` | `112 × 272` | `rg32float` | `243,712 B` (`0.23 MiB`) | `M7` bed elevation (`x`) + nominal water surface (`y`) |
| `T15–16` | `Stream state` (×2) | `112 × 272` | `rgba32float` | `974,848 B` (`0.93 MiB`) | `M7` ping-pong `(level, vx, vz, air)` |
| **`T17`** | **`Channels and plunge pool` (`torrent`)** | **`2048 × 3648`** | **`rgba16float`** | **`59,768,832 B` (`57.00 MiB`)** | **Master 2D hydrodynamics atlas (see exact tile map below)** |
| **`T18`** | **`Refracted sunlight` (`photons`)** | **`1024 × 1536`** | **`rgba16float`** | **`12,582,912 B` (`12.00 MiB`)** | **`M8` Jacobian strips (`256×1408`) + 2×16 caustic slices (`768×1536`)** |
| `T19` | `Shoreline` (surge) | `256 × 256` | `r8unorm` | `65,536 B` (`0.06 MiB`) | `M9.surge` permeability mask |
| `T20–23` | `Local waves and advected foam` (×4) | `256 × 256` | `rgba16float` | `2,097,152 B` (`2.00 MiB`) | `M9.surge` (×2) + `M9.whitecaps` (×2) ping-pong |
| `T24` | `Shoreline` (foam) | `384 × 768` | `r8unorm` | `294,912 B` (`0.28 MiB`) | `M9.carryFoam` permeability + bank-normal mask |
| `T25–28` | `Local waves and advected foam` (×4) | `384 × 768` | `rgba16float` | `9,437,184 B` (`9.00 MiB`) | `M9.carryFoam` state (×2) + staggered `origins`/`departure` (×2) |
| `T29–30` | `Local waves and advected foam` (×2) | `480 × 224` | `rgba16float` | `1,720,320 B` (`1.64 MiB`) | `M9.riffles` ping-pong |
| `T31–32` | `Height and vertical velocity` (×2) | `288 × 576` | `rgba16float` | `2,654,208 B` (`2.53 MiB`) | `M10.propagate` two-band shelf wave ping-pong |
| `T33–34` | `Local waves and advected foam` (×2) | `128 × 2` | `rgba16float` | `4,096 B` (`4 KiB`) | `M9.rebound` 128 splash-fan launch records |
| `T35` | `Splash rim trajectories` | `512 × 384` | `rgba16float` | `1,572,864 B` (`1.50 MiB`) | `M9.capillarity` solved rim paths, deviations & 32 bead drops/fan |
| `T36` | `Plunge cavity` (`wall`/`cavity`) | `64 × 40 × 60` | `r8unorm` | `153,600 B` (`0.15 MiB`) | `M11`/`M12` open-fluid occupancy mask |
| `T37–40` | `Water and air`, `Before projection`, `Pressure` (×2) | `64 × 40 × 60` | `rgba16float` | `4,915,200 B` (`4.69 MiB`) | `M11`/`M12` 3D velocity+gas & ping-pong pressure potential |
| `T41` | `Plunging water footprint` (`transfer`) | `64 × 64` | `rgba16float` | `32,768 B` (`32 KiB`) | `M14.spread` filtered impact flux (copied into `T17`) |
| **`T42`** | **`Light transmission through water` (`deepShadow`)** | **`128 × 272 × 128`** | **`rgba8unorm`** | **`17,825,792 B` (`17.00 MiB`)** | **`M14.transmit` (`64×192×48`) + `M14.overhead` (`64×192×128`) + `M15` (`128×80×120`)** |
| `B11` | `Spill history` (`FlowMemory`) | `2×112` ticks + `32×256` states | `896 + 32×4112 B` | `132,480 B` (`0.13 MiB`) | `M7` inlet clocks & `1.07 s` lip discharge ring buffer |
| `B12` | `Caustic energy` (`photonEnergy`) | `384 × 384 × 16 × 2` | `atomic<u32>` | `18,874,368 B` (`18.00 MiB`) | `M8.deposit` integer photon accumulator |
| `B13` | `Wave speeds and submerged faces` (`ShelfCell`) | `288 × 576 = 165,888` | `48 B/cell` | `7,962,624 B` (`7.59 MiB`) | `M10` face conductances, restoring, drag, harmonic forcing |
| `B14` | `Resolved bubbles` (`Bubble`) | `496,800` slots | `64 B/bubble` | `31,795,200 B` (`30.32 MiB`) | `M11`/`M13`: `36k` large + `108k` primary + `316.8k` capture + `36k` caps |
| `B15` | `Bubble distance bins` (`Bins`) | `4,096` offsets + `460,800` keys | `4 B` + `8 B` | `3,702,784 B` (`3.53 MiB`) | `M13` log-depth histogram & `(bin, rank)` keys |
| `B16` | `Bubble draw order` (`Instances`) | `16 B` cmd + `460,800` indices | `u32` | `1,843,216 B` (`1.76 MiB`) | `M13` back-to-front sorted bubble instance indices |
| `B17` | `Discharge parcels` (`Parcel`) | `230,577` parcels | `28 B/parcel` | `6,456,156 B` (`6.16 MiB`) | `M14.deposit` material-space waterfall vertices |
| `B18` | `Water volume per cell` (`density`) | `1,572,864` voxels | `atomic<u32>` | `6,291,456 B` (`6.00 MiB`) | `M14` reused scratch (`64×192×48` jet / `192×64×128` splash) |
| `B19` | `Discharge and momentum at impact` (`impulse`) | `64 × 64` cells | `4 × atomic<i32>` | `65,536 B` (`64 KiB`) | `M14.deposit` → `M14.spread` fixed-point crossing integral |
| **Total (M7–M14)** | **29 textures + 9 storage buffers** | — | — | **`191,470,400 B` (`182.60 MiB`)** | *(Includes shared `T17` ring/foam regions & `T42` bubble cluster; `109.05 MiB` tex + `73.55 MiB` buf)* |

#### Exact Sub-Rectangle Map of `T17` (`torrent`, `2048 × 3648`, `57.00 MiB`)

Every reader (`gpu8.wgsl:265–375`, `gpu8.wgsl:538–605`) accesses `T17` at exact pixel offsets:

| Sub-Rectangle `(x0..x1, y0..y1)` | Size | Writer | Reader Helper | World Mapping & Contents |
|---|---:|---|---|---|
| `(0..112, 0..208)` | `112×208` | `M7.pack` | `channelState` (`gpu8:265`) | Lower creek reach (`x∈[-3.5, 3.5]`, `z∈[7.0, 20.0]`, `16/m`): `(level, vx, vz, air)` |
| `(0..112, 208..272)` | `112×64` | `M7.pack` | `feederState` (`gpu8:289`) | Upper waterfall feeder (`x∈[-5, 2]`, `z` from `g.brink.y`, `16/m`): `(level, vx, -vz, air)` |
| `(150..182, 0..256)` | `32×256` | `M7.pack` | `launch` (`gpu8:349`) | Reverse-time `240 Hz` lip state (`1.07 s` history, `i.x∈[38,70) + 112`) |
| `(192..224, 0..256)` | `32×256` | `M7.pack` | `launch` (`gpu8:350`) | Reverse-time `240 Hz` **pre-filter flux gauge** `(q, h, q·vy, -q·vz)` (`+154`) |
| `(256..448, 0..256)` | `192×256` | `M9.whitecaps` | `feederWaves` (`gpu8:295`) | Feeder short waves (`64/m`, origin `(-3, -29.03)`): `(h, v, foam, air)` |
| `(448..512, 0..256)` | `64×256` | `M9.whitecaps` | `launch` (`gpu8:355`) | `120 Hz` lip wave crest ring (`2.13 s` history, `x∈[192,256)` + `256`) |
| `(0..256, 272..528)` | `256×256` | `M9.surge` | `plungeState` (`gpu8:300`) | Plunge pool wave PDE (`40/m`, origin `(-4.25, -25.75)`): `(h, v, foam, perm)` |
| `(256..368, 272..480)` | `112×208` | `M7.pack` | `channelShore` (`gpu8:270`) | Borrowed shore wet level, bed height, horizon shadow, contact AO |
| `(384..448, 272..336)` | `64×64` | `M14.spread` | `impactFlux` (`gpu8:304`) | Filtered waterfall impact (`25/m` around `g.impact`): `(q_y, q_x, q_z, q_air)` |
| `(384..512, 336..338)` | `128×2` | `M9.rebound` | `freeFan` (`gpu8:486`) | 128 splash-fan launch records: row 0 `(pos, power)`, row 1 `(vel, cycle)` |
| `(0..384, 528..1296)` | `384×768` | `M9.carryFoam` | `foamState` (`gpu8:308`) | Plunge/reach surface velocity & two-age foam (`48/m`, `8 × 16 m`) |
| `(0..512, 1296..1680)` | `512×384` | `M9.capillarity` | `ejection` (`gpu8:538`) | Solved rim paths, deviations (`+128`), and 32 shed bead drops (`+256`) |
| `(0..480, 1680..1904)` | `480×224` | `M9.riffles` | `riffleFilm` (`gpu8:284`) | Transposed boulder-step foam (`40/m`, `12 × 5.6 m`, `riffleOrigin=(-2.8,7.28)`) |
| `(512..2048, 768..3072)` | `1536×2304` | `M18.ringWave` | `ringWaves` (`gpu8:324`) | 3 impact-ring wave pools at `256/m` (`27.00 MiB` sub-atlas; see Study 03) |
| `(0..288, 3072..3648)` | `288×576` | `M10.propagate` | `shelfBands` (`gpu8:585`) | Two-band shelf waves (`48/m`, `6 × 12 m`, origin `(-3.25, -2.0)`) |

---

## Level 2 — Deep Module-by-Module Technical Breakdown

---

### 2.1 Module M7 — Shallow Water & Discharge ([`gpu7.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu7.wgsl), 216 lines)

#### Architecture & Data Layout
`M7` packs **two spatially disjoint river reaches** into a single `112 × 272` `rgba32float` grid (`dx = 1/16 = 0.0625 m`, `dt = 1/240 s`, `g = 9.81 m/s²`, `gpu7.wgsl:17–20`) separated by `secondReach = 208`:
- **Reach 0 (`y ∈ [0, 208)`):** The lower creek / boulder-step channel (`7.0 m × 13.0 m`).
- **Reach 1 (`y ∈ [208, 272)`):** The upper waterfall feeder reach (`7.0 m × 4.0 m`) leading over the brink at `y = 210.172`.
- State per cell: `vec4f(level, v_x, v_z, air)` (`gpu7.wgsl:22–31`), where `level = max(bottom, q.x)` and depth `h = level - bottom`. Conserved vector is $\mathbf{q} = h \cdot (1, v_x, v_z, \text{air})$ (`gpu7.wgsl:33–35`).

#### Hydrostatic Well-Balanced Flux Reconstruction (`face`, `gpu7.wgsl:41–52`)
Over rocky bed steps, naïve shallow-water stencils generate spurious waves in a resting lake. `M7` uses **hydrostatic sill reconstruction** (Audusse-style) with a Rusanov/Lax–Friedrichs numerical flux and an explicit pressure-subtraction term:

$$
z_{\text{sill}} = \max(b_L, b_R), \qquad h_L^* = \max(0, \eta_L - z_{\text{sill}}), \qquad h_R^* = \max(0, \eta_R - z_{\text{sill}})
$$

$$
\lambda = \max\!\left(|u_L| + \sqrt{g h_L^*},\; |u_R| + \sqrt{g h_R^*}\right)
$$

$$
\mathbf{F}_{L\to R} = \frac{1}{2}\Big(\mathbf{f}(\mathbf{q}_L^*, \mathbf{n}, u_L) + \mathbf{f}(\mathbf{q}_R^*, \mathbf{n}, u_R) - \lambda(\mathbf{q}_R^* - \mathbf{q}_L^*)\Big) - \begin{pmatrix} 0 \\ \frac{1}{2} g (h_L^*)^2 \mathbf{n} \\ 0 \end{pmatrix}
$$

where $\mathbf{f}(\mathbf{q}, \mathbf{n}, u) = \mathbf{q}u + (0, \tfrac{1}{2}g q_0^2 \mathbf{n}, 0)^T$ (`gpu7.wgsl:36–38`). Notice the crucial verification property: for a stationary level pool ($\eta_L = \eta_R$, $u_L = u_R = 0$), $h_L^* = h_R^*$, so the flux evaluates to **identically zero** on every face regardless of bed step height!

#### Inlet Oscillators, Friction Drag & Depth-Integrated Air Entrainment (`advance`, `gpu7.wgsl:74–132`)
1. **Per-column deterministic inlet oscillators (`gpu7.wgsl:81–94`):** At the upstream boundary rows `y = secondReach - 2` (`206`) and `y = extent.y - 2` (`270`), each column owns its own `u32` tick counter in `memory.ticks[reach][i.x]`, driving multi-frequency longitudinal pulses and cross-stream eddies:
   - $\text{pulse} = \sin(1.09t + 1.317) + 0.66\sin(2.42t + 0.73x) + 0.43\sin(5.71t - 1.42x)$
   - $\text{eddy} = \sin(3.41t + 4.23x + 0.49\,\text{pulse}) + 0.54\sin(12.81t - 8.94x)$
   - Modulates inlet level by $+\text{wet}(0.012\,\text{pulse} + 0.006\,\text{eddy})$, transverse speed $v_x = 0.128\,\text{wet}\cdot\text{eddy}$, axial speed $\times(1 + 3.81\,\text{pressure})$, and air $\times(1 + 0.26\,\text{eddy})$.
2. **Manning-like turbulent bed drag & speed clamp (`gpu7.wgsl:117–121`):**
   $$\text{drag} = 1 + \Delta t\left(0.14 + \frac{0.021\,\|\mathbf{v}\|}{\max(0.051, h)^{4/3}}\right), \qquad \mathbf{v} \leftarrow \mathbf{v} \cdot \frac{\operatorname{smoothstep}(0.003, 0.025, h)}{\max(\text{drag},\; \|\mathbf{v}\| / 4.08)}$$
   The $h^{-4/3}$ denominator is exact Manning hydraulic-radius scaling; the `4.08 m/s` cap guarantees CFL stability ($\Delta t/\Delta x \cdot (4.08 + \sqrt{g h}) < 1$).
3. **Froude + convergence air entrainment (`gpu7.wgsl:122–130`):**
   - Horizontal convergence: $c = \operatorname{clamp}\big(\frac{v_{x,W}-v_{x,E}+v_{z,S}-v_{z,N}}{2\Delta x},\; 0,\; 18\big)$
   - Froude number: $\text{Fr} = \|\mathbf{v}\| / \sqrt{g\max(0.025, h)}$, $\text{churn} = \operatorname{smoothstep}(0.72, 1.76, \text{Fr})$
   - $\text{entrain} = \text{churn}(c + 1.7) + 0.87\max(0, c - 2.7)$
   - Implicit exponential relaxation: $\text{air} = \frac{\text{foam} + \Delta t\cdot\text{entrain}}{1 + \Delta t(\text{entrain} + \text{escape})}$, with downstream-longer bubble retention $\text{escape} = \operatorname{mix}(0.294, 0.802, \operatorname{smoothstep}(62, 92, y))$.

#### Lip Ring Buffer, Pre-Filter Flux Gauge, `wetState` & `shoreState` (`gpu7.wgsl:97–104, 135–216`)
- **Lip ring capture (`gpu7.wgsl:97–104`):** On every `240 Hz` step, columns `i.x ∈ [38, 70)` (`32` columns = `2.0 m` lip width) at row `y = 210` linearly interpolate `mix(wetState(i), wetState(i+(0,1)), 0.172)` into `memory.spill[k].states[slot]` (256-entry ring = **`1.067 s`** history).
- **`wetState` under-rock extrapolation (`gpu7.wgsl:135–152`):** Dry cells store boulder height, not stream height. Before packing for bilinear filtering, `wetState` averages the `3×3` same-reach neighborhood weighted by `smoothstep(0.008, 0.038, depth) * select(1, 9, center)` so linear taps near rock banks never blend rock altitude into the water surface!
- **Reverse-time lip pack & pre-filter discharge gauge (`gpu7.wgsl:200–215`):** `pack` unwraps the ring buffer into reverse-time rows (`ago = 1..256`) at `(x+112, y)` so consecutive ages sit adjacent across ring wrap-around. Crucially, a second strip at `(x+154, y)` computes the **exact lip discharge *before* cross-lip bilinear filtering**:
  $$h_{\text{lip}} = \max(0,\; \text{flow.x} - b_{\text{lip}}), \qquad q = h_{\text{lip}} \max(0, -\text{flow.z}), \qquad \text{gauge} = (q,\; h_{\text{lip}},\; q\cdot v_y,\; -q\cdot v_z)$$
  *(Comment at `gpu7.wgsl:207–209`: "Interpolating height across a partly dry ledge before multiplying by velocity would invent water on the rock.")*
- **`shoreState` horizon occlusion & wet-front borrowing (`gpu7.wgsl:158–190`):** Sweeps **8 azimuths** ($k\pi/4$) × **4 quadratic-spaced rings** ($r = 1 + j(j+1) \in \{1, 3, 7, 13\}$ cells = `6.25..81.25 cm`):
  - Horizon solid-angle proxy: $\tan\theta = \max(0, b_q - \eta - 0.017) / \text{reach}$, $\text{occult} = \frac{\tan^2\theta}{1 + \tan^2\theta} = \sin^2\theta$, distance-attenuated by $(1 + 0.83\,\text{reach})^{-1}$; averages max tilt (`shadow`) and `j==0` ring (`contact`).
  - Wet-level borrowing: accumulates nearby moving wet cells weighted by $\operatorname{smoothstep}(0.005, 0.048, h_q) / r^2$ into `front`, blending into dry bank cells (`mix(front, level, smoothstep(-0.027, 0.044, level - bottom))`) so inclined boulders get a crisp, current-coupled wetting front!

---

### 2.2 Module M8 — Refracted Sun & Depth-Sliced Caustics ([`gpu8.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu8.wgsl), 869 lines)

#### Shared Water Height & Normal Stack (`gpu8.wgsl:585–714`)
Both the camera normal (`waterNormal`, `gpu8.wgsl:698–714`) and solar caustic passes (`deposit`, `focus`) evaluate the **exact same composite surface**:
1. **`shelfBands(st)` (`gpu8.wgsl:585–605`):** Fast 4-tap **cubic B-spline** reconstruction (`s = a + (4 - 6u² + 3u³)/6`, Sigg & Hadwiger dual-bilinear trick) of `M10`'s `288×576` two-band shelf waves (`48/m`), ensuring $C^2$ slope continuity on specular glitter paths.
2. **`swellHeight(st)` (`gpu8.wgsl:606–647`):** Combines 2 scrolled material-noise swells + camera/body wake + 4 capillary-gravity wave trains (`east`, `west`, `north`, `crosswind`) modulated by `lee` + `shelfBands` (`y ∈ [-2, 9.36]`) + plunge-pool radial waves & `plungeState` (`y < -19.35`) + short plunge advection (`d < 2.32 m`).
3. **`gravityHeight(st)` (`gpu8.wgsl:648`):** `swellHeight(st) + ringWaves(st).z`.
4. **`capillaries(st, reach, cone, tangent, t)` (`gpu8.wgsl:656–697`):** Evaluates **14 directional capillary-gravity modes** with physical dispersion:
   $$k_i = 39.07 \cdot 2^{0.204\,i}\;\text{m}^{-1} \quad (\lambda \in [2.56, 16.1]\;\text{cm}), \qquad \omega_i = \sqrt{9.81\,k_i + 7.25\times 10^{-5}\,k_i^3}$$
   ($\sigma/\rho = 0.0725/1000 = 7.25\times 10^{-5}\;\text{m}^3/\text{s}^2$!). Parasitic ripples amplify on steep faces of `shelfBands` (`wavefront.x + wavefront.y`), advected by wave orbital excursion (`orbit = dot(wavefront.zw, (1/11.76, 1/15.91))`), plus a 2-harmonic reflected rock wake (`k = (26.11, 55.12)` around `(0.421, 2.723)`).

#### Key Insight: Camera vs. Sun Differential Filtering
- **Camera (`waterNormal`, `gpu8.wgsl:698–714`):** Computes an **anisotropic grazing pixel footprint**: `cone = t * 1.155 / g.res.y`, `tangent = t / max(0.114*t, |g.eye.y|)`. Each capillary mode is attenuated by `width = k * cone * (1 + 0.47 * tangent * |kdir · reach|)` (`ramp(5.43, 1.19, width)`), keeping cross-stream glitter sharp while eliminating radial grazing aliasing!
- **Sun (`deposit`, `gpu8.wgsl:771–808`):** Passes an **isotropic sun-grid footprint** (`cone = spacing = 0.5 / rate`, `tangent = 0`, `t = 0`), because solar refraction depends on the wave's physical slope relative to the solar disk, *not* the camera's grazing angle!

#### Depth-Sliced Integer-Conserving Photon Splatting (`deposit` & `exposeLayer`, `gpu8.wgsl:769–834`)
1. **World-snapped, refracted-sheared cascades (`gpu8.wgsl:186–200`):** Two `384 × 384 × 16`-slice cascades (`beamDepth = 0.21875 m` → `16 × 0.21875 = 3.50 m` depth):
   - Inner cascade (`id.z == 0`): `96 samples/m` (`4.0 × 4.0 m`, `1.04 cm` cell).
   - Outer cascade (`id.z == 1`): `40 samples/m` (`9.6 × 9.6 m`, `2.50 cm` cell).
   - Both snap their corner to `round((g.eye.xz - 1.42·beamDrift()) * rate) - 192` so rays stay world-locked as the camera moves, and **shear horizontally along flat-water refraction** `beamDrift() = flat.xz / max(-flat.y, 0.25)` (`η = 1/1.333 = 0.75019`) so each vertical column only tracks wave *deviations*!
2. **Exact energy-conserving integer splat (`deposit`, `gpu8.wgsl:771–808`):** Dispatches `96×96×2` workgroups of `8×8` = **`768 × 768` rays per cascade** (4 rays per cell!). For each ray:
   - Intercepted horizontal solar flux: $\text{flux} = \operatorname{clamp}\big(\frac{\mathbf{L}\cdot \mathbf{n}}{L_y}, 0, 2\big)$ (unnormalized $\mathbf{n} = (\nabla_x, 1, \nabla_z)$ gives exact projected area ratio!).
   - Refracted ray via Snell (`η = 0.75019`): $\mathbf{d}_{\text{drift}} = \mathbf{l}_{xz} / \max(-l_y, 0.25)$.
   - Quantizes `total = round(1024 * flux)` and marches across all **16 depth slices** (`step = (drift - beamDrift()) * rate * beamDepth`), splitting `total` across the 4 bilinear neighbors using **exact remainder subtraction** (`up = total - down`, `up - left`, `down - bottom`) so **zero photon quanta are ever lost or created across cell edges**, and folds naturally sum multiple intersecting paths onto one receiver!
3. **Depth-broadened separable 3×3 moment filter (`exposeLayer`, `gpu8.wgsl:817–834`):** Reads 4 consecutive depth slices as `vec4f`, applies a separable `[amount, 1-2·amount, amount]` kernel whose width grows quadratically with depth to model solar disk + unresolved capillary spreading:
   $$\text{amount}(h) = \min\!\left(0.319,\; 0.089 + c_{\text{cascade}} \cdot h^2\right), \quad c_{\text{inner}} = 0.023,\; c_{\text{outer}} = 0.0084$$
   Divides by `quanta * 4 = 4096` (4 rays/cell) and stores into the right `768×1536` half of `T18` (`focusMap`).

#### Analytical Refracted-Ray Jacobian (`focus`, `gpu8.wgsl:835–869`)
For receivers beyond the `3.50 m` photon box (or vertical underwater rock walls), `focus` populates the left `256×1408` strip of `T18`:
- `tileId.y < 144` (`256×1152`): broad `32 samples/m` (`8 × 36 m`, offset `(-4, -25)`).
- `tileId.y ∈ [144, 176)` (`256×256`): camera-snapped fine `64 samples/m` (`4 × 4 m`).
- **Shared-memory halo (`pool: array<f32, 240>` = `20×12` for each `16×8` tile, `gpu8.wgsl:835–868`):** Evaluates `surfaceHeight` once per sample with a 2-cell border so central differences of `refractedSlope` ($u = \partial\mathbf{d}/\partial x$, $v = \partial\mathbf{d}/\partial z$) have zero tile-edge seams, and packs `(d_x, d_z, tr(J), det(J))` where:
  $$\det(I + h J) = 1 + h\,\operatorname{tr}(J) + h^2 \det(J), \qquad I_{\text{broad}} = \frac{1}{\sqrt{\det(I+hJ)^2 + 0.013 + 0.0096\,h^2}}$$
  (`incident`, `gpu8.wgsl:235–255`). At runtime, `beamFocus` (`gpu8.wgsl:221–234`) blends inner cascade → outer cascade → analytic `I_broad` smoothly over depth `h/beamDepth ∈ [15, 17]`.

---

### 2.3 Modules M9 & M10 — Waves, Rim Tension, Two-Age Foam & Shelf Propagation ([`gpu9.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu9.wgsl), 1,132 lines; [`gpu10.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu10.wgsl), 54 lines)

`M9` hosts **six specialized compute stages** covering plunge waves, feeder whitecaps, two-age foam advection (plunge + riffles), splash-fan launching, and Lagrangian rim surface tension; `M10` runs the two-band shelf wave propagator.

#### 1. `M9.surge` — Plunge-Pool Forced Wave PDE (`gpu9.wgsl:563–625`, `256×256`, `40/m`, `120 Hz`)
- Solves a damped, symplectic-Euler 2D wave equation (`dt = 1/120 s`, `c = 1.13 m/s`, `CFL = 0.377`):
  - **Solid-wall Neumann BC (`difference`, `gpu9.wgsl:563–566`):** `return (q.r - h) * q.a;` — dry cells (`q.a = 0`) contribute zero flux, reflecting waves cleanly off boulders/banks.
  - **Plunge core depression vs. return rim (`r < 1.46 m`, `gpu9.wgsl:596–614`):** Reads `impactFlux(st)` (`core = 1 - exp(-1.773·impact.x)`) and upstream `behind = impactFlux(st - 0.34·axis)` (`returning = 1 - exp(-2.41·behind.x)`). Incoming jets **depress** the surface (`-0.173·core`) while displaced water **rises** outside them (`+0.098·rim`), driving pressure forcing `184 · current · (rise·aerated - h)`.
  - **Update & sponge (`gpu9.wgsl:616–624`):** `accel = (1.13·40)²·lap + pressure`, `v = (q.y + dt·accel)/(1 + damping·dt)`, `h = (q.x + dt·v + 0.036·lap)·(1 - 0.14·sponge)` with a 34-cell perimeter absorbing sponge (`damping += 42·sponge`), plus breaking-crest entrainment (`v ∈ [0.39, 1.48]`, `h ∈ [0.012, 0.121]`).

#### 2. `M9.whitecaps` — Feeder Short Waves & `120 Hz` Lip Wave History (`gpu9.wgsl:632–691`, `256×256`, `120 Hz`)
- **Columns `x ∈ [0, 192)` (`64/m`):** Semi-Lagrangian wave PDE riding on top of `M7`'s `6.25 cm` feeder flow (`c = 0.66 m/s`, `CFL = 0.35`, `accel = (64·0.66)²·lap + 317·(pressure - h)`). Samples `±5.5 cm` along and across the flow axis to measure hydraulic jump (`jump`), lateral shear (`shear`), and bed slope (`1.99·|up.x - down.x|`), feeding two-tier whitecap air (`decay = 5.73/s`) → surface foam (`decay = 1.17/s`).
- **Columns `x ∈ [192, 256)` (`gpu9.wgsl:634–644`):** Shifts row `y - 1 → y` every `1/120 s` (`256` rows = **`2.13 s`**), sampling row `0` along the exact waterfall lip (`g.brink.y - 0.018`). `launch()` reads this strip to inject live feeder wave crests and vertical velocities directly into falling waterfall parcels!

#### 3. `M9.carryFoam` & `M9.riffles` — Monotone Cubic Advection & Two-Age Foam (`gpu9.wgsl:695–805, 1063–1132`, `60 Hz`)
- **Shape-preserving cubic Hermite `backtrace` (`gpu9.wgsl:695–714`):** Uses 4×4 Catmull–Rom/Hermite slopes clamped strictly to `[min(b, c), max(b, c)]`, cutting numerical diffusion of thin foam filaments while guaranteeing positivity at sharp bank edges.
- **Staggered Lagrangian film departure (`origins`/`departure`, `gpu9.wgsl:725–753`):** Traces two world-meter offset channels `(a, b)` along the exact midpoint RK2 foam path, resetting `a` at `tick == 0` and `b` at `tick == 12` (period `24` ticks = `0.40 s`) so surface foam textures advect along curved eddies without shearing to infinity or losing half-float precision!
- **One-sided bank reflection (`gpu9.wgsl:780–784`):** Computes inward shore gradient `n` across `±3` cells and cancels *only* the incoming velocity component (`u -= n·min(0, dot(u, n)) / (0.053 + |n|²)`), letting currents shear smoothly parallel to rock banks.
- **Two-age foam kinetics (`cover` vs. `young`, `gpu9.wgsl:785–803`):**
  - Tracks **total fractional cover `foam.x`** and **fresh white bubbles `foam.y`** separately!
  - Old-film fraction $\text{old} = \operatorname{sat}(1 - \text{young}/\max(0.001, \text{cover}))$ suffers accelerated drainage and **vorticity-shear tearing**:
    $$\text{decay} = 0.176 + 0.267\,\text{desc.r} + 0.058\min(4, |\text{twist}|) + \text{old}^2\big(0.461 + 0.166\min(3, |\text{twist}|)\big)$$
  - Convergence packs foam into bright streaks (`strain = 0.93·clamp(compress, -4.74, 5.34)`), while `young` drains rapidly (`decay = 2.19/s` in `carryFoam`, `1.75/s` in `riffles`), ensuring rafts stay bright only where replenished by breakers or rising plunge air!
- `M9.riffles` (`480×224`, `40/m`, transposed `z` along `x`) applies the same two-age advection on the 12 m boulder-step reach, coupling Froude rollers (`Fr ∈ [0.62, 1.56]`), hydraulic jumps (`dot(slope, flow.yz)`), and shallow-water bank deflection (`depth < 0.21 m`).

#### 4. `M9.rebound` & `M9.capillarity` — Reservoir Splash Fans & 64-Step Surface-Tension Rim Solver (`gpu9.wgsl:810–1056`, `1×/frame`)
- **`M9.rebound` (`128` fans):** Each fan runs on an independent deterministic `splashClock` (`period ∈ [0.58, 1.297] s`). On each new cycle, **7-tap weighted reservoir sampling** over `impactFlux` selects a launch site proportional to incident water volume, computing head velocity $v_{\text{head}} = \sqrt{2g(h_{\text{lip}} - \eta_{\text{wave}})}$ (`19.62 = 2g`) plus outward splash drift and upward rebound.
- **`M9.capillarity` (`128` workgroups × `256` material samples → `512×384` `T35`):** One workgroup integrates **one free splash rim from launch to its exact present age** (making every fan 100% deterministic across camera cuts and variable frame rates!):
  1. Smooths launch impulse over 7 binomial passes (material interval `<` sheet thickness), detects up to **`32` local corrugation maxima (`sites`)** via quadratic sub-sample peak fitting (`at = j + 0.5(c-a)/(2b-a-c)`).
  2. Runs **64 Lagrangian substeps** (`t = min(0.188, clock.y)`, `material = 0.254/255 m`, `σ = 0.072 N/m`, `ρ = 998 kg/m³`) updating cylindrical thread radius by volume conservation $r = r_0\sqrt{\Delta s_0 / \Delta s}$, capillary instability time $\tau_{\text{cap}} = \sqrt{\rho r^3 / \sigma}$, and exact liquid-cylinder curvature force per unit mass:
     $$\mathbf{a}_{\text{tension}} = \frac{\sigma}{\rho\, r\, \Delta s}\left(\frac{\mathbf{p}_{i-1}-\mathbf{p}_i}{\|\Delta\mathbf{p}_L\|} + \frac{\mathbf{p}_{i+1}-\mathbf{p}_i}{\|\Delta\mathbf{p}_R\|}\right)$$
  3. **Volume-conserving neck-pinch droplet transfer (`gpu9.wgsl:1013–1048`):** Partitions initial mass $V/\pi = \Delta s_0 r_0^2$ across overlapping `shareRim` windows around the `nSites` peaks, caps surviving thread volume (`1.37·used`), and converts all excluded neck liquid into a spherical drop of exact radius $r_{\text{drop}} = (0.75\cdot\text{loss})^{1/3}$ along with its neck axis and full-mass oscillation clock! Stores absolute `(p, power)` / `(v, thickness)` and free-flight deviations `(Δp, coherence)` / `(Δv, unstable)` into `T35` (at `rimRow = 1296` in `T17`).

#### 5. `M10.propagate` — Conservative Two-Band Shelf Wave Solver ([`gpu10.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu10.wgsl), `288×576`, `60 Hz`)
- Runs **`1,441` steps at startup** (`24.0 s`) to build a steady-state wave train across the `6 × 12 m` rock shelf (`48/m`), then `2–4` steps/frame (`dt = 1/60 s`).
- Stores **two independent frequency bands** simultaneously in `rgba16float`: `(h_low, h_high, v_low, v_high)` (staggered symplectic leapfrog).
- **Exact flux conservation across depth steps & solid cells (`gpu10.wgsl:37–40`):** Precomputed `ShelfCell` (`B13`, `7.59 MiB`) stores shared `east` and `north` face conductances (`vec2f` for the two bands):
  $$\mathcal{L}_i = (\mathbf{h}_{i+e}-\mathbf{h}_i)\mathbf{c}_i^E + (\mathbf{h}_{i-e}-\mathbf{h}_i)\mathbf{c}_{i-e}^E + (\mathbf{h}_{i+n}-\mathbf{h}_i)\mathbf{c}_i^N + (\mathbf{h}_{i-n}-\mathbf{h}_i)\mathbf{c}_{i-n}^N$$
  Because opposing cells multiply the exact same face coefficient, flux is strictly conservative even at abrupt bathymetric cliffs, and zero on solid faces.
- **Exact integer clock in dry corner `j == 0` (`gpu10.wgsl:23–29`):** Packs `(step % 60, epoch % 256)` into texel `(0, 0)` so the 3-harmonic carrier forcing (`479/648`, `514/697`, `445/612` cycles per `256 s` epoch) is bit-identical regardless of render framerate!

---

### 2.4 Modules M11–M13 — Air Entrainment, Plunge Pressure Projection & Bubble Bins ([`gpu11.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu11.wgsl), [`gpu12.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu12.wgsl), [`gpu13.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu13.wgsl))

#### 1. `M11.entrain` — 3D Plunge Volume & 496,800 Resolved Bubbles/Caps (`gpu11.wgsl:762–1038`, `60 Hz`)
Domain: `64 × 40 × 60` voxels (`6.25 cm` pitch, `basinOrigin = (-3.75, -2.5, -25.0) m`, `basinSize = (4.0, 2.5, 3.75) m`, `gpu11.wgsl:793–794`). Dispatches `16×10×15 = 153,600` threads that step **both** the Eulerian 3D mixture field and all **496,800 `Bubble` structs** (`B14`, `30.32 MiB`) via strided loops (`gpu11.wgsl:991–995`):

- **Three-tier Lagrangian bubble population (`largeBubbles = 36,000`, `primaryBubbles = 144,000`, `count = 460,800` + `36,000` surface caps):**
  1. `slot ∈ [0, 36k)`: Large persistent inclusions (`life = 8.0 s`, `r = 0.87..13.1 mm`), each paired with a surface cap at `slot + 460,800` (`followCap`).
  2. `slot ∈ [36k, 144k)`: Primary medium inclusions (`life = 0.413..2.123 s`, `r = 0.55..3.13 mm`), seeded from waterfall `launch(x, time - flightTime)` scaled by $\sqrt{\text{rate}/0.331}$.
  3. `slot ∈ [144k, 460.8k)`: Short-lived shear-layer micro-bubbles (`life = 0.218..1.115 s`, `r = 0.36..1.89 mm`), spawned by `captureAir` (`gpu11.wgsl:809–837`) via 5-tap reservoir sampling over `impactFlux` weighted by `flux.x + 2.38·flux.w`.
- **Closed-form damped capillary spheroid oscillator (`evolveShape`, `gpu11.wgsl:843–870`):** Small bubbles oscillate far faster than `60 Hz`, so `M11` integrates the analytical damped harmonic solution in closed form!
  $$\text{We} = \frac{2\rho r \|\mathbf{u}_{\text{slip}}\|^2}{\sigma}, \qquad \text{Bo} = \frac{4\rho g r^2}{\sigma}, \qquad \text{forcing} = \frac{0.517(0.79\,\text{We} + 0.189\,\text{Bo})}{(0.79\,\text{We} + 0.189\,\text{Bo}) + 4.14}$$
  $$\omega_0^2 = \frac{12\sigma}{\rho r^3}, \qquad \gamma = 0.242\omega_0 + 4.8, \qquad \omega = \sqrt{\max(0.01, \omega_0^2 - \gamma^2)}$$
  Encodes `(1 - polar/equatorial)` along the smoothed symmetry axis in `b.strain.xyz` (clamped `≤ 0.605`, so aspect ratio `≥ 0.395`).
- **Hydrostatic Boyle expansion & Weber shear fragmentation (`gpu11.wgsl:943–952`):**
  $$r_{\text{new}} = r \cdot \exp(-1.03\,\Delta t \cdot \text{fragment}) \cdot \left(\frac{101325 - 9790\min(0, y_{\text{old}})}{101325 - 9790\min(0, y_{\text{new}})}\right)^{1/3}$$
  where `fragment = ramp(5.8, 28.6, We) * ramp(0.0022, 0.008, r)`. Rising bubbles also check oblate vertical extent against `surfaceHeight(p.xz)` (`touchesSurface`, `gpu11.wgsl:873–880`) and spawn drifting, draining **surface caps** (`followCap`, `gpu11.wgsl:958–988`) that burst under shear and drainage!
- **Eulerian 3D mixture transport (`gpu11.wgsl:996–1037`):** Midpoint RK2 semi-Lagrangian advection (`origin = p - dt·flowAt(p - 0.5·dt·q)`), separate gas buoyant slip `slip.y = 0.235 + 0.142·gas`, curl-noise shear turbulence (`(curl + 0.57·swirl)(0.012 + 1.09√gas)`), vertical buoyancy `u.y += dt · 7.9 · gas`, and top-layer (`y > -0.17 m`) momentum/air injection from `impactFlux` + surface gas escape (`1 - 0.36·ramp(-0.143, 0, y)·ramp(-0.13, 0.18, u.y)`).

#### 2. `M12` — Plunge Pressure Projection ([`gpu12.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu12.wgsl), 54 lines, `64×40×60`, `60 Hz`)
Enforces $\nabla\cdot\mathbf{u} = 0$ on `M11`'s predicted velocity field using a clean MAC-style forward-gradient / backward-divergence pairing (`gpu12.wgsl:1–54`):
1. **`divergence` (`gpu12.wgsl:19–26`):** Masks outgoing face fluxes by neighbor `open(p+e)` and incoming faces by `open(p)` (`d = dot(flux - incoming, 1)`), and **warm-starts** pressure from the previous step decayed by `0.973` (`cell(p).x * 0.973`) so 5 sweeps suffice!
2. **`relax` ×5 sweeps (`gpu12.wgsl:28–41`):** Solid neighbors mirror center pressure (`neighbour = mix(center, q.x, q.z)`, exact homogeneous Neumann BC $\partial p/\partial n = 0$); weighted Jacobi ($\omega = 0.826$):
   $$p^{k+1} = \operatorname{mix}\!\left(p^k,\; \frac{\sum_{6\text{ nbr}} p_{\text{nbr}}^k - d}{6},\; 0.826\right)$$
   At the top layer (`id.y + 1 == 40`), pressure is pinned to **`0`** (atmospheric Dirichlet BC allowing free vertical inflow/outflow of the waterfall jet!).
3. **`project` (`gpu12.wgsl:44–54`):** Subtracts forward pressure gradient $\mathbf{u} \leftarrow (\mathbf{u}^* - (p_{i+1}-p_i, p_{j+1}-p_j, p_{k+1}-p_k)) \cdot (\text{open}_i \cdot \text{open}_{\text{nbr}})$, preserving air fraction `q.w`.

#### 3. `M13` — Conditional 4,096-Bin Logarithmic Bubble Sort ([`gpu13.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu13.wgsl), 167 lines)
Runs **only when underwater near bubbles (`2/97` frames in `flight.json`)**, sorting `460,800` submerged bubbles back-to-front in 3 compute passes (`B15` `3.53 MiB`, `B16` `1.76 MiB`):
1. **`binGas` (`3,600 × 128` threads, `gpu13.wgsl:114–131`):** Frustum-culls (`dist ≤ 8.2 m`, `clip.w > 0`, `|clip.xy| ≤ clip.w + max(0.10, 0.10·clip.w)` for bokeh/shutter) and maps perspective distance into **`4,096` logarithmic bins** (finer than a resolved bubble radius near the lens!):
   $$k = \left\lfloor \operatorname{clamp}\!\left(4095 - 694\log_2\!\left(1 + \frac{\text{dist}}{0.14}\right),\; 0,\; 4095\right)\right\rfloor$$
   Records `rank = atomicAdd(&bins.offsets[k], 1)` and `bins.keys[slot] = (k, rank)`.
2. **`scanGas` (`1 × 256` threads, `gpu13.wgsl:136–157`):** Each lane owns 16 consecutive bins (`256 × 16 = 4,096`), computes its local 16-bin prefix in registers, runs an 8-step workgroup Hillis–Steele prefix sum over `prefix[256]`, writes global bin base offsets back, and lane `255` writes the GPU indirect draw args `instances.command = vec4u(6u, prefix[255], 0u, 0u)`.
3. **`scatterGas` (`3,600 × 128` threads, `gpu13.wgsl:160–167`):** Writes `instances.indices[offsets[k] + rank] = slot`.

---

### 2.5 Module M14 — Waterfall Sheet, Plume & Impact Transfer ([`gpu14.wgsl`](file:///Users/nicholasbardy/git/loft/out/studies/ravine-20261228/wgsl/gpu14.wgsl), 868 lines, `1×/frame`)

`M14` is the **physical bridge** connecting `M7`'s upstream creek to `M9`/`M11`'s plunge pool and populating `T42` (`deepShadow`, `128×272×128` `rgba8unorm`, `17.00 MiB`) for volumetric light transmission.

#### Ballistic Volume-Conserving Sheet Folding (`foldSheet` & `attached`, `gpu14.wgsl:556–603`)
Both `M14.deposit` and the visible waterfall mesh (`M22`) call `launch(x, g.eye.w - age)` and `foldSheet(...)`:
- **Birth-time sampling (`launch`, `gpu8:346–374`):** Reads `M7`'s `240 Hz` lip state & pre-filter gauge plus `M9.whitecaps`'s `120 Hz` lip crest ring at the parcel's exact birth time `born = g.eye.w - age`, locking each parcel's launch momentum and air fraction for its entire ballistic flight.
- **Volume-conserving sheet thinning (`gpu14.wgsl:572–593`):** Vertical speed accelerates as $v(t) = \sqrt{v_z^2 + (0.21 + 9.81 t)^2}$; by continuity, sheet thickness thins dynamically as $h(t) = \text{rate} / v(t)$, scaled by packed `depth = sq(frame.w)` along surface normal `n`, plus turbulent eddies sampled at `-born` so folds travel cleanly with the falling water.

#### The Five `M14` Compute Passes
1. **`deposit` (`1,802 × 128` = `230,577` parcels, `gpu14.wgsl:677–733`):** Performs **two coupled atomic splats** per parcel in one pass:
   - **Plunge-surface crossing integral (`intercept`, `gpu14.wgsl:678–696`):** For `age ≥ 0.8 s` within `|p.y - surface.x| < band` (`band = 0.156 m`), projects the parcel onto the exact crossing point `contact = p.xz + drift·h/speed` on the `64×64` (`25/m`) impact grid around `g.impact`, weights by a **unit-area vertical tent kernel** $(1 - |h|/\text{band})/\text{band}$ multiplied by relative closing speed $\max(0, \text{speed} + v_{\text{surf},y})$, and accumulates fixed-point (`precisionQ = 2²⁴ = 16,777,216`) `(volume, drift_x, drift_z, bubbles)` into `B19` (`impulse`).
   - **Oblique-sheared jet density (`gpu14.wgsl:715–732`):** Maps `jet.p` via `opacityCoords` into `opacitySize = 64×192×48` (sheared along the canyon's oblique sky opening `st = q.xy - (0.269, 1.39)·q.z`, `z' = q.z + 0.36·q.y` so the curved waterfall fits snugly in 48 slices!), trilinearly splatting `volume · churn · (16384 / 6.1e-5)` into `B18` (`density`).
2. **`spread` (`8×8` WGs → `64×64`, `gpu14.wgsl:739–757`):** Convolves `B19` (`landing`) with a **`9×9` Gaussian** ($\sigma = 1.5$ cells = **`6 cm` entry mixing length**), converting fixed-point totals into physical fluxes per unit pool area (`25² / (2²⁴·norm)`): downward liquid flux (`m/s`), horizontal momentum flux (`m²/s²`), and entrained air flux (`m/s`), stored into `T41` → `T17` (`impactFlux`).
3. **`transmit` (`8×48` WGs of `8×4×8`, `gpu14.wgsl:762–794`):** Splits each 48-slice column across 8 Z-lanes (6 slices/lane), sums each section into `sections[256]` workgroup memory, and computes **both forward and reverse Beer–Lambert transmission in a single memory read**:
   $$\text{light} = e^{-1.56\,\tau_{\text{near}}}, \qquad \text{reverse} = e^{-1.46\,\tau_{\text{far}}}, \qquad \text{cap} = 1 - e^{-0.47\,\tau_{\text{total}}}$$
   Stores `vec4f(light, sqrt(rho), reverse, cap)` into `T42[0..64, 0..192, 0..48]`.
4. **`loft` (`4×5×127` WGs of `8×8`, `gpu14.wgsl:800–827`):** Samples `127` rebounding splash fans (`32×40` material grid per fan) via `ejection()`, clips against `plungeState`, and trilinearly splats liquid volume (`8 mL` = `4096` fixed-point units in `2 cm` voxels) into `splashSize = 192×64×128` (reusing `B18`, sheared along `(0.13, 0.28)·y` toward the cliff-front sky opening!).
5. **`overhead` (`24×16` WGs of `8×8×4`, `gpu14.wgsl:834–868`):** Splits each 64-voxel vertical splash column across 4 Z-lanes (16 voxels/lane), applies a **5-tap transverse blur** (`4·center + 4·nbrs`, matching the breaking-finger radius), prefix-sums optical depth in `sections[256]`, and writes transposed `(transmission = e^{-2.51·above}, sqrt(3.49·rho_in), sqrt(3.49·rho_blur), spray = 1 - e^{-1.48·sky})` into `T42[64..128, 0..192, 0..128]`.

---

## Level 3 — What Ravine Does Exceptionally Well & Key Lessons for Loft

1. **Zero-Drift Single Source of Truth Across Physics & Optics (`M7 → M14 → M9/M11 → M8`):**
   - One upstream FVM pulse (`M7`) creates a lip crest (`M9.whitecaps`) → modulates parcel launch (`M14.deposit`) → shifts `impactFlux` (`M14.spread`) → depresses the plunge surface (`M9.surge`), launches splash fans (`M9.rebound`/`capillarity`), injects 3D bubbles (`M11.entrain`), feeds two-age foam (`M9.carryFoam`), and bends refracted sunbeams (`M8.deposit`). Every visual cue moves in lockstep because they share the same physical state buffers (`T17`, `T18`, `T42`).
2. **Pre-Filter Flux Gauges & Under-Rock Wet Extrapolation (`M7.pack`):**
   - Separating `wetState` (extrapolating wet surface levels under dry boulders), `shoreState` (borrowing nearby wet-cell height for rock wetting fronts), and the **pre-filter lip discharge gauge** (`q = h·v` computed *before* cross-lip interpolation) eliminates three classic real-time water artifacts: dry-rock elevation bleeding into water, bright dry collars on wet banks, and phantom discharge on dry ledges.
3. **Differential Surface Filtering Between Camera & Sun (`M8`):**
   - Sharing one composite height field (`swellHeight + shelfBands + ringWaves + 14-mode capillaries`) while applying **anisotropic grazing cone filtering** for camera normals and **isotropic cell-width filtering** + **integer-conserved depth-sliced photon splats** (`quanta = 1024`, exact remainder conservation) + **analytic Jacobian fallback** (`1 + h tr(J) + h² det(J)`) produces crisp, shimmering, fold-accurate caustics with zero energy loss and zero camera-move crawl.
4. **Two-Age Foam & Staggered Lagrangian Departure (`M9.carryFoam`, `M9.riffles`):**
   - Separating fast-draining white bubbles (`young`) from shear-tearing old rafts (`cover`) and advecting surface detail via two staggered 24-tick meter-offset channels (`origins`/`departure`) with monotone cubic Hermite `backtrace` solves both foam persistence and texture-shearing blur in eddies.
5. **Exact Closed-Form Micro-Physics & Deterministic Launch-to-Age Integration (`M9.capillarity`, `M11.evolveShape`):**
   - Where explicit stepping would explode or drift with frame rate, Ravine switches to exact analytical or launch-to-age formulations: closed-form damped capillary oscillations for rising bubbles (`ω² = 12σ/(ρr³)`), 64-step launch-to-age rim surface tension with exact volume-conserving bead transfer ($r = (0.75\cdot\text{loss})^{1/3}$), and an integer solver clock stored in a dry atlas corner (`M10.propagate`).
6. **Pragmatic Budget Discipline Worth Emulating in Loft `stdlib/`:**
   - **Keep:** `4 : 2 : 1` multi-rate substepping, warm-started 5-sweep Jacobi projection (`0.973` decay, `ω = 0.826`), conditional compute sorting (`M13` ran on only `2/97` frames!), buffer reuse (`B18` shared between jet and splash), and shared-memory multi-section column scans (`M14.transmit`/`overhead`) that compute forward+reverse transmittance in one global read.
   - **Scale down for Loft:** Start Loft's creek/waterfall studies on compact `128×256` (`1 MiB`) flat-XZ test reaches and `1–2` atlas textures rather than Ravine's `57 MiB` monolithic `T17` + `30.3 MiB` `496.8k`-bubble array, and note that square-grid FVM stencils (`M7`) require metric/Jacobian awareness before applying to sheared curvilinear charts like North Shore's curved bed.
