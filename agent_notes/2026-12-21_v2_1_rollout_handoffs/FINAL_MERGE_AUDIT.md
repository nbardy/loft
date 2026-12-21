# Final Merge & Regression Audit — `feat/loft-v2-integrate`

- **Auditor:** Neon-Wrap-2 (Final Merge & Regression Auditor)
- **Worktree:** `/Users/nicholasbardy/git/_wt/loft-v2-integrate`
- **Branch / HEAD:** `feat/loft-v2-integrate` @ `855ca5b2` (`Merge commit 'af5a4ac5' into feat/loft-v2-integrate`)
- **Mode:** `LOFT_NO_COMPILE=1` (direct on-disk & git two-parent diff audit; zero source/doc edits)
- **Overall Verdict:** **PASS (6 / 6 checks passed, 0 defects, 0 conflict markers)**

---

## Summary Table

| # | Scope | Verdict | Key Numbers / Evidence |
| --- | --- | --- | --- |
| 1 | `crates/loft-cli/src/render.rs` | **PASS** | 218 lines; 0 conflict markers; `git diff f9d0f175 HEAD` empty; `--band-rows`, `recovery_count()`, `renders.jsonl`, `try_frame_banded` all intact |
| 2 | `crates/loft-emit/src/emit.rs` + `crates/loft-emit/tests/wave3_emit.rs` | **PASS** | 809 + 153 lines; 0 conflict markers; `emit.rs` identical to `3ee08ea1`; all 4 tests (1 from `3ee08ea1` + 3 Wave 3 tests) intact |
| 3 | `crates/loft-passes/src/{frame_pass,naga_fuse,naga_reflect,lib}.rs` | **PASS** | 855 / 439 / 341 / 280 lines; 0 conflict markers; `naga_reflect.rs` clean auto-merge; `lib.rs` `CompileOptions::default()` untouched |
| 4 | `docs/spec_cards/core.md` + `AGENT_CARD.md` | **PASS** | `core.md`: **3,753 B** (60 lines), `<= 3,796 B`, `ceil(3753 / 3.8) = 988 <= 1000`; `AGENT_CARD.md`: **3,937 B** (40 lines) |
| 5 | `scenes/salt_maw/story.loft` + `stdlib/planet/*.wgsl` | **PASS** | `story.loft`: 1,039 lines, clean two-parent merge with `af5a4ac5`; `stdlib/planet/*.wgsl` (680 / 764 / 395 / 207 lines) identical to `96010be4` |
| 6 | `stdlib/INDEX.md` | **PASS** | 262 lines (57,997 B); 0 conflict markers; 13/13 newly added v2.1 stdlib files + migrated modules indexed |

Repo-wide conflict marker sweep (`rg -n '^(<<<<<<< |>>>>>>> )' crates/ stdlib/ docs/ scenes/ AGENT_CARD.md`): **0 matches**.

---

## Detailed Findings

### 1. `crates/loft-cli/src/render.rs` — **PASS**
- **File stats:** 218 lines; 0 conflict markers.
- **Git verification:** `git diff f9d0f175 HEAD -- crates/loft-cli/src/render.rs` is empty (100% parity with `main` after resolving the `803427c8` merge).
- **Verified symbols & paths:**
  - `--band-rows`: `Options.band_rows: Option<std::num::NonZeroU32>` (`L26`), CLI parse & single-untimed-frame guard (`L52-L55`), full-screen wave discovery (`L166-L176`).
  - `recovery_count()`: `#[cfg(all(target_os = "macos", target_arch = "aarch64"))]` helper (`L65-L74`) querying `/usr/sbin/ioreg -r -c IOAccelerator -d 1 -l -w 0`, checked pre-render (`L90`), throttled at 200 ms inside `healthy` (`L103-L112`), and unconditionally post-render (`L118-L123`), refusing partial frames on count delta and hard-failing if unavailable with `--band-rows` (`L114`).
  - `renders.jsonl` logging: `logged()` (`L84-L126`) appends `0o600` JSONL records to `~/Library/Logs/Loft/renders.jsonl` (`L91-L100`) on `"start"` (`L101`) and `"finish"` (`L125`).
  - `try_frame_banded`: invoked at `L174` with `(&g, opts.start, opts.samples, rows, &waves, healthy)`.

### 2. `crates/loft-emit/src/emit.rs` + `crates/loft-emit/tests/wave3_emit.rs` — **PASS**
- **File stats:** `emit.rs` 809 lines; `wave3_emit.rs` 153 lines; 0 conflict markers in either file.
- **Git verification:** `git diff 3ee08ea1 HEAD -- crates/loft-emit/src/emit.rs` is empty.
  - `emit_struct_dfs` (`emit.rs:L146-L154`) traverses dependencies once and delegates emission deduplication to `table_struct` (`L743`).
  - `pub fn skip_wgsl_comment` (`emit.rs:L697-L704`) is intact and re-exported in `crates/loft-passes/src/legacy_holes.rs:L8`.
  - `template_types` (`emit.rs:L708-L727`) and `template_module` (`emit.rs:L729-L740`) preserve shared template structs/aliases while still emitting nested dependencies.
- **Verified tests in `crates/loft-emit/tests/wave3_emit.rs`:**
  1. `const_arrays_and_indexing_lower_both_paths` (`L34-L46`)
  2. `template_and_callbacks_share_structs_and_aliases_but_still_emit_dependencies` (`L49-L72`, from `3ee08ea1`)
  3. `gpu_structs_named_args_and_grouped_params_lower_both_paths` (`L75-L102`)
  4. `with_normal_and_space_constructors_lower_cleanly` (`L105-L153`)
  - Helper `validate_wgsl` (`L28-L32`) cleanly strips provenance markers via `shader(wgsl)` before parsing/validating with Naga.

### 3. `crates/loft-passes/src/{frame_pass.rs, naga_fuse.rs, naga_reflect.rs, lib.rs}` — **PASS**
- **File stats:** `frame_pass.rs` 855 lines; `naga_fuse.rs` 439 lines; `naga_reflect.rs` 341 lines; `lib.rs` 280 lines; 0 conflict markers across all four files.
- **`naga_reflect.rs` two-parent audit of `803427c8` (merge with `f9d0f175`):**
  - Against `803427c8^1` (branch pre-merge): cleanly imported `f9d0f175`/`18d3229a`'s RayQuery body-hash guard (`L285-L293`, hashing serialized `naga-ir\0` when `RAY_QUERY` is set so Naga's WGSL writer cannot panic).
  - Against `803427c8^2` (`f9d0f175`): cleanly retained `71a65318`'s deduplication removing the redundant local `func_reads_frame_clock_local` helper and calling `crate::shader::naga_fn_reads_frame_clock` (`L2`, `L166`; confirmed defined in `crates/loft-passes/src/shader.rs:L53-L76`).
  - Zero dropped logic and zero duplicate code reintroduced.
- **`lib.rs` diff vs `main` (`f9d0f175`):**
  - Only lines `L20-L26` differ (`#[cfg(not(feature = "gltf"))] pub mod gltf { ... }` compacted onto 4 lines with identical public types/signatures).
  - `CompileOptions::default()` (`L260-L262`, `cache: Path::new("target/loft_cache")`) is completely untouched relative to `main`, guaranteeing `main`'s dirty `cache::default_dir()` stash pop will apply cleanly.

### 4. `docs/spec_cards/core.md` + `AGENT_CARD.md` — **PASS**
- **`docs/spec_cards/core.md`:**
  - Exact size on disk (`wc -c -l`): **3,753 bytes**, **60 lines**.
  - Byte budget: `3,753 B <= 3,796 B` (**43 B headroom**).
  - Token estimate: `ceil(3753 / 3.8) = 988 <= 1000` (**12 tokens headroom**).
  - Zero conflict markers; clean auto-merge with `f9d0f175` retaining v2.1 syntax (`use wgsl`, `fuse`, `reads`/`writes` aliases, `[T; N]`, brace literals, grouped `param` structs, `with_normal`, `loft wgsl-check --forbid-holes`, `loft test-gpu`).
- **`AGENT_CARD.md`:**
  - Exact size on disk (`wc -c -l`): **3,937 bytes**, **40 lines** (`ceil(3937 / 3.8) = 1,037` tokens).
  - Zero conflict markers; concise, well-formed v2.1 guidance including `--band-rows`, `loft wgsl-check --forbid-holes`, `loft test-gpu`, `post/pipeline_fused.loft`, and `lighting/gtao_v2.loft`.

### 5. `scenes/salt_maw/story.loft` + `stdlib/planet/*.wgsl` — **PASS**
- **`scenes/salt_maw/story.loft` (1,039 lines, auto-merged with `af5a4ac5` in `855ca5b2`):**
  - Zero conflict markers.
  - Two-parent diff verification:
    - Vs `855ca5b2^1`: cleanly added `af5a4ac5`'s `arc_range_m`, `arc_height_m`, `arc_soft_m`, `fn arc_screen()` (`L392-L398`) and passed `arc_screen: arc_screen` to `pass catch_sun` (`L953`).
    - Vs `855ca5b2^2` (`af5a4ac5`): cleanly preserved the 2-line `check_sensor` comment above `param sensor_x_px` (`L137-L138`).
- **`stdlib/planet/*.wgsl` (from `96010be4`, merged in `64cff6ad`):**
  - Files verified on disk: `continuum_surface.wgsl` (680 lines), `clouds_volumetric.wgsl` (764 lines), `atmosphere_limb.wgsl` (395 lines), `orbit.wgsl` (207 lines).
  - Zero conflict markers across all four files.
  - `git diff 96010be4 HEAD -- stdlib/planet/` is empty (100% faithful to `96010be4`; `+213` lines across `clouds_volumetric.wgsl` +66, `continuum_surface.wgsl` +78, `orbit.wgsl` +69 cleanly landed in `64cff6ad`).

### 6. `stdlib/INDEX.md` — **PASS**
- **File stats:** 262 lines, 57,997 bytes; 0 conflict markers.
- **Complete inventory cross-check (`git diff --name-status f9d0f175 HEAD -- stdlib/`):** all 13 newly added (`A`) v2.1 stdlib files and all migrated v2.1 modules are indexed:
  - `stdlib/core/frame_uniform.wgsl` (`L168`, referenced `L82`)
  - `stdlib/lighting/gtao_v2.loft` + `stdlib/lighting/gtao_v2.wgsl` (`L82`)
  - `stdlib/lighting/xegtao.loft` + `stdlib/lighting/xegtao.wgsl` (migrated to `use wgsl`, `L83`)
  - `stdlib/lighting/froxel_fog.loft` + `stdlib/lighting/froxel_resolve.wgsl` (`L84`)
  - `stdlib/post/pipeline_fused.loft` + `stages_{grade,halation,lut3d,drt}.wgsl` (`L107`)
  - `stdlib/engines/film_readout_fused.loft` + `stdlib/engines/film_readout_stages.wgsl` (`L147`)
  - `stdlib/engines/forward_film_fused.loft` + `stdlib/engines/forward_film_stages.wgsl` (`L148`)
  - `stdlib/planet/{continuum_surface,clouds_volumetric,atmosphere_limb,orbit}.wgsl` (`L71-L74`)
  - `stdlib/probes/{reciprocity,white_furnace,audio_qa}.loft` (`L257-L262`)

---

## Merge Readiness Verdict

**GO / PASS.** Every audited merge commit (`803427c8`, `64cff6ad`, `855ca5b2`) resolved cleanly with zero dropped hunks, zero duplicated code, zero conflict markers, and intact `main` stash-pop compatibility on `crates/loft-passes/src/lib.rs`.
