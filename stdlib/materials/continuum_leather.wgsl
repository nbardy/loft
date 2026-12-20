// Vegetable-Tanned Saddle Leather — Loft Continuum Material (3-scale Causal Contract)
// Include continuum.wgsl and supply continuum_load(index: u32) -> ContinuumRow.
// Physical substrate: full-grain vegetable-tanned cowhide (2.6-3.4 mm thick),
// dielectric aniline/wax finish (eta = 1.50, F0 = 0.04, metallic = 0.0 strictly).
// Donor 0: intact pebbled follicle grain (0.4-1.4 mm crowns + pinched crease valleys + pores).
// Donor 1: oil-compressed & thumb-burnished grain (flattened crowns, warm pull-up shift, lower r).

const LEATHER_TAU = 6.28318530718;

struct LeatherRecipe {
    span_m: f32,           // Periodic 256² donor physical width in metres
    cells: f32,            // Primary follicle grid frequency across donor tile
    relief_m: f32,         // Intact pebble dome peak-to-valley relief in metres
    r_crown: f32,          // Buffed intact pebble crown roughness
    r_valley: f32,         // Matte dermis crease recess roughness
    r_burnish: f32,        // Wax-burnished / compressed donor crown roughness
    r_scuff: f32,          // Abraded suede-like scuff trough roughness
    albedo_base: vec3f,    // Neutral full-grain linear base albedo
    albedo_pullup: vec3f,  // Warm stretched pull-up highlight hue (oil displacement)
    albedo_burnish: vec3f, // Deep waxed/burnished edge & oil patina color
    albedo_scuff: vec3f,   // Pale abraded dermis interior inside scratches
    sheen_tint: vec3f,     // Soft dielectric grazing wax/fiber sheen tint
    compress_k: f32,       // Height & slope compression factor for donor 1
    aniso_grain: f32,      // Natural hide tension stretch (1.0 = isotropic, >1 = elongated)
}

struct LeatherSurface {
    albedo: vec3f,
    normal: vec3f,
    tangent: vec3f,
    roughness: f32,
    f0: vec3f,
    sheen: vec3f,
    sheen_rough: f32,
    cavity: f32,
    pullup: f32,
    burnish: f32,
}

fn leather_recipe(id: u32) -> LeatherRecipe {
    switch id {
        // 0: Classic chestnut vegetable-tanned saddle leather (warm cognac-amber pull-up)
        case 0u: {
            return LeatherRecipe(
                0.0256, 18.0, 0.000185, 0.43, 0.68, 0.27, 0.78,
                vec3f(0.175, 0.068, 0.024),
                vec3f(0.390, 0.178, 0.062),
                vec3f(0.052, 0.019, 0.008),
                vec3f(0.375, 0.205, 0.105),
                vec3f(0.24, 0.13, 0.065),
                0.46, 1.16
            );
        }
        // 1: Russet pull-up harness leather (higher wax displacement, honey-sienna bends)
        case 1u: {
            return LeatherRecipe(
                0.02304, 20.0, 0.000160, 0.40, 0.64, 0.24, 0.75,
                vec3f(0.215, 0.088, 0.029),
                vec3f(0.465, 0.235, 0.082),
                vec3f(0.068, 0.024, 0.009),
                vec3f(0.415, 0.238, 0.122),
                vec3f(0.28, 0.16, 0.075),
                0.42, 1.22
            );
        }
        // 2: Oxblood bridle leather (dense smooth tallow-infused finish)
        case 2u: {
            return LeatherRecipe(
                0.02048, 22.0, 0.000125, 0.36, 0.60, 0.21, 0.74,
                vec3f(0.125, 0.026, 0.020),
                vec3f(0.275, 0.068, 0.044),
                vec3f(0.036, 0.009, 0.008),
                vec3f(0.295, 0.118, 0.078),
                vec3f(0.22, 0.095, 0.075),
                0.40, 1.12
            );
        }
        // 3: Oiled walnut expedition hide (deep espresso-brown with warm umber pull-up)
        default: {
            return LeatherRecipe(
                0.02816, 16.0, 0.000210, 0.47, 0.72, 0.30, 0.80,
                vec3f(0.092, 0.048, 0.024),
                vec3f(0.218, 0.118, 0.056),
                vec3f(0.026, 0.013, 0.008),
                vec3f(0.255, 0.158, 0.092),
                vec3f(0.18, 0.115, 0.068),
                0.50, 1.14
            );
        }
    }
}

fn leather_rand(k: u32) -> f32 {
    return f32(continuum_hash(k) >> 8u) / 16777216.0;
}

fn leather_hash2(cell: vec2i, period: i32, seed: u32) -> vec4f {
    let w = vec2u(((cell % period) + period) % period);
    let h0 = continuum_hash(w.x * 73856093u ^ w.y * 19349663u ^ seed * 83492791u);
    let h1 = continuum_hash(h0 ^ 0x9e3779b9u);
    return vec4f(
        f32(h0 & 65535u) / 65536.0,
        f32(h0 >> 16u) / 65536.0,
        f32(h1 & 65535u) / 65536.0,
        f32(h1 >> 16u) / 65536.0
    );
}

// Smooth periodic value noise in [0,1] for hide-tension warp and large organic creases.
fn leather_pnoise(uv: vec2f, period: i32, seed: u32) -> f32 {
    let x = uv * f32(period);
    let p = vec2i(floor(x));
    let f = fract(x);
    let s = f * f * (3.0 - 2.0 * f);
    let a = leather_hash2(p, period, seed).x;
    let b = leather_hash2(p + vec2i(1, 0), period, seed).x;
    let c = leather_hash2(p + vec2i(0, 1), period, seed).x;
    let d = leather_hash2(p + vec2i(1, 1), period, seed).x;
    return mix(mix(a, b, s.x), mix(c, d, s.x), s.y);
}

// Periodic organic pebbled follicle grain sample.
// Uses smooth min-distance gap between jittered cell sites (rounded domes, pinched irregular
// skin creases) plus subtle secondary micro-creasing and clustered hair pores near junctions.
struct LeatherGrainSample {
    height_m: f32,
    crown: f32,       // 0 in pinched crease valley, 1 on pebble dome crest
    valley: f32,      // 1 inside tight dye-retaining follicle crease / pore mouth
    pigment_res: f32, // Zero-mean linear pigment shift (warmer crests, darker creases)
    pore: f32,        // Tiny recessed hair follicle pinhole mask
}

fn leather_eval_follicles(uv: vec2f, cells_f: f32, stretch: f32, seed: u32) -> vec4f {
    // Integer periodic tile counts keep the 256² bank completely seamless across wrap.
    let px = max(4, i32(round(cells_f)));
    let py = max(4, i32(round(cells_f * stretch)));
    let p = vec2f(f32(px), f32(py));
    let pos = uv * p;
    let cell = vec2i(floor(pos));
    let f = fract(pos);

    var d1 = 1e9;
    var d2 = 1e9;
    var site_id = 0.5;
    var site_vec = vec2f(0.0);

    for (var oy = -1; oy <= 1; oy++) {
        for (var ox = -1; ox <= 1; ox++) {
            let ncell = cell + vec2i(ox, oy);
            // Wrap integer cell index modulo (px, py) independently per axis.
            let wx = ((ncell.x % px) + px) % px;
            let wy = ((ncell.y % py) + py) % py;
            let h0 = continuum_hash(u32(wx) * 73856093u ^ u32(wy) * 19349663u ^ seed * 83492791u);
            let h1 = continuum_hash(h0 ^ 0x517cc1b7u);
            let jitter = vec2f(f32(h0 & 65535u), f32(h0 >> 16u)) / 65536.0;
            // Strong jitter breaks any geometric Voronoi grid rhythm into natural animal dermis.
            let center = vec2f(f32(ox), f32(oy)) + 0.14 + 0.72 * jitter;
            let delta = center - f;
            // Slight anisotropic rounding matches natural belly/bend follicle stretch.
            let dist = length(delta * vec2f(1.0, 1.0 + 0.08 * (f32(h1 & 255u) / 255.0 - 0.5)));
            if dist < d1 {
                d2 = d1;
                d1 = dist;
                site_id = f32(h1 >> 16u) / 65536.0;
                site_vec = delta;
            } else if dist < d2 {
                d2 = dist;
            }
        }
    }
    // Edge distance = distance to nearest pinched skin valley between neighboring pebbles.
    let edge = d2 - d1;
    // Also detect triple-junction corners where hair-follicle pores naturally emerge.
    let near_center = length(site_vec);
    return vec4f(edge, d1, site_id, near_center);
}

fn leather_grain_field(uv: vec2f, span_m: f32, seed: u32, r: LeatherRecipe) -> LeatherGrainSample {
    // Low-frequency periodic domain warp produces natural hide-flow drift & broad organic creases.
    let w0 = leather_pnoise(uv, 3, seed + 17u) - 0.5;
    let w1 = leather_pnoise(uv + vec2f(0.37, 0.19), 3, seed + 53u) - 0.5;
    let w2 = leather_pnoise(uv + vec2f(0.11, 0.63), 6, seed + 97u) - 0.5;
    let w3 = leather_pnoise(uv + vec2f(0.71, 0.29), 6, seed + 131u) - 0.5;
    let warp_uv = uv + vec2f(0.055 * w0 + 0.018 * w2, 0.050 * w1 + 0.018 * w3);

    // Primary pebbled dermis islands (0.8-1.4 mm).
    let g1 = leather_eval_follicles(warp_uv, r.cells, r.aniso_grain, seed + 11u);
    // Secondary softer sub-pebble wrinkle clusters breaking broad islands cleanly.
    let g2 = leather_eval_follicles(warp_uv + vec2f(0.014, -0.011), r.cells * 2.0, r.aniso_grain * 0.92, seed + 293u);
    // Broad organic skin-tension undulation (prevents flat plateau tiles).
    let macro_wave = leather_pnoise(uv, 4, seed + 419u) - 0.5;
    let mid_wave = leather_pnoise(warp_uv, 8, seed + 613u) - 0.5;

    // Rounded pillow profile (not sharp Voronoi cobweb outlines!).
    let pillow1 = smoothstep(0.0, 0.34, g1.x);
    let dome1 = pow(pillow1, 0.68) * (0.76 + 0.32 * g1.z);
    let crease1 = 1.0 - smoothstep(0.0, 0.15, g1.x);

    // Secondary crease only gently indents the larger pebble surfaces.
    let pillow2 = smoothstep(0.0, 0.30, g2.x);
    let dome2 = pow(pillow2, 0.78) * (0.55 + 0.45 * g2.z);

    // Subtle directional tension striae running gently along hide grain.
    let tension = 0.5 + 0.5 * cos(LEATHER_TAU * (warp_uv.y * 5.0 + 0.35 * w0) + 1.8 * w1);
    let stria_dip = -0.06 * pow(tension, 6.0);

    // Hair follicle pores: sparse, tiny pinhole depressions clustered near crease junctions.
    let pore_field = leather_eval_follicles(warp_uv + vec2f(0.007, 0.009), r.cells * 3.0, 1.0, seed + 911u);
    let pore_allow = smoothstep(0.32, 0.85, pore_field.z) * (0.35 + 0.65 * smoothstep(0.08, 0.28, g1.x));
    let pore_pit = (1.0 - smoothstep(0.04, 0.16, pore_field.w)) * pore_allow;

    // Combined physical height (metres).
    let h_norm = clamp(
        0.64 * dome1 + 0.20 * dome2 + 0.14 * macro_wave + 0.08 * mid_wave + stria_dip - 0.28 * pore_pit,
        -0.35, 1.15
    );
    let crown = saturate(0.72 * dome1 + 0.22 * dome2 - 0.35 * pore_pit);
    let valley = saturate(0.78 * crease1 + 0.26 * (1.0 - pillow2) + 0.65 * pore_pit);

    // Aniline vegetable dye sits slightly deeper in follicle valleys and warms raised crowns.
    let cell_var = (g1.z - 0.5) * 0.20 + macro_wave * 0.16 + mid_wave * 0.09;
    let pigment_res = clamp(
        0.24 * (crown - 0.55) - 0.28 * valley - 0.20 * pore_pit + cell_var,
        -0.65, 0.65
    );

    return LeatherGrainSample(h_norm * r.relief_m, crown, valley, pigment_res, pore_pit);
}

// Evaluate level-0 donor texel (Donor 0: intact full-grain pebbled hide).
fn continuum_leather_donor(uv: vec2f, span_m: f32, kind: u32, seed: u32, r: LeatherRecipe) -> ContinuumTexel {
    // Periodic central finite difference step (~1/2 texel) in physical metres.
    let eps = 0.5 / 256.0;
    let step_m = eps * span_m;
    let c = leather_grain_field(uv, span_m, seed, r);
    let hx0 = leather_grain_field(fract(uv - vec2f(eps, 0.0)), span_m, seed, r).height_m;
    let hx1 = leather_grain_field(fract(uv + vec2f(eps, 0.0)), span_m, seed, r).height_m;
    let hy0 = leather_grain_field(fract(uv - vec2f(0.0, eps)), span_m, seed, r).height_m;
    let hy1 = leather_grain_field(fract(uv + vec2f(0.0, eps)), span_m, seed, r).height_m;

    let slope = vec2f(hx1 - hx0, hy1 - hy0) / max(2.0 * step_m, 1e-6);
    // Warm pigment residual in linear units (zero-mean bias around base albedo).
    // Slight hue shift: darker valleys shift cool-espresso, crowns shift warm-amber.
    let rgb_res = c.pigment_res * vec3f(0.28, 0.145, 0.068) - 0.055 * c.pore * vec3f(0.35, 0.20, 0.12);
    // Per-texel roughness: smoother buffed crowns, matte pinched recesses.
    let rough = clamp(mix(r.r_valley, r.r_crown, c.crown) + 0.09 * c.pore, 0.16, 0.92);
    let r2 = rough * rough;
    return ContinuumTexel(
        vec4f(rgb_res, c.crown),
        vec4f(slope, c.height_m * 1000.0, r2 * r2),
        vec4f(slope.x * slope.x, slope.x * slope.y, slope.y * slope.y, c.valley)
    );
}

// Donor 1: Oil-burnished & tension-compressed hide (same follicle coordinates!).
// Scaling slopes by k and raw second moments by k² keeps exact moment linearity.
fn continuum_leather_compress(intact: ContinuumTexel, r: LeatherRecipe) -> ContinuumTexel {
    let k = r.compress_k;
    let crown = intact.pigment_phase.a;
    // Compressed leather gets subtly warmer on stretched pebble crests (wax pull-up effect).
    let warm_shift = vec3f(0.085, 0.044, 0.015) * smoothstep(0.25, 0.90, crown);
    let r_comp = mix(r.r_valley * 0.84, r.r_burnish, crown);
    let r2 = r_comp * r_comp;
    return ContinuumTexel(
        vec4f(intact.pigment_phase.rgb * 0.72 + warm_shift, crown),
        vec4f(intact.slope_height_r4.xy * k, intact.slope_height_r4.z * k, r2 * r2),
        vec4f(intact.second_mask.xyz * (k * k), intact.second_mask.w * 0.78)
    );
}

// Fast 3D organic hash noise for macro pull-up mottling, hand patina & buckle scuffs.
fn leather_hash3(p: vec3f) -> f32 {
    let q = fract(p * vec3f(0.1031, 0.1030, 0.0973));
    let r = q + dot(q, q.yxz + 33.33);
    return fract((r.x + r.y) * r.z);
}

fn leather_vnoise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(
            mix(leather_hash3(i + vec3f(0, 0, 0)), leather_hash3(i + vec3f(1, 0, 0)), u.x),
            mix(leather_hash3(i + vec3f(0, 1, 0)), leather_hash3(i + vec3f(1, 1, 0)), u.x),
            u.y
        ),
        mix(
            mix(leather_hash3(i + vec3f(0, 0, 1)), leather_hash3(i + vec3f(1, 0, 1)), u.x),
            mix(leather_hash3(i + vec3f(0, 1, 1)), leather_hash3(i + vec3f(1, 1, 1)), u.x),
            u.y
        ),
        u.z
    );
}

fn leather_fbm3(p: vec3f) -> f32 {
    var v = 0.0;
    var a = 0.5;
    var q = p;
    for (var i = 0u; i < 3u; i++) {
        v += a * leather_vnoise3(q);
        q = q * 2.07 + vec3f(13.1, 7.7, 5.3);
        a *= 0.5;
    }
    return v;
}

// Compute fine fingernail arcs & buckle-tongue drag scuffs near hardware/creases.
// Returns vec3f(scuff_mask, slope_u, slope_v) in tangent units.
fn leather_eval_scuffs(p_local: vec3f, uv_m: vec2f, strength: f32, seed: u32,
                       fp_min_m: f32) -> vec3f {
    if strength <= 0.001 || !continuum_band_active(fp_min_m, 120.0) {
        return vec3f(0.0);
    }
    let gain = continuum_band_gain(fp_min_m, 180.0, 2200.0) * strength;
    if gain <= 0.001 { return vec3f(0.0); }

    var scuff = 0.0;
    var slope = vec2f(0.0);
    let cell_m = 0.036; // 36 mm scuff cell scale (sparse authentic marks, not clutter)
    let gp = uv_m / cell_m;
    let ci = vec2i(floor(gp));
    let cf = fract(gp) - 0.5;

    for (var oy = -1; oy <= 1; oy++) {
        for (var ox = -1; ox <= 1; ox++) {
            let nc = ci + vec2i(ox, oy);
            let h0 = continuum_hash(bitcast<u32>(nc.x) * 374761393u ^ bitcast<u32>(nc.y) * 668265263u ^ seed * 2246822519u);
            let p_spawn = f32(h0 & 255u) / 255.0;
            // ~55% of cells remain completely clean quiet leather!
            if p_spawn < 0.45 { continue; }
            let h1 = continuum_hash(h0 ^ 0x85ebca6bu);
            let h2 = continuum_hash(h1 ^ 0xc2b2ae35u);
            let off = (vec2f(f32((h0 >> 8u) & 255u), f32((h0 >> 16u) & 255u)) / 255.0 - 0.5) * 0.65;
            let ang = (f32(h1 & 1023u) / 1023.0) * LEATHER_TAU;
            let len = 0.16 + 0.34 * (f32((h1 >> 10u) & 255u) / 255.0);
            let bend = (f32((h2 & 255u)) / 255.0 - 0.5) * 1.4;
            let q = cf - (vec2f(f32(ox), f32(oy)) + off);
            let ca = cos(ang);
            let sa = sin(ang);
            let local = vec2f(ca * q.x + sa * q.y, -sa * q.x + ca * q.y);
            // Gently bowed arc mimicking a fingernail swipe or brass buckle graze.
            let arch = local.y - bend * local.x * local.x;
            let taper = 1.0 - smoothstep(0.0, len, abs(local.x));
            let w_arc = 0.012 + 0.008 * (f32((h2 >> 8u) & 255u) / 255.0);
            let m = taper * exp(-(arch * arch) / (w_arc * w_arc));
            // Displaced tiny rim shoulder flanking a scraped dermis trench.
            let ds = -2.0 * (arch / w_arc) * m * 0.11;
            scuff = max(scuff, m * (0.45 + 0.55 * (f32((h2 >> 16u) & 255u) / 255.0)));
            slope += vec2f(-sa, ca) * ds;
        }
    }
    return vec3f(saturate(scuff * gain), slope * gain);
}

// Causal Macro State builder for any 3D leather part.
// part_hints:
//   x = pull-up tension mask [0..1] (high along flap fold, rounded corners, grip crest)
//   y = burnished edge mask [0..1] (1 on waxed dark cut edges)
//   z = stitch groove depression [0..1] (1 in recessed awl channel)
//   w = local scuff boost [0..1] (higher near buckle tongues, bottom corners, flap tip)
fn continuum_leather_macro(p_local: vec3f, ng: vec3f, part_id: u32,
                           part_hints: vec4f, seed: u32, r: LeatherRecipe) -> ContinuumMacroState {
    let salt = vec3f(leather_rand(seed + part_id * 37u), leather_rand(seed + 193u), leather_rand(seed + 541u));
    // Broad organic dye mottling from vegetable tannin immersion (capped < 22% variance).
    let dye_var = leather_fbm3(p_local * 14.0 + salt * 7.3) - 0.5;
    let patina_var = leather_fbm3(p_local * 31.0 - salt * 5.1) - 0.5;
    let pullup = saturate(part_hints.x * (0.80 + 0.35 * (dye_var + 0.5)) + 0.10 * max(0.0, dye_var));
    let burnish = saturate(part_hints.y);
    let d_seam_m = part_hints.z; // Stitch channel indicator [0..1]
    let albedo_mean = mix(r.albedo_base * (1.0 + 0.24 * dye_var + 0.08 * patina_var), r.albedo_pullup, pullup * 0.72);
    return ContinuumMacroState(
        d_seam_m,
        vec3f(1.0, 0.0, 0.0),
        part_id,
        vec3f(0.0, 1.0, 0.0),
        burnish,
        albedo_mean,
        r.r_crown,
        pullup,
        ng,
        0.0
    );
}

// Primary 3-scale Continuum Leather Evaluator.
// Reads ContinuumBank via continuum_tri_sample_meso (exact linear-moment pullback across 3D shapes),
// adds sub-texel donor continuity at macro zoom, gates analytic micro grain/pores/scuffs by footprint,
// and folds all unresolved slope variance into roughness in a single ledger.
fn continuum_leather_surface(
    p_local: vec3f,
    ng: vec3f,
    fp: MaterialFootprint,
    controls: vec4f,      // (variant, seed, wear, scuff)
    part_id: u32,
    part_hints: vec4f,    // (pullup_bend, burnish_edge, stitch_groove, scuff_zone)
    gain_bank: f32,
    pitch_m: f32
) -> LeatherSurface {
    let kind = u32(controls.x);
    let seed = u32(controls.y) ^ continuum_hash(part_id * 2654435761u + 17u);
    let wear_ctl = controls.z;
    let scuff_ctl = controls.w;
    let r = leather_recipe(kind);
    let span_m = pitch_m * 256.0;

    // Layer 1: Causal macro physical history.
    let macro_s = continuum_leather_macro(p_local, ng, part_id, part_hints, u32(controls.y), r);
    let pullup = macro_s.facies_mix;
    let burnish = macro_s.wear_mask;
    let stitch_groove = macro_s.d_seam_m;

    // Blend ratio between intact Donor 0 and compressed/burnished Donor 1.
    let donor_w = saturate(0.18 * wear_ctl + 0.58 * burnish + 0.48 * pullup);

    // Layer 2: GPU-prebaked 2×256² linear-moment pyramid (3D triplanar with exact Jacobian pullback).
    let t0 = continuum_tri_sample_meso(0u, p_local, ng, fp, pitch_m, gain_bank, seed, part_id, false, true);
    let t1 = continuum_tri_sample_meso(1u, p_local, ng, fp, pitch_m, gain_bank, seed, part_id, false, true);
    var tex = continuum_mix(t0, t1, donor_w);

    // Smoothly blend in exact live donor evaluation only at extreme close-up (< 0.8 texels/pixel)
    // so follicle domes stay razor-rounded without visible texel magnification.
    let texel_px = fp.min_axis_m / max(pitch_m, 1e-6);
    if texel_px < 0.85 {
        let a = abs(ng);
        var axis = 1u;
        var uv_dom = p_local.xz / span_m;
        if a.x >= a.y && a.x >= a.z { axis = 0u; uv_dom = p_local.zy / span_m; }
        else if a.z >= a.x && a.z >= a.y { axis = 2u; uv_dom = p_local.xy / span_m; }
        let b = continuum_box_basis(axis, ng);
        let chart = transpose(b);
        let frame_ts = continuum_surface_frame(ng);
        let j = mat2x2f((chart * frame_ts[0]).xy, (chart * frame_ts[1]).xy);
        let d0 = continuum_leather_donor(fract((chart * p_local).xy / span_m), span_m, kind, seed, r);
        let d1 = continuum_leather_compress(d0, r);
        let exact = continuum_pullback(continuum_mix(d0, d1, donor_w), j);
        tex = continuum_mix(exact, tex, smoothstep(0.28, 0.85, texel_px));
    }

    let mom = continuum_reconstruct_moments(tex);
    let frame_ts = continuum_surface_frame(ng);
    let crown = tex.pigment_phase.a;
    let valley = tex.second_mask.w;

    // Layer 3: Band-gated analytic micro detail (fine skin striae + fingernail/buckle scuffs).
    var micro_slope = vec2f(0.0);
    var micro_loss_var = 0.0;
    let scuff_zone = scuff_ctl * (0.25 + 0.75 * part_hints.w);

    // Select dominant tangent-chart plane for clean continuous scuff & crease lines.
    let absn = abs(ng);
    var chart_uv = p_local.xz;
    if absn.x >= absn.y && absn.x >= absn.z { chart_uv = p_local.zy; }
    else if absn.z >= absn.x && absn.z >= absn.y { chart_uv = p_local.xy; }

    let sc = leather_eval_scuffs(p_local, chart_uv, scuff_zone, seed + 701u, fp.min_axis_m);
    let scuff_mask = sc.x * (1.0 - 0.65 * burnish);
    micro_slope += sc.yz;

    // Fine leather micro-striae / fiber tension along stretched pull-up folds.
    let f_micro = 950.0; // cycles per metre (~1 mm fine tension micro-creases)
    let micro_amp = 0.048 * (0.35 + 0.65 * pullup) * (1.0 - 0.75 * burnish);
    if continuum_band_active(fp.min_axis_m, f_micro) {
        let g = continuum_band_gain(fp.min_axis_m, f_micro, f_micro * 2.4);
        let q_m = chart_uv * f_micro;
        let ripple = sin(LEATHER_TAU * q_m.y + 1.8 * leather_vnoise3(p_local * 45.0));
        let dr = cos(LEATHER_TAU * q_m.y + 1.8 * leather_vnoise3(p_local * 45.0));
        micro_slope += vec2f(0.0, dr * micro_amp * g);
        micro_loss_var += 0.5 * (micro_amp * micro_amp) * (1.0 - g * g);
    } else {
        micro_loss_var += 0.5 * (micro_amp * micro_amp);
    }

    // Fine high-frequency dermis pore chatter (resolved only up close, folded cleanly at distance).
    let f_pore = 2400.0;
    let pore_amp = 0.036 * (1.0 - 0.60 * burnish);
    if continuum_band_active(fp.min_axis_m, f_pore) {
        let g = continuum_band_gain(fp.min_axis_m, f_pore, f_pore * 1.9);
        let n_p = leather_vnoise3(p_local * f_pore) - 0.5;
        let n_px = leather_vnoise3(p_local * f_pore + vec3f(0.18, 0.0, 0.0)) - 0.5;
        let n_py = leather_vnoise3(p_local * f_pore + vec3f(0.0, 0.18, 0.0)) - 0.5;
        micro_slope += vec2f(n_px - n_p, n_py - n_p) * (pore_amp * 4.2 * g);
        micro_loss_var += 0.5 * (pore_amp * pore_amp) * (1.0 - g * g);
    } else {
        micro_loss_var += 0.5 * (pore_amp * pore_amp);
    }

    // Burnished waxed edge softens pebble relief drastically into a smooth glassy rim.
    let slope_atten = mix(1.0, 0.18, burnish);
    let combined_ts = continuum_rnm(
        normalize(vec3f(-mom.mu * slope_atten, 1.0)),
        normalize(vec3f(-micro_slope * slope_atten, 1.0))
    );
    let world_n = normalize(frame_ts * combined_ts);

    // Single-ledger effective roughness: fold rejected micro slope variance into moment r_eff.
    var rough = continuum_fold_residual_variance(mom.r_eff, micro_loss_var * slope_atten * slope_atten);
    // Crisp pull-up sheen shift: stretched ridges & touched crowns polish down subtly,
    // while follicle valleys stay velvety-matte, and scuffs scrape matte suede!
    rough = mix(rough, max(0.26, rough - 0.10), pullup * crown);
    rough = mix(rough, r.r_burnish * 0.85, burnish);
    rough = mix(rough, r.r_scuff, scuff_mask * 0.88);
    rough = mix(rough, r.r_valley * 1.06, stitch_groove * 0.65);
    rough = clamp(rough, 0.16, 0.94);

    // Causal albedo composition: base macro + meso donor residual + warm pull-up crests +
    // dark burnished rims + recessed stitch dye shadow + pale scraped scuffs.
    let crevasse_ao = 1.0 - 0.16 * valley; // subtle pigment pooling only (not fake scene AO)
    var albedo = saturate((macro_s.albedo_mean + tex.pigment_phase.rgb * (1.0 - 0.65 * burnish)) * crevasse_ao);
    // Raised pebble crowns catch extra warm pull-up lightening across folded bends.
    albedo = mix(albedo, r.albedo_pullup * (0.94 + 0.22 * crown), pullup * (0.35 + 0.55 * crown));
    // Waxed burnished cut edges deepen richly to dark espresso mahogany.
    albedo = mix(albedo, r.albedo_burnish, burnish * 0.92);
    // Fine fingernail / buckle scuffs expose slightly lighter matte scraped dermis.
    albedo = mix(albedo, r.albedo_scuff, scuff_mask * 0.72);
    // Awl-punched saddle stitch trench slightly compresses & darkens the rim wall.
    albedo *= 1.0 - 0.34 * stitch_groove;

    // Dielectric F0 from IOR 1.50 (waxy leather finish); strictly zero metalness.
    let f0 = vec3f(mix(0.038, 0.052, burnish));
    // Soft warm waxy leather sheen fades inside raw abraded scuffs and heavy gloss burnish.
    let sheen = r.sheen_tint * (0.85 + 0.35 * pullup) * (1.0 - 0.55 * burnish) * (1.0 - 0.35 * scuff_mask);
    let sheen_rough = mix(0.56, 0.74, scuff_mask);

    return LeatherSurface(
        saturate(albedo),
        world_n,
        frame_ts[0],
        rough,
        f0,
        sheen,
        sheen_rough,
        saturate(0.32 * valley + 0.55 * stitch_groove),
        pullup,
        burnish
    );
}

// Fast energy-conserving dielectric leather BRDF (GGX + correlated Smith + soft waxy sheen).
// Unit vectors v, l in shading space where normal = +Z. Returns f in sr^-1 (before N.L).
fn continuum_leather_brdf(s: LeatherSurface, v: vec3f, l: vec3f) -> vec3f {
    if min(v.z, l.z) <= 0.0 { return vec3f(0.0); }
    let h = normalize(v + l + vec3f(0.0, 0.0, 1e-6));
    let vh = saturate(dot(v, h));
    let f_spec = mix(s.f0, vec3f(1.0), pow(max(1e-5, 1.0 - vh), 5.0));
    let spec = continuum_smooth_ggx_lobe(v, l, s.roughness, s.f0);
    // Soft grazing retro-sheen simulating fine compressed collagen fiber wax haze.
    let nh = saturate(h.z);
    let inv_a = 1.0 / max(0.08, s.sheen_rough * s.sheen_rough);
    let sin2 = max(1e-5, 1.0 - nh * nh);
    let d_sheen = (2.0 + inv_a) * pow(sin2, 0.5 * inv_a) / (2.0 * 3.14159265359);
    let sheen_term = s.sheen * d_sheen * 0.22 * (1.0 - max(f_spec.x, max(f_spec.y, f_spec.z)));
    let f_v = mix(s.f0, vec3f(1.0), pow(max(1e-5, 1.0 - saturate(v.z)), 5.0));
    let diff = s.albedo * (vec3f(1.0) - f_v) * (vec3f(1.0) - 0.16 * s.sheen) / 3.14159265359;
    return diff + spec + sheen_term;
}
