# Helium-H04 — Groom Engines Audit (`stdlib/groom/` + `R4-N06` Coils v4)

**Scope:** Read-only code & artifact audit of `stdlib/groom/{tile.loft,tile.wgsl,curve.wgsl}` and `out/campaign_5h_hacky_stunning/round_4/` (`R4_N06_male_hero_v4`, `shared/coils_v4_man`, `metal_live/round4_metal_summary.json`, `run_round4_metal.py`, `stdlib_hacky_pack/groom/clump_and_coil_shade.wgsl`), cross-referenced against Round 3 (`R3_N06_male_hero_v3`, `coils_v3_man`), `FINAL_5H_CLAUDE_OPUS_AUDIT.md`, and deep-study specs (`03_eyes_mouth_and_hair.md`, `06_ines_complete_technique_study.md`, `07_nobody_complete_technique_catalog.md`).

> **Note on ignored binaries:** `coils_v4.bin`, `volume_v4_96x88x64.bin`, and `coils_v3.bin` are absent from the checkout (gitignored/pruned); all geometry/volume stats below are verified from `coils_v4_meta.json`, `coils_v3_meta.json`, `gen_coils_v4.py`, `gen_coils_v3.py`, and `.loft`/`.wgsl` source.

---

## 1. Executive Comparison Matrix

| Dimension | `stdlib/groom/tile.wgsl` + `tile.loft` | `R4-N06` `coil_hair` (`coils_v4_man`) |
|---|---|---|
| **Pipeline type** | 6-pass compute tile rasterizer (`hair_tiles` schedule) | 1-pass render draw (`vertices: 849600, cull: none, blend: additive`) + Pass-4 resolve |
| **Max resolution** | **`1024×1024`** hardcoded (`128×128` tiles of `8×8 px`, `px_idx = gid.y * 1024u + gid.x`) | **`1024×1024`** hardcoded (`target Z/Plate/HairAccum/HairTau: 1024x1024`, `finish_fs` `uv01 * 1024.0`) |
| **Sorting / compositing** | **Exact front `K=8`** (depth+ID) + associative `u32` linear-gradient tail + selective **Pass-B 8-bin ordered depth histogram** | Order-independent **Beer–Lambert WBOIT** (`HairAccum`, `HairTau`, `depth_w = exp(clamp(10*(0.5-z), -2.2, 2.2))`) |
| **Segment capacity** | **`472,000` segs** (`ScreenSegs = 1,416,000 vec4f`, `bin_count/scatter` `7375 × 64 = 472,000` threads) | **`141,600` segs** (`17,700` coils × `8` segs = `849,600` draw verts; **`30.0%` of `tile.wgsl` cap**) |
| **Groom VRAM footprint** | **`81,572,932 B` (`77.79 MiB`)** across 7 tables | **`5,277,888 B` (`5.03 MiB`)** across `Coils` + `HairVol` *(excl. `2×1024² rgba16f = 16 MiB` WBOIT targets)* |
| **Workgroup shmem** | `tile_scan`: **`1,024 B`** · `tile_raster`: **`5,132 B`** (~5.01 KiB) · `tile_replay`: **`2,568 B`** (~2.51 KiB) · others: **`0 B`** | **`0 B`** (render pipeline, no compute) |
| **Cross-section AA** | Gaussian CDF (`SIGMA_PX = 0.56`, `PAD_EXTRA = 1.456 px`) + `longitudinal_gauss` endcaps; analytical subpixel peak for `r <= 0.45 px` | Linear tent (`zoom_t = 0`: `saturate(0.5 + r - abs(x))`) blending to `smoothstep` only in macro (`zoom_t -> 1`); **no min-width clamp** |
| **Depth bias / contact** | Hard `face_z + 0.00012` (`~0.092 mm` at `768 mm` span) | Hard `gap <= 0.0 discard` + `contact = 0.30 + 0.70 * smoothstep(0.0, 3.2, gap)` |
| **Hair shading** | Pre-shaded in upstream `project(depth_tex)` (RGB baked as `half2` endpoints `c0, c1`) | Vertex-shaded in `coil_vs` (KK + 3+2-tap `HairVol` + decoupled HDR cyan/amber rim + `vermilion_lip_guard_v4`) |
| **Measured M4 Metal time** | Not benchmarked on `R4-N06` *(see `round4_metal_summary.json`)* | **`0.749 ms`** Neon / **`0.737 ms`** Studio / **`0.394 ms`** Macro (`coil_hair` pass; `corr_p50/p95 = 3.576/3.906 ms`, `contended: true`) |
| **0.5°/frame flicker** | N/A (not wired to `R4-N06`) | **`5.991%`** Neon (`4.696%` faux 2× SSAA) · **`4.217%`** Studio *(R3 was `4.38%` / `3.81%`)* |
| **Pack reuse** | Tracked `stdlib/groom/` (`curve.wgsl` 85 L, `tile.wgsl` 616 L, `tile.loft` 36 L) | **Standalone** 1,672-line WGSL (`clump_and_coil_shade.wgsl` is **not** imported by `R4-N06`) |

---

## 2. Exact ABI & Buffer Layouts

### 2.1 `stdlib/groom/tile.loft` + `tile.wgsl`

**Schedule signature:** `pub schedule hair_tiles(project, depth_tex, result_tex)` (`stdlib/groom/tile.loft:9`).
**Pass sequence (6 compute dispatches + caller `project`):**
1. `clear_bins` (`dispatch 256`, `@workgroup_size(64)`) — zeroes `TileCounts[0..16383]`, `TileOffsets[0..16384]`, `BinMeta[0..15]`.
2. `project(depth_tex)` — caller-supplied pass appending visible `TileSeg` records to `ScreenSegs` via atomic `BinMeta[0]`.
3. `bin_count` (`dispatch 7375`, `@workgroup_size(64)`) — exact line-to-tile-box normal test strips diagonal empty corner tiles (`max_n = 4.0 * (abs(n.x) + abs(n.y)) + pad`).
4. `tile_scan` (`dispatch 1`, `@workgroup_size(256)`) — 256 threads × 64 tiles/thread prefix sum of `16,384` tiles in `1 KiB` shmem; writes `TileOffsets`, `TileCursors`, `BinMeta[1]` (total refs), `BinMeta[2]` (peak occupancy).
5. `bin_scatter` (`dispatch 7375`, `@workgroup_size(64)`) — skips any tile with `OffsetsIn[tile + 1u] > MAX_TILE_REFS` (never publishes a partial tile; rasterizer falls back to full scan).
6. `tile_raster` (`dispatch v3(128,128,1)`, `@workgroup_size(8,8,1)`) — Pass A: empty tiles exit before `Z` load and before any `workgroupBarrier`.
7. `tile_replay` (`dispatch v3(128,128,1)`, `@workgroup_size(8,8,1)`) — Pass B: early-exits immediately if `ReplayFlagsIn[tile] == 0u`.

**Storage tables (`7` tables, `77.79 MiB` total):**

| Table | WGSL Binding | Element Type | Capacity | Exact Bytes | Role |
|---|---|---|---|---:|---|
| `ScreenSegs` | `@group(1) @binding(0)` read | `vec4f` (16 B) | `1,416,000` | `22,656,000` (`21.61 MiB`) | `472,000` × 48 B `TileSeg` (`3 vec4f`/seg) |
| `BinMeta` | `@group(1) @binding(1)` (`MetaIn`) / `@group(2) @binding(4)` | `u32` (4 B) | `16` | `64` | `[0]` active segs, `[1]` total refs, `[2]` peak/tile, `[3]` overflow tiles, `[4]` replay tiles, `[5]` reserved/dropped *(never written)* |
| `TileCounts` | `@group(1) @binding(2)` (`CountsIn`) / `@group(2) @binding(0)` | `u32` / `atomic<u32>` | `16,384` | `65,536` (`64 KiB`) | Per-`8×8`-tile segment ref counts |
| `TileOffsets` | `@group(1) @binding(3)` (`OffsetsIn`) / `@group(2) @binding(1)` | `u32` (4 B) | `16,385` | `65,540` (`64 KiB + 4 B`) | Exclusive prefix sum + sentinel |
| `TileCursors` | `@group(1) @binding(5)` (`ReplayFlagsIn`) / `@group(2) @binding(2)` | `u32` / `atomic<u32>` | `16,384` | `65,536` (`64 KiB`) | Scatter write cursors; **reused** as Pass-B `0/1` tile flags |
| `TileSegIds` | `@group(1) @binding(4)` (`IdsIn`) / `@group(2) @binding(3)` | `u32` (4 B) | `6,291,456` | `25,165,824` (`24.00 MiB`) | Flat CSR segment index lists (`MAX_TILE_REFS`) |
| `ReplayState` | `@group(1) @binding(6)` (`ReplayStateIn`) / `@group(2) @binding(5)` | `vec4f` (16 B) | `2,097,152` | `33,554,432` (`32.00 MiB`) | `2 vec4f`/px × `1,048,576` (`1024²`) px for Pass B |

**Textures (`@group(3)`):**
- `@binding(0)` `Z: texture_depth_2d` (read-only `depth32f`).
- `@binding(1)` `HairResolved: texture_storage_2d<rgba16float, write>` (premultiplied RGBA; `a = clamp(1 - t_k * tr, 0, 1)`).

**`TileSeg` wire layout (`48 B`, `tile.wgsl:25-27`):**
- `w0`: `(a.x, a.y, a.z, a.w)` — endpoint A screen px `(x,y)`, clip depth `z`, radius px `w` (`a.w < 0.0` marks culled).
- `w1`: `(b.x, b.y, b.z, b.w)` — endpoint B screen px `(x,y)`, clip depth `z`, radius px `w`.
- `w2`: `bitcast<vec4f>(vec4u(pack_half2(r0, g0), pack_half2(b0, r1), pack_half2(g1, b1), stable_u32_id))` — portable f16 endpoints (`curve.wgsl:pack_half2`, no `SHADER_FLOAT16_IN_FLOAT32` required) + `32`-bit tie-break ID.

**Workgroup shared memory breakdown:**
- `tile_scan`: `sums: array<u32, 256>` = **`1,024 B`** (`1.0 KiB`).
- `tile_raster` (`CACHE_SIZE = 64`): `seg_box[64] + seg_line[64] + seg_dat[64] + seg_zw[64] + seg_col[64]` (`5 × 64 × 16 = 5,120 B`) + `tile_needs_replay`, `tile_z_max_u`, `tile_batch_n` (`3 × 4 = 12 B`) = **`5,132 B`**. *(Comment says `5,120 B`, omitting the 3 atomics.)*
- `tile_replay` (`REPLAY_CACHE_SIZE = 32`): `r_box[32]..r_col[32]` (`5 × 32 × 16 = 2,560 B`) + `r_z_max_u`, `r_batch_n` (`2 × 4 = 8 B`) = **`2,568 B`**.

**Exact `K=8` + tail closure + Pass-B trigger (`tile.wgsl:307-403`):**
- Registers hold `f0..f7: Hit { z: f32, id: u32, rg: u32, ba: u32 }` (`128 B/thread` virtual), sorted by `closer(a,b) = a.z < b.z || (a.z == b.z && a.id < b.id)` via an unrolled binary insertion tree.
- `(col, alpha)` are quantized to portable `f16` on `sample_soa` entry so evictions and tail hits agree bit-for-bit regardless of `bin_scatter` atomic order.
- Evicted/tail hits accumulate order-independently in quantized `u32` moments:
  - `RAD_Q_SCALE = 4096.0`, `TAU_Q_SCALE = 32768.0`, `TZ_REL_SCALE = 65536.0`, `TLZ_REL_SCALE = 32768.0`.
  - Color-optical-depth clamp: `tc = min(tau * ce.rgb, vec3f(40.0))`, `tl = min(tau * lum, 40.0)`.
  - `fast_tau(alpha)`: 4th-order Taylor series for `alpha < 0.35`, else `min(10.0, -log(max(1 - alpha, 4.54e-5)))`.
- Pass-A fits a 1-pass linear luminance-vs-relative-depth slope (`d_rel = saturate((z_limit - hit.z) * 2.0)`) and evaluates the perceptual HDR Pass-B trigger (`tile.wgsl:383-387`):
  ```wgsl
  let w_tail = t_k * (1.0 - tr);
  let denom = max(lum_front + w_tail * lum_eff, 0.22);
  let need_backlit = ((-delta_l) * w_tail / denom) > 0.15;                  // REPLAY_NEG_THRESH
  let need_spike   = ((min(lum_max, 1.4) - max(lum_eff, lum_bar)) * w_tail / denom) > 0.22; // REPLAY_PEAK_THRESH
  let replay = valid && m0 > 0.08 && dz > 1e-7 && (need_backlit || need_spike);
  ```
- When `any_replay`, `ReplayStateOut[2*px_idx]` stores `(f7.z, bitcast<f32>(f7.id), z_min, z_max)` and `[2*px_idx+1]` stores `(c_front, t_k)`; non-replay pixels get sentinel `vec4f(2.0, 0.0, 2.0, 0.0)`.
- Pass B (`tile_replay`) re-scans only flagged tiles (`2.5 KiB` cache), keeps hits strictly behind `(cut_z, cut_id)` via `closer_zi`, bins into **8 local-metric-depth buckets `b0..b7: vec4u`**, resolves Beer–Lambert moments front-to-back, and overwrites `HairResolved`.

**Also in `stdlib/groom/curve.wgsl` (`85 LOC`):**
- `basis(a,b,c)`, `follow(parent,step,deflection)` (arc-length-preserving hair guide helpers).
- `coverage`, `coverage_gauss`, `longitudinal_gauss`, `gauss_cdf` (symmetric tanh approximation).
- `curvature_var(t_prev, t_curr, t_next, seg_len_cm, wo, wi, world_px_cm, sigma_px)` (longitudinal roughness variance filter — **unused** by `R4-N06`!).
- `pack_half2` / `unpack_half2` (portable f16 codec matching continuum round-to-nearest-even).

---

### 2.2 `R4-N06` `coils_v4_man` + `HairVol` (`r4_n06_male_hero_v4.{loft,wgsl}`)

**Tables (`2` groom tables, `5.03 MiB` total):**

| Table | Binding | Type | Capacity | Bytes | Layout |
|---|---|---|---|---:|---|
| `Coils` | `@group(1) @binding(3)` read | `vec4f` (16 B) | `194,700` | `3,115,200` (`2.97 MiB`) | `17,700` coils × **`11 vec4f`** (`stride 11`, `-35.1%` vs v3 `4.80 MB`) |
| `HairVol` | `@group(1) @binding(4)` read | `u32` (4 B) | `540,672` | `2,162,688` (`2.06 MiB`) | **`96 × 88 × 64`** `RGBA8` packed `u32` (`z*8448 + y*96 + x`) |

**Render targets (`coil_hair`):** `HairAccum: rgba16f 1024×1024` (8 MiB), `HairTau: rgba16f 1024×1024` (8 MiB — **only `.x` channel written!** `.yzw` wasted), `Z: depth32f 1024×1024` (read-only).

**Coil record layout (`11 × vec4f = 176 B/coil`):**
- `rows [0..8]`: `vec4f(x_mm, y_mm, z_mm, radius_mm)` — **9 control points / 8 segments** (`root=0, tip=8`).
- `row [9]`: `vec4f(radial_xyz, guard_flag)` — `< 0` detail (brows/lashes), `0` jet-black bulk, `> 0` silver guard weight (`3.22%` = `570` coils).
- `row [10]`: `vec4f(albedo_rgb_linear, bend_amp_mm)`.

**Exact coil & ribbon counts (`coils_v4_meta.json`, `-41.0%` verts vs v3's `1,440,000`):**

| Family | Coil Index Range | Coils | Segs (`×8`) | Draw Verts (`×48`) | Clumps | Bridging % | `turns` (p10/p50/p90) | `r0_p50` (mm) | `r0_p50` @ 1024² (px) | `r_tip` @ 1024² (px) |
|---|---|---:|---:|---:|---:|---:|---|---:|---:|---:|
| `crown` | `[0, 7900)` | `7,900` | `63,200` | `303,360` | `520` | `40.9%` (`3,232`) | `1.29 / 1.76 / 2.23` | `0.1966` | `0.654` | `0.318` *(main `0.234–0.340`)* |
| `transition` | `[7900, 9500)` | `1,600` | `12,800` | `61,440` | `115` | `26.6%` (`425`) | `1.34 / 1.71 / 1.98` | `0.1519` | `0.505` | `0.246` |
| `jaw` | `[9500, 15150)` | `5,650` | `45,200` | `216,960` | `256` | `48.2%` (`2,725`) | `1.13 / 1.57 / 2.04` | `0.1578` | `0.525` | `0.255` *(main lo `0.131`)* |
| `moustache` | `[15150, 16350)` | `1,200` | `9,600` | `46,080` | `58` | `49.2%` (`591`) | `0.99 / 1.27 / 1.57` | `0.1336` | `0.444` | `0.216` *(lo `0.123`)* |
| `brows` | `[16350, 17250)` | `900` | `7,200` | `34,560` | — | — | — | `0.090–0.128` | `0.299–0.426` | `0.123–0.175` |
| `lashes` | `[17250, 17700)` | `450` | `3,600` | `17,280` | — | — | — | `0.066–0.099` | `0.219–0.329` | `0.090–0.135` |
| **Total** | `[0, 17700)` | **`17,700`** | **`141,600`** | **`849,600`** | **`949`** | — | seg len `0.189/1.136/2.912 mm` | — | — | — |

*(Note: `512.0 / 154.0 = 3.3247 px/mm` at `closeup=0` (`0.3008 mm/px`). Tip taper: `r(t) = r0 * (1 - taper * t^2.1)` with `taper = 0.54` bridge crown/trans, `0.68` other coils, `0.78` detail with `t^2.0`.)*

**Exact `HairVol` specification (`volume_v4_96x88x64.bin`):**
- **Dims:** `96 × 88 × 64` = `540,672` voxels (`2,162,688 B`), `70,400` occupied (`13.02%`).
- **Format:** `u32` `RGBA8` — `R,G,B = sqrt(linear_rgb)` (squared on read in `hair_vox_rgba`), `A = optical_density sigma` (`p50/p90/p99 = 0.1391 / 0.8863 / 0.9912`).
- **Bounds (mm):** `min = [-96, 158, -106]`, `max = [96, 444, 166]` (`192 × 286 × 272 mm`, voxel pitch **`2.02 × 3.29 × 4.32 mm`**).
- **WGSL constants:** `VOL_MIN = (-96, 158, -106)`, `VOL_SCALE = (95/192, 87/286, 63/272)`, `VOL_NX = 96u`, `VOL_NXY = 8448u`.
- **Sampling cost:**
  - `head_vs`: 2 alpha-only trilinear taps (gated off for `p.y < 306 && rw < 0.02`); **`0` `HairVol` reads in `head_fs`**.
  - `coil_vs`: 3 alpha-only key taps (`2.6, 7.6, 16.8 mm`) + 2 alpha-only rim taps (`3.2, 10.8 mm`) + 1 RGBA trilinear tap (skipped for `is_detail`). **Missing Inés's 10-step `scatterCurl` skin-volume nape raymarch.**

---

## 3. Exact Root Causes of `R4-N06` `5.991%` Motion Flicker (`+37%` vs R3!)

`round4_metal_summary.json` reports equal-speed `0.5°/frame` flicker (`(d0*d1 < 0) & (|d0|>12) & (|d1|>12)` over 4 frames at `t = 0, 1/60, 2/60, 3/60`, `yaw=17`):
- **Male Neon (`rig=0`):** R3 `4.38%` → **R4 `5.991%`** (`+36.8%` worse; `ssaa_floor = 4.696%`).
- **Male Studio (`rig=1`):** R3 `3.81%` → **R4 `4.217%`** (`+10.7%` worse).

Six verified mechanisms explain both the high baseline **and** the R3→R4 regression:

1. **Sub-pixel ribbon aliasing with zero min-width AA (`r4_n06_male_hero_v4.wgsl:1520-1529`):**
   At `closeup=0` (`3.325 px/mm`), every non-bridge coil tip narrows to `r_tip = 0.090–0.340 px` (full diameter **`0.18–0.68 px`**). Rotating `0.5°/frame` translates outer crown/moustache/jaw coils (`r ≈ 68–79 mm`) by **`1.97–2.29 px/frame`** (`0.59–0.69 mm/frame`). A sub-pixel ribbon hopping `~2 px/frame` strobes across pixel centers on consecutive frames.
2. **Broken `2× SSAA` reference measurement (`r4_n06_male_hero_v4.loft:25-29`, `wgsl:1647`):**
   `Plate`, `Z`, `HairAccum`, and `HairTau` are fixed at `1024×1024` in `.loft`, and `finish_fs` reads `clamp(vec2i(uv01 * 1024.0), 0, 1023)`. Running `--size 2048x2048` in `run_round4_metal.py:135` **only** supersampled the fullscreen `finish` quad over the exact same aliased `1024²` hair/head buffers, then Lanczos-downsampled — explaining why `flicker_2x_ssaa_floor_pct` stayed at **`4.696%`** (unlike Spider-Verse's `0.45%`!).
3. **Hard linear tent cross-section at portrait distance (`r4_n06_male_hero_v4.wgsl:1544`):**
   `mixed` soft cross-section is multiplied by `zoom_t * 0.85`, which equals **`0.0` at `closeup=0`**. Full-crown hair uses raw `saturate(0.5 + r - abs(v.local.x))` — narrower and sharper than Gaussian CDF (`SIGMA_PX = 0.56`) or Inés's clamped ribbon.
4. **R3 → R4 geometry & contrast regression:**
   - **Coarser chords & looser clumps:** `20k×12` → `17.7k×8` segs raised median segment length **`0.861 → 1.136 mm` (`+32%`)**, cut crown `clump_pull` **`0.681 → 0.290`** (trans `0.649 → 0.406`), and doubled bridging coils (**`19.6% → 40.9%`** crown, **`0% → 26.6%`** trans) — more isolated bright/dark crossing edges sweeping past valleys.
   - **Darker scalp backdrop contrast:** `coils_v4_skin_undercoat` crushed `scalp_ao` **`0.38` (R3:675) → `0.14` (R4:683)** and `spec_keep → 0.00` (`scalp_col = 0.0038, 0.0028, 0.0022`), boosting per-pixel step amplitude behind subpixel coils.
   - **Steeper HDR rim exponent & `5.84×` Neon brightness:** R4 sharpened `grazing_key` from `pow(1-facing, 1.45)` (R3:1369) to **`pow(1-facing, 2.25) * smoothstep(0.56, 0.10, facing)`** (R4:1472). Combined with Neon `rim_glow_col` peaking at **`1.766`** linear (`5.84×` Studio's `0.302`), every subpixel coil crossing easily exceeds the 8-bit `|Δ| > 12` sign-flip threshold.
5. **WBOIT blending & missing segment-joint dedup (`r4_n06_male_hero_v4.wgsl:1551-1555`):**
   Adjacent segments (`seg_id`, `seg_id+1`) double-accumulate into `HairTau` without `longitudinal_gauss` or joint dedup, while `depth_w` (`1.30%/mm`) mixes bright cyan/amber silhouette rim coils with dark interior coils behind them instead of resolving front-most `K=8` layers.
6. **Hard depth cutoff & zero curvature AA:** `if gap <= 0.0 { discard; }` causes binary pixel pop-in at skin/coil intersections; `curve.wgsl::curvature_var` is unused, so specular glints alias along tight helical turns (`1.29..2.23` turns / `8` segs ≈ `58–100°/seg`!).

*(Side note: `R4-N06` also wastes `HairTau.yzw` and leaves `R4` `vermilion_lip_guard_v4` evaluated on `pos_vol` while `coil_vs` warps `p0, p1` — safe for lip clipping, and `coil_vs` uses exact whole-segment frustum culling.)*

---

## 4. Exact Integration Hooks (`tutamKod`, `24k` GPU Vellus, Inés Min-Width AA)

### 4.1 `tutamKod` 16-bit 3D Anisotropic Voronoi Tufts (`2 B/strand`)
- **`tile.wgsl` path (straight/wavy/beard):** Apply `tutamKod = 0x8000 | (w<<12) | (sqrt(F1/F2)<<8) | (dv<<4) | seed4` **upstream in `project(depth_tex)`** before packing HDR `c0, c1` into `TileSeg.w2.xyz` (zero `TileSeg` stride increase, zero `tile_raster` bandwidth cost). Optionally mirror the `4`-bit `seed` or `w` in bits `[30:24]` of `w2.w` if post-sort analytics need it.
- **`coils_v4` path:** Pack `tutamKod` (`u16`) + `guard_flag` (`f16` or `u8`) into `Coils[base + 9u].w` (replacing the single scalar `f32` via `bitcast<u32>` — **`0` extra `vec4f` rows**, keeping `stride = 11` and `3.12 MB`). Modulate `hair_col`, `root_ao`, and Kajiya–Kay shift in `coil_vs`.

### 4.2 `24k` Live GPU Silhouette-Culled Vellus (`ayvaUret`) + `tuy` Slot-Guard
- **Segment budget headroom in `tile.loft`:**
  - `24,000` 3-pt vellus strands = **`48,000` segs** = **`10.17%`** of `MAX_SCREEN_SEGS` (`472,000`).
  - Even **combined** with `coils_v4` (`141,600` segs) → **`189,600` segs (`40.17%`)**, leaving **`282,400` segs (`59.8%`)** free for scalp/beard/brow/lash strands!
- **Insertion point:** Dispatch `ayvaUret` inside `project(depth_tex)` (before `bin_count`), emitting directly into `ScreenSegs` via `atomicAdd(&BinMeta[0], 1u)` with silhouette gate `abs(dot(N, V) - 0.05) <= 0.4` when `fp > 0.11 mm`. Pair with analytic vellus canopy optical-depth complement so the rim transition never creates a white contour.
- **Exact `tuy` vellus slot-guard hook in `tile.wgsl`:**
  `TileSeg.w2.w` (`stable_u32_id`) currently uses all 32 bits solely for Z-tie-breaking. Partition it without changing the `48 B` `TileSeg` ABI:
  - **Bit 31 (`0x80000000u`):** `is_vellus` (`tuy`) flag.
  - **Bits `[30:8]` (`23` bits → `8.38M` strands):** `strand_id` (same-strand joint deduplication key).
  - **Bits `[7:0]` (`8` bits → `256` segs/strand):** `seg_id`.
  - In `tile_raster`'s `K=8` insertion loop (`tile.wgsl:324`), add the `tuy` guard on slots `>= 1` so translucent backlit peach-fuzz cannot evict solid dark scalp/beard hair behind it (`if is_vellus(hit.id) && closer(hit, f7) { route_to_tail }` or preserve at least 1 opaque slot behind `f0`).
  - In `tile_raster` / `tile_replay`, compare `strand_id(a.id) == strand_id(b.id)` (complementing `longitudinal_gauss`) to prevent segment-joint double-darkening when sharp bends occur.

### 4.3 Inés Min-Width Coverage AA (Fixes `R4-N06` Flicker!)
Apply directly in **both** `R4-N06`'s `coil_vs` / `coil_fs` (`r4_n06_male_hero_v4.wgsl:1520-1546`) **and** upstream `project()` for `tile.wgsl` (and stop hardcoding `512.0` / `1024.0` — read `sys::frame.size.xy` so real `2× SSAA` works!):
```wgsl
// Port of Inés ear_hairs.bin (auricle.ts:L46341–46414) — exact coverage conservation:
let half_vp_y = 0.5 * f32(sys::frame.size.y);
let w_raw_px = max(2.0 * radius_mm * (half_vp_y / half_mm) * mix(1.0, 0.86, zoom_t), 1e-4);
let w_span_px = max(2.03, w_raw_px * 1.58);     // floor at 2.03 px total support
let aa_cov = clamp(1.11 * w_raw_px / w_span_px, 0.0, 1.0); // energy-conserving alpha scale
let d_px = side_sgn * (0.5 * w_span_px);
// Pass w_span_px & aa_cov into coil_fs; replace hard tent aa_lin at zoom_t=0 with:
let u_edge = abs(v.local.x) / max(0.5 * v.span_px, 0.1);
let covered = (1.0 - smoothstep(0.13, 1.0, u_edge)) * v.aa_cov;
```
- **Additional `R4-N06` flicker cuts (0 extra passes):**
  1. Replace `grazing_key = pow(1-facing, 2.25) * smoothstep(0.56, 0.10, facing)` with a softer C1 falloff and clamp HDR coil rim before WBOIT divide (cuts Neon's `5.84×` impulse jump).
  2. Wire `stdlib/groom/curve.wgsl::curvature_var` into `coil_vs` specular exponent (`spec_pow1`) for helical turns.
  3. Optionally route `coils_v4` (`141.6k` segs, `30%` of cap) directly into `stdlib/groom/tile.wgsl` (`K=8` + Pass-B) once `project_coils_v4` replaces WBOIT — eliminating both WBOIT depth-mixing flicker and `16 MiB` of `HairAccum`/`HairTau` (`HairResolved` is `8 MiB`), at the cost of `tile.loft`'s `77.79 MiB` scratch buffers *(note: `ReplayState` could be trimmed or compacted if VRAM-bound)*.
  4. For coiled nape/scalp fusion without SPZ splats, add Inés's 10-step `scatterCurl` raymarch against the **existing** `96×88×64` `HairVol` (`z < -8 mm` skin pixels only).
  5. Deduplicate `R4-N06` onto `clump_and_coil_shade.wgsl` (which already provides `gc_inflate_thin_ribbon_vs` with `GC_MIN_RIBBON_PX = 1.35`, `GC_MIN_RIBBON_HALF_PX = 0.70`, and `gc_shade_coil_beer_lambert`).
