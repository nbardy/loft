[Ravine guide](README.md) · [Local reader](../../out/studies/ravine-20261228/index.html) · [Command trace](../../out/studies/ravine-20261228/flight.json) · [Module manifest](../../out/studies/ravine-20261228/modules.tsv)

# What ran, in what order, and at what scale

## 1. The division of work

The scene spends on shape, light, fluid memory and image reconstruction in different ways. It can afford a large precomputed field for how light filters through the canopy because much of the enclosure stays fixed. It still draws the moving forest into shadows. It solves the river on grids suited to different lengths and speeds, then adds much smaller refractive disturbances. It reserves separate optical work for a ray through water, a falling sheet and a spray particle. The final image has to bring these representations together.

```text
Initial work               Persistent or repeated work                   Image formation
material pages, volumes ─┬─ surface samples ──────────────────────────┐
static enclosure ────────┼─ directional field + current shadows ─────┤
                         └─ wind → moving plant vertices ────────────┤
stream warm-up ──────────── discharge → waves → air, foam, spray ───┤
ring response ───────────── impacts → wave slope → focused sun ──────┤
                                                                    ▼
     reflected views + opaque scene + water interfaces → volumes and water paths
                         → spray and mist → meter → temporal resolve → port and lens
```

This is a dependency overview. The recorded order below also includes work carried across frames.

### 1.1 Evidence and counting rules

The study used the [public build](https://ravine.diffusion-0070.chatgpt.site/) in an isolated local Chrome 159 session on Apple Metal 3 at 960 × 540. The harness drove the exported frame function after startup. The run used a shared GPU allocation. Use these data for code structure, work counts and images. They do not measure uncontended performance.

The WebGPU calls exposed **27 assembled shader modules, 844,872 UTF-8 bytes in total**, including duplicated common helpers, plus 70 pipeline descriptors, 68 texture descriptors and 131 buffer descriptors. Two additional reader entries hold [M27 browser loop](../../out/studies/ravine-20261228/index.html#27-1) and [M28 WebAssembly bindings](../../out/studies/ravine-20261228/index.html#28-1). The captured binary did not supply the original Rust files. Module and pipeline numbers in this guide are zero-based capture indices. Module descriptions are study labels.

Frame 0 combines initialization and a rendered view. It contains 11 queue submissions, 89 passes, 1,590 compute dispatches and 15,558 draw commands. The other 97 records each have one submission, with 31–35 passes, 54–95 dispatches and 247–1,077 draws. The full log contains 9,133 dispatches, 74,804 indexed draws, 1,585 direct non-indexed draws and two indirect draws. No errors were recorded by the harness. A draw can generate zero visible pixels. A called pipeline does not prove that every function or conditional branch in its module ran.

### 1.2 Five live views

| Reference | Passes | Draws | Dispatches | A detail worth finding |
|---|---:|---:|---:|---|
| [Approach](figures/approach.webp) | 32 | 800 | 75 | An arch and moss lip partly hide the beach. |
| [Underwater](figures/bank.webp) | 32 | 663 | 75 | The water ceiling stays distinct from distant blue-green plants. |
| [Reeds](figures/pool.webp) | 32 | 554 | 92 | Thin ribbons cross broad soft blades. |
| [Canopy](figures/swim.webp) | 33 | 476 | 92 | Large dark branches bridge holes in the sky. |
| [Look up](figures/rise.webp) | 33 | 247 | 90 | Backlight reveals the internal structure of a close leaf. |

### 1.3 What the visible shapes cost in submitted geometry

Frame 3 is an example with 800 draws and 75 dispatches. The following counts sum `indexCount × instanceCount` for indexed calls. They are useful evidence about the amount of explicit geometry. Reuse of indices, depth testing, clipping, culling and overlapping views keep them from being a count of unique triangles or visible leaves.

| Work in frame 3 | Pipeline | Draws | Index references requested |
|---|---|---:|---:|
| Terrain | P44 | 104 | 49,468,587 |
| Botany | P48 | 93 | 80,521,515 |
| Moss | P49 | 175 | 4,178,862 |
| Shadow solids | P42 | 12 | 43,120,308 |
| Shadow leaves | P43 | 7 | 107,503,344 |
| Mirror terrain | P47 | 210 | 11,674,605 |
| Mirror botany | P51 | 173 | 11,607,420 |

The first three alone request 134,168,964 indices. In frame 97 they request 8,770,245, 7,936,257 and 147,924 respectively. The same two shadow pipelines still request 43,120,308 and 107,503,344. A frame with simpler visible geometry can retain substantial off-camera work. The trace cannot separate the contributions of host culling, level selection or hand-authored batches.

## 2. Reconstruct the schedule

### 2.1 Startup

1. P1 fills the fifteen base pages. P2 builds gradients. Ten P3 → P2 pairs filter those pages and reconstruct gradients. P4 builds turbulence, P5 fills carbonate, P6 reduces it seven times.
2. P20 advances the shelf 1,440 times consecutively. P38 and P39 prepare the impulse response. P0 updates wind. P11 initializes the stream and P12 advances 76 times before P13 packs the first state. The first ordinary water work includes one more P20.
3. Shadow draws precede P7, three P8, P9, three P8 and P10. This lights the canopy volume, constructs coarser levels twice and gathers the directional field. No P7–P10 commands occur in the remaining 97 records. Reflected views include many setup draws.
4. The first record reaches the same final optical and camera stages seen in subsequent views. Treating the whole startup record as a steady frame would misrepresent the renderer.

### 2.2 A later frame in exact submission order

Frame 2 illustrates a repeated sequence. Numbers here denote pipeline IDs. Parentheses group a repeated subsequence. This list omits bind-group changes, copies and pass boundaries.

```text
0   12×8   13   17×4   30 32 31   16×4   18×2 19×2 20×2   21 22
33 34 37 40   (23 24 25×5 26)×2   41 35 36   14 15
42×12 43×7   47×210 51×173 55 52 56
44×105 48×93 49×175 50   45 46   53×7 54 59
60 61 62 63 64   57×3   68 65 67
```

Notice the five pressure relaxations between divergence and projection, the ring work before light deposition, and the meter before temporal resolution. In frame 29 the projection group repeats four times, and the stream advances 14 times. A shader's numerical step size alone does not give the duration of a displayed frame.

### 2.3 Conditional paths and blending

* P27–29 and the P58 indirect bubble draw occur on frames 70 and 71. This is evidence for a conditional path. The actual indirect draw size is unavailable from the command arguments.
* P47 and P51 are intermittent. A missing update does not imply a missing reflection. [Mirror reprojection](optics.md) explicitly accounts for an earlier view.
* P40, P59 and P66 have additive colour and alpha blend descriptors. P56 uses source-alpha colour blending and retains destination alpha. P57–58 use source-alpha colour blending and distinct alpha rules per target. The entry name alone would hide these differences.
* P66 draws bead caps in 27 records. P69 exists but has zero commands. The [port and lens chapter](camera.md) treats the drainage equations as source evidence only.

## 3. Pipeline ledger

The next tables cover every created pipeline. Each link names a shader entry and gives its line in the assembled module. “Initial” counts commands in record 0. “Frames” counts records among 1–97 with at least one command. “Calls” gives the range in those active records only. A dash means no later command. Shadow vertex-only pipelines are renders. Indirect draws each count as one command.

### 3.1 Wind, material generation and canopy lighting

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 0 | M0 · Wind and aquatic motion | [`gusts` L79](../../out/studies/ravine-20261228/index.html#0-79) | 1 | 97 | 1 |
| 1 | M1 · Material pages | [`main` L156](../../out/studies/ravine-20261228/index.html#1-156) | 1 | 0 | — |
| 2 | M2 · Slope at each mip | [`main` L18](../../out/studies/ravine-20261228/index.html#2-18) | 11 | 0 | — |
| 3 | M3 · Filtered pages | [`main` L4](../../out/studies/ravine-20261228/index.html#3-4) | 10 | 0 | — |
| 4 | M4 · Turbulent volume | [`main` L29](../../out/studies/ravine-20261228/index.html#4-29) | 1 | 0 | — |
| 5 | M5 · Carbonate grains | [`minerals` L58](../../out/studies/ravine-20261228/index.html#5-58) | 1 | 0 | — |
| 6 | M5 · Carbonate grains | [`reduce` L87](../../out/studies/ravine-20261228/index.html#5-87) | 7 | 0 | — |
| 7 | M6 · Canopy transport | [`inject` L78](../../out/studies/ravine-20261228/index.html#6-78) | 1 | 0 | — |
| 8 | M6 · Canopy transport | [`mergeCells` L113](../../out/studies/ravine-20261228/index.html#6-113) | 6 | 0 | — |
| 9 | M6 · Canopy transport | [`returnLight` L176](../../out/studies/ravine-20261228/index.html#6-176) | 1 | 0 | — |
| 10 | M6 · Canopy transport | [`gather` L211](../../out/studies/ravine-20261228/index.html#6-211) | 1 | 0 | — |

### 3.2 Channel and wave state, focused sunlight

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 11 | M7 · Shallow water and discharge | [`initial` L69](../../out/studies/ravine-20261228/index.html#7-69) | 1 | 0 | — |
| 12 | M7 · Shallow water and discharge | [`advance` L74](../../out/studies/ravine-20261228/index.html#7-74) | 76 | 97 | 8–16 |
| 13 | M7 · Shallow water and discharge | [`pack` L192](../../out/studies/ravine-20261228/index.html#7-192) | 1 | 97 | 1 |
| 14 | M8 · Refracted sun | [`deposit` L771](../../out/studies/ravine-20261228/index.html#8-771) | 1 | 97 | 1 |
| 15 | M8 · Refracted sun | [`focus` L844](../../out/studies/ravine-20261228/index.html#8-844) | 1 | 97 | 1 |
| 16 | M9 · Waves, rim tension and foam | [`surge` L569](../../out/studies/ravine-20261228/index.html#9-569) | 2 | 97 | 4–8 |
| 17 | M9 · Waves, rim tension and foam | [`whitecaps` L632](../../out/studies/ravine-20261228/index.html#9-632) | 2 | 97 | 4–8 |
| 18 | M9 · Waves, rim tension and foam | [`carryFoam` L720](../../out/studies/ravine-20261228/index.html#9-720) | 1 | 97 | 2–4 |
| 19 | M9 · Waves, rim tension and foam | [`riffles` L1068](../../out/studies/ravine-20261228/index.html#9-1068) | 1 | 97 | 2–4 |
| 20 | M10 · Shelf propagation | [`propagate` L17](../../out/studies/ravine-20261228/index.html#10-17) | 1441 | 97 | 2–4 |
| 21 | M9 · Waves, rim tension and foam | [`rebound` L811](../../out/studies/ravine-20261228/index.html#9-811) | 1 | 97 | 1 |
| 22 | M9 · Waves, rim tension and foam | [`capillarity` L877](../../out/studies/ravine-20261228/index.html#9-877) | 1 | 97 | 1 |

### 3.3 Plunging air, spray, bubbles and rings

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 23 | M11 · Air entrainment | [`entrain` L990](../../out/studies/ravine-20261228/index.html#11-990) | 1 | 97 | 2–4 |
| 24 | M12 · Pressure projection | [`divergence` L19](../../out/studies/ravine-20261228/index.html#12-19) | 1 | 97 | 2–4 |
| 25 | M12 · Pressure projection | [`relax` L30](../../out/studies/ravine-20261228/index.html#12-30) | 5 | 97 | 10–20 |
| 26 | M12 · Pressure projection | [`project` L44](../../out/studies/ravine-20261228/index.html#12-44) | 1 | 97 | 2–4 |
| 27 | M13 · Bubble bins | [`binGas` L114](../../out/studies/ravine-20261228/index.html#13-114) | 0 | 2 | 1 |
| 28 | M13 · Bubble bins | [`scanGas` L136](../../out/studies/ravine-20261228/index.html#13-136) | 0 | 2 | 1 |
| 29 | M13 · Bubble bins | [`scatterGas` L160](../../out/studies/ravine-20261228/index.html#13-160) | 0 | 2 | 1 |
| 30 | M14 · Sheet, plume and impact | [`deposit` L698](../../out/studies/ravine-20261228/index.html#14-698) | 1 | 97 | 1 |
| 31 | M14 · Sheet, plume and impact | [`transmit` L762](../../out/studies/ravine-20261228/index.html#14-762) | 1 | 97 | 1 |
| 32 | M14 · Sheet, plume and impact | [`spread` L739](../../out/studies/ravine-20261228/index.html#14-739) | 1 | 97 | 1 |
| 33 | M14 · Sheet, plume and impact | [`loft` L800](../../out/studies/ravine-20261228/index.html#14-800) | 1 | 97 | 1 |
| 34 | M14 · Sheet, plume and impact | [`overhead` L834](../../out/studies/ravine-20261228/index.html#14-834) | 1 | 97 | 1 |
| 35 | M15 · Bubble illumination | [`interceptLight` L707](../../out/studies/ravine-20261228/index.html#15-707) | 1 | 97 | 1 |
| 36 | M15 · Bubble illumination | [`bubbleLight` L741](../../out/studies/ravine-20261228/index.html#15-741) | 1 | 97 | 1 |
| 37 | M16 · Overhang collision | [`collide` L272](../../out/studies/ravine-20261228/index.html#16-272) | 1 | 97 | 1 |
| 38 | M17 · Impulse response | [`modes` L19](../../out/studies/ravine-20261228/index.html#17-19) | 1 | 0 | — |
| 39 | M17 · Impulse response | [`integrate` L38](../../out/studies/ravine-20261228/index.html#17-38) | 1 | 0 | — |
| 40 | M18 · Impact rings | [`release` L697](../../out/studies/ravine-20261228/index.html#18-697) → [`ringWave` L732](../../out/studies/ravine-20261228/index.html#18-732) | 1 | 97 | 1 |
| 41 | M19 · Breaking spray | [`advanceSpray` L825](../../out/studies/ravine-20261228/index.html#19-825) | 1 | 97 | 1 |

### 3.4 Opaque geometry, shadows and mirrors

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 42 | M20 · Rock, vegetation and shadows | [`shadow` L970](../../out/studies/ravine-20261228/index.html#20-970) | 1931 | 97 | 12 |
| 43 | M20 · Rock, vegetation and shadows | [`shadowLeaves` L977](../../out/studies/ravine-20261228/index.html#20-977) | 1501 | 97 | 7 |
| 44 | M20 · Rock, vegetation and shadows | [`solid` L1001](../../out/studies/ravine-20261228/index.html#20-1001) → [`terrain` L2064](../../out/studies/ravine-20261228/index.html#20-2064) | 104 | 97 | 96–188 |
| 45 | M20 · Rock, vegetation and shadows | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#20-52) → [`opening` L2074](../../out/studies/ravine-20261228/index.html#20-2074) | 1 | 97 | 1 |
| 46 | M20 · Rock, vegetation and shadows | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#20-52) → [`geology` L2080](../../out/studies/ravine-20261228/index.html#20-2080) | 1 | 97 | 1 |
| 47 | M20 · Rock, vegetation and shadows | [`solid` L1001](../../out/studies/ravine-20261228/index.html#20-1001) → [`mirroredTerrain` L2033](../../out/studies/ravine-20261228/index.html#20-2033) | 7032 | 70 | 1–352 |
| 48 | M20 · Rock, vegetation and shadows | [`geometry` L1070](../../out/studies/ravine-20261228/index.html#20-1070) → [`botany` L2131](../../out/studies/ravine-20261228/index.html#20-2131) | 93 | 97 | 83–136 |
| 49 | M20 · Rock, vegetation and shadows | [`shoot` L2697](../../out/studies/ravine-20261228/index.html#20-2697) → [`moss` L2786](../../out/studies/ravine-20261228/index.html#20-2786) | 175 | 97 | 13–229 |
| 50 | M20 · Rock, vegetation and shadows | [`drift` L1031](../../out/studies/ravine-20261228/index.html#20-1031) → [`botany` L2131](../../out/studies/ravine-20261228/index.html#20-2131) | 1 | 97 | 1 |
| 51 | M20 · Rock, vegetation and shadows | [`geometry` L1070](../../out/studies/ravine-20261228/index.html#20-1070) → [`mirroredBotany` L2094](../../out/studies/ravine-20261228/index.html#20-2094) | 4624 | 69 | 2–192 |
| 52 | M20 · Rock, vegetation and shadows | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#20-52) → [`sky` L1077](../../out/studies/ravine-20261228/index.html#20-1077) | 73 | 92 | 1–2 |

### 3.5 Water geometry, mist and optical resolve

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 53 | M22 · Falling water and filaments | [`flow` L1372](../../out/studies/ravine-20261228/index.html#22-1372) → [`surface` L1750](../../out/studies/ravine-20261228/index.html#22-1750) | 7 | 71 | 2–8 |
| 54 | M22 · Falling water and filaments | [`flow` L1372](../../out/studies/ravine-20261228/index.html#22-1372) → [`curtain` L1746](../../out/studies/ravine-20261228/index.html#22-1746) | 1 | 82 | 1–2 |
| 55 | M22 · Falling water and filaments | [`flow` L1372](../../out/studies/ravine-20261228/index.html#22-1372) → [`mirroredFall` L1769](../../out/studies/ravine-20261228/index.html#22-1769) | 1 | 30 | 1–8 |
| 56 | M22 · Falling water and filaments | [`flow` L1372](../../out/studies/ravine-20261228/index.html#22-1372) → [`mirroredSpray` L1519](../../out/studies/ravine-20261228/index.html#22-1519) | 1 | 30 | 1–2 |
| 57 | M21 · Particles and bubbles | [`particle` L1385](../../out/studies/ravine-20261228/index.html#21-1385) → [`mist` L1934](../../out/studies/ravine-20261228/index.html#21-1934) | 3 | 97 | 3–5 |
| 58 | M21 · Particles and bubbles | [`sorted` L1388](../../out/studies/ravine-20261228/index.html#21-1388) → [`mist` L1934](../../out/studies/ravine-20261228/index.html#21-1934) | 0 | 2 | 1 |
| 59 | M22 · Falling water and filaments | [`flow` L1372](../../out/studies/ravine-20261228/index.html#22-1372) → [`filaments` L1508](../../out/studies/ravine-20261228/index.html#22-1508) | 1 | 32 | 1–2 |
| 60 | M23 · Water optics and volumes | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#23-52) → [`volume` L1536](../../out/studies/ravine-20261228/index.html#23-1536) | 1 | 97 | 1 |
| 61 | M23 · Water optics and volumes | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#23-52) → [`jetVolume` L1122](../../out/studies/ravine-20261228/index.html#23-1122) | 1 | 97 | 1 |
| 62 | M23 · Water optics and volumes | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#23-52) → [`continuous` L2375](../../out/studies/ravine-20261228/index.html#23-2375) | 1 | 97 | 1 |
| 63 | M23 · Water optics and volumes | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#23-52) → [`dispersed` L2442](../../out/studies/ravine-20261228/index.html#23-2442) | 1 | 97 | 1 |
| 64 | M23 · Water optics and volumes | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#23-52) → [`composite` L2533](../../out/studies/ravine-20261228/index.html#23-2533) | 1 | 97 | 1 |

### 3.6 Image history, meter and lens

| P | Module and role | Entry points | Initial | Frames | Calls |
|---:|---|---|---:|---:|---:|
| 65 | M24 · History and lens | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#24-52) → [`temporal` L954](../../out/studies/ravine-20261228/index.html#24-954) | 1 | 97 | 1 |
| 66 | M24 · History and lens | [`bead` L1103](../../out/studies/ravine-20261228/index.html#24-1103) → [`cap` L1113](../../out/studies/ravine-20261228/index.html#24-1113) | 0 | 27 | 1 |
| 67 | M24 · History and lens | [`fullscreen` L52](../../out/studies/ravine-20261228/index.html#24-52) → [`lens` L1180](../../out/studies/ravine-20261228/index.html#24-1180) | 1 | 97 | 1 |
| 68 | M25 · Exposure meter | [`meter` L10](../../out/studies/ravine-20261228/index.html#25-10) | 1 | 97 | 1 |
| 69 | M26 · Lens drainage | [`flow` L23](../../out/studies/ravine-20261228/index.html#26-23) | 0 | 0 | — |

## 4. Texture allocations

The size column is a **base-level arithmetic estimate** in MiB for the entire row. Multiply width × height × depth or layers × bytes per texel × allocation count, then divide by 2²⁰. The third dimension can describe array layers or spatial depth. Consecutive identical descriptors share a row. An empty label is left unnamed. The descriptor log does not identify all binding aliases.

| Texture IDs | Recorded label | Width × height × layers or depth | Mips | Format | Base MiB |
|---|---|---|---:|---|---:|
| 0 | Topography, lee, wood and free height | 64 × 80 × 224 | 1 | rgba8unorm | 4.38 |
| 1 | Trunk displacement and leaf loading | 64 × 80 × 224 | 1 | rgba16float | 8.75 |
| 2 | Previous displacement | 64 × 80 × 224 | 1 | rgba16float | 8.75 |
| 3 | Alluvial contact | 1280 × 4096 × 1 | 1 | r8unorm | 5.00 |
| 4–5 | Solar visibility | 4096 × 4096 × 1 | 1 | depth32float | 128.00 |
| 6 | Sky visibility | 1792 × 1792 × 7 | 1 | depth32float | 85.75 |
| 7 | Procedural material cache | 1024 × 1024 × 20 | 11 | rgba8unorm | 80.00 |
| 8 | Turbulent volume | 96 × 96 × 96 | 1 | rgba8unorm | 3.38 |
| 9 | Carbonate sample | 128 × 128 × 128 | 8 | rgba8unorm | 8.00 |
| 10 | Canopy light transport | 80 × 88 × 272 | 1 | rgba8unorm | 7.30 |
| 11 | Incident sunlight and sky | 80 × 88 × 272 | 4 | rgba16float | 14.61 |
| 12 | Reflected diffuse light | 80 × 88 × 272 | 4 | rgba16float | 14.61 |
| 13 | Directional irradiance field | 480 × 88 × 272 | 1 | rgba16float | 87.66 |
| 14 | Bathymetry | 112 × 272 × 1 | 1 | rg32float | 0.23 |
| 15–16 | Stream state | 112 × 272 × 1 | 1 | rgba32float | 0.93 |
| 17 | Channels and plunge pool | 2048 × 3648 × 1 | 1 | rgba16float | 57.00 |
| 18 | Refracted sunlight | 1024 × 1536 × 1 | 1 | rgba16float | 12.00 |
| 19 | Shoreline | 256 × 256 × 1 | 1 | r8unorm | 0.06 |
| 20–23 | Local waves and advected foam | 256 × 256 × 1 | 1 | rgba16float | 2.00 |
| 24 | Shoreline | 384 × 768 × 1 | 1 | r8unorm | 0.28 |
| 25–28 | Local waves and advected foam | 384 × 768 × 1 | 1 | rgba16float | 9.00 |
| 29–30 | Local waves and advected foam | 480 × 224 × 1 | 1 | rgba16float | 1.64 |
| 31–32 | Height and vertical velocity | 288 × 576 × 1 | 1 | rgba16float | 2.53 |
| 33–34 | Local waves and advected foam | 128 × 2 × 1 | 1 | rgba16float | 0.0039 |
| 35 | Splash rim trajectories | 512 × 384 × 1 | 1 | rgba16float | 1.50 |
| 36 | Plunge cavity | 64 × 40 × 60 | 1 | r8unorm | 0.15 |
| 37 | Water and air | 64 × 40 × 60 | 1 | rgba16float | 1.17 |
| 38 | Before projection | 64 × 40 × 60 | 1 | rgba16float | 1.17 |
| 39 | Pressure | 64 × 40 × 60 | 1 | rgba16float | 1.17 |
| 40 | Intermediate pressure | 64 × 40 × 60 | 1 | rgba16float | 1.17 |
| 41 | Plunging water footprint | 64 × 64 × 1 | 1 | rgba16float | 0.03 |
| 42 | Light transmission through water | 128 × 272 × 128 | 1 | rgba8unorm | 17.00 |
| 43 | Impact response by age and radius | 288 × 384 × 1 | 1 | rgba16float | 0.84 |
| 44 | Ripples from falling drops | 1536 × 2304 × 1 | 1 | rgba16float | 27.00 |
| 45–46 | Port film | 160 × 96 × 1 | 1 | rgba16float | 0.23 |
| 47–48 | Unnamed | 960 × 540 × 1 | 1 | rgba16float | 7.91 |
| 49 | Unnamed | 960 × 540 × 1 | 1 | depth32float | 1.98 |
| 50 | Unnamed | 960 × 540 × 1 | 1 | rgba16float | 3.96 |
| 51 | Unnamed | 960 × 540 × 1 | 1 | depth32float | 1.98 |
| 52 | Unnamed | 1080 × 1080 × 1 | 1 | rgba16float | 8.90 |
| 53 | Unnamed | 1080 × 1080 × 1 | 1 | depth32float | 4.45 |
| 54 | Unnamed | 960 × 540 × 7 | 1 | rgba16float | 27.69 |
| 55 | Unnamed | 960 × 540 × 1 | 1 | depth32float | 1.98 |
| 56–57 | Unnamed | 960 × 540 × 1 | 1 | rgba16float | 7.91 |
| 58–60 | Unnamed | 480 × 270 × 1 | 1 | rgba16float | 2.97 |
| 61–65 | Unnamed | 960 × 540 × 1 | 1 | rgba16float | 19.78 |
| 66 | Light along both channels | 1536 × 768 × 1 | 1 | rgba16float | 9.00 |
| 67 | Unnamed | 1536 × 768 × 1 | 1 | depth32float | 4.50 |

The 68 base levels sum to **696.29 MiB**. The material cache alone takes 80 MiB at its base level and about 106.67 MiB through the entire 2D pyramid. By comparison, one 960 × 540 RGBA16F image is 3.96 MiB. The six directional slabs together account for 87.66 MiB before allocation overhead.

## 5. Buffer allocations and provenance

Across 131 buffer descriptors the requested sizes sum to **2429.32 MiB**. Buffers with vertex usage account for 1269.74 MiB and those with index usage for 1061.45 MiB. These two sets do not overlap in this trace. This is a sum of creation requests. It does not measure live residency, peak memory, bandwidth, unique vertices or final scene size.

| Named buffer | Requested bytes |
|---|---:|
| Spill history | 132,480 |
| Caustic energy | 18,874,368 |
| Wave speeds and submerged faces | 7,962,624 |
| Resolved bubbles | 31,795,200 |
| Bubble distance bins | 3,702,784 |
| Bubble draw order | 1,843,216 |
| Discharge parcels | 6,456,156 |
| Water volume per cell | 6,291,456 |
| Discharge and momentum at impact | 65,536 |
| Bubble projected area | 4,915,200 |
| Wet cliff overhangs | 130,720 |
| Overhang triangles | 18,867,648 |
| Splash flights | 1,830,400 |
| Circular wave modes | 1,179,648 |
| Breaking wave spray | 595,200 |
| Drifting litter and contact lines | 83,968 |
| Light meter, 2 allocations | 16 each |
| Sheet impact | 32 |
| Moss roots | 93,777,336 |
| Moss spiral | 2,832 |
| Lens port | 48,960 |
| Radiance face, 72 allocations | 1,248 each |

One cross-check is the caustic energy buffer. Two grids × 16 planes × 384² cells × four bytes per atomic value equals 18,874,368 bytes, matching the recorded allocation. The optical role and the storage calculation agree independently.

### 5.1 Identify the assembled sources

The manifest below lets a reader distinguish this capture from a later build of the public application. The digest is the first 16 hexadecimal characters of SHA-256 over each captured UTF-8 source. Shared helpers occur in several modules. A function appearing in a module is weaker evidence than a call from a recorded entry point.

| Module | Captured source | Bytes | SHA-256 prefix |
|---|---|---:|---|
| M0 | [Wind and aquatic motion](../../out/studies/ravine-20261228/index.html#0-1) | 5319 | `4bb3aa8c40f7d0a9` |
| M1 | [Material pages](../../out/studies/ravine-20261228/index.html#1-1) | 16260 | `1ada801f2a6b1517` |
| M2 | [Slope at each mip](../../out/studies/ravine-20261228/index.html#2-1) | 1078 | `54856e926eac4c97` |
| M3 | [Filtered pages](../../out/studies/ravine-20261228/index.html#3-1) | 491 | `9ef522ca5d639629` |
| M4 | [Turbulent volume](../../out/studies/ravine-20261228/index.html#4-1) | 1400 | `13ecf68c6e9e9f50` |
| M5 | [Carbonate grains](../../out/studies/ravine-20261228/index.html#5-1) | 3683 | `36d2a27555071050` |
| M6 | [Canopy transport](../../out/studies/ravine-20261228/index.html#6-1) | 10383 | `90815987a251940f` |
| M7 | [Shallow water and discharge](../../out/studies/ravine-20261228/index.html#7-1) | 8933 | `f6290572ea31b3dd` |
| M8 | [Refracted sun](../../out/studies/ravine-20261228/index.html#8-1) | 38824 | `9b4056fa2007980b` |
| M9 | [Waves, rim tension and foam](../../out/studies/ravine-20261228/index.html#9-1) | 50425 | `e1fe5a8995b30c6c` |
| M10 | [Shelf propagation](../../out/studies/ravine-20261228/index.html#10-1) | 2169 | `2131439174ac8f0f` |
| M11 | [Air entrainment](../../out/studies/ravine-20261228/index.html#11-1) | 46665 | `643e8177d0f7915f` |
| M12 | [Pressure projection](../../out/studies/ravine-20261228/index.html#12-1) | 2245 | `b380c7b9b84e60cd` |
| M13 | [Bubble bins](../../out/studies/ravine-20261228/index.html#13-1) | 6176 | `7f706708ef845267` |
| M14 | [Sheet, plume and impact](../../out/studies/ravine-20261228/index.html#14-1) | 37452 | `73a2881ed419de1a` |
| M15 | [Bubble illumination](../../out/studies/ravine-20261228/index.html#15-1) | 34525 | `5dc9437132f98fa0` |
| M16 | [Overhang collision](../../out/studies/ravine-20261228/index.html#16-1) | 10585 | `8c94f960680fa9fa` |
| M17 | [Impulse response](../../out/studies/ravine-20261228/index.html#17-1) | 1909 | `9d8091e1c9b7f2c4` |
| M18 | [Impact rings](../../out/studies/ravine-20261228/index.html#18-1) | 31739 | `cc1e5e3b50b4bd9c` |
| M19 | [Breaking spray](../../out/studies/ravine-20261228/index.html#19-1) | 37659 | `a308fe611cdec1d3` |
| M20 | [Rock, vegetation and shadows](../../out/studies/ravine-20261228/index.html#20-1) | 138702 | `f5c19d76a2d803dc` |
| M21 | [Particles and bubbles](../../out/studies/ravine-20261228/index.html#21-1) | 95520 | `fafe293f3c102de6` |
| M22 | [Falling water and filaments](../../out/studies/ravine-20261228/index.html#22-1) | 82309 | `eaf8a5ef6bbddbee` |
| M23 | [Water optics and volumes](../../out/studies/ravine-20261228/index.html#23-1) | 116162 | `245a336d89e0f7f7` |
| M24 | [History and lens](../../out/studies/ravine-20261228/index.html#24-1) | 59290 | `ac984828e7d16dc6` |
| M25 | [Exposure meter](../../out/studies/ravine-20261228/index.html#25-1) | 1628 | `f704aeac1527e7ba` |
| M26 | [Lens drainage](../../out/studies/ravine-20261228/index.html#26-1) | 3341 | `14c58cf4664c4d1c` |
| M27 | [Browser loop · main.js](../../out/studies/ravine-20261228/index.html#27-1) | 8895 | `1b8315a1ed47c480` |
| M28 | [WebAssembly bindings · ravine.js](../../out/studies/ravine-20261228/index.html#28-1) | 66048 | `4a5617a75906d1b5` |
