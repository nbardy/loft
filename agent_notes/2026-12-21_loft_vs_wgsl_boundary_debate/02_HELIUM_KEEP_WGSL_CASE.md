# Round 1 — Keep Raw WGSL; Fix the Seam, Not the Language

**Debater #2:** Gemini Helium (Raw-WGSL Escape-Hatch & 10k-Core Purist)  
**Stance:** Against porting `optics.wgsl`, `lut.wgsl`, `grade_aov.wgsl`, or compute kernels into `.loft`.  
**Constraint:** Zero edits to `crates/`, `.loft`, or `.wgsl` files.

---

## Verdict in One Paragraph

Porting `stdlib/post/` or heavy compute kernels from WGSL into `.loft` is a trap. It trades a mature, hardware-native, Naga-validated shading language that LLMs already know cold for a bespoke second compiler bolted onto a Rust core that is **already 2.77× over its own ~10k LOC budget** (`27,667 LOC` in `crates/*/src/`, excluding tests). Your frustration during look-dev is real, but you are misdiagnosing the culprit: **the problem is not that `stdlib/` is 74.2% WGSL — it is that the Loft↔WGSL seam is currently held together with `{{HOLE}}` string macros, hand-mirrored structs, magic `SrcTex` names, and 16-entry `Unused*Rd` binding stubs.** Fix the seam (tiny, additive, shrinks Rust), and keep WGSL for GPU math.

---

## 1. Why 74.2% of `stdlib/` Is WGSL — Hardware Reality, Not an Accident

The measured split in this repo is not technical debt waiting to be "cleaned up into Loft":

| Layer | `.wgsl` LOC | `.loft` LOC | Reality |
| --- | ---: | ---: | --- |
| `stdlib/` | **51,241 (74.2%, 361 files, ~587k tok)** | 16,354 (23.7%, 247 files, ~192k tok) | Shaders, denoisers, LUTs, NRC, optics |
| `stdlib/post/` | **1,880 (91.7%, 12 files, ~20.1k tok)** | 170 (8.3%, 5 files, ~1.8k tok) | Pure color/optics math & pass wiring |
| `scenes/` | **59,575 (58.9%, 422 files, ~699k tok)** | 41,505 (41.1%, 384 files, ~578k tok) | Scene-specific shading + Loft orchestration |
| Combined | **110,816 (65.2%)** | 57,859 (34.0%) | Roughly 2:1 GPU kernel vs meta-program |

Your own founding rule in [PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md) §1 and §4 got this right on day one:
- §1: *"The escape hatch is the normal path. Every level can be written directly: a maths expression, a WGSL function, a draw with its own shader, a compute pass, a whole pass list."*
- §4: *"WGSL is what Loft compiles to and the escape hatch for what only the hardware can say."*

Inspect the actual files we supposedly want to "port to Loft":

1. **[lut.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/lut.wgsl) (326 LOC):** `pack2x16float`/`unpack2x16float`, `bitcast<u32>`, `arrayLength(&Lut3dNodes)`, `textureDimensions(SrcTex)`, `textureLoad(SrcTex, px, 0)`, four 3×3 gamut/OKLab matrices (`OKLAB_FROM_SRGB`, `OKLAB_FROM_LMS`, `AP1_FROM_REC709`, `DWG_FROM_REC709`), four `switch`-based C0/C1 log shapers (`ACEScct`, `DaVinci Intermediate`, `Cineon Log`, `AgX Log2`), and a 6-branch Sakamoto tetrahedral lookup.
2. **[online_nrc.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/lighting/online_nrc.wgsl) (470 LOC):** `enable f16;`, tier-swapped `atomic<f32>` vs fixed-point `atomic<i32>` (scale 65536), `subgroupAdd(f16(...))`, `@builtin(subgroup_invocation_id)`, `var<workgroup> nrc_wg_scratch: array<f32, 8192>`, `workgroupBarrier()`, `textureStore(..., rgba16float)`, indirect dispatches (`NrcArgs`), and ping-pong temporal buffers.
3. **[atrous_split.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/render/atrous_split.wgsl) (128 LOC):** Multi-render-target `SplitFilm` (`@location(0)` + `@location(1)`), `bitcast<u32>(f.w)` sample counts, 5×5 variance-guided edge-stopping wavelets, and mip-pyramid texture loads.
4. **[optics.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.loft) (43 LOC) vs [optics.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.wgsl) (217 LOC):** This one is a smoking gun. `optics.loft` **already tried to expose DRTs in `.loft` — and had to fall back to inline `wgsl(c: rgb) -> rgb { ... }` bodies anyway**, because `.loft` lacks `mat3x3`, `select`, `bitcast<vec2u>`, `switch`, and bitwise vector hashes. Worse, it immediately drifted from `optics.wgsl`:
   - `optics.loft` hardcodes `p = 1.25` and `sat = 1.1571429` (`vec3<f32>`, `mat3x3<f32>`, `clamp`), dropping the `peak_nits`, `contrast`, and `punch` parameters.
   - `optics.wgsl` parameterizes all three and uses shorter WGSL idioms (`vec3f`, `mat3x3f`, `saturate`).
   - Out of 10 optical functions in `optics.wgsl` (grain, halation annular weights, Jimenez knee, TPDF dither, gate weave, sRGB piecewise encode/decode, luma), `optics.loft` only copied 2 — and even those 2 aren't pure `.loft`.

Loft exists for the **meta** layer ([PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md) §6.1): `kind` row tables, stage-0 `build`/`emit`, `@Space` affine checks, interval/Lipschitz bounds, forward-mode AD, `writes` ownership, deterministic motion laws, and declarative pass graphs. Forcing textures, bitpacking, atomics, subgroups, barriers, color matrices, and neural backprop into `.loft` does not make Loft cleaner — it forces the DSL to swallow all of WebGPU while losing the exact properties that made `.loft` special.

---

## 2. The "Just One Engine Rebuild" Fallacy

> *"Don't we just need to update the Loft engine ONCE (one engine rebuild) and then Loft compiles fast — so we actually use fewer tokens and can iterate faster?"*

**No. Compiler features are never a one-time rebuild. They are a permanent multiplicative tax on every crate, every spec, every LLM session, and every future change.**

Look at the Rust core on disk *today* (`27,667 LOC` vs the **~10k LOC target** in [PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md)):

- `loft-check`: **4,855 LOC**
- `loft-passes`: **4,143 LOC**
- `loft-runner`: **3,727 LOC**
- `loft-eval`: **3,519 LOC**
- `loft-emit`: **2,958 LOC** (`emit.rs` alone is **852 LOC**)
- `loft-parse`: **2,606 LOC**
- `loft-cli`: **2,417 LOC**
- `loft-ir` (919) + `loft-std` (792) + `loft-native` (578) + `loft-format` (532) + `loft-builtins` (355) + `loft-abi` (266)

Look at what is *already* leaking complexity inside those crates:
- [emit.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-emit/src/emit.rs#L25-L35) has its own string-template replacer (`tpl(...)`) for `{{KEY}}` markers, plus BSDF shape/struct lowering (`material_shape`, `bsdf_locals`, `bsdf_structs`), plus dual lowering paths (text WGSL in `emit.rs` and Naga IR in `naga_ir`).
- [provenance.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-emit/src/provenance.rs) and [loft-passes/src/provenance.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-passes/src/provenance.rs) had to invent **private-use Unicode sentinel markers (`\u{fdd0}file:lo:hi\u{fdd1}`)** just to map Naga errors back through generated WGSL text.
- [shader.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-passes/src/shader.rs#L68-L137) carries **~70 lines of manual Naga IR dataflow taint-tracking** (`naga_reads_frame_clock`) just to tell if an arbitrary shader touches `frame.eye.w`, `frame.time`, or `frame.frame_idx`.
- [frame_pass.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-passes/src/frame_pass.rs) (446 LOC) recursively scans `.wgsl` files referenced inside string literals for `{{HOLE}}` placeholders, uppercasing arg names to match template text.

Now trace what happens when you say *"just add `mat3x3`, `switch`, `select`, `bitcast`, `pack2x16float`, `texture_2d<f32>`, `arrayLength`, `atomic<T>`, `var<workgroup>`, `subgroupAdd` once"*:

1. **Every single feature hits 6–8 crates:** `loft-parse` (syntax/AST) → `loft-check` (inference, `@Space`, purity, `writes`) → `loft-eval` (CPU twin, forward-mode AD, interval/Lipschitz soundness) → `loft-emit` (text WGSL + provenance) → `loft-passes` (scheduling/IR/reflection) → `loft-format` / `loft-builtins` / `loft-cli` → `AGENT_CARD.md` + specs + tests.
2. **Soundness rots immediately:** What is the Lipschitz bound of `bitcast<vec2u>`? What is the forward-mode AD derivative of `subgroupAdd(f16(...))` or `atomicAdd(&NrcGrad[idx], ...)`? What is the CPU twin of `textureLoad` on an `rgba16float` storage texture? Every GPU primitive you drag into `.loft` forces you to either weaken soundness claims ([PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md) §6.5 forbids this) or maintain a jagged matrix of *"supported in GPU emit, panics in CPU twin/AD/interval."*
3. **Compile iteration actually gets *worse*:** Rebuilding Rust is the scarce resource on this machine — `AGENTS.md` literally enforces a *"write all code first, compile rarely (2–3 compiles per lane)"* rule. Editing a `.wgsl` file takes **zero** Rust rebuilds and validates directly through Naga. Putting shader features in the compiler guarantees that every time a new shader wants one more WGSL intrinsic (`fma`, `dot4I8Packed`, `subgroupBallot`, `textureSampleGrad`), you are back in a multi-crate Rust rebuild cycle.

### We Have Already Watched This Movie Five Times

- **`rust-gpu`:** Tried to let shader authors "just write Rust" instead of HLSL/WGSL. Result: pinned nightly toolchains, a permanent unsupported-language-subset matrix, long SPIR-V translation compile times, and high maintenance cost relative to writing the shader directly.
- **Slang:** Succeeded specifically because NVIDIA threw a full compiler engineering team at building a massive, multi-target shading language (generics, interfaces, autodiff, HLSL superset). Loft has a **~10k LOC** core budget — pretending a weekend rebuild gives you Slang is pure hubris.
- **Taichi & Halide:** Brilliant inside their narrow mathematical IR (stencils, sparse grids). The moment a real renderer steps outside the blessed subset, you hit lowering cliffs, opaque generated code, and painful debugging.
- **Unity ShaderGraph:** Promised "fewer lines, faster look-dev, stay inside our abstraction." Every serious shader author hits the ceiling within days and drops into a raw HLSL `Custom Function` node — which is literally [optics.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.loft) wrapping `wgsl(...) { ... }` with extra indirection.

You don't get "one engine rebuild." You get **permanent maintenance of a second, worse WGSL** while drifting from `27.7k LOC` toward `40k+ LOC` instead of shrinking toward `10k LOC`.

---

## 3. Dismantling the "Fewer Tokens" Assumption

Check the actual code side-by-side instead of trusting vibes:

- **In [optics.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.loft) vs [optics.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.wgsl):** `optics.loft`'s `opendrt_display` (17 lines) and `agx_punchy_display` (20 lines) are **not meaningfully shorter** than `optics.wgsl`'s `optics_opendrt` (24 lines) and `optics_agx_punchy` (31 lines) — and `optics.wgsl` actually supports parameterized `peak_nits`, `contrast`, and `punch`! In fact, `optics.loft` writes `vec3<f32>` and `mat3x3<f32>` and manual `clamp(..., 0.0, 1.0)`, making it *more* token-heavy than WGSL's `vec3f`, `mat3x3f`, and `saturate(...)`.
- **In [lut.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/lut.wgsl) (326 LOC) and [grade_aov.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/grade_aov.wgsl) (144 LOC):** Nearly 100% of the tokens are irreducible math — 3×3 color matrix literals, piecewise log constants, Sakamoto tetrahedron branch weights, quadratic discriminant `b^2 - 4kA`, and Gulbrandsen Fresnel dip `mu * (1 - mu)^5`. Translating those lines from WGSL to `.loft` yields **~0%–5% token savings** at best.
- **Hidden *negative* token cost LLMs pay on custom DSLs:**
  - Frontier models have **billions of tokens of pretraining** on WGSL/HLSL/GLSL (`vec3f`, `mix`, `select`, `smoothstep`, `bitcast`, `subgroupAdd`, `workgroupBarrier`).
  - Frontier models have **zero organic pretraining** on Loft's custom surface syntax. Every extra `.loft` shader primitive must be stuffed into `AGENT_CARD.md` + specs + error-retry context on **every single session**.
  - When WGSL fails, Naga prints the exact line/column in the file you edited. When a Loft-wrapped shader fails, errors bounce through `\u{fdd0}...\u{fdd1}` provenance mapping into generated WGSL you didn't author.

Loft's real **3×–4× token win** ([PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md) §6.1) comes from **`kind` row tables, stage-0 `build`/`emit`, and declarative schedule calls** (e.g., `lut3d_pass(A, B, 33)` replacing 60+ lines of `wgpu` pipeline/bindgroup/renderpass Rust boilerplate) — **not** from reskinning 20 lines of `OpenDRT` or a 4-tap tetrahedral lookup into a custom dialect.

---

## 4. Zero-Glazing Concession: Where the Raw-WGSL Side IS Currently Broken

As a 10k-core purist, I will **not** defend the status quo. Reading these files revealed four genuinely embarrassing boundary defects — and fixing *them* (not porting WGSL into `.loft`) solves 90% of the ergonomics pain:

1. **The `{{HOLE}}` text-macro catastrophe ([online_nrc.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/lighting/online_nrc.loft)):**
   `online_nrc.loft` copy-pastes **18+ raw WGSL code snippets** (entire `workgroupBarrier()` reduction loops, atomic ops, `enable f16;`) and **16 dummy `Unused*Rd`/`Unused*Wr` placeholder bindings** **six separate times** across `nrc_init`, `nrc_grad` (fast/default), `nrc_adam` (fast/default), `nrc_blend`, and `nrc_store` — **155 lines of Loft boilerplate just to drive 470 lines of WGSL**. That directly violates [PHILOSOPHY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/docs/PHILOSOPHY.md) §6.3 (*"Zero WGSL string surgery"*).
2. **Magic implicit binding names & slot-packing hacks ([lut.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/lut.loft) / [lut.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/lut.wgsl)):**
   `lut.loft` takes `src_tgt` as a parameter, yet the author must magically know `lut.wgsl` hardcodes `@group(1) @binding(0) var SrcTex: texture_2d<f32>;`. Meanwhile, `lut.wgsl` manually stashes `fs_lut3d` on bindings `(0, 1, 2)` and `fs_glut` on `(0, 3, 4)` just to avoid module collisions.
3. **Hand-mirrored std430 structs with zero single source of truth:**
   `Lut3dHeaderRow`/`Lut3dHeader`, `Lut3dNodeRow`/`Lut3dNode`, `GlutMetaRow`/`GlutMeta`, `GlutPrimRow`/`GlutPrim`, `NrcSample`/`NrcSample`, and `GradeAovRow` are maintained twice (once in `.loft`, once in `.wgsl`) and checked only by comments and late `E520_STRIDE_MISMATCH` errors.
4. **Zero real WGSL module import/include → silent math drift & duplication:**
   - [optics.loft](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.loft) drifted silently from [optics.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/optics.wgsl).
   - [atrous_split.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/render/atrous_split.wgsl#L78-L84) (`conductor_diffuse_guard`, scalar-luma `k = 0.04` Citardauq form) and [grade_aov.wgsl](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/stdlib/post/grade_aov.wgsl#L19-L33) (`grade_aov_demix_metal_base`, RGB `k = 0.12`) **re-implemented the exact same quadratic metal/base de-mixing theorem separately** because there is no clean WGSL import mechanism.
   - `vec3f(0.2126, 0.7152, 0.0722)` is copy-pasted across `optics.loft`, `optics.wgsl`, `grade_aov.wgsl`, and `atrous_split.wgsl`.

### The Minimal Purist Fix (Zero New Shader Language Features, Net-*Negative* Core LOC)

1. **Structured WGSL module/library imports** (explicit, hash-deduped `include`/import list resolved before Naga parse — replacing `{{OPTICS}}` / `{{GRADE_AOV}}` / `{{ACC_GRAD}}` string surgery, paired with standard WGSL `override` constants or small tier-variant WGSL files).
2. **Single-source-of-truth std430 struct emission:** Emit shared `struct Foo { ... }` declarations directly from Loft `pub struct` into the WGSL module preamble so `.wgsl` files stop duplicating row layouts.
3. **Named binding aliasing + per-entrypoint Naga reflection:** Let `draw`/`dispatch` write explicit `bind(SrcTex: src_tgt)` (or reflect positional read/write targets cleanly) and drop unused globals automatically — killing both magic `SrcTex` names and the 16 `Unused*Rd`/`Unused*Wr` stubs in `online_nrc.loft`.
4. **One canonical copy per math function:** Delete the drifted inline `wgsl(...)` copies in `optics.loft` and unify duplicate helpers (`optics_luma`, metal/base de-mixing) in pure `.wgsl` includes validated directly by Naga.

All four fixes **delete** Rust surgery (`tpl`, recursive `collect_expr_holes`, `Unused*` plumbing) and move Loft *toward* its 10k LOC target instead of away from it.

---

## 5. Five Concrete Claims for Round 2

1. **Hardware boundary:** Expanding `.loft` to express `lut.wgsl` (`pack2x16float`, `bitcast`, `arrayLength`, `textureLoad`, 4× `mat3x3f`, `switch`) or `online_nrc.wgsl` (`f16`, `atomic<f32>`, `subgroupAdd`, `var<workgroup>`, barriers) turns Loft into a second, inferior WebGPU compiler and violates `PHILOSOPHY.md` §1 (*"the escape hatch is the normal path"*) and §6.1 (*"keep the compiler — delete the baked engines"*).
2. **No "one-time rebuild":** With `crates/*/src/` already at `27,667 LOC` (**2.77×** the `~10k LOC` target), every shader-language addition pays a permanent cross-crate tax across parser, checker, CPU twin, AD, interval/Lipschitz soundness, dual emitters, Naga provenance, docs, and LLM prompt context — turning zero-rebuild WGSL iteration into recurring Rust rebuild cycles.
3. **Zero meaningful token win:** Rewriting dense color/optics/LUT/denoiser math (`optics.wgsl`, `lut.wgsl`, `grade_aov.wgsl`) from WGSL into `.loft` saves **~0%–5%** tokens at best (and loses readability where `vec3f`/`saturate` is shorter than `vec3<f32>`/`clamp`), while **spending** extra context tokens every session teaching LLMs a custom dialect they weren't pretrained on.
4. **Soundness cliff:** Adding arbitrary GPU primitives (atomics, subgroups, bitcasts, workgroup shared memory, texture loads) to `.loft` either weakens Loft's real differentiators (`@Space`, forward-mode AD, Lipschitz/interval proofs, CPU twin parity) or fractures the language into an unpredictable subset matrix like `rust-gpu`.
5. **The real root cause is the seam, not WGSL:** The pain seen in `online_nrc.loft` (6× copy-pasted 18-hole blocks + 16 `Unused*` stubs), `lut.loft` (magic `SrcTex`, mirrored structs), and `optics.loft` (drifted inline `wgsl(...)` duplicates) is completely fixed by four tiny seam upgrades — structured WGSL imports, Loft→WGSL struct emission, explicit binding aliasing, and deleting duplicated wrappers — **all with net-negative Rust LOC**.

---

## Round 2 Rebuttal & Revised Verdict

Reading [01_NEON_EXTEND_LOFT_CASE.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/agent_notes/2026-12-21_loft_vs_wgsl_boundary_debate/01_NEON_EXTEND_LOFT_CASE.md), [03_NEON_COMPILER_AND_TOKEN_AUDIT.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/agent_notes/2026-12-21_loft_vs_wgsl_boundary_debate/03_NEON_COMPILER_AND_TOKEN_AUDIT.md), and [04_HELIUM_AGENT_LOOP_REALITY.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/agent_notes/2026-12-21_loft_vs_wgsl_boundary_debate/04_HELIUM_AGENT_LOOP_REALITY.md) sharpens this debate to bare bone. Three of us converged on the same core fact: **the WGSL math isn't the bottleneck — the broken `.loft ↔ .wgsl` glue seam is.** Below is where I concede, where I double down, and my exact vote for one PR tomorrow.

### 1. Rebutting Neon #1's Bucket A (and Answering the CPU Unit-Test Question Honestly)

**Where I concede:** I over-lumped pure math (`grade_aov.wgsl`) with hardware compute kernels (`online_nrc.wgsl`, `lut.wgsl`). Inspecting the exact lines in this worktree confirms Neon #1 and Neon #3 caught real latent half-implementations:
- [loft-builtins/src/lib.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-builtins/src/lib.rs#L226-L231) literally leaves `Exp2`, `Log2`, and `Round` as `Poly(Unchecked)` under the comment *"without a checker signature at this revision"* even though `Direct("exp2")`, `Direct("log2")`, and `Direct("round")` already exist.
- [check.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-check/src/check.rs#L1372-L1375) blocks runtime `struct` construction with a 3-line `if !self.comptime` guard.

Finishing `Exp2`/`Log2`/`Round` (~35 LOC, zero new `Ty` variants) does **not** threaten the 10k-core budget.

**Where Neon #1's Bucket A falls apart:**
1. **The token win evaporated under Neon #3's code-only audit.** Pure-math `.loft` scores **`1.07×`** on `grade_aov` and **`1.11×`** on `optics` (*even after granting all 6 compiler features free*) — missing `PHILOSOPHY.md` §4's `3.0×` bar by **2.7×**. The extra `+0.32×` in Neon #1's headline came purely from deleting duplicated wrappers (`optics.loft` + `optics.wgsl`), not from `.loft` syntax density.
2. **Neon #1 lowballed `VecBool(u8)` by ~8×.** Claiming "~65 LOC" ignores `Cargo.toml`'s `wildcard_enum_match_arm = "deny"` across 7 crates plus `ad.rs`, `lip.rs`, `naga_ir`, and `grammar/loft.lark`. Neon #3's **450–700 LOC** estimate is reality — for a type that `grade_aov` doesn't even need and `optics` only uses for branchless `select`.
3. **Neon #1 and Helium #2 directly contradict each other on the linker.** Neon #1 wants `link: [grade_aov, optics]` (`.wgsl` calling `.loft`); Helium #2 wants `extern fn` / `@wgsl(...)` (`.loft` calling `.wgsl`). Both invent cross-language FFI machinery just to cure a duplication bug (`display.loft` + `optics.loft` + `optics.wgsl`) that you cure today in **0 compiler LOC** by deleting the two drifted `.loft` copies.

**Honest answer to "how do you unit-test `grade_aov`/`optics` on CPU without duplicating them in Python?":**
- **Primary answer (what graphics engines actually do):** **Test the real `.wgsl` via a headless `wgpu`/Naga compute test pass**, not a CPU twin! A CPU twin in `.loft` evaluates Rust `f32::powf`/`exp2`, silently hiding GPU-specific `pow(neg)` NaNs, `rgba16float` quantization, and Metal/WebGPU Naga quirks. A tiny headless compute harness tests the *exact* shipped shader with zero duplication.
- **Narrow exception:** If a pure function genuinely needs to run inside `@Space`, AD, Lipschitz, or motion laws on CPU **and** on GPU (`grade_aov_demix_metal_base` is a fair example), put it in `.loft` *strictly using types that already exist* — never add `VecBool`, `mat3x3`, `bitcast`, or storage writes to drag WGSL math onto the CPU.

### 2. Stress-Testing My Own Round 1 "Auto-Emit Structs" Proposal (Concession)

Round 1 mistake, owned cleanly: **deleting `struct Lut3dHeader` / `GlutMeta` / `GlutPrim` / `NrcSample` from `.wgsl` and injecting them from `.loft` breaks standalone `naga stdlib/post/lut.wgsl` and external tooling (`wgsl-analyzer`).** That throws away the exact sub-second linter that caught the `meta` reserved-keyword bug today.

**Revised design (single source of truth *and* standalone-valid `.wgsl`):**
1. **Keep `struct` declarations inside standalone-entrypoint `.wgsl` files** so `naga path/to/file.wgsl` always parses cleanly.
2. **Upgrade `E520_STRIDE_MISMATCH` to field-by-field Naga layout verification** (field name, byte offset, size, scalar kind) instead of only checking total `stride_bytes`. You get 100% ABI safety at compile time with zero broken standalone shaders.
3. **Run Naga automatically inside `loft check` on every expanded `FramePass`** (CPU-only, no GPU needed, ~10–30 ms), catching both `#import` integration bugs and reserved keywords before booting a render session.

### 3. Audit of Helium #2 & Neon #2's Seam Shopping List (`<350 LOC` vs. Scope Creep)

| Proposed Item | Est. LOC | Verdict | Why |
|---|---:|:---:|---|
| Comment-safe `scan_holes` (`frame_pass.rs:47-53`) | ~40 | **SHIP** | Pure bugfix. Stops `E520` crashing on `{{...}}` in doc comments. |
| Structured WGSL `#import "rel/path.wgsl"` (cycle-checked, provenance-mapped) | ~100 | **SHIP** | **6.13× `tok38` / 7.23× `lex`** in `cinema.loft`; kills 15–20-hole C-preprocessor soups. |
| Binding aliasing (`reads [SrcTex: src_tgt]`) + unused-binding stripping per entry | ~90 | **SHIP** | **5.41× `tok38` / 5.90× `lex`** in `online_nrc.loft`; kills `SrcTex` lock-in, `z: "DepthA"` string hacks, and 16 `Unused*` stubs. |
| `Exp2`/`Log2`/`Round` in `loft-builtins/src/lib.rs:226-231` | ~35 | **SHIP** | Finishes an already-half-wired bug; zero new `Ty` variants. |
| Field-level Naga ABI struct check + `loft check` pass expansion | ~60 | **SHIP** | Replaces my flawed "delete WGSL structs" idea without breaking standalone `naga`. |
| `tools/loft-tools/src/serve.rs:197` raw binary `POST /table` | ~25 | **SEPARATE** | Great tooling fix, **0 LOC in `crates/`**; don't mix into the compiler PR. |
| `crates/loft-check/src/source.rs:256` `super::` imports | ~15 | **SEPARATE** | Low risk, verify module privacy/cycle rules in its own tiny PR. |
| `frame_pass.rs:410` `ImageDimension::D3` | ~15? | **DEFER** | Unaudited `loft-runner` resize/view/storage edge cases; also note hardware `texture_3d` gives **trilinear**, NOT `lut.wgsl`'s 4-tap Sakamoto tetrahedral! |
| Bidirectional FFI (`link: [mod]` OR `extern fn @wgsl(...)`) | ~70–80+ | **KILL** | Contradictory proposals solving a duplication problem fixed by deleting 2 drifted `.loft` files (0 compiler LOC). |
| `VecBool(u8)`, vec-`select`, `any`/`all`, `mat3x3`, `bitcast`, `f16`, `var<workgroup>`, plain storage writes | **~2,850–4,250** | **HARD KILL** | Massive `wildcard_enum_match_arm = "deny"` blast radius for **1.07×–1.11×** math token change. |

### 4. Final Concrete Vote — ONE Rust Compiler PR Tomorrow

If we ship **one** engine rebuild tomorrow (~325 LOC added, **net flat or negative** with deletions):

1. **Comment-safe `scan_holes` + WGSL `#import "rel/path.wgsl"`** in `loft-passes/src/frame_pass.rs` (kills doc-comment `E520` crashes and 20-hole `{{...}}` soups).
2. **Explicit binding aliasing (`reads [SrcTex: src_tgt]`) + per-entrypoint unused-binding stripping** in `frame_pass.rs` (kills `SrcTex` lock-in, `z: "DepthA"`, and `Unused*Rd/Wr` dummies).
3. **Field-level Naga struct layout check + no-GPU `loft check` expansion of every `FramePass`** (single verified ABI contract while keeping every `.wgsl` file 100% standalone-`naga`-clean).
4. **Promote `Exp2`/`Log2`/`Round` from `Poly(Unchecked)`** in `loft-builtins/src/lib.rs:226-231` (finishes dead wiring with zero new `Ty` variants).
5. **Offset deletions to stay net-negative in `crates/`:** Delete dead `naga_ir::lower_vertex_fragment_module` (`naga_ir/mod.rs:36`) + `emit.rs:tpl` string-replacement paths superseded by `#import` + the duplicate drifted inline `wgsl(...)` copies in `stdlib/post/optics.loft` and `display.loft` (**−350 to −500+ LOC**).

**Refuse to ship:** `VecBool`, `mat3x3`/`mat4x4`, `bitcast`, `pack2x16float`, `f16`, `var<workgroup>`, plain storage writes in `.loft`, or bidirectional `.loft ↔ .wgsl` FFI linkers. Keep `.loft` for pass graphs, ABIs, `kind` batching, `@Space`, AD, and Lipschitz proofs — keep `.wgsl` as the first-class kernel language, and fix the seam once.
