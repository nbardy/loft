// SPDX-License-Identifier: Apache-2.0
// Stateless facial and postural motion. Evaluate once per rig at scene time.
// Timing and channel gains follow Nobody's huy/goz, lid sweep and contact
// follow Inés. GNM coordinates are mm, +X subject left, +Y up, +Z anterior.
// Directions are in the commanded head frame, before the motion returned here.

const HUY_HZ: f32 = 120.0;
const HUY_KAPPA_DEG = vec2f(5.5, -1.5);
const HUY_LID_CLOSED_MM: f32 = 9.3;
const HUY_GNM_IPD_MM: f32 = 61.705;
const HUY_GNM_GLOBE_R_MM: f32 = 14.600;
const HUY_GNM_CORNEA_Z_MM: f32 = 8.980;
const HUY_GNM_CORNEA_R_MM: f32 = 7.242;
const HUY_LID_CLEAR_MM: f32 = 0.14;
const HUY_LID_MAX_PUSH_MM: f32 = 0.86;

struct HUY_Params {
    time_s: f32,
    seed: u32,
    age_years: f32,
    temperament_id: u32, // adult, curious, child, youth, elder
    lux_F: f32,         // retinal flux in cd/m² times deg², studio 60000
    lux_F_delayed: f32, // sample at huy_time_s(time_s) - huy_pupil_delay_s(age_years)
    head_yaw_deg: f32,
    head_pitch_deg: f32,
    head_roll_deg: f32,
    target_dir: vec3f,  // zero requests camera fixation
    cam_dir: vec3f,
    dist_m: f32,
    excitement: f32,
    squint_cmd: f32,
    smile_cmd: f32,
    blink_suppress: f32,
    cold_neck_01: f32,
    expr_scale: f32,    // unit gain at 1
}

struct HUY_EyeState {
    yaw_deg: f32,
    pitch_deg: f32,
    upper_drop_mm: f32, // positive down
    lower_lift_mm: f32, // positive up
    lower_lat_mm: f32,  // positive temporal
    blink_w: f32,
}

struct HUY_State {
    eye_L: HUY_EyeState,
    eye_R: HUY_EyeState,
    pupil_radius_mm: f32,
    head_delta_deg: vec3f, // yaw, pitch, roll
    head_delta_mm: vec3f,
    torso_delta_mm: vec3f,
    torso_rot_deg: vec2f,  // yaw, roll
    shoulder_lift_mm: vec2f,
    chest_expand_mm: f32,
    neck_tendon_w: f32,
    pulse_mm: f32,
    nostril_flare: f32,
    orbicularis_blink: f32,
    orbicularis_outer: f32,
    brow_gaze_mm: f32,
    brow_twitch: vec2f,    // bilateral pairs are ordered L,R
    lip_twitch: vec2f,
    drift_bilateral: vec4f, // additive fractional gains for brows, cheeks, lips, jaw
    tongue_floor_pull: f32,
    is_saccade: f32,
}

// Round just the observation time. Offsets such as 45 ms stay fractional
// even though successive observations are separated by multiples of 1/120 s.
fn huy_time_s(time_s: f32) -> f32 {
    return floor(time_s * HUY_HZ + 0.5) / HUY_HZ;
}

fn huy_pcg3(v_in: vec3u) -> vec3u {
    var v = v_in * 1664525u + vec3u(1013904223u);
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> vec3u(16u);
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

fn huy_hash01(slot: i32, channel: u32, seed: u32) -> f32 {
    let bits = huy_pcg3(vec3u(bitcast<u32>(slot), channel, seed));
    return f32(bits.x >> 8u) * (1.0 / 16777216.0);
}

fn huy_gecis(u_in: f32) -> f32 {
    let u = saturate(u_in);
    return saturate(u * u * u * (10.0 + u * (6.0 * u - 15.0)));
}

fn huy_rail(t: f32, period_s: f32, ch: u32, seed: u32) -> f32 {
    let x = t / max(period_s, 1e-4);
    let i = i32(floor(x));
    return 2.0 * mix(huy_hash01(i, ch, seed), huy_hash01(i + 1, ch, seed),
                     huy_gecis(fract(x))) - 1.0;
}

fn huy_soft_clamp(v: f32, k: f32, limit: f32) -> f32 {
    if (abs(v) <= k) { return v; }
    let span = max(limit - k, 1e-4);
    return sign(v) * (k + span * tanh((abs(v) - k) / span));
}

// Watson–Yellott equilibrium diameter with the portrait age correction.
fn huy_pupil_radius_mm(F: f32, age: f32) -> f32 {
    let years = clamp(age, 8.0, 90.0);
    let p = pow(max(F, 0.0) / 846.0, 0.41);
    let d0 = 7.75 - 5.75 * p / (p + 2.0);
    let d = d0 + (years - 28.58) * (0.02132 - 0.009562 * d0)
        + 0.0025 * max(0.0, years - 58.0) - 0.0068 * clamp(58.0 - years, 0.0, 40.0);
    return clamp(0.5 * d, 0.9, 3.9);
}

// Incident-rig pupil response (neutral studio = 1.0), computed from pre-exposure
// rig luminance so camera EV changes do not alter pupil size.
fn huy_pupil_radius_rig_mm(rig_lux_ratio: f32, age: f32) -> f32 {
    return huy_pupil_radius_mm(180000.0 * clamp(rig_lux_ratio, 0.1, 8.0), age);
}

fn huy_pupil_delay_s(age: f32) -> f32 {
    return 0.23 + 0.04 * saturate((age - 58.0) / 32.0);
}

// For a known light cue, use this radius in huy_state_mm instead of sampling
// a delayed lighting track. The final 30% of dilation has a slower time constant.
fn huy_pupil_step_mm(p: HUY_Params, previous_F: f32, change_s: f32) -> f32 {
    let a = huy_pupil_radius_mm(previous_F, p.age_years);
    let b = huy_pupil_radius_mm(p.lux_F, p.age_years);
    let speed = 1.0 - 0.15 * saturate((p.age_years - 24.0) / 34.0)
                    - 0.20 * saturate((p.age_years - 58.0) / 32.0);
    let dt = speed * max(0.0, huy_time_s(p.time_s) - change_s - huy_pupil_delay_s(p.age_years));
    if (dt == 0.0) { return a; }
    let tail = -1.2 * log(0.30);
    let dilation = min(dt, tail) / 1.2 + max(0.0, dt - tail) / 4.0;
    return mix(b, a, exp(-select(dilation, dt / 0.25, b < a)));
}

fn huy_blink_curve(t_loc: f32, agir: f32) -> f32 {
    let t = t_loc / max(agir, 0.5);
    if (t <= 0.0 || t >= 0.138 + 0.48) { return 0.0; }
    if (t < 0.134) {
        let u = t / 0.134;
        return u * u * (1.95 - 0.95 * u);
    }
    if (t < 0.138) { return 1.0; }
    let tau = mix(0.064, 0.42 * 0.18, saturate((agir - 1.0) / 0.15));
    let s = (t - 0.138) / tau;
    return (1.0 + 0.5 * s) * exp(-s);
}

// A block spans eight mean intervals. Normalize only the slack beyond the
// longest double blink so a seek needs one block and no preceding state.
fn huy_blinks(t: f32, p: HUY_Params, elder: f32) -> vec2f {
    if (p.blink_suppress > 0.5 || p.squint_cmd > 0.4) { return vec2f(0.0); }
    let mean = 7.4 * (1.0 + 1.16 * elder) / (1.0 + 0.25 * saturate(p.excitement));
    let span = 8.0 * mean;
    let x = t / span + huy_hash01(0, 10u, p.seed);
    let first = 8 * i32(floor(x));
    var elapsed = fract(x) * span;
    var widths: array<f32, 8>;
    var sum = 0.0;
    for (var i = 0; i < 8; i++) {
        let u = max(huy_hash01(first + i, 11u, p.seed), 1e-7);
        let v = huy_hash01(first + i, 12u, p.seed);
        let g = sqrt(-2.0 * log(u)) * cos(6.28318530718 * v);
        widths[i] = max(0.001, mean * exp(0.6 * g - 0.18) - 1.6);
        sum += widths[i];
    }
    let scale = (span - 8.0 * 1.6) / sum;
    var event_id = first;
    for (var i = 0; i < 7; i++) {
        let width = 1.6 + widths[i] * scale;
        if (elapsed < width) { break; }
        elapsed -= width;
        event_id++;
    }
    let agir = 1.0 + 0.15 * elder;
    if (elapsed >= 1.6) { return vec2f(0.0); }
    let lag = mix(0.008, 0.016, huy_hash01(event_id, 13u, p.seed));
    var w = vec2f(huy_blink_curve(elapsed, agir), huy_blink_curve(elapsed - lag, agir));
    if (huy_hash01(event_id, 14u, p.seed) < 0.13) {
        let t2 = elapsed - agir * mix(0.56, 0.74, huy_hash01(event_id, 15u, p.seed));
        w = max(w, vec2f(huy_blink_curve(t2, agir), huy_blink_curve(t2 - lag, agir)));
    }
    let depth = huy_hash01(event_id, 16u, p.seed);
    // Choose the peak once per event. Switching gains at contact would
    // briefly turn a partial blink into a full closure.
    let partial = huy_hash01(event_id, 17u, p.seed) < 0.06;
    w.y *= select(mix(0.96, 1.0, depth), mix(0.62, 0.82, depth), partial);
    return w;
}

fn huy_pulse_env(t: f32, bpm: f32) -> f32 {
    let phase = fract(t * (bpm / 60.0));
    let x = phase / 0.14;
    return x * exp(1.0 - x) * (1.0 - huy_gecis((phase - 0.75) / 0.25));
}

// Inhale, exhale, pause in seconds, then resting beats per minute.
fn huy_timing(temperament_id: u32) -> vec4f {
    switch temperament_id {
        case 1u: { return vec4f(1.50, 1.90, 0.40, 70.0); }
        case 2u: { return vec4f(1.15, 1.50, 0.30, 90.0); }
        case 3u: { return vec4f(1.50, 2.00, 0.45, 66.0); }
        case 4u: { return vec4f(1.80, 2.50, 0.80, 70.0); }
        default: { return vec4f(1.60, 2.20, 0.50, 64.0); }
    }
}

// Volume and positive volume velocity. Only the intake flares the nostrils.
fn huy_breath_eval(t: f32, timing: vec3f, excite: f32) -> vec2f {
    let rate = 1.0 + 0.42 * saturate(excite);
    let hold = 0.04 + 0.10 * saturate(excite);
    let period = timing.x + hold + timing.y + timing.z;
    let tau = fract(t * rate / period) * period;
    if (tau < timing.x) {
        let u = tau / timing.x;
        let q = u * (1.0 - u);
        return vec2f(huy_gecis(u), 30.0 * q * q * rate / timing.x);
    }
    let u = saturate((tau - timing.x - hold) / timing.y);
    return vec2f(1.0 - huy_gecis(pow(u, 0.72)), 0.0);
}

// Evaluate the partial integral and normalizer together by six-panel Simpson
// quadrature. Only the 30–80 ms of actual travel need the velocity profile.
fn huy_saccade_path(u: f32, amplitude_deg: f32) -> f32 {
    if (u <= 0.0 || u >= 1.0) { return saturate(u); }
    let peak = 0.45 - 0.25 * saturate((amplitude_deg - 10.0) / 40.0);
    let a = vec2f(2.6 * peak);
    let b = vec2f(2.6) - a;
    let ends = vec2f(u, 1.0);
    var sum = pow(ends, a) * pow(vec2f(1.0) - ends, b);
    for (var i = 1; i < 6; i++) {
        let x = ends * (f32(i) / 6.0);
        let w = select(2.0, 4.0, i % 2 == 1);
        sum += w * pow(x, a) * pow(vec2f(1.0) - x, b);
    }
    return saturate(u * sum.x / sum.y);
}

fn huy_fixation_deg(slot: i32, seed: u32) -> vec2f {
    let k = huy_hash01(slot, 20u, seed);
    var q = vec2f(0.0, -1.6);
    if (k < 2.0 / 3.0) { q = vec2f(select(-1.5, 1.5, k < 1.0 / 3.0), 0.6); }
    let r = 0.10 * sqrt(-2.0 * log(max(huy_hash01(slot, 21u, seed), 1e-7)));
    let theta = 6.28318530718 * huy_hash01(slot, 22u, seed);
    return q + clamp(r * vec2f(cos(theta), sin(theta)), vec2f(-0.2), vec2f(0.2));
}

// Pair variable dwells so either half can be located in constant time.
// xy is gaze in degrees and z marks main-sequence or involuntary travel.
fn huy_gaze_raw(t: f32, seed: u32, aim_deg: vec2f) -> vec3f {
    let x = t / 0.92 + huy_hash01(0, 23u, seed);
    let pair = i32(floor(x));
    let u = huy_hash01(pair, 24u, seed);
    let split = min(0.70, 0.22 + 0.50 * u * u + 0.10 * huy_hash01(pair, 25u, seed));
    let phase = fract(x) * 0.92;
    let slot = 2 * pair + select(0, 1, phase >= split);
    let dt = phase - select(0.0, split, phase >= split);
    let a = huy_fixation_deg(slot - 1, seed);
    let b = huy_fixation_deg(slot, seed);
    let amplitude = length(b - a);
    let duration = min(0.080, 0.030 + 0.0024 * amplitude);
    let fixation = mix(a, b, huy_saccade_path(dt / duration, amplitude));

    let y = t / 1.40 + huy_hash01(0, 26u, seed);
    let j = i32(floor(y));
    let gap = 0.45 + 0.50 * huy_hash01(j, 27u, seed);
    let local = fract(y) * 1.40;
    let dart = 2 * j + select(0, 1, local >= gap);
    let elapsed = local - select(0.0, gap, local >= gap);
    let w = huy_gecis(elapsed / 0.030) * (1.0 - huy_gecis((elapsed - 0.065) / 0.070));
    let tracking = smoothstep(2.0, 12.0, length(aim_deg));
    let r = mix(0.20, 0.60 + 0.40 * tracking, huy_hash01(dart, 28u, seed));
    let angle = 6.28318530718 * huy_hash01(dart, 29u, seed);
    let offset = w * r * vec2f(cos(angle), 0.6 * sin(angle));
    return vec3f(aim_deg + fixation + offset, select(0.0, 1.0, dt < duration || w > 0.0));
}

fn huy_aim_deg(p: HUY_Params) -> vec2f {
    let d = select(p.cam_dir, p.target_dir, dot(p.target_dir, p.target_dir) > 1e-12);
    let horizontal = length(d.xz);
    if (horizontal <= 1e-6) { return vec2f(0.0, 90.0 * sign(d.y)); }
    return degrees(vec2f(atan2(d.x, d.z), atan2(d.y, horizontal)));
}

struct HUY_Posture {
    angles_deg: vec3f,
    shift_mm: vec3f,
    breath: vec2f,
    pulse: f32,
}

fn huy_posture(t: f32, seed: u32, aim_deg: vec2f, timing: vec4f, excite: f32) -> HUY_Posture {
    let gaze = huy_gaze_raw(t - 0.050, seed, aim_deg).xy;
    let theta = length(gaze);
    let share = 0.32 * (smoothstep(2.0, 18.0, theta) + smoothstep(18.0, 36.0, theta));
    let breath = huy_breath_eval(t, timing.xyz, excite);
    let pulse = huy_pulse_env(t, timing.w * (1.0 + 0.42 * excite));
    let sway = vec3f(huy_rail(t, 3.7, 30u, seed), huy_rail(t, 4.3, 31u, seed),
                     huy_rail(t, 4.9, 32u, seed));
    let angles = vec3f(share * gaze, 0.0) + vec3f(0.65, 0.32, 0.48) * sway
               + vec3f(0.0, 0.18 * breath.x, 0.0);
    let shift = vec3f(1.8 * sway.x, 0.6 * breath.x + 0.05 * pulse, 1.2 * sway.y);
    return HUY_Posture(angles, shift, breath, pulse);
}

// A single cue drives the eyes, brows and mouth. Independent random events
// on the three tracks would erase the intended order of onset.
const HUY_STAGGER_S = vec3f(0.0, 0.045, 0.095);

// For authored cues, multiply each held rig channel by its own envelope.
// A release during the attack decays from the level reached at that instant.
struct HUY_Expression {
    eyes: f32,
    brows: f32,
    mouth: f32,
    jaw: f32,
    head: f32,
}

fn huy_envelope(t: f32, rise_s: f32, start_s: f32, end_s: f32, decay_s: f32) -> f32 {
    let level = huy_gecis((min(t, end_s) - start_s) / max(rise_s, 1.0 / HUY_HZ));
    return level * (1.0 - huy_gecis((t - end_s) / decay_s));
}

fn huy_expression(time_s: f32, onset_s: f32, rise_s: f32, release_s: f32,
                  surprise: bool) -> HUY_Expression {
    let t = huy_time_s(time_s) - onset_s;
    let end = release_s - onset_s;
    let brow = select(HUY_STAGGER_S.y, -0.200, surprise);
    return HUY_Expression(
        huy_envelope(t, rise_s, HUY_STAGGER_S.x, end, 0.85),
        huy_envelope(t, rise_s, brow, end + 0.03, 1.00),
        huy_envelope(t, rise_s, HUY_STAGGER_S.z, end + 0.07, 1.20),
        huy_envelope(t, rise_s, 0.10, end + 0.10, 1.45),
        huy_envelope(t, rise_s, 0.05, end + 0.05, 2.10));
}

fn huy_twitch(t_local: f32, duration: f32) -> vec3f {
    let u = vec3f(1.0) - abs(2.0 * (vec3f(t_local) - HUY_STAGGER_S) / duration - vec3f(1.0));
    return vec3f(huy_gecis(u.x), huy_gecis(u.y), huy_gecis(u.z));
}

// Columns are left and right, rows are eye squeeze, brow and lip.
fn huy_twitches(t: f32, seed: u32, strength: f32) -> mat2x3f {
    let x = t / 6.5 + huy_hash01(0, 40u, seed);
    let i = i32(floor(x));
    let dt = fract(x) * 6.5 - 5.9 * huy_hash01(i, 41u, seed);
    if (dt <= 0.0 || dt >= 0.56) { return mat2x3f(); }
    let duration = mix(0.18, 0.42, huy_hash01(i, 42u, seed));
    let lag = mix(0.020, 0.040, huy_hash01(i, 43u, seed));
    let gain = mix(0.82, 0.92, huy_hash01(i, 44u, seed));
    let amp = strength * mix(0.06, 0.14, huy_hash01(i, 45u, seed));
    let peak = min(vec3f(amp), vec3f(0.15, 0.15, 0.12));
    let a = peak * huy_twitch(dt, duration);
    let b = gain * peak * huy_twitch(dt - lag, duration);
    if (huy_hash01(i, 46u, seed) < 0.5) { return mat2x3f(b, a); }
    return mat2x3f(a, b);
}

// Corrections to SIGNED upper/lower +Y displacements at the central margin.
// Use fractions 0.72 and 0.22 for a grin. Keep the raw AU6 for lateral folds.
fn huy_lid_aperture_correction_mm(rest_gap_mm: f32, d_up_raw_mm: f32, d_lo_raw_mm: f32,
                                  blink_w: f32, min_open_frac: f32, lower_cap_frac: f32) -> vec2f {
    if (blink_w >= 0.25) { return vec2f(0.0); }
    let gap = max(rest_gap_mm, 0.0);
    let budget = gap * (1.0 - clamp(min_open_frac, 0.72, 1.0));
    let cap = min(budget, min(1.90, gap * saturate(lower_cap_frac)));
    let lo = min(d_lo_raw_mm, 0.0) + min(max(0.0, d_lo_raw_mm) * clamp(gap / 9.0, 0.72, 1.15), cap);
    let scale = clamp(pow(gap / 9.0, 1.25), 0.58, 1.10);
    let up = max(d_up_raw_mm, 0.0) + max(min(0.0, d_up_raw_mm) * scale, lo - budget);
    return (vec2f(up, lo) - vec2f(d_up_raw_mm, d_lo_raw_mm)) * (1.0 - smoothstep(0.08, 0.25, blink_w));
}

fn huy_eye(side: f32, gaze_deg: vec2f, convergence: f32, child: f32, rest_gap_mm: f32,
           blink: f32, squint: f32, smile: f32) -> HUY_EyeState {
    let yaw = huy_soft_clamp(gaze_deg.x - side * convergence, 10.0 - 1.5 * child, 18.0 - 2.5 * child);
    let y = huy_soft_clamp(gaze_deg.y, 9.0 - 2.5 * child, 16.0);
    // Smile transfers most of the squeeze to the lower lid. A real blink
    // takes over both channels completely at contact.
    let drop = squint * (1.0 - (2.0 / 3.0) * smile) * 2.54 - y * 0.209 * select(0.8, 0.9, y < 0.0);
    let lift = 0.96 * smile + 0.65 * squint + y * 0.209 * select(0.12, 0.45, y < 0.0);
    let corr = huy_lid_aperture_correction_mm(rest_gap_mm, -drop, lift, blink, 0.72, 0.22);
    // Kappa converts visual to optical axes. Bell's roll is inward and down.
    return HUY_EyeState(yaw + side * (HUY_KAPPA_DEG.x - blink), y + HUY_KAPPA_DEG.y - 1.1 * blink,
        mix(drop - corr.x, HUY_LID_CLOSED_MM, blink), mix(lift + corr.y, 1.5, blink),
        2.4 * blink, blink);
}

// For a fitted rig pass measured IPD, L/R fissure heights and the pupil
// radius before hippus. Keep head rotation separate from commanded pose.
fn huy_state_mm(p: HUY_Params, ipd_mm: f32, gaps_mm: vec2f, pupil_mm: f32) -> HUY_State {
    let t = huy_time_s(p.time_s);
    let seed = p.seed;
    let excite = saturate(p.excitement);
    let elder = saturate((p.age_years - 58.0) / 32.0);
    let child = saturate((24.0 - p.age_years) / 16.0);
    let timing = huy_timing(p.temperament_id);
    let aim = huy_aim_deg(p);
    let gaze = huy_gaze_raw(t, seed, aim);
    let head = huy_posture(t, seed, aim, timing, excite);
    let lagged = huy_posture(t - 0.40, seed, aim, timing, excite);
    let base_deg = vec3f(p.head_yaw_deg, p.head_pitch_deg, p.head_roll_deg);
    let torso = base_deg + lagged.angles_deg;
    let blink = huy_blinks(t, p, elder);
    let strength = max(0.0, p.expr_scale);
    let twitch = huy_twitches(t, seed, strength);
    let smile = saturate(p.smile_cmd * strength);
    let squint = saturate(vec2f(p.squint_cmd * strength) + vec2f(twitch[0].x, twitch[1].x));
    // Zero-lag VOR. The target is already in the base head frame, so only
    // subtract the added head motion, including this tick's breathing pitch.
    let visual = gaze.xy - head.angles_deg.xy;
    let convergence = degrees(atan(0.5 * ipd_mm / (1000.0 * max(p.dist_m, 0.40))));
    var s: HUY_State;
    s.eye_L = huy_eye(1.0, visual, convergence, child, gaps_mm.x, blink.x, squint.x, smile);
    s.eye_R = huy_eye(-1.0, visual, convergence, child, gaps_mm.y, blink.y, squint.y, smile);
    let hippus = (huy_rail(t, 0.60, 50u, seed) + huy_rail(t, 1.68, 51u, seed)
                + huy_rail(t, 5.40, 52u, seed)) / 3.0;
    s.pupil_radius_mm = clamp(pupil_mm + 0.05 * hippus * clamp(pupil_mm - 0.9, 0.3, 1.0), 0.9, 3.9);
    s.head_delta_deg = head.angles_deg;
    s.head_delta_mm = head.shift_mm;
    s.torso_delta_mm = vec3f(0.40 * lagged.shift_mm.x + 0.60 * torso.z, 0.0,
                             0.35 * lagged.shift_mm.z - 0.35 * torso.y);
    s.torso_rot_deg = vec2f(0.18 * torso.x, 0.15 * torso.z);
    s.shoulder_lift_mm = vec2f(4.4 * head.breath.x);
    s.chest_expand_mm = 3.5 * head.breath.x;
    s.neck_tendon_w = saturate(0.32 * head.breath.x + 0.28 * abs(base_deg.x + head.angles_deg.x) / 20.0
                              + 0.55 * saturate(p.cold_neck_01) + 0.15 * head.pulse);
    s.pulse_mm = 0.20 * head.pulse;
    s.nostril_flare = clamp(0.18 * head.breath.y, 0.0, 0.60);
    s.orbicularis_blink = 0.30 * max(blink.x, blink.y);
    s.orbicularis_outer = 0.07 * max(blink.x, blink.y);
    let y = huy_gaze_raw(t - HUY_STAGGER_S.y, seed, aim).y - head.angles_deg.y;
    s.brow_gaze_mm = huy_soft_clamp(y, 9.0 - 2.5 * child, 16.0) * select(0.11, 0.075, y < 0.0);
    s.brow_twitch = vec2f(twitch[0].y, twitch[1].y);
    s.lip_twitch = vec2f(twitch[0].z, twitch[1].z);
    s.drift_bilateral = 0.065 * vec4f(huy_rail(t - HUY_STAGGER_S.y, 0.85, 60u, seed),
        huy_rail(t, 0.65, 61u, seed), huy_rail(t - HUY_STAGGER_S.z, 1.05, 62u, seed),
        huy_rail(t - 0.10, 1.30, 63u, seed));
    s.tongue_floor_pull = -0.5 * (s.lip_twitch.x + s.lip_twitch.y);
    s.is_saccade = gaze.z;
    return s;
}

fn huy_eval(params: HUY_Params) -> HUY_State {
    let pupil = huy_pupil_radius_mm(params.lux_F_delayed, params.age_years);
    return huy_state_mm(params, HUY_GNM_IPD_MM, vec2f(9.409, 9.423), pupil);
}

// Spatial writeback for legacy cm rigs. Keep optical radii and angles in HUY_State.
struct HUY_RigCm {
    head_delta_cm: vec3f,
    torso_delta_cm: vec3f,
    shoulder_lift_cm: vec2f,
    chest_expand_cm: f32,
    pulse_cm: f32,
    brow_gaze_cm: f32,
    lid_L_cm: vec3f, // upper drop, lower lift, lateral
    lid_R_cm: vec3f,
}

fn huy_rig_cm(s: HUY_State) -> HUY_RigCm {
    return HUY_RigCm(0.1 * s.head_delta_mm, 0.1 * s.torso_delta_mm, 0.1 * s.shoulder_lift_mm,
        0.1 * s.chest_expand_mm, 0.1 * s.pulse_mm, 0.1 * s.brow_gaze_mm,
        0.1 * vec3f(s.eye_L.upper_drop_mm, s.eye_L.lower_lift_mm, s.eye_L.lower_lat_mm),
        0.1 * vec3f(s.eye_R.upper_drop_mm, s.eye_R.lower_lift_mm, s.eye_R.lower_lat_mm));
}

fn huy_lid_sweep_offset_mm(closed_delta_mm: vec3f, bow_z_mm: f32, blink_w: f32) -> vec3f {
    let w = saturate(blink_w);
    return w * (closed_delta_mm + vec3f(0.0, 0.0, 4.0 * (1.0 - w) * bow_z_mm));
}

// After sweep, on margin vertices within 4 mm of a lid arc. Pass the point
// relative to the globe in its rotated frame. Return the corrected point.
// GNM uses HUY_GNM_* above. The Inés fit uses (14.15, 7.27, 8.0) mm.
fn huy_lid_contact_push_mm(p_eye_mm: vec3f, globe_r_mm: f32, cornea_z_mm: f32,
                           cornea_r_mm: f32) -> vec3f {
    let r2 = dot(p_eye_mm.xy, p_eye_mm.xy);
    if (p_eye_mm.z < 0.0 || r2 >= 42.0 || r2 >= cornea_r_mm * cornea_r_mm) { return p_eye_mm; }
    let globe = sqrt(max(0.0, globe_r_mm * globe_r_mm - r2));
    let cap = cornea_z_mm + sqrt(max(0.0, cornea_r_mm * cornea_r_mm - r2));
    let push = clamp(max(globe, cap) + HUY_LID_CLEAR_MM - p_eye_mm.z, 0.0, HUY_LID_MAX_PUSH_MM);
    return vec3f(p_eye_mm.xy, p_eye_mm.z + push);
}

// Subject ABI v2. Compute this once before fetching DrapeBasis or applying
// the tusk collision constraint. A zero mode vector still has a nonzero mean.
fn huy_has_tusks(subject: u32) -> bool {
    return subject == 3u;
}

fn huy_tusk_drape_cm(raw_drape_cm: vec3f, has_tusks: bool) -> vec3f {
    if (!has_tusks) { return vec3f(0.0); }
    return raw_drape_cm;
}

// The columns must be the same T,B,N used to pack the basis. Reject a
// mismatched subject even if a previous pose left its enable flag set.
fn huy_tusk_drape_mm(raw_drape_cm: vec3f, frame_tbn: mat3x3f, subject: u32, has_tusks: bool) -> vec3f {
    if (!huy_has_tusks(subject)) { return vec3f(0.0); }
    return 10.0 * (frame_tbn * huy_tusk_drape_cm(raw_drape_cm, has_tusks));
}

// Use the same pre-contact pair for both evaluations and orthonormal up and
// forward axes. Each side owns half the 0.020 cm gap and bulges anteriorly.
fn huy_lip_seal_clamp_cm(p_cm: vec3f, opposite_cm: vec3f, upper: bool, up: vec3f, forward: vec3f,
                         lip_close_w: f32, has_tusks: bool, between_tusks: bool) -> vec3f {
    if (lip_close_w <= 0.3 || (has_tusks && !between_tusks)) { return p_cm; }
    let outward = select(-up, up, upper);
    let overlap = max(0.0, 0.010 - 0.5 * dot(p_cm - opposite_cm, outward));
    return p_cm + overlap * (outward + 0.35 * forward);
}
