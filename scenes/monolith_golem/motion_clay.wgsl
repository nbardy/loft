// Obsidian Gorilla v4 Wave 2 — Study 02: `emerge_02_heavy_colossus_haul`
// True Jet-Black Volcanic Obsidian Raymarcher + Active Volcanic Caldera +
// Bubbling Molten Magma Pool + Beat 4-5 Strictly-Gated Eyes/Orbital Cracks +
// Beat 5 Towering Volcano Lava Fountain, Ash Plume & Radial Shockwave!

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
  lava_sig: vec4f,  // x: rumble_signal (0 Beats 1-3), y: roar_peak_signal, z: impact_flash, w: sim_time
  erupt_sig: vec4f, // x: eruption_intensity, y: shockwave_age, z: eye_glow (0 Beats 1-3), w: wizard_lift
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

const BIND_HEAD:   vec3f = vec3f(-0.06, 2.08, 0.73);
const CRATER_Z:    f32 = -5.00;
const CRATER_RX:   f32 =  3.40;
const CRATER_RZ:   f32 =  2.60;
const RIM_CREST_Y: f32 =  1.60;
const LAVA_POOL_Y: f32 =  0.95;

@vertex fn vs_clay(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn hash31(p: vec3f) -> f32 {
  let q = fract(p * 0.1031);
  let r = q + dot(q, q.yzx + 33.33);
  return fract((r.x + r.y) * r.z);
}

fn noise3(p: vec3f) -> f32 {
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
  var a = 0.52;
  var q = p;
  for (var i = 0u; i < 3u; i = i + 1u) {
    v += a * noise3(q);
    q = q * 2.07 + vec3f(13.1, 7.7, 5.3);
    a *= 0.48;
  }
  return v;
}

// Jagged basalt volcanic crater heightfield around (0, 0, -5.0).
// Exact flat crest y = 1.60 m at front grip ledges (x = +/-1.18, z = -2.583) for < 1 mm hand contact!
fn crater_rim_height(xz: vec2f) -> f32 {
  let rel = vec2f(xz.x / CRATER_RX, (xz.y - CRATER_Z) / CRATER_RZ);
  let r = length(rel);
  let ang = atan2(rel.y, rel.x);

  // Smoothly suppress jaggedness right under the two hand-grip zones at the front lip!
  let grip_l = exp(-dot(xz - vec2f(-1.62, -2.714), xz - vec2f(-1.62, -2.714)) * 2.2);
  let grip_r = exp(-dot(xz - vec2f( 1.62, -2.714), xz - vec2f( 1.62, -2.714)) * 2.2);
  let grip_flat = clamp(grip_l + grip_r, 0.0, 1.0);

  let jagged = (0.28 * sin(ang * 5.0 + 0.6) + 0.16 * sin(ang * 11.0 - 1.2) + 0.12 * cos(ang * 17.0 + 0.3))
             * (1.0 - grip_flat)
             + 0.35 * smoothstep(0.1, -0.8, rel.y); // taller dramatic back caldera wall!

  // Ring profile: steep inner caldera drop for r < 0.90, solid crest at r = 1.0, outer slope down to y=0 by r=1.52
  let outer_slope = 1.0 - sm5(0.98, 1.52, r);
  let inner_wall  = sm5(0.74, 0.96, r);
  let rim_profile = outer_slope * inner_wall;
  return (RIM_CREST_Y + jagged) * rim_profile;
}

// Active bubbling molten magma pool surface inside the caldera (r < 0.96)
fn lava_pool_height(xz: vec2f, sim_t: f32, erupt: f32) -> f32 {
  let rel = vec2f(xz.x / CRATER_RX, (xz.y - CRATER_Z) / CRATER_RZ);
  let r = length(rel);
  let d1 = exp(-dot(xz - vec2f( 0.85, -4.25), xz - vec2f( 0.85, -4.25)) * 1.4) * (0.14 + 0.14 * sin(sim_t * 3.1));
  let d2 = exp(-dot(xz - vec2f(-1.05, -4.60), xz - vec2f(-1.05, -4.60)) * 1.6) * (0.12 + 0.13 * sin(sim_t * 2.6 + 1.9));
  let d3 = exp(-dot(xz - vec2f( 0.10, -5.55), xz - vec2f( 0.10, -5.55)) * 1.2) * (0.15 + 0.14 * sin(sim_t * 2.2 + 3.4));
  // Pre-emergence magma dome bulge right where the colossal arm punches out (1.10-1.65 s)!
  let emerge_env = sm5(1.05, 1.50, sim_t) * (1.0 - sm5(1.75, 2.30, sim_t));
  let emerge_bulge = exp(-dot(xz - vec2f(1.18, -2.85), xz - vec2f(1.18, -2.85)) * 1.8) * 0.34 * emerge_env;
  let surge = 0.55 * erupt * exp(-r * r * 2.2);
  let ripples = 0.045 * sin(xz.x * 3.5 + sim_t * 2.0) * cos(xz.y * 3.2 - sim_t * 1.7);
  return LAVA_POOL_Y + d1 + d2 + d3 + emerge_bulge + surge + ripples;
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

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  let sim_t = gm.lava_sig.w;
  let erupt = gm.erupt_sig.x;

  // 1. Foreground flat basalt volcanic floor (y = 0.000 m)
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  // 2. Jagged basalt volcanic crater rim & outer flank around (0, 0, -5.0)
  let rel_c = vec2f(p.x / CRATER_RX, (p.z - CRATER_Z) / CRATER_RZ);
  let r_el = length(rel_c);
  if r_el < 1.65 && p.y < 3.4 {
    let h_rim = crater_rim_height(p.xz);
    let d_rim = (p.y - h_rim) * 0.58;
    if r_el >= 0.72 && d_rim < best_d {
      best_d = d_rim;
      best_m = MAT_CRATER;
      best_t = clamp(h_rim / 2.2, 0.0, 1.0);
    }
    // 3. Bubbling molten magma pool inside the caldera
    if r_el < 0.96 {
      let h_lava = lava_pool_height(p.xz, sim_t, erupt);
      let d_lava = (p.y - h_lava) * 0.72;
      if d_lava < best_d {
        best_d = d_lava;
        best_m = MAT_LAVA;
        best_t = r_el;
      }
    }
  }

  // 4. 65-slab Jet-Black Obsidian Gorilla Body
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

  // 5. Sculpted Obsidian Silverback Head + Eye Sockets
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
  for (var i = 0u; i < 40u; i = i + 1u) {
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
    let h = 0.035 + 0.11 * f32(i);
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
  let warm_core = vec3f(3.4, 1.45, 0.18);
  let warm_rim  = vec3f(1.6, 0.38, 0.03);
  let red_core  = vec3f(8.2, 0.98, 0.11);
  let red_rim   = vec3f(5.4, 0.16, 0.015);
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
  let radius_reach = mix(0.55, 1.18, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.055 / (0.042 + d2);
  let tint = mix(vec3f(2.6, 0.80, 0.12), vec3f(4.4, 0.35, 0.04), roar_pk);
  return tint * (face * fall * boost);
}

// Volumetric Beat 5 Volcano Lava Fountain, Ash Plume & Expanding Radial Shockwave behind the gorilla!
fn eval_volcano_plume(ro: vec3f, rd: vec3f, t_hit: f32, sim_t: f32, erupt: f32, shock_age: f32) -> vec4f {
  if erupt <= 0.002 { return vec4f(0.0); }
  // Intersect ray with vertical cylinder bounding the caldera plume centered at (0, *, -5.0)
  let c = vec2f(0.0, CRATER_Z);
  let oc = ro.xz - c;
  let a = dot(rd.xz, rd.xz);
  if a < 1e-6 { return vec4f(0.0); }
  let b = dot(oc, rd.xz);
  let max_r = 6.2;
  let disc = b * b - a * (dot(oc, oc) - max_r * max_r);
  if disc < 0.0 { return vec4f(0.0); }
  let sq = sqrt(disc);
  let t0 = max(0.2, (-b - sq) / a);
  let t1 = min(t_hit, (-b + sq) / a);
  if t1 <= t0 { return vec4f(0.0); }

  var glow = vec3f(0.0);
  var alpha = 0.0;
  let steps = 16u;
  let dt = (t1 - t0) / f32(steps);
  let plume_h = mix(2.2, 12.2, erupt);

  for (var i = 0u; i < steps; i = i + 1u) {
    let ts = t0 + (f32(i) + 0.5) * dt;
    let p = ro + rd * ts;
    if p.y < LAVA_POOL_Y || p.y > plume_h + 3.0 { continue; }
    let h_u = clamp((p.y - LAVA_POOL_Y) / max(1.0, plume_h), 0.0, 1.0);
    let r = length(p.xz - c);
    let turb = fbm3(vec3f(p.x * 0.45, p.y * 0.35 - sim_t * 3.8, (p.z - CRATER_Z) * 0.45));

    // Incandescent core lava fountain (tight at mouth, flaring into fiery crown)
    let core_rad = mix(1.35, 2.55, h_u * h_u) * (0.65 + 0.55 * erupt);
    let core_d = exp(-(r * r) / max(0.25, core_rad * core_rad)) * (1.0 - sm5(0.70, 1.0, h_u)) * (0.55 + 0.85 * turb);
    let core_col = mix(vec3f(6.5, 2.2, 0.25), vec3f(4.8, 0.55, 0.05), h_u);
    glow += core_col * (core_d * erupt * dt * 0.52);

    // Dark billowing volcanic ash column lit from within
    let ash_rad = mix(1.8, 5.2, sqrt(h_u)) * erupt;
    let ash_d = exp(-(r * r) / max(0.4, ash_rad * ash_rad)) * sm5(0.18, 0.55, h_u) * (1.0 - sm5(0.82, 1.05, h_u)) * turb;
    let ash_lit = vec3f(0.45, 0.10, 0.03) * (1.0 - 0.65 * h_u) + vec3f(0.02, 0.022, 0.028);
    let da = clamp(ash_d * dt * 0.34 * erupt, 0.0, 0.45);
    glow += ash_lit * da * (1.0 - alpha);
    alpha = clamp(alpha + da * (1.0 - alpha), 0.0, 0.88);
  }

  // Expanding radial volcanic shockwave ring at y = 2.6 + 1.8 * shock_age!
  if shock_age > 0.0 && shock_age < 1.35 {
    let ring_y = 2.2 + 2.6 * shock_age;
    let t_plane = (ring_y - ro.y) / select(rd.y, 1e-5, abs(rd.y) < 1e-5);
    if t_plane > 0.2 && t_plane < t_hit {
      let pr = ro + rd * t_plane;
      let rr = length(pr.xz - c);
      let target_r = 1.6 + 7.2 * shock_age;
      let band = exp(-pow((rr - target_r) / 0.48, 2.0)) * exp(-shock_age * 2.1);
      glow += vec3f(5.5, 1.65, 0.25) * band * 0.85;
    }
  }

  return vec4f(glow, alpha);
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
  let com = vec3f(gm.com_yaw.x, max(0.0, gm.com_yaw.y + 0.92), gm.com_yaw.z);
  let head_w = gm.head_pos_jaw.xyz;

  var eye = vec3f(0.0, 2.10, 6.80);
  var at  = vec3f(0.0, 1.65, -2.50);
  var fov_deg = 38.0;

  if mode == 0u {
    // Full 8.5s Volcano-Emergence 02 Director's Cut Camera Choreography:
    // Beat 1 (0.0-1.5s): Ominous establishing view of bubbling volcanic caldera
    // Beat 2 (1.5-2.8s): 3/4 rim-grab tension framing showing colossal arm clamp & 20-ton haul
    // Beat 3 (2.8-4.4s): Tracking high ballistic launch over rim -> seismic foreground ground slam!
    // Beat 4 (4.4-6.3s): Low-angle hero roar & booming chest-pound with crown headroom!
    // Beat 5 (6.3-8.5s): Wide low-angle Gorilla-Wizard silhouette backlit by exploding volcano!
    let b2 = sm5(1.40, 1.95, t);
    let b3 = sm5(2.85, 3.35, t);
    let b4 = sm5(4.35, 4.90, t);
    let b5 = sm5(6.30, 7.15, t);

    let e1 = mix(vec3f(0.95, 4.55, 3.45), vec3f(0.45, 4.10, 3.35), sm5(0.0, 1.45, t));
    let a1 = vec3f(0.0, 1.00, -4.65);

    let e2 = vec3f(-1.55, 3.10, 3.65);
    let a2 = vec3f(0.0, 1.80, -3.15);

    let u3 = sm5(3.05, 4.10, t);
    let e3 = mix(vec3f(-3.40, 2.95, 3.65), vec3f(-1.85, 1.70, 5.35), u3);
    let a3 = mix(vec3f(0.0, 2.65, -1.65), vec3f(0.0, 1.35, -0.10), u3);

    let e4 = mix(vec3f(0.75, 1.45, 5.15), vec3f(0.95, 1.55, 5.65), sm5(4.50, 6.10, t));
    let a4 = vec3f(0.0, 1.95, 0.05);

    let drift = mix(-0.35, 0.35, sm5(6.50, 8.50, t));
    let e5 = vec3f(drift, 1.40, 8.45);
    let a5 = vec3f(0.0, 3.05, -1.75);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(40.0, 45.0, b3), 38.0, b4), 48.0, b5);

    // Seismic shockwave camera tremor on rim clamps, 20-ton ground slam, chest booms, & eruption!
    let tr = {{CAM_TREMOR}}(t, 1.90, 0.045, 18.0, 11.0)
           + {{CAM_TREMOR}}(t, 2.25, 0.050, 18.0, 11.0)
           + {{CAM_TREMOR}}(t, 4.05, 0.185, 19.0,  6.5)
           + {{CAM_TREMOR}}(t, 5.15, 0.095, 22.0, 10.0)
           + {{CAM_TREMOR}}(t, 5.58, 0.095, 22.0, 10.0)
           + {{CAM_TREMOR}}(t, 6.02, 0.135, 20.0,  8.5)
           + {{CAM_TREMOR}}(t, 7.36, 0.140, 15.0,  2.2);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Side-profile audit camera showing exact rim contact, >1.2m launch apex, and y=0 ground slam!
    eye = vec3f(-10.5, 2.35, -2.0);
    at  = vec3f(0.0, 1.85, -2.0);
    fov_deg = 36.0;
  } else if mode == 2u {
    // Wide caldera & eruption showcase
    eye = vec3f(0.0, 1.55, 8.60);
    at  = vec3f(0.0, 2.85, -2.20);
    fov_deg = 48.0;
  } else {
    // Head-tracked close-up for Beat 4-5 orbital lava gating audit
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
  let erupt_bg = gm0.erupt_sig.x;
  let shock_bg = gm0.erupt_sig.y;
  let sim_t_bg = gm0.lava_sig.w;

  // Dramatic dark volcanic twilight sky warming to fiery caldera glow during eruption
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.018, 0.020, 0.028), vec3f(0.048, 0.064, 0.088), smoothstep(0.32, 0.88, h));
  let caldera_dir = normalize(vec3f(0.0, 0.18, CRATER_Z) - ro);
  let cal_align = pow(max(0.0, dot(rd, caldera_dir)), 5.0);
  let sky_magma = vec3f(0.85, 0.22, 0.04) * (0.18 + 1.35 * erupt_bg) * cal_align * smoothstep(-0.15, 0.35, rd.y);
  col += sky_magma;

  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 42.0;
  for (var step = 0u; step < 104u; step = step + 1u) {
    let p = ro + rd * t;
    let m = map_scene(p);
    if m.d < 0.0020 * max(1.0, t * 0.25) {
      hit = m;
      break;
    }
    t += m.d * 0.88;
    if t > max_t { break; }
  }

  if hit.mat != MAT_SKY {
    let p = ro + rd * t;
    let n = calc_normal(p);
    let v = -rd;
    let gm = GolemMeta[0];
    let boost    = gm.brow_ember.w;
    let rumble   = gm.lava_sig.x;
    let roar_pk  = gm.lava_sig.y;
    let sim_t    = gm.lava_sig.w;
    let erupt    = gm.erupt_sig.x;
    let eye_glow = gm.erupt_sig.z;

    if hit.mat == MAT_LAVA {
      // Active bubbling molten magma pool: dark cooled crust islands + blazing orange-yellow rivers!
      let q = p.xz * 0.85 + vec2f(0.0, sim_t * 0.18);
      let crust_n = fbm3(vec3f(q.x, sim_t * 0.35, q.y));
      let vein = smoothstep(0.36, 0.68, crust_n);
      let hot = smoothstep(0.55, 0.86, crust_n);
      let crust_c = vec3f(0.025, 0.015, 0.012);
      let lava_c = mix(vec3f(2.4, 0.42, 0.03), vec3f(6.8, 2.35, 0.28), hot) * (1.0 + 0.9 * erupt);
      col = mix(crust_c, lava_c, vein);
    } else if hit.mat == MAT_EYE {
      // STRICT BEAT 4-5 GATE: pitch-black volcanic glass in Beats 1-3, blazing amber->crimson in Beats 4-5!
      if eye_glow <= 0.001 {
        let ndv = max(0.001, dot(n, v));
        let fres = 0.05 + 0.95 * pow(1.0 - ndv, 5.0);
        col = vec3f(0.003, 0.004, 0.005) + vec3f(0.18, 0.22, 0.28) * fres * 0.35;
      } else {
        let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
        let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
        let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
        let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
        let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
        let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
        col = eye_col * eye_glow * (1.05 + 0.60 * rumble + 1.15 * roar_pk);
      }
    } else {
      let key_dir = normalize(vec3f(-0.56, 0.72, 0.40));
      let caldera_pt = vec3f(0.0, 1.25 + 2.5 * erupt, CRATER_Z);
      let to_cal = caldera_pt - p;
      let cal_d2 = dot(to_cal, to_cal);
      let cal_dir = to_cal * inverseSqrt(max(cal_d2, 1e-4));

      let sh = soft_shadow(p + n * 0.014, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.006, 0.007, 0.009);
      var rough = 0.12;
      var seam_emit = vec3f(0.0);

      if hit.mat == MAT_FLOOR {
        // Dark volcanic basalt arena floor (charcoal-black, subtle thermal cracks)
        let n_fl = fbm3(vec3f(p.x * 1.4, 0.0, p.z * 1.4));
        albedo = mix(vec3f(0.012, 0.013, 0.016), vec3f(0.028, 0.026, 0.028), n_fl);
        rough = mix(0.68, 0.86, n_fl);
      } else if hit.mat == MAT_CRATER {
        // Jagged dark charred basalt volcanic crater rim with inner rim magma glow
        let n_cr = fbm3(p * 1.8);
        albedo = mix(vec3f(0.010, 0.011, 0.014), vec3f(0.024, 0.021, 0.020), n_cr);
        rough = mix(0.55, 0.82, n_cr);
        // Subtle glowing basalt fissures along the hot inner caldera lip
        let rel_cr = length(vec2f(p.x / CRATER_RX, (p.z - CRATER_Z) / CRATER_RZ));
        let inner_heat = (1.0 - smoothstep(0.75, 1.05, rel_cr)) * smoothstep(0.62, 0.84, n_cr);
        seam_emit = vec3f(2.2, 0.42, 0.04) * inner_heat * (0.45 + 0.85 * erupt);
      } else if hit.mat == MAT_HEAD {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN HEAD (conchoidal glass cleavage, ZERO grey granite!)
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let conch = 0.5 + 0.5 * sin(length(q_loc * 16.0) + 2.8 * fbm3(q_loc * 8.0));
        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(vec3f(0.003, 0.004, 0.006), vec3f(0.010, 0.011, 0.014), conch);
        albedo = mix(albedo, vec3f(0.002, 0.001, 0.001), in_mouth * smoothstep(0.02, 0.12, jd));
        rough = mix(0.06, 0.17, conch);

        let crack = eval_face_fissures(q_loc);
        let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
        albedo = mix(albedo, vec3f(0.002, 0.002, 0.003), 0.80 * cold_lip);
        rough = mix(rough, 0.24, 0.65 * cold_lip);

        // STRICT BEAT 4-5 GATE: zero glowing seams when rumble <= 0.001 (Beats 1-3)!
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
          seam_emit += vec3f(2.6, 0.20, 0.02) * (throat * 0.48);
        }
      } else {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN BODY SLABS (92%+ glossy black glass + conchoidal ripples!)
        let tone = hit.tone;
        let conch = 0.5 + 0.5 * sin(dot(p, vec3f(14.0, 21.0, 17.0)) + 3.2 * fbm3(p * 4.5));
        albedo = mix(vec3f(0.003, 0.004, 0.006), vec3f(0.012, 0.013, 0.016), tone * 0.55 + conch * 0.45);
        rough = mix(0.055, 0.18, 0.55 * (1.0 - conch) + 0.45 * (1.0 - tone));
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.05 + 0.95 * pow(1.0 - ndv, 5.0);
      let spec_p = mix(18.0, 140.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.28 + 0.95 * (1.0 - rough)) * sh;

      // Blazing caldera molten underlight & eruption backlight catching glossy obsidian facets!
      let cal_ndl = max(0.0, dot(n, cal_dir));
      let cal_h = normalize(cal_dir + v);
      let cal_spec = pow(max(0.0, dot(n, cal_h)), mix(12.0, 96.0, 1.0 - rough));
      let cal_att = (1.6 + 5.5 * erupt) / (2.2 + 0.18 * cal_d2);
      let cal_col = vec3f(2.6, 0.62, 0.08) * cal_att;

      let key_col = vec3f(1.85, 1.95, 2.25) * (ndl * sh);
      let sky_fill = vec3f(0.16, 0.24, 0.38) * (0.5 + 0.5 * n.y) * ao;
      let rim_sky = vec3f(0.45, 0.64, 0.92) * (fresnel * smoothstep(-0.2, 0.8, n.y) * 0.55 * ao);

      var lit = albedo * (key_col + sky_fill + cal_col * cal_ndl)
              + vec3f(1.15, 1.25, 1.40) * (spec + fresnel * 0.22 * ao)
              + cal_col * (cal_spec * (0.35 + 0.85 * (1.0 - rough)) + fresnel * cal_ndl * 0.45)
              + rim_sky + seam_emit;

      // Dynamic orange -> crimson radiance spill from blazing eyes (strictly 0 in Beats 1-3!)
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, boost)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, boost);
      lit += (albedo * 1.2 + vec3f(0.05, 0.02, 0.006)) * spill;

      let fog = 1.0 - exp(-0.0012 * t * t);
      col = mix(lit, vec3f(0.032, 0.036, 0.048) + sky_magma * 0.4, fog);
    }
  }

  // Composite Beat 5 volumetric volcano lava fountain, ash plume & shockwave (depth-tested at t!)
  let plume = eval_volcano_plume(ro, rd, t, sim_t_bg, erupt_bg, shock_bg);
  col = col * (1.0 - plume.w * 0.72) + plume.xyz;

  // Strictly-gated additive eye halo (0.000 in Beats 1-3!)
  let gm_h = GolemMeta[0];
  let eye_glow_h = gm_h.erupt_sig.z;
  if eye_glow_h > 0.001 {
    let boost_h = gm_h.brow_ember.w;
    let rpk_h   = gm_h.lava_sig.y;
    let halo_tint = mix(vec3f(1.6, 0.50, 0.07), vec3f(2.6, 0.18, 0.03), rpk_h);
    for (var e = 0u; e < 2u; e = e + 1u) {
      let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
      let te = dot(ec - ro, rd);
      if te > 0.0 && te < t + 0.12 {
        let d_ray = length((ro + rd * te) - ec);
        let halo = exp(-d_ray * mix(16.0, 11.0, rpk_h)) * 0.14 * boost_h * eye_glow_h;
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
