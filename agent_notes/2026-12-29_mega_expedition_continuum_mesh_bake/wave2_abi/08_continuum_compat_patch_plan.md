# Wave 2 Compat-Safe Patch Plan: Continuum `stdlib` (`0 LOC` in `crates/`)

**Auditor:** Helium-35 — Continuum `stdlib` Backward-Compat Patch Auditor  
**Mode:** Read-only audit on all source files.  
**Scope:** [`continuum.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl), [`continuum_bark.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.wgsl), [`bark_observation.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/bark_observation.wgsl), [`continuum_granite.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_granite.wgsl), [`bark_wood_study.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl), and all callers across `scenes/`, `stdlib/`, `tests/`, and `tools/`.

---

## Executive Summary & Compatibility Guarantees

| # | Target File | Line(s) | Change | Existing Callers Broken? |
|---|---|---|---|---|
| **1a** | `stdlib/materials/continuum_bark.wgsl` | 7–12 | Guard `continuum_bark_cylinder` against pole NaN (`p.x == 0 && p.z == 0`) with eager-evaluation-safe `inverseSqrt(max(r2, 1e-12))` + `select`. | **None.** Identical signature; <1 ULP match away from pole. |
| **1b** | `stdlib/materials/continuum_bark.wgsl` | 167–170, 234–245, 282–285 | Add `BarkPalette` + `bark_cut_surface_palette(...)` with cinnamon default `bast_tint = vec3f(0.58, 0.31, 0.17)` (fixes pink/mauve `B > G` `(0.48, 0.34, 0.35)` bug and warms `split` shadow from `(.022,.009,.009)` to `(.022,.009,.005)`). Keep `bark_cut_surface` & `continuum_bark_surface` signatures verbatim. | **API: None.** Intended visual shift on `cedar` (`finish < 0.5`) in `continuum_granite_bark_sheet/bark.loft`, `continuum_cedar_tree/main.loft`, `monolith_golem/bark.loft`. |
| **2** | `stdlib/materials/bark_observation.wgsl` | 4–33 | **TRAP AVOIDED:** `finish == 2u -> 3u` is an **intentional legacy remap** required by `scenes/continuum_granite_bark_sheet/bark.loft` (`param variant in 0..2`) and `capture.py:27` (`("Old-Growth Cedar Bark", "Knotted Burl Heartwood", "Weathered Split Timber")`). Add `study_bark_texel_raw(uv_m, fp_m, wood_id)` exposing all 4 `wood_face` rows (`0..3`, unlocking `burnished_ash_staff_face` at `2u`); keep `study_bark_texel`'s legacy remap intact (plus optional `finish == 4u -> 2u` escape hatch) — document Option B only if migrating `bark.loft`/`capture.py`. | **None (Option A).** Option B breaks `capture_bark_aaa.py` and `v12_wrapped_granite_bark` `variant=2`. |
| **3** | `stdlib/materials/continuum.wgsl` | 20–25, 82–100, 117–139, 278–301 | Add `override CONTINUUM_DIM0: u32 = 256u;` **AND** explicit `*_for(dim0, ...)` helpers (`continuum_bank_rows`, `continuum_max_mip`, `continuum_level_dim_for`, `continuum_level_offset_for`, `continuum_sample_mip_for`, `continuum_sample_trilinear_for`, `continuum_sample_meso_tri_for`, `continuum_tri_sample_meso_for`). Forward all existing functions to `*_for(CONTINUUM_DIM0, ...)`. | **None.** Default `256u` produces bit-exact `87381u`, `65536u`, `8.0`, `256.0` for all legacy `{{CORE}}` callers, `continuum_moment_verify`, `fibre_study`, `fired_hearth`, and `orbital_burn`. |

> **Why BOTH `override CONTINUUM_DIM0` AND explicit `*_for(dim0, ...)` helpers?**  
> - Pure `use wgsl` scenes that only use one bank size can override `override { CONTINUUM_DIM0: 512 }` or `1024` (supported natively by [`crates/loft-passes/src/naga_link.rs:79-99`](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/naga_link.rs#L79-L99)).  
> - Mixed-resolution scenes (e.g., `256²` `ContinuumBank` for Granite + `512²`/`1024²` `BarkBank` for Redwood/Cedar in the same shader) **cannot** share a single module-level `override`, so `*_for(dim0, ...)` lets both coexist cleanly in one shader with zero duplicate packing/PSD/RNM code.  
> - **Do NOT** use `CONTINUUM_DIM0` in any `const` initializer (WGSL forbids `const` derived from `override`, as noted in `stdlib/lighting/froxel_resolve.wgsl:18`). All helpers compute derived values inside `fn` bodies.

---

## 1. Patch 1 — `stdlib/materials/continuum_bark.wgsl`

### 1.1 Exact Issues Found
1. **Pole NaN (`continuum_bark.wgsl:7-12`):**
   ```wgsl
   fn continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart {
       let n = normalize(vec3f(p.x,0,p.z));
   ```
   When `p.x == 0.0 && p.z == 0.0` (snag cap pole, tapered tip, or rounded crown vertex), `normalize(vec3f(0.0))` yields **NaN**. Using naive `select(..., normalize(...), cond)` is still risky under Metal eager evaluation — guard `r2` **before** `inverseSqrt`.
2. **Pink/Mauve `bast` Color Bug (`continuum_bark.wgsl:236`):**
   ```wgsl
   let bast = fiber*vec3f(.48,.34,.35)*mix(.70,1.13,weather);
   ```
   Blue (`0.35`) exceeds green (`0.34`), producing pinkish-mauve bark under cool sky illumination (`NS_SKY_COL = (0.68, 0.83, 1.02)`). Also line `240` `split = mix(vec3f(.022,.009,.009), ...)` has `B == G`.
   - Fix: default `bast_tint` to cinnamon `vec3f(0.58, 0.31, 0.17)` (`R > G > B`), warm `split_dark` to `vec3f(0.022, 0.009, 0.005)`, and expose `BarkPalette` + `bark_cut_surface_palette(...)` so callers (e.g., redwood vs. cedar vs. `monolith_golem`) can override colors without duplicating `bark_cut_surface`.
3. **Note (pre-existing, do NOT break):** `bark_furrows:103` passes `0.` for child `da` when `!cedar`; leave untouched in this compat patch to avoid perturbing non-cedar hashes.

### 1.2 Exact Line-by-Line Unified Diff (`stdlib/materials/continuum_bark.wgsl`)

```diff
--- a/stdlib/materials/continuum_bark.wgsl
+++ b/stdlib/materials/continuum_bark.wgsl
@@ -3,11 +3,22 @@
 struct BarkChart { uv: vec2f, circumference_m: f32, frame_ws: mat3x3f, u_per_m: f32 }
 struct BarkSurface { albedo: vec3f, normal: vec3f, roughness: f32, height_m: f32 }
 struct BarkCut { height: f32, slope: vec2f, opening: f32, shoulder: f32, damp: f32 }
+struct BarkPalette {
+    bast_tint: vec3f, rind_tint: vec3f, rind_bias: vec3f,
+    split_dark: vec3f, split_warm: vec3f, moss_cedar: vec3f, moss_other: vec3f,
+}
+
+fn continuum_bark_default_palette() -> BarkPalette {
+    return BarkPalette(
+        vec3f(.58, .31, .17), vec3f(.58, .63, .72), vec3f(.025, .024, .026),
+        vec3f(.022, .009, .005), vec3f(.058, .017, .014),
+        vec3f(.051, .069, .035), vec3f(.062, .079, .034));
+}
 
 fn continuum_bark_cylinder(p: vec3f, radius_m: f32) -> BarkChart {
-    let n = normalize(vec3f(p.x,0,p.z));
+    let r2 = p.x * p.x + p.z * p.z;
+    let inv_r = inverseSqrt(max(r2, 1e-12));
+    let n = vec3f(select(0., p.x * inv_r, r2 > 1e-12), 0., select(1., p.z * inv_r, r2 > 1e-12));
     let angle = 6.28318530718*fract(atan2(n.x,n.z)/6.28318530718);
     return BarkChart(vec2f(angle*radius_m,p.y),6.28318530718*radius_m,
         mat3x3f(vec3f(n.z,0,-n.x),vec3f(0,1,0),n),1.);
@@ -164,8 +175,9 @@ fn bark_field(uv: vec2f, period: f32, spacing: vec2f, seed: u32) -> vec3f {
         mix(b-a,d-c,w.y)*dw.x,mix(c-a,d-b,w.x)*dw.y);
 }
 
-fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint,
-                    state: ContinuumState, growth: vec3f, billet: bool, hand_lens: bool) -> BarkSurface {
+fn bark_cut_surface_palette(chart: BarkChart, fp: MaterialFootprint,
+                            state: ContinuumState, growth: vec3f, billet: bool,
+                            hand_lens: bool, palette: BarkPalette) -> BarkSurface {
     let seed = state.seed;
     let period = chart.circumference_m;
     var uv = chart.uv;
@@ -233,14 +245,14 @@ fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint,
         let fabric_gain = 1.-smoothstep(.002,.008,major);
         let shoulder = saturate(max(f.shoulder,wound.shoulder)*(1.-.72*opening));
         let fiber = vec3f(.25)+t.pigment_phase.rgb;
-        let bast = fiber*vec3f(.48,.34,.35)*mix(.70,1.13,weather);
-        let rind = fiber*vec3f(.58,.63,.72)+vec3f(.025,.024,.026);
+        let bast = fiber*palette.bast_tint*mix(.70,1.13,weather);
+        let rind = fiber*palette.rind_tint+palette.rind_bias;
         let exposed = smoothstep(.10,.64,shoulder*(.51+.76*weather+.21*flakes.x));
         let recess = smoothstep(.08,.77,opening);
-        let split = mix(vec3f(.022,.009,.009),vec3f(.058,.017,.014),weather);
+        let split = mix(palette.split_dark,palette.split_warm,weather);
         let pocket = bark_field(uv,period,vec2f(.057,.104),seed ^ 0x17ab8f1u).x;
         let moss = growth.y*smoothstep(.43,.78,pocket)*smoothstep(.16,.56,opening+.37*f.damp);
         let layers = mix(bast,rind,exposed)*(1.+.21*fabric_gain*(flakes.x-.5));
-        let color = mix(mix(layers,split,recess),vec3f(.051,.069,.035),moss);
+        let color = mix(mix(layers,split,recess),palette.moss_cedar,moss);
         let slope_j = .84*j;
         let m = continuum_reconstruct_moments(continuum_pullback(t,slope_j));
         let flake_depth = .0035*fabric_gain;
@@ -269,7 +281,7 @@ fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint,
     let moss = macro_weight*growth.y*opening*smoothstep(.38,.70,catchment);
     let c = (vec3f(.25)+t.pigment_phase.rgb)*(1.-macro_weight*(.48*opening+.12*wet));
     let bast_tint = mix(vec3f(.82,.68,.55),vec3f(1),smoothstep(.14,.70,retained));
-    let color = mix(c*mix(vec3f(1),bast_tint,bark),vec3f(.062,.079,.034),moss);
+    let color = mix(c*mix(vec3f(1),bast_tint,bark),palette.moss_other,moss);
     let slope = m.mu+macro_weight*transpose(metric)*(f.slope+wound.slope);
     let normal = chart.frame_ws*normalize(vec3f(-slope,1));
     return BarkSurface(saturate(color),normal,clamp(m.r_eff-.04*macro_weight*wet,.18,1.),
         t.slope_height_r4.z+macro_weight*(f.height+wound.height));
 }
 
+fn bark_cut_surface(chart: BarkChart, fp: MaterialFootprint,
+                    state: ContinuumState, growth: vec3f, billet: bool, hand_lens: bool) -> BarkSurface {
+    return bark_cut_surface_palette(chart,fp,state,growth,billet,hand_lens,continuum_bark_default_palette());
+}
+
 fn continuum_bark_surface(chart: BarkChart, fp: MaterialFootprint,
                           state: ContinuumState, growth: vec3f) -> BarkSurface {
     return bark_cut_surface(chart,fp,state,growth,false,false);
 }
```

### 1.3 Caller Impact Check (`continuum_bark.wgsl`)
- `scenes/continuum_granite_bark_sheet/bark_view.wgsl:6,25` (`continuum_bark_cylinder`), `:27` (`continuum_bark_surface`), `:69` (`bark_cut_surface`) — **no edit needed**. Pole vertices now safe; `cedar` (`variant=0`) bast shifts from pink-mauve to warm cinnamon.
- `scenes/monolith_golem/bark_part.wgsl:21,31` (`bark_cut_surface`) — **no edit needed**.
- `scenes/continuum_cedar_tree/main.loft` — **no edit needed** (note: pre-existing `scenes/continuum_cedar_tree/finish.wgsl:29` calls `study_chart` with 6 args instead of 7; untouched by this patch, flag for separate follow-up if that scene is rebuilt).

---

## 2. Patch 2 — `stdlib/materials/bark_observation.wgsl`

### 2.1 Critical Finding: Why `finish == 2u -> 3u` Is NOT a Simple Typo
Cross-checking all callers against [`bark_wood_study.wgsl:236-243`](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl#L236-L243):

| `wood_face` `id` | Function in `bark_wood_study.wgsl` | Legacy `bark.loft` `variant` (`capture.py:27`) |
|---|---|---|
| `0u` | `old_growth_cedar_bark_face` | `0` — `"Old-Growth Cedar Bark"` |
| `1u` | `knotted_burl_heartwood_face` | `1` — `"Knotted Burl Heartwood"` |
| `2u` | `burnished_ash_staff_face` | **UNREACHABLE** via `study_bark_texel`! |
| `3u` (`default`) | `weathered_split_timber_face` | `2` — `"Weathered Split Timber"` (via line 5 remap `finish==2u -> 3u`) |

**Evidence:**
- [`scenes/continuum_granite_bark_sheet/bark.loft:5`](file:///Users/nicholasbardy/git/loft/scenes/continuum_granite_bark_sheet/bark.loft#L5): `param variant: f = 0 in 0..2`
- [`scenes/continuum_granite_bark_sheet/capture.py:27`](file:///Users/nicholasbardy/git/loft/scenes/continuum_granite_bark_sheet/capture.py#L27): `"bark": ("Old-Growth Cedar Bark", "Knotted Burl Heartwood", "Weathered Split Timber")`
- [`scenes/continuum_granite_bark_sheet/capture_bark_aaa.py:43,144`](file:///Users/nicholasbardy/git/loft/scenes/continuum_granite_bark_sheet/capture_bark_aaa.py#L43): loops `for finish in range(3)`

**Verdict:** Naively deleting `select(finish, 3u, finish == 2u)` **silently corrupts** `variant=2` in `bark.loft`, `capture.py`, and `capture_bark_aaa.py` (rendering Burnished Ash Staff under the `"Weathered Split Timber"` label).

### 2.2 Exact Line-by-Line Unified Diff — Option A (RECOMMENDED, Zero Breakage)

Expose `study_bark_texel_raw(uv_m, fp_m, wood_id)` for all 4 `wood_face` rows (`0..3`), while preserving `study_bark_texel`'s exact legacy contract (`0->0, 1->1, 2->3, 3->3`, plus `4->2` escape hatch for callers passing through `ContinuumState.p1` without editing `continuum_bark.loft`):

```diff
--- a/stdlib/materials/bark_observation.wgsl
+++ b/stdlib/materials/bark_observation.wgsl
@@ -1,8 +1,7 @@
 // These are the same three wood_face calls used in the original lighting
 // study. Keep the colour, relief, orientation of the residual jet and its
 // filtered energy together. Neither a compute thread nor a bounce has dpdx.
-fn study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
-    let id = select(finish,3u,finish==2u); // The legacy third row is ash.
+fn study_bark_texel_raw(uv_m: vec2f, fp_m: f32, id: u32) -> StudyObservation {
     let mm = uv_m*1000.;
     let pitch = max(fp_m*1000.,.001);
     let step = max(.065,.18*pitch);
@@ -26,6 +25,13 @@ fn study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
         pow(f.rough,4.)+jet.w,vec2f(0));
 }
 
+// Legacy 3-variant bark sheet contract (scenes/continuum_granite_bark_sheet/bark.loft):
+// 0=cedar bark, 1=knotted burl, 2=weathered split timber (row 3 in wood_face).
+// Pass 4u here (or call study_bark_texel_raw(..., 2u)) for burnished ash staff.
+fn study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
+    let id = select(select(finish,3u,finish==2u),2u,finish==4u);
+    return study_bark_texel_raw(uv_m,fp_m,id);
+}
+
 fn study_native_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
     return study_bark_texel(q,fp,finish);
 }
```

### 2.3 Alternative — Option B (Breaking Migration; ONLY if Owner Approves)
Only if migrating the entire bark sheet ABI to 4 variants (`0=cedar, 1=burl, 2=ash, 3=weathered_split_timber`):
1. `bark_observation.wgsl:5` → `let id = finish;`
2. `scenes/continuum_granite_bark_sheet/bark.loft:5` → `param variant: f = 0 in 0..3`
3. `scenes/continuum_granite_bark_sheet/capture.py:27` → add `"Burnished Ash Staff"` at index 2.
4. `scenes/continuum_granite_bark_sheet/capture_bark_aaa.py:43,144` → `range(4)`.
5. Expect new pixel hashes for `variant=2` vs. archived `v12_wrapped_granite_bark`.

---

## 3. Patch 3 — `stdlib/materials/continuum.wgsl` (`256²` / `512²` / `1024²` Support)

### 3.1 Verified Closed-Form Math (Exact in `u32` Through `D = 16384u`)

| `dim0` | `bank_rows = (4u*d*d - 1u) / 3u` | 2-Bank Capacity | 2-Bank VRAM (`20 B/row`) | `max_mip = countTrailingZeros(d)` | Last Row (Bank 0) |
|---:|---:|---:|---:|---:|---:|
| **`256u`** *(default)* | `87,381u` | `174,762` | `3.33 MiB` | `8u` | `87,380u` |
| **`512u`** *(M4 Hero)* | `349,525u` | `699,050` | `13.33 MiB` *(or `6.67 MiB` for 1 bank)* | `9u` | `349,524u` |
| **`1024u`** *(Ultra/RTX)* | `1,398,101u` | `2,796,202` | `53.33 MiB` *(or `26.67 MiB` for 1 bank)* | `10u` | `1,398,100u` |

Check at `mip = 0`: `((d*d - d*d) * 4u) / 3u == 0u`.  
Check at `mip = max_mip` (`dim = 1u`): `((d*d - 1u) * 4u) / 3u == bank_rows(d) - 1u`.  
Check `u32` overflow at `d = 1024u`: `4u * 1024u * 1024u = 4,194,304u` (`<< 4,294,967,295u`).  
Check `d = 256u, mip = 8u`: `bank * 87381u + 87380u` (**bit-exact** match to current formula).

### 3.2 Every Hardcoded `256` / `87381` / `65536` / `8.0` Line in `continuum.wgsl`
1. Line **21**: `256u >> mip` → `continuum_level_dim_for(CONTINUUM_DIM0, mip)`
2. Lines **22–25**: `bank * 87381u + (65536u - dim * dim) * 4u / 3u` → `continuum_level_offset_for(CONTINUUM_DIM0, bank, mip)`
3. Line **83–84**: `continuum_sample_mip` → forwards to `continuum_sample_mip_for(CONTINUUM_DIM0, ...)`
4. Line **95**: `clamp(lod, 0.0, 8.0)` → `clamp(lod, 0.0, f32(continuum_max_mip(dim0)))` inside `continuum_sample_trilinear_for(dim0, ...)`
5. Line **133**: `continuum_sample_meso_tri` → forwards to `continuum_sample_meso_tri_for(CONTINUUM_DIM0, ...)`
6. Line **294**: `(chart * p_m).xy / (256.0 * pitch_m)` → `(chart * p_m).xy / (f32(dim0) * pitch_m)` inside `continuum_tri_sample_meso_for(dim0, ...)`

### 3.3 Exact Line-by-Line Unified Diff (`stdlib/materials/continuum.wgsl`)

```diff
--- a/stdlib/materials/continuum.wgsl
+++ b/stdlib/materials/continuum.wgsl
@@ -18,11 +18,22 @@ struct ContinuumMacroState {
     albedo_mean: vec3f, r_base: f32, facies_mix: f32, macro_normal_ws: vec3f, macro_height_m: f32,
 }
 
-fn continuum_level_dim(mip: u32) -> u32 { return 256u >> mip; }
-fn continuum_level_offset(bank: u32, mip: u32) -> u32 {
-    let dim = continuum_level_dim(mip);
-    return bank * 87381u + (65536u - dim * dim) * 4u / 3u;
+// Must be a power of two (256u default keeps all legacy callers bit-exact).
+// Never reference inside `const` initializers (WGSL forbids const from override).
+override CONTINUUM_DIM0: u32 = 256u;
+
+fn continuum_bank_rows(dim0: u32) -> u32 { return (4u * dim0 * dim0 - 1u) / 3u; }
+fn continuum_max_mip(dim0: u32) -> u32 { return countTrailingZeros(dim0); }
+fn continuum_level_dim_for(dim0: u32, mip: u32) -> u32 { return dim0 >> mip; }
+fn continuum_level_offset_for(dim0: u32, bank: u32, mip: u32) -> u32 {
+    let dim = continuum_level_dim_for(dim0, mip);
+    return bank * continuum_bank_rows(dim0) + ((dim0 * dim0 - dim * dim) * 4u) / 3u;
 }
+fn continuum_level_dim(mip: u32) -> u32 { return continuum_level_dim_for(CONTINUUM_DIM0, mip); }
+fn continuum_level_offset(bank: u32, mip: u32) -> u32 {
+    return continuum_level_offset_for(CONTINUUM_DIM0, bank, mip);
+}
+
 // Loft's portable validation tier omits SHADER_FLOAT16_IN_FLOAT32. These
 // produce the binary16 layout of pack2x16float, including signed subnormals
 // and round-to-nearest-even. The TAA history codec discards signed slopes.
@@ -79,9 +90,9 @@ fn continuum_wrap_load(start: u32, dim: u32, xy: vec2i, gain: f32) -> ContinuumT
     let p = vec2u(xy) & vec2u(dim - 1u);
     return continuum_unpack_texel(continuum_load(start + p.y * dim + p.x), gain);
 }
-fn continuum_sample_mip(bank: u32, uv: vec2f, mip: u32, gain: f32) -> ContinuumTexel {
-    let dim = continuum_level_dim(mip);
-    let start = continuum_level_offset(bank, mip);
+fn continuum_sample_mip_for(dim0: u32, bank: u32, uv: vec2f, mip: u32, gain: f32) -> ContinuumTexel {
+    let dim = continuum_level_dim_for(dim0, mip);
+    let start = continuum_level_offset_for(dim0, bank, mip);
     let xy = fract(uv) * f32(dim) - 0.5;
     let p = vec2i(floor(xy));
     let f = fract(xy);
@@ -91,11 +102,17 @@ fn continuum_sample_mip(bank: u32, uv: vec2f, mip: u32, gain: f32) -> ContinuumT
         continuum_mix(continuum_wrap_load(start, dim, p + vec2i(0,1), gain),
                       continuum_wrap_load(start, dim, p + vec2i(1,1), gain), f.x), f.y);
 }
-fn continuum_sample_trilinear(bank: u32, uv: vec2f, lod: f32, gain: f32) -> ContinuumTexel {
-    let level = clamp(lod, 0.0, 8.0);
-    let a = continuum_sample_mip(bank, uv, u32(level), gain);
+fn continuum_sample_mip(bank: u32, uv: vec2f, mip: u32, gain: f32) -> ContinuumTexel {
+    return continuum_sample_mip_for(CONTINUUM_DIM0, bank, uv, mip, gain);
+}
+fn continuum_sample_trilinear_for(dim0: u32, bank: u32, uv: vec2f, lod: f32, gain: f32) -> ContinuumTexel {
+    let level = clamp(lod, 0.0, f32(continuum_max_mip(dim0)));
+    let a = continuum_sample_mip_for(dim0, bank, uv, u32(level), gain);
     if fract(level) == 0.0 { return a; }
-    return continuum_mix(a, continuum_sample_mip(bank, uv, u32(level) + 1u, gain), fract(level));
+    return continuum_mix(a, continuum_sample_mip_for(dim0, bank, uv, u32(level) + 1u, gain), fract(level));
+}
+fn continuum_sample_trilinear(bank: u32, uv: vec2f, lod: f32, gain: f32) -> ContinuumTexel {
+    return continuum_sample_trilinear_for(CONTINUUM_DIM0, bank, uv, lod, gain);
 }
 
 // Both untiling and chart projection change the coordinates of a slope covector.
@@ -111,8 +128,8 @@ fn continuum_hash(value: u32) -> u32 {
     h = (h ^ (h >> 15u)) * 0x846ca68bu;
     return h ^ (h >> 16u);
 }
-fn continuum_sample_meso_tri(bank: u32, uv: vec2f, lod: f32, gain: f32, seed: u32,
-                             plate_id: u32, allow_rotate: bool) -> ContinuumTexel {
+fn continuum_sample_meso_tri_for(dim0: u32, bank: u32, uv: vec2f, lod: f32, gain: f32, seed: u32,
+                                 plate_id: u32, allow_rotate: bool) -> ContinuumTexel {
     // Inverse of the unit equilateral lattice basis [(1,0), (1/2,sqrt(3)/2)].
     let lattice = vec2f(uv.x - uv.y * 0.57735026919, uv.y * 1.15470053838);
     let f = fract(lattice);
@@ -127,13 +144,17 @@ fn continuum_sample_meso_tri(bank: u32, uv: vec2f, lod: f32, gain: f32, seed: u3
         let shift = vec2f(vec2u(h & 65535u, h >> 16u)) / 65536.0;
         let x = turns[select(0u, continuum_hash(h) & 3u, allow_rotate)];
         let rot = mat2x2f(x, vec2f(-x.y, x.x));
-        let t = continuum_pullback(continuum_sample_trilinear(bank, rot * uv + shift, lod, gain), rot);
+        let t = continuum_pullback(continuum_sample_trilinear_for(dim0, bank, rot * uv + shift, lod, gain), rot);
         sum.pigment_phase += weights[i] * t.pigment_phase;
         sum.slope_height_r4 += weights[i] * t.slope_height_r4;
         sum.second_mask += weights[i] * t.second_mask;
     }
     return sum;
 }
+fn continuum_sample_meso_tri(bank: u32, uv: vec2f, lod: f32, gain: f32, seed: u32,
+                             plate_id: u32, allow_rotate: bool) -> ContinuumTexel {
+    return continuum_sample_meso_tri_for(CONTINUUM_DIM0, bank, uv, lod, gain, seed, plate_id, allow_rotate);
+}
 
 // Packed symmetric covariance (uu, uv, vv), including signed cross terms.
 fn continuum_project_psd(raw: vec3f) -> vec3f {
@@ -275,8 +296,8 @@ fn continuum_box_basis(axis: u32, ng: vec3f) -> mat3x3f {
 // pitch_m is level-zero metres/texel. Input and returned slopes are rise/run,
 // hence the metric Jacobian contains direction cosines only. Reconstruct in
 // continuum_surface_frame(ng). Smoothly fade pruned charts into the reference mix.
-fn continuum_tri_sample_meso(bank: u32, p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
-    pitch_m: f32, gain: f32, seed: u32, plate_id: u32, allow_rotate: bool, prune: bool) -> ContinuumTexel {
+fn continuum_tri_sample_meso_for(dim0: u32, bank: u32, p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
+    pitch_m: f32, gain: f32, seed: u32, plate_id: u32, allow_rotate: bool, prune: bool) -> ContinuumTexel {
     let frame_ts = continuum_surface_frame(ng);
     var weights = continuum_tri_weights(ng, 4.0);
     if prune {
@@ -291,15 +312,19 @@ fn continuum_tri_sample_meso(bank: u32, p_m: vec3f, ng: vec3f, fp: MaterialFootp
         let dx = (chart * fp.dx_m).xy / pitch_m;
         let dy = (chart * fp.dy_m).xy / pitch_m;
         let lod = log2(max(1.0, continuum_major_axis(dot(dx,dx), dot(dx,dy), dot(dy,dy))));
-        let uv = (chart * p_m).xy / (256.0 * pitch_m);
+        let uv = (chart * p_m).xy / (f32(dim0) * pitch_m);
         let j = mat2x2f((chart * frame_ts[0]).xy, (chart * frame_ts[1]).xy);
-        let t = continuum_pullback(continuum_sample_meso_tri(bank, uv, lod, gain, seed, plate_id, allow_rotate), j);
+        let t = continuum_pullback(continuum_sample_meso_tri_for(dim0, bank, uv, lod, gain, seed, plate_id, allow_rotate), j);
         sum.pigment_phase += weights[i] * t.pigment_phase;
         sum.slope_height_r4 += weights[i] * t.slope_height_r4;
         sum.second_mask += weights[i] * t.second_mask;
     }
     return sum;
 }
+fn continuum_tri_sample_meso(bank: u32, p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
+    pitch_m: f32, gain: f32, seed: u32, plate_id: u32, allow_rotate: bool, prune: bool) -> ContinuumTexel {
+    return continuum_tri_sample_meso_for(CONTINUUM_DIM0, bank, p_m, ng, fp, pitch_m, gain, seed, plate_id, allow_rotate, prune);
+}
```

---

## 4. Complete Caller & Companion-File Safety Audit (`256²` / `8u` / `87381u` Traps)

Keep `CONTINUUM_DIM0 = 256u` as default! **Do NOT** override `CONTINUUM_DIM0` for any module below unless its hardcoded literals are updated in lockstep:

| File | Hardcoded Line(s) | Literal(s) | Action Required for `512²`/`1024²` Opt-In |
|---|---|---|---|
| `stdlib/materials/continuum_reduce.wgsl` | 22, 28, 36 | None (uses `continuum_level_dim` & `continuum_level_offset`) | **Already scalable!** Only `continuum.loft`'s schedule needs extra mip dispatches (`mip 9`, `mip 10`) and larger table capacity. |
| `stdlib/materials/continuum.loft` | 29, 41–74 | `capacity: 174762`, 8 `reduce_mip` dispatches | Leave untouched for v1 compat; add additive `continuum_bank_tables_512`/`1024` or dedicated `continuum_bark_bank_bake.wgsl` (per `01_continuum_bark_implementation_spec.md`). |
| `stdlib/materials/continuum_study_deposit.wgsl` | 24, 28, 35 | `& 255u`, `>> 8u`, `/ 256.`, `256.*pitch` | Replace with `CONTINUUM_DIM0`, `dim - 1u`, `countTrailingZeros(dim)` **only** if upgrading study deposit beyond `256²`. |
| `stdlib/textures/study_observation.wgsl` | 19, 50, 82 | `256.*pitch`, mip `8u` | Replace with `f32(CONTINUUM_DIM0)*pitch` and `continuum_max_mip(CONTINUUM_DIM0)`. |
| `stdlib/materials/continuum_granite.wgsl` | 232, 234, 271, 295 | `8u`, `256.*pitch` | Replace with `continuum_max_mip(CONTINUUM_DIM0)` and `f32(CONTINUUM_DIM0)*pitch`. **DO NOT** blindly change line `297` (`mip 5u` is a physical scale `32 × pitch`, not terminal mip!). |
| `stdlib/materials/continuum_obsidian.wgsl` / `_core.wgsl` | 614–615 / 611–612 | mip `8u` | Must stay `256²` unless updated to `continuum_max_mip(CONTINUUM_DIM0)`. |
| `stdlib/materials/continuum_fibre.wgsl` | 97 | mip `8u` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_fabrics.wgsl` | 242–243, 256–257 | mip `8u` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_driftwood.wgsl` | 439–440 | mip `8u` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_chitin.wgsl` | 199, 351–352 | `256.0 * pitch_m`, mip `8u` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_terracotta.wgsl` | 341 | `clamp(..., 0.0, 8.0)` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_damascus.wgsl` | 259 | `256.0 * pitch_m` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_bronze.wgsl` | 177 | `256.0 * pitch_m` | Must stay `256²` unless updated. |
| `stdlib/materials/continuum_travertine.wgsl` / `_deposit.wgsl` | 287 / 20 | `256.0 * pitch_m`, `65536u`, `& 255u`, `>> 8u` | Must stay `256²` unless updated. |
| `scenes/fibre_study/study.wgsl` | 11 | `continuum_level_offset(2u, 0u)` | Relies on `CONTINUUM_DIM0 == 256u` to split `ContinuumBank` and `FibreBank` — **safe** with default `256u`. |
| `scenes/fired_hearth/lib/rider_materials.wgsl` | 13 | `continuum_level_offset(2u, 0u)` | Same multiplexing trick — **safe** with default `256u`. |
| `scenes/continuum_moment_verify/{main.loft,verify.wgsl,run_verify.py}` | `174762`, `87380u`, `8u` | Hardcoded assertions | **Safe** with default `256u`; must remain GREEN unchanged. |
| `scenes/sprint1_materials_ab/granite_zoom_ab.loft` | 16 | Includes `continuum.wgsl` | **Safe** unchanged. |
| `scenes/stormwall_100k/main.loft` / `world.wgsl` | 68 / 222, 230 | Calls `continuum_granite_surface` | **Safe** unchanged. |
| `scenes/orbital_burn/{inputs.loft,webgpu.js,hull.js,flight.wgsl}` | `174762`, `87381` | Rolled alloy bank | **Safe** with default `256u`. |
| `tools/loft-verify/serenity-stock.cjs` | 23, 25, 27 | `174762*20`, `87381` | **Safe** with default `256u`. |

---

## 5. Wave 2 Verification Gates (After Applying Patches 1–3)

1. **Moment ABI regression (must stay bit-exact):**
   `uv run --script scenes/continuum_moment_verify/run_verify.py` → `PASS` (`bank = 174762 × 20 B`, `wrap_error = 0`, `projection_dots > 0.99999`, `clean_mip_mask = 255`).
2. **Legacy template + `override` WGSL compile smoke:**
   - `loft check scenes/continuum_granite_bark_sheet/bark.loft`
   - `loft check scenes/sprint1_materials_ab/granite_zoom_ab.loft`
   - `loft check scenes/monolith_golem/bark.loft`
   - Verify **zero** `crates/` LOC edited (`git diff --stat crates/` empty).
3. **Bark pole-NaN & cinnamon color check:**
   - Confirm `continuum_bark_cylinder(vec3f(0.0, 1.0, 0.0), 0.105)` returns finite unit frame (`n == (0,0,1)`, zero NaN).
   - Confirm `bark_observation.wgsl` `study_bark_texel(..., 2u)` still maps to `weathered_split_timber_face` (`3u`), while `study_bark_texel_raw(..., 2u)` returns `burnished_ash_staff_face`.
   - Confirm `continuum_bark_default_palette().bast_tint` has `R > G > B` (`(0.58, 0.31, 0.17)`).
4. **Scaled-bank math check (`512²` / `1024²`):**
   - `continuum_bank_rows(256u) == 87381u`, `continuum_bank_rows(512u) == 349525u`, `continuum_bank_rows(1024u) == 1398101u`.
   - `continuum_max_mip(256u) == 8u`, `continuum_max_mip(512u) == 9u`, `continuum_max_mip(1024u) == 10u`.
   - Verify `continuum_level_offset_for(512u, 0u, 9u) == 349524u` and `continuum_level_offset_for(1024u, 0u, 10u) == 1398100u`.
