// Banded Porous Roman Travertine Limestone (Lapis Tiburtinus)
// Causal 3-Scale Continuum Material:
//   Macro (0.5-20 m): live sedimentary quarry beds, ashlar/voussoir mortar joints,
//                     water-worn edges, mineral sinter streaks, capillary waterline darkening.
//   Meso  (2.5-640 mm): 2x256^2 periodic linear-moment pyramid (donor 0 intact quarry-split,
//                       donor 1 water-worn/eroded) with horizontal strata & elongated vuggy pores.
//   Micro (< 5 mm): bandwidth-gated calcite grain chatter, seam spall micro-relief, and
//                   fine horizontal laminae striations folded into a single roughness ledger.
//
// Requires continuum.wgsl (continuum_load provided by caller) to be included before this file.

const TRAVERTINE_TAU: f32 = 6.28318530718;
// Reference linear base reflectance matching donor pigment residual center (gain = 0.30).
const TRAVERTINE_REF_ALBEDO: vec3f = vec3f(0.55, 0.46, 0.35);
// Dielectric calcite/aragonite F0 from IOR ~ 1.54 -> ((1.54-1)/(1.54+1))^2 = 0.045.
const TRAVERTINE_F0: vec3f = vec3f(0.045);

struct TravertineSurface {
    albedo: vec3f,
    normal: vec3f,
    roughness: f32,
    ao: f32,
    pore_mask: f32,
    mortar_mask: f32,
    wetness: f32,
    wear: f32,
    height_m: f32,
}

struct TravertineDonorSample {
    albedo: vec3f,
    height_m: f32,
    roughness: f32,
    pore_depth: f32,
    calcite_spark: f32,
}

struct TravertineBlock {
    d_seam_m: f32,
    seam_tangent: vec3f,
    plate_id: u32,
    edge_wear: f32,
    mortar: f32,
    block_tone: f32,
    block_warmth: f32,
    seam_height_m: f32,
    seam_slope_ws: vec3f,
}

fn trav_hash_u(v: u32) -> u32 {
    return continuum_hash(v);
}

fn trav_hash_cell(cell: vec2i, period: vec2i, seed: u32) -> vec4f {
    let wx = ((cell.x % period.x) + period.x) % period.x;
    let wy = ((cell.y % period.y) + period.y) % period.y;
    let h = continuum_hash(continuum_hash(u32(wx) ^ seed) ^ (u32(wy) * 0x9e3779b9u));
    return unpack4x8unorm(h);
}

fn trav_hash_cell2(cell: vec2i, period: vec2i, seed: u32) -> vec4f {
    let wx = ((cell.x % period.x) + period.x) % period.x;
    let wy = ((cell.y % period.y) + period.y) % period.y;
    let h = continuum_hash(continuum_hash(u32(wx) * 0x85ebca6bu ^ seed) ^ (u32(wy) * 0xc2b2ae35u + 0x27d4eb2fu));
    return unpack4x8unorm(h);
}

fn trav_periodic_value(uv: vec2f, freq: vec2i, seed: u32) -> f32 {
    let p = uv * vec2f(freq);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = trav_hash_cell(i, freq, seed).x;
    let b = trav_hash_cell(i + vec2i(1, 0), freq, seed).x;
    let c = trav_hash_cell(i + vec2i(0, 1), freq, seed).x;
    let d = trav_hash_cell(i + vec2i(1, 1), freq, seed).x;
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn trav_periodic_fbm(uv: vec2f, seed: u32) -> f32 {
    var s = 0.0;
    s += 0.50 * trav_periodic_value(uv, vec2i(4, 12), seed ^ 0x11u);
    s += 0.28 * trav_periodic_value(uv, vec2i(8, 24), seed ^ 0x29u);
    s += 0.14 * trav_periodic_value(uv, vec2i(16, 48), seed ^ 0x47u);
    s += 0.08 * trav_periodic_value(uv, vec2i(32, 96), seed ^ 0x71u);
    return s;
}

// Horizontally elongated sedimentary bed function (strictly periodic in uv in [0,1)^2).
// Returns vec4(band_tone, porosity, lamina_sharp, sinter_band).
fn trav_donor_strata(uv: vec2f, seed: u32, band_contrast: f32) -> vec4f {
    let r = unpack4x8unorm(trav_hash_u(seed ^ 0x6b2f13u));
    let ph1 = TRAVERTINE_TAU * r.x;
    let ph2 = TRAVERTINE_TAU * r.y;
    let ph3 = TRAVERTINE_TAU * r.z;

    // Gentle palaeo-current undulation: low horizontal integer frequencies only.
    let undul = 0.020 * sin(TRAVERTINE_TAU * (uv.x * 1.0 + uv.y * 0.0) + ph1)
              + 0.011 * sin(TRAVERTINE_TAU * (uv.x * 2.0 - uv.y * 1.0) + ph2)
              + 0.004 * sin(TRAVERTINE_TAU * (uv.x * 4.0 + uv.y * 2.0) + ph3);
    let y = fract(uv.y + undul);

    // Layer natural sedimentary cycles: broad cream/buff beds, warm honey-ochre bands,
    // and sparse thin dark calcitic laminae (avoid high-contrast zebra striping).
    let b0 = 0.5 + 0.5 * sin(TRAVERTINE_TAU * (y * 2.0) + ph1);
    let b1 = 0.5 + 0.5 * sin(TRAVERTINE_TAU * (y * 5.0) + ph2 * 1.3);
    let b2 = 0.5 + 0.5 * sin(TRAVERTINE_TAU * (y * 11.0) + ph3 * 0.7);
    let b3 = 0.5 + 0.5 * sin(TRAVERTINE_TAU * (y * 19.0) + ph1 * 2.1 + 0.8);

    // Fine calcitic bedding planes give crisp sedimentary layering on split stone.
    let lamina = smoothstep(0.76, 0.96, b2) * 0.55 + smoothstep(0.84, 0.98, b3) * 0.45;
    let broad = mix(0.5, 0.62 * b0 + 0.28 * b1 + 0.10 * b2, band_contrast);
    // Porous beds alternate with dense quiet calcite beds (~50% quiet faces).
    let porous_band = smoothstep(0.36, 0.78, 0.58 * b1 + 0.42 * (1.0 - b0));
    let sinter_band = smoothstep(0.70, 0.94, b0 * 0.7 + b2 * 0.3);
    return vec4f(broad, porous_band, lamina, sinter_band);
}

// Single periodic layer of elongated flat-bottomed travertine vugs (gas-bubble cavities).
// Returns vec2(cavity_depth_01, rim_ridge_01).
fn trav_vug_layer(uv: vec2f, period: vec2i, seed: u32, porosity: f32,
                  density: f32, erosion: f32, min_aspect: f32) -> vec2f {
    let p = uv * vec2f(period);
    let base = vec2i(floor(p));
    let f = fract(p);
    var depth = 0.0;
    var rim = 0.0;

    // 3x3 neighbor scan guarantees elongated horizontal vugs never clip at cell walls.
    for (var oy = -1; oy <= 1; oy++) {
        for (var ox = -1; ox <= 1; ox++) {
            let cell = base + vec2i(ox, oy);
            let h1 = trav_hash_cell(cell, period, seed);
            let h2 = trav_hash_cell2(cell, period, seed);
            // Cluster vugs strictly inside porous sedimentary beds (keeps dense bands quiet).
            let spawn_p = density * mix(0.10, 0.92, porosity);
            if h1.w > spawn_p { continue; }

            let center = vec2f(f32(ox), f32(oy)) + vec2f(0.20 + 0.60 * h1.x, 0.24 + 0.52 * h1.y);
            let d = f - center;
            // Subtle tilt along bedding (<= 0.14 rad) — never vertical slashes.
            let tilt = (h2.w - 0.5) * 0.22;
            let ct = cos(tilt);
            let st = sin(tilt);
            let q = vec2f(ct * d.x + st * d.y, -st * d.x + ct * d.y);

            // Horizontally elongated lens/almond shape; erosion widens and rounds openings.
            let rx = mix(0.22, 0.52, h1.z) * (1.0 + 0.16 * erosion);
            let ry = mix(0.11, 0.24, h2.x) * (1.0 + 0.30 * erosion) / max(min_aspect, 0.75);
            // Organic slight warp along the pore lip so cavities never look like geometric ovals.
            let ang = atan2(q.y / max(ry, 1e-4), q.x / max(rx, 1e-4) + 1e-5);
            let edge_wobble = 0.14 * sin(ang * 3.0 + h2.y * TRAVERTINE_TAU);
            let nq = vec2f(max(abs(q.x / rx), 1e-5), max(abs(q.y / ry), 1e-5));
            // Flat-bottomed travertine vugs use a mildly superelliptical horizontal profile.
            let r = pow(pow(nq.x, 2.4) + nq.y * nq.y, 0.45) + edge_wobble * 0.22;

            // Steep-walled intact rim vs dissolved rounded worn rim.
            let inner = mix(0.56, 0.34, erosion);
            let outer = mix(0.96, 1.06, erosion);
            let cav = (1.0 - smoothstep(inner, outer, r)) * mix(0.60, 1.0, h2.z);
            let lip_d = (r - mix(1.02, 1.10, erosion)) / mix(0.14, 0.26, erosion);
            let lip = exp(-lip_d * lip_d) * (1.0 - 0.55 * erosion);
            depth = max(depth, cav);
            rim = max(rim, lip * (0.45 + 0.55 * h2.z));
        }
    }
    return vec2f(depth, rim);
}

// Evaluate one periodic donor point. erosion = 0.0 -> intact quarry-split face,
// erosion = 0.4..1.0 -> water-worn/weathered travertine.
fn trav_eval_donor_point(uv: vec2f, seed: u32, pore_density: f32,
                         band_contrast: f32, erosion: f32, span_m: f32) -> TravertineDonorSample {
    let strata = trav_donor_strata(uv, seed, band_contrast);
    let band = strata.x;
    let porosity = strata.y;
    let lamina = strata.z;
    let sinter = strata.w;

    // Micro-undulating calcitic grain strictly periodic in [0,1)^2.
    let grain_lo = trav_periodic_fbm(uv, seed ^ 0x517cc1b7u);
    let grain_hi = trav_periodic_value(uv, vec2i(48, 96), seed ^ 0x3b8a2f11u);
    let grain = mix(grain_lo, 0.5, 0.42 * erosion);

    // Three tiers of horizontally elongated vuggy pores clustered on porous bands.
    let v0 = trav_vug_layer(uv, vec2i(5, 14), seed ^ 0x243f6a88u, porosity, pore_density * 0.72, erosion, 1.0);
    let v1 = trav_vug_layer(uv, vec2i(10, 26), seed ^ 0x85a308d3u, porosity, pore_density * 0.85, erosion, 1.05);
    let v2 = trav_vug_layer(uv, vec2i(18, 44), seed ^ 0x13198a2eu, 0.40 + 0.60 * porosity, pore_density * 0.78, erosion, 0.92);

    let vug_d = max(v0.x, max(0.84 * v1.x, 0.62 * v2.x));
    let vug_rim = max(v0.y, max(0.75 * v1.y, 0.45 * v2.y)) * (1.0 - 0.65 * vug_d);

    // Physical height in metres across the 0.64 m donor tile (scaled conservatively for crisp normal relief).
    let strata_h = (band - 0.5) * mix(0.0042, 0.0020, erosion) - lamina * mix(0.0014, 0.0005, erosion);
    let grain_h = (grain - 0.5) * mix(0.0016, 0.0006, erosion) + (grain_hi - 0.5) * mix(0.0005, 0.00015, erosion);
    let vug_h = -v0.x * mix(0.0072, 0.0050, erosion)
                - v1.x * mix(0.0042, 0.0028, erosion)
                - v2.x * mix(0.0021, 0.0014, erosion)
                + vug_rim * mix(0.0012, 0.0004, erosion);
    let height_m = strata_h + grain_h + vug_h;

    // Linear calibrated Roman Tivoli travertine palette (zero AO baked into intact albedo).
    let c_ivory = vec3f(0.67, 0.59, 0.47);
    let c_ochre = vec3f(0.55, 0.43, 0.29);
    let c_sienna = vec3f(0.41, 0.29, 0.19);
    let c_dove = vec3f(0.51, 0.48, 0.43);
    let c_cavity = vec3f(0.24, 0.17, 0.11);
    let c_sinter = vec3f(0.72, 0.66, 0.56);

    var albedo = mix(c_ivory, c_ochre, clamp(band * 1.15 - 0.08, 0.0, 1.0));
    albedo = mix(albedo, c_dove, 0.22 * smoothstep(0.55, 0.90, 1.0 - porosity) * (0.4 + 0.6 * grain_lo));
    albedo = mix(albedo, c_sienna, lamina * (0.38 + 0.32 * band_contrast) * (1.0 - 0.35 * erosion));
    // Subtle mineral patina & calcitic rim deposit on water-worn donor.
    albedo = mix(albedo, c_sinter, erosion * sinter * 0.26);
    albedo *= 0.90 + 0.20 * grain_lo;
    // Deep recessed pore mineral interior (warm iron-stained travertine wall, NOT pure black AO).
    albedo = mix(albedo, c_cavity, smoothstep(0.22, 0.92, vug_d) * 0.68);
    // Faint bright calcite lip around worn edges where water re-precipitates lime.
    albedo = mix(albedo, c_sinter, vug_rim * mix(0.10, 0.32, erosion));

    // Roughness: dense calcite ridges smooth nicely under water wear; porous beds and vugs stay rough.
    var r = mix(0.60, 0.80, 0.45 * porosity + 0.35 * lamina + 0.20 * grain_hi);
    // Water-worn donor smooths dense crests significantly while keeping inner pores matte.
    r = mix(r, mix(0.32, 0.50, porosity * 0.65 + lamina * 0.35), erosion * (1.0 - 0.72 * vug_d));
    r = mix(r, 0.93, smoothstep(0.20, 0.88, vug_d));
    r = clamp(r, 0.18, 0.97);

    // Calcitic crystalline cleavage spark mask inside quiet dense bands.
    let calcite_spark = smoothstep(0.78, 0.97, grain_hi) * (1.0 - vug_d) * (1.0 - porosity * 0.55);
    return TravertineDonorSample(albedo, height_m, r, vug_d, calcite_spark);
}

// Public donor builder for continuum_travertine_deposit.wgsl (256x256 periodic linear moments).
fn continuum_travertine_donor(uv: vec2f, seed: u32, pore_density: f32,
                              band_contrast: f32, erosion: f32, span_m: f32) -> ContinuumTexel {
    let eps = 0.5 / 256.0;
    let dx_m = span_m / 256.0;
    let c = trav_eval_donor_point(uv, seed, pore_density, band_contrast, erosion, span_m);
    let hx_p = trav_eval_donor_point(fract(uv + vec2f(eps, 0.0)), seed, pore_density, band_contrast, erosion, span_m).height_m;
    let hx_m = trav_eval_donor_point(fract(uv - vec2f(eps, 0.0)), seed, pore_density, band_contrast, erosion, span_m).height_m;
    let hy_p = trav_eval_donor_point(fract(uv + vec2f(0.0, eps)), seed, pore_density, band_contrast, erosion, span_m).height_m;
    let hy_m = trav_eval_donor_point(fract(uv - vec2f(0.0, eps)), seed, pore_density, band_contrast, erosion, span_m).height_m;

    // Central difference slope (rise/run in metres/metre), bounded cleanly for binary16.
    let su = clamp((hx_p - hx_m) / (2.0 * eps * span_m), -3.2, 3.2);
    let sv = clamp((hy_p - hy_m) / (2.0 * eps * span_m), -3.2, 3.2);
    let r2 = c.roughness * c.roughness;
    let r4 = r2 * r2;
    let residual = c.albedo - TRAVERTINE_REF_ALBEDO;

    // pigment_phase.a carries pore cavity depth (0 = open surface, 1 = deep recessed vug).
    // second_mask.w carries crystalline calcite glint mask.
    // slope_height_r4.z stores height in mm (matches Continuum convention).
    return ContinuumTexel(
        vec4f(residual, clamp(c.pore_depth, 0.0, 1.0)),
        vec4f(su, sv, c.height_m * 1000.0, r4),
        vec4f(su * su, su * sv, sv * sv, clamp(c.calcite_spark, 0.0, 1.0))
    );
}

// Orientation-preserving horizontal-bedding triplanar basis:
// For vertical faces (axis 0 = X-facing, axis 2 = Z-facing), local v is ALWAYS world +Y
// so travertine strata and elongated vuggy pores remain strictly horizontal everywhere.
fn trav_chart_basis(axis: u32, ng: vec3f) -> mat3x3f {
    if axis == 0u {
        let s = select(-1.0, 1.0, ng.x >= 0.0);
        return mat3x3f(vec3f(0.0, 0.0, -s), vec3f(0.0, 1.0, 0.0), vec3f(s, 0.0, 0.0));
    }
    if axis == 2u {
        let s = select(-1.0, 1.0, ng.z >= 0.0);
        return mat3x3f(vec3f(s, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, s));
    }
    let s = select(-1.0, 1.0, ng.y >= 0.0);
    return mat3x3f(vec3f(1.0, 0.0, 0.0), vec3f(0.0, 0.0, -s), vec3f(0.0, s, 0.0));
}

// Translation-only stochastic meso lookup blended between intact (bank 0) and worn (bank 1).
// allow_rotate is strictly FALSE so horizontal travertine bedding never turns vertical.
fn trav_sample_tri_blended(p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
                           pitch_m: f32, gain: f32, seed: u32, plate_id: u32,
                           wear: f32) -> ContinuumTexel {
    let frame_ts = continuum_surface_frame(ng);
    var weights = continuum_tri_weights(ng, 5.0);
    weights *= smoothstep(vec3f(0.015), vec3f(0.045), weights);
    weights /= max(dot(weights, vec3f(1.0)), 1e-6);

    let span_m = 256.0 * pitch_m;
    var sum: ContinuumTexel;
    for (var axis = 0u; axis < 3u; axis++) {
        if weights[axis] == 0.0 { continue; }
        let b = trav_chart_basis(axis, ng);
        let chart = transpose(b);
        let dx = (chart * fp.dx_m).xy / pitch_m;
        let dy = (chart * fp.dy_m).xy / pitch_m;
        let lod = log2(max(1.0, continuum_major_axis(dot(dx, dx), dot(dx, dy), dot(dy, dy))));
        let uv = (chart * p_m).xy / span_m;
        // On horizontal caps (axis == 1), gently expand spacing so beds cut naturally across the top.
        let uv_scaled = select(uv, uv * vec2f(0.75, 0.75), axis == 1u);
        let t0 = continuum_sample_meso_tri(0u, uv_scaled, lod, gain, seed, plate_id, false);
        var tb = t0;
        if wear > 0.005 {
            let t1 = continuum_sample_meso_tri(1u, uv_scaled, lod, gain, seed, plate_id, false);
            tb = continuum_mix(t0, t1, wear);
        }
        let j = mat2x2f((chart * frame_ts[0]).xy, (chart * frame_ts[1]).xy);
        let t = continuum_pullback(tb, j);
        sum.pigment_phase += weights[axis] * t.pigment_phase;
        sum.slope_height_r4 += weights[axis] * t.slope_height_r4;
        sum.second_mask += weights[axis] * t.second_mask;
    }
    return sum;
}

// Live macro coursed Roman ashlar block & mortar joint evaluator in 3D world metres.
// Provides causal d_seam_m, plate_id, spalled edge wear, recessed lime mortar, and tone shift.
fn trav_ashlar_macro(p: vec3f, ng: vec3f, seed: u32, fp_m: f32,
                     course_h: f32, block_l: f32, mortar_strength: f32,
                     extra_plate_id: u32) -> TravertineBlock {
    // Choose horizontal wall axis based on dominant normal so side and front faces match cleanly.
    let use_z = abs(ng.x) > abs(ng.z);
    let h_coord = select(p.x, p.z, use_z);
    let y_coord = p.y;

    let cy = floor(y_coord / course_h);
    let cy_i = i32(cy);
    let stagger = f32(abs(cy_i) & 1) * 0.5 * block_l;
    let cx = floor((h_coord + stagger) / block_l);
    let cx_i = i32(cx);

    let ly = y_coord - (cy + 0.5) * course_h;
    let lx = (h_coord + stagger) - (cx + 0.5) * block_l;

    // Slight organic hand-dressed waviness along mortar beds and head joints.
    let chip_wave = 0.0022 * sin(h_coord * 23.0 + f32(cy_i) * 1.7)
                  + 0.0014 * sin(y_coord * 31.0 + f32(cx_i) * 2.9);

    let dy = 0.5 * course_h - abs(ly) + chip_wave * 0.6;
    let dx = 0.5 * block_l - abs(lx) + chip_wave;

    // On near-horizontal tops of slabs/steps, only show head-joint grid cleanly.
    let flat_top = smoothstep(0.68, 0.90, abs(ng.y));
    let raw_d = min(dy, dx);
    let top_d = min(0.5 * block_l - abs((p.x + 0.5 * block_l * f32(abs(i32(floor(p.z / block_l))) & 1)) - (floor((p.x + 0.5 * block_l * f32(abs(i32(floor(p.z / block_l))) & 1)) / block_l) + 0.5) * block_l),
                    0.5 * block_l - abs(p.z - (floor(p.z / block_l) + 0.5) * block_l)) + chip_wave * 0.5;
    let d_seam = mix(raw_d, top_d, flat_top);

    let plate = continuum_hash(continuum_hash(bitcast<u32>(cx_i) ^ seed) ^ (bitcast<u32>(cy_i) * 0x9e3779b9u) ^ extra_plate_id);
    let rp = unpack4x8unorm(plate);

    // Joint width ~10-16 mm with subtle weathering erosion widening.
    let joint_half = mix(0.0055, 0.0095, rp.x);
    let w_aa = max(joint_half, 0.65 * fp_m);
    let mortar = (1.0 - smoothstep(joint_half * 0.45, w_aa * 1.45, d_seam)) * mortar_strength;

    // Chipped/spalled weathered edge band right next to each mortar joint.
    let edge_wear = (1.0 - smoothstep(0.008, 0.075, d_seam)) * mortar_strength;

    // Gentle block-to-block quarry tone & warmth variation (quiet +-6% so forms stay cohesive).
    let tone = (rp.y - 0.5) * 0.14;
    let warmth = (rp.z - 0.5) * 0.12;

    // Mortar recess depth & world-space bevel gradient.
    let seam_h = -mortar * 0.009 - edge_wear * 0.0018;
    var axis_dir = vec3f(0.0, 1.0, 0.0);
    if flat_top < 0.5 {
        if dx < dy {
            axis_dir = select(vec3f(sign(lx), 0.0, 0.0), vec3f(0.0, 0.0, sign(lx)), use_z);
        } else {
            axis_dir = vec3f(0.0, sign(ly), 0.0);
        }
    }
    let seam_tangent = normalize(cross(ng, axis_dir) + vec3f(1e-4, 0.0, 1e-4));
    let bevel_mag = (1.0 - smoothstep(0.0, joint_half * 2.2, abs(d_seam - joint_half))) * mortar_strength * 0.85;
    let seam_slope = -axis_dir * bevel_mag * 0.55;

    return TravertineBlock(d_seam, seam_tangent, plate, edge_wear, mortar, tone, warmth, seam_h, seam_slope);
}

// Large-scale continuous geological sedimentary quarry beds (0.8-12 m scale).
// Returns vec3(macro_band_mix, iron_stain, sinter_streak).
fn trav_macro_geology(p: vec3f, seed: u32, band_contrast: f32) -> vec3f {
    let rs = unpack4x8unorm(trav_hash_u(seed ^ 0x5f3759dfu));
    let ph = rs.x * TRAVERTINE_TAU;
    let dip = p.y + 0.045 * p.x + 0.032 * p.z + 0.055 * sin(p.x * 0.65 + p.z * 0.42 + ph);
    let m0 = 0.5 + 0.5 * sin(dip * 3.1 + ph);
    let m1 = 0.5 + 0.5 * sin(dip * 8.4 - ph * 1.4 + 0.6 * sin(p.x * 1.3));
    let m2 = 0.5 + 0.5 * sin(dip * 17.0 + ph * 0.8);
    let band = mix(0.5, 0.55 * m0 + 0.30 * m1 + 0.15 * m2, band_contrast);
    let iron = smoothstep(0.58, 0.94, m1 * 0.65 + m2 * 0.35) * (0.45 + 0.55 * band_contrast);

    // Subtle vertical mineral sinter / calcium carbonate runoff streaks on sunlit limestone.
    let s0 = 0.5 + 0.5 * sin(p.x * 2.7 + p.z * 1.9 + 0.8 * sin(p.y * 0.6 + ph));
    let s1 = 0.5 + 0.5 * sin(p.x * 6.3 - p.z * 4.8 + 0.4 * sin(p.y * 1.2 + ph * 1.7));
    let streak = smoothstep(0.66, 0.96, s0 * 0.55 + s1 * 0.45);
    return vec3f(band, iron, streak);
}

// Primary 3-Scale Causal Travertine Evaluator.
// Parameters:
//   p_m, ng_ws    : rest/world position in metres and geometric unit normal
//   fp            : MaterialFootprint (from continuum_fp_from_cone / continuum_fp_from_grad)
//   state         : ContinuumStatus[0]
//   exposure      : vec4(edge_wear_01, mortar_strength_01, sinter_strength_01, rough_bias)
//   water_level_m : world Y elevation of the spring water surface (for capillary darkening)
//   custom_seam_d : pass < 10.0 to override joint distance (e.g., radial arch voussoirs)
//   custom_plate  : deterministic block id (e.g., voussoir index)
fn continuum_travertine_surface_ext(
    p_m: vec3f,
    ng_ws: vec3f,
    fp: MaterialFootprint,
    state: ContinuumState,
    exposure: vec4f,
    water_level_m: f32,
    custom_seam_d: f32,
    custom_plate: u32
) -> TravertineSurface {
    let seed = state.seed;
    let gain = bitcast<f32>(state.gain_bits);
    let pitch_m = bitcast<f32>(state.pitch0_bits);
    let band_contrast = bitcast<f32>(state.p1);
    let base_weather = bitcast<f32>(state.p2);

    // 1. Macro ashlar block joints & plate id (or radial voussoir override for arches).
    var blk = trav_ashlar_macro(p_m, ng_ws, seed, fp.width_m, 0.42, 0.88, exposure.y, custom_plate);
    if custom_seam_d < 9.0 {
        let jw = 0.0085;
        let aa = max(jw, 0.65 * fp.width_m);
        let vm = (1.0 - smoothstep(jw * 0.45, aa * 1.45, custom_seam_d)) * exposure.y;
        blk.d_seam_m = min(blk.d_seam_m, custom_seam_d);
        blk.mortar = max(blk.mortar, vm);
        blk.edge_wear = max(blk.edge_wear, (1.0 - smoothstep(0.01, 0.08, custom_seam_d)) * exposure.y);
        blk.plate_id = continuum_hash(custom_plate ^ seed ^ 0x51a7u);
        let rp = unpack4x8unorm(blk.plate_id);
        blk.block_tone = (rp.y - 0.5) * 0.16;
        blk.block_warmth = (rp.z - 0.5) * 0.14;
        blk.seam_height_m = -blk.mortar * 0.010;
    }

    // 2. Water-worn edge & capillary waterline heightfield.
    let h_above_water = p_m.y - water_level_m;
    let submerged = 1.0 - smoothstep(-0.02, 0.04, h_above_water);
    // Wavy capillary wicking front (18-38 cm above waterline).
    let wick_noise = 0.08 * sin(p_m.x * 2.1 + p_m.z * 1.7) + 0.04 * sin(p_m.x * 5.7 - p_m.z * 4.3);
    let capillary = 1.0 - smoothstep(0.02, 0.34 + wick_noise, h_above_water);
    let wetness = clamp(max(submerged, capillary * 0.90), 0.0, 1.0);

    // Combine explicit edge wear (e.g. basin steps/lips) with waterline erosion and seam weathering.
    let wear = clamp(max(exposure.x, max(wetness * 0.65, blk.edge_wear * 0.45 * base_weather)), 0.0, 1.0);

    // 3. Macro geological strata & gravity-aligned mineral sinter streaks.
    // Offset sampling slightly per block so adjacent stones sample different quarry strata.
    let rp_blk = unpack4x8unorm(blk.plate_id);
    let block_shift = vec3f((rp_blk.x - 0.5) * 1.8, (rp_blk.y - 0.5) * 0.18, (rp_blk.z - 0.5) * 1.8);
    let geo = trav_macro_geology(p_m + block_shift * 0.35, seed, band_contrast);

    // 4. Meso linear-moment pyramid lookup (2x256^2, translation-only to preserve horizontal strata).
    let meso_raw = trav_sample_tri_blended(p_m + block_shift, ng_ws, fp, pitch_m, gain, seed, blk.plate_id, wear);
    let moments = continuum_reconstruct_moments(meso_raw);

    let pore_depth = clamp(meso_raw.pigment_phase.a, 0.0, 1.0) * (1.0 - 0.85 * blk.mortar);
    let spark_mask = meso_raw.second_mask.w * (1.0 - blk.mortar);

    // Compose base meso albedo around reference and tint causally by macro quarry beds.
    var albedo = max(vec3f(0.03), TRAVERTINE_REF_ALBEDO + meso_raw.pigment_phase.rgb);
    let band_tint = mix(vec3f(1.09, 1.05, 0.98), vec3f(0.86, 0.75, 0.61), geo.x);
    let iron_tint = mix(vec3f(1.0), vec3f(0.79, 0.63, 0.47), geo.y * 0.55);
    let block_tint = vec3f(1.0 + blk.block_tone + blk.block_warmth * 0.5,
                           1.0 + blk.block_tone,
                           1.0 + blk.block_tone - blk.block_warmth * 0.6);
    albedo *= band_tint * iron_tint * block_tint;

    // Pale calcium-carbonate sinter/efflorescence streaks on vertical weathered faces.
    let vertical_face = 1.0 - smoothstep(0.55, 0.92, abs(ng_ws.y));
    let sinter_amt = geo.z * vertical_face * exposure.z * (0.35 + 0.65 * base_weather) * (1.0 - 0.7 * wetness);
    albedo = mix(albedo, vec3f(0.70, 0.65, 0.56), sinter_amt * 0.34);

    // Subtle olive-moss micro-patina right in the damp capillary splash zone (sparse & realistic).
    let splash_zone = smoothstep(0.02, 0.14, h_above_water) * (1.0 - smoothstep(0.18, 0.42, h_above_water));
    let moss_patch = smoothstep(0.56, 0.88, 0.5 + 0.5 * sin(p_m.x * 3.8 + p_m.z * 2.9 + geo.x * 3.0))
                   * splash_zone * (0.45 + 0.55 * pore_depth) * (0.4 + 0.6 * base_weather);
    albedo = mix(albedo, vec3f(0.16, 0.21, 0.11), moss_patch * 0.46);

    // Pozzolana-lime mortar joints between ashlar blocks.
    let mortar_col = vec3f(0.39, 0.34, 0.27) * (0.90 + 0.20 * geo.x);
    albedo = mix(albedo, mortar_col, blk.mortar * 0.86);

    // 5. Bandwidth-gated micro relief (< 5 mm): seam spall chatter & crystalline calcite grain.
    let basis = continuum_surface_frame(ng_ws);
    var detail_slope = vec2f(0.0);
    var micro_var_lost = 0.0;
    if continuum_band_active(fp.min_axis_m, 110.0) {
        let g_micro = continuum_band_gain(fp.min_axis_m, 110.0, 420.0);
        // Fine horizontal calcitic striation aligned with sedimentary bedding.
        let s_u = p_m.x * 65.0 + p_m.z * 65.0;
        let s_v = p_m.y * 195.0;
        let stria_slope = 0.11 * cos(s_v + 0.8 * sin(s_u * 0.35)) * (1.0 - 0.65 * wear);
        // Spall chatter strictly along ashlar mortar seam lips (causal!).
        let spall = sin(s_u * 2.3 + p_m.y * 130.0) * blk.edge_wear * (1.0 - blk.mortar);
        let micro_s = vec2f(0.09 * spall, stria_slope + 0.06 * spall);
        detail_slope = micro_s * g_micro;
        // Fold attenuated micro variance smoothly into the single roughness ledger.
        let lost = (1.0 - g_micro * g_micro) * dot(micro_s, micro_s) * 0.5;
        micro_var_lost += lost;
        // Subtle fine crystalline brighten only at close distance inside intact dense bands.
        albedo *= 1.0 + 0.04 * g_micro * (spark_mask - 0.15);
    } else {
        micro_var_lost += 0.012;
    }

    // Reconstruct normal via RNM combining macro bevel slope, meso moment slope, and micro slope.
    let macro_ts = transpose(basis) * blk.seam_slope_ws;
    let meso_n = normalize(vec3f(-(moments.mu + detail_slope), 1.0));
    let combined_ts = continuum_rnm(normalize(vec3f(-macro_ts.xy, 1.0)), meso_n);
    var normal = normalize(basis * combined_ts);
    // Keep normal strictly in the visible hemisphere relative to geometric normal.
    if dot(normal, ng_ws) < 0.18 {
        normal = normalize(mix(ng_ws, normal, 0.55));
    }

    // Single roughness ledger: meso effective roughness + folded unresolved micro variance.
    var rough = continuum_fold_residual_variance(moments.r_eff, micro_var_lost) + exposure.w;
    // Mortar is gritty/sandy lime-pozzolana; water-worn stone and wet film drop roughness smoothly.
    rough = mix(rough, 0.88, blk.mortar * 0.85);
    rough = mix(rough, mix(0.30, 0.44, pore_depth), wear * 0.35 * (1.0 - blk.mortar));
    rough = mix(rough, mix(0.11, 0.28, pore_depth), wetness * 0.78);
    rough = clamp(rough, 0.09, 0.96);

    // Physical water darkening via internal reflection in wet porous limestone.
    let wet_dark = pow(max(albedo, vec3f(0.001)), vec3f(1.30)) * 0.76;
    albedo = mix(albedo, wet_dark, wetness * 0.88);
    albedo = clamp(albedo, vec3f(0.02), vec3f(0.88));

    // Recessed pore & mortar contact AO kept SEPARATE from diffuse albedo!
    let pore_ao = mix(1.0, 0.28, smoothstep(0.12, 0.92, pore_depth) * (1.0 - 0.5 * blk.mortar));
    let seam_ao = mix(1.0, 0.42, blk.mortar);
    let ao = clamp(min(pore_ao, seam_ao), 0.22, 1.0);

    return TravertineSurface(
        albedo,
        normal,
        rough,
        ao,
        pore_depth,
        blk.mortar,
        wetness,
        wear,
        blk.seam_height_m + meso_raw.slope_height_r4.z * 0.001
    );
}

// Convenience wrapper using standard coursed Roman ashlar joints.
fn continuum_travertine_surface(
    p_m: vec3f,
    ng_ws: vec3f,
    fp: MaterialFootprint,
    state: ContinuumState,
    exposure: vec4f,
    water_level_m: f32
) -> TravertineSurface {
    return continuum_travertine_surface_ext(p_m, ng_ws, fp, state, exposure, water_level_m, 100.0, 0u);
}

// Cosine-weighted direct PBR response (dielectric calcite + optional wet water film coat).
fn continuum_travertine_direct(s: TravertineSurface, v: vec3f, l: vec3f) -> vec3f {
    let ndl = max(0.0, dot(s.normal, l));
    if ndl <= 0.0 { return vec3f(0.0); }
    let frame = transpose(continuum_surface_frame(s.normal));
    let vl = frame * v;
    let ll = frame * l;
    var out_brdf = continuum_fast_far_brdf(vl, ll, s.albedo, s.roughness, TRAVERTINE_F0) * ndl;
    // Wet water film adds a clean energy-conserving low-IOR (1.33 -> F0=0.02) grazing glint.
    if s.wetness > 0.02 {
        let coat_r = mix(0.24, 0.07, s.wetness);
        let coat = continuum_smooth_ggx_lobe(vl, ll, coat_r, vec3f(0.02)) * ndl;
        out_brdf = out_brdf * (1.0 - 0.14 * s.wetness) + coat * (0.85 * s.wetness);
    }
    return out_brdf;
}
