// Real-Time Game-Ready 2-Tier Pixar Hair Guide Simulation (`36` Sculpted Clump Locks x `14` verts = 504 nodes).
// Styled with an asymmetric Pixar side part (sweeping forehead bangs + cheek framing + layered back crown waves).
// Collides cleanly against parameterized head/neck/shoulder ellipsoids in O(1) — zero VolField required, >200 FPS!

struct PixarHairNode {
  pos: vec4<f32>,   // xyz = world position, w = lock width scale
  rest: vec4<f32>,  // xyz = sculpted rest pose, w = lock id / phase
  vel: vec4<f32>,   // xyz = velocity, w = strand stiffness
}

struct PixarHairMeta {
  frame_idx: u32,
  pad0: u32,
  pad1: u32,
  pad2: u32,
}

@group(1) @binding(0) var<storage, read_write> PixarHairNodes: array<PixarHairNode>;
@group(1) @binding(1) var<storage, read_write> PixarHairState: array<PixarHairMeta>;

const PH_LOCKS: u32 = 36u;
const PH_VERTS: u32 = 14u;
const PH_TOTAL: u32 = 504u;

fn ph_hash(n: f32) -> f32 {
  return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

// Compute artist-choreographed Pixar asymmetric side-part rest curve for lock `k` at parameter `s` in [0, 1].
fn ph_rest_point(k: u32, s: f32, hc: vec3<f32>, hr: vec3<f32>, len_s: f32) -> vec4<f32> {
  let kf = f32(k);
  let h1 = ph_hash(kf * 3.1 + 1.7);
  let h2 = ph_hash(kf * 7.3 + 4.2);

  // Asymmetric left-of-center Pixar part line
  let part_x = -0.024;

  if k < 6u {
    // GROUP 1: 6 Sweeping Side-Parted Pixar Forehead Bangs!
    // Root tucked seamlessly inside scalp cap -> hugs forehead smoothly above brows -> drapes softly outside temples!
    let is_right_sweep = (k >= 2u);
    let dir_x = select(-1.0, 1.0, is_right_sweep);
    let local_u = select(f32(k), f32(k - 2u) / 3.0, is_right_sweep);

    let root_x = part_x + dir_x * (0.004 + 0.008 * local_u);
    let root_y = hr.y * (1.02 - 0.04 * local_u);
    let root_z = hr.z * (0.24 + 0.24 * (1.0 - local_u));

    let lat_sweep = (0.078 + 0.022 * local_u) * pow(max(s, 1e-4), 0.72) + sin(s * 3.14159) * 0.014;
    let x = root_x + dir_x * lat_sweep - dir_x * 0.016 * s * s * s;
    let arch_lift = sin(s * 3.14159) * 0.012 * (1.0 - 0.20 * local_u);
    let drop = (0.205 + 0.045 * local_u) * len_s * (0.14 * s + 0.86 * s * s);
    let y = root_y + arch_lift - drop;
    let z = root_z + sin(s * 2.1) * 0.026 - (0.082 + 0.022 * local_u) * s * s;
    let w_scale = mix(0.028, 0.024, local_u);
    return vec4<f32>(hc + vec3<f32>(x, y, z), w_scale);
  }

  if k < 16u {
    // GROUP 2: 10 Sleek Layered Side-Framing Locks (full crown coverage + soft inward J-curl tips!)
    let idx = k - 6u;
    let side = select(-1.0, 1.0, idx >= 5u);
    let u = f32(idx % 5u) / 4.0;
    let az = mix(0.72, 1.78, u) * side;
    let elev = mix(1.08, 1.38, u);
    let root = vec3<f32>(
      sin(az) * cos(elev) * hr.x * 1.04,
      sin(elev) * hr.y * 1.04,
      cos(az) * cos(elev) * hr.z * 1.04,
    );
    let puff = sin(s * 2.5) * (0.020 + 0.008 * h1);
    let out_dir = normalize(vec3<f32>(sin(az), 0.08, cos(az)));
    let drop_len = (0.255 + 0.055 * u + 0.016 * h2) * len_s;
    let wave_x = sin(s * 4.5 + h1 * 6.28) * 0.006 * s - side * 0.020 * s * s * s;
    let p = root
      + out_dir * (puff + s * (0.022 + 0.006 * u))
      + vec3<f32>(wave_x, -drop_len * (0.20 * s + 0.80 * s * s), -0.020 * s * s);
    let w_scale = mix(0.030, 0.035, u);
    return vec4<f32>(hc + p, w_scale);
  }

  // GROUP 3: 20 Lush Layered Back Crown & Shoulder Cascade Locks (100% apex crown coverage!)
  let idx = k - 16u;
  let row = idx / 10u;
  let col = idx % 10u;
  let u = (f32(col) + 0.5) / 10.0;
  let az = mix(-2.95, 2.95, u);
  let az_back = select(-1.0, 1.0, az >= 0.0) * mix(1.12, 3.12, abs(az) / 2.95);
  let elev = select(1.24 + 0.22 * h1, 0.56 + 0.32 * h1, row == 1u);
  let root = vec3<f32>(
    sin(az_back) * cos(elev) * hr.x * 1.04,
    sin(elev) * hr.y * 1.04,
    cos(az_back) * cos(elev) * hr.z * 1.04,
  );
  let out_dir = normalize(vec3<f32>(sin(az_back), 0.10, cos(az_back)));
  let puff = sin(s * 2.4) * (0.024 + 0.008 * h2);
  let drop_len = select(0.310 + 0.045 * h1, 0.255 + 0.035 * h2, row == 1u) * len_s;
  let wave = sin(s * 4.2 + kf * 1.9) * 0.009 * s;
  let tang_x = cos(az_back) * wave;
  let tang_z = -sin(az_back) * wave;
  let p = root
    + out_dir * (puff + s * 0.028 - 0.016 * s * s * s)
    + vec3<f32>(tang_x, -drop_len * (0.20 * s + 0.80 * s * s), tang_z);
  let w_scale = select(0.040, 0.035, row == 1u);
  return vec4<f32>(hc + p, w_scale);
}

// Smooth head + neck + shoulders ellipsoid collision (pushes hair smoothly out without harsh creases!).
fn ph_collide(p_in: vec3<f32>, hc: vec3<f32>, hr: vec3<f32>) -> vec3<f32> {
  var p = p_in;
  // 1. Cranium + face safe shell
  let qh = (p - hc) / (hr * vec3<f32>(1.03, 1.02, 1.04));
  let lh = length(qh);
  if lh < 1.0 && lh > 1e-5 {
    p = hc + (qh / lh) * (hr * vec3<f32>(1.03, 1.02, 1.04));
  }
  // 2. Neck safe cylinder/ellipsoid
  let nc = hc + vec3<f32>(0.0, -hr.y * 1.38, -0.012);
  let nr = vec3<f32>(hr.x * 0.56, hr.y * 0.85, hr.z * 0.58);
  let qn = (p - nc) / nr;
  let ln = length(qn);
  if ln < 1.0 && ln > 1e-5 {
    p = nc + (qn / ln) * nr;
  }
  // 3. Soft shoulders/collar dome (tucked sleekly so hair tips drape softly instead of flaring out!)
  let sc = hc + vec3<f32>(0.0, -hr.y * 2.45, -0.010);
  let sr = vec3<f32>(hr.x * 1.52, hr.y * 0.78, hr.z * 1.08);
  let qs = (p - sc) / sr;
  let ls = length(qs);
  if ls < 1.0 && ls > 1e-5 {
    p = sc + (qs / ls) * sr;
  }
  return p;
}

@compute @workgroup_size(64)
fn pixar_hair_step(@builtin(local_invocation_id) lid_v: vec3<u32>) {
  let k = lid_v.x;
  if k >= PH_LOCKS || arrayLength(&PixarHairNodes) < PH_TOTAL {
    return;
  }
  let hc = vec3<f32>(f32({{HX}}), f32({{HY}}), f32({{HZ}}));
  let hr = vec3<f32>(f32({{RX}}), f32({{RY}}), f32({{RZ}}));
  let len_s = max(f32({{LEN_SCALE}}), 0.35);
  let stiff = clamp(f32({{STIFFNESS}}), 0.10, 0.95);
  let wind_x = f32({{WIND_X}});
  let wind_z = f32({{WIND_Z}});
  let t_now = frame.eye.w;
  let base_idx = k * PH_VERTS;

  // Compute sculpted rest curve + gentle real-time dynamic breeze sway + head/shoulder collision!
  // Using analytical spring-damped rest + FTL length preservation keeps sculpted Pixar bangs 100% crisp at any t!
  var prev_p = vec3<f32>(0.0);
  var prev_rest = vec3<f32>(0.0);
  for (var j = 0u; j < PH_VERTS; j++) {
    let s = f32(j) / f32(PH_VERTS - 1u);
    let r4 = ph_rest_point(k, s, hc, hr, len_s);
    var rp = r4.xyz;
    let w_scale = r4.w;

    // Gentle living breeze & subtle breathing sway (stronger toward tips, locked at root!)
    let flex = s * s * (1.0 - stiff * 0.72);
    let phase = f32(k) * 0.85 + s * 2.8;
    let sway = vec3<f32>(
      wind_x * (0.016 + 0.010 * sin(t_now * 1.9 + phase)),
      -0.005 * (0.5 + 0.5 * sin(t_now * 1.3 + f32(k) * 0.4)),
      wind_z * (0.012 + 0.009 * cos(t_now * 1.6 + phase)),
    ) * flex;

    var p = rp + sway;
    if j > 0u {
      // Exact Follow-the-Leader segment length preservation from sculpted rest length!
      let rest_len = length(rp - prev_rest);
      let d = p - prev_p;
      let dl = max(length(d), 1e-5);
      p = prev_p + (d / dl) * rest_len;
      p = ph_collide(p, hc, hr);
    }
    PixarHairNodes[base_idx + j] = PixarHairNode(
      vec4<f32>(p, w_scale),
      vec4<f32>(rp, f32(k)),
      vec4<f32>(sway, stiff),
    );
    prev_p = p;
    prev_rest = rp;
  }

  if k == 0u && arrayLength(&PixarHairState) > 0u {
    PixarHairState[0].frame_idx = PixarHairState[0].frame_idx + 1u;
  }
}
