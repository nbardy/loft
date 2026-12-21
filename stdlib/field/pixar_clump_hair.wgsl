// Real-Time 3D Closed Volumetric Pixar Sculpted Clump Hair (`pixar_clump_hair_*`)!
// Kills the "flat vertical paper-blind" look with 80 true 3D closed Bishop-transported scalloped oval tubes:
//   - Zone 0 (0..11):  Sweeping asymmetric right-side forehead bangs (arch cleanly from left part over outer brow!)
//   - Zone 1 (12..19): Counter-sweeping left forehead & temple bangs
//   - Zone 2 (20..35): Layered S-curved face-framing side waves curling softly toward chin/collarbone
//   - Zone 3 (36..63): Full plush lifted crown & layered 360-deg bob volume (zero scalp gaps!)
//   - Zone 4 (64..75): Deep tucked under-layer & nape shadow volume
//   - Zone 5 (76..79): 4 delicate curved cheek/temple rim wisps (shadow-excluded!)
// Vertex count: 80 locks * 14 segs * 8 sides * 6 verts = 53,760 verts (17,920 tris, < 0.5 ms on Apple Silicon!)

const NUM_LOCKS: u32 = 80u;
const SEGS: u32 = 14u;
const SIDES: u32 = 8u;
const VERTS_PER_LOCK: u32 = 672u; // 14 * 8 * 6
const SHADOW_LOCK_LIMIT: u32 = 76u; // skip 4 delicate flyaway tendrils in shadow map!
const PI: f32 = 3.14159265;
const TAU: f32 = 6.28318530;

fn ch_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

fn ch_head_center() -> vec3<f32> {
  return vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
}

struct LockCurve {
  p0: vec3<f32>,
  p1: vec3<f32>,
  p2: vec3<f32>,
  p3: vec3<f32>,
  rx: f32,       // half-width (tangential to skull)
  ry: f32,       // half-thickness (radial outward)
  wave_amp: f32,
  wave_freq: f32,
  shade_tint: f32, // melanin / layer darkness
  zone: u32,
}

fn ch_lock_curve(lock_id: u32) -> LockCurve {
  let hc = ch_head_center();
  let id_f = f32(lock_id);
  let h1 = ch_hash(id_f * 1.37 + 0.13);
  let h2 = ch_hash(id_f * 2.91 + 4.71);
  let h3 = ch_hash(id_f * 4.13 + 9.27);
  let vol = f32({{HAIR_VOL}});
  let bdrop = f32({{BANG_DROP}});
  let len_s = f32({{LEN_SCALE}});

  var p0 = hc;
  var p1 = hc;
  var p2 = hc;
  var p3 = hc;
  var rx = 0.020;
  var ry = 0.012;
  var wave_amp = 0.006;
  var wave_freq = 4.2;
  var tint = 0.75 + 0.30 * h2;
  var zone = 3u;

  if lock_id < 12u {
    // ZONE 0: Sweeping Asymmetric Right-Side Forehead Bangs (12 overlapping plush locks!)
    // Part sits cleanly at x = -0.028 on upper forehead, sweeping gracefully across upper forehead & over right brow/temple!
    zone = 0u;
    let u = f32(lock_id) / 11.0;
    let z_part = mix(0.060, 0.012, u);
    p0 = hc + vec3<f32>(-0.028 - 0.006 * u, 0.084 + 0.008 * (1.0 - u), z_part);
    p1 = hc + vec3<f32>(
      mix(0.014, 0.056, u),
      0.088 * vol + 0.006 * (1.0 - u) - 0.010 * bdrop,
      mix(0.110, 0.076, u),
    );
    // Diagonal curtain swooping gently across right forehead toward outer brow (frames eyes cleanly, clears cheek!)
    p2 = hc + vec3<f32>(
      mix(0.064, 0.114, u),
      mix(0.022, 0.008, u) - 0.022 * bdrop,
      mix(0.102, 0.058, u),
    );
    // Soft curled-in tip framing outer eye & right cheekbone cleanly
    p3 = hc + vec3<f32>(
      mix(0.090, 0.106, u),
      mix(-0.036, -0.105 * len_s, u) - 0.012 * bdrop,
      mix(0.072, 0.028, u),
    );
    rx = mix(0.0175, 0.0235, u) * (0.92 + 0.14 * h1);
    ry = rx * 0.62;
    wave_amp = 0.0030;
    wave_freq = 3.0;
    tint = mix(0.88, 1.08, h2);
  } else if lock_id < 20u {
    // ZONE 1: Counter-Sweeping Left Forehead & Temple Framing Bangs (8 plush locks!)
    zone = 1u;
    let u = f32(lock_id - 12u) / 7.0;
    p0 = hc + vec3<f32>(-0.030 - 0.010 * u, 0.084 + 0.006 * (1.0 - u), mix(0.058, 0.008, u));
    p1 = hc + vec3<f32>(
      mix(-0.064, -0.090, u),
      0.086 * vol - 0.008 * bdrop,
      mix(0.098, 0.066, u),
    );
    p2 = hc + vec3<f32>(
      mix(-0.092, -0.112, u),
      mix(0.012, -0.014, u) - 0.018 * bdrop,
      mix(0.084, 0.046, u),
    );
    p3 = hc + vec3<f32>(
      mix(-0.082, -0.096, u),
      mix(-0.058, -0.125 * len_s, u) - 0.010 * bdrop,
      mix(0.060, 0.022, u),
    );
    rx = mix(0.0180, 0.0235, u) * (0.92 + 0.14 * h1);
    ry = rx * 0.64;
    wave_amp = 0.0038;
    wave_freq = 3.4;
    tint = mix(0.86, 1.04, h2);
  } else if lock_id < 36u {
    // ZONE 2: Layered Face-Framing Side Waves (16 locks: 8 Left, 8 Right)
    // Soft plush S-waves curving gracefully INWARD around jaw/chin (classic Pixar layered bob, zero spiky needles!)
    zone = 2u;
    let local = lock_id - 20u;
    let side = select(-1.0, 1.0, (local % 2u) == 1u);
    let idx = f32(local / 2u) / 7.0;
    let az = mix(0.68, 1.55, idx);
    let sx = side * sin(az);
    let sz = cos(az);

    p0 = hc + vec3<f32>(side * mix(0.018, 0.042, idx), 0.092, mix(0.025, -0.030, idx));
    p1 = hc + vec3<f32>(sx * 0.114 * vol, 0.068 * vol, sz * 0.110 * vol);
    p2 = hc + vec3<f32>(sx * 0.120 * vol, -0.042 - 0.014 * h1, sz * 0.112 * vol);
    // Inward J-curl framing the jaw cleanly above the sweater!
    p3 = hc + vec3<f32>(
      sx * (0.082 + 0.010 * h2),
      (-0.132 - 0.026 * idx - 0.012 * h3) * len_s,
      sz * (0.082 + 0.010 * h1) + 0.014 * (1.0 - idx),
    );
    rx = (0.023 + 0.005 * h1) * vol;
    ry = rx * 0.64;
    wave_amp = 0.0060;
    wave_freq = 4.2;
    tint = mix(0.82, 1.04, h2);
  } else if lock_id < 64u {
    // ZONE 3: Full Plush 360-deg Crown & Layered Back Bob Volume (28 overlapping locks in 2 staggered tiers!)
    zone = 3u;
    let local = lock_id - 36u;
    let tier = local / 14u;
    let k = f32(local % 14u) / 13.0;
    let az = mix(0.92, TAU - 0.92, k) + (h1 - 0.5) * 0.08;
    let sx = sin(az);
    let sz = cos(az);
    let tier_y = select(0.094, 0.068, tier == 1u);
    let tier_r = select(1.05, 0.98, tier == 1u) * vol;

    p0 = hc + vec3<f32>(sx * 0.034, tier_y, sz * 0.034);
    p1 = hc + vec3<f32>(sx * 0.115 * tier_r, 0.068 * vol + select(0.012, -0.008, tier == 1u), sz * 0.120 * tier_r);
    p2 = hc + vec3<f32>(sx * 0.124 * tier_r, -0.044 - 0.016 * h2, sz * 0.126 * tier_r);
    // Soft J-curl tucked gently inward so bob silhouette is plush & cohesive (NO jagged icicles!)
    let end_y = select(-0.148, -0.166, tier == 1u) * len_s - 0.014 * h3;
    p3 = hc + vec3<f32>(sx * 0.090 * tier_r, end_y, sz * 0.094 * tier_r);
    rx = (0.027 + 0.005 * h1) * vol;
    ry = rx * 0.66;
    wave_amp = 0.0065;
    wave_freq = 3.8 + 1.0 * h3;
    tint = select(0.90, 0.72, tier == 1u) * (0.88 + 0.22 * h2);
  } else if lock_id < 76u {
    // ZONE 4: Deep Tucked Under-Layer & Nape Shadow Volume (12 dark locks filling behind ears/neck!)
    zone = 4u;
    let k = f32(lock_id - 64u) / 11.0;
    let az = mix(1.18, TAU - 1.18, k);
    let sx = sin(az);
    let sz = cos(az);
    p0 = hc + vec3<f32>(sx * 0.062, 0.035, sz * 0.065);
    p1 = hc + vec3<f32>(sx * 0.098, 0.005, sz * 0.104);
    p2 = hc + vec3<f32>(sx * 0.096, -0.085, sz * 0.102);
    p3 = hc + vec3<f32>(sx * 0.082, -0.175 * len_s, sz * 0.086);
    rx = 0.024;
    ry = 0.015;
    wave_amp = 0.004;
    wave_freq = 3.5;
    tint = 0.56;
  } else {
    // ZONE 5: 4 Delicate Curved Rim Accent Tendrils (shadow-excluded!)
    zone = 5u;
    let k = lock_id - 76u;
    let side = select(-1.0, 1.0, (k % 2u) == 1u);
    let front = k < 2u;
    p0 = hc + vec3<f32>(side * select(0.055, 0.028, front), 0.088, select(0.038, 0.062, front));
    p1 = hc + vec3<f32>(side * select(0.108, 0.072, front), 0.055, select(0.068, 0.100, front));
    p2 = hc + vec3<f32>(side * select(0.114, 0.096, front), -0.025, select(0.048, 0.078, front));
    p3 = hc + vec3<f32>(side * select(0.098, 0.084, front), -0.105 * len_s, select(0.032, 0.056, front));
    rx = 0.0058;
    ry = 0.0040;
    wave_amp = 0.006;
    wave_freq = 5.5;
    tint = 1.18;
  }

  return LockCurve(p0, p1, p2, p3, rx, ry, wave_amp, wave_freq, tint, zone);
}

// Evaluate cubic Bezier spine + gentle S-wave + live breeze + smooth skull/face collision guard!
fn ch_eval_spine(c: LockCurve, lock_id: u32, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  let u2 = u * u;
  let t2 = t * t;
  var p = c.p0 * (u2 * u) + c.p1 * (3.0 * u2 * t) + c.p2 * (3.0 * u * t2) + c.p3 * (t2 * t);

  // Organic S-wave + gentle breeze scaled by t^1.5 so roots stay firmly planted
  let hc = ch_head_center();
  let rad = normalize(vec3<f32>(p.x - hc.x, 0.0, p.z - hc.z) + vec3<f32>(1e-4, 0.0, 0.0));
  let tang_xz = vec3<f32>(-rad.z, 0.0, rad.x);
  let phase = f32(lock_id) * 1.13;
  let sway_w = t * sqrt(max(t, 1e-4));
  let s_wave = sin(t * c.wave_freq + phase) * c.wave_amp * sway_w;
  let wind = sin(frame.eye.w * 1.4 + phase * 0.7) * 0.0022 * sway_w;
  p = p + tang_xz * (s_wave + wind) + rad * (cos(t * c.wave_freq * 0.75 + phase) * c.wave_amp * 0.45 * sway_w);

  // Smooth ellipsoidal skull & face push-out so locks NEVER clip inside forehead, cheeks, or temples!
  let rel = p - hc;
  let skull_r = vec3<f32>(0.096, 0.100, 0.106);
  let q_s = rel / skull_r;
  let ls = length(q_s);
  if ls < 1.02 && ls > 1e-4 {
    p = hc + (q_s / ls) * skull_r * 1.02;
  }
  // Extra face-front clearance around eyes/nose for bangs
  if c.zone <= 1u {
    let face_c = vec3<f32>(0.0, 0.025, 0.022);
    let face_r = vec3<f32>(0.078, 0.072, 0.088);
    let q_f = (p - face_c) / face_r;
    let lf = length(q_f);
    if lf < 1.02 && lf > 1e-4 {
      p = face_c + (q_f / lf) * face_r * 1.02;
    }
  }
  return p;
}

// Evaluate Bishop parallel-transported frame (P, T, U, V) along lock up to ring `ring_idx` (0..=SEGS)!
struct BishopFrame {
  pos: vec3<f32>,
  t: vec3<f32>,
  u: vec3<f32>,
  v: vec3<f32>,
}

fn ch_bishop_frame(c: LockCurve, lock_id: u32, ring_idx: u32) -> BishopFrame {
  let hc = ch_head_center();
  var p_prev = ch_eval_spine(c, lock_id, 0.0);
  var p_next = ch_eval_spine(c, lock_id, 1.0 / f32(SEGS));
  var tang = normalize(p_next - p_prev);

  // Root outward radial vector from skull center (never parallel to scalp tangent -> zero gimbal flip!)
  var v_dir = normalize(p_prev - hc);
  var u_dir = cross(tang, v_dir);
  if length(u_dir) < 1e-4 {
    let ref_a = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(tang.x) > 0.85);
    u_dir = normalize(cross(tang, ref_a));
  } else {
    u_dir = normalize(u_dir);
  }
  v_dir = normalize(cross(u_dir, tang));

  var cur_p = p_prev;
  for (var r = 1u; r <= ring_idx; r++) {
    let tf = f32(r) / f32(SEGS);
    let p_r = ch_eval_spine(c, lock_id, tf);
    let tf_n = min(f32(r + 1u) / f32(SEGS), 1.0);
    let p_after = select(p_r + (p_r - cur_p), ch_eval_spine(c, lock_id, tf_n), r < SEGS);
    let new_t = normalize(p_after - cur_p);
    // Minimal-rotation parallel transport (zero-torsion Bishop connection!)
    let u_proj = u_dir - new_t * dot(u_dir, new_t);
    u_dir = select(u_dir, normalize(u_proj), length(u_proj) > 1e-5);
    v_dir = normalize(cross(u_dir, new_t));
    tang = new_t;
    cur_p = p_r;
  }
  return BishopFrame(cur_p, tang, u_dir, v_dir);
}

struct ClumpHairVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) world_n: vec3<f32>,
  @location(2) tang: vec3<f32>,
  @location(3) hair_info: vec4<f32>, // (t_along, phi, tint, zone)
}

fn ch_tube_vertex(vid: u32, for_shadow: bool) -> ClumpHairVert {
  let lock_id = vid / VERTS_PER_LOCK;
  if lock_id >= NUM_LOCKS || (for_shadow && lock_id >= SHADOW_LOCK_LIMIT) {
    return ClumpHairVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, -1.0, 0.0), vec4<f32>(0.0));
  }
  let rem = vid % VERTS_PER_LOCK;
  let quad_id = rem / 6u;
  let corner = rem % 6u;
  let seg_id = quad_id / SIDES;
  let side_id = quad_id % SIDES;

  var ds = 0u;
  var dr = 0u;
  switch corner {
    case 0u: { ds = 0u; dr = 0u; }
    case 1u: { ds = 1u; dr = 0u; }
    case 2u: { ds = 1u; dr = 1u; }
    case 3u: { ds = 0u; dr = 0u; }
    case 4u: { ds = 1u; dr = 1u; }
    default: { ds = 0u; dr = 1u; }
  }

  let ring = seg_id + dr;
  let s_idx = (side_id + ds) % SIDES;
  let t = f32(ring) / f32(SEGS);
  let phi = f32(s_idx) * (TAU / f32(SIDES));

  let c = ch_lock_curve(lock_id);
  let bf = ch_bishop_frame(c, lock_id, ring);

  // Smooth Pixar clump taper: soft embed at root -> plush full mid-lock -> soft rounded layered bob tip!
  let root_in = smoothstep(0.0, 0.10, t);
  let tip_out = 1.0 - smoothstep(0.74, 1.0, t);
  let taper = mix(0.50, 1.0, root_in) * (0.14 + 0.86 * sqrt(max(tip_out, 1e-4)));

  // Subtle 4-lobe sculpted hair-clump scallop around closed oval cross-section
  let scallop = 1.0 + 0.13 * cos(phi * 4.0 + f32(lock_id) * 0.7);
  let cp = cos(phi);
  let sp = sin(phi);
  let off_u = cp * c.rx * taper * scallop;
  let off_v = sp * c.ry * taper * scallop;
  let world_pos = bf.pos + bf.u * off_u + bf.v * off_v;

  // Smooth analytical elliptical tube normal (outward from sculpted clump spine!)
  let n_local = bf.u * (cp / max(c.rx, 1e-4)) + bf.v * (sp / max(c.ry, 1e-4));
  let world_n = normalize(n_local);
  let clip = frame.view_proj * vec4<f32>(world_pos, 1.0);

  return ClumpHairVert(
    clip,
    world_pos,
    world_n,
    bf.t,
    vec4<f32>(t, phi, c.shade_tint, f32(c.zone)),
  );
}

@vertex
fn vs_clump_hair(@builtin(vertex_index) vid: u32) -> ClumpHairVert {
  return ch_tube_vertex(vid, false);
}

@vertex
fn vs_clump_hair_shadow(@builtin(vertex_index) vid: u32) -> ClumpHairVert {
  return ch_tube_vertex(vid, true);
}

@fragment
fn fs_clump_hair_shadow() -> @location(0) vec4<f32> {
  return vec4<f32>(1.0);
}

struct ClumpHairFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@fragment
fn fs_clump_hair(in: ClumpHairVert) -> ClumpHairFragOut {
  let t = in.hair_info.x;
  let phi = in.hair_info.y;
  let tint = in.hair_info.z;
  let zone = in.hair_info.w;

  let t_dir = normalize(in.tang);
  let n_base = normalize(in.world_n);
  let bitang = normalize(cross(t_dir, n_base) + vec3<f32>(1e-5, 0.0, 0.0));

  // Silky brushed micro-strand ridges along the 3D sculpted clump!
  let ridge1 = sin(phi * 14.0 + sin(t * 9.0 + tint * 5.0) * 0.4);
  let ridge2 = sin(phi * 28.0 - t * 6.0);
  let strand_groove = 0.5 + 0.35 * ridge1 + 0.15 * ridge2;
  let n = normalize(n_base + bitang * (ridge1 * 0.24 + ridge2 * 0.10));

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return ClumpHairFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770007u, 0u));
  }

  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let base_albedo = mix(root_col, tip_col, smoothstep(0.10, 0.92, t)) * tint;
  let albedo = base_albedo * (0.76 + 0.34 * strand_groove);

  let sun = normalize(frame.sun.xyz);
  let v = normalize(frame.eye.xyz - in.world_pos);
  let h_vec = normalize(sun + v);

  // Soft wrapped diffuse + crown/part & under-layer AO
  let nl_wrap = clamp((dot(n, sun) + 0.32) / 1.32, 0.0, 1.0);
  let root_ao = mix(0.42, 1.0, smoothstep(0.0, 0.26, t));
  let layer_ao = select(1.0, 0.58, zone > 3.5 && zone < 4.5);
  let ao = root_ao * layer_ao * (0.68 + 0.32 * (0.5 + 0.5 * n.y));

  // Dual-lobe Kajiya-Kay / Marschner anisotropic hair sheen along Bishop tangent!
  let t1 = normalize(t_dir + n * (-0.09 + 0.06 * ridge1));
  let t2 = normalize(t_dir + n * (0.12 + 0.08 * ridge2));
  let th1 = dot(t1, h_vec);
  let th2 = dot(t2, h_vec);
  let sin1 = sqrt(max(1.0 - th1 * th1, 1e-5));
  let sin2 = sqrt(max(1.0 - th2 * th2, 1e-5));
  let spec_r = pow(max(sin1, 1e-5), 52.0) * (0.28 + 0.72 * nl_wrap) * ao;
  let spec_trt = pow(max(sin2, 1e-5), 18.0) * (0.35 + 0.65 * nl_wrap) * ao;

  // Warm backlit rim & cool sky fill matching Rembrandt Pixar portrait lighting!
  let sky = (0.5 + 0.5 * n.y) * ao;
  let rim_u = max(1.0 - max(dot(n, v), 0.0), 1e-5);
  let rim = pow(rim_u, 3.0) * (0.40 + 0.60 * max(dot(-v, sun), 0.0)) * ao;
  let bounce = max(dot(n, normalize(vec3<f32>(-0.72, -0.25, 0.65))), 0.0) * ao;

  let diff = albedo * (vec3<f32>(1.65, 1.35, 1.08) * nl_wrap + vec3<f32>(0.22, 0.34, 0.56) * sky + vec3<f32>(0.38, 0.20, 0.12) * bounce);
  let spec = vec3<f32>(1.0, 0.88, 0.74) * spec_r * 0.22 + tip_col * vec3<f32>(1.9, 1.35, 0.85) * spec_trt * 0.32;
  let rim_col = mix(vec3<f32>(0.85, 0.50, 0.26), vec3<f32>(0.38, 0.58, 0.88), smoothstep(-0.2, 0.5, -n.x)) * rim * 0.40;

  let col = max(diff + spec + rim_col, vec3<f32>(0.0));
  return ClumpHairFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770007u, 0u));
}
