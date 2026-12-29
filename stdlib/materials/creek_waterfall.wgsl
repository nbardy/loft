// Unified creek, waterfall, impact-ring, two-age foam, and caustic optics.
// Pure deterministic WGSL (zero holes, zero screen-space derivatives) distilled
// from Ravine M7-M14 & M17-M18 physics so geometry, bank wetness, reflections,
// foam, and underwater caustics share one coherent water surface.

const CW_PI: f32 = 3.14159265;
const CW_TAU: f32 = 6.28318531;
const CW_G: f32 = 9.81;
const CW_TENSION_OVER_RHO: f32 = 7.25e-5; // sigma / rho = 0.0725 / 1000 m^3/s^2
const CW_VISCOSITY: f32 = 2.7e-6;         // effective capillary damping m^2/s
const CW_ETA_AIR_TO_WATER: f32 = 0.75019; // 1.0 / 1.333

fn cw_sat(x: f32) -> f32 {
    return clamp(x, 0.0, 1.0);
}

fn cw_hash2(p: vec2f) -> vec2f {
    let q = fract(vec3f(p.x, p.y, p.x) * vec3f(0.1031, 0.11369, 0.13787));
    let r = q + vec3f(dot(q, q.yzx + vec3f(19.19)));
    return fract(vec2f((r.x + r.y) * r.z, (r.x + r.z) * r.y));
}

fn cw_value_noise2(p: vec2f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = cw_hash2(i).x;
    let b = cw_hash2(i + vec2f(1.0, 0.0)).x;
    let c = cw_hash2(i + vec2f(0.0, 1.0)).x;
    let d = cw_hash2(i + vec2f(1.0, 1.0)).x;
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn cw_fbm2(p: vec2f) -> f32 {
    var s = 0.0;
    var a = 0.52;
    var q = p;
    for (var i = 0; i < 4; i++) {
        s += a * cw_value_noise2(q);
        q = vec2f(q.x * 1.62 - q.y * 1.18, q.x * 1.18 + q.y * 1.62) + vec2f(7.31, -4.19);
        a *= 0.5;
    }
    return s;
}

// Bidirectional dielectric Fresnel for water (n = 1.333).
// mu >= 0: incident from air into water; mu < 0: underwater ray with exact TIR.
fn cw_fresnel(mu: f32) -> f32 {
    let eta = select(1.333, CW_ETA_AIR_TO_WATER, mu >= 0.0);
    let c = clamp(abs(mu), 0.0, 1.0);
    let st2 = eta * eta * (1.0 - c * c);
    if (st2 >= 1.0) {
        return 1.0;
    }
    let ct = sqrt(1.0 - st2);
    let rs = (eta * c - ct) / max(eta * c + ct, 1e-6);
    let rp = (c - eta * ct) / max(c + eta * ct, 1e-6);
    return 0.5 * (rs * rs + rp * rp);
}

// Spectral linear-RGB absorption (m^-1): interpolates smoothly between
// warm clear olive-amber PNW creek (emerald_tint = 0) and deep forest-jade pool (1).
// Higher blue absorption removes cool milky-slate cast for rich dark olive-emerald water.
fn cw_absorption(emerald_tint: f32) -> vec3f {
    let creek = vec3f(0.62, 0.92, 1.95);
    let emerald = vec3f(1.95, 0.62, 1.05);
    return mix(creek, emerald, cw_sat(emerald_tint));
}

// Cellular foam perforation pattern (connected raft with clear round windows).
fn cw_foam_cells(p: vec2f) -> vec2f {
    let k = floor(p);
    var d1 = 1e3;
    var d2 = 1e3;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let cell = k + vec2f(f32(i), f32(j));
            let h = cw_hash2(cell);
            let v = p - cell - vec2f(0.5) - 0.52 * (h - vec2f(0.5));
            let d = dot(v, v);
            if (d < d1) {
                d2 = d1;
                d1 = d;
            } else if (d < d2) {
                d2 = d;
            }
        }
    }
    return vec2f(sqrt(d1), sqrt(d2));
}

// Unified wave + obstacle-wake + capillary ripple surface with distance &
// grazing-angle footprint filtering (distilled from Ravine gpu8.wgsl:675-714).
// Returns vec4f(height_m, dhd_x, dhd_z, foam_seed) with exact analytical slopes
// so mid-pool water stays silky & glassy with zero grazing glitter stipple.
fn cw_water_surface_filtered(
    xz: vec2f,
    t: f32,
    flow_dir: vec2f,
    flow_speed: f32,
    obstacle_wake: f32,
    plunge_pos: vec2f,
    cam_dist: f32,
    ndotv: f32
) -> vec4f {
    let flen = length(flow_dir);
    let fdir = select(vec2f(0.0, -1.0), flow_dir / max(flen, 1e-6), flen > 1e-6);
    let fside = vec2f(-fdir.y, fdir.x);
    let spd = max(0.0, flow_speed);
    let drift = fdir * (0.08 + 0.28 * spd);

    let delta = xz - plunge_pos;
    let r2 = dot(delta, delta);
    let r = sqrt(r2 + 1e-6);
    let rdir = delta / r;

    // Anisotropic grazing pixel footprint cone (damps true subpixel aliasing without flattening ripples).
    let dist_m = max(0.0, cam_dist);
    let cone = dist_m * (0.92 / 720.0);
    let graze = 1.0 + 0.28 / max(abs(ndotv), 0.18);
    let foot = cone * graze;

    // Spatial agitation: lively organic undulation everywhere, stronger near plunge & boulder wakes.
    let plunge_ag = exp(-r * 0.42);
    let wake_ag = smoothstep(0.002, 0.022, abs(obstacle_wake));
    let breeze_patch = 0.52 + 0.48 * cw_value_noise2(xz * 0.55 - drift * t * 0.40);
    let agitation = (0.42 + 0.62 * plunge_ag + 0.75 * wake_ag + 0.30 * cw_sat(spd * 0.65)) * breeze_patch;

    // Strong multi-scale organic phase warp breaks regular upstream horizontal stripes.
    let w_n1 = cw_value_noise2(xz * 0.46 + vec2f(0.08, -0.11) * t);
    let w_n2 = cw_value_noise2(xz * 0.92 + vec2f(-0.13, 0.09) * t + vec2f(4.7, 9.1));
    let phase_warp = (w_n1 - 0.5) * 2.5 + (w_n2 - 0.5) * 1.4;

    var h = 0.0;
    var dh = vec2f(0.0);

    // 1. Multi-directional oblique current-advected cross-wavelets (30, -42, 71, -18 deg).
    // Wavelengths 0.45-1.6 m stay crisp and undulating across the full pool/creek without striping.
    let d0 = fdir * 0.8660 + fside * 0.5000;   // +30 deg
    let d1 = fdir * 0.7431 + fside * (-0.6691); // -42 deg
    let d2 = fdir * 0.3256 + fside * 0.9455;   // +71 deg
    let d3 = fdir * 0.9511 + fside * (-0.3090); // -18 deg

    let k0 = d0 * 4.4;
    let k1 = d1 * 6.8;
    let k2 = d2 * 9.6;
    let k3 = d3 * 13.8;

    let ph0 = dot(xz, k0) - (5.8 + dot(k0, drift)) * t + phase_warp * 0.95;
    let ph1 = dot(xz, k1) - (8.1 + dot(k1, drift)) * t - phase_warp * 0.85 + 1.3;
    let ph2 = dot(xz, k2) - (10.6 + dot(k2, drift)) * t + phase_warp * 0.75 + 2.5;
    let ph3 = dot(xz, k3) - (13.4 + dot(k3, drift)) * t - phase_warp * 0.65 + 0.8;

    let swell_gain = (0.58 + 0.42 * cw_sat(spd * 0.65)) * (0.58 + 0.42 * agitation);
    let a0 = 0.0046 * swell_gain * smoothstep(5.5, 1.4, length(k0) * foot);
    let a1 = 0.0034 * swell_gain * smoothstep(5.2, 1.3, length(k1) * foot);
    let a2 = 0.0024 * swell_gain * smoothstep(4.8, 1.2, length(k2) * foot);
    let a3 = 0.0015 * swell_gain * smoothstep(4.4, 1.1, length(k3) * foot);

    h += a0 * sin(ph0) + a1 * sin(ph1) + a2 * sin(ph2) + a3 * sin(ph3);
    dh += k0 * (a0 * cos(ph0)) + k1 * (a1 * cos(ph1))
        + k2 * (a2 * cos(ph2)) + k3 * (a3 * cos(ph3));

    // 2. Dispersive capillary-gravity cross-ripples (8 golden-angle modes, smooth grazing cutoff).
    let cap_amp_scale = agitation * 0.62;
    for (var i = 0; i < 8; i++) {
        let fi = f32(i);
        let k = 15.0 * exp2(0.28 * fi);
        let resolved = smoothstep(3.6, 0.85, k * foot);
        if (resolved > 1e-4) {
            let ang = fi * 2.39996 + 0.42 * sin(fi * 3.17) + 0.45;
            let kd = vec2f(cos(ang), sin(ang));
            let omega = sqrt(CW_G * k + CW_TENSION_OVER_RHO * k * k * k);
            let phase = k * dot(xz, kd) + fi * 2.347 + phase_warp * 0.55
                + t * (k * dot(kd, drift) - omega);
            let slope_amp = (0.0145 - 0.00095 * fi) * cap_amp_scale * resolved;
            let h_amp = slope_amp / k;
            h += h_amp * cos(phase);
            dh += kd * (-slope_amp * sin(phase));
        }
    }

    // 3. Concentric radial plunge-pool waves (angularly broken up so no rigid horizontal bars).
    let plunge_env = exp(-r * 0.54) * smoothstep(6.8, 4.0, r);
    let az_break = 0.68 + 0.32 * sin(3.0 * atan2(delta.y, delta.x) + phase_warp * 0.9);
    let p_res1 = smoothstep(4.8, 1.0, 12.5 * foot);
    let p_res2 = smoothstep(5.0, 1.1, 7.8 * foot);
    let pw1 = 12.5 * r - 9.8 * t + phase_warp * 0.70;
    let pw2 = 7.8 * r - 7.4 * t + 1.3 - phase_warp * 0.55;
    let p_wave = (0.0110 * p_res1 * sin(pw1) + 0.0072 * p_res2 * sin(pw2)) * az_break;
    let dp_wave_dr = (0.0110 * p_res1 * 12.5 * cos(pw1) + 0.0072 * p_res2 * 7.8 * cos(pw2)) * az_break;
    // Core depression inside impact collar + raised return rim (Ravine M9.surge).
    let core_dep = -0.020 * exp(-r2 * 2.8) + 0.012 * exp(-pow(r - 0.62, 2.0) * 5.2);
    let dcore_dr = 0.020 * 5.6 * r * exp(-r2 * 2.8)
                 - 0.012 * 10.4 * (r - 0.62) * exp(-pow(r - 0.62, 2.0) * 5.2);
    h += plunge_env * p_wave + core_dep;
    dh += rdir * (plunge_env * (dp_wave_dr - 0.54 * p_wave) + dcore_dr);

    // 4. Coupled obstacle wake elevation & foam seeding (shared by stone wetness).
    let wake_h = obstacle_wake;
    h += wake_h;

    let slope_mag = length(dh);
    let plunge_foam = exp(-r2 * 1.25) * 0.88 + 0.36 * exp(-pow(r - 0.70, 2.0) * 3.8);
    let wake_foam = smoothstep(0.004, 0.026, abs(wake_h)) * (0.48 + 0.45 * cw_sat(spd));
    let crest_foam = smoothstep(0.09, 0.28, slope_mag) * (0.18 + 0.32 * cw_sat(spd));
    let foam_seed = cw_sat(plunge_foam + wake_foam + crest_foam);

    return vec4f(h, dh.x, dh.y, foam_seed);
}

// Backward-compatible unfiltered/moderate-footprint wrapper for geometry & bank wetness.
fn cw_water_surface(
    xz: vec2f,
    t: f32,
    flow_dir: vec2f,
    flow_speed: f32,
    obstacle_wake: f32,
    plunge_pos: vec2f
) -> vec4f {
    return cw_water_surface_filtered(xz, t, flow_dir, flow_speed, obstacle_wake, plunge_pos, 4.5, 0.45);
}

// Analytic damped gravity-capillary impact ring response distilled from Ravine's
// 192-mode inverse Hankel dispersion integral (gpu17.wgsl).
// Returns vec2f(dh_m, dr_dh) scaled by incident drop momentum (radius^3 * speed).
fn cw_impact_ring(r_m: f32, age_s: f32, radius_m: f32, speed_ms: f32) -> vec2f {
    if (age_s <= 1e-4 || radius_m <= 1e-5 || speed_ms <= 1e-4 || r_m > 1.8) {
        return vec2f(0.0);
    }
    let r = max(r_m, 0.0);
    let sigma = max(0.0034, 0.0022 + 0.85 * radius_m);
    // Reference impulse scaling: (r / 2mm)^3 * (v / 3 m/s), matching Ravine M18.
    let impulse = pow(radius_m / 0.002, 3.0) * (speed_ms / 3.0);
    let spread = 1.0 / sqrt(1.0 + (r / max(sigma, 0.003)) * 1.4);

    // 12-band quadrature over k in [14, 420] m^-1 covering gravity + capillary precursors.
    let k_min = 14.0;
    let k_max = 420.0;
    let dk = (k_max - k_min) / 12.0;

    var dh = 0.0;
    var dr = 0.0;
    for (var i = 0; i < 12; i++) {
        let k = k_min + (f32(i) + 0.5) * dk;
        let omega = sqrt(k * (CW_G + CW_TENSION_OVER_RHO * k * k));
        let cg = (CW_G + 3.0 * CW_TENSION_OVER_RHO * k * k) / (2.0 * omega);
        let decay = exp(-k * k * (0.5 * sigma * sigma + 2.0 * CW_VISCOSITY * age_s));
        // Envelope concentrates each mode near its radial group packet r ~ cg * t.
        let packet_w = max(0.018, 0.35 * cg * age_s + 2.5 * sigma);
        let dr_pkt = r - cg * age_s;
        let env = exp(-0.5 * (dr_pkt * dr_pkt) / (packet_w * packet_w));
        let denv_dr = -(dr_pkt / (packet_w * packet_w)) * env;

        // Smooth asymptotic J_0(kr) and d/dr J_0(kr) = -k J_1(kr).
        let kr = k * r;
        let inv_root = inverseSqrt(1.0 + 0.5 * CW_PI * kr);
        let phase = kr - 0.78539816 * smoothstep(0.0, 2.5, kr);
        let j0 = cos(phase) * inv_root;
        let dj0_dr = -k * sin(phase) * inv_root - 0.25 * CW_PI * k * j0 * inv_root * inv_root;

        let temporal = k * k * decay * sin(omega * age_s) / omega;
        let w = temporal * dk;
        dh += w * env * j0;
        dr += w * (env * dj0_dr + denv_dr * j0);
    }

    let gain = -2.2e-7 * impulse * spread * exp(-0.65 * age_s);
    return vec2f(dh * gain, dr * gain);
}

// Two-age whitewater foam shading (Ravine M9.carryFoam / M9.riffles).
// Delicate translucent lacy filigree for aged foam; soft highlight-compressed
// bubbly whitewater reserved for active plunge/riffle impacts (zero clipped blobs).
fn cw_foam_shade(
    total_cover: f32,
    young_white: f32,
    light_rgb: vec3f,
    sky_rgb: vec3f,
    sun_dir: vec3f,
    N: vec3f
) -> vec4f {
    let cover = cw_sat(total_cover);
    let young = min(cover, cw_sat(young_white));
    let old = cw_sat(cover - young);

    let ndl = max(0.0, dot(N, normalize(sun_dir)));
    let wrap_ndl = cw_sat((dot(N, normalize(sun_dir)) + 0.45) / 1.45);
    let sky_w = 0.50 + 0.50 * cw_sat(N.y);

    // Young aerated foam: soft natural bubbly whitewater; aged foam: delicate water-tinted filigree.
    let young_albedo = vec3f(0.86, 0.90, 0.92);
    let old_albedo = vec3f(0.46, 0.62, 0.60);

    let direct_young = light_rgb * (0.38 * ndl + 0.42 * wrap_ndl);
    let direct_old = light_rgb * (0.28 * ndl + 0.35 * wrap_ndl);
    let ambient = sky_rgb * sky_w;

    let raw_young = young_albedo * (direct_young + ambient * 0.78);
    let raw_old = old_albedo * (direct_old * 0.72 + ambient * 0.72);
    // Gentle soft highlight roll-off prevents flat clipped white blobs under direct sun.
    let col_young = raw_young / (vec3f(1.0) + raw_young * 0.38);
    let col_old = raw_old / (vec3f(1.0) + raw_old * 0.25);

    let alpha_young = 0.84 * pow(smoothstep(0.16, 0.88, young), 1.25);
    let alpha_old = 0.36 * pow(smoothstep(0.10, 0.86, old), 1.15);
    let alpha = cw_sat(alpha_young + alpha_old * (1.0 - alpha_young));
    let mix_y = alpha_young / max(alpha, 1e-4);
    let rgb = mix(col_old, col_young, cw_sat(mix_y));

    return vec4f(rgb, alpha);
}

// Smooth, continuous connected refractive caustic light webs on the submerged bed.
// Uses lower-frequency (0.55x) connected cellular filaments + gentle Snell-sheared Hessian
// so beds show continuous undulating sunlight ribbons with ZERO isolated sparkle dots.
fn cw_caustic_pattern(bed_xz: vec2f, depth_m: f32, sun_dir: vec3f, t: f32) -> f32 {
    let h = max(0.0, depth_m);
    if (h <= 0.012) {
        return 1.0;
    }
    let L = normalize(sun_dir);
    let refr = refract(-L, vec3f(0.0, 1.0, 0.0), CW_ETA_AIR_TO_WATER);
    let drift = refr.xz / max(-refr.y, 0.25);
    let st_raw = bed_xz - drift * h;

    // Gentle organic current-advected domain warp for natural curved light ribbons.
    let wx = cw_value_noise2(st_raw * 0.72 + vec2f(0.14, -0.18) * t) - 0.5;
    let wz = cw_value_noise2(st_raw * 0.72 + vec2f(-0.11, 0.16) * t + vec2f(5.3, 2.7)) - 0.5;
    let st = st_raw + vec2f(wx, wz) * 0.28;

    // Layer A: Broad low-frequency Snell-sheared wave-slope convergence.
    var hxx = 0.0;
    var hzz = 0.0;
    var hxz = 0.0;
    for (var i = 0; i < 4; i++) {
        let fi = f32(i);
        let k = 6.0 * exp2(0.34 * fi);
        let ang = fi * 2.39996 + 0.30 * sin(fi * 2.83) + 0.62;
        let kd = vec2f(cos(ang), sin(ang));
        let omega = sqrt(CW_G * k + CW_TENSION_OVER_RHO * k * k * k);
        let phase = k * dot(st, kd) + fi * 1.97 - omega * t;
        let blur = exp(-0.0022 * k * k * h * h);
        let curv = -(0.036 - 0.003 * fi) * k * cos(phase) * blur;
        hxx += curv * kd.x * kd.x;
        hzz += curv * kd.y * kd.y;
        hxz += curv * kd.x * kd.y;
    }
    let jac_scale = (1.0 - CW_ETA_AIR_TO_WATER) / max(-refr.y, 0.25);
    let tr_j = (hxx + hzz) * jac_scale;
    let det_j = (hxx * hzz - hxz * hxz) * jac_scale * jac_scale;
    let area = 1.0 + h * (tr_j + h * det_j);
    let hess_focus = inverseSqrt(area * area + 0.045 + 0.025 * h * h);
    let hess_ribbon = smoothstep(0.92, 2.20, hess_focus) * 0.65;

    // Layer B: Broad connected refractive light web (0.55x spatial frequency, zero subpixel dots!).
    let c1 = cw_foam_cells(st * 1.32 + vec2f(0.11, -0.24) * t);
    let c2 = cw_foam_cells(st * 1.92 - vec2f(0.16, 0.20) * t + vec2f(3.7, 8.1));
    let w1 = 0.24 + 0.08 * min(h, 1.5);
    let w2 = 0.26 + 0.09 * min(h, 1.5);
    let edge1 = 1.0 - smoothstep(0.0, w1, c1.y - c1.x);
    let edge2 = 1.0 - smoothstep(0.0, w2, c2.y - c2.x);
    let web_ribbon = pow(edge1, 1.65) * 1.25 + pow(edge2, 1.75) * 0.85 + edge1 * edge2 * 0.35;

    // Continuous sunlit golden ribbons (~2.7) separated by clean darker cells (~0.70).
    let caustic = 0.70 + hess_ribbon + web_ribbon;
    let shallow_in = smoothstep(0.02, 0.11, h);
    let deep_out = exp(-0.72 * max(0.0, h - 0.30));
    return mix(1.0, clamp(caustic, 0.66, 2.85), shallow_in * deep_out);
}

// Deep rich warm-emerald / forest-jade Beer-Lambert water optics with canopy-dappled
// reflections (eliminates uniform milky-grey sky washout on river/pool water).
fn cw_water_optics(
    depth_m: f32,
    bed_rgb: vec3f,
    sky_refl_rgb: vec3f,
    env_refl_rgb: vec3f,
    N: vec3f,
    V: vec3f,
    L_sun: vec3f,
    sun_col: vec3f,
    turbidity: f32,
    emerald_tint: f32
) -> vec3f {
    let n = normalize(N);
    let v = normalize(V);
    let l = normalize(L_sun);
    let ndv = dot(n, v);
    let F_raw = cw_fresnel(ndv);
    let F = select(F_raw, clamp(max(0.022, F_raw * 0.96), 0.022, 0.88), ndv >= 0.0);

    // Submerged path length through water column using refracted angle.
    let abs_ndv = clamp(abs(ndv), 0.0, 1.0);
    let cos_t = max(0.24, sqrt(max(0.05, 1.0 - CW_ETA_AIR_TO_WATER * CW_ETA_AIR_TO_WATER * (1.0 - abs_ndv * abs_ndv))));
    let path_m = max(0.0, depth_m) / cos_t;

    let et = cw_sat(emerald_tint);
    let turb = cw_sat(turbidity);
    let sigma_a = cw_absorption(et);
    let depth_scat_gate = smoothstep(0.12, 0.95, depth_m);
    let ext = sigma_a + vec3f(0.10, 0.07, 0.09) * (turb * depth_scat_gate);
    let trans = exp(-path_m * ext);

    // Rich dark forest-jade / warm-olive in-scattering (NEVER grey or cool cyan!).
    let depth_shadow = smoothstep(0.25, 3.0, depth_m);
    let emerald_fog = mix(vec3f(0.015, 0.052, 0.030), vec3f(0.005, 0.024, 0.016), depth_shadow);
    let creek_fog = mix(vec3f(0.018, 0.026, 0.012), vec3f(0.006, 0.012, 0.006), depth_shadow);
    let scatter_scale = (0.30 + 0.70 * depth_scat_gate) * (0.60 + 0.50 * turb);
    let in_scatter_col = mix(creek_fog, emerald_fog, et) * scatter_scale;
    let refracted = bed_rgb * trans + in_scatter_col * (1.0 - trans);

    // Canopy-dappled reflection: deep dark lush forest enclosure dominates low-to-mid
    // angles while bright sky breaks / waterfall shimmer crisply at high reflection angles.
    let R = reflect(-v, n);
    let sky_w = smoothstep(0.16, 0.62, R.y);
    let forest_dark = env_refl_rgb * 0.78 + vec3f(0.012, 0.022, 0.008);
    let sky_dappled = mix(forest_dark, sky_refl_rgb, 0.72);
    let refl = mix(forest_dark, sky_dappled, sky_w);

    // Soft-crisp GGX solar glitter lobe on air-facing water (controlled to avoid pepper dots).
    var spec = vec3f(0.0);
    if (ndv > 0.0) {
        let ndl = max(0.0, dot(n, l));
        if (ndl > 0.0) {
            let H = normalize(v + l);
            let ndh = max(0.0, dot(n, H));
            let alpha = mix(0.028, 0.058, turb);
            let a2 = alpha * alpha;
            let denom = ndh * ndh * (a2 - 1.0) + 1.0;
            let D = a2 / (CW_PI * denom * denom + 1e-7);
            let Fh = cw_fresnel(max(0.0, dot(v, H)));
            let vis = 1.0 / (4.0 * max(ndv * ndl, 0.08));
            spec = sun_col * (D * Fh * vis * ndl * 0.48);
        }
    }

    return mix(refracted, refl, F) + spec;
}

// High-contrast ballistic waterfall curtain, sparkling filaments & boiling plunge collar.
// uv.x in [0, 1] spans lip width; uv.y in [0, 1] runs from brink to plunge pool.
// Returns vec4f(rgb, alpha).
fn cw_waterfall_curtain(
    uv: vec2f,
    fall_h: f32,
    t: f32,
    sun_dir: vec3f,
    sun_col: vec3f,
    sky_col: vec3f
) -> vec4f {
    let h_fall = max(0.25, fall_h);
    let y_m = cw_sat(uv.y) * h_fall;
    // Free-fall kinematics: v(y) = sqrt(v0^2 + 2 g y), continuity thickness h ~ 1/v.
    let v0 = 1.45;
    let speed = sqrt(v0 * v0 + 2.0 * CW_G * y_m);
    let fall_age = (speed - v0) / CW_G;
    let stretch = v0 / speed;

    let x_lip = (uv.x - 0.5) * 2.0;
    let edge_fade = smoothstep(1.0, 0.70, abs(x_lip));

    // Multi-speed high-contrast falling whitewater ribbons + crisp sparkling filaments.
    let n_core = cw_fbm2(vec2f(uv.x * 14.0, fall_age * 4.2 - t * 2.6));
    let n_streak = cw_fbm2(vec2f(uv.x * 36.0 + (n_core - 0.5) * 1.1, fall_age * 9.5 - t * 5.8));
    let n_fine = cw_value_noise2(vec2f(uv.x * 84.0, fall_age * 21.0 - t * 12.5));

    let breakup = smoothstep(0.06, 0.82, uv.y);
    // Sharp ribbon filaments leave cool translucent blue-green aerated gaps between strands.
    let core_ribbon = smoothstep(0.32, 0.74, n_core * 0.55 + n_streak * 0.45);
    let bright_thread = pow(smoothstep(0.46, 0.88, n_streak * 0.55 + n_fine * 0.45), 1.35) * (0.55 + 0.45 * breakup);
    let collar = smoothstep(0.82, 1.0, uv.y) * (0.65 + 0.35 * n_core);

    let density = edge_fade * cw_sat(0.52 * stretch * core_ribbon + 0.65 * bright_thread + 0.85 * collar);
    let aeration = cw_sat(0.22 + 0.42 * breakup + 0.68 * bright_thread + 0.55 * collar);

    // Dual-direction Ravine M14 jetLight approximation (forward opening + backlit scatter).
    let L = normalize(sun_dir);
    let direct_w = 0.40 + 0.60 * cw_sat(L.y * 0.7 + 0.3);
    let tau = density * 2.25;
    let fwd_trans = exp(-1.56 * 0.42 * tau);
    let back_glow = (1.0 - exp(-1.46 * tau)) * 0.44;

    // Cool translucent emerald-teal gaps vs. sparkling bright sunlit whitewater filaments.
    let gap_tint = vec3f(0.26, 0.46, 0.44);
    let foam_tint = vec3f(0.98, 0.99, 1.00);
    let albedo = mix(gap_tint, foam_tint, aeration);

    let lit = albedo * (sun_col * direct_w * (0.52 * fwd_trans + back_glow) + sky_col * (0.58 + 0.32 * collar));
    let alpha = cw_sat(1.0 - exp(-tau * (1.20 + 0.95 * aeration)));

    return vec4f(lit, alpha);
}
