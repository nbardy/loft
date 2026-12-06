// Volcano Emergence 03 (`emerge_03_predator_claw_leap`):
// True Jet-Black Volcanic Obsidian Raymarcher + Active Volcanic Caldera + Twin-Plume Wizard Eruption!
// 1. TRUE JET-BLACK OBSIDIAN GLASS (albedo 0.003-0.011, conchoidal fracture cleavage ripples,
//    razor-sharp GGX specular roughness 0.06-0.18, molten caldera rim-backlighting — ZERO grey granite!).
// 2. STRICT BEAT 4-5 EYE & ORBITAL FISSURE GATE:
//    MAT_EYE, orbital cracks, radiance spill, and additive halo are strictly 0.0 during Beats 1-3 (t < 3.85 s)!
// 3. 3D VOLCANIC CALDERA & TWIN-PLUME BLAST:
//    Jagged basalt crater rim (center (0, 0, -4.65), R=2.80 m, front grab shelf y=0.85 m),
//    violently bubbling magma pool (y=0.15 m + swelling lava domes), Beat 5 twin V-splayed
//    incandescent lava fountains, boiling mushroom ash plume, and expanding radial shockwave ring!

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
  lava_sig: vec4f,    // x: rumble_signal, y: roar_peak_signal, z: impact_flash, w: sim_time
  volcano_sig: vec4f, // x: eruption_env, y: shockwave_radius_m, z: magma_agitation, w: wizard_apex_env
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

const BIND_HEAD: vec3f = vec3f(-0.06, 2.08, 0.73);
const CRATER_CENTER: vec2f = vec2f(0.0, -4.65);
const CRATER_R: f32 = 2.80;
const RIM_Y: f32 = 0.85;
const LAVA_Y: f32 = 0.15;

@vertex fn vs_clay(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  return vec4f(p[i], 0.0, 1.0);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn hash31(p: vec3f) -> f32 {
  let q = fract(p * vec3f(0.1031, 0.1030, 0.0973));
  let d = dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z + d);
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
  for (var i = 0u; i < 4u; i = i + 1u) {
    v += a * vnoise3(q);
    q = q * 2.07 + vec3f(3.1, -1.7, 2.4);
    a *= 0.5;
  }
  return v;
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
  let chamfer = max(max(plane_d(q, GolemBlocks[id].planes[3]), GolemBlocks[id].planes[4].w * 0.0 + plane_d(q, GolemBlocks[id].planes[4])),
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

// Volcanic basalt crater rim heightfield (exact RIM_Y = 0.85 m across front grab shelf!)
fn crater_rim_height(xz: vec2f) -> f32 {
  let rel = xz - CRATER_CENTER;
  let r = length(rel);
  let ang = atan2(rel.x, rel.y); // 0 = front lip (+Z toward camera)
  let front_mask = 1.0 - smoothstep(0.36, 0.72, abs(ang));
  let jag = (0.55 * sin(ang * 5.0 + 0.6) + 0.30 * sin(ang * 11.0 - 1.2) + 0.15 * sin(ang * 19.0)) * (1.0 - front_mask);
  let back_rise = (0.35 + 0.55 * smoothstep(0.45, 2.2, abs(ang))) * (1.0 - front_mask);
  let crest_h = RIM_Y + back_rise + 0.24 * jag;
  // Smooth annular ridge centered at r = CRATER_R (2.80 m), tapering to 0 outside r = 3.55 m and inside r = 2.40 m
  let dr = r - CRATER_R;
  let wall_w = select(0.75, 0.38, dr < 0.0);
  let profile = exp(-(dr * dr) / (wall_w * wall_w * 0.42));
  return crest_h * profile;
}

// Violently bubbling molten magma surface inside crater (r < 2.65 m)
fn magma_height(xz: vec2f, sim_t: f32, agitation: f32) -> f32 {
  let rel = xz - CRATER_CENTER;
  let r = length(rel);
  let in_pool = 1.0 - smoothstep(2.25, 2.75, r);
  let d1 = max(0.0, sin(rel.x * 1.9 + sim_t * 3.1) * cos(rel.y * 1.7 - sim_t * 2.6));
  let d2 = max(0.0, sin((rel.x - 0.8) * 2.8 - sim_t * 4.4) * sin((rel.y + 0.6) * 2.5 + sim_t * 3.7));
  let bubble = (0.28 * d1 * d1 + 0.22 * d2 * d2) * agitation;
  return LAVA_Y + bubble * in_pool;
}

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  let sim_t = gm.lava_sig.w;
  let ag = gm.volcano_sig.z;

  // 1. Foreground basalt floor (y = 0) & Volcanic Crater Rim
  let rel = p.xz - CRATER_CENTER;
  let r_cr = length(rel);
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  if r_cr < 4.5 && r_cr > 2.25 {
    let ch = crater_rim_height(p.xz);
    let dc = (p.y - ch) * 0.62;
    if dc < best_d {
      best_d = dc;
      best_m = MAT_CRATER;
      best_t = clamp(ch / 1.6, 0.0, 1.0);
    }
  }

  // 2. Active Bubbling Lava Pool inside crater
  if r_cr < 2.75 {
    let lh = magma_height(p.xz, sim_t, ag);
    let dl = (p.y - lh) * 0.72;
    if dl < best_d {
      best_d = dl;
      best_m = MAT_LAVA;
      best_t = clamp((lh - LAVA_Y) * 2.4, 0.0, 1.0);
    }
  }

  // 3. 65 Posed Obsidian Rock Slabs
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

  // 4. Sculpted Obsidian Gorilla Head + Eyes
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
  let e = 0.0022;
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
    t += clamp(h, 0.015, 0.35);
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

// Conchoidal obsidian cleavage micro-normal perturbation (gives true glassy volcanic ripples!)
fn obsidian_conchoidal_normal(p: vec3f, n: vec3f) -> vec3f {
  let q = p * 5.2;
  let w1 = sin(length(q.xy * 1.4 + vec2f(0.4, -0.7)) * 7.5 + fbm3(q) * 4.5);
  let w2 = cos(length(q.yz * 1.3 + vec2f(-0.5, 0.3)) * 8.2 + fbm3(q + 4.1) * 4.2);
  let perturb = vec3f(w1, w2, w1 * w2) * 0.055;
  return normalize(n + perturb - n * dot(perturb, n));
}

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
  let warm_core = vec3f(3.4, 1.45, 0.20);
  let warm_rim  = vec3f(1.6, 0.40, 0.03);
  let red_core  = vec3f(8.2, 1.05, 0.12);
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
  let radius_reach = mix(0.55, 1.15, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.052 / (0.042 + d2);
  let tint = mix(vec3f(2.5, 0.78, 0.11), vec3f(4.2, 0.34, 0.04), roar_pk);
  return tint * (face * fall * boost);
}

// Volumetric Twin-Plume Volcanic Blast + Mushroom Ash Crown + Radial Shockwave Ring (Beat 5!)
fn eval_volcano_plume(ro: vec3f, rd: vec3f, max_dist: f32, sim_t: f32, erupt: f32, shock_r: f32, ag: f32) -> vec3f {
  var glow = vec3f(0.0);

  // Ambient crater magma glow rising over the caldera even in Beats 1-4
  let c3 = vec3f(CRATER_CENTER.x, 0.85, CRATER_CENTER.y);
  let tc = clamp(dot(c3 - ro, rd), 0.0, max_dist);
  let pc = ro + rd * tc;
  let dc = length(pc - c3);
  let caldera_haze = exp(-dc * 0.36) * (0.18 + 0.14 * ag) * smoothstep(-0.2, 2.2, pc.y);
  glow += vec3f(1.6, 0.36, 0.05) * caldera_haze;

  if erupt <= 0.002 {
    return glow;
  }

  // Raymarch volumetric twin V-splayed lava fountains + mushroom ash crown behind gorilla (z ~ -4.65)
  let t_center = dot(vec3f(0.0, 3.0, CRATER_CENTER.y) - ro, rd);
  if t_center > 0.2 {
    let t_start = max(0.2, t_center - 4.8);
    let t_end = min(max_dist, t_center + 4.8);
    if t_end > t_start {
      let steps = 16u;
      let dt_v = (t_end - t_start) / f32(steps);
      let plume_h = 8.8 * erupt;
      for (var i = 0u; i < steps; i = i + 1u) {
        let tv = t_start + (f32(i) + 0.5) * dt_v;
        let q = ro + rd * tv;
        if q.y < 0.1 || q.y > 10.5 { continue; }
        let h_u = clamp((q.y - 0.2) / max(1.0, plume_h), 0.0, 1.5);
        // Twin V-splayed volcanic jets (splaying out +/- 0.85 -> +/- 2.6 m as they rise!)
        let jet_x = 0.85 + 1.55 * h_u;
        let d_left  = length(vec2f(q.x + jet_x, q.z - CRATER_CENTER.y));
        let d_right = length(vec2f(q.x - jet_x, q.z - CRATER_CENTER.y));
        let jet_rad = 0.55 + 0.52 * h_u;
        let turb = fbm3(q * 0.55 + vec3f(0.0, -sim_t * 3.8, 0.0));
        let j_l = exp(-pow(d_left / jet_rad, 2.0)) * (1.0 - smoothstep(0.85, 1.15, h_u));
        let j_r = exp(-pow(d_right / jet_rad, 2.0)) * (1.0 - smoothstep(0.85, 1.15, h_u));
        let jet_dens = (j_l + j_r) * (0.65 + 0.70 * turb) * erupt;

        // Boiling mushroom cap crowning the twin jets
        let cap_c = vec3f(0.0, 0.78 * plume_h + 1.2, CRATER_CENTER.y);
        let cap_d = length((q - cap_c) * vec3f(0.32, 0.72, 0.36));
        let cap_dens = exp(-cap_d * cap_d * 1.6) * (0.5 + 0.8 * turb) * erupt;

        let hot_col = mix(vec3f(3.8, 0.45, 0.04), vec3f(9.5, 3.2, 0.45), clamp(1.1 - h_u + 0.35 * turb, 0.0, 1.0));
        let ash_col = mix(vec3f(0.35, 0.10, 0.05), vec3f(2.6, 0.55, 0.08), turb * (1.0 - smoothstep(0.4, 1.2, cap_d)));
        glow += (hot_col * jet_dens * 0.58 + ash_col * cap_dens * 0.38) * dt_v;
      }
    }
  }

  // Expanding radial volcanic shockwave ring sweeping out over the crater rim!
  if shock_r > 2.5 && abs(rd.y) > 0.001 {
    let t_ring = (1.65 - ro.y) / rd.y;
    if t_ring > 0.2 && t_ring < max_dist {
      let pr = ro + rd * t_ring;
      let dr_ring = abs(length(pr.xz - CRATER_CENTER) - shock_r);
      let ring_i = exp(-dr_ring * dr_ring * 4.5) * exp(-max(0.0, shock_r - 2.6) * 0.24) * erupt;
      glow += vec3f(4.8, 1.35, 0.22) * ring_i * 0.75;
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

  var eye = vec3f(0.0, 1.80, 7.6);
  var at  = vec3f(0.0, 1.45, -1.0);
  var fov_deg = 38.0;

  if mode == 0u {
    // 5-Beat Volcano Emergence Cinematic Camera Choreography:
    // Beat 1 (0.00-1.20s): Elevated ominous view into the bubbling volcanic crater
    // Beat 2 (1.20-2.25s): Swoops low onto the jagged basalt lip as obsidian arms slam & coil
    // Beat 3 (2.25-3.85s): Dynamic low 3/4 wide tracking the high-arc parabolic leap -> knuckle skid
    // Beat 4 (3.85-5.95s): Visceral low-angle push-in for glowing-eye roar & 4-hit chest pound
    // Beat 5 (5.95-8.50s): Heroic low-angle wide pull-back framing clawed wizard arms + twin-plume blast!
    let b2 = sm5(1.15, 1.65, t);
    let b3 = sm5(2.18, 2.75, t);
    let b4 = sm5(3.80, 4.35, t);
    let b5 = sm5(5.95, 6.85, t);

    let e1 = vec3f(-1.20, 3.25, 3.20);
    let a1 = vec3f( 0.00, 0.55, -4.10);

    let e2 = vec3f( 1.85, 1.85, 2.95);
    let a2 = vec3f( 0.00, 1.20, -2.20);

    let e3 = vec3f( 3.40, 1.65, 5.10);
    let a3 = vec3f( 0.00, 1.95, mix(-1.40, 0.55, sm5(2.25, 3.55, t)));

    let e4 = vec3f(-0.45, 1.48, 5.45);
    let a4 = vec3f( 0.00, 1.88, 0.74);

    let drift = mix(-0.35, 0.45, sm5(6.80, 8.50, t));
    let e5 = vec3f(drift, 1.38, 9.10);
    let a5 = vec3f(0.00, 2.55, -0.45);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(36.0, 40.0, b3), 36.0, b4), 45.0, b5);

    // Seismic camera tremor on rim slam (1.62s), 4-point ground slam (3.25s), chest strikes, & volcanic blast (6.82s)!
    let tr = {{CAM_TREMOR}}(t, 1.62, 0.045, 20.0, 12.0)
           + {{CAM_TREMOR}}(t, 3.25, 0.165, 19.0,  7.5)
           + {{CAM_TREMOR}}(t, 5.14, 0.075, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 5.38, 0.075, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 5.62, 0.085, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 5.86, 0.125, 20.0,  9.5)
           + {{CAM_TREMOR}}(t, 6.82, 0.180, 16.0,  5.5);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Pure Side-Profile Kinematic Audit Camera (shows crater rim, leap arc, ground slam, wizard arms)
    eye = vec3f(11.2, 2.25, -1.25);
    at  = vec3f( 0.0, 1.90, -1.25);
    fov_deg = 34.0;
  } else if mode == 2u {
    // Wide 3/4 Establishing Caldera + Gorilla Camera
    eye = vec3f(5.6, 2.40, 6.60);
    at  = vec3f(0.0, 1.85, -1.35);
    fov_deg = 40.0;
  } else {
    // Head-Tracked Face Close-Up for Strict Zero-Leak Eye/Fissure Audit
    eye = head_w + vec3f(0.24, -0.02, 2.45);
    at  = head_w + vec3f(0.00, -0.02, 0.10);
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
  let erupt_bg = gm0.volcano_sig.x;
  let shock_bg = gm0.volcano_sig.y;
  let ag_bg    = gm0.volcano_sig.z;
  let sim_t_bg = gm0.lava_sig.w;

  // Dramatic volcanic night-ash sky (illuminated warm amber-crimson by caldera & eruption!)
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.014, 0.016, 0.022), vec3f(0.045, 0.056, 0.075), smoothstep(0.32, 0.88, h));
  let horizon_glow = exp(-8.5 * abs(rd.y + 0.02)) * (0.10 + 0.32 * erupt_bg);
  col += mix(vec3f(0.28, 0.08, 0.025), vec3f(0.85, 0.22, 0.04), erupt_bg) * horizon_glow;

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
    t += m.d * 0.88;
    if t > max_t { break; }
  }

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

    // STRICT BEAT 4-5 EYE GATE: Cold jet-black obsidian glass eyes in Beats 1-3, blazing amber->crimson in Beats 4-5!
    let eye_gate = smoothstep(0.001, 0.06, max(rumble, roar_pk));

    if hit.mat == MAT_LAVA {
      let flow = fbm3(vec3f(p.xz * 1.15, sim_t * 0.45));
      let crust = smoothstep(0.36, 0.68, flow - 0.18 * hit.tone);
      let hot = lava_palette(clamp(0.25 + 0.65 * erupt, 0.0, 1.0), 0.35 + 0.65 * (1.0 - crust));
      let dark_slag = vec3f(0.025, 0.012, 0.010);
      col = mix(hot * (1.15 + 0.85 * erupt), dark_slag, crust * 0.78);
    } else if hit.mat == MAT_EYE && eye_gate > 0.001 {
      let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
      let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
      let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
      let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
      let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
      let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
      col = eye_col * eye_gate * (0.95 + 0.55 * rumble + 1.15 * roar_pk);
    } else {
      let key_dir = normalize(vec3f(-0.48, 0.72, 0.50));
      let lava_dir = normalize(vec3f(CRATER_CENTER.x, 1.8 + 3.0 * erupt, CRATER_CENTER.y) - p);
      let sh = soft_shadow(p + n * 0.012, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.006, 0.007, 0.009);
      var rough = 0.12;
      var seam_emit = vec3f(0.0);
      var is_obsidian = false;

      if hit.mat == MAT_FLOOR {
        let crack_n = fbm3(p * 1.45);
        albedo = mix(vec3f(0.018, 0.019, 0.022), vec3f(0.042, 0.040, 0.044), crack_n);
        rough = 0.78;
      } else if hit.mat == MAT_CRATER {
        let cr_n = fbm3(p * 1.9);
        albedo = mix(vec3f(0.014, 0.013, 0.015), vec3f(0.038, 0.032, 0.030), cr_n);
        rough = 0.68;
        // Subtle heat glow along inner crater lip cracks
        let inner_heat = smoothstep(3.05, 2.45, length(p.xz - CRATER_CENTER)) * smoothstep(0.65, 0.85, cr_n);
        seam_emit = vec3f(1.8, 0.34, 0.04) * inner_heat * (0.35 + 0.65 * erupt);
      } else if hit.mat == MAT_HEAD || hit.mat == MAT_EYE {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN HEAD (zero pale grey granite!)
        is_obsidian = true;
        n = obsidian_conchoidal_normal(p, n);
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        let obs_var = fbm3(q_loc * 6.0);
        albedo = mix(vec3f(0.003, 0.0035, 0.0045), vec3f(0.010, 0.011, 0.013), obs_var);
        rough = mix(0.06, 0.16, obs_var);

        if hit.mat == MAT_HEAD {
          let crack = eval_face_fissures(q_loc);
          let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
          albedo = mix(albedo, vec3f(0.002, 0.002, 0.0025), 0.80 * cold_lip);
          rough = mix(rough, 0.05, 0.65 * cold_lip);

          // STRICT ZERO-LEAK BEAT 4-5 FISSURE GATE
          if rumble > 0.001 {
            let scope_m = rumble * 0.49;
            let behind = scope_m - crack.arrival_m;
            let filled = smoothstep(0.0, 0.026, behind) * smoothstep(0.001, 0.06, rumble);
            let seam_core = 1.0 - smoothstep(0.15 * crack.half_w, 1.35 * crack.half_w, crack.dist_m);
            let seam_halo = 1.0 - smoothstep(0.9 * crack.half_w, 3.6 * crack.half_w, crack.dist_m);
            let pulse = 0.80 + 0.20 * sin(crack.arrival_m * 38.0 - sim_t * 14.0);
            let mag = (0.85 + 2.35 * roar_pk + 0.70 * gm.lava_sig.z) * pulse;
            let core_c = lava_palette(roar_pk, 0.85 * seam_core);
            let rim_c  = lava_palette(roar_pk, 0.18);
            seam_emit = filled * (core_c * seam_core * mag + rim_c * seam_halo * 0.22 * mag);
          }

          if roar_pk > 0.001 {
            let throat = in_mouth * smoothstep(0.06, 0.20, jd) * roar_pk;
            seam_emit += vec3f(2.6, 0.20, 0.02) * (throat * 0.48);
          }
        }
      } else {
        // TRUE JET-BLACK VOLCANIC OBSIDIAN BODY SLABS (albedo 0.003-0.010, glossy conchoidal glass!)
        is_obsidian = true;
        n = obsidian_conchoidal_normal(p, n);
        let obs_var = fbm3(p * 3.8);
        albedo = mix(vec3f(0.003, 0.0035, 0.0045), vec3f(0.011, 0.012, 0.014), 0.5 * hit.tone + 0.5 * obs_var);
        rough = mix(0.055, 0.17, 0.55 * (1.0 - hit.tone) + 0.45 * obs_var);
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.045 + 0.955 * pow(1.0 - ndv, 5.0);
      let spec_p = mix(18.0, 140.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.28 + 1.15 * (1.0 - rough)) * sh;

      // Volcanic caldera & eruption rim-backlighting on glossy jet-black obsidian!
      let h_lava = normalize(lava_dir + v);
      let ndl_lava = max(0.0, dot(n, lava_dir));
      let spec_lava = pow(max(0.0, dot(n, h_lava)), mix(16.0, 96.0, 1.0 - rough)) * (0.55 + 1.25 * (1.0 - rough));
      let lava_rad = mix(vec3f(1.35, 0.34, 0.05), vec3f(4.2, 0.95, 0.14), erupt);

      let key_col = vec3f(1.85, 1.72, 1.55) * (ndl * sh);
      let sky_fill = vec3f(0.14, 0.21, 0.34) * (0.5 + 0.5 * n.y) * ao;
      let lava_fill = lava_rad * (ndl_lava * 0.45 + pow(1.0 - ndv, 2.4) * (0.35 + 0.85 * erupt)) * ao;
      let spec_gain = select(0.90, 1.45, is_obsidian);

      var lit = albedo * (key_col + sky_fill + lava_fill * 0.55)
              + vec3f(1.15, 1.20, 1.30) * (spec * spec_gain + fresnel * 0.22 * ao)
              + lava_rad * (spec_lava * 0.42 + fresnel * (0.22 + 0.55 * erupt) * max(0.0, dot(n, lava_dir) * 0.5 + 0.5)) * ao
              + seam_emit;

      // Strictly gated Beat 4-5 eye & fissure radiance spill
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, boost)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, boost);
      lit += (albedo * 0.90 + vec3f(0.06, 0.025, 0.008)) * spill;

      let fog = 1.0 - exp(-0.0012 * t * t);
      col = mix(lit, vec3f(0.028, 0.022, 0.026) + vec3f(0.16, 0.04, 0.01) * erupt, fog);
    }
  }

  // Volumetric twin-plume volcanic blast & caldera glow composited cleanly in depth!
  let plume_t = select(max_t, t, hit.mat != MAT_SKY);
  col += eval_volcano_plume(ro, rd, plume_t, sim_t_bg, erupt_bg, shock_bg, ag_bg);

  // Soft additive volcanic eye halo — STRICTLY GATED TO BEATS 4-5 (boost_h == 0 in Beats 1-3!)
  let gm_h = GolemMeta[0];
  let boost_h = gm_h.brow_ember.w;
  if boost_h > 0.001 {
    let rpk_h = gm_h.lava_sig.y;
    let halo_tint = mix(vec3f(1.5, 0.48, 0.07), vec3f(2.4, 0.18, 0.03), rpk_h);
    for (var e = 0u; e < 2u; e = e + 1u) {
      let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
      let te = dot(ec - ro, rd);
      if te > 0.0 && te < plume_t + 0.12 {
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
