# Adversary #1 Audit: Naga-IR & Compiler Soundness Red-Team of Loft v2 Spec (`07`)

**Auditor:** Adversary #1 (Naga-IR & Compiler Soundness Red-Teamer)  
**Target Spec:** `agent_notes/2026-12-21_loft_vs_wgsl_boundary_debate/07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`  
**Verified Against:** Workspace `naga = "=30.0.1"`, `wgpu = "=30.0.1"`, `wgpu-naga-bridge = "=30.0.1"` (`Cargo.toml:13-14`, `crates/loft-runner/Cargo.toml:17`), `#![deny(clippy::wildcard_enum_match_arm)]` (`Cargo.toml:25`), and live source in `crates/loft-{emit,passes,runner,ir,format,parse,eval}/`.  
**Scope:** 0 LOC touched in `crates/`.

---

## Executive Verdict: Right Direction, Four Structural Soundness Holes & 2.4× LOC Underestimation

The core thesis of Spec `07` — unifying `.loft` and `.wgsl` on `naga::Module` instead of `{{HOLE}}` text splicing — is **architecturally sound** and genuinely kills the `frame_pass.rs` string-surgery disease.

However, Spec `07` as written has **four concrete compiler-soundness & ABI bugs** that will fail validation or silently corrupt runtime behavior on day one, plus a **2.1×–2.75× underestimation of Rust core LOC** for the IR passes under `wildcard_enum_match_arm = "deny"`:

| Component | Spec `07` LOC | Honest LOC (`naga 30.0.1` + no-wildcard lint) | Showstopper Defect in Spec `07` |
|---|---:|---:|---|
| **`naga_link`** | `~260` | **`~480–650`** *(using `naga::compact::compact` for DCE!)* | Rebinds all resources into `@group(1)` (crashes `loft-runner` `BindAccess::group()`), ignores tandem `types`/`global_expressions` order, `special_types`, `diagnostic_filters`, `ptr<uniform, T>` breakage, and `.loftb`/WebGPU/hot-reload `ShaderTarget::NagaIr` gaps. |
| **`naga_reflect`** | `~150` | **`~280–350`** | Fails on `optics.wgsl` & `lut.wgsl` (`vec2u`/`vec3u`), silently corrupts WGSL `@align`/`@size` & `bool` storage layouts, causes nominal struct `CallError::ArgumentType` mismatch (`loft_type_Foo` vs `Foo`), and leaks `f16`/`NONDET_FEATURES` into `Det` passes. |
| **`naga_fuse`** | `~180` | **`~380–480`** | Pointwise proof is **unsound** (misses `ImageSample` 2×2 taps, SSBO neighbor taps, `var<private>` state, `ping_pong` parity, `Swapchain` storage-texture ban, `on dirty` trigger mismatch, MRT fan-out, half-res `View(0.5)` extent mismatch, and WebGPU 8-SSBO stage limit). |
| **`naga_ad`** | `~220` | **`~550–750`** | Promises to differentiate `optics_opendrt` & `lut3d_sample_tetra` (both C0/piecewise-linear with `if`/`clamp`/`floor`/`unpack2x16float` + 3×3 Jacobian + non-local glare floor) without distinguishing `C1` `diff` from Clarke `subdiff`, ignoring Naga `LocalVariable` shadowing & `f16` overflow. |
| **Total IR Core** | **`~810`** | **`~1,690–2,230`** | **2.1×–2.75× over Spec `07`'s budget** — blows Wave 2 & Wave 4 ceilings unless `naga_ad` is deferred and `naga::compact` is reused. |

---

## 1. Breaking `naga_link` Against Real `naga 30.0.1` Internals & `loft-runner`

### 1.1 Hard ABI Crash: Spec `07`'s `@group(1)` Rebinding Contradicts `loft-runner`
Spec `07` §3A & §3B state:
> *every `@group(1) @binding(N)` global referenced by an entrypoint (`hdr`, `out`, `lut_buf`, `params`) with its exact `TypeInner` & `AddressSpace` (read-only vs read-write storage, 2D/3D texture, uniform)*  
> *`naga_link` rewrites each entrypoint's `@group(1) @binding(N)` indices directly on `naga::GlobalVariable.binding`*

**Verified failure in `crates/`:**
1. `crates/loft-ir/src/bundle.rs:88-94` (`BindAccess::group()`) and `crates/loft-runner/src/schedule.rs:163` (`if p.bindings.iter().any(|x| x.group != x.access.group() ...) { return Err(RunnerError::AbiMismatch); }`) **strictly partition bind groups by access class**:
   - **Group `0`:** Reserved exclusively for `(0,0)` `FrameUniform`, `(0,1)` `input_buffer`, `(0,2)` `param_buffer`, `(0,3)` `STEP_UNIFORM_BINDING` (`crates/loft-runner/src/encode.rs:146-156`).
   - **Group `1`:** **ONLY** `BindAccess::ReadStorage` (`var<storage, read>`).
   - **Group `2`:** **ONLY** `BindAccess::ReadWriteStorage` (`var<storage, read_write>`).
   - **Group `3`:** **ONLY** `SampledTex`, `StorageTex`, `BindlessTexArray`, `Sampler`, `AccelerationStructure`.
2. `crates/loft-runner/src/bindings.rs:73` **unconditionally rejects every non-Group-0 `AddressSpace::Uniform` buffer** with `RunnerError::AbiMismatch`!
3. Look at how `crates/loft-passes/src/bundle.rs:64` hacks around this today:
   ```rust
   if g.space == AddressSpace::Uniform { g.space = AddressSpace::Storage { access: StorageAccess::LOAD }; }
   ```
   **Latent Naga soundness bug in that hack:** Rewriting `g.space` from `Uniform` to `Storage` without rewriting function parameter types **crashes Naga validation** (`CallError::ArgumentType`) whenever any WGSL helper takes `ptr<uniform, T>`. Furthermore, WGSL `uniform` buffers enforce 16-byte array element stride whereas `storage` does not, so blindly flipping `space` without checking `TypeFlags::HOST_SHAREABLE` / `Pointer` types is fragile.

**Fix:** `naga_link` MUST assign `(group, binding)` via `BindAccess::group()` (`1` / `2` / `3`), NOT `@group(1)` for everything. For non-Group-0 `var<uniform>` globals in `use wgsl`, either (a) reject `ptr<uniform, T>` helpers and keep the uniform→`ReadStorage` promotion ONLY for root globals that never pass `ptr<uniform>` to callees, OR (b) add `BindAccess::Uniform` to `loft-ir/src/schema.rs` + `loft-runner/src/{bindings,interop}.rs` (note: this bumps `LOFTB001` wire schema).

---

### 1.2 Seven `naga 30.0.1` Arena-Merging Landmines Spec `07` Ignored

Inspecting `naga-30.0.1/src/ir/mod.rs:2800-2845`, a `naga::Module` has **10 coupled arenas/fields** (not 5):
`types: UniqueArena<Type>`, `special_types: SpecialTypes`, `constants: Arena<Constant>`, `overrides: Arena<Override>`, `global_variables: Arena<GlobalVariable>`, `global_expressions: Arena<Expression>`, `functions: Arena<Function>`, `entry_points: Vec<EntryPoint>`, `diagnostic_filters: Arena<DiagnosticFilterNode>`, `diagnostic_filter_leaf: Option<Handle<DiagnosticFilterNode>>`, `doc_comments: Option<Box<DocComments>>`.

Every one of these breaks a naive ~260 LOC arena merger:

1. **Tandem Topological Ordering Between `types` and `global_expressions` (`naga-30.0.1/src/ir/mod.rs:2784-2795`):**
   - `TypeInner::Array { size: ArraySize::Pending(Handle<Override>), .. }` and `BindingArray` reference `overrides` → `global_expressions`, while `global_expressions` (`Compose { ty, .. }`, `ZeroValue(ty)`, `Constant` → `ty`) reference `types`.
   - Naga's validator enforces that there exists a single interleaved topological order across `types` and `global_expressions`. Appending all `src.types` then all `src.global_expressions` **fails validation** whenever a `const` struct/array expression precedes an `override`-sized array type (or vice versa). Merging MUST run a **tandem forward walk** (exact dual of `naga-30.0.1/src/compact/mod.rs:475-525` `type_expression_tandem`).
2. **Nominal Struct Identity Collision in `UniqueArena<Type>` (`naga-30.0.1/src/ir/mod.rs:823, 943`):**
   - `UniqueArena<Type>` deduplicates by `PartialEq + Hash` including `Type.name`, AND Naga treats two structs with different names as **incompatible nominal types** (`compare_types`).
   - Today `crates/loft-emit/src/naga_ir/types.rs:102` emits `.loft` structs named `loft_type_{name}`, while `lut.wgsl` names them `Lut3dHeader`. If `.loft` constructs a reflected `lut::Lut3dHeader` and passes it to `lut::helper(h: Lut3dHeader)`, Naga rejects the call with `CallError::ArgumentType` unless `naga_link` **pins the exact canonical `Handle<Type>`** (same `Type.name` & exact member offsets) across both `.loft` lowering and `.wgsl` modules.
   - Conversely, if module A and module B BOTH define an unrelated private struct named `Config`, leaving both named `Config` causes `naga::back::wgsl` / Namer ambiguity or accidental dedup if layouts happen to match; mangling module-private structs (`{mod_alias}__{name}`) is mandatory while keeping shared reflected structs unmangled (or canonicalized to `{def_mod}__{name}` at BOTH definition and call sites).
3. **`special_types: SpecialTypes` Unification (`naga-30.0.1/src/ir/mod.rs:2599-2660`):**
   - Holds 5 singleton `Option<Handle<Type>>` fields (`ray_desc`, `ray_intersection`, `ray_vertex_return`, `external_texture_params`, `external_texture_transfer_function`) AND `predeclared_types: FastIndexMap<PredeclaredType, Handle<Type>>` (`ModfResult`, `FrexpResult`, `AtomicCompareExchangeWeakResult`).
   - If two merged modules both call `modf()` or `rayQueryInitialize()`, cloning the second module's `PredeclaredType` handle without unifying it onto `dst.special_types` causes Naga validation failure (`InvalidRayDescriptor` / type mismatch).
4. **`overrides: Arena<Override>` Pipeline `@id(N)` Collisions (`naga-30.0.1/src/ir/mod.rs:1079-1089`):**
   - Two `.wgsl` modules declaring `@id(0) override X: u32 = 1u;` fail validation on duplicate numeric `Override.id` after merge. `naga_link` must either detect & report `E520` duplicate override IDs or only merge reachable overrides.
5. **`diagnostic_filters: Arena<DiagnosticFilterNode>` Tree Remapping (`naga-30.0.1/src/ir/mod.rs:2492, 2834`):**
   - Both `Module::diagnostic_filter_leaf` and every `Function::diagnostic_filter_leaf` index into `Module::diagnostic_filters` (a parent-pointer tree). Forgetting to copy/remap `diagnostic_filters` causes out-of-bounds panics or validation failures on any `.wgsl` file using `diagnostic(off, derivative_uniformity);`.
6. **Global Variable Unification vs Isolation:**
   - **Group 0 globals** (`@group(0) @binding(0)` `FrameUniform`, `(0,1)` `loft_inputs`, `(0,2)` `loft_params`, `(0,3)` `StepUniform`) declared in multiple linked modules MUST unify to ONE `Handle<GlobalVariable>` (verifying compatible layout) — otherwise `ValidationFlags::BINDINGS` rejects duplicate `(0, 0)`.
   - **`var<private>` and `var<workgroup>` globals** MUST NEVER merge across distinct modules/passes (each must stay distinct and mangled to prevent silent state aliasing or shared-memory corruption).
7. **`Statement::Emit(Range<Expression>)` Contiguity & `needs_pre_emit()` (`naga-30.0.1/src/arena/range.rs:24`):**
   - Good news for `naga_link`: copying a `Function` whole-sale preserves its internal `Function::expressions` indices, so `Statement::Emit(Range<Expression>)` ranges stay valid verbatim (only cross-module handles `Type`, `Constant`, `Override`, `GlobalVariable`, `Function`, `DiagnosticFilterNode` are remapped).
   - Bad news for any pass that mutates expressions inside a function (`naga_fuse` inlining, `naga_ad`, or replacing a `GlobalVariable` load with a function argument): inserting or deleting expressions inside `Function::expressions` invalidates `Range<Expression>` bounds and `needs_pre_emit()` invariants unless the function is rebuilt cleanly via `FnBuilder`.
8. **`EntryPoint` Handle Fields (`naga-30.0.1/src/ir/mod.rs:2553-2576`):**
   - `workgroup_size_overrides: Option<[Option<Handle<Expression>>; 3]>` references `Module::global_expressions`, and `early_depth_test`, `task_payload`, `incoming_ray_payload`, `mesh_info` all carry handles/metadata that must be preserved & remapped.

### 1.3 Massive Simplification Spec `07` Missed: Use `naga::compact::compact` Instead of Hand-Rolling DCE!
Spec `07` §3B proposes hand-writing per-entrypoint reachability DCE inside `naga_link`.
- Look at `naga-30.0.1/src/compact/`: Naga's own compactor is **2,605 LOC** across 6 files (`mod.rs` 1300 + `expressions.rs` 481 + `statements.rs` 461 + `handle_set_map.rs` 132 + `functions.rs` 121 + `types.rs` 110).
- **`naga::compact::compact(&mut module, naga::compact::KeepUnused::No)` is ALREADY `pub` in `naga 30.0.1` (`naga-30.0.1/src/lib.rs:124`, `compact/mod.rs:64`)!**
- **Safe, minimal algorithm for `naga_link`:**
  1. Merge root + transitive callee modules in deterministic `BTreeMap` topological order (tandem `types`/`global_expressions`, `special_types` unification, `diagnostic_filters` copy, Group-0 global unification, mangled module-private names, exhaustive handle remapper covering all 12 `TypeInner`, 31 `Expression`, 19 `Statement` variants under `wildcard_enum_match_arm = "deny"`).
  2. Retain only the active `entry_points` for this pass (`module.entry_points.retain(...)`).
  3. Rebind surviving resource globals to `(access.group(), slot)` via `BindAccess::group()`.
  4. Validate with `Validator::new(ValidationFlags::all(), caps)` *(required precondition: `compact` panics on invalid IR!)*, then call **`naga::compact::compact(&mut module, KeepUnused::No)`** — stripping all unreachable functions, globals, overrides, and types in **3 LOC** instead of 500 LOC!
  5. *(Caveat in `compact/mod.rs:226`)*: `compact` intentionally keeps *named* concrete `constants` — harmless since constants consume zero bind-group slots or memory.

### 1.4 `wgpu::ShaderSource::Naga`, `PipelineCache`, `.loftb`, and WebGPU Reality Check
Inspecting `crates/loft-runner/src/{lib.rs,encode.rs,schedule.rs}` and `crates/loft-format/src/bundle.rs`:
1. **`loft-runner` ALREADY uses `wgpu::ShaderSource::Naga` on native!**
   - `crates/loft-runner/src/encode.rs:235-242` (`shader_sources`) already passes `wgpu::ShaderSource::Naga(Cow::Owned(shader.ir))` to `device.create_shader_module`, and `crates/loft-runner/src/lib.rs:143` already exposes `Runner::load_with_modules(&mut self, b: &Bundle, modules: BTreeMap<ModuleId, naga::Module>)`.
   - **What's wasted today:** `crates/loft-passes/src/bundle.rs:84` prints every `naga::Module` to WGSL text → `loft-runner/src/schedule.rs:146` parses it right back into `naga::Module` and validates it → `wgpu-core` validates `ShaderSource::Naga` a **third time**! Passing linked `naga::Module`s directly through `load_with_modules` eliminates the print + re-parse round-trip immediately.
2. **Three broken seams if you drop WGSL bytes from `Bundle`:**
   - **`.loftb` persistence:** `Cargo.toml:14` does NOT enable `naga`'s `serialize`/`deserialize` features, `crates/loft-format/src/bundle.rs:133-152` (`validate_wgsl`) rejects `ShaderTarget::NagaIr`, and `crates/loft-runner/src/schedule.rs:150` returns `RunnerError::Unsupported("Naga IR requires an in-memory module")` when decoding `.loftb` from disk. Furthermore, `naga`'s serde format is NOT version-stable across Naga bumps.
   - **Browser WebGPU:** `crates/loft-runner/src/encode.rs:236-239` MUST feed `wgpu::ShaderSource::Wgsl` on `wgpu::Backend::BrowserWebGpu`.
   - **Hot reload (`POST /reload`):** `crates/loft-runner/src/lib.rs:202-214` (`hot_swap_module`) ONLY accepts `wgsl: &str` and explicitly calls `supplied.remove(&module)`! You need a 15-LOC `hot_swap_naga_module(&mut self, id, module_id, ir: naga::Module)` to get zero-print hot reload.
3. **`wgpu::PipelineCache` determinism hazard:** `wgpu` hashes the shader IR/backend output for `PipelineCache`. If `naga_link` iterates any `HashMap`/`FastHashMap` while merging arenas or generating mangled names, arena indices fluctuate across runs → **100% `PipelineCache` misses** and non-deterministic `LOFTB001` BLAKE3 hashes. Every table in `naga_link` MUST be `BTreeMap`/`IndexMap` in canonical source order.
4. **No version skew:** Workspace pins `wgpu = "=30.0.1"`, `naga = "=30.0.1"`, `wgpu-naga-bridge = "=30.0.1"` (`Cargo.toml:13-14`, `crates/loft-runner/Cargo.toml:17`) — exact lockstep match.

---

## 2. Breaking `naga_reflect` (`use wgsl`)

Look at `.loft`'s actual checked type system (`crates/loft-parse/src/ast.rs:584-610`) and lowering (`crates/loft-emit/src/naga_ir/types.rs:72-112`):
`Ty` has **ONLY**: `Void, Bool, U32, I32, F32, AbstractInt, VecN(u8)` *(hardcoded `Scalar::F32` at `types.rs:78`!)*, `Geo, Xform, Map, Row, Struct, Array(Box<Ty>, u32), Frame, Bsdf, Id, Table, Verdict`.

### 2.1 Eight Real WGSL Constructs That Crash or Silently Corrupt `naga_reflect`

| # | WGSL Construct (`naga::TypeInner`) | Real Example on Disk | What Breaks Naively |
|---|---|---|---|
| 1 | **Integer / Bool Vectors (`vec2u`, `vec3u`, `vec2i`, `vec4b`)** | `stdlib/post/lut.wgsl:178` (`lut3d_load(p: vec3u, n: u32)`), `stdlib/post/optics.wgsl:126` (`optics_hash3(p: vec2u, seed: u32)`) | `Ty::VecN(n)` is **`f32`-only** (`types.rs:78`). Reflecting `optics.wgsl` or `lut.wgsl` crashes immediately if `naga_reflect` tries to map all helper functions into `Ty`! |
| 2 | **`mat3x3<f32>` (16B align, 48B stride!) & `matCxR<f32>`** | `lut.wgsl:48`, `optics.wgsl:58`, `FrameUniform` (`types.rs:186`) | `mat3x3<f32>` has **3×16B = 48B** (4B trailing pad per column), NOT 9 packed floats (36B). Not in `Ty` (`Ty::Xform` is a `LoftXform { r, t }` struct), and `Ty::words()` (`ast.rs:627`) cannot pack column padding holes. |
| 3 | **`f16`, `f64`, `i64`/`u64`** | `tier requires(f16)` kernels | Not in `Ty`; `f16` alters struct alignment (2B/4B/8B) AND is in `GpuFeatures::NONDET_FEATURES` (`loft-ir/src/bundle.rs:52`). Calling an `f16` `.wgsl` helper from a `Det` pass silently breaks `E504` determinism unless `naga_reflect` propagates capability taint! |
| 4 | **`atomic<i32>` / `atomic<u32>` / `atomic<f32>`** | Histograms, NRC accumulators, indirect counters | `TypeInner::Atomic` is **NOT constructible and NOT copyable** (`TypeFlags::DATA` is false). Reflecting a struct with an `atomic` field as a normal `.loft` `struct` lets `.loft` construct/copy/return it → Naga validation crash. |
| 5 | **Runtime-sized `array<T>` & Flexible-Tail Structs (`struct S { n: u32, xs: array<T> }`)** | Storage buffers with header + unsized tail array | `Ty::Array(T, u32)` requires compile-time `u32`. Worse, `loft`'s `table` assumes `array<Row>` with fixed `stride_bytes`; a flexible-tail struct has **no uniform row stride** (`ir.types[ty].inner.size(ctx)` returns only header + 1 element!). |
| 6 | **Custom `@align(N)` / `@size(N)` & `bool` Inside Structs** | Uniform/storage structs with explicit alignment; WGSL helper structs with `bool` | **SILENT ABI CORRUPTION!** `crates/loft-emit/src/naga_ir/types.rs:124-136` recomputes struct member offsets from natural alignment alone (silently dropping WGSL `@align`/`@size`!), and `types.rs:74` turns `Ty::Bool` into `Scalar::U32` in storage (`4B`) vs `Scalar::BOOL` (`1B`) in private structs! |
| 7 | **Pointer Parameters (`ptr<function, T>`, `ptr<private, T>`, `ptr<storage, T>`)** | RNG helpers `fn next_u32(state: ptr<function, u32>) -> u32` | `.loft` has no pointer `Ty`. |
| 8 | **Resource Handles (`texture_depth_2d`, `texture_3d`, `texture_storage_2d<..., read_write>`, `sampler_comparison`, `ray_query`, `binding_array<T, N>`)** | Depth shadows, 3D LUTs, ray queries, bindless arrays | `ray_query` is local-var-only (illegal as global/arg); `binding_array` is **explicitly unimplemented** in `crates/loft-runner/src/interop.rs:88, 224` (`RunnerError::Unsupported("texture binding arrays")`); `frame_pass.rs:403-413` lacks custom `sampler`/`sampler_comparison` support; `read_write` storage textures fail on adapters without `TEXTURE_ADAPTER_SPECIFIC_FORMAT_FEATURES` (`interop.rs:78-84`). |

### 2.2 Exact Soundness Rule: 3-Tier Classification for `naga_reflect`
To guarantee `use wgsl "foo.wgsl" as m` **never crashes on valid WGSL and never silently corrupts ABI**, enforce this exact 3-tier reflection contract:

1. **Tier 1 — Reflected Value Types & Pure Callable Helpers (Full `.loft ↔ .wgsl` Interop):**
   - **Types:** `Scalar(F32 | U32 | I32 | Bool)`, `Vector { size: 2..=4, scalar: F32 }`, fixed `Array { size: Constant(n) }` of Tier-1, and `Struct`s whose members are all Tier-1 **with zero `Atomic` fields and zero `Dynamic` tails**.
   - **Canonical Layout & Nominal Pinning (CRITICAL):** Reflected structs are stored in `Prog` as `ReflectedWgslStruct { source_module_hash, naga_type_handle, exact_offsets, span, host_shareable }`. `loft-emit::naga_ir` MUST emit them by **copying the exact `naga::Type` (preserving `name`, `offset`, `span`)** — NEVER re-running `TypeCache::bound_record` or renaming to `loft_type_{name}`! Only `host_shareable` structs (no `bool` fields) may be used as `table(..., row: m::Foo)`.
   - **Functions:** Any non-entrypoint `naga::Function` whose parameters and return type are all Tier-1 (no pointers, no `vecNu`/`vecNi`/`f16`/`matCxR`) AND whose body does not reference un-bound pass globals (unless passed through a pass context) is reflected as a callable `.loft` function. Its transitive `naga::valid::Capabilities` (e.g., `SHADER_FLOAT16`, `SUBGROUP`, `RAY_QUERY`) are recorded on its symbol so calling it inside a `Det` pass triggers `E504` automatically!
2. **Tier 2 — Opaque Resource Ports (Pass-Wiring Only; Never Value-Typed in `.loft` Expressions):**
   - Every `@group(G) @binding(B)` global (`G != 0`) reachable from an `EntryPoint` (via `info.get_entry_point(ep)`) is reflected as a typed **Port Descriptor**:
     - `ReadStorage` / `ReadWriteStorage` of `Array { base, size: Dynamic, stride }`: exposes exact `stride_bytes` (even when `base` contains `mat3x3f`, `f16`, or `atomic<u32>`!) so `table` stride validation works without needing `.loft` to understand every field type!
     - `ReadStorage` / `ReadWriteStorage` of a single sized `Struct` or flexible-tail `Struct`: exposed as an **opaque byte-sized buffer port** (`min_bytes = inner.size(ctx)`, validated against `table.capacity * table.stride_bytes >= min_bytes`, NEVER falsely treated as a uniform row stride!).
     - `Image` (`Sampled` 1D/2D/2DArray/3D/Cube/MS, `Depth`, `Storage` RO/WO/RW/Atomic), `Sampler` (filtering / comparison), `AccelerationStructure`: reflected as opaque `#gpu_handle:*` port kinds checked against Loft `Target`/`Bake`/sampler/TLAS declarations.
     - `BindingArray`: rejected cleanly at `naga_reflect` with `E701` (`"binding_array requires runner support in interop.rs"`) until `interop.rs:224` is implemented (zero silent runtime surprises).
3. **Tier 3 — Module-Internal / Non-Reflected Items (Silently Skipped at Import, Clean Diagnostic on Direct Call):**
   - Internal WGSL helpers taking `vec2u`/`vec3u`/`mat3x3f`/`f16`/`ptr<...>` (like `optics_hash3` and `lut3d_load`) and `RayQuery` locals **MUST NOT fail `use wgsl`!** Record their names as `UnreflectableWgslFn(reason)` so `use wgsl "optics.wgsl" as opt` succeeds 100%, other WGSL functions inside `optics.wgsl` call them normally, and if `.loft` code tries to call `opt::optics_hash3(...)` directly, `loft-check` emits a clear `E701` naming the exact unsupported parameter type (`vec2<u32>`).

---

## 3. Breaking `naga_fuse` (`|>`)

Spec `07` §3C claims `naga_fuse` (~180 LOC) can inspect arbitrary stage `naga::Module`s, mechanically prove they are pointwise (*"no `WorkGroup` globals, no `Barrier`, no atomics, and no `ImageLoad`/`ImageSample` at non-`coord` offsets"*), and fuse maximal runs into one `@compute @workgroup_size(8, 8, 1)` (or fullscreen fragment) entrypoint.

### 3.1 Six Concrete Counterexamples That Break Spec `07`'s `naga_fuse`

1. **Counterexample A — Multiple Outputs (MRT AOVs), Fan-In (`grade_aov`), Fan-Out, and Alpha Loss:**
   - **Fan-in:** Spec `07`'s own example writes `Beauty |> grade_aov(AovBuf, cfg.grade)`. Real `stdlib/post/grade_aov.wgsl:60-68` takes **6 separate AOV inputs** (`direct, diffuse, glossy, albedo, f0, geo`), not a single `v3`!
   - **Fan-out (live mid-chain intermediates):** If upstream writes `Beauty` + `Albedo` + `Normal` + `Depth` (MRT) and a temporal denoiser or waveform scope ALSO reads `Beauty` *before* `lut::apply`, fusing `Beauty |> lut::apply |> opendrt` and eliding the `Beauty` target **breaks the second consumer**! Fusion across edge `u -> v` is ONLY legal when `out_degree(u) == 1` OR when the fused kernel explicitly **tees** (`ImageStore` / MRT `@location(1)`) the tapped intermediate.
   - **Alpha destruction:** `stdlib/post/lut.wgsl:317` preserves alpha (`return vec4f(lut3d_apply_hdr(raw.rgb), raw.a)`). Hardcoding `fn(pixel: v3, ...) -> v3` silently drops `.a`!

2. **Counterexample B — Mismatched Target Resolutions (`View(0.5)` Bloom/Halation vs `View(1.0)` HDR):**
   - In Loft (`crates/loft-parse/src/ast.rs:101`, `crates/loft-runner/src/encode.rs:416-438`), targets have `TargetExtent::View(scale)` (dynamically resized with viewport) or `TargetExtent::Fixed(w, h)`.
   - Fusing a stage reading half-res `HalationHalf` (`View(0.5)`) with a full-res `View(1.0)` stage maps the wrong pixel domain: `textureLoad(HalationHalf, coord, 0)` reads out-of-bounds on 3/4 of the screen instead of bilinearly sampling at normalized UV. Every resolution transition (`extent_a != extent_b`) MUST be a **hard fusion barrier**!

3. **Counterexample C — `@group(0)` Uniforms, `param` Hot-Reload, `on dirty(...)` Triggers & Binding Limits:**
   - **Caching destruction / stale reload:** If stage A is `on dirty(camera)` (expensive, cached) and stage B is `every frame` (e.g., `grain_dither` reading `frame_idx`/`time`, or `on dirty(lut_mix)`), fusing A + B either forces A to re-run every frame (destroying caching!) or skips B when `lut_mix` changes (breaking `POST /reload` / `set_param`!).
   - **Per-pass `FrameUniform` variants:** `crates/loft-runner/src/encode.rs:265-278` swaps `@group(0) @binding(0)` per pass via `b.resources.frame.variants`. Two stages with different frame templates CANNOT fuse.
   - **Determinism / Tier contagion:** Fusing a `Det` stage with a `NonDet` (`f16`) stage taints the entire fused dispatch with `NONDET_FEATURES` and breaks `VariantGroup` fallback selection.
   - **WebGPU per-stage binding ceiling:** WebGPU baseline guarantees only **8 storage buffers** and **4 storage textures** per shader stage (`wgpu::Limits`). Fusing 5 stages that each bind 2 storage buffers = 10 storage buffers → **runtime pipeline creation failure** on WebGPU/downlevel adapters!

4. **Counterexample D — Swapchain Storage-Texture Ban & Fragment-vs-Compute Mismatch:**
   - **Swapchain CANNOT be written by `@compute`!** `Bgra8UnormSrgb` swapchain surfaces do NOT support `TextureUsages::STORAGE_BINDING` (`crates/loft-runner/src/interop.rs:78-84` rejects `STORAGE_WRITE_ONLY`). If a `|>` chain outputs to `Swapchain`, synthesizing `@compute @workgroup_size(8, 8, 1)` **fails unconditionally at device prepare** — it MUST synthesize a fullscreen `@vertex` + `@fragment` pair!
   - Conversely, fragment-only ops (`Expression::Derivative` `dpdx`/`dpdy`/`fwidth`, `SampleLevel::Auto`/`Bias`, `Statement::Kill`, `BlendMode::Alpha`/`Additive` in `command.rs:256`) are **illegal in `@compute`**, while `textureStore` to `storage` textures is restricted in `@fragment` on many adapters.

5. **Counterexample E — Spec `07`'s Pointwise Proof Is Formally Unsound:**
   - **`ImageSample` is NEVER pointwise:** Bilinear/trilinear sampling reads a 2×2 (or 2×2×2 mip) neighborhood even at exact pixel-center UV.
   - **`coord`-equality is fragile/undecidable:** Look at `stdlib/post/lut.wgsl:315`:
     `let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));`
     A strict syntactic `coordinate == coord` check rejects `lut.wgsl` itself! Relaxing it lets `optics_gate_weave_uv` (`optics.wgsl:205`) slip through as "pointwise" even though it shifts UVs by `(dx, dy)` and MUST read from a materialized texture!
   - **SSBO neighbor side-channel:** A stage writing `var<storage, read_write>` at `idx = y * W + x` followed by a stage reading `buf[idx + 1]` has zero `ImageLoad`s and zero barriers, yet IS a spatial neighborhood tap!
   - **Subgroup/quad cross-lane ops:** `SubgroupGather` / `SubgroupCollectiveOperation` / `Derivative` exchange data across neighboring pixels and break if fused across divergent branches.

6. **Counterexample F — `var<private>` Globals & `read_write` Storage Textures / `ping_pong` Parity:**
   - Two `.wgsl` helpers declaring `var<private>` state that get linked into one fused pass can alias or retain dirty state across stages instead of re-initializing per pass.
   - A `read_write` storage texture or `ping_pong` target flips `parity ^= 1` **once per pass** in `crates/loft-runner/src/encode.rs:297`. Fusing two stages that touch the same `ping_pong` target skips the parity flip and causes a **data race / read-after-write corruption**!

### 3.2 The Bulletproof Design for `naga_fuse` (Zero Undecidable `coord` Proofs)
**Stop trying to reverse-engineer arbitrary texture-loading entrypoints into pointwise stages.** Instead:
1. **By-Value Stage Contract:** A fusible pointwise stage is a pure `naga::Function` of shape `fn(pixel: vec4<f32>, ctx: PixelCtx, ...) -> vec4<f32>` (or `struct` of AOVs for MRT), taking the piped pixel **by SSA value** — NOT by `textureLoad`ing the upstream target!
   - Any stage that takes a `texture_2d` directly (like `halation_blur` or `gate_weave`) is *automatically* a pass boundary (materializes its input texture). No fragile `coord`-equality proof needed!
2. **Mechanical Purity Check on Reachable Call Graph:** Verify ZERO `WorkGroup`, ZERO `Private` (mutable), ZERO `Storage { STORE | ATOMIC }`, ZERO `ImageStore`, ZERO `ControlBarrier`/`MemoryBarrier`, ZERO `Atomic`/`ImageAtomic`, ZERO `Subgroup*`, ZERO `Kill`, and ZERO `Derivative` (unless fragment-sink fusion).
3. **Hard Fusion-Barrier Predicate:** Split a `|>` chain whenever ANY of these hold between stage `i` and `i+1`:
   - Stage `i+1` is a texture/neighborhood entrypoint (not a by-value pure function),
   - `extent(i) != extent(i+1)` (`TargetExtent` inequality),
   - `trigger(i) != trigger(i+1)` or `frame_template(i) != frame_template(i+1)`,
   - `determinism(i) != determinism(i+1)` or `tier_group(i) != tier_group(i+1)`,
   - Intermediate target `i` is `ping_pong`, `persistent`, or has `out_degree > 1` (unless explicit MRT tee is generated),
   - Merged bind-group usage would exceed portable limits (`storage_buffers > 6`, `storage_textures > 4`, `sampled_textures > 12`).
4. **Stage-Aware Wrapper Synthesis:** Synthesize `@vertex + @fragment` when the chain sink is `Swapchain` (or uses `BlendMode` / `Derivative`), and `@compute @workgroup_size(8, 8, 1)` when the sink is a storage-capable `Target`.

---

## 4. Breaking `naga_ad` (Forward-Mode AD Over `naga::Module`)

Spec `07` §3D.4 claims:
> *Naga-IR Forward-Mode AD (`naga_ad`, ~220 LOC, Wave 4): Dual-number SSA pass over pure `naga::Function`s so `diff(opt::opendrt_display)` / `diff(lut::tetra_sample)` produces exact GPU Jacobians automatically (replacing hand-written `lut_jacobian.wgsl`).*

### 4.1 Why That Claim Collapses on the Very Two Functions Cited

1. **Empirical LOC Anchor:** Loft's existing source-to-source AST AD (`crates/loft-eval/src/ad.rs`) is already **465 LOC** for `.loft`'s tiny AST — and it explicitly **rejects** (`Code::E307`/`E405`) `if`, `match`, `abs`, `min`, `max`, `clamp`, `saturate`, `floor`, `fract`, `sign`, `step`, `select`, `round`, `log`, `log2`, `exp2`, `fma`, `acos`, `asin`, `atan`, `atan2`, `tan`, and all matrices (`ad.rs:106-109, 235-245`). `naga::Module` is **strictly larger** (31 `Expression` variants, 19 `Statement` variants, 71 `MathFunction` variants, 9 matrix/vector `Multiply` overloads, no phi nodes so all control-flow merges go through `LocalVariable` pointers!).
2. **`optics_opendrt` (`stdlib/post/optics.wgsl:29-51`) & `lut3d_sample_tetra` (`stdlib/post/lut.wgsl:183-222`) are NOT `C1`!**
   - `optics_opendrt` uses `max(lin, 0.0)`, `max(r, max(g, b))`, `if m <= 0.0 { return vec3f(0.0); }`, `clamp`, `pow` with **both varying base and varying exponent**, `mix`, `smoothstep`.
   - `lut3d_sample_tetra` uses `clamp`, **`floor`**, **`vec3u(floor(pos))`** (float→uint cast indexing into `Lut3dNodes` via **`unpack2x16float`**!), and **6 nested `if/else if`** branches selecting a tetrahedron!
   - Under Loft's soundness rule (`PHILOSOPHY.md` §6 Rule 5: *"Never weaken soundness"* + `ad.rs:235`), differentiating `lut3d_sample_tetra` is **piecewise-linear (`C0`, Clarke subgradient)** — NOT a smooth `C1` derivative! Conflating `diff` (proved `C1`) with pathwise subgradient silently breaks Loft's `Verdict` / `Truth` contract.
3. **`lut_jacobian.wgsl` (`stdlib/post/lut_jacobian.wgsl:1-51`) CANNOT be replaced by a single JVP:**
   - `lut_jacobian.wgsl` computes the **3×3 Jacobian norm `||J_D(L)||`** (`vec3 -> vec3` has a 3×3 Jacobian; forward-mode JVP computes ONE directional derivative `J·v`, requiring **3 JVP evaluations** along basis vectors `e_x, e_y, e_z` or 3-column `mat3x3f` duals), **PLUS** `lut_jac_glare_bleed_floor` (`lut_jacobian.wgsl:25-29`), which is a **non-local mip-pyramid bloom bleed floor** that does NOT exist inside `optics_opendrt` at all!

### 4.2 Five Real Naga-IR Mechanics Traps in `naga_ad`
1. **No Phi Nodes → Shadow `LocalVariable`s & Partial Pointer Chains:** Every WGSL `var` and every `if`/`switch`/`loop` merge in Naga uses `LocalVariable` + `Store` + `Load` (`naga-30.0.1/src/ir/mod.rs:2019-2023`). `naga_ad` MUST allocate a shadow tangent `LocalVariable` for every active `LocalVariable`, mirror `Access`/`AccessIndex` pointer chains on both `Load` and `Store` (e.g., `v.x = expr` → `v__t.x = expr__t`), and zero-initialize inactive fields.
2. **Loops (`Loop { body, continuing, break_if }`) & Branches (`If` / `Switch`):** Pathwise forward-mode AD through loops (`eval_glut`'s `for (var i = 0u; i < count; i++)`) is sound ONLY when loop termination (`break_if`) does not depend smoothly on the differentiated input (otherwise implicit differentiation is required, and forward-mode returns silently wrong answers).
3. **`Select` Evaluation & `0 * Inf = NaN` Singularity Leak:**
   - Naga's `Expression::Select { condition, accept, reject }` has **reversed order** vs WGSL `select(reject, accept, cond)`.
   - Both `accept` and `reject` are evaluated before selection! In `select(0.0, sqrt(x), x > 0.0)`, the derivative of `sqrt(x)` at `x = 0` is `0.5 / sqrt(0.0) = +Inf`; multiplying by `dx = 0.0` produces `NaN` in IEEE-754 unless guarded (`let safe = select(1.0, x, x > 0.0)` or guarded `d_sqrt = select(0.0, dx / (2.0 * r), r > 0.0)`).
4. **`textureLoad` / `textureSample` / `unpack2x16float` / `bitcast`:**
   - `ImageLoad` (integer coord) and `Storage` buffer loads indexed by integer have zero tangent (`ZeroValue(ty)`).
   - `ImageSample` with an active UV coordinate **cannot** be differentiated accurately without manual 4-tap bilinear/bicubic weights or finite diffs → **MUST REJECT**.
   - `As { convert: None }` (`bitcast`) and `Pack*`/`Unpack*` with active operands **MUST REJECT** (zero tangent ONLY when operand is inactive, as in `lut3d_load`).
5. **`f16` Overflow:** Chain-rule denominators (`1 / (den * den)`, `pow(x, -0.58)`, `m * m` on HDR sun radiance `m > 256`) overflow `f16` (`max = 65504`) to `Inf`/`NaN`. **Reject `f16` in `naga_ad` v1** (or widen all tangents to `f32`).
6. **`Statement::Emit` Rebuild:** Interleaving primal and tangent expressions invalidates existing `Statement::Emit(Range<Expression>)` ranges — `naga_ad` MUST construct the new `Function` through `FnBuilder` so `flush_emit()` emits fresh, valid contiguous ranges.

### 4.3 Sound Pure Subset & Honest Cost
- **Split into two explicitly named contracts (preserving `PHILOSOPHY.md` §3 Truth):**
  - `diff(f, x)`: Strict `C1` only (rejects `If`/`Switch`/`Select`/`Min`/`Max`/`Clamp`/`Abs`/`Saturate`/`Floor` on active values).
  - `subdiff(f, x)` / `jacobian_norm(f, x)`: Explicitly labeled **piecewise-smooth Clarke pathwise subgradient** (permits `If`/`Switch`/`Select`/`Min`/`Max`/`Clamp`/`Abs`/`Saturate` on active values, and `Floor`/int-cast/`ImageLoad`/inactive `Storage` load as piecewise-constant selectors; still rejects active `ImageSample`, active `bitcast`, `f16`, atomics, barriers, subgroups, ray queries, `ptr` arguments).
- **Honest LOC:** **`~550–750 LOC`** under `wildcard_enum_match_arm = "deny"` (31 `Expression`, 19 `Statement`, 71 `MathFunction`, 18 `BinaryOperator`, shadow `LocalVariable`s, JVP call-graph cloning, 3-column Jacobian wrapper). Also note the **`PHILOSOPHY.md` §6 Rule 4** tension: maintaining both `loft-eval/src/ad.rs` (465 LOC) and `naga_ad` (~650 LOC) means 1,100+ LOC across two AD engines — defer `naga_ad` until `crates/` is solidly `<10.5k LOC`!

---

## 5. Concrete Patch List for `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`

Apply these **7 exact patches** to `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md` before writing a single line of Rust:

1. **Patch §3A & §3B (Fix Bind-Group ABI Crash):** Replace every mention of `"@group(1) @binding(N) for hdr, out, lut_buf, params"` with `BindAccess::group()` assignment (`group 1 = ReadStorage`, `group 2 = ReadWriteStorage`, `group 3 = Handle` textures/samplers/TLAS; `group 0` unified singleton). Explicitly specify the rule for non-Group-0 `var<uniform>` in `use wgsl` (either promote to `ReadStorage` iff no `ptr<uniform>` helper escapes, or add `BindAccess::Uniform` to `loft-ir/src/schema.rs` + `loft-runner`).
2. **Patch §3B (Delegate DCE to `naga::compact::compact` + Mandate Full Arena Merge Algorithm):** Specify the exact `naga 30.0.1` merge checklist: (a) deterministic `BTreeMap`/`IndexMap` traversal (for `PipelineCache` + BLAKE3 stability), (b) tandem `types`/`global_expressions` merge, (c) `special_types` + `diagnostic_filters` + `EntryPoint` override handles, (d) duplicate `Override.id` rejection, (e) Group-0 global unification vs `var<private>`/`var<workgroup>` isolation, (f) validate then call **`naga::compact::compact(&mut module, KeepUnused::No)`** instead of hand-rolling per-entrypoint DCE.
3. **Patch §3B & §3D (Clarify `ShaderSource::Naga` vs `.loftb` / WebGPU / Hot-Reload):** Document that `loft-runner/src/encode.rs:235` ALREADY sends `ShaderSource::Naga` on native. Specify: (a) in-process compiler → `Runner::load_with_modules` + new `hot_swap_naga_module` skips WGSL text round-trip; (b) `.loftb` disk files and `BrowserWebGpu` ALWAYS serialize portable WGSL via `naga::back::wgsl::write_string` (do NOT disk-serialize raw `naga::Module`!); (c) cache lightweight `naga_reflect` summaries in memory by `(PathBuf, blake3_hash)` instead of enabling unstable `naga/serialize`.
4. **Patch §3A (Add the 3-Tier `naga_reflect` Type & ABI Contract):** Pin canonical `naga::Type` handles (preserving exact `@align`/`@size`/member offsets and struct names — never re-layout through `TypeCache::bound_record` or rename to `loft_type_*`), restrict `table(..., row:)` to host-shareable structs (no `bool`, `atomic`, or dynamic tail), treat buffers/textures/samplers/TLAS as opaque Tier-2 ports (explicitly rejecting `binding_array` until `interop.rs:224` supports it), skip Tier-3 internal WGSL helpers (`vec2u`/`vec3u`/`mat3x3f`/`f16`/`ptr`) at import with targeted `E701` on direct `.loft` calls, and propagate `naga::valid::Capabilities` → `GpuFeatures` + `E504` `Det` taint.
5. **Patch §3C (Replace Unsound Pointwise Proof with By-Value Stage Contract + 6 Fusion Barriers):** Require fusible `|>` stages to be pure by-value `fn(pixel: vec4<f32>, ctx: PixelCtx, ...) -> vec4<f32>` (or AOV struct) functions — eliminating the undecidable `coord`-equality proof and preserving alpha/MRT. Add hard fusion barriers for: texture-taking neighborhood stages, mismatched `TargetExtent`, mismatched `PassTrigger`/`on dirty`/frame-template, mismatched `Determinism`/`VariantGroup`, `ping_pong`/`persistent`/fan-out `> 1` targets, and portable bind-group limits (`> 6` SSBOs or `> 4` storage textures). Mandate `@vertex + @fragment` synthesis when the sink is `Swapchain` (or uses `BlendMode`/`Derivative`).
6. **Patch §3D.4 & §5 Wave 4 (Fix `naga_ad` Soundness Contract & Gate on Core LOC):** Distinguish strict `C1` `diff` from piecewise-smooth Clarke pathwise `subdiff` / `jacobian_norm` (3-column JVP), ban `f16` / active `ImageSample` / active `bitcast`, require `FnBuilder` rebuild + shadow `LocalVariable`s + singularity-safe `Select` derivatives, and note that `lut_jacobian.wgsl`'s non-local `glare_bleed_floor` stays explicit in `stdlib/post/`. Gate Wave 4 `naga_ad` behind core LOC actually being `≤ 10,500 LOC`.
7. **Patch §3, §4, & §5 (Honest LOC Budgets):** Update the IR core estimates from `~810 LOC` to realistic `wildcard_enum_match_arm = "deny"` numbers:
   - `naga_reflect`: `~150 → ~280–350 LOC`
   - `naga_link`: `~260 → ~480–650 LOC`
   - `naga_fuse`: `~180 → ~380–480 LOC`
   - `loft test --gpu`: `~80 → ~150–200 LOC`
   - `naga_ad`: `~220 → ~550–750 LOC` *(defer to Wave 4b / optional until core `< 10.5k LOC`)*
   - Revise Wave 2 `+LOC` (`+450 → +800–1,000`), Wave 3 `+LOC` (`+720 → +920–1,020`), Wave 4 `+LOC` (`+300 → +700–950`, or `+180` if `naga_ad` is deferred) so the monotonic LOC gates in §6 are achievable without cutting corners on soundness.
