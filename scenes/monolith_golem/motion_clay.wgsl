// Obsidian Gorilla Volcano v4 — Study 04: emerge_04_shaman_obsidian_wizard
// Fast 1-bounce sculptural raymarcher featuring:
// 1. TRUE JET-BLACK VOLCANIC OBSIDIAN shading (albedo 0.003-0.011, conchoidal fracture normal ripples,
//    sharp specular cleavage roughness 0.06-0.16, fiery volcanic caldera backlight — ZERO grey granite!).
// 2. STRICT BEAT 4-5 GATED EYE & ORBITAL FISSURE GLOW:
//    - Beats 1-3 (t <= 4.00 s): MAT_EYE, orbital fissures, throat & eye halo are 100% cold dark obsidian!
//    - Beats 4-5 (t > 4.00 s): Eyes & 4-branch orbital cracks ignite blazing amber -> volcanic crimson!
// 3. Volcanic crater geometry (jagged basalt rim at z=-5.20, y_rim=1.32m), active bubbling magma pool
//    with swelling/popping domes, seismic ground-slam shock ring, and synchronized Beat 5 caldera
//    detonation (towering 10m+ lava fountain, billowing fireball/ash plume, radial shockwave).

struct PosedBlock {
  center_radius: vec4f,
  info: vec4f,
  planes: array<vec4f, 11>,
}

struct PosedMeta {
  head_pos_jaw: vec4f,
  head_q_inv: vec4f,
  brow_ember: vec4f,
  eye_l: vec4f,
  eye_r: vec4f,
  com_yaw: vec4f,
  groups: array<vec4f, 8>,
  audit0: vec4f,
  lava_sig: vec4f,    // x: rumble_signal, y: roar_peak_signal, z: chest_flash, w: sim_time
  volcano_sig: vec4f, // x: eruption_intensity, y: eruption_age, z: wizard_apex_env, w: slam_shock
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;

const MAT_SKY:    u32 = 0u;
const MAT_FLOOR:  u32 = 1u;
const MAT_DAIS:   u32 = 2u;
const MAT_STONE:  u32 = 3u;
const MAT_HEAD:   u32 = 4u;
const MAT_EYE:    u32 = 5u;
const MAT_CRATER: u32 = 6u;
const MAT_LAVA:   u32 = 7u;

const BIND_HEAD: vec3f = vec3f(-0.06, 2.08, 0.73);
const CRATER_CENTER: vec3f = vec3f(0.0, 0.0, -5.20);
const CRATER_R_IN:   f32   = 2.80;
const CRATER_R_RIM:  f32   = 3.05;
const CRATER_RIM_Y:  f32   = 1.32;
const LAVA_BASE_Y:   f32   = 0.30;

@vertex fn vs_clay(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn hash31(p: vec3f) -> f32 {
  var q = fract(p * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

fn vnoise3(p: vec3f) -> f32 {
  let i = floor(p);
  let f = fract(p);
  let u = f * f * (3.0 - 2.0 * f);
  let n000 = hash31(i + vec3f(0.0, 0.0, 0.0));
  let n100 = hash31(i + vec3f(1.0, 0.0, 0.0));
  let n010 = hash31(i + vec3f(0.0, 1.0, 0.0));
  let n110 = hash31(i + vec3f(1.0, 1.0, 0.0));
  let n001 = hash31(i + vec3f(0.0, 0.0, 1.0));
  let n101 = hash31(i + vec3f(1.0, 0.0, 1.0));
  let n011 = hash31(i + vec3f(0.0, 1.0, 1.0));
  let n111 = hash31(i + vec3f(1.0, 1.0, 1.0));
  let nx00 = mix(n000, n100, u.x);
  let nx10 = mix(n010, n110, u.x);
  let nx01 = mix(n001, n101, u.x);
  let nx11 = mix(n011, n111, u.x);
  return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

fn fbm3(p: vec3f) -> f32 {
  var v = 0.0;
  var a = 0.5;
  var q = p;
  for (var i = 0u; i < 3u; i = i + 1u) {
    v += a * vnoise3(q);
    q = q * 2.07 + vec3f(13.1, 7.7, 5.3);
    a *= 0.5;
  }
  return v;
}

// Conchoidal volcanic glass fracture normal perturbation & glossy cleavage band factor
fn obsidian_conchoidal(p: vec3f, n: vec3f) -> vec4f {
  let s1 = sin(p.x * 18.0 + p.y * 14.0 + 3.2 * sin(p.z * 9.0));
  let s2 = cos(p.y * 23.0 - p.z * 17.0 + 2.6 * cos(p.x * 11.0));
  let ripple = 0.5 + 0.5 * sin(length(p.xy * 11.0 + vec2f(s1, s2)) * 1.45);
  let micro = vnoise3(p * 24.0) - 0.5;
  let eps = 0.015;
  let gx = sin((p.x + eps) * 18.0 + p.y * 14.0) - sin((p.x - eps) * 18.0 + p.y * 14.0);
  let gy = cos((p.y + eps) * 23.0 - p.z * 17.0) - cos((p.y - eps) * 23.0 - p.z * 17.0);
  let gz = sin((p.z + eps) * 19.0 + p.x * 13.0) - sin((p.z - eps) * 19.0 + p.x * 13.0);
  let pert = vec3f(gx, gy, gz) * 0.14 + vec3f(micro) * 0.04;
  let n_out = normalize(n + pert - n * dot(pert, n));
  return vec4f(n_out, clamp(ripple, 0.0, 1.0));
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

// Jagged basalt volcanic crater heightfield (y = 1.32m flush grab ledge on front lip z ~ -2.18m!)
fn crater_height(xz: vec2f) -> f32 {
  let rel = xz - CRATER_CENTER.xz;
  let r = length(rel);
  let ang = atan2(rel.y, rel.x);
  // Keep front rim grab zone (rel.y > 1.8, |rel.x| < 1.65) cleanly leveled at CRATER_RIM_Y = 1.32m!
  let front_grab = smoothstep(1.2, 2.2, rel.y) * (1.0 - smoothstep(1.35, 2.15, abs(rel.x)));
  let crag = (0.34 * sin(ang * 7.0 + 0.6) + 0.22 * cos(ang * 13.0 - 1.1) + 0.14 * sin(ang * 21.0)) * (1.0 - 0.92 * front_grab);
  let rim_h = CRATER_RIM_Y + crag;

  // Inner caldera pit drops smoothly below magma surface for r < CRATER_R_IN
  let inner_wall = smoothstep(CRATER_R_IN - 0.55, CRATER_R_RIM, r);
  // Outer volcanic apron slopes smoothly to y = 0.0 before r = 5.15m (flat foreground arena at z = +0.55m!)
  let outer_slope = 1.0 - smoothstep(CRATER_R_RIM + 0.15, 5.15, r);
  let wall_prof = inner_wall * outer_slope;
  let pit_floor = mix(-2.85, 0.0, smoothstep(CRATER_R_IN - 0.45, CRATER_R_IN + 0.10, r));
  let rock_ridge = 0.08 * sin(r * 4.5 + ang * 5.0) * wall_prof * (1.0 - 0.85 * front_grab);
  return mix(pit_floor, rim_h + rock_ridge, wall_prof);
}

// Active bubbling molten lava surface inside the caldera (swelling/popping domes + eruption heave!)
fn lava_height(xz: vec2f, sim_t: f32, erupt: f32) -> f32 {
  let rel = xz - CRATER_CENTER.xz;
  var h = LAVA_BASE_Y + 0.04 * sin(rel.x * 2.4 + sim_t * 2.2) * cos(rel.y * 2.6 - sim_t * 1.9);
  // 5 animated swelling/popping viscous magma domes
  let centers = array<vec2f, 5>(
    vec2f(-0.95,  0.85),
    vec2f( 1.05,  0.65),
    vec2f( 0.05, -0.35),
    vec2f(-1.25, -0.95),
    vec2f( 0.85, -1.15)
  );
  let phases = array<f32, 5>(0.0, 1.4, 2.7, 4.1, 5.3);
  for (var i = 0u; i < 5u; i = i + 1u) {
    let cyc = fract(sim_t * 0.62 + phases[i] * 0.17);
    let swell = sin(cyc * 3.14159265) * (1.0 - smoothstep(0.86, 1.0, cyc));
    let d2 = dot(rel - centers[i], rel - centers[i]);
    h += (0.28 + 0.18 * erupt) * swell * exp(-d2 * 2.4);
  }
  // Upward surge as arm bursts through crust (1.28-1.85s) and during Beat 5 caldera detonation!
  let arm_surge = sm5(1.24, 1.48, sim_t) * (1.0 - sm5(1.62, 2.05, sim_t));
  let d_arm = length(rel - vec2f(1.18, 2.35));
  h += 0.34 * arm_surge * exp(-d_arm * d_arm * 2.6);
  h += 0.55 * erupt * exp(-dot(rel, rel) * 0.35);
  return h;
}

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  let sim_t = gm.lava_sig.w;
  let erupt = gm.volcano_sig.x;

  // Foreground basalt arena floor & sculpted volcanic crater ring
  let rel_c = p.xz - CRATER_CENTER.xz;
  let r_c = length(rel_c);
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  if r_c < 5.6 {
    let ch = crater_height(p.xz);
    let d_cr = (p.y - ch) * 0.62;
    best_d = d_cr;
    best_m = select(MAT_FLOOR, MAT_CRATER, r_c < 5.15);
    best_t = clamp((ch - 0.1) / 1.4, 0.0, 1.0);

    // Molten lava surface inside caldera pit
    if r_c < CRATER_R_IN + 0.25 {
      let lh = lava_height(p.xz, sim_t, erupt);
      let d_lv = (p.y - lh) * 0.72;
      if d_lv < best_d {
        best_d = d_lv;
        best_m = MAT_LAVA;
        best_t = clamp((lh - LAVA_BASE_Y) * 2.4, 0.0, 1.0);
      }
    }
  }

  // 65 posed obsidian body slabs grouped into 7 BVH bounding spheres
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

  // 66th rock: Sculpted obsidian gorilla head & recessed sockets/eyes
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
  for (var i = 0u; i < 38u; i = i + 1u) {
    let h = map_scene(ro + rd * t).d;
    res = min(res, clamp(k * h / max(t, 1e-4), 0.0, 1.0));
    t += clamp(h, 0.018, 0.38);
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
  let warm_core = vec3f(3.6, 1.55, 0.20);
  let warm_rim  = vec3f(1.7, 0.42, 0.03);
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
  let radius_reach = mix(0.55, 1.15, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.052 / (0.042 + d2);
  let tint = mix(vec3f(2.5, 0.78, 0.11), vec3f(4.2, 0.34, 0.04), roar_pk);
  return tint * (face * fall * boost);
}

// Volumetric Beat 5 Caldera Detonation: towering 10m+ lava fountain + ash/fireball mushroom plume + shockwave ring
fn eval_volcano_plume(ro: vec3f, rd: vec3f, max_dist: f32, sim_t: f32, erupt: f32, age: f32) -> vec4f {
  if erupt <= 0.002 { return vec4f(0.0); }
  let base = vec3f(CRATER_CENTER.x, LAVA_BASE_Y, CRATER_CENTER.z);
  let v_c = base - ro;
  let t_plane = dot(v_c, rd);
  if t_plane <= 0.0 || t_plane > max_dist + 4.5 { return vec4f(0.0); }

  let plume_h = mix(1.5, 11.2, smoothstep(0.0, 0.55, age)) + 1.4 * smoothstep(0.45, 1.85, age);
  var accum_col = vec3f(0.0);
  var accum_a   = 0.0;

  // March 12 depth samples through the caldera column behind the gorilla
  let t0 = max(0.2, t_plane - 4.2);
  let t1 = min(max_dist, t_plane + 4.2);
  if t1 > t0 {
    let dt_s = (t1 - t0) / 12.0;
    for (var s = 0u; s < 12u; s = s + 1u) {
      let ts = t0 + (f32(s) + 0.5) * dt_s;
      let p = ro + rd * ts;
      let h = p.y - LAVA_BASE_Y;
      if h < -0.2 || h > plume_h + 3.5 { continue; }

      let r_xz = length(p.xz - CRATER_CENTER.xz);
      let hn = clamp(h / max(plume_h, 1.0), 0.0, 1.5);
      let turb = fbm3(p * 0.45 - vec3f(0.0, sim_t * 3.8, 0.0));

      // 1. Towering incandescent central magma fountain jet
      let jet_r = mix(1.45, 0.85, hn) + 0.45 * (turb - 0.5);
      let jet_d = (1.0 - smoothstep(jet_r * 0.35, jet_r * 1.15, r_xz)) * (1.0 - smoothstep(0.75, 1.05, hn));

      // 2. Expanding volcanic fireball & dark ash mushroom crown
      let crown_y = plume_h * 0.78;
      let crown_r = mix(1.2, 4.6, smoothstep(0.10, 1.45, age));
      let d_crown = length(vec3f((p.x - CRATER_CENTER.x) / crown_r, (p.y - crown_y) / (crown_r * 0.62), (p.z - CRATER_CENTER.z) / crown_r));
      let crown_d = (1.0 - smoothstep(0.45, 1.08, d_crown - 0.28 * (turb - 0.5))) * smoothstep(0.12, 0.42, age);

      let dens = clamp((jet_d * 0.85 + crown_d * 0.65) * erupt * dt_s * 0.95, 0.0, 0.95);
      if dens > 0.002 {
        let hot = clamp(jet_d * 1.15 + crown_d * (0.75 - 0.45 * d_crown) * (0.65 + 0.5 * turb), 0.0, 1.0);
        let ash = vec3f(0.055, 0.048, 0.052);
        let fire = mix(vec3f(3.8, 0.55, 0.05), vec3f(10.5, 4.4, 0.75), hot * hot);
        let sample_col = mix(ash, fire, smoothstep(0.18, 0.82, hot));
        accum_col += (1.0 - accum_a) * sample_col * dens;
        accum_a += (1.0 - accum_a) * dens;
        if accum_a > 0.96 { break; }
      }
    }
  }

  // 3. Radial expanding shockwave ring cutting outward from caldera mouth
  let sw_age = max(0.0, sim_t - 6.95);
  if sw_age > 0.0 && sw_age < 1.55 {
    let sw_r = 2.6 + sw_age * 11.5;
    let sw_y = 2.6 + sw_age * 2.4;
    let p_sw = ro + rd * t_plane;
    let d_ring = abs(length(p_sw.xz - CRATER_CENTER.xz) - sw_r);
    let d_y = abs(p_sw.y - sw_y);
    let sw = exp(-d_ring * d_ring * 1.8 - d_y * d_y * 2.2) * (1.0 - sw_age / 1.55) * erupt;
    accum_col += vec3f(4.8, 1.85, 0.45) * sw * 0.75;
  }

  return vec4f(accum_col, clamp(accum_a, 0.0, 1.0));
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

  var eye = vec3f(0.0, 2.0, 8.4);
  var at  = vec3f(0.0, 1.5, -1.2);
  var fov_deg = 38.0;

  if mode == 0u {
    // 5-Beat Shaman Obsidian Wizard Hero Camera Choreography:
    let b2 = sm5(1.22, 1.85, t);
    let b3 = sm5(2.55, 3.20, t);
    let b4 = sm5(3.92, 4.38, t);
    let b5 = sm5(6.15, 7.00, t);

    // Beat 1: Bubbling volcanic crater establishing shot
    let e1 = vec3f(-1.20, 2.65, 3.85);
    let a1 = vec3f( 0.00, 0.90, -4.60);

    // Beat 2: Solo obsidian arm bursts through magma -> rim grab -> deliberate climb & gaze lock
    let e2 = vec3f( 0.72, 2.25, 3.85);
    let a2 = vec3f( 0.05, 1.75, -2.55);

    // Beat 3: Wide dynamic sweep with clean vault-apex headroom (+1.6m above rim) & foreground ground slam
    let e3 = vec3f( 4.10, 2.35, 7.20);
    let a3 = vec3f( 0.00, 2.25, -1.05);

    // Beat 4: Low-angle fierce hero roar & chest beats (full crown headroom)
    let e4 = vec3f( 0.65, 1.55, 6.15);
    let a4 = vec3f( 0.00, 1.88,  0.45);

    // Beat 5: Epic wide low-angle shaman wizard summon + towering caldera detonation behind him!
    let e5 = vec3f( 0.00, 1.45, 9.55);
    let a5 = vec3f( 0.00, 3.15, -1.65);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(36.0, 46.0, b3), 37.0, b4), 48.0, b5);

    // Seismic damped camera tremor on rim slam, ground stomp, chest beats & volcano detonation!
    let tr = {{CAM_TREMOR}}(t, 1.82, 0.040, 18.0, 10.0)
           + {{CAM_TREMOR}}(t, 3.60, 0.165, 20.0,  8.5)
           + {{CAM_TREMOR}}(t, 4.74, 0.085, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 5.10, 0.085, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 5.46, 0.105, 21.0, 10.0)
           + {{CAM_TREMOR}}(t, 6.95, 0.140, 19.0,  7.0)
           + {{CAM_TREMOR}}(t, 7.12, 0.185, 17.0,  5.5);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Side-profile kinematic audit camera (crater rim -> parabolic leap -> foreground slam)
    eye = vec3f(10.8, 2.45, -1.65);
    at  = vec3f( 0.0, 1.75, -1.65);
    fov_deg = 32.0;
  } else if mode == 2u {
    // Low-angle wide shaman wizard & caldera detonation showcase
    eye = vec3f(0.0, 1.38, 9.20);
    at  = vec3f(0.0, 2.90, -1.80);
    fov_deg = 46.0;
  } else {
    // Head-tracked close-up for strict Beat 4-5 eye & orbital fissure gating audit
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
  let sim_t_bg = gm0.lava_sig.w;
  let erupt_bg = gm0.volcano_sig.x;
  let age_bg   = gm0.volcano_sig.y;

  // Dramatic volcanic twilight sky (glows fiery orange-crimson behind the caldera during eruption!)
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.025, 0.020, 0.030), vec3f(0.065, 0.088, 0.125), smoothstep(0.32, 0.88, h));
  let horizon_glow = exp(-7.5 * abs(rd.y - 0.04));
  let caldera_sky = exp(-5.0 * abs(rd.x)) * exp(-3.2 * max(0.0, rd.y + 0.02));
  col += vec3f(0.32, 0.09, 0.025) * horizon_glow * (0.35 + 1.25 * erupt_bg);
  col += vec3f(1.85, 0.42, 0.06) * caldera_sky * (0.22 + 1.45 * erupt_bg);

  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 44.0;
  for (var step = 0u; step < 110u; step = step + 1u) {
    let p = ro + rd * t;
    let m = map_scene(p);
    if m.d < 0.0020 * max(1.0, t * 0.24) {
      hit = m;
      break;
    }
    t += m.d * 0.90;
    if t > max_t { break; }
  }

  let surf_t = select(max_t, t, hit.mat != MAT_SKY);

  if hit.mat != MAT_SKY {
    let p = ro + rd * t;
    var n = calc_normal(p);
    let v = -rd;
    let gm = GolemMeta[0];
    let boost   = gm.brow_ember.w;
    let rumble  = gm.lava_sig.x;
    let roar_pk = gm.lava_sig.y;
    let sim_t   = gm.lava_sig.w;
    let erupt   = gm.volcano_sig.x;
    let slam_sh = gm.volcano_sig.w;

    if hit.mat == MAT_LAVA {
      let rel = p.xz - CRATER_CENTER.xz;
      let crust_n = fbm3(vec3f(rel * 1.35, sim_t * 0.35));
      let vein = smoothstep(0.32, 0.72, crust_n + 0.32 * hit.tone + 0.30 * erupt);
      let dark_slag = vec3f(0.012, 0.009, 0.010);
      let hot_magma = mix(vec3f(2.8, 0.45, 0.03), vec3f(9.5, 4.2, 0.65), vein * vein);
      col = mix(dark_slag, hot_magma, vein);
    } else if hit.mat == MAT_EYE && max(rumble, roar_pk) > 0.001 {
      // STRICT BEAT 4-5 GATE: Eyes only ignite when rumble or roar_pk > 0.001!
      let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
      let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
      let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
      let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
      let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
      let gate = smoothstep(0.001, 0.12, max(rumble, roar_pk));
      let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
      col = eye_col * gate * (1.05 + 0.60 * rumble + 1.35 * roar_pk);
    } else {
      let key_dir = normalize(vec3f(-0.56, 0.74, 0.37));
      let rim_dir = normalize(vec3f( 0.52, 0.48, -0.71));
      let sh = soft_shadow(p + n * 0.014, key_dir, 0.03, 14.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.005, 0.006, 0.008);
      var rough = 0.10;
      var seam_emit = vec3f(0.0);
      var is_obsidian = false;

      if hit.mat == MAT_FLOOR {
        // Dark volcanic basalt foreground arena + seismic ground-slam crack glow!
        let g1 = abs(fract(p.xz * 0.85 + 0.5) - 0.5);
        let crack = 1.0 - smoothstep(0.015, 0.040, min(g1.x, g1.y));
        let grain = vnoise3(p * 3.8);
        albedo = mix(vec3f(0.016, 0.017, 0.020), vec3f(0.032, 0.030, 0.034), grain) * (1.0 - 0.55 * crack);
        rough = 0.78;
        if slam_sh > 0.01 {
          let r_sl = length(p.xz - vec2f(0.0, 0.55));
          let ring = exp(-pow(r_sl - (1.2 + (1.0 - slam_sh) * 3.2), 2.0) * 3.5) * slam_sh;
          seam_emit += vec3f(3.2, 0.68, 0.08) * ring * (0.35 + 0.65 * crack);
        }
      } else if hit.mat == MAT_CRATER {
        // Charred dark volcanic basalt crater rim with subtle magma heat reflection on inner wall
        let rel = p.xz - CRATER_CENTER.xz;
        let r_c = length(rel);
        let rock_n = fbm3(p * 2.6);
        albedo = mix(vec3f(0.010, 0.010, 0.012), vec3f(0.026, 0.022, 0.024), rock_n);
        rough = mix(0.62, 0.85, rock_n);
        let inner_heat = (1.0 - smoothstep(CRATER_R_IN - 0.2, CRATER_R_RIM + 0.35, r_c)) * (1.0 - smoothstep(0.25, 1.50, p.y));
        seam_emit += vec3f(1.8, 0.34, 0.04) * inner_heat * (0.45 + 1.25 * erupt);
      } else if hit.mat == MAT_EYE {
        // Cold jet-black glossy obsidian eye during Beats 1-3 (zero emission!)
        is_obsidian = true;
        albedo = vec3f(0.003, 0.0035, 0.0045);
        rough = 0.06;
      } else if hit.mat == MAT_HEAD {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN HEAD (albedo 0.004-0.009, conchoidal cleavage!)
        is_obsidian = true;
        let conch = obsidian_conchoidal(p, n);
        n = conch.xyz;
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(vec3f(0.004, 0.0045, 0.0055), vec3f(0.009, 0.010, 0.012), conch.w);
        albedo = mix(albedo, vec3f(0.002, 0.001, 0.001), in_mouth * smoothstep(0.02, 0.12, jd));
        rough = mix(0.065, 0.165, conch.w);

        let crack = eval_face_fissures(q_loc);
        let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
        albedo = mix(albedo, vec3f(0.002, 0.002, 0.0025), 0.72 * cold_lip);
        rough = mix(rough, 0.08, 0.65 * cold_lip);

        // STRICT BEAT 4-5 ZERO-LEAK GATE: zero glowing seams when rumble <= 0.001!
        if rumble > 0.001 {
          let scope_m = rumble * 0.49;
          let behind = scope_m - crack.arrival_m;
          let filled = smoothstep(0.0, 0.026, behind) * smoothstep(0.001, 0.06, rumble);
          let seam_core = 1.0 - smoothstep(0.15 * crack.half_w, 1.35 * crack.half_w, crack.dist_m);
          let seam_halo = 1.0 - smoothstep(0.9 * crack.half_w, 3.6 * crack.half_w, crack.dist_m);
          let pulse = 0.80 + 0.20 * sin(crack.arrival_m * 38.0 - sim_t * 14.0);
          let mag = (0.95 + 2.35 * roar_pk + 0.75 * gm.lava_sig.z) * pulse;
          let core_c = lava_palette(roar_pk, 0.85 * seam_core);
          let rim_c  = lava_palette(roar_pk, 0.18);
          seam_emit = filled * (core_c * seam_core * mag + rim_c * seam_halo * 0.24 * mag);
        }
        if roar_pk > 0.001 {
          let throat = in_mouth * smoothstep(0.06, 0.20, jd) * roar_pk;
          seam_emit += vec3f(2.6, 0.22, 0.025) * (throat * 0.50);
        }
      } else {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN BODY SLABS (0% grey granite!)
        is_obsidian = true;
        let conch = obsidian_conchoidal(p, n);
        n = conch.xyz;
        let tone = hit.tone;
        // 90% mirror-black volcanic glass + 10% dark charred bevel accents (albedo <= 0.012!)
        let glass_col = mix(vec3f(0.003, 0.0035, 0.0045), vec3f(0.0095, 0.0105, 0.0120), tone * 0.65 + conch.w * 0.35);
        albedo = glass_col;
        rough = mix(0.06, 0.17, 0.55 * conch.w + 0.45 * (1.0 - tone));
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let f0 = select(0.04, 0.052, is_obsidian);
      let fresnel = f0 + (1.0 - f0) * pow(1.0 - ndv, 5.0);
      let spec_p = mix(16.0, 140.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * mix(0.18, 1.15, 1.0 - rough) * sh;

      // Fiery volcanic caldera rim backlight from behind the gorilla!
      let to_caldera = vec3f(0.0, 2.8 + 3.5 * erupt, CRATER_CENTER.z) - p;
      let cald_d = max(1.2, length(to_caldera));
      let cald_dir = to_caldera / cald_d;
      let h_cald = normalize(cald_dir + v);
      let cald_spec = pow(max(0.0, dot(n, h_cald)), mix(14.0, 96.0, 1.0 - rough)) * mix(0.20, 1.35, 1.0 - rough);
      let cald_wrap = max(0.0, dot(n, cald_dir) * 0.65 + 0.35);
      let cald_pow = (0.45 + 2.85 * erupt) / (0.18 + 0.025 * cald_d * cald_d);
      let cald_light = vec3f(2.4, 0.58, 0.09) * cald_pow;

      let key_col = vec3f(1.95, 1.82, 1.65) * (ndl * sh);
      let sky_fill = vec3f(0.16, 0.24, 0.38) * (0.5 + 0.5 * n.y) * ao;
      let ground_bounce = vec3f(0.24, 0.09, 0.03) * max(0.0, -n.y) * ao * (0.55 + 0.85 * erupt);
      let rim = vec3f(0.45, 0.62, 0.88) * (pow(1.0 - ndv, 3.0) * max(0.0, dot(n, rim_dir)) * 0.85 * ao);

      var lit = albedo * (key_col + sky_fill + ground_bounce + cald_light * cald_wrap)
              + vec3f(1.15, 1.18, 1.25) * (spec + fresnel * select(0.14, 0.32, is_obsidian) * ao)
              + cald_light * (cald_spec + fresnel * 0.55 * cald_wrap)
              + rim + seam_emit;

      // Dynamic eye & fissure radiance spill (strictly 0 in Beats 1-3 because boost == 0!)
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, boost)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, boost);
      lit += (albedo * 1.40 + vec3f(0.045, 0.018, 0.006)) * spill;

      let fog = 1.0 - exp(-0.0012 * t * t);
      let fog_col = mix(vec3f(0.036, 0.038, 0.052), vec3f(0.22, 0.075, 0.025), erupt * 0.65);
      col = mix(lit, fog_col, fog);
    }
  }

  // Composite towering Beat 5 caldera eruption plume & shockwave (depth-tested against surf_t!)
  let plume = eval_volcano_plume(ro, rd, surf_t, sim_t_bg, erupt_bg, age_bg);
  col = col * (1.0 - plume.a) + plume.rgb;

  // Soft additive volcanic eye halo — STRICTLY GATED to Beats 4-5 (boost_h > 0.001)!
  let gm_h = GolemMeta[0];
  let boost_h = gm_h.brow_ember.w;
  if boost_h > 0.001 {
    let rpk_h = gm_h.lava_sig.y;
    let halo_tint = mix(vec3f(1.5, 0.48, 0.07), vec3f(2.4, 0.18, 0.03), rpk_h);
    for (var e = 0u; e < 2u; e = e + 1u) {
      let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
      let te = dot(ec - ro, rd);
      if te > 0.0 && te < surf_t + 0.12 {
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
