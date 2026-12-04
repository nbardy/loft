// Wave 1.6 Director's Cut: Stateful 120 Hz Gorilla Knuckle-Vault Arm-Hoist Run +
// Dual-Signal Lava Acting + Soft-IK + Disney Springs for the 66-rock Obsidian Monolith Golem.
// Every motion primitive is compiled from stdlib/motion/{solve,dcm,springs,act,lie}.loft.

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
  lava_sig: vec4f, // x: rumble_signal (seam scope 0..1), y: roar_peak_signal (HDR & orange->crimson 0..1), z: impact_flash, w: sim_time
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

// Exact 11-plane SDF flush grounding (~1 mm above y = 0, zero penetration, zero hover)
const WRIST_Y_PLANT: f32 = 0.444;
const ANKLE_Y_PLANT: f32 = 0.222;

const WALK_YAW: f32 = 0.56;
const RUN_DIST: f32 = 3.15;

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

fn walk_dir() -> vec2f { return vec2f(sin(WALK_YAW), cos(WALK_YAW)); }
fn walk_right() -> vec2f { return vec2f(cos(WALK_YAW), -sin(WALK_YAW)); }
fn start_xz() -> vec2f { return -walk_dir() * RUN_DIST; }

fn local_to_world_xz(root_xz: vec2f, yaw: f32, lx: f32, lz: f32) -> vec2f {
  let c = cos(yaw);
  let s = sin(yaw);
  return vec2f(root_xz.x + c * lx + s * lz, root_xz.y - s * lx + c * lz);
}

fn run_pt(s_frac: f32, home: vec2f) -> vec2f {
  let r = start_xz() + walk_dir() * (RUN_DIST * s_frac);
  return local_to_world_xz(r, WALK_YAW, home.x, home.y);
}

struct StepSample { pos: vec3f, swing_env: f32, swing_u: f32 }

fn eval_step3(t: f32, t0: f32, d0: f32, t1: f32, d1: f32, t2: f32, d2: f32,
              p0: vec2f, p1: vec2f, p2: vec2f, p3: vec2f,
              lift_h: f32, lat_vec: vec3f) -> StepSample {
  if t < t0 { return StepSample(vec3f(p0.x, 0.0, p0.y), 0.0, 0.0); }
  if t < t0 + d0 {
    let u = (t - t0) / d0;
    let pos = {{SWING_ARC}}(vec3f(p0.x, 0.0, p0.y), vec3f(p1.x, 0.0, p1.y), vec3f(0.0, lift_h, 0.0), lat_vec, u);
    return StepSample(pos, sin(PI * u), u);
  }
  if t < t1 { return StepSample(vec3f(p1.x, 0.0, p1.y), 0.0, 0.0); }
  if t < t1 + d1 {
    let u = (t - t1) / d1;
    let pos = {{SWING_ARC}}(vec3f(p1.x, 0.0, p1.y), vec3f(p2.x, 0.0, p2.y), vec3f(0.0, lift_h, 0.0), lat_vec, u);
    return StepSample(pos, sin(PI * u), u);
  }
  if t < t2 { return StepSample(vec3f(p2.x, 0.0, p2.y), 0.0, 0.0); }
  if t < t2 + d2 {
    let u = (t - t2) / d2;
    let pos = {{SWING_ARC}}(vec3f(p2.x, 0.0, p2.y), vec3f(p3.x, 0.0, p3.y), vec3f(0.0, lift_h, 0.0), lat_vec, u);
    return StepSample(pos, sin(PI * u), u);
  }
  return StepSample(vec3f(p3.x, 0.0, p3.y), 0.0, 0.0);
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

  let wdir = walk_dir();
  let wrgt = walk_right();
  let s_xz = start_xz();

  // 3 Explosive Charging Gorilla Arm-Vault Bounds over 0.0 -> 2.40 s!
  let hl_home = vec2f(-1.34,  0.46);
  let hr_home = vec2f( 1.34,  0.46);
  let fl_home = vec2f(-0.78, -0.44);
  let fr_home = vec2f( 0.78, -0.44);

  let hl_p0 = run_pt(0.08, hl_home);
  let hl_p1 = run_pt(0.41, hl_home);
  let hl_p2 = run_pt(0.74, hl_home);
  let hl_p3 = run_pt(1.00, hl_home);

  let hr_p0 = run_pt(0.11, hr_home);
  let hr_p1 = run_pt(0.44, hr_home);
  let hr_p2 = run_pt(0.77, hr_home);
  let hr_p3 = run_pt(1.00, hr_home);

  let fr_p0 = run_pt(0.00, fr_home);
  let fr_p1 = run_pt(0.34, fr_home);
  let fr_p2 = run_pt(0.68, fr_home);
  let fr_p3 = run_pt(0.96, fr_home);

  let fl_p0 = run_pt(0.00, fl_home);
  let fl_p1 = run_pt(0.34, fl_home);
  let fl_p2 = run_pt(0.68, fl_home);
  let fl_p3 = run_pt(0.96, fl_home);

  let fl_final = vec2f(-0.86, -0.42);
  let fr_final = vec2f( 0.86, -0.42);

  // Stateful 120 Hz simulation variables
  var com = s_xz;
  var vel = wdir * 1.25;

  var bob_y = -0.22;   var bob_vy = 0.0;
  var pitch = 0.14;    var pitch_v = 0.0;
  var roll = 0.0;      var roll_v = 0.0;
  var yaw = WALK_YAW;  var yaw_v = 0.0;
  var twist = 0.0;     var twist_v = 0.0;
  var recoil_z = 0.0;  var recoil_vz = 0.0;
  var shrug_l = 0.0;   var shrug_lv = 0.0;
  var shrug_r = 0.0;   var shrug_rv = 0.0;
  var withers = 0.0;   var withers_v = 0.0;
  var head_yaw = 0.0;  var head_yaw_v = 0.0;
  var head_pitch = 0.04; var head_pitch_v = 0.0;
  var head_roll = 0.0; var head_roll_v = 0.0;
  var jaw = 0.0;       var jaw_v = 0.0;
  var brow_f = 0.0;    var brow_fv = 0.0;
  var brow_a = 0.0;    var brow_av = 0.0;

  var wr_l_s = vec3f(hl_p0.x, WRIST_Y_PLANT, hl_p0.y);
  var wr_l_sv = vec3f(0.0);
  var wr_r_s = vec3f(hr_p0.x, WRIST_Y_PLANT, hr_p0.y);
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
  var out_hl_sw = 0.0;
  var out_hr_sw = 0.0;
  var out_fl_sw = 0.0;
  var out_fr_sw = 0.0;
  var out_rumble = 0.0;
  var out_roar_pk = 0.0;
  var out_flash = 0.0;

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    // 1. Arm-Vault Knuckle-Run Contact Plan -> Pivot Turn -> Combat Stance
    let hl_st = eval_step3(t, 0.42, 0.36, 1.22, 0.36, 1.98, 0.34, hl_p0, hl_p1, hl_p2, hl_p3, 0.25, vec3f(-wrgt.x, 0.0, -wrgt.y) * 0.09);
    let hr_st = eval_step3(t, 0.48, 0.36, 1.28, 0.36, 2.04, 0.32, hr_p0, hr_p1, hr_p2, hr_p3, 0.25, vec3f( wrgt.x, 0.0,  wrgt.y) * 0.09);
    var fr_st = eval_step3(t, 0.06, 0.36, 0.86, 0.36, 1.66, 0.36, fr_p0, fr_p1, fr_p2, fr_p3, 0.16, vec3f( wrgt.x, 0.0,  wrgt.y) * 0.05);
    var fl_st = eval_step3(t, 0.11, 0.36, 0.91, 0.36, 1.71, 0.36, fl_p0, fl_p1, fl_p2, fl_p3, 0.16, vec3f(-wrgt.x, 0.0, -wrgt.y) * 0.05);

    if t >= 2.64 {
      let u_fr = clamp((t - 2.64) / 0.44, 0.0, 1.0);
      fr_st.pos = {{SWING_ARC}}(vec3f(fr_p3.x, 0.0, fr_p3.y), vec3f(fr_final.x, 0.0, fr_final.y), vec3f(0.0, 0.11, 0.0), vec3f(0.10, 0.0, 0.05), u_fr);
      fr_st.swing_env = select(0.0, sin(PI * u_fr), u_fr < 1.0);
    }
    if t >= 3.00 {
      let u_fl = clamp((t - 3.00) / 0.44, 0.0, 1.0);
      fl_st.pos = {{SWING_ARC}}(vec3f(fl_p3.x, 0.0, fl_p3.y), vec3f(fl_final.x, 0.0, fl_final.y), vec3f(0.0, 0.11, 0.0), vec3f(-0.10, 0.0, 0.05), u_fl);
      fl_st.swing_env = select(0.0, sin(PI * u_fl), u_fl < 1.0);
    }

    let hl_sw = hl_st.swing_env;
    let hr_sw = hr_st.swing_env;
    let fl_sw = fl_st.swing_env;
    let fr_sw = fr_st.swing_env;

    // 2. Pendulum Arm-Hoist Vault & Spore-DCM Centroidal Guidance
    var v1 = vec2f(0.0);
    var v2 = vec2f(0.0);
    var v3 = vec2f(0.0);
    if t >= 0.02 && t <= 0.46 { v1 = {{VAULT_HOIST}}((t - 0.02) / 0.44, 0.24, 0.16); }
    if t >= 0.82 && t <= 1.26 { v2 = {{VAULT_HOIST}}((t - 0.82) / 0.44, 0.26, 0.18); }
    if t >= 1.62 && t <= 2.04 { v3 = {{VAULT_HOIST}}((t - 1.62) / 0.42, 0.23, 0.14); }
    let vault_h = v1.x + v2.x + v3.x;
    let vault_surge = v1.y + v2.y + v3.y;

    let w_run = 1.0 - smstep(2.38, 3.20, t);
    let w_fl_h = (1.0 - 0.85 * hl_sw) * (1.0 - smstep(2.86, 3.12, t));
    let w_fr_h = (1.0 - 0.85 * hr_sw) * (1.0 - smstep(2.55, 2.78, t));
    let w_rl   = (1.0 - 0.85 * fl_sw) * (1.0 + 1.6 * (1.0 - w_run));
    let w_rr   = (1.0 - 0.85 * fr_sw) * (1.0 + 1.6 * (1.0 - w_run));

    let run_u = clamp(t / 2.38, 0.0, 1.0);
    let run_prog = mix(run_u, sm5(0.0, 1.0, run_u), 0.22);
    let ref_xz = s_xz + wdir * (RUN_DIST * run_prog + vault_surge);

    let cop_raw = {{DCM_COP}}(hl_st.pos.xz, hr_st.pos.xz, fl_st.pos.xz, fr_st.pos.xz, w_fl_h, w_fr_h, w_rl, w_rr);
    let cop_blend = mix(cop_raw, vec2f(0.0, -0.10), smstep(3.08, 3.60, t));
    let cop_target = mix(ref_xz, cop_blend, 0.16 * w_run + (1.0 - w_run));

    let run_speed = (RUN_DIST / 2.38) * (1.0 - smstep(2.05, 2.40, t));
    let goal_vel = wdir * run_speed + (cop_target - com) * 3.6;
    let tau = {{DCM_TAU}}(1.45, 0.0, 9.81);
    if step_dt > 0.0 {
      let dcm = {{DCM_STEP}}(com, vel, cop_target, goal_vel, tau, step_dt, 1.45, 0.55);
      com = mix(dcm.xy, cop_target, 0.06);
      vel = dcm.zw * 0.96;
    }

    // 3. Dual-Signal Sound-Driven Envelopes & Expressive Beat Envelopes
    let turn_env   = {{BEAT_ENV}}(t, 2.40, 0.22, 0.70, 0.36, 0.14, 0.12);
    // Look-up anticipation (3.10..3.78 s) -> coiled breath dip (3.76..3.96 s) -> roar apex (3.96..5.28 s)
    let lookup_ant = sm5(3.05, 3.55, t) * (1.0 - sm5(3.74, 3.96, t));
    let roar_dip   = sm5(3.70, 3.95, t) * (1.0 - sm5(3.95, 4.14, t));
    let roar_hold  = sm5(3.96, 4.22, t) * (1.0 - sm5(5.08, 5.38, t));
    let chest_win  = sm5(5.26, 5.46, t) * (1.0 - sm5(6.48, 6.68, t));
    let dip_ch     = sm5(6.52, 6.76, t) * (1.0 - sm5(6.76, 7.00, t));
    let chall_on   = sm5(6.68, 7.18, t);

    let breath   = sin((t - 7.10) * 4.0) * smstep(7.00, 7.35, t);
    let roar_vib = sin(t * 41.0) * sm5(4.08, 4.30, t) * (1.0 - sm5(5.04, 5.24, t));

    // Dual-signal lava drives:
    // rumble_signal (0..1): widens orbital lava fracture scope during 2.4-3.9 s look-up anticipation
    let foot_throb = (pulse_decay(t, 0.42, 8.0) + pulse_decay(t, 1.22, 8.0) + pulse_decay(t, 2.02, 8.0) + pulse_decay(t, 2.34, 6.0)) * 0.14;
    let chest_flash = pulse_decay(t, 5.66, 9.0) + pulse_decay(t, 6.02, 9.0) + pulse_decay(t, 6.38, 8.5);
    let rumble_sig = clamp(0.05 + foot_throb * w_run + 0.85 * sm5(2.55, 3.85, t) + 0.12 * roar_hold - 0.24 * sm5(5.35, 7.20, t) + 0.10 * chest_flash + 0.06 * breath * chall_on, 0.0, 1.0);
    // roar_peak_signal (0..1): erupts on 3.9-5.3 s roar apex, surging HDR radiance & shifting orange -> crimson-red!
    let vocal_grit = (0.5 + 0.5 * sin(t * 41.0) * 0.65 + 0.35 * sin(t * 67.0)) * 0.14;
    let roar_pk_sig = clamp((0.88 + vocal_grit) * sm5(3.92, 4.18, t) * (1.0 - sm5(5.05, 5.45, t)) + 0.28 * chest_flash, 0.0, 1.0);

    // 4. Stateful Second-Order Disney Springs
    let yaw_tgt = WALK_YAW * (1.0 - clamp(turn_env, -0.25, 1.25));
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 3.0, 0.62, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    // Trunk bob_y: dynamic +30 cm arm-hoist vaults during run -> crouch inhale -> tall roar -> proud challenge!
    let run_bob = -0.23 + vault_h;
    let bob_tgt = run_bob * w_run
      + (-0.11) * smstep(2.38, 2.75, t) * (1.0 - smstep(3.15, 3.55, t))
      - 0.08 * lookup_ant - 0.19 * roar_dip + 0.10 * roar_hold
      - 0.03 * chest_win - 0.15 * dip_ch + (0.04 + 0.025 * breath) * chall_on;

    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, 0.42, step_dt, -0.75);
      imp_y += {{IMPACT_IMP}}(t, 1.22, step_dt, -0.75);
      imp_y += {{IMPACT_IMP}}(t, 2.02, step_dt, -0.75);
      imp_y += {{IMPACT_IMP}}(t, 0.78, step_dt, -0.45);
      imp_y += {{IMPACT_IMP}}(t, 1.58, step_dt, -0.45);
      imp_y += {{IMPACT_IMP}}(t, 2.34, step_dt, -0.88); // hard braking knuckle-plant at Dais!
      imp_y += {{IMPACT_IMP}}(t, 3.98, step_dt,  1.55); // explosive roar chest heave!
      imp_y += {{IMPACT_IMP}}(t, 6.76, step_dt,  1.05);
    }
    let s_bob = {{SPRING_IMP}}(bob_y, bob_vy, bob_tgt, imp_y, 3.6, 0.47, step_dt);
    bob_y = s_bob.x; bob_vy = s_bob.y;

    // Minimal lateral roll during run (<= 4 deg — ZERO waddle!)
    let run_roll = 0.065 * (hr_sw - hl_sw) * w_run;
    let pivot_roll = -0.12 * smstep(2.45, 2.85, t) * (1.0 - smstep(3.15, 3.55, t));
    let chall_roll = 0.035 * sin((t - 7.10) * 2.0) * chall_on;
    let s_roll = {{SPRING_F}}(roll, roll_v, run_roll + pivot_roll + chall_roll, 3.4, 0.52, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    // Pitch: forward driving surge -> lifts proudly through arm-vault hoist -> arches back on roar!
    let run_pitch = (0.20 - 0.55 * vault_h + 0.05 * (hl_sw + hr_sw)) * w_run;
    let pitch_tgt = run_pitch + 0.14 * lookup_ant + 0.24 * roar_dip - 0.22 * roar_hold
      + 0.06 * chest_win + 0.16 * dip_ch - (0.08 + 0.03 * breath) * chall_on;
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 2.34, step_dt,  0.90); // forward braking pitch into Dais
      imp_p += {{IMPACT_IMP}}(t, 3.98, step_dt, -2.20);
      imp_p += {{IMPACT_IMP}}(t, 5.66, step_dt, -1.65);
      imp_p += {{IMPACT_IMP}}(t, 6.02, step_dt, -1.65);
      imp_p += {{IMPACT_IMP}}(t, 6.38, step_dt, -1.80);
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.5, 0.44, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let beat_l1 = smstep(5.35, 5.62, t) * (1.0 - smstep(5.66, 5.90, t));
    let beat_r  = smstep(5.72, 5.98, t) * (1.0 - smstep(6.02, 6.26, t));
    let beat_l2 = smstep(6.08, 6.34, t) * (1.0 - smstep(6.38, 6.62, t));
    let twist_tgt = 0.06 * (hl_sw - hr_sw) * w_run + 0.18 * (beat_l1 + beat_l2 - beat_r);
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 5.66, step_dt, -1.75);
      imp_tw += {{IMPACT_IMP}}(t, 6.02, step_dt,  1.75);
      imp_tw += {{IMPACT_IMP}}(t, 6.38, step_dt, -2.05);
    }
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.2, 0.40, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    let recoil_tgt = -0.04 * roar_dip + 0.06 * roar_hold + 0.03 * chall_on;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 5.66, step_dt, -1.50);
      imp_rz += {{IMPACT_IMP}}(t, 6.02, step_dt, -1.50);
      imp_rz += {{IMPACT_IMP}}(t, 6.38, step_dt, -1.70);
    }
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.36, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    // Shoulders depress powerfully during arm-vault hoist & lift on forward reach!
    let vault_dep = -0.10 * (vault_h / 0.26) * w_run;
    let sh_l_tgt = (vault_dep + 0.08 * hl_sw * w_run) - 0.08 * roar_dip + 0.18 * roar_hold + 0.11 * (beat_l1 + beat_l2) + (0.10 + 0.025 * breath) * chall_on;
    let sh_r_tgt = (vault_dep + 0.08 * hr_sw * w_run) - 0.08 * roar_dip + 0.18 * roar_hold + 0.13 * beat_r + (0.10 + 0.025 * breath) * chall_on;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 5.66, step_dt, 1.1) + {{IMPACT_IMP}}(t, 6.38, step_dt, 1.2);
      imp_sr = {{IMPACT_IMP}}(t, 6.02, step_dt, 1.1);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.0, 0.44, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.0, 0.44, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    let withers_tgt = 0.12 * lookup_ant + 0.30 * roar_hold + 0.10 * chest_win + 0.12 * chall_on;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 3.98, step_dt, 3.6);
      imp_w += {{IMPACT_IMP}}(t, 5.66, step_dt, 2.8);
      imp_w += {{IMPACT_IMP}}(t, 6.02, step_dt, 2.8);
      imp_w += {{IMPACT_IMP}}(t, 6.38, step_dt, 3.1);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.2, 0.30, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // Head acting: gaze lock on pivot -> DRAMATIC LOOK-UP ANTICIPATION (3.10-3.76s as lava seams widen!)
    // -> coiled dip (3.85s) -> explosive jaw-drop roar (-0.30 rad) -> cocked-brow challenge!
    let gaze_lock = sm5(2.35, 2.82, t);
    let hy_tgt = -yaw * gaze_lock - 0.22 * (1.0 - gaze_lock) * smstep(0.8, 2.35, t);
    let hp_tgt = 0.04 * w_run - 0.24 * lookup_ant + 0.18 * roar_dip - 0.31 * roar_hold + 0.028 * roar_vib + 0.08 * chest_win + 0.15 * chall_on;
    let hr_tgt = -0.05 * run_roll - 0.08 * lookup_ant + 0.18 * roar_hold - 0.14 * chall_on;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 3.98, step_dt, -2.6);
      imp_hp += {{IMPACT_IMP}}(t, 5.66, step_dt,  1.0);
      imp_hp += {{IMPACT_IMP}}(t, 6.02, step_dt,  1.0);
      imp_hp += {{IMPACT_IMP}}(t, 6.38, step_dt,  1.1);
    }
    let s_hy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.52, step_dt);
    head_yaw = s_hy.x; head_yaw_v = s_hy.y;
    let s_hp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.42, step_dt);
    head_pitch = s_hp.x; head_pitch_v = s_hp.y;
    let s_hr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.6, 0.46, step_dt);
    head_roll = s_hr.x; head_roll_v = s_hr.y;

    let jaw_tgt = 0.005 * w_run + 0.025 * lookup_ant - 0.015 * roar_dip + (0.235 + 0.022 * roar_vib) * roar_hold + 0.035 * chest_win + (0.02 + 0.01 * breath) * chall_on;
    let imp_j = select(0.0, {{IMPACT_IMP}}(t, 3.98, step_dt, 2.6), step_dt > 0.0);
    let s_jaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, step_dt);
    jaw = s_jaw.x; jaw_v = s_jaw.y;

    let bf_tgt = 0.20 * w_run + 0.78 * sm5(2.45, 3.10, t) + 0.25 * roar_hold - 0.25 * chall_on;
    let ba_tgt = 0.58 * chall_on - 0.18 * roar_hold;
    let s_bf = {{SPRING_F}}(brow_f, brow_fv, bf_tgt, 4.5, 0.55, step_dt);
    brow_f = s_bf.x; brow_fv = s_bf.y;
    let s_ba = {{SPRING_F}}(brow_a, brow_av, ba_tgt, 3.8, 0.50, step_dt);
    brow_a = s_ba.x; brow_av = s_ba.y;

    // 5. Pelvis & Torso FK
    let yaw_q = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
    let pelvis_pos = vec3f(com.x, bob_y, com.y) + {{Q_ROT}}(yaw_q, BIND_PELVIS);
    let pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.45);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.55));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let protract_l = (0.22 * hl_sw - 0.10 * (vault_h / 0.26)) * w_run;
    let protract_r = (0.22 * hr_sw - 0.10 * (vault_h / 0.26)) * w_run;
    let flare_x = 0.14 * roar_hold + 0.14 * chall_on - 0.08 * roar_dip;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, protract_l));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, protract_r));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // 6. Wrist trajectories across all 5 beats
    var wr_l_raw = vec3f(hl_st.pos.x, WRIST_Y_PLANT + hl_st.pos.y, hl_st.pos.z);
    var wr_r_raw = vec3f(hr_st.pos.x, WRIST_Y_PLANT + hr_st.pos.y, hr_st.pos.z);

    let r_guard  = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.56, 1.02 - BIND_SPINE.y, 0.64 - BIND_SPINE.z));
    let l_guard  = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.56, 1.02 - BIND_SPINE.y, 0.64 - BIND_SPINE.z));
    let l_inhale = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.14, 1.00 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
    let r_inhale = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.14, 1.00 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
    let l_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.86, 1.48 + 0.04 * roar_vib - BIND_SPINE.y, 0.56 - BIND_SPINE.z));
    let r_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.86, 1.48 - 0.04 * roar_vib - BIND_SPINE.y, 0.56 - BIND_SPINE.z));
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.14, 2.02 - BIND_SPINE.y, 0.36 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.34, 1.42 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
    let l_recoil = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.62, 1.38 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.14, 2.02 - BIND_SPINE.y, 0.36 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.34, 1.42 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
    let r_recoil = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.62, 1.38 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let l_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.28, 0.96 - BIND_SPINE.y, 0.70 - BIND_SPINE.z));
    let r_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.28, 0.96 - BIND_SPINE.y, 0.70 - BIND_SPINE.z));
    let l_chall  = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.30, 2.12 + 0.05 * breath - BIND_SPINE.y, 0.62 - BIND_SPINE.z));
    let r_chall  = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.30, 2.12 + 0.05 * breath - BIND_SPINE.y, 0.62 - BIND_SPINE.z));

    if t >= 2.55 && t < 3.60 {
      let u = sm5(2.55, 3.30, t);
      let p0 = vec3f(hr_p3.x, WRIST_Y_PLANT, hr_p3.y);
      wr_r_raw = {{BEZIER3}}(p0, p0 + vec3f(0.32, 0.42, 0.14), r_guard + vec3f(0.22, -0.08, 0.12), r_guard, u);
    } else if t >= 3.60 && t < 5.30 {
      if t < 3.98 {
        wr_r_raw = mix(r_guard, r_inhale, sm5(3.60, 3.98, t));
      } else if t < 4.32 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.52, 1.46 - BIND_SPINE.y, 0.82 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.94, 1.38 - BIND_SPINE.y, 0.62 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_inhale, c1, c2, r_roar, sm5(3.98, 4.32, t));
      } else {
        wr_r_raw = r_roar;
      }
    } else if t >= 5.30 && t < 6.56 {
      if t < 5.68 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.00, 1.52 - BIND_SPINE.y, 0.50 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.12, 1.74 - BIND_SPINE.y, 0.44 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_roar, c1, c2, r_wind, sm5(5.30, 5.68, t));
      } else if t < 6.02 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.08, 1.88 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.15, 1.56 - BIND_SPINE.y, 1.02 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(5.68, 6.02, t));
      } else if t < 6.34 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(0.95, 1.42 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.46, 1.34 - BIND_SPINE.y, 0.84 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_strike, c1, c2, r_recoil, sm5(6.02, 6.34, t));
      } else {
        wr_r_raw = mix(r_recoil, r_dip, sm5(6.34, 6.56, t));
      }
    } else if t >= 6.56 {
      if t < 6.76 {
        wr_r_raw = r_dip;
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.88, 1.10 - BIND_SPINE.y, 0.86 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.44, 1.82 - BIND_SPINE.y, 0.74 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_dip, c1, c2, r_chall, sm5(6.76, 7.26, t));
      }
    }

    if t >= 2.40 && t < 2.88 {
      wr_l_raw = vec3f(hl_p3.x, WRIST_Y_PLANT, hl_p3.y);
    } else if t >= 2.88 && t < 3.60 {
      let u = sm5(2.88, 3.55, t);
      let p0 = vec3f(hl_p3.x, WRIST_Y_PLANT, hl_p3.y);
      wr_l_raw = {{BEZIER3}}(p0, p0 + vec3f(-0.26, 0.42, 0.14), l_guard + vec3f(-0.22, -0.08, 0.12), l_guard, u);
    } else if t >= 3.60 && t < 5.20 {
      if t < 3.98 {
        wr_l_raw = mix(l_guard, l_inhale, sm5(3.60, 3.98, t));
      } else if t < 4.32 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.52, 1.46 - BIND_SPINE.y, 0.82 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.94, 1.38 - BIND_SPINE.y, 0.62 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_inhale, c1, c2, l_roar, sm5(3.98, 4.32, t));
      } else {
        wr_l_raw = l_roar;
      }
    } else if t >= 5.20 && t < 6.58 {
      if t < 5.42 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.98, 1.56 - BIND_SPINE.y, 0.50 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.08, 1.74 - BIND_SPINE.y, 0.44 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_roar, c1, c2, l_wind, sm5(5.20, 5.42, t));
      } else if t < 5.66 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.08, 1.88 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.15, 1.56 - BIND_SPINE.y, 1.02 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.42, 5.66, t));
      } else if t < 6.06 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.22, 1.44 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.10, 1.72 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_wind, sm5(5.66, 6.06, t));
      } else if t < 6.38 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.10, 1.90 - BIND_SPINE.y, 0.74 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.12, 1.54 - BIND_SPINE.y, 1.04 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(6.06, 6.38, t));
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.88, 1.30 - BIND_SPINE.y, 0.90 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.24, 1.10 - BIND_SPINE.y, 0.80 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_dip, sm5(6.38, 6.58, t));
      }
    } else if t >= 6.58 {
      if t < 6.76 {
        wr_l_raw = l_dip;
      } else {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.88, 1.10 - BIND_SPINE.y, 0.86 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.44, 1.82 - BIND_SPINE.y, 0.74 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_dip, c1, c2, l_chall, sm5(6.76, 7.26, t));
      }
    }

    let air_l = smstep(2.88, 3.08, t);
    let air_r = smstep(2.55, 2.75, t);
    let hz_w = select(3.2, 5.0, t < 6.65);
    let zeta_w = select(0.44, 0.65, t < 6.65);
    let lx = {{SPRING_F}}(wr_l_s.x, wr_l_sv.x, wr_l_raw.x, hz_w, zeta_w, step_dt);
    let ly = {{SPRING_F}}(wr_l_s.y, wr_l_sv.y, wr_l_raw.y, hz_w, zeta_w, step_dt);
    let lz = {{SPRING_F}}(wr_l_s.z, wr_l_sv.z, wr_l_raw.z, hz_w, zeta_w, step_dt);
    let rx = {{SPRING_F}}(wr_r_s.x, wr_r_sv.x, wr_r_raw.x, hz_w, zeta_w, step_dt);
    let ry = {{SPRING_F}}(wr_r_s.y, wr_r_sv.y, wr_r_raw.y, hz_w, zeta_w, step_dt);
    let rz = {{SPRING_F}}(wr_r_s.z, wr_r_sv.z, wr_r_raw.z, hz_w, zeta_w, step_dt);
    wr_l_s = mix(wr_l_raw, vec3f(lx.x, ly.x, lz.x), air_l);
    wr_l_sv = vec3f(lx.y, ly.y, lz.y) * air_l;
    wr_r_s = mix(wr_r_raw, vec3f(rx.x, ry.x, rz.x), air_r);
    wr_r_sv = vec3f(rx.y, ry.y, rz.y) * air_r;

    if tick == total_ticks {
      let ank_l_tgt = vec3f(fl_st.pos.x, ANKLE_Y_PLANT + fl_st.pos.y, fl_st.pos.z);
      let ank_r_tgt = vec3f(fr_st.pos.x, ANKLE_Y_PLANT + fr_st.pos.y, fr_st.pos.z);

      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.22, -0.82, 0.52)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.45, -0.10, -0.88)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.22, -0.82, 0.52)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.45, -0.10, -0.88)));
      let leg_rest_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.18, -0.96, -0.18)));
      let leg_pole_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.35,  0.25,  0.90)));
      let leg_rest_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.18, -0.96, -0.18)));
      let leg_pole_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.35,  0.25,  0.90)));

      out_wr_l = {{SOFT_END}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, 0.08);
      out_el_l = {{SOFT_IK}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, arm_rest_l, 0.08);
      out_wr_r = {{SOFT_END}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, 0.08);
      out_el_r = {{SOFT_IK}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, arm_rest_r, 0.08);

      out_ank_l = {{SOFT_END}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, 0.07);
      out_kn_l  = {{SOFT_IK}}(hip_l, ank_l_tgt, L1_LEG, L2_LEG, leg_pole_l, leg_rest_l, 0.07);
      out_ank_r = {{SOFT_END}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, 0.07);
      out_kn_r  = {{SOFT_IK}}(hip_r, ank_r_tgt, L1_LEG, L2_LEG, leg_pole_r, leg_rest_r, 0.07);

      out_pelvis_pos = pelvis_pos;
      out_pelvis_q = pelvis_q;
      out_chest_pos = chest_pos;
      out_spine_q = spine_q;
      out_sh_l = sh_l;
      out_sh_r = sh_r;
      out_hip_l = hip_l;
      out_hip_r = hip_r;
      out_hand_open = sm5(6.74, 7.22, t);
      out_hl_sw = hl_sw;
      out_hr_sw = hr_sw;
      out_fl_sw = fl_sw;
      out_fr_sw = fr_sw;
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = clamp(chest_flash, 0.0, 1.0);
    }
  }

  // 7. Build exact rigid bone frames for all 65 Basalt slabs + Head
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

  let act_l = sm5(2.88, 3.35, target_t);
  let act_r = sm5(2.55, 3.05, target_t);
  let roar_phase  = sm5(3.92, 4.24, target_t) * (1.0 - sm5(5.12, 5.40, target_t));
  let chest_phase = sm5(5.25, 5.48, target_t) * (1.0 - sm5(6.48, 6.68, target_t));

  let hand_yaw_l   = mix(WALK_YAW, yaw + 0.42 * roar_phase + 0.85 * chest_phase - 0.32 * out_hand_open, act_l);
  let hand_pitch_l = -0.22 * out_hl_sw * (1.0 - act_l) + (-0.32 - 0.48 * roar_phase + 0.18 * chest_phase - 0.55 * out_hand_open) * act_l;
  let hand_roll_l  = (0.65 * roar_phase + 0.72 * chest_phase + 2.35 * out_hand_open) * act_l;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = mix(WALK_YAW, yaw - 0.42 * roar_phase - 0.85 * chest_phase + 0.32 * out_hand_open, act_r);
  let hand_pitch_r = -0.22 * out_hr_sw * (1.0 - act_r) + (-0.32 - 0.48 * roar_phase + 0.18 * chest_phase - 0.55 * out_hand_open) * act_r;
  let hand_roll_r  = (-0.65 * roar_phase - 0.72 * chest_phase - 2.35 * out_hand_open) * act_r;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let foot_yaw_l = mix(WALK_YAW, 0.0, sm5(3.00, 3.44, target_t));
  let foot_yaw_r = mix(WALK_YAW, 0.0, sm5(2.64, 3.08, target_t));
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(foot_yaw_l, -0.22 * out_fl_sw, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(foot_yaw_r, -0.22 * out_fr_sw, 0.0));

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
      let q_uncurl = rot_yxz(spread_x * 0.22 * out_hand_open, -0.58 * out_hand_open, 0.0);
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
  let ember_mag = 1.0 + 1.2 * out_rumble + 2.8 * out_roar_pk + 0.65 * out_flash;
  GolemMeta[0] = PosedMeta(
    vec4f(head_w, jaw),
    head_q_inv,
    vec4f(brow_proj, brow_f, brow_a, ember_mag),
    vec4f(eye_l_w, 0.14),
    vec4f(eye_r_w, 0.14),
    vec4f(com.x, bob_y, com.y, yaw),
    groups_out,
    vec4f(el_l_deg, el_r_deg, kn_l_deg, kn_r_deg),
    vec4f(out_rumble, out_roar_pk, out_flash, target_t)
  );
}
