// Loft Continuum Material: Acid-Etched Pattern-Welded Damascus Steel
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
//
// Physical substrate & forming history:
//   Forge-welded alternating billets of high-carbon steel (1095) and nickel-alloy
//   steel (15N20) folded, twisted/dimpled under power hammers, ground flat/beveled,
//   and immersed in ferric chloride (FeCl3). High-carbon bands etch deeply into
//   matte charcoal-grey pearlite/martensite troughs while nickel-rich bands resist
//   acid attack and stand proud (~12-40 um) as bright satin silver ribbons.
//   A final longitudinal whetstone pass leaves fine directional honing marks across
//   proud crests, polishing the nickel ridges smoother and sharper than the etched
//   troughs.
//
// 3-scale Causal Continuum contract:
//   1. Macro (0.05-20 m, live 3D rest coordinates): continuous billet distortion
//      (raindrop-ladder / twisted star / flowing waves), chamfer/bevel wear zones,
//      forge-weld seam proximity, and honing tangent flow.
//   2. Meso (0.25-64 mm, 2x256^2 linear-moment pyramid):
//        Bank 0 = fresh acid-etched & satin-honed Damascus (crisp stepped bevels,
//                 bright nickel crests, pearlite micro-etched carbon valleys,
//                 fine whetstone honing streaks).
//        Bank 1 = weathered / lightly scaled Damascus (deeper FeCl3 magnetite
//                 pitting in troughs, tarnished oxide film, softened crests).
//   3. Micro (< 1.5 mm, band-gated analytic): crisp honing micro-striations and
//      etched bevel edge chatter strictly gated via continuum_band_gain, with
//      rejected slope variance folded once into roughness via
//      continuum_fold_residual_variance.

const DAMASCUS_PI = 3.14159265359;
const DAMASCUS_TAU = 6.28318530718;
const DAMASCUS_SPAN_M = 0.064;
const DAMASCUS_PITCH_M = 0.00025;
const DAMASCUS_GAIN = 0.55;

struct ContinuumDamascusMacro {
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
    etch_depth: f32,
    hone_mask: f32,
    tarnish_mask: f32,
    ribbon_grad_ws: vec3f,
}

struct ContinuumDamascusSurface {
    albedo: vec3f,
    f0: vec3f,
    metalness: f32,
    normal: vec3f,
    tangent: vec3f,
    rough_t: f32,
    rough_b: f32,
    nickel_mask: f32,
    etch_trough: f32,
    hone_signal: f32,
    ao_micro: f32,
    sheen: vec3f,
}

fn dm_hash1(x: u32) -> f32 {
    return f32(continuum_hash(x) >> 8u) / 16777216.0;
}

fn dm_hash2(p: vec2i, seed: u32) -> f32 {
    let q = bitcast<vec2u>(p);
    let h = continuum_hash(continuum_hash(q.x ^ seed) ^ continuum_hash(q.y + 0x9e3779b9u));
    return f32(h >> 8u) / 16777216.0;
}

fn dm_hash3(p: vec3i, seed: u32) -> f32 {
    let q = bitcast<vec3u>(p);
    let h = continuum_hash(continuum_hash(q.x ^ seed) ^ continuum_hash(q.y + 0x9e3779b9u) ^ continuum_hash(q.z + 0x85ebca6bu));
    return f32(h >> 8u) / 16777216.0;
}

// Smooth periodic 2D value noise on [0, period) so donor banks tile C1-seamlessly.
fn dm_pnoise2(uv: vec2f, period: i32, seed: u32) -> f32 {
    let p = uv * f32(period);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let i0 = ((i % period) + period) % period;
    let i1 = (i0 + vec2i(1, 1)) % period;
    let c00 = dm_hash2(vec2i(i0.x, i0.y), seed);
    let c10 = dm_hash2(vec2i(i1.x, i0.y), seed);
    let c01 = dm_hash2(vec2i(i0.x, i1.y), seed);
    let c11 = dm_hash2(vec2i(i1.x, i1.y), seed);
    return mix(mix(c00, c10, u.x), mix(c01, c11, u.x), u.y);
}

fn dm_pfbm2(uv: vec2f, base_period: i32, seed: u32, octaves: u32) -> f32 {
    var sum = 0.0;
    var norm = 0.0;
    var amp = 0.5;
    var per = base_period;
    for (var i = 0u; i < octaves; i++) {
        sum += amp * dm_pnoise2(uv, per, seed + i * 1973u);
        norm += amp;
        per *= 2;
        amp *= 0.5;
    }
    return sum / max(norm, 1e-5);
}

fn dm_vnoise3(p: vec3f, seed: u32) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let c000 = dm_hash3(i + vec3i(0, 0, 0), seed);
    let c100 = dm_hash3(i + vec3i(1, 0, 0), seed);
    let c010 = dm_hash3(i + vec3i(0, 1, 0), seed);
    let c110 = dm_hash3(i + vec3i(1, 1, 0), seed);
    let c001 = dm_hash3(i + vec3i(0, 0, 1), seed);
    let c101 = dm_hash3(i + vec3i(1, 0, 1), seed);
    let c011 = dm_hash3(i + vec3i(0, 1, 1), seed);
    let c111 = dm_hash3(i + vec3i(1, 1, 1), seed);
    let x00 = mix(c000, c100, u.x);
    let x10 = mix(c010, c110, u.x);
    let x01 = mix(c001, c101, u.x);
    let x11 = mix(c011, c111, u.x);
    return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z);
}

fn dm_fbm3(p: vec3f, seed: u32, octaves: u32) -> f32 {
    var sum = 0.0;
    var norm = 0.0;
    var amp = 0.5;
    var q = p;
    for (var i = 0u; i < octaves; i++) {
        sum += amp * dm_vnoise3(q, seed + i * 2663u);
        norm += amp;
        q = mat3x3f(
            vec3f(0.80, 0.60, 0.00),
            vec3f(-0.48, 0.64, 0.60),
            vec3f(0.36, -0.48, 0.80)
        ) * q * 2.04 + vec3f(7.1, 13.7, 4.3);
        amp *= 0.5;
    }
    return sum / max(norm, 1e-5);
}

// Smooth folded billet phase on periodic UV [0, 1)^2.
// Models actual forge-welding operations:
//   0 = Raindrop-ladder (harmonic fullering bars + stamped circular dimples)
//   1 = Twisted star (helical counter-rotated square billet layers)
//   2 = Flowing forge waves (sweeping liquid topography from cross-pein forging)
struct DmDonorSample {
    height_m: f32,
    nickel: f32,
    hone: f32,
    pit: f32,
    tint: vec3f,
}

fn dm_step_profile(wave: f32, edge_w: f32) -> f32 {
    // Acid etching yields crisp flat-topped nickel plateaus and concave carbon troughs.
    // Smooth cubic transition preserves finite gradients for moment baking.
    return smoothstep(-edge_w, edge_w, wave);
}

fn dm_periodic_phase(uv: vec2f, seed: u32, pattern_id: u32) -> f32 {
    let a = uv * DAMASCUS_TAU;
    let ph0 = DAMASCUS_TAU * dm_hash1(seed + 17u);
    let ph1 = DAMASCUS_TAU * dm_hash1(seed + 73u);
    let ph2 = DAMASCUS_TAU * dm_hash1(seed + 151u);

    // Subtle organic hand-forged wobble using low-order periodic noise.
    let w1 = dm_pfbm2(uv, 2, seed + 307u, 2u) - 0.5;
    let w2 = dm_pfbm2(uv + vec2f(0.37, 0.61), 4, seed + 619u, 2u) - 0.5;

    var coord: f32;
    if pattern_id == 0u {
        // Raindrop-ladder: parallel billets displaced by periodic fullered grooves and dimple wells.
        let ladder = 0.28 * sin(a.x * 2.0 + ph0) + 0.12 * cos(a.x * 4.0 - ph1);
        let d1 = vec2f(sin(a.x * 2.0 + ph1), sin(a.y * 2.0 + ph2));
        let raindrop = 0.42 * exp(-2.2 * dot(d1, d1));
        let d2 = vec2f(cos(a.x * 2.0 - ph0), cos(a.y * 2.0 + ph1));
        let raindrop2 = -0.34 * exp(-2.5 * dot(d2, d2));
        coord = uv.y * 5.0 + ladder + raindrop + raindrop2 + 0.42 * w1 + 0.16 * w2;
    } else if pattern_id == 1u {
        // Twisted star: intersecting diagonal folds creating sharp star rosettes.
        let s1 = sin(a.x * 2.0 + ph0) * cos(a.y * 2.0 + ph1);
        let s2 = cos(a.x * 1.0 - a.y * 1.0 + ph2);
        let twist = 0.55 * sin(a.x + ph0) * sin(a.y + ph1);
        coord = uv.y * 4.0 + uv.x * 1.0 + 0.85 * s1 + 0.42 * s2 + 0.35 * twist + 0.38 * w1 + 0.14 * w2;
    } else {
        // Flowing forge waves: liquid sinuous damask bands with counter-flowing eddies.
        let eddy1 = 0.52 * sin(a.x * 1.0 + 0.9 * sin(a.y * 1.0 + ph0) + ph1);
        let eddy2 = 0.28 * cos(a.x * 2.0 - a.y * 1.0 + 0.65 * cos(a.y * 2.0 + ph2));
        let shear = 0.18 * sin(a.y * 3.0 + a.x * 1.0 + ph0);
        coord = uv.y * 5.0 + uv.x * 1.0 + eddy1 + eddy2 + shear + 0.48 * w1 + 0.20 * w2;
    }
    return coord * DAMASCUS_TAU;
}

fn dm_donor_eval(uv: vec2f, seed: u32, etch_depth: f32, pattern_id: u32, tarnished: bool) -> DmDonorSample {
    let phase = dm_periodic_phase(uv, seed, pattern_id);
    // Primary billet strata + subtle secondary sub-layer ripple (real folded billets have
    // a slight asymmetry between bright 15N20 nickel width and dark 1095 carbon width).
    let primary = sin(phase);
    let sub_fold = 0.18 * sin(phase * 2.0 + 0.55) + 0.08 * cos(phase * 3.0 - 0.35);
    let wave = primary + sub_fold;

    // Etch step sharpness increases with acid dwell time; weathered banks eat slightly wider.
    let edge_w = mix(0.28, 0.14, etch_depth) + select(0.0, 0.05, tarnished);
    let nickel = dm_step_profile(wave + 0.08, edge_w);

    // Subtle secondary dark hairline right along weld diffusion boundary (carbon migration halo).
    let halo = exp(-pow((wave + 0.08) / max(edge_w * 1.25, 0.08), 2.0));

    // Topographical etch relief in metres (~12-42 um real FeCl3 etch step, amplified slightly
    // for dramatic studio raking macro fidelity while staying physically believable).
    let max_step_m = mix(0.000018, 0.000058, etch_depth) * select(1.0, 1.32, tarnished);
    let dome = 0.10 * max(0.0, wave) * nickel;
    var h_m = (nickel + dome) * max_step_m;

    // Fine longitudinal whetstone honing grooves along U (exact periodic wrapping on both axes).
    let hone_a = dm_pnoise2(vec2f(uv.x, uv.y * 4.0), 16, seed + 1301u) - 0.5;
    let hone_b = dm_pnoise2(vec2f(uv.x, uv.y * 8.0), 16, seed + 2207u) - 0.5;
    let hone_wave = 0.60 * hone_a + 0.40 * hone_b;
    // Proud nickel ridges catch clean honing lines; etched carbon valleys retain rougher acid pits.
    let hone_amp_m = select(0.0000045, 0.0000028, tarnished) * mix(0.32, 1.0, nickel);
    h_m += hone_wave * hone_amp_m;

    // Acid-etch pearlite micro-pitting concentrated in high-carbon troughs (1 - nickel).
    let pit_coarse = dm_pfbm2(uv, 16, seed + 4001u, 2u);
    let pit_fine = dm_pnoise2(uv, 64, seed + 5113u);
    let pit_raw = saturate((0.62 - pit_coarse) * 1.9) * (0.45 + 0.55 * pit_fine);
    let pit = pit_raw * (1.0 - nickel * 0.86) * select(0.75, 1.30, tarnished);
    h_m -= pit * select(0.000010, 0.000018, tarnished);

    // Subtle alloy banding variation inside each steel lamina (residual tint centered at 0).
    let alloy_var = dm_pfbm2(uv + vec2f(0.19, 0.43), 8, seed + 7001u, 2u) - 0.5;
    let crest_sheen = mix(-0.14, 0.14, nickel) * (0.55 + 0.45 * hone_a);
    let trough_dark = -pit * select(0.28, 0.42, tarnished) - halo * select(0.18, 0.25, tarnished);
    let tint_scalar = clamp(0.16 * alloy_var + crest_sheen + trough_dark, -0.48, 0.48);
    // Warm-charcoal FeCl3 trough tint vs cool bright silver nickel tint.
    let tint = mix(
        vec3f(tint_scalar * 0.96, tint_scalar * 0.99, tint_scalar * 1.05),
        vec3f(tint_scalar * 1.05, tint_scalar * 1.00, tint_scalar * 0.90),
        select(0.0, 0.35, tarnished) * (1.0 - nickel)
    );

    let hone_mask = saturate(0.5 + hone_wave * 2.4) * mix(0.25, 1.0, nickel);
    return DmDonorSample(h_m, nickel, hone_mask, pit, tint);
}

// Deposit entry point producing linear ContinuumTexel for bank 0 (fresh) or bank 1 (tarnished).
fn continuum_damascus_donor(uv: vec2f, seed: u32, etch_depth: f32, pattern_id: u32,
                            base_rough: f32, pitch_m: f32, tarnished: bool) -> ContinuumTexel {
    let e = 0.5 / 256.0;
    let step_m = 2.0 * e * (256.0 * pitch_m);
    let c = dm_donor_eval(uv, seed, etch_depth, pattern_id, tarnished);
    let hx0 = dm_donor_eval(fract(uv - vec2f(e, 0.0)), seed, etch_depth, pattern_id, tarnished).height_m;
    let hx1 = dm_donor_eval(fract(uv + vec2f(e, 0.0)), seed, etch_depth, pattern_id, tarnished).height_m;
    let hy0 = dm_donor_eval(fract(uv - vec2f(0.0, e)), seed, etch_depth, pattern_id, tarnished).height_m;
    let hy1 = dm_donor_eval(fract(uv + vec2f(0.0, e)), seed, etch_depth, pattern_id, tarnished).height_m;
    let slope = clamp(vec2f(hx1 - hx0, hy1 - hy0) / max(step_m, 1e-6), vec2f(-4.5), vec2f(4.5));

    // Perceptual roughness: satin nickel crests stay crisp; FeCl3 carbon valleys etch matte.
    let r_nickel = clamp(base_rough * select(0.76, 1.12, tarnished), 0.12, 0.55);
    let r_carbon = clamp(base_rough * select(1.88, 2.38, tarnished) + 0.11 * c.pit, 0.30, 0.78);
    let r_local = mix(r_carbon, r_nickel, c.nickel);
    let r4 = r_local * r_local * r_local * r_local;

    return ContinuumTexel(
        vec4f(c.tint, c.nickel),
        vec4f(slope, c.height_m * 1000.0, r4),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.hone)
    );
}

// 3D volumetric pattern-welded billet coordinate -> continuous layer height & gradient
// across curved horns, waist flutes, and angled blade bevels with zero seam tears.
struct DmBilletEval {
    wave: f32,
    grad_ws: vec3f,
    nickel: f32,
    halo: f32,
    edge_dist_m: f32,
}

fn dm_billet_scalar(p_m: vec3f, seed: u32, pattern_id: u32, billet_scale: f32) -> f32 {
    let q = p_m * billet_scale;
    let ph0 = DAMASCUS_TAU * dm_hash1(seed + 101u);
    let ph1 = DAMASCUS_TAU * dm_hash1(seed + 233u);

    // Smooth forge-welded laminar stack (primarily stacked through Z/Y with gentle drift).
    let n1 = dm_fbm3(q * 0.42 + vec3f(1.3, 2.1, 0.7), seed + 503u, 3u) - 0.5;
    let n2 = dm_fbm3(q * 1.05 + vec3f(4.2, -1.7, 3.1), seed + 887u, 2u) - 0.5;

    var stack_coord: f32;
    if pattern_id == 0u {
        // Raindrop-ladder: parallel layers pinched into bullseye drops + ladder ribs.
        let rib = 0.65 * sin(q.x * 2.4 + ph0) + 0.32 * cos(q.x * 4.8 + ph1);
        let drop = 0.72 * sin(q.x * 3.1 + 1.1 * n1) * cos(q.z * 3.1 - 0.9 * n2);
        stack_coord = q.y * 4.2 + 0.85 * q.z + 0.45 * rib + 0.68 * drop + 2.15 * n1 + 0.65 * n2;
    } else if pattern_id == 1u {
        // Twisted star: helical torsional twist along X axis.
        let ang = q.x * 1.85 + ph0;
        let ca = cos(ang);
        let sa = sin(ang);
        let ry = ca * q.y - sa * q.z;
        let rz = sa * q.y + ca * q.z;
        let star = 0.58 * sin(ry * 2.8) * cos(rz * 2.8);
        stack_coord = (abs(ry) + abs(rz)) * 2.6 + star + 1.85 * n1 + 0.58 * n2;
    } else {
        // Flowing liquid forge waves: dramatic undulating topographical ribbons.
        let swirl_a = 1.15 * sin(q.x * 1.75 + 1.45 * sin(q.z * 1.35 + ph0) + ph1);
        let swirl_b = 0.72 * cos(q.z * 2.25 - 0.85 * q.x + 1.2 * cos(q.y * 1.8 + ph0));
        let eddy = 0.45 * sin((q.x + q.z) * 2.9 + 2.2 * n1);
        stack_coord = q.y * 4.6 + q.z * 1.35 + swirl_a + swirl_b + eddy + 2.40 * n1 + 0.72 * n2;
    }
    return stack_coord * 2.35;
}

fn dm_eval_billet(p_m: vec3f, seed: u32, pattern_id: u32, etch_depth: f32, billet_scale: f32) -> DmBilletEval {
    let eps = 0.0008;
    let ph = dm_billet_scalar(p_m, seed, pattern_id, billet_scale);
    let px = dm_billet_scalar(p_m + vec3f(eps, 0.0, 0.0), seed, pattern_id, billet_scale);
    let py = dm_billet_scalar(p_m + vec3f(0.0, eps, 0.0), seed, pattern_id, billet_scale);
    let pz = dm_billet_scalar(p_m + vec3f(0.0, 0.0, eps), seed, pattern_id, billet_scale);

    // Rich harmonic profile mimics flat-ground layers cutting obliquely through folded steel.
    let wave = sin(ph) + 0.19 * sin(ph * 2.0 + 0.62) + 0.07 * cos(ph * 3.0 - 0.30);
    let dw = (cos(ph) + 0.38 * cos(ph * 2.0 + 0.62) - 0.21 * sin(ph * 3.0 - 0.30));
    let grad_ph = vec3f(px - ph, py - ph, pz - ph) / eps;
    let grad_wave = dw * grad_ph;

    let edge_w = mix(0.32, 0.15, etch_depth);
    let nickel = dm_step_profile(wave + 0.06, edge_w);
    let halo = exp(-pow((wave + 0.06) / max(edge_w * 1.15, 0.09), 2.0));
    let g_len = max(length(grad_wave), 1e-3);
    let edge_dist_m = abs(wave + 0.06) / g_len;

    return DmBilletEval(wave, grad_wave, nickel, halo, edge_dist_m);
}

// Compute causal Macro state for a point in part-local or world rest metres.
fn continuum_damascus_macro(
    p_m: vec3f,
    ng: vec3f,
    hone_axis_ws: vec3f,
    seed: u32,
    plate_id: u32,
    pattern_id: u32,
    etch_depth: f32,
    wear: f32,
    base_rough: f32,
    billet_scale: f32
) -> ContinuumDamascusMacro {
    let b = dm_eval_billet(p_m, seed, pattern_id, etch_depth, billet_scale);
    let tangent_proj = hone_axis_ws - ng * dot(ng, hone_axis_ws);
    let fallback = continuum_surface_frame(ng)[0];
    let flow_dir = normalize(select(fallback, tangent_proj, dot(tangent_proj, tangent_proj) > 1e-8));

    let seam_proj = cross(ng, b.grad_ws);
    let seam_tangent = normalize(select(flow_dir, seam_proj, dot(seam_proj, seam_proj) > 1e-8));

    // Organic wear & tarnish pockets driven by low-frequency oxidation history.
    let pat_n = dm_fbm3(p_m * 7.5 + vec3f(2.4, -1.3, 0.9), seed + 9011u, 3u);
    let wear_mask = saturate(wear * (0.55 + 0.85 * pat_n) + 0.18 * (1.0 - b.nickel));
    let tarnish_mask = saturate(wear_mask * (1.0 - 0.55 * b.nickel));

    // Macro band-step tangent slope perturbation keeps etched ribbons visibly sculpted at macro distance.
    let step_grad = b.grad_ws - ng * dot(ng, b.grad_ws);
    let step_amp = mix(0.00004, 0.00013, etch_depth) * b.halo;
    let step_vec = step_grad * step_amp * 28.0;
    let step_len = length(step_vec);
    let step_safe = step_vec * (min(step_len, 0.28) / max(step_len, 1e-6));
    let macro_n = normalize(ng - step_safe);

    let mean_albedo = mix(vec3f(0.085, 0.090, 0.098), vec3f(0.84, 0.86, 0.89), b.nickel);
    let r_base = mix(base_rough * 1.92, base_rough * 0.78, b.nickel);

    return ContinuumDamascusMacro(
        b.edge_dist_m,
        seam_tangent,
        plate_id,
        flow_dir,
        wear_mask,
        mean_albedo,
        r_base,
        b.nickel,
        macro_n,
        b.nickel * mix(0.000025, 0.000060, etch_depth),
        etch_depth,
        b.halo,
        tarnish_mask,
        b.grad_ws
    );
}

// Evaluate complete 3-scale Causal Continuum Damascus surface.
// Reads both baked donors (bank 0 fresh + bank 1 tarnished) via continuum_tri_sample_meso,
// reconstructs linear slope moments once, couples macro 3D billet swirls with meso acid-etch
// relief, and applies band-gated whetstone honing micro-scratches.
fn continuum_damascus_surface(
    p_m: vec3f,
    ng: vec3f,
    fp: MaterialFootprint,
    hone_axis_ws: vec3f,
    controls: vec4f,      // (etch_depth, wear, hone_strength, seed)
    style: vec4f,         // (pattern_id, base_rough, billet_scale_override, exposure_polish)
    plate_id: u32,
    edge_polish: f32      // 0 normal face, 1 worn/burnished sharp ridge or bevel
) -> ContinuumDamascusSurface {
    let etch_depth = clamp(controls.x, 0.0, 1.0);
    let wear = clamp(controls.y, 0.0, 1.0);
    let hone_strength = clamp(controls.z, 0.0, 1.0);
    let seed = u32(max(0.0, floor(controls.w + 0.5))) ^ continuum_hash(plate_id * 2654435761u + 37u);
    let pattern_id = u32(clamp(floor(style.x + 0.5), 0.0, 2.0));
    let base_rough = clamp(style.y, 0.12, 0.42);
    let billet_scale = select(style.z, 18.0, style.z <= 0.01);

    // 1. Macro 3D continuous billet swirl & causal seam/wear fields.
    let m = continuum_damascus_macro(
        p_m, ng, hone_axis_ws, seed, plate_id, pattern_id, etch_depth, wear, base_rough, billet_scale
    );

    // 2. Meso 2x256^2 linear-moment pyramid lookup (triplanar, directional so honing stays coherent).
    let pitch_m = DAMASCUS_PITCH_M;
    let gain = DAMASCUS_GAIN;
    let bank0 = continuum_tri_sample_meso(0u, p_m, ng, fp, pitch_m, gain, seed, plate_id, false, true);
    let bank1 = continuum_tri_sample_meso(1u, p_m, ng, fp, pitch_m, gain, seed, plate_id, false, true);
    let tex = continuum_mix(bank0, bank1, saturate(m.tarnish_mask * 0.85));

    // Reconstruct raw covariance C = Q - mu*mu^T and fold into r_eff in ONE ledger.
    let mom = continuum_reconstruct_moments(tex);

    // Band-gate macro swirl contrast subtly only if billet waves become severely subpixel.
    let wave_freq_cpm = billet_scale * 2.2 / DAMASCUS_TAU;
    let macro_band = continuum_band_gain(fp.min_axis_m, wave_freq_cpm * 0.65, wave_freq_cpm * 1.45);
    let resolved_nickel = mix(0.50, m.facies_mix, macro_band);

    // Blend macro 3D billet ribbon phase with meso pyramid etched phase so close-ups
    // show crisp layered micro-terracing inside every flowing ribbon!
    let meso_nickel = tex.pigment_phase.a;
    let nickel_combined = saturate(mix(resolved_nickel, smoothstep(0.28, 0.72, 0.66 * resolved_nickel + 0.34 * meso_nickel), 0.76));
    let etch_trough = 1.0 - nickel_combined;

    // 3. Band-gated micro whetstone honing striations & FeCl3 boundary chatter.
    let frame_ts = continuum_surface_frame(ng);
    let hone_t = m.flow_dir;
    let hone_b = normalize(cross(ng, hone_t));
    let u_along = dot(p_m, hone_t);
    let v_across = dot(p_m, hone_b);

    let f_hone_1 = 950.0;   // ~1.05 mm honing stroke bundle
    let f_hone_2 = 2400.0;  // ~0.42 mm fine whetstone scratch
    let g_h1 = continuum_band_gain(fp.min_axis_m, f_hone_1 * 0.5, f_hone_1 * 1.4) * hone_strength;
    let g_h2 = continuum_band_gain(fp.min_axis_m, f_hone_2 * 0.5, f_hone_2 * 1.4) * hone_strength;

    var hone_slope = 0.0;
    var hone_tint = 0.0;
    if g_h1 > 0.0 {
        let s1 = sin(v_across * DAMASCUS_TAU * f_hone_1 + 1.9 * sin(u_along * 26.0 + f32(plate_id)));
        hone_slope += g_h1 * 0.065 * s1 * mix(0.35, 1.0, nickel_combined);
        hone_tint += g_h1 * 0.045 * s1;
    }
    if g_h2 > 0.0 {
        let s2 = sin(v_across * DAMASCUS_TAU * f_hone_2 + 3.4 * cos(u_along * 44.0 + f32(seed & 255u)));
        hone_slope += g_h2 * 0.048 * s2 * mix(0.30, 1.0, nickel_combined);
        hone_tint += g_h2 * 0.032 * s2;
    }
    // Fold unresolved honing slope variance smoothly once.
    let hone_var_loss = (1.0 - g_h1 * g_h1) * 0.0022 + (1.0 - g_h2 * g_h2) * 0.0014;
    let r_folded = continuum_fold_residual_variance(mom.r_eff, hone_var_loss * hone_strength);

    // Combine meso tangent slopes + macro ribbon step bevel + micro honing scratches.
    let grad_proj = m.ribbon_grad_ws - ng * dot(ng, m.ribbon_grad_ws);
    let bevel_raw = -grad_proj * mix(0.006, 0.015, etch_depth) * m.hone_mask;
    let bevel_len = length(bevel_raw);
    let step_bevel = bevel_raw * (min(bevel_len, 0.28) / max(bevel_len, 1e-6));
    // Re-express macro ribbon bevel in frame_ts so continuum_rnm combines smoothly.
    let macro_ts = normalize(vec3f(dot(step_bevel, frame_ts[0]), dot(step_bevel, frame_ts[1]), 1.0));
    let meso_strength = mix(0.32, 0.68, etch_depth);
    let meso_ts = normalize(vec3f(-mom.mu * meso_strength, 1.0));
    let base_detail_ts = continuum_rnm(macro_ts, meso_ts);
    let normal_pre = normalize(frame_ts * base_detail_ts);
    let normal_ws = normalize(normal_pre + hone_b * hone_slope);

    // Reproject whetstone honing tangent cleanly onto final perturbed normal plane.
    let t_proj = hone_t - normal_ws * dot(normal_ws, hone_t);
    let t_final = normalize(select(continuum_surface_frame(normal_ws)[0], t_proj, dot(t_proj, t_proj) > 1e-8));

    // Optical phases (physical Damascus metallurgy):
    //   Proud 15N20 nickel-alloy bands: crisp bright satin silver-white conductor (high F0).
    let nickel_tint = 1.0 + 0.16 * bank0.pigment_phase.rgb + vec3f(hone_tint);
    let nickel_f0 = clamp(vec3f(0.88, 0.90, 0.94) * mix(vec3f(1.0), vec3f(0.96, 0.94, 0.91), m.tarnish_mask * 0.38) * nickel_tint,
                          vec3f(0.62, 0.65, 0.70), vec3f(0.99, 0.99, 1.00));

    //   Recessed 1095 high-carbon FeCl3 etched troughs: deep velvet-charcoal graphite metal
    //   with thin iron-oxide acid patina creating unmistakable high-contrast swirl definition.
    let carbon_tint = saturate(1.0 + 0.38 * tex.pigment_phase.rgb);
    let carbon_f0 = clamp(vec3f(0.085, 0.092, 0.105) * carbon_tint, vec3f(0.042), vec3f(0.18));
    let carbon_diff = vec3f(0.022, 0.024, 0.029) * carbon_tint;
    let oxide_halo_darken = mix(1.0, 0.58, m.hone_mask * etch_trough);

    // Burnished edges/chamfers brighten both phases slightly & pull roughness down.
    let burnish = saturate(edge_polish);
    let metalness = clamp(mix(mix(0.68, 0.56, m.tarnish_mask), 0.98, nickel_combined) + 0.14 * burnish, 0.50, 0.99);
    let f0 = mix(carbon_f0 * oxide_halo_darken, nickel_f0, saturate(nickel_combined + 0.28 * burnish));
    let diffuse_albedo = mix(carbon_diff * oxide_halo_darken, vec3f(0.0), nickel_combined);

    // Anisotropic roughness: fine longitudinal whetstone honing stretches highlights across the bands!
    let r_nickel = clamp(mix(base_rough * 0.72, base_rough * 1.15, m.tarnish_mask) + 0.18 * max(0.0, r_folded - base_rough) - 0.06 * burnish, 0.11, 0.42);
    let r_carbon = clamp(mix(base_rough * 2.05, base_rough * 2.55, m.tarnish_mask) + 0.25 * max(0.0, r_folded - base_rough) - 0.10 * burnish, 0.28, 0.76);
    let r_iso = mix(r_carbon, r_nickel, nickel_combined);

    let aniso_w = (0.28 + 0.54 * hone_strength) * mix(0.28, 1.0, nickel_combined);
    let rough_t = clamp(r_iso * (1.0 - 0.36 * aniso_w), 0.09, 0.78);
    let rough_b = clamp(r_iso * (1.0 + 0.58 * aniso_w), 0.14, 0.84);

    // Subtle micro-cavity darkening only in deeply etched carbon valleys.
    let ao_micro = clamp(mix(mix(0.76, 0.58, etch_depth), 1.0, nickel_combined), 0.52, 1.0);
    let hone_signal = saturate(0.45 * tex.second_mask.w + 0.55 * (0.5 + hone_tint * 6.0));
    let sheen = vec3f(0.045, 0.048, 0.056) * etch_trough * m.tarnish_mask;

    return ContinuumDamascusSurface(
        diffuse_albedo, f0, metalness, normal_ws, t_final, rough_t, rough_b,
        nickel_combined, etch_trough, hone_signal, ao_micro, sheen
    );
}

// Energy-conserving anisotropic GGX BRDF with correlated Smith visibility (zero LUT loops).
fn dm_aniso_brdf(n: vec3f, t: vec3f, v: vec3f, l: vec3f, s: ContinuumDamascusSurface) -> vec3f {
    let nv = dot(n, v);
    let nl = dot(n, l);
    if nv <= 1e-4 || nl <= 1e-4 { return vec3f(0.0); }
    let b = cross(n, t);
    let h = normalize(v + l);
    let nh = max(dot(n, h), 1e-4);
    let vh = saturate(dot(v, h));

    let ax = max(0.012, s.rough_t * s.rough_t);
    let ay = max(0.012, s.rough_b * s.rough_b);

    let th = dot(t, h);
    let bh = dot(b, h);
    let tv = dot(t, v);
    let bv = dot(b, v);
    let tl = dot(t, l);
    let bl = dot(b, l);

    let denom_d = (th * th) / (ax * ax) + (bh * bh) / (ay * ay) + nh * nh;
    let d_ggx = 1.0 / max(DAMASCUS_PI * ax * ay * denom_d * denom_d, 1e-6);

    let lam_v = nl * length(vec3f(ax * tv, ay * bv, nv));
    let lam_l = nv * length(vec3f(ax * tl, ay * bl, nl));
    let vis = 0.5 / max(lam_v + lam_l, 1e-5);

    let fresnel = mix(s.f0, vec3f(1.0), pow(1.0 - vh, 5.0));
    let spec = fresnel * (d_ggx * vis);
    let diff = s.albedo * (vec3f(1.0) - fresnel) * (1.0 - s.metalness) / DAMASCUS_PI;
    let matte_sheen = s.sheen * pow(1.0 - saturate(nv), 3.0) * 0.25;
    return max(vec3f(0.0), diff + spec + matte_sheen);
}

// Single-light direct shading convenience helper including N.L and micro-cavity factor.
fn continuum_damascus_shade(n: vec3f, v: vec3f, l: vec3f, radiance: vec3f, s: ContinuumDamascusSurface) -> vec3f {
    let nl = max(dot(n, l), 0.0);
    if nl <= 0.0 { return vec3f(0.0); }
    return dm_aniso_brdf(n, s.tangent, v, l, s) * radiance * nl * mix(1.0, s.ao_micro, 0.42);
}
