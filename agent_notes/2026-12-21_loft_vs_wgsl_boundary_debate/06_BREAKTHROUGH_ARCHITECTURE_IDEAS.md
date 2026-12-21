# Breakthrough Architecture Ideas: Beyond Patching `{{HOLE}}`

**Date:** 2026-12-21  
**Premise:** Stop asking "how do we patch `{{HOLE}}` string templates?" or "should we rewrite WGSL inside `loft-parse`?" Ask instead: **why are `.loft` and `.wgsl` talking through strings at all when BOTH already compile to `naga::Module` inside `crates/`?**

---

## Part 1: What We Can Solve in `stdlib/` Today (0 `crates/` LOC) vs. What Needs the Engine

### A. Solvable Immediately in `stdlib/` (0 Rust LOC)
1. **Composable Cinema Post Recipe (`stdlib/post/pipeline.{loft,wgsl}` + `looks.loft`):**
   Instead of every scene manually wiring 15–20 `{{HOLE}}`s (`cinema.loft`, `fitted-trace.wgsl`), ship one clean, forkable `stdlib/post/pipeline` engine recipe that composes `grade_aov → halation → lut/glut → optics (OpenDRT/AgX) → grain/dither` behind a single typed look config, with clean override hooks. Cuts per-scene post glue by ~5× immediately.
2. **Delete Drifted Inline `wgsl(...)` Twins:**
   Remove the duplicated `opendrt_display` / `agx_punchy_display` copies in `stdlib/post/optics.loft` and `display.loft` so there is one canonical source of truth.
3. **Standalone ABI/Naga Linter in `tools/` (`tools/wgsl_lint.py`):**
   A tiny zero-`crates/` preflight script that runs `naga` across all `stdlib/**/*.wgsl` and verifies struct field strides against `.loft` `table` declarations in `<100 ms`.

### B. What `stdlib/` CANNOT Fix (Must Be Engine Primitives — ~65–90 LOC)
No library can work around compiler-level walls:
- **GPU `struct` constructors** (blocked by a 3-line `!self.comptime` guard at `crates/loft-check/src/check.rs:1372-1375`).
- **`super::` relative imports** (rejected with `E011` at `crates/loft-check/src/source.rs:256-267`).
- **`log2` / `exp2` / `round`** (stuck in `Poly(Unchecked)` at `crates/loft-builtins/src/lib.rs:226-231` despite already having `Direct(...)` WGSL lowerings).
- **Comment-blind `scan_holes`** (`frame_pass.rs:47-53`), **exact-name `SrcTex` lock-in** (`frame_pass.rs:85-88`), and **multi-entrypoint `Unused*Rd/Wr` dummy globals** (`online_nrc.loft`).
- **Raw binary `POST /table`** (`tools/loft-tools/src/serve.rs:197-205`).

---

## Part 2: Five Breakthrough Ideas (Rethinking the Boundary Itself)

### Breakthrough 1: `naga::Module` IR Linking — Kill `{{HOLE}}` String Surgery Forever
**Key Discovery in `crates/loft-emit/src/naga_ir/mod.rs`:**
Loft ALREADY lowers `.loft` directly into `naga::Module` (`lower_fn_module`, `lower_compute_module`, `lower_bake_module`) — and `naga::front::wgsl::parse_str` parses every `.wgsl` file into the **exact same `naga::Module` IR**. Today, Loft throws that away, prints `.loft` as text, splices strings with `split_once("{{")`, and re-parses the spliced string back into Naga!

**The Leap (~250 LOC `naga::Module` linker — while DELETING `emit.rs` string templates, `tpl(...)`, `\u{fdd0}` sentinels, and `scan_holes`):**
- Lower `.loft` functions/SDFs → `naga::Module`.
- Parse `.wgsl` libraries (`optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`) → `naga::Module`.
- **Link them directly in `naga::Module` IR:** topological dedup of types/functions, collision-free symbol mangling, and **exact per-entrypoint dead-code & dead-binding elimination** (automatically stripping unused globals/functions!).
- Emit final WGSL via `naga::back::wgsl::write_string` (or straight to `wgpu::ShaderSource::Naga(Cow::Owned(module))` — skipping WGSL text round-tripping completely at runtime!).

**What this kills in one stroke:**
- Zero `{{HOLE}}` templates & zero `E520` comment-hole bugs.
- Zero global prefix conventions (`optics_*`, `grade_aov_*`).
- Zero `Unused*Rd/Wr` dummy stubs in multi-entrypoint shaders (`online_nrc.loft` shrinks **5.4×**).
- Bidirectional calls: `.loft` calls `.wgsl` functions directly AND `.wgsl` calls `.loft` SDF/material/math functions directly.
- **Net-negative `crates/` LOC** once legacy text-splicing paths are retired — directly fulfilling `PHILOSOPHY.md` §6 Rule 3 (*"Zero WGSL string surgery... Compose from structured AST/IR"*).

---

### Breakthrough 2: Naga Reverse Reflection (`use wgsl "lut.wgsl"`) — Zero-Duplication ABI & Standalone-Valid WGSL
**The Trap Everyone Hit in the Debate:** If `.loft` injects `struct`s into `.wgsl`, standalone `naga file.wgsl` breaks. If `.wgsl` declares `struct`s separately, they drift from `.loft` (`E520_STRIDE_MISMATCH`).

**The Leap — Invert the Arrow with Naga Reflection (~150 LOC):**
- Every `.wgsl` library stays **100% pure, standalone-valid WGSL** (passes `naga`, `wgsl-analyzer`, WebGPU natively).
- In `.loft`, you write:
  ```loft
  use wgsl "lut.wgsl" as lut
  ```
- Loft parses `lut.wgsl` with Naga once and **automatically reflects into `.loft`'s typechecker**:
  1. Every `struct` layout (`lut::LutUniforms` with exact Naga-computed field offsets & stride — zero `E520_STRIDE_MISMATCH` forever!).
  2. Every pure helper function signature (`lut::lut_apply(...)`).
  3. Every entrypoint's resource ports (`hdr`, `out`, `params`) — and at each pass call site, the Naga linker **rewires `@group(1) @binding(N)` indices automatically**:
     ```loft
     pass grade = lut::lut3d_pass(hdr: Beauty, out: Graded, lut_buf: LutData, params: LutCfg)
     ```
- **Zero duplicated structs. Zero magic `SrcTex` names. Zero broken `naga` CLI. Zero custom WGSL parser in `crates/`.**

---

### Breakthrough 3: Automatic Pointwise Pass Fusion (`PHILOSOPHY.md` §2 Made Real)
**Why giant mega-shaders (`fitted-trace.wgsl` with 15 holes) exist today:**
Splitting `grade_aov → lut → optics → dither` into 4 separate full-screen passes wastes 4× VRAM bandwidth and 4× `target`/binding boilerplate. So authors hand-fuse them into ugly string-spliced monoliths.

**The Leap — Stream-Fusion of Pointwise Pixel Stages in `naga::Module` (~180 LOC):**
- Authors write clean, tiny 1-function stages (`grade_aov`, `lut_apply`, `opendrt`, `grain_dither`), each taking a pixel struct / `vec3f` and returning `vec3f`.
- In `.loft`, you compose them declaratively:
  ```loft
  final_frame = Beauty
      |> grade_aov(AovBuf, cfg.grade)
      |> halation_blur(cfg.halation)     // neighborhood stage → auto ping-pong target
      |> lut_apply(LutBuf, cfg.lut)      // pointwise
      |> opendrt(cfg.optics)             // pointwise
      |> grain_dither(cfg.grain)         // pointwise → fused with lut + opendrt into ONE pass!
  ```
- Because Loft's Naga linker inspects each stage's `naga::Module`, it **proves mechanically** whether a stage is pointwise (no neighbor `textureLoad(coord + offset)`) vs neighborhood.
- Consecutive pointwise stages are **automatically fused into ONE GPU kernel** (zero intermediate `target` textures, zero binding glue, 1× VRAM traffic), while neighborhood stages automatically allocate a transient ping-pong target ONLY where spatial taps require one!

---

### Breakthrough 4: `wgpu` Micro-Test Harness (`loft test --gpu`) — Kill Drifting Python Math Twins
Right now, testing `online_nrc.wgsl` or `lut.wgsl` requires writing separate Python re-implementations (`nrc_shadow_math_test.py`, `import_lut.py --self-test`) that can silently drift from the GPU code.

**The Leap (~80 LOC on `loft-runner`):**
- Let `.loft` `test` blocks invoke any linked `.loft` or `.wgsl` function on a headless `1×1×1` (or `N`-element) `wgpu` compute dispatch in `<30 ms`.
- Tests run the **exact compiled GPU bytecode** (`f32`/`f16`/bitcast/rounding), eliminating Python twin drift forever.

---

### Breakthrough 5: Naga-IR Forward-Mode Auto-Diff Over Pure WGSL (Research Frontier)
Today we hand-wrote `stdlib/post/lut_jacobian.wgsl` to get exact `d(display)/d(linear)` derivatives for variance-guided sampling (`adaptive_confidence.wgsl`) and denoising (`atrous_split.wgsl`).

**The Leap (~250 LOC on `naga::Module`):**
- Loft already does forward-mode AD on `.loft` expressions.
- Because `naga::Module` is already a typed SSA expression graph, a small dual-number transform over pure `naga::Function`s automatically synthesizes exact analytic Jacobians `diff(optics::opendrt_display)` or `diff(lut::tetra_sample)` for **any** pure WGSL function — with zero hand-derived derivative shaders!
- Unlocks automatic perceptual-Jacobian importance sampling, inverse LUT fitting directly on GPU, and differentiable hybrid `.loft`+`.wgsl` scenes.

---

## Recommended Sequence (Minimum Risk, Maximum Leverage)

| Phase | Scope | Net `crates/` LOC | Immediate Unlock |
|---|---|---:|---|
| **Phase 0 (Now, 0 Rust LOC)** | `stdlib/post/pipeline.{loft,wgsl}` + delete drifted `optics.loft`/`display.loft` twins + `tools/wgsl_lint.py` | `0` | Cuts per-scene post glue ~5× today; kills 3-way shader drift |
| **Phase 1 (Quick Fluency PR)** | Unblock GPU `struct` ctors (`check.rs:1372`), `super::` (`source.rs:256`), `Exp2`/`Log2`/`Round` (`loft-builtins`), binary `POST /table` (`serve.rs:197`), delete dead `kernel_units.rs` + `lower_vertex_fragment_module` | **`−150` net** | Instant `.loft` authoring win + shrinks `crates/` |
| **Phase 2 (The Breakthrough PR)** | **`naga::Module` IR Linker + `use wgsl` Reverse Reflection** (replaces `{{HOLE}}`, `scan_holes`, `tpl(...)`, `Unused*` stubs, `SrcTex` lock-in) | **Near-zero / net-negative** (deletes string surgery) | Unifies `.loft` & `.wgsl` in one IR; zero ABI drift; `5×–7×` glue cut; standalone `naga` stays 100% green |
| **Phase 3 (Meta-Engine Superpowers)** | Pointwise Pass Fusion (`|>`) + `loft test --gpu` + Naga-IR Auto-Diff | `~+450` (funded by `BLUEPRINT.md` deletions) | Zero-overhead composable post/render pipelines + automatic Jacobians across WGSL & Loft |
