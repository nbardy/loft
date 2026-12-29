# Audit 01 — `out/tier_pyramid_v1/` Baseline & Binary Table Inventory

**Auditor:** Helium-H01 (read-only on code; 0 code edits)
**Target Inspected:** `/Users/nicholasbardy/git/loft/out/tier_pyramid_v1/`
**Cross-Checked Notes:** `agent_notes/2026-12-28_tier_pyramid_vertical_slice/{00_CONTRACT_AND_COORDINATES,03_tier3_skin_eye_optics_notes,04_tier3_hair_integration_notes,05_SIDE_BY_SIDE_REPORT}.md`

> **CRITICAL FINDING — All 16 `.bin` tables are ABSENT from disk.**
> `out/tier_pyramid_v1/` currently holds **63 files (17,061,945 bytes / 16.27 MiB)** and **0 `.bin` files**. A workspace-wide search of `out/` (`rg --files out/`) also found none of the 12 runtime tables (`Ogrenci*`, `MeshTier*`, `FacetTier*`, `CorneaCausticLUT`, `HairRootMap`, `HairStrands`, `HairBind`) or the 4 compact proof archives (`Tier1SculptDelta_s*.bin`, `OgrenciCompact_s*.bin`). All four Python builder scripts remain intact, and exact byte counts, row capacities, and SHA-256 hashes are preserved in the manifests and coordination notes. Any Wave 2 rebuild or re-render of `tier_pyramid_compare.loft` must regenerate the binaries first.

---

## 1. Complete On-Disk File Inventory (`63` files, `17,061,945` bytes / `16.27 MiB`)

### `tier1_geom/` (8 files)
| Bytes | Lines | File |
|---:|---:|---|
| 40,231 | 867 | `tier1_geom/build_tier1_geom.py` |
| 34,674 | 1,481 | `tier1_geom/tier1_manifest.json` |
| 0 | — | `tier1_geom/.budget/budget.guard` |
| 7,204 | — | `tier1_geom/.budget/events.jsonl` |
| 110 | 1 | `tier1_geom/.budget/policy.json` |
| 1 | — | `tier1_geom/.budget/seq` |
| 0 | — | `tier1_geom/.budget/slot.light` |
| 96 | — | `tier1_geom/.budget/slot.light.info` |

### `tier2_tables/` (14 files)
| Bytes | Lines | File |
|---:|---:|---|
| 1,072 | — | `tier2_tables/LICENSE.Nobody` |
| 8,488 | 197 | `tier2_tables/bake_cpu.py` |
| 37,454 | 729 | `tier2_tables/distill_portrait_table.py` |
| 3,847 | 90 | `tier2_tables/test_tier2_unpack.wgsl` |
| 39,191 | 1,541 | `tier2_tables/tier2_manifest.json` |
| 9,210 | 192 | `tier2_tables/tier2_ogrenci.wgsl` |
| 504,612 | — | `tier2_tables/tier2_registration.webp` (VP8, `1792×1792`) |
| 189,018 | — | `tier2_tables/tier2_uv_preview.webp` (VP8, `2048×2048`) |
| 0 | — | `tier2_tables/.budget/budget.guard` |
| 2,912 | — | `tier2_tables/.budget/events.jsonl` |
| 110 | 1 | `tier2_tables/.budget/policy.json` |
| 1 | — | `tier2_tables/.budget/seq` |
| 0 | — | `tier2_tables/.budget/slot.light` |
| 96 | — | `tier2_tables/.budget/slot.light.info` |

### `tier3_optics/` (6 files)
| Bytes | Lines | File |
|---:|---:|---|
| 1,072 | — | `tier3_optics/LICENSE.Nobody` |
| 9,928 | 217 | `tier3_optics/bake_cornea_caustic_lut.py` |
| 29,270 | — | `tier3_optics/cornea_caustic_lut_preview.webp` (VP8, `1120×516`) |
| 1,973 | 40 | `tier3_optics/test_tier3_compile.wgsl` |
| 11,398 | 240 | `tier3_optics/tier3_caustic_eye.wgsl` |
| 10,183 | 221 | `tier3_optics/tier3_voronoi_skin.wgsl` |

### `tier3_hair_and_scene/` (4 files)
| Bytes | Lines | File |
|---:|---:|---|
| 21,473 | 460 | `tier3_hair_and_scene/build_tier3_hair.py` |
| 6,910 | 146 | `tier3_hair_and_scene/tier3_hair_k3.wgsl` |
| 3,161 | 53 | `tier3_hair_and_scene/tier_pyramid_compare.loft` |
| 20,343 | 481 | `tier3_hair_and_scene/tier_pyramid_compare.wgsl` |

### `logs/` (8 files)
| Bytes | Lines | File |
|---:|---:|---|
| 412,669 | — | `logs/worker1.log` |
| 1,111 | 20 | `logs/worker1_last.md` |
| 359,576 | — | `logs/worker2.log` |
| 1,302 | 21 | `logs/worker2_last.md` |
| 479,694 | — | `logs/worker3.log` |
| 1,300 | 21 | `logs/worker3_last.md` |
| 781,870 | — | `logs/worker4.log` |
| 1,266 | 22 | `logs/worker4_last.md` |

### `metal_live/` (23 files — 16 PNGs, 3 WebPs, 4 profile JSONs)
All 16 PNGs are `1024 × 1024`, 8-bit/color RGBA, non-interlaced.

| Bytes | Lines | File | Dimensions / Notes |
|---:|---:|---|---|
| 253,070 | — | `metal_live/SIDE_BY_SIDE_1TO1_MACROS.webp` | VP8, `2108×1160` |
| 201,406 | — | `metal_live/SIDE_BY_SIDE_ELBA.webp` | VP8, `1316×1416` |
| 214,950 | — | `metal_live/SIDE_BY_SIDE_FAIR_58.webp` | VP8, `1316×1416` |
| 39,030 | 2,214 | `metal_live/prof_s0_t0.json` | Subject 0, `tier_mode=0` |
| 39,162 | 2,214 | `metal_live/prof_s0_t1.json` | Subject 0, `tier_mode=1` |
| 39,063 | 2,214 | `metal_live/prof_s1_t0.json` | Subject 1, `tier_mode=0` |
| 39,086 | 2,214 | `metal_live/prof_s1_t1.json` | Subject 1, `tier_mode=1` |
| 599,841 | — | `metal_live/s0_t0_eye.png` | `1024×1024` RGBA |
| 879,033 | — | `metal_live/s0_t0_hairline.png` | `1024×1024` RGBA |
| 704,326 | — | `metal_live/s0_t0_portrait.png` | `1024×1024` RGBA |
| 729,026 | — | `metal_live/s0_t0_smile.png` | `1024×1024` RGBA |
| 804,062 | — | `metal_live/s0_t1_eye.png` | `1024×1024` RGBA |
| 1,059,860 | — | `metal_live/s0_t1_hairline.png` | `1024×1024` RGBA |
| 807,339 | — | `metal_live/s0_t1_portrait.png` | `1024×1024` RGBA |
| 811,031 | — | `metal_live/s0_t1_smile.png` | `1024×1024` RGBA |
| 708,218 | — | `metal_live/s1_t0_eye.png` | `1024×1024` RGBA |
| 824,386 | — | `metal_live/s1_t0_hairline.png` | `1024×1024` RGBA |
| 755,737 | — | `metal_live/s1_t0_portrait.png` | `1024×1024` RGBA |
| 783,500 | — | `metal_live/s1_t0_smile.png` | `1024×1024` RGBA |
| 916,863 | — | `metal_live/s1_t1_eye.png` | `1024×1024` RGBA |
| 1,124,651 | — | `metal_live/s1_t1_hairline.png` | `1024×1024` RGBA |
| 843,811 | — | `metal_live/s1_t1_portrait.png` | `1024×1024` RGBA |
| 851,668 | — | `metal_live/s1_t1_smile.png` | `1024×1024` RGBA |

---

## 2. Binary Table ABI & Manifest Inventory (All 16 `.bin` Files Missing on Disk)

### A. 12 Runtime GPU Tables (`33,868,480` bytes / `32.2995 MiB` total)

Declared in `tier3_hair_and_scene/tier_pyramid_compare.loft:23-34`.

| Table Name | Row Type | Capacity (rows) | Expected Bytes | On Disk? | SHA-256 (from manifest/notes) | Source Path (`from:` in `.loft`) |
|---|---|---:|---:|---|---|---|
| `OgrenciGrid` | `Quad` (`v4`, 16 B) | 73,728 | 1,179,648 | **NO** | `4c1284510c48c5f2a9c6275c06330373f176cc450dace3e827a829b58e162443` | `../tier2_tables/OgrenciGrid.bin` |
| `OgrenciCreases` | `Quad` (`v4`, 16 B) | 32,768 | 524,288 | **NO** | `c6aa657f6688d9df86ae48e64abba62133552a36efad17d634c92e2d75091fd4` | `../tier2_tables/OgrenciCreases.bin` |
| `OgrenciSpots` | `Quad` (`v4`, 16 B) | 32,768 | 524,288 | **NO** | `141e7441e0a78c532da09bb4c32830a5c297e30ddca00b482500194decfba028` | `../tier2_tables/OgrenciSpots.bin` |
| `OgrenciTileBin` | `Word` (`u`, 4 B) | 557,056 | 2,228,224 | **NO** | `4e1e9e798f63fd21b98b9f6cfdc6c40dd9b898a58b1a47f754dcebe33c8030c8` | `../tier2_tables/OgrenciTileBin.bin` |
| `MeshTier0` | `Quad` (`v4`, 16 B) | 142,568 | 2,281,088 | **NO** | `a8e3035a639a07f349c9860124d95846d6fd02142f673b5e36ea92c1170b8ff0` | `../tier1_geom/MeshTier0.bin` |
| `FacetTier0` | `Quad` (`v4`, 16 B) | 105,972 | 1,695,552 | **NO** | `45b057c154a06531630fa9f9b9cf3de74f8e8fb261b21d437c9622f583a0d3e0` | `../tier1_geom/FacetTier0.bin` |
| `MeshTier1` | `Quad` (`v4`, 16 B) | 576,000 | 9,216,000 | **NO** | `0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051` | `../tier1_geom/MeshTier1.bin` |
| `FacetTier1` | `Quad` (`v4`, 16 B) | 423,888 | 6,782,208 | **NO** | `838af7b0b92f09e455f6232c18086daedab2224cb51644f388794b94dd82c096` | `../tier1_geom/FacetTier1.bin` |
| `CorneaCausticLUT` | `Quad` (`v4`, 16 B) | 65,536 | 1,048,576 | **NO** | `249c44f8c333b01f801a97199abe66f0e69e69e2f85986377bb19e37db8bbf46` | `../tier3_optics/CorneaCausticLUT.bin` |
| `HairRootMap` | `Quad` (`v4`, 16 B) | 131,072 | 2,097,152 | **NO** | `6a3bd33d403d795d32f404f5aedf327d20b2d980db6f812b4cff864901bc532b` | `HairRootMap.bin` |
| `HairStrands` | `Quad` (`v4`, 16 B) | 294,912 | 4,718,592 | **NO** | `03351b691598ebe1b5c489a6ee8857955ad8088488a8caf50c67e9ed48dacad6` | `HairStrands.bin` |
| `HairBind` | `Word` (`u`, 4 B) | 393,216 | 1,572,864 | **NO** | `289b06da2755a3ef336195cac1e00959c9fb6137cc15c4c3d2360d647d42faf5` | `HairBind.bin` |

*Layout breakdown:*
- `MeshTier0`: `2 subj × 17,821 verts × 4 rows` (`mesh_row_stride = 71,284`, `padding = 0`). `FacetTier0`: `35,324 tris × 3 corners`.
- `MeshTier1`: `2 subj × 72,000 padded verts × 4 rows` (`70,956` active verts, `1,044` padded, `mesh_row_stride = 288,000`). `FacetTier1`: `141,296 tris × 3 corners`.
- `OgrenciGrid`: `2 subj × 4 layers × 96 × 96` (`subj` stride `36,864`, layer stride `9,216`).
- `OgrenciCreases` / `OgrenciSpots`: `2 subj × 8,192 atoms × 2 rows` (`subj` stride `16,384`).
- `OgrenciTileBin`: `2 subj × 278,528 words` (`64×64` tile header = `16,384` words + crease list `131,072` + spot list `131,072`).
- `CorneaCausticLUT`: `64 (r_norm) × 64 (phi) × 16 (cos_theta_l)`, index `(lz*64 + iy)*64 + ix`.
- `HairStrands`: `2 subj × 24,576 strands × 6 rows` (`subj` stride `147,456`).
- `HairRootMap`: `2 subj × 256 × 256`.
- `HairBind`: `2 subj × 2 tiers × 24,576 strands × 4 words` (`subj` stride `49,152` strands, tier1 offset `24,576` strands).

### B. 4 Compact Proof Archives (`856,002` bytes / `835.94 KiB` total; `428,001` B / `417.97 KiB` per subject)

| File | Bytes | On Disk? | SHA-256 (from manifest) | Source |
|---|---:|---|---|---|
| `Tier1SculptDelta_s0.bin` | 149,253 | **NO** | `e49964a685b232cb07d0e2938d268657164db8eb23da4effddf283ceaf0aae85` | `tier1_manifest.json` |
| `Tier1SculptDelta_s1.bin` | 149,253 | **NO** | `b742a586dafb9c50a85ebfb121689c8b6b04e68ccaea2f8bbcb219ee85e596ac` | `tier1_manifest.json` |
| `OgrenciCompact_s0.bin` | 278,748 | **NO** | `4a89ce61de5a4a1ed786dcdf376c127f6b7af1982219ed754e1e7764b72eef26` | `tier2_manifest.json` (`OGRENCI1`: 220 B header + 147,456 B grid + 131,072 B atoms) |
| `OgrenciCompact_s1.bin` | 278,748 | **NO** | `fd55a57425f9330b4e465d4372afe6ce16bf5781c04d67b093f57308e87b2740` | `tier2_manifest.json` |

---

## 3. Complete Struct Inventory (Every `.loft` and `.wgsl` File)

| File | Line | Struct Definition |
|---|---:|---|
| `tier3_hair_and_scene/tier_pyramid_compare.loft` | 10 | `struct Quad { v: v4 }` |
| `tier3_hair_and_scene/tier_pyramid_compare.loft` | 11 | `struct Word { v: u }` |
| `tier2_tables/test_tier2_unpack.wgsl` | 10 | `struct Tier2Bake { @location(0) Tier2Albedo: vec4f, @location(1) Tier2Relief: vec4f }` |
| `tier3_optics/tier3_caustic_eye.wgsl` | 26 | `struct T3EyeSurface { p: vec3f, n: vec3f }` |
| `tier3_hair_and_scene/tier3_hair_k3.wgsl` | 121 | `struct KilLayers { @location(0) weighted: vec4f, @location(1) tau: vec4f }` |
| `tier3_hair_and_scene/tier_pyramid_compare.wgsl` | 113 | `struct Surface { @builtin(position) clip: vec4f, @location(0) p: vec3f, @location(1) rest: vec3f, @location(2) normal_ao: vec4f, @location(3) tangent: vec4f, @location(4) uv_strain_lip: vec4f, @location(5) @interpolate(flat) ids: vec2u, @location(6) rotation: vec4f }` |
| `tier3_hair_and_scene/tier_pyramid_compare.wgsl` | 169 | `struct Pigment { chroma: vec4f, slope: vec2f, dome_oil: vec4f }` |
| `tier3_hair_and_scene/tier_pyramid_compare.wgsl` | 228 | `struct PortraitPlates { @location(0) diffuse: vec4f, @location(1) specular: vec4f, @location(2) clear_accum: vec4f, @location(3) clear_tau: vec4f }` |
| `tier3_hair_and_scene/tier_pyramid_compare.wgsl` | 309 | `struct Attachment { p: vec3f, normal: vec3f }` |
| `tier3_hair_and_scene/tier_pyramid_compare.wgsl` | 326 | `struct Ribbon { @builtin(position) clip: vec4f, @location(0) coords: vec4f, @location(1) radii: vec2f, @location(2) fiber: vec4f, @location(3) normal: vec3f, @location(4) tangent_a: vec3f, @location(5) tangent_b: vec3f, @location(6) p0: vec3f, @location(7) dp: vec3f }` |

*(Pure library modules `tier2_ogrenci.wgsl` and `tier3_voronoi_skin.wgsl` define zero structs and zero bindings.)*

---

## 4. Binding Slot Map & Render Targets

### Group 0 (Uniforms / Params)
Declared in `tier2_tables/test_tier2_unpack.wgsl:4` (imported by `tier_pyramid_compare.wgsl:3`):
- `@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;`
  - Slots `0..2`: reserved for Loft lighting.
  - Slots `3..7` (alphabetical `param` order from `.loft:4-8`):
    - `[3].x`: `closeup` (`0..2`, default `0`)
    - `[4].x`: `expr` / `smile()` (`0..1`, default `0`)
    - `[5].x`: `subject` (`0..1`, default `0`)
    - `[6].x`: `tier_mode` / `full()` (`0..1`, default `1`)
    - `[7].x`: `yaw` (`-55..55`, default `17`)

### Group 1 (Read-Only Storage Tables)
| Group / Binding | WGSL Declaration | Source File & Line |
|---|---|---|
| `@group(1) @binding(0)` | `var<storage, read> OgrenciGrid: array<vec4f>;` | `test_tier2_unpack.wgsl:5` |
| `@group(1) @binding(1)` | `var<storage, read> OgrenciCreases: array<vec4f>;` | `test_tier2_unpack.wgsl:6` |
| `@group(1) @binding(2)` | `var<storage, read> OgrenciSpots: array<vec4f>;` | `test_tier2_unpack.wgsl:7` |
| `@group(1) @binding(3)` | `var<storage, read> OgrenciTileBin: array<u32>;` | `test_tier2_unpack.wgsl:8` |
| `@group(1) @binding(4)` | `var<storage, read> BaseMesh: array<vec4f>;` (`MeshTier0` alias) | `tier_pyramid_compare.wgsl:10` |
| `@group(1) @binding(5)` | `var<storage, read> BaseFacets: array<vec4f>;` (`FacetTier0` alias) | `tier_pyramid_compare.wgsl:11` |
| `@group(1) @binding(6)` | `var<storage, read> SculptMesh: array<vec4f>;` (`MeshTier1` alias) | `tier_pyramid_compare.wgsl:12` |
| `@group(1) @binding(7)` | `var<storage, read> SculptFacets: array<vec4f>;` (`FacetTier1` alias) | `tier_pyramid_compare.wgsl:13` |
| `@group(1) @binding(8)` | `var<storage, read> CorneaCausticLUT: array<vec4f>;` | `tier_pyramid_compare.wgsl:14` (also `test_tier3_compile.wgsl:5`) |
| `@group(1) @binding(9)` | `var<storage, read> HairRootMap: array<vec4f>;` | `tier_pyramid_compare.wgsl:15` |
| `@group(1) @binding(10)` | `var<storage, read> HairStrands: array<vec4f>;` | `tier_pyramid_compare.wgsl:16` |
| `@group(1) @binding(11)` | `var<storage, read> HairBind: array<u32>;` | `tier_pyramid_compare.wgsl:17` |

### Group 3 (Render Target Textures, all `1024×1024`)
Declared in `tier_pyramid_compare.loft:13-20` and `tier_pyramid_compare.wgsl:19-26`:
| Group / Binding | Target Name | Format | WGSL Type |
|---|---|---|---|
| `@group(3) @binding(0)` | `Tier2Albedo` | `rgba16f` | `texture_2d<f32>` |
| `@group(3) @binding(1)` | `Tier2Relief` | `rgba16f` | `texture_2d<f32>` |
| `@group(3) @binding(2)` | `KeyZ` | `depth32f` | `texture_depth_2d` |
| `@group(3) @binding(3)` | `Plate` | `rgba16f` | `texture_2d<f32>` |
| `@group(3) @binding(4)` | `SpecPlate` | `rgba16f` | `texture_2d<f32>` |
| `@group(3) @binding(5)` | `Z` | `depth32f` | `texture_depth_2d` |
| `@group(3) @binding(6)` | `HairAccum` | `rgba16f` | `texture_2d<f32>` |
| `@group(3) @binding(7)` | `HairTau` | `rgba16f` | `texture_2d<f32>` |

*(Note: `tier_pyramid_compare.loft:36-52` runs 5 passes: `bake_tier2` on `dirty(subject)`, `key_depth`, `head_pass`, `hair_pass` additive, `finish` → `Swapchain`.)*

---

## 5. Exact Code Audit — Requested Shader Lines

### A. `tier3_optics/tier3_voronoi_skin.wgsl`

#### 1. `t3_skin_footprint` (lines 21–24)
```wgsl
21: fn t3_skin_footprint(mm_per_pixel: f32, n_dot_v: f32) -> vec2f {
22:     let fp = abs(mm_per_pixel) / max(abs(n_dot_v), 0.15);
23:     return 1.0 - smoothstep(vec2f(0.075, 0.047), vec2f(0.225, 0.125), vec2f(fp));
24: }
```
Called at `tier_pyramid_compare.wgsl:267` as `skin::t3_skin_footprint(crop().w/512.0, dot(N,V))`. Computed gains:
- `closeup=0` portrait (`half_height=158`, `0.308594 mm/px`): `aa = (0.0000, 0.0000)` at ALL `n_dot_v` (because `fp >= 0.308594 > 0.225`). At line 95 (`if (dome_amp_mm <= 0.0) { return vec4f(0.0, 0.0, 1.0, 0.0); }`), `t3_voronoi_skin_domes` early-outs, dropping **both** dome normals AND roughness delta `domes.w` AND cavity `ao` to zero (no Toksvig/LEAN variance preservation).
- `closeup=1` eye macro (`half_height=44`, `0.085938 mm/px`): `ndv=1.0 → (0.9848, 0.5012)`, `ndv=0.5 → (0.2875, 0.0000)`, `ndv=0.25 → (0.0000, 0.0000)`.
- `closeup=2` hairline macro (`half_height=58`, `0.113281 mm/px`): `ndv=1.0 → (0.8379, 0.0609)`, `ndv=0.5 → (0.0000, 0.0000)`, `ndv=0.25 → (0.0000, 0.0000)`.

#### 2. `r^4` (line 124, inside `t3_skin_ggx`, lines 120–129)
```wgsl
120: fn t3_skin_ggx(n: vec3f, v: vec3f, l: vec3f, h: vec3f, r: f32) -> f32 {
121:     let nl = saturate(dot(n, l));
122:     let nv = saturate(dot(n, v));
123:     let nh = saturate(dot(n, h));
124:     let a2 = r * r * r * r + 0.0036;
125:     let d = 1.0 + nh * nh * (a2 - 1.0);
126:     let g = nl * sqrt(a2 + (1.0 - a2) * nv * nv)
127:           + nv * sqrt(a2 + (1.0 - a2) * nl * nl);
128:     return smoothstep(0.0, 0.065, nv) * nl * a2 / max(1e-9, 6.28318531 * d * d * g);
129: }
```
- The `+ 0.0036` (`0.06²`) finite-source-width floor lifts effective sharp roughness from `r = 0.22` (`r⁴ = 0.002343`) to `a² = 0.005943` (`eff_r = 0.2776`), and from `r = 0.36` to `a² = 0.020396` (`eff_r = 0.3779`). Broad lobe: `r = 0.48 → eff_r = 0.4879`, `r = 0.65 → eff_r = 0.6533`.
- Also in `tier3_voronoi_skin.wgsl:155`: `let edge = pow(1.0 - nv, 4.0) + 0.32 * pow(1.0 - nl, 4.0);` (fuzz grazing term).
- Note in baseline `tier_pyramid_compare.wgsl:250`: `let gloss = pow(saturate(dot(N,unit(L+V))), 2.0/pow(base.w,4.0)-2.0);` (Tier 0 Blinn-Phong only).

#### 3. `t3_skin_wrap` (lines 184–187) and call sites (lines 196, 203–206)
```wgsl
184: fn t3_skin_wrap(nl: f32, radius_mm: f32) -> f32 {
185:     let w = radius_mm / (5.0 + radius_mm);
186:     return max(nl + w, 0.0) / ((1.0 + w) * (1.0 + w));
187: }
```
Called inside `t3_shade_skin_nobody` (`lines 189–221`):
```wgsl
195:     let blood = exp(clamp(ln_hemo, -5.521461, -1.897120)) / 0.02;
196:     let radius = vec3f(3.5, 1.2, 0.45) * pow(vec3f(blood), vec3f(-0.13, -0.37, -0.27));
...
203:     let wrap = (1.0 - a) * max(0.0, fine)
204:              + (a - b) * t3_skin_wrap(nl, 0.45)
205:              + (b - c) * t3_skin_wrap(nl, 1.20)
206:              + c * t3_skin_wrap(nl, 3.50);
```
- The spherical integral of `max(nl + w, 0) / (1 + w)²` equals `π`, preserving total diffuse energy.
- **Note:** `t3_skin_wrap` receives fixed scalar radii `0.45`, `1.20`, `3.50` even though `radius` at line 196 adapts to `blood` (so `a, b, c` and `through` respond to hemoglobin while the wrap kernel widths do not).

---

### B. `tier3_optics/tier3_caustic_eye.wgsl` — Exact Lines for `key_vis`

Function `t3_shade_eye_nobody` spans lines `193–240`:
```wgsl
193: fn t3_shade_eye_nobody(
194:     P_local_mm: vec3f, N_local: vec3f, V_local: vec3f, L_key_local: vec3f,
195:     key_col: vec3f, key_vis: f32, caustic_rgb: vec3f, iris_col_base: vec3f,
196:     subj: u32, lid_ao: f32
197: ) -> vec3f {
...
206:     let key = max(key_col, vec3f(0.0)) * saturate(key_vis);
...
215:         tissue = white * (ambient + key * saturate((dot(n, l) + 0.22) / 1.22) / 3.14159265);
...
223:         let lit = stroma * (ambient + key * (direct + root) / 3.14159265);
...
234:     let reflection = (0.18 + 0.82 * aperture) * key * (14.0 * box + 2.4 * rim * vec3f(0.78, 0.90, 1.0))
235:                    + ambient * (0.25 + 0.45 * saturate(r.y));
...
239:     return lid * (1.0 - q.w) * tissue + saturate(lid_ao) * (q.w * reflection + 0.14 * tear * key);
240: }
```
- Because `key_vis` is multiplied into `key` at line 206, **every** direct term on the eye is gated by `saturate(key_vis)`:
  - Sclera diffuse (line 215), iris caustic + root glow (line 223), primary softbox `14.0 * box` **AND** the secondary rim softbox `2.4 * rim * vec3f(0.78, 0.90, 1.0)` (line 234), and the lower-lid tear meniscus `0.14 * tear * key` (line 239).
  - There is no independent unshadowed `rim_col` parameter; when an eye falls in key shadow (`key_vis → 0`), both studio catchlights vanish leaving only `ambient = vec3f(0.075, 0.082, 0.092)` (line 207).
  - Caller `tier_pyramid_compare.wgsl:225` also applies `let lid = 1.0 - 0.42*smoothstep(0.5,3.7,P.y);`, which attenuates `reflection` and `tear` via `saturate(lid_ao)` at line 239.

---

## 6. Exact Apple M4 (Metal) Profiling Timings

All 4 profiles (`metal_live/prof_*.json`): `adapter = "Apple M4 (Metal)"`, `precision = "f32 (requested)"`, `hardware_ray_query = false`, `60` measured frames (`serial` `15..74`, `4` timed GPU passes per frame; `bake_tier2` is `on dirty(subject)` and did not execute during steady-state).

### Total Frame & Control Measurements (`ms`)
| Profile | `contended` | `ctrl p50` | `ctrl p95` | `load before` | `load after` | `min` | `p50` | `mean` | `p95 (lin)` | `p95 (nr)` | `max` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `prof_s0_t0.json` | `false` | 0.064291 | 0.085958 | 0.980834 | 0.942333 | 2.866500 | **3.263708** | 3.329833 | 4.099335 | 4.200708 | 4.317125 |
| `prof_s0_t1.json` | `false` | 0.077541 | 0.084791 | 1.073833 | 1.076667 | 7.106458 | **7.846480** | 19.575772 | 75.799896 | 111.919291 | 186.426917 |
| `prof_s1_t0.json` | `false` | 0.680167 | 22.215500 | 0.942375 | 0.801917 | 2.901916 | **3.294208** | 3.407013 | 4.335566 | 4.394625 | 4.645292 |
| `prof_s1_t1.json` | `true` | 0.077250 | 0.085583 | 0.943458 | 1.250333 | 6.994584 | **8.067646** | 20.561858 | 53.699036 | 70.677000 | 334.586708 |

*Late-burst spike frames (`gpu_frame_ms > 15 ms`):*
- `prof_s0_t0.json`: none (`0/60`).
- `prof_s1_t0.json`: none (`0/60`), though `control_p50_ms = 0.680167` / `control_p95_ms = 22.2155`.
- `prof_s0_t1.json` (`10/60`): `[(46, 18.879), (49, 24.561), (51, 72.992), (52, 73.899), (53, 50.049), (54, 45.178), (55, 111.919), (56, 186.427), (57, 138.767), (58, 41.181)]`.
- `prof_s1_t1.json` (`9/60`): `[(45, 28.192), (46, 22.357), (47, 52.805), (48, 70.677), (49, 36.134), (50, 40.647), (51, 334.587), (52, 194.320), (53, 17.564)]`.

### Per-Pass Breakdown (`min` / `p50` / `mean` / `p95_lin` / `max`, `ms`)
| Profile | Pass | `min` | `p50` | `mean` | `p95 (lin)` | `max` |
|---|---|---:|---:|---:|---:|---:|
| `prof_s0_t0.json` | `key_depth` | 0.082459 | 0.091417 | 0.108678 | 0.111342 | 1.031375 |
| `prof_s0_t0.json` | `head_pass` | 0.713541 | 0.877313 | 0.939226 | 1.204412 | 2.005959 |
| `prof_s0_t0.json` | `hair_pass` | 1.533000 | 1.850625 | 1.920728 | 2.361253 | 2.865459 |
| `prof_s0_t0.json` | `finish` | 0.277250 | 0.340500 | 0.361201 | 0.408612 | 1.261417 |
| `prof_s0_t1.json` | `key_depth` | 0.300291 | 0.430354 | 2.284176 | 9.350373 | 39.968417 |
| `prof_s0_t1.json` | `head_pass` | 2.928125 | 3.610021 | 5.774278 | 20.324891 | 38.062958 |
| `prof_s0_t1.json` | `hair_pass` | 2.271083 | 2.614625 | 6.403292 | 14.424255 | 93.989458 |
| `prof_s0_t1.json` | `finish` | 1.056208 | 1.165126 | 5.114026 | 16.917921 | 90.950500 |
| `prof_s1_t0.json` | `key_depth` | 0.079458 | 0.093312 | 0.099176 | 0.117168 | 0.323042 |
| `prof_s1_t0.json` | `head_pass` | 0.718292 | 0.826813 | 0.899681 | 1.762850 | 2.145708 |
| `prof_s1_t0.json` | `hair_pass` | 1.620417 | 2.013834 | 2.058544 | 2.470175 | 3.104541 |
| `prof_s1_t0.json` | `finish` | 0.292792 | 0.338916 | 0.349613 | 0.379935 | 1.044917 |
| `prof_s1_t1.json` | `key_depth` | 0.296833 | 0.403605 | 1.124604 | 5.246502 | 9.948583 |
| `prof_s1_t1.json` | `head_pass` | 2.582333 | 3.219895 | 8.873987 | 19.513225 | 159.564541 |
| `prof_s1_t1.json` | `hair_pass` | 2.611792 | 3.163458 | 6.837206 | 16.922223 | 83.771875 |
| `prof_s1_t1.json` | `finish` | 0.914250 | 1.139000 | 3.726061 | 8.647771 | 90.457625 |

### Static Module Stats & Compiled Shader SHA-256 (identical across all 4 `prof_*.json`)
| Module | `wgsl_lines` | `alu_ops` | `transcend.` | `storage_ld` | `tex_sample` | `workgroup_B` | `loop_d` | `branches` | `shader_sha256` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `bake_tier2` | 322 | 279 | 5 | 15 | 0 | 0 | 2 | 11 | `0de6845d351da89e82f5811e0134d0897d1500ac1af26ccc7d79b1b65a8089ef` |
| `key_depth` | 119 | 29 | 5 | 8 | 0 | 0 | 0 | 4 | `f3912ee8f029f5e245d8a3928ffd16df5fa68acc0087b6857b8b3906be865136` |
| `head_pass` | 1,096 | 1,233 | 44 | 21 | 9 | 0 | 1 | 37 | `28ee038086f2706e665646b684ccf5574a00bebd8a56fa796a4164315f966cfa` |
| `hair_pass` | 392 | 398 | 34 | 17 | 2 | 0 | 0 | 12 | `4b52886efcaed4e575fef19fea2bc7a5509c382aa34573e45f964d8e1fd84efa` |
| `finish` | 246 | 119 | 4 | 2 | 8 | 0 | 2 | 13 | `40621c93eab6cca6d5ebd615b4e703be6d436725e2f0ac8e85c0a7b672f49dcd` |
