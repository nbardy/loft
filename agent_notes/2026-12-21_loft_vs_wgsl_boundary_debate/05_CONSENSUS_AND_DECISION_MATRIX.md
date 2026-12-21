# Loft vs. Raw WGSL Boundary Debate — Consensus & Decision Matrix

**Date:** 2026-12-21  
**Panel:** 2× Gemini Neon High (`01`, `03`) + 2× Gemini Helium High (`02`, `04`), 2 rounds (Independent Positions → Adversarial Cross-Rebuttal)  
**Rule:** Zero glazing, zero edits to `crates/` (audit & architecture decision only).

---

## 1. Ground-Truth Repo Inventory (Measured on Disk)

| Area | `.wgsl` LOC (% / files / ~est tokens) | `.loft` LOC (% / files / ~est tokens) | Other |
|---|---:|---:|---|
| `stdlib/` | **51,241 LOC** (74.2% / 361 files / ~587k tok) | **16,354 LOC** (23.7% / 247 files / ~192k tok) | `.js`: 1,435 LOC (2.1%) |
| `scenes/` | **59,575 LOC** (58.9% / 422 files / ~699k tok) | **41,505 LOC** (41.1% / 384 files / ~578k tok) | — |
| `stdlib/post/` | **1,880 LOC** (91.7% / 12 files / ~20.1k tok) | **170 LOC** (8.3% / 5 files / ~1.8k tok) | — |
| **Combined `stdlib/ + scenes/`** | **110,816 LOC (65.2%)** | **57,859 LOC (34.0%)** | `.js`: 1,435 LOC (0.8%) |
| **`crates/*/src/` (excl. tests)** | — | — | **27,667 LOC** vs **`~10k LOC` target** (`PHILOSOPHY.md` §1 & §6) — **2.77× over budget** |

`crates/*/src/` breakdown: `loft-check` 4,855 · `loft-passes` 4,143 · `loft-runner` 3,727 · `loft-eval` 3,519 · `loft-emit` 2,958 · `loft-parse` 2,606 · `loft-cli` 2,417 · `loft-ir` 919 · `loft-std` 792 · `loft-native` 578 · `loft-format` 532 · `loft-builtins` 355 · `loft-abi` 266.

---

## 2. Direct, Zero-Glazing Answers to Every User Question

### Q1: *Can we port `optics`, `lut`, `grade_aov` (and the 51k LOC of `stdlib/` WGSL) into `.loft` — or would that make Loft worse?*
**4–0 Unanimous Verdict after Round 2: Porting GPU math/post/compute kernels into `.loft` would make Loft objectively WORSE — even for pure scalar/vector color math like `optics.wgsl` and `grade_aov.wgsl`.**

Even Debater #1 (Neon — the Pure-Loft Steelman) **conceded this in Round 2** after facing Neon #2's hard compiler & token numbers:
1. **5-Kernel Portability Audit (`1,057` code LOC across `grade_aov`, `optics`, `lut`, `online_nrc`, `atrous_split`):**
   - Only **25.4%** (`269/1,057`) compiles in `.loft` today; **55.9%** (`591/1,057`) is hard-blocked (`lut.wgsl` = 0% of functions; `online_nrc.wgsl` = 85.6% hard-blocked; `atrous_split.wgsl` = 73.6% hard-blocked; `optics.wgsl` = 21.2% hard-blocked on `bitcast<vec2u>(vec2i)` + `mat3x3f` + array literals).
   - Porting *just those 5 kernels* requires **`~2,850–4,250` net new LOC** across 7 Rust crates (under `wildcard_enum_match_arm = "deny"` + `loft.lark`), bloating `crates/*/src/` from `27,667 → ~30.5k–31.9k LOC` (3.1× over the `~10k` target).
2. **Fails `PHILOSOPHY.md` §4's `3×` Token-Budget Test by ~2.8×:**
   - `grade_aov.wgsl` → pure `.loft`: **`1.07×` `tok38`** (`1.04×` lexemes).
   - `optics.wgsl` → hypothetical upgraded pure `.loft` (with 6 new compiler features): **`1.11×` `tok38`** (`1.04×` lexemes). With today's `.loft` workarounds it actually regresses to **`0.66×` lexemes (+51% MORE tokens than WGSL!)**.
   - Dense linear algebra (`mat3x3f`, `vec3f`, `saturate`, `fma`) is already at its mathematical entropy floor in WGSL. Reskinning it into `.loft` saves ~0–10% static tokens while paying a real compiler-surface tax (`crates/` LOC) for zero `@Space`/AD/Lipschitz/batching leverage.
   - *(Owner Correction, 2026-12-21 — codified in `docs/PHILOSOPHY.md` §4):* **Strike "LLM pretraining asymmetry" from this argument.** That objection is defeatist and applies to any new language: (1) frontier models generalize strongly to unseen languages when backed by crisp code-generated docs (`loft spec`, `AGENT_CARD.md`) and fast structured diagnostics (`loft check --json`), and pure `.loft` engines already deliver strong results; (2) models will learn Loft as its corpus grows. Removing the pretraining-asymmetry argument entirely **does not change the technical verdict on GPU math kernels** — they still fail the `3×` token-density test (`1.07×–1.11×` vs `5.4×–7.2×` on boundary glue), cost `+2.85k–4.25k` `crates/` LOC, and need direct raw hardware access — **but** it removes a bad reason for opposing legitimate, high-leverage `.loft` language ergonomics (which must be judged purely on token density, static analysis leverage, and core LOC budget).
3. **Why `stdlib/post/` felt painful was NOT WGSL — it was broken `.loft ↔ .wgsl` glue:**
   - `online_nrc.loft` wastes **81.5%** of its file copy-pasting 16 `Unused*Rd`/`Unused*Wr` stubs 6× → fixing binding glue yields **`5.41×` `tok38` / `5.90×` lex** reduction.
   - `scenes/serenity_studies/cinema_looks/cinema.loft` manually wires 20 `.wgsl` file-include `{{HOLE}}`s → WGSL `#import` yields **`6.13×` `tok38` / `7.23×` lex** reduction.
   - `stdlib/post/optics.loft`, `display.loft`, and `optics.wgsl` had **3-way drifting AgX** and **2-way drifting OpenDRT** because `.loft` couldn't cleanly reference `.wgsl` libraries without inline `wgsl(...)` copy-paste!
   - `frame_pass.rs:47-53` (`scan_holes`) runs `split_once("{{")` blindly inside `//` comments → triggered `E520` nesting overflow today!

### Q2: *Why did you say we'd lose iteration speed? Don't we just update the Loft engine ONCE (one Rust rebuild), and then Loft compiles fast with fewer tokens?*
**Brutally honest split verdict (and owning where the earlier reply was sloppy):**
- **Where the earlier reply was sloppy:** It blurred *pivoting off Loft to C++/Vulkan* with *doing one surgical Rust compiler upgrade*.
- **Where your intuition is 100% RIGHT (High-ROI "One Rebuild"):**
  Doing **ONE** small, surgical compiler rebuild (`~+290 LOC` added, `−222 LOC` dead code deleted = **`+68` net `crates/` LOC**) to fix the **`.loft ↔ .wgsl` boundary seams** DOES pay off immediately and permanently:
  - Scene/WGSL edits iterate in **`4.3–16.3 ms` warm / `0.33–0.96 s` cold** (`loft check` / `POST /reload`) with zero Rust rebuilds.
  - That single rebuild captures the **`5.4×–7.2×` glue token reduction**, kills `E520` comment traps, kills `SrcTex` hardcoding, kills 3-way shader drift, and runs Naga validation cleanly on expanded passes.
- **Where your intuition BREAKS DOWN (The "One Rebuild" Fallacy):**
  Extending `.loft` to *replace* WGSL for compute/post/color kernels is **NEVER one rebuild**. Every new GPU paper or hardware primitive (`f16`, `bitcast`, `pack2x16float`, `arrayLength`, `var<workgroup>`, `subgroupAdd`, `atomic<i32>`, `textureLoad`, `mat3x3f`, array literals, `loop`/`break`) forces another `crates/` PR touching 6–7 crates under `wildcard_enum_match_arm = "deny"` (`incremental = false` + `keel_gate_acquire` locks), recreating the `rust-gpu`/Slang/Taichi trap where you can't prototype a GPU paper until you patch your own compiler first.

---

## 3. Round 2 Key Concessions & Empirical Debunkings (How the Debate Converged)

| Claim from Round 1 | Round 2 Empirical Audit | Outcome |
|---|---|---|
| **Neon #1:** Port Bucket A (`optics`, `grade_aov`, `lut_jacobian`) into `.loft` for ~250 LOC & 47% `stdlib/post/` cut | **Debunked by Neon #2 + Conceded by Neon #1:** Pure-math `.loft` only gets `1.07×–1.11×` tokens; Neon #1's "After" code didn't parse (`*=`, GPU defaults, missing `bitcast`); true LOC cost is `480–1,000+` under `wildcard_enum_match_arm = "deny"`; 47% cut was comment-stripping + deleting duplicate shims (which WGSL `#import` gets for 0 new math types). | **Conceded (4–0):** Keep Bucket A in `.wgsl`; delete drifted `.loft` copies. |
| **All 4 papers (R1):** Auto-emit `.loft` `table` row `struct`s into `.wgsl` and delete them from `.wgsl` files | **Footgun caught across R2:** Removing structs/bindings from `.wgsl` breaks standalone `naga file.wgsl` / `wgsl-analyzer` linting (which caught the `meta` keyword bug today!). | **Resolved (4–0):** Keep pure library `.wgsl` files 100% standalone-Naga-valid; either verify ABI field-by-field via Naga OR pair preamble injection with **`loft wgsl-check`** in the exact same PR. |
| **Helium #2:** Unlocking 3D `target` (`ImageDimension::D3`) at `frame_pass.rs:404` is a "~15 LOC" fix | **Debunked by Neon #2 & Helium #1:** `initialize.rs:252` is `bake_tex`-only; `TargetExtent::Fixed(u32, u32)` is hardcoded 2D across 5 crates (`~110–150 LOC`), and HW 3D tex sampling is trilinear, not Sakamoto 4-tap tetrahedral. | **Deferred:** Cut from PR #1. |
| **Neon #1:** Offset seam PR 10:1 with `−1,500 to −2,200 LOC` instant deletions (`refine.rs`, `naga_ir`, `loft-native`) | **Debunked by Neon #2:** `naga_ir` is live (`bake_tex.rs:25`, `authored_compute.rs:438`); `refine.rs` is 177 LOC and wired (`loft-passes/src/lib.rs:64`). Only **`−222 LOC`** (`kernel_units.rs` −112 + dead `lower_vertex_fragment_module` −110) is safely deletable in PR #1. | **Adjusted:** Bundle the verified `−222 LOC` deletes to keep PR #1 near-flat (`+68` net `crates/` LOC). |
| **Helium #1 (R1):** Blanket `10k LOC` freeze blocks even `log2`/`exp2`/`round` | **Conceded by Helium #1 (R2):** `Exp2`/`Log2`/`Round` already have `Direct(...)` WGSL lowerings and are merely stuck as `Poly(Unchecked)` at `loft-builtins/src/lib.rs:226-231` (~25 LOC, 0 new `Ty` variants). | **Included (4–0)** in PR #1. |

---

## 4. The Clean Two-Language Boundary Contract

| Layer | Owner | Why |
|---|---|---|
| **Pass DAG, targets, tables, `param`s, schedules, SDF `kind` queries, `@Space` / Lipschitz / AD / `Det` contracts, unit tests** | **`.loft`** | Real `5×–10×` leverage; typed contracts; fast `4–16 ms` warm checks; no GPU boilerplate. |
| **All leaf pixel/post/compute kernels & pure GPU math libraries (`optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `atrous_split.wgsl`, `online_nrc.wgsl`, raymarchers)** | **`.wgsl`** | Zero abstraction tax; full hardware access (`f16`, atomics, `bitcast`, subgroups, barriers); peak LLM pretraining accuracy; direct Naga diagnostics; zero duplicate `.loft` copies. |
| **Seam between `.loft` and `.wgsl`** | **Small, strict preprocessor + Naga validator in `crates/`** | Comment-safe `#import`, explicit binding aliasing, unused-binding pruning, ABI verification, zero `{{HOLE}}` template soup. |

---

## 5. Consensus Blueprint: The ONE Surgical Engine PR (`+68` Net `crates/` LOC)

If we greenlight **ONE** Rust compiler PR, the panel converged on this exact highest-ROI scope (and zero scope creep):

| # | Change | Exact Location | Est. LOC | Measured Payoff |
|---|---|---|---:|---|
| 1 | **Comment-safe `scan_holes` + WGSL `#import "rel/path.wgsl"`** (topological dedup + provenance) | `crates/loft-passes/src/frame_pass.rs` | `~+100` | **`6.13×` `tok38` / `7.23×` lex** on `cinema.loft`; kills `E520` comment bugs & 3-way `optics`/`display`/`lut` drift |
| 2 | **Explicit pass binding aliases** (`reads [SrcTex: src_tgt]`) **+ per-entry Naga unused-binding/hole pruning** | `crates/loft-passes/src/{frame_pass,authored_compute}.rs` | `~+110` | **`5.41×` `tok38` / `5.90×` lex** on `online_nrc.loft` (kills 81.5% dummy stub waste & `SrcTex` lock-in) |
| 3 | **`loft wgsl-check` (no-GPU Naga check on expanded pass shaders) + field-level Naga ABI check** | `crates/loft-cli` + `crates/loft-passes` | `~+35` | Catches `meta`-style WGSL bugs & struct drift in `<50 ms` without breaking standalone `naga file.wgsl` |
| 4 | **Tiny half-wired hygiene fixes:** promote `Exp2`/`Log2`/`Round` out of `Poly(Unchecked)`, allow `super::` imports, add raw binary `POST /table` | `loft-builtins/src/lib.rs:226`, `loft-check/src/source.rs:256`, `tools/loft-tools/src/serve.rs:197` | `+45 crates/` (`+30 tools/`) | Unblocks `.loft` SDF/math `log2`/`exp2`/`round`, cross-folder scene reuse, and fast binary LUT/table uploads |
| 5 | **Verified dead-code offset + stdlib cleanup:** delete `kernel_units.rs` (`−112`), dead `naga_ir::lower_vertex_fragment_module` (`−110`), and duplicated inline `wgsl(...)` bodies in `optics.loft` / `display.loft` | `crates/loft-emit`, `crates/loft-passes`, `stdlib/post/` | **`−222` `crates/`** | Keeps the entire PR near-flat at **`~+68` net `crates/` LOC** while deleting live shader drift |

### Hard-Ban List (4–0 Unanimous — DO NOT BUILD INTO `crates/`)
- **No porting** `optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `atrous_split.wgsl`, or `online_nrc.wgsl` into `.loft`.
- **No new GPU `Ty` variants** in `.loft`: no `VecBool`, `vec2i`/`vec3u`, `mat3x3f`/`mat4x4f`, `f16`.
- **No GPU systems syntax** in `.loft`: no `bitcast`, `pack2x16float`, `unpack2x16float`, `arrayLength`, `var<workgroup>`, atomics, barriers, non-`law` storage writes (`Buf[i] = x`), `textureLoad`/`textureStore`, `loop`/`break`, or `@vertex`/`@fragment` wiring.
- **No stripping structs out of `.wgsl` files** unless `loft wgsl-check` ships in the same PR (keep library `.wgsl` files standalone-Naga-valid).
- **No 3D `target` refactor (`~110–150 LOC`)** bundled into PR #1 (storage-buffer tetrahedral LUT already works and is mathematically superior to HW trilinear 3D textures).
