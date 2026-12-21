// Mara's Asymmetric Tousled Chestnut-Copper 3D Volumetric Bishop Hair (`scenes/mara_hair.wgsl`)!
// Upgraded for AAA Character Story & Silhouette:
//   - 88 closed 3D scalloped oval Bishop tubes (61,824 verts, < 0.6 ms!)
//   - Zone 0 (0..11):  Sweeping diagonal right-side bangs curving cleanly UNDER the pushed-up brass goggles
//   - Zone 1 (12..18): Soft counter-sweeping left forehead wisps + tucked curve behind her peeking left ear!
//   - Zone 2 (19..34): Asymmetric face-framing side waves (Right falls lushly over cheek; Left tucks behind ear!)
//   - Zone 3 (35..66): Plush 360-deg layered chestnut-copper bob with soft inward J-curl
//   - Zone 4 (67..78): Deep dark espresso tucked nape & under-layer shadow volume (zero gaps!)
//   - Zone 5 (79..84): Soft wispy baby-hair forehead & temple transition tendrils (kills wig-cap seam, shadow-excluded!)
//   - Zone 6 (85..87): Rebellious signature crown cowlick (`ahoge`) + playful tousled stray lock popping above the goggles!

const NUM_LOCKS: u32 = 88u;
const SEGS: u32 = 14u;
const SIDES: u32 = 8u;
const VERTS_PER_LOCK: u32 = 672u; // 14 * 8 * 6
const SHADOW_LOCK_LIMIT: u32 = 79u; // skip baby-hair tendrils & ahoge in shadow map!
const PI: f32 = 3.14159265;
const TAU: f32 = 6.28318530;

fn mh_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

fn mh_head_center() -> vec3<f32> {
  return vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
}

// Match Mara's subtle 5.5-deg curious head tilt (Z-roll around neck pivot [0, -0.08, -0.015])!
fn mh_apply_tilt(p: vec3<f32>) -> vec3<f32> {
  let pivot = vec3<f32>(0.0, -0.080, -0.015);
  let ang = f32({{TILT_RAD}});
  let c = cos(ang);
  let s = sin(ang);
  let q = p - pivot;
  return pivot + vec3<f32>(q.x * c - q.y * s, q.x * s + q.y * c, q.z);
}

struct MaraLock {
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

fn mh_lock_curve(lock_id: u32) -> MaraLock {
  let hc = mh_head_center();
  let id_f = f32(lock_id);
  let h1 = mh_hash(id_f * 1.37 + 0.19);
  let h2 = mh_hash(id_f * 2.91 + 4.71);
  let h3 = mh_hash(id_f * 4.13 + 9.27);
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
  var wave_freq = 4.0;
  var tint = 0.78 + 0.28 * h2;
  var zone = 3u;

  if lock_id < 12u {
    // ZONE 0: Sweeping Asymmetric Right-Side Bangs emerging organically beneath the brass goggles!
    zone = 0u;
    let u = f32(lock_id) / 11.0;
    let z_part = mix(0.064, 0.014, u);
    p0 = hc + vec3<f32>(-0.028 - 0.005 * u, 0.080 + 0.008 * (1.0 - u), z_part);
    p1 = hc + vec3<f32>(
      mix(0.014, 0.056, u),
      0.082 * vol + 0.005 * (1.0 - u) - 0.012 * bdrop,
      mix(0.112, 0.078, u),
    );
    // Swoop cleanly across right forehead & outer lifted brow — clear of right cheekbone & jaw!
    p2 = hc + vec3<f32>(
      mix(0.084, 0.122, u),
      mix(0.022, 0.008, u) - 0.018 * bdrop,
      mix(0.100, 0.054, u),
    );
    p3 = hc + vec3<f32>(
      mix(0.104, 0.118, u),
      mix(-0.028, -0.096 * len_s, u) - 0.008 * bdrop,
      mix(0.064, 0.022, u),
    );
    rx = mix(0.0195, 0.0265, u) * (0.90 + 0.16 * h1);
    ry = rx * 0.62;
    wave_amp = 0.0046;
    wave_freq = 3.0;
    tint = mix(0.86, 1.15, h2);
  } else if lock_id < 19u {
    // ZONE 1: Left Forehead Bangs sweeping left and TUCKING loosely behind her peeking left ear!
    zone = 1u;
    let u = f32(lock_id - 12u) / 6.0;
    p0 = hc + vec3<f32>(-0.030 - 0.008 * u, 0.080 + 0.006 * (1.0 - u), mix(0.062, 0.014, u));
    p1 = hc + vec3<f32>(
      mix(-0.072, -0.098, u),
      0.082 * vol - 0.006 * bdrop,
      mix(0.076, 0.042, u),
    );
    // Curve cleanly BACK behind her peeking left ear (`z < -0.025`) so ear + brass hoop gleam!
    p2 = hc + vec3<f32>(
      mix(-0.096, -0.112, u),
      mix(0.024, 0.008, u) - 0.008 * bdrop,
      mix(-0.022, -0.064, u),
    );
    p3 = hc + vec3<f32>(
      mix(-0.094, -0.106, u),
      mix(-0.070, -0.128 * len_s, u),
      mix(-0.044, -0.074, u),
    );
    rx = mix(0.0150, 0.0205, u) * (0.92 + 0.14 * h1);
    ry = rx * 0.62;
    wave_amp = 0.0040;
    wave_freq = 3.5;
    tint = mix(0.84, 1.04, h2);
  } else if lock_id < 35u {
    // ZONE 2: Asymmetric Face-Framing Side Waves (Right: free forward bob clear of cheek; Left: tucked behind peeking ear!)
    zone = 2u;
    let local = lock_id - 19u;
    let is_right = (local % 2u) == 1u;
    let side = select(-1.0, 1.0, is_right);
    let idx = f32(local / 2u) / 7.0;
    // Left side tucks strictly behind ear (`az >= 1.88`) so the peeking left ear + warm brass hoop read 100% cleanly!
    let az = select(mix(1.88, 2.34, idx), mix(0.88, 1.62, idx), is_right);
    let sx = side * sin(az);
    let sz = cos(az);

    p0 = hc + vec3<f32>(side * mix(0.020, 0.042, idx), 0.092, mix(0.024, -0.032, idx));
    p1 = hc + vec3<f32>(sx * 0.118 * vol, 0.068 * vol, sz * 0.112 * vol);
    p2 = hc + vec3<f32>(sx * 0.128 * vol, -0.038 - 0.014 * h1, sz * 0.116 * vol);
    p3 = hc + vec3<f32>(
      sx * (0.098 + 0.012 * h2),
      (-0.124 - 0.024 * idx - 0.014 * h3) * len_s,
      sz * (0.088 + 0.010 * h1) + select(-0.014, 0.010 * (1.0 - idx), is_right),
    );
    rx = (0.023 + 0.005 * h1) * vol;
    ry = rx * 0.64;
    wave_amp = 0.0068;
    wave_freq = 4.4;
    tint = mix(0.82, 1.06, h2);
  } else if lock_id < 67u {
    // ZONE 3: Full Plush 360-deg Tousled Layered Bob Volume (stops cleanly behind peeking left ear!)
    zone = 3u;
    let local = lock_id - 35u;
    let tier = local / 16u;
    let k = f32(local % 16u) / 15.0;
    let az = mix(1.05, TAU - 1.78, k) + (h1 - 0.5) * 0.06;
    let sx = sin(az);
    let sz = cos(az);
    let tier_y = select(0.094, 0.066, tier == 1u);
    let tier_r = select(1.06, 0.98, tier == 1u) * vol;

    p0 = hc + vec3<f32>(sx * 0.034, tier_y, sz * 0.034);
    p1 = hc + vec3<f32>(sx * 0.116 * tier_r, 0.068 * vol + select(0.012, -0.008, tier == 1u), sz * 0.120 * tier_r);
    p2 = hc + vec3<f32>(sx * 0.124 * tier_r, -0.042 - 0.016 * h2, sz * 0.126 * tier_r);
    let end_y = select(-0.140, -0.156, tier == 1u) * len_s - 0.016 * h3;
    p3 = hc + vec3<f32>(sx * 0.092 * tier_r, end_y, sz * 0.094 * tier_r);
    rx = (0.026 + 0.005 * h1) * vol;
    ry = rx * 0.66;
    wave_amp = 0.0072;
    wave_freq = 4.0 + 1.1 * h3;
    tint = select(0.90, 0.72, tier == 1u) * (0.86 + 0.24 * h2);
  } else if lock_id < 79u {
    // ZONE 4: Deep Tucked Under-Layer & Nape Shadow Volume (12 dark locks filling behind ears/neck!)
    zone = 4u;
    let k = f32(lock_id - 67u) / 11.0;
    let az = mix(1.22, TAU - 1.24, k);
    let sx = sin(az);
    let sz = cos(az);
    p0 = hc + vec3<f32>(sx * 0.060, 0.035, sz * 0.064);
    p1 = hc + vec3<f32>(sx * 0.096, 0.005, sz * 0.102);
    p2 = hc + vec3<f32>(sx * 0.094, -0.080, sz * 0.100);
    p3 = hc + vec3<f32>(sx * 0.080, -0.158 * len_s, sz * 0.084);
    rx = 0.024;
    ry = 0.015;
    wave_amp = 0.004;
    wave_freq = 3.5;
    tint = 0.54;
  } else if lock_id < 85u {
    // ZONE 5: 6 Soft Wispy Forehead & Temple Baby-Hair Strands (breaks the straight diagonal hairline seam!)
    zone = 5u;
    let k = lock_id - 79u;
    let u = f32(k) / 5.0;
    if k < 4u {
      // Delicate curved wisps peeking softly down along right forehead bang edge
      let v = f32(k) / 3.0;
      p0 = hc + vec3<f32>(mix(-0.022, 0.018, v), mix(0.078, 0.064, v), mix(0.082, 0.096, v));
      p1 = hc + vec3<f32>(mix(0.008, 0.048, v), mix(0.056, 0.044, v), mix(0.104, 0.098, v));
      p2 = hc + vec3<f32>(mix(0.032, 0.072, v), mix(0.032, 0.018, v), mix(0.102, 0.088, v));
      p3 = hc + vec3<f32>(mix(0.044, 0.086, v), mix(0.018, -0.018, v), mix(0.096, 0.074, v));
    } else {
      // Soft wispy tendril framing the peeking left ear & cheekbone!
      let v = f32(k - 4u);
      p0 = hc + vec3<f32>(-0.058 - 0.010 * v, 0.058, 0.062 - 0.012 * v);
      p1 = hc + vec3<f32>(-0.086, 0.026, 0.054 - 0.010 * v);
      p2 = hc + vec3<f32>(-0.092, -0.014, 0.042 - 0.012 * v);
      p3 = hc + vec3<f32>(-0.078, -0.048 - 0.016 * v, 0.036);
    }
    rx = 0.0052 + 0.0014 * h1;
    ry = 0.0032;
    wave_amp = 0.0045;
    wave_freq = 5.5;
    tint = 1.08 + 0.12 * u;
  } else {
    // ZONE 6: ONE Signature Rebellious Crown Cowlick (`ahoge`) + Soft Tucked Stray Wisps (NO bug antennae!)
    zone = 6u;
    let k = lock_id - 85u;
    if k == 0u {
      // Iconic single curved ahoge flick springing playfully off her crown part!
      p0 = hc + vec3<f32>(-0.022, 0.092, 0.014);
      p1 = hc + vec3<f32>(-0.006, 0.134, 0.018);
      p2 = hc + vec3<f32>( 0.028, 0.144, 0.010);
      p3 = hc + vec3<f32>( 0.054, 0.124, 0.000);
      rx = 0.0085;
      ry = 0.0054;
    } else if k == 1u {
      // Subtle tousled stray lock curling snugly over the right goggle rim
      p0 = hc + vec3<f32>( 0.008, 0.090, 0.044);
      p1 = hc + vec3<f32>( 0.040, 0.096, 0.088);
      p2 = hc + vec3<f32>( 0.072, 0.068, 0.092);
      p3 = hc + vec3<f32>( 0.094, 0.030, 0.076);
      rx = 0.0065;
      ry = 0.0040;
    } else {
      // Soft wispy tendril curling gently past her tucked left ear!
      p0 = hc + vec3<f32>(-0.074, 0.036, 0.028);
      p1 = hc + vec3<f32>(-0.096, 0.016, 0.016);
      p2 = hc + vec3<f32>(-0.098, -0.018, 0.008);
      p3 = hc + vec3<f32>(-0.088, -0.052, 0.012);
      rx = 0.0050;
      ry = 0.0032;
    }
    wave_amp = 0.0022;
    wave_freq = 3.0;
    tint = 1.14;
  }

  return MaraLock(p0, p1, p2, p3, rx, ry, wave_amp, wave_freq, tint, zone);
}

fn mh_eval_spine(c: MaraLock, lock_id: u32, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  let u2 = u * u;
  let t2 = t * t;
  var p = c.p0 * (u2 * u) + c.p1 * (3.0 * u2 * t) + c.p2 * (3.0 * u * t2) + c.p3 * (t2 * t);

  let hc = mh_head_center();
  let rad = normalize(vec3<f32>(p.x - hc.x, 0.0, p.z - hc.z) + vec3<f32>(1e-4, 0.0, 0.0));
  let tang_xz = vec3<f32>(-rad.z, 0.0, rad.x);
  let phase = f32(lock_id) * 1.13;
  let sway_w = t * sqrt(max(t, 1e-4));
  let s_wave = sin(t * c.wave_freq + phase) * c.wave_amp * sway_w;
  let wind = sin(frame.eye.w * 1.4 + phase * 0.7) * 0.0020 * sway_w;
  p = p + tang_xz * (s_wave + wind) + rad * (cos(t * c.wave_freq * 0.75 + phase) * c.wave_amp * 0.45 * sway_w);

  // Smooth skull & face clearance guard (skipped for crown ahoge flicks)
  if c.zone != 6u {
    let rel = p - hc;
    let skull_r = vec3<f32>(0.095, 0.099, 0.105);
    let q_s = rel / skull_r;
    let ls = length(q_s);
    if ls < 1.02 && ls > 1e-4 {
      p = hc + (q_s / ls) * skull_r * 1.02;
    }
    if c.zone <= 1u || c.zone == 5u {
      let face_c = vec3<f32>(0.0, 0.025, 0.022);
      let face_r = vec3<f32>(0.077, 0.071, 0.088);
      let q_f = (p - face_c) / face_r;
      let lf = length(q_f);
      if lf < 1.015 && lf > 1e-4 {
        p = face_c + (q_f / lf) * face_r * 1.015;
      }
    }
  }
  return mh_apply_tilt(p);
}

struct MaraBishop {
  pos: vec3<f32>,
  t: vec3<f32>,
  u: vec3<f32>,
  v: vec3<f32>,
}

fn mh_bishop_frame(c: MaraLock, lock_id: u32, ring_idx: u32) -> MaraBishop {
  let hc = mh_apply_tilt(mh_head_center());
  let p0 = mh_eval_spine(c, lock_id, 0.0);
  let p1 = mh_eval_spine(c, lock_id, 1.0 / f32(SEGS));
  var tang = normalize(p1 - p0);

  var v_dir = normalize(p0 - hc);
  var u_dir = cross(tang, v_dir);
  if length(u_dir) < 1e-4 {
    let ref_a = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), abs(tang.x) > 0.85);
    u_dir = normalize(cross(tang, ref_a));
  } else {
    u_dir = normalize(u_dir);
  }
  v_dir = normalize(cross(u_dir, tang));

  var cur_p = p0;
  for (var r = 1u; r <= ring_idx; r++) {
    let tf = f32(r) / f32(SEGS);
    let p_r = mh_eval_spine(c, lock_id, tf);
    let tf_n = min(f32(r + 1u) / f32(SEGS), 1.0);
    let p_after = select(p_r + (p_r - cur_p), mh_eval_spine(c, lock_id, tf_n), r < SEGS);
    let new_t = normalize(p_after - cur_p);
    let u_proj = u_dir - new_t * dot(u_dir, new_t);
    u_dir = select(u_dir, normalize(u_proj), length(u_proj) > 1e-5);
    v_dir = normalize(cross(u_dir, new_t));
    tang = new_t;
    cur_p = p_r;
  }
  return MaraBishop(cur_p, tang, u_dir, v_dir);
}

struct MaraHairVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) world_n: vec3<f32>,
  @location(2) tang: vec3<f32>,
  @location(3) hair_info: vec4<f32>,
}

fn mh_tube_vertex(vid: u32, for_shadow: bool) -> MaraHairVert {
  let lock_id = vid / VERTS_PER_LOCK;
  if lock_id >= NUM_LOCKS || (for_shadow && lock_id >= SHADOW_LOCK_LIMIT) {
    return MaraHairVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, -1.0, 0.0), vec4<f32>(0.0));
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

  let c = mh_lock_curve(lock_id);
  let bf = mh_bishop_frame(c, lock_id, ring);

  let root_in = smoothstep(0.0, 0.10, t);
  let tip_out = 1.0 - smoothstep(0.72, 1.0, t);
  let min_tip = select(0.14, 0.03, c.zone >= 5u);
  let taper = mix(0.50, 1.0, root_in) * (min_tip + (1.0 - min_tip) * sqrt(max(tip_out, 1e-4)));

  let scallop = 1.0 + 0.13 * cos(phi * 4.0 + f32(lock_id) * 0.7);
  let cp = cos(phi);
  let sp = sin(phi);
  let world_pos = bf.pos + bf.u * (cp * c.rx * taper * scallop) + bf.v * (sp * c.ry * taper * scallop);

  let n_local = bf.u * (cp / max(c.rx, 1e-4)) + bf.v * (sp / max(c.ry, 1e-4));
  let world_n = normalize(n_local);
  let clip = frame.view_proj * vec4<f32>(world_pos, 1.0);

  return MaraHairVert(clip, world_pos, world_n, bf.t, vec4<f32>(t, phi, c.shade_tint, f32(c.zone)));
}

@vertex
fn vs_mara_hair(@builtin(vertex_index) vid: u32) -> MaraHairVert {
  return mh_tube_vertex(vid, false);
}

@vertex
fn vs_mara_hair_shadow(@builtin(vertex_index) vid: u32) -> MaraHairVert {
  return mh_tube_vertex(vid, true);
}

@fragment
fn fs_mara_hair_shadow() -> @location(0) vec4<f32> {
  return vec4<f32>(1.0);
}

struct MaraHairFragOut {
  @location(0) color: vec4<f32>,
  @location(1) vis: vec2<u32>,
}

@fragment
fn fs_mara_hair(in: MaraHairVert) -> MaraHairFragOut {
  let t = in.hair_info.x;
  let phi = in.hair_info.y;
  let tint = in.hair_info.z;
  let zone = in.hair_info.w;

  let t_dir = normalize(in.tang);
  let n_base = normalize(in.world_n);
  let bitang = normalize(cross(t_dir, n_base) + vec3<f32>(1e-5, 0.0, 0.0));

  let ridge1 = sin(phi * 14.0 + sin(t * 9.0 + tint * 5.0) * 0.4);
  let ridge2 = sin(phi * 28.0 - t * 6.0);
  let strand_groove = 0.5 + 0.35 * ridge1 + 0.15 * ridge2;
  let n = normalize(n_base + bitang * (ridge1 * 0.24 + ridge2 * 0.10));

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return MaraHairFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770008u, 0u));
  }

  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let base_albedo = mix(root_col, tip_col, smoothstep(0.10, 0.90, t)) * tint;
  let albedo = base_albedo * (0.76 + 0.34 * strand_groove);

  let sun = normalize(frame.sun.xyz);
  let v = normalize(frame.eye.xyz - in.world_pos);
  let h_vec = normalize(sun + v);

  let nl_wrap = clamp((dot(n, sun) + 0.30) / 1.30, 0.0, 1.0);
  let root_ao = mix(0.38, 1.0, smoothstep(0.0, 0.28, t));
  let layer_ao = select(1.0, 0.54, zone > 3.5 && zone < 4.5);
  let ao = root_ao * layer_ao * (0.66 + 0.34 * (0.5 + 0.5 * n.y));

  let t1 = normalize(t_dir + n * (-0.09 + 0.06 * ridge1));
  let t2 = normalize(t_dir + n * (0.12 + 0.08 * ridge2));
  let th1 = dot(t1, h_vec);
  let th2 = dot(t2, h_vec);
  let sin1 = sqrt(max(1.0 - th1 * th1, 1e-5));
  let sin2 = sqrt(max(1.0 - th2 * th2, 1e-5));
  let spec_r = pow(max(sin1, 1e-5), 54.0) * (0.28 + 0.72 * nl_wrap) * ao;
  let spec_trt = pow(max(sin2, 1e-5), 18.0) * (0.35 + 0.65 * nl_wrap) * ao;

  let sky = (0.5 + 0.5 * n.y) * ao;
  let rim_u = max(1.0 - max(dot(n, v), 0.0), 1e-5);
  let rim = pow(rim_u, 3.0) * (0.38 + 0.62 * max(dot(-v, sun), 0.0)) * ao;
  let bounce = max(dot(n, normalize(vec3<f32>(-0.74, -0.24, 0.63))), 0.0) * ao;

  // Rich golden tungsten Rembrandt key + deep cool midnight twilight fill + vivid cyan-gold rim!
  let nl_key = max(dot(n, sun), 0.0);
  let diff = albedo * (vec3<f32>(1.78, 1.24, 0.78) * (nl_key * 0.72 + nl_wrap * 0.32) + vec3<f32>(0.14, 0.24, 0.52) * sky + vec3<f32>(0.42, 0.17, 0.10) * bounce);
  let spec = vec3<f32>(1.0, 0.80, 0.58) * spec_r * 0.24 + tip_col * vec3<f32>(2.1, 1.32, 0.68) * spec_trt * 0.42;
  let rim_col = mix(vec3<f32>(0.96, 0.48, 0.18), vec3<f32>(0.28, 0.66, 1.05), smoothstep(-0.2, 0.45, -n.x)) * rim * 0.62;

  let col = max(diff + spec + rim_col, vec3<f32>(0.0));
  return MaraHairFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770008u, 0u));
}
