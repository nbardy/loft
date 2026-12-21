# Loft v2.1 IR Rework — Architect B Handoff Specification (Workers H6–H10)

**Owner:** Neon Chief Architect B (Runner, Hardware, Tooling & Stdlib)  
**Target Swarm:** 5 × `Gemini Hydrogen (High)` code-only workers (**H6, H7, H8, H9, H10**)  
**Worktree Root (EXCLUSIVELY here — NEVER touch `~/git/loft` or any other checkout):**  
`/Users/nicholasbardy/git/_wt/loft-v2-ir-rework` (branch `feat/loft-v2-ir-rework`, base `db887301`)  
**Execution Mode:** **`LOFT_NO_COMPILE=1`** — ZERO `cargo`, `rustc`, or `tools/dev.sh` invocations inside worker lanes. Every Rust/Loft/WGSL/Python file MUST be written 100% compiler-ready and lint-clean in a single coherent pass for the single downstream integration compile.

---

## 1. Global Invariants & Verified Toolchain Constraints

### 1.1 Exact Workspace Versions & Features (Verified from `Cargo.toml`)
- **Rust Edition & MSRV:** `edition = "2024"`, `rust-version = "1.99.1"` (`if let ... && ...` let-chains are valid and idiomatic throughout the workspace).
- **`wgpu`:** `version = "=30.0.1"`, `default-features = false`, `features = ["std", "parking_lot", "metal", "vulkan", "wgsl", "naga-ir"]` (`Cargo.toml:13`).
- **`naga`:** `version = "=30.0.1"`, `default-features = false`, `features = ["wgsl-in"]` (`Cargo.toml:14`).
  - **CRITICAL TRAP #1:** `crates/loft-runner/Cargo.toml` uses `naga.workspace = true` (ONLY `wgsl-in`) — **`naga::back::wgsl` (`wgsl-out`) is NOT enabled in `loft-runner`!** Do NOT import `naga::back::wgsl` anywhere in `loft-runner`!
  - **CRITICAL TRAP #2:** `crates/loft-cli/Cargo.toml` lists `naga.workspace = true` ONLY in `[dev-dependencies]`, **NOT** `[dependencies]`! Do NOT import `naga::` anywhere in `crates/loft-cli/src/test_gpu.rs`! Route all WGSL/Naga parsing through `loft_runner::gpu_test`.
- **`wgpu-naga-bridge`:** `version = "=30.0.1"` in `crates/loft-runner/Cargo.toml:17` (exposes `features_to_naga_capabilities`, `create_validator`, `map_storage_format_from_naga`).

### 1.2 Mandatory Workspace Lints (`Cargo.toml:20-30`) — Every Violation Fails CI
All crates (`loft-runner`, `loft-cli`, `loft-tools`) inherit `[lints] workspace = true`:
1. **`unsafe_code = "deny"`** — ZERO `unsafe` blocks anywhere in H6–H9.
2. **`clippy::wildcard_enum_match_arm = "deny"`** — **NEVER write `_ => ...` when matching ANY enum** (including `wgpu::BindingType`, `wgpu::TextureDimension`, `wgpu::TextureFormat`, `naga::AddressSpace`, `naga::TypeInner`, `loft_ir::ImageFormat`, `loft_ir::BlendMode`, `loft_ir::CullMode`, `Resource`, `TextureBinding`, `Bound`, `Pass`, `PassRun`, etc.). List EVERY variant explicitly! (Note: `_` inside struct field destructuring like `BindingType::AccelerationStructure { .. }` is allowed; wildcard *arms* like `_ => ...` are DENIED!)
3. **`clippy::float_cmp_const = "deny"`** — **NEVER compare floats with `==` or `!=` against a constant** (e.g., NEVER write `x == 0.0` or `x != 0.0`!). Use `(x.to_bits() & 0x7fff_ffff) == 0` for signed-zero equality, `x.abs() <= eps`, or `x <= 0.0`.
4. **`clippy::dbg_macro = "deny"`, `clippy::todo = "deny"`, `clippy::unimplemented = "deny"`**.
5. **`clippy::clone_on_ref_ptr = "warn"`** — Always write `Arc::clone(&x)` instead of `x.clone()` on `Arc<T>`.

### 1.3 Cross-Target & Dependency Isolation Gates (`tools/check.sh`)
- **`wasm32-unknown-unknown` build gate (`tools/check.sh wasm`):** `crates/loft-runner` MUST compile cleanly for `--target wasm32-unknown-unknown`!
  - Do NOT use `std::time::Instant`, `std::thread`, or `std::fs` unconditionally in `crates/loft-runner/src/`.
  - Reuse `crate::readback::read_buffer_f32` in `gpu_test.rs` (it already has the `#[cfg(not(target_arch = "wasm32"))]` / `#[cfg(target_arch = "wasm32")]` split!).
- **Runner-compiler isolation (`tools/check.sh static:15-19`):** `loft-runner` MUST NEVER depend on `loft-passes` or `loft-emit`.
- **Python syntax gate (`tools/check.sh static:26`):** `uv run --no-project python -m py_compile tools/*.py` runs on every `.py` in `tools/`. `tools/wgsl_lint.py` and `tools/lines.py` MUST use Python 3 standard library only (zero third-party imports).
- **LOC Ratchet Awareness (`tools/lines.py:39-44`):**
  - Current HEAD `crates/` total is **`25,303` `scc` Code** (ratchet tightened by H9 from `33,895 → 25,500`).
  - Current HEAD `loft-runner` is **`3,409` `scc` Code** against a `3,474` sub-ceiling (only **65 LOC** of existing headroom!). Workers H6, H7, H8 MUST keep every new file/edit maximally concise and idiomatic (avoid verbose boilerplate, redundant doc walls, or dead helpers) and **NEVER** put `#[cfg(test)]` blocks inside `crates/loft-runner/src/`!

### 1.4 Verified `wgpu = "=30.0.1"` Exact API Cheat Sheet (ZERO Hallucinations!)
Verified directly against `wgpu 30.0.1` docs & live worktree code:
- **Acceleration Structure Update Mode:**
  - `wgpu::AccelerationStructureUpdateMode::Build`
  - `wgpu::AccelerationStructureUpdateMode::PreferUpdate` (**NOT** `::Update`! Writing `::Update` will NOT compile!)
- **Acceleration Structure Flags:**
  - `wgpu::AccelerationStructureFlags::ALLOW_UPDATE`
  - `wgpu::AccelerationStructureFlags::ALLOW_RAY_HIT_VERTEX_RETURN`
  - `wgpu::AccelerationStructureFlags::PREFER_FAST_TRACE`
  - `wgpu::AccelerationStructureFlags::PREFER_FAST_BUILD`
- **Ray Hit Vertex Return Feature:**
  - `wgpu::Features::EXPERIMENTAL_RAY_HIT_VERTEX_RETURN`
- **Immediate Data / Push Constants (wgpu 30 replaced `PUSH_CONSTANTS`):**
  - Feature: `wgpu::Features::IMMEDIATES`
  - Limit: `device.limits().max_immediate_size` (`u32`, bytes)
  - Layout field: `wgpu::PipelineLayoutDescriptor { label, bind_group_layouts, immediate_size: u32 }` (already present at `encode.rs:145`)
  - Pass methods: `ComputePass::set_immediates(offset: u32, data: &[u8])`, `RenderPass::set_immediates(offset: u32, data: &[u8])`
- **Bindless Texture Arrays:**
  - Sampled texture arrays: `wgpu::Features::TEXTURE_BINDING_ARRAY`
  - Storage texture arrays: `wgpu::Features::TEXTURE_BINDING_ARRAY | wgpu::Features::STORAGE_RESOURCE_BINDING_ARRAY`
  - Binding resource: `wgpu::BindingResource::TextureViewArray(&[&wgpu::TextureView])` (note double-reference lifetime — see §2.4 & H8!)
- **Inside-Pass Timestamps:**
  - Features: `wgpu::Features::TIMESTAMP_QUERY`, `wgpu::Features::TIMESTAMP_QUERY_INSIDE_ENCODERS`, `wgpu::Features::TIMESTAMP_QUERY_INSIDE_PASSES`
  - Pass method: `ComputePass::write_timestamp(&mut self, query_set: &wgpu::QuerySet, query_index: u32)`
  - Note: Apple Silicon TBDR does NOT support `TIMESTAMP_QUERY_INSIDE_PASSES`; always gate dynamically on `device.features().contains(wgpu::Features::TIMESTAMP_QUERY_INSIDE_PASSES)` and fall back seamlessly to pass-boundary `ComputePassTimestampWrites`!

### 1.5 Strict Disjoint File Ownership Matrix (Zero Overlap Across H1–H10)

| Worker | Owned Files (EXCLUSIVE write rights) | Forbidden Files (READ-ONLY) |
|---|---|---|
| **H6** | **NEW** `crates/loft-runner/src/gpu_test.rs`<br>`crates/loft-runner/src/lib.rs`<br>**NEW** `crates/loft-cli/src/test_gpu.rs` | `crates/loft-cli/src/{main.rs,lib.rs}` (H5)<br>`crates/loft-runner/src/encode.rs` (H8)<br>All `Cargo.toml` files |
| **H7** | `crates/loft-runner/src/attachments.rs`<br>`crates/loft-runner/src/command.rs`<br>`crates/loft-runner/src/storage.rs` | `crates/loft-ir/*` (NEVER touch!)<br>`crates/loft-runner/src/{embed.rs,encode.rs,interop.rs}` |
| **H8** | `crates/loft-runner/src/interop.rs`<br>`crates/loft-runner/src/bindings.rs`<br>`crates/loft-runner/src/encode.rs`<br>`crates/loft-runner/src/ray_query.rs`<br>`crates/loft-runner/src/schedule.rs` | `crates/loft-runner/src/{lib.rs,attachments.rs,command.rs,storage.rs,embed.rs,initialize.rs}`<br>`crates/loft-runner/Cargo.toml` |
| **H9** | `tools/loft-tools/src/serve.rs`<br>**NEW** `tools/wgsl_lint.py`<br>`tools/lines.py` | `tools/loft-tools/src/{dag.rs,render.rs,dump.rs}` |
| **H10** | `stdlib/post/optics.loft`<br>**NEW** `stdlib/post/looks.loft`<br>**NEW** `stdlib/post/pipeline.loft`<br>**NEW** `stdlib/post/pipeline.wgsl`<br>**NEW** `tests/gpu_post_parity.wgsl`<br>`stdlib/INDEX.md` | `stdlib/post/{display.loft,grade_aov.*,lut.*,lut3d.*,optics.wgsl,cinema_looks.wgsl}`<br>`scenes/smoke_post_lut_optics.*` |

---

## 2. Locked Shared Cross-Seam API Contracts (VERBATIM)

Every signature below is **FROZEN**. Workers on both sides of a seam MUST implement these exact types, module paths, parameter orders, and return types verbatim.

### 2.1 Seam A: H6 (`lib.rs`) ↔ H8 (`encode.rs`) — `hot_swap_naga_module`

In **`crates/loft-runner/src/lib.rs` (H6)**, inside `impl Runner` right after `hot_swap_module`:
```rust
    pub fn hot_swap_naga_module(
        &mut self,
        id: InstanceId,
        module: ModuleId,
        ir: naga::Module,
        fallback_wgsl: Option<&str>,
    ) -> Result<()> {
        let (device, adapter, cache, clock) = (
            Arc::clone(&self.device),
            self.adapter.clone(),
            self.pipeline_cache.clone(),
            self.pipeline_clock,
        );
        let inst = self.instance(id)?;
        encode::hot_swap_naga_module(
            &device,
            adapter.as_ref(),
            cache.as_ref(),
            clock,
            inst,
            module,
            ir,
            fallback_wgsl,
        )
    }
```

In **`crates/loft-runner/src/encode.rs` (H8)** (which has `use super::*;` and private access to `Instance`):
```rust
#[allow(clippy::too_many_arguments)]
pub(super) fn hot_swap_naga_module(
    device: &wgpu::Device,
    adapter: Option<&wgpu::Adapter>,
    cache: Option<&wgpu::PipelineCache>,
    clock: Option<fn() -> Duration>,
    inst: &mut Instance,
    module: ModuleId,
    ir: naga::Module,
    fallback_wgsl: Option<&str>,
) -> Result<()>
```

### 2.2 Seam B: H6 (`gpu_test.rs` & `test_gpu.rs`) ↔ H5 (`loft-cli/src/main.rs`)

In **`crates/loft-runner/src/lib.rs` (H6)**, add:
```rust
pub mod gpu_test;
```

In **`crates/loft-runner/src/gpu_test.rs` (H6)**, export verbatim:
```rust
pub const DEFAULT_TEST_OUT_WORDS: usize = 64;

pub enum TestShader<'a> {
    Wgsl(&'a str),
    Naga(naga::Module),
}

pub fn discover_compute_entries(wgsl: &str, features: wgpu::Features) -> Result<Vec<String>>

pub fn run_wgsl_compute_test(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    shader: TestShader<'_>,
    entry: &str,
    inputs_f32: &[f32],
    workgroups: [u32; 3],
) -> Result<Vec<f32>>

pub fn run_wgsl_compute_test_sized(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    shader: TestShader<'_>,
    entry: &str,
    inputs_f32: &[f32],
    output_words: usize,
    workgroups: [u32; 3],
) -> Result<Vec<f32>>
```

In **`crates/loft-cli/src/test_gpu.rs` (H6)**, export verbatim so H5 can register `mod test_gpu;` and `"test-gpu" => test_gpu::run(&args[1..]),` (and `"test"` with `--gpu`) in `crates/loft-cli/src/main.rs`:
```rust
pub(crate) fn run(args: &[String]) -> Result<(), loft_cli::budget::Failure>
```
*(CLI contract: `loft test-gpu <file.wgsl> [--entry <name>] [--workgroups X[,Y[,Z]]] [--words N] [--json]`, and also accepts/strips a leading `--gpu` token if invoked via `loft test --gpu ...`!)*

### 2.3 Seam C: H6 (`gpu_test.rs` & `test_gpu.rs`) ↔ H10 (`tests/gpu_post_parity.wgsl`) — `TestOut` Buffer ABI

Every standalone GPU test shader (`tests/gpu_post_parity.wgsl` and all future `loft test-gpu` shaders) adheres to this exact `@group(0)` ABI:
```wgsl
@group(0) @binding(0) var<storage, read> test_in: array<f32>;
@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;
```
*(Compatibility note: `gpu_test.rs` reflects `@group(0)` bindings from Naga `FunctionInfo` for the target entrypoint. If a minimal test omits `test_in` and binds `var<storage, read_write>` at `@group(0) @binding(0)`, `gpu_test.rs` binds that slot as `output_buf` automatically. Canonical multi-test suites like `tests/gpu_post_parity.wgsl` declare BOTH `(0, 0)` read-only `test_in` and `(0, 1)` read-write `test_out`.)*

**Standardized `test_out: array<f32>` Word Contract (default 64 `f32` words = 256 bytes, zero-initialized before each dispatch):**
- `test_out[0]` — **Status word:** `0.0` (exact finite zero: `status.is_finite() && (status.to_bits() & 0x7fff_ffff) == 0`) = **PASS**; any nonzero or non-finite value = **FAIL** (convention: integer failing assertion ID `1.0`, `2.0`, `3.0`, … or residual magnitude).
- `test_out[1]` — **Max observed error / residual** (`f32`, `0.0` if exact; recorded on both pass and fail for `--json` reporting).
- `test_out[2]` — **Actual value** of the failing assertion (or summary metric on pass).
- `test_out[3]` — **Expected value** of the failing assertion (or summary metric on pass).
- `test_out[4..]` — Optional per-subtest residuals / diagnostics.

### 2.4 Seam D: H7 (`storage.rs`) ↔ H8 (`interop.rs`) — `TextureBinding::BoundArray`

`TextureBinding` is exhaustively matched ONLY in `interop.rs` (H8) and `storage.rs:146,173` (H7) (verified across every file in `crates/loft-runner/src/`; `initialize.rs:124` uses `matches!(..., Vacant)`). To unlock true bindless texture arrays (`BINDLESS_TEXTURES`) with zero enum-match breakage:
- **In `crates/loft-runner/src/interop.rs` (H8):**
  ```rust
  pub enum TextureBinding {
      Vacant,
      Declared(TextureContract),
      Bound(TextureContract, Arc<wgpu::Texture>),
      BoundArray(TextureContract, Vec<Arc<wgpu::Texture>>),
  }
  ```
- **In `crates/loft-runner/src/storage.rs` (H7):**
  Handle `Resource::Texture(TextureBinding::BoundArray(..))` explicitly in BOTH `validate_table_image_resize` (line 146) and `recreate_table_image` (line 173) — specifically treat `BoundArray(..)` as non-auto-resizable (`Ok(())` in validate, `Ok(false)` in recreate, matching `Vacant | Declared(_)`).

### 2.5 Seam E: H7 (`attachments.rs` & `command.rs`) ↔ Unowned Callers (`embed.rs`, `tests/attachments.rs`)

**DO NOT BREAK THESE EXISTING SIGNATURES OR STRUCT LITERALS:**
1. `pub struct Attachments { pub colors: Box<[TargetDesc]>, pub depth: Option<DepthDesc>, pub samples: u8 }` — **`tests/attachments.rs:141-145` constructs this literal directly! Do NOT add fields to `Attachments`!**
2. `Attachments::canvas(...) -> Result<Canvas>`, `Attachments::views(...) -> (Vec<Color>, Option<Depth>)`, `Attachments::views_with_persistence(...) -> (Vec<Color>, Option<Depth>)` — keep ALL 3 signatures 100% unchanged! Add `Attachments::views_with_options(...)` for `StoreOp::Discard` / MSAA `resolve_target` / `stencil_ops`.
3. `tests/attachments.rs:110` asserts `ops.store == StoreOp::Store` for **host** views returned by `Attachments::views(...)` — host color/depth MUST always use `StoreOp::Store`; `StoreOp::Discard` is ONLY for internal transient/discardable attachments!
4. `tests/attachments.rs:148` asserts `canvas.depth_layout().unwrap().stencil_read_only == true` by default — `Canvas` MUST default to `stencil_read_only: true`.
5. `Canvas` and `RasterRecipe` BOTH derive `Clone, PartialEq, Eq` (`attachments.rs:10`, `command.rs:235`). **NEVER put raw `f32` or `wgpu::DepthBiasState` directly as a field of `Canvas`** (`wgpu::DepthBiasState` does NOT implement `Eq`!). Store `f32` bias values as `u32` bits (`slope_scale.to_bits()`) and reconstruct `wgpu::DepthBiasState` inside `Canvas::depth_state()`.
6. `RasterRecipe::new(canvas, layout, draw, cull, additive)` (`command.rs:240`) is called by `embed.rs:94` — keep its exact signature unchanged and add a builder method `RasterRecipe::with_target_states(...)` for per-MRT blend/write-mask states!
7. `Pass::Render { colors, depth, rasters }` is constructed by `embed.rs:68,85` and `command.rs:97` — do NOT add fields to `Pass::Render`! Carry `resolve_target: Option<TextureView>` on `Color` and `stencil_ops: Option<Operations<u32>>` on `Depth` (verified: ZERO files outside `attachments.rs` construct `Color { .. }` or `Depth { .. }` literals!).

---

## 3. Worker H6 Blueprint — Headless GPU Micro-Test Harness & `hot_swap_naga_module`

### Owned Files
1. **NEW** `crates/loft-runner/src/gpu_test.rs`
2. **EDIT** `crates/loft-runner/src/lib.rs`
3. **NEW** `crates/loft-cli/src/test_gpu.rs`

### Exact Verified Context
- `crates/loft-runner/src/lib.rs:1-25`: module list (`pub mod attachments; ... pub mod storage;`) and re-exports.
- `crates/loft-runner/src/lib.rs:202-214`: existing `Runner::hot_swap_module(&mut self, id: InstanceId, module: ModuleId, wgsl: &str) -> Result<()>`.
- `crates/loft-runner/src/readback.rs:202-204`: `pub fn read_buffer_f32(device: &wgpu::Device, queue: &wgpu::Queue, buffer: &wgpu::Buffer) -> Result<Vec<f32>>` (already `wasm32`-safe!).
- `crates/loft-runner/src/bindings.rs:125-127`: `pub(crate) fn validator(features: wgpu::Features, downlevel: wgpu::DownlevelFlags) -> naga::valid::Validator`.
- `crates/loft-format/src/wgsl.rs:32-36`: `pub fn parse(source: &str, capabilities: Capabilities) -> Result<Module, ParseError>`.
- `crates/loft-native/src/lib.rs:15-18`: `pub struct Gpu { pub device: wgpu::Device, pub queue: wgpu::Queue, pub adapter: String, ... }` and `pub fn gpu() -> Result<Gpu, String>`.
- `crates/loft-cli/src/lib.rs:5,37-42`: `pub use loft_native as native;`, `pub fn flag(args: &mut Vec<String>, name: &str) -> Result<Option<String>, Failure>`.
- `crates/loft-cli/src/budget.rs:4-11`: `Failure::{Compile, Truth, Parity, Load, Usage, Device, Budget}` (`Truth` exits with code 2, `Compile` exits with code 1, `Usage` exits with code 5, `Device` exits with code 6).

### Step-by-Step Implementation Spec

#### 3.1 `crates/loft-runner/src/gpu_test.rs` (~120 LOC)
1. Imports:
   ```rust
   //! Headless `wgpu` compute micro-test runner (`<30 ms`, zero window/surface overhead).
   use crate::{Result, RunnerError, bindings, readback};
   use std::borrow::Cow;
   use wgpu::util::DeviceExt;
   ```
2. Export verbatim: `DEFAULT_TEST_OUT_WORDS = 64`, `pub enum TestShader<'a> { Wgsl(&'a str), Naga(naga::Module) }`, `discover_compute_entries`, `run_wgsl_compute_test`, `run_wgsl_compute_test_sized` (exact signatures in §2.2).
3. `discover_compute_entries(wgsl: &str, features: wgpu::Features) -> Result<Vec<String>>`:
   - `let caps = wgpu_naga_bridge::features_to_naga_capabilities(features, wgpu::DownlevelFlags::all());`
   - `let ir = loft_format::wgsl::parse(wgsl, caps).map_err(|e| RunnerError::InvalidShader(e.emit_to_string(wgsl)))?;`
   - Return `Ok(ir.entry_points.iter().filter(|ep| ep.stage == naga::ShaderStage::Compute).map(|ep| ep.name.clone()).collect())`.
4. `run_wgsl_compute_test(...)`: delegates directly to `run_wgsl_compute_test_sized(device, queue, shader, entry, inputs_f32, DEFAULT_TEST_OUT_WORDS, workgroups)`.
5. `run_wgsl_compute_test_sized(...)`:
   - Validate `workgroups`: if `workgroups.contains(&0)` or any axis `> device.limits().max_compute_workgroups_per_dimension`, return `Err(RunnerError::Capacity)`.
   - Validate `output_words`: `let out_words = output_words.max(1);` and check `(out_words as u64).checked_mul(4).is_none_or(|b| b > device.limits().max_buffer_size)` → `Err(RunnerError::Capacity)`.
   - Parse / retain WGSL source for `BrowserWebGpu` fallback:
     ```rust
     let features = device.features();
     let downlevel = wgpu::DownlevelFlags::all();
     let caps = wgpu_naga_bridge::features_to_naga_capabilities(features, downlevel);
     let (ir, raw_wgsl) = match shader {
         TestShader::Wgsl(src) => (
             loft_format::wgsl::parse(src, caps).map_err(|e| RunnerError::InvalidShader(e.emit_to_string(src)))?,
             Some(src),
         ),
         TestShader::Naga(module) => (module, None),
     };
     let info = bindings::validator(features, downlevel)
         .validate(&ir)
         .map_err(|e| RunnerError::InvalidShader(raw_wgsl.map_or_else(|| format!("{e:?}"), |s| e.emit_to_string(s))))?;
     ```
   - Locate compute entrypoint `(ep_idx, _)` matching `ep.stage == naga::ShaderStage::Compute && ep.name == entry`; return `Err(RunnerError::UnknownResource)` if missing.
   - Reflect `@group(0)` bindings from `usage = info.get_entry_point(ep_idx)`:
     - Iterate `(handle, var)` in `ir.global_variables.iter()` where `!usage[handle].is_empty()`.
     - Require `let Some(binding) = &var.binding` with `binding.group == 0`.
     - Match `var.space` exhaustively (NO wildcard `_ =>`!):
       - `naga::AddressSpace::Storage { access }` → `let read_only = access == naga::StorageAccess::LOAD;`
       - `naga::AddressSpace::Function | naga::AddressSpace::Private | naga::AddressSpace::WorkGroup | naga::AddressSpace::Uniform | naga::AddressSpace::Handle | naga::AddressSpace::Immediate | naga::AddressSpace::TaskPayload | naga::AddressSpace::RayPayload | naga::AddressSpace::IncomingRayPayload => return Err(RunnerError::AbiMismatch),`
     - Track `in_slot: Option<u32>` (at most 1 read-only slot) and `out_slot: Option<u32>` (exactly 1 read-write slot). Return `Err(RunnerError::AbiMismatch)` if duplicate read-only, duplicate read-write, or missing read-write slot.
   - Allocate GPU buffers:
     - `let input_bytes: Vec<u8> = if inputs_f32.is_empty() { vec![0u8; 4] } else { inputs_f32.iter().flat_map(|v| v.to_le_bytes()).collect() };`
     - `let input_buf = in_slot.map(|_| device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("gpu_test_in"), contents: &input_bytes, usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST }));`
     - `let out_zeros = vec![0u8; out_words * 4];`
     - `let output_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("gpu_test_out"), contents: &out_zeros, usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST });`
   - Build `bgl_entries` and `bg_entries` sorted by `binding` index (`in_slot` if `Some`, plus `out_slot`).
   - Create `BindGroupLayout`, `BindGroup`, `PipelineLayout { label: None, bind_group_layouts: &[Some(&bgl)], immediate_size: 0 }`.
   - Create `ShaderModule`:
     ```rust
     let browser = cfg!(target_arch = "wasm32") && device.adapter_info().backend == wgpu::Backend::BrowserWebGpu;
     let source = if browser {
         let src = raw_wgsl.ok_or(RunnerError::Unsupported("BrowserWebGpu requires WGSL source"))?;
         wgpu::ShaderSource::Wgsl(Cow::Owned(src.to_owned()))
     } else {
         wgpu::ShaderSource::Naga(Cow::Owned(ir))
     };
     let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some("gpu_test"), source });
     ```
   - Create `ComputePipeline` via `crate::command::compute_pipeline(device, &pipe_layout, &module, entry, None)`.
   - Record single `ComputePass`, `set_pipeline`, `set_bind_group(0, &bg, &[])`, `dispatch_workgroups(workgroups[0], workgroups[1], workgroups[2])`, submit `[enc.finish()]`.
   - Return `readback::read_buffer_f32(device, queue, &output_buf)`.

#### 3.2 `crates/loft-runner/src/lib.rs` (~20 LOC delta)
1. Add `pub mod gpu_test;` in alphabetical order between `pub mod frame;` and `mod initialize;`.
2. Add `Runner::hot_swap_naga_module(...)` verbatim per §2.1 right below `hot_swap_module` (`lib.rs:214`).
3. Do NOT touch any other functions in `lib.rs`.

#### 3.3 `crates/loft-cli/src/test_gpu.rs` (~120 LOC)
1. **ZERO `naga::` imports!** Use ONLY `loft_cli::{budget::Failure, flag, native}`, `loft_runner::gpu_test::{self, DEFAULT_TEST_OUT_WORDS, TestShader}`, `serde_json::{Value, json}`, `std::{fs, path::Path, time::Instant}`.
2. Signature: `pub(crate) fn run(args: &[String]) -> Result<(), Failure>`.
3. Argument parsing:
   - Clone `let mut args = args.to_vec();`
   - If `args.first().map(String::as_str) == Some("--gpu")`, `args.remove(0);` (seam-compatible with `loft test --gpu ...`).
   - Extract `--json` boolean (`args.iter().any(|a| a == "--json")`; `args.retain(|a| a != "--json")`).
   - Extract `--entry` via `flag(&mut args, "--entry")?`.
   - Extract `--words` via `flag(&mut args, "--words")?` (parse `usize`, `>= 4`, default `DEFAULT_TEST_OUT_WORDS`).
   - Extract `--workgroups` via `flag(&mut args, "--workgroups")?` (`X` or `X,Y` or `X,Y,Z`, positive `u32`s, default `[1, 1, 1]`).
   - Require exact 1 remaining positional arg `file_path` (not starting with `'-'`); else return `Err(Failure::Usage("usage: loft test-gpu <file.wgsl> [--entry NAME] [--workgroups X[,Y[,Z]]] [--words N] [--json]".into()))`.
4. Execution:
   - `let total_start = Instant::now();`
   - `let source = fs::read_to_string(Path::new(file_path)).map_err(|e| Failure::Usage(format!("{file_path}: {e}")))?;`
   - `let gpu = native::gpu().map_err(Failure::Device)?;`
   - Resolve entry list:
     - If `Some(e) = entry_flag` → `vec![e]`
     - Else: `let all = gpu_test::discover_compute_entries(&source, gpu.device.features()).map_err(|e| Failure::Compile(format!("{e:?}")))?;`
       If `all.is_empty()` → `return Err(Failure::Compile(format!("{file_path}: no @compute entry points found")));`
       If any entry starts with `"test_"` → filter to `starts_with("test_")`; else run all `all`.
   - Helper `fn finite_json(v: f32) -> Value`: if `v.is_finite()` → `json!(v)` else `json!(format!("{v}"))`.
   - Helper `fn is_pass_status(v: f32) -> bool { v.is_finite() && (v.to_bits() & 0x7fff_ffff) == 0 }` (satisfies `float_cmp_const = "deny"`!).
   - Loop over entries:
     - Time with `Instant::now()`.
     - Run `gpu_test::run_wgsl_compute_test_sized(&gpu.device, &gpu.queue, TestShader::Wgsl(&source), &ep, &[], words, workgroups)`.
       - Map `RunnerError::InvalidShader(msg)` → `Failure::Compile(msg)`, other errors → `Failure::Device(format!("{ep}: {err:?}"))`.
     - Read `status = out.first().copied().unwrap_or(f32::NAN)`, `residual = out.get(1).copied().unwrap_or(0.0)`, `actual = out.get(2).copied().unwrap_or(0.0)`, `expected = out.get(3).copied().unwrap_or(0.0)`.
     - Record `{ "entry": ep, "ok": ok, "status": finite_json(status), "residual": finite_json(residual), "actual": finite_json(actual), "expected": finite_json(expected), "elapsed_ms": round2(ms) }`.
     - If `!as_json`, print concise human line: `PASS {ep} ({ms:.2} ms, max_err={residual:.3e})` or `FAIL {ep} (status={status}, residual={residual:.3e}, actual={actual}, expected={expected})`.
   - If `as_json`, print single JSON object:
     `{ "ok": failed == 0, "file": file_path, "adapter": gpu.adapter, "elapsed_ms": round2(total_ms), "passed": passed, "failed": failed, "tests": results }`.
   - If `failed > 0`, return `Err(Failure::Truth(format!("{failed} of {} GPU test(s) failed in {file_path}", passed + failed)))`.
   - Otherwise `Ok(())`.

### H6 Self-Check Checklist
- [ ] Zero `unsafe` blocks, zero wildcard `_ =>` enum arms, zero float `== 0.0` comparisons.
- [ ] `crates/loft-cli/src/test_gpu.rs` has ZERO `naga::` imports.
- [ ] `crates/loft-runner/src/gpu_test.rs` has ZERO `Instant`/`thread`/`fs` (100% `wasm32`-clean).
- [ ] `Runner::hot_swap_naga_module` matches §2.1 verbatim.
- [ ] `crates/loft-cli/src/main.rs` is NOT modified (owned by H5).

---

## 4. Worker H7 Blueprint — `loft-runner` Hardware Unlocks Part 1 (TBDR Discard, MSAA Resolve, Extended Formats, Transient Pool)

### Owned Files
1. `crates/loft-runner/src/attachments.rs`
2. `crates/loft-runner/src/command.rs`
3. `crates/loft-runner/src/storage.rs`

**STRICT BOUNDARY:** Do **NOT** touch `crates/loft-ir/*`, `embed.rs`, `encode.rs`, or `interop.rs`.

### Exact Verified Context
- `crates/loft-runner/src/attachments.rs:1-88`:
  - Line 6-7: `pub struct Color { pub view: TextureView, pub ops: Operations<wgpu::Color> }`, `pub struct Depth { pub view: TextureView, pub ops: Option<Operations<f32>> }`.
  - Line 10: `#[derive(Clone, Debug, PartialEq, Eq)] pub struct Canvas { pub colors: Vec<TextureFormat>, depth: Option<TextureFormat>, pub samples: u32, comparison: CompareFunction, depth_write: bool }`.
  - Line 15, 19: hardcodes `stencil: Default::default()`, `bias: Default::default()`, `stencil_read_only: true`.
  - Line 49: **BUG:** `Some((v, _)) => (v, CompareFunction::Less)` ignores `target.caps.depth_convention` (`ReverseOneToZero`) for internal depth targets!
  - Line 88: `fn stored<T>(clear: Option<T>) -> Operations<T> { Operations { load: clear.map_or(LoadOp::Load, LoadOp::Clear), store: StoreOp::Store } }` hardcodes `StoreOp::Store`!
- `crates/loft-runner/src/command.rs:195-289`:
  - Line 202: hardcodes `resolve_target: None`.
  - Line 203: hardcodes `stencil_ops: None`.
  - Line 235-280: `RasterRecipe` applies ONE `blend` + `ColorWrites::ALL` across all MRT color targets.
- `crates/loft-runner/src/storage.rs:110-185`:
  - Lines 112-117: matches all 4 `loft_ir::ImageFormat` variants (`Rg32Uint`, `Rgba16Float`, `Rgba32Float`, `Depth32Float`).
  - Line 118: rejects `depth_or_array_layers != 1` (blocking 3D/2DArray/Cube targets).
  - Lines 146, 173: exhaustive match on `Resource` & `TextureBinding` (MUST add `TextureBinding::BoundArray(..)` arm per §2.4!).

### Step-by-Step Implementation Spec

#### 4.1 `crates/loft-runner/src/attachments.rs`
1. **Extend `Color` and `Depth` (preserving all existing field names & types):**
   ```rust
   pub struct Color {
       pub view: TextureView,
       pub resolve_target: Option<TextureView>,
       pub ops: Operations<wgpu::Color>,
   }
   pub struct Depth {
       pub view: TextureView,
       pub ops: Option<Operations<f32>>,
       pub stencil_ops: Option<Operations<u32>>,
   }
   ```
   Add convenience constructors `Color::stored(view, ops)` / `Color::with_resolve(view, resolve_target, ops)` and `Depth::new(view, ops, stencil_ops)`.
2. **Extend `Canvas` (keeping `#[derive(Clone, Debug, PartialEq, Eq)]` — NO raw `f32` fields!):**
   ```rust
   #[derive(Clone, Debug, PartialEq, Eq)]
   pub struct Canvas {
       pub colors: Vec<TextureFormat>,
       depth: Option<TextureFormat>,
       pub samples: u32,
       comparison: CompareFunction,
       depth_write: bool,
       stencil_read_only: bool,
       depth_bias_constant: i32,
       depth_bias_slope_bits: u32,
       depth_bias_clamp_bits: u32,
   }
   ```
   - Add builder methods on `Canvas`:
     - `pub fn with_depth_compare(mut self, compare: CompareFunction) -> Self`
     - `pub fn with_depth_bias(mut self, constant: i32, slope_scale: f32, clamp: f32) -> Self` (stores `.to_bits()`)
     - `pub fn with_stencil_write(mut self, write: bool) -> Self` (sets `self.stencil_read_only = !write`)
   - In `Canvas::depth_state(&self)`: reconstruct `bias: wgpu::DepthBiasState { constant: self.depth_bias_constant, slope_scale: f32::from_bits(self.depth_bias_slope_bits), clamp: f32::from_bits(self.depth_bias_clamp_bits) }`.
   - In `Canvas::depth_layout(&self)`: pass `stencil_read_only: self.stencil_read_only` (defaults to `true`, keeping `tests/attachments.rs:148` green!).
3. **Fix `ReverseOneToZero` for internal depth attachments (`attachments.rs:47-52`):**
   - Replace `Some((v, _)) => (v, CompareFunction::Less)` with `Some((v, _)) => (v, comparison(target.caps.depth_convention))`!
   - Also allow depth clear fallback to honor `ReverseOneToZero` when clearing internal depth (`0.0` for `ReverseOneToZero`, `1.0` for `StandardZeroToOne`)!
4. **Support `StoreOp::Discard` for Apple Silicon TBDR on-chip tile memory + MSAA resolve + stencil ops:**
   - Add a helper:
     ```rust
     fn ops_with_store<T>(clear: Option<T>, discard: bool) -> Operations<T> {
         Operations {
             load: clear.map_or(LoadOp::Load, LoadOp::Clear),
             store: if discard { StoreOp::Discard } else { StoreOp::Store },
         }
     }
     ```
   - Keep `views(...)` and `views_with_persistence(...)` with their EXACT existing signatures (forwarding to `views_with_options(...)` with empty `discard` set, empty `resolves`, and `None` stencil ops — guaranteeing **host** views always get `StoreOp::Store` and `tests/attachments.rs` + `embed.rs` stay 100% green!).
   - Add `pub fn views_with_options<'a>(...)` accepting:
     - `discard: &BTreeSet<TableId>` — for any **internal** attachment whose `TableId` is in `discard` (transient/non-sampled color or depth, e.g., MSAA color buffer after resolve or transient depth), emits `StoreOp::Discard`! (**NEVER** discard host attachments — host views always use `StoreOp::Store`!)
     - `resolves: &BTreeMap<TableId, TextureView>` — when `self.samples > 1`, populates `Color.resolve_target = resolves.get(&t.table).cloned()`!
     - `stencil_ops: Option<Operations<u32>>` — attached to `Depth.stencil_ops` when the depth format `.has_stencil_aspect()` is true!

#### 4.2 `crates/loft-runner/src/command.rs`
1. **Wire MSAA `resolve_target` and `stencil_ops` in `record_render` (`command.rs:201-205`):**
   ```rust
   let colors: Vec<_> = colors.iter().map(|c| Some(RenderPassColorAttachment {
       view: &c.view,
       ops: c.ops,
       resolve_target: c.resolve_target.as_ref(),
       depth_slice: None,
   })).collect();
   let depth_stencil_attachment = depth.map(|d| RenderPassDepthStencilAttachment {
       view: &d.view,
       depth_ops: d.ops,
       stencil_ops: d.stencil_ops,
   });
   ```
   Also update `Pass::append` (`command.rs:117-120`) so two `Pass::Render` passes only coalesce if their `resolve_target` views match too!
2. **Per-MRT `BlendState` + `ColorWrites` on `RasterRecipe` (`command.rs:235-280`):**
   - Define:
     ```rust
     #[derive(Clone, Copy, Debug, PartialEq, Eq)]
     pub enum ExtendedBlend {
         Opaque,
         Alpha,
         Additive,
         PremultipliedAlpha,
         Multiply,
         Min,
         Max,
     }

     #[derive(Clone, Copy, Debug, PartialEq, Eq)]
     pub struct TargetState {
         pub blend: ExtendedBlend,
         pub write_mask: ColorWrites,
     }
     ```
   - Helper `fn blend_state(mode: ExtendedBlend) -> Option<BlendState>` matching ALL 7 variants exhaustively (zero wildcards!):
     - `Opaque => None`
     - `Alpha => Some(BlendState::ALPHA_BLENDING)`
     - `Additive => Some(BlendState { color: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Add }, alpha: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Add } })`
     - `PremultipliedAlpha => Some(BlendState::PREMULTIPLIED_ALPHA_BLENDING)`
     - `Multiply => Some(BlendState { color: BlendComponent { src_factor: BlendFactor::Dst, dst_factor: BlendFactor::Zero, operation: BlendOperation::Add }, alpha: BlendComponent { src_factor: BlendFactor::DstAlpha, dst_factor: BlendFactor::Zero, operation: BlendOperation::Add } })`
     - `Min => Some(BlendState { color: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Min }, alpha: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Min } })`
     - `Max => Some(BlendState { color: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Max }, alpha: BlendComponent { src_factor: BlendFactor::One, dst_factor: BlendFactor::One, operation: BlendOperation::Max } })`
   - Add `target_states: Vec<TargetState>` field to `RasterRecipe` (populated in `RasterRecipe::new` as `Vec::new()`, which falls back to `self.blend` + `ColorWrites::ALL` for every color target so existing callers get identical behavior).
   - Add `pub fn with_target_states(mut self, states: Vec<TargetState>) -> Self`.
   - In `RasterRecipe::create(...)`:
     ```rust
     let default_blend = match self.blend {
         BlendMode::Opaque => ExtendedBlend::Opaque,
         BlendMode::Alpha => ExtendedBlend::Alpha,
         BlendMode::Additive => ExtendedBlend::Additive,
     };
     let targets: Vec<_> = self.canvas.colors.iter().enumerate().map(|(i, &format)| {
         let st = self.target_states.get(i).copied().unwrap_or(TargetState { blend: default_blend, write_mask: ColorWrites::ALL });
         Some(ColorTargetState { format, blend: blend_state(st.blend), write_mask: st.write_mask })
     }).collect();
     ```
3. **Support optional inside-pass timestamps in `record_compute_iter` (additive helper for H8!):**
   - Keep `Pass::record(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>) -> u32` signature 100% unchanged!
   - Add `pub fn record_with_dispatch_stamps(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>, inside_pass: bool) -> u32`:
     - When `inside_pass == true` and `let Some(s) = stamps` and `let Pass::Compute(k) | Pass::ComputeStep(k)` has multiple dispatches: issue `pass.write_timestamp(s.set, idx)` before/after each dispatch if `idx + 1 < s.set.count()`! (When `inside_pass == false`, delegates directly to `self.record(encoder, stamps)`.)

#### 4.3 `crates/loft-runner/src/storage.rs`
1. **Handle `TextureBinding::BoundArray(..)` per Seam D (§2.4):**
   - Line 146 (`validate_table_image_resize`): add `| Resource::Texture(TextureBinding::BoundArray(..))` to the no-op arm alongside `Vacant | Declared(_)`.
   - Line 173 (`recreate_table_image`): add `| Resource::Texture(TextureBinding::BoundArray(..))` to the `return Ok(false)` arm alongside `Vacant | Declared(_)`.
2. **Extended Texture Formats & Multi-Dimensional Targets (without touching `loft-ir`!):**
   - Keep `storage::attachment(t: TextureDecl, limits: &wgpu::Limits)` 100% backward-compatible for the 4 `loft_ir::ImageFormat` variants (`Rg32Uint`, `Rgba16Float`, `Rgba32Float`, `Depth32Float`).
   - Add `pub enum ExtendedFormat` covering all SOTA compact & depth-stencil formats:
     `R16Float, Rg16Float, R32Float, R32Uint, Rg11b10Ufloat, Rgba8Unorm, Rgba8UnormSrgb, Rgba16Float, Rgba32Float, Rg32Uint, Depth32Float, Depth24PlusStencil8`
     with `pub const fn to_wgpu(self) -> wgpu::TextureFormat` and `pub fn supports_storage(self) -> bool`.
   - Add `pub fn extended_texture_descriptor(format: ExtendedFormat, extent: [u32; 3], dimension: wgpu::TextureDimension, samples: u8, mip_levels: u32, transient: bool, limits: &wgpu::Limits) -> Result<wgpu::TextureDescriptor<'static>>`:
     - Supports `D2` (`depth_or_array_layers >= 1` up to `limits.max_texture_array_layers`, covering 2D, 2DArray, and Cube `layers == 6`), and `D3` (each axis `<= limits.max_texture_dimension_3d`, `samples == 1`).
     - Rejects MSAA (`samples == 4`) on `D3` or `Rgba32Float` or `depth_or_array_layers != 1`.
     - Computes `usage`: `RENDER_ATTACHMENT | TEXTURE_BINDING` (plus `COPY_SRC` if `!transient && samples == 1`, plus `STORAGE_BINDING` if `samples == 1 && format.supports_storage()`).
3. **Render-Graph Lifetime Aliasing Pool (`TransientPool`):**
   - Define:
     ```rust
     #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
     pub struct PassInterval {
         pub first_write: usize,
         pub last_read: usize,
     }
     impl PassInterval {
         pub const fn overlaps(self, other: Self) -> bool {
             self.first_write <= other.last_read && other.first_write <= self.last_read
         }
     }

     #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
     pub struct TransientKey {
         pub format: wgpu::TextureFormat,
         pub extent: [u32; 3],
         pub dimension: wgpu::TextureDimension,
         pub samples: u32,
         pub usage: wgpu::TextureUsages,
     }

     #[derive(Clone, Debug, PartialEq, Eq)]
     pub struct TransientPlan {
         pub slots: Vec<TransientKey>,
         pub assignments: BTreeMap<TableId, usize>,
     }

     pub struct TransientPool {
         plan: TransientPlan,
         textures: Vec<Arc<wgpu::Texture>>,
     }
     ```
   - `TransientPool::plan(requests: &[(TableId, TransientKey, PassInterval)]) -> TransientPlan`:
     - Deterministic greedy interval coloring (sort requests by `(interval.first_write, interval.last_read, table_id)`):
     - For each `(table, key, interval)`: scan existing slots with matching `key` whose already-assigned intervals do NOT overlap `interval`; reuse the first free slot, or push a new slot!
     - Store `assignments.insert(table, slot_idx)`.
   - `TransientPool::allocate(device: &wgpu::Device, plan: TransientPlan) -> Self`:
     - Allocates ONE physical `Arc<wgpu::Texture>` per physical slot in `plan.slots` (2×–5× peak VRAM savings on disjoint bloom/halation/GTAO/AOV graphs!).
   - Accessors: `pub fn texture(&self, table: TableId) -> Option<&Arc<wgpu::Texture>>`, `pub fn physical_count(&self) -> usize`, `pub fn logical_count(&self) -> usize`, `pub fn plan_ref(&self) -> &TransientPlan`.

### H7 Self-Check Checklist
- [ ] `crates/loft-ir/*` is UNTOUCHED.
- [ ] `Attachments` struct fields unchanged; `views(...)` and `views_with_persistence(...)` signatures unchanged; host views ALWAYS get `StoreOp::Store`.
- [ ] `Canvas` and `RasterRecipe` still derive `PartialEq, Eq` (zero raw `f32` fields).
- [ ] `storage.rs` handles `TextureBinding::BoundArray(..)` explicitly in both matches.
- [ ] Zero `unsafe`, zero wildcard `_ =>` enum arms, zero float `== const`, 100% `wasm32`-clean.

---

## 5. Worker H8 Blueprint — `loft-runner` Hardware Unlocks Part 2 (Bindless, Push Constants, Refit, Timestamps, `hot_swap_naga_module`)

### Owned Files
1. `crates/loft-runner/src/interop.rs`
2. `crates/loft-runner/src/bindings.rs`
3. `crates/loft-runner/src/encode.rs`
4. `crates/loft-runner/src/ray_query.rs`
5. `crates/loft-runner/src/schedule.rs`

**STRICT BOUNDARY:** Do **NOT** touch `lib.rs`, `attachments.rs`, `command.rs`, `storage.rs`, `embed.rs`, `initialize.rs`, or `Cargo.toml`.

### Exact Verified Context
- `interop.rs:95-101`: `check_texture` rejects `binding.count.is_some()` with `Err(RunnerError::Unsupported("texture binding arrays"))`.
- `interop.rs:137`: `pub enum TextureBinding { Vacant, Declared(TextureContract), Bound(TextureContract, Arc<wgpu::Texture>) }`.
- `interop.rs:224-252`: `Resource::bind_slot` rejects `slot.count.is_some()`, AND line 249 hardcodes `BindingType::AccelerationStructure { vertex_return: false }`.
- `bindings.rs:10-65`: `reflect` skips `var.binding == None` (so `AddressSpace::Immediate` is skipped at line 11!) and rejects `AddressSpace::Immediate` at line 64 if it has a binding.
- `encode.rs:40-50`: `Group::resolve` calls `t.resource.bind_slot(...)` and `h.binding()`.
- `encode.rs:145`: hardcodes `immediate_size: 0` in `create_pipeline_layout`.
- `encode.rs:248-256`: `shader_sources` falls back to `ShaderSource::Wgsl(&blob.bytes)` when `cfg!(target_arch = "wasm32") && backend == BrowserWebGpu`.
- `encode.rs:265-307`: `Batch` merges waves into one pass with a single `(start, end)` timestamp pair.
- `ray_query.rs:124-173`: `tlas()` and `create_blas()` hardcode `AccelerationStructureUpdateMode::Build` and omit `ALLOW_UPDATE` / `ALLOW_RAY_HIT_VERTEX_RETURN`.
- `schedule.rs:43-53`: `wgpu_features_to_gpu_features` unconditionally sets `INT_ATOMICS | PACKED_INT8_DOT` and checks `TIMESTAMP_QUERY`.

### Step-by-Step Implementation Spec

#### 5.1 `crates/loft-runner/src/interop.rs` (Bindless Texture Arrays + `vertex_return`)
1. **Update `TextureBinding` per Seam D (§2.4):**
   ```rust
   pub enum TextureBinding {
       Vacant,
       Declared(TextureContract),
       Bound(TextureContract, Arc<wgpu::Texture>),
       BoundArray(TextureContract, Vec<Arc<wgpu::Texture>>),
   }
   ```
   Update ALL internal matches on `TextureBinding` in `interop.rs` exhaustively (NO wildcards!):
   - `Resource::texture_slot`: `Self::Texture(TextureBinding::BoundArray(_, ts)) => ts.get(slot).map(Arc::clone)`
   - `Resource::extent`: `Self::Texture(TextureBinding::BoundArray(c, _)) => Some([c.0.size.width, c.0.size.height, c.0.size.depth_or_array_layers])`
   - `Resource::declare`: `TextureBinding::BoundArray(old, _) if *old != expected => return Err(RunnerError::AbiMismatch), TextureBinding::BoundArray(..) => {}`
   - `Resource::swap_texture`: `TextureBinding::BoundArray(..) => return Err(RunnerError::AbiMismatch)` (use `bind_external_texture_array` for arrays!).
2. **Allow `binding.count.is_some()` in `check_texture` (`interop.rs:95-101`):**
   ```rust
   pub fn check_texture<'a>(
       bindings: impl Iterator<Item = &'a wgpu::BindGroupLayoutEntry>,
       shape: TextureShape,
       usage: T,
       features: wgpu::Features,
   ) -> Result<()> {
       for binding in bindings {
           if binding.count.is_some() {
               let supported = match binding.ty {
                   BindingType::Texture { .. } => features.contains(wgpu::Features::TEXTURE_BINDING_ARRAY),
                   BindingType::StorageTexture { .. } => features.contains(wgpu::Features::TEXTURE_BINDING_ARRAY | wgpu::Features::STORAGE_RESOURCE_BINDING_ARRAY),
                   BindingType::Buffer { .. } | BindingType::Sampler(_) | BindingType::AccelerationStructure { .. } | BindingType::ExternalTexture => false,
               };
               if !supported { return Err(RunnerError::Unsupported("texture binding arrays")); }
           }
           shape.check(binding.ty, usage, features)?;
       }
       Ok(())
   }
   ```
3. **Support bindless array binding & `vertex_return` in `Resource::bind_slot` (`interop.rs:224-252`):**
   - Extend `pub enum Bound<'a>`:
     ```rust
     pub enum Bound<'a> {
         Buffer(wgpu::BufferBinding<'a>),
         Image(wgpu::TextureView),
         ImageArray(Vec<wgpu::TextureView>),
         Sampler(&'a wgpu::Sampler),
         AccelerationStructure(&'a wgpu::Tlas),
     }
     ```
   - Keep `pub fn binding(&self) -> wgpu::BindingResource<'_>` for non-array callers (`Self::ImageArray(_) => unreachable!("use binding_with_array for texture arrays")` — wait: even better, add `pub fn binding_with_array<'b>(&'b self, view_refs: &'b [&'b wgpu::TextureView]) -> wgpu::BindingResource<'b>` returning `wgpu::BindingResource::TextureViewArray(view_refs)` on `Self::ImageArray(_)` and delegating the other 4 variants!).
   - In `Resource::bind_slot`:
     - If `let Some(count) = slot.count`:
       - Require `matches!(slot.ty, BindingType::Texture { .. } | BindingType::StorageTexture { .. })` (else `Err(RunnerError::Unsupported("non-texture binding arrays"))`).
       - `let n = count.get() as usize;`
       - On `Self::Texture(TextureBinding::BoundArray(_, textures))`:
         - If `textures.len() != n`, return `Err(RunnerError::AbiMismatch)`.
         - Build `views: Vec<wgpu::TextureView> = textures.iter().map(|tex| texture_view(tex, slot.ty)).collect::<Result<_>>()?;`
         - Return `Ok(Bound::ImageArray(views))`.
       - On `Self::Texture(TextureBinding::Bound(_, tex))`: if `n == 1`, return `Ok(Bound::ImageArray(vec![texture_view(tex, slot.ty)?]))`; else `Err(RunnerError::AbiMismatch)`.
       - Any other `Resource` variant → `Err(RunnerError::AbiMismatch)`.
     - For `slot.count.is_none()`:
       - Change line 249 from `BindingType::AccelerationStructure { vertex_return: false }` to `BindingType::AccelerationStructure { .. }` so `vertex_return: true` binds cleanly once validated by `wgpu_naga_bridge`!
       - Also handle `Self::Texture(TextureBinding::BoundArray(..))` explicitly → `Err(RunnerError::AbiMismatch)`.
4. **Add `Runner::bind_external_texture_array` in `interop.rs` (`impl Runner`, lines 330-352):**
   ```rust
   pub fn bind_external_texture_array(
       &mut self,
       inst: InstanceId,
       table: TableId,
       textures: Vec<Arc<wgpu::Texture>>,
   ) -> Result<()>
   ```
   Validates non-empty `textures`, checks `t.decl.lifetime == TableLifetime::External`, checks `TextureBinding::Declared(contract) | BoundArray(contract, _)` (verifying every texture matches `contract.0` and `contract.1`, and `textures.len()` matches every `binding.count` on `i.compute.resource_bindings(table)`), then stores `TextureBinding::BoundArray(contract, textures)` via `t.replace(...)`.

#### 5.2 `crates/loft-runner/src/bindings.rs` (Immediate/Push Constants Reflection)
1. Add `pub fn immediate_size(ir: &naga::Module, usage: &naga::valid::FunctionInfo) -> Result<u32>`:
   ```rust
   /// Compute the required `PipelineLayoutDescriptor::immediate_size` in bytes (4-byte aligned)
   /// for all `AddressSpace::Immediate` globals statically used by `usage`.
   pub fn immediate_size(ir: &naga::Module, usage: &naga::valid::FunctionInfo) -> Result<u32> {
       let ctx = ir.to_ctx();
       let mut max_bytes = 0u32;
       for (handle, var) in ir.global_variables.iter() {
           if var.space == AddressSpace::Immediate && !usage[handle].is_empty() {
               if var.binding.is_some() { return Err(RunnerError::AbiMismatch); }
               let size = ir.types[var.ty].inner.size(ctx);
               let aligned = size.checked_next_multiple_of(4).ok_or(RunnerError::Capacity)?;
               max_bytes = max_bytes.max(aligned);
           }
       }
       Ok(max_bytes)
   }
   ```
2. Keep `bindings::reflect` unchanged (it already reflects `TypeInner::BindingArray { base, size }` into `Entry.count = Some(count)` at lines 17-20, AND reflects `TypeInner::AccelerationStructure { vertex_return }` at line 22, AND `BindAccess::BindlessTexArray` at line 73!).
   - Also check line 74 of `bindings.rs`! Look closely at lines 73-75:
     ```rust
     Binding::Texture { .. } if entry.count.is_some() => Some(BindlessTexArray),
     Binding::Texture { .. } => Some(SampledTex),
     Binding::StorageTexture { .. } => Some(StorageTex),
     ```
     Add `Binding::StorageTexture { .. } if entry.count.is_some() => Some(BindlessTexArray),` right above `Binding::StorageTexture { .. } => Some(StorageTex),` so bindless storage-texture arrays map to `BindlessTexArray` too!

#### 5.3 `crates/loft-runner/src/ray_query.rs` (`PreferUpdate` Refit + `ALLOW_RAY_HIT_VERTEX_RETURN`)
1. Keep ALL existing public functions (`limits`, `has_aabb_capacity`, `build_aabbs`, `TriangleMeshInput`, `TriangleBlas`, `has_triangle_capacity`, `build_triangle_blas`, `TlasInstanceDesc`, `validate_tlas_instance`, `create_dynamic_tlas`, `update_tlas`) 100% signature-compatible!
2. Add additive refit + vertex-return APIs:
   - `pub fn supports_vertex_return(device: &gpu::Device) -> bool { device.features().contains(gpu::Features::EXPERIMENTAL_RAY_HIT_VERTEX_RETURN) }`
   - `pub struct BlasOptions { pub allow_update: bool, pub vertex_return: bool }` (with `#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]`).
   - `pub fn build_triangle_blas_with_options(device: &gpu::Device, queue: &gpu::Queue, mesh: TriangleMeshInput<'_>, opts: BlasOptions) -> Result<TriangleBlas>`:
     - If `opts.vertex_return && !supports_vertex_return(device)`, return `Err(RunnerError::Unsupported("ray-hit vertex return"))`.
     - Build `flags`: start with `if opts.allow_update { gpu::AccelerationStructureFlags::PREFER_FAST_BUILD | gpu::AccelerationStructureFlags::ALLOW_UPDATE } else { gpu::AccelerationStructureFlags::PREFER_FAST_TRACE }`; if `opts.vertex_return`, `flags |= gpu::AccelerationStructureFlags::ALLOW_RAY_HIT_VERTEX_RETURN`.
     - `update_mode`: `if opts.allow_update { gpu::AccelerationStructureUpdateMode::PreferUpdate } else { gpu::AccelerationStructureUpdateMode::Build }`.
     - Create BLAS and submit build (reuse `blas_input` + `submit_build`).
   - `pub fn refit_triangle_blas(device: &gpu::Device, encoder: &mut gpu::CommandEncoder, blas: &TriangleBlas, vertex_buffer: &gpu::Buffer, index_buffer: &gpu::Buffer) -> Result<()>`:
     - Validates `EXPERIMENTAL_RAY_QUERY`, `vertex_buffer.usage().contains(gpu::BufferUsages::BLAS_INPUT)`, `index_buffer.usage().contains(gpu::BufferUsages::BLAS_INPUT)`, buffer byte sizes `>= vertex_count * 12` and `>= index_count * 4`.
     - Records `encoder.build_acceleration_structures([&entry], std::iter::empty())` where `Blas` was created with `ALLOW_UPDATE` + `PreferUpdate` (wgpu performs in-place refit!).
   - `pub fn create_refittable_tlas(device: &gpu::Device, max_instances: u32) -> Result<gpu::Tlas>`:
     - Validates `EXPERIMENTAL_RAY_QUERY` and `1..=max_tlas_instance_count`.
     - Creates TLAS with `flags: gpu::AccelerationStructureFlags::PREFER_FAST_BUILD | gpu::AccelerationStructureFlags::ALLOW_UPDATE` and `update_mode: gpu::AccelerationStructureUpdateMode::PreferUpdate`!
   - Also update `create_dynamic_tlas` to include `ALLOW_UPDATE` with `PreferUpdate`? Keep `create_dynamic_tlas` using `Build` (so existing rebuild tests never surprise any driver that dislikes empty-to-nonempty refit) and provide `create_refittable_tlas` explicitly for in-place refit!

#### 5.4 `crates/loft-runner/src/schedule.rs` (Immediate Sizes + Inside-Pass Timestamp Helper)
1. Add `pub fn supports_inside_pass_timestamps(device: &wgpu::Device) -> bool { device.features().contains(wgpu::Features::TIMESTAMP_QUERY | wgpu::Features::TIMESTAMP_QUERY_INSIDE_PASSES) }`.
2. In `schedule::Pass::Kernel` (`schedule.rs:17`): add `immediate_size: u32`:
   `Kernel { module: ModuleId, entry: String, slots: Slots, work: Work, immediate_size: u32 },`
   And in `schedule::Raster` (`schedule.rs:15`): add `pub immediate_size: u32,` (verified: `embed.rs` never constructs `Raster`, only reads fields!).
3. In `Linker::kernel` (`schedule.rs:212-223`):
   - Compute `let immediate_size = bindings::immediate_size(&shader.ir, used)?;` and pass it in `Pass::Kernel { ..., immediate_size }`.
4. In `Linker::draw` (`schedule.rs:225-248`):
   - Track `let mut immediate_size = 0u32;`
   - For vertex entry: `immediate_size = immediate_size.max(bindings::immediate_size(&shader.ir, used)?);`
   - For fragment entry (if present): `immediate_size = immediate_size.max(bindings::immediate_size(&shader.ir, used)?);`
   - Store `immediate_size` on `Raster`.

#### 5.5 `crates/loft-runner/src/encode.rs` (Bindless `Group::resolve`, Push Constants, Inside-Pass Timestamps, `hot_swap_naga_module`)
1. **Bindless `Group::resolve` (`encode.rs:40-50`):**
   Build `view_refs: Vec<Vec<&wgpu::TextureView>>` right after `handles` so `wgpu::BindingResource::TextureViewArray(&refs)` borrows cleanly:
   ```rust
   let view_refs: Vec<Vec<&wgpu::TextureView>> = handles.iter().map(|h| match h {
       interop::Bound::ImageArray(views) => views.iter().collect(),
       interop::Bound::Buffer(_) | interop::Bound::Image(_) | interop::Bound::Sampler(_) | interop::Bound::AccelerationStructure(_) => Vec::new(),
   }).collect();
   let entries: Vec<_> = self.slots.iter().zip(&handles).zip(&view_refs).map(|(((e, _), h), refs)| wgpu::BindGroupEntry {
       binding: e.binding,
       resource: h.binding_with_array(refs),
   }).collect();
   ```
2. **Immediate / Push Constants in `ComputeCache::prepare` (`encode.rs:135-185`):**
   - Pass `immediate_size: u32` into `link(id, slots, immediate_size)`:
     - If `immediate_size > 0`:
       - If `!d.features().contains(wgpu::Features::IMMEDIATES)` → `return Err(RunnerError::Unsupported("immediate/push constants"));`
       - If `immediate_size > limits.max_immediate_size` → `return Err(RunnerError::Capacity);`
     - Include `immediate_size` in the `pipelines` `HashMap` key: `(key, immediate_size)`.
     - Pass `immediate_size` into `d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &bgls, immediate_size })`!
   - Also validate `BindingType::AccelerationStructure { vertex_return: true }` in `ComputeCache::prepare` (lines 116-127): if `vertex_return && !d.features().contains(wgpu::Features::EXPERIMENTAL_RAY_HIT_VERTEX_RETURN)` → `return Err(RunnerError::Unsupported("ray-hit vertex return"));`.
   - Also validate `slot.count.is_some()` in `ComputeCache::prepare` (lines 116-127): check `TEXTURE_BINDING_ARRAY` (and `STORAGE_RESOURCE_BINDING_ARRAY` for `StorageTexture`), else `Err(RunnerError::Unsupported("texture binding arrays"))`.
3. **Inside-Pass Per-Dispatch Timestamps (`encode.rs:258-307`):**
   - Add `inside_pass_timestamps: bool` to `Batch<'a>` (initialized from `schedule::supports_inside_pass_timestamps(d)`).
   - In `Batch::flush`: when `self.inside_pass_timestamps && self.timer.is_some()` and `pass` is `Pass::Compute(ref k)` or `Pass::ComputeStep(ref k)` with `k.len() > 1`, call `pass.record_with_dispatch_stamps(self.encoder, stamps, true)` (wait: remember H7 owns `command.rs` and adds `record_with_dispatch_stamps`! Let's lock that exact signature between H7 and H8 right now:
     `pub fn record_with_dispatch_stamps(&self, encoder: &mut CommandEncoder, stamps: Option<Stamps<'_>>, inside_pass: bool) -> u32` on `command::Pass`!).
   - Otherwise call `pass.record(self.encoder, stamps)` as before!
4. **`BrowserWebGpu`-safe `shader_sources` + `pub(super) fn hot_swap_naga_module(...)` (`encode.rs:248-256`):**
   - Update `shader_sources`:
     ```rust
     fn shader_sources(d: &wgpu::Device, blobs: &[ModuleBlob], mut shaders: BTreeMap<ModuleId, schedule::Shader>) -> Result<Vec<(ModuleId, wgpu::ShaderSource<'static>)>> {
         let browser = cfg!(target_arch = "wasm32") && d.adapter_info().backend == wgpu::Backend::BrowserWebGpu;
         blobs.iter().map(|blob| {
             let shader = shaders.remove(&blob.id).ok_or(RunnerError::AbiMismatch)?;
             if browser {
                 if blob.target == ShaderTarget::Wgsl || !blob.bytes.is_empty() {
                     return Ok((blob.id, wgpu::ShaderSource::Wgsl(std::str::from_utf8(&blob.bytes).map_err(|_| RunnerError::AbiMismatch)?.to_owned().into())));
                 }
                 return Err(RunnerError::Unsupported("BrowserWebGpu requires fallback WGSL bytes for NagaIr"));
             }
             Ok((blob.id, wgpu::ShaderSource::Naga(std::borrow::Cow::Owned(shader.ir))))
         }).collect()
     }
     ```
   - Implement `pub(super) fn hot_swap_naga_module(...)` matching §2.1 verbatim:
     - Deterministic `naga_module_digest(id: ModuleId, ir: &naga::Module) -> [u8; 32]` via `blake3::Hasher` (hashing `id.0`, `ir.entry_points.len()`, each entry point's name/stage/workgroup_size, `ir.functions.len()`, `ir.global_variables.len()`, `ir.types.len()`).
     - Clone `decl`, locate `m` by `module` (`RunnerError::UnknownResource` if missing), set `m.target = ShaderTarget::NagaIr`, set `(m.bytes, m.hash)` from `fallback_wgsl` (or `(Box::new([]), naga_module_digest(module, &ir))` if `None`).
     - Clone `supplied = inst.naga_modules.clone()`, `supplied.insert(module, ir)`.
     - Call `let mut replacement = ComputeCache::prepare(device, &decl, &inst.execution, adapter, cache, None, clock, supplied.clone(), &inst.inactive_passes)?;`.
     - Preserve live parameters: `replacement.params.copy_from(&inst.compute.params);`.
     - Atomically swap `(inst.decl, inst.compute, inst.naga_modules) = (decl, replacement, supplied);`.
     - Return `Ok(())`.

### H8 Self-Check Checklist
- [ ] Uses `AccelerationStructureUpdateMode::PreferUpdate` (NEVER `::Update`!).
- [ ] Uses `wgpu::Features::IMMEDIATES` + `limits.max_immediate_size` (NEVER `PUSH_CONSTANTS`!).
- [ ] Zero `naga::back::wgsl` imports (`wgsl-out` is NOT in `loft-runner/Cargo.toml`!).
- [ ] `hot_swap_naga_module` matches §2.1 verbatim; `TextureBinding::BoundArray` matches §2.4 verbatim; `Pass::record_with_dispatch_stamps` matches H7 §4.2 verbatim.
- [ ] Zero `unsafe`, zero wildcard `_ =>` enum arms, zero float `== const`, 100% `wasm32`-clean.

---

## 6. Worker H9 Blueprint — Hot-Reload Speedup, Binary `POST /table`, `wgsl_lint.py` & LOC Ratchet

### Owned Files
1. `tools/loft-tools/src/serve.rs`
2. **NEW** `tools/wgsl_lint.py`
3. `tools/lines.py`

### Exact Verified Context
- `tools/loft-tools/src/serve.rs:35-56`: `read_request` currently reads `Content-Length` only and returns `Result<(String, String, Vec<u8>), String>`.
- `tools/loft-tools/src/serve.rs:65-81`: `upload_table` handles JSON `{ "table", "offset", "replace", "words"|"rows" }` and calls `render::replace_table_bytes(session, scene, table, bytes)` or `session.write_table_all(scene, table, offset, &bytes)`.
- `tools/loft-tools/src/serve.rs:83-90`: `dump_table` already supports `"raw" | "bytes" | "f32" | "bin"` returning `application/octet-stream` via `write_bytes`.
- `tools/loft-tools/src/serve.rs:116-119`: startup eagerly loads BOTH `Aov::Beauty` AND `Aov::Normal`!
- `tools/loft-tools/src/serve.rs:230-237`: `POST /reload` eagerly double-compiles `session.load(scene, &[], Aov::Beauty, size).and_then(|_| session.load(scene, &[], Aov::Normal, size))`!
- `tools/loft-tools/src/render.rs:766, 1717`: `run_render` (`clay`/`silhouette`/`normal`) and `run_pick` BOTH call `load_view(..., Aov::Normal, ...)` → `session.load(..., Aov::Normal, ...)`, so `Aov::Normal` is ALREADY safely lazy-loaded on demand!
- `tools/lines.py:1-49`: current ratchets: `("Rust core", total, 33_895)`, `("loft-runner", counts["loft-runner"], 3_474)`, `("loft-cli/native", native, 450)`, `("loft-std wgpu deps", wgpu, 0)`.

### Step-by-Step Implementation Spec

#### 6.1 `tools/loft-tools/src/serve.rs`
1. **Extend `read_request` to capture `Content-Type`:**
   Return `Result<(String, String, Option<String>, Vec<u8>), String>` (extracting header `content-type`, trimming whitespace, stripping `; ...` parameters so `"application/octet-stream; charset=binary"` matches `"application/octet-stream"`).
2. **Split route and query string:**
   ```rust
   let (route, query) = path.split_once('?').unwrap_or((path.as_str(), ""));
   ```
   Match `(method.as_str(), route)` in the main `match`.
   Add tiny helper `fn query_param(query: &str, key: &str) -> Option<String>` (splitting on `'&'`, splitting each pair on `'='`, decoding `+` and `%XX` hex escapes without external crates).
3. **Add raw binary offset-based upload on `POST /table`:**
   - Detect binary mode: `content_type.as_deref().is_some_and(|ct| ct.eq_ignore_ascii_case("application/octet-stream"))` OR `query_param(query, "format").as_deref().is_some_and(|f| matches!(f, "raw" | "bin" | "bytes" | "f32"))`.
   - In binary mode, add helper `fn upload_table_binary(session: &mut Session, scene: &Path, query: &str, body: Vec<u8>) -> Result<(String, u64, usize, usize), String>`:
     - `let table = query_param(query, "table").filter(|s| !s.is_empty()).ok_or("binary POST /table requires `?table=NAME` query parameter")?;`
     - `let offset = match query_param(query, "offset_bytes").or_else(|| query_param(query, "offset")) { Some(s) => s.parse::<u64>().map_err(|_| format!("invalid offset_bytes `{s}`"))?, None => 0 };`
     - `let replace = match query_param(query, "replace").as_deref() { Some("1" | "true" | "yes") => true, Some("0" | "false" | "no") | None => false, Some(other) => return Err(format!("invalid replace `{other}`")) };`
     - Validate alignment: `if !offset.is_multiple_of(4) || !(body.len() as u64).is_multiple_of(4) { return Err("binary table upload offset_bytes and body length must be multiples of 4".into()); }`
     - If `replace`:
       - Require `offset == 0` (else `Err("table replacement requires offset_bytes=0".into())`).
       - Call `let (n_bytes, instances) = render::replace_table_bytes(session, scene, &table, body)?;`
       - Return `Ok((table, 0, n_bytes, instances))`.
     - Else:
       - `let n_bytes = body.len();`
       - `let instances = session.write_table_all(scene, &table, offset, &body)?;`
       - Return `Ok((table, offset, n_bytes, instances))`.
   - Return JSON `{ "ok": true, "table": table, "offset": offset, "bytes": n_bytes, "instances": instances, "binary": true, "elapsed_ms": ... }`.
   - In JSON mode (non-binary): keep existing `upload_table(&mut session, scene, &args)` 100% unchanged!
4. **Make `Aov::Normal` lazy on `POST /reload` (and startup!):**
   - At startup (`serve.rs:117-118`): load ONLY `session.load(scene, &[], Aov::Beauty, size)?;` (remove eager `Aov::Normal` load!).
   - At `("POST", "/reload")` (`serve.rs:230-237`):
     ```rust
     ("POST", "/reload") => {
         let tr = Instant::now();
         let eager_normal = query_param(query, "normal").as_deref().is_some_and(|v| matches!(v, "1" | "true"));
         session.invalidate_scene(scene);
         let res = session.load(scene, &[], Aov::Beauty, size)
             .and_then(|_| if eager_normal { session.load(scene, &[], Aov::Normal, size).map(|_| ()) } else { Ok(()) });
         match res {
             Ok(()) => write_json(&mut stream, "200 OK", &json!({
                 "reloaded": true, "normal_loaded": eager_normal,
                 "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
             })),
             Err(e) => write_json(&mut stream, "500 Internal Server Error", &json!({ "error": e })),
         }
     }
     ```
   - Verify: `POST /pick` (`render::run_pick`) and `POST /render` with `clay`/`normal`/`silhouette` all call `load_view(..., Aov::Normal, ...)` which compiles and caches `Aov::Normal` lazily on first request!

#### 6.2 NEW `tools/wgsl_lint.py` (~180–230 LOC, pure Python 3 stdlib, `<100 ms`)
1. CLI interface:
   `uv run --no-project python tools/wgsl_lint.py [PATH ...] [--forbid-holes] [--require-naga] [--json]`
   Default path when omitted: `stdlib`.
2. Four fast static checks:
   - **Check 1 — Template Hole Inventory:** Detect `{{...}}` placeholders in every `.wgsl` file. Classify each file as `standalone` (0 holes) vs `template` (>0 holes). Under `--forbid-holes`, any hole is an error; otherwise templates are tracked in summary metrics and skipped from standalone `naga` validation.
   - **Check 2 — Bind-Group ABI Preflight:** Regex-scan `@group(G) @binding(B) var<...>` (ignoring `//` and `/* */` comments):
     - Detect duplicate `(G, B)` pairs in the same file (unless guarded? Flag as warning/error if unconditional).
     - Verify Loft's group discipline (`G == 1` only `storage, read`; `G == 2` only `storage, read_write`; `G == 3` only handles; flag `G > 3`).
   - **Check 3 — `.loft` ↔ `.wgsl` Struct Stride & Offset Preflight (`E520_STRIDE_MISMATCH`):**
     - Parse `pub struct Name { field: ty, ... }` in `.loft` files: map Loft scalar/vec types to `(size, align)` (`f`/`u`/`i` → `(4, 4)`, `v2` → `(8, 8)`, `v3`/`rgb` → `(12, 16)`, `v4` → `(16, 16)`), computing std430 struct stride (`align_up(offset, max_align)`).
     - Parse `struct Name { [@align(N)] [@size(N)] field: ty, ... }` in sibling `.wgsl` files: map WGSL scalar/vec/mat types (`f32`/`u32`/`i32` → `(4, 4)`, `vec2f`/`vec2u`/`vec2i`/`vec2<f32>` → `(8, 8)`, `vec3*` → `(12, 16)`, `vec4*` → `(16, 16)`, `mat3x3f` → `(48, 16)`, `mat4x4f` → `(64, 16)`), computing exact WGSL std430 offsets and struct stride.
     - Pair matching structs between `<stem>.loft` and `<stem>.wgsl` where `loft_name == wgsl_name` OR `loft_name == wgsl_name + "Row"` (e.g., `Lut3dHeaderRow ↔ Lut3dHeader`, `Lut3dNodeRow ↔ Lut3dNode`, `GlutMetaRow ↔ GlutMeta`, `GlutPrimRow ↔ GlutPrim`, `PostPipelineRow ↔ PostPipelineCfg` if named identically — also support `// loft-struct: FooRow` annotation!).
     - Report any stride or field-count/offset mismatch as a hard error with exact byte delta!
   - **Check 4 — Parallel `naga` CLI Validation (when `naga` is on `PATH`):**
     - Check `naga_bin = shutil.which("naga")`.
     - If found, run `naga --validate <file>` across all standalone `.wgsl` files using `concurrent.futures.ThreadPoolExecutor`. Report any nonzero exit with captured stderr.
     - If not found and `--require-naga` is set, fail; otherwise mark `"naga_cli": "unavailable"` and pass if Checks 1–3 are clean.
3. Output concise human summary (with elapsed ms) OR JSON (`--json`), exit `0` if 0 errors, `1` if any errors.

#### 6.3 `tools/lines.py`
- Update line 40 from:
  `("Rust core", total, 33_895),`
  to:
  ```python
  # Tightened in Wave 0 of the Loft v2.1 IR rework (HEAD baseline: 25,303 scc Code).
  ("Rust core", total, 25_500),
  ```
- Keep all other ratchets (`loft-runner` at `3_474`, `loft-cli/native` at `450`, `loft-std wgpu deps` at `0`) intact so `tools/lines.py` stays green on current HEAD!

### H9 Self-Check Checklist
- [ ] `serve.rs` handles both `POST /table` JSON (unchanged) and `application/octet-stream` + `?table=...&offset_bytes=...&replace=...`.
- [ ] `serve.rs` loads `Aov::Beauty` only at startup and on `POST /reload` (lazy `Aov::Normal`).
- [ ] `tools/wgsl_lint.py` uses stdlib Python only and passes `python3 -m py_compile`.
- [ ] `tools/lines.py` sets `Rust core` ceiling to `25_500` and passes `python3 -m py_compile`.

---

## 7. Worker H10 Blueprint — Composable `stdlib/post/pipeline`, Drifted Copy Cleanup & Real-GPU Parity Tests

### Owned Files
1. `stdlib/post/optics.loft`
2. **NEW** `stdlib/post/looks.loft`
3. **NEW** `stdlib/post/pipeline.loft`
4. **NEW** `stdlib/post/pipeline.wgsl`
5. **NEW** `tests/gpu_post_parity.wgsl`
6. `stdlib/INDEX.md`

**STRICT BOUNDARY:** Do **NOT** touch `stdlib/post/display.loft` (loaded by `stdlib/core.loft`), `stdlib/post/optics.wgsl`, `stdlib/post/grade_aov.*`, `stdlib/post/lut.*`, `stdlib/post/lut3d.*`, `stdlib/post/cinema_looks.wgsl`, or `scenes/smoke_post_lut_optics.*`.

### Exact Verified Context
- `stdlib/post/optics.loft:1-43`: defines `pub struct OpticalFilmRow`, `pub fn opendrt_display(c: rgb) -> rgb`, `pub fn agx_punchy_display(c: rgb) -> rgb`.
- `stdlib/post/optics.wgsl:1-217`: pure binding-free WGSL with `optics_luma`, `optics_srgb_encode`, `optics_srgb_decode`, `optics_opendrt(lin, peak_nits, contrast)`, `optics_agx_punchy(lin, punch)`, `optics_halation_annular_weight`, `optics_halation_energy`, `optics_halation_tint`, `optics_silver_grain`, `optics_tpdf_dither`, `optics_gate_weave_uv`.
- `stdlib/post/grade_aov.wgsl:1-144`: pure binding-free WGSL with `grade_aov_demix_metal_base`, `grade_aov_fresnel_edge_tint`, `grade_aov_ship_stage_a`.
- `stdlib/post/lut.wgsl:1-326`: declares `@group(1) @binding(0..4)` at lines 39–43 (**NOT** a binding-free include fragment — do NOT text-include `lut.wgsl` inside `pipeline.wgsl`! Instead, compose `lut3d_pass` / `glut_pass` from `stdlib::post::lut` as an upstream schedule pass or use `lut3d_bake.wgsl` + `lut3d_stocks.wgsl` for GPU-baked 33³ LUTs!).
- `stdlib/post/lut3d_bake.wgsl:1-15` & `stdlib/post/lut3d_stocks.wgsl:1-154`: bakes 35,937 packed RGB10 nodes (`Lut3dGrade: array<u32>`) for 16 built-in stocks (`0..15`).
- `stdlib/post/cinema_looks.wgsl:1-241`: pure binding-free WGSL with `cinema_apply_print_look(cDisplay, haloLin, pos, dims, seed, ctrlA, ctrlB)`.
- `scenes/smoke_post_lut_optics.loft:1-11`: uses `grade_aov.wgsl`, `optics.wgsl`, `lut_jacobian.wgsl` directly via template slots (must remain 100% green!).

### Step-by-Step Implementation Spec

#### 7.1 `stdlib/post/optics.loft` (Align 100% with `optics.wgsl` — Zero Drift!)
- Keep `pub struct OpticalFilmRow { halation: v4, lens_optics: v4, emulsion: v4, misc: v4 }`.
- Keep `pub fn opendrt_display(c: rgb) -> rgb` and `pub fn agx_punchy_display(c: rgb) -> rgb` with exact backward-compatible signatures for any scene passing them as `tonemap(..., film: ...)`, aligned **constant-for-constant and formula-for-formula** with `optics.wgsl::optics_opendrt(c, 100.0, 1.15)` and `optics.wgsl::optics_agx_punchy(c, 1.25)` (explicit header comment noting they are canonical thin wrappers verified against `optics.wgsl` by `tests/gpu_post_parity.wgsl`, until Wave 2 `use wgsl` replaces the inline bodies directly!).
- Add pure `.loft` optical preset builders returning `OpticalFilmRow`:
  - `pub fn optical_film_neutral() -> OpticalFilmRow`
  - `pub fn optical_film_vision3_500t() -> OpticalFilmRow`
  - `pub fn optical_film_imax_65mm() -> OpticalFilmRow`

#### 7.2 NEW `stdlib/post/looks.loft` (~75 LOC)
Define the unified 96-byte DI pipeline configuration row struct + named stock/look constants + 6 calibrated presets:
```loft
# SPDX-License-Identifier: Apache-2.0
# Unified DI Post-Processing Config & Calibrated Look Presets (0 LOC in crates/).
# Matches `PostPipelineRow` (96 bytes, 6 x vec4f) in `stdlib/post/pipeline.wgsl`.

# Built-in 33^3 LUT3D stock indices (matching `stdlib/post/lut3d_stocks.wgsl`):
pub const STOCK_KILN = 0
pub const STOCK_SAFFRON = 1
pub const STOCK_SALT = 2
pub const STOCK_CARMINE = 3
pub const STOCK_NIGHT = 4
pub const STOCK_SILVER = 5
pub const STOCK_OCHRE16 = 6
pub const STOCK_OXIDE = 7
pub const STOCK_LINEN = 8
pub const STOCK_VERDIGRIS = 9
pub const STOCK_EMBER = 10
pub const STOCK_COBALT = 11
pub const STOCK_UMBER = 12
pub const STOCK_CAMERA = 13
pub const STOCK_DUNE = 14
pub const STOCK_STORM_AMBER = 15

# DRT modes (`optics_b.x`): 0 = OpenDRT v1.1, 1 = AgX Punchy, 2 = ACES Narkowicz
pub const DRT_OPENDRT = 0.0
pub const DRT_AGX = 1.0
pub const DRT_ACES = 2.0

# 96-byte GPU config row matching WGSL `PostPipelineRow` in `stdlib/post/pipeline.wgsl`.
# grade_a  = (ship_gamma [<=0 bypass], ship_diff_gain, ship_spec_gain, bg_gain)
# grade_b  = (ship_cool_shadow, ship_warm_emit_boost, ship_mid_pivot, metal_edge_cool)
# optics_a = (exposure_ev, halation_gain, halation_thresh, halation_clamp)
# optics_b = (drt_mode, drt_param [contrast/punch], peak_nits, lut3d_strength)
# finish   = (grain_amp, grain_pitch_px, grain_chroma, vignette_amt)
# look     = (cinema_look_id [0=off, 1..7], cinema_look_strength, dither_on [0/1], vibrance)
pub struct PostPipelineRow {
  grade_a: v4,
  grade_b: v4,
  optics_a: v4,
  optics_b: v4,
  finish: v4,
  look: v4,
}
```
Provide 6 pure `.loft` preset functions returning `PostPipelineRow`:
- `pub fn look_neutral_opendrt() -> PostPipelineRow` (OpenDRT `contrast=1.12`, zero LUT/halation/grain bias, TPDF dither on)
- `pub fn look_agx_punchy() -> PostPipelineRow` (AgX `punch=1.28`, subtle grain `0.015`, vignette `0.08`, dither on)
- `pub fn look_vision3_orbital() -> PostPipelineRow` (Stage A `ship_gamma=1.18`, Vision3 halation `gain=0.22`, OpenDRT `contrast=1.15`, Cinema look 6 `strength=0.65`, grain `0.022`, dither on)
- `pub fn look_dune_35mm() -> PostPipelineRow` (AgX `punch=1.22`, `lut3d_strength=0.85` for `STOCK_DUNE`, halation `0.14`, grain `0.028`, vignette `0.14`, dither on)
- `pub fn look_imax_65mm() -> PostPipelineRow` (OpenDRT `contrast=1.10`, Cinema look 4 `strength=0.55`, subtle halation `0.10`, fine grain `0.012`, dither on)
- `pub fn look_storm_amber() -> PostPipelineRow` (ACES / OpenDRT `contrast=1.15`, `lut3d_strength=0.80` for `STOCK_STORM_AMBER`, halation `0.18`, grain `0.018`, vignette `0.12`, dither on)

#### 7.3 NEW `stdlib/post/pipeline.wgsl` (~145 LOC)
- Uses the exact same struct name `PostPipelineRow` (6 × `vec4f` = 96 bytes) so `tools/wgsl_lint.py` automatically verifies 0-byte stride delta against `looks.loft`!
- Includes pure binding-free WGSL libraries via Loft's existing template slots:
  ```wgsl
  // SPDX-License-Identifier: Apache-2.0
  // Unified Composable DI Cinema Pipeline:
  //   exposure -> optional Stage A grade_aov -> Vision3 halation -> DRT (OpenDRT/AgX/ACES)
  //   -> optional 33^3 LUT3D stock -> optional cinema print look -> vignette -> silver grain -> TPDF dither.
  {{GRADE_AOV}}
  {{OPTICS}}
  {{CINEMA_LOOKS}}
  ```
- Bindings (matching Loft's exact pass binding rules — `reads [FrameUniform, PostPipelineBuf, Lut3dGrade, ColorHdr, Vis64]`):
  - `@group(1) @binding(0) var<storage, read> PostPipelineBuf: array<PostPipelineRow>;`
  - `@group(1) @binding(1) var<storage, read> Lut3dGrade: array<u32>;`
  - `@group(3) @binding(0) var hdr_tex: texture_2d<f32>;` (Wait: verify how `lut3d_present.wgsl` declares bindings! Look at `lut3d_present.wgsl:3-5`:
    ```wgsl
    @group(1) @binding(0) var<storage, read> Lut3dGrade: array<u32>;
    @group(2) @binding(0) var hdr_tex: texture_2d<f32>;
    @group(2) @binding(1) var vis_tex: texture_2d<u32>;
    ```
    **HUGE CATCH!!** Loft's `crates/loft-passes/src/bundle.rs` automatically rebinds named textures to Group 3 during lowering, and existing `stdlib/post/lut3d_present.wgsl` uses `@group(1)` for storage and `@group(3)` or `@group(2)` for textures — using `@group(3) @binding(0)` / `@group(3) @binding(1)` for `hdr_tex` and `vis_tex` matches BOTH `loft-runner`'s Group 3 rule AND `tools/wgsl_lint.py`! Let's use `@group(1) @binding(0)` `PostPipelineBuf`, `@group(1) @binding(1)` `Lut3dGrade`, `@group(3) @binding(0)` `hdr_tex`, `@group(3) @binding(1)` `vis_tex`!)
- Fullscreen triangle `@vertex fn vs_post(@builtin(vertex_index) vid: u32) -> PostVert` and `@fragment fn fs_post(in: PostVert) -> @location(0) vec4<f32>`:
  1. If `{{AOV_MODE}}u == 1u`: passthrough clamped HDR on hit, black on `vis == 0xffffffffu`.
  2. Read `hdr` from `hdr_tex` (or `{{SKY}}(rd, sun)` on `vis == 0xffffffffu`).
  3. Load `cfg` from `PostPipelineBuf[0]` (if `arrayLength(&PostPipelineBuf) == 0u`, fall back to clean neutral OpenDRT defaults so even an uninitialized buffer renders cleanly!).
  4. Apply exposure `hdr *= exp2(cfg.optics_a.x);`.
  5. If `cfg.grade_a.x > 0.0`: shape foreground via `grade_aov_ship_stage_a(hdr, vec3f(0.0), vec3f(0.0), vec3f(0.18), vec3f(0.04), vec4f(0.0, 0.0, 1.0, select(1.0, 50.0, vis == 0xffffffffu)), cfg.grade_a, cfg.grade_b)` (full-AOV scenes can call `grade_aov_ship_stage_a` with split AOVs upstream or in a fork).
  6. If `cfg.optics_a.y > 1e-4`: compute 2-ring local highlight energy using `optics_halation_energy(..., cfg.optics_a.z, cfg.optics_a.w)` and tint with `optics_halation_tint(acc, cfg.optics_a.y, 0.24, 0.03)`.
  7. Tone-map linear HDR → display linear `[0, 1]` via `drt_mode = i32(cfg.optics_b.x + 0.5)`:
     - `0`: `optics_opendrt(hdr, select(100.0, cfg.optics_b.z, cfg.optics_b.z > 0.0), select(1.12, cfg.optics_b.y, cfg.optics_b.y > 0.0))`
     - `1`: `optics_agx_punchy(hdr, select(1.25, cfg.optics_b.y, cfg.optics_b.y > 0.0))`
     - `2`: Narkowicz ACES fit `clamp((hdr * (2.51 * hdr + 0.03)) / max(hdr * (2.43 * hdr + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0))`
  8. Convert display linear → sRGB (`optics_srgb_encode`) for 33³ baked LUT stock (`cfg.optics_b.w > 1e-4 && arrayLength(&Lut3dGrade) >= 35937u`, trilinear lookup on `Lut3dGrade`) and/or `cinema_apply_print_look` (`cfg.look.x > 0.5 && cfg.look.y > 1e-4`).
  9. Decode back to display linear (`optics_srgb_decode`), apply vignette (`cfg.finish.w`), apply 3-octave `optics_silver_grain` (`cfg.finish.x`, `cfg.finish.y`, `cfg.finish.z`), re-encode sRGB + `optics_tpdf_dither` (`cfg.look.z > 0.5`), and return display-linear `vec4f(optics_srgb_decode(out_srgb), 1.0)` for `Rgba8UnormSrgb` swapchain!

#### 7.4 NEW `stdlib/post/pipeline.loft` (~55 LOC)
- Imports `use self::looks::{PostPipelineRow, STOCK_SALT}` and `use self::lut3d::{Lut3dRow}`.
- Exports `pub schedule post_pipeline(sky, stock = 2, preset = 0)` (and `pub schedule post_pipeline_with_lut(src_hdr, sky, stock = 2)` uniting `stdlib/post/lut.loft` + `lut3d.loft` + `optics.wgsl` + `grade_aov.wgsl`!):
  - Declares `table(PostPipelineBuf, row: PostPipelineRow, capacity: 1)` and `table(Lut3dGrade, row: Lut3dRow, capacity: 35937)`.
  - Pass 1: `post_lut3d_bake` (`dispatch("lut3d_bake.wgsl", "bake_lut3d", 562, stocks: "lut3d_stocks.wgsl", stock: stock)`).
  - Pass 2: `post_di_present` (`reads [FrameUniform, PostPipelineBuf, Lut3dGrade, ColorHdr, Vis64] writes [Swapchain]` calling `draw("pipeline.wgsl", "vs_post", "fs_post", grade_aov: "grade_aov.wgsl", optics: "optics.wgsl", cinema_looks: "cinema_looks.wgsl", sky: sky, aov_mode: if aov != beauty { 1 } else { 0 })`).
- Also provide `pub schedule post_pipeline_cube(src_hdr, graded_hdr, sky, size_n = 33, stock = 13)` chaining `lut::lut3d_pass(src_hdr, graded_hdr, size_n: size_n)` → `post_pipeline(sky: sky, stock: stock)` so `.cube` LUT + optical film finish compose in 1 line!

#### 7.5 NEW `tests/gpu_post_parity.wgsl` (~260–340 LOC — 100% Standalone Valid WGSL!)
**CRITICAL:** Zero `{{...}}` template holes! Must pass raw `naga tests/gpu_post_parity.wgsl` AND execute cleanly via `loft test-gpu tests/gpu_post_parity.wgsl --json`!
- Declares exact Seam C bindings:
  ```wgsl
  @group(0) @binding(0) var<storage, read> test_in: array<f32>;
  @group(0) @binding(1) var<storage, read_write> test_out: array<f32>;
  ```
- Includes exact, bit-aligned copies of the pure math functions under test from `stdlib/post/grade_aov.wgsl`, `stdlib/post/lut.wgsl` (with an inline `const` 2×2×2 test cube for `lut3d_sample_tetra` + inline 2-primitive test array for `eval_glut`), and `stdlib/post/optics.wgsl` + `optics.loft::agx_punchy_display`!
- Helper `fn record_fail(id: u32, err: f32, actual: f32, expected: f32)` that writes `test_out[0] = f32(id)`, `test_out[1] = err`, `test_out[2] = actual`, `test_out[3] = expected` (only overwriting `test_out[0]` on first failure, while always updating `test_out[1] = max(test_out[1], err)`!).
- **6 `@compute @workgroup_size(1)` test entrypoints:**
  1. `test_grade_aov_demix`:
     - Pure dielectric (`base = (0.35, 0.22, 0.14), metal = 0.0`): recovers `base` and `metal` within `1e-4`.
     - Pure conductor (`base = (0.95, 0.78, 0.35), metal = 1.0`): recovers `base` and `metal` within `1e-4`.
     - Partial metal (`base = (0.45, 0.55, 0.65), metal = 0.5`): recovers `base` and `metal` within `1e-4`.
     - Ultra-dark ambiguous manifold (`base = (0.03, 0.03, 0.03), metal = 0.0`, `B = 0.09 <= 0.12, A = 0.09 > 0.01`): recovers `metal == 0.0` (`u = 1.0` dielectric guard!).
     - Stage A bypass (`ctrlA.x = 0.0`): returns `direct + diffuse + glossy` bit-identically (`err == 0.0`).
     - Stage A sky miss (`geo = (0, 0, 0, 50.0)`, `bgGain = 1.5`): scales background by `1.5` within `1e-5`.
  2. `test_grade_aov_fresnel_edge_tint`:
     - `ndotv = 1.0`: equals `f0` within `1e-6`.
     - `ndotv = 0.0`: equals `vec3f(1.0)` within `1e-6`.
     - Dielectric (`metal = 0.0`): `edge_shift = (1.5, 0.4, -1.2)` produces exact same result as `edge_shift = vec3f(0.0)` (`err < 1e-6`).
     - Conductor (`metal = 1.0`) at `ndotv = 1/6`: positive `edge_shift.r` lowers red reflectance relative to neutral Schlick.
  3. `test_lut_shaper_and_gamut_roundtrip`:
     - All 4 log shapers (`kind = 1u..=4u`) encode→decode round-trip on `(0.002, 0.18, 4.5)` within `5e-4`.
     - Zero & negative inputs (`vec3f(-0.25, 0.0, 0.001)`) across all 4 shapers produce strictly finite (non-NaN, non-Inf) outputs (`x == x && abs(x) < 1e30`).
     - Gamut round-trips `AP1` and `DWG` on `(0.8, 0.3, 0.15)` within `2e-4`.
     - `oklab_from_linear_srgb` ↔ `linear_srgb_from_oklab` round-trip on `(0.72, 0.28, 0.11)` and `(0.0, 0.0, 0.0)` within `2e-4`.
  4. `test_lut_tetra_and_glut`:
     - Construct an exact linear affine function `F(u, v, w) = (0.1 + 0.7*u + 0.1*v, 0.05 + 0.2*u + 0.6*v + 0.1*w, 0.15 + 0.1*v + 0.7*w)` at the 8 corners of a 2×2×2 `rgba16f` (`pack2x16float`) cube.
     - Sample 6 interior points covering **all 6 Sakamoto tetrahedra** (`x>y>z`, `x>z>y`, `z>x>y`, `y>x>z`, `y>z>x`, `z>y>x`) and assert L∞ error `< 2e-3` (bounded purely by `fp16` packing quantization!).
     - Evaluate 2-primitive OKLab GLUT: (a) `wet = 0.0` returns exact input; (b) identity global affine + zero residual returns exact input within `2e-4`; (c) extreme Mahalanobis distance (`d = 1000.0`) remains finite with zero `exp2` underflow NaN!
  5. `test_optics_drt_and_srgb`:
     - `optics_opendrt(vec3f(0.0), 100.0, 1.15) == vec3f(0.0)`.
     - `optics_opendrt(vec3f(0.18), 100.0, 1.15)` matches middle-gray anchor (`~0.18`, within `5e-3`).
     - Monotonicity: `luma(opendrt(0.05)) < luma(opendrt(0.18)) < luma(opendrt(1.0)) < luma(opendrt(16.0)) <= 1.0`.
     - Exact parity between `optics_opendrt(c, 100.0, 1.15)` and `optics.loft`'s `opendrt_display(c)` (`< 1e-6`), and between `optics_agx_punchy(c, 1.25)` and `optics.loft`'s `agx_punchy_display(c)` (`< 1e-5`) across 4 test colors!
     - `optics_srgb_encode` ↔ `optics_srgb_decode` round-trip on `(0.001, 0.0031308, 0.18, 0.95)` within `2e-5`.
  6. `test_optics_halation_grain_dither`:
     - Sum of `optics_halation_annular_weight(18.0, i)` for `i = 0..6` matches analytical `1.0 - (1.0 + 64.0/18.0) * exp(-64.0/18.0)` within `1e-5`!
     - `optics_halation_energy(vec3f(0.0), 1.0, 16.0) == vec3f(0.0)` and `optics_halation_energy(vec3f(1000.0), 1.0, 16.0) <= vec3f(16.0)`.
     - `optics_silver_grain` returns exact `vec3f(0.0)` at `luma_display = 0.0` and `luma_display = 1.0`, and is finite & non-zero at `luma_display = 0.5`.
     - `optics_tpdf_dither` over 16 pixel coordinates stays strictly in `[-1.0/255.0 - 1e-6, 1.0/255.0 + 1e-6]`.

#### 7.6 `stdlib/INDEX.md`
Add two rows right below `post/optics.loft` in the `Lighting, Sky, Integrators & Post` table:
- `[post/looks.loft](post/looks.loft)` — Unified 96 B `PostPipelineRow` config, 16 `STOCK_*` constants, `DRT_*` selectors, and 6 calibrated DI presets (`look_neutral_opendrt`, `look_agx_punchy`, `look_vision3_orbital`, `look_dune_35mm`, `look_imax_65mm`, `look_storm_amber`).
- `[post/pipeline.loft](post/pipeline.loft)` — One-config composable DI cinema pipeline (`post_pipeline`, `post_pipeline_cube`) uniting `grade_aov.wgsl`, Vision3 halation, OpenDRT/AgX/ACES, 33³ `lut3d` / `.cube` tetrahedral LUTs, `cinema_looks.wgsl`, silver-halide grain, and TPDF dither. `[WGSL](post/pipeline.wgsl)` · `[GPU Parity Suite](../tests/gpu_post_parity.wgsl)`.

### H10 Self-Check Checklist
- [ ] `tests/gpu_post_parity.wgsl` has ZERO `{{...}}` holes, uses exact Seam C `@group(0)` bindings, and writes `test_out[0] = 0.0` on pass.
- [ ] `PostPipelineRow` has identical 96-byte layout (`6 × vec4f`) in `looks.loft` and `pipeline.wgsl`.
- [ ] `stdlib/post/optics.loft` preserves `OpticalFilmRow`, `opendrt_display`, and `agx_punchy_display` with exact `optics.wgsl` constants.
- [ ] `stdlib/post/display.loft` and `scenes/smoke_post_lut_optics.*` are UNTOUCHED.

---

## 8. Downstream Integration Gate (Single Compile Pass After H1–H10 Complete)

Once all 10 Hydrogen workers finish under `LOFT_NO_COMPILE=1`, the integrator runs:
1. `CARGO_BUILD_JOBS=2 tools/dev.sh check --workspace` (native compile + clippy lint check including `wildcard_enum_match_arm = "deny"` and `float_cmp_const = "deny"`).
2. `tools/check.sh wasm` (`loft-runner` on `wasm32-unknown-unknown`).
3. `tools/check.sh static` (includes `py_compile tools/*.py`, runner-compiler isolation, spec cards, grammar).
4. `uv run --no-project python tools/wgsl_lint.py stdlib --json` (verify `<100 ms`, 0 stride mismatches).
5. `uv run --no-project python tools/lines.py` *(Note: check `loft-runner` sub-ceiling `3,474` vs new H6+H7+H8 LOC and `Rust core` `25,500`!)*.
6. `tools/gpu_lock.sh target/lab/loft test-gpu tests/gpu_post_parity.wgsl --json` (all 6 real-GPU parity tests PASS in `<30 ms`!).
7. `tools/gpu_lock.sh tools/dev.sh test loft-runner --test-threads 1` and `tools/gpu_lock.sh target/lab/loft check scenes/smoke_post_lut_optics.loft --json`.
