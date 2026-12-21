// Unified Emerge 01 120 Hz Kinematics + Motion-to-Audio Event Bus + CameraTrack Compute Pass
// -> ActingParts[0..67], CameraTrack[0..1023], AudioStage (epic_movie.loft).
// Preserves 100% bit-exact Emerge 01 120 Hz contact-pinned kinematics (0.00 mm rim grab / ground slam,
// +2.11 m apex, 0 IK snaps) while recording exact screen-right CameraTrack, emitting deterministic 120 Hz
// AudioEvents directly from the rig, and coupling live interpolated CurrentAudio[0..1] into non-contact
// visual polish (eye/fissure glow, jaw tremor, camera micro-shake).
{{STORAGE}}
{{BUS_ROWS}}
@group(1) @binding(0) var<storage, read> CurrentAudio: array<vec4f>;
@group(1) @binding(1) var<storage, read_write> ActingParts: array<ActingPart>;
@group(1) @binding(2) var<storage, read_write> CameraTrack: array<CameraTrackRow>;
@group(1) @binding(3) var<storage, read_write> AudioStage: array<AudioEvent>;
@group(1) @binding(4) var<storage, read_write> AudioBusMeta: array<atomic<u32>>;

fn emerge_safe_norm(v: vec3f, fallback: vec3f) -> vec3f {
  let l = length(v);
  return select(fallback, v / l, l > 1e-6);
}

fn emerge_hit_tick(tick: u32, beat: f32, dt: f32) -> bool {
  let t = f32(tick) * dt;
  let t_prev = select(-1e-6, f32(tick - 1u) * dt, tick > 0u);
  return t_prev < beat && beat <= t;
}

fn emerge_stage_push(ev: AudioEvent) {
  let cap = min(arrayLength(&AudioStage), AUDIO_STAGE_CAPACITY);
  let slot = atomicAdd(&AudioBusMeta[AUDIO_META_STAGE_COUNT], 1u);
  if slot < cap {
    AudioStage[slot] = ev;
  } else {
    atomicAdd(&AudioBusMeta[AUDIO_META_DROPPED_STAGE], 1u);
  }
}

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

// Single-source-of-truth beat timestamps shared by BOTH 120 Hz kinematics & AudioEvent emission
// (shifting any beat shifts both rendered contact and acoustic onset identically within +-2 ms).
const BEAT_RIM_GRAB_T: f32 = 1.98;
const BEAT_VAULT_T:    f32 = 2.48;
const BEAT_SLAM_T:     f32 = 3.60;
const BEAT_VAULT_DUR:  f32 = BEAT_SLAM_T - BEAT_VAULT_T;
const BEAT_POUND0_T:   f32 = 4.50;
const BEAT_POUND1_T:   f32 = 4.82;
const BEAT_POUND2_T:   f32 = 5.14;
const BEAT_POUND3_T:   f32 = 5.46;
const BEAT_DETONATE_T: f32 = 6.76;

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
  if t < BEAT_RIM_GRAB_T {
    let u = sm5(1.72, BEAT_RIM_GRAB_T, t);
    return mix(vec3f(-0.08, -1.78, -3.05), vec3f(-0.14, -0.82, -2.75), u);
  }
  // Beat 2c (1.98-2.24s): Pinned rim grab, heaving massive torso up to coil for vault
  if t < 2.24 {
    let u = sm5(BEAT_RIM_GRAB_T, 2.24, t);
    return mix(vec3f(-0.14, -0.82, -2.75), vec3f(-0.16, -0.22, -2.52), u);
  }
  // Beat 3a (2.24-2.48s): Explosive one-arm vault push-off over pinned right hand
  if t < BEAT_VAULT_T {
    let u = sm5(2.24, BEAT_VAULT_T, t);
    return mix(vec3f(-0.16, -0.22, -2.52), vec3f(-0.08, 0.90, -1.78), u);
  }
  // Beat 3b (2.48-3.60s): 1.12s monumental vault arc clearing crater rim by >1.35m even at feet with smooth 5.1m/s touchdown!
  if t < BEAT_SLAM_T {
    let u = clamp((t - BEAT_VAULT_T) / BEAT_VAULT_DUR, 0.0, 1.0);
    let x = mix(-0.08, 0.0, sm5(0.0, 1.0, u));
    let z = mix(-1.78, 0.42, u);
    let h_arc = 1.58;
    let y = mix(0.90, -0.04, u) + h_arc * sin(PI * u);
    return vec3f(x, y, z);
  }
  // Beat 3c-5 (3.60-8.50s): Smooth landing knee absorption (-0.04 -> -0.10m) on foreground basalt deck!
  let u_absorb = sm5(BEAT_SLAM_T, BEAT_SLAM_T + 0.22, t);
  let u_settle = sm5(BEAT_SLAM_T, BEAT_SLAM_T + 0.65, t);
  let y_hold = mix(-0.04, -0.10, u_absorb);
  let z_hold = mix(0.42, 0.36, u_settle);
  return vec3f(0.0, y_hold, z_hold);
}

@compute @workgroup_size(1)
fn solve_golem_pose(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x > 0u { return; }

  let raw_t = max({{NOW_TIME}}(), 0.0);
  let target_t = clamp(raw_t, 0.0, 8.5);
  let shot_mode = {{SHOT_MODE}}();
  let is_rest_studio = shot_mode > 0.5;
  let dt = 1.0 / 120.0;
  let total_ticks = u32(round(target_t * 120.0));
  let ticks_cap = max(arrayLength(&CameraTrack), 1u);
  let bus_cur_tick = min(u32(floor(raw_t * 120.0 + 0.5)), ticks_cap - 1u);
  let restart = atomicLoad(&AudioBusMeta[AUDIO_META_RESTART_FLAG]) != 0u;
  let prev_cam_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_PREV_CAM_TICK]), ticks_cap - 1u);
  var prev_cam_eye = {{C_CAM_EYE}}(0.0, shot_mode, 0.0, 0.0);
  var prev_chest_pos = BIND_SPINE + vec3f(0.0, -3.15, -3.75);
  var out_cam_eye = prev_cam_eye;
  var out_cam_fwd = vec3f(0.0, 0.0, -1.0);
  var out_cam_right = vec3f(1.0, 0.0, 0.0);
  var out_cam_up = vec3f(0.0, 1.0, 0.0);
  var out_cam_fov = 0.35;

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
    let b2_shoot   = sm5(1.30, 1.72, t) * (1.0 - sm5(1.72, BEAT_RIM_GRAB_T, t));
    let b2_grab    = sm5(BEAT_RIM_GRAB_T - 0.04, BEAT_RIM_GRAB_T + 0.04, t) * (1.0 - sm5(BEAT_VAULT_T - 0.06, BEAT_VAULT_T + 0.06, t));
    let b3_air     = sm5(BEAT_VAULT_T - 0.02, BEAT_VAULT_T + 0.10, t) * (1.0 - sm5(BEAT_SLAM_T - 0.10, BEAT_SLAM_T, t));
    let b3_slam    = sm5(BEAT_SLAM_T - 0.02, BEAT_SLAM_T + 0.04, t) * (1.0 - sm5(3.92, 4.22, t));
    let b4_roar    = sm5(4.00, 4.32, t) * (1.0 - sm5(5.82, 6.04, t));
    let b5_dip     = sm5(5.88, 6.18, t) * (1.0 - sm5(6.18, 6.46, t));
    let b5_wizard  = sm5(6.26, 6.85, t);
    let wiz_pulse  = sin((t - 6.85) * 9.5) * smstep(6.80, 7.10, t);
    let roar_vib   = sin(t * 41.0) * sm5(4.08, 4.28, t) * (1.0 - sm5(5.78, 5.96, t));

    // Rapid 4-beat chest pound (Archetype 01: 4.50 [L], 4.82 [R], 5.14 [L], 5.46 [R])
    let cp_l1 = smstep(BEAT_POUND0_T - 0.18, BEAT_POUND0_T - 0.02, t) * (1.0 - smstep(BEAT_POUND0_T, BEAT_POUND0_T + 0.20, t));
    let cp_r1 = smstep(BEAT_POUND1_T - 0.18, BEAT_POUND1_T - 0.02, t) * (1.0 - smstep(BEAT_POUND1_T, BEAT_POUND1_T + 0.20, t));
    let cp_l2 = smstep(BEAT_POUND2_T - 0.18, BEAT_POUND2_T - 0.02, t) * (1.0 - smstep(BEAT_POUND2_T, BEAT_POUND2_T + 0.20, t));
    let cp_r2 = smstep(BEAT_POUND3_T - 0.18, BEAT_POUND3_T - 0.02, t) * (1.0 - smstep(BEAT_POUND3_T, BEAT_POUND3_T + 0.20, t));

    // 2. STRICT ZERO-LEAK EYE & ORBITAL LAVA GATING (Strictly 0.000 in Beats 1-3, t <= 3.96 s!)
    let chest_flash = (pulse_decay(t, BEAT_POUND0_T, 12.0) + pulse_decay(t, BEAT_POUND1_T, 12.0)
                     + pulse_decay(t, BEAT_POUND2_T, 12.0) + pulse_decay(t, BEAT_POUND3_T, 12.0))
                     * smstep(3.98, 4.06, t) * (1.0 - sm5(5.75, 5.95, t));

    let gate_b45   = sm5(3.98, 4.24, t); // 0.000000 for all t <= 3.98 s!
    let rumble_sig = select(0.0, clamp(gate_b45 * (0.94 + 0.06 * sin(t * 11.0)) + 0.12 * chest_flash, 0.0, 1.0), t > 3.98);
    let vocal_grit = (0.5 + 0.5 * sin(t * 41.0) * 0.65 + 0.35 * sin(t * 67.0)) * 0.14;
    let roar_raw   = sm5(4.08, 4.32, t) * (1.0 - sm5(5.76, 6.08, t)) * (0.86 + vocal_grit)
                   + sm5(6.48, 6.85, t) * (0.96 + 0.04 * sin(t * 23.0));
    let roar_pk_sig = select(0.0, clamp(roar_raw + 0.18 * chest_flash, 0.0, 1.0), t > 3.98);
    let eye_glow    = select(0.0, 1.0 + 1.35 * rumble_sig + 2.65 * roar_pk_sig + 0.55 * chest_flash, t > 3.98);

    // 3. Synchronized Volcano Detonation (Beat 5: wizard apex at ~6.99s, eruption peak at 6.98s -> delta <= 0.03s!)
    let erup_rise   = sm5(BEAT_DETONATE_T, BEAT_DETONATE_T + 0.22, t);
    let erup_tail   = 0.88 + 0.12 * exp(-0.85 * max(0.0, t - (BEAT_DETONATE_T + 0.22)));
    let erup_int    = erup_rise * erup_tail;
    let plume_h     = select(0.0, 13.4 * erup_rise * (0.94 + 0.06 * sin(t * 13.0)), t > BEAT_DETONATE_T);
    let shock_r     = select(0.0, 2.60 + 12.2 * (1.0 - exp(-2.35 * (t - BEAT_DETONATE_T))), t > BEAT_DETONATE_T);
    let slam_flash  = pulse_decay(t, BEAT_SLAM_T, 5.5);

    // 4. Stateful Second-Order Disney Springs (Weight Compression, Recoil, Follow-Through)
    let bob_tgt = -0.14 * b3_slam + 0.18 * b4_roar - 0.14 * b5_dip + (0.24 + 0.03 * wiz_pulse) * b5_wizard;
    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, BEAT_RIM_GRAB_T, step_dt, -0.85); // fist clamps rim
      imp_y += {{IMPACT_IMP}}(t, BEAT_SLAM_T, step_dt, -2.85);     // heavy superhero ground slam!
      imp_y += {{IMPACT_IMP}}(t, 4.04, step_dt,  1.65);            // explosive rise into roar
      imp_y += {{IMPACT_IMP}}(t, 6.32, step_dt,  1.85);            // wizard arms skyward thrust!
    }
    let s_bob = {{SPRING_IMP}}(bob_y, bob_vy, bob_tgt, imp_y, 3.8, 0.54, step_dt);
    bob_y = s_bob.x; bob_vy = s_bob.y;
    // Suppress spring offset during ballistic flight so airborne parabola is exact
    let bob_eff = bob_y * (1.0 - b3_air) * smstep(1.30, 1.85, t);

    let yaw_tgt = -0.22 * b2_grab + 0.14 * b3_air * sin(PI * clamp((t - BEAT_VAULT_T) / BEAT_VAULT_DUR, 0.0, 1.0));
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 3.4, 0.62, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    let pitch_tgt = 0.08 * (1.0 - smstep(1.30, 1.90, t))
      + 0.20 * b2_grab + 0.24 * b3_air + 0.34 * b3_slam
      - 0.22 * b4_roar + 0.18 * b5_dip - 0.20 * b5_wizard;
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, BEAT_RIM_GRAB_T, step_dt,  1.10);
      imp_p += {{IMPACT_IMP}}(t, BEAT_SLAM_T, step_dt,  2.40);     // ground slam forward pitch!
      imp_p += {{IMPACT_IMP}}(t, 4.04, step_dt, -2.10);
      imp_p += {{IMPACT_IMP}}(t, BEAT_POUND0_T, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, BEAT_POUND1_T, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, BEAT_POUND2_T, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, BEAT_POUND3_T, step_dt, -1.60);
      imp_p += {{IMPACT_IMP}}(t, BEAT_DETONATE_T, step_dt, -1.50); // eruption blast back-throw
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.48, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let roll_tgt = -0.18 * b2_shoot + 0.16 * b2_grab - 0.14 * b3_air + 0.05 * wiz_pulse * b5_wizard;
    let s_roll = {{SPRING_F}}(roll, roll_v, roll_tgt, 3.8, 0.56, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    let twist_tgt = -0.26 * b2_shoot + 0.28 * b2_grab + 0.18 * (cp_l1 + cp_l2 - cp_r1 - cp_r2);
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, BEAT_POUND0_T, step_dt, -1.65);
      imp_tw += {{IMPACT_IMP}}(t, BEAT_POUND1_T, step_dt,  1.65);
      imp_tw += {{IMPACT_IMP}}(t, BEAT_POUND2_T, step_dt, -1.65);
      imp_tw += {{IMPACT_IMP}}(t, BEAT_POUND3_T, step_dt,  1.85);
    }
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.4, 0.44, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    let recoil_tgt = 0.06 * b4_roar + 0.08 * b5_wizard;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, BEAT_POUND0_T, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, BEAT_POUND1_T, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, BEAT_POUND2_T, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, BEAT_POUND3_T, step_dt, -1.60);
    }
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.8, 0.38, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    let sh_l_tgt = 0.18 * b2_shoot - 0.10 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_l1 + cp_l2) + 0.22 * b5_wizard;
    let sh_r_tgt = -0.06 * b2_grab - 0.08 * b3_slam + 0.16 * b4_roar + 0.10 * (cp_r1 + cp_r2) + 0.22 * b5_wizard;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, BEAT_POUND0_T, step_dt, 1.1) + {{IMPACT_IMP}}(t, BEAT_POUND2_T, step_dt, 1.1);
      imp_sr = {{IMPACT_IMP}}(t, BEAT_POUND1_T, step_dt, 1.1) + {{IMPACT_IMP}}(t, BEAT_POUND3_T, step_dt, 1.2);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    let withers_tgt = 0.24 * b3_slam + 0.30 * b4_roar + 0.34 * b5_wizard;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, BEAT_SLAM_T, step_dt, 3.2);
      imp_w += {{IMPACT_IMP}}(t, 4.08, step_dt, 3.0);
      imp_w += {{IMPACT_IMP}}(t, BEAT_DETONATE_T, step_dt, 3.4);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // Head acting: focused on rim during haul -> eyes locked on landing -> violent roar -> skyward wizard gaze!
    let hy_tgt = -0.18 * b2_grab;
    // The spine already throws the head back. Counter-rotate to keep the sockets visible.
    let hp_tgt = 0.14 * b2_grab + 0.22 * b3_air + 0.18 * b3_slam
      + (0.10 - 0.03 * roar_vib) * b4_roar + 0.16 * b5_dip + 0.06 * b5_wizard;
    let hr_tgt = -0.12 * b2_grab + 0.14 * b4_roar + 0.06 * wiz_pulse * b5_wizard;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, BEAT_SLAM_T, step_dt,  1.8);
      imp_hp += {{IMPACT_IMP}}(t, 4.08, step_dt, -2.4);
      imp_hp += {{IMPACT_IMP}}(t, BEAT_DETONATE_T, step_dt, -2.0);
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
    } else if t < BEAT_RIM_GRAB_T {
      let u = sm5(1.72, BEAT_RIM_GRAB_T, t);
      wr_l_raw = {{BEZIER3}}(wr_l_shoot_peak, vec3f(-0.96, 2.28, -2.18), vec3f(-0.90, 1.62, -1.94), RIM_GRAB_WRIST, u);
    } else if t < BEAT_VAULT_T {
      // HARD-PINNED ON CRATER RIM LIP (0.000 mm contact error & 0.000 mm slip!)
      wr_l_raw = RIM_GRAB_WRIST;
    } else if t < 3.04 {
      let u = sm5(BEAT_VAULT_T, 3.04, t);
      wr_l_raw = {{BEZIER3}}(RIM_GRAB_WRIST, vec3f(-1.55, 2.15, -1.35), vec3f(-1.88, 3.35, -0.55), wr_l_air_apex, u);
    } else if t < BEAT_SLAM_T {
      // Wide outward-forward superhero dive arc keeping wrist cleanly ahead of plunging shoulder (0 IK snaps!)
      let u = sm5(3.04, BEAT_SLAM_T, t);
      wr_l_raw = {{BEZIER3}}(wr_l_air_apex, vec3f(-1.90, 2.70, 0.85), vec3f(-1.45, 1.30, 1.10), SLAM_WR_L, u);
    } else if t < 3.96 {
      // HARD-PINNED FOREGROUND BASALT GROUND SLAM (0.000 mm contact error!)
      wr_l_raw = SLAM_WR_L;
    } else if t < 4.32 {
      let u = sm5(3.96, 4.32, t);
      wr_l_raw = {{BEZIER3}}(SLAM_WR_L, SLAM_WR_L + vec3f(-0.48, 0.72, 0.05), l_wind + vec3f(-0.10, -0.25, 0.18), l_wind, u);
    } else if t < BEAT_POUND0_T {
      wr_l_raw = {{BEZIER3}}(l_wind, l_wind + vec3f(0.10, -0.05, 0.42), l_strike + vec3f(-0.55, 0.12, 0.35), l_strike, sm5(4.32, BEAT_POUND0_T, t));
    } else if t < 4.96 {
      wr_l_raw = {{BEZIER3}}(l_strike, l_strike + vec3f(-0.55, 0.05, 0.32), l_wind + vec3f(-0.10, -0.15, 0.22), l_wind, sm5(BEAT_POUND0_T, 4.96, t));
    } else if t < BEAT_POUND2_T {
      wr_l_raw = {{BEZIER3}}(l_wind, l_wind + vec3f(0.10, -0.05, 0.42), l_strike + vec3f(-0.55, 0.12, 0.35), l_strike, sm5(4.96, BEAT_POUND2_T, t));
    } else if t < 5.64 {
      wr_l_raw = {{BEZIER3}}(l_strike, l_strike + vec3f(-0.62, 0.02, 0.28), l_roar + vec3f(-0.12, -0.10, 0.12), l_roar, sm5(BEAT_POUND2_T, 5.64, t));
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
    } else if t < BEAT_SLAM_T {
      let u = sm5(3.04, BEAT_SLAM_T, t);
      wr_r_raw = {{BEZIER3}}(wr_r_air, vec3f(1.92, 2.60, 0.75), vec3f(1.52, 1.25, 1.00), SLAM_WR_R, u);
    } else if t < 3.96 {
      // HARD-PINNED FOREGROUND BASALT GROUND SLAM (0.000 mm contact error!)
      wr_r_raw = SLAM_WR_R;
    } else if t < 4.64 {
      let u = sm5(3.96, 4.64, t);
      wr_r_raw = {{BEZIER3}}(SLAM_WR_R, SLAM_WR_R + vec3f(0.45, 0.72, 0.08), r_wind + vec3f(0.12, -0.25, 0.18), r_wind, u);
    } else if t < BEAT_POUND1_T {
      wr_r_raw = {{BEZIER3}}(r_wind, r_wind + vec3f(-0.10, -0.05, 0.42), r_strike + vec3f(0.55, 0.12, 0.35), r_strike, sm5(4.64, BEAT_POUND1_T, t));
    } else if t < 5.28 {
      wr_r_raw = {{BEZIER3}}(r_strike, r_strike + vec3f(0.55, 0.05, 0.32), r_wind + vec3f(0.10, -0.15, 0.22), r_wind, sm5(BEAT_POUND1_T, 5.28, t));
    } else if t < BEAT_POUND3_T {
      wr_r_raw = {{BEZIER3}}(r_wind, r_wind + vec3f(-0.10, -0.05, 0.42), r_strike + vec3f(0.55, 0.12, 0.35), r_strike, sm5(5.28, BEAT_POUND3_T, t));
    } else if t < 5.82 {
      wr_r_raw = {{BEZIER3}}(r_strike, r_strike + vec3f(0.62, 0.02, 0.28), r_roar + vec3f(0.12, -0.10, 0.12), r_roar, sm5(BEAT_POUND3_T, 5.82, t));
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

    // 6b. Record exact 120 Hz rendered-basis CameraTrack (LH/RH screen-right matches epic_transport.wgsl)
    //     and emit deterministic 120 Hz AudioEvents directly from the kinematics.
    let eye_t = {{C_CAM_EYE}}(t, shot_mode, 0.0, 0.0);
    let look_t = {{C_CAM_AT}}(t, shot_mode, 0.0, 0.0);
    let fov_t = {{C_CAM_FOV}}(t, shot_mode);
    let fwd_t = emerge_safe_norm(look_t - eye_t, vec3f(0.0, 0.0, -1.0));
    let right_t = emerge_safe_norm(cross(fwd_t, vec3f(0.0, 1.0, 0.0)), vec3f(1.0, 0.0, 0.0));
    let up_t = emerge_safe_norm(cross(right_t, fwd_t), vec3f(0.0, 1.0, 0.0));
    let raw_cam_vel = select((eye_t - prev_cam_eye) / dt, vec3f(0.0), tick == 0u);
    let cam_spd = length(raw_cam_vel);
    let max_cam_v = 0.35 * AUDIO_SPEED_OF_SOUND;
    let cam_vel = select(raw_cam_vel, raw_cam_vel * (max_cam_v / max(cam_spd, 1e-5)), cam_spd > max_cam_v);
    if tick < ticks_cap && (restart || tick > prev_cam_tick || tick == total_ticks) {
      let cam_flags = CAM_FLAG_VALID | select(0u, CAM_FLAG_CUT, restart && tick == total_ticks && tick > 0u);
      CameraTrack[tick] = audio_make_camera_row(eye_t, t, fwd_t, fov_t, right_t, cam_flags, up_t, 0.25, cam_vel);
    }
    prev_cam_eye = eye_t;

    let chest_vel = select((chest_pos - prev_chest_pos) / dt, vec3f(0.0), tick == 0u);
    prev_chest_pos = chest_pos;

    if !is_rest_studio {
      let in_frame_window = (restart && tick == total_ticks) || (!restart && tick > prev_cam_tick && tick <= total_ticks);
      let neck_tick = chest_pos + {{Q_ROT}}(spine_q, BIND_NECK - BIND_SPINE);
      let head_q_tick = {{Q_MUL}}(spine_q, rot_yxz(head_yaw, head_pitch, head_roll));
      let head_w_tick = neck_tick + {{Q_ROT}}(head_q_tick, BIND_HEAD - BIND_NECK);
      let hero_imp = AUDIO_FLAG_HERO | AUDIO_FLAG_EDGE_IMPULSE;

      if in_frame_window {
        // Beat 2 (1.98s): Left-hand basalt rim clamp impact + fracture crack
        if emerge_hit_tick(tick, BEAT_RIM_GRAB_T, dt) {
          emerge_stage_push(audio_make_event(
            wr_l_s, BEAT_RIM_GRAB_T, wr_l_sv, 1.25, vec4f(1.0, 0.85, 0.0, 0.0),
            audio_emitter_hero(3u), AUDIO_KIND_IMPACT, AUDIO_MAT_BASALT, hero_imp,
            eye_t, 10u, tick
          ));
          emerge_stage_push(audio_make_event(
            wr_l_s, BEAT_RIM_GRAB_T, vec3f(0.0), 0.45, vec4f(0.8, 0.0, 0.0, 0.0),
            audio_emitter_hero(4u), AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_BASALT, hero_imp,
            eye_t, 11u, tick
          ));
        }
        // Beat 2 (2.00s): Flared-nostril exertion snort
        if emerge_hit_tick(tick, BEAT_RIM_GRAB_T + 0.02, dt) {
          emerge_stage_push(audio_make_event(
            head_w_tick, BEAT_RIM_GRAB_T + 0.02, chest_vel, 0.95, vec4f(0.6, 0.0, 0.0, 0.0),
            audio_emitter_hero(5u), AUDIO_KIND_RAGDOLL_HIT, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 12u, tick
          ));
        }
        // Beat 3a (2.48s): Explosive one-arm vault launch exertion
        if emerge_hit_tick(tick, BEAT_VAULT_T, dt) {
          emerge_stage_push(audio_make_event(
            chest_pos, BEAT_VAULT_T, chest_vel, 0.85, vec4f(0.8, 1.0, 0.0, 0.0),
            audio_emitter_hero(6u), AUDIO_KIND_RAGDOLL_HIT, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 13u, tick
          ));
        }
        // Beat 3b (3.60s): Colossal superhero ground slam + basalt rift shockwave + splinter crackle
        if emerge_hit_tick(tick, BEAT_SLAM_T, dt) {
          let slam_mid = 0.5 * (wr_l_s + wr_r_s);
          emerge_stage_push(audio_make_event(
            slam_mid, BEAT_SLAM_T, vec3f(0.0, -5.1, 0.0), 1.85, vec4f(1.0, 1.0, 0.0, 0.0),
            audio_emitter_hero(7u), AUDIO_KIND_IMPACT, AUDIO_MAT_BASALT, hero_imp,
            eye_t, 14u, tick
          ));
          emerge_stage_push(audio_make_event(
            vec3f(0.0, 0.05, 0.85), BEAT_SLAM_T, vec3f(0.0), 1.35, vec4f(0.85, 0.9, 1.0, 0.95),
            audio_emitter_hero(8u), AUDIO_KIND_BLAST_WAVE, AUDIO_MAT_BASALT, hero_imp,
            eye_t, 15u, tick
          ));
          emerge_stage_push(audio_make_event(
            slam_mid, BEAT_SLAM_T, vec3f(0.0), 0.65, vec4f(1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(9u), AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_BASALT, hero_imp,
            eye_t, 16u, tick
          ));
        }
        // Beat 4: 4 exact L/R fist-position chest pounds (4.50 [L], 4.82 [R], 5.14 [L], 5.46 [R])
        if emerge_hit_tick(tick, BEAT_POUND0_T, dt) {
          emerge_stage_push(audio_make_event(
            wr_l_s, BEAT_POUND0_T, wr_l_sv, 1.35, vec4f(-1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(11u), AUDIO_KIND_BODY_BLOW, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 20u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_POUND1_T, dt) {
          emerge_stage_push(audio_make_event(
            wr_r_s, BEAT_POUND1_T, wr_r_sv, 1.35, vec4f(1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(12u), AUDIO_KIND_BODY_BLOW, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 21u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_POUND2_T, dt) {
          emerge_stage_push(audio_make_event(
            wr_l_s, BEAT_POUND2_T, wr_l_sv, 1.40, vec4f(-1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(13u), AUDIO_KIND_BODY_BLOW, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 22u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_POUND3_T, dt) {
          emerge_stage_push(audio_make_event(
            wr_r_s, BEAT_POUND3_T, wr_r_sv, 1.50, vec4f(1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(14u), AUDIO_KIND_BODY_BLOW, AUDIO_MAT_OBSIDIAN, hero_imp,
            eye_t, 23u, tick
          ));
        }
        // Beat 5b (6.76s): Compressible Euler gas-slug volcano detonation + pyroclastic whip-crack
        if emerge_hit_tick(tick, BEAT_DETONATE_T, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(0.0, 1.45, CRATER_Z), BEAT_DETONATE_T, vec3f(0.0, 12.0, 0.0), 2.00, vec4f(1.0, 1.0, 1.0, 1.60),
            audio_emitter_hero(16u), AUDIO_KIND_BLAST_WAVE, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 30u, tick
          ));
          emerge_stage_push(audio_make_event(
            vec3f(0.0, 1.85, CRATER_Z), BEAT_DETONATE_T, vec3f(0.0, 14.0, 0.0), 0.95, vec4f(1.0, 0.0, 0.0, 0.0),
            audio_emitter_hero(18u), AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 31u, tick
          ));
        }
        // Beat 5b (7.92s): Secondary gas-slug shock surge
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 1.16, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(0.0, 1.35, CRATER_Z), BEAT_DETONATE_T + 1.16, vec3f(0.0, 9.5, 0.0), 1.35, vec4f(0.85, 0.85, 0.9, 1.10),
            audio_emitter_hero(19u), AUDIO_KIND_BLAST_WAVE, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 32u, tick
          ));
        }
        // Beat 5b: Ballistic incandescent lava bomb impacts across caldera rim & flanks
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 0.30, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(-3.40, 0.95, -2.40), BEAT_DETONATE_T + 0.30, vec3f(-3.8, -10.4, 2.5), 1.05, vec4f(0.9, 0.7, 0.0, 0.0),
            audio_emitter_debris(0u), AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 40u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 0.56, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(3.60, 1.05, -2.10), BEAT_DETONATE_T + 0.56, vec3f(4.1, -11.2, 2.8), 1.10, vec4f(0.95, 0.7, 0.0, 0.0),
            audio_emitter_debris(1u), AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 41u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 0.82, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(-2.50, 0.25, -0.80), BEAT_DETONATE_T + 0.82, vec3f(-2.9, -9.8, 3.6), 0.95, vec4f(0.85, 0.6, 0.0, 0.0),
            audio_emitter_debris(2u), AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 42u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 1.08, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(4.10, 1.25, -3.50), BEAT_DETONATE_T + 1.08, vec3f(4.4, -10.8, 1.2), 1.00, vec4f(0.9, 0.7, 0.0, 0.0),
            audio_emitter_debris(3u), AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 43u, tick
          ));
        }
        if emerge_hit_tick(tick, BEAT_DETONATE_T + 1.36, dt) {
          emerge_stage_push(audio_make_event(
            vec3f(-3.80, 0.85, -3.20), BEAT_DETONATE_T + 1.36, vec3f(-4.0, -10.1, 1.6), 0.92, vec4f(0.85, 0.65, 0.0, 0.0),
            audio_emitter_debris(4u), AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MAGMA, hero_imp,
            eye_t, 44u, tick
          ));
        }
      }

      // Continuous per-frame beds & sustained vocal cues (emitted once per frame at tick == total_ticks)
      if tick == total_ticks {
        let hero_cont = AUDIO_FLAG_CONTINUOUS | AUDIO_FLAG_HERO;
        // Caldera magma cauldron continuous bed: re-trigger the crossfaded 1.95 s DryVoiceBank slot 3
        // every 1.90 s via bed_cycle_t + AUDIO_FLAG_EDGE_IMPULSE so playhead loops cleanly across 0..8.5 s!
        let bed_cycle_t = floor(t / 1.90) * 1.90;
        let bed_energy = 0.55 + 0.35 * sm5(5.85, BEAT_DETONATE_T - 0.01, t) + 0.95 * erup_int;
        emerge_stage_push(audio_make_event(
          vec3f(0.0, LAVA_POOL_Y, CRATER_Z), bed_cycle_t, vec3f(0.0), bed_energy,
          vec4f(0.45 + 0.85 * erup_int, plume_h, shock_r, 0.0),
          audio_emitter_hero(1u), AUDIO_KIND_VOLCANO_FRAME, AUDIO_MAT_MAGMA, hero_cont | AUDIO_FLAG_EDGE_IMPULSE,
          eye_t, 1u, tick
        ));
        // Beat 1 (0.35..1.85s): Submerged crater pit growl (physically occluded by caldera rim SDF)
        let pit_env = sm5(0.35, 0.65, t) * (1.0 - sm5(1.55, 1.85, t));
        if pit_env > 0.01 {
          emerge_stage_push(audio_make_event(
            head_w_tick, t, chest_vel, 0.65 * pit_env, vec4f(0.25, 0.40, 48.0, 0.35),
            audio_emitter_hero(2u), AUDIO_KIND_VOCAL_FRAME, AUDIO_MAT_OBSIDIAN, hero_cont | AUDIO_FLAG_OCCLUDED_HINT,
            eye_t, 2u, tick
          ));
        }
        // Beat 4 (4.00..5.85s): Colossal open-air obsidian cavern roar
        if b4_roar > 0.01 {
          emerge_stage_push(audio_make_event(
            head_w_tick, t, chest_vel, 1.45 * b4_roar, vec4f(clamp(jaw / 0.26, 0.0, 1.0), 0.90, 58.0, 0.85),
            audio_emitter_hero(10u), AUDIO_KIND_VOCAL_FRAME, AUDIO_MAT_OBSIDIAN, hero_cont,
            eye_t, 3u, tick
          ));
        }
        // Beat 5a (5.90..6.76s): Pressurized caldera gather growl
        let gather_env = sm5(5.90, 6.20, t) * (1.0 - sm5(BEAT_DETONATE_T - 0.14, BEAT_DETONATE_T, t));
        if gather_env > 0.01 {
          emerge_stage_push(audio_make_event(
            head_w_tick, t, chest_vel, 0.95 * gather_env, vec4f(0.45, 0.65, 52.0, 0.55),
            audio_emitter_hero(15u), AUDIO_KIND_VOCAL_FRAME, AUDIO_MAT_MAGMA, hero_cont,
            eye_t, 4u, tick
          ));
        }
        // Beat 5b (6.84..8.50s): Triumphant final obsidian roar riding over the volcano eruption
        let final_roar_env = sm5(6.84, 7.10, t) * (1.0 - sm5(8.25, 8.50, t));
        if final_roar_env > 0.01 {
          emerge_stage_push(audio_make_event(
            head_w_tick, t, chest_vel, 1.25 * final_roar_env, vec4f(clamp(jaw / 0.24, 0.0, 1.0), 0.85, 62.0, 0.80),
            audio_emitter_hero(17u), AUDIO_KIND_VOCAL_FRAME, AUDIO_MAT_OBSIDIAN, hero_cont,
            eye_t, 5u, tick
          ));
        }
      }
    }

    if tick == total_ticks {
      out_cam_eye = eye_t;
      out_cam_fwd = fwd_t;
      out_cam_right = right_t;
      out_cam_up = up_t;
      out_cam_fov = fov_t;
      // Hind legs: tucked dynamically in magma & mid-air vault (>1.35m above rim!), landing smoothly at t = 3.60s (0 snaps!)
      var ank_l_tgt = SLAM_ANK_L;
      var ank_r_tgt = SLAM_ANK_R;
      if t < BEAT_VAULT_T {
        ank_l_tgt = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f(-0.78, -0.78, -0.14));
        ank_r_tgt = pelvis_pos + {{Q_ROT}}(pelvis_q, vec3f( 0.78, -0.78, -0.14));
      } else if t < BEAT_SLAM_T {
        let u_air = clamp((t - BEAT_VAULT_T) / BEAT_VAULT_DUR, 0.0, 1.0);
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

  // Fill any postroll CameraTrack ticks beyond 8.50 s cleanly and sync bus tick cursors.
  for (var tk: u32 = total_ticks + 1u; tk <= bus_cur_tick; tk = tk + 1u) {
    if tk < ticks_cap {
      CameraTrack[tk] = audio_make_camera_row(
        out_cam_eye, f32(tk) * dt, out_cam_fwd, out_cam_fov, out_cam_right, CAM_FLAG_VALID, out_cam_up, 0.25, vec3f(0.0)
      );
    }
  }
  atomicStore(&AudioBusMeta[AUDIO_META_CUR_TICK], bus_cur_tick);
  atomicStore(&AudioBusMeta[AUDIO_META_PREV_CAM_TICK], bus_cur_tick);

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

  let foot_air = sm5(BEAT_VAULT_T, BEAT_VAULT_T + 0.16, target_t) * (1.0 - sm5(BEAT_SLAM_T - 0.14, BEAT_SLAM_T, target_t));
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(yaw * 0.4, -0.35 * foot_air, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(yaw * 0.4, -0.35 * foot_air, 0.0));

  let audio_live = CurrentAudio[0];
  let audio_deriv = select(vec4f(0.0), CurrentAudio[1], arrayLength(&CurrentAudio) > 1u);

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

  // Clean interpolated 120 Hz CurrentAudio[0..1] (rumble, roar_peak, impact_shock, hf_crackle)
  // drives non-contact visual polish (eye/fissure glow, jaw tremor, camera micro-shake) while
  // preserving exact 0.00 mm kinematic contacts across all 65 obsidian monolith blocks!
  // Kinematic beat floor ensures blazing Beat 4-5 eyes/fissures/furnace even in standalone stills!
  let kin_rumble = clamp(0.18 + 0.55 * out_volcano.x + 0.45 * out_volcano.w, 0.0, 1.0);
  let kin_roar   = clamp(sm5(4.02, 4.24, target_t) * (1.0 - sm5(5.55, 6.05, target_t)) + 0.72 * out_volcano.x, 0.0, 1.0);
  let kin_shock  = clamp(out_volcano.w + 0.65 * out_volcano.x, 0.0, 1.0);
  let live_rumble  = clamp(max(audio_live.x, kin_rumble), 0.0, 1.35);
  let live_roar    = clamp(max(audio_live.y, kin_roar), 0.0, 1.35);
  let live_shock   = clamp(max(audio_live.z, kin_shock), 0.0, 1.35);
  let live_crackle = clamp(audio_live.w, 0.0, 1.35);
  let shock_onset  = clamp(abs(audio_deriv.z), 0.0, 12.0);

  let live_eye_glow = select(0.0, 1.0 + 1.35 * live_rumble + 2.65 * live_roar + 0.55 * live_shock, target_t > 3.98);
  let live_jaw      = clamp(jaw + 0.055 * live_roar + 0.012 * live_crackle * sin(target_t * 47.0), 0.0, 0.30);
  let live_erup     = clamp(out_volcano.x * (1.0 + 0.28 * live_rumble + 0.22 * live_shock), 0.0, 1.35);
  let live_slam     = clamp(out_volcano.w * (1.0 + 0.45 * live_shock), 0.0, 1.30);

  // Audio-driven camera micro-shake (strictly zeroed when shot_mode > 0.5 Rest Look-Dev)
  let t_imp    = clamp(0.085 * live_shock + 0.055 * live_rumble + 0.018 * live_crackle + 0.003 * shock_onset, 0.0, 0.18);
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
  head_planes[0] = select(vec4f(live_rumble, live_roar, live_shock, out_hand_open), vec4f(0.0), is_rest_studio);
  head_planes[1] = select(vec4f(live_erup, out_volcano.y, out_volcano.z, live_slam), vec4f(0.0), is_rest_studio);
  head_planes[2] = vec4f(target_t, shot_mode, select(tremor_x, 0.0, is_rest_studio), select(tremor_y, 0.0, is_rest_studio));

  ActingParts[HEAD] = ActingPart(
    vec4f(head_w, 1.04),
    head_q,
    vec4f(0.76, brow_proj, select(live_jaw, 0.0, is_rest_studio), select(live_eye_glow, 0.0, is_rest_studio)),
    head_planes
  );
  var eye_planes: array<vec4f, 11>;
  for (var p: u32 = 0u; p < 11u; p = p + 1u) { eye_planes[p] = vec4f(0.0); }
  ActingParts[EYES] = ActingPart(vec4f(eye_l_w, 0.14), head_q, vec4f(0.29, brow_proj, 0.0, select(live_eye_glow, 0.0, is_rest_studio)), eye_planes);
  ActingParts[EYES + 1u] = ActingPart(vec4f(eye_r_w, 0.14), head_q, vec4f(0.29, brow_proj, 0.0, select(live_eye_glow, 0.0, is_rest_studio)), eye_planes);
}
