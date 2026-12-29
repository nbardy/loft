# Loft Tier Syntax Cheat Sheet (Compiler-Verified, 0 LOC in `crates/`)

Verified read-only against `crates/loft-parse/src/parser.rs`, `crates/loft-check/src/defaults.rs`, `crates/loft-eval/src/eval.rs`, `crates/loft-passes/src/pipeline/{mod,schedule,stage0}.rs`, `crates/loft-passes/src/{authored_compute,frame_pass,naga_link,bundle}.rs`, and `crates/loft-cli/src/lib.rs`.

---

## 1. Quick Verdict Matrix

| Construct | `const` | `param` | `--set key=val` | Notes / Exact Error |
|---|---|---|---|---|
| Top-level `override X = ...` | **FAIL** | **FAIL** | **FAIL** | Not a `.loft` item (`E404: unsupported module item`). Only valid inside `use wgsl ... override { ... }` and WGSL files. |
| `--set NAME=VAL` | **FAIL** (`E011`) | **PASS** | **PASS** | `check_scene` requires `c.comptime` (`param`). Passing a `const` fails `E011: no scene parameter with this name`. Duplicate key fails `E602`. |
| `target T: fmt WxH` | **FAIL** (`E001`) | **FAIL** (`E001`) | **FAIL** | Parser only accepts literals: `<int>x<int>`, `view`, or `view * <decimal-literal>`. |
| `table(T, row: R, capacity: EXPR)` | **PASS** | **PASS** | **PASS** | Evaluated by `stage0` after `apply_overrides` (`authored_compute.rs:215`). Must be integer `> 0`. |
| `dispatch(a::entry, EXPR)` | **PASS** | **PASS** | **PASS** | Evaluated by `stage0` after `apply_overrides` (`authored_compute.rs:108`). Scalar `1..=65535`, `v3(x,y,z)`, `indirect(Table, offset: bytes)`, `Pixels`, `Instances`, or target name in `reads`/`writes`. |
| `draw(a::vs, a::fs, vertices: EXPR)` | **PASS** | **PASS** | **PASS** | Evaluated by `stage0` after `apply_overrides` (`frame_pass.rs:154`). Positive integer `u32`. |
| `repeat EXPR as step { ... }` | **PASS** | **PASS** | **PASS** | Evaluated by `stage0` (`authored_compute.rs:12`). Integer `1..=1_000_000`. |
| `use wgsl ... override { K: EXPR }` | **PASS** | **PASS** | **PASS** | Evaluated by `eval_override_f64` -> `stage0` (`naga_link.rs:750`). Specializes WGSL `override` (`f32`, `u32`, `i32`, `bool`) and pending array lengths (`array<T, OVERRIDE_N>`). |
| Per-pass `dispatch(a::e, n, K: EXPR)` / `draw(a::vs, a::fs, K: EXPR)` | **PASS** | **PASS** | **PASS** | Merges on top of `use wgsl` `override { ... }` (`authored_compute.rs:384-388`, `frame_pass.rs:199-214`). |
| `build if EXPR { ... } else { ... }` in `schedule` | **PASS** | **STALE DEFAULT!** | **IGNORED!** | `defaults::schedule` runs inside `src.parsed()?` **BEFORE** `apply_overrides` (`scope.rs:622` vs `pipeline/mod.rs:19`). It reads the `param` default AST value, never `--set`! |
| `pass ... { tier default { ... } tier requires (...) { ... } }` | N/A | N/A | N/A | GPU capability gate only (`coop_matrix`, `f16`, `subgroups`, `float32_atomics`, `ray_query`, `packed_int8_dot`, `shmem`, `storage_binding`, `subgroup_size`). Not numeric `0 \| 1 \| 2`. |

> **Critical trap for `--set` + `build if`**: Never gate a `build if` in `schedule Main` on a `param` expecting `--set MESH_TIER=0` to prune passes — it silently uses the default declared in the `.loft` file! Use `const` (compile-time edit / thin wrapper `.loft`) for topology pruning, or WGSL `override` / `if` guards inside shaders for `--set`-driven tiers.

> **Critical trap for `draw(...)` kwargs**: `FramePass::classify_body` (`frame_pass.rs:141-166`) only intercepts `cull`, `blend`, and `vertices` on `draw(...)` (and `repeat` on `dispatch(...)`). Any other named argument (including `instances:`!) is forwarded as a WGSL `override` (for `use wgsl` passes) or template hole (for legacy string-path passes).

---

## 2. Exact Working Syntax (Copy-Pasteable)

### A. Scene-level `param` (CLI-overridable via `--set`)
```loft
# Overridable with: loft render scene.loft --set mesh_tier=0 --set mat_tier=1 --set optics_tier=2
param mesh_tier: u32 = 2 in 0..2
param mat_tier: u32 = 2 in 0..2
param optics_tier: u32 = 2 in 0..2
```
- Valid integer types enforced by `apply_overrides` (`pipeline/mod.rs:76-80`): `u32`, `i32` (fractional or out-of-domain values fail `E602`). `f` also works with range `in lo..hi`.
- Duplicate `--set key=a --set key=b` fails `E602` (`crates/loft-cli/src/lib.rs:66`).

### B. `const` (Compile-time only — rejected by `--set`)
```loft
const MESH_TIER: u = 2
const MAT_TIER: u = 2
const OPTICS_TIER: u = 2
```
- Works in `build if`, `build for`, `table(..., capacity: ...)`, `dispatch(...)`, `draw(..., vertices: ...)`, and `override { ... }`.
- `--set MESH_TIER=0` fails `E011`.

### C. Specializing WGSL `override` from `.loft` (`use wgsl` + per-pass override)
In `shader.wgsl`:
```wgsl
override MESH_TIER: u32 = 2u;
override MAT_TIER: u32 = 2u;
override OPTICS_TIER: u32 = 2u;
```
In `scene.loft`:
```loft
use wgsl "shader.wgsl" as s override {
  MESH_TIER: mesh_tier,
  MAT_TIER: mat_tier,
  OPTICS_TIER: optics_tier
}

schedule Main {
  table(Flora, row: FloraRow, capacity: if mesh_tier == 0 { 16384 } else if mesh_tier == 1 { 65536 } else { 126792 })
  pass grow_flora on load reads [Rest] writes [Flora as FloraWrite] {
    dispatch(s::grow_flora, if mesh_tier == 0 { 256 } else if mesh_tier == 1 { 1024 } else { 1982 })
  }
  pass botany_pass reads [FrameUniform, Flora as FloraRead] writes [ColorHdr, DepthBuf] {
    draw(s::leaf_vs, s::leaf_fs, vertices: if mesh_tier == 0 { 300000 } else if mesh_tier == 1 { 1200000 } else { 2432796 }, cull: none, blend: opaque)
  }
  # Optional per-pass override of a single WGSL override constant:
  pass shadow_botany reads [Flora as FloraRead] writes [SunShadow] {
    draw(s::leaf_shadow_vs, s::leaf_shadow_fs, vertices: 1943868, cull: none, blend: opaque, OPTICS_TIER: optics_tier)
  }
}
```
- `naga_link::apply_overrides` (`naga_link.rs:80-103`) rewrites `override` initializers at compile time, folds `f32`/`u32`/`i32`/`bool`, and resolves `array<T, OVERRIDE_N>` pending array lengths.
- `naga::compact` dead-code-eliminates unreachable resources when `compact: true`.

### D. `target` sizing (Fixed Literal Workaround)
`target` does **not** accept expressions, `const`, or `param` (`parser.rs:775-797`):
```loft
# ALLOWED:
target SunShadow: depth32f 1536x1536
target WaterLayer: rgba16f view
target HalfHdr: rgba16f view * 0.5

# FAILS PARSE (E001):
# target SunShadow: depth32f SHADOW_RESxSHADOW_RES
# target SunShadow: depth32f (if optics_tier == 0 { 512 } else { 1536 })x1536
```
To scale fixed-size render targets across tiers without editing `crates/`:
- **Option 1 (single scene, `--set`-compatible)**: Allocate max fixed target size (`1536x1536`) and restrict active viewport/texel region or sample count in WGSL via `override OPTICS_TIER: u32` (zero Rust changes, one `.loft` file).
- **Option 2 (separate thin tier scenes)**: Use tiny wrapper/variant `.loft` files if VRAM footprint of `target` allocations itself must shrink on Tier 0.
- **Option 3 (view-relative targets)**: Use `view * 0.5` / `view` where viewport scaling suffices.

### E. `build if` (Only for `const` or default `param` — NOT `--set`)
```loft
const OPTICS_TIER = 2
schedule Main {
  build if OPTICS_TIER >= 1 {
    pass mist_pass reads [FrameUniform, ColorHdr as Opaque, WaterLayer, FlowZ] writes [Air as AirOut] {
      dispatch(s::mist_cs, Air)
    }
  }
}
```
- Note: `build if` only supports integer/float/bool meta-expressions (`min`, `max`, `abs`, arithmetic, comparisons, `&&`/`||`/`!`, `if`, and indexing `const` array literals `[...]`).
- Note: `build for` has `MAX_UNROLL = 64` (`defaults.rs:8`).

---

## 3. How the 3 Target Scenes Currently Parameterize Sizes & Passes

| Scene | Params / Consts | Targets | Tables | Dispatch / Draw Sizing | `use wgsl` / Overrides |
|---|---|---|---|---|---|
| [`scenes/fern_bank/main.loft`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft) | 39 `param ...: f = ... in lo..hi` (e.g. `subject`, `form`, `finish`, `growth`, `leaf_light`, `openings`, `pixel_width`). No `const`. | All fixed literals (`SunDepth`/`LeafTint`/`SecondZ` `3072x3072`, 6× `1024x1024`, `Underwater`/`BottomZ` `1152x2304`, `WaterZ` `1536x3072`) or `view` (`Reflection`, `RearZ`, `Plate`, `Surface`, `NearZ`, `Image`, `Previous`, `Exposure`). | 11 literal `capacity:` tables (`Controls`: 9, `Sites`: 153728, `Mesh`: 5588736, `Banks`: 6992640, `Footprints`: 614400, `LightCells`: 351000, `Bounce`/`Probes`: 38400, `Sample`: 1, `Daylight`: 6, `ColumnLight`: 2560000). | Literal workgroup counts (`22980`, `5832`, `2402`, `35628`, `48798`, `4800`, `600`, `75`, `10`, `20000`, `65528`, `1`) and literal `vertices: 12581376` (every geometry draw) / `3` (fullscreen). | Uses `use wgsl` for `grow`, `radiance`, `face`, `creek` with **no** `override { ... }`. `settings` and `film` still use legacy quoted-path template calls (`"settings.wgsl"`, `"film.wgsl"`). CLI repeat hint: `--repeat open_sample..remember=5`. |
| [`scenes/ravine_loft/ravine_loft.loft`](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/ravine_loft.loft) | 3 `param ...: f`: `anim`, `cam`, `dolly`. No `const`. | All fixed literals (`Raw` `1280x256`, `Pigment`/`Relief` `2000x272`, `Rest` `512x340`, `Vox`/`Exitant`/`Bounce`/`Opening` `384x480`, `Coarse` `192x120`, `Wave` `256x512`, `SunShadow` `1664x1664`, `Air` `640x360`) or `view` (`WaterLayer`, `FlowZ`). | 2 literal `capacity:` tables: `Flora` (`73768`), `Instances` (`4912`). | Dispatches mostly use target names (`Raw`, `Pigment`, `Rest`, `Vox`, `Coarse`, `Exitant`, `Bounce`, `Wave`), plus literal `289` (`grow_flora`). Draws use literal `vertices:` (`509952`, `1278168`, `2301144`, `194310`, `12288`, `3`). | 3 `use wgsl` imports (`habitat_bake.wgsl`, `canopy_bake.wgsl`, `ravine_loft.wgsl`), **no** `override { ... }`. Heavy bake passes use `on load`. |
| [`scenes/north_shore_v7/north_shore_v7.loft`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft) | 2 `param ...: f`: `anim`, `cam`. No `const`. | All fixed literals (`Raw` `1280x256`, `Pigment`/`Relief` `2000x272`, `Rest` `512x232`, `Vox`/`Exitant`/`Bounce`/`Opening` `384x480`, `Coarse` `192x120`, `Wave` `256x512`, `SunShadow` `1536x1536`, `Air` `640x360`) or `view` (`WaterLayer`, `FlowZ`). | 2 literal `capacity:` tables: `Flora` (`126792`), `PlantInst` (`10500`). | Dispatches use target names (`Raw`, `Pigment`, `Vox`, `Coarse`, `Exitant`, `Bounce`, `Wave`, `Air`), `v3(32,29,1)` (`rest_sites`), and literal `1982` (`grow_flora`). Draws use literal `vertices:` (`312816`, `1943868`, `2432796`, `314256`, `110160`, `12768`, `3`). | 3 `use wgsl` imports (`habitat_bake.wgsl`, `canopy_bake.wgsl`, `world_passes.wgsl`), **no** `override { ... }`. Heavy bake passes use `on load`. |

---

## 4. Recommended Zero-Rust Tier Pattern (`mesh_tier`, `mat_tier`, `optics_tier`)

1. Declare `param mesh_tier: u32 = 2 in 0..2`, `param mat_tier: u32 = 2 in 0..2`, `param optics_tier: u32 = 2 in 0..2` so `--set mesh_tier=0 --set mat_tier=1 --set optics_tier=2` works identically across all 3 scenes.
2. Thread them into every `use wgsl "..." as alias override { MESH_TIER: mesh_tier, MAT_TIER: mat_tier, OPTICS_TIER: optics_tier }`.
3. Drive `table(..., capacity: ...)`, `dispatch(..., EXPR)`, and `draw(..., vertices: EXPR)` with `stage0` `if ... else if ... else ...` expressions over `mesh_tier` (since `stage0` sees `--set`).
4. Keep `target` declarations as fixed literals (or `view * scale`); gate active resolution/sample budgets in WGSL via `OPTICS_TIER` — or add thin tier-0 wrapper `.loft` files only where target VRAM itself must shrink.
5. Do **not** rely on `build if` with `param` for `--set` switching (it evaluates before `apply_overrides`).
