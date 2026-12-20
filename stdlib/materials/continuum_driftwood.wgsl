// Sun-Bleached Silver Driftwood — Causal 3-Scale Continuum Material
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
// Physical substrate: weathered coastal conifer (spruce/cedar/fir) driftwood with
// raised dense latewood ridges, eroded softwood earlywood troughs, sharp
// longitudinal desiccation sun-checks, silvery-grey UV-bleached cellulose fibers,
// and damp olive-brown intertidal algae staining near the waterline.
//
// Coordinates: wood-local metres where V runs strictly along the fiber/trunk axis
// and U crosses the growth rings / tangential face. Always pass allow_rotate = false
// into continuum_sample_meso_tri so anisotropic fibers never rotate sideways.

const DRIFTWOOD_GAIN: f32 = 0.26;
const DRIFTWOOD_SPAN_M: f32 = 0.512;
const DRIFTWOOD_PITCH_M: f32 = 0.002;
const DRIFTWOOD_TAU: f32 = 6.28318530718;

struct DriftwoodMacroState {
    d_check_m: f32,      // signed-style distance to nearest longitudinal sun-check
    check_open: f32,     // 0 intact, 1 deep open split core
    check_lip: f32,      // raised crisp shoulder flanking a sun split
    grain_warp_u: f32,   // transverse grain offset around knots and natural sweep (m)
    ring_phase: f32,     // continuous growth-ring coordinate across U
    bleach_mask: f32,    // 0 sheltered warm taupe, 1 sun-bleached silver cellulose
    wear_mask: f32,      // 0 intact donor 0, 1 eroded/scuffed donor 1
    wet_mask: f32,       // 0 dry, 1 dark waterlogged wet wood
    algae_mask: f32,     // 0 clean, 1 olive-brown intertidal algae stain
    water_film: f32,     // 0 matte wood, 1 specular coastal moisture film
    knot_mask: f32,      // compact sparse knot eye darkening
    piece_tint: f32,     // per-plank/piling deterministic value variation
    plate_id: u32,       // piece identifier breaking grain across plank seams
}

struct DriftwoodSurface {
    albedo: vec3f,
    normal: vec3f,
    fiber_tangent: vec3f,
    rough_along: f32,
    rough_across: f32,
    roughness: f32,      // scalar isotropic fallback / average roughness
    f0: vec3f,
    wetness: f32,
    water_film: f32,
    sheen: vec3f,
    check_open: f32,
    algae: f32,
}

// ---------------------------------------------------------------------------
// Deterministic periodic hashing and value noise helpers
// ---------------------------------------------------------------------------
fn dw_hash2i(c: vec2i, seed: u32) -> u32 {
    let x = bitcast<u32>(c.x);
    let y = bitcast<u32>(c.y);
    return continuum_hash(continuum_hash(x ^ seed) ^ (y * 0x9e3779b1u + 0x85ebca6bu));
}

fn dw_rand_u(k: u32) -> f32 {
    return f32(continuum_hash(k) >> 8u) * (1.0 / 16777216.0);
}

fn dw_val2_periodic(uv: vec2f, period: vec2i, seed: u32) -> f32 {
    let p = uv * vec2f(period);
    let i0 = vec2i(floor(p));
    let f = fract(p);
    let s = f * f * (3.0 - 2.0 * f);
    let p00 = ((i0 % period) + period) % period;
    let p11 = ((i0 + vec2i(1, 1)) % period + period) % period;
    let a = dw_rand_u(dw_hash2i(vec2i(p00.x, p00.y), seed));
    let b = dw_rand_u(dw_hash2i(vec2i(p11.x, p00.y), seed));
    let c = dw_rand_u(dw_hash2i(vec2i(p00.x, p11.y), seed));
    let d = dw_rand_u(dw_hash2i(vec2i(p11.x, p11.y), seed));
    return mix(mix(a, b, s.x), mix(c, d, s.x), s.y);
}

fn dw_val3(p: vec3f, seed: u32) -> f32 {
    let i0 = vec3i(floor(p));
    let f = fract(p);
    let s = f * f * (3.0 - 2.0 * f);
    var acc = 0.0;
    for (var dz = 0; dz <= 1; dz++) {
        let wz = select(1.0 - s.z, s.z, dz == 1);
        for (var dy = 0; dy <= 1; dy++) {
            let wy = select(1.0 - s.y, s.y, dy == 1);
            for (var dx = 0; dx <= 1; dx++) {
                let wx = select(1.0 - s.x, s.x, dx == 1);
                let c = i0 + vec3i(dx, dy, dz);
                let h = continuum_hash(continuum_hash(bitcast<u32>(c.x) ^ seed)
                    ^ continuum_hash(bitcast<u32>(c.y) * 0x27d4eb2du ^ bitcast<u32>(c.z)));
                acc += wx * wy * wz * (f32(h >> 8u) * (1.0 / 16777216.0));
            }
        }
    }
    return acc;
}

fn dw_fbm2_periodic(uv: vec2f, base: vec2i, seed: u32) -> f32 {
    var sum = 0.0;
    var amp = 0.52;
    var freq = base;
    for (var o = 0u; o < 4u; o++) {
        sum += amp * dw_val2_periodic(uv, freq, seed + o * 131u);
        freq *= vec2i(2, 2);
        amp *= 0.48;
    }
    return sum;
}

// ---------------------------------------------------------------------------
// Layer 2 Donor Generator (periodic on [0,1)^2 representing 0.512 x 0.512 m)
// U crosses growth rings / tangential grain; V runs strictly along the fiber.
// ---------------------------------------------------------------------------
struct DriftwoodDonorSample {
    height_m: f32,
    latewood: f32,
    check_groove: f32,
    pigment_res: vec3f,
    fiber_sheen: f32,
    rough4: f32,
}

fn dw_donor_height(uv: vec2f, seed: u32, relief: f32, checks: f32) -> DriftwoodDonorSample {
    // Low-frequency periodic sway simulates natural conifer grain wander (never dead straight lines).
    let ph0 = dw_rand_u(seed + 17u) * DRIFTWOOD_TAU;
    let ph1 = dw_rand_u(seed + 53u) * DRIFTWOOD_TAU;
    let ph2 = dw_rand_u(seed + 97u) * DRIFTWOOD_TAU;
    let sway = 0.032 * sin(DRIFTWOOD_TAU * (uv.y * 1.0) + ph0)
             + 0.016 * sin(DRIFTWOOD_TAU * (uv.y * 2.0) + ph1)
             + 0.011 * (dw_val2_periodic(uv, vec2i(2, 2), seed + 211u) - 0.5);
    let u_flow = uv.x + sway;

    // Stacked conifer latewood ridges: irregular spacing from periodic frequency modulation
    // mimicking variable wet/dry coastal growing seasons (about 16 rings across 0.512 m ~ 32 mm pitch?
    // Actually 28 rings / 0.512 m ~ 18 mm avg ring spacing across cathedral/rift cut timber).
    let ring_mod = 0.42 * sin(DRIFTWOOD_TAU * (u_flow * 2.0) + ph2)
                 + 0.25 * (dw_val2_periodic(vec2f(u_flow, uv.y), vec2i(4, 2), seed + 307u) - 0.5)
                 + 0.14 * sin(DRIFTWOOD_TAU * (u_flow * 5.0 - uv.y * 1.0) + ph0);
    let ring_u = u_flow * 22.0 + ring_mod;
    let rf = fract(ring_u);
    let ri = i32(floor(ring_u));

    // Per-ring variation in latewood width, height, and brightness
    let ring_seed = dw_hash2i(vec2i(((ri % 22) + 22) % 22, 0), seed + 409u);
    let rv = unpack4x8unorm(ring_seed);
    let ridge_center = 0.62 + 0.16 * (rv.x - 0.5);
    let ridge_width = mix(0.18, 0.34, rv.y);

    // Asymmetric conifer profile: gradual rise from soft earlywood trough, crisp weathered step back down
    let d_r = (rf - ridge_center);
    let d_wrap = d_r - round(d_r);
    let lw_left = smoothstep(-ridge_width * 1.35, -0.02, d_wrap);
    let lw_right = 1.0 - smoothstep(0.01, ridge_width * 0.72, d_wrap);
    let latewood = saturate(lw_left * lw_right);

    // Secondary finer intra-ring growth bands (high frequency along U, continuous along V)
    let sub_ring = 0.5 + 0.5 * sin(DRIFTWOOD_TAU * (u_flow * 44.0 + ring_mod * 1.8) + ph1);
    let latewood_profile = pow(latewood, 0.72) * (0.78 + 0.36 * rv.z) * (0.86 + 0.24 * sub_ring);

    // Anisotropic tracheid cellulose fiber bundles (tightly stretched 1:16 along V!)
    let fiber_macro = dw_fbm2_periodic(vec2f(u_flow, uv.y), vec2i(48, 3), seed + 521u);
    let fiber_fine = dw_val2_periodic(vec2f(u_flow, uv.y), vec2i(96, 6), seed + 613u);
    let fibers = (fiber_macro - 0.5) * 0.85 + (fiber_fine - 0.5) * 0.55;

    // Periodic longitudinal desiccation sun-checks (sharp tapered V-grooves following u_flow)
    var check_groove = 0.0;
    var check_lip = 0.0;
    let lanes = 10;
    let u_lane = u_flow * f32(lanes);
    let lane_c = i32(floor(u_lane + 0.5));
    for (var ox = -1; ox <= 1; ox++) {
        let li = lane_c + ox;
        let lw_i = ((li % lanes) + lanes) % lanes;
        let rows = 2;
        let v_row = uv.y * f32(rows);
        let row_c = i32(floor(v_row + 0.5));
        for (var oy = -1; oy <= 1; oy++) {
            let ri2 = row_c + oy;
            let rw_i = ((ri2 % rows) + rows) % rows;
            let h = dw_hash2i(vec2i(lw_i, rw_i), seed + 797u);
            let r = unpack4x8unorm(h);
            // Sparse occurrence controlled by check_density
            if r.x > mix(0.28, 0.76, checks) { continue; }
            let cx = (f32(li) + 0.62 * (r.y - 0.5)) / f32(lanes);
            let cy = (f32(ri2) + 0.50 * (r.z - 0.5)) / f32(rows);
            var du = u_flow - cx;
            du -= round(du);
            var dv = uv.y - cy;
            dv -= round(dv);
            let half_len = mix(0.16, 0.44, r.w);
            let t_len = abs(dv) / half_len;
            if t_len >= 1.0 { continue; }
            // Tapered ends + slight organic crook along the check
            let taper = 1.0 - smoothstep(0.18, 1.0, t_len);
            let crook = 0.0045 * sin(dv * 24.0 + r.y * DRIFTWOOD_TAU);
            let w_chk = mix(0.0042, 0.0115, r.z * r.w) * (0.45 + 0.55 * taper);
            let ax = abs(du - crook) / max(w_chk, 0.0015);
            let groove = taper * exp(-ax * ax * 1.9);
            let lip = taper * exp(-pow((ax - 1.55) / 0.85, 2.0));
            check_groove = max(check_groove, groove);
            check_lip = max(check_lip, lip);
        }
    }

    // Physical relief height in metres: latewood ridges stand ~1.8-3.8 mm proud of eroded earlywood,
    // sun-checks cut down ~3.5-5.5 mm into the wood.
    let h_ridge = 0.0022 * latewood_profile;
    let h_fiber = 0.00055 * fibers * (0.55 + 0.65 * latewood);
    let h_check = -0.0044 * check_groove + 0.00085 * check_lip;
    let h_tot = (h_ridge + h_fiber + h_check) * relief;

    // Linear pigment residual around the driftwood base silver-grey mean.
    // Latewood crowns bleach palest cool silver; eroded earlywood troughs sit slightly warmer taupe;
    // deep sun-checks drop sharply toward cool charcoal-umber crevice shadow (pure material tint, no scene AO).
    let ring_tint = (rv.w - 0.5) * 0.065;
    let silver_lift = (latewood_profile - 0.45) * 0.145 + fibers * 0.068;
    let cool_shift = (latewood_profile - 0.4) * vec3f(-0.012, 0.001, 0.016);
    var res = vec3f(silver_lift + ring_tint) + cool_shift;
    // Slight warm-taupe sub-surface tint exposed inside freshly eroded softwood troughs
    res += (1.0 - latewood) * vec3f(0.018, 0.006, -0.014);
    // Crisp dark split interiors & faintly lifted sun-bleached split lips
    res += check_lip * vec3f(0.042, 0.042, 0.040);
    res = mix(res, vec3f(-0.21, -0.20, -0.19), saturate(check_groove * 1.15));

    // Proud bleached cellulose fibers carry silky directional sheen and slightly lower roughness
    let fiber_sheen = saturate(latewood * 0.72 + 0.28 * fiber_macro) * (1.0 - 0.8 * check_groove);
    let r_base = mix(0.84, 0.58, latewood * 0.75 + 0.25 * saturate(fibers + 0.5));
    let r_chk = mix(r_base, 0.94, saturate(check_groove));

    return DriftwoodDonorSample(
        h_tot,
        latewood,
        check_groove,
        clamp(res, vec3f(-DRIFTWOOD_GAIN), vec3f(DRIFTWOOD_GAIN)),
        fiber_sheen,
        pow(clamp(r_chk, 0.18, 0.98), 4.0)
    );
}

fn driftwood_donor_texel(uv: vec2f, seed: u32, relief: f32, checks: f32) -> ContinuumTexel {
    let eps_u = 1.0 / 512.0;
    let eps_v = 1.0 / 512.0;
    let c = dw_donor_height(uv, seed, relief, checks);
    let h_u0 = dw_donor_height(uv - vec2f(eps_u, 0.0), seed, relief, checks).height_m;
    let h_u1 = dw_donor_height(uv + vec2f(eps_u, 0.0), seed, relief, checks).height_m;
    let h_v0 = dw_donor_height(uv - vec2f(0.0, eps_v), seed, relief, checks).height_m;
    let h_v1 = dw_donor_height(uv + vec2f(0.0, eps_v), seed, relief, checks).height_m;
    let denom = 2.0 * eps_u * DRIFTWOOD_SPAN_M;
    let slope = clamp(vec2f(h_u1 - h_u0, h_v1 - h_v0) / denom, vec2f(-3.8), vec2f(3.8));
    return ContinuumTexel(
        vec4f(c.pigment_res, c.latewood),
        vec4f(slope, c.height_m * 1000.0, c.rough4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.fiber_sheen)
    );
}

// Donor 1: deeply weathered/scuffed coastal driftwood (registered identically to Donor 0!)
// Softened/abraded slightly lower crowns, slightly rougher fuzzy cellulose & darker weathered crevices.
fn driftwood_weathered_donor(intact: ContinuumTexel) -> ContinuumTexel {
    let lw = intact.pigment_phase.a;
    // Slight crown compression + intensified check erosion
    let k = mix(1.16, 0.78, lw);
    let r_old = pow(max(intact.slope_height_r4.w, 1e-6), 0.25);
    let r_worn = clamp(mix(r_old * 1.06, r_old * 1.14, 1.0 - lw), 0.28, 0.98);
    // Slightly warmer/darker weathered umber-grey in troughs, silvered highlight on abraded crests
    let res = clamp(intact.pigment_phase.rgb * 1.08 + mix(vec3f(-0.042, -0.036, -0.040), vec3f(0.012, 0.014, 0.018), lw),
                    vec3f(-DRIFTWOOD_GAIN), vec3f(DRIFTWOOD_GAIN));
    return ContinuumTexel(
        vec4f(res, lw),
        vec4f(intact.slope_height_r4.xy * k, intact.slope_height_r4.z * k, pow(r_worn, 4.0)),
        vec4f(intact.second_mask.xyz * (k * k), intact.second_mask.w * 0.86)
    );
}

// ---------------------------------------------------------------------------
// Layer 1 Macro Field (always live in 3D wood-local metres)
// Models: sparse knot deflection, deep long plank/piling sun-checks,
// UV bleaching on upward faces, tidal wetness & olive-brown algae gradient.
// ---------------------------------------------------------------------------
fn driftwood_macro(
    wood_uv: vec2f,      // metric coords: x = across grain (m), y = along fiber (m)
    p_ws: vec3f,
    ng: vec3f,
    plate_id: u32,
    seed: u32,
    check_density: f32,
    waterline_y: f32,
    wet_scale: f32,
    algae_scale: f32
) -> DriftwoodMacroState {
    let ph = continuum_hash(seed ^ (plate_id * 0x9e3779b1u + 0x7f4a7c15u));
    let pv = unpack4x8unorm(ph);
    let piece_tint = (pv.x - 0.5) * 0.20;

    // Gentle organic longitudinal grain sweep across full board/piling length
    let grain_sweep = 0.018 * sin(wood_uv.y * 1.15 + pv.y * DRIFTWOOD_TAU)
                    + 0.008 * sin(wood_uv.y * 2.85 + pv.z * DRIFTWOOD_TAU);

    // Sparse buried conifer knots (separated generously so planks stay quiet and calm)
    var knot_mask = 0.0;
    var knot_warp = 0.0;
    let k_cell = vec2i(floor(wood_uv / vec2f(0.42, 1.35)));
    for (var ky = -1; ky <= 1; ky++) {
        for (var kx = -1; kx <= 1; kx++) {
            let kc = k_cell + vec2i(kx, ky);
            let kh = dw_hash2i(kc, ph ^ 0x41c64e6du);
            let kr = unpack4x8unorm(kh);
            if kr.x > 0.22 { continue; }
            let center = (vec2f(kc) + vec2f(0.2 + 0.6 * kr.y, 0.2 + 0.6 * kr.z)) * vec2f(0.42, 1.35);
            let dv = wood_uv - center;
            let rx = mix(0.024, 0.048, kr.w);
            let ry = rx * mix(2.2, 3.6, kr.y);
            let el = vec2f(dv.x / rx, dv.y / ry);
            let r2 = dot(el, el);
            if r2 < 9.0 {
                // Grain flows smoothly around the knot eye without pinching or bullseyes
                let r = sqrt(r2 + 0.12);
                knot_warp += sign(dv.x + 1e-4) * rx * 0.62 * exp(-r2 * 0.42) * (1.0 - exp(-r * 1.8));
                knot_mask = max(knot_mask, exp(-r2 * 1.35));
            }
        }
    }

    let u_flow = wood_uv.x + grain_sweep + knot_warp;

    // Master macro longitudinal sun-checks (0.3 m to 2.2 m long, crisp and deeply split!)
    var d_check_m = 1.0;
    var check_open = 0.0;
    var check_lip = 0.0;
    let lane_pitch = 0.095;
    let row_pitch = 1.45;
    let base_lane = i32(floor(u_flow / lane_pitch + 0.5));
    let base_row = i32(floor(wood_uv.y / row_pitch + 0.5));
    for (var lx = -1; lx <= 1; lx++) {
        for (var ry = -1; ry <= 1; ry++) {
            let cell = vec2i(base_lane + lx, base_row + ry);
            let ch = dw_hash2i(cell, ph ^ 0xa511e9b3u);
            let cr = unpack4x8unorm(ch);
            if cr.x > mix(0.18, 0.72, check_density) { continue; }
            let cx = (f32(cell.x) + 0.64 * (cr.y - 0.5)) * lane_pitch;
            let cy = (f32(cell.y) + 0.55 * (cr.z - 0.5)) * row_pitch;
            let half_len = mix(0.22, 0.85, cr.w);
            let t = abs(wood_uv.y - cy) / half_len;
            if t >= 1.0 { continue; }
            let crook = 0.005 * sin(wood_uv.y * 5.2 + cr.y * DRIFTWOOD_TAU);
            let dx = abs(u_flow - cx - crook);
            d_check_m = min(d_check_m, dx);
            let taper = 1.0 - smoothstep(0.15, 1.0, t);
            let w_m = mix(0.0022, 0.0068, cr.w * cr.y) * (0.35 + 0.65 * taper);
            let core = taper * exp(-pow(dx / w_m, 2.0) * 1.4);
            let lip = taper * exp(-pow((dx - w_m * 2.1) / (w_m * 1.6), 2.0));
            check_open = max(check_open, core);
            check_lip = max(check_lip, lip);
        }
    }

    // Large-scale salt/UV weathering mottle (subtle! quiet faces breathe cleanly)
    let broad_mottle = dw_val3(p_ws * vec3f(1.2, 0.9, 1.2), seed + 907u);
    let bleach_mask = saturate(
        smoothstep(-0.15, 0.78, ng.y) * 0.78
        + 0.22 * smoothstep(0.30, 0.75, broad_mottle)
        + 0.14 * (pv.w - 0.5)
    );
    let wear_mask = saturate(0.28 + 0.44 * broad_mottle + 0.28 * (1.0 - bleach_mask) + 0.35 * check_lip);

    // Tidal waterline wetness & capillary wicking (pilings dark wet & mossy low; deck slightly damp in lows)
    let h_above = p_ws.y - waterline_y;
    let wave_n = 0.08 * (dw_val3(p_ws * vec3f(2.4, 1.2, 2.4), seed + 1231u) - 0.5);
    let wick = 0.06 * check_open;
    let tide_wet = (1.0 - smoothstep(0.12, 0.92, h_above + wave_n - wick));
    // Dampness lingers slightly in crevices & sheltered faces even on the pier deck
    let dew_damp = smoothstep(0.46, 0.86, dw_val3(p_ws * vec3f(0.85, 1.6, 0.85), seed + 1453u)) * 0.22
                 + 0.24 * check_open * smoothstep(1.3, 0.2, h_above);
    let wet_mask = saturate(max(tide_wet, dew_damp) * wet_scale);

    // Damp olive-brown intertidal algae clings between waterline and ~0.68 m, strongest in grain troughs & shade
    let algae_band = (1.0 - smoothstep(0.18, 0.82, h_above + wave_n * 1.4))
                   * smoothstep(-0.35, 0.15, h_above + 0.12);
    let algae_patch = smoothstep(0.26, 0.76, dw_val3(p_ws * vec3f(3.8, 2.6, 3.8), seed + 1709u));
    let algae_mask = saturate(algae_band * (0.48 + 0.52 * algae_patch) * (0.65 + 0.35 * (1.0 - max(ng.y, 0.0))) * algae_scale);

    // Crisp glossy water film right near the tidal splash zone
    let water_film = saturate((1.0 - smoothstep(0.02, 0.58, h_above + wave_n)) * wet_scale);

    return DriftwoodMacroState(
        d_check_m, check_open, check_lip,
        grain_sweep + knot_warp,
        u_flow * 22.0,
        bleach_mask, wear_mask,
        wet_mask, algae_mask, water_film,
        knot_mask, piece_tint, plate_id
    );
}

// ---------------------------------------------------------------------------
// Complete 3-Scale Evaluator
// wood_uv: metric coordinates (x = across grain m, y = along fiber m)
// t_across / t_along: orthonormal world-space basis lying in the wood surface plane
// ---------------------------------------------------------------------------
fn continuum_driftwood_surface(
    wood_uv: vec2f,
    p_ws: vec3f,
    ng: vec3f,
    t_across: vec3f,
    t_along: vec3f,
    fp: MaterialFootprint,
    plate_id: u32,
    controls: vec4f,   // (seed, grain_relief, check_density, wetness)
    extra: vec4f,      // (algae_tint, 0, 0, 0)
    waterline_y: f32,
    paint_wear_mask: f32,     // 0 bare silver driftwood, 1 weathered hull paint remnant
    paint_col_linear: vec3f
) -> DriftwoodSurface {
    let seed = u32(controls.x);
    let relief = controls.y;
    let checks = controls.z;
    let wet_scale = controls.w;
    let algae_scale = extra.x;

    let mac = driftwood_macro(wood_uv, p_ws, ng, plate_id, seed, checks, waterline_y, wet_scale, algae_scale);

    // Sample prebaked 2x256^2 linear-moment pyramid along the wood fiber chart.
    // allow_rotate = false is mandatory for directional wood grain!
    let u_flow = wood_uv.x + mac.grain_warp_u;
    let chart_uv = vec2f(u_flow, wood_uv.y) / DRIFTWOOD_SPAN_M;

    let dx_u = dot(fp.dx_m, t_across);
    let dx_v = dot(fp.dx_m, t_along);
    let dy_u = dot(fp.dy_m, t_across);
    let dy_v = dot(fp.dy_m, t_along);
    let tex_px = continuum_major_axis(
        dx_u * dx_u + dx_v * dx_v,
        dx_u * dy_u + dx_v * dy_v,
        dy_u * dy_u + dy_v * dy_v
    ) / DRIFTWOOD_PITCH_M;
    let lod = clamp(log2(max(1.0, tex_px)), 0.0, 8.0);

    var tex: ContinuumTexel;
    if lod >= 7.99 {
        tex = continuum_mix(
            continuum_unpack_texel(continuum_load(continuum_level_offset(0u, 8u)), DRIFTWOOD_GAIN),
            continuum_unpack_texel(continuum_load(continuum_level_offset(1u, 8u)), DRIFTWOOD_GAIN),
            mac.wear_mask
        );
    } else {
        let t0 = continuum_sample_meso_tri(0u, chart_uv, lod, DRIFTWOOD_GAIN, seed, plate_id, false);
        let t1 = continuum_sample_meso_tri(1u, chart_uv, lod, DRIFTWOOD_GAIN, seed, plate_id, false);
        tex = continuum_mix(t0, t1, mac.wear_mask);
    }

    let mom = continuum_reconstruct_moments(tex);
    let lw = tex.pigment_phase.a;
    let sheen_mask = tex.second_mask.w;

    // Layer 3: Band-gated analytic micro cellulose fibrils + crisp macro sun-check lip relief
    var micro_slope = vec2f(0.0);
    var micro_tint = 0.0;
    var micro_loss = 0.0;

    // Longitudinal micro-fibrils: ~110 cycles/m across U (~9 mm down to 1.5 mm), elongated 1:14 along V
    let f_fib1 = 135.0;
    let f_fib2 = 310.0;
    let g1 = continuum_band_gain(fp.min_axis_m, f_fib1, f_fib1 * 1.4);
    let g2 = continuum_band_gain(fp.min_axis_m, f_fib2, f_fib2 * 1.3);
    if g1 > 0.0 || g2 > 0.0 {
        let ph_f = f32(plate_id) * 1.73 + f32(seed & 255u) * 0.19;
        let q1 = DRIFTWOOD_TAU * (u_flow * f_fib1 + 0.16 * sin(wood_uv.y * 11.0 + ph_f));
        let q2 = DRIFTWOOD_TAU * (u_flow * f_fib2 + 0.12 * cos(wood_uv.y * 23.0 - ph_f));
        let a1 = 0.19 * relief * (0.6 + 0.6 * lw);
        let a2 = 0.14 * relief * (0.5 + 0.7 * lw);
        micro_slope.x += g1 * a1 * cos(q1) + g2 * a2 * cos(q2);
        micro_slope.y += g1 * a1 * 0.06 * sin(q1) + g2 * a2 * 0.06 * sin(q2);
        micro_tint += g1 * 0.055 * sin(q1) + g2 * 0.036 * sin(q2);
        // Rejected variance from sub-pixel fibrils
        micro_loss += 0.5 * (a1 * a1 * (1.0 - g1 * g1) + a2 * a2 * (1.0 - g2 * g2));
    } else {
        let a1 = 0.19 * relief;
        let a2 = 0.14 * relief;
        micro_loss += 0.5 * (a1 * a1 + a2 * a2);
    }

    // Macro sun-check geometric bevel slope (aligned causally to mac.check_open!)
    if mac.check_open > 0.005 || mac.check_lip > 0.005 {
        let d_eps = 0.0018;
        let sgn = select(-1.0, 1.0, fract(u_flow * 10.526 + 0.5) > 0.5);
        micro_slope.x += sgn * mac.check_open * 1.15 * relief;
        micro_slope.x -= sgn * mac.check_lip * 0.38 * relief;
    }

    // Also add crisp fine chatter inside deep split walls when pixel resolves < 4 mm
    if continuum_band_active(fp.min_axis_m, 180.0) && mac.check_open > 0.05 {
        let chatter = sin(wood_uv.y * 190.0 + u_flow * 60.0) * 0.28 * mac.check_open;
        micro_slope.y += chatter;
    }

    // Compose wood-frame normal and push into world space along (t_across, t_along, ng)
    let total_slope = clamp(mom.mu + micro_slope, vec2f(-2.6), vec2f(2.6));
    let n_ws = normalize(ng - t_across * total_slope.x - t_along * total_slope.y);
    // Project fiber tangent strictly onto the final perturbed shading normal plane
    let fiber_tan = normalize(t_along - n_ws * dot(t_along, n_ws));

    // Base physical linear albedo:
    // Sheltered driftwood: warm grey-taupe (0.145, 0.128, 0.106)
    // Sun-bleached silver cellulose: cool pale ash-silver (0.315, 0.312, 0.302)
    let warm_drift = vec3f(0.145, 0.126, 0.104);
    let silver_drift = vec3f(0.320, 0.316, 0.304);
    let base_albedo = mix(warm_drift, silver_drift, mac.bleach_mask) * (1.0 + mac.piece_tint);

    // Combine pyramid pigment residual + micro cellulose striations + knot darkening + macro check crevice
    var albedo = max(vec3f(0.014), base_albedo + tex.pigment_phase.rgb * (0.95 + 0.35 * mac.bleach_mask) + micro_tint * vec3f(1.0, 0.99, 0.96));
    // Sparse buried knot: darker resinous amber-umber eye
    albedo = mix(albedo, vec3f(0.068, 0.052, 0.036), mac.knot_mask * 0.72);
    // Raised check lip catches slightly brighter bleached grey fiber; split core plunges to dark dry umber-charcoal
    albedo = mix(albedo, silver_drift * 1.18, saturate(mac.check_lip * 0.48));
    albedo = mix(albedo, vec3f(0.022, 0.020, 0.018), saturate(mac.check_open * 0.92));

    // Optional peeling weathered boat paint layer (reveals bare silver driftwood along raised ridges & checks!)
    if paint_wear_mask > 0.001 {
        let chip = smoothstep(0.28, 0.72, lw * 0.8 + mac.check_open * 0.9 + mac.check_lip * 0.65 - 0.15);
        let paint_cov = saturate(paint_wear_mask * (1.0 - 0.78 * chip));
        albedo = mix(albedo, paint_col_linear * (0.85 + 0.25 * tex.pigment_phase.rgb.x), paint_cov);
    }

    // Tidal olive-brown algae colonization (clings to damp lower pilings and waterlogged crevices)
    let algae_col = mix(vec3f(0.052, 0.064, 0.028), vec3f(0.088, 0.098, 0.042), lw * 0.6 + 0.2);
    let algae_cov = saturate(mac.algae_mask * (0.68 + 0.32 * (1.0 - lw) + 0.25 * mac.check_open));
    albedo = mix(albedo, algae_col, algae_cov * 0.82);

    // Physical water absorption darkening inside wet wood pores (internal total reflection!)
    let dark_wet = mix(vec3f(1.0), vec3f(0.32, 0.34, 0.30), mac.wet_mask * (0.72 + 0.28 * (1.0 - mac.bleach_mask * 0.3)));
    albedo *= dark_wet;

    // Single-ledger effective roughness (never double-count!)
    let r_dry = clamp(continuum_fold_residual_variance(mom.r_eff, micro_loss), 0.26, 0.96);
    let r_wet = mix(r_dry, mix(0.22, 0.42, mac.algae_mask * 0.6 + mac.check_open * 0.4), mac.water_film * 0.85);
    let r_eff = clamp(mix(r_dry, r_wet, mac.wet_mask * 0.78), 0.18, 0.97);

    // Anisotropic roughness aligned to wood fibers:
    // Tighter across the longitudinal fiber bundles, broader along them for authentic silky driftwood sheen.
    let aniso_strength = mix(0.32, 0.14, mac.water_film);
    let rough_along = clamp(r_eff * (1.0 + aniso_strength * 0.48), 0.16, 0.98);
    let rough_across = clamp(r_eff * (1.0 - aniso_strength * 0.62), 0.14, 0.96);

    // Dielectric F0: dry cellulose 0.036, wet water-film coated wood 0.022 -> blended cleanly
    let f0 = mix(vec3f(0.036), vec3f(0.024), mac.water_film);
    // Cool silvery directional fiber sheen on dry sun-bleached proud ridges
    let sheen = mix(vec3f(0.04, 0.04, 0.038), vec3f(0.115, 0.118, 0.122), mac.bleach_mask)
              * sheen_mask * (1.0 - mac.wet_mask * 0.82) * (1.0 - mac.check_open);

    return DriftwoodSurface(
        saturate(albedo), n_ws, fiber_tan,
        rough_along, rough_across, r_eff,
        f0, mac.wet_mask, mac.water_film, sheen,
        mac.check_open, algae_cov
    );
}

// ---------------------------------------------------------------------------
// Direct Anisotropic Dielectric PBR BRDF (with fast isotropic far-hit path)
// ---------------------------------------------------------------------------
fn driftwood_aniso_ggx(v: vec3f, l: vec3f, n: vec3f, t_along: vec3f, ax: f32, ay: f32, f0: vec3f) -> vec3f {
    let ndv = dot(n, v);
    let ndl = dot(n, l);
    if min(ndv, ndl) <= 1e-4 { return vec3f(0.0); }
    let b = normalize(cross(n, t_along));
    let h = normalize(v + l);
    let ndh = max(dot(n, h), 0.0);
    let hdt = dot(h, t_along);
    let hdb = dot(h, b);
    let vdh = saturate(dot(v, h));

    let denom = (hdt * hdt) / (ax * ax) + (hdb * hdb) / (ay * ay) + ndh * ndh;
    let d_aniso = 1.0 / (3.14159265359 * ax * ay * max(denom * denom, 1e-6));

    // Correlated Smith anisotropic masking-shadowing
    let v_t = dot(v, t_along) * ax;
    let v_b = dot(v, b) * ay;
    let l_t = dot(l, t_along) * ax;
    let l_b = dot(l, b) * ay;
    let gv = ndl * length(vec3f(v_t, v_b, ndv));
    let gl = ndv * length(vec3f(l_t, l_b, ndl));
    let vis = 0.5 / max(gv + gl, 1e-5);

    let fres = mix(f0, vec3f(1.0), pow(1.0 - vdh, 5.0));
    return fres * (d_aniso * vis);
}

fn continuum_driftwood_eval_brdf(
    s: DriftwoodSurface,
    v: vec3f,
    l: vec3f,
    fp_min_axis_m: f32
) -> vec3f {
    let ndv = dot(s.normal, v);
    let ndl = dot(s.normal, l);
    if min(ndv, ndl) <= 1e-4 { return vec3f(0.0); }

    // Fast far-hit path avoids anisotropic evaluation when sub-pixel fibers are fully filtered.
    if fp_min_axis_m >= 0.045 {
        let frame = continuum_surface_frame(s.normal);
        let lv = vec3f(dot(v, frame[0]), dot(v, frame[1]), ndv);
        let ll = vec3f(dot(l, frame[0]), dot(l, frame[1]), ndl);
        return continuum_fast_far_brdf(lv, ll, s.albedo, s.roughness, s.f0);
    }

    let ax = max(0.04, s.rough_along * s.rough_along);
    let ay = max(0.03, s.rough_across * s.rough_across);
    let diff = s.albedo * (vec3f(1.0) - s.f0) * (1.0 / 3.14159265359);
    let spec = driftwood_aniso_ggx(v, l, s.normal, s.fiber_tangent, ax, ay, s.f0);

    // Subtle grazing cellulose fiber sheen on dry bleached ridges
    let h = normalize(v + l);
    let vdh = saturate(dot(v, h));
    let sheen_term = s.sheen * pow(1.0 - ndv, 3.2) * (0.35 + 0.65 * vdh) * 0.45;

    // Optional wet intertidal water-film clearcoat lobe on soaked lower pilings & tidal splash wood
    var coat = vec3f(0.0);
    if s.water_film > 0.02 {
        let a_c = 0.085;
        let ndh = max(dot(s.normal, h), 0.0);
        let d_c = (a_c * a_c) / (3.14159265359 * pow(ndh * ndh * (a_c * a_c - 1.0) + 1.0, 2.0));
        let f_c = (0.02 + 0.98 * pow(1.0 - vdh, 5.0)) * s.water_film * 0.85;
        let g_c = 0.25 / max(ndv * ndl + 0.06, 0.08);
        coat = vec3f(f_c * d_c * g_c);
    }

    return diff + spec + sheen_term + coat;
}
