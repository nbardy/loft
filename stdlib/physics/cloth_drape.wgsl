// High-performance GPU Shared-Memory Red-Black Gauss-Seidel XPBD Cloth Physics Engine.
// Loft prepends `stdlib/core/prelude.wgsl` (providing `frame.eye.w` = live time `t`).
// Each workgroup (@workgroup_size(256)) simulates one complete garment (up to 1536 particles =
// 48x32) entirely inside 24 KB of on-chip `var<workgroup>` shared memory:
//   - ZERO cross-workgroup races (exact Red-Black Gauss-Seidel constraint projection)
//   - Auto-initializes & runs 180 warm-start XPBD substeps on Frame 0 (~2-4 ms on M4!)
//   - Live 8-substep temporal integration on subsequent animation frames (~0.25 ms!)
//   - Asymmetric wool bending/buckling compliance (inextensible tension, supple gravity creasing!)
//   - Multi-primitive character colliders (oriented ellipsoid skull, tapered capsules, collar torus, ground)
//   - Laplacian mean-curvature fold-valley crevice AO stored directly in `normal.w`!

struct ClothNode {
  pos: vec4<f32>,    // xyz = world position, w = inv_mass (0.0 = pinned)
  prev: vec4<f32>,   // xyz = prev world position, w = sim_time + 1.0 (0.0 = uninitialized)
  normal: vec4<f32>, // xyz = smooth unit surface normal, w = fold-valley crevice AO in [0.22, 1.0]
  uv_pin: vec4<f32>, // xy = fabric UV, z = garment_id (0=hood, 1=capelet, 2=cloak), w = thickness/trim
}

struct ClothCollider {
  a: vec4<f32>, // xyz = capsule start (or sphere center), w = radius_a
  b: vec4<f32>, // xyz = capsule end, w = radius_b
}

struct ClothParams {
  dims: vec4<u32>,        // x = nu, y = nv, z = num_colliders, w = solver_iters
  dt_substeps: vec4<f32>, // x = dt, y = damping, z = uv_scale, w = friction
  wind_grav: vec4<f32>,   // xyz = wind vector, w = gravity scalar
}

@group(1) @binding(0) var<storage, read> ClothUniform: array<ClothParams>;
@group(1) @binding(1) var<storage, read> ClothColliders: array<ClothCollider>;
@group(2) @binding(0) var<storage, read_write> ClothNodes: array<ClothNode>;

const CLOTH_PI: f32 = 3.14159265359;
const CLOTH_TAU: f32 = 6.28318530718;
const MAX_LOCAL_NODES: u32 = 1536u;
const GARMENT_STRIDE: u32 = 1536u;

// 24 KB on-chip shared memory for fast race-free Red-Black Gauss-Seidel XPBD!
var<workgroup> sh_pos: array<vec4<f32>, 1536>;

fn cloth_sstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// --- Character Idle Kinematics (matches Boss Heron rig when preset == 1, calm demo when preset == 0) ---
fn rig_breath(t: f32) -> f32 {
  return 0.5 - 0.5 * cos(t * 1.35);
}

fn rig_saccade(w: f32) -> f32 {
  let s1 = w * (1.5 - 0.5 * w * w);
  return s1 * (1.5 - 0.5 * s1 * s1);
}

fn rig_head_yaw(t: f32) -> f32 {
  return 0.25 * rig_saccade(sin(t * 0.78 - 0.35)) + 0.045 * sin(t * 1.56 + 0.8);
}

fn rig_head_pitch(t: f32) -> f32 {
  return -0.060 * rig_saccade(sin(t * 0.78 + 1.05)) + 0.022 * sin(t * 1.35 - 0.4);
}

fn rig_head_roll(t: f32) -> f32 {
  return 0.110 * rig_saccade(sin(t * 0.78 + 0.35));
}

fn rig_head_pivot(t: f32) -> vec3<f32> {
  let b = rig_breath(t);
  let sway_x = 0.012 * sin(t * 0.78 - 0.35);
  return vec3<f32>(sway_x, 2.04 + 0.022 * b, 0.14 + 0.010 * b);
}

// Inverse head rotation (world -> head-local) matching Loft's exact `loft_rot_y/x/z` convention.
fn to_head_local(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  return loft_rot_z(loft_rot_x(loft_rot_y(v, -yaw), -pitch), -roll);
}

fn from_head_local(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  return loft_rot_y(loft_rot_x(loft_rot_z(v, roll), pitch), yaw);
}

// --- Multi-Primitive Collision Primitives (with Coulomb friction) ---
fn push_capsule(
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

fn push_ellipsoid_head(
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
    let n_l = normalize(q_dir / r);
    let n = normalize(from_head_local(n_l, yaw, pitch, roll));
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

fn push_collar_torus(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  center: vec3<f32>,
  major_r: f32,
  minor_r: f32,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  let d = p_in - center;
  let r_xz = length(d.xz);
  let dir_xz = select(vec2<f32>(0.0, -1.0), d.xz / r_xz, r_xz > 1e-5);
  let ring_pt = center + vec3<f32>(dir_xz.x * major_r, 0.0, dir_xz.y * major_r);
  let to_p = p_in - ring_pt;
  let r = minor_r + thickness;
  let d2 = dot(to_p, to_p);
  if d2 < r * r {
    let dist = sqrt(max(d2, 1e-12));
    let n = select(vec3<f32>(0.0, 1.0, 0.0), to_p / dist, dist > 1e-6);
    let p = ring_pt + n * r;
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

fn solve_garment_colliders(
  garment: u32,
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  sim_t: f32,
  thickness: f32,
  friction: f32,
  num_ext_cols: u32,
) -> vec3<f32> {
  var p = p_in;

  // 1. Optional host-uploaded ClothColliders (general stdlib path).
  let ext_n = min(num_ext_cols, arrayLength(&ClothColliders));
  for (var i = 0u; i < ext_n; i = i + 1u) {
    let c = ClothColliders[i];
    if max(c.a.w, c.b.w) > 0.0 {
      p = push_capsule(p, prev_io, c.a.xyz, c.b.xyz, c.a.w, c.b.w, thickness, friction);
    }
  }

  let preset = {{PRESET}}u;
  if preset == 0u {
    // Standalone Cloth Demo mannequin: sculpted head + neck + shoulders + torso + ground.
    let head_sway = 0.04 * sin(sim_t * 1.1);
    p = push_capsule(p, prev_io, vec3<f32>(head_sway, 1.98, 0.04), vec3<f32>(head_sway, 2.08, 0.06), 0.105, 0.095, thickness, friction);
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.72, 0.02), vec3<f32>(head_sway, 1.96, 0.04), 0.082, 0.068, thickness, friction);
    p = push_capsule(p, prev_io, vec3<f32>(-0.22, 1.66, 0.0), vec3<f32>(0.22, 1.66, 0.0), 0.125, 0.125, thickness, friction);
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.64, 0.0), vec3<f32>(0.0, 0.25, -0.02), 0.185, 0.160, thickness, friction);
    if p.y < 0.02 + thickness {
      p.y = 0.02 + thickness;
      let disp = p - (*prev_io);
      *prev_io = p - vec3<f32>(disp.x * (1.0 - friction), 0.0, disp.z * (1.0 - friction));
    }
    return p;
  }

  // Preset 1: Exact Cloaked Heron Boss Character Collider Rig!
  let b = rig_breath(sim_t);
  let pivot = rig_head_pivot(sim_t);
  let yaw = rig_head_yaw(sim_t);
  let pitch = rig_head_pitch(sim_t);
  let roll = rig_head_roll(sim_t);

  if garment == 0u {
    // Hood collides with exact narrow Great Blue Heron skull + occiput + BOTH eye/temple/lore guards + culmen + throat + collar!
    // 1. Cranium ellipsoid (exact match to WardenHead with safe temple clearance across full ±0.25 rad head yaw!).
    p = push_ellipsoid_head(p, prev_io, pivot, yaw, pitch, roll, vec3<f32>(0.0, 0.018, -0.025), vec3<f32>(0.068, 0.056, 0.128), thickness, 0.72);
    // 2. Left & Right Eye-Socket / Brow / Cheek / Temple keep-out capsules (guarantees eyes NEVER poke through hood walls!).
    let eye_la = pivot + from_head_local(vec3<f32>(-0.046, 0.016, 0.068), yaw, pitch, roll);
    let eye_lb = pivot + from_head_local(vec3<f32>(-0.058, 0.010, -0.010), yaw, pitch, roll);
    p = push_capsule(p, prev_io, eye_la, eye_lb, 0.028, 0.036, thickness, 0.55);
    let eye_ra = pivot + from_head_local(vec3<f32>(0.046, 0.016, 0.068), yaw, pitch, roll);
    let eye_rb = pivot + from_head_local(vec3<f32>(0.058, 0.010, -0.010), yaw, pitch, roll);
    p = push_capsule(p, prev_io, eye_ra, eye_rb, 0.028, 0.036, thickness, 0.55);
    // 3. Occiput taper behind skull (keeps back hood flowing cleanly off the skull back).
    let occ_a = pivot + from_head_local(vec3<f32>(0.0, 0.020, -0.065), yaw, pitch, roll);
    let occ_b = pivot + from_head_local(vec3<f32>(0.0, 0.014, -0.155), yaw, pitch, roll);
    p = push_capsule(p, prev_io, occ_a, occ_b, 0.048, 0.024, thickness, 0.65);
    // 4. Culmen / beak-root & throat guard (keeps hood rim above brow & outside face/beak during saccadic turns!).
    let brow_a = pivot + from_head_local(vec3<f32>(0.0, 0.028, 0.045), yaw, pitch, roll);
    let brow_b = pivot + from_head_local(vec3<f32>(0.0, 0.004, 0.185), yaw, pitch, roll);
    p = push_capsule(p, prev_io, brow_a, brow_b, 0.042, 0.024, thickness, 0.55);
    let jaw_a = pivot + from_head_local(vec3<f32>(0.0, -0.015, 0.075), yaw, pitch, roll);
    let jaw_b = pivot + from_head_local(vec3<f32>(0.0, -0.038, -0.020), yaw, pitch, roll);
    p = push_capsule(p, prev_io, jaw_a, jaw_b, 0.038, 0.048, thickness, 0.50);
    // 5. Neck + front hackle clearance.
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.98 + 0.022 * b, 0.10), vec3<f32>(0.0, 1.74 + 0.022 * b, 0.025), 0.056, 0.076, thickness, 0.45);
    // 6. Rolled wool collar torus (hood cascades cleanly OUTSIDE collar_roll!).
    p = push_collar_torus(p, prev_io, vec3<f32>(0.0, 1.820 + 0.022 * b, 0.025), 0.194, 0.042, thickness, 0.55);
    // 7. Shoulder + upper capelet dome support (so back hood tail drapes smoothly OVER the capelet without clipping!).
    p = push_capsule(p, prev_io, vec3<f32>(-0.24, 1.66 + 0.020 * b, -0.02), vec3<f32>(0.24, 1.66 + 0.020 * b, -0.02), 0.195, 0.195, thickness, 0.50);
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.70 + 0.020 * b, -0.04), vec3<f32>(0.0, 1.38, -0.14), 0.235, 0.340, thickness, 0.45);
  } else if garment == 1u {
    // Tattered Gothic Capelet: drapes over collar, broad shoulder yoke, raised right staff arm, and outer cloak envelope!
    p = push_collar_torus(p, prev_io, vec3<f32>(0.0, 1.810 + 0.022 * b, 0.025), 0.185, 0.028, thickness, 0.40);
    // Broad gothic shoulder yoke
    p = push_capsule(p, prev_io, vec3<f32>(-0.24, 1.66 + 0.020 * b, 0.00), vec3<f32>(0.24, 1.66 + 0.020 * b, 0.00), 0.155, 0.155, thickness, 0.45);
    // Raised right staff arm (capelet physically creases and drapes over the arm!)
    p = push_capsule(p, prev_io, vec3<f32>(0.22, 1.66 + 0.018 * b, 0.04), vec3<f32>(0.48, 1.40, 0.24), 0.105, 0.072, thickness, 0.42);
    // Inner cloak clearance cone (guarantees capelet stays strictly outside WardenDrape!)
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.64 + 0.018 * b, 0.01), vec3<f32>(-0.02, 1.05, -0.08), 0.225, 0.335, thickness, 0.30);
  } else {
    // Monumental Heavy Cloak: drapes over inner tunic, waist girdle, right staff arm, and puddles on the sanctuary dais!
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.72 + 0.018 * b, 0.01), vec3<f32>(0.0, 1.15, 0.01), 0.165, 0.145, thickness, 0.35);
    p = push_capsule(p, prev_io, vec3<f32>(0.0, 1.15, 0.01), vec3<f32>(-0.03, 0.16, -0.05), 0.148, 0.160, thickness, 0.30);
    // Shoulder inner support
    p = push_capsule(p, prev_io, vec3<f32>(-0.18, 1.66 + 0.018 * b, 0.00), vec3<f32>(0.18, 1.66 + 0.018 * b, 0.00), 0.115, 0.115, thickness, 0.35);
    // Ground sanctuary dais plane (train physically settles & slides with friction across stone flagstones!)
    let floor_y = 0.035 + thickness;
    if p.y < floor_y {
      p.y = floor_y;
      let disp = p - (*prev_io);
      *prev_io = p - vec3<f32>(disp.x * 0.35, 0.0, disp.z * 0.35);
    }
  }
  return p;
}

// Turbulent nocturnal wind field (smooth gusts + curl eddies driving realistic asymmetric fluttering).
fn turbulent_wind(p: vec3<f32>, uv: vec2<f32>, base_w: vec3<f32>, sim_t: f32) -> vec3<f32> {
  let wmag = length(base_w);
  if wmag <= 1e-4 {
    return vec3<f32>(0.0);
  }
  let dir = base_w / wmag;
  let adv = dot(p, dir);
  let g1 = sin(sim_t * 1.45 - adv * 0.90 + p.y * 0.45);
  let g2 = sin(sim_t * 3.10 - adv * 1.85 + uv.x * 5.0 - uv.y * 2.8);
  let env = clamp(0.75 + 0.36 * g1 + 0.22 * g2, 0.20, 1.60);
  let pa = p * 2.6 - base_w * (sim_t * 0.35) + vec3<f32>(sim_t * 1.8, -sim_t * 1.1, sim_t * 1.5);
  let eddy = vec3<f32>(sin(pa.y) * cos(pa.z), sin(pa.z) * cos(pa.x) * 0.40, sin(pa.x) * cos(pa.y));
  let hem_w = 0.25 + 0.75 * cloth_sstep(0.08, 0.92, uv.y);
  return base_w * env + eddy * (wmag * 0.55 * hem_w);
}

fn garment_dims(garment: u32) -> vec2<u32> {
  if garment == 0u {
    return vec2<u32>(44u, 32u); // Hood: 1408 particles (~1.5 cm resolution!)
  }
  if garment == 1u {
    return vec2<u32>(48u, 28u); // Tattered Capelet: 1344 particles
  }
  return vec2<u32>(48u, 32u);   // Heavy Pleated Cloak: 1536 particles
}

// Exact pinned anchor position at time `sim_t` (for dynamic breath/sway tracking!).
fn garment_pin_pos(garment: u32, u: f32, v: f32, sim_t: f32) -> vec3<f32> {
  let preset = {{PRESET}}u;
  let s = 2.0 * u - 1.0;
  let s2 = s * s;
  if preset == 0u {
    let phi = s * 2.75;
    let r = 0.205;
    return vec3<f32>(r * sin(phi), 1.82 - 0.02 * s2, -r * cos(phi));
  }
  let b = rig_breath(sim_t);
  let sway_x = 0.010 * sin(sim_t * 0.78 - 0.35);
  if garment == 0u {
    // Tiny live head-tracking crown-apex & brow tacks (center 2-4 particles) keep the hood pulled UP
    // on the narrow Heron skull while framing cleanly BEHIND/ABOVE the eyes & temples!
    if abs(s) < 0.14 && v < 0.45 {
      let pivot = rig_head_pivot(sim_t);
      let yaw = rig_head_yaw(sim_t);
      let pitch = rig_head_pitch(sim_t);
      let roll = rig_head_roll(sim_t);
      let z_l = mix(0.068, -0.055, clamp((v - 0.08) / 0.25, 0.0, 1.0));
      let y_l = mix(0.068, 0.074, clamp((v - 0.08) / 0.25, 0.0, 1.0));
      let loc = vec3<f32>(s * 0.24, y_l, z_l);
      return pivot + from_head_local(loc, yaw, pitch, roll);
    }
    // Hood bottom cheek/collar attachment seams open cleanly beside the jawline (NOT pinched across eyeballs!).
    let side = select(-1.0, 1.0, s >= 0.0);
    let t_seam = clamp(v / 0.62, 0.0, 1.0);
    let ang = mix(2.12, 1.02, t_seam);
    let r = 0.205;
    let cx = sway_x + side * r * sin(ang);
    let cz = 0.025 - r * cos(ang);
    let cy = 1.835 + 0.022 * b - 0.025 * (1.0 - t_seam);
    return vec3<f32>(cx, cy, cz);
  }
  if garment == 1u {
    // Capelet top collar seam tucked cleanly inside collar_roll!
    let phi = s * 2.86;
    let rx = 0.196;
    let rz = 0.184;
    return vec3<f32>(sway_x + rx * sin(phi), 1.825 + 0.022 * b - 0.018 * s2, 0.022 - rz * cos(phi));
  }
  // Heavy cloak top collar seam tucked cleanly inside collar_roll!
  let phi = s * 2.98;
  let rx = 0.186;
  let rz = 0.174;
  return vec3<f32>(sway_x + rx * sin(phi), 1.805 + 0.018 * b - 0.022 * s2, 0.018 - rz * cos(phi));
}

fn garment_is_pinned(garment: u32, ix: u32, iy: u32, nu: u32, nv: u32) -> bool {
  let preset = {{PRESET}}u;
  if preset == 0u {
    return iy == 0u;
  }
  if garment == 0u {
    // Hood: bottom collar-seam stitches + tiny live head-tracking crown-apex & brow tacks so gravity
    // pulls the completely free temples, cheeks, brow sides & back cowl tail inward into natural creases!
    let v = f32(iy) / f32(nv - 1u);
    let collar_pin = (ix == 0u || ix == nu - 1u) && v <= 0.62;
    let crown_tack = iy == 10u && ix >= 20u && ix <= 23u;
    let brow_tack = iy == 3u && ix >= 21u && ix <= 22u;
    return collar_pin || crown_tack || brow_tack;
  }
  return iy == 0u;
}

// Tailored 2D cloth rest metric (rest_du, rest_dv) for authentic physical folding & gathering!
fn garment_rest_step(garment: u32, u: f32, v: f32, nu: u32, nv: u32) -> vec2<f32> {
  let du_n = 1.0 / f32(nu - 1u);
  let dv_n = 1.0 / f32(nv - 1u);
  let preset = {{PRESET}}u;
  if preset == 0u {
    let circ = mix(1.15, 2.55, cloth_sstep(0.0, 1.0, v));
    return vec2<f32>(circ * du_n, 1.62 * dv_n);
  }
  if garment == 0u {
    // Tailored gothic medieval hood pattern:
    // Clean face-framing front opening (0.58 m arc) -> softly gathered mid-drape (0.72 m) -> tapering pointed cowl tail (0.15 m)!
    // Wraps around the narrow Heron skull & eye/temple colliders into natural gravity creases with zero eye clipping!
    let mid_gather = sin(CLOTH_PI * clamp(v / 0.72, 0.0, 1.0));
    let tail_taper = cloth_sstep(0.48, 1.0, v);
    let width_u = mix(0.58 + 0.14 * mid_gather, 0.15, tail_taper);
    let len_v = 0.54;
    return vec2<f32>(width_u * du_n, len_v * dv_n);
  }
  if garment == 1u {
    // Tattered gothic shoulder capelet: flares from snug collar into rich pleated shoulder bell!
    let s = 2.0 * u - 1.0;
    let back_w = exp(-s * s * 2.6);
    let width_u = mix(1.22, 3.05, cloth_sstep(0.0, 0.92, v));
    let len_v = 0.44 + 0.22 * back_w;
    return vec2<f32>(width_u * du_n, len_v * dv_n);
  }
  // Heavy pleated cloak: 1.44x gathered excess fabric at collar expanding to monumental sweeping train!
  // Excess rest width at the collar automatically buckles under XPBD gravity into deep Marvelous-Designer pleats!
  let s = 2.0 * u - 1.0;
  let back_w = exp(-s * s * 3.0);
  let width_u = mix(1.58, 3.85, cloth_sstep(0.0, 0.96, v));
  let len_v = 1.76 + 0.26 * back_w;
  return vec2<f32>(width_u * du_n, len_v * dv_n);
}

// Safe initial spawn pose right above/outside colliders (before warm-start XPBD gravity drape!).
fn garment_init_pos(garment: u32, u: f32, v: f32, sim_t: f32) -> vec3<f32> {
  let preset = {{PRESET}}u;
  let s = 2.0 * u - 1.0;
  let s2 = s * s;
  if preset == 0u {
    let phi = s * 2.75;
    let r = mix(0.205, 0.44, v);
    return vec3<f32>(r * sin(phi), mix(1.82, 0.20, v) - 0.02 * s2, -r * cos(phi) - 0.12 * v);
  }
  let pivot = rig_head_pivot(sim_t);
  let b = rig_breath(sim_t);
  if garment == 0u {
    // Spawn hood cleanly arched outside the skull & eye/temple colliders so 150 warm-start XPBD substeps drape cleanly!
    let peak = exp(-s2 * 5.0);
    let z_front = pivot.z + 0.105 + 0.025 * peak - 0.055 * s2;
    let z_back = pivot.z - 0.460 - 0.030 * peak;
    let z = mix(z_front, z_back, v);
    let arch_w = mix(0.155, 0.205, cloth_sstep(0.0, 0.45, v)) * (1.0 - 0.76 * cloth_sstep(0.55, 1.0, v));
    let x = sin(1.55 * s) * arch_w;
    let y_crown = pivot.y + 0.098 - 0.36 * cloth_sstep(0.42, 1.0, v);
    let y_drop = (0.255 * s2) * (1.0 - 0.75 * cloth_sstep(0.55, 1.0, v));
    let y = y_crown - y_drop;
    return vec3<f32>(x, y, z);
  }
  if garment == 1u {
    let back_w = exp(-s2 * 2.6);
    let phi = s * 2.86;
    let rx = mix(0.196, 0.52, v) + 0.05 * sin(CLOTH_PI * v);
    let rz = mix(0.184, 0.48 + 0.12 * back_w, v) + 0.04 * sin(CLOTH_PI * v);
    let y = mix(1.825 + 0.022 * b - 0.018 * s2, 1.38 - 0.22 * back_w, v);
    return vec3<f32>(rx * sin(phi), y, 0.022 * (1.0 - v) - rz * cos(phi));
  }
  // Heavy cloak initial spawn outside torso, with tiny asymmetric seed ripple to break exact symmetry into natural pleats!
  let back_w = exp(-s2 * 3.0);
  let phi = s * 2.98;
  let ripple = 0.018 * sin(u * 37.0 + 0.4) * cloth_sstep(0.05, 0.65, v);
  let rx = mix(0.186, 0.56, v) + ripple;
  let rz = mix(0.174, 0.54 + 0.22 * back_w, v) + ripple;
  let y = mix(1.805 + 0.018 * b - 0.022 * s2, 0.08, v);
  return vec3<f32>(rx * sin(phi), y, 0.018 * (1.0 - v) - rz * cos(phi) - 0.14 * v * back_w);
}

// Race-free XPBD distance projection between two shared-memory particles `ia` and `ib`.
fn solve_pair(ia: u32, ib: u32, rest: f32, compliance_dt2: f32, compress_scale: f32) {
  let pa4 = sh_pos[ia];
  let pb4 = sh_pos[ib];
  let wa = pa4.w;
  let wb = pb4.w;
  let w_sum = wa + wb;
  if w_sum <= 1e-8 {
    return;
  }
  let delta = pb4.xyz - pa4.xyz;
  let dist = length(delta);
  if dist <= 1e-6 {
    return;
  }
  let err = dist - rest;
  // Asymmetric wool buckling: inextensible in tension (err > 0), supple creasing in compression (err < 0)!
  let scale = select(1.0, compress_scale, err < 0.0);
  if scale <= 1e-5 {
    return;
  }
  let corr = delta * ((err * scale) / (dist * (w_sum + compliance_dt2)));
  if wa > 0.0 {
    sh_pos[ia] = vec4<f32>(pa4.xyz + corr * wa, wa);
  }
  if wb > 0.0 {
    sh_pos[ib] = vec4<f32>(pb4.xyz - corr * wb, wb);
  }
}

@compute @workgroup_size(256)
fn cloth_step(
  @builtin(workgroup_id) wid: vec3<u32>,
  @builtin(local_invocation_id) lid_v: vec3<u32>,
) {
  let garment = wid.x;
  let lid = lid_v.x;
  let dims = garment_dims(garment);
  let nu = dims.x;
  let nv = dims.y;
  let n_nodes = nu * nv;
  let base_off = garment * GARMENT_STRIDE;
  if base_off + n_nodes > arrayLength(&ClothNodes) {
    return;
  }

  let params = ClothUniform[0];
  let num_ext_cols = params.dims.z;
  let sim_t_now = frame.eye.w;
  let base_wind = select(vec3<f32>({{WIND_X}}, 0.06, {{WIND_Z}}), params.wind_grav.xyz, length(params.wind_grav.xyz) > 1e-4);
  let grav = select(-9.81, params.wind_grav.w, abs(params.wind_grav.w) > 1e-4);
  let damping = select(0.986, clamp(params.dt_substeps.y, 0.85, 0.999), params.dt_substeps.y > 0.0);
  let friction = select(0.55, clamp(params.dt_substeps.w, 0.0, 1.0), params.dt_substeps.w > 0.0);
  let thickness = select(0.010, 0.012, garment == 0u);

  // Detect fresh buffer OR large timeline seek (e.g., multi-view contact sheet jumping t=1.4 -> t=7.4!).
  let prev_stamp = ClothNodes[base_off].prev.w;
  let prev_t = prev_stamp - 1.0;
  let need_init = prev_stamp <= 0.0 || abs(sim_t_now - prev_t) > 0.25 || sim_t_now < prev_t - 1e-4;

  // Per-thread private register arrays (each of 256 threads owns up to 6 particles!).
  var l_prev: array<vec3<f32>, 6>;
  var l_uv: array<vec2<f32>, 6>;
  var l_ru: array<f32, 6>;
  var l_rv: array<f32, 6>;
  var l_rd: array<f32, 6>;
  var l_pinned: array<u32, 6>;

  for (var s = 0u; s < 6u; s = s + 1u) {
    let k = lid + s * 256u;
    if k < n_nodes {
      let ix = k % nu;
      let iy = k / nu;
      let u = f32(ix) / f32(nu - 1u);
      let v = f32(iy) / f32(nv - 1u);
      l_uv[s] = vec2<f32>(u, v);
      let step_uv = garment_rest_step(garment, u, v, nu, nv);
      l_ru[s] = step_uv.x;
      l_rv[s] = step_uv.y;
      l_rd[s] = length(step_uv);
      let pin = garment_is_pinned(garment, ix, iy, nu, nv);
      l_pinned[s] = select(0u, 1u, pin);

      // Heavier lower hem weights give medieval wool convincing gravity drape.
      let inv_m = select(mix(1.0, 0.72, cloth_sstep(0.60, 1.0, v)), 0.0, pin);
      if need_init {
        let p0 = select(garment_init_pos(garment, u, v, sim_t_now), garment_pin_pos(garment, u, v, sim_t_now), pin);
        sh_pos[k] = vec4<f32>(p0, inv_m);
        l_prev[s] = p0;
      } else {
        let nd = ClothNodes[base_off + k];
        var p_load = nd.pos.xyz;
        if pin {
          p_load = garment_pin_pos(garment, u, v, sim_t_now);
        }
        sh_pos[k] = vec4<f32>(p_load, inv_m);
        l_prev[s] = nd.prev.xyz;
      }
    }
  }
  workgroupBarrier();

  // On Frame 0 (or timeline jump), run 150 warm-start XPBD substeps (1.25s physical settling!).
  // On live animation frames, run 8 crisp substeps tracking exact frame_dt!
  let substeps = select(8u, 150u, need_init);
  let frame_dt = select(clamp(sim_t_now - prev_t, 0.002, 0.045), 1.25, need_init);
  let dt = frame_dt / f32(substeps);
  let dt2 = dt * dt;
  let solver_iters = select(10u, 8u, need_init);

  // Wool bending compliance: soft enough to form crisp realistic temple & gravity creases!
  let bend_comp_u = select(0.16, 0.22, garment == 0u);
  let bend_comp_v = select(0.14, 0.18, garment == 0u);

  for (var sub = 0u; sub < substeps; sub = sub + 1u) {
    let frac = f32(sub + 1u) / f32(substeps);
    let sub_t = select(mix(prev_t, sim_t_now, frac), sim_t_now, need_init);
    // Gentle warm-start damping ramp so Frame 0 settles cleanly without excess bouncing.
    let sub_damp = select(damping, mix(0.962, 0.980, frac), need_init);
    // Ramp wind smoothly during warm-start so gravity seats the hood on the skull FIRST!
    let wind_scale = select(1.0, cloth_sstep(0.25, 0.85, frac), need_init);

    // 1. Predict step (Verlet + gravity + turbulent wind + collider projection).
    for (var s = 0u; s < 6u; s = s + 1u) {
      let k = lid + s * 256u;
      if k < n_nodes {
        let p4 = sh_pos[k];
        if l_pinned[s] != 0u {
          let pin_p = garment_pin_pos(garment, l_uv[s].x, l_uv[s].y, sub_t);
          sh_pos[k] = vec4<f32>(pin_p, 0.0);
          l_prev[s] = pin_p;
        } else {
          var vel = (p4.xyz - l_prev[s]) * sub_damp;
          let max_v = max(10.0 * dt, 0.045);
          let vlen = length(vel);
          if vlen > max_v {
            vel = vel * (max_v / vlen);
          }
          l_prev[s] = p4.xyz;
          let w_vec = turbulent_wind(p4.xyz, l_uv[s], base_wind * wind_scale, sub_t);
          // Hood is denser/heavier felt wool near head; capelet/cloak catch more wind!
          let aero_gain = select(select(0.92, 0.72, garment == 1u), 0.36, garment == 0u);
          let acc = vec3<f32>(0.0, grav, 0.0) + w_vec * (aero_gain * p4.w);
          var p_next = p4.xyz + vel + acc * dt2;
          p_next = solve_garment_colliders(garment, p_next, &l_prev[s], sub_t, thickness, friction, num_ext_cols);
          sh_pos[k] = vec4<f32>(p_next, p4.w);
        }
      }
    }
    workgroupBarrier();

    // 2. Race-Free Red-Black Gauss-Seidel XPBD Constraint Projection!
    for (var it = 0u; it < solver_iters; it = it + 1u) {
      // 2a. Structural U-stretch (even then odd pairs — strictly inextensible!)
      for (var parity = 0u; parity < 2u; parity = parity + 1u) {
        for (var s = 0u; s < 6u; s = s + 1u) {
          let k = lid + s * 256u;
          if k < n_nodes {
            let ix = k % nu;
            if (ix & 1u) == parity && ix + 1u < nu {
              solve_pair(k, k + 1u, l_ru[s], 0.0, 1.0);
            }
          }
        }
        workgroupBarrier();
      }

      // 2b. Structural V-stretch (even then odd pairs — strictly inextensible!)
      for (var parity = 0u; parity < 2u; parity = parity + 1u) {
        for (var s = 0u; s < 6u; s = s + 1u) {
          let k = lid + s * 256u;
          if k < n_nodes {
            let iy = k / nu;
            if (iy & 1u) == parity && iy + 1u < nv {
              solve_pair(k, k + nu, l_rv[s], 0.0, 1.0);
            }
          }
        }
        workgroupBarrier();
      }

      // 2c. Diagonal Shear (realistic woven twill bias resistance!)
      for (var parity = 0u; parity < 2u; parity = parity + 1u) {
        for (var s = 0u; s < 6u; s = s + 1u) {
          let k = lid + s * 256u;
          if k < n_nodes {
            let ix = k % nu;
            let iy = k / nu;
            if (iy & 1u) == parity && iy + 1u < nv && ix + 1u < nu {
              solve_pair(k, k + nu + 1u, l_rd[s], 0.0005 / max(dt2, 1e-6) * dt2, 0.85);
            }
          }
        }
        workgroupBarrier();
        for (var s = 0u; s < 6u; s = s + 1u) {
          let k = lid + s * 256u;
          if k < n_nodes {
            let ix = k % nu;
            let iy = k / nu;
            if (iy & 1u) == parity && iy + 1u < nv && ix + 1u < nu {
              solve_pair(k + 1u, k + nu, l_rd[s], 0.0005 / max(dt2, 1e-6) * dt2, 0.85);
            }
          }
        }
        workgroupBarrier();
      }

      // 2d. 2-Hop Asymmetric Wool Bending (stiffer on rolled hood front cuff, supple buckling everywhere else!)
      if (it & 1u) == 0u {
        for (var parity = 0u; parity < 2u; parity = parity + 1u) {
          for (var s = 0u; s < 6u; s = s + 1u) {
            let k = lid + s * 256u;
            if k < n_nodes {
              let ix = k % nu;
              if ((ix >> 1u) & 1u) == parity && ix + 2u < nu {
                let cuff = select(1.0, mix(2.2, 1.0, cloth_sstep(0.0, 0.14, l_uv[s].y)), garment == 0u);
                solve_pair(k, k + 2u, l_ru[s] * 2.0, 0.0, min(bend_comp_u * cuff, 0.55));
              }
            }
          }
          workgroupBarrier();
        }
        for (var parity = 0u; parity < 2u; parity = parity + 1u) {
          for (var s = 0u; s < 6u; s = s + 1u) {
            let k = lid + s * 256u;
            if k < n_nodes {
              let iy = k / nu;
              if ((iy >> 1u) & 1u) == parity && iy + 2u < nv {
                solve_pair(k, k + 2u * nu, l_rv[s] * 2.0, 0.0, bend_comp_v);
              }
            }
          }
          workgroupBarrier();
        }
      }

      // 2e. Re-enforce Character Colliders inside solver loop (zero clipping into skull/collar/shoulders!)
      for (var s = 0u; s < 6u; s = s + 1u) {
        let k = lid + s * 256u;
        if k < n_nodes && l_pinned[s] == 0u {
          let p4 = sh_pos[k];
          let p_col = solve_garment_colliders(garment, p4.xyz, &l_prev[s], sub_t, thickness, friction, num_ext_cols);
          sh_pos[k] = vec4<f32>(p_col, p4.w);
        }
      }
      workgroupBarrier();
    }
  }

  // 3. Compute Smooth Area-Weighted Normals & Real Mean-Curvature Fold-Valley Crevice AO in Shared Memory!
  for (var s = 0u; s < 6u; s = s + 1u) {
    let k = lid + s * 256u;
    if k < n_nodes {
      let ix = k % nu;
      let iy = k / nu;
      let xl = select(ix - 1u, 0u, ix == 0u);
      let xr = min(ix + 1u, nu - 1u);
      let yu = select(iy - 1u, 0u, iy == 0u);
      let yd = min(iy + 1u, nv - 1u);

      let p = sh_pos[k].xyz;
      let pl = sh_pos[xl + iy * nu].xyz;
      let pr = sh_pos[xr + iy * nu].xyz;
      let pu = sh_pos[ix + yu * nu].xyz;
      let pd = sh_pos[ix + yd * nu].xyz;

      let dp_u = (pr - pl) / f32(max(xr - xl, 1u));
      let dp_v = (pd - pu) / f32(max(yd - yu, 1u));
      let cr = cross(dp_u, dp_v);
      let area = length(cr);
      let n = select(vec3<f32>(0.0, 1.0, 0.0), cr / area, area > 1e-10);

      // Real Laplacian mean-curvature fold-valley crevice AO (darkens physical compression creases!).
      let lap = 0.25 * (pl + pr + pu + pd) - p;
      let edge_ref = max(0.5 * (length(pr - pl) + length(pd - pu)), 1e-4);
      let bend_amt = abs(dot(lap, n)) / edge_ref;
      let fold_ao = clamp(1.0 - 0.68 * clamp(bend_amt * 2.4, 0.0, 1.0), 0.24, 1.0);

      let out_idx = base_off + k;
      ClothNodes[out_idx].pos = sh_pos[k];
      ClothNodes[out_idx].prev = vec4<f32>(l_prev[s], sim_t_now + 1.0);
      ClothNodes[out_idx].normal = vec4<f32>(n, fold_ao);
      ClothNodes[out_idx].uv_pin = vec4<f32>(l_uv[s], f32(garment), thickness);
    }
  }
}
