# Loft v2.1 Wrap-Up, Insights & Follow-Up Roadmap

**Date:** 2026-12-21  
**Unified Branch / HEAD:** `feat/loft-v2-integrate` @ `855ca5b2` (`/Users/nicholasbardy/git/_wt/loft-v2-integrate`)  
**Scope:** Ground-truth end-of-day synthesis across the Loft v2.1 Naga-IR & `fuse { |> }` rollout, Cinema DI & PBR-LUT research, Serenity v3, Salt Maw, and Fired Hearth / Rhino Anatomy.

---

## 1. Executive Summary & Verified Scoreboard

Unified integration commit `855ca5b2` merges four active tracks onto a single verified tip ready to fast-forward `main`. The Rust core stays strictly under its tightened `25,500` LOC ratchet (`25,234 / 25,500`, 266 LOC headroom), all 13 live Apple M4 Metal GPU parity tests pass, all 3 fused DI A/B scenes beat `--no-fuse` with `≤ 1 LSB` max channel diff, and 100% of legacy consumers (`out/seeds_v1/`, `corpus/manifest.json`, `corpus/sources.json`, `engines/gates.json`) remain untouched and backward-compatible.

### 1.1 Merged Branches in `855ca5b2`

| Commit | Source Branch | Key Deliverables |
| --- | --- | --- |
| `f9d0f175` | `main` | Base Loft v2.1 (`8c754bdd`), `--band-rows` & Metal recovery guard (`520b17f5`), template-supplied types (`3ee08ea1`), Fired Hearth / Rhino Anatomy + Salt Maw trail (`a502927b` → `f9d0f175`). |
| `71a65318` | `feat/loft-v2-integrate` | Fused `stdlib/post/pipeline_fused.loft`; fused `stdlib/engines/{film_readout_fused,forward_film_fused}.loft`; `use wgsl` lighting (`xegtao`, `froxel_fog`, `gtao_v2`) + `stdlib/core/frame_uniform.wgsl`; Serenity fused look-dev `cinema_fused.loft` & `fitted_scene_fused.loft`; `tools/loft-verify/bench_fuse_ab.py` + `tests/gpu_fuse_parity.wgsl`; `frame_pass.rs`/`naga_fuse.rs` fixes; `loft.lark` `IDENT:`; soft-deprecation lints (`W514`/`W515`) + `--forbid-holes`; updated `AGENT_CARD.md` + 8 spec cards; additive 10-seed `corpus/seeds_v2/`; safe core diet (72 files, +5,609 / −944). |
| `96010be4` | `feat/serenity-astra-v3` | Moonlit coast & cloud openings, watch bridge rebuild, sight-glass refracted embers, staged burn clipping control, and `stdlib/planet/{orbit,continuum_surface,clouds_volumetric}.wgsl` (24 files). |
| `af5a4ac5` | `study/salt-marsh-maw` | Low-ray bank screening, shoulder continuity, 88 cuts, five-band light test, and two pressure witnesses (`scenes/salt_maw/`, 15 files). |

### 1.2 Verified Ground-Truth Scoreboard (2026-12-21, Apple M4 Metal)

| Metric / Gate | Measured Result | Ratchet / Notes |
| --- | --- | --- |
| `tools/lines.py` — Rust core (`crates/*/src/`) | **25,234 / 25,500 PASS** | 266 LOC headroom (trimmed from 25,596 pre-diet) |
| `tools/lines.py` — `loft-runner` | **4,067 / 4,100 PASS** | 33 LOC headroom; `--band-rows` & Metal recovery intact |
| `tools/lines.py` — `loft-cli/native` | **0 / 450 PASS** | Zero baked native host layer |
| `tools/lines.py` — `loft-std` `wgpu` deps | **0 / 0 PASS** | Zero `wgpu` leaks in `loft-std` |
| `loft test-gpu` real-GPU parity suite | **13 / 13 PASS** | `tests/gpu_fuse_parity.wgsl` 4/4, `tests/gpu_post_parity.wgsl` 6/6, `corpus/seeds_v2/09_gpu_shader_parity.wgsl` 3/3 |
| `corpus/seeds_v2/verify.py --cpu-only` | **10 / 10 PASS** | `wgsl-check --forbid-holes`, `check --json`, `--no-fuse`, `lint --strict`; `out/seeds_v1/` untouched |
| Authoring docs & embedded `loft spec` | **1,280 / 1,400 tok** (`AGENT_CARD.md`) | All 8 `docs/spec_cards/*.md` ≤ 1,000 tok; Earley + `llguidance` grammar green |
| Live A/B: `scenes/smoke_fuse_dag.loft` (1280×720, 30f) | **4 vs 7 passes**, **1 LSB** max diff | p50 **3.783 vs 4.183 ms (1.11×)** · p95 **5.038 vs 7.097 ms** |
| Live A/B: `scenes/smoke_fuse_post.loft` (`pipeline_fused`) | **4 vs 8 passes**, **1 LSB** max diff | p50 **3.816 vs 4.653 ms (1.22×)** |
| Live A/B: `scenes/serenity_studies/cinema_looks/cinema_fused.loft` | **4 vs 8 passes**, **1 LSB** max diff | p50 **6.173 vs 6.661 ms (1.08×)** · p95 **8.928 vs 10.307 ms** |

---

## 2. What Changed Architecturally (Loft v2.1 + Cinema DI + Multi-Track Synthesis)

### 2.1 Structured Naga-IR Core (`use wgsl` + `//@import` + `naga::compact`)
- **End of string-surgery shader assembly on v2.1 modules:** New and migrated modules lower through `naga_reflect` → `naga_link` → `naga::compact::compact` → `naga_fuse`, running natively via `wgpu::ShaderSource::Naga` and emitting canonical WGSL in `LOFTB001` for WebGPU.
- **Zero-hole composition:** `use wgsl "mod.wgsl" as m [with lib = "alt.wgsl"] [override { K: 1.0 }]`, diamond-deduped `//@import`, and `reads/writes [Res as WgslAlias]` eliminate `{{HOLE}}` placeholders and `Unused*` binding stubs. Per-entry `naga::compact` strips unreferenced globals automatically.
- **Additive v2.1 `.loft` ergonomics:** Grouped `param` structs with per-field bounds & dotted `--set`/`--live`, `[T; N]` fixed arrays, space-qualified constructors `p3`/`v3`/`d3`/`n3(...)@Space`, `with_normal(n2, bsdf)`, brace struct literals with defaults, out-of-order named GPU `fn` args, `log2`/`exp2`/`round`, and `match`. All 10 features are covered by runnable exemplars in `corpus/seeds_v2/`.

### 2.2 Pointwise DAG Fusion (`fuse { |> }`) vs. Raw `wgpu`
- `fuse { let base = X |> m::s1 |> m::s2; let halo = base |> m::blur; Swapchain = (base + halo) |> m::drt |> m::print |> m::finish }` merges pure by-value `fn(vec4f[, PixelCtx]) -> vec4f` stages into fused `@compute` or `@fragment` (Apple Silicon TBDR) passes, splits automatically at opaque neighborhood `@compute` barriers (5×5 Vision3 halation, 5×5 CoC resolve, 5×5 glare PSF), allocates transient intermediates, and supports `--no-fuse` (`LOFT_NO_FUSE=1`) for exact `≤ 1 LSB` A/B validation.
- **Why this beats hand-rolled `wgpu`:** Authors keep small, forkable, readable shader stages in `stdlib/` while the compiler enforces purity, `@group(1/2/3)` resource contracts, std430 table strides, and register/cost caps (`FuseCostBudget::default()`: `256` ALU, `32` trans, `96` live `f32`, `8` branches) with **0 LOC** of engine hardcoding in `crates/`.

### 2.3 Shipped Modules, Hardware Unlocks & Multi-Track Visual Progress

| Layer / Track | Concrete Modules & Verified Gains |
| --- | --- |
| **Fused DI Post (`stdlib/post/`)** | `stages_{grade,halation,lut3d,drt}.wgsl` + `pipeline_fused.loft` (`post_pipeline_fused`, `post_pipeline_fused_agx`, `post_pipeline_fused_to`) — 3 passes fused vs 7 `--no-fuse`, 0 holes, supports table-backed `stage_lut3d_table`. |
| **Fused Meta-Engines (`stdlib/engines/`)** | `film_readout_fused.{loft,wgsl}` (2 vs 4 passes for CoC + display; 1 vs 3 offscreen) & `forward_film_fused.{loft,wgsl}` (4 vs 6 passes, down from 11 template passes). |
| **Zero-Hole Lighting (`stdlib/lighting/`)** | Shared `stdlib/core/frame_uniform.wgsl` + migrated `xegtao.{loft,wgsl}`, hybrid `froxel_resolve.wgsl` / `froxel_fog.loft`, and standalone `gtao_v2.{loft,wgsl}`. |
| **Runner & Reliability (`crates/`)** | `--band-rows N` banded stills with per-band drain & Metal `IOAccelerator` recovery detection (`520b17f5`), `TransientLayout`/`TransientPool` (`storage.rs`), `loft wgsl-check --forbid-holes`, `loft test-gpu`, `bench_fuse_ab.py`, and soft-deprecation linter (`tools/wgsl_lint.py` + `tools/test_wgsl_lint.py`). |
| **Serenity v3 + Cinema Fused** | `96010be4`: moonlit coast (39.3% cloud cover, 5.94 px emerald arc), watch bridge (127 distinct decoded poses), refracted sight-glass embers (0 full-white pixels across 96 lossless frames), staged burn (`3.3723% → 0.0000%` clipped at 13.2 s; `1.1282% → 0.0024%` at 14.2 s; 43/43 presets matched `6cec2803`). `71a65318`: `cinema_fused.loft` & `fitted_scene_fused.loft` Nocturnal × Golden fused DI (4 vs 8 passes, 1.08× p50). |
| **Cinema LUTs & PBR-LUT Research** | 12-subagent synthesis (`agent_notes/2026-12-21_cinema_luts_and_pbr_lut_research/`), shipped `tools/loft_scopes.py` (RGB Parade, Luma Waveform, Rec.709 Vectorscope w/ 123° copper line, ARRI False-Color) + `stdlib/post/cinema_looks.wgsl`, plus 0-crates-LOC roadmap to OKLab GLUTs and 6D `PBR-GLUT`/`LS-PBR-LUT`. |
| **Salt Maw & Fired Hearth / Rhino** | `af5a4ac5` merges low-ray bank screening, 88 cuts, five-band light test, and two pressure witnesses (`scenes/salt_maw/`). `a502927b` consolidates Fired Hearth colossal rhino, mounted commander, standing rider, and contact study onto `main`. |

---

## 3. Top Engineering & Research Insights Learned Today

### 3.1 Real Compiler, Linker & Grammar Bugs Caught by Audit & Live Verification
1. **Multi-module `PixelCtx` struct mangling (`crates/loft-passes/src/{frame_pass,naga_fuse}.rs`):**
   - *Symptom:* Linking pointwise stages from ≥ 2 WGSL modules (e.g., `stages_grade` + `stages_drt`) mangled `PixelCtx` into `m<N>__PixelCtx`, causing `is_ctx_ty()` to reject valid `fn(vec4f, PixelCtx) -> vec4f` stages.
   - *Fix:* `frame_pass.rs` passes `pinned_structs: vec!["PixelCtx".into()]` in `LinkInput`, and `naga_fuse.rs::is_ctx_ty` accepts both `"PixelCtx"` and `n.ends_with("__PixelCtx")`.
2. **Duplicate dead `@compute` entry points on multi-override single-module fusion (`crates/loft-passes/src/naga_fuse.rs`):**
   - *Symptom:* Loading one WGSL file (containing an opaque `@compute` barrier alongside pointwise helpers) under two distinct `override` sets collided on the duplicate dead entry point inside `link_modules()` *before* `dst.entry_points.clear()` ran.
   - *Fix:* Clone each selected `LinkInput` module and clear `m.entry_points.clear()` *prior* to calling `link_modules()`.
3. **Read-only `table(...)` SSBO wiring in `FusePass` (`crates/loft-passes/src/frame_pass.rs`):**
   - *Symptom:* `FusePass::lower_all` previously ignored `_compute: &AuthoredCompute` and rejected read-only table globals (such as `Lut3dGrade` in `stages_lut3d.wgsl`) with `E520: unknown resource`.
   - *Fix:* Added `bind_non_wire()` + `strip_fuse_module_prefix()`, which matches compacted globals against `compute.tables`, enforces exact std430 stride via `resource_access`, rejects writable storage tables, and pushes `(group, binding, base)` into `named_bindings` (verified by `fuse_stage_reads_readonly_storage_table_lut3d`: 1 fused Swapchain pass vs 3 `--no-fuse`).
4. **`loft.lark` `LIDENT` vs `IDENT` on named override args (`docs/spec/loft.lark` L187):**
   - *Symptom:* `arg: (LIDENT ":")? expr` rejected uppercase WGSL override names (`EXPOSURE_EV: 0.25`, `HALO_GAIN: 0.30`) in `dispatch`/`draw`/`fuse` calls under the Earley + `llguidance` grammar checker even though the Rust parser accepted them.
   - *Fix:* Widened `arg` to `(IDENT ":")? expr`, keeping constrained decoding and compiler grammar 100% aligned.
5. **WGSL `const = f(OVERRIDE)` trap (`stdlib/lighting/{xegtao,froxel_resolve}.wgsl`):**
   - *Symptom:* Porting `const log_extent = log2(1.0 + {{FAR}});` to `const log_extent = log2(1.0 + FAR);` fails Naga validation because WGSL forbids referencing `override` constants in module-scope `const` initializers.
   - *Rule:* Compute expressions derived from `override`s inside helper functions (`fn log_extent() -> f32`) or function-local `let` bindings; never assign an `override` to a module `const`, and never put `@id(N)` on `fuse` stage overrides.

### 3.2 Architecture, Policy & Research Insights
6. **`docs/PHILOSOPHY.md` §4 Anti-Defeatism Policy:** Never argue against Loft or a `.loft` feature from "LLM pretraining asymmetry." New models generalize strongly given concise specs (`AGENT_CARD.md`, `loft spec`), fast structured diagnostics (`loft check --json`), and growing corpora (`corpus/seeds_v2/`). Judge `.loft` vs. `.wgsl` strictly on first-principles technical merits: token density, static analysis leverage (`@Space`, Lipschitz/interval bounds, AD, `kind` batching, CPU twins), direct hardware access, and the core LOC budget.
7. **Empirical `{{HOLE}}` footprint dictates phased retirement:** Measured on disk, frozen `out/seeds_v1/` has only **2 / 478** files with `{{HOLE}}` templates, whereas **`stdlib/` has 197 / 711** and **`scenes/` has 407 / 1,194**. Quarantining legacy holes while emitting non-fatal `W514`/`W515` (`tools/wgsl_lint.py --warn-legacy`) on legacy trees and enforcing `--forbid-holes` in `tools/check.sh` on v2.1 directories (`corpus/seeds_v2/`, `stdlib/post/stages_*`, v2.1 smokes) prevents any blackout while locking out new template debt.
8. **High-leverage DI & PBR-LUT discoveries (`agent_notes/2026-12-21_cinema_luts_and_pbr_lut_research/`):**
   - **Closed-form quadratic `(metal, base)` de-mixer:** Existing `CinemaAlbedo` + `CinemaF0` uniquely recover `(metal, base)` for every surface with $\sum b_c > 0.12$ — zero new G-buffers and 0 LOC in `crates/`.
   - **Provable `atomic<i32>` shadow dead-zone bug in `stdlib/lighting/online_nrc.wgsl`:** At deep shadow radiance `pred = 0.005`, `nrc_pos_act_deriv(z3) = 0.002494` quantizes to `i32(0)` after scaling by `65536.0`, truncating shadow gradients to exact zero. Switching to shifted-log `exp(z3) - eps` + stop-gradient `j_log` delivers a `60,000×` shadow dynamic-range improvement.
   - **Clean IP discipline:** Adopt & extend `CVC-Color/glut` (Apache-2.0, `3–6 KB`); **reject `EtonMu/deep-analog`** (pending U.S. patent applications, zero patent license) in favor of clean-room textbook optics (`optical_film.wgsl`).

---

## 4. In-Flight Neighbor Worktrees & Safe Handoff State

All neighbor checkouts below were **intentionally left untouched** during this wrap-up because live Codex / `agent-build` jobs were running in them:

| Checkout Path | Branch | Snapshot at `855ca5b2` Merge | Live Observed State & Safe Next Action |
| --- | --- | --- | --- |
| `/Users/nicholasbardy/git/_wt/serenity-astra-v3` | `feat/serenity-astra-v3` | Tip `96010be4` **merged** into `855ca5b2`; live `batches.py` running. | Clean working tree (`0` dirty). Inspect finished batch renders under `out/serenity-studies/astra-v3/` and preserve outputs before retiring worktree. |
| `/Users/nicholasbardy/git/_wt/loft-rhino-anatomy` | `fired-hearth/rhino-anatomy` | Base `a502927b` **merged**; 31 uncommitted WIP files + active sim/heavy jobs. | Codex has since committed **`2e8f8079`** (*"Fold the hide over the moving rhino and carry a planted step through the first rank"*, 28 files incl. `dermal_pleat.wgsl`, swept pad colliders, `first_rank.py`) with **6 remaining WIP files** (`agent_notes/2026-12-21-metal-recoveries.md`, `scenes/fired_hearth/{NORTH_STAR,README,SHOT_REVIEW,ANATOMY}.md`, `refs/08_compressed_hide.jpg`). Wait for active jobs to drain, then merge `2e8f8079` + remaining notes. |
| `/Users/nicholasbardy/git/_wt/salt-maw` | `study/salt-marsh-maw` | Tip `af5a4ac5` **merged** into `855ca5b2`; 8 uncommitted WIP files + active GPU jobs. | Active Codex job expanded WIP to **15 files** (`scenes/salt_maw/{bite.html,bite_load.mjs,check_bite_load.mjs,check_stop.mjs,spread_lip.wgsl,story.loft,weather_key.wgsl,...}`). Wait for GPU jobs to finish, then commit & merge next clean tip. |
| `/Users/nicholasbardy/git/_wt/salt-types` | `fix/loft-template-types` | Tip `1c1d4b65` **already in `main`** (`3ee08ea1`). | Clean (`0` dirty). Safe to retire with `git cambium remove --safe salt-types` once `main` is updated. |
| `/Users/nicholasbardy/git/loft` | `main` (`f9d0f175`) | 3 modified WIP files preserved untouched. | Modified: `crates/loft-passes/src/cache.rs`, `crates/loft-passes/src/lib.rs`, `scripts/clean_out.py`; plus 11 untracked RL/judge/audit notes & scripts (`tools/audit_seeds_250.py`, `tools/loft-verify/judge_replay.py`, `agent_notes/2026-12-21_*`). Review & commit/stash before fast-forwarding `main` to `855ca5b2`. |

---

## 5. Prioritized Follow-Up Roadmap (Next Sessions)

### P0 — Immediate (Next Session)
1. **Reconcile Neighbor Worktrees & Land `855ca5b2` onto `main`:**
   - Check `agent-build --status` until `loft-rhino-anatomy`, `salt-maw`, and `serenity-astra-v3` are idle.
   - Triage `main`'s 3 modified WIP files (`crates/loft-passes/src/{cache.rs,lib.rs}`, `scripts/clean_out.py`) and 11 untracked judge/audit files, fast-forward `main` to `855ca5b2`, then merge `loft-rhino-anatomy` (`2e8f8079` + 6 WIP) and `salt-maw` (post-`af5a4ac5` bite/lip work).
   - Run one combined `tools/check.sh full` pass and retire finished worktrees via `git cambium remove --safe <name>` after preserving ignored `out/` evidence.
2. **Bump RL Compiler Pin & Activate `corpus/seeds_v2` Slice:**
   - Pin the RL training/eval loop to `855ca5b2` (bringing in `loft.lark` `IDENT:`, `use wgsl`, `fuse`, and v2.1 ergonomics) and add `corpus/seeds_v2/` as an additive RL/eval slice while keeping `out/seeds_v1/` frozen for longitudinal tracking.
   - Run `tools/gpu_lock.sh python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --gpu` as a recurring CI check.
3. **Full-Res Serenity Nocturnal × Golden Hero Cuts:**
   - Render full-resolution Nocturnal × Golden hero stills and clips combining `cinema_fused.loft` / `fitted_scene_fused.loft` with the merged `astra_v3` bridge, moonlit coast, feed, and staged jet (`96010be4`), verifying every plate with `tools/loft_scopes.py` + `--band-rows` and Metal recovery checks.

### P1 — Phase B Core Diet & Era-1 Stdlib Migration
1. **Migrate Legacy Era-1 `{{HOLE}}` Stdlib Modules (`197 / 711` files):**
   - Port `stdlib/render/` (`shade_tiles` consumers), `stdlib/lighting/radiance_cascades*`, `stdlib/engines/cinema_pathtrace*`, and `stdlib/post/pipeline.loft` to `use wgsl` + `//@import` + `fuse { |> }`.
   - Step `tools/check.sh` `--forbid-holes` directory-by-directory until `stdlib/` reaches `0` legacy template holes.
2. **Execute Phase B Core LOC Diet (`25,234 → ~15,000` scc Code):**
   - Once Era-1 `shade_tiles` / `{{HOLE}}` callers are migrated out of `stdlib/`, delete quarantined `legacy_holes` / `shade_schedule` / legacy text-emitter glue, then perform an audited diet of the largest core crates (`loft-passes` ~5.5k, `loft-check` ~4.3k, `loft-eval` ~2.4k, `loft-cli` ~1.7k — plus deduplicating `tools/loft-tools` vs `loft-cli` and unifying `extras/loft-ipc` / `extras/loft-web`).
   - Hard constraint: never weaken `@Space`, module privacy, Lipschitz/interval bounds, `Det`, or strict `C¹` `diff` (`docs/PHILOSOPHY.md` §6 Rule 5).

### P2 — Frontier Research Tracks (0 LOC in `crates/`)
1. **SOTA DI & Neural PBR-AOV LUTs (`agent_notes/2026-12-21_cinema_luts_and_pbr_lut_research/03_LOFT_ZERO_CRATES_ROADMAP.md`):**
   - Ship `stdlib/post/{lut3d,glut,optical_film,lut_jacobian,pbr_lut,spectral_film}.{loft,wgsl}` + `tools/{import_cube_lut,fit_glut}.py` with 0 LOC in `crates/`.
   - Fix the `stdlib/lighting/online_nrc.wgsl` shifted-log shadow dead-zone (`60,000×` shadow dynamic range gain) and wire stop-gradient `||J_D||` LUT-Jacobian adaptive sampling/denoising.
   - Run the `~$34.50` 1× H100 `PBR-GLUTNet` + Stage A Inverse Look-Dev ablation matrix (`A0–A9`), gated by the 6-Kuhn-tetrahedron `det(J) > 0` diffeomorphism check and `<1e-4` Python↔WGSL parity.
2. **Optional Reverse-Mode AD (`extras/loft-ad`):**
   - Implement `naga_ad` (`~550–750` LOC) strictly **outside** `crates/` as an optional `extras/loft-ad` crate, cleanly separating strict `C¹` `diff` from Clarke pathwise `pw_diff`/`jacobian_norm` to power differentiable inverse look-dev and silhouette/rig fitting.
3. **Direct-Metal / MSL Backend Evaluation (Strictly Bottleneck-Gated):**
   - Retain `wgpu` + `ShaderSource::Naga` as the single portable runner; evaluate a clean direct-Metal/MSL path **only if** Apple vendor-only intrinsics (mesh shaders, TBDR tile shaders / `imageblock`, or `simdgroup_matrix` cooperative-matrix ops for online NRC / PBR-LUTNet) become a measured, concrete bottleneck on hero workloads.

### 5.1 Next-Session Verification Quick-Reference

```sh
# 1. Core LOC & static/lint/grammar gates (from repo root after landing 855ca5b2)
python3 tools/lines.py
tools/check.sh static
python3 -m unittest tools/test_wgsl_lint.py -v
python3 tools/wgsl_lint.py --warn-legacy stdlib | head -n 20

# 2. Additive v2.1 seed pack (CPU + Metal GPU parity)
python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --cpu-only
tools/gpu_lock.sh python3 corpus/seeds_v2/verify.py --loft-bin target/lab/loft --gpu

# 3. Live fused vs --no-fuse Metal A/B benchmark & GPU parity suites
tools/gpu_lock.sh target/lab/loft test-gpu tests/gpu_fuse_parity.wgsl --json
tools/gpu_lock.sh target/lab/loft test-gpu tests/gpu_post_parity.wgsl --json
tools/gpu_lock.sh python3 tools/loft-verify/bench_fuse_ab.py --loft target/lab/loft --size 1280x720 --frames 30

# 4. Safe neighbor worktree cleanup (ONLY after Codex jobs finish & out/ evidence is preserved)
agent-build --status
git cambium remove --safe salt-types
```

### 5.2 Ground-Truth Reference Index

- [Loft v2.1 IR & Ergonomics Spec](2026-12-21_loft_vs_wgsl_boundary_debate/07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md) — audited Wave 0–3 & Phase B LOC ledger and Naga-IR invariants.
- [Rollout Handoff A (Stdlib, `fuse`, Meta-Engines & Serenity)](2026-12-21_v2_1_rollout_handoffs/HANDOFF_A_STDLIB_FUSE_AND_USE_WGSL.md) & [Handoff B (Core Diet, Lints, Docs & `seeds_v2`)](2026-12-21_v2_1_rollout_handoffs/HANDOFF_B_DIET_LINT_DOCS_SEEDS.md).
- [Final Merge Audit](2026-12-21_v2_1_rollout_handoffs/FINAL_MERGE_AUDIT.md) & [Branch Consolidation Review](2026-12-21_branch_consolidation.md).
- [Serenity Dial-In v3 Results](2026-12-21_serenity_dial_in/RESULTS.md) — orbit, bridge, sight-glass, and staged-burn verification numbers.
- [Cinema LUTs & Frontier PBR-LUT Research](2026-12-21_cinema_luts_and_pbr_lut_research/README.md) & [0-Crates-LOC Roadmap](2026-12-21_cinema_luts_and_pbr_lut_research/03_LOFT_ZERO_CRATES_ROADMAP.md).
- [Additive v2.1 Seed Pack (`corpus/seeds_v2/`)](../corpus/seeds_v2/README.md) & [Loft Philosophy & Red Lines](../docs/PHILOSOPHY.md).

