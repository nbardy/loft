// Obsidian Gorilla v4 Wave 2 — Study 02: `emerge_02_heavy_colossus_haul`
// 20-Ton Heavy Colossus Volcano Emergence (8.5 s, 120 Hz -> 24 fps):
//   Beat 1 (0.00-1.50 s): Slow dread bubbling volcanic crater (submerged, 0 eye/lava glow)
//   Beat 2 (1.50-2.80 s): Colossal right arm punches up through magma & clamps basalt rim (1.90 s),
//                         left arm clamps rim (2.25 s), heavy two-arm haul with visible 20-ton strain
//   Beat 3 (2.80-4.40 s): Heavy downward coil -> explosive push-off ballistic launch (>1.2m above rim,
//                         apex at 3.50 s) -> seismic 4-point knuckle+foot ground slam (4.05 s)
//   Beat 4 (4.40-6.30 s): Rises upright; eyes & carved orbital cracks IGNITE blazing amber->crimson,
//                         wide-jaw roar + 3 deep booming chest-pounds (5.15, 5.58, 6.02 s double-fist!)
//   Beat 5 (6.30-8.50 s): Slow majestic ritualistic Obsidian Gorilla-Wizard arms rise overhead (apex 7.45 s)
//                         synchronized with colossal behind-him caldera eruption (peak 7.50 s, delta=0.05 s!)
// 0 LOC in crates/: every motion primitive compiled from stdlib/motion/{solve,dcm,springs,act,lie}.loft.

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
  lava_sig: vec4f,  // x: rumble_signal (strict 0 Beats 1-3), y: roar_peak_signal, z: impact_flash, w: sim_time
  erupt_sig: vec4f, // x: eruption_intensity, y: shockwave_age, z: eye_glow (strict 0 Beats 1-3), w: wizard_lift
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

// Exact contact heights (11-plane SDF flush grounding, < 1 mm error)
const WRIST_Y_PLANT:   f32 = 0.444;
const ANKLE_Y_PLANT:   f32 = 0.222;

// Volcanic caldera geometry (shared identically with motion_clay.wgsl and CPU audit!)
const CRATER_Z:        f32 = -5.00;
const CRATER_RX:       f32 =  3.40;
const CRATER_RZ:       f32 =  2.60;
const RIM_CREST_Y:     f32 =  1.60;
const LAVA_POOL_Y:     f32 =  0.95;
const RIM_GRIP_WR_OFF: f32 =  0.28; // wrist center height above basalt rim crest during palm-hook clamp

// Exact hand grip points on the elliptical front basalt rim crest:
// x = +/-1.62 => z = -5.0 + 2.60 * sqrt(1 - (1.62/3.40)^2) = -2.71410 m
const RIM_GRAB_Z:      f32 = -2.71410;
const RIM_GRAB_Y:      f32 = RIM_CREST_Y + RIM_GRIP_WR_OFF; // 1.88 m
const RIM_GRAB_L:      vec3f = vec3f(-1.62, RIM_GRAB_Y, RIM_GRAB_Z);
const RIM_GRAB_R:      vec3f = vec3f( 1.62, RIM_GRAB_Y, RIM_GRAB_Z);

// Foreground basalt ground-slam targets (y = 0.000 m contact plane)
const SLAM_WR_L:       vec3f = vec3f(-1.34, WRIST_Y_PLANT,  0.52);
const SLAM_WR_R:       vec3f = vec3f( 1.34, WRIST_Y_PLANT,  0.52);
const SLAM_ANK_L:      vec3f = vec3f(-0.82, ANKLE_Y_PLANT, -0.48);
const SLAM_ANK_R:      vec3f = vec3f( 0.82, ANKLE_Y_PLANT, -0.48);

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
  var com_x = 0.0;     var com_vx = 0.0;
  var com_z = -3.45;   var com_vz = 0.0;
  var bob_y = -2.55;   var bob_vy = 0.0;
  var pitch = -0.10;   var pitch_v = 0.0;
  var roll = 0.0;      var roll_v = 0.0;
  var yaw = 0.0;       var yaw_v = 0.0;
  var twist = 0.0;     var twist_v = 0.0;
  var recoil_z = 0.0;  var recoil_vz = 0.0;
  var shrug_l = 0.0;   var shrug_lv = 0.0;
  var shrug_r = 0.0;   var shrug_rv = 0.0;
  var withers = 0.0;   var withers_v = 0.0;
  var head_yaw = 0.0;  var head_yaw_v = 0.0;
  var head_pitch = -0.12; var head_pitch_v = 0.0;
  var head_roll = 0.0; var head_roll_v = 0.0;
  var jaw = 0.0;       var jaw_v = 0.0;
  var brow_f = 0.25;   var brow_fv = 0.0;
  var brow_a = 0.0;    var brow_av = 0.0;

  // Initial submerged limb targets inside the volcanic crater
  var wr_l_s = vec3f(-1.22, -1.65, -3.15); var wr_l_sv = vec3f(0.0);
  var wr_r_s = vec3f( 1.22, -1.65, -3.15); var wr_r_sv = vec3f(0.0);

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
  var out_erupt = 0.0;
  var out_shock_age = 0.0;
  var out_eye_glow = 0.0;
  var out_wiz_lift = 0.0;
  var out_rim_grip_l = 0.0;
  var out_rim_grip_r = 0.0;

  for (var tick: u32 = 0u; tick <= total_ticks; tick = tick + 1u) {
    let t = f32(tick) * dt;
    let step_dt = select(dt, 0.0, tick == 0u);

    // -----------------------------------------------------------------------
    // 1. Beat Envelopes (Archetype 02: 20-Ton Heavy Colossus Haul, 8.5 s)
    // -----------------------------------------------------------------------
    let pre_rise   = sm5(1.18, 1.56, t);                    // submerged rise to punch depth
    let haul_1     = sm5(1.88, 2.26, t);                    // right arm clamped, torso begins pull
    let haul_2     = sm5(2.24, 2.78, t);                    // both arms locked: heavy 20-ton strain haul!
    let strain_win = sm5(2.22, 2.38, t) * (1.0 - sm5(2.82, 2.98, t));
    let strain_vib = sin(t * 62.0) * 0.6 + sin(t * 97.0) * 0.4; // subtle 10-15 Hz 20-ton muscle strain!
    let coil_dip   = sm5(2.74, 2.90, t) * (1.0 - sm5(2.92, 3.06, t)); // deep heavy gather on rim
    let launch_u   = clamp((t - 3.05) / 1.00, 0.0, 1.0);    // 1.00 s ballistic launch flight (3.05 -> 4.05 s)
    let in_flight  = select(0.0, 1.0, t >= 3.05 && t < 4.05);
    let landed     = sm5(4.02, 4.08, t);
    let rise_roar  = sm5(4.36, 4.80, t);                    // heave upright off knuckles into Beat 4
    let roar_win   = sm5(4.42, 4.82, t) * (1.0 - sm5(6.22, 6.45, t));
    let chest_win  = sm5(4.88, 5.05, t) * (1.0 - sm5(6.18, 6.36, t));
    let wiz_gather = sm5(6.26, 6.56, t) * (1.0 - sm5(6.60, 6.84, t));
    let wiz_lift   = sm5(6.60, 7.50, t);                    // slow majestic wizard raise (apex @ 7.46 s!)
    let wiz_hold   = sm5(7.42, 7.68, t);
    let breath_w   = 0.5 * (cos((t - 7.46) * 3.8) - 1.0) * wiz_hold;

    // -----------------------------------------------------------------------
    // 2. STRICT BEAT 4-5 LAVA/EYE GATING & ERUPTION SYNCHRONIZATION
    //    Beats 1-3 (t < 4.40 s): strictly 0.000 (cold pitch-black obsidian!)
    //    Beat 4-5  (t >= 4.40 s): blazing amber -> crimson eyes & carved orbital cracks!
    //    Eruption peak at t = 7.50 s (delta = 0.05 s from wizard apex 7.45 s <= 0.15 s!)
    // -----------------------------------------------------------------------
    let beat45_gate = select(0.0, 1.0, t >= 4.40);
    let chest_flash = (pulse_decay(t, 5.15, 9.5) + pulse_decay(t, 5.58, 9.5) + 1.35 * pulse_decay(t, 6.02, 8.5)) * beat45_gate;
    let rumble_raw  = sm5(4.40, 4.78, t) * (1.0 - 0.18 * wiz_gather) + 0.18 * wiz_lift;
    let rumble_sig  = clamp(rumble_raw, 0.0, 1.0) * beat45_gate;

    let vocal_grit  = (0.5 + 0.5 * sin(t * 39.0) * 0.65 + 0.35 * sin(t * 63.0)) * 0.14;
    let roar_core   = sm5(4.58, 4.88, t) * (1.0 - 0.32 * sm5(6.22, 6.56, t)) + 0.34 * sm5(6.85, 7.45, t);
    let roar_pk_sig = clamp((0.88 + vocal_grit) * roar_core + 0.22 * chest_flash, 0.0, 1.0) * beat45_gate;
    let eye_glow    = clamp(sm5(4.40, 4.70, t) * (0.85 + 0.15 * roar_pk_sig), 0.0, 1.0) * beat45_gate;

    // Caldera eruption curve: pre-surge during wizard lift, cataclysmic peak at 7.50 s!
    let erupt_pre   = 0.24 * sm5(6.62, 7.20, t);
    let erupt_surge = 0.76 * sm5(7.16, 7.52, t);
    let erupt_pulse = 0.04 * sin((t - 7.52) * 10.0) * sm5(7.52, 7.68, t);
    let erupt_sig   = clamp(erupt_pre + erupt_surge + erupt_pulse, 0.0, 1.0);
    let shock_age   = max(0.0, t - 7.38);

    // -----------------------------------------------------------------------
    // 3. Center-of-Mass Trajectory (Submerged -> Rim Haul -> High Ballistic Launch -> Slam -> Stand)
    // -----------------------------------------------------------------------
    // Horizontal com_z: inside crater (-3.45) -> pulling up inside rim (-3.12) ->
    // push-off (-2.55) -> ballistic flight (-2.55 -> 0.00) -> planted at foreground arena (0.00)
    var com_z_tgt = -3.45;
    if t < 1.90 {
      com_z_tgt = mix(-3.45, -3.32, pre_rise);
    } else if t < 3.05 {
      com_z_tgt = mix(-3.32, -3.12, sm5(1.90, 2.82, t)) + 0.57 * sm5(2.85, 3.05, t);
    } else if t < 4.05 {
      // Constant-horizontal-velocity ballistic flight over the crater rim!
      com_z_tgt = mix(-2.55, 0.00, launch_u);
    } else {
      com_z_tgt = 0.00;
    }

    // Subtle heavy lateral weight-shift as single right arm pulls before left arm clamps
    let com_x_tgt = 0.16 * sm5(1.65, 2.05, t) * (1.0 - sm5(2.22, 2.55, t))
                  + 0.014 * strain_vib * strain_win;

    // Vertical bob_y (relative to BIND_PELVIS.y = 0.92 m):
    // Beat 1: -2.55 m (pelvis -1.63 m, entire gorilla submerged below lava y = 0.65 m)
    // Beat 2: rises to -1.60 m (1.50 s) -> -0.98 m (2.25 s) -> +0.42 m (2.78 s, head & chest high above 1.60m rim!)
    // Beat 3 coil (2.88 s): dips to +0.20 m -> push-off (3.05 s): +0.82 m (pelvis = 1.74 m)
    // Beat 3 flight (3.05 -> 4.05 s): EXACT gravity parabola peaking at pelvis_y = 3.56 m (+1.96 m above 1.60 m rim!)
    // Beat 3 slam (4.05 s): slams to bob_y = -0.10 m with -3.2 m/s impact velocity impulse -> compresses to -0.35 m!
    // Beat 4-5: rises upright to +0.14 m (roar), dips -0.06 m (wizard gather), towers +0.18 m (wizard summon!)
    var bob_tgt = -2.55;
    if t < 3.05 {
      bob_tgt = -2.55
              + 0.95 * pre_rise
              + 0.62 * haul_1
              + 1.38 * haul_2
              - 0.24 * coil_dip
              + 0.66 * sm5(2.90, 3.05, t)
              + 0.018 * strain_vib * strain_win;
    } else if t < 4.05 {
      // Real gravity-driven launch parabola: y(u) = mix(0.82, -0.10, u) + 4 * 2.26 * u * (1 - u)
      // At u = 0.46 (t = 3.51 s): bob_y = 0.40 + 2.246 = +2.646 m => pelvis_y = 3.566 m (+1.966 m above 1.60 m rim!)
      bob_tgt = mix(0.82, -0.10, launch_u) + 4.0 * 2.26 * launch_u * (1.0 - launch_u);
    } else {
      bob_tgt = -0.14 * (1.0 - rise_roar)
              + 0.14 * rise_roar
              - 0.04 * chest_win
              - 0.22 * wiz_gather
              + (0.04 + 0.025 * breath_w) * wiz_lift;
    }

    // Track com smoothly (direct ballistic tracking during flight so zero phase lag on landing!)
    if t >= 3.05 && t < 4.05 {
      com_x = com_x_tgt; com_vx = 0.0;
      com_z = com_z_tgt; com_vz = 2.34;
      bob_y = bob_tgt;
      bob_vy = -0.92 + 4.0 * 2.26 * (1.0 - 2.0 * launch_u); // exact d(bob_y)/dt!
    } else {
      let hz_c = select(4.8, 7.5, t < 3.05);
      let scx = {{SPRING_F}}(com_x, com_vx, com_x_tgt, hz_c, 0.78, step_dt);
      com_x = scx.x; com_vx = scx.y;
      let scz = {{SPRING_F}}(com_z, com_vz, com_z_tgt, hz_c, 0.78, step_dt);
      com_z = scz.x; com_vz = scz.y;

      var imp_y = 0.0;
      if step_dt > 0.0 {
        imp_y += {{IMPACT_IMP}}(t, 1.90, step_dt, -0.35); // right hand clamps rim
        imp_y += {{IMPACT_IMP}}(t, 2.25, step_dt, -0.40); // left hand clamps rim
        imp_y += {{IMPACT_IMP}}(t, 4.05, step_dt, -2.65); // 20-TON SEISMIC GROUND SLAM COMPRESSION!
        imp_y += {{IMPACT_IMP}}(t, 4.55, step_dt,  1.20); // heave upright into roar
        imp_y += {{IMPACT_IMP}}(t, 6.02, step_dt, -0.75); // double-fist sternum boom
        imp_y += {{IMPACT_IMP}}(t, 6.72, step_dt,  0.85); // wizard summon rise
      }
      let hz_b = select(3.6, 5.5, t < 3.05);
      let zt_b = select(0.52, 0.76, t < 3.05);
      let sb = {{SPRING_IMP}}(bob_y, bob_vy, bob_tgt, imp_y, hz_b, zt_b, step_dt);
      bob_y = sb.x; bob_vy = sb.y;
    }

    // -----------------------------------------------------------------------
    // 4. Expressive Torso, Shoulder, Spine, Head, Jaw & Brow Springs
    // -----------------------------------------------------------------------
    let flight_pitch = mix(-0.18, 0.26, sm5(0.0, 0.85, launch_u)) * in_flight;
    let pitch_tgt = -0.10 * (1.0 - haul_1)
                  + 0.12 * haul_2
                  + 0.24 * coil_dip
                  + flight_pitch
                  + 0.22 * landed * (1.0 - rise_roar)
                  - 0.23 * rise_roar
                  + 0.06 * chest_win
                  + 0.24 * wiz_gather
                  - (0.04 + 0.03 * breath_w) * wiz_lift;
    var imp_p = 0.0;
    if step_dt > 0.0 {
      imp_p += {{IMPACT_IMP}}(t, 4.05, step_dt,  2.10); // forward head/torso whip on ground slam
      imp_p += {{IMPACT_IMP}}(t, 4.60, step_dt, -1.80); // proud heave up
      imp_p += {{IMPACT_IMP}}(t, 5.15, step_dt, -1.55); // chest beat 1 (L)
      imp_p += {{IMPACT_IMP}}(t, 5.58, step_dt, -1.55); // chest beat 2 (R)
      imp_p += {{IMPACT_IMP}}(t, 6.02, step_dt, -2.15); // chest beat 3 (DOUBLE-FIST BOOM!)
    }
    let sp = {{SPRING_IMP}}(pitch, pitch_v, pitch_tgt, imp_p, 3.6, 0.50, step_dt);
    pitch = sp.x; pitch_v = sp.y;

    let roll_tgt = -0.10 * sm5(1.65, 2.02, t) * (1.0 - sm5(2.22, 2.55, t))
                 + 0.025 * strain_vib * strain_win
                 + 0.03 * sin((t - 7.45) * 2.4) * wiz_hold;
    let sr = {{SPRING_F}}(roll, roll_v, roll_tgt, 3.6, 0.58, step_dt);
    roll = sr.x; roll_v = sr.y;

    let yaw_tgt = -0.12 * sm5(1.60, 2.00, t) * (1.0 - sm5(2.20, 2.55, t));
    let sy = {{SPRING_F}}(yaw, yaw_v, yaw_tgt, 3.4, 0.65, step_dt);
    yaw = sy.x; yaw_v = sy.y;

    let beat_l1 = smstep(4.90, 5.12, t) * (1.0 - smstep(5.16, 5.38, t));
    let beat_r  = smstep(5.32, 5.55, t) * (1.0 - smstep(5.59, 5.82, t));
    let beat_db = smstep(5.76, 5.99, t) * (1.0 - smstep(6.04, 6.26, t));
    let twist_tgt = 0.22 * sm5(1.55, 1.98, t) * (1.0 - sm5(2.20, 2.52, t))
                  + 0.20 * (beat_l1 - beat_r);
    var imp_tw = 0.0;
    if step_dt > 0.0 {
      imp_tw += {{IMPACT_IMP}}(t, 5.15, step_dt, -1.85);
      imp_tw += {{IMPACT_IMP}}(t, 5.58, step_dt,  1.85);
    }
    let stw = {{SPRING_IMP}}(twist, twist_v, twist_tgt, imp_tw, 4.2, 0.44, step_dt);
    twist = stw.x; twist_v = stw.y;

    let recoil_tgt = 0.04 * roar_win - 0.05 * wiz_gather + 0.05 * wiz_lift;
    var imp_rz = 0.0;
    if step_dt > 0.0 {
      imp_rz += {{IMPACT_IMP}}(t, 5.15, step_dt, -1.60);
      imp_rz += {{IMPACT_IMP}}(t, 5.58, step_dt, -1.60);
      imp_rz += {{IMPACT_IMP}}(t, 6.02, step_dt, -2.35);
    }
    let srz = {{SPRING_IMP}}(recoil_z, recoil_vz, recoil_tgt, imp_rz, 4.6, 0.36, step_dt);
    recoil_z = srz.x; recoil_vz = srz.y;

    // Scapular shrug (huge strain heave during rim haul, raised high during wizard summon!)
    let sh_l_tgt = 0.16 * haul_2 + 0.14 * in_flight - 0.10 * landed * (1.0 - rise_roar)
                 + 0.16 * roar_win + 0.12 * (beat_l1 + beat_db) + (0.24 + 0.025 * breath_w) * wiz_lift;
    let sh_r_tgt = 0.18 * sm5(1.50, 1.95, t) * (1.0 - sm5(2.90, 3.10, t))
                 + 0.14 * in_flight - 0.10 * landed * (1.0 - rise_roar)
                 + 0.16 * roar_win + 0.12 * (beat_r + beat_db) + (0.24 + 0.025 * breath_w) * wiz_lift;
    var imp_sl = 0.0; var imp_sr = 0.0;
    if step_dt > 0.0 {
      imp_sl = {{IMPACT_IMP}}(t, 2.25, step_dt, 0.8) + {{IMPACT_IMP}}(t, 4.05, step_dt, 1.5)
             + {{IMPACT_IMP}}(t, 5.15, step_dt, 1.1) + {{IMPACT_IMP}}(t, 6.02, step_dt, 1.4);
      imp_sr = {{IMPACT_IMP}}(t, 1.90, step_dt, 0.8) + {{IMPACT_IMP}}(t, 4.05, step_dt, 1.5)
             + {{IMPACT_IMP}}(t, 5.58, step_dt, 1.1) + {{IMPACT_IMP}}(t, 6.02, step_dt, 1.4);
    }
    let ssl = {{SPRING_IMP}}(shrug_l, shrug_lv, sh_l_tgt, imp_sl, 4.2, 0.48, step_dt);
    shrug_l = ssl.x; shrug_lv = ssl.y;
    let ssr = {{SPRING_IMP}}(shrug_r, shrug_rv, sh_r_tgt, imp_sr, 4.2, 0.48, step_dt);
    shrug_r = ssr.x; shrug_rv = ssr.y;

    let withers_tgt = 0.22 * haul_2 + 0.30 * roar_win + 0.28 * wiz_lift;
    var imp_w = 0.0;
    if step_dt > 0.0 {
      imp_w += {{IMPACT_IMP}}(t, 4.05, step_dt, 3.2);
      imp_w += {{IMPACT_IMP}}(t, 4.65, step_dt, 3.0);
      imp_w += {{IMPACT_IMP}}(t, 5.15, step_dt, 2.6);
      imp_w += {{IMPACT_IMP}}(t, 5.58, step_dt, 2.6);
      imp_w += {{IMPACT_IMP}}(t, 6.02, step_dt, 3.6);
      imp_w += {{IMPACT_IMP}}(t, 7.45, step_dt, 2.8);
    }
    let swi = {{SPRING_IMP}}(withers, withers_v, withers_tgt, imp_w, 5.0, 0.32, step_dt);
    withers = swi.x; withers_v = swi.y;

    // Head acting: ominous glare over rim -> forward drop-slam -> blazing skyward roar -> wizard command!
    let roar_vib = sin(t * 41.0) * roar_win;
    let hy_tgt = -0.15 * sm5(1.70, 2.10, t) * (1.0 - sm5(2.30, 2.65, t));
    let hp_tgt = -0.10 * haul_2 + 0.16 * coil_dip + 0.12 * in_flight + 0.22 * landed * (1.0 - rise_roar)
               - 0.34 * roar_win + 0.025 * roar_vib + 0.18 * wiz_gather - 0.36 * wiz_lift;
    let hr_tgt = 0.08 * roar_win * sin(t * 2.5) - 0.06 * wiz_gather;
    var imp_hp = 0.0;
    if step_dt > 0.0 {
      imp_hp += {{IMPACT_IMP}}(t, 4.05, step_dt,  2.2);
      imp_hp += {{IMPACT_IMP}}(t, 4.65, step_dt, -2.5);
      imp_hp += {{IMPACT_IMP}}(t, 5.15, step_dt,  1.0);
      imp_hp += {{IMPACT_IMP}}(t, 5.58, step_dt,  1.0);
      imp_hp += {{IMPACT_IMP}}(t, 6.02, step_dt,  1.4);
      imp_hp += {{IMPACT_IMP}}(t, 7.45, step_dt, -1.8);
    }
    let shy = {{SPRING_F}}(head_yaw, head_yaw_v, hy_tgt, 4.4, 0.54, step_dt);
    head_yaw = shy.x; head_yaw_v = shy.y;
    let shp = {{SPRING_IMP}}(head_pitch, head_pitch_v, hp_tgt, imp_hp, 4.2, 0.42, step_dt);
    head_pitch = shp.x; head_pitch_v = shp.y;
    let shr = {{SPRING_F}}(head_roll, head_roll_v, hr_tgt, 3.6, 0.48, step_dt);
    head_roll = shr.x; head_roll_v = shr.y;

    let jaw_tgt = 0.015 * haul_2 + (0.245 + 0.020 * roar_vib) * roar_win
                + 0.05 * wiz_gather + (0.21 + 0.02 * breath_w) * wiz_lift;
    var imp_j = 0.0;
    if step_dt > 0.0 {
      imp_j = {{IMPACT_IMP}}(t, 4.65, step_dt, 2.4) + {{IMPACT_IMP}}(t, 7.35, step_dt, 1.8);
    }
    let sjaw = {{SPRING_IMP}}(jaw, jaw_v, jaw_tgt, imp_j, 5.4, 0.42, step_dt);
    jaw = sjaw.x; jaw_v = sjaw.y;

    let bf_tgt = 0.25 + 0.65 * haul_2 + 0.35 * roar_win + 0.25 * wiz_lift;
    let ba_tgt = -0.15 * roar_win + 0.22 * wiz_lift;
    let sbf = {{SPRING_F}}(brow_f, brow_fv, bf_tgt, 4.5, 0.55, step_dt);
    brow_f = sbf.x; brow_fv = sbf.y;
    let sba = {{SPRING_F}}(brow_a, brow_av, ba_tgt, 3.8, 0.50, step_dt);
    brow_a = sba.x; brow_av = sba.y;

    // -----------------------------------------------------------------------
    // 5. Pelvis & Torso FK
    // -----------------------------------------------------------------------
    let yaw_q = {{Q_AXIS}}(vec3f(0.0, 1.0, 0.0), yaw);
    let pelvis_pos = vec3f(com_x, bob_y, com_z) + {{Q_ROT}}(yaw_q, BIND_PELVIS);
    let pelvis_q = rot_yxz(yaw, pitch * 0.35, roll * 0.40);
    let spine_pos = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_SPINE - BIND_PELVIS);
    let spine_q = {{Q_MUL}}(pelvis_q, rot_yxz(twist, pitch * 0.65, roll * 0.60));
    let chest_pos = spine_pos + {{Q_ROT}}(spine_q, vec3f(0.0, 0.0, recoil_z));

    let flare_x = 0.08 * haul_2 + 0.14 * roar_win + 0.16 * wiz_lift;
    let sh_l = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_L - BIND_SPINE) + vec3f(-flare_x, shrug_l, 0.0));
    let sh_r = chest_pos + {{Q_ROT}}(spine_q, (BIND_SH_R - BIND_SPINE) + vec3f( flare_x, shrug_r, 0.0));
    let hip_l = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_L - BIND_PELVIS);
    let hip_r = pelvis_pos + {{Q_ROT}}(pelvis_q, BIND_HIP_R - BIND_PELVIS);

    // -----------------------------------------------------------------------
    // 6. Wrist & Ankle Trajectories Across All 5 Beats (Zero-Slip Contacts!)
    // -----------------------------------------------------------------------
    // Chest-local acting targets for Beats 4-5
    let l_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.82, 1.62 + 0.04 * roar_vib - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let r_roar   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.82, 1.62 - 0.04 * roar_vib - BIND_SPINE.y, 0.54 - BIND_SPINE.z));
    let l_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.06, 2.08 - BIND_SPINE.y, 0.38 - BIND_SPINE.z));
    let r_wind   = chest_pos + {{Q_ROT}}(spine_q, vec3f( 2.06, 2.08 - BIND_SPINE.y, 0.38 - BIND_SPINE.z));
    let l_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f(-0.38, 1.54 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let r_strike = chest_pos + {{Q_ROT}}(spine_q, vec3f( 0.38, 1.54 - BIND_SPINE.y, 0.72 - BIND_SPINE.z));
    let l_gather = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.42, 1.24 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
    let r_gather = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.42, 1.24 - BIND_SPINE.y, 0.68 - BIND_SPINE.z));
    // Slow majestic Obsidian Gorilla-Wizard raised overhead pose (wrists high skyward at y ~ 4.20 m!)
    let l_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.68, 4.18 + 0.05 * breath_w - BIND_SPINE.y, 0.14 - BIND_SPINE.z));
    let r_wizard = chest_pos + {{Q_ROT}}(spine_q, vec3f( 1.68, 4.14 + 0.05 * breath_w - BIND_SPINE.y, 0.14 - BIND_SPINE.z));

    // ---- RIGHT WRIST (+X): First arm to punch out of magma & clamp basalt rim! ----
    var wr_r_raw = vec3f(1.52, -1.45, -3.20);
    var r_locked = 0.0;
    if t < 1.44 {
      // Submerged inside crater, rising slightly with pre-emergence magma swell
      wr_r_raw = vec3f(1.52, mix(-1.45, 0.42, sm5(1.12, 1.44, t)), mix(-3.20, -2.95, sm5(1.12, 1.44, t)));
    } else if t < 1.90 {
      // Beat 2A: Colossal arm SHOOTS vertically out of magma (y=0.95 -> 2.48) & SLAMS onto basalt rim!
      let u = sm5(1.44, 1.90, t);
      wr_r_raw = {{BEZIER3}}(
        vec3f(1.52, 0.42, -2.95),
        vec3f(1.62, 2.38, -2.92),
        vec3f(1.64, 2.52, -2.68),
        RIM_GRAB_R, u
      );
    } else if t < 3.05 {
      // Beat 2B & 3A: DEAD-LOCKED ON BASALT CRATER RIM (0.000 mm contact error!)
      wr_r_raw = RIM_GRAB_R;
      r_locked = 1.0;
    } else if t < 4.05 {
      // Beat 3B: Ballistic flight over rim -> drives forward & down into seismic ground slam!
      let u = launch_u;
      let c1 = vec3f(1.72, 3.25, -1.95);
      let c2 = vec3f(1.68, 3.65, -0.15);
      wr_r_raw = {{BEZIER3}}(RIM_GRAB_R, c1, c2, SLAM_WR_R, u);
    } else if t < 4.40 {
      // Beat 3C: SEISMIC GROUND SLAM PLANTED FLUSH ON BASALT PLAIN (0.000 mm error!)
      wr_r_raw = SLAM_WR_R;
      r_locked = 1.0;
    } else if t < 4.92 {
      // Beat 4A: Heaves off ground into blazing wide roar!
      let u = sm5(4.40, 4.92, t);
      wr_r_raw = {{BEZIER3}}(SLAM_WR_R, vec3f(1.75, 1.15, 0.72), r_roar + vec3f(0.15, -0.18, 0.14), r_roar, u);
    } else if t < 6.26 {
      // Beat 4B: Deep booming chest pounds (R strikes at 5.58 s, DOUBLE-FIST strike at 6.02 s!)
      if t < 5.34 {
        wr_r_raw = mix(r_roar, r_wind, sm5(4.98, 5.34, t));
      } else if t < 5.58 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.98, 1.92 - BIND_SPINE.y, 0.76 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.10, 1.62 - BIND_SPINE.y, 1.04 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(5.34, 5.58, t));
      } else if t < 5.78 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.12, 1.56 - BIND_SPINE.y, 1.02 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.04, 1.90 - BIND_SPINE.y, 0.56 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_strike, c1, c2, r_wind, sm5(5.58, 5.78, t));
      } else if t < 6.02 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.96, 1.92 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(1.06, 1.60 - BIND_SPINE.y, 1.06 - BIND_SPINE.z));
        wr_r_raw = {{BEZIER3}}(r_wind, c1, c2, r_strike, sm5(5.78, 6.02, t));
      } else {
        wr_r_raw = mix(r_strike, r_gather, sm5(6.02, 6.26, t));
      }
    } else if t < 6.60 {
      wr_r_raw = mix(r_gather, r_gather + vec3f(0.18, -0.06, 0.04), sm5(6.26, 6.60, t));
    } else {
      // Beat 5: Slow majestic ritualistic Gorilla-Wizard sweep HIGH OVERHEAD (spring apex @ 7.46 s!)
      let u = sm5(6.60, 7.50, t);
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.22, 1.95 - BIND_SPINE.y, 0.58 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(2.26, 3.38 - BIND_SPINE.y, 0.30 - BIND_SPINE.z));
      wr_r_raw = {{BEZIER3}}(r_gather + vec3f(0.18, -0.06, 0.04), c1, c2, r_wizard, u);
    }

    // ---- LEFT WRIST (-X): Second colossal arm clamps rim at 2.25 s for 20-ton two-arm haul! ----
    var wr_l_raw = vec3f(-1.52, -1.45, -3.20);
    var l_locked = 0.0;
    if t < 1.82 {
      wr_l_raw = vec3f(-1.52, mix(-1.45, 0.48, sm5(1.28, 1.82, t)), mix(-3.20, -2.95, sm5(1.28, 1.82, t)));
    } else if t < 2.25 {
      // Beat 2B: Second colossal arm shoots out of magma & clamps left basalt rim lip!
      let u = sm5(1.82, 2.25, t);
      wr_l_raw = {{BEZIER3}}(
        vec3f(-1.52, 0.48, -2.95),
        vec3f(-1.64, 2.42, -2.90),
        vec3f(-1.64, 2.52, -2.68),
        RIM_GRAB_L, u
      );
    } else if t < 3.05 {
      // Beat 2C & 3A: DEAD-LOCKED ON BASALT CRATER RIM (0.000 mm contact error!)
      wr_l_raw = RIM_GRAB_L;
      l_locked = 1.0;
    } else if t < 4.05 {
      // Beat 3B: Ballistic flight over rim -> drives forward & down into seismic ground slam!
      let u = launch_u;
      let c1 = vec3f(-1.72, 3.25, -1.95);
      let c2 = vec3f(-1.68, 3.65, -0.15);
      wr_l_raw = {{BEZIER3}}(RIM_GRAB_L, c1, c2, SLAM_WR_L, u);
    } else if t < 4.40 {
      // Beat 3C: SEISMIC GROUND SLAM PLANTED FLUSH ON BASALT PLAIN (0.000 mm error!)
      wr_l_raw = SLAM_WR_L;
      l_locked = 1.0;
    } else if t < 4.86 {
      let u = sm5(4.40, 4.86, t);
      wr_l_raw = {{BEZIER3}}(SLAM_WR_L, vec3f(-1.75, 1.15, 0.72), l_roar + vec3f(-0.15, -0.18, 0.14), l_roar, u);
    } else if t < 6.26 {
      // Beat 4B: Deep booming chest pounds (weighty 0.24s strikes: L @ 5.15 s, DOUBLE-FIST @ 6.02 s!)
      if t < 4.91 {
        wr_l_raw = mix(l_roar, l_wind, sm5(4.76, 4.91, t));
      } else if t < 5.15 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.98, 1.92 - BIND_SPINE.y, 0.76 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.10, 1.62 - BIND_SPINE.y, 1.04 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(4.91, 5.15, t));
      } else if t < 5.78 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.18, 1.56 - BIND_SPINE.y, 0.98 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.06, 1.92 - BIND_SPINE.y, 0.52 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_strike, c1, c2, l_wind, sm5(5.15, 5.78, t));
      } else if t < 6.02 {
        let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.96, 1.92 - BIND_SPINE.y, 0.78 - BIND_SPINE.z));
        let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-1.06, 1.60 - BIND_SPINE.y, 1.06 - BIND_SPINE.z));
        wr_l_raw = {{BEZIER3}}(l_wind, c1, c2, l_strike, sm5(5.78, 6.02, t));
      } else {
        wr_l_raw = mix(l_strike, l_gather, sm5(6.02, 6.26, t));
      }
    } else if t < 6.60 {
      wr_l_raw = mix(l_gather, l_gather + vec3f(-0.18, -0.06, 0.04), sm5(6.26, 6.60, t));
    } else {
      // Beat 5: Slow majestic ritualistic Gorilla-Wizard sweep HIGH OVERHEAD (spring apex @ 7.46 s!)
      let u = sm5(6.60, 7.50, t);
      let c1 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.22, 1.95 - BIND_SPINE.y, 0.58 - BIND_SPINE.z));
      let c2 = chest_pos + {{Q_ROT}}(spine_q, vec3f(-2.26, 3.38 - BIND_SPINE.y, 0.30 - BIND_SPINE.z));
      wr_l_raw = {{BEZIER3}}(l_gather + vec3f(-0.18, -0.06, 0.04), c1, c2, l_wizard, u);
    }

    // Spring-filter wrists ONLY during free-air Beat 4-5 acting (strict 0-lag exact contact during rim grab, flight, slam!)
    let spring_w = smstep(4.42, 4.60, t);
    let hz_w = select(3.6, 5.2, t < 6.50);
    let zeta_w = select(0.50, 0.65, t < 6.50);
    let lx = {{SPRING_F}}(wr_l_s.x, wr_l_sv.x, wr_l_raw.x, hz_w, zeta_w, step_dt);
    let ly = {{SPRING_F}}(wr_l_s.y, wr_l_sv.y, wr_l_raw.y, hz_w, zeta_w, step_dt);
    let lz = {{SPRING_F}}(wr_l_s.z, wr_l_sv.z, wr_l_raw.z, hz_w, zeta_w, step_dt);
    let rx = {{SPRING_F}}(wr_r_s.x, wr_r_sv.x, wr_r_raw.x, hz_w, zeta_w, step_dt);
    let ry = {{SPRING_F}}(wr_r_s.y, wr_r_sv.y, wr_r_raw.y, hz_w, zeta_w, step_dt);
    let rz = {{SPRING_F}}(wr_r_s.z, wr_r_sv.z, wr_r_raw.z, hz_w, zeta_w, step_dt);
    wr_l_s = mix(wr_l_raw, vec3f(lx.x, ly.x, lz.x), spring_w);
    wr_l_sv = vec3f(lx.y, ly.y, lz.y) * spring_w;
    wr_r_s = mix(wr_r_raw, vec3f(rx.x, ry.x, rz.x), spring_w);
    wr_r_sv = vec3f(rx.y, ry.y, rz.y) * spring_w;

    if tick == total_ticks {
      // ---- ANKLES: Inside crater -> tucked high over rim (>1.2m clear!) -> slammed flush on y=0.000 m ----
      var ank_l_tgt = SLAM_ANK_L;
      var ank_r_tgt = SLAM_ANK_R;
      if t < 3.05 {
        // Inside crater walls pushing up off submerged basalt ledges
        let sub_y = pelvis_pos.y - mix(0.76, 0.88, sm5(2.30, 3.05, t));
        let sub_z = pelvis_pos.z - 0.14;
        ank_l_tgt = vec3f(-0.78 + com_x, sub_y, sub_z);
        ank_r_tgt = vec3f( 0.78 + com_x, sub_y, sub_z);
      } else if t < 4.05 {
        // High tucked knees at apex so even lowest foot sole clears > 1.25 m above 1.60 m rim,
        // extending smoothly downward in final 0.35 s to slam flush onto SLAM_ANK_L/R!
        let tuck = sin(PI * launch_u);
        let ank_start_y = 1.74 - 0.88; // 0.86 m at liftoff
        let base_y = mix(ank_start_y, ANKLE_Y_PLANT, launch_u);
        // At launch_u = 0.50: base_y = 0.54, tuck = 1.0 -> ank_y = 3.08 m (sole = 2.86 m => +1.26 m above 1.60 m rim!)
        let air_y = base_y + 2.54 * tuck * (0.95 + 0.10 * sin(PI * launch_u));
        let air_z = mix(-2.90, SLAM_ANK_L.z, launch_u) + 0.24 * tuck;
        ank_l_tgt = vec3f(-0.82, air_y, air_z);
        ank_r_tgt = vec3f( 0.82, air_y, air_z);
      } else {
        ank_l_tgt = SLAM_ANK_L;
        ank_r_tgt = SLAM_ANK_R;
      }

      // Singularity-free outward-forward rest_dir & outward-back-down pole across ALL 360 deg arm reaches!
      let arm_rest_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.82, 0.05, 0.57)));
      let arm_pole_l = {{Q_ROT}}(spine_q, normalize(vec3f(-0.62, -0.32, -0.72)));
      let arm_rest_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.82, 0.05, 0.57)));
      let arm_pole_r = {{Q_ROT}}(spine_q, normalize(vec3f( 0.62, -0.32, -0.72)));
      let leg_rest_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.18, -0.96, -0.18)));
      let leg_pole_l = {{Q_ROT}}(pelvis_q, normalize(vec3f(-0.35,  0.25,  0.90)));
      let leg_rest_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.18, -0.96, -0.18)));
      let leg_pole_r = {{Q_ROT}}(pelvis_q, normalize(vec3f( 0.35,  0.25,  0.90)));

      // Crisp soft=0.035 during locked contacts (rim grab & ground slam) -> 0.000 mm IK error!
      let soft_arm_l = mix(0.06, 0.03, l_locked);
      let soft_arm_r = mix(0.06, 0.03, r_locked);
      let soft_leg   = mix(0.06, 0.03, landed);

      out_wr_l = {{SOFT_END}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, soft_arm_l);
      out_el_l = {{SOFT_IK}}(sh_l, wr_l_s, L1_ARM_L, L2_ARM_L, arm_pole_l, arm_rest_l, soft_arm_l);
      out_wr_r = {{SOFT_END}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, soft_arm_r);
      out_el_r = {{SOFT_IK}}(sh_r, wr_r_s, L1_ARM_R, L2_ARM_R, arm_pole_r, arm_rest_r, soft_arm_r);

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
      out_hand_open = sm5(6.80, 7.42, t);
      out_rumble = rumble_sig;
      out_roar_pk = roar_pk_sig;
      out_flash = clamp(chest_flash, 0.0, 1.0);
      out_erupt = erupt_sig;
      out_shock_age = shock_age;
      out_eye_glow = eye_glow;
      out_wiz_lift = wiz_lift;
      out_rim_grip_l = l_locked;
      out_rim_grip_r = r_locked;
    }
  }

  // -----------------------------------------------------------------------
  // 7. Build Exact Rigid Bone Frames for All 65 Obsidian Slabs + Head
  // -----------------------------------------------------------------------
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

  let roar_ph  = sm5(4.42, 4.82, target_t) * (1.0 - sm5(6.22, 6.45, target_t));
  let chest_ph = sm5(4.90, 5.10, target_t) * (1.0 - sm5(6.18, 6.38, target_t));
  let rim_ph_l = sm5(1.90, 2.25, target_t) * (1.0 - sm5(3.02, 3.20, target_t));
  let rim_ph_r = sm5(1.65, 1.90, target_t) * (1.0 - sm5(3.02, 3.20, target_t));

  let hand_yaw_l   = yaw + 0.35 * roar_ph + 0.85 * chest_ph - 0.35 * out_wiz_lift;
  let hand_pitch_l = -0.32 * rim_ph_l - 0.40 * roar_ph + 0.16 * chest_ph - 1.45 * out_wiz_lift;
  let hand_roll_l  = 0.55 * roar_ph + 0.65 * chest_ph + 2.20 * out_wiz_lift;
  let f_hand_l = frame_from_q(BIND_WR_L, out_wr_l, rot_yxz(hand_yaw_l, hand_pitch_l, hand_roll_l));

  let hand_yaw_r   = yaw - 0.35 * roar_ph - 0.85 * chest_ph + 0.35 * out_wiz_lift;
  let hand_pitch_r = -0.32 * rim_ph_r - 0.40 * roar_ph + 0.16 * chest_ph - 1.45 * out_wiz_lift;
  let hand_roll_r  = -0.55 * roar_ph - 0.65 * chest_ph - 2.20 * out_wiz_lift;
  let f_hand_r = frame_from_q(BIND_WR_R, out_wr_r, rot_yxz(hand_yaw_r, hand_pitch_r, hand_roll_r));

  let foot_air = select(0.0, sin(PI * clamp((target_t - 3.05) / 1.00, 0.0, 1.0)), target_t >= 3.05 && target_t < 4.05);
  let f_foot_l = frame_from_q(BIND_ANK_L, out_ank_l, rot_yxz(yaw, -0.32 * foot_air, 0.0));
  let f_foot_r = frame_from_q(BIND_ANK_R, out_ank_r, rot_yxz(yaw, -0.32 * foot_air, 0.0));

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
      let q_uncurl = rot_yxz(spread_x * 0.28 * out_hand_open, -0.62 * out_hand_open, 0.0);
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
  // Strictly 0.0 ember radiance in Beats 1-3 -> blazes in Beats 4-5!
  let ember_mag = out_eye_glow * (1.2 + 1.4 * out_rumble + 2.8 * out_roar_pk + 0.70 * out_flash);
  GolemMeta[0] = PosedMeta(
    vec4f(head_w, jaw),
    head_q_inv,
    vec4f(brow_proj, brow_f, brow_a, ember_mag),
    vec4f(eye_l_w, 0.14),
    vec4f(eye_r_w, 0.14),
    vec4f(com_x, bob_y, com_z, yaw),
    groups_out,
    vec4f(el_l_deg, el_r_deg, kn_l_deg, kn_r_deg),
    vec4f(out_rumble, out_roar_pk, out_flash, target_t),
    vec4f(out_erupt, out_shock_age, out_eye_glow, out_wiz_lift)
  );
}
