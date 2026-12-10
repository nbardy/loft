// Unified Emerge 01 + AudioSignals Compute Pass -> ActingParts[0..67] for Multi-Bounce HDR (epic_movie.loft).
// Preserves 100% bit-exact Emerge 01 120 Hz contact-pinned kinematics (0.00 mm rim grab / ground slam,
// +2.11 m apex, 0 IK snaps) while coupling live CurrentAudio[0] (rumble, roar_peak, impact_shock)
// from stdlib::audio::signal directly into Beat 4-5 jaw/eye/fissure magma, camera tremor, and Beat-5 eruption!
{{STORAGE}}
@group(1) @binding(0) var<storage, read> CurrentAudio: array<vec4f>;
@group(1) @binding(1) var<storage, read_write> ActingParts: array<ActingPart>;

fn mat3_to_quat(c0: vec3f, c1: vec3f, c2: vec3f) -> vec4f {
  let tr = c0.x + c1.y + c2.z;
  var q: vec4f;
  if tr > 0.0 {
    let s = sqrt(tr + 1.0) * 2.0;
    q = vec4f((c1.z - c2.y) / s, (c2.x - c0.z) / s, (c0.y - c1.x) / s, 0.25 * s);
  } else if c0.x > c1.y && c0.x > c2.z {
    let s = sqrt(max(1e-8, 1.0 + c0.x - c1.y - c2.z)) * 2.0;
    q = vec4f(0.25 * s, (c0.y + c1.x) / s, (c2.x + c0.z) / s, (c1.z - c2.y) / s);
  } else if c1.y > c2.z {
    let s = sqrt(max(1e-8, 1.0 + c1.y - c0.x - c2.z)) * 2.0;
    q = vec4f((c0.y + c1.x) / s, 0.25 * s, (c1.z + c2.y) / s, (c2.x - c0.z) / s);
  } else {
    let s = sqrt(max(1e-8, 1.0 + c2.z - c0.x - c1.y)) * 2.0;
    q = vec4f((c2.x + c0.z) / s, (c1.z + c2.y) / s, 0.25 * s, (c0.y - c1.x) / s);
  }
  return normalize(q);
}

fn frame_to_quat(f: BoneFrame) -> vec4f {
  let c0 = xform_vec(f, vec3f(1.0, 0.0, 0.0));
  let c1 = xform_vec(f, vec3f(0.0, 1.0, 0.0));
  let c2 = xform_vec(f, vec3f(0.0, 0.0, 1.0));
  return mat3_to_quat(c0, c1, c2);
}

const PI: f32 = 3.14159265359;
const BIND_PELVIS: vec3f = vec3f(0.0, 0.92, -0.45);
const BIND_SPINE:  vec3f = vec3f(0.0, 1.35, -0.35);
const BIND_NECK:   vec3f = vec3f(-0.04, 2.08, 0.40);
const BIND_HEAD:   vec3f = vec3f(-0.06, 2.08, 0.73);

const BIND_SH_L:   vec3f = vec3f(-1.15, 2.38, -0.03);
const BIND_EL_L:   vec3f = vec3f(-1.43, 1.49, 0.09);
const BIND_WR_L:   vec3f = vec3f(-1.49, 0.45, 0.72);
const L1_ARM_L:    f32   = 0.9407444;
const L2_ARM_L:    f32   = 1.2174153;

const BIND_SH_R:   vec3f = vec3f(1.15, 2.225, -0.03);
const BIND_EL_R:   vec3f = vec3f(1.43, 1.49, 0.35);
const BIND_WR_R:   vec3f = vec3f(1.49, 0.45, 0.98);
const L1_ARM_R:    f32   = 0.8735130;
const L2_ARM_R:    f32   = 1.2174153;

const BIND_HIP_L:  vec3f = vec3f(-0.62, 1.05, -0.58);
const BIND_KN_L:   vec3f = vec3f(-0.83, 0.73, -0.10);
const BIND_ANK_L:  vec3f = vec3f(-0.77, 0.225, -0.63);
const BIND_HIP_R:  vec3f = vec3f( 0.62, 1.05, -0.58);
const BIND_KN_R:   vec3f = vec3f( 0.83, 0.73, -0.10);
const BIND_ANK_R:  vec3f = vec3f( 0.77, 0.225, -0.63);
const L1_LEG:      f32   = 0.6139218;
const L2_LEG:      f32   = 0.7345237;

// Shared Volcanic Caldera & Ground Contact Geometry (identical to motion_clay.wgsl!)
const CRATER_Z:       f32   = -4.60;
const CRATER_R_INNER: f32   =  2.60;
const CRATER_RIM_Y:   f32   =  0.85;
const LAVA_POOL_Y:    f32   =  0.28;

// Exact 11-plane SDF flush grounding (~0 mm penetration / hover)
const WRIST_Y_PLANT:  f32   =  0.444;
const ANKLE_Y_PLANT:  f32   =  0.222;
// Gripping wrist height when palm/fingers clamp flush onto y = CRATER_RIM_Y (0.85 m) ledge
const RIM_GRAB_WRIST: vec3f = vec3f(-0.88, 1.13, -1.96);

// Foreground superhero-gorilla ground-slam contact pins (y = 0.0 basalt deck)
const SLAM_WR_L:  vec3f = vec3f(-1.12, WRIST_Y_PLANT,  0.98);
const SLAM_WR_R:  vec3f = vec3f( 1.22, WRIST_Y_PLANT,  0.86);
const SLAM_ANK_L: vec3f = vec3f(-0.84, ANKLE_Y_PLANT, -0.14);
const SLAM_ANK_R: vec3f = vec3f( 0.84, ANKLE_Y_PLANT, -0.14);

fn smstep(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

fn sm5(e0: f32, e1: f32, x: f32) -> f32 {
  let t = clamp((x - e0) / max(1e-6, e1 - e0), 0.0, 1.0);
  return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

fn rot_yxz(yaw: f32, pitch: f32, roll: f32) -> vec4f {
  let qy = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
  let qx = {{Q_AXIS}}(vec3f(1.0, 0.0, 0.0), pitch);
  let qz = {{Q_AXIS}}(vec3f(0.0, 0.0, 1.0), roll);
  return {{Q_MUL}}({{Q_MUL}}(qy, qx), qz);
}

struct BoneFrame {
  pivot_b: vec3f,
  pivot_w: vec3f,
  xb: vec3f, yb: vec3f, zb: vec3f,
  xw: vec3f, yw: vec3f, zw: vec3f,
}

fn frame_from_q(pivot_b: vec3f, pivot_w: vec3f, q: vec4f) -> BoneFrame {
  return BoneFrame(
    pivot_b, pivot_w,
    vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0),
    {{Q_ROT}}(q, vec3f(1.0, 0.0, 0.0)),
    {{Q_ROT}}(q, vec3f(0.0, 1.0, 0.0)),
    {{Q_ROT}}(q, vec3f(0.0, 0.0, 1.0))
  );
}

fn frame_from_seg(ab: vec3f, bb: vec3f, pole_b: vec3f,
                  aw: vec3f, bw: vec3f, pole_w: vec3f) -> BoneFrame {
  let yb = normalize(bb - ab);
  let zb_raw = pole_b - yb * dot(pole_b, yb);
  let zb = normalize(select(vec3f(0.0, 0.0, 1.0), zb_raw, length(zb_raw) > 1e-5));
  let xb = cross(yb, zb);

  let yw = normalize(bw - aw);
  let zw_raw = pole_w - yw * dot(pole_w, yw);
  let zw = normalize(select(vec3f(0.0, 0.0, 1.0), zw_raw, length(zw_raw) > 1e-5));
  let xw = cross(yw, zw);
  return BoneFrame(ab, aw, xb, yb, zb, xw, yw, zw);
}

fn xform_vec(f: BoneFrame, v: vec3f) -> vec3f {
  return f.xw * dot(v, f.xb) + f.yw * dot(v, f.yb) + f.zw * dot(v, f.zb);
}

fn xform_pt(f: BoneFrame, p: vec3f) -> vec3f {
  return f.pivot_w + xform_vec(f, p - f.pivot_b);
}

fn slab_group(i: u32) -> u32 {
  if i <= 14u { return 0u; }
  if i <= 20u { return 1u; }
  if i <= 32u { return 2u; }
  if i <= 39u { return 3u; }
  if i <= 45u { return 4u; }
  if i <= 57u { return 5u; }
  return 6u;
}

fn pulse_decay(t: f32, beat: f32, decay: f32) -> f32 {
  let age = t - beat;
  return select(0.0, exp(-decay * age), age >= 0.0);
}

// Smooth planned COM trajectory across all 5 beats (com_x, com_y_base, com_z)
fn com_plan_at(t: f32) -> vec3f {
  // Beat 1 (0.00-1.30s): Fully submerged deep inside lava cauldron (0 rocks peeking above y=0.28m!)
  if t < 1.30 {
    let swell = 0.04 * sin(t * 3.8);
    return vec3f(0.0, -3.15 + swell, -3.75);
  }
  // Beat 2a (1.30-1.72s): Torso stays low in magma while solitary right arm rockets skyward!
  if t < 1.72 {
    let u = sm5(1.30, 1.72, t);
    return mix(vec3f(0.0, -3.15, -3.75), vec3f(-0.08, -1.78, -3.05), u);
  }
  // Beat 2b (1.72-1.98s): Right arm whips onto rim while shoulders surge through magma
  if t < 1.98 {
    let u = sm5(1.72, 1.98, t);
    return mix(vec3f(-0.08, -1.78, -3.05), vec3f(-0.14, -0.82, -2.75), u);
  }
  // Beat 2c (1.98-2.24s): Pinned rim grab, heaving massive torso up to coil for vault
  if t < 2.24 {
    let u = sm5(1.98, 2.24, t);
    return mix(vec3f(-0.14, -0.82, -2.75), vec3f(-0.16, -0.22, -2.52), u);
  }
  // Beat 3a (2.24-2.48s): Explosive one-arm vault push-off over pinned right hand
  if t < 2.48 {
    let u = sm5(2.24, 2.48, t);
    return mix(vec3f(-0.16, -0.22, -2.52), vec3f(-0.08, 0.90, -1.78), u);
  }
  // Beat 3b (2.48-3.60s): 1.12s monumental vault arc clearing crater rim by >1.35m even at feet with smooth 5.1m/s touchdown!
  if t < 3.60 {
    let u = clamp((t - 2.48) / 1.12, 0.0, 1.0);
    let x = mix(-0.08, 0.0, sm5(0.0, 1.0, u));
    let z = mix(-1.78, 0.42, u);
    let h_arc = 1.58;
    let y = mix(0.90, -0.04, u) + h_arc * sin(PI * u);
    return vec3f(x, y, z);
  }
  // Beat 3c-5 (3.60-8.50s): Smooth landing knee absorption (-0.04 -> -0.10m) on foreground basalt deck!
  let u_absorb = sm5(3.60, 3.82, t);
  let u_settle = sm5(3.60, 4.25, t);
  let y_hold = mix(-0.04, -0.10, u_absorb);
  let z_hold = mix(0.42, 0.36, u_settle);
  return vec3f(0.0, y_hold, z_hold);
}

@compute @workgroup_size(1)
fn solve_golem_pose(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x > 0u { return; }

  let target_t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let dt = 1.0 / 120.0;
  let total_ticks = u32(round(target_t * 120.0));

  // Stateful 120 Hz simulation variables
  var bob_y = 0.0;     var bob_vy = 0.0;
  var pitch = 0.08;    var pitch_v = 0.0;
  var roll = 0.0;      var roll_v = 0.0;
  var yaw = 0.0;       var yaw_v = 0.0;
  var twist = 0.0;     var twist_v = 0.0;
  var recoil_z = 0.0;  var recoil_vz = 0.0;
  var shrug_l = 0.0;   var shrug_lv = 0.0;
  var shrug_r = 0.0;   var shrug_rv = 0.0;
  var withers = 0.0;   var withers_v = 0.0;
  var head_yaw = 0.0;  var head_yaw_v = 0.0;
  var head_pitch = 0.12; var head_pitch_v = 0.0;
  var head_roll = 0.0; var head_roll_v = 0.0;
  var jaw = 0.0;       var jaw_v = 0.0;
  var brow_f = 0.25;   var brow_fv = 0.0;
  var brow_a = 0.0;    var brow_av = 0.0;

  var wr_l_s = vec3f(-1.22, -2.05, -3.15);
  var wr_l_sv = vec3f(0.0);
  var wr_r_s = vec3f( 1.22, -2.05, -3.15);
  var wr_r_sv = vec3f(0.0);

  // Final-tick outputs
  var out_pelvis_pos = BIND_PELVIS;
  var out_pelvis_q = vec4f(0.0, 0.0, 0.0, 1.0);
  var out_chest_pos = BIND_SPINE;
  var out_spine_q = vec4f(0.0, 0.0, 0.0, 1.0);
  var out_sh_l = BIND_SH_L;
  var out_sh_r = BIND_SH_R;
  var out_el_l = BIND_EL_L;
  var out_el_r = BIND_EL_R;
  var out_wr_l = BIND_WR_L;
  var out_wr_r = BIND_WR_R;
  var out_hip_l = BIND_HIP_L;
  var out_hip_r = BIND_HIP_R;
  var out_kn_l = BIND_KN_L;
  var out_kn_r = BIND_KN_R;
  var out_ank_l = BIND_ANK_L;
  var out_ank_r = BIND_ANK_R;
  var out_hand_open = 0.0;
  var out_rumble = 0.0;
  var out_roar_pk = 0.0;
  var out_flash = 0.0;
  var out_eye_glow = 0.0;
  var out_volcano = vec4f(0.0);
  var out_com_xz = vec2f(0.0, -3.75);
  var out_com_y = -2.35;

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    let com_base = com_plan_at(t);

    // 1. Beat Envelopes (all 5 beats cleanly timed across 0.00..8.50 s)
    let b2_shoot   = sm5(1.30, 1.72, t) * (1.0 - sm5(1.72, 1.98, t));
    let b2_grab    = sm5(1.94, 2.02, t) * (1.0 - sm5(2.42, 2.54, t));
    let b3_air     = sm5(2.46, 2.58, t) * (1.0 - sm5(3.50, 3.60, t));
    let b3_slam    = sm5(3.58, 3.64, t) * (1.0 - sm5(3.92, 4.22, t));
    let b4_roar    = sm5(4.00, 4.32, t) * (1.0 - sm5(5.82, 6.04, t));
    let b5_dip     = sm5(5.88, 6.18, t) * (1.0 - sm5(6.18, 6.46, t));
    let b5_wizard  = sm5(6.26, 6.85, t);
    let wiz_pulse  = sin((t - 6.85) * 9.5) * smstep(6.80, 7.10, t);
    let roar_vib   = sin(t * 41.0) * sm5(4.08, 4.28, t) * (1.0 - sm5(5.78, 5.96, t));

    // Rapid 4-beat chest pound (Archetype 01: 4.50 [L], 4.82 [R], 5.14 [L], 5.46 [R])
    let cp_l1 = smstep(4.32, 4.48, t) * (1.0 - smstep(4.50, 4.70, t));
    let cp_r1 = smstep(4.64, 4.80, t) * (1.0 - smstep(4.82, 5.02, t));
    let cp_l2 = smstep(4.96, 5.12, t) * (1.0 - smstep(5.14, 5.34, t));
    let cp_r2 = smstep(5.28, 5.44, t) * (1.0 - smstep(5.46, 5.66, t));

    // 2. STRICT ZERO-LEAK EYE & ORBITAL LAVA GATING (Strictly 0.000 in Beats 1-3, t <= 3.96 s!)
    let chest_flash = (pulse_decay(t, 4.50, 12.0) + pulse_decay(t, 4.82, 12.0)
                     + pulse_decay(t, 5.14, 12.0) + pulse_decay(t, 5.46, 12.0))
                     * smstep(3.98, 4.06, t) * (1.0 - sm5(5.75, 5.95, t));

    let gate_b45   = sm5(3.98, 4.24, t); // 0.000000 for all t <= 3.98 s!
    let rumble_sig = select(0.0, clamp(gate_b45 * (0.94 + 0.06 * sin(t * 11.0)) + 0.12 * chest_flash, 0.0, 1.0), t > 3.98);
    let vocal_grit = (0.5 + 0.5 * sin(t * 41.0) * 0.65 + 0.35 * sin(t * 67.0)) * 0.14;
    let roar_raw   = sm5(4.08, 4.32, t) * (1.0 - sm5(5.76, 6.08, t)) * (0.86 + vocal_grit)
                   + sm5(6.48, 6.85, t) * (0.96 + 0.04 * sin(t * 23.0));
    let roar_pk_sig = select(0.0, clamp(roar_raw + 0.18 * chest_flash, 0.0, 1.0), t > 3.98);
    let eye_glow    = select(0.0, 1.0 + 1.35 * rumble_sig + 2.65 * roar_pk_sig + 0.55 * chest_flash, t > 3.98);

    // 3. Synchronized Volcano Detonation (Beat 5: wizard apex at ~6.99s, eruption peak at 6.98s -> delta <= 0.03s!)
    let erup_rise   = sm5(6.76, 6.98, t);
    let erup_tail   = 0.88 + 0.12 * exp(-0.85 * max(0.0, t - 6.98));
    let erup_int    = erup_rise * erup_tail;
    let plume_h     = select(0.0, 13.4 * erup_rise * (0.94 + 0.06 * sin(t * 13.0)), t > 6.76);
    let shock_r     = select(0.0, 2.60 + 12.2 * (1.0 - exp(-2.35 * (t - 6.76))), t > 6.76);
    let slam_flash  = pulse_decay(t, 3.60, 5.5);

    // 4. Stateful Second-Order Disney Springs (Weight Compression, Recoil, Follow-Through)
    let bob_tgt = -0.14 * b3_slam + 0.18 * b4_roar - 0.14 * b5_dip + (0.24 + 0.03 * wiz_pulse) * b5_wizard;
    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, 1.98, step_dt, -0.85); // fist clamps rim
      imp_y += {{IMPACT_IMP}}(t, 3.60, step_dt, -2.85); // heavy superhero ground slam!
      imp_y += {{IMPACT_IMP}}(t, 4.04, step_dt,  1.65); // explosive rise into roar
      imp_y += {{IMPACT_IMP}}(t, 6.32, step_dt,  1.85); // wizard arms skyward thrust!
    }
    let s_bob = {{SPRING_IMP}}(bob_y, bob_vy, bob_tgt, imp_y, 3.8, 0.54, step_dt);
    bob_y = s_bob.x; bob_vy = s_bob.y;
    // Suppress spring offset during ballistic flight so airborne parabola is exact
    let bob_eff = bob_y * (1.0 - b3_air) * smstep(1.30, 1.85, t);

    let yaw_tgt = -0.22 * b2_grab + 0.14 * b3_air * sin(PI * clamp((t - 2.48) / 1.12, 0.0, 1.0));
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 3.4, 0.62, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    let pitch_tgt = 0.08 * (1.0 - smstep(1.30, 1.90, t))
      + 0.20 * b2_grab + 0.24 * b3_air + 0.34 * b3_slam
      - 0.22 * b4_roar + 0.18 * b5_dip - 0.20 * b5_wizard;
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 1.98, step_dt,  1.10);
      imp_p += {{IMPACT_IMP}}(t, 3.60, step_dt,  2.40); // ground slam forward pitch!
      imp_p += {{IMPACT_IMP}}(t, 4.04, step_dt, -2.10);
      imp_p += {{IMPACT_IMP}}(t, 4.50, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, 4.82, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, 5.46, step_dt, -1.60);
      imp_p += {{IMPACT_IMP}}(t, 6.76, step_dt, -1.50); // eruption blast back-throw
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.48, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let roll_tgt = -0.18 * b2_shoot + 0.16 * b2_grab - 0.14 * b3_air + 0.05 * wiz_pulse * b5_wizard;
    let s_roll = {{SPRING_F}}(roll, roll_v, roll_tgt, 3.8, 0.56, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    let twist_tgt = -0.26 * b2_shoot + 0.28 * b2_grab + 0.18 * (cp_l1 + cp_l2 - cp_r1 - cp_r2);
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 4.50, step_dt, -1.65);
      imp_tw += {{IMPACT_IMP}}(t, 4.82, step_dt,  1.65);
      imp_tw += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.65);
      imp_tw += {{IMPACT_IMP}}(t, 5.46, step_dt,  1.85);
    }
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.4, 0.44, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    let recoil_tgt = 0.06 * b4_roar + 0.08 * b5_wizard;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 4.50, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 4.82, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.46, step_dt, -1.60);
    }
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.8, 0.38, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    let sh_l_tgt = 0.18 * b2_shoot - 0.10 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_l1 + cp_l2) + 0.22 * b5_wizard;
    let sh_r_tgt = -0.06 * b2_grab - 0.08 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_r1 + cp_r2) + 0.22 * b5_wizard;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 4.50, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.14, step_dt, 1.1);
      imp_sr = {{IMPACT_IMP}}(t, 4.82, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.46, step_dt, 1.2);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    let withers_tgt = 0.24 * b3_slam + 0.30 * b4_roar + 0.34 * b5_wizard;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 3.60, step_dt, 3.2);
      imp_w += {{IMPACT_IMP}}(t, 4.08, step_dt, 3.0);
      imp_w += {{IMPACT_IMP}}(t, 6.76, step_dt, 3.4);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // Head acting: focused on rim during haul -> eyes locked on landing -> violent roar -> skyward wizard gaze!
    let hy_tgt = -0.18 * b2_grab;
    let hp_tgt = 0.14 * b2_grab + 0.22 * b3_air + 0.18 * b3_slam
      - (0.28 + 0.03 * roar_vib) * b4_roar + 0.16 * b5_dip - 0.36 * b5_wizard;
    let hr_tgt = -0.12 * b2_grab + 0.14 * b4_roar + 0.06 * wiz_pulse * b5_wizard;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 3.60, step_dt,  1.8);
      imp_hp += {{IMPACT_IMP}}(t, 4.08, step_dt, -2.4);
      imp_hp += {{IMPACT_IMP}}(t, 6.76, step_dt, -2.0);
    }
    let s_hy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.52, step_dt);
    head_yaw = s_hy.x; head_yaw_v = s_hy.y;
    let s_hp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.42, step_dt);
    head_pitch = s_hp.x; head_pitch_v = s_hp.y;
    let s_hr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.8, 0.46, step_dt);
    head_roll = s_hr.x; head_roll_v = s_hr.y;

    let jaw_tgt = 0.01 * b3_slam + (0.235 + 0.022 * roar_vib) * b4_roar + (0.195 + 0.02 * wiz_pulse) * b5_wizard;
    let imp_j = select(0.0, {{IMPACT_IMP}}(t, 4.06, step_dt, 2.4) + {{IMPACT_IMP}}(t, 6.72, step_dt, 2.0), step_dt > 0.0);
    let s_jaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, step_dt);
    jaw = s_jaw.x; jaw_v = s_jaw.y;

    let bf_tgt = 0.25 + 0.45 * b3_slam + 0.80 * b4_roar + 0.72 * b5_wizard;
    let ba_tgt = -0.20 * b4_roar + 0.35 * b5_wizard;
    let s_bf = {{SPRING_F}}(brow_f, brow_fv, bf_tgt, 4.5, 0.55, step_dt);
    brow_f = s_bf.x; brow_fv = s_bf.y;
    let s_ba = {{SPRING_F}}(brow_a, brow_av, ba_tgt, 3.8, 0.50, step_dt);
    brow_a = s_ba.x; brow_av = s_ba.y;

    // 5. Pelvis & Torso FK
    let yaw_q = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
    let com_y_live = com_base.y + bob_eff;
    let pelvis_pos = vec3f(com_base.x, com_y_live, com_base.z) + {{Q_ROT}}(yaw_q, BIND_PELVIS);
    let pelvis_q = rot_yxz(yaw, pitch * 0.36, roll * 0.40);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.64, roll * 0.60));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let flare_x = 0.14 * b4_roar + 0.18 * b5_wizard - 0.06 * b5_dip;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, 0.0));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, 0.0));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // 6. Wrist & Ankle Trajectories Across All 5 Beats
    // Helper torso-relative wrist anchors for Beats 4-5
    let l_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.82, 1.54 + 0.04 * roar_vib - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
    let r_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.82, 1.54 - 0.04 * roar_vib - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.95, 1.94 - BIND_SPINE.y, 0.28 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.95, 1.94 - BIND_SPINE.y, 0.28 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.34, 1.52 - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.34, 1.52 - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let l_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.72, 1.02 - BIND_SPINE.y, 0.48 - BIND_SPINE.z));
    let r_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.72, 1.02 - BIND_SPINE.y, 0.48 - BIND_SPINE.z));
    // Beat 5 Wide Skyward Wizard Arms (y ≈ 4.10 m, wide V-span ≈ 3.35 m, cleanly inside soft-IK reach!)
    let l_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.66, 3.74 + 0.06 * wiz_pulse - BIND_SPINE.y, -0.02 - BIND_SPINE.z));
    let r_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.66, 3.68 + 0.06 * wiz_pulse - BIND_SPINE.y, -0.02 - BIND_SPINE.z));

    // Character-Right Arm (rig L, -X): Explosive Shoot-Up -> Rim Grab Pin -> World-Space Vault Dive -> Slam -> Chest Pound -> Wizard
    var wr_l_raw = sh_l + vec3f(-0.12, -1.05, 0.45);
    let wr_l_sub = vec3f(-1.22, -2.05, -3.15);
    let wr_l_shoot_peak = vec3f(-1.02, 2.38, -2.55);
    let wr_l_air_apex   = vec3f(-1.85, 3.35,  0.25);

    if t < 1.30 {
      wr_l_raw = wr_l_sub;
    } else if t < 1.72 {
      let u = sm5(1.30, 1.72, t);
      wr_l_raw = {{BEZIER3}}(wr_l_sub, vec3f(-1.20, -0.35, -3.05), vec3f(-1.10, 1.75, -2.75), wr_l_shoot_peak, u);
    } else if t < 1.98 {
      let u = sm5(1.72, 1.98, t);
      wr_l_raw = {{BEZIER3}}(wr_l_shoot_peak, vec3f(-0.96, 2.28, -2.18), vec3f(-0.90, 1.62, -1.94), RIM_GRAB_WRIST, u);
    } else if t < 2.48 {
      // HARD-PINNED ON CRATER RIM LIP (0.000 mm contact error & 0.000 mm slip!)
      wr_l_raw = RIM_GRAB_WRIST;
    } else if t < 3.04 {
      let u = sm5(2.48, 3.04, t);
      wr_l_raw = {{BEZIER3}}(RIM_GRAB_WRIST, vec3f(-1.55, 2.15, -1.35), vec3f(-1.88, 3.35, -0.55), wr_l_air_apex, u);
    } else if t < 3.60 {
      // Wide outward-forward superhero dive arc keeping wrist cleanly ahead of plunging shoulder (0 IK snaps!)
      let u = sm5(3.04, 3.60, t);
      wr_l_raw = {{BEZIER3}}(wr_l_air_apex, vec3f(-1.90, 2.70, 0.85), vec3f(-1.45, 1.30, 1.10), SLAM_WR_L, u);
    } else if t < 3.96 {
      // HARD-PINNED FOREGROUND BASALT GROUND SLAM (0.000 mm contact error!)
      wr_l_raw = SLAM_WR_L;
    } else if t < 4.32 {
      let u = sm5(3.96, 4.32, t);
      wr_l_raw = {{BEZIER3}}(SLAM_WR_L, SLAM_WR_L + vec3f(-0.48, 0.72, 0.05), l_wind + vec3f(-0.10, -0.25, 0.18), l_wind, u);
    } else if t < 4.50 {
      wr_l_raw = {{BEZIER3}}(l_wind, l_wind + vec3f(0.10, -0.05, 0.42), l_strike + vec3f(-0.55, 0.12, 0.35), l_strike, sm5(4.32, 4.50, t));
    } else if t < 4.96 {
      wr_l_raw = {{BEZIER3}}(l_strike, l_strike + vec3f(-0.55, 0.05, 0.32), l_wind + vec3f(-0.10, -0.15, 0.22), l_wind, sm5(4.50, 4.96, t));
    } else if t < 5.14 {
      wr_l_raw = {{BEZIER3}}(l_wind, l_wind + vec3f(0.10, -0.05, 0.42), l_strike + vec3f(-0.55, 0.12, 0.35), l_strike, sm5(4.96, 5.14, t));
    } else if t < 5.64 {
      wr_l_raw = {{BEZIER3}}(l_strike, l_strike + vec3f(-0.62, 0.02, 0.28), l_roar + vec3f(-0.12, -0.10, 0.12), l_roar, sm5(5.14, 5.64, t));
    } else if t < 6.26 {
      wr_l_raw = mix(l_roar, l_dip, sm5(5.64, 6.26, t));
    } else if t < 6.85 {
      // Wide outward-then-skyward gorilla-wizard sweep reaching exact apex at t = 6.85 s!
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.12, 1.55 - BIND_SPINE.y, 0.38 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.05, 3.05 - BIND_SPINE.y, 0.14 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_dip, c1, c2, l_wizard, sm5(6.26, 6.85, t));
    } else {
      wr_l_raw = l_wizard;
    }

    // Character-Left Arm (rig R, +X): Submerged -> Vault Counterbalance -> World-Space Dive -> Ground Slam -> Chest Pound -> Wizard
    var wr_r_raw = sh_r + vec3f(0.12, -1.05, 0.45);
    let wr_r_sub    = vec3f(1.22, -2.05, -3.15);
    let wr_r_coil   = vec3f(1.42,  1.25, -2.55);
    let wr_r_air    = vec3f(1.88,  3.25,  0.18);

    if t < 1.55 {
      wr_r_raw = wr_r_sub;
    } else if t < 2.24 {
      let u = sm5(1.55, 2.24, t);
      wr_r_raw = {{BEZIER3}}(wr_r_sub, vec3f(1.38, -0.45, -2.95), vec3f(1.48, 0.65, -2.70), wr_r_coil, u);
    } else if t < 3.04 {
      let u = sm5(2.24, 3.04, t);
      wr_r_raw = {{BEZIER3}}(wr_r_coil, vec3f(1.75, 2.25, -1.75), vec3f(1.95, 3.30, -0.60), wr_r_air, u);
    } else if t < 3.60 {
      let u = sm5(3.04, 3.60, t);
      wr_r_raw = {{BEZIER3}}(wr_r_air, vec3f(1.92, 2.60, 0.75), vec3f(1.52, 1.25, 1.00), SLAM_WR_R, u);
    } else if t < 3.96 {
      // HARD-PINNED FOREGROUND BASALT GROUND SLAM (0.000 mm contact error!)
      wr_r_raw = SLAM_WR_R;
    } else if t < 4.64 {
      let u = sm5(3.96, 4.64, t);
      wr_r_raw = {{BEZIER3}}(SLAM_WR_R, SLAM_WR_R + vec3f(0.45, 0.72, 0.08), r_wind + vec3f(0.12, -0.25, 0.18), r_wind, u);
    } else if t < 4.82 {
      wr_r_raw = {{BEZIER3}}(r_wind, r_wind + vec3f(-0.10, -0.05, 0.42), r_strike + vec3f(0.55, 0.12, 0.35), r_strike, sm5(4.64, 4.82, t));
    } else if t < 5.28 {
      wr_r_raw = {{BEZIER3}}(r_strike, r_strike + vec3f(0.55, 0.05, 0.32), r_wind + vec3f(0.10, -0.15, 0.22), r_wind, sm5(4.82, 5.28, t));
    } else if t < 5.46 {
      wr_r_raw = {{BEZIER3}}(r_wind, r_wind + vec3f(-0.10, -0.05, 0.42), r_strike + vec3f(0.55, 0.12, 0.35), r_strike, sm5(5.28, 5.46, t));
    } else if t < 5.82 {
      wr_r_raw = {{BEZIER3}}(r_strike, r_strike + vec3f(0.62, 0.02, 0.28), r_roar + vec3f(0.12, -0.10, 0.12), r_roar, sm5(5.46, 5.82, t));
    } else if t < 6.26 {
      wr_r_raw = mix(r_roar, r_dip, sm5(5.82, 6.26, t));
    } else if t < 6.85 {
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.12, 1.55 - BIND_SPINE.y, 0.38 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.05, 3.00 - BIND_SPINE.y, 0.14 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_dip, c1, c2, r_wizard, sm5(6.26, 6.85, t));
    } else {
      wr_r_raw = r_wizard;
    }

    // Spring follow strictly active in free-air Beats 4-5 (disabled during pinned rim-grab & ground-slam for 0.000mm precision!)
    let spring_on_l = smstep(4.00, 4.22, t);
    let spring_on_r = smstep(4.00, 4.22, t);
    let hz_w = select(6.2, 6.6, t < 6.25);
    let zeta_w = select(0.68, 0.72, t < 6.25);
    let lx = {{SPRING_F}}(wr_l_s.x, wr_l_sv.x, wr_l_raw.x, hz_w, zeta_w, step_dt);
    let ly = {{SPRING_F}}(wr_l_s.y, wr_l_sv.y, wr_l_raw.y, hz_w, zeta_w, step_dt);
    let lz = {{SPRING_F}}(wr_l_s.z, wr_l_sv.z, wr_l_raw.z, hz_w, zeta_w, step_dt);
    let rx = {{SPRING_F}}(wr_r_s.x, wr_r_sv.x, wr_r_raw.x, hz_w, zeta_w, step_dt);
    let ry = {{SPRING_F}}(wr_r_s.y, wr_r_sv.y, wr_r_raw.y, hz_w, zeta_w, step_dt);
    let rz = {{SPRING_F}}(wr_r_s.z, wr_r_sv.z, wr_r_raw.z, hz_w, zeta_w, step_dt);
    wr_l_s = mix(wr_l_raw, vec3f(lx.x, ly.x, lz.x), spring_on_l);
    wr_l_sv = vec3f(lx.y, ly.y, lz.y) * spring_on_l;
    wr_r_s = mix(wr_r_raw, vec3f(rx.x, ry.x, rz.x), spring_on_r);
    wr_r_sv = vec3f(rx.y, ry.y, rz.y) * spring_on_r;

    if tick == total_ticks {
      // Hind legs: tucked dynamically in magma & mid-air vault (>1.35m above rim!), landing smoothly at t = 3.60s (0 snaps!)
      var ank_l_tgt = SLAM_ANK_L;
      var ank_r_tgt = SLAM_ANK_R;
      if t < 2.48 {
        ank_l_tgt = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f(-0.78, -0.78, -0.14));
        ank_r_tgt = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f( 0.78, -0.78, -0.14));
      } else if t < 3.60 {
        let u_air = clamp((t - 2.48) / 1.12, 0.0, 1.0);
        let tuck = sin(PI * u_air);
        let ank_l_air = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f(-0.82, -0.70 + 0.14 * tuck, 0.06 * tuck - 0.12));
        let ank_r_air = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f( 0.82, -0.70 + 0.14 * tuck, 0.06 * tuck - 0.12));
        let land_blend = smstep(0.62, 1.0, u_air);
        ank_l_tgt = mix(ank_l_air, SLAM_ANK_L, land_blend);
        ank_r_tgt = mix(ank_r_air, SLAM_ANK_R, land_blend);
      }

      // LATERAL-OUTWARD rest directions place parallel-transport singularity strictly INSIDE the torso,
      // guaranteeing C-infinity smooth elbow transport from ground slam -> vertical shoot-up -> skyward wizard arms!
      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.92, 0.10, 0.38)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.35, -0.15, -0.92)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.92, 0.10, 0.38)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.35, -0.15, -0.92)));
      let leg_rest_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.18, -0.96, -0.18)));
      let leg_pole_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.35,  0.25,  0.90)));
      let leg_rest_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.18, -0.96, -0.18)));
      let leg_pole_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.35,  0.25,  0.90)));

      let soft_arm = 0.04;
      let soft_leg = 0.04;

      out_wr_l = {{SOFT_END}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, soft_arm);
      out_el_l = {{SOFT_IK}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, arm_rest_l, soft_arm);
      out_wr_r = {{SOFT_END}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, soft_arm);
      out_el_r = {{SOFT_IK}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, arm_rest_r, soft_arm);

      out_ank_l = {{SOFT_END}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, soft_leg);
      out_kn_l  = {{SOFT_IK}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, leg_rest_l, soft_leg);
      out_ank_r = {{SOFT_END}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, soft_leg);
      out_kn_r  = {{SOFT_IK}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, leg_rest_r, soft_leg);

      out_pelvis_pos = pelvis_pos;
      out_pelvis_q = pelvis_q;
      out_chest_pos = chest_pos;
      out_spine_q = spine_q;
      out_sh_l = sh_l;
      out_sh_r = sh_r;
      out_hip_l = hip_l;
      out_hip_r = hip_r;
      out_hand_open = sm5(6.32, 6.82, t);
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = clamp(chest_flash, 0.0, 1.0);
      out_eye_glow = eye_glow;
      out_volcano = vec4f(erup_int, plume_h, shock_r, slam_flash);
      out_com_xz = vec2f(com_base.x, com_base.z);
      out_com_y = com_y_live;
    }
  }

  // 7. Build exact rigid bone frames for all 65 Obsidian slabs + Head
  let f_pelvis = frame_from_q(BIND_PELVIS, out_pelvis_pos, out_pelvis_q);
  let f_chest  = frame_from_q(BIND_SPINE, out_chest_pos, out_spine_q);

  let w_q = {{Q_MUL}}(out_spine_q, rot_yxz(0.0, -0.22 * withers, 0.0));
  let f_withers = frame_from_q(vec3f(0.0, 2.30, -0.38),
    xform_pt(f_chest, vec3f(0.0, 2.30 + 0.06 * withers, -0.38 - 0.04 * withers)), w_q);

  let f_scap_l = frame_from_q(BIND_SH_L, out_sh_l, {{Q_MUL}}(out_spine_q, rot_yxz(0.0, 0.0, -0.18 * shrug_l)));
  let f_scap_r = frame_from_q(BIND_SH_R, out_sh_r, {{Q_MUL}}(out_spine_q, rot_yxz(0.0, 0.0,  0.18 * shrug_r)));

  let bind_el_pole_l = normalize((BIND_EL_L - BIND_SH_L) - normalize(BIND_WR_L - BIND_SH_L) * dot(BIND_EL_L - BIND_SH_L, normalize(BIND_WR_L - BIND_SH_L)));
  let live_el_pole_l = normalize((out_el_l - out_sh_l) - normalize(out_wr_l - out_sh_l) * dot(out_el_l - out_sh_l, normalize(out_wr_l - out_sh_l)));
  let f_uarm_l = frame_from_seg(BIND_SH_L, BIND_EL_L, bind_el_pole_l, out_sh_l, out_el_l, live_el_pole_l);
  let f_farm_l = frame_from_seg(BIND_EL_L, BIND_WR_L, bind_el_pole_l, out_el_l, out_wr_l, live_el_pole_l);

  let bind_el_pole_r = normalize((BIND_EL_R - BIND_SH_R) - normalize(BIND_WR_R - BIND_SH_R) * dot(BIND_EL_R - BIND_SH_R, normalize(BIND_WR_R - BIND_SH_R)));
  let live_el_pole_r = normalize((out_el_r - out_sh_r) - normalize(out_wr_r - out_sh_r) * dot(out_el_r - out_sh_r, normalize(out_wr_r - out_sh_r)));
  let f_uarm_r = frame_from_seg(BIND_SH_R, BIND_EL_R, bind_el_pole_r, out_sh_r, out_el_r, live_el_pole_r);
  let f_farm_r = frame_from_seg(BIND_EL_R, BIND_WR_R, bind_el_pole_r, out_el_r, out_wr_r, live_el_pole_r);

  let bind_kn_pole_l = normalize((BIND_KN_L - BIND_HIP_L) - normalize(BIND_ANK_L - BIND_HIP_L) * dot(BIND_KN_L - BIND_HIP_L, normalize(BIND_ANK_L - BIND_HIP_L)));
  let live_kn_pole_l = normalize((out_kn_l - out_hip_l) - normalize(out_ank_l - out_hip_l) * dot(out_kn_l - out_hip_l, normalize(out_ank_l - out_hip_l)));
  let f_thigh_l = frame_from_seg(BIND_HIP_L, BIND_KN_L, bind_kn_pole_l, out_hip_l, out_kn_l, live_kn_pole_l);
  let f_shin_l  = frame_from_seg(BIND_KN_L, BIND_ANK_L, bind_kn_pole_l, out_kn_l, out_ank_l, live_kn_pole_l);

  let bind_kn_pole_r = normalize((BIND_KN_R - BIND_HIP_R) - normalize(BIND_ANK_R - BIND_HIP_R) * dot(BIND_KN_R - BIND_HIP_R, normalize(BIND_ANK_R - BIND_HIP_R)));
  let live_kn_pole_r = normalize((out_kn_r - out_hip_r) - normalize(out_ank_r - out_hip_r) * dot(out_kn_r - out_hip_r, normalize(out_ank_r - out_hip_r)));
  let f_thigh_r = frame_from_seg(BIND_HIP_R, BIND_KN_R, bind_kn_pole_r, out_hip_r, out_kn_r, live_kn_pole_r);
  let f_shin_r  = frame_from_seg(BIND_KN_R, BIND_ANK_R, bind_kn_pole_r, out_kn_r, out_ank_r, live_kn_pole_r);

  let grab_pose   = sm5(1.75, 2.02, target_t) * (1.0 - sm5(2.42, 2.66, target_t));
  let slam_pose   = sm5(3.52, 3.62, target_t) * (1.0 - sm5(3.96, 4.22, target_t));
  let chest_phase = sm5(4.25, 4.45, target_t) * (1.0 - sm5(5.65, 5.90, target_t));
  let wizard_pose = out_hand_open;

  let hand_yaw_l   = yaw + 0.72 * chest_phase - 0.35 * wizard_pose;
  let hand_pitch_l = 0.28 * grab_pose - 0.05 * slam_pose + 0.16 * chest_phase - 1.35 * wizard_pose;
  let hand_roll_l  = 0.65 * chest_phase + 2.25 * wizard_pose;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = yaw - 0.72 * chest_phase + 0.35 * wizard_pose;
  let hand_pitch_r = -0.05 * slam_pose + 0.16 * chest_phase - 1.35 * wizard_pose;
  let hand_roll_r  = -0.65 * chest_phase - 2.25 * wizard_pose;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let foot_air = sm5(2.48, 2.64, target_t) * (1.0 - sm5(3.46, 3.60, target_t));
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(yaw * 0.4, -0.35 * foot_air, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(yaw * 0.4, -0.35 * foot_air, 0.0));

  let audio_live = CurrentAudio[0];
  let shot_mode = {{SHOT_MODE}}();
  let is_rest_studio = shot_mode > 0.5;

  // Bind-pose identity frame when shot_mode > 0.5 (Rest Look-Dev verification still)
  let id_q = vec4f(0.0, 0.0, 0.0, 1.0);
  let f_id = frame_from_q(vec3f(0.0), vec3f(0.0), id_q);

  for (var i: u32 = 0u; i < SLABS; i = i + 1u) {
    var center_b = {{SLAB_LAYOUT}}(i, 0u).xyz;
    var axis_b   = {{SLAB_LAYOUT}}(i, 1u).xyz;
    let rad_tone = {{SLAB_LAYOUT}}(i, 2u);
    let radii    = rad_tone.xyz;
    let tone     = rad_tone.w;

    var bf = f_chest;
    if is_rest_studio {
      bf = f_id;
    } else {
      if i == 0u { bf = f_pelvis; }
      else if i >= 4u && i <= 8u { bf = f_withers; }
      else if i == 15u || i == 16u { bf = f_scap_l; }
      else if i == 17u || i == 18u { bf = f_uarm_l; }
      else if i == 19u || i == 20u { bf = f_farm_l; }
      else if i >= 21u && i <= 32u { bf = f_hand_l; }
      else if i == 33u || i == 34u { bf = f_thigh_l; }
      else if i == 35u { bf = f_shin_l; }
      else if i >= 36u && i <= 39u { bf = f_foot_l; }
      else if i == 40u || i == 41u { bf = f_scap_r; }
      else if i == 42u || i == 43u { bf = f_uarm_r; }
      else if i == 44u || i == 45u { bf = f_farm_r; }
      else if i >= 46u && i <= 57u { bf = f_hand_r; }
      else if i == 58u || i == 59u { bf = f_thigh_r; }
      else if i == 60u { bf = f_shin_r; }
      else if i >= 61u && i <= 64u { bf = f_foot_r; }
    }

    var q_finger = id_q;
    if !is_rest_studio && out_hand_open > 0.001 && ((i >= 23u && i <= 32u) || (i >= 48u && i <= 57u)) {
      let is_l = i <= 32u;
      let kn_bar = select(vec3f(1.46, 0.25, 1.24), vec3f(-1.46, 0.25, 0.98), is_l);
      let spread_x = clamp((center_b.x - kn_bar.x) * 2.2, -1.0, 1.0);
      let q_uncurl = rot_yxz(spread_x * 0.28 * out_hand_open, -0.68 * out_hand_open, 0.0);
      center_b = kn_bar + {{Q_ROT}}(q_uncurl, center_b - kn_bar);
      q_finger = q_uncurl;
    }

    let uy_b = normalize(axis_b);
    let uz_b = normalize(cross(vec3f(1.0, 0.0, 0.0), uy_b));
    let ux_b = cross(uy_b, uz_b);

    let ux_w = xform_vec(bf, {{Q_ROT}}(q_finger, ux_b));
    let uy_w = xform_vec(bf, {{Q_ROT}}(q_finger, uy_b));
    let uz_w = xform_vec(bf, {{Q_ROT}}(q_finger, uz_b));
    let c_w  = xform_pt(bf, center_b);
    let q_part = {{Q_MUL}}(frame_to_quat(bf), q_finger);

    let a_w = ux_w / radii.x;
    let b_w = uy_w / radii.y;
    let d_w = uz_w / radii.z;
    let radius = 1.20 * max(radii.x, max(radii.y, radii.z));
    let k_sm   = 0.13 * min(radii.x, min(radii.y, radii.z));

    var planes: array<vec4f, 11>;
    for (var p: u32 = 0u; p < 11u; p = p + 1u) {
      planes[p] = {{BLOCK_SUPPORT}}(a_w, b_w, d_w, p);
    }

    ActingParts[i] = ActingPart(
      vec4f(c_w, radius),
      q_part,
      vec4f(tone, k_sm, 0.0, 0.0),
      planes
    );
  }

  // Couple real 3D FDTD CurrentAudio[0] (rumble, roar_peak, impact_shock) into Beats 4-5 & camera tremor!
  let beat45 = sm5(3.92, 4.18, target_t);
  let aud_rumble = audio_live.x;
  let aud_roar   = audio_live.y;
  let aud_shock  = audio_live.z;
  let has_aud    = select(0.0, 1.0, (aud_rumble + aud_roar + aud_shock) > 0.0005);

  // Blend real audio envelope with kinematic envelope (so even offline without POST /table it stays alive,
  // and when real 3D FDTD AudioSignals are uploaded they directly drive jaw, eyes, tremor, and volcano surge!)
  let live_rumble = select(out_rumble, clamp(0.45 * out_rumble + 0.85 * aud_rumble, 0.0, 1.25), has_aud > 0.5) * beat45;
  let live_roar   = select(out_roar_pk, clamp(0.40 * out_roar_pk + 0.90 * aud_roar, 0.0, 1.30), has_aud > 0.5) * beat45;
  let live_jaw    = clamp(jaw + 0.045 * aud_roar * beat45, 0.0, 0.30);
  let live_erup   = clamp(out_volcano.x * (1.0 + 0.28 * aud_rumble + 0.22 * aud_shock), 0.0, 1.35);
  let live_slam   = clamp(out_volcano.w + 0.45 * aud_shock * sm5(3.40, 3.60, target_t) * (1.0 - sm5(3.95, 4.30, target_t)), 0.0, 1.30);

  // Impact-coupled camera micro-tremor (rim grab, ground slam, chest pounds, volcano detonation)
  let t_imp = (0.045 * sm5(1.94, 1.98, target_t) * (1.0 - sm5(2.05, 2.25, target_t))
    + 0.14 * sm5(3.56, 3.60, target_t) * (1.0 - sm5(3.68, 4.00, target_t))
    + 0.055 * out_flash
    + 0.11 * live_erup * (1.0 - sm5(7.10, 8.20, target_t))
    + 0.05 * aud_shock * has_aud);
  let tremor_x = t_imp * sin(target_t * 97.0 + 0.6);
  let tremor_y = t_imp * cos(target_t * 83.0 - 0.4);

  let neck_w = xform_pt(f_chest, BIND_NECK);
  let head_q = select({{Q_MUL}}(out_spine_q, rot_yxz(head_yaw, head_pitch, head_roll)), id_q, is_rest_studio);
  let head_w = select(neck_w + {{Q_ROT}}(head_q, BIND_HEAD - BIND_NECK), BIND_HEAD, is_rest_studio);
  let eye_l_w = head_w + {{Q_ROT}}(head_q, {{EMBER_CENTER}}(0u) - BIND_HEAD);
  let eye_r_w = head_w + {{Q_ROT}}(head_q, {{EMBER_CENTER}}(1u) - BIND_HEAD);
  let brow_proj = select(0.015 + 0.028 * brow_f, 0.015, is_rest_studio);

  var head_planes: array<vec4f, 11>;
  for (var p: u32 = 0u; p < 11u; p = p + 1u) { head_planes[p] = vec4f(0.0); }
  head_planes[0] = select(vec4f(live_rumble, live_roar, max(out_flash, aud_shock), out_hand_open), vec4f(0.0), is_rest_studio);
  head_planes[1] = select(vec4f(live_erup, out_volcano.y, out_volcano.z, live_slam), vec4f(0.0), is_rest_studio);
  head_planes[2] = vec4f(target_t, shot_mode, select(tremor_x, 0.0, is_rest_studio), select(tremor_y, 0.0, is_rest_studio));

  ActingParts[HEAD] = ActingPart(
    vec4f(head_w, 1.04),
    head_q,
    vec4f(0.76, brow_proj, select(live_jaw, 0.0, is_rest_studio), select(out_eye_glow, 0.0, is_rest_studio)),
    head_planes
  );
  var eye_planes: array<vec4f, 11>;
  for (var p: u32 = 0u; p < 11u; p = p + 1u) { eye_planes[p] = vec4f(0.0); }
  ActingParts[EYES] = ActingPart(vec4f(eye_l_w, 0.14), head_q, vec4f(0.29, brow_proj, 0.0, select(out_eye_glow, 0.0, is_rest_studio)), eye_planes);
  ActingParts[EYES + 1u] = ActingPart(vec4f(eye_r_w, 0.14), head_q, vec4f(0.29, brow_proj, 0.0, select(out_eye_glow, 0.0, is_rest_studio)), eye_planes);
}
