# Debater #4 — AI-Agent Ergonomics & Real-World Loop Reality (Gemini Helium)

> **Stance:** Both purity camps are lying to themselves. Forcing LLMs to write complex GPU kernels in `.loft` burns *more* tokens and retries than raw WGSL because of the **LLM pretraining prior tax**. Leaving `.loft ↔ .wgsl` as a raw `{{HOLE}}` text preprocessor with name-coupled bindings and duplicated math is *also* actively sabotaging agents every session. The repo's own git state already voted with its feet: **`.wgsl` is 74.2% of `stdlib/` and 91.7% of `stdlib/post/`.** Stop pretending `.loft` is the shader language, fix the 5 broken glue seams once, and enforce a hard two-language contract.

---

## 0. Verified Ground Truth (Zero Vibes)

| Surface | `.wgsl` | `.loft` | Other | What it proves |
|---|---:|---:|---:|---|
| `stdlib/` | **51,241 LOC (74.2%, 361 files)** | 16,354 LOC (23.7%, 247 files) | 1,435 LOC `.js` (2.1%) | The library is already a WGSL library with thin `.loft` wrappers. |
| `scenes/` | **59,575 LOC (58.9%, 422 files)** | 41,505 LOC (41.1%, 384 files) | — | Real production scenes (`orbital_burn`) live in WGSL kernels. |
| `stdlib/post/` | **1,880 LOC (91.7%, 12 files)** | 170 LOC (8.3%, 5 files) | — | Modern look-dev/post is 11:1 WGSL over `.loft`. |
| `crates/*/src/` (excl. tests) | — | — | **27,667 LOC Rust** vs **~10k LOC target** | The core is ~2.8× over the budget in `docs/PHILOSOPHY.md` §6. |

`docs/PHILOSOPHY.md` §4 claims *"The consumer is often a model. The shortest correct program wins."* Measured against how an AI agent actually iterates in this repo, that rule is currently broken in both directions.

---

## 1. The Hidden LLM Prior Tax (Why Both Extremes Fail)

### Why "Write Shaders in `.loft`" Fails on Contact with Real LLMs

1. **Billions of tokens vs. zero tokens.** Frontier models (Claude, Gemini, GPT) have internalized massive corpora of GLSL, HLSL, and WGSL. They have seen essentially **zero** `.loft` outside whatever fits in their context window this turn.
   - Ask an agent for a 200-line kernel (OpenDRT v1.1 Michaelis-Menten curve, 4-tap Sakamoto tetrahedral LUT, continuous OKLab GLUT, A-Trous wavelet filter, or an NRC MLP) in raw WGSL: it nails syntax on attempt 1 and gets exact Naga diagnostics on any slip.
   - Force it into a bespoke DSL: it hallucinates syntax, hits missing builtins/types, burns compile-and-retry turns, and needs a giant system-prompt doc load first.
2. **The bootstrap context tax already dwarfs the "token savings."** Look at `AGENT_CARD.md` (39 lines): before writing a scene, it funnels agents into `docs/LOFT_QUICKSTART.md` (171), `docs/LOFT_CONSUMER_CONTEXT.md` (155), `docs/STUDIES.md` (158), `stdlib/INDEX.md` (238), and `docs/PHILOSOPHY.md` (177) — **938 lines** of orientation prose *before* calling `target/lab/loft context --section ...`. Any 30% token reduction `.loft` wins on a shader expression is wiped out if the agent pays thousands of bootstrap tokens plus 2–3 syntax-retry turns.
3. **Forced duplication causes immediate, silent mathematical drift.** Right now, inside `stdlib/post/`, the *exact same* tonemappers already exist in **three diverging copies**:
   - `stdlib/post/display.loft` (lines 12–25): `agx_display` with 6-digit rounded matrices (`0.842479`) and Horner polynomial form.
   - `stdlib/post/optics.loft` (lines 24–43): `agx_punchy_display` wrapped in an inline `wgsl(...)` block with 15-digit matrices, `x4 * x2` form, hardcoded `pow(..., 1.25)`, and pre-folded magic constant `1.1571429` (`1.0 + 0.22 * (0.25 / 0.35)`).
   - `stdlib/post/optics.wgsl` (lines 58–87): `optics_agx_punchy(lin, punch)` with a live `punch` parameter.
   - Same drift on OpenDRT: `optics.loft` (lines 7–22) hardcodes `p = 1.15` and `grey_disp = 0.18`; `optics.wgsl` (lines 31–53) parameterizes `(lin, peak_nits, contrast)` and computes `hdr_ratio` / `grey_disp`.

   Because `.loft` `pub fn` cannot cleanly link/call a sibling `.wgsl` file's function, agents copy-paste inline `wgsl(...)` bodies into `.loft`. That **doubles token spend**, **breaks single-source-of-truth**, and **guarantees drift the first time a look-dev knob changes**.

### Why "Raw WGSL + `{{HOLE}}` Templating" Is Also a Disaster

Do not confuse "WGSL is the right kernel language" with "Loft's current WGSL plumbing is acceptable." Every seam we actually tripped over this session is verifiable directly in the source:

1. **Comment-blind `{{HOLE}}` expansion causes absurd recursion crashes (`E520`).**
   In `crates/loft-passes/src/frame_pass.rs`:
   - `scan_holes` (lines 47–53) literally calls `rest.split_once("{{")` on raw file text with **zero** awareness of `//` comments, `/* ... */` blocks, or strings.
   - `fill` (lines 235–244) recursively expands every `{{KEY}}` match up to `MAX_NESTING = 8` (line 14). Mentioning `{{GRADE_AOV}}` in a doc comment inside `grade_aov.wgsl` triggers `E520: hole {{GRADE_AOV}} nests more than 8 deep` (line 239).
   - You can literally see the scar tissue in `stdlib/post/grade_aov.wgsl` line 4 and `stdlib/post/optics.wgsl` line 3: authors had to scrub `{{...}}` out of comments and write *"the optics template slot"* / *"the grade_aov template slot"* so the compiler wouldn't crash on English prose!
2. **15-hole C-preprocessor soup + global namespace roulette.**
   `scenes/orbital_burn/fitted-trace.wgsl` is **52 lines** long and opens with **15 stacked `{{...}}` raw-text splice holes** (`{{VIEW}}`, `{{GEOMETRY}}`, `{{BVH}}`, `{{SAMPLING}}`, `{{LAYERS}}`, `{{STOCK_SHADER}}`, `{{TRANSPORT}}`, `{{SKY}}`, `{{HANGAR}}`, `{{GAS_SHADER}}`, `{{INSTRUMENTS}}`, `{{FINISH}}`, `{{LAMPS}}`, `{{STRIP}}`, `{{WORLD}}`) plus `{{DEPTH}}u`. Every included library (`optics_*`, `grade_aov_*`, `lut_*`, `lut_jac_*`) has to simulate namespaces with manual C-style prefixes because concatenation shares one flat scope.
3. **Implicit WGSL binding-name coupling breaks pass reuse.**
   `crates/loft-passes/src/frame_pass.rs` (lines 85–88, 369–381) matches `@group(1+)` WGSL globals to pass `reads`/`writes` by **exact identifier name**. So:
   - `stdlib/post/lut.wgsl` (line 38) hardcodes `@group(1) @binding(0) var SrcTex: texture_2d<f32>;`.
   - `stdlib/post/lut.loft` (line 4) has to warn callers: *"Pass `SrcTex` (rgba16f/rgba32f) as `src_tgt`."*
   - `scenes/orbital_burn/cinema.loft` (lines 78, 82, 98, 102) works around the exact same flaw by splicing `z: "DepthA"` / `z: "DepthB"` and `sign: "-1."` / `sign: "1."` into `fitted-motes.wgsl` as text holes — destroying pass-graph clarity.
4. **Late WGSL diagnostics.**
   A WGSL reserved-keyword bug (like naming a struct/var `meta` in `lut.wgsl`, since fixed to `GlutMeta` / `gm`) is only caught when invoking `naga` directly or launching a GPU render — not via a cheap, fast shader-only check before spinning up a session.
5. **Half-wired runtime plumbing forces ugly workarounds.**
   - **`texture_3d`:** `loft-runner` *already* supports `TextureDimension::D3` (`initialize.rs:252`, `bindings.rs:30`, `storage.rs:148`), yet `frame_pass.rs:404` hardcodes `dim: ImageDimension::D2` for `Resource::Target`. Authors end up emulating 3D LUTs as packed `array<Lut3dNode>` storage buffers with manual `x + N*(y + N*z)` math (`lut.wgsl:193`).
   - **Binary uploads:** In `tools/loft-tools/src/serve.rs`, `dump_table` (lines 88–91) already supports `"raw" | "bytes" | "f32" | "bin"`, yet `POST /table` right below it (lines 197–205, calling `upload_table` at lines 67–83) hard-requires JSON `words`/`rows`.
   - **Cross-folder imports:** `crates/loft-check/src/source.rs` (lines 256–267) accepts only `self::` and `stdlib::` and rejects `super::` with `E011: unsupported import`. Sibling scene modules can't share helpers without duplicating files or polluting `stdlib/`.

Every single one of those 5 frictions is self-inflicted glue debt — **not** an inherent flaw in using WGSL.

---

## 2. Auditing: *"Why Do We Lose Iteration Speed? Just Rebuild the Engine Once!"*

The user asked a completely fair question, and the previous assistant response was sloppy: it conflated **two totally different things**:
1. *"Pivot off Loft and rebuild a new engine from scratch in C++/Vulkan/wgpu"* — huge cost, loses Loft's pass graph, hot reload, `@Space` checks, and `serve` loop.
2. *"Do one targeted compiler/tooling pass to fix Loft's `.loft ↔ .wgsl` glue seams"* — tiny cost (`<300 LOC` net, compile once), removes permanent friction across every future scene and agent turn.

Treating (2) as if it carried the cost of (1) was bad analysis. Here is the honest breakdown of **when rebuilding/extending the engine once pays off 100×** vs. **when it becomes a tar pit**:

| Action | ROI | Verdict |
|---|---|---|
| **Fix the 5 `.loft ↔ .wgsl` glue seams** (comment-safe include, pass binding aliasing, linking `.wgsl` fns from `.loft`, `super::`, 3D target exposure + raw binary `POST /table`) | **100×.** One compile cycle permanently deletes retry loops, `E520` comment crashes, `SrcTex` hacks, JSON-bloated LUT uploads, and copy-paste drift across *every* future agent turn. | **DO IT NOW.** Zero architectural risk, net-tiny `crates/` diff. |
| **Add a fast `naga` preflight on edited `.wgsl` files** | **20×.** Catches reserved keywords (`meta`), missing entries, and stride mismatches in ms without booting a scene/GPU pass. | **DO IT NOW.** |
| **Expand `.loft` to replace WGSL as the kernel language** (loops, bitpacking, atomics, workgroup shared mem, matrix constructors, arbitrary color/optics/ML math) | **Negative ROI (Tar Pit).** Every new GPU paper (OpenDRT, Sakamoto tetra, OKLab GLUT, NRC MLP, A-Trous) blocks on a compiler patch before you can even test the math. `crates/` balloons past 30k–50k LOC, compile times explode, and **LLMs still perform worse in the custom DSL than in WGSL** because of pretraining priors. | **STOP.** Never chase WGSL feature parity in `.loft`. |
| **Keep baking demo-specific engines/structs into `crates/`** | **Negative ROI.** Violates `PHILOSOPHY.md` §6 and keeps the compiler slow to build and scary for agents to touch. | **DELETE** toward the ~10k LOC target. |

**Bottom line:** "Rebuild the engine once" is **right** for the **glue layer** (~250 LOC of compiler/CLI plumbing) and **catastrophically wrong** for the **shader language**.

---

## 3. The Sharpest "Two-Language Boundary" Contract

Stop blurring the two languages. Give each one the job it actually dominates, and ban the gray zone where drift and hacks breed.

| Concern | Owner | Why |
|---|---|---|
| Pass graph, execution order, `reads`/`writes`, ping-pong/MSAA/3D targets, dirty triggers, `repeat`, GPU tier selection | **`.loft`** | Declarative, statically validated, small surface, huge leverage over frame scheduling and hot reload. |
| Typed table/uniform schemas (`struct FooRow`), `param` dials + bounds, `kind` row batching, stage-0 `build`/`emit` | **`.loft`** | Single source of truth for CPU↔GPU ABI stride checks (`E520_STRIDE_MISMATCH` already works!). |
| Analytic scene composition, camera rigs, `@Space` coordinate checks, interval/Lipschitz/AD/determinism checks, tests | **`.loft`** | This is the *actual* value a compiler buys that raw WGSL cannot express. |
| Leaf pixel/compute kernels (OpenDRT, AgX, Sakamoto LUT, GLUT, A-Trous, BSDFs, BVH traversal, NRC MLPs) | **`.wgsl`** | 100× stronger LLM priors, exact Naga errors, zero compiler patches needed for new GPU papers, native bitpacking/atomics/workgroup ops. |
| Pure reusable GPU math libraries (`optics.wgsl`, `grade_aov.wgsl`, `lut_jacobian.wgsl`) | **`.wgsl` only** (zero copied bodies in `.loft`) | One implementation per equation. `.loft` imports/declares the pass or signature — never copy-pastes the body. |
| Blind `{{HOLE}}` text substitution over comments, manual `x_y_z_` prefixing, hardcoded `SrcTex` target names, JSON-encoded 35k-node 3D LUTs | **BANNED** | Every single one burns agent turns and hides real bugs. |

### Minimal Seam-Upgrade Checklist (`<300 LOC` net in `crates/` + `tools/`)

1. **Comment-safe template/include scanner (`crates/loft-passes/src/frame_pass.rs` ~45 LOC net, or net-negative):**
   Skip `// ... \n` and `/* ... */` (and replace multi-hole file splicing with an explicit `#import "rel/path.wgsl"` or `use_wgsl` directive with cycle detection and optional prefixing/mangling at Naga/module level). **Kills `E520` on doc comments and 15-hole `fitted-trace.wgsl` headers.**
2. **Explicit resource binding aliases on passes (`crates/loft-passes/src/frame_pass.rs` ~60 LOC):**
   Let a schedule write `reads [SrcTex: src_tgt, ...]` (or `bind(SrcTex = src_tgt)`), decoupling the caller's target name from the reusable shader's WGSL identifier. **Kills `SrcTex` lock-in (`lut.loft:4`) and `z: "DepthA"` string holes (`cinema.loft:78,82`).**
3. **Link-only `.wgsl` function refs in `.loft` (~80 LOC):**
   Allow a `.loft` module to declare `extern fn` (or `@wgsl("optics.wgsl", "optics_opendrt")`) so `.loft` passes and expressions reference the exact function in the sibling `.wgsl` file without copying its body into `wgsl(...) { ... }`. **Kills the 3-way AgX drift and double token spend in `stdlib/post/`.**
4. **Expose three already-half-built seams (~55 LOC total):**
   - `crates/loft-check/src/source.rs:256-267`: add `["super", ...]` path resolution (~15 LOC) so sibling scene folders can share modules.
   - `crates/loft-passes/src/frame_pass.rs:404`: accept `ImageDimension::D3` (already implemented in `loft-runner/{initialize,bindings,storage}.rs`) (~15 LOC) so real hardware-filtered 3D LUTs and volumes work cleanly.
   - `tools/loft-tools/src/serve.rs:197`: accept raw binary upload (`Content-Type: application/octet-stream` or raw `.bin` path) matching `dump_table`'s existing `"raw" | "bytes" | "f32" | "bin"` formats (~25 LOC).
5. **Fast WGSL-only check / lint hook (~30 LOC):**
   Expose a zero-GPU `loft wgsl-check <file.wgsl>` (just runs `naga::front::wgsl::parse_str` + validator) so agents catch reserved keywords (`meta`) and type errors in milliseconds before compiling a whole scene or starting `serve`.

**Total new surface:** ~270 LOC across 4 files, zero new runtime abstractions, zero baked renderers, and strictly closer to a clean ~10k LOC core if coupled with deleting existing `.loft` copy-pastes (`optics.loft` duplicates, `{{...}}` doc workarounds).

---

## 4. Five Sharp Claims for Round 2 Cross-Rebuttal

1. **`.loft` already lost the kernel-language war by a landslide — and that's a win.** When 74.2% of `stdlib/` and 91.7% of `stdlib/post/` are `.wgsl`, continuing to pitch `.loft` as the primary shader authoring language is pure sunk-cost denial. Own it as the **typed pass-graph, ABI, and geometry/constraint orchestrator** — nothing more.
2. **A bespoke DSL with 0 pretraining tokens has a *negative* net token advantage for math/graphics kernels.** Counting `AGENT_CARD.md` + linked docs (938 lines) + retry turns + duplicated `wgsl(...)` shims (`display.loft` vs `optics.loft` vs `optics.wgsl`), `.loft` costs *more* total agent tokens than raw WGSL for anything past simple SDF/material wiring.
3. **Loft's #1 agent-loop killer is not WGSL itself — it is the 1978-era string-splicing glue.** `scan_holes` expanding inside `//` comments (`frame_pass.rs:47-53`), 15-hole `fitted-trace.wgsl` concatenation, and exact-name `SrcTex` binding coupling (`frame_pass.rs:85-88`) cause more wasted turns than Naga errors ever will.
4. **Refusing to spend 1 compile cycle fixing ~270 LOC of glue seams is false economy, while extending `.loft` to compete with WGSL is a fatal tar pit.** The previous assistant blurred those two decisions; this debate should draw a razor-sharp line between them.
5. **Any proposed fix that cannot eliminate the 3-way AgX duplication (`display.loft` / `optics.loft` / `optics.wgsl`) without copy-pasting shader math into `.loft` fails the real-world agent ergonomics test.**


---

## Round 2 Rebuttal & Revised Verdict

### 1. Confronting Neon #1 (`01`) and Neon #2 (`03`): Does the LLM Prior Tax Hold for `grade_aov`?

**Concession (partial, sharp):** **No — my Round 1 overstated the LLM prior tax on small pure-math helpers.** Neon #2 measured `stdlib/post/grade_aov.wgsl` at **96.6% direct `.loft` today** (86/89 code LOC; only 3× `*=` to desugar). For 40–100 line scalar/vector helpers using `let`, `max`, `clamp`, `smoothstep`, `mix`, and `dot`, frontier LLMs hit valid `.loft` on pass 1. My Round 1 warning was really describing **stateful GPU kernels** (`lut.wgsl` bitpacking/tetra lookup, `optics.wgsl` PCG `bitcast<vec2u>`, `online_nrc.wgsl`, `atrous_split.wgsl`) — not `demix_metal_base`.

**Where I hold firm against Neon #1:**
- **Even `optics.wgsl` breaks the "just 3 tiny gaps" story.** Neon #2 proved `optics.wgsl` is still **21.2% hard-blocked** (`bitcast<vec2u>(vec2i)`) and `lut.wgsl` is **0% callable functions today**. Worse, Neon #1 priced `VecBool(u8)` + vector `select` at **~65 LOC**; because `Cargo.toml:23` sets `wildcard_enum_match_arm = "deny"` across 7 compiler crates + `grammar/loft.lark`, Neon #2 rightly prices it at **450–700 LOC** — a 7×–10× underestimate.
- **Neon #1's static-guarantee argument is hollow on post/color math.** As Neon #2 notes, **0%** of `grade_aov`, `optics`, `lut`, `online_nrc`, or `atrous_split` use `@Space`, Lipschitz bounds, or `kind` batching. Moving `grade_aov` to `.loft` buys **one source of truth** (good!) — not `@Space` soundness (fake sell).
- **Net verdict:** I **concede** `link: [mod]` + `log2`/`exp2`/`round` + removing the `!self.comptime` struct-ctor guard so pure helpers like `grade_aov` can live once in `.loft` and be called from both Loft and `.wgsl`. I **reject** adding `VecBool`, `vec2i`/`vec3u`, `mat3x3f`, or `bitcast` just to drag `optics`/`lut` out of WGSL.

---

### 2. The Naga-vs-Auto-Emit Trap (Calling Out All Four Round 1 Papers — Including Mine)

Every single Round 1 paper (`01`, `02`, `03`, and `04`) praised **auto-emitting `.loft` row `struct`s (and bindings / linked fns) into `.wgsl` passes** — and **every single one glossed over the loop regression it creates.**

Today, an agent debugging a shader runs `naga stdlib/post/lut.wgsl` in **~20 ms** with zero scene compile, zero Loft binary startup, and exact `file:line:col` errors (that is literally how the `meta` reserved-keyword bug was caught). **The instant** you delete `struct Lut3dHeader { ... }` or `@group(1) @binding(0) var SrcTex: ...` from `lut.wgsl` and inject them only during Loft's `expand_template`, **or** call `grade_aov__ship_stage_a(...)` from a linked `.loft` module:
1. `naga stdlib/post/lut.wgsl` **immediately breaks** (`unknown type Lut3dHeader`, `unknown identifier grade_aov__ship_stage_a`).
2. Standalone `wgsl-analyzer`, `tint`, and external WebGPU workflows lose validity on `.wgsl` files.
3. Without a replacement fast path, every shader typo gets forced through full scene load + `\u{fdd0}...\u{fdd1}` provenance-mangled generated WGSL — **trading `E520_STRIDE_MISMATCH` for a strictly slower agent debug loop.**

**Mandatory fix:** Never ship struct/binding/module auto-emission without shipping **`loft wgsl-check <scene.loft> [--pass <name>]`** (runs Naga on the *exact expanded shader* in **<50 ms**, zero GPU init, clean original-file line maps) **in the exact same PR**. Meanwhile, keep pure leaf WGSL math includes (`optics.wgsl`, `lut_jacobian.wgsl`) **100% standalone-Naga-valid** at all times.

---

### 3. Blind Spots in Neon #2 (`03`) and Helium #1 (`02`)

**Neon #2 (`03_NEON_COMPILER_AND_TOKEN_AUDIT.md`) — strongest data, two blind spots:**
1. **Static `tok38` ignores quadratic multi-turn conversation burn.** Neon #2's `1.04×–1.11×` math-body ceiling and `5.41×`/`6.13×` glue measurements are ironclad. What static byte ratios miss is that **one extra agent retry turn re-sends the entire conversation context** (10×–30× the file's own tokens). Neon #2 omitted all four real-world retry traps from this session: comment-blind `scan_holes` (`frame_pass.rs:47-53`), `super::` rejection (`source.rs:256-267`), hardcoded `ImageDimension::D2` (`frame_pass.rs:404`) despite 3D support in `loft-runner`, and JSON-only `POST /table` (`serve.rs:197`) despite binary `dump_table` (`serve.rs:88-91`).
2. **Over-credits current `.wgsl` iteration speed.** Quoting `0.33–0.96 s` cold scene compiles ignores the multi-minute detour agents actually suffer when `E520` fires on a comment or a 35,937-node 3D LUT has to be serialized through JSON.

**Helium #1 (`02_HELIUM_KEEP_WGSL_CASE.md`) — right on the war, too dogmatic on the budget:**
1. **Dogmatic `10k LOC` austerity blocks trivial high-ROI fixes.** With `crates/*/src/` already at `27,667 LOC`, refusing ~15 LOC for `super::`, ~15 LOC for `ImageDimension::D3`, ~25 LOC for binary `POST /table`, or ~40 LOC for already-lowered `log2`/`exp2`/`round` to "protect 10k" while leaving dead `naga_ir::lower_vertex_fragment_module`, `loft-native` (578 LOC), `refine.rs` (310 LOC), and `kernel_units.rs` (97 LOC) on disk is pure theater. **Neon #1's deletion-funding rule beats Helium #1's blanket freeze.**
2. **Over-corrects against `link: [mod]`.** Helium #1 correctly flags duplicate quadratic metal/base de-mixing (`atrous_split.wgsl` vs `grade_aov.wgsl`) and `online_nrc.loft`'s 16 `Unused*` stubs — yet rejects the cleanest single-source bridge for pure helpers like `grade_aov` that actually want to be shared between `.loft` and `.wgsl`.

---

### 4. Final Concrete Vote: ONE Rust Compiler PR Tomorrow (≤5 Items, Net-Negative `crates/` LOC)

**SHIP (paired with `BLUEPRINT.md` deletions of dead `lower_vertex_fragment_module`, `loft-native`, `refine.rs`, `kernel_units.rs` so `crates/` shrinks net ~`-800 to -1,500 LOC`):**

1. **Comment-safe WGSL `#import "rel/path.wgsl"`** (`crates/loft-passes/src/frame_pass.rs`): skip `//` and `/* */`, topologically deduplicate with cycle errors and clean source spans. Kills `E520` comment crashes and 15–20-hole headers (`cinema.loft` `6.13×`).
2. **Explicit binding aliasing + per-entry unused-binding/hole pruning** (`frame_pass.rs`): `reads [SrcTex: src_tgt]` plus reusable tier hole presets. Kills `SrcTex` lock-in (`lut.loft`), `z: "DepthA"` string hacks (`cinema.loft`), and `online_nrc.loft`'s 16 `Unused*` stubs (`5.41×`).
3. **Auto-emit `.loft` row `struct`s + `loft wgsl-check` in the SAME PR** (`frame_pass.rs` + `loft-cli`): single source of truth for ABIs (`lut.{loft,wgsl}` `2.21×`, zero `E520_STRIDE_MISMATCH`), while keeping a `<50 ms` zero-GPU Naga preflight on expanded passes so shader edits never lose standalone validation.
4. **The 3 zero-`Ty`-change `.loft` bridges:** enable `log2`/`exp2`/`round` (`loft-builtins/src/lib.rs`), remove the `!self.comptime` struct-ctor guard (`check.rs`), and add `link: [mod]` in `FramePass` so pure helpers like `grade_aov` live once in `.loft` with zero `wgsl(...)` shims.
5. **The 3 half-wired runtime/loader fixes (~55 LOC total):** `super::` in `crates/loft-check/src/source.rs:256-267`, `ImageDimension::D3` in `crates/loft-passes/src/frame_pass.rs:404`, and raw binary `POST /table` in `tools/loft-tools/src/serve.rs:197` (matching `dump_table`).

**HARD REJECT (Do Not Touch in This PR):**
- **No** `VecBool(u8)`, `vec2i`/`vec3u`, `mat3x3f`/`mat4x4f`, `bitcast<T>`, `pack2x16float`/`unpack2x16float`, or `arrayLength` in `.loft` (7-crate `wildcard_enum_match_arm` tax for `<1.12×` math-body gain).
- **No** `var<workgroup>`, `f16`, `atomic_load`/`atomic_store`, non-`law` storage writes, `textureLoad`/`textureStore`, or `@vertex`/`@fragment` wiring in `.loft` (the Slang/`rust-gpu` tar pit).
- **No** struct auto-emission *without* `loft wgsl-check` in the same PR (breaks the 20 ms `naga` loop).
