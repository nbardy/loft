# Helium-H09 — UV Multi-Bounce GI (`sekme`), Perfusion PDE (`kanH`) & Synthetic Strain (`kivrim`) Loft Spec

> **Date:** 2026-12-29 · **Lane:** Helium-H09 (READ-ONLY audit on code)  
> **Primary Sources Audited:**
> - `agent_notes/2026-12-28_nobody_deep_study/02_renderer_antiwax_lighting_and_cells.md`
> - `agent_notes/2026-12-28_nobody_deep_study/04_geometry_aging_physics_and_life.md`
> - `agent_notes/2026-12-28_nobody_deep_study/07_nobody_complete_technique_catalog.md`
> - Direct read-only verification in `/tmp/ediz_nobody_repo/src/{cizici/{sekme,topla,cikis,isinim,uvgecis,isin,yay,gorus,sigdir,temel}.wgsl,cizici/{agac,dikis,cizici}.ts,fizik/{harita,cikis}.wgsl,fizik/{kivrim,isikan,kur}.ts,yas/{yas,bicim}.ts,doku/deri.wgsl}`
>
> **Hard Loft Constraints Satisfied by Every Kernel Below:**
> - **`0 B` workgroup shared memory** (`var<workgroup>` count = `0`, zero `workgroupBarrier()`)
> - **`100% det: true`** (zero atomics, zero `sin()` hashes, explicit frame index, disjoint ping-pong read/write, IEEE-754 bitmask finite guard)
> - **`0` WGSL `override` declarations** (all 10 `override` constants from `fizik/cikis.wgsl` converted to uniform fields or `const`)
> - **`0 LOC` in `crates/`** (pure composable `stdlib/` WGSL + `.loft` graph wiring)
> - **Zero 1-actor hacks** (explicit rejection list at §4)

---

## Executive Contract Summary

| Subsystem | Resolution / Grid | Persistent VRAM | Workgroup | Shmem | `override` | `det: true` | Passes / Frame |
|---|---|---:|---|---:|---:|---|---|
| **1. `sekme` + `topla` + `cikis` UV GI** | `512²`, `YUVA = 16` slots | **24.0 MiB** (all-`512²` slim) / **40.0 MiB** (w/ `1024²` G-buf & `uvA`) | `(8, 8)` | **`0 B`** | **`0`** | Yes | 3 (`sekme`, `topla`, `cikis`), or alternated w/ SSS after warmup |
| **2. `kanH` Capillary Perfusion PDE** | `512²` (`dx = 0.78125 mm` @ `400 mm` atlas) | **6.0 MiB** (`f16`) / **12.0 MiB** (`f32`) | `(8, 8)` | **`0 B`** | **`0`** | Yes | 2 ping-pong substeps (`kanH → kanB → kanH`, `dt/2`) |
| **3. `kivrim` Synthetic Strain + `8→90` Aging** | `70,956` GNM Tier-1 verts (+ `512²` `gerinimH`) | **554.3 KiB** shared strain weights (`8 B/vert`) + **~121–240 KiB** range-coded age deltas | `(64)` | **`0 B`** | **`0`** | Yes | 1 vertex/compute pass (`on_dirty` or animated) |

---

## 1. 16-Slot `512²` UV Multi-Bounce GI (`sekme` / `topla` / `cikis`)

### 1.1 Exact Storage, Texture & Bandwidth Budget

**Core `512²` GI Loop (`YUVA = 16`, `SN = 512`):**

| Resource | Type / Format | Dimensions | Bytes | Role |
|---|---|---|---:|---|
| `gi_hits` (`carpma`) | `array<u32>` storage (RW in `sekme`, R in `topla`) | `512 × 512 × 16` | **16,777,216 B (16.0 MiB)** | 16-slot hit-UV reservoir per texel (`1 × u32` per hit) |
| `gi_e0`, `gi_e1` (`E0`, `E1`) | `texture_2d<rgba16float>` ping-pong | `2 × 512 × 512` | **4,194,304 B (4.0 MiB)** | Gathered indirect irradiance `rgb` + openness `acik` in `a` |
| `gi_exit` (`cikan`) | `texture_2d<rgba16float>` | `512 × 512` | **2,097,152 B (2.0 MiB)** | Prior-frame exitant radiance `√(A·kilKok)·yay1 + π·gecenH` |
| `pay512` (`dikis.ts`) | `texture_2d<rg32float>` | `512 × 512` | **2,097,152 B (2.0 MiB)** | Seam-padding map (`x ≥ 0`: opposite seam UV; `-1`: inside; `-2`: empty) |
| **GI Core Subtotal** | — | — | **24.0 MiB** | *Plus proxy BVH & shared UV G-buffer below* |

**Shared Inputs Required (already owned by UV SSS / geometry pipeline):**

| Resource | `Nobody` Full (`uv=1024, sekme=512`) | Slim Loft (`uv=512, sekme=512`) | Role |
|---|---:|---:|---|
| `konumH` (`rgba32float`: `P.xyz`, `\|∂P/∂u\|`) | 16.0 MiB | 4.0 MiB | UV-space world position & u-metric |
| `normalH` (`rgba16float`: `N.xyz`, `\|∂P/∂v\|`) | 8.0 MiB | 2.0 MiB | UV-space smooth normal & v-metric |
| `gecenH` (`G0/G1` in `uvT`, `rgba16float`) | 16.0 MiB (2 layers) | 4.0 MiB (2 layers) | Transmitted cavity & thin-wall red glow (ear/lip/alar/nostril) |
| `yay1` (`rgba16float`, `512²`) | 2.0 MiB | 2.0 MiB | 1 mm Burley SSS band feeding `cikan` |
| Proxy BVH (`agacD`: 64 B/2-child node; `agacU`: 48 B/tri) | ~2.6–4.0 MiB (~40k proxy tris) | ~1.5–2.5 MiB (~20–35k tris) | 16-bin SAH BVH; leaf ≤ 4 tris; GPU-refit bottom-up |
| `uvler` (`array<vec2f>`) | ~0.16–0.32 MiB | ~0.16–0.32 MiB | Vertex UVs for barycentric hit-UV interpolation |

**Per-Frame Compute & Memory Traffic (at `512²`):**
- `sekme`: **1 ray/texel/frame** = `262,144` rays/frame (`64×64 = 4,096` workgroups of `8×8`). Writes `1 MiB` (`262,144 × 4 B`) to `gi_hits`.
- `topla`: Reads `16 × 4 B = 64 B`/texel (`16 MiB` total sequentially from `gi_hits`) + up to `16` filtered taps into `cikan` (`2 MiB`, fits comfortably in Apple M4 SLC/L2!) + `1` load from `gecmisE`, writes `2 MiB` to `yazE`.
- `cikis`: Reads `yay1` + `gecenH` + skin albedo/hair root (`kilKok`), writes `2 MiB` to `cikan`.
- Steady-state optimization (from `cizici.ts:288`): once `uv_age > 20` and camera/pose are steady, alternate `(sekme + topla)` on even frames and `(isinim + yay)` on odd frames (cuts per-frame UV GI cost in half while preserving live direct shadows every frame!).

### 1.2 Exact Hit Packing & Deterministic Ray Traversal (`0 B` Shmem)

Each `u32` slot in `gi_hits` uses sentinel-packed `unorm16×2`:
- `0xFFFF_FFFFu` → **Room escape (miss):** adds `PI * oda(N)` and `acik += 1.0`.
- `0xFFFF_FFFEu` → **Eyeball / aperture hit (`hit_uv.x < 0`):** adds `0.45 * B` (self-exitance fallback so dark eye sockets receive soft reflected light without white sclera blowouts).
- Any other `u32` → **Skin hit:** `unpack2x16unorm(slot)` yields exact hit UV (`~1.5e-5` UV step ≈ **`6 µm`** on a `400 mm` atlas!).

**Stratified Hemisphere Rotation (Deterministic, Zero `sin()` Drift):**
```wgsl
// Pure integer hash (Jarzynski & Olano / Nobody karma + pcg), 100% det: true
fn gi_hash3(a: u32, b: u32, c: u32) -> u32 {
  var h = (a * 0x9E3779B1u) ^ (b * 0x85EBCA77u + 0x27D4EB2Fu);
  h = ((h ^ (h >> 15u)) * 0x2C1B3C6Du) ^ (c * 0xC2B2AE3Du);
  return (h ^ (h >> 13u)) * 0x297A2D39u;
}
fn gi_pcg_next(state: ptr<function, u32>) -> f32 {
  let s = *state;
  *state = s * 747796405u + 2891336453u;
  let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
  return f32((w >> 22u) ^ w) * (1.0 / 4294967296.0);
}
```
- Slot index: `slot = frame_idx % 16u`.
- Shuffled `4×4` stratum (fills the whole hemisphere well before 16 frames elapse):
  `stratum = (slot * 5u + gi_hash3(id.x, id.y, 77u) + frame_idx / 16u) % 16u`
- `u1 = (f32(stratum % 4u) + gi_pcg_next(&rng)) * 0.25`, `u2 = (f32(stratum / 4u) + gi_pcg_next(&rng)) * 0.25`
- Cosine-weighted direction in Duff 2017 orthonormal basis `TBN(N)`:
  `r = sqrt(u1); phi = 6.2831853 * u2; d = tbn * vec3f(r * cos(phi), r * sin(phi), sqrt(max(0.0, 1.0 - u1)))`
- Origin bias & max distance: `o = P + 2e-4 * N`, `t_max = 0.4` m (`400 mm`, covering full head/neck/shoulder concavity).
- **Proxy self-intersection skip (`disari`):** If the nearest hit triangle is back-facing (`dot(tri_n, d) > 0.0`), advance `t += hit.t + 1e-5` up to `4` times (skips thin ears/lips/eyelids sitting slightly inside the coarse proxy).
- **Traversal stack:** thread-private `var stack: array<u32, 32>;` (**`0 B` workgroup shmem**!). Deterministic CPU-built 16-bin SAH BVH (`agac.ts`), deterministic GPU bottom-up refit (`sigdir.wgsl`, 1 compute dispatch per depth level, zero atomics).
- **Seam-aware lookup (`asilUv`):**
  ```wgsl
  let q = textureLoad(pay512, p, 0).xy;
  let uv = select(q, (vec2f(p) + 0.5) / n, q.x > -1.5 && q.x < -0.5);
  // Skip texel if uv.x < -1.5 (empty) or konumH.w == 0.0 (unmapped)
  ```
- **Offscreen/backfacing stagger (`beklesin`):** Texels outside frustum (`abs(clip.xy) > 1.15 * clip.w`) or facing away (`dot(N, V) < -0.35`) update every 4th frame using `(k + (k >> 4u) + (id.x >> 3u) + 2u * (id.y >> 3u)) & 3u != 0u`, **except** in deterministic portrait/reference mode (`u.portrait_det == 1u`) where all texels update deterministically every frame.

### 1.3 Bounce Kernel & Jaw / Neck / Lip / Nostril / Eyelid Red Warmth

Why `Nobody`'s GI creates convincing **organic red inter-reflection warmth** under the jaw, neck creases, lip parting, nostrils, and folded eyelids without fake orange point lights:

1. **Both SSS-blurred diffuse AND transmitted light enter `cikan` (`cikis.wgsl:5`):**
   ```wgsl
   // cikan = exitant radiance (pi * L_out) read by next frame's sekme rays
   let H = textureSampleLevel(yay1, lin_samp, uv, 0.0); // 1 mm Burley SSS band: sqrt(A*root) * E
   let exit_rad = sqrt(albedo_rgb * hair_root_rgb) * (H.rgb / max(H.a, 1e-3))
                + PI * textureSampleLevel(gecenH, lin_samp, uv, 0.0).rgb;
   ```
   - **Symmetric `√A` split:** `isinim` pre-multiplies incident irradiance by `√(albedo · hair_root)` before the Gaussian pyramid (`σ = 0.5, 1, 2, 4 mm`); `cikis` multiplies `yay1` by `√(albedo · hair_root)` again on exit. Thin high-contrast pigment (freckles, brows, lip edge) stays sharp while subsurface red energy spreads 1–4 mm **and then bounces** across opposing skin walls!
   - **Transmitted cavity glow `gecenH` (from `gorus.wgsl` + `golge.wgsl`, thickness `s` in mm):**
     - **Ear pinna (`kulakKizil`):** `vec3f(0.22, 0.085, 0.060) * exp(-vec3f(0.32, 0.95, 1.05) * max(s, 1.5)) * smoothstep(7.0, 5.0, s)`
     - **Ear concha (`kulakIci`):** `vec3f(0.055, 0.013, 0.009) * exp(-0.10 * s) * smoothstep(2.0, 5.0, s)`
     - **Alar / nasal wing (`gecirgen`):** `vec3f(0.47, 0.74, 0.40) * exp(-vec3f(0.89, 2.27, 3.0) * max(s, 1.0)) * smoothstep(9.0, 7.0, s)`
     - **Nostril / mouth interior (`derinKizil`):** `vec3f(0.072, 0.0149, 0.0086) * exp(-0.045 * s) * smoothstep(4.0, 10.0, s)`
     - **Lip parting (`dudakKizil`):** `vec3f(0.085, 0.017, 0.015) * exp(-0.96 * (1.0 - exp(-s / 8.0))) * smoothstep(0.3, 2.0, s) * smoothstep(40.0, 15.0, s)`
   - Because `gecenH` feeds `cikan`, rays launched from the **upper lip** hit the **red lower lip**, rays from **under the jaw** hit the **lit neck & chest**, rays from the **nostril floor / philtrum** hit the **translit alar wing**, and rays from the **upper eyelid sulcus** hit the **warm lower lid / inner canthus**.

2. **Gather & Openness (`topla.wgsl`):**
   ```wgsl
   // oda(d): neutral-warm studio walls in front (+z), cooler backdrop behind (-z)
   fn gi_room(d: vec3f, env_gain: f32) -> vec3f {
     return 6.3 * env_gain * mix(vec3f(0.0204, 0.0199, 0.0192), vec3f(0.0329, 0.0345, 0.0378), smoothstep(0.0, -1.0, d.z));
   }
   // Inside cs():
   let filled = min(frame_idx + 1u, 16u);
   var E = vec3f(0.0);
   var open = 0.0;
   let B = textureSampleLevel(cikan, lin_samp, uv, 0.0).rgb;
   for (var i = 0u; i < filled; i++) {
     let h = gi_hits[(id.y * n + id.x) * 16u + i];
     if (h == 0xFFFFFFFFu) { E += PI * gi_room(N, u.env_gain); open += 1.0; }
     else if (h == 0xFFFFFFFEu) { E += 0.45 * B; }
     else { E += textureSampleLevel(cikan, lin_samp, unpack2x16unorm(h), 0.0).rgb; }
   }
   let prev = textureLoad(gecmisE, id.xy, 0);
   let next = mix(prev, vec4f(E, open) / f32(filled), u.gi_blend);
   textureStore(yazE, id.xy, select(vec4f(0.0), next, finite4(next)));
   ```
   - `u.gi_blend = 1.0 / f32(uv_age + 1u)` during convergence (first 16–40 frames), `1.0 / 8.0` when animating.
   - `open` (`gi_e.a`) drives crevice attenuation for subtle local bounces (`burunAlti` `vec3f(1.15, 0.95, 0.82)` under nose base, vellus rim suppression inside grooves via `smoothstep(0.35, 0.75, gi_e.a)`).

3. **Zero-`override` Uniform Struct (`GiUniforms`, 48 B aligned):**
   - `uv_size: u32`, `frame_idx: u32`, `slots: u32` (`16u`), `portrait_det: u32`
   - `gi_blend: f32`, `env_gain: f32`, `oda_scale: f32` (`6.3`), `ray_max_m: f32` (`0.4`)
   - `eye_bounce: f32` (`0.45`), `ray_bias_m: f32` (`2e-4`), `pad0: f32`, `pad1: f32`

---

## 2. `512²` Capillary Blood Perfusion PDE (`kanH`) — Zero-Shmem Ping-Pong

### 2.1 Memory Layout & Dispatch (`0 B` Shmem, `det: true`)

| Buffer / Texture | Format | Size | Channels |
|---|---|---:|---|
| `gerinimH` (input) | `texture_2d<rgba16float>` (or `rgba32float`) | `512²` = **2.0 MiB** (`4.0 MiB`) | `(ε_uu, ε_vv, ε_uv, pressure_kPa)` |
| `kanH`, `kanB` (ping-pong) | `2 × texture_2d<rgba16float>` (or `rgba32float`) | `2 × 512²` = **4.0 MiB** (`8.0 MiB`) | `(b/b₀, oxy, dent_mm, oxygen_debt_q)` |
| `isiH` (optional thermal mask) | `texture_2d<rgba8unorm>` (1×1 zero when inactive) | `1×1` or `256²` (`0.25 MiB`) | `(nose_flush, pale, cheek_flush, 0)` |
| `PerfParams` uniform | `struct` (32 B + 16 B thermal) | **48 B** | `dt_sub`, `blush_U`, `oxy_base`, `dx_mm`, `blanch_age`, `refill_age`, `diff_D`, `step_min`, `therm_nose/cheek/pale` |

- **Dispatch:** `@workgroup_size(8, 8)` → `64 × 64` workgroups.
- **Two ping-pong substeps per frame** (`kur.ts:169`):
  - Pass 1: `kanH` (read) → `kanB` (write), `dt_sub = dt * 0.5`
  - Pass 2: `kanB` (read) → `kanH` (write), `dt_sub = dt * 0.5`
  - Result always rests in `kanH` for downstream skin shader reads; strict read/write separation guarantees `det: true`.
- **Zero shared memory:** 5-point discrete Laplacian reads 4 cardinal neighbors directly via `textureLoad(prev, clamp(i ± {1,0}, 0, n-1), 0).x` — no `var<workgroup>`, no halo math, no barriers.

### 2.2 Exact Perfusion PDE Equations (`fizik/harita.wgsl` + `isikan.ts`)

With `dx_mm = atlas_world_mm / 512.0` (`400.0 / 512.0 = 0.78125 mm`):

```wgsl
fn finite4(a: vec4f) -> bool {
  return all((bitcast<vec4u>(a) & vec4u(0x7F800000u)) != vec4u(0x7F800000u));
}
fn min_step(x: f32, y: f32, target: f32, floor_step: f32) -> f32 {
  let d = target - x;
  return x + sign(d) * max(abs(y - x), min(abs(d), floor_step));
}

@compute @workgroup_size(8, 8)
fn cs_perfuse(@builtin(global_invocation_id) id: vec3u) {
  let n = vec2i(textureDimensions(prev_kan));
  let i = vec2i(id.xy);
  if (any(i >= n)) { return; }

  // 1. IEEE-754 finite guard (never lets NaN/Inf enter recursive PDE history)
  let e_raw = textureLoad(gerinim_h, i, 0);
  let o_raw = textureLoad(prev_kan, i, 0);
  let e = select(vec4f(0.0), e_raw, finite4(e_raw));
  let o = select(vec4f(1.0, K.oxy_base, 0.0, 0.0), o_raw, finite4(o_raw));

  // 2. Pressure blanching + area-strain capillary thinning (b ∝ A^-0.5)
  //    CRITICAL: 1/A turns stretched cheeks jaundiced/yellow; A^-0.5 preserves deep-vessel redness!
  let p = max(0.0, e.w);
  let A = sqrt(max(0.05, (1.0 + 2.0 * e.x) * (1.0 + 2.0 * e.y) - 4.0 * e.z * e.z));
  let kap = 0.15 + 0.85 / (1.0 + (p / 4.5) * (p / 4.5));
  let H = select(0.0, 0.5 * (1.0 - exp(-o.w / 3.0)), p < 1.0); // reactive hyperemia rebound
  let blanch = kap * inverseSqrt(clamp(A, 0.4, 3.0));
  let base_target = max(0.2, (1.0 + min(0.6, H + K.blush_U)) * mix(1.0, blanch, K.blanch_age));

  // 3. Optional regional thermal flush/pale (exact 0-cost no-op when therm == 0)
  let tw = textureSampleLevel(isi_h, lin_samp, (vec2f(i) + 0.5) / vec2f(n), 0.0);
  let tpay = 1.02 * tw.r * K.therm_nose + 0.80 * tw.b * K.therm_cheek - 0.60 * tw.g * K.therm_pale;
  let x0 = base_target * (1.0 + tpay);
  let T = 1.1; // soft ceiling preventing over-saturation (allows stacked anger/cold ≤ ~2.0x)
  let target = select(x0, max(base_target, 1.0 + T * (1.0 - exp((1.0 - x0) / T))), tpay > 0.0 && x0 > 1.0);

  // 4. Asymmetric drain (0.12 s fast) vs. age-scaled refill (0.6 * refill_age s)
  let tau_b = select(0.6 * K.refill_age, 0.12, target < o.x);
  var b = target + (o.x - target) * exp(-K.dt_sub / tau_b);
  b = min_step(o.x, b, target, K.step_min); // defeats f16 stalling at high frame rates!

  // 5. Zero-shmem 5-point lateral diffusion (D = 0.5 mm^2/s, CFL-clamped ≤ 0.2 < 0.25)
  let lap = textureLoad(prev_kan, clamp(i + vec2i(1, 0), vec2i(0), n - 1), 0).x
          + textureLoad(prev_kan, clamp(i - vec2i(1, 0), vec2i(0), n - 1), 0).x
          + textureLoad(prev_kan, clamp(i + vec2i(0, 1), vec2i(0), n - 1), 0).x
          + textureLoad(prev_kan, clamp(i - vec2i(0, 1), vec2i(0), n - 1), 0).x
          - 4.0 * o.x;
  let cfl = min(0.2, K.diff_D * K.dt_sub / (K.dx_mm * K.dx_mm));
  b += cfl * lap;
  if (!finite4(vec4f(b))) { b = target; }

  // 6. Oxygen saturation, oxygen debt q & residual dent memory (mm)
  let flowing = kap > 0.6;
  let s_tgt = select(0.45, max(select(K.oxy_base, 0.85, H > 0.1),
                     mix(K.oxy_base, 0.95, clamp(tpay / 0.6, 0.0, 1.0))), flowing);
  let s_raw = mix(s_tgt, o.y, exp(-K.dt_sub / select(20.0, 1.5, flowing)));
  let s = select(s_raw, min_step(o.y, s_raw, s_tgt, K.step_min), flowing);
  let q = max(0.0, o.w + K.dt_sub * (max(0.0, 1.0 - kap) - o.w / 25.0));
  let dent_tgt = 0.5 * p / (p + 8.0);
  let dent = mix(dent_tgt, o.z, exp(-K.dt_sub / select(select(2.5, 0.15, o.z > 0.25), 0.3, dent_tgt > o.z)));

  textureStore(next_kan, i, vec4f(b, s, dent, q));
}
```

> **Precision Hazard Caught (`isikan.ts:17`):** In `rgba16float`, the ULP near `1.0` is `2⁻¹⁰ ≈ 0.000977`. At `120–240 Hz`, exponential updates smaller than `0.0005` silently round to `0`, stalling blood refill `~0.14` short of target! Loft should either (a) keep `rgba16float` with `K.step_min = 0.001` (exact `enAz` rule, `6 MiB`), or (b) upgrade `kanH/kanB` to `rgba32float` (`12 MiB`, `K.step_min = 0.0`) for exact continuous PDE integration.

---

## 3. `kivrim` Synthetic Expression Strain + Smooth-Template `8 → 90` Continuous Aging

### 3.1 `kivrim` Synthetic Strain Injection & Soft Capping (Zero `override`)

**Problem Solved:** A `~5 mm` coarse head/physics mesh only reaches `ε ≈ −0.04` on a surprised forehead and `0` at crow's feet, whereas the skin shader's wrinkle normal deepening activates past **`−0.02`** (`kirisDer`). Because all GNM identities share the exact same `17,821` L0 / `70,956` L1 vertex topology, one template-space `8 B/vert` buffer transfers **exactly** across all 253 identities and races!

**Template-Space Pre-Baked Buffer (`554.3 KiB` / `567,648 B` shared for `70,956` GNM Tier-1 verts):**
- `sikis: vec2u` per vertex:
  - `.x`: `4 × unorm8` region weights `[forehead, glabella, crow's_feet, nasal_bridge]`
  - `.y`: `4 × unorm8` UV-tangent principal compression angles `θ / π`

**Runtime Strain Injection & `sinirla` Soft Exponential Cap (`fizik/cikis.wgsl:120, 160-161`):**
```wgsl
// 1. Symmetric synthetic Green-Lagrange compressive tensor ek (L/R blended across |x| ≤ 12 mm)
var ek = vec3f(0.0);
if (v.sikis.x != 0u) {
  let w = unpack4x8unorm(v.sikis.x) * mix(U.sikis_R, U.sikis_L, smoothstep(-0.012, 0.012, X.x));
  let theta = 3.14159265 * unpack4x8unorm(v.sikis.y);
  let co = cos(theta); let si = sin(theta);
  ek = vec3f(dot(w, co * co), dot(w, si * si), dot(w, co * si));
}
// 2. Subtract ek from geometric UV-tangent Green strain (negative = compression)
var e = vec3f(0.5 * (dot(tu_def, tu_def) - 1.0),
              0.5 * (dot(tv_def, tv_def) - 1.0),
              0.5 * dot(tu_def, tv_def)) - ek;
// 3. Soft exponential cap preventing black crater tears on stacked expressions
fn cap_compression(E: vec3f, L: f32) -> vec3f {
  let d = 0.5 * (E.x - E.y);
  let r = sqrt(d * d + E.z * E.z);
  let x = r - 0.5 * (E.x + E.y);
  if (x <= 0.0 || r < 1e-6) { return E; }
  return E + (x - L * (1.0 - exp(-x / L))) * 0.5 * vec3f(1.0 - d / r, 1.0 + d / r, -E.z / r);
}
```
- **Calibrated Gains (`kivrim.ts:135` — target `1.6–2.2×` rest crease depth):** `alin = 0.10`, `gulAlin = 0.036`, `catan = 0.76`, `inen = 0.06`, `kaz = 0.27`, `burun = 0.42`.
- **Peak Compression Limits (`kivrim.ts:126`):** `SINIR = { burun: 0.13, kas: 0.05, tel: 0.025 }`.
- **Skin Shader Wrinkle-Depth Coupling (`doku/deri.wgsl:35`):**
  ```wgsl
  fn crease_depth(w: f32, D0: f32, fl: f32, e_perp: f32) -> f32 {
    let x0 = sqrt(4.0 * D0 * D0 + w * w) - w;
    let x = max(0.05 * x0, x0 + fl * max(0.0, -e_perp - 0.02) - 0.6 * fl * max(0.0, e_perp));
    return 0.5 * sqrt(max(0.0, (w + x) * (w + x) - w * w));
  }
  ```
- **Multi-Res Area-Strain Buckling Gain (`fizik/cikis.wgsl:148`):**
  `kirisik(A, w, pull) = 1.0 + w * (U.kir * (1.0 - pull) * clamp(0.97 - A, 0.0, 0.3) - 1.6 * clamp(A - 1.03, 0.0, 0.35) - 0.6 * pull)` (`+210%` compression deepening, `-56%` stretch iron-out).

**Mandatory Conversion: All 10 WGSL `override` Declarations in `fizik/cikis.wgsl` → Uniform / `const`:**

| Original `override` | Default | Loft Replacement |
|---|---:|---|
| `YUM_YAKIN`, `YUM_UZAK` | `0.035`, `0.06` m | `KivrimParams.yum_near_far: vec2f` (or `const`) |
| `CEK_YAKIN`, `CEK_UZAK` | `0.03`, `0.055` m | `KivrimParams.pull_near_far: vec2f` |
| `KIR` | `7.0` | `KivrimParams.kir_gain: f32` |
| `DUZ` | `0.6` | `KivrimParams.pinch_flatten: f32` |
| `TUT_K` | `250.0` N/m | `KivrimParams.grab_stiff_ref: f32` |
| `PARMAK`, `PARMAK_PA` | `0.004` m, `3.0` kPa | `KivrimParams.finger_r_kpa: vec2f` |
| `KIR_COK` | `0.0008` m | `const MAX_STRETCH_CREASE_M: f32 = 0.0008;` |

### 3.2 Smooth-Template `8 → 90` Continuous Aging + `1/√Σw²` Variance-Preserving Patch Morph

**Rule #1 — Anchor on Wrinkle-Free Smooth Template `S`, Never on Age 58:**
Every age keyframe (`8, 24, 58, 90`) stores its delta relative to GNM's **neutral, de-wrinkled smooth template `S`** (orthogonal to the 253 identity modes!). World-XYZ at coarse levels (L0/L1), local surface frame `(N, T₁, T₂)` with `2.5×` coarser tangential step at L2, normal-only scalar at L3. That guarantees mature nasolabial folds and hooded lids **never bleed** onto young/child faces.

**Rule #2 — Piecewise $C^1$ Skewed Keyframe Ramp (`yas/yas.ts:9-20`):**
- Keyframes: `ANAHTAR = [8, 24, 58, 90]`
- Interval skew: `YATIR = [0.12, 0.0, 0.28]` (`u' = u + YATIR[i] * u * (1.0 - u)`) so `10–19` spreads growth smoothly and `70` reads as `70` instead of `64`.
- Quadratic-end ramp (`RAMPA = 0.16`, zero slope at keyframes):
  `t = u' < 0.5 ? u' : 1 - u'; y = (t < 0.16 ? t² / 0.32 : t - 0.08) / 0.84; return u' < 0.5 ? y : 1 - y;`
- Coupled scalars (linearly interpolated by `w = [w08, w24, w58, w90]`):

| Scalar | Age 8 | Age 24 | Age 58 | Age 90 |
|---|---:|---:|---:|---:|
| `kirisik` (wrinkle/fold depth) | `0.0` | `0.1` | `1.0` | `1.6` |
| `sarkma` (soft-tissue sag) | `0.0` | `0.08` | `1.0` | `2.2` |
| `boy` (head scale) | `0.9` | `1.0` | `1.0` | `1.0` |
| `goz_ara` (IPD, mm) | `57.9` | `63.8` | `63.8` | `63.8` |
| `donus` (rebound damping / refill) | `0.6` | `0.85` | `1.0` | `6.0` |
| `kapak` (upper-lid droop, mm) | `−1.6` | `0.0` | `0.0` | `+1.0` |

- **Onset-age wrinkle emergence (`doku/deri.wgsl:175`):**
  `y_kir = min(1.5 + 0.4 * w90, smoothstep(onset - 0.04, onset + 0.22, age / 100.0) / max(0.05, smoothstep(onset - 0.04, onset + 0.22, 0.58)))`

**Rule #3 — `1/√Σw²` Variance-Preserving Patch-Switch Morph (`doku/deri.wgsl:102-112`):**
Standard linear crossfading `0.5·X_24 + 0.5·X_58` halves high-frequency pore/wrinkle contrast (`RMS = √(0.5² + 0.5²) = 0.707`, causing waxy mid-ages!). Loft splits skin detail into:
- **Base band (`> 8 mm`):** linear blend (smooth skin tone & macro lighting).
- **High-pass relief/pigment band (`< 8 mm`):** `6 mm` noise-thresholded patch switching (`YKYUM = 0.45`) multiplied by **`gain = 1 / √(Σ w_i²)`**:

```wgsl
// Variance-preserving patch weights (0 B shmem, 0 override, 100% det: true)
fn age_patch_weights(p_mm: vec2f, w_global: vec4f, seed: u32) -> vec4f {
  let s = w_global.y + 2.0 * w_global.z + 3.0 * w_global.w;
  let t = fract(s);
  if (t < 1e-4 || t > 0.9999) { return w_global; }
  // Replace gur() with Loft deterministic PCG/gradient noise (zero sin() drift)
  let n = clamp(0.5 + 0.85 * loft_grad_noise(p_mm / 6.0, seed ^ 91u), 0.0, 1.0);
  let ykyum = 0.45;
  let phase = floor(s) + smoothstep(0.0, 1.0, clamp((t - n * (1.0 - ykyum)) / ykyum, 0.0, 1.0));
  return max(vec4f(0.0), vec4f(1.0) - abs(vec4f(phase) - vec4f(0.0, 1.0, 2.0, 3.0)));
}
// Exact variance preservation: Var(g * sum(w_i * X_i)) = g^2 * sum(w_i^2) * sigma^2 = sigma^2
let w_loc = age_patch_weights(uv * atlas_mm, U.age_w, U.seed);
let gain = inverseSqrt(max(dot(w_loc, w_loc), 1e-6)); // = 1.0 at keys, sqrt(2) at 50/50 overlap
```
- When `w_loc` overlaps across transition zones, `gain = inverseSqrt(dot(w_loc, w_loc))` restores exact unit RMS variance for uncorrelated micro-bands. At exact keyframe ages (`w_global ∈ {e_0, e_1, e_2, e_3}`), `t = 0` or `1` so `age_patch_weights` returns `w_global` unchanged and `gain = 1.0` bit-identically.
- Combine with `GNM` live morph: `p_age = p_base + sum_i(w_i * delta_i) + boy * (p_expr - p_base)` (one `(64)` compute dispatch; zero cost when delta weights are `0`).

---

## 4. Strict Rejection List (Do NOT Port into Loft `stdlib/`)

| Rejected `Nobody` Item | Reason |
|---|---|
| `YAS_KAT = vec4f(1.2, 1.1, 1.0, 1.1)` | Single-actor KM skin lightness fudge factor (Loft BioSkin+bilirubin model replaces it) |
| `OKUNUR` slider remap (`18→16.3, 42→40.5`) | Single-actor perceptual tweak |
| `boyun8.ts`, `yanak8.ts`, `dudak90.ts`, `duzle.ts` (`PERDE`, `KIV90`) | Hardcoded 1-man age geometry patch tables |
| `dudakDuz`, `koseDuz`, `kanatKapa`, `olukAlt`, `olukYasli`, `yanakCizgi` | Fixed `58`-space mm coordinates for one man's smile (replace with GNM landmark splines) |
| `cocukAlt(uv)` hardcoded `(111, 180)` UV mask | Fixed `400 mm` UV coordinates |
| `biyikKay` (`−6 mm Y, +5 mm Z` shadow shift) | Single-actor mustache offset |
| `tablo08/24/90.ts`, `MIMIK` flow tables | Non-reproducible offline Gemini portrait tables |
| `ras()` `sin(a*12.9898 + b*78.233)` in `cikis.wgsl:106` | GPU-vendor-drifting `sin()` hash — **replace with `gi_hash3` / `pcg` for `det: true`!** |
| `var<workgroup>` & WGSL `override` | Prohibited in this Loft lane (`0 B` shmem, `0` overrides) |
