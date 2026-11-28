// Production GPU Shared-Memory Follow-the-Leader (FTL) + XPBD Guide-Strand Hair Solver.
// Loft prepends `stdlib/core/prelude.wgsl` (providing `frame.eye.w` = live time `t`).
// Single workgroup (@workgroup_size(256)) simulates 96 guide strands x 16 vertices = 1,536 particles
// entirely in 24 KB of on-chip `var<workgroup>` shared memory:
//   - ZERO cross-workgroup races
//   - Realistic 5-zone anatomical scalp layout (curtain bangs, side-parted crown, temples, occipital waves, nape)
//   - Frame-0 auto-init + 140 warm-start XPBD substeps (dt = 1/120s, wind ramped after gravity seats locks!)
//   - 8 live substeps/frame in `loft clip` with automatic timeline-seek reset (`abs(sim_t - prev_t) > 0.25`)
//   - Exact Follow-the-Leader (FTL) inextensible projection (`alpha = 0.0`) + LRA root tether + local-frame
//     rest-pose curl/root-lift stiffness (natural crown volume & parting without plastic helmet stiffness!)
//   - Moving head/face/cheek/ear/neck/clavicle/shoulder/torso colliders synced with `GroomBust`!

struct HairGuideNode {
  pos: vec4<f32>,         // xyz = world position, w = segment rest length
  prev: vec4<f32>,        // xyz = previous world position, w = sim_time + 1.0 (0.0 = uninitialized)
  tangent: vec4<f32>,     // xyz = smooth unit root->tip tangent, w = local self-occlusion AO in [0.22, 1.0]
  strand_info: vec4<f32>, // x = s in [0, 1], y = strand_id (0..95), z = zone_id (0..4), w = total_strand_len
}

struct HairParams {
  dims: vec4<u32>,       // x = num_strands (96), y = verts_per_strand (16), z = child_per_guide, w = substeps
  sim_cfg: vec4<f32>,    // x = dt, y = damping, z = curl_stiffness, w = friction
  wind_grav: vec4<f32>,  // xyz = base wind vector, w = gravity scalar
}

@group(1) @binding(0) var<storage, read> HairUniform: array<HairParams>;
@group(2) @binding(0) var<storage, read_write> HairGuideNodes: array<HairGuideNode>;

const HAIR_PI: f32 = 3.14159265359;
const HAIR_TAU: f32 = 6.28318530718;
const NUM_STRANDS: u32 = 96u;
const VERTS_PER_STRAND: u32 = 16u;
const TOTAL_NODES: u32 = 1536u;

// 24 KB on-chip shared memory (`1536 * 16B = 24,576 B`, strictly within Metal 32 KB threadgroup limit!).
var<workgroup> sh_pos: array<vec4<f32>, 1536>;

fn h_sstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn h_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0x00ffffffu) / 16777216.0;
}

fn h_unit_or(v: vec3<f32>, fb: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fb, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

// --- Living Idle Head Kinematics (exact match to `scenes/hair_groom_demo.loft`!) ---
fn bust_breath(t: f32) -> f32 {
  return 0.5 - 0.5 * cos(t * 1.25);
}

fn bust_head_yaw(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return 0.22 * sin(t * 0.68 - 0.35) + 0.040 * sin(t * 1.42 + 0.60);
}

fn bust_head_pitch(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return -0.050 * sin(t * 0.54 + 0.90) + 0.020 * sin(t * 1.18);
}

fn bust_head_roll(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return 0.075 * sin(t * 0.62 + 0.45);
}

fn bust_head_pivot(t: f32) -> vec3<f32> {
  let b = bust_breath(t);
  return vec3<f32>(0.0, 1.620 + 0.008 * b, 0.015 + 0.003 * b);
}

// World -> Head-local matching Loft `move(-pivot) |> rot_y(-yaw) |> rot_x(-pitch) |> rot_z(-roll)`.
// Uses exact Loft evaluator rotation convention from `prelude.wgsl` (`loft_rot_x/y/z`).
fn to_head_local(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  let r1 = loft_rot_y(v, -yaw);
  let r2 = loft_rot_x(r1, -pitch);
  return loft_rot_z(r2, -roll);
}

// Exact inverse: Head-local -> World (`rot_z(roll) -> rot_x(pitch) -> rot_y(yaw)`).
fn from_head_local(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  let r1 = loft_rot_z(v, roll);
  let r2 = loft_rot_x(r1, pitch);
  return loft_rot_y(r2, yaw);
}

// --- 5-Zone Anatomical Scalp Guide Descriptor ---
struct GuideSpec {
  root_l: vec3<f32>,   // Head-local root position directly on cranium surface
  normal_l: vec3<f32>, // Outward scalp normal at root
  flow_l: vec3<f32>,   // Preferred parting/sweep tangent at root (head-local)
  length: f32,         // Total physical lock length in meters
  zone: u32,           // 0=bangs/front, 1=crown/part, 2=temples/sides, 3=occiput/back, 4=nape
  curl_amp: f32,       // Rest-wave amplitude
  curl_phase: f32,     // Deterministic wave phase
}

// Maps spherical/ellipsoidal scalp angles onto the sculpted cranium ellipsoid:
// Center = (0.0, 0.105, -0.012), Radii = (0.094, 0.114, 0.110) (1.5mm proud of skin).
fn scalp_point(nx: f32, ny: f32, nz: f32) -> vec3<f32> {
  let dir = h_unit_or(vec3<f32>(nx, ny, nz), vec3<f32>(0.0, 1.0, 0.0));
  let c = vec3<f32>(0.0, 0.105, -0.012);
  let r = vec3<f32>(0.0945, 0.1145, 0.1105);
  return c + dir * r;
}

fn scalp_normal(p_l: vec3<f32>) -> vec3<f32> {
  let c = vec3<f32>(0.0, 0.105, -0.012);
  let r = vec3<f32>(0.0945, 0.1145, 0.1105);
  return h_unit_or((p_l - c) / (r * r), vec3<f32>(0.0, 1.0, 0.0));
}

fn guide_spec(sid: u32) -> GuideSpec {
  let h0 = h_hash(sid * 17u + 3u);
  let h1 = h_hash(sid * 31u + 11u);
  let h2 = h_hash(sid * 53u + 29u);
  let part_x = 0.016; // Natural soft off-center side part

  var root_l = vec3<f32>(0.0, 0.215, 0.0);
  var flow_l = vec3<f32>(0.0, -0.5, -0.8);
  var strand_len = 0.56;
  var zone = 0u;
  var curl_amp = 0.022;

  if sid < 16u {
    // Zone 0 (16 strands): Continuous center-parted curtain hairline sweeping gracefully past temples & cheekbones!
    zone = 0u;
    let u = (f32(sid) + 0.5) / 16.0;
    let s = u * 2.0 - 1.0; // -1 (left temple) -> +1 (right temple)
    let side_sign = select(-1.0, 1.0, s >= 0.0);
    // Start right beside the hairline part (0.08) so ZERO bald forehead gap, sweeping cleanly outward past eyes!
    let s_part = side_sign * mix(0.08, 1.0, abs(s));
    let az = s_part * 1.24 + (h0 - 0.5) * 0.04;
    let elev = mix(0.66, 0.28, abs(s)) + (h1 - 0.5) * 0.05;
    let ce = cos(elev);
    root_l = scalp_point(sin(az) * ce, sin(elev), cos(az) * ce);
    // Strong lateral parting flow sweeps front curtain locks smoothly around the cheekbones instead of over the eyes!
    flow_l = h_unit_or(vec3<f32>(side_sign * 0.96, 0.14, -0.22 - 0.28 * abs(s)), vec3<f32>(side_sign, 0.0, -0.30));
    strand_len = mix(0.36, 0.50, abs(s)) + (h2 - 0.5) * 0.05;
    curl_amp = 0.016;
  } else if sid < 38u {
    // Zone 1 (22 strands): Tight Crown & Top Parting Cascade (zero bald gap, plush lifted volume!)
    zone = 1u;
    let idx = sid - 16u;
    let row = idx / 11u;      // 0 = tight inner part crest, 1 = upper mid-crown
    let col = idx % 11u;
    let u = (f32(col) + 0.5) / 11.0; // front hairline -> crown whorl -> upper back
    let side_idx = select(-1.0, 1.0, (idx & 1u) != 0u);
    let lat = select(0.055, 0.28, row == 1u) + (h0 - 0.5) * 0.04;
    let z_dir = mix(0.66, -0.60, u) + (h1 - 0.5) * 0.05;
    let x_dir = part_x * 1.2 + side_idx * lat;
    let y_dir = sqrt(max(1.0 - min(x_dir * x_dir + z_dir * z_dir, 0.94), 0.16));
    root_l = scalp_point(x_dir, y_dir, z_dir);
    let side_sign = select(-1.0, 1.0, root_l.x >= part_x);
    flow_l = h_unit_or(vec3<f32>(side_sign * 0.94, 0.26, -0.34 - 0.26 * u), vec3<f32>(side_sign, 0.15, -0.40));
    strand_len = mix(0.56, 0.68, u) + (h2 - 0.5) * 0.06;
    curl_amp = 0.022;
  } else if sid < 60u {
    // Zone 2 (22 strands): Temporal & Side-Volume Locks (drape past cheekbones/ears, split over shoulders!)
    zone = 2u;
    let idx = sid - 38u;
    let side_sign = select(-1.0, 1.0, idx >= 11u);
    let local_i = idx % 11u;
    let row = local_i / 6u; // 0 = upper temple/parietal (6), 1 = lower supra-auricular (5)
    let col = select(f32(local_i) / 5.0, f32(local_i - 6u) / 4.0, row == 1u);
    let az = side_sign * mix(1.02, 2.22, col) + (h0 - 0.5) * 0.07;
    let elev = select(0.46, 0.16, row == 1u) + (h1 - 0.5) * 0.08;
    let ce = cos(elev);
    root_l = scalp_point(sin(az) * ce, sin(elev), cos(az) * ce);
    // Front temple locks drape slightly forward over collarbones; rear parietal locks flow behind shoulders!
    let fwd_bias = mix(0.22, -0.58, col);
    flow_l = h_unit_or(vec3<f32>(side_sign * 0.78, 0.16, fwd_bias), vec3<f32>(side_sign, 0.0, -0.3));
    strand_len = mix(0.48, 0.64, col) + (h2 - 0.5) * 0.06;
    curl_amp = 0.024;
  } else if sid < 82u {
    // Zone 3 (22 strands): Occipital / Back-Crown Flowing Waves (long cascading mid-back locks!)
    zone = 3u;
    let idx = sid - 60u;
    let row = idx / 11u; // 0 = upper occiput, 1 = mid occiput
    let col = idx % 11u;
    let s = ((f32(col) + 0.5) / 11.0) * 2.0 - 1.0;
    let az = HAIR_PI + s * 0.98 + (h0 - 0.5) * 0.06;
    let elev = select(0.62, 0.24, row == 1u) + (h1 - 0.5) * 0.08;
    let ce = cos(elev);
    root_l = scalp_point(sin(az) * ce, sin(elev), cos(az) * ce);
    flow_l = h_unit_or(vec3<f32>(s * 0.34, 0.20, -0.88), vec3<f32>(0.0, 0.1, -1.0));
    strand_len = mix(0.72, 0.60, abs(s) * 0.65) + (h2 - 0.5) * 0.07;
    curl_amp = 0.028;
  } else {
    // Zone 4 (14 strands): Nape & Lower-Back Underlayer (dense shadowed under-volume behind neck!)
    zone = 4u;
    let idx = sid - 82u;
    let row = idx / 7u;
    let col = idx % 7u;
    let s = ((f32(col) + 0.5) / 7.0) * 2.0 - 1.0;
    let az = HAIR_PI + s * 0.82 + (h0 - 0.5) * 0.05;
    let elev = select(-0.08, -0.34, row == 1u) + (h1 - 0.5) * 0.05;
    let ce = cos(elev);
    root_l = scalp_point(sin(az) * ce, sin(elev), cos(az) * ce);
    flow_l = h_unit_or(vec3<f32>(s * 0.22, -0.18, -0.94), vec3<f32>(0.0, -0.2, -1.0));
    strand_len = mix(0.56, 0.44, f32(row)) + (h2 - 0.5) * 0.05;
    curl_amp = 0.020;
  }

  let n_l = scalp_normal(root_l);
  return GuideSpec(root_l, n_l, flow_l, strand_len, zone, curl_amp, h0 * HAIR_TAU + h1 * 3.17);
}

// --- Multi-Primitive Collision Primitives (with Coulomb Friction) ---
fn push_capsule_h(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  pa: vec3<f32>,
  pb: vec3<f32>,
  ra: f32,
  rb: f32,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  let ab = pb - pa;
  let ab2 = dot(ab, ab);
  var t = 0.0;
  if ab2 > 1e-8 {
    t = clamp(dot(p_in - pa, ab) / ab2, 0.0, 1.0);
  }
  let closest = pa + ab * t;
  let r = mix(ra, rb, t) + thickness;
  let to_p = p_in - closest;
  let d2 = dot(to_p, to_p);
  if d2 < r * r {
    let dist = sqrt(max(d2, 1e-12));
    let n = select(vec3<f32>(0.0, 1.0, 0.0), to_p / dist, dist > 1e-6);
    let p = closest + n * r;
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

fn push_ellipsoid_head_h(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  pivot: vec3<f32>,
  yaw: f32,
  pitch: f32,
  roll: f32,
  center_l: vec3<f32>,
  rad: vec3<f32>,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  let pl = to_head_local(p_in - pivot, yaw, pitch, roll) - center_l;
  let r = rad + vec3<f32>(thickness);
  let q = pl / r;
  let qlen = length(q);
  if qlen < 1.0 {
    let q_dir = select(vec3<f32>(0.0, 1.0, 0.0), q / max(qlen, 1e-6), qlen > 1e-6);
    let p_surf_l = center_l + q_dir * r;
    let p = pivot + from_head_local(p_surf_l, yaw, pitch, roll);
    let n_l = h_unit_or(q_dir / r, vec3<f32>(0.0, 1.0, 0.0));
    let n = h_unit_or(from_head_local(n_l, yaw, pitch, roll), vec3<f32>(0.0, 1.0, 0.0));
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

// Complete Moving Head / Face / Cheek / Ear / Neck / Clavicle / Shoulder / Torso Collider Rig!
fn solve_hair_colliders(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  pivot: vec3<f32>,
  yaw: f32,
  pitch: f32,
  roll: f32,
  breath: f32,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  var p = p_in;

  // 1. Cranium ellipsoid (exact match to `GroomBust` skull!)
  p = push_ellipsoid_head_h(p, prev_io, pivot, yaw, pitch, roll,
    vec3<f32>(0.0, 0.105, -0.012), vec3<f32>(0.093, 0.113, 0.109), thickness, friction * 0.9);

  // 2. Face / Forehead / Nose / Lips keep-out ellipsoid (hair drapes AROUND cheekbones, never clips face!)
  p = push_ellipsoid_head_h(p, prev_io, pivot, yaw, pitch, roll,
    vec3<f32>(0.0, 0.044, 0.036), vec3<f32>(0.079, 0.106, 0.088), thickness, friction * 0.7);

  // 3. Left & Right sculpted cheekbone & jaw capsules (guides face-framing tendrils gracefully past cheeks!)
  let ck_la = pivot + from_head_local(vec3<f32>(-0.046, 0.030, 0.068), yaw, pitch, roll);
  let ck_lb = pivot + from_head_local(vec3<f32>(-0.062, -0.020, 0.022), yaw, pitch, roll);
  p = push_capsule_h(p, prev_io, ck_la, ck_lb, 0.030, 0.032, thickness, friction * 0.65);

  let ck_ra = pivot + from_head_local(vec3<f32>(0.046, 0.030, 0.068), yaw, pitch, roll);
  let ck_rb = pivot + from_head_local(vec3<f32>(0.062, -0.020, 0.022), yaw, pitch, roll);
  p = push_capsule_h(p, prev_io, ck_ra, ck_rb, 0.030, 0.032, thickness, friction * 0.65);

  // 4. Chin & lower jaw guard
  let jaw_a = pivot + from_head_local(vec3<f32>(0.0, -0.042, 0.072), yaw, pitch, roll);
  let jaw_b = pivot + from_head_local(vec3<f32>(0.0, -0.028, 0.012), yaw, pitch, roll);
  p = push_capsule_h(p, prev_io, jaw_a, jaw_b, 0.036, 0.056, thickness, friction * 0.6);

  // 5. Left & Right ear capsules (lets temple locks tuck naturally around ears)
  let ear_la = pivot + from_head_local(vec3<f32>(-0.088, 0.066, -0.010), yaw, pitch, roll);
  let ear_lb = pivot + from_head_local(vec3<f32>(-0.085, 0.024, -0.014), yaw, pitch, roll);
  p = push_capsule_h(p, prev_io, ear_la, ear_lb, 0.016, 0.014, thickness, friction * 0.5);

  let ear_ra = pivot + from_head_local(vec3<f32>(0.088, 0.066, -0.010), yaw, pitch, roll);
  let ear_rb = pivot + from_head_local(vec3<f32>(0.085, 0.024, -0.014), yaw, pitch, roll);
  p = push_capsule_h(p, prev_io, ear_ra, ear_rb, 0.016, 0.014, thickness, friction * 0.5);

  // 6. Neck capsule (curved column from base of skull down to sternum/clavicles)
  let dy_b = 0.006 * breath;
  p = push_capsule_h(p, prev_io,
    vec3<f32>(0.0, 1.605 + dy_b, 0.008),
    vec3<f32>(0.0, 1.385 + dy_b, -0.010),
    0.055, 0.068, thickness, friction * 0.6);

  // 7. Trapezius & Broad Shoulders (makes hair PART naturally over left/right shoulders!)
  p = push_capsule_h(p, prev_io,
    vec3<f32>(-0.220, 1.335 + dy_b, -0.015),
    vec3<f32>(0.220, 1.335 + dy_b, -0.015),
    0.094, 0.094, thickness, friction * 0.72);

  // Sloping upper trapezius left & right
  p = push_capsule_h(p, prev_io,
    vec3<f32>(-0.052, 1.445 + dy_b, -0.020),
    vec3<f32>(-0.205, 1.350 + dy_b, -0.015),
    0.056, 0.078, thickness, friction * 0.70);
  p = push_capsule_h(p, prev_io,
    vec3<f32>(0.052, 1.445 + dy_b, -0.020),
    vec3<f32>(0.205, 1.350 + dy_b, -0.015),
    0.056, 0.078, thickness, friction * 0.70);

  // 8. Upper chest & sculpted back ribcage torso (long back waves rest smoothly over upper back!)
  p = push_capsule_h(p, prev_io,
    vec3<f32>(0.0, 1.320 + dy_b, -0.015),
    vec3<f32>(0.0, 0.920, -0.020),
    0.155, 0.165, thickness, friction * 0.55);
  // Clavicle front shelf
  p = push_capsule_h(p, prev_io,
    vec3<f32>(-0.155, 1.365 + dy_b, 0.032),
    vec3<f32>(0.155, 1.365 + dy_b, 0.032),
    0.054, 0.054, thickness, friction * 0.65);
  // Upper-arm / deltoid drops
  p = push_capsule_h(p, prev_io,
    vec3<f32>(-0.245, 1.320 + dy_b, -0.015),
    vec3<f32>(-0.265, 1.020, -0.018),
    0.076, 0.068, thickness, friction * 0.55);
  p = push_capsule_h(p, prev_io,
    vec3<f32>(0.245, 1.320 + dy_b, -0.015),
    vec3<f32>(0.265, 1.020, -0.018),
    0.076, 0.068, thickness, friction * 0.55);

  return p;
}

// Turbulent studio breeze with advected gusts + 3D curl eddies (drives silky flowing waves!).
fn hair_turbulent_wind(p: vec3<f32>, s_tip: f32, phase: f32, base_w: vec3<f32>, sim_t: f32) -> vec3<f32> {
  let wmag = length(base_w);
  if wmag <= 1e-4 {
    return vec3<f32>(0.0);
  }
  let dir = base_w / wmag;
  let adv = dot(p, dir);
  let g1 = sin(sim_t * 1.42 - adv * 1.25 + p.y * 0.85);
  let g2 = sin(sim_t * 2.95 - adv * 2.30 + phase * 1.7 - s_tip * 3.2);
  let env = clamp(0.74 + 0.42 * g1 + 0.24 * g2, 0.18, 1.68);
  let pa = p * 3.1 - base_w * (sim_t * 0.42) + vec3<f32>(sim_t * 1.9, -sim_t * 1.2, sim_t * 1.6);
  let eddy = vec3<f32>(
    sin(pa.y + phase) * cos(pa.z),
    sin(pa.z) * cos(pa.x + phase) * 0.38,
    sin(pa.x) * cos(pa.y + phase),
  );
  // Stronger aerodynamic drag on mid-length & wispy tips than at roots!
  let tip_gain = 0.15 + 0.85 * h_sstep(0.08, 0.85, s_tip);
  return (base_w * env + eddy * (wmag * 0.58)) * tip_gain;
}

// Compute initial arched drape pose in head-local coordinates (lifted off scalp before gravity settles!).
fn strand_init_pos(spec: GuideSpec, j: u32, pivot: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  let s = f32(j) / f32(VERTS_PER_STRAND - 1u);
  let dist = s * spec.length;
  // Natural root arch outward along scalp normal + parting flow, then curving downward!
  let lift = (1.0 - exp(-s * 5.0)) * 0.042;
  let arch_out = h_sstep(0.0, 0.30, s) * 0.055;
  let down_drop = pow(s, 1.35) * spec.length * 0.88;
  let wave_ang = s * 9.5 + spec.curl_phase;
  let side_ax = h_unit_or(cross(vec3<f32>(0.0, 1.0, 0.0), spec.normal_l + vec3<f32>(0.0, 0.0, 1e-4)), vec3<f32>(1.0, 0.0, 0.0));
  let wave = side_ax * (sin(wave_ang) * spec.curl_amp * h_sstep(0.15, 0.85, s));
  let local_p = spec.root_l
    + spec.normal_l * (lift + 0.008 * s)
    + spec.flow_l * (arch_out + dist * 0.24)
    + vec3<f32>(0.0, -down_drop, 0.0)
    + wave;
  return pivot + from_head_local(local_p, yaw, pitch, roll);
}

@compute @workgroup_size(256)
fn hair_step(
  @builtin(local_invocation_id) lid_v: vec3<u32>,
) {
  let lid = lid_v.x;
  if arrayLength(&HairGuideNodes) < TOTAL_NODES {
    return;
  }

  let params = HairUniform[0];
  let sim_t_now = frame.eye.w;
  let default_wind = vec3<f32>(f32({{WIND_X}}), 0.10, f32({{WIND_Z}}));
  let base_wind = select(default_wind, params.wind_grav.xyz, length(params.wind_grav.xyz) > 1e-4);
  let grav = select(-9.81, params.wind_grav.w, abs(params.wind_grav.w) > 1e-4);
  let damping = select(0.985, clamp(params.sim_cfg.y, 0.85, 0.998), params.sim_cfg.y > 0.0);
  let rest_stiff = select(1.0, clamp(params.sim_cfg.z, 0.0, 2.5), params.sim_cfg.z > 0.0);
  let friction = select(0.45, clamp(params.sim_cfg.w, 0.0, 1.0), params.sim_cfg.w > 0.0);
  let hair_thick = 0.0095;

  // Detect fresh buffer OR large timeline seek (e.g., still / contact-sheet jumping time).
  let prev_stamp = HairGuideNodes[0].prev.w;
  let prev_t = prev_stamp - 1.0;
  let need_init = prev_stamp <= 0.0 || abs(sim_t_now - prev_t) > 0.25 || sim_t_now < prev_t - 1e-4;

  // Frame 0: 140 warm-start XPBD substeps at dt = 1/120s (1.17s real physical settling!).
  // Live clip frames: 8 crisp substeps tracking exact frame_dt!
  let substeps = select(8u, 140u, need_init);
  let frame_dt = select(clamp(sim_t_now - prev_t, 0.002, 0.045), 140.0 / 120.0, need_init);
  let dt = frame_dt / f32(substeps);
  let dt2 = dt * dt;

  let piv0 = bust_head_pivot(sim_t_now);
  let yaw0 = bust_head_yaw(sim_t_now);
  let pit0 = bust_head_pitch(sim_t_now);
  let rol0 = bust_head_roll(sim_t_now);
  let br0 = bust_breath(sim_t_now);

  // 1. Load / Auto-Init + Complete Substep FTL/LRA/XPBD Integration per Strand!
  // Threads 0..95 (3 full 32-wide SIMD groups on M4) each own one complete 16-vertex guide strand
  // using 24 KB `sh_pos` + private `l_prev[16]` registers — ZERO inter-strand races, ZERO barrier stalls!
  if lid < NUM_STRANDS {
    let sid = lid;
    let base = sid * VERTS_PER_STRAND;
    let spec = guide_spec(sid);
    let seg_len = spec.length / f32(VERTS_PER_STRAND - 1u);
    var l_prev: array<vec3<f32>, 16>;

    for (var j = 0u; j < VERTS_PER_STRAND; j = j + 1u) {
      let idx = base + j;
      if need_init {
        var p0 = strand_init_pos(spec, j, piv0, yaw0, pit0, rol0);
        var pv0 = p0;
        if j > 0u {
          p0 = solve_hair_colliders(p0, &pv0, piv0, yaw0, pit0, rol0, br0, hair_thick, 0.0);
        }
        sh_pos[idx] = vec4<f32>(p0, seg_len);
        l_prev[j] = p0;
      } else {
        let nd = HairGuideNodes[idx];
        var p_load = nd.pos.xyz;
        if j == 0u {
          p_load = piv0 + from_head_local(spec.root_l, yaw0, pit0, rol0);
        }
        sh_pos[idx] = vec4<f32>(p_load, seg_len);
        l_prev[j] = nd.prev.xyz;
      }
    }

    for (var sub = 0u; sub < substeps; sub = sub + 1u) {
      let frac = f32(sub + 1u) / f32(substeps);
      let sub_t = select(mix(prev_t, sim_t_now, frac), sim_t_now, need_init);
      let sub_damp = select(damping, mix(0.955, 0.980, frac), need_init);
      // Ramp wind smoothly AFTER gravity seats locks onto scalp, cheeks, and shoulders!
      let wind_scale = select(1.0, h_sstep(0.32, 0.88, frac), need_init);

      let pivot = bust_head_pivot(sub_t);
      let yaw = bust_head_yaw(sub_t);
      let pitch = bust_head_pitch(sub_t);
      let roll = bust_head_roll(sub_t);
      let breath = bust_breath(sub_t);

      // Pin root directly to live head-transformed scalp position
      let root_w = pivot + from_head_local(spec.root_l, yaw, pitch, roll);
      sh_pos[base] = vec4<f32>(root_w, seg_len);
      l_prev[0] = root_w;

      // Predict step (Verlet + gravity + turbulent curl wind + collider pre-projection)
      let aero = select(select(0.88, 1.10, spec.zone == 0u), 0.48, spec.zone == 4u);
      for (var j = 1u; j < VERTS_PER_STRAND; j = j + 1u) {
        let idx = base + j;
        let p_cur = sh_pos[idx].xyz;
        var vel = (p_cur - l_prev[j]) * sub_damp;
        let max_v = max(7.5 * dt, 0.032);
        let vlen = length(vel);
        if vlen > max_v {
          vel = vel * (max_v / vlen);
        }
        l_prev[j] = p_cur;

        let s_tip = f32(j) / f32(VERTS_PER_STRAND - 1u);
        let w_vec = hair_turbulent_wind(p_cur, s_tip, spec.curl_phase, base_wind * wind_scale, sub_t);
        let acc = vec3<f32>(0.0, grav, 0.0) + w_vec * aero;
        var p_next = p_cur + vel + acc * dt2;
        p_next = solve_hair_colliders(p_next, &l_prev[j], pivot, yaw, pitch, roll, breath, hair_thick, friction);
        sh_pos[idx] = vec4<f32>(p_next, seg_len);
      }

      // Exact Follow-the-Leader (FTL) + LRA Tether + Local-Frame Root-Lift/Wave + Colliders (2 passes)!
      let n_w = h_unit_or(from_head_local(spec.normal_l, yaw, pitch, roll), vec3<f32>(0.0, 1.0, 0.0));
      let flow_w = h_unit_or(from_head_local(spec.flow_l, yaw, pitch, roll), vec3<f32>(0.0, -1.0, 0.0));
      let side_w = h_unit_or(cross(vec3<f32>(0.0, 1.0, 0.0), n_w + vec3<f32>(0.0, 0.0, 1e-4)), vec3<f32>(1.0, 0.0, 0.0));

      for (var pass_i = 0u; pass_i < 2u; pass_i = pass_i + 1u) {
        var parent_p = root_w;
        for (var j = 1u; j < VERTS_PER_STRAND; j = j + 1u) {
          let idx = base + j;
          let s_tip = f32(j) / f32(VERTS_PER_STRAND - 1u);
          var p = sh_pos[idx].xyz;

          // Local-frame rest-pose root-lift + soft natural S-wave bend compliance (silky downward gravity drape)!
          if pass_i == 0u {
            let root_arch = exp(-f32(j - 1u) * 0.92);
            let wave_ang = s_tip * 5.2 + spec.curl_phase;
            let rest_dir = h_unit_or(
              mix(vec3<f32>(0.0, -0.97, 0.0) + flow_w * 0.14, n_w * 0.36 + flow_w * 0.78 + vec3<f32>(0.0, -0.35, 0.0), root_arch)
                + side_w * (cos(wave_ang) * spec.curl_amp * 2.8 * (1.0 - root_arch)),
              vec3<f32>(0.0, -1.0, 0.0),
            );
            let p_target = parent_p + rest_dir * seg_len;
            let k_bend = clamp((0.28 * root_arch + 0.022 * (1.0 - s_tip)) * rest_stiff, 0.0, 0.40);
            p = mix(p, p_target, k_bend);
          }

          // Exact Follow-the-Leader (FTL) inextensible constraint (`alpha = 0.0`) with overdamped smooth settling!
          let d_seg = p - parent_p;
          let d_len = length(d_seg);
          let dir_seg = select(vec3<f32>(0.0, -1.0, 0.0), d_seg / d_len, d_len > 1e-6);
          p = parent_p + dir_seg * seg_len;

          // Smooth overdamped velocity relaxation eliminates high-frequency zig-zag ringing!
          if pass_i == 0u {
            l_prev[j] = mix(l_prev[j], p, 0.18);
          }

          // Long-Range Attachment (LRA) root tether (prevents any cumulative stretch!).
          let from_root = p - root_w;
          let dist_root = length(from_root);
          let max_root = f32(j) * seg_len * 1.005;
          if dist_root > max_root {
            p = root_w + from_root * (max_root / max(dist_root, 1e-6));
          }

          // Moving Head / Face / Cheek / Ear / Neck / Shoulder / Torso Colliders!
          p = solve_hair_colliders(p, &l_prev[j], pivot, yaw, pitch, roll, breath, hair_thick, friction);

          // Final inextensible re-project after collision so hair never stretches over shoulders!
          let d_post = p - parent_p;
          let l_post = length(d_post);
          if l_post > seg_len * 1.01 {
            p = parent_p + d_post * (seg_len / l_post);
          }

          sh_pos[idx] = vec4<f32>(p, seg_len);
          parent_p = p;
        }
      }
    }

    // Store private `l_prev` + simulation timestamp directly to HairGuideNodes
    for (var j = 0u; j < VERTS_PER_STRAND; j = j + 1u) {
      HairGuideNodes[base + j].prev = vec4<f32>(l_prev[j], sim_t_now + 1.0);
    }
  }
  workgroupBarrier();

  // 2. Parallel Smooth Strand Tangent + Root-to-Tip Self-Occlusion Proxy + Writeout (256 threads x 6 particles)!
  for (var s = 0u; s < 6u; s = s + 1u) {
    let k = lid + s * 256u;
    let sid = k / VERTS_PER_STRAND;
    let j = k % VERTS_PER_STRAND;
    let base = sid * VERTS_PER_STRAND;
    let spec = guide_spec(sid);
    let s_tip = f32(j) / f32(VERTS_PER_STRAND - 1u);

    let p = sh_pos[k].xyz;
    let p_up = sh_pos[base + select(j - 1u, 0u, j == 0u)].xyz;
    let p_dn = sh_pos[base + min(j + 1u, VERTS_PER_STRAND - 1u)].xyz;
    let tang = h_unit_or(p_dn - p_up, vec3<f32>(0.0, -1.0, 0.0));

    // Local self-occlusion proxy in [0.22, 1.0]:
    // Darker deep at roots, inside nape/underlayer, and close to neck/skull; brighter on outer sunlit waves!
    let p_loc = to_head_local(p - piv0, yaw0, pit0, rol0);
    let r_head = length((p_loc - vec3<f32>(0.0, 0.075, -0.012)) / vec3<f32>(0.105, 0.125, 0.120));
    let radial_open = h_sstep(0.96, 1.38, r_head);
    let root_ao = mix(0.38, 1.00, h_sstep(0.0, 0.42, s_tip));
    let zone_ao = select(select(1.0, 0.88, spec.zone == 3u), 0.54, spec.zone == 4u);
    let self_ao = clamp(root_ao * (0.48 + 0.52 * radial_open) * zone_ao, 0.22, 1.0);

    HairGuideNodes[k].pos = sh_pos[k];
    HairGuideNodes[k].tangent = vec4<f32>(tang, self_ao);
    HairGuideNodes[k].strand_info = vec4<f32>(s_tip, f32(sid), f32(spec.zone), spec.length);
  }
}
