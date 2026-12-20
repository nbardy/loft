// Cleaved Highland Slate & Quartz Veins — Loft Continuum Material (3-Scale Causal Evaluator)
// Include continuum.wgsl and supply continuum_load(i: u32) -> ContinuumRow before this file.
//
// Physical substrate: foliated blue-black metamorphic highland slate with planar cleavage steps,
// crisp pale hydrothermal quartz fissure veins, subtle mica cleavage sheen aligned to foliation,
// and gravity-driven rain-darkened vertical runoff streaks.
//
// Scale coupling:
//   Macro (0.5 m - 20 m): live 3D bedding dip, planar step ledges, cross joints / optional ashlar,
//                         en-echelon quartz tension veins, gravity runoff streaks, crevice lichen.
//   Meso  (5 mm - 500 mm): 2x256^2 linear-moment pyramid (donor 0 intact, donor 1 weathered/wet)
//                          sampled along foliation planes without arbitrary isotropic rotation.
//   Micro (< 5 mm - 20 mm): band-gated razor cleavage chatter, bruised lip highlights along seams,
//                           quartz crystal facets, and energy-conserving dielectric mica flakes.

const SLATE_TAU = 6.28318530718;
const SLATE_SPAN_M = 0.512;
const SLATE_PITCH_M = 0.002;
const SLATE_GAIN = 0.22;
const SLATE_F0 = vec3f(0.044, 0.045, 0.047); // Silicate slate dielectric (eta ~ 1.53)
const SLATE_QUARTZ_F0 = vec3f(0.046, 0.046, 0.046); // Quartz eta ~ 1.544

struct SlateMacro {
    core: ContinuumMacroState,
    quartz_mask: f32,
    quartz_edge: f32,
    wet_streak: f32,
    mica_align: f32,
    lichen: f32,
    bed_n: vec3f,
    bed_t: vec3f,
    mortar: f32,
}

struct SlateSurface {
    albedo: vec3f,
    normal: vec3f,
    roughness: f32,
    f0: vec3f,
    wetness: f32,
    quartz: f32,
    mica_mask: f32,
    mica_normal: vec3f,
    height_mm: f32,
    cavity: f32,
}

fn slate_rand1(k: u32) -> f32 {
    return f32(continuum_hash(k) >> 8u) * (1.0 / 16777216.0);
}

fn slate_rand2(c: vec2i, seed: u32) -> vec2f {
    let h0 = continuum_hash(bitcast<u32>(c.x) ^ continuum_hash(bitcast<u32>(c.y) ^ seed));
    let h1 = continuum_hash(h0 ^ 0x9e3779b9u);
    return vec2f(f32(h0 >> 8u), f32(h1 >> 8u)) * (1.0 / 16777216.0);
}

fn slate_rand3(c: vec3i, seed: u32) -> f32 {
    let h = continuum_hash(bitcast<u32>(c.x) ^ continuum_hash(bitcast<u32>(c.y)
        ^ continuum_hash(bitcast<u32>(c.z) ^ seed)));
    return f32(h >> 8u) * (1.0 / 16777216.0);
}

// Smooth periodic 2D value noise for the 256^2 donor bank (exact integer wrap period).
fn slate_periodic_noise(uv: vec2f, period: i32, seed: u32) -> f32 {
    let p = uv * f32(period);
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let i00 = vec2i((i.x % period + period) % period, (i.y % period + period) % period);
    let i10 = vec2i((i00.x + 1) % period, i00.y);
    let i01 = vec2i(i00.x, (i00.y + 1) % period);
    let i11 = vec2i((i00.x + 1) % period, (i00.y + 1) % period);
    let a = slate_rand2(i00, seed).x;
    let b = slate_rand2(i10, seed).x;
    let c = slate_rand2(i01, seed).x;
    let d = slate_rand2(i11, seed).x;
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Smooth 3D value noise with analytic gradient for live macro bedding warp & runoff.
fn slate_noise3(p: vec3f, seed: u32) -> vec4f {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let du = 6.0 * f * (1.0 - f);
    let n000 = slate_rand3(i + vec3i(0, 0, 0), seed);
    let n100 = slate_rand3(i + vec3i(1, 0, 0), seed);
    let n010 = slate_rand3(i + vec3i(0, 1, 0), seed);
    let n110 = slate_rand3(i + vec3i(1, 1, 0), seed);
    let n001 = slate_rand3(i + vec3i(0, 0, 1), seed);
    let n101 = slate_rand3(i + vec3i(1, 0, 1), seed);
    let n011 = slate_rand3(i + vec3i(0, 1, 1), seed);
    let n111 = slate_rand3(i + vec3i(1, 1, 1), seed);
    let k0 = n000;
    let k1 = n100 - n000;
    let k2 = n010 - n000;
    let k3 = n001 - n000;
    let k4 = n000 - n100 - n010 + n110;
    let k5 = n000 - n010 - n001 + n011;
    let k6 = n000 - n100 - n001 + n101;
    let k7 = -n000 + n100 + n010 - n110 + n001 - n101 - n011 + n111;
    let val = k0 + k1*u.x + k2*u.y + k3*u.z + k4*u.x*u.y + k5*u.y*u.z + k6*u.z*u.x + k7*u.x*u.y*u.z;
    let grad = du * vec3f(
        k1 + k4*u.y + k6*u.z + k7*u.y*u.z,
        k2 + k5*u.z + k4*u.x + k7*u.z*u.x,
        k3 + k6*u.x + k5*u.y + k7*u.x*u.y
    );
    return vec4f(val, grad);
}

fn slate_fbm2_periodic(uv: vec2f, base_p: i32, octs: u32, seed: u32) -> f32 {
    var sum = 0.0;
    var norm = 0.0;
    var amp = 1.0;
    var p = base_p;
    for (var i = 0u; i < octs; i++) {
        sum += amp * slate_periodic_noise(uv, p, seed + 137u * i);
        norm += amp;
        amp *= 0.52;
        p *= 2;
    }
    return sum / norm;
}

// ---------------------------------------------------------------------------
// Layer 2 Donor Generator (periodic over uv in [0, 1]^2 = 0.512 m x 0.512 m)
// U runs along cleavage strike (horizontal foliation lines), V crosses beds.
// ---------------------------------------------------------------------------
struct SlateDonorSample {
    height_m: f32,
    albedo_res: vec3f,
    roughness: f32,
    mica_mask: f32,
    step_edge: f32,
}

fn slate_eval_donor_raw(uv: vec2f, seed: u32, dip_deg: f32) -> SlateDonorSample {
    // Gentle periodic strike warp prevents stiff ruler lines while keeping foliation planar.
    let warp_u = 0.024 * (slate_fbm2_periodic(uv, 4, 3u, seed + 11u) - 0.5);
    let warp_v = 0.018 * (slate_fbm2_periodic(uv + vec2f(0.37, 0.19), 4, 3u, seed + 29u) - 0.5);
    let q = fract(uv + vec2f(warp_u, warp_v));

    // Foliation cleavage lamellae: quantized terraced plates with crisp planar flats.
    // Period counts are integers so the 256^2 bank wraps seamlessly at every mip.
    let bed_coord = q.y * 10.0 + 0.38 * (slate_periodic_noise(vec2f(q.x, q.y), 4, seed + 43u) - 0.5);
    let bed_idx = i32(floor(bed_coord));
    let bed_f = fract(bed_coord);
    let bed_id = (bed_idx % 10 + 10) % 10;
    let bed_h_rand = slate_rand2(vec2i(bed_id, 7), seed + 61u);

    // Secondary sub-laminae inside each primary slate sheet.
    let sub_coord = q.y * 30.0 + 0.25 * (slate_periodic_noise(q, 8, seed + 79u) - 0.5);
    let sub_id = (i32(floor(sub_coord)) % 30 + 30) % 30;
    let sub_f = fract(sub_coord);
    let sub_rand = slate_rand2(vec2i(sub_id, bed_id), seed + 97u);

    // Crisp cleavage ledge transition (flat plateau over ~82% of each lamina, sharp step lip).
    let primary_step = smoothstep(0.0, 0.11, bed_f) * (1.0 - smoothstep(0.92, 1.0, bed_f));
    let primary_edge = exp(-pow((min(bed_f, 1.0 - bed_f)) / 0.055, 2.0));
    let sub_step = smoothstep(0.0, 0.16, sub_f) * (1.0 - smoothstep(0.88, 1.0, sub_f));
    let sub_edge = exp(-pow((min(sub_f, 1.0 - sub_f)) / 0.075, 2.0));

    // Rare cross-fracture breaks per bed so slabs terminate authentically rather than wrapping forever.
    let seg_n = 3;
    let seg_x = (q.x + bed_h_rand.x) * f32(seg_n);
    let seg_id = (i32(floor(seg_x)) % seg_n + seg_n) % seg_n;
    let seg_f = fract(seg_x);
    let seg_rand = slate_rand2(vec2i(seg_id, bed_id), seed + 113u);
    let cross_edge = exp(-pow((min(seg_f, 1.0 - seg_f)) / 0.045, 2.0))
        * smoothstep(0.32, 0.68, seg_rand.y);
    let slab_offset = (seg_rand.x - 0.5) * 0.0022;

    // Fine siliceous grain & faint horizontal mineral banding (low amplitude, not cotton-ball).
    let fine_grain = slate_fbm2_periodic(vec2f(q.x * 1.0, q.y * 2.0), 16, 3u, seed + 149u) - 0.5;
    let ultra_grain = slate_periodic_noise(uv, 64, seed + 191u) - 0.5;

    // Subtle hairline quartz stringer embedded along one foliation plane in the periodic tile.
    let qz_line = abs(fract(q.y + 0.14 * sin(SLATE_TAU * q.x + 1.3) + 0.025 * fine_grain) - 0.63);
    let qz_thin = smoothstep(0.0055, 0.0012, qz_line) * smoothstep(0.28, 0.65,
        slate_periodic_noise(vec2f(q.x, 0.25), 6, seed + 223u));

    let dip_tilt = 0.00025 * sin(dip_deg * 0.01745329);
    let h_primary = (0.0026 + 0.0028 * bed_h_rand.y) * primary_step + slab_offset * primary_step;
    let h_sub = 0.00085 * (sub_rand.x - 0.5 + 0.55 * sub_step);
    let h_micro = 0.00024 * fine_grain + 0.00008 * ultra_grain + 0.00035 * qz_thin;
    let height_m = h_primary + h_sub + h_micro + dip_tilt * (q.y - 0.5);

    // Subtle sericite / muscovite mica specks aligned on quiet flat cleavage planes.
    let mica_n = slate_periodic_noise(uv, 48, seed + 251u);
    let mica_n2 = slate_periodic_noise(uv + vec2f(0.11, 0.43), 96, seed + 277u);
    let mica_mask = smoothstep(0.76, 0.94, mica_n * 0.58 + mica_n2 * 0.42)
        * (1.0 - 0.75 * primary_edge) * (1.0 - qz_thin);

    // Zero-centered pigment residual (added on top of macro blue-black slate albedo).
    let bed_tint = (bed_h_rand.x - 0.5) * 0.036 + (sub_rand.y - 0.5) * 0.018;
    let bruised_lip = (0.042 * primary_edge + 0.024 * cross_edge + 0.014 * sub_edge);
    let chroma_var = (seg_rand.x - 0.5) * vec3f(-0.006, 0.002, 0.012);
    var res = vec3f(bed_tint * 0.85, bed_tint * 0.96, bed_tint * 1.12)
        + chroma_var
        + vec3f(0.78, 0.88, 1.02) * bruised_lip
        + vec3f(0.016 * fine_grain)
        + vec3f(0.038, 0.042, 0.046) * mica_mask;
    res = mix(res, vec3f(0.16, 0.17, 0.165), qz_thin * 0.72);

    // Quiet planar cleavage flats are relatively smooth (0.34-0.46) to catch grazing sky light;
    // fractured step edges and cross breaks are rougher (0.64-0.78).
    var rough = mix(0.37, 0.49, clamp(0.5 + fine_grain * 1.4, 0.0, 1.0));
    rough = mix(rough, 0.74, saturate(primary_edge * 0.8 + cross_edge * 0.7 + sub_edge * 0.35));
    rough = mix(rough, 0.27, qz_thin);
    rough = mix(rough, 0.18, mica_mask * 0.65);

    return SlateDonorSample(height_m, res, rough, mica_mask, saturate(primary_edge + cross_edge * 0.8));
}

fn slate_donor_texel(uv: vec2f, seed: u32, dip_deg: f32) -> ContinuumTexel {
    let eps = 1.0 / 512.0;
    let step_m = eps * SLATE_SPAN_M;
    let c = slate_eval_donor_raw(uv, seed, dip_deg);
    let px = slate_eval_donor_raw(fract(uv + vec2f(eps, 0.0)), seed, dip_deg).height_m;
    let mx = slate_eval_donor_raw(fract(uv - vec2f(eps, 0.0)), seed, dip_deg).height_m;
    let py = slate_eval_donor_raw(fract(uv + vec2f(0.0, eps)), seed, dip_deg).height_m;
    let my = slate_eval_donor_raw(fract(uv - vec2f(0.0, eps)), seed, dip_deg).height_m;
    // Clamp extreme step spikes so binary16 slope moments remain well-conditioned.
    let s = clamp(vec2f((px - mx) / (2.0 * step_m), (py - my) / (2.0 * step_m)), vec2f(-1.6), vec2f(1.6));
    let r2 = c.roughness * c.roughness;
    let r4 = r2 * r2;
    return ContinuumTexel(
        vec4f(clamp(c.albedo_res, vec3f(-SLATE_GAIN), vec3f(SLATE_GAIN)), c.step_edge),
        vec4f(s.x, s.y, c.height_m * 1000.0, r4),
        vec4f(s.x * s.x, s.x * s.y, s.y * s.y, c.mica_mask)
    );
}

// Donor 1: rain-darkened, slightly spalled/weathered version of the exact same slate cleavage.
fn slate_weathered_donor(intact: ContinuumTexel) -> ContinuumTexel {
    // Slightly soften specular peaks on spalled step edges while glazing flat wet cleavage faces.
    let edge = intact.pigment_phase.a;
    let s = intact.slope_height_r4.xy * mix(0.86, 1.12, edge);
    let r_base = sqrt(sqrt(max(intact.slope_height_r4.w, 1e-6)));
    let r_wet = mix(max(0.14, r_base * 0.48), min(0.82, r_base * 1.06), edge * 0.65);
    let r4 = r_wet * r_wet * r_wet * r_wet;
    // Darkening shift stays cleanly within [-SLATE_GAIN, +SLATE_GAIN] residual range.
    let dark_res = clamp(intact.pigment_phase.rgb * 0.72 + vec3f(-0.022, -0.021, -0.018) * (1.0 - edge),
        vec3f(-SLATE_GAIN), vec3f(SLATE_GAIN));
    return ContinuumTexel(
        vec4f(dark_res, edge),
        vec4f(s.x, s.y, intact.slope_height_r4.z * 0.94, r4),
        vec4f(s.x * s.x, s.x * s.y, s.y * s.y, intact.second_mask.w * 0.85)
    );
}

// ---------------------------------------------------------------------------
// Layer 1 Macro Field (0.5 m - 20 m, live 3D rest/world metres)
// ashlar_mode: 0.0 = natural stepped coastal slate cliff ledges
//              1.0 = coursed dressed slate watchtower masonry
// ---------------------------------------------------------------------------
fn slate_macro_eval(p_m: vec3f, ng: vec3f, seed: u32, dip_deg: f32, wetness: f32,
                    quartz_density: f32, ashlar_mode: f32, overhang_hint: f32) -> SlateMacro {
    let dip = dip_deg * 0.01745329;
    let bed_n = normalize(vec3f(sin(dip) * 0.82, cos(dip), sin(dip) * 0.57));
    let bed_t = normalize(cross(vec3f(0.0, 0.0, 1.0), bed_n));

    // Gentle large-scale undulation (keeps ~50-55% quiet planar slate faces!).
    let warp_n = slate_noise3(p_m * 0.28, seed + 17u);
    let warp_m = slate_noise3(p_m * 0.74 + vec3f(4.1, 1.7, 2.9), seed + 31u);
    let p_w = p_m + 0.14 * (warp_n.xyz - 0.5) * select(1.0, 0.12, ashlar_mode > 0.5);

    // Cleavage courses / cliff strata vs dressed tower ashlar courses.
    let natural_bed = dot(p_w, bed_n) / 0.42;
    let tower_bed = p_m.y / 0.28;
    let bed_val = mix(natural_bed, tower_bed, ashlar_mode);
    let bed_idx = i32(floor(bed_val));
    let bed_f = fract(bed_val);
    let bed_rand = slate_rand1(bitcast<u32>(bed_idx) ^ seed ^ 0x51a7e1u);

    // Horizontal running joints (wrapped around tower cylinder angle if ashlar_mode > 0.5).
    let az = atan2(p_m.z, p_m.x + 1.6);
    let natural_along = dot(p_w, bed_t) / (1.35 + 0.65 * bed_rand);
    let tower_along = (az * 3.15) / 0.68;
    let along_val = mix(natural_along, tower_along, ashlar_mode) + bed_rand * 2.7;
    let col_idx = i32(floor(along_val));
    let col_f = fract(along_val);

    let plate_id = continuum_hash(bitcast<u32>(bed_idx * 97 + col_idx * 31)
        ^ continuum_hash(seed + u32(ashlar_mode * 997.0)));
    let plate_rand = f32(plate_id >> 8u) * (1.0 / 16777216.0);
    let plate_rand2 = f32(continuum_hash(plate_id) >> 8u) * (1.0 / 16777216.0);

    // Distance to nearest macro cleavage step / ashlar mortar joint (in metres).
    let d_bed_m = min(bed_f, 1.0 - bed_f) * mix(0.42, 0.28, ashlar_mode);
    let d_col_m = min(col_f, 1.0 - col_f) * mix(1.5, 0.68, ashlar_mode);
    let d_seam_m = min(d_bed_m, d_col_m);

    // Recessed masonry mortar / deep dark natural cleavage shadow seam.
    let mortar_w = mix(0.014, 0.019, ashlar_mode);
    let mortar = (1.0 - smoothstep(0.002, mortar_w, d_bed_m))
        + (1.0 - smoothstep(0.002, mortar_w * 0.85, d_col_m)) * mix(0.55, 0.92, ashlar_mode);
    let mortar_c = saturate(mortar);

    // --- Crisp pale hydrothermal quartz fissure veins ---
    // Anchored along diagonal tension fractures cutting obliquely across foliation planes.
    let q_dir1 = normalize(vec3f(0.76, -0.52, 0.39));
    let q_dir2 = normalize(vec3f(-0.34, 0.78, 0.52));
    let q_warp = (warp_n.x - 0.5) * 0.58 + (warp_m.x - 0.5) * 0.16;
    let q_plane1 = abs(fract((dot(p_m, q_dir1) + q_warp) * 0.34 + 0.18 * plate_rand) - 0.5);
    let q_plane2 = abs(fract((dot(p_m, q_dir2) + q_warp * 0.72) * 0.48 + 0.55) - 0.5);
    let q_break = smoothstep(0.30, 0.72, slate_noise3(p_m * 0.55 + vec3f(11.3, 2.7, 7.1), seed + 881u).x);
    let q_break2 = smoothstep(0.46, 0.82, slate_noise3(p_m * 0.85 + vec3f(3.2, 9.5, 1.4), seed + 919u).x);

    let q_thresh = mix(0.004, 0.0135, quartz_density);
    let v1 = (1.0 - smoothstep(q_thresh * 0.25, q_thresh, q_plane1)) * q_break;
    let v2 = (1.0 - smoothstep(q_thresh * 0.20, q_thresh * 0.72, q_plane2)) * q_break2 * 0.78;
    // Slight step-dislocation inside masonry (veins only match within individual quarried blocks!).
    let ashlar_gate = mix(1.0, smoothstep(0.55, 0.85, plate_rand2), ashlar_mode * 0.78);
    let quartz_mask = saturate(max(v1, v2) * ashlar_gate * (1.0 - mortar_c * 0.85));
    let quartz_edge = saturate((1.0 - smoothstep(q_thresh * 0.8, q_thresh * 2.2, min(q_plane1, q_plane2)))
        * q_break * ashlar_gate * (1.0 - quartz_mask));

    // --- Rain-darkened vertical runoff streaks ---
    // Projected gravity flow: vertical streaks originating under horizontal cleavage lips & sills.
    let horiz = vec2f(p_m.x * 1.15, p_m.z * 1.15);
    let streak_a = slate_noise3(vec3f(horiz.x * 1.4, p_m.y * 0.16, horiz.y * 1.4), seed + 401u).x;
    let streak_b = slate_noise3(vec3f(horiz.x * 3.8 + 4.3, p_m.y * 0.28, horiz.y * 3.8), seed + 439u).x;
    let streak_c = slate_noise3(vec3f(horiz.x * 8.5, p_m.y * 0.48, horiz.y * 8.5 + 2.1), seed + 467u).x;
    let vertical_face = 1.0 - smoothstep(0.45, 0.92, abs(ng.y));
    let under_lip = smoothstep(0.0, 0.14, 0.14 - bed_f) * 0.35 + overhang_hint * 0.55;
    let tidal_wet = 1.0 - smoothstep(0.25, 2.35, p_m.y);
    let streak_raw = smoothstep(0.40, 0.74, streak_a * 0.52 + streak_b * 0.31 + streak_c * 0.17);
    let wet_streak = saturate(wetness * (streak_raw * vertical_face * 0.88
        + under_lip * 0.5 + tidal_wet * 0.95));

    // --- Subtle coastal lichen / moss only on upward-facing sheltered dry ledges ---
    let up_facing = smoothstep(0.48, 0.88, ng.y);
    let lichen_n = slate_noise3(p_m * 1.7 + vec3f(7.2, 0.0, 3.1), seed + 613u).x;
    let lichen = saturate(up_facing * smoothstep(0.64, 0.86, lichen_n)
        * smoothstep(1.3, 3.2, p_m.y) * (1.0 - quartz_mask) * (1.0 - mortar_c) * 0.62);

    // Base blue-black highland slate palette (calibrated for atmospheric northern overcast sky).
    let base_cool = vec3f(0.036, 0.047, 0.062);
    let base_dark = vec3f(0.019, 0.025, 0.036);
    let base_warm = vec3f(0.044, 0.046, 0.050);
    var albedo = mix(base_dark, base_cool, 0.25 + 0.65 * plate_rand);
    // Occasional slightly warmer iron-slate block in watchtower masonry for quiet natural rhythm.
    albedo = mix(albedo, base_warm, smoothstep(0.76, 0.98, plate_rand2) * mix(0.22, 0.48, ashlar_mode));
    // Broad subtle rock weathering gradient (low amplitude so noise never looks mottly).
    albedo *= 0.86 + 0.26 * warp_n.x;

    // Slight darkening inside deep joints/mortar.
    albedo = mix(albedo, vec3f(0.014, 0.017, 0.022), mortar_c * 0.72);
    // Dark slate breccia border around quartz veins increases crisp figure-ground contrast.
    albedo = mix(albedo, vec3f(0.012, 0.016, 0.023), quartz_edge * 0.55);

    let r_base = mix(0.41, 0.56, plate_rand) + mortar_c * 0.26;
    let flow_dir = normalize(vec3f(0.0, -1.0, 0.0) - ng * dot(vec3f(0.0, -1.0, 0.0), ng) + vec3f(1e-4, 0.0, 1e-4));
    let macro_n = normalize(ng + 0.08 * (warp_n.yzw - 0.5) * select(1.0, 0.18, ashlar_mode > 0.5));
    let seam_tangent = normalize(cross(bed_n, ng) + vec3f(1e-4, 0.0, 0.0));
    let mica_align = saturate(abs(dot(ng, bed_n)) * 0.75 + 0.25);

    let core = ContinuumMacroState(
        d_seam_m, seam_tangent, plate_id, flow_dir, wet_streak,
        albedo, r_base, ashlar_mode, macro_n, (plate_rand - 0.5) * 0.025
    );
    return SlateMacro(core, quartz_mask, quartz_edge, wet_streak, mica_align, lichen, bed_n, bed_t, mortar_c);
}

// ---------------------------------------------------------------------------
// Complete 3-Scale Causal Continuum Slate Evaluator
// ---------------------------------------------------------------------------
fn continuum_slate_surface(p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
                           controls: vec4f, ashlar_mode: f32, overhang_hint: f32) -> SlateSurface {
    let seed = u32(controls.x);
    let dip_deg = controls.y;
    let wetness = controls.z;
    let quartz_density = controls.w;

    // Layer 1: Live 3D Macro geology & runoff history
    let mac = slate_macro_eval(p_m, ng, seed, dip_deg, wetness, quartz_density, ashlar_mode, overhang_hint);

    // Layer 2: GPU-prebaked 2x256^2 linear-moment pyramid (directional: allow_rotate = false!)
    // Offset coordinates per plate_id so adjacent slate courses break grain cleanly.
    let plate_off = vec3f(
        f32(mac.core.plate_id & 255u) * 0.0029,
        f32((mac.core.plate_id >> 8u) & 255u) * 0.0017,
        f32((mac.core.plate_id >> 16u) & 255u) * 0.0031
    ) * 40.0;
    let p_sample = p_m + plate_off;

    // Rotate sampling coordinates slightly by foliation dip so planar cleavage reads along strata.
    let t_intact = continuum_tri_sample_meso(0u, p_sample, ng, fp, SLATE_PITCH_M, SLATE_GAIN,
        seed, mac.core.plate_id, false, true);
    let t_wet = continuum_tri_sample_meso(1u, p_sample, ng, fp, SLATE_PITCH_M, SLATE_GAIN,
        seed, mac.core.plate_id, false, true);
    let meso = continuum_mix(t_intact, t_wet, mac.wet_streak);
    let m = continuum_reconstruct_moments(meso);

    // Layer 3: Band-gated analytic Micro cleavage chatter, bruised edges & mica flakes
    let frame_ts = continuum_surface_frame(mac.core.macro_normal_ws);
    var micro_slope = vec2f(0.0);
    var micro_albedo_delta = vec3f(0.0);
    var micro_loss = 0.0;
    var mica_flake = 0.0;
    var mica_n = mac.core.macro_normal_ws;

    // Band 1: fine razor foliation chatter (25 cycles/m - 110 cycles/m)
    let g1 = continuum_band_gain(fp.min_axis_m, 24.0, 110.0);
    if g1 > 0.0 {
        let strike_p = dot(p_m, mac.bed_n) * 46.0;
        let lateral = dot(p_m, mac.bed_t) * 8.0;
        let chatter_n = slate_noise3(vec3f(lateral, strike_p, f32(mac.core.plate_id & 63u) * 0.13), seed + 701u);
        let lip = (1.0 - smoothstep(0.0, 0.045, mac.core.d_seam_m));
        let lam_s = (chatter_n.y - 0.5) * 0.42 * g1;
        let lip_s = lip * (chatter_n.x - 0.5) * 0.55 * g1;
        micro_slope += vec2f(lam_s * 0.25 + lip_s, lam_s + lip_s * 0.35);
        micro_albedo_delta += vec3f(0.032, 0.036, 0.044) * lip * g1;
        micro_albedo_delta += vec3f(0.018 * (chatter_n.x - 0.5)) * g1;
        micro_loss += (1.0 - g1 * g1) * 0.018;
    } else {
        micro_loss += 0.018;
    }

    // Band 2: crisp quartz crystal facets & dielectric mica cleavage glints (only when close)
    if continuum_band_active(fp.min_axis_m, 65.0) {
        let g2 = continuum_band_gain(fp.min_axis_m, 65.0, 260.0);
        let cell_p = floor(p_m * 115.0);
        let cell_h = continuum_hash(bitcast<u32>(i32(cell_p.x)) ^ continuum_hash(bitcast<u32>(i32(cell_p.y))
            ^ continuum_hash(bitcast<u32>(i32(cell_p.z)) ^ seed)));
        let r_a = f32(cell_h & 1023u) * (1.0 / 1024.0);
        let r_b = f32((cell_h >> 10u) & 1023u) * (1.0 / 1024.0);
        let r_c = f32((cell_h >> 20u) & 1023u) * (1.0 / 1024.0);
        // Mica flakes lie nearly parallel to foliation plane and only cover ~8% of slate surface.
        let hit_mica = smoothstep(0.84, 0.96, r_c) * (1.0 - mac.quartz_mask) * (1.0 - mac.mortar);
        mica_flake = hit_mica * (0.45 + 0.55 * mac.mica_align) * g2;
        let tilt = vec3f(r_a - 0.5, r_b - 0.5, 0.0) * 0.28;
        mica_n = normalize(mix(mac.bed_n, ng, 0.45) + tilt);
        // Tiny crystalline relief inside pale quartz veins.
        if mac.quartz_mask > 0.02 {
            micro_slope += vec2f(r_a - 0.5, r_b - 0.5) * 0.48 * mac.quartz_mask * g2;
        }
    }

    // Also include meso-bank mica mask gently so distant cleavage faces still retain faint sheen.
    let total_mica = saturate(mica_flake + meso.second_mask.w * 0.16 * mac.mica_align
        * (1.0 - mac.quartz_mask) * (1.0 - mac.mortar));

    // Compose albedo: dark slate + meso residual + micro bruised edges, then quartz & coastal lichen.
    var albedo = continuum_compose_albedo(mac.core.albedo_mean, meso.pigment_phase.rgb * 2.8, 1.0,
        micro_albedo_delta * 6.0, 0.45);
    // Rain-darkened vertical runoff: internal total reflection deepens dark slate pigment cleanly.
    albedo *= mix(1.0, 0.44, mac.wet_streak);

    // Pale milky highland quartz veins (crisp high-value contrast against wet blue-black slate!).
    let q_base = mix(vec3f(0.56, 0.58, 0.57), vec3f(0.39, 0.42, 0.44), mac.wet_streak);
    albedo = mix(albedo, q_base, mac.quartz_mask * 0.92);

    // Restrained coastal olive-sage lichen tucked onto dry upper ledge shelves.
    let lichen_col = vec3f(0.11, 0.135, 0.088);
    albedo = mix(albedo, lichen_col, mac.lichen * (1.0 - mac.wet_streak * 0.65));

    // Compose normals via Reoriented Normal Mapping (RNM) in the macro tangent frame.
    let detail_ts = normalize(vec3f(-m.mu * 1.15 - micro_slope, 1.0));
    let mortar_n = normalize(vec3f(
        -vec2f(mac.mortar * 0.25 * (slate_rand1(mac.core.plate_id) - 0.5)), 1.0
    ));
    let combined_ts = continuum_rnm(mortar_n, detail_ts);
    let world_n = normalize(frame_ts * combined_ts);

    // Single-ledger roughness: fold linear-moment covariance (via m.r_eff) + unresolved micro variance.
    var rough = continuum_fold_residual_variance(m.r_eff, micro_loss);
    // Mortar recesses are rough and matte; wet vertical runoff streaks turn sleek and glossy!
    rough = mix(rough, 0.86, mac.mortar * 0.88);
    rough = mix(rough, 0.12 + 0.09 * m.r_eff, mac.wet_streak * (1.0 - mac.mortar * 0.7));
    rough = mix(rough, mix(0.28, 0.15, mac.wet_streak), mac.quartz_mask * 0.85);
    rough = mix(rough, 0.88, mac.lichen * 0.7);
    rough = clamp(rough, 0.09, 0.95);

    // Water film slightly elevates dielectric F0 from 0.044 toward smooth wet coat response.
    let f0 = mix(mix(SLATE_F0, SLATE_QUARTZ_F0, mac.quartz_mask), vec3f(0.052), mac.wet_streak * 0.55);
    let cavity = saturate(1.0 - 0.62 * mac.mortar - 0.22 * (1.0 - saturate(m.mu.y * 0.5 + 0.5)) * (1.0 - ashlar_mode * 0.5));

    return SlateSurface(
        albedo, world_n, rough, f0, mac.wet_streak, mac.quartz_mask,
        total_mica, mica_n, meso.slope_height_r4.z + mac.core.macro_height_m * 1000.0, cavity
    );
}

// ---------------------------------------------------------------------------
// Energy-conserving direct PBR lobe with optional dielectric mica flake response
// ---------------------------------------------------------------------------
fn slate_eval_brdf(s: SlateSurface, v_ws: vec3f, l_ws: vec3f) -> vec3f {
    let basis = continuum_surface_frame(s.normal);
    let v_ts = transpose(basis) * v_ws;
    let l_ts = transpose(basis) * l_ws;
    if min(v_ts.z, l_ts.z) <= 0.0 { return vec3f(0.0); }
    let f_host = continuum_fast_far_brdf(v_ts, l_ts, s.albedo, s.roughness, s.f0);
    // Strictly energy-conserving dielectric mica blend: f = (1 - a)*f_host + a*f_flake
    if s.mica_mask > 0.01 {
        let mb = continuum_surface_frame(s.mica_normal);
        let vm = transpose(mb) * v_ws;
        let lm = transpose(mb) * l_ws;
        if min(vm.z, lm.z) > 0.0 {
            let f_flake = continuum_smooth_ggx_lobe(vm, lm, 0.14, vec3f(0.053));
            let a = s.mica_mask * 0.34;
            return (1.0 - a) * f_host + a * f_flake;
        }
    }
    return f_host;
}
