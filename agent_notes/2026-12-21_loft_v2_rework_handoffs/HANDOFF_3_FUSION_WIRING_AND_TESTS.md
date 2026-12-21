# Wave 3 Handoff — `|>` DAG Fusion Wiring, CLI `--no-fuse`, Smoke Scenes & Regression Tests (`W3-4`, `W3-5`, `W3-6`)

**Architect:** Neon Chief Architect F  
**Branch / Worktree:** `feat/loft-v2-ir-rework` (`/Users/nicholasbardy/git/_wt/loft-v2-ir-rework`)  
**Mode:** `LOFT_NO_COMPILE=1` (code-only pass; zero `cargo`/`rustc`/`tools/dev.sh` invocations by workers — single downstream integration compile!)  
**LOC Budget:** Rust core (`crates/*/src/`) additions across `W3-4..W3-6` MUST be **`≤ +400` `scc` Code** (`W3-4 ≤ +350`, `W3-5 = 0`, `W3-6 = 0`; current baseline `23,718 / 25,500`, `1,782` LOC headroom).

---

## 0. Strict File-Ownership Matrix (Zero Overlap!)

| Worker | Exclusive Owned Files | Core `src/` Budget |
|---|---|---|
| **W3-4** | `crates/loft-passes/src/naga_fuse.rs`<br>`crates/loft-passes/src/frame_pass.rs`<br>`crates/loft-passes/src/pipeline/schedule.rs`<br>`crates/loft-passes/src/pipeline/lower_passes.rs`<br>`crates/loft-cli/src/lib.rs`<br>`crates/loft-cli/src/main.rs` | **`≤ +350` `scc` Code** (target **~+288**) |
| **W3-5** | **NEW** `scenes/smoke_fuse_dag.loft`<br>**NEW** `scenes/smoke_fuse_dag_stages.wgsl`<br>**NEW** `scenes/smoke_v2_ergonomics.loft` | **0** |
| **W3-6** | **NEW** `crates/loft-check/tests/wave2_3_ergonomics.rs`<br>**NEW** `crates/loft-passes/tests/use_wgsl_and_fuse.rs` | **0** |

### Hard Forbidden Files (DO NOT TOUCH)
- **`crates/loft-passes/src/cache.rs`** (dirty on `main`!)
- **All Neon E (`W3-1..W3-3`) files:** `crates/loft-parse/*`, `docs/spec/loft.lark`, `crates/loft-check/src/{check,defaults,prog,infer}.rs`, `crates/loft-eval/src/{eval,lip,ad}.rs`, `crates/loft-emit/src/{emit.rs, naga_ir/lower.rs, naga_ir/types.rs, emit/surface.rs}`
- **Untouched by design:** `crates/loft-passes/src/lib.rs`, `crates/loft-passes/src/bundle.rs`, `crates/loft-check/src/source/*`, `crates/loft-cli/src/{build,render,profile,clip,play}.rs` (we wire `--no-fuse` and barrier-only transient targets cleanly without touching any of these!).

---

## 1. Cross-Lane AST Contract (`loft-parse` ↔ `loft-passes` for `fuse`)

Because Neon E (`W3-1`) owns `crates/loft-parse/src/{ast.rs, parser.rs}` and `docs/spec/loft.lark`, and `W3-4` owns `loft-passes`, both lanes share this **minimal, zero-churn AST contract**:

### 1.1 Exact AST Types in `crates/loft-parse/src/ast.rs` (owned by Neon E / `W3-1`)

```rust
#[derive(serde::Serialize, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum FusePolicyHint {
    #[default]
    Auto,
    Tile,
    Compute,
    NoFuse,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct FuseBlock {
    pub policy: FusePolicyHint,
    pub span: Span,
}
```

Added as ONE optional field on `PassDecl` (mirroring `pub repeat: Option<Box<RepeatDecl>>` at `ast.rs:344`):
```rust
pub struct PassDecl {
    pub label: Ident,
    pub verb: Ident,
    #[serde(skip)] pub call_site: Option<Span>,
    pub args: Vec<Arg>,
    pub body: Vec<(Ident, Vec<Arg>)>,
    pub resources: Option<PassResources>,
    pub clock: Option<BakeClock>,
    #[serde(skip_serializing_if = "Option::is_none")] pub trigger: Option<ScheduleTrigger>,
    #[serde(skip_serializing_if = "Option::is_none")] pub determinism: Option<DeterminismSpec>,
    #[serde(skip_serializing_if = "Option::is_none")] pub repeat: Option<Box<RepeatDecl>>,
    #[serde(skip_serializing_if = "Option::is_none")] pub fuse: Option<FuseBlock>,
}
```

### 1.2 Surface Syntax & Desugaring Contract

```loft
fuse [label] [@auto | @tile | @compute | @no_fuse] [nondet] [on ...] [reads [...]] [writes [...]] {
  let base = Beauty |> post::exposure_stage |> post::grade_stage
  let halo = base |> post::halation_stage
  Swapchain = (base + halo) |> post::lut_stage |> post::optics_stage
}
```

- **Why reusing `PassDecl.resources: Some(PassResources { reads, writes, body, .. })` + `PassDecl.fuse: Some(FuseBlock { policy, span })` is architecturally optimal:**
  1. `crates/loft-check/src/source/scope.rs` (`Scope::schedule_pass`, lines 402–427) **requires 0 edits**: `self.block(&mut res.body, ...)` automatically resolves `alias::stage_fn` via `scope.wgsl_modules` → `loft_m_<hex>_alias::stage_fn`, resolves external `target`/table names, keeps local `let` wires (`base`, `halo`) unmangled in `locals`, and preserves `Swapchain` / `ColorHdr`.
  2. `crates/loft-check/src/defaults.rs` (`Expander::subst_pass`, lines 183–243) **requires 0 edits**: `fuse` blocks work automatically inside `build if`, `build for`, and parameterized `pub schedule` functions (`subst_stmt` already handles `Stmt::Let`, `Stmt::Assign`, `Stmt::Expr`, `ExprKind::Call`, `ExprKind::Binary`, `ExprKind::Name`).
  3. `crates/loft-check/src/check.rs` (`check_pass_list`, lines 225–245) **requires 0 edits**: validates `trigger` and leaves `tiers: []` untouched.
  4. **Pipe desugaring (`|>`):** Inside `fuse` blocks (and general expressions), `lhs |> callee` and `lhs |> callee(arg1, k: v)` desugar to `ExprKind::Call { callee, args: [Arg { name: None, value: lhs }, ...] }` (keeping `Stmt::Map` unchanged).
  5. **Adapter Isolation Rule for W3-4:** Isolate statement-to-`FuseNode` flattening in a single helper `flatten_fuse_body(...)` in `frame_pass.rs`. If integration ever introduces a dedicated `FuseStmt` enum on `FuseBlock`, only that ~50-line helper needs adjustment.

---

## 2. Worker W3-4 Specification — `fuse { ... |> ... }` Lowering & CLI `--no-fuse`

**Target:** `≤ +350` `scc` Code across 6 files (estimated **~+288** `scc` Code).  
**Pre-existing foundation:** `crates/loft-passes/src/naga_fuse.rs` (400 LOC) ALREADY implements `verify_pointwise_stage`, `partition_dag`, and `fuse_dag` with 7/7 passing unit tests (`crates/loft-passes/tests/naga_fuse.rs`). Do NOT break any existing `naga_fuse` public API or test!

### 2.1 `crates/loft-passes/src/naga_fuse.rs` (~+25 `scc` Code)

Add TWO small, thread-safe public helpers at the bottom of `naga_fuse.rs` (add `use std::cell::Cell;` and `use std::sync::atomic::{AtomicBool, Ordering};`):

1. **Global + Thread-Local `--no-fuse` / `LOFT_NO_FUSE=1` Policy Resolution:**
   ```rust
   static GLOBAL_NO_FUSE: AtomicBool = AtomicBool::new(false);
   thread_local! {
       static TLS_NO_FUSE: Cell<Option<bool>> = const { Cell::new(None) };
   }

   /// Enable or disable process-wide fusion bypass (used by CLI `--no-fuse`).
   pub fn set_no_fuse(disabled: bool) {
       GLOBAL_NO_FUSE.store(disabled, Ordering::Relaxed);
   }

   /// Thread-scoped fusion toggle safe for parallel Rust integration tests.
   pub fn with_no_fuse<T>(disabled: bool, f: impl FnOnce() -> T) -> T {
       struct Reset(Option<bool>);
       impl Drop for Reset {
           fn drop(&mut self) { TLS_NO_FUSE.with(|c| c.set(self.0)); }
       }
       let prev = TLS_NO_FUSE.with(|c| c.replace(Some(disabled)));
       let _guard = Reset(prev);
       f()
   }

   /// Resolves effective global fusion policy: TLS override > CLI `--no-fuse` > `LOFT_NO_FUSE` env > `requested`.
   pub fn effective_global_policy(requested: FusePolicy) -> FusePolicy {
       if let Some(disabled) = TLS_NO_FUSE.with(Cell::get) {
           return if disabled { FusePolicy::NoFuse } else { requested };
       }
       let env_off = std::env::var_os("LOFT_NO_FUSE")
           .is_some_and(|v| !v.is_empty() && v != "0" && v != "false");
       if GLOBAL_NO_FUSE.load(Ordering::Relaxed) || env_off {
           FusePolicy::NoFuse
       } else {
           requested
       }
   }
   ```
   *Why TLS + Atomic + Env:*
   - CLI `loft render --no-fuse` / `loft check --no-fuse` / `loft build --no-fuse` / `loft profile --no-fuse` calls `set_no_fuse(true)` once in `main.rs` before command dispatch — works across ALL subcommands with 0 changes to `CompileOptions` or subcommand modules!
   - External shell `LOFT_NO_FUSE=1 loft ...` works identically!
   - Parallel `cargo test` tests in `W3-6` use `with_no_fuse(true, || ...)` / `with_no_fuse(false, || ...)` with zero cross-thread race conditions!

2. **Single-Stage Unfused Fallback Synthesizer (for `--no-fuse` / `LOFT_NO_FUSE=1` A/B benchmarking):**
   ```rust
   /// Synthesizes a standalone 1-stage `FusedGroup` for a pure `Pointwise` or `CombineAdd`
   /// node when fusion is disabled (`FusePolicy::NoFuse`) so `--no-fuse` executes every stage
   /// as its own GPU pass with transient targets between stages (bit-equivalent A/B benchmark).
   pub fn synthesize_single_stage(
       node: &FuseNode,
       modules: &[LinkInput<'_>],
       sources: &Sources,
   ) -> Res<FusedGroup> {
       let mut single = node.clone();
       single.policy = match node.policy {
           FusePolicy::NoFuse => FusePolicy::Auto,
           other => other,
       };
       let uncapped = FuseCostBudget {
           max_alu_ops: u32::MAX, max_transcendentals: u32::MAX, max_live_f32_est: u32::MAX,
           max_sampled_reads: u32::MAX, max_storage_buffers: u32::MAX,
           max_storage_textures: u32::MAX, max_divergent_branches: u32::MAX,
       };
       let plan = fuse_dag(&[single], modules, sources, FusePolicy::Auto, &uncapped)?;
       plan.groups.into_iter().next().ok_or_else(|| {
           let why = plan.unfused_nodes.first().map(|(_, b)| format!("{b:?}")).unwrap_or_default();
           Diag::new(Code::E520, node.call_site,
               format!("cannot synthesize standalone pass for fuse stage `{}` ({why})", node.id),
               "ensure the stage is pure pointwise or use `@auto`/`@tile` for Swapchain sinks")
       })
   }
   ```

---

### 2.2 `crates/loft-passes/src/frame_pass.rs` (~+210 `scc` Code)

Add `FusePass<'a>` to `frame_pass.rs` (reusing `resolve_wgsl_entry`, `stock_store`, `Resource`, `resource_access`, `eval_resource_views`, `lower_trigger` already in `frame_pass.rs`!).

#### Data Structures
```rust
struct LoadedFuseModule {
    prefix: String,
    module: naga::Module,
    spans: naga_link::LinkedSpanTable,
}

struct OpaqueStageSpec<'a> {
    wgsl_use: &'a WgslUse,
    entry: String,
    overrides: BTreeMap<String, f64>,
}

pub(crate) struct FusePass<'a> {
    pub(crate) decl: &'a PassDecl,
    policy: crate::naga_fuse::FusePolicy,
    nodes: Vec<crate::naga_fuse::FuseNode>,
    modules: Vec<LoadedFuseModule>,
    opaque: BTreeMap<usize, OpaqueStageSpec<'a>>,
    wire_targets: BTreeMap<String, Target>,
    pub(crate) external_reads: Vec<String>,
    pub(crate) external_writes: Vec<String>,
    extra_named: BTreeMap<String, (&'a str, Resource)>,
    extra_stock_aliases: BTreeMap<String, &'a str>,
    trigger: Option<PassTrigger>,
    dirty_tables: Vec<String>,
}
```

#### Method 1: `FusePass::classify(...) -> Res<Self>`
Signature:
```rust
#[allow(clippy::too_many_arguments)]
pub(crate) fn classify(
    p: &Prog<'a>,
    types: &mut Vec<Ty>,
    src: &Graph,
    overrides: &[(String, f64)],
    decl: &'a PassDecl,
    resources: &'a PassResources,
    fuse: &FuseBlock,
    compute: &AuthoredCompute,
    features: GpuFeatures,
) -> Res<Self>
```

Exact responsibilities:
1. **Map policy:** `FusePolicyHint::{Auto, Tile, Compute, NoFuse}` → `naga_fuse::FusePolicy::{Auto, Tile, Compute, NoFuse}`.
2. **Lower trigger:** `decl.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &compute.tables)).transpose()?` → `(trigger, dirty_tables)`.
3. **Register optional extra `reads [...]` resources** (for stages that reference side-band storage tables, samplers, bakes, or aliased resources — same loop as `FramePass::classify` lines 105–138, populating `extra_named`, `extra_stock_aliases`, and seeding `external_reads` with any non-stock, non-kind `resources.reads`).
4. **Build `FuseBuilder` state** for flattening `resources.body.stmts`:
   - `locals: BTreeMap<String, String>` mapping user `let` name (e.g. `"base"`) → mangled transient target name (`format!("__fuse_{}_{name}", decl.label.name)`).
   - `mod_cache: BTreeMap<(String, Vec<(String, u64)>), usize>` deduplicating linked WGSL modules by `(wgsl_use.alias.name, sorted (ov_name, val.to_bits()))`.
   - `wire_targets: BTreeMap<String, Target>` tracking `Target { format, extent, samples, persistent, reset_on_cut, ping_pong }` for every wire & external target.
   - Default `Target` helper for `ColorHdr` / `Swapchain` / unknown: `Target { format: ImageFormat::Rgba16Float, extent: TargetExtent::View(1.0), samples: 1, persistent: false, reset_on_cut: false, ping_pong: false }`.
   - Helper `load_module(wgsl_use, ov_map) -> Res<usize>`:
     - Builds `substitutions` from `wgsl_use.with` (`src.source_path(sspan.file).with_file_name(sp)`).
     - Calls `naga_link::link_wgsl_from_graph(&entry_path, src, &LinkOptions { substitutions, overrides: ov_map, retain_entries: vec![], features, compact: false, rebind_loft_groups: false })?`.
     - Pushes `LoadedFuseModule { prefix: format!("m{idx}"), module: linked.module, spans: linked.spans }` and returns `idx`.
5. **Flatten each statement in `resources.body.stmts`** (reject empty body with `E520`):
   - `Stmt::Let { mutable: false, name, value, .. }`:
     - Reject if `name.name == "Swapchain"` or `locals.contains_key(&name.name)` (`E520`).
     - Wire name = `format!("__fuse_{}_{}", decl.label.name, name.name)`.
     - Call `flatten_expr(value, Some(&wire_name), false)?` (if `value` is a bare `Name` alias, bind `locals.insert(name.name, src_wire)` directly; otherwise the last emitted node's `output` is `wire_name` and `locals.insert(name.name, wire_name)`).
   - `Stmt::Assign { target, op: None, value }`:
     - Require `ExprKind::Name(dst) = &target.kind` (`E520`).
     - Verify `dst == "Swapchain" || dst == "ColorHdr" || p.targets.contains_key(dst.as_str())` (`E520`: `"fuse output must be Swapchain, ColorHdr, or a declared target"`).
     - Call `flatten_expr(value, Some(dst), true)?` (where `is_external_out = true` sets `output_persistent = (dst != "Swapchain")`, `is_swapchain = (dst == "Swapchain")`, and uses `p.targets[dst]`'s format/extent/samples if declared!).
     - Record `dst` in `external_writes` (deduplicated).
   - `Stmt::Expr(value)` (ONLY allowed as the sole/final statement if `resources.writes.len() == 1`):
     - Treat identically to `Assign` into `resources.writes[0].name`!
   - Any other `Stmt` → `E520`: `"fuse blocks only contain `let wire = ...` and `Target = ...` DAG statements"`.
6. **Recursive `flatten_expr(expr, forced_output: Option<&str>, is_external_out: bool) -> Res<String>`:**
   - `ExprKind::Name(n)`:
     - If `let Some(w) = locals.get(n)` → return `Ok(w.clone())`.
     - If `n == "ColorHdr" || p.targets.contains_key(n.as_str())`:
       - Record `n` in `external_reads` (if not already written in this block and not already in `external_reads`).
       - Seed `wire_targets.entry(n.clone()).or_insert_with(|| p.targets.get(n.as_str()).copied().unwrap_or(default_target))`.
       - Return `Ok(n.clone())`.
     - Else → `fail(Code::E520, expr.span, format!("unknown fuse input `{n}`"), "reference a `let` wire, declared `target`, or `ColorHdr`")`.
   - `ExprKind::Binary(BinOp::Add, lhs, rhs)`:
     - `let a = flatten_expr(lhs, None, false)?;`
     - `let b = flatten_expr(rhs, None, false)?;`
     - `out = forced_output.unwrap_or(fresh __fuse_<label>_t<k>)`.
     - Inherit `Target` from `wire_targets[&a]` (or `p.targets[out]` if `is_external_out`).
     - Push `FuseNode { id: format!("{}__n{idx}_add", decl.label.name), inputs: vec![a, b], output: out, output_persistent: is_external_out && out != "Swapchain", output_format: target.format, is_swapchain: out == "Swapchain", policy, domain: FuseDomain { extent: target.extent, samples: target.samples, trigger: trigger.clone(), determinism: decl.determinism.map_or(Determinism::Det, |d| d.tier), frame_template: 0, tier_group: None, blend: BlendMode::Opaque }, kind: FuseStageKind::CombineAdd, module_index: 0, call_site: expr.span }`.
     - Return `Ok(out)`.
   - `ExprKind::Call { callee, args }`:
     - Resolve `(wgsl_use, member)` via `callee.name.split_once("::")` + `p.wgsl_uses.get(alias)` (`E011` if unknown).
     - Split `args` into positional inputs (1 or 2 expressions; reject 0 or >2 with `E520`) and named override args (`eval_override_f64`, merged over `wgsl_use.overrides`).
     - Flatten each positional input recursively → `input_wires: Vec<String>`.
     - Load/cache module → `mod_idx`.
     - Classify `member`:
       - If `modules[mod_idx].module.entry_points.iter().any(|ep| ep.stage == naga::ShaderStage::Compute && ep.name == member)`:
         - `kind = FuseStageKind::OpaquePass`; insert `opaque.insert(node_idx, OpaqueStageSpec { wgsl_use, entry: member, overrides: ov_map })`.
       - Else if `modules[mod_idx].module.functions.iter().any(|(_, f)| f.name.as_deref() == Some(member.as_str()))`:
         - `kind = FuseStageKind::Pointwise { fn_name: member }`.
       - Else → `fail(Code::E011, callee.span, format!("WGSL module has no function or @compute entry `{member}`"), "name a pointwise `fn(vec4f) -> vec4f` or `@compute` entry")`.
     - Compute `out` (`forced_output` or fresh `__fuse_<label>_t<k>`), target metadata, and push `FuseNode`.
     - Return `Ok(out)`.
   - Any other `ExprKind` → `fail(Code::E520, expr.span, "unsupported expression inside `fuse` block", "compose stages with `|>`, `alias::stage(...)`, and `a + b`")`.
7. Check `if nodes.is_empty() || external_writes.is_empty()` → `E520`: `"fuse block must write at least one target or Swapchain"`.

#### Method 2: `FusePass::lower_all(...) -> Res<Vec<AuthoredPass>>`
Signature:
```rust
pub(crate) fn lower_all(
    &self,
    p: &Prog<'_>,
    src: &Graph,
    features: GpuFeatures,
    compute: &AuthoredCompute,
    shader_modules: &mut Vec<ShaderModule>,
) -> Res<Vec<AuthoredPass>>
```

Exact execution flow:
1. Build `link_inputs: Vec<LinkInput<'_>>` from `self.modules` (`prefix: &m.prefix, module: &m.module, file_id: None, span_table: Some(&m.spans), call_site: None, pinned_structs: Vec::new()`).
2. Call:
   ```rust
   let global_policy = crate::naga_fuse::effective_global_policy(self.policy);
   let plan = crate::naga_fuse::fuse_dag(
       &self.nodes, &link_inputs, src, global_policy, &crate::naga_fuse::FuseCostBudget::default(),
   )?;
   ```
3. Build `node_index: BTreeMap<&str, usize>` mapping `n.id.as_str() -> i`.
4. Collect topological execution queue `ordered: Vec<(usize, FuseEmitItem)>`:
   - `enum FuseEmitItem { Group(FusedGroup), Opaque(usize) }`
   - For each `group` in `plan.groups`:
     - `let first = group.node_ids.iter().map(|id| node_index[id.as_str()]).min().unwrap_or(0);`
     - `ordered.push((first, FuseEmitItem::Group(group)));`
   - For each `(id, barriers)` in `plan.unfused_nodes`:
     - `let idx = node_index[id.as_str()];`
     - `let node = &self.nodes[idx];`
     - Match `&node.kind`:
       - `FuseStageKind::OpaquePass` => `ordered.push((idx, FuseEmitItem::Opaque(idx)));`
       - `FuseStageKind::Pointwise { .. } | FuseStageKind::CombineAdd` =>
         - If `barriers.contains(&FuseBarrier::PolicyNoFuse)`:
           - `let single = crate::naga_fuse::synthesize_single_stage(node, &link_inputs, src)?;`
           - `ordered.push((idx, FuseEmitItem::Group(single)));`
         - Else if `barriers.contains(&FuseBarrier::SwapchainFragmentSink)`:
           - Return `Err(Diag::new(Code::E520, node.call_site, format!("fuse stage `{}` writes Swapchain, which requires fragment execution", node.id), "use `fuse` (auto) or `fuse @tile` instead of `fuse @compute`"))`.
         - Else:
           - Extract `ImpureStage(why)` reason and return `Err(Diag::new(Code::E520, node.call_site, format!("fuse stage `{}` cannot run: {why}", node.id), "write a pure pointwise `fn(vec4f) -> vec4f` or a `@compute` entry point"))`.
5. `ordered.sort_by_key(|(first, _)| *first);`
6. Lower each item into a `ShaderModule` (pushed to `shader_modules`) + `AuthoredPass`:
   - **For `FuseEmitItem::Group(group)`:**
     - **Determinism check:** if `self.decl.is_det()` and `group.linked.reflected.entry_points.iter().any(|e| !e.profile.det)` → `fail(Code::E504, self.decl.label.span, ...)`.
     - **Bind globals:** iterate `(gh, gv)` in `group.linked.module.global_variables.iter()` where `rb.group != 0`:
       - If `let Some(k) = gv.name.as_deref().and_then(|n| n.strip_prefix("loft_fuse_in_")).and_then(|s| s.parse::<usize>().ok())`:
         - `let res_name = &group.external_inputs[k];`
         - Bind `res_name`: if `res_name == "ColorHdr"` → `bindings.push((rb.group, rb.binding, FrameView::HdrSample))`; else → `named_bindings.push((rb.group, rb.binding, res_name.clone()))` and insert `(res_name, self.wire_targets[res_name])` into `pass_targets` (if not a stock store)!
       - Else if `gv.name.as_deref() == Some("loft_fuse_out")`:
         - Bind `&group.output`: if `group.output == "ColorHdr"` → `bindings.push((rb.group, rb.binding, FrameView::HdrStore))`; else → `named_bindings.push((rb.group, rb.binding, group.output.clone()))` and insert `(group.output, self.wire_targets[&group.output])` into `pass_targets`!
       - Else: resolve side-band global name via `self.resolve_sideband_global(...)` (`extra_named`, `extra_stock_aliases`, `p.targets`, `compute.tables`, `compute.inputs`, `p.bakes`, `FrameView::stock`) — adding any target into `pass_targets`!
     - **Ensure fragment sink target is in `pass_targets`** if `group.output != "Swapchain"` and `group.output != "ColorHdr"`!
     - **Construct `AuthoredRun`:**
       - `FusedDispatchKind::Compute { entry, workgroup_size: [wx, wy, _] }` →
         `AuthoredRun::Compute { entry, extent: if group.output == "ColorHdr" { Extent::Pixels { tile: [wx, wy] } } else { Extent::Target { name: group.output.clone(), tile: [wx, wy] } } }`
       - `FusedDispatchKind::Fragment { vertex_entry, fragment_entry }` →
         `let targets = (group.output != "Swapchain").then(|| DrawTargets { colors: vec![group.output.clone()], depth: None, raster: None, vertices: None });`
         `AuthoredRun::FullScreen { vertex: vertex_entry, fragment: fragment_entry, targets }`
     - **Push `ShaderModule`:**
       ```rust
       let mod_idx = shader_modules.len();
       let origins = naga_link::collect_origins(&group.linked.module, &group.linked.spans, src);
       shader_modules.push(ShaderModule { origins, name: group.name.clone(), wgsl: group.linked.wgsl, span: None, naga: group.linked.module });
       ```
     - **Push `AuthoredPass`:**
       `label: format!("{}::{}", self.decl.label.name, group.name)`, `module: mod_idx`, `run`, `repeat: 1`, `bindings`, `named_bindings`, `targets: pass_targets`, `views: vec![]`, `trigger: self.trigger.clone()`, `dirty_tables: self.dirty_tables.clone()`, `determinism: self.decl.determinism`, `tiers: vec![]`, `repeat_group: None`.

   - **For `FuseEmitItem::Opaque(idx)`:**
     - Look up `node = &self.nodes[idx]` and `spec = &self.opaque[&idx]`.
     - Compact & validate specifically for `spec.entry`:
       `let linked = naga_link::link_wgsl_from_graph(&entry_path, src, &LinkOptions { substitutions, overrides: spec.overrides.clone(), retain_entries: vec![spec.entry.clone()], features, compact: true, rebind_loft_groups: false })?;`
     - Verify `ep` is `@compute` and enforce `Det` (`E504`) if `self.decl.is_det()` and `!linked.reflected.entry_points[0].profile.det`!
     - Bind active non-group-0 globals (`!usage[gh].is_empty()`):
       - Track `in_cursor = 0usize` and `wrote_out = false`.
       - For `AddressSpace::Handle` + `ImageClass::Sampled` not explicitly in `extra_named`/`extra_stock_aliases`:
         - Map to `node.inputs[in_cursor]` (`in_cursor += 1`) — `HdrSample` if `"ColorHdr"`, else `named_bindings` + `pass_targets`!
       - For `AddressSpace::Handle` + `ImageClass::Storage { access }` with `STORE`:
         - Map to `&node.output` (`wrote_out = true`) — `HdrStore` if `"ColorHdr"`, else `named_bindings` + `pass_targets`!
       - For any other active global (e.g. `Sampler`, `ReadStorage` buffer, extra target): resolve via `self.resolve_sideband_global(...)`!
     - If `!wrote_out` → `fail(Code::E520, node.call_site, format!("opaque fuse stage `{}` does not write an output storage texture", spec.entry), "declare a `texture_storage_2d<..., write>` output binding")`.
     - Push `ShaderModule` + `AuthoredPass` with `label: format!("{}::{}", self.decl.label.name, spec.entry)`, `AuthoredRun::Compute { entry: spec.entry.clone(), extent: if node.output == "ColorHdr" { Extent::Pixels { tile } } else { Extent::Target { name: node.output.clone(), tile } } }`.

> [!IMPORTANT]
> **Why `bundle.rs` needs ZERO edits:**
> `crates/loft-passes/src/bundle.rs:257-279` iterates `for pass in authored_passes() { for (name, decl) in &pass.targets { ... } }` and automatically allocates a `TextureDecl` + `ViewTarget` for every unique target name (including auto-allocated `__fuse_<label>_<wire>` transient targets!). Because `FusePass::lower_all` ONLY inserts targets into `pass_targets` for wires that cross an actual pass boundary, **fused SSA intermediates allocate 0 textures and 0 VRAM**, while barrier wires (like `base` and `halo` around `halation_stage`, or every stage under `--no-fuse`) allocate cleanly and resize dynamically with viewport scale!

---

### 2.3 `crates/loft-passes/src/pipeline/schedule.rs` (~+25 `scc` Code)

1. Import `FusePass` alongside `FramePass`:
   `use crate::frame_pass::{FramePass, FusePass, stock_store};`
2. Extend `Step<'a>` (line 17):
   ```rust
   pub(super) enum Step<'a> { Vis, Shadow, Shade, Frame(Box<FramePass<'a>>), Fuse(Box<FusePass<'a>>) }
   ```
3. Update `has_graph_res` (line 32) so standalone `fuse` scenes trigger `explicit_graph = true` (skipping the implicit `realtime` recipe):
   ```rust
   let single = |pd: &PassDecl| pd.fuse.is_some()
       || pd.resources.as_ref().is_some_and(|r| FramePass::draws(r) || r.reads.iter().chain(&r.writes).any(|n| p.targets.contains_key(n.name.as_str())));
   ```
4. Handle `if let Some(fuse) = &pd.fuse` in `for pd in passes()` RIGHT BEFORE `if let Some(resources) = &pd.resources` (around line 85):
   - Enforce `opts.det_only && !pd.is_det()` → `E504`.
   - Call `let fp = FusePass::classify(p, types, src, overrides, pd, resources, fuse, &compute, features)?;`.
   - Call `check_reads(&available, fp.external_reads.iter().map(|r| (r.as_str(), pd.label.span)))?;`.
   - Enforce unique pass label (`labels.insert(pd.label.name.as_str())`, `E505`).
   - Register every `w` in `&fp.external_writes` into `available` (matching `&'a str` from `p.targets.get_key_value`, `"ColorHdr"`, or `"Swapchain"`).
   - Push `draft.steps.push(Step::Fuse(Box::new(fp))); continue;`.
5. Update `generic_frame` (line 125):
   ```rust
   let generic_frame = !steps.is_empty() && steps.iter().all(|s| matches!(s, Step::Frame(_) | Step::Fuse(_)));
   ```

---

### 2.4 `crates/loft-passes/src/pipeline/lower_passes.rs` (~+15 `scc` Code)

1. At line 55, also destructure `compute` from `Schedule`:
   ```rust
   let (Schedule { path, steps, shadow_size, path_entry, paper, ids, caster_ids, compute, .. }, Stage0Scene { kinds, lut_refs, lut_words, .. }, first_frame) = (schedule, scene, texts.len());
   ```
2. At lines 88–99, replace `.map(...).collect()` with a `Vec::with_capacity(steps.len())` loop so `Step::Fuse(fp)` can push 1..N `Pass::Authored` passes and `ShaderModule`s:
   ```rust
   let passes = if path.is_some() { vec![Pass::Path(first_frame)] } else {
       let mut out = Vec::with_capacity(steps.len());
       for step in steps.iter() {
           match step {
               Step::Vis => out.push(Pass::Vis(ids.clone())),
               Step::Shadow => out.push(Pass::Shadow(caster_ids.clone())),
               Step::Shade => out.push(Pass::Shade(ids.clone())),
               Step::Frame(frame) if frame.tiers.is_empty() => {
                   let i = cursor; cursor += 1;
                   out.push(Pass::Authored(frame.lowered(&shader_modules[i], i)?));
               }
               Step::Frame(frame) => {
                   let slice: Vec<_> = (cursor..cursor + frame.tiers.len()).map(|i| (i, &shader_modules[i])).collect();
                   cursor += frame.tiers.len();
                   let pass = frame.lowered_tiered(&slice)?;
                   for t in &pass.tiers {
                       if let Some(c) = module_caps.get_mut(&t.module) {
                           c.min_workgroup_storage = c.min_workgroup_storage.max(t.min_workgroup_storage);
                       }
                   }
                   out.push(Pass::Authored(pass));
               }
               Step::Fuse(fp) => {
                   for authored in fp.lower_all(p, src, features, compute, &mut shader_modules)? {
                       out.push(Pass::Authored(authored));
                   }
               }
           }
       }
       out
   };
   ```

---

### 2.5 `crates/loft-cli/src/lib.rs` & `crates/loft-cli/src/main.rs` (~+13 `scc` Code)

1. In `crates/loft-cli/src/lib.rs` (next to `pub fn flag`, line 80):
   ```rust
   /// Strip a boolean CLI flag (e.g. `--no-fuse`), returning `true` if present.
   pub fn bool_flag(args: &mut Vec<String>, name: &str) -> bool {
       let found = args.iter().any(|a| a == name);
       if found { args.retain(|a| a != name); }
       found
   }
   ```
2. In `crates/loft-cli/src/main.rs`:
   - In `dispatch(mut args: Vec<String>)` right after `--precision` (line 177):
     ```rust
     let no_fuse = loft_cli::bool_flag(&mut parsed, "--no-fuse");
     if no_fuse {
         loft_passes::naga_fuse::set_no_fuse(true);
     }
     ```
   - In `exec_sibling(...)`: accept `no_fuse: bool` (or check `loft_passes::naga_fuse::effective_global_policy(FusePolicy::Auto) == FusePolicy::NoFuse`) and if set, call `child.env("LOFT_NO_FUSE", "1");` and strip `--no-fuse` from forwarded `args` so sibling `loft-verify` commands also honor `--no-fuse`!
   - Mention `[--no-fuse]` on the `build` / `render` / `check` lines in `HELP`.

---

## 3. Worker W3-5 Specification — End-to-End Smoke Scenes & Token-Density Proof (`0` Core `src/` LOC)

### 3.1 NEW `scenes/smoke_fuse_dag_stages.wgsl`
A clean, self-contained, 0-hole WGSL post-processing module (~115 lines) combining real DI cinema math (`grade_aov.wgsl` / `optics.wgsl` / `lut.wgsl`) with a genuine neighborhood halation kernel:
- Defines `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }` (exact layout expected by `naga_fuse::build_ctx`).
- Defines `override EXPOSURE_EV: f32 = 0.25;` and `override HALO_GAIN: f32 = 0.35;` to verify pipeline override specialization inside `fuse` blocks.
- Bindings for `@compute` entry points (automatically stripped by `naga::compact` when unused by pointwise clusters!):
  - `@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;`
  - `@group(3) @binding(1) var Src: texture_2d<f32>;`
  - `@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;`
- **Entry 1 (`@compute @workgroup_size(8, 8) fn gen_beauty`)**: Synthesizes a linear HDR test plate with a smooth sky/ground cinema gradient plus a bright radial sun/lamp hotspot (`radiance > 4.0`) at UV `(0.38, 0.35)` so halation bloom is visibly obvious.
- **Pointwise Stage 1 (`fn exposure_stage(p: vec4f) -> vec4f`)**: Pure by-value linear exposure scaling `p.rgb * exp2(EXPOSURE_EV)`.
- **Pointwise Stage 2 (`fn grade_stage(p: vec4f) -> vec4f`)**: Pure by-value Stage-A pivot contrast + cool shadow steel tint (distilled from `stdlib/post/grade_aov.wgsl`).
- **Opaque Neighborhood Stage (`@compute @workgroup_size(8, 8) fn halation_stage`)**: Genuine 5×5 radial exponential PSF halation blur (`K(r) = exp(-r / 1.8)`) with Jimenez quadratic knee threshold (`thresh = 1.0`) and Vision3 triacetate warm red/amber tint `vec3f(1.0, 0.26, 0.04) * HALO_GAIN` via `textureLoad(Src, clamp(px + off, ...), 0)` → `textureStore(Dst, px, ...)`. **Cannot be fused pointwise — forces a real fusion barrier!**
- **Pointwise Stage 3 (`fn lut_stage(p: vec4f) -> vec4f`)**: Pure by-value OKLab-inspired warmth + film print shoulder curve (distilled from `stdlib/post/lut.wgsl`).
- **Pointwise Stage 4 (`fn optics_stage(p: vec4f, ctx: PixelCtx) -> vec4f`)**: Pure by-value OpenDRT Michaelis-Menten tonemapper + subtle lens vignette using `ctx.uv` + exact IEC 61966-2-1 sRGB encode (`optics_srgb_encode` from `stdlib/post/optics.wgsl`), returning `vec4f(srgb, 1.0)`.

### 3.2 NEW `scenes/smoke_fuse_dag.loft`
```loft
# SPDX-License-Identifier: Apache-2.0
# End-to-end Wave 3 `fuse { ... |> ... }` DAG fusion proof:
#   - Head pointwise chain (`exposure_stage |> grade_stage`) fuses into 1 @compute dispatch (0 intermediate VRAM)
#   - Neighborhood 5x5 `halation_stage` forces a fusion barrier + auto-allocated transient targets (`base`, `halo`)
#   - Cross-barrier skip connection `(base + halo) |> lut_stage |> optics_stage` fuses 3 stages into 1 @fragment Swapchain sink!
#   - Fused: 4 passes (2 transients). With `--no-fuse` / `LOFT_NO_FUSE=1`: 7 passes (5 transients), identical pixels.
use wgsl "smoke_fuse_dag_stages.wgsl" as post override { EXPOSURE_EV: 0.25, HALO_GAIN: 0.35 }

target Beauty: rgba16f view

schedule Main {
  pass render_beauty reads [FrameUniform] writes [Beauty as BeautyOut] {
    dispatch(post::gen_beauty, Beauty)
  }

  fuse post_chain {
    let base = Beauty |> post::exposure_stage |> post::grade_stage
    let halo = base |> post::halation_stage
    Swapchain = (base + halo) |> post::lut_stage |> post::optics_stage
  }
}
```
Verify every identifier matches `smoke_fuse_dag_stages.wgsl` and `W3-4`'s lowering contract:
- `render_beauty`: writes `Beauty` aliased to `BeautyOut` (only `@group(3) @binding(0)` kept after `naga::compact`!).
- `fuse post_chain`:
  - `groups[0]`: `[exposure_stage, grade_stage]` → `@compute` writing `__fuse_post_chain_base`
  - `opaque`: `halation_stage` → `@compute` reading `__fuse_post_chain_base` (`Src`), writing `__fuse_post_chain_halo` (`Dst`)
  - `groups[1]`: `[CombineAdd(base, halo), lut_stage, optics_stage]` → `@vertex + @fragment` writing `Swapchain`!

### 3.3 NEW `scenes/smoke_v2_ergonomics.loft`
A compact, clean, renderable 3D/compute scene exercising **every Wave 3 token-density feature** in one file:
1. **`use wgsl`** (with `override` specialization): `use wgsl "smoke_use_wgsl_entry.wgsl" as fx override { GAIN: 1.25 }` (or inline post/utility wgsl — reusing `smoke_use_wgsl_entry.wgsl` proves cross-scene WGSL reuse with zero duplicate files!).
2. **`super::` relative import**: `use super::stdlib::sdf::solid::{sphere}` (resolves from `scenes/` up to workspace root `<root>/stdlib/sdf/solid.loft`, verified against `crates/loft-check/src/source.rs:299-319`!).
3. **Grouped `param` structs** (if Neon E lands `param Name: StructTy = StructTy(...)` — check Neon E's exact syntax in `HANDOFF_3_FRONTEND_MULTIPLIERS.md` at apply time, OR declare `struct RigParams { exposure: f = 1.0, count: u = 3u }` + `param`s with range bounds).
4. **GPU `struct` constructors & `struct` return values**:
   ```loft
   struct ShadingSpec {
     albedo: rgb,
     roughness: f,
     metal: f,
   }
   fn make_spec(mode: u, height: f) -> ShadingSpec {
     let ev = exp2(clamp(log2(max(height + 1.0, 0.25)), -1.0, 1.5))
     let q = round(ev * 4.0) * 0.25
     let col = match mode {
       0u => PALETTE[0],
       1u => PALETTE[1],
       2u => PALETTE[2],
       _ => PALETTE[3],
     }
     ShadingSpec(albedo: col * clamp(q, 0.4, 1.2), roughness: 0.35, metal: 0.15)
   }
   ```
5. **`const` arrays**: `const PALETTE: array[rgb, 4] = [rgb(0.85, 0.32, 0.24), rgb(0.24, 0.68, 0.56), rgb(0.28, 0.48, 0.86), rgb(0.88, 0.76, 0.34)]` (align with Neon E's exact array-const syntax if `const` array literals use `[...]`!).
6. **`log2`, `exp2`, `round`** builtins (used inside `make_spec` above!).
7. **`v3(...)@Space` and `p3(...)@Space`** space-qualified vector/point constructors (`let center = p3(0.0, 0.5, 0.0)@World`, `let offset = v3(x, 0.0, 0.0)@World`, `center + offset`).
8. **`match` expression** (integer dispatch in `make_spec` above!).
9. **`if` over `emit`** inside `build { ... }` (emitting different `Orb` rows based on `build for i in 0..3 { if i == 1 { emit Orb(...) } else { emit Orb(...) } }`).
10. **Parameterized `schedule`** (calling a parameterized `pub schedule` or local `schedule orb_scene(...)`).

> [!NOTE]
> W3-5 should verify `const` array literal syntax and grouped `param` struct syntax against `crates/loft-parse/src/parser.rs` (after Neon E's W3-1 commits land) so `scenes/smoke_v2_ergonomics.loft` parses cleanly on the first integration compile!

---

## 4. Worker W3-6 Specification — Comprehensive Integration Test Suite (`0` Core `src/` LOC)

All tests live strictly in `crates/*/tests/` (0 LOC counted against `crates/*/src/`).

### 4.1 NEW `crates/loft-check/tests/wave2_3_ergonomics.rs`

Uses `loft_parse::parse`, `loft_check::{Prog, check::check, source::{Graph, Provider}}`, and `loft_ir::wgsl_abi::*`.  
Implement clean, focused `#[test]` functions covering every item below:

1. **`use_wgsl_soundness_guards_all_five_codes`:**
   Construct a `Module` with `use wgsl "dummy.wgsl" as lib` and attach a synthetic `WgslModuleAbi` to `module.wgsl_abis` containing:
   - `pure_det(x: f32) -> f32` (`Pure`, `det: true`, `SmoothC1`, `reads_frame_clock: false`)
   - `nondet_fn(x: f32) -> f32` (`Pure`, `det: false`, `SmoothC1`, `reads_frame_clock: false`)
   - `impure_fn(x: f32) -> f32` (`SideEffecting`, `det: true`, `NonDiff`, `reads_frame_clock: false`)
   - `clock_fn(x: f32) -> f32` (`ReadsBindings`, `det: true`, `SmoothC1`, `reads_frame_clock: true`)
   - `skipped_functions: [("tier3_ptr", "param `p`: non-value type is not a Tier-1 value type")]`
   Assert all 5 required diagnostics:
   - **`E403`** when `build { let y = lib::pure_det(1.0) }` calls WGSL in stage-0 build.
   - **`E211`** when `kind K @World { trace(p: p3@World) = lib::pure_det(length(p - p3(0,0,0)@World)) ... }` calls WGSL in a proven `trace` query.
   - **`E504`** when a `Det` `law` or `kernel` calls `lib::nondet_fn`, `lib::impure_fn`, or `lib::clock_fn` — AND assert **`Ok`** when a `Det` `kernel` calls `lib::pure_det` OR a `nondet` `kernel` calls `lib::nondet_fn`!
   - **`E307`** when differentiating an imported WGSL function (`unproved(1.0) { diff(lib::pure_det, x)(1.0) }`).
   - **`E701`** when a GPU `fn` calls Tier-3 `lib::tier3_ptr(1.0)`.

2. **`super_relative_imports_and_workspace_escape_e011`:**
   Use an in-memory `Provider` rooted at `/ws` with `/ws/stdlib/core.loft`, `/ws/stdlib/engines/realtime.loft`, `/ws/lib/math_helpers.loft` (`pub fn double_x(x: f) -> f = x * 2.0`), and `/ws/scenes/sub/entry.loft`:
   - `use super::super::lib::math_helpers::{double_x}` → `Graph::load(...).validate_imports()` returns **`Ok`**!
   - `use super::super::super::outside::{leak}` → returns **`Err` with `Code::E011`** and message mentioning `"escapes the workspace root"`!

3. **`gpu_struct_constructors_and_struct_returns`:**
   Parse + check a module with `struct Shade { c: rgb, r: f }`, `fn make(x: f) -> Shade = Shade(c: rgb(x, x, x), r: 0.5)` and positional `Shade(rgb(1, 0, 0), 0.25)` → **`Ok`**.

4. **`exp2_log2_round_polymorphic_and_det_rules`:**
   - Check `exp2`, `log2`, `round` on both `f` and `v3` in a regular `fn` → **`Ok`**.
   - Check `round(x)` allowed in `Det` `kernel` (`MotionClass::Native`), while `exp2(x)` / `log2(x)` rejected with **`E504`** in `Det` `kernel` (`MotionClass::Unavailable`) and allowed in `nondet` `kernel`!

5. **`wave3_ergonomics_space_ctors_match_const_arrays_if_emit_param_structs`:**
   - `v3(1.0, 2.0, 3.0)@World` and `p3(0.0, 1.0, 0.0)@World` type-check as `Ty::Geo(Geo::Vec, World)` and `Ty::Geo(Geo::Pt, World)`; `p3(...)@World + p3(...)@World` still fails with **`E101`** (soundness preserved!).
   - `match` expression with integer arms + `_` wildcard checks cleanly; duplicate arm rejected with **`E003`**.
   - `if cond { emit K(...) } else { emit K(...) }` inside `build { ... }` checks cleanly.
   - `const` array indexing + out-of-bounds literal index rejected with **`E003`**.
   - Grouped `param` struct (aligning with Neon E's exact syntax) + parameterized imported `schedule` expansion via `defaults::schedule`.

---

### 4.2 NEW `crates/loft-passes/tests/use_wgsl_and_fuse.rs`

Uses `loft_passes::{compile, bundle, source::Graph, naga_fuse::with_no_fuse, program::Pass, program::AuthoredRun, program::FrameView}`.

Implement clean, deterministic CPU-only (no GPU device required!) integration tests:

1. **`use_wgsl_import_with_substitution_override_and_compact_dce`:**
   Build a `Graph::text` scene with `.with_assets(...)` containing:
   - `entry.wgsl` with `//@import "default_curve.wgsl" as curve`, `override SCALE: f32 = 1.0;`, `@group(1) @binding(0) var<storage, read> UsedBuf: array<Row>;`, `@group(1) @binding(1) var<storage, read> DeadUnusedBuf: array<Row>;`, `@group(2) @binding(0) var<storage, read_write> OutBuf: array<Row>;`, and `@compute @workgroup_size(64) fn main(...)` calling `curve::apply(...) * SCALE`.
   - `default_curve.wgsl` (returning `c * 0.5`) and `tier_curve.wgsl` (returning `c * 3.0`).
   - Scene imports `use wgsl "entry.wgsl" with curve = "tier_curve.wgsl" as fx override { SCALE: 2.5 }`.
   Compile & lower bundle (`bundle::lower`):
   - Assert `Ok`!
   - Assert emitted WGSL contains `2.5` (override applied) and `3.0` (`with` tier substitution applied, NOT `default_curve.wgsl`)!
   - Assert emitted WGSL does **NOT** contain `DeadUnusedBuf` (per-entry `naga::compact` DCE stripped unused bindings)!

2. **`explicit_reads_writes_aliasing_user_target_and_color_hdr`:**
   - **Subtest A (User Target):** `scenes/smoke_use_wgsl.loft` (`Graph::file`) compiles and lowers cleanly to a `Bundle`; verify `fill_palette`, `splat_preview`, `present_preview` bind `PaletteBuf` (aliased `DstData`/`SrcData`) and `PreviewHdr` (aliased `DstImg`/`SrcImg`), and `DeadUnusedBuf` is stripped from every module!
   - **Subtest B (`ColorHdr` Stock Store Aliasing):** Inline scene with a pass `reads [FrameUniform] writes [ColorHdr as MyHdrOut]` (compute `texture_storage_2d<rgba16float, write>`) followed by `reads [FrameUniform, ColorHdr as MyHdrIn] writes [Swapchain]` (fullscreen `texture_2d<f32>`).
     Assert compilation + `bundle::lower` succeed AND assert the lowered `AuthoredPass` bindings contain `FrameView::HdrStore` on pass 0 and `FrameView::HdrSample` on pass 1!

3. **`fuse_dag_end_to_end_and_no_fuse_ab_split`:**
   Compile `scenes/smoke_fuse_dag.loft` (`Graph::file`) twice using `with_no_fuse`:
   - **Fused (`with_no_fuse(false, || compile(&src, &[]))`):**
     - Assert `program.passes.len() == 4`:
       - Pass 0: `render_beauty` (`Compute`)
       - Pass 1: fused head `[exposure_stage, grade_stage]` (`Compute`, WGSL contains BOTH `exposure_stage(` and `grade_stage(`, writes `__fuse_post_chain_base`)
       - Pass 2: opaque `halation_stage` (`Compute`, reads `__fuse_post_chain_base`, writes `__fuse_post_chain_halo`)
       - Pass 3: fused tail `[CombineAdd, lut_stage, optics_stage]` (`FullScreen` to `Swapchain`, `targets: None`, WGSL contains `lut_stage(` and `optics_stage(` and `@fragment`)
     - Lower to `Bundle` via `bundle::lower(&program, &compiled, (128, 128), ...)` → assert `Ok`!
     - Assert ONLY 2 transient `__fuse_*` textures exist in `program.passes` targets (`__fuse_post_chain_base` and `__fuse_post_chain_halo`) — ZERO textures allocated for the fused SSA intermediates (`t0`, `sum`, `t_lut`)!
   - **Unfused (`with_no_fuse(true, || compile(&src, &[]))`):**
     - Assert `program.passes.len() == 7` (`render_beauty` + 6 unfused stages)!
     - Assert pass 6 still presents to `Swapchain` via `FullScreen`!
     - Lower to `Bundle` via `bundle::lower(&program, &compiled, (128, 128), ...)` → assert `Ok`!

4. **`fuse_compute_policy_on_swapchain_rejected_e520`:**
   Inline scene with `fuse bad @compute { Swapchain = Beauty |> post::exposure_stage }` → assert `compile` fails with `Code::E520` (Swapchain cannot be written via `@compute`).

5. **`fuse_over_color_hdr_stock_store`:**
   Inline scene writing `ColorHdr` then running `fuse post { Swapchain = ColorHdr |> post::exposure_stage |> post::optics_stage }` → assert compiles into 1 fused `@fragment` pass reading `FrameView::HdrSample` and writing `Swapchain`, and lowers cleanly to a `Bundle`!

6. **`smoke_v2_ergonomics_compiles_and_lowers`:**
   Load `scenes/smoke_v2_ergonomics.loft` via `Graph::file`, run `loft_passes::compile(&src, &[])` + `bundle::lower(&program, &compiled, (64, 64), ...)` → assert `Ok`!

---

## 5. Exact LOC & Integration Checklist

| File | Worker | Est. `+LOC` (`scc` Code) | Notes |
|---|---:|---:|---|
| `crates/loft-passes/src/naga_fuse.rs` | W3-4 | +25 | `set_no_fuse`, `with_no_fuse`, `effective_global_policy`, `synthesize_single_stage` |
| `crates/loft-passes/src/frame_pass.rs` | W3-4 | +210 | `FusePass::{classify, lower_all}`, topological interleaving, barrier-only transient targets, opaque `@compute` compaction |
| `crates/loft-passes/src/pipeline/schedule.rs` | W3-4 | +25 | `Step::Fuse`, `has_graph_res`, `generic_frame`, `--det-only`, `available` tracking |
| `crates/loft-passes/src/pipeline/lower_passes.rs` | W3-4 | +15 | Multi-pass `Step::Fuse` emission into `shader_modules` & `passes` |
| `crates/loft-cli/src/lib.rs` | W3-4 | +5 | `pub fn bool_flag` |
| `crates/loft-cli/src/main.rs` | W3-4 | +8 | Global `--no-fuse` flag + `LOFT_NO_FUSE=1` sibling propagation + `HELP` |
| **Total Core `src/`** | **W3-4** | **~+288** | **Well under `≤ +350` W3-4 cap (`≤ +400` total cap)** |
| `scenes/smoke_fuse_dag.{loft,wgsl}` + `scenes/smoke_v2_ergonomics.loft` | W3-5 | 0 | End-to-end smoke & A/B fusion proof scenes |
| `crates/loft-check/tests/wave2_3_ergonomics.rs` + `crates/loft-passes/tests/use_wgsl_and_fuse.rs` | W3-6 | 0 | Full Wave 2+3 soundness, ergonomics & fusion test suites |

### Post-Wave Single Integration Verification Commands (Integrator Only — Workers Run Under `LOFT_NO_COMPILE=1`)
1. `CARGO_BUILD_JOBS=2 tools/dev.sh check --workspace`
2. `CARGO_BUILD_JOBS=2 tools/dev.sh test loft-check --test wave2_3_ergonomics`
3. `CARGO_BUILD_JOBS=2 tools/dev.sh test loft-passes --test naga_fuse --test use_wgsl_and_fuse`
4. `tools/gpu_lock.sh target/lab/loft render scenes/smoke_fuse_dag.loft --out /tmp/fuse_on.png --size 512x512`
5. `tools/gpu_lock.sh target/lab/loft render --no-fuse scenes/smoke_fuse_dag.loft --out /tmp/fuse_off.png --size 512x512` (verify pixel parity + 4 vs 7 passes!)
6. `tools/check.sh static` + `scc crates/*/src/` (verify Rust core `≤ 24,118 / 25,500`!).
