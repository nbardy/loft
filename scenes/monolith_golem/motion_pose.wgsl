// Obsidian Gorilla v4 — Wave 2 Study 05: `emerge_05_berserker_catapult`
// 8.5s Volcano-Emergence Gorilla-Wizard Simulation (120 Hz -> 24 fps, 0 LOC in crates/):
//   Beat 1 (0.00-1.20s): Pre-eruption bubbling magma geyser curtain inside basalt crater
//   Beat 2 (1.20-2.20s): Giant obsidian arm blasts lava curtain & hooks rim -> second arm locks -> coil
//   Beat 3 (2.20-3.80s): Twisting catapult launch (>1.2m above rim) -> crashing double-fist ground slam
//   Beat 4 (3.80-5.80s): Eyes & orbital cracks ignite amber->crimson + feral double-time 6-hit chest pound
//   Beat 5 (5.80-8.50s): Both arms flung wide overhead (wizard apex 6.72s) -> volcano shockwave explosion (6.80s)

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
  lava_sig: vec4f,    // x: rumble_signal (strict 0 in Beats 1-3), y: roar_peak_signal, z: impact_flash, w: sim_time
  volcano_sig: vec4f, // x: geyser_level, y: eruption_level, z: shockwave_r, w: rim_impact_flash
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

// Flush grounding offsets for the 11-plane basalt fists & feet
const WRIST_Y_PLANT: f32 = 0.444;
const ANKLE_Y_PLANT: f32 = 0.222;

// Shared Volcanic Arena Geometry
const RIM_Y:      f32   = 1.15;
const LAVA_Y:     f32   = 0.68;
const RIM_GRAB_R: vec3f = vec3f( 1.15, 1.48, -2.28);
const RIM_GRAB_L: vec3f = vec3f(-1.15, 1.48, -2.28);
const LAND_WR_L:  vec3f = vec3f(-1.34, 0.444, 1.12);
const LAND_WR_R:  vec3f = vec3f( 1.34, 0.444, 1.12);
const LAND_ANK_L: vec3f = vec3f(-0.82, 0.222, -0.32);
const LAND_ANK_R: vec3f = vec3f( 0.82, 0.222, -0.32);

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

// Evaluate one feral double-time chest pound cycle (wind-up -> strike -> recoil)
fn chest_pound_arc(t: f32, hit_t: f32, p_wind: vec3f, p_strike: vec3f, p_mid: vec3f) -> vec3f {
  if t < hit_t {
    let u = sm5(hit_t - 0.22, hit_t, t);
    let c1 = mix(p_wind, p_mid, 0.55) + vec3f(0.0, 0.14, 0.20);
    let c2 = mix(p_mid, p_strike, 0.65) + vec3f(0.0, 0.06, 0.14);
    return {{BEZIER3}}(p_wind, c1, c2, p_strike, u);
  }
  let u = sm5(hit_t, hit_t + 0.22, t);
  let c1 = mix(p_strike, p_mid, 0.55) + vec3f(0.0, -0.04, 0.16);
  let c2 = mix(p_mid, p_wind, 0.72) + vec3f(0.0, 0.08, 0.08);
  return {{BEZIER3}}(p_strike, c1, c2, p_wind, u);
}

@compute @workgroup_size(1)
fn solve_golem_pose(@builtin(global_invocation_id) gid: vec3u) {
  if gid.x > 0u { return; }

  let target_t = clamp({{NOW_TIME}}(), 0.0, 8.5);
  let dt = 1.0 / 120.0;
  let total_ticks = u32(round(target_t * 120.0));

  // Stateful 120 Hz spring variables
  var bob_y = 0.0;     var bob_vy = 0.0;
  var pitch = 0.12;    var pitch_v = 0.0;
  var roll = 0.0;      var roll_v = 0.0;
  var yaw = 0.0;       var yaw_v = 0.0;
  var twist = 0.0;     var twist_v = 0.0;
  var recoil_z = 0.0;  var recoil_vz = 0.0;
  var shrug_l = 0.0;   var shrug_lv = 0.0;
  var shrug_r = 0.0;   var shrug_rv = 0.0;
  var withers = 0.0;   var withers_v = 0.0;
  var head_yaw = 0.0;  var head_yaw_v = 0.0;
  var head_pitch = -0.10; var head_pitch_v = 0.0;
  var head_roll = 0.0; var head_roll_v = 0.0;
  var jaw = 0.0;       var jaw_v = 0.0;
  var brow_f = 0.20;   var brow_fv = 0.0;
  var brow_a = 0.0;    var brow_av = 0.0;

  var wr_l_s = vec3f(-1.25, -0.90, -3.55);
  var wr_l_sv = vec3f(0.0);
  var wr_r_s = vec3f( 1.25, -0.90, -3.55);
  var wr_r_sv = vec3f(0.0);

  // Final-tick outputs
  var out_pelvis_pos = vec3f(0.0, -1.65, -4.15);
  var out_pelvis_q = vec4f(0.0, 0.0, 0.0, 1.0);
  var out_chest_pos = vec3f(0.0, -1.22, -4.05);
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
  var out_geyser = 0.0;
  var out_erupt = 0.0;
  var out_shock_r = 0.0;
  var out_rim_flash = 0.0;
  var out_com = vec2f(0.0, -4.15);

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    // ---- 1. Beat Envelopes & Volcano Choreography Signals ----
    // Beat 1 (0.00-1.20): Pre-eruption bubbling magma geyser curtain
    let geyser_env = sm5(0.25, 1.15, t) * (1.0 - sm5(1.65, 2.40, t));
    let rim_flash = pulse_decay(t, 1.68, 7.5) + 0.85 * pulse_decay(t, 1.92, 7.5);
    let slam_flash = pulse_decay(t, 3.16, 6.0);

    // Beat 4 (3.80-5.80): Feral 6-hit double-time chest pound + screaming roar
    let beat4_rise = sm5(3.80, 4.18, t);
    let roar_hold  = sm5(3.92, 4.24, t) * (1.0 - sm5(5.68, 5.95, t));
    let chest_win  = sm5(4.06, 4.22, t) * (1.0 - sm5(5.52, 5.75, t));
    let chest_flash = pulse_decay(t, 4.30, 12.0) + pulse_decay(t, 4.52, 12.0)
                    + pulse_decay(t, 4.74, 12.0) + pulse_decay(t, 4.96, 12.0)
                    + pulse_decay(t, 5.18, 12.0) + pulse_decay(t, 5.40, 12.0);

    // Beat 5 (5.80-8.50): Brief gather -> wizard arms flung wide overhead (apex 6.72s) -> volcano explodes (peak 6.80s)
    let wiz_dip   = sm5(5.76, 6.12, t) * (1.0 - sm5(6.12, 6.38, t));
    let wiz_raise = sm5(6.14, 6.72, t);
    let wiz_hold  = sm5(6.58, 6.78, t);
    let breath    = sin((t - 6.72) * 5.2) * wiz_hold;
    let roar_vib  = sin(t * 42.0) * max(roar_hold, wiz_hold * 0.85);

    // Volcano Explosion (ignition 6.58s -> PEAK 6.80s within 0.08s of wizard arms apex 6.72s!)
    let erupt_rise = sm5(6.58, 6.80, t);
    let erupt_boil = 0.90 + 0.10 * sin((t - 6.80) * 11.0) * cos((t - 6.80) * 6.3);
    let erupt_lvl  = erupt_rise * select(1.0, erupt_boil, t >= 6.80);
    let shock_r    = max(0.0, (t - 6.64) * 7.6);

    // STRICT BEAT 4-5 EYE & ORBITAL CRACK LAVA GATING:
    // Beats 1-3 (t < 3.80s): strictly 0.000 (cold jet-black obsidian sockets, ZERO glow!)
    // Beat 4 (3.80-5.80s): ignites amber -> blazing crimson during roar & double-time chest pound
    // Beat 5 (5.80-8.50s): stays glowing amber in gather, surges full incandescent crimson on wizard detonation!
    let vocal_grit = (0.5 + 0.5 * sin(t * 42.0) * 0.65 + 0.35 * sin(t * 69.0)) * 0.12;
    let b4_rumble = sm5(3.82, 4.16, t);
    let b5_dip_dim = 1.0 - 0.32 * wiz_dip;
    let rumble_sig = select(0.0, clamp(b4_rumble * b5_dip_dim + 0.12 * chest_flash + 0.25 * wiz_raise, 0.0, 1.0), t >= 3.80);
    let b4_rpk = sm5(4.12, 4.36, t) * (1.0 - 0.55 * wiz_dip);
    let b5_rpk = sm5(6.32, 6.74, t);
    let roar_pk_sig = select(0.0, clamp((0.88 + vocal_grit) * max(b4_rpk, b5_rpk) + 0.14 * chest_flash, 0.0, 1.0), t >= 3.80);

    // ---- 2. Base Pelvis Path across all 5 Beats ----
    var base_p = vec3f(0.0, -1.65, -4.15);
    if t < 1.20 {
      // Beat 1: coiled deep beneath lava surface (y=0.68), rising slightly with magma pressure
      let u = sm5(0.35, 1.20, t);
      base_p = vec3f(0.0, mix(-1.65, -1.35, u), mix(-4.15, -4.10, u));
    } else if t < 1.68 {
      // Beat 2a: surges up inside caldera as lead right arm blasts through magma curtain & grabs rim
      let u = sm5(1.20, 1.68, t);
      base_p = vec3f(0.0, mix(-1.35, -0.28, u), mix(-4.10, -4.05, u));
    } else if t < 1.92 {
      // Beat 2b: hauls torso & shoulders above magma as second arm hooks rim
      let u = sm5(1.68, 1.92, t);
      base_p = vec3f(0.0, mix(-0.28, 0.15, u), mix(-4.05, -3.90, u));
    } else if t < 2.24 {
      // Beat 2c: coiled catapult compression -> explosive haul onto launch lip
      let u = sm5(1.92, 2.24, t);
      let dip = -0.14 * sin(PI * clamp((t - 1.92) / 0.20, 0.0, 1.0));
      base_p = vec3f(0.0, mix(0.15, 0.85, u) + dip, mix(-3.90, -3.25, u));
    } else if t < 3.16 {
      // Beat 3a: Explosive Ballistic Catapult Parabola (apex pelvis_y = 2.865m -> +1.715m above RIM_Y=1.15m!)
      let u = clamp((t - 2.24) / 0.92, 0.0, 1.0);
      let py = mix(0.85, 0.92, u) + 1.98 * 4.0 * u * (1.0 - u);
      let pz = mix(-3.25, 0.05, u);
      let px = 0.16 * sin(PI * u); // dynamic asymmetric catapult arc
      base_p = vec3f(px, py, pz);
    } else if t < 3.80 {
      // Beat 3b: Crashing Ground Slam on foreground basalt (y=0.0, z=0.05) -> heavy crouch
      let u = sm5(3.16, 3.80, t);
      base_p = vec3f(0.0, mix(0.82, 0.74, u), 0.05);
    } else if t < 5.80 {
      // Beat 4: Explosive rise upright for screaming crimson roar + double-time chest pound
      let u = sm5(3.80, 4.18, t);
      base_p = vec3f(0.0, mix(0.74, 1.00, u), 0.05);
    } else {
      // Beat 5: Brief crouch gather -> towering wizard stance (pelvis_y=1.08m) as volcano erupts behind!
      let py = 1.00 - 0.22 * wiz_dip + (0.08 + 0.025 * breath) * wiz_raise;
      base_p = vec3f(0.0, py, 0.05);
    }

    // ---- 3. Second-Order Stateful Disney Springs ----
    var imp_y = 0.0;
    if step_dt > 0.0 {
      imp_y += {{IMPACT_IMP}}(t, 1.68, step_dt, -0.55); // lead arm slams crater rim
      imp_y += {{IMPACT_IMP}}(t, 1.92, step_dt, -0.50); // second arm clamps crater rim
      imp_y += {{IMPACT_IMP}}(t, 3.16, step_dt, -2.95); // SEISMIC double-fist ground slam compression!
      imp_y += {{IMPACT_IMP}}(t, 3.86, step_dt,  1.20); // berserker rise impulse
      imp_y += {{IMPACT_IMP}}(t, 6.20, step_dt,  1.35); // wizard overhead fling surge
      imp_y += {{IMPACT_IMP}}(t, 6.80, step_dt, -0.45); // volcano shockwave tremor jolt
    }
    let bob_tgt = -0.14 * sm5(3.16, 3.30, t) * (1.0 - sm5(3.52, 3.88, t));
    let s_bob = {{SPRING_IMP}}(bob_y, bob_vy, bob_tgt, imp_y, 3.8, 0.48, step_dt);
    bob_y = s_bob.x; bob_vy = s_bob.y;

    // Twisting Catapult Yaw: coils -0.24 on rim -> whips -0.56 -> +0.34 in mid-air -> locks 0.0 on slam!
    var yaw_tgt = 0.0;
    if t >= 1.60 && t < 2.24 {
      yaw_tgt = -0.24 * sm5(1.65, 2.15, t);
    } else if t >= 2.24 && t < 3.16 {
      let u = (t - 2.24) / 0.92;
      if u < 0.28 {
        yaw_tgt = mix(-0.24, -0.56, sm5(0.0, 0.28, u));
      } else if u < 0.72 {
        yaw_tgt = mix(-0.56, 0.34, sm5(0.28, 0.72, u));
      } else {
        yaw_tgt = mix(0.34, 0.0, sm5(0.72, 1.0, u));
      }
    }
    let s_yaw = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 4.6, 0.58, step_dt);
    yaw = s_yaw.x; yaw_v = s_yaw.y;

    // Torso Pitch: crouched haul -> tucked mid-air somersault lean -> brutal ground slam crouch -> proud roar -> thrown-back wizard summon
    var pitch_tgt = 0.14;
    if t >= 1.60 && t < 2.24 {
      pitch_tgt = mix(0.14, 0.22, sm5(1.60, 2.24, t));
    } else if t >= 2.24 && t < 3.16 {
      let u = (t - 2.24) / 0.92;
      pitch_tgt = mix(0.22, -0.18, sin(PI * u)) + 0.34 * sm5(0.68, 1.0, u);
    } else if t >= 3.16 && t < 3.80 {
      pitch_tgt = mix(0.38, 0.26, sm5(3.16, 3.80, t));
    } else if t >= 3.80 && t < 5.80 {
      pitch_tgt = mix(0.26, -0.16, beat4_rise) + 0.06 * chest_win;
    } else if t >= 5.80 {
      pitch_tgt = -0.10 + 0.28 * wiz_dip - (0.18 + 0.03 * breath) * wiz_raise;
    }
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 3.16, step_dt,  2.30); // forward slam crush
      imp_p += {{IMPACT_IMP}}(t, 4.30, step_dt, -1.35);
      imp_p += {{IMPACT_IMP}}(t, 4.52, step_dt, -1.35);
      imp_p += {{IMPACT_IMP}}(t, 4.74, step_dt, -1.40);
      imp_p += {{IMPACT_IMP}}(t, 4.96, step_dt, -1.40);
      imp_p += {{IMPACT_IMP}}(t, 5.18, step_dt, -1.45);
      imp_p += {{IMPACT_IMP}}(t, 5.40, step_dt, -1.60);
      imp_p += {{IMPACT_IMP}}(t, 6.22, step_dt, -1.90);
    }
    let s_pitch = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 4.0, 0.50, step_dt);
    pitch = s_pitch.x; pitch_v = s_pitch.y;

    let roll_air = select(0.0, 0.22 * sin(2.0 * PI * clamp((t - 2.24) / 0.92, 0.0, 1.0)), t >= 2.24 && t < 3.16);
    let roll_rim = -0.12 * sm5(1.40, 1.78, t) * (1.0 - sm5(1.85, 2.15, t));
    let s_roll = {{SPRING_F}}(roll, roll_v, roll_air + roll_rim + 0.04 * sin((t - 6.72) * 2.6) * wiz_hold, 3.8, 0.56, step_dt);
    roll = s_roll.x; roll_v = s_roll.y;

    // Thoracic counter-twist on 6 feral double-time chest pound strikes
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 4.30, step_dt, -2.10);
      imp_tw += {{IMPACT_IMP}}(t, 4.52, step_dt,  2.10);
      imp_tw += {{IMPACT_IMP}}(t, 4.74, step_dt, -2.20);
      imp_tw += {{IMPACT_IMP}}(t, 4.96, step_dt,  2.20);
      imp_tw += {{IMPACT_IMP}}(t, 5.18, step_dt, -2.30);
      imp_tw += {{IMPACT_IMP}}(t, 5.40, step_dt,  2.45);
    }
    let twist_tgt = 0.14 * sin((t - 4.19) * (PI / 0.22)) * chest_win;
    let s_tw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 5.0, 0.42, step_dt);
    twist = s_tw.x; twist_v = s_tw.y;

    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 4.30, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 4.52, step_dt, -1.45);
      imp_rz += {{IMPACT_IMP}}(t, 4.74, step_dt, -1.55);
      imp_rz += {{IMPACT_IMP}}(t, 4.96, step_dt, -1.55);
      imp_rz += {{IMPACT_IMP}}(t, 5.18, step_dt, -1.65);
      imp_rz += {{IMPACT_IMP}}(t, 5.40, step_dt, -1.80);
    }
    let recoil_tgt = 0.06 * roar_hold + 0.08 * wiz_raise;
    let s_rz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 5.2, 0.36, step_dt);
    recoil_z = s_rz.x; recoil_vz = s_rz.y;

    // Shrugs & withers heave
    let sh_tgt = 0.10 * sm5(1.20, 1.95, t) * (1.0 - sm5(2.30, 3.10, t))
               - 0.10 * sm5(3.16, 3.35, t) * (1.0 - sm5(3.60, 3.95, t))
               + 0.16 * roar_hold + 0.20 * wiz_raise;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 4.30, step_dt, 1.1) + {{IMPACT_IMP}}(t, 4.74, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.18, step_dt, 1.2);
      imp_sr = {{IMPACT_IMP}}(t, 4.52, step_dt, 1.1) + {{IMPACT_IMP}}(t, 4.96, step_dt, 1.1) + {{IMPACT_IMP}}(t, 5.40, step_dt, 1.3);
    }
    let s_sl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_tgt, imp_sl, 4.4, 0.48, step_dt);
    shrug_l = s_sl.x; shrug_lv = s_sl.y;
    let s_sr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_tgt, imp_sr, 4.4, 0.48, step_dt);
    shrug_r = s_sr.x; shrug_rv = s_sr.y;

    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 3.16, step_dt, 2.8);
      imp_w += {{IMPACT_IMP}}(t, 4.30, step_dt, 2.2) + {{IMPACT_IMP}}(t, 4.74, step_dt, 2.2) + {{IMPACT_IMP}}(t, 5.18, step_dt, 2.4);
      imp_w += {{IMPACT_IMP}}(t, 6.26, step_dt, 3.6);
    }
    let s_wi = {{SPRING_IMP}}(withers, withers_v, 0.26 * roar_hold + 0.34 * wiz_raise, imp_w, 5.0, 0.32, step_dt);
    withers = s_wi.x; withers_v = s_wi.y;

    // Head acting: stares forward through magma -> locks target in air -> snaps up screaming -> thrown back in wizard eruption!
    let hy_tgt = -0.35 * yaw;
    let hp_tgt = -0.15 * sm5(1.60, 2.15, t) * (1.0 - sm5(2.40, 3.00, t))
               + 0.16 * sm5(3.16, 3.50, t) * (1.0 - sm5(3.68, 3.98, t))
               - 0.30 * roar_hold + 0.03 * roar_vib
               + 0.20 * wiz_dip - 0.36 * wiz_raise;
    let hr_tgt = 0.14 * roar_hold - 0.10 * wiz_raise;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 3.16, step_dt,  2.2);
      imp_hp += {{IMPACT_IMP}}(t, 3.96, step_dt, -2.4);
      imp_hp += {{IMPACT_IMP}}(t, 6.26, step_dt, -2.8);
    }
    let s_hy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.5, 0.52, step_dt);
    head_yaw = s_hy.x; head_yaw_v = s_hy.y;
    let s_hp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.4, 0.42, step_dt);
    head_pitch = s_hp.x; head_pitch_v = s_hp.y;
    let s_hr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.8, 0.48, step_dt);
    head_roll = s_hr.x; head_roll_v = s_hr.y;

    // Jaw gapes strictly during Beats 4-5 roar & wizard detonation scream
    let jaw_tgt = (0.255 + 0.022 * roar_vib) * roar_hold + (0.23 + 0.025 * roar_vib) * wiz_raise;
    var imp_j = 0.0;
    if step_dt > 0.0 {
      imp_j += {{IMPACT_IMP}}(t, 3.96, step_dt, 2.4) + {{IMPACT_IMP}}(t, 6.30, step_dt, 2.2);
    }
    let s_jaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.5, 0.42, step_dt);
    jaw = s_jaw.x; jaw_v = s_jaw.y;

    let s_bf = {{SPRING_F}}(brow_f, brow_fv, 0.25 + 0.72 * max(roar_hold, wiz_raise), 4.5, 0.55, step_dt);
    brow_f = s_bf.x; brow_fv = s_bf.y;
    let s_ba = {{SPRING_F}}(brow_a, brow_av, 0.22 * chest_win - 0.18 * wiz_raise, 3.8, 0.50, step_dt);
    brow_a = s_ba.x; brow_av = s_ba.y;

    // ---- 4. Pelvis & Torso FK ----
    let pelvis_pos = base_p + vec3f(0.0, bob_y, 0.0);
    let pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.40);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.60));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let flare_x = 0.14 * roar_hold + 0.18 * wiz_raise;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, 0.0));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, 0.0));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // ---- 5. Wrist Trajectories Across All 5 Beats ----
    // Chest-local helper points for Beats 4-5
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.95, 1.98 - BIND_SPINE.y, 0.34 - BIND_SPINE.z));
    let l_mid    = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.25, 1.78 - BIND_SPINE.y, 0.86 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.36, 1.54 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.95, 1.98 - BIND_SPINE.y, 0.34 - BIND_SPINE.z));
    let r_mid    = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.25, 1.78 - BIND_SPINE.y, 0.86 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.36, 1.54 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));

    let l_dip = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.55, 0.92 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
    let r_dip = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.55, 0.92 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));

    // Beat 5: Obsidian Gorilla-Wizard arms flung WIDE AND HIGH OVERHEAD (apex at t=6.72s!)
    let wiz_trem = 0.035 * sin((t - 6.72) * 26.0) * wiz_hold;
    let l_wiz = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.84, 3.88 + 0.08 * breath + wiz_trem - BIND_SPINE.y, 0.38 - BIND_SPINE.z));
    let r_wiz = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.84, 3.80 + 0.08 * breath - wiz_trem - BIND_SPINE.y, 0.38 - BIND_SPINE.z));

    // Right arm (+X): LEAD ARM that blasts straight through the magma geyser curtain & hooks rim at 1.68s!
    var wr_r_raw = sh_r + vec3f(0.20, -1.10, 0.45);
    var pin_r = 0.0; // 1.0 = exact contact lock (zero spring lag!)
    if t < 1.20 {
      wr_r_raw = sh_r + vec3f(0.18, -0.95, 0.55);
      pin_r = 1.0;
    } else if t < 1.50 {
      // Blasts vertically straight through the magma curtain!
      let u = sm5(1.20, 1.50, t);
      let p0 = sh_r + vec3f(0.18, -0.85, 0.55);
      let p_sky = vec3f(1.28, 2.55, -2.75);
      wr_r_raw = {{BEZIER3}}(p0, p0 + vec3f(0.25, 1.35, 0.35), p_sky + vec3f(0.12, 0.15, -0.25), p_sky, u);
    } else if t < 1.68 {
      // Slams down onto jagged basalt crater rim lip!
      let u = sm5(1.50, 1.68, t);
      let p_sky = vec3f(1.28, 2.55, -2.75);
      wr_r_raw = {{BEZIER3}}(p_sky, p_sky + vec3f(0.05, 0.12, 0.28), RIM_GRAB_R + vec3f(0.05, 0.42, -0.10), RIM_GRAB_R, u);
      pin_r = smstep(1.62, 1.67, t);
    } else if t < 2.24 {
      // Locked flush on crater rim through two-arm haul & catapult coil (0.000mm contact error!)
      wr_r_raw = RIM_GRAB_R;
      pin_r = 1.0;
    } else if t < 3.16 {
      // Airborne catapult flight: pushes off rim -> cocks fist high overhead -> meteor crash onto basalt!
      let u = clamp((t - 2.24) / 0.92, 0.0, 1.0);
      let cock_r = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.68, 3.18 - BIND_SPINE.y, 0.58 - BIND_SPINE.z));
      if u < 0.54 {
        let v = sm5(0.0, 0.54, u);
        wr_r_raw = {{BEZIER3}}(RIM_GRAB_R, RIM_GRAB_R + vec3f(0.45, 0.95, 0.40), cock_r + vec3f(0.25, 0.25, -0.25), cock_r, v);
      } else {
        let v = sm5(0.54, 1.0, u);
        wr_r_raw = {{BEZIER3}}(cock_r, cock_r + vec3f(0.18, 0.22, 0.48), LAND_WR_R + vec3f(0.10, 1.05, -0.15), LAND_WR_R, v);
        pin_r = smstep(0.93, 0.99, u);
      }
    } else if t < 3.80 {
      // Crashing double-fist ground slam locked flush on foreground basalt (0.000mm contact error!)
      wr_r_raw = LAND_WR_R;
      pin_r = 1.0;
    } else if t < 4.30 {
      // Explosive rip off ground into wide roar/wind-up ready for Hit 2 (t=4.52s)
      let u = sm5(3.80, 4.30, t);
      wr_r_raw = {{BEZIER3}}(LAND_WR_R, LAND_WR_R + vec3f(0.45, 0.65, 0.15), r_wind + vec3f(0.20, -0.25, 0.18), r_wind, u);
    } else if t < 4.74 {
      wr_r_raw = chest_pound_arc(t, 4.52, r_wind, r_strike, r_mid);
    } else if t < 5.18 {
      wr_r_raw = chest_pound_arc(t, 4.96, r_wind, r_strike, r_mid);
    } else if t < 5.62 {
      wr_r_raw = chest_pound_arc(t, 5.40, r_wind, r_strike, r_mid);
    } else if t < 6.14 {
      wr_r_raw = {{BEZIER3}}(r_wind, r_mid, r_dip + vec3f(0.25, 0.22, 0.15), r_dip, sm5(5.62, 6.14, t));
    } else {
      // Beat 5: Flings arm WIDE and STRAIGHT UP OVERHEAD (apex 6.72s)
      let u = sm5(6.14, 6.72, t);
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.35, 1.55 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.40, 3.05 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_dip, c1, c2, r_wiz, u);
    }

    // Left arm (-X): SECOND HOOK ARM shoots through lava & hooks rim at 1.92s -> double-fist slam -> feral hits 1,3,5 -> wizard overhead!
    var wr_l_raw = sh_l + vec3f(-0.20, -1.10, 0.45);
    var pin_l = 0.0;
    if t < 1.52 {
      wr_l_raw = sh_l + vec3f(-0.18, -0.95, 0.55);
      pin_l = 1.0;
    } else if t < 1.76 {
      let u = sm5(1.52, 1.76, t);
      let p0 = sh_l + vec3f(-0.18, -0.85, 0.55);
      let p_sky = vec3f(-1.26, 2.38, -2.72);
      wr_l_raw = {{BEZIER3}}(p0, p0 + vec3f(-0.22, 1.25, 0.35), p_sky + vec3f(-0.12, 0.15, -0.20), p_sky, u);
    } else if t < 1.92 {
      let u = sm5(1.76, 1.92, t);
      let p_sky = vec3f(-1.26, 2.38, -2.72);
      wr_l_raw = {{BEZIER3}}(p_sky, p_sky + vec3f(-0.04, 0.10, 0.25), RIM_GRAB_L + vec3f(-0.05, 0.38, -0.10), RIM_GRAB_L, u);
      pin_l = smstep(1.87, 1.91, t);
    } else if t < 2.24 {
      // Locked flush on crater rim through catapult coil (0.000mm contact error!)
      wr_l_raw = RIM_GRAB_L;
      pin_l = 1.0;
    } else if t < 3.16 {
      let u = clamp((t - 2.24) / 0.92, 0.0, 1.0);
      let cock_l = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.68, 3.24 - BIND_SPINE.y, 0.58 - BIND_SPINE.z));
      if u < 0.54 {
        let v = sm5(0.0, 0.54, u);
        wr_l_raw = {{BEZIER3}}(RIM_GRAB_L, RIM_GRAB_L + vec3f(-0.45, 0.95, 0.40), cock_l + vec3f(-0.25, 0.25, -0.25), cock_l, v);
      } else {
        let v = sm5(0.54, 1.0, u);
        wr_l_raw = {{BEZIER3}}(cock_l, cock_l + vec3f(-0.18, 0.22, 0.48), LAND_WR_L + vec3f(-0.10, 1.05, -0.15), LAND_WR_L, v);
        pin_l = smstep(0.93, 0.99, u);
      }
    } else if t < 3.80 {
      wr_l_raw = LAND_WR_L;
      pin_l = 1.0;
    } else if t < 4.08 {
      let u = sm5(3.80, 4.08, t);
      wr_l_raw = {{BEZIER3}}(LAND_WR_L, LAND_WR_L + vec3f(-0.45, 0.65, 0.15), l_wind + vec3f(-0.20, -0.25, 0.18), l_wind, u);
    } else if t < 4.52 {
      wr_l_raw = chest_pound_arc(t, 4.30, l_wind, l_strike, l_mid);
    } else if t < 4.96 {
      wr_l_raw = chest_pound_arc(t, 4.74, l_wind, l_strike, l_mid);
    } else if t < 5.40 {
      wr_l_raw = chest_pound_arc(t, 5.18, l_wind, l_strike, l_mid);
    } else if t < 6.14 {
      wr_l_raw = {{BEZIER3}}(l_wind, l_mid, l_dip + vec3f(-0.25, 0.22, 0.15), l_dip, sm5(5.40, 6.14, t));
    } else {
      let u = sm5(6.14, 6.72, t);
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.35, 1.55 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.40, 3.05 - BIND_SPINE.y, 0.55 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_dip, c1, c2, l_wiz, u);
    }

    // Smooth wrist follow-through in free air, exact 0-lag pin on rim grab & ground slam contacts
    let air_l = 1.0 - pin_l;
    let air_r = 1.0 - pin_r;
    let hz_w = select(5.8, 4.0, t >= 6.05);
    let zeta_w = select(0.68, 0.52, t >= 6.05);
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
      // Hind feet trajectories: coiled inside crater -> tucked high during catapult flight -> planted flush on basalt!
      var ank_l_tgt = LAND_ANK_L;
      var ank_r_tgt = LAND_ANK_R;
      if t < 2.24 {
        // Coiled feet pressing off inner caldera wall
        ank_l_tgt = hip_l + {{Q_ROT}}(pelvis_q, vec3f(-0.18, -0.78, -0.18));
        ank_r_tgt = hip_r + {{Q_ROT}}(pelvis_q, vec3f( 0.18, -0.78, -0.18));
      } else if t < 3.16 {
        // Tucked high in mid-air catapult parabola (clears crater rim by >1.2m!), extending smoothly into landing!
        let u = clamp((t - 2.24) / 0.92, 0.0, 1.0);
        let p0_l = vec3f(-0.80, 0.25, -3.55);
        let p0_r = vec3f( 0.80, 0.25, -3.55);
        let tuck_l = hip_l + {{Q_ROT}}(pelvis_q, vec3f(-0.14, -0.44, 0.18));
        let tuck_r = hip_r + {{Q_ROT}}(pelvis_q, vec3f( 0.14, -0.44, 0.18));
        if u < 0.55 {
          ank_l_tgt = mix(p0_l, tuck_l, sm5(0.0, 0.55, u));
          ank_r_tgt = mix(p0_r, tuck_r, sm5(0.0, 0.55, u));
        } else {
          ank_l_tgt = mix(tuck_l, LAND_ANK_L, sm5(0.55, 1.0, u));
          ank_r_tgt = mix(tuck_r, LAND_ANK_R, sm5(0.55, 1.0, u));
        }
      }

      // Outward-angled arm rest_dir keeps parallel-transport singularity buried inside torso
      // -> C-infinity smooth elbows from deep ground slam all the way to vertical overhead wizard raise!
      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.92, -0.20, 0.34)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.45, -0.25, -0.85)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.92, -0.20, 0.34)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.45, -0.25, -0.85)));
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
      out_hand_open = max(sm5(1.25, 1.50, t) * (1.0 - sm5(1.64, 1.72, t)), sm5(6.18, 6.70, t));
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = clamp(chest_flash + slam_flash, 0.0, 1.0);
      out_geyser = geyser_env;
      out_erupt = erupt_lvl;
      out_shock_r = shock_r;
      out_rim_flash = clamp(rim_flash, 0.0, 1.0);
      out_com = vec2f(pelvis_pos.x, pelvis_pos.z);
    }
  }

  // ---- 6. Build Exact Rigid Bone Frames for all 65 Obsidian Slabs + Head ----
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

  // Expressive hand rotations across rim-hook, ground-slam, chest-pound, and wizard-overhead
  let rim_hook = sm5(1.60, 1.72, target_t) * (1.0 - sm5(2.20, 2.34, target_t));
  let chest_ph = sm5(3.96, 4.20, target_t) * (1.0 - sm5(5.65, 5.90, target_t));
  let wiz_ph   = sm5(6.14, 6.72, target_t);

  let hand_yaw_l   = yaw + 0.85 * chest_ph - 0.35 * wiz_ph;
  let hand_pitch_l = 0.25 * rim_hook + 0.22 * chest_ph - 1.45 * wiz_ph;
  let hand_roll_l  = 0.65 * chest_ph + 2.10 * wiz_ph;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = yaw - 0.85 * chest_ph + 0.35 * wiz_ph;
  let hand_pitch_r = 0.25 * rim_hook + 0.22 * chest_ph - 1.45 * wiz_ph;
  let hand_roll_r  = -0.65 * chest_ph - 2.10 * wiz_ph;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let air_foot = sm5(2.22, 2.40, target_t) * (1.0 - sm5(3.02, 3.16, target_t));
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(yaw * air_foot, -0.35 * air_foot, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(yaw * air_foot, -0.35 * air_foot, 0.0));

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
  // Strictly gated eye radiance multiplier: 0.0 in Beats 1-3, blazing in Beats 4-5!
  let eye_gate = max(out_rumble, out_roar_pk);
  let ember_mag = eye_gate * (1.2 + 1.4 * out_rumble + 3.2 * out_roar_pk + 0.65 * out_flash);

  GolemMeta[0] = PosedMeta(
    vec4f(head_w, jaw),
    head_q_inv,
    vec4f(brow_proj, brow_f, brow_a, ember_mag),
    vec4f(eye_l_w, 0.14),
    vec4f(eye_r_w, 0.14),
    vec4f(out_com.x, out_pelvis_pos.y, out_com.y, yaw),
    groups_out,
    vec4f(el_l_deg, el_r_deg, kn_l_deg, kn_r_deg),
    vec4f(out_rumble, out_roar_pk, out_flash, target_t),
    vec4f(out_geyser, out_erupt, out_shock_r, out_rim_flash)
  );
}
