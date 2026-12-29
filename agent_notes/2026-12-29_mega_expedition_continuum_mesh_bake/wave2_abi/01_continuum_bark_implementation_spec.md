# Wave 2 Implementation Spec: Scalable Continuum Bark Bank & Old-Growth Redwood / Cedar Architecture (`North Shore v7 → v8`)

**Author:** Neon-6 — Continuum Bark & Redwood Architecture Lead (Wave 1B)  
**Target:** Upgrade [`scenes/north_shore_v7/`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft) trees from flat/stretched clay (`7.6/10` scene, terrible trunks) to **`9.0/10` photographic Coast Redwood (*Sequoia sempervirens*) & Western Red Cedar (*Thuja plicata*)**.  
**Synthesized From:** [`05_audit_bark_wood_stdlib.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/05_audit_bark_wood_stdlib.md), [`11_forensics_ns_trees.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/11_forensics_ns_trees.md), [`02_north_shore_bark_art_brief.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_neon/02_north_shore_bark_art_brief.md), [`01_pnw_redwood_bark_case_study.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/refs/01_pnw_redwood_bark_case_study.md), and Challenger Gate G1.2 constraints ([`04_challenger_beat1_verdict.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_neon/04_challenger_beat1_verdict.md)).

---

## 0. Non-Negotiable Architecture & Budget Contract

| Invariant | Hard Requirement | This Spec's Guarantee |
|---|---|---|
| **Rust Core (`crates/`)** | **`0 LOC` edited** | 100% `stdlib/` + `scenes/` `.wgsl`/`.loft` |
| **Determinism & Shmem** | **`100% det: true`, `0 B` workgroup shmem, `0` atomics, `0` holes** | Pure `on load` deterministic dispatches; zero atomics; zero `workgroup` vars |
| **Fragment Pass Budget (M4 Metal)** | `terrain_pass` delta `<= +2.0 ms`, frame p95 `<= 12.0 ms` | Pre-baked `on load` periodic `BarkBank` cuts runtime cost from `8` trilinear taps + `45 exp()` down to **`2` bank taps + `O(1)` wound/moss** (`~0.4–0.7 ms` est.) |
| **Total Scene VRAM (`1280×720`)** | `<= 75.0 MiB` on M4 Hero (`512²` / `512×256` scalable to `1024²` Ultra) | Single-table in-place mip bank (`0 B` scratch); exact reclaim ledger in §1.3 |
| **Storage Bindings / Stage** | `<= 3` (well below WebGPU min `8`) | `+1` read-only storage buffer (`@group(1) @binding(2)`) in `terrain_pass` & `botany_pass` |
| **Zero Symbol Collisions** | Clean `use wgsl` compilation | `continuum_bark_bank_bake.wgsl` (`on load`) isolates `bark_wood_study.wgsl` + `noise/*`; `world_passes.wgsl` imports only lean `continuum_bark_bank.wgsl` (~150 LOC) |

---

## 1. Scalable `512² / 1024²` Linear-Moment Bark Bank ABI

### 1.1 Why Pre-Baked Periodic `BarkBank` Beats Both `hp_bark` and Raw Per-Pixel `continuum_bark`
- **Why old `hp_bark` failed:** 13 lines of 256² value noise, 2:1 unscaled `hp_delta` vertical slope error, sub-texel aliased `hp_strip(62)`, monochrome chocolate ramp, `116×` verbatim repeats on hero `id=0`.
- **Why naive raw `continuum_bark.wgsl` fails M4 budget:** Runs a `3×3` nested `bark_furrows()` loop (`~45 exp()` + cubic forks) plus `4`-patch × `2`-bank `study_patch` (`8` trilinear lookups = `64` software half-float unpacks) **per fragment**, AND pulls ~1,400 LOC (including dead `hand_lens` → `study_native_texel`) into `terrain_pass`.
- **This Architecture (`continuum_bark_bank.wgsl` + `continuum_bark_bank_bake.wgsl`):**
  - Runs **`old_growth_cedar_bark_face` + periodic `bark_furrows` ONCE `on load`** into a single periodic `D × D` (`D ∈ {512, 1024}`) linear-moment `ContinuumRow` storage pyramid (`BarkBank`), then runs cascaded `2×2` linear box reductions (`mip 1 .. log2(D)`) **in-place** inside `BarkBank` with **zero scratch targets** and **zero per-frame bake/classify overhead**.
  - Preserves **100% of `ContinuumTexel`'s exact 3-plane linear moments**: linear albedo, `opening`, physical slope `(mu_u, mu_v)` in **m/m**, physical `height_m`, linear `r⁴`, full 2×2 second-moment matrix `(M_uu, M_uv, M_vv)`, and `shoulder` (weathered silver-rind mask).

### 1.2 Exact Scalable Memory Layout (`ContinuumRow` = 20 Bytes/Texel)

Reuses [`stdlib/materials/continuum.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum.wgsl) `ContinuumRow { w0, w1, w2, w3, w4 }` packing verbatim:

| Word | Packing | Linear-Averaged Channels | Physical Units / Range |
|---|---|---|---|
| `w0` | `pack4x8unorm` | `rgb = (albedo - 0.25) / GAIN` (centered signed residual, `GAIN = 0.50`), `a = opening` | Albedo linear `[0, 0.75]`, `opening ∈ [0, 1]` |
| `w1` | `continuum_pack_half2` | `(mu_u, mu_v)` — first-moment physical height slope `(∂h/∂u, ∂h/∂v)` | **metres / metre** |
| `w2` | `continuum_pack_half2` | `(height_m, r4)` — physical relief height + base 4th-power roughness `r₀⁴ + jet.w` | `height_m` in **m**, `r4 ∈ [0, 1]` |
| `w3` | `continuum_pack_half2` | `(M_uu, M_uv)` — exact linear 2nd-moment `E[s_u²]`, `E[s_u s_v]` | **(m/m)²** |
| `w4` | `continuum_pack_half2` | `(M_vv, shoulder)` — exact `E[s_v²]` + oxidized silver-rind exposure mask | `(m/m)²`, `shoulder ∈ [0, 1]` |

**Single-Constant Scaling (`BARK_DIM` in `stdlib/materials/continuum_bark_bank.wgsl`):**
$$\text{BARK\_ROWS}(D) = \frac{4 D^2 - 1}{3}, \qquad \text{bark\_mip\_offset}(m) = \frac{4\big(D^2 - (D \gg m)^2\big)}{3}$$

| Tier Profile | `BARK_DIM` | Tile Span (`BARK_SPAN_M`) | Level-0 Texel Pitch | Mips | `table(BarkBank)` Capacity | `BarkBank` VRAM | Deposit Dispatch (`8×8`) |
|---|---:|---|---|---:|---:|---:|---|
| **M4 Hero (Default)** | **`512u`** | `vec2f(1.024, 1.024)` m | **`2.0 mm × 2.0 mm`** | `10` (`0..9`) | **`349,525`** rows | **`6.67 MiB`** | `v3(64, 64, 1)` |
| **Ultra / Cinema / RTX** | **`1024u`** | `vec2f(1.024, 1.024)` m | **`1.0 mm × 1.0 mm`** | `11` (`0..10`) | **`1,398,101`** rows | **`26.67 MiB`** | `v3(128, 128, 1)` |
| **Strict-75-MiB Fallback** *(if Granite hasn't retired `hp_karst` yet)* | `512×256` *(rect)* | `vec2f(0.512, 1.024)` m | `1.0 mm × 4.0 mm` | `10` (`512×256→1×1`) | `174,763` rows | **`3.33 MiB`** | `v3(64, 32, 1)` |

### 1.3 Honest VRAM Accounting (`<= 75.0 MiB` on M4 Hero)

| Item | Delta (MiB) | Notes |
|---|---:|---|
| `north_shore_v7` Verified Baseline | `73.19` | `1.81 MiB` headroom to `75.0 MiB` |
| Upgrade `Rest` (`512×232 → 512×336 rgba32f`, §3.1) | `+0.81` | `96×48` hero trunks + `48×20` cedars + `48×32` log |
| Upgrade `Flora` (`+720` quads for 6-sided primary limbs, §5.3) | `+0.09` | `126,792 → 129,672` `FloraRow` (`32 B` each) |
| Retire `hp_bark` (`kind == 1u`) from `Raw`/`Pigment`/`Relief` | `-2.16` | `Raw: 1280→1024`, `Pigment/Relief: 2000→1600` (4 active pages in NS) |
| Add `BarkBank` (`512²`, `349,525 × 20 B`, **0 scratch**) | `+6.67` | **Standalone total = `78.60 MiB`**; drops to **`74.44 MiB` (`<= 75.0 MiB`)** once Wave 3 Granite retires `hp_karst` (`-2.16 MiB`) and shares/drops `Raw` (`-2.00 MiB`). For standalone 1-factor Gate G1.2 testing before Granite merges, test `512×256` (`3.33 MiB` → **`75.26 MiB`**, or `74.4 MiB` with `SunShadow 1536→1408` or `Air` reuse) AND record `512²` directly. |

### 1.4 Exact Periodic `on load` Baking Algorithm (`stdlib/materials/continuum_bark_bank_bake.wgsl`)

New file `stdlib/materials/continuum_bark_bank_bake.wgsl` (`//@import`s: `continuum.wgsl`, `noise/value3.wgsl`, `noise/grad_deriv.wgsl`, `noise/ridged_spectra.wgsl`, `textures/micro_filter.wgsl`, `textures/micro_atoms.wgsl`, `materials/dfg_lut.wgsl`, `materials/openpbr.wgsl`, `materials/micro_surface.wgsl`, `textures/study_observation.wgsl`, `textures/bark_wood_study.wgsl`, `materials/bark_observation.wgsl`, `materials/continuum_bark.wgsl`):

```wgsl
@group(2) @binding(0) var<storage, read_write> BarkBankOut: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return BarkBankOut[i]; }

const BARK_DIM: u32 = 512u;              // Flip to 1024u for Ultra/Cinema tier
const BARK_SPAN_M: f32 = 1.024;          // 1.024 m x 1.024 m periodic tile (2.0 mm @ 512, 1.0 mm @ 1024)
const BARK_GAIN: f32 = 0.50;
const BARK_SEED: u32 = 17u;              // Never 1u

fn bark_mip_offset(mip: u32) -> u32 {
    let dim = BARK_DIM >> mip;
    return (BARK_DIM * BARK_DIM - dim * dim) * 4u / 3u;
}
```

1. **Moss-Free, Color-Calibrated Periodic Donor Observation (`bark_periodic_donor(uv_m, pitch)`):**
   - `old_growth_cedar_bark_face` ([`bark_wood_study.wgsl:60-115`](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl#L60-L115)) is open-sheet (non-periodic) and bakes a hardcoded crevice moss tint at line `107`.
   - In `bark_deposit_cs`:
     - Compute `uv = (vec2f(gid.xy) + 0.5) / f32(BARK_DIM)` and centered metric `q = (uv - 0.5) * BARK_SPAN_M`.
     - **Torus-periodic `2×2` seam blend (`16%` edge margin):**
       ```wgsl
       let w = 0.5 * smoothstep(vec2f(0.34), vec2f(0.50), abs(uv - 0.5));
       let dir = sign(uv - 0.5);
       ```
       For each of the up-to-4 nonzero weights `(side.x, side.y) ∈ {0,1}²`, evaluate `study_bark_texel(q - vec2f(side) * dir * BARK_SPAN_M, pitch, 0u)` and accumulate **linearly** into `StudyObservation` + linear second-moment accumulator `M_donor += alpha * (obs.slope.xxy * obs.slope.xyy)`.
     - **Strip baked green moss bias** from donor color before layer synthesis (or add an explicit `bark_cedar_clean_texel` wrapper matching `old_growth_cedar_bark_face` with line 107 moss weight = `0.0` so **100% of moss is ecologically placed in `solid_fs`**).
2. **Overlay Exact Doubly-Periodic `bark_furrows` (`on load`):**
   - Call a doubly-periodic variant `bark_furrows_periodic(uv * BARK_SPAN_M, vec2f(BARK_SPAN_M), pitch, BARK_SEED, 1.0)` wrapping **both** `key.x` (by `count_x = 9`, `pitch_x = 1.024 / 9 = 0.1138 m`) and `key.y` (by `count_y = 5`, `rise_y = 1.024 / 5 = 0.2048 m`) via `bark_wrap`!
   - Preserves `continuum_bark.wgsl`'s signature **asymmetric curled lip (`hand` side) + sheer drop to bast + tangent cubic secondary forks**!
3. **CRITICAL Color Calibration (Fixing the [`continuum_bark.wgsl:236`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.wgsl#L236) Pinkish-Mauve Bug!):**
   - Replace `fiber * vec3f(0.48, 0.34, 0.35)` (`B > G` mauve shift under cool `NS_SKY_COL = (0.68, 0.83, 1.02)`) with **calibrated PNW Redwood / Western Red Cedar linear albedos**:
     ```wgsl
     let fiber = max(vec3f(0.01), obs.color);                               // donor linear fiber
     let weather = bark_field(uv * BARK_SPAN_M, BARK_SPAN_M, vec2f(0.041, 0.092), BARK_SEED ^ 0x63d83595u).x;
     let flakes  = bark_field(uv * BARK_SPAN_M, BARK_SPAN_M, vec2f(0.014, 0.047), BARK_SEED ^ 0x395ba493u);
     let opening = saturate(f.opening);
     let shoulder = saturate(f.shoulder * (1.0 - 0.72 * opening));
     let exposed = smoothstep(0.10, 0.62, shoulder * (0.55 + 0.72 * weather + 0.21 * flakes.x));
     let recess  = smoothstep(0.10, 0.78, opening);

     // Physically calibrated linear RGB targets (zero mauve, zero baked directional shadow):
     let bast  = mix(vec3f(0.135, 0.052, 0.022), vec3f(0.245, 0.098, 0.041), saturate(dot(fiber, vec3f(2.4, 1.4, 0.6)) * mix(0.75, 1.15, weather)));
     let rind  = mix(vec3f(0.165, 0.162, 0.156), vec3f(0.265, 0.262, 0.254), saturate(0.42 + 0.45 * weather + 0.28 * fiber.r));
     let split = mix(vec3f(0.018, 0.008, 0.005), vec3f(0.044, 0.015, 0.009), weather);
     let fray  = smoothstep(0.35, 0.65, exposed) * (1.0 - smoothstep(0.65, 0.90, exposed));
     let layers = mix(bast, rind, exposed) * (1.0 + 0.18 * (flakes.x - 0.5)) + vec3f(0.045, 0.030, 0.016) * fray;
     let albedo = mix(layers, split, recess);
     ```
4. **Exact Linear-Moment Assembly Before Packing Level 0:**
   ```wgsl
   let slope = 0.84 * obs.slope + f.slope + 0.0035 * flakes.yz;
   // Include sub-texel donor covariance (M_donor - obs.slope^T obs.slope) plus combined total slope^T slope!
   let cov_donor = max(vec3f(0.0), M_donor - obs.slope.xxy * obs.slope.xyy);
   let second = slope.xxy * slope.xyy + (0.84 * 0.84) * cov_donor;
   let height_m = 0.84 * obs.height_m + f.height + 0.0035 * (flakes.x - 0.5);
   let r_base = clamp(pow(max(obs.r4, 1e-5), 0.25) + 0.04 + 0.06 * exposed - 0.06 * recess, 0.68, 0.96);
   let texel = ContinuumTexel(
       vec4f(albedo - 0.25, opening),
       vec4f(slope, height_m, pow(r_base, 4.0)),
       vec4f(second, exposed),
   );
   BarkBankOut[gid.y * BARK_DIM + gid.x] = continuum_pack_texel(texel, BARK_GAIN);
   ```
5. **Cascaded `on load` Mip Reduction (`bark_mip_1 .. bark_mip_9` for `512²`, `+ bark_mip_10` for `1024²`):**
   - One shared helper `fn bark_reduce_level(gid: u32, dst: u32)` with `@workgroup_size(64)`:
     ```wgsl
     fn bark_reduce_level(gid: u32, dst: u32) {
         let side = BARK_DIM >> dst;
         if gid >= side * side { return; }
         let x = gid % side; let y = gid / side;
         let src_side = side << 1u;
         let src0 = bark_mip_offset(dst - 1u) + (2u * y) * src_side + (2u * x);
         let a = continuum_unpack_texel(BarkBankOut[src0], BARK_GAIN);
         let b = continuum_unpack_texel(BarkBankOut[src0 + 1u], BARK_GAIN);
         let c = continuum_unpack_texel(BarkBankOut[src0 + src_side], BARK_GAIN);
         let d = continuum_unpack_texel(BarkBankOut[src0 + src_side + 1u], BARK_GAIN);
         let mean = ContinuumTexel(
             0.25 * (a.pigment_phase + b.pigment_phase + c.pigment_phase + d.pigment_phase),
             0.25 * (a.slope_height_r4 + b.slope_height_r4 + c.slope_height_r4 + d.slope_height_r4),
             0.25 * (a.second_mask + b.second_mask + c.second_mask + d.second_mask),
         );
         BarkBankOut[bark_mip_offset(dst) + gid] = continuum_pack_texel(mean, BARK_GAIN);
     }
     ```
   - Exposed as 1-line `@compute @workgroup_size(64) fn bark_mip_1(...)` .. `fn bark_mip_9(...)` (and `bark_mip_10` for `1024²`) — zero template substitution needed in `north_shore_v7.loft`, `0 B` shmem, `0` atomics, `100% det: true`!

### 1.5 Lean Runtime Consumer (`stdlib/materials/continuum_bark_bank.wgsl`, ~150 LOC)

Imported by `world_passes.wgsl` (via `site_common.wgsl`) with **zero `bark_wood_study.wgsl` / `micro_atoms.wgsl` bloat**:
- Declares `@group(1) @binding(2) var<storage, read> BarkBankRead: array<ContinuumRow>;`.
- Provides `bark_bank_sample_trilinear(uv, lod)` using `bark_mip_offset(mip)` and wrapped power-of-two `& (dim - 1u)`.
- Provides **2-Tap Stochastic Untiled + Anisotropic Lookup (`bark_bank_sample(uv_m, period_m, fp_du, fp_dv, j, seed)`)**:
  - Computes exact anisotropic chart footprint singular values `(major, minor)` from `(j * fp_du, j * fp_dv)` via `continuum_major_axis`.
  - Sets `lod = log2(max(1.0, minor / (BARK_SPAN_M / f32(BARK_DIM))))` and takes **2 taps along the major axis** when `major / max(minor, 1e-6) > 1.5` (eliminating oblique grazing smear!), OR 2 overlapping axial stochastic phase-shifted cells (`rise = 1.024 m`, hashed per `(tree_seed, row)`) so **zero `1.024 m` vertical tile repeat ever appears on 19 m trunks**!
  - Pulls linear moments through the exact total Jacobian `j = cambium_j * metric_j`: `continuum_pullback(t, j)` → `continuum_reconstruct_moments(t)` + `continuum_aniso_roughness(t, m, vec3f(0))`!
- Overlays **`O(1)` runtime macro features** (zero `3×3` furrow loops!):
  1. `bark_wound()` (1 cell check!) for oblique healed branch scars + callus rolls (`growth.z = 0.50` hero redwoods, `0.30` cedars).
  2. **2 curated hero healed-knot whorls** on foreground trunks (`id == 0u` at `h ≈ 1.90 m, a ≈ 0.35`, `id == 16u` at `h ≈ 2.20 m, a ≈ -1.95`) — almond callus ridge deflecting cambium around a dark dead-wood eye `(0.032, 0.015, 0.008)`.
  3. **Species tone modulation** (`redwood` `k == 4u` vs `cedar` `k == 5u` vs `sloughing nurse log` `k == 6u`).
  4. **Ecological crevice moss, crustose lichen & capillary damp skirt** (detailed in §3.4).

---

## 2. Fixing `2π*r` Circumferential UV Distortion, Taper/Flare Stretch & Cap Pinches

Fixes **all 7 UV/coordinate bugs** cataloged in [`11_forensics_ns_trees.md` §1](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/11_forensics_ns_trees.md):

### 2.1 `SolidV` Extension (`scenes/north_shore_v7/world_passes.wgsl:330-360`)
Add one free interpolant `@location(6) metric: vec4f` to `SolidV`:
- `metric.x = period_m`: exact continuous basal circumference `RS_TAU * r_base` (**deletes** `uv.x *= .512 * max(1., round(RS_TAU * radius / .512))` at line `353`!).
- `metric.y = u_per_m`: exact local circumference stretch ratio `r_base / max(0.04, r_local)` where `r_local` is the **actual displaced vertex radial distance** `length(p - axis_pt)`!
  - At flared root buttress (`r_local ≈ 1.8 * r_base`): `u_per_m ≈ 0.55` → pulls bark plates wider in chart space, **eliminating `2×` horizontal buttress stretch**.
  - Near tapered crown (`r_local ≈ 0.25 * r_base`): `u_per_m ≈ 4.0` → keeps bark slopes & footprints metric without compressing/sliding furrow columns.
- `metric.z = h_actual`: actual rest height `p.y - tree.base.y` (or exact bowed arc length for `k == 6u`), **fixing `id == 5u` snag rim's `±0.74 m` UV shear** (`world_passes.wgsl:111,350`).
- `metric.w = cap_mask`: `1.0` on cap-fan vertices (`row == g.w` in `solid_index`), `0.0` on trunk/log cylinder walls.

### 2.2 Fallen Nurse Log (`k == 6u`) Exact Bowed Arc Length & Taper (`world_passes.wgsl:342-355`)
- Replace `uv.y *= distance(LOG_START, LOG_END)` and hardcoded `radius = 0.25` with 4-point Simpson arc-length integration of `length(LOG_END - LOG_START + RS_PI * cos(RS_PI * t) * LOG_BOW)` over `[0, uv.y]`, `r_base = 0.245`, and `r_local = length(p - log_axis(m.uv.y))`.

### 2.3 Uniform Control Flow for `dpdx`/`dpdy` & Tangent Frame (`world_passes.wgsl:489-505`)
- At the **very top of `solid_fs`** (before `if f.key.x == 10u` and before `substrate()`):
  ```wgsl
  let n_raw = rs_unit(f.n);
  let fp_mat = continuum_fp_from_grad(dpdx(p), dpdy(p), n_raw);
  ```
- Inside `substrate()` for `k >= 4u && k <= 6u`:
  - **Cap-pole guard (fixes `u=0` radial pinch + `cross(ax, n) == 0` NaN on snag `id=5` and log `k=6` ends):**
    ```wgsl
    let ax = rs_unit(f.axis);
    let cap_w = max(smoothstep(0.5, 0.9, f.metric.w), smoothstep(0.70, 0.92, abs(dot(n, ax))));
    if cap_w > 0.5 {
        return bark_end_grain_sample(f.p, n, ax, f.key, fp);  // concentric heartwood/sapwood rings + radial checks
    }
    let tu = rs_unit(cross(ax, n));   // +du winding verified against rest_cs sign_v=+1
    let tv = rs_unit(cross(n, tu));
    let chart = BarkChart(vec2f(f.uv.x, f.metric.z), f.metric.x, mat3x3f(tu, tv, n), f.metric.y);
    ```

---

## 3. Trunk Geometry Upgrade (`96×48` Hero Flutes, Buttresses, Creases, Knots & Moss)

### 3.1 Exact `CHARTS` & `Rest` Texture Layout (`site_common.wgsl:193-199`, `north_shore_v7.loft:14,34,53,62`)

Upgrades `k=4u` (`72×20 → 96×48`), `k=5u` (`24×10 → 48×20`), and `k=6u` (`24×24 → 48×32`) — **exact verified offsets to the single vertex:**

```wgsl
// (record_start, pair_start, sectors=g.z, side_bands=g.w)
const CHARTS = array(
    vec4u(0,     0,     128, 192), // k=0 ground (24,897 rec / 24,576 pairs)
    vec4u(24897, 24576,  32,  19), // k=1 hero boulders ×6
    vec4u(29253, 28416,  16,  11), // k=2 mid boulders ×12
    vec4u(32109, 30720,  10,   7), // k=3 cobbles ×96
    vec4u(42669, 38400,  96,  48), // k=4 hero Redwoods ×4 (+13,072 rec / +12,768 pairs)
    vec4u(62457, 57216,  48,  20), // k=5 secondary Cedars ×16 (+12,832 rec / +11,904 pairs)
    vec4u(80489, 73344,  48,  32), // k=6 fallen nurse log ×1 (+1,040 rec / +984 pairs)
    vec4u(82204, 74928,  64,  18), // k=7 lantern pedestal ×1
    vec4u(83569, 76144,  64,  18), // k=8 lantern roof ×1
    vec4u(84934, 77360,  12,   8), // k=9 lantern posts ×4
    vec4u(85506, 77792,  20,  11), // k=10 flame ×1
);
```

- **Total records:** `85,800` → `target Rest: rgba32f 512x336` (`+0.81 MiB`), `dispatch(s::rest_cs, v3(32, 42, 1))`, guard `if i < 85800u` in `rest_cs` (`world_passes.wgsl:200`).
- **Draw counts (`north_shore_v7.loft`):**
  - `shadow_terrain`: `vertices: 466752` (`77,792 × 6`)
  - `terrain_pass`: `vertices: 468192` (`78,032 × 6`)

### 3.2 Nyquist-Safe Anastomosing Hero Redwood Flutes & Flared Buttresses (`stdlib/botany/trunk_relief.wgsl`)

Add `redwood_fluted_bark_displacement(angle_rad: f32, height_m: f32, radius_m: f32, seed: u32) -> vec2f` (keeping `cedar_fluted_bark_displacement` backward-compatible for any external consumer):
- **Cubic basal clustering in `timber_node` (`k == 4u`):** `s = v * (0.14 + 0.86 * v * v)` → **`~14 cm` vertical spacing in the `0–4 m` camera zone** (vs `85 cm` previously!).
- **5–7 asymmetric root buttress lobes:**
  ```wgsl
  let n_lobes = mix(5.0, 7.0, step(0.5, rnd(seed + 19u)));
  let fold = 0.5 + 0.5 * cos(n_lobes * a + 1.15 * sin(2.0 * a + 2.1 * rnd(seed + 23u)) + 0.35 * sin(0.6 * h + a));
  let buttress = r * exp(-h / max(0.10, 2.10 * r)) * (0.10 + 0.48 * pow(fold, 2.5));
  ```
- **Flat-topped anastomosing plates + deep V-clefts (strictly `<= 22` cycles/rev vs `48`-cycle Nyquist on 96 sectors — kills the `79.7`-cycle Nyquist spike bug!):**
  ```wgsl
  let twist = (0.04 * select(-1.0, 1.0, (seed & 1u) != 0u)) * h;           // ±0.12 rad helical twist / 3 m
  let bands = clamp(round(24.0 * r), 10.0, 16.0);                         // 14–22 cm broad plates on r=0.50 m
  let phase = bands * (a + twist) + 1.35 * sin(3.0 * a + 0.24 * h) + 3.6 * drift;
  let fork  = smoothstep(0.38, 0.72, grain3(domain * 1.25 + 3.7));
  let seam  = min(abs(sin(0.5 * phase)), abs(sin(0.5 * phase - 1.12 * fork)));
  let plateau = smoothstep(0.20, 0.72, seam) - 0.5;                       // flat-topped fibrous ridge crown
  let v_cleft = 1.0 - smoothstep(0.06, 0.44, pow(seam, 0.55));            // sharp concave V-furrow
  // Band-limited to 2 octaves ONLY (<= 22 cyc/rev); micro plates live in BarkBank!
  let q = vec3f(0.45 * bands * ring, 0.85 * h) + 9.0 * rnd(seed + 57u);
  let wood = 0.68 * grain3(q) + 0.32 * grain3(1.92 * q + 2.7) - 0.5;
  let taper_fade = 1.0 - smoothstep(0.72, 0.98, h / max(1.0, 17.0));
  let relief = min(1.0, r / 0.29) * taper_fade * (0.045 * plateau + 0.032 * wood - 0.062 * v_cleft);
  return vec2f(buttress + relief, v_cleft);
  ```
- **Smooth taper radius floor (`world_passes.wgsl:109`):** Replace hard `max(0.18 * t.radius, ...)` with smooth attenuation of negative incisions (`let inc_cap = 0.45 * t.radius * (1.0 - 0.75 * s); raw.x = max(raw.x, -inc_cap);`) to eliminate C0 crease bands.
- **Secondary Cedars (`k == 5u`, `48×20`, Nyquist = `24`):** Cap vertex displacement to `<= 5u` basal buttress flutes + gentle `cos(6u + 0.18h)` (`0.025 * r`), and set `a.w = 1.0 - 0.22 * basal_crotch` (**deleting** the sinusoidal barber-pole `raw.y = 0.5 - 0.5 * cos(6u + 0.28h)` vertex cavity!).
- **Fallen Nurse Log (`k == 6u`, `48×32`):** Break distal cap (`v == 1.0`) into jagged longitudinal splinters (`let shard = 0.24 * cos(5.0 * a) + 0.14 * sin(11.0 * a) + 0.08 * cos(17.0 * a);` applied along `log_dir(1.0)`), removing the flat sausage cut!

### 3.3 Crisp Crease Normals (`world_passes.wgsl:204-215,357-358`)
- In `rest_cs`, for `k >= 4u && k <= 6u`, evaluate azimuthal tangent `du` using a **local quarter-sector finite difference** (`δa = 0.25 * RS_TAU / f32(g.z)`) directly via `timber_node(...)` instead of `xy±1` (`2×` grid span!) so sharp V-cleft shoulders stay crisp without smearing across adjacent plates.
- In `solid_vs`:
  - Blend `n = rs_unit(mix(n, facet_normal(i, p, n), 0.28));` on `k == 4u` to preserve sharp chiseled buttress crests.
  - On `id == 5u` snag splinter top (`xy.y >= g.w + 1`) and `k == 6u` fractured log end, use **`1.0 * facet_normal(i, p, n)`** (fixing the pillow-shaded inverted snag cone!).

### 3.4 Fragment-Level Ecological Furrow Moss, Lichen & Capillary Skirt (`solid_fs`)
Because `rest_cs:221` gates vertex moss on `normal.y > 0.0`, vertical trunks currently have **zero moss**. Move trunk moss into `solid_fs` inside the `k == 4..6` bark path (and set `retain = 0.0` for `k == 4u, 5u` in `rest_cs:216` while keeping `retain = 0.96` on dorsal fallen log `k == 6u`):
- Compute `h_ground = max(0.0, p.y - bed(p.xz).p.y)` and creek-facing humidity `humid = smoothstep(-0.2, 0.9, -dot(n.xz, rs_unit(vec3f(p.x - ns_creek_x(p.z), 0.0, 0.0)).xz))`:
  - **Basal moss collar (`h_ground < 1.8 m`):** `moss_env = 0.85 * exp(-0.55 * h_ground) * (0.45 + 0.55 * humid)`.
  - **Mid-trunk furrow-crevice moss (`1.8 m <= h_ground < 5.0 m`):** `moss_env = max(moss_env, 0.28 * humid * (1.0 - smoothstep(3.5, 5.5, h_ground)))`.
  - **Crevice gating:** `moss_mask = moss_env * smoothstep(0.42, 0.78, pocket) * smoothstep(0.14, 0.54, opening + 0.37 * damp + 0.25 * f.mask.y_cleft)`. Color: `(0.034, 0.064, 0.019)` – `(0.072, 0.104, 0.028)`, `rough = 0.89`.
  - **Capillary damp skirt (`h_ground < 0.45 m`):** Irregular noisy front `cap_front = 1.0 - smoothstep(0.12, 0.45, h_ground + 0.14 * (grain3(5.5 * p) - 0.5))`; darken albedo `* mix(1.0, 0.62, cap_front)`, reduce roughness `-0.14 * cap_front`.
  - **Crustose lichen flecks (`h_ground > 1.2 m`, dry upper rind `shoulder > 0.55`):** Sparse `3–8%` pale sage-ash `(0.195, 0.220, 0.165)`, `rough = 0.92`.
  - **Fallen log sloughing (`k == 6u`):** Sunlit upper strip (`n.y > 0.25 && grain3(1.8 * p) > 0.48`) transitions cleanly to bleached weathered split heartwood `(0.185, 0.168, 0.142)` with longitudinal drying checks.
- **Wet-shelf height remap:** Return `HpWorldSample.height = clamp(0.5 + bark.height_m * 16.0, 0.0, 1.0)` so `ri_wet_shelf` stays in `[0, 1]`.

---

## 4. Killing Triple-Counted Shadow AO (`0.0034` Bug!) & Flat Shaded Trunks

Fixes **all 5 shadow/lighting defects** from [`11_forensics_ns_trees.md` §5](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/11_forensics_ns_trees.md):

| # | Target File & Line | Exact Bug | Ready-to-Code Fix |
|---|---|---|---|
| **4.1** | `world_passes.wgsl:434,539` | Triple darkening: `hp_bark` furrow (`0.017` lum) × `mix(0.71, 1.09, f.mask.y)` × `m.ao (0.49)` × `f.mask.y (0.58)` = **`0.0034` (0.34% reflectance!)** | **Delete** `mix(0.71, 1.09, f.mask.y)` albedo multiply. Compute unified physical cavity AO **once** inside bark shading: `m.ao = mix(0.54, 1.0, (1.0 - 0.52 * opening) * mix(0.72, 1.0, f.mask.y))` and set `mat.ao = select(m.ao * f.mask.y, m.ao, k >= 4u && k <= 6u)` at line `539`! |
| **4.2** | `world_passes.wgsl:540,636` | `indirect(gi, p, n)` uses smooth geometric `n` → **every furrow & ridge gets identical flat ambient light in shadow!** | Keep geometric `n` for `cg_sample`, but evaluate `let n_ind = rs_unit(mix(n, m.n_shaded, 0.72));` and pass **`indirect(gi, p, n_ind)`** into `hp_lit` (and perturbed fiber normal into `indirect` in `leaf_fs:636`)! |
| **4.3** | `world_passes.wgsl:516,255,260` & `canopy_grid.wgsl:74-76` | Fluted trunks (`5–12 cm` crevices) self-sample `0.30 m` dark-brown interior voxels because `cg_sample` biases only `15 cm`. Also `donor()` projects log `t` on Z-only and checks `tree.base.xz` instead of `axis.xz`. | In `solid_fs:516`: `let gi_p = p + select(vec3f(0), 0.12 * n, k >= 4u && k <= 6u); let gi = cg_sample(Bounce, Opening, Linear, gi_p, n);` (total `27 cm` outward bias clears flute envelope). In `canopy_grid.wgsl:76`: soften `cg_sky` to `clamp(0.55 * g.opening + 0.85 * dot(n_unit, g.moment), 0.14 * g.opening, 1.0)`. In `donor()`: project log `t = saturate(dot(p - LOG_START, LOG_END - LOG_START) / dot(LOG_END - LOG_START, LOG_END - LOG_START))` and test `distance(p.xz, axis.xz)` for trunks. |
| **4.4** | `habitat_pages.wgsl:111` | Hard `step(0.0, dot(n_geo, l))` cuts sun abruptly on smooth cylinder silhouette — kills raking highlights on raised curled lamina. | Replace with soft micro-horizon terminator: `let sun = direct_rgb * smoothstep(-0.06, 0.10, dot(n_geo, l));` (keeps `dot(n_shaded, l)` gating inside `base`, zero light leaks!). |
| **4.5** | `habitat_pages.wgsl:116-118` | Dry path (`c == 0.0`) returns pure Lambertian `base + bounce` — zero grazing sky sheen on weathered silver-grey cellulose fibers. | Add energy-conserving rough-dielectric **cellulose grazing sky-sheen**: `let graz = pow(1.0 - wh_sat(dot(n_shaded, v)), 4.0); let dry_sheen = sky_rgb * (sky_open * m.ao * graz * 0.18 * (1.0 - wh_sat(wet_shelf.x)) * smoothstep(0.45, 0.90, m.rough));` and return `base + bounce + dry_sheen` (blended into `coated` when `c > 0`). |

---

## 5. Fixing Branch Collar Pinches, Welds, Hex Silhouettes & Branch Bark

Fixes **all branch/weld defects** in [`planting.wgsl`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl), [`rooted_sprays.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl), and [`world_passes.wgsl`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl):

1. **Inward-Normal Trunk Inset (`planting.wgsl:34`):**
   - Replace `skin.p - 1.18 * r * azimuth(a)` with **`skin.p - 1.15 * r * rs_unit(skin.n)`** so branches enter perpendicular to leaning, fluted trunk skins without rim poke-outs or gaps.
2. **Kill the 48% Diameter Pinch & Tangent Snap at `path == 1u, k == 0..1` (`planting.wgsl:45-61`):**
   - Keep `path == 1u, k == 0u` starting at the primary tip (`origin = f.root + primary`), with **smooth radius & C¹ tangent continuation**:
     ```wgsl
     let t = f32(k) / select(4.0, 6.0, path == 0u);
     let primary_end_axis = rs_unit(primary - 0.116 * length(primary) * RS_PI * RS_Y);
     let raw_axis = rs_unit(v + (0.116 * scale * RS_PI * cos(RS_PI * t)) * RS_Y);
     let axis = select(raw_axis, rs_unit(mix(primary_end_axis, raw_axis, smoothstep(0.0, 0.35, t))), path == 1u);
     let r_primary = f.radius * (1.0 - 0.42 * t) * (1.0 + 0.36 * pow(1.0 - smoothstep(0.0, 0.22, t), 2.0)); // flared trunk collar!
     let r_fork1   = mix(0.58 * f.radius, mix(collar, 0.008, t), smoothstep(0.0, 0.25, t));                  // ZERO 48% pinch!
     let r_fork2   = mix(collar, 0.008, t) * (1.0 + 0.25 * pow(1.0 - smoothstep(0.0, 0.22, t), 2.0));       // flared daughter collar!
     let radius    = select(select(r_fork1, r_fork2, path == 2u), r_primary, path == 0u);
     ```
3. **Upgrade Primary Limbs (`path == 0u`) from 4-Sided Squares to 6-Sided Hexagons (`rooted_sprays.wgsl:69-79`, `planting.wgsl:62-72`):**
   - Add `fn rs_limb_n(a: RsBranchEnd, b: RsBranchEnd, face: u32, sides: u32, corner: vec2f) -> RsPoint` in `stdlib/botany/rooted_sprays.wgsl` (using `rs_turn(seam, cross(seam, axis), RS_TAU * f32(k % sides) / f32(sides))`, keeping `rs_limb` untouched for backward compatibility!).
   - Use `sides = 6u` on `path == 0u` (`6 × 6 = 36` quads) and `sides = 4u` on daughters `path == 1u, 2u` (`16 + 16 = 32` quads) → **`68` quads/fork** (`60 × 68 = 4,080` limb quads, `+720` quads vs `3,360` = **`+92 KiB`** in `Flora`!). Update `plant()` pair offsets & `CEDAR/REDWOOD/SWORD/SALAL/TUFT` base quad indices by `+720u` (and `Flora` capacity `126,792 → 129,672`).
4. **Collar AO + Sub-Millimetre `attr.z` Quantization + Branch Bark Shading (`planting.wgsl:72`, `world_passes.wgsl:614,625-628`):**
   - Pack **real collar/crotch AO** into `attr.y = mix(0.36, 0.86, smoothstep(0.0, 0.28, t_local))` and pack **`r / 0.25`** (instead of `r / 2.5`) into `attr.z` → **`0.98 mm` resolution** (10× finer!).
   - In `leaf_fs` (`world_passes.wgsl:625-628`) for `organ == 14u` (limbs):
     - Unpack `r_local = 0.25 * f.attr.z`, re-orthogonalize `tu = rs_unit(cross(f.axis, n)); tv = cross(n, tu);`, evaluate `g = rs_bark_fibers(f.uv.x, 32.0 * f.uv.y, r_local, max(r_local, age), fp, key);`, apply `n = rs_unit(n - g.x * tu - g.y * tv);`, and **USE `g.z`** to blend weathered cedar-grey rind `(0.155, 0.148, 0.138)` vs cinnamon bast `(0.095, 0.045, 0.022)` instead of throwing `g.z` away into flat brown `species(default)`! Pass perturbed `n` into `indirect(...)`.

---

## 6. Exact File-by-File Wave 2 Execution Order & Verification Gates

| Step | File(s) | Exact Change |
|---:|---|---|
| **1** | `stdlib/materials/continuum_bark_bank.wgsl` *(new)* & `stdlib/materials/continuum_bark_bank_bake.wgsl` *(new)* | Implement scalable `BARK_DIM` (`512u`/`1024u`) linear-moment bank bake (`on load` deposit + `bark_mip_1..9/10`), calibrated PNW bast/rind/split/fray colors (mauve bug fixed), moss-free donor, and lean runtime `bark_bank_surface` (`2`-tap aniso/untiled + `O(1)` `bark_wound` + curated hero knots + ecological moss/lichen/capillary skirt + planar end-grain). |
| **2** | `stdlib/botany/trunk_relief.wgsl` & `stdlib/botany/rooted_sprays.wgsl` | Add Nyquist-safe `redwood_fluted_bark_displacement` (`<= 22` cyc/rev, 5–7 buttress lobes, flat-topped anastomosing plates, deep V-clefts) and `rs_limb_n` (additive, zero breaking changes). |
| **3** | `stdlib/materials/habitat_pages.wgsl` & `stdlib/lighting/canopy_grid.wgsl` | Soften `hp_lit` sun terminator (`smoothstep(-0.06, 0.10, dot(n_geo, l))`), add dry cellulose grazing sky-sheen, and add `0.14 * g.opening` sky floor in `cg_sky`. |
| **4** | `scenes/north_shore_v7/{north_shore_v7.loft,site_common.wgsl,world_passes.wgsl,planting.wgsl}` *(or `north_shore_v8/`)* | Wire `table(BarkBank)` + `on load` bake passes (`bark_deposit`, `bark_mip_1..9`); upgrade `CHARTS[4..6]` + `Rest: 512×336`; wire `@location(6) metric` continuous `2π*r` + `u_per_m` + `h_actual` + `cap_mask`; wire `bark_bank_surface` into `solid_fs`; apply §4 shadow AO/indirect fixes; apply §5 branch collar/hex/quantization/bark fixes. |

### Mandatory Wave 2 Verification Gates (All Must Pass)
1. **Static & Offline Contract (`loft check --offline --json` + `loft wgsl-check --forbid-holes`):** `0 LOC` in `crates/`, `100% det: true`, `0 B` shmem, `0` holes, `max storage/stage <= 3`, `0` duplicate symbols.
2. **Uncontended Metal Perf (`tools/gpu_lock.sh`, M4, `>= 60` frames, `contended=False`):** `terrain_pass` delta `<= +2.0 ms`, full frame p95 `<= 12.0 ms`, total VRAM `<= 75.0 MiB` (per §1.3).
3. **All-Camera Determinism:** Back-to-back bitwise identical SHA-256 across `cam0`, `cam1`, `cam2`.
4. **Visual Look Gates (`1280×720` + `220×220→512` native trunk/branch crops):**
   - Crisp **cool silver-grey curling outer rind shoulders** (`>= 30%` ridge area) contrasting **warm cinnamon-rust bast** (zero mauve shift, zero chocolate clay).
   - Zero `2π*r` circumferential stretch at root buttresses or upper taper; zero vertical seam; zero `1.024 m` tile repeat.
   - Readable furrow relief & silver grazing catchlight **inside shadow** (effective crevice reflectance `>= 0.04`, zero `0.0034` black crush).
   - Crisp 3D fluted silhouettes (`96×48`), visible flared buttresses, mossy vertical crevices (`h < 1.8 m` collar + mid-trunk clefts), `>= 1` visible healed knot whorl per foreground hero trunk, splintered sloughing nurse log, and zero pinched or square-edged branch collars.
