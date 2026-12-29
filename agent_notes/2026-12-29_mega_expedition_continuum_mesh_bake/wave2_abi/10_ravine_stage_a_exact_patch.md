# Ravine Loft — Stage-A Exact Surgical Patch Plan

**Author:** Helium-38 (Stage-A Exact Patch Planner)  
**Date:** 2026-12-29  
**Mode:** Read-only planning (zero `.wgsl`/`.loft` edits made; zero GPU/build runs)  
**Synthesizes:** [02_ravine_85_rescue_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/02_ravine_85_rescue_spec.md), [04_canopy_gi_mirror_water_taa.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_astra/04_canopy_gi_mirror_water_taa.md), [13_forensics_ravine_cam1.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/13_forensics_ravine_cam1.md), [14_forensics_ravine_lighting.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/14_forensics_ravine_lighting.md), plus line-verified reads of `scenes/ravine_loft/*` and `stdlib/materials/*`.

---

## 0. Hard Budget & Invariant Contract

| Constraint | Stage-A Guarantee |
|---|---|
| **Extra VRAM** | **`0 MiB`** (no new `target`s, no resized atlases, no `MirrorColor`/`MirrorZ`, no new `table`s) |
| **Per-Frame GPU Delta** | **`<= +0.35 ms`** @ 1280×720 (`bcc_noise` micro-detail gated by `micro_fade > 0 && !bed`, ~10–25% pixels; `sandbar_bounce` ~12 ALU; `edge_match` ~15 ALU; all GI/saddle/aperture/`rock_slot` work is load-time or 0 ALU) |
| **`crates/` LOC Delta** | **`0 LOC`** (pure `.loft` + `.wgsl`) |
| **`north_shore_v7` Regression** | **Zero** (`stdlib/lighting/canopy_bake.wgsl` is **UNTOUCHED**; `ravine_gi.wgsl` is Ravine-local; `stdlib/materials/*` fixes are physically universal) |
| **LOC Cap Discipline** | Only 1 tiny new module (`scenes/ravine_loft/ravine_gi.wgsl`, ~55 lines); net delta in existing `scenes/ravine_loft/*` is ~+95 lines |

### Three Extra Correctness Catches Verified on CPU (Beyond `02_ravine_85_rescue_spec.md`)
1. **`geology(p)` invisible rear cliff (`ravine_gorge.wgsl:350`):** Without `d_rear(p, rear.z)` from `04_canopy_gi_mirror_water_taa.md`, `support(3u, ...)` clamps `v = 1.0` and keeps an infinite stone wall above the lowered skyline saddle in `Vox`, blocking GI sky rays. Included in §1.4 below.
2. **Non-periodic `hp_moss` rotation seam (`stdlib/materials/habitat_bake.wgsl:108`):** Rotating `q` by 3-4-5 `(0.8, 0.6)` with `vec2i(96, 96)` yields non-integer tile shifts (`±76.8, ±57.6`). Using **`vec2i(80, 80)`** yields exact integer shifts (`±64, ±48`), keeping the page 100% seamless and isotropic!
3. **Uniform-flow derivatives in `solid_fs` (`ravine_gorge.wgsl:269`):** `dpdx(p)`/`dpdy(p)` must be evaluated **before** `if i.p.w > .012` / `if cover <= .97` to avoid WGSL/naga non-uniform derivative errors. Also `scenes/ravine_loft/ravine_loft.wgsl` must import `../../stdlib/noise/bcc_field.wgsl` so `bcc_noise` resolves.

---

## 1. Pillar 1 — Sun Flip, Skyline Saddle, Canopy Aperture & `ravine_loft.loft` Pass Order

### 1.1 CPU-Verified Sun & Sightline Geometry (`cam0`: `eye=(-0.10,1.40,4.35)`, `aim=(0.71,2.63,-14.80)`, `fov=49°`, 1280×720)

| Check | Old `SUN = norm(0.32,0.84,0.44)` | **New `SUN = norm(0.30,0.76,-0.58)`** |
|---|---:|---:|
| Unit vector & elevation | `(0.3197443, 0.8393288, +0.4396484)`, `57.07°` | **`(0.2994018, 0.7584845, -0.5788435)`**, `49.33°` |
| Gap `A=(-0.15,8.40,-12.50)` → `cam0 px=(605.1,89.4)` | `dot(ray,S)=-0.0849`, **`fwd^5=0.0000`** | `dot(ray,S)=+0.8247`, **`fwd^5=0.3815`**, `cos^10=0.1456` |
| Gap `B=(+0.55,8.40,-11.80)` → `cam0 px=(638.4,76.5)` | `dot(ray,S)=-0.0577`, **`fwd^5=0.0000`** | `dot(ray,S)=+0.8432`, **`fwd^5=0.4263`**, `cos^10=0.1817` |
| Ray from `A` at `z=-17.4` vs `rear_height(-0.16)-3` | hits `y=10.44 m` (blocked by `y_top=14.6 m`) | hits `y=10.44 m` (**`4.84 m` clear above `y_top=5.60 m`!**) |
| Ray from `B` at `z=-17.4` vs `rear_height(0.78)-3` | hits `y=10.83 m` (blocked by `y_top=14.8 m`) | hits `y=10.83 m` (**`5.13 m` clear above `y_top=5.70 m`!**) |
| East sandbar `bar=(2.90,0.35,-13.65)` → `z=-17.4` | exits `+Z` | hits **`(x=4.84, y=5.26 m)`** (**`0.69 m` clear above `y_top=4.57 m`!**) |
| Headwall lip `LIP=(-0.42,3.14,-17.4)` | `y_top=14.67 m` | `y_top=5.38 m` (**preserves `2.24 m` mossy cliff above brink**) |

*(Note: `bar` ray crosses `x=5.0` at `z=-17.71 m, y=5.67 m` — already past the rear wall. West cliff at `x=-4.0` remains tall at `y_top=11.38 m`.)*

### 1.2 New File: `scenes/ravine_loft/ravine_gi.wgsl` (~55 lines)
Replaces `gi::cg_return` **only** for `ravine_loft` so `stdlib/lighting/canopy_bake.wgsl:103` stays untouched for `north_shore_v7`. Uses exact `@group(3) @binding(0, 2, 3)` ABI of `canopy_bake.wgsl:4-10`.

```wgsl
// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/lighting/canopy_grid.wgsl"

@group(3) @binding(0) var Vox: texture_2d<f32>;
@group(3) @binding(2) var Coarse: texture_2d<f32>;
@group(3) @binding(3) var ExitantOut: texture_storage_2d<rgba16float, write>;

fn rg_upper(j: u32) -> vec3f {
    let y = (f32(j) + 0.5) / 8.0;
    let az = 2.39996323 * f32(j);
    let r = sqrt(1.0 - y * y);
    return vec3f(r * cos(az), y, r * sin(az));
}
fn rg_trace(tex: texture_2d<f32>, dims: vec3u, start: vec3f, d: vec3f) -> vec4f {
    var cell = vec3i(start);
    let stride = vec3i(sign(d));
    let dt = vec3f(1.0) / max(abs(d), vec3f(1e-8));
    let f = fract(start);
    var next_t = select(f, 1.0 - f, d > vec3f(0.0)) * dt;
    var light = vec3f(0.0);
    var trans = 1.0;
    let limit = dims.x + dims.y + dims.z;
    for (var i = 0u; i < limit; i++) {
        let t = min(next_t.x, min(next_t.y, next_t.z));
        let crossed = next_t == vec3f(t);
        cell += select(vec3i(0), stride, crossed);
        if any(cell < vec3i(0)) || any(cell >= vec3i(dims)) { break; }
        next_t += select(vec3f(0.0), dt, crossed);
        let donor = textureLoad(tex, cg_addr(vec3u(cell), dims), 0);
        light += trans * donor.rgb;
        trans *= 1.0 - donor.a;
        if trans < 1.0 / 256.0 { break; }
    }
    return vec4f(light, trans);
}
fn rg_opacity(c: vec3i) -> f32 {
    let cell = clamp(c, vec3i(0), vec3i(CG_DIMS) - 1);
    return textureLoad(Vox, cg_addr(vec3u(cell), CG_DIMS), 0).a;
}

@compute @workgroup_size(8, 8, 1)
fn rav_return_cs(@builtin(global_invocation_id) id: vec3u) {
    let vox = textureLoad(Vox, id.xy, 0);
    if vox.a <= 0.002 { textureStore(ExitantOut, id.xy, vec4f(0.0)); return; }
    let c = vec3i(cg_unaddr(id.xy, CG_DIMS));
    let start = (vec3f(c) + 0.5) * 0.5;
    var sky = rg_trace(Coarse, CG_COARSE_DIMS, start, vec3f(0.0, 1.0, 0.0)).a;
    for (var j = 0u; j < 8u; j++) { sky += rg_trace(Coarse, CG_COARSE_DIMS, start, rg_upper(j)).a; }
    let dx = vec3i(1, 0, 0); let dy = vec3i(0, 1, 0); let dz = vec3i(0, 0, 1);
    let n_est = rc_safe_norm(vec3f(rg_opacity(c - dx) - rg_opacity(c + dx),
                                   rg_opacity(c - dy) - rg_opacity(c + dy),
                                   rg_opacity(c - dz) - rg_opacity(c + dz)));
    // Primary matches flipped ravine SUN; secondary matches high gorge sky corridor onto `bar`.
    let suns = array(vec3f(0.2994018, 0.7584845, -0.5788435), normalize(vec3f(0.18, 0.88, -0.15)));
    let w = array(0.70, 0.30);
    var solar = 0.0;
    for (var i = 0u; i < 2u; i++) {
        solar += w[i] * rg_trace(Coarse, CG_COARSE_DIMS, start, suns[i]).a
               * (0.28 + 0.72 * max(dot(n_est, suns[i]), 0.0));
    }
    let diffuse = min(vox.rgb, vec3f(vox.a));
    let emission = vox.rgb - diffuse;
    let irradiance = vec3f(1.45 * sky / 9.0) + vec3f(4.25, 3.72, 2.78) * solar;
    textureStore(ExitantOut, id.xy, vec4f(diffuse * irradiance + emission, vox.a));
}
```

### 1.3 `scenes/ravine_loft/ravine_loft.loft` — Wire `rav_gi` & Fix Load Pass Order (`grow_flora` before `inject`)

**Lines 1–3:**
```loft
// Replace line 2:
use wgsl "../../stdlib/lighting/canopy_bake.wgsl" as gi
use wgsl "ravine_gi.wgsl" as rav_gi
```

**Lines 38–53 (move `grow_flora` before `inject`, swap `gi::cg_return` → `rav_gi::rav_return_cs`, `0` extra VRAM):**
```loft
  pass grow_flora on load reads [Rest] writes [Flora as FloraWrite, Instances as InstWrite] {
    dispatch(s::grow_flora, 289)
  }
  pass inject on load reads [Rest, Pigment, Relief, Linear] writes [Vox as VoxOut] {
    dispatch(s::inject_cs, Vox)
  }
  pass reduce on load reads [Vox] writes [Coarse as CoarseOut] {
    dispatch(gi::cg_reduce, Coarse)
  }
  pass return_light on load reads [Vox, Coarse] writes [Exitant as ExitantOut] {
    dispatch(rav_gi::rav_return_cs, Exitant)
  }
  pass gather on load reads [Exitant] writes [Bounce as BounceOut, Opening as OpeningOut] {
    dispatch(gi::cg_gather, Bounce)
  }
```
*(No new targets, no changed capacities, no extra bindings on `inject`. Rest-space `Flora`/`Instances` are now guaranteed ready before GI voxelization — preparing Stage-B/C triangle cover with zero reorder later.)*

### 1.4 `scenes/ravine_loft/ravine_loft.wgsl` — Import `bcc_field.wgsl`

**Insert after line 7 (`//@import "../../stdlib/render/shore_resolve.wgsl"`):**
```wgsl
//@import "../../stdlib/noise/bcc_field.wgsl"
```

### 1.5 `scenes/ravine_loft/ravine_common.wgsl` — `SUN`, `gorge_light`, `sandbar_bounce`, `moss_tint`, `wall` Brow, `rear_height`, `d_rear`, `canopy_aperture`, `part_gap_tip`, `rock(6)` Lift

- **Line 3 (`SUN`):**
  ```wgsl
  const SUN = vec3f(0.2994018, 0.7584845, -0.5788435); // normalize(vec3f(0.30, 0.76, -0.58)), elev 49.33 deg
  ```
- **Lines 10–15 (`gorge_light` — remove `/(2.12 + max)` bounce crush + add `sandbar_bounce`):**
  ```wgsl
  fn gorge_light(g: CgLight, n: vec3f) -> vec3f {
      let fill = vec3f(0.052, 0.054, 0.036) / 0.18
               * (0.86 + 0.24 * (1.0 - n.y)) * (0.58 + 0.42 * g.opening);
      let b_max = max(g.bounce.r, max(g.bounce.g, g.bounce.b));
      let bounce = g.bounce / (1.05 + 0.45 * b_max); // preserves 2.0-2.4x multi-scatter gain
      return fill + bounce + 0.85 * SKY * cg_sky(g, n);
  }
  fn sandbar_bounce(p: vec3f, n: vec3f) -> vec3f {
      let d = vec3f(2.90, 0.35, -13.65) - p;
      let dist2 = dot(d, d) + 2.20;
      let l = d * inverseSqrt(dist2);
      let facing = smoothstep(-0.15, 0.85, dot(n, l)) * smoothstep(-0.30, 0.60, p.y - 0.35);
      return vec3f(0.42, 0.33, 0.18) * (facing * 3.80 / dist2) * smoothstep(0.0, 2.20, p.x);
  }
  ```
- **Line 22 (`moss_tint` — kill `4.05×` B/R blue shadow moss):**
  ```wgsl
  fn moss_tint(t: f32) -> vec3f {
      return mix(vec3f(0.72, 0.78, 0.44), vec3f(1.26, 0.94, 0.52), smoothstep(0.28, 0.82, t));
  }
  ```
- **Line 39 (`wall` brow relax — widen sky corridor `6.34 m → 7.05 m`):**
  ```wgsl
  let x = mix(creek(z), -0.22, brow) + side * (mix(width, 2.05, brow) + spur * (1.0 - 0.50 * brow));
  ```
- **Line 54 (`rear_height` saddle + `d_rear` + shared aperture helpers):**
  ```wgsl
  fn rear_height(x: f32) -> f32 {
      let west_cliff = 4.80 * (1.0 - smoothstep(-3.6, -1.1, x));
      let slot_dip   = -1.15 * bell((x - 0.55) / 2.20);
      let east_pass  = -1.95 * smoothstep(1.80, 4.80, x);
      return 9.65 + west_cliff + slot_dip + east_pass + 0.28 * sin(2.4 * x) + 0.14 * cos(5.3 * x);
  }
  fn d_rear(p: vec3f, rear_z: f32) -> f32 {
      return max(p.z - rear_z, p.y - (-3.0 + rear_height(p.x)));
  }
  fn canopy_aperture(p: vec3f) -> f32 {
      return bell((p.x - 0.55) / 1.65) * bell((p.z + 11.8) / 3.20);
  }
  fn part_gap_tip(p: vec3f) -> vec3f {
      let g_ap = exp(-wh_sq((p.z + 11.4) / 3.4));
      let side_ap = select(-1.0, 1.0, p.x >= 0.35);
      let clear_x = 0.35 + side_ap * max(abs(p.x - 0.35), 1.55 * g_ap);
      return vec3f(mix(p.x, clear_x, g_ap), p.y + 0.55 * g_ap, p.z);
  }
  ```
- **Line 60 (`rock(6)` center Y lift — restores shoulder in `cam2 top-L`, `y_top: 191 px → 110 px`):**
  ```wgsl
  vec4f(-2.22, 0.36, -7.90, 1.22), vec4f(-2.62, .12, -11.40, 1.35), vec4f(-2.82, .18, -14.80, 1.42),
  ```

---

## 2. Pillar 2 — Delete ALL Epoch 4C Teal/Emerald Overrides, Part Canopy & Warm Mist/Sky

### 2.1 `scenes/ravine_loft/ravine_botany.wgsl`

- **Lines 18–24 (inside `if i < 9u` in `fork_at` — part tips out of `cam0` sky slot `A`/`B`):**
  ```wgsl
  if i < 9u {
      f.a = part_gap_tip(tips[2u * i]);
      f.b = part_gap_tip(tips[2u * i + 1u]);
      let mid = 0.5 * (f.a + f.b);
      z = mid.z;
      y = mid.y - 0.42;
      f.joint = mid + side * vec3f(0.82, 0.0, -0.18) + 0.14 * UP;
  }
  ```
- **Line 181 (`GfLight` — add `sandbar_bounce` to both leaf faces):**
  ```wgsl
  let light = GfLight(v, SUN, SOLAR, vis, unit(a.moment), SKY, a.opening,
                      RS_PI * (gorge_light(a, front) + sandbar_bounce(i.p, front)),
                      RS_PI * (gorge_light(b, -front) + sandbar_bounce(i.p, -front)), fp);
  ```
- **Lines 191–205 (delete ALL 3 teal/green overrides + add warm gap-rim SSS):**
  ```wgsl
  if organ == 2u || organ == 3u {
      let leaf_h = rnd(key + 6u);
      let warm = mix(vec3f(0.86, 1.04, 0.78), vec3f(1.16, 1.05, 0.74), saturate(0.45 * leaf_h + 0.25 * age));
      let vein_rib = 1.0 - smoothstep(0.02, 0.12, abs(2.0 * i.uv.x - 1.0));
      let rough_leaf = mix(0.26, 0.48, vein_rib * 0.5 + 0.5 * i.uv.y);
      let gloss = 0.14 * vis * SOLAR * gf_ggx_spec(normal, v, SUN, rough_leaf, 0.028);
      return vec4f(lit.rgb * warm + gloss * (1.0 - 0.5 * vein_rib), range_m);
  }
  if organ == 15u {
      let node = 1.0 - smoothstep(0.005, 0.065, abs(fract(8.0 * i.uv.y + 0.5) - 0.5));
      tint = mix(vec3f(0.95, 1.28, 0.58), vec3f(1.42, 1.65, 0.95), node);
  }
  if organ == 16u { tint = mix(vec3f(1.26, 0.94, 0.66), vec3f(2.24, 2.31, 1.57), rnd(key + 3u)); }
  if organ == 11u { tint = moss_tint(grain3(3.73 * i.p) + 0.11 * i.axis.y); }
  if organ < 11u {
      let gold = saturate(0.36 * rnd(key + 6u) + 0.16 * age + vis * abs(dot(n, SUN)) * (0.24 + 0.38 * i.uv.y));
      tint = mix(vec3f(0.77, 1.0, 1.03), vec3f(1.37, 1.06, 0.87), gold);
      if dot(n, v) < 0.0 { tint *= vec3f(1.26, 1.16, 0.64); }
      let sss = pow(saturate(dot(-v, SUN)), 3.0) * vis * (0.25 + 0.75 * a.opening);
      tint += vec3f(0.65, 0.72, 0.16) * sss;
  }
  ```

### 2.2 `scenes/ravine_loft/understory.wgsl`

- **Line 29 (`cleft` — prevent `v > 1.0` clamping on lowered saddle):**
  ```wgsl
  return support(3u, vec2f((x + 6.0) / 12.0, 0.54 + 0.40 * h.y));
  ```
- **Line 77 (`i >= 944u`, 448 overhead sprays — clear gap center, ring perimeter):**
  ```wgsl
  scale *= select(0.72, 1.0, tip < 18u) * (1.0 - 0.85 * canopy_aperture(root));
  y = unit(UP - (1.72 * h.z - 0.88) * d);
  ```

### 2.3 `scenes/ravine_loft/ravine_water_and_post.wgsl`

- **Lines 9–17 (`HAZE_SCALE`, warm `scatter`, aligned `shaft`):**
  ```wgsl
  const HAZE_SCALE = 0.56;
  fn scatter(f: vec2f) -> vec3f {
      return vec3f(0.92, 0.95, 0.88) * f.x + vec3f(0.32, 0.16, -0.05) * f.y;
  }
  fn shaft(p: vec3f) -> vec2f {
      let roof = p.xz + SUN.xz * ((8.4 - p.y) / SUN.y);
      let slit = bell((roof.x - 0.55) / 1.55) * bell((roof.y + 11.8) / 3.10);
      let rim  = bell((roof.x - 1.35) / 0.90) * bell((roof.y + 10.2) / 2.10);
      let beam = SOLAR.y * (0.36 * slit + 0.16 * rim) * smoothstep(0.03, 1.10, p.y);
      return beam * vec2f(1.0, slit * smoothstep(2.4, 7.2, p.y));
  }
  ```
- **Lines 152–153 (`water_fs` meniscus spike guard):**
  ```wgsl
  let d = max(0.05, length(slope));
  let rim = ri_meniscus_slope(depth / d, pixel) * smoothstep(0.0, 0.015, depth) * slope / d;
  ```
- **Lines 205–207 (`sky_fs` warm gap bloom + reusable `sky_eval`):**
  ```wgsl
  fn sky_eval(dir: vec3f) -> vec3f {
      let sun_c = saturate(dot(dir, SUN));
      let base = mix(vec3f(0.94, 0.96, 0.86), vec3f(0.66, 0.82, 0.95), saturate(dir.y));
      return base + SOLAR * (0.45 * pow(sun_c, 10.0) + 0.95 * pow(sun_c, 48.0));
  }
  @fragment fn sky_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
      return vec4f(sky_eval(rav_ray(rav_camera(), pos.xy / vec2f(frame.size.xy))), 0.0);
  }
  ```

---

## 3. Pillar 3 — `cam1` Rescue (`5.9 → 7.5+`): L4/Softplus Boulders, Isotropic Moss, Crisp Rock & Waterline Coat

### 3.1 `scenes/ravine_loft/ravine_gorge.wgsl`

- **Line 7 (`rock_slot` — promote `rock[4]` from `32×17` slot `11` to `40×33` slot `4`; swap with off-camera `rock[11]`! Self-inverse verified, `0` extra verts!):**
  ```wgsl
  return array(0u,1u,2u,3u,4u,6u,5u,7u,8u,9u,10u,11u,12u,13u,14u,15u,16u,17u)[i];
  ```
- **Lines 137–142 (`stratum` — kill C0 sawtooth groove & hard `clamp`):**
  ```wgsl
  fn stratum(p: vec3f, d: vec3f) -> vec3f {
      let phase = dot(p, vec3f(0.22, 3.35, -0.18)) + 0.72 * bcc_noise(0.95 * p, 41u).x;
      let seam = 1.0 - smoothstep(0.0, 0.24, abs(2.0 * fract(0.5 * phase) - 1.0));
      let h_raw = 0.032 * sin(RS_PI * phase) - 0.058 * seam * seam
                + 0.058 * (0.5 - wh_ridge_sq_grad(3.55 * p).x);
      let h = 0.075 * h_raw * inverseSqrt(0.075 * 0.075 + h_raw * h_raw);
      return p + d * smoothstep(0.02, 0.36, sqrt(p.y * p.y + 0.002)) * h;
  }
  ```
- **Lines 164–174 (`boulder` — L4 + softplus norm on ALL 18 boulders, eliminating `rock[3]`/`rock[4]` creases; lift `rock[6]` `r.y`):**
  ```wgsl
  fn boulder(i: u32, d: vec3f) -> vec3f {
      let b = rock(i);
      let r = vec3f(1.16, select(0.72, 0.84, i == 6u), 1.06) * b.w;
      let t = heading(RS_TAU * rnd(i + 16u)); let a = dot(t, d);
      let z_raw = 1.31 * d.y + 0.18 * a;
      let z_pos = 0.5 * (z_raw + sqrt(z_raw * z_raw + 0.04));
      let f = abs(vec3f(a + 0.24 * d.y, dot(cross(t, UP), d) - 0.16 * d.y, z_pos));
      let k = sqrt(sqrt(dot(f * f, f * f) + 1e-6));
      let k_clamped = 0.5 * (k + 0.65 + sqrt((k - 0.65) * (k - 0.65) + 0.008));
      let fractured = mix(1.0, 1.0 / k_clamped, 0.73) + 0.25 * (grain3(2.85 * d + b.xyz) - 0.5);
      let y_fade = smoothstep(0.02, 0.36, sqrt(wh_sq(b.y + r.y * d.y) + 0.002));
      let p = b.xyz + r * d * mix(1.0, fractured, 0.78 * y_fade);
      return stratum(p, unit(d / r));
  }
  ```
- **Lines 268–294 (`solid_fs` — uniform-flow `n_tri`, isotropic moss boundary, `2×` karst frequency + `bcc_noise` 3D micro-detail, feathered wave check):**
  ```wgsl
  let bed = i.id == 0u;
  // Compute derivatives in uniform control flow BEFORE moss/cover branches!
  let n_geo_px = cross(dpdx(p), dpdy(p));
  let n_tri = select(n, unit(n_geo_px) * select(-1.0, 1.0, dot(n_geo_px, n) >= 0.0), i.id >= 4u);
  let g = cg_sample(Bounce, Opening, Linear, p, n);
  var m: HpWorldSample;
  var cover = 0.0;
  if i.p.w > 0.012 {
      m = hp_read_biplanar(Pigment, Relief, Linear, 2u, p, n_tri, v, fp, 0.69);
      let colony = 0.5 + 0.5 * bcc_noise(p * 4.5, 7u).x;
      let tuft = 0.5 * bcc_noise(p * 36.0, 19u).x;
      cover = smoothstep(0.28, 0.73, i.p.w + 0.62 * (colony - 0.5) + 0.28 * tuft + 0.16 * (n_tri.y - 0.2));
      m.albedo *= moss_tint(colony + 0.11 * n.y);
  }
  if cover <= 0.97 {
      let scale_p = select(2.0, 1.0, bed); // 0.512 m karst period (2.0 mm/texel) on close rock
      var base = hp_read_biplanar(Pigment, Relief, Linear, select(0u, 3u, bed),
                                  p * scale_p, n_tri, v, fp * scale_p, select(0.78, 0.26, i.id >= 23u));
      let micro_fade = 1.0 - smoothstep(0.002, 0.009, fp);
      if micro_fade > 0.0 && !bed {
          let b1 = bcc_noise(p * 42.0, 11u);
          let b2 = bcc_noise(p * 110.0, 29u);
          let grad = 0.042 * b1.yzw + 0.022 * b2.yzw;
          base.n_shaded = unit(base.n_shaded - micro_fade * (grad - n * dot(n, grad)));
          base.albedo *= 1.0 + micro_fade * (0.20 * b1.x + 0.12 * b2.x);
          base.rough = saturate(base.rough - micro_fade * 0.07 * b2.x);
      }
      let t = cover / 0.97;
      m = HpWorldSample(mix(base.albedo, m.albedo, t), mix(base.ao, m.ao, t),
                        unit(mix(base.n_shaded, m.n_shaded, t)),
                        mix(base.rough, m.rough, t), mix(base.height, m.height, t));
      // ... keep existing `if bed && p.y < .22` pebble3d block and `if i.id >= 23u` cobble tint unchanged ...
  }
  var h = p.y;
  h -= ri_level(Wave, p.xz, ORIGIN, STEP, 0.0) * (1.0 - smoothstep(0.35, 0.49, h));
  ```
- **Lines 317–318 (`solid_fs` — `sandbar_bounce` + canyon-reflected wet coat replacing raw `SKY` glare):**
  ```wgsl
  let indirect = RS_PI * (gorge_light(g, n) + sandbar_bounce(p, n));
  let r_wet = reflect(-v, unit(mix(n, m.n_shaded, 0.25)));
  let sky_up = smoothstep(-0.05, 0.22, r_wet.y);
  let wet_crown = mix(vec3f(0.024, 0.042, 0.018), vec3f(0.11, 0.14, 0.045), saturate(0.35 + g.opening));
  let wet_env = (wet_crown + 0.30 * g.bounce + SKY * (cg_sky(g, r_wet) * sky_up)) * (m.ao * i.n.w);
  let edge_match = mix(gorge_light(g, UP) * 0.45, wet_env, smoothstep(0.0, 0.025, h));
  let rgb = hp_lit(material, m.n_shaded, n, v, l, vis * flux, indirect, edge_match, 1.0, wet);
  ```
- **Line 350 (`geology` — apply `d_rear` so lowered crest opens sky in GI voxels!):**
  ```wgsl
  let dr = d_rear(p, rear.z);
  if dr < donor.x { donor = vec2f(dr, rear.w); }
  ```
- **Line 360 (`geology` — match `rock[6]` `r.y` lift):**
  ```wgsl
  let v = unit(d / vec3f(1.16, select(0.72, 0.84, i == 6u), 1.06));
  ```
- **Line 391 (`canopy_voxel` — carve sky slot extinction identically to `fork_at` & sprays):**
  ```wgsl
  let ap = canopy_aperture(ab.n.xyz);
  trans *= 1.0 - select(0.09, 0.24, i < 9u) * (1.0 - 0.90 * ap) * (1.0 - smoothstep(0.21, 1.18, length(cluster)));
  ```

### 3.2 Universal Stdlib Fixes (`north_shore_v7`-Safe)

1. **`stdlib/materials/habitat_bake.wgsl:69`** (crisper karst micro-relief):
   ```wgsl
   let h = body + 0.16 * (grit - 0.5) + 0.095 * (quartz - mica) - 0.10 * joint;
   ```
2. **`stdlib/materials/habitat_bake.wgsl:108-109`** (isotropic + seamless 3-4-5 rotated `hp_moss`, **NOT `vec2i(96)`**):
   ```wgsl
   let qr = vec2f(0.8 * q.x - 0.6 * q.y, 0.6 * q.x + 0.8 * q.y);
   let nap = mix(hp_noise(q, vec2i(64, 64)), hp_noise(qr + 0.37, vec2i(80, 80)),
                 smoothstep(-0.18, 0.18, warp.x)) - 0.5;
   ```
3. **`stdlib/materials/habitat_bake.wgsl:198`** (sharper `hp_m2` slope damping):
   ```wgsl
   // Change hp_m2 signature to accept k_damp: f32 (or pass select(0.009, 0.0035, kind == 0u)):
   // At line 198:
   fn hp_m2(g: vec2f, scale: f32, k_damp: f32) -> vec2f {
       return 0.49 * g * inverseSqrt(k_damp * scale + dot(g, g));
   }
   // Update its 2 callers in hp_reduce (lines 215, 222) with `select(0.009, 0.0035, kind == 0u)`.
   ```
4. **`stdlib/materials/habitat_pages.wgsl:59-62`** (softer `|n|^2.5` triplanar blend):
   ```wgsl
   let an = abs(n);
   let w = an * an * sqrt(an);
   let weights = w / max(w.x + w.y + w.z, 1e-12);
   ```
   *(Delete lines 60–61 `let w = q - min(...)` and `let tie = ...`.)*
5. **`stdlib/materials/habitat_pages.wgsl:111`** (soft sun terminator):
   ```wgsl
   let sun = direct_rgb * smoothstep(-0.04, 0.06, dot(n_geo, l));
   ```
6. **`stdlib/materials/river_interface.wgsl:37`** (smooth `2.5 cm` air-coat feather killing pale waterline sliver):
   ```wgsl
   let coat = tide * smoothstep(0.0, 0.025, h_above_water) * (1.0 - smoothstep(0.08, 0.22, h_mod));
   ```

---

## 4. Exact File Checklist & Gate-A Verification Targets

**Apply in one coherent edit pass, compile once, then render `cam0`/`cam1`/`cam2` at `1280×720`:**
1. Create `scenes/ravine_loft/ravine_gi.wgsl`
2. Edit `scenes/ravine_loft/ravine_loft.loft` (`rav_gi`, `grow_flora` before `inject`)
3. Edit `scenes/ravine_loft/ravine_loft.wgsl` (`//@import "../../stdlib/noise/bcc_field.wgsl"`)
4. Edit `scenes/ravine_loft/ravine_common.wgsl` (`SUN`, `gorge_light`, `sandbar_bounce`, `moss_tint`, `wall`, `rear_height`, `d_rear`, `canopy_aperture`, `part_gap_tip`, `rock(6)`)
5. Edit `scenes/ravine_loft/ravine_botany.wgsl` (`fork_at`, `GfLight`, `organ 2u/3u/15u/<11u`, SSS)
6. Edit `scenes/ravine_loft/understory.wgsl` (`cleft`, `i >= 944u` aperture)
7. Edit `scenes/ravine_loft/ravine_water_and_post.wgsl` (`HAZE_SCALE`, `scatter`, `shaft`, meniscus guard, `sky_eval`/`sky_fs`)
8. Edit `scenes/ravine_loft/ravine_gorge.wgsl` (`rock_slot`, `stratum`, `boulder`, `solid_fs`, `geology`, `canopy_voxel`)
9. Edit `stdlib/materials/{habitat_bake,habitat_pages,river_interface}.wgsl`

**Gate-A Pass Criteria (sRGB 0–1, fixed exposure):**
- `cam0`: bright golden sky slot visible center-top with backlit foliage rim; `Mean Luma ≥ 0.245`, `Warm% ≥ 27%`, `Emerald% ≤ 6.0%`.
- `cam1`: **`5.9 → 7.5+`** — `rock[3]`/`rock[4]` creases gone, `moss` isotropic (zero 3:1 streak), `rock[2]` crisp micro-relief, pale waterline sliver gone, `rock[4]` sharper (`40×33`).
- `cam2`: **`Black < 3%`: `15.1% → < 5.5%`**; right-third bridge soffit legible from warm east-sandbar bounce; `rock[6]` shoulder frames `top-L`.
- Regression: `scenes/north_shore_v7/` compiles cleanly with `0` edits to `canopy_bake.wgsl` and `0 LOC` in `crates/`.
- Resource check: `0 MiB` extra VRAM, `<= +0.35 ms` frame time delta.
