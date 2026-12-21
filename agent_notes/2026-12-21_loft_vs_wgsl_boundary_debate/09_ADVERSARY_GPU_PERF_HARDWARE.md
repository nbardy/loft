# Adversary #2 Audit: GPU Performance, Memory Bandwidth & Hardware-Access Red-Team

**Date:** 2026-12-21  
**Auditor:** Adversary #2 (Gemini Helium High — GPU Performance, Memory Bandwidth & Hardware Access)  
**Target:** [07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md](07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md)  
**Scope:** Brutal, zero-glazing hardware/bandwidth/latency audit grounded directly in `crates/loft-runner/src/`, `crates/loft-passes/src/`, `crates/loft-emit/src/naga_ir/`, `crates/loft-ir/src/`, `crates/loft-native/src/`, `tools/loft-tools/src/serve.rs`, `stdlib/lighting/online_nrc.{loft,wgsl}`, and `stdlib/post/{lut,optics,grade_aov}.wgsl`.  
**Edits to `crates/`:** **0 LOC** (audit only).

---

## Executive Verdict

`07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md` correctly identifies the `{{HOLE}}` text-splicing middle as broken and picks the right IR (`naga::Module`), **but its GPU performance, hardware-access, and compile-latency claims contain seven real, measurable traps** that will cause register spilling, TBDR DRAM thrashing, silently broken hardware tiers, busted WebGPU output, and **5×–20× missed hot-reload latency targets** on real hardware (especially Apple Silicon Metal).

**Bottom line:** Unconstrained `|>` fusion is NOT free, `wgpu::PipelineCache` will NOT deliver `≤ 20 ms` WGSL hot reloads on macOS Metal, `crates/loft-runner` is already missing core SOTA hardware plumbing (`StoreOp::Discard`, MSAA resolve, immediate/push constants, per-MRT blend, stencil, compact texture formats, TLAS refit, Hi-Z/Gaussian mip pyramids, per-dispatch timestamps), and the spec breaks `online_nrc.loft`'s tier specialization contract.

---

## 1. Breaking `|>` Auto-Fusion on Real Hardware

### 1.1 Register/VGPR Spilling & Occupancy Cliffs
`07_SPEC` §3 Component C proposes fusing *"every maximal contiguous run of pointwise stages"* into a single kernel. Inspecting the **actual** kernels cited by the spec (`grade_aov.wgsl`, `lut.wgsl`, `optics.wgsl`) proves why blind maximal fusion can run **slower** than 2–3 split passes:

- **`grade_aov_ship_stage_a` (`stdlib/post/grade_aov.wgsl:64-143`):** requires **6 distinct image/buffer fetches per pixel** (`direct`, `diffuse`, `glossy`, `albedo`, `f0`, `geo`) plus `ctrlA`/`ctrlB`, `sqrt`, `pow`, `smoothstep`, and Gulbrandsen Fresnel edge-tint math (~24–32 live FP32 registers).
- **`lut::apply` (`stdlib/post/lut.wgsl:6-159`):** 4 divergent buffer loads from `Lut3dNodes` with `pack2x16float` unpacking, four `mat3x3f` color-space constants (36 floats), `lut_cbrt_signed` (`pow`), and a 5-way `switch kind` across log shapers.
- **`optics_opendrt` / `optics_agx_punchy` (`stdlib/post/optics.wgsl:31-85`):** 6th-order polynomial + `log2` + two `mat3x3f` + multiple `pow` calls.
- **`optics_grain_octave` (`stdlib/post/optics.wgsl:126-159`):** 4 corner lookups × 3 Irwin-Hall samples × 3-channel PCG hash = **36 hashes per octave** per pixel.

**Real hardware cliffs when you fuse blindly (especially if `trace` or `ray_query` precedes `grade_aov |> lut |> optics |> grain`):**
- **Apple Silicon (M1–M4, SIMD32):** Fixed register file per GPU core. Crossing ~64–96 32-bit GPRs halves active SIMD groups (8 → 4 → 2 warps/core), collapsing latency hiding for the **divergent** `Lut3dNodes` + 6-AOV loads. Fusing a `trace`/`ray_query` loop with post-processing guarantees Metal thread-private stack spills (`SPILL` to unified memory).
- **NVIDIA Ada/Blackwell (max 255 VGPRs, 64K 32-bit regs/SM):** Hard occupancy cliffs at 32 / 64 / 96 / 128 VGPRs (100% → 50% → 33% → 25% warps/SM). One extra live `vec3f` across a fused boundary can drop SM occupancy in half.
- **AMD RDNA 3/4 (Wave32/Wave64):** VGPR allocation granularity is quantized; crossing a bucket forces scratch-memory spilling across the entire wave.
- **Divergence amplification:** In `grade_aov_ship_stage_a`, `if shipMask <= 0.001 { return bgScaled; }` (`grade_aov.wgsl:89-91`) early-exits sky pixels, whereas `lut` + `optics` + `grain` run on **every** pixel. Fusing a divergent foreground-only pass with uniform full-screen ALU forces sky lanes to wait at the join point holding dead `grade_aov` registers.

### 1.2 The Apple Silicon TBDR Trap: Compute Storage Writes vs. Fragment Subpasses
`07_SPEC` §3 Component C writes:
> *"synthesized into ONE `@compute @workgroup_size(8, 8, 1)` (or fullscreen fragment) `naga::EntryPoint`"*

This glosses over the single biggest bandwidth difference on macOS/iOS Apple Silicon (and Qualcomm/ARM mobile GPUs):
- **On Metal TBDR**, a `@compute` shader writing `texture_storage_2d<rgba16float, write>` **always flushes to unified DRAM** and completely bypasses on-chip tile memory, AND disables `StoreOp::Discard` (`DontCare`) / memoryless transient attachments.
- **A fullscreen `@fragment` pass** keeps color inside on-chip tile memory (even across merged passes when raster attachments match) and pairs with `StoreOp::Discard` for zero DRAM traffic on intermediate depth/MSAA/color planes.
- **Conversely, `@compute` wins** when a stage needs `var<workgroup>`, `subgroupAdd`, async compute overlap, non-rectangular indirect dispatch, or scattered/atomic writes (`online_nrc`, histograms, tile culling).
- **Critical Naga trap `07_SPEC` missed:** WGSL helpers that use **implicit-LOD `textureSample` or `dpdx`/`dpdy`** are **illegal in `@compute`**. If `naga_fuse` blindly lowers a stage chain to `@compute`, validation explodes on any shader using derivatives or implicit sampling.

### 1.3 Four Unsound Holes in the Proposed "Pointwise Proof"
`07_SPEC` §3 Component C defines pointwise as:
> *"no `WorkGroup` globals, no `Barrier`, no atomics, and no `ImageLoad`/`ImageSample` at non-`coord` offsets."*

That proof is **unsound** on real shaders in four ways:
1. **Unchecked SSBO indexing hazards:** `Lut3dNodes[x + N*(y + N*z)]` is a safe read-only data-dependent lookup, while `OtherBuf[idx + 1]` written by a neighbor thread in the same pass is a **data race** if fused. The proof must distinguish `StorageAccess::LOAD` from `STORE`/`ATOMIC` and require strict index equality (`idx == thread_idx`) for any read-write buffer.
2. **Ping-pong / in-place aliasing:** If `Beauty` is both read and written across a fused run, in-place fusion is only valid if every read is strictly at `coord` (zero cross-lane dependency). Otherwise it silently corrupts outputs.
3. **Resolution & sample-count mismatch:** Fusing a full-res stage (`1920×1080`) with a half-res stage (`960×540` bloom/GTAO/volumetric fog) or MSAA target (`samples: 4`) silently breaks pixel coordinates unless fusion partitions equivalence classes by `(extent_scale, sample_count, domain)`.
4. **Linear `|>` drops DAG fan-out:** In Serenity Cinema, `Beauty` feeds **both** `halation_blur` (neighborhood) **and** the post-blur `mix(lut(Beauty), halation)` composite. Pure linear `|>` either forces duplicate execution of upstream stages or fails to express shared edges without a real pass-graph DAG.

### 1.4 Required Fusion Policy & Escape Hatches (Replace Blind Fusion)
Define fusion explicitly as a **cost-bounded pass over the `naga::Module` DAG**:

- **Hard Do-Not-Fuse Boundaries (automatic):**
  - Crosses a **stage-domain mismatch**: different `(extent_scale, sample_count, dispatch_kind)`.
  - Uses `WorkGroup` memory whose combined sum exceeds **`16 KiB` (portable tier)** or **`32 KiB` (Metal/fast tier)** — note `online_nrc.wgsl:78` already allocates the full `32 KiB` on its own!
  - Uses **any `Barrier`, `Subgroup*` collective, or `Atomic`** across non-uniform control flow (like `grade_aov`'s early exit).
  - Exceeds a **per-chain complexity budget** (e.g. `max_fused_sampled_reads <= 8`, `max_fused_divergent_branches <= 2`, `max_live_f32_est <= 48` — calibrated per target backend).
  - Crosses a **trace / ray-query boundary** (`trace |> post` MUST split by default so raymarch GPR pressure never fuses with LUT/grain!).
- **Required Explicit Escape Hatches (strictly additive attributes on stages/passes):**
  - `@no_fuse`: force a pass boundary (essential for profiling, debugging, and register-pressure relief).
  - `@tile` (fullscreen `@fragment` in TBDR tile memory; legal only with no `WorkGroup`/atomics/scattered writes; allows `dpdx`/`dpdy` + `StoreOp::Discard`).
  - `@compute(wg: [8, 8, 1])`: force compute path (allows `var<workgroup>`, `subgroups`, `storage` writes, `indirect_dispatch`; **rejects** implicit-LOD `textureSample`/`dpdx`/`dpdy` at link time!).
  - `--no-fuse` dev flag on `loft-tools serve` / `loft check` so editing one stage doesn't recompile a 5-stage mega-`MTLLibrary` during interactive look-dev!
- **Transient Target Memory Aliasing (Render-Graph Lifetime Pool):**
  - Today, `crates/loft-runner/src/storage.rs:133-137` allocates a **permanent dedicated `wgpu::Texture`** for every `Attachment` and `PingPongAttachment`, held for the full lifetime of `Instance`. There is **zero aliasing**.
  - On non-fused multi-pass graphs (e.g. 6 mip-chain bloom/halation intermediates + half-res GTAO + AOV temps), transient targets with disjoint `[first_write_pass, last_read_pass]` lifetimes MUST share a pooled allocation by `(format, extent, samples, usage)` — cutting peak VRAM **2×–5×** (and eliminating `wgpu::Texture` recreation churn on resize). On Metal, mark intra-render-pass transient targets with `StoreOp::Discard` (see §2).

---

## 2. Direct Hardware Access & Zero-Bottleneck Audit

Audited every low-level feature across `crates/loft-ir/src/{bundle,execution}.rs`, `crates/loft-runner/src/{encode,attachments,bindings,schedule,storage,command,ray_query,mips}.rs`, `crates/loft-passes/src/{shader,frame_pass}.rs`, and `crates/loft-emit/src/naga_ir/mod.rs`:

| Hardware Feature | Current On-Disk Status | Exact File:Line Gap / Trap | Spec Blind Spot |
|---|---|---|---|
| **`f16` (`SHADER_F16`)** | Mapped in `shader.rs:32` & `schedule.rs:47` | **`crates/loft-emit/src/naga_ir/mod.rs:56-58`** calls `Validator::new(..., Capabilities::empty())` — **rejects `f16`!** | `use wgsl` merging an `enable f16;` file into a `tier default` shader taints the entire `naga::Module` unless `naga_link` tracks per-entry capabilities & strips dead flags! |
| **`subgroups`** | Mapped in `shader.rs:33` & `schedule.rs:47` | `subgroup_size_range` checked in `schedule.rs:64`, **but** `naga_ir::validate` passes `Capabilities::empty()`. | Zero mention of `SUBGROUP_BARRIER` or subgroup-size specialization (`@subgroup_size`) or fallback for Metal/Vulkan/DX12 `[4..128]` width variance. |
| **`float32_atomics`** | Mapped in `shader.rs:34` & `schedule.rs:50` | Same `Capabilities::empty()` bug in `naga_ir::validate`. | `online_nrc.wgsl:68` swaps `atomic<f32>` ↔ `atomic<i32>` via `{{GRAD_SCALAR}}` — **impossible with WGSL `override` constants or standalone-valid `.wgsl` without tier-split modules!** |
| **`coop_matrix`** | Mapped in `shader.rs:35` & `schedule.rs:49` | `EXPERIMENTAL_COOPERATIVE_MATRIX`; `naga_ir::validate` rejects it. | Absent from `07_SPEC` §3 execution model; no layout/tile-size query in `tier requires(...)`. |
| **`ray_query`** | Partially wired (`ray_query.rs`) | **`crates/loft-passes/src/shader.rs:146-147`** still uses string `.contains("wgpu_ray_query")` hack! **`ray_query.rs:133,139`** hardcodes `AccelerationStructureUpdateMode::Build` (**zero refit/Update!**). **`bindings.rs:235`** hardcodes `vertex_return: false` (**no triangle barycentric/vertex fetch!**). | Missing TLAS/BLAS `Update` mode & `vertex_return` for dynamic `JointPalette` meshes/volumes. |
| **`bindless_textures`** | Mapped in `shader.rs:37` & `schedule.rs:48` | **`crates/loft-runner/src/interop.rs:97,225`** explicitly **rejects `binding.count.is_some()`** with `Err(RunnerError::Unsupported("texture binding arrays"))`! | **Spec falsely implies bindless works end-to-end.** `check_texture` and `bind_slot` both hard-error on binding arrays! |
| **`var<workgroup>`** | Supported in WGSL | `online_nrc.wgsl:78` allocates `8192 f32` = **32 KiB** (Apple Silicon's hard max = **1 workgroup/core cliff!**) even though `nrc_grad` only touches `lid_x < 256`! | `naga_fuse` does not track/cap summed `entry_workgroup_bytes` when merging stages. |
| **`push_constants` / immediate data** | **MISSING (0% wired)** | **`crates/loft-runner/src/encode.rs:145`** & **`mips.rs:126`** hardcode `immediate_size: 0`! **`crates/loft-runner/src/bindings.rs:64`** rejects `AddressSpace::Immediate` with `AbiMismatch`! | Spec doesn't expose immediate/push data at all — forcing 256 B `StepUniform` dynamic buffer indirection for tiny 4–64 B per-dispatch constants! |
| **`indirect_dispatch` / `multi_draw_indirect`** | `indirect_dispatch` works; `MDI` flag mapped (`schedule.rs:48`) | `command.rs:98-105,213-220` only calls `draw_indirect` / `draw_indexed_indirect` — **never `multi_draw_indirect_count`**! | Spec omits GPU-driven `multi_draw_indirect_count` (essential for frustum/Hi-Z-culled mesh/foliage crowds). |
| **`depth` / `stencil` / `MSAA` render passes** | **Severely crippled** | **`command.rs:202`** hardcodes `resolve_target: None` (**MSAA literally cannot resolve!**). **`attachments.rs:15,19`** & **`command.rs:203`** hardcode `stencil: Default::default()`, `stencil_read_only: true`, `stencil_ops: None` (**zero stencil!**). **`attachments.rs:24,49`** hardcodes `CompareFunction::Less` for ALL internal targets (even under `ReverseOneToZero` host!). **`attachments.rs:15`** has zero `depth_bias` and no `LessEqual`/`GreaterEqual`/`Equal`/`Always`. **`attachments.rs:88`** hardcodes **`StoreOp::Store`** (**zero `StoreOp::Discard`**, burning TBDR DRAM bandwidth on every transient depth/color target!). | Completely ignored in `07_SPEC`! |
| **`blend` modes & MRT** | **Severely crippled** | **`loft-ir/src/execution.rs:78`** only has `Opaque`, `Additive`, `Alpha` (no premultiplied, multiply/modulate, min/max). **`command.rs:260`** applies **ONE** `blend` + `ColorWrites::ALL` identically across ALL MRT color attachments! | Breaks decals, glass absorption, and selective G-buffer writes (`albedo`+`normal` without clobbering `id`/`roughness`). |
| **`3D textures` & compact formats** | **Hard-blocked for `target`** | **`storage.rs:120`** & **`frame_pass.rs:394`** reject `depth_or_array_layers != 1` and `dim != D2` (**no 3D, no 2DArray, no Cube targets!**). **`storage.rs:112-117`** limits `ImageFormat` to ONLY **4 formats** (`Rg32Uint`, `Rgba16Float`, `Rgba32Float`, `Depth32Float`) — **NO `R16Float`, `Rg16Float`, `R32Float`, `R32Uint`, `Rg11b10Ufloat`, `Rgba8Unorm`/`Srgb`!** Forces single-channel AO/depth/variance/masks into **2×–4× bloated VRAM bandwidth**! | `07_SPEC` §3 Component A mentions "2D/3D texture" reflection, but `loft-runner` cannot allocate 3D/array/compact `target`s! |
| **Per-stage timestamp queries** | **Coarse wave-level only** | **`encode.rs:286-306`** merges all passes with the same `wave` into **one `ComputePass`** with **one `(start, end)` timestamp pair**! `schedule.rs:46` omits `TIMESTAMP_QUERY_INSIDE_PASSES` / `TIMESTAMP_QUERY_INSIDE_ENCODERS`. | `07_SPEC` §6 Gate 5 wants fused vs. unfused post-stage timings, yet there is **zero per-dispatch / per-fused-stage timestamp instrumentation**! |
| **Multi-tier hardware fallback** | Text-template only (`online_nrc.loft`) | **`online_nrc.loft:52-116`** uses `{{FAST_ENABLE}}`, `{{GRAD_SCALAR}}`, `{{WG_WORDS}}`, `{{ACC_GRAD}}`, `{{LOSS_REDUCE}}` text holes! | **Unresolved contradiction:** `07_SPEC` bans Loft preprocessor tokens inside `.wgsl`, yet gives **zero mechanism** to express `tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB)` vs `tier default`! |
| **WebGPU `ShaderSource::Naga` fallback** | Live branch in `encode.rs:248-252` | On `BrowserWebGpu`, `encode.rs:248` ignores `shader.ir` and sends raw **`blob.bytes`**! | **Silent breakage:** any `naga_link` / `naga_fuse` IR module MUST materialize `naga::back::wgsl::write_string` into `blob.bytes` for `BrowserWebGpu`, or WebGPU runs the unlinked/unfused shader or fails! |

*(Bonus trap spotted in `schedule.rs:45`: `INT_ATOMICS | PACKED_INT8_DOT` are unconditionally forced ON regardless of backend capability!)*

---

## 3. Auditing the Compile & Hot-Reload Latency Promises

`07_SPEC` §1 Invariant 1 promises:
- **Warm `loft check`:** `≤ 15 ms`
- **Cold scene check:** `≤ 350 ms`
- **WGSL-only hot reload (`POST /reload`):** `≤ 20 ms`
- Backing claim: *"BLAKE3-cached `naga::Module` + `wgpu::PipelineCache`"* + *"direct `wgpu::ShaderSource::Naga` skips WGSL text round-trips"*.

### 3.1 Where the Latency Actually Lives (Apple Silicon Metal vs. Claim)

| Stage | Realistic Latency | Spec Reality Check |
|---|---:|---|
| Loft parse + check + `naga_reflect` (warm BLAKE3 cache) | `4–16 ms` | **Achievable** for CPU-only `loft check`. |
| `naga::front::wgsl::parse` + `naga_link` + `naga::valid::Validator` | `2–15 ms` / module | Fine on warm hit if cached per-file by BLAKE3. |
| `wgpu::ShaderSource::Naga` (skipping WGSL print → re-parse) | Saves **`1–4 ms`** | Real, tiny win — **does NOT touch Metal compile!** |
| **`wgpu-hal` MSL emit + Apple `MTLLibrary` (`newLibraryWithSource` / `air-nt`) + `create_compute_pipeline`** | **`80–400 ms` per modified module** | **THE DOMINANT BOTTLENECK (10×–20× larger than the `≤ 20 ms` promise!).** |
| **`POST /reload` double-load bug (`tools/loft-tools/src/serve.rs:230-237`)** | **2× everything + full rebake** | Look at `serve.rs:233`: `session.load(scene, &[], Aov::Beauty, size).and_then(\|_\| session.load(scene, &[], Aov::Normal, size))` — **recompiles, reallocates ALL VRAM tables, and re-runs `on load` bakes TWICE synchronously!** |
| **`wgpu::PipelineCache` on macOS Metal** | **`0 ms` savings (unsupported)** | Metal has no `wgpu::PipelineCache` blob API (Vulkan/DX12 only). **AND** `crates/loft-native/src/lib.rs:124-126` calls `Runner::attach(...)` **without ever calling `.with_adapter(..., Some(pipeline_cache))`** — so it isn't even wired on Vulkan/DX12! |
| **Deep `naga::Module` clone (`crates/loft-runner/src/initialize.rs:84,95`)** | Extra RAM + CPU | `Instance` keeps full `naga_modules` alive forever and clones the entire map into `ComputeCache::prepare`. |
| **Single-module multi-entrypoint bloat (`online_nrc.wgsl` = 5 entries)** | Multiplies `MTLLibrary` time | `encode.rs:133` passes the entire module (all entrypoints) into `create_shader_module`. Editing 1 helper recompiles all 5 kernels. |

### 3.2 What Is Actually Required to Hit "Super Fast" Feel
1. **Honest Split SLA:**
   - **CPU check / IR link / param & table update:** `≤ 15 ms` warm.
   - **Single split-module WGSL reload (warm OS Metal cache):** `15–40 ms`; **cold shader edit on Metal:** `60–180 ms` (with **async swap** so interactive viewport stays at 60+ fps with zero frame hitch!).
2. **Fix `POST /reload` (`serve.rs:233`) immediately:** lazy-load `Aov::Normal` only when requested (instant **2×** speedup on every reload).
3. **Per-entrypoint module splitting** right after `naga_link` + DCE, before `create_shader_module`: each pass gets its own tiny BLAKE3-keyed `ShaderModule` so editing `lut.wgsl` never recompiles `vol_trace`, `mesh`, or `online_nrc`.
4. **In-place pipeline hot-swap** (diff by BLAKE3 of linked IR + `PipelineLayout` + `Canvas`): reuse unchanged `ComputePipeline`/`RenderPipeline`, **preserve all VRAM tables/buffers, and skip `on load` bakes** unless the init pass's own BLAKE3 changed!
5. **Async background pipeline compile + atomic swap:** compile new `MTLLibrary` on a worker thread (building on `encode.rs:80` `create_all`), keep rendering the previous valid pipeline until the new one finishes, swap cleanly next frame.
6. **Two-mode fusion:** `--no-fuse` (default for interactive editing — compiles only the edited 1-stage kernel!) vs `--fuse` (default for benchmark/capture/release!).

---

## 4. Missing Hardware & Pass-Graph Primitives for SOTA+ Rendering & Motion

To actually **beat** SOTA engines (Unreal/Frostbite/Cycles-GPU) rather than just hitting parity with smaller glue code, `07_SPEC` is still missing these concrete pass-graph/hardware primitives:

1. **Transient Render-Graph Memory Aliasing Pool:** Lifetime-interval allocator (`[first_write, last_read]`) aliasing disjoint transient textures/buffers across frames (cuts VRAM **2×–5×** for multi-pass bloom/halation/GTAO/AOV graphs).
2. **Generalized Mip-Chain Pyramid Passes:** `crates/loft-runner/src/mips.rs:24-31` is hardcoded to **2D `Rgba16Float` box downsample** only. SOTA needs pluggable mip reductions: **min/max Hi-Z pyramid** (`R32Float` for GPU occlusion culling & screen-space raytracing), **dual-Kawase / separable Gaussian pyramid** (`Rg11b10Ufloat` / `Rgba16Float` for bloom, halation, soft shadows, glare), and **2DArray/3D mipmaps**.
3. **Compact & Multi-Dimensional `target` Formats:** Add `R16Float`, `Rg16Float`, `R32Float`, `R32Uint`, `Rg11b10Ufloat`, `Rgba8Unorm`, `Rgba8UnormSrgb`, `Depth24PlusStencil8`, plus `D2Array`/`D3`/`Cube` targets (`storage.rs:112-128`, `frame_pass.rs:394`). Huge immediate bandwidth cut (`Rg11b10Ufloat` = **2× less bandwidth** than `Rgba16Float` for HDR color; `R16Float` = **4× less** than `Rgba16Float` for AO/luminance/masks!).
4. **Hardware `ray_query` Dynamic TLAS/BLAS Refit (`Update` Mode) + `vertex_return`:** `ray_query.rs:133,139` forces full `Build` every frame and `bindings.rs:235` forces `vertex_return: false`. For animated `JointPalette` meshes, cloth, hair, and `VolField` proxy bounds, add `AccelerationStructureUpdateMode::Update` (fast in-place refit) + optional `vertex_return: true` (direct HW barycentric fetch without extra index/position buffer indirection) + GPU-driven instance-transform-to-TLAS rebuild.
5. **Read-Write Storage Texture & Subpass Tile-Memory Support:** Pair `ReadWrite` storage texture hazard checking with Metal/TBDR `StoreOp::Discard` (`DontCare`) for non-persistent targets and real **MSAA `resolve_target`** (`command.rs:202`).
6. **Push Constants / Immediate Data (`immediate_size` > 0):** Unblock `AddressSpace::Immediate` in `bindings.rs:64` and `encode.rs:145` (even a 64–128 B push block eliminates dynamic uniform buffer binding churn for mip level indices, pass seeds, tile origins, and per-draw IDs).
7. **Per-Stage / Per-Dispatch Timestamp Queries:** Add `TIMESTAMP_QUERY_INSIDE_PASSES` / opt-in pass-splitting for profiling mode (`loft profile`) so authors can measure every pass (and compare fused vs. unfused chains directly on real GPU ticks!).
8. **Wave-Level `multi_draw_indirect_count` + Async Compute Queue Hint:** Wire `QueueClass::Compute` (already declared in `loft-ir`) and `multi_draw_indirect_count` so shadow/depth rasterization overlaps with NRC/particle/skinning compute where the host exposes async queues.

---

## 5. Concrete Patch List for `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md` (Top 8 Fixes)

Bake these exact 8 edits into `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md` before Wave 2 implementation starts:

1. **Patch §3 Component C (`naga_fuse`) — Cost-Bounded Fusion + Escape Hatches + TBDR Target Selection:**
   - Replace *"maximal contiguous run"* with a **cost-bounded fusion pass**: enforce hard breaks on `(extent_scale, sample_count)` mismatch, `trace`/`ray_query` boundaries, summed `workgroup_bytes > 16 KiB` (portable) / `32 KiB` (fast), non-uniform barriers/atomics, and register/fetch caps (`<= 8` sampled reads, `<= 48` est. live `f32`).
   - Fix the **pointwise proof** to forbid `ReadWrite` storage races, ping-pong non-`coord` aliasing, and implicit-LOD `textureSample`/`dpdx`/`dpdy` on `@compute` targets; extend `|>` to support DAG fan-out (named intermediates).
   - Add **`@no_fuse`**, **`@tile`** (fullscreen `@fragment` for Apple Silicon TBDR + `StoreOp::Discard`), **`@compute(wg: ...)`**, and **`--no-fuse`** interactive dev mode.
2. **Patch §3 Component B (`naga_link`) — Per-Entry Capability Isolation + WebGPU Materialization + Entrypoint Splitting:**
   - Pass real `naga_capabilities(features)` into `naga_ir::validate` (`crates/loft-emit/src/naga_ir/mod.rs:56-58`, currently `Capabilities::empty()`!).
   - Track capabilities **per-entrypoint** and strip dead `enable` flags during DCE so linking an `f16`/`subgroups`/`float32_atomics` helper never taints a `tier default` entrypoint.
   - Materialize linked/fused IR back to WGSL bytes via `naga::back::wgsl::write_string` for `BrowserWebGpu` (`encode.rs:248`).
   - Split linked modules **per-entrypoint** before `create_shader_module` so hot-reloading 1 kernel never recompiles 4 sibling `MTLLibrary` kernels.
3. **Patch §3 / §1 Invariant 4 — Define Standalone-Valid Multi-Tier WGSL Contract:**
   - Explicitly replace `online_nrc.wgsl`'s `{{FAST_ENABLE}}` / `{{GRAD_SCALAR}}` / `{{WG_WORDS}}` templates with a **clean tier-module pattern**: shared pure-`f32` helper file (`online_nrc_common.wgsl`) imported via `use wgsl` by thin `online_nrc_fast.wgsl` (`f16` + `subgroups` + `atomic<f32>`) and `online_nrc_default.wgsl` (`f32` + `atomic<i32>`), keeping all three 100% standalone `naga`-valid!
   - Also cap `online_nrc`'s `nrc_wg_scratch` to what it actually uses (`256–1024 f32`, **not** `8192 f32` = 32 KiB) so Apple Silicon cores aren't throttled to 1 workgroup/core.
4. **Patch §1 Invariant 1 — Honest Hot-Reload SLA + Real Caching Architecture:**
   - Split the latency gate honestly: **CPU `loft check` + IR link + param/table update `≤ 15 ms` warm**; **single split-module WGSL reload `15–40 ms` warm OS cache / `60–180 ms` cold `MTLLibrary` compile** (with **async background compile + atomic swap**).
   - Fix `tools/loft-tools/src/serve.rs:233` (`POST /reload` double-loading `Aov::Beauty` + `Aov::Normal` and rebaking `on load`!) and add **in-place per-pass pipeline diffing** (preserving VRAM tables & bakes).
   - Note that `wgpu::PipelineCache` is **Vulkan/DX12-only** (no-op on Metal) and **must actually be wired** into `crates/loft-native/src/lib.rs:124-126` (`.with_adapter(..., Some(cache))`). Remove the unnecessary `modules.clone()` at `initialize.rs:84`.
5. **Patch §5 / §4 — Fix `loft-runner` Core Hardware Plumbing (Low-LOC High-ROI):**
   - **`storage.rs:112-129` + `frame_pass.rs:394`:** Expand `ImageFormat` with `R16Float`, `Rg16Float`, `R32Float`, `R32Uint`, `Rg11b10Ufloat`, `Rgba8Unorm`/`Srgb`, `Depth24PlusStencil8` + enable `D2Array`/`D3`/`Cube` targets (2×–4× bandwidth win on HDR/AO/masks!).
   - **`attachments.rs:12-26,88` + `command.rs:202-203,260`:** Add `StoreOp::Discard` for non-persistent targets, real MSAA `resolve_target`, `stencil` + `depth_bias` + full `CompareFunction` (honor `ReverseOneToZero` for internal targets!), and per-MRT `BlendState` + `ColorWrites` (plus premultiplied/min/max/multiply).
   - **`encode.rs:145` + `bindings.rs:64`:** Enable `immediate_size` / `AddressSpace::Immediate` push constants (64–128 B).
   - **`interop.rs:97,225`:** Remove the `Unsupported("texture binding arrays")` stub so `BINDLESS_TEXTURES` actually works end-to-end!
6. **Patch §5 — Add Transient Render-Graph Lifetime Pool & Generalized Mip Pyramids:**
   - Lifetime-alias transient `Attachment`/`Buffer` allocations by `(format, extent, samples, usage)` across disjoint `[first_write, last_read]` intervals.
   - Generalize `mips.rs` beyond 2D `Rgba16Float` box-filter to support **`min/max` Hi-Z**, **dual-Kawase/separable Gaussian** pyramids (bloom/halation), and `R16Float`/`R32Float`/`Rg11b10Ufloat`/`D3`/`D2Array`.
7. **Patch §4 / §1 — Upgrade Hardware `ray_query` for Dynamic Scenes:**
   - Delete the string `.contains("wgpu_ray_query")` hack in `shader.rs:146-147` (derive `RAY_QUERY` from Naga IR directly).
   - Add `AccelerationStructureUpdateMode::Update` (in-place TLAS/BLAS refit) and optional `vertex_return: true` (`ray_query.rs:133,139`, `bindings.rs:235`) for moving `JointPalette` meshes and volumes.
8. **Patch §6 Gate 5 — Make GPU Timing Measurements Real:**
   - Do not benchmark fused vs. unfused post passes through `encode.rs:286`'s wave-coalesced single `(start, end)` timestamp pair! Gate profiling mode on **per-dispatch timestamps** (`TIMESTAMP_QUERY_INSIDE_PASSES` when supported, else 1-pass-per-encoder split in `--profile` mode) and add a **register-spill / `entry_workgroup_bytes` telemetry field** to `loft profile` / `loft inspect --json`.

---

## Quick Ground-Truth Citation Index
- `crates/loft-runner/src/encode.rs:80,133,145,248-252,286-306` (worker compile, `immediate_size: 0`, `BrowserWebGpu` raw-bytes fallback, wave-merged timestamps)
- `crates/loft-runner/src/attachments.rs:12-26,49,88` (no stencil/bias/min-max compare, internal `Less` even under `ReverseOneToZero`, hardcoded `StoreOp::Store`)
- `crates/loft-runner/src/command.rs:202-203,260` (hardcoded `resolve_target: None`, `stencil_ops: None`, single MRT blend/`ColorWrites::ALL`)
- `crates/loft-runner/src/bindings.rs:64,235` (`AddressSpace::Immediate` rejected, `vertex_return: false` hardcoded)
- `crates/loft-runner/src/storage.rs:112-137` (4 `ImageFormat`s only, D2 non-array only, zero transient target aliasing)
- `crates/loft-runner/src/interop.rs:97,225` (`BINDLESS_TEXTURES` / `binding.count.is_some()` hard-rejected)
- `crates/loft-runner/src/ray_query.rs:133,139` (`AccelerationStructureUpdateMode::Build` hardcoded, zero refit)
- `crates/loft-runner/src/mips.rs:24-31,126` (2D `Rgba16Float` box-only mips, `immediate_size: 0`)
- `crates/loft-runner/src/schedule.rs:43-53` (`INT_ATOMICS | PACKED_INT8_DOT` forced ON, missing `TIMESTAMP_QUERY_INSIDE_PASSES`)
- `crates/loft-runner/src/initialize.rs:84,95` (`modules.clone()` + retained `naga_modules`)
- `crates/loft-emit/src/naga_ir/mod.rs:56-58` (`Capabilities::empty()` hardcoded in `validate`)
- `crates/loft-passes/src/shader.rs:27-37,146-147` (`"wgpu_ray_query"` string hack)
- `crates/loft-passes/src/frame_pass.rs:394` (`dim: D2, arrayed: false`, `Rgba16Float|Rgba32Float` storage only)
- `crates/loft-native/src/lib.rs:124-126` (`Runner::attach` never wires `adapter` or `PipelineCache`)
- `tools/loft-tools/src/serve.rs:230-237` (`POST /reload` double-compiles `Beauty` + `Normal` and rebakes `on load`)
- `stdlib/lighting/online_nrc.loft:52-116` & `online_nrc.wgsl:68,78` (`{{GRAD_SCALAR}}` tier-template contradiction + `32 KiB` `nrc_wg_scratch`)
- `stdlib/post/{grade_aov,lut,optics}.wgsl` (6-AOV fetch, divergent `shipMask` early exit, 4-tap `Lut3dNodes` + 5-way shaper switch, 36-hash grain octaves)
