// Wave 1.6 Director's Cut: Fast 1-bounce sculptural obsidian-clay raymarcher with:
// 1. Canonical 4-branch orbital fracture lava seams driven by dual-signal audio envelopes:
//    - rumble_signal -> widens orbital lava seam spatial reach outward across brow & cheeks
//    - roar_peak_signal -> surges HDR light magnitude & shifts molten orange -> incandescent crimson-red!
// 2. Full cinematic camera choreography (low 3/4 arm-vault dolly -> crane-down look-up push-in ->
//    tight crimson-red roar -> shockwave chest-beat micro-tremor -> heroic challenge pull-back & drift).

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
  lava_sig: vec4f, // x: rumble_signal, y: roar_peak_signal, z: impact_flash, w: sim_time
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;

const MAT_SKY:   u32 = 0u;
const MAT_FLOOR: u32 = 1u;
const MAT_DAIS:  u32 = 2u;
const MAT_STONE: u32 = 3u;
const MAT_HEAD:  u32 = 4u;
const MAT_EYE:   u32 = 5u;
const BIND_HEAD: vec3f = vec3f(-0.06, 2.08, 0.73);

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

struct MapHit { d: f32, mat: u32, tone: f32 }

fn map_scene(p: vec3f) -> MapHit {
  let gm = GolemMeta[0];
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  let d_dais_bound = length(p - vec3f(0.0, -0.2, 0.0)) - 2.95;
  if d_dais_bound < best_d {
    let dd = {{DAIS}}(p);
    if dd < best_d {
      best_d = dd;
      best_m = MAT_DAIS;
      best_t = 0.5;
    }
  }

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
  for (var i = 0u; i < 42u; i = i + 1u) {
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

// Canonical 4-branch orbital fracture network (from obsidian_part.wgsl) in head-local coordinates!
// Evaluates (signed_distance_m, arrival_m, half_width_m) across brow, nasal bridge, and cheek slips.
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
  // Additional nasal-bridge & crown-cleft connecting veins for fierce symmetry during roar
  let bridge_s = clamp(q_head.y - 0.05, 0.0, 0.26);
  let bridge_d = length(vec2f(q_head.x - 0.018 * sin(34.0 * bridge_s), q_head.z - 0.44));
  let bridge_c = CrackHit(bridge_d, 0.14 + bridge_s, 0.0068 * (1.0 - 0.4 * bridge_s / 0.26));
  if bridge_c.dist_m < best.dist_m { best = bridge_c; }
  return best;
}

// Dual-signal molten palette:
// roar_peak = 0 -> warm molten amber-orange
// roar_peak = 1 -> fierce incandescent volcanic crimson-red!
fn lava_palette(roar_peak: f32, core_hot: f32) -> vec3f {
  let warm_core = vec3f(3.2, 1.38, 0.18);
  let warm_rim  = vec3f(1.6, 0.40, 0.03);
  let red_core  = vec3f(7.8, 0.95, 0.11);
  let red_rim   = vec3f(5.2, 0.16, 0.015);
  let c = mix(warm_core, red_core, roar_peak);
  let r = mix(warm_rim,  red_rim,  roar_peak);
  return mix(r, c, clamp(core_hot, 0.0, 1.0));
}

fn ember_glow_dual(p: vec3f, n: vec3f, eye_c: vec3f, rumble: f32, roar_pk: f32, boost: f32) -> vec3f {
  let to_e = eye_c - p;
  let d2 = dot(to_e, to_e);
  let inv_d = inverseSqrt(max(d2, 1e-5));
  let face = max(0.0, dot(n, to_e * inv_d));
  let radius_reach = mix(0.55, 1.15, max(rumble, roar_pk));
  let fall = (1.0 - smoothstep(0.08, radius_reach, sqrt(d2))) * 0.052 / (0.042 + d2);
  let tint = mix(vec3f(2.5, 0.78, 0.11), vec3f(4.2, 0.34, 0.04), roar_pk);
  return tint * (face * fall * boost);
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
  let com = vec3f(gm.com_yaw.x, 0.0, gm.com_yaw.z);
  let head_w = gm.head_pos_jaw.xyz;

  var eye = vec3f(0.0, 1.55, 7.6);
  var at  = vec3f(0.0, 1.42, 0.0);
  var fov_deg = 35.0;

  let walk_fwd3 = vec3f(sin(0.56), 0.0, cos(0.56));
  let walk_rgt3 = vec3f(cos(0.56), 0.0, -sin(0.56));

  if mode == 0u {
    // Grounded v3 Full Cinematic Director's Cut Camera Choreography:
    // 0.0-2.4s: Dynamic low 3/4 tracking dolly (character-Right side -> striding LEFT-TO-RIGHT!)
    // 2.4-3.9s: Crane-down & slow push-in as he pivots & cranes head up while lava seams grow
    // 3.9-5.3s: Visceral low-angle hero roar with CLEAN FULL CROWN HEADROOM!
    // 5.3-6.6s: Dynamic 3/4 chest-beat framing + damped shockwave camera micro-tremor on each strike!
    // 6.6-8.0s: Heroic low-angle pull-back & slow drift framing the wide challenge stance!
    let b2 = sm5(2.36, 3.55, t);
    let b3 = sm5(3.75, 4.22, t);
    let b4 = sm5(5.22, 5.64, t);
    let b5 = sm5(6.55, 7.25, t);

    // Low 3/4 tracking dolly on character-Right (-walk_rgt3) side so stride travels left-to-right!
    let e1 = com - walk_rgt3 * 5.20 + walk_fwd3 * 2.55 + vec3f(0.0, 1.34, 0.0);
    let a1 = com + walk_fwd3 * 0.18 + vec3f(0.0, 1.28, 0.0);

    // Crane-down & slow push-in for pivot + look-up lava seam expansion
    let u2 = sm5(2.40, 3.85, t);
    let e2 = mix(vec3f(-0.45, 1.28, 5.60), vec3f(0.08, 1.40, 4.95), u2);
    let a2 = mix(vec3f(0.00, 1.54, 0.15), vec3f(0.00, 1.94, 0.30), u2);

    // Visceral low-hero roar with clean +20% skull crown headroom (zero top-edge clipping!)
    let u3 = sm5(3.92, 5.20, t);
    let e3 = mix(vec3f(0.04, 1.48, 4.88), vec3f(-0.14, 1.56, 4.68), u3);
    let a3 = vec3f(0.00, 2.04, 0.34);

    // Chest beats: dynamic 3/4 depth framing so wide overswing arcs & sternum recoil pop!
    let e4 = vec3f(0.88, 1.44, 6.55);
    let a4 = vec3f(0.00, 1.52, 0.12);

    // Challenge stance: heroic pull-back + slow lateral drift framing 4.8 m open span!
    let drift = mix(-0.38, 0.42, sm5(6.70, 8.00, t));
    let e5 = vec3f(drift, 1.42, 8.15);
    let a5 = vec3f(0.00, 1.50, 0.16);

    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);
    at  = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(mix(mix(34.0, 36.0, b3), 36.0, b4), 38.0, b5);

    // Damped shockwave camera micro-tremor on braking plant (2.40s) & chest-beat impacts (5.66, 6.02, 6.38s)!
    let tr = {{CAM_TREMOR}}(t, 2.40, 0.035, 18.0, 10.0)
           + {{CAM_TREMOR}}(t, 5.66, 0.095, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 6.02, 0.095, 22.0, 11.0)
           + {{CAM_TREMOR}}(t, 6.38, 0.115, 21.0, 10.0);
    eye += vec3f(tr.x, tr.y, 0.0);
    at  += vec3f(tr.x * 0.45, tr.y * 0.45, 0.0);
  } else if mode == 1u {
    // Grounded v3 Real Gorilla Stride Showcase (0.0-2.4 s):
    // 0.0-1.15 s: pure level side-profile (moving LEFT-TO-RIGHT matching real gorilla ref!)
    // 1.15-2.15 s: smooth sweep to low 3/4 perspective over the floor grid!
    let sweep = sm5(1.15, 2.15, t);
    let e_side = com - walk_rgt3 * 9.60 + vec3f(0.0, 1.30, 0.0);
    let a_side = com + vec3f(0.0, 1.28, 0.0);
    let e_34   = com - walk_rgt3 * 5.20 + walk_fwd3 * 3.70 + vec3f(0.0, 1.38, 0.0);
    let a_34   = com + walk_fwd3 * 0.15 + vec3f(0.0, 1.28, 0.0);
    eye = mix(e_side, e_34, sweep);
    at  = mix(a_side, a_34, sweep);
    fov_deg = mix(22.0, 31.0, sweep);
  } else if mode == 2u {
    // Pure Level Side-Profile Reference-Match Camera (character-Right side -> striding LEFT-TO-RIGHT!)
    eye = com - walk_rgt3 * 9.80 + vec3f(0.0, 1.30, 0.0);
    at  = com + vec3f(0.0, 1.28, 0.0);
    fov_deg = 22.0;
  } else {
    // Head-Tracked Face Close-Up for Zero-Leak Dual-Signal Lava Audit
    let yaw = gm.com_yaw.w;
    let face_fwd = vec3f(sin(yaw), 0.0, cos(yaw));
    let face_rgt = vec3f(cos(yaw), 0.0, -sin(yaw));
    eye = head_w + face_fwd * 2.45 + face_rgt * 0.24 + vec3f(0.0, -0.02, 0.0);
    at  = head_w + face_fwd * 0.10 + vec3f(0.0, -0.02, 0.0);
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
  let rumble_bg = gm0.lava_sig.x;
  let roar_pk_bg = gm0.lava_sig.y;

  // Moody twilight volcanic studio backdrop (subtly warms toward deep ember during roar peak)
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.022, 0.028, 0.038), vec3f(0.080, 0.104, 0.130), smoothstep(0.30, 0.85, h));
  let horizon_glow = exp(-10.0 * abs(rd.y + 0.02)) * 0.06;
  col += mix(vec3f(0.10, 0.12, 0.15), vec3f(0.24, 0.08, 0.04), roar_pk_bg * 0.55) * horizon_glow;

  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 38.0;
  for (var step = 0u; step < 96u; step = step + 1u) {
    let p = ro + rd * t;
    let m = map_scene(p);
    if m.d < 0.0018 * max(1.0, t * 0.25) {
      hit = m;
      break;
    }
    t += m.d * 0.92;
    if t > max_t { break; }
  }

  if hit.mat != MAT_SKY {
    let p = ro + rd * t;
    let n = calc_normal(p);
    let v = -rd;
    let gm = GolemMeta[0];
    let boost   = gm.brow_ember.w;
    let rumble  = gm.lava_sig.x;
    let roar_pk = gm.lava_sig.y;
    let sim_t   = gm.lava_sig.w;

    if hit.mat == MAT_EYE {
      let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
      let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
      let r = length(vec2f(ql.x / 0.060, ql.y / 0.048));
      let core_hot = 1.0 - smoothstep(0.10, 1.05, r);
      let swirl = 0.5 + 0.5 * sin(ql.x * 55.0 + sim_t * 6.5) * cos(ql.y * 65.0 - sim_t * 5.0);
      // Warm molten orange at rumble -> blazing incandescent crimson-red at roar_peak!
      let eye_col = lava_palette(roar_pk, core_hot * (0.72 + 0.28 * swirl));
      col = eye_col * (0.95 + 0.55 * rumble + 1.10 * roar_pk);
    } else {
      let key_dir = normalize(vec3f(-0.56, 0.74, 0.37));
      let rim_dir = normalize(vec3f( 0.52, 0.48, -0.71));
      let sh = soft_shadow(p + n * 0.012, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.15, 0.15, 0.15);
      var rough = 0.50;
      var seam_emit = vec3f(0.0);

      if hit.mat == MAT_FLOOR {
        let g1 = abs(fract(p.xz + 0.5) - 0.5);
        let major = 1.0 - smoothstep(0.012, 0.028, min(g1.x, g1.y));
        let g2 = abs(fract(p.xz * 2.0 + 0.5) - 0.5);
        let minor = 1.0 - smoothstep(0.008, 0.020, min(g2.x, g2.y));
        let fade = exp(-0.014 * dot(p.xz, p.xz));
        let base = vec3f(0.055, 0.062, 0.072);
        albedo = mix(base, vec3f(0.18, 0.20, 0.23), (0.30 * minor + 0.72 * major) * fade);
        rough = 0.84;
      } else if hit.mat == MAT_DAIS {
        let cut = 1.0 - smoothstep(0.002, 0.035, {{CUTS}}(p, p));
        albedo = mix(vec3f(0.095, 0.098, 0.105), vec3f(0.02, 0.02, 0.024), cut);
        rough = 0.74;
      } else if hit.mat == MAT_HEAD {
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        let in_mouth = smoothstep(0.15, 0.38, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(vec3f(0.145, 0.140, 0.138), vec3f(0.008, 0.004, 0.004), in_mouth * smoothstep(0.02, 0.12, jd) * (1.0 - ao * 0.45));
        rough = 0.34;

        // Dual-Signal Sound-Driven Orbital Lava Seams!
        // rumble_signal expands spatial scope outward from eye sockets (0 -> 0.48 m)!
        // roar_peak_signal surges HDR magnitude & shifts color amber-orange -> volcanic crimson-red!
        let crack = eval_face_fissures(q_loc);
        let cold_lip = 1.0 - smoothstep(0.75 * crack.half_w, 2.8 * crack.half_w, crack.dist_m);
        albedo = mix(albedo, vec3f(0.018, 0.015, 0.014), 0.72 * cold_lip);
        rough = mix(rough, 0.18, 0.65 * cold_lip);

        // STRICT ZERO-LEAK GATE: zero glowing seams when rumble <= 0.001 (walk & challenge)!
        if rumble > 0.001 {
          let scope_m = rumble * 0.49;
          let behind = scope_m - crack.arrival_m;
          let filled = smoothstep(0.0, 0.026, behind) * smoothstep(0.001, 0.06, rumble);
          let seam_core = 1.0 - smoothstep(0.15 * crack.half_w, 1.35 * crack.half_w, crack.dist_m);
          let seam_halo = 1.0 - smoothstep(0.9 * crack.half_w, 3.6 * crack.half_w, crack.dist_m);
          let pulse = 0.80 + 0.20 * sin(crack.arrival_m * 38.0 - sim_t * 14.0);
          let mag = (0.85 + 2.20 * roar_pk + 0.70 * gm.lava_sig.z) * pulse;
          let core_c = lava_palette(roar_pk, 0.85 * seam_core);
          let rim_c  = lava_palette(roar_pk, 0.18);
          seam_emit = filled * (core_c * seam_core * mag + rim_c * seam_halo * 0.22 * mag);
        }

        // Subtle molten throat glow deep inside the roaring mouth cavern at roar peak!
        if roar_pk > 0.001 {
          let throat = in_mouth * smoothstep(0.06, 0.20, jd) * roar_pk;
          seam_emit += vec3f(2.4, 0.18, 0.02) * (throat * 0.45);
        }
      } else {
        let tone = hit.tone;
        albedo = mix(vec3f(0.072, 0.078, 0.086), vec3f(0.205, 0.194, 0.185), tone);
        rough = mix(0.50, 0.28, tone);
      }

      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
      let spec_p = mix(14.0, 72.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.18 + 0.55 * (1.0 - rough)) * sh;

      let key_col = vec3f(2.10, 1.88, 1.58) * (ndl * sh);
      let sky_fill = vec3f(0.18, 0.26, 0.38) * (0.5 + 0.5 * n.y) * ao;
      let ground_bounce = vec3f(0.18, 0.13, 0.09) * max(0.0, -n.y) * ao * 0.80;
      let rim = vec3f(0.55, 0.72, 0.92) * (pow(1.0 - ndv, 2.8) * max(0.0, dot(n, rim_dir)) * 0.95 * ao);

      var lit = albedo * (key_col + sky_fill + ground_bounce)
              + vec3f(1.25, 1.15, 1.05) * (spec + fresnel * 0.16 * ao)
              + rim + seam_emit;

      // Dynamic orange -> crimson-red radiance spill from eyes & widening lava seams onto brow/cheeks/shoulders!
      let spill = ember_glow_dual(p, n, gm.eye_l.xyz, rumble, roar_pk, boost)
                + ember_glow_dual(p, n, gm.eye_r.xyz, rumble, roar_pk, boost);
      lit += (albedo * 0.90 + vec3f(0.06, 0.025, 0.008)) * spill;

      let fog = 1.0 - exp(-0.0014 * t * t);
      col = mix(lit, vec3f(0.042, 0.052, 0.066), fog);
    }
  }

  // Soft additive volcanic halo around the two eyes (shifts amber-orange -> crimson-red on roar_peak!)
  let gm_h = GolemMeta[0];
  let boost_h = gm_h.brow_ember.w;
  let rpk_h   = gm_h.lava_sig.y;
  let halo_tint = mix(vec3f(1.5, 0.48, 0.07), vec3f(2.4, 0.18, 0.03), rpk_h);
  for (var e = 0u; e < 2u; e = e + 1u) {
    let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
    let te = dot(ec - ro, rd);
    if te > 0.0 && te < t + 0.12 {
      let d_ray = length((ro + rd * te) - ec);
      let halo = exp(-d_ray * mix(16.0, 11.0, rpk_h)) * 0.13 * boost_h;
      col += halo_tint * halo;
    }
  }

  if {{AUDIT}}() > 0.5 {
    return vec4f(select(vec3f(0.0), vec3f(1.0, 0.0, 1.0), nonfinite(col)), 1.0);
  }

  // Swapchain target is sRGB, so output ACES filmic linear directly (zero double-gamma).
  let mapped = aces_film(col);
  let vig = pow(clamp(16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y), 1e-4, 1.0), 0.07);
  return vec4f(clamp(mapped * vig, vec3f(0.0), vec3f(1.0)), 1.0);
}
