// Loft Continuum Material: Patinated Cast Bronze & Verdigris
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
// Physical substrate: sand-cast architectural tin-bronze (Cu-Sn) exposed to
// maritime salt air. Sheltered recesses accumulate chalky turquoise chloride
// verdigris (atacamite/brochantite), mid-zones oxidize to deep cuprite/tenorite
// tarnish, and exposed rims/chamfers are hand-rubbed back to bright golden bronze
// with crisp directional metallic anisotropy.

const BRONZE_TAU = 6.28318530718;
const BRONZE_PI = 3.14159265359;
const BRONZE_SPAN_M = 0.192;
const BRONZE_PITCH_M = 0.00075;
const BRONZE_GAIN = 0.45;

struct ContinuumBronzeMacro {
    d_seam_m: f32,
    seam_tangent: vec3f,
    plate_id: u32,
    flow_dir: vec3f,
    wear_mask: f32,
    albedo_mean: vec3f,
    r_base: f32,
    facies_mix: f32,
    macro_normal_ws: vec3f,
    macro_height_m: f32,
    rub_mask: f32,
    cuprite_mask: f32,
    verdigris_mask: f32,
    salt_rim: f32,
}

struct ContinuumBronzeSurface {
    albedo: vec3f,
    f0: vec3f,
    metalness: f32,
    normal: vec3f,
    tangent: vec3f,
    rough_t: f32,
    rough_b: f32,
    sheen: vec3f,
    verdigris: f32,
    cuprite: f32,
    rubbed: f32,
    ao_micro: f32,
}

fn bz_hash1(x: u32) -> f32 {
    return f32(continuum_hash(x) >> 8u) / 16777216.0;
}

fn bz_hash3(p: vec3i, seed: u32) -> f32 {
    let q = bitcast<vec3u>(p);
    let h = continuum_hash(continuum_hash(q.x ^ seed) ^ continuum_hash(q.y + 0x9e3779b9u) ^ continuum_hash(q.z + 0x85ebca6bu));
    return f32(h >> 8u) / 16777216.0;
}

fn bz_vnoise3(p: vec3f, seed: u32) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let c000 = bz_hash3(i + vec3i(0, 0, 0), seed);
    let c100 = bz_hash3(i + vec3i(1, 0, 0), seed);
    let c010 = bz_hash3(i + vec3i(0, 1, 0), seed);
    let c110 = bz_hash3(i + vec3i(1, 1, 0), seed);
    let c001 = bz_hash3(i + vec3i(0, 0, 1), seed);
    let c101 = bz_hash3(i + vec3i(1, 0, 1), seed);
    let c011 = bz_hash3(i + vec3i(0, 1, 1), seed);
    let c111 = bz_hash3(i + vec3i(1, 1, 1), seed);
    let x00 = mix(c000, c100, u.x);
    let x10 = mix(c010, c110, u.x);
    let x01 = mix(c001, c101, u.x);
    let x11 = mix(c011, c111, u.x);
    return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
}

fn bz_fbm3(p: vec3f, seed: u32, octaves: u32) -> f32 {
    var sum = 0.0;
    var amp = 0.5;
    var norm = 0.0;
    var q = p;
    for (var i = 0u; i < octaves; i++) {
        sum += amp * bz_vnoise3(q, seed + i * 1973u);
        norm += amp;
        q = mat3x3f(
            vec3f(0.80, 0.60, 0.00),
            vec3f(-0.48, 0.64, 0.60),
            vec3f(0.36, -0.48, 0.80)
        ) * q * 2.07 + vec3f(11.3, 7.1, 3.7);
        amp *= 0.5;
    }
    return sum / max(norm, 1e-5);
}

// Periodic 2D value noise on [0,1)^2 with integer period P for seamless 256^2 donor baking.
fn bz_pnoise2(uv: vec2f, period: i32, seed: u32) -> f32 {
    let p = uv * f32(period);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let i0 = ((i % period) + period) % period;
    let i1 = (i0 + vec2i(1, 1)) % period;
    let a = bz_hash1(continuum_hash(u32(i0.x) ^ seed) ^ continuum_hash(u32(i0.y) + 0x7f4a7c15u));
    let b = bz_hash1(continuum_hash(u32(i1.x) ^ seed) ^ continuum_hash(u32(i0.y) + 0x7f4a7c15u));
    let c = bz_hash1(continuum_hash(u32(i0.x) ^ seed) ^ continuum_hash(u32(i1.y) + 0x7f4a7c15u));
    let d = bz_hash1(continuum_hash(u32(i1.x) ^ seed) ^ continuum_hash(u32(i1.y) + 0x7f4a7c15u));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Donor height field (in metres) and physical pit/crust state at periodic UV in [0,1)^2.
struct BronzeDonorSample {
    height_m: f32,
    pigment_res: vec3f,
    pit_mask: f32,
    salt_mask: f32,
    rough: f32,
}

fn bz_donor_eval(uv: vec2f, seed: u32, base_rough: f32, patina_bias: f32, verdigris_bank: bool) -> BronzeDonorSample {
    // Gentle periodic warp breaks grid alignment without introducing Voronoi webs.
    let wx = bz_pnoise2(uv, 4, seed + 17u) - 0.5;
    let wy = bz_pnoise2(uv, 4, seed + 53u) - 0.5;
    let q = fract(uv + vec2f(wx, wy) * 0.045);

    // Three harmonic scales of sand-cast mold orange-peel + chill ripple.
    let chill = bz_pnoise2(q, 5, seed + 101u) - 0.5;
    let sand_med = bz_pnoise2(q, 13, seed + 211u) - 0.5;
    let sand_fine = bz_pnoise2(q, 29, seed + 307u) - 0.5;
    let grit = bz_pnoise2(q, 57, seed + 419u) - 0.5;

    // Sparse casting porosity pinholes where trapped gas left dark pitted pockets.
    let pore_field = bz_pnoise2(q + vec2f(0.19, 0.37), 19, seed + 577u)
        * bz_pnoise2(q + vec2f(0.61, 0.13), 31, seed + 691u);
    let pore = smoothstep(0.49, 0.72, pore_field);

    // Subtle foundry file/chasing striation along U (breaks softly at low amplitude).
    let file_u = bz_pnoise2(vec2f(uv.x, uv.y * 0.25), 6, seed + 811u);
    let chase = (bz_pnoise2(vec2f(q.x * 0.5, q.y), 24, seed + 907u) - 0.5) * (0.35 + 0.65 * file_u);

    // Base cast bronze height in metres (~0.25 mm orange peel + ~0.45 mm pores).
    let cast_h = 0.00028 * chill + 0.00018 * sand_med + 0.000095 * sand_fine
        + 0.000045 * grit + 0.000055 * chase - 0.00046 * pore;

    // Sheltered micro-basins trap chloride moisture first.
    let pit_mask = saturate(smoothstep(-0.00024, 0.00014, -cast_h) * 0.78 + pore * 0.65);

    if !verdigris_bank {
        // Bank 0: intact sand-cast bronze with faint tarnish in pits and pinholes.
        let tarnish_res = vec3f(-0.24, -0.22, -0.18) * pit_mask
            + vec3f(0.08, 0.06, 0.03) * sand_med
            + vec3f(-0.14, -0.13, -0.11) * pore;
        let rough = clamp(base_rough + 0.12 * pit_mask + 0.05 * grit + 0.16 * pore, 0.18, 0.72);
        return BronzeDonorSample(cast_h, clamp(tarnish_res, vec3f(-0.42), vec3f(0.42)), pit_mask, pore * 0.35, rough);
    }

    // Bank 1: chalky chloride verdigris crust registered to the exact same pits/pores.
    let bloom_macro = bz_pnoise2(q, 7, seed + 1103u);
    let bloom_nodule = bz_pnoise2(q, 23, seed + 1237u);
    let bloom_powder = bz_pnoise2(q, 53, seed + 1399u);
    let crust_cov = saturate(smoothstep(0.18, 0.78,
        0.58 * pit_mask + 0.42 * bloom_macro + 0.22 * (bloom_nodule - 0.5) + 0.20 * patina_bias));
    // Crust builds upward slightly as fluffy chalky copper-chloride nodules in recesses.
    let crust_h = cast_h + crust_cov * (0.00022 + 0.00019 * bloom_nodule + 0.00009 * bloom_powder);
    // Salt efflorescence rims collect near the drying margin of verdigris pools.
    let salt_rim = saturate(exp(-pow((crust_cov - 0.46) / 0.17, 2.0)) * (0.45 + 0.55 * bloom_nodule));
    // Linear pigment residual (turquoise/blue-green variation + pale salt rim + darker recessed centers).
    let pigment = vec3f(-0.10, 0.12, 0.10) * (bloom_nodule - 0.5)
        + vec3f(-0.16, -0.06, -0.05) * pore
        + vec3f(0.24, 0.21, 0.18) * salt_rim
        + vec3f(0.05, 0.08, 0.06) * (bloom_powder - 0.5);
    let rough = clamp(mix(base_rough + 0.18, 0.86, crust_cov) + 0.06 * (bloom_powder - 0.5), 0.42, 0.96);
    return BronzeDonorSample(crust_h, clamp(pigment, vec3f(-0.42), vec3f(0.42)), crust_cov, salt_rim, rough);
}

fn continuum_bronze_donor(uv: vec2f, seed: u32, base_rough: f32, patina_bias: f32,
                          pitch_m: f32, verdigris_bank: bool) -> ContinuumTexel {
    let e = 1.0 / 512.0;
    let metres = e * 256.0 * pitch_m;
    let c = bz_donor_eval(uv, seed, base_rough, patina_bias, verdigris_bank);
    let u0 = bz_donor_eval(fract(uv - vec2f(e, 0.0)), seed, base_rough, patina_bias, verdigris_bank).height_m;
    let u1 = bz_donor_eval(fract(uv + vec2f(e, 0.0)), seed, base_rough, patina_bias, verdigris_bank).height_m;
    let v0 = bz_donor_eval(fract(uv - vec2f(0.0, e)), seed, base_rough, patina_bias, verdigris_bank).height_m;
    let v1 = bz_donor_eval(fract(uv + vec2f(0.0, e)), seed, base_rough, patina_bias, verdigris_bank).height_m;
    // Clamp slopes conservatively for binary16 moment stability while retaining crisp pits.
    let slope = clamp(vec2f(u1 - u0, v1 - v0) / (2.0 * metres), vec2f(-0.85), vec2f(0.85));
    let r4 = pow(c.rough, 4.0);
    return ContinuumTexel(
        vec4f(c.pigment_res, c.pit_mask),
        vec4f(slope, c.height_m * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.salt_mask)
    );
}

// Live 3D Macro causal state (0.2 m - 20 m): mold parting lines, rain-drip runoff,
// sky/shelter chloride pooling, and geometry-coupled hand-rubbed rim exposure.
fn continuum_bronze_macro(p_m: vec3f, n_ws: vec3f, controls: vec4f,
                          edge_wear: f32, shelter: f32, plate_id: u32) -> ContinuumBronzeMacro {
    let patina_amt = controls.x;
    let rub_amt = controls.y;
    let salt_amt = controls.z;
    let seed = u32(max(controls.w, 0.0));

    // Downhill gravity tangent projected onto the surface plane for vertical rain runoff.
    let down = vec3f(0.0, -1.0, 0.0);
    let grav_proj = down - n_ws * dot(n_ws, down);
    let grav_len = length(grav_proj);
    let flow_dir = select(vec3f(1.0, 0.0, 0.0), grav_proj / max(grav_len, 1e-4), grav_len > 1e-3);

    // Anisotropic drip coordinates stretched vertically along gravity so streaks flow plausibly.
    let drip_coord = vec3f(p_m.x * 5.2, p_m.y * 1.15, p_m.z * 5.2);
    let streak_a = bz_fbm3(drip_coord + vec3f(0.0, 1.3, 0.0), seed + 1709u, 3u);
    let streak_b = bz_vnoise3(vec3f(p_m.x * 13.5, p_m.y * 2.4, p_m.z * 13.5), seed + 1877u);
    let drip_trail = smoothstep(0.46, 0.78, 0.68 * streak_a + 0.32 * streak_b)
        * smoothstep(0.10, 0.65, grav_len);

    // Broad cast-alloy tarnish zones (keeps 45-60% quiet bronze/cuprite faces).
    let macro_age = bz_fbm3(p_m * 1.85, seed + 2011u, 3u);
    let fine_age = bz_vnoise3(p_m * 6.8, seed + 2203u);

    // Subtle foundry seam line distance (drives local chloride accumulation near joints).
    let seam_wave = abs(sin((p_m.x * 1.3 + p_m.z * 1.1 + 0.35 * (macro_age - 0.5)) * 2.1));
    let d_seam_m = seam_wave * 0.45;
    let seam_band = exp(-d_seam_m / 0.032) * 0.42;

    // Sky-facing upward pockets hold rain puddles; undersides trap humid salt condensation.
    let up_pool = smoothstep(0.32, 0.88, n_ws.y) * smoothstep(0.42, 0.74, macro_age);
    let under_trap = smoothstep(0.05, -0.58, n_ws.y) * (0.45 + 0.55 * shelter);

    // Exposed rims, edges, and chamfers stay wiped bright by weather and hands.
    let rub_mask = saturate(
        rub_amt * smoothstep(0.18, 0.82, edge_wear + 0.16 * (fine_age - 0.5))
        * (1.0 - 0.55 * shelter)
    );

    // Chloride verdigris prefers sheltered recesses, rain-drip tracks, seams, and pooled ledges.
    let verdigris_drive = patina_amt * (
        0.58 * shelter
        + 0.44 * drip_trail * (0.55 + 0.45 * salt_amt)
        + 0.34 * up_pool * (0.5 + 0.5 * salt_amt)
        + 0.32 * under_trap
        + 0.24 * seam_band
        + 0.22 * (macro_age - 0.46)
    );
    let verdigris_mask = saturate(smoothstep(0.24, 0.70, verdigris_drive) * (1.0 - 0.92 * rub_mask));

    // Cuprite/tenorite dark brown tarnish lives in mid-zones between golden bronze and verdigris.
    let cuprite_drive = (0.58 + 0.42 * patina_amt) * (0.42 + 0.45 * macro_age + 0.35 * shelter + 0.20 * drip_trail);
    let cuprite_mask = saturate(smoothstep(0.28, 0.74, cuprite_drive) * (1.0 - 0.88 * rub_mask));

    // Pale sea-salt rim marks the retreating meniscus between wet verdigris and dark cuprite.
    let salt_rim = saturate(salt_amt * exp(-pow((verdigris_mask - 0.34) / 0.14, 2.0))
        * (0.45 + 0.55 * drip_trail) * (1.0 - rub_mask));

    let gold_mean = vec3f(0.94, 0.72, 0.38);
    let cuprite_mean = vec3f(0.15, 0.092, 0.058);
    let verdigris_mean = vec3f(0.19, 0.61, 0.52);
    let albedo_mean = mix(mix(gold_mean, cuprite_mean, cuprite_mask), verdigris_mean, verdigris_mask);

    let r_base = mix(mix(0.20, 0.48, cuprite_mask), 0.84, verdigris_mask);
    let seam_t = normalize(cross(n_ws, vec3f(0.0, 1.0, 0.0)) + vec3f(1e-4, 0.0, 0.0));
    return ContinuumBronzeMacro(
        d_seam_m, seam_t, plate_id, flow_dir, rub_mask,
        albedo_mean, r_base, verdigris_mask, n_ws, 0.0,
        rub_mask, cuprite_mask, verdigris_mask, salt_rim
    );
}

// Full 3-scale Causal Continuum evaluation for Patinated Cast Bronze & Verdigris.
fn continuum_bronze_surface(
    p_m: vec3f,
    n_ws: vec3f,
    fp: MaterialFootprint,
    controls: vec4f,
    edge_wear: f32,
    shelter: f32,
    aniso_dir: vec3f,
    plate_id: u32
) -> ContinuumBronzeSurface {
    let seed = u32(max(controls.w, 0.0));
    let macro_s = continuum_bronze_macro(p_m, n_ws, controls, edge_wear, shelter, plate_id);

    // Build orthonormal tangent frame aligned to the manufactured/rubbed direction.
    var t_ws = aniso_dir - n_ws * dot(n_ws, aniso_dir);
    let t_len = length(t_ws);
    if t_len > 1e-4 {
        t_ws /= t_len;
    } else {
        t_ws = continuum_surface_frame(n_ws)[0];
    }
    let b_ws = cross(n_ws, t_ws);
    let frame_ts = continuum_surface_frame(n_ws);

    // Layer 2: Prebaked 2x256^2 linear-moment pyramid sampled triplanarly per cast plate.
    let bank0 = continuum_tri_sample_meso(
        0u, p_m, n_ws, fp, BRONZE_PITCH_M, BRONZE_GAIN, seed, macro_s.plate_id, true, true
    );
    let bank1 = continuum_tri_sample_meso(
        1u, p_m, n_ws, fp, BRONZE_PITCH_M, BRONZE_GAIN, seed, macro_s.plate_id, true, true
    );

    // Couple donor blending causally to macro verdigris + sand-pit susceptibility.
    let local_verd = saturate(macro_s.verdigris_mask * (0.62 + 0.58 * bank0.pigment_phase.a)
        + 0.14 * bank1.pigment_phase.a * macro_s.verdigris_mask);
    let local_cup = saturate(macro_s.cuprite_mask * (0.72 + 0.45 * bank0.pigment_phase.a)
        * (1.0 - 0.85 * macro_s.rub_mask));
    let tex = continuum_mix(bank0, bank1, local_verd);
    let mom = continuum_reconstruct_moments(tex);

    // Layer 3: Band-gated analytic micro detail (skipped automatically when unresolved).
    var micro_slope_ts = vec2f(0.0);
    var micro_loss = 0.0;
    var micro_tint = 0.0;

    // 3a. Directional hand-rubbed/lathe micro-brushing streaks on exposed golden bronze rims.
    let f_brush_min = 95.0;
    let f_brush_max = 360.0;
    let brush_gain = continuum_band_gain(fp.min_axis_m, f_brush_min, f_brush_max);
    let brush_amp = 0.095 * (0.28 + 0.72 * macro_s.rub_mask) * (1.0 - 0.75 * local_verd);
    if brush_gain > 0.0 && brush_amp > 0.005 {
        let u_along = dot(p_m, t_ws);
        let v_across = dot(p_m, b_ws);
        let b1 = bz_vnoise3(vec3f(u_along * 22.0, v_across * 280.0, f32(plate_id) * 1.7), seed + 3001u) - 0.5;
        let b2 = bz_vnoise3(vec3f(u_along * 46.0, v_across * 540.0, f32(plate_id) * 3.1), seed + 3191u) - 0.5;
        let streak = 0.65 * b1 + 0.35 * b2;
        let streak_dir_ws = b_ws * (brush_amp * brush_gain * streak * 2.2);
        micro_slope_ts += vec2f(dot(streak_dir_ws, frame_ts[0]), dot(streak_dir_ws, frame_ts[1]));
        micro_tint += streak * brush_gain * 0.08 * macro_s.rub_mask;
    }
    // Cubic value noise contributes (26/35)^3 / 12 per independent field.
    // The brush has one slope axis with two weighted streaks.
    micro_loss += 0.09011 * brush_amp * brush_amp * (1.0 - brush_gain * brush_gain);

    // 3b. Chalky crystalline micro-grit inside verdigris crust pockets.
    let f_grit_min = 120.0;
    let f_grit_max = 420.0;
    let grit_gain = continuum_band_gain(fp.min_axis_m, f_grit_min, f_grit_max);
    let grit_amp = 0.14 * local_verd;
    if grit_gain > 0.0 && grit_amp > 0.005 {
        let g1 = bz_vnoise3(p_m * 310.0, seed + 3511u) - 0.5;
        let g2 = bz_vnoise3(p_m * 310.0 + vec3f(7.3, 2.1, 5.9), seed + 3617u) - 0.5;
        micro_slope_ts += vec2f(g1, g2) * (grit_amp * grit_gain * 2.4);
        micro_tint += (g1 + g2) * 0.06 * grit_gain * local_verd;
    }
    // Grit contributes two independent slope components at gain 2.4.
    micro_loss += 0.39354 * grit_amp * grit_amp * (1.0 - grit_gain * grit_gain);

    // Single variance ledger: combine meso moment covariance + rejected micro slope variance.
    let r_base_folded = continuum_fold_residual_variance(mom.r_eff, micro_loss);

    // Reduce meso slope perturbation slightly on heavily rubbed mirror-like rims so edges gleam cleanly.
    let meso_strength = mix(1.0, 0.28, macro_s.rub_mask * (1.0 - local_verd));
    let combined_slope = mom.mu * meso_strength + micro_slope_ts;
    let detail_ts = normalize(vec3f(-combined_slope, 1.0));
    let normal_ws = normalize(frame_ts * detail_ts);

    // Reproject brushing tangent onto the final perturbed normal plane (never distort anisotropy).
    let t_final = normalize(t_ws - normal_ws * dot(normal_ws, t_ws));

    // Optical phases:
    // 1) Rubbed architectural bronze: bright warm gold metallic (high conductor reflectance).
    let gold_albedo = vec3f(0.95, 0.72, 0.37) * (1.0 + 0.18 * bank0.pigment_phase.rgb + micro_tint);
    let gold_f0 = clamp(gold_albedo, vec3f(0.65, 0.45, 0.20), vec3f(0.99, 0.86, 0.55));
    // 2) Dark cuprite/tenorite tarnish: deep espresso-bronze with muted metallic residual.
    let cuprite_albedo = vec3f(0.145, 0.088, 0.056) * (1.0 + 0.48 * bank0.pigment_phase.rgb);
    let cuprite_f0 = vec3f(0.36, 0.22, 0.13);
    // 3) Matte chalky turquoise-green chloride verdigris (strictly dielectric, zero metalness).
    let verd_deep = vec3f(0.12, 0.43, 0.39);
    let verd_chalk = vec3f(0.24, 0.67, 0.56);
    let salt_color = vec3f(0.64, 0.78, 0.71);
    var verd_albedo = mix(verd_deep, verd_chalk, saturate(0.35 + 0.55 * tex.pigment_phase.a + 0.6 * tex.pigment_phase.g));
    verd_albedo = mix(verd_albedo, salt_color, saturate(macro_s.salt_rim * 0.55 + tex.second_mask.w * 0.28 * local_verd));
    verd_albedo = saturate(verd_albedo * (1.0 + 0.55 * bank1.pigment_phase.rgb + micro_tint));

    // Layering: base bronze -> cuprite tarnish -> chalky verdigris crust.
    let bronze_to_cup_metal = mix(1.0, 0.38, local_cup);
    let metalness = mix(bronze_to_cup_metal, 0.0, local_verd);
    // Coverage already includes the 62% dielectric share of exposed cuprite.
    let diffuse_albedo = (1.0 - local_verd) * (0.62 * local_cup) * cuprite_albedo + local_verd * verd_albedo;
    let f0 = mix(mix(gold_f0, cuprite_f0, local_cup), vec3f(0.042), local_verd);

    // Anisotropic roughness: crisp hand-rubbed rims stretch highlight perpendicular to brushing tangent.
    let r_rub = clamp(mix(0.17, 0.28, 1.0 - macro_s.rub_mask) + 0.35 * max(0.0, r_base_folded - 0.32), 0.14, 0.48);
    let r_cup = clamp(mix(0.42, 0.56, r_base_folded), 0.34, 0.68);
    let r_verd = clamp(mix(0.76, 0.92, r_base_folded), 0.70, 0.96);
    let r_iso = mix(mix(r_rub, r_cup, local_cup), r_verd, local_verd);
    // Anisotropy fades out cleanly as surface turns chalky matte verdigris.
    let aniso_strength = macro_s.rub_mask * (1.0 - local_verd) * mix(0.58, 0.34, local_cup);
    // Reciprocal stretches preserve the geometric mean before limiting.
    let asp = 1.0 + 1.50 * aniso_strength;
    let sqrt_asp = sqrt(asp);
    let rough_t = clamp(r_iso / sqrt_asp, 0.11, 0.96);
    let rough_b = clamp(r_iso * sqrt_asp, 0.11, 0.97);

    // Subtle powdery retro-sheen only on chalky verdigris pockets.
    let sheen = vec3f(0.16, 0.24, 0.22) * local_verd * (0.4 + 0.6 * macro_s.salt_rim);
    let ao_micro = mix(1.0, clamp(0.72 + 0.28 * (1.0 - bank0.pigment_phase.a), 0.58, 1.0), 0.55);

    return ContinuumBronzeSurface(
        diffuse_albedo, f0, metalness, normal_ws, t_final, rough_t, rough_b,
        sheen, local_verd, local_cup, macro_s.rub_mask, ao_micro
    );
}

// Fast, energy-conserving anisotropic GGX with correlated Smith visibility (zero LUT loops).
fn bz_aniso_brdf(n: vec3f, t: vec3f, v: vec3f, l: vec3f, s: ContinuumBronzeSurface) -> vec3f {
    let nv = dot(n, v);
    let nl = dot(n, l);
    if nv <= 1e-4 || nl <= 1e-4 { return vec3f(0.0); }
    let b = cross(n, t);
    let h = normalize(v + l);
    let nh = max(dot(n, h), 1e-4);
    let vh = saturate(0.5 * (dot(v, h) + dot(l, h)));

    let ax = max(0.015, s.rough_t * s.rough_t);
    let ay = max(0.015, s.rough_b * s.rough_b);

    let th = dot(t, h);
    let bh = dot(b, h);
    let tv = dot(t, v);
    let bv = dot(b, v);
    let tl = dot(t, l);
    let bl = dot(b, l);

    let denom_d = (th * th) / (ax * ax) + (bh * bh) / (ay * ay) + nh * nh;
    let d_ggx = 1.0 / max(BRONZE_PI * ax * ay * denom_d * denom_d, 1e-6);

    let lam_v = nl * length(vec3f(ax * tv, ay * bv, nv));
    let lam_l = nv * length(vec3f(ax * tl, ay * bl, nl));
    let vis = 0.5 / max(lam_v + lam_l, 1e-5);

    // Keep the anisotropic single scatter. Approximate its directional
    // energy with the equal-area isotropic lobe for both paths.
    let f0_c = saturate(s.f0);
    let fresnel = mix(f0_c, vec3f(1.0), pow(1.0 - vh, 5.0));
    let r_geom = sqrt(s.rough_t * s.rough_b);
    let energy = continuum_ggx_energy(nv, nl, r_geom, f0_c);
    let spec = fresnel * (d_ggx * vis) + energy.spec_ms;

    // Reserve a share of the transmitted diffuse energy for powder sheen.
    let sheen_budget = clamp(s.sheen * 0.08, vec3f(0.0), vec3f(0.5));
    let diff = (s.albedo * (vec3f(1.0) - sheen_budget)) * energy.trans_d / BRONZE_PI;
    let graze = pow(saturate(1.0 - nv) * saturate(1.0 - nl), 1.5);
    let powder = (s.sheen * (0.35 / BRONZE_PI)) * graze * energy.trans_d;
    return max(vec3f(0.0), diff + spec + powder);
}

// Convenience single-light evaluation including N.L and micro-cavity attenuation.
fn continuum_bronze_shade(n: vec3f, v: vec3f, l: vec3f, radiance: vec3f, s: ContinuumBronzeSurface) -> vec3f {
    let nl = max(dot(n, l), 0.0);
    if nl <= 0.0 { return vec3f(0.0); }
    return bz_aniso_brdf(n, s.tangent, v, l, s) * radiance * nl * mix(1.0, s.ao_micro, 0.35);
}
