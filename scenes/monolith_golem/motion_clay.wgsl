// Obsidian Gorilla v4 Wave 2 (`emerge_01_violent_lunge_slam`):
// TRUE JET-BLACK CONCHOIDAL VOLCANIC OBSIDIAN raymarcher (NOT grey granite!) +
// Active Bubbling Volcanic Crater Rim + Molten Lava Pool + Towering Vertical Volcano Blast & Shockwave!
// Strictly gates eye & orbital crack lava glow to Beats 4-5 (t > 3.92 s).

struct PosedBlock {
  center_radius: vec4f,
  info: vec4f,
  planes: array<vec4f, 11>,
}

struct PosedMeta {
  head_pos_jaw: vec4f,
  head_q_inv: vec4f,
  brow_ember: vec4f,  // x: brow_proj, y: brow_f, z: brow_a, w: eye_glow (strictly 0 in Beats 1-3!)
  eye_l: vec4f,
  eye_r: vec4f,
  com_yaw: vec4f,
  groups: array<vec4f, 8>,
  audit0: vec4f,
  lava_sig: vec4f,    // x: rumble_signal, y: roar_peak_signal, z: impact_flash, w: sim_time
  volcano_sig: vec4f, // x: eruption_intensity, y: plume_height_m, z: shockwave_radius_m, w: ground_slam_flash
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;

const MAT_SKY:    u32 = 0u;
const MAT_FLOOR:  u32 = 1u;
const MAT_CRATER: u32 = 2u;
const MAT_LAVA:   u32 = 3u;
const MAT_STONE:  u32 = 4u;
const MAT_HEAD:   u32 = 5u;
const MAT_EYE:    u32 = 6u;

const BIND_HEAD:      vec3f = vec3f(-0.06, 2.08, 0.73);
const CRATER_CENTER:  vec2f = vec2f(0.0, -4.60);
const CRATER_R_INNER: f32   = 2.60;
const CRATER_RIM_Y:   f32   = 0.85;
const LAVA_POOL_Y:    f32   = 0.28;

@vertex fn vs_clay(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn plane_d(p: vec3f, pl: vec4f) -> f32 {
  return abs(dot(p, pl.xyz)) - pl.w;
}

fn block_sdf(p: vec3f, id: u32) -> f32 {
  let cr = GolemBlocks[id].center_radius;
  let q = p - cr.xyz;
  let radial = length(q) - cr.w;
  if radial > 0.14 { return radial; }
  let flat = max(plane_d(q, GolemBlocks[id].planes[0]),
             max(plane_d(q, GolemBlocks[id].planes[1]),
                 plane_d(q, GolemBlocks[id].planes[2])));
  let chamfer = max(max(plane_d(q, GolemBlocks[id].planes[3]), plane_d(q, GolemBlocks[id].planes[4])),
                    max(plane_d(q, GolemBlocks[id].planes[5]), plane_d(q, GolemBlocks[id].planes[6])));
  let flanks  = max(plane_d(q, GolemBlocks[id].planes[7]), plane_d(q, GolemBlocks[id].planes[8]));
  let corners = max(plane_d(q, GolemBlocks[id].planes[9]), plane_d(q, GolemBlocks[id].planes[10]));
  return {{COMBINE}}(flat, chamfer, flanks, corners, radial, GolemBlocks[id].info.x);
}

fn group_range(g: u32) -> vec2u {
  switch g {
    case 0u: { return vec2u(0u, 15u); }
    case 1u: { return vec2u(15u, 21u); }
    case 2u: { return vec2u(21u, 33u); }
    case 3u: { return vec2u(33u, 40u); }
    case 4u: { return vec2u(40u, 46u); }
    case 5u: { return vec2u(46u, 58u); }
    default: { return vec2u(58u, 65u); }
  }
}

// Volcanic Crater Terrain Heightfield:
// - Foreground basalt landing deck at y = 0.0 (r > 4.2m or z > -1.3m)
// - Jagged volcanic basalt crater rim peaking at y = 0.85m around r = 2.60m (grab shelf pinned at (-0.88, 0.85, -1.96)!)
// - Deep inner caldera cauldron descending to y = -1.35m filled with bubbling molten lava at y = 0.28m
fn crater_height(xz: vec2f) -> f32 {
  let d = xz - CRATER_CENTER;
  let r = length(d);
  let ang = atan2(d.y, d.x);

  // Jagged columnar crag relief around the caldera wall (flattened cleanly at grab shelf (-0.88, -1.96))
  let grab_d = length(xz - vec2f(-0.88, -1.96));
  let grab_flat = smoothstep(0.28, 0.95, grab_d);
  let crag = (0.075 * sin(ang * 7.0 + 0.6) + 0.045 * sin(ang * 17.0 - 1.2) + 0.03 * cos(r * 4.5)) * grab_flat;
  // Back caldera rampart rises slightly higher behind the crater for epic silhouette framing
  let back_boost = 0.42 * smoothstep(-4.4, -7.2, xz.y);

  // Smooth volcanic cone ridge peaking at r = CRATER_R_INNER (2.60 m)
  let outer_slope = exp(-pow(max(0.0, r - CRATER_R_INNER) / 1.15, 2.0));
  let inner_wall  = smoothstep(1.95, CRATER_R_INNER, r);
  let rim_h = (CRATER_RIM_Y + crag + back_boost) * outer_slope * inner_wall;
  let bowl_cut = -1.45 * (1.0 - smoothstep(1.65, CRATER_R_INNER - 0.08, r));

  // Keep foreground landing zone strictly flat y = 0.0 for flush ground slam (z > -1.25m)
  let fg_mask = 1.0 - smoothstep(-1.55, -0.95, xz.y);
  return (rim_h + bowl_cut) * fg_mask;
}

// Active Bubbling Molten Lava Surface inside r < 2.55 m
fn lava_height(xz: vec2f, sim_t: f32, erup_int: f32) -> f32 {
  let d = xz - CRATER_CENTER;
  let r = length(d);
  let inside = 1.0 - smoothstep(2.15, 2.58, r);
  // Viscous swelling & popping magma domes!
  let b1 = pow(0.5 + 0.5 * sin(sim_t * 3.1 + d.x * 1.9 + d.y * 1.4), 3.0) * 0.22;
  let b2 = pow(0.5 + 0.5 * sin(sim_t * 4.6 - d.x * 2.7 + d.y * 2.1 + 1.7), 4.0) * 0.18;
  let ripple = 0.04 * sin(r * 6.5 - sim_t * 5.2);
  let surge = 0.32 * erup_int * exp(-r * r * 0.45);
  return LAVA_POOL_Y + (b1 + b2 + ripple + surge) * inside;
}

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  let sim_t = gm.lava_sig.w;
  let erup_int = gm.volcano_sig.x;

  // Foreground basalt ground & volcanic crater rim SDF
  let ch = crater_height(p.xz);
  var best_d = (p.y - ch) * 0.72;
  var best_m = select(MAT_CRATER, MAT_FLOOR, p.z > -1.10);
  var best_t = 0.0;

  // Active bubbling molten lava pool inside caldera
  let d_crater_r = length(p.xz - CRATER_CENTER);
  if d_crater_r < 2.65 {
    let lh = lava_height(p.xz, sim_t, erup_int);
    let dl = (p.y - lh) * 0.78;
    if dl < best_d {
      best_d = dl;
      best_m = MAT_LAVA;
      best_t = lh - LAVA_POOL_Y;
    }
  }

  // 65 Obsidian body slabs via 7-group hierarchical BVH
  for (var g: u32 = 0u; g < 7u; g = g + 1u) {
    let gs = gm.groups[g];
    let gd = length(p - gs.xyz) - gs.w;
    if gd < best_d {
      let rng = group_range(g);
      for (var i: u32 = rng.x; i < rng.y; i = i + 1u) {
        let cr = GolemBlocks[i].center_radius;
        let bd = length(p - cr.xyz) - cr.w;
        if bd < best_d {
          let d = block_sdf(p, i);
          if d < best_d {
            best_d = d;
            best_m = MAT_STONE;
            best_t = GolemBlocks[i].info.y;
          }
        }
      }
    }
  }

  // Sculpted Obsidian Gorilla Head & Recessed Eyes
  let hs = gm.groups[7];
  let hd_bound = length(p - hs.xyz) - hs.w;
  if hd_bound < best_d {
    let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
    let dh = {{HEAD_SDF}}(q_loc, gm.head_pos_jaw.w, gm.brow_ember.x, gm.brow_ember.y, gm.brow_ember.z);
    if dh < best_d {
      best_d = dh;
      best_m = MAT_HEAD;
      best_t = 0.64;
    }
    let dl = length(p - gm.eye_l.xyz) - 0.16;
    if dl < best_d {
      let ql = {{Q_ROT}}(gm.head_q_inv, p - gm.eye_l.xyz);
      let de = {{EYE_SDF}}(ql, -0.15);
      if de < best_d {
        best_d = de;
        best_m = MAT_EYE;
        best_t = 0.0;
      }
    }
    let dr = length(p - gm.eye_r.xyz) - 0.16;
    if dr < best_d {
      let qr = {{Q_ROT}}(gm.head_q_inv, p - gm.eye_r.xyz);
      let de = {{EYE_SDF}}(qr, 0.15);
      if de < best_d {
        best_d = de;
        best_m = MAT_EYE;
        best_t = 1.0;
      }
    }
  }

  return MapHit(best_d, best_m, best_t);
}

fn calc_normal(p: vec3f) -> vec3f {
  let e = 0.0024;
  let k = vec2f(1.0, -1.0);
  return normalize(
    k.xyy * map_scene(p + k.xyy * e).d +
    k.yyx * map_scene(p + k.yyx * e).d +
    k.yxy * map_scene(p + k.yxy * e).d +
    k.xxx * map_scene(p + k.xxx * e).d
  );
}

fn soft_shadow(ro: vec3f, rd: vec3f, tmin: f32, tmax: f32, k: f32) -> f32 {
  var res = 1.0;
  var t = tmin;
  for (var i = 0u; i < 36u; i = i + 1u) {
    let h = map_scene(ro + rd * t).d;
    res = min(res, clamp(k * h / max(t, 1e-4), 0.0, 1.0));
    t += clamp(h, 0.02, 0.38);
    if res < 0.004 || t > tmax { break; }
  }
  return clamp(res, 0.0, 1.0);
}

fn calc_ao(p: vec3f, n: vec3f) -> f32 {
  var occ = 0.0;
  var sca = 1.0;
  for (var i = 0u; i < 5u; i = i + 1u) {
    let h = 0.03 + 0.11 * f32(i);
    let d = map_scene(p + n * h).d;
    occ += (h - d) * sca;
    sca *= 0.68;
  }
  return clamp(1.0 - 1.85 * occ, 0.08, 1.0);
}

// Procedural 3D Conchoidal Volcanic Obsidian Cleavage Ripple Perturbation
fn conchoidal_normal(p: vec3f, n: vec3f) -> vec3f {
  let w1 = sin(dot(p, vec3f(14.0, 19.0, 11.0)) + 2.2 * sin(p.y * 9.0 + p.x * 7.0));
  let w2 = cos(dot(p, vec3f(-11.0, 23.0, 17.0)) + 1.8 * cos(p.z * 8.0 - p.x * 11.0));
  let bump = vec3f(w1 * 0.045, (w1 - w2) * 0.035, w2 * 0.045);
  return normalize(n + bump);
}

// Canonical 4-branch orbital fracture network in head-local coordinates
struct CrackHit { dist_m: f32, arrival_m: f32, half_w: f32 }

fn eval_orbital_branch(q_head: vec3f, origin: vec3f, side: f32, upper: bool, fork: bool) -> CrackHit {
  let axis = normalize(select(vec2f(0.56, -0.83), vec2f(0.35, 0.94), upper));
  let lateral = vec2f(-axis.y, axis.x);
  let u = vec3f(side, 0.0, 0.24);
  let v = vec3f(0.0, 1.0, -0.18);
  let along = axis.x * u + axis.y * v;
  let across = lateral.x * u + lateral.y * v;
  let q = q_head - origin;
  let run = dot(q, along);
  let start = select(0.0, select(0.155, 0.120, upper), fork);
  let span = select(select(0.420, 0.440, upper), select(0.380, 0.370, upper), fork);
  let s = clamp(run, start, span);
  let phase = select(0.51, 1.44, side > 0.0) + select(1.1, 0.0, upper);
  let bend = 0.015 * (sin(29.0 * s + phase) - sin(phase)) + 0.0030 * sin(118.0 * s);
  let delta = s - start;
  let turn = select(0.0, select(1.8, -2.5, upper), fork);
  let slope = 0.42 * cos(29.0 * s + phase) + 0.34 * cos(118.0 * s) + 2.0 * turn * delta;
  let offset = (dot(q, across) - bend - turn * delta * delta) / length(across - slope * along);
  let d = length(vec2f(run - s, offset));
  let w = select(0.0085, 0.0052, fork) * (1.0 - 0.72 * smoothstep(start + 0.35 * (span - start), span, s)) * (0.80 + 0.20 * sin(67.0 * s + phase));
  return CrackHit(d, s + select(0.0, 0.32 * delta, fork), w);
}

fn eval_face_fissures(q_head: vec3f) -> CrackHit {
  var best = CrackHit(1e5, 1e5, 0.004);
  for (var eye: u32 = 0u; eye < 2u; eye = eye + 1u) {
    let origin = {{EMBER_CENTER}}(eye) - BIND_HEAD;
    let side = select(-1.0, 1.0, eye == 1u);
    for (var b: u32 = 0u; b < 4u; b = b + 1u) {
      let c = eval_orbital_branch(q_head, origin, side, (b & 1u) == 0u, b >= 2u);
      if c.dist_m < best.dist_m { best = c; }
    }
  }
  let bridge_s = clamp(q_head.y - 0.05, 0.0, 0.26);
  let bridge_d = length(vec2f(q_head.x - 0.018 * sin(34.0 * bridge_s), q_head.z - 0.44));
  let bridge_c = CrackHit(bridge_d, 0.14 + bridge_s, 0.0068 * (1.0 - 0.4 * bridge_s / 0.26));
  if bridge_c.dist_m < best.dist_m { best = bridge_c; }
  return best;
}

fn lava_palette(roar_peak: f32, core_hot: f32) -> vec3f {
  let warm_core = vec3f(3.6, 1.55, 0.22);
  let warm_rim  = vec3f(1.8, 0.42, 0.03);
  let red_core  = vec3f(8.2, 1.05, 0.12);
  let red_rim   = vec3f(5.4, 0.18, 0.015);
  let c = mix(warm_core, red_core, roar_peak);
  let r = mix(warm_rim,  red_rim,  roar_peak);
  return mix(r, c, clamp(core_hot, 0.0, 1.0));
}

fn ember_glow_dual(p: vec3f, n: vec3f, eye_c: vec3f, rumble: f32, roar_pk: f32, boost: f32) -> vec3f {
  if boost <= 0.001 { return vec3f(0.0); }
  let to_e = eye_c - p;
  let d2 = dot(to_e, to_e);
  let inv_d = inverseSqrt(max(d2, 1e-5));
  let face = max(0.0, dot(n, to_e * inv_d));
  let radius_reach = mix(0.55, 1.25, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.056 / (0.042 + d2);
  let tint = mix(vec3f(2.6, 0.80, 0.11), vec3f(4.4, 0.34, 0.04), roar_pk);
  return tint * (face * fall * boost);
}

// Towering Vertical Volcano Blast + Billowing Ash Plume + Radial Shockwave Ring (Beat 5!)
fn volcano_eruption_volume(ro: vec3f, rd: vec3f, hit_t: f32, sim_t: f32, volcano_sig: vec4f) -> vec3f {
  let erup_int = volcano_sig.x;
  let plume_h  = volcano_sig.y;
  let shock_r  = volcano_sig.z;
  var glow = vec3f(0.0);

  // Ambient caldera heat haze rising above the bubbling magma pool (always active in Beats 1-5!)
  let vent_o = vec3f(CRATER_CENTER.x, 1.15, CRATER_CENTER.y);
  let tv_c = clamp(dot(vent_o - ro, rd), 0.0, hit_t);
  let p_cal = ro + rd * tv_c;
  let r_cal = length(p_cal.xz - CRATER_CENTER);
  let y_cal = max(0.0, p_cal.y - LAVA_POOL_Y);
  let haze = exp(-r_cal * r_cal * 0.14) * exp(-y_cal * 0.42) * smoothstep(0.0, 2.0, tv_c);
  glow += vec3f(1.25, 0.28, 0.03) * haze * (0.35 + 1.15 * erup_int);

  if erup_int <= 0.001 {
    return glow;
  }

  // Raymarch 16 volumetric slices through the towering vertical lava fountain directly behind the gorilla!
  let t_start = max(0.5, dot(vec3f(CRATER_CENTER.x, 2.5, CRATER_CENTER.y) - ro, rd) - 4.5);
  let t_end   = min(hit_t, t_start + 9.0);
  if t_end > t_start {
    let dt = (t_end - t_start) / 16.0;
    for (var s: u32 = 0u; s < 16u; s = s + 1u) {
      let ts = t_start + (f32(s) + 0.5) * dt;
      let q = ro + rd * ts;
      let y_rel = q.y - LAVA_POOL_Y;
      if y_rel > -0.2 && y_rel < plume_h + 2.8 {
        let u_h = clamp(y_rel / max(1.0, plume_h), 0.0, 1.25);
        // Narrow incandescent jet rising into a billowing volcanic mushroom crown!
        let col_r = mix(0.95, 2.85, pow(u_h, 1.6)) + 0.35 * sin(y_rel * 2.2 - sim_t * 14.0);
        let rad = length(q.xz - CRATER_CENTER);
        let turb = 0.72 + 0.28 * sin(q.x * 3.1 + y_rel * 2.4 - sim_t * 16.0) * cos(q.z * 2.9 - sim_t * 11.0);
        let core = exp(-pow(rad / max(0.35, col_r * 0.52), 2.0)) * (1.0 - smoothstep(0.72, 1.05, u_h));
        let ash  = exp(-pow(rad / max(0.55, col_r * 1.18), 2.0)) * smoothstep(0.25, 0.85, u_h) * (1.0 - smoothstep(0.95, 1.22, u_h));
        let hot_col = mix(vec3f(6.5, 1.85, 0.22), vec3f(11.0, 6.5, 2.2), clamp(core * (1.0 - u_h * 0.6), 0.0, 1.0));
        let ash_col = vec3f(1.85, 0.38, 0.06);
        glow += (hot_col * core * 0.42 + ash_col * ash * 0.24) * turb * erup_int * dt;
      }
    }
  }

  // Expanding Radial Volcanic Shockwave Ring around caldera lip (y ≈ 1.4m)
  if abs(rd.y) > 0.02 {
    let t_ring = (1.45 - ro.y) / rd.y;
    if t_ring > 0.2 && t_ring < hit_t {
      let pr = ro + rd * t_ring;
      let rr = length(pr.xz - CRATER_CENTER);
      let band = exp(-pow((rr - shock_r) / 0.65, 2.0));
      let fade = exp(-max(0.0, shock_r - 2.6) * 0.22);
      glow += vec3f(4.8, 1.35, 0.25) * band * fade * erup_int * 0.85;
    }
  }

  return glow;
}

fn aces_film(x: vec3f) -> vec3f {
  let a = 2.51;
  let b = 0.03;
  let c = 2.43;
  let d = 0.59;
  let e = 0.14;
  return clamp((x * (a * x + b)) / (x * (c * x + d) + e), vec3f(0.0), vec3f(1.0));
}

fn make_camera(uv_ndc: vec2f, aspect: f32) -> array<vec3f, 2> {
  let mode = u32(round(clamp({{CAM_MODE}}(), 0.0, 3.0)));
  let t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let gm = GolemMeta[0];
  let head_w = gm.head_pos_jaw.xyz;

  var eye = vec3f(0.0, 1.85, 7.6);
  var at  = vec3f(0.0, 1.42, -1.2);
  var fov_deg = 40.0;

  if mode == 0u {
    // 5-Beat Volcano Emergence -> Vault Slam -> Roar -> Gorilla-Wizard Volcano Explosion Choreography
    let b2 = sm5(1.25, 1.75, t);
    let b3 = sm5(2.35, 2.78, t);
    let b4 = sm5(3.92, 4.35, t);
    let b5 = sm5(5.90, 6.72, t);

    // Beat 1: Establishing foreground basalt -> bubbling volcanic crater
    let e1 = vec3f(-0.85, 2.25, 4.80);
    let a1 = vec3f( 0.00, 0.45, -3.60);

    // Beat 2: Low dramatic 3/4 framing right arm shooting vertically out of magma & grabbing rim!
    let e2 = vec3f(-2.65, 2.05, 4.25);
    let a2 = vec3f(-0.45, 1.45, -2.45);

    // Beat 3: Sweeping wide-3/4 tracking high airborne vault parabola with full headroom -> foreground ground slam!
    let u3 = sm5(2.48, 3.62, t);
    let e3 = mix(vec3f(4.45, 2.15, 6.35), vec3f(3.35, 1.55, 5.85), u3);
    let a3 = mix(vec3f(0.00, 2.35, -1.25), vec3f(0.00, 1.10, 0.35), u3);

    // Beat 4: Low-angle hero push-in for glowing amber->crimson roar & rapid chest pound!
    let e4 = vec3f(0.55, 1.55, 5.65);
    let a4 = vec3f(0.00, 1.88, 0.35);

    // Beat 5: Heroic low-angle pull-back framing wide skyward wizard arms + towering volcano blast behind!
    let drift = mix(-0.35, 0.45, sm5(6.75, 8.50, t));
    let e5 = vec3f(drift, 1.35, 8.20);
    let a5 = vec3f(0.00, 2.85, -1.40);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(mix(38.0, 38.0, b2), 45.0, b3), 36.0, b4), 48.0, b5);

    // Seismic damped camera tremor on rim slam (1.98s), ground slam (3.60s), chest strikes, & volcano blast (6.76s)!
    let tr = {{CAM_TREMOR}}(t, 1.98, 0.055, 20.0, 11.0)
           + {{CAM_TREMOR}}(t, 3.60, 0.190, 19.0,  7.5)
           + {{CAM_TREMOR}}(t, 4.50, 0.075, 23.0, 12.0)
           + {{CAM_TREMOR}}(t, 4.82, 0.075, 23.0, 12.0)
           + {{CAM_TREMOR}}(t, 5.14, 0.075, 23.0, 12.0)
           + {{CAM_TREMOR}}(t, 5.46, 0.090, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 6.76, 0.165, 16.0,  3.2);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Side-elevation audit camera showing crater rim, airborne parabola clearance, and ground slam flush contact
    eye = vec3f(9.20, 1.95, -1.40);
    at  = vec3f(0.00, 1.85, -1.40);
    fov_deg = 36.0;
  } else if mode == 2u {
    // Wide volcano-establishing vista
    eye = vec3f(0.0, 1.45, 9.60);
    at  = vec3f(0.0, 3.10, -1.80);
    fov_deg = 50.0;
  } else {
    // Head-tracked face close-up for strict Beats 4-5 eye/fissure gating audit
    let yaw = gm.com_yaw.w;
    let face_fwd = vec3f(sin(yaw), 0.0, cos(yaw));
    let face_rgt = vec3f(cos(yaw), 0.0, -sin(yaw));
    eye = head_w + face_fwd * 2.45 + face_rgt * 0.24;
    at  = head_w + face_fwd * 0.10;
    fov_deg = 32.0;
  }

  let fwd = normalize(at - eye);
  let right = normalize(cross(fwd, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, fwd);
  let tan_half = tan(radians(fov_deg) * 0.5);
  let rd = normalize(fwd + right * (uv_ndc.x * aspect * tan_half) + up * (uv_ndc.y * tan_half));
  return array<vec3f, 2>(eye, rd);
}

fn nonfinite(c: vec3f) -> bool {
  return any((bitcast<vec3u>(c) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
}

@fragment fn fs_clay(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let dims = vec2f(frame.size.xy);
  let uv = px.xy / max(dims, vec2f(1.0));
  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let aspect = dims.x / max(dims.y, 1.0);

  let cam = make_camera(ndc, aspect);
  let ro = cam[0];
  let rd = cam[1];

  let gm0 = GolemMeta[0];
  let sim_t0   = gm0.lava_sig.w;
  let erup_int = gm0.volcano_sig.x;

  // Brooding volcanic twilight ash sky warming intensely behind the caldera during Beat 5 blast
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.018, 0.016, 0.024), vec3f(0.048, 0.056, 0.075), smoothstep(0.32, 0.88, h));
  let horizon_glow = exp(-8.5 * abs(rd.y + 0.01));
  col += mix(vec3f(0.36, 0.10, 0.02), vec3f(1.15, 0.28, 0.05), erup_int) * horizon_glow * 0.28;

  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 42.0;
  for (var step = 0u; step < 96u; step = step + 1u) {
    let p = ro + rd * t;
    let m = map_scene(p);
    if m.d < 0.0020 * max(1.0, t * 0.25) {
      hit = m;
      break;
    }
    t += m.d * 0.90;
    if t > max_t { break; }
  }

  let hit_dist = select(max_t, t, hit.mat != MAT_SKY);

  if hit.mat != MAT_SKY {
    let p = ro + rd * t;
    let n_raw = calc_normal(p);
    let v = -rd;
    let gm = GolemMeta[0];
    let eye_glow = gm.brow_ember.w; // STRICTLY 0.000 in Beats 1-3!
    let rumble   = gm.lava_sig.x;
    let roar_pk  = gm.lava_sig.y;
    let sim_t    = gm.lava_sig.w;

    if hit.mat == MAT_LAVA {
      // Bubbling incandescent molten lava pool inside caldera
      let d_c = p.xz - CRATER_CENTER;
      let crust = smoothstep(0.02, 0.26, hit.tone + 0.10 * sin(d_c.x * 5.2 + sim_t * 2.4) * cos(d_c.y * 4.8 - sim_t * 1.9));
      let hot = mix(vec3f(1.35, 0.20, 0.02), vec3f(6.8, 2.8, 0.45), crust);
      col = hot * (1.0 + 1.45 * erup_int);
    } else if hit.mat == MAT_EYE {
      // STRICT BEATS 4-5 GATING: cold jet-black glossy obsidian eyes in Beats 1-3, blazing amber->crimson in Beats 4-5!
      if eye_glow <= 0.001 {
        let fres = 0.05 + 0.95 * pow(1.0 - max(0.001, dot(n_raw, v)), 5.0);
        col = vec3f(0.003, 0.003, 0.004) + vec3f(0.35, 0.42, 0.52) * fres * 0.25;
      } else {
        let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
        let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
        let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
        let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
        let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
        let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
        col = eye_col * (0.95 + 0.55 * rumble + 1.20 * roar_pk);
      }
    } else {
      let is_obsidian = (hit.mat == MAT_STONE || hit.mat == MAT_HEAD);
      let n = select(n_raw, conchoidal_normal(p, n_raw), is_obsidian);

      let key_dir  = normalize(vec3f(-0.56, 0.74, 0.37));
      let rim_dir  = normalize(vec3f( 0.48, 0.44, -0.76));
      let lava_pos = vec3f(CRATER_CENTER.x, 1.10 + 2.8 * erup_int, CRATER_CENTER.y);
      let to_lava  = lava_pos - p;
      let lava_d2  = max(1.2, dot(to_lava, to_lava));
      let lava_dir = to_lava * inverseSqrt(lava_d2);

      let sh = soft_shadow(p + n_raw * 0.014, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n_raw);

      var albedo = vec3f(0.006, 0.007, 0.009);
      var rough  = 0.12;
      var seam_emit = vec3f(0.0);

      if hit.mat == MAT_FLOOR || hit.mat == MAT_CRATER {
        // Dark charred volcanic basalt ground & jagged caldera rock (albedo ~0.015-0.028, never pale grey!)
        let hex = abs(fract(p.xz * 0.85 + 0.5) - 0.5);
        let crack = 1.0 - smoothstep(0.015, 0.045, min(hex.x, hex.y));
        albedo = mix(vec3f(0.022, 0.021, 0.024), vec3f(0.006, 0.005, 0.006), crack * 0.65);
        rough = mix(0.68, 0.46, crack);
        // Subtle radial seismic impact glow ring on foreground basalt at ground slam (t = 3.45s)
        let slam_r = length(p.xz - vec2f(0.0, 0.55));
        let slam_ring = exp(-pow(slam_r - (3.2 * (1.0 - gm.volcano_sig.w)), 2.0) * 1.4) * gm.volcano_sig.w;
        seam_emit += vec3f(2.4, 0.55, 0.08) * slam_ring * crack * 0.65;
      } else if hit.mat == MAT_HEAD {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN HEAD (albedo 0.005-0.010, glossy conchoidal roughness 0.07-0.14!)
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(vec3f(0.007, 0.008, 0.011), vec3f(0.002, 0.001, 0.001), in_mouth * smoothstep(0.02, 0.12, jd));
        rough = 0.09;

        let crack = eval_face_fissures(q_loc);
        let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
        albedo = mix(albedo, vec3f(0.002, 0.002, 0.003), 0.75 * cold_lip);
        rough = mix(rough, 0.05, 0.65 * cold_lip);

        // STRICT BEATS 4-5 GATE: zero glowing fissures when rumble <= 0.001!
        if rumble > 0.001 {
          let scope_m = rumble * 0.49;
          let behind = scope_m - crack.arrival_m;
          let filled = smoothstep(0.0, 0.026, behind) * smoothstep(0.001, 0.06, rumble);
          let seam_core = 1.0 - smoothstep(0.15 * crack.half_w, 1.35 * crack.half_w, crack.dist_m);
          let seam_halo = 1.0 - smoothstep(0.9 * crack.half_w, 3.6 * crack.half_w, crack.dist_m);
          let pulse = 0.80 + 0.20 * sin(crack.arrival_m * 38.0 - sim_t * 14.0);
          let mag = (0.95 + 2.35 * roar_pk + 0.70 * gm.lava_sig.z) * pulse;
          let core_c = lava_palette(roar_pk, 0.85 * seam_core);
          let rim_c  = lava_palette(roar_pk, 0.18);
          seam_emit = filled * (core_c * seam_core * mag + rim_c * seam_halo * 0.22 * mag);
        }
        if roar_pk > 0.001 {
          let throat = in_mouth * smoothstep(0.06, 0.20, jd) * roar_pk;
          seam_emit += vec3f(2.8, 0.22, 0.02) * (throat * 0.55);
        }
      } else {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN BODY SLABS (NOT grey granite!)
        let tone = hit.tone;
        albedo = mix(vec3f(0.003, 0.004, 0.006), vec3f(0.011, 0.013, 0.017), tone);
        rough = mix(0.16, 0.06, tone);
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.05 + 0.95 * pow(1.0 - ndv, 5.0);

      // Razor-sharp glassy obsidian GGX-like specular lobe
      let spec_p = mix(18.0, 140.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.28 + 1.35 * (1.0 - rough)) * sh;

      // Blazing molten caldera + Beat 5 eruption backlight catching glossy obsidian facets!
      let h_lava = normalize(lava_dir + v);
      let ndl_lava = max(0.0, dot(n, lava_dir));
      let spec_lava = pow(max(0.0, dot(n, h_lava)), spec_p * 0.7) * (0.35 + 1.15 * (1.0 - rough));
      let lava_gain = (8.5 + 32.0 * erup_int) / (3.2 + lava_d2);
      let lava_col = mix(vec3f(2.4, 0.55, 0.08), vec3f(4.2, 1.15, 0.16), erup_int);

      let key_col = vec3f(1.95, 1.85, 1.75) * (ndl * sh);
      let sky_fill = vec3f(0.16, 0.24, 0.36) * (0.5 + 0.5 * n.y) * ao;
      let lava_diff = lava_col * (ndl_lava * lava_gain * 0.45 * ao);
      let rim = vec3f(0.45, 0.62, 0.85) * (pow(1.0 - ndv, 3.0) * max(0.0, dot(n, rim_dir)) * 0.85 * ao);
      let lava_rim = lava_col * (pow(1.0 - ndv, 2.4) * (0.35 + 0.65 * ndl_lava) * lava_gain * 0.48 * ao);

      var lit = albedo * (key_col + sky_fill + lava_diff)
              + vec3f(1.25, 1.20, 1.18) * (spec + fresnel * 0.22 * ao)
              + lava_col * (spec_lava * lava_gain * 0.55)
              + rim + lava_rim + seam_emit;

      // Dynamic orange->crimson eye radiance spill (strictly 0 in Beats 1-3!)
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, eye_glow)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, eye_glow);
      lit += (albedo * 1.2 + vec3f(0.05, 0.018, 0.005)) * spill;

      let fog = 1.0 - exp(-0.0012 * t * t);
      col = mix(lit, vec3f(0.032, 0.028, 0.036), fog);
    }
  }

  // Volumetric Towering Volcano Blast + Ash Plume + Shockwave Ring behind the obsidian gorilla!
  col += volcano_eruption_volume(ro, rd, hit_dist, sim_t0, gm0.volcano_sig);

  // Additive volcanic eye halo (strictly gated to Beats 4-5!)
  let boost_h = gm0.brow_ember.w;
  if boost_h > 0.001 {
    let rpk_h = gm0.lava_sig.y;
    let halo_tint = mix(vec3f(1.6, 0.50, 0.08), vec3f(2.6, 0.20, 0.03), rpk_h);
    for (var e = 0u; e < 2u; e = e + 1u) {
      let ec = select(gm0.eye_r.xyz, gm0.eye_l.xyz, e == 0u);
      let te = dot(ec - ro, rd);
      if te > 0.0 && te < hit_dist + 0.12 {
        let d_ray = length((ro + rd * te) - ec);
        let halo = exp(-d_ray * mix(16.0, 11.0, rpk_h)) * 0.13 * boost_h;
        col += halo_tint * halo;
      }
    }
  }

  if {{AUDIT}}() > 0.5 {
    return vec4f(select(vec3f(0.0), vec3f(1.0, 0.0, 1.0), nonfinite(col)), 1.0);
  }

  let mapped = aces_film(col);
  let vig = pow(clamp(16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y), 1e-4, 1.0), 0.07);
  return vec4f(clamp(mapped * vig, vec3f(0.0), vec3f(1.0)), 1.0);
}
