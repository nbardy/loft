# Wave 1 Human Heads `stdlib/` Offline Verification Gate Spec

**Author:** Helium-H30 (Wave 1 Head `stdlib/` Offline Verification Gate Architect — read-only on code)  
**Date:** 2026-12-29  
**Reference Contracts:**
- [00_HEADS_BINDING_PREFIX_REGISTRY.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/00_HEADS_BINDING_PREFIX_REGISTRY.md)
- [run_wave2_gate.sh](file:///Users/nicholasbardy/git/loft/tests/wave2_fixtures/run_wave2_gate.sh)
- [wgsl_check.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/wgsl_check.rs) · [naga_link.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/naga_link.rs) · [legacy_holes.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/legacy_holes.rs)
- [main.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/main.rs) · [telemetry.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/telemetry.rs) · [wgsl_lint.py](file:///Users/nicholasbardy/git/loft/tools/wgsl_lint.py)

> **Scope:** Specification only. Zero source files, tests, or `crates/` files were modified.  
> **Execution Mode:** 100% CPU-only / offline (zero GPU invocations, zero `cargo` builds). Uses the existing `target/lab/loft` binary plus `python3` / `rg` / `uv run --no-project python`.

---

## 1. Targets Covered (9 Wave 1 `stdlib/` Modules + `portrait_lens.wgsl`)

All 10 target files checked individually **and** linked together into a single unified head root:

| # | Target Module Path | Approved Prefix (Const / Fn / Type) | Global Binding Budget | Expected Notes & Spec Drift Watch |
|---|---|---|---|---|
| 1 | `stdlib/lighting/ltc_rect.wgsl` | `LTC_` / `ltc_` / `Ltc*` | **0** globals, **0** SSBOs | Pure helper; takes `texture_2d<f32>, sampler` as args. Do not collide with `openpbr.wgsl` `op_zeltner_albedo`. |
| 2 | `stdlib/skin/km_lut.wgsl` | `SKM_` / `skm_` / `Skm*` | **0** globals, **0** SSBOs | **Must use `SKM_`/`skm_`** (NOT `km_` from `02_unified_head_hero_v2_spec.md` — collides with `stdlib/materials/karst.wgsl`). |
| 3 | `stdlib/post/portrait_camera.wgsl` | `PCAM_` / `pcam_` / `Pcam*` | **0** globals, **0** SSBOs | Pure math; must not redefine `Frame` (`stdlib/core/prelude.wgsl:1`) or declare `@group(0)` bindings. |
| 4 | `stdlib/skin/micro_breakup.wgsl` | `SM_` / `sm_` / `Sm*` | **0** globals, **0** SSBOs | **Must use `SM_`/`sm_`** (reconcile against `mb_` in `02_unified_head_hero_v2_spec.md`). Never declare bare local `sm`. |
| 5 | `stdlib/materials/micro_cavity_transport.wgsl` | `MCT_` / `mct_` / `Mct*` | **0** globals, **0** SSBOs | Pure math helper (Cook #1 port). |
| 6 | `stdlib/materials/kac_rice_glints.wgsl` | `KRG_` / `krg_` / `Krg*` | **0** globals, **0** SSBOs | Pure Gaussian Kac–Rice helper; coexists with `glint_ggx.wgsl` (`GLINT_`/`glint_`/`GlintParams`). |
| 7 | `stdlib/character/wet_eye_optics.wgsl` | `WEYE_` / `weye_` / `Weye*` | **<= 2** SSBOs (`loft_params` optional + `weye_lid_profile`), **2** sampled tex, **0** storage tex | Avoid `eye_tissue` (`skin_maps.wgsl:28`) and `corneal_offset` (`skin_eyes.wgsl:15`). |
| 8 | `stdlib/character/oral_aperture.wgsl` | `ORAL_` / `oral_` / `Oral*` | **<= 1** SSBO (`oral_contour_buf`), **1** sampled tex, **0** storage tex | Normalize `INES_ORAL_*` to `ORAL_*`/`oral_*`. |
| 9 | `stdlib/character/continuum_shape_macro.wgsl` | `SHPM_` / `shpm_` / `Shpm*` | **0** globals, **0** SSBOs | **Must use `SHPM_`/`shpm_`** (**BLOCKER:** `CSM_`/`csm_` collides with `stdlib/lighting/csm.loft`). Avoid `MSH_`/`msh_`. |
| 10 | `stdlib/post/portrait_lens.wgsl` *(path TBD — see note)* | `PLENS_` / `plens_` / `Plens*` *(proposed — 0 hits verified in `stdlib/` & `crates/`)* | **0** globals, **0** SSBOs | **Unregistered in `00_HEADS_BINDING_PREFIX_REGISTRY.md`.** Confirm canonical path with `Astra-H1/H2/H3` before locking; accept optional `LOFT_HEADS_PORTRAIT_LENS` override in gate script during bring-up. |

> **Pre-Existing Collision Note:** Never transitively `//@import` both sides of `HairParams` (`physics/hair*` vs `materials/hair_marschner*`), `hair_fresnel`, `skin_tangent` (`stretching_dermis.wgsl` vs `anisotropic_dermis.loft`), or `skin_deformation_strain` (`continuum_skin.loft` vs `stretching_dermis.wgsl`).  
> **Unified Shade Pass Combined Binding Budget** (from Registry §5B): `loft_params` (#1) + `weye_lid_profile` (#2) + `oral_contour_buf` (#3) + optional `head_verts` (#4) + optional `head_facets` (#5) = **5 / 6 SSBOs**; sampled textures = **6 / 8** (`ltc_lut`, `km_lut`, `weye_caustic_lut`, `weye_iris_tex`, `ugi_irradiance`, `key_depth`); storage textures = **0 / 4**.

---

## 2. Directory Layout: `tests/heads_wave1_fixtures/`

Mirror `tests/wave2_fixtures/` so CI and integrators use one mental model:

```text
tests/heads_wave1_fixtures/
├── run_heads_wave1_gate.sh            # Master offline gate runner (executable, exit 0 iff ALL checks pass)
├── check_unified_head_root.loft       # Single Loft schedule exercising all 10 modules in one unified head root
├── check_unified_head_root.wgsl       # Single WGSL root //@import-ing ALL 9 modules + portrait_lens.wgsl
├── check_ltc_km_skin.loft             # Micro-fixture A: ltc_rect + km_lut + micro_breakup (pure helper check)
├── check_ltc_km_skin.wgsl
├── check_micro_glints.loft            # Micro-fixture B: micro_cavity_transport + kac_rice_glints
├── check_micro_glints.wgsl
├── check_eye_oral_shape.loft          # Micro-fixture C: wet_eye_optics + oral_aperture + continuum_shape_macro
├── check_eye_oral_shape.wgsl
├── check_portrait_optics.loft         # Micro-fixture D: portrait_camera + portrait_lens
└── check_portrait_optics.wgsl
```

### Why Both Micro-Fixtures and One Unified Root?
- **Unified root (`check_unified_head_root.{loft,wgsl}`)** is the authoritative **collision, binding, SSBO, determinism, and shmem gate** — it simultaneously `//@import`s all 9 modules + `portrait_lens.wgsl` into **one linked Naga module** and calls at least one exported symbol from each module so dead-code compaction (`naga::compact`) cannot hide a broken function or binding.
- **Micro-fixtures (A–D)** isolate failures to one domain lane (`Astra-H1` / `H2` / `H3`) so a syntax or signature issue in one lane does not mask diagnostics in the other lanes.

### Unified Root Design (`check_unified_head_root.wgsl` & `.loft`)
1. `check_unified_head_root.wgsl` begins with:
   ```wgsl
   // SPDX-License-Identifier: Apache-2.0
   //@import "../../stdlib/lighting/ltc_rect.wgsl"
   //@import "../../stdlib/skin/km_lut.wgsl"
   //@import "../../stdlib/post/portrait_camera.wgsl"
   //@import "../../stdlib/skin/micro_breakup.wgsl"
   //@import "../../stdlib/materials/micro_cavity_transport.wgsl"
   //@import "../../stdlib/materials/kac_rice_glints.wgsl"
   //@import "../../stdlib/character/wet_eye_optics.wgsl"
   //@import "../../stdlib/character/oral_aperture.wgsl"
   //@import "../../stdlib/character/continuum_shape_macro.wgsl"
   //@import "../../stdlib/post/portrait_lens.wgsl"
   ```
2. **NO `as alias` namespace stripping needed for uniqueness** — intentionally import all 10 *unaliased* so any duplicate top-level `fn`, `struct`, `const`, or global `var` immediately triggers a link-time collision error in `naga_link.rs`.
3. **Avoid re-declaring `@group(1)` / `@group(3)` globals** already declared inside `wet_eye_optics.wgsl` or `oral_aperture.wgsl` (only declare `ltc_lut`, `km_lut`, `key_depth`, `ugi_irradiance` if not already bound in the imported modules, and verify zero duplicate `(group, binding)` slots in `check_unified_head_root.wgsl`).
4. **Two entry points inside the unified root** to match the real head pipeline:
   - `vs_head_tri` + `fs_head_unified` (render pass): invokes exported functions from `ltc_rect`, `km_lut`, `micro_breakup`, `micro_cavity_transport`, `kac_rice_glints`, `wet_eye_optics`, `oral_aperture`, `continuum_shape_macro`, and writes linear HDR into target `HeadPlate` (`rgba16f 64x64`).
   - `fs_head_finish` (render pass): invokes `portrait_camera` + `portrait_lens` reading `HeadPlate` and writing `Swapchain`.
   - `check_unified_head_root.loft` declares the backing tables (`LidProfile`, `OralContour`) and targets (`HeadPlate`, `LtcLut`, `KmLut`, `CausticLut`, `IrisTex`, `MucosaTex`, `Linear`), using `use wgsl "check_unified_head_root.wgsl" as head_root`.
   - Note: `loft check` computes `storage_buffers` per pass from `pass.bindings` (`telemetry.rs:64-73`) and `workgroup_shmem_bytes` from `entry_workgroup_bytes` (`telemetry.rs:41,51-54`). If `Astra-H1/H2/H3` also emit compute bake entry points (e.g., `ltc_bake_cs`, `skm_bake_cs`), add an `on load` compute pass for each in `check_unified_head_root.loft` so their `det`, `shmem_bytes`, and `storage_buffers` are audited too.

---

## 3. Seven Mandatory Gate Stages (`run_heads_wave1_gate.sh`)

Every stage runs deterministically on CPU with zero GPU access. Collect failures across all stages (`FAILED=1`) rather than aborting on the first error, so one run reports the complete defect list.

### Stage 0 — Preflight & Target Existence
- Confirm `$ROOT/target/lab/loft` exists and is executable.
- Confirm all 10 WGSL files exist on disk (no silent skip if a file is missing — missing file is `FAIL`).
- Resolve `PORTRAIT_LENS` via `${LOFT_HEADS_PORTRAIT_LENS:-stdlib/post/portrait_lens.wgsl}` and print all 10 resolved paths.

### Stage 1 — `0 LOC` in `crates/`
- Default baseline: `BASE_REF="${LOFT_CRATES_BASE:-HEAD}"`.
- Run:
  1. `git -C "$ROOT" diff --numstat "$BASE_REF" -- crates/` — fail if any added or deleted line count is non-zero.
  2. `git -C "$ROOT" ls-files --others --exclude-standard -- crates/` — fail if any untracked file exists under `crates/`.
- **Workspace hygiene caveat (observed 2026-12-29):** The working tree currently has pre-existing local edits to `crates/loft-passes/src/cache.rs` and `crates/loft-passes/src/lib.rs` prior to Wave 1. Pass `LOFT_CRATES_BASE=<wave1_start_commit>` (or compare `git diff` against a saved pre-Wave-1 patch hash) when running in a shared dirty tree, and print the exact files checked. Do **not** silently ignore `crates/` edits in CI.

### Stage 2 — `0` WGSL `override` Keywords & `0` Workgroup Shared Memory Decls
- Run a comment-stripping Python scanner across all 10 target WGSL files **plus** all fixtures in `tests/heads_wave1_fixtures/*.wgsl`:
  - Strip `//...` and nested `/* ... */` comments (matching `legacy_holes.rs` comment semantics).
  - Fail if `\boverride\s+` appears anywhere outside comments (enforces `00_HEADS_BINDING_PREFIX_REGISTRY.md` §6 and avoids pipeline specialization drift).
  - Fail if `\bvar\s*<\s*workgroup\b` appears anywhere outside comments (static pre-check guaranteeing `0 B` shmem even before Naga lowering).
  - Warn/fail if `@group(0)` appears in any of the 10 `stdlib/` modules with a binding other than `@binding(0)` (`frame`) or `@binding(2)` (`loft_params`).
  - Warn/fail if pure-function modules (items #1–#6, #9, #10) contain **any** global `@group(` declaration.

### Stage 3 — Prefix Discipline & Static Symbol Collision Audit
- Parse all top-level WGSL declarations (`fn`, `struct`, `const`, `alias`, `override`, module-scope `var`) outside comments across all 10 files:
  1. Verify 100% of top-level identifiers in each file match its assigned prefix from §1 (case-insensitive prefix check: `UPPER_` for `const`, `Prefix*` for `struct`/`alias`, `lower_` for `fn`/`var`).
     - Specifically **reject** `CSM_`/`csm_` in `continuum_shape_macro.wgsl`, `km_` in `km_lut.wgsl`, `MSH_`/`msh_` anywhere, and bare local `var sm` in `micro_breakup.wgsl`.
  2. Verify **0 duplicate top-level symbol names** across the union of all 10 files (case-sensitive exact match).
  3. Cross-check all 10 files' top-level symbols against existing `stdlib/` files via `rg` (excluding the 10 files themselves) and fail on any collision with non-Wave-1 `stdlib/` owners (especially `csm.loft`, `karst.wgsl`, `mesh_surface.wgsl`, `glint_ggx.wgsl`, `prelude.wgsl`).
  4. Verify none of the 10 files transitively `//@import`s a known conflicting pair from Registry §3.

### Stage 4 — `0` WGSL Holes & Legacy Stubs + Naga Standalone Check
Run **both** validators (they check complementary things!):
1. **`loft wgsl-check --json --forbid-holes`:**
   - Validates all 10 target WGSL files **and** all fixture `.wgsl` files (including `check_unified_head_root.wgsl`, which performs the full transitive `//@import` Naga link + AST validation!).
   - Note from `crates/loft-passes/src/naga_link.rs:761-782`: rejects non-comment `{{HOLE}}` markers (`E520`), validates Naga IR, and outputs `{ok, checked, failed, files: [{path, ok, imports, entry_points, required_features, abi_hash, body_hash, error}]}`.
   - Assert JSON `ok == true`, `failed == 0`, and every file has `ok == true` and non-empty `abi_hash`.
   - Also fail if any pure module declares unexpected `required_features` beyond `portable` (unless explicitly allowlisted, e.g. `f16` if intended — log `required_features` per file).
2. **`uv run --no-project python tools/wgsl_lint.py --forbid-holes --strict-groups --json`:**
   - Strictly stronger than `loft wgsl-check` on legacy patterns: **also** fails on `Unused*` dummy stubs (`E515_LEGACY_UNUSED_STUB`), checks `.loft`/`.wgsl` struct ABI parity, and enforces `@group` 1/2/3 discipline (`--strict-groups`).
   - Run on all 10 target WGSL files plus `tests/heads_wave1_fixtures/`.
   - Assert exit code `0`, JSON `ok == true`, `error_count == 0`, `legacy_hole_files == 0`, `legacy_unused_stub_files == 0`.

### Stage 5 — `loft check --offline --precision f32 --json` (Unified Root + Micro-Fixtures)
Matches `tests/wave2_fixtures/run_wave2_gate.sh` verbatim on CLI flags and JSON assertions (`crates/loft-cli/src/main.rs:21,56,174-177`):

```bash
TARGETS=(
  "tests/heads_wave1_fixtures/check_ltc_km_skin.loft"
  "tests/heads_wave1_fixtures/check_micro_glints.loft"
  "tests/heads_wave1_fixtures/check_eye_oral_shape.loft"
  "tests/heads_wave1_fixtures/check_portrait_optics.loft"
  "tests/heads_wave1_fixtures/check_unified_head_root.loft"
)
```

For each target, invoke:
```bash
"$LOFT" check --offline --precision f32 --json "$ROOT/$rel"
```
and assert every invariant below:
- Exit code `0`, JSON `ok == true`, `exit_code == 0`
- `len(l0_static.diagnostics) == 0` (no `E_WEBGPU_*`, `W_WEBGPU_*`, or static warnings — **strict zero-diagnostic gate**, identical to `run_wave2_gate.sh`)
- `len(l0_static.passes) > 0`
- Every pass has `det == true` (**100% deterministic**)
- Every pass has `shmem_bytes == 0` and `l0_static.max_workgroup_shmem_bytes == 0` (**0 B workgroup shared memory**)
- Every pass has `storage_buffers <= 6` and `l0_static.max_storage_per_stage <= 6` (**<= 6 SSBOs/stage**)

Print one summary line per target matching `run_wave2_gate.sh` format:
```text
PASS [tests/heads_wave1_fixtures/check_unified_head_root.loft] passes=2 det=100% shmem=0B max_ssbo=3 diags=0 elapsed=123ms
```

### Stage 6 — Optional `--require-naga` / `--with-regressions` Hooks
- If `naga` CLI is installed (or `--require-naga` passed), forward it to `tools/wgsl_lint.py`? *(Note: `include_fragments` without entry points are skipped by `validate_naga`; `check_unified_head_root.wgsl` is already fully Naga-validated in Stage 4 by `loft wgsl-check`.)*
- Optional flag `--with-wave2`: chains `tests/wave2_fixtures/run_wave2_gate.sh` at the end to verify zero regressions in Wave 2 nature/karst/foliage/GI fixtures.

---

## 4. Exact Pass/Fail Assertion Matrix

| Requirement | Enforced By | Hard Threshold |
|---|---|---|
| `0 LOC` in `crates/` | Stage 1 (`git diff --numstat` + untracked scan) | `0` added, `0` deleted, `0` untracked under `crates/` |
| `0` WGSL `override` keywords | Stage 2 (comment-stripped scanner) | `0` occurrences in all 10 modules + fixtures |
| `0` WGSL `{{HOLE}}` templates | Stage 4 (`loft wgsl-check --forbid-holes` + `wgsl_lint.py --forbid-holes`) | `0` `E520` / `E510_TEMPLATE_HOLE` errors |
| `0` legacy `Unused*` stubs | Stage 4 (`wgsl_lint.py --forbid-holes`) | `0` `E515_LEGACY_UNUSED_STUB` errors |
| `@group` 0/1/2/3 ABI discipline | Stage 2 + Stage 4 (`wgsl_lint.py --strict-groups`) | `0` non-`frame`/`loft_params` `@group(0)` bindings; `0` globals in pure modules |
| `0` symbol collisions (unified 10-file link) | Stage 3 (static cross-scan) + Stage 4 (`loft wgsl-check` on `check_unified_head_root.wgsl`) | `0` duplicate symbols within Wave 1 or vs existing `stdlib/` |
| `100% det: true` | Stage 5 (`loft check --offline --precision f32 --json`) | All `l0_static.passes[*].det is True` |
| `0 B` shmem | Stage 2 + Stage 5 | `max_workgroup_shmem_bytes == 0` and every pass `shmem_bytes == 0` |
| `<= 6` SSBOs/stage | Stage 5 | `max_storage_per_stage <= 6` and every pass `storage_buffers <= 6` |
| `0` static diagnostics | Stage 5 | `len(l0_static.diagnostics) == 0` |

---

## 5. Implementation Notes & Open Confirmations

1. **`portrait_lens.wgsl` path & prefix:** Not present in `00_HEADS_BINDING_PREFIX_REGISTRY.md` or `stdlib/` yet. Confirm with `Astra-H1/H2/H3` whether it lands at `stdlib/post/portrait_lens.wgsl` with prefix `PLENS_`/`plens_`/`Plens*` (verified 0 collisions in `stdlib/` & `crates/`). Update `00_HEADS_BINDING_PREFIX_REGISTRY.md` §2 once locked.
2. **Prefix reconciliation before Stage 3 turns green:** `02_unified_head_hero_v2_spec.md` still lists older names (`km_`, `mb_`, `csm_`). The gate enforces the **collision-free Registry names**: `SKM_`/`skm_`, `SM_`/`sm_`, and `SHPM_`/`shpm_`.
3. **Why `loft wgsl-check` alone is not enough for holes:** `crates/loft-passes/src/legacy_holes.rs` only scans `{{...}}` markers; `tools/wgsl_lint.py --forbid-holes` additionally catches `Unused*` stubs (`E515`), checks `.loft`/`.wgsl` struct parity, and enforces `--strict-groups`. Stage 4 runs **both**.
4. **No `LOFT_NO_FUSE` bypass:** Do not pass `--no-fuse` in `run_heads_wave1_gate.sh`; keep default fusion-aware auditing active so SSBO and shmem budgets reflect real builds.
5. **Pre-existing dirty `crates/` baseline:** Run with `LOFT_CRATES_BASE=<commit-before-wave1>` when validating locally if unrelated WIP edits remain in `crates/loft-passes/src/{cache,lib}.rs`.
6. **Note on `wgsl_check` & `loft check` speed:** All 10 files + 5 `.loft` fixtures run strictly offline in CPU memory (`target/lab/loft`); expected total runtime is a few seconds, safe to run inside any Wave 1/Wave 2 verification loop without touching `tools/gpu_lock.sh`.
