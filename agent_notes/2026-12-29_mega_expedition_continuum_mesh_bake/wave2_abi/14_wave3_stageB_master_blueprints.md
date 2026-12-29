# Wave 3 Stage-B Master Visual Blueprints (`14_wave3_stageB_master_blueprints.md`)

> **Author:** Neon-15 — Wave 3 Stage-B Master Visual Blueprint Architect  
> **Date:** 2026-12-29 · **Mode:** Read-only on code (`0 LOC` modified)  
> **Synthesized From:**  
> - [`00_WAVE2_MASTER_ABI.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/00_WAVE2_MASTER_ABI.md) (Frozen Wave 2 `stdlib/` ABI built by `Astra-W2-1..6`)  
> - [`12_why_fern_bank_looks_9_of_10.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/12_why_fern_bank_looks_9_of_10.md) (`fern_bank` 8.9/10 photographic visual DNA)  
> - [`13_fern_bank_rtx_perf_analysis.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/13_fern_bank_rtx_perf_analysis.md) (RTX 4080S perf proof: `12.58M` verts = `0.43 ms`; `< 4 ms` RTX / `< 14 ms` M4 Tier-2 budget)  
> - [`01_continuum_bark_implementation_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/01_continuum_bark_implementation_spec.md), [`02_ravine_85_rescue_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/02_ravine_85_rescue_spec.md), [`03_north_shore_85_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/03_north_shore_85_spec.md)  
> - [`06_code_math_forensics_audit.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_astra/06_code_math_forensics_audit.md) (Exact `fork 16`, `cam1` quad placement, `continuum_bark` tangent/derivative, and `rock 6` catches)  
> - [`07_loft_tier_syntax_verified.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/07_loft_tier_syntax_verified.md) (Compiler-verified `--set` + `stage0` + WGSL `override` rules)

---

## 0. Global Wave 3 Invariants & Performance/VRAM Master Summary

Both Wave 3 Stage-B builders (`Builder-NS` owning `scenes/north_shore_v7/`, `Builder-RAV` owning `scenes/ravine_loft/`) are **100% file-disjoint** and share these 8 hard non-negotiable gates:

1. **`0 LOC` in `crates/`** and **`0` breaking edits in `stdlib/`** (consume the frozen Wave 2 `stdlib/` ABI from `00_WAVE2_MASTER_ABI.md` read-only).
2. **`100% det: true`**, **`0 B` `var<workgroup>`**, **`0` atomics**, **`0` `{{...}}` holes**, **`<= 6` storage buffers per shader stage** across every pass.
3. **Granular CLI Tier Controls (NEVER use `build if` on `param`!):**
   ```loft
   param mesh_tier: u32 = 1 in 0..2
   param mat_tier: u32 = 1 in 0..2
   param optics_tier: u32 = 1 in 0..2
   ```
   Thread all three into every `use wgsl "..." override { MESH_TIER: mesh_tier, MAT_TIER: mat_tier, OPTICS_TIER: optics_tier }` and drive `table(..., capacity:)`, `dispatch(...)`, and `draw(..., vertices:)` via `stage0` `if ... else if ... else ...` expressions (so `--set mesh_tier=2 --set mat_tier=2 --set optics_tier=2` switches live with zero `.loft` edits). Keep all `target` extents as fixed literals or `view * 0.5`.
4. **Retire Legacy `Raw` / `Pigment` / `Relief` (`−10.80 MiB` VRAM, frees 2 `@group(3)` slots):** Both scenes migrate 100% onto Wave 2's `continuum_nature_pages/bake` (`Nature` at `@group(1) @binding(2)`) + `stream_sand()` (pure 5-octave Green's-theorem gravel) + `karst_solid_bake` (`KarstSolid` at `@group(1) @binding(3)` in Ravine). This immediately reclaims **`10.80 MiB`** and opens `@group(3)` bindings for `MirrorColor` / `MirrorZ` (`640×360`, `2.64 MiB`).
5. **Derivative Purity:** Compute `dpdx`/`dpdy` **ONLY** in uniform control flow at the top of `@fragment` entry points (or use `aniso_world_fp` / `aniso_from_tangents` which have `0` derivatives!). Zero `dpdx`/`dpdy`/`fwidth` in any `@compute` pass or `if`-branch.
6. **Overdraw & Pass Discipline (`13_fern_bank_rtx_perf_analysis.md`):**
   - Omit millimeter 3D moss tufts (`star_moss` / `bryophyte` / `fibres`) from `shadow_*` and `mirror_*` passes (zero visible loss; cuts shadow/mirror vertex load 3×).
   - Use `cull: back` on closed solid rock/trunk meshes in main and shadow passes; keep **`cull: none`** on all thin leaves AND on **every `mirror_*` pass** (Householder reflection `det(H) = -1` flips triangle winding!).
   - Run volumetric `moist_air` in half-res `Air: rgba16f 640x360` with bilateral depth-aware upsample in `finish_pass`.
7. **Filmic Display Unification:** Delete Narkowicz ACES in both scenes and use `stdlib/post/display.loft::agx_display` (or inline exact `agx_display` math in `finish_fs`).
8. **Write All Code First, Compile Rarely:** Complete all edits in one coherent pass before running `target/lab/loft check --offline --json --precision f32`, then render `cam=0,1,2` at `1280×720` via `tools/gpu_lock.sh`.

### Master VRAM & Frame-Time Budget Table (`1280×720`)

| Scene & Target Score | Tier 0 (`0/0/0`, M4-120) | **Tier 1 (`1/1/1`, Apple M4 Default)** | **Tier 2 (`2/2/2`, RTX 4080 Super Hero)** | Max Storage/Stage |
|---|---|---|---|---:|
| **Part A: `scenes/north_shore_v7/`** (`7.6 → 9.0/10`) | `55.44 MiB` · `~4.8 ms` M4 / `~1.3 ms` RTX | **`77.39 MiB`** · **`9.2–11.8 ms` M4** / `~2.0 ms` RTX | **`159.07 MiB`** · **`2.9–3.6 ms` RTX** (`~280+ FPS`) | **`3 / 6`** |
| **Part B: `scenes/ravine_loft/`** (`6.5 → 8.8/10`) | `58.12 MiB` · `~4.5 ms` M4 / `~1.2 ms` RTX | **`78.49 MiB`** · **`8.8–11.4 ms` M4** / `~1.9 ms` RTX | **`161.30 MiB`** · **`2.7–3.5 ms` RTX** (`~290+ FPS`) | **`4 / 6`** |
| *Reference: `scenes/fern_bank/`* (`8.9/10`) | — | *OOM/slow on M4 (`562 MiB`)* | *`562 MiB` · `24.49 ms` RTX (`40.8 FPS`)* | *`6 / 6` (patched)* |

*(Both Wave 3 scenes achieve **3.5× lower VRAM** and **~7× faster RTX frame time** than `fern_bank` while inheriting all 6 of its photographic mechanisms!)*

---
---

# PART A — `scenes/north_shore_v7/` → `9.0/10` PNW Old-Growth Cathedral Builder Prompt & Spec

> **Builder Role:** `Builder-NS` (Exclusive owner of `scenes/north_shore_v7/{north_shore_v7.loft, site_common.wgsl, planting.wgsl, world_passes.wgsl, water_and_finish.wgsl}`).  
> **Baseline:** `7.6/10` (`cam0 7.7 / cam1 7.4 / cam2 7.7`, RTX baseline `0.98 ms`).  
> **Target:** **`9.0/10` PNW Old-Growth Cathedral** across `cam0`, `cam1`, and `cam2`, at `<= 12.0 ms` M4 (Tier 1) and `<= 4.0 ms` RTX 4080 Super (Tier 2), `0 LOC` in `crates/`.

## A.1 Granular Tier Ladder (`--set mesh_tier=M --set mat_tier=T --set optics_tier=O`)

| Tier | `MAT_TIER` (`Nature` 4-slot pyramid) | `MESH_TIER` (Trunks, Shrine, Foliage, 3D Moss) | `OPTICS_TIER` (Mirror, Mist, Cuticle, AO) |
|---:|---|---|---|
| **`0`** | `256²` (`6.67 MiB`, `4.0 mm` bark / `3.0 mm` granite / `1.0 mm` moss) | `Flora 140,000`, `PlantInst 9,600` (`1,536` 3D moss tufts, mid compound ferns, curved cedar/redwood, 6-sided primary limbs) | Analytic `ns_sky` reflection (`mirror_*` skipped via `vertices: 3`), `8`-step `moist_air`, `8`-tap contact AO, `agx_display` |
| **`1`** *(M4 Default)* | **`512²`** (`26.67 MiB`, `2.0 mm` bark / `1.5 mm` granite / `0.5 mm` moss) | **`Flora 196,608`**, **`PlantInst 14,336`** (`4,096` 3-layer `star_moss`/`bryophyte`/`fibres` tufts incl. `160` shrine, `11`-frond serrated near ferns, `48` uphill clumps + `6` saplings) | **`640×360` `planar_mirror`** (terrain + sky + shrine lantern!), `16`-step shadow-mapped golden `moist_air`, `cuticle()` wet dew (`fp < 0.015`), `8+8` indirect contact AO |
| **`2`** *(RTX Hero)* | **`1024²`** (`106.67 MiB`, `1.0 mm` bark / `0.75 mm` granite / `0.25 mm` moss) | **`Flora 245,760`**, **`PlantInst 18,432`** (`8,192` 3-layer moss tufts w/ dense foreground boulder/log `fibres` halo, `2×6` hero serrated sword ferns) | **`640×360` `planar_mirror`** (terrain + hero botany + shrine + two-leg `moist_air`!), `24`-step golden `moist_air`, full `cuticle()` anisotropic GGX + Beer-Lambert, `16+16` dual-scale `87/276 mm` contact AO |

---

## A.2 Exact Binding Map & `north_shore_v7.loft` Schedule

### Storage & Texture Bindings (`site_common.wgsl` — MAX `3` Storage Buffers/Stage)
- **`@group(1)` Read-Only Storage:**
  - `b0`: `FloraRead: array<FloraVertex>`
  - `b1`: `InstRead: array<PlantPose>`
  - **`b2`: `Nature: array<ContinuumRow>`** *(provided automatically by `//@import "../../stdlib/materials/continuum_nature_pages.wgsl"` — DO NOT redeclare!)*
- **`@group(2)` Read-Write Storage:**
  - `b0`: `FloraWrite: array<FloraVertex>`
  - `b1`: `InstWrite: array<PlantPose>`
  - **`b2`: `NatureOut: array<ContinuumRow>`** *(inside `continuum_nature_bake.wgsl` only)*
- **`@group(3)` Textures & Sampler (`Raw`/`Pigment`/`Relief` RETIRED!):**
  - `b0`: `RestOut`, `b1`: `Rest`, `b2`: `VoxOut`, `b3`: `WaveOut`, `b4`: `Wave`, `b5`: `SunShadow`
  - **`b6`: `MirrorColor: texture_2d<f32>`** *(replaces retired `Pigment`!)*
  - **`b7`: `MirrorZ: texture_depth_2d`** *(replaces retired `Relief`!)*
  - `b8`: `Bounce`, `b9`: `Opening`, `b10`: `Linear`, `b11`: `Opaque`, `b12`: `WaterLayer`, `b13`: `FlowZ`, `b14`: `AirOut`, `b15`: `Air`

### Complete Copy-Pasteable `scenes/north_shore_v7/north_shore_v7.loft`
```loft
# SPDX-License-Identifier: Apache-2.0
param anim: f = 0 in 0..1
param cam: f = 0 in 0..2
param mesh_tier: u32 = 1 in 0..2
param mat_tier: u32 = 1 in 0..2
param optics_tier: u32 = 1 in 0..2

struct FloraRow { a: v4, b: v4 }
struct PlantRow { origin: v4, along: v4, up: v4 }
struct ContinuumRow { w0: u32, w1: u32, w2: u32, w3: u32, w4: u32 }

use wgsl "../../stdlib/materials/continuum_nature_bake.wgsl" as cnb override {
  MAT_TIER: mat_tier,
  CN_SLOTS: 4
}
use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi override {
  CG_SUN0_X: -0.46485723, CG_SUN0_Y: 0.7747654, CG_SUN0_Z: -0.4285398,
  CG_SUN1_X: -0.20,       CG_SUN1_Y: 0.89,      CG_SUN1_Z: -0.41,
  CG_SUN0_WEIGHT: 0.72,
  CG_BACKLIT_TRANS: 0.42
}
use wgsl "world_passes.wgsl" as s override {
  MESH_TIER: mesh_tier,
  MAT_TIER: mat_tier,
  OPTICS_TIER: optics_tier
}

target Rest: rgba32f 512x352
target Vox: rgba16f 384x480
target Coarse: rgba16f 192x120
target Exitant: rgba16f 384x480
target Bounce: rgba16f 384x480
target Opening: rgba16f 384x480
target Wave: rgba16f 256x512
target SunShadow: depth32f 1536x1536
target MirrorColor: rgba16f view * 0.5
target MirrorZ: depth32f view * 0.5
target WaterLayer: rgba16f view
target FlowZ: depth32f view
target Air: rgba16f 640x360

schedule Main {
  sampler(Linear, address: clamp)
  table(Nature, row: ContinuumRow, capacity: if mat_tier == 0 { 349524 } else if mat_tier == 1 { 1398100 } else { 5592404 })
  table(Flora, row: FloraRow, capacity: if mesh_tier == 0 { 140000 } else if mesh_tier == 1 { 196608 } else { 245760 })
  table(PlantInst, row: PlantRow, capacity: if mesh_tier == 0 { 9600 } else if mesh_tier == 1 { 14336 } else { 18432 })

  # --- ON LOAD ONE-TIME BAKES (0 ms/frame) ---
  pass nature_deposit on load writes [Nature as NatureOut] {
    dispatch(cnb::cn_deposit, v3(if mat_tier == 0 { 32 } else if mat_tier == 1 { 64 } else { 128 },
                                 if mat_tier == 0 { 32 } else if mat_tier == 1 { 64 } else { 128 }, 4))
  }
  pass nature_m1 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_1, if mat_tier == 0 { 1024 } else if mat_tier == 1 { 4096 } else { 16384 }) }
  pass nature_m2 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_2, if mat_tier == 0 { 256 }  else if mat_tier == 1 { 1024 } else { 4096 }) }
  pass nature_m3 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_3, if mat_tier == 0 { 64 }   else if mat_tier == 1 { 256 }  else { 1024 }) }
  pass nature_m4 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_4, if mat_tier == 0 { 16 }   else if mat_tier == 1 { 64 }   else { 256 }) }
  pass nature_m5 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_5, if mat_tier == 0 { 4 }    else if mat_tier == 1 { 16 }   else { 64 }) }
  pass nature_m6 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_6, if mat_tier == 0 { 1 }    else if mat_tier == 1 { 4 }    else { 16 }) }
  pass nature_m7 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_7, if mat_tier == 0 { 1 }    else if mat_tier == 1 { 1 }    else { 4 }) }
  pass nature_m8 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_8, 1) }
  pass nature_m9 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_9, 1) }
  pass nature_m10 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_10, 1) }

  pass rest_sites on load writes [Rest as RestOut] {
    dispatch(s::rest_cs, v3(32, 44, 1))
  }
  pass grow_flora on load reads [Rest] writes [Flora as FloraWrite, PlantInst as InstWrite] {
    dispatch(s::grow_flora, if mesh_tier == 0 { 2188 } else if mesh_tier == 1 { 3072 } else { 3840 })
  }
  pass inject on load reads [Rest, PlantInst as InstRead] writes [Vox as VoxOut] {
    dispatch(s::inject_cs, Vox)
  }
  pass reduce on load reads [Vox] writes [Coarse as CoarseOut] {
    dispatch(gi::cg_reduce, Coarse)
  }
  pass return_light on load reads [Vox, Coarse] writes [Exitant as ExitantOut] {
    dispatch(gi::cg_return_backlit, Exitant)
  }
  pass gather on load reads [Exitant] writes [Bounce as BounceOut, Opening as OpeningOut] {
    dispatch(gi::cg_gather, Bounce)
  }

  # --- PER-FRAME PASSES ---
  pass waves writes [Wave as WaveOut] {
    dispatch(s::wave_cs, Wave)
  }
  pass shadow_terrain reads [Rest] writes [SunShadow] {
    draw(s::solid_shadow_vs, s::depth_fs, vertices: 484032, cull: back, blend: opaque)
  }
  pass shadow_botany reads [Flora as FloraRead, PlantInst as InstRead] writes [SunShadow] {
    # Excludes 3D moss tufts (tuft instances live at the tail of PlantInst); applies cutout on organ 1/9/10!
    draw(s::leaf_shadow_vs, s::leaf_shadow_fs, vertices: if mesh_tier == 0 { 1850000 } else if mesh_tier == 1 { 2350000 } else { 2650000 }, cull: none, blend: opaque)
  }
  # Half-res 640x360 planar mirror (cull: none mandatory for det(H) = -1; skipped at optics_tier == 0 via 3 verts)
  pass mirror_sky reads [FrameUniform] writes [MirrorColor] {
    draw(s::screen_vs, s::mirror_sky_fs, vertices: 3, cull: none, blend: opaque)
  }
  pass mirror_terrain reads [FrameUniform, Rest, Nature, SunShadow, Bounce, Opening, Wave, Linear] writes [MirrorColor, MirrorZ] {
    draw(s::mirror_solid_vs, s::mirror_solid_fs, vertices: if optics_tier == 0 { 3 } else { 485472 }, cull: none, blend: opaque)
  }
  pass mirror_botany reads [FrameUniform, Flora as FloraRead, PlantInst as InstRead, SunShadow, Bounce, Opening, Linear] writes [MirrorColor, MirrorZ] {
    draw(s::mirror_leaf_vs, s::mirror_leaf_fs, vertices: if optics_tier <= 1 { 3 } else { 2350000 }, cull: none, blend: opaque)
  }

  pass sky reads [FrameUniform] writes [ColorHdr] {
    draw(s::screen_vs, s::sky_fs, vertices: 3, cull: none, blend: opaque)
  }
  pass terrain_pass reads [FrameUniform, Rest, Nature, SunShadow, Bounce, Opening, Wave, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::solid_vs, s::solid_fs, vertices: 485472, cull: back, blend: opaque)
  }
  pass botany_pass reads [FrameUniform, Flora as FloraRead, PlantInst as InstRead, Nature, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::leaf_vs, s::leaf_fs, vertices: if mesh_tier == 0 { 2250000 } else if mesh_tier == 1 { 3380000 } else { 4450000 }, cull: none, blend: opaque)
  }
  pass water_pass reads [FrameUniform, Rest, ColorHdr as Opaque, MirrorColor, MirrorZ, Wave, SunShadow, Bounce, Opening, Linear] writes [WaterLayer, FlowZ] {
    draw(s::water_vs, s::water_fs, vertices: 110160, cull: none, blend: opaque)
  }
  pass waterfall_pass reads [FrameUniform, ColorHdr as Opaque, Wave, SunShadow] writes [WaterLayer, FlowZ] {
    draw(s::fall_vs, s::fall_fs, vertices: 12768, cull: none, blend: alpha)
  }
  pass mist_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, SunShadow, Bounce, Opening, Linear] writes [Air as AirOut] {
    dispatch(s::mist_cs, Air)
  }
  pass finish_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, SunShadow, Air] writes [Swapchain] {
    draw(s::screen_vs, s::finish_fs, vertices: 3, cull: none, blend: opaque)
  }
}
```
*(Exact `CHARTS` vertex math note: Verify `CHARTS[4]=96×48`, `CHARTS[5]=48×20`, `CHARTS[6]=48×32`, `CHARTS[8]=96×28` total pair counts in `site_common.wgsl` and lock `shadow_terrain` = `total_pairs_no_flame * 6` and `terrain_pass` = `total_pairs_with_flame * 6` so zero stray vertices ever draw. Verify `cnb::cn_reduce_1..10` dispatch counts match `ceil(4 * (N >> dst)^2 / 64)` or per-slot 3D dispatch in Wave 2's merged `continuum_nature_bake.wgsl`!)*

---

## A.3 Six Mandatory Visual Engineering Pillars (With Forensics Traps Eliminated!)

### Pillar NS-A: Photo-Matched Continuum Redwood/Cedar Bark (`k = 4, 5, 6`) + `96×48` Fluted Trunks
1. **Mesh Upgrade (`site_common.wgsl:CHARTS` + `world_passes.wgsl:timber_node`):**
   - Upgrade `CHARTS[4]` (4 hero redwoods) → `96 × 48`, `CHARTS[5]` (16 cedars) → `48 × 20`, `CHARTS[6]` (fallen nurse log) → `48 × 32`, `CHARTS[8]` (pagoda roof) → `96 × 28` inside `Rest: rgba32f 512x352`.
   - Call `redwood_fluted_bark_displacement(a, h, t.radius, id)` from `stdlib/botany/trunk_relief.wgsl` (`<= 22` cyc/rev vs `48`-cycle Nyquist, 5–7 buttress lobes, flat-topped anastomosing plates + V-clefts) with cubic basal clustering `s = v * (0.14 + 0.86 * v * v)` (`~14 cm` vertical spacing in `0–4 m`).
   - Smooth negative incision floor (`raw.x = max(raw.x, -0.45 * t.radius * (1.0 - 0.75 * s))`), delete barber-pole `cos(6u+0.28h)` vertex cavity on `k == 5u`, splinter distal cap of nurse log `k == 6u` (`0.24*cos(5a) + 0.14*sin(11a) + 0.08*cos(17a)`), and use local quarter-sector azimuthal finite differences (`δa = 0.25 * RS_TAU / f32(g.z)`) in `rest_cs` for crisp V-cleft shoulders + `0.28` `facet_normal` on `k == 4u` and `1.0` `facet_normal` on fractured snag/log caps.
2. **Continuous Metric UV & Exact `n × ax` Tangent Sign (CRITICAL `Astra-W1-6` CATCH!):**
   - Add `@location(6) metric: vec4f` to `SolidV`: `(period_m = RS_TAU * r_base, u_per_m = r_base / max(0.04, r_local), h_actual, cap_mask)`. Delete quantized `.512 * round(...)` at `world_passes.wgsl:353`. Use 4-point Simpson arc length on bowed `k == 6u`.
   - **CRITICAL SIGN CHECK (`06_code_math_forensics_audit.md` §3):** At North Shore azimuth `0` (outward `+X`, up `+Y`), increasing angle goes **`+Z`**. Therefore:
     ```wgsl
     let ax = rs_unit(f.axis);
     let cap_w = max(smoothstep(0.5, 0.9, f.metric.w), smoothstep(0.70, 0.92, abs(dot(n, ax))));
     if cap_w > 0.5 { /* planar concentric heartwood/sapwood end-grain */ }
     let tu = rs_unit(cross(n, ax));   // MUST be cross(n, ax), NOT cross(ax, n) which flips U!
     let tv = rs_unit(cross(tu, n));   // retains +V upward!
     ```
   - Compute `aniso_world_fp(cam.eye, cam.fwd, cam.right, cam.up, cam.tan_half_fov, cam.near_z, resolution(), p, n)` (zero `dpdx`/`dpdy`!) and pass `CnHit` + `CnStem` into `cn_bark(hit, stem)` → `cn_finish(...)` (using calibrated PNW bast `(0.135..0.245, 0.052..0.098, 0.022..0.041)` & silver-grey outer rind `(0.165..0.265)` — **zero mauve `B > G` bug!**).
   - Remap physical height before `ri_wet_shelf`: `let wet_h = clamp(0.5 + surf.height_m * 16.0, 0.0, 1.0);` (NEVER pass signed `height_m` directly!).
3. **Kill `0.0034` Triple-AO & Zero Dry-Shadow Relief (`06_code_math_forensics_audit.md` §3):**
   - **DELETE** `mix(0.71, 1.09, f.mask.y)` albedo multiply and **DO NOT** multiply `surf.ao * f.mask.y` a second time — pass unified `surf.ao` **once**!
   - Evaluate `cg_sample_biased(Bounce, Opening, Linear, p, n, 0.27)` (`27 cm` clears fluted trunk self-sampling!) and evaluate indirect light on **`n_ind = rs_unit(mix(n, surf.normal, 0.72))`** + `cg_sky_soft(gi, n_ind, 0.14)` + **`hp_lit_sheen`** dry cellulose grazing sky-sheen (`sheen_rgb = vec3f(0.16, 0.16, 0.15)`) so dry shaded trunks (`cam0 (130,170)` and `(655,130)`) show crisp directional ridge-vs-furrow catchlights even with `sun == 0`!
   - Add fragment-level basal moss collar (`h_ground < 1.8 m`), mid-trunk furrow crevice moss (`1.8–5.0 m`), capillary damp skirt (`h_ground < 0.45 m`), crustose lichen flecks, 2 curated hero healed knot whorls (`id=0` at `h=1.9m`, `id=16` at `h=2.2m`), and sloughing bleached heartwood strip on dorsal nurse log `k == 6u`.
   - Fix branch collars (`planting.wgsl`): inset along `-1.15 * r * rs_unit(skin.n)`, remove the `48%` diameter pinch at `path == 1u`, upgrade primary limbs to 6-sided hexagons via `rs_limb_n(..., 6u, ...)`, pack `r / 0.25` into `attr.z` (`0.98 mm` res), and shade `organ == 14u` using `g.z` rind/bast blend + perturbed `n` into `indirect()`.

### Pillar NS-B: Continuum Coastal Granite (`k = 1, 2, 3`) & Carved Pagoda Aji Shrine (`k = 7, 8, 9`)
1. **Creek Boulders (`k = 1, 2, 3`):**
   - Cut flat triangle faceting at `solid_vs:358` (`0.34 → 0.06`).
   - Call `cn_granite(hit, false, 0.58)` → `cn_finish(...)` (oblique finite-patch joints, gravity runoff lanes, aplite veins, reciprocal `w_proj` mica glints `surf.flake_n` / `surf.flake_area`, coastal slate grade `mix((.78,.85,.91), (1.02,1.06,1.10), grain3(3.1*p))`).
2. **Sculpted Pagoda Shrine (`k = 7, 8, 9`, `cam1` Hero):**
   - Import `stdlib/sdf/pagoda_roof.wgsl` (`k = 3.2`, `span = 0.56`, `rise = 0.285`, `turn = 0.088`) + `stdlib/sdf/fluted_lock.wgsl` into `world_passes.wgsl`.
   - In `rest_cs` (`CHARTS[8] = 96×28`): project roof rings onto `shrine_roof_sdf` (concave 4-hip pagoda + 45° diagonal hip ribs + `scroll_tip` corner volutes + 8-rib `fluted_lock` lotus finial) with 4-tap tetrahedron SDF normals and **`0.0` `facet_normal` on `k == 8u`** (`0.18` on `k == 7u`, `0.85` on `k == 9u` entasis posts).
   - Shade `k = 7, 8, 9` with `cn_granite(hit, true, 0.18)` (dressed bush-hammered **Aji granite**!) graded cool neutral `vec3f(0.86, 0.90, 0.93)` (`lum 0.145–0.165`) + `168/m` mineral fabric + off-rib crustose lichen + metallic **`BRONZE`** wick cup (`y > 0.527`, `f0 = (.21,.098,.033)`, `rough = 0.37`).
   - **KILL THE PINK PEDESTAL (`world_passes.wgsl:386-390`):** Replace red-heavy `(.810,.301,.062)` (`R/B = 13.1`) unoccluded waist bounce with localized gold-amber candle radiance:
     ```wgsl
     let bounce = 0.085 * spill * smoothstep(0.08, 0.18, -d.y) * (1.0 - smoothstep(0.26, 0.42, -d.y));
     let power = (direct + bounce) * flicker() * (1.0 - smoothstep(1.12, 2.40, sqrt(rr)));
     return vec3f(0.95, 0.52, 0.12) * power; // R/G = 1.83 -> neutral cream-gold on sill, cool Aji on waist!
     ```

### Pillar NS-C: 3-Layer 3D Bryophyte Moss Carpet (`fern_bank` Choice #1) + Upper-Right Slope Rescue
1. **3-Layer 3D Moss Prototypes in `Flora` / `PlantInst` (`planting.wgsl` + `stdlib/botany/understory.wgsl`):**
   - Replace `tuft()`'s single `rs_moss_leafy` with 3 prototype families stored cleanly in `Flora` (placed at the tail of `PlantInst` so `shadow_botany` & `mirror_botany` stop cleanly before tufts!):
     - **`star_moss_vertex`** (`192 v`, `6–17 mm` 6-leaf hero rosettes) on foreground boulders `0, 1, 2, 3, 15` facing `cam0`/`cam1`.
     - **`bryophyte_vertex`** (`252 v`, `12–36 mm`: `77%` upright rosettes + `19%` creeping feather shoots + `4%` amber fruiting capsules!) on boulders & mossy nurse log.
     - **`fibres`** (`18 v`, `4–15 mm` 3-phyllid grazing silhouette pile) along boulder crown rims, nurse log ridge, AND **`160` short `5–10 mm` tufts on the shrine plinth & recessed pagoda roof hips (`trim_mask < 0.35`)**!
   - Tier counts: `1,536` (T0) / **`4,096`** (T1) / **`8,192`** (T2).
2. **`fern_bank` Tip-to-Base AO + Olive-Gold Ramp + OpenPBR Zeltner LTC Velvet Sheen (`world_passes.wgsl:leaf_fs`, `organ == 11u`):**
   - Port `scenes/fern_bank/surface.wgsl:317-339` verbatim: `opening = smoothstep(0.041, 0.984, f.attr.w)`, root-to-tip occlusion `mix(0.261, 1.0, opening) * (0.746 + 0.254 * tone)`, olive-amber shift `mix((.713,.51,.31), (1.06,.855,.48), tone)` + warm bronze `ripe` tips + wet tip sheen `coat = 0.191 * opening`.
   - On solid moss cover (`cn_moss(hit, cover)` from `CN_SLOT_MOSS = 3u`), blend with warm olive-gold moisture ramp and apply **OpenPBR Zeltner LTC velvet sheen** (`sheen_scale = (.19, .18, .063) * velvet * op_zeltner_albedo(nv, 0.54)`).
3. **Kill the Bare Tan Upper-Right Slope (`cam0 (973,57)` & `cam1 (830,23)`):**
   - Darken `duff()` humus to cool redwood/hemlock peat `(.015,.011,.008)..(.044,.028,.016)` with far-field macro mottling alive out to `fp = 0.40 m`; raise terrain moss `retain[0] = 0.76 + 0.20 * smoothstep(2.0, 4.8, a.x)` and slow vertical drying `exp(-0.26 * h)`.
   - Fan upper right-bank limbs uphill (`tier >= 1u`) to cast dappled shadow over `x = 4.2..7.5 m`; add **`48` uphill fern/salal clumps** + **`6` uphill hemlock/cedar saplings** (`height 3.2..5.4 m`, keeping the lantern sightline open!).

### Pillar NS-D: Compound PNW Foliage (`compound_foliage.wgsl`) + `fork 16` Kite Kill + Anti-Dotting Stem Clamp + `cuticle.wgsl`
1. **Kill `fork 16`'s Giant Kite Polygons in `cam2` (`06_code_math_forensics_audit.md` §4):**
   - Replace `rs_cedar_spray` (1-quad inflated `rs_diamond × 1.74/2.52`) and `rs_fold` redwood with Wave 2's **`cf_cedar_spray`** (drooping 2×3 catenary fan-plumes, keeping exact 37-quad parity AND cleanly tagging lateral support stems as wood `organ == 15u` so cutout NEVER amputates support ribbons!) and **`cf_redwood_bough`** (`cf_cedar_scale_mask` / `cf_redwood_needle_mask` in BOTH `leaf_fs` and `leaf_shadow_fs`!).
   - Add `cam2` near-lens clearance (`dist_cam2 < 1.25 m` gently lifts hanging sprays out of the lens plane).
2. **Full-Width Serrated Sword Ferns (`teeth = 0.31`) & Gull-Wing Salal:**
   - Delete `NEAR_BLADE = 0.55` crush → `1.0`. Use **`cf_sword_frond(..., mid_tier)`** (`2×6` serrated `teeth = 0.31` near fronds, curved strip + `cf_fern_tooth_alpha` mid fronds), `11` golden-angle fronds/near clump (`12%` spent rust-brown), with shrine-pedestal deflection around boulder 0; use **`cf_salal_cane`** + analytic `cf_salal_midrib_grad` normal perturbation.
3. **Zero Dotted Stems (`cf_clamp_stem_width`):**
   - In `leaf_vs` ONLY (**NEVER in `leaf_shadow_vs`!**), call `cf_clamp_stem_width(p, n, axis, p_mate, organ, cam.eye, cam.fwd, cam.tan_half_fov, cam.near_z, resolution().y)` (`CF_STEM_MIN_PX = 0.75` → diameter `>= 1.50 px > √2`, guaranteeing zero pixel-center skips on 3-sided tubes!), and apply **`cf_stem_coverage_lift(rho, cov, ambient_fill)`** in `leaf_fs` so far twigs read as delicate atmospheric strands instead of black wires.
4. **Physical Cuticle & Anisotropic Leaf Optics (`cuticle.wgsl` + `fern_bank` Choice #6):**
   - Compute uniform-flow `dpdx`/`dpdy` tangents `(across, along)` at top of `leaf_fs`. Apply Beer-Lambert thickness transmission `0.52 * exp(-vec3f(7.7, 4.15, 11.8) * mm)` + `cuticle()` (`cu_areoles` + `cu_bead` wet dew droplets gated on `fp < 0.015` at `OPTICS_TIER >= 1`) + anisotropic Trowbridge-Reitz GGX (`aspect = 1.51` across vein axis).

### Pillar NS-E: Crystalline Emerald Creek (`stream_sand` + `sphere_occlusion` + `water_column` + `planar_mirror.wgsl`)
1. **Submerged Gravel & Cobble Grounding:**
   - In `substrate (k == 0u)` for `sediment > 0`, call **`stream_sand(f.p, n, h, fp, 17u)`** (`stdlib/materials/stream_sand.wgsl`, 5-octave Green's-theorem faceted quartz/basalt chips `1.23–124 mm`) cooled slightly for PNW coastal granite gravel (`mix(body, body * vec3f(.72,.76,.82), 0.45)`).
   - Replace `ri_contact_ao` with exact analytical **`sphere_occlusion`** (`stdlib/lighting/sphere_occlusion.wgsl`) over nearby cobbles and boulders.
2. **Clear Water Column, Dispersive Ripples & Planar Shrine Reflection:**
   - Replace shared high-freq wave `warp` in `wave_cs` with 6 dispersive octaves (`k_max = 22.9 rad/m`, independent per-octave phase drift) + soft `w_grad = w.grad / (1.0 + 1.4 * length(w.grad))` to eliminate `cam2` fingerprint swirls & `cam1` speckle.
   - Replace milky `0.049` scatter floor in `transmit()` with **`water_column()`** (`EXTINCTION = vec3f(1.35, 0.78, 1.48)`, `DOWNWELLING = vec3f(0.62, 0.34, 0.68)`, scatter floor `vec3f(0.005, 0.016, 0.014)`) + `WATER_IOR²` (`1.777`) radiance conservation + Wave 2's fixed `ri_caustic` (neutral `1.0` fallback).
   - Wire **`stdlib/render/planar_mirror.wgsl`** (`pm_plane_slope_z(-0.022, 0.08)` matching creek grade, `pm_mirror_cam`, `pm_project_oblique`, `pm_sample_mirror`, `pm_two_leg_composite`) into `water_fs` (`OPTICS_TIER >= 1`) so the carved stone shrine, glowing amber lantern flame, and mossy redwood boles reflect cleanly and ripple-faithfully in the emerald creek!

### Pillar NS-F: `agx_display` + Shadow-Mapped Golden `moist_air` Canopy Shafts + Dual-Scale Indirect Contact AO
1. **Golden Canopy-Gap Mist (`water_and_finish.wgsl:mist_cs`):**
   - Replace cool blue scatter `(.59,.78,1.04)` with `fern_bank`'s `moist_air` HG forward phase (`g = 0.53`), warm solar tint `NS_SUN_COL * phase * shadow(p, vec3f(0))`, and canopy-gap plume boost `smoothstep(2.2, 0.4, gap(p))` (`8 / 16 / 24` steps for `OPTICS_TIER = 0 / 1 / 2` in `Air: 640×360`).
2. **Dual-Scale Indirect-Only Horizon Contact AO + `agx_display` (`finish_fs`):**
   - Add `fern_bank/water.wgsl:76-111` `contact()` AO (`87 mm` tight contact + `276 mm` boulder/shrine crevice radius; `8` / `8+8` / `16+16` taps by `OPTICS_TIER`), applied strictly to indirect/shadow luminance so sunlit highlights never gray out.
   - Delete Narkowicz ACES (`water_and_finish.wgsl:319-320`) and finish with **`agx_display(rgb * exp2(0.25))`** (`stdlib/post/display.loft`) — creamy golden lantern core & sunlit mist, velvety olive greens, deep uncrushed shadows!

## A.4 North Shore `9.0/10` Acceptance Checklist
- `cam0`: Photo-real silver-rind/cinnamon-bast `96×48` fluted redwoods readable even in shade (`(130,170)`, `(655,130)`), zero bare upper-right tan slope, faceted emerald creek bed, golden mist shafts, mossy boulders with granite joints & mica glints.
- `cam1`: Carved concave 4-hip pagoda Aji granite shrine (`0` quad faceting, `0` pink pedestal wash!), warm gold-amber firebox + metallic bronze wick, `160` short moss tufts on eaves/plinth, velvety olive-gold 3D moss cushions on boulders, full-width serrated sword ferns.
- `cam2`: Zero `fork 16` diamond kites, zero dotted sub-pixel twigs (verified across a half-pixel camera nudge), rippling planar creek reflection without dark swirls or speckle.
- Perf & Integrity: `0 LOC` `crates/`, `100% det: true`, `0 B` shmem, `<= 3` storage/stage, `White > 97% <= 0.2%`, M4 Tier 1 `<= 12.0 ms`, RTX Tier 2 `<= 4.0 ms`.

---
---

# PART B — `scenes/ravine_loft/` → `8.8/10` Compact Real-Time Karst Gorge Builder Prompt & Spec

> **Builder Role:** `Builder-RAV` (Exclusive owner of `scenes/ravine_loft/{ravine_loft.loft, ravine_loft.wgsl, ravine_common.wgsl, ravine_gorge.wgsl, ravine_botany.wgsl, understory.wgsl, ravine_water_and_post.wgsl}` + new `scenes/ravine_loft/ravine_proc_botany.wgsl`).  
> **Baseline:** `6.5/10` (`cam0 6.7 / cam1 5.9 / cam2 6.5`, RTX baseline `0.80 ms`).  
> **Target:** **`8.8/10` Compact Real-Time Karst Gorge** (`fern_bank`'s 8.9/10 photographic look at **`3.5×` lower VRAM** and **`~7.5×` faster RTX speed**!) at `<= 12.0 ms` M4 (Tier 1) and `<= 4.0 ms` RTX 4080 Super (Tier 2), `0 LOC` in `crates/`.

## B.1 Granular Tier Ladder (`--set mesh_tier=M --set mat_tier=T --set optics_tier=O`)

| Tier | `MAT_TIER` (`KarstSolid` `64³` + `Nature` pyramid) | `MESH_TIER` (`KarstMesh` + `ProcInst` 3D Moss & Species) | `OPTICS_TIER` (Mirror, `plunge`, `moist_air`, AO) |
|---:|---|---|---|
| **`0`** | `KarstSolid 64³` (`2.29 MiB`) + `Nature 256²` (`6.67 MiB`) | `KarstMesh res 6/10` (`74,016` v, `1.13 MiB`), `ProcInst 640` (`star_moss`+`bryophyte` on `cam1` quads, `5` hero orchids, `8` maidenhair, `10` bamboo) | Analytic `sky_eval` mirror fallback (`mirror_*` = `3` v), `plunge` `32`-step AABB, `8`-step `moist_air`, `8`-tap contact AO, `agx_display` |
| **`1`** *(M4 Default)* | **`KarstSolid 64³`** (`2.29 MiB`) + **`Nature 512²`** (`26.67 MiB`) | **`KarstMesh res 8/12`** (`95,616` v, `1.46 MiB`), **`ProcInst 1,536`** (`1,152` 3-layer moss tufts aimed at `cam1` quads + `12` hero orchids + `14` maidenhair + `16` bamboo + `32` epiphytes + `96` washed leaves + `12` ribbon grass) | **`640×360` `planar_mirror`** (gorge + sky + reflected `plunge` + two-leg mist!), `plunge` `64`-step AABB, `16`-step golden `moist_air`, `5`-step foreground `trace_relief` (`fp < 0.012`), `8+8` indirect contact AO |
| **`2`** *(RTX Hero)* | **`KarstSolid 64³`** (`2.29 MiB`) + **`Nature 1024²`** (`106.67 MiB`) | **`KarstMesh res 12/24` + `40` `small_shelf` overhangs** (`275,328` v, `4.20 MiB`), **`ProcInst 3,072`** (`2,688` dense 3-layer `star_moss`/`bryophyte`/`fibres` + `16` hero orchids + `18` maidenhair + `16` bamboo + `40` epiphytes + `128` washed leaves + `16` ribbon grass) | **`640×360` `planar_mirror`** (gorge + hero botany + `proc_botany` + two-leg `plunge` & mist!), `plunge` `96`-step AABB, `24`-step golden `moist_air`, `5`-step `trace_relief`, `16+16` dual-scale `87/276 mm` contact AO |

---

## B.2 Exact Binding Map & `ravine_loft.loft` Schedule

### Storage & Texture Bindings (`ravine_loft.wgsl` — MAX `4` Storage Buffers/Stage)
- **`@group(1)` Read-Only Storage:**
  - `b0`: `FloraRead: array<FloraVertex>` *(in `ravine_proc_botany.wgsl`, `b0` is `ProcInstRead: array<ProcInstRow>`!)*
  - `b1`: `InstRead: array<PlantInst>`
  - **`b2`: `Nature: array<ContinuumRow>`** *(from `continuum_nature_pages.wgsl`)*
  - **`b3`: `KarstSolid: array<KarstVoxel>`** *(from `karst_solid_bake.wgsl`)*
  - **`b4`: `KarstSpecs: array<KarstRockSpec>`** *(from `karst_mesh_bake.wgsl`)*
  - **`b5`: `KarstMeshRead: array<PackedMeshVert>`** *(from `karst_mesh_bake.wgsl`)*
- **`@group(2)` Read-Write Storage (bake passes only, never colliding with `@group(1)` writes):**
  - `b0`: `FloraWrite` / `ProcInstWrite`, `b1`: `InstWrite`, `b2`: `NatureOut`, `b3`: `KarstSolidOut`, `b4`: `KarstMeshOut` (`b5`: `KarstSpecsOut` in `init_karst_specs`)
- **`@group(3)` Textures & Sampler (`Raw`/`Pigment`/`Relief` RETIRED!):**
  - `b0`: `RestOut`, `b1`: `Rest`, `b2`: `VoxOut`, `b4`: `Air`, `b5`: `WaveOut`, `b6`: `Wave`, `b7`: `SunShadow`
  - **`b8`: `MirrorColor: texture_2d<f32>`** *(replaces retired `Pigment`!)*
  - **`b9`: `MirrorZ: texture_depth_2d`** *(replaces retired `Relief`!)*
  - `b10`: `Bounce`, `b11`: `Opening`, `b12`: `Linear`, `b13`: `Opaque`, `b14`: `WaterLayer`, `b15`: `FlowZ`

### Complete Copy-Pasteable `scenes/ravine_loft/ravine_loft.loft`
```loft
# SPDX-License-Identifier: Apache-2.0
param anim: f = 0 in 0..1
param cam: f = 0 in 0..2
param dolly: f = 0 in -0.15..0.15
param mesh_tier: u32 = 1 in 0..2
param mat_tier: u32 = 1 in 0..2
param optics_tier: u32 = 1 in 0..2

struct FloraRow { a: v4, b: v4 }
struct PlantInst { pos_scale: v4, fwd_wind: v4, up_offset: v4 }
struct ProcInstRow { root_size: v4, normal_kind: v4, extra: v4 }
struct ContinuumRow { w0: u32, w1: u32, w2: u32, w3: u32, w4: u32 }
struct KarstVoxel { w0: u32, w1: u32 }
struct KarstRockSpec { center_yaw: v4, radii_form: v4, meta: v4u, overhang: v4 }
struct PackedMeshVert { x: u32, y: u32, z: u32, w: u32 }

use wgsl "../../stdlib/materials/continuum_nature_bake.wgsl" as cnb override {
  MAT_TIER: mat_tier,
  CN_SLOTS: 4
}
use wgsl "../../stdlib/materials/karst_solid_bake.wgsl" as ksb
use wgsl "../../stdlib/geometry/karst_mesh_bake.wgsl" as kmb override {
  MESH_TIER: mesh_tier
}
use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi override {
  # Aligned with flipped backlit Ravine SUN = normalize(0.30, 0.76, -0.58) + high-sky corridor!
  CG_SUN0_X: 0.2994018, CG_SUN0_Y: 0.7584845, CG_SUN0_Z: -0.5788435,
  CG_SUN1_X: 0.1973855, CG_SUN1_Y: 0.9649958, CG_SUN1_Z: -0.1644879,
  CG_SUN0_WEIGHT: 0.70,
  CG_BACKLIT_TRANS: 0.48
}
use wgsl "ravine_loft.wgsl" as s override {
  MESH_TIER: mesh_tier,
  MAT_TIER: mat_tier,
  OPTICS_TIER: optics_tier
}
use wgsl "ravine_proc_botany.wgsl" as pb override {
  MESH_TIER: mesh_tier,
  MAT_TIER: mat_tier,
  OPTICS_TIER: optics_tier
}

target Rest: rgba32f 512x340
target Vox: rgba16f 384x480
target Coarse: rgba16f 192x120
target Exitant: rgba16f 384x480
target Bounce: rgba16f 384x480
target Opening: rgba16f 384x480
target Wave: rgba16f 256x512
target SunShadow: depth32f 1664x1664
target MirrorColor: rgba16f view * 0.5
target MirrorZ: depth32f view * 0.5
target WaterLayer: rgba16f view
target FlowZ: depth32f view
target Air: rgba16f 640x360

schedule Main {
  sampler(Linear, address: clamp)
  table(Nature, row: ContinuumRow, capacity: if mat_tier == 0 { 349524 } else if mat_tier == 1 { 1398100 } else { 5592404 })
  table(KarstSolid, row: KarstVoxel, capacity: 299593)
  table(KarstSpecs, row: KarstRockSpec, capacity: if mesh_tier <= 1 { 20 } else { 60 })
  table(KarstMesh, row: PackedMeshVert, capacity: if mesh_tier == 0 { 74016 } else if mesh_tier == 1 { 95616 } else { 275328 })
  table(Flora, row: FloraRow, capacity: 73768)
  table(Instances, row: PlantInst, capacity: 4912)
  table(ProcInst, row: ProcInstRow, capacity: if mesh_tier == 0 { 640 } else if mesh_tier == 1 { 1536 } else { 3072 })

  # --- ON LOAD ONE-TIME BAKES (0 ms/frame) ---
  pass nature_deposit on load writes [Nature as NatureOut] {
    dispatch(cnb::cn_deposit, v3(if mat_tier == 0 { 32 } else if mat_tier == 1 { 64 } else { 128 },
                                 if mat_tier == 0 { 32 } else if mat_tier == 1 { 64 } else { 128 }, 4))
  }
  pass nature_m1 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_1, if mat_tier == 0 { 1024 } else if mat_tier == 1 { 4096 } else { 16384 }) }
  pass nature_m2 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_2, if mat_tier == 0 { 256 }  else if mat_tier == 1 { 1024 } else { 4096 }) }
  pass nature_m3 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_3, if mat_tier == 0 { 64 }   else if mat_tier == 1 { 256 }  else { 1024 }) }
  pass nature_m4 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_4, if mat_tier == 0 { 16 }   else if mat_tier == 1 { 64 }   else { 256 }) }
  pass nature_m5 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_5, if mat_tier == 0 { 4 }    else if mat_tier == 1 { 16 }   else { 64 }) }
  pass nature_m6 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_6, if mat_tier == 0 { 1 }    else if mat_tier == 1 { 4 }    else { 16 }) }
  pass nature_m7 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_7, if mat_tier == 0 { 1 }    else if mat_tier == 1 { 1 }    else { 4 }) }
  pass nature_m8 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_8, 1) }
  pass nature_m9 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_9, 1) }
  pass nature_m10 on load writes [Nature as NatureOut] { dispatch(cnb::cn_reduce_10, 1) }

  pass karst_solid_l0 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_bake_l0, v3(16, 16, 16)) }
  pass karst_solid_m1 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m1, 512) }
  pass karst_solid_m2 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m2, 64) }
  pass karst_solid_m3 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m3, 8) }
  pass karst_solid_m4 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m4, 1) }
  pass karst_solid_m5 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m5, 1) }
  pass karst_solid_m6 on load writes [KarstSolid as KarstSolidOut] { dispatch(ksb::ks_reduce_m6, 1) }

  pass init_karst_specs on load writes [KarstSpecs as KarstSpecsOut] {
    dispatch(s::init_karst_specs_cs, 1)
  }
  pass bake_karst_mesh on load reads [KarstSpecs] writes [KarstMesh as KarstMeshOut] {
    dispatch(kmb::kmb_bake_packed_cs, v3(576, if mesh_tier <= 1 { 19 } else { 59 }, 1))
  }

  pass rest_sites on load writes [Rest as RestOut] { dispatch(s::rest_cs, Rest) }
  pass inject on load reads [Rest, KarstSpecs] writes [Vox as VoxOut] { dispatch(s::inject_cs, Vox) }
  pass reduce on load reads [Vox] writes [Coarse as CoarseOut] { dispatch(gi::cg_reduce, Coarse) }
  pass return_light on load reads [Vox, Coarse] writes [Exitant as ExitantOut] { dispatch(gi::cg_return_backlit, Exitant) }
  pass gather on load reads [Exitant] writes [Bounce as BounceOut, Opening as OpeningOut] { dispatch(gi::cg_gather, Bounce) }
  pass grow_flora on load reads [Rest, KarstSpecs] writes [Flora as FloraWrite, Instances as InstWrite] { dispatch(s::grow_flora, 289) }
  pass grow_proc_inst on load reads [Rest, KarstSpecs] writes [ProcInst as ProcInstWrite] {
    dispatch(pb::grow_proc_inst, if mesh_tier == 0 { 10 } else if mesh_tier == 1 { 24 } else { 48 })
  }

  # --- PER-FRAME PASSES ---
  pass waves writes [Wave as WaveOut] { dispatch(s::wave_cs, Wave) }
  pass shadow_terrain reads [Rest, KarstSpecs, KarstMesh as KarstMeshRead] writes [SunShadow] {
    # 417,792 Rest bed/walls/rear/cobbles + KarstMesh bridge/18 boulders/(+40 shelves @ T2)
    draw(s::solid_shadow_vs, s::depth_fs, vertices: if mesh_tier == 0 { 491808 } else if mesh_tier == 1 { 513408 } else { 693120 }, cull: back, blend: opaque)
  }
  pass shadow_botany reads [Flora as FloraRead, Instances as InstRead] writes [SunShadow] {
    draw(s::leaf_shadow_vs, s::depth_fs, vertices: 920000, cull: none, blend: opaque)
  }
  pass shadow_proc reads [ProcInst as ProcInstRead] writes [SunShadow] {
    # Only macro species (bamboo/maidenhair/epiphytes/orchids); 3D moss tufts excluded from shadow pass!
    draw(pb::proc_shadow_vs, pb::proc_depth_fs, vertices: if mesh_tier == 0 { 360000 } else if mesh_tier == 1 { 587520 } else { 690000 }, cull: none, blend: opaque)
  }

  # Half-res 640x360 planar mirror (cull: none mandatory; skipped at optics_tier == 0)
  pass mirror_sky reads [FrameUniform] writes [MirrorColor] {
    draw(s::screen_vs, s::mirror_sky_fs, vertices: 3, cull: none, blend: opaque)
  }
  pass mirror_gorge reads [FrameUniform, Rest, Nature, KarstSolid, KarstSpecs, KarstMesh as KarstMeshRead, SunShadow, Bounce, Opening, Wave, Linear] writes [MirrorColor, MirrorZ] {
    draw(s::mirror_solid_vs, s::mirror_solid_fs, vertices: if optics_tier == 0 { 3 } else if mesh_tier == 0 { 491808 } else if mesh_tier == 1 { 513408 } else { 693120 }, cull: none, blend: opaque)
  }
  pass mirror_botany reads [FrameUniform, Flora as FloraRead, Instances as InstRead, SunShadow, Bounce, Opening, Linear] writes [MirrorColor, MirrorZ] {
    draw(s::mirror_leaf_vs, s::mirror_leaf_fs, vertices: if optics_tier <= 1 { 3 } else { 920000 }, cull: none, blend: opaque)
  }
  pass mirror_proc reads [FrameUniform, ProcInst as ProcInstRead, SunShadow, Bounce, Opening, Linear] writes [MirrorColor, MirrorZ] {
    draw(pb::mirror_proc_vs, pb::mirror_proc_fs, vertices: if optics_tier <= 1 { 3 } else { 587520 }, cull: none, blend: opaque)
  }

  pass sky reads [FrameUniform] writes [ColorHdr] { draw(s::screen_vs, s::sky_fs, vertices: 3, cull: none, blend: opaque) }
  pass gorge_pass reads [FrameUniform, Rest, Nature, KarstSolid, KarstSpecs, KarstMesh as KarstMeshRead, SunShadow, Bounce, Opening, Wave, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::solid_vs, s::solid_fs, vertices: if mesh_tier == 0 { 491808 } else if mesh_tier == 1 { 513408 } else { 693120 }, cull: back, blend: opaque)
  }
  pass botany_pass reads [FrameUniform, Flora as FloraRead, Instances as InstRead, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::leaf_vs, s::leaf_fs, vertices: 1180000, cull: none, blend: opaque)
  }
  pass proc_botany_pass reads [FrameUniform, ProcInst as ProcInstRead, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(pb::proc_vs, pb::proc_fs, vertices: if mesh_tier == 0 { 520000 } else if mesh_tier == 1 { 890000 } else { 1280000 }, cull: none, blend: opaque)
  }
  pass water_pass reads [FrameUniform, Rest, ColorHdr as Opaque, MirrorColor, MirrorZ, SunShadow, Wave, Bounce, Opening, Linear] writes [WaterLayer, FlowZ] {
    draw(s::water_vs, s::water_fs, vertices: 307200, cull: none, blend: opaque)
  }
  pass plunge_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, SunShadow, Bounce, Opening, Linear] writes [WaterLayer] {
    # Tight 6-vertex screen-projected AABB proxy (< 10% screen coverage!) for volumetric plunge.wgsl waterfall
    draw(s::plunge_box_vs, s::plunge_box_fs, vertices: 6, cull: none, blend: alpha)
  }
  pass mist_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, SunShadow, Bounce, Opening, Linear] writes [Air] {
    draw(s::screen_vs, s::mist_fs, vertices: 3, cull: none, blend: opaque)
  }
  pass finish_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ, Air] writes [Swapchain] {
    draw(s::screen_vs, s::finish_fs, vertices: 3, cull: none, blend: opaque)
  }
}
```
*(Note: In `ravine_loft.wgsl`, verify `gorge_pass` only binds `Nature, KarstSolid, KarstSpecs, KarstMeshRead` = `4` storage buffers (`<= 6`). If `KarstSpecs` is baked in `init_karst_specs_cs`, alias `KarstSpecs as KarstSpecsOut` at `@group(2) @binding(5)` or pass constant arrays directly into `init_karst_specs_cs`.)*

---

## B.3 Six Mandatory Visual Engineering Pillars (With Forensics Traps Eliminated!)

### Pillar RAV-A: Stratified Karst + Pierced Arch (`karst_mesh_bake` + `karst_solid_bake` `64³` M5 + `aniso_2tap` + `karst.wgsl`)
1. **Bake Pierced Arch + 18 Bedded Boulders (`+40` Overhanging `small_shelf` Ledges @ Tier 2) `on load`:**
   - Populate `KarstSpecs[0..18]` in `init_karst_specs_cs`:
     - `spec[0]`: pierced `rock_bridge` (`KMB_FLAG_BRIDGE`, `BRIDGE_POS = (2.92, 0.35, -11.05)`, `BRIDGE_SCALE = (1.22, 1.38, 1.18)`, `BRIDGE_YAW = -0.18`, `seed = 701u`) — frames the sunlit east sandbar directly through the arch at `cam0 (0.59, 0.59)` and crowns `cam2 top-R` at `(0.77, 0.22)`!
     - `spec[1..18]`: all 18 boulders via `bedded_rock` (`KMB_FLAG_HERO` on **`{0, 2, 3, 4, 5, 6}`** — **`rock[4]` promoted to hero!**).
     - **`rock[6]` `cam2` Skyline Rescue (`06_code_math_forensics_audit.md` §1):** Give `rock[6]` `y_scale = 0.84` (`+16%`) and `center.y += 0.14 m` so its fractured mossy shoulder frames `cam2 top-L` cleanly instead of receding and dumping `+13,560` dark pixels!
     - At `MESH_TIER == 2`, append `spec[19..58]` = `40` explicit overhanging `small_shelf` limestone ledges along west/east gorge walls (`KMB_FLAG_OVERHANG` det=1 shear Jacobian!) to host hanging maidenhair ferns & orchids.
   - In `solid_vs` / `solid_shadow_vs` / `mirror_solid_vs`: vertices `< 417,792` read `Rest` (bed, side walls with smooth `stratum()` + `br_chips`, carved rear wall, 72 cobbles); vertices `>= 417,792` unpack `pv_unpack(KarstMeshRead[vi - 417792u], pv_default_bounds())` in O(1)!
   - **Cushion Crown Displacement (`fern_bank` `living_rock` trick):** On hero boulders (`rock 1, 2, 3, 4, 6`), gently inflate mossy upper-crown vertices along `n` by `+0.015..0.032 m * pad` so boulder silhouettes break organically before 3D moss tufts even begin.
2. **`64³` M5 Carbonate Solid (`karst_solid_bake.wgsl`) + `aniso_2tap` + Foreground `trace_relief()`:**
   - Replace blurry `256²` `hp_karst` in `solid_fs` with:
     1. **`ks_sample_grad(p, origin, basis, 0.512, fp, seed)`** → **`ks_apply_surface(...)`** + **`ks_micro_horizon(...)`** (`0`-seam 3D carbonate stratification, calcite veins, iron-ochre joint staining, exact analytic world gradient, and `unorm12` Toksvig `lost_0` variance folding!).
     2. For `rock`/`bridge` vertices, evaluate `bedrock_joint(local_p, radii, seed)` for deep wet bedding-seam AO + pale calcite veins, and layer `cn_karst(hit, joint, d_joint)` (`Nature` `CN_SLOT_KARST = 2u` via zero-derivative `aniso_world_fp` 2-tap!) + **`5`-step foreground `trace_relief()` (`karst_crust`) strictly gated to `fp < 0.012 m`** (`OPTICS_TIER >= 1`) so `cam1` foreground boulders show razor-sharp limestone pores at zero cost on distant walls!

### Pillar RAV-B: 3-Layer 3D Bryophyte Moss on **`cam1`'s ACTUAL Facing Quads** + Hero Pink `stream_orchid` + `maidenhair` + `river_bamboo` + `epiphytes` + `cuticle.wgsl`
1. **CRITICAL `cam1` Placement Catch (`06_code_math_forensics_audit.md` §2):**
   - Forensic replay proved `cam1` stares directly at:
     - **`rock 1` (`chart 6`)** across old **`u ∈ [0.75, 0.95], v ∈ [0.18, 0.34]`** (`(220, 630)` = `(0.882, 0.223)`, `(305, 480)` = `(0.778, 0.271)`), AND
     - **`rock 2` (`chart 7`)** across old **`u ∈ [0.90, 1.00] ∪ [0.00, 0.08], v ∈ [0.45, 0.72]`** (`(80, 300)` = `(0.991, 0.577)`, `(190, 315)` = `(0.974, 0.583)`).
   - Legacy `seat()`/`shelf_site()` placed **ZERO** roots on either facing sector!
   - **Mandatory Fix in `pb::grow_proc_inst` (`ravine_proc_botany.wgsl`):**
     - Anchor every rock/arch plant using exact `kmb_eval_anchor(KarstSpecs[s], face, uv)` (`bedrock_anchor` / `rock_bridge_anchor`) so zero roots float or clip!
     - Explicitly dedicate **`40%`** of all `star_moss_vertex` (`192 v`), `bryophyte_vertex` (`252 v`), and `fibres` (`18 v`) instances to **world-space faces of `rock 1` (`u_equiv ∈ [0.75, 0.95]`, upper+front faces toward `cam1`) and `rock 2` (`v_equiv ∈ [0.45, 0.72]`, front/east faces toward `cam1`)**, scoring candidate sites against **BOTH `cam1` eye AND `cam0` eye** + breaking the `(337, 484)` `rock 1 → 3` junction with asymmetric mossy growth!
2. **Full `fern_bank` Hero Botanical Species Roster (`ravine_proc_botany.wgsl`, retiring plastic `rs_taro`/`rs_nest`/old `bamboo()`):**
   - **`stream_orchid_vertex`** (`12` hero clumps @ T1 / `16` @ T2): rose-pink (`(.569,.132,.249) → (.741,.462,.533)`) & gold-freckled blooms planted right on foreground mossy `rock 1`/`rock 2`/`rock 3` ledges and upper-left karst crevices — instant warm focal breakup!
   - **`maidenhair_vertex`** (`14–18` clumps): hair-thin ebony stalks `(.018,.012,.008)` + delicate backlit scalloped fans under wall ledges & overhangs.
   - **`river_bamboo_vertex`** (`16` culms): east bank (`z ∈ [-9.5, +3.2]`, `4.2–6.4 m`), retiring bare cylinder `bamboo()` & old sprays `i ∈ [1392..1711]`.
   - **`epiphytes.wgsl`** (`16` nest, `12` taro, `4` palm incl. 1 dry golden-tan frond), **`washed_leaf.wgsl`** (`96–128` wet fallen leaves), **`ribbon_grass.wgsl`** (`12–16` submerged flow-lagged blades).
   - **KILL ALL 4 TEAL/EMERALD OVERRIDES (`02_ravine_85_rescue_spec.md` §1.6):**
     - `moss_tint`: `(.40,.72,1.62)` → **`mix((.72,.78,.44), (1.26,.94,.52), smoothstep(.28,.82,t))`**!
     - `ravine_botany.wgsl` `organ 2u||3u`: delete `(.52,.79,1.39)` multiply; underside `dot(n,v) < 0`: `(.13,.03,1.51)` → **`(1.26, 1.16, 0.64)`** warm chartreuse-gold backlit undersides!
   - **Uniform-Flow `cuticle.wgsl` + `fern_bank` Moss Shading (`pb::proc_fs`):**
     - Compute `dpdx`/`dpdy` `(across, along)` at the very top of `proc_fs`, apply `cuticle()` (`cu_areoles`, `cu_bead` dew, vein slopes) + Beer-Lambert two-sided translucency + anisotropic GGX (`aspect = 1.51`) + `surface.wgsl:317-339` tip-to-base bryophyte AO (`mix(0.261, 1.0, opening)`) & olive-amber ramp!

### Pillar RAV-C: Volumetric `plunge.wgsl` Waterfall + `640×360` `planar_mirror.wgsl` + `water_column()` + `stream_sand()` + `sphere_occlusion`
1. **Volumetric Ballistic Waterfall (`plunge.wgsl`, replacing flat white ribbon `fall_vs`/`fall_fs`):**
   - Define `const RAV_PLUNGE = Plunge(LIP, WIDTH, 1.25, 0.0);` (tight AABB `X ∈ [-2.06, 1.22], Y ∈ [-0.10, 3.38], Z ∈ [-17.72, -14.80]`).
   - `plunge_box_vs` projects the 8 AABB corners into 2 triangles (**`6` vertices**), `plunge_box_fs` ray-marches `plunge_density()` (`32 / 64 / 96` steps by `OPTICS_TIER`) with **3-tap directional optical depth** (`21, 56, 133 mm` along `UP + 0.43 * SUN`) so thick ropes shade blue-grey inside and thin backlit tendrils glow warm white!
   - Call **`plunge_foam(RAV_PLUNGE, p.xz, rav_time(), pixel)`** directly in `water_fs` for live aerated whitewater bubble lace + 3 footprint-filtered capillary ring waves (`grad += pf.yz`), and inject `plunge_density()` into `inject_cs` for GI parity.
2. **Half-Res `640×360` Planar Mirror (`planar_mirror.wgsl`) + Waterline Fix:**
   - Replace SSR + `veil()` in `water_fs` with Wave 2's **`pm_mirror_cam(cam, pm_plane_horiz(0.0))`**, **`pm_clip_guarded`**, **`pm_trace_depth`** (7-step parallax-corrected `MirrorZ` lookup + 7-tap Poisson gather), and **`pm_two_leg_composite`** — integrating **both** reflected `plunge_march` AND reflected `moist_air` leg BEFORE water Fresnel, then primary air mist ONCE after Fresnel!
   - Upgrade `water_vs` mesh to **`160×320` (`307,200` v)** concentrating `~4 cm` quads around foreground boulders; apply Wave 2's smooth `ri_wet_shelf` (`0..0.025 m`) + canyon-occluded `wet_env` reflection (`m.ao * i.n.w`) to permanently erase `cam1`'s pale cyan waterline sliver!
3. **Sunlit Ochre `stream_sand()` Sandbar + `sphere_occlusion` Cobbles + Clear `water_column()`:**
   - In `solid_fs` on bed/sandbar (`bed == true`), replace blurry `hp_sand` + `ri_pebble3d` with **`stream_sand(f.p, n, h, fp, 17u)`** (warm dry ochre `(.432,.219,.062) → (.703,.494,.221)`, 5-octave faceted quartz/basalt chips `1.23–124 mm`, swash & iron-stain contour ribbons!).
   - Ground all 72 river cobbles and adjacent boulders onto the sandbar/bed via exact analytical **`sphere_occlusion`** (`stdlib/lighting/sphere_occlusion.wgsl`) — zero-noise contact collars!
   - Upgrade water absorption in `water_fs` to `fern_bank`'s **`water_column()`** (`EXTINCTION = vec3f(1.43, 0.814, 1.61)`, `DOWNWELLING = vec3f(0.674, 0.352, 0.71)`, `WATER_IOR² = 1.777` etendue conservation + warm shallow sediment fines near `beach(p.xz)`).

### Pillar RAV-D: Backlit `SUN` Flip + Carved Rear Skyline Saddle + `canopy_aperture` + East-Sandbar Bounce + Golden `moist_air` + `agx_display`
1. **Backlit `SUN` Flip + Carved Rear Skyline Saddle (`ravine_common.wgsl`):**
   - Flip `const SUN = vec3f(0.2994018, 0.7584845, -0.5788435);` (`normalize(0.30, 0.76, -0.58)` — forward-right through canopy gap so `dot(-v, SUN)` leaps from `0.000` → `+0.843`!).
   - Carve **`rear_height(x)`** (`west_cliff` stays tall `~11.4 m` framing left, central waterfall/sky slot drops to `~5.5 m`, east sun corridor `x > 4.0` drops to `~4.9 m` so direct `SUN` clears onto east sandbar `bar` at `(2.90, 0.45, -13.65)`!). Update `cleft()` in `understory.wgsl` to normalized `0.54 + 0.40 * h.y`, and widen west brow overhang `1.34 → 2.05`.
   - Part canopy forks `i < 9u`, overhead sprays `i ∈ [944, 1392)`, AND `canopy_voxel` extinction identically around **`canopy_aperture(p) = bell((p.x - 0.55)/1.65) * bell((p.z + 11.8)/3.20)`** so sky, backlit lace silhouettes, and `Opening ≈ 0.65–0.90` agree 100%!
2. **Un-Crushed Backlit GI + Analytic East-Sandbar Bounce into `cam2` Right Third + Chlorophyll Dapple:**
   - Schedule uses Wave 2's **`gi::cg_return_backlit`** with `CG_SUN0 = SUN`, `CG_BACKLIT_TRANS = 0.48` (dual-hemisphere backlit leaf bounce!).
   - Un-crush `gorge_light()` (`g.bounce / (1.05 + 0.45 * b_max)` instead of `/(2.12 + max)`, warm-neutral fill `(.052,.054,.036)`).
   - Inject **analytic sunlit east-sandbar bounce `sandbar_bounce(p, n)`** from `(2.90, 0.35, -13.65)` (`vec3f(0.42, 0.33, 0.18) * facing * 3.80 / (dist² + 2.20) * smoothstep(0.0, 2.20, p.x)`) into `solid_fs`, `leaf_fs`, and `proc_fs` — lifting `cam2 top-R` arch soffit & east recess out of `40.2%` near-black without touching the shaded west wall!
   - Inject fast chlorophyll leaf-transmitted dapple (skipping `fern_bank`'s `108 MiB` `LeafTint`/`SecondZ`!): when `vis < 1.0 && g.opening > 0.15`, add `vec3f(0.14, 0.22, 0.035) * SOLAR * (1.0 - vis) * smoothstep(0.15, 0.65, g.opening)`.
3. **Shadow-Mapped Golden `moist_air` + Dual-Scale Indirect Contact AO + `agx_display` (`ravine_water_and_post.wgsl`):**
   - Port `fern_bank`'s shadow-tested `moist_air` (`g = 0.53`, warm scatter `(.92,.95,.88)*f.x + (.32,.16,-.05)*f.y`, `8 / 16 / 24` steps by `OPTICS_TIER`) through the carved skyline saddle + `sky_eval(dir)` solar bloom.
   - Add dual-scale `87 mm / 276 mm` indirect-only `contact()` AO in `finish_fs` (`8` / `8+8` / `16+16` taps by `OPTICS_TIER`).
   - Delete Narkowicz ACES (`ravine_water_and_post.wgsl:279`) and finish with **`agx_display(rgb * exp2(0.18))`**!

## B.4 Ravine `8.8/10` Acceptance Checklist
- `cam0`: Bright golden backlit canopy aperture (`top-C` open!), silky volumetric `plunge.wgsl` waterfall, sunlit warm ochre `stream_sand()` sandbar framed through the hollow `rock_bridge` arch, crisp stratified karst walls (`LapVar@960` `2.5–3×` up), `Warm% ∈ [29, 36%]`, `Emerald% ∈ [2.5, 5.5%]`.
- `cam1`: Dense 3-layer 3D bryophyte moss cushions rooted directly on **`rock 1` (`u ∈ [0.75, 0.95]`)** and **`rock 2` (`v ∈ [0.45, 0.72]`)** breaking silhouettes, hero rose-pink `stream_orchid` + wet `washed_leaf` accents, dark glossy splash band with **zero pale cyan waterline sliver**, sharp `64³` M5 karst pores & `trace_relief()`.
- `cam2`: Rounded fractured `rock 6` framing `top-L`, warm east-sandbar bounce illuminating `top-R` arch soffit & east wall (`Black < 3% ∈ [3.5, 6.0%]`, down from `15.1%`!), volumetric waterfall flowing into aerated `plunge_foam` + capillary rings + two-leg misty `640×360` planar reflection.
- Perf & Integrity: `0 LOC` `crates/`, `100% det: true`, `0 B` shmem, `<= 4` storage/stage, `White > 97% <= 0.2%`, M4 Tier 1 `<= 12.0 ms`, RTX Tier 2 `<= 4.0 ms`.
