// Mara Astra 6.2 — Custom 3D Closed Volumetric Bishop Hair Clumps (`scenes/mara_astra_hair.wgsl`)!
// Round 2 Upgrade:
//   - Upgraded mesh resolution: SEGS=18, SIDES=14 (`1,512` verts/lock, `86` locks -> `130,032` verts, silky-smooth oval tubes!)
//   - Layered sweeping diagonal bangs + 4 airy tousled fringe wisps emerging organically under pushed-up brass goggles
//   - Left temple locks curve smoothly above ear & tuck behind peeking left ear + brass hoop earring
//   - Staggered tousled bob hem (organic length & curl variation, zero uniform sawtooth fence)
//   - Multi-scale organic hair strand shading + outputs Vis64 ID `0x77770008u` ("hair" surface in POST /pick!)

const NUM_LOCKS: u32 = 86u;
const SEGS: u32 = 18u;
const SIDES: u32 = 14u;
const VERTS_PER_LOCK: u32 = 1512u; // 18 * 14 * 6
const SHADOW_LOCK_LIMIT: u32 = 76u; // Zones 0..4 cast real 2048px shadows onto forehead/face; wispy strands 76..85 skip shadow acne!
const PI: f32 = 3.14159265;
const TAU: f32 = 6.28318530;

fn ch_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

fn ch_head_center() -> vec3<f32> {
  return vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
}

fn ch_tilt_pos(p_loc: vec3<f32>, tilt_rad: f32) -> vec3<f32> {
  let pivot = vec3<f32>(0.0, -0.062, -0.014);
  let rel = p_loc - pivot;
  let c = cos(tilt_rad);
  let s = sin(tilt_rad);
  return vec3<f32>(c * rel.x - s * rel.y, s * rel.x + c * rel.y, rel.z) + pivot;
}

fn ch_tilt_dir(d_loc: vec3<f32>, tilt_rad: f32) -> vec3<f32> {
  let c = cos(tilt_rad);
  let s = sin(tilt_rad);
  return vec3<f32>(c * d_loc.x - s * d_loc.y, s * d_loc.x + c * d_loc.y, d_loc.z);
}

struct LockCurve {
  p0: vec3<f32>,
  p1: vec3<f32>,
  p2: vec3<f32>,
  p3: vec3<f32>,
  rx: f32,
  ry: f32,
  wave_amp: f32,
  wave_freq: f32,
  shade_tint: f32,
  zone: u32,
}

fn ch_lock_curve(lock_id: u32, cfg: vec4<f32>) -> LockCurve {
  let hc = ch_head_center();
  let id_f = f32(lock_id);
  let h1 = ch_hash(id_f * 1.37 + 0.13);
  let h2 = ch_hash(id_f * 2.91 + 4.71);
  let h3 = ch_hash(id_f * 4.13 + 9.27);
  let vol = cfg.y;
  let bdrop = cfg.z;
  let len_s = max(cfg.w, 0.50);

  var p0 = hc;
  var p1 = hc;
  var p2 = hc;
  var p3 = hc;
  var rx = 0.019;
  var ry = 0.011;
  var wave_amp = 0.0048;
  var wave_freq = 3.6;
  var tint = 0.80 + 0.28 * h2;
  var zone = 3u;

  if lock_id < 12u {
    // ZONE 0: Sweeping Diagonal Right-Side Bangs — cohesive tapered cheek framing flowing ABOVE Zone 2 (no cutoff shelf!)
    zone = 0u;
    let u = f32(lock_id) / 11.0;
    let z_part = mix(0.062, 0.008, u);
    p0 = hc + vec3<f32>(-0.028 - 0.004 * u, 0.082 + 0.004 * (1.0 - u), z_part);
    p1 = hc + vec3<f32>(
      mix(0.012, 0.072, u),
      mix(0.048, 0.050, u) * vol - 0.004 * bdrop,
      mix(0.104, 0.076, u),
    );
    // Keep z cleanly in front of Zone 2 cheek locks (`0.082 -> 0.048`) so tips taper smoothly instead of disappearing into Zone 2!
    p2 = hc + vec3<f32>(
      mix(0.078, 0.102, u),
      mix(-0.016, -0.038, u) - 0.005 * bdrop,
      mix(0.082, 0.048, u),
    );
    p3 = hc + vec3<f32>(
      mix(0.068, 0.086, u),
      mix(-0.092, -0.132 * len_s, u) - 0.004 * bdrop,
      mix(0.056, 0.024, u),
    );
    rx = mix(0.0110, 0.0165, u) * (0.94 + 0.12 * h1);
    ry = rx * 0.50;
    wave_amp = 0.0018;
    wave_freq = 2.6;
    tint = mix(0.86, 1.06, h2);
  } else if lock_id < 20u {
    // ZONE 1: Left Forehead & Temple Sweep — sleekly tucked behind goggle strap & well behind peeking left ear + hoop!
    zone = 1u;
    let u = f32(lock_id - 12u) / 7.0;
    p0 = hc + vec3<f32>(-0.026 - 0.010 * u, 0.081 + 0.004 * (1.0 - u), mix(0.056, 0.012, u));
    p1 = hc + vec3<f32>(
      mix(-0.052, -0.078, u),
      mix(0.052, 0.048, u) * vol - 0.003 * bdrop,
      mix(0.064, 0.014, u),
    );
    p2 = hc + vec3<f32>(
      mix(-0.078, -0.086, u),
      mix(0.004, -0.026, u),
      mix(-0.052, -0.072, u),
    );
    p3 = hc + vec3<f32>(
      mix(-0.062, -0.074, u),
      mix(-0.126, -0.146 * len_s, u),
      mix(-0.046, -0.060, u),
    );
    rx = mix(0.0135, 0.0170, u) * (0.94 + 0.12 * h1);
    ry = rx * 0.54;
    wave_amp = 0.0018;
    wave_freq = 3.0;
    tint = mix(0.84, 1.04, h2);
  } else if lock_id < 36u {
    // ZONE 2: Asymmetric Side Waves (Right side = cohesive curtain beneath tapering bangs; Left = behind peeking ear!)
    zone = 2u;
    let local = lock_id - 20u;
    let side = select(-1.0, 1.0, (local % 2u) == 1u);
    let idx = f32(local / 2u) / 7.0;
    let az_r = mix(0.86, 1.68, idx);
    let az_l = mix(2.22, 2.70, idx);
    let az = select(az_l, az_r, side > 0.0);
    let sx = side * sin(az);
    let sz = cos(az);

    p0 = hc + vec3<f32>(side * mix(0.026, 0.046, idx), 0.084, mix(0.006, -0.036, idx));
    let w_side = select(0.086, 0.098, side > 0.0);
    p1 = hc + vec3<f32>(sx * w_side * vol, 0.054 * vol, sz * 0.096 * vol);
    p2 = hc + vec3<f32>(sx * (w_side + 0.001) * vol, -0.044 - 0.010 * h1, sz * 0.098 * vol);
    let z_curl = select(-0.024, 0.008 * (1.0 - idx), side > 0.0);
    let stagger = (h3 - 0.5) * 0.020;
    p3 = hc + vec3<f32>(
      sx * (select(0.064, 0.074, side > 0.0) + 0.007 * h2),
      (-0.132 - 0.014 * idx + stagger) * len_s,
      sz * (0.074 + 0.007 * h1) + z_curl,
    );
    rx = (0.023 + 0.0030 * h1) * vol;
    ry = rx * 0.60;
    wave_amp = 0.0034;
    wave_freq = 3.4;
    tint = mix(0.84, 1.04, h2);
  } else if lock_id < 64u {
    // ZONE 3: Plush Tousled Crown & Layered Back Bob Volume (smooth top transition behind goggles!)
    zone = 3u;
    let local = lock_id - 36u;
    let tier = local / 14u;
    let k = f32(local % 14u) / 13.0;
    let az = mix(0.82, 4.56, k) + (h1 - 0.5) * 0.04;
    let sx = sin(az);
    let sz = cos(az);
    let tier_y = select(0.085, 0.062, tier == 1u);
    let tier_r = select(1.01, 0.89, tier == 1u) * vol;

    p0 = hc + vec3<f32>(sx * 0.028, tier_y, sz * 0.028 - 0.010);
    p1 = hc + vec3<f32>(sx * 0.103 * tier_r, 0.054 * vol + select(0.005, -0.006, tier == 1u), sz * 0.104 * tier_r - 0.006);
    p2 = hc + vec3<f32>(sx * 0.107 * tier_r, -0.044 - 0.012 * h2, sz * 0.109 * tier_r - 0.002);
    let stagger = (h3 - 0.5) * 0.020;
    let end_y = (select(-0.142, -0.154, tier == 1u) + stagger) * len_s;
    p3 = hc + vec3<f32>(sx * 0.084 * tier_r, end_y, sz * 0.088 * tier_r);
    rx = (0.028 + 0.0035 * h1) * vol;
    ry = rx * 0.64;
    wave_amp = 0.0036;
    wave_freq = 3.4 + 0.8 * h3;
    tint = select(0.92, 0.80, tier == 1u) * (0.90 + 0.16 * h2);
  } else if lock_id < 76u {
    // ZONE 4: Deep Tucked Under-Layer & Nape Shadow Volume (nested deeper so outer crown stays seamless!)
    zone = 4u;
    let k = f32(lock_id - 64u) / 11.0;
    let az = mix(0.95, 4.52, k);
    let sx = sin(az);
    let sz = cos(az);
    p0 = hc + vec3<f32>(sx * 0.048, 0.036, sz * 0.050);
    p1 = hc + vec3<f32>(sx * 0.088, 0.008, sz * 0.092);
    p2 = hc + vec3<f32>(sx * 0.088, -0.080, sz * 0.092);
    p3 = hc + vec3<f32>(sx * 0.076, -0.156 * len_s, sz * 0.080);
    rx = 0.026;
    ry = 0.016;
    wave_amp = 0.0028;
    wave_freq = 3.2;
    tint = 0.72;
  } else if lock_id < 85u {
    // ZONE 5: 9 Delicate Airy Tousled Fringe, Temple & Rim Wisps (shadow-excluded!)
    zone = 5u;
    let k = lock_id - 76u;
    if k == 0u {
      // Sweeping right cheek framing wisp emerging smoothly along outer bang
      p0 = hc + vec3<f32>(0.056, 0.032, 0.066);
      p1 = hc + vec3<f32>(0.088, 0.002, 0.068);
      p2 = hc + vec3<f32>(0.098, -0.042, 0.056);
      p3 = hc + vec3<f32>(0.088, -0.106, 0.040);
    } else if k == 1u {
      // Right cheek playful wispy curl
      p0 = hc + vec3<f32>(0.044, 0.060, 0.056);
      p1 = hc + vec3<f32>(0.092, 0.032, 0.070);
      p2 = hc + vec3<f32>(0.106, -0.038, 0.052);
      p3 = hc + vec3<f32>(0.088, -0.114 * len_s, 0.038);
    } else if k == 2u {
      // Soft left temple wisp sweeping cleanly behind the peeking ear & brass hoop!
      p0 = hc + vec3<f32>(-0.044, 0.066, 0.050);
      p1 = hc + vec3<f32>(-0.072, 0.042, 0.024);
      p2 = hc + vec3<f32>(-0.084, 0.004, -0.046);
      p3 = hc + vec3<f32>(-0.076, -0.072, -0.048);
    } else if k == 3u || k == 4u {
      let side = select(-1.0, 1.0, k == 3u);
      p0 = hc + vec3<f32>(side * 0.058, 0.070, -0.022);
      p1 = hc + vec3<f32>(side * 0.104, 0.028, -0.032);
      p2 = hc + vec3<f32>(side * 0.106, -0.052, -0.038);
      p3 = hc + vec3<f32>(side * 0.088, -0.128 * len_s, -0.022);
    } else if k == 5u {
      // Airy forehead wisp sweeping gently under right goggle rim & outside outer brow/lash
      p0 = hc + vec3<f32>(-0.018, 0.070, 0.068);
      p1 = hc + vec3<f32>(0.018, 0.050, 0.096);
      p2 = hc + vec3<f32>(0.064, 0.008, 0.076);
      p3 = hc + vec3<f32>(0.078, -0.062, 0.048);
    } else if k == 6u {
      // Fine left-temple framing curl covering hairline smoothly in Front view!
      p0 = hc + vec3<f32>(-0.036, 0.072, 0.066);
      p1 = hc + vec3<f32>(-0.066, 0.044, 0.076);
      p2 = hc + vec3<f32>(-0.082, 0.012, 0.036);
      p3 = hc + vec3<f32>(-0.082, -0.022, -0.014);
    } else if k == 7u {
      // Soft secondary right-side tousled end curl
      p0 = hc + vec3<f32>(0.076, 0.010, 0.034);
      p1 = hc + vec3<f32>(0.104, -0.045, 0.042);
      p2 = hc + vec3<f32>(0.096, -0.102, 0.038);
      p3 = hc + vec3<f32>(0.076, -0.146 * len_s, 0.036);
    } else {
      // Soft left nape tousled tip wisp
      p0 = hc + vec3<f32>(-0.068, 0.015, -0.046);
      p1 = hc + vec3<f32>(-0.098, -0.045, -0.042);
      p2 = hc + vec3<f32>(-0.092, -0.105, -0.028);
      p3 = hc + vec3<f32>(-0.074, -0.148 * len_s, -0.014);
    }
    rx = select(0.0052, 0.0040, k >= 5u);
    ry = rx * 0.68;
    wave_amp = 0.0042;
    wave_freq = 4.6;
    tint = 1.18;
  } else {
    // ZONE 6 (lock_id == 85u): Mara's Signature Rebellious Crown Cowlick (Ahoge)!
    zone = 6u;
    p0 = hc + vec3<f32>(-0.022, 0.088, 0.004);
    p1 = hc + vec3<f32>(-0.006, 0.132, 0.000);
    p2 = hc + vec3<f32>(0.026, 0.138, -0.006);
    p3 = hc + vec3<f32>(0.048, 0.116, -0.012);
    rx = 0.0072;
    ry = 0.0046;
    wave_amp = 0.0015;
    wave_freq = 3.0;
    tint = 1.24;
  }

  return LockCurve(p0, p1, p2, p3, rx, ry, wave_amp, wave_freq, tint, zone);
}

fn ch_eval_spine(c: LockCurve, lock_id: u32, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  let u2 = u * u;
  let t2 = t * t;
  var p = c.p0 * (u2 * u) + c.p1 * (3.0 * u2 * t) + c.p2 * (3.0 * u * t2) + c.p3 * (t2 * t);

  if c.zone != 6u {
    let hc = ch_head_center();
    let rad = normalize(vec3<f32>(p.x - hc.x, 0.0, p.z - hc.z) + vec3<f32>(1e-4, 0.0, 0.0));
    let tang_xz = vec3<f32>(-rad.z, 0.0, rad.x);
    let phase = f32(lock_id) * 1.13;
    let sway_w = t * sqrt(max(t, 1e-4));
    let s_wave = sin(t * c.wave_freq + phase) * c.wave_amp * sway_w;
    p = p + tang_xz * s_wave + rad * (cos(t * c.wave_freq * 0.75 + phase) * c.wave_amp * 0.45 * sway_w);

    let rel = p - hc;
    let skull_r = vec3<f32>(0.091, 0.095, 0.101);
    let q_s = rel / skull_r;
    let ls = length(q_s);
    if ls < 1.02 && ls > 1e-4 {
      p = hc + (q_s / ls) * skull_r * 1.02;
    }

    if c.zone <= 1u || (c.zone == 5u && (lock_id == 76u || lock_id == 81u || lock_id == 82u)) {
      let face_c = vec3<f32>(0.0, 0.022, 0.022);
      let face_r = vec3<f32>(0.086, 0.076, 0.098);
      let q_f = (p - face_c) / face_r;
      let lf = length(q_f);
      if lf < 1.03 && lf > 1e-4 {
        p = face_c + (q_f / lf) * face_r * 1.03;
      }
    }

    // Gently nestle forehead roots under pushed-up brass goggles
    if p.z > 0.044 && p.y > 0.072 && p.y < 0.120 && abs(p.x) < 0.068 {
      let g_center = vec3<f32>(0.0, 0.090, 0.076);
      let g_push = smoothstep(0.036, 0.0, length((p - g_center) / vec3<f32>(1.40, 1.0, 1.0)));
      p.y -= g_push * 0.006;
      p.z -= g_push * 0.008;
    }

    // Left-Ear & Brass-Hoop-Earring clearance keeps entire peeking ear & brass hoop crisp in Front & -90 Profile!
    if p.x < -0.046 && c.zone != 5u {
      let ear_c = vec3<f32>(-0.082, -0.006, -0.010);
      let ear_r = vec3<f32>(0.038, 0.036, 0.044);
      let qe = (p - ear_c) / ear_r;
      let le = length(qe);
      if le < 1.0 {
        p.z = min(p.z, -0.058) - (1.0 - le) * 0.020;
      }
    }
  }
  return p;
}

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
  @location(3) hair_info: vec4<f32>,
  @location(4) local_pos: vec3<f32>,
}

fn ch_tube_vertex(vid: u32, for_shadow: bool) -> ClumpHairVert {
  let cfg = {{HAIR_CFG}}();
  let lock_id = vid / VERTS_PER_LOCK;
  if cfg.w < 0.0 || lock_id >= NUM_LOCKS || (for_shadow && lock_id >= SHADOW_LOCK_LIMIT) {
    return ClumpHairVert(
      vec4<f32>(0.0, 0.0, 2.0, 1.0),
      vec3<f32>(0.0),
      vec3<f32>(0.0, 1.0, 0.0),
      vec3<f32>(0.0, -1.0, 0.0),
      vec4<f32>(0.0),
      vec3<f32>(0.0),
    );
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

  let c = ch_lock_curve(lock_id, cfg);
  let bf = ch_bishop_frame(c, lock_id, ring);

  let root_in = smoothstep(0.0, 0.12, t);
  let tip_out = 1.0 - smoothstep(0.76, 1.0, t);
  let tip_floor = select(0.24, 0.04, c.zone >= 5u);
  let taper = mix(0.78, 1.0, root_in) * (tip_floor + (1.0 - tip_floor) * sqrt(max(tip_out, 1e-4)));

  // Gentle 3-lobe organic clump scallop (smooth with SIDES=14!)
  let scallop = 1.0 + 0.09 * cos(phi * 3.0 + f32(lock_id) * 0.9);
  let cp = cos(phi);
  let sp = sin(phi);
  let off_u = cp * c.rx * taper * scallop;
  let off_v = sp * c.ry * taper * scallop;
  let loc_pos = bf.pos + bf.u * off_u + bf.v * off_v;

  let n_local = normalize(bf.u * (cp / max(c.rx, 1e-4)) + bf.v * (sp / max(c.ry, 1e-4)));
  let world_pos = ch_tilt_pos(loc_pos, cfg.x);
  let world_n = normalize(ch_tilt_dir(n_local, cfg.x));
  let world_t = normalize(ch_tilt_dir(bf.t, cfg.x));
  let clip = frame.view_proj * vec4<f32>(world_pos, 1.0);

  return ClumpHairVert(
    clip,
    world_pos,
    world_n,
    world_t,
    vec4<f32>(t, phi, c.shade_tint, f32(c.zone)),
    loc_pos,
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

  // Multi-scale silky hair strand micro-flow (subtle organic grooves instead of harsh wood stripes!)
  let phase_s = tint * 11.0;
  let ridge1 = sin(phi * 16.0 + sin(t * 7.0 + phase_s) * 0.45 + phase_s);
  let ridge2 = sin(phi * 34.0 - t * 5.0 + phase_s * 1.7);
  let strand_groove = 0.5 + 0.28 * ridge1 + 0.14 * ridge2;
  let n = normalize(n_base + bitang * (ridge1 * 0.16 + ridge2 * 0.08));

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return ClumpHairFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770008u, 0u));
  }

  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let height_grad = smoothstep(0.06, 0.72, t);
  let base_albedo = mix(root_col, tip_col, height_grad) * tint;
  let albedo = base_albedo * (0.76 + 0.28 * strand_groove) * (0.72 + 0.28 * smoothstep(-0.08, 0.08, in.local_pos.y));

  let sun = normalize(frame.sun.xyz);
  let v = normalize(frame.eye.xyz - in.world_pos);
  let h_vec = normalize(sun + v);

  let lp = in.local_pos;
  let gog_x_mask = 1.0 - smoothstep(0.052, 0.068, abs(lp.x));
  let gog_band = smoothstep(0.062, 0.078, lp.y) * (1.0 - smoothstep(0.098, 0.114, lp.y)) * smoothstep(0.036, 0.078, lp.z) * gog_x_mask;
  let strap_band = (1.0 - smoothstep(0.010, 0.022, abs(lp.y - (0.068 - 0.16 * max(0.03 - lp.z, 0.0))))) * smoothstep(0.050, 0.078, abs(lp.x));
  let gog_ao = 1.0 - clamp(gog_band * 0.48 + strap_band * 0.28, 0.0, 0.50);

  let nl_wrap = clamp((dot(n, sun) + 0.28) / 1.28, 0.0, 1.0);
  let root_ao = mix(0.62, 1.0, smoothstep(0.0, 0.22, t));
  let layer_ao = select(1.0, 0.60, zone > 3.5 && zone < 4.5);
  let ao = root_ao * layer_ao * gog_ao * (0.68 + 0.32 * (0.5 + 0.5 * n.y));

  let t1 = normalize(t_dir + n * (-0.08 + 0.05 * ridge1));
  let t2 = normalize(t_dir + n * (0.11 + 0.07 * ridge2));
  let th1 = dot(t1, h_vec);
  let th2 = dot(t2, h_vec);
  let sin1 = sqrt(max(1.0 - th1 * th1, 1e-5));
  let sin2 = sqrt(max(1.0 - th2 * th2, 1e-5));
  let spec_r = pow(max(sin1, 1e-5), 58.0) * (0.28 + 0.72 * nl_wrap) * ao;
  let spec_trt = pow(max(sin2, 1e-5), 18.0) * (0.35 + 0.65 * nl_wrap) * ao;

  let sky = (0.5 + 0.5 * n.y) * ao;
  let rim_u = max(1.0 - max(dot(n, v), 0.0), 1e-5);
  let rim = pow(rim_u, 2.9) * (0.42 + 0.58 * max(dot(-v, sun), 0.0)) * ao;
  let bounce = max(dot(n, normalize(vec3<f32>(-0.76, -0.30, 0.52))), 0.0) * ao;

  let diff = albedo * (vec3<f32>(1.68, 1.26, 0.90) * nl_wrap + vec3<f32>(0.14, 0.24, 0.46) * sky + vec3<f32>(0.26, 0.13, 0.08) * bounce);
  let spec = vec3<f32>(1.0, 0.86, 0.68) * spec_r * 0.26 + tip_col * vec3<f32>(2.4, 1.45, 0.80) * spec_trt * 0.36;
  let rim_col = mix(vec3<f32>(0.95, 0.54, 0.20), vec3<f32>(0.34, 0.54, 0.86), smoothstep(-0.2, 0.5, -n.x)) * rim * 0.48;

  let col = max(diff + spec + rim_col, vec3<f32>(0.0));
  return ClumpHairFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770008u, 0u));
}
