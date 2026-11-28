// Multi-Workgroup GPU Shared-Memory Follow-the-Leader (FTL) + XPBD Full-Body Cave-Creature Fur Solver.
// Loft prepends `stdlib/core/prelude.wgsl` (providing `frame.eye.w` = live time `t` and `loft_rot_x/y/z`).
// Dispatched with `[2, 1, 1]` workgroups x `@workgroup_size(128)`:
//   - 2 workgroups x 128 guide tufts x 12 vertices = 256 simulated guide tufts / 3,072 particles total!
//   - Each workgroup simulates 128 guides x 12 vertices = 1,536 particles in 24 KB on-chip `var<workgroup>`
//     shared memory (`1536 * 16B = 24,576 B`, strictly < 32 KB Metal threadgroup limit!).
//   - 6 anatomical full-body zones tightly synced to the ~1.55m SKINNY, HUNCHED, SPINDLY `CaveGolem`:
//       * Workgroup 0 (128 guides):
//           Zone 0 (32): Lank wet cranium hair, overhanging brow strands, cheek wisps & stringy pointed-chin beard
//           Zone 1 (52): Heavy stringy dorsal C-arch spine mane & matted narrow shoulder-blade tufts (high moss!)
//           Zone 2 (44): Gaunt ribcage, narrow chest & pinched-waist side pelt
//       * Workgroup 1 (128 guides):
//           Zone 3 (56): Long skinny upper arms, knobby stone elbows & hanging spindly forearm fringes!
//           Zone 4 (36): Lower C-arch spine, gaunt flanks & crouched narrow hips
//           Zone 5 (36): Thin bowed thighs, knobby knees & skinny upper shins above splayed rocky toes
//   - Frame-0 auto-init + 120 warm-start XPBD substeps (`dt = 1/120s`, cavern draft ramped after gravity drape)
//   - 8 live substeps/frame in `loft clip` with automatic timeline-seek reset (`abs(sim_t - prev_t) > 0.25`)
//   - Tight skinny colliders (`0.036-0.095m` limb/spine radii) so lank shaggy hair clings to gaunt bones!

struct FurGuideNode {
  pos: vec4<f32>,       // xyz = world position, w = segment rest length
  prev: vec4<f32>,      // xyz = previous world position, w = sim_time + 1.0 (0.0 = uninitialized)
  tangent: vec4<f32>,   // xyz = smooth unit root->tip tangent, w = self-occlusion AO in [0.20, 1.0]
  tuft_info: vec4<f32>, // x = s in [0, 1], y = global guide id (0..255), z = body_zone (0..5), w = moss_weight [0, 1]
}

struct FurParams {
  dims: vec4<u32>,      // x = num_guides (256), y = verts_per_guide (12), z = children_per_guide (36), w = substeps
  sim_cfg: vec4<f32>,   // x = dt, y = damping, z = curl_stiffness, w = friction
  wind_grav: vec4<f32>, // xyz = base wind vector, w = gravity scalar
}

@group(1) @binding(0) var<storage, read> FurUniform: array<FurParams>;
@group(2) @binding(0) var<storage, read_write> FurGuideNodes: array<FurGuideNode>;

const FUR_PI: f32 = 3.14159265359;
const FUR_TAU: f32 = 6.28318530718;
const GUIDES_PER_WG: u32 = 128u;
const VERTS_PER_GUIDE: u32 = 12u;
const NODES_PER_WG: u32 = 1536u;
const TOTAL_GUIDES: u32 = 256u;
const TOTAL_NODES: u32 = 3072u;

// 24 KB on-chip shared memory per workgroup (`1536 * 16B = 24,576 B`, strictly < 32 KB Metal limit!).
var<workgroup> sh_pos: array<vec4<f32>, 1536>;

fn f_sstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(e1 - e0, 1e-6), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn f_hash(n: u32) -> f32 {
  var x = n * 747796405u + 2891336453u;
  x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
  x = (x >> 22u) ^ x;
  return f32(x & 0x00ffffffu) / 16777216.0;
}

fn f_unit_or(v: vec3<f32>, fb: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v, v);
  return select(fb, v * inverseSqrt(max(l2, 1e-20)), l2 > 1e-12);
}

// --- Synchronized Spindly Cave-Creature Kinematics (exact match to `scenes/hairy_golem.loft`!) ---
fn golem_breath(t: f32) -> f32 {
  return 0.5 - 0.5 * cos(t * 1.15);
}

fn golem_heave(t: f32) -> vec3<f32> {
  let b = golem_breath(t);
  return vec3<f32>(0.0, 0.018 * b, 0.012 * b);
}

fn golem_head_yaw(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return 0.28 * sin(t * 0.52 - 0.35) + 0.055 * sin(t * 1.18 + 0.60);
}

fn golem_head_pitch(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return -0.055 * sin(t * 0.44 + 0.80) + 0.022 * sin(t * 1.05);
}

fn golem_head_roll(t: f32) -> f32 {
  let preset = {{PRESET}}u;
  if preset == 1u {
    return 0.0;
  }
  return 0.085 * sin(t * 0.48 + 0.40);
}

fn golem_head_pivot(t: f32) -> vec3<f32> {
  let hv = golem_heave(t);
  return vec3<f32>(0.0, 1.24 + hv.y * 1.10, 0.28 + hv.z);
}

// Exact Loft evaluator head-local transforms matching `move(-pivot) |> rot_y(-yaw) |> rot_x(-pitch) |> rot_z(-roll)`.
fn to_golem_head(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  let r1 = loft_rot_y(v, -yaw);
  let r2 = loft_rot_x(r1, -pitch);
  return loft_rot_z(r2, -roll);
}

fn from_golem_head(v: vec3<f32>, yaw: f32, pitch: f32, roll: f32) -> vec3<f32> {
  let r1 = loft_rot_z(v, roll);
  let r2 = loft_rot_x(r1, pitch);
  return loft_rot_y(r2, yaw);
}

// Quadratic Bezier helper matching the sharp hunched C-arch spine of `CaveGolem`!
fn quad_bez(a: vec3<f32>, b: vec3<f32>, c: vec3<f32>, u: f32) -> vec3<f32> {
  let om = 1.0 - u;
  return a * (om * om) + b * (2.0 * om * u) + c * (u * u);
}

fn ellip_pt(center: vec3<f32>, radii: vec3<f32>, dir_in: vec3<f32>) -> vec3<f32> {
  let dir = f_unit_or(dir_in, vec3<f32>(0.0, 1.0, 0.0));
  return center + dir * radii;
}

fn ellip_norm(p: vec3<f32>, center: vec3<f32>, radii: vec3<f32>) -> vec3<f32> {
  return f_unit_or((p - center) / (radii * radii), vec3<f32>(0.0, 1.0, 0.0));
}

// --- 6-Zone Anatomical Spindly Cave-Creature Fur Guide Descriptor ---
struct FurGuideSpec {
  root_l: vec3<f32>,   // Head-local (attach_mode == 0) or body-rest world pos (attach_mode == 1)
  normal_l: vec3<f32>, // Outward body surface normal at root
  flow_l: vec3<f32>,   // Preferred lank gravity-drape direction
  length: f32,         // Total physical lock length in meters
  zone: u32,           // 0=Head/Beard, 1=Dorsal C-Spine/Shoulders, 2=Gaunt Chest/Ribs, 3=Spindly Arms/Forearms, 4=Lower Spine/Hips, 5=Bowed Legs/Knees
  attach_mode: u32,    // 0 = head-local rig, 1 = body world + heave_w * golem_heave(t)
  heave_w: f32,        // Breathing heave coupling weight in [0, 1]
  moss_weight: f32,    // Damp cave-moss dusting weight in [0, 1]
  curl_amp: f32,       // Tangled cave-hair wave amplitude
  curl_phase: f32,     // Deterministic wave phase
}

fn fur_guide_spec(gid: u32) -> FurGuideSpec {
  let h0 = f_hash(gid * 17u + 5u);
  let h1 = f_hash(gid * 31u + 13u);
  let h2 = f_hash(gid * 53u + 29u);
  let h3 = f_hash(gid * 79u + 43u);

  var root_l = vec3<f32>(0.0, 1.2, 0.0);
  var norm_l = vec3<f32>(0.0, 1.0, 0.0);
  var flow_l = vec3<f32>(0.0, -0.92, -0.25);
  var tuft_len = 0.36;
  var zone = 0u;
  var attach_mode = 1u;
  var heave_w = 1.0;
  var moss_w = 0.25;
  var curl_amp = 0.020;

  if gid < 32u {
    // =========================================================================
    // ZONE 0 (32 guides, gid 0..31): Lank Wet Cranium Hair, Overhanging Brow
    // Strands, Hollow-Cheek Wisps & Long Stringy Pointed-Chin Cave Beard!
    // =========================================================================
    zone = 0u;
    attach_mode = 0u;
    heave_w = 1.0;
    let skull_c = vec3<f32>(0.0, 0.040, -0.020);
    let skull_r = vec3<f32>(0.098, 0.117, 0.114);

    if gid < 14u {
      // Lank matted scalp locks cascading down crown, neck & narrow shoulders (14 guides — full crown coverage!)
      let row = gid / 7u; // 0 = upper gaunt crown crest, 1 = mid occiput & temples
      let col = gid % 7u;
      let u = (f32(col) + 0.5) / 7.0;
      let az = select(
        mix(-2.35, 2.35, u) + (h0 - 0.5) * 0.16,
        FUR_PI + (u * 2.0 - 1.0) * 1.62 + (h0 - 0.5) * 0.16,
        row == 1u,
      );
      let elev = select(mix(1.06, 0.68, abs(u * 2.0 - 1.0)), 0.24, row == 1u) + (h1 - 0.5) * 0.12;
      let ce = cos(elev);
      let dir = vec3<f32>(sin(az) * ce, sin(elev), cos(az) * ce);
      root_l = ellip_pt(skull_c, skull_r, dir);
      norm_l = ellip_norm(root_l, skull_c, skull_r);
      let side_s = select(-1.0, 1.0, root_l.x >= 0.0);
      flow_l = f_unit_or(vec3<f32>(side_s * 0.44, -0.68, -0.58), vec3<f32>(0.0, -0.75, -0.65));
      tuft_len = mix(0.34, 0.56, h2);
      moss_w = clamp(mix(0.42, 0.90, f_sstep(0.08, 0.15, root_l.y)) * (0.72 + 0.35 * h3), 0.16, 0.94);
      curl_amp = 0.022;
    } else if gid < 20u {
      // Lank wet shaggy brow-hair overhanging craggy brow while parting cleanly around BOTH luminous eyes!
      let idx = gid - 14u;
      let sx = select(-1.0, 1.0, idx >= 3u);
      let li = idx % 3u;
      let t_b = f32(li) / 2.0; // 0 = inner craggy brow, 1 = outer temple overhang
      root_l = vec3<f32>(
        sx * mix(0.042, 0.092, t_b) + (h0 - 0.5) * 0.006,
        mix(0.092, 0.072, t_b) + (h1 - 0.5) * 0.006,
        mix(0.102, 0.066, t_b),
      );
      norm_l = f_unit_or(vec3<f32>(sx * 0.55, 0.45, 0.72), vec3<f32>(0.0, 0.35, 0.95));
      // Sweep outward past outer corners of the large glowing pale-amber eyes!
      flow_l = f_unit_or(vec3<f32>(sx * (0.88 + 0.14 * t_b), -0.46, 0.12 - 0.20 * t_b), vec3<f32>(sx, -0.45, 0.0));
      tuft_len = mix(0.11, 0.19, t_b) + (h2 - 0.5) * 0.025;
      moss_w = mix(0.24, 0.55, h3);
      curl_amp = 0.015;
    } else if gid < 26u {
      // Stringy hollow-cheek wisps & matted temple sideburns (6 guides: 3 left, 3 right)
      let idx = gid - 20u;
      let sx = select(-1.0, 1.0, idx >= 3u);
      let li = idx % 3u;
      let t_c = f32(li) / 2.0;
      root_l = vec3<f32>(
        sx * mix(0.086, 0.064, t_c) + (h0 - 0.5) * 0.006,
        mix(0.024, -0.056, t_c) + (h1 - 0.5) * 0.008,
        mix(0.026, 0.068, t_c),
      );
      norm_l = f_unit_or(vec3<f32>(sx * 0.88, -0.14, 0.44), vec3<f32>(sx, -0.1, 0.4));
      flow_l = f_unit_or(vec3<f32>(sx * 0.26, -0.94, 0.18), vec3<f32>(sx * 0.2, -0.95, 0.1));
      tuft_len = mix(0.22, 0.34, t_c) + (h2 - 0.5) * 0.03;
      moss_w = mix(0.08, 0.26, h3);
      curl_amp = 0.018;
    } else {
      // Long tangled stringy cave-dweller beard hanging off narrow pointed stone chin (6 guides)
      let idx = gid - 26u;
      let s_b = ((f32(idx) + 0.5) / 6.0) * 2.0 - 1.0;
      let jaw_ang = s_b * 0.92 + (h0 - 0.5) * 0.08;
      root_l = vec3<f32>(
        sin(jaw_ang) * 0.054,
        mix(-0.106, -0.072, abs(s_b)) + (h1 - 0.5) * 0.008,
        0.048 + cos(jaw_ang) * 0.056,
      );
      norm_l = f_unit_or(vec3<f32>(sin(jaw_ang) * 0.48, -0.55, cos(jaw_ang) * 0.68), vec3<f32>(0.0, -0.6, 0.8));
      flow_l = f_unit_or(vec3<f32>(s_b * 0.12, -0.96, 0.24), vec3<f32>(0.0, -0.96, 0.22));
      tuft_len = mix(0.46, 0.28, abs(s_b) * 0.80) + (h2 - 0.5) * 0.04;
      moss_w = mix(0.06, 0.22, h3 * (1.0 - abs(s_b) * 0.4));
      curl_amp = 0.020;
    }
  } else if gid < 84u {
    // =========================================================================
    // ZONE 1 (52 guides, gid 32..83): Heavy Stringy Dorsal C-Arch Spine Mane
    // & Matted Narrow Shoulder-Blade Tufts (draping straight down off curved back!)
    // =========================================================================
    zone = 1u;
    attach_mode = 1u;
    let idx = gid - 32u;

    if idx < 26u {
      // Sharp hunched C-arch dorsal spine ridge mane (26 guides along curved upper/mid back!)
      let u_sp = (f32(idx) + 0.5) / 26.0; // 0 = neck/hump peak, 1 = mid-lower dorsal arch
      let spine_c = quad_bez(
        vec3<f32>(0.0, 1.38, 0.06),
        vec3<f32>(0.0, 1.48, -0.15),
        vec3<f32>(0.0, 1.06, -0.26),
        u_sp,
      );
      let s_lat = (fract(f32(idx) * 0.6180339) * 2.0 - 1.0);
      let lat_r = mix(0.068, 0.088, sin(u_sp * FUR_PI)) * s_lat;
      let arch_rad = mix(0.072, 0.082, sin(u_sp * FUR_PI));
      let back_dir = f_unit_or(vec3<f32>(s_lat * 0.68, mix(0.88, 0.18, u_sp), mix(-0.42, -0.94, u_sp)), vec3<f32>(0.0, 0.4, -0.9));
      root_l = spine_c + vec3<f32>(lat_r * 0.35, 0.0, 0.0) + back_dir * arch_rad;
      norm_l = back_dir;
      flow_l = f_unit_or(vec3<f32>(s_lat * 0.24, -0.92, -0.32), vec3<f32>(0.0, -0.94, -0.34));
      heave_w = mix(1.0, 0.55, u_sp);
      tuft_len = mix(0.44, 0.72, h2);
      moss_w = clamp(mix(0.95, 0.38, u_sp) * (0.76 + 0.28 * h3), 0.28, 0.98);
      curl_amp = 0.028;
    } else {
      // Narrow bony hunched clavicles & protruding scapulae (26 guides: 13 left, 13 right!)
      let si = idx - 26u;
      let sx = select(-1.0, 1.0, si >= 13u);
      let li = si % 13u;
      let u_s = (f32(li) + 0.5) / 13.0;
      if li < 6u {
        // High hunched bony clavicle & narrow shoulder cap (`|x| = 0.07..0.19m`)
        let t_cl = (f32(li) + 0.5) / 6.0;
        let base_p = mix(vec3<f32>(sx * 0.07, 1.38, 0.05), vec3<f32>(sx * 0.18, 1.34, 0.01), t_cl);
        let ang = (h0 - 0.5) * 1.4;
        let radial = f_unit_or(vec3<f32>(sx * (0.45 + 0.40 * t_cl), 0.76, sin(ang) * 0.55), vec3<f32>(sx * 0.5, 0.85, 0.0));
        root_l = base_p + radial * 0.064;
        norm_l = radial;
        flow_l = f_unit_or(vec3<f32>(sx * 0.36, -0.92, -0.12), vec3<f32>(sx * 0.3, -0.94, 0.0));
        heave_w = 1.0;
        tuft_len = mix(0.38, 0.60, h2);
        moss_w = clamp(mix(0.48, 0.92, h3), 0.32, 0.95);
      } else {
        // Sharp bony scapula blade down upper back (`(±0.16, 1.35, -0.04) -> (±0.11, 1.15, -0.22)`)
        let t_sc = (f32(li - 6u) + 0.5) / 7.0;
        let sc_p = mix(vec3<f32>(sx * 0.16, 1.35, -0.04), vec3<f32>(sx * 0.11, 1.15, -0.22), t_sc);
        let radial = f_unit_or(vec3<f32>(sx * 0.62, 0.36 * (1.0 - t_sc), -0.74), vec3<f32>(sx * 0.5, 0.2, -0.8));
        root_l = sc_p + radial * 0.056;
        norm_l = radial;
        flow_l = f_unit_or(vec3<f32>(sx * 0.26, -0.94, -0.26), vec3<f32>(0.0, -0.96, -0.28));
        heave_w = mix(0.95, 0.65, t_sc);
        tuft_len = mix(0.42, 0.64, h2);
        moss_w = clamp(mix(0.78, 0.28, t_sc) * (0.75 + 0.32 * h3), 0.18, 0.88);
      }
      curl_amp = 0.025 + 0.005 * u_s;
    }
  } else if gid < 128u {
    // =========================================================================
    // ZONE 2 (44 guides, gid 84..127): Gaunt Ribcage, Narrow Chest & Pinched-Waist Pelt!
    // =========================================================================
    zone = 2u;
    attach_mode = 1u;
    heave_w = 0.78;
    let idx = gid - 84u;
    let rib_c = vec3<f32>(0.0, 1.14, -0.06);
    let rib_r = vec3<f32>(0.158, 0.188, 0.138);

    if idx < 22u {
      // Front gaunt chest & ribcage matted curtain (parting subtly around sternum fissure!)
      let sx = select(-1.0, 1.0, idx >= 11u);
      let li = idx % 11u;
      let u_row = (f32(li / 4u) + 0.5) / 3.0;
      let u_col = f32(li % 4u) / 3.0;
      let az = sx * mix(0.24, 1.38, u_col) + (h0 - 0.5) * 0.14;
      let elev = mix(0.55, -0.62, u_row) + (h1 - 0.5) * 0.16;
      let ce = cos(elev);
      root_l = ellip_pt(rib_c, rib_r, vec3<f32>(sin(az) * ce, sin(elev), cos(az) * ce));
      norm_l = ellip_norm(root_l, rib_c, rib_r);
      flow_l = f_unit_or(vec3<f32>(sx * 0.16, -0.96, 0.20), vec3<f32>(0.0, -0.97, 0.20));
      tuft_len = mix(0.26, 0.44, h2);
      moss_w = mix(0.06, 0.28, (1.0 - u_row) * h3);
      curl_amp = 0.022;
    } else {
      // Mid-back & skinny rib-flank matted locks (22 guides wrapping rear/sides!)
      let bi = idx - 22u;
      let row = bi / 11u;
      let col = bi % 11u;
      let s_u = ((f32(col) + 0.5) / 11.0) * 2.0 - 1.0;
      let az = FUR_PI + s_u * 1.85 + (h0 - 0.5) * 0.12;
      let elev = select(0.32, -0.34, row == 1u) + (h1 - 0.5) * 0.16;
      let ce = cos(elev);
      root_l = ellip_pt(rib_c, rib_r, vec3<f32>(sin(az) * ce, sin(elev), cos(az) * ce));
      norm_l = ellip_norm(root_l, rib_c, rib_r);
      flow_l = f_unit_or(vec3<f32>(sin(az) * 0.18, -0.95, cos(az) * 0.22), vec3<f32>(0.0, -0.96, -0.25));
      tuft_len = mix(0.34, 0.52, h2);
      moss_w = mix(0.16, 0.54, select(0.95, 0.42, row == 1u) * h3);
      curl_amp = 0.024;
    }
  } else if gid < 184u {
    // =========================================================================
    // ZONE 3 (56 guides, gid 128..183 — Workgroup 1):
    // Long Skinny Upper Arms, Knobby Elbows & Hanging Spindly Forearm Fringes!
    // =========================================================================
    zone = 3u;
    attach_mode = 1u;
    let idx = gid - 128u;
    let sx = select(-1.0, 1.0, idx >= 28u);
    let li = idx % 28u;

    if li < 12u {
      // Skinny upper arm (`r = 0.046 -> 0.040m`) draped shaggy sleeve (12 guides/arm)
      let u_along = (f32(li) + 0.5) / 12.0;
      let a_pt = vec3<f32>(sx * 0.175, 1.33, 0.01);
      let b_pt = vec3<f32>(sx * 0.30, 0.90, -0.06);
      let c_pt = mix(a_pt, b_pt, u_along);
      let r_arm = mix(0.048, 0.044, u_along);
      let ang_u = fract(f32(li) * 0.6180339 + h0 * 0.14);
      let az = sx * mix(0.30, 2.85, ang_u);
      let radial = f_unit_or(vec3<f32>(sin(az), 0.10, cos(az)), vec3<f32>(sx, 0.0, 0.0));
      root_l = c_pt + radial * r_arm;
      norm_l = radial;
      flow_l = f_unit_or(vec3<f32>(sx * 0.22, -0.96, -0.10), vec3<f32>(sx * 0.2, -0.97, 0.0));
      heave_w = mix(0.90, 0.25, u_along);
      tuft_len = mix(0.26, 0.42, h2);
      moss_w = clamp(mix(0.55, 0.16, u_along) * (0.65 + 0.45 * h3), 0.06, 0.68);
      curl_amp = 0.022;
    } else {
      // Signature long shaggy fringes hanging straight down from knobby elbows & elongated spindly forearms! (16/arm)
      let fi = li - 12u;
      let u_along = (f32(fi) + 0.5) / 16.0; // 0 = knobby elbow, 1 = skinny wrist above splayed fingers
      let a_pt = vec3<f32>(sx * 0.30, 0.90, -0.06);
      let b_pt = vec3<f32>(sx * 0.34, 0.30, 0.21);
      let c_pt = mix(a_pt, b_pt, u_along);
      let r_fore = mix(0.052, 0.038, u_along);
      // Concentrate along outer, rear & lower-hanging spine of the spindly forearm!
      let ang_u = fract(f32(fi) * 0.6180339 + h0 * 0.16);
      let az = sx * mix(0.50, 3.00, ang_u);
      let radial = f_unit_or(vec3<f32>(sin(az), -0.08 + 0.18 * (1.0 - u_along), cos(az)), vec3<f32>(sx, 0.0, 0.0));
      root_l = c_pt + radial * r_fore;
      norm_l = radial;
      flow_l = f_unit_or(vec3<f32>(sx * 0.18, -0.97, -0.12), vec3<f32>(sx * 0.15, -0.98, -0.1));
      heave_w = mix(0.22, 0.0, u_along);
      // Longest hanging fringes near elbow/mid-forearm, tapering near wrists so splayed bony fingers stay crisp!
      tuft_len = mix(0.46, 0.22, u_along * 0.82) + (h2 - 0.5) * 0.04;
      moss_w = clamp(mix(0.40, 0.08, u_along) * (0.6 + 0.5 * h3), 0.05, 0.50);
      curl_amp = 0.020;
    }
  } else if gid < 220u {
    // =========================================================================
    // ZONE 4 (36 guides, gid 184..219 — Workgroup 1):
    // Lower Curved C-Spine, Gaunt Pinched Flanks & Narrow Crouched Hips!
    // =========================================================================
    zone = 4u;
    attach_mode = 1u;
    let idx = gid - 184u;

    if idx < 18u {
      // Lower curved dorsal C-spine & tailbone hanging mane (18 guides)
      let u_lo = (f32(idx) + 0.5) / 18.0;
      let sp_lo = quad_bez(
        vec3<f32>(0.0, 1.06, -0.25),
        vec3<f32>(0.0, 0.86, -0.23),
        vec3<f32>(0.0, 0.66, -0.14),
        u_lo,
      );
      let s_lat = (fract(f32(idx) * 0.6180339) * 2.0 - 1.0);
      let back_dir = f_unit_or(vec3<f32>(s_lat * 0.72, 0.08, -0.78), vec3<f32>(0.0, 0.0, -1.0));
      root_l = sp_lo + back_dir * 0.072;
      norm_l = back_dir;
      flow_l = f_unit_or(vec3<f32>(s_lat * 0.16, -0.96, -0.26), vec3<f32>(0.0, -0.96, -0.28));
      heave_w = mix(0.35, 0.05, u_lo);
      tuft_len = mix(0.36, 0.56, h2);
      moss_w = mix(0.16, 0.48, (1.0 - u_lo * 0.6) * h3);
      curl_amp = 0.024;
    } else {
      // Gaunt pinched waist & narrow crouched hips (18 guides wrapping 360 deg!)
      let hi = idx - 18u;
      let az = ((f32(hi) + 0.5) / 18.0) * FUR_TAU + (h0 - 0.5) * 0.14;
      let elev = mix(-0.18, 0.35, h1);
      let ce = cos(elev);
      let pc = vec3<f32>(0.0, 0.70, -0.13);
      let pr = vec3<f32>(0.138, 0.105, 0.108);
      root_l = ellip_pt(pc, pr, vec3<f32>(sin(az) * ce, sin(elev), cos(az) * ce));
      norm_l = ellip_norm(root_l, pc, pr);
      flow_l = f_unit_or(vec3<f32>(sin(az) * 0.18, -0.97, cos(az) * 0.18), vec3<f32>(0.0, -0.98, 0.0));
      heave_w = 0.05;
      tuft_len = mix(0.30, 0.48, h2);
      moss_w = mix(0.06, 0.24, h3);
      curl_amp = 0.022;
    }
  } else {
    // =========================================================================
    // ZONE 5 (36 guides, gid 220..255 — Workgroup 1):
    // Gaunt Bowed Thighs, Knobby Knees & Skinny Shins (framing splayed rocky toes!)
    // =========================================================================
    zone = 5u;
    attach_mode = 1u;
    heave_w = 0.0;
    let idx = gid - 220u;
    let sx = select(-1.0, 1.0, idx >= 18u);
    let li = idx % 18u;

    if li < 12u {
      // Thin crouched bowed thigh (`(±0.11, 0.66, -0.12) -> (±0.22, 0.44, 0.16)`, r `0.060 -> 0.050m`)
      let u_along = (f32(li) + 0.5) / 12.0;
      let a_pt = vec3<f32>(sx * 0.11, 0.66, -0.12);
      let b_pt = vec3<f32>(sx * 0.22, 0.44, 0.16);
      let c_pt = mix(a_pt, b_pt, u_along);
      let r_th = mix(0.062, 0.054, u_along);
      let az = (f32(li) * 2.39996323) + sx * 0.7 + (h0 - 0.5) * 0.22;
      let radial = f_unit_or(vec3<f32>(sin(az), 0.08, cos(az)), vec3<f32>(sx, 0.0, 0.0));
      root_l = c_pt + radial * r_th;
      norm_l = radial;
      flow_l = f_unit_or(vec3<f32>(radial.x * 0.18, -0.97, radial.z * 0.16), vec3<f32>(0.0, -0.98, 0.0));
      tuft_len = mix(0.22, 0.36, h2);
      moss_w = mix(0.05, 0.22, h3);
      curl_amp = 0.020;
    } else {
      // Knobby knee & skinny upper shin hanging tufts (`(±0.22, 0.44, 0.16) -> (±0.19, 0.24, 0.05)`)
      let ki = li - 12u;
      let u_along = (f32(ki) + 0.5) / 6.0;
      let a_pt = vec3<f32>(sx * 0.22, 0.44, 0.16);
      let b_pt = vec3<f32>(sx * 0.19, 0.24, 0.05);
      let c_pt = mix(a_pt, b_pt, u_along);
      let r_kn = mix(0.056, 0.040, u_along);
      let az = ((f32(ki) + 0.5) / 6.0) * FUR_TAU + (h0 - 0.5) * 0.20;
      let radial = f_unit_or(vec3<f32>(sin(az), 0.04, cos(az)), vec3<f32>(sx, 0.0, 0.0));
      root_l = c_pt + radial * r_kn;
      norm_l = radial;
      flow_l = f_unit_or(vec3<f32>(radial.x * 0.14, -0.98, radial.z * 0.14), vec3<f32>(0.0, -0.99, 0.0));
      tuft_len = mix(0.20, 0.32, h2);
      moss_w = mix(0.10, 0.30, h3);
      curl_amp = 0.018;
    }
  }

  return FurGuideSpec(
    root_l,
    norm_l,
    flow_l,
    tuft_len,
    zone,
    attach_mode,
    heave_w,
    moss_w,
    curl_amp,
    h0 * FUR_TAU + h1 * 3.71,
  );
}

struct WorldRootFrame {
  root_w: vec3<f32>,
  normal_w: vec3<f32>,
  flow_w: vec3<f32>,
}

fn eval_world_root(spec: FurGuideSpec, pivot: vec3<f32>, yaw: f32, pitch: f32, roll: f32, heave: vec3<f32>) -> WorldRootFrame {
  if spec.attach_mode == 0u {
    let rw = pivot + from_golem_head(spec.root_l, yaw, pitch, roll);
    let nw = f_unit_or(from_golem_head(spec.normal_l, yaw, pitch, roll), vec3<f32>(0.0, 1.0, 0.0));
    let fw = f_unit_or(from_golem_head(spec.flow_l, yaw, pitch, roll), vec3<f32>(0.0, -1.0, 0.0));
    return WorldRootFrame(rw, nw, fw);
  }
  return WorldRootFrame(spec.root_l + heave * spec.heave_w, spec.normal_l, spec.flow_l);
}

// --- Multi-Primitive Collision Primitives (with Coulomb Friction) ---
fn push_capsule_f(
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

fn push_ellipsoid_world_f(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  center: vec3<f32>,
  rad: vec3<f32>,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  let pl = p_in - center;
  let r = rad + vec3<f32>(thickness);
  let q = pl / r;
  let qlen = length(q);
  if qlen < 1.0 {
    let q_dir = select(vec3<f32>(0.0, 1.0, 0.0), q / max(qlen, 1e-6), qlen > 1e-6);
    let p = center + q_dir * r;
    let n = f_unit_or(q_dir / r, vec3<f32>(0.0, 1.0, 0.0));
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

fn push_ellipsoid_head_f(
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
  let pl = to_golem_head(p_in - pivot, yaw, pitch, roll) - center_l;
  let r = rad + vec3<f32>(thickness);
  let q = pl / r;
  let qlen = length(q);
  if qlen < 1.0 {
    let q_dir = select(vec3<f32>(0.0, 1.0, 0.0), q / max(qlen, 1e-6), qlen > 1e-6);
    let p_surf_l = center_l + q_dir * r;
    let p = pivot + from_golem_head(p_surf_l, yaw, pitch, roll);
    let n_l = f_unit_or(q_dir / r, vec3<f32>(0.0, 1.0, 0.0));
    let n = f_unit_or(from_golem_head(n_l, yaw, pitch, roll), vec3<f32>(0.0, 1.0, 0.0));
    let disp = p - (*prev_io);
    let dn = n * dot(disp, n);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction));
    return p;
  }
  return p_in;
}

// Tight Skinny Spindly Cave-Creature Collider Rig (0.036-0.095m bony limbs & C-arch spine!).
fn solve_golem_colliders(
  p_in: vec3<f32>,
  prev_io: ptr<function, vec3<f32>>,
  zone: u32,
  pivot: vec3<f32>,
  yaw: f32,
  pitch: f32,
  roll: f32,
  heave: vec3<f32>,
  thickness: f32,
  friction: f32,
) -> vec3<f32> {
  var p = p_in;

  // 1. Gaunt Moving Head, Hollow Face & Glowing Eye-Visor Keep-Out
  if zone <= 2u {
    p = push_ellipsoid_head_f(p, prev_io, pivot, yaw, pitch, roll,
      vec3<f32>(0.0, 0.040, -0.020), vec3<f32>(0.095, 0.114, 0.110), thickness, friction * 0.85);
    p = push_ellipsoid_head_f(p, prev_io, pivot, yaw, pitch, roll,
      vec3<f32>(0.0, -0.024, 0.046), vec3<f32>(0.072, 0.090, 0.076), thickness, friction * 0.70);
    // Keep overhanging wet brow strands from covering the large luminous pale-amber cave eyes!
    p = push_ellipsoid_head_f(p, prev_io, pivot, yaw, pitch, roll,
      vec3<f32>(0.0, 0.020, 0.095), vec3<f32>(0.068, 0.028, 0.036), thickness, friction * 0.45);
  }

  // 2. Forward-Jutting Gaunt Neck, Sharp Hunched C-Arch Spine & Narrow Clavicles (`0.05-0.08m`!)
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.0, 1.24, 0.25) + heave,
    vec3<f32>(0.0, 1.38, 0.06) + heave,
    0.046, 0.058, thickness, friction * 0.72);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.0, 1.38, 0.06) + heave,
    vec3<f32>(0.0, 1.44, -0.14) + heave,
    0.064, 0.078, thickness, friction * 0.76);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.0, 1.44, -0.14) + heave,
    vec3<f32>(0.0, 1.14, -0.25) + heave * 0.7,
    0.078, 0.072, thickness, friction * 0.72);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(-0.17, 1.34, 0.02) + heave,
    vec3<f32>(0.17, 1.34, 0.02) + heave,
    0.062, 0.062, thickness, friction * 0.74);

  // 3. Gaunt Ribcage, Pinched Waist, Lower C-Spine & Narrow Pelvis
  p = push_ellipsoid_world_f(p, prev_io, vec3<f32>(0.0, 1.14, -0.06) + heave * 0.8,
    vec3<f32>(0.155, 0.185, 0.135), thickness, friction * 0.65);
  p = push_ellipsoid_world_f(p, prev_io, vec3<f32>(0.0, 0.88, -0.12) + heave * 0.35,
    vec3<f32>(0.098, 0.135, 0.095), thickness, friction * 0.60);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.0, 1.14, -0.25) + heave * 0.5,
    vec3<f32>(0.0, 0.68, -0.14),
    0.070, 0.062, thickness, friction * 0.62);
  p = push_ellipsoid_world_f(p, prev_io, vec3<f32>(0.0, 0.68, -0.14),
    vec3<f32>(0.135, 0.095, 0.105), thickness, friction * 0.62);

  // 4. Long Skinny Upper Arms, Knobby Elbows & Elongated Gaunt Forearms (`0.034-0.052m`!)
  let hv_e = heave * 0.25;
  p = push_capsule_f(p, prev_io,
    vec3<f32>(-0.175, 1.33, 0.01) + heave,
    vec3<f32>(-0.30, 0.90, -0.06) + hv_e,
    0.046, 0.042, thickness, friction * 0.64);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.175, 1.33, 0.01) + heave,
    vec3<f32>(0.30, 0.90, -0.06) + hv_e,
    0.046, 0.042, thickness, friction * 0.64);

  p = push_capsule_f(p, prev_io,
    vec3<f32>(-0.30, 0.90, -0.06) + hv_e,
    vec3<f32>(-0.34, 0.22, 0.25),
    0.046, 0.036, thickness, friction * 0.60);
  p = push_capsule_f(p, prev_io,
    vec3<f32>(0.30, 0.90, -0.06) + hv_e,
    vec3<f32>(0.34, 0.22, 0.25),
    0.046, 0.036, thickness, friction * 0.60);

  // 5. Thin Crouched Bowed Thighs, Knobby Knees & Skinny Shins (`0.034-0.060m`!)
  if zone >= 3u {
    p = push_capsule_f(p, prev_io,
      vec3<f32>(-0.11, 0.66, -0.12),
      vec3<f32>(-0.22, 0.44, 0.16),
      0.060, 0.052, thickness, friction * 0.58);
    p = push_capsule_f(p, prev_io,
      vec3<f32>(0.11, 0.66, -0.12),
      vec3<f32>(0.22, 0.44, 0.16),
      0.060, 0.052, thickness, friction * 0.58);
    p = push_capsule_f(p, prev_io,
      vec3<f32>(-0.22, 0.44, 0.16),
      vec3<f32>(-0.18, 0.08, -0.02),
      0.044, 0.036, thickness, friction * 0.56);
    p = push_capsule_f(p, prev_io,
      vec3<f32>(0.22, 0.44, 0.16),
      vec3<f32>(0.18, 0.08, -0.02),
      0.044, 0.036, thickness, friction * 0.56);
  }

  // 6. Wet Limestone Cavern Rock Floor (`y = 0.02`)!
  let floor_y = 0.02 + thickness * 0.5;
  if p.y < floor_y {
    p.y = floor_y;
    let disp = p - (*prev_io);
    let dn = vec3<f32>(0.0, disp.y, 0.0);
    let dt = disp - dn;
    *prev_io = p - (dn + dt * (1.0 - friction * 0.85));
  }

  return p;
}

// Subterranean Cavern Draft Field (gentle eerie cave currents swaying hanging lank hair & fringes!).
fn fur_cavern_draft(p: vec3<f32>, s_tip: f32, phase: f32, base_w: vec3<f32>, sim_t: f32) -> vec3<f32> {
  let wmag = length(base_w);
  if wmag <= 1e-4 {
    return vec3<f32>(0.0);
  }
  let dir = base_w / wmag;
  let adv = dot(p, dir);
  let g1 = sin(sim_t * 1.12 - adv * 1.15 + p.y * 0.90);
  let g2 = sin(sim_t * 2.40 - adv * 2.05 + phase * 1.6 - s_tip * 3.0);
  let env = clamp(0.68 + 0.42 * g1 + 0.24 * g2, 0.16, 1.55);
  let pa = p * 2.8 - base_w * (sim_t * 0.35) + vec3<f32>(sim_t * 1.35, -sim_t * 0.90, sim_t * 1.15);
  let eddy = vec3<f32>(
    sin(pa.y + phase) * cos(pa.z),
    sin(pa.z) * cos(pa.x + phase) * 0.32,
    sin(pa.x) * cos(pa.y + phase),
  );
  let tip_gain = 0.10 + 0.90 * f_sstep(0.10, 0.88, s_tip);
  return (base_w * env + eddy * (wmag * 0.52)) * tip_gain;
}

// Initial vertical lank-hair drape pose before 120 warm-start XPBD substeps settle it closely onto gaunt bones!
fn fur_init_pos(wf: WorldRootFrame, spec: FurGuideSpec, j: u32) -> vec3<f32> {
  let s = f32(j) / f32(VERTS_PER_GUIDE - 1u);
  let dist = s * spec.length;
  let lift = (1.0 - exp(-s * 5.0)) * 0.028;
  let down_drop = pow(s, 1.18) * spec.length * 0.92;
  let wave_ang = s * 8.2 + spec.curl_phase;
  let side_ax = f_unit_or(cross(vec3<f32>(0.0, 1.0, 0.0), wf.normal_w + vec3<f32>(0.0, 0.0, 1e-4)), vec3<f32>(1.0, 0.0, 0.0));
  let wave = side_ax * (sin(wave_ang) * spec.curl_amp * f_sstep(0.12, 0.88, s));
  return wf.root_w
    + wf.normal_w * (lift + 0.008 * s)
    + wf.flow_w * (dist * 0.22)
    + vec3<f32>(0.0, -down_drop, 0.0)
    + wave;
}

@compute @workgroup_size(128)
fn fur_step(
  @builtin(local_invocation_id) lid_v: vec3<u32>,
  @builtin(workgroup_id) wid_v: vec3<u32>,
) {
  let lid = lid_v.x;
  let wg_id = wid_v.x;
  if wg_id >= 2u || arrayLength(&FurGuideNodes) < TOTAL_NODES {
    return;
  }

  let gid = wg_id * GUIDES_PER_WG + lid;
  let wg_node_base = wg_id * NODES_PER_WG;
  let local_base = lid * VERTS_PER_GUIDE;
  let global_base = wg_node_base + local_base;

  let params = FurUniform[0];
  let sim_t_now = frame.eye.w;
  let default_wind = vec3<f32>(f32({{WIND_X}}), 0.06, f32({{WIND_Z}}));
  let base_wind = select(default_wind, params.wind_grav.xyz, length(params.wind_grav.xyz) > 1e-4);
  let grav = select(-9.81, params.wind_grav.w, abs(params.wind_grav.w) > 1e-4);
  let damping = select(0.980, clamp(params.sim_cfg.y, 0.85, 0.998), params.sim_cfg.y > 0.0);
  let rest_stiff = select(1.0, clamp(params.sim_cfg.z, 0.0, 2.5), params.sim_cfg.z > 0.0);
  let friction = select(0.50, clamp(params.sim_cfg.w, 0.0, 1.0), params.sim_cfg.w > 0.0);
  // Tight 8.5mm collision offset so hair clings cleanly to skinny 3.6-6.0cm limbs!
  let fur_thick = 0.0085;

  // Per-workgroup timestamp read (zero cross-workgroup race!) + barrier before any writes!
  let prev_stamp = FurGuideNodes[wg_node_base].prev.w;
  workgroupBarrier();

  let prev_t = prev_stamp - 1.0;
  let need_init = prev_stamp <= 0.0 || abs(sim_t_now - prev_t) > 0.25 || sim_t_now < prev_t - 1e-4;

  // Frame 0: 120 warm-start XPBD substeps at dt = 1/120s (1.0s physical gravity drape!).
  // Live clip frames: 8 crisp substeps tracking exact frame_dt!
  let substeps = select(8u, 120u, need_init);
  let frame_dt = select(clamp(sim_t_now - prev_t, 0.002, 0.045), 120.0 / 120.0, need_init);
  let dt = frame_dt / f32(substeps);
  let dt2 = dt * dt;

  let spec = fur_guide_spec(gid);
  let seg_len = spec.length / f32(VERTS_PER_GUIDE - 1u);

  let piv0 = golem_head_pivot(sim_t_now);
  let yaw0 = golem_head_yaw(sim_t_now);
  let pit0 = golem_head_pitch(sim_t_now);
  let rol0 = golem_head_roll(sim_t_now);
  let hv0 = golem_heave(sim_t_now);
  let wf0 = eval_world_root(spec, piv0, yaw0, pit0, rol0, hv0);

  var l_prev: array<vec3<f32>, 12>;

  for (var j = 0u; j < VERTS_PER_GUIDE; j = j + 1u) {
    let sh_idx = local_base + j;
    if need_init {
      var p0 = fur_init_pos(wf0, spec, j);
      var pv0 = p0;
      if j > 0u {
        p0 = solve_golem_colliders(p0, &pv0, spec.zone, piv0, yaw0, pit0, rol0, hv0, fur_thick, 0.0);
      }
      sh_pos[sh_idx] = vec4<f32>(p0, seg_len);
      l_prev[j] = p0;
    } else {
      let nd = FurGuideNodes[global_base + j];
      var p_load = nd.pos.xyz;
      if j == 0u {
        p_load = wf0.root_w;
      }
      sh_pos[sh_idx] = vec4<f32>(p_load, seg_len);
      l_prev[j] = nd.prev.xyz;
    }
  }

  // Damp stringy cavern hair hangs heavily downward with delicate wispy response on forearm/head fringes!
  let aero = select(select(0.72, 0.92, spec.zone == 0u || spec.zone == 3u), 0.56, spec.zone == 5u);

  for (var sub = 0u; sub < substeps; sub = sub + 1u) {
    let frac = f32(sub + 1u) / f32(substeps);
    let sub_t = select(mix(prev_t, sim_t_now, frac), sim_t_now, need_init);
    let sub_damp = select(damping, mix(0.945, 0.978, frac), need_init);
    // Ramp cavern draft smoothly AFTER heavy damp hair hangs vertically off spine & spindly arms!
    let wind_scale = select(1.0, f_sstep(0.35, 0.90, frac), need_init);

    let pivot = golem_head_pivot(sub_t);
    let yaw = golem_head_yaw(sub_t);
    let pitch = golem_head_pitch(sub_t);
    let roll = golem_head_roll(sub_t);
    let heave = golem_heave(sub_t);
    let wf = eval_world_root(spec, pivot, yaw, pitch, roll, heave);

    sh_pos[local_base] = vec4<f32>(wf.root_w, seg_len);
    l_prev[0] = wf.root_w;

    // 1. Predict step (Verlet + damp gravity + subterranean draft + skinny-body collider projection)
    for (var j = 1u; j < VERTS_PER_GUIDE; j = j + 1u) {
      let sh_idx = local_base + j;
      let p_cur = sh_pos[sh_idx].xyz;
      var vel = (p_cur - l_prev[j]) * sub_damp;
      let max_v = max(7.0 * dt, 0.032);
      let vlen = length(vel);
      if vlen > max_v {
        vel = vel * (max_v / vlen);
      }
      l_prev[j] = p_cur;

      let s_tip = f32(j) / f32(VERTS_PER_GUIDE - 1u);
      let w_vec = fur_cavern_draft(p_cur, s_tip, spec.curl_phase, base_wind * wind_scale, sub_t);
      let acc = vec3<f32>(0.0, grav * 1.18, 0.0) + w_vec * aero;
      var p_next = p_cur + vel + acc * dt2;
      p_next = solve_golem_colliders(p_next, &l_prev[j], spec.zone, pivot, yaw, pitch, roll, heave, fur_thick, friction);
      sh_pos[sh_idx] = vec4<f32>(p_next, seg_len);
    }

    // 2. Exact Follow-the-Leader (FTL) + LRA Tether + Lank Gravity Curl + Skinny Colliders (2 passes)!
    let side_w = f_unit_or(cross(vec3<f32>(0.0, 1.0, 0.0), wf.normal_w + vec3<f32>(0.0, 0.0, 1e-4)), vec3<f32>(1.0, 0.0, 0.0));

    for (var pass_i = 0u; pass_i < 2u; pass_i = pass_i + 1u) {
      var parent_p = wf.root_w;
      for (var j = 1u; j < VERTS_PER_GUIDE; j = j + 1u) {
        let sh_idx = local_base + j;
        let s_tip = f32(j) / f32(VERTS_PER_GUIDE - 1u);
        var p = sh_pos[sh_idx].xyz;

        // Lank damp root-drape + subtle stringy wave (hangs strongly vertical off gaunt bones!)
        if pass_i == 0u {
          let root_arch = exp(-f32(j - 1u) * 0.90);
          let wave_ang = s_tip * 4.8 + spec.curl_phase;
          let rest_dir = f_unit_or(
            mix(vec3<f32>(0.0, -0.97, 0.0) + wf.flow_w * 0.14, wf.normal_w * 0.35 + wf.flow_w * 0.82, root_arch)
              + side_w * (cos(wave_ang) * spec.curl_amp * 2.4 * (1.0 - root_arch)),
            vec3<f32>(0.0, -1.0, 0.0),
          );
          let p_target = parent_p + rest_dir * seg_len;
          let k_bend = clamp((0.26 * root_arch + 0.024 * (1.0 - s_tip)) * rest_stiff, 0.0, 0.38);
          p = mix(p, p_target, k_bend);
        }

        // Exact Follow-the-Leader (FTL) inextensible projection (`alpha = 0.0`) with overdamped smooth settling!
        let d_seg = p - parent_p;
        let d_len = length(d_seg);
        let dir_seg = select(vec3<f32>(0.0, -1.0, 0.0), d_seg / d_len, d_len > 1e-6);
        p = parent_p + dir_seg * seg_len;

        // Smooth overdamped velocity relaxation kills high-frequency zig-zag ringing completely!
        if pass_i == 0u {
          l_prev[j] = mix(l_prev[j], p, 0.22);
        }

        // Long-Range Attachment (LRA) root tether (zero stretch!)
        let from_root = p - wf.root_w;
        let dist_root = length(from_root);
        let max_root = f32(j) * seg_len * 1.005;
        if dist_root > max_root {
          p = wf.root_w + from_root * (max_root / max(dist_root, 1e-6));
        }

        // Moving Skinny Cave-Creature Colliders!
        p = solve_golem_colliders(p, &l_prev[j], spec.zone, pivot, yaw, pitch, roll, heave, fur_thick, friction);

        // Final inextensible re-project after collision
        let d_post = p - parent_p;
        let l_post = length(d_post);
        if l_post > seg_len * 1.01 {
          p = parent_p + d_post * (seg_len / l_post);
        }

        sh_pos[sh_idx] = vec4<f32>(p, seg_len);
        parent_p = p;
      }
    }
  }

  workgroupBarrier();

  // 3. Smooth Guide Tangent + Root-to-Tip Self-Occlusion AO + Global Writeout!
  for (var j = 0u; j < VERTS_PER_GUIDE; j = j + 1u) {
    let sh_idx = local_base + j;
    let g_idx = global_base + j;
    let s_tip = f32(j) / f32(VERTS_PER_GUIDE - 1u);

    let p = sh_pos[sh_idx].xyz;
    let p_up = sh_pos[local_base + select(j - 1u, 0u, j == 0u)].xyz;
    let p_dn = sh_pos[local_base + min(j + 1u, VERTS_PER_GUIDE - 1u)].xyz;
    let tang = f_unit_or(p_dn - p_up, vec3<f32>(0.0, -1.0, 0.0));

    let root_ao = mix(0.28, 1.00, f_sstep(0.0, 0.46, s_tip));
    let elev_ao = mix(0.68, 1.04, f_sstep(0.15, 1.48, p.y));
    let zone_ao = select(select(1.0, 0.86, spec.zone == 2u || spec.zone == 4u), 0.78, spec.zone == 5u);
    let self_ao = clamp(root_ao * elev_ao * zone_ao, 0.20, 1.0);

    FurGuideNodes[g_idx].pos = sh_pos[sh_idx];
    FurGuideNodes[g_idx].prev = vec4<f32>(l_prev[j], sim_t_now + 1.0);
    FurGuideNodes[g_idx].tangent = vec4<f32>(tang, self_ao);
    FurGuideNodes[g_idx].tuft_info = vec4<f32>(s_tip, f32(gid), f32(spec.zone), spec.moss_weight);
  }
}
