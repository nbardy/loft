// Fast 1-bounce clay/obsidian lookdev raymarcher for the 66-rock animated Monolith Golem.
// Uses 8 hierarchical group bounding spheres + exact 11-plane posed basalt SDFs + expressive head SDF.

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
  audit1: vec4f,
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;

const MAT_SKY:   u32 = 0u;
const MAT_FLOOR: u32 = 1u;
const MAT_DAIS:  u32 = 2u;
const MAT_STONE: u32 = 3u;
const MAT_HEAD:  u32 = 4u;
const MAT_EYE:   u32 = 5u;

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
  // Ground plane at y = 0.0 (exact registration plane for knuckles & toes!)
  var best_d = p.y;
  var best_m = MAT_FLOOR;
  var best_t = 0.0;

  // Sculpted Dais rim outside/below y=0 for silhouette richness
  let d_dais_bound = length(p - vec3f(0.0, -0.2, 0.0)) - 2.95;
  if d_dais_bound < best_d {
    let dd = {{DAIS}}(p);
    if dd < best_d {
      best_d = dd;
      best_m = MAT_DAIS;
      best_t = 0.5;
    }
  }

  // 7 stone limb/torso groups via bounding spheres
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

  // Group 7: Expressive sculpted Head + Ember Eyes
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

fn ember_glow(p: vec3f, n: vec3f, eye_c: vec3f, boost: f32) -> vec3f {
  let to_e = eye_c - p;
  let d2 = dot(to_e, to_e);
  let inv_d = inverseSqrt(max(d2, 1e-5));
  let face = max(0.0, dot(n, to_e * inv_d));
  let fall = (1.0 - smoothstep(0.10, 0.65, sqrt(d2))) * 0.045 / (0.045 + d2);
  return vec3f(2.4, 0.72, 0.12) * (face * fall * boost);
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

  var eye = vec3f(0.0, 1.55, 7.6);
  var at  = vec3f(0.0, 1.42, 0.0);
  var fov_deg = 35.0;

  if mode == 0u {
    // Full 8.0s Hero Cinematic Camera:
    // Beats 1-2: low wide 3/4 approach -> Beat 3: low heroic roar push-in
    // -> Beat 4: subtle 3/4 depth angle for chest beats -> Beat 5: centered wide fight-me frame!
    let b2 = sm5(2.35, 3.55, t);
    let b3 = sm5(3.60, 4.30, t);
    let b4 = sm5(5.25, 5.70, t);
    let b5 = sm5(6.55, 7.15, t);

    let e1 = vec3f(2.25, 1.62, 6.45);
    let e2 = vec3f(0.25, 1.44, 6.95);
    let e3 = vec3f(0.00, 1.34, 6.55);
    let e4 = vec3f(0.95, 1.45, 6.90);
    let e5 = vec3f(0.00, 1.46, 8.20);
    eye = mix(mix(mix(mix(e1, e2, b2), e3, b3), e4, b4), e5, b5);

    let a1 = vec3f(com.x * 0.48, 1.32, com.z * 0.48 - 0.10);
    let a2 = vec3f(0.0, 1.42, 0.05);
    let a3 = vec3f(0.0, 1.54, 0.12);
    let a4 = vec3f(0.0, 1.46, 0.10);
    let a5 = vec3f(0.0, 1.48, 0.15);
    at = mix(mix(mix(mix(a1, a2, b2), a3, b3), a4, b4), a5, b5);
    fov_deg = mix(36.0, 38.0, b5);
  } else if mode == 1u {
    // Stationary 3/4 Gorilla Walk Study Camera (stationary grid makes zero-slip crystal clear!)
    eye = vec3f(3.35, 1.68, 5.65);
    at  = vec3f(-0.32, 1.24, -0.68);
    fov_deg = 36.0;
  } else if mode == 2u {
    // Level Side-Profile Contact Audit Camera (nearly orthographic)
    eye = vec3f(11.5, 1.20, -0.75);
    at  = vec3f(-0.4, 1.20, -0.75);
    fov_deg = 17.0;
  } else {
    // Chest-Up Acting Close-Up (roar jaw-drop, brow furrow, glowing eyes)
    eye = vec3f(0.45, 1.88, 4.35);
    at  = vec3f(0.0, 1.82, 0.25);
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

  // Quiet sculptural twilight studio backdrop
  let h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  var col = mix(vec3f(0.11, 0.13, 0.15), vec3f(0.24, 0.28, 0.32), smoothstep(0.32, 0.85, h));
  let horizon_glow = exp(-12.0 * abs(rd.y + 0.02)) * 0.08;
  col += vec3f(0.14, 0.15, 0.17) * horizon_glow;

  // Raymarch
  var t = 0.05;
  var hit = MapHit(1e5, MAT_SKY, 0.0);
  let max_t = 34.0;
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
    let boost = gm.brow_ember.w;

    if hit.mat == MAT_EYE {
      let eye_c = select(gm.eye_r.xyz, gm.eye_l.xyz, hit.tone < 0.5);
      let ql = {{Q_ROT}}(gm.head_q_inv, p - eye_c);
      col = {{EYE_EMIT}}(ql) * (1.25 * boost);
    } else {
      let key_dir = normalize(vec3f(-0.56, 0.74, 0.37));
      let rim_dir = normalize(vec3f( 0.52, 0.48, -0.71));
      let sh = soft_shadow(p + n * 0.012, key_dir, 0.03, 12.0, 10.0);
      let ao = calc_ao(p, n);

      var albedo = vec3f(0.22, 0.21, 0.20);
      var rough = 0.58;

      if hit.mat == MAT_FLOOR {
        // Architectural meter + half-meter scale grid on quiet charcoal floor
        let g1 = abs(fract(p.xz + 0.5) - 0.5);
        let major = 1.0 - smoothstep(0.012, 0.026, min(g1.x, g1.y));
        let g2 = abs(fract(p.xz * 2.0 + 0.5) - 0.5);
        let minor = 1.0 - smoothstep(0.008, 0.020, min(g2.x, g2.y));
        let fade = exp(-0.028 * dot(p.xz, p.xz));
        let base = vec3f(0.145, 0.155, 0.165);
        albedo = mix(base, vec3f(0.26, 0.28, 0.30), (0.28 * minor + 0.62 * major) * fade);
        rough = 0.85;
      } else if hit.mat == MAT_DAIS {
        let cut = 1.0 - smoothstep(0.002, 0.035, {{CUTS}}(p, p));
        albedo = mix(vec3f(0.19, 0.19, 0.20), vec3f(0.07, 0.07, 0.08), cut);
        rough = 0.76;
      } else if hit.mat == MAT_HEAD {
        // Sculptural charcoal-obsidian clay so jaw cavern, brow ridges, and cheekbones read crisply!
        let q_loc = {{Q_ROT}}(gm.head_q_inv, p - gm.head_pos_jaw.xyz);
        let jd = max(0.0, gm.head_pos_jaw.w);
        // Darken interior of roaring mouth cavern for unmistakable theatrical readability
        let in_mouth = smoothstep(0.18, 0.40, q_loc.z) * (1.0 - smoothstep(0.0, 0.26, abs(q_loc.y + 0.28 + 0.45 * jd))) * (1.0 - smoothstep(0.18, 0.32, abs(q_loc.x)));
        albedo = mix(vec3f(0.25, 0.24, 0.235), vec3f(0.035, 0.025, 0.022), in_mouth * smoothstep(0.02, 0.12, jd) * (1.0 - ao * 0.55));
        rough = 0.42;
      } else {
        // 65 Basalt slabs: subtle per-stone tonal variation preserving each monolith facet!
        let tone = hit.tone;
        albedo = mix(vec3f(0.16, 0.165, 0.175), vec3f(0.32, 0.305, 0.29), tone);
        rough = mix(0.55, 0.36, tone);
      }

      // Warm key + cool sky fill + crisp rim + 1-bounce warm ground return + Fresnel obsidian sheen
      let ndl = max(0.0, dot(n, key_dir));
      let ndv = max(0.001, dot(n, v));
      let hvec = normalize(key_dir + v);
      let ndh = max(0.0, dot(n, hvec));
      let fresnel = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
      let spec_p = mix(12.0, 64.0, 1.0 - rough);
      let spec = pow(ndh, spec_p) * (0.14 + 0.45 * (1.0 - rough)) * sh;

      let key_col = vec3f(1.48, 1.32, 1.12) * (ndl * sh);
      let sky_fill = vec3f(0.22, 0.29, 0.38) * (0.5 + 0.5 * n.y) * ao;
      let ground_bounce = vec3f(0.20, 0.15, 0.11) * max(0.0, -n.y) * ao * 0.75;
      let rim = vec3f(0.45, 0.56, 0.70) * (pow(1.0 - ndv, 3.0) * max(0.0, dot(n, rim_dir)) * 0.85 * ao);

      var lit = albedo * (key_col + sky_fill + ground_bounce) + vec3f(1.15, 1.05, 0.95) * (spec + fresnel * 0.14 * ao) + rim;
      // Warm magma spill from glowing eyes onto brow, bridge, and cheeks
      lit += (albedo * 0.85 + vec3f(0.06, 0.03, 0.01)) * (ember_glow(p, n, gm.eye_l.xyz, boost) + ember_glow(p, n, gm.eye_r.xyz, boost));

      // Subtle distance fog for depth separation
      let fog = 1.0 - exp(-0.0014 * t * t);
      col = mix(lit, vec3f(0.14, 0.16, 0.19), fog);
    }
  }

  // Soft additive halo around the two molten eyes
  let gm_h = GolemMeta[0];
  let boost_h = gm_h.brow_ember.w;
  for (var e = 0u; e < 2u; e = e + 1u) {
    let ec = select(gm_h.eye_r.xyz, gm_h.eye_l.xyz, e == 0u);
    let te = dot(ec - ro, rd);
    if te > 0.0 && te < t + 0.12 {
      let d_ray = length((ro + rd * te) - ec);
      let halo = exp(-d_ray * 16.0) * 0.16 * boost_h;
      col += vec3f(1.4, 0.45, 0.08) * halo;
    }
  }

  if {{AUDIT}}() > 0.5 {
    return vec4f(select(vec3f(0.0), vec3f(1.0, 0.0, 1.0), nonfinite(col)), 1.0);
  }

  let mapped = aces_film(col);
  let vig = pow(clamp(16.0 * uv.x * uv.y * (1.0 - uv.x) * (1.0 - uv.y), 1e-4, 1.0), 0.06);
  let srgb = pow(clamp(mapped * vig, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2));
  return vec4f(srgb, 1.0);
}
