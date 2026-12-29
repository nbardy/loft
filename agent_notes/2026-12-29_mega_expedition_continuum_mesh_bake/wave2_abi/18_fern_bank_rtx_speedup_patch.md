# Helium-47 — `fern_bank` 2× RTX Speedup Patch Specification

**Date:** 2026-12-29 · **Mode:** Read-only code audit (`0` edits to `scenes/` or `crates/`)  
**Target:** `scenes/fern_bank/main.loft` (`1280×720`, Vast.ai RTX 4080 Super Vulkan, `contended: False`)  
**Baseline:** **`24.49 ms`** (`~40.8 FPS`) · `4,193,792` tris (`12,581,376` verts) · `38/38 det: true` · `<= 6` SSBOs  
**Goal:** **`~11.5–12.5 ms` (`> 80 FPS`)** with **zero visual loss** (and **`~5.5–7.5 ms` / `133–180 FPS`** on static-light camera pan/orbit).

> **Note on file layout:** As verified in [13_fern_bank_rtx_perf_analysis.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/13_fern_bank_rtx_perf_analysis.md), there are **no** separate `photograph.wgsl`, `bed.wgsl`, or `mirror.wgsl` files. All three passes (`shade`, `bed_pixel`, `mirror_pixel` and their vertex shaders) live in [surface.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl).

---

## 0. Four Pre-Flight Landmines Caught in Source (Do Not Skip)

A naive patch writing `compare: equal` + `cull: back` into `scenes/fern_bank/main.loft` would fail to compile or silently delete cliffs, stream bed, foliage, and reflections. Every landmine below was verified directly in source:

1. **Compiler/runner gap (`draw(...)` does not yet expose `depth_write` / `depth_compare`):**
   - `cull: back` / `cull: front` **works today** ([frame_pass.rs:145](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/frame_pass.rs#L145)).
   - Low-level runner support **already exists**: `Canvas::with_depth_compare(CompareFunction)` ([attachments.rs:31](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L31)) and `DepthDesc { table, write: bool }` ([attachments.rs:88,133-145](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L88-L145)) already emit `depth_read_only: true` + `depth_ops: None` when `write == false`.
   - **Missing glue (~45 LOC across 5 files, Part A below):** `frame_pass.rs:144-164` only accepts `cull`, `blend`, `vertices`; `bundle.rs:614` hardcodes `DepthDesc { table, write: true }`; `execution.rs:73` `RasterState` stores only `(pass, cull, blend)`.
2. **One concatenated `12.58M`-vert draw mixes closed solids and two-sided leaves:**
   - `vertex_at(i)` ([field.wgsl:4-9](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/field.wgsl#L4-L9)) concatenates `Mesh[0..5,588,736]` and `Banks[0..6,992,640]`. Applying `cull: back` to the whole draw deletes half of all ferns, moss tufts, orchids, vines, and swimming fish (`tag >= BLADE`). Solids and thin flora **must** be split into separate draws (or culling kept `none` on flora ranges).
3. **Three verified winding-order inversions (would delete cliffs, bed, or mirror):**
   - **`cliff_node(uv, id)` ([cliffs.wgsl:93](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/cliffs.wgsl#L93)):** `let n = safe_unit(cross(x, y)) * select(1., -1., id == 181u);` — cliff `181` has **opposite triangle winding** to cliff `182`. Fix vertex corner order for `id == 181u` (Part B.1) before enabling backface culling on cliffs.
   - **`beach_vertex` ([grow.wgsl:79-87](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L79-L87)):** `quad(i)` emits `(0,0)→(1,0)→(1,1)` over monotone increasing `(x, z)` in `floor_node` ([valley.wgsl:57-63](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/valley.wgsl#L57-L63)), giving geometric normal `(dx,0,0)×(0,0,dz) = -Y` (**CW from above** — culled by `cull: back` in both `eye_vertex` and `bed_vertex`!). Fix corner winding (Part B.1) or keep `cull: none` on the single `122,880`-vert bed sheet.
   - **Clip-space reflection determinant flips (`det < 0`):**
     - `mirror_vertex` ([surface.wgsl:86-91](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L86-L91)) reflects `p.y = 2.*level() - v.y` (`det < 0`) → **requires `cull: front`** on closed CCW solids.
     - Non-diving `bed_vertex` ([surface.wgsl:79-85](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L79-L85)) maps `(x, y, z) → (+x, -z, -y)` (`det = -1`) → **check exact NDC sign:** for an upward `+Y` face wound CCW from above (`(0,0,0),(0,0,1),(1,0,1)`), `bed_vertex` yields `(-1,+1),(-1,-1),(+1,-1)` whose 2D cross product is `(0,-2)×(+2,0) = +4 > 0` (**CCW in NDC = front-facing!**). Keep `cull: back` for non-diving `bed_vertex` only after verifying `beach_vertex` is fixed to CCW `+Y`! (For diving `bed_vertex`, `half_sky` flips nothing relative to `+Y` camera looking up — verify with `channel=11` / `channel=16` diff gate.)
4. **Water-plane `discard` straddling-triangle trap:**
   - Do **not** return `CULLED` per-vertex when `v.y` is on the wrong side of `level()` — triangles straddling the waterline would drop or distort.
   - Instead, keep the exact clip `discard` inside **zero-ALU prepass fragment shaders** (`bed_clip_depth`, `mirror_clip_depth`) and **delete `discard`** from `bed_pixel` and `mirror_pixel`. Under `compare: equal` + `depth_write: false`, any fragment rejected/discarded in the prepass can **never** match `RearZ`/`BottomZ`, restoring **100% hardware Early-Z** on the heavy shading passes with **bit-exact** clipping.

---

## 1. Realistic Performance Projection (RTX 4080 Super, `1280×720`)

Being exact about what each layer buys (from [13_fern_bank_rtx_perf_analysis.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/13_fern_bank_rtx_perf_analysis.md) measurements: `~0.43 ms` per `12.58M`-vert `depth_only` pass):

| Configuration | Est. GPU ms | FPS | Visual Delta |
|---|---:|---:|---|
| Baseline (current `main.loft`) | `24.49 ms` | `40.8` | Reference (`8.5/10`) |
| **Part A + B only:** Depth prepass + `compare: equal` + `depth_write: false` + solid `cull: back/front` (`+1.35 ms` prepass, `−7.5 to −9.5 ms` overdraw/backface frag) | **`~16.3–18.3 ms`** | `55–61` | **Bit-exact** |
| **Part A + B + Part C:** + exact shadow/opening early-outs, `sand_visibility` XZ/grid cull, `moist_air`/`river_mirror` early-outs (**all 38 passes animated**) | **`~11.5–12.5 ms`** | **`80–87`** | **Zero visible loss** |
| **Part A + B + C + Part D:** + `Controls[6].y` static-light gate (camera pan/orbit skips 9 shadows + `bed`) | **`~5.5–7.5 ms`** | **`133–180`** | **Bit-exact** on static light |

> **Key takeaway:** Prepass + `compare: equal` + `cull: back` alone **cannot** break `12 ms` because `interface_pass` (`3.24 ms`) + shadows (`4.43 ms`) + single-layer `1.0×` fragment ALU on `photograph` + `bed` + `mirror` still total `~16 ms`. Pair **Part A+B** with **Part C** (all zero-visual-loss) to hit the **`~12 ms` (`> 80 FPS`)** target on fully animated frames.

---

## 2. Verified `fern_bank` Vertex Range Partition (for Solid Culling)

From [field.wgsl:4-9](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/field.wgsl#L4-L9), [valley.wgsl:15-17](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/valley.wgsl#L15-L17), [grow.wgsl:334-371](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L334-L371), and [banks.wgsl:11-17,87-90,343-347](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/banks.wgsl#L11-L17):

| Buffer Range (`vertex_at(i)`) | Vertex Count | Contents | Winding (after B.1 fix) | Cull Mode (`eye` / `bed` / `mirror`) |
|---|---:|---|---|---|
| `Mesh[0 .. 800,256]` | `800,256` | Boulders, cobbles, stream bed (`bedrock_vertex` + `beach_vertex`) | Closed solids, CCW outward | **`back` / `back` / `front`** |
| `Mesh[800,256 .. 1,028,352]` | `228,096` | Valley shoulder/rocks (`173..175`) | Closed solids, CCW outward | **`back` / `back` / `front`** |
| `Mesh[1,028,352 .. 4,704,000]` | `3,675,648` | Flora, twigs, branches, canopy, vines, fibres | Mixed two-sided thin geometry | **`none`** |
| `Mesh[4,704,000 .. 5,146,368]` | `442,368` | Cliffs `181`, `182` + `BRIDGE` (`RIDGE_START..+RIDGE_LENGTH`) | Closed/shell (fix `id==181u`!) | **`back` / `back` / `front`** |
| `Mesh[5,146,368 .. 5,588,736]` | `442,368` | Unused / padding (`tag == 0`) or flora tail | — | **`none`** |
| `Banks[0 .. 746,496]` (`CLIFF_ROCK`) | `746,496` | `small_shelf` ledges (`bedrock_vertex`) | Closed solids, CCW outward | **`back` / `back` / `front`** |
| `Banks[746,496 .. 6,992,640]` | `6,246,144` | Bank flora, crown leaves, vines, orchids, fish | Two-sided thin geometry | **`none`** |

**Solid total:** `1,028,352 + 442,368 + 746,496 =` **`2,217,216` verts (`739,072` tris, 17.6% of scene)** — **Wait:** to avoid copying/packing buffers, emit solids in-place via a **single index-remapped `solid_vertex` helper** or simply pack two `draw` calls using a thin `u32` vertex-range offset `(start, count)` — no extra SSBO needed! Because `Mesh` holds `[0..ROCK_END]` (`1,028,352`) and `[RIDGE_START..RIDGE_START+RIDGE_LENGTH]` (`442,368`), and `Banks` holds `[0..CLIFF_ROCK]` (`746,496`), **a single `solid_vertex` with 3 contiguous virtual ranges `[0 .. 2,217,216)`** covers ALL closed solids with **zero extra VRAM and zero extra SSBO bindings**:
```wgsl
const SOLID_ROCK_END   = 1028352u;             // Mesh[0..1028352]
const SOLID_CLIFF_END  = 1470720u;             // + Mesh[RIDGE_START..+RIDGE_LENGTH] (442368)
const SOLID_TOTAL      = 2217216u;             // + Banks[0..CLIFF_ROCK] (746496)

fn solid_vertex_at(i: u32) -> Vertex {
    if i < SOLID_ROCK_END { return Mesh[i]; }
    if i < SOLID_CLIFF_END { return Mesh[RIDGE_START + (i - SOLID_ROCK_END)]; }
    if !wilderness() { return Vertex(0., 0., 0., 0u, 0u, 0u); }
    return unpack_bank(Banks[i - SOLID_CLIFF_END]);
}
```
And the complementary `flora_vertex_at(i)` maps `[0 .. 10,364,160)` (`12,581,376 - 2,217,216`) cleanly across the remaining 3 contiguous slices — **exact 1:1 bijection with zero skipped or double-drawn triangles!**
```wgsl
const FLORA_A_LEN   = 3675648u;  // Mesh[1028352..4704000]
const FLORA_B_START = 5146368u;  // RIDGE_START + RIDGE_LENGTH
const FLORA_B_LEN   = 442368u;   // Mesh[5146368..5588736]
const FLORA_TOTAL   = 10364160u; // + Banks[CLIFF_ROCK..6992640] (6246144)

fn flora_vertex_at(i: u32) -> Vertex {
    if i < FLORA_A_LEN { return Mesh[SOLID_ROCK_END + i]; }
    if i < FLORA_A_LEN + FLORA_B_LEN { return Mesh[FLORA_B_START + (i - FLORA_A_LEN)]; }
    if !wilderness() { return Vertex(0., 0., 0., 0u, 0u, 0u); }
    return unpack_bank(Banks[CLIFF_ROCK + (i - FLORA_A_LEN - FLORA_B_LEN)]);
}
```
*(Bonus: check `solid` first in the prepass! Drawing the `2.22M` opaque rocks/cliffs/ledges **before** the `10.36M` flora in the depth prepass seeds the hardware Hi-Z buffer with thick rock occluders so hidden flora behind cliffs gets Hi-Z rejected even in the prepass!)*

---

## 3. Part A — Minimal Compiler & Runner Enablement (`~45 LOC`, 5 Files, Strictly Additive)

Zero baked engines, zero scene names, preserves backward compatibility for existing bundles and `cull`/`blend` syntax.

### A.1 `crates/loft-ir/src/execution.rs`
1. Bump `VERSION: u32 = 4;` → `5` (line 6), keeping `version >= 3` decoding old `(pass, cull, blend)` tuples untouched.
2. Add `DepthCompare` enum and optional `depth_write` / `depth_compare` fields on `RasterState` (line 73):
```rust
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum DepthCompare { #[default] Default, Less, LessEqual, Equal, Greater, GreaterEqual, Always }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RasterState {
    pub pass: PassId,
    pub cull: CullMode,
    pub blend: BlendMode,
    pub depth_write: bool,          // default: true
    pub depth_compare: DepthCompare, // default: DepthCompare::Default (follows host DepthConvention)
}
```
3. In encode (`lines 381-387`) and decode (`lines 464-470`): when `version >= 5`, encode/decode the 2 extra words (`u32::from(s.depth_write)` and `DepthCompare` tag `0..=6`); when `version < 5`, default to `(depth_write: true, depth_compare: DepthCompare::Default)`.
4. Update the 3 struct-literal test sites: `crates/loft-passes/tests/targets.rs:73-74`, `crates/loft-runner/tests/execution.rs:39,55`, `crates/loft-runner/tests/runner.rs:471`.

### A.2 `crates/loft-passes/src/program.rs`
Extend `DrawTargets` (line 70):
```rust
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct DrawTargets {
    pub colors: Vec<String>,
    pub depth: Option<String>,
    #[serde(skip)] pub raster: Option<(CullMode, BlendMode, bool, DepthCompare)>,
    #[serde(default, skip_serializing_if = "Option::is_none")] pub vertices: Option<u32>,
}
```

### A.3 `crates/loft-passes/src/frame_pass.rs`
In `classify_body` (lines 136-165), parse two optional named arguments on `draw(...)`:
- `depth_write: true | false` (default `true`)
- `depth_compare: less | less_equal | equal | greater | greater_equal | always` (default `DepthCompare::Default`)
```rust
} else if name.name == "depth_write" {
    let b = match word { "true" => true, "false" => false, _ => return Err(err("invalid depth_write".into(), "use depth_write: true or false")) };
    if depth_write.replace(b).is_some() { return Err(err("depth_write is specified twice".into(), "specify depth_write once")); }
    continue;
} else if name.name == "depth_compare" {
    let c = match word {
        "less" => DepthCompare::Less, "less_equal" => DepthCompare::LessEqual, "equal" => DepthCompare::Equal,
        "greater" => DepthCompare::Greater, "greater_equal" => DepthCompare::GreaterEqual, "always" => DepthCompare::Always,
        _ => return Err(err("invalid depth_compare".into(), "use less, less_equal, equal, greater, greater_equal or always")),
    };
    if depth_compare.replace(c).is_some() { return Err(err("depth_compare is specified twice".into(), "specify depth_compare once")); }
    continue;
}
```
Include `depth_write.is_some() || depth_compare.is_some()` in the `let raster = ...` predicate at line 200.

### A.4 `crates/loft-passes/src/bundle.rs`
- Line 537: widen `AuthoredExtra::raster` to `Option<(CullMode, BlendMode, bool, DepthCompare)>`.
- Line 562: emit `RasterState { pass: pass.id, cull, blend, depth_write, depth_compare }`.
- Line 614: replace hardcoded `write: true` with:
  ```rust
  let dw = targets.as_ref().and_then(|t| t.raster.map(|(_, _, dw, _)| dw)).unwrap_or(true);
  depth: depth_att.map(|table| DepthDesc { table, write: dw }),
  ```
- **Clear/Load safety check (NO code edit needed!):** Verify [attachments.rs:112,133-145](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L112-L145):
  - Prepass (`depth_write: true`): `written.insert(id)` succeeds → `LoadOp::Clear(1.0)`, `StoreOp::Store`.
  - Shade pass (`depth_write: false`): `t.write == false` → `depth_ops: None`, `depth_read_only: true`, `depth_write_enabled: Some(false)`. Reads exact prepass depth without clearing or overwriting.
  - Color targets (`Plate`/`Surface`/`Underwater`/`Reflection`): cleared to `[0.; 4]` on the shade pass (first pass writing them).

### A.5 `crates/loft-runner/src/embed.rs` (+ `command.rs` untouched if done here)
In `draw_recipe` ([embed.rs:97-99](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/embed.rs#L97-L99)), map `draw.state.depth_compare` onto the **already-existing** `Canvas::with_depth_compare`:
```rust
fn draw_recipe(&self, canvas: &Canvas, draw: &schedule::Draw) -> RasterRecipe {
    let mut c = canvas.clone();
    if let Some(st) = draw.state {
        use loft_ir::execution::DepthCompare as Dc;
        use wgpu::CompareFunction as Cf;
        let cmp = match st.depth_compare {
            Dc::Default => None, Dc::Less => Some(Cf::Less), Dc::LessEqual => Some(Cf::LessEqual),
            Dc::Equal => Some(Cf::Equal), Dc::Greater => Some(Cf::Greater),
            Dc::GreaterEqual => Some(Cf::GreaterEqual), Dc::Always => Some(Cf::Always),
        };
        if let Some(f) = cmp { c = c.with_depth_compare(f); }
    }
    RasterRecipe::new(&c, &self.layout, draw, self.spec.cull_front, self.additive)
}
```
> **Sanity check:** `Canvas` already derives `Clone` and has `with_depth_compare` ([attachments.rs:23,31](file:///Users/nicholasbardy/git/loft/crates/loft-runner/src/attachments.rs#L23-L31)). Total runner change: **~12 lines**.
> **One-line `command.rs` verify:** On `depth_only` prepasses (`colors.is_empty()`), `RasterRecipe::create` sets `fragment: (!self.fragment.is_empty()).then_some(...)` — passing `depth_only` (empty body) already works as used by `water_vertex`/`to_wall` today.

---

## 4. Part B — Exact `scenes/fern_bank/` Patch (`grow.wgsl`, `cliffs.wgsl`, `surface.wgsl`, `main.loft`)

### B.1 Fix the Two Solid Winding Inversions (Prerequisite for `cull: back`)
1. **`scenes/fern_bank/grow.wgsl:79-87` (`beach_vertex`):** Flip triangle winding from CW (`-Y`) to CCW (`+Y`) so the stream bed matches `bedrock_vertex`:
   ```wgsl
   fn beach_quad_ccw(i: u32) -> vec2f {
       // (0,0)->(0,1)->(1,1) and (0,0)->(1,1)->(1,0) => (+Z)x(+X) = +Y
       let k = i % 6u;
       return vec2f(f32(k == 2u || k == 4u || k == 5u), f32(k == 1u || k == 2u || k == 4u));
   }
   fn beach_vertex(i: u32) -> BankVertex {
       let ij = vec2u((i / 6u) % 128u, i / 768u);
       let grid = vec2f(ij) + beach_quad_ccw(i);
       ...
   ```
2. **`scenes/fern_bank/grow.wgsl:71-78` (`cliff_vertex`):** Cliff `id == 181u` negates its normal in [cliffs.wgsl:93](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/cliffs.wgsl#L93). Swap corners `1↔2` and `4↔5` when `id == 181u` so **both** cliff walls share CCW outward winding:
   ```wgsl
   let q0 = quad(i);
   let q = select(q0, vec2f(q0.y, q0.x), id == 181u); // flips triangle winding for id==181u
   let uv = (vec2f(vec2u(j % grid.x, j / grid.x)) + q) / vec2f(grid);
   ```
   *(Verify with `channel=11` / `channel=16` diff: zero missing pixels on either cliff wall or bed.)*

### B.2 Add Solid/Flora Entry Points + Zero-ALU Clip Prepass Fragments (`scenes/fern_bank/surface.wgsl`)
Keep the **exact same clip expression** in prepass and shade passes so `@builtin(position) z` is **bit-invariant** under `CompareFunction::Equal`:
```wgsl
// --- Virtual solid [0..SOLID_TOTAL) vs flora [0..FLORA_TOTAL) accessors ---
const SOLID_ROCK_END  = 1028352u;
const SOLID_CLIFF_END = 1470720u;
const FLORA_A_LEN     = 3675648u;
const FLORA_B_START   = 5146368u;
const FLORA_B_LEN     = 442368u;

fn solid_vertex_at(i: u32) -> Vertex {
    if i < SOLID_ROCK_END { return Mesh[i]; }
    if i < SOLID_CLIFF_END { return Mesh[RIDGE_START + (i - SOLID_ROCK_END)]; }
    if !wilderness() { return Vertex(0., 0., 0., 0u, 0u, 0u); }
    return unpack_bank(Banks[i - SOLID_CLIFF_END]);
}
fn flora_vertex_at(i: u32) -> Vertex {
    if i < FLORA_A_LEN { return Mesh[SOLID_ROCK_END + i]; }
    if i < FLORA_A_LEN + FLORA_B_LEN { return Mesh[FLORA_B_START + (i - FLORA_A_LEN)]; }
    if !wilderness() { return Vertex(0., 0., 0., 0u, 0u, 0u); }
    return unpack_bank(Banks[CLIFF_ROCK + (i - FLORA_A_LEN - FLORA_B_LEN)]);
}

// --- Zero-ALU clip helpers (identical clip expression, exact straddle clipping) ---
@fragment fn bed_clip_depth(v: Hit) {
    if diving() && (level() - v.p.y) > .001 { discard; }
}
@fragment fn mirror_clip_depth(v: Hit) {
    if (v.p.y - level()) * select(1., -1., diving()) < -.002 { discard; }
}

// --- Vertex wrappers (reuse identical eye/bed/mirror transforms for bit-exact Z) ---
fn eye_from_v(v: Vertex) -> Hit {
    if v.tag == 0u { return Hit(CULLED, vec3f(0), UP, vec2f(0), 0u); }
    return image_vertex(v, sample_clip(position(v)));
}
fn bed_from_v(v: Vertex) -> Hit {
    if !wilderness() || v.tag == 0u { return Hit(CULLED, vec3f(0), UP, vec2f(0), 0u); }
    if diving() { return image_vertex(v, half_sky(position(v) - apparent_eye())); }
    let uv = bed_uv(vec2f(v.x, v.z));
    return image_vertex(v, vec4f((uv - .5) * vec2f(2, -2), (level() + .007 - v.y) * .219, 1.));
}
fn mirror_from_v(v: Vertex) -> Hit {
    if v.tag == 0u || !outdoors() { return Hit(CULLED, vec3f(0), UP, vec2f(0), 0u); }
    return image_vertex(v, mirror_clip(vec3f(v.x, 2. * level() - v.y, v.z)));
}

@vertex fn eye_solid(@builtin(vertex_index) i: u32) -> Hit    { return eye_from_v(solid_vertex_at(i)); }
@vertex fn eye_flora(@builtin(vertex_index) i: u32) -> Hit    { return eye_from_v(flora_vertex_at(i)); }
@vertex fn bed_solid(@builtin(vertex_index) i: u32) -> Hit    { return bed_from_v(solid_vertex_at(i)); }
@vertex fn bed_flora(@builtin(vertex_index) i: u32) -> Hit    { return bed_from_v(flora_vertex_at(i)); }
@vertex fn mirror_solid(@builtin(vertex_index) i: u32) -> Hit { return mirror_from_v(solid_vertex_at(i)); }
@vertex fn mirror_flora(@builtin(vertex_index) i: u32) -> Hit { return mirror_from_v(flora_vertex_at(i)); }
```
*(In `bed_pixel` [surface.wgsl:519] and `mirror_pixel` [surface.wgsl:529], **DELETE the `discard;` lines** — `compare: equal` guarantees only prepass-surviving pixels execute!)*
> Note on `SOLID_*` constants: make `CLIFF_ROCK` (`746496u`) visible from `surface.wgsl` (either move constant to `site.wgsl` or duplicate literal `746496u` — `RIDGE_START` is already imported via `valley.wgsl`).

### B.3 Replace the 3 Passes in `scenes/fern_bank/main.loft` (Lines 201–216)
Replace `bed`, `mirror`, and `photograph` with prepass + `compare: equal` + `depth_write: false` pairs (closed solids **first** to prime Hi-Z with `cull: back` / `cull: front`, flora with `cull: none`):
```loft
  # --- 1. Bed (non-diving det=-1 preserves CCW+Y as NDC CCW => cull: back on solids) ---
  pass bed_pre_solid reads [FrameUniform,Controls,Mesh,Banks] writes [BottomZ] {
    draw(face::bed_solid,face::bed_clip_depth,vertices: 2217216,cull: back)
  }
  pass bed_pre_flora reads [FrameUniform,Controls,Mesh,Banks] writes [BottomZ] {
    draw(face::bed_flora,face::bed_clip_depth,vertices: 10364160,cull: none)
  }
  pass bed_solid reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Underwater,BottomZ] {
    draw(face::bed_solid,face::bed_pixel,vertices: 2217216,cull: back,depth_write: false,depth_compare: equal)
  }
  pass bed_flora reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Underwater,BottomZ] {
    draw(face::bed_flora,face::bed_pixel,vertices: 10364160,cull: none,depth_write: false,depth_compare: equal)
  }

  # --- 2. Mirror (Y-reflection flips winding => cull: front on closed solids!) ---
  pass mirror_pre_solid reads [FrameUniform,Controls,Mesh,Banks] writes [RearZ] {
    draw(face::mirror_solid,face::mirror_clip_depth,vertices: 2217216,cull: front)
  }
  pass mirror_pre_flora reads [FrameUniform,Controls,Mesh,Banks] writes [RearZ] {
    draw(face::mirror_flora,face::mirror_clip_depth,vertices: 10364160,cull: none)
  }
  pass mirror_solid reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Reflection,RearZ] {
    draw(face::mirror_solid,face::mirror_pixel,vertices: 2217216,cull: front,depth_write: false,depth_compare: equal)
  }
  pass mirror_flora reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Reflection,RearZ] {
    draw(face::mirror_flora,face::mirror_pixel,vertices: 10364160,cull: none,depth_write: false,depth_compare: equal)
  }

  # --- 3. Photograph (pure depth_only prepass, zero fragment ALU) ---
  pass photo_pre_solid reads [FrameUniform,Controls,Mesh,Banks] writes [NearZ] {
    draw(face::eye_solid,face::depth_only,vertices: 2217216,cull: back)
  }
  pass photo_pre_flora reads [FrameUniform,Controls,Mesh,Banks] writes [NearZ] {
    draw(face::eye_flora,face::depth_only,vertices: 10364160,cull: none)
  }
  pass photo_solid reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Plate,Surface,NearZ] {
    draw(face::eye_solid,face::shade,vertices: 2217216,cull: back,depth_write: false,depth_compare: equal)
  }
  pass photo_flora reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Plate,Surface,NearZ] {
    draw(face::eye_flora,face::shade,vertices: 10364160,cull: none,depth_write: false,depth_compare: equal)
  }
```
> **Note on `diving()` mode for `bed_pre_solid`:** If `diving()` ever flips `half_sky` winding, guard `bed_pre_solid` / `bed_solid` with `cull: none` when testing underwater shots, or keep `bed_pre_solid` as `cull: back` only after verifying `channel=16` underwater parity.
> **Note on `--repeat open_sample..remember=5`:** Pass names stay contiguous between `open_sample` and `interface_pass` (`photo_pre_solid` .. `photo_flora`), so temporal accumulation works identically!
> **Note on `Color` target clearing across split shade passes:** `Plate`, `Surface`, `Underwater`, `Reflection` are cleared **once** on `*_solid` (`written.insert(id)`); `*_flora` automatically gets `LoadOp::Load` and writes only winning flora pixels!
> **Note on tie-breaking:** Two coplanar triangles (one solid, one flora) share exact depth; `photo_pre_solid` writes first with `Less`, winning ties consistently in both prepass and shade pass.
> **SSBO count:** `<= 6` SSBOs unchanged on every pass (`pre_*` uses only 2 SSBOs!).

---

## 5. Part C — Companion Zero-Visual-Loss Tightening (`16.3–18.3 ms → ~11.5–12.5 ms`)

Apply alongside Parts A+B to cross **`< 12.5 ms` (`> 80 FPS`) on fully animated frames**:

1. **Penumbra early-out in `aperture_visibility` ([openings.wgsl:115-132](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/openings.wgsl#L115-L132)):**
   After the 6 blocker-search taps, if `hits == .27` (all 6 taps unblocked and receiver center `clip.w - closest_depth(i, projection) < 0.012`), return `fade` immediately — skips all **24** (or 8) PCF taps outside penumbra (**exact**). Similarly, skip if all 6 taps + center are deep inside an opaque blocker.
2. **Penumbra early-out in `sun_path` ([view.wgsl:131-155](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/view.wgsl#L131-L155)):**
   In the 8-tap blocker search, track `unblocked` count and `leaf_hit` count. If all 8 taps + center are unblocked (`z <= first`), return `vec4f(0., 0., 0., 1.)` without running the 16-tap PCF loop (**exact** outside shadow/leaf edges).
3. **Skip `192`-clast linear loop in `sand_visibility` ([surface.wgsl:134-152](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L134-L152)):**
   Tighten the early-out with an X-axis bound check matching the deposit footprint (`p.x < -2.6 || p.x > 4.6`) and hoist `bound_sq = 36. * bound * bound` / skip `transposed` yaw matrix when `q > 9. * bound * bound` if `smoothstep` is already near zero. *(Even larger win: bin the 192 deposit indices into a `16×16` XZ tile mask in a 1-workgroup `on load` pass — cuts loop from `192` iterations to `~4–12`, bit-exact!)*
4. **Skip `beam_transmission` when `a < 1e-4` in `moist_air` ([spray.wgsl:164-179](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl#L164-L179)):**
   Move `let a = 1. - exp(-sigma * dt); if a < 1e-4 { continue; }` **above** `let q = on_shadow_map(p); beam_transmission(...)`. Skips 2 texture loads per empty air step (invisible delta `< 0.01%`).
5. **Skip `river_mirror` air/spray marches on near-zero Fresnel ([water.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl) + [spray.wgsl:138-144](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl#L138-L144)):**
   On steep-angle pool pixels where Fresnel reflection weight `< 0.03`, return `surface` directly instead of running `stream_in_air` + `moist_air` along the reflected ray.

*(Part D — optional static-light skip: gate `sun`, `second_layer`, `empty_medium..final_gather`, `windows`, and the 6 opening depth passes on `Controls[6].y` — already computed in [settings.wgsl:16](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/settings.wgsl#L16)! — plus `bed` when `season_s` is unchanged. Cuts interactive camera/orbit frames to **`~5.5–7.5 ms` (`133–180 FPS`)**.)*

---

## 6. Verification & Acceptance Gate

1. **Compiler & runner unit tests (after Part A, single compile batch):**
   - `CARGO_BUILD_JOBS=2 tools/dev.sh test loft-ir` (roundtrip v4 + v5 `RasterState` decode/encode)
   - `CARGO_BUILD_JOBS=2 tools/dev.sh test loft-passes` (parse `depth_write: false, depth_compare: equal`, emit `DepthDesc { write: false }`)
   - `CARGO_BUILD_JOBS=2 tools/dev.sh test loft-runner` (`Canvas::with_depth_compare(Equal)` + `depth_ops: None`)
2. **Exact visual parity checks on `scenes/fern_bank/main.loft`:**
   - Default beauty (`channel=0`): compare RGBA hash / PSNR vs pre-patch baseline (target: **> 55 dB / visually identical** for Parts A+B+C; **bit-exact** for Parts A+B).
   - Winding audit: render `channel=11` (mesh normal) and `channel=16` (surface ID + distance) — verify **zero missing triangles** on cliffs `181`/`182`, stream bed, boulders, ledges, and mirror water reflection.
   - Determinism check: confirm **`det: true`** across all passes (now 47 passes with 3× prepass+solid/flora split, all pure read-only/deterministic).
3. **RTX 4080 Super profiling:**
   - `tools/gpu_lock.sh target/lab/loft profile scenes/fern_bank/main.loft --frames 60`
   - Confirm total GPU frame **`<= 12.5 ms`** (`>= 80 FPS`), `contended: False`, `photo_solid + photo_flora` fragment cost down `> 60%` vs `5.89 ms` baseline.
