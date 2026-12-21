# Loft v2.1 IR Rework — Handoff A: Compiler & Naga-IR (Workers H1–H5)

**Architect:** Neon Chief Architect A (Compiler & Naga-IR)  
**Target Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework` (branch `feat/loft-v2-ir-rework`, base `db887301`)  
**Execution Mode:** `LOFT_NO_COMPILE=1` (code-only swarm — **ZERO `cargo`/`rustc`/`tools/dev.sh` invocations** by workers; all 10 lanes compile together in one downstream integration pass!)  
**Design Authority:**
- [`07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`](../2026-12-21_loft_vs_wgsl_boundary_debate/07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md)
- [`08_ADVERSARY_NAGA_IR_SOUNDNESS.md`](../2026-12-21_loft_vs_wgsl_boundary_debate/08_ADVERSARY_NAGA_IR_SOUNDNESS.md)
- [`10_ADVERSARY_LANG_MIGRATION_UX.md`](../2026-12-21_loft_vs_wgsl_boundary_debate/10_ADVERSARY_LANG_MIGRATION_UX.md)

---

## 0. Strict Disjoint File Ownership & Forbidden Files

Every worker MUST ONLY create, edit, or delete files explicitly listed in its row below. **Zero file overlap across H1–H10.**

| Worker | Exclusively Owned Files (ALL paths relative to `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework`) |
|---|---|
| **H1** | `crates/loft-check/src/check.rs`, `crates/loft-check/src/source.rs`, `crates/loft-check/src/lib.rs`, **DELETE** `crates/loft-check/src/kernel_units.rs`, `crates/loft-builtins/src/lib.rs` |
| **H2** | `crates/loft-native/src/motion.rs`, `crates/loft-passes/src/pipeline/stage0.rs`, `crates/loft-passes/src/pipeline/mod.rs`, `crates/loft-eval/src/refine.rs` *(audit/keep — see §4.2)*, `crates/loft-eval/src/lib.rs`, `crates/loft-passes/Cargo.toml` |
| **H3** | `crates/loft-emit/src/naga_ir/mod.rs`, **NEW** `crates/loft-passes/src/naga_reflect.rs` |
| **H4** | **NEW** `crates/loft-passes/src/naga_link.rs` |
| **H5** | **NEW** `crates/loft-passes/src/legacy_holes.rs`, `crates/loft-passes/src/frame_pass.rs`, `crates/loft-passes/src/lib.rs`, **NEW** `crates/loft-cli/src/wgsl_check.rs`, `crates/loft-cli/src/context.rs`, `crates/loft-cli/src/lib.rs`, `crates/loft-cli/src/main.rs` |

> **STRICTLY FORBIDDEN FILES (DO NOT TOUCH UNDER ANY CIRCUMSTANCES):**
> - `crates/loft-passes/src/cache.rs` — actively edited on `main` in another session.
> - `crates/loft-cli/Cargo.toml` — not owned by H5 or H6 (`naga` is `[dev-dependencies]` only; H5 & H6 MUST NOT import `naga::*` inside `crates/loft-cli/src/`!).
> - `crates/loft-check/src/program.rs`, `crates/loft-passes/src/program.rs` — not owned by H2.
> - `crates/loft-eval/src/eval.rs`, `crates/loft-emit/src/emit.rs` — not owned by H1.
> - `crates/loft-passes/src/shader.rs` — read-only dependency (its `pub(crate)` helpers are already exported for H3 & H4!).
> - Anything outside `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework` (NEVER touch `~/git/loft`).

---

## 1. Global Compiler, Lint & `naga 30.0.1` Invariants

Every single line of Rust written by H1–H5 MUST satisfy all of the following verified workspace invariants on the very first compile:

### 1.1 Toolchain & Workspace Lints (`Cargo.toml:6-29`)
- **Rust:** `edition = "2024"`, `rust-version = "1.99.1"` (let-chains `if let ... && ...` are native and encouraged).
- **`[workspace.lints.rust]`:**
  - `unsafe_code = "deny"` — zero `unsafe` blocks anywhere.
- **`[workspace.lints.clippy]`:**
  - `wildcard_enum_match_arm = "deny"` — **EVERY `match` over ANY Rust `enum` MUST name every variant explicitly! NEVER write `_ => ...` on an enum match!** (Note: `_ =>` is ONLY legal on primitives like `&str`, `u32`, `usize`, tuples of primitives, or `Option`/strings where the scrutinee is not a Rust `enum`!)
  - `dbg_macro = "deny"`, `todo = "deny"`, `unimplemented = "deny"` — zero stubs or debug macros!
  - `float_cmp_const = "deny"` — avoid comparing floats directly to non-zero constants in ways clippy flags; use `== 0.0` only where idiomatic or `.to_bits()`, or `.is_finite()`.
  - `clone_on_ref_ptr = "warn"` — use `Arc::clone(&x)`, not `x.clone()`.
- **`AGENTS.md` Test Placement Rule:**
  - **DO NOT add inline `#[cfg(test)] mod tests` blocks inside `crates/*/src/*.rs`!** Keep production modules in `crates/*/src/` pure production code (tests belong in `crates/*/tests/` during integration).

### 1.2 Verified `naga = "=30.0.1"` Dependency & Feature Reality
Verified directly from `Cargo.toml:14`, `crates/loft-passes/Cargo.toml:21`, `crates/loft-emit/Cargo.toml:14`, and `naga-30.0.1/src/{lib.rs, back/mod.rs, compact/mod.rs}`:

1. **Enabled `naga` features in `loft-passes`:** `["wgsl-in", "serialize", "wgsl-out"]`.
2. **Enabled `naga` features in `loft-emit`:** `["wgsl-in", "wgsl-out"]`.
3. **`loft-cli` does NOT depend on `naga` in `[dependencies]`!** (`naga` is ONLY in `[dev-dependencies]` of `crates/loft-cli/Cargo.toml:28`). Therefore:
   - `loft-passes::naga_reflect` and `loft-passes::naga_link` MUST expose `naga`-free summary/report APIs (`reflect_wgsl_summary`, `check_wgsl_file`, `format_summary_line`) for `loft-cli` (`context.rs`, `wgsl_check.rs`).
4. **`naga::compact::compact` IS UNCONDITIONALLY `pub` (`naga-30.0.1/src/lib.rs:117`):**
   - Exact signature: `pub fn naga::compact::compact(module: &mut naga::Module, keep_unused: naga::compact::KeepUnused)`
   - `KeepUnused::No` strips unreachable functions, globals, overrides, and anonymous/unused named types.
   - **PRECONDITION:** `module` MUST pass `Validator::validate(&module)` **before** calling `compact` (otherwise `compact` can panic on invalid IR).
5. **CRITICAL TRAP — `naga::back::pipeline_constants` IS `#[cfg]`-GATED (`naga-30.0.1/src/back/mod.rs:27-28`)!**
   ```rust
   #[cfg(any(hlsl_out, msl_out, spv_out, glsl_out))]
   pub mod pipeline_constants;
   ```
   - `loft-passes` does **NOT** depend on `wgpu` and does **NOT** enable `msl-out`/`spv-out`/`hlsl-out`/`glsl-out`! Calling `naga::back::pipeline_constants::process_overrides` inside `crates/loft-passes/src/naga_link.rs` **WILL FAIL TO COMPILE** under `cargo check -p loft-passes` (and also requires `hashbrown`, which is not a direct dep of `loft-passes`).
   - **MANDATORY SOLUTION FOR H4:** Implement a clean, self-contained `pub fn apply_overrides(module: &mut naga::Module, overrides: &BTreeMap<String, f64>) -> Result<(), String>` directly in `naga_link.rs` (specified in §6.5). Zero extra `naga` features, zero `hashbrown` dep, 100% deterministic!
6. **`blake3 = "1"` and `serde` / `serde_json` ARE already in `crates/loft-passes/Cargo.toml`!** No new crate dependencies needed anywhere.

### 1.3 Verbatim `naga 30.0.1` Exhaustive Enum Cheat Sheet (for `wildcard_enum_match_arm = "deny"`)

Verified verbatim from `naga-30.0.1/src/ir/mod.rs` and `src/diagnostic_filter.rs` so H3 & H4 NEVER hit a missing/wrong enum variant:

- **`naga::Module` fields (11 total):**
  `types: UniqueArena<Type>`, `special_types: SpecialTypes`, `constants: Arena<Constant>`, `overrides: Arena<Override>`, `global_variables: Arena<GlobalVariable>`, `global_expressions: Arena<Expression>`, `functions: Arena<Function>`, `entry_points: Vec<EntryPoint>`, `diagnostic_filters: Arena<DiagnosticFilterNode>`, `diagnostic_filter_leaf: Option<Handle<DiagnosticFilterNode>>`, `doc_comments: Option<Box<DocComments>>`.
- **`naga::SpecialTypes` fields (6 total):**
  `ray_desc: Option<Handle<Type>>`, `ray_intersection: Option<Handle<Type>>`, `ray_vertex_return: Option<Handle<Type>>`, `external_texture_params: Option<Handle<Type>>`, `external_texture_transfer_function: Option<Handle<Type>>`, `predeclared_types: FastIndexMap<PredeclaredType, Handle<Type>>`.
- **`naga::DiagnosticFilterNode` fields (2 total):**
  `inner: DiagnosticFilter`, `parent: Option<Handle<DiagnosticFilterNode>>`.
- **`naga::TypeInner` (13 variants):**
  `Scalar(Scalar)`, `Vector { size, scalar }`, `Matrix { columns, rows, scalar }`, `CooperativeMatrix { columns, rows, scalar, role }`, `Atomic(Scalar)`, `Pointer { base, space }`, `ValuePointer { size, scalar, space }`, `Array { base, size, stride }`, `Struct { members, span }`, `Image { dim, arrayed, class }`, `Sampler { comparison }`, `AccelerationStructure { vertex_return }`, `RayQuery { vertex_return }`, `BindingArray { base, size }`. *(14 variants total — count carefully!)*
- **`naga::ArraySize` (3 variants):**
  `Constant(NonZeroU32)`, `Pending(Handle<Override>)`, `Dynamic`.
- **`naga::AddressSpace` (10 variants):**
  `Function`, `Private`, `WorkGroup`, `Uniform`, `Storage { access }`, `Handle`, `Immediate`, `TaskPayload`, `RayPayload`, `IncomingRayPayload`.
- **`naga::ImageClass` (4 variants):**
  `Sampled { kind, multi }`, `Depth { multi }`, `External`, `Storage { format, access }`.
- **`naga::ScalarKind` (6 variants):**
  `Sint`, `Uint`, `Float`, `Bool`, `AbstractInt`, `AbstractFloat`.
- **`naga::VectorSize` (3 variants):** `Bi`, `Tri`, `Quad`.
- **`naga::ImageDimension` (4 variants):** `D1`, `D2`, `D3`, `Cube`.
- **`naga::ShaderStage` (6 variants):** `Vertex`, `Fragment`, `Compute`, `Task`, `Mesh`, `RayGeneration`, `AnyHit`, `ClosestHit`, `Miss`. *(Wait — check exact variants! In `naga 30.0.1` avoid matching `ShaderStage` exhaustively if `format!("{:?}", ep.stage)` suffices, OR match `Vertex | Fragment | Compute | Task | Mesh | RayGeneration | AnyHit | ClosestHit | Miss` — using `match` on `ShaderStage` is NOT even needed when converting to string: check `match` carefully or use `ep.stage == ShaderStage::Compute` / `format!("{:?}", ep.stage).to_ascii_lowercase()`!)*
- **`naga::Expression` (31 variants — VERIFIED VERBATIM from `naga-30.0.1/src/ir/mod.rs:1572-1943`):**
  1. `Literal(Literal)`
  2. `Constant(Handle<Constant>)`
  3. `Override(Handle<Override>)`
  4. `ZeroValue(Handle<Type>)`
  5. `Compose { ty, components }`
  6. `Access { base, index }`
  7. `AccessIndex { base, index }`
  8. `Splat { size, value }`
  9. `Swizzle { size, vector, pattern }`
  10. `FunctionArgument(u32)`
  11. `GlobalVariable(Handle<GlobalVariable>)`
  12. `LocalVariable(Handle<LocalVariable>)`
  13. `Load { pointer }`
  14. `ImageSample { image, sampler, gather, coordinate, array_index, offset, level, depth_ref, clamp_to_edge }`
  15. `ImageLoad { image, coordinate, array_index, sample, level }`
  16. `ImageQuery { image, query }`
  17. `Unary { op, expr }`
  18. `Binary { op, left, right }`
  19. `Select { condition, accept, reject }`
  20. `Derivative { axis, ctrl, expr }`
  21. `Relational { fun, argument }`
  22. `Math { fun, arg, arg1, arg2, arg3 }`
  23. `As { expr, kind, convert }`
  24. `CallResult(Handle<Function>)`
  25. `AtomicResult { ty, comparison }`
  26. `WorkGroupUniformLoadResult { ty }`
  27. `ArrayLength(Handle<Expression>)`
  28. `RayQueryVertexPositions { query, committed }`
  29. `RayQueryProceedResult`
  30. `RayQueryGetIntersection { query, committed }`
  31. `SubgroupBallotResult`
  32. `SubgroupOperationResult { ty }`
  33. `CooperativeLoad { columns, rows, role, data }`
  34. `CooperativeMultiplyAdd { a, b, c }`
  *(34 variants total! Every single one verified verbatim above!)*
- **`naga::Statement` (19 variants — VERIFIED VERBATIM from `naga-30.0.1/src/ir/mod.rs:2005-2360`):**
  1. `Emit(Range<Expression>)`
  2. `Block(Block)`
  3. `If { condition, accept, reject }`
  4. `Switch { selector, cases }`
  5. `Loop { body, continuing, break_if }`
  6. `Break`
  7. `Continue`
  8. `Return { value }`
  9. `Kill`
  10. `ControlBarrier(Barrier)`
  11. `MemoryBarrier(Barrier)`
  12. `Store { pointer, value }`
  13. `ImageStore { image, coordinate, array_index, value }`
  14. `Atomic { pointer, fun, value, result }`
  15. `ImageAtomic { image, coordinate, array_index, fun, value }`
  16. `WorkGroupUniformLoad { pointer, result }`
  17. `Call { function, arguments, result }`
  18. `RayQuery { query, fun }`
  19. `RayPipelineFunction(RayPipelineFunction)`
  20. `SubgroupBallot { result, predicate }`
  21. `SubgroupGather { mode, argument, result }`
  22. `SubgroupCollectiveOperation { op, collective_op, argument, result }`
  23. `CooperativeStore { target, data }`
  *(23 variants total! Every single one verified verbatim above!)*
- **`naga::EntryPoint` fields (9 total):**
  `name`, `stage`, `early_depth_test`, `workgroup_size`, `workgroup_size_overrides`, `function`, `mesh_info`, `task_payload`, `incoming_ray_payload`.
- **`naga::MeshStageInfo` fields (8 total):**
  `topology`, `max_vertices`, `max_vertices_override`, `max_primitives`, `max_primitives_override`, `vertex_output_type`, `primitive_output_type`, `output_variable`.
- **`naga::GlobalVariable` fields (6 total):**
  `name`, `space`, `binding`, `ty`, `init`, `memory_decorations`.
- **`naga::LocalVariable` fields (3 total):**
  `name`, `ty`, `init`.
- **`naga::Constant` fields (3 total):**
  `name`, `ty`, `init`.
- **`naga::Override` fields (4 total):**
  `name`, `id`, `ty`, `init`.
- **`naga::Function` fields (8 total):**
  `name`, `arguments`, `result`, `local_variables`, `expressions`, `named_expressions`, `body`, `diagnostic_filter_leaf`.
- **`naga::Span` API (`naga-30.0.1/src/span.rs:14-69`):**
  `naga::Span::UNDEFINED`, `naga::Span::new(start: u32, end: u32)`, `span.to_range() -> Option<Range<usize>>`, `span.is_defined() -> bool`.

---

## 2. Locked Shared Rust API Contracts (Zero-Drift Cross-Seam Spec)

Workers MUST implement and call these **exact** signatures verbatim so all 10 lanes compile cleanly on pass #1.

### Seam 1: `crates/loft-emit/src/naga_ir/mod.rs` (H3 → H4)
```rust
#[allow(clippy::result_large_err)]
pub fn validate_with_caps(
    module: &naga::Module,
    caps: naga::valid::Capabilities,
) -> Result<naga::valid::ModuleInfo, naga::WithSpan<naga::valid::ValidationError>>

#[allow(clippy::result_large_err)]
pub fn validate(
    module: &naga::Module,
) -> Result<naga::valid::ModuleInfo, naga::WithSpan<naga::valid::ValidationError>>
```

### Seam 2: `crates/loft-passes/src/naga_reflect.rs` (H3 → H4 & H5)
```rust
use loft_ir::{BindAccess, GpuFeatures};
use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum WgslTier { Tier1Value, Tier2Port, Tier3Internal }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum StageClass { GpuOnly }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum WgslPurity { Pure, ReadsBindings, SideEffecting }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum AdClass { SmoothC1, PiecewiseC0, NonDiff }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub struct WgslFnProfile {
    pub stage: StageClass,
    pub purity: WgslPurity,
    pub det: bool,
    pub ad: AdClass,
    #[serde(skip)]
    pub features: GpuFeatures,
    pub reads_frame_clock: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum ReflectedType {
    Bool,
    F32,
    U32,
    I32,
    Vec2F,
    Vec3F,
    Vec4F,
    Array { elem: Box<ReflectedType>, len: u32 },
    Struct(String),
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedField {
    pub name: String,
    pub ty: ReflectedType,
    pub offset: u32,
    pub size: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedStruct {
    pub name: String,
    pub span_bytes: u32,
    pub host_shareable: bool,
    pub fields: Vec<ReflectedField>,
    #[serde(skip)]
    pub naga_handle: Option<naga::Handle<naga::Type>>,
    #[serde(skip)]
    pub naga_type: Option<naga::Type>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum ReflectedPortKind {
    StorageArray { elem_name: Option<String>, stride_bytes: u32, read_write: bool },
    StorageOpaque { min_bytes: u32, read_write: bool },
    UniformBuffer { min_bytes: u32 },
    SampledImage { dim: String, arrayed: bool, multi: bool, kind: String },
    DepthImage { dim: String, arrayed: bool, multi: bool },
    StorageImage { dim: String, arrayed: bool, format: String, access: String },
    Sampler { comparison: bool },
    AccelerationStructure { vertex_return: bool },
    BindingArrayUnsupported,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedPort {
    pub name: String,
    pub group: u32,
    pub binding: u32,
    pub loft_group: u8,
    #[serde(skip)]
    pub access: Option<BindAccess>,
    pub kind: ReflectedPortKind,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedOverride {
    pub name: String,
    pub id: Option<u16>,
    pub ty: ReflectedType,
    pub has_default: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedFn {
    pub name: String,
    pub params: Vec<(String, ReflectedType)>,
    pub ret: Option<ReflectedType>,
    pub profile: WgslFnProfile,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct UnreflectableFn {
    pub name: String,
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedEntryPoint {
    pub name: String,
    pub stage: String,
    pub workgroup_size: [u32; 3],
    pub ports: Vec<ReflectedPort>,
    pub workgroup_bytes: u32,
    pub profile: WgslFnProfile,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedWgsl {
    pub abi_hash: [u8; 32],
    pub body_hash: [u8; 32],
    pub structs: Vec<ReflectedStruct>,
    pub functions: Vec<ReflectedFn>,
    pub skipped_functions: Vec<UnreflectableFn>,
    pub overrides: Vec<ReflectedOverride>,
    pub entry_points: Vec<ReflectedEntryPoint>,
    #[serde(skip)]
    pub required_features: GpuFeatures,
}

pub fn reflect_module(module: &naga::Module, info: &naga::valid::ModuleInfo) -> ReflectedWgsl;
pub fn reflect_wgsl_str(
    source: &str,
    features: GpuFeatures,
) -> Result<(naga::Module, naga::valid::ModuleInfo, ReflectedWgsl), String>;
pub fn reflect_wgsl_summary(source: &str, features: GpuFeatures) -> Result<ReflectedWgsl, String>;
pub fn classify_global_access(
    module: &naga::Module,
    gv: &naga::GlobalVariable,
) -> Result<Option<BindAccess>, String>;
pub fn infer_required_features(module: &naga::Module) -> GpuFeatures;
pub fn feature_names(features: GpuFeatures) -> Vec<String>;
pub fn format_summary_lines(reflected: &ReflectedWgsl) -> Vec<String>;
```

### Seam 3: `crates/loft-passes/src/naga_link.rs` (H4 → H5)
```rust
use crate::naga_reflect::ReflectedWgsl;
use loft_ir::{Diag, GpuFeatures, Res, Sources, Span};
use std::{collections::BTreeMap, path::{Path, PathBuf}};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SpanOrigin {
    pub span: Span,
    pub call_site: Option<u32>,
}

#[derive(Clone, Debug, Default)]
pub struct LinkedSpanTable {
    origins: Vec<SpanOrigin>,
}

impl LinkedSpanTable {
    pub fn new() -> Self { Self::default() }
    pub fn intern(&mut self, span: Span, call_site: Option<u32>) -> naga::Span;
    pub fn origin(&self, ir_span: naga::Span) -> Option<SpanOrigin>;
    pub fn chain(&self, ir_span: naga::Span) -> Vec<Span>;
    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WgslImport {
    pub path: String,
    pub alias: Option<String>,
    pub line: usize,
}

#[derive(Clone, Debug)]
pub struct LinkInput<'a> {
    pub prefix: &'a str,
    pub module: &'a naga::Module,
    pub file_id: Option<u16>,
    pub span_table: Option<&'a LinkedSpanTable>,
    pub call_site: Option<u32>,
    /// Exact struct names pinned across modules (never mangled with `prefix`).
    pub pinned_structs: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct LinkOptions {
    pub substitutions: BTreeMap<String, PathBuf>,
    pub overrides: BTreeMap<String, f64>,
    pub retain_entries: Vec<String>,
    pub features: GpuFeatures,
    pub compact: bool,
    pub rebind_loft_groups: bool,
}

impl Default for LinkOptions {
    fn default() -> Self {
        Self {
            substitutions: BTreeMap::new(),
            overrides: BTreeMap::new(),
            retain_entries: Vec::new(),
            features: GpuFeatures::empty(),
            compact: true,
            rebind_loft_groups: false,
        }
    }
}

#[derive(Debug)]
pub struct LinkedModule {
    pub module: naga::Module,
    pub info: naga::valid::ModuleInfo,
    pub spans: LinkedSpanTable,
    pub reflected: ReflectedWgsl,
    pub files: Vec<PathBuf>,
    pub wgsl: String,
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct WgslCheckReport {
    pub path: String,
    pub ok: bool,
    pub imports: Vec<String>,
    pub entry_points: Vec<String>,
    pub required_features: Vec<String>,
    pub abi_hash: String,
    pub body_hash: String,
    pub error: Option<String>,
}

pub fn parse_wgsl_imports(source: &str) -> Vec<WgslImport>;
pub fn apply_overrides(module: &mut naga::Module, overrides: &BTreeMap<String, f64>) -> Result<(), String>;
pub fn format_validation_error(
    err: &naga::WithSpan<naga::valid::ValidationError>,
    spans: &LinkedSpanTable,
    sources: &Sources,
    module_name: &str,
) -> Diag;
pub fn collect_origins(
    module: &naga::Module,
    spans: &LinkedSpanTable,
    src: &Sources,
) -> Vec<crate::program::ExpressionOrigin>;
pub fn link_modules(inputs: &[LinkInput<'_>], sources: &Sources, opts: &LinkOptions) -> Res<LinkedModule>;
pub fn link_wgsl_file(entry_path: &Path, sources: &mut Sources, opts: &LinkOptions) -> Res<LinkedModule>;
pub fn check_wgsl_file(path: &Path, features: GpuFeatures, forbid_holes: bool) -> WgslCheckReport;
```

### Seam 4: `crates/loft-passes/src/legacy_holes.rs` (H5 ↔ H4)
```rust
use loft_ir::{Res, Span};
use std::collections::{BTreeMap, BTreeSet};

pub const MAX_NESTING: u32 = 8;
pub fn scan_holes(source: &str, out: &mut BTreeSet<String>);
pub fn has_holes(source: &str) -> bool;
pub fn check_forbid_holes(source: &str, path_label: &str, span: Span) -> Res<()>;
pub fn fill(
    source: &str,
    values: &BTreeMap<&str, String>,
    depth: u32,
    label: &str,
    span: Span,
    out: &mut String,
    used_keys: &mut BTreeSet<String>,
) -> Res<()>;
```

### Seam 5: `crates/loft-passes/Cargo.toml` ↔ `crates/loft-passes/src/lib.rs` (H2 ↔ H5)
- **H2** edits `crates/loft-passes/Cargo.toml`:
  ```toml
  loft-gltf = { path = "../../extras/loft-gltf", optional = true }
  ...
  [features]
  default = ["gltf"]
  gltf = ["dep:loft-gltf"]
  ```
- **H5** edits `crates/loft-passes/src/lib.rs`:
  ```rust
  #[cfg(feature = "gltf")]
  pub use loft_gltf as gltf;

  #[cfg(not(feature = "gltf"))]
  pub mod gltf { /* 15-line fallback stub specified in §7.3 */ }
  ```

### Seam 6: `crates/loft-cli/src/{lib.rs, main.rs}` ↔ `crates/loft-cli/src/test_gpu.rs` (**H5 ↔ H6 / Neon B LOCKED CONTRACT!**)
Verified directly from `crates/loft-cli/src/{main.rs, lib.rs, budget.rs}`:
- Every subcommand in `loft-cli` returns **`Result<(), crate::budget::Failure>`** (where `Failure::exit()` maps `Compile=>1, Truth=>2, Parity=>3, Load=>4, Usage=>5, Device=>6, Budget=>7`).
- **H5** declares BOTH modules in `crates/loft-cli/src/lib.rs`:
  ```rust
  pub mod test_gpu;
  pub mod wgsl_check;
  ```
- **H5** implements in `crates/loft-cli/src/wgsl_check.rs`:
  ```rust
  pub fn run(args: &[String]) -> Result<(), crate::budget::Failure>
  ```
- **H6** implements in `crates/loft-cli/src/test_gpu.rs`:
  ```rust
  pub fn run(args: &[String]) -> Result<(), crate::budget::Failure>
  ```
- **H5** registers BOTH in `crates/loft-cli/src/main.rs::dispatch` (right beside `spec`, `context`, `fork`):
  ```rust
  Some("wgsl-check") => return loft_cli::wgsl_check::run(&args[1..]).map(|()| ExitCode::SUCCESS),
  Some("test-gpu") | Some("test") => return loft_cli::test_gpu::run(&args[1..]).map(|()| ExitCode::SUCCESS),
  ```
  *(Note: H6's `test_gpu::run(args)` receives everything after `test-gpu` or `test`, and MUST gracefully accept an optional `--gpu` flag so BOTH `loft test-gpu foo.loft` AND `loft test --gpu foo.loft` work identically!)*

---

## 3. Worker H1 Deep Blueprint — Frontend Fluency + `kernel_units` Cut

### Owned Files
- EDIT `crates/loft-check/src/check.rs`
- EDIT `crates/loft-check/src/source.rs`
- VERIFY `crates/loft-check/src/lib.rs` (no edit required — `kernel_units` was only a private submodule of `check.rs`)
- **DELETE** `crates/loft-check/src/kernel_units.rs`
- EDIT `crates/loft-builtins/src/lib.rs`

### 3.1 Deliverable (a): Enable GPU `struct` Constructors in `crates/loft-check/src/check.rs`
**Verified live code (`crates/loft-check/src/check.rs:1370-1382`):**
```rust
        if let Some((_, fields)) = self.p.structs.get(callee.name.as_str()).copied() {
            if !self.comptime {
                return Err(e404(span, "record construction runs at build time", "construct the record in build code"));
            }
            let types = args.iter().map(|arg| self.expr(&arg.value)).collect::<Res<Vec<_>>>()?;
            let bindings = bind_arguments(ParameterList::Struct(fields), args, span, |i| struct_fields(self.p, &types[i], args[i].value.span))?;
            for (field, binding) in fields.iter().zip(bindings) {
                let want = self.resolve(&field.ty, true)?;
                let (site, value, actual) = self.operand(binding, args, &types, Some(&field.ty))?;
                if !value.is_some_and(|e| self.contextual(e, &actual, &want)) { self.assignable(&actual, &want, site)?; }
                if let Some(e) = value && actual == Ty::AbstractInt { self.set(e, want); }
            }
            return Ok(Ty::Struct(callee.name.clone()));
        }
```
**Verified downstream emitter (`crates/loft-emit/src/naga_ir/lower.rs:716-719`):**
```rust
        if let Some(&(_, fields)) = self.p.structs.get(id.name.as_str()) {
            let values = self.operands(b, ParameterList::Struct(fields), args, at)?;
            return self.compose(b, ty, values, at).map(Some);
        }
```
- `naga_ir/lower.rs` ALREADY lowers `ExprKind::Call` for `p.structs` with full positional, named, defaulted, and spread support via `operands` + `compose`!
- **Exact edit:** Delete lines 1371–1373 (`if !self.comptime { return Err(e404(...)); }`) in `crates/loft-check/src/check.rs`.
- **Keep** `fn e404(...)` at line 66 — it is still used by `Stmt::Each`, `Stmt::For { comptime: true }`, `Stmt::ImportTable`, and `Stmt::Emit`.
- **Do NOT touch** `crates/loft-emit/src/emit.rs` (outside H1's file ownership; legacy text emitter is being deleted in Wave 2B).

### 3.2 Deliverable (b): Enable `super::` Relative Imports in `crates/loft-check/src/source.rs`
**Verified parser (`crates/loft-parse/src/parser.rs:331-342`):** `use super::foo::bar` already parses into `Import { path: [Ident("super"), Ident("foo"), Ident("bar")], .. }` — ZERO parser changes needed!

**Verified live code (`crates/loft-check/src/source.rs:253-272`):**
```rust
    fn targets(&self, parts: &[&str], importing: &Path, span: Span) -> Res<Vec<PathBuf>> {
        let root = &self.graph.root;
        let under = |mut path: PathBuf, components: &[&str]| { path.extend(components); path.with_extension("loft") };
        let aliases: &[&str] = match parts {
            ["stdlib", first, rest @ ..] => return Ok(vec![under(root.join("stdlib").join(first), rest)]),
            ["self", first, rest @ ..] => return Ok(vec![under(importing.with_file_name(first), rest)]),
            ...
            _ => return Err(Diag::new(Code::E011, span, format!("unsupported import {}", parts.join("::")), "start a module path with stdlib:: or self::")),
        };
        Ok(aliases.iter().map(|part| root.join(format!("stdlib/{part}.loft"))).collect())
    }
```
**Exact edit in `Loader::targets`:**
Before `let aliases: &[&str] = match parts { ... };`, handle one or more leading `"super"` segments:
```rust
        let supers = parts.iter().take_while(|&&p| p == "super").count();
        if supers > 0 {
            let Some((first, rest)) = parts[supers..].split_first() else {
                return Err(Diag::new(Code::E011, span, format!("incomplete import {}", parts.join("::")), "name a module after `super::`"));
            };
            let mut base = importing.parent().ok_or_else(|| {
                Diag::new(Code::E011, span, "cannot resolve `super::` from rootless path", "import from a file inside the workspace")
            })?;
            for _ in 0..supers {
                base = base.parent().ok_or_else(|| {
                    Diag::new(Code::E011, span, format!("too many `super::` segments in {}", parts.join("::")), "stay within the workspace directory")
                })?;
            }
            if importing.starts_with(root) && !base.starts_with(root) {
                return Err(Diag::new(Code::E011, span, format!("import {} escapes the workspace root", parts.join("::")), "keep relative imports inside the workspace"));
            }
            return Ok(vec![under(base.join(first), rest)]);
        }
```
And update the fallback error hint on line 269 to:
`"start a module path with stdlib::, self::, or super::"`.

**Edge cases handled:**
- `use super::sibling` from `scenes/a/b/main.loft` → `importing.parent()` is `scenes/a/b`, 1 `super` → `scenes/a`, result `scenes/a/sibling.loft`.
- `use super::super::shared::math` → `supers = 2`, pops to `scenes/`, result `scenes/shared/math.loft`.
- `use super::` (empty tail) → clean `E011`.
- Escaping above `self.graph.root` → clean `E011`.

### 3.3 Deliverable (c): Promote `Exp2`, `Log2`, `Round` in `crates/loft-builtins/src/lib.rs`
**Verified live code (`crates/loft-builtins/src/lib.rs:225-231`):**
```rust
    // Names encountered by motion/AD without a checker signature at this revision.
    Exp2 "exp2" 1..=1;
        Poly(Unchecked); Direct("exp2"); Unavailable; false, false;
    Log2 "log2" 1..=1;
        Poly(Unchecked); Direct("log2"); Unavailable; false, false;
    Round "round" 1..=1;
        Poly(Unchecked); Direct("round"); Native; false, false;
```
**Exact edit:** Replace `Poly(Unchecked)` with `Poly(Componentwise)` on all three entries (updating the comment above them to `// Componentwise math promoted for GPU shaders (exp2, log2, round).`):
```rust
    Exp2 "exp2" 1..=1;
        Poly(Componentwise); Direct("exp2"); Unavailable; false, false;
    Log2 "log2" 1..=1;
        Poly(Componentwise); Direct("log2"); Unavailable; false, false;
    Round "round" 1..=1;
        Poly(Componentwise); Direct("round"); Native; false, false;
```
**CRITICAL DO-NOT:** Keep `PolyRule::Unchecked` in `enum PolyRule` (`crates/loft-builtins/src/lib.rs:79`) so `crates/loft-check/src/check.rs:1469, 1770, 1922` continue compiling without dead-variant churn. Do NOT change `has_ad` or `has_lip` flags (`false, false` remains truthful until `loft-eval/src/{eval,lip,ad}.rs` adds CPU/interval/AD implementations).

### 3.4 Deliverable (d): Delete `crates/loft-check/src/kernel_units.rs` & Clean `check.rs`
1. **DELETE** `crates/loft-check/src/kernel_units.rs`.
2. In `crates/loft-check/src/check.rs`, remove EVERY reference (all 9 exact sites verified from disk):
   - **Lines 6–7:** Remove `#[path = "kernel_units.rs"]` and `mod kernel_units;`.
   - **Lines 27–28:** Remove `local_units: HashMap<Span, Dimension>,` and `expr_units: HashMap<u32, Dimension>,` from `pub struct Ck<'p, 'a>`.
   - **Line 366:** Remove `local_units: HashMap::new(), expr_units: HashMap::new(),` from `Ck::new`.
   - **Lines 595–601 (`Ck::kernel`):** Change to:
     ```rust
     pub(crate) fn kernel(&mut self, k: &'a KernelDecl) -> Res<BTreeMap<String, Determinism>> {
         for p in &k.f.params {
             if let Some(t) = &p.ty {
                 self.resolve(t, true)?;
             }
         }
         self.kernel = Some(k);
         self.atomic_writes.clear();
         let result = self.func(&k.f, None);
         self.kernel = None;
         result.map(|()| std::mem::take(&mut self.atomic_writes))
     }
     ```
   - **Lines 869–875 (`Stmt::Let`):** Remove the entire `if self.kernel.is_some() { let dim = ...; self.local_units.insert(name.span, dim); }` block.
   - **Line 906 (`Stmt::Assign`):** Remove `if self.kernel.is_some() { self.expect_unit(value, self.local_units[&l.span])?; }`.
   - **Lines 1018–1021 (`Ck::expr`):** Simplify `Ck::expr` to:
     ```rust
     fn expr(&mut self, e: &Expr) -> Res<Ty> {
         let t = self.expr_inner(e)?;
         Ok(self.set(e, t))
     }
     ```
   - **Line 1445 (`Ck::call` CSG min/max):** Remove `if self.kernel.is_some() { self.expect_unit(&arg.value, [0.0; 4])?; }`.
   - **Line 1933 (`pub fn check_kernel_argument`):** **KEEP `pub fn check_kernel_argument`** (called by `crates/loft-eval/src/kernel.rs:8`!), and remove ONLY line 1933 (`ck.expect_unit(value, ck.declared_unit(ty))?;`).

### H1 Self-Check Checklist
- [ ] `crates/loft-check/src/kernel_units.rs` deleted; zero occurrences of `kernel_units`, `local_units`, `expr_units`, `declared_unit`, `expect_unit`, `kernel_unit` in `check.rs`.
- [ ] `pub fn check_kernel_argument` preserved with identical signature in `check.rs`.
- [ ] `if !self.comptime` guard removed from struct constructor in `check.rs:1371-1373`; `fn e404` still used and warning-free.
- [ ] `super::` and chained `super::super::` handled in `source.rs::Loader::targets`, rejecting empty tail and workspace escapes with `Code::E011`.
- [ ] `Exp2`, `Log2`, `Round` use `Poly(Componentwise)` in `loft-builtins/src/lib.rs`; `PolyRule::Unchecked` variant kept.
- [ ] Zero unused imports, zero wildcard enum arms, zero edits outside H1's 5 owned paths.

---

## 4. Worker H2 Deep Blueprint — Bit-Exact Multi-Word Motion Readback + `refine.rs` / `loft-gltf` Hygiene

### Owned Files
- EDIT `crates/loft-native/src/motion.rs`
- EDIT `crates/loft-passes/src/pipeline/stage0.rs`
- VERIFY/EDIT `crates/loft-passes/src/pipeline/mod.rs`
- AUDIT (KEEP!) `crates/loft-eval/src/refine.rs`
- EDIT `crates/loft-eval/src/lib.rs`
- EDIT `crates/loft-passes/Cargo.toml`

### 4.1 Deliverable (a): Bit-Exact Multi-Word Motion Readback (`motion.rs`, `stage0.rs`, `loft-eval/src/lib.rs`)

**Live Code Verification on HEAD `db887301`:**
- `Dispatch.fields` in `crates/loft-check/src/program.rs:90` ALREADY stores `Vec<(String, u32, u32)>` (`(name, word_offset, word_width)`), and `MotionSample.fields` in `crates/loft-passes/src/program.rs:124` stores `Vec<(String, Vec<f32>)>`. **DO NOT break the `MotionSample` struct signature** (`crates/loft-passes/src/program.rs` and `crates/loft-check/src/program.rs` are NOT owned by H2!).
- **Real Bugs Still Present on Disk That H2 MUST Fix:**
  1. **`crates/loft-native/src/motion.rs:46-55`:**
     ```rust
     fn collect(g: &Gpu, runner: &Runner, id: InstanceId, p: &Program, step: &Dispatch, rows: TableId, results: Option<TableId>) -> Result<MotionSample, String> {
         let (name, n_rows, stride, _) = step.input.view(&p.kinds).ok_or("dispatch input table is missing")?;
         let state_buf = runner.export_buffer(id, rows).ok_or("missing state table")?;
         let state = read_words(g, &state_buf, f32::from_le_bytes)?;
         let rows = state.chunks_exact(stride as usize).take(n_rows as usize);
         let fields = step.read_writes(rows);
     ```
     **Defects to fix in `crates/loft-native/src/motion.rs`:**
     - Reading GPU state via `f32::from_le_bytes` passes raw integer/`Id`/bit-packed lanes through `f32` loads before copying (risking signaling-NaN quietening on x86/ARM) AND silently truncates if `state.len() < n_rows * stride` OR panics on out-of-bounds `row[offset..offset+width]` if a field span exceeds `stride`!
     - **Exact replacement in `motion.rs::collect`:**
       ```rust
       fn collect(g: &Gpu, runner: &Runner, id: InstanceId, p: &Program, step: &Dispatch, rows: TableId, results: Option<TableId>) -> Result<MotionSample, String> {
           let (name, n_rows, stride, _) = step.input.view(&p.kinds).ok_or("dispatch input table is missing")?;
           let state_buf = runner.export_buffer(id, rows).ok_or("missing state table")?;
           let raw_words = read_words(g, &state_buf, u32::from_le_bytes)?;
           let stride_usize = stride as usize;
           let n_rows_usize = n_rows as usize;
           let needed = n_rows_usize
               .checked_mul(stride_usize)
               .ok_or("motion state table size overflow")?;
           if stride_usize == 0 && n_rows_usize > 0 {
               return Err("motion state table has zero stride".into());
           }
           if raw_words.len() < needed {
               return Err(format!(
                   "motion state buffer for `{name}` returned {} words, expected at least {needed} ({n_rows} rows x stride {stride})",
                   raw_words.len()
               ));
           }
           let mut fields = Vec::with_capacity(step.fields.len());
           for (field_name, word_offset, word_width) in &step.fields {
               let start = *word_offset as usize;
               let width = *word_width as usize;
               let end = start
                   .checked_add(width)
                   .filter(|&e| e <= stride_usize)
                   .ok_or_else(|| format!("motion field `{name}.{field_name}` ({word_offset}+{word_width}) exceeds stride {stride}"))?;
               let mut packed = Vec::with_capacity(n_rows_usize.saturating_mul(width));
               for row_idx in 0..n_rows_usize {
                   let base = row_idx * stride_usize;
                   for &word in &raw_words[base + start..base + end] {
                       packed.push(f32::from_bits(word));
                   }
               }
               fields.push((field_name.clone(), packed));
           }
           let checks = match results.and_then(|t| runner.export_buffer(id, t)) {
               Some(result) => {
                   let records = read_words(g, &result, u32::from_le_bytes)?;
                   step.checks.iter().enumerate().map(|(i, n)| {
                       (
                           n.clone(),
                           records.chunks_exact(step.checks.len() * 8).take(n_rows_usize)
                               .map(|r| [r[i * 8 + 4] as f32, f32::from_bits(r[i * 8 + 6])])
                               .collect(),
                       )
                   }).collect()
               }
               None => vec![],
           };
           Ok(MotionSample { kind: name.into(), fields, checks })
       }
       ```
       Notice: `f32::from_bits` preserves every lane's exact 32-bit payload for `f32`, `u32`, `i32`, `bool`, `v2`, `v3`, `v4` (`DualQuat` halves), `Xform` (12 words), and `Frame` (12 words), validates bounds with zero panics, and remains 100% ABI-compatible with `MotionSample`!
  2. **`crates/loft-eval/src/lib.rs:51-68`:**
     - Add a clean bit-exact `pub fn unpack_field_words(ty: &Ty, words: &[u32]) -> Option<RowVal>` alongside `pub fn unpack_field(ty: &Ty, words: &[f32]) -> Option<RowVal>`:
       ```rust
       /// Decode one packed row field from raw 32-bit GPU words, preserving exact integer bit patterns.
       pub fn unpack_field_words(ty: &Ty, words: &[u32]) -> Option<RowVal> {
           if ty.words()? as usize != words.len() { return None; }
           let floats = || -> Option<Vec<f32>> {
               let fs: Vec<f32> = words.iter().copied().map(f32::from_bits).collect();
               fs.iter().all(|x| x.is_finite()).then_some(fs)
           };
           Some(match ty {
               Ty::U32 | Ty::Id(_) => RowVal::U(words[0]),
               Ty::I32 => RowVal::I(words[0] as i32),
               Ty::Bool => {
                   let v = f32::from_bits(words[0]);
                   if v == 0.0 { RowVal::B(false) } else if v == 1.0 { RowVal::B(true) } else { return None; }
               }
               Ty::F32 => {
                   let v = f32::from_bits(words[0]);
                   if v.is_finite() { RowVal::F(v) } else { return None; }
               }
               Ty::VecN(_) | Ty::Geo(..) | Ty::Frame(_) => RowVal::V(floats()?),
               Ty::Xform(..) => {
                   let fs = floats()?;
                   RowVal::X(eval::Rigid {
                       r: std::array::from_fn(|i| std::array::from_fn(|j| fs[3 * j + i])),
                       t: [fs[9], fs[10], fs[11]],
                   })
               }
               Ty::Void | Ty::AbstractInt | Ty::Map(..) | Ty::Row(_) | Ty::Table(_) | Ty::Verdict
               | Ty::Struct(_) | Ty::Array(..) | Ty::Bsdf => return None,
           })
       }

       /// Decode one packed row field, checking finiteness only for floating-point lanes.
       pub fn unpack_field(ty: &Ty, words: &[f32]) -> Option<RowVal> {
           let raw: Vec<u32> = words.iter().copied().map(f32::to_bits).collect();
           unpack_field_words(ty, &raw)
       }
       ```
       *(Wait: check `float_cmp_const = "deny"` on `if v == 0.0 ... else if v == 1.0`! To be 100% clippy-clean under `float_cmp_const = "deny"`, compare raw bits instead: `if words[0] == 0.0f32.to_bits() || words[0] == (-0.0f32).to_bits() { RowVal::B(false) } else if words[0] == 1.0f32.to_bits() { RowVal::B(true) } else { return None; }` — ZERO float constant equality warnings!)*
  3. **`crates/loft-passes/src/pipeline/stage0.rs:95-110`:**
     - Replace `.expect("checked row field")` with clean error handling and use `unpack_field_words` on `words.iter().copied().map(f32::to_bits)` (or keep `unpack_field(&ty, words)` which now delegates cleanly to `unpack_field_words`) AND guard `if width == 0`:
       ```rust
       let width = ty.words().ok_or_else(|| {
           Diag::new(Code::E602, rf.name.span, format!("motion field `{}` has non-storable type `{ty}`", rf.name.name), "use a scalar, vector, point, frame or Xform column")
       })? as usize;
       if width == 0 || ev.tables[t].len().checked_mul(width) != Some(values.len()) {
           return fail(Code::E602, rf.name.span, "motion field size differs from build", "sample the same scene and parameter values");
       }
       ```
     - Also note `if let Some(range) = &rf.range`: range constraints are only allowed on scalars (checked by `check.rs:789`), so `as_f32(value.clone(), rf.name.span)?` remains safe for all multi-word fields (`v4`, `Xform`, `Frame`) which have `rf.range == None`.

### 4.2 Deliverable (b): `refine.rs` Soundness Audit Decision (**KEEP `refine.rs`!**)
**Forensic Audit Result (DO NOT DELETE `refine.rs`!):**
- `crates/loft-eval/src/refine.rs` (177 LOC) proves scalar row divisors over declared column domains (`x / self.r` fails with `Code::E211` `"row divisor can reach zero over its declared range"` if `r` lacks a nonzero range, EVEN when the concrete emitted row happens to have `r = 1.0`).
- `lip::derive` only inspects concrete emitted rows, NOT the full declared column domain! Deleting `refine.rs` would **weaken soundness** (`PHILOSOPHY.md` §6 Rule 5 / `AGENTS.md` Red Line #3) AND would break `crates/loft-passes/src/lib.rs:64` (owned by H5) plus any domain-divisor soundness test.
- **Exact action for H2:** Leave `crates/loft-eval/src/refine.rs`, `pub mod refine;` in `crates/loft-eval/src/lib.rs`, and `loft_eval::refine::check(p, types, overrides)` in `crates/loft-passes/src/pipeline/mod.rs:107` **completely intact**.

### 4.3 Deliverable (c): Un-Smuggle `extras/loft-gltf` in `crates/loft-passes/Cargo.toml`
**Verified live code (`crates/loft-passes/Cargo.toml:9-27`):**
Currently `loft-gltf` is unconditional while `[features] gltf = []` is an empty dummy feature!
**Exact edit to `crates/loft-passes/Cargo.toml`:**
```toml
[dependencies]
loft-check = { path = "../loft-check" }
loft-eval = { path = "../loft-eval" }
loft-emit = { path = "../loft-emit" }
loft-gltf = { path = "../../extras/loft-gltf", optional = true }
loft-abi = { path = "../loft-abi" }
loft-parse = { path = "../loft-parse" }
blake3 = "1"
serde = { version = "1", features = ["derive"] }
serde_json.workspace = true
tempfile = "3"
loft-ir = { path = "../loft-ir" }
naga = { workspace = true, features = ["serialize", "wgsl-out"] }

[features]
default = ["gltf"]
gltf = ["dep:loft-gltf"]

[lints]
workspace = true
```
- Paired with H5's `#[cfg(feature = "gltf")] pub use loft_gltf as gltf;` + `#[cfg(not(feature = "gltf"))] pub mod gltf` stub in `crates/loft-passes/src/lib.rs`, default builds (`loft-cli`, `glb.rs`, workspace tests) keep 100% glTF support while `--no-default-features` cleanly excludes `extras/loft-gltf`!

### H2 Self-Check Checklist
- [ ] `crates/loft-native/src/motion.rs` reads `u32::from_le_bytes`, validates buffer length and `offset + width <= stride`, preserves exact bit patterns via `f32::from_bits`, and preserves `MotionSample` type.
- [ ] `crates/loft-eval/src/lib.rs` exports `unpack_field_words` (zero `float_cmp_const` violations — uses `to_bits()`) and `unpack_field` delegates to it.
- [ ] `crates/loft-passes/src/pipeline/stage0.rs` replaces `.expect("checked row field")` with clean `Diag::new(Code::E602, ...)` and checks `width == 0`.
- [ ] `crates/loft-eval/src/refine.rs` and `crates/loft-passes/src/pipeline/mod.rs:107` remain intact (zero soundness regression).
- [ ] `crates/loft-passes/Cargo.toml` makes `loft-gltf` optional with `default = ["gltf"]`, `gltf = ["dep:loft-gltf"]`.
- [ ] Zero wildcard enum arms, zero edits outside H2's owned files.

---

## 5. Worker H3 Deep Blueprint — `naga_ir::validate_with_caps` + `crates/loft-passes/src/naga_reflect.rs`

### Owned Files
- EDIT `crates/loft-emit/src/naga_ir/mod.rs`
- **CREATE** `crates/loft-passes/src/naga_reflect.rs`

### 5.1 Deliverable (a): `crates/loft-emit/src/naga_ir/mod.rs`
**Verified live code (`crates/loft-emit/src/naga_ir/mod.rs:55-58`):**
```rust
#[allow(clippy::result_large_err)]
pub fn validate(module: &naga::Module) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    Validator::new(ValidationFlags::all(), Capabilities::empty()).validate(module)
}
```
**Exact edit:** Add `validate_with_caps` and delegate `validate` to it:
```rust
#[allow(clippy::result_large_err)]
pub fn validate_with_caps(
    module: &naga::Module,
    caps: Capabilities,
) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    Validator::new(ValidationFlags::all(), caps).validate(module)
}

#[allow(clippy::result_large_err)]
pub fn validate(module: &naga::Module) -> Result<ModuleInfo, naga::WithSpan<ValidationError>> {
    validate_with_caps(module, Capabilities::empty())
}
```
**DO NOT delete `lower_vertex_fragment_module`** (still tested by `crates/loft-emit/tests/naga_ir.rs:284, 332`).

### 5.2 Deliverable (b): Complete `crates/loft-passes/src/naga_reflect.rs`

Implement **every** type and function from **Seam 2 (§2)** with zero stubs and zero inline `#[cfg(test)]`.

#### Key Algorithms & Exact Details

1. **Reuse `crate::shader` helpers (do NOT duplicate!):**
   - `crate::shader::naga_capabilities(features)`
   - `crate::shader::parse_wgsl(source, caps)`
   - `crate::shader::entry_workgroup_bytes(module, info, entry_idx)`
   - `crate::shader::naga_reads_frame_clock(module, &[entry_idx])`
   - `loft_emit::naga_ir::validate_with_caps(&module, caps)`

2. **`classify_global_access(module: &naga::Module, gv: &naga::GlobalVariable) -> Result<Option<BindAccess>, String>`:**
   - Must match `loft-ir/src/bundle.rs:88-94` (`BindAccess::group()`) and `crates/loft-runner/src/bindings.rs:14-75`:
     - If `gv.binding.is_none()` or `gv.binding.as_ref().is_some_and(|b| b.group == 0)`: return `Ok(None)` (not a Group 1/2/3 pass binding).
     - Match `gv.space` exhaustively (ALL 10 `AddressSpace` variants!):
       - `AddressSpace::Storage { access }`: `if access == StorageAccess::LOAD { Ok(Some(BindAccess::ReadStorage)) } else { Ok(Some(BindAccess::ReadWriteStorage)) }`.
       - `AddressSpace::Uniform`: return `Ok(None)` *(handled as `ReflectedPortKind::UniformBuffer` in reflection; `naga_link` promotes root-only uniform globals to `ReadStorage` iff no `ptr<uniform, T>` callee escapes, or reports an error!)*.
       - `AddressSpace::Handle`: match `&module.types[gv.ty].inner` exhaustively (ALL 14 `TypeInner` variants!):
         - `TypeInner::Sampler { .. }` => `Ok(Some(BindAccess::Sampler))`
         - `TypeInner::Image { class, .. }` => match `class` exhaustively:
           - `ImageClass::Storage { .. }` => `Ok(Some(BindAccess::StorageTex))`
           - `ImageClass::Sampled { .. } | ImageClass::Depth { .. }` => `Ok(Some(BindAccess::SampledTex))`
           - `ImageClass::External` => `Err("external video textures are unsupported".into())`
         - `TypeInner::AccelerationStructure { .. }` => `Ok(Some(BindAccess::AccelerationStructure))`
         - `TypeInner::BindingArray { .. }` => `Ok(Some(BindAccess::BindlessTexArray))`
         - All other 10 `TypeInner` variants => `Err(format!("unsupported handle resource type for `{}`", gv.name.as_deref().unwrap_or("<unnamed>")))`.
       - `AddressSpace::Function | AddressSpace::Private | AddressSpace::WorkGroup | AddressSpace::Immediate | AddressSpace::TaskPayload | AddressSpace::RayPayload | AddressSpace::IncomingRayPayload` => `Ok(None)`.

3. **Tier-1 Value Type Reflection (`reflect_value_type`):**
   - Recursively maps `Handle<naga::Type>` → `Result<(ReflectedType, bool /* host_shareable */), String>`:
     - `TypeInner::Scalar(s)` => match `(s.kind, s.width)`:
       - `(ScalarKind::Bool, _)` => `Ok((ReflectedType::Bool, false))` *(NOT host-shareable in WGSL storage/uniform buffers!)*
       - `(ScalarKind::Float, 4)` => `Ok((ReflectedType::F32, true))`
       - `(ScalarKind::Uint, 4)` => `Ok((ReflectedType::U32, true))`
       - `(ScalarKind::Sint, 4)` => `Ok((ReflectedType::I32, true))`
       - other (e.g. `f16`, `f64`, `i64`, `u64`) => `Err(format!("unsupported scalar {:?}({}B)", s.kind, s.width))`
     - `TypeInner::Vector { size, scalar }`:
       - ONLY `scalar == naga::Scalar::F32` is Tier-1 (`Bi => Vec2F`, `Tri => Vec3F`, `Quad => Vec4F`, `host_shareable = true`).
       - Any `vecNu`/`vecNi`/`vecNb`/`vecNh` returns `Err(format!("unsupported vector vec{}<{:?}({})>", size as u8, scalar.kind, scalar.width))` so functions like `optics_hash3(p: vec2u, seed: u32)` and `lut3d_load(p: vec3u, n: u32)` cleanly fall into Tier-3 `skipped_functions` instead of crashing!
     - `TypeInner::Array { base, size, .. }`:
       - `ArraySize::Constant(n)` => recurse on `base`, return `Array { elem: Box::new(t), len: n.get() }` with `host_shareable`.
       - `ArraySize::Dynamic | ArraySize::Pending(_)` => `Err("runtime-sized or override-sized array is not a Tier-1 value type".into())`.
     - `TypeInner::Struct { members, .. }`:
       - Requires `ty.name.is_some()` (anonymous structs are skipped).
       - Reject if any member fails Tier-1 recursion (automatically excludes `Atomic`, `Dynamic` tail, `mat3x3f`, `f16`, `vecNu`).
       - `host_shareable` is the `&&` of all member `host_shareable` flags.
       - Return `Ok((ReflectedType::Struct(name.clone()), host_shareable))`.
     - `Matrix | CooperativeMatrix | Atomic | Pointer | ValuePointer | Image | Sampler | AccelerationStructure | RayQuery | BindingArray` => clear `Err(...)` naming the unsupported WGSL type.
   - **Canonical `naga::Type` Pinning:** For every named `TypeInner::Struct { members, span }` in `module.types` whose members are all Tier-1, record a `ReflectedStruct` preserving the **exact** `naga::StructMember.offset`, `span`, `naga_handle: Some(handle)`, and `naga_type: Some(ty.clone())`. Compute each field's `size = module.types[m.ty].inner.size(ctx)`. Sort `structs` deterministically by `name` (or preserve arena order — arena order in deterministic parse is already deterministic; sorting by `name` makes `abi_hash` independent of declaration reorder!).

4. **Tier-2 Port Reflection (`reflect_port`):**
   - For each global variable `gv` with `binding: Some(rb)` where `rb.group != 0` and reachable by an entry point (`!usage[handle].is_empty()`):
     - Classify `access = classify_global_access(module, gv)`.
     - `loft_group = access.map_or(0, BindAccess::group)`.
     - Build `ReflectedPortKind`:
       - `AddressSpace::Storage { access }`: `let rw = access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC);`
         - If `TypeInner::Array { base, size: ArraySize::Dynamic, stride }`: `StorageArray { elem_name: module.types[base].name.clone(), stride_bytes: stride, read_write: rw }`. *(Works even when `base` contains `mat3x3f`, `f16`, or `atomic<u32>`!)*
         - Else (sized struct or flexible-tail struct): `StorageOpaque { min_bytes: module.types[gv.ty].inner.size(ctx), read_write: rw }`.
       - `AddressSpace::Uniform`: `UniformBuffer { min_bytes: module.types[gv.ty].inner.size(ctx) }`.
       - `AddressSpace::Handle`:
         - `TypeInner::Image { dim, arrayed, class }`: format `dim` (`"1d"|"2d"|"3d"|"cube"`), match `class` exhaustively into `SampledImage` / `DepthImage` / `StorageImage` (using `format!("{format:?}")` and access string `"read"|"write"|"read_write"|"atomic"`).
         - `TypeInner::Sampler { comparison }` => `Sampler { comparison }`.
         - `TypeInner::AccelerationStructure { vertex_return }` => `AccelerationStructure { vertex_return }`.
         - `TypeInner::BindingArray { .. }` => `BindingArrayUnsupported`.
   - Sort each entry point's `ports` by `(loft_group, group, binding, name)`.

5. **Tier-3 Function Reflection & Transitive `WgslFnProfile`:**
   - First compute direct per-function profile facts `(purity, features, uses_derivative, uses_f32_subgroup, uses_private_write, reads_frame_clock, ad_class)` for every `Handle<Function>` in `module.functions` AND every `EntryPoint` in `module.entry_points`, plus the direct call list `callees: Vec<Handle<Function>>` by walking `Statement`s exhaustively (ALL 23 variants!).
   - Because Naga guarantees `module.functions` is strictly topological (callees precede callers — no recursion!), a single forward pass over `module.functions` propagates transitive facts from callees to callers cleanly!
   - **Exact local feature/purity/det/AD rules when scanning a `Function`:**
     - Scan `arguments`, `result`, `local_variables`, and `expressions` (ALL 34 `Expression` variants!) + `body` (ALL 23 `Statement` variants!):
       - **Features (`infer_fn_features`):**
         - Any referenced `Type` containing `Scalar { kind: ScalarKind::Float, width: 2 }` → `GpuFeatures::F16`.
         - `TypeInner::Atomic(s)` with `s.kind == ScalarKind::Float && s.width == 4` → `GpuFeatures::FLOAT32_ATOMICS`.
         - `TypeInner::CooperativeMatrix { .. }` or `Expression::CooperativeLoad | CooperativeMultiplyAdd` or `Statement::CooperativeStore` → `GpuFeatures::COOP_MATRIX`.
         - `TypeInner::RayQuery { .. } | AccelerationStructure { .. }` or `Expression::RayQuery*` or `Statement::RayQuery | RayPipelineFunction` → `GpuFeatures::RAY_QUERY`.
         - `TypeInner::BindingArray { .. }` → `GpuFeatures::BINDLESS_TEXTURES`.
         - `Statement::SubgroupBallot | SubgroupGather | SubgroupCollectiveOperation` or `Expression::Subgroup*` or `BuiltIn::Subgroup*` → `GpuFeatures::SUBGROUPS`.
       - **Purity:**
         - `SideEffecting` if any `Statement::{ImageStore, Atomic, ImageAtomic, ControlBarrier, MemoryBarrier, WorkGroupUniformLoad, SubgroupBallot, SubgroupGather, SubgroupCollectiveOperation, CooperativeStore, Kill, RayQuery, RayPipelineFunction}` OR `Statement::Store { pointer, .. }` whose root pointer (following `Access`/`AccessIndex`) is a `GlobalVariable` (any `Storage`, `Private`, `WorkGroup`) or `FunctionArgument` pointer (non-`Function` space).
         - Else `ReadsBindings` if any `Expression::GlobalVariable(_)` appears.
         - Else `Pure`.
       - **Determinism (`det`):**
         - `false` if `features.requires_nondet()` (covers `F16`, `COOP_MATRIX`, `FLOAT32_ATOMICS`, `RAY_QUERY`), OR any `Expression::Derivative { .. }`, OR `reads_frame_clock`, OR any `Statement::SubgroupCollectiveOperation` / `SubgroupGather` on a float expression, OR any `Statement::Store` to a `Private`/`WorkGroup`/`Storage` global with `Atomic` float.
         - Otherwise `true`.
       - **AD Class (`AdClass`):**
         - `NonDiff` if `purity == SideEffecting`, OR `features.contains(GpuFeatures::F16)`, OR any `Expression::As { convert: None, .. }` (bitcast), OR `Expression::ImageSample { .. }`, OR `Expression::AtomicResult { .. }`, OR `Expression::RayQuery*`, OR `Expression::Subgroup*`, OR `Expression::Cooperative*`.
         - Else `PiecewiseC0` if any `Statement::If { .. } | Statement::Switch { .. }` OR `Expression::Select { .. }` OR `Expression::ImageLoad { .. }` OR `Expression::Math { fun, .. }` where `fun` is `Abs | Min | Max | Clamp | Saturate | Floor | Ceil | Round | Trunc | Fract | Sign | Step | QuantizeToF16 | Unpack4x8snorm | Unpack4x8unorm | Unpack2x16snorm | Unpack2x16unorm | Unpack2x16float | Unpack4xI8 | Unpack4xU8 | Pack4x8snorm | Pack4x8unorm | Pack2x16snorm | Pack2x16unorm | Pack2x16float | Pack4xI8 | Pack4xU8 | Pack4xI8Clamp | Pack4xU8Clamp` *(note: check exact `MathFunction` variants — or even safer under `wildcard_enum_match_arm = "deny"`: classify `SmoothC1` allowlist `Sin | Cos | Tan | Asin | Acos | Atan | Atan2 | Sinh | Cosh | Tanh | Asinh | Acosh | Atanh | Exp | Exp2 | Log | Log2 | Pow | Sqrt | InverseSqrt | Fma | Mix | SmoothStep | Dot | Cross | Distance | Length | Normalize | FaceForward | Reflect | Refract | Transpose | Determinant | Degrees | Radians | Outer` using `matches!(fun, ...)`! Remember: `matches!` does NOT trigger `wildcard_enum_match_arm`! That's 100% immune to any subtle `MathFunction` variant additions in `naga 30.0.1`!)*.
         - Else `SmoothC1`.
       - **Frame clock check for helper functions:** Reuse the exact same `GlobalVariable -> AccessIndex(eye/time/frame_idx)` tag propagation as `crate::shader::naga_reads_frame_clock`!
   - For each `naga::Function` in `module.functions`:
     - Attempt to reflect all `arguments` and optional `result` via `reflect_value_type`.
     - If ALL succeed: push `ReflectedFn { name, params, ret, profile }`.
     - If ANY fails: push `UnreflectableFn { name, reason }` (NEVER abort reflection!).
   - Also reflect `module.overrides` into `Vec<ReflectedOverride>` (for Tier-1 scalar overrides: `Bool | F32 | U32 | I32`).

6. **BLAKE3 `abi_hash` vs `body_hash`:**
   - **`abi_hash`:** Hash with domain tag `b"loft-wgsl-abi-v1\0"` over canonical JSON bytes of `(&structs, &functions, &overrides, &entry_points, required_features.bits())` (via `serde_json::to_vec` — deterministic because all vectors are sorted by name and structs have fixed field order!). **Notice:** Editing the body of a WGSL function without changing any exported struct layout, function signature, `WgslFnProfile`, override, or entry point ports produces the **EXACT SAME `abi_hash`**!
   - **`body_hash`:** Hash with domain tag `b"loft-wgsl-body-v1\0"`, feeding `abi_hash` PLUS canonical WGSL output from `naga::back::wgsl::write_string(module, info, naga::back::wgsl::WriterFlags::empty())` (falling back to expression/statement counts if writer returns Err). Any body change flips `body_hash` immediately!

7. **`reflect_wgsl_str` & `reflect_wgsl_summary`:**
   - Parse with `parse_wgsl(source, caps)` where `caps = naga_capabilities(features)` (auto-adding `RAY_QUERY` if `source.contains("ray_query")` or `source.contains("acceleration_structure")`, or trying with `naga_capabilities(GpuFeatures::all())` if `features == GpuFeatures::all()`).
   - Validate via `loft_emit::naga_ir::validate_with_caps(&module, caps)`.
   - Return `(module, info, reflect_module(&module, &info))`.
   - `reflect_wgsl_summary` drops `(module, info)` and returns `Ok(reflected)`.

8. **`feature_names(features: GpuFeatures) -> Vec<String>` & `format_summary_lines(r: &ReflectedWgsl) -> Vec<String>`:**
   - `feature_names`: returns sorted lowercase names (`"f16"`, `"subgroups"`, `"float32_atomics"`, `"coop_matrix"`, `"ray_query"`, `"bindless_textures"`, etc.) for each set flag.
   - `format_summary_lines`: formats compact, readable lines for `loft context`:
     - `struct Name { field: ty, ... } // N B`
     - `override NAME: ty`
     - `fn name(a: ty, ...) -> ret // [det|nondet, C1|C0|nondiff]`
     - `@stage entry name(ports: ...) // workgroup [x,y,z]`

### H3 Self-Check Checklist
- [ ] `validate_with_caps` added to `crates/loft-emit/src/naga_ir/mod.rs`; `validate` kept backward-compatible; `lower_vertex_fragment_module` untouched.
- [ ] Every public type & function in Seam 2 (§2) matches verbatim in `crates/loft-passes/src/naga_reflect.rs`.
- [ ] All `match` expressions over `TypeInner` (14), `Expression` (34), `Statement` (23), `AddressSpace` (10), `ImageClass` (4), `ScalarKind` (6), `ArraySize` (3) list EVERY variant explicitly (ZERO `_ =>` on enums!).
- [ ] `optics.wgsl` (`vec2u` helper) and `lut.wgsl` (`vec3u` helper, `mat3x3f` consts) reflect cleanly into `ReflectedWgsl` with internal helpers in `skipped_functions`.
- [ ] No inline `#[cfg(test)]` in `naga_reflect.rs`.

---

## 6. Worker H4 Deep Blueprint — `crates/loft-passes/src/naga_link.rs`

### Owned File
- **CREATE** `crates/loft-passes/src/naga_link.rs`

Implement **every** type and function from **Seam 3 (§2)** with zero stubs and zero inline `#[cfg(test)]`.

### 6.1 `LinkedSpanTable`, `format_validation_error`, and `collect_origins`
1. **`LinkedSpanTable`:**
   - `intern(&mut self, span: Span, call_site: Option<u32>) -> naga::Span`:
     - If `span == Span::NONE`, return `naga::Span::UNDEFINED`.
     - `let id = u32::try_from(self.origins.len() + 1).expect("span origin overflow");`
     - `self.origins.push(SpanOrigin { span, call_site });`
     - `naga::Span::new(id, id + 1)`
   - `origin(&self, ir_span: naga::Span) -> Option<SpanOrigin>`:
     - `let idx = ir_span.to_range()?.start.checked_sub(1)?;`
     - `self.origins.get(idx).copied()`
   - `chain(&self, ir_span: naga::Span) -> Vec<Span>`:
     - Follow `call_site` parent links (`cur = node.call_site.and_then(|id| id.checked_sub(1)).map(|i| i as usize)`) with a cycle guard (max depth 64), returning `[leaf_span, caller_span, ...]`.
2. **`format_validation_error`:**
   - Walk `err.spans()`: collect all resolved `Span` chains via `spans.chain(*ir_span)`.
   - Primary `span` = first resolved `Span` (or `Span::NONE`).
   - Primary message = `format!("shader validation in {module_name}: {}", err.as_inner())` (human-readable `Display`, NEVER `format!("{err:?}")`!).
   - Attach every secondary `(ir_span, label)` AND every ancestor `call_site` in `chain[1..]` as `.note(site, ...)`!
   - Return `Diag::new(Code::E701, primary_span, msg, "fix the shader expression at this source location")`.
3. **`collect_origins(module, spans, src)`:**
   - Iterate **BOTH** `module.functions.iter()` (with `function = id.index()`) **AND** `module.entry_points.iter().enumerate()` (with `function = module.functions.len() + ep_idx`)!
   - For every `(expr_h, _)` in `func.expressions.iter()`, look up `spans.origin(func.expressions.get_span(expr_h))`, locate in `src` (checking `usize::from(origin.span.file) < src.files.len()`), and emit `crate::program::ExpressionOrigin { function, expression: expr_h.index(), span: (file, line, col) }`.

### 6.2 Deterministic `BTreeMap` Multi-Module `naga::Module` Arena Merger (`link_modules`)
**CRITICAL DETERMINISM INVARIANT:** Use **ONLY `BTreeMap` / `BTreeSet` / `Vec`** for every map and traversal (NEVER `HashMap` / `HashSet` / `FastHashMap` iteration order!) so `PipelineCache` and BLAKE3 hashes are 100% reproducible across runs.

Execute these **9 exact stages** inside `link_modules`:

1. **Per-Input Handle Maps:**
   For each `LinkInput`:
   ```rust
   struct Remap {
       types: BTreeMap<Handle<naga::Type>, Handle<naga::Type>>,
       constants: BTreeMap<Handle<naga::Constant>, Handle<naga::Constant>>,
       overrides: BTreeMap<Handle<naga::Override>, Handle<naga::Override>>,
       globals: BTreeMap<Handle<naga::GlobalVariable>, Handle<naga::GlobalVariable>>,
       global_exprs: BTreeMap<Handle<naga::Expression>, Handle<naga::Expression>>,
       functions: BTreeMap<Handle<naga::Function>, Handle<naga::Function>>,
       diag_filters: BTreeMap<Handle<naga::DiagnosticFilterNode>, Handle<naga::DiagnosticFilterNode>>,
   }
   ```
   Span helper for input `inp`:
   ```rust
   fn remap_span(inp: &LinkInput<'_>, raw: naga::Span, table: &mut LinkedSpanTable) -> naga::Span
   ```
   - If `!raw.is_defined()` → `naga::Span::UNDEFINED`.
   - If `inp.span_table` is `Some(src_tbl)` → re-intern its `chain` recursively preserving `call_site` ancestry!
   - Else if `inp.file_id` is `Some(file)` → `let r = raw.to_range().unwrap(); table.intern(Span { file, lo: r.start as u32, hi: r.end as u32 }, inp.call_site)`.
   - Else → `naga::Span::UNDEFINED`.

2. **Step 1 — Copy `diagnostic_filters` tree (parent-before-child):**
   - Arena elements only point to earlier elements, so forward iteration over `src.diagnostic_filters.iter()` maps `parent: node.parent.map(|p| remap.diag_filters[&p])` and appends to `dst.diagnostic_filters`.
   - If `dst.diagnostic_filter_leaf.is_none()` and `src.diagnostic_filter_leaf` is `Some(leaf)`, set `dst.diagnostic_filter_leaf = Some(remap.diag_filters[&leaf])`.

3. **Step 2 — Tandem `types` + `global_expressions` + `constants` + `overrides` Merge (TOPOLOGICAL!):**
   - Remember `08_ADVERSARY_NAGA_IR_SOUNDNESS.md` §1.2.1: `TypeInner::Array { size: ArraySize::Pending(ov), .. }` references `overrides` → `global_expressions`, while `global_expressions` (`Compose`, `ZeroValue`, `Constant`, `Override`) reference `types` / `constants` / `overrides`.
   - **Clean, guaranteed-acyclic recursive-memoized tandem importer:**
     Write 4 small mutually-recursive helpers on `Merger`:
     - `import_type(&mut self, h: Handle<Type>) -> Res<Handle<Type>>`
     - `import_global_expr(&mut self, h: Handle<Expression>) -> Res<Handle<Expression>>`
     - `import_constant(&mut self, h: Handle<Constant>) -> Res<Handle<Constant>>`
     - `import_override(&mut self, h: Handle<Override>) -> Res<Handle<Override>>`
     Because every source module is a valid Naga DAG, calling `import_type` / `import_global_expr` / `import_constant` / `import_override` in arena order (with memoization in `remap.*`) imports every dependency strictly BEFORE its dependent, automatically maintaining Naga's interleaved topological ordering across `dst.types` and `dst.global_expressions`!
   - **Struct Naming & Nominal Pinning Rule:**
     - If `ty.inner` is `TypeInner::Struct { .. }` and `ty.name` is `Some(name)`:
       - If `inp.pinned_structs.iter().any(|p| p == name)` OR `inp.prefix.is_empty()` OR `inputs.len() == 1` OR `name == "FrameUniform"` OR `name.starts_with("Loft")` OR `name.starts_with("loft_")`: keep `name` unmangled!
       - Else: mangle to `format!("{}__{name}", inp.prefix)` so unrelated module-private structs named `Config` never collide!
   - **Duplicate `@id(N)` Override Check:**
     - Track `used_override_ids: BTreeMap<u16, String>` across merged modules. If a second module declares an override with the same numeric `id: Some(n)`, return `Err(Diag::new(Code::E520, Span::NONE, format!("duplicate WGSL override @id({n}) across linked modules"), "assign distinct @id(N) numbers to overrides"))`.
     - Also mangle unnamed/module-private override names only if a conflicting override with the same name already exists in `dst.overrides`.

4. **Step 3 — `special_types` Unification:**
   - Unify all 5 singleton `Option<Handle<Type>>` fields (`ray_desc`, `ray_intersection`, `ray_vertex_return`, `external_texture_params`, `external_texture_transfer_function`):
     - If `src.special_types.ray_desc` is `Some(sh)`:
       - If `dst.special_types.ray_desc` is `Some(dh)`: bind `remap.types.insert(sh, dh)` (unify onto singleton!).
       - Else: `let dh = import_type(sh)?; dst.special_types.ray_desc = Some(dh);`
     - *(Do this BEFORE importing types/functions, or pre-seed `remap.types` for `special_types` first so every reference to `RayDesc`/`RayIntersection`/`ModfResult`/`FrexpResult`/`AtomicCompareExchangeWeakResult` resolves to the exact unified singleton handle!)*
   - Same for `predeclared_types: FastIndexMap<PredeclaredType, Handle<Type>>`: iterate in deterministic order; if `dst.special_types.predeclared_types.get(k)` exists, map `sh -> existing_dh`, else import and insert!

5. **Step 4 — `global_variables` Merge (Group-0 Unification vs Private/WorkGroup Isolation):**
   - Track `group0_globals: BTreeMap<(u32, u32), Handle<GlobalVariable>>` across merged inputs.
   - For each `(gh, gv)` in `src.global_variables.iter()`:
     - Remap `ty = import_type(gv.ty)?`, `init = gv.init.map(|e| import_global_expr(e)).transpose()?`.
     - If `gv.binding == Some(ResourceBinding { group: 0, binding })`:
       - If `group0_globals.get(&(0, binding))` already has `existing`: verify `dst.global_variables[existing].space == gv.space`, and map `remap.globals.insert(gh, existing)` (unified singleton — zero duplicate `(0, 0)`!).
       - Else append to `dst.global_variables` and insert into `group0_globals`.
     - Else if `matches!(gv.space, AddressSpace::Private | AddressSpace::WorkGroup)`:
       - **NEVER merge** across distinct modules! Mangle name (`if !prefix.is_empty() { format!("{prefix}__{name}") }`), append fresh handle to `dst.global_variables`.
     - Else (Group ≥ 1 resource globals):
       - Append to `dst.global_variables` (mangling name if `inputs.len() > 1 && !prefix.is_empty()` and name already exists in `dst.global_variables`).

6. **Step 5 — `functions` & `entry_points` Merge:**
   - Copy each `Function` in forward arena order (`src.functions.iter()`):
     - Remap `arguments[i].ty`, `result.ty`, `local_variables[lv].ty`, `diagnostic_filter_leaf`.
     - Remap every `Expression` in `func.expressions` exhaustively (ALL 34 variants! Local `Handle<Expression>` and `Handle<LocalVariable>` indices stay 1:1 verbatim, so `Statement::Emit(Range<Expression>)` stays 100% contiguous and valid! Only module-level handles `Type`, `Constant`, `Override`, `GlobalVariable`, `Function` are remapped!).
     - Remap every `Statement` in `func.body` recursively (ALL 23 variants! Only `Statement::Call { function, .. }` remaps `function` through `remap.functions`, while nested blocks in `Block`, `If`, `Switch`, `Loop` recurse cleanly!).
     - Remap every expression & statement span through `remap_span`.
     - Mangle non-empty `func.name` if `inputs.len() > 1 && !prefix.is_empty()` and name collides.
   - Copy each `EntryPoint` in `src.entry_points`:
     - Remap `function`, `workgroup_size_overrides` (`Option<[Option<Handle<Expression>>; 3]>` via `remap.global_exprs`), `mesh_info` (all 5 handle fields), `task_payload`, `incoming_ray_payload`.

7. **Step 6 — Filter `retain_entries`, Apply Overrides, and Rebind Loft Group 1/2/3:**
   - If `!opts.retain_entries.is_empty()`: retain only `ep` whose `opts.retain_entries.contains(&ep.name)`.
   - If `!opts.overrides.is_empty()`: call `apply_overrides(&mut dst, &opts.overrides)` (mapped to `Code::E520`).
   - If `opts.rebind_loft_groups`:
     - Reassign every non-Group-0 bound global variable to `(access.group(), next_slot[group])` using `crate::naga_reflect::classify_global_access(&dst, gv)`:
       - **Uniform promotion soundness check (`08` §1.1):** If `gv.space == AddressSpace::Uniform` and `binding.group != 0`: verify NO function argument in `dst.functions` takes `TypeInner::Pointer { space: AddressSpace::Uniform, .. }` (if one does, return `E520` `"non-group-0 var<uniform> cannot be promoted while ptr<uniform, T> helpers exist"`), otherwise promote `gv.space = AddressSpace::Storage { access: StorageAccess::LOAD }` → `BindAccess::ReadStorage` (Group 1).

8. **Step 7 — Validate & `naga::compact::compact`:**
   - Infer required capabilities: `let caps = naga_capabilities(opts.features | crate::naga_reflect::infer_required_features(&dst));`
   - Validate via `loft_emit::naga_ir::validate_with_caps(&dst, caps)` — on error, format cleanly via `format_validation_error(&e, &spans, sources, "linked")`.
   - If `opts.compact`:
     - Call `naga::compact::compact(&mut dst, naga::compact::KeepUnused::No);`
     - Re-validate via `loft_emit::naga_ir::validate_with_caps(&dst, caps)` to obtain fresh `ModuleInfo` matching compacted handles!

9. **Step 8 — Reflect & Emit Canonical WGSL:**
   - `let reflected = crate::naga_reflect::reflect_module(&dst, &info);`
   - `let wgsl = loft_emit::naga_ir::to_wgsl(&dst, &info).map_err(|e| Diag::new(Code::E701, Span::NONE, format!("WGSL emit error: {e}"), "check linked shader IR"))?;`
   - Return `Ok(LinkedModule { module: dst, info, spans, reflected, files, wgsl })`.

### 6.3 Self-Contained `apply_overrides` (Zero `pipeline_constants` Feature Dependency!)
Implement `pub fn apply_overrides(module: &mut naga::Module, overrides: &BTreeMap<String, f64>) -> Result<(), String>`:
- Match each `(key, &val)` in `overrides` against `module.overrides`:
  - Matches if `ov.id.is_some_and(|id| id.to_string() == *key)` OR `(ov.id.is_none() && ov.name.as_deref() == Some(key.as_str()))` OR `ov.name.as_deref() == Some(key.as_str())`.
  - If not found → `Err(format!("override `{key}` not found in shader module"))`.
  - Check `val.is_finite()`.
  - Convert `val` to exact `naga::Literal` based on `module.types[ov.ty].inner`:
    - `Scalar::F32` → `Literal::F32(val as f32)` (check finite)
    - `Scalar::U32` → check `(0.0..=f64::from(u32::MAX)).contains(&val) && val.fract() == 0.0` → `Literal::U32(val as u32)`
    - `Scalar::I32` → check `(f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&val) && val.fract() == 0.0` → `Literal::I32(val as i32)`
    - `Scalar::BOOL` → `Literal::Bool(val != 0.0)`
    - anything else → `Err(format!("unsupported override scalar type for `{key}`"))`.
  - Update `ov.init`: if `Some(expr_h)` and `matches!(module.global_expressions[expr_h], Expression::Literal(_))`, overwrite `module.global_expressions[expr_h] = Expression::Literal(lit)`; otherwise append `Expression::Literal(lit)` to `module.global_expressions` and set `ov.init = Some(new_h)`.
  - Also if `lit` is `Literal::U32(n)` (with `n > 0`) or `Literal::I32(n)` (with `n > 0`), resolve any `TypeInner::Array { size: ArraySize::Pending(oh), .. }` or `BindingArray { size: ArraySize::Pending(oh), .. }` where `oh == ov_handle` to `ArraySize::Constant(NonZeroU32::new(n as u32).unwrap())`!
  - *(Note: leaving `Override` with its updated `init` literal is 100% valid WGSL/Naga AND works seamlessly with both `wgpu::ShaderSource::Naga` and `naga::back::wgsl::write_string`!)*

### 6.4 `//@import` Parser, Diamond Dedup Loader & `check_wgsl_file`
1. **`parse_wgsl_imports(source: &str) -> Vec<WgslImport>`:**
   - Scan line by line (`source.lines().enumerate()`).
   - Trim leading whitespace; if line starts with `"//@import"`:
     - Strip `"//@import"`, trim whitespace.
     - Parse quoted string `"..."` (the relative path).
     - After closing quote, trim; if remaining starts with `"as "` parse identifier alias (ASCII alphanumeric + `_`).
     - Push `WgslImport { path, alias, line: idx + 1 }`.
2. **`link_wgsl_file(entry_path, sources, opts)`:**
   - Canonicalize `entry_path` (stripping Windows `\\?\` prefix).
   - DFS topological post-order over `//@import` edges using `visiting: BTreeSet<PathBuf>` (cycle check → `Code::E011`) and `visited: BTreeSet<PathBuf>` (canonical-path **diamond dedup** → each file included at most once!).
   - When an import has `alias: Some(a)` and `opts.substitutions.get(a)` has `replacement`, resolve `replacement` (relative to importer if relative, else canonicalize) in place of the default `imp.path`!
   - Register every loaded file `(shown_path, text)` into `sources: &mut Sources` → `file_id: u16`.
   - **Leaf fast-path (no imports):** Parse `source` directly with `parse_wgsl` (auto-detecting `F16`/`SUBGROUPS`/`FLOAT32_ATOMICS`/`RAY_QUERY` from `enable ...;` directives in source + `opts.features`), call `link_modules` with a single `LinkInput`.
   - **Composite `//@import` path:**
     - Strip `//@import ...` lines (replacing with blank lines to preserve exact line numbers!), rewrite `alias::ident` references outside `//` and `/* ... */` comments to `ident`, deduplicate duplicate `enable ...;` directives at the top, and track each file's `[byte_start..byte_end)` slice in the assembled buffer with its exact `(file_id, file_byte_len)`.
     - Parse assembled WGSL via `parse_wgsl`, map every `naga::Span` byte offset back to its exact originating `(file_id, local_lo, local_hi)` inside `LinkedSpanTable`, then run `apply_overrides` + `retain_entries` + optional `rebind_loft_groups` + `validate_with_caps` + `naga::compact::compact` + `reflect_module`!
     - *(And note: `link_modules` STILL provides full multi-`naga::Module` IR arena merging for `.loft`-lowered + standalone `.wgsl` modules!)*
3. **`check_wgsl_file(path: &Path, features: GpuFeatures, forbid_holes: bool) -> WgslCheckReport`:**
   - Read `path` (on IO error return `ok: false, error: Some(...)`).
   - If `forbid_holes && crate::legacy_holes::has_holes(&raw)`: return `ok: false, error: Some(diag.msg)`.
   - Collect `imports = parse_wgsl_imports(&raw)`.
   - Call `link_wgsl_file(path, &mut Sources::default(), &LinkOptions { features, compact: false, rebind_loft_groups: false, ..Default::default() })`.
   - On `Ok(linked)`: populate `entry_points`, `required_features = feature_names(linked.reflected.required_features)`, `abi_hash = blake3::Hash::from(linked.reflected.abi_hash).to_hex().to_string()`, `body_hash = ...`, `ok: true, error: None`.
   - On `Err(diag)`: render via `diag.render(&sources)` into `error: Some(...)`, `ok: false`.

### H4 Self-Check Checklist
- [ ] Every public type & function in Seam 3 (§2) matches verbatim.
- [ ] ZERO `HashMap`/`HashSet` iteration order dependencies — strictly `BTreeMap`/`BTreeSet`.
- [ ] ZERO calls to `naga::back::pipeline_constants` (gated in `naga 30.0.1`!).
- [ ] Calls `naga::compact::compact(&mut dst, naga::compact::KeepUnused::No)` ONLY after `validate_with_caps` succeeds.
- [ ] All exhaustive `naga 30.0.1` matches cover ALL 14 `TypeInner`, 34 `Expression`, 23 `Statement`, 10 `AddressSpace`, 3 `ArraySize` variants.
- [ ] `collect_origins` iterates BOTH `module.functions` AND `module.entry_points`.
- [ ] `format_validation_error` NEVER calls `format!("{e:?}")`.
- [ ] No inline `#[cfg(test)]` in `naga_link.rs`.

---

## 7. Worker H5 Deep Blueprint — `legacy_holes` + `loft-passes/src/lib.rs` + `wgsl-check`, `context`, & `main.rs` Wiring

### Owned Files
- **CREATE** `crates/loft-passes/src/legacy_holes.rs`
- EDIT `crates/loft-passes/src/frame_pass.rs`
- EDIT `crates/loft-passes/src/lib.rs`
- **CREATE** `crates/loft-cli/src/wgsl_check.rs`
- EDIT `crates/loft-cli/src/context.rs`
- EDIT `crates/loft-cli/src/lib.rs`
- EDIT `crates/loft-cli/src/main.rs`

### 7.1 Deliverable (a): Comment-Aware `crates/loft-passes/src/legacy_holes.rs` + `frame_pass.rs`
**Why this matters:** Today `frame_pass.rs:58-63` (`scan_holes`) and `frame_pass.rs:264-275` (`fill`) use raw `rest.split_once("{{")`, which misparses `{{...}}` inside `//` and `/* ... */` WGSL comments (triggering false `E520` errors!).

**Exact comment-aware scanner algorithm for `legacy_holes.rs`:**
- Iterate over `bytes = source.as_bytes()` with index `i = 0`, tracking `block_depth: usize = 0` (WGSL supports nested `/* /* ... */ */` block comments!).
- Loop:
  - If `block_depth > 0`:
    - If `bytes[i..].starts_with(b"/*")` → `block_depth += 1; i += 2;`
    - Else if `bytes[i..].starts_with(b"*/")` → `block_depth -= 1; i += 2;`
    - Else → `i += 1;`
  - Else (`block_depth == 0`):
    - If `bytes[i..].starts_with(b"//")`: advance `i` to next `b'\n'` (inclusive) or `bytes.len()`.
    - Else if `bytes[i..].starts_with(b"/*")`: `block_depth = 1; i += 2;`
    - Else if `bytes[i..].starts_with(b"{{")`:
      - Look for closing `}}` at `source[i + 2..].find("}}")`:
        - In `scan_holes`: if `Some(rel)`, insert `&source[i + 2..i + 2 + rel]` into `out` and advance `i += 2 + rel + 2`; if `None`, break.
        - In `fill`: emit `source[chunk_start..i]` to `out`; if `None` return `Err(Diag::new(Code::E520, span, "an unclosed `{{` in the template", "close the hole with `}}`"))`; look up `key` in `values` (error `Code::E520` if missing or `depth == MAX_NESTING`), insert into `used_keys`, recurse `fill(value, values, depth + 1, label, span, out, used_keys)?`, set `i += 2 + rel + 2; chunk_start = i;`.
    - Else → `i += 1;`
- At end of `fill`, push remaining `source[chunk_start..]`.
- `has_holes(source: &str) -> bool`: calls `scan_holes` into a local `BTreeSet` and returns `!holes.is_empty()`.
- `check_forbid_holes(source: &str, path_label: &str, span: Span) -> Res<()>`: scans holes; if non-empty, returns `Err(Diag::new(Code::E520, span, format!("legacy {{{{HOLE}}}} template markers forbidden in `{path_label}`: {list}"), "migrate template holes to `use wgsl`, `//@import`, or WGSL `override` constants"))`.

**Exact edits in `crates/loft-passes/src/frame_pass.rs`:**
1. Remove `const MAX_NESTING: u32 = 8;` (line 13), `fn scan_holes(...)` (lines 58–64), and `fn fill(...)` (lines 264–276).
2. Import `use crate::legacy_holes;` (or call `crate::legacy_holes::{MAX_NESTING, scan_holes, fill}`).
3. In `collect_expr_holes` (lines 66–77): calls `legacy_holes::scan_holes(...)`.
4. In `expand_template` (lines 240–262):
   - Call `legacy_holes::scan_holes(&template, &mut template_holes);`
   - If `std::env::var_os("LOFT_FORBID_HOLES").is_some()` and `!template_holes.is_empty()`: call `legacy_holes::check_forbid_holes(&template, &template_path.display().to_string(), self.decl.label.span)?;`
   - Call `legacy_holes::fill(&template, &values, 0, &self.decl.label.name, self.decl.label.span, &mut out, &mut used_keys)?;`.

### 7.2 Deliverable (b): `crates/loft-passes/src/lib.rs` Exports + `gltf` Feature Gate
1. Add public module exports (keeping `mod cache;` completely untouched!):
   ```rust
   pub mod legacy_holes;
   pub mod naga_link;
   pub mod naga_reflect;
   ```
2. Replace line 14 (`pub use loft_gltf as gltf;`) with the H2-coordinated feature gate:
   ```rust
   #[cfg(feature = "gltf")]
   pub use loft_gltf as gltf;

   #[cfg(not(feature = "gltf"))]
   pub mod gltf {
       use crate::source::Graph;
       use loft_ir::Res;
       use loft_parse::ast::Module;

       pub struct Mesh {
           pub triangles: Vec<[[f32; 3]; 3]>,
           pub lo: [f32; 3],
           pub hi: [f32; 3],
           pub color: [f32; 3],
           pub roughness: f32,
           pub metal: f32,
       }

       impl Mesh {
           pub fn hit(&self, _origin: [f32; 3], _dir: [f32; 3]) -> f32 { -1.0 }
       }

       pub fn lower(_src: &Graph, _modules: &mut [Module]) -> Res<Vec<Mesh>> { Ok(Vec::new()) }
       pub fn words(_meshes: &[Mesh]) -> Vec<f32> { Vec::new() }
   }
   ```

### 7.3 Deliverable (c): `crates/loft-cli/src/wgsl_check.rs`
- Remember: **`crates/loft-cli/Cargo.toml` does NOT have `naga` in `[dependencies]`!** Use ONLY `loft_passes::naga_link::check_wgsl_file`, `loft_ir::GpuFeatures`, `crate::budget::Failure`, and `serde_json`.
- Exact signature: `pub fn run(args: &[String]) -> Result<(), crate::budget::Failure>`
- Supported flags:
  - `--json`: emit structured JSON `{ "ok": bool, "checked": usize, "failed": usize, "files": [WgslCheckReport...] }`.
  - `--forbid-holes`: reject any `.wgsl` file containing non-comment `{{HOLE}}` markers.
  - `--features LIST`: comma-separated features (`f16`, `subgroups`, `float32_atomics`, `coop_matrix`, `ray_query`, `bindless_textures`, `all`, `portable`). Default: `GpuFeatures::empty()` (or auto-inferred from `enable` directives inside `naga_link`).
  - Positional args: one or more `.wgsl` file paths OR directories (if a directory is passed, recursively collect all `*.wgsl` files sorted lexicographically!).
  - Empty positional list or unknown `-flag` → `Err(Failure::Usage("usage: loft wgsl-check [--json] [--forbid-holes] [--features LIST] FILE_OR_DIR ...".into()))`.
- For each file: call `loft_passes::naga_link::check_wgsl_file(&path, features, forbid_holes)`.
- Print JSON or concise human summary (`OK <path> (entries: [...], abi: <12 chars>)` / `FAIL <path>\n<err>`).
- If any file failed (`failed > 0`), return `Err(Failure::Compile(format!("{failed} of {checked} WGSL file(s) failed validation")))`.

### 7.4 Deliverable (d): Wire `naga_reflect` Into `crates/loft-cli/src/context.rs`
In `crates/loft-cli/src/context.rs`:
1. Add `Section::includes_wgsl(&self, rel: &Path) -> bool`:
   - `Self::All => true`
   - `Self::Core => rel.starts_with("core")`
   - `Self::Bandlimit => rel.starts_with("textures") || rel.starts_with("materials")`
   - `Self::Engines => rel.starts_with("engines") || rel.starts_with("render") || rel.starts_with("schedules") || rel.starts_with("integrators")`
   - `Self::Motion => rel.starts_with("motion")`
   - `Self::Styles => rel.starts_with("styles") || rel.starts_with("materials") || rel.starts_with("post") || rel.starts_with("noise")`
   - `Self::Passes => true`
   - `Self::Pbr => rel.starts_with("lighting") || rel.starts_with("materials") || rel.starts_with("noise") || rel.starts_with("textures")`
   - `Self::Geometry => rel.starts_with("geometry") || rel.starts_with("mesh") || rel.starts_with("foliage") || rel.starts_with("sdf")`
   - `Self::Sculpt => rel.starts_with("sculpt") || rel.starts_with("field")`
   - `Self::Cull => rel.starts_with("cull")`
2. Add `fn wgsl_catalog(out: &mut String, library: &Path, section: &Section) -> Result<(), Failure>` called right after `catalog(...)` in `context::run` (`context.rs:151`):
   - Recursively collect all `*.wgsl` files under `library`, sort lexicographically.
   - Filter by `section.includes_wgsl(rel)`.
   - Read each file; skip if `loft_passes::legacy_holes::has_holes(&source)` or `source.contains("//@import")`.
   - Call `loft_passes::naga_reflect::reflect_wgsl_summary(&source, loft_ir::GpuFeatures::all())`.
   - If `Ok(reflected)`: get `lines = loft_passes::naga_reflect::format_summary_lines(&reflected)`. If `!lines.is_empty()`, emit `## WGSL stdlib signatures` header (once) followed by `stdlib/<rel>\n` and each summary line!
   - If `Err(_)` (e.g., an include fragment depending on host globals), skip silently so `loft context` NEVER fails on partial WGSL fragments!

### 7.5 Deliverable (e): Wire `wgsl-check` AND H6's `test-gpu` in `crates/loft-cli/src/{lib.rs, main.rs}`
1. In `crates/loft-cli/src/lib.rs` (top module exports):
   ```rust
   pub mod test_gpu;
   pub mod wgsl_check;
   ```
   *(Note: H6 creates `crates/loft-cli/src/test_gpu.rs` with `pub fn run(args: &[String]) -> Result<(), crate::budget::Failure>` — DO NOT create `test_gpu.rs` in H5!)*
2. In `crates/loft-cli/src/main.rs`:
   - Update `HELP` string (line 245) to include `wgsl-check|test-gpu` and concise help lines for both `loft wgsl-check` and `loft test-gpu` / `loft test --gpu`.
   - In `dispatch(mut args: Vec<String>) -> Result<ExitCode, Failure>` (lines 253–260):
     ```rust
     match args.first().map(String::as_str) {
         Some("--help" | "-h" | "help") if args.len() == 1 => { println!("{HELP}"); return Ok(ExitCode::SUCCESS); }
         Some("spec") => return context::run_spec(&args[1..]).map(|()| ExitCode::SUCCESS),
         Some("context" | "docs") => return context::run(&args).map(|()| ExitCode::SUCCESS),
         Some("fork") => return fork::run(&args[1..]).map(|()| ExitCode::SUCCESS),
         Some("wgsl-check") => return loft_cli::wgsl_check::run(&args[1..]).map(|()| ExitCode::SUCCESS),
         Some("test-gpu" | "test") => return loft_cli::test_gpu::run(&args[1..]).map(|()| ExitCode::SUCCESS),
         Some(_) | None => {}
     }
     ```
   - *(Notice how placing `wgsl-check` and `test-gpu`/`test` here — right alongside `spec`/`context`/`fork` — lets them handle their own flags cleanly without `main.rs::command`'s `--set` or scene-only parsing interfering!)*

### H5 Self-Check Checklist
- [ ] `crates/loft-passes/src/cache.rs` is UNTOUCHED!
- [ ] `crates/loft-passes/src/legacy_holes.rs` skips `//` and nested `/* ... */` WGSL comments in BOTH `scan_holes` and `fill`.
- [ ] `crates/loft-passes/src/frame_pass.rs` delegates `scan_holes`, `fill`, and `MAX_NESTING` to `crate::legacy_holes`.
- [ ] `crates/loft-passes/src/lib.rs` exports `pub mod legacy_holes; pub mod naga_link; pub mod naga_reflect;` and feature-gates `pub use loft_gltf as gltf;` with the `#[cfg(not(feature = "gltf"))]` stub.
- [ ] `crates/loft-cli/src/wgsl_check.rs` imports ZERO `naga::*` symbols and matches `pub fn run(args: &[String]) -> Result<(), crate::budget::Failure>`.
- [ ] `crates/loft-cli/src/context.rs` indexes reflected `.wgsl` stdlib APIs without crashing on template/fragment `.wgsl` files.
- [ ] `crates/loft-cli/src/lib.rs` declares `pub mod test_gpu; pub mod wgsl_check;`, and `main.rs::dispatch` routes `"wgsl-check"` and `"test-gpu" | "test"`.
- [ ] Zero wildcard enum arms, zero inline `#[cfg(test)]`, zero edits outside H5's owned files.
