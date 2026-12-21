# Round 1 — Empirical Compiler & Token-Economics Audit (`03_NEON_COMPILER_AND_TOKEN_AUDIT.md`)

**Debater #3:** Gemini Neon (Empirical Compiler & Token-Economics Auditor)  
**Worktree audited:** `/Users/nicholasbardy/git/_wt/serenity-cinema-looks`  
**Rule compliance:** 0 LOC modified in `crates/`, `stdlib/`, or `scenes/`. Every claim below is verified directly against source files, line numbers, and reproducible byte/token measurements.

---

## Executive Verdict (Zero Glazing)

Porting GPU math & compute kernels from `.wgsl` into `.loft` **fails every single quantitative criterion in `docs/PHILOSOPHY.md`**:

1. **It fails the §4 "3× Token Reduction" bar by nearly 3×.** Pure GPU vector math in `.loft` (`let`/`var`/`if`/`mix`/`clamp`/`smoothstep`/`dot`/`v3`) is syntactically isomorphic to WGSL. Measuring code-only tokens on real `stdlib/post/` files yields **`1.04×–1.11×`** (at best — even *after* adding 6 new compiler features) and **`0.66×–0.79×`** (a **token regression**) in today's `.loft` when working around missing integer vectors and vector `select`.
2. **Where the 3×–10× token reduction ACTUALLY lives is pass-graph, binding, ABI, and `#import` glue** — NOT kernel math:
   - `stdlib/lighting/online_nrc.loft` wastes **81.5% of its bytes (9,617 of 11,796 B)** copy-pasting 13 template holes and `Unused*Rd/Wr` dummies 7 times across 5 passes × 2 tiers (**`5.41×` byte/tok38 reduction, `5.90×` lexeme reduction** via binding inference + tier presets, with 0 kernel rewrites).
   - `scenes/serenity_studies/cinema_looks/cinema.loft`'s `trace_mesh` spends **1,466 B (386 tok38)** manually wiring 20 `.wgsl` include holes (**`6.13×` tok38 / `7.23×` lexeme reduction** via compiler-resolved WGSL `#import`).
   - `stdlib/post/optics.loft` duplicates `opendrt_display` and `agx_punchy_display` as raw `wgsl(...)` islands alongside `optics.wgsl` (**2,069 B / 545 tok38** of pure cross-boundary duplication tax).
   - `stdlib/post/lut.loft` + `lut.wgsl` duplicate all 4 ABI structs byte-for-byte (**`2.21×` reduction** + eliminates `E520_STRIDE_MISMATCH` bugs by auto-injecting `.loft` `struct` layouts into WGSL).
3. **Rebuilding `.loft` into a WGSL replacement would explode `crates/` further away from the `~10k` LOC target.** `crates/*/src/` is already **27,667 non-test LOC** (2.77× over the `~10k` target in `PHILOSOPHY.md` §6). Closing the compiler gaps needed to port just the 5 audited kernels requires **~2,850–4,250 net new LOC in `crates/`** (due to `wildcard_enum_match_arm = "deny"` across 7 crates + `grammar/loft.lark` + `loft-eval` + `naga_ir` + `docs/spec_cards/`), pushing Rust core above **30.5k–31.9k LOC** — right up against the `33,895` emergency ratchet in `tools/lines.py:41` — for a **`1.04×–1.11×`** math-kernel token change.
4. **The "one rebuild → faster iteration" hypothesis is empirically backwards for shader authoring.** `stdlib/` (74.2% WGSL) and `scenes/` (58.9% WGSL) already iterate in **`4.3–16.3 ms` warm / `0.33–0.96 s` cold** via `loft check` and `loft-tools serve` `POST /reload` with **0 Rust rebuilds**. Conversely, touching `crates/loft-parse`, `loft-check`, or `loft-builtins` triggers `Cargo.toml`'s `incremental = false`, serialized machine-wide `keel_gate_acquire` locks, reverse-dependency workspace rebuilds, `wasm32` checks, and compiler-surface bugs (5 of which are already latent in this worktree today).

**The sharp architectural line:** Keep `.loft` where it delivers **3×–20× leverage** (`kind` row tables, `shape(q,n)` CSG+BSDF fusion, `@Space` affine checks, interval/Lipschitz bounds, AD, stage-0 `build`/`emit`, `table`/`target`/`pass` graphs, determinism & tier contracts). Keep `.wgsl` as the **first-class kernel language** for compute/post/rendering math — and spend **~350–550 LOC** fixing the **boundary** (WGSL `#import`, auto-injected `.loft` `struct`/binding preambles, per-entry hole pruning, and callable `.loft` helpers inside WGSL), NOT 3,000+ LOC reinventing WGSL inside `.loft`.

---

## 1. Compiler Ground-Truth Audit: What `.loft` Actually Compiles to WGSL Today

Audited directly from:
- `crates/loft-parse/src/{lex.rs,ast.rs,parser.rs}`
- `crates/loft-builtins/src/lib.rs`
- `crates/loft-check/src/{check.rs,infer.rs,prog.rs,source.rs,source/scope.rs}`
- `crates/loft-emit/src/{emit.rs,naga_ir/mod.rs,naga_ir/lower.rs,naga_ir/types.rs}`
- `crates/loft-passes/src/{frame_pass.rs,authored_compute.rs,shader.rs,bundle.rs,pipeline/lower_passes.rs}`

### 1.1 Exact Feature Inventory (What Works vs. Hard Compiler Walls)

| Feature | Parser (`loft-parse`) | Checker (`loft-check`) | Lowering (`loft-emit` / `loft-passes`) | Empirical Ground Truth (`file:line`) |
|---|---|---|---|---|
| **Scalar & Float Vecs** | `f`/`f32`, `u`/`u32`, `i`/`i32`, `bool`, `v2`/`v3`/`rgb`/`v4` | `Ty::{F32,U32,I32,Bool,VecN(2..=4)}` | Emits `f32`/`u32`/`i32`/`vec{n}<f32>` | `parser.rs:1721`, `ast.rs:581`, `emit.rs:34` |
| **Integer & Bool Vecs** (`vec2i`, `vec2u`, `vec3u`, `vec3<bool>`) | **NO** | **NO** (`Ty::VecN` is `f32`-only) | **NO** | `ast.rs:585`, `check.rs:1866` |
| **Matrices** (`mat3x3f`, `mat4x4f`) | **NO** (`xf@A>B` is rigid yaw+trans only) | **NO** | **NO** (`LoftXform` only) | `ast.rs:587`, `check.rs:1165` |
| **Half precision (`f16`)** | **NO** (only `tier requires(f16)`) | **NO** | **NO** | `ast.rs:581`, `parser.rs:479` |
| **`let` / `var` / `=`** | `let x = e`, `var x = e`, `x = e` | Checked; `let` immutable | Emits `let`/`var` | `parser.rs:1388-1428`, `check.rs:856-905` |
| **Compound assign (`+=`, `-=`, `*=`, `/=`, `^=`)** | **NO** (`Stmt::Assign.op` is ALWAYS `None`!) | Ignored | Dead code (`op` never set by parser) | `lex.rs:22`, `parser.rs:1427`, `BLUEPRINT.md:45` |
| **Control flow: `for` / `while` / `loop` / `break` / `continue`** | ONLY `for v in lo..hi { ... }` (strict `<`, step `+1`) | `u32`/`i32` ascending range only | Emits `for (var v = a; v < b; v++)` | `parser.rs:1413-1425`, `emit.rs:161-165` (NO `while`, `loop`, `break`, `continue`, `<=`) |
| **`match` / `switch`** | `match x { 0 => expr, _ => expr }` (single expr/arm) | Numeric scalar selector | Emits WGSL `switch` | `parser.rs:1502-1531`, `emit.rs:239-256` (no multi-stmt arm blocks) |
| **Fixed arrays `array[T, N]`** | Type parses (`parser.rs:146`); **NO array literal or uninit `var`** | `Ty::Array(T, N)` checked; mutable local index assign allowed | Emits `array<T, N>` | `parser.rs:146,1585`, `check.rs:881` (**cannot construct** an `array[f, 16]` in `.loft`!) |
| **`struct` in GPU code** | Parses `struct S { ... }` | **E404: `record construction runs at build time`** | Only `naga_ir` can compose structs; checker blocks all runtime ctors! | **`check.rs:1280-1283`** (blocks `SplitFilm(d, s)`!) |
| **Vector `>`/`<` & vector `select`** | Parses `<`/`>` | Scalar `num` only (`check.rs:1833`); `select` requires scalar `Bool` (`check.rs:1916`) | Scalar `select` only | Blocks `select(a, b, c > vec3f(0.0031308))` & `any(q < vec2i(0))` |
| **Vector lane lvalue (`rgb[c] = x`)** | Parses | **REJECTED (`E003`)** — `Stmt::Assign` rejects `VecN` index target | N/A | `check.rs:881-891` |
| **`log2`, `exp2`, `round`** | Parses as call | **REJECTED (`E011: unknown function`)!** Marked `Poly(Unchecked)`! | `naga_ir` maps them, but checker blocks them first! | **`loft-builtins/src/lib.rs:249-255`**, **`check.rs:1397`** |
| **`bitcast`, `unpack2x16float`, `pack2x16float`, `arrayLength`** | **NO** (`bitcast<T>` & `&buf` don't parse) | **NO** (only `unpack_bf16x2` exists, not IEEE f16) | **NO** | `loft-builtins/src/lib.rs:321-353` |
| **`any`, `all`** | Parses as call | **REJECTED (`E011`)** (no `vecN<bool>`) | Dead branch in `naga_ir/lower.rs:747` | `check.rs:1397`, `naga_ir/lower.rs:747` |
| **Plain storage buffer write (`Buf[i].v = x`) in `kernel`/`@compute`** | Parses | **REJECTED (`E003` / `E501`)!** `self.ownership` is `None` outside `law`; `Index` only allows local `Ty::Array`! | **IMPOSSIBLE in `.loft` compute today!** Only `atomic_add` writes storage! | **`check.rs:870-895`** |
| **Atomics / Workgroup / Subgroups** | `kernel allow(atomics, workgroup, subgroups, dynamic_loops)` | `atomic_add(t[i].f, v)`, `workgroup_barrier()`, `subgroup_add(f\|u\|i)` | **NO `var<workgroup>`**, **NO `local_id` / `subgroup_invocation_id`**, **NO `atomic_store`/`atomic_exchange`** | `check.rs:1611-1657`, `emit.rs:384-396` |
| **Runtime `target` textures (`textureLoad`, `textureStore`, `textureDimensions`)** | `@compute`/`@fragment` parses `Image2D<rgba16f>` → `#gpu_handle:` | Resolves to opaque `Ty::Struct("#gpu_handle:...")`; **ZERO checked texture read/write/dim builtins!** | Only `bake_tex` `sample`/`sample_lod` works; `authored_compute.rs:150` rejects `StorageTex` | `parser.rs:799`, `check.rs:584,1320`, `authored_compute.rs:150` |
| **Uniforms (`frame.size`, `StepUniform`)** | Only `time` keyword | `time` → `f32` (`frame.eye.w`) | **NO `frame.size`**, **NO `step_u` (`@group(0) @binding(3)`)** | `check.rs:1079`, `emit.rs:285` |
| **`@vertex` / `@fragment` entrypoints** | Parses `@vertex`, `@fragment` | Checked in `check.rs:689` | `naga_ir::lower_vertex_fragment_module` exists (`naga_ir/mod.rs:36`) — **DEAD CODE: NEVER CALLED by `frame_pass.rs`!** `draw()` requires a `.wgsl` file string! | `frame_pass.rs:114-184`, `naga_ir/mod.rs:36` |
| **`wgsl(...) -> T { ... }` island** | Lexed as `Kind::Raw` (`lex.rs:113`), lifted to `#raw_file_lo` fn | Boundary types checked; `loft_user_*` resolved in `scope.rs:381`; banned in `Det` laws (`E504`) and `trace` (`E211`) | Spliced verbatim into WGSL emitter; parsed via Naga in `naga_ir/lower.rs:39` | `parser.rs:1557-1575`, `check.rs:172,184`, `emit.rs:124` |
| **`{{HOLE}}` template expansion & `@group(1)` binding** | Pass `dispatch("f.wgsl", ...)` / `draw("f.wgsl", ...)` | `frame_pass.rs` checks `reads`/`writes` & `E520_UNUSED_HOLE` & `E520_STRIDE_MISMATCH` via Naga reflection | Recursive text substitution (`MAX_NESTING = 8`), strips unused bindings per entry via Naga usage, remaps `@group` by `BindAccess` | `frame_pass.rs:193-355`, `bundle.rs:59-83` |
| **`use` module imports** | `use stdlib::a::b::{x}`, `as`, `*`, `self::...` | Links `.loft` modules into `Prog` with `loft_m_<hex>_<name>` mangling | **ZERO WGSL `#import` mechanism** — `.wgsl` fragments must be threaded manually through `{{HOLE}}` args on every pass! | `source.rs:248`, `scope.rs:23-25`, `frame_pass.rs:226` |

### 1.2 The Five Latent Compiler Half-Implementations Found in This Audit

Reading the actual compiler uncovered **5 concrete half-wired features** already sitting in `crates/`:
1. **`log2`, `exp2`, `round`** (`loft-builtins/src/lib.rs:249-255` + `check.rs:1397`): listed in `BUILTINS` and lowered in `naga_ir/lower.rs:924`, yet rejected with `E011` by the checker.
2. **`any` / `all`** (`naga_ir/lower.rs:747`): lowered in `naga_ir`, yet rejected with `E011` by the checker (no `vecN<bool>`).
3. **`Image2D<...>` / `StorageImage2D<...>`** (`parser.rs:799`, `check.rs:584`): parsed and resolved as `#gpu_handle:...`, yet zero intrinsics exist to read/write/size them.
4. **`naga_ir::lower_vertex_fragment_module`** (`naga_ir/mod.rs:36`): 90+ lines of `@vertex`/`@fragment` lowering exist in `loft-emit`, yet `frame_pass.rs` never calls it (`draw()` hard-requires a `.wgsl` file path).
5. **`Stmt::Assign.op`** (`ast.rs:394`): carried through AST and `emit.rs:141` and `naga_ir/lower.rs:429`, yet `lex.rs:22` and `parser.rs:1427` never lex or parse `+=`/`-=`/`*=`/`/=`.

---

## 2. Portability Audit & Capability Matrix (5 Real `stdlib/` Kernels)

Every line count below excludes comments and blank lines (`code LOC`) so comment density cannot skew percentages.

| Kernel (`stdlib/...`) | Total / Code LOC | Direct `.loft` Today | Workaround-Only (Bloated) | Hard-Blocked Today | Exact Blocking Features |
|---|---:|---:|---:|---:|---|
| **`post/grade_aov.wgsl`** | 144 / **89** | **86 (96.6%)** *(89 = 100% desugaring 3× `*=`) * | 3 (3.4%) | **0 (0.0%)** *(math)*; **100% blocked on WGSL-caller import** | Only 3× `*=` (trivial desugar). Real blocker: `print.wgsl` cannot `use` a `.loft` module without per-function `{{HOLE}}` plumbing. |
| **`post/optics.wgsl`** | 217 / **170** | **63 (37.1%)** | 71 (41.8%) | **36 (21.2%)** | `bitcast<vec2u>(vec2i)` (hard-blocks `optics_grain_octave` & `optics_silver_grain`); `mat3x3f`, `log2` (`E011`), `vec3<bool>` + vec-`select`, `vec2u`/`vec3u`/`vec2i`, `^=`/`*=`. |
| **`post/lut.wgsl`** | 326 / **279** | **32 (11.5%)** *(structs only; **0% of fns**)* | 123 (44.1%) | **124 (44.4%)** | 8× `const mat3x3f`, `log2`/`exp2` (`E011`), vec-`select`/`>`, multi-stmt `switch`, `vec3u`/`vec2i`, `unpack2x16float`, `bitcast<u32>`, `arrayLength(&...)`, `textureDimensions`/`textureLoad`, `@vertex`/`@fragment` wiring in `frame_pass.rs`. |
| **`lighting/online_nrc.wgsl`** | 470 / **409** | **59 (14.4%)** | 0 (0.0%) | **350 (85.6%)** | **Plain storage writes `Buf[i] = x` forbidden (`check.rs:870`)**; `var<workgroup>`; `enable f16` + `f16` + `subgroupAdd(f16)`; `StepUniform` (`@group(0) @binding(3)`); uninit local `array<f32, 16>`; vec lane assign `rgb[c] = x`; `atomicLoad`/`atomicStore` + raw `array<atomic<T>>`; `local_invocation_id`/`subgroup_invocation_id`; `loop`/`break`; `textureLoad`/`textureStore`/`textureDimensions`; storage-table params in helpers; `+=`. |
| **`render/atrous_split.wgsl`** | 128 / **110** | **29 (26.4%)** | 0 (0.0%) | **81 (73.6%)** | Runtime `struct SplitFilm(d, s)` ctor forbidden (`check.rs:1281` `E404`); array literals `array<f32,5>(...)`; `frame.size.xy`; `vec2i`; `bitcast<u32>`; `any(v > ...)`; `continue` + signed `<=` loops; `textureLoad`; `arrayLength`; `@vertex`/`@fragment` wiring; `{{FILM}}` callback. |
| **5-Kernel Aggregate** | **1,285 / 1,057** | **269 (25.4%)** | **197 (18.6%)** | **591 (55.9%)** | **Only 25.4% of lines compile directly today; 55.9% are hard-blocked.** |

### 2.1 Itemized `crates/` LOC Cost to Unblock All 5 Kernels in Pure `.loft`

Remember: `Cargo.toml:23` enforces `wildcard_enum_match_arm = "deny"`. Adding any new `Ty`, `Stmt`, or `ExprKind` variant forces exhaustive updates across `loft-parse`, `loft-check`, `loft-eval` (including `ad.rs` and `lip.rs`!), `loft-builtins`, `loft-emit` (`emit.rs` + `naga_ir`), `loft-passes`, AND `grammar/loft.lark`.

| Missing Feature | Crates Touched | Conservative `crates/` LOC Cost | Unblocks |
|---|---|---:|---|
| 1. Enable `log2`, `exp2`, `round` in `loft-builtins` + `eval`/`lip`/`ad` | `builtins`, `eval` | **40–70** | `optics`, `lut` |
| 2. Compound assign (`+=`, `-=`, `*=`, `/=`, `^=`) | `parse`, `check`, `eval`, `lark` | **80–120** | All 5 |
| 3. `vecN<bool>`, `vecN<i32>`, `vecN<u32>` + componentwise `<`/`>` + vec `select` + `any`/`all` | `parse`, `check`, `eval`, `builtins`, `emit`, `naga_ir`, `lark` | **450–700** | `optics`, `lut`, `atrous` |
| 4. `mat3x3f` / `mat4x4f` types, ctors, mat×vec, `const` matrices | `parse`, `check`, `eval`, `emit`, `naga_ir`, `lark` | **300–450** | `optics`, `lut` |
| 5. `bitcast<T>`, `unpack2x16float`/`pack2x16float`, `arrayLength` | `parse`, `check`, `eval`, `builtins`, `emit`, `naga_ir`, `lark` | **220–320** | `optics`, `lut`, `atrous` |
| 6. Array literals `[a, b, c, d, e]` + zero-init `var x: array[f, 16]` + vec lane lvalue `v[c] = x` | `parse`, `check`, `eval`, `emit`, `naga_ir`, `lark` | **260–380** | `online_nrc`, `atrous` |
| 7. `loop` / `while` / `break` / `continue` + inclusive `..=` + multi-stmt `match` arms | `parse`, `check`, `eval`, `emit`, `naga_ir`, `lark` | **250–380** | `lut`, `online_nrc`, `atrous` |
| 8. Runtime `struct` construction in GPU fns + storage-table params in helpers | `check`, `emit`, `naga_ir` | **160–240** | `online_nrc`, `atrous` |
| 9. Plain `storage, read_write` writes (`Buf[i].v = x`) + explicit `atomic_load`/`atomic_store`/`atomic_exchange` + `E504` soundness | `check`, `emit`, `naga_ir`, `passes` | **280–420** | `online_nrc` (and all compute kernels) |
| 10. `var<workgroup>` shared memory + `local_id` / `subgroup_id` + `f16` + `StepUniform` + `frame.size` | `parse`, `check`, `builtins`, `emit`, `naga_ir`, `passes`, `lark` | **450–650** | `online_nrc`, `atrous` |
| 11. Runtime `target` texture intrinsics (`textureLoad`/`textureStore`/`textureDimensions`) + wiring `naga_ir::lower_vertex_fragment_module` into `frame_pass.rs` `draw(...)` & `authored_compute.rs` | `check`, `builtins`, `emit`, `naga_ir`, `passes` | **360–520** | `lut`, `online_nrc`, `atrous` |
| **TOTAL to port these 5 kernels to pure `.loft`** | **All 7 compiler crates + `loft.lark`** | **~2,850–4,250 LOC** | Pushes `crates/` from **27,667 → ~30.5k–31.9k LOC** (vs. `~10k` target!) |

And note what is **STILL NOT EVEN INCLUDED** in that 2,850–4,250 LOC: ray queries (`ray_query` / `acceleration_structure`), `textureSampleLevel` / `textureGather` / `texture_depth_2d` / `texture_3d`, `dpdx`/`dpdy`/`fwidth` screen-space derivatives (used throughout `stdlib/textures/` and `stdlib/materials/`), `discard`, `@interpolate(flat)`, `override` specialization constants, `push_constant` / uniform structs, and `subgroupShuffle`/`subgroupBallot`. Reaching parity with the full 51,241 LOC of `stdlib/*.wgsl` would require **~5,000–7,000+ LOC** — turning `.loft` into a shadow clone of WGSL inside Rust!

---

## 3. Empirical Token-Economics Test (`PHILOSOPHY.md` §4's 3× Rule)

All measurements below were computed by deterministic Python scripts (`scratch/token_audit.py` and `scratch/workaround_audit.py`) using **two independent, comment-stripped (code-only) metrics**:
- **`tok38`**: `math.ceil(utf8_bytes / 3.8)` — **Loft's own official token estimator** used in `tools/check.sh:36` (`spec_cards` gate).
- **`lex`**: exact language lexeme count (identifiers, numeric literals, multi-char operators, punctuation).

*(Raw comment-included counts are omitted from ratios so nobody can game a rewrite by deleting docstrings!)*

### 3.1 Test (a): `grade_aov` — Pure GPU Math Already Valid in `.loft` Today

**Side-by-side snippet (`grade_aov_demix_metal_base`):**

```wgsl
// WGSL (16 lines, 513 B, 135 tok38, 151 lex)
fn grade_aov_demix_metal_base(rho_d: vec3f, f0: vec3f) -> vec4f {
    let a_rgb = max(rho_d, vec3f(0.0));
    let f_rgb = max(f0, vec3f(0.0));
    let A = a_rgb.x + a_rgb.y + a_rgb.z;
    let F = f_rgb.x + f_rgb.y + f_rgb.z;
    let k = 0.12;
    let S = A + F;
    let disc = max(0.0, S * S - 4.0 * k * A);
    let u_small = clamp((S - sqrt(disc)) / (2.0 * k), 0.0, 1.0);
    let B = S - k * u_small;
    let is_ambig = (B <= k + 1e-4) && (A > 0.01);
    let u = select(u_small, 1.0, is_ambig);
    let metal = saturate(1.0 - u);
    let base = saturate(a_rgb + f_rgb - vec3f(0.04 * u));
    return vec4f(base, metal);
}
```

```loft
# Pure .loft (16 lines, 470 B, 124 tok38, 134 lex — 1.09x tok38, 1.13x lex)
pub fn grade_aov_demix_metal_base(rho_d: rgb, f0: rgb) -> v4 {
  let a_rgb = max(rho_d, v3(0.0))
  let f_rgb = max(f0, v3(0.0))
  let a = a_rgb.x + a_rgb.y + a_rgb.z
  let f = f_rgb.x + f_rgb.y + f_rgb.z
  let k = 0.12
  let s = a + f
  let disc = max(0.0, s * s - 4.0 * k * a)
  let u_small = clamp((s - sqrt(disc)) / (2.0 * k), 0.0, 1.0)
  let b = s - k * u_small
  let is_ambig = (b <= k + 1e-4) && (a > 0.01)
  let u = select(u_small, 1.0, is_ambig)
  let metal = saturate(1.0 - u)
  let base = saturate(a_rgb + f_rgb - v3(0.04 * u))
  v4(base, metal)
}
```

**Full-module measurement (`grade_aov.wgsl` + `grade_aov.loft` vs. single pure-`.loft` module):**

| Comparison (Code-Only, Comments Stripped) | Code LOC | Code Bytes | `tok38` (`ceil(B/3.8)`) | Lexemes | Ratio (`tok38` / `lex`) | Passes §4 3× Bar? |
|---|---:|---:|---:|---:|---:|:---:|
| `grade_aov.wgsl` alone vs. Pure `.loft` | 89 → 88 | 3,662 → 3,414 | 964 → 899 | 972 → 931 | **1.07× / 1.04×** | **NO (fails by 2.8×)** |
| `grade_aov.wgsl` + `grade_aov.loft` vs. Pure `.loft` | 93 → 88 | 3,716 → 3,414 | 979 → 899 | 985 → 931 | **1.09× / 1.06×** | **NO (fails by 2.8×)** |

### 3.2 Test (b): `optics` — Best-Case Hypothetical Pure-`.loft` vs. Today's Workarounds

Even if we **grant all 6 missing compiler features for free** (`mat3`, `log2`, `vec3<bool>`/vec-`select`, `v2u`/`v3u`/`v2i`, `bitcast`, `^=`/`*=`), rewriting `optics.wgsl` in pure `.loft` still achieves almost zero compression on the math itself:

| Comparison (Code-Only, Comments Stripped) | Code LOC | Code Bytes | `tok38` | Lexemes | Ratio (`tok38` / `lex`) | Passes §4 3× Bar? |
|---|---:|---:|---:|---:|---:|:---:|
| `optics.wgsl` alone vs. **Hypothetical** Pure `.loft` (all 6 features added) | 170 → 149 | 7,053 → 6,366 | 1,857 → 1,676 | 2,051 → 1,969 | **1.11× / 1.04×** | **NO (fails by 2.7×)** |
| `optics.wgsl` + duplicated `optics.loft` vs. **Hypothetical** Pure `.loft` | 207 → 149 | 9,122 → 6,366 | 2,402 → 1,676 | 2,706 → 1,969 | **1.43× / 1.37×** | **NO (fails by 2.1×)** |
| `optics_srgb_encode` + `optics_hash3`: WGSL vs. **Today's** `.loft` workarounds | 18 → 21 | 672 → 855 | 177 → 225 | 205 → 309 | **0.79× / 0.66×** | **REGRESSION (+27% B / +51% lex!)** |

**Crucial decomposition of the `1.43×` row:** Notice that `1.43× - 1.11× = +0.32×` comes *entirely* from `optics.loft` duplicating `opendrt_display` and `agx_punchy_display` (37 code LOC, 2,069 B, 545 `tok38`) as raw `wgsl(...)` islands beside `optics.wgsl` because `.loft` and `.wgsl` cannot share one symbol/include graph!

### 3.3 Test (c): Where the REAL 3×–10× Token Reduction Actually Lives (Pass-Graph & Glue Audit)

| Boilerplate / Glue Target (Code-Only) | Current (LOC / Bytes / `tok38` / `lex`) | With Clean Boundary Glue | Measured Reduction (`tok38` / `lex`) | Passes §4 3× Bar? |
|---|---|---|---|---|
| **`online_nrc.loft`**: 13 `{{HOLE}}` snippets & 16 `Unused*Rd/Wr` dummies repeated **7×** across 5 passes × 2 tiers | 140 / 11,796 B / 3,105 / 3,152 | 44 / 2,179 B / 574 / 534 *(auto-bind from `reads`/`writes` + tier preset)* | **5.41× / 5.90×** | **YES (1.8× above bar!)** |
| **`cinema_looks/cinema.loft` (`trace_mesh`)**: 20 manual `.wgsl` include paths threaded via `{{HOLE}}`s | 14 / 1,466 B / 386 / 434 | 3 / 238 B / 63 / 60 *(WGSL `#import "stdlib/..."`)* | **6.13× / 7.23×** | **YES (2.0× above bar!)** |
| **`lut.loft` + `lut.wgsl` ABI structs**: 4 structs declared twice (`.loft` + `.wgsl`) | 16 / 635 B / 168 / 181 | 4 / 286 B / 76 / 92 *(auto-inject `.loft` structs into WGSL)* | **2.21× / 1.97×** *(+ kills `E520_STRIDE_MISMATCH`)* | High leverage glue |
| **Historical control (`v1_syntax.md`)**: `kind` + `shape` + `build/emit` + `map` (Hermit vs. generated WGSL) | 8 generated WGSL modules (~3,500+ LOC) | 3,021 `o200k_base` tokens total (`hermit.loft`) | **~10×–15×** vs. raw WGSL | **YES (the reason `.loft` exists!)** |

**Mathematical explanation of the 1.07× ceiling on GPU math kernels:**
In a pure GPU math function, ~85–90% of tokens are **domain math**: variable names, numeric constants (`0.842479062253094`), arithmetic operators (`+`, `*`, `/`), parentheses, and WGSL/Loft identical builtin calls (`max`, `clamp`, `pow`, `mix`, `smoothstep`, `dot`, `exp`, `sqrt`, `saturate`). Replacing `vec3f`→`v3`, `f32`→`f`, and deleting `;` and `return` can mathematically touch **at most ~10–15% of tokens**, yielding a hard asymptotic ceiling of **`1.11×–1.18×`**. No syntax tweak to `.loft` can make `15.5 * x4 * x2 - 40.14 * x4 * val + ...` 3× shorter than WGSL!

---

## 4. Empirical Test of the "One Rebuild → Faster Iteration" Hypothesis

A pro-`.loft`-migration argument claims: *"Pay one Rust compiler rebuild to add missing shader features to `.loft`, then enjoy faster authoring iteration forever."* Hard evidence from this repository falsifies this hypothesis along **three** axes:

### 4.1 Measured Build & Iteration Latency Separation

| Workflow | Measured Cost (Repo Evidence) | Lock / Contention Profile |
|---|---|---|
| **Scene / `stdlib/` authoring (`.loft` + `.wgsl`, 0 LOC in `crates/`)** | **`4.29–16.32 ms`** warm compile+load (`v1_syntax.md:122`); **`332–964 ms`** cold compile+Naga+Metal pipeline; live `POST /reload` via `loft-tools serve` | **Zero** Rust compile lock; **zero** workspace rebuild; instant Naga validation with source spans (`shader.rs:159`) |
| **Compiler surface edit (`crates/loft-{parse,check,builtins,emit,passes}`)** | `Cargo.toml:34` sets **`incremental = false`**; `AGENTS.md` mandates `CARGO_BUILD_JOBS=2` + "compile rarely, 2–3 compiles/lane"; `tools/check.sh plan` pulls reverse-dep graph (`loft-parse`/`loft-check` invalidates `loft-eval`, `loft-emit`, `loft-passes`, `loft-cli`, `loft-tools`, `loft-verify`); `tools/check.sh quick` adds `wasm32-unknown-unknown` check + clippy + nextest | **Global exclusive/light compile lock (`keel_gate_acquire`)** across all agents/worktrees (`tools/dev.sh:74`); `tools/check.sh full` required for merge |

### 4.2 It Is NEVER "One Rebuild" — Compiler-Surface Velocity vs. Shader-Authoring Velocity

1. **Empirical bug-distribution evidence (`agent_notes/2026-11-20_meta/v1_syntax.md:27-35`):** In the 3-scene E+ bakeoff (`crab`, `reeds`, `heron`), **7 of 9 compile failures** were compiler-surface defects (lexer unit greediness eating an identifier, AD through scan, angle type inference, unlowered schedule verb) that forced patching Rust *between* scene rounds, whereas Naga validated every emitted WGSL module cleanly on the first pass.
2. **Every new GPU algorithm discovers the next missing WGSL feature.** Porting `grade_aov` needs `*=` (rebuild #1). Porting `optics` needs `mat3`, `log2`, `vec2u/3u/2i`, `bitcast`, vec-`select` (rebuild #2). Porting `lut` needs `unpack2x16float`, `arrayLength`, `textureLoad`, `@fragment` wiring (rebuild #3). Porting `online_nrc` needs `var<workgroup>`, `f16`, `StepUniform`, `local_id`, `subgroup_id`, `atomicLoad`/`atomicStore`, `loop`/`break`, plain storage writes (rebuild #4). Porting the next `stdlib/textures/` shader needs `dpdx`/`dpdy`/`fwidth` and `textureSampleLevel` (rebuild #5). Porting `tlas_blas` needs `ray_query` (rebuild #6). That is **not** "one rebuild" — it is a permanent tax coupling every graphics research sprint to 7-crate Rust compiler maintenance.
3. **Out-of-distribution (OOD) model tax (`docs/FUTURE_DIRECTIONS.md:26`):** As Loft's own benchmark already measured, frontier models have billions of WGSL/GLSL/HLSL tokens in pretraining. Adding a bespoke `.loft` dialect for low-level GPU math (`bitcast_v2u`, `v3u`, custom workgroup/atomic syntax) *increases* agent OOD syntax errors while giving **only `1.04×–1.11×` token savings** and **zero** new static-analysis guarantee (none of `optics`, `lut`, `online_nrc`, or `atrous_split` use `@Space`, Lipschitz bounds, or `kind` batching!).
4. **Even the compiler itself proves where `.loft` fails as a kernel language:** In `stdlib/post/optics.loft:7-43`, an author writing *pure `.loft`* still dropped into `wgsl(...)` for `opendrt_display` — even though `opendrt_display` is 100% expressible in `.loft` today — and `stdlib/post/grade_aov.wgsl` is **96.6% verbatim `.loft` today** yet was still written in `.wgsl` because `.wgsl` is where fragment shaders and `{{HOLE}}` composition actually live!

---

## 5. The Quantitative Boundary Prescription (~400 LOC in `crates/`, 5×–7× Glue Compression)

Instead of spending **~2,850–4,250 LOC** trying to turn `.loft` into a redundant WGSL syntax for **1.07×** math compression, fix the **4 exact boundary leaks** that actually bloat `stdlib/` and `scenes/` today:

1. **Compiler-resolved WGSL `#import "stdlib/..."` (~80–120 LOC in `loft-passes/src/frame_pass.rs`):** Deduplicated topological include before Naga validation (zero `.replace()` surgery — structured directive resolution with provenance spans). Kills 20-hole `dispatch(...)` lines (`6.13×` reduction in `cinema.loft`) and lets `optics.wgsl`/`grade_aov.wgsl` be imported directly without `{{OPTICS}}`/`{{GRADE_AOV}}` pass-plumbing.
2. **Auto-inject `.loft` `struct` layouts & `@group/@binding` declarations from pass `reads`/`writes` (~150–200 LOC in `loft-passes/src/{frame_pass,authored_compute}.rs`):** Single source of truth for row ABIs (`2.21×` struct reduction in `lut.{loft,wgsl}`), kills `E520_STRIDE_MISMATCH` by construction, and eliminates all `Unused*Rd`/`Unused*Wr` dummy bindings (`5.41×` reduction in `online_nrc.loft`).
3. **Per-entry hole scoping + reusable named hole presets in schedules (~80–120 LOC in `loft-passes/src/frame_pass.rs`):** Only require `{{HOLE}}`s reachable from the selected entry point (or allow `const` preset records for `tier` arguments), eliminating 7× copy-pasted tier strings in `online_nrc.loft`.
4. **Tiny high-ROI `.loft` hygiene fixes (~60 LOC, zero new `Ty` variants):** Unblock `log2`, `exp2`, `round` in `loft-builtins/src/lib.rs` (changing `Poly(Unchecked)` to `Poly(Componentwise)`), and either wire or delete dead `naga_ir::lower_vertex_fragment_module` (`naga_ir/mod.rs:36`) so `crates/` doesn't carry unused compiler code.

---

## 6. Five Falsifiable Empirical Claims for Round 2 Cross-Rebuttal

1. **Claim 1 (The 1.15× Math-Kernel Ceiling):** No idiomatic pure-`.loft` rewrite of any non-trivial GPU post-processing or compute math kernel (`optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `atrous_split.wgsl`, `online_nrc.wgsl`) can achieve `>= 1.25×` code-only token reduction (`tok38` or lexemes) over WGSL — let alone `PHILOSOPHY.md` §4's **`3.0×`** bar — once comments and cross-file duplication are excluded. *(Falsified if any debater exhibits an equivalent pure-`.loft` rewrite of `optics` or `grade_aov` scoring `>= 1.5×` code-only `tok38` reduction without changing the algorithm.)*
2. **Claim 2 (Today's `.loft` Cannot Express a Single General Compute Kernel):** Because `crates/loft-check/src/check.rs:870-895` forbids non-atomic storage-buffer writes (`buf[i].v = x`) outside `law`s, `check.rs:1280-1283` forbids GPU `struct` construction (`E404`), and `loft-parse` has no `var<workgroup>`, `bitcast`, `vec2i`/`vec3u`, `mat3x3f`, array literals, or runtime `target` `textureLoad`/`textureStore`, **0 of the 3 full-pass kernels (`lut.wgsl`, `online_nrc.wgsl`, `atrous_split.wgsl`) can compile in `.loft` today**, and even pure-math `optics.wgsl` is **21.2% hard-blocked** (`bitcast<vec2u>(vec2i)`) with **0.66×–0.79× token regression** on workarounds. *(Falsified by citing a single line in `crates/loft-check/` or `crates/loft-emit/` that refutes any blocker in §1.1/§2.)*
3. **Claim 3 (Core LOC Budget Violation):** Porting `stdlib/post/` + `online_nrc` + `atrous_split` to pure `.loft` requires **≥ 2,500 net new LOC in `crates/`** (taking `crates/*/src/` from `27,667` to `≥ 30,167` LOC — >3× the `~10k` LOC red line in `PHILOSOPHY.md` §6), whereas fixing the `.loft`↔`.wgsl` boundary (`#import`, auto-injected structs/bindings, per-entry hole scoping) costs **≤ 550 LOC** and yields **`5.4×–7.2×`** measured token reduction on real schedules (`online_nrc.loft`, `cinema.loft`). *(Falsified by an itemized patch plan across all 7 crates under `wildcard_enum_match_arm = "deny"` that unblocks all 5 kernels in `< 1,000` LOC.)*
4. **Claim 4 (Zero Static-Analysis Payoff on Post/Compute Kernels):** Loft's compiler earns its ~10k LOC budget specifically from `@Space` affine checking, interval/Lipschitz bounds, forward-mode AD, `kind` O(kinds) batching, and `writes` ownership (`PHILOSOPHY.md` §6.1). Exactly **0%** of the lines in `optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `online_nrc.wgsl`, and `atrous_split.wgsl` use `@Space`, Lipschitz bounds, `kind` batching, or `shape` CSG — meaning moving their bodies from `.wgsl` to `.loft` buys **zero** of Loft's unique static guarantees while duplicating Naga's typechecker in Rust. *(Falsified by identifying a real bug in those 5 kernels that `.loft`'s checker would have caught and Naga's validator missed — other than `E520_STRIDE_MISMATCH`, which auto-injected `.loft` structs already solve at the boundary without rewriting WGSL.)*
5. **Claim 5 (Dual-Velocity Asymmetry):** Keeping GPU kernels in `.wgsl` with a lean `.loft` pass-graph/ABI boundary preserves **sub-second (`0.02–1.0 s`) zero-Rust-rebuild authoring loops** and avoids the multi-crate `incremental = false` + `keel_gate_acquire` compile bottleneck. Treating `.loft` as a WGSL replacement converts shader iteration bugs into compiler-development loops, strictly slowing both human and agent convergence. *(Falsified by demonstrating lower end-to-end wall-clock iteration time across a 5-kernel feature sprint when implementing features in `crates/` + `.loft` vs. `stdlib/*.wgsl`.)*


---

## Round 2 Rebuttal & Revised Verdict

Reading `01`, `02`, and `04` reveals a striking **3-of-4 empirical convergence** — even Debater #1 (`01_NEON_EXTEND_LOFT_CASE.md`) concedes our central Round 1 proof in Kill-Zone 1 (`~5–15%` raw math savings, NOT 3×–4×) and Kill-Zone 2 (LLM retry turns burn `10×–30×` more tokens than any syntax win). Where the papers diverge, checking the actual Rust source settles every dispute cleanly.

### 1. Arbitrating Bucket A (`grade_aov`, `optics`, `lut_jacobian`): Neon #1's Math & Code Fail Verification

Neon #1 claims **~250 LOC** unlocks Bucket A in `.loft` and cuts `stdlib/post/` by **~47% (`2,050 → 1,080 LOC`)**. Both numbers fail empirical inspection:

- **Neon #1's own "After" snippets do not parse in Loft:**
  - Example 1 (`01:142,150,154`) writes `graded *= mix(...)` — **`lex.rs:22` and `parser.rs:1427` do not lex or parse `*=`**.
  - Example 2 (`01:166,177`) writes `pub fn opendrt(lin: rgb, peak_nits: f = 100.0, ...)` — **`parser.rs:781` only permits default parameters on `build fn`**, not GPU `pub fn`.
  - Example 2 silently truncates 15-digit AgX matrices to 8 digits, **omits `optics_grain_octave`'s `bitcast<vec2u>(i0)`** (the actual hard blocker in `optics.wgsl:152`), and swaps `optics_hash3`'s `vec3u` bit-mix for scalar `pcg32` (breaking bit-parity and triggering the **0.66× lexeme regression** we measured in §3.2).
- **Neon #1 underprices the 5 seam fixes by 2×–3×:** Removing `!self.comptime` at `check.rs:1281` is NOT ~45 LOC: `emit.rs:367` (`call_expr`) does not lower named-arg struct constructors (`MetalBase(base: ..., metal: ...)`), `emit.rs::template_module` never emits `loft_type_S` struct defs into non-kernel WGSL modules, and `Cargo.toml:23` (`wildcard_enum_match_arm = "deny"`) forces `VecBool(u8)` across all 7 crates (`parse`, `check`, `eval`/`lip`/`ad`, `builtins`, `emit`, `naga_ir`, `lark`). Realistic cost for Neon #1's 5 items is **~480–750 LOC** (and **>1,000 LOC** once `*=`, GPU defaults, and `bitcast` are added to make Examples 1–2 actually compile).
- **Neon #1's "47% cut" (`2,050 → 1,080 LOC`) is 0% `.loft` density:** Across `stdlib/post/`, ~310 LOC are comments/blanks, ~158 LOC are duplicated shims/functions (`optics.loft` 43, `display.loft` AgX 14, `grade_aov.loft` 23, `lut.wgsl` dup structs 32, 2× extra sRGB/PCG copies ~46), and the rest is dense horizontal line-packing (`Mat3` rows on one 140-char line). **WGSL `#import` + deleting `optics.loft`'s drifted copies captures 100% of the real deduplication win with ZERO new `.loft` math types.**
- **Sole valid point in Neon #1:** `grade_aov` (already 96.6% valid `.loft` today) would only justify living in `.loft` if called from `kind` `material(...)` or `loft-eval` CPU twins. Neither is true for post-processing passes (`grade_aov`, `optics`, `cinema_looks`, `dune_film`). **Verdict: Helium #1/#2 win Bucket A — keep post math canonical in `.wgsl`, delete duplicated `.loft` bodies.**

### 2. Auditing Helium #2's Source Findings, Helium #1's `online_nrc` Stubs & the `naga` Auto-Inject Footgun

| Finding Cited in `02` / `04` | Source Verification | Real Cost / Catch |
|---|---|---|
| `frame_pass.rs:47-53` comment-blind `scan_holes` (`split_once("{{")`) | **CONFIRMED.** Crashes on `{{...}}` in `//` comments (`MAX_NESTING = 8`). | **~35 LOC** in `frame_pass.rs`. |
| `serve.rs:197-205` JSON-only `POST /table` vs `dump_table:88-91` raw binary | **CONFIRMED.** `upload_table` (`serve.rs:67-83`) requires JSON `words`/`rows`. | **~30 LOC** in `tools/` (**0 `crates/` LOC**!). |
| `source.rs:256-267` bans `super::` | **CONFIRMED.** Only `stdlib::`, `self::`, `engines::`, `std::` match. | **~20 LOC** in `loft-check`. |
| `online_nrc.loft` 6–7× `Unused*` stubs & repeated tier strings | **CONFIRMED.** Measured **9,617 / 11,796 B (81.5% waste)** → **5.41×** cut. | **~110 LOC** (binding alias + per-entry pruning). |
| `frame_pass.rs:404` `ImageDimension::D2` → "~15 LOC" for 3D targets | **PARTIALLY REFUTED.** `loft-runner/src/initialize.rs:252` handles `D3` only for `bake_tex` (`Image`), NOT `target`! `ast.rs:106` (`TargetExtent::Fixed(u32, u32)`), `parser.rs:699`, `check.rs:76`, and `bundle.rs:297` (`[x, y, 1]`) are all hardcoded 2D. | Real cost is **~110–150 LOC across 5 crates**, NOT 15 LOC. |

**Hidden footgun caught on auto-injected ABI structs + `naga`:** `loft check SCENE` (`loft-cli/src/main.rs:74` → `lower_passes.rs:84` → `shader::naga_module`) **already validates every expanded pass shader with Naga**; it only misses standalone `.wgsl` files not yet wired into a scene. However, if Loft auto-injects `.loft` `struct` definitions into `.wgsl` files (proposed by both `01` and `02`), **raw `naga file.wgsl` and IDE `wgsl-analyzer` immediately break** with unknown-type errors! Any struct auto-injection **MUST** ship alongside a `loft wgsl-check` CLI command that runs the exact same `#import` + struct preamble before invoking `naga::front::wgsl::parse_str`.

### 3. Auditing Neon #1's "10:1 Core Diet" (`crates/` LOC Reality Check)

Neon #1's claim of pairing ~250 LOC of additions with `−1,500 to −2,200 LOC` of instant deletions is **mostly wishful thinking for a single PR**:
- **Actually safe to delete today (~222 LOC):** `crates/loft-check/src/kernel_units.rs` (**−112 LOC**, bypassable kernel-only check) and dead `naga_ir::lower_vertex_fragment_module` + `IoRole`/`io_struct` (**~−110 LOC** in `crates/loft-emit/src/naga_ir/{mod,lower,types}.rs`, never called anywhere in `loft-passes`).
- **Cannot be deleted in 1 PR:** `naga_ir` as a whole (`−800 to −1,500 LOC`) is **actively used** by `crates/loft-passes/src/bake_tex.rs:25` (`lower_bake`) and `authored_compute.rs:438` (`lower_compute_module`); `crates/loft-eval/src/refine.rs` is **177 LOC** (already smaller than `BLUEPRINT.md`'s stale 310 LOC figure) and actively wired into `loft-passes/src/lib.rs:64` + `pipeline/mod.rs:106`; folding `loft-native` (578 LOC) into `loft-cli` mostly *moves* LOC within `crates/` (~200 LOC net deduplication, not −578).
- **Honest budget reality:** One clean PR can delete **~220–300 LOC** of verified dead/fake code — enough to make a **~280 LOC boundary PR roughly LOC-neutral (`~0` net `crates/` delta)**, NOT `−2,200 LOC`.

### 4. Final Empirical Vote: If We Do ONE Compiler/Tooling PR Tomorrow

Ranked strictly by `(tokens saved + failure modes killed) / crates LOC`:

| Rank | Change & Exact Target | `crates/` LOC | Measured Payoff |
|---:|---|---:|---|
| **1** | **Raw binary `POST /table` (`tools/loft-tools/src/serve.rs:197`) + `loft wgsl-check` CLI (`crates/loft-cli`)** | **~35** *(+30 in `tools/`)* | Kills JSON-bloated 35k-node LUT uploads & catches WGSL keyword/type bugs in ms with near-zero core cost. |
| **2** | **Comment-safe `#import "rel/path.wgsl"` (deduped DAG) + comment-aware `scan_holes` (`crates/loft-passes/src/frame_pass.rs`)** | **~100** | Kills `E520` doc-comment crashes, 20-hole `cinema.loft` headers (**`6.13×` tok38 / `7.23×` lex**), and 3-way `optics`/`display`/`lut` drift. |
| **3** | **Explicit pass binding aliases (`reads [SrcTex: src_tgt]`) + per-entry Naga hole pruning (`crates/loft-passes/src/{frame_pass,authored_compute}.rs`)** | **~110** | Kills `SrcTex` magic-name lock-in (`lut.loft:4`), `z: "DepthA"` hacks, and **81.5% waste (`5.41×` tok38)** in `online_nrc.loft`. |
| **4** | **`super::` imports (`crates/loft-check/src/source.rs:256`) + promote `log2`/`exp2`/`round` out of `Poly(Unchecked)` (`crates/loft-builtins/src/lib.rs:249`)** | **~45** | Unblocks cross-folder scene sharing & fixes a latent compiler trap with zero new AST/type variants. |
| **5** | **Budget Offset (Mandatory):** Delete `kernel_units.rs` (`−112`) + dead `naga_ir::lower_vertex_fragment_module` (`−110`) + duplicated `optics.loft` DRT bodies (stdlib) | **−222** | **Net PR delta: `+68` LOC in `crates/`** (virtually flat) while unlocking **`5.4×–7.2×`** schedule glue compression! |

**Explicit Negative-ROI Changes That MUST Be Rejected:**
1. **Porting `optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `online_nrc.wgsl`, or `atrous_split.wgsl` into `.loft`** (`1.04×–1.11×` math ceiling vs `3.0×` bar; `0.66×–0.79×` regression today; 0 static-analysis payoff).
2. **Adding shader-language types/ops to `.loft`** (`VecBool`/vec-`select`, `vec2i`/`vec3u`, `mat3x3f`, runtime GPU `struct` ctors, `bitcast`, `unpack2x16float`, `var<workgroup>`, `f16`, `@fragment` wiring): **+500 to +4,250 `crates/` LOC** across 7 crates + `loft.lark`, permanent LLM OOD tax, zero net iteration speedup.
3. **Auto-injecting `.loft` structs into `.wgsl` *without* `loft wgsl-check`**, and **bundling 3D `target` support into this PR** (~130 LOC across 5 crates, not 15 LOC — defer until hardware `texture_3d` beats packed `Lut3dNodes` in a real benchmark).
