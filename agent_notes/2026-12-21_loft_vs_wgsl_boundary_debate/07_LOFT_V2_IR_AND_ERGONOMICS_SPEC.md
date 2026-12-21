# Loft v2.1 IR, Hardware & Token-Density Architecture Spec (Adversarially Hardened)

**Date:** 2026-12-21  
**Status:** v2.1 Final Specification — Hardened after 4-agent adversarial audit ([`08`](./08_ADVERSARY_NAGA_IR_SOUNDNESS.md), [`09`](./09_ADVERSARY_GPU_PERF_HARDWARE.md), [`10`](./10_ADVERSARY_LANG_MIGRATION_UX.md), [`11`](./11_ADVERSARY_SCOPE_INTEROP_RISK.md)); `0` LOC modified in `crates/` in this worktree.  
**Scope:** Replace the Era-1/Era-2 text-emitter & `{{HOLE}}` middle layer with a sound, hardware-first **`naga::Module` IR Core**, unlock real GPU performance primitives in `loft-runner`, ship strictly-additive `.loft` token-density multipliers, and enforce an **honest, forensically audited LOC ratchet** with zero blackout to the 168k LOC of existing `stdlib/` and `scenes/`.

---

## 1. Non-Negotiable Engineering Invariants (Revised & Realistically Bounded)

| Invariant | Hard Target / Verification Gate |
|---|---|
| **1. Super-Fast Compilation & Hot Reload** | **CPU IR/Naga check (`loft check` / `loft wgsl-check`):** warm **≤ 15 ms** (`abi_hash` skips `loft-check`/Lipschitz on `.wgsl` body-only edits!), cold **≤ 350 ms**. **GPU Hot Reload (`POST /reload`):** lazy `Aov::Normal` (fix `serve.rs:233` double-compile!), per-entrypoint module split after `naga::compact`, in-place BLAKE3 pipeline diff (preserving VRAM tables & bakes), async Metal `MTLLibrary` compile + atomic swap, `--no-fuse` dev mode (**zero frame stutter**, `<50 ms` small-entry swap). **Rust builds:** KEEP modular parallel-compiled crates (do **NOT** collapse into one `loft-lang` monolith while `Cargo.toml:34` has `incremental = false`!). |
| **2. Faster & Higher Quality Than SOTA** | Cost-bounded DAG `\|>` fusion (`@tile` TBDR fragment vs `@compute` vs `@no_fuse`) + transient target memory aliasing pool + `R16Float`/`R32Float`/`Rg11b10Ufloat`/`D3` targets + `StoreOp::Discard` + MSAA resolve + TLAS/BLAS `Update` refit + per-dispatch timestamps + direct native `ShaderSource::Naga` (zero text round-trip at runtime). |
| **3. Honest Core LOC Discipline** | Measured baseline on HEAD `0687425d`: **`25,303` `scc` Code** (`24,962` non-test code / `27,539` raw across `crates/*/src/`), plus `2,671` LOC `extras/loft-gltf` currently smuggled unconditionally into `loft-passes`. **Wave 0 immediately tightens `tools/lines.py` ratchet from `33,895 → 25,500`** (preventing silent regressions). Waves 1–3 land honestly at **`~20.5k–22.0k` `scc` Code** (not phantom `10.9k`!), followed by an explicit **Phase B Core Diet** to push toward `~12k–15k` without breaking soundness. `naga_ad` is moved OUT of core `crates/` into optional `extras/loft-ad`. |
| **4. Direct 3-Way Hardware Access & Seamless Interop** | **(a) Direct Naga/WGSL:** Fix `naga_ir::validate()` hardcoded `Capabilities::empty()` (`naga_ir/mod.rs:56-58`); pass full `GpuFeatures` (`F16`, `SUBGROUPS`, `FLOAT32_ATOMICS`, `COOP_MATRIX`, `RAY_QUERY`, `BINDLESS_TEXTURES`), fix bindless arrays (`interop.rs:97,225`) and push constants (`encode.rs:145`, `bindings.rs:64`). **(b) Direct `wgpu` & Host Interop:** Caller-owned `Arc<wgpu::Device>`/`Queue` (`Runner::attach`, `encode_into`, `Execution` v4), canonical WGSL bytes in `LOFTB001` (for `wasm32` `BrowserWebGpu` & `extras/loft-web`), in-memory `naga::Module` + `hot_swap_naga_module` natively, offset-based binary `POST /table`, plus unifying `extras/loft-ipc` (SHM/UDS ML mailbox) and deduplicating `tools/loft-tools` (`10.7k` LOC) vs `loft-cli` (`2.4k` LOC). **(c) Direct `.loft`:** Expressive `.loft` math/SDF/kind/table/motion + bidirectional `.loft ↔ .wgsl` calls in `naga::Module` IR + `loft test --gpu` (in Wave 1!). |
| **5. Unweakened Soundness & Zero Blackout** | Zero holes punched in `@Space`, Lipschitz/intervals, `Det`, or strict `C¹` `diff` (`PHILOSOPHY.md` §6 Rule 5). Legacy `{{HOLE}}` templates quarantined in ONE `~120 LOC` `legacy_holes.rs` (`W521` warning, `--forbid-holes` on `stdlib/`) so 100% of existing scenes keep rendering without creating Era-4 rot. Judge `.loft` features strictly on technical merits, never pretraining familiarity (`PHILOSOPHY.md` §4). |

---

## 2. Critical Landmines Fixed from v2.0 (Caught by the 4-Agent Red Team)

1. **`@group` ABI Alignment (`08`):** `loft-runner` (`bundle.rs:88-94`, `schedule.rs:163`, `bindings.rs:73`) enforces **Group 0 = Frame/Params, Group 1 = `ReadStorage`, Group 2 = `ReadWriteStorage`, Group 3 = `Handle` (textures/samplers/TLAS)** and rejects non-Group-0 `Uniform` (`RunnerError::AbiMismatch`). `naga_link` assigns exact Loft group numbers by `AddressSpace` + `StorageAccess`, never collapsing everything into `@group(1)`.
2. **Use `naga::compact::compact` Instead of Hand-Rolling DCE (`08`):** `naga 30.0.1` already ships `pub fn naga::compact::compact(&mut module, KeepUnused::No)` (2,605 LOC we reuse in 3 LOC!).
3. **3-Tier `naga_reflect` + Canonical `naga::Type` Pinning (`08`, `10`):**
   - **Tier 1 (Loft-native):** scalars (`f32`/`u32`/`i32`/`bool`), `vec2f`/`vec3f`/`vec4f`, reflected `struct`s pinning canonical `naga::Type` handles (never re-emitting through `TypeCache::bound_record` which drops `@align`/`@size` and breaks nominal struct types!).
   - **Tier 2 (Opaque handles):** `texture_*`, `sampler*`, `acceleration_structure`, storage buffers (`Read`/`ReadWrite`).
   - **Tier 3 (WGSL-internal):** functions using `vecNu`/`vecNi`/`mat3x3f`/`f16`/`ptr` (e.g. `optics_hash3`, `lut3d_load`) are skipped cleanly at `.loft` import with targeted `E701` only if called directly from `.loft`.
   - **Soundness Profile:** Every reflected symbol carries a mechanically inferred `WgslFnProfile { stage: GpuOnly, purity, det, ad: SmoothC1 | PiecewiseC0 | NonDiff, features }`. Reflected `.wgsl` functions CANNOT run in `build`/CPU-eval/Lipschitz-proved SDFs or `Det` laws if they touch `f16`/float-atomics/`dpdx`/frame clock, and CANNOT be passed to strict `C¹` `diff`.
   - **`abi_hash` vs `body_hash`:** Editing a `.wgsl` body without changing exported signatures/structs preserves `abi_hash` and skips `loft-check` + Lipschitz re-analysis completely!
4. **Multi-Tier Hardware Substitution (`online_nrc.wgsl`) & Diamond Imports (`09`, `10`):**
   - WGSL `override` cannot express `enable f16;` or `atomic<f32>` vs `atomic<i32>`. Support link-time backend module substitution (`use wgsl "online_nrc.wgsl" with ops = ops_f16 as nrc_f16`) + specialization constants (`override { WG_WORDS: 4096u }`) via `naga::back::pipeline_constants::process_overrides` (~40 LOC).
   - Support diamond WGSL library imports via `//@import "rel.wgsl" as alias` (canonical-path dedup in `naga_link`). Leaf `.wgsl` files pass raw `naga <file>.wgsl`; composite `.wgsl` files pass `loft wgsl-check` (0 `{{HOLE}}`s!).
5. **Hardware-Safe DAG `|>` Fusion (`08`, `09`, `10`):**
   - **DAG, not just linear:** Support `let` bindings for skip connections (e.g. `let base = Beauty |> grade_aov(...); let halo = base |> halation(...); base + halo |> lut(...) |> opendrt(...)`) plus **grouped `param` structs** (`param look: LookCfg = ...`).
   - **Type-enforced pure pointwise stages (no leaky `coord`-equality proof!):** Fusible stages must be pure by-value `fn(pixel: v4, ctx: PixelCtx, ...) -> v4` (or AOV struct) with zero `WorkGroup`/atomics/`var<private>`/`ImageSample`.
   - **Cost-bounded fusion + explicit escape hatches + 6 hard barriers:** Never blindly fuse `trace`/`ray_query` or heavy multi-ALU chains past SIMD32/Ada VGPR cliffs! Support `@no_fuse`, `@tile` (Apple Silicon TBDR fragment subpass / `Swapchain` `Bgra8UnormSrgb` sink), `@compute`, and `--no-fuse` dev mode; break fusion automatically on (1) resolution/MSAA mismatch, (2) fan-out `> 1`, (3) WebGPU 8-SSBO / 4-storage-texture limits, (4) `on dirty`/frame-clock mismatch, (5) ALU/register cost cap, or (6) `Swapchain` `@fragment` sink. Pair with a **transient render-graph lifetime target pool** so non-fused targets alias VRAM cleanly.
6. **Multi-File `LinkedSpanTable` Provenance + `entry_points` `--blame-nan` (`10`):**
   - Register `.wgsl` files in `Sources`; map every merged/fused `naga::Span` through `LinkedSpanTable { origins: Vec<SpanOrigin { span, call_site }> }` covering BOTH `module.functions` AND `module.entry_points`; format Naga validation errors cleanly (kill `format!("{e:?}")` at `shader.rs:183`); instrument `--blame-nan` via Naga-IR `atomicMin` over `SpanOrigin` IDs (zero `\u{fdd0}` sentinels).
   - Wire `naga_reflect` into `loft context` / `loft spec` (~60 LOC) so auto-generated docs cover the 74.2% `.wgsl` stdlib too.
7. **Keep Modular Crates & Honest LOC Accounting (`11`):**
   - Dropped the 13→4 monolith collapse (hurts build speed under `incremental = false`).
   - Un-smuggle `extras/loft-gltf` from `crates/loft-passes/Cargo.toml:13-24` (proper optional Cargo feature!).
   - Move `loft test --gpu` UP to **Wave 1** to gate the entire IR rewrite.
   - Defer `naga_ad` (~550–750 LOC, separating strict `C¹` `diff` from Clarke pathwise `pw_diff`/`jacobian_norm`) OUT of core `crates/` into optional `extras/loft-ad`.

---

## 3. Unified Architecture Diagram

```
  .loft source ──► loft-parse ──► loft-check ──► naga_ir::lower ──┐
                                      ▲                           ├──► naga_link (BTreeMap arena merge
  .wgsl source ──► naga::front::wgsl ─┴──► naga_reflect (BLAKE3   │    + Group 1/2/3 rebind + naga::compact
                   (leaf: raw naga;        abi_hash / body_hash   │    + LinkedSpanTable)
                    comp: //@import)       3-tier + WgslFnProfile)┘          │
                                                                             ▼
                                                                   naga_fuse (DAG |>, cost-bounded,
                                                                   @tile/@compute/@no_fuse, transient pool)
                                                                             │
                         ┌───────────────────────────────────────────────────┴───────────────────┐
                         ▼                                                                       ▼
         Native Runtime (hot_swap_naga_module,                                  .loftb (LOFTB001) & BrowserWebGpu
         wgpu::ShaderSource::Naga, async MTLLibrary)                            (canonical WGSL via naga::back::wgsl)
```

---

## 4. Audited 5-Wave Execution Plan (Real LOC Ledger — Zero Phantom Deletions)

All LOC figures below are measured on HEAD `0687425d` (`scc` Code under `crates/*/src/`, baseline **`25,303`**, raw **`27,539`**) with realistic `wildcard_enum_match_arm = "deny"` expansion factors:

| Wave | Scope & Key Deliverables | Est. `+LOC` | Verified `−LOC` | Net `crates/` | Cumulative `scc` Code |
|---|---|---:|---:|---:|---:|
| **Baseline** | HEAD `0687425d` (`crates/*/src/`, excl. `37.7k` in `tools/`+`extras/`) | — | — | — | **25,303** |
| **Wave 0** *(0 Rust LOC, immediate)* | `stdlib/post/pipeline.{loft,wgsl}`, delete drifted `optics.loft`/`display.loft` copies, `tools/wgsl_lint.py`, **tighten `tools/lines.py` ratchet `33,895 → 25,500`** | `0` | `0` | **`0`** | **25,303** |
| **Wave 1** *(Fluency + GPU Test Gate + Verified Slop Cut)* | **`loft test --gpu`** (`~180`), GPU `struct` ctors (`check.rs:1372`), `super::` (`source.rs:256`), `Exp2`/`Log2`/`Round` (`loft-builtins:226`), `loft wgsl-check` (`~40`), multi-word motion readback (`motion.rs:42`), offset binary `POST /table` (`tools/serve.rs:197`), lazy `Aov::Normal` on `/reload` (`tools/serve.rs:233`), un-smuggle `extras/loft-gltf` feature gate **+ Delete:** `kernel_units.rs` (`−105`), `refine.rs` (`−165`), `lower_vertex_fragment_module` (`−50`), remaining `#[cfg(test)]` moved to `tests/` (`−300`), fold redundant `loft-native` wrappers (`−240`) | `~+340` | `~−860` | **`−520`** | **~24,780** |
| **Wave 2A** *(`naga::Module` IR Core + Provenance)* | `naga_reflect` (`~320`: 3-tier, `abi_hash`/`body_hash`, `WgslFnProfile`, wired to `loft context`/`spec`), `naga_link` (`~550`: tandem topological merge, Group 1/2/3 rebind, `//@import` diamond dedup, `with ops = ...` tier sub, `process_overrides`, `naga::compact::compact`, `LinkedSpanTable` + `entry_points` `--blame-nan`), `hot_swap_naga_module`, quarantine legacy `{{HOLE}}` in `legacy_holes.rs` (`~120`, `W521`, `--forbid-holes` on `stdlib/`), fix `naga_ir::validate()` `Capabilities` (`naga_ir/mod.rs:56`) | `~+1,100` | `~−480` | **`+620`** | **~25,400** |
| **Wave 2B** *(Hardware Unlocks + Era-1/2 Deletion)* | Migrate `stdlib/post/`, `online_nrc`, `cinema.loft` to `use wgsl` + **Runner hardware fixes:** `StoreOp::Discard`, MSAA `resolve_target`, `R16Float`/`R32Float`/`Rg11b10Ufloat`/`D3` targets, transient target lifetime pool, bindless arrays (`interop.rs:97,225`), push constants (`encode.rs:145`), TLAS/BLAS `Update` refit + `vertex_return`, per-dispatch timestamps, async `MTLLibrary` swap **+ Delete Era-1/2:** `shade_schedule.rs`, `emit/shade_tiles.rs`, `emit/paths.rs`, `defaults.rs`, `check/bsdf.rs`, `naga_ir/bsdf.rs`, `world.rs`, `emit.rs` text emitter + `tpl(...)` + `\u{fdd0}` sentinels (`~−2,100`), deduplicate `naga_capabilities` (`−30`) | `~+550` | `~−2,130` | **`−1,580`** | **~23,820** |
| **Wave 3** *(DAG `\|>` Fusion + Token Multipliers)* | `naga_fuse` (`~430`: pure by-value stages, DAG `let` skip connections, cost cap, `@tile`/`@compute`/`@no_fuse`, `--no-fuse`), grouped `param` structs, `match` + `const` arrays + `if` over `emit`, `struct` returns + `[f; N]`, `v3(...)@Space` / `p3(...)@Space`, `with_normal(n2, bsdf)`, parameterized imported `schedule`s, named args on GPU fns **+ Delete:** retired `legacy_holes.rs` / old `frame_pass` glue (`~−450`) + fold thin `loft-std` wrappers (`~−350`) | `~+1,350` | `~−800` | **`+550`** | **~24,370** |
| **Phase B (Dedicated Core Diet)** *(Separate audited track)* | Audit & shrink the remaining large core crates (`loft-check` 4.8k, `loft-passes` 4.1k, `loft-eval` 3.5k, `loft-cli` 2.4k — also deduplicating `tools/loft-tools` 10.7k vs `loft-cli` 2.4k and unifying `extras/loft-ipc` + `extras/loft-web` interop) toward the `~12k–15k` long-term core target. Optional **`extras/loft-ad`** (`~650` LOC outside `crates/`: strict `C¹` `diff` vs Clarke `pw_diff`/`jacobian_norm`). | `0` in `crates/` | Target `−8k..−10k` | **Audit-gated** | **~14k–16k** |

> **Honesty Callout:** Unlike v2.0's phantom `27.7k → 10.9k` table, this ledger is 100% grounded in measured file sizes on disk. Waves 1–3 deliver the **full `naga::Module` IR Core, `3×–6×` scene/glue token reduction, direct hardware unlocks, and fast hot-reload** while keeping `crates/` flat-to-slightly-down (`~24k` `scc` Code, strictly under the new `25,500` ratchet). Driving core LOC down to `~10k–15k` requires a dedicated Phase B diet of `loft-check`/`loft-eval`/`loft-passes`/`loft-cli` — never fake math or weakened soundness gates.

---

## 5. Hard Verification & Acceptance Gates (Per Wave)

1. **Forensic LOC Ratchet Gate:** `tools/lines.py` tightened to `25,500` in Wave 0 and stepped down with every deletion wave; `crates/` MUST NOT smuggle `extras/` deps unconditionally.
2. **Compile & Hot-Reload Gate:** Warm `loft check` **≤ 15 ms**, cold **≤ 350 ms**; `.wgsl` body-only edit hits `abi_hash` cache (0 `loft-check` reruns) and swaps GPU pipeline asynchronously with zero frame stutter.
3. **Standalone & Linked WGSL Gate:** All leaf `.wgsl` files in `stdlib/` pass raw `naga <file>.wgsl`; all composite `//@import` `.wgsl` files pass `loft wgsl-check` with `--forbid-holes` (0 `{{HOLE}}`s).
4. **Real-GPU Unit & Regression Gate (from Wave 1 onward):** `loft test --gpu` passes on `optics`, `lut`, `grade_aov`, `online_nrc`; `tools/check.sh static`, `out/spark_pairs/` (111/111), and locked `tools/check.sh full` RGBA hashes + p95 frame times pass with zero regressions.
5. **Hardware Performance & Fusion Gate (Wave 3):** Serenity Cinema `grade_aov |> halation |> lut |> optics |> grain` DAG pipeline beats the unfused multi-pass baseline on Apple Silicon Metal p95 frame time (with zero VGPR spills verified via `--no-fuse` A/B comparison), achieves `< 1e-4` L∞ output parity, and delivers `≥ 3×` fewer scene glue tokens.
