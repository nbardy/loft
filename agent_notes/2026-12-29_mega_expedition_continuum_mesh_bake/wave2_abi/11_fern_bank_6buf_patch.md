# Helium-36 — `fern_bank` `7 → 6` Storage Buffer Patch Plan & Cross-Backend Audit

**Date:** 2026-12-29  
**Role:** Helium-36 — `fern_bank` 6-Buffer & Cross-Backend Compatibility Specialist  
**Mode:** Read-only on code (`0` scene or `crates/` edits, `0` GPU commands).  
**Verified Baseline:** `target/lab/loft check --offline --json --precision f32 scenes/fern_bank/main.loft` (`exit_code: 0`, `ok: true`, `34` modules, `38` passes, `max_storage_per_stage: 7` on `photograph`, `max_binding_mib: 127.92`, `max_workgroup_shmem_bytes: 0`, `vram_tables_mib: 296.62`).  
**Supersedes / Corrects:** Extends [22_review_fern_bank_geometry_6buf.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/22_review_fern_bank_geometry_6buf.md) — **catches 5 missed edits** (`spray.wgsl` L6/L49/L157, `swim.wgsl` L104, and `main.loft` L221 `integrate` missing `Controls` in `reads`) plus exact `Mesh` headroom (`88,064 B`, not `88,960 B`) and cross-backend WGSL/Vulkan pitfalls.

---

## 1. Summary

Folding the 16-byte `Sample` (`1 × vec4f`) table into `Controls[9]` (`capacity: 9 → 10`) eliminates the sole `--max-storage 6` failure in `scenes/fern_bank`:

| Pass | File:Line | Storage Buffers Before | Storage Buffers After | Change |
|---|---|---:|---:|---|
| `settings` | [main.loft:108](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L108) | `2` (`Controls, Sample`) | `1` (`Controls`) | `−1` |
| `open_sample` | [main.loft:212](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L212) | `1` (`Sample as Counter`) | `1` (`Controls as Counter`) | `0` |
| **`photograph`** | [main.loft:215](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L215) | **`7`** (`Controls, Mesh, Banks, Probes, Deposits, Daylight, Sample`) | **`6`** (`Controls, Mesh, Banks, Probes, Deposits, Daylight`) | **`−1` (PASS)** |
| `interface_pass` | [main.loft:218](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L218) | `3` (`Controls, Sample, ColumnLight`) | `2` (`Controls, ColumnLight`) | `−1` |
| `integrate` | [main.loft:221](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft#L221) | `1` (`Sample`) | `1` (`Controls`) | `0` |
| All other 33 passes | — | `0..6` (`return_light`, `bed`, `mirror` at `6`) | `0..6` | `0` |

- **Net VRAM delta:** `0 B` (`Controls` `+16 B`, `Sample` `−16 B`).
- **Rust changes:** `0 LOC`.
- **Visual / determinism delta:** Bit-exact identical (same `vec4f`, same sequential pass order, same `--repeat open_sample..remember=N` semantics because `open_sample` only writes `Counter[9]` and leaves `Controls[0..8]` intact).
- **Primary patch scope:** `6` files, `18` single-line edits.

*(Note: `Sample` is also absent from `render_motion.py`, `render_sound.py`, and `verify/` — verified via `rg -n "Sample|Counter" scenes/fern_bank`.)*

---

## 2. Exact Line-by-Line Patch (`Sample` → `Controls[9]`)

### 2.1 [scenes/fern_bank/main.loft](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/main.loft) (7 edits)

```diff
--- a/scenes/fern_bank/main.loft
+++ b/scenes/fern_bank/main.loft
@@ -94,20 +94,19 @@ target Exposure: rgba16f view
 
 schedule Main {
-  table(Controls,row: Quartet,capacity: 9)
+  table(Controls,row: Quartet,capacity: 10)
   table(Sites,row: Pair,capacity: 153728)
   table(Mesh,row: Vertex,capacity: 5588736)
   table(Banks,row: Packed,capacity: 6992640)
   table(Footprints,row: Count,capacity: 614400)
   table(LightCells,row: Quartet,capacity: 351000)
   table(Bounce,row: Angular,capacity: 38400)
   table(Probes,row: Angular,capacity: 38400)
-  table(Sample,row: Quartet,capacity: 1)
   table(Daylight,row: Quartet,capacity: 6)
   table(ColumnLight,row: Quartet,capacity: 2560000)
-  pass settings reads [FrameUniform] writes [Controls,Sample] {
+  pass settings reads [FrameUniform] writes [Controls] {
     dispatch("settings.wgsl","set_controls",1,specimen: specimen,habitat: habitat,
@@ -209,16 +208,16 @@ schedule Main {
   # CLI --repeat open_sample..remember=5 samples just the eye rays again.
-  pass open_sample reads [FrameUniform] writes [Sample as Counter] {
+  pass open_sample reads [FrameUniform] writes [Controls as Counter] {
     dispatch(creek::open_sample,1)
   }
-  pass photograph reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,Sample,SunDepth,LeafTint,SecondZ,WaterZ] writes [Plate,Surface,NearZ] {
+  pass photograph reads [FrameUniform,Controls,Mesh,Banks,Probes,Sites as Deposits,Daylight,WallZ,BarZ,PassageZ,ReflectedZ,CrownZ,GladeZ,SunDepth,LeafTint,SecondZ,WaterZ] writes [Plate,Surface,NearZ] {
     draw(face::eye_vertex,face::shade,vertices: 12581376,cull: none)
   }
-  pass interface_pass reads [FrameUniform,Controls,Sample,ColumnLight,Plate,Surface,NearZ,Reflection,RearZ,SunDepth,Underwater,LeafTint,SecondZ] writes [Image] {
+  pass interface_pass reads [FrameUniform,Controls,ColumnLight,Plate,Surface,NearZ,Reflection,RearZ,SunDepth,Underwater,LeafTint,SecondZ] writes [Image] {
     draw(creek::screen,creek::interface_pixel,vertices: 3,cull: none)
   }
-  pass integrate reads [FrameUniform,Sample,Image,Previous] writes [Exposure] {
+  pass integrate reads [FrameUniform,Controls,Image,Previous] writes [Exposure] {
     draw(creek::screen,creek::sum_light,vertices: 3,cull: none)
   }
```

> **Why `integrate` MUST add `Controls`:** `water.wgsl` imports `site.wgsl`, which already declares `@group(1) @binding(0) var<storage,read> Controls:array<vec4f>;`. Without `Controls` in `integrate`'s `reads [...]`, reading `Controls[9].z` in `sum_light` fails bind-group validation.  
> **Why `open_sample` does NOT alias:** `open_sample` only references `Counter` (`@group(2) @binding(0)`), never `Controls` (`@group(1) @binding(0)`), so Naga/Loft prunes `@group(1) @binding(0)` for that entry point — identical to `settings.wgsl`.  
> **Sparse `@group(1)` slot check:** Removing `@group(1) @binding(5)` leaves `{0, 1, 2, 4, 6, 7}` in `photograph`; `@binding(3)` (`LightCells` / `ColumnLight`) is already sparse in `photograph`.

---

### 2.2 [scenes/fern_bank/settings.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/settings.wgsl) (2 edits)

```diff
--- a/scenes/fern_bank/settings.wgsl
+++ b/scenes/fern_bank/settings.wgsl
@@ -1,5 +1,4 @@
 @group(2) @binding(0) var<storage,read_write> Controls:array<vec4f>;
-@group(2) @binding(1) var<storage,read_write> Sample:array<vec4f>;
 @compute @workgroup_size(1) fn set_controls(){
@@ -24,5 +23,5 @@
     Controls[6]=vec4f(f32(shape),f32(light),{{FOOTPRINT}}(),{{APERTURE_LIGHT}}());
     Controls[7]=detail;
     Controls[8]=river;
-    Sample[0]=vec4f(0.);
+    Controls[9]=vec4f(0.);
 }
```

---

### 2.3 [scenes/fern_bank/view.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/view.wgsl) (4 edits)

```diff
--- a/scenes/fern_bank/view.wgsl
+++ b/scenes/fern_bank/view.wgsl
@@ -1,4 +1,3 @@
-@group(1) @binding(5) var<storage,read> Sample:array<vec4f>;
 @group(3) @binding(0) var SunDepth:texture_depth_2d;
@@ -19,7 +18,7 @@ fn basis()->mat3x3f {
 fn pupil()->vec2f {
-    let i=Sample[0].z-1.;
+    let i=Controls[9].z-1.;
     if i<.5 || Controls[7].y<=0. {return vec2f(0);}
@@ -33,7 +32,7 @@ fn focus_m()->f32 {return Controls[2].x*Controls[2].w/36.;}
 fn local_ray(pixel:vec2f)->vec3f {
-    let q=(pixel+Sample[0].xy)/vec2f(frame.size.xy);
+    let q=(pixel+Controls[9].xy)/vec2f(frame.size.xy);
     let slope=(q*vec2f(2,-2)+vec2f(-1,1))*extent()-pupil()/focus_m();
@@ -44,7 +43,7 @@ fn camera_clip(p:vec3f,shift:vec2f)->vec4f {
 fn sample_clip(p:vec3f)->vec4f {
-    let clip=camera_clip(p,Sample[0].xy);
+    let clip=camera_clip(p,Controls[9].xy);
     let delta=pupil()*(1.-clip.w/focus_m());
```

---

### 2.4 [scenes/fern_bank/water.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl) (3 edits)

```diff
--- a/scenes/fern_bank/water.wgsl
+++ b/scenes/fern_bank/water.wgsl
@@ -36,7 +36,7 @@ fn plate_at(ij:vec2i)->vec4f {
 @compute @workgroup_size(1) fn open_sample(){
-    let i=u32(Counter[0].z);
+    let i=u32(Counter[9].z);
     var shift=vec2f(0);
@@ -51,7 +51,7 @@ fn open_sample(){
         shutter=select(u,-u,((i-1u)&2u)!=0u)*.0025;
     }
-    Counter[0]=vec4f(shift,f32(i+1u),shutter);
+    Counter[9]=vec4f(shift,f32(i+1u),shutter);
 }
@@ -299,7 +299,7 @@ fn interface_pixel(@builtin(position) pos:vec4f)->@location(0) vec4f {
 @fragment fn sum_light(@builtin(position) p:vec4f)->@location(0) vec4f {
     let c=textureLoad(Image,vec2i(p.xy),0);
     let old=textureLoad(Previous,vec2i(p.xy),0);
-    return mix(old,c,1./max(1.,Sample[0].z));
+    return mix(old,c,1./max(1.,Controls[9].z));
 }
```

---

### 2.5 [scenes/fern_bank/spray.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl) (3 edits — **missed by Helium-22**)

```diff
--- a/scenes/fern_bank/spray.wgsl
+++ b/scenes/fern_bank/spray.wgsl
@@ -3,7 +3,7 @@
 // Wind, bed lighting and the longer waves stay at the centre time.
-fn spray_time()->f32 {return clock_s()+Sample[0].w;}
+fn spray_time()->f32 {return clock_s()+Controls[9].w;}
 fn spillway()->Plunge {return Plunge(LIP,FALL_WIDTH,THROW_M,level());}
@@ -46,7 +46,7 @@ fn stream_in_air(background_rgb:vec3f,e:vec3f,d:vec3f,limit:f32,step_m:f32,pixel
     for(var i=0u;i<count;i++){
-        let p=e+d*(enter+(f32(i)+.5+.81*Sample[0].y)*dt);
+        let p=e+d*(enter+(f32(i)+.5+.81*Controls[9].y)*dt);
         let density=plunge_density(a,p,spray_time(),pixel);
@@ -154,7 +154,7 @@ fn moist_air(rgb:vec3f,e:vec3f,d:vec3f,t:f32)->vec3f {
-    let start=.5+.926*Sample[0].x;
+    let start=.5+.926*Controls[9].x;
     for(var j=0u;j<count;j++){
```

---

### 2.6 [scenes/fern_bank/swim.wgsl](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/swim.wgsl) (1 edit — **missed by Helium-22**)

```diff
--- a/scenes/fern_bank/swim.wgsl
+++ b/scenes/fern_bank/swim.wgsl
@@ -101,7 +101,7 @@ fn column_image(rgb:vec3f,e:vec3f,d:vec3f,t:f32,h:f32)->vec3f {
     let grains=Controls[8].w;
-    let start=.5+.91*Sample[0].x;
+    let start=.5+.91*Controls[9].x;
     let steps=u32(clamp(ceil(length_m/.043),1.,114.));
```

---

## 3. Verification Commands After Applying the Patch

```bash
# 1. Confirm zero stale Sample references anywhere in fern_bank
rg -n '\bSample\b' scenes/fern_bank

# 2. Offline check (expect max_storage_per_stage: 6, ok: true, diagnostics: [])
target/lab/loft check --offline --json --precision f32 scenes/fern_bank/main.loft

# 3. Verify pixel-exact parity against baseline (optional GPU check via gpu_lock)
# tools/gpu_lock.sh target/lab/loft ...
```

---

## 4. Vulkan / WebGPU / f32 Strictness Audit

### 4.1 Real Bugs / Backend Divergences Found (Ranked by Severity)

| # | Severity | Location | Issue | Cross-Backend Fix |
|---:|---|---|---|---|
| **1** | **HIGH** | [swim.wgsl:39](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/swim.wgsl#L39) | **Unclamped `textureLoad`:** `circle_sample(above, vec2i(xy))` does not clamp `vec2i(xy)` to `[0, dims-1]`. On Vulkan without `robustImageAccess` (or on NaN/grazing edge), out-of-bounds `imageFetch` is UB; Metal silently returns 0. | `clamp(vec2i(xy), vec2i(0), vec2i(extent_px)-1)` |
| **2** | **HIGH** | [swim.wgsl:68-75](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/swim.wgsl#L68-L75) | **Unclamped bilinear `textureLoad`:** `texel = xy - .5`, `cell = vec2i(floor(texel))`, and `circle_sample(above, cell+n)` can hit `-1` or `extent_px` when `xy < .5` or `xy > extent_px - .5`. | `clamp(cell+n, vec2i(0), vec2i(extent_px)-1)` |
| **3** | **MED** | [packed.wgsl:12](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/packed.wgsl#L12) | **Unclamped float→`u32` conversion:** `vec3u(round((v.pos.xyz+16.384)*32000.))` is UB/implementation-defined in WGSL/SPIR-V if any coordinate drifts `< -16.384` (negative float to `u32` clamps on Metal, may wrap/trap on Vulkan/DX12), and wraps silently modulo `2^20` if `> +16.38396875 m`. | `vec3u(clamp(round((v.pos.xyz+16.384)*32000.), vec3f(0.), vec3f(1048575.)))` |
| **4** | **MED** | [grow.wgsl:325](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L325), [L476](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L476), [L512](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl#L512); [water.wgsl:72,77,229](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl#L229); [spray.wgsl:14](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl#L14); [view.wgsl:185](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/view.wgsl#L185); [site.wgsl:97](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/site.wgsl#L97) | **`pow(0.0, y)` on Vulkan/SPIR-V:** WGSL leaves `pow(x, y)` indeterminate when `x == 0 && y <= 0`, and several Vulkan/AMD/NVIDIA drivers lower `pow(x, y)` to `exp2(y * log2(x))`, risking `NaN` when `x == 0.0` (e.g. `t == 0`/`1`, `rand() == 0`, `dot == 0`, especially `pow(saturate(...), 915.)` in `water.wgsl:229`). | Clamp base `max(1e-7, x)` or use repeated squaring for integer exponents (`4.`, `6.`, `12.`, `2.`). |
| **5** | **LOW** | [openings.wgsl:99-100](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/openings.wgsl#L99-L100) | Assumes all 6 aperture depth textures (`WallZ..GladeZ`) match `textureDimensions(WallZ)`. Safe today (all `1024×1024`), fragile if tuned individually later. | Query per-target dims or comment invariant next to targets in `main.loft`. |

### 4.2 Verified Clean / Within Portable WebGPU Limits

| Limit / Feature | WebGPU Baseline | `fern_bank` After Patch | Status |
|---|---:|---:|---|
| `maxStorageBuffersPerShaderStage` | `8` (audit: `6`; `naga_fuse`: `6`) | **`6`** (`photograph`, `return_light`, `bed`, `mirror`) | **PASS** (2 spare vs WebGPU) |
| `maxSampledTexturesPerShaderStage` | `16` (`naga_fuse`: `8`) | `10` (`photograph`), `9` (`interface_pass`) | **PASS** (6 spare vs WebGPU; note `> 8` prevents `naga_fuse` fusing those two passes) |
| `maxStorageBufferBindingSize` | `128 MiB` (`134,217,728 B`) | `Mesh = 134,129,664 B` (`127.92 MiB`) | **PASS** (**`88,064 B` / `86 KiB` headroom** — note Helium-22 misreported `88,960 B`) |
| `maxComputeWorkgroupStorageSize` | `16 KiB` | **`0 B`** (zero `var<workgroup>` vars anywhere in `scenes/fern_bank/`) | **PASS** |
| `maxComputeInvocationsPerWorkgroup` | `256` | max `128` (`openings.wgsl:58` uses `@workgroup_size(6)` — legal, just non-warp-multiple) | **PASS** |
| `textureLoad` bounds in other files | In-bounds `[0, dims-1]` | `pool.wgsl:7` (`dims-1.001`), `openings.wgsl:100` (clamped), `view.wgsl:147,161` (clamped), `water.wgsl:62` (`uv_pixel` clamped), `shaft.wgsl:19` (`clamp(..., dim-2)`), `surface.wgsl:39` / `water.wgsl:26,35,276,277,300,301,305` / `film.wgsl:7` (all `@builtin(position)` matching target size), `shaft.wgsl:10` & `view.wgsl:106,121` (guarded `uv in (0, 1)`, safe in f32 truncation for dims ≤ 2²³) | **PASS** |
| `f16` / `enable` extensions | None required | `0` occurrences of `f16` or `enable` across `scenes/fern_bank/*.wgsl` | **PASS** |
| Henyey-Greenstein `pow(..., -1.5)` | Base strictly `> 0` | `swim.wgsl:95`, `water.wgsl:243`, `spray.wgsl:154`: base `≥ (1-g)² > 0` for `g ∈ {0.46, 0.53, 0.628}` | **PASS** |

---

## 5. Optional Follow-Up (Not Required for `7 → 6`)

If Wave 2 later wants a **spare** binding slot under `--max-storage 6` (e.g., to attach `Continuum` or `MeshTriRow`), folding `Daylight` (`6 × vec4f`, `96 B`) into `Controls[10..15]` drops:
- `photograph`: `6 → 5`
- `bed`, `mirror`: `6 → 5`
- `Controls` size: `16 × vec4f = 256 B` (aligned cleanly to WebGPU's 256 B uniform/storage offset alignment).
*(Requires `windows` to write `Controls` without aliasing, so keep it separate from this minimal `Sample → Controls[9]` patch.)*
