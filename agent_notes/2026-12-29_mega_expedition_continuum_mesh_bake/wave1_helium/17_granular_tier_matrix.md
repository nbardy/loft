# Helium-17: Granular 3-Axis Hardware-Scalability Benchmark Matrix

**Date:** 2026-12-29  
**Role:** Helium-17 — Granular Hardware-Scalability Benchmark Matrix Designer  
**Scope:** Design specification only (`0` code edits, `0` GPU commands run). All Apple M4 baseline numbers cite measured repo receipts; all Vast.ai RTX 4080 Super numbers and Tier 2 projections are **modeled budgets** pending live Wave 3/4 verification.

---

## 1. Executive Design & Architectural Contract

Rather than a single monolithic `QUALITY = low|med|high` switch, Loft scenes expose **three orthogonal 3-tier compile/param axes** (`3 × 3 × 3 = 27` legal combinations, `0` Rust changes in `crates/`):

```text
MESH_TIER   = 0 | 1 | 2   # Geometry density: baked Surface Nets tris + instanced flora
MAT_TIER    = 0 | 1 | 2   # Material bandwidth: page atlas res + M5 3D mineral volume + Continuum banks
OPTICS_TIER = 0 | 1 | 2   # Transport & AA: shadows + Canopy GI + planar mirror + 8x Halton TAA
```

**Why orthogonal axes matter:**
- A **silhouette-sensitive hero study** on M4 can pair `(MESH=1, MAT=0, OPTICS=1)` (`89.73 MiB`, 60–75 FPS @ 720p) without paying for `1024²` material pages.
- A **material macro-inspection shot** on M4 can pair `(MESH=0, MAT=1, OPTICS=0)` (`73.36 MiB`, 90–110 FPS @ 720p) or `(MESH=1, MAT=2, OPTICS=2)` (`451.10 MiB`, ~25–35 FPS @ 1080p still capture).
- A **Vast.ai RTX 4080 Super flagship run** unlocks **`(MESH=2, MAT=2, OPTICS=2)`**: **`2,000,000` baked tris + `1024²` material pages + `64³` M5 mineral volume + full-res planar mirror + `8×` Halton TAA** inside **`591.89 MiB` resident** (`3.6%` of 16 GiB VRAM) — or **`764.05 MiB`** (`4.7%`) with 5× 2-bank `1024²` Continuum donors and retained `MeshTriRow` metadata.

**Non-negotiable invariants preserved across ALL 27 tier combinations:**
1. **`0 LOC` in `crates/`:** Tier switches live exclusively in `.loft` `param`/`schedule` constants and `.wgsl` templates.
2. **Determinism & portability:** Every tier remains `100% det: true`, `0 B` workgroup shared memory on deterministic paths, and avoids `SHADER_FLOAT16_INFLOAT32` (using [`continuum_half_bits`](../../../stdlib/materials/continuum.wgsl#L29-L46) where binary16 packing is needed).
3. **WebGPU/Loft texture dimension caps:** Every 2D texture/atlas stays `≤ 8,192` px per side and every 3D volume stays `≤ 256` per side (`docs/legacy/errors.md`). Tier 2 packed 5-material atlas is **`7,760 × 1,056`** (`432 px` headroom below `8,192`).
4. **Physical scale invariance:** Macro silhouettes, rest-space waterlines, and material roughness/albedo **means** stay matched across tiers (using bandlimited linear-moment mips and `(r⁴ + slope_var)^(1/4)` GGX folding per [`docs/BANDLIMIT_AND_AA.md`](../../../docs/BANDLIMIT_AND_AA.md)), so lowering a tier trades micro-crispness and secondary optics, never hue or exposure.

---

## 2. Target Hardware Envelopes & Measured Baseline

| Property | Apple M4 Laptop (Metal 3) | Vast.ai NVIDIA RTX 4080 Super (Vulkan) | Ratio (4080S / M4) |
|---|---|---|---|
| Compute (FP32, spec) | ~4.6 TFLOPS (10-core GPU) | ~52.2 TFLOPS (10,240 CUDA cores) | **~11.3×** |
| Memory Bandwidth | **120 GB/s** LPDDR5X (Unified) | **736 GB/s** GDDR6X (64 MiB L2) | **6.13×** |
| Memory Pool / Scene Cap | Unified RAM; target **`≤ 150 MiB` RT**, `≤ 500 MiB` still | **16,384 MiB (16 GiB)** dedicated VRAM | **~32–100×** usable |
| Interactive FPS Target | **60–120 FPS** (`16.67–8.33 ms`) @ `720p` | **90–144 FPS** (`11.1–6.9 ms`) @ `1440p` / **60–90** @ `4K` | — |
| Measured Reference (Repo) | `ravine_loft` Final 4C @ `1280×720`: **`8.05 ms` p50 / `9.22 ms` p95** (`73.73 MiB`, `contended=True`) · `north_shore_v7`: **`9.41 / 10.74 ms`** (`73.19 MiB`, `contended=False`) | *Unmeasured — pending Wave 3/4 Vast.ai run* | — |
| Ravine WebGPU Reference | `2.37 GiB` buffers + `728.26 MiB` textures (`3.08 GiB` total; `15.8M` water indices/frame, `960×540` Chrome WebGPU) | — | Loft Tier 2 is **~5.3× smaller** than Ravine WebGPU! |

*Source receipts:* [`FINAL_4H_CAMPAIGN_REPORT.md`](../../2026-12-29_astra_4h_ravine_ns_campaign/FINAL_4H_CAMPAIGN_REPORT.md) and [`04_terrain_botany_water_optics_and_camera.md`](../../../docs/research/ravine_deep_study/04_terrain_botany_water_optics_and_camera.md).

---

## 3. Orthogonal Axis Specifications & Exact Byte Accounting

### 3.1 Axis 1 — `MESH_TIER = 0 | 1 | 2` (Baked Geometry + Instanced Flora)

Schemas from [`stdlib/geometry/mesh_bake.loft`](../../../stdlib/geometry/mesh_bake.loft):
- `MeshVertexRow`: **`32 B`** (`pos: v3, u: f, normal: v3, v: f`) — typical Surface Nets vertex/tri ratio **`0.55`** (`1.0M`–`1.1M` verts for `2M` tris; unindexed would waste `183.11 MiB` for `2M` tris).
- Indexed triangle buffer (`u32`): **`12 B/tri`** (`3 × 4 B`).
- Optional `MeshTriRow` (only when compute/ray passes query `material_id` per tri): **`16 B/tri`**.
- Instanced botany (`ravine_loft` / `north_shore_v7` format): `FloraRow` **`32 B`** (`2 × v4`) + `PlantInst` **`48 B`** (`3 × v4`).

| `MESH_TIER` | Baked Static Tris | Baked Verts (`0.55×`) | VB (`32 B`) | IB `u32` (`12 B/tri`) | Instanced Flora (`FloraRow` / `PlantInst` / ~Tris) | Core Mesh VRAM | Optional `+MeshTriRow` | Optional Bake Scratch (`SdfGrid + C2V`) | Typical Shadow + Main Tris/Frame |
|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| **`0`** (Fast / M4-120) | **120,000** | 66,000 | 2.01 MiB | 1.37 MiB | `24,576` / `2,048` (`~123k` tris, `0.84 MiB`) | **4.23 MiB** | +1.83 MiB (`6.06 MiB`) | `64³`: **2.05 MiB** | ~`0.40M` (shadow skips moss) |
| **`1`** (Balanced / M4-60) | **500,000** | 275,000 | 8.39 MiB | 5.72 MiB | `73,768` / `4,912` (`~767k` tris, `2.48 MiB`) | **16.59 MiB** | +7.63 MiB (`24.22 MiB`) | `128³`: **16.19 MiB** | ~`1.95M` (matches Final 4C scale) |
| **`2`** (Ultra / 4080S) | **2,000,000** | 1,100,000 | 33.57 MiB | 22.89 MiB | `163,840` / `12,288` (`~2.70M` tris, `5.56 MiB`) | **62.02 MiB** | +30.52 MiB (`92.54 MiB`) | `192³`: **54.42 MiB** | ~`7.10M` (+ mirror subset) |

**Notes:**
- `ravine_loft` Final 4C uses `73,768 × 32 + 4,912 × 48 = 2,596,352 B = 2.48 MiB` (`north_shore_v7` uses `126,792` / `10,500` = `4.35 MiB`).
- Surface Nets bake scratch (`SdfGrid` `f32` `(dim+1)³` + `CellToVertex` `u32` `dim³`) is **load-time transient** and freed or aliased after baking unless live sculpting is active.
- At `MESH_TIER = 2`, **keep backface culling + coarse chunk/LOD culling** on the planar mirror pass (target `≤ 35%` of primary tris mirrored) to keep vertex/raster pressure far below Ravine's `15.8M`-index single water draw.

---

### 3.2 Axis 2 — `MAT_TIER = 0 | 1 | 2` (Habitat Pages, Continuum Banks & M5 Mineral Volume)

Layout anchored to [`stdlib/materials/habitat_pages.wgsl`](../../../stdlib/materials/habitat_pages.wgsl) (5 correlated periodic material pages: karst/granite, bark, velvet moss, creek sand, alluvial gravel; 1-texel wrap gutters; dual `RGBA16F` `Pigment` + `Relief` = **`16 B/texel`**), plus [`stdlib/materials/continuum.loft`](../../../stdlib/materials/continuum.loft) (`ContinuumRow` = `5 × u32` = **`20 B/texel`**, 2 banks per material), and **`M5` 3D cyclic mineral/carbonate volume** (modeled after Ravine's `M5:minerals` + `M5:reduce`, defaulting to `RGBA16F` `8 B/voxel` for exact linear slopes/porosity or `RGBA8` `4 B/voxel` compact option).

| `MAT_TIER` | 5-Mat Page Atlas (`Pigment` + `Relief` `RGBA16F`) | Atlas Dims (`< 8192`?) | Mips | Resident Atlas VRAM | One-Shot `Raw` Scratch | `M5` Mineral 3D Volume (`RGBA16F` / `RGBA8`) | Turbulent 3D Vol (`4 B/vox`) | **Total Resident `MAT`** | Peak Load (`+Raw`) |
|---:|---|---|---:|---:|---:|---|---:|---:|---:|
| **`0`** (M4-120) | **`256²`** (current repo exact) | `2,000 × 272` ✅ | 6 | **8.30 MiB** | 2.50 MiB | Off (`0.00 MiB`) — 2D biplanar only | Off | **8.30 MiB** | 10.80 MiB |
| **`1`** (M4-60) | **`512²`** (4× texels vs T0) | `3,920 × 544` ✅ | 9 | **32.54 MiB** | 10.00 MiB | **`32³`**, 6 mips (`37,449` vox): **0.29** / `0.14` MiB | Off | **32.82 MiB** | 42.82 MiB |
| **`2`** (4080S Ultra) | **`1024²`** (16× texels vs T0) | `7,760 × 1,056` ✅ | 10 | **125.04 MiB** | 40.00 MiB | **`64³`**, 7 mips (`299,593` vox): **2.29** / `1.14` MiB | `48³`: **0.42 MiB** | **127.75 MiB** | 167.75 MiB |

**Exact packed-atlas & alternative-layout reference (for Wave 2 ABI decision):**

| Layout Option (5 materials) | `256²` | `512²` | `1024²` | Notes |
|---|---:|---:|---:|---|
| Packed 2D guttered atlas (`Pigment+Relief` `RGBA16F`) | `8.30 MiB` (`2000×272`) | `32.54 MiB` (`3920×544`) | `125.04 MiB` (`7760×1056`) | Current zero-bindless ABI; **+18% gutter/align overhead** |
| `texture_2d_array` (`5 layers`, `RGBA16F`, full mip chain) | `6.67 MiB` (6 mips) | `26.67 MiB` (10 mips) | `106.67 MiB` (11 mips) | Zero gutters, hardware `repeat` wrap; **saves `18.37 MiB` at `1024²`** |
| **Continuum 2-bank `ContinuumRow`** (`20 B/texel`, **1 mat**) | **`3.33 MiB`** (`174,762` rows) | `13.33 MiB` (`699,050` rows) | `53.33 MiB` (`2,796,202` rows) | Matches `continuum.loft` L29 exact capacity |
| **Continuum 2-bank `ContinuumRow`** (`20 B/texel`, **5 mats**) | `16.67 MiB` | `66.67 MiB` | **`266.67 MiB`** | Full 2-bank intact+weathered covariance pyramids (**+141.63 MiB** over atlas @ `1024²`) |

*Reference scale:* Ravine's `M5` carbonate volume is `128³` `RGBA8`/4 B (8 mips, `2,396,745` vox = `9.14 MiB`). Our Tier 2 **`64³` `RGBA16F` (`2.29 MiB`)** stores full HDR slope/mineral variance in **`4×` less memory** while still giving crisp `< 3 mm` close-up grain across a `0.2 m` tile (plus zero risk of exceeding the `256³` cap). Add `106.67 MiB` array savings note if Wave 2 migrates `habitat_pages` from packed 2D to `texture_2d_array`.

**Biplanar / M5 Close-Range Evaluation Budget:**
- `MAT_TIER = 0`: Biplanar 2D `hp_read_biplanar` (6 mip clamp, 1-shot moss skip above `0.97` retention).
- `MAT_TIER = 1`: `512²` biplanar + `32³` `M5` close-range mineral detail (`< 3.0 m` eye distance, 4-tap tetrahedral gradient).
- `MAT_TIER = 2`: `1024²` full anisotropic-footprint biplanar + `64³` `M5` etched micro-relief ray/tetrahedral fetch (`< 6.0 m` eye distance, matching Ravine's `5.83 m` `etchedPoint` threshold!) + optional `48³` turbulent advection for wet/mist surfaces.

---

### 3.3 Axis 3 — `OPTICS_TIER = 0 | 1 | 2` (Shadows, Canopy GI, Planar Mirror & 8× Halton TAA)

Screen-space base targets per frame (from `ravine_loft.loft`): `ColorHdr` (`rgba16f`), `DepthBuf` (`depth32f`), `WaterLayer` (`rgba16f`), `FlowZ` (`depth32f`), `Air` (`rgba16f` half-res) = **`24 B/px + 8 B/quarter-px`** (`22.85 MiB` @ 720p, `51.42 MiB` @ 1080p, `91.41 MiB` @ 1440p).

| `OPTICS_TIER` | Sun Shadow Map (`depth32f`) | Canopy GI Voxel Grid (`4×` tiles + Coarse) | Static Cube Probes (`12 × 6` faces) | Planar Mirror (Terrain + Botany + Sky) | Water Interface & AA | Fixed Volume VRAM (excl. screen) | Total `OPT` @ **720p** / **1080p** / **1440p** / **4K** |
|---:|---|---|---|---|---|---:|---|
| **`0`** (M4-120) | `1024²` (`4.00 MiB`), 4-tap PCF | `48×40×96` (`384×480` = `5.80 MiB`) | Off | Off (analytic sky + simple Fresnel) | 5-tap deterministic depth AA (`0 MiB` hist) | **9.80 MiB** | `32.65` / `61.22` / `101.21` / `215.46` MiB |
| **`1`** (M4-60) | `1664²` (`10.56 MiB`), 9-tap spline PCF | `48×40×96` (`384×480` = `5.80 MiB`) | Off (12+4 tap SSR) | **Half-res** (`640×360` @ 720p, `rgba16f+depth32f`) | **8× Halton TAA** (`2× RGBA16F` + `RG16F` MV) | **16.36 MiB** | `59.43` / `113.26` / `188.63` / `403.96` MiB |
| **`2`** (4080S Ultra) | **`4096² × 2` cascades** (`128.00 MiB`) | `96×64×128` (`768×1024` = `25.50 MiB`) | **`12 × 128²`** (`1536×768` = **`9.00 MiB`**) | **Full-res** (`rgba16f+depth32f`: `23.73 MiB` @1080p, `42.19 MiB` @1440p) | **8× Halton TAA** w/ **signed-range medium tag** + `RGBA16F` MV + full caustics | **162.50 MiB** | `216.99` / `285.11` / `380.47` / `652.93` MiB |

**Key Opt-In AA / Mirror Algorithmic Transfers (0 extra Rust):**
- **TAA Medium Tagging (Ravine `M24:temporal`):** Pack `select(distance, -distance, below_water)` into the TAA history alpha channel and reject history taps where `below != (h.a < 0.0)`. **Zero extra VRAM**, eliminates cross-waterline ghosting, and stabilizes thin backlit fronds and grazing wet-rock specular.
- **Pure-Rotation Stability:** Check rotation-only history projection (`history * vec4f(dir, 0.0)`) so fine foliage coverage survives pure camera pan without translation smear.
- **Mirror Skip Policy:** Skip the planar mirror pass cleanly on frames where no water pixel lies in the frustum (matches Ravine skipping 5/97 frames).

---

## 4. Combined Hardware-to-Tier Mapping Matrix

*`Misc` covers `Rest` + `Wave` + bloom/LUT scratch (`3.66 MiB` T0, `5.41 MiB` T1, `21.66 MiB` T2).*

| Preset Name | `(MESH, MAT, OPTICS)` | Target Hardware & Res | Resident VRAM | Peak Load (`+Raw`) | Baked + Inst Tris | Expected Passes / Frame | Target Frame Time (p95) | Target FPS |
|---|---|---|---:|---:|---:|---:|---:|---:|
| **M4-120 Speed** | **`(0, 0, 0)`** | M4 Laptop @ `1280×720` | **48.84 MiB** | 51.34 MiB | `120k + 123k` | 10 (1 shadow, no mirror/TAA) | **5.0–7.5 ms** | **120+ FPS** *(locked 120)* |
| **M4-90 Crisp** | **`(0, 1, 0)`** | M4 Laptop @ `1280×720` | **73.36 MiB** | 83.36 MiB | `120k + 123k` | 10 (`512²` pages + `32³` M5) | **7.0–10.0 ms** | **90–120 FPS** |
| **M4-75 Hero** | **`(1, 0, 1)`** | M4 Laptop @ `1280×720` | **89.73 MiB** | 92.23 MiB | `500k + 767k` | 12 (+half mirror + TAA) | **10.5–13.5 ms** | **70–90 FPS** |
| **M4-60 Balanced** *(Default)* | **`(1, 1, 1)`** | M4 Laptop @ `1280×720` | **114.26 MiB** | 124.26 MiB | `500k + 767k` | 12 (`512²` + `32³` + half mirror + TAA) | **12.5–16.0 ms** | **60–75 FPS** |
| **M4-30 Look-Dev Still** | **`(1, 2, 2)`** | M4 Laptop @ `1920×1080` | **451.10 MiB** | 491.10 MiB | `500k + 767k` | 15 (`1024²` + `64³` + full mirror + TAA) | *~28–45 ms* | *22–35 FPS (still/inspect)* |
| **4080S Fast** | **`(1, 1, 2)`** | RTX 4080S @ `2560×1440` | **451.54 MiB** | 461.54 MiB | `500k + 767k` | 15 | **~3.5–5.5 ms** | **144+ FPS** |
| **4080S Ultra (1080p)** | **`(2, 2, 2)`** | RTX 4080S @ `1920×1080` | **496.53 MiB** | 536.53 MiB | **`2.0M + 2.7M`** | 15 (`1024²` + `64³` + mirror + TAA) | **~5.0–7.5 ms** | **120–144+ FPS** |
| **4080S Ultra (1440p)** ★ | **`(2, 2, 2)`** | **RTX 4080S @ `2560×1440`** | **591.89 MiB** | **631.89 MiB** | **`2.0M + 2.7M`** | **15 (`1024²` + `64³` + full mirror + TAA)** | **~7.0–10.5 ms** | **90–130 FPS** |
| **4080S Ultra + Continuum** | **`(2, 2*, 2)`** | RTX 4080S @ `2560×1440` | **764.05 MiB** | 764.05 MiB | `2.0M + 2.7M` | 15 (+5× 2-bank `1024²` + `MeshTriRow`) | **~8.0–12.0 ms** | **80–120 FPS** |
| **4080S 4K Max** | **`(2, 2, 2)`** | RTX 4080S @ `3840×2160` | **864.35 MiB** | 904.35 MiB | `2.0M + 2.7M` | 15 (`9.0×` 720p pixels!) | **~13.0–19.0 ms** | **52–75 FPS** |

*Note on M4 bandwidth ceiling:* At `1280×720` (`0.92M px`), M4's `120 GB/s` gives **`1.00 GB` theoretical traffic per `8.33 ms` frame** (`~1,085 B/px` peak before caching/compression). Keeping `M4-120 (0,0,0)` free of planar mirror and TAA ping-pong keeps total memory traffic comfortably under `~320 B/px` (`< 3.5 ms` bandwidth floor). On RTX 4080 Super @ `1440p` (`3.69M px`, `736 GB/s`, `64 MiB L2`), even `8.33 ms` allows **`~1,663 B/px`** *before* L2 hit rate — plenty of headroom for `(2,2,2)`!

*All RTX 4080 Super frame-time numbers and M4 Tier 0/1/2 projections are analytical budgets derived from Final 4C M4 measurements (`8.05 ms` / `9.41 ms` @ `720p`) and bandwidth/triangle scaling; mark them **`Predicted`** until verified on hardware.*

---

## 5. Pixel Sharpness, Entropy & Visual Quality Gates per Tier

Every tier must be scored both **objectively** (on linear/sRGB output PNGs) and **perceptually** (independent visual audit, matching Campaign 4C methodology).

**Repo-measured anchors:**
- `ravine_loft` / `north_shore_v7` Final 4C: **4.45 bits** luminance entropy (matched to Ravine's `84°` olive foliage hue calibration); Opus scores **`6.5 / 10`** (Ravine) and **`7.6 / 10`** (North Shore v7).
- `aa_shootout_metrics.json` (`docs/BANDLIMIT_AND_AA.md`): **`8×` Halton TAA** reference; `4-tap RGSS` = **`38.13 dB`** PSNR, `2×2 SSAA` = **`37.30 dB`** PSNR.

| Metric | Measurement Method | `Tier 0` Floor (`M4-120`) | `Tier 1` Target (`M4-60`) | `Tier 2` Target (`4080S Ultra`) | Failure Mode Caught |
|---|---|---:|---:|---:|---|
| **Shannon Luminance Entropy** | 256-bin histogram of sRGB `Y'` (`bits`) | `≥ 4.2 bits` (`Δ ≤ 0.35` vs T2) | `≥ 4.4 bits` (`Δ ≤ 0.15` vs T2) | **`4.5–5.3 bits`** (no crushed blacks / blown fog) | Flat/muddy albedo, crushed shadow band |
| **Edge Sharpness (Laplacian Var)** | `Var(∇²Y')` on 3 hero close-up crops (rock, bark, frond) | `≥ 0.65×` T1 baseline | **`1.00×`** (calibrated to Final 4C) | **`≥ 1.45×`** T1 (`1024²` + `64³` M5 + `2M` tris!) | Blurry mips, bilinear smear, over-TAA |
| **High-Freq Gradient Energy** | Mean `|∇Y'|` (Sobel) in `0.25–0.50` cycles/px band | `≥ 0.70×` T1 | `1.00×` | **`≥ 1.30×`** T1 (zero aliasing spike `> 0.45 c/px`) | Over-filtering vs moiré ringing |
| **Temporal Shimmer / Ghosting** | 8-frame slow dolly RMS `ΔY'` on thin fronds + waterline | `< 3.5%` (5-tap AA) | **`< 1.8%`** (8× Halton TAA) | **`< 1.0%`** (TAA + signed-range medium tag!) | Flickering needles, waterline double-image |
| **Mirror Energy & Contact Match** | Mean linear RGB diff across reflected shoreline band | N/A (Fresnel sky only) | `≤ 0.04` RMS vs T2 (half-res mirror) | **`≤ 0.008`** vs 4× SSAA reference | Floating water, missing bank reflections |
| **Cross-Tier Hue/Exposure Drift** | Median `|ΔL*|` & `|Δhue°|` (CIELAB) vs Tier 2 | `|ΔL*| ≤ 3.0`, `|Δh| ≤ 4°` | **`|ΔL*| ≤ 1.5`**, **`|Δh| ≤ 2°`** | Anchor (`0`) | Broken mip mean preservation |
| **AA PSNR vs 16× SSAA Reference** | Full-frame RGB PSNR (dB) on static camera | `≥ 31 dB` | **`≥ 35 dB`** | **`≥ 37.5 dB`** | Jagged silhouettes / sub-pixel dropouts |
| **Bitwise Repeatability** | Back-to-back `SHA-256` on identical camera/seed | **Exact match** (`100%`) | **Exact match** (`100%`) | **Exact match** (`100%`) | Uninitialized history, race in bake |
| **Independent Opus Visual Score** | Blind rubric (`cam0/1/2` crops) | `≥ 6.5 / 10` | **`≥ 7.6 / 10`** | **`≥ 8.5 / 10`** (match/beat Ravine ref!) | "Fast but ugly" regressions |

---

## 6. Runtime Auto-Tiering, Capture Overrides & Risk Checks

1. **Deterministic capture override (always wins):** CLI/scene params `mesh_tier`, `mat_tier`, `optics_tier` explicitly pin the matrix point for `loft check`, SHA-256 repeatability gates, and A/B visual plates. Auto-tiering is **disabled** during benchmarks and `gate.json` runs.
2. **Optional interactive hysteresis (Ravine `M25` pattern):** For live interactive viewing only, target frame time (`8.33 ms` M4-120, `16.67 ms` M4-60, `11.1 ms` 4080S-90) with a **12-frame initial settle** and **10-frame cooldown** after any tier shift. Order of dynamic shedding (least visually destructive first):
   `OPTICS_TIER` (mirror res → shadow cascades) → `MAT_TIER` (M5 distance cutoff) → `MESH_TIER` (only on reload/stream boundary).
3. **Top failure modes to test in Wave 3/4:**
   - **TAA blur eroding `1024²` + `64³` M5 sharpness:** Verify `MAT_TIER=2` + `OPTICS_TIER=2` keeps **Laplacian variance `≥ 1.45×` Tier 1**; if TAA drops it below `1.25×`, tighten history clamp / switch sharpening to un-ringed mild CAS (`≤ 0.15`).
   - **`2M`-tri vertex bottleneck on mirror pass:** Do not draw all `2M` tris + `2.7M` flora into the planar mirror — enforce a reflected-frustum / height-filtered subset.
   - **Atlas dimension trap:** Never add a 6th `1024²` page to the horizontal packed atlas (`6 × 1552 = 9,312 > 8,192`!). Move to **`texture_2d_array`** (`106.67 MiB`, 0 gutters) before adding a 6th material page at `MAT_TIER = 2`.
   - **Load-time `Raw` scratch spike on M4:** `40.00 MiB` transient `Raw` bake target pushes Tier 2 peak load up to `167.75 MiB` (MAT alone); bake per-material sequentially (`8 MiB` scratch max) if M4 memory pressure becomes tight.

---

## 7. Planned Wave 3/4 Benchmark Run Matrix (Commands Not Yet Executed)

When builds are ready, execute serialized GPU benchmarks via `tools/gpu_lock.sh` / `agent-build --zero-contention`:

```bash
# M4 Laptop — 60-120 FPS envelope (720p, 300 frames, uncontended)
tools/gpu_lock.sh target/lab/loft profile <scene.loft> --frames 300 --set mesh_tier=0,mat_tier=0,optics_tier=0  # M4-120
tools/gpu_lock.sh target/lab/loft profile <scene.loft> --frames 300 --set mesh_tier=0,mat_tier=1,optics_tier=0  # M4-90
tools/gpu_lock.sh target/lab/loft profile <scene.loft> --frames 300 --set mesh_tier=1,mat_tier=0,optics_tier=1  # M4-75
tools/gpu_lock.sh target/lab/loft profile <scene.loft> --frames 300 --set mesh_tier=1,mat_tier=1,optics_tier=1  # M4-60

# Vast.ai RTX 4080 Super — Ultra showcase (1080p / 1440p / 4K, 300 frames)
loft profile <scene.loft> --frames 300 --size 1920x1080 --set mesh_tier=2,mat_tier=2,optics_tier=2  # 4080S Ultra 1080p
loft profile <scene.loft> --frames 300 --size 2560x1440 --set mesh_tier=2,mat_tier=2,optics_tier=2  # 4080S Ultra 1440p (flagship)
loft profile <scene.loft> --frames 300 --size 3840x2160 --set mesh_tier=2,mat_tier=2,optics_tier=2  # 4080S 4K Max
```

Each capture records: **adapter name, resolution, exact `(MESH, MAT, OPTICS)`, cold load ms, resident + peak VRAM MiB, `p50 / p95 / p99` frame ms, `contended` flag, RGBA `SHA-256`, Shannon entropy (`bits`), Laplacian variance, Sobel energy, and blind Opus audit score.**
