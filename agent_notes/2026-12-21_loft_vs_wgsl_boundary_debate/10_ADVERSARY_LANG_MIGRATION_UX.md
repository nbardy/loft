# Adversarial Audit #3: Language Ergonomics, Soundness, Provenance & Migration UX

**Auditor:** Adversary #3 (Language Ergonomics, Soundness & Migration Architect)  
**Target:** [`07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`](./07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md)  
**Date:** 2026-12-21  
**Verdict:** **BLOCK MERGE UNTIL PATCHED.** The `naga::Module` IR core is the right direction, but the spec currently has **7 concrete architectural holes**: (1) a fatal `naga::Span` collision & missing `entry_points` provenance bug across `naga_link` + `naga_fuse`, (2) an unguarded `.loft ↔ .wgsl` soundness boundary that silently breaks `@Space`, Lipschitz, `det`, CPU-eval, and conflates C¹ vs C⁰ auto-diff, (3) an internal contradiction between Gate #3 (100% standalone-valid `.wgsl`) and multi-file WGSL dependencies (`online_nrc.wgsl` tiers + Serenity's 22-file `trace.wgsl` + diamond color helpers), (4) a linear-only `|>` syntax that breaks on Serenity's skip-connection halation, Swapchain `@fragment` sinks, and non-existent `cfg.optics` param structs, (5) `loft spec`/`context` auto-docs still blind to 74.2% of `stdlib/` (`.wgsl`), (6) missing hybrid-sculpting & ABI-vs-body hot-reload contracts (`PHILOSOPHY.md` §3.5), and (7) phantom `−18.2k` LOC deletion accounting in §5 that risks either Era-4 pipeline rot or pressure to weaken Rule 5 soundness gates.

---

## 1. Breaking Diagnostics & Error Provenance (`PHILOSOPHY.md` §4)

`07_LOFT_V2` deletes `\u{fdd0}...\u{fdd1}` sentinels (`crates/loft-emit/src/provenance.rs`, `crates/loft-passes/src/provenance.rs`) and replaces text splicing with `naga_link` + `naga_fuse` + direct `wgpu::ShaderSource::Naga`, **without designing how source spans survive linking, fusion, or runtime NaN blame.**

### Four Concrete Failure Modes Exposed in Today's Code + Spec 07

1. **Multi-Module `naga::Span` Byte-Offset Collision (Silent Corruption):**
   - Today's `crates/loft-emit/src/naga_ir/builder.rs:15-31` uses `SpanTable { islands: Vec<(usize, Span)>, typed: Vec<Span> }`, assuming a single parsed WGSL prefix (`0..base`) followed by synthetic 1-byte spans (`base + idx`).
   - When `naga_link` merges 4 parsed `.wgsl` files (each starting at byte `0..len_i`) and 2 `.loft`-lowered `naga::Module`s (each starting at `0..typed_j`), **all 6 modules have overlapping `naga::Span` ranges.** Copying spans verbatim corrupts every diagnostic and `ExpressionOrigin` silently.
2. **`.wgsl` Files Are Invisible to `loft_ir::Sources`:**
   - `crates/loft-ir/src/lib.rs:21` stores only `.loft` files loaded by `loft_check::source::Graph`. Today `frame_pass.rs:42` reads `.wgsl` files via raw `std::fs::read_to_string` without calling `Sources::add(...)`. `Diag::render(&src)` literally cannot render a `.wgsl` line!
3. **`module.entry_points` Blind Spot in Both Provenance Paths:**
   - Both `crates/loft-passes/src/provenance.rs:39` and `crates/loft-passes/src/shader.rs:185` iterate **only `module.functions.iter()`** and completely ignore `module.entry_points.iter()`.
   - Under `naga_link` + `naga_fuse`, the fused `@compute`/`@fragment` body and WGSL entrypoints live in `module.entry_points[i].function`. Any Naga validation error or `--blame-nan` hit inside a WGSL entrypoint or fused `|>` body produces **zero `ExpressionOrigin` records**!
4. **Raw Rust `Debug` Errors on `ShaderSource::Naga` (`shader.rs:183`):**
   - Look at `crates/loft-passes/src/shader.rs:183`: `naga_module_from_ir` already formats Naga validation failures as `format!("{e:?}")` — dumping raw Rust enum trees instead of source lines — because `WithSpan::emit_to_string(&wgsl)` requires a single concatenated WGSL string that `ShaderSource::Naga` intentionally skips!

### Exact Zero-String-Sentinel Provenance Architecture (`LinkedSpanTable`)

1. **Register Every `.wgsl` File in `Sources` (`crates/loft-ir/src/lib.rs`):**
   - When `naga_reflect` loads `"optics.wgsl"`, register `(canonical_path, utf8_text)` via `sources.add(...) -> u16`. Now every `.loft` AND `.wgsl` byte range is a uniform `loft_ir::Span { file: u16, lo: u32, hi: u32 }`.
2. **Replace `builder.rs::SpanTable` With a Single Arena-Indexed `LinkedSpanTable` (~65 LOC):**
   ```rust
   /// One provenance record in a linked/fused naga::Module.
   /// Every naga::Span in the output module is IrSpan::new(id, id + 1) where id >= 1
   /// indexes `origins[(id - 1) as usize]`. IrSpan::UNDEFINED == no origin.
   #[derive(Clone, Copy, Debug)]
   pub struct SpanOrigin {
       pub span: loft_ir::Span,      // exact byte range in author's .loft OR .wgsl file
       pub call_site: Option<u32>,   // parent SpanOrigin id (e.g. `|>` stage or `pass` call)
   }

   #[derive(Default, Debug)]
   pub struct LinkedSpanTable {
       origins: Vec<SpanOrigin>,
   }

   impl LinkedSpanTable {
       pub fn intern(&mut self, span: loft_ir::Span, call_site: Option<u32>) -> naga::Span {
           if span == loft_ir::Span::NONE { return naga::Span::UNDEFINED; }
           let id = (self.origins.len() as u32) + 1;
           self.origins.push(SpanOrigin { span, call_site });
           naga::Span::new(id, id + 1)
       }
       pub fn chain(&self, ir_span: naga::Span) -> impl Iterator<Item = loft_ir::Span> + '_ {
           let mut cur = ir_span.to_range().and_then(|r| r.start.checked_sub(1));
           std::iter::from_fn(move || {
               let node = self.origins.get(cur?)?;
               cur = node.call_site.map(|id| (id - 1) as usize);
               Some(node.span)
           })
       }
   }
   ```
3. **Span Remapping Rules Through Every IR Transform:**
   - **Parsed `.wgsl` (`file_id`):** On `naga_link` copy, raw Naga byte span `lo..hi` maps directly to `Span { file: file_id, lo: lo as u32, hi: hi as u32 }` → `table.intern(span, pass_call_site)`.
   - **Lowered `.loft` (`LoweredNaga`):** `naga_ir` emits `LinkedSpanTable` directly; `naga_link` re-interns each `SpanOrigin` preserving its `call_site` parent.
   - **`naga_fuse` (`|>`):** Synthesized texture loads/stores carry the pipeline expression's `.loft` span; every inlined/called stage `k` attaches `call_site = Some(stage_k_pipe_span_id)` to its root call and copied expressions.
   - **Per-Entrypoint DCE:** `LinkedSpanTable` indices are opaque immutable IDs inside `naga::Span` — DCE and handle compaction **never invalidate** any span ID!
4. **Actionable Diagnostics & `--blame-nan`:**
   - **Naga Validation Failure:** Walk `err.spans()` → `table.chain(sp)`: primary `Diag.span` points to the exact `.wgsl` or `.loft` expression (e.g., `stdlib/post/lut.wgsl:142:17`), and each `call_site` becomes a `Diag::note(site, "in fused |> stage invoked here")` rendered via `Diag::render(&sources)` — **never `format!("{e:?}")`**.
   - **Runtime `--blame-nan`:** Run a tiny optional Naga-IR instrumentation pass **post-link, post-fuse, post-DCE** over both `module.functions` **and** `module.entry_points`. Before storing/returning any float expression with non-undefined `ir_span` (ID `id`), emit `if (any(isNan(v))) { atomicMin(&loft_nan_blame[0], id); }`. Readback decodes `id` directly via `LinkedSpanTable::chain` to the exact `.loft`/`.wgsl` line + fusion stack in **O(1)** (eliminating the fragile `(function_idx, expr_idx)` `ExpressionOrigin` table entirely!).

---

## 2. Breaking Soundness Across the `.loft ↔ .wgsl` Boundary (`PHILOSOPHY.md` §6 Rule 5)

Spec 07 §3.A makes reflected `.wgsl` functions directly callable from `.loft` GPU functions (`opt::opendrt_display(...)`), and §3.D.4 proposes `naga_ad` for `diff(opt::opendrt_display)` and `diff(lut::tetra_sample)`. **Without an explicit soundness barrier, this punches 5 distinct holes in `PHILOSOPHY.md` §6 Rule 5:**

| Loft Soundness Invariant | Exact Hole Opened by Spec 07 | Concrete Failure Mechanism (Verified in `crates/`) |
|---|---|---|
| **1. `@Space` Affine Types & Dimensions** | WGSL has only untyped `vec3f`/`f32`. | `check.rs:1576-1579` has special coercion paths between `VecN(3)` and `Geo(_, Space::Var)`. If reflected WGSL functions accept or infer spatial/dimensioned types, a point `p3@World`, normal `n3@Local`, or `meters` scalar can silently cross without transform or covector transpose. |
| **2. Lipschitz & Interval Soundness (`lip.rs`)** | Calling `use wgsl` inside `kind` `trace(p)` / `visible` / `surface`. | `eval.rs:297-299` rejects `f.raw.is_some()` with `E405`. Even inside `unproved { ... }`, `eval.rs:687` STILL runs `Eval<Iv>` to derive the world AABB! If someone tries to "make WGSL work in SDFs" by defaulting `L = 1` or skipping the call, sphere-tracing silently punches holes; if unhandled, it crashes late in `loft-eval` instead of clean `loft-check`. |
| **3. Forward-Mode AD (`ad.rs` vs `naga_ad`)** | **C¹ vs C⁰ semantic contradiction + phase-ordering crash.** | `ad.rs` runs **pre-typecheck on AST** (`loft-passes/src/lib.rs:51`) and strictly rejects `max`/`clamp`/`select`/`if`/`floor` as `E307` C⁰ kinks (`ad.rs:259`). Yet Spec 07 cites `diff(opt::opendrt_display)` (uses `max`, `if m <= 0.0`, `clamp` at `optics.wgsl:31-42`) and `diff(lut::tetra_sample)` (uses 6 simplex `if` branches, `floor`, `fract`, `unpack2x16float`, storage array lookup)! Silently differentiating kinks/discontinuities under the same `diff(...)` name violates `PHILOSOPHY.md` §3 (*Truth*) and §6 Rule 5. |
| **4. `det` Determinism (`E504`)** | Reflected WGSL helper hiding non-det GPU ops. | Today `check.rs:1615-1653` checks `.loft` `law`/`kernel` bodies for `f32` atomics & `subgroup_add(f32)`, while `frame_pass.rs:344-357` checks `det_caps` & `naga_reads_frame_clock`. A reflected WGSL function called from a `det law` or `det kernel` could smuggle `enable f16;`, `subgroupAdd(f32)`, `atomic<f32>`, `dpdx`/`dpdy`, or a `var<private>`/`FrameUniform` clock read unless checked transitively at `naga_reflect` time! |
| **5. Stage-0 `build` / `scan` / CPU Twin (`trace-check`)** | Reflected WGSL functions have no CPU evaluator. | `loft-eval` (`eval.rs:297`) and `tools/loft-verify/src/trace.rs` execute `.loft` on CPU. Calling a `use wgsl` function inside `build`, `scan`, or a CPU-replayed `law` must be caught statically in `loft-check` (`E403`), not crash mid-eval or silently diverge from the GPU twin! |

### Mandatory `WgslFnProfile` Purity, Stage & Soundness Contract (Inferred in `naga_reflect`)

When `naga_reflect` parses a `.wgsl` module with Naga, it **mechanically derives** a `WgslFnProfile` for every function from its reachable call graph (zero author annotations to lie about!):

```rust
pub struct WgslFnProfile {
    pub stage: StageClass,          // Always GpuOnly (E403 in build/comptime/scan/CPU-twin)
    pub purity: WgslPurity,         // Pure | ReadsBindings(BitSet) | SideEffecting
    pub det: Determinism,           // Det iff 0 NONDET_FEATURES, 0 f32 atomics/subgroups, 0 dpdx/dpdy, 0 clock/private-mut
    pub ad: AdClass,                // SmoothC1 | PiecewiseC0 | NonDiff (bitcast/atomic/side-effects)
    pub features: GpuFeatures,      // Exact required features (F16, SUBGROUPS, FLOAT32_ATOMICS, ...)
}
```

**Hard Typechecker Rules Enforced by `loft-check`:**
1. **Space & Dimension Wall (`E104`/`E105`):** Reflected `.wgsl` signatures ONLY expose spaceless, dimensionless types (`f`, `u`, `i`, `bool`, `v2`, `v3`, `v4`, reflected `wgsl::Struct`, `[T; N]`). Passing `p3@S`, `v3@S`, `n3@S`, `d3@S`, `frame@S`, or dimensioned scalars is a hard error until explicitly unwrapped (`coords(p)`).
2. **Stage & Twin Wall (`E403`):** Calling any `use wgsl` fn from `build`, `comptime`, `scan`, or a CPU-twin-checked `law` is rejected in `loft-check` with `E403`.
3. **Geometry / Lipschitz Wall (`E211`/`E405`):** Calling any `use wgsl` fn inside `trace`, `visible`, `surface`, or `bound` is rejected in `loft-check` **unless** the `kind` is explicitly marked `unproved` **and** provides an authored `bound` query (never silently assumes `L = 1` or skips AABB derivation!). Allowed freely in `material`, `@lobe`, `kernel`, `pass`, and `|>` stages.
4. **Purity & Determinism Wall (`E504`):**
   - Calling a `SideEffecting` WGSL fn (writes globals/storage/atomics/barriers) from a pure `.loft` expression (`material`, `fn`, `|>` pointwise stage) is a hard error; only `kernel`/`pass` entrypoints may invoke side-effecting WGSL.
   - Calling a `NonDet` WGSL fn (or one whose `features` intersect `NONDET_FEATURES`) from a `det` `law`, `det` `kernel`, or `det` `pass` is a hard `E504`.
5. **Honest Dual-Mode Auto-Diff (`diff` vs `pw_diff`):**
   - `diff(f, x)` preserves Loft's strict **C¹-smooth** contract (`SmoothC1` only — rejects `max`/`clamp`/`if`/`floor`/`unpack2x16float` in BOTH `.loft` and `.wgsl`).
   - Add **`pw_diff(f, x)`** (explicitly *piecewise-smooth / almost-everywhere directional Jacobian*, Wave 4 `naga_ad`) for `PiecewiseC0` functions like `opt::opendrt` and `lut::tetra_sample` (`d(floor)=0`, `d(fract)=1`, active-branch derivative on `if`/`select`/`max`/`clamp`, linear derivative through `unpack2x16float`). Never silently conflate piecewise subderivatives with certified C¹ `diff`!

---

## 3. Stress-Testing `use wgsl` + `|>` Against Real Scenes (`online_nrc.loft` & `cinema.loft`)

Spec 07's toy 5-line post example hides **five severe real-world breakages** exposed immediately when porting `stdlib/lighting/online_nrc.loft` and `scenes/serenity_studies/cinema_looks/cinema.loft`.

### Breakage 1: `online_nrc.wgsl` Hardware Tiers Cannot Exist in "100% Standalone-Valid WGSL" Without Link-Time Backend Swapping
Look at `stdlib/lighting/online_nrc.wgsl:11, 70, 77, 94-118`:
- Fast tier requires: `enable f16;`, `array<atomic<f32>>`, `@builtin(subgroup_invocation_id) sg_id: u32`, `subgroupAdd(f16(...))`, and `array<f32, 8192>` (32 KiB shmem).
- Portable tier requires: **no** `enable f16;` (which fails Naga parsing under portable `Capabilities`!), `array<atomic<i32>>` (fixed-point `* 65536.0`), **no** `sg_id` builtin parameter, and `array<f32, 2048>` (8 KiB shmem).
- **WGSL `override` CANNOT express type-changing atomics (`atomic<f32>` vs `atomic<i32>`), conditional `enable f16;`, or conditional `@builtin(subgroup_invocation_id)`!**
- **Fix (Link-Time Backend Module Override in `naga_link` + WGSL `override`):**
  - Keep `nrc_ops_portable.wgsl` (25 LOC, 100% standalone-valid) and `nrc_ops_fast.wgsl` (30 LOC, 100% standalone-valid with `enable f16; enable subgroups;`).
  - `online_nrc.wgsl` imports `nrc_ops_portable.wgsl` as its default backend (`//@import "nrc_ops_portable.wgsl" as ops`), and `use wgsl ... with ops = nrc_ops_fast` tells `naga_link` to substitute the `ops` module symbols + bindings in IR! (And note: `nrc_grad` takes `sg_id` inside `ops::reduce_loss` or uses a 5-line entrypoint shim in `nrc_ops_fast.wgsl`!)

#### Real Before/After: `stdlib/lighting/online_nrc.loft` (155 LOC → 42 LOC, **~5.8× fewer tokens**)

**Before (excerpt of `stdlib/lighting/online_nrc.loft:52-86` — repeated 6× across 155 lines):**
```loft
pass nrc_grad nondet(max_rel: 2e-2, psnr_min: 38.0) reads [FrameUniform, NrcHash, NrcMlp, NrcQueue, NrcArgs] writes [NrcGrad] {
  tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB) {
    dispatch("online_nrc.wgsl", "nrc_grad", indirect(NrcArgs, offset: 0u),
      fast_enable: "enable f16;\n", grad_scalar: "f32", wg_words: 8192,
      acc_grad: "atomicAdd(&{{GRAD_WR}}[idx], clamp(val, -2.0, 2.0));", /* ... 6 more raw WGSL strings ... */
      hash_rd: "NrcHash", mlp_rd: "NrcMlp", queue_rd: "NrcQueue", args_rd: "NrcArgs",
      stats_rd: "UnusedStatsRd", hist_rd: "UnusedHistRd", out_rd: "UnusedOutRd",
      hash_wr: "UnusedHashWr", mlp_wr: "UnusedMlpWr", m_wr: "UnusedMWr", v_wr: "UnusedVWr",
      grad_wr: "NrcGrad", args_wr: "UnusedArgsWr", stats_wr: "UnusedStatsWr",
      hist_wr: "UnusedHistWr", out_wr: "UnusedOutWr")
  }
  tier default { /* ... exact same 16 dummy stubs + 8 WGSL strings repeated again ... */ }
}
```

**After (Proposed Patched Loft v2 — zero `{{HOLE}}`s, zero `Unused*` stubs, zero duplicated `struct NrcSample`):**
```loft
use wgsl "nrc_ops_portable.wgsl" as ops_p
use wgsl "nrc_ops_fast.wgsl" as ops_f
use wgsl "online_nrc.wgsl" with ops = ops_p as nrc_p
use wgsl "online_nrc.wgsl" with ops = ops_f as nrc_f   # linked with f16/subgroups/atomic<f32>

pub schedule online_nrc(sources, history_tgt, out_tgt, steps = 4) {
  # NrcSample reflected directly from online_nrc.wgsl — zero duplicate struct or stride mismatch!
  table(NrcHash, row: f, capacity: 8192);  table(NrcMlp, row: f, capacity: 544)
  table(NrcAdamM, row: f, capacity: 8736); table(NrcAdamV, row: f, capacity: 8736)
  table(NrcGrad, row: f, capacity: 8737);  table(NrcQueue, row: nrc_p::NrcSample, capacity: 1024)
  table(NrcArgs, row: u, capacity: 16);    table(NrcStats, row: f, capacity: 64)

  pass nrc_init on load = nrc_p::nrc_init(64,
    hash_wr: NrcHash, mlp_wr: NrcMlp, m_wr: NrcAdamM, v_wr: NrcAdamV,
    grad_wr: NrcGrad, args_wr: NrcArgs, stats_wr: NrcStats)
  sources(NrcQueue, NrcArgs)
  repeat steps as step {
    pass nrc_grad nondet(max_rel: 2e-2, psnr_min: 38.0) {
      tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB) =
        nrc_f::nrc_grad(indirect(NrcArgs, offset: 0u), override { WG_WORDS: 8192u },
          hash_rd: NrcHash, mlp_rd: NrcMlp, queue_rd: NrcQueue, args_rd: NrcArgs, grad_wr: NrcGrad)
      tier default =
        nrc_p::nrc_grad(indirect(NrcArgs, offset: 0u), override { WG_WORDS: 2048u },
          hash_rd: NrcHash, mlp_rd: NrcMlp, queue_rd: NrcQueue, args_rd: NrcArgs, grad_wr: NrcGrad)
    }
    pass nrc_adam nondet(max_rel: 2e-2, psnr_min: 38.0) {
      tier requires(f16, subgroups, float32_atomics, shmem: 32 KiB) =
        nrc_f::nrc_adam(indirect(NrcArgs, offset: 16u), override { WG_WORDS: 8192u },
          args_rd: NrcArgs, hash_wr: NrcHash, mlp_wr: NrcMlp, m_wr: NrcAdamM, v_wr: NrcAdamV, grad_wr: NrcGrad, stats_wr: NrcStats)
      tier default =
        nrc_p::nrc_adam(indirect(NrcArgs, offset: 16u), override { WG_WORDS: 2048u },
          args_rd: NrcArgs, hash_wr: NrcHash, mlp_wr: NrcMlp, m_wr: NrcAdamM, v_wr: NrcAdamV, grad_wr: NrcGrad, stats_wr: NrcStats)
    }
  }
  # Reads/writes inferred directly from Naga entrypoint binding access (read vs read_write)!
  pass nrc_blend = nrc_p::nrc_blend(out_tgt, hash_rd: NrcHash, mlp_rd: NrcMlp, hist_rd: history_tgt, stats_rd: NrcStats, out_wr: out_tgt)
  pass nrc_store = nrc_p::nrc_store(history_tgt, out_rd: out_tgt, hist_wr: history_tgt)
}
```
*Notice two bonus ergonomic wins shown above:* (1) **`reads [...] writes [...]` becomes optional/inferred** on `use wgsl` passes because Naga already knows each bound global's `StorageAccess` / `ImageClass` (and still validates explicit `reads`/`writes` if authored!), and (2) **`override { ... }`** lowers directly through Naga's built-in `naga::back::pipeline_constants::process_overrides` (~40 LOC)!

---

### Breakage 2: Compile-Time Specialization Constants (`override`) Are Missing From Spec 07
Look at `scenes/serenity_studies/cinema_looks/cinema.loft:18-37` (`layer: 5..0`), `cinema.loft:72, 95` (`sign: "-1."` vs `"1."`), and `lut.wgsl` (`LUT_SIZE = 33`).
- Spec 07 has **no syntax** to pass compile-time constants into WGSL `override` declarations!
- Without `override { LAYER: 5u }` / `override { SIGN: -1.0 }` (resolved by `naga::back::pipeline_constants::process_overrides` before `naga_fuse` & `ShaderSource::Naga`), authors are forced either back into `{{LAYER}}` string holes or into dynamic uniforms that defeat loop unrolling and workgroup-array sizing.

---

### Breakage 3: Gate #3 ("Raw `naga <file>.wgsl`") Contradicts Diamond WGSL Imports & Serenity's 22-Module `trace.wgsl`
Look at `stdlib/post/cinema_looks.wgsl:26, 56` (`cinema_srgb_to_linear`, `cinema_luma`) vs `stdlib/post/optics.wgsl:10, 21` (`optics_srgb_decode`, `optics_luma`) vs `scenes/serenity_studies/cinema_looks/cinema.loft:47-61` (`trace.wgsl` injecting **22 `.wgsl` files**):
- Spec 07 §3.B says `naga_link` merges *"transitive callee `naga::Module`s"*, while Gate #3 insists **every `.wgsl` file passes raw `naga <file>.wgsl` with 0 errors and zero preprocessor directives**.
- **Those two requirements are mutually impossible for WGSL-to-WGSL calls!** Standard WGSL has no `import` statement; if `optics.wgsl` calls `color_math::srgb_to_linear(...)`, raw `naga optics.wgsl` fails with undeclared identifier.
- **Exact Resolution (Two-Tier WGSL Contract + Comment-Safe `//@import` / WESL-Ready Linker):**
  1. **Leaf libraries** (zero external WGSL callees, e.g., `color_math.wgsl`, `pmj02.wgsl`) pass raw `naga <file>.wgsl`.
  2. **Composite libraries** (`optics.wgsl`, `lut.wgsl`, `cinema_looks.wgsl`, Serenity `trace.wgsl`) declare dependencies via a single structured directive at top-of-file:
     ```wgsl
     //@import "color_math.wgsl" as cm
     ```
     Resolved **in `naga_link` via canonical-path deduplication** (topological sort by canonical path → parsed once → linked once into the merged `naga::Module` → mangled by canonical module hash). When both `lut.wgsl` and `optics.wgsl` `//@import "color_math.wgsl" as cm`, diamond dedup emits **exactly one** `cm__srgb_to_linear`!
  3. Update Gate #3 to: *Leaf `.wgsl` passes raw `naga`; composite `.wgsl` with `//@import` passes `loft wgsl-check` (0 errors, zero `{{HOLE}}`s).*

---

### Breakage 4: Linear `|>` Fails on `cinema.loft` / `display.wgsl` (Skip Connections, Swapchain `@fragment`, Non-Existent `cfg.optics`, Pointwise Proof Holes)
Look at `scenes/serenity_studies/cinema_looks/display.wgsl:22-64` and `cinema.loft:66-109`:
1. **`cfg.grade` / `cfg.optics` doesn't exist!** Today `display.wgsl` abuses `Lens[21].xyzw` and `Lens[22].xyzw` because Loft lacks grouped `param` structs!
2. **Skip-connection DAG, not a linear pipe:** `display.wgsl:52` computes `halo = optics_halation_tint(sampleHalation(ip), ...)` (an 8-tap neighborhood read of `Developed`), then passes **both** `c` (sharp `Developed`) **and** `halo` into `cinema_apply_print_look(c, halo, ...)`!
3. **Swapchain MUST be `@fragment`, not `@compute`:** `Swapchain` (`bgra8unorm-srgb`) cannot be a compute `texture_storage_2d` on Metal/WebGPU. `naga_fuse` MUST lower to fullscreen `@fragment` whenever the sink is `Swapchain` (or MSAA/blended), and `@compute` for storage targets.
4. **Spec 07's pointwise proof is leaky:** Checking "no `ImageLoad` at non-`coord` offsets" misses: (a) `ImageSample` bilinear taps, (b) `Storage` buffer neighbor indexing (`Paths[(y+1)*w + x]`), (c) `dpdx`/`dpdy`/`fwidth` in compute, (d) side-effecting `StorageAccess::STORE` writes, and (e) multi-consumer / persistent targets that cannot be elided.
   - **Structural Fix:** Make pointwiseness **type-enforced**! A fusable pointwise stage takes the upstream pixel **by value** (`fn(c: v3, coord: u2, ...) -> v3` — it literally does not receive the upstream `texture_2d` handle, so it *cannot* tap neighbor pixels!), plus Naga IR verifies zero `WorkGroup`/`Barrier`/`Atomic`/`STORE`/`ImageStore` (and zero `Derivative` for `@compute`). Neighborhood stages take `tex2d` explicitly, triggering an automatic transient target ONLY when consumed!

#### Real Before/After: `scenes/serenity_studies/cinema_looks/cinema.loft` + `display.wgsl`

**Before (`cinema.loft:18-38, 66-109` + `fitted_scene.loft:58-68`):**
- 6 copy-pasted `refit_5..refit_0` passes (`layer: 5..0`), 22 manual `{{HOLE}}` paths on `trace_mesh`, duplicated `print_a`/`print_b` + `intake_a`/`intake_b` (`sign: "-1."` vs `"1."`), and `display.wgsl` splicing 4 files + packing 8 look knobs into `Lens[21..22]`.

**After (Proposed Patched Loft v2 — grouped `param`s, `override`, `build for`, DAG `|>` fusion into `@fragment Swapchain`):**
```loft
use wgsl "../../orbital_burn/fitted-refit.wgsl" as refit
use wgsl "../../orbital_burn/fitted-bore.wgsl"  as bore
use wgsl "../../../stdlib/post/grade_aov.wgsl"  as grade
use wgsl "../../../stdlib/post/lut.wgsl"        as lut
use wgsl "../../../stdlib/post/optics.wgsl"     as opt
use wgsl "../../../stdlib/post/cinema_looks.wgsl" as looks

# Grouped live-tweakable params (hot-updated via --live look.exposure=0.3 / POST /param, 0 recompile!)
param look: LookCfg = LookCfg {
  exposure: 0.15 in -4.0..4.0, contrast: 1.18 in 0.5..2.5,
  halo_gain: 0.35 in 0.0..2.0, lut_mix: 0.85 in 0.0..1.0, grain: 0.02 in 0.0..0.2,
}

schedule posed_mesh(rows) {
  table(Tree, row: Block, capacity: rows)
  const LAYER_GROUPS: [u; 6] = [1u, 32u, 136u, 14u, 1u, 1u]
  build for i in 0..6 {
    pass refit_layer = refit::refit(LAYER_GROUPS[i], override { LAYER: 5u - i },
      Lens: Lens, Vessel: Vessel, Vertices: Vertices, Gear: Gear, Tree: Tree)
  }
}

schedule print_scene(plate_a, plate_b) {
  forward_film(plate_a, plate_b, SceneDepth, Lens, Developed)
  # Non-linear DAG with skip-connection:
  #   1) `halo` takes `Developed` by texture handle -> auto neighborhood pass into transient target
  #   2) Downstream pointwise chain takes pixel `c: v3` by value + read-only `halo` + live `look.*` params
  #      -> auto-fused by naga_fuse into ONE fullscreen @fragment pass writing Swapchain!
  let halo = Developed |> looks::sample_halation(look.halo_gain)
  Swapchain <= Developed
      |> looks::add_halation(halo)                       # pointwise ┐
      |> lut::apply_3d(LutHeader, LutNodes, look.lut_mix)# pointwise ├─ FUSED into 1 @fragment dispatch!
      |> opt::opendrt(100.0, look.contrast)              # pointwise │  (live `look.*` read from @group(0) @binding(1))
      |> opt::grain_dither(look.grain)                   # pointwise ┘
}
```

---

## 4. Missing High-Leverage `.loft` Ergonomics & Migration Traps

1. **Grouped `param` Structs (`param look: LookCfg = ...`, ~75 LOC):** Spec 07 uses `cfg.grade` / `cfg.optics` in §3.C without ever adding `param` structs to §4! Flattening leaf fields into the existing `@group(0) @binding(1)` uniform slots enables `--live look.contrast=1.3` and kills `Lens[21].xyzw` raw-table hacks across Serenity and post pipelines.
2. **Named & Default Arguments on GPU `fn`s & Reflected WGSL Helpers (~20 LOC):** `crates/loft-check/src/check.rs:1388-1394` currently rejects named args on non-`comptime` functions (`E405`). Lifting this purely compile-time check lets authors write `opt::opendrt(lin: c, peak_nits: 100.0, contrast: 1.2)` — killing positional-swap bugs with zero runtime cost.
3. **Struct Destructuring (`let { base, metal } = grade::demix(rho, f0)` or `let Pair { a, b } = ...`, ~35 LOC):** Makes Wave 3's GPU `struct` returns actually ergonomic without adding a separate `Ty::Tuple` variant across every match arm under `wildcard_enum_match_arm = "deny"`.
4. **`loft spec` / `loft context` Is Blind to 74.2% of `stdlib/` (`crates/loft-cli/src/context.rs:14-24, 217-225`):**
   - Today `SPEC_CARDS` are 8 hand-written static `.md` files (already at risk of drifting from v2!), and `catalog()` only parses `.loft` files — ignoring all 361 `.wgsl` files in `stdlib/`!
   - Wire `naga_reflect` into `loft context` / `loft spec --stdlib` (~60 LOC) so every `stdlib/**/*.wgsl` exports its exact reflected `struct` layouts (with byte strides), pure `fn` signatures (`WgslFnProfile`), `override` constants, and entrypoint resource ports directly from code (`PHILOSOPHY.md` §4).
5. **Hybrid Sculpting & `≤ 20 ms` Hot-Reload Mechanics (`PHILOSOPHY.md` §3.5):**
   - **ABI-Hash vs Body-Hash Split:** Spec 07 promises `≤ 20 ms` WGSL hot-reload (`POST /reload`), but never defines the invalidation rule. `naga_reflect` must compute **two** BLAKE3 hashes per `.wgsl` file: `abi_hash` (public structs, fn signatures, `override`s, entrypoint ports, `WgslFnProfile`) and `body_hash` (full IR). When `abi_hash` is unchanged on edit, `POST /reload` bypasses `loft-check`, stage-0 `build`, and Lipschitz derivation — re-running only `parse_wgsl → naga_link → naga_fuse → PipelineCache` (`< 20 ms`). When `abi_hash` changes, it escalates cleanly to full `.loft` re-check.
   - **Partial-Region Binary Upload (`POST /table/:name?offset=...`) + 3D `VolField`:** For §3.5 interactive sculpting, uploading a 16³ brush brick shouldn't re-upload a whole 64 MiB volume or trigger a shader rebuild; extend binary `POST /table` with byte-offset patching + `on dirty(SculptVol)` trigger propagation.
6. **CRITICAL MIGRATION TRAP — Era-4 Pipeline Rot & Phantom LOC Accounting in §5:**
   - **Contradiction between Invariant 5 and Wave 2:** Wave 2 claims `−6,950 LOC` deletions (deleting Era-1 engines + Era-2 `emit.rs` + `{{HOLE}}` splicing) while Invariant 5 promises zero blackout across 168k LOC of `stdlib/` + `scenes/`. Today `scenes/orbital_burn/` and `scenes/serenity_studies/` have dozens of `{{HOLE}}` passes! Keeping full `frame_pass.rs` + `emit.rs` alive creates **Era 4** (four parallel shader pipelines).
   - **Phantom LOC Math in §5 (Verified Against `05_CONSENSUS` Measurements):**
     - Baseline `27,667 LOC` **already excludes tests** (`05_CONSENSUS` §1). Moving inline tests out of `crates/` removes **0 LOC** from `27,667`.
     - Wave 1 claims `−2,980 LOC` for `kernel_units.rs` (112) + `refine.rs` (177, still live at `loft-passes/src/lib.rs:64`!) + `lower_vertex_fragment_module` (110) + `loft-native` (578, still called across `loft-cli`) = at most **`~−977 LOC`**, **3× smaller** than claimed!
     - Wave 3 claims **`−8,300 LOC`** from *"merging crates into `loft-lang` and relocating `loft-verify` twins"* — merging crates deletes ~200 LOC of `lib.rs` glue (not 8,300 LOC!), and `tools/loft-verify/` is **already outside `crates/`**!
   - **Fix:** Quarantine legacy `{{HOLE}}` string expansion into ONE tiny **`legacy_holes.rs` (~120 LOC)** emitting `W521` warnings (and blocked in `stdlib/` via `--forbid-holes`), feeding its expanded WGSL straight into the **same `naga_link` + `ShaderSource::Naga` backend** so Era-2 `emit.rs` (~2,200 LOC) and `\u{fdd0}` sentinels still die in Wave 2! Replace §5's phantom numbers with an audited, file-by-file deletion manifest before locking Wave 1–3 LOC gates (otherwise the impossible `−8,300` Wave-3 gate will either stall execution or pressure future agents into cutting soundness checks!).

---

## 5. Concrete Patch List for `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`

Apply these **8 exact patches** before starting Wave 1:

1. **[Diagnostics — §3.B & §3.C]:** Add `LinkedSpanTable` (`Vec<SpanOrigin { span, call_site }>`) + `Sources::add` for `.wgsl` files; iterate both `module.functions` **and** `module.entry_points`; replace `format!("{e:?}")` at `shader.rs:183` with `Diag::render(&sources)` + `call_site` notes; implement `--blame-nan` via post-fuse Naga-IR `atomicMin` on `SpanOrigin` IDs.
2. **[Soundness — New §3.E `WgslFnProfile`]:** Specify mechanical per-function Naga reflection of `(GpuOnly, purity, det, SmoothC1|PiecewiseC0|NonDiff, GpuFeatures)`. Enforce hard `loft-check` walls: spaceless/dimensionless boundary (`E104`), `E403` in `build`/`scan`/CPU-twin, `E211`/`E405` in proved `trace`/`visible`/`surface`/`bound` (require explicit `unproved` + authored `bound`), and `E504` on `NonDet` calls from `det` contexts.
3. **[Auto-Diff Honesty — §3.D.4]:** Split strict C¹ `diff(f, x)` from explicit piecewise-smooth **`pw_diff(f, x)`** (`naga_ad`, Wave 4) for `PiecewiseC0` WGSL/Loft functions (`optics_opendrt`, `lut::tetra_sample`), eliminating the C¹/C⁰ soundness contradiction.
4. **[Tiers & Specialization — §3.A & §3.B]:** Add **link-time backend module substitution** (`use wgsl "online_nrc.wgsl" with ops = ops_f as nrc_f`) and **compile-time WGSL `override` binding** (`override { LAYER: 5u, WG_WORDS: 8192u }`, lowered via `naga::back::pipeline_constants::process_overrides`) so `online_nrc` tiers and Serenity's `refit`/`bore` need zero `{{HOLE}}`s.
5. **[WGSL Imports & Gate #3 — §3.A & §6 Gate 3]:** Resolve the standalone-`naga` vs multi-file WGSL contradiction by formalizing `//@import "rel.wgsl" as alias` with canonical-path diamond dedup in `naga_link`, and revising Gate #3 to: *leaf `.wgsl` passes raw `naga`; composite `.wgsl` passes `loft wgsl-check` (0 `{{HOLE}}`s)*.
6. **[DAG `|>` Fusion & Sinks — §3.C]:** Upgrade linear `|>` to a **DAG with `let` bindings** (for skip-connections like `c + halo`), make pointwiseness **type-enforced** (by-value `pixel: v3` input vs explicit `tex2d` handle + Naga read-only/no-barrier/no-atomic/no-`dpdx` check), infer `reads`/`writes` on `use wgsl` passes, and define the `@fragment` (Swapchain/MSAA/blend) vs `@compute` (storage target) sink lowering rule.
7. **[Missing Core UX & Hot-Reload — §4 & §1 Gate 1]:** Add **grouped `param` structs** (`param look: LookCfg = ...`), **named/default args on GPU & reflected WGSL fns** (lifting `check.rs:1388`), **struct destructuring**, **`naga_reflect` integration in `loft context`/`spec`**, **offset-based binary `POST /table`** (hybrid sculpting §3.5), and the **`abi_hash` vs `body_hash`** split in `naga_reflect` to make `≤ 20 ms` WGSL hot-reload mechanically guaranteed.
8. **[Anti-Era-4 Sunset & Honest LOC Audit — §5]:** Quarantine legacy `{{HOLE}}` expansion into a single `~120 LOC` `legacy_holes.rs` (`W521` warning, `--forbid-holes` on `stdlib/`, sunset in Wave 3) routed through `naga_link`, and **replace §5's phantom `−2,980` / `−8,300` LOC rows** with a real file-by-file deletion manifest verified against `tools/lines.py`.
