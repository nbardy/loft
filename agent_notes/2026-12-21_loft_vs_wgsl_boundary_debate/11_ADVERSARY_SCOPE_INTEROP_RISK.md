# Adversary #4 Audit: Core-Budget Math, External Interop & Execution Risk

**Auditor:** Adversary #4 (Gemini Helium High — Core-Budget Enforcer, Interop & Execution-Risk Critic)  
**Target:** [07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/agent_notes/2026-12-21_loft_vs_wgsl_boundary_debate/07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md)  
**Verdict:** **REJECT AS-WRITTEN (NO-GO).** The core architectural direction (`naga::Module` IR linking + `use wgsl` reflection + standalone-valid `.wgsl`) is sound — **but the spec's LOC ledger is ~15,000 lines of phantom deletions, its interop story ignores ~37.7k LOC of existing `extras/` and `tools/` code plus a hard `LOFTB001`/`BrowserWebGpu` serialization blocker, and its wave order puts the IR rewrite ahead of the test harness meant to gate it.**

*0 LOC modified in `crates/`.* All measurements taken directly on disk in `/Users/nicholasbardy/git/_wt/serenity-cinema-looks/` at HEAD `0687425d`.

---

## 1. Forensic LOC Audit: `27,667 → ~10,987` Is ~15k LOC of Fiction

### 1.1 Three Conflated Baseline Metrics (+ Hidden `extras/` & `tools/`)

The spec mixes `scc` Code counts (`BLUEPRINT.md`), raw line counts (`05_CONSENSUS`), and outdated Nov 27 file inventories. Measured exact on disk:

| Crate | Raw Lines (`src/**/*.rs`) | `scc` Code (`tools/lines.py`) | Non-Test Code (`src/`) | Inline `#[cfg(test)]` Raw | External `tests/` Raw |
|---|---:|---:|---:|---:|---:|
| `loft-check` | 4,839 | 4,466 | 4,455 | 3 | 96 |
| `loft-passes` | 4,125 | 3,856 | 3,762 | 95 | 3,989 |
| `loft-runner` | 3,711 | 3,409 | 3,409 | 0 | 1,707 |
| `loft-eval` | 3,507 | 3,244 | 3,125 | 128 | 125 |
| `loft-emit` | 2,938 | 2,721 | 2,721 | 0 | 572 |
| `loft-parse` | 2,602 | 2,365 | 2,352 | 0 | 200 |
| `loft-cli` | 2,403 | 2,242 | 2,162 | 80 | 1,487 |
| `loft-ir` | 914 | 799 | 799 | 0 | 279 |
| `loft-std` | 782 | 696 | 696 | 0 | 157 |
| `loft-native` | 575 | 526 | 512 | 14 | 62 |
| `loft-format` | 527 | 455 | 455 | 0 | 176 |
| `loft-builtins` | 354 | 286 | 286 | 0 | 54 |
| `loft-abi` | 262 | 228 | 228 | 0 | 175 |
| `shared` (scc) | — | 10 | — | — | — |
| **Total `crates/`** | **27,539** | **25,303** | **24,962** | **320** | **9,079** |

**Also invisible to Spec `07`'s `27,667` headline:**
- **Non-`.rs` shader/script files inside `crates/*/src/`:** **566 lines** (`bvh.wgsl` 108, `mesh.wgsl` 125, `det.wgsl` 80, `segment_tiles.wgsl` 79, `energy.js` 64, `energy.in` 35, `world_ray_query.wgsl` 34, `inscatter.wgsl` 17, `volume_step.wgsl` 13, `slab.wgsl` 11).
- **Rust outside `crates/`:** **37,709 raw lines** — `tools/loft-verify/` (**13,281**), `tools/loft-tools/` (**10,726**), `tools/loft-audio/` (**5,309**), `extras/loft-gltf/` (**2,671**), `extras/loft-ipc/` (**2,564**), `extras/loft-postfx/` (**1,396**), `tools/loft-vir/` (**1,164**), `extras/loft-web/` (**445**), `tools/gates/` (**153**).
- **Grand total workspace Rust:** **`74,327` raw lines** (`crates/` src + tests + `extras/` + `tools/`).
- **Smuggled dependency:** [crates/loft-passes/Cargo.toml](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-passes/Cargo.toml#L13-L24) unconditionally compiles `extras/loft-gltf` (**2,671 raw LOC**) and re-exports it at [crates/loft-passes/src/lib.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-passes/src/lib.rs#L14) (`pub use loft_gltf as gltf;`) even though line 24 declares an empty `[features] gltf = []`.
- **Dead ratchet:** [tools/lines.py](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/tools/lines.py#L36-L44) still caps `Rust core` at **`33,895`**, caps `loft-runner` at **`3,474`** (only **65 lines** of headroom!), and checks a nonexistent path `crates/loft-cli/src/native`.

### 1.2 Wave-by-Wave Forensic Deletion Audit (Every Claimed Cut vs. Disk)

| Wave | Spec Claim (`+` / `−` / Net → Cumul.) | Exact Disk Reality & Phantom Cuts Exposed | Audited Estimate (`+` / `−` / Net) |
|---|---|---|---|
| **Baseline** | `27,667` | **`27,539` raw / `25,303` `scc` Code / `24,962` non-test code** (`−128` raw vs. spec; `−2,364` vs. `scc` Code). | **27,539 raw** *(25,303 scc)* |
| **Wave 1** | `+180` / `−2,980` = **`−2,800`** → `24,867` | **Phantom gap: ~2,116 raw LOC (3.4× overstated).**<br>• `kernel_units.rs`: **112 raw / 107 code** (`check.rs:6-7` only, 0 callers). Real delete.<br>• `refine.rs`: **177 raw / 168 code** *(NOT 310 from Nov 27 `BLUEPRINT.md`)*. Still wired at `loft-passes/src/lib.rs:68` & `pipeline/mod.rs:107`.<br>• `lower_vertex_fragment_module`: **51 lines** (`lower.rs:191-241`) + 4 (`mod.rs:37-40`) = **55 raw** *(NOT 110)*. Tested at `crates/loft-emit/tests/naga_ir.rs:307, 347`.<br>• `loft-native` fold: **575 raw / 526 code total**. Folding into CLI/runner keeps ~300–400 LOC of GPU session/headless driver; real dedup is only **~150–250 LOC**.<br>• *"inline tests/examples moved"*: **Already done.** `0` `examples/` dirs remain in `crates/*/`; only **320 raw** lines of `#[cfg(test)]` remain across all `crates/*/src/`. | **`+200 to +260` / `−864` max** = **`−600 to −664`** *(→ ~26.9k raw / ~24.6k scc)* |
| **Wave 2** | `+450` / `−6,950` = **`−6,500`** → `18,367` | **Phantom gap: ~4,500–5,100 raw LOC (mathematically impossible).**<br>Sum of **100%** of EVERY named file:<br>• `shade_schedule.rs` (88 raw / 48 nt_code) + `emit/shade_tiles.rs` (58 / 52) + `emit/paths.rs` (149 / 140) + `defaults.rs` (512 / 480) + `check/bsdf.rs` (62 / 52) + `naga_ir/bsdf.rs` (53 / 49) + `world.rs` (57 / 49) + `emit.rs` (852 / 799) + `frame_pass.rs` (446 / 418) = **`2,277 raw` (`2,099 nt_code`)**.<br>Even adding `emit/{lighting,thin,surface}.rs` (117) + `material_shape.rs` (143) + `scope.rs` (653) at 100% deletion only hits **`3,190 raw`**.<br>To cut `−6,950`, Wave 2 must delete **98.4% of ALL of `loft-emit` (2,938) + `loft-passes` (4,125) = 7,063 raw**, destroying `naga_ir/` (1,443), `authored_compute.rs` (604), `bundle.rs` (769), and `pipeline/` (913)!<br>Meanwhile `+450` understates `naga_reflect` + `naga_link` + BLAKE3 cache + `loft-check` symbol-table integration + `loft-format` updates (`+550–850` realistic). | **`+550 to +850` / `−1,800 to −2,600`** = **`−950 to −2,050`** *(→ ~24.8k–26.0k raw / ~22.6k–23.8k scc)* |
| **Wave 3** | `+720` / `−8,300` = **`−7,580`** → `10,787` | **Phantom gap: ~7,800 raw LOC (catastrophic error).**<br>• *"merge crates → `loft-lang` & `loft-runner`"*: **Moving files between `Cargo.toml` members deletes ~0–300 LOC of `lib.rs` glue, NOT 8,300 LOC.**<br>• *"relocate `loft-verify` twins"*: **Already done.** `tools/loft-verify/` already contains `cpu_twin/compute.rs` (1,013), `bvh_twin.rs` (301), `path_twin.rs` (212), `diff.rs` (290).<br>• **Internal `+LOC` contradiction:** Spec §4's own feature table sums to **`+880`** (`naga_fuse` 180 + `match`/`const`/if-`emit` 240 + `struct` returns/`[f;N]` 180 + `v3`/`p3@Space` 90 + `with_normal`/`mirror_x`/multi-word 150 + param schedules 40) — already **+160 over** Wave 3's `+720` budget.<br>• **`wildcard_enum_match_arm = "deny"` ([Cargo.toml](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/Cargo.toml#L23)) blast radius:** `Ty::` (**550 hits / 27 files**), `Stmt::` (**195 / 20 files**), `Item::` (**142 / 20 files**), `Expr::` (**93 / 17 files**). New AST/type variants force edits across `parse`, `check`, `eval`, `lip`, `ad`, `guard`, `emit`, `naga_ir`, and `passes`. Realistic `+LOC`: **`+1,000–1,500`**. | **`+1,000 to +1,500` / `−200 to −500`** = **`+500 to +1,300`** *(→ ~25.3k–27.3k raw / ~23k–25k scc)* |
| **Wave 4** | `+300` / `−100` = **`+200`** → `~10,987` | • `naga_ad` is estimated at `~220` in §5 vs. `~250` in `06_BREAKTHROUGH` — realistically **`+350–600`** for SSA dual numbers over pure functions, locals, `Select`, `Call`, and unsupported-op diagnostics.<br>• `−100` deletion is **completely unnamed**.<br>• `loft test --gpu` (`+80`) is realistic *if* it reuses `loft-runner` headless compute. | **`+430 to +680` / `0`** = **`+430 to +680`** *(→ ~25.7k–28.0k raw)* |

### 1.3 Additional Internal Contradictions in Spec `07`
- **4-Crate Target Sum Mismatch:** `loft-ir` (1,100) + `loft-lang` (5,500) + `loft-runner` (2,400) + `loft-cli` (1,500) = **`10,500`**, contradicting Wave 3 (`10,787`) and Wave 4 (`~10,987`).
- **Missing `loft-runner` Cut Plan:** `loft-runner` (3,711 raw / 3,409 scc) + `loft-std` (782 raw / 696 scc) = **`4,493 raw` (`4,105 scc`)**. Spec `07` gives **zero** file-level deletions explaining how it drops by **`−1,705 scc Code`** to `2,400` while *adding* `loft test --gpu`.
- **Compile-Speed Regression Disguised as a Win:** Spec `07` Invariant 1 promises *"incremental Rust `cargo check` ≤ 3 s (4 crates instead of 13)"*. **False on two counts:** (1) [Cargo.toml](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/Cargo.toml#L34) sets **`incremental = false`** in `[profile.dev]`; (2) merging 6 crates (`parse`, `check`, `eval`, `emit`, `passes`, `builtins` = **16,456 `scc` Code**!) into ONE monolithic `loft-lang` crate **destroys crate-level parallelism** and recompiles the entire compiler on every 1-line edit to `check.rs` or `naga_fuse`!
- **Stale Version References:** Spec `07` cites `Execution v3` twice (lines 16, 86), even though [crates/loft-ir/src/execution.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-ir/src/execution.rs) is already on **`pub const VERSION: u32 = 4;`** (landed in `0efbf044`).

> **Bottom line:** Executing Spec `07` as written finishes around **`~23,000–25,500` raw LOC (~`21,000–23,500` `scc` Code)** — **2× over the `~10k` core budget** — unless you either (a) stop pretending crate merges delete code and write a real file-level cut plan for `check.rs` (1,948), `parser.rs` (1,734), `eval.rs` (1,603), `runner` (3,711), and `loft-cli` (2,403), OR (b) revise the realistic steady-state core target honestly (e.g., `~18k–20k` raw while `naga_ir` replaces `emit.rs`).

---

## 2. External Interop Blind Spots

### 2.1 **CRITICAL BLOCKER: `LOFTB001` Cannot Serialize `naga::Module` — And `BrowserWebGpu` Still Needs WGSL**
Spec `07` repeatedly claims *"direct `wgpu::ShaderSource::Naga` skips WGSL text round-trips"* and treats `naga_link` as pure runtime IR delivery. Checked directly on disk:
1. **Native `loft-runner` already does `ShaderSource::Naga`:** [crates/loft-runner/src/encode.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-runner/src/encode.rs#L254-L263) already passes `wgpu::ShaderSource::Naga(Cow::Owned(shader.ir))` on native targets — **AND explicitly falls back to UTF-8 `wgpu::ShaderSource::Wgsl(&blob.bytes)` when `cfg!(target_arch = "wasm32")` and `backend == BrowserWebGpu`** (lines 255–260). So stripping WGSL text from `ModuleBlob` **breaks browser WebGPU!**
2. **`LOFTB001` hard-rejects non-WGSL bundles:** [crates/loft-format/src/bundle.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-format/src/bundle.rs#L9) defines only `const HAS_WGSL: u32 = 2;`. Line 86 rejects `flags & !HAS_WGSL != 0`, and `validate_wgsl` (line 156) returns `BundleError::Shader(..., "expected portable WGSL")` for anything except `ShaderTarget::Wgsl`.
3. **`loft-runner` refuses serialized `NagaIr`:** [crates/loft-runner/src/schedule.rs](file:///Users/nicholasbardy/git/_wt/serenity-cinema-looks/crates/loft-runner/src/schedule.rs#L155) only accepts `ShaderTarget::NagaIr` if pre-supplied in memory (`supplied.remove(&blob.id).ok_or(RunnerError::Unsupported("Naga IR requires an in-memory module"))`).
4. **Mismatched `naga` feature flags:** `crates/loft-passes/Cargo.toml:21` enables `naga = { features = ["serialize", "wgsl-out"] }`, whereas `crates/loft-format/Cargo.toml:12` and `crates/loft-runner/Cargo.toml:17` do **NOT** enable `serialize` (and `loft-format` doesn't even enable `wgsl-out`). Plus `naga_capabilities()` is **copy-pasted verbatim** in `crates/loft-format/src/bundle.rs:138-149` and `crates/loft-passes/src/shader.rs:27-37`!

**Required decision (missing from Spec `07`):** Either keep `LOFTB001` storing canonical `naga::back::wgsl::write_string` WGSL bytes (compiler-free, portable, `BrowserWebGpu`-safe, human-readable, zero ABI break — just admit `.loftb` reload pays WGSL parse once!) OR specify `LOFTB002` + `COMPILER_ABI = 2` + `naga` `serde`/`bincode` wire format in `loft-format` (breaking cached `.loftb`s and freezing `naga =30.0.1` wire compatibility into disk artifacts!).

### 2.2 `loft-cli` (`2,403` LOC) vs. `tools/loft-tools` (`10,726` LOC) & `loft-verify` (`13,281` LOC) Duplication
Spec `07` ignores **`tools/loft-tools/`** completely (except one passing reference to `serve.rs:197`) — even though it is **4.46× larger** than `loft-cli` and duplicates its core UX with diverging flags and behavior:

| Capability | `crates/loft-cli/src/` | `tools/loft-tools/src/` | `tools/loft-verify/src/` |
|---|---:|---:|---:|
| `inspect` | `inspect.rs` (184) | `inspect.rs` (**2,287**) | — |
| `render` | `render.rs` (197) | `render.rs` (**1,990**) | — |
| `clip` | `clip.rs` (201) | inside `render.rs` | — |
| `export` / `.glb` | `glb.rs` (221) | `export.rs` (**944**) | — |
| `diff` | shells out to `loft-verify` | `diff.rs` (**93**) | `diff.rs` (**290**) |
| `serve` / HTTP live | *missing* | `serve.rs` (279) | — |

That is **5 separate overlapping `render`/`inspect`/`diff`/`export` implementations** (including **3 `diff`s**!). External users and agents have no single authoritative CLI contract.

### 2.3 Missing / Unspecified Ecosystem Interop Contracts
- **Already-built `extras/` completely ignored:**
  - `extras/loft-web/src/lib.rs` (**445 raw**) already wraps `Runner` into WASM `LoftView` (`open`, `offscreen`, `device`, `queue`, `buffer`, `texture`, `create_ping_pong_buffers`). Spec `07` never verifies how `naga_link` / `use wgsl` / `BrowserWebGpu` interacts with `LoftView`.
  - `extras/loft-ipc/` (**2,564 raw**) already implements POSIX SHM/UDS multi-rate ML mailbox IPC (`shm.rs`, `uds.rs`, `native_gpu.rs`, `bridge.rs`). Spec `07` never mentions it, proposing only HTTP `POST /table` (`serve.rs:197`, JSON-only today!) for binary exchange.
- **Python / NumPy / PyTorch / RL tensor exchange:** Zero native `.npy`/`.npz`/`.safetensors`/DLPack/PyO3 support in `crates/` or `tools/loft-tools/` (only 2 incidental `npy` mentions in `extras/loft-postfx/src/transmission.rs`). For RL and neural LUT training (`future_directions` §2.4), JSON-over-HTTP `POST /table` is slow and `extras/loft-ipc` isn't bridged into `loft-tools serve` or documented as the canonical tensor contract.
- **Asset IO formats (`.cube` / EXR / HDR / PNG / `.glb`):**
  - `.cube` LUTs: Python-only (`tools/import_lut.py`, 1,767 lines); zero Rust loader.
  - `.exr` / OpenEXR HDR I/O: **0 files** use `openexr` (only 1 incidental match in `extras/loft-gltf/src/pbr_pack.rs`). `loft` CLI writes PNG/WebP only — no standard linear HDR exchange format for cinema/VFX pipelines (`ACES`/`OpenDRT`/`LUT` grading round-trips).
  - `.glb`: Split across `extras/loft-gltf` (2,671 raw, unconditionally pulled into `loft-passes`!), `crates/loft-cli/src/glb.rs` (221), and `tools/loft-tools/src/export.rs` (944).
- **Standalone Rust host embedding (`Runner::attach`):** Exists in `loft-runner`, *but* there is no clean compiler-free C/WASM/Python ABI boundary specified if `naga::Module` replaces WGSL in `.loftb`.

---

## 3. Wave Sequencing & Execution-Risk Audit

### 3.1 Why `BLUEPRINT.md` (Nov 27) Didn't Hit `~10k` — And Why Spec `07` Repeats the Exact Trap
First, correct the record on what actually happened since Nov 27 (`f858d61f`):
- It was **NOT** a slow stall — there were **1,411 commits**!
- `crates/` actually fell **`29,362 → 25,303` `scc` Code (`−4,059`, NOT `−1,695`)**, largely thanks to one real trim pass: `f6cc8902` (`55 files, +3,284 / −9,042 = −5,758 lines`).
- **Then why are we still 2.5× over `~10k`?** Two exact failure modes:
  1. **Relocation shell game:** Moving `bvh/twin.rs`, `path_twin.rs`, `compute_twin.rs`, `diff.rs`, `examples/`, and `loft-gltf` out of `crates/` shrank the `crates/` numerator while **leaving `37,709` raw Rust lines outside `crates/`**.
  2. **Feature wave expansion outran cleanup 2:1:** Immediately after `f6cc8902` (`−5,758`), `0efbf044` (`+8,928` net) and `2717ab52` (`+10,892` net) poured **`+19,820` net lines** into `crates/`, `extras/`, and `tools/loft-tools/`.
- **Why Spec `07` will stall the exact same way:** It bundles **massive net-new language surface** (`use wgsl`, named ports, `|>`, `match`, `const` arrays, `if` over `emit`, `struct` returns, `[f; N]`, `v3`/`p3@Space`, `with_normal`, `mirror_x`, `naga_ad`, `loft test --gpu`) in the *same* waves as deletions that are mostly phantom — and keeps `tools/lines.py` ratcheted at `33,895`.

### 3.2 Fatal Wave-Ordering Bugs
1. **`loft test --gpu` is in Wave 4 instead of Wave 0/1.** Rewriting the entire shader lowering/linking pipeline (`Wave 2: naga_link`) and adding pointwise pass fusion (`Wave 3: naga_fuse`) *before* shipping the `<30 ms` real-GPU test harness means flying blind against silent `f32`/`f16`/bitcast/rounding/binding regressions across 168k LOC of `stdlib/` + `scenes/`! Move `loft test --gpu` to **Wave 1** (or **Wave 0.5**).
2. **Wave 2 couples TWO unrelated mega-refactors into one unmergeable PR:**
   - **(a)** Building `naga_reflect` + `naga_link` + migrating `stdlib/post/`, `online_nrc`, `cinema.loft` (new IR middle layer).
   - **(b)** Demoting Era-1 hardcoded renderers (`shade_schedule.rs`, `emit/shade_tiles.rs`, `emit/paths.rs`, `defaults.rs`, `bsdf.rs`, `world.rs` → `stdlib/render/`) + retiring legacy `emit.rs` (852 LOC).
   Combining (a) and (b) guarantees a multi-week PR that breaks `out/spark_pairs/` (111/111) and `tools/check.sh full` RGBA hashes simultaneously with zero bisection boundary. **Decouple them cleanly:** Era-1 demotion into `stdlib/render/` doesn't even depend on `naga_link`!
3. **`naga_ad` does NOT belong in core `crates/`.** It adds `+350–600` non-trivial SSA-transform LOC (with zero existing consumers beyond replacing one small hand-written `stdlib/post/lut_jacobian.wgsl`) while the repo is still **2.5× over the `~10k` LOC budget**. Move `naga_ad` to `extras/loft-naga-ad/` (or defer permanently until `crates/` is actually `≤ 12k scc Code`).
4. **4-Crate Collapse is anti-leverage under `incremental = false`.** Keep the existing crisp crate boundaries (only folding `loft-native` into `loft-cli`/`loft-runner` and optionally merging `loft-std` into `loft-runner` if it removes real boilerplate). Do **NOT** smash 6 compiler crates into a 16k-LOC `loft-lang` monolith.

---

## 4. Concrete Patch List for `07_LOFT_V2_IR_AND_ERGONOMICS_SPEC.md`

1. **Fix the Baseline & LOC Ledger (§1, §5, §6):**
   - Report **both** `scc` Code (**`25,303`**) and raw `src/**/*.rs` (**`27,539`**) — plus track `extras/` (**7,076** raw) and `tools/loft-tools/` (**10,726** raw) as a secondary workspace metric so relocations aren't counted as deletions.
   - Replace the phantom `−2,980 / −6,950 / −8,300` deletions with the audited table above (`Wave 1 ≈ −600`, `Wave 2 ≈ −1,000 to −2,000`, `Wave 3 ≈ +500 to +1,300` if new syntax ships without matching cuts).
   - **Update `tools/lines.py` immediately in Wave 0** (`33,895 → 25,500` ratchet, fix dead `crates/loft-cli/src/native` path, and step the ratchet down after every merged wave — **no upward ratchet allowed**).
   - Fix `Execution v3` → **`Execution v4`**.
   - **Drop the 4-crate collapse** (`loft-lang` monolith) until `incremental = true` is verified faster; fix the `10,500` vs `10,987` table mismatch.
2. **Add an Explicit `.loftb` / WebGPU / Interop Contract (§3D):**
   - Decide explicitly: **`LOFTB001` stores canonical `naga::back::wgsl` text** (preserves `BrowserWebGpu` at `encode.rs:258-260`, compiler-free validation in `loft-format`, zero ABI break, human readability) — while **in-memory** live compile/hot-reload skips WGSL text via `ShaderSource::Naga`. (Defer `LOFTB002` binary `naga::Module` serialization until proven a real bottleneck.)
   - Deduplicate `naga_capabilities()` between `loft-format/src/bundle.rs:138` and `loft-passes/src/shader.rs:27`.
   - Gate `extras/loft-gltf` behind the already-declared `[features] gltf` in `crates/loft-passes/Cargo.toml:24` (or keep it out of `loft-passes` default deps).
   - Document `extras/loft-web` (`LoftView`) and `extras/loft-ipc` (SHM/UDS ML mailbox) as first-class interop surfaces; define one binary tensor contract (`.npy` / raw `POST /table` + `loft-ipc` bridge) and add `.exr` HDR I/O via `extras/` or `loft-tools`.
   - Deduplicate `loft-cli` vs `tools/loft-tools` vs `loft-verify`: pick **one** owner per verb (`diff`, `inspect`, `render`, `export`/`glb`, `serve`) and delete the dead twin copies.
3. **Resequence the Waves for Safe, Bisectable Shipping (§5):**
   - **Wave 0 (0 Rust LOC):** `stdlib/post/pipeline.{loft,wgsl}`, delete drifted `optics.loft`/`display.loft` twins, `tools/wgsl_lint.py`, **and tighten `tools/lines.py` ratchet to `25,500`**.
   - **Wave 1 (Gate + Quick Fluency + Verified Dead Code, `~−400 to −600` net):** **`loft test --gpu` (+80) FIRST**, `loft wgsl-check` (+35), `super::` + `Exp2`/`Log2`/`Round` + GPU `struct` ctors, raw binary `POST /table` (`tools/`), multi-word motion readback, **plus delete** `kernel_units.rs` (`−112`), `refine.rs` (`−177`, updating 2 call sites), `lower_vertex_fragment_module` (`−55`, updating 2 tests), inline `#[cfg(test)]` (`−320`), and fold `loft-native` (`~−200` dedup).
   - **Wave 2A (`naga::Module` IR Core ONLY, `~+450–700` net):** `naga_reflect` (`use wgsl`) + `naga_link` (merge + named port rebind + per-entry DCE) + emit canonical WGSL for `LOFTB001`/`BrowserWebGpu` + `ShaderSource::Naga` in-memory. Migrate `stdlib/post/`, `online_nrc`, `cinema.loft`. **Zero renderer demotions in this PR.**
   - **Wave 2B (Era-1 Demotion & Legacy Emitter Delete, `~−1,600 to −2,200` net):** Move `shade_schedule.rs`, `emit/shade_tiles.rs`, `emit/paths.rs`, `defaults.rs`, `bsdf.rs`, `world.rs` → `stdlib/render/`; delete legacy `emit.rs` (852) and `scan_holes`/`fill` in `frame_pass.rs` once zero consumers remain.
   - **Wave 3 (Highest-ROI Additive Syntax + `|>` Fusion — Strict 1-for-1 Budget):** Ship `naga_fuse` (`|>`) + `v3/p3@Space` + `match`/`const` arrays/`if` over `emit` + `struct` returns/`[f; N]` as **separate small PRs**, each gated by `loft test --gpu` and `tools/check.sh full`.
4. **Ruthless Cut List (Move Out of Core `crates/` Immediately):**
   - **Cut `naga_ad` from core `crates/`** → optional `extras/loft-naga-ad/` or defer until `crates/` `≤ 12k scc Code`.
   - **Cut the 4-crate collapse (`loft-lang` monolith)** → slows builds under `incremental = false` and deletes ~0 real LOC.
   - **Cut `LOFTB002` binary `naga::Module` disk format** → keep portable WGSL in `LOFTB001` (already required by `BrowserWebGpu`!).
   - **Cut `with_normal` / `mirror_x` compiler builtins** unless proven impossible as ordinary `stdlib/` combinators.
