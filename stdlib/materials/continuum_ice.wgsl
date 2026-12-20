// Stratified Glacial Blue Ice & Hoarfrost — 3-Scale Causal Continuum Material.
// Include stdlib/materials/continuum.wgsl and supply continuum_load(i: u32) -> ContinuumRow.
// Physical substrate: compressed glacial ice (IOR 1.309, F0 = 0.0179) with irregular
// annual bubble/dust strata, angular conchoidal shear cleavage planes, glossy sunlit
// meltwater glaze (IOR 1.333, F0 = 0.020), and sparkling crystalline hoarfrost in
// sheltered hollows.

const ICE_PI = 3.14159265359;
const ICE_TAU = 6.28318530718;
const ICE_F0 = 0.0179;
const ICE_WATER_F0 = 0.020;
const ICE_DONOR_SPAN_M = 0.512;
const ICE_DONOR_PITCH_M = 0.002;
const ICE_ALBEDO_GAIN = 0.5;

struct IceMacro {
    d_seam_m: f32,
    seam_tangent: vec3f,
    plate_id: u32,
    flow_dir: vec3f,
    fracture_mask: f32,
    strata_bubble: f32,
    dust_band: f32,
    glaze_mask: f32,
    frost_mask: f32,
    albedo_mean: vec3f,
    r_base: f32,
    macro_normal_ws: vec3f,
}

struct IceSurface {
    albedo: vec3f,
    normal: vec3f,
    roughness: f32,
    f0: f32,
    glaze: f32,
    frost: f32,
    bubble: f32,
    dust: f32,
    d_seam_m: f32,
    plate_id: u32,
    flake_mask: f32,
    flake_normal: vec3f,
}

fn ice_rand(k: u32) -> f32 { return f32(continuum_hash(k) >> 8u) / 16777216.0; }

fn ice_hash2(cell: vec2i, seed: u32) -> u32 {
    let u = bitcast<vec2u>(cell);
    return continuum_hash(u.x ^ continuum_hash(u.y ^ continuum_hash(seed)));
}

fn ice_hash3(cell: vec3i, seed: u32) -> u32 {
    let u = bitcast<vec3u>(cell);
    return continuum_hash(u.x ^ continuum_hash(u.y ^ continuum_hash(u.z ^ continuum_hash(seed))));
}

fn ice_noise2(p: vec2f, seed: u32) -> f32 {
    let i = vec2i(floor(p));
    let f = fract(p);
    let w = f * f * (3.0 - 2.0 * f);
    let a = ice_rand(ice_hash2(i, seed));
    let b = ice_rand(ice_hash2(i + vec2i(1, 0), seed));
    let c = ice_rand(ice_hash2(i + vec2i(0, 1), seed));
    let d = ice_rand(ice_hash2(i + vec2i(1, 1), seed));
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

fn ice_noise3(p: vec3f, seed: u32) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let w = f * f * (3.0 - 2.0 * f);
    let c000 = ice_rand(ice_hash3(i + vec3i(0, 0, 0), seed));
    let c100 = ice_rand(ice_hash3(i + vec3i(1, 0, 0), seed));
    let c010 = ice_rand(ice_hash3(i + vec3i(0, 1, 0), seed));
    let c110 = ice_rand(ice_hash3(i + vec3i(1, 1, 0), seed));
    let c001 = ice_rand(ice_hash3(i + vec3i(0, 0, 1), seed));
    let c101 = ice_rand(ice_hash3(i + vec3i(1, 0, 1), seed));
    let c011 = ice_rand(ice_hash3(i + vec3i(0, 1, 1), seed));
    let c111 = ice_rand(ice_hash3(i + vec3i(1, 1, 1), seed));
    let x00 = mix(c000, c100, w.x);
    let x10 = mix(c010, c110, w.x);
    let x01 = mix(c001, c101, w.x);
    let x11 = mix(c011, c111, w.x);
    return mix(mix(x00, x10, w.y), mix(x01, x11, w.y), w.z);
}

fn ice_wrap_delta(p_m: vec2f, center: vec2f) -> vec2f {
    return (fract(p_m / ICE_DONOR_SPAN_M - center + 0.5) - 0.5) * ICE_DONOR_SPAN_M;
}

// ---------------------------------------------------------------------------
// Layer 2: Periodic 256^2 Meso Donor Evaluation (0.512 m tile, 2 mm/texel)
// bank 0: intact glacial ice with broad wind/melt scallops & wispy bubble strings.
// bank 1: sharp conchoidal cleavage steps, Wallner arcs, crushed lip grit & hoarfrost.
// ---------------------------------------------------------------------------
fn ice_donor_eval(p_m: vec2f, bank: u32, seed: u32, strata_strength: f32) -> vec4f {
    let uv = p_m / ICE_DONOR_SPAN_M;
    var h = 0.0;
    var secondary = 0.0;
    var pigment = 0.0;
    var mask_w = 0.0;

    if bank == 0u {
        // Subtle periodic compaction undulations (kept whisper-quiet so no striping).
        let ph = ICE_TAU * ice_rand(seed + 31u);
        let warp = 0.18 * sin(ICE_TAU * uv.x * 2.0 + ph) + 0.09 * sin(ICE_TAU * uv.x * 3.0 - ph * 1.4);
        let bed = uv.y * 4.0 + warp;
        h += 0.00042 * sin(ICE_TAU * bed) * strata_strength;
        pigment += 0.05 * sin(ICE_TAU * bed + 0.4 * cos(ICE_TAU * uv.x * 4.0)) * strata_strength;

        // Broad scalloped ablation melt cups carved by sun and polar wind.
        for (var i = 0u; i < 16u; i++) {
            let k = continuum_hash(seed + i * 37u + 11u);
            let center = vec2f(ice_rand(k), ice_rand(k + 1u));
            let ang = (ice_rand(k + 3u) - 0.5) * 0.9;
            let ca = cos(ang);
            let sa = sin(ang);
            let d0 = ice_wrap_delta(p_m, center);
            let q = vec2f(ca * d0.x - sa * d0.y, sa * d0.x + ca * d0.y) * vec2f(0.78, 1.32);
            let rad = 0.044 + 0.058 * ice_rand(k + 2u);
            let r2 = dot(q, q) / (rad * rad);
            let env = exp(-r2 * 1.65);
            let rim = r2 * exp(-r2 * 1.42);
            h += (-0.0036 * env + 0.0021 * rim);
            mask_w = max(mask_w, smoothstep(0.32, 0.86, env));
        }

        // Sparse elongated compressed air-bubble streaks aligned roughly with strata.
        for (var i = 0u; i < 24u; i++) {
            let k = continuum_hash(seed + 401u + i * 29u);
            let center = vec2f(ice_rand(k), ice_rand(k + 1u));
            let q = ice_wrap_delta(p_m, center);
            let ax = q * vec2f(0.42, 3.4);
            let d2 = dot(ax, ax) / (0.012 * 0.012);
            let tr = exp(-d2 * 1.25);
            h -= 0.00028 * tr;
            secondary = max(secondary, 0.65 * tr * strata_strength);
            pigment += 0.14 * tr * strata_strength;
        }
    } else {
        // Bank 1: sharp layered conchoidal shear cleavage planes with curved Wallner ripples.
        for (var i = 0u; i < 18u; i++) {
            let k = continuum_hash(seed + 907u + i * 43u);
            let center = vec2f(ice_rand(k), ice_rand(k + 1u));
            let q = ice_wrap_delta(p_m, center);
            let ang = (ice_rand(k + 2u) - 0.5) * 1.9;
            let ca = cos(ang);
            let sa = sin(ang);
            let rq = vec2f(ca * q.x - sa * q.y, sa * q.x + ca * q.y);
            let span = 0.036 + 0.068 * ice_rand(k + 3u);
            let curve = rq.x - 2.3 * rq.y * rq.y - 0.004 * sin(rq.y * 78.0);
            let env = (1.0 - smoothstep(span * 0.52, span * 1.12, abs(rq.y)))
                    * (1.0 - smoothstep(span * 0.42, span * 1.05, abs(rq.x)));
            let step_lip = smoothstep(-0.0038, 0.0022, curve);
            let wallner = sin(curve * 310.0) * exp(-abs(curve) * 26.0);
            let lip_edge = exp(-pow(curve / 0.0045, 2.0));
            h += env * (0.0054 * step_lip + 0.0008 * wallner);
            secondary = max(secondary, env * (0.82 * lip_edge + 0.25 * step_lip));
            pigment += env * (0.30 * lip_edge + 0.07 * wallner);
            mask_w = max(mask_w, env * (0.55 * lip_edge));
        }

        // Sharp crystalline hoarfrost needle clusters gathered along fracture shelves.
        for (var i = 0u; i < 28u; i++) {
            let k = continuum_hash(seed + 1901u + i * 31u);
            let center = vec2f(ice_rand(k), ice_rand(k + 1u));
            let q = ice_wrap_delta(p_m, center);
            let ang = ice_rand(k + 2u) * ICE_TAU;
            let ca = cos(ang);
            let sa = sin(ang);
            let rq = vec2f(ca * q.x - sa * q.y, sa * q.x + ca * q.y);
            let len = 0.014 + 0.024 * ice_rand(k + 3u);
            let wid = 0.0030 + 0.0028 * ice_rand(k + 4u);
            let needle = max(0.0, 1.0 - abs(rq.x) / len) * max(0.0, 1.0 - abs(rq.y) / wid);
            let ridge = needle * needle;
            h += 0.0014 * ridge;
            secondary = max(secondary, 0.92 * needle);
            pigment += 0.24 * ridge;
            mask_w = max(mask_w, 0.96 * needle);
        }
    }

    return vec4f(h, saturate(secondary), clamp(pigment, -0.45, 0.45), saturate(mask_w));
}

fn continuum_ice_donor(p_m: vec2f, bank: u32, seed: u32, strata_strength: f32) -> ContinuumTexel {
    let e = 0.5 * ICE_DONOR_PITCH_M;
    let c = ice_donor_eval(p_m, bank, seed, strata_strength);
    let hx0 = ice_donor_eval(p_m - vec2f(e, 0.0), bank, seed, strata_strength).x;
    let hx1 = ice_donor_eval(p_m + vec2f(e, 0.0), bank, seed, strata_strength).x;
    let hy0 = ice_donor_eval(p_m - vec2f(0.0, e), bank, seed, strata_strength).x;
    let hy1 = ice_donor_eval(p_m + vec2f(0.0, e), bank, seed, strata_strength).x;
    let slope = vec2f(hx1 - hx0, hy1 - hy0) / (2.0 * e);
    let tint = c.z * vec3f(0.76, 0.94, 1.05);
    let r_base = select(0.058, 0.245, bank == 1u);
    let r4 = pow(r_base, 4.0);
    return ContinuumTexel(
        vec4f(tint, c.y),
        vec4f(slope, c.x * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.w)
    );
}

// ---------------------------------------------------------------------------
// Layer 1: Causal Macro History (0.5 m - 20 m, always live in 3D rest metres)
// Zero uniform Voronoi cobwebs and zero periodic zebra stripes!
// ---------------------------------------------------------------------------
fn ice_macro(p_m: vec3f, ng: vec3f, sun_dir: vec3f, controls: vec4f, cavity: f32, part_seed: u32) -> IceMacro {
    let strata_amt = controls.y;
    let frost_amt = controls.z;
    let glaze_amt = controls.w;
    let phi = ICE_TAU * ice_rand(part_seed + 17u);

    // Organic irregular annual compaction bedding (strongly domain-warped & sparse).
    let tilt = normalize(vec3f(0.14 * sin(phi), 0.98, 0.12 * cos(phi)));
    let warp_a = ice_noise3(p_m * vec3f(0.42, 0.72, 0.42) + 2.3, part_seed + 71u) - 0.5;
    let warp_b = ice_noise3(p_m * vec3f(1.15, 1.85, 1.15) - 5.1, part_seed + 89u) - 0.5;
    let sz = dot(p_m, tilt) + 0.48 * warp_a + 0.14 * warp_b;

    // Layer index with irregular per-bed bubble concentration (most beds stay clear deep blue!).
    let bed_idx = floor(sz * 3.8);
    let bed_frac = fract(sz * 3.8);
    let bed_h = ice_rand(continuum_hash(bitcast<u32>(i32(bed_idx)) ^ part_seed ^ 0x517cc1b7u));
    let bed_h2 = ice_rand(continuum_hash(bitcast<u32>(i32(bed_idx)) ^ (part_seed + 419u)));
    let edge_env = smoothstep(0.0, 0.24, bed_frac) * smoothstep(1.0, 0.72, bed_frac);
    let patchy = smoothstep(0.28, 0.82, ice_noise3(p_m * vec3f(0.85, 2.2, 0.85) + 9.4, part_seed + 131u));
    let bubble_bed = smoothstep(0.46, 0.92, bed_h) * edge_env * (0.35 + 0.65 * patchy) * strata_amt;

    // Rare whisper-thin slate/volcanic dust horizons tucked sharply between specific beds.
    let dust_occ = smoothstep(0.76, 0.95, bed_h2);
    let dust_core = exp(-pow((bed_frac - 0.14) / 0.055, 2.0));
    let dust_line = dust_occ * dust_core * (0.4 + 0.6 * patchy) * strata_amt;

    // Overlapping angled conchoidal fracture planes (NO Voronoi polygon web!).
    // Evaluate 5 seeded oblique shear planes cutting asymmetrically through the ice volume.
    var d_seam_m = 4.0;
    var best_id = part_seed;
    var seam_normal = vec3f(0.0, 1.0, 0.0);
    var fracture_tilt = vec3f(0.0);
    for (var i = 0u; i < 5u; i++) {
        let h = continuum_hash(part_seed + 701u + i * 97u);
        let p_dir = normalize(vec3f(ice_rand(h) - 0.5, (ice_rand(h + 1u) - 0.5) * 0.75, ice_rand(h + 2u) - 0.5));
        let off = (ice_rand(h + 3u) - 0.5) * 2.8;
        let curve = 0.24 * (ice_noise3(p_m * 0.95 + f32(i) * 4.3, h + 13u) - 0.5);
        let dist_plane = abs(dot(p_m, p_dir) - off + curve);
        // Gate each shear scar to a localized basin so ~55-65% of ice stays quiet & glassy.
        let basin_c = vec3f((ice_rand(h + 5u) - 0.5) * 5.2, 0.5 + ice_rand(h + 6u) * 3.0, (ice_rand(h + 7u) - 0.5) * 1.8);
        let basin_r = 1.05 + 1.15 * ice_rand(h + 8u);
        let in_basin = 1.0 - smoothstep(basin_r * 0.45, basin_r, length(p_m - basin_c));
        let masked_d = mix(4.0, dist_plane, in_basin);
        if masked_d < d_seam_m {
            d_seam_m = masked_d;
            best_id = h;
            seam_normal = p_dir;
        }
        // Subtle angular facet normal step across each major shear plane.
        let side = smoothstep(-0.08, 0.08, dot(p_m, p_dir) - off + curve) - 0.5;
        fracture_tilt += p_dir * (side * 0.22 * in_basin);
    }

    let fracture_lip = 1.0 - smoothstep(0.0, 0.075, d_seam_m);
    let seam_tangent = normalize(cross(ng, seam_normal) + vec3f(0.0, 1e-4, 0.0));
    let flow_dir = normalize(cross(tilt, vec3f(0.0, 0.0, 1.0)) + vec3f(1e-3, 0.0, 0.0));

    // Combine angular conchoidal facet tilt + broad wind-scallop relief into macro normal.
    let scallop_a = ice_noise3(p_m * 1.65 + vec3f(1.3, 4.1, 0.7), part_seed + 419u) - 0.5;
    let scallop_b = ice_noise3(p_m * 1.65 + vec3f(7.9, 2.3, 5.1), part_seed + 431u) - 0.5;
    let macro_n = normalize(ng + fracture_tilt + vec3f(scallop_a, scallop_b * 0.65, scallop_a * 0.5) * 0.26);

    // Meltwater glaze on sunlit exposed ribs; deep sheltered hollows stay dry & frosted.
    let sun_facing = saturate(dot(macro_n, sun_dir) * 1.35 + 0.18);
    let open_face = saturate(1.0 - cavity * 1.45);
    let glaze_mask = saturate(glaze_amt * smoothstep(0.14, 0.72, sun_facing) * open_face * (1.0 - 0.58 * fracture_lip));

    // Crystalline hoarfrost grows causally inside sheltered hollows, lee undercuts & fracture lips.
    let lee_face = saturate(0.72 - 0.68 * dot(ng, sun_dir));
    let frost_driver = cavity * 1.15 + fracture_lip * 0.62 + 0.34 * lee_face * saturate(ng.y * 0.65 + 0.42);
    let frost_patch = smoothstep(0.36, 0.78, ice_noise3(p_m * 2.8 + vec3f(7.2, 1.9, 4.4), part_seed + 887u));
    let frost_mask = saturate(frost_amt * smoothstep(0.34, 0.78, frost_driver) * (0.38 + 0.62 * frost_patch) * (1.0 - 0.80 * glaze_mask));

    // Physically calibrated deep glacial blue-sapphire base (low diffuse so Fresnel & glow dominate!).
    let deep_sapphire = vec3f(0.032, 0.125, 0.265);
    let mid_glacial = vec3f(0.078, 0.265, 0.435);
    let bubbly_firn = vec3f(0.36, 0.58, 0.72);
    let dust_tint = vec3f(0.14, 0.13, 0.12);
    let frost_tint = vec3f(0.76, 0.86, 0.94);
    let crushed_tint = vec3f(0.48, 0.68, 0.80);

    let depth_var = 0.25 + 0.55 * ice_noise3(p_m * 0.75, part_seed + 251u);
    var albedo_m = mix(deep_sapphire, mid_glacial, depth_var);
    albedo_m = mix(albedo_m, bubbly_firn, 0.62 * bubble_bed);
    albedo_m = mix(albedo_m, dust_tint, 0.58 * dust_line);
    albedo_m = mix(albedo_m, crushed_tint, 0.62 * fracture_lip);
    albedo_m = mix(albedo_m, frost_tint, 0.82 * frost_mask);

    var r_base = mix(0.068, 0.21, bubble_bed);
    r_base = mix(r_base, 0.26, fracture_lip);
    r_base = mix(r_base, 0.028, glaze_mask);
    r_base = mix(r_base, 0.66, frost_mask);

    return IceMacro(
        d_seam_m, seam_tangent, best_id, flow_dir, fracture_lip,
        bubble_bed, dust_line, glaze_mask, frost_mask, albedo_m, r_base, macro_n
    );
}

// ---------------------------------------------------------------------------
// Layer 3: Causal 3-Scale Surface Evaluator (Macro + Meso Bank + Band-Gated Micro)
// ---------------------------------------------------------------------------
fn continuum_ice_surface(p_m: vec3f, ng: vec3f, view_dir: vec3f, sun_dir: vec3f,
                         fp: MaterialFootprint, controls: vec4f, cavity: f32, part_seed: u32) -> IceSurface {
    let seed = u32(controls.x) ^ continuum_hash(part_seed * 2654435761u + 17u);
    let macro_s = ice_macro(p_m, ng, sun_dir, controls, cavity, seed);
    let basis = continuum_surface_frame(ng);

    // Sample both meso banks via true 3D triplanar projection with allow_rotate = false
    // so horizontal strata and compressed bubble trails keep directional coherence across curves.
    let t_intact = continuum_tri_sample_meso(0u, p_m, ng, fp, ICE_DONOR_PITCH_M,
                                             ICE_ALBEDO_GAIN, seed, macro_s.plate_id, false, true);
    let t_broken = continuum_tri_sample_meso(1u, p_m, ng, fp, ICE_DONOR_PITCH_M,
                                             ICE_ALBEDO_GAIN, seed + 131u, macro_s.plate_id, false, true);

    let bank_mix = saturate(max(macro_s.fracture_mask * 0.90, macro_s.frost_mask * 0.78));
    let tex = continuum_mix(t_intact, t_broken, bank_mix);
    let mom = continuum_reconstruct_moments(tex);

    let r_ledger = mix(mom.r_eff, macro_s.r_base, 0.52);
    var micro_slope = vec2f(0.0);
    var micro_loss = 0.0;
    var micro_tint = vec3f(0.0);
    var flake_mask = 0.0;
    var flake_normal = macro_s.macro_normal_ws;

    if fp.min_axis_m < 0.048 {
        if continuum_band_active(fp.min_axis_m, 75.0) {
            let g_craze = continuum_band_gain(fp.min_axis_m, 75.0, 240.0);
            let seam_prox = exp(-macro_s.d_seam_m / 0.065);
            let s_phase = p_m * 110.0;
            let cx = ice_noise3(s_phase, seed + 1201u) - 0.5;
            let cy = ice_noise3(s_phase + vec3f(4.7, 2.3, 1.1), seed + 1217u) - 0.5;
            let amp = 0.24 * seam_prox + 0.055 * macro_s.strata_bubble + 0.03 * (1.0 - macro_s.glaze_mask);
            micro_slope += vec2f(cx, cy) * (amp * g_craze);
            micro_loss += amp * amp * (1.0 - g_craze * g_craze) * 0.35;
            micro_tint += vec3f(0.65, 0.88, 1.05) * (0.18 * seam_prox * abs(cx) * g_craze);
        }

        // Sparkling crystalline hoarfrost micro-facets inside sheltered hollows and fracture lips.
        if macro_s.frost_mask > 0.06 && continuum_band_active(fp.min_axis_m, 110.0) {
            let g_frost = continuum_band_gain(fp.min_axis_m, 110.0, 380.0);
            let q = p_m * 125.0;
            let cell = vec3i(floor(q));
            let h = ice_hash3(cell, seed + 2203u);
            let occ = smoothstep(0.68, 0.94, ice_rand(h));
            let frac = fract(q) - 0.5;
            let rnd_dir = normalize(vec3f(ice_rand(h + 1u) - 0.5,
                                          ice_rand(h + 2u) - 0.5,
                                          ice_rand(h + 3u) - 0.5) + vec3f(0.0, 0.35, 0.0));
            let facet_n = normalize(mix(ng, rnd_dir, 0.72));
            let core = exp(-dot(frac, frac) * 20.0);
            // Energy-conserving dielectric flake occupancy (capped strictly below 0.45).
            flake_mask = saturate(macro_s.frost_mask * occ * core * (0.4 + 0.6 * g_frost) * 0.44);
            flake_normal = facet_n;
            micro_loss += 0.035 * macro_s.frost_mask * (1.0 - g_frost);
        }
    } else {
        micro_loss += 0.015 * macro_s.frost_mask + 0.010 * macro_s.fracture_mask;
    }

    let r_final = clamp(continuum_fold_residual_variance(r_ledger, micro_loss), 0.022, 0.88);
    let glaze_eff = saturate(macro_s.glaze_mask * (0.65 + 0.35 * t_intact.second_mask.w));
    let frost_eff = saturate(macro_s.frost_mask * (0.72 + 0.28 * t_broken.second_mask.w));
    let r_glazed = mix(r_final, 0.026, glaze_eff * 0.86);

    // Stronger meso slope amplitude so conchoidal steps and Wallner arcs read crisply under low sun.
    let meso_ts = normalize(vec3f(-(mom.mu * 1.45 + micro_slope), 1.0));
    let macro_local = transpose(basis) * macro_s.macro_normal_ws;
    let combined_ts = continuum_rnm(normalize(macro_local), meso_ts);
    let normal_ws = normalize(basis * combined_ts);

    let meso_pig = tex.pigment_phase.rgb;
    let albedo = continuum_compose_albedo(macro_s.albedo_mean, meso_pig, 0.62, micro_tint, 0.75);
    let f0 = mix(ICE_F0, ICE_WATER_F0, glaze_eff);

    return IceSurface(
        albedo, normal_ws, r_glazed, f0, glaze_eff, frost_eff,
        macro_s.strata_bubble, macro_s.dust_band, macro_s.d_seam_m,
        macro_s.plate_id, flake_mask, flake_normal
    );
}

// ---------------------------------------------------------------------------
// Direct + Edge-Localized Backlit Beer-Lambert Glacial Ice Shading
// ---------------------------------------------------------------------------
fn continuum_ice_shade(s: IceSurface, v: vec3f, l: vec3f, sun_radiance: vec3f,
                       sky_env: vec3f, snow_bounce: vec3f, thickness_m: f32,
                       shadow: f32, ao: f32) -> vec3f {
    let n = s.normal;
    let frame_s = continuum_surface_frame(n);
    let vt = transpose(frame_s) * v;
    let lt = transpose(frame_s) * l;
    let ndl = saturate(dot(n, l));
    let ndv = saturate(dot(n, v));

    // Dielectric Fresnel (IOR 1.309 ice -> 1.333 meltwater glaze), boosted slightly at grazing edge.
    let fresnel = s.f0 + (1.0 - s.f0) * pow(1.0 - ndv, 4.5);

    // Strictly edge-localized Beer-Lambert subsurface transmission:
    // Thick buttresses stay deep royal sapphire; thin backlit arch crest glows jewel turquoise-cyan!
    let sigma = vec3f(1.85, 0.56, 0.20) * mix(1.0, 0.68, s.bubble * 0.5);
    let beer = exp(-max(thickness_m, 0.14) * sigma);
    let back_view = pow(saturate(dot(v, -l) * 0.55 + 0.45), 2.8);
    let rim_grazing = pow(1.0 - ndv, 1.8) * 0.65 + 0.35;
    let backlit = pow(saturate(dot(-n, l) * 0.72 + 0.28), 1.9);
    let sss_tint = mix(vec3f(0.10, 0.68, 0.94), vec3f(0.45, 0.86, 0.98), s.bubble * 0.45);
    let sss = sun_radiance * sss_tint * beer * back_view * backlit * rim_grazing
            * (0.95 - 0.70 * s.frost) * (0.28 + 0.72 * ao) * 1.15;

    // Diffuse scatter stays rich & grounded in bubbly firn and crystalline hoarfrost.
    let diff_weight = (1.0 - fresnel) * mix(0.48, 0.94, saturate(s.bubble * 0.55 + s.frost * 0.92));
    let direct_diff = s.albedo * diff_weight * sun_radiance * ndl * shadow / ICE_PI;
    let hemi_up = 0.5 + 0.5 * n.y;
    let amb_env = mix(snow_bounce * 0.52, sky_env * 0.62, hemi_up);
    let amb_diff = s.albedo * diff_weight * amb_env * (0.30 + 0.70 * ao) * 0.82;

    // Specular host lobe + glossy meltwater clear-glaze coat catching crisp low-sun highlights.
    let host_spec = continuum_smooth_ggx_lobe(vt, lt, s.roughness, vec3f(s.f0)) * sun_radiance * ndl * shadow * 1.35;
    let coat_spec = continuum_smooth_ggx_lobe(vt, lt, 0.028, vec3f(ICE_WATER_F0))
                  * sun_radiance * ndl * shadow * s.glaze * 1.45;

    // Energy-conserving crystalline hoarfrost micro-flake sparkle (dielectric, metallic = 0).
    let f_frame = continuum_surface_frame(s.flake_normal);
    let fv = transpose(f_frame) * v;
    let fl = transpose(f_frame) * l;
    let flake_spec = continuum_smooth_ggx_lobe(fv, fl, 0.052, vec3f(0.04))
                   * sun_radiance * saturate(dot(s.flake_normal, l)) * (0.35 + 0.65 * shadow) * 4.5;
    let spec_mix = mix(host_spec, flake_spec, s.flake_mask);

    // Crisp sky/horizon dielectric reflection on glassy & meltwater-glazed ice faces.
    let env_refl = sky_env * fresnel * mix(1.0, 0.20, s.roughness * s.roughness) * (0.38 + 0.62 * ao) * 1.15;

    return direct_diff + amb_diff + sss + spec_mix + coat_spec + env_refl;
}
