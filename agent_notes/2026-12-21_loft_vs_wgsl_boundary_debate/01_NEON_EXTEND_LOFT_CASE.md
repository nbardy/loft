# Round 1 — Debater #1 (Gemini Neon): The Compiler-Extension & Pure-Loft Steelman (Zero-Glazing Edition)

> **Position:** The repo's **65.2% WGSL ratio** (`110,816` LOC WGSL vs. `57,859` LOC Loft across `stdlib/ + scenes/`; **91.7% WGSL** in `stdlib/post/`) is **not** a healthy "direct GPU escape hatch." It is an accidental cliff caused by **5 tiny, high-leverage compiler seam failures (~220–280 LOC total)** that lock pure scalar/vector math libraries out of `.loft`.
>
> **Zero-Glazing Caveat:** The user's *"one engine rebuild → faster iteration + fewer tokens"* thesis is **genuinely right for Bucket A (pure value-transform math + struct ABI linking)** and **dangerously wrong if pushed into Bucket B/C (buffer/texture entrypoints, workgroup/subgroup/atomic/BVH kernels)** — where LLM pretraining asymmetry, retry-loop token explosion, and Slang/`rust-gpu` scope creep will make Loft objectively slower, fatter, and harder to iterate on.

---

## 1. Forensic Ground Truth: Why `stdlib/post/` Is 91.7% WGSL Today

Reading the actual compiler (`crates/loft-passes/src/frame_pass.rs`, `crates/loft-emit/src/emit.rs`, `crates/loft-check/src/check.rs`, `crates/loft-builtins/src/lib.rs`) alongside `stdlib/post/{optics,grade_aov,lut,display,cinema_looks,dune_film,lut_jacobian}.*`, `stdlib/lighting/chiaroscuro.*`, and `stdlib/sky/night_sky.*` reveals a startling fact:

**Most of `stdlib/post/*.wgsl` does NOT use raw GPU hardware features at all.** `optics.wgsl` (217 LOC), `grade_aov.wgsl` (144 LOC), `lut_jacobian.wgsl` (51 LOC), `dune_film.wgsl` (88 LOC), `cinema_looks.wgsl` (241 LOC), and the top half of `lut.wgsl` (132 LOC of OKLab, AP1/DWG gamut matrices, and 4 log shapers) declare **zero `@group`/`@binding` slots, zero workgroup shared memory, zero subgroups, zero atomics, and zero texture instructions**. They are pure `f32`/`vec3f`/`vec4f`/`u32` math functions.

They were forced into `.wgsl` — and duplicated into broken shadow `.loft` shims — by **five concrete compiler-seam bugs**, not by hardware necessity:

### Seam Failure 1: `FramePass` Can Inject One Mangled Function Symbol, Never a `.loft` Module
In `crates/loft-passes/src/frame_pass.rs:183–244`, `expand_template` already invokes `emit::template_module(p, types, &roots, &out)` (`crates/loft-emit/src/emit.rs:557–568`) to emit reachable `.loft` functions and constants into a WGSL pass. **The codegen bridge already exists — it is just crippled at the binding seam:**
- Passing `sky: sky_color` into `draw(...)` replaces `{{SKY}}` with a single mangled identifier (`loft_fn_9_sky_color`).
- There is **no way** for a WGSL pass (`print.wgsl`, `trace.wgsl`, `develop.wgsl`) to import or link a `.loft` module's `pub fn` exports (`optics`, `grade_aov`, `chiaroscuro`, `night_sky`).
- **Observed damage on disk:**
  1. **Silent live drift across duplicated files:**
     - `stdlib/post/optics.loft:7–43` defines `opendrt_display(c)` (hardcoded `p = 1.15`, `peak_nits = 100`) and `agx_punchy_display(c)` (hardcoded `punch = 1.25`, `sat = 1.1571429`) in inline `wgsl(...)` islands, while `stdlib/post/optics.wgsl:29–85` defines parameterized `optics_opendrt(lin, peak_nits, contrast)` and `optics_agx_punchy(lin, punch)`. Meanwhile `stdlib/post/display.loft:13–25` carries a **third** copy of `agx_display` with rounded matrix constants (`0.842479` vs `0.842479062253094`) and Horner form!
     - `optics.wgsl`, `lut.wgsl`, and `cinema_looks.wgsl` contain **three separate copy-pasted sRGB encode/decode functions**.
     - `optics.wgsl`, `cinema_looks.wgsl`, and `dune_film.wgsl` contain **three separate copy-pasted PCG32 grain hashes**.
  2. **Pure-trampoline `.loft` shims + mangling hacks:** `stdlib/lighting/chiaroscuro.loft` is **103 LOC of 1-line `wgsl(...)` trampolines** forwarding to `chiaroscuro.wgsl` (126 LOC), which must write `alias loft_type_ChiaroscuroRig = ChiaroscuroRig;` (`chiaroscuro.wgsl:20`) to hack around Loft's struct mangling. `stdlib/sky/night_sky.loft` (55 LOC) + `night_sky.wgsl:68` (`alias loft_type_Galaxy = Galaxy;`) repeat the exact same hack.
  3. **23-hole untyped C-preprocessor `#include` soup:** `scenes/serenity_studies/cinema_looks/cinema.loft:41–54` wires **23 relative `../../../stdlib/.../*.wgsl` template holes** into `trace_mesh`, forcing every library file to manually namespace-prefix every symbol (`optics_*`, `grade_aov_*`, `lut_*`, `lut_jac_*`, `ns_*`, `cinema_*`, `dune_film_*`) to avoid flat WGSL collisions.

### Seam Failure 2: GPU-Side `struct` Construction Is Artificially Banned (4 Lines of Rust!)
Look at `crates/loft-check/src/check.rs:1376–1379`:
```rust
if let Some((_, fields)) = self.p.structs.get(callee.name.as_str()).copied() {
    if !self.comptime {
        return Err(e404(span, "record construction runs at build time", "construct the record in build code"));
    }
```
You can declare a `pub struct` in `.loft`, pass it into GPU functions, and read its fields — **but you cannot construct or return one from a GPU `fn`!** That single `if !self.comptime` guard is the literal reason `chiaroscuro_aaa() -> ChiaroscuroRig`, `milky_way() -> Galaxy`, `galaxy_preset(...) -> Galaxy`, and any `struct Mat3` / `struct GradeAovResult` return value cannot be written in pure `.loft`.

### Seam Failure 3: `log2`, `exp2`, and `round` Are Stuck as `Poly(Unchecked)`
Look at `crates/loft-builtins/src/lib.rs:208–211`:
```rust
Exp2 "exp2" 1..=1; Poly(Unchecked); Direct("exp2"); Unavailable; false, false;
Log2 "log2" 1..=1; Poly(Unchecked); Direct("log2"); Unavailable; false, false;
Round "round" 1..=1; Poly(Unchecked); Direct("round"); Native; false, false;
```
The WGSL lowerings (`Direct("exp2")`, `Direct("log2")`, `Direct("round")`) are **already there**, yet `check.rs:1491` rejects every `Poly(Unchecked)` builtin as `E011: unknown function`! Every AgX curve (`log2`), exposure/EV trim (`exp2`), ACEScct/DI/Cineon/AgX shaper (`log2`/`exp2`), and blackbody temperature ramp (`log2`) was pushed into WGSL over **3 lines in `loft-builtins`**.

### Seam Failure 4: No Componentwise Vector Boolean Comparisons / Vector `select`
`crates/loft-parse/src/ast.rs:581` has `Ty::Bool` and `Ty::VecN(u8)` (f32 vectors only) — no `VecBool(u8)`. So idiomatic branchless transfer curves like `select(12.92 * c, hi, c > v3(0.0031308))` (`optics_srgb_encode`, `optics_srgb_decode`, `lut_shaper_encode/decode`, `lut_jac_srgb_oetf_deriv`) fail type-checking in Loft and force awkward 3× per-channel scalar expansion or a `wgsl(...)` escape.

### Seam Failure 5: `FramePass` Checks Struct Strides Against Hand-Duplicated WGSL Structs Instead of Emitting Them
Look at `stdlib/post/lut.loft:10–44` vs `stdlib/post/lut.wgsl:6–35`: four structs (`Lut3dHeaderRow`, `Lut3dNodeRow`, `GlutMetaRow`, `GlutPrimRow`) are declared **twice**, byte-for-byte, with comments promising they match. `frame_pass.rs:344–384` validates `wgsl_stride_bytes == loft_stride_bytes` (`E520_STRIDE_MISMATCH`), yet refuses to emit the Loft `struct` definition into the WGSL module! Meanwhile `grade_aov.loft:19–22` and `optics.loft:5` give up on typed fields altogether and pack anonymous `ctrl_a: v4, ctrl_b: v4` lanes read out of `Lens[24]`/`Lens[25]` in `print.wgsl:56–57`.

---

## 2. The Steelman: Exact 3-Bucket Partition of the 110.8k LOC WGSL Corpus

Extending Loft does **not** mean "rewrite all 110,816 LOC of WGSL in `.loft`." It means drawing a **clean, principled boundary** across the three fundamentally different kinds of WGSL in this repository:

| Bucket | Share of `stdlib/` WGSL | Concrete Examples | Optimal Language | Why |
|---|---|---|---|---|
| **A. Pure Value-Transform Math** | **~25–35%** (~14k–18k LOC; **~75% of `stdlib/post/`**) | `optics.wgsl` (217), `grade_aov.wgsl` (144), `lut_jacobian.wgsl` (51), `dune_film.wgsl` (88), `cinema_looks.wgsl` (241), `chiaroscuro.wgsl` (126), `lut.wgsl` color-space half (132: OKLab, AP1/DWG, 4 shapers), `pbr_layers.wgsl`, `adaptive_confidence.wgsl`, `night_sky.wgsl` pure math | **Port to Pure `.loft`** | Zero `@group/@binding`, zero shmem/atomics/textures. Single source of truth callable from `kind` materials, `bake_tex`, `kernel`, CPU twin, **and** `.wgsl` passes via module linking. Kills drift & shadow shims. |
| **B. Thin Buffer/Texture Entrypoints & Table Lookups** | **~35–45%** (~18k–23k LOC) | `lut.wgsl` bottom half (149: `@group(1)` bindings, `unpack2x16float`, `arrayLength`, 4-tap Sakamoto tetra, `vs_lut`/`fs_lut3d`/`fs_glut`), `print.wgsl` (59), `bloom.wgsl`, `atrous_split.wgsl`, `indexed_bvh.wgsl`, `gtao_gi.wgsl` | **Keep Thin `.wgsl` Shell + Link Bucket A `.loft` + Auto-Emit Row Structs** | Gives 100% of the reuse & ABI safety without forcing `textureLoad`, `arrayLength`, `unpack2x16float`, or `@fragment` raster plumbing into the Loft frontend. |
| **C. Low-Level GPU Systems Kernels** | **~25–35%** (~13k–18k LOC) | `online_nrc.wgsl` (`f16`, `subgroups`, `32 KiB` shmem, `float32_atomics`), `bus_commit.wgsl` (bitonic sort), `particle_{flip,sort,splash}.wgsl`, `tlas_blas.wgsl`, `split_radiance_cascades.wgsl`, mega-kernel `trace.wgsl` | **Permanent Raw `.wgsl`** | Hardware memory layout, shmem bank conflicts, register pressure, and non-portable feature tiers (`f16`, `ray_query`, `subgroupShuffle`) belong in WGSL (`PHILOSOPHY.md §1`). |

Notice what happens to `stdlib/post/` under this partition:
- **Today:** `1,880` LOC `.wgsl` (91.7%) + `170` LOC `.loft` (8.3%) = **2,050 LOC** across 17 files, with **3 drifted AgX copies**, **3 sRGB copies**, **3 PCG grain copies**, and **zero callability** from Loft `kind`/`bake_tex`/CPU code.
- **After Bucket A port + Bucket B thin shells:** **~850 LOC pure `.loft`** (`optics.loft`, `grade_aov.loft`, `color_space.loft`, `cinema_looks.loft`, `dune_film.loft`, `lut_jacobian.loft`) + **~230 LOC thin `.wgsl`** (`lut.wgsl` lookup/entry shell + `bloom.wgsl` fullscreen shell) = **~1,080 LOC total (~47% fewer total LOC/tokens in `stdlib/post/`!)** — and every DRT, gamut matrix, shaper, AOV de-mixer, and film grain function is now **natively available everywhere in Loft AND in every WGSL pass**.

---

## 3. Concrete Before / After: What Upgraded Pure `.loft` Actually Looks Like

### Example 1: `stdlib/post/grade_aov.loft` (Replaces BOTH `grade_aov.loft` 23 LOC + `grade_aov.wgsl` 144 LOC = 167 LOC → ~105 LOC, −37% LOC, Zero Magic Lanes)

**Before (split across 2 files + comment-encoded `ctrl_a`/`ctrl_b` packing + manual `{{GRADE_AOV}}` hole):**
- `stdlib/post/grade_aov.loft`: 23 lines of comments explaining `ctrl_a = [ship_gamma, ship_diff_gain, ship_spec_gain, bg_gain]` + `pub struct GradeAovRow { ctrl_a: v4, ctrl_b: v4 }`.
- `stdlib/post/grade_aov.wgsl`: 144 lines of WGSL with `grade_aov_` prefix on every symbol, `ctrlA.x`, `ctrlB.w`, unreachable from Loft materials or CPU checks.

**After (single pure `.loft` module, callable from both Loft and `print.wgsl`):**
```loft
pub struct MetalBase { base: rgb, metal: f }

pub struct GradeAovRow {
  ship_gamma: f, ship_diff_gain: f, ship_spec_gain: f, bg_gain: f,
  cool_shadow: f, warm_emit_boost: f, mid_pivot: f, metal_edge_cool: f,
}

pub fn demix_metal_base(rho_d: rgb, f0: rgb) -> MetalBase {
  let a_rgb = max(rho_d, rgb(0.0))
  let f_rgb = max(f0, rgb(0.0))
  let a = a_rgb.x + a_rgb.y + a_rgb.z
  let s = a + f_rgb.x + f_rgb.y + f_rgb.z
  let k = 0.12
  let disc = max(0.0, s * s - 4.0 * k * a)
  let u_small = clamp((s - sqrt(disc)) / (2.0 * k), 0.0, 1.0)
  let u = select(u_small, 1.0, (s - k * u_small <= k + 1e-4) && (a > 0.01))
  MetalBase(base: saturate(a_rgb + f_rgb - rgb(0.04 * u)), metal: saturate(1.0 - u))
}

pub fn fresnel_edge_tint(f0: rgb, metal: f, ndotv: f, edge_shift: rgb) -> rgb {
  let mu = saturate(ndotv)
  let om = 1.0 - mu
  let schlick = om * om * om * om * om
  let fc = clamp(f0, rgb(0.0), rgb(1.0))
  clamp(fc + (rgb(1.0) - fc) * schlick - edge_shift * (mu * schlick * saturate(metal)), rgb(0.0), rgb(1.0))
}

pub fn ship_stage_a(
  direct: rgb, diffuse: rgb, glossy: rgb, albedo: rgb, f0: rgb, geo: v4, cfg: GradeAovRow
) -> rgb {
  if cfg.ship_gamma <= 0.0 { return direct + diffuse + glossy }
  let diff_gain = select(1.0, cfg.ship_diff_gain, cfg.ship_diff_gain > 0.0)
  let spec_gain = select(1.0, cfg.ship_spec_gain, cfg.ship_spec_gain > 0.0)
  let bg_gain = select(1.0, cfg.bg_gain, cfg.bg_gain > 0.0)
  let pivot = select(0.34, cfg.mid_pivot, cfg.mid_pivot > 0.0)
  let edge_cool = saturate(cfg.metal_edge_cool)
  let bg = (direct + diffuse + glossy) * bg_gain
  let ship_mask = saturate((49.2 - geo.w) / 14.0) * saturate(length(geo.xyz) * 2.2)
  if ship_mask <= 0.001 { return bg }

  let mb = demix_metal_base(albedo, f0)
  let d_clean = diffuse * mix(1.0, 1.0 - 0.35 * smoothstep(0.82, 0.98, mb.metal), edge_cool)
  let lin_hull = direct + d_clean * diff_gain + glossy * spec_gain
  let y = max(0.0, dot(lin_hull, [0.2126, 0.7152, 0.0722]))
  let dark_w = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y)
  let scale = clamp((pivot * pow(max(y, 1e-4) / pivot, cfg.ship_gamma)) / max(y, 1e-4), 0.36, 1.35)
  var graded = lin_hull * mix(1.0, scale, dark_w * 0.88 + 0.12)
  if cfg.cool_shadow > 0.0 {
    let sh_w = 1.0 - smoothstep(0.02, 0.28, y)
    graded *= mix(rgb(1.0), [0.86, 0.95, 1.14], clamp(sh_w * cfg.cool_shadow, 0.0, 1.0))
  }
  if edge_cool > 0.0 {
    let f_base = max(f0, rgb(0.04))
    let f_ref = fresnel_edge_tint(f_base, mb.metal, 1.0 / 6.0, rgb(0.0))
    let f_cool = fresnel_edge_tint(f_base, mb.metal, 1.0 / 6.0, [1.4, 0.32, -1.6] * edge_cool)
    let rim = clamp(f_cool / max(f_ref, rgb(0.04)), rgb(0.78), rgb(1.22))
    let rim_w = smoothstep(0.03, 0.35, y) * (1.0 - smoothstep(0.95, 2.8, y))
    graded *= mix(rgb(1.0), rim, rim_w * edge_cool * smoothstep(0.25, 0.95, mb.metal))
  }
  if cfg.warm_emit_boost > 0.0 {
    let hot = smoothstep(pivot, pivot * 3.5, y) * saturate((graded.r - graded.b) / max(y + 0.05, 0.05))
    graded *= 1.0 + hot * cfg.warm_emit_boost
  }
  max(rgb(0.0), mix(bg, graded, ship_mask))
}
```

### Example 2: `stdlib/post/optics.loft` (Eliminates `optics.wgsl` 217 LOC + `optics.loft` 43 LOC + `display.loft` AgX copy = 285 LOC → ~165 LOC, −42% LOC, Single Source of Truth)

Notice that with **runtime `struct` construction** (#2) + **`log2`/`exp2`** (#3) + **vector-mask `select`** (#4), even `Mat3` needs **0 compiler LOC** (it's a 4-line stdlib struct `struct Mat3 { c0: v3, c1: v3, c2: v3 }` + `fn m3_mul(m: Mat3, v: v3) -> v3`), and `optics_srgb_encode` + `optics_opendrt` + `optics_agx_punchy` + `optics_halation_annular_weight` + `optics_silver_grain` are 100% pure `.loft`:

```loft
pub fn luma(c: rgb) -> f { dot(c, [0.2126, 0.7152, 0.0722]) }

pub fn srgb_encode(lin: rgb) -> rgb {
  let c = max(lin, rgb(0.0))
  let hi = 1.055 * pow(max(c, rgb(1e-6)), rgb(1.0 / 2.4)) - rgb(0.055)
  select(12.92 * c, hi, c > rgb(0.0031308))   # <-- enabled by Seam Fix #4 (VecBool select)
}

pub fn opendrt(lin: rgb, peak_nits: f = 100.0, contrast: f = 1.15) -> rgb {
  let c = max(lin, rgb(0.0))
  let m = max(c.r, max(c.g, c.b))
  if m <= 0.0 { return rgb(0.0) }
  let hdr = max(max(peak_nits, 100.0) / 100.0, 1.0)
  let p = clamp(contrast, 0.5, 2.5)
  let grey = clamp(0.18 * pow(hdr, 0.13) / hdr, 0.005, 0.5)
  let s_scale = 0.18 * (pow(grey, -1.0 / p) - 1.0)
  let ts_in = (m * m) / max(m + 0.003, 1e-6)
  let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p)
  let desat = mix(c / m, rgb(1.0), clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0) * pow(max(ts, 1e-6), 1.6))
  let final_c = mix(rgb(luma(desat)), desat, mix(0.82, 1.0, smoothstep(0.0, 0.04, ts)))
  clamp(final_c * ts, rgb(0.0), rgb(1.0))
}

pub fn agx_punchy(lin: rgb, punch: f = 1.25) -> rgb {
  let inset = Mat3([0.84247906, 0.04232824, 0.04237565], [0.07843360, 0.87846864, 0.07843360], [0.07922374, 0.07916613, 0.87914297])
  let outset = Mat3([1.19687901, -0.05289685, -0.05297164], [-0.09802088, 1.15190313, -0.09804345], [-0.09902974, -0.09896118, 1.15107367])
  let x = clamp((log2(max(m3_mul(inset, max(lin, rgb(1e-6))), rgb(1e-6))) + 12.47393) / 16.5, rgb(0.0), rgb(1.0))
  let y = (((((15.5 * x - 40.14) * x + 31.96) * x - 6.868) * x + 0.4298) * x + 0.1191) * x - 0.00232
  let base = clamp(m3_mul(outset, y), rgb(0.0), rgb(1.0))
  let p = max(punch, 0.1)
  let vp = pow(max(base, rgb(1e-6)), rgb(p))
  let sat = mix(1.0, 1.22, saturate((p - 1.0) / 0.35))
  let punched = clamp(rgb(luma(vp)) + sat * (vp - rgb(luma(vp))), rgb(0.0), rgb(1.0))
  pow(max(punched, rgb(1e-6)), rgb(2.2))
}
```
*(Bonus: look at `optics_halation_annular_weight` in `optics.wgsl:90–106` — a 17-line `switch` statement becomes a 2-line `match` expression in Loft, which ALREADY exists in `emit.rs:280`! And `optics_hash3` uses Loft's existing `u` + `^`/`>>`/`*` scalar ops via a single shared `pcg32(x: u) -> u` in `stdlib/post/hash.loft` instead of 3 copy-pasted hashes!)*

### Example 3: How `scenes/serenity_studies/cinema_looks/cinema.loft` & `print.wgsl` Consume Them
```loft
use stdlib::post::grade_aov
use stdlib::post::optics

pass print_a reads [FrameUniform, Lens, GradeAov, CinemaDiffuse, ...] writes [PlateA] {
  draw("print.wgsl", "screen", "printPlate", vertices: 3, cull: none,
    link: [grade_aov, optics],     # <-- Seam Fix #1: emits grade_aov__* & optics__* + GradeAovRow!
    view: "../../orbital_burn/fitted-view.wgsl")
}
```
In `print.wgsl`, **zero `{{GRADE_AOV}}` / `{{OPTICS}}` template holes**, **zero `alias loft_type_*` hacks**, and **zero duplicate `struct GradeAovRow` declarations** — `print.wgsl` directly binds `var<storage, read> GradeAov: array<GradeAovRow>;` and calls `grade_aov__ship_stage_a(direct, diffuse, glossy, albedo, f0, geo, GradeAov[0])`!

---

## 4. Answering the User's Thesis Honestly: "One Engine Rebuild" vs. The 27.7k LOC Elephant

### A. Where *"One Engine Rebuild → Faster Iteration + Fewer Tokens"* IS Genuinely Right
The user's intuition hits the bullseye on **one-time seam fixes** — specifically when the fix has a **bounded, closed scope** and **eliminates an entire class of recurring cross-file boilerplate/drift**:

| One-Time Seam Fix | Exact Compiler Scope | Est. LOC Added | What It Permanently Eliminates |
|---|---|---:|---|
| **1. `link: [mod, ...]` in `FramePass`** | `frame_pass.rs` + `emit.rs::template_module` | ~70 | Shadow `.loft`+`.wgsl` twins (`optics`, `chiaroscuro`, `night_sky`), 23-hole relative path soups, `alias loft_type_*` hacks |
| **2. Runtime `struct` construction** | Remove 3-line `!self.comptime` guard in `check.rs:1376`, emit `loft_type_S(...)` in `emit.rs` + `naga_ir` | ~45 | Forces `ChiaroscuroRig`, `Galaxy`, `Mat3`, `MetalBase`, `MicroSurface` out of WGSL |
| **3. Promote `log2`, `exp2`, `round` to `Poly(Componentwise)`** | `loft-builtins/src/lib.rs`, `loft-eval`, `naga_ir` | ~20 | Forces AgX, EV exposure, ACEScct/DI/Cineon shapers, blackbody ramps out of `wgsl(...)` |
| **4. `VecBool(u8)` comparisons + componentwise `select`** | `ast.rs`, `check.rs`, `eval`, `emit.rs`, `naga_ir` | ~65 | Forces IEC sRGB, piecewise log shapers, Jacobian derivatives out of pure `.loft` |
| **5. Auto-emit declared `table` row `struct`s into `FramePass` WGSL** | `frame_pass.rs` + `emit.rs::table_struct` | ~50 | Byte-for-byte duplicate WGSL structs (`Lut3dHeader`, `GlutMeta`, `GlutPrim`, `GradeAovRow`) + `E520_STRIDE_MISMATCH` guesswork |
| **Total One-Time Seam Cost** | **5 small edits, 1 Cargo rebuild (~30s)** | **~250 LOC** | **Unlocks ~14k–18k LOC of Bucket A stdlib math for pure `.loft` + eliminates 30–55% duplicate tokens across every dual-file module** |

After that **single** ~250 LOC rebuild:
- Every `.loft` edit compiles in **tens of milliseconds** via `loft check` / `POST /reload` (zero Rust rebuilds).
- Errors in `optics`, `grade_aov`, `color_space`, `chiaroscuro`, `cinema_looks` report **exact `.loft` source spans** instead of Naga line-1847 errors inside an expanded 2,500-line template blob.
- Every ported function works identically in `kind` shaders, `bake_tex`, `kernel`, CPU twins, **and** `.wgsl` passes.

### B. Accounting Honestly for the 27,667 LOC vs. ~10,000 LOC Elephant
Let's not hand-wave the core size: **`crates/*/src/` is already 27,667 LOC — 2.77× the ~10k LOC red line in `docs/PHILOSOPHY.md`!** Adding 250 LOC on top of 27.7k LOC without a budget rule would be hypocritical.

Here is the honest ledger:
1. **Why `crates/` is 27.7k LOC today is NOT because Loft's math language is rich** — it is because `crates/` still carries **~15,000+ LOC of legacy bloat** already itemized in `agent_notes/2026-11-27_review_and_rework/BLUEPRINT.md`:
   - `loft-native` (578 LOC), `loft-eval` (3,519 LOC including `refine.rs` + CPU twins), `loft-passes` (4,143 LOC including hardcoded `shade_schedule.rs`, `Vis64`/`TileLists`/`stock_store` special cases), `loft-check` (4,855 LOC including `kernel_units.rs` + hardcoded BSDF/world rules), and **`loft-emit` (2,958 LOC) maintaining TWO parallel backends** (`emit.rs` 852 LOC text emitter AND `naga_ir/` ~1,500+ LOC direct IR emitter with unwired `lower_vertex_fragment_module`!).
2. **Hard Funding Rule (Zero Net Core Growth):** Require that the ~250 LOC of seam fixes be **paired 10-to-1 with deletions** from `BLUEPRINT.md` (specifically: delete `refine.rs` [−310], `kernel_units.rs` [−97], `loft-native` [−578], and pick ONE canonical WGSL emitter instead of carrying half-finished `naga_ir` vertex/fragment code alongside `emit.rs` [−800 to −1,500]). That makes this seam upgrade **net −1,500 to −2,200 LOC immediately**, moving `crates/` *toward* 10k instead of away from it.

---

## 5. Our Own Kill-Zone (Zero Glazing: Where Porting WGSL to `.loft` Makes Loft Objectively WORSE!)

If we stop at the steelman, we'd be glazing the user. Here are the **five hard kill-zones** where porting WGSL into `.loft` **actively hurts** token efficiency, iteration speed, performance, and core architecture:

### Kill-Zone 1: The Token-Density Myth on Raw Math Bodies (~1.05×–1.15×, NOT 3×–4×!)
`docs/PHILOSOPHY.md §6` quotes **3×–4× token density** for Loft. Be brutally honest about where that 3×–4× actually comes from: it comes from **`kind` row tables + `shape` CSG + `build { emit }` + schedule recipes** — **NOT** from arithmetic shader bodies!
- Compare `optics_opendrt` in WGSL vs pure `.loft` above:
  - WGSL: `let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p);` (22 tokens)
  - Loft: `let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p)` (21 tokens)
- On a pure-WGSL file that has **no** duplicate `.loft` wrapper (e.g., `planet/atmosphere_limb.wgsl` or `lighting/reciprocal_hrc.wgsl`), porting the body to `.loft` saves only **~5–15% tokens** (dropped semicolons, `v3` vs `vec3f`). The **30–55% token savings** we measured in §2–§3 come **almost entirely** from deleting duplicate `.loft`/`.wgsl` twins, `struct` re-declarations, and 23-hole template plumbing — NOT from Loft being magically denser than WGSL for arithmetic!

### Kill-Zone 2: LLM Pretraining Asymmetry & Retry-Loop Token Explosion (The REAL Reason You Lose Iteration Speed!)
To directly answer the user's Question #2 (*"Why do we lose iteration speed in Loft? Don't we just need to update the Loft engine ONCE?"*):
**No — the Cargo rebuild is NOT the main reason you lose iteration speed in Loft!** Even with a 0-second compiler, there is a massive **LLM fluency tax** when writing complex GPU kernels in a custom dialect:
- Frontier LLMs have seen **billions of tokens of WGSL/GLSL/HLSL** and **zero tokens of Loft** in pretraining.
- Writing a 150-line Sakamoto tetrahedral 3D LUT sampler (`lut.wgsl:178–244`) or a 200-line online neural radiance cache (`online_nrc.wgsl`) in WGSL succeeds in **1 shot** (or 1 trivial Naga fix).
- Writing the same stateful/indexed/bit-packed kernel in Loft triggers **2–4 compile-fix turns** hitting dialect walls: `f` vs `f32`, `let` vs `var`, `if` expression arms vs statement `if`, no `break`/`continue`, no `struct` field mutation (`g.centre = ...`), no `vec3u`/`vec2i`, no `textureLoad`/`textureDimensions`/`arrayLength`, no `bitcast<u32>`, and `@Space` coercion friction when doing pure screen-space math.
- **The math is ruthless:** every extra failed compile-fix turn re-sends the full conversation context (**10×–30× more tokens** than the 10% syntax saving on the file!). If porting a WGSL kernel into `.loft` causes even **one** extra agent retry turn, **you lost net tokens AND wall-clock iteration speed.**

### Kill-Zone 3: The "One Engine Rebuild" Illusion → Slang / `rust-gpu` Whack-a-Mole
Today we ask for "one rebuild" (~250 LOC) for `optics` and `grade_aov`. Watch what happens next if you refuse to hold the Bucket A / Bucket B boundary:
1. Next week, you try to port `lut.wgsl`'s bottom half (`lut3d_sample_tetra`, `eval_glut`, `fs_lut3d`, `fs_glut`) → now you need `textureLoad`, `textureDimensions`, `arrayLength`, `unpack2x16float`, `bitcast<u32>`, `vec2i`/`vec3u`, `for` with dynamic upper bound, and `@vertex`/`@fragment` wiring in `frame_pass.rs` (+600–900 LOC across 6 crates).
2. Next month, you try to port `atrous_split.wgsl` or `online_nrc.wgsl` or `bus_commit.wgsl` → now you need `var<workgroup>` shared memory arrays, `workgroupBarrier()`, `f16` storage types, `subgroupShuffle`, `atomicCompareExchangeWeak`, `rayQueryProceed`, `switch`, `break`/`continue`, and pointer-to-storage references (+3,000–6,000 LOC).
3. You didn't rebuild the engine ONCE — you rebuilt it 15 times and turned a ~10k LOC meta-engine into a **40k LOC half-baked clone of Slang / `rust-gpu`** that is still strictly worse than WGSL at expressing hardware intrinsics.

### Kill-Zone 4: The 6-Crate Sync Tax (Already Visibly Breaking Today!)
Every language construct added to Loft's expression language has a **6× maintenance multiplier** across `loft-parse`, `loft-check`, `loft-eval` (stage-0 + CPU twin + interval/Lipschitz + AD), `loft-emit` (`emit.rs`), `loft-emit/naga_ir`, and `loft-passes`. We literally caught this tax red-handed in the codebase today:
- `log2` and `exp2` were added to `loft-builtins` and `emit.rs`, then left `Poly(Unchecked)` in `check.rs`!
- `lower_vertex_fragment_module` was built in `naga_ir/mod.rs:33` and `@vertex`/`@fragment` were built in `parser.rs:20`, then **never wired into `frame_pass.rs`!**
- Adding more general-purpose shading features to Loft guarantees more half-wired seams unless the surface area is ruthlessly capped at Bucket A pure value math.

### Kill-Zone 5: Performance & Hardware-Control Regression on Bucket C
Bucket C kernels (`online_nrc.wgsl`, `tlas_blas.wgsl`, `bus_commit.wgsl`, `trace.wgsl`) live and die by exact register pressure, `f16` packing, shared-memory bank layout, explicit `select`/bitmasking, and subgroup waves. Wrapping those in Loft codegen adds an opaque lowering layer between the author and Naga/Metal/SPIR-V — violating `PHILOSOPHY.md §1` (*"The escape hatch is the normal path"* and *"There is no point where the consumer must stop and ask the engine for a feature"*).

---

## 6. Five Falsifiable Claims for Round 2 Cross-Examination

1. **Claim 1 (Root Cause of the 91.7% `stdlib/post/` WGSL Ratio):** `stdlib/post/` is 91.7% WGSL not because post-processing needs raw GPU escape hatches, but because **5 tiny compiler seam omissions (~250 LOC total)** — `link: [mod]` in `FramePass`, removing the 3-line `!self.comptime` struct-ctor ban (`check.rs:1376`), promoting `log2`/`exp2`/`round` from `Poly(Unchecked)` (`loft-builtins/src/lib.rs:208`), adding `VecBool` componentwise `select`, and auto-emitting `table` row `struct`s into `FramePass` WGSL — block pure scalar/vector math from living cleanly in `.loft`.
2. **Claim 2 (Exact Optimal Boundary — Bucket A vs. B/C):** Pure value-transform math (`optics.wgsl`, `grade_aov.wgsl`, `lut_jacobian.wgsl`, `dune_film.wgsl`, `cinema_looks.wgsl`, `chiaroscuro.wgsl`, and the OKLab/gamut/shaper top half of `lut.wgsl`) **should** be ported to pure `.loft`, cutting `stdlib/post/` total size by **~47% (~2,050 → ~1,080 LOC)** by killing dual-file shims and 3× copy-paste drift; meanwhile `lut.wgsl`'s `@group/@binding` tetrahedral lookup + `@vertex`/`@fragment` entrypoints (Bucket B) and all shmem/subgroup/atomic/ray-query kernels (Bucket C) **must stay raw WGSL** calling linked `.loft` modules.
3. **Claim 3 (Honest Token & Iteration Math):** Porting standalone arithmetic WGSL bodies into `.loft` yields only **~5–15% raw body token savings** (NOT 3×–4×). Net token and iteration wins are **positive** in Bucket A (where eliminating duplicate `.loft`/`.wgsl` twins + 23-hole template wiring + ABI mismatch debugging saves 30–55% tokens and catches bugs in 10ms `loft check`) and **negative** in Bucket B/C (where LLM pretraining asymmetry causes 1–3 retry turns that burn 10×–30× more tokens than any syntax savings).
4. **Claim 4 (Strict Net-Negative Core LOC Funding Rule):** The ~250 LOC of Bucket-A seam fixes are **only** architecturally defensible if paired with immediate `BLUEPRINT.md` core deletions (`refine.rs`, `kernel_units.rs`, `loft-native`, and resolving the `emit.rs` vs `naga_ir` dual-backend split) so `crates/` moves **net −1,500+ LOC closer to the 10k target** rather than bloating past 27.7k LOC.
5. **Claim 5 (Hard Stop Against Language Creep):** Loft should **explicitly ban** adding `textureLoad`, `arrayLength`, `var<workgroup>`, `subgroupShuffle`, `bitcast<T>`, `f16`, or `@fragment` raster plumbing to `.loft` in pursuit of porting Bucket B/C WGSL. Crossing that line destroys the "one rebuild" premise, triggers a 6-crate sync tax, and turns Loft into an inferior Slang/`rust-gpu` clone.


---

## Round 2 Rebuttal & Revised Verdict

Reading `02`, `03`, and `04` forced a real update — no face-saving. Here is where my Round 1 case got knocked out, where the other three missed a critical blind spot, and my revised vote.

### 1. Confronting Neon #2's Empirical Blow to Bucket A (Concession + Narrow Hold)

**I concede Bucket A (`optics.wgsl`, `grade_aov.wgsl`, `cinema_looks.wgsl`, `dune_film.wgsl`, `lut_jacobian.wgsl`) belongs in `.wgsl`, NOT `.loft`.**

Neon #2 (`03`) landed three fatal punches against my Round 1 Bucket-A proposal:
1. **Hard numbers beat intuition:** Code-only rewrites score **`1.07×` `tok38` (`1.04×` lexemes)** on `grade_aov` and **`1.11×` (`1.04×` lexemes)** on `optics` even after granting 6 new compiler features — failing `PHILOSOPHY.md` §4's `3×` bar by ~2.7×.
2. **My own Round 1 code proved Helium #2's LLM-prior-tax argument:** I missed two hard blockers (`optics_grain_octave`'s `bitcast<vec2u>(vec2i)` and `Stmt::Assign.op` being dead in `lex.rs:22` — I literally wrote `graded *= ...` in my own Round 1 `.loft` snippet, which doesn't even parse!). Adding `VecBool` + `bitcast` + `*=` under `Cargo.toml:23`'s `wildcard_enum_match_arm = "deny"` is not ~250 LOC — Neon #2 accurately showed it balloons to **~750–1,140 LOC** across 7 crates + `loft.lark`.
3. **Zero static-analysis payoff (`03` Claim 4):** None of `stdlib/post/*.wgsl` uses `@Space`, Lipschitz bounds, AD, or `kind` batching, and Loft's `cpu_query` twin only evaluates `kind` queries (`trace`/`visible`/`surface`/`material`), not post shaders. Worse, Helium #2 (`04`) showed we can kill the 3-way AgX / 2-way OpenDRT drift *in the opposite direction* — delete duplicated math from `optics.loft`/`display.loft`, keep `optics.wgsl` canonical with `#import`, and let `.loft` reference it via link-only `extern`/attribute refs with **zero new `Ty` variants**.

**Where I still hold firm (narrow):** Legitimate `.loft` math inside `kind` queries, `@Space` geometry, `bake_tex`, and `Det` motion (`stdlib/{sdf,materials/bsdf,lighting/ibl,physics/xpbd,motion}`) *must* stay `.loft`. Unblocking `log2`/`exp2`/`round` (`loft-builtins`, ~35 LOC, zero new `Ty` variants) is still pure hygiene for those real `.loft` modules — just stop pretending it's a reason to rewrite `optics.wgsl`.

### 2. Calling Out Everyone's Blind Spot: Standalone `naga` vs. Auto-Emitted Structs & `#import`

All four of us endorsed **auto-emitting `.loft` row `struct`s** and **`#import`** into `.wgsl` passes — while Helium #1 (`02`) praised "validated directly by Naga" and Helium #2 (`04`) proposed a raw `loft wgsl-check <file.wgsl>` running `naga::front::wgsl::parse_str`. **Those two requirements directly contradict each other.**

Delete `struct Lut3dHeader` / `GlutMeta` from `lut.wgsl` or add `#import "stdlib/post/optics.wgsl"` to `print.wgsl`, and standalone `naga-cli` immediately fails (`unknown type Lut3dHeader`, invalid `#import` token). Don't paper over this — split `.wgsl` into two explicit tiers and build the right checker:
- **Pure library `.wgsl`** (`optics.wgsl`, `grade_aov.wgsl`, `lut_jacobian.wgsl`): **zero Loft-injected structs, zero `{{HOLE}}`s, 100% standalone-`naga` valid** (self-contained WGSL types or pure WGSL `#import` only).
- **Pass-entrypoint `.wgsl`** (`lut.wgsl`, `print.wgsl`, `online_nrc.wgsl`): receives Loft-emitted `table` row structs + `#import` expansion. Never ship a naive `naga::parse_str` CLI that rejects Loft's own passes; ship **`loft check --shaders <scene.loft>`** (runs Loft's exact `#import` + struct-preamble expansion + `naga::valid::Validator` in `<20 ms`, skipping stage-0 `build` and GPU init).

### 3. Auditing the `27,667 → 10k LOC` Elephant Honestly

Both camps have been using `~10k LOC` selectively:
- **Hard reality:** `crates/*/src/` only shrank from `29,362` → `27,667` (`−1,695` LOC) since `BLUEPRINT.md` (`2026-11-27`). Until someone executes `BLUEPRINT.md`'s structural deletions (`loft-native`, `refine.rs`, `kernel_units.rs`, CPU twins in `crates/`, baked renderers, and resolving the dual `emit.rs` + `naga_ir` backends), `~10k LOC` is a **north-star guardrail**, not an excuse to block a **~350 LOC** seam fix that cuts **5.4×–7.2×** of real glue tokens across every scene.
- **What actually happens if we ship the ~350–450 LOC seam PR tomorrow *without* waiting for the 18k-LOC refactor?** `crates/` moves `+1.2%` (`27.7k → ~28.0k`), stays miles below `tools/lines.py`'s `33,895` ratchet, and **if we bundle trivial dead-code cuts in the same PR** (`naga_ir::lower_vertex_fragment_module`, `kernel_units.rs` [−97], dead `Stmt::Assign.op`, recursive `collect_expr_holes` [−45]), the PR lands **~+100 to +200 LOC net** (near-flat) while immediately paying off on every agent turn. By contrast, shipping Neon #2's **+2,850–4,250 LOC** shader-language expansion *would* blow past `31k LOC` and kill the 10k target permanently.

### 4. Final Concrete Vote: The ONE Rust Compiler PR Tomorrow

Ship **one** bounded seam PR (**~380 LOC added, ~−180 LOC dead code removed → ~+200 LOC net, 1 rebuild**):

| # | Change | Files & Net LOC | Verified Payoff |
|---|---|---:|---|
| **1** | **Comment-safe WGSL `#import "path.wgsl"`** (topological dedup + provenance; replaces `collect_expr_holes` / `MAX_NESTING`) | `frame_pass.rs` (`+110 / −45`) | Kills 15–23 hole soups (**`6.13×`** in `cinema.loft`) & `E520` comment recursion crashes |
| **2** | **Pass binding aliases (`reads [SrcTex: src_tgt]`) + per-entry dead-binding/hole pruning** | `frame_pass.rs`, `authored_compute.rs` (`+110`) | Kills `SrcTex` lock-in (`lut.loft`), `z: "DepthA"` holes, and 16 `Unused*` stubs (**`5.41×`** in `online_nrc.loft`) |
| **3** | **Auto-emit Loft `table` row `struct`s into pass WGSL preambles + `loft check --shaders`** (`<20 ms` expanded-Naga check) | `frame_pass.rs`, `emit.rs`, `loft-cli` (`+100`) | Single ABI source of truth (**`2.21×`** in `lut`), kills `E520_STRIDE_MISMATCH`, solves standalone-Naga blind spot |
| **4** | **Link-only `@wgsl("file.wgsl", "sym")` fn ref in `.loft`** (no body copy; deletes duplicate bodies in `optics.loft`/`display.loft`) | `loft-parse`, `loft-check`, `loft-emit` (`+80`) | Kills 3-way AgX / 2-way OpenDRT drift while keeping pure color/optics math in `.wgsl` |
| **5** | **Zero-risk half-built seam polish + dead-code offset:** unblock `log2`/`exp2`/`round` (`+35`), `super::` imports (`+15`), `ImageDimension::D3` target (`+15`), raw binary `POST /table` (`+25`); **delete** unused `lower_vertex_fragment_module` + `kernel_units.rs` (`−140`) | `builtins`, `source.rs`, `frame_pass.rs`, `serve.rs`, `naga_ir`, `check` (`−50 net`) | Unblocks real 3D LUTs, fast binary table uploads, sibling imports, and `.loft` math hygiene at net-negative LOC |

**MUST NOT BE BUILT (Hard Ban):**
- **No porting** `optics.wgsl`, `grade_aov.wgsl`, `lut.wgsl`, `cinema_looks.wgsl`, `atrous_split.wgsl`, or `online_nrc.wgsl` into `.loft`.
- **No new `Ty` variants** (`VecBool`, `vec2i`/`vec3u`, `mat3x3f`, `f16`) or **`*=`, `bitcast`, `unpack2x16float`, `arrayLength`, `var<workgroup>`, `textureLoad`/`textureStore` on runtime targets, plain storage writes `Buf[i]=x`, `loop`/`break`/`continue`, or `@fragment` wiring** in `.loft`.
- **No naive `naga::parse_str` CLI** that ignores Loft's `#import` and auto-emitted struct preambles.
