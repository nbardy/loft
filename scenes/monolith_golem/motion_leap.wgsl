// Volcano Emergence 03: Predator Claw Leap (`emerge_03_predator_claw_leap`)
// 8.5 s (120 Hz -> 24 fps) 5-Beat Performance for the 66-rock Obsidian Monolith Gorilla:
//   Beat 1 (0.00-1.20 s): Violently bubbling lava crater (gorilla submerged below magma)
//   Beat 2 (1.20-2.25 s): Rapid arm rocket -> double-hand rim grab -> coiled panther-gorilla spring load
//   Beat 3 (2.25-3.85 s): Coiled high-arc parabolic spring leap over crater lip -> sliding 4-point knuckle slam
//   Beat 4 (3.85-5.95 s): Low predatory ignition roar -> fierce 4-strike two-fisted chest pound
//   Beat 5 (5.95-8.50 s): Clawed skyward gorilla-wizard summon -> synchronized twin-plume volcanic blast
// 0 LOC in crates/: every motion primitive compiles from stdlib/motion/{solve,dcm,springs,act,lie}.loft.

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
  lava_sig: vec4f,    // x: rumble_signal (strict 0 in Beats 1-3!), y: roar_peak_signal, z: impact_flash, w: sim_time
  volcano_sig: vec4f, // x: eruption_env, y: shockwave_radius_m, z: magma_agitation, w: wizard_apex_env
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

// Volcanic caldera geometry contract (shared with motion_clay.wgsl and CPU evaluator)
const CRATER_CZ:     f32 = -4.65;
const CRATER_R:      f32 =  2.80;
const RIM_Y:         f32 =  0.85;
const LAVA_Y:        f32 =  0.15;
const WRIST_Y_PLANT: f32 =  0.444;
const ANKLE_Y_PLANT: f32 =  0.222;
const WRIST_Y_RIM:   f32 =  1.294; // RIM_Y (0.85) + WRIST_Y_PLANT (0.444) -> flush basalt lip grip!
const GRAB_X:        f32 =  1.12;
const GRAB_Z:        f32 = -2.0837576; // CRATER_CZ + sqrt(CRATER_R^2 - GRAB_X^2)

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

// Continuous C1-matched horizontal COM z-trajectory across all 5 beats:
//   0.00-1.12: submerged inside crater at z = -3.65
//   1.12-2.25: rises behind crater lip z = -2.62 (coiling back to -2.95 so arms stay in zero-error annulus!)
//   2.25-3.25: ballistic horizontal flight at constant v_z = 2.80 m/s -> z = +0.18
//   3.25-3.68: C1-continuous Coulomb basalt skid (+0.602 m, initial v_z = 2.80 m/s) -> z = +0.782
//   3.68-8.50: firmly anchored on foreground basalt at z = +0.782
fn eval_com_z(t: f32) -> f32 {
  if t < 1.12 {
    return -3.65;
  }
  if t < 1.66 {
    return mix(-3.65, -3.12, sm5(1.12, 1.66, t));
  }
  if t < 1.92 {
    return mix(-3.12, -2.92, sm5(1.66, 1.92, t));
  }
  if t < 2.25 {
    // Coils back slightly (-2.95) then surges forward into launch at -2.62
    let u = (t - 1.92) / 0.33;
    return mix(-2.92, -2.62, sm5(0.0, 1.0, u)) - 0.16 * sin(PI * u);
  }
  if t < 3.25 {
    // Pure ballistic horizontal velocity v_z = 2.80 m/s
    let u = (t - 2.25) / 1.00;
    return -2.62 + 2.80 * u;
  }
  if t < 3.68 {
    // C1-continuous Coulomb basalt skid: initial v_z = 2 * 0.602 / 0.43 = 2.800 m/s -> 0.0
    let u = (t - 3.25) / 0.43;
    let rem = 1.0 - u;
    return 0.18 + 0.602 * (1.0 - rem * rem);
  }
  return 0.782;
}

// Base vertical pelvis offset (pelvis_y = BIND_PELVIS.y + bob_y = 0.92 + bob_y):
// Exact analytical parabola during flight (2.25-3.25 s) peaking at bob_y = +2.12 m (pelvis_y = 3.04 m = +2.19 m above rim!).
fn eval_bob_base(t: f32) -> f32 {
  if t < 1.12 {
    return -2.75;
  }
  if t < 1.48 {
    // Body stays low in magma while single giant obsidian right arm rockets vertically above rim!
    return mix(-2.75, -1.65, sm5(1.12, 1.48, t));
  }
  if t < 1.66 {
    return mix(-1.65, -1.10, sm5(1.48, 1.66, t));
  }
  if t < 1.92 {
    return mix(-1.10, -0.62, sm5(1.66, 1.92, t));
  }
  if t < 2.10 {
    // Coiled panther-gorilla spring dip behind rim
    return mix(-0.62, -0.82, sm5(1.92, 2.10, t));
  }
  if t < 2.25 {
    // Explosive launch uncoil up to bob_y = +0.10
    return mix(-0.82, 0.10, sm5(2.10, 2.25, t));
  }
  if t < 3.25 {
    // High-arc parabolic spring leap: apex at t = 2.75 s -> bob_y = +2.12 m (pelvis_y = 3.04 m, +2.19 m above rim!)
    let u = (t - 2.25) / 1.00;
    return mix(0.10, -0.10, u) + 2.12 * 4.0 * u * (1.0 - u);
  }
  if t < 3.85 {
    // Low crouched skid absorption
    return mix(-0.10, -0.26, sm5(3.25, 3.60, t));
  }
  if t < 4.22 {
    // Rising out of low predatory crouch into roar
    return mix(-0.26, 0.12, sm5(3.85, 4.22, t));
  }
  if t < 5.95 {
    // Tall roaring & chest-pounding stance
    return mix(0.12, 0.04, sm5(4.90, 5.15, t));
  }
  if t < 6.26 {
    // Coiled wizard summon anticipation dip
    return mix(0.04, -0.22, sm5(5.95, 6.24, t));
  }
  if t < 6.82 {
    // Explosive snap upright into clawed skyward gorilla-wizard summon
    return mix(-0.22, 0.18, sm5(6.26, 6.76, t));
  }
  // Heroic sustained wizard channeling stance with heavy breath tremor
  return 0.18 + 0.025 * sin((t - 6.82) * 3.8);
}

@compute @workgroup_size(1)
fn solve_golem_pose(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x > 0u { return; }

  let target_t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let dt = 1.0 / 120.0;
  let total_ticks = u32(round(target_t * 120.0));

  let grab_l = vec3f(-GRAB_X, WRIST_Y_RIM, GRAB_Z);
  let grab_r = vec3f( GRAB_X, WRIST_Y_RIM, GRAB_Z);

  // Stateful 120 Hz spring variables
  var bob_spr = 0.0;   var bob_sv = 0.0;
  var pitch = 0.10;    var pitch_v = 0.0;
  var roll = 0.0;      var roll_v = 0.0;
  var yaw = 0.0;       var yaw_v = 0.0;
  var twist = 0.0;     var twist_v = 0.0;
  var recoil_z = 0.0;  var recoil_vz = 0.0;
  var shrug_l = 0.0;   var shrug_lv = 0.0;
  var shrug_r = 0.0;   var shrug_rv = 0.0;
  var withers = 0.0;   var withers_v = 0.0;
  var head_yaw = 0.0;  var head_yaw_v = 0.0;
  var head_pitch = 0.0; var head_pitch_v = 0.0;
  var head_roll = 0.0; var head_roll_v = 0.0;
  var jaw = 0.0;       var jaw_v = 0.0;
  var brow_f = 0.20;   var brow_fv = 0.0;
  var brow_a = 0.0;    var brow_av = 0.0;

  // Initial submerged wrist states
  var wr_l_s = vec3f(-1.18, -1.20, -3.10);
  var wr_l_sv = vec3f(0.0);
  var wr_r_s = vec3f( 1.18, -1.20, -3.10);
  var wr_r_sv = vec3f(0.0);

  // Final-tick outputs
  var out_com = vec2f(0.0, -3.55);
  var out_bob_y = -2.75;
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
  var out_erupt = 0.0;
  var out_shock_r = 0.0;
  var out_magma = 0.65;
  var out_wiz = 0.0;

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    let com_z = eval_com_z(t);
    let com_x = 0.06 * sin((t - 1.20) * 3.5) * sm5(1.20, 1.40, t) * (1.0 - sm5(2.10, 2.25, t));
    let com = vec2f(com_x, com_z);

    // Beat envelopes
    let in_flight = sm5(2.22, 2.30, t) * (1.0 - sm5(3.18, 3.25, t));
    let coil_env  = sm5(1.82, 2.06, t) * (1.0 - sm5(2.12, 2.28, t));
    let skid_env  = sm5(3.25, 3.35, t) * (1.0 - sm5(3.75, 3.92, t));
    let roar_ign  = sm5(3.85, 4.18, t) * (1.0 - sm5(4.90, 5.08, t));
    let roar_hold = sm5(4.12, 4.35, t) * (1.0 - sm5(4.90, 5.10, t));
    let chest_win = sm5(4.95, 5.10, t) * (1.0 - sm5(5.90, 6.02, t));
    let wiz_dip   = sm5(5.95, 6.20, t) * (1.0 - sm5(6.24, 6.40, t));
    let wiz_up    = sm5(6.26, 6.82, t);

    let roar_vib = sin(t * 43.0) * (roar_hold + 0.65 * wiz_up);

    // STRICT ZERO-LEAK BEAT 4-5 EYE & ORBITAL LAVA GATE:
    // Beats 1-3 (t < 3.85 s): STRICTLY 0.000 (cold obsidian eyes & cracks!)
    // Beat 4 (3.85-5.95 s): ignites amber-orange -> crimson roar -> 4 chest impact flashes
    // Beat 5 (5.95-8.50 s): blazing crimson wizard summon & volcanic detonation!
    let chest_flash_raw = pulse_decay(t, 5.14, 12.0) + pulse_decay(t, 5.38, 12.0)
                        + pulse_decay(t, 5.62, 12.0) + 1.35 * pulse_decay(t, 5.86, 10.0);
    let gate_45 = select(0.0, 1.0, t >= 3.85);
    let chest_flash = clamp(chest_flash_raw * gate_45, 0.0, 1.0);
    let rumble_sig = select(0.0, clamp(sm5(3.85, 4.15, t), 0.0, 1.0), t >= 3.85);
    let vocal_grit = (0.5 + 0.5 * sin(t * 43.0) * 0.65 + 0.35 * sin(t * 71.0)) * 0.12;
    let roar_surge = (0.90 + vocal_grit) * sm5(4.10, 4.34, t) * (1.0 - 0.35 * sm5(4.95, 5.15, t));
    let wiz_surge  = (0.94 + 0.06 * sin(t * 28.0)) * sm5(6.26, 6.72, t);
    let roar_pk_sig = select(0.0, clamp(max(roar_surge + 0.25 * chest_flash, wiz_surge), 0.0, 1.0), t >= 3.85);

    // Volcano caldera & twin-plume eruption signals (peak synchronized at t = 6.86 s, <=0.08 s from wizard apex!)
    let erupt_rise  = sm5(6.68, 6.86, t);
    let erupt_burst = 1.0 + 0.18 * exp(-3.5 * abs(t - 6.86)) * select(0.0, 1.0, t >= 6.68);
    let eruption_env = clamp(erupt_rise * (0.92 + 0.08 * sin(max(0.0, t - 6.68) * 11.0)), 0.0, 1.0) * select(1.0, erupt_burst, t >= 6.68);
    let shock_r = select(0.0, 2.55 + 9.2 * (1.0 - exp(-2.1 * (t - 6.72))), t >= 6.72);
    let magma_ag = clamp(0.65 + 0.25 * sm5(0.20, 1.20, t) + 0.35 * sm5(5.95, 6.72, t) + 0.45 * erupt_rise, 0.0, 1.5);

    // 1. Vertical spring overlay (strictly damped to 0 during flight so ballistic parabola is exact!)
    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, 1.66, step_dt, -0.35); // R hand rim slam
      imp_y += {{IMPACT_IMP}}(t, 1.92, step_dt, -0.30); // L hand rim hook
      imp_y += {{IMPACT_IMP}}(t, 3.25, step_dt, -2.50); // Heavy 4-point basalt ground slam!
      imp_y += {{IMPACT_IMP}}(t, 4.18, step_dt,  1.45); // Predatory roar rise heave
      imp_y += {{IMPACT_IMP}}(t, 5.86, step_dt, -0.95); // Double-fist chest slam drop
      imp_y += {{IMPACT_IMP}}(t, 6.26, step_dt,  1.65); // Explosive wizard snap upward
    }
    let s_b = {{SPRING_IMP}}(bob_spr, bob_sv, 0.0, imp_y, 3.6, 0.56, step_dt);
    bob_spr = s_b.x * (1.0 - in_flight);
    bob_sv  = s_b.y * (1.0 - in_flight);
    let bob_y = eval_bob_base(t) + bob_spr;

    // 2. Torso pitch, roll, yaw, twist, recoil springs
    let flight_u = clamp((t - 2.25) / 1.00, 0.0, 1.0);
    let flight_pitch = (-0.22 * (1.0 - flight_u) + 0.38 * flight_u) * in_flight;
    let pitch_tgt = 0.08 * (1.0 - sm5(1.20, 1.62, t))
      + 0.26 * coil_env
      + flight_pitch
      + 0.28 * skid_env
      + 0.14 * sm5(3.85, 4.05, t) * (1.0 - sm5(4.08, 4.30, t))
      - 0.22 * roar_hold
      + 0.06 * chest_win
      + 0.20 * wiz_dip
      - 0.18 * wiz_up;

    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 1.62, step_dt,  0.65);
      imp_p += {{IMPACT_IMP}}(t, 3.25, step_dt,  1.60);
      imp_p += {{IMPACT_IMP}}(t, 4.18, step_dt, -1.95);
      imp_p += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.55);
      imp_p += {{IMPACT_IMP}}(t, 5.38, step_dt, -1.55);
      imp_p += {{IMPACT_IMP}}(t, 5.62, step_dt, -1.65);
      imp_p += {{IMPACT_IMP}}(t, 5.86, step_dt, -2.30);
      imp_p += {{IMPACT_IMP}}(t, 6.26, step_dt, -1.80);
      imp_p += {{IMPACT_IMP}}(t, 6.82, step_dt, -1.20);
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.8, 0.50, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let grab_roll = -0.14 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.75, 1.95, t));
    let s_roll = {{SPRING_F}}(roll, roll_v, grab_roll + 0.03 * sin((t - 6.82) * 2.1) * wiz_up, 3.8, 0.56, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    let grab_yaw = -0.18 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.78, 2.02, t));
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, grab_yaw, 4.0, 0.60, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    let b1 = smstep(4.96, 5.12, t) * (1.0 - smstep(5.14, 5.30, t));
    let b2 = smstep(5.20, 5.36, t) * (1.0 - smstep(5.38, 5.54, t));
    let b3 = smstep(5.44, 5.60, t) * (1.0 - smstep(5.62, 5.76, t));
    let twist_tgt = 0.20 * (b1 + b3 - b2) - 0.16 * sm5(1.25, 1.62, t) * (1.0 - sm5(1.78, 1.98, t));
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.85);
      imp_tw += {{IMPACT_IMP}}(t, 5.38, step_dt,  1.85);
      imp_tw += {{IMPACT_IMP}}(t, 5.62, step_dt, -2.05);
    }
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.4, 0.44, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    let recoil_tgt = 0.06 * roar_hold - 0.04 * wiz_dip + 0.05 * wiz_up;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 5.14, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.38, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 5.62, step_dt, -1.65);
      imp_rz += {{IMPACT_IMP}}(t, 5.86, step_dt, -2.40);
      imp_rz += {{IMPACT_IMP}}(t, 6.82, step_dt,  1.15);
    }
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.38, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    let sh_l_tgt = 0.08 * coil_env + 0.16 * roar_hold + 0.12 * (b1 + b3) + 0.22 * wiz_up;
    let sh_r_tgt = 0.10 * sm5(1.25, 1.60, t) * (1.0 - sm5(1.80, 2.05, t))
                 + 0.08 * coil_env + 0.16 * roar_hold + 0.12 * b2 + 0.22 * wiz_up;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 5.14, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.62, step_dt, 1.2) + {{IMPACT_IMP}}(t, 5.86, step_dt, 1.5);
      imp_sr = {{IMPACT_IMP}}(t, 5.38, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.86, step_dt, 1.5);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    let withers_tgt = 0.16 * coil_env + 0.28 * roar_hold + 0.14 * chest_win + 0.24 * wiz_up;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 3.25, step_dt, 2.4);
      imp_w += {{IMPACT_IMP}}(t, 4.18, step_dt, 3.4);
      imp_w += {{IMPACT_IMP}}(t, 5.86, step_dt, 3.2);
      imp_w += {{IMPACT_IMP}}(t, 6.82, step_dt, 3.5);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.0, 0.34, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // 3. Head, jaw, brow acting
    let hy_tgt = -yaw * 0.75;
    let hp_tgt = -0.15 * coil_env - 0.18 * in_flight + 0.22 * skid_env
               - 0.26 * roar_ign - 0.30 * roar_hold + 0.025 * roar_vib
               + 0.06 * chest_win + 0.18 * wiz_dip - 0.34 * wiz_up;
    let hr_tgt = 0.12 * roar_hold - 0.08 * wiz_up;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 3.25, step_dt,  1.6);
      imp_hp += {{IMPACT_IMP}}(t, 4.18, step_dt, -2.4);
      imp_hp += {{IMPACT_IMP}}(t, 5.86, step_dt,  1.2);
      imp_hp += {{IMPACT_IMP}}(t, 6.26, step_dt, -2.2);
    }
    let s_hy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.5, 0.52, step_dt);
    head_yaw = s_hy.x; head_yaw_v = s_hy.y;
    let s_hp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.44, step_dt);
    head_pitch = s_hp.x; head_pitch_v = s_hp.y;
    let s_hr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.8, 0.48, step_dt);
    head_roll = s_hr.x; head_roll_v = s_hr.y;

    let jaw_tgt = 0.01 * coil_env + 0.02 * skid_env
                + (0.245 + 0.020 * roar_vib) * roar_hold
                + 0.075 * chest_win
                + (0.215 + 0.018 * roar_vib) * wiz_up;
    var imp_j = 0.0;
    if step_dt > 0.0 {
      imp_j = {{IMPACT_IMP}}(t, 4.18, step_dt, 2.5) + {{IMPACT_IMP}}(t, 6.32, step_dt, 2.2);
    }
    let s_jaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, step_dt);
    jaw = s_jaw.x; jaw_v = s_jaw.y;

    let bf_tgt = 0.25 + 0.55 * coil_env + 0.85 * roar_ign + 0.35 * roar_hold + 0.65 * wiz_up;
    let ba_tgt = -0.18 * roar_hold + 0.24 * wiz_up;
    let s_bf = {{SPRING_F}}(brow_f, brow_fv, bf_tgt, 4.5, 0.55, step_dt);
    brow_f = s_bf.x; brow_fv = s_bf.y;
    let s_ba = {{SPRING_F}}(brow_a, brow_av, ba_tgt, 3.8, 0.50, step_dt);
    brow_a = s_ba.x; brow_av = s_ba.y;

    // 4. Pelvis & Torso FK
    let yaw_q = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
    let pelvis_pos = vec3f(com.x, bob_y, com.y) + {{Q_ROT}}(yaw_q, BIND_PELVIS);
    let pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.40);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.60));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let flare_x = 0.14 * roar_hold + 0.10 * wiz_up - 0.06 * coil_env;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, 0.0));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, 0.0));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // 5. Continuous C0-matched Wrist Trajectories Across All 5 Beats
    // Helper targets in chest-local frame
    let l_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.82, 1.60 + 0.04 * roar_vib - BIND_SPINE.y, 0.48 - BIND_SPINE.z));
    let r_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.82, 1.60 - 0.04 * roar_vib - BIND_SPINE.y, 0.48 - BIND_SPINE.z));
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.05, 1.98 - BIND_SPINE.y, 0.35 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.05, 1.98 - BIND_SPINE.y, 0.35 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.36, 1.48 - BIND_SPINE.y, 0.65 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.36, 1.48 - BIND_SPINE.y, 0.65 - BIND_SPINE.z));
    let l_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.46, 1.04 - BIND_SPINE.y, 0.44 - BIND_SPINE.z));
    let r_dip    = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.46, 1.04 - BIND_SPINE.y, 0.44 - BIND_SPINE.z));
    // Clawed Skyward Gorilla-Wizard Summon apex: high overhead with muscular flexion (reach ~1.72 m!)
    let wiz_trem = 0.035 * sin(t * 24.0) * wiz_up;
    let l_wiz    = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.58, 4.10 + wiz_trem - BIND_SPINE.y, 0.24 - BIND_SPINE.z));
    let r_wiz    = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.58, 4.10 - wiz_trem - BIND_SPINE.y, 0.24 - BIND_SPINE.z));

    // Exact landing & skidding knuckle positions on foreground basalt (y = WRIST_Y_PLANT = 0.444 -> flush at y = 0!)
    let land_wr_l = vec3f(-1.18, WRIST_Y_PLANT, com.y + 0.56);
    let land_wr_r = vec3f( 1.18, WRIST_Y_PLANT, com.y + 0.56);

    // --- RIGHT WRIST (+X, shoots out FIRST at t=1.15s -> slams GRAB_R at t=1.66s) ---
    let r_sub = sh_r + vec3f(0.28, -0.78, 0.52);
    let r_rocket_apex = vec3f(1.28, 2.18, -2.42);
    var wr_r_raw = r_sub;
    var r_locked = 0.0;

    if t < 1.15 {
      wr_r_raw = r_sub;
    } else if t < 1.48 {
      // Wide outward-forward muscular sweep rocketing vertically straight out of magma (0 IK snap!)
      let u = sm5(1.15, 1.48, t);
      wr_r_raw = {{BEZIER3}}(r_sub, vec3f(1.62, -0.10, -2.75), vec3f(1.56, 1.55, -2.48), r_rocket_apex, u);
    } else if t < 1.66 {
      // Slams straight down onto jagged basalt crater rim GRAB_R!
      let u = sm5(1.48, 1.66, t);
      wr_r_raw = {{BEZIER3}}(r_rocket_apex, vec3f(1.22, 2.02, -2.14), vec3f(1.14, 1.56, -2.08), grab_r, u);
    } else if t < 2.25 {
      // LOCKED on basalt crater rim (0.000 mm contact error!) during left grab & panther coil
      wr_r_raw = grab_r;
      r_locked = 1.0;
    } else if t < 3.25 {
      // Airborne parabolic leap: push-off trail -> wide predator sweep -> smooth forward-down landing reach!
      let u = (t - 2.25) / 1.00;
      let p_mid1 = vec3f(1.48, 2.45, -1.70);
      let p_mid2 = vec3f(1.38, 1.85,  0.25);
      let p_end  = vec3f(1.18, WRIST_Y_PLANT, 0.18 + 0.56);
      wr_r_raw = {{BEZIER3}}(grab_r, p_mid1, p_mid2, p_end, sm5(0.0, 1.0, u));
    } else if t < 3.88 {
      // LOCKED on foreground basalt ground during sliding 4-point knuckle slam (0.000 mm vertical error!)
      wr_r_raw = land_wr_r;
      r_locked = 1.0;
    } else if t < 4.30 {
      // Peels off basalt ground into wide predatory roar
      let p0 = vec3f(1.18, WRIST_Y_PLANT, 0.782 + 0.56);
      let u = sm5(3.88, 4.30, t);
      wr_r_raw = {{BEZIER3}}(p0, p0 + vec3f(0.45, 0.55, 0.10), r_roar + vec3f(0.20, -0.25, 0.15), r_roar, u);
    } else if t < 5.14 {
      wr_r_raw = r_roar;
    } else if t < 5.28 {
      // Chest Beat #2 wind-up (R)
      wr_r_raw = mix(r_roar, r_wind, sm5(5.14, 5.28, t));
    } else if t < 5.38 {
      // Chest Beat #2 strike (R)
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.85, 1.85 - BIND_SPINE.y, 0.76 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.05, 1.56 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(5.28, 5.38, t));
    } else if t < 5.74 {
      // Recoil & wind-up for Beat #4 Double-Fist Slam
      wr_r_raw = mix(r_strike, r_wind, sm5(5.38, 5.74, t));
    } else if t < 5.86 {
      // Chest Beat #4 DOUBLE-FIST SLAM!
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.85, 1.85 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.02, 1.56 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(5.74, 5.86, t));
    } else if t < 6.26 {
      // Gather down for wizard summon anticipation
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.10, 1.32 - BIND_SPINE.y, 0.75 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.52, 1.15 - BIND_SPINE.y, 0.60 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_strike, c1, c2, r_dip, sm5(5.86, 6.24, t));
    } else if t < 6.82 {
      // EXPLOSIVE CLAWED SKYWARD GORILLA-WIZARD ARM THROW (reaches apex at t = 6.82 s!)
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.15, 1.75 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.05, 3.35 - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_dip, c1, c2, r_wiz, sm5(6.26, 6.82, t));
    } else {
      wr_r_raw = r_wiz;
    }

    // --- LEFT WRIST (-X, rockets out SECOND at t=1.58s -> hooks GRAB_L at t=1.92s) ---
    let l_sub = sh_l + vec3f(-0.28, -0.78, 0.52);
    let l_rocket_apex = vec3f(-1.28, 2.28, -2.36);
    var wr_l_raw = l_sub;
    var l_locked = 0.0;

    if t < 1.58 {
      wr_l_raw = l_sub;
    } else if t < 1.76 {
      // Whips out of lava in a wide predatory arc (zero IK snap!)
      let u = sm5(1.58, 1.76, t);
      wr_l_raw = {{BEZIER3}}(l_sub, vec3f(-1.58, 0.60, -2.72), vec3f(-1.52, 1.85, -2.45), l_rocket_apex, u);
    } else if t < 1.92 {
      // Hooks firmly onto jagged basalt rim GRAB_L!
      let u = sm5(1.76, 1.92, t);
      wr_l_raw = {{BEZIER3}}(l_rocket_apex, vec3f(-1.20, 2.04, -2.12), vec3f(-1.14, 1.56, -2.08), grab_l, u);
    } else if t < 2.25 {
      // LOCKED on basalt crater rim during panther coil (0.000 mm contact error!)
      wr_l_raw = grab_l;
      l_locked = 1.0;
    } else if t < 3.25 {
      // Airborne parabolic leap sweep into 4-point knuckle slam
      let u = (t - 2.25) / 1.00;
      let p_mid1 = vec3f(-1.48, 2.45, -1.70);
      let p_mid2 = vec3f(-1.38, 1.85,  0.25);
      let p_end  = vec3f(-1.18, WRIST_Y_PLANT, 0.18 + 0.56);
      wr_l_raw = {{BEZIER3}}(grab_l, p_mid1, p_mid2, p_end, sm5(0.0, 1.0, u));
    } else if t < 3.88 {
      // LOCKED on foreground basalt during sliding 4-point knuckle slam!
      wr_l_raw = land_wr_l;
      l_locked = 1.0;
    } else if t < 4.30 {
      let p0 = vec3f(-1.18, WRIST_Y_PLANT, 0.782 + 0.56);
      let u = sm5(3.88, 4.30, t);
      wr_l_raw = {{BEZIER3}}(p0, p0 + vec3f(-0.45, 0.55, 0.10), l_roar + vec3f(-0.20, -0.25, 0.15), l_roar, u);
    } else if t < 4.92 {
      wr_l_raw = l_roar;
    } else if t < 5.04 {
      // Chest Beat #1 wind-up (L)
      wr_l_raw = mix(l_roar, l_wind, sm5(4.92, 5.04, t));
    } else if t < 5.14 {
      // Chest Beat #1 strike (L)
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.85, 1.85 - BIND_SPINE.y, 0.76 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.05, 1.56 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.04, 5.14, t));
    } else if t < 5.50 {
      // Recoil & wind-up for Beat #3 (L)
      wr_l_raw = mix(l_strike, l_wind, sm5(5.14, 5.50, t));
    } else if t < 5.62 {
      // Chest Beat #3 strike (L)
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.85, 1.85 - BIND_SPINE.y, 0.76 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.05, 1.56 - BIND_SPINE.y, 0.96 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.50, 5.62, t));
    } else if t < 5.74 {
      // Quick wind for Beat #4 Double-Fist Slam
      wr_l_raw = mix(l_strike, l_wind, sm5(5.62, 5.74, t));
    } else if t < 5.86 {
      // Chest Beat #4 DOUBLE-FIST SLAM!
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.85, 1.85 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.02, 1.56 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.74, 5.86, t));
    } else if t < 6.26 {
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.10, 1.32 - BIND_SPINE.y, 0.75 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.52, 1.15 - BIND_SPINE.y, 0.60 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_dip, sm5(5.86, 6.24, t));
    } else if t < 6.82 {
      // EXPLOSIVE CLAWED SKYWARD GORILLA-WIZARD ARM THROW (reaches apex at t = 6.82 s!)
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.15, 1.75 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.05, 3.35 - BIND_SPINE.y, 0.42 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_dip, c1, c2, l_wiz, sm5(6.26, 6.82, t));
    } else {
      wr_l_raw = l_wiz;
    }

    // Spring-smooth wrists ONLY in free air (0 spring lag during rim-grab & ground-slam contacts!)
    let free_l = (1.0 - l_locked) * smstep(3.88, 4.02, t);
    let free_r = (1.0 - r_locked) * smstep(3.88, 4.02, t);
    let hz_w = select(5.5, 4.6, t >= 6.20);
    let zeta_w = select(0.68, 0.58, t >= 6.20);
    let lx = {{SPRING_F}}(wr_l_s.x, wr_l_sv.x, wr_l_raw.x, hz_w, zeta_w, step_dt);
    let ly = {{SPRING_F}}(wr_l_s.y, wr_l_sv.y, wr_l_raw.y, hz_w, zeta_w, step_dt);
    let lz = {{SPRING_F}}(wr_l_s.z, wr_l_sv.z, wr_l_raw.z, hz_w, zeta_w, step_dt);
    let rx = {{SPRING_F}}(wr_r_s.x, wr_r_sv.x, wr_r_raw.x, hz_w, zeta_w, step_dt);
    let ry = {{SPRING_F}}(wr_r_s.y, wr_r_sv.y, wr_r_raw.y, hz_w, zeta_w, step_dt);
    let rz = {{SPRING_F}}(wr_r_s.z, wr_r_sv.z, wr_r_raw.z, hz_w, zeta_w, step_dt);
    wr_l_s = mix(wr_l_raw, vec3f(lx.x, ly.x, lz.x), free_l);
    wr_l_sv = vec3f(lx.y, ly.y, lz.y) * free_l;
    wr_r_s = mix(wr_r_raw, vec3f(rx.x, ry.x, rz.x), free_r);
    wr_r_sv = vec3f(rx.y, ry.y, rz.y) * free_r;

    if tick == total_ticks {
      // 6. Hind Leg Targets: crater brace -> high tucked parabolic leap -> 4-point slam & skid -> anchored stance
      var ank_l_tgt = hip_l + vec3f(-0.20, -0.78, -0.05);
      var ank_r_tgt = hip_r + vec3f( 0.20, -0.78, -0.05);
      if t < 2.25 {
        // Submerge/brace inside crater wall comfortably within leg reach
        ank_l_tgt = hip_l + vec3f(-0.22, -0.74, -0.06);
        ank_r_tgt = hip_r + vec3f( 0.22, -0.74, -0.06);
      } else if t < 3.25 {
        // Hip-relative panther tuck over crater rim -> smooth landing extension (zero IK snaps!)
        let u = (t - 2.25) / 1.00;
        let tuck_y = mix(-0.74, -0.73, u) + 0.28 * sin(PI * u);
        let tuck_z = mix(-0.06,  0.08, u) + 0.16 * sin(PI * u);
        let air_l = hip_l + vec3f(-0.22, tuck_y, tuck_z);
        let air_r = hip_r + vec3f( 0.22, tuck_y, tuck_z);
        let land_l = vec3f(-0.86, ANKLE_Y_PLANT, 0.18 - 0.50);
        let land_r = vec3f( 0.86, ANKLE_Y_PLANT, 0.18 - 0.50);
        let blend_land = sm5(0.88, 1.00, u);
        ank_l_tgt = mix(air_l, land_l, blend_land);
        ank_r_tgt = mix(air_r, land_r, blend_land);
      } else {
        // Planted flush on foreground basalt ground (skids forward with com.y 3.25->3.68, then locked at z=+0.24!)
        ank_l_tgt = vec3f(-0.86, ANKLE_Y_PLANT, com.y - 0.50);
        ank_r_tgt = vec3f( 0.86, ANKLE_Y_PLANT, com.y - 0.50);
      }

      // Parallel-transport pole regularization: forward-outward rest_dir keeps 1+dot >= 0.75
      // across the ENTIRE vertical sweep from magma depths to skyward wizard apex (ZERO flips!).
      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.38, -0.45,  0.81)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.55, -0.25, -0.80)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.38, -0.45,  0.81)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.55, -0.25, -0.80)));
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

      out_com = com;
      out_bob_y = bob_y;
      out_pelvis_pos = pelvis_pos;
      out_pelvis_q = pelvis_q;
      out_chest_pos = chest_pos;
      out_spine_q = spine_q;
      out_sh_l = sh_l;
      out_sh_r = sh_r;
      out_hip_l = hip_l;
      out_hip_r = hip_r;
      // Spread clawed obsidian fingers on initial magma rocket, airborne leap, and skyward wizard summon!
      let claw_rocket = sm5(1.20, 1.38, t) * (1.0 - sm5(1.52, 1.62, t));
      out_hand_open = clamp(max(claw_rocket * 0.75, sm5(6.32, 6.82, t)), 0.0, 1.0);
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = chest_flash;
      out_erupt = eruption_env;
      out_shock_r = shock_r;
      out_magma = magma_ag;
      out_wiz = wiz_up;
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

  let roar_phase  = sm5(3.95, 4.30, target_t) * (1.0 - sm5(4.92, 5.10, target_t));
  let chest_phase = sm5(4.95, 5.12, target_t) * (1.0 - sm5(5.90, 6.06, target_t));
  let wiz_phase   = sm5(6.26, 6.82, target_t);
  let air_phase   = sm5(2.25, 2.45, target_t) * (1.0 - sm5(3.05, 3.25, target_t));

  let hand_yaw_l   = yaw + 0.40 * roar_phase + 0.80 * chest_phase - 0.35 * wiz_phase;
  let hand_pitch_l = -0.35 * air_phase - 0.45 * roar_phase + 0.16 * chest_phase - 1.35 * wiz_phase;
  let hand_roll_l  = 0.62 * roar_phase + 0.68 * chest_phase + 1.85 * wiz_phase;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = yaw - 0.40 * roar_phase - 0.80 * chest_phase + 0.35 * wiz_phase;
  let hand_pitch_r = -0.35 * air_phase - 0.45 * roar_phase + 0.16 * chest_phase - 1.35 * wiz_phase;
  let hand_roll_r  = -0.62 * roar_phase - 0.68 * chest_phase - 1.85 * wiz_phase;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(0.0, -0.35 * air_phase, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(0.0, -0.35 * air_phase, 0.0));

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
      let spread_x = clamp((center_b.x - kn_bar.x) * 2.4, -1.0, 1.0);
      let q_uncurl = rot_yxz(spread_x * 0.28 * out_hand_open, -0.64 * out_hand_open, 0.0);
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
  // Strictly zero ember radiance in Beats 1-3 (t < 3.85 s), blazing in Beats 4-5!
  let ember_mag = select(0.0, 1.15 * out_rumble + 2.85 * out_roar_pk + 0.70 * out_flash, target_t >= 3.85);
  GolemMeta[0] = PosedMeta(
    vec4f(head_w, jaw),
    head_q_inv,
    vec4f(brow_proj, brow_f, brow_a, ember_mag),
    vec4f(eye_l_w, 0.14),
    vec4f(eye_r_w, 0.14),
    vec4f(out_com.x, out_bob_y, out_com.y, yaw),
    groups_out,
    vec4f(el_l_deg, el_r_deg, kn_l_deg, kn_r_deg),
    vec4f(out_rumble, out_roar_pk, out_flash, target_t),
    vec4f(out_erupt, out_shock_r, out_magma, out_wiz)
  );
}
