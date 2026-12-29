# Stdlib Audit: Domains & Fauna (`bedded_rock`, `plunge`, `rock_bridge`, `river_dace`, `bcc_field`)

**Role:** Helium-08 — Stdlib Auditor (Domains & Fauna)  
**Date:** 2026-12-29  
**Scope (read-only audit):**
- [`stdlib/domains/bedded_rock.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/domains/bedded_rock.wgsl) (341 LOC)
- [`stdlib/domains/rock_bridge.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/domains/rock_bridge.wgsl) (106 LOC)
- [`stdlib/domains/plunge.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/domains/plunge.wgsl) (342 LOC)
- [`stdlib/fauna/river_dace.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/fauna/river_dace.wgsl) (503 LOC)
- [`stdlib/noise/bcc_field.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/noise/bcc_field.wgsl) (42 LOC)
- Baseline cross-reference: [`scenes/ravine_loft/`](file:///Users/nicholasbardy/git/loft/scenes/ravine_loft/)

---

## 1. Executive Summary

These five modules form a **self-contained, texture-free, analytically differentiated procedural geometry and flow toolkit** totalling **1,334 LOC** with zero Rust core changes. Their core architectural strengths are:
1. **Exact forward-mode derivatives & watertight charts** (`bedded_rock`, `rock_bridge`, `bcc_field`) — eliminating finite-difference aliasing and UV-sphere pole holes.
2. **Exact surface anchoring** (`bedrock_anchor`, `rock_bridge_anchor`) — interpolating the submitted triangle directly so roots, moss, and vines never float on undercuts or chip lips.
3. **Resolution-independent, Froude-scaled volumetric flow** (`plunge`) — queryable identically from camera, shadow, and mirror/reflection rays without baking a single texture or mesh.
4. **Footprint-filtered procedural fauna** (`river_dace`) — arc-length-preserving 5-point Gauss–Legendre swimming kinematics + anti-aliased cycloid scales and fin rays.

Upgrading `scenes/ravine_loft/` with `bedded_rock` + `rock_bridge` + `plunge` directly eliminates its three weakest structural artifacts: **soft/fractureless boulders with UV-sphere poles**, the **tubular open-ended Bézier `arch()` bridge**, and the **2D ribbon waterfall (`fall_vs`) + mismatched mist/foam clocks**.

---

## 2. Module-by-Module Catalog

### 2.1 `stdlib/domains/bedded_rock.wgsl` (341 LOC)

**Dependencies:** None. Local metres, Y up.  
**Data Types:**
- `struct BedrockVertex { p: vec3f, n: vec3f }`
- `struct br_fault_state { opening: vec4f, filling: vec4f, wear: vec4f }`

#### Public API
| Function | Signature | Return / Contract |
|---|---|---|
| `bedrock_joint` | `(p: vec3f, radii: vec3f, seed: u32) -> vec4f` | `x`: first-order signed distance (m) positive above seam; `y`: opening envelope; `z`: calcite fill; `w`: exposure. Guides mineral veins, staining, and moss/root placement consistently with geometry. |
| `bedrock_vertex` | `(i: u32, res: u32, radii: vec3f, seed: u32, form: f32) -> BedrockVertex` | Unindexed cube-sphere mesh of **exactly `36 * res * res` vertices** (`res >= 1`), `00–11` quad split. Integer-centered face UVs guarantee **bit-exact seam closure** across all 6 faces with zero pole holes. |
| `bedrock_anchor` | `(face: u32, uv: vec2f, res: u32, radii: vec3f, seed: u32, form: f32) -> BedrockVertex` | Exact barycentric interpolation of the submitted triangle at `(face, uv)`. Guarantees moss/roots/flora remain attached on undercuts and chipped lips where re-evaluating the continuous function would leave them floating. |

#### `form` Morph Continuum
- `0.0`: Reference ellipsoid.
- `1.0`: Cleaved block (`br_block` — 6 cardinal + 11 cross/shoulder bevel planes, crown flake scar, layered waves).
- `2.0`: Weathered face (`br_block` + `br_recess` — eroded soft bedding cave, pinched remnant beds, arrested oblique crack).
- `3.0`: Broken outcrop (`br_outcrop` + `br_spall` — foot + wall + spur + flake split across two opposed fracture planes, 3 LOD-gated chip octaves, two daylighting beds, transverse 4-sided impact pit).

#### Reusable Internal Primitives
- **Forward-mode autodiff algebra (`vec4f(grad.xyz, val)`):** `br_plane`, `br_wave`, `br_mul`, `br_ramp`, `br_bevel`. Differentiating each cut once avoids 4-neighbor finite differences and keeps normals identical across chart edges.
- **Deterministic key:** `br_key(seed: u32) -> vec4f` (murmur-style hash mapped to `[-0.5, 0.5]^4`).
- **Stratigraphic shear:** `br_bed(xz, radii, key) -> vec4f` (tilted bedding plane with dip `(.116, -.064)` + 3-octave sinusoidal warp; vertical shear preserves recoverable joint ordinate).
- **Fault / seam state:** `br_fault(s, key)` (bearing-parameterized `opening`, `filling`, `wear` so pigment and eroded shape remain aligned).
- **Simplex/tetrahedral chip field:** `br_chips(p, frame, offset) -> vec4f` (piecewise-linear per-tetrahedron height in `[-1, 1]` with flat plane normal per fresh chip; reused by `rock_bridge.wgsl`).
- **Fracture split & chisel gouge:** `br_split(a, b, trace, depth, k)` (opposed fracture walls in reciprocal radius with asymmetric flank inclinations) and `br_gouge(t, rim)`.
- **Reciprocal-radius normal correction:** `br_corner(...)` applies the exact inverse-transpose factor `1/f` for radial erosion (`e.w < 0.56` guaranteed positive) and bedding shear (`n -= n.y * bed.xyz`).
- **Automatic mesh-resolution LOD:** `detail = smoothstep(9., 54., f32(res))`, `scale = smoothstep(7., 32., f32(res))` suppress unresolvable chip octaves at low vertex counts.

---

### 2.2 `stdlib/domains/rock_bridge.wgsl` (106 LOC)

**Dependencies:** Requires `stdlib/domains/bedded_rock.wgsl` (`BedrockVertex`, `br_key`, `br_chips`).  
**Data Types:** `struct rb_Slice { axis: vec2f, centre: vec3f, radii: vec2f }`.  
**Coordinate frame:** Local metres, Y up, +Z toward camera; **pier feet span 3.13 m**, **soffit clearance at `Y = 0` is 1.48 m** (before chipping), **buried bases sealed at `Y = -0.60`**.

#### Public API
| Function | Signature | Return / Contract |
|---|---|---|
| `rock_bridge_vertex` | `(i: u32, seed: u32) -> BedrockVertex` | **96 × 64 quads = 36,864 unindexed vertices** (`00–11` diagonal split). U climbs left pier → crown (~0.5) → right pier. V = `0`/`1` front, `0.25` outer rim (top), `0.5` back, `0.75` inner soffit. |
| `rock_bridge_anchor` | `(uv: vec2f, seed: u32) -> BedrockVertex` | Exact triangle interpolation across chipped lips and the V seam wrap for root/moss/fern attachment. |

#### Reusable Internal Primitives
- `rb_slice(i, k)` — **Independent half-space envelopes** for inner soffit (`hole`, 5 planes) and outer wall (`wall`, 7 planes) cast from between the feet. Because soffit and outer profile use different planes, the arch reads as fractured bedrock rather than a constant-thickness tube.
- `rb_surface(s, q, k)` — Bearing-dependent 8-plane cross-section bevel (`g`) + world-space `br_chips` (`slab`, `grit`) + three daylighting bedding seams (`low`, `middle`, `high`) + transverse `split` fracture + `ledge` shelf. Positive radial scaling preserves angular ordering around the ring even inside the fracture.
- `rb_turn(j)` / `rb_node(ij, k)` — Closes the two buried base caps (`ij.x == 0`, `96`) with centroid-subdivided fan quads (no zero-area triangles) and computes normals via short central differences (`±0.31` steps in `i` and `j`) so chisel faces stay crisp instead of smoothing across an entire quad.

---

### 2.3 `stdlib/domains/plunge.wgsl` (342 LOC)

**Dependencies:** None. World metres, +Y up, time in seconds. Sheet launches along `+Z` from `lip` and strikes `level` at `lip.z + reach`.  
**Data Types:**
- `struct Plunge { lip: vec3f, width: f32, reach: f32, level: f32 }`
- `struct pl_Flight { scale: f32, half_width: f32, run: f32, drop: f32, duration: f32, speed: f32, impact: f32 }`
- `struct pl_Packets { offset: vec4f, velocity: vec4f, weight: vec4f }`

#### Public API
| Function | Signature | Return / Contract |
|---|---|---|
| `plunge_density` | `(a: Plunge, p: vec3f, t: f32, fp: f32) -> vec3f` | Extinction coefficients (`1/m`) for `(intact_curtain, spray, mist)` inside the tight zero-fading AABB: `X: lip.x ± (width/2 + 0.88·S)`, `Y: [level - 0.075·S, lip.y + 0.18·S]`, `Z: [lip.z - 0.24·S, lip.z + reach + 1.02·S]`, where `S = clamp(width/0.72, 0.32, 1.75)`. Identical across camera, light/shadow, and mirror rays. |
| `plunge_foam` | `(a: Plunge, xz: vec2f, t: f32, fp: f32) -> vec3f` | `x`: foam coverage `[0, 1]`; `yz`: additive water surface slopes `(dh/dx, dh/dz)`. Combines downstream-sheared bubble raft, lace/beads, core boil, and 3 decaying capillary-gravity ring waves (`k = 19.7, 43.1, 117.3`). Early-outs beyond `r >= 2.34·S`. |

#### Reusable Internal Primitives
- **Froude similarity scaler (`pl_flight`):** Scales lengths by `S` and time by `sqrt(S)` so gravity (`g = 9.81 m/s²`) stays invariant; divides returned extinction by `S` so ray-marched optical depth is preserved across waterfall widths.
- **Anti-aliased particle-packet engine (`pl_sites`, `pl_packets`, `pl_beads`, `pl_drops`):** Compact `(1 - r²)³` kernel over 4 bracketing `(launch_site, birth_time)` births with per-birth ballistic velocity and age-centered displacement (eliminates ray-march streaking). Analytically blends to its exact mean `0.08445 * pl_profile(...)` at distance.
- **Footprint-filtered strands & turbulence:** `pl_profile` (Gaussian convolved with pixel variance `fp²/12`), `pl_thread` (periodic filament necklace fading to line average), `pl_eddy` (3-channel value noise fading to 0 by `span = 0.93`), `pl_release` (lip discharge modulation).
- **Ballistic curtain (`pl_curtain`):** Quadratic exact free-fall root + one tangent correction across the rounded lip shoulder; blends `age → t0` so free-fall pulses never smear across sheet depth. Includes 4 advected eddy octaves (`fold`, `weave`, `knot`, `fine`), contraction necking, two lip-tooth slits starving folds, front + rear independent filament curtains, breakaway fan spray (`beads`, `bursts`), and wake tail.
- **Splash & mist rebound (`pl_contact`, `pl_rebound`):** Unrolls the elongated impact line `[-0.84·half_width, +0.84·half_width]` by azimuth to distribute splash launch sites smoothly; separates low dense splash and high spindrift (up to ~36 cm scaled) plus frothy rim and slow drifting mist wisps.
- **Capillary-gravity wave derivative (`pl_wave`):** Softened radius eliminates source singularity; includes exact radial decay term `-1.19*sin(phase)/k` and footprint damping `exp(-k² fp²/24)`.

---

### 2.4 `stdlib/fauna/river_dace.wgsl` (503 LOC)

**Dependencies:** None. Local `+Z` snout, `+Y` up, two-sided triangles. Typical `length_m`: `0.08–0.18 m`.  
**Constants & Types:**
- `const DACE_VERTICES = 3456u` (1,728 body + 360 eyes + 432 forked tail + 192 dorsal + 168 anal + 336 pectorals + 240 pelvics)
- `struct DaceVertex { p: vec3f, n: vec3f, uv: vec2f, kind: f32, age: f32, tone: f32 }` (`kind`: `23` body, `24` fins, `25` eyes)
- `struct DaceSurface { albedo: vec3f, transmission: vec3f, rough: f32, slope: vec2f }`

#### Public API
| Function | Signature | Return / Contract |
|---|---|---|
| `river_dace_vertex` | `(i: u32, seed: u32, length_m: f32, phase: f32) -> DaceVertex` | Generates one vertex of a swimming shoaling dace (`phase` in radians = one beat per `2π`). Apply identical rigid rotation to `p` and `n`. |
| `river_dace_surface` | `(uv: vec2f, kind: u32, age: f32, tone: f32, du: vec2f, ndv: f32) -> DaceSurface` | Footprint-filtered skin/fin/eye PBR response (`transmission` non-zero on fins for backlit translucency; `slope` is dimensionless UV-tangent height gradient). Pass `du` **before** branching on `kind`. |

#### Reusable Internal Primitives
- **Inextensible swimming kinematics:** `rd_wave` (cubic bend envelope keeping head steady) + `rd_distance` (**5-point Gauss–Legendre arc-length quadrature** preventing tail stretch on strokes) + `rd_emit` (offset-curve normal correction `1 / (1 - x·κ)`).
- **Generic cambered fan fin (`rd_Fan` / `rd_membrane`):** Reused for dorsal, anal, pectoral, and pelvic fins; distal ray scalloping leaves root attachments fixed.
- **Analytic anti-aliased surface filters:** `rd_band` (integrated triangular ridge, stable past 1 cycle/pixel), `rd_mark` (variance-matched isolated line), `rd_dots` (area-preserving stochastic pigment dots), `rd_scales` (staggered half-pitch overlapping cycloid disk solver with raised silver trailing lips, recessed leading seams, and concentric growth rings).
- **Anatomical head & eye synthesis:** `rd_head` (gill cover/operculum, blush, orbital rim, nostril, jaw crease), `rd_iris` (radial golden fibers + pupil + dark limbus).

---

### 2.5 `stdlib/noise/bcc_field.wgsl` (42 LOC)

**Dependencies:** None.

#### Public API
| Function | Signature | Return / Contract |
|---|---|---|
| `bcc_noise` | `(p: vec3f, seed: u32) -> vec4f` | Isotropic **`C²`-continuous** scalar value (`x`) and exact analytical spatial gradient (`yzw`). Uses a Body-Centered Cubic lattice (2 shifted `Z³` copies × 2 Z-slices × 4 vectorized XY corners = **16 lattice corners total**), `(1 - |x|²)³` radial ball kernel, and byte-packed affine site functions (`0.5*a + g·x`). |

- Matched to the second moments of quintic value noise (`frequency = 0.769684198`, `gain = 1.40511558`, scaled by `gain/128.0`).
- Zero finite differences, zero texture reads, ideal for continuous vertex relief, rock strata warping, mist density, and normal perturbation.

---

## 3. Concrete Upgrade Plan for `scenes/ravine_loft/`

Current `scenes/ravine_loft/` solid budget (`ravine_gorge.wgsl`, `Rest` bake, **509,952** solid vertices / 84,992 quads):
- Chart `0` (bed): `39,424` quads (`236,544` v)
- Charts `1–2` (side walls): `19,200` quads (`115,200` v)
- Chart `3` (rear wall): `4,096` quads (`24,576` v)
- Chart `4` (`arch()`): `1,536` quads (`9,216` v)
- Charts `5–10` (hero rocks 0–5): `7,680` quads (`46,080` v)
- Charts `11–22` (rocks 6–17): `6,144` quads (`36,864` v)
- Charts `23–94` (72 cobbles): `6,912` quads (`41,472` v)

### 3.1 Upgrade A — Boulders & Cobbles → `bedded_rock`
**Current defects in `ravine_gorge.wgsl`:**
- `boulder()` (`L163–172`) uses UV-sphere `radial()` charts with `sin/cos` poles (risk of pole pinch/creasing) and softens planes with a single 4th-norm/max clamp + 1 octave of `grain3` + `stratum()`.
- Normals require 4 neighboring `surface()` evaluations in `bake_corner()` (`L213–218`).
- Flora/moss can drift relative to the rock silhouette if queried separately.

**Upgrade:**
- Import `../../stdlib/domains/bedded_rock.wgsl`.
- Replace hero boulders (`i = 0..5`) with `bedrock_vertex(v, 12u..16u, radii, seed, form)` using `form ∈ [2.2, 3.0]` (weathered face to broken outcrop with opposed fracture walls and chipped bedding) and `radii = vec3f(1.16, 0.72, 1.06) * b.w`.
  - Vertex delta: `res = 12` → `5,184` v/rock (`31,104` v total for 6 hero rocks, **−14,976 v** vs current `46,080` v!) or `res = 16` → `9,216` v/rock (`55,296` v, **+9,216 v**) with dramatically crisper fracture walls and zero poles.
- Replace secondary boulders (`i = 6..17`) with `res = 8` (`2,304` v/rock → `27,648` v total, **−9,216 v** vs current `36,864` v) at `form ∈ [1.4, 2.4]`.
- Optional: Replace large river cobbles with `res = 5` (`900` v) or `6` (`1,296` v) at `form = 1.0–1.5` for faceted river-worn slabs.
- **Material & GI synergy:** Feed `bedrock_joint(local_p, radii, seed)` into `solid_fs` and `moss()` to drive calcite veins, wet seep darkening inside bedding cracks, and moss pooling on intact ledges while keeping fresh chip faces clean and bright. Replace finite-difference rock normals with the exact analytical `BedrockVertex.n`.
- **Flora anchoring:** Replace approximate sphere-projected plant roots on boulders with `bedrock_anchor(face, uv, res, radii, seed, form)`.
- **GI/voxel (`inject_cs`):** Either retain baked `Rest` positions (trivial since `BedrockVertex` outputs `(p, n)` directly) or swap the `Rest` chart lookup for cube-face indexing.

### 3.2 Upgrade B — Natural Arch Bridge → `rock_bridge`
**Current defects in `ravine_gorge.wgsl`:**
- `arch()` (`L148–157`) is a `48 × 32` (`9,216` v) tubular loft around a 4-point quadratic Bézier `spine()` from `(1.12, -1.45, -10.66)` to `(5.44, 3.50, -11.46)` with sinusoidal radius noise and unsealed ends.
- `bridge_gap()` (`L312–329`) runs a 24-segment closest-point loop per voxel in `inject_cs`.

**Upgrade:**
- Import `../../stdlib/domains/rock_bridge.wgsl` (depends on `bedded_rock.wgsl`).
- Place `rock_bridge_vertex(i, seed)` via a rigid + slight non-uniform scale transform mapping its local `3.13 m` span / `1.48 m` clearance into the ravine's east-bank recess (`z ≈ -11.0`, rising from rock 9 at `(1.12, -0.24, -10.66)` toward the east wall). Use the sealed `Y = -0.60` bases directly buried in the bed and east wall.
- **Cost:** `36,864` v (**+27,648 v** vs current `9,216` v, only **+5.4%** of `solid_vs` total — more than offset if secondary/hero boulders use `res = 8 / 12`!).
- **Anchor upgrade:** Use `rock_bridge_anchor(uv, seed)` to seat overhanging ferns, hanging roots, and moss cushions precisely on the bridge's daylighted bedding seams and chipped reveal lips.
- **Watch-out:** Verify `Rest` texture capacity if baking `rock_bridge` into `Rest`: `rock_bridge` has `96 × 64 = 6,144` quads (`97 × 64 = 6,208` unique `rb_node` records) vs current arch `48 × 32 = 1,536` quads (`49 × 33 = 1,617` records). That adds `4,591` records; `Rest` is currently `512 × 340` (`87,040` record slots, `86,668` used — **only 372 free slots**). Either widen `Rest` slightly (e.g., `512 × 360`), trim bed chart density slightly, or **evaluate `rock_bridge_vertex` directly in `solid_vs`/`solid_shadow_vs`** (zero `Rest` memory cost, analytical vertex gen at runtime!).
- **Reuse `br_chips` on gorge walls/back wall:** Replacing `grain3` + `sin` ridges in `stratum()` (`ravine_gorge.wgsl:142`) with `br_chips` and/or `bcc_noise` eliminates periodic sine banding on the canyon walls and matches the fracture language of `rock_bridge` and `bedded_rock`.

### 3.3 Upgrade C — Waterfall, Foam, Rings & Mist → `plunge`
**Current defects in `ravine_water_and_post.wgsl`:**
- `fall_vs`/`fall_fs` (`L165–183`) draws a `32 × 64` curved mesh ribbon with 2D `cw_value_noise2` (`veil()`), which shows flat card silhouettes from oblique angles and lacks breakaway droplets/spindrift or shadow casting.
- `wave_cs` (`L18–62`), `veil()`, and `mist_fs` (`L202–221`) maintain three separate ad-hoc density/boil/drift formulas with only partial coupling.
- `mist_fs` only marches starting at `4.5 m` (`L208`) with an analytic ellipsoid `cloud`.

**Upgrade:**
- Import `../../stdlib/domains/plunge.wgsl`.
- Define one shared `Plunge` descriptor matching `ravine_common.wgsl`:
  ```wgsl
  const RAV_PLUNGE = Plunge(LIP, WIDTH, 1.25, 0.0); // LIP=(-0.42, 3.14, -17.4), WIDTH=0.95
  ```
  - Froude scale: `S = clamp(0.95 / 0.72, 0.32, 1.75) = 1.3194`.
  - Exact tight AABB where density is non-zero:
    - `X ∈ [-2.06, +1.22]`
    - `Y ∈ [-0.10, +3.38]`
    - `Z ∈ [-17.72, -14.80]`
- **Three unified call sites from one clock:**
  1. **Volumetric ray-march (`waterfall_pass` / `mist_pass`):** Replace or augment the `fall_vs` ribbon and `mist_fs` plume with an AABB-clipped ray-march of `plunge_density(RAV_PLUNGE, p, t, fp)`. Channels `.x` (intact curtain), `.y` (breakaway droplets/spray), and `.z` (haze/mist) get distinct phase functions and single-scatter shadow taps (`rav_vis`), yielding true parallax, rear filaments, tooth-starved gaps, and crisp anti-aliased droplets at any angle.
  2. **Mirror reflection (`reflected()`):** Query `plunge_density` along the reflected ray instead of `sr_fall_reflect_hit` + `veil()` so the pool reflection matches every slit, droplet burst, and mist wisp identically.
  3. **Pool foam & capillary rings (`wave_cs` or `water_fs`):** Replace the `if r < 5.` loop (`wave_cs:42–60`) with `plunge_foam(RAV_PLUNGE, xz, t, fp)` (or bake its low-freq foam into `Wave` and add live high-freq `plunge_foam` capillary slopes in `water_fs` where `fp` is known per pixel!). This guarantees the pool's bubble raft and impact boil align exactly with the falling curtain's lip-tooth slits.
  4. **GI voxel injection (`inject_cs`):** Replace the analytic `sheet`/`foam` approximation (`ravine_gorge.wgsl:378–386`) with `plunge_density(RAV_PLUNGE, p, 0., CG_PITCH)` so bounced whitewater light matches the exact curtain silhouette.

### 3.4 Optional Upgrade D — Living Pool Fauna (`river_dace`)
- Importing `stdlib/fauna/river_dace.wgsl` and instancing 8–16 shoaling dace (`length_m ∈ [0.10, 0.16]`, swimming in `z ∈ [-15.0, -7.0]`, `y ∈ [-0.7, -0.18]`) costs `27,648–55,296` vertices and zero `Rest`/VRAM texture overhead, letting the existing underwater refraction and animated `ri_caustic()` pass illuminate swimming fish with anti-aliased cycloid scales and translucent fins.

### 3.5 Net Budget & Integration Risk Check
| Component | Current `ravine_loft` | Upgraded | Delta | Risk / Note |
|---|---:|---:|---:|---|
| Hero boulders (6×) | 46,080 v | 31,104 v (`res=12`) | −14,976 v | Zero poles; exact normals |
| Secondary boulders (12×) | 36,864 v | 27,648 v (`res=8`) | −9,216 v | Zero poles; LOD-safe chips |
| Rock bridge (`arch` → `rock_bridge`) | 9,216 v | 36,864 v | +27,648 v | Transform to match east recess; keep out of `Rest` or grow `Rest` from `512×340` (only 372 free slots!) |
| Waterfall (`fall_vs` ribbon → `plunge` AABB) | 12,288 v | 36 v box + bounded march | −12,252 v | Watch fragment cost of `plunge_density` steps; clip strictly to the tight AABB (`~3.3 × 3.5 × 2.9 m`) |
| **Net solid geometry (no fish)** | **509,952 v** | **~513,408 v** | **+3,456 v (+0.7%)** | Essentially vertex-neutral! |
| **Optional dace shoal (12×)** | 0 v | 41,472 v | +41,472 v | Strictly additive, zero VRAM |

---

## 4. Key Gaps / Watch-Outs Discovered
1. **Include dependency:** `rock_bridge.wgsl` is **not standalone** — it silently requires `bedded_rock.wgsl` to be imported first (`BedrockVertex`, `br_key`, `br_chips`).
2. **`Rest` atlas headroom in `ravine_loft`:** Only **372 unused slots** remain in `512 × 340` (`87,040 - 86,668`). Baking `rock_bridge` directly into `Rest` requires resizing `Rest` (or evaluating `rock_bridge_vertex` directly in VS).
3. **`plunge_density` shadow/march cost:** Each `plunge_density` evaluation invokes `pl_curtain` + `pl_rebound` (multiple 4-birth `pl_drops` and `pl_eddy` calls). In `ravine_loft`, always guard marches with the tight AABB and reuse `plunge_density` with coarse step + mip/footprint `fp` in `mist_fs` (half-res `640×360` `Air` target already exists!) rather than full-res per-pixel marches.
4. **Coordinate orientation:** `plunge` launches strictly along `+Z` (matches `ravine_loft`'s waterfall launching south from `z = -17.4` toward camera!). `rock_bridge` spans along `X` in local metres (`3.13 m` wide) and needs a rigid rotation/scale/translation to match `ravine_loft`'s diagonal climbing east-bank arch.
5. **No `bedded_rock` SDF for `inject_cs`:** `bedded_rock` exposes `bedrock_joint` (seam SDF) and parametric cube-sphere vertices (`bedrock_vertex`), **not** a general 3D boulder SDF. For `inject_cs` voxelization, keep sampling the baked `Rest` chart or evaluate the reciprocal support function `br_block`/`br_outcrop` directly along `normalize(d)`.
