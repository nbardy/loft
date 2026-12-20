// Kiln-Fired Porous Terracotta & Efflorescence Continuum Material
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
// Physical substrate: iron-rich ferric clay (Fe2O3), dielectric IOR ~1.54 (F0 = 0.045),
// wheel-throwing striations, capillary mineral salt efflorescence near damp bases,
// soot-kissed kiln reduction blush, and chipped cream kaolin slip patches.

const TC_TAU = 6.28318530718;
const TC_TILE_M = 0.256;
const TC_PITCH_M = 0.001;
const TC_GAIN = 0.5;
const TC_F0_CLAY = 0.045;
const TC_F0_SALT = 0.031;
const TC_F0_SLIP = 0.048;

struct TerracottaSample {
    albedo: vec3f,
    normal: vec3f,
    roughness: f32,
    f0: f32,
    salt: f32,
    soot: f32,
    slip: f32,
    macro_state: ContinuumMacroState,
}

struct TerracottaParams {
    seed: u32,
    efflorescence: f32,
    soot_blush: f32,
    slip_coverage: f32,
    // 0 = wheel-thrown pottery (horizontal ribs + slip band),
    // 1 = hand-plastered kiln/adobe clay (trowel sweeps + soot chimney),
    // 2 = courtyard terracotta flagstone / dusty base step
    part_mode: u32,
    // Height above damp ground contact in metres (drives capillary salt wicking)
    height_above_ground: f32,
    // Extra directional soot bias (e.g. near kiln firebox mouth or vessel flank)
    soot_bias: f32,
    // Optional slip collar band bounds in local height metres (y_lo, y_hi)
    slip_lo: f32,
    slip_hi: f32,
    // Effective cylinder radius in metres for periodic 0/2pi wheel-rib wrap
    wrap_radius: f32,
    // Local object axis (for cylindrical pottery coordinate projection)
    part_origin: vec3f,
    // 0..1 kiln-fired style hint (0 warm ferric, 1 darker buff-ochre, 2 deep red iron)
    clay_tint: f32,
}

fn tc_rand(k: u32) -> f32 {
    return f32(continuum_hash(k) >> 8u) * (1.0 / 16777216.0);
}

fn tc_hash2(p: vec2i, seed: u32) -> f32 {
    let x = bitcast<u32>(p.x);
    let y = bitcast<u32>(p.y);
    return tc_rand(continuum_hash(x ^ continuum_hash(y + seed)));
}

fn tc_hash3(p: vec3i, seed: u32) -> f32 {
    let x = bitcast<u32>(p.x);
    let y = bitcast<u32>(p.y);
    let z = bitcast<u32>(p.z);
    return tc_rand(continuum_hash(x ^ continuum_hash(y ^ continuum_hash(z + seed))));
}

// Smooth periodic 2D value noise with exact integer period per tile
fn tc_pnoise2(uv: vec2f, period: i32, seed: u32) -> vec3f {
    let p = uv * f32(period);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let du = 6.0 * f * (1.0 - f);
    let i0 = ((i % period) + period) % period;
    let i1 = (i0 + vec2i(1)) % period;
    let a = tc_hash2(vec2i(i0.x, i0.y), seed);
    let b = tc_hash2(vec2i(i1.x, i0.y), seed);
    let c = tc_hash2(vec2i(i0.x, i1.y), seed);
    let d = tc_hash2(vec2i(i1.x, i1.y), seed);
    let v = mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    let gx = mix(b - a, d - c, u.y) * du.x * f32(period);
    let gy = mix(c - a, d - b, u.x) * du.y * f32(period);
    return vec3f(v, gx, gy);
}

// Smooth 3D value noise for continuous macro fields (no UV seams across curved domes)
fn tc_noise3(p: vec3f, seed: u32) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let n000 = tc_hash3(i + vec3i(0, 0, 0), seed);
    let n100 = tc_hash3(i + vec3i(1, 0, 0), seed);
    let n010 = tc_hash3(i + vec3i(0, 1, 0), seed);
    let n110 = tc_hash3(i + vec3i(1, 1, 0), seed);
    let n001 = tc_hash3(i + vec3i(0, 0, 1), seed);
    let n101 = tc_hash3(i + vec3i(1, 0, 1), seed);
    let n011 = tc_hash3(i + vec3i(0, 1, 1), seed);
    let n111 = tc_hash3(i + vec3i(1, 1, 1), seed);
    return mix(
        mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
        mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
        u.z,
    );
}

fn tc_fbm3(p: vec3f, seed: u32) -> f32 {
    return 0.55 * tc_noise3(p, seed)
         + 0.30 * tc_noise3(p * 2.07 + vec3f(3.1, -1.7, 2.4), seed + 97u)
         + 0.15 * tc_noise3(p * 4.19 + vec3f(-2.3, 4.1, -1.1), seed + 251u);
}

// ---------------------------------------------------------------------------
// MESO DONOR GENERATOR (256x256 periodic tile, 0.256 m x 0.256 m, 1 mm/texel)
// bank 0 = intact kiln-fired thrown terracotta (wheel combs + fine grog + pores)
// bank 1 = weathered / effloresced / chipped terracotta (spalled pits + salt crusts)
// ---------------------------------------------------------------------------
fn continuum_terracotta_donor(uv: vec2f, bank: u32, seed: u32) -> ContinuumTexel {
    // Periodic coordinates in [0, 1). U runs horizontally along wheel rotation;
    // V runs vertically along pot height so wheel ribs are perfectly continuous.
    let q = fract(uv);
    let base_seed = continuum_hash(seed ^ 0x4b17f3a1u);

    // Subtle domain warp keeps turning combs organic without breaking tile wrap
    let warp_n = tc_pnoise2(q, 4, base_seed + 13u);
    let v_warp = q.y + 0.008 * (warp_n.x - 0.5);

    // Layer 1: wheel-throwing rib harmonics (integer cycles per 256 mm tile)
    let rib_ph = TC_TAU * v_warp;
    let rib_coarse = 0.58 * sin(rib_ph * 7.0 + 0.9 * sin(TC_TAU * q.x * 2.0))
                   + 0.27 * sin(rib_ph * 15.0 + 0.55)
                   + 0.15 * sin(rib_ph * 31.0 - 1.1);
    let rib_fine = sin(rib_ph * 53.0 + 0.4 * (warp_n.x - 0.5)) * 0.5
                 + sin(rib_ph * 87.0 + 1.2) * 0.5;
    // Analytical partial derivatives for crisp tangent-space turning ridges
    let d_rib_dv = (TC_TAU / TC_TILE_M) * (
        0.58 * 7.0 * cos(rib_ph * 7.0 + 0.9 * sin(TC_TAU * q.x * 2.0))
      + 0.27 * 15.0 * cos(rib_ph * 15.0 + 0.55)
      + 0.15 * 31.0 * cos(rib_ph * 31.0 - 1.1)
    );
    let d_fine_dv = (TC_TAU / TC_TILE_M) * 0.5 * (
        53.0 * cos(rib_ph * 53.0 + 0.4 * (warp_n.x - 0.5))
      + 87.0 * cos(rib_ph * 87.0 + 1.2)
    );

    // Layer 2: sandy ceramic grog temper grains (periodic multi-scale cells)
    let grog_a = tc_pnoise2(q, 16, base_seed + 41u);
    let grog_b = tc_pnoise2(q, 32, base_seed + 83u);
    let grain = smoothstep(0.66, 0.90, grog_a.x * 0.55 + grog_b.x * 0.45);
    let d_grain_du = (grog_a.y * 0.55 + grog_b.y * 0.45) * 2.8;
    let d_grain_dv = (grog_a.z * 0.55 + grog_b.z * 0.45) * 2.8;

    // Layer 3: porous clay firing pits & air pinholes (wrapped periodic sites)
    var pit_h = 0.0;
    var pit_slope = vec2f(0.0);
    var pit_mask = 0.0;
    let pit_count = select(18u, 36u, bank == 1u);
    for (var i = 0u; i < pit_count; i++) {
        let k = base_seed + bank * 701u + i * 29u;
        let center = vec2f(tc_rand(k), tc_rand(k + 1u));
        let dq = (fract(q - center + 0.5) - 0.5) * TC_TILE_M;
        let rad = select(0.004 + 0.009 * tc_rand(k + 2u), 0.006 + 0.015 * tc_rand(k + 2u), bank == 1u);
        let r2 = dot(dq, dq);
        let r_norm = r2 / (rad * rad);
        if r_norm < 1.0 {
            let depth = select(0.00055, 0.00125, bank == 1u) * (0.55 + 0.9 * tc_rand(k + 3u));
            let fall = (1.0 - r_norm);
            let prof = fall * fall;
            pit_h -= depth * prof;
            pit_slope += (4.0 * depth * fall / (rad * rad)) * dq;
            pit_mask = max(pit_mask, smoothstep(0.10, 0.72, prof));
        }
    }

    // Layer 4: weathered donor (bank 1) adds crusty mineral salt micro-tufts
    // inside recessed rib valleys and around pores (physical capillary nucleation)
    let valley = saturate(0.55 - 0.5 * rib_coarse);
    let salt_n = tc_pnoise2(q, 12, base_seed + 193u);
    let salt_f = tc_pnoise2(q, 24, base_seed + 229u);
    let salt_nucleation = saturate(0.50 * valley + 0.55 * pit_mask + 0.45 * (salt_n.x - 0.35));
    var crust_mask = 0.0;
    var crust_h = 0.0;
    var crust_slope = vec2f(0.0);
    if bank == 1u {
        crust_mask = smoothstep(0.42, 0.78, salt_nucleation * 0.72 + salt_f.x * 0.45);
        crust_h = 0.00048 * crust_mask * (0.5 + 0.5 * salt_f.x);
        crust_slope = 0.00048 * crust_mask * vec2f(salt_f.y, salt_f.z) / TC_TILE_M;
    } else {
        // Bank 0 keeps only subtle valley pore nucleation as phase hint
        crust_mask = smoothstep(0.58, 0.92, salt_nucleation) * 0.38;
    }

    let clay_n = tc_pnoise2(q, 6, base_seed + 311u);
    let rib_amp = select(0.00088, 0.00062, bank == 1u);
    let fine_amp = select(0.00024, 0.00018, bank == 1u);
    let h_m = rib_amp * rib_coarse + fine_amp * rib_fine + 0.00028 * grain + pit_h + crust_h;

    let slope = vec2f(
        0.00028 * d_grain_du / TC_TILE_M + pit_slope.x + crust_slope.x,
        rib_amp * d_rib_dv + fine_amp * d_fine_dv + 0.00028 * d_grain_dv / TC_TILE_M + pit_slope.y + crust_slope.y,
    ) * select(1.0, 1.18, bank == 1u);

    // Zero-mean-centered residual pigment shift around base ferric clay
    var pigment = vec3f(0.0);
    // Warm sunlit crest vs slightly deeper iron valley
    pigment += vec3f(0.055, 0.028, 0.016) * rib_coarse;
    // Pale sandy grog flecks + darker mineral speck variation
    pigment += vec3f(0.11, 0.08, 0.045) * (grain - 0.12);
    // Gentle firing mottling within the 256 mm clay slab
    pigment += vec3f(0.065, 0.032, 0.018) * (clay_n.x - 0.5);
    // Spalled pores darken slightly inside bank 0; bank 1 blooms chalky pale salt
    pigment -= vec3f(0.10, 0.055, 0.035) * pit_mask * select(1.0, 0.55, bank == 1u);
    if bank == 1u {
        pigment += vec3f(0.24, 0.27, 0.26) * crust_mask;
    }

    // Perceptual roughness: smooth slightly burnished crests vs gritty pits/salt crust
    var r = select(0.79, 0.87, bank == 1u);
    r -= 0.065 * saturate(rib_coarse * 0.5 + 0.5);
    r += 0.08 * pit_mask + 0.07 * crust_mask;
    r = clamp(r, 0.58, 0.96);
    let r4 = pow(r, 4.0);

    return ContinuumTexel(
        vec4f(clamp(pigment, vec3f(-TC_GAIN), vec3f(TC_GAIN)), saturate(crust_mask)),
        vec4f(slope, h_m * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, saturate(grain)),
    );
}

// ---------------------------------------------------------------------------
// MACRO CAUSAL LAYER (0.5 m - 20 m, live 3D object/world metres)
// ---------------------------------------------------------------------------
fn terracotta_macro(p_ws: vec3f, n_ws: vec3f, prm: TerracottaParams) -> ContinuumMacroState {
    let local_p = p_ws - prm.part_origin;
    let seed = prm.seed;

    // Slow kiln-body iron variation (never cotton-ball camo: low amplitude < 22%)
    let iron_var = tc_fbm3(p_ws * 1.45, seed + 17u);
    let iron_warm = vec3f(0.49, 0.172, 0.084);
    let iron_buff = vec3f(0.56, 0.255, 0.132);
    let iron_deep = vec3f(0.39, 0.118, 0.056);
    let clay_base = mix(mix(iron_warm, iron_buff, prm.clay_tint), iron_deep, smoothstep(0.58, 0.92, iron_var));

    // Seam / joint field: masonry courses on kiln/wall, faint throw join lines on vessels
    var d_seam = 1.0;
    var seam_tan = vec3f(1.0, 0.0, 0.0);
    var plate_id = seed;
    if prm.part_mode == 2u {
        // Terraced courtyard flagstones (large ~0.58 m x 0.44 m irregular staggered pavers)
        let row = i32(floor(p_ws.z / 0.46));
        let stagger = select(0.0, 0.29, (row & 1) != 0);
        let col = i32(floor((p_ws.x + stagger) / 0.58));
        let fy = fract(p_ws.z / 0.46) * 0.46;
        let fx = fract((p_ws.x + stagger) / 0.58) * 0.58;
        let warp = (tc_noise3(p_ws * 4.2, seed + 131u) - 0.5) * 0.018;
        d_seam = min(min(fx, 0.58 - fx), min(fy, 0.46 - fy)) + warp;
        plate_id = continuum_hash(bitcast<u32>(row * 73 + col * 199) ^ seed);
    } else if prm.part_mode == 1u {
        // Hand-plastered mudbrick kiln: faint broad plaster course lines showing beneath clay wash
        let course = local_p.y / 0.28;
        let f_course = abs(fract(course) - 0.5) * 0.28;
        d_seam = max(0.0, 0.14 - f_course);
        plate_id = continuum_hash(bitcast<u32>(i32(floor(course))) ^ seed);
    }

    // Capillary mineral salt efflorescence tide mark near damp ground base
    let h = max(0.0, prm.height_above_ground);
    let wick_lobe = tc_fbm3(vec3f(p_ws.x * 2.9, h * 1.1, p_ws.z * 2.9), seed + 307u);
    let wick_fine = tc_noise3(vec3f(p_ws.x * 9.5, h * 3.8, p_ws.z * 9.5), seed + 421u);
    let tide_limit = select(0.24, 0.46, prm.part_mode == 1u) * (0.55 + 0.90 * wick_lobe);
    // Stronger tide line crest right near the top of the capillary rise!
    let rise = 1.0 - smoothstep(tide_limit * 0.15, tide_limit, h);
    let tide_rim = exp(-pow((h - tide_limit * 0.72) / max(0.045, tide_limit * 0.22), 2.0));
    let patch_break = smoothstep(0.28, 0.74, wick_lobe * 0.65 + wick_fine * 0.52);
    let salt_mask = saturate(prm.efflorescence * (rise * patch_break * 0.82 + tide_rim * patch_break * 0.68));

    // Soot-kissed kiln blush (flame licking / reduction smoke carbon deposition)
    let soot_n = tc_fbm3(p_ws * 2.1 + vec3f(0.0, -p_ws.y * 0.65, 0.0), seed + 593u);
    let soot_mask = saturate(prm.soot_blush * (
        prm.soot_bias * 0.85
        + smoothstep(0.46, 0.86, soot_n) * 0.48
        - 0.15 * saturate(n_ws.y)
    ));

    // Cream kaolin slip band (on pottery vessels only) with chipped abrasion scars
    var slip_mask = 0.0;
    if prm.part_mode == 0u && prm.slip_coverage > 0.01 {
        let band_lo = smoothstep(prm.slip_lo - 0.014, prm.slip_lo + 0.018, local_p.y);
        let band_hi = 1.0 - smoothstep(prm.slip_hi - 0.016, prm.slip_hi + 0.016, local_p.y);
        let slip_drip = tc_noise3(local_p * vec3f(7.5, 2.2, 7.5), seed + 709u);
        let dip_line = smoothstep(0.18, 0.55, band_lo * band_hi + 0.18 * (slip_drip - 0.5) * band_hi);
        // Chip scars expose raw iron clay underneath (causal thermal shock / stacking wear)
        let chip_macro = tc_fbm3(local_p * 8.2, seed + 881u);
        let chip_micro = tc_noise3(local_p * 26.0, seed + 919u);
        let chip_keep = smoothstep(0.40 - 0.16 * prm.slip_coverage, 0.52 - 0.12 * prm.slip_coverage,
                                   chip_macro * 0.70 + chip_micro * 0.42);
        slip_mask = saturate(dip_line * chip_keep * (0.45 + 0.65 * prm.slip_coverage));
    }

    let wear_mask = saturate(salt_mask * 0.72 + (1.0 - slip_mask) * 0.25 + soot_mask * 0.22);
    let r_base = mix(0.80, 0.88, salt_mask * 0.5 + soot_mask * 0.3);

    return ContinuumMacroState(
        d_seam,
        seam_tan,
        plate_id,
        vec3f(0.0, 1.0, 0.0),
        wear_mask,
        clay_base,
        r_base,
        slip_mask,
        n_ws,
        0.0,
    );
}

// ---------------------------------------------------------------------------
// 3-SCALE CONTINUUM EVALUATOR (Macro + Meso 2x256^2 Pyramid + Band-Gated Micro)
// ---------------------------------------------------------------------------
fn continuum_terracotta_surface(
    p_ws: vec3f,
    n_ws: vec3f,
    fp: MaterialFootprint,
    prm: TerracottaParams,
) -> TerracottaSample {
    let macro_s = terracotta_macro(p_ws, n_ws, prm);
    let local_p = p_ws - prm.part_origin;
    let frame_ts = continuum_surface_frame(n_ws);

    // Sample the prebaked 2x256^2 linear-moment pyramid (ContinuumBank).
    // For wheel-thrown pottery we use exact integer-circumference cylindrical
    // coordinates so wheel ribs wrap seamlessly at 0/2pi with zero seam!
    var t0: ContinuumTexel;
    var t1: ContinuumTexel;
    if prm.part_mode == 0u {
        let ang = atan2(local_p.z, local_p.x);
        let periods = max(1.0, round(TC_TAU * max(prm.wrap_radius, 0.08) / TC_TILE_M));
        let u_wrap = (ang / TC_TAU + 0.5) * periods;
        let v_wrap = local_p.y / TC_TILE_M;
        let uv = vec2f(u_wrap, v_wrap);
        let lod = clamp(log2(max(1.0, fp.width_m / TC_PITCH_M)), 0.0, 8.0);
        // Horizontal tangent aligns with theta direction; vertical with vessel axis
        t0 = continuum_sample_trilinear(0u, uv, lod, TC_GAIN);
        t1 = continuum_sample_trilinear(1u, uv, lod, TC_GAIN);
    } else {
        // Box triplanar projection for adobe kiln dome & courtyard flagstones
        let scale_m = select(1.0, 1.35, prm.part_mode == 2u);
        let p_scaled = p_ws / scale_m;
        t0 = continuum_tri_sample_meso(0u, p_scaled, n_ws, fp, TC_PITCH_M, TC_GAIN, prm.seed, macro_s.plate_id, false, true);
        t1 = continuum_tri_sample_meso(1u, p_scaled, n_ws, fp, TC_PITCH_M, TC_GAIN, prm.seed, macro_s.plate_id, false, true);
    }

    // Causal mix between Bank 0 (intact fired clay) and Bank 1 (effloresced/chipped)
    let bank_w = saturate(macro_s.wear_mask * 0.78 + t0.pigment_phase.a * 0.32);
    let meso_tex = continuum_mix(t0, t1, bank_w);
    let mom = continuum_reconstruct_moments(meso_tex);

    // Slip patch edge detection (sharp beveled physical step exposing raw clay beneath slip)
    let slip_raw = macro_s.facies_mix;
    let slip_edge = slip_raw * (1.0 - slip_raw) * 4.0;
    let salt_raw = terracotta_macro_salt(p_ws, n_ws, prm, meso_tex.pigment_phase.a);
    let soot_raw = saturate(prm.soot_blush * (
        prm.soot_bias * 0.82
        + smoothstep(0.45, 0.85, tc_fbm3(p_ws * 2.15 + vec3f(0.0, -p_ws.y * 0.65, 0.0), prm.seed + 593u)) * 0.50
    ));

    // Band-gated analytic MICRO detail (< 5 mm), skipped cleanly at distance!
    var micro_slope = vec2f(0.0);
    var micro_tint = 0.0;
    var micro_loss = 0.0;

    // 1) Wheel-throwing fine finger ribs & turning striations (pottery only)
    if prm.part_mode == 0u {
        let rib_f = 58.0; // cycles per metre (~17 mm rib spacing)
        let comb_f = 240.0; // cycles per metre (~4.2 mm comb striation)
        let rib_g = continuum_band_gain(fp.min_axis_m, rib_f, rib_f * 1.4);
        let comb_g = continuum_band_gain(fp.min_axis_m, comb_f, comb_f * 1.5);
        if rib_g > 0.001 || comb_g > 0.001 {
            let phase = local_p.y * TC_TAU;
            let wobble = 0.25 * sin(atan2(local_p.z, local_p.x) * 3.0 + f32(prm.seed & 15u));
            let s_rib = cos(phase * rib_f * 0.45 + wobble) * 0.26 * rib_g;
            let s_comb = cos(phase * comb_f * 0.5 + 1.4 * wobble) * 0.14 * comb_g;
            // Align wheel rib slope strictly to the surface vertical tangent
            let axis_up = normalize(vec3f(0.0, 1.0, 0.0) - n_ws * n_ws.y + vec3f(1e-5, 0.0, 0.0));
            let s_dir = vec2f(dot(axis_up, frame_ts[0]), dot(axis_up, frame_ts[1]));
            micro_slope += s_dir * (s_rib + s_comb);
            micro_tint += 0.065 * sin(phase * rib_f * 0.45 + wobble) * rib_g;
        }
        micro_loss += (1.0 - rib_g * rib_g) * 0.028 + (1.0 - comb_g * comb_g) * 0.012;
    }

    // 2) Chipped slip bevel ridge (raw clay recessed beneath cream kaolin slip coat)
    if prm.part_mode == 0u && slip_edge > 0.01 {
        let chip_g = continuum_band_gain(fp.min_axis_m, 40.0, 160.0);
        if chip_g > 0.001 {
            micro_slope += vec2f(0.32, 0.22) * (slip_edge - 0.5) * chip_g * 0.65;
        }
        micro_loss += (1.0 - chip_g * chip_g) * 0.018 * slip_edge;
    }

    // 3) Mudbrick / adobe kiln plaster trowel sweeps (part_mode == 1)
    if prm.part_mode == 1u {
        let tr_g = continuum_band_gain(fp.min_axis_m, 8.0, 32.0);
        if tr_g > 0.001 {
            let tn = tc_noise3(local_p * vec3f(5.5, 11.0, 5.5), prm.seed + 1117u);
            let tn2 = tc_noise3(local_p * vec3f(11.0, 5.5, 11.0) + vec3f(4.2), prm.seed + 1231u);
            micro_slope += vec2f(tn - 0.5, tn2 - 0.5) * 0.34 * tr_g;
            micro_tint += 0.07 * (tn - 0.5) * tr_g;
        }
        micro_loss += (1.0 - tr_g * tr_g) * 0.022;
    }

    // 4) Courtyard paver mortar groove slope & sand drift in joints (part_mode == 2)
    var mortar_mask = 0.0;
    if prm.part_mode == 2u {
        mortar_mask = 1.0 - smoothstep(0.008, 0.032, macro_s.d_seam_m);
        // Subtle paver-to-paver color shift so terrace never looks like one flat slab
        let p_var = tc_rand(macro_s.plate_id + 17u) - 0.5;
        micro_tint += p_var * 0.22;
    }

    // Compose base clay -> cream slip -> soot reduction blush -> pale chalky salt efflorescence
    var albedo = continuum_compose_albedo(macro_s.albedo_mean, meso_tex.pigment_phase.rgb, 0.85, vec3f(micro_tint), 0.72);
    // Slight warm iron darkening in raw unslipped firing pores
    albedo *= mix(1.0, 0.88, saturate(meso_tex.pigment_phase.a * 0.5));

    // Cream kaolin slip coat (bright warm ivory-buff, slightly smoother pebble-burnished feel)
    let slip_col = vec3f(0.71, 0.61, 0.46) * (0.94 + 0.14 * meso_tex.pigment_phase.r);
    albedo = mix(albedo, slip_col, slip_raw * 0.88);
    // Bright chalky edge tint on freshly chipped slip boundary
    albedo = mix(albedo, vec3f(0.59, 0.32, 0.19), slip_edge * 0.28 * prm.slip_coverage);

    // Kiln soot-kissed reduction blush (shifts iron red -> warm umber charcoal)
    let soot_col = vec3f(0.058, 0.044, 0.036);
    albedo = mix(albedo, soot_col, soot_raw * 0.82);

    // Pale mineral salt efflorescence (chalky sulfate crust concentrated in damp tide marks & pores)
    let salt_col = vec3f(0.77, 0.73, 0.66);
    albedo = mix(albedo, salt_col, salt_raw * 0.84);

    // Sandy ochre dust collecting inside courtyard flagstone mortar joints
    if prm.part_mode == 2u {
        let mortar_col = vec3f(0.52, 0.39, 0.26);
        albedo = mix(albedo, mortar_col, mortar_mask * 0.78);
        // Subtle paver tone variation leaning toward sun-bleached desert terracotta-sand
        albedo = mix(albedo, vec3f(0.51, 0.32, 0.21) * (1.0 + 0.16 * micro_tint), 0.42 * (1.0 - mortar_mask));
    }

    // Single-ledger effective roughness (linear moment covariance + rejected micro variance)
    var r_eff = continuum_fold_residual_variance(mom.r_eff, micro_loss);
    // Slip is slightly burnished; soot & chalky salt efflorescence are intensely matte
    r_eff = mix(r_eff, 0.66, slip_raw * 0.55);
    r_eff = mix(r_eff, 0.91, soot_raw * 0.55);
    r_eff = mix(r_eff, 0.94, salt_raw * 0.78);
    r_eff = clamp(r_eff, 0.56, 0.96);

    // Dielectric F0 (strictly zero metalness everywhere)
    var f0 = TC_F0_CLAY;
    f0 = mix(f0, TC_F0_SLIP, slip_raw);
    f0 = mix(f0, TC_F0_SALT, salt_raw);

    // RNM normal composition in tangent space -> world space
    let meso_strength = select(0.72, 0.88, prm.part_mode == 0u);
    let base_ts = normalize(vec3f(-mom.mu * meso_strength, 1.0));
    let detail_ts = normalize(vec3f(-micro_slope, 1.0));
    let n_ts = continuum_rnm(base_ts, detail_ts);
    let n_out = normalize(frame_ts * n_ts);

    return TerracottaSample(
        saturate(albedo),
        n_out,
        r_eff,
        f0,
        salt_raw,
        soot_raw,
        slip_raw,
        macro_s,
    );
}

// Helper coupling macro damp capillary height with meso pore/crust nucleation mask
fn terracotta_macro_salt(p_ws: vec3f, n_ws: vec3f, prm: TerracottaParams, meso_pore: f32) -> f32 {
    let h = max(0.0, prm.height_above_ground);
    let wick_lobe = tc_fbm3(vec3f(p_ws.x * 2.8, h * 1.15, p_ws.z * 2.8), prm.seed + 307u);
    let wick_detail = tc_noise3(vec3f(p_ws.x * 10.5, h * 4.2, p_ws.z * 10.5), prm.seed + 421u);
    let max_h = select(0.28, 0.52, prm.part_mode == 1u) * (0.50 + 0.95 * wick_lobe);
    // Crisp capillary rise + brighter chalky tide-mark band along evaporation crest
    let body = 1.0 - smoothstep(max_h * 0.12, max_h, h);
    let tide_crest = exp(-pow((h - max_h * 0.78) / max(0.032, max_h * 0.18), 2.0));
    let pore_nucleate = smoothstep(0.24, 0.80, wick_detail * 0.55 + meso_pore * 0.65 + wick_lobe * 0.28);
    // Horizontal up-facing surfaces accumulate a light dusting of pale desert efflorescence
    let ledge_dust = select(0.0, 0.14 * saturate(n_ws.y) * smoothstep(0.55, 0.88, wick_lobe), prm.part_mode == 2u);
    return saturate(prm.efflorescence * (body * pore_nucleate * 0.76 + tide_crest * pore_nucleate * 0.82) + ledge_dust);
}

// Physically grounded Oren-Nayar matte clay diffuse + energy-conserving GGX dielectric lobe
fn terracotta_brdf(v_ws: vec3f, l_ws: vec3f, s: TerracottaSample) -> vec3f {
    let n = s.normal;
    let ndl = max(dot(n, l_ws), 0.0);
    let ndv = max(dot(n, v_ws), 0.001);
    if ndl <= 0.0 { return vec3f(0.0); }

    // Oren-Nayar rough matte diffuse (gives unglazed clay its warm flat chalky wrap)
    let sigma = s.roughness * 0.92;
    let sigma2 = sigma * sigma;
    let A = 1.0 - 0.5 * sigma2 / (sigma2 + 0.33);
    let B = 0.45 * sigma2 / (sigma2 + 0.09);
    let l_proj = l_ws - n * ndl;
    let v_proj = v_ws - n * ndv;
    let cos_phi = dot(normalize(l_proj + vec3f(1e-5)), normalize(v_proj + vec3f(1e-5)));
    let sin_alpha = sqrt(max(0.0, 1.0 - min(ndl, ndv) * min(ndl, ndv)));
    let tan_beta = sqrt(max(0.0, 1.0 - max(ndl, ndv) * max(ndl, ndv))) / max(max(ndl, ndv), 0.05);
    let on = A + B * max(0.0, cos_phi) * sin_alpha * tan_beta;

    // Dielectric Schlick Fresnel attenuation + isotropic GGX specular
    let h = normalize(v_ws + l_ws);
    let ndh = max(dot(n, h), 0.0);
    let vdh = max(dot(v_ws, h), 0.0);
    let f = s.f0 + (1.0 - s.f0) * pow(1.0 - vdh, 5.0);
    let alpha = max(0.02, s.roughness * s.roughness);
    let a2 = alpha * alpha;
    let denom = ndh * ndh * (a2 - 1.0) + 1.0;
    let D = a2 / (3.14159265359 * denom * denom);
    let k = (s.roughness + 1.0);
    let g_k = (k * k) * 0.125;
    let g_v = ndv / (ndv * (1.0 - g_k) + g_k);
    let g_l = ndl / (ndl * (1.0 - g_k) + g_k);
    let spec = D * g_v * g_l * f / max(4.0 * ndv * ndl, 0.001);

    let f_view = s.f0 + (1.0 - s.f0) * pow(1.0 - ndv, 5.0);
    let diff = s.albedo * (1.0 - f_view) * (on / 3.14159265359);
    return (diff + spec) * ndl;
}
