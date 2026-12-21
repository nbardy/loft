# Handoff 2B: `use wgsl` End-to-End Compiler Pipeline (He1–He4)

**Architect:** Neon Chief Architect C (`use wgsl` End-to-End Compiler Pipeline)  
**Target Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework` (branch `feat/loft-v2-ir-rework`, base `bf363272`)  
**Execution Mode:** `LOFT_NO_COMPILE=1` (all 4 `Gemini Helium (High)` workers write 100% compiler-ready code in one coherent pass; single downstream integration compile).  
**Lint Invariant:** Workspace sets `unsafe_code = "deny"`, `wildcard_enum_match_arm = "deny"`, `dbg_macro = "deny"`, `todo = "deny"`, `unimplemented = "deny"`, `float_cmp_const = "deny"`.

---

## 1. Executive Architecture Summary

### 1.1 Chosen Additive Surface Syntax (Zero Breakage to Existing `.loft` Corpus)

1. **WGSL Module Import (`use wgsl`)**:
   ```loft
   use wgsl "rel/path.wgsl" as alias
   use wgsl "online_nrc.wgsl" as nrc_fast with ops = "online_nrc_ops_fast.wgsl"
   use wgsl "online_nrc.wgsl" with ops = "online_nrc_ops_fast.wgsl" as nrc_fast override { WG_WORDS: 8192u }
   use wgsl "smoke_use_wgsl_entry.wgsl" as fx override { GAIN: 1.5, MODE: 1u }
   ```
   - Supports optional `with sub_alias = "other.wgsl", ...` (either before or after `as alias`) for link-time `//@import` backend substitution (`naga_link::LinkOptions::substitutions`).
   - Supports optional `override { K: expr, ... }` (accepting both uppercase `UIDENT` and lowercase `LIDENT` override names!) for WGSL specialization constants (`naga_link::apply_overrides`).
   - Strictly additive: parser dispatches on `self.is("wgsl") && self.tokens.get(self.at + 1).is_some_and(|t| t.kind == Kind::String)`, so any `.loft` module or variable named `wgsl` continues to work unchanged.

2. **Explicit Resource Binding Alias (`reads` / `writes`)**:
   ```loft
   pass lut3d_apply reads [src_tgt as SrcTex, Lut3dHeaderBuf, Lut3dNodes] writes [dst_tgt] {
     draw(lut::vs_lut, lut::fs_lut3d, vertices: 3, cull: none)
   }
   pass nrc_blend
     reads [FrameUniform, NrcHash as HashRd, NrcMlp as MlpRd, history_tgt as HistRd, NrcStats as StatsRd]
     writes [out_tgt as OutWr] {
     dispatch(nrc_port::nrc_blend, out_tgt)
   }
   ```
   - Syntax: `resource_item: ("view" "(" name_ref "," expr "," expr ")" | name_ref) ("as" IDENT)?`
   - Why `Resource as GlobalName` instead of `GlobalName: Resource`:
     - Reuses existing keyword `as` (`use ... as ...`, `repeat N as step`).
     - Zero ambiguity with `view(Table, off, sz) as GlobalName` and 100% LL(1) in both `parser.rs` and `docs/spec/loft.lark` (Earley + `llguidance`).
     - `IDENT` after `as` accepts both `UIDENT` (`SrcTex`, `HashRd`) and `LIDENT` (`hdr_tex`, `in_buf`).
     - Keeps `PassResources.reads` and `PassResources.writes` as `Vec<Ident>` (preserving 100% backward compatibility with `defaults.rs` schedule parameter substitution, `pipeline/schedule.rs`, and all existing tests), storing aliases in side vectors `read_aliases: Vec<ResourceAlias>` and `write_aliases: Vec<ResourceAlias>`.

3. **Named Pass Invocation (`dispatch(alias::entry, ...)` & `draw(alias::vs, alias::fs, ...)`)**:
   - **Compute (`use wgsl`)**: `dispatch(alias::entry_name, extent[, repeat: N][, override_name: expr, ...])` (2 positional args vs legacy 3-arg string-literal `dispatch("file.wgsl", "entry", extent, hole: val)`).
   - **Fullscreen Draw (`use wgsl`)**: `draw(alias::vs_entry, alias::fs_entry[, vertices: N][, cull: ...][, blend: ...][, override_name: expr, ...])` (2 positional args vs legacy 3-arg string-literal `draw("file.wgsl", "vs", "fs", ...)`).
   - Legacy 3-positional-arg `dispatch("...", "...", ...)` and `draw("...", "...", "...", ...)` with `{{HOLE}}` templates continue to work 100% via `legacy_holes.rs`.

### 1.2 Cargo Dependency DAG Solution (Zero Circular Deps, Zero `naga` Bloat)

Verified from `crates/*/Cargo.toml`:
```
loft-ir (bitflags, serde)
   ▲
loft-parse (loft-ir, logos, serde)
   ▲
loft-check (loft-abi, loft-builtins, loft-ir, loft-parse, serde)
   ▲
loft-passes (loft-check, loft-eval, loft-emit, loft-abi, loft-parse, loft-ir, blake3, naga)
```

- **Neither `loft-ir` nor `loft-check` adds `naga` or `loft-passes` as a dependency.**
- **Zero `Cargo.toml` edits required anywhere in the workspace.**
- A tiny, Naga-free `crates/loft-ir/src/wgsl_abi.rs` (~42 LOC) defines the lightweight reflected ABI summary types (`WgslPurity`, `WgslAdClass`, `WgslFnSummaryProfile`, `WgslScalarTy`, `WgslFnSig`, `WgslModuleAbi`).
- `loft_parse::ast::Module` carries `#[serde(skip)] pub wgsl_abis: BTreeMap<String, loft_ir::wgsl_abi::WgslModuleAbi>` (default-empty via `#[derive(Default)]`).
- `Prog::index(modules)` keeps its **exact 1-argument signature** (preserving all 35+ existing call sites across `crates/`, `tools/`, and `tests/`) and indexes both `Prog::wgsl_uses: BTreeMap<&'a str, &'a WgslUse>` and `Prog::wgsl_abis: BTreeMap<&'a str, &'a WgslModuleAbi>`.
- `loft-check` enforces `WgslFnProfile` soundness (`PHILOSOPHY.md` §6 Rule 5) unconditionally (fail-closed when `wgsl_abis` is absent, exact profile check when populated by `naga_link::populate_wgsl_abis`):
  - `build` / CPU-eval calling `alias::fn(...)` → `Code::E403`
  - Lipschitz-proved `trace` (`GeometryProof::Required`) calling `alias::fn(...)` → `Code::E211`
  - `Det` law/kernel reaching impure/non-det/clock-reading/unreflected `alias::fn(...)` → `Code::E504`
  - `diff(alias::fn, x)` / non-`SmoothC1` → `Code::E307`
  - Tier-3 unreflectable WGSL fn called from Loft → `Code::E701` (carrying exact `UnreflectableFn::reason`)
- `loft-passes` (`frame_pass.rs` + `authored_compute.rs`) resolves `use wgsl` passes directly via `naga_link::link_wgsl_from_graph` (which runs `//@import` diamond merge + `with` substitutions + `apply_overrides` + `retain_entries` + `naga::compact::compact(..., KeepUnused::No)` + `naga_reflect::reflect_module`), also enforcing `Det` / `reads_frame_clock` (`E504`) per pass!

### 1.3 Critical Hidden Bugs Caught During Source Audit (Mandatory Fixes Included Below)

1. **CRITICAL LEXER BUG (`crates/loft-parse/src/lex.rs:147`)**:
   - Currently `else if lexer.slice() == "wgsl" { island = true; }` triggers `Kind::Raw` on the **very next `{`** anywhere in the file after `wgsl`!
   - If left unfixed, `use wgsl "foo.wgsl" as foo override { K: 33.0 }` or `use wgsl "foo.wgsl" as foo\nschedule Main { ... }` would swallow `{ ... }` as a raw WGSL island and fail to parse!
   - **Fix (He1):** Only set `island = true` when `wgsl` is followed (skipping whitespace/newlines/`#` comments) by `(`, matching `tools/check_loft_grammar.py:36,64` (`WGSL_PARAMS`).
2. **CRITICAL `Sources` vs `nodes` 1:1 INDEX INVARIANT (`crates/loft-check/src/source.rs:138,244` & `scope.rs:64`)**:
   - `Graph::nodes[id]` and `Graph::sources.files[id]` are index-locked 1:1 for all `.loft` modules! Calling `sources.add(...)` for a `.wgsl` file mid-DFS before all `.loft` modules are visited would shift subsequent `.loft` file IDs past `nodes.len()` and panic out of bounds!
   - **Fix (He2):** Queue `(target_path, span)` during `Loader::visit`, and register all `.wgsl` files into `self.graph.sources` **after** all `.loft` modules (including `recipe`) finish loading in `Loader::load`. That keeps `sources.files[0..nodes.len()]` 1:1 with `nodes` while giving every `.wgsl` file a valid `u16` `Sources` ID!
3. **CRITICAL `Item::` ZERO-BLAST-RADIUS REPRESENTATION**:
   - Representing `use wgsl` as `ImportBinding::Wgsl(Box<WgslUse>)` inside existing `Item::Use(Import)` instead of adding `Item::UseWgsl(...)` avoids touching `loft-cli/src/context.rs`, `loft-cli/src/fork.rs`, and 4 exhaustive `Item::` match sites!
4. **CRITICAL `naga_link.rs` GAPS**:
   - `link_wgsl_file` uses `std::fs::canonicalize`/`read_to_string` directly (bypassing `Graph::read_asset` for in-memory tests). He3 adds `link_wgsl_from_graph` using `src.read_asset`!
   - `detect_wgsl_features` did not detect `subgroupAdd`/`atomic<f32>` without `enable subgroups;`. He3 extends `detect_wgsl_features`.
   - `finalize_linked` silently produced 0 entry points when `retain_entries` contained a typo. He3 validates every requested entry exists (`Code::E520`).
5. **CRITICAL `frame_pass.rs` STOCK-STORE ALIASING (`reads [ColorHdr as SrcTex]`)**:
   - `frame_pass.rs:95` skips `stock_store(name)` before inserting into `named`, which would break `lut3d_pass(ColorHdr, GradedHdr)` (`reads [ColorHdr as SrcTex]`). He3 adds a 10-line `stock_aliases` map in `FramePass` so aliasing `ColorHdr`/`Vis64`/`ShadowMap` works identically to user targets!

### 1.4 Strict Disjoint File Ownership & LOC Budget (`≤ +450` `scc` Code Target)

| Worker | Owned Files (100% Disjoint) | Est. Net `+LOC` (`scc` Code) | Forbidden / Untouched |
|---|---|---:|---|
| **He1** | `crates/loft-parse/src/ast.rs`, `crates/loft-parse/src/lex.rs`, `crates/loft-parse/src/parser.rs`, `docs/spec/loft.lark` | **~+88** | Zero edits outside `loft-parse` + `loft.lark` |
| **He2** | `crates/loft-ir/src/wgsl_abi.rs` (NEW), `crates/loft-ir/src/lib.rs`, `crates/loft-check/src/source.rs`, `crates/loft-check/src/source/scope.rs`, `crates/loft-check/src/prog.rs`, `crates/loft-check/src/check.rs` | **~+178** | DO NOT touch `defaults.rs`, `infer.rs`, `Cargo.toml`, `loft-ir/src/{schema,bundle,execution}.rs` |
| **He3** | `crates/loft-passes/src/naga_link.rs`, `crates/loft-passes/src/frame_pass.rs`, `crates/loft-passes/src/authored_compute.rs` | **~+168** | **NEVER touch `cache.rs`, `naga_reflect.rs`, `lib.rs`, `pipeline/*`, `shade_schedule.rs`** |
| **He4** | `scenes/smoke_use_wgsl.loft` (NEW), `scenes/smoke_use_wgsl_lib.wgsl` (NEW), `scenes/smoke_use_wgsl_entry.wgsl` (NEW), `stdlib/lighting/online_nrc_ops_portable.wgsl` (NEW), `stdlib/lighting/online_nrc_ops_fast.wgsl` (NEW), `stdlib/lighting/online_nrc.wgsl`, `stdlib/lighting/online_nrc.loft`, `stdlib/post/lut.loft` | **0 Rust LOC** (`−100` `.loft` LOC!) | DO NOT touch `crates/`, `stdlib/post/lut.wgsl`, `stdlib/post/pipeline.loft`, `scenes/smoke_online_nrc.loft` |
| **Total Rust Core** | **12 Rust files (11 edited + 1 new)** | **~+434 (`≤ +450`)** | **0% overlap with Neon D's He5–He8 (`loft-runner`, `loft-emit`, `loft-eval`, `shade_schedule.rs`, `bsdf.rs`, `world.rs`, `loft-passes/src/lib.rs`)** |

---

## 2. Exhaustive Workspace-Wide Match-Arm & Struct-Literal Audit

Verified via `rg` across `crates/`, `tools/`, `extras/`, and `tests/` on `bf363272`:

| Modified Type | Every Match / Struct-Literal Site in Entire Workspace | Action & Owner |
|---|---|---|
| `loft_parse::ast::Item` | **No new variant added** (uses `ImportBinding::Wgsl` inside `Item::Use`) | **0 external sites broken** (`loft-cli/src/context.rs:318` & `fork.rs:69` untouched!) |
| `loft_parse::ast::ImportBinding` | `crates/loft-check/src/source/scope.rs:105` (ONLY match in workspace!) | **He2** adds `ImportBinding::Wgsl(_) => {}` |
| `loft_parse::ast::Import { .. }` | `crates/loft-parse/src/parser.rs:342` (ONLY struct literal in workspace!) | **He1** (same shape, `path: vec![]` for `Wgsl`) |
| `loft_parse::ast::PassResources { .. }` | `crates/loft-parse/src/parser.rs:539` (ONLY struct literal in workspace!) | **He1** populates `read_aliases, write_aliases` |
| `loft_parse::ast::Module { .. }` | `crates/loft-parse/src/parser.rs:11`, `crates/loft-check/src/defaults.rs:108`, `crates/loft-eval/src/ad.rs:404` — **all 3 use `..Module::default()`!** | **0 edits needed** (`BTreeMap` implements `Default`) |
| `Item::Use(i)` destructures | `crates/loft-check/src/source.rs:251`, `crates/loft-check/src/prog.rs:54`, `crates/loft-check/src/source/scope.rs:464`, `crates/loft-cli/src/fork.rs:69` (`import.path.first()` is `None` for `Wgsl`, safely skipped!) | **He2** handles `ImportBinding::Wgsl` in `source.rs`, `scope.rs`, `prog.rs` |
| `Prog::index(modules)` | 35+ call sites across `crates/`, `tools/`, `tests/` | **Signature unchanged!** |

---

## 3. Worker He1 Spec (`loft-parse` + `docs/spec/loft.lark`)

**Owned Files:**
- `crates/loft-parse/src/ast.rs`
- `crates/loft-parse/src/lex.rs`
- `crates/loft-parse/src/parser.rs`
- `docs/spec/loft.lark`

**Target LOC:** `~+88` `scc` Code in Rust.

### 3.1 `crates/loft-parse/src/ast.rs`

1. On `pub struct Module` (around line 39, right after `pub diffs: Vec<(Ident, Ident)>,`), add:
   ```rust
   /// Pre-reflected ABI summaries for `use wgsl` imports, keyed by linked alias key.
   #[serde(skip)]
   pub wgsl_abis: BTreeMap<String, loft_ir::wgsl_abi::WgslModuleAbi>,
   ```
2. Replace lines 67–71 (`Import` and `ImportBinding`) with:
   ```rust
   #[derive(serde::Serialize, Clone, Debug)]
   pub struct WgslUse {
       pub path: String,
       pub path_span: Span,
       pub alias: Ident,
       #[serde(default, skip_serializing_if = "Vec::is_empty")]
       pub with: Vec<(Ident, String, Span)>,
       #[serde(default, skip_serializing_if = "Vec::is_empty")]
       pub overrides: Vec<(Ident, Expr)>,
   }

   #[derive(serde::Serialize, Clone, Debug)]
   pub struct Import { pub path: Vec<Ident>, pub binding: ImportBinding, pub span: Span }

   #[derive(serde::Serialize, Clone, Debug)]
   pub enum ImportBinding {
       Module(Option<Ident>),
       Selected(Vec<Ident>),
       Wildcard,
       Wgsl(Box<WgslUse>),
   }
   ```
3. Immediately before `pub struct PassResources` (around line 389), add `ResourceAlias` and add `read_aliases` / `write_aliases` to `PassResources`:
   ```rust
   #[derive(serde::Serialize, Clone, Debug)]
   pub struct ResourceAlias { pub index: usize, pub global: Ident }

   #[derive(serde::Serialize, Clone, Debug)]
   pub struct PassResources {
       pub reads: Vec<Ident>, pub writes: Vec<Ident>,
       #[serde(skip_serializing_if = "Vec::is_empty")] pub read_views: Vec<ResourceView>,
       #[serde(skip_serializing_if = "Vec::is_empty")] pub write_views: Vec<ResourceView>,
       #[serde(default, skip_serializing_if = "Vec::is_empty")] pub read_aliases: Vec<ResourceAlias>,
       #[serde(default, skip_serializing_if = "Vec::is_empty")] pub write_aliases: Vec<ResourceAlias>,
       pub body: Block,
       #[serde(skip_serializing_if = "Vec::is_empty")] pub tiers: Vec<PassTier>,
   }
   ```
4. **Do NOT add any new variant to `Item`.** `Item::declarations(&self)` already returns `&[]` for `Self::Use(_)`.

### 3.2 `crates/loft-parse/src/lex.rs`

Fix line 147 so `wgsl` only activates `Kind::Raw` island lexing when followed by `(` (matching `tools/check_loft_grammar.py:36,64`):

1. Replace lines 146–148:
   ```rust
        } else if lexer.slice() == "wgsl" {
            island = next_is_lparen(lexer.remainder());
        }
   ```
2. Add helper right above `fn raw_end(text: &str) -> Option<usize>`:
   ```rust
   fn next_is_lparen(mut s: &str) -> bool {
       loop {
           s = s.trim_start_matches(|c: char| matches!(c, ' ' | '\t' | '\r' | '\n'));
           if let Some(rest) = s.strip_prefix('#') {
               s = rest.split_once('\n').map_or("", |(_, tail)| tail);
           } else {
               return s.starts_with('(');
           }
       }
   }
   ```

### 3.3 `crates/loft-parse/src/parser.rs`

1. Add a lightweight string-unquoting helper (remember: `loft-parse` does NOT depend on `serde_json`!):
   ```rust
   fn unquote_string(&mut self, what: &str) -> Res<(String, Span)> {
       let tok = self.cur();
       if tok.kind != Kind::String { return self.err(what); }
       self.pop();
       let inner = &tok.text[1..tok.text.len() - 1];
       let (mut out, mut chars) = (String::with_capacity(inner.len()), inner.chars());
       while let Some(c) = chars.next() {
           if c == '\\' {
               match chars.next() {
                   Some('\\') => out.push('\\'), Some('"') => out.push('"'),
                   Some('n') => out.push('\n'), Some('t') => out.push('\t'), Some('r') => out.push('\r'),
                   _ => return Err(diag(Code::E001, tok.span, "invalid escape in string literal", "use valid string escapes")),
               }
           } else { out.push(c); }
       }
       if out.is_empty() { return Err(diag(Code::E001, tok.span, format!("{what} cannot be empty"), "supply a relative .wgsl path")); }
       Ok((out, tok.span))
   }
   ```
2. Update `fn resources(&mut self, keyword: &str)` (lines 234–252) to parse optional `as IDENT` after each resource or `view(...)`:
   ```rust
   fn resources(&mut self, keyword: &str) -> Res<(Vec<Ident>, Vec<ResourceView>, Vec<ResourceAlias>)> {
       if !self.eat(keyword) { return Ok((vec![], vec![], vec![])); }
       self.expect("[")?;
       let (mut names, mut views, mut aliases) = (vec![], vec![], vec![]);
       while !self.eat("]") {
           let index = names.len();
           let start = self.cur().span;
           if self.is("view") && self.peek_is(1, "(") {
               self.pop(); self.expect("(")?;
               let table = self.reference()?; self.expect(",")?;
               let offset = self.expr(0)?; self.expect(",")?;
               let size = self.expr(0)?;
               let end = self.cur().span; self.expect(")")?;
               views.push(ResourceView { index, table: table.clone(), offset, size, span: start.to(end) });
               names.push(table);
           } else { names.push(self.reference()?); }
           if self.eat("as") { aliases.push(ResourceAlias { index, global: self.ident()? }); }
           if !self.eat(",") { self.expect("]")?; break; }
       }
       Ok((names, views, aliases))
   }
   ```
3. Update the call site in `schedule_item` (lines 534–539):
   ```rust
   let (reads, read_views, read_aliases) = self.resources("reads")?; self.skip_header_newlines();
   let (writes, write_views, write_aliases) = self.resources("writes")?; self.skip_header_newlines();
   if determinism.is_none() && self.is("nondet") { determinism = Some(self.parse_determinism()?); self.skip_header_newlines(); }
   self.eat_trigger(&mut trig)?; self.skip_header_newlines();
   let (pass_block, tiers) = self.pass_body()?;
   resources = Some(PassResources { reads, writes, read_views, write_views, read_aliases, write_aliases, body: pass_block, tiers });
   ```
4. Add `parse_wgsl_with` and `parse_use_wgsl` helpers and wire into `if self.eat("use")` in `fn item` (lines 330–343):
   ```rust
   fn parse_wgsl_with(&mut self) -> Res<Vec<(Ident, String, Span)>> {
       let mut out = Vec::new();
       loop {
           let sub = self.ident()?;
           self.expect("=")?;
           let (path, span) = self.unquote_string("a WGSL substitution path")?;
           out.push((sub, path, span));
           if !self.eat(",") || self.is("as") || self.is("override") || self.is(";") || self.is("") { break; }
       }
       Ok(out)
   }

   fn parse_use_wgsl(&mut self, start: Span) -> Res<Item> {
       self.expect("wgsl")?;
       let (path, path_span) = self.unquote_string("a WGSL file path")?;
       let mut with = if self.eat("with") { self.parse_wgsl_with()? } else { vec![] };
       self.expect("as")?;
       let alias = self.ident()?;
       if with.is_empty() && self.eat("with") { with = self.parse_wgsl_with()?; }
       let overrides = if self.eat("override") {
           self.expect("{")?;
           self.fields("}")?
       } else { vec![] };
       let span = start.to(self.tokens[self.at - 1].span);
       Ok(Item::Use(Import { path: vec![], binding: ImportBinding::Wgsl(Box::new(WgslUse { path, path_span, alias, with, overrides })), span }))
   }
   ```
   And at `if self.eat("use")` (line 330):
   ```rust
   if self.eat("use") {
       if self.is("wgsl") && self.tokens.get(self.at + 1).is_some_and(|t| t.kind == Kind::String) {
           return self.parse_use_wgsl(start);
       }
       let mut path = vec![self.ident()?];
       ...
   ```

### 3.4 `docs/spec/loft.lark`

1. Update `use_decl` (line 11) and add `wgsl_with`, `wgsl_sub`, `wgsl_override`, `wgsl_ov_init` right below it:
   ```lark
   use_decl: "use" "wgsl" STRING (wgsl_with "as" LIDENT | "as" LIDENT wgsl_with?) wgsl_override?
           | "use" mod_path ("::" ("*" | "{" import_names "}") | "as" LIDENT)?
   wgsl_with: "with" wgsl_sub ("," wgsl_sub)* ","?
   wgsl_sub: LIDENT "=" STRING
   wgsl_override: "override" "{" (_NL? wgsl_ov_init (("," | _sep) wgsl_ov_init)* ("," | _sep)?)? "}"
   wgsl_ov_init: IDENT ":" expr
   ```
   > **CRITICAL:** `wgsl_ov_init` MUST use `IDENT` (NOT `LIDENT`) because WGSL overrides are commonly uppercase (`GAIN`, `WG_WORDS`, `K`).
2. Update `resource_item` (line 89):
   ```lark
   resource_item: ("view" "(" name_ref "," expr "," expr ")" | name_ref) ("as" IDENT)?
   ```
   > **CRITICAL:** Must use `IDENT` after `"as"` so both `SrcTex` (`UIDENT`) and `in_buf` (`LIDENT`) are accepted by Earley and `llguidance`.
3. **Do NOT touch any of the 7 productions checked verbatim by `literal_rows()` in `tools/check_loft_grammar.py:92-101`.**

---

## 4. Worker He2 Spec (`loft-ir` + `loft-check`)

**Owned Files:**
- `crates/loft-ir/src/wgsl_abi.rs` (NEW)
- `crates/loft-ir/src/lib.rs` (1-line `pub mod wgsl_abi;`)
- `crates/loft-check/src/source.rs`
- `crates/loft-check/src/source/scope.rs`
- `crates/loft-check/src/prog.rs`
- `crates/loft-check/src/check.rs`

**Forbidden Files:** Do NOT touch `crates/loft-check/src/defaults.rs`, `crates/loft-check/src/infer.rs`, `crates/loft-ir/src/{schema,bundle,execution}.rs`, or any `Cargo.toml`.

**Target LOC:** `~+178` `scc` Code.

### 4.1 `crates/loft-ir/src/wgsl_abi.rs` (NEW) & `crates/loft-ir/src/lib.rs`

1. In `crates/loft-ir/src/lib.rs`, add `pub mod wgsl_abi;` next to `pub mod precision;` (line 5).
2. Create `crates/loft-ir/src/wgsl_abi.rs` (~42 LOC, zero `naga` dep, zero domain words):
   ```rust
   //! Lightweight, Naga-free reflected WGSL module ABI summaries shared between `loft-check` and `loft-passes`.
   use crate::GpuFeatures;

   #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
   pub enum WgslPurity { Pure, ReadsBindings, SideEffecting }

   #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
   pub enum WgslAdClass { SmoothC1, PiecewiseC0, NonDiff }

   #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
   pub struct WgslFnSummaryProfile {
       pub purity: WgslPurity,
       pub det: bool,
       pub ad: WgslAdClass,
       pub reads_frame_clock: bool,
       #[serde(skip)]
       pub features: GpuFeatures,
   }

   #[derive(Clone, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
   pub enum WgslScalarTy {
       Bool, F32, U32, I32, Vec2F, Vec3F, Vec4F,
       Array(Box<WgslScalarTy>, u32),
       Struct(String),
   }

   #[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
   pub struct WgslFnSig {
       pub name: String,
       pub params: Vec<(String, WgslScalarTy)>,
       pub ret: Option<WgslScalarTy>,
       pub profile: WgslFnSummaryProfile,
   }

   #[derive(Clone, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
   pub struct WgslModuleAbi {
       pub functions: Vec<WgslFnSig>,
       pub skipped_functions: Vec<(String, String)>,
       pub entry_points: Vec<String>,
       pub overrides: Vec<String>,
   }
   ```

### 4.2 `crates/loft-check/src/source.rs`

1. Import `ImportBinding` and `WgslUse` from `loft_parse::ast` on line 4.
2. On `pub struct Graph` (lines 48–59), add:
   ```rust
   wgsl_files: HashMap<PathBuf, u16>,
   ```
   Initialize `wgsl_files: HashMap::new()` in `Graph::load` (line 103).
3. Add a public lookup helper on `impl Graph`:
   ```rust
   pub fn wgsl_file_id(&self, path: &Path) -> Option<u16> {
       self.wgsl_files.get(path).copied().or_else(|| {
           clean_canonicalize(path).ok().and_then(|c| self.wgsl_files.get(&c).copied())
       })
   }
   ```
4. On `struct Loader<'a>` (lines 152–157), add:
   ```rust
   pending_wgsl: Vec<(PathBuf, Span)>,
   ```
   Initialize `pending_wgsl: vec![]` in `Graph::load` (line 106).
5. In `Loader::visit` (lines 250–261), intercept `ImportBinding::Wgsl(wgsl)` BEFORE `self.targets(...)`:
   ```rust
   for import in uses {
       if let ImportBinding::Wgsl(wgsl) = &import.binding {
           self.pending_wgsl.push((canonical.with_file_name(&wgsl.path), wgsl.path_span));
           for (_, sub_path, sub_span) in &wgsl.with {
               self.pending_wgsl.push((canonical.with_file_name(sub_path), *sub_span));
           }
           continue;
       }
       let parts: Vec<_> = import.path.iter().map(|n| n.name.as_str()).collect();
       let targets = self.targets(&parts, &canonical, import.span)?;
       let ids = targets.iter().map(|p| self.visit(p, import.span, "")).collect::<Res<_>>()?;
       imports.push((import, ids));
   }
   ```
6. **CRITICAL (Preserves `nodes[id] <-> sources.files[id]` 1:1 invariant!)**:
   At the VERY END of `Loader::load` (right before `Ok(())` at line 231, AFTER `self.graph.recipe` has been visited!), flush `self.pending_wgsl`:
   ```rust
   self.register_pending_wgsl()?;
   Ok(())
   ```
   Implement `register_pending_wgsl(&mut self) -> Res<()>` (also queuing transitive `//@import "rel.wgsl"` dependencies so mock `Provider` tests with `//@import` work seamlessly!):
   ```rust
   fn register_pending_wgsl(&mut self) -> Res<()> {
       let mut idx = 0;
       while idx < self.pending_wgsl.len() {
           let (target, span) = self.pending_wgsl[idx].clone();
           idx += 1;
           let (canon, text) = self.provider.read(&target).map_err(|e| {
               Diag::new(Code::E011, span, format!("cannot read WGSL module {}: {e}", target.display()),
                   "import an existing .wgsl file relative to this .loft file")
           })?;
           if self.graph.wgsl_files.contains_key(&canon) {
               self.graph.assets.entry(target).or_insert(text);
               continue;
           }
           // Queue any transitive `//@import "rel.wgsl"` children into Graph.sources + assets.
           for line in text.lines() {
               if let Some(after) = line.trim_start().strip_prefix("//@import").and_then(|s| s.trim_start().strip_prefix('"'))
                   && let Some(close) = after.find('"')
               {
                   self.pending_wgsl.push((canon.with_file_name(&after[..close]), span));
               }
           }
           let shown = canon.strip_prefix(&self.graph.root)
               .or_else(|_| target.strip_prefix(&self.graph.root))
               .unwrap_or(&canon);
           let file_id = self.graph.sources.add(shown.to_string_lossy().into_owned(), text.clone());
           self.graph.wgsl_files.insert(canon.clone(), file_id);
           self.graph.assets.insert(canon, text.clone());
           self.graph.assets.insert(target, text);
       }
       Ok(())
   }
   ```
   - **Check:** For every existing test without `use wgsl`, `self.pending_wgsl` is empty → `self.graph.sources.files.len()` and `nodes` are 100% unchanged!
   - **Check:** When `use wgsl` IS present, every `.loft` file still has `id < self.graph.nodes.len()`, and every `.wgsl` file has `id >= self.graph.nodes.len()`, registered in `Sources` and cached in `assets`!

### 4.3 `crates/loft-check/src/source/scope.rs`

1. On `struct Scope<'a>` (lines 170–182), add:
   ```rust
   wgsl_modules: HashMap<&'a str, (String, Span)>,
   ```
2. In `Linker::scope` (lines 84–166):
   - Initialize `wgsl_modules: HashMap::new()` in `Scope { ... }`.
   - In `match &import.binding` (line 105), add the exhaustive arm:
     ```rust
     ImportBinding::Wgsl(_) => {}
     ```
   - Right after the `for (import, ids) in &node.imports` loop (around line 160), scan `node.module.items` for `Item::Use(Import { binding: ImportBinding::Wgsl(w), .. })`:
     ```rust
     for item in &node.module.items {
         if let Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) = item {
             let alias = w.alias.name.as_str();
             if let Some((_, first)) = scope.modules.get(alias) {
                 return Err(e011(w.alias.span, format!("module alias `{alias}` is bound twice"), "choose distinct module aliases")
                     .note(*first, "first import here"));
             }
             let mangled = key(scope.module_path, alias);
             if let Some((_, first)) = scope.wgsl_modules.insert(alias, (mangled, w.alias.span)) {
                 return Err(e011(w.alias.span, format!("module alias `{alias}` is bound twice"), "choose distinct module aliases")
                     .note(first, "first import here"));
             }
         }
     }
     ```
3. In `Scope::resolve(&self, name: &str, span: Span, space: bool)` (lines 185–198), BEFORE `self.modules.get(alias)`:
   ```rust
   if let Some((alias, member)) = name.split_once("::") {
       if !space && let Some((wgsl_key, _)) = self.wgsl_modules.get(alias) {
           return Ok(Some(format!("{wgsl_key}::{member}")));
       }
       let (modules, _) = self.modules.get(alias).ok_or_else(|| error(span, alias))?;
       ...
   ```
4. In `Scope::item(&self, item: &mut Item)` (line 464), replace `Item::Use(_) | Item::Space(_) | Item::Target(_) => {}` with:
   ```rust
   Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) => {
       for (_, expr) in &mut w.overrides { self.expr(expr, &[])?; }
       if let Some((wgsl_key, _)) = self.wgsl_modules.get(w.alias.name.as_str()) {
           w.alias.name.clone_from(wgsl_key);
       }
   }
   Item::Use(_) | Item::Space(_) | Item::Target(_) => {}
   ```
   - **Why this is critical:**
     1. Rewrites `lut::vs_lut` inside `stdlib/post/lut.loft` → `loft_m_<hex>_lut::vs_lut`, and rewrites `w.alias.name` → `loft_m_<hex>_lut`.
     2. When `defaults.rs` inlines `lut3d_pass` into any scene, `loft_m_<hex>_lut::vs_lut` resolves unambiguously to `stdlib/post/lut.loft`'s `WgslUse`, with zero alias collision even if the caller scene also has `use wgsl "..." as lut`!
     3. `Item::Use(_)` is already retained for non-entry modules in `link` (`scope.rs:605`).
     4. `res.read_aliases` / `res.write_aliases` are intentionally NOT mangled in `Scope::schedule_pass` because they name raw WGSL global variables (`SrcTex`, `HashRd`, etc.).

### 4.4 `crates/loft-check/src/prog.rs`

1. Import `loft_ir::wgsl_abi::WgslModuleAbi`.
2. Add two fields to `pub struct Prog<'a>` (around line 24):
   ```rust
   pub wgsl_uses: BTreeMap<&'a str, &'a WgslUse>,
   pub wgsl_abis: BTreeMap<&'a str, &'a WgslModuleAbi>,
   ```
3. In `Prog::index(modules: &'a [Module]) -> Res<Prog<'a>>`:
   - Initialize `wgsl_uses: BTreeMap::new()`, `wgsl_abis: modules.iter().flat_map(|m| m.wgsl_abis.iter().map(|(k, v)| (k.as_str(), v))).collect()`.
   - Replace line 54 `Item::Use(_) | Item::Camera(_) => {}` with:
     ```rust
     Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) => {
         p.wgsl_uses.insert(&w.alias.name, w);
     }
     Item::Use(_) | Item::Camera(_) => {}
     ```

### 4.5 `crates/loft-check/src/check.rs`

1. In `pub fn check(p: &Prog, types: &mut Vec<Ty>) -> Res<CheckedEffects>`:
   - Right after checking `p.consts` (around line 122), validate all `use wgsl ... override { ... }` expressions at stage-0 (this also fills `types[val.id]` for downstream `stage0` evaluation in `loft-passes`!):
     ```rust
     for w in p.wgsl_uses.values() {
         ck.comptime = true;
         ck.scopes = vec![HashMap::new()];
         let mut seen = HashSet::new();
         for (key, val) in &w.overrides {
             if !seen.insert(&key.name) {
                 return Err(e011(key.span, format!("duplicate WGSL override `{}`", key.name), "specify each override once"));
             }
             let t = ck.expr(val)?;
             if !matches!(t, Ty::F32 | Ty::U32 | Ty::I32 | Ty::Bool | Ty::AbstractInt) {
                 return Err(e003(val.span, format!("WGSL override `{}` must be a scalar f, u, i or bool, found {t}", key.name),
                     "pass a scalar stage-0 expression"));
             }
             if let Some(abi) = p.wgsl_abis.get(w.alias.name.as_str())
                 && !abi.overrides.iter().any(|o| o == &key.name)
             {
                 return Err(e011(key.span, format!("unknown WGSL override `{}` in `{}`", key.name, w.path),
                     "name an `override` constant declared in the imported WGSL module"));
             }
         }
     }
     ```
   - In the `det_roots` soundness loop (`check.rs:144-162`), right before checking `MotionClass::Unavailable`, enforce `WgslFnProfile` determinism on every reachable call to a `use wgsl` alias:
     ```rust
     if let Some(call) = calls.calls.iter().find(|c| {
         let Some((alias, member)) = c.name.split_once("::") else { return false };
         if !p.wgsl_uses.contains_key(alias) { return false; }
         let det_ok = p.wgsl_abis.get(alias)
             .and_then(|abi| abi.functions.iter().find(|f| f.name == member))
             .is_some_and(|f| f.profile.det
                 && f.profile.purity != loft_ir::wgsl_abi::WgslPurity::SideEffecting
                 && !f.profile.reads_frame_clock);
         !det_ok
     }) {
         return Err(e504(call.span, format!("deterministic operation reaches non-deterministic or impure WGSL function `{}`", call.name),
             "mark the law or kernel `nondet`, or call a pure deterministic WGSL helper"));
     }
     ```
   - In the Lipschitz `proof_dependencies` loop (`check.rs:163-169`), also forbid imported WGSL functions in Lipschitz-proved `trace` queries (`Code::E211`):
     ```rust
     for k in p.kinds.values() {
         if let Some(trace) = k.query(QueryKind::Trace) {
             let deps = crate::references::proof_dependencies(p, trace);
             if let Some(f) = deps.iter().find(|f| f.raw.is_some()) {
                 return Err(diag(Code::E211, f.name.span, "raw WGSL has no proven spatial Lipschitz bound",
                     "write the trace term in Loft or move it to the material"));
             }
             if let Some(call) = std::iter::once(trace).chain(deps).flat_map(|f| crate::references::References::function(f).calls)
                 .find(|c| c.name.split_once("::").is_some_and(|(a, _)| p.wgsl_uses.contains_key(a)))
             {
                 return Err(diag(Code::E211, call.span, "imported WGSL function has no proven spatial Lipschitz bound",
                     "write the trace term in Loft or move it to the material"));
             }
         }
     }
     ```
2. Add a helper `wgsl_scalar_to_ty(t: &loft_ir::wgsl_abi::WgslScalarTy) -> Ty`:
   ```rust
   fn wgsl_scalar_to_ty(t: &loft_ir::wgsl_abi::WgslScalarTy) -> Ty {
       use loft_ir::wgsl_abi::WgslScalarTy as W;
       match t {
           W::Bool => Ty::Bool, W::F32 => Ty::F32, W::U32 => Ty::U32, W::I32 => Ty::I32,
           W::Vec2F => Ty::VecN(2), W::Vec3F => Ty::VecN(3), W::Vec4F => Ty::VecN(4),
           W::Array(elem, len) => Ty::Array(Box::new(wgsl_scalar_to_ty(elem)), *len),
           W::Struct(name) => Ty::Struct(name.clone()),
       }
   }
   ```
3. In `Ck::call` (around line 1419, right after `if let Some(f) = function { return self.call_user(...); }`), handle calls to `use wgsl` aliases (`alias::fn(...)`) with strict stage & soundness enforcement:
   ```rust
   if let Some((alias, member)) = callee.name.split_once("::") && self.p.wgsl_uses.contains_key(alias) {
       if self.comptime {
           return Err(e403(callee.span, format!("WGSL function `{member}` is GPU-only and cannot run in build / CPU evaluation"),
               "call it from a GPU fn, material, or pass instead"));
       }
       let Some(abi) = self.p.wgsl_abis.get(alias) else {
           return Err(diag(Code::E701, callee.span, format!("WGSL module for `{member}` has no reflected ABI for direct Loft calls"),
               "invoke WGSL entry points via `dispatch`/`draw` or supply reflected WGSL ABIs"));
       };
       if let Some(sig) = abi.functions.iter().find(|f| f.name == member) {
           if ts.len() != sig.params.len() {
               return Err(e003(span, format!("WGSL function `{member}` takes {} argument(s), got {}", sig.params.len(), ts.len()), "match the WGSL signature"));
           }
           for ((arg, actual), (_, want_w)) in args.iter().zip(&ts).zip(&sig.params) {
               let want = wgsl_scalar_to_ty(want_w);
               self.check_assign(&arg.value, actual, &want)?;
           }
           return Ok(sig.ret.as_ref().map_or(Ty::Void, wgsl_scalar_to_ty));
       }
       if let Some((_, reason)) = abi.skipped_functions.iter().find(|(n, _)| n == member) {
           return Err(diag(Code::E701, callee.span, format!("WGSL function `{member}` cannot be called from Loft: {reason}"),
               "wrap it in a WGSL helper using Tier-1 types (f32, u32, i32, bool, vec2f, vec3f, vec4f)"));
       }
       return Err(e011(callee.span, format!("unknown WGSL function `{member}`"), "check the function name exported by the `.wgsl` file"));
   }
   ```
4. In `ExprKind::FiniteDiff` (`check.rs:1079`), right before `self.p.fns.get(...)`, if `function.name.split_once("::").is_some_and(|(a, _)| self.p.wgsl_uses.contains_key(a))`:
   ```rust
   if let Some((alias, member)) = function.name.split_once("::") && self.p.wgsl_uses.contains_key(alias) {
       return Err(diag(Code::E307, function.span, format!("cannot differentiate imported WGSL function `{member}`"),
           "differentiate a smooth Loft function or supply an explicit analytical derivative"));
   }
   ```

---

## 5. Worker He3 Spec (`loft-passes`)

**Owned Files:**
- `crates/loft-passes/src/naga_link.rs`
- `crates/loft-passes/src/frame_pass.rs`
- `crates/loft-passes/src/authored_compute.rs`

**STRICT FORBIDDEN LIST (DO NOT TOUCH):**
- `crates/loft-passes/src/cache.rs` (dirty on `main` in neighbor tab!)
- `crates/loft-passes/src/naga_reflect.rs`
- `crates/loft-passes/src/lib.rs` (Neon D deletes `mod shade_schedule;` here!)
- `crates/loft-passes/src/pipeline/*` (none of `mod.rs`, `schedule.rs`, `lower_passes.rs`, `stage0.rs` need any change!)

**Target LOC:** `~+168` `scc` Code.

### 5.1 `crates/loft-passes/src/naga_link.rs`

1. **Missing-entry guard in `finalize_linked` (line 425)**:
   Replace `if !opts.retain_entries.is_empty() { dst.entry_points.retain(...); }` with:
   ```rust
   if !opts.retain_entries.is_empty() {
       for wanted in &opts.retain_entries {
           if !dst.entry_points.iter().any(|ep| &ep.name == wanted) {
               let known: Vec<&str> = dst.entry_points.iter().map(|ep| ep.name.as_str()).collect();
               return Err(Diag::new(Code::E520, Span::NONE,
                   format!("WGSL module has no entry point `{wanted}` (available: {})", known.join(", ")),
                   "name an entry point declared in the imported WGSL file"));
           }
       }
       dst.entry_points.retain(|ep| opts.retain_entries.iter().any(|n| n == &ep.name));
   }
   ```
2. **Extend `detect_wgsl_features` (lines 547–562)** so `subgroupAdd`/`subgroup*` and `atomic<f32>` parse cleanly even without `enable subgroups;`:
   ```rust
   let mut f = GpuFeatures::empty();
   if source.contains("ray_query") || source.contains("acceleration_structure") { f |= GpuFeatures::RAY_QUERY; }
   if source.contains("atomic<f32>") { f |= GpuFeatures::FLOAT32_ATOMICS; }
   if source.contains("subgroupAdd") || source.contains("subgroupBallot") || source.contains("subgroupBroadcast")
       || source.contains("subgroupElect") || source.contains("subgroup_invocation_id")
   {
       f |= GpuFeatures::SUBGROUPS;
   }
   ```
3. **Add `link_wgsl_from_graph` (~35 LOC)** so both disk files AND in-memory `Graph` (`Provider` / `with_assets`) work through the exact same `//@import` + `with` + `apply_overrides` + `naga::compact::compact` pipeline:
   - Refactor `visit_wgsl_dfs` to take a generic reader `read: &dyn Fn(&Path) -> std::io::Result<String>` and a `canon_path: &dyn Fn(&Path) -> std::io::Result<PathBuf>` (or fall back to `path.to_path_buf()` if `canonical_clean` fails when `read(path)` succeeds for virtual `/workspace/...` test paths!).
   - Keep `pub fn link_wgsl_file(entry_path: &Path, sources: &mut Sources, opts: &LinkOptions) -> Res<LinkedModule>` calling the shared core with `std::fs::read_to_string` (100% backward compatible!).
   - Add:
     ```rust
     /// Links a WGSL file using `Graph::read_asset` (supports both disk files and in-memory test providers).
     pub fn link_wgsl_from_graph(entry_path: &Path, src: &crate::source::Graph, opts: &LinkOptions) -> Res<LinkedModule> {
         let mut sources = Sources::default();
         link_wgsl_with_reader(entry_path, &mut sources, opts, &|p| src.read_asset(p))
     }
     ```
   - Inside `visit_wgsl_dfs_with_reader`: when resolving a `with` substitution `sub`, if `sub.is_relative()`, try `dir.join(sub)` first (via `read(&dir.join(sub)).is_ok()` instead of `exists()` so virtual providers work too!), else `sub.clone()`.
4. **Add `to_wgsl_module_abi` & `populate_wgsl_abis` (~30 LOC)** converting `crate::naga_reflect::ReflectedWgsl` → `loft_ir::wgsl_abi::WgslModuleAbi` without touching `naga_reflect.rs`:
   ```rust
   fn map_reflected_ty(t: &crate::naga_reflect::ReflectedType) -> loft_ir::wgsl_abi::WgslScalarTy {
       use crate::naga_reflect::ReflectedType as R;
       use loft_ir::wgsl_abi::WgslScalarTy as W;
       match t {
           R::Bool => W::Bool, R::F32 => W::F32, R::U32 => W::U32, R::I32 => W::I32,
           R::Vec2F => W::Vec2F, R::Vec3F => W::Vec3F, R::Vec4F => W::Vec4F,
           R::Array { elem, len } => W::Array(Box::new(map_reflected_ty(elem)), *len),
           R::Struct(n) => W::Struct(n.clone()),
       }
   }

   pub fn to_wgsl_module_abi(r: &ReflectedWgsl) -> loft_ir::wgsl_abi::WgslModuleAbi {
       use crate::naga_reflect::{AdClass, WgslPurity as RP};
       use loft_ir::wgsl_abi::{WgslAdClass, WgslFnSig, WgslFnSummaryProfile, WgslModuleAbi, WgslPurity};
       WgslModuleAbi {
           functions: r.functions.iter().map(|f| WgslFnSig {
               name: f.name.clone(),
               params: f.params.iter().map(|(n, t)| (n.clone(), map_reflected_ty(t))).collect(),
               ret: f.ret.as_ref().map(map_reflected_ty),
               profile: WgslFnSummaryProfile {
                   purity: match f.profile.purity { RP::Pure => WgslPurity::Pure, RP::ReadsBindings => WgslPurity::ReadsBindings, RP::SideEffecting => WgslPurity::SideEffecting },
                   det: f.profile.det,
                   ad: match f.profile.ad { AdClass::SmoothC1 => WgslAdClass::SmoothC1, AdClass::PiecewiseC0 => WgslAdClass::PiecewiseC0, AdClass::NonDiff => WgslAdClass::NonDiff },
                   reads_frame_clock: f.profile.reads_frame_clock,
                   features: f.profile.features,
               },
           }).collect(),
           skipped_functions: r.skipped_functions.iter().map(|s| (s.name.clone(), s.reason.clone())).collect(),
           entry_points: r.entry_points.iter().map(|e| e.name.clone()).collect(),
           overrides: r.overrides.iter().map(|o| o.name.clone()).collect(),
       }
   }
   ```
   Also expose `pub fn eval_override_f64(p: &crate::Prog<'_>, types: &mut Vec<loft_parse::ast::Ty>, overrides: &[(String, f64)], expr: &loft_parse::ast::Expr) -> Res<f64>` (shared cleanly between `frame_pass.rs` and `authored_compute.rs`, saving duplicate code!):
   ```rust
   pub(crate) fn eval_override_f64(p: &crate::Prog<'_>, types: &mut Vec<loft_parse::ast::Ty>, cli_overrides: &[(String, f64)], expr: &loft_parse::ast::Expr) -> Res<f64> {
       use loft_eval::eval::RowVal;
       let v = match loft_eval::stage0(p, types, expr, cli_overrides)? {
           RowVal::F(x) => f64::from(x), RowVal::U(x) => f64::from(x), RowVal::I(x) => f64::from(x), RowVal::B(b) => if b { 1.0 } else { 0.0 },
           RowVal::V(_) | RowVal::X(_) => return Err(Diag::new(Code::E602, expr.span, "WGSL override must be a scalar value", "use a finite f, u, i or bool expression")),
       };
       if !v.is_finite() { return Err(Diag::new(Code::E602, expr.span, "WGSL override value must be finite", "use a finite scalar")); }
       Ok(v)
   }
   ```

### 5.2 `crates/loft-passes/src/frame_pass.rs`

1. **Replace `template: PathBuf` with `PassSource<'a>`** on `FrameTier<'a>` and `FramePass<'a>`:
   ```rust
   #[derive(Clone)]
   enum PassSource<'a> {
       Template(PathBuf),
       WgslUse {
           primary: &'a WgslUse,
           secondary: Option<&'a WgslUse>,
           overrides: BTreeMap<String, f64>,
       },
   }
   ```
   And add `stock_aliases: BTreeMap<String, &'a str>` to `FramePass<'a>` so `reads [ColorHdr as SrcTex]` works seamlessly alongside user targets!
2. **Binding Alias Resolution in `FramePass::classify` (lines 86–104)**:
   Iterate `(false, resources.reads.iter().enumerate())` chained with `(true, resources.writes.iter().enumerate())`:
   - Look up explicit alias:
     ```rust
     let explicit = (if is_write { &resources.write_aliases } else { &resources.read_aliases })
         .iter().find(|a| a.index == idx).map(|a| a.global.name.as_str());
     ```
   - If `stock_store(name)`:
     - If `let Some(global) = explicit`:
       - Check collision against `named` and `stock_aliases` (`Code::E520`), then insert `stock_aliases.insert(global.to_owned(), name)`.
     - `continue;`
   - If `kinds_named(name).is_some()` (and not a table/target/input/bake): `continue;`
   - Otherwise determine `global`:
     ```rust
     let global = if let Some(alias) = explicit {
         alias
     } else {
         let written = src.files.get(usize::from(n.span.file)).and_then(|(_, s)| s.get(n.span.lo as usize..n.span.hi as usize)).unwrap_or(name);
         let g = written.rsplit("::").next().unwrap_or(written).trim();
         if !g.is_empty() && g.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') { g } else { name }
     };
     if stock_aliases.contains_key(global) || named.insert(global.to_owned(), (name, resource)).is_some_and(|(old, _)| old != name) {
         return fail(Code::E520, n.span, format!("two resources use WGSL name `{global}`"), "list resources with distinct binding names");
     }
     ```
   - Also validate that every `ResourceAlias.index` is in bounds (`index < resources.reads.len()` / `resources.writes.len()`).
3. **Support 2-positional-arg `use wgsl` `dispatch(alias::entry, extent)` & `draw(alias::vs, alias::fs, ...)` in `classify_body`**:
   - Keep ALL existing 3-positional-arg `("dispatch", [file, entry, extent])` and `("draw", [file, vertex, fragment])` logic 100% intact (producing `PassSource::Template(...)`)!
   - Add helper `resolve_wgsl_entry<'a>(p: &Prog<'a>, expr: &Expr) -> Res<(&'a WgslUse, String)>`:
     - Match `ExprKind::Name(q)` with `let Some((alias, entry)) = q.split_once("::")`.
     - Look up `p.wgsl_uses.get(alias).copied()`, else `fail(Code::E011, expr.span, format!("unknown WGSL module alias `{alias}`"), "import the WGSL file with `use wgsl \"file.wgsl\" as alias`")`.
   - For `("dispatch", [entry_ref, extent])`:
     - `(primary, entry_name) = resolve_wgsl_entry(p, entry_ref)?`.
     - Evaluate `primary.overrides` via `naga_link::eval_override_f64(p, types, overrides, expr)?` into `ov_map: BTreeMap<String, f64>`.
     - Also evaluate any remaining named args (`holes` list, using original case `name.name` — store `(String, String, &'a Expr)` or pass original name alongside uppercase key!) into `ov_map` (override wins over `use wgsl` default).
     - Parse `extent` with the exact same `ExtentSpec` helper (`indirect`, `Instances`, `Pixels`, `Target`, `Groups`).
     - Return `(PassSource::WgslUse { primary, secondary: None, overrides: ov_map }, Form::Compute { entry: entry_name, extent, repeat: repeat.unwrap_or(1) }, vec![])`.
   - For `("draw", [vs_ref, fs_ref])`:
     - `(vs_use, vertex) = resolve_wgsl_entry(p, vs_ref)?`; `(fs_use, fragment) = resolve_wgsl_entry(p, fs_ref)?`.
     - `let secondary = (vs_use.alias.name != fs_use.alias.name).then_some(fs_use);`
     - Evaluate `vs_use.overrides` (+ `fs_use.overrides` if `secondary.is_some()` + any remaining non-`cull`/`blend`/`vertices` named args) into `ov_map`.
     - Parse `targets` (`colors`, `depth`, `raster`, `vertices`) with the exact same draw-target helper!
     - Return `(PassSource::WgslUse { primary: vs_use, secondary, overrides: ov_map }, Form::FullScreen { vertex, fragment, targets }, vec![])`.
4. **Link & Compact `PassSource::WgslUse` in `expand_source` (called by `module` and `tier_modules`)**:
   - Note: `module` and `tier_modules` keep their **EXACT existing signatures** (0 changes to `lower_passes.rs`!).
   - `module(...)` calls `self.expand_source(&self.source, &self.form, &self.holes, GpuFeatures::empty(), p, types, src, facts)`.
   - `tier_modules(...)` calls `self.expand_source(&t.source, &t.form, &t.holes, t.requires.gpu_features(), p, types, src, facts)`.
   - In `expand_source`:
     - `PassSource::Template(path)` → calls existing `self.expand_template(path, holes, p, types, src, facts)` (100% unchanged!).
     - `PassSource::WgslUse { primary, secondary, overrides }`:
       - Build `substitutions` from `primary.with`: `sub.name -> src.source_path(sub_span.file).with_file_name(sub_path)`.
       - Build `retain_entries`:
         - `Form::Compute { entry, .. }` → `vec![entry.clone()]`
         - `Form::FullScreen { vertex, fragment, .. }` → if `secondary.is_none()` then `vec![vertex.clone(), fragment.clone()]` else link `primary` with `[vertex]` and `sec` with `[fragment]` and merge via `naga_link::link_modules`!
       - Call `naga_link::link_wgsl_from_graph(&src.source_path(primary.path_span.file).with_file_name(&primary.path), src, &LinkOptions { substitutions, overrides: overrides.clone(), retain_entries, features: tier_features, compact: true, rebind_loft_groups: false })?`!
       - Return `Ok(linked.wgsl)`.
5. **Stock-Store Alias Resolution in `FramePass::lower_form` (around line 394)**:
   Right before `FrameView::stock(name)`, check `if let Some(&store_name) = self.stock_aliases.get(name)`:
   ```rust
   if let Some(&store_name) = self.stock_aliases.get(name) {
       use naga::{AddressSpace, ImageClass, StorageAccess, TypeInner};
       let (view, writes) = match (store_name, global.space, &ir.types[global.ty].inner) {
           ("ColorHdr", AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { .. }, .. }) => (FrameView::HdrSample, false),
           ("ColorHdr", AddressSpace::Handle, TypeInner::Image { class: ImageClass::Storage { access, .. }, .. }) => (FrameView::HdrStore, access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC)),
           ("Vis64", AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { .. }, .. }) => (FrameView::Visibility, false),
           ("ShadowMap", AddressSpace::Handle, TypeInner::Image { class: ImageClass::Depth { .. }, .. }) => (FrameView::ShadowMap, false),
           ("ShadowMap", AddressSpace::Handle, TypeInner::Sampler { .. }) => (FrameView::ShadowSampler, false),
           _ => return Err(self.error(format!("WGSL binding `{name}` has incompatible type for aliased stock store `{store_name}`"), "match the stock store's texture or sampler type")),
       };
       if !(if writes { self.writes.contains(&store_name) } else { self.reads.contains(&store_name) }) {
           return Err(self.error(format!("WGSL binding `{name}` requires `{store_name}` in {}", if writes { "writes" } else { "reads" }), "declare the resource access on the pass"));
       }
       bindings.push((binding.group, binding.binding, view));
       continue;
   }
   ```

### 5.3 `crates/loft-passes/src/authored_compute.rs`

1. **Build `alias_map: BTreeMap<&str, &str>` in `lower` (lines 273–305)** and pass `&alias_map` into `lower_stmts`:
   ```rust
   let mut alias_map: BTreeMap<&str, &str> = BTreeMap::new();
   for (list, aliases) in [(&resources.reads, &resources.read_aliases), (&resources.writes, &resources.write_aliases)] {
       for a in aliases {
           let res = list.get(a.index).ok_or_else(|| err(format!("resource alias `{}` index out of range", a.global.name)))?;
           if alias_map.insert(a.global.name.as_str(), res.name.as_str()).is_some_and(|old| old != res.name.as_str()) {
               return Err(err(format!("two resources use WGSL name `{}`", a.global.name)));
           }
       }
   }
   ```
   Pass `|_, name| Some(alias_map.get(name).copied().unwrap_or(name))` into `reflect_compute` (both in `link_raw_compute` and in the new `use wgsl` dispatch arm!).
2. **Add Per-Entry `naga::compact::compact` to `link_raw_compute` (line 552)**:
   Right after `ir.entry_points.retain(|ep| ep.stage == ShaderStage::Compute && ep.name == entry);`:
   ```rust
   naga::compact::compact(&mut ir, naga::compact::KeepUnused::No);
   ```
   And update `link_raw_compute` to accept `alias_map: &BTreeMap<&str, &str>` and forward `|_, name| Some(alias_map.get(name).copied().unwrap_or(name))` to `reflect_compute`.
3. **Add `use wgsl` 2-arg `dispatch(alias::entry, extent, ...)` arm in `lower_stmts` (right above legacy `("dispatch", [String, String, extent])` at line 384)**:
   ```rust
   ("dispatch", [Arg { name: None, value: Expr { kind: ExprKind::Name(qualified), span: qspan, .. } }, extent, extra @ ..])
       if qualified.contains("::") =>
   {
       let (alias_key, entry_name) = qualified.split_once("::").expect("checked ::");
       let wgsl_use = p.wgsl_uses.get(alias_key).copied()
           .ok_or_else(|| Diag::new(Code::E011, *qspan, format!("unknown WGSL module alias `{alias_key}`"), "import the WGSL file with `use wgsl \"file.wgsl\" as alias`"))?;
       let (dispatch, indirect) = parse_dispatch(&extent.value, &mut all_mapped)?;
       let mut ov_map = BTreeMap::new();
       for (k, v) in &wgsl_use.overrides {
           ov_map.insert(k.name.clone(), crate::naga_link::eval_override_f64(p, types, overrides, v)?);
       }
       for arg in extra {
           let Some(k) = &arg.name else { return Err(err("unexpected positional argument in `use wgsl` dispatch".into())); };
           ov_map.insert(k.name.clone(), crate::naga_link::eval_override_f64(p, types, overrides, &arg.value)?);
       }
       let mut substitutions = BTreeMap::new();
       for (sub_alias, sub_path, sub_span) in &wgsl_use.with {
           substitutions.insert(sub_alias.name.clone(), src.source_path(sub_span.file).with_file_name(sub_path));
       }
       let tier_feat = tier_caps.map_or(host_features, TierRequirements::gpu_features);
       let link_opts = crate::naga_link::LinkOptions {
           substitutions, overrides: ov_map, retain_entries: vec![entry_name.to_owned()],
           features: tier_feat, compact: true, rebind_loft_groups: false,
       };
       let entry_path = src.source_path(wgsl_use.path_span.file).with_file_name(&wgsl_use.path);
       let linked = crate::naga_link::link_wgsl_from_graph(&entry_path, src, &link_opts)?;
       let ep_profile = linked.reflected.entry_points.first().map(|e| e.profile);
       let tier_det_cap = tier_caps.is_none_or(|req| !req.gpu_features().requires_nondet());
       if decl.is_det() && tier_det_cap && ep_profile.is_some_and(|pr| !pr.det) {
           return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` invokes non-deterministic WGSL entry `{entry_name}`", decl.label.name), "mark the pass `nondet` or avoid f16 / float32_atomics / ray_query / subgroups"));
       }
       let shmem = entry_workgroup_bytes(&linked.module, &linked.info, 0);
       let bindings = reflect_compute(&linked.module, linked.info.get_entry_point(0), allowed, &self.bundle.tables,
           |_, name| Some(alias_map.get(name).copied().unwrap_or(name)), !multi && !indirect).map_err(err)?;
       let consumes_nondet = bindings.iter()
           .filter(|b| matches!(b.access, BindAccess::ReadStorage | BindAccess::SampledTex))
           .find_map(|b| self.producers.get(&b.resource).copied())
           .or_else(|| dispatch.indirect_source().and_then(|(buf, _)| self.producers.get(&buf).copied()));
       if tier_det_cap && decl.is_det() && let Some(prod) = consumes_nondet {
           return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` consumes a NonDet table", decl.label.name), "use a Det producer or tag the consumer nondet").note(prod, "NonDet producer"));
       }
       let (_, exported) = crate::shader::wgsl_entries(&linked.module).next().expect("selected compute entry");
       let tier = if tier_det_cap && ep_profile.is_none_or(|pr| pr.det) && consumes_nondet.is_none() { Determinism::Det } else { Determinism::NonDet };
       (exported, dispatch, linked.wgsl, linked.module, bindings, Vec::new(), tier, shmem, tier_feat)
   }
   ```

---

## 6. Worker He4 Spec (`stdlib/` Migration & End-to-End `use wgsl` Scene)

**Owned Files (0 Rust LOC):**
- NEW `scenes/smoke_use_wgsl_lib.wgsl`
- NEW `scenes/smoke_use_wgsl_entry.wgsl`
- NEW `scenes/smoke_use_wgsl.loft`
- NEW `stdlib/lighting/online_nrc_ops_portable.wgsl`
- NEW `stdlib/lighting/online_nrc_ops_fast.wgsl`
- EDIT `stdlib/lighting/online_nrc.wgsl`
- EDIT `stdlib/lighting/online_nrc.loft`
- EDIT `stdlib/post/lut.loft`

**Forbidden Files:** Do NOT touch `crates/`, `stdlib/post/lut.wgsl`, `stdlib/post/pipeline.loft`, or `scenes/smoke_online_nrc.loft`.

### 6.1 NEW `scenes/smoke_use_wgsl_lib.wgsl` (Standalone Leaf WGSL — Passes Raw `naga`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Standalone WGSL math helper library imported via `//@import` in `smoke_use_wgsl_entry.wgsl`.

fn gain_curve(c: vec3f, gain: f32) -> vec3f {
  let scaled = max(c, vec3f(0.0)) * gain;
  return scaled / (vec3f(1.0) + scaled);
}

fn palette_band(t: f32) -> vec3f {
  let a = vec3f(0.45, 0.50, 0.55);
  let b = vec3f(0.40, 0.38, 0.35);
  let phase = vec3f(0.0, 0.33, 0.67) + vec3f(t);
  return max(a + b * cos(6.2831853 * phase), vec3f(0.0));
}
```

### 6.2 NEW `scenes/smoke_use_wgsl_entry.wgsl` (Multi-Entry + `//@import` + `override` + Dead Global DCE Test)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Multi-entry WGSL module exercising:
//   - `//@import "smoke_use_wgsl_lib.wgsl" as lib`
//   - Pipeline specialization `override GAIN: f32 = 1.0;`
//   - Per-entry `naga::compact` DCE stripping unused globals (`DeadUnusedBuf`, `SrcData`, `DstData`, `SrcImg`)
//   - Explicit binding aliasing in `smoke_use_wgsl.loft` (zero `{{HOLE}}`s, zero `Unused*` stubs).
//@import "smoke_use_wgsl_lib.wgsl" as lib

override GAIN: f32 = 1.0;

struct PixelRow {
  rgba: vec4f,
}

@group(1) @binding(0) var<storage, read> SrcData: array<PixelRow>;
@group(1) @binding(1) var<storage, read> DeadUnusedBuf: array<PixelRow>;
@group(1) @binding(2) var SrcImg: texture_2d<f32>;
@group(2) @binding(0) var<storage, read_write> DstData: array<PixelRow>;
@group(2) @binding(1) var DstImg: texture_storage_2d<rgba16float, write>;

@compute @workgroup_size(64)
fn fill_buf(@builtin(global_invocation_id) gid: vec3u) {
  let i = gid.x;
  if i >= arrayLength(&DstData) { return; }
  let t = (f32(i) + 0.5) / f32(max(arrayLength(&DstData), 1u));
  DstData[i] = PixelRow(vec4f(lib::palette_band(t), 1.0));
}

@compute @workgroup_size(8, 8)
fn splat_img(@builtin(global_invocation_id) gid: vec3u) {
  let dims = textureDimensions(DstImg);
  if gid.x >= dims.x || gid.y >= dims.y { return; }
  let n = max(arrayLength(&SrcData), 1u);
  let idx = min((gid.x * n) / max(dims.x, 1u), n - 1u);
  let c = lib::gain_curve(SrcData[idx].rgba.rgb, GAIN);
  let v_grad = 0.25 + 0.75 * (f32(gid.y) / f32(max(dims.y, 1u)));
  textureStore(DstImg, vec2i(gid.xy), vec4f(c * v_grad, 1.0));
}

@vertex
fn vs_quad(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let dims = vec2i(textureDimensions(SrcImg));
  let px = clamp(vec2i(pos.xy), vec2i(0), max(dims - vec2i(1), vec2i(0)));
  let c = textureLoad(SrcImg, px, 0).rgb;
  return vec4f(pow(clamp(c, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2)), 1.0);
}
```

### 6.3 NEW `scenes/smoke_use_wgsl.loft`

```loft
# SPDX-License-Identifier: Apache-2.0
# End-to-end verification scene for `use wgsl`, `//@import`, `override { ... }`,
# explicit resource binding aliasing (`reads [X as Y]` / `writes [X as Y]`),
# and per-entry `naga::compact` dead-global stripping (0 `{{HOLE}}`s, 0 `Unused*` stubs).
use wgsl "smoke_use_wgsl_entry.wgsl" as fx override { GAIN: 1.5 }

struct SmokeRow {
  rgba: v4,
}

target PreviewHdr: rgba16f view

schedule Main {
  table(PaletteBuf, row: SmokeRow, capacity: 256)
  pass fill_palette reads [FrameUniform] writes [PaletteBuf as DstData] {
    dispatch(fx::fill_buf, 4)
  }
  pass splat_preview reads [FrameUniform, PaletteBuf as SrcData] writes [PreviewHdr as DstImg] {
    dispatch(fx::splat_img, PreviewHdr)
  }
  pass present_preview reads [FrameUniform, PreviewHdr as SrcImg] writes [Swapchain] {
    draw(fx::vs_quad, fx::fs_present, vertices: 3, cull: none)
  }
}
```

### 6.4 Migrate `stdlib/post/lut.loft` (Zero `SrcTex` Lock-In, 100% Identical Public Signatures!)

Keep all 4 `pub struct` declarations (`Lut3dHeaderRow`, `Lut3dNodeRow`, `GlutMetaRow`, `GlutPrimRow`) and both `pub schedule` signatures (`lut3d_pass(src_tgt, dst_tgt, size_n = 33)` and `glut_pass(src_tgt, dst_tgt, max_prims = 64)`) **100% identical**. Update header + schedules:

```loft
use wgsl "lut.wgsl" as lut
...
pub schedule lut3d_pass(src_tgt, dst_tgt, size_n = 33) {
  table(Lut3dHeaderBuf, row: Lut3dHeaderRow, capacity: 1)
  table(Lut3dNodes, row: Lut3dNodeRow, capacity: size_n * size_n * size_n)
  pass lut3d_apply reads [src_tgt as SrcTex, Lut3dHeaderBuf, Lut3dNodes] writes [dst_tgt] {
    draw(lut::vs_lut, lut::fs_lut3d, vertices: 3, cull: none)
  }
}

pub schedule glut_pass(src_tgt, dst_tgt, max_prims = 64) {
  table(GlutMetaBuf, row: GlutMetaRow, capacity: 1)
  table(GlutPrims, row: GlutPrimRow, capacity: max_prims)
  pass glut_apply reads [src_tgt as SrcTex, GlutMetaBuf, GlutPrims] writes [dst_tgt] {
    draw(lut::vs_lut, lut::fs_glut, vertices: 3, cull: none)
  }
}
```
- **Result:** `stdlib/post/lut.wgsl` is untouched (already 0 `{{HOLE}}`s!). Any caller (`post_pipeline_with_lut`, `post_pipeline_cube`, or custom scenes) can pass ANY target name as `src_tgt`, and `naga::compact` automatically strips `GlutMetaBuf`/`GlutPrims` from `lut3d_apply` and `Lut3dHeaderBuf`/`Lut3dNodes` from `glut_apply`!

### 6.5 Migrate `stdlib/lighting/online_nrc.{loft, wgsl}` + `online_nrc_ops_{portable,fast}.wgsl`

1. **NEW `stdlib/lighting/online_nrc_ops_portable.wgsl`** (standalone valid WGSL, 0 `{{HOLE}}`s):
   ```wgsl
   // SPDX-License-Identifier: Apache-2.0
   // Portable f32 + atomic<i32> fixed-point + 8 KiB workgroup backend for online_nrc.wgsl.

   const NRC_LOSS_SLOT: u32 = 8736u;

   @group(2) @binding(4) var<storage, read_write> GradWr: array<atomic<i32>>;

   var<workgroup> nrc_wg_scratch: array<f32, 2048>;

   fn nrc_grad_add(idx: u32, val: f32) {
       atomicAdd(&GradWr[idx], i32(clamp(val, -2.0, 2.0) * 65536.0));
   }

   fn nrc_loss_add(val: f32) {
       atomicAdd(&GradWr[NRC_LOSS_SLOT], i32(clamp(val, 0.0, 16.0) * 4096.0));
   }

   fn nrc_grad_take(idx: u32) -> f32 {
       let v = atomicLoad(&GradWr[idx]);
       atomicStore(&GradWr[idx], 0);
       return f32(v) * (1.0 / 65536.0);
   }

   fn nrc_loss_take() -> f32 {
       let v = atomicLoad(&GradWr[NRC_LOSS_SLOT]);
       atomicStore(&GradWr[NRC_LOSS_SLOT], 0);
       return f32(v) * (1.0 / 4096.0);
   }

   fn nrc_grad_zero(idx: u32) {
       atomicStore(&GradWr[idx], 0);
   }

   fn nrc_act_quant(x: f32) -> f32 {
       return x;
   }

   fn nrc_loss_reduce(local_loss: f32, lid_x: u32) -> f32 {
       nrc_wg_scratch[lid_x] = local_loss;
       workgroupBarrier();
       var stride = 128u;
       loop {
           if (stride == 0u) { break; }
           if (lid_x < stride) {
               nrc_wg_scratch[lid_x] += nrc_wg_scratch[lid_x + stride];
           }
           workgroupBarrier();
           stride = stride >> 1u;
       }
       return nrc_wg_scratch[0];
   }
   ```

2. **NEW `stdlib/lighting/online_nrc_ops_fast.wgsl`** (standalone valid WGSL with `f16` + `subgroups` + `float32_atomics` + 32 KiB shmem, 0 `{{HOLE}}`s):
   ```wgsl
   // SPDX-License-Identifier: Apache-2.0
   // Fast f16 + subgroupAdd + atomic<f32> + 32 KiB workgroup backend for online_nrc.wgsl.
   enable f16;

   const NRC_LOSS_SLOT: u32 = 8736u;

   @group(2) @binding(4) var<storage, read_write> GradWr: array<atomic<f32>>;

   var<workgroup> nrc_wg_scratch: array<f32, 8192>;

   fn nrc_grad_add(idx: u32, val: f32) {
       atomicAdd(&GradWr[idx], clamp(val, -2.0, 2.0));
   }

   fn nrc_loss_add(val: f32) {
       atomicAdd(&GradWr[NRC_LOSS_SLOT], clamp(val, 0.0, 16.0));
   }

   fn nrc_grad_take(idx: u32) -> f32 {
       let v = atomicLoad(&GradWr[idx]);
       atomicStore(&GradWr[idx], 0.0);
       return v;
   }

   fn nrc_loss_take() -> f32 {
       let v = atomicLoad(&GradWr[NRC_LOSS_SLOT]);
       atomicStore(&GradWr[NRC_LOSS_SLOT], 0.0);
       return v;
   }

   fn nrc_grad_zero(idx: u32) {
       atomicStore(&GradWr[idx], 0.0);
   }

   fn nrc_act_quant(x: f32) -> f32 {
       return f32(f16(clamp(x, -65000.0, 65000.0)));
   }

   fn nrc_loss_reduce(local_loss: f32, lid_x: u32) -> f32 {
       let sg_sum = f32(subgroupAdd(f16(clamp(local_loss, 0.0, 65000.0))));
       let sg_cnt = f32(max(subgroupAdd(1u), 1u));
       nrc_wg_scratch[lid_x] = sg_sum / sg_cnt;
       workgroupBarrier();
       var stride = 128u;
       loop {
           if (stride == 0u) { break; }
           if (lid_x < stride) {
               nrc_wg_scratch[lid_x] += nrc_wg_scratch[lid_x + stride];
           }
           workgroupBarrier();
           stride = stride >> 1u;
       }
       return nrc_wg_scratch[0];
   }
   ```
   > **Math check:** Every lane in a subgroup of width $S$ writes `sg_sum / S`, so the 256-lane tree sum equals $\sum_{\text{sg}} S \cdot (\text{sg\_sum} / S) = \sum_{\text{lane}} \text{local\_loss}$, using only `subgroupAdd(f16(...))` and `subgroupAdd(1u)` (both verified in Naga 30.0.1!) with zero entry-point signature divergence!

3. **EDIT `stdlib/lighting/online_nrc.wgsl`** (0 `{{HOLE}}`s! Preserves all 7 `tests/nrc_shadow_math_test.py` assertions verbatim!):
   - Replace `{{FAST_ENABLE}}` at top with `//@import "online_nrc_ops_portable.wgsl" as ops`.
   - Remove `const NRC_LOSS_SLOT: u32 = 8736u;` (now declared in `ops` to avoid duplicate const on link — reference `ops::NRC_LOSS_SLOT` inside `nrc_init`).
   - Replace templated bindings with fixed global names:
     - Group 1: `HashRd`, `MlpRd`, `QueueRd`, `ArgsRd`, `StatsRd`, `HistRd`, `OutRd`
     - Group 2: `HashWr`, `MlpWr`, `MWr`, `VWr` (note: `@group(2) @binding(4) GradWr` lives in `ops`!), `ArgsWr`, `StatsWr`, `HistWr`, `OutWr`
   - Remove `var<workgroup> nrc_wg_scratch` and the 7 templated wrapper functions (`nrc_grad_add`, `nrc_loss_add`, `nrc_grad_take`, `nrc_loss_take`, `nrc_grad_zero`, `nrc_act_quant`, `nrc_loss_reduce`) — all now provided by `ops`!
   - Replace every `{{HASH_RD}}` → `HashRd`, `{{MLP_RD}}` → `MlpRd`, `{{QUEUE_RD}}` → `QueueRd`, `{{ARGS_RD}}` → `ArgsRd`, `{{STATS_RD}}` → `StatsRd`, `{{HIST_RD}}` → `HistRd`, `{{OUT_RD}}` → `OutRd`, `{{HASH_WR}}` → `HashWr`, `{{MLP_WR}}` → `MlpWr`, `{{M_WR}}` → `MWr`, `{{V_WR}}` → `VWr`, `{{ARGS_WR}}` → `ArgsWr`, `{{STATS_WR}}` → `StatsWr`, `{{HIST_WR}}` → `HistWr`, `{{OUT_WR}}` → `OutWr`.
   - In `fn nrc_grad`: remove `{{SG_PARAM}}` (signature becomes `fn nrc_grad(@builtin(global_invocation_id) gid: vec3u, @builtin(local_invocation_id) lid: vec3u)`) and call `ops::nrc_loss_reduce(sample_loss, lid.x)` (and `ops::nrc_grad_add`, `ops::nrc_loss_add`, `ops::nrc_grad_take`, `ops::nrc_loss_take`, `ops::nrc_grad_zero`, `ops::nrc_act_quant` — or bare names since `preprocess_unit` strips `ops::`!).
   - **MANDATORY PRESERVATION CHECK (`tests/nrc_shadow_math_test.py:448-456`):** Keep these exact lines in `stdlib/lighting/online_nrc.wgsl`:
     - `const NRC_LOG_EPS: f32 = 1.0e-3;`
     - `const NRC_LOG_MIN: f32 = -6.9;`
     - `const NRC_LOG_MAX: f32 = 4.0;`
     - `const NRC_LOG_B3_INIT: f32 = -1.7092582;`
     - `exp(xc) - NRC_LOG_EPS`
     - `let j_log = clamp(ref_l / (ref_l + vec3f(0.06)), vec3f(0.18), vec3f(1.2));`

4. **EDIT `stdlib/lighting/online_nrc.loft`** (155 LOC → ~60 LOC! Zero `Unused*Rd/Wr`, zero `{{HOLE}}`s, 100% identical public structs/consts/schedules!):
   ```loft
   # SPDX-License-Identifier: Apache-2.0
   # Online-Trained Neural Radiance Cache (NRC) — Loft Execution v4 showcase module.
   # Pure .loft/.wgsl (0 LOC in crates/): persistent multi-res hash grid + tiny MLP + AdamW,
   # `on load` Xavier init, `repeat` multi-step online training with `StepUniform` and `indirect(...)`,
   # pass-scoped capability tiers via `use wgsl ... with ops = ...`, binding aliasing, and per-entry DCE.
   use wgsl "online_nrc.wgsl" as nrc_port
   use wgsl "online_nrc.wgsl" as nrc_fast with ops = "online_nrc_ops_fast.wgsl"

   pub struct NrcF32 { v: f }
   pub struct NrcU32 { v: u }
   pub struct NrcSample { px: f, py: f, dx: f, dy: f, tr: f, tg: f, tb: f, w: f }

   pub const NRC_HASH_PARAMS: u = 8192u
   pub const NRC_MLP_PARAMS: u = 544u
   pub const NRC_TOTAL_PARAMS: u = 8736u
   pub const NRC_GRAD_CAP: u = 8737u
   pub const NRC_SAMPLE_CAP: u = 1024u

   pub schedule online_nrc(sources, history_tgt, out_tgt, steps = 4) {
     table(NrcHash, row: NrcF32, capacity: 8192)
     table(NrcMlp, row: NrcF32, capacity: 544)
     table(NrcAdamM, row: NrcF32, capacity: 8736)
     table(NrcAdamV, row: NrcF32, capacity: 8736)
     table(NrcGrad, row: NrcF32, capacity: 8737)
     table(NrcQueue, row: NrcSample, capacity: 1024)
     table(NrcArgs, row: NrcU32, capacity: 16)
     table(NrcStats, row: NrcF32, capacity: 64)
     pass nrc_init on load
       reads [FrameUniform]
       writes [NrcHash as HashWr, NrcMlp as MlpWr, NrcAdamM as MWr, NrcAdamV as VWr, NrcGrad as GradWr, NrcArgs as ArgsWr, NrcStats as StatsWr] {
       dispatch(nrc_port::nrc_init, 64)
     }
     sources(NrcQueue, NrcArgs)
     online_nrc_train(history_tgt, out_tgt, steps)
   }

   pub schedule online_nrc_train(history_tgt, out_tgt, steps = 4) {
     repeat steps as step {
       pass nrc_grad nondet(max_rel: 2e-2, psnr_min: 38.0)
         reads [FrameUniform, NrcHash as HashRd, NrcMlp as MlpRd, NrcQueue as QueueRd, NrcArgs as ArgsRd]
         writes [NrcGrad as GradWr] {
         tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB) {
           dispatch(nrc_fast::nrc_grad, indirect(NrcArgs, offset: 0u))
         }
         tier default {
           dispatch(nrc_port::nrc_grad, indirect(NrcArgs, offset: 0u))
         }
       }
       pass nrc_adam nondet(max_rel: 2e-2, psnr_min: 38.0)
         reads [FrameUniform, NrcArgs as ArgsRd]
         writes [NrcHash as HashWr, NrcMlp as MlpWr, NrcAdamM as MWr, NrcAdamV as VWr, NrcGrad as GradWr, NrcStats as StatsWr] {
         tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB) {
           dispatch(nrc_fast::nrc_adam, indirect(NrcArgs, offset: 16u))
         }
         tier default {
           dispatch(nrc_port::nrc_adam, indirect(NrcArgs, offset: 16u))
         }
       }
     }
     pass nrc_blend
       reads [FrameUniform, NrcHash as HashRd, NrcMlp as MlpRd, history_tgt as HistRd, NrcStats as StatsRd]
       writes [out_tgt as OutWr] {
       dispatch(nrc_port::nrc_blend, out_tgt)
     }
     pass nrc_store
       reads [FrameUniform, out_tgt as OutRd]
       writes [history_tgt as HistWr] {
       dispatch(nrc_port::nrc_store, history_tgt)
     }
   }
   ```

---

## 7. Downstream Integration & Verification Checklist (Run Once After He1–He8 Merge)

1. **Grammar Parity (Earley + `llguidance`):**
   `uv run --script tools/check_loft_grammar.py` (must pass 100% of `.loft` files including `scenes/smoke_use_wgsl.loft`, `stdlib/lighting/online_nrc.loft`, `stdlib/post/lut.loft`).
2. **Static Red-Line & Crate Graph Checks:**
   `tools/check.sh static` (verifies `loft-check`/`loft-ir` have zero `wgpu`/`naga` leakage, `check_core_words.sh` clean, `cargo-machete` clean).
3. **Single Workspace Compile & Lint:**
   `CARGO_BUILD_JOBS=2 tools/dev.sh check --workspace` & `tools/dev.sh lint loft-parse loft-ir loft-check loft-passes`.
4. **Unit & Regression Tests:**
   - `tools/dev.sh test loft-parse` / `loft-check` / `loft-passes` (all existing tests + `ergonomics`, `modules`, `phase4`, `naga_link`).
   - `uv run --no-project python tests/nrc_shadow_math_test.py` (must print `ALL CHECKS PASSED`).
5. **End-to-End Scene & WGSL Checks:**
   - `loft wgsl-check --forbid-holes scenes/smoke_use_wgsl_lib.wgsl scenes/smoke_use_wgsl_entry.wgsl stdlib/lighting/online_nrc.wgsl stdlib/lighting/online_nrc_ops_portable.wgsl stdlib/lighting/online_nrc_ops_fast.wgsl stdlib/post/lut.wgsl`
   - `loft check scenes/smoke_use_wgsl.loft`
   - `loft check scenes/smoke_online_nrc.loft`
6. **LOC Ratchet Verification:**
   `tools/check.sh lines` (net added Rust core LOC in He1–He3 `≤ +450`, combined with Neon D's Era-1/2 deletions strictly `< 25,500`).
