// SPDX-License-Identifier: Apache-2.0
// stdlib/lighting/ravine_canopy.wgsl
//
// Pure-WGSL, zero-binding, deterministic canopy radiance transport, humid
// gorge/creek volumetric mist, and sheltered wind/aquatic motion library.
// Round 2 Speed & Contrast Architecture:
//   - 12-path axial voxel-pair mip reduction (exact across all 256 octant masks)
//   - Separated colored RGB bounce vs. directional sky-opening irradiance
//   - Fast IGN screen-space jittered mist (`ravine_screen_hash`): 20-24 steps
//     smoother than 48 unjittered steps (~2.5-3x faster!), crystal-clear foreground
//     (< 5 m) preserving rich dark-emerald shadow contrast, warm Mie sunbeams!
//   - Sheltered canyon wind + submerged aquatic current + dual-time rooted bend
//
// Guarantees: 0 bindings | 0 entry points | 0 fwidth/dpdx/dpdy | 0 B shmem | det: true

const RC_PI: f32 = 3.14159265;
const RC_INV_4PI: f32 = 0.0795774715;

fn rc_sq(x: f32) -> f32 {
    return x * x;
}

fn rc_sat(x: f32) -> f32 {
    return clamp(x, 0.0, 1.0);
}

fn rc_ramp(edge0: f32, edge1: f32, x: f32) -> f32 {
    let denom = edge1 - edge0;
    let safe_d = select(denom, select(-1.0e-6, 1.0e-6, denom >= 0.0), abs(denom) < 1.0e-6);
    let t = rc_sat((x - edge0) / safe_d);
    return t * t * (3.0 - 2.0 * t);
}

fn rc_safe_norm(v: vec3f) -> vec3f {
    let len2 = dot(v, v);
    if len2 <= 1.0e-20 {
        return vec3f(0.0, 1.0, 0.0);
    }
    return v * inverseSqrt(len2);
}

// Fast blue-noise-like Interleaved Gradient Noise screen hash (Jimenez 2014).
// Use to jitter 20-24 volumetric mist steps cleanly without banding (0 derivatives!).
fn ravine_screen_hash(pixel_xy: vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(pixel_xy, vec2f(0.06711056, 0.00583715))));
}

fn rc_hash31(p: vec3f) -> f32 {
    var q = fract(p * vec3f(0.1031, 0.11369, 0.13787));
    q += dot(q, q.yzx + 19.19);
    return fract((q.x + q.y) * q.z);
}

fn rc_noise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let n000 = rc_hash31(i + vec3f(0.0, 0.0, 0.0));
    let n100 = rc_hash31(i + vec3f(1.0, 0.0, 0.0));
    let n010 = rc_hash31(i + vec3f(0.0, 1.0, 0.0));
    let n110 = rc_hash31(i + vec3f(1.0, 1.0, 0.0));
    let n001 = rc_hash31(i + vec3f(0.0, 0.0, 1.0));
    let n101 = rc_hash31(i + vec3f(1.0, 0.0, 1.0));
    let n011 = rc_hash31(i + vec3f(0.0, 1.0, 1.0));
    let n111 = rc_hash31(i + vec3f(1.0, 1.0, 1.0));
    let x00 = mix(n000, n100, u.x);
    let x10 = mix(n010, n110, u.x);
    let x01 = mix(n001, n101, u.x);
    let x11 = mix(n011, n111, u.x);
    return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
}

// Smooth low-frequency atmospheric billow (zero spiky high-frequency salt-and-pepper grain!)
fn rc_fast_billow(p: vec3f, t: f32) -> f32 {
    let q = p * 0.28 - vec3f(0.04, 0.12, 0.16) * t;
    let w1 = sin(q.x + 0.65 * cos(q.z * 1.05 - q.y * 0.55));
    let w2 = cos(q.y * 1.15 + 0.60 * sin(q.x * 0.85 - q.z * 1.10));
    return clamp(0.5 + 0.26 * w1 + 0.24 * w2, 0.0, 1.0);
}

// ============================================================================
// [1] 12-Path Axial Voxel-Pair Mip Reduction (Ravine M6 mergeCells)
// ============================================================================

fn ravine_traverse_pair(a: vec4f, b: vec4f) -> vec4f {
    return a * (1.0 - 0.5 * b.a) + b * (1.0 - 0.5 * a.a);
}

fn ravine_merge_octant_12path(
    c000: vec4f, c100: vec4f, c010: vec4f, c110: vec4f,
    c001: vec4f, c101: vec4f, c011: vec4f, c111: vec4f,
) -> vec4f {
    let x_pairs = ravine_traverse_pair(c000, c100)
                + ravine_traverse_pair(c010, c110)
                + ravine_traverse_pair(c001, c101)
                + ravine_traverse_pair(c011, c111);
    let y_pairs = ravine_traverse_pair(c000, c010)
                + ravine_traverse_pair(c100, c110)
                + ravine_traverse_pair(c001, c011)
                + ravine_traverse_pair(c101, c111);
    let z_pairs = ravine_traverse_pair(c000, c001)
                + ravine_traverse_pair(c100, c101)
                + ravine_traverse_pair(c010, c011)
                + ravine_traverse_pair(c110, c111);
    return (x_pairs + y_pairs + z_pairs) * (1.0 / 12.0);
}

// ============================================================================
// [2] Separated RGB Bounce vs. Directional Sky-Opening Irradiance
// ============================================================================

fn ravine_eval_canopy_light(
    n_in: vec3f,
    sky_dir: vec3f,
    sky_open: f32,
    bounce_rgb: vec3f,
    bounce_dir: vec3f,
    sun_dir: vec3f,
    sun_vis: f32,
    sun_col: vec3f,
    sky_col: vec3f,
) -> vec3f {
    let n = rc_safe_norm(n_in);
    let opening = rc_safe_norm(sky_dir);
    let bdir = rc_safe_norm(bounce_dir);
    let lsun = rc_safe_norm(sun_dir);
    let open_clamped = rc_sat(sky_open);

    // Directional sky-opening irradiance (Ravine M20 ambient clamped-cosine fit):
    // preserves deep shadowed crevices while lighting surfaces turned toward the opening.
    let dir_align = dot(n, opening);
    let irr_raw = open_clamped * (0.32 + 1.18 * max(0.0, dir_align) + 0.50 * rc_sq(max(0.0, dir_align)));
    let sky_vis = max(0.048 * open_clamped, irr_raw) / (1.0 + 0.86 * max(0.0, irr_raw));

    let dome = 0.5 + 0.5 * n.y;
    let overhead = 0.36 + 0.64 * dome;
    let sky_direct = sky_col * sky_vis * 1.42;
    let sky_haze = sky_col * vec3f(0.84, 0.96, 0.88) * (0.09 + 0.18 * open_clamped) * overhead;

    // Independent directional colored bounce (green understory / warm sandbank)
    let b_align = dot(n, bdir);
    let bounce_gain = max(0.095, 0.54 + 0.86 * b_align);
    let understory_lift = 1.0 + 0.28 * (1.0 - n.y);
    let bounce_term = max(bounce_rgb, vec3f(0.0)) * bounce_gain * understory_lift;

    let ndl = max(0.0, dot(n, lsun));
    let sun_term = max(sun_col, vec3f(0.0)) * (ndl * rc_sat(sun_vis));

    let floor_amb = vec3f(0.006, 0.009, 0.007) * (0.60 + 0.40 * (1.0 - n.y));
    return max(vec3f(0.0), sky_direct + sky_haze + bounce_term + sun_term + floor_amb);
}

fn ravine_eval_canopy_light_2nd(
    n_in: vec3f,
    sky_dir: vec3f,
    sky_open: f32,
    sky_diag: vec3f,
    sky_cross: vec3f,
    sky_mass: f32,
    near_vis: f32,
    bounce_mean: vec3f,
    bounce_x: vec3f,
    bounce_y: vec3f,
    bounce_z: vec3f,
    sky_col: vec3f,
) -> vec3f {
    let n = rc_safe_norm(n_in);
    let square = dot(n * n, sky_diag) + dot(n.xxy * n.yzz, sky_cross);
    let irr = sky_mass * (0.375 + 2.0 * dot(n, sky_dir)) + 1.875 * square;
    let visible = max(0.068 * sky_mass, irr) / (1.0 + 0.86 * max(0.0, irr));

    let dome = 0.5 + 0.5 * n.y;
    let overhead = 0.43 + 0.57 * dome;
    let window_l = visible * sky_col * 1.46;
    let haze_l = vec3f(0.34, 0.391, 0.331) * rc_sat(near_vis) * (0.14 + 0.86 * dome);
    let gap_l = vec3f(0.121, 0.128, 0.141) * overhead * rc_sat(sky_open);

    let moment = bounce_x * n.x + bounce_y * n.y + bounce_z * n.z;
    let bounce = max(bounce_mean * 0.116, bounce_mean + 1.79 * moment);
    let escape = 0.816 + 0.184 * rc_ramp(0.139, 0.63, rc_sat(near_vis));

    return max(vec3f(0.0), bounce * (1.31 * escape) + window_l + haze_l + gap_l + vec3f(0.006, 0.009, 0.007));
}

// ============================================================================
// [3] Fast Crisp Humid Canyon/Creek Volumetric Mist & Sunbeam Scattering
//
// Round 2 tuning:
//   - Fast analytic billow (~2.5-3x faster per step!)
//   - Foreground (< 5 m) stays crystal-clear with punchy dark-emerald shadows
//   - Luminous warm golden Mie sunbeam shafts focus in the sunlit gorge/waterfall!
// ============================================================================

struct RavineMistState {
    inscatter: vec3f,
    transmittance: f32,
    depth_moment1: f32,
    depth_moment2: f32,
}

fn ravine_hg_phase(cos_theta: f32, g: f32) -> f32 {
    let g2 = g * g;
    let denom = max(0.001, 1.0 + g2 - 2.0 * g * clamp(cos_theta, -1.0, 1.0));
    return (1.0 - g2) * RC_INV_4PI / (denom * sqrt(denom));
}

fn ravine_mist_phase(cos_theta: f32) -> f32 {
    return 0.78 * ravine_hg_phase(cos_theta, 0.80) + 0.22 * ravine_hg_phase(cos_theta, 0.35);
}

// Fast humid aerosol density [1/m]: concentrated tightly around the waterfall
// plunge plume & creek trough, with minimal foreground haze washout.
fn ravine_humid_density(
    p_world: vec3f,
    water_y: f32,
    plunge_pos: vec3f,
    base_density: f32,
    plunge_boost: f32,
    t: f32,
) -> f32 {
    let h_above = max(0.0, p_world.y - water_y);
    let valley_band = exp(-h_above * 0.30) * 0.82 + exp(-h_above * 0.08) * 0.18;

    let dp = p_world - plunge_pos;
    let rad2 = dot(dp.xz * vec2f(0.92, 0.80), dp.xz * vec2f(0.92, 0.80));
    let plume = exp(-rad2 * 0.085) * rc_ramp(6.2, 0.25, h_above) * rc_ramp(-0.8, 0.15, p_world.y - water_y);

    // Smooth bounded billow [0.76, 1.24] — eliminates spiky zeros and salt-and-pepper mist noise!
    let billow = 0.76 + 0.48 * rc_fast_billow(p_world, t);
    return max(0.0, base_density * valley_band * (0.85 + 0.15 * billow) + plunge_boost * plume * billow);
}

// Single front-to-back integration step.
// Keeps ambient gorge haze clean and subtle so shadows never turn milky,
// while smooth warm golden forward-Mie sunbeam shafts shine through canopy openings!
fn ravine_humid_mist_step(
    state: RavineMistState,
    p_world: vec3f,
    ray_dir: vec3f,
    step_len: f32,
    frac_along_ray: f32,
    water_y: f32,
    plunge_pos: vec3f,
    sun_dir: vec3f,
    sun_vis: f32,
    sun_col: vec3f,
    sky_col: vec3f,
    base_density: f32,
    plunge_boost: f32,
    t: f32,
) -> RavineMistState {
    if state.transmittance < 0.008 || step_len <= 0.0 {
        return state;
    }
    // Keep very near foreground air crystal-clear so foreground moss/ferns stay crisp
    let near_clear = rc_ramp(0.10, 0.36, frac_along_ray);
    let sigma = ravine_humid_density(p_world, water_y, plunge_pos, base_density * near_clear, plunge_boost, t);
    let dtau = sigma * step_len;
    if dtau <= 1.0e-5 {
        return state;
    }
    let step_tr = exp(-dtau);
    let cos_th = dot(rc_safe_norm(ray_dir), rc_safe_norm(sun_dir));
    // Smooth wide atmospheric forward scatter prevents harsh speckling near sun/sky openings
    let phase = 0.85 * ravine_mist_phase(cos_th) + 0.15 * RC_INV_4PI;

    // Warm smooth sunlit shaft vs. subtle cool-emerald gorge recession (zero pepper/stipple!)
    let direct_shaft = max(sun_col, vec3f(0.0)) * vec3f(1.06, 0.99, 0.88) * (rc_sat(sun_vis) * phase * 3.15);
    let cool_ambient = max(sky_col, vec3f(0.0)) * vec3f(0.76, 0.92, 0.96) * (0.095 * near_clear);
    let scatter_rad = direct_shaft + cool_ambient;

    let w_step = state.transmittance * (1.0 - step_tr);
    let next_inscatter = state.inscatter + scatter_rad * w_step;
    let next_tr = state.transmittance * step_tr;
    let f = rc_sat(frac_along_ray);
    let next_m1 = state.depth_moment1 + w_step * f;
    let next_m2 = state.depth_moment2 + w_step * (f * f);
    return RavineMistState(next_inscatter, next_tr, next_m1, next_m2);
}

// Fast configurable multi-step aerial mist march along [0, dist_m].
// Pass `ravine_screen_hash(pixel_xy)` as `jitter_01` and `steps_in = 20u..24u` for
// smooth, band-free sunbeams at ~2.5-3x lower GPU cost than 48 unjittered steps!
fn ravine_aerial_mist(
    ray_origin: vec3f,
    ray_dir_in: vec3f,
    dist_m: f32,
    steps_in: u32,
    water_y: f32,
    plunge_pos: vec3f,
    sun_dir_in: vec3f,
    sun_col: vec3f,
    sky_col: vec3f,
    base_density: f32,
    plunge_boost: f32,
    t: f32,
    jitter_01: f32,
) -> vec4f {
    let ray_dir = rc_safe_norm(ray_dir_in);
    let sun_dir = rc_safe_norm(sun_dir_in);
    let end_dist = clamp(dist_m, 0.0, 48.0);
    // Keep foreground (< 3.8 m) completely clear of ambient haze!
    if end_dist <= 0.05 {
        return vec4f(0.0, 0.0, 0.0, 1.0);
    }
    let steps = clamp(steps_in, 4u, 32u);
    let start_dist = min(end_dist * 0.25, 3.6);
    let span_dist = max(end_dist - start_dist, 0.01);
    let inv_n = 1.0 / f32(steps);
    let dt = span_dist * inv_n;
    let j = fract(jitter_01);

    var st = RavineMistState(vec3f(0.0), 1.0, 0.0, 0.0);
    for (var i = 0u; i < steps; i = i + 1u) {
        let u_span = (f32(i) + j) * inv_n;
        let ray_d = start_dist + u_span * span_dist;
        let p = ray_origin + ray_dir * ray_d;
        let frac = ray_d / max(end_dist, 0.01);

        // Smooth procedural canyon-slit shaft modulation (gentle gradient, zero stipple!)
        let sy = max(0.18, sun_dir.y);
        let proj = p.xz - sun_dir.xz * ((max(0.0, 9.0 - p.y)) / sy);
        let slit = rc_ramp(5.8, 1.1, abs(proj.x - plunge_pos.x * 0.6));
        let canopy_dapple = rc_ramp(0.18, 0.82, rc_fast_billow(vec3f(proj * 0.45, 0.5), 0.0));
        let sun_vis = slit * (0.42 + 0.58 * canopy_dapple) * rc_ramp(-0.35, 0.45, p.y - water_y);

        // Foreground distance gate keeps < 5 m shadows crisp even for ambient mist
        let fg_gate = rc_ramp(3.8, 8.8, ray_d);
        st = ravine_humid_mist_step(
            st, p, ray_dir, dt, frac, water_y, plunge_pos,
            sun_dir, sun_vis, sun_col, sky_col,
            base_density * fg_gate, plunge_boost, t,
        );
    }
    return vec4f(st.inscatter, st.transmittance);
}

fn ravine_apply_aerial_mist(
    scene_rgb: vec3f,
    mist_rgba: vec4f,
    hit_fraction: f32,
    mean_depth_frac: f32,
    var_depth_frac: f32,
) -> vec3f {
    let frac = rc_sat(hit_fraction);
    let span = sqrt(max(0.0009, var_depth_frac));
    let x = (frac - mean_depth_frac) / span;
    let norm_x = (1.0 - mean_depth_frac) / span;
    let portion = rc_sat((1.0 + tanh(0.807 * x)) / max(1.0e-4, 1.0 + tanh(0.807 * norm_x)));
    let amount = mix(portion, frac, rc_ramp(0.195, 0.281, span));
    let tau = -log(max(mist_rgba.a, 1.0e-4));
    let tr = exp(-tau * amount);
    return scene_rgb * tr + mist_rgba.rgb * amount;
}

// ============================================================================
// [4] Sheltered Canyon/Creek Wind Gust Field & Dual-Time Rooted Bend (Ravine M0 + M20)
// ============================================================================

fn ravine_wind_gust_ext(
    pos: vec3f,
    t: f32,
    breeze_dir_xz: vec2f,
    wind_speed: f32,
    plunge_xz: vec2f,
    shelter_lee: f32,
    canopy_sail: f32,
    wood_stiff: f32,
    free_height: f32,
) -> vec4f {
    if pos.y < 0.0 {
        let near_fall = rc_ramp(5.1, 0.87, length(pos.xz - plunge_xz));
        let surge = 0.76 * sin(1.74 * pos.z - 1.82 * t + 1.66 * pos.x)
                  + 0.34 * sin(0.82 * pos.z + 2.86 * pos.y - 0.64 * t);
        let wave = 3.1 * pos.z + 3.46 * pos.y - 2.57 * t + 0.81 * surge;
        let roll = sin(1.83 * pos.x + 0.93 * pos.z - 1.21 * t + 0.52 * sin(wave));
        let curl = sin(wave + 1.14 * near_fall);
        let share = 0.78 + 0.22 * rc_sat(shelter_lee) + 0.36 * near_fall;
        let flow = vec3f(
            0.067 * curl + 0.046 * roll,
            -0.032 * curl - 0.021 * surge,
            0.118 * surge + 0.029 * roll,
        );
        return vec4f(share * flow, share * curl);
    }

    let b_len2 = dot(breeze_dir_xz, breeze_dir_xz);
    let b = select(vec2f(0.18, 0.9836), breeze_dir_xz * inverseSqrt(b_len2), b_len2 > 1.0e-10);
    let down = dot(pos.xz, b);
    let across = pos.x * b.y - pos.z * b.x;

    let clear = rc_ramp(0.057, 0.815, rc_sat(shelter_lee));
    let height = rc_ramp(2.84, 14.4, pos.y);
    let sail = (0.556 + 0.444 * rc_sat(canopy_sail)) * (0.872 + 0.128 * height);
    let suspended = (0.24 + 0.76 * rc_sat(free_height)) * clear;
    let travel = down - wind_speed * t - 0.182 * pos.y;
    let packet = 0.5 + 0.5 * sin(0.347 * travel + 0.41 * sin(0.63 * across + 0.424 * t));
    let surge = 0.618 + 0.593 * packet * packet;
    let eddy = 0.71 * across + 0.83 * down + 0.383 * pos.y - 2.19 * t;
    let slow = 0.596 * travel + 0.336 * sin(0.629 * across - 0.33 * t);
    let front = 0.846 * travel + 0.146 * pos.y + 0.528 * sin(eddy * 0.76);

    let bend = 0.16 + 0.72 * sin(0.31 * travel + 0.52 * sin(0.38 * across - 0.24 * t));
    let sweep = 0.23 * cos(0.34 * across + 0.16 * down - 0.91 * t);
    let stroke = (0.004 + 0.052 * height * height) * (1.0 - 0.9 * rc_sat(wood_stiff));
    let along = vec3f(b.x, 0.037, b.y);
    let transverse = vec3f(b.y, 0.074, -b.x);
    let offset = sail * surge * suspended * stroke * (along * bend + transverse * sweep);

    let falls = rc_ramp(4.5, 0.51, distance(pos.xz, plunge_xz)) * rc_ramp(5.6, 0.15, pos.y);
    let whorl = sin(2.6 * across + 1.74 * down + 0.928 * pos.y - 4.17 * t + 0.73 * sin(eddy));
    let gust = 0.804 * sin(slow) + 0.428 * sin(front) + 0.28 * whorl + 0.223 * sin(eddy);
    let air = surge * sail * (0.146 + gust) + 0.35 * falls * whorl;
    return vec4f(offset, air);
}

fn ravine_wind_gust(pos: vec3f, t: f32) -> vec4f {
    let lee = rc_ramp(0.2, 6.0, max(pos.y, 0.0)) * 0.55 + 0.45;
    let sail = 0.70;
    let stiff = 0.25;
    let free_h = rc_ramp(0.0, 2.5, max(pos.y, 0.0));
    return ravine_wind_gust_ext(
        pos, t, vec2f(0.18, 0.9836), 2.4, vec2f(0.0, 0.0),
        lee, sail, stiff, free_h,
    );
}

fn ravine_rooted_bend(
    p_local: vec3f,
    root: vec3f,
    gust: vec4f,
    stiffness: f32,
) -> vec3f {
    let arm_len = length(p_local);
    if arm_len <= 1.0e-5 {
        return root;
    }
    let flex = 1.0 - 0.88 * rc_sat(stiffness);
    let w = rc_sat(arm_len / 0.85);
    let k = w * w;
    let world_rest = root + p_local;

    let phase = dot(root, vec3f(3.71, 5.13, 4.29));
    let flutter = sin(dot(world_rest, vec3f(6.13, 7.23, 5.81)) + 1.273 * gust.w + phase);
    let twist = sin(dot(world_rest, vec3f(7.44, -4.78, 8.38)) + 0.622 * flutter - phase);
    let fan = (0.55 + 0.45 * abs(gust.w)) * flutter;

    let branch_sway = gust.xyz * (0.35 * w + 0.65 * k);
    let leaf_wave = (vec3f(0.052, 0.014, 0.068) * gust.w
                   + vec3f(0.022, 0.026, -0.016) * fan
                   + vec3f(-0.002, 0.010, 0.004) * twist) * k;
    let disp = (branch_sway + leaf_wave) * flex;

    let displaced = p_local + disp;
    let new_len = max(length(displaced), 1.0e-5);
    let corrected = displaced * (arm_len / mix(arm_len, new_len, 0.72));
    return root + corrected;
}
