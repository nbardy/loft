# Wave 2 Rescue Spec: `ravine_loft` `6.5/10 → 8.3–8.6/10`

**Author:** Neon-7 (Ravine Backlit Canopy, Warm Bounce & `cam1`/`cam2` Rescue Spec Lead — Wave 1B)  
**Date:** 2026-12-29  
**Inputs Synthesized:** [13_forensics_ravine_cam1.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/13_forensics_ravine_cam1.md), [14_forensics_ravine_lighting.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/14_forensics_ravine_lighting.md), [01_ravine_art_direction_brief.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_neon/01_ravine_art_direction_brief.md), [08_audit_domains_fauna_stdlib.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/08_audit_domains_fauna_stdlib.md), [07_audit_new_botany_stdlib.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/07_audit_new_botany_stdlib.md), plus direct code verification of `scenes/ravine_loft/*`, `scenes/fern_bank/*`, and `stdlib/*`.

**Architectural Invariants:**
- **`0` LOC in `crates/`** (pure `.loft` + `.wgsl` authoring).
- **Zero regression on `scenes/north_shore_v7/`** (shared stdlib edits restricted strictly to physically universal bug fixes; ravine-specific GI sun vectors live in a dedicated `scenes/ravine_loft/ravine_gi.wgsl` module).
- **Bounded compute & memory:** Net solid geometry `+0.7%` (`509,952 → 513,408` v); net botany `+18.9%` (`2.30M → ~2.74M` v after retiring old bamboo/taro/nest); half-res `640×360` planar mirror (`~3.6 MB` VRAM); `plunge` ray-march strictly clipped to a 6-vertex screen-projected AABB (`<10%` screen coverage).

---

## 0. Quantitative Score & Acceptance Target Contract

| Metric (sRGB 0–1, fixed exposure) | Ref (`approach`) | 4C `cam0` | **Target `cam0`** | 4C `cam1` | **Target `cam1`** | 4C `cam2` | **Target `cam2`** |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Visual Score (/10)** | 8.5 | 6.6 | **8.5–8.7** | 5.9 | **8.2–8.5** | 6.5 | **8.4–8.6** |
| **Mean Luma (`Y`)** | 0.267 | 0.215 | **0.250–0.280** | 0.209 | **0.240–0.275** | 0.181 | **0.225–0.260** |
| **Dynamic Range (`p95−p05`)** | 0.600 | 0.519 | **0.575–0.630** | 0.488 | **0.540–0.600** | 0.489 | **0.550–0.610** |
| **Near-Black (`< 3%`)** | 4.8% | 4.5% | **3.0–5.5%** | 5.5% | **2.5–5.0%** | 15.1% | **3.5–6.0%** |
| **Warm Pixels (%)** | 33.3% | 20.6% | **29.0–36.0%** | 19.6% | **26.0–33.0%** | 13.2% | **23.0–30.0%** |
| **Emerald Pixels (%)** | 2.5% | 13.4% | **2.5–5.5%** | 18.3% | **3.0–6.5%** | 11.5% | **3.5–7.0%** |
| **Sharpness (ref scale)** | 0.154 | 0.118 | **≥ 0.140** | 0.064 | **≥ 0.125** | 0.062 | **≥ 0.115** |
| **White Clip (`> 97%`)** | ≤ 0.2% | — | **≤ 0.2%** | — | **≤ 0.2%** | — | **≤ 0.2%** |

---

## 1. Pillar 1 — Backlit Sun Flip, Sky Aperture, Skyline Saddle & Warm GI Rescue

### 1.1 Flip `SUN` to Forward-Through-Canopy (`scenes/ravine_loft/ravine_common.wgsl:3`)

Currently `SUN.z = +0.4396` sits behind `cam0`, forcing both `gf_leaf_light` forward-scatter (`pow(sat(-dot(v, SUN)), 5.0)`) and `sky_fs` solar bloom to evaluate to `0.000000`.

```wgsl
// scenes/ravine_loft/ravine_common.wgsl:3
// normalize(vec3f(0.30, 0.76, -0.58)), elev = 49.33 deg, forward-right through canopy gap.
// At cam0 gap center (0.55, 8.4, -11.8): dot(ray, SUN) = +0.8432 -> fwd^5 = 0.426 (was 0.0000).
const SUN = vec3f(0.2994018, 0.7584845, -0.5788435);
```

### 1.2 Carve the Rear Skyline Saddle (CRITICAL — Prevents Rear Wall from Sealing Sky & Shadowing Sandbar)

Exact projection of `cam0` (`eye=(-0.10,1.40,4.35)`, `aim=(0.71,2.63,-14.8)`, `fov=49°`) to the rear wall plane `z = -17.4` shows rays `v ∈ [0.00, 0.35]` hit `y ∈ [5.81, 13.05] m`. With the current `rear_height(x) = 18.05` (`h_top = 15.05 m`), **the rear rock wall completely blocks the sky gap in `cam0` and `cam2`, AND shadows the east sandbar `bar` at `(2.60, 0.45, -13.65)` whose new `SUN` ray crosses `z = -17.4` at `(x = 4.54, y = 5.36 m)`**.

```wgsl
// scenes/ravine_loft/ravine_common.wgsl:48
// Asymmetric skyline: tall dark west cliff (y_top ≈ 11.4 m) frames the left;
// mossy headwall drops to y_top ≈ 5.5–5.7 m across the waterfall/sky slot and
// to y_top ≈ 4.9 m on the east sun corridor (x > 4.0) so direct SUN clears onto `bar`.
fn rear_height(x: f32) -> f32 {
    let west_cliff = 4.80 * (1.0 - smoothstep(-3.6, -1.1, x));
    let slot_dip   = -1.15 * bell((x - 0.55) / 2.20);
    let east_pass  = -1.95 * smoothstep(1.80, 4.80, x);
    return 9.65 + west_cliff + slot_dip + east_pass + 0.28 * sin(2.4 * x) + 0.14 * cos(5.3 * x);
}
```

- **Companion fix in `scenes/ravine_loft/understory.wgsl:28` (`cleft`):** Replace `(5.86 + 4.64 * h.y) / rear_height(x)` (which assumed `rear_height >= 10.5`) with normalized headwall height `0.54 + 0.40 * h.y` so rear-cliff plants stay anchored on the upper headwall without clamping to `v = 1.0`.
- **Companion fix in `scenes/ravine_loft/ravine_common.wgsl:35` (`wall` brow pinch):** Relax west brow overhang from `mix(width, 1.34, brow)` to **`mix(width, 2.05, brow)`**, widening the upper sky corridor from `6.34 m` to `~7.05 m`.

### 1.3 Open the Golden Dappled Canopy Aperture at `(0.55, 8.4, -11.8)`

Define one shared aperture mask helper in `scenes/ravine_loft/ravine_common.wgsl`:

```wgsl
// Shared sky-slot mask centered at world (0.55, 8.4, -11.8), rx = 1.65 m, rz = 3.20 m
fn canopy_aperture(p: vec3f) -> f32 {
    return bell((p.x - 0.55) / 1.65) * bell((p.z + 11.8) / 3.20);
}
```

Apply identically across all three canopy layers so geometry, sprays, and GI `Opening` agree 100%:

1. **`scenes/ravine_loft/ravine_botany.wgsl:14-21` (`fork_at`, forks `i < 9u`):** Part `f.a` and `f.b` smoothly outward in X and upward in Y out of the central corridor (preserving forks `6` on left and `8` on high-right as ragged silhouetted frame edges):
   ```wgsl
   // Apply to both f.a and f.b inside `if i < 9u`:
   fn part_gap_tip(p: vec3f) -> vec3f {
       let g_ap = exp(-wh_sq((p.z + 11.4) / 3.4));
       let side_ap = select(-1.0, 1.0, p.x >= 0.35);
       let clear_x = 0.35 + side_ap * max(abs(p.x - 0.35), 1.55 * g_ap);
       return vec3f(mix(p.x, clear_x, g_ap), p.y + 0.55 * g_ap, p.z);
   }
   ```
2. **`scenes/ravine_loft/understory.wgsl:64-67` (`place`, overhead sprays `i ∈ [944, 1392)`):** Scale down spray scale inside the aperture by `(1.0 - 0.85 * canopy_aperture(root))` (or push `root.x` outward via `part_gap_tip(root)`) so the 448 extra sprays ring the gap perimeter for backlit lace silhouettes instead of plugging its center.
3. **`scenes/ravine_loft/ravine_gorge.wgsl:367` (`canopy_voxel`):** Multiply cluster extinction `select(.09, .24, i < 9u)` by **`(1.0 - 0.90 * canopy_aperture(ab.n.xyz))`** so `cg_return` / `cg_gather` measure `Opening ≈ 0.65–0.90` directly under the gap.

### 1.4 Dedicated Ravine GI Return Pass (Aligned `SUN` Bounce, Zero Impact on `north_shore_v7`)

`stdlib/lighting/canopy_bake.wgsl:99` hardcodes `suns[]` shared by `scenes/north_shore_v7`. Instead of mutating `canopy_bake.wgsl`, add a 42-line **`scenes/ravine_loft/ravine_gi.wgsl`** (`use wgsl "ravine_gi.wgsl" as rav_gi` in `ravine_loft.loft`, replacing `gi::cg_return` in `pass return_light`):

- Imports `../../stdlib/lighting/canopy_grid.wgsl`, uses the exact `@group(3) @binding(0..3)` layout of `cg_return`, and replaces line 99 with:
  ```wgsl
  // Primary matches ravine SUN; secondary aligns with the open upper gorge sky corridor
  // so sunlit east sandbar `bar` (z ≈ -13.65, x ∈ [1.5, 4.5]) radiates full warm bounce.
  let suns = array(
      vec3f(0.2994018, 0.7584845, -0.5788435),
      normalize(vec3f(0.18, 0.88, -0.15)),
  );
  // Weight 0.70 direct SUN + 0.30 high-sky corridor; boost warm solar exitance slightly
  let irradiance = vec3f(1.45 * sky / 9.0) + vec3f(4.25, 3.72, 2.78) * solar;
  ```

### 1.5 Un-Crush `gorge_light()` GI Bounce & Inject East Sandbar Warm Bounce (`cam2` Right Third)

1. **`scenes/ravine_loft/ravine_common.wgsl:10-15` (`gorge_light`):** Remove the `/(2.12 + max)` crush that erased `cg_gather`'s `2.0–2.4×` multi-scatter gain, and replace the dim green fill `(.028,.036,.025)` with warm-neutral forest canopy fill:
   ```wgsl
   fn gorge_light(g: CgLight, n: vec3f) -> vec3f {
       let fill = vec3f(0.052, 0.054, 0.036) / 0.18
                * (0.86 + 0.24 * (1.0 - n.y)) * (0.58 + 0.42 * g.opening);
       let b_max = max(g.bounce.r, max(g.bounce.g, g.bounce.b));
       // Preserves cg_gather 2.0-2.4x gain while soft-compressing peaks > 1.5
       let bounce = g.bounce / (1.05 + 0.45 * b_max);
       return fill + bounce + 0.85 * SKY * cg_sky(g, n);
   }

   // Physically-anchored warm ochre bounce from sunlit east sandbar `bar` (2.90, 0.35, -13.65)
   // into the east wall recess & bridge soffit (cam2 top-R / mid-R, cam0 arch soffit).
   fn sandbar_bounce(p: vec3f, n: vec3f) -> vec3f {
       let d = vec3f(2.90, 0.35, -13.65) - p;
       let dist2 = dot(d, d) + 2.20;
       let l = d * inverseSqrt(dist2);
       let facing = smoothstep(-0.15, 0.85, dot(n, l)) * smoothstep(-0.30, 0.60, p.y - 0.35);
       return vec3f(0.42, 0.33, 0.18) * (facing * 3.80 / dist2) * smoothstep(0.0, 2.20, p.x);
   }
   ```
   - Add `+ sandbar_bounce(p, n)` into `indirect = RS_PI * (gorge_light(g, n) + sandbar_bounce(p, n))` in both `solid_fs` (`ravine_gorge.wgsl:268`) and `leaf_fs` (`ravine_botany.wgsl:178`) (and `pb::proc_leaf_fs`).
   - Verified lift at `cam2 top-R` bridge soffit `(+2.8, +2.8, -11.2), n=(0,-1,0)`: `dist² = 14.2`, `facing = 0.72` → adds `+(0.081, 0.064, 0.035)` linear irradiance, lifting `top-R` from crushed black (`L = 0.051`, `40.2% < 3%`) to legible bounced limestone (`L ≈ 0.13–0.16`) while contributing `0.0` to the shaded west wall (`p.x <= 0`).

### 1.6 Remove All Four Teal/Emerald Overrides & Restore Golden Backlit Translucency

| File & Line | Current Culprit | Exact Replacement |
|---|---|---|
| `ravine_common.wgsl:23` (`moss_tint`) | `mix(vec3f(.40,.72,1.62), vec3f(1.22,.88,.61), smoothstep(.31,.84,t))` (`4.05×` B/R!) | `mix(vec3f(0.72, 0.78, 0.44), vec3f(1.26, 0.94, 0.52), smoothstep(0.28, 0.82, t))` |
| `ravine_botany.wgsl:189-192` (`organ 2u\|\|3u`) | `lit.rgb * vec3f(.52,.79,1.39) + .32*gloss` | Per-leaf warm variation `mix(vec3f(.86,1.04,.78), vec3f(1.16,1.05,.74), sat(.45*rnd(key+6u)+.25*age))`, reduced gloss `0.14` (and foreground instances migrate to `epiphytes.wgsl` + `cuticle.wgsl` in §3). |
| `ravine_botany.wgsl:202` (underside) | `if dot(n,v)<0. { tint *= vec3f(1.13,1.03,1.51); }` | `if dot(n,v)<0. { tint *= vec3f(1.26, 1.16, 0.64); }` (warm chartreuse-gold backlit undersides!) |
| `ravine_botany.wgsl:194` (`organ 15u`) | `G = 1.83..2.51` | Retired once `river_bamboo.wgsl` replaces bare cylinders (§3.1); fallback `mix(vec3f(.95,1.28,.58), vec3f(1.42,1.65,.95), node)`. |
| `ravine_botany.wgsl:199-203` (`organ < 11u`) | No gap-rim SSS boost | Add `let sss = pow(saturate(dot(-v, SUN)), 3.0) * vis * (0.25 + 0.75 * a.opening); tint += vec3f(0.65, 0.72, 0.16) * sss;` |

### 1.7 Align Volumetric Shafts, Warm Mist Scatter & `sky_fs` Solar Bloom (`scenes/ravine_loft/ravine_water_and_post.wgsl`)

```wgsl
// ravine_water_and_post.wgsl:9-16
const HAZE_SCALE = 0.56;
fn scatter(f: vec2f) -> vec3f {
    return vec3f(0.92, 0.95, 0.88) * f.x + vec3f(0.32, 0.16, -0.05) * f.y;
}
fn shaft(p: vec3f) -> vec2f {
    let roof = p.xz + SUN.xz * ((8.4 - p.y) / SUN.y); // automatically aligned with flipped SUN
    let slit = bell((roof.x - 0.55) / 1.55) * bell((roof.y + 11.8) / 3.10);
    let rim  = bell((roof.x - 1.35) / 0.90) * bell((roof.y + 10.2) / 2.10);
    let beam = SOLAR.y * (0.36 * slit + 0.16 * rim) * smoothstep(0.03, 1.10, p.y);
    return beam * vec2f(1.0, slit * smoothstep(2.4, 7.2, p.y));
}

// ravine_water_and_post.wgsl:203-206 (shared helper `sky_eval(dir)` reused by mirror fallback!)
fn sky_eval(dir: vec3f) -> vec3f {
    let sun_c = saturate(dot(dir, SUN));
    let base = mix(vec3f(0.94, 0.96, 0.86), vec3f(0.66, 0.82, 0.95), saturate(dir.y));
    return base + SOLAR * (0.45 * pow(sun_c, 10.0) + 0.95 * pow(sun_c, 48.0));
}
```

---

## 2. Pillar 2 — `bedded_rock` + `rock_bridge` Swap & `cam1` Forensic Fixes

### 2.1 Replace Smooth UV-Sphere Boulders & Tubular `arch()` with `bedded_rock` + `rock_bridge`

Add imports at top of `scenes/ravine_loft/ravine_loft.wgsl`:
```wgsl
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/domains/rock_bridge.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
```
*(Order mandatory: `rock_bridge.wgsl` depends on `BedrockVertex`, `br_key`, `br_chips` from `bedded_rock.wgsl`.)*

#### Exact Solid Vertex Index Partition (Zero `Rest` Overflow — Frees 16,568 `Rest` Slots!)

`Rest` (`512×340`) currently has only 372 free slots. Evaluating `rock_bridge` and all 18 `bedded_rock` boulders **analytically in `solid_vs` / `solid_shadow_vs`** eliminates UV-sphere poles, gives exact forward-mode normals (`BedrockVertex.n`), keeps `Rest` untouched for bed/walls/rear/cobbles/branches, and stays vertex-neutral (`509,952 → 513,408` v, `+0.68%`):

| Vertex Range (`@builtin(vertex_index)`) | Count | Chart ID | Geometry Generator | Notes |
|---|---:|---:|---|---|
| `0 .. 236,543` | `236,544` | `0` | `Rest` bed (`176×224`) | Unchanged (`bed_node`) |
| `236,544 .. 351,743` | `115,200` | `1, 2` | `Rest` side walls (`120×80` × 2) | Upgrade `stratum()` to `br_chips` + smooth grooves (§2.2) |
| `351,744 .. 376,319` | `24,576` | `3` | `Rest` rear wall (`64×64`) | Uses carved skyline `rear_height(x)` (§1.2) |
| `376,320 .. 417,791` | `41,472` | `23..94` | `Rest` 72 cobbles (`12×9`) | Unchanged |
| `417,792 .. 454,655` | **`36,864`** | `4` | **`rock_bridge_vertex(v, 701u)`** | Analytical 96×64 bedrock arch, sealed bases |
| `454,656 .. 485,759` | **`31,104`** | `5 + hero` | **6 Hero `bedrock_vertex(v, 12u, ...)`** | Rocks **`{0, 2, 3, 4, 5, 6}`** (`5,184` v each; **`rock[4]` promoted to hero!**) |
| `485,760 .. 513,407` | **`27,648`** | `5 + sec` | **12 Secondary `bedrock_vertex(v, 8u, ...)`** | Rocks **`{1, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17}`** (`2,304` v each) |

#### Exact `rock_bridge` World Transform (Verified `cam0` & `cam2` Projection)

```wgsl
const BRIDGE_POS   = vec3f(2.92, 0.35, -11.05);
const BRIDGE_SCALE = vec3f(1.22, 1.38, 1.18); // span = 3.82 m, soffit clearance = 2.04 m
const BRIDGE_YAW   = -0.18;                   // -10.3 deg: left pier at z=-10.70, right at z=-11.38
const BRIDGE_SEED  = 701u;

fn rot_y(v: vec3f, a: f32) -> vec3f {
    let c = cos(a); let s = sin(a);
    return vec3f(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}
fn bridge_to_world(v: BedrockVertex) -> BedrockVertex {
    let wp = BRIDGE_POS + rot_y(v.p * BRIDGE_SCALE, BRIDGE_YAW);
    let wn = normalize(rot_y(v.n / BRIDGE_SCALE, BRIDGE_YAW)); // exact inverse-transpose
    return BedrockVertex(wp, wn);
}
```
- **Verified placement:** Left pier seals at `(+1.00, -0.48, -10.70)` into `rock(9)`/pool bed; right pier seals at `(+4.76, -0.48, -11.38)` into the east wall; open soffit center `(+2.75, 1.15, -11.05)` projects to **`cam0 (0.59, 0.59)`** framing the sunlit sandbar `bar` at `(2.90, 0.45, -13.65)` directly through the opening, and crowns `cam2 top-R` at `(0.77, 0.22)`.

#### Exact `bedded_rock` Boulder Parameters & `cam2` `rock(6)` Shoulder Rescue

```wgsl
fn rock_radii(i: u32) -> vec3f {
    let w = rock(i).w;
    // Raise rock(6) vertical shoulder (+16%) so cam2 top-L stays framed with fractured mossy stone
    let y_scale = select(0.72, 0.84, i == 6u);
    return vec3f(1.16, y_scale, 1.06) * w;
}
fn rock_seed(i: u32) -> u32 { return 1031u + 641u * i; }
fn rock_yaw(i: u32) -> f32  { return RS_TAU * rnd(i + 16u); }
fn rock_form(i: u32) -> f32 {
    // Hero foreground & cam2 rocks: broken weathered outcrops (2.4..3.0); minor submerged stones: 1.5..2.2
    return select(1.6 + 0.6 * rnd(i + 71u), 2.4 + 0.6 * rnd(i + 71u), i <= 8u);
}
fn rock_world_center(i: u32) -> vec3f {
    var p = rock(i).xyz;
    if i == 6u { p.y += 0.14; } // lifts rock(6) shoulder cleanly back into cam2 top-L
    return p;
}
fn rock_to_world(i: u32, v: BedrockVertex) -> BedrockVertex {
    let a = rock_yaw(i);
    return BedrockVertex(rock_world_center(i) + rot_y(v.p, a), normalize(rot_y(v.n, a)));
}
```
- **Per-pixel joint staining & calcite veins in `solid_fs`:** Pass `@location(3) local_p: vec3f` from `solid_vs`. For `id ∈ [5u, 22u]`, evaluate `let jnt = bedrock_joint(i.local_p, rock_radii(id - 5u), rock_seed(id - 5u));` — darken open bedding crevices (`abs(jnt.x) < 0.035`) with wet seep AO (`m.ao *= mix(0.45, 1.0, smoothstep(0.0, 0.04, abs(jnt.x)))`), tint healed veins (`jnt.z`) pale warm calcite, and bias `moss()` cover onto intact upper bedding ledges while keeping fresh chip scars crisp and clean.
- **Exact flora anchoring:** Replace `support(5u + rock_id, uv)` with `rock_to_world(rock_id, bedrock_anchor(face, uv, res, rock_radii(rock_id), rock_seed(rock_id), rock_form(rock_id)))`, and `support(4u, uv)` with `bridge_to_world(rock_bridge_anchor(uv, BRIDGE_SEED))`.
- **GI voxelization (`inject_cs` `geology(p)` in `ravine_gorge.wgsl:331-359`):**
  - Replace the 18-rock `support()` UV lookup with exact ellipsoid-distance proxy `length((p - rock_world_center(i)) / rock_radii(i)) - 1.0` scaled by `min_r` (error `< 0.12 m < CG_PITCH = 0.30 m`).
  - Replace the 24-segment `bridge_gap()` loop with a constant-time local-space `rb_slice` signed distance check in `rot_y(p - BRIDGE_POS, -BRIDGE_YAW) / BRIDGE_SCALE` (5× faster, exact match to the new `rock_bridge` opening!).

### 2.2 Eliminate Hard Rock Creases & Smooth `stratum()` (`ravine_gorge.wgsl:115-120`, `habitat_pages.wgsl:109`)

1. Moving all 18 boulders onto `bedded_rock` completely eliminates the `max(f.x, max(f.y, f.z))` L∞ crease on `rock[3]` and `rock[4]` (and UV-sphere poles!).
2. **Smooth wall strata (`ravine_gorge.wgsl:115-120`)** and unify fracture language with `bedded_rock`:
   ```wgsl
   fn stratum(p: vec3f, d: vec3f) -> vec3f {
       let n_warp = bcc_noise(0.95 * p, 41u).x;
       let phase = dot(p, vec3f(0.22, 3.35, -0.18)) + 0.72 * n_warp;
       // Smooth rounded bedding groove instead of C0 sawtooth max(0, 1 - 4.2|...|)
       let seam = 1.0 - smoothstep(0.0, 0.24, abs(2.0 * fract(0.5 * phase) - 1.0));
       let chip = br_chips(p, mat3x3f(1.42,-0.32,-0.73, 0.21,2.4,-0.33, 0.69,0.38,1.64), vec3f(3.1, 7.4, -2.2)).w;
       let h_raw = 0.032 * sin(RS_PI * phase) - 0.058 * seam * seam + 0.052 * chip;
       // Smooth hyperbolic compression instead of hard clamp(h, -.083, .057)
       let h = 0.075 * h_raw * inverseSqrt(0.075 * 0.075 + h_raw * h_raw);
       let y_fade = smoothstep(0.02, 0.36, sqrt(p.y * p.y + 0.002));
       return p + d * y_fade * h;
   }
   ```
3. **Soft sun terminator (`stdlib/materials/habitat_pages.wgsl:109`):** Change `step(0.0, dot(n_geo, l))` → **`smoothstep(-0.04, 0.06, dot(n_geo, l))`** (universally better across both `ravine_loft` and `north_shore_v7`).

### 2.3 Fix `cam1` Smeared `3:1` Anisotropic Moss & Blurry Upper-Left Rock (`rock[2]`)

1. **Kill `3:1` anisotropic moss noise (`stdlib/materials/habitat_bake.wgsl:109-110`):**
   ```wgsl
   // Replace anisotropic vec2i(96, 32) / vec2i(112, 40) with isotropic + 37-deg rotated octave:
   let qr = vec2f(0.8 * q.x - 0.6 * q.y, 0.6 * q.x + 0.8 * q.y);
   let nap = mix(hp_noise(q, vec2i(64, 64)), hp_noise(qr + 0.37, vec2i(96, 96)),
                 smoothstep(-0.18, 0.18, warp.x)) - 0.5;
   ```
2. **Soften triplanar blend (`stdlib/materials/habitat_pages.wgsl:58-61`):**
   ```wgsl
   // Replace sharp `q = n^4; w = q - min(q)` with smooth normalized pow(|n|, 2.5):
   let an = abs(n);
   let w = an * an * sqrt(an);
   let weights = w / max(w.x + w.y + w.z, 1e-12);
   ```
3. **Crisper karst relief (`stdlib/materials/habitat_bake.wgsl:66, 193`):**
   - Boost karst fine mineral grit (`line 66`): `0.10 * (grit - 0.5) + 0.052 * (quartz - mica)` → **`0.16 * (grit - 0.5) + 0.095 * (quartz - mica)`**.
   - Sharpen `hp_m2` slope damping (`line 193`) for rock/moss: pass `k_damp = select(0.009, 0.0035, kind == 0u)` → `0.49 * g * inverseSqrt(k_damp * scale + dot(g, g))`.
4. **Eliminate `2.99×` magnification blur on close `cam1` rock (`rock[2]`, `wall(-1)`) in `scenes/ravine_loft/ravine_gorge.wgsl:230-248` (`solid_fs`):**
   - Double karst chart sampling frequency locally in `solid_fs` (**zero change to `north_shore_v7`**): for `kind == 0u` (`!bed`), call `hp_read_biplanar(Pigment, Relief, Linear, 0u, p * 2.0, n_tri, v, fp * 2.0, 0.78)` — halves world period from `1.024 m` → **`0.512 m` (`2.0 mm/texel`)** while maintaining exact Nyquist mip selection!
   - Use screen-space geometric normal `let n_tri = select(n, unit(cross(dpdx(p), dpdy(p))) * sign(dot(cross(dpdx(p), dpdy(p)), n) + 1e-6), i.id >= 4u);` for boulder/bridge triplanar weights so projection transitions never swim across interpolated vertex normals.
   - Layer an analytic **`bcc_noise` 3D micro-detail octave** (`1–4 mm` scale) faded cleanly by `micro_fade = 1.0 - smoothstep(0.002, 0.009, fp)`:
     ```wgsl
     let micro_fade = 1.0 - smoothstep(0.002, 0.009, fp);
     if micro_fade > 0.0 && !bed {
         let b1 = bcc_noise(p * 42.0, 11u);
         let b2 = bcc_noise(p * 110.0, 29u);
         let grad = 0.042 * b1.yzw + 0.022 * b2.yzw;
         let g_tan = grad - n * dot(n, grad);
         base.n_shaded = unit(base.n_shaded - micro_fade * g_tan);
         base.albedo *= 1.0 + micro_fade * (0.20 * b1.x + 0.12 * b2.x);
         base.rough = saturate(base.rough - micro_fade * 0.07 * b2.x);
     }
     ```
   - For moss cover (`ravine_gorge.wgsl:239`), evaluate colony boundary using `n_tri.y` + isotropic `bcc_noise(p * 4.5, 7u).x` + near-field micro-tuft `bcc_noise(p * 36.0, 19u).x` instead of letting coarse mip-banded `m.height` steer the mask.

### 2.4 Five-Part Fix for the `cam1` Pale Waterline Sliver

1. **Smooth air-coat onset (`stdlib/materials/river_interface.wgsl:37`):**
   ```wgsl
   // Replace hard step(0.0, h_above_water) with 2.5 cm smooth feather into waterline:
   let coat = tide * smoothstep(0.0, 0.025, h_above_water) * (1.0 - smoothstep(0.08, 0.22, h_mod));
   ```
2. **Replace raw `SKY` wet-coat glare with canyon-occluded reflection (`scenes/ravine_loft/ravine_gorge.wgsl:268-269`):**
   Pass an occluded wet-film reflection environment into `hp_lit`'s `sky_rgb` parameter instead of raw `SKY = (0.60, 0.78, 0.94)`:
   ```wgsl
   let r_wet = reflect(-v, unit(mix(n, m.n_shaded, 0.25)));
   let sky_up = smoothstep(-0.05, 0.22, r_wet.y);
   let wet_crown = mix(vec3f(0.024, 0.042, 0.018), vec3f(0.11, 0.14, 0.045), saturate(0.35 + g.opening));
   // Scale by contact AO (`m.ao * i.n.w`) and blend toward pool ambient inside h ∈ [0, 0.025]
   let wet_env = (wet_crown + 0.30 * g.bounce + SKY * (cg_sky(g, r_wet) * sky_up)) * (m.ao * i.n.w);
   let edge_match = mix(gorge_light(g, UP) * 0.45, wet_env, smoothstep(0.0, 0.025, h));
   let rgb = hp_lit(material, m.n_shaded, n, v, l, vis * flux, indirect, edge_match, 1.0, wet);
   ```
3. **Feather the `h < 0.49` wave-height discontinuity (`scenes/ravine_loft/ravine_gorge.wgsl:250`):**
   ```wgsl
   h -= ri_level(Wave, p.xz, ORIGIN, STEP, 0.0) * (1.0 - smoothstep(0.35, 0.49, h));
   ```
4. **Guard meniscus spikes & refine water mesh near boulders (`scenes/ravine_loft/ravine_water_and_post.wgsl:69, 154`):**
   - Clamp `let d = max(0.05, length(slope));` and multiply `rim` by `smoothstep(0.0, 0.015, depth)`.
   - Upgrade `water_vs` from `127×255` (`10 cm`, `194,310` v) to **`160×320`** (`307,200` v) with piecewise-linear density concentrating `~4 cm` quads across the foreground/midground pool `x ∈ [-3.2, +3.6], z ∈ [-17.5, +2.5]` so water triangles conform tightly to every boulder shore.
5. **Preserve dark wet splash band (`8–16 cm` above `y = 0`):** With `wet_env` occluded by `m.ao * i.n.w` and `wet.x` darkening rock albedo by `1 - 0.58 * wet.x`, rocks exhibit a rich dark glossy capillary splash band right down to the meniscus with zero pale cyan seam across `sr_aa`'s media wall.

---

## 3. Pillar 3 — New Botany Stdlib, Volumetric `plunge.wgsl` Waterfall & Half-Res Planar Mirror

### 3.1 Procedural Botany Integration (`scenes/ravine_loft/ravine_proc_botany.wgsl`)

To avoid both the `understory.wgsl` filename collision and `@group(3)` binding overflow in `ravine_loft.wgsl`, author a dedicated self-contained shader module **`scenes/ravine_loft/ravine_proc_botany.wgsl`** (`use wgsl "ravine_proc_botany.wgsl" as pb` in `ravine_loft.loft`).

**Exact Import Order inside `ravine_proc_botany.wgsl`:**
```wgsl
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
//@import "../../stdlib/lighting/canopy_grid.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/domains/rock_bridge.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/epiphytes.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"
//@import "../../stdlib/botany/river_bamboo.wgsl"
//@import "../../stdlib/botany/maidenhair.wgsl"
//@import "../../stdlib/botany/stream_orchid.wgsl"
//@import "../../stdlib/botany/washed_leaf.wgsl"
//@import "../../stdlib/botany/ribbon_grass.wgsl"
//@import "ravine_common.wgsl"
```

#### Instance Table & Species Roster (`table(ProcInst, row: ProcInstRow, capacity: 1360)`, `64 KB`)

`struct ProcInstRow { root_size: vec4f, normal_kind: vec4f, extra: vec4f }`  
*(Computed once `on load` in `pb::grow_proc_inst`, using exact `bedrock_anchor`, `rock_bridge_anchor`, `floor_site`, and `on_wall` so zero stems float or clip!)*

| Species / Stdlib Module | Instances | Verts / Inst | Total Verts | Placement & Art-Direction Role |
|---|---:|---:|---:|---|
| **`river_bamboo.wgsl`** | 16 | `13,824` | `221,184` | East bank (`z ∈ [-9.5, +3.2]`, `height 4.2–6.4 m`, varied lean). Replaces bare `bamboo()` cylinders & `i=1392..1711` sprays! |
| **`maidenhair.wgsl`** | 14 | `9,216` | `129,024` | Damp vertical west/east cliff ledges, arch flanks & waterfall cove (`size 0.42–0.78 m`). Delicate backlit scalloped fans. |
| **`epiphytes.wgsl` (`0u` nest, `1u` taro, `2u` palm)** | 16 / 12 / 4 | `3,456` | `110,592` | Hero foreground boulders (`rock[0,2,3,4,6]` via `bedrock_anchor`), arch lips (`rock_bridge_anchor`) & right bank (1 dry golden-tan palm frond!). Replaces flat `rs_nest`/`rs_taro` cutouts! |
| **`stream_orchid.wgsl`** | 5 | `6,912` | `34,560` | Foreground left mossy ledges (`rock[2,3,4]` via `bedrock_anchor`, `size 0.24–0.36 m`). Delicate rose-pink/amber wildflower accents. |
| **`washed_leaf.wgsl`** | 96 | `384` | `36,864` | Soaked fallen leaves (`wet ∈ [0.85, 1.0]` at waterline/cobbles; `[0.35, 0.70]` on foreground moss tops & sandbar). |
| **`ribbon_grass.wgsl`** | 12 (8 narrow, 4 broad) | `4,608` | `55,296` | Shallow submerged creek bed (`y ∈ [-0.45, -0.08]`, `z ∈ [-11.5, +1.5]`). Downstream flow-lagged blades under water refraction. |
| **`bryophyte_vertex` + `star_moss_vertex`** (`stdlib/botany/understory.wgsl`) | 640 + 512 | `252` / `192` | `259,584` | **3D volumetric moss cushions** anchored via `bedrock_anchor` / `rock_bridge_anchor` along `rock[0,2,3,4,6]` grazing silhouettes & arch crest — directly solving `cam1` smooth-rock silhouette & `Sharpness`! |
| **Total `proc_botany` Pass** | **1,315** | — | **`847,104`** | **Retires `~410k` old bamboo/taro/nest verts → net botany delta `+437k` v (`+18.9%`)** |

#### Mandatory Uniform-Flow Shading & `cuticle.wgsl` Contract (`pb::proc_leaf_fs`)

1. **Compute derivatives BEFORE branching on `kind`** (identical to `scenes/fern_bank/surface.wgsl:275-285`):
   ```wgsl
   let dp_x = dpdx(i.p); let dp_y = dpdy(i.p);
   let du_x = dpdx(i.uv); let du_y = dpdy(i.uv);
   let hand = select(-1.0, 1.0, du_x.x * du_y.y >= du_y.x * du_x.y);
   let across = unit(dp_x * du_y.y - dp_y * du_x.y) * hand;
   let along  = unit(dp_y * du_x.x - dp_x * du_y.x) * hand;
   let du = abs(du_x) + abs(du_y);
   let fp = max(du.y, 0.22 * du.x);
   ```
2. **Route by `kind`:**
   - `kind ∈ {0u,1u,2u,3u}`: `understory_leaf(...)` → `cuticle(...)` for `0u`
   - `kind ∈ {6u,7u,8u,9u}`: `epiphyte_leaf(...)` → **`cuticle(...)`** for `6u, 7u, 8u` (wet dew beads + crisp veins + Toksvig GGX broadening!)
   - `kind == 10u`: `maidenhair_leaf(...)`; `kind == 11u`: linear albedo `(0.018, 0.012, 0.008)`, `trans = 0`, `rough = 0.39`
   - `kind ∈ {12u..16u}`: `stream_orchid_leaf(...)` + `cu_bead` moisture droplets on upper petals
   - `kind ∈ {17u, 18u}`: `ribbon_grass_leaf(..., kind == 18u)` (applies `slope` normal perturbation)
   - `kind ∈ {19u..21u}`: `river_bamboo_leaf(...)`
   - `kind == 22u, 23u`: `washed_leaf_skin(..., wet)` (returns full `Cuticle`!)
3. **Perturb shading normal & shade with unified Ravine GI + Two-Sided Beer-Lambert Backlighting + Wet Dielectric Film:**
   ```wgsl
   let n_s = unit(front - across * c.slope.x - along * c.slope.y);
   let nl = dot(n_s, SUN);
   let fwd_lobe = pow(saturate(dot(-v, SUN)), 5.0);
   let direct = vis * SOLAR * (
       t.albedo * max(0.0, nl) * (1.0 / RS_PI)
     + t.transmission * (max(0.0, -nl) + 0.55 * fwd_lobe) * (1.0 / RS_PI)
   );
   let ind_front = gorge_light(a, n_s) + sandbar_bounce(i.p, n_s);
   let ind_back  = gorge_light(b, -n_s) + sandbar_bounce(i.p, -n_s);
   let indirect = t.albedo * ind_front + t.transmission * ind_back;
   // Specular: cuticle wax + separate wet dielectric film lobe (`c.film`, F0 = 0.02037)
   let spec_wax  = vis * SOLAR * hp_ggx(n_s, v, SUN, unit(v + SUN), max(0.18, t.rough), 0.027);
   let spec_film = c.film * (vis * SOLAR * hp_ggx(n_s, v, SUN, unit(v + SUN), 0.11, 0.02037)
                           + SKY * (a.opening * hp_fresnel(0.02037, dot(n_s, v)) * 0.45));
   // Moss cushion velvet rim scatter (kind == 2u) — zero specular gloss, warm olive tips
   let velvet = select(0.0, 0.22 * pow(1.0 - saturate(dot(front, v)), 4.0), kind == 2u);
   ```
4. **Shadow parity:** `pb::proc_leaf_shadow_vs` invokes the exact same vertex generator with identical `(seed, root, n, size, rav_time())` and projects via `sun_clip(p)`.
5. **Retire legacy duplicates in `ravine_botany.wgsl` / `understory.wgsl`:** Skip emitting old `bamboo()` (`q ∈ [1584, 2736)`), old bamboo sprays (`i ∈ [1392, 1712)`), and old foreground `rs_nest`/`rs_taro` (`i ∈ [320, 592)`) so zero plastic cutouts or bare poles remain.

### 3.2 Volumetric Waterfall, Foam & Capillary Rings (`stdlib/domains/plunge.wgsl`)

Import `../../stdlib/domains/plunge.wgsl` into `ravine_loft.wgsl` and define one shared descriptor:

```wgsl
const RAV_PLUNGE = Plunge(LIP, WIDTH, 1.25, 0.0); // LIP=(-0.42,3.14,-17.4), WIDTH=0.95, S=1.3194
// Exact tight non-zero AABB: X ∈ [-2.06, +1.22], Y ∈ [-0.10, +3.38], Z ∈ [-17.72, -14.80]
```

**Four unified call sites driven by `rav_time()`:**
1. **`plunge_march(bg, e, d, limit, step_m, fp)` (adapted from `scenes/fern_bank/spray.wgsl:15-58`):**
   - Exact ray-AABB clip against `[lo, hi]` with `enter = max(0, max3(tmin))`, `leave = min(limit, min3(tmax))`; immediate return if `enter >= leave`.
   - Step count `u32(clamp(ceil((leave - enter) / (S * step_m)), 1.0, 96.0))` (`step_m = 0.036` primary, `0.065` mirror).
   - At each sample `p`: `let dens = plunge_density(RAV_PLUNGE, p, t, fp);` (`x` intact curtain, `y` breakaway spray, `z` fine mist).
   - **Self-shadowing 3-tap optical thickness** along `steep = unit(UP + 0.43 * SUN + vec3f(0, 0, 0.286))` at offsets `{0.021, 0.056, 0.133}` → `open = exp(-dot(0.035*f + 0.052*m + 0.104*dp, vec3f(0.847, 0.486, 0.174)))`.
   - **Anisotropic forward + overhead illumination:** `let src = gorge_light(cg_sample(..., p, UP), UP) * vec3f(1.25, 1.28, 1.26) + SOLAR * rav_vis(p, UP) * (0.38 + 0.88 * pow(saturate(dot(SUN, d)), 6.0));` weighted by `mix(vec3f(0.14, 0.25, 0.30), vec3f(1.12, 1.09, 1.04), open)` and curtain web whitening `web = 0.84 + 0.49 * smoothstep(3.7, 21.6, dens.x)`.
   - Returns `vec4f(light, 1.0 - tr)` (premultiplied radiance + opacity).
2. **6-vertex screen-projected AABB proxy (`plunge_box_vs` / `plunge_box_fs`, replacing `fall_vs` / `fall_fs`):**
   - `plunge_box_vs` projects all 8 corners of `RAV_PLUNGE`'s AABB through `rav_camera()`, computes clamped NDC `[min_xy, max_xy]` (fallback full-screen if any corner `w <= 0.1`), and emits 2 triangles (`6` vertices total!).
   - `plunge_box_fs` computes `limit = min(opaque_dist, water_dist)` from `Opaque.a` + `FlowZ`, calls `plunge_march(...)`, and alpha-composites (`blend: alpha`, premultiplied or unpremultiplied) onto `WaterLayer`. Foreground rocks, ferns, and water surface occlude the curtain cleanly with zero flat-card edges!
3. **Live per-pixel foam & capillary ring slopes in `water_fs` (`ravine_water_and_post.wgsl:150-185`):**
   - Call `let pf = plunge_foam(RAV_PLUNGE, p.xz, rav_time(), pixel);` directly in `water_fs`.
   - Add `pf.yz` directly into water surface slope `grad += pf.yz;` (gives 3 crisp footprint-filtered capillary-gravity ring waves `k = 19.7, 43.1, 117.3` radiating from the exact impact line!).
   - Blend `pf.x` aerated whitewater bubble raft & plunge collar (`foam_rgb = (0.78 + 0.16 * n.y) * spray_sources(p, -v)`) cleanly onto the water surface, bridging the falling sheet into the pool without a harsh horizontal dark line!
   - Simplify `wave_cs` by removing the redundant `if r < 5.` 8-parcel foam loop (keeping only ambient waves + boulder wakes in `Wave`).
4. **GI voxel injection (`inject_cs` in `ravine_gorge.wgsl:378-386`):**
   - Replace the analytic `sheet`/`foam` formula with `let pd = plunge_density(RAV_PLUNGE, p, 0.0, CG_PITCH); let alpha = saturate(1.0 - exp(-CG_PITCH * dot(pd, vec3f(0.45, 0.35, 0.20))));` so bounced whitewater radiance in `Vox` matches the volumetric curtain identically.

### 3.3 Half-Res Planar Mirror Pool Reflection (`640×360`) & Two-Leg Mist Unity

Add two half-res targets to `ravine_loft.loft`:
```loft
target MirrorColor: rgba16f 640x360
target MirrorZ: depth32f 640x360
```

#### Exact Mirror Projection (`mirror_clip`, adapted from `scenes/fern_bank/view.wgsl:76-87`)
Reflect world vertices across mean water plane `y = 0` (`p_m = vec3f(p.x, -p.y, p.z)`) and project through `c = rav_camera()` with grazing-horizon vertical expansion so tall overhanging canopy gaps and the waterfall crown never clip off the mirror viewport:

```wgsl
fn mirror_clip(c: SrCam, p: vec3f) -> vec4f {
    let p_m = vec3f(p.x, -p.y, p.z);
    let clip = rav_project(c, p_m);
    let horizon = -c.fwd.y / (max(0.015, length(c.fwd.xz)) * c.tan_half_fov);
    let top = clamp(horizon + 0.12, -0.76, 1.29);
    let bottom = min(-1.55, top - 1.94);
    let y = (2.0 * clip.y - clip.w * (top + bottom)) / (top - bottom);
    return vec4f(clip.x / 1.16, y, clip.z, clip.w);
}
fn mirror_uv(c: SrCam, p: vec3f) -> vec2f {
    let cl = mirror_clip(c, p);
    return 0.5 + vec2f(0.5, -0.5) * cl.xy / max(0.001, cl.w);
}
```
- **Mirror passes (`mirror_sky`, `mirror_gorge`, `mirror_botany`, `mirror_proc_botany`):**
  - Vertex shaders simply replace `rav_project(c, p)` with `mirror_clip(c, p)`.
  - Fragment shaders add `if p.y < -0.015 { discard; }` and run at half-res `640×360` (`4×` fewer fragments than main view; `cull: none` handles reflected winding automatically!).
  - `mirror_sky` initializes `MirrorColor` with `sky_eval(mirror_ray)` so open canopy-gap sky slots reflect directly into the pool!

#### Parallax-Corrected Mirror Lookup + Two-Leg Mist/Waterfall Unity (`reflected()` in `ravine_water_and_post.wgsl`)

Replace the old `sr_ssr_hit` + `sr_fall_reflect_hit` + `veil()` inside `reflected(c, p, dir, g)`:

```wgsl
fn reflected(c: SrCam, p: vec3f, dir: vec3f, g: CgLight, eye_dist: f32) -> vec3f {
    let dims = vec2f(textureDimensions(MirrorColor)); // (640, 360)
    let e_m = vec3f(c.eye.x, -c.eye.y, c.eye.z);
    let f_m = vec3f(c.fwd.x, -c.fwd.y, c.fwd.z);
    let speed = dot(f_m, dir);
    let first = dot(p - e_m, f_m);
    let fallback = sky_eval(dir) * (0.25 + 0.75 * cg_sky(g, dir)) + 0.22 * g.bounce;

    // 1. 7-step parallax-corrected depth search on MirrorZ
    var length_m = clamp(0.90 + 0.70 * eye_dist, 0.25, 8.0);
    var best_uv = mirror_uv(c, p + dir * length_m);
    var best_err = 1e4;
    var path = 24.0;
    if speed >= 0.024 {
        var uv = best_uv;
        for (var k = 0u; k < 7u; k++) {
            if any(abs(uv - 0.5) > vec2f(0.5)) { break; }
            let z = textureLoad(MirrorZ, clamp(vec2i(uv * dims), vec2i(0), vec2i(dims) - 1), 0);
            let z_eye = c.near_z * c.far_z / max(1e-5, c.far_z - z * (c.far_z - c.near_z));
            let dist = (z_eye - first) / speed;
            if z >= 0.99999 || dist < 0.002 {
                if best_err < 1e4 { break; }
                path = 24.0;
                if dir.y > 0.33 { break; }
                length_m *= 0.5;
                uv = mirror_uv(c, p + dir * length_m + 0.008 * UP);
                best_uv = uv;
                continue;
            }
            let err = abs(length_m - dist) / (dist + eye_dist);
            if err < best_err { best_uv = uv; path = dist; best_err = err; }
            if err < 0.002 { break; }
            length_m = clamp(mix(length_m, dist, 0.86), 0.002, 24.0);
            uv = mirror_uv(c, p + dir * length_m);
        }
    }
    path = min(path, 24.0);

    // 2. 7-tap golden-angle Poisson gather with horizon renormalization
    var img = vec3f(0.0);
    var lost = 0.0;
    for (var j = 0u; j < 7u; j++) {
        let a = 2.39996323 * f32(j);
        let xy = best_uv + vec2f(cos(a), sin(a)) * sqrt(f32(j)) * 0.72 / dims;
        let px = clamp(vec2i(xy * dims), vec2i(0), vec2i(dims) - 1);
        let z = textureLoad(MirrorZ, px, 0);
        let tap = textureLoad(MirrorColor, px, 0).rgb;
        img += select(fallback, tap, z < 0.99999);
        lost += f32(z >= 0.99999);
    }
    var surf = img / 7.0;
    if lost < 7.0 {
        let horizon = 1.0 - smoothstep(0.03, 0.26, dir.y);
        surf = max(vec3f(0.0), mix(surf, (img - lost * fallback) / (7.0 - lost), horizon));
    }
    let edge = smoothstep(0.46, 0.50, max(abs(best_uv.x - 0.5), abs(best_uv.y - 0.5)));
    surf = mix(surf, fallback, edge);

    // 3. TWO-LEG UNITY: Integrate reflected volumetric waterfall + reflected mist leg BEFORE Fresnel!
    let fp_refl = 2.0 * (eye_dist + path) * c.tan_half_fov / f32(frame.size.y);
    let wf = plunge_march(p, dir, path, 0.065, fp_refl);
    var rgb = wf.rgb + (1.0 - wf.a) * surf;
    // Reflected humid-air / sunbeam leg (10 midpoint steps along reflected ray)
    let m_len = min(path, 22.0);
    let dt = m_len / 10.0;
    var tr = 1.0; var fog = vec2f(0.0);
    for (var s = 0; s < 10; s++) {
        let q = p + dir * ((f32(s) + 0.5) * dt);
        let d_pl = q - plunge();
        let cloud = 0.52 * exp(-1.47 * dot(d_pl.xz, d_pl.xz) - 2.23 * d_pl.y * d_pl.y);
        let haze  = 0.0038 + 0.043 * exp(-0.074 * dot(d_pl.xz, d_pl.xz) - 0.27 * max(0.0, d_pl.y));
        let sigma = HAZE_SCALE * haze + cloud;
        let w = 1.0 - exp(-dt * sigma);
        fog += tr * w * (shaft(q) + vec2f(0.066 + 0.50 * cloud / max(sigma, 1e-5), 0.0));
        tr *= 1.0 - w;
    }
    return rgb * tr + scatter(fog);
}
```
- **Why this permanently fixes `cam2`'s reflection:** Both the falling water (`plunge_march`) and the glowing sunlit mist halo (`shaft`/`scatter`) are integrated along the reflected ray *before* `water_fs` weights by `sr_fresnel_water(dot(v, n))`, and then `mist_pass`/`finish_pass` applies the near eye-to-pool air leg once afterward — zero "bright white sticker on dark glass" artifact, zero SSR holes behind foreground rocks, and 100% phase-locked waterfall slits!

---

## 4. Updated `scenes/ravine_loft/ravine_loft.loft` Schedule DAG

New modules: `use wgsl "ravine_gi.wgsl" as rav_gi`, `use wgsl "ravine_proc_botany.wgsl" as pb`.  
New targets: `target MirrorColor: rgba16f 640x360`, `target MirrorZ: depth32f 640x360`.  
New table: `table(ProcInst, row: ProcInstRow, capacity: 1360)`.

```text
ON LOAD (one-time bakes):
  1. seed_pages        (pg::hp_seed)           -> Raw
  2. filter_pages      (pg::hp_filter)         -> Pigment, Relief
  3. rest_sites        (s::rest_cs)            -> Rest (bed, walls, rear, cobbles, branches)
  4. inject            (s::inject_cs)          -> Vox (uses bedded_rock/bridge/plunge proxies)
  5. reduce            (gi::cg_reduce)         -> Coarse
  6. return_light      (rav_gi::rav_return_cs) -> Exitant (aligned SUN + sky corridor!)
  7. gather            (gi::cg_gather)         -> Bounce, Opening
  8. grow_flora        (s::grow_flora)         -> Flora, Instances (legacy canopy/vines/ferns)
  9. grow_proc_inst    (pb::grow_proc_inst)    -> ProcInst (1,315 anchored stdlib plants + 3D moss)

PER FRAME:
 10. waves             (s::wave_cs)            -> Wave (ambient waves + boulder wakes)
 11. shadow_terrain    (s::solid_shadow_vs)    -> SunShadow (513,408 v: Rest + bridge + 18 bedded_rock)
 12. shadow_botany     (s::leaf_shadow_vs)     -> SunShadow (legacy canopy/vines)
 13. shadow_proc       (pb::proc_shadow_vs)    -> SunShadow (847,104 v: bamboo/epiphytes/maidenhair/moss)
 14. mirror_sky        (s::mirror_sky_fs)      -> MirrorColor (640x360)
 15. mirror_gorge      (s::mirror_solid_vs/fs) -> MirrorColor, MirrorZ (513,408 v)
 16. mirror_botany     (s::mirror_leaf_vs/fs)  -> MirrorColor, MirrorZ
 17. mirror_proc       (pb::mirror_proc_vs/fs) -> MirrorColor, MirrorZ (847,104 v)
 18. sky               (s::sky_fs)             -> ColorHdr (with warm sun-gap bloom)
 19. botany_pass       (s::leaf_vs/fs)         -> ColorHdr, DepthBuf
 20. proc_botany_pass  (pb::proc_vs/fs)        -> ColorHdr, DepthBuf (847,104 v, cuticle + wet film)
 21. gorge_pass        (s::solid_vs/fs)        -> ColorHdr, DepthBuf (513,408 v)
 22. water_pass        (s::water_vs/fs)        -> WaterLayer, FlowZ (307,200 v, MirrorColor/Z + plunge_foam)
 23. plunge_pass       (s::plunge_box_vs/fs)   -> WaterLayer (6 v AABB proxy, blend: alpha, volumetric plunge)
 24. mist_pass         (s::mist_fs)            -> Air (640x360, warm aligned sunbeam shaft)
 25. finish_pass       (s::finish_fs)          -> Swapchain (sr_aa + bilateral Air + ACES)
```

---

## 5. Staged Wave 3 Implementation Plan & Mandatory Look Gates

Execute in **3 staged commits** (single batch-edit + compile-once per stage per `AGENTS.md` rules; render `cam0`/`cam1`/`cam2` at `1280×720` after each stage):

1. **Stage A — Lighting, Skyline Saddle, Canopy Gap & Teal/GI Rescue (§1 + §2.3/2.4 stdlib material fixes):**
   - Files: `ravine_common.wgsl`, `ravine_gi.wgsl` (new), `ravine_botany.wgsl`, `ravine_gorge.wgsl` (wet-env + micro-detail + `2×` karst), `ravine_water_and_post.wgsl` (`shaft`/`scatter`/`sky_eval`), `understory.wgsl` (`cleft` + spray aperture), `stdlib/materials/{habitat_bake,habitat_pages,river_interface}.wgsl`.
   - **Gate A:** `cam0` shows bright golden sky slot & backlit foliage rim (`Warm% ≥ 27%`, `Emerald% ≤ 6%`, `Mean Luma ≥ 0.245`); `cam2` `Black<3% ≤ 6.5%`; `cam1` waterline pale sliver & moss streak gone.
   - **Regression check:** Verify `scenes/north_shore_v7/` builds cleanly (zero broken imports or `canopy_bake` changes).

2. **Stage B — `bedded_rock` + `rock_bridge` Geometry Swap (§2.1–2.2):**
   - Files: `ravine_loft.wgsl`, `ravine_gorge.wgsl`, `understory.wgsl` (`bedrock_anchor` / `rock_bridge_anchor`), `ravine_loft.loft` (`513,408` v).
   - **Gate B:** `cam0` right arch clearly shows open hollow passage with sunlit sand strip visible through it; `cam1` foreground `rock[3]`/`rock[4]` have zero L∞ creases and crisp chipped strata; `cam2 top-L` framed cleanly by `rock[6]`.

3. **Stage C — `ravine_proc_botany.wgsl` + `plunge.wgsl` Waterfall + Half-Res Planar Mirror (§3–4):**
   - Files: `ravine_proc_botany.wgsl` (new), `ravine_water_and_post.wgsl` (`plunge_march`, `plunge_box_vs/fs`, `plunge_foam`, `mirror_clip`, `reflected()`), `ravine_gorge.wgsl` (mirror VS + `plunge_density` in `inject_cs`), `ravine_botany.wgsl` (mirror VS + retire old bamboo/taro/nest), `ravine_loft.loft` (full DAG).
   - **Gate C (Final 8.3–8.6/10 Acceptance):**
     - All 3 cameras meet Section 0 quantitative table (`cam0 ≥ 8.5`, `cam1 ≥ 8.2`, `cam2 ≥ 8.4`, `White>97% ≤ 0.2%`).
     - `cam1` native crop shows physical 3D moss cushions breaking grazing boulder silhouettes (`Sharpness ≥ 0.125`), wet glossy dark splash band, and crisp orchid/washed-leaf accents.
     - `cam2` native crop shows volumetric waterfall flowing seamlessly into foam collar + capillary rings + misty two-leg reflection with zero pasted-strip seam and zero crushed right-third void.
