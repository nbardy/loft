# 15 — 3D Bryophyte Moss Pass Transplant Spec (`north_shore_v7` & `ravine_loft`)

**Author:** Helium-44 (3D Bryophyte Moss Transplant Architect)  
**Date:** 2026-12-29 · **Mode:** Read-only code audit & copy-paste spec (`0 LOC` touched in `crates/`, `stdlib/`, or `scenes/`)  
**Hard Envelope:** `0 LOC` in `crates/` · `0 B` shmem · `100% det: true` · **`≤ +0.6 ms` RTX 4080 Super** · **`≤ +1.8 ms` Apple M4** · **Beauty-only (omitted from shadow & mirror passes)**

**Sources Inspected:**
- [`stdlib/botany/understory.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl) (exact vertex, tissue, & stripe signatures)
- [`scenes/fern_bank/{grow,banks,fringe,surface,main.loft,settings.wgsl}`](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/grow.wgsl) (reference 3-layer instantiation & olive-amber shading)
- [`scenes/north_shore_v7/{north_shore_v7.loft,site_common.wgsl,world_passes.wgsl,planting.wgsl}`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl)
- [`scenes/ravine_loft/{ravine_loft.loft,ravine_loft.wgsl,ravine_common.wgsl,ravine_gorge.wgsl,ravine_botany.wgsl,understory.wgsl}`](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/understory.wgsl)
- [`refs/03_pnw_botany_moss_case_study.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/refs/03_pnw_botany_moss_case_study.md) (*Kindbergia oregana* & *Isothecium myosuroides* / *I. stoloniferum* morphology & wet/dry optics)
- [`wave2_abi/13_fern_bank_rtx_perf_analysis.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/13_fern_bank_rtx_perf_analysis.md) (`~29M verts/ms` RTX depth-only baseline)

---

## 1. Reference Audit: Exact `understory.wgsl` Signatures & `fern_bank` 3-Layer Stack

Zero symbol collisions exist against either `north_shore_v7` or `ravine_loft` (`rg` verified: all `understory.wgsl` symbols use `us_`/`US_`/`Understory*`). Adding `//@import "../../stdlib/botany/understory.wgsl"` is safe in both scenes.

### 1.1 Exact `stdlib/botany/understory.wgsl` API
```wgsl
struct UnderstoryVertex { p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32 }
struct UnderstoryLeaf   { albedo: vec3f, transmission: vec3f, rough: f32, vein: f32 }

const US_BRYOPHYTE_VERTICES = 252u; // 84 tris/tuft (77% rosette, 19.2% feather, 3.8% capsule)
const US_STAR_VERTICES      = 192u; // 64 tris/tuft (2 stem rings + 6 folded costa blades)

// Layer 1 — Near-field compact star moss (Isothecium-like rosette; 192 v / 64 tris)
fn star_moss_vertex(i: u32, k: u32, p: vec3f, n: vec3f, span: f32, tone: f32) -> UnderstoryVertex
// Layer 2 — 3-habit bryophyte gametophyte + fruiting sporophyte (252 v / 84 tris)
//   type_roll = us_random(seed+17u): <0.77 us_rosette | <0.962 us_feather | else us_capsule
fn bryophyte_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32) -> UnderstoryVertex
// Layer 3 — Micro-fibre pile (not in understory.wgsl; ported from fern_bank/grow.wgsl:548-566)
//   3 paired phyllid diamonds = 18 v / 6 tris per root (4–15 mm grazing silhouette fuzz)

// Tissue evaluator — MUST evaluate `fp = max(fwidth(uv.y), 0.22 * fwidth(uv.x))` BEFORE branching!
// kind: 1.0 = stalk (us_stalk_tissue), 2.0 = moss leaf (us_moss_tissue), 3.0 = spore cap (us_spore_case)
fn understory_leaf(uv: vec2f, kind: f32, age: f32, tone: f32, fp: f32, underside: bool) -> UnderstoryLeaf
```
**Color & Shading Reference in `fern_bank/surface.wgsl:317-339` (the 8.9/10 secret):**
- `us_moss_tissue` maps `uv.y ∈ [0,1]` (base→tip) from dark forest base `mix((.026,.071,.021), (.075,.120,.018), tone)` to bright tip `mix((.093,.236,.043), (.247,.307,.041), tone)` with box-filtered `costa` midrib ridge.
- `fern_bank/surface.wgsl:320-338` layers **tip-to-base AO** + **warm olive-amber senescence ramp** on top of `understory_leaf`:
  ```wgsl
  let opening = smoothstep(.041, .984, uv.y);
  let occlusion = mix(.261, 1., opening) * (.746 + .254 * tone);     // velvety dark roots, sunlit tips
  let shift = mix(vec3f(.713,.51,.31), vec3f(1.06,.855,.48), tone);  // kills neon green
  let ripe = smoothstep(.53, .94, age + .134*blaze - .221*tone);
  let warm = mix(vec3f(.062,.028,.008), vec3f(.196,.109,.024), opening);
  let green = mix(base.albedo * shift * (.439 + .542*opening + .204*vein), warm, .74*ripe);
  // Thin-film wet tip sheen: coat = .191 * opening, transmission *= (.371 + .612*opening)
  ```
- Note: `fern_bank` encodes `kind`/`age`/`tone` via `plant_code` in vertex `.w` (`BLADE = 65536u`); our transplant packs them cleanly inside `@location(4) attr: vec3f` (`kind, age, tone`) with **no** `u32` tag hacks and **no** `cuticle.wgsl` import overhead.

### 1.2 PNW Botanical Mapping (`03_pnw_botany_moss_case_study.md`)
| Taxon | Morphology (Case Study) | Transplant Layer | Wet vs. Dry Ectohydric Shader Shift |
|---|---|---|---|
| ***Isothecium myosuroides / I. stoloniferum*** (Mouse-Tail Moss) | Plush upright/arching tufts **2–9 cm**, sub-dendroid + pendent drapes on rock flanks/overhangs, 1–2 mm deltoid leaves | `star_moss_vertex` (`6–22 mm` near field) + drooping `bryophyte_vertex` (`us_feather` bias on steep overhangs like Ravine `rock 2`) | **Wet** (`h < 0.22 m` or waterfall spray): index-matching lowers $L^*$ (`×(1 − 0.34·wet)`), shifts $a^*$ deeper olive-emerald, drops roughness `mix(0.68, 0.28, wet)`, boosts Fresnel water sheen `mix(0.05, 0.22, wet) · opening` |
| ***Kindbergia oregana*** (Oregon Beaked Moss) | Sprawling feathery pinnate mats **10–25 cm**, projecting **6–12 mm** sprays, mat depth **0.5–4+ cm** on logs/boulders | `bryophyte_vertex` (`14–38 mm` across boulders, nurse log `k=6`, shrine base `k=7`) + `bryo_fibre_vertex` (`5–14 mm` fuzz) | **Dry crest** (`wet → 0`): higher $L^*$, warmer yellow-olive / golden-amber senescence (`shift`, `ripe`), matte velvety scatter (`rough ≈ 0.65–0.74`) |

### 1.3 Why `north_shore_v7` & `ravine_loft` Currently Fail
1. **`north_shore_v7` (`ns_v7_cam0.png`):** `planting.wgsl:347-373` spawns only coarse `TUFT` cards (`44` quads = `264 v`, no `star_moss`, no `us_capsule` amber fruiting heads, no grazing `fibres`), and `world_passes.wgsl:194` sets **`retain[7] = 0.0`**, leaving the shrine stone base (`k=7`) completely bare of damp plinth moss. Hero boulders read as smooth painted bowling balls.
2. **`ravine_loft` (`ravine_loft_cam1.png`) — Exact Root-Cause Bug:**  
   - `ravine_loft/understory.wgsl:34` (`shelf_site`) samples only `rock 0` (`support(5u)`) and `rock 2` (`support(7u)`) with `u ∈ [-0.065, 0.147]`, `v ∈ [0.14, 0.46]`.  
   - `ravine_loft/understory.wgsl:40` (`seat`) samples `u ∈ [-0.07, 0.29]` (`fract → [0.93, 1.0) ∪ [0.0, 0.29]`) and `v ∈ [0.09, 0.37]`.  
   - Therefore **`rock 1` (`u ∈ [0.72, 0.96]`, `u ≈ 0.88` crown)**, **`rock 2`'s overhanging equatorial face (`u ∈ [0.80, 1.00]`, `v ∈ [0.42, 0.72]`, `v ≈ 0.58`, `n.y ∈ [-0.77, +0.32]`)**, and **`rock 3` (`chart 8`, 291/291 visible upper-hemisphere pts)** receive **ZERO** foreground moss tufts! Plus `ravine_loft`'s `moss()` gates on `n.y > 0`, which suppresses overhanging `rock 2` drapes.

---

## 2. Architecture, Exact Budgets & Performance Proof

### 2.1 Zero-Overhead Design Principles
1. **Bake-once site table `on load` (`BryoSites`):** One compute dispatch (`bryo_bake_cs`, `@workgroup_size(64)`) reads `Rest` once `on load` and writes compact `32 B` world-space anchors `{ pos_size: vec4f, n_tone: vec4f }`. **Zero** rejection sampling or `habitat()` noise during rendering.
2. **Single opaque draw call per scene (`bryophyte_pass`):** Dispatched **after** terrain/gorge (`terrain_pass` / `gorge_pass`) so `DepthBuf` Early-Z rejects occluded back-side tufts before shading. **Zero `discard`**. **Omitted from `shadow_terrain`, `shadow_botany`, and all mirror/reflection passes.**
3. **Zero shared memory, 100% deterministic:** No `var<workgroup>`, no atomics, one unique output slot `BryoOut[gid.x]`, pure integer hashes (`us_random` / `hash_u` / `grain3`).
4. **Tier compatibility:** No `build if` on `param`; if desired, gate vertex draw count or fade `pos_size.w = 0.` cleanly via existing `stage0` / uniform conventions (all counts below are flagship **Tier-2** defaults).

### 2.2 Exact Vertex Counts, VRAM & Timing Breakdown

| Scene | Layer | Tuft Count | Verts / Tuft | Total Verts | Total Tris | Site VRAM (`32 B/tuft`) | Shmem |
|---|---|---:|---:|---:|---:|---:|---:|
| **`north_shore_v7`** | `star_moss_vertex` | `1,280` | `192` | `245,760` | `81,920` | `40 KiB` | `0 B` |
| **`north_shore_v7`** | `bryophyte_vertex` | `1,024` | `252` | `258,048` | `86,016` | `32 KiB` | `0 B` |
| **`north_shore_v7`** | `bryo_fibre_vertex` | `1,792` | `18` | `32,256` | `10,752` | `56 KiB` | `0 B` |
| **`north_shore_v7` TOTAL** | **Single draw** | **`4,096`** | — | **`536,064`** | **`178,688`** | **`128 KiB`** | **`0 B`** |
| **`ravine_loft`** | `star_moss_vertex` | `1,536` | `192` | `294,912` | `98,304` | `48 KiB` | `0 B` |
| **`ravine_loft`** | `bryophyte_vertex` | `1,024` | `252` | `258,048` | `86,016` | `32 KiB` | `0 B` |
| **`ravine_loft`** | `bryo_fibre_vertex` | `1,792` | `18` | `32,256` | `10,752` | `56 KiB` | `0 B` |
| **`ravine_loft` TOTAL** | **Single draw** | **`4,352`** | — | **`585,216`** | **`195,072`** | **`136 KiB`** | **`0 B`** |

**Frame-Time Estimate (grounded in `13_fern_bank_rtx_perf_analysis.md`):**
- Vertex/raster floor: `fern_bank` rasterizes `12.58M` verts in `0.43 ms` on RTX 4080S (`~29M verts/ms`). Our `536k–585k` verts cost **`~0.02 ms` VS on RTX / `~0.08 ms` VS on M4**.
- Fragment shading (`understory_leaf` + olive-amber AO + 9-tap `SunShadow` + `cg_sample`, zero `discard`, zero `trace_relief`, zero `opening_light` loop), covering `~6–14%` of `1280×720` after terrain Early-Z:
  - **RTX 4080 Super:** **`+0.20 to +0.38 ms`** (budget **`≤ +0.6 ms`** — `1.6–3.0×` headroom).
  - **Apple M4:** **`+0.70 to +1.35 ms`** (budget **`≤ +1.8 ms`** — `1.3–2.5×` headroom).
- Shadow & mirror delta: **`0.00 ms`** (omitted from both).

---

## 3. Verified Camera-Space Anchoring Tables

Computed directly from the exact camera matrices and `Rest` geometry in `site_common.wgsl` and `ravine_common.wgsl` (`1280×720`, `16:9`).

### 3.1 `north_shore_v7` (`cam0`: `eye=(-1.28,1.76,5.45) → aim=(0.16,0.81,-1.25)`, `43°` FOV)
| Host Target | `Rest` Chart `(k, id)` | Distance (`cam0` / `cam1`) | Screen `(u,v)` (`cam0`) | `star_moss` | `bryophyte` | `fibres` | Anchoring Rule |
|---|---|---:|---|---:|---:|---:|---|
| Hero boulder `0` (shrine rock) | `(k=1, id=0)` | `5.92 m` / `3.60 m` | `(0.62, 0.66)` | `320` | `176` | `320` | `u∈[0.54,1)∪[0,0.50]`, `v∈[0.06,0.46]`; exclude shrine pad `dist(xz, NS_SHRINE_BASE.xz) < 0.41` |
| Hero boulder `1` (right fg) | `(k=1, id=1)` | `5.33 m` / `2.86 m` | `(0.88, 0.78)` | `384` | `192` | `384` | `u∈[0.54,1)∪[0,0.50]`, `v∈[0.06,0.46]`; silhouette-weighted |
| Hero boulder `2` (mid-right) | `(k=1, id=2)` | `7.09 m` / `4.67 m` | `(0.54, 0.59)` | `192` | `96` | `192` | `u∈[0.54,1)∪[0,0.50]`, `v∈[0.06,0.46]` |
| Hero boulder `3` (left fg) | `(k=1, id=3)` | `3.93 m` / `0.13 m` | `(0.01, 0.98)` | `256` | `112` | `256` | `u∈[0.75,1)∪[0,0.24]`, `v∈[0.06,0.48]` |
| Hero boulders `15, 16` | `(k=1, id=4,5)` | `3.2 m` / `8.04 m` | lower-L / `(0.70,0.42)` | `128` | `64` | `128` | Upper hemisphere `v∈[0.06,0.46]`, `n.y > 0.15` |
| Mid boulders `4..14, 17` | `(k=2, id=0..11)` | `4.17–14 m` | `(0.19..0.48, 0.53..1.00)` | `0` | `160` | `192` | `id` weighted toward `0,1,2,3` (`rocks 4,5,6,7`); `n.y > 0.20` |
| Fallen nurse log | `(k=6, id=0)` | `7.23–10.73 m` | `(0.10..0.29, 0.49..0.52)` | `0` | `160` | `224` | Dorsal ridge `fract(0.38*(u-0.5))`, `v∈[0.02,0.98]`, `n.y > 0.25` |
| **Shrine stone base** | `(k=7, id=0)` | `5.72 m` / `3.61 m` | `(0.62, 0.55)` | `0` | `64` | `96` | **Bypass `Rest.w` (`retain[7]=0.`)!** Damp plinth rings `j=0..5` (`y_local ∈ [-0.016, 0.088 m]`, `v ∈ [0.00, 0.28]`), moisture mask `1−smoothstep(0.006, 0.082, y_local)` |
| **TOTAL `north_shore_v7`** | — | — | — | **`1,280`** | **`1,024`** | **`1,792`** | **`4,096` tufts = `536,064` verts (`178,688` tris)** |

### 3.2 `ravine_loft` (`cam1`: `eye=(0.68,0.92,2.05) → aim=(-1.28,0.42,-1.85)`, `43°` FOV)
| Host Target | `support(id, uv)` | Distance (`cam1`) | Screen `(u,v)` (`cam1`) | `star_moss` | `bryophyte` | `fibres` | Verified UV Anchor Window |
|---|---|---:|---|---:|---:|---:|---|
| **`rock 1`** (`-.78,-.10,1.92, w=1.04`) | `id = 6u` | **`0.83–1.44 m`** | `(0.00..0.28, 0.73..1.00)` | `576` | `320` | `640` | **`u ∈ [0.72, 0.96]`, `v ∈ [0.10, 0.44]`** (`u≈0.88` dead-center on wet crown!), `p.y > 0.02`, `n.y > 0.12` |
| **`rock 2`** (`-2.62,1.12,1.18, w=1.44`) | `id = 7u` | **`1.54–3.23 m`** | `(0.01..0.23, 0.01..0.64)` | `448` | `384` | `640` | **`u ∈ [0.80, 1.00]`, `v ∈ [0.42, 0.72]`** (`v≈0.58` overhanging flank; **allow `n.y > -0.35`** for *Isothecium* hanging drapes!) |
| **`rock 3`** (`-1.58,.04,.12, w=0.94`) | `id = 8u` | **`1.81–2.94 m`** | `(0.01..0.48, 0.45..0.97)` | `512` | `320` | `512` | **`u ∈ [0.75, 1.00] ∪ [0.00, 0.50]`** (`fract(u)` wrap), **`v ∈ [0.04, 0.48]`** (291/291 visible pts!), `n.y > 0.15` |
| **TOTAL `ravine_loft`** | — | — | — | **`1,536`** | **`1,024`** | **`1,792`** | **`4,352` tufts = `585,216` verts (`195,072` tris)** |

> **Important `ravine_loft` note:** `solid_vs` applies `sr_apparent_lift_y(c.eye.y, p.y, distance(c.eye.xz, p.xz))` (`ravine_gorge.wgsl:236`). `bryo_vs` **MUST** apply the exact same lift to `v.p.y` before `rav_project` so foreground tufts stay glued to `rock 1`, `rock 2`, and `rock 3`.

---

## 4. Copy-Paste Patch A — `scenes/north_shore_v7/`

### A1. `scenes/north_shore_v7/north_shore_v7.loft`
Add the `BryoSite` struct, `BryoSites` table (`128 KiB`), `bake_bryo` `on load` pass, and beauty-only `bryophyte_pass` **after** `terrain_pass` (for Early-Z). Leave `shadow_terrain` and `shadow_botany` untouched.

```loft
// 1) Below `struct PlantRow`:
struct BryoSite { pos_size: v4, n_tone: v4 }

// 2) Inside `schedule Main { ... }`, below `table(PlantInst, ...)`:
  table(BryoSites, row: BryoSite, capacity: 4096)

// 3) Right after `pass rest_sites on load ...`:
  pass bake_bryo on load reads [Rest] writes [BryoSites as BryoOut] {
    dispatch(s::bryo_bake_cs, 64)
  }

// 4) Right after `pass terrain_pass ...` (and BEFORE `pass water_pass`):
  pass bryophyte_pass reads [FrameUniform, BryoSites as BryoRead, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::bryo_vs, s::bryo_fs, vertices: 536064, cull: none, blend: opaque)
  }
```

### A2. `scenes/north_shore_v7/site_common.wgsl`
Add `//@import "../../stdlib/botany/understory.wgsl"` and bind `BryoRead`/`BryoOut` at the next free slot (`@binding(2)` on groups `1` and `2` — `Flora` is `0`, `Inst` is `1`).

```wgsl
//@import "../../stdlib/botany/understory.wgsl"

struct BryoSite { pos_size: vec4f, n_tone: vec4f }
@group(1) @binding(2) var<storage,read> BryoRead: array<BryoSite>;
@group(2) @binding(2) var<storage,read_write> BryoOut: array<BryoSite>;
```

### A3. `scenes/north_shore_v7/world_passes.wgsl` (append verbatim)
```wgsl
// === 3D Bryophyte Moss Transplant (Helium-44: 0 B shmem, 100% det, beauty-only) ===
const NS_BRYO_STAR_N   = 1280u;  // 192 v/tuft = 245,760 v
const NS_BRYO_TUFT_N   = 1024u;  // 252 v/tuft = 258,048 v
const NS_BRYO_FIBRE_N  = 1792u;  //  18 v/tuft =  32,256 v
const NS_BRYO_TOTAL_N  = 4096u;
const NS_BRYO_TUFT_V0  = 245760u;
const NS_BRYO_FIBRE_V0 = 503808u;

fn ns_bryo_fibre_vertex(i: u32, k: u32, root: vec3f, n: vec3f, span: f32, tone_base: f32) -> UnderstoryVertex {
    let j = i / 6u;
    let key = k + 271u * j;
    let across = rs_side(n, select(RS_Y, vec3f(0., 0., 1.), abs(n.y) > .8));
    let a = RS_TAU * us_random(k) + f32(j) * 2.14 + us_random(key + 33u) * .41;
    let out_d = cos(a) * across + sin(a) * cross(n, across);
    let width = cross(n, out_d);
    let h = span * (.61 + .53 * us_random(key + 37u));
    let pole = rs_unit(n + out_d * (.43 + .83 * us_random(key + 16u)) + .24 * RS_Y);
    let axis = rs_unit(cross(pole, width));
    let c = vec2f(corner(i));
    let t = .5 * (c.x + c.y);
    let x = c.y - c.x;
    let p = root + h * (t * pole + .13 * x * width + .72 * t * (1. - t) * axis);
    let norm = rs_unit(axis + pole * (1.44 * t - .72) + .39 * x * width);
    return UnderstoryVertex(p, norm, vec2f(.5 + .5 * x, t), 2., .19 + .56 * us_random(key + 34u), .65 * tone_base + .35 * us_random(key + 53u));
}

fn ns_sample_bryo_site(idx: u32, layer: u32, local_i: u32, count_n: u32) -> BryoSite {
    let cam0_eye = vec3f(-1.28, 1.76, 5.45);
    var best = Site(vec3f(0.), RS_Y);
    var best_score = -1.;
    var best_size = 0.;
    var best_tone = .5;
    let trials = select(6u, 8u, layer == 0u);
    for (var j = 0u; j < trials; j++) {
        let k = hash_u(0x7c3b15u + idx * 17u + j * 131u);
        let u = rnd(k + 1u);
        let v = rnd(k + 2u);
        var site: Site;
        var host_kind = 0u; // 0=boulder k1, 1=boulder k2, 2=log k6, 3=shrine k7
        var id = 0u;
        var h = 0.;
        if layer == 0u {
            // star_moss: 1280 tufts strictly on hero boulders k=1 (id 0..5)
            let b_pick = local_i;
            if b_pick < 320u { id = 0u; }
            else if b_pick < 704u { id = 1u; }
            else if b_pick < 896u { id = 2u; }
            else if b_pick < 1152u { id = 3u; }
            else { id = 4u + (b_pick & 1u); }
            let uw = select(fract(.54 + .96 * u), fract(.75 + .49 * u), id == 3u);
            site = seated(1u, id, vec2f(uw, .06 + .40 * v));
            if id == 0u && distance(site.p.xz, NS_SHRINE_BASE.xz) < .41 { continue; }
            h = habitat(site.p, site.n, 1.);
            best_size = (.008 + .015 * rnd(k + 9u)) * sqrt(max(.15, h));
        } else {
            // bryophyte (1024) + fibres (1792): boulders k=1,2 + nurse log k=6 + shrine base k=7
            let frac = f32(local_i) / f32(count_n);
            if frac < .625 {
                host_kind = 0u;
                id = local_i % 6u;
                let uw = select(fract(.54 + .96 * u), fract(.75 + .49 * u), id == 3u);
                site = seated(1u, id, vec2f(uw, .06 + .42 * v));
                if id == 0u && distance(site.p.xz, NS_SHRINE_BASE.xz) < .41 { continue; }
                h = habitat(site.p, site.n, 1.);
            } else if frac < .78125 {
                host_kind = 1u;
                id = local_i % 12u;
                if rnd(k + 5u) < .72 { id = id % 4u; } // bias toward rocks 4,5,6,7
                site = seated(2u, id, vec2f(u, .06 + .42 * v));
                h = habitat(site.p, site.n, 1.);
            } else if frac < .9375 {
                host_kind = 2u;
                site = seated(6u, 0u, vec2f(fract(.38 * (u - .5)), .02 + .96 * v));
                h = habitat(site.p, site.n, .96);
            } else {
                // Shrine stone base (k=7): Rest.w is 0 because retain[7]=0.; anchor directly to plinth j=0..5!
                host_kind = 3u;
                site = seated(7u, 0u, vec2f(u, .28 * v));
                let y_loc = site.p.y - NS_SHRINE_BASE.y;
                let damp = 1. - smoothstep(.006, .082, y_loc);
                h = damp * smoothstep(.18, .78, grain3(8.5 * site.p) + .22 * site.n.y);
            }
            if site.n.y < select(.14, .05, host_kind == 3u) { continue; }
            best_size = select(.014 + .026 * rnd(k + 9u), .005 + .011 * rnd(k + 9u), layer == 2u) * sqrt(max(.15, h));
        }
        if site.p.y < ns_water_mean_y(site.p.z) + .018 || h < .14 { continue; }
        let rim = 1. - abs(dot(site.n, rs_unit(cam0_eye - site.p)));
        let score = h * (.45 + 1.45 * rim) + .35 * h * (1. - h);
        if score > best_score {
            best = site;
            best_score = score;
            best_tone = saturate(.35 + .65 * grain3(18.7 * site.p));
        }
    }
    if best_score < 0. { return BryoSite(vec4f(0.), vec4f(RS_Y, 0.)); }
    return BryoSite(vec4f(best.p - .0015 * best.n, best_size), vec4f(best.n, best_tone));
}

@compute @workgroup_size(64) fn bryo_bake_cs(@builtin(global_invocation_id) gid: vec3u) {
    let idx = gid.x;
    if idx >= NS_BRYO_TOTAL_N { return; }
    if idx < NS_BRYO_STAR_N {
        BryoOut[idx] = ns_sample_bryo_site(idx, 0u, idx, NS_BRYO_STAR_N);
    } else if idx < NS_BRYO_STAR_N + NS_BRYO_TUFT_N {
        BryoOut[idx] = ns_sample_bryo_site(idx, 1u, idx - NS_BRYO_STAR_N, NS_BRYO_TUFT_N);
    } else {
        BryoOut[idx] = ns_sample_bryo_site(idx, 2u, idx - NS_BRYO_STAR_N - NS_BRYO_TUFT_N, NS_BRYO_FIBRE_N);
    }
}

struct BryoV {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) n: vec3f,
    @location(2) uv: vec2f,
    @location(3) attr: vec3f, // (kind, age, tone)
    @location(4) root_y: f32,
}

@vertex fn bryo_vs(@builtin(vertex_index) i: u32) -> BryoV {
    var site: BryoSite;
    var v: UnderstoryVertex;
    var seed = 0u;
    if i < NS_BRYO_TUFT_V0 {
        let j = i / US_STAR_VERTICES;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), RS_Y, vec2f(0.), vec3f(0.), 0.); }
        seed = 0x517cc1u + j * 557u;
        v = star_moss_vertex(i % US_STAR_VERTICES, seed, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, site.n_tone.w);
    } else if i < NS_BRYO_FIBRE_V0 {
        let li = i - NS_BRYO_TUFT_V0;
        let j = NS_BRYO_STAR_N + li / US_BRYOPHYTE_VERTICES;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), RS_Y, vec2f(0.), vec3f(0.), 0.); }
        seed = 0x9e3779u + j * 557u;
        v = bryophyte_vertex(li % US_BRYOPHYTE_VERTICES, seed, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, seconds());
    } else {
        let li = i - NS_BRYO_FIBRE_V0;
        let j = NS_BRYO_STAR_N + NS_BRYO_TUFT_N + li / 18u;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), RS_Y, vec2f(0.), vec3f(0.), 0.); }
        seed = 0xa24baeu + j * 557u;
        v = ns_bryo_fibre_vertex(li % 18u, seed, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, site.n_tone.w);
    }
    return BryoV(project(camera(), v.p), v.p, v.n, v.uv, vec3f(v.kind, v.age, v.tone), site.pos_size.y);
}

@fragment fn bryo_fs(f: BryoV) -> @location(0) vec4f {
    // Unconditional derivative evaluation BEFORE any branch (understory.wgsl contract).
    let fp = max(fwidth(f.uv.y), .22 * fwidth(f.uv.x));
    let cam = camera();
    let view = rs_unit(cam.eye - f.p);
    let n_raw = rs_unit(f.n);
    let underside = dot(n_raw, view) < 0.;
    let n = select(n_raw, -n_raw, underside);
    let kind = f.attr.x;
    let age = f.attr.y;
    let tone = f.attr.z;
    let leaf = understory_leaf(f.uv, kind, age, tone, fp, underside);

    // Ectohydric wet/dry shift (03_pnw_botany_moss_case_study.md) + fern_bank olive-amber AO
    let h = f.root_y - ns_water_mean_y(f.p.z);
    let wet = 1. - smoothstep(.04, .28, h);
    let opening = smoothstep(.041, .984, f.uv.y);
    let ao = mix(.261, 1., opening) * (.746 + .254 * tone);
    let shift = mix(vec3f(.713, .51, .31), vec3f(1.06, .855, .48), tone);
    let ripe = smoothstep(.53, .94, age - .221 * tone) * f32(u32(round(kind)) == 2u);
    let warm = mix(vec3f(.062, .028, .008), vec3f(.196, .109, .024), opening);
    let dry_rgb = mix(leaf.albedo * shift * (.439 + .542 * opening + .204 * leaf.vein), warm, .74 * ripe);
    // Wet darkening (lower L*, richer olive-emerald) + thin-film water sheen
    let albedo = mix(dry_rgb, dry_rgb * vec3f(.62, .74, .64), wet);
    let rough = mix(leaf.rough, .28, wet);
    let coat = mix(.05, .22, wet) * opening;

    let l = NS_SUN_DIR;
    let nl = dot(n, l);
    let vis = shadow(f.p, select(-n, n, nl > 0.));
    let sun = NS_SUN_COL * vis;
    let gi_f = cg_sample(Bounce, Opening, Linear, f.p + .018 * n, n);
    let gi_b = cg_sample(Bounce, Opening, Linear, f.p - .018 * n, -n);
    let front_l = indirect(gi_f, f.p, n) + sun * max(0., nl);
    let back_l = indirect(gi_b, f.p, -n) + sun * max(0., -nl);
    let trans = leaf.transmission * (.371 + .612 * opening);
    let spec = sun * min(.22, hp_ggx(n, view, l, ns_unit(view + l, n), max(.22, rough), mix(.024, .036, coat))) * opening;
    let rim = pow(1. - saturate(dot(view, n)), 3.2) * coat;
    let lit = (albedo * front_l + trans * back_l) * (ao / RS_PI) + spec + NS_SKY_COL * (gi_f.opening * rim * .16);
    return vec4f(lit, distance(cam.eye, f.p));
}
```

---

## 5. Copy-Paste Patch B — `scenes/ravine_loft/`

### B1. `scenes/ravine_loft/ravine_loft.loft`
```loft
// 1) Below `struct PlantInst`:
struct BryoSite { pos_size: v4, n_tone: v4 }

// 2) Inside `schedule Main { ... }`, below `table(Instances, ...)`:
  table(BryoSites, row: BryoSite, capacity: 4352)

// 3) Right after `pass rest_sites on load ...`:
  pass bake_bryo on load reads [Rest] writes [BryoSites as BryoOut] {
    dispatch(s::bryo_bake_cs, 68)
  }

// 4) Right after `pass gorge_pass ...` (and BEFORE `pass water_pass`):
  pass bryophyte_pass reads [FrameUniform, BryoSites as BryoRead, SunShadow, Bounce, Opening, Linear] writes [ColorHdr, DepthBuf] {
    draw(s::bryo_vs, s::bryo_fs, vertices: 585216, cull: none, blend: opaque)
  }
```

### B2. `scenes/ravine_loft/ravine_loft.wgsl`
Add `understory.wgsl` import and `@binding(2)` storage bindings (`Flora` is `0`, `Instances` is `1`).
```wgsl
//@import "../../stdlib/botany/understory.wgsl"

struct BryoSite { pos_size: vec4f, n_tone: vec4f }
@group(1) @binding(2) var<storage, read> BryoRead: array<BryoSite>;
@group(2) @binding(2) var<storage, read_write> BryoOut: array<BryoSite>;
```

### B3. `scenes/ravine_loft/understory.wgsl` (append verbatim)
Fixes the missing `cam1` UV coverage bug on **`rock 1` (`chart 6`, `u∈[0.72,0.96]`)**, **`rock 2` (`chart 7`, `v∈[0.42,0.72]`, hanging drapes with `n.y > -0.35`)**, and **`rock 3` (`chart 8`, wrapped `u∈[0.75,1.00]∪[0.00,0.50]`, `v∈[0.04,0.48]`)**, and matches `solid_vs`'s `sr_apparent_lift_y`.

```wgsl
// === 3D Bryophyte Moss Transplant for cam1 Hero Boulders (Helium-44: 0 B shmem, 100% det) ===
const RV_BRYO_STAR_N   = 1536u;  // 192 v/tuft = 294,912 v
const RV_BRYO_TUFT_N   = 1024u;  // 252 v/tuft = 258,048 v
const RV_BRYO_FIBRE_N  = 1792u;  //  18 v/tuft =  32,256 v
const RV_BRYO_TOTAL_N  = 4352u;
const RV_BRYO_TUFT_V0  = 294912u;
const RV_BRYO_FIBRE_V0 = 552960u;

fn rv_bryo_fibre_vertex(i: u32, k: u32, root: vec3f, n: vec3f, span: f32, tone_base: f32) -> UnderstoryVertex {
    let j = i / 6u;
    let key = k + 271u * j;
    let across = rs_side(n, select(UP, vec3f(0., 0., 1.), abs(n.y) > .8));
    let a = RS_TAU * us_random(k) + f32(j) * 2.14 + us_random(key + 33u) * .41;
    let out_d = cos(a) * across + sin(a) * cross(n, across);
    let width = cross(n, out_d);
    let h = span * (.61 + .53 * us_random(key + 37u));
    let pole = rs_unit(n + out_d * (.43 + .83 * us_random(key + 16u)) + .24 * UP);
    let axis = rs_unit(cross(pole, width));
    let c = quad_uv(i);
    let t = .5 * (c.x + c.y);
    let x = c.y - c.x;
    let p = root + h * (t * pole + .13 * x * width + .72 * t * (1. - t) * axis);
    let norm = rs_unit(axis + pole * (1.44 * t - .72) + .39 * x * width);
    return UnderstoryVertex(p, norm, vec2f(.5 + .5 * x, t), 2., .19 + .56 * us_random(key + 34u), .65 * tone_base + .35 * us_random(key + 53u));
}

fn rv_sample_bryo_site(idx: u32, layer: u32, local_i: u32) -> BryoSite {
    // Per-rock exact splits:
    //   star  (1536): rock1=576 [0..576),   rock2=448 [576..1024), rock3=512 [1024..1536)
    //   bryo  (1024): rock1=320 [0..320),   rock2=384 [320..704),  rock3=320 [704..1024)
    //   fibre (1792): rock1=640 [0..640),   rock2=640 [640..1280), rock3=512 [1280..1792)
    var host = 0u; // 0=rock1 (id 6), 1=rock2 (id 7), 2=rock3 (id 8)
    if layer == 0u {
        host = select(select(0u, 1u, local_i >= 576u), 2u, local_i >= 1024u);
    } else if layer == 1u {
        host = select(select(0u, 1u, local_i >= 320u), 2u, local_i >= 704u);
    } else {
        host = select(select(0u, 1u, local_i >= 640u), 2u, local_i >= 1280u);
    }
    let support_id = 6u + host;
    let cam1_eye = vec3f(.68, .92, 2.05);
    var best = Record(vec4f(0.), vec4f(UP, 1.));
    var best_score = -1.;
    var best_size = 0.;
    var best_tone = .5;
    for (var j = 0u; j < 6u; j++) {
        let k = hash_u(0x91e10du + idx * 19u + j * 149u);
        let a = rnd(k + 1u);
        let b = rnd(k + 2u);
        var uv: vec2f;
        var min_ny = .12;
        if host == 0u {
            // rock 1 (chart 6, 0.83-1.44 m): u in [0.72, 0.96], v in [0.10, 0.44] (crown u~0.88)
            uv = vec2f(.72 + .24 * a, .10 + .34 * b);
            min_ny = .12;
        } else if host == 1u {
            // rock 2 (chart 7, 1.54-3.23 m): overhang face u in [0.80, 1.00], v in [0.42, 0.72] (v~0.58)
            uv = vec2f(.80 + .20 * a, .42 + .30 * b);
            min_ny = -.35; // allow pendent Isothecium drapes on overhanging flank!
        } else {
            // rock 3 (chart 8, 1.81-2.94 m): wrapped u in [0.75, 1.0) U [0.0, 0.50], v in [0.04, 0.48]
            uv = vec2f(fract(.75 + .75 * a), .04 + .44 * b);
            min_ny = .15;
        }
        let r = support(support_id, uv);
        let n = unit(r.n.xyz);
        if r.p.y < .02 || n.y < min_ny { continue; }
        // Ignore Rest.w drop on overhanging rock 2; use colony noise modulated by Rest.w elsewhere.
        let colony = grain3(8.2 * r.p.xyz);
        let h = select(max(.22, r.p.w) * (.55 + .45 * colony), .42 + .58 * colony, host == 1u);
        let rim = 1. - abs(dot(n, unit(cam1_eye - r.p.xyz)));
        let score = h * (.40 + 1.55 * rim);
        if score > best_score {
            best = r;
            best_score = score;
            // Tighter scale on ultra-near rock 1 (0.83 m) so silhouettes read as lush mm velvet.
            let dist_scale = select(select(.82, 1.08, host == 1u), 1.00, host == 2u);
            let base_sz = select(select(.011 + .018 * rnd(k + 7u), .016 + .026 * rnd(k + 7u), layer == 1u),
                                 .006 + .011 * rnd(k + 7u), layer == 2u);
            best_size = base_sz * dist_scale * sqrt(max(.2, h));
            best_tone = saturate(.32 + .68 * grain3(19.3 * r.p.xyz));
        }
    }
    if best_score < 0. { return BryoSite(vec4f(0.), vec4f(UP, 0.)); }
    let bn = unit(best.n.xyz);
    return BryoSite(vec4f(best.p.xyz - .0014 * bn, best_size), vec4f(bn, best_tone));
}

@compute @workgroup_size(64) fn bryo_bake_cs(@builtin(global_invocation_id) gid: vec3u) {
    let idx = gid.x;
    if idx >= RV_BRYO_TOTAL_N { return; }
    if idx < RV_BRYO_STAR_N {
        BryoOut[idx] = rv_sample_bryo_site(idx, 0u, idx);
    } else if idx < RV_BRYO_STAR_N + RV_BRYO_TUFT_N {
        BryoOut[idx] = rv_sample_bryo_site(idx, 1u, idx - RV_BRYO_STAR_N);
    } else {
        BryoOut[idx] = rv_sample_bryo_site(idx, 2u, idx - RV_BRYO_STAR_N - RV_BRYO_TUFT_N);
    }
}

struct BryoV {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) n: vec3f,
    @location(2) uv: vec2f,
    @location(3) attr: vec3f, // (kind, age, tone)
    @location(4) root_y: f32,
}

@vertex fn bryo_vs(@builtin(vertex_index) i: u32) -> BryoV {
    var site: BryoSite;
    var v: UnderstoryVertex;
    if i < RV_BRYO_TUFT_V0 {
        let j = i / US_STAR_VERTICES;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), UP, vec2f(0.), vec3f(0.), 0.); }
        v = star_moss_vertex(i % US_STAR_VERTICES, 0x31a5b9u + j * 557u, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, site.n_tone.w);
    } else if i < RV_BRYO_FIBRE_V0 {
        let li = i - RV_BRYO_TUFT_V0;
        let j = RV_BRYO_STAR_N + li / US_BRYOPHYTE_VERTICES;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), UP, vec2f(0.), vec3f(0.), 0.); }
        v = bryophyte_vertex(li % US_BRYOPHYTE_VERTICES, 0x62b4d1u + j * 557u, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, rav_time());
    } else {
        let li = i - RV_BRYO_FIBRE_V0;
        let j = RV_BRYO_STAR_N + RV_BRYO_TUFT_N + li / 18u;
        site = BryoRead[j];
        if site.pos_size.w <= 0. { return BryoV(vec4f(2., 2., 2., 1.), vec3f(0.), UP, vec2f(0.), vec3f(0.), 0.); }
        v = rv_bryo_fibre_vertex(li % 18u, 0x8f19c3u + j * 557u, site.pos_size.xyz, site.n_tone.xyz, site.pos_size.w, site.n_tone.w);
    }
    let c = rav_camera();
    var shown = v.p;
    // Match solid_vs (ravine_gorge.wgsl:236) so tufts stay rooted to curved/refracted rocks!
    shown.y = sr_apparent_lift_y(c.eye.y, v.p.y, distance(c.eye.xz, v.p.xz));
    return BryoV(rav_project(c, shown), v.p, v.n, v.uv, vec3f(v.kind, v.age, v.tone), site.pos_size.y);
}

@fragment fn bryo_fs(f: BryoV) -> @location(0) vec4f {
    // Unconditional derivative evaluation BEFORE branching (understory.wgsl contract).
    let fp = max(fwidth(f.uv.y), .22 * fwidth(f.uv.x));
    let c = rav_camera();
    let v = unit(c.eye - f.p);
    let n_raw = unit(f.n);
    let underside = dot(n_raw, v) < 0.;
    let n = select(n_raw, -n_raw, underside);
    let kind = f.attr.x;
    let age = f.attr.y;
    let tone = f.attr.z;
    let leaf = understory_leaf(f.uv, kind, age, tone, fp, underside);

    // Ectohydric hydration + olive-amber AO (replaces ravine_common.wgsl's blue-cyan moss_tint!)
    let wet = saturate((1. - smoothstep(.04, .26, f.root_y)) + .45 * bell(distance(f.p, plunge()) / 2.4));
    let opening = smoothstep(.041, .984, f.uv.y);
    let ao = mix(.261, 1., opening) * (.746 + .254 * tone);
    let shift = mix(vec3f(.713, .51, .31), vec3f(1.06, .855, .48), tone);
    let ripe = smoothstep(.53, .94, age - .221 * tone) * f32(u32(round(kind)) == 2u);
    let warm = mix(vec3f(.062, .028, .008), vec3f(.196, .109, .024), opening);
    let dry_rgb = mix(leaf.albedo * shift * (.439 + .542 * opening + .204 * leaf.vein), warm, .74 * ripe);
    let albedo = mix(dry_rgb, dry_rgb * vec3f(.62, .74, .64), wet);
    let rough = mix(leaf.rough, .28, wet);
    let coat = mix(.05, .22, wet) * opening;

    let vis = rav_vis(f.p, select(-n, n, dot(n, SUN) > 0.));
    let sun = SOLAR * vis;
    let ga = cg_sample(Bounce, Opening, Linear, f.p + .018 * n, n);
    let gb = cg_sample(Bounce, Opening, Linear, f.p - .018 * n, -n);
    let front_l = RS_PI * gorge_light(ga, n) + sun * max(0., dot(n, SUN));
    let back_l = RS_PI * gorge_light(gb, -n) + sun * max(0., -dot(n, SUN));
    let trans = leaf.transmission * (.371 + .612 * opening);
    let spec = sun * min(.22, gf_ggx_spec(n, v, SUN, max(.22, rough), mix(.024, .036, coat))) * opening;
    let rim = pow(1. - saturate(dot(v, n)), 3.2) * coat;
    let lit = (albedo * front_l + trans * back_l) * (ao / RS_PI) + spec + SKY * (ga.opening * rim * .16);
    return vec4f(lit, distance(c.eye, f.p));
}
```

---

## 6. Verification Checklist (When Implemented in Wave 3)
1. **Static & Determinism Gate:** `0 LOC` diff in `crates/`; `0` `var<workgroup>` hits; two runs with identical `anim`/`cam` produce bit-identical `BryoSites` and RGBA hashes (`det: true`).
2. **Perf Gate:** GPU timestamp diff of `bryophyte_pass` (`on load` `bake_bryo` excluded from steady frame) must be **`≤ +0.6 ms` RTX 4080S / `≤ +1.8 ms` M4**; zero delta on `shadow_*` passes.
3. **Visual Gate:**
   - `ns_v7_cam0.png`: foreground boulder silhouettes (`id=0,1,2,3`), nurse log ridge (`k=6`), and damp shrine stone base (`k=7`) break up with fuzzy olive-amber velvet + occasional amber fruiting capsules — zero painted bowling-ball edges.
   - `ravine_loft_cam1.png`: dense near-field rosettes rooted cleanly on **`rock 1` crown (`u≈0.88`)**, hanging *Isothecium* drapes on **`rock 2` overhanging face (`v≈0.58`)**, and full upper-hemisphere tufts on **`rock 3`** — zero floating tufts (`sr_apparent_lift_y` matched).
