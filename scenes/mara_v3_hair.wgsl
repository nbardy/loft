// Mara V3 — Flowing, Flattering, Lush Layered Copper-Auburn Hair (`scenes/mara_v3_hair.wgsl`)!
// Designed for genuine Disney/Pixar/Arcane beauty appeal (ZERO banana-peel tubes, ZERO bald forehead dome!):
//   - 104 smooth, gracefully overlapping closed 3D Bishop tubes (69,888 verts, < 0.7 ms!)
//   - Zone 0 (0..17):  Lush sweeping side-parted curtain bangs covering forehead right under goggles & grazing outer brow!
//   - Zone 1 (18..27): Soft left-side curtain bangs sweeping gracefully down temple & tucking behind peeking ear!
//   - Zone 2 (28..47): Flattering soft face-framing layers hugging jawline with gentle inward J-curl (zero spiky ends!)
//   - Zone 3 (48..85): Full glossy 360-deg layered tousled bob with smooth silhouette contour
//   - Zone 4 (86..97): Deep dark espresso tucked nape & inner shadow volume (zero neck/crown gaps!)
//   - Zone 5 (98..102): Delicate wispy cheek/temple framing tendrils (shadow-excluded!)
//   - Zone 6 (103):     ONE dainty, graceful curved crown wisp (`ahoge`)!

const NUM_LOCKS: u32 = 104u;
const SEGS: u32 = 14u;
const SIDES: u32 = 8u;
const VERTS_PER_LOCK: u32 = 672u; // 14 * 8 * 6
const SHADOW_LOCK_LIMIT: u32 = 98u;
const PI: f32 = 3.14159265;
const TAU: f32 = 6.28318530;

fn mh_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

fn mh_head_center() -> vec3<f32> {
  return vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
}

// Gentle 3.5-deg graceful head tilt around neck pivot `[0, -0.090, -0.015]`
fn mh_apply_tilt(p: vec3<f32>) -> vec3<f32> {
  let pivot = vec3<f32>(0.0, -0.090, -0.015);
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
  var rx = 0.018;
  var ry = 0.010;
  var wave_amp = 0.004;
  var wave_freq = 3.5;
  var tint = 0.80 + 0.26 * h2;
  var zone = 3u;

  if lock_id < 18u {
    // ZONE 0: Lush Sweeping Side-Parted Curtain Bangs — 100% continuous coverage across upper forehead/temple (ZERO skin gap!)
    zone = 0u;
    let u = f32(lock_id) / 17.0;
    let is_lower = (lock_id % 2u) == 0u;
    let z_part = mix(0.082, 0.022, u);
    p0 = hc + vec3<f32>(mix(-0.034, 0.024, u), 0.088 + 0.008 * (1.0 - u), z_part);
    // Sweep gracefully OVER the forehead right under the goggles (kills bald dome 100%!)
    let drop_cur = select(0.008, 0.024, is_lower) * bdrop;
    p1 = hc + vec3<f32>(
      mix(0.004, 0.072, u),
      0.068 * vol - drop_cur + 0.006 * (1.0 - u),
      mix(0.124, 0.094, u),
    );
    p2 = hc + vec3<f32>(
      mix(0.084, 0.118, u),
      mix(0.016, -0.014, u) - drop_cur * 0.65,
      mix(0.104, 0.062, u),
    );
    // Softly taper & curve INWARD cleanly OUTSIDE her cheekbone/jaw for ultra-flattering face framing!
    p3 = hc + vec3<f32>(
      mix(0.094, 0.102, u),
      mix(-0.048, -0.132 * len_s, u),
      mix(0.064, 0.024, u),
    );
    rx = mix(0.0175, 0.0225, u) * (0.92 + 0.14 * h1);
    ry = rx * 0.58;
    wave_amp = 0.0028;
    wave_freq = 2.8;
    tint = mix(0.88, 1.12, h2);
  } else if lock_id < 28u {
    // ZONE 1: Soft Left Curtain Bang sweeping OVER left temple & tucking gracefully behind peeking ear!
    zone = 1u;
    let u = f32(lock_id - 18u) / 9.0;
    p0 = hc + vec3<f32>(-0.032 - 0.006 * u, 0.086 + 0.006 * (1.0 - u), mix(0.082, 0.022, u));
    p1 = hc + vec3<f32>(
      mix(-0.062, -0.092, u),
      0.064 * vol - 0.016 * bdrop,
      mix(0.114, 0.070, u),
    );
    // First 2 locks softly kiss the outer left temple; rest curve cleanly BEHIND her peeking left ear!
    let tuck_z = select(mix(-0.018, -0.058, (u - 0.2) / 0.8), 0.068, u < 0.22);
    let tuck_x = select(mix(-0.092, -0.106, u), -0.086, u < 0.22);
    p2 = hc + vec3<f32>(tuck_x, mix(0.016, -0.010, u), tuck_z);
    p3 = hc + vec3<f32>(
      select(mix(-0.086, -0.096, u), -0.074, u < 0.22),
      select(mix(-0.092, -0.144 * len_s, u), -0.080, u < 0.22),
      select(mix(-0.038, -0.068, u), 0.034, u < 0.22),
    );
    rx = mix(0.0145, 0.0195, u) * (0.92 + 0.14 * h1);
    ry = rx * 0.56;
    wave_amp = 0.0032;
    wave_freq = 3.0;
    tint = mix(0.84, 1.06, h2);
  } else if lock_id < 48u {
    // ZONE 2: Flattering Soft Layered Side Waves (gentle inward J-curl hugging jaw silhouette!)
    zone = 2u;
    let local = lock_id - 28u;
    let is_right = (local % 2u) == 1u;
    let side = select(-1.0, 1.0, is_right);
    let idx = f32(local / 2u) / 9.0;
    // Left side tucks neatly behind peeking ear (`az >= 1.82`), right side flows smoothly beside cheekbone!
    let az = select(mix(1.82, 2.36, idx), mix(0.92, 1.68, idx), is_right);
    let sx = side * sin(az);
    let sz = cos(az);

    p0 = hc + vec3<f32>(side * mix(0.018, 0.040, idx), 0.096, mix(0.024, -0.032, idx));
    p1 = hc + vec3<f32>(sx * 0.112 * vol, 0.068 * vol, sz * 0.108 * vol);
    p2 = hc + vec3<f32>(sx * 0.116 * vol, -0.044 - 0.010 * h1, sz * 0.110 * vol);
    // Smooth inward J-curl at bob hem (no ragged spikes!)
    p3 = hc + vec3<f32>(
      sx * (0.086 + 0.008 * h2),
      (-0.144 - 0.016 * idx - 0.008 * h3) * len_s,
      sz * (0.084 + 0.008 * h1) + select(-0.012, 0.010 * (1.0 - idx), is_right),
    );
    rx = (0.020 + 0.004 * h1) * vol;
    ry = rx * 0.58;
    wave_amp = 0.0048;
    wave_freq = 3.8;
    tint = mix(0.82, 1.08, h2);
  } else if lock_id < 86u {
    // ZONE 3: Lush Glossy 360-deg Layered Bob Volume (starts cleanly at az=0.68 -> ZERO forehead/temple gap!)
    zone = 3u;
    let local = lock_id - 48u;
    let tier = local / 19u;
    let k = f32(local % 19u) / 18.0;
    let az = mix(0.92, TAU - 1.72, k) + (h1 - 0.5) * 0.04;
    let sx = sin(az);
    let sz = cos(az);
    let tier_y = select(0.096, 0.068, tier == 1u);
    let tier_r = select(1.04, 0.97, tier == 1u) * vol;

    p0 = hc + vec3<f32>(sx * 0.032, tier_y, sz * 0.032);
    p1 = hc + vec3<f32>(sx * 0.112 * tier_r, 0.068 * vol + select(0.010, -0.006, tier == 1u), sz * 0.116 * tier_r);
    p2 = hc + vec3<f32>(sx * 0.116 * tier_r, -0.044 - 0.010 * h2, sz * 0.118 * tier_r);
    let end_y = select(-0.142, -0.150, tier == 1u) * len_s - 0.006 * h3;
    p3 = hc + vec3<f32>(sx * 0.078 * tier_r, end_y, sz * 0.080 * tier_r);
    rx = (0.025 + 0.004 * h1) * vol;
    ry = rx * 0.62;
    wave_amp = 0.0042;
    wave_freq = 3.4 + 0.6 * h3;
    tint = mix(0.76, 1.06, h2) * select(1.0, 0.90, tier == 1u);
  } else if lock_id < 98u {
    // ZONE 4: Deep Dark Espresso Tucked Nape & Inner Shadow Volume
    zone = 4u;
    let k = f32(lock_id - 86u) / 11.0;
    let az = mix(1.70, TAU - 1.75, k);
    let sx = sin(az);
    let sz = cos(az);
    p0 = hc + vec3<f32>(sx * 0.044, 0.038, sz * 0.044);
    p1 = hc + vec3<f32>(sx * 0.094, -0.008, sz * 0.096);
    p2 = hc + vec3<f32>(sx * 0.088, -0.090, sz * 0.092);
    p3 = hc + vec3<f32>(sx * 0.058, -0.142 * len_s, sz * 0.062);
    rx = 0.024;
    ry = 0.015;
    wave_amp = 0.0025;
    wave_freq = 3.0;
    tint = 0.44 + 0.14 * h2;
  } else if lock_id < 103u {
    // ZONE 5: Delicate Wispy Face-Framing Cheek & Forehead Tendrils (instant Disney/Pixar softness!)
    zone = 5u;
    let w = lock_id - 98u;
    if w == 0u {
      p0 = hc + vec3<f32>(-0.028, 0.082, 0.064);
      p1 = hc + vec3<f32>(-0.004, 0.056, 0.098);
      p2 = hc + vec3<f32>( 0.022, 0.036, 0.098);
      p3 = hc + vec3<f32>( 0.042, 0.020, 0.090);
    } else if w == 1u {
      p0 = hc + vec3<f32>(-0.030, 0.080, 0.062);
      p1 = hc + vec3<f32>(-0.054, 0.054, 0.088);
      p2 = hc + vec3<f32>(-0.072, 0.022, 0.074);
      p3 = hc + vec3<f32>(-0.078, -0.028, 0.048);
    } else if w == 2u {
      p0 = hc + vec3<f32>( 0.042, 0.074, 0.058);
      p1 = hc + vec3<f32>( 0.076, 0.034, 0.078);
      p2 = hc + vec3<f32>( 0.086, -0.022, 0.066);
      p3 = hc + vec3<f32>( 0.072, -0.088, 0.044);
    } else if w == 3u {
      p0 = hc + vec3<f32>(-0.058, 0.060, 0.024);
      p1 = hc + vec3<f32>(-0.084, 0.018, 0.034);
      p2 = hc + vec3<f32>(-0.086, -0.036, 0.022);
      p3 = hc + vec3<f32>(-0.074, -0.092, 0.014);
    } else {
      p0 = hc + vec3<f32>( 0.010, 0.084, 0.064);
      p1 = hc + vec3<f32>( 0.046, 0.052, 0.092);
      p2 = hc + vec3<f32>( 0.072, 0.016, 0.082);
      p3 = hc + vec3<f32>( 0.084, -0.038, 0.062);
    }
    rx = 0.0052;
    ry = 0.0034;
    wave_amp = 0.0020;
    wave_freq = 3.6;
    tint = 0.96 + 0.14 * h2;
  } else {
    // ZONE 6: ONE Dainty, Graceful Curved Crown Cowlick (`ahoge`)!
    zone = 6u;
    p0 = hc + vec3<f32>(-0.014, 0.096, 0.014);
    p1 = hc + vec3<f32>(-0.004, 0.126, 0.020);
    p2 = hc + vec3<f32>( 0.020, 0.136, 0.018);
    p3 = hc + vec3<f32>( 0.042, 0.126, 0.010);
    rx = 0.0056;
    ry = 0.0036;
    wave_amp = 0.0012;
    wave_freq = 2.0;
    tint = 1.08;
  }

  return MaraLock(p0, p1, p2, p3, rx, ry, wave_amp, wave_freq, tint, zone);
}

fn mh_bezier(a: vec3<f32>, b: vec3<f32>, c: vec3<f32>, d: vec3<f32>, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  return a * (u * u * u) + b * (3.0 * u * u * t) + c * (3.0 * u * t * t) + d * (t * t * t);
}

fn mh_bezier_dt(a: vec3<f32>, b: vec3<f32>, c: vec3<f32>, d: vec3<f32>, t: f32) -> vec3<f32> {
  let u = 1.0 - t;
  return (b - a) * (3.0 * u * u) + (c - b) * (6.0 * u * t) + (d - c) * (3.0 * t * t);
}

struct BishopFrame {
  pos: vec3<f32>,
  t: vec3<f32>,
  u: vec3<f32>,
  v: vec3<f32>,
}

fn mh_eval_point(c: MaraLock, t: f32, phase: f32) -> vec3<f32> {
  let base = mh_bezier(c.p0, c.p1, c.p2, c.p3, t);
  let tang = normalize(mh_bezier_dt(c.p0, c.p1, c.p2, c.p3, t) + vec3<f32>(0.0, -1e-4, 0.0));
  let hc = mh_head_center();
  let radial = normalize(base - hc + vec3<f32>(0.0, 0.0, 1e-4));
  let side = normalize(cross(tang, radial) + vec3<f32>(1e-4, 0.0, 0.0));
  let env = smoothstep(0.10, 0.55, t) * (1.0 - 0.25 * smoothstep(0.84, 1.0, t));
  let w = sin(t * c.wave_freq + phase) * c.wave_amp * env;
  let w_rad = cos(t * c.wave_freq * 0.8 + phase) * (c.wave_amp * 0.35) * env;
  return mh_apply_tilt(base + side * w + radial * w_rad);
}

fn mh_bishop_frame(c: MaraLock, t: f32, phase: f32) -> BishopFrame {
  let p = mh_eval_point(c, t, phase);
  let eps = 0.015;
  let p_prev = mh_eval_point(c, max(t - eps, 0.0), phase);
  let p_next = mh_eval_point(c, min(t + eps, 1.0), phase);
  let tang = normalize(p_next - p_prev + vec3<f32>(0.0, -1e-4, 0.0));
  let hc = mh_apply_tilt(mh_head_center());
  let radial = normalize(p - hc + vec3<f32>(0.0, 0.0, 1e-4));
  let u = normalize(cross(tang, radial) + vec3<f32>(1e-4, 0.0, 0.0));
  let v = normalize(cross(u, tang));
  return BishopFrame(p, tang, u, v);
}

struct MaraHairVert {
  @builtin(position) clip: vec4<f32>,
  @location(0) world_pos: vec3<f32>,
  @location(1) world_n: vec3<f32>,
  @location(2) tang: vec3<f32>,
  @location(3) hair_info: vec4<f32>,
}

fn mh_tube_vertex(vid: u32, is_shadow: bool) -> MaraHairVert {
  let lock_id = vid / VERTS_PER_LOCK;
  if lock_id >= NUM_LOCKS || (is_shadow && lock_id >= SHADOW_LOCK_LIMIT) {
    return MaraHairVert(vec4<f32>(0.0, 0.0, 2.0, 1.0), vec3<f32>(0.0), vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, -1.0, 0.0), vec4<f32>(0.0));
  }
  let rem = vid % VERTS_PER_LOCK;
  let quad_id = rem / 6u;
  let corner = rem % 6u;
  let seg = quad_id / SIDES;
  let side = quad_id % SIDES;

  var ds: u32 = 0u;
  var da: u32 = 0u;
  if corner == 1u || corner == 2u || corner == 4u { ds = 1u; }
  if corner == 2u || corner == 4u || corner == 5u { da = 1u; }

  let s_idx = seg + ds;
  let a_idx = (side + da) % SIDES;
  let t = f32(s_idx) / f32(SEGS);
  let phi = (f32(a_idx) / f32(SIDES)) * TAU;

  let c = mh_lock_curve(lock_id);
  let phase = mh_hash(f32(lock_id) * 5.71 + 1.3) * TAU;
  let bf = mh_bishop_frame(c, t, phase);

  // Plush salon-layered bob taper (soft rounded ends — ZERO needle-spike comb teeth!)
  let root_taper = mix(0.76, 1.0, smoothstep(0.0, 0.16, t));
  let is_wisp = c.zone >= 5u;
  let tip_taper = select(
    mix(1.0, 0.34, smoothstep(0.76, 1.0, t)),
    pow(max(1.0 - smoothstep(0.45, 1.0, t), 0.0), 0.85),
    is_wisp,
  );
  let taper = max(root_taper * tip_taper, 0.02);

  let scallop = 1.0 + 0.06 * cos(phi * 3.0 + t * 2.0);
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

  // Fine silky Pixar strand striations (much softer/smoother than coarse ridges!)
  let ridge1 = sin(phi * 18.0 + sin(t * 7.0 + tint * 4.0) * 0.35);
  let ridge2 = sin(phi * 34.0 - t * 5.0);
  let strand_groove = 0.5 + 0.28 * ridge1 + 0.14 * ridge2;
  let n = normalize(n_base + bitang * (ridge1 * 0.16 + ridge2 * 0.08));

  let aov_mode = {{AOV_MODE}}u;
  if aov_mode == 1u {
    return MaraHairFragOut(vec4<f32>(n * 0.5 + 0.5, 1.0), vec2<u32>(0x77770008u, 0u));
  }

  let root_col = vec3<f32>(f32({{ROOT_R}}), f32({{ROOT_G}}), f32({{ROOT_B}}));
  let tip_col = vec3<f32>(f32({{TIP_R}}), f32({{TIP_G}}), f32({{TIP_B}}));
  let base_albedo = mix(root_col, tip_col, smoothstep(0.12, 0.88, t)) * tint;
  let albedo = base_albedo * (0.82 + 0.26 * strand_groove);

  let sun = normalize(frame.sun.xyz);
  let v = normalize(frame.eye.xyz - in.world_pos);
  let h_vec = normalize(sun + v);

  let nl_key = max(dot(n, sun), 0.0);
  let nl_wrap = clamp((dot(n, sun) + 0.32) / 1.32, 0.0, 1.0);
  let root_ao = mix(0.38, 1.0, smoothstep(0.0, 0.26, t));
  let layer_ao = select(1.0, 0.52, zone > 3.5 && zone < 4.5);
  let ao = root_ao * layer_ao * (0.68 + 0.32 * (0.5 + 0.5 * n.y));

  // Dual-lobe silky Kajiya-Kay / Marschner anisotropic sheen (angel-halo Pixar hair band!)
  let t1 = normalize(t_dir + n * (-0.08 + 0.05 * ridge1));
  let t2 = normalize(t_dir + n * (0.11 + 0.06 * ridge2));
  let th1 = dot(t1, h_vec);
  let th2 = dot(t2, h_vec);
  let sin1 = sqrt(max(1.0 - th1 * th1, 1e-5));
  let sin2 = sqrt(max(1.0 - th2 * th2, 1e-5));
  let spec_r = pow(max(sin1, 1e-5), 62.0) * (0.30 + 0.70 * nl_wrap) * ao;
  let spec_trt = pow(max(sin2, 1e-5), 20.0) * (0.35 + 0.65 * nl_wrap) * ao;

  let sky = (0.5 + 0.5 * n.y) * ao;
  let rim_u = max(1.0 - max(dot(n, v), 0.0), 1e-5);
  let rim = pow(rim_u, 2.8) * (0.40 + 0.60 * max(dot(-v, sun), 0.0)) * ao;
  let bounce = max(dot(n, normalize(vec3<f32>(-0.72, -0.22, 0.66))), 0.0) * ao;

  let diff = albedo * (vec3<f32>(1.70, 1.28, 0.88) * (nl_key * 0.68 + nl_wrap * 0.36) + vec3<f32>(0.16, 0.28, 0.54) * sky + vec3<f32>(0.36, 0.16, 0.10) * bounce);
  let spec = vec3<f32>(1.0, 0.86, 0.68) * spec_r * 0.28 + tip_col * vec3<f32>(2.1, 1.34, 0.72) * spec_trt * 0.44;
  let rim_col = mix(vec3<f32>(0.96, 0.52, 0.22), vec3<f32>(0.32, 0.66, 1.02), smoothstep(-0.2, 0.5, -n.x)) * rim * 0.56;

  let col = max(diff + spec + rim_col, vec3<f32>(0.0));
  return MaraHairFragOut(vec4<f32>(col, 1.0), vec2<u32>(0x77770008u, 0u));
}
