# Wave 3 Frontend Handoff — Token Multipliers & `|>` DAG Syntax (`W3-1`, `W3-2`, `W3-3`)

**Author:** Neon Chief Architect E (Wave 3 Frontend Token Multipliers & `|>` DAG Syntax)  
**Date:** 2026-12-21  
**Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework`  
**Branch / Base:** `feat/loft-v2-ir-rework` @ `8536f3ab` (Wave 2B 100% green; `Rust core = 23,718 / 25,500`, headroom = `1,782` `scc` Code)  
**Mode:** `LOFT_NO_COMPILE=1` — 3 parallel `Gemini Helium (High)` workers (**W3-1**, **W3-2**, **W3-3**), 100% disjoint file ownership, zero `cargo`/`rustc`/`tools/dev.sh` invocations during worker lanes; single downstream integration compile after all 6 Wave 3 lanes (W3-1..W3-6) land.  
**Combined Core LOC Budget (W3-1 + W3-2 + W3-3):** **`≤ +650` `scc` Code** (target **`~+580–+635` `scc` Code**, keeping total Wave 3 W3-1..W3-6 strictly `≤ +1,100` so `Rust core ≤ 24,900 / 25,500`).

---

## 1. Forensic HEAD Audit (`8536f3ab`) — Already Present vs. Genuinely Missing

Every requested Wave 3 frontend feature was audited directly against HEAD `8536f3ab` across `loft-parse`, `loft-check`, `loft-eval`, `loft-emit`, `loft-passes`, and `docs/spec/loft.lark`. **Workers MUST NOT re-implement items already present on HEAD.**

| Feature | Status on HEAD `8536f3ab` | Evidence on HEAD | Actual Remaining Gap (Wave 3 Scope) |
|---|---|---|---|
| **`p3(...)@Space`, `v3(...)@Space`** | **ALREADY PRESENT & TESTED** | `parser.rs:1671-1679`, `loft.lark:169`, `check.rs:1296-1305`, `eval.rs:583-586`, `emit.rs:369`, `naga_ir/lower.rs:373-378`, `ergonomics.rs:42-94,152-182` | Only `d3(...)@Space` and `n3(...)@Space` are missing from `parser.rs:1671` & `loft.lark:169`! (`check`/`eval`/`emit`/`naga_ir` **already** handle `Geo::Dir`/`Geo::Norm` with auto-`normalize`!) |
| **`match` expressions & arms** | **ALREADY PRESENT & TESTED** | `ast.rs:483-490` (`MatchCases`), `parser.rs:1572-1600`, `loft.lark:171,176`, `check.rs:1309-1339`, `eval.rs:495-527`, `ad.rs:88`, `emit.rs:284-298`, `naga_ir/lower.rs:390-405` (`Statement::Switch`), `ergonomics.rs:35-182` | **COMPLETE.** Zero new work needed. |
| **`if` over `emit` in `build`** | **ALREADY PRESENT & TESTED** | `parser.rs:1400,1468`, `check.rs:956`, `eval.rs:357`, `ergonomics.rs:47-84` | **COMPLETE.** Zero new work needed. |
| **GPU `struct` constructors & returns** | **PARTIAL (broken in `emit.rs`)** | `check.rs:1399-1410`, `eval.rs:597`, `naga_ir/lower.rs:535` already allow GPU `struct` construction via `Foo(a: 1, b: 2)`. | **(1)** `emit.rs::call_expr` does NOT emit `loft_type_Foo(...)` or bind named/default/spread struct args; **(2)** `emit_kind_module`/`bounds_module`/`template_module` do NOT emit `struct loft_type_Foo { ... }` definitions (only `kernel_module` does!); **(3)** Brace sugar `LookCfg { a: 1, b: 2 }` does not parse yet. |
| **Named/default args on GPU `fn`s** | **BLOCKED IN `check.rs` & `emit.rs`** | `naga_ir/lower.rs:537` & `eval.rs:634` already bind named/default args via `bind_arguments`. | `check.rs:1417` rejects named args on non-`comptime` fns with `E405`, and `emit.rs:413` passes args positionally instead of via `bind_arguments`. |
| **`[T; N]` type sugar & `const` / runtime array literals** | **MISSING** | `TyExpr::Array` & `Ty::Array` exist (`ast.rs:550,623`), `array[T, N]` parses (`parser.rs:157`), `emit.rs:37` & `naga_ir/types.rs:62` lower `Ty::Array`. | **(1)** `[T; N]` type syntax does not parse (`parser.rs:166` only parses `[Kind]`); **(2)** `[e0, ...]` rejects len `1` or `> 4` and rejects non-float elements (`[1u, 2u, 3u]`, `[rgb(1), rgb(2)]`) and fails contextual coercion into `Ty::Array(T, N)`; **(3)** `eval.rs` has no runtime array representation or mutable index assign; **(4)** `defaults.rs::eval_meta` cannot index `const` arrays in `build for`/`build if`; **(5)** `naga_ir/lower.rs` dynamic indexing of a value/`const` array needs local temp spill for Naga 30 validation. |
| **Grouped `param` structs (`param look: LookCfg = LookCfg { ... }`)** | **MISSING** | Scalar `param x: f = ...` uses `Item::Const { comptime: true }` + `Prog::continuous_params()` (`prog.rs:116`) → `loft_params[3 + i].x`. | Need `Prog::param_slots()` / `struct_param_slots()` / `struct_param_field()`, field-type validation in `check.rs`, dotted override lookup (`look.exposure`) in `eval.rs`, and `loft_params` field/whole-struct lowering in `emit.rs` + `naga_ir/lower.rs`. |
| **`with_normal(n2, bsdf)` lobe combinator** | **MISSING** | Stdlib currently duplicates 3 lobes (`ggx_bump`, `coat_bump`, `sheen_bump` in `stdlib/materials/bsdf.loft:157,185`). | Add `with_normal(n2, bsdf) -> Bsdf` across `check.rs`, `eval.rs` (`Layer::WithNormal`), `material_shape.rs` (`Shape.lobe_normals` + `Shape.normals`), `emit.rs`, and `emit/lighting.rs`. |
| **Parameterized imported `schedule`s `E505 duplicate cull` fix** | **BUG PRESENT IN `defaults.rs`** | `defaults.rs:70-89, 146-164` | **(1)** `template_present` at `defaults.rs:71` requires `p.call_site.is_some()`, so a schedule combining an imported parameterized schedule (`pass cull`, `pass shade`) with a local `pass present writes [Swapchain]` (or `fuse -> Swapchain`) gets `stdlib/engines/realtime.loft` appended → duplicate `pass cull` (`E505`); **(2)** `stock_bundle` doesn't check inside `repeat`; **(3)** implicit recipe append at `defaults.rs:84` deduplicates `orbit` but NOT already-provided resource pass labels (`cull`, `classify`, `present`); **(4)** calling the same parameterized schedule twice (e.g. `blur(A, B); blur(B, C)`) produces identical pass labels → `E505 duplicate pass`. |
| **`|>` DAG fusion block (`fuse [tile\|compute\|no_fuse] { ... }`)** | **MISSING IN FRONTEND** | `crates/loft-passes/src/naga_fuse.rs` (Wave 2B) is already complete & tested; `lex.rs:20,54,59` already lexes `|>` with line continuation. | Add `FuseBlock` / `FuseStmt` / `FuseStage` / `FuseInput` / `FusePolicyHint` on `PassDecl.fuse`, parser + `loft.lark`, `scope.rs` symbol rewriting, `defaults.rs` param substitution, `source.rs::compute_only`, and `check.rs` validation. |

---

## 2. Canonical Cross-Team Contracts (Coordinate Verbatim with Neon F / W3-4)

### 2.1 Zero-Blast-Radius Enum Strategy (Mandatory under `wildcard_enum_match_arm = "deny"`)

Because `Cargo.toml` denies `clippy::wildcard_enum_match_arm`, every new variant in `Item`, `Stmt`, `ExprKind`, `TyExpr`, `Ty`, `ScheduleItem`, or `Val<S>` forces edits across 10–27 files. This design adds **ZERO** variants to `Item`, `Stmt`, `ExprKind`, `TyExpr`, `Ty`, `ScheduleItem`, and `Val<S>`:

- **`fuse { ... }`** lives on `PassDecl` as `#[serde(skip_serializing_if = "Option::is_none")] pub fuse: Option<Box<FuseBlock>>` (identical to `PassDecl.repeat: Option<Box<RepeatDecl>>` — only **3** AST `PassDecl { ... }` struct literals exist in the entire workspace: `parser.rs:571`, `parser.rs:599`, `defaults.rs:76`).
- **`[e0, e1, ...]`** uses `ExprKind::Ctor { ty: TyExpr::Array(Box::new(TyExpr::Name(Ident { name: BRACKET_ARRAY.into(), span })), args.len() as u32, span), args }` with `pub const BRACKET_ARRAY: &str = "#bracket";` in `ast.rs`.
- **`LookCfg { a: 1, b: 2 }`** lowers in `parser.rs` to existing `ExprKind::Call { callee: LookCfg, args }` with named/spread `Arg`s.
- **Runtime arrays in `loft-eval`** reuse `Val::Row(ARRAY_TABLE, row)` inside `Eval.records: Vec<Vec<Val<S>>>` (`const ARRAY_TABLE: usize = usize::MAX - 1;`), avoiding any change to `crates/loft-passes/src/bundle.rs:183` or `crates/loft-eval/src/lip.rs:235`.
- **`with_normal`** adds 1 variant `Layer::WithNormal(Vec<Layer<S>>, Vec<S>)` in `eval.rs` (only 1 exhaustive match site workspace-wide: `eval.rs:891`).

### 2.2 Exact `FuseBlock` / `FuseStmt` AST Contract (`crates/loft-parse/src/ast.rs` — Verbatim for Neon F / W3-4)

**W3-1 MUST define these exact public types in `crates/loft-parse/src/ast.rs` verbatim, and Neon F's W3-4 (`crates/loft-passes/src/pipeline/schedule.rs` + `naga_fuse` wiring) MUST consume them verbatim:**

```rust
/// Execution policy hint authored on a `fuse` block or an individual `|>` stage.
/// Maps 1-to-1 to `loft_passes::naga_fuse::FusePolicy`.
#[derive(serde::Serialize, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum FusePolicyHint {
    #[default]
    Auto,
    Tile,
    Compute,
    NoFuse,
}

/// Source operand feeding a `|>` pipeline statement inside a `fuse` block.
/// - `Target(id)`: a single target, frame texture, or earlier `let` binding in this `fuse` block.
/// - `Add(ids)`: additive skip-connection combine (`base + halo`, len >= 2), mapping 1-to-1
///   to left-folded `naga_fuse::FuseStageKind::CombineAdd` nodes.
#[derive(serde::Serialize, Clone, Debug)]
pub enum FuseInput {
    Target(Ident),
    Add(Vec<Ident>),
}

/// One `|> [@tile|@compute|@no_fuse] callee[(args)]` stage in a `FuseStmt`.
/// `callee` is already resolved by `loft_check::source::scope` (either a `loft_m_*::fn` WGSL
/// import key or a linked `.loft` function key). `args` are the extra arguments after the
/// implicit piped pixel value (may include another target/binding `Ident` for 2-pixel stages,
/// or scalar/struct/param expressions).
#[derive(serde::Serialize, Clone, Debug)]
pub struct FuseStage {
    pub callee: Ident,
    pub args: Vec<Arg>,
    pub policy: FusePolicyHint,
    pub span: Span,
}

/// One DAG statement inside `fuse [policy] [-> Output] { ... }`:
/// - `let base = Beauty |> grade::apply(look.exposure)`  -> `bind: Some("base")`
/// - `base + halo |> opt::opendrt(100.0, look.contrast)` -> `bind: None` (final sink statement)
/// - `Swapchain = base + halo |> opt::opendrt(...)`      -> sets `FuseBlock.output = Some("Swapchain")`, `bind: None`
#[derive(serde::Serialize, Clone, Debug)]
pub struct FuseStmt {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub bind: Option<Ident>,
    pub input: FuseInput,
    pub stages: Vec<FuseStage>,
    pub span: Span,
}

/// A `|>` DAG fusion block inside a schedule, stored in `PassDecl.fuse: Option<Box<FuseBlock>>`.
/// `PassDecl.clock`, `PassDecl.trigger`, `PassDecl.determinism`, and `PassDecl.call_site` carry
/// the block's `on load|dirty|every`, `nondet(...)`, and schedule-function call-site metadata.
/// When `output` is `None`, W3-4 lowers the sink to `"Swapchain"`.
#[derive(serde::Serialize, Clone, Debug)]
pub struct FuseBlock {
    pub policy: FusePolicyHint,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub output: Option<Ident>,
    pub stmts: Vec<FuseStmt>,
    pub span: Span,
}
```

**Mapping Table for Neon F (W3-4) — `FuseBlock` → `naga_fuse::FuseNode`:**
1. `FuseBlock.policy` / `FuseStage.policy` → `naga_fuse::FusePolicy::{Auto, Tile, Compute, NoFuse}`.
2. `FuseBlock.output` → sink target name (`output.as_ref().map_or("Swapchain", |i| i.name.as_str())`), `is_swapchain = (sink == "Swapchain")`.
3. For each `stmt` in `fuse.stmts` (with `is_last = i + 1 == fuse.stmts.len()`):
   - If `stmt.input` is `FuseInput::Add(ids)` (len `>= 2`): emit `ids.len() - 1` synthetic `FuseStageKind::CombineAdd` nodes folding `ids[0] + ids[1]`, `+ ids[2]`, ... into synthetic temp names (`#fuse_add_{i}_{k}`), or directly into `bind`/`sink` if `stmt.stages.is_empty()`.
   - For each `(j, stage)` in `stmt.stages.iter().enumerate()`:
     - `inputs`: `[current_pipe_var]` + any `Arg` whose `ExprKind::Name(n)` names a `Target`, `Input::Texture`, `Bake`, stock target (`ColorHdr`/`Vis64`/`DepthBuf`), or earlier `let` binding in the same `FuseBlock` (preserving `naga_fuse`'s `pixel_arity: 1..=2`).
     - `output`: if `j + 1 < stmt.stages.len()`, synthetic temp `#fuse_{pass_label}_{i}_{j}`; else `stmt.bind` name (for intermediate `let`) or `FuseBlock` sink target (for the final statement).
     - `kind`: `FuseStageKind::Pointwise { fn_name }` where `callee` resolves to either a `use wgsl` module function (`p.wgsl_uses` + `naga_link`) or a `.loft` `fn` lowered via `loft_emit::naga_ir::lower_fn_module`.
     - `call_site`: `stage.span` (fed directly into `LinkedSpanTable::intern`).
4. `PassDecl.label` is `"fuse_{file}_{lo}"` (and disambiguated by `defaults.rs` inside `build for` or repeated schedule-function calls).

### 2.3 Exact Grouped `param` Struct Contract (`crates/loft-check/src/prog.rs` — For Neon F / W3-4)

**W3-2 MUST expose these exact methods on `Prog<'a>` in `crates/loft-check/src/prog.rs`** while keeping existing `continuous_params()`, `param_slot()`, and `param_word()` 100% backward-compatible:

```rust
/// One uniform `vec4<f32>` slot in `loft_params` (starting at slot 3, after sun/zenith/horizon).
/// Scalar `param x: f = ...` has `field: None, width: 1`.
/// Struct `param look: LookCfg = ...` expands to one `ParamField` per struct column in declaration order,
/// with `full_name == "{const_name}.{field_name}"` and `width` in `1..=4` (f32 / vec2f / vec3f / vec4f).
#[derive(Clone, Debug)]
pub struct ParamField<'a> {
    pub full_name: String,
    pub const_name: &'a str,
    pub field: Option<&'a RowField>,
    pub decl: &'a ConstDecl,
    pub slot: usize,
    pub width: u8,
}

impl<'a> Prog<'a> {
    /// Deterministic BTreeMap-ordered list of all live `loft_params` slots (scalar `f` + struct `param` fields).
    /// When a program has only scalar `f` params, slots are identical to `3 + i` from `continuous_params()`.
    pub fn param_slots(&self) -> Vec<ParamField<'a>> { ... }

    /// Slot index for a scalar param (`"exposure"`) or dotted struct param field (`"look.exposure"`).
    pub fn param_slot(&self, name: &str) -> Option<usize> { ... }

    /// If `name` is a struct `param`, returns `(struct_name, Vec<(slot, width)>)` in field declaration order.
    pub fn struct_param_slots(&self, name: &str) -> Option<(&'a str, Vec<(usize, u8)>)> { ... }

    /// If `const_name` is a struct `param` with column `field_name`, returns `(slot, width)`.
    pub fn struct_param_field(&self, const_name: &str, field_name: &str) -> Option<(usize, u8)> { ... }
}
```

> **Note for Neon F (W3-4):** `Prog::continuous_params()` remains untouched so `loft-passes` compiles immediately. In W3-4, updating `pipeline/stage0.rs:110` (`evaluate_rows`), `lib.rs:140` (`reflect_params`), and `pipeline/mod.rs:46` (`param_key`/`apply_overrides`/`check_scene`) to iterate `p.param_slots()` unlocks full runtime `--live look.exposure=0.3` / `POST /param` packing in ~25 LOC.

---

## 3. Non-Negotiable Rules & Disjoint File Ownership Matrix

### 3.1 Global Invariants (ALL Workers W3-1..W3-3 MUST Obey)
1. **`LOFT_NO_COMPILE=1`:** Do NOT run `cargo`, `rustc`, `tools/dev.sh`, or `tools/check.sh`. Read all relevant files upfront and write 100% compiler-ready Rust in one coherent pass.
2. **Workspace Lints (`Cargo.toml` + `tools/check_core_words.sh`):**
   - `#![deny(clippy::wildcard_enum_match_arm)]` — NEVER write `_ =>` on ANY enum!
   - `#![deny(unsafe_code)]` — ZERO `unsafe`.
   - Zero `dbg!`, `todo!`, `unimplemented!`, zero unused imports/vars/muts.
   - **NEVER** use `.replace(` anywhere in `crates/loft-emit/src/` (except `provenance.rs`) — `tools/check_core_words.sh` fails CI if `.replace(` appears!
   - Keep `docs/spec/loft.lark` 100% valid Lark / `llguidance` CFG syntax (`tools/check_loft_grammar.py`).
3. **Soundness Red Lines (`PHILOSOPHY.md` §6):**
   - NEVER weaken `@Space` checks, Lipschitz/interval bounds (`lip.rs`, `eval.rs`), AD C¹ checks (`ad.rs`), `Det` checks (`E504`), or `refine.rs`.
   - Keep `crates/loft-eval/src/refine.rs` **100% UNTOUCHED**.
   - **NEVER TOUCH `crates/loft-passes/src/cache.rs`** (dirty on `main`!) or ANY file under `crates/loft-passes/` (owned by Neon F).
4. **Compact Idiomatic Style:** Match the dense idiomatic style of `defaults.rs` / `eval.rs` / `emit.rs` / `naga_ir/lower.rs` (~75–90 chars/line, concise helpers) so total net additions across W3-1..W3-3 stay strictly **`≤ +650` `scc` Code**.

### 3.2 Disjoint File Ownership Table (Zero Overlap Verified)

| Worker | Exclusive Owned Files (Write Set) | Net `scc` Code Budget |
|---|---|---:|
| **W3-1** | **EDIT:** `crates/loft-parse/src/{ast.rs, parser.rs}`, `docs/spec/loft.lark` *(inspect `lex.rs` — 0 edits needed)*<br>**CREATE:** `crates/loft-parse/tests/wave3_syntax.rs` | **`≤ +160`** *(target `+145`)* |
| **W3-2** | **EDIT:** `crates/loft-check/src/{check.rs, defaults.rs, prog.rs, source.rs, source/scope.rs}` *(inspect `infer.rs` — 0 edits needed)*, `crates/loft-eval/src/{eval.rs, ad.rs}` *(inspect `lip.rs` — 0 edits needed; NEVER touch `refine.rs`!)*<br>**CREATE:** `crates/loft-eval/tests/wave3_eval.rs` | **`≤ +310`** *(target `+305`)* |
| **W3-3** | **EDIT:** `crates/loft-emit/src/{emit.rs, material_shape.rs, emit/lighting.rs, naga_ir/lower.rs, naga_ir/types.rs}` *(inspect `emit/surface.rs` — 0 edits needed)*<br>**CREATE:** `crates/loft-emit/tests/wave3_emit.rs` | **`≤ +190`** *(target `+185`)* |
| **Combined** | **Zero overlap across W3-1/W3-2/W3-3, zero overlap with Neon F (`loft-passes`) or `cache.rs`** | **`≤ +650`** *(target `+635`)* |

---

## 4. Worker W3-1 Specification — `loft-parse` & `docs/spec/loft.lark` (`Budget ≤ +160 scc Code`)

### 4.1 `crates/loft-parse/src/ast.rs` (~+32 `scc` Code)

1. **Add `BRACKET_ARRAY` constant** near `SHAPE_TRACE` (`ast.rs:285`):
   ```rust
   pub const BRACKET_ARRAY: &str = "#bracket";
   ```
2. **Add the exact `FuseBlock` AST structs from §2.2 verbatim** right after `RepeatDecl` (`ast.rs:362`):
   - `FusePolicyHint` (`Auto`, `Tile`, `Compute`, `NoFuse`)
   - `FuseInput` (`Target(Ident)`, `Add(Vec<Ident>)`)
   - `FuseStage` (`callee: Ident`, `args: Vec<Arg>`, `policy: FusePolicyHint`, `span: Span`)
   - `FuseStmt` (`bind: Option<Ident>`, `input: FuseInput`, `stages: Vec<FuseStage>`, `span: Span`)
   - `FuseBlock` (`policy: FusePolicyHint`, `output: Option<Ident>`, `stmts: Vec<FuseStmt>`, `span: Span`)
3. **Add `fuse` field to `PassDecl` (`ast.rs:372`):**
   ```rust
   #[serde(skip_serializing_if = "Option::is_none")] pub fuse: Option<Box<FuseBlock>>,
   ```
   *(Keep all other `PassDecl` fields, derives, and `impl PassDecl` methods identical!)*

### 4.2 `crates/loft-parse/src/parser.rs` (~+113 `scc` Code)

1. **`[T; N]` array type sugar (`parser.rs:166-170`):**
   Replace the `[` branch in `fn ty(&mut self)`:
   ```rust
   if self.eat("[") {
       let inner = self.ty()?;
       if self.eat(";") {
           let count = self.integer()?;
           let end = self.cur().span;
           self.expect("]")?;
           return Ok(TyExpr::Array(Box::new(inner), count, span.to(end)));
       }
       self.expect("]")?;
       return match inner {
           TyExpr::Name(t) => Ok(TyExpr::Table(t)),
           TyExpr::Array(..) | TyExpr::Geo(..) | TyExpr::Xform(..) | TyExpr::Field(_) | TyExpr::Frame(_) | TyExpr::Table(_) =>
               Err(diag(Code::E001, span, "expected a kind/struct name for table type `[K]` or `; N]` for array type", "write `[Kind]` or `[f; 4]`")),
       };
   }
   ```
   *Sanity check:* `[Kind]` parses `inner = TyExpr::Name(Kind)` (`TYPE_ALIASES` only rewrites lowercase aliases `f`/`u`/`i`/`v2`/`rgb`/`v3`/`v4`, never uppercase `Kind`/`Struct`), then sees `]`, returning `TyExpr::Table(Kind)` — 100% backward-compatible! `[f; 4]`, `[u; 6]`, `[rgb; 8]`, `[[f; 4]; 2]` all parse to `TyExpr::Array(...)`!

2. **Arbitrary-length `[e0, e1, ...]` bracket literals (`parser.rs:1653-1662`):**
   Replace the `[` branch in `fn primary(&mut self)`:
   ```rust
   if self.eat("[") {
       let args = self.list("]", false)?;
       let end = self.tokens[self.at - 1].span;
       if self.eat("@") {
           return Ok(self.node(span.to(self.cur().span), ExprKind::Ctor { ty: TyExpr::Geo(Geo::Pt, self.space()?), args }));
       }
       if args.is_empty() { return self.err("at least one array or vector element"); }
       if let Some(arg) = args.iter().find(|a| a.name.is_some()) {
           return Err(diag(Code::E001, arg.value.span, "bracket literal elements must be positional", "remove the label"));
       }
       let count = u32::try_from(args.len()).map_err(|_| diag(Code::E001, span, "array literal too large", "use fewer elements"))?;
       let arr_ty = TyExpr::Array(Box::new(ty(BRACKET_ARRAY, span)), count, span.to(end));
       return Ok(self.node(span.to(end), ExprKind::Ctor { ty: arr_ty, args }));
   }
   ```
   *Note:* Update the `@` branch span cleanly: capture `let space = self.space()?;` first, then `span.to(space.span)`.

3. **Complete `p3`/`v3`/`d3`/`n3(...)@Space` constructors (`parser.rs:1671-1679`):**
   Extend line `1671`:
   ```rust
   if matches!(n.name.as_str(), "p3" | "v3" | "d3" | "n3") && self.eat("@") {
       if args.is_empty() || args.iter().any(|arg| arg.name.is_some()) {
           return self.err("positional point or vector components");
       }
       let mut space = self.space()?;
       space.var |= self.maps.contains(&space.name);
       let geo = match n.name.as_str() {
           "p3" => Geo::Pt, "v3" => Geo::Vec, "d3" => Geo::Dir, _ => Geo::Norm,
       };
       return Ok(self.node(span.to(space.span), ExprKind::Ctor { ty: TyExpr::Geo(geo, space), args }));
   }
   ```

4. **Struct literal brace sugar `LookCfg { field: val, ..spread }` (`parser.rs` in `primary()` right after `if self.is("(")` at line `1701`):**
   - Helper `fn looks_like_struct_lit(&self) -> bool`:
     Returns `true` iff `self.is("{")` AND `self.before_block.is_none()` AND skipping `;` (newline virtual seps) past `{`, the next token is `"}"` OR `".."` OR (`Kind::Word` followed by `":"`).
   - Also guard that the last segment of `n.name` (`n.name.rsplit("::").next().unwrap_or("")`) starts with an ASCII uppercase letter (`u8::is_ascii_uppercase`) so lowercase locals/blocks NEVER trigger struct literal parsing.
   - When triggered:
     ```rust
     if n.name.rsplit("::").next().is_some_and(|s| s.as_bytes().first().is_some_and(u8::is_ascii_uppercase))
         && self.looks_like_struct_lit()
     {
         self.expect("{")?;
         let fields = self.struct_brace_fields()?;
         let end = self.tokens[self.at - 1].span;
         let args = fields.into_iter().map(|(label, value)| Arg { name: Some(label), value }).collect();
         return Ok(self.node(span.to(end), ExprKind::Call { callee: n, args }));
     }
     ```
   - `fn struct_brace_fields(&mut self) -> Res<Vec<(Ident, Expr)>>`: identical to `self.fields("}")` EXCEPT it also accepts `..expr` trailing spreads (like `self.fields(")")`), i.e. refactor `fields(&mut self, end: &str)` to `fields_with_spread(&mut self, end: &str, allow_spread: bool)` so `fields(")")` calls `( ")", true )`, `fields("}")` calls `( "}", false )`, and struct brace literals call `( "}", true )`! Zero code duplication!
   - *Verify:* `param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }` parses `Item::Const` with `comptime: true`, `ty: Some(TyExpr::Name("LookCfg"))`, `value: ExprKind::Call { callee: "LookCfg", args: [exposure: 0.15, contrast: 1.18] }`! And `LookCfg {}` (all-default struct) also works!

5. **`fuse [tile|compute|no_fuse] [-> Target] [nondet(...)] [on trigger] { ... }` in `schedule_item` (`parser.rs:530-600`):**
   - Update BOTH existing `PassDecl { ... }` literals in `parser.rs` (`repeat` at line `571` and normal pass at line `599`) to include `fuse: None`.
   - Add `if self.eat("fuse") { return self.parse_fuse(start); }` right after `if self.eat("repeat") { ... }` in `schedule_item()`.
   - Exact `parse_fuse_policy(&mut self) -> Res<FusePolicyHint>`:
     ```rust
     fn parse_fuse_policy(&mut self, allow_bare: bool) -> Res<FusePolicyHint> {
         let has_at = self.eat("@");
         if !has_at && !allow_bare { return Ok(FusePolicyHint::Auto); }
         let policy = match self.cur().text {
             "tile" => { self.pop(); FusePolicyHint::Tile }
             "compute" => { self.pop(); FusePolicyHint::Compute }
             "no_fuse" => { self.pop(); FusePolicyHint::NoFuse }
             _ if has_at => return self.err("`tile`, `compute`, or `no_fuse` after `@`"),
             _ => FusePolicyHint::Auto,
         };
         Ok(policy)
     }
     ```
   - Exact `parse_fuse(&mut self, start: Span) -> Res<ScheduleItem>`:
     1. `let policy = self.parse_fuse_policy(true)?;` (accepts `fuse { ... }`, `fuse tile { ... }`, `fuse compute { ... }`, `fuse no_fuse { ... }`, AND `fuse @tile { ... }`).
     2. `let mut output = if self.eat("->") { Some(self.reference()?) } else { None };`
     3. Optional `nondet(...)` (`let mut determinism = if self.is("nondet") { Some(self.parse_determinism()?) } else { None };`).
     4. Optional `on ...` trigger (`let mut trig = None; self.eat_trigger(&mut trig)?;`).
     5. If `determinism.is_none() && self.is("nondet")`, parse it; allow header newlines via `self.skip_header_newlines();`.
     6. `self.expect("{")?; self.seps();`
     7. Loop `while !self.eat("}")`:
        - Parse `stmt_start = self.cur().span;`.
        - Check binding / explicit sink assignment:
          - If `self.eat("let")`: `let bind = Some(self.ident()?); self.expect("=")?;`
          - Else if `self.peek_is(1, "=")` (e.g. `Swapchain = base + halo |> opendrt(...)`):
            - `let sink = self.ident()?; self.expect("=")?;`
            - If `output.replace(sink.clone()).is_some()`: return `Err(diag(Code::E011, sink.span, "duplicate output target in fuse block", "specify the sink target once via `-> Target` or final assignment"))`.
            - `bind = None`.
          - Else: `bind = None`.
        - Parse `input: FuseInput`:
          - Allow optional outer parens `let paren = self.eat("(");`
          - `let first = self.reference()?;`
          - If `self.eat("+")`:
            - `let mut ids = vec![first, self.reference()?];`
            - `while self.eat("+") { ids.push(self.reference()?); }`
            - `FuseInput::Add(ids)`
          - Else: `FuseInput::Target(first)`
          - If `paren { self.expect(")")?; }`
        - Parse stages `let mut stages = vec![];`:
          - `while self.eat("|>")`:
            - `let st_start = self.cur().span;`
            - `let st_policy = self.parse_fuse_policy(false)?;` (optional `@tile`/`@compute`/`@no_fuse` on individual stage)
            - `let callee = self.reference()?;`
            - `let args = if self.is("(") { self.expect("(")?; self.list(")", true)? } else { vec![] };`
            - `let st_end = self.tokens[self.at - 1].span;`
            - `stages.push(FuseStage { callee, args, policy: st_policy, span: st_start.to(st_end) });`
        - Push `FuseStmt { bind, input, stages, span: stmt_start.to(self.tokens[self.at - 1].span) }`.
        - `self.end()?;`
     8. Optional trailing `self.eat_trigger(&mut trig)?;`, split `(clock, trigger) = Self::split_trigger(trig);`.
     9. `let span = start.to(self.tokens[self.at - 1].span);`
     10. Return:
         ```rust
         Ok(ScheduleItem::Pass(PassDecl {
             label: named(&format!("fuse_{}_{}", start.file, start.lo), start),
             verb: named("fuse", start),
             call_site: None, args: vec![], body: vec![], resources: None,
             clock, trigger, determinism, repeat: None,
             fuse: Some(Box::new(FuseBlock { policy, output, stmts, span })),
         }))
         ```

### 4.3 `docs/spec/loft.lark` (~+16 lines, Lark / `llguidance` compatible)

Update ONLY these exact rules in `docs/spec/loft.lark`:
1. **`sched_stmt` (line `90`):** Add `| sched_fuse` and define:
   ```lark
   sched_fuse: "fuse" ("@"? FUSE_POLICY)? ("->" name_ref)? (_NL? det_clause)? (_NL? step_clock)? (_NL? det_clause)? _NL? "{" _NL* (fuse_stmt (_sep fuse_stmt)* _sep?)? "}" step_clock?
   FUSE_POLICY: "tile" | "compute" | "no_fuse"
   fuse_stmt: ("let" LIDENT "=" | IDENT "=")? fuse_input ("|>" fuse_stage)*
   fuse_input: "(" name_ref ("+" name_ref)* ")" | name_ref ("+" name_ref)*
   fuse_stage: ("@" FUSE_POLICY)? name_ref ("(" call_args? ")")?
   ```
   *(Check `llguidance`: `FUSE_POLICY` is a simple string union terminal; check that `LIDENT` / `IDENT` don't conflict with `FUSE_POLICY` priority — in Lark, inline literal alternatives `("tile" | "compute" | "no_fuse")` are safer than a named `FUSE_POLICY` terminal because named terminals can shadow `LIDENT` globally! **USE INLINE LITERALS `("tile" | "compute" | "no_fuse")`**, NOT a top-level `FUSE_POLICY` terminal!)*
2. **`type_expr` (line `115`):** Add `| "[" type_expr ";" INT "]"` right alongside `| "[" kind_ref "]"`.
3. **`primary` (line `169`):**
   - Change `("v3" | "p3") "(" expr_list ")" "@" name_ref` → `("v3" | "p3" | "d3" | "n3") "(" expr_list ")" "@" name_ref`.
   - Add struct brace literal: `| kind_ref "{" field_inits_spread? "}"` (with `field_inits_spread: (_NL? (field_init | record_spread) (("," | _sep) (field_init | record_spread))* ("," | _sep)?)?`, reusing existing `kind_ref`, `field_init`, `record_spread`).

### 4.4 W3-1 Unit Tests (`crates/loft-parse/tests/wave3_syntax.rs`)
Add focused parser tests verifying:
1. `d3(1, 0, 0)@World`, `n3(raw)@Local`, `p3(x)@Space`, `v3(x)@Space`.
2. `[f; 4]`, `[u; 6]`, `[rgb; 3]`, `[[f; 2]; 3]` vs `[Kind]` table type preservation.
3. `[1.0]`, `[1, 2, 3, 4, 5, 6]`, `[1u, 2u, 3u]` parsing as `BRACKET_ARRAY` Ctors.
4. `param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }`, `LookCfg {}`, `LookCfg { exposure: 0.2, ..base }`, and ensuring `if Flag { ... }` still parses as `if`, NOT a struct literal.
5. `fuse tile -> Swapchain { let base = Beauty |> grade::apply(look.exposure); let halo = base |> opt::halation(0.3); base + halo |> opt::opendrt(100.0, look.contrast) }`, `fuse { ... }`, `fuse compute on dirty(Look) { ... }`, `fuse no_fuse { ... }`, and per-stage `|> @no_fuse halation(...)`.

---

## 5. Worker W3-2 Specification — `loft-check` & `loft-eval` (`Budget ≤ +310 scc Code`)

> **OFF-LIMITS:** NEVER touch `crates/loft-eval/src/refine.rs` or any file in `crates/loft-passes/` or `crates/loft-parse/`.

### 5.1 `crates/loft-check/src/prog.rs` (~+42 `scc` Code)

Implement the exact §2.3 `ParamField<'a>` struct and 4 methods on `Prog<'a>`:
- Helper `fn param_field_width(ty: &TyExpr, aliases: &BTreeMap<&str, (&Ident, &TyExpr)>, depth: u8) -> Option<u8>`:
  - Resolves `TyExpr::Name(n)` through `aliases` (guarded by `depth < 8`): `"f32"` → `Some(1)`, `"vec2f"` → `Some(2)`, `"vec3f"` | `"Radiance"` → `Some(3)`, `"vec4f"` → `Some(4)`, else `None`.
- `pub fn param_slots(&self) -> Vec<ParamField<'a>>`:
  - `let mut slot = 3usize;` (slots 0, 1, 2 are `sun_color`, `sky_zenith`, `sky_horizon`).
  - Iterate `(&name, &decl)` in `self.consts` (already a deterministic `BTreeMap`!):
    - Skip if `!decl.comptime`.
    - Match `&decl.ty`:
      - `Some(TyExpr::Name(n)) if n.name == "f32"`: push `ParamField { full_name: name.to_owned(), const_name: name, field: None, decl, slot, width: 1 }`; `slot += 1`.
      - `Some(TyExpr::Name(n))` where `self.structs.get(n.name.as_str())` returns `Some(&(_, fields))`:
        - For each `rf` in `*fields`:
          - `let width = param_field_width(&rf.ty, &self.aliases, 0).unwrap_or(1);`
          - Push `ParamField { full_name: format!("{name}.{}", rf.name.name), const_name: name, field: Some(rf), decl, slot, width }`; `slot += 1`.
      - All other `param` types (`u32`, `i32`, `bool`, etc.): skip (compile-time only, not in `loft_params`, identical to today).
- `pub fn param_slot(&self, name: &str) -> Option<usize>`:
  `self.param_slots().into_iter().find(|p| p.full_name == name).map(|p| p.slot)`
- `pub fn struct_param_slots(&self, name: &str) -> Option<(&'a str, Vec<(usize, u8)>)>`:
  Check `self.consts.get(name)` has `comptime == true` and `ty == Some(TyExpr::Name(sn))` with `self.structs.contains_key(sn.name.as_str())`, then collect `(p.slot, p.width)` for all entries in `self.param_slots()` where `p.const_name == name`.
- `pub fn struct_param_field(&self, const_name: &str, field_name: &str) -> Option<(usize, u8)>`:
  Find in `self.param_slots()` where `p.const_name == const_name && p.field.is_some_and(|f| f.name.name == field_name)`.
- **KEEP `pub fn continuous_params(&self)` and `pub fn param_word(&self, name: &str)` unchanged!**
- Also in `Prog::runtime_constant(&self, name: &str)` (`prog.rs:129`): treat `self.struct_param_slots(n).is_some()` the same as `self.param_slot(n).is_some()` so any `const` referencing a struct `param` (e.g. `const X = look.exposure * 2.0`) is properly classified as a runtime constant!

### 5.2 `crates/loft-check/src/source.rs` & `crates/loft-check/src/source/scope.rs` (~+30 `scc` Code)

1. **`crates/loft-check/src/source.rs:132-143` (`compute_only`):**
   - In `visit_schedule_passes`: if `p.fuse.is_some()`, set `all_compute = false;` (a `fuse` block is a frame pipeline, not standalone compute-only).
2. **`crates/loft-check/src/source/scope.rs:429` (`schedule_pass`):**
   - Add `if let Some(fuse) = &mut pass.fuse { ... return Ok(()); }` right after `if let Some(rep) = &mut pass.repeat { ... }`:
     ```rust
     if let Some(fuse) = &mut pass.fuse {
         if let Some(out) = &mut fuse.output && !params.contains(&out.name) { self.ident(out)?; }
         let mut local_bindings = params.to_vec();
         for stmt in &mut fuse.stmts {
             match &mut stmt.input {
                 FuseInput::Target(id) => if !local_bindings.contains(&id.name) { self.ident(id)?; },
                 FuseInput::Add(ids) => for id in ids { if !local_bindings.contains(&id.name) { self.ident(id)?; } },
             }
             for stage in &mut stmt.stages {
                 if !local_bindings.contains(&stage.callee.name) { self.ident(&mut stage.callee)?; }
                 self.args(&mut stage.args, &local_bindings)?;
             }
             if let Some(bind) = &stmt.bind { local_bindings.push(bind.name.clone()); }
         }
         return Ok(());
     }
     ```
   - *Verify:* `BRACKET_ARRAY` (`"#bracket"`) inside `ExprKind::Ctor { ty: TyExpr::Array(Name("#bracket"), _, _), args }`: `scope.rs:277` calls `self.ty(ty, locals)` → `self.ident("#bracket")` → not in `own`/`imported`/`bare` → no-op! And `self.args(args, locals)` visits all array elements! Zero changes needed in `scope.rs::expr`!

### 5.3 `crates/loft-check/src/defaults.rs` (~+68 `scc` Code)

1. **Fix `PassDecl` literal at line `76`:** add `fuse: None`.
2. **Fix `E505 duplicate cull` on parameterized imported `schedule`s (all 4 sub-causes):**
   - Add two small recursive helpers:
     - `fn has_render_bundle(passes: &[PassDecl]) -> bool`: returns `true` if any pass has `verb.name == "render_bundle"` OR its `repeat` recursively has `render_bundle`.
     - `fn writes_swapchain(passes: &[PassDecl]) -> bool`: returns `true` if any pass has:
       - `p.resources.as_ref().is_some_and(|r| r.writes.iter().any(|n| n.name == "Swapchain"))` (regardless of `p.call_site`!), OR
       - `p.fuse.as_ref().is_some_and(|f| f.output.as_ref().is_none_or(|o| o.name == "Swapchain"))`, OR
       - `p.repeat.as_ref().is_some_and(|rep| writes_swapchain(&rep.passes))`.
   - In `compose()` (`defaults.rs:70-89`):
     - Replace `let stock_bundle = ...; let template_present = ...;` with:
       ```rust
       let stock_bundle = has_render_bundle(&before);
       let authored_present = writes_swapchain(&before);
       ```
     - Use `if stock_bundle || authored_present { ... }` (keeping complete authored schedules — whether from local passes, imported parameterized schedules, or `fuse` blocks — from having `stdlib/engines/realtime.loft` appended!).
     - In the `else` branch (implicit recipe append): in addition to deduplicating `orbit` when `before` has a camera, collect all explicit resource pass labels already in `before` (`let existing: BTreeSet<&str> = before.iter().filter(|p| p.resources.is_some()).map(|p| p.label.name.as_str()).collect();`) and drop matching recipe passes: `s.passes.retain(|p| !(p.resources.is_some() && existing.contains(p.label.name.as_str())));`.
   - **Disambiguate duplicate pass labels across repeated calls to parameterized schedules:**
     - Add `used_labels: BTreeSet<String>` to `Expander<'a>` (initialized empty in `compose()`).
     - Add helper `fn claim_label(&mut self, base: &str) -> String`: if `self.used_labels.insert(base.to_owned())` return `base.to_owned()` (first call keeps its exact authored label, 100% preserving `ergonomics.rs:202`!); else find smallest `k >= 2` with `format!("{base}__{k}")` unused, insert and return it.
     - Whenever `expand_items` emits a pass with `resources.is_some() || repeat.is_some() || fuse.is_some()` (and for children inside `repeat`), if `suffixes` are non-empty apply `__{suffixes}` as before, AND when `depth > 0` (expanded from a schedule function call!) call `step.label.name = self.claim_label(&step.label.name)` (and for `depth == 0`, still record `self.used_labels.insert(step.label.name.clone())` without renaming so genuine user typo duplicate passes at top level STILL fail `E505` as tested by `diagnostics.rs`!).
     - *Soundness check:* Top-level user typo `pass a ...; pass a ...` at `depth == 0` is NOT silently renamed — it STILL triggers `E505`! ONLY repeated invocations of parameterized schedule functions (`depth > 0`) get deterministic `label__2`, `label__3` disambiguation!
3. **Substitute schedule parameters inside `PassDecl.fuse` in `subst_pass()` (`defaults.rs:166`):**
   - If `let Some(fuse) = &mut step.fuse`:
     - Substitute `fuse.output` via `single_store(..., env, "fuse output")?`.
     - Track `local_env = env.to_vec()`; for each `stmt` in `&mut fuse.stmts`:
       - Substitute `stmt.input` (`Target(id)` → `single_store`, `Add(ids)` → `stores`).
       - For each `stage` in `&mut stmt.stages`: if `lookup(&local_env, &stage.callee.name).is_some()`, substitute `stage.callee` via `single_store`; substitute `stage.args` via `self.subst_args`.
       - If `let Some(bind) = &stmt.bind`, shadow it by removing `bind.name` from `local_env`.
   - Also in `expand_pass_worlds()`: no world expansion needed on `fuse` (operates on targets/textures).
4. **Support `const` array indexing in `eval_meta()` (`defaults.rs:288`):**
   - Add an arm for `ExprKind::Index(base, index)` before the unsupported fallback:
     - Resolve `base`: if `ExprKind::Name(n)`, look up in `env` (`Bound::One(v)`) or `consts.get(n)`.
     - If the resolved array expr is `ExprKind::Ctor { args, .. }`:
       - Evaluate `idx = eval_int(index, env, consts, depth + 1)?`.
       - Check `0 <= idx < args.len() as i64` (else `Err(e520(index.span, format!("array index {idx} out of bounds for length {}", args.len()), "use a valid index"))`).
       - Return `eval_meta(&args[idx as usize].value, env, consts, depth + 1)`.
   - Also fold `ExprKind::Index` on a `const` array with constant index inside `subst_expr`? Not even required when `eval_meta` handles `build for`/`build if`, and `eval.rs` handles stage-0 dispatch extents! (Though `eval_meta` directly supports `build for i in 0..6 { build if ENABLED[i] { ... } }`!)

### 5.4 `crates/loft-check/src/check.rs` (~+92 `scc` Code)

1. **`#bracket` array & vector literal typechecking (`check.rs:1277-1305` & `606-618`):**
   - In `ExprKind::Ctor { ty, args }`:
     - Check FIRST: `if let TyExpr::Array(elem_expr, _, _) = ty && matches!(elem_expr.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY)`:
       - Evaluate `ts: Vec<Ty> = args.iter().map(|a| self.expr(&a.value)).collect::<Res<_>>()?;`.
       - If `(2..=4).contains(&args.len())` AND `components(&ts, args.len() as u8, e.span).is_ok()`:
         - For `arg` in `args`: `self.coerce_match_int(&arg.value, &Ty::F32);`
         - Return `Ok(Ty::VecN(args.len() as u8))` (100% preserving all existing `[x, y, z]` vector inference!).
       - Otherwise (len == 1, len > 4, or non-float elements like `[1u, 2u, 3u]`, `[rgb(1), rgb(2)]`, `[Foo(1), Foo(2)]`):
         - Compute unified element type `elem_ty` across `ts` using `meet(&acc, t)` (starting from `ts[0].clone()`).
         - Reject `Ty::Void | Ty::Map(..) | Ty::Table(_) | Ty::Bsdf | Ty::Verdict` or incompatible element types with `e003`.
         - If `matches!(elem_ty, Ty::F32 | Ty::I32 | Ty::U32)`: for `(arg, t)` in `args.iter().zip(&ts)`: if `*t == Ty::AbstractInt` { `self.set(&arg.value, elem_ty.clone());` } else { `self.coerce_match_int(&arg.value, &elem_ty);` }.
         - Return `Ok(Ty::Array(Box::new(elem_ty), args.len() as u32))`.
     - In `contextual(&mut self, e: &Expr, from: &Ty, to: &Ty) -> bool` (`check.rs:610`):
       - Recognize BOTH `TyExpr::Name(n) if n.name == "vec3f"` AND `#bracket` Ctors for `VecN(3) -> Geo(_, non-Var)`!
       - Add array contextual coercion: if `let Ty::Array(elem_ty, count) = to` AND `let ExprKind::Ctor { ty: TyExpr::Array(el, _, _), args } = &e.kind` AND `matches!(el.as_ref(), TyExpr::Name(n) if n.name == BRACKET_ARRAY)` AND `args.len() == *count as usize`:
         - Verify every element `arg` in `args` has `self.types[arg.value.id as usize]` assignable to `elem_ty` (or recursively `self.contextual(&arg.value, &actual, elem_ty)` for nested `[[f; 2]; 2]` / `[p3@World; 2]`!).
         - If ALL elements match: coerce every `AbstractInt` element (and match int) to `elem_ty`, call `self.set(e, to.clone())`, and return `true`!
     - Upgrade `check_assign` → `check_contextual` at:
       - `const`/`param` check (`check.rs:116`)
       - `Stmt::Let` check (`check.rs:914`)
       - `Stmt::Return` check (`check.rs:953`)
       - `Stmt::Assign` check (`check.rs:940, 949`)
     - Also default `Ty::Array(Box::new(Ty::AbstractInt), n)` → `Ty::Array(Box::new(Ty::I32), n)` in `Stmt::Let` when `ty.is_none()` (matching `if t == Ty::AbstractInt { t = Ty::I32; }` at line `917`), updating element types in `self.types`!
   - Also in `ExprKind::Ctor` for explicit `TyExpr::Array(elem, n, _)` (non-`#bracket`, e.g. `array[f, 4](...)`): handle `Ty::Array(elem_ty, count)` by requiring `args.len() == *count as usize` and each element assignable to `elem_ty`.

2. **Grouped `param` struct validation (`check.rs:110-119`):**
   - In `for c in p.consts.values()`:
     - When `c.comptime` AND `c.ty` resolves to `Ty::Struct(sname)`:
       - Reject `c.range.is_some()` with `e003` (`"put `in lo..hi` ranges on the struct's fields instead of the whole param"`).
       - Verify every field of `p.structs[sname.as_str()].1` resolves to `Ty::F32 | Ty::VecN(2..=4)` (else `Err(e003(field.ty.span(), format!("grouped `param` struct field `{}` has unsupported type `{ft}`", field.name.name), "use f, v2, v3/rgb, or v4 fields in a param struct"))`).

3. **Named & default args on GPU `fn`s (`check.rs:1416-1424` & `1566`):**
   - Lift the `comptime`-only restriction at `check.rs:1417`:
     Allow named arguments on ANY non-`lobe` user `fn` (`!function.is_some_and(|f| !f.attrs.iter().any(|a| a.name.name == "lobe"))`).
   - Keep record spreads (`..base`) restricted to `comptime` / `build` code or struct ctors if `!self.comptime`? Wait: `naga_ir/lower.rs:527` already supports spreads via `b.field(values[argument], field)` AND `emit.rs` will support them via `bind_arguments`! Still keep `if !self.comptime && args.iter().any(Arg::is_spread)` only if `f` is non-struct? No — `check.rs:1419` ALREADY tests spread diagnostics (`crates/loft-passes/tests/spread_emit.rs` — CHECK before relaxing spreads!). Keep spreads restricted on non-build fn calls (`if let Some(spread) = args.iter().find(|a| a.is_spread()) && !function.is_some_and(|f| f.comptime || self.comptime)`) while allowing **named arguments** (`name: expr`) on ALL non-`lobe` user `fn`s!

4. **`with_normal(n2, bsdf)` lobe combinator (`check.rs:1632` & `1857`):**
   - Add `const WITH_NORMAL: &str = "with_normal";` and include `WITH_NORMAL` in `builtin_names()`.
   - In `call_special`:
     ```rust
     WITH_NORMAL => {
         let [normal, bsdf] = ts else {
             return Err(e003(span, "with_normal takes a normal and a Bsdf", "write with_normal(n2, bsdf)"));
         };
         self.assignable(normal, &Ty::VecN(3), sp[0])?;
         self.assignable(bsdf, &Ty::Bsdf, sp[1])?;
         Ok(Some(Ty::Bsdf))
     }
     ```

5. **`FuseBlock` structural & determinism validation (`check.rs:212-238` `check_pass_list`):**
   - Pass `p: &Prog<'_>` into `check_pass_list(p, passes)`:
   - If `let Some(fuse) = &pass.fuse`:
     - Reject empty `fuse.stmts` (`E520`).
     - Walk `fuse.stmts` with `seen_binds: HashSet<&str>`:
       - If `let Some(bind) = &stmt.bind`:
         - If `!seen_binds.insert(bind.name.as_str())`: return `Err(e011(bind.span, format!("duplicate fuse binding `{}`", bind.name), "give each `let` binding in a fuse block a distinct name"))`.
       - Else if `idx + 1 < fuse.stmts.len()`:
         - Return `Err(diag(Code::E520, stmt.span, "intermediate fuse statement must bind a name", "write `let name = ...` for every statement before the final sink"))`.
       - If `let FuseInput::Add(ids) = &stmt.input` && `ids.len() < 2`:
         - Return `Err(diag(Code::E520, stmt.span, "additive fuse input needs at least two operands", "write `a + b`"))`.
       - For each `stage` in `&stmt.stages`:
         - If `pass.is_det()` AND `let Some((alias, member)) = stage.callee.name.split_once("::")` AND `p.wgsl_uses.contains_key(alias)`:
           - If `p.wgsl_abis.get(alias).and_then(|abi| abi.functions.iter().find(|f| f.name == member)).is_some_and(|f| !f.profile.det || f.profile.purity == loft_ir::wgsl_abi::WgslPurity::SideEffecting)`:
             - Return `Err(e504(stage.callee.span, format!("deterministic fuse block invokes non-deterministic or impure WGSL stage `{member}`"), "mark the fuse block `nondet(...)` or call a pure deterministic stage"))`.

### 5.5 `crates/loft-eval/src/eval.rs` & `crates/loft-eval/src/ad.rs` (~+73 `scc` Code)

1. **Runtime `[T; N]` arrays via `ARRAY_TABLE` in `eval.rs` (~+42 `scc` Code):**
   - Add `const ARRAY_TABLE: usize = usize::MAX - 1;` right next to `const RECORD_TABLE: usize = usize::MAX;` (`eval.rs:144`).
   - In `ExprKind::Ctor { ty: _, args }` (`eval.rs:577`):
     - Replace `Ty::Array(..)` in the `unreachable!` arm with:
       ```rust
       Ty::Array(..) => { let row = self.records.len(); self.records.push(vals); Ok(Val::Row(ARRAY_TABLE, row)) }
       ```
   - In `ExprKind::Index(base, i)` (`eval.rs:559`):
     - Add arm `Val::Row(ARRAY_TABLE, row) => self.records[row].get(idx).cloned().ok_or_else(|| err(e.span, "array index out of range", "index 0..n"))`.
   - In `Stmt::Assign` (`eval.rs:331`):
     - Add branch for `ExprKind::Index(base, idx_expr)` when `let ExprKind::Name(n) = &base.kind`:
       - Compute `idx = index_val(self.expr(idx_expr)?, idx_expr.span, "array index not a known integer", "index with an integer")?`.
       - Look up current `Val::Row(ARRAY_TABLE, row)` in `self.env`, clone `let mut elems = self.records[row].clone();`, check `idx < elems.len()`, assign `elems[idx] = v;`, push new row to `self.records`, and update the `env` binding to `Val::Row(ARRAY_TABLE, new_row)`. *(Pure value semantics, zero aliasing bugs!)*
   - In `join_val` (`eval.rs:960`) & `join_env`:
     - Add `records: &mut Vec<Vec<Val<S>>>` parameter to `join_val` and `join_env` (both private in `eval.rs`!):
     - Handle `(Val::Row(ARRAY_TABLE, r1), Val::Row(ARRAY_TABLE, r2))`: if `records[r1].len() == records[r2].len()`, join element-by-element via `join_val`, push joined `Vec` into `records`, return `Val::Row(ARRAY_TABLE, new_row)`! (Preserves 100% sound interval + Lipschitz bounds across `if` branches on `PerFrame`!)

2. **Dotted overrides for grouped `param` structs in `eval.rs` (~+14 `scc` Code):**
   - In `ExprKind::Name(n)` (`eval.rs:527`):
     - After `let c = self.p.consts[n.as_str()];`:
     - If `self.p.struct_param_slots(n).is_some()` AND `let Val::Row(RECORD_TABLE, row) = self.module_expr(&c.value)?`:
       - Look up `fields = self.p.structs[struct_name].1`; clone `let mut vals = self.records[row].clone();`.
       - For `(idx, rf)` in `fields.iter().enumerate()`:
         - `let dotted = format!("{n}.{}", rf.name.name);`
         - If `let Some((_, x)) = self.overrides.iter().find(|(k, _)| k == &dotted)`:
           - `vals[idx] = Val::S(S::c(*x));`
       - Push `vals` to `self.records` and return `Ok(Val::Row(RECORD_TABLE, new_row))`.

3. **`with_normal(n2, bsdf)` in `eval.rs` (~+15 `scc` Code):**
   - Add `WithNormal(Vec<Layer<S>>, Vec<S>)` to `pub enum Layer<S>` (`eval.rs:82`).
   - In `eval_call` (`eval.rs:630`):
     - If `name == "with_normal"` && `function.is_none()`:
       - Evaluate `n2` (must be `Val::V`), normalize via `normalize(n2)` → `Val::V(n_norm, _)`, evaluate `bsdf` → `Val::Bsdf(layers)`, return `Ok(Val::Bsdf(vec![Layer::WithNormal(layers, n_norm)]))`.
   - In `eval_layers` (`eval.rs:891`):
     ```rust
     Layer::WithNormal(inner, n2) => {
         let nv = Val::V(n2.clone(), 0.0);
         self.eval_layers(inner, [&nv, dirs[1], dirs[2]], span)?
     }
     ```

4. **`#bracket` Ctor in `crates/loft-eval/src/ad.rs:110-118` (~+2 `scc` Code):**
   - In `ExprKind::Ctor { ty, args }`: allow `TyExpr::Array(el, n, _) if matches!(el.as_ref(), TyExpr::Name(id) if id.name == BRACKET_ARRAY) && (2..=4).contains(n)` → keep `ty.clone()` (so differentiating `[x, y, z]` vector expressions continues to work identically to before!).

### 5.6 W3-2 Unit Tests (`crates/loft-eval/tests/wave3_eval.rs`)
Add tests covering:
1. `const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]` & `const BIG: [u; 6] = [1u, 32u, 136u, 14u, 1u, 1u]` indexing in CPU eval + `Eval<Iv>` interval/Lipschitz soundness + mutable `var arr: [f; 3] = [1.0, 2.0, 3.0]; arr[1] = 9.0;` + `const` array indexing inside `build for` / `build if` in a schedule.
2. `param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }` with `Prog::param_slots()`, dotted `--set look.exposure=0.75` override evaluation, and `E003` rejection of non-float/vector struct param field.
3. `d3(1, 2, 0)@World` and `n3(0, 3, 0)@World` normalize to unit vectors in `Eval<f32>`.
4. Named arguments on ordinary GPU `fn`s (`fn f(a: f, b: f) -> f = a - b; f(b: 2.0, a: 10.0) == 8.0`).
5. `with_normal(n2, ggx(...))` evaluates the inner lobe with normalized `n2` in `eval_bsdf`.
6. Parameterized imported schedule fixes:
   - Calling an imported parameterized schedule (`pass cull ...; pass paint writes [Color]`) followed by a local `pass present reads [Color] writes [Swapchain]` does NOT append `realtime.loft` and has zero `E505 duplicate cull`!
   - Calling the same parameterized schedule twice (`blur(A, B); blur(B, C)`) produces distinct pass labels (`blur`, `blur__2`) with zero `E505`!
7. `fuse tile -> Swapchain { let base = Beauty |> grade(1.0); let halo = base |> halo_fn(0.2); base + halo |> tone(1.2) }` passes `src.parsed()` + `check::check` cleanly, and rejects duplicate `let`, empty `fuse {}`, and unbound intermediate statements with `E011`/`E520`.

---

## 6. Worker W3-3 Specification — `loft-emit` (`emit.rs`, `material_shape.rs`, `emit/lighting.rs`, `naga_ir/`) (`Budget ≤ +190 scc Code`)

> **CRITICAL RED LINE:** NEVER use `.replace(` anywhere in `crates/loft-emit/src/` (`tools/check_core_words.sh` fails CI!).

### 6.1 `crates/loft-emit/src/material_shape.rs` (~+22 `scc` Code)

1. Add `pub normals: usize` and `pub lobe_normals: Vec<Option<usize>>` to `Shape`:
   ```rust
   #[derive(Clone, Debug, Default, PartialEq, Eq)]
   pub(super) struct Shape {
       pub lobes: Vec<(String, usize)>,
       pub lobe_normals: Vec<Option<usize>>,
       pub weights: usize,
       pub normals: usize,
       ops: Vec<Op>,
   }
   ```
2. Update `Shape::lobe(name, arity)` → `lobe_normals: vec![None], normals: 0`.
3. Add `pub fn with_normal(mut inner: Shape) -> Shape`:
   - `let slot = inner.normals;`
   - For `n` in `&mut inner.lobe_normals`: `if n.is_none() { *n = Some(slot); }` (inner `with_normal` wins over outer!).
   - `inner.normals += 1; inner`
4. Update `Shape::join(a, b, combine)`:
   - Offset `b.lobe_normals` entries by `+ a.normals`: `a.lobe_normals.extend(b.lobe_normals.into_iter().map(|n| n.map(|k| k + a.normals)));`
   - `normals = a.normals + b.normals`.
5. Update `Shape::same_as` to also compare `self.lobe_normals == other.lobe_normals && self.normals == other.normals`, and `Shape::key` to include `self.lobe_normals`/`self.normals`.
6. Add `pub(super) fn is_with_normal(p: &Prog, name: &str) -> bool { builtin_name(name) == "with_normal" && !p.fns.contains_key(name) }`.
7. In `shape_of()` & `let_shape()`:
   - Match `ExprKind::Call { callee, args } if is_with_normal(p, &callee.name)`:
     - Require `let [_, inner] = args.as_slice() else { return Err(no_layout(e)) };`
     - Return `Ok(Shape::with_normal(shape_of(p, &inner.value, env, stack)?))`.

### 6.2 `crates/loft-emit/src/emit/lighting.rs` (~+6 `scc` Code)

- Update `pub(super) fn emit_prepared(em: &mut Emitter<'_, '_>, lobes: &[(&str, usize)], lobe_normals: &[Option<usize>], invariants: &[Vec<usize>], eval_body: &str)`:
- On line `25`, replace `"n".into()` with:
  `lobe_normals[i].map_or_else(|| "n".into(), |k| format!("b.n{k}"))`.

### 6.3 `crates/loft-emit/src/emit.rs` (~+105 `scc` Code)

1. **`with_normal(n2, bsdf)` emission (~+26 `scc` Code):**
   - Update `lobe_fields(&self, lobes: &[(&str, usize)], weights: usize, normals: usize) -> Vec<String>` to append `(0..normals).map(|k| format!("  n{k}: vec3<f32>,"))`.
   - Update `bsdf_fields(&mut self, e: &Expr) -> (Shape, Vec<String>, Vec<String>, Vec<String>)` (returning `(shape, lobe_args, weights, normals)`):
     - Handle `ExprKind::Call { callee, args } if is_with_normal(self.p, &callee.name)`:
       - `let [n2, inner] = args.as_slice() else { unreachable!("checked with_normal") };`
       - `let (shape, lobes, weights, mut normals) = self.bsdf_fields(&inner.value);`
       - `normals.push(format!("normalize({})", self.expr(&n2.value)));`
       - Return `(Shape::with_normal(shape), lobes, weights, normals)`.
     - Update `fields_of` to extract `(0..shape.normals).map(|k| format!("{value}.n{k}")).collect()`.
     - In `expression()` (`emit.rs:314`): recognize `is_with_normal(self.p, &callee.name)` alongside `is_bsdf_mix`/`is_bsdf_select`/`is_lobe`, and extend `fields` with `weights` then `normals`.
   - In `emit_kind_module` (`emit.rs:487-505`):
     - Pass `layout.normals` to `lobe_fields`.
     - For lobe `i`: `let n_expr = layout.lobe_normals.get(i).and_then(|x| *x).map_or_else(|| "n".into(), |k| format!("b.n{k}"));` and pass `[n_expr, "v".into(), "l".into()]` instead of `["n", "v", "l"]`.
     - Set `if layout.normals > 0 { finite_support = false; }` so bumped normals tilted toward the light are never prematurely culled by `dot(n, l) <= 0`.
     - Pass `&layout.lobe_normals` to `lighting::emit_prepared`.

2. **GPU `struct` definitions, constructors & named/default GPU `fn` arguments (~+55 `scc` Code):**
   - Add `emitted_structs: BTreeSet<String>` field on `Emitter<'p, 'a>` (initialized empty in `Emitter::new`).
   - Add helper `fn emit_reachable_structs(&mut self, fns: &[&FnDecl], consts: &BTreeSet<String>)`:
     - Collect every user `struct` name referenced in:
       - `fns` parameters, return types, and expressions (scanning `types` or walking `Block`/`Expr` via a small recursive `collect_structs_ty(&Ty)` / `collect_structs_block`) + `consts` types/values.
       - Transitive field types of every discovered struct (topological DFS order so nested structs emit before outer structs; skip `"World"` and any name already in `self.emitted_structs`!).
     - Emit `struct loft_type_{name} { ... }` using `table_struct(self, &format!("loft_type_{name}"), name, None)` and insert into `self.emitted_structs`.
     - Call `self.emit_reachable_structs(fns, consts)` at the top of `Emitter::library()` (covers `emit_kind_module`, `bounds_module`, `template_module`, `kernel_module`, AND `motion_module` in ONE place!). Also skip already-emitted structs in `nested_table_structs()`.
   - Add helper `fn bound_exprs(&mut self, params: loft_check::check::ParameterList<'a>, args: &[Arg], span: loft_ir::Span) -> Vec<String>`:
     - Uses `loft_check::check::bind_arguments(params, args, span, |i| loft_check::check::struct_fields(self.p, self.ty_of(&args[i].value), args[i].value.span)).expect("checked arguments")`.
     - Evaluates each supplied argument expression once in source order (storing any spread arg that isn't a bare `Name` into a temp `let` so side effects/work aren't duplicated!), then emits the ordered argument strings (`Supplied(i)` → `vals[i]`, `Spread { argument, field }` → `format!("{}.{}", vals[argument], member_name(&fields[field].name.name))`, `Default(_, e)` → evaluate `e` with `locals` temporarily cleared so defaults use module scope!).
   - In `call_expr()` (`emit.rs:384-420`):
     - **Struct constructor:** RIGHT before `p.fns.contains_key(...)`:
       ```rust
       if let Some(&(_, fields)) = self.p.structs.get(callee.name.as_str()) {
           let ordered = self.bound_exprs(loft_check::check::ParameterList::Struct(fields), args, e.span);
           return format!("loft_type_{}({})", callee.name, ordered.join(", "));
       }
       ```
     - **User `fn` with named/default args:** when `let Some(&f) = self.p.fns.get(callee.name.as_str())`:
       - If `args.iter().any(|a| a.name.is_some()) || args.len() != f.params.iter().filter(|p| !matches!(&p.ty, Some(TyExpr::Table(_)))).count()`:
         use `self.bound_exprs(loft_check::check::ParameterList::Function(f), args, e.span)` (filtering table params identically to `a`)!

3. **Grouped `param` structs in `emit.rs` (~+24 `scc` Code):**
   - Helper `fn param_slot_wgsl(slot: usize, width: u8) -> String`:
     ```rust
     match width {
         1 => format!("loft_params[{slot}u].x"),
         2 => format!("loft_params[{slot}u].xy"),
         3 => format!("loft_params[{slot}u].xyz"),
         _ => format!("loft_params[{slot}u]"),
     }
     ```
   - In `expression()` for `ExprKind::Member(base, m)` (`emit.rs:351`):
     - If `let ExprKind::Name(n) = &base.kind` && `!self.locals.contains(n)` && `let Some((slot, width)) = self.p.struct_param_field(n, &m.name)`:
       return `param_slot_wgsl(slot, width)`.
   - In `expression()` for `ExprKind::Name(n)` (`emit.rs:344`):
     - If `!self.locals.contains(n)` && `let Some((sname, fields)) = self.p.struct_param_slots(n)`:
       `let args: Vec<_> = fields.into_iter().map(|(s, w)| param_slot_wgsl(s, w)).collect();`
       return `format!("loft_type_{sname}({})", args.join(", "))`.
   - In `constants()` (`emit.rs:475`):
     - Change `if self.p.param_slot(name).is_some() { continue; }` → `if self.p.param_slot(name).is_some() || self.p.struct_param_slots(name).is_some() { continue; }`.

4. **`const` & runtime `[T; N]` array literals in `emit.rs`:**
   - `wty(&Ty::Array(t, n))` already returns `array<T, N>` and `ExprKind::Ctor` already emits `format!("{}({})", wty(t), a.join(", "))`!
   - Verify `constants()` (`emit.rs:477`): `let t = wty(self.ty_of(&decl.value));` emits `const loft_const_PALETTE: array<f32, 4> = array<f32, 4>(0.1, 0.4, 0.7, 1.0);` — works out of the box!

### 6.4 `crates/loft-emit/src/naga_ir/lower.rs` & `types.rs` (~+52 `scc` Code)

1. **`ExprKind::Ctor` for `Ty::Array(elem, _)` (`naga_ir/lower.rs:373-378`):**
   - When lowering `ExprKind::Ctor { args, .. }`:
     - Compute per-arg expected type:
       ```rust
       let elem_ty = if let Ty::Array(elem, _) = ty { Some(elem.as_ref()) } else { None };
       let values = args.iter().enumerate().map(|(i, a)| {
           let exp = elem_ty.or_else(|| (matches!(ty, Ty::Xform(..)) && i == 1 || width(ty).is_some()).then_some(&Ty::F32));
           self.expr(b, &a.value, exp)
       }).collect::<Res<Vec<_>>>()?;
       ```
     - `self.vector_or_record` calls `self.compose(b, ty, values, at)` which emits `X::Compose { ty: array<T, N>, components }`!
2. **Naga-valid dynamic indexing on value/`const` arrays (`naga_ir/lower.rs:431` in `access()`):**
   - Replace `ExprKind::Index(base, index) => { let (base, idx) = ...; Ok(b.access(base, idx)) }` with:
     ```rust
     ExprKind::Index(base, index) => {
         let bty = self.ty(base)?;
         let base_val = self.expr(b, base, None)?;
         if matches!(bty, Ty::Array(..)) {
             if let ExprKind::Num { value, float: false, .. } = index.kind
                 && value >= 0.0 && value.fract() == 0.0
             {
                 return Ok(b.field(base_val, value as u32));
             }
             let arr_h = self.ir_type(bty, base.span)?;
             let ptr = b.store_temp(arr_h, base_val);
             let idx = self.expr(b, index, None)?;
             let elem_ptr = b.access(ptr, idx);
             return Ok(b.load(elem_ptr));
         }
         let idx = self.expr(b, index, None)?;
         Ok(b.access(base_val, idx))
     }
     ```
   - *Why this is critical:* In Naga 30.0.1, `X::Access` (dynamic index) on a non-pointer value-typed `array<T, N>` (such as a `const` array `PALETTE[i]` or an array returned from a helper) fails validation; spilling to `store_temp` + `access` + `load` makes it 100% valid Naga IR, while constant indices `PALETTE[2]` emit zero-overhead `X::AccessIndex` (`b.field`)!
3. **Grouped `param` structs in `naga_ir/lower.rs` (~+28 `scc` Code):**
   - Helper `fn param_value(&mut self, b: &mut FnBuilder, slot: usize, width: u8, at: Span) -> Res<E>`:
     - `let row = self.parameter(b, slot as u32, at)?;`
     - `Ok(match width { 1 => b.field(row, 0), 2 => b.swizzle(VectorSize::Bi, row, [SwizzleComponent::X, SwizzleComponent::Y, SwizzleComponent::X, SwizzleComponent::X]), 3 => b.swizzle_xyz(row), _ => row })`
   - In `access()` (`naga_ir/lower.rs:423`): before `self.place`, check `if let ExprKind::Member(base, m) = &e.kind && let ExprKind::Name(n) = &base.kind && b.lookup(n).is_none() && let Some((slot, width)) = self.p.struct_param_field(n, &m.name)`: return `self.param_value(b, slot, width, e.span)`.
   - In `name()` (`naga_ir/lower.rs:475`): right after `if let Some(slot) = self.p.param_slot(name)`:
     - `if let Some((_, fields)) = self.p.struct_param_slots(name)`:
       `let comps = fields.into_iter().map(|(s, w)| self.param_value(b, s, w, at)).collect::<Res<Vec<_>>>()?;`
       return `self.compose(b, ty, comps, at)`.
4. **`naga_ir/types.rs`:** Already supports `Ty::Array(elem, n)` (`types.rs:62`) and `Ty::Struct(name)` (`types.rs:67`)! Verify no changes needed (keep `types.rs` untouched unless an edge case arises).

### 6.5 W3-3 Unit Tests (`crates/loft-emit/tests/wave3_emit.rs`)
Add tests that parse + check + lower through BOTH `emit.rs` (validated via `naga::front::wgsl::parse_str` + `naga::valid::Validator`) AND `naga_ir::lower_fn_module` (validated via `naga_ir::validate`):
1. `const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]` indexed both statically (`PALETTE[2]`) and dynamically (`PALETTE[i]`) in both `emit.rs` and `naga_ir`.
2. GPU `fn` constructing and returning a nested `struct` (using both `LookCfg(...)` and `LookCfg { ... }` + named args on a GPU `fn`) lowered through both `emit.rs` (`template_module` / `emit_kind_module`) and `naga_ir`.
3. Grouped `param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18, tint: [1.0, 0.9, 0.8] }` read via both `look.exposure` and whole-struct `apply(look)` in both `emit.rs` and `naga_ir`.
4. `with_normal(n2, ggx(...)) + coat(...)` in a kind `material` query emitted via `emit_kind_module` passes full Naga validation and passes `b.n0` into the bumped lobe while keeping `n` for the outer coat lobe.
5. `d3(x, y, z)@World` and `n3(raw)@World` emit normalized `vec3<f32>` in both `emit.rs` and `naga_ir`.

---

## 7. Integration & Verification Checklist (Post-Merge Compile Gate)

After all 6 Wave 3 lanes (W3-1..W3-6) land, the single downstream integration gate runs:
1. `CARGO_BUILD_JOBS=2 tools/dev.sh check --workspace` — zero errors, zero warnings, zero `wildcard_enum_match_arm` violations.
2. `tools/dev.sh test loft-parse && tools/dev.sh test loft-check && tools/dev.sh test loft-eval && tools/dev.sh test loft-emit && tools/dev.sh test loft-passes`.
3. `tools/check.sh static` — passes `check_core_words.sh` (0 `.replace(` in `loft-emit`), `check_loft_grammar.py` (`docs/spec/loft.lark` valid under `llguidance`!), and all crate graph invariants.
4. `python3 tools/lines.py` — `Rust core` strictly `≤ 24,900 / 25,500` (W3-1..W3-3 net delta `≤ +650` `scc` Code).
