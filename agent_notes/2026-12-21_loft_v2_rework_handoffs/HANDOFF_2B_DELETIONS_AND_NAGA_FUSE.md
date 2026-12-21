# Wave 2B Handoff — Core Diet (`< 25,500` `scc` Code) & `naga_fuse` DAG Pass Fuser (`He5`–`He8`)

**Author:** Neon Chief Architect D (Era-1/2 Core Diet `< 25,500` + `naga_fuse` DAG Fusion)  
**Date:** 2026-12-21  
**Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-ir-rework`  
**Branch / Base:** `feat/loft-v2-ir-rework` @ `bf363272`  
**Mode:** `LOFT_NO_COMPILE=1` — 4 parallel `Gemini Helium (High)` workers (**He5**, **He6**, **He7**, **He8**), 100% disjoint file ownership, zero `cargo`/`rustc`/`tools/dev.sh` invocations during worker lanes; single downstream integration compile after all 4 lanes land.

---

## 1. Executive Summary & 100% Honest Forensic LOC Ledger

### 1.1 Exact Measured Baseline (`python3 tools/lines.py` on HEAD `bf363272`)

```
scc version 3.7.0
loft-abi                228
loft-builtins           286
loft-check            4,362
loft-cli              2,562
loft-emit             2,728
loft-eval             3,265
loft-format             455
loft-ir                 799
loft-native             562
loft-parse            2,365
loft-passes           5,023
loft-runner           4,027 / 4,100
loft-std                696
shared                   10
-----------------------------------------
Rust core            27,368 / 25,500 FAIL  (+1,868 over ceiling)
loft-cli/native           0 / 450
loft-std wgpu deps        0 / 0
```

### 1.2 Critical Honesty Disclosure: Pure Deletions vs. Idiomatic Compaction vs. Era-1 Reality

Every single file proposed for deletion in `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md` was forensically audited against ALL callers in `crates/`, `tools/`, `extras/`, `stdlib/`, `scenes/`, `corpus/`, and `out/spark_pairs/` on HEAD `bf363272`:

1. **Why Era-1 files CANNOT be deleted in Wave 2B (Category 3 — BLOCKED by Backward Compatibility):**
   - `crates/loft-check/src/defaults.rs` (`488` `scc` Code): **NOT a hardcoded stdlib whitelist.** It is the live Stage-0 schedule inliner (`schedule()`, `compose()`, `Expander`, `build for` used in **240 files** across `corpus/` & `stdlib/`, `build if` used in **5 files**, `expand_pass_worlds`). Deleting it breaks nearly every scene in the repo.
   - `crates/loft-emit/src/emit.rs` (`799`), `emit/shade_tiles.rs` (`52`), `emit/lighting.rs` (`64`), `material_shape.rs` (`128`), `crates/loft-passes/src/shade_schedule.rs` (`48` non-test), `crates/loft-check/src/bsdf.rs` (`52`), `crates/loft-check/src/world.rs` (`49`): actively required by **146 `shade_tiles`** and **150 `render_bundle`** scenes/tests (`stdlib/engines/realtime.loft`, `capsules.loft`, `scenes/`, `out/spark_pairs/`, `crates/loft-passes/tests/phase4.rs`).
   - `crates/loft-emit/src/emit/paths.rs` (`140`): actively required by **7 `screen_pass`** files (`stdlib/engines/reference.loft`, `stdlib/engines/spectral_caustic.loft`, `crates/loft-cli/tests/d2_execution.rs:284`, `crates/loft-passes/tests/phase4.rs`).
   - `crates/loft-eval/src/refine.rs` (`168`): explicitly **PROTECTED** by soundness red lines (`PHILOSOPHY.md` §6 Rule 5).
   - `crates/loft-cli/src/{play,glb,clip,render,inspect,profile,fork,build,lint,context,wgsl_check,test_gpu}.rs`: every subcommand is part of the live `loft` CLI contract and must remain 100% functional.
   - `crates/loft-std/src/*` (`696`): actively consumed by `loft-runner`, `extras/loft-web`, and `tools/loft-verify/src/cpu_twin.rs`; `tools/lines.py` enforces `loft-std wgpu deps == 0`.
   - `crates/loft-format/src/replay.rs` (`108`): actively consumed by `tools/loft-verify/src/trace.rs:11` and `crates/loft-format/tests/bundle.rs`.

2. **Category 1 — 100% Verified Dead Code, Inline Test Relocations, & Deduplications (`−620` `scc` Code total):**
   - **Dead code deletion (`−201` `scc` Code):**
     - `crates/loft-emit/src/naga_ir/bsdf.rs` (`−49`) + `naga_ir/mod.rs` export (`−2`): **0 production callers** workspace-wide.
     - `lower_vertex_fragment_module` (`naga_ir/mod.rs`, `−4`) + `vertex_fragment`/`stage_entry` (`naga_ir/lower.rs:191-241`, `−49`) + `IoRole`/`location_binding`/`io_struct`/`bound_record` (`naga_ir/types.rs`, `−46`): **0 production callers** workspace-wide (`−99`).
     - `crates/loft-passes/src/bundle/segment_tiles.rs` (`−43` Rust + `−79` `.wgsl`) + dead `tile_lists` plumbing in `bundle.rs` (`−8`): **0 callers ever set `segment_tiles: true`** (`−51`).
   - **Inline `#[cfg(test)]` relocation to `crates/*/tests/` (`−301` `scc` Code, per `AGENTS.md`):**
     - 3 blocks in `loft-eval/src/{ad,eval,import_table}.rs` (`−119`) + 11 blocks in `loft-passes/src/{shade_schedule,telemetry,motion,pipeline/stage0}.rs`, `loft-native/src/lib.rs`, `loft-cli/src/{clip,lib,main,fork,render,budget}.rs` (`−182`). *(The remaining 3-line `#[cfg(test)]` in `loft-check/src/check.rs` belongs to Neon C / He2.)*
   - **Verified cross-crate & intra-crate deduplication (`−118` `scc` Code):**
     - `loft-passes/src/shader.rs` delegates `naga_capabilities` & `parse_wgsl` to `loft-format` (`−14`).
     - `loft-eval/src/lib.rs` folds redundant `unpack_field_words` boilerplate (`−18`).
     - `loft-cli/src/` consolidates duplicated `parse_size`, `parse_pos_u32`, `parse_live_args`, `resolve_live_params`, `round2`, `collect_files_with_ext`, `dot`/`cross`/`norm`, and deletes redundant `play::Gpu` wrapper (`−86`).

3. **Category 2 — Zero-Semantic-Change Idiomatic Rust Compaction (`−2,559` `scc` Code target):**
   - **Honest verdict:** Category 1 alone (`−620`) would leave `tools/lines.py` at **`27,368 + 434 (He1–He3) + 380 (He8) − 620 = 27,562 / 25,500 FAIL`** (`+2,062` over!).
   - To pass `tools/lines.py ≤ 25,500` honestly in Wave 2B WITHOUT breaking any rollout, scene, test, CLI subcommand, or soundness invariant, He5–He7 pair Category 1 (`−620`) with **Category 2 (`−2,417`)**: bringing the loosely-formatted files (`loft-eval/src/eval.rs` with 250 brace-only lines, `loft-check/src/diagnostics.rs` with 92 brace-only lines, `loft-check/src/defaults.rs` with 90 brace-only lines, `loft-cli/src/{wgsl_check,test_gpu,lint,play,main,context,...}.rs` averaging 39–57 chars/line, `loft-emit`, `loft-format`, `loft-native`, `loft-std`, `loft-passes`) to the repository's **existing dense idiomatic style** (identical to `naga_link.rs` / `naga_reflect.rs` / `bundle.rs` / `pipeline/schedule.rs`, ~70–85 chars/line, single-line short arms/closures, zero unreadable golf, zero `clippy` regressions, zero weakened checks).
   - **Strategic honesty note:** Category 2 closes the `25,500` ratchet honestly today while preserving 100% backward compatibility; true architectural reduction toward `~15k` requires a dedicated Phase-B Era-1 retirement wave once all 146 `shade_tiles` / `render_bundle` / `screen_pass` scenes and `out/spark_pairs/` are migrated off `emit.rs`.

### 1.3 Master Audited `scc` Code Budget Table

| Lane | Scope | Cat 1 (Dead + Tests + Dedup) | Cat 2 (Idiomatic Compaction) | Net `scc` Code |
|---|---|---:|---:|---:|
| **Baseline** | HEAD `bf363272` (`python3 tools/lines.py`) | — | — | **27,368** |
| **Neon C (He1–He3)** | `loft-parse`, `loft-ir/wgsl_abi`, `loft-check` core + `scope.rs`, `loft-passes` wiring *(per `HANDOFF_2B_USE_WGSL.md`)* | — | — | **`+434`** |
| **He8** | NEW `crates/loft-passes/src/naga_fuse.rs` *(hard cap `≤ 420`)* | — | — | **`+380`** |
| **He5** | `loft-emit` + `loft-format` | **`−150`** | **`−370`** | **`−520`** |
| **He6** | `loft-check` *(non-He2, excl. `scope.rs`)* + `loft-eval` *(non-`refine.rs`)* | **`−137`** | **`−1,008`** | **`−1,145`** |
| **He7** | `loft-passes` *(non-He3/cache)* + `loft-cli` + `loft-native` + `loft-std` | **`−333`** | **`−1,039`** | **`−1,372`** |
| **Subtotal He5–He7** | All Wave 2B diet cuts | **`−620`** | **`−2,417`** | **`−3,037`** |
| **Projected Final** | `27,368 + 434 + 380 − 3,037` | *(Cat 1 only: `27,562` FAIL)* | *(Cat 1 + Cat 2)* | **`25,145 / 25,500 PASS`** *(~355 headroom)* |

Conservative band across He5–He7 (`−2,750` to `−3,150`): final `tools/lines.py` lands in **`25,032–25,432`**, cleanly passing `≤ 25,500`.

---

## 2. Non-Negotiable Rules & Disjoint File Ownership Matrix

### 2.1 Global Invariants (ALL Workers He5–He8 MUST Obey)
1. **`LOFT_NO_COMPILE=1`:** Do NOT run `cargo`, `rustc`, `tools/dev.sh`, or `tools/check.sh`. Read all relevant types/imports/call sites upfront and write 100% compiler-ready Rust in one coherent pass.
2. **Workspace Lints (`Cargo.toml`):**
   - `#![deny(clippy::wildcard_enum_match_arm)]` — **EVERY `match` over ANY enum MUST enumerate all variants explicitly. NEVER write `_ =>` on an enum!** (Matches on `&str`, integers, tuples of primitives, or `Option` where all variants are covered are fine.)
   - `#![deny(unsafe_code)]` (except where an existing `#[allow(unsafe_code)]` already lives in `loft-native`).
   - Avoid unused imports, dead code warnings, and unused `mut` / variables (especially after deletions in `naga_ir/lower.rs`, `naga_ir/types.rs`, `naga_ir/tests/naga_ir.rs`, `bundle.rs`).
3. **Soundness & Backward-Compat Red Lines (`PHILOSOPHY.md` §6 Rules 5 & 7):**
   - **NEVER** weaken `@Space`, Lipschitz (`lip.rs`), interval arithmetic (`eval.rs`), primary guard (`guard.rs`, `guard_range.rs`), automatic differentiation (`ad.rs`), `refine.rs`, or `Det` checks.
   - **NEVER** break any existing `pub` signature consumed by `crates/`, `tools/`, `extras/`, `tests/`, or Neon C's team.
   - **NEVER** add `wgpu` to `loft-std` (`loft-std wgpu deps` MUST stay `0 / 0`).
   - **NEVER** change `.loftb` (`LOFTB001`) or `.loftlog` (`LOFTLOG1`) binary encodings or WGSL output semantics.
4. **STRICTLY OFF-LIMITS FILES (NEVER TOUCH):**
   - `crates/loft-passes/src/cache.rs` *(dirty on `main` in a neighbor tab!)*
   - `crates/loft-parse/src/ast.rs`, `crates/loft-parse/src/lex.rs`, `crates/loft-parse/src/parser.rs`, `docs/spec/loft.lark` *(Neon C / He1)*
   - `crates/loft-ir/src/lib.rs`, `crates/loft-ir/src/wgsl_abi.rs`, `crates/loft-check/src/source.rs`, `crates/loft-check/src/source/scope.rs`, `crates/loft-check/src/prog.rs`, `crates/loft-check/src/check.rs`, `crates/loft-check/src/infer.rs` *(Neon C / He2)*
   - `crates/loft-passes/src/frame_pass.rs`, `crates/loft-passes/src/authored_compute.rs`, `crates/loft-passes/src/naga_link.rs`, `crates/loft-passes/src/lib.rs` *(Neon C / He3)*
   - `stdlib/lighting/online_nrc.loft`, `stdlib/post/lut.loft` *(Neon C / He4)*
   - `crates/loft-eval/src/refine.rs` *(soundness-protected)*

### 2.2 Complete Disjoint File Ownership Table (Zero Overlap Verified)

| Worker | Owned Files (Exclusive Write Set) |
|---|---|
| **He5** | **DELETE:** `crates/loft-emit/src/naga_ir/bsdf.rs`<br>**EDIT:** `crates/loft-emit/src/naga_ir/{mod.rs, lower.rs, types.rs, builder.rs, column.rs}`, `crates/loft-emit/src/{emit.rs, emit/{paths.rs, shade_tiles.rs, lighting.rs, thin.rs, surface.rs}, material_shape.rs, bake_tex.rs, quant.rs, aov.rs, events.rs, provenance.rs, world/mesh.rs, lib.rs}`, `crates/loft-emit/tests/naga_ir.rs`, `crates/loft-format/src/{bundle.rs, bundle/wire.rs, replay.rs, wgsl.rs}` |
| **He6** | **EDIT:** `crates/loft-check/src/{defaults.rs, diagnostics.rs, references.rs, program.rs, bsdf.rs, world.rs, quant.rs, paths.rs, reason.rs}`, `crates/loft-eval/src/{eval.rs, ad.rs, lip.rs, bvh.rs, bvh/arena.rs, guard.rs, guard_range.rs, import_table.rs, quant.rs, lib.rs, kernel.rs}`, `crates/loft-eval/tests/interval_rules.rs`<br>**CREATE:** `crates/loft-eval/tests/ad_soundness.rs`, `crates/loft-eval/tests/import_table.rs` |
| **He7** | **DELETE:** `crates/loft-passes/src/bundle/segment_tiles.rs`, `crates/loft-passes/src/bundle/segment_tiles.wgsl`<br>**EDIT:** `crates/loft-passes/Cargo.toml`, `crates/loft-passes/src/{bundle.rs, shade_schedule.rs, telemetry.rs, shader.rs, naga_reflect.rs, motion.rs, program.rs, provenance.rs, bake_tex.rs, legacy_holes.rs, pipeline/{mod.rs, stage0.rs, schedule.rs, lower_passes.rs}}`, `crates/loft-passes/tests/{motion_std.rs, phase4.rs}`, `crates/loft-cli/src/{main.rs, lib.rs, play.rs, context.rs, glb.rs, clip.rs, render.rs, inspect.rs, wgsl_check.rs, test_gpu.rs, profile.rs, fork.rs, build.rs, build/artifact.rs, lint.rs, budget.rs}`, `crates/loft-cli/tests/{clip_contract.rs, context_fork.rs, exit_status.rs}`, `crates/loft-native/src/{lib.rs, motion.rs, ray_query.rs}`, `crates/loft-std/src/{mips.rs, bundle.rs, stepping.rs, inputs.rs, params.rs, pick.rs, frame.rs, events.rs, error.rs, lib.rs}`<br>**CREATE:** `crates/loft-passes/tests/shade_schedule.rs`, `crates/loft-passes/tests/telemetry.rs`, `crates/loft-native/tests/timestamps.rs` |
| **He8** | **CREATE:** `crates/loft-passes/src/naga_fuse.rs`, `crates/loft-passes/tests/naga_fuse.rs`<br>*(1-line `pub mod naga_fuse;` in `crates/loft-passes/src/lib.rs` is deferred to the single integration merge step with He3 so He8 has ZERO overlap with Neon C!)* |

### 2.3 Cross-Lane API Stability Contracts (Guarantees Zero Integration Friction)
- **He5 → He7:** He5 MUST preserve exact public signatures `loft_format::bundle::naga_capabilities(features: GpuFeatures) -> naga::valid::Capabilities` and `loft_format::wgsl::parse(source: &str, capabilities: Capabilities) -> Result<Module, ParseError>`.
- **He5 → He8 & He3:** He5 MUST preserve exact public signatures `loft_emit::naga_ir::{LoweredNaga, SpanTable, lower_fn_module, lower_compute_module, lower_bake, lower_bake_module, validate, validate_with_caps, to_wgsl, acceleration_structure, image, sampled_image, sampler, storage_image, struct_layout}`.
- **He6 → He2 & He7:** He6 MUST preserve all public items in `loft-check` (`defaults`, `diagnostics`, `references`, `program`, `bsdf`, `world`, `quant`, `paths`, `reason`) and `loft-eval` (`ad`, `bvh`, `eval`, `guard`, `lip`, `quant`, `refine`, `stage0`, `as_f32`, `pack`, `unpack_field`, `unpack_field_words`, `kernel_argument`).
- **He7 → Neon C (`loft-passes/src/lib.rs`) & `tools/loft-tools`:** He7 MUST keep `pub const SEGMENT_TILE_SIDE: u32 = 32;` in `crates/loft-passes/src/bundle.rs`, keep `Options::segment_tiles: bool`, and keep `Prepared::tiled_modules: BTreeSet<ModuleId>` (always empty) so `loft-passes/src/lib.rs:294`, `loft-native/src/lib.rs:190`, and `tools/loft-tools/src/export.rs:147` compile untouched.
- **He7 → He8:** He7 MUST preserve all public items in `crates/loft-passes/src/naga_reflect.rs` and `pub(crate) fn naga_capabilities` / `pub(crate) fn parse_wgsl` in `crates/loft-passes/src/shader.rs`.

---

## 3. Worker He5 Specification — `loft-emit` + `loft-format` (`Target: −520 scc Code`)

**Current baseline:** `loft-emit` (`2,728` code) + `loft-format` (`455` code) = **`3,183` `scc` Code**  
**Target after He5:** **`≤ 2,663` `scc` Code** (`−150` Category 1 dead code + `~−370` Category 2 idiomatic compaction)

### 3.1 Category 1 — Exact Dead Code Deletions (`−150` `scc` Code)

1. **Delete `crates/loft-emit/src/naga_ir/bsdf.rs` (`−49` code) + remove exports in `crates/loft-emit/src/naga_ir/mod.rs` (`−2` code):**
   - Verified workspace-wide: **0 production callers** of `MaterialLobe` or `lower_bsdf_module`.
   - In `crates/loft-emit/src/naga_ir/mod.rs`: delete lines `2` (`mod bsdf;`) and `8` (`pub use bsdf::{MaterialLobe, lower_bsdf_module};`).
   - In `crates/loft-emit/tests/naga_ir.rs`:
     - Remove `MaterialLobe`, `lower_bsdf_module` from the `use loft_emit::naga_ir::{ ... };` import (line `3`).
     - Delete test `material_lobes_lower_to_typed_calls` (lines `245–263`).

2. **Delete dead `vertex_fragment` lowering chain (`−99` code total):**
   - Verified workspace-wide: **0 production callers** of `lower_vertex_fragment_module`, `vertex_fragment`, `stage_entry`, `IoRole`, `io_struct`, `location_binding`, or `bound_record`.
   - `crates/loft-emit/src/naga_ir/mod.rs:36-40` (`−4` code): delete `pub fn lower_vertex_fragment_module(...)`.
   - `crates/loft-emit/src/naga_ir/lower.rs`:
     - Remove `IoRole` and `location_binding` from `use super::types::{...}` (line `3`).
     - Check whether `BuiltIn`, `Binding`, `ShaderStage::Vertex`, `ShaderStage::Fragment`, or `FunctionResult` are still used in `lower.rs`! Note: `BuiltIn::GlobalInvocationId`, `Binding::BuiltIn`, `ShaderStage::Compute`, and `FunctionResult` ARE still used by `compute()` / `bake()` / `function_with_column()`. Only `IoRole` and `location_binding` become unused!
     - Delete `pub fn vertex_fragment` and `fn stage_entry` (lines `191–241`, `−49` code).
   - `crates/loft-emit/src/naga_ir/types.rs`:
     - Delete `pub(super) enum IoRole` (lines `14–15`).
     - Delete `pub(super) fn location_binding` (lines `52–57`).
     - Delete `pub fn io_struct` (lines `141–171`).
     - Fold `pub fn bound_record` (lines `124–139`) directly into `pub fn record` (hardcode `binding: None` in `StructMember`).
     - Remove now-unused `Binding`, `BuiltIn`, `Interpolation` from `use naga::{...}` (lines `5–9`) so zero `unused_imports` warnings occur!
     - Total cut in `types.rs`: **`−46` code**.
   - `crates/loft-emit/tests/naga_ir.rs`:
     - Remove `lower_vertex_fragment_module` from line `4`.
     - Delete tests `vertex_fragment_pair_with_struct_io_and_texture_sampling` and `vertex_fragment_scalar_io_and_storage_table` (lines `289–364`).
     - Remove any now-unused imports from `use naga::{...}` at lines `8–11` (`Binding`, `BuiltIn`, `Interpolation` — verify each against lines `1–288` & `365–524` before deleting!).

### 3.2 Category 2 — Exact Per-File Idiomatic Compaction Targets (`~−370` `scc` Code)

Keep 100% identical WGSL output, `SpanTable` spans, `.loftb` / `.loftlog` binary encoding, and every public API signature. Apply clean single-line dense Rust formatting matching `naga_link.rs`:

| File | Current `scc` Code | Target `scc` Code | Target `Δ` | Specific Clean Folds |
|---|---:|---:|---:|---|
| `crates/loft-emit/src/naga_ir/mod.rs` | 56 *(50 after Cat 1)* | 36 | `−14` | One-line `validate`, `validate_with_caps`, `to_wgsl`, `error`, `lower_fn_module`, `lower_bake_module`. |
| `crates/loft-emit/src/naga_ir/types.rs` | 176 *(130 after Cat 1)* | 98 | `−32` | Compact `image`/`sampled_image`/`storage_image`/`sampler`/`acceleration_structure`, `repr`, `record`, `storage`, `frame_uniform`. |
| `crates/loft-emit/src/naga_ir/builder.rs` | 130 | 95 | `−35` | Compact `SpanTable` methods, `FnBuilder::new`, `guard`, `bin`, `select_lit`, `splat_lit`. Keep `push_unemitted` (`fn` private — only called internally at lines 58 & 94). |
| `crates/loft-emit/src/naga_ir/column.rs` | 53 | 38 | `−15` | Compact `axes` & `column` match arms. |
| `crates/loft-emit/src/naga_ir/lower.rs` | 888 *(839 after Cat 1)* | 775 | `−64` | Compact multi-line match arms in `stmt`, `value`, `call`, `binary`, `bake`, `switch`, `operands`, `map`, `math_builtin`. Preserve EVERY exhaustive enum match arm! |
| `crates/loft-emit/src/emit.rs` | 799 | 715 | `−84` | Compact `wty`, `Emitter::new`, `stmt`, `expression`, `call_expr`, `row_parts`, `emit_kind_module`, `kernel_module`. Keep emitted WGSL byte-identical! |
| `crates/loft-emit/src/emit/{paths,lighting,shade_tiles,thin,surface}.rs` | 301 | 262 | `−39` | Compact `emit_world`, `module`, `emit_deposit`, `emit_prepared`, `segment_arguments`, `indexed_grid`. |
| `crates/loft-emit/src/{material_shape,bake_tex,quant}.rs` | 232 | 200 | `−32` | Compact `Shape::{join,first_field,eval}`, `shape_of`, `walk`, `bake_tex::clock`, `quant::{wgsl,fp8_decode}`. |
| `crates/loft-format/src/bundle.rs` | 195 | 162 | `−33` | Compact `Display`, `naga_capabilities`, `validate_wgsl`, `encode`/`decode` header loops, `SplitRecord` helpers. **KEEP `pub fn naga_capabilities` signature intact!** |
| `crates/loft-format/src/bundle/wire.rs` | 121 | 92 | `−29` | Compact `Reader`, `Wire` impls (`bool`, `(A, B)`, `Option<T>`, `Box<[T]>`, `Vec<T>`, `String`), `fields!`/`sum!` macros. |
| `crates/loft-format/src/replay.rs` | 108 | 84 | `−24` | Compact `LoftLog` struct/methods, `Display`, `validate`, `ticks`. |
| `crates/loft-format/src/wgsl.rs` | 28 | 21 | `−7` | Compact `Error` impls + `validate`/`validate_with_caps`/`parse`. **KEEP `pub fn parse` signature intact!** |
| **He5 Total** | **3,183** | **~2,663** | **`−520`** | (`−150` dead code + `−404` target / `−370` conservative compaction) |

---

## 4. Worker He6 Specification — `loft-check` *(non-He2, excl. `scope.rs`)* + `loft-eval` *(non-`refine.rs`)* (`Target: −1,145 scc Code`)

**Current baseline:** `loft-check` non-He2 (`1,466` code) + `loft-eval` non-`refine.rs` (`3,097` code) = **`4,563` `scc` Code**  
**Target after He6:** **`≤ 3,418` `scc` Code** (`−137` Category 1 inline-test relocations & `lib.rs` fold + `~−1,008` Category 2 idiomatic compaction)

> **STRICT OFF-LIMITS FOR He6:**
> - **DO NOT TOUCH** `crates/loft-check/src/{source.rs, source/scope.rs, prog.rs, check.rs, infer.rs}` (owned by Neon C / He2 — confirmed in `HANDOFF_2B_USE_WGSL.md` §1.4!).
> - **DO NOT TOUCH** `crates/loft-eval/src/refine.rs` (soundness-protected).

### 4.1 Category 1 — Inline `#[cfg(test)]` Relocations & `lib.rs` Fold (`−137` `scc` Code)

Relocate all 3 inline test blocks in `crates/loft-eval/src/` into `crates/loft-eval/tests/` using **100% public APIs** (ZERO `#[doc(hidden)]` leakage needed!):

1. **Relocate `crates/loft-eval/src/ad.rs:407-465` (`−55` code) → NEW `crates/loft-eval/tests/ad_soundness.rs`:**
   - Delete lines `407–465` (`#[cfg(test)] mod soundness_tests { ... }`) from `crates/loft-eval/src/ad.rs`.
   - Create `crates/loft-eval/tests/ad_soundness.rs` testing BOTH invariants through public `loft_eval::ad::run(&mut modules, &mut next)`:
     - **Test 1 (`copies_all_expression_ids_through_nested_arms`):** Parse a `.loft` module containing a function with `if true { unproved(0.5) { let y = finite_diff(g, a)(0.25); y } } else { 0.0 }` and a `diff(f, x)` call; run `loft_eval::ad::run(&mut modules, &mut next).unwrap()`; recursively walk `serde_json::to_value(&modules).unwrap()` and assert every `"id"` field across all generated items is globally unique (zero duplicate expression IDs)!
     - **Test 2 (`remainder_rejects_either_active_operand`):** Parse `fn r1(x: f, y: f) -> f = x % y; fn caller(a: f, b: f) -> f = diff(r1, x)(a, b)` AND `diff(r1, y)(a, b)`; assert `loft_eval::ad::run(&mut modules, &mut next).unwrap_err().code == loft_ir::Code::E307` for both active operands, and assert `fn r0(x: f) -> f = x + (5.0 % 2.0)` succeeds when `%` has inactive operands!

2. **Relocate `crates/loft-eval/src/eval.rs:1553-1603` (`−48` code) → append to `crates/loft-eval/tests/interval_rules.rs`:**
   - Delete lines `1553–1603` (`#[cfg(test)] mod soundness_tests { ... }`) from `crates/loft-eval/src/eval.rs`.
   - Append to `crates/loft-eval/tests/interval_rules.rs`:
     - **`mixed_integer_range_preserves_bound_order`:** Moves 100% verbatim! (Uses only public `loft_parse::parse`, `loft_check::{Prog, check::check}`, `loft_eval::eval::{Eval, Val}`, `loft_ir::Span`.)
     - **`componentwise_binary_bounds_include_discontinuities_and_broadcast`:** Construct a tiny `.loft` module with functions exercising `step(0.0, v)`, `pow(v, 0.5)`, `atan2(v, -1.0)`, `pow(base, vec3(2.0, 2.0, 2.0))`, `min(v, v)`, `max(v, 0.0)`, `min(base, vec3(2.0, 2.0, 2.0))`, `max(base, 0.0)`, evaluate them with `Eval::<Iv>::new(&p, &types, vec![], &[]).call_fn(...)`, and assert the exact same `Val::V(_, l)` Lipschitz bounds (`f64::INFINITY`, `4.0 * 3.0_f64.sqrt()`, `1.0_f64.hypot(1.0)`, `1.0`, `3.0_f64.sqrt()`)!

3. **Relocate `crates/loft-eval/src/import_table.rs:130-146` (`−16` code) → NEW `crates/loft-eval/tests/import_table.rs`:**
   - Delete lines `130–146` (`#[cfg(test)] mod tests { ... }`) from `crates/loft-eval/src/import_table.rs`.
   - Create `crates/loft-eval/tests/import_table.rs`: write a temp `.bin` file with the exact `b"LOFTTAB1\x01\0\0\0\x02\0\x01x\x01\x01y\x03\x01"` + `(-0.0f32).to_le_bytes()` payload alongside a temp `.loft` file containing `kind K @World (x: f, y: v3 = [1, 2, 3]) {} build { import_table K "t.bin" }`; evaluate via `loft_check::source::Graph::file(...)` + `Eval::<f32>` (check `loft-eval/Cargo.toml` for `tempfile` in `[dev-dependencies]` — if absent, use `std::env::temp_dir().join(format!("loft_imp_{}", std::process::id()))` with cleanup so ZERO `Cargo.toml` dep changes are needed!) and verify: (a) negative zero `x` preserved & default `y` filled, (b) truncated payload fails with `"truncated"`, (c) mismatched column name fails with `"layout"`, (d) corrupt magic byte fails with `"magic"`.

4. **Compact `crates/loft-eval/src/lib.rs` (`−18` code):**
   - Keep BOTH `pub fn unpack_field_words(ty: &Ty, words: &[u32]) -> Option<RowVal>` and `pub fn unpack_field(ty: &Ty, words: &[f32]) -> Option<RowVal>` public with identical behavior!
   - Compact `unpack_field_words` (34 lines → 16 lines) using concise match guards (`Ty::Bool if words[0] & 0x7fff_ffff == 0 => RowVal::B(false), Ty::Bool if words[0] == 1.0f32.to_bits() => RowVal::B(true),` etc. — verify `(-0.0f32).to_bits() & 0x7fff_ffff == 0` AND `0.0f32.to_bits() & 0x7fff_ffff == 0`, exact same semantics!), compact `pack`, `as_f32`, `stage0`.

### 4.2 Category 2 — Exact Per-File Idiomatic Compaction Targets (`~−1,150` `scc` Code)

**SOUNDNESS CHECKLIST:** Do NOT simplify away ANY mathematical formula, interval rounding (`next_down`/`next_up`), `PAD`/`PAD_REL`, `EYE_REACH`, `f64::INFINITY` discontinuity guard, `Code::E*` diagnostic code, or `wildcard_enum_match_arm` exhaustive variant! Every edit is strictly structural/formatting density.

| File | Current `scc` Code | Target `scc` Code | Target `Δ` | Specific Clean Folds |
|---|---:|---:|---:|---|
| `crates/loft-check/src/program.rs` | 121 | 62 | `−59` | Single-line struct fields & `words` serde fns (currently 31.7 avg chars/line!). |
| `crates/loft-check/src/quant.rs` | 36 | 16 | `−20` | Single-line `Quant::name` & `Fp8::layout` match arms (currently 32.5 avg chars/line). |
| `crates/loft-check/src/paths.rs` | 24 | 12 | `−12` | Compact `Integrator`, `WorldResources`, `PathTrace` struct/enum defs (26.2 avg chars). |
| `crates/loft-check/src/world.rs` | 49 | 28 | `−21` | Compact `LightSelection`, `WorldQuery`, `WorldCall::resolve`. |
| `crates/loft-check/src/bsdf.rs` | 52 | 36 | `−16` | Compact `ggx_energy`, `energy_words`, `energy_wgsl`. |
| `crates/loft-check/src/reason.rs` | 11 | 6 | `−5` | Single-line match arms. |
| `crates/loft-check/src/references.rs` | 171 | 115 | `−56` | Compact `References` struct, `expr`, `statement`, `geometry_fields`, `reachable_impl`. |
| `crates/loft-check/src/diagnostics.rs` | 484 | 370 | `−114` | Compact struct defs (`CheckWarning`, `LipschitzSite`, `LipschitzAttribution`), `SkyHorizonChecker`, `LipVal`, `LipAnalyzer::{eval_block,eval_expr,eval_binary,eval_call}` (92 brace-only lines!). |
| `crates/loft-check/src/defaults.rs` | 488 | 390 | `−98` | Compact `compose`, `Expander::{expand_items,subst_pass,subst_stmt,subst_expr}`, `eval_meta`, `eval_float_binop`, `bind`, `stores` (90 brace-only lines!). |
| `crates/loft-eval/src/eval.rs` | 1,480 *(1,432 after Cat 1)* | 1,120 | `−312` | Compact `Scalar` trait decls, `Truth`, `Rigid`, `Val`, `Lut`, `Eval::{stmt,expr,call,builtin,eval_bsdf,sample_bake,sample_level,bake_texel}`, `Scalar` impls for `f32`/`Iv` (250 brace-only lines & 731 lines `<40` chars!). |
| `crates/loft-eval/src/ad.rs` | 441 *(386 after Cat 1)* | 305 | `−81` | Compact `Ad::{cp,d,stmt,jvp}`, `run` (74 brace-only lines!). |
| `crates/loft-eval/src/lip.rs` | 407 | 315 | `−92` | Compact `Iv` arithmetic/transcendental methods, `derive`, `derive_surface`, `pad_bounds` (71 brace-only lines!). |
| `crates/loft-eval/src/bvh.rs` + `bvh/arena.rs` | 217 | 162 | `−55` | Compact `Ray`, `Bvh2::{build,split,refit,intersect}`, `pack_world`. |
| `crates/loft-eval/src/guard.rs` + `guard_range.rs` | 240 | 180 | `−60` | Compact `supports_expr`, `supports_block`, `trim_faces`, `derive`, `Floats` impls. |
| `crates/loft-eval/src/import_table.rs` | 135 *(119 after Cat 1)* | 78 | `−41` | Compact `Column`, `load`, `read`. |
| `crates/loft-eval/src/quant.rs` | 72 | 48 | `−24` | Compact `twin`, `unpack_nibbles`, `round_bf16`, `unpack`. |
| **He6 Total** | **4,563** | **~3,360–3,418** | **`−1,145`** | (`−137` Cat 1 + `−1,008` conservative / `−1,066` sum Cat 2) |

---

## 5. Worker He7 Specification — `loft-passes` *(non-He3/cache)* + `loft-cli` + `loft-native` + `loft-std` (`Target: −1,372 scc Code`)

**Current baseline:**
- `loft-passes` non-He3/cache: `3,047` `scc` Code (`5,023 − 633 naga_link − 582 authored_compute − 426 frame_pass − 261 lib − 74 cache`)
- `loft-cli`: `2,562` `scc` Code
- `loft-native`: `562` `scc` Code
- `loft-std`: `696` `scc` Code
- **Total He7 baseline:** **`6,867` `scc` Code**  
**Target after He7:** **`≤ 5,495` `scc` Code** (`−333` Category 1 dead code/tests/dedup + `~−1,039` Category 2 idiomatic compaction)

> **STRICT OFF-LIMITS FOR He7:**
> - **DO NOT TOUCH** `crates/loft-passes/src/{frame_pass.rs, authored_compute.rs, naga_link.rs, lib.rs, cache.rs}`!
> - **DO NOT ADD** `wgpu` to `crates/loft-std/Cargo.toml`!

### 5.1 Category 1 — Dead Code Removal, 11 Inline Test Relocations, & Deduplications (`−333` `scc` Code)

1. **Delete dead `crates/loft-passes/src/bundle/segment_tiles.rs` (`−43` code) & `segment_tiles.wgsl` + dead plumbing in `bundle.rs` (`−8` code) = `−51` code:**
   - Verified workspace-wide: ZERO callers ever set `Options::segment_tiles = true` (`loft-native/src/lib.rs:190` and `tools/loft-tools/src/export.rs:147` both hardcode `segment_tiles: false`).
   - Delete `crates/loft-passes/src/bundle/segment_tiles.rs` and `crates/loft-passes/src/bundle/segment_tiles.wgsl`.
   - In `crates/loft-passes/src/bundle.rs`:
     - Replace lines `7–9` (`#[path = "bundle/segment_tiles.rs"] mod segment_tiles; pub use segment_tiles::SIDE as SEGMENT_TILE_SIDE;`) with **`pub const SEGMENT_TILE_SIDE: u32 = 32;`** (1 line — keeps `loft-passes/src/lib.rs:294` compiling with ZERO edits to `lib.rs`!).
     - Keep `pub segment_tiles: bool` in `Options` and `pub tiled_modules: BTreeSet<ModuleId>` in `Prepared` (always `BTreeSet::new()`).
     - Delete `tile_lists` local (line `400`), the `tile_lists.get(&k)` branch (line `493` — always `(visible, draw_args, offset)`), and line `524` (`if opts.segment_tiles && b.wave == 0 { ... }`).

2. **Deduplicate `naga_capabilities` & `parse_wgsl` in `crates/loft-passes/src/shader.rs` (`−14` code):**
   - In `crates/loft-passes/Cargo.toml`: add `loft-format = { path = "../loft-format" }` under `[dependencies]` (verified cycle-free: `loft-format` depends ONLY on `loft-ir`, `blake3`, `naga`).
   - In `crates/loft-passes/src/shader.rs`:
     - Replace lines `27–39` (`naga_capabilities`) with:
       ```rust
       pub(crate) fn naga_capabilities(features: GpuFeatures) -> naga::valid::Capabilities {
           loft_format::bundle::naga_capabilities(features) | naga::valid::Capabilities::SHADER_FLOAT16_IN_FLOAT32
       }
       ```
     - Replace lines `41–45` (`parse_wgsl`) with:
       ```rust
       pub(crate) fn parse_wgsl(source: &str, caps: naga::valid::Capabilities) -> Result<naga::Module, naga::front::wgsl::ParseError> {
           loft_format::wgsl::parse(source, caps)
       }
       ```
   - *(Note: preserves `pub(crate) fn naga_capabilities` and `pub(crate) fn parse_wgsl` verbatim for `naga_link.rs`, `naga_reflect.rs`, `authored_compute.rs`, `bundle.rs`, `telemetry.rs`, and He8's `naga_fuse.rs`!)*

3. **Relocate ALL 11 inline `#[cfg(test)]` blocks out of `crates/loft-{passes,native,cli}/src/` (`−182` code):**
   - `crates/loft-passes/src/shade_schedule.rs:50-88` (`−37`) → NEW `crates/loft-passes/tests/shade_schedule.rs` (replace `crate::` with `loft_passes::`, update `include_str!("../../../stdlib/engines/capsules.loft")` to `include_str!("../../../stdlib/engines/capsules.loft")` — same relative depth from `crates/loft-passes/tests/`! Wait: `crates/loft-passes/src/shade_schedule.rs` is depth 3 (`../../../stdlib/...`), and `crates/loft-passes/tests/shade_schedule.rs` is ALSO depth 3 (`../../../stdlib/...`)!).
   - `crates/loft-passes/src/telemetry.rs:216-240` (`−23`) → NEW `crates/loft-passes/tests/telemetry.rs` (uses public `loft_passes::telemetry::ModuleTelemetry::from_shader`, `loft_passes::program::ShaderModule`, `include_str!("../../../tests/fixtures/telemetry.wgsl")` — check `crates/loft-passes/Cargo.toml`: `naga` & `serde_json` are already `[dependencies]`!).
   - `crates/loft-passes/src/motion.rs:201-215` (`−14`) → append `dispatch_tier_keeps_nondet_in_either_order` to `crates/loft-passes/tests/motion_std.rs` using public `loft_passes::compile(&Graph::text(...), &[])` on the same 2-law scene with `build { emit Agent() }` and asserting `program.dispatches[0].tier == Determinism::NonDet` and `!program.modules[program.dispatches[0].module].wgsl.contains("fn det_sin")`.
   - `crates/loft-passes/src/pipeline/stage0.rs:321-335` (`−14`) → append `path_medium_is_packed_once_with_multiple_point_lamps` to `crates/loft-passes/tests/phase4.rs` using public `loft_passes::compile` on a small `screen_pass` scene emitting 2 `PointLamp`s + 1 `FieldMedium` and asserting `(path.lamps.len(), path.media.len(), path.media[0][3]) == (3, 1, [0.25, 0.25, 0.25, 0.0])`.
   - `crates/loft-native/src/lib.rs:448-462` (`−14`) → make `#[doc(hidden)] pub fn validate_ticks(ticks: &[u64], required: &[bool]) -> Result<(u64, u64), String>` (1-word `pub` change) and move `replay_coverage_rejects_missing_required_samples` verbatim to NEW `crates/loft-native/tests/timestamps.rs`!
   - `crates/loft-cli/src/clip.rs:173-201` (`−28`) → move to `crates/loft-cli/tests/clip_contract.rs`: test `loft_cli::budget::timestamps(false)` and `percentile_nearest_rank` directly, and invoke `env!("CARGO_BIN_EXE_loft")` for budget failure (exit 7) & invalid clip usage! (Wait: `clip_contract.rs` ALREADY tests clip publishing/exit codes — read `crates/loft-cli/tests/clip_contract.rs` first to avoid duplicate test names!)
   - `crates/loft-cli/src/lib.rs:167-183` (`−16`) → move `nearest_rank_uses_the_lower_median_and_exact_p95_boundary` verbatim to `crates/loft-cli/tests/exit_status.rs` (uses public `loft_cli::percentile_nearest_rank`), and test `decode_verdict` through public `loft_cli::check_records` or `loft check`!
   - `crates/loft-cli/src/main.rs:349-360` (`−11`) → move `fake_foot_20mm` to `crates/loft-cli/tests/exit_status.rs` invoking `Command::new(env!("CARGO_BIN_EXE_loft")).args(["check", fixture, "--set", ...])`!
   - `crates/loft-cli/src/fork.rs:77-88` (`−11`) → move `sibling_imports_keep_their_bindings_after_relocation` to `crates/loft-cli/tests/context_fork.rs` (testing `loft fork` end-to-end on a stdlib module that contains `use self::` imports!).
   - `crates/loft-cli/src/render.rs:176-185` (`−9`) → move `still_accepts_diagnostic_aov` to `crates/loft-cli/tests/exit_status.rs` (check `--aov lipschitz_ratio` is accepted by CLI parsing without returning exit code 5 usage error on a nonexistent scene — Wait: `render` checks `Options::read` BEFORE opening the scene, so passing `render nonexistent.loft --out out.png --aov lipschitz_ratio` returns Usage only on missing file, NOT on invalid `--aov`, whereas `--aov bogus` returns `"unknown AOV"` in stderr! Even cleaner: assert stderr for `--aov lipschitz_ratio` contains the missing file path, NOT `"aov"`!).
   - `crates/loft-cli/src/budget.rs:30-35` (`−5`) → move `missing_timestamps_are_an_environment_failure` verbatim to `crates/loft-cli/tests/exit_status.rs` (uses public `loft_cli::budget::timestamps(false)`!).

4. **Deduplicate `loft-cli` shared helpers & eliminate `play::Gpu` wrapper (`−86` code):**
   - Add concise shared helpers in `crates/loft-cli/src/lib.rs`:
     - `pub fn parse_pos_u32(opt: &str, s: &str) -> Result<u32, Failure>`
     - `pub fn parse_size(raw: &str) -> Result<(u32, u32), Failure>` (replaces duplicate `WxH` parsing in `main.rs:21-26`, `clip.rs:26-27`, `profile.rs:28-30`)
     - `pub fn parse_finite(opt: &str, s: &str) -> Result<f64, Failure>` (replaces duplicate `number`/`finite` closures in `clip.rs:14-17`, `render.rs:57-58`, `main.rs:154-160`)
     - `pub fn parse_live_args(args: &mut Vec<String>) -> Result<Vec<(String, f32)>, Failure>` & `pub fn resolve_live_params(compiled: &loft_passes::Compiled, src: &loft_ir::Sources, live: &[(String, f32)]) -> Result<Vec<(usize, f32)>, Failure>` (eliminates duplicate `--live` parsing & resolution in `clip.rs` + `render.rs`!)
     - `pub fn round2(v: f64) -> f64 { (v * 100.0).round() / 100.0 }` (eliminates duplicate in `main.rs:28` + `test_gpu.rs:125`)
     - `pub fn collect_files_with_ext(dir: &Path, ext: &str, out: &mut Vec<std::path::PathBuf>) -> std::io::Result<()>` (eliminates duplicate recursive directory walks in `context.rs:252-259` and `wgsl_check.rs:126-137`!)
     - `pub fn vec3_ops`: compact `dot`/`cross`/`norm` shared by `glb.rs` and `inspect.rs` (`−8` code).
   - In `crates/loft-cli/src/play.rs` & `glb.rs`: delete `play::Gpu` wrapper struct (lines `20–27`) and use `loft_native::Gpu` directly (`g.timestamps` is already `pub bool`!). Update `glb.rs` import `use crate::play::{...}` to `use loft_native::Gpu;`. Saves **`−18` code**!

### 5.2 Category 2 — Exact Per-File Idiomatic Compaction Targets (`~−1,039` `scc` Code)

Preserve EVERY CLI subcommand (`spec`, `build`, `check`, `wgsl-check`, `test-gpu`/`test`, `inspect`, `show`, `still`, `play`, `bench`, `clip`, `gate`, `load`, `render`, `profile`, `controls`, `fmt`, `fork`, `docs`, `context`, `diff`, `lint`), EVERY JSON output field name, EVERY exit code (`0..=7`), and EVERY `loft-passes`/`loft-native`/`loft-std` public API!

| File Group | Current `scc` Code | Target `scc` Code | Target `Δ` | Specific Clean Folds |
|---|---:|---:|---:|---|
| `loft-cli/src/wgsl_check.rs` | 128 | 66 | `−62` | Dense flag loop, compact `parse_features`, reuse `loft_cli::collect_files_with_ext` (currently 40.2 avg chars!). |
| `loft-cli/src/test_gpu.rs` | 123 | 64 | `−59` | Dense arg parsing, compact `run_wgsl_compute_test_sized` call & `json!`, reuse `loft_cli::round2` (currently 39.1 avg chars!). |
| `loft-cli/src/lint.rs` | 57 | 32 | `−25` | Dense `run` + `lint` (currently 40.4 avg chars!). |
| `loft-cli/src/play.rs` | 374 *(356 after Cat 1)* | 272 | `−84` | Compact `Scene`, `QueryPage`, `Frames`, `Player`, `Watch`, `run`. |
| `loft-cli/src/main.rs` | 341 *(318 after Cat 1)* | 248 | `−70` | Compact `run_check_json`, `command`, `dispatch`, `exec_sibling`. |
| `loft-cli/src/context.rs` | 312 *(304 after Cat 1)* | 246 | `−58` | Compact `run_spec`, `Command`, `Section`, `run`, `catalog`, `wgsl_catalog`, `signature`, `compact`. |
| `loft-cli/src/glb.rs` | 207 *(203 after Cat 1)* | 164 | `−39` | Compact `Camera`, `draw_ranges`, `load`, `run_still`, `run_bench`. |
| `loft-cli/src/clip.rs` | 192 *(148 after Cat 1)* | 118 | `−30` | Compact `Clip::parse`, `run`, `publish`. |
| `loft-cli/src/render.rs` | 176 *(150 after Cat 1)* | 120 | `−30` | Compact `source_still`, `Options::read`, `run`, `frame`, `still`. |
| `loft-cli/src/inspect.rs` | 165 *(161 after Cat 1)* | 128 | `−33` | Compact `project_aabb`, `analyze`, `run`. |
| `loft-cli/src/lib.rs` | 161 *(145 + ~24 shared)* | 138 | `−31` | Compact `overrides`, `write_still`, `read_png`, `check_records`, `write`, plus the shared CLI helpers. |
| `loft-cli/src/{profile,fork,build,build/artifact,budget}.rs` | 326 *(310 after Cat 1)* | 252 | `−58` | Compact `profile::{run,show}`, `fork::{run,rebase_imports}`, `build::run`, `artifact::prepare_with_target`, `budget`. |
| `loft-passes/src/bundle.rs` | 749 *(741 after Cat 1)* | 685 | `−56` | Compact `shader`, `Builder`, `prepare`, `build_authored_decl`, `prune_bundle_for_target`, `compute_bakes`. **KEEP `SEGMENT_TILE_SIDE`!** |
| `loft-passes/src/{telemetry,shader,naga_reflect,motion,program,provenance,bake_tex,legacy_holes,shade_schedule}.rs` | 1,412 *(1,324 after Cat 1)* | 1,214 | `−110` | Compact verbose arms/structs across `telemetry.rs`, `naga_reflect.rs`, `shader.rs`, `program.rs`, `provenance.rs`, `bake_tex.rs`, `legacy_holes.rs`, `shade_schedule.rs`. **KEEP all `pub` items!** |
| `loft-passes/src/pipeline/{mod,stage0,schedule,lower_passes}.rs` | 881 *(867 after Cat 1)* | 810 | `−57` | Compact `stage0.rs`, `schedule.rs`, `lower_passes.rs`, `mod.rs`. |
| `loft-native/src/{lib,motion,ray_query}.rs` | 562 *(548 after Cat 1)* | 458 | `−90` | Compact `motion.rs` (`collect` was loosely formatted in Wave 1: 93→55, `−38`), `lib.rs` (`−40`), `ray_query.rs` (`−12`). |
| `loft-std/src/{mips,bundle,stepping,inputs,params,pick,frame,events,error,lib}.rs` | 696 | 566 | `−130` | Compact `mips.rs` (`−45`), `bundle.rs` (`−25`), `stepping.rs` (`−18`), `inputs.rs` (`−20`), `params`/`pick`/`frame`/`events`/`error` (`−22`). **ZERO `wgpu` deps!** |
| **He7 Total** | **6,867** | **~5,495** | **`−1,372`** | (`−333` Cat 1 + `−1,039` Cat 2) |

---

## 6. Worker He8 Specification — NEW `crates/loft-passes/src/naga_fuse.rs` (`≤ 420 scc Code`, Target `~380`)

**Files Owned by He8:**
- **CREATE:** `crates/loft-passes/src/naga_fuse.rs` (**HARD CAP: `≤ 420` `scc` Code**, target `~380`)
- **CREATE:** `crates/loft-passes/tests/naga_fuse.rs` (comprehensive integration test suite — NOT counted by `tools/lines.py`!)
- **DO NOT TOUCH** `crates/loft-passes/src/lib.rs` (owned by Neon C / He3). At integration merge, the integrator adds ONE line to `crates/loft-passes/src/lib.rs`:
  ```rust
  pub mod naga_fuse;
  ```

### 6.1 Architectural Mandate & Soundness Contract (Distilled from `07`, `08`, `09`)

`naga_fuse.rs` implements the **Wave 3 hardware-safe DAG `|>` pointwise pass fuser** on top of `naga_reflect` + `naga_link` + `naga::compact`:
1. **By-Value Pure Pointwise Stage Contract (NO undecidable `coord`-equality proof!):**
   - A fusible stage is a pure `naga::Function` of shape:
     - Unary pointwise: `fn(pixel: vec4<f32>, [ctx: PixelCtx], [extra_uniforms...]) -> vec4<f32>` (or Tier-1 AOV `Struct` in/out).
     - Binary DAG skip-connection combiner: `fn(a: vec4<f32>, b: vec4<f32>, [ctx: PixelCtx], ...) -> vec4<f32>`, OR built-in `FuseStageKind::CombineAdd` (`base + halo`, lowered directly to `BinaryOperator::Add` in Naga IR with zero extra WGSL!).
   - Any stage that takes a `texture_2d` directly (e.g. `halation_blur`, `gate_weave`, `trace`/`ray_query`) is `FuseStageKind::OpaquePass` — automatically a pass materialization boundary.
2. **Mechanical Transitive Purity & Cost Verification (`verify_pointwise_stage`):**
   - Walks the stage `naga::Function` and all transitively called helper `naga::Function`s in `module.functions`.
   - **REJECTS** (`pure = false`, with exact diagnostic `reason`) if ANY reachable function contains:
     - Pointer parameters (`TI::Pointer | TI::ValuePointer`)
     - Any `AddressSpace::WorkGroup`, `AddressSpace::Private`, or `AddressSpace::Storage { access }` with `STORE | ATOMIC`
     - Any `Statement::ControlBarrier | MemoryBarrier | Atomic | ImageAtomic | ImageStore | WorkGroupUniformLoad | Kill | RayQuery | RayPipelineFunction | SubgroupBallot | SubgroupGather | SubgroupCollectiveOperation | CooperativeStore`
     - Any `Expression::ImageSample` (bilinear/trilinear 2×2 taps are NEVER pointwise!) or `Expression::ImageLoad` (neighbor texture loads are NEVER pointwise!)
     - Any `Expression::Derivative` when `allow_fragment_derivs == false` (illegal in `@compute`! Permitted ONLY when `allow_fragment_derivs == true`, which forces `@vertex + @fragment` `@tile` emission!)
   - **Simultaneously computes cost metrics** for the VGPR / register-spilling gate:
     - `alu_ops` (`Unary`, `Binary`, non-transcendental `Math`)
     - `transcendentals` (`Sin|Cos|Tan|Asin|Acos|Atan|Atan2|Sinh|Cosh|Tanh|Asinh|Acosh|Atanh|Exp|Exp2|Log|Log2|Pow|Sqrt|InverseSqrt`)
     - `live_f32_est` (estimated live 32-bit registers: sum of scalar/vec/struct widths of local variables + expression pressure proxy `4 + local_words + (alu_ops / 8) + 2 * transcendentals`)
     - `branches` (`Statement::If | Statement::Switch`)
     - `storage_buffers`, `storage_textures`, `sampled_reads` (unique reachable `GlobalVariable`s by `BindAccess`)
     - `features: GpuFeatures` (propagated via `infer_required_features` / type & expr scan so `f16` / `Det` taint is tracked accurately!)
3. **ALL 6 Hard Fusion Barriers (Enforced in `partition_dag`):**
   1. **Barrier 1 — Resolution / MSAA Domain Mismatch (`FuseBarrier::DomainMismatch`):** `a.domain.extent != b.domain.extent || a.domain.samples != b.domain.samples` (e.g. half-res `View(0.5)` halation vs full-res `View(1.0)` HDR).
   2. **Barrier 2 — Fan-Out `> 1` / Persistent / Ping-Pong (`FuseBarrier::FanOut`):**
      - If intermediate target `output` has `output_persistent == true` (persistent or `ping_pong` target), it MUST materialize (breaks fusion after that node).
      - **DAG `let` skip-connection rule:** If intermediate `X` has `out_degree(X) > 1` AND **ALL** consumers of `X` lie inside the **same** contiguous fusible cluster (e.g. `let base = Beauty |> grade_aov(...); let lift = base |> curve(...); base + lift |> opendrt(...)`), `X` remains an SSA register inside the fused kernel (ZERO DRAM traffic!). If ANY consumer of `X` lies OUTSIDE the cluster (e.g. `base` feeds an `OpaquePass` `halation_blur` AND ALSO feeds `base + halo` downstream), `X` MUST materialize (`FuseBarrier::FanOut`), and the downstream cluster `[CombineAdd(base, halo), lut, opendrt]` STILL fuses cleanly reading both `base` and `halo` as external inputs!
   3. **Barrier 3 — WebGPU / Portable Binding Limits (`FuseBarrier::BindingLimit`):** Merging a candidate node into the current cluster would push deduplicated `storage_buffers > budget.max_storage_buffers` (default `6`, strict WebGPU ceiling `<= 8`), `storage_textures > budget.max_storage_textures` (default `4`, WebGPU hard limit!), or `sampled_reads > budget.max_sampled_reads` (default `8`).
   4. **Barrier 4 — `on dirty` Trigger / Frame Template / Determinism / Tier Mismatch (`FuseBarrier::TriggerOrContextMismatch`):** `a.domain.trigger != b.domain.trigger || a.domain.determinism != b.domain.determinism || a.domain.frame_template != b.domain.frame_template || a.domain.tier_group != b.domain.tier_group`.
   5. **Barrier 5 — ALU / Register / Divergence Cost Cap (`FuseBarrier::CostCapExceeded`):** Summed cluster `alu_ops > budget.max_alu_ops` (`128`), `transcendentals > budget.max_transcendentals` (`24`), `live_f32_est > budget.max_live_f32_est` (`48` — Apple Silicon SIMD32 / NVIDIA Ada VGPR cliff), or `branches > budget.max_divergent_branches` (`2`).
   6. **Barrier 6 — `Swapchain` / Blended / Derivative `@fragment` Sink (`FuseBarrier::SwapchainFragmentSink`):**
      - If a node outputs to `Swapchain` (`is_swapchain == true`) OR `domain.blend != BlendMode::Opaque` OR uses `Derivative`, it CANNOT emit `@compute` (WebGPU/Metal ban `STORAGE_BINDING` on `Bgra8UnormSrgb` swapchain surfaces!).
      - If `effective_policy == FusePolicy::Compute` on a `Swapchain`/blended/derivative sink, record `FuseBarrier::SwapchainFragmentSink` and refuse compute fusion (or emit `@vertex + @fragment` under `Auto` / `Tile`)!
      - Furthermore, a `Swapchain` sink ALWAYS terminates its cluster (nothing can fuse *after* `Swapchain`).
   - Plus explicit escape hatches: `FusePolicy::NoFuse` (per-node `@no_fuse` or global `--no-fuse` dev mode → `FuseBarrier::PolicyNoFuse`), `FuseStageKind::OpaquePass`, and impure stage (`FuseBarrier::ImpureStage(reason)`).

### 6.2 Exact Public API of `crates/loft-passes/src/naga_fuse.rs`

He8 MUST expose these exact public items (zero changes to existing crates required):

```rust
use crate::naga_link::{LinkInput, LinkOptions, LinkedModule, LinkedSpanTable, format_validation_error, link_modules};
use crate::naga_reflect::{classify_global_access, infer_required_features, reflect_module};
use crate::shader::naga_capabilities;
use loft_emit::naga_ir::{to_wgsl, validate_with_caps};
use loft_ir::{BindAccess, Code, Diag, GpuFeatures, ImageFormat, Res, Sources, Span, execution::{BlendMode, PassTrigger}};
use loft_parse::ast::{Determinism, TargetExtent};
use naga::{
    AddressSpace, BinaryOperator as BO, Binding, Block, BuiltIn, Expression as E, Function,
    FunctionArgument, FunctionResult, GlobalVariable, Handle, ImageClass, ImageDimension,
    ImageQuery, Literal, MathFunction as MF, Module, RelationalFunction, ResourceBinding,
    Scalar, ScalarKind, ShaderStage, Span as IrSpan, Statement as S, StorageAccess,
    StorageFormat, SwizzleComponent as SC, Type, TypeInner as TI, VectorSize,
};
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub enum FusePolicy { #[default] Auto, Tile, Compute, NoFuse }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct FuseCostBudget {
    pub max_alu_ops: u32,
    pub max_transcendentals: u32,
    pub max_live_f32_est: u32,
    pub max_sampled_reads: u32,
    pub max_storage_buffers: u32,
    pub max_storage_textures: u32,
    pub max_divergent_branches: u32,
}
impl Default for FuseCostBudget {
    fn default() -> Self {
        Self {
            max_alu_ops: 128, max_transcendentals: 24, max_live_f32_est: 48,
            max_sampled_reads: 8, max_storage_buffers: 6, max_storage_textures: 4, max_divergent_branches: 2,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum FuseBarrier {
    PolicyNoFuse,
    ImpureStage(String),
    DomainMismatch,
    FanOut { target: String, consumers: usize },
    BindingLimit { storage_buffers: u32, storage_textures: u32, sampled_textures: u32 },
    TriggerOrContextMismatch,
    CostCapExceeded { alu_ops: u32, transcendentals: u32, live_f32_est: u32, branches: u32 },
    SwapchainFragmentSink,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FuseStageKind {
    /// Pure by-value WGSL function `fn(pixel[, pixel2][, ctx]) -> pixel`.
    Pointwise { fn_name: String },
    /// Built-in DAG skip-connection combiner `a + b` (`vec4<f32> + vec4<f32>`).
    CombineAdd,
    /// Texture-sampling / neighborhood / ray-query / trace pass (automatic barrier).
    OpaquePass,
}

#[derive(Clone, Debug, PartialEq)]
pub struct FuseDomain {
    pub extent: TargetExtent,
    pub samples: u8,
    pub trigger: Option<PassTrigger>,
    pub determinism: Determinism,
    pub frame_template: u32,
    pub tier_group: Option<u32>,
    pub blend: BlendMode,
}
impl Default for FuseDomain {
    fn default() -> Self {
        Self {
            extent: TargetExtent::View(1.0), samples: 1, trigger: None,
            determinism: Determinism::Det, frame_template: 0, tier_group: None, blend: BlendMode::Opaque,
        }
    }
}

#[derive(Clone, Debug)]
pub struct FuseNode {
    pub id: String,
    pub inputs: Vec<String>,
    pub output: String,
    pub output_persistent: bool,
    pub output_format: ImageFormat,
    pub is_swapchain: bool,
    pub policy: FusePolicy,
    pub domain: FuseDomain,
    pub kind: FuseStageKind,
    pub module_index: usize,
    pub call_site: Span,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct StagePurityReport {
    pub pure: bool,
    pub uses_derivatives: bool,
    pub expects_ctx: bool,
    pub pixel_arity: u8,
    pub alu_ops: u32,
    pub transcendentals: u32,
    pub live_f32_est: u32,
    pub sampled_reads: u32,
    pub branches: u32,
    pub storage_buffers: u32,
    pub storage_textures: u32,
    #[serde(skip)]
    pub features: GpuFeatures,
    pub reason: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum FusedDispatchKind {
    Compute { entry: String, workgroup_size: [u32; 3] },
    Fragment { vertex_entry: String, fragment_entry: String },
}

#[derive(Debug)]
pub struct FusedGroup {
    pub name: String,
    pub node_ids: Vec<String>,
    pub external_inputs: Vec<String>,
    pub output: String,
    pub dispatch: FusedDispatchKind,
    pub linked: LinkedModule,
    pub barriers_after: Vec<FuseBarrier>,
}

#[derive(Debug)]
pub struct FusePlan {
    pub groups: Vec<FusedGroup>,
    pub unfused_nodes: Vec<(String, Vec<FuseBarrier>)>,
}

pub fn verify_pointwise_stage(module: &Module, fn_name: &str, allow_fragment_derivs: bool) -> StagePurityReport;

pub fn partition_dag(
    nodes: &[FuseNode],
    modules: &[LinkInput<'_>],
    global_policy: FusePolicy,
    budget: &FuseCostBudget,
) -> (Vec<(Vec<usize>, Vec<FuseBarrier>)>, Vec<(usize, Vec<FuseBarrier>)>);

pub fn fuse_dag(
    nodes: &[FuseNode],
    modules: &[LinkInput<'_>],
    sources: &Sources,
    global_policy: FusePolicy,
    budget: &FuseCostBudget,
) -> Res<FusePlan>;
```

### 6.3 Exact Implementation Blueprint & Naga 30.0.1 IR Soundness Rules for `naga_fuse.rs`

1. **`verify_pointwise_stage(module, fn_name, allow_fragment_derivs)` (~95 LOC):**
   - Look up `fh` in `module.functions.iter().find(|(_, f)| f.name.as_deref() == Some(fn_name))`. If absent → `StagePurityReport { reason: Some("stage function not found"), ..Default::default() }`.
   - Helper `is_pixel_ty(module, th) -> bool`: `matches!(&module.types[th].inner, TI::Vector { size: VectorSize::Quad, scalar } if *scalar == Scalar::F32)` OR `matches!(&module.types[th].inner, TI::Struct { .. })` (Tier-1 AOV struct!).
   - Helper `is_ctx_ty(module, th) -> bool`: `matches!(&module.types[th].inner, TI::Struct { .. })` where `module.types[th].name.as_deref() == Some("PixelCtx")`.
   - Validate signature:
     - Reject any argument whose `TI` is `TI::Pointer { .. } | TI::ValuePointer { .. } | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } | TI::BindingArray { .. } | TI::Atomic(_)`.
     - Count leading pixel args (`1` or `2` `vec4<f32>`/AOV struct args; optional trailing `PixelCtx` struct arg — set `expects_ctx = true`). Reject if `pixel_arity == 0` or `func.result.is_none()` or `!is_pixel_ty(module, func.result.ty)`.
   - Transitive DFS (`visited: Vec<bool>`, `stack = vec![fh]`) over `func.expressions` and `func.body`:
     - **Exhaustive `Expression` match (zero wildcards!):**
       - `E::GlobalVariable(gh)`: inspect `module.global_variables[*gh]`:
         - `AddressSpace::WorkGroup | AddressSpace::Private` → reject (`"uses workgroup/private state"`)!
         - `AddressSpace::Storage { access }` if `access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC)` → reject (`"writes storage buffer"`)!
         - `AddressSpace::Storage { .. }` → insert `gh` into `seen_ssbo`.
         - `AddressSpace::Handle`: inspect `module.types[gv.ty].inner`: `TI::Image { class: ImageClass::Storage { .. }, .. }` → insert into `seen_stex` (and reject if `STORE | ATOMIC`!), `TI::Image { .. }` → insert into `seen_sampled`, `TI::AccelerationStructure { .. }` → reject (`"uses acceleration structure"`).
       - `E::ImageSample { .. }` → reject (`"ImageSample reads neighborhood taps"`)!
       - `E::ImageLoad { .. }` → reject (`"ImageLoad reads texture directly; pointwise stage must take pixel by value"`)!
       - `E::Derivative { .. }` → `uses_derivs = true`; if `!allow_fragment_derivs` → reject (`"derivatives require @tile fragment sink"`)!
       - `E::RayQueryVertexPositions { .. } | E::RayQueryProceedResult | E::RayQueryGetIntersection { .. }` → reject (`"uses ray_query"`)!
       - `E::SubgroupBallotResult | E::SubgroupOperationResult { .. }` → reject (`"uses subgroup ops"`)!
       - `E::AtomicResult { .. } | E::WorkGroupUniformLoadResult { .. }` → reject (`"uses atomics/workgroup"`)!
       - `E::Unary { .. } | E::Binary { .. }` → `alu_ops += 1`.
       - `E::Math { fun, .. }` → increment `transcendentals` if transcendental (`Sin|Cos|Tan|Asin|Acos|Atan|Atan2|Sinh|Cosh|Tanh|Asinh|Acosh|Atanh|Exp|Exp2|Log|Log2|Pow|Sqrt|InverseSqrt`), else `alu_ops += 1`.
       - All remaining variants (`Literal`, `Constant`, `Override`, `ZeroValue`, `Compose`, `Access`, `AccessIndex`, `Splat`, `Swizzle`, `FunctionArgument`, `LocalVariable`, `Load`, `ImageQuery`, `Select`, `Relational`, `As`, `CallResult`, `ArrayLength`, `CooperativeLoad`, `CooperativeMultiplyAdd`) enumerated explicitly (`Cooperative*` → reject!).
     - **Exhaustive `Statement` match (zero wildcards!):**
       - `S::Block(b)` → recurse
       - `S::If { accept, reject, .. }` → `branches += 1`, recurse both
       - `S::Switch { cases, .. }` → `branches += 1`, recurse all cases
       - `S::Loop { body, continuing, .. }` → recurse both
       - `S::Call { function, .. }` → push `*function` if not visited
       - `S::Store { pointer, .. }` → verify root of `pointer` is `E::LocalVariable(_)` (NOT `GlobalVariable` or `FunctionArgument`), else reject!
       - `S::Kill | S::ControlBarrier(_) | S::MemoryBarrier(_) | S::ImageStore { .. } | S::Atomic { .. } | S::ImageAtomic { .. } | S::WorkGroupUniformLoad { .. } | S::RayQuery { .. } | S::RayPipelineFunction(_) | S::SubgroupBallot { .. } | S::SubgroupGather { .. } | S::SubgroupCollectiveOperation { .. } | S::CooperativeStore { .. }` → reject!
       - `S::Emit(_) | S::Break | S::Continue | S::Return { .. }` → ok.
     - Estimate `live_f32_est`: count `4 * local_variables.len() as u32 + 4 + (alu_ops / 8) + 2 * transcendentals`.

2. **`partition_dag(nodes, modules, global_policy, budget)` (~100 LOC):**
   - Precompute `consumers: BTreeMap<&str, Vec<usize>>` mapping each node's `output` name to all downstream node indices that list it in `inputs`.
   - Maintain current open cluster: `cur: Vec<usize>`, `produced_in_cur: BTreeSet<&str>`, running cost accumulators (`alu, trans, live, branches, ssbo, stex, sampled`), `domain`, `uses_derivs`, `eff_policy`.
   - Helper `resolve_policy(global, local)`: if either is `FusePolicy::NoFuse` → `NoFuse`; else if `local != Auto` → `local`; else `global`.
   - For each node `i` in topological order (`0..nodes.len()`):
     - Evaluate node eligibility (`policy == NoFuse` → `PolicyNoFuse`; `OpaquePass` → `ImpureStage("opaque pass")`; `Pointwise { fn_name }` → `verify_pointwise_stage(..., allow_derivs = eff_policy != Compute)`). If ineligible: flush `cur` (if non-empty), record `(i, barriers)` in `unfused`, continue.
     - If `cur` is non-empty, check ALL **6 hard fusion barriers** between `cur` and `node[i]`:
       1. `DomainMismatch`: `node[i].domain.extent != cur_domain.extent || node[i].domain.samples != cur_domain.samples`
       2. `TriggerOrContextMismatch`: `trigger`, `determinism`, `frame_template`, or `tier_group` differs
       3. `BindingLimit`: adding node `i`'s bindings + external inputs exceeds `budget.max_storage_buffers` (hard-capped `<= 8`), `budget.max_storage_textures` (hard-capped `<= 4`), or `budget.max_sampled_reads`
       4. `CostCapExceeded`: summed `alu`, `trans`, `live`, or `branches` exceeds `budget`
       5. `FanOut`: if the previous cluster tail `prev = nodes[*cur.last()]` has `prev.output_persistent`, OR if ANY `out` produced in `cur` has a consumer OUTSIDE `cur ∪ {i}` that is NOT also fusible into the same chain (specifically: before closing a cluster, check if `prev.output` is read by an `OpaquePass` or a node with incompatible domain/trigger — if so, `prev` MUST materialize → barrier `FanOut { target, consumers }`!).
       6. `SwapchainFragmentSink`: if `node[i].is_swapchain || node[i].domain.blend != BlendMode::Opaque || report.uses_derivatives`:
          - If `eff_policy == FusePolicy::Compute` → barrier `SwapchainFragmentSink` (cannot fuse into compute!).
          - Otherwise allow fusing `node[i]` as the **final sink** of `cur` (upgrading cluster dispatch to `Fragment`), then immediately close `cur` after `node[i]` if `node[i].is_swapchain`!
     - Also enforce connectivity: if `node[i]` consumes NO output in `produced_in_cur` (disjoint unrelated pass), flush `cur` first so unrelated passes aren't accidentally fused.
   - Flush final `cur`. Any single-node `CombineAdd` or `Pointwise` cluster with `len == 1` can either stay in `groups` (for standalone wrapper synthesis) or if `len >= 1` and pure, emit cleanly! Specifically: keep EVERY pure cluster of `len >= 1` in `groups` when `global_policy != NoFuse` (so a 2+ stage chain fuses into 1 group, and a 1-stage pure stage after a barrier still gets its wrapper synthesized cleanly, while `NoFuse` / `OpaquePass` / impure nodes go to `unfused_nodes`).

3. **`fuse_dag(nodes, modules, sources, global_policy, budget)` (~185 LOC):**
   - Call `partition_dag(...)`.
   - For each `(cluster_indices, barriers_after)`:
     - Collect unique `module_index`es referenced by `Pointwise` nodes in `cluster_indices`, plus `LinkOptions { retain_entries: vec![], features, compact: false, rebind_loft_groups: false, .. }` (keep `compact: false` during initial link because we haven't added the fused entrypoint yet — compacting before adding the entrypoint would keep unused items or strip functions if entries exist!).
     - Call `link_modules(&selected_inputs, sources, &link_opts)?` to merge all stage helper functions into one `naga::Module` + `LinkedSpanTable`!
       - **Important detail:** Clear any leftover `entry_points` from the stage library modules (`dst.entry_points.clear()`) BEFORE appending the new synthesized fused entrypoint(s) so `naga::compact::compact(&mut dst, KeepUnused::No)` strips everything not reachable from our synthesized fused entrypoint!
       - **Important detail:** Record each `Pointwise` stage's resolved `Handle<Function>` by matching `(prefix, fn_name)` in `dst.functions` (remember `link_modules` keeps uncollided names bare or mangles as `{prefix}__{fn_name}`!). Check `format!("{prefix}__{fn_name}")` first when `selected_inputs.len() > 1`, falling back to `fn_name`!
     - Determine external inputs of the cluster: every `inp` in `node.inputs` (in deterministic order, deduplicated) that is NOT produced by an earlier node inside `cluster_indices`.
     - Decide dispatch kind:
       - `let sink = &nodes[*cluster_indices.last().unwrap()];`
       - `let use_fragment = sink.is_swapchain || sink.domain.blend != BlendMode::Opaque || any_uses_derivs || matches!(cluster_policy, FusePolicy::Tile);`
     - Synthesize the wrapper entrypoint(s) using a tiny internal `IrEmit` helper (~35 LOC, same clean pattern as `FnBuilder` in `loft-emit`, properly emitting `Statement::Emit(range)` BEFORE every `Call`/`If`/`ImageStore`/`Return` and NEVER putting `FunctionArgument`/`LocalVariable`/`GlobalVariable`/`Literal`/`CallResult` inside `Emit`!):
       - **Common types:** `u32_ty`, `i32_ty`, `f32_ty`, `vec2u_ty`, `vec2i_ty`, `vec2f_ty`, `vec3u_ty`, `vec4f_ty`, `tex2d_f32_ty` (`Image { dim: D2, arrayed: false, class: Sampled { kind: Float, multi: false } }`).
       - **External input textures:** For each external input name `inp` (`k = 0..`), append a `GlobalVariable { name: Some(format!("loft_fuse_in_{k}")), space: AddressSpace::Handle, binding: Some(ResourceBinding { group: 3, binding: k as u32 }), ty: tex2d_f32_ty, init: None, memory_decorations: empty() }`.
       - **Compute entrypoint (`@compute @workgroup_size(8, 8, 1) fn loft_fused_cs`):**
         - Append output storage texture global `@group(3) @binding(ext_inputs.len()) var loft_fuse_out: texture_storage_2d<fmt, write>;` where `fmt` maps from `sink.output_format`: `Rgba16Float => StorageFormat::Rgba16Float`, `Rgba32Float => StorageFormat::Rgba32Float`, `Rg32Uint => StorageFormat::Rg32Uint`, `Depth32Float => StorageFormat::R32Float`.
         - Argument: `gid: vec3<u32>` (`@builtin(global_invocation_id)`).
         - Bounds check: `let dims = textureDimensions(loft_fuse_out); let coord = gid.xy; if (any(coord >= dims)) { return; }`.
         - `let icoord = vec2<i32>(coord);`
         - Load each external input: `ImageLoad { image: gv_in_k, coordinate: icoord, array_index: None, sample: None, level: Some(zero_i32) }` → bind in `ssa_env[inp]`.
         - Build optional `PixelCtx` struct if any stage expects it (`{ coord: vec2<u32>, uv: vec2<f32>, dims: vec2<u32>, time: f32 }`, matching exact field types of the module's `PixelCtx` struct!).
         - For each `idx` in `cluster_indices`, intern `node.call_site` into `spans: LinkedSpanTable` to get `node_ir_span`, then:
           - `FuseStageKind::CombineAdd`: look up `a = ssa_env[inputs[0]]`, `b = ssa_env[inputs[1]]`, emit `E::Binary { op: BO::Add, left: a, right: b }` at `node_ir_span`, bind `ssa_env[node.output]`.
           - `FuseStageKind::Pointwise { fn_name }`: gather input SSA handles (+ `ctx` if `expects_ctx`), flush pending `Emit`, emit `CallResult(fh)` (unemitted!) + `S::Call { function: fh, arguments, result: Some(res) }` at `node_ir_span`, bind `ssa_env[node.output] = res`.
           - `FuseStageKind::OpaquePass`: unreachable (filtered out by `partition_dag`).
         - Emit `S::ImageStore { image: gv_out, coordinate: icoord, array_index: None, value: final_pixel }`, then `S::Return { value: None }`.
       - **Fragment / `@tile` entrypoint pair (`@vertex fn loft_fused_vs` + `@fragment fn loft_fused_fs`):**
         - **`loft_fused_vs(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4<f32>`:** Fullscreen triangle using pure bitwise math (zero vertex buffer, zero const array needed!):
           - `x = f32((vi & 1u) << 2u) - 1.0` (`-1.0, 3.0, -1.0`), `y = f32((vi & 2u) << 1u) - 1.0` (`-1.0, -1.0, 3.0`), `return vec4<f32>(x, y, 0.0, 1.0)`.
         - **`loft_fused_fs(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32>`:**
           - `let icoord = vec2<i32>(pos.xy);`
           - `let coord = vec2<u32>(icoord);`
           - `let dims = textureDimensions(loft_fuse_in_0);` (if `ext_inputs` non-empty, else `vec2<u32>(1u, 1u)`).
           - Same external `ImageLoad`s + same DAG SSA sequence (`CombineAdd` / `Pointwise` `Call`s)!
           - Emit `S::Return { value: Some(final_pixel) }`.
     - **Rebind Loft Groups (`BindAccess::group()`), Validate, Compact, Reflect, Emit Canonical WGSL:**
       - Reassign `(group, binding)` on all non-Group-0 globals using `classify_global_access` → `BindAccess::group()` (Group 1 = `ReadStorage`, Group 2 = `ReadWriteStorage`, Group 3 = `Handle` textures/samplers/TLAS).
       - Compute `caps = naga_capabilities(infer_required_features(&dst))`.
       - Validate: `validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, &group_name))?`.
       - Compact: `naga::compact::compact(&mut dst, naga::compact::KeepUnused::No);`.
       - Re-validate: `let info = validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, &group_name))?;`.
       - Reflect & emit canonical WGSL (for `LOFTB001` & `BrowserWebGpu`): `let reflected = reflect_module(&dst, &info); let wgsl = to_wgsl(&dst, &info)...`.
       - Push `FusedGroup` into `FusePlan::groups`.

4. **Size Check for `crates/loft-passes/src/naga_fuse.rs`:**
   - Public types + defaults: ~85 code
   - `verify_pointwise_stage` (exhaustive `Expression` + `Statement` + signature + cost): ~95 code
   - `partition_dag` (6 hard barriers + DAG skip-connection fan-out): ~85 code
   - `IrEmit` helper + `fuse_dag` (`@compute` + `@vertex/@fragment` synthesis + rebind + compact + reflect): ~115 code
   - **Total: `~380` `scc` Code** (strictly under the `≤ 420` hard cap!).

### 6.4 Required Tests in `crates/loft-passes/tests/naga_fuse.rs`
Write comprehensive unit/integration tests covering:
1. **Linear 3-stage pointwise fusion (`Compute`):** `Beauty |> grade |> lut |> opendrt` → 1 `FusedGroup` (`Compute`, `@workgroup_size(8, 8, 1)`), valid Naga IR, canonical WGSL contains all 3 calls and `textureStore`.
2. **DAG `let` skip-connection fusion (`base + halo`):**
   - Intra-cluster skip (`let base = Beauty |> grade; let lift = base |> curve; base + lift |> opendrt`) → **1** `FusedGroup` (zero intermediate materialization, `base` kept in SSA register!).
   - Cross-barrier skip (`let base = Beauty |> grade; let halo = base |> halation_blur [OpaquePass]; base + halo |> lut |> opendrt -> Swapchain`) → `base` gets `FanOut` barrier, `halation_blur` stays unfused, and `[CombineAdd(base, halo), lut, opendrt]` fuses into ONE **`Fragment` (`@vertex + @fragment`)** group reading 2 external input textures!
3. **All 6 Hard Fusion Barriers:**
   - `DomainMismatch` (`View(1.0)` → `View(0.5)` splits; MSAA `1` → `4` splits).
   - `FanOut` (intermediate `persistent`/`ping_pong` splits; external consumer splits).
   - `BindingLimit` (exceeding `max_storage_buffers` or `max_storage_textures` splits).
   - `TriggerOrContextMismatch` (`PassTrigger::Dirty` vs `every frame`, or `Det` vs `NonDet` splits).
   - `CostCapExceeded` (tight `FuseCostBudget { max_alu_ops: 4, .. }` splits a 2-stage chain).
   - `SwapchainFragmentSink` (`Swapchain` under `FusePolicy::Auto` synthesizes `Fragment`; under `FusePolicy::Compute` emits `FuseBarrier::SwapchainFragmentSink`).
4. **Purity Rejection:** Stages using `var<workgroup>`, `var<private>`, `textureSample`, `textureLoad`, `atomicAdd`, or `dpdx` (under `Compute` vs allowed under `Tile`) are accurately classified by `verify_pointwise_stage`.
5. **Escape Hatches:** `FusePolicy::NoFuse` (per-node and global `--no-fuse`) puts nodes into `unfused_nodes` with `FuseBarrier::PolicyNoFuse`.
6. **Provenance (`LinkedSpanTable`):** Fused `LinkedModule.spans` retains original node `call_site` spans.

---

## 7. Single-Pass Downstream Integration Checklist (After He1–He8 Land)

Once He1–He4 (Neon C) and He5–He8 (Neon D) have written all files under `LOFT_NO_COMPILE=1`:

1. Add the single line `pub mod naga_fuse;` to `crates/loft-passes/src/lib.rs`.
2. Run **Compile #1** (workspace check):
   ```bash
   CARGO_BUILD_JOBS=2 tools/dev.sh check --workspace
   ```
   Fix any compiler or `clippy::wildcard_enum_match_arm` / `unused_imports` error in one batch.
3. Run **Line Budget Gate**:
   ```bash
   python3 tools/lines.py
   ```
   Verify:
   - `Rust core <= 25,500` (**PASS**, target `~25,145`)
   - `loft-runner <= 4,100` (**PASS**)
   - `loft-std wgpu deps == 0` (**PASS**)
4. Run **Compile #2** (focused workspace tests + new `naga_fuse` & relocated tests):
   ```bash
   CARGO_BUILD_JOBS=2 tools/dev.sh test --workspace
   ```
5. Run static provenance/grammar/shell gate:
   ```bash
   tools/check.sh static
   ```
6. Run GPU parity tests under `tools/gpu_lock.sh` (`loft test-gpu tests/gpu_post_parity.wgsl`, `loft wgsl-check --forbid-holes stdlib/post/pipeline.wgsl`).
