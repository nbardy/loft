# Loft v2.1 Rollout Handoff B — Core Diet, Soft-Deprecation Lints, Docs & `corpus/seeds_v2/` Pack (He7–He10)

- **Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-integrate` (branch `feat/loft-v2-integrate`, base HEAD `0e1bb83b`)
- **Author:** Neon-B (Core Diet, Soft-Deprecation Lints, Docs & v2.1 Seed Pack Architect)
- **Workers Covered:** **He7**, **He8**, **He9**, **He10**
- **Strict Non-Overlap:** Every file owned by He7–He10 is strictly disjoint from each other AND from He1–He6 (`stdlib/post/`, `stdlib/engines/`, `stdlib/lighting/`, `scenes/serenity_studies/cinema_looks/`, `tools/loft-verify/bench_fuse_ab.py`, `crates/loft-passes/tests/fuse_stdlib_pipeline.rs`).
- **Frozen / Protected Invariants (NEVER violate):**
  1. **NEVER touch `out/seeds_v1/`**, `corpus/manifest.json`, `corpus/sources.json`, `corpus/seeds/`, or `corpus/l5*`.
  2. **NEVER weaken** `@Space`, module privacy, Lipschitz/interval soundness, determinism checks (`E504`), `--band-rows`, or Metal `IOAccelerator` recovery checks (`crates/loft-cli/src/render.rs` and `crates/loft-runner/` are **100% untouched** by He7–He10!).
  3. **Build-rarely rule (He7/He9):** Write ALL edits completely before running your first compile. Aim for ≤ 2 compiles (`CARGO_BUILD_JOBS=2 tools/dev.sh check ...`, then focused test run). He8 and He10 need **0 Rust compiles** (use existing `target/lab/loft` or run after integrator build).

---

## 0. Current Baseline Measurements (`0e1bb83b`)

Measured with `scc --include-ext rs --exclude-dir tests --by-file --format csv crates` (the exact command in `tools/lines.py`):

| Crate | `scc` Code LOC | Budget / Notes |
| --- | ---: | --- |
| `loft-passes` | 5,674 | He7 target: **−134 LOC** → ~5,540 |
| `loft-check` | 4,430 | He7 target: **−125 LOC** → ~4,305 |
| `loft-runner` | 4,067 | Ceiling `4,100` (**untouched**, already ≤ 4,070) |
| `loft-parse` | 2,601 | untouched |
| `loft-eval` | 2,366 | untouched |
| `loft-emit` | 2,122 | untouched |
| `loft-cli` | 1,728 | He9 edits `context.rs` at **0 LOC delta** (`render.rs` untouched) |
| `loft-ir` | 834 | untouched |
| `loft-std` | 497 | untouched (`wgpu` deps = 0) |
| `loft-native` | 431 | untouched |
| `loft-format` | 322 | untouched |
| `loft-builtins` | 286 | untouched |
| `loft-abi` | 228 | untouched |
| `shared` | 10 | untouched |
| **Rust core TOTAL** | **25,596** | Ceiling **`25,500` FAIL (+96)** → After He7: **`≤ 25,340 / 25,500 PASS`** (≥160 LOC headroom) |
| `loft-cli/native` | 0 | Ceiling `450` PASS |

### File Ownership Matrix (100% Disjoint)

| Worker | Exclusive File Ownership |
| --- | --- |
| **He7** | `crates/loft-passes/src/{shader.rs,naga_reflect.rs,naga_link.rs,naga_fuse.rs,frame_pass.rs,authored_compute.rs,bundle.rs,lib.rs}`, `crates/loft-check/src/{check.rs,prog.rs,source/scope.rs}` |
| **He8** | `tools/wgsl_lint.py`, `tools/check.sh`, `tools/test_wgsl_lint.py` (new) |
| **He9** | `AGENT_CARD.md`, `docs/LOFT_QUICKSTART.md`, `stdlib/INDEX.md`, `docs/spec_cards/{core.md,schedule.md,materials.md,cli.md}`, `crates/loft-cli/src/context.rs` (0-LOC-delta summary/alias update only) |
| **He10** | `corpus/seeds_v2/*` (new directory: 10 seeds + companion `.wgsl` + `manifest.json` + `verify.py`) |

---

## 1. Worker He7 — Safe Core Diet (`25,596 → ≤ 25,380` scc Code LOC)

### Goal
Reduce `Rust core` `scc` Code LOC by **≥ 216 LOC** (target **−255 LOC** → **`≤ 25,340 / 25,500 PASS`**) through **purely structural deduplication, shared helper extraction, and guard-clause tightening** in `crates/loft-passes/src/` and `crates/loft-check/src/`.
**Do NOT touch** `crates/loft-runner/`, `crates/loft-cli/`, `crates/loft-parse/`, or `crates/loft-eval/`. Preserve every public API, diagnostic code (`E003`, `E011`, `E104`, `E211`, `E504`, `E520`, `E701`), `--band-rows`, GPU recovery guard, and Wave 0–3 semantics verbatim.

### Exact File-by-File Specification

#### 1.1 `crates/loft-passes/src/shader.rs` + `crates/loft-passes/src/naga_reflect.rs` (**−24 LOC**)
- **Deduplication target:** `naga_reflect.rs::func_reads_frame_clock_local` (lines 105–128) is a byte-for-byte duplicate of the `check_fn` closure inside `shader.rs::naga_reads_frame_clock` (lines 71–95).
- **Exact change:**
  1. In `crates/loft-passes/src/shader.rs`: hoist `check_fn` into a top-level `pub(crate) fn naga_fn_reads_frame_clock(ir: &naga::Module, func: &naga::Function) -> bool` and call it inside `naga_reads_frame_clock` (lines 98–99).
  2. In `crates/loft-passes/src/naga_reflect.rs`: import `naga_fn_reads_frame_clock` from `crate::shader`, delete `func_reads_frame_clock_local` (lines 105–128), and call `naga_fn_reads_frame_clock(module, func)` in `analyze_fn` (line 172).
  3. Also change `fn type_features` (line 100) and `fn root_ptr` (line 103) in `naga_reflect.rs` to `pub(crate) fn` so `naga_fuse.rs` reuses them directly.

#### 1.2 `crates/loft-passes/src/naga_link.rs` + `crates/loft-passes/src/naga_fuse.rs` (**−35 LOC**)
- **Deduplication targets:**
  1. `naga_fuse.rs::rebind_non_group0` (lines 285–295, 11 LOC) + the validate/compact/validate/reflect/to_wgsl tail of `fuse_dag` (lines 382–389, 8 LOC) duplicate `naga_link.rs::rebind_loft_groups` (lines 511–530) and `naga_link.rs::finalize_linked` (lines 482–509).
  2. `naga_fuse.rs::scan_ty_f16` (lines 68–77, 10 LOC) duplicates `naga_reflect::type_features(module, th) & GpuFeatures::F16`.
  3. `naga_fuse.rs::root_expr` (line 78) duplicates `naga_reflect::root_ptr`.
- **Exact changes:**
  1. In `crates/loft-passes/src/naga_link.rs`:
     - Change `fn finalize_linked(...)` (line 482) to `pub(crate) fn finalize_linked(...)`.
     - Add two tiny shared helpers for `WgslUse` path/override lowering (used by `frame_pass.rs` & `authored_compute.rs` in §1.3):
       ```rust
       pub(crate) fn wgsl_use_paths(u: &loft_parse::ast::WgslUse, src: &crate::source::Graph) -> (PathBuf, BTreeMap<String, PathBuf>) {
           let entry = src.source_path(u.path_span.file).with_file_name(&u.path);
           let subs = u.with.iter().map(|(s, p, sp)| (s.name.clone(), src.source_path(sp.file).with_file_name(p))).collect();
           (entry, subs)
       }
       pub(crate) fn eval_wgsl_overrides<'e>(
           p: &crate::Prog<'_>, types: &mut Vec<loft_parse::ast::Ty>, cli: &[(String, f64)],
           pairs: impl IntoIterator<Item = (&'e str, &'e loft_parse::ast::Expr)>, out: &mut BTreeMap<String, f64>,
       ) -> Res<()> {
           for (k, v) in pairs { out.insert(k.to_owned(), eval_override_f64(p, types, cli, v)?); }
           Ok(())
       }
       ```
       *(Net +8 LOC in `naga_link.rs`, saving −34 LOC across `frame_pass.rs` and `authored_compute.rs`.)*
  2. In `crates/loft-passes/src/naga_fuse.rs`:
     - Delete `scan_ty_f16` (lines 68–77) and `root_expr` (line 78); import `root_ptr` and `type_features` from `crate::naga_reflect`.
     - In `verify_pointwise_stage`: replace `scan_ty_f16(module, ..., &mut ty_seen)` with `type_features(module, ...) & GpuFeatures::F16`, delete `ty_seen`, and replace `root_expr` with `root_ptr`.
     - Delete `rebind_non_group0` (lines 285–295) and remove now-unused `classify_global_access`, `infer_required_features`, `reflect_module`, `naga_capabilities`, `to_wgsl`, `validate_with_caps`, `format_validation_error` imports from `naga_fuse.rs`.
     - At the end of `fuse_dag` (lines 382–389), replace `rebind_non_group0` + validate + compact + validate + reflect + to_wgsl with a single call:
       ```rust
       let linked = crate::naga_link::finalize_linked(
           dst, spans, files, sources,
           &LinkOptions { compact: true, rebind_loft_groups: true, ..Default::default() },
       )?;
       groups.push(FusedGroup { name, node_ids: idxs.iter().map(|&k| nodes[k].id.clone()).collect(), external_inputs: ext_inputs.into_iter().map(str::to_owned).collect(), output: sink.output.clone(), dispatch, linked, barriers_after });
       ```
       *(Verify behavior: `finalize_linked` runs `rebind_loft_groups`, validates with `infer_required_features(&dst)`, compacts with `KeepUnused::No` since `dst.entry_points` is non-empty, re-validates, reflects, and emits WGSL — 100% equivalent!)*

#### 1.3 `crates/loft-passes/src/frame_pass.rs` + `crates/loft-passes/src/authored_compute.rs` (**−38 LOC net**)
- **Deduplication targets:**
  1. Replace all 4 repeated `WgslUse` `substitutions`/`entry_path` constructions with `naga_link::wgsl_use_paths(u, src)`:
     - `frame_pass.rs`: `expand_source` (lines 234–237), `FuseBuilder::load_wgsl_module` (lines 577–579), `FusePass::lower_all` opaque branch (lines 738–740).
     - `authored_compute.rs`: `"dispatch"` `use wgsl` arm (lines 415–424).
  2. Replace all 4 repeated `WgslUse` override-evaluation loops with `naga_link::eval_wgsl_overrides(...)`:
     - `frame_pass.rs`: `"dispatch"` (lines 192–194), `"draw"` (lines 202–207), `FuseBuilder::flatten_fuse_body` (lines 616–618).
     - `authored_compute.rs`: `"dispatch"` `use wgsl` arm (lines 406–413).
  3. In `crates/loft-passes/src/authored_compute.rs`: deduplicate the identical `consumes_nondet` + `E504` check appearing verbatim in both `"dispatch"` arms (lines 433–440 AND lines 455–462) into a 7-line method:
     ```rust
     fn check_nondet_consumer(&self, decl: &PassDecl, bindings: &[PassBinding], dispatch: &DispatchExtent, tier_det_cap: bool) -> Res<bool> {
         let prod = bindings.iter().filter(|b| matches!(b.access, BindAccess::ReadStorage | BindAccess::SampledTex))
             .find_map(|b| self.producers.get(&b.resource).copied())
             .or_else(|| dispatch.indirect_source().and_then(|(buf, _)| self.producers.get(&buf).copied()));
         if tier_det_cap && decl.is_det() && let Some(p) = prod {
             return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` consumes a NonDet table", decl.label.name), "use a Det producer or tag the consumer nondet").note(p, "NonDet producer"));
         }
         Ok(prod.is_some())
     }
     ```
  4. In `crates/loft-passes/src/frame_pass.rs`: tighten `parse_draw_targets` duplicate-color checks (lines 170–183) by sharing one `let mut add_color = |name: &str| ...` closure and one `add_depth` check (−8 LOC).

#### 1.4 `crates/loft-passes/src/bundle.rs` (**−22 LOC**)
- **Deduplication target:** Lines 414–437 (inside `repeat_group`) and lines 458–477 (standalone `Pass::Authored`) repeat the exact `if !a.tiers.is_empty()` / `else` tier-iteration + `build_authored_decl` + `VariantChoice` setup.
- **Exact change:**
  1. Extract a small helper iterating `(label, module, run, repeat, bindings, named_bindings, det, variant_req)` over either `a.tiers` (when non-empty) or a single entry for `a` itself, so both `repeat_group` and standalone `Pass::Authored` share one loop (−16 LOC).
  2. Tighten `expand_inactive` / `retain_passes` / `remap_mods` inside `prune_bundle_for_target` (lines 579–629) into compact single-line recursive match arms (−6 LOC).

#### 1.5 `crates/loft-passes/src/lib.rs` (**−15 LOC**)
- Condense the `#[cfg(not(feature = "gltf"))] pub mod gltf` stub (lines 19–40, 22 LOC) to 7 lines while keeping every struct field and `pub fn` signature identical (**−15 LOC**).

#### 1.6 `crates/loft-check/src/check.rs` (**−90 to −105 LOC**)
- **Zero semantic changes. Keep `#[cfg(test)] #[path = "../tests/support/soundness.rs"] mod soundness_tests;` at the bottom untouched!**
- **Exact targets:**
  1. Extract `fn is_vec3_to_geo(e: &Expr, from: &Ty, to: &Ty) -> bool` and `fn bracket_array_args<'e>(e: &'e Expr, to: &Ty) -> Option<(&Ty, &'e [Arg])>` shared by `fits_contextual` (lines 644–662) and `contextual` (lines 664–687) (**−10 LOC**).
  2. Extract `fn wgsl_fn_is_det(p: &Prog<'_>, alias: &str, member: &str, forbid_clock: bool) -> bool` shared by `check()` `det_roots` (lines 180–191) and `check_pass_list()` fuse validation (lines 255–267) (**−8 LOC**).
  3. Condense single-statement multi-line guard clauses (`if cond {\n    return Err(...);\n}`) into the exact single-line style already used in `loft-passes` / `loft-cli` across `target()`, `check()`, `check_trigger()`, `check_pass_list()`, `scan()`, `func()`, `motion()`, `kind()`, `stmt()`, `expr_inner()`, `call()`, and `builtin_poly()` (**−75 to −90 LOC**). Preserve all diagnostic codes, messages, notes, and fixes verbatim!

#### 1.7 `crates/loft-check/src/prog.rs` (**−15 LOC**) & `crates/loft-check/src/source/scope.rs` (**−20 LOC**)
- **`prog.rs`:** Condense verbose 3-line `if ... { return Err(...); }` blocks in `Prog::index` (lines 72–120) and `param_slots`/`symbol_identity` (**−15 LOC**).
- **`source/scope.rs`:** Extract `fn dup_alias(span: Span, alias: &str, first: Span) -> Diag` replacing the 3 identical `module alias ... is bound twice` error builders in `Linker::scope` (lines 107–108, 166–168, 171–173), and condense 3-line single-statement guard clauses in `Scope` + `exporter` (**−20 LOC**).

### He7 Verification Commands (run ONCE after ALL edits are complete)
```sh
python3 tools/lines.py
# Must show:
#   Rust core   <= 25,400 / 25,500  (PASS, target <= 25,350)
#   loft-runner    4,067  /  4,100  (PASS)
#   loft-cli/native    0  /    450  (PASS)
#   loft-std wgpu deps 0  /      0  (PASS)

CARGO_BUILD_JOBS=2 tools/dev.sh check loft-passes
CARGO_BUILD_JOBS=2 tools/dev.sh test loft-check --test-threads 1
CARGO_BUILD_JOBS=2 tools/dev.sh test loft-passes --test-threads 1
```

---

## 2. Worker He8 — Soft-Deprecation Lints (`tools/wgsl_lint.py` + `tools/check.sh`)

### Goal
Add soft-deprecation warnings (`--warn-legacy`) for legacy `{{HOLE}}` templates and `Unused*` dummy binding stubs, plus `--forbid-holes` enforcement on new/migrated v2.1 directories in `tools/check.sh`, while keeping default `tools/wgsl_lint.py stdlib` exiting `0` on legacy files.

### Exact File-by-File Specification

#### 2.1 `tools/wgsl_lint.py`
1. **Add legacy stub regexes** near the top constants (after `HOLE_RE`):
   - `LOFT_UNUSED_STR_RE = re.compile(r'"([A-Za-z0-9_]*Unused[A-Za-z0-9_]*)"')` — catches legacy dummy binding string literals passed to `dispatch`/`draw` in `.loft` (e.g. `"UnusedBlockInput"`, `"UnusedLeavesRd"`, `"SsrcUnusedColor"`, `"UnusedWords"`). Comments (`# ...`) are stripped via `strip_loft_comments` first so comment mentions like `# 0 Unused* stubs` in `smoke_use_wgsl.loft` NEVER trigger!
   - `LOFT_UNUSED_TABLE_RE = re.compile(r"\btable\s*\(\s*([A-Za-z0-9_]*Unused[A-Za-z0-9_]*)\b")` — catches dummy `table(Unused...)` declarations in `.loft`.
   - `WGSL_UNUSED_VAR_RE = re.compile(r"\bvar(?:<[^>]+>)?\s+(Unused[A-Za-z0-9_]*)\s*:")` — catches `@group/@binding` dummy `Unused*` globals in `.wgsl` while **NOT** false-positiving on `DeadUnusedBuf` (the intentional `naga::compact` DCE fixture in `scenes/smoke_use_wgsl_entry.wgsl`).
2. **Add CLI flag `--warn-legacy`** to `argparse`:
   - `parser.add_argument("--warn-legacy", action="store_true", help="Emit soft-deprecation warnings for legacy {{HOLE}} templates and Unused* stubs (still exits 0)")`
   - Pass `warn_legacy: bool` into `lint(...)`.
3. **Emit soft-deprecation diagnostics cleanly:**
   - Track `legacy_hole_files` (equals `template_files`) and `legacy_unused_stub_files` in the returned report dict.
   - **On `.wgsl` files with non-comment `{{HOLE}}`:**
     - If `forbid_holes`: append `E510_TEMPLATE_HOLE` to `errors` (existing behavior).
     - Else if `warn_legacy`: append to `warnings`:
       ```python
       {
           "code": "W514_LEGACY_TEMPLATE_HOLE",
           "file": str(wp),
           "holes": holes,
           "message": f"deprecated {{{{HOLE}}}} template placeholder(s): {', '.join(holes)} — migrate to `use wgsl`, `//@import`, or WGSL `override` constants",
       }
       ```
   - **On `.wgsl` files with `WGSL_UNUSED_VAR_RE` matches (in comment-stripped `clean`):**
     - Collect unique sorted symbol names `stubs`.
     - If `forbid_holes`: append `E515_LEGACY_UNUSED_STUB` to `errors`.
     - Else if `warn_legacy`: append `W515_LEGACY_UNUSED_STUB` to `warnings` with message: `f"deprecated Unused* WGSL dummy stub(s): {', '.join(stubs)} — migrate to `use wgsl` (per-entry naga::compact strips dead globals)"`.
   - **On `.loft` files (ONLY those explicitly inside `roots`, NOT auto-discovered sibling `.loft` files outside the user's requested file arguments!):**
     - **Important subtlety in `collect_files(roots)`:** Currently, passing a single `.wgsl` file adds sibling `*.loft` files for struct layout matching. Keep a separate `explicit_loft: list[Path]` (files directly passed or walked inside directory `roots`) so checking a single `.wgsl` file doesn't spuriously lint an unrelated sibling `.loft`!
     - On each `lp` in `explicit_loft`: strip `#` comments via `strip_loft_comments`, collect unique sorted matches from `LOFT_UNUSED_STR_RE` + `LOFT_UNUSED_TABLE_RE`.
     - If non-empty: increment `legacy_unused_stub_files`; if `forbid_holes`, append `E515_LEGACY_UNUSED_STUB` to `errors`; else if `warn_legacy`, append `W515_LEGACY_UNUSED_STUB` to `warnings`.
4. **Human output when `--warn-legacy` is passed:**
   - Default run (no `--warn-legacy`, no `--forbid-holes`): prints the existing 1-line summary (`PASS`) and errors only; **exit code 0** on `stdlib/`.
   - With `--warn-legacy`: also print each `W514_*` / `W515_*` warning to `stderr` (`  WARN [{code}] {file}: {message}`); **still exit code 0**!
   - Include `"legacy_unused_stub_files": legacy_unused_stub_files` in the JSON report.

#### 2.2 `tools/check.sh`
In `static_checks()` (right after `uv run --script tools/check_loft_grammar.py`, around line 44):
1. Run baseline `wgsl_lint.py` on `stdlib` (must exit 0 — catches real ABI/stride/duplicate-binding regressions without breaking legacy holes):
   ```bash
   uv run --no-project python tools/wgsl_lint.py stdlib
   ```
2. Run strict `--forbid-holes` on migrated / v2.1 paths (using a nullglob-safe list so it passes both before and after He1–He6 and He10 land):
   ```bash
   local v2_paths=(
     scenes/smoke_use_wgsl.loft scenes/smoke_use_wgsl_entry.wgsl scenes/smoke_use_wgsl_lib.wgsl
     scenes/smoke_fuse_dag.loft scenes/smoke_fuse_dag_stages.wgsl
     scenes/smoke_v2_ergonomics.loft
   )
   [[ -d corpus/seeds_v2 ]] && v2_paths+=(corpus/seeds_v2)
   shopt -s nullglob
   v2_paths+=(stdlib/post/stages_*.wgsl stdlib/post/stages_*.loft)
   shopt -u nullglob
   uv run --no-project python tools/wgsl_lint.py --forbid-holes "${v2_paths[@]}"
   ```
   *(Do NOT glob all `scenes/smoke_*` — 27 older legacy smoke scenes still contain `{{HOLE}}` templates!)*

#### 2.3 `tools/test_wgsl_lint.py` (new stdlib-only `unittest` file)
Add compact unit tests (6–8 tests using `tempfile.TemporaryDirectory`) verifying:
1. Legacy `{{HOLE}}` file: default mode exits `0` with 0 errors; `--warn-legacy` exits `0` with `W514_LEGACY_TEMPLATE_HOLE`; `--forbid-holes` exits `1` with `E510_TEMPLATE_HOLE`.
2. Commented `// {{HOLE}}` and `/* {{HOLE}} */` never trigger `W514` or `E510`.
3. Legacy `.loft` with `foo: "UnusedFoo"` or `table(UnusedBuf, ...)` and `.wgsl` with `var<storage, read> UnusedBuf: array<f32>;`: default exits `0`; `--warn-legacy` exits `0` with `W515_LEGACY_UNUSED_STUB`; `--forbid-holes` exits `1` with `E515_LEGACY_UNUSED_STUB`.
4. Comment `# 0 Unused* stubs` in `.loft` and `DeadUnusedBuf` in `.wgsl` do NOT trigger `W515`/`E515`.

### He8 Verification Commands
```sh
bash -n tools/check.sh
python3 -m py_compile tools/wgsl_lint.py tools/test_wgsl_lint.py
python3 -m unittest tools/test_wgsl_lint.py -v
python3 tools/wgsl_lint.py stdlib
python3 tools/wgsl_lint.py --warn-legacy stdlib | head -n 5
python3 tools/wgsl_lint.py --forbid-holes scenes/smoke_use_wgsl.loft scenes/smoke_use_wgsl_entry.wgsl scenes/smoke_use_wgsl_lib.wgsl scenes/smoke_fuse_dag.loft scenes/smoke_fuse_dag_stages.wgsl scenes/smoke_v2_ergonomics.loft
```

---

## 3. Worker He9 — Authoring Docs & `loft spec` v2.1 Upgrade

### Goal
Update Loft's authoring entry points and embedded `loft spec` cards so agents and humans author **idiomatic Loft v2.1** on the first try — explicitly documenting all v2.1 syntax/CLI capabilities and marking legacy `{{HOLE}}` templates + `Unused*` stubs as **deprecated for new code**.

### Hard Budget & Grammar Gates (MUST PASS!)
- `AGENT_CARD.md`: **`< 1400` `o200k_base` tokens** (currently `4,834 B` / ~1,273 tokens; target `≤ 5,200 B`) AND **every ` ```loft ` block must pass `tools/check_loft_grammar.py` (Earley + `llguidance`)**!
- `docs/spec_cards/core.md`: **`≤ 3,800` bytes** (`ceil(bytes / 3.8) <= 1000` tokens — currently `3,782 B`, ONLY 18 B headroom! You MUST tighten older sentences as you add v2.1 idioms).
- `docs/spec_cards/{schedule,materials,cli}.md`: **`≤ 3,800` bytes each** (so `loft spec list --json` reports `all_within_budget: true` under `SPEC_BUDGET = 1000`, AND `tools/check.sh static` passes).
- `crates/loft-cli/src/context.rs`: **0 net LOC delta** (update existing string literals & match-arm patterns on existing lines ONLY so `tools/lines.py` is unchanged!).

### Exact File-by-File Specification

#### 3.1 `AGENT_CARD.md`
1. Update heading from `# Writing Loft v1.0` to `# Writing Loft v2.1`.
2. In `## Build the scene`, add one compact bullet covering the v2.1 authoring idioms:
   - `use wgsl "mod.wgsl" as m override { K: 1.0 }` + `//@import` + `reads [X as Y]` / `writes [X as Y]` + `fuse { let a = X |> m::f; Swapchain = (a + b) |> m::g }` for zero-hole shaders; grouped `param` structs (`param look: LookCfg = LookCfg { ... }`), `[T; N]` arrays, `p3`/`v3`/`d3`/`n3(...)@Space`, `with_normal(n2, bsdf)`, brace struct literals & named GPU `fn` args. Legacy `{{HOLE}}` templates and `Unused*` binding stubs are **deprecated for new code** (see `corpus/seeds_v2/`).
3. In `## Check and inspect`, mention `loft wgsl-check --forbid-holes`, `loft test-gpu FILE.wgsl --json`, and `loft render --band-rows N` (for large shared-GPU stills).
4. Trim minor redundancy if needed so `uv run --script tools/check_loft_grammar.py` reports `< 1400` tokens and PASS!

#### 3.2 `docs/spec_cards/` (Embedded by `crates/loft-cli/src/context.rs` via `include_str!`)
1. **`docs/spec_cards/core.md` (`≤ 3,796 B`):**
   - Title: `# Loft Core Spec (v2.1 + Execution v4)`.
   - In `## Syntax, Spaces & Imports`: add `[T; N]`, `p3`/`v3`/`d3`/`n3(...)@Space`, brace struct literals (`Cfg { a: 1.0 }`), grouped `param` structs (dotted `--set`/`--live`), named GPU `fn` args, `log2`/`exp2`/`round`, `with_normal(n2, bsdf)`, `super::` relative imports, and `use wgsl "f.wgsl" as m [override { K: 1.0 }]`.
   - In `## Execution v4 Schedule Algebra`: add `fuse [@tile|@compute|@no_fuse] [-> Out] { let a = X |> m::f; ... }` pointwise DAG fusion and `reads [X as Y]` / `writes [X as Y]` aliases.
   - In `## Verify-First & Exit Codes`: add `loft wgsl-check --forbid-holes` and `loft test-gpu`.
   - Tighten phrasing in `Camera` / `4 Lipschitz Rules` / `Renderer Router` so total file size stays **`≤ 3,796 B`**!
2. **`docs/spec_cards/schedule.md` (`≤ 3,796 B`):**
   - Replace the legacy line `Template holes must match {{HOLE}} (E520_UNUSED_HOLE)` with a crisp `## Modular WGSL & Pointwise Fusion (v2.1)` subsection:
     - `use wgsl "entry.wgsl" as fx [with lib = "alt.wgsl"] [override { GAIN: 1.5 }]` + WGSL `//@import "lib.wgsl" as lib` + `reads [Buf as SrcData]` / `writes [Hdr as DstImg]` (per-entry `naga::compact` strips unused globals — zero `Unused*` stubs).
     - `fuse [-> Out] { let a = In |> post::s1 |> post::s2; let h = a |> post::blur; Swapchain = (a + h) |> post::present }` (auto-fuses pure `fn(vec4f[, PixelCtx]) -> vec4f` chains, splits at neighborhood `@compute` barriers; `--no-fuse` / `LOFT_NO_FUSE=1` disables fusion for A/B checks).
     - Explicitly mark `{{HOLE}}` templates and `Unused*` dummy bindings as **deprecated for new code** (lint via `tools/wgsl_lint.py --warn-legacy` / `--forbid-holes`).
3. **`docs/spec_cards/materials.md` (`≤ 3,796 B`):**
   - Under `## Composable BSDF Lobes`: add `with_normal(n2, bsdf)` lobe combinator (`with_normal(n3(0, 1, 0.1)@World, ggx(...)) + coat(...)`) and note `d3(...)@Space` / `n3(...)@Space` space-qualified constructors.
4. **`docs/spec_cards/cli.md` (`≤ 3,796 B`):**
   - Add `loft wgsl-check [--json] [--forbid-holes] [--features LIST] FILE_OR_DIR ...` (Naga validation + `//@import` linking + ABI hash).
   - Add `loft test-gpu <file.wgsl> [--entry NAME] [--workgroups X[,Y[,Z]]] [--words N] [--json]` (Seam C `test_in`/`test_out` real-GPU shader tests; alias `loft test --gpu`).
   - Add `--no-fuse` (to `check`/`build`/`render`) and `--band-rows N` (to `render` for large untimed stills on shared GPUs with Metal recovery guard).

#### 3.3 `crates/loft-cli/src/context.rs` (**0 LOC delta**)
- Update the 3 summary strings in `SPEC_CARDS` (`core`, `schedule`, `cli`) to mention v2.1 (`use wgsl`, `fuse`, `wgsl-check`, `test-gpu`, `--band-rows`).
- Add topic aliases in `resolve_card`: `"fuse" | "wgsl" | "use-wgsl"` → `"schedule"`, and `"wgsl-check" | "test-gpu"` → `"cli"`.
- Keep exact same line count (217 `scc` Code LOC — 0 net delta).

#### 3.4 `docs/LOFT_QUICKSTART.md`
1. Update title to `# Loft v2.1 studio quickstart`.
2. Add a concise **`## Loft v2.1 authoring idioms`** section right after `## Large stills on a shared GPU` (before `## One-Shot Hero Recipe`) with working snippets for:
   - `use wgsl` + `//@import` + `override { ... }` + `reads [X as Y]` / `writes [X as Y]`
   - `fuse { let base = ... |> ...; Swapchain = (base + halo) |> ... }` (`--no-fuse` A/B flag)
   - Grouped `param` structs + dotted `--live look.exposure=1.3` / `--set look.exposure=1.3`
   - `[T; N]` arrays, `p3`/`v3`/`d3`/`n3(...)@Space`, `with_normal(n2, bsdf)`, brace struct literals, named GPU `fn` args
   - Verification CLI: `loft check --json`, `loft wgsl-check --forbid-holes`, `loft test-gpu FILE.wgsl --json`
   - Point to `corpus/seeds_v2/` for 10 runnable v2.1 exemplars.
3. In `## LeafSurface and the Lantern Test` (lines 116–128): add a 1-line note marking `{{FOLIAGE}}` / `{{HOLE}}` template substitution and `Unused*` binding stubs as **legacy compatibility syntax (deprecated for new code — prefer `use wgsl` + `//@import` + `override` + `reads/writes ... as Alias`)**.

#### 3.5 `stdlib/INDEX.md`
1. Update title to `# Loft v2.1 stdlib index`.
2. Add a short **v2.1 Authoring & Verification** callout block right below the `Auto-loaded prelude` blockquote documenting: `use wgsl` + `//@import` + `override`, `fuse { |> }` pointwise DAG fusion, `loft wgsl-check --forbid-holes`, `loft test-gpu`, `corpus/seeds_v2/`, and noting that `{{HOLE}}` templates & `Unused*` stubs are deprecated for new modules.

### He9 Verification Commands
```sh
python3 -c '
import glob, math, os, sys
for p in sorted(glob.glob("docs/spec_cards/*.md")):
    b = os.path.getsize(p); t = math.ceil(b / 3.8)
    print(f"{p:35} {b:4d} B  {t:4d} tok  ok={t <= 1000}")
    assert t <= 1000, f"{p} exceeds 1000 tokens"
'
uv run --script tools/check_loft_grammar.py
# Verifies AGENT_CARD.md < 1400 o200k_base tokens AND all ```loft blocks parse cleanly!
```

---

## 4. Worker He10 — Additive `corpus/seeds_v2/` Training Exemplar Pack

### Goal
Create a brand-new, strictly additive **`corpus/seeds_v2/`** directory containing **10 self-contained, idiomatic Loft v2.1 training exemplars** (`01` through `10`), **`manifest.json`**, and **`verify.py`**.
- **NEVER touch `out/seeds_v1/`**, `corpus/manifest.json`, `corpus/sources.json`, `corpus/seeds/`, or `corpus/l5*`.
- **Every `.loft` file** MUST pass:
  1. `uv run --script tools/check_loft_grammar.py` (Earley + `llguidance` decoding grammar!)
  2. `loft check --json --offline <file.loft>` (`ok == true`, `exit_code == 0`, **0 errors, 0 warnings**!)
  3. `loft lint --strict <file.loft>` (compact token density, no repeated-literal bloat)
- **Every `.wgsl` file** MUST pass:
  1. `loft wgsl-check --forbid-holes <file.wgsl>` (0 holes, valid Naga IR!)
  2. `python3 tools/wgsl_lint.py --forbid-holes --strict-groups corpus/seeds_v2` (**0 errors, 0 warnings**: use `@group(1)` for `storage, read`, `@group(2)` for `storage, read_write`, `@group(3)` for textures/samplers, and `@group(0)` only for `test_in`/`test_out` in Seed 09!)
- **Seed 09 (`09_gpu_shader_parity.wgsl`)** MUST pass `loft test-gpu --json corpus/seeds_v2/09_gpu_shader_parity.wgsl` (all `test_*` entries `ok == true`).

### Grammar & Soundness Pitfalls Already Checked (Follow Strictly!)
1. **No `occluded_origin` L1 warnings:** In SDF scenes (Seeds 04, 05, 06, 07, 10), place all emitted rows so their AABB stays strictly above `y >= 0.05` (e.g. centers at `y = 0.55`, radii `<= 0.38`) so world origin `[0, 0, 0]` is NEVER inside any kind's AABB. Use `orbit(at: [0, 0.55, 0]@World, radius: 3.6m, height: 0.9m, period: 24s, fov: 38deg)` so nothing clips or triggers `near_clip_risk`.
2. **`loft.lark` match rule:** `match x { 0u => a, 1u => b, _ => c }` requires a comma before `_ =>`.
3. **`loft.lark` named call args:** Named args in `dispatch(...)` / `fn(...)` MUST be lowercase (`LIDENT`), whereas `use wgsl ... override { UPPER_NAME: 1.5 }` accepts BOTH uppercase and lowercase (`IDENT`).
4. **`loft test-gpu` standalone rule:** `loft test-gpu` reads `.wgsl` directly without `//@import` preprocessing — keep `09_gpu_shader_parity.wgsl` 100% standalone (zero `//@import`, zero holes) with `@group(0) @binding(0) var<storage, read> test_in: array<f32>;` and `@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;`.
5. **No `ColorHdr` read/write aliasing in Seed 10:** Use a 3-stage `fuse -> ColorHdr` DAG with a neighborhood `@compute` barrier (`let graded = ColorHdr |> post::expose |> post::warm_grade; let halo = graded |> post::blur_halo; (graded + halo) |> post::soft_shoulder`) followed by `tonemap_aces(ColorHdr, sky: sky_color)` so every pass has strictly disjoint read/write textures in BOTH fused and `--no-fuse` modes, and `tonemap_aces` supplies `sky_color` to satisfy `schedule.rs`!

### Exact Specifications for All 10 Seeds (`corpus/seeds_v2/`)

| # | Files | v2.1 Features Exercised | Exact Verified Pattern |
| --- | --- | --- | --- |
| **01** | `01_use_wgsl_aliases.loft`, `01_lib.wgsl`, `01_entry.wgsl` | `use wgsl`, `//@import "01_lib.wgsl" as lib`, `reads [X as Y]` / `writes [X as Y]`, per-entry `naga::compact` DCE (zero holes, zero `Unused*` stubs) | `01_lib.wgsl`: `fn band_rgb(t: f32) -> vec3f`, `fn tone_curve(c: vec3f) -> vec3f`. `01_entry.wgsl`: `//@import "01_lib.wgsl" as lib`; `struct CellRow { rgba: vec4f }`; `@group(1) @binding(0) var<storage, read> InBuf: array<CellRow>;`, `@group(2) @binding(0) var<storage, read_write> OutBuf: array<CellRow>;`, `@group(3) @binding(0) var SrcImg: texture_2d<f32>;`, `@group(3) @binding(1) var DstImg: texture_storage_2d<rgba16float, write>;`; entries `@compute fill_cells`, `@compute splat_img`, `@vertex vs_quad`, `@fragment fs_present`. `.loft`: `use wgsl "01_entry.wgsl" as fx`, `struct CellRow { rgba: v4 }`, `target Hdr: rgba16f view`, `table(Cells, row: CellRow, capacity: 256)`, 3 passes aliasing `Cells as OutBuf`, `Cells as InBuf` / `Hdr as DstImg`, `Hdr as SrcImg`. |
| **02** | `02_fuse_3stage_post.loft`, `02_post_stages.wgsl` | `fuse { ... \|> ... }` 3-stage pure pointwise post pipeline fused into 1 Swapchain `@fragment` pass (0 intermediate VRAM) + `PixelCtx` | `02_post_stages.wgsl`: `struct PixelCtx { coord: vec2u, uv: vec2f, dims: vec2u, time: f32 }`, `@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;`, `@compute @workgroup_size(8, 8) fn gen_plate(...)`, pure `fn expose(p: vec4f) -> vec4f`, `fn filmic_grade(p: vec4f) -> vec4f`, `fn encode_srgb(p: vec4f, ctx: PixelCtx) -> vec4f` (branchless vignette + sRGB, well under ALU/transcendental fuse caps). `.loft`: `pass gen` writes `Beauty as BeautyOut`, then `fuse { Swapchain = Beauty \|> post::expose \|> post::filmic_grade \|> post::encode_srgb }`. |
| **03** | `03_fuse_barrier_split.loft`, `03_barrier_stages.wgsl` | `fuse { \|> }` with non-local 3×3 neighborhood `@compute` barrier forcing pass split + auto-allocated transients (`base`, `glow`) + additive skip `(base + glow) \|> ...` | `03_barrier_stages.wgsl`: `@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;`, `@group(3) @binding(1) var Src: texture_2d<f32>;`, `@group(3) @binding(2) var Dst: texture_storage_2d<rgba16float, write>;`, `@compute gen_plate`, pure `expose`, `lift_gamma`, `@compute @workgroup_size(8, 8) fn blur_halo(...)` (3×3 clamped `textureLoad(Src, ...)` bloom writing `Dst`), pure `tone_present(p: vec4f, ctx: PixelCtx) -> vec4f`. `.loft`: `fuse { let base = Beauty \|> post::expose \|> post::lift_gamma; let glow = base \|> post::blur_halo; Swapchain = (base + glow) \|> post::tone_present }`. |
| **04** | `04_grouped_param_struct.loft` | Grouped `param` struct with per-field `in lo..hi` ranges, brace literal default, dotted field access (`look.exposure`, `look.tint`, `look.rough`) in both `build` and `kind` | `struct LookCfg { exposure: f in 0.2..4.0 = 1.0, rough: f in 0.08..0.95 = 0.32, tint: rgb = rgb(0.95, 0.90, 0.84) }`, `param look: LookCfg = LookCfg { exposure: 1.15, rough: 0.28, tint: rgb(0.96, 0.91, 0.85) }`, `kind Relic @World (at: p3@World, r: m > 0m = 0.32m)` with `trace(q) = sphere(q - at, r)` and `material(q, n) = ggx(look.tint * clamp(look.exposure * 0.65, 0.2, 1.0), look.rough, 0.15)`, `build` emits 3 rows at `y = 0.55`, standard `Realtime` schedule (`orbit`, `cull_indirect`, `render_bundle`, `tile_classify`, `shade_tiles`, `tonemap_aces`). |
| **05** | `05_typed_arrays_sdf.loft` | `[T; N]` const arrays (`[rgb; 4]`, `[f; 4]`), local `[f; 3]` array in GPU `fn`, static + dynamic indexing in shading & `build for` | `const PALETTE: [rgb; 4] = [rgb(0.84, 0.30, 0.24), rgb(0.24, 0.66, 0.54), rgb(0.28, 0.48, 0.84), rgb(0.88, 0.74, 0.30)]`, `const RADII: [f; 4] = [0.22, 0.28, 0.34, 0.26]`, `fn band_tint(slot: u, h: f) -> rgb { let stops: [f; 3] = [0.25, 0.55, 0.88]; let idx = if h < stops[0] { 0u } else if h < stops[1] { 1u } else { 2u }; mix(PALETTE[slot], PALETTE[(slot + 1u) % 4u], stops[idx] * 0.35) }`, `kind TotemBead @World (at: p3@World, r: m > 0m, slot: u)` with `trace(q) = sphere(q - at, r)`, `build for i in 0..4` reading `RADII[i]` at `y = 0.55`, standard `Realtime` schedule. |
| **06** | `06_space_ctors_with_normal.loft` | `p3(...)@World`, `v3(...)@World`, `d3(...)@World`, `n3(...)@World` space-qualified constructors + `with_normal(n2, bsdf)` multi-lobe material | `use stdlib::materials::bsdf::{ggx, coat, sheen}`. `kind CeramicOrb @World (at: p3@World, r: m > 0m = 0.36m)` with `trace(p: p3@World) = smin(sphere(p - at, r), capsule(p, at - v3(0.0, 0.18, 0.0)@World, at + v3(0.0, 0.22, 0.0)@World, r * 0.55), 0.06)`, `material(p, n)` computing `let micro_n = n3(n.x + 0.08 * sin(p.y * 18.0), n.y, n.z + 0.08 * cos(p.x * 18.0))@World`, `let key = d3(0.45, 0.80, 0.38)@World`, `let rim = max(dot(n, key), 0.0)`, returning `with_normal(micro_n, ggx(rgb(0.22, 0.52, 0.48) * (0.85 + 0.15 * rim), 0.28, 0.08)) + coat(0.35, 0.10) + sheen(rgb(0.7, 0.82, 0.80), 0.45)`. `build` uses `p3(0.0, 0.65, 0.0)@World + v3(x, 0.0, 0.0)@World`. Standard `Realtime` schedule. |
| **07** | `07_brace_structs_named_args.loft` | GPU `struct` with field defaults, brace struct literal constructors, returning `struct` from GPU `fn`, out-of-order named GPU `fn` args, `log2`/`exp2`/`round` builtins, `match` | `struct FinishSpec { albedo: rgb, rough: f = 0.34, metal: f = 0.12 }`, `fn make_finish(mode: u, height: f, gain: f) -> FinishSpec` using `log2`/`exp2`/`round` and `match mode { 0u => ..., 1u => ..., 2u => ..., _ => ... }` returning `FinishSpec { albedo: ..., rough: ... }` (testing both explicit & defaulted `metal`). `kind Pillar @World (at: p3@World, r: m > 0m, mode: u)` calls `make_finish(height: p.y - at.y, mode: mode, gain: 1.15)` (out-of-order named args!). `build for i in 0..3` at `y = 0.55`. Standard `Realtime` schedule. |
| **08** | `08_wgsl_override_specialize.loft`, `08_override_kernel.wgsl` | `use wgsl ... override { GAIN: 1.5, BANDS: 6u }` import-time specialization (`f32` + `u32` overrides) + per-pass lowercase override arg `dispatch(hi::render_bands, Hdr, tint_mix: 0.55)` | `08_override_kernel.wgsl`: `override GAIN: f32 = 1.0;`, `override BANDS: u32 = 4u;`, `override tint_mix: f32 = 0.2;`, `@group(3) @binding(0) var DstImg: texture_storage_2d<rgba16float, write>;`, `@group(3) @binding(1) var SrcImg: texture_2d<f32>;`, `@compute @workgroup_size(8, 8) fn render_bands(...)`, `@vertex vs_quad`, `@fragment fs_present`. `.loft`: `use wgsl "08_override_kernel.wgsl" as hi override { GAIN: 1.45, BANDS: 6u }`, `target Hdr: rgba16f view`, `pass gen reads [FrameUniform] writes [Hdr as DstImg] { dispatch(hi::render_bands, Hdr, tint_mix: 0.55) }`, `pass show reads [FrameUniform, Hdr as SrcImg] writes [Swapchain] { draw(hi::vs_quad, hi::fs_present, vertices: 3, cull: none) }`. |
| **09** | `09_gpu_shader_parity.wgsl`, `09_gpu_shader_parity.loft`, `09_parity_lib.wgsl` | `loft test-gpu` Seam C real-GPU shader parity suite (`test_in`/`test_out` ABI, 3 `@compute @workgroup_size(1) fn test_*` entries) + companion `.loft` scene using identical math via `use wgsl` | `09_gpu_shader_parity.wgsl` (100% standalone, 0 `//@import`, 0 holes): `@group(0) @binding(0) var<storage, read> test_in: array<f32>;`, `@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;`, helpers `srgb_encode`, `srgb_decode`, `luma709`, `aces_fit`, and 3 tests: `test_srgb_roundtrip` (`max_err < 1e-4`), `test_luma_weights` (`luma709(vec3f(1.0)) == 1.0`), `test_aces_monotonic` (strictly increasing on `[0, 10]`, bounded in `[0, 1]`). `09_parity_lib.wgsl`: `@compute gen_chart`, `@vertex vs_quad`, `@fragment fs_present` using `aces_fit` + `srgb_encode` (`@group(3)` textures). `09_gpu_shader_parity.loft`: `use wgsl "09_parity_lib.wgsl" as chart`, 2-pass schedule rendering the verified chart so all 10 `.loft` files pass `loft check --json --offline`. |
| **10** | `10_hero_v2_showcase.loft`, `10_hero_post.wgsl` | Complete compact (<95 lines) v2.1 hero scene combining SDF (`sphere` + `capsule` + `smin`) + grouped `param` + `[T; N]` + brace struct + named GPU args + `d3`/`n3(...)@World` + `with_normal` + `use wgsl ... override` + `fuse -> ColorHdr` barrier DAG + `tonemap_aces` | `10_hero_post.wgsl`: `override GAIN: f32 = 1.1;`, `@group(3) @binding(0) var Src: texture_2d<f32>;`, `@group(3) @binding(1) var Dst: texture_storage_2d<rgba16float, write>;`, pure `expose(p: vec4f) -> vec4f`, pure `warm_grade(p: vec4f) -> vec4f`, `@compute @workgroup_size(8, 8) fn blur_halo(...)` (3×3 glow), pure `soft_shoulder(p: vec4f) -> vec4f`. `.loft`: `use wgsl "10_hero_post.wgsl" as post override { GAIN: 1.15 }`, grouped `param hero: HeroCfg`, `const PALETTE: [rgb; 3]`, `struct ShadeCfg`, `fn shade_cfg(...) -> ShadeCfg`, `kind HeroTotem @World (...)` using `with_normal` + `d3`/`n3(...)@World`, `build for i in 0..3` at `y = 0.65`, `schedule Main` running `orbit`, `cull_indirect`, `render_bundle`, `tile_classify`, `shade_tiles`, `fuse -> ColorHdr { let graded = ColorHdr \|> post::expose \|> post::warm_grade; let halo = graded \|> post::blur_halo; (graded + halo) \|> post::soft_shoulder }`, `tonemap_aces(ColorHdr, sky: sky_color)`. |

#### `corpus/seeds_v2/manifest.json`
JSON manifest with:
```json
{
  "schema_version": "loft-seeds-v2.1",
  "description": "Additive Loft v2.1 idiomatic authoring & RL training exemplar pack (zero {{HOLE}} templates, zero Unused* stubs).",
  "frozen_v1_untouched": true,
  "seeds": [
    {
      "id": "01_use_wgsl_aliases",
      "title": "use wgsl + //@import + explicit resource binding aliases",
      "entry": "01_use_wgsl_aliases.loft",
      "wgsl": ["01_lib.wgsl", "01_entry.wgsl"],
      "gpu_test": null,
      "features": ["use_wgsl", "wgsl_import", "binding_aliases", "naga_compact_dce"]
    }
  ]
}
```
Include all 10 entries (`01`..`10`), with `"gpu_test": "09_gpu_shader_parity.wgsl"` on Seed 09 and `"test_no_fuse": true` on Seeds 02, 03, and 10.

#### `corpus/seeds_v2/verify.py`
Stdlib-only Python 3 script (`--loft-bin target/lab/loft`, `--cpu-only` / `--gpu`):
1. Reads `manifest.json` and verifies all referenced `.loft` and `.wgsl` files exist.
2. Runs `python3 tools/wgsl_lint.py --forbid-holes --strict-groups corpus/seeds_v2` (asserts exit 0, 0 errors, 0 warnings).
3. Runs `<loft-bin> wgsl-check --forbid-holes --json corpus/seeds_v2` (asserts `ok == true`, `failed == 0`).
4. Runs `<loft-bin> check --json --offline <entry>` on all 10 `.loft` files (asserts `ok == true`, `exit_code == 0`, `l0_static.diagnostics == []`, `l1_spatial.warnings == []`).
5. For seeds with `"test_no_fuse": true` (02, 03, 10), also runs `<loft-bin> check --json --offline --no-fuse <entry>` (asserts `ok == true`).
6. Runs `<loft-bin> lint --strict <all 10 .loft files>` (asserts exit 0).
7. When `--gpu` is passed, runs `<loft-bin> test-gpu --json corpus/seeds_v2/09_gpu_shader_parity.wgsl` (asserts `ok == true`, `passed == 3`, `failed == 0`).

### He10 Verification Commands
```sh
python3 tools/wgsl_lint.py --forbid-holes --strict-groups corpus/seeds_v2
uv run --script tools/check_loft_grammar.py corpus/seeds_v2/*.loft
uv run --no-project python tools/check_corpus.py
python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --cpu-only
# (And once on GPU lock: tools/gpu_lock.sh python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --gpu)
```

---

## 5. Integration Checklist (After He7–He10 Land)

1. `python3 tools/lines.py` → `Rust core ≤ 25,400 / 25,500 PASS`, `loft-runner 4,067 / 4,100 PASS`, `loft-cli/native 0 / 450 PASS`, `loft-std wgpu deps 0 / 0 PASS`.
2. `tools/check.sh static` → PASS (includes `wgsl_lint.py stdlib`, `wgsl_lint.py --forbid-holes` on v2.1 smokes + `corpus/seeds_v2` + `stdlib/post/stages_*`, `check_corpus.py`, `spec_cards` budget, and `check_loft_grammar.py` covering `AGENT_CARD.md` + all 10 `corpus/seeds_v2/*.loft`).
3. `python3 -m unittest tools/test_wgsl_lint.py -v` → PASS.
4. `target/lab/loft spec list --json` → `all_within_budget: true`.
5. `python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --gpu` (under `tools/gpu_lock.sh`) → 10/10 seeds PASS (`check --json`, `wgsl-check --forbid-holes`, `lint --strict`, `--no-fuse`, `test-gpu`).
6. Verify `git status` shows **zero changes** in `out/seeds_v1/`, `crates/loft-runner/`, or `crates/loft-cli/src/render.rs`.
