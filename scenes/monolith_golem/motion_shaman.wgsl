// Obsidian Gorilla Volcano v4 — Study 04: emerge_04_shaman_obsidian_wizard
// 5-Beat Volcano Emergence Kinematics (8.5 s, 120 Hz internal -> 24 fps delivery):
//   Beat 1 (0.00-1.30s): Submerged beneath bubbling molten volcanic caldera
//   Beat 2 (1.30-2.50s): Right arm bursts vertically through magma crust -> slams & grabs crater rim ->
//                        left arm grips rim -> deliberate climb & fierce gaze lock at rim
//   Beat 3 (2.50-4.00s): Coiled rim dip -> parabolic vault launch (>1.5m above rim) ->
//                        authoritative stomp + double-fist ground slam onto foreground basalt
//   Beat 4 (4.00-5.80s): Upright defiant roar (strict Beat 4-5 eye & orbital fissure ignition!) +
//                        3 heavy obsidian chest beats with sternum recoil
//   Beat 5 (5.80-8.50s): Grand theatrical shaman outward-to-overhead arm sweep (apex 7.05s) ->
//                        synchronized caldera detonation (peak 7.12s, <=0.15s sync!)
// 0 LOC in crates/: pure stdlib/motion/{solve,springs,act,lie}.loft + scenes/monolith_golem.

struct PosedBlock {
  center_radius: vec4f,
  info: vec4f,
  planes: array<vec4f, 11>,
}

struct PosedMeta {
  head_pos_jaw: vec4f,
  head_q_inv: vec4f,
  brow_ember: vec4f,
  eye_l: vec4f,
  eye_r: vec4f,
  com_yaw: vec4f,
  groups: array<vec4f, 8>,
  audit0: vec4f,
  lava_sig: vec4f,    // x: rumble_signal (strict 0 in Beats 1-3!), y: roar_peak_signal, z: chest_flash, w: sim_time
  volcano_sig: vec4f, // x: eruption_intensity (peak 7.12s), y: eruption_age, z: wizard_apex_env, w: slam_shock
}

@group(1) @binding(0) var<storage, read_write> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read_write> GolemMeta: array<PosedMeta>;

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

// World crater & foreground contact geometry constants
const CRATER_RIM_Y:     f32   = 1.32;
const WRIST_RIM_OFFSET: f32   = 0.36;
const WRIST_Y_RIM:      f32   = 1.68; // CRATER_RIM_Y + WRIST_RIM_OFFSET
const WRIST_Y_PLANT:    f32   = 0.444;
const ANKLE_Y_PLANT:    f32   = 0.222;

const RIM_GRAB_L: vec3f = vec3f(-1.18, WRIST_Y_RIM, -2.18);
const RIM_GRAB_R: vec3f = vec3f( 1.18, WRIST_Y_RIM, -2.18);
const FL_LAND:    vec3f = vec3f(-0.84, ANKLE_Y_PLANT, 0.02);
const FR_LAND:    vec3f = vec3f( 0.84, ANKLE_Y_PLANT, 0.02);
const WR_L_LAND:  vec3f = vec3f(-1.30, WRIST_Y_PLANT, 1.08);
const WR_R_LAND:  vec3f = vec3f( 1.30, WRIST_Y_PLANT, 1.08);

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

@compute @workgroup_size(1)
fn solve_golem_pose(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x > 0u { return; }

  let target_t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let dt = 1.0 / 120.0;
  let total_ticks = u32(round(target_t * 120.0));

  // Stateful 120 Hz simulation variables
  var bob_y = 0.0;      var bob_vy = 0.0;
  var pitch = 0.06;     var pitch_v = 0.0;
  var roll = 0.0;       var roll_v = 0.0;
  var yaw = 0.0;        var yaw_v = 0.0;
  var twist = 0.0;      var twist_v = 0.0;
  var recoil_z = 0.0;   var recoil_vz = 0.0;
  var shrug_l = 0.0;    var shrug_lv = 0.0;
  var shrug_r = 0.0;    var shrug_rv = 0.0;
  var withers = 0.0;    var withers_v = 0.0;
  var head_yaw = 0.0;   var head_yaw_v = 0.0;
  var head_pitch = 0.0; var head_pitch_v = 0.0;
  var head_roll = 0.0;  var head_roll_v = 0.0;
  var jaw = 0.0;        var jaw_v = 0.0;
  var brow_f = 0.35;    var brow_fv = 0.0;
  var brow_a = 0.0;     var brow_av = 0.0;

  var wr_l_s  = vec3f(-1.26, -0.83, -3.55);
  var wr_l_sv = vec3f(0.0);
  var wr_r_s  = vec3f( 1.18, -0.45, -3.10);
  var wr_r_sv = vec3f(0.0);

  // Final-tick outputs
  var out_com = vec3f(0.0, -2.35, -3.70);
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
  var out_eruption = 0.0;
  var out_erupt_age = 0.0;
  var out_wiz_env = 0.0;
  var out_slam_shock = 0.0;

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    // ---- 1. Beat Envelopes (8.5 s Shaman Obsidian Wizard Arc) ----
    let rise_2a    = sm5(1.18, 1.56, t);
    let climb_2b   = sm5(1.66, 2.46, t);
    let dip_launch = sm5(2.46, 2.66, t) * (1.0 - sm5(2.66, 2.80, t));
    let u_air      = clamp((t - 2.70) / 0.90, 0.0, 1.0);
    let in_air     = select(0.0, sin(PI * u_air), t > 2.70 && t < 3.60);
    let slam_done  = sm5(3.57, 3.65, t);
    let rise_4     = sm5(3.92, 4.35, t);
    let roar_hold  = sm5(4.04, 4.32, t) * (1.0 - sm5(5.68, 5.95, t));
    let chest_win  = sm5(4.48, 4.66, t) * (1.0 - sm5(5.60, 5.82, t));
    let wiz_dip    = sm5(5.78, 6.06, t) * (1.0 - sm5(6.06, 6.32, t));
    let wiz_sweep  = sm5(6.08, 6.56, t);
    let wiz_raise  = sm5(6.52, 7.05, t);
    let wiz_surge  = exp(-pow((t - 7.05) / 0.16, 2.0)) * sm5(6.65, 7.00, t);
    let wiz_breath = sin((t - 7.05) * 5.2) * smstep(7.05, 7.35, t);
    let roar_vib   = sin(t * 41.0) * sm5(4.08, 4.28, t) * (1.0 - sm5(5.65, 5.85, t));

    // ---- 2. Center-of-Mass World Trajectory (Submerged -> Solo Arm Burst -> Rim Haul -> Ballistic Launch -> Foreground) ----
    var com_y_base = mix(-2.35, -1.18, rise_2a);
    com_y_base = mix(com_y_base, 0.36, climb_2b);
    com_y_base -= 0.24 * dip_launch;
    var com_z = mix(-3.70, -3.28, sm5(1.22, 1.62, t));
    com_z = mix(com_z, -2.76, sm5(1.75, 2.50, t));

    if t >= 2.70 && t < 3.60 {
      let u_z = 0.35 * u_air + 0.65 * smstep(0.0, 1.0, u_air);
      com_z = mix(-2.76, 0.55, u_z);
      // True gravity parabola: apex com_y = 0.10 + 1.85 = 1.95m -> pelvis_y = 2.87m (1.55m above 1.32m rim!)
      com_y_base = mix(0.36, -0.16, u_air) + 4.0 * 1.85 * u_air * (1.0 - u_air);
    } else if t >= 3.60 {
      com_z = 0.55;
      com_y_base = mix(-0.16, 0.14, rise_4) - 0.12 * wiz_dip + 0.05 * wiz_raise + 0.025 * wiz_breath;
    }

    // ---- 3. STRICT BEAT 4-5 LAVA GATING & SYNCHRONIZED CALDERA DETONATION ----
    // Beats 1-3 (t <= 4.00 s): strictly 0.0000 (cold jet-black obsidian eyes & zero glowing fissures!)
    let chest_flash_raw = pulse_decay(t, 4.74, 10.0) + pulse_decay(t, 5.10, 10.0) + pulse_decay(t, 5.46, 11.0);
    let chest_flash = select(0.0, clamp(chest_flash_raw, 0.0, 1.0), t > 4.00);
    let beat45_gate = select(0.0, 1.0, t > 4.00);
    let rumble_sig = beat45_gate * clamp(sm5(4.01, 4.34, t) * 0.96 + 0.12 * chest_flash, 0.0, 1.0);
    let vocal_grit = (0.5 + 0.5 * sin(t * 41.0) * 0.65 + 0.35 * sin(t * 67.0)) * 0.12;
    let roar_pk_b4 = (0.88 + vocal_grit) * sm5(4.04, 4.32, t) * (1.0 - 0.32 * sm5(5.55, 6.05, t));
    let wiz_pk_b5  = sm5(6.35, 7.05, t);
    let roar_pk_sig = beat45_gate * clamp(max(roar_pk_b4, wiz_pk_b5) + 0.18 * chest_flash, 0.0, 1.0);

    // Synchronized Caldera Detonation: onset 6.65s, exact peak = 1.000 at t = 7.12s (0.07s after wizard apex 7.05s!)
    var eruption_int = 0.0;
    if t > 6.65 {
      if t <= 7.12 {
        eruption_int = sm5(6.65, 7.12, t);
      } else {
        eruption_int = 0.86 + 0.14 * exp(-1.6 * (t - 7.12));
      }
    }
    let erupt_age = max(0.0, t - 6.65);
    let slam_shock = pulse_decay(t, 3.60, 3.8);

    // ---- 4. Second-Order Disney Springs for Weight, Recoil & Follow-Through ----
    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, 1.82, step_dt, -0.35); // right hand grabs crater rim
      imp_y += {{IMPACT_IMP}}(t, 2.06, step_dt, -0.35); // left hand grabs crater rim
      imp_y += {{IMPACT_IMP}}(t, 3.60, step_dt, -1.45); // SEISMIC STOMP GROUND SLAM!
      imp_y += {{IMPACT_IMP}}(t, 4.08, step_dt,  1.20); // defiant roar heave
      imp_y += {{IMPACT_IMP}}(t, 6.98, step_dt,  0.65); // shaman wizard zenith surge
    }
    let s_bob = {{SPRING_IMP}}(bob_y, bob_vy, 0.0, imp_y, 3.6, 0.56, step_dt);
    bob_y = s_bob.x * select(1.0, 0.0, t < 1.30);
    bob_vy = s_bob.y * select(1.0, 0.0, t < 1.30);

    let yaw_tgt = -0.18 * sm5(1.32, 1.75, t) * (1.0 - sm5(1.92, 2.34, t))
                + 0.04 * sin((t - 7.05) * 1.8) * wiz_raise;
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 3.2, 0.62, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    let pitch_tgt = 0.06 * (1.0 - rise_2a)
      + 0.14 * sm5(1.80, 2.45, t) * (1.0 - sm5(2.70, 3.05, t))
      + 0.22 * dip_launch
      + 0.24 * in_air
      + 0.28 * slam_done * (1.0 - rise_4)
      - 0.22 * roar_hold
      + 0.10 * chest_win
      + 0.20 * wiz_dip
      - (0.16 + 0.04 * wiz_surge + 0.02 * wiz_breath) * wiz_raise;
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 3.60, step_dt,  1.45);
      imp_p += {{IMPACT_IMP}}(t, 4.08, step_dt, -1.80);
      imp_p += {{IMPACT_IMP}}(t, 4.74, step_dt, -1.35);
      imp_p += {{IMPACT_IMP}}(t, 5.10, step_dt, -1.35);
      imp_p += {{IMPACT_IMP}}(t, 5.46, step_dt, -1.55);
      imp_p += {{IMPACT_IMP}}(t, 7.02, step_dt, -1.10);
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.52, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let roll_tgt = 0.12 * sm5(1.30, 1.75, t) * (1.0 - sm5(1.90, 2.28, t))
                 + 0.03 * sin((t - 7.05) * 2.2) * wiz_raise;
    let s_roll = {{SPRING_F}}(roll, roll_v, roll_tgt, 3.4, 0.58, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    let b1 = smstep(4.50, 4.72, t) * (1.0 - smstep(4.74, 4.96, t));
    let b2 = smstep(4.84, 5.08, t) * (1.0 - smstep(5.10, 5.32, t));
    let b3 = smstep(5.20, 5.44, t) * (1.0 - smstep(5.46, 5.68, t));
    let twist_tgt = -0.20 * sm5(1.30, 1.72, t) * (1.0 - sm5(1.88, 2.25, t))
                  + 0.18 * (b1 + b3 - b2);
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 4.74, step_dt, -1.65);
      imp_tw += {{IMPACT_IMP}}(t, 5.10, step_dt,  1.65);
      imp_tw += {{IMPACT_IMP}}(t, 5.46, step_dt, -1.90);
    }
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.2, 0.46, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    let recoil_tgt = 0.06 * roar_hold + 0.04 * wiz_raise;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 4.74, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.10, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.46, step_dt, -1.65);
    }
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.38, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    let sh_l_tgt = 0.14 * climb_2b * (1.0 - slam_done) + 0.16 * roar_hold + 0.10 * (b1 + b3) + (0.24 + 0.06 * wiz_surge) * wiz_raise;
    let sh_r_tgt = 0.16 * rise_2a * (1.0 - slam_done) + 0.16 * roar_hold + 0.12 * b2 + (0.24 + 0.06 * wiz_surge) * wiz_raise;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 4.74, step_dt, 1.0) + {{IMPACT_IMP}}(t, 5.46, step_dt, 1.1);
      imp_sr = {{IMPACT_IMP}}(t, 5.10, step_dt, 1.0);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.0, 0.50, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.0, 0.50, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    let withers_tgt = 0.15 * climb_2b + 0.28 * roar_hold + 0.24 * wiz_raise;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 3.60, step_dt, 2.2);
      imp_w += {{IMPACT_IMP}}(t, 4.08, step_dt, 3.2);
      imp_w += {{IMPACT_IMP}}(t, 4.74, step_dt, 2.5);
      imp_w += {{IMPACT_IMP}}(t, 5.10, step_dt, 2.5);
      imp_w += {{IMPACT_IMP}}(t, 5.46, step_dt, 2.8);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // Head acting: gaze lock straight at camera on rim climb -> fierce downward aim in leap ->
    // thrown-back roaring scream -> proud shaman skyward-forward gaze at detonation!
    let hy_tgt = -yaw * sm5(1.85, 2.30, t);
    let hp_tgt = -0.10 * climb_2b * (1.0 - sm5(2.65, 3.00, t))
      + 0.16 * in_air
      - 0.28 * roar_hold + 0.028 * roar_vib
      + 0.08 * chest_win
      - (0.24 + 0.08 * wiz_surge) * wiz_raise;
    let hr_tgt = 0.08 * roar_hold - 0.06 * wiz_raise;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 3.60, step_dt,  1.6);
      imp_hp += {{IMPACT_IMP}}(t, 4.08, step_dt, -2.4);
      imp_hp += {{IMPACT_IMP}}(t, 4.74, step_dt,  0.9);
      imp_hp += {{IMPACT_IMP}}(t, 5.10, step_dt,  0.9);
      imp_hp += {{IMPACT_IMP}}(t, 5.46, step_dt,  1.0);
    }
    let s_hy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.54, step_dt);
    head_yaw = s_hy.x; head_yaw_v = s_hy.y;
    let s_hp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.44, step_dt);
    head_pitch = s_hp.x; head_pitch_v = s_hp.y;
    let s_hr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.6, 0.48, step_dt);
    head_roll = s_hr.x; head_roll_v = s_hr.y;

    let jaw_tgt = (0.245 + 0.022 * roar_vib) * roar_hold + (0.14 + 0.06 * wiz_surge) * wiz_raise;
    let imp_j = select(0.0, {{IMPACT_IMP}}(t, 4.06, step_dt, 2.4) + {{IMPACT_IMP}}(t, 7.02, step_dt, 1.4), step_dt > 0.0);
    let s_jaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, step_dt);
    jaw = s_jaw.x; jaw_v = s_jaw.y;

    let bf_tgt = 0.45 + 0.45 * climb_2b + 0.30 * roar_hold + 0.15 * wiz_raise;
    let ba_tgt = -0.15 * roar_hold + 0.25 * wiz_raise;
    let s_bf = {{SPRING_F}}(brow_f, brow_fv, bf_tgt, 4.5, 0.55, step_dt);
    brow_f = s_bf.x; brow_fv = s_bf.y;
    let s_ba = {{SPRING_F}}(brow_a, brow_av, ba_tgt, 3.8, 0.50, step_dt);
    brow_a = s_ba.x; brow_av = s_ba.y;

    // ---- 5. Pelvis & Torso Forward Kinematics ----
    let com_y = com_y_base + bob_y;
    let yaw_q = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
    let pelvis_pos = vec3f(0.0, com_y, com_z) + {{Q_ROT}}(yaw_q, BIND_PELVIS);
    let pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.40);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.60));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let flare_x = 0.12 * roar_hold + 0.16 * wiz_raise;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, 0.0));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, 0.0));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // ---- 6. Wrist Trajectories Across All 5 Beats ----
    // Chest-local helper positions for Beats 4-5
    let l_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.82, 1.54 + 0.04 * roar_vib - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let r_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.82, 1.54 - 0.04 * roar_vib - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.06, 1.98 - BIND_SPINE.y, 0.40 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.36, 1.52 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.06, 1.98 - BIND_SPINE.y, 0.40 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.36, 1.52 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let l_gather = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.96, 1.12 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
    let r_gather = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.96, 1.12 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
    let l_wide   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.36, 2.38 - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
    let r_wide   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.36, 2.38 - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
    let wiz_h    = 4.10 + 0.16 * wiz_surge + 0.04 * wiz_breath;
    let l_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.66, wiz_h - BIND_SPINE.y, 0.24 - BIND_SPINE.z));
    let r_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.66, wiz_h - 0.08 - BIND_SPINE.y, 0.24 - BIND_SPINE.z));

    // RIGHT ARM (+X, viewer right): Shoots SOLO vertically through magma crust (1.20-1.54s -> y=2.66m!) -> slams & grabs rim at 1.82s!
    var wr_r_raw = vec3f(1.18, -0.45, -3.10);
    if t >= 1.20 && t < 1.54 {
      let u = sm5(1.20, 1.54, t);
      wr_r_raw = {{BEZIER3}}(
        vec3f(1.18, -0.45, -3.10),
        vec3f(1.22,  0.85, -2.98),
        vec3f(1.22,  2.35, -2.80),
        vec3f(1.20,  2.66, -2.72), u
      );
    } else if t >= 1.54 && t < 1.82 {
      let u = sm5(1.54, 1.82, t);
      wr_r_raw = {{BEZIER3}}(
        vec3f(1.20,  2.66, -2.72),
        vec3f(1.22,  2.62, -2.38),
        vec3f(1.20,  2.12, -2.18),
        RIM_GRAB_R, u
      );
    } else if t >= 1.82 && t < 2.70 {
      wr_r_raw = RIM_GRAB_R; // LOCKED world-space contact onto basalt crater rim!
    } else if t >= 2.70 && t < 3.60 {
      let u = clamp((t - 2.70) / 0.90, 0.0, 1.0);
      wr_r_raw = {{BEZIER3}}(
        RIM_GRAB_R,
        vec3f(1.52, 3.25, -1.45),
        vec3f(1.58, 3.10,  0.22),
        WR_R_LAND, smstep(0.0, 1.0, u)
      );
    } else if t >= 3.60 && t < 3.92 {
      wr_r_raw = WR_R_LAND; // LOCKED foreground ground-slam fist contact!
    } else if t >= 3.92 && t < 4.52 {
      let u = sm5(3.92, 4.35, t);
      wr_r_raw = {{BEZIER3}}(WR_R_LAND, WR_R_LAND + vec3f(0.45, 0.85, -0.10), r_roar + vec3f(0.25, -0.20, 0.15), r_roar, u);
    } else if t >= 4.52 && t < 5.78 {
      if t < 4.84 {
        wr_r_raw = mix(r_roar, r_wind, sm5(4.52, 4.84, t));
      } else if t < 5.10 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.98, 1.88 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.10, 1.62 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(4.84, 5.10, t));
      } else if t < 5.48 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.05, 1.54 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.85, 1.72 - BIND_SPINE.y, 0.65 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_strike, c1, c2, r_roar, sm5(5.10, 5.48, t));
      } else {
        wr_r_raw = mix(r_roar, r_gather, sm5(5.48, 5.78, t));
      }
    } else if t >= 5.78 {
      if t < 6.08 {
        wr_r_raw = r_gather;
      } else if t < 6.56 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.82, 1.25 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.44, 1.92 - BIND_SPINE.y, 0.60 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_gather, c1, c2, r_wide, sm5(6.08, 6.56, t));
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.50, 3.05 - BIND_SPINE.y, 0.34 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.15, 3.82 - BIND_SPINE.y, 0.26 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_wide, c1, c2, r_wizard, sm5(6.56, 7.05, t));
      }
    }

    // LEFT ARM (-X, viewer left): Tracks submerged torso cleanly, then arcs outward & grabs rim at 2.06s (0 IK snaps!)
    var wr_l_raw = vec3f(-1.26, com_y_base + 1.52, com_z + 0.15);
    if t >= 1.58 && t < 2.06 {
      let u = sm5(1.58, 2.06, t);
      wr_l_raw = {{BEZIER3}}(
        vec3f(-1.26, 0.34, -3.13),
        vec3f(-1.54, 1.65, -2.92),
        vec3f(-1.42, 2.15, -2.36),
        RIM_GRAB_L, u
      );
    } else if t >= 2.06 && t < 2.70 {
      wr_l_raw = RIM_GRAB_L; // LOCKED world-space contact onto basalt crater rim!
    } else if t >= 2.70 && t < 3.60 {
      let u = clamp((t - 2.70) / 0.90, 0.0, 1.0);
      wr_l_raw = {{BEZIER3}}(
        RIM_GRAB_L,
        vec3f(-1.52, 3.25, -1.45),
        vec3f(-1.58, 3.10,  0.22),
        WR_L_LAND, smstep(0.0, 1.0, u)
      );
    } else if t >= 3.60 && t < 3.92 {
      wr_l_raw = WR_L_LAND; // LOCKED foreground ground-slam fist contact!
    } else if t >= 3.92 && t < 4.38 {
      let u = sm5(3.92, 4.35, t);
      wr_l_raw = {{BEZIER3}}(WR_L_LAND, WR_L_LAND + vec3f(-0.45, 0.85, -0.10), l_roar + vec3f(-0.25, -0.20, 0.15), l_roar, u);
    } else if t >= 4.38 && t < 5.78 {
      if t < 4.50 {
        wr_l_raw = mix(l_roar, l_wind, sm5(4.38, 4.50, t));
      } else if t < 4.74 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.98, 1.88 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.10, 1.62 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(4.50, 4.74, t));
      } else if t < 5.20 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.18, 1.54 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.02, 1.80 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_wind, sm5(4.74, 5.20, t));
      } else if t < 5.46 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.00, 1.90 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.08, 1.60 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.20, 5.46, t));
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.84, 1.38 - BIND_SPINE.y, 0.90 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.98, 1.20 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_gather, sm5(5.46, 5.78, t));
      }
    } else if t >= 5.78 {
      if t < 6.08 {
        wr_l_raw = l_gather;
      } else if t < 6.56 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.82, 1.25 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.44, 1.92 - BIND_SPINE.y, 0.60 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_gather, c1, c2, l_wide, sm5(6.08, 6.56, t));
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.50, 3.05 - BIND_SPINE.y, 0.34 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.15, 3.82 - BIND_SPINE.y, 0.26 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wide, c1, c2, l_wizard, sm5(6.56, 7.05, t));
      }
    }

    // Spring follow active only during free-air Beats 4-5 (strict 0.000mm contact lock on rim grab & ground slam!)
    let free_arm = smstep(3.92, 4.18, t);
    let hz_w = select(4.6, 7.4, t < 5.85);
    let zeta_w = select(0.58, 0.68, t < 5.85);
    let lx = {{SPRING_F}}(wr_l_s.x, wr_l_sv.x, wr_l_raw.x, hz_w, zeta_w, step_dt);
    let ly = {{SPRING_F}}(wr_l_s.y, wr_l_sv.y, wr_l_raw.y, hz_w, zeta_w, step_dt);
    let lz = {{SPRING_F}}(wr_l_s.z, wr_l_sv.z, wr_l_raw.z, hz_w, zeta_w, step_dt);
    let rx = {{SPRING_F}}(wr_r_s.x, wr_r_sv.x, wr_r_raw.x, hz_w, zeta_w, step_dt);
    let ry = {{SPRING_F}}(wr_r_s.y, wr_r_sv.y, wr_r_raw.y, hz_w, zeta_w, step_dt);
    let rz = {{SPRING_F}}(wr_r_s.z, wr_r_sv.z, wr_r_raw.z, hz_w, zeta_w, step_dt);
    wr_l_s = mix(wr_l_raw, vec3f(lx.x, ly.x, lz.x), free_arm);
    wr_l_sv = vec3f(lx.y, ly.y, lz.y) * free_arm;
    wr_r_s = mix(wr_r_raw, vec3f(rx.x, ry.x, rz.x), free_arm);
    wr_r_sv = vec3f(rx.y, ry.y, rz.y) * free_arm;

    if tick == total_ticks {
      // ---- 7. Hind Legs Trajectory (Inner Caldera Climb -> Tucked Airborne Leap -> Ground-Slam Plant) ----
      var ank_l_tgt = vec3f(-0.84, pelvis_pos.y - 0.80, pelvis_pos.z - 0.14);
      var ank_r_tgt = vec3f( 0.84, pelvis_pos.y - 0.80, pelvis_pos.z - 0.14);
      if t >= 2.70 && t < 3.60 {
        let u = clamp((t - 2.70) / 0.90, 0.0, 1.0);
        let u_leg = 0.25 * u + 0.75 * smstep(0.0, 1.0, u);
        let p0_l = vec3f(-0.84, 0.37, -3.35);
        let p0_r = vec3f( 0.84, 0.37, -3.35);
        ank_l_tgt = {{BEZIER3}}(p0_l, vec3f(-0.86, 2.25, -2.15), vec3f(-0.86, 1.78, -0.45), FL_LAND, u_leg);
        ank_r_tgt = {{BEZIER3}}(p0_r, vec3f( 0.86, 2.25, -2.15), vec3f( 0.86, 1.78, -0.45), FR_LAND, u_leg);
      } else if t >= 3.60 {
        ank_l_tgt = FL_LAND;
        ank_r_tgt = FR_LAND;
      }

      // Smoothly elevate arm rest_dir & pole during Beat 2 upward crust burst & Beat 5 overhead wizard summon
      // so dot(along, rest_dir) stays > 0.55 everywhere (mathematically eliminates overhead IK pole flip!).
      let burst_elev_r = sm5(1.26, 1.54, t) * (1.0 - sm5(1.62, 1.92, t));
      let burst_elev_l = sm5(1.56, 1.82, t) * (1.0 - sm5(1.90, 2.15, t));
      let wiz_elev     = sm5(6.18, 6.96, t);
      let elev_l = clamp(max(burst_elev_l * 0.65, wiz_elev), 0.0, 1.0);
      let elev_r = clamp(max(burst_elev_r * 0.72, wiz_elev), 0.0, 1.0);

      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(mix(vec3f(-0.22, -0.82, 0.52), vec3f(-0.55, 0.78, 0.28), elev_l)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(mix(vec3f(-0.50, -0.12, -0.86), vec3f(-0.82, -0.26, -0.50), elev_l)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(mix(vec3f( 0.22, -0.82, 0.52), vec3f( 0.55, 0.78, 0.28), elev_r)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(mix(vec3f( 0.50, -0.12, -0.86), vec3f( 0.82, -0.26, -0.50), elev_r)));

      let leg_rest_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.18, -0.96, -0.18)));
      let leg_pole_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.35,  0.25,  0.90)));
      let leg_rest_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.18, -0.96, -0.18)));
      let leg_pole_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.35,  0.25,  0.90)));

      // Tight soft=0.03 during rim grab & ground slam -> 0.000mm contact error!
      let soft_arm = mix(0.03, 0.07, smstep(4.00, 4.50, t));
      let soft_leg = 0.04;

      out_wr_l  = {{SOFT_END}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, soft_arm);
      out_el_l  = {{SOFT_IK}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, arm_rest_l, soft_arm);
      out_wr_r  = {{SOFT_END}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, soft_arm);
      out_el_r  = {{SOFT_IK}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, arm_rest_r, soft_arm);

      out_ank_l = {{SOFT_END}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, soft_leg);
      out_kn_l  = {{SOFT_IK}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, leg_rest_l, soft_leg);
      out_ank_r = {{SOFT_END}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, soft_leg);
      out_kn_r  = {{SOFT_IK}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, leg_rest_r, soft_leg);

      out_com = vec3f(0.0, com_y, com_z);
      out_pelvis_pos = pelvis_pos;
      out_pelvis_q = pelvis_q;
      out_chest_pos = chest_pos;
      out_spine_q = spine_q;
      out_sh_l = sh_l;
      out_sh_r = sh_r;
      out_hip_l = hip_l;
      out_hip_r = hip_r;
      out_hand_open = sm5(6.15, 6.95, t);
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = chest_flash;
      out_eruption = eruption_int;
      out_erupt_age = erupt_age;
      out_wiz_env = wiz_raise;
      out_slam_shock = slam_shock;
    }
  }

  // ---- 8. Build Exact Rigid Bone Frames for All 65 Obsidian Slabs + Head ----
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

  let act_phase   = sm5(3.95, 4.35, target_t);
  let roar_phase  = sm5(4.02, 4.35, target_t) * (1.0 - sm5(5.65, 5.95, target_t));
  let chest_phase = sm5(4.48, 4.68, target_t) * (1.0 - sm5(5.62, 5.82, target_t));
  let wiz_phase   = sm5(6.20, 7.00, target_t);

  let hand_yaw_l   = (yaw + 0.42 * roar_phase + 0.85 * chest_phase - 0.35 * wiz_phase) * act_phase;
  let hand_pitch_l = (-0.28 - 0.42 * roar_phase + 0.16 * chest_phase - 1.45 * wiz_phase) * act_phase;
  let hand_roll_l  = (0.60 * roar_phase + 0.72 * chest_phase + 2.40 * wiz_phase) * act_phase;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = (yaw - 0.42 * roar_phase - 0.85 * chest_phase + 0.35 * wiz_phase) * act_phase;
  let hand_pitch_r = (-0.28 - 0.42 * roar_phase + 0.16 * chest_phase - 1.45 * wiz_phase) * act_phase;
  let hand_roll_r  = (-0.60 * roar_phase - 0.72 * chest_phase - 2.40 * wiz_phase) * act_phase;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let air_foot_pitch = -0.35 * select(0.0, sin(PI * clamp((target_t - 2.70) / 0.90, 0.0, 1.0)), target_t > 2.70 && target_t < 3.60);
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(0.0, air_foot_pitch, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(0.0, air_foot_pitch, 0.0));

  var g_min: array<vec3f, 8>;
  var g_max: array<vec3f, 8>;
  for (var g = 0u; g < 8u; g = g + 1u) {
    g_min[g] = vec3f( 1e5);
    g_max[g] = vec3f(-1e5);
  }

  for (var i: u32 = 0u; i < 65u; i = i + 1u) {
    var center_b = {{SLAB_LAYOUT}}(i, 0u).xyz;
    var axis_b   = {{SLAB_LAYOUT}}(i, 1u).xyz;
    let rad_tone = {{SLAB_LAYOUT}}(i, 2u);
    let radii    = rad_tone.xyz;
    let tone     = rad_tone.w;

    var bf = f_chest;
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

    var q_finger = vec4f(0.0, 0.0, 0.0, 1.0);
    if out_hand_open > 0.001 && ((i >= 23u && i <= 32u) || (i >= 48u && i <= 57u)) {
      let is_l = i <= 32u;
      let kn_bar = select(vec3f(1.46, 0.25, 1.24), vec3f(-1.46, 0.25, 0.98), is_l);
      let spread_x = clamp((center_b.x - kn_bar.x) * 2.2, -1.0, 1.0);
      let q_uncurl = rot_yxz(spread_x * 0.26 * out_hand_open, -0.62 * out_hand_open, 0.0);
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

    let a_w = ux_w / radii.x;
    let b_w = uy_w / radii.y;
    let d_w = uz_w / radii.z;
    let radius = 1.20 * max(radii.x, max(radii.y, radii.z));
    let k_sm   = 0.13 * min(radii.x, min(radii.y, radii.z));

    var planes: array<vec4f, 11>;
    for (var p: u32 = 0u; p < 11u; p = p + 1u) {
      planes[p] = {{BLOCK_SUPPORT}}(a_w, b_w, d_w, p);
    }

    let grp = slab_group(i);
    g_min[grp] = min(g_min[grp], c_w - vec3f(radius));
    g_max[grp] = max(g_max[grp], c_w + vec3f(radius));
    GolemBlocks[i] = PosedBlock(vec4f(c_w, radius), vec4f(k_sm, tone, f32(grp), 0.0), planes);
  }

  // Head & Ember Eyes transform
  let neck_w = xform_pt(f_chest, BIND_NECK);
  let head_q = {{Q_MUL}}(out_spine_q, rot_yxz(head_yaw, head_pitch, head_roll));
  let head_w = neck_w + {{Q_ROT}}(head_q, BIND_HEAD - BIND_NECK);
  let head_q_inv = {{Q_CONJ}}(head_q);
  let eye_l_w = head_w + {{Q_ROT}}(head_q, {{EMBER_CENTER}}(0u) - BIND_HEAD);
  let eye_r_w = head_w + {{Q_ROT}}(head_q, {{EMBER_CENTER}}(1u) - BIND_HEAD);

  var groups_out: array<vec4f, 8>;
  for (var g = 0u; g < 7u; g = g + 1u) {
    let gc = 0.5 * (g_min[g] + g_max[g]);
    let gr = length(g_max[g] - gc) + 0.02;
    groups_out[g] = vec4f(gc, gr);
  }
  groups_out[7] = vec4f(head_w, 0.96);

  let el_l_deg = degrees({{HINGE_ANGLE}}(out_sh_l, out_el_l, out_wr_l));
  let el_r_deg = degrees({{HINGE_ANGLE}}(out_sh_r, out_el_r, out_wr_r));
  let kn_l_deg = degrees({{HINGE_ANGLE}}(out_hip_l, out_kn_l, out_ank_l));
  let kn_r_deg = degrees({{HINGE_ANGLE}}(out_hip_r, out_kn_r, out_ank_r));

  let brow_proj = 0.015 + 0.028 * brow_f;
  // Strictly zero ember boost during Beats 1-3 (t <= 4.00s); blazing in Beats 4-5!
  let ember_mag = select(0.0, 1.2 + 1.4 * out_rumble + 2.8 * out_roar_pk + 0.65 * out_flash, target_t > 4.00);
  GolemMeta[0] = PosedMeta(
    vec4f(head_w, jaw),
    head_q_inv,
    vec4f(brow_proj, brow_f, brow_a, ember_mag),
    vec4f(eye_l_w, 0.14),
    vec4f(eye_r_w, 0.14),
    vec4f(out_com.x, out_com.y, out_com.z, yaw),
    groups_out,
    vec4f(el_l_deg, el_r_deg, kn_l_deg, kn_r_deg),
    vec4f(out_rumble, out_roar_pk, out_flash, target_t),
    vec4f(out_eruption, out_erupt_age, out_wiz_env, out_slam_shock)
  );
}
