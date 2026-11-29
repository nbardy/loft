# Loft Meta-Engine Forkability, `stdlib/` Audit & Cross-Platform Compute Kernels

An honest engineering audit of the boundary between Loft's Rust core (`crates/`), programmable standard library (`stdlib/`), and cross-platform GPU compute kernel architecture on branch `rework/v3-vir`.

---

## 1. Honest `stdlib/` Audit (166 files · 16,913 LOC)

### 1.1 Size & Ownership Breakdown

| Category | Directories | Files | LOC | % of `stdlib/` | Verdict |
| --- | --- | ---: | ---: | ---: | --- |
| **Tier 1 — Reusable Authoring APIs** | `sdf/`, `field/`, `sculpt/`, `materials/`, `noise/`, `lighting/`, `sky/`, `integrators/`, `post/`, `geometry/`, `frames/`, `math/`, `foliage/`, `shapes/`, `cull/`, `physics/xpbd.loft`, `physics/particle_*.wgsl`, `core.loft` | 64 | 6,345 | 37.5% | High signal; core authoring toolbox. *(Contains some scene-specific files noted below.)* |
| **Tier 1B — Scene-Preset Physics Shaders** | `physics/{cloth,hair,fur}.loft` + `physics/{cloth,hair,fur}_{drape,sim,draw}.wgsl` | 9 | 4,103 | 24.3% | **Biggest bloat risk.** Raw `.wgsl` solvers hardcode `Boss Heron`, `GroomBust`, and `CaveGolem` rigs/zones. |
| **Tier 2 — Engines, Styles, Motion, Migration** | `engines/`, `styles/`, `motion/`, `migration/`, `README.md`, `REFERENCE.md` | 29 | 3,040 | 18.0% | `motion/` (1,754 LOC) is specialized hexapod/octopod gait; `engines/` mixes 5 real engine schedules with 4 pinned gate scenes + 3 compat shims. |
| **Tier 0 — Compiler Internals (`include_str!`)** | `core/*.wgsl` (37 files), `render/*.wgsl` + `render/woodblock.loft` (33 files) | 70 | 3,519 | 20.8% | **Mixed:** 39 WGSL files are `include_str!`-embedded directly into `crates/loft-emit` & `crates/loft-native`; 6 `pbr_*.wgsl` serve `RasterPbr`; 10 files in `core/` are dead/stale duplicates. |

*(Note: row counts overlap slightly on `physics/` split; exact total is **166 files / 16,913 LOC**.)*

### 1.2 Verified Duplicates, Overlaps & Bloat

1. **10 Dead / Stale WGSL Templates in `stdlib/core/` (184 LOC, zero callers anywhere):**
   - **6 diverged duplicates** left behind when moved to `stdlib/render/` (`crates/loft-emit` embeds `stdlib/render/*`, NOT `stdlib/core/*`):
     `stdlib/core/ray_geometry.wgsl`, `ray_geometry_split_ao.wgsl`, `surface_geometry.wgsl`, `surface_twin.wgsl`, `tiled_shade.wgsl`, `tiled_world.wgsl`. Every single pair has already drifted out of sync (byte lengths differ).
   - **4 completely unreferenced orphans** (zero references in `crates/`, `stdlib/`, `scenes/`, `tests/`, `tools/`):
     `stdlib/core/bake_column.wgsl`, `bake_cube.wgsl`, `bake_invocation.wgsl`, `kind_shade.wgsl`.
2. **`stdlib/sculpt/` (426 LOC) vs. `stdlib/field/` (1,326 LOC) — Overlapping Residual SDF Systems:**
   - `stdlib/sculpt/` implements sparse `8×8×8` residual bricks (`BrickHeaderRow`, `SculptVoxelRow`, 6-mode `brush_apply.wgsl`, and mathematically sound trilinear Lipschitz certification in `lipschitz_cert.wgsl`).
   - `stdlib/field/` (`VolField`) implements a dense `96³` code-rooted SDF volume baked via `{{FIELD}}(p)` with declarative sculpt ops, PDE smoothing, Hessian shape operator `(H, K, d1, d2)`, and zero-preset `vol_cloth.wgsl` collision.
   - **Gap:** `VolField` is dense (`3.54 MB` in `f32`) with no Lipschitz certification pass; `sculpt/` has sparse certified bricks but no live `.loft` `{{FIELD}}` bake or Hessian/physics consumers. Long-term, `VolField` should adopt `sculpt/`'s `8×8×8` brick + `lipschitz_cert.wgsl` certification (or `sculpt/` should be explicitly scoped as the sparse brick-cert backend for `VolField`).
3. **`stdlib/frames/transport.loft` (24 LOC) vs. `stdlib/field/vol_fiber.wgsl::bishop_step`:**
   - `stdlib/frames/transport.loft` already provides Wang et al. (2008) double-reflection rotation-minimizing (Bishop) transport (`frame`, `transport`) in `.loft`.
   - `stdlib/field/vol_fiber.wgsl` re-implements Rodrigues single-rotation `bishop_step` in raw WGSL for the side-by-side braid proof. Meanwhile `hair_draw.wgsl` and `fur_draw.wgsl` still live in separate WGSL files; unifying fiber-frame transport into one shared `.loft`/WGSL helper avoids diverging implementations.
4. **`stdlib/geometry/surface_nets.wgsl` (131 LOC) vs. `SurfMesh` (`docs/pipeline/CORE_ARCHITECTURE.md`):**
   - `mesh_bake.loft` + `surface_nets.wgsl` already provide dual-vertex extraction + 20-byte `DrawIndexedIndirectArgs`, making it the natural `VolField` → `SurfMesh` / `.glb` export bridge.
   - **Minor impedance mismatch:** `surface_nets.wgsl` reads `(dim + 1)³` corner-sampled `SdfGrid` values, whereas `vol_bake.wgsl` writes `96³` cell-centered values (`(gid + 0.5) / 96.0`). Passing `dim = 95` with a half-cell origin shift bridges them cleanly without rewriting Surface Nets.
5. **Scene-Specific Rig / Preset Bloat Parked in `stdlib/` (~4,970 LOC = 29% of `stdlib/`):**
   - `stdlib/physics/cloth_drape.wgsl` (733L) hardcodes `Boss Heron` head kinematics (`rig_head_yaw/pitch/roll/pivot`) and `garment_id` (`0=hood, 1=capelet, 2=cloak`).
   - `stdlib/physics/hair_sim.wgsl` (625L) hardcodes `scenes/hair_groom_demo.loft` `GroomBust` 5-zone scalp & head colliders.
   - `stdlib/physics/fur_sim.wgsl` (944L) hardcodes `CaveGolem` 6-zone anatomy & limb colliders.
   - *(Contrast with `stdlib/field/vol_cloth.wgsl` (274L), which is genuinely zero-preset because it collides directly against `VolField`!)*
   - `stdlib/geometry/drape.loft` (376L) is Boss Heron parametric hood/cloak geometry (only imported by `scenes/boss_heron_v09/v13.loft`).
   - `stdlib/sdf/creature.loft` (106L) has **zero** imports anywhere in `scenes/`, `stdlib/`, `crates/`, or `tests/`.
   - `stdlib/engines/{capsules,blobs,hermit,coral_shrine}.loft` (491L) are **gate benchmark scenes**, not reusable engines — they must stay at their paths only because `engines/gates.json` and `crates/loft-cli/tests/*` pin them.
   - `stdlib/engines/{act,roam,realtime_matched}.loft` (161L) and `stdlib/migration/{bead_observation,trace_coverage}.loft` (22L) are legacy compatibility/harness shims (`realtime_matched` used by `tools/ab_legacy.sh`; `migration/` used by `tools/loft-verify/examples/phase5_corpus.rs`).

### 1.3 Safe Follow-Up Pruning & Consolidation Candidates

| Action | Targets | LOC Saved / Moved | Safety Check |
| --- | --- | ---: | --- |
| **Delete now (100% dead)** | 10 dead WGSL files in `stdlib/core/` (`bake_{column,cube,invocation}`, `kind_shade`, `ray_geometry{,_split_ao}`, `surface_{geometry,twin}`, `tiled_{shade,world}`) | **-184 LOC** | Verified zero references in `crates/`, `stdlib/`, `scenes/`, `tests/`, `tools/`. |
| **Relocate to `scenes/presets/` or `examples/`** | `stdlib/geometry/drape.loft`, `stdlib/sdf/creature.loft`, and scene-specific rig blocks inside `physics/{cloth_drape,hair_sim,fur_sim}.wgsl` | **~2,800 LOC moved** | Update 2 Heron scenes for `drape`; parameterize cloth/hair/fur via `VolField` collision or `{{COLLIDER}}` hole so `stdlib/physics/` contains zero character rigs. |
| **Keep pinned (do NOT delete)** | `stdlib/engines/{capsules,blobs,hermit,coral_shrine,act,roam,realtime_matched}.loft`, `stdlib/migration/*`, `stdlib/geometry/sampled_sweep.loft`, `stdlib/physics/particle_splash.wgsl` | 0 | Pinned by `engines/gates.json`, `tools/ab_legacy.sh`, `tools/regenerate_corpus.ts`, `tools/loft-verify/`. |

---

## 2. Cross-Platform Compute Kernel Strategy

### 2.1 Audit of Current Limits & Latent Cross-Platform Bug

Inspecting `crates/loft-native/src/ray_query.rs:20-27`:

```rust
let mut limits = wgpu::Limits {
    max_compute_invocations_per_workgroup: al.max_compute_invocations_per_workgroup.min(384),
    max_storage_buffers_per_shader_stage: al.max_storage_buffers_per_shader_stage.min(32),
    max_storage_buffer_binding_size: al.max_storage_buffer_binding_size.min(512 * 1024 * 1024),
    max_buffer_size: al.max_buffer_size.min(1024 * 1024 * 1024),
    max_color_attachment_bytes_per_sample: al.max_color_attachment_bytes_per_sample.min(64),
    ..Default::default()
};
```

**Three concrete problems exposed by reading the source:**

1. **Latent 24 KiB > 16 KiB WebGPU/Dawn crash:** `wgpu::Limits::default()` sets `max_compute_workgroup_storage_size: 16384` (16 KiB). Yet `stdlib/physics/cloth_drape.wgsl:40`, `hair_sim.wgsl:36`, and `fur_sim.wgsl:45` all declare `var<workgroup> sh_pos: array<vec4<f32>, 1536>` = **24,576 bytes (24 KiB)**! This only runs today on native Apple Metal because `wgpu-core` 30.0.1 does not enforce `max_compute_workgroup_storage_size` on native HAL backends. On strict WebGPU (Chrome/Dawn) or future `wgpu` validation, all three physics pipelines will fail validation at pipeline creation! Conversely, `stdlib/field/vol_cloth.wgsl:32-33` had to artificially cap itself at 480 nodes (`15,360 B`) to stay under 16 KiB.
2. **Mismatched workgroup caps:** `ray_query.rs:21` clamps `max_compute_invocations_per_workgroup` to `384`, while `crates/loft-passes/src/authored_compute.rs:89` and `crates/loft-emit/src/naga_ir/lower.rs:856` hardcode a static compiler rejection at `> 256` total invocations (`x > 256 || y > 256 || z > 64 || x*y*z > 256`), and `max_compute_workgroup_size_x/y/z` remain at `Default::default()` (`256/256/64`).
3. **Zero WGSL `override` constant plumbing:** `crates/loft-runner/src/command.rs:36` hardcodes `compilation_options: Default::default()` (empty `constants`). Shaders cannot specialize shared-memory sizes or workgroup dimensions per GPU tier via WebGPU's native pipeline-overridable `override` constants.

### 2.2 The 3 Standard Cross-Platform Compute Kernel Archetypes

All Loft GPU compute passes map cleanly onto **three hardware-friendly archetypes** that align with 32-wide (Apple Silicon SIMDgroup, NVIDIA Warp, RDNA Wave32) and 64-wide (GCN/RDNA Wave64) hardware execution:

| Archetype | Workgroup Shape | Threads | Ideal Shared Mem | Loft Consumers | Hardware Rationale |
| --- | --- | ---: | --- | --- | --- |
| **1. 3D Brick / Voxel** | `(4, 4, 4)` default; `(8, 4, 4)` high-ALU | 64 (or 128) | 2–8 KiB (`512 × f32` brick + reduction) | `vol_bake`, `vol_sculpt`, `brush_apply`, `lipschitz_cert`, `surface_nets` | 3D cache locality in L1/texture cache; `4×4×4 = 64` maps cleanly to 1× Wave64 or 2× Wave32 with 8 voxels/lane striding across an `8³` brick (`512 / 64 = 8`). |
| **2. 2D Screen / Image Tile** | `(8, 8, 1)` | 64 | 0–4 KiB (tile bitmasks / depth bounds) | `classify`, `tiled_shade`, `shade_raster`, `hiz`, `impostor_bake`, `pbr_rt_reflect`, `pbr_taa_tonemap` | Matches `abi::TILE = 8`, 2×2 pixel quads, and L1/framebuffer tile boundaries on TBDR (Apple/Adreno/Mali) and IMR (NVIDIA/AMD) GPUs alike. |
| **3. 1D Local-Memory Solver** | `(128, 1, 1)` or `(256, 1, 1)` | 128–256 | Tier-scaled (`16 / 32 / 48 KiB`) | `cloth_drape`, `hair_sim`, `fur_sim`, `vol_cloth`, `particle_sort` (radix histogram), `cull` (`64`) | Race-free single-workgroup Red-Black Gauss-Seidel / FTL XPBD and 256-bin radix sort; avoids global memory round-trips across 8–180 substeps. |

### 2.3 Zero-Lag Limit Negotiation & Static Tier Presets (No Auto-Calibration!)

Avoid startup microbenchmark auto-calibration (which adds 50–300 ms cold-start jitter and breaks determinism). Instead, read `adapter.limits()` once at device creation (`0 ms`):

1. **Device limit negotiation (`crates/loft-native/src/ray_query.rs`):**
   Clamp requested limits to safe upper ceilings using `adapter.limits()` so portable adapters succeed while native GPUs unlock full on-chip SRAM:
   ```rust
   max_compute_workgroup_storage_size: al.max_compute_workgroup_storage_size.min(49_152), // 16 KiB WebGPU, 32 KiB Metal, 48 KiB Vulkan
   max_compute_invocations_per_workgroup: al.max_compute_invocations_per_workgroup.min(512),
   max_compute_workgroup_size_x: al.max_compute_workgroup_size_x.min(512),
   max_compute_workgroup_size_y: al.max_compute_workgroup_size_y.min(512),
   ```
2. **Three static shared-memory tiers derived purely from `device.limits().max_compute_workgroup_storage_size`:**

   | Tier | Target Hardware | `max_compute_workgroup_storage_size` | `LOFT_SHMEM_BYTES` | `LOFT_LOCAL_NODES` (`vec4<f32>`) | `LOFT_WG_1D` |
   | --- | --- | ---: | ---: | ---: | ---: |
   | **Tier W** | WebGPU baseline / low-end mobile | `16,384 B` (16 KiB) | `15,360` | `768` (single) / `480` (double) | `128` |
   | **Tier M** | Apple Metal (M1–M4, iOS) | `32,768 B` (32 KiB) | `24,576` | `1,536` (single) / `960` (double) | `256` |
   | **Tier V** | Vulkan / DX12 Desktop (NVIDIA/AMD) | `≥ 49,152 B` (48 KiB) | `40,960` | `2,560` (single) / `1,536` (double) | `256` |

3. **Specialization via native WGSL `override` constants:**
   Pass the active tier constants (plus any schedule scalar parameters) into `wgpu::PipelineCompilationOptions { constants, .. }` in `crates/loft-runner/src/command.rs:36`. WGSL allows `override` expressions to size both `@workgroup_size(LOFT_WG_1D)` and `var<workgroup> sh_pos: array<vec4<f32>, LOFT_LOCAL_NODES>;` — giving a single `.wgsl` file clean, validated, zero-recompile scaling across WebGPU, Metal, and Vulkan.

---

## 3. Loft Core vs. Meta-Engine `stdlib/`: Forkability & Leak Audit

### 3.1 Core Size Reality Check

| Layer | Files | LOC | Notes |
| --- | ---: | ---: | --- |
| **`crates/*/src` (all Rust + embedded `.wgsl`)** | 136 | **24,932** | `loft-check` 3.9k · `loft-eval` 3.5k · `loft-runner` 3.2k · `loft-emit` 3.1k · `loft-passes` 3.1k · `loft-cli` 2.6k · `loft-parse` 2.3k · `loft-ir` 0.9k · `loft-native` 0.7k · `loft-std`/`format`/`builtins`/`abi` 1.8k |
| **`stdlib/` (authored `.loft` + `.wgsl` + docs)** | 166 | **16,913** | Includes 3,519 LOC of Tier 0 `core/` + `render/` templates (`include_str!`-coupled to `loft-emit`). |

*Honest assessment:* The Rust core is currently **~2.5×** the aspirational ~10k LOC red line in `AGENTS.md`. The primary reason is that Loft currently carries **two coexisting architectures**:
1. The **generic meta-engine** (`table`, `target`, `pass reads/writes`, `dispatch`, `draw`, `AuthoredPass`, `loft-runner`), which cleanly powers `RasterPbr` and `VolField`.
2. The **legacy baked raster/path pipeline** (`Vis64`, `ShadowMap`, `TileLists`, `render_bundle`, `find_shadow_map`, `shade_tiles`, `screen_pass`, `outline_and_paper`, plus 39 `include_str!` WGSL fragments in `crates/loft-emit`).

### 3.2 Can an Author Completely Bypass or Fork ANY `stdlib/` System?

**Short answer: YES — with 6 real, concrete friction points that you hit as soon as you build an ambitious custom engine or solver.**

- **What already works cleanly:**
  - `stdlib/engines/raster_pbr.loft` proves an author can bypass `Vis64`, `shade_tiles`, `ShadowMap`, `bloom_present`, `VolField`, and `XPBD` completely via `schedule.rs:81` (`generic_frame`: all steps are `Step::Frame(_)`) using custom `target`, `table`, `dispatch`, and `draw` passes.
  - `stdlib/field/field.loft` proves an author can inject a compiled `.loft` SDF function (`field: my_sdf`) directly into a custom WGSL compute shader via `FramePass` `{{FIELD}}` hole linking (`frame_pass.rs:157,164`) and composite into shared `ColorHdr`/`Vis64`/`DepthBuf`/`ShadowMap`.
  - Standalone compute-only scenes (`src.compute_only()`) bypass all graphics passes entirely.

- **6 Real Friction Points & Leaky Abstractions in `crates/` (Brutally Honest):**

  1. **`FramePass` vs. `AuthoredCompute` split forces a fake `reads [FrameUniform]` hack for template holes**
     - *Where:* `crates/loft-passes/src/pipeline/schedule.rs:41-42`, `crates/loft-passes/src/frame_pass.rs:45`, `crates/loft-passes/src/authored_compute.rs:77`.
     - *What breaks:* If a `pass` only reads/writes custom `table(...)`s (no stock store, no `target(...)`, no `draw(...)`), `schedule.rs` routes it to `AuthoredCompute::lower`, which rejects named `hole: value` arguments (`dispatch` only accepts 3 positional args). As a direct result, `stdlib/field/field.loft:45` has to declare an **unused** `reads [FrameUniform]` on `vol_bake_pass` solely to trick `FramePass::classify` into allowing `field: field, bmin_x: ...`!
  2. **No indirect compute dispatch (`dispatch_indirect`) exposed in `.loft` schedules**
     - *Where:* `crates/loft-passes/src/authored_compute.rs:12-20, 173`, `crates/loft-passes/src/frame_pass.rs:106-114` vs. `crates/loft-runner/src/command.rs:19-25`.
     - *What breaks:* `loft-ir::DispatchExtent::Indirect { buf, offset_bytes }` and `loft-runner` **already implement** GPU-driven `dispatch_workgroups_indirect`! Yet neither `AuthoredCompute` nor `FramePass` parses an indirect extent from `.loft`. Authors building sparse brick allocators, GPU-compacted worklists, or adaptive solvers must over-dispatch fixed workgroup grids and early-return.
  3. **No `on load` / `on dirty(...)` clock support for custom passes**
     - *Where:* `crates/loft-passes/src/pipeline/schedule.rs:40, 61`.
     - *What breaks:* The compiler explicitly rejects `on load` / `on dirty(...)` on every pass except `find_shadow_map` (`"`on` is lowered for `find_shadow_map` only in this build"`). So Frame-0 GPU bakes (`vol_bake_pass`, `vol_sculpt_ops_pass`, warm-start cloth/hair/fur init) must dispatch on *every frame* and burn an `if frame_idx > 0u { return; }` guard in WGSL.
  4. **No `f16` scalar/vector type in `.loft` `struct` / `table` declarations**
     - *Where:* `crates/loft-emit/src/naga_ir/types.rs:71-78` vs. `crates/loft-native/src/ray_query.rs:11` (`F::SHADER_F16`) and `crates/loft-ir/src/schema.rs:30` (`ElemFormat::F16`).
     - *What breaks:* Even though the device negotiates `SHADER_F16` and the IR schema supports `ElemFormat::F16`, `.loft` has no `f16` type. `VolField` (`96³`) is forced to pay 2× VRAM (`3.54 MB` `f32` instead of `1.77 MB` `f16`) unless authors manually bit-pack `u32` pairs inside raw WGSL.
  5. **Restricted custom `target` formats & 3D storage textures**
     - *Where:* `crates/loft-passes/src/frame_pass.rs:281-289`, `crates/loft-passes/src/pipeline/schedule.rs:37`.
     - *What breaks:* Custom `target`s only support `Depth32Float`, `Rg32Uint`, `Rgba16Float`, and `Rgba32Float` in 2D (`ImageDimension::D2, arrayed: false`). There is no `R32Float`, `R16Float`, `Rg16Float`, or `texture_storage_3d` (which would give `VolField` hardware 3D trilinear filtering instead of manual 8-tap storage-buffer interpolation!). Also `schedule.rs:37` forbids naming custom targets `ShadowMap`/`ColorHdr`/`Vis64` even in `generic_frame` schedules (`raster_pbr.loft:8` had to name its shadow map `PbrShadowMap`).
  6. **Stock `Vis64` / `shade_tiles` / `screen_pass` pipelines remain compiler-baked**
     - *Where:* `crates/loft-emit/src/emit.rs`, `emit/shade_tiles.rs`, `emit/paths.rs` (`include_str!` of 39 files from `stdlib/core/` & `stdlib/render/`), `crates/loft-passes/src/program.rs:28` (`Pass::Vis`, `Pass::Shadow`, `Pass::Shade`, `Pass::Path`).
     - *What breaks:* You can *bypass* them completely (`generic_frame`), or *swap* their shading callback (`light: my_fn`), but you cannot *fork* `shade_tiles`'s tile-loop or `Vis64`'s rasterization shaders without editing Rust in `crates/loft-emit`.

---

## 4. Top 5 Prioritized Tiny Cleanups (Each < 50 LOC)

Ordered by impact per line of code:

| # | Cleanup | Target Files | Est. LOC | Impact Unlocked |
| --- | --- | --- | ---: | --- |
| **1** | **Negotiate `max_compute_workgroup_storage_size` (+ `invocations`/`size_x/y`) from `adapter.limits()`** | `crates/loft-native/src/ray_query.rs` | ~8 | Fixes the latent 24 KiB > 16 KiB WebGPU/Dawn crash in `cloth_drape`/`hair_sim`/`fur_sim`; unlocks 32 KiB Metal & 48 KiB Vulkan shared memory cleanly. |
| **2** | **Route any `dispatch(...)` with named hole args through `FramePass::classify`** | `crates/loft-passes/src/pipeline/schedule.rs`, `crates/loft-passes/src/frame_pass.rs` | ~10 | Eliminates the fake `reads [FrameUniform]` hack in `stdlib/field/field.loft` and lets pure custom-table compute passes accept compiled `.loft` `{{FIELD}}` callbacks. |
| **3** | **Expose `dispatch_indirect` / `indirect(Table, offset)` in `.loft` schedules** | `crates/loft-passes/src/authored_compute.rs` | ~25 | Exposes `DispatchExtent::Indirect` (already implemented in `loft-ir` and `loft-runner`) to `.loft` schedules, unlocking GPU-driven sparse brick & particle compaction. |
| **4** | **Allow `on load` clock on custom `pass` blocks** | `crates/loft-passes/src/pipeline/schedule.rs`, `crates/loft-passes/src/bundle.rs` | ~20 | Lets Frame-0 bakes (`vol_bake_pass`, warm-start XPBD init) execute once via the scheduler instead of dispatching no-op threads every frame. |
| **5** | **Wire `wgpu::PipelineCompilationOptions::constants` for 3 static shared-mem tiers + delete 10 dead `stdlib/core/*.wgsl` files** | `crates/loft-runner/src/command.rs`, `stdlib/core/` | ~30 Rust / -184 stdlib | Zero-lag cross-platform WGSL `override` specialization (16/32/48 KiB tiers) and cleaner `stdlib/core/` with zero stale duplicates. |
