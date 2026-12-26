//@import "../../stdlib/core/frame_uniform.wgsl" as sys
//@import "../../stdlib/materials/cornea.wgsl" as optics
//@import "./gnm_shared_scene.wgsl" as scene

// AAA Unified GNM Face Shader — 3-Mip 4-Slice Flattened Head Atlas + Procedural BioSkin
// + Follicle Scalp/Beard Under-Coat + Real Hair & Rim Shadow Reception
// + 3-MRT Subsurface Irradiance / Specular / Crisp Albedo Separation
// + Analytic Studio Softbox IBL (Skin, Lips, Teeth & Cornea).
//
// LFAP v1 packed atlas. Offsets in words [2..6], crop and scales in [8..15].
// N contains four mip-major anatomy slices. S/T/W/D use the front-face crop.
//   - Slice 0: AnatomyPriorAtlas  (thickness_mm, px_per_mm_norm, sun_exposure, cavity_ao)
//   - Slice 1: LangerFlowAtlas    (cos2theta, sin2theta, pore_scale, oil_baseline)
//   - Slice 2: TissueBaselineAtlas (blood_zone, melanin_zone, oxygen_zone, lip_mask)
//   - Slice 3: MesoAnatomyAtlas   (scalp_foll, beard_foll, meso_crease, micro_r_var)

@group(1) @binding(0) var<storage, read> Body: array<vec4f>;
@group(1) @binding(1) var<storage, read> Rest: array<vec4f>;
@group(1) @binding(2) var<storage, read> OpaqueDraw: array<vec4f>;
@group(1) @binding(3) var<storage, read> CorneaDraw: array<vec4f>;
@group(1) @binding(4) var<storage, read> Normals: array<vec4f>;
@group(1) @binding(5) var<storage, read> Style: array<vec4f>;
@group(1) @binding(6) var<storage, read> Lens: array<vec4f>;
@group(1) @binding(7) var<storage, read> TissueZone: array<vec4f>;
@group(1) @binding(8) var<storage, read> FaceAtlas: array<u32>;

@group(3) @binding(0) var Light: texture_depth_2d;      // Face key shadow map (1536x1536)
@group(3) @binding(1) var Z: texture_depth_2d;          // Depth (cornea pass only)
@group(3) @binding(2) var HairLight: texture_depth_2d;  // Hair shadow map (1536x1536)
@group(3) @binding(3) var RimLight: texture_depth_2d;   // Face-only rim shadow map (1536x1536) (Review Item #6!)

const ATLAS_RES: u32 = 1024u;
const FOLD_SHARE: f32 = 0.35;

const IOR_TEAR: f32 = 1.336;
const IOR_CORNEA: f32 = 1.376;
const IOR_MUCOSA: f32 = 1.345;
const IOR_SEBUM: f32 = 1.440;
const IOR_AQUEOUS: f32 = 1.336;

// -----------------------------------------------------------------------------
// 1. Metal NaN-Safe Math, Hash, Trilinear Atlas Sampling & Bandlimited Primitives
// -----------------------------------------------------------------------------
fn safe_sqrt(x: f32) -> f32 { return sqrt(max(x, 0.0)); }
fn safe_pow(x: f32, e: f32) -> f32 { return pow(max(x, 1e-6), e); }
fn pow5(x: f32) -> f32 { let t = saturate(x); let t2 = t * t; return t2 * t2 * t; }
fn safe_norm(v: vec3f, fb: vec3f) -> vec3f {
    let d2 = dot(v, v);
    return select(fb, v * inverseSqrt(max(d2, 1e-12)), d2 > 1e-12);
}
fn f0_from_ior(ior: f32) -> f32 { let r = (max(ior, 1.0001) - 1.0) / (max(ior, 1.0001) + 1.0); return r * r; }
fn schlick3(f0: vec3f, cos_t: f32) -> vec3f { return mix(f0, vec3f(1.0), pow5(1.0 - saturate(cos_t))); }

fn fold_slope_variance(r_base: f32, c_loss: f32) -> f32 {
    let rb = max(r_base, 0.015);
    let a = rb * rb;
    return safe_sqrt(safe_sqrt(a * a + 0.5 * max(c_loss, 0.0)));
}

fn band_gain(fp_uv: f32, freq: f32) -> f32 {
    return 1.0 - smoothstep(0.30, 0.88, max(fp_uv, 0.0) * max(freq, 0.0));
}

// LFAP offsets are in words. For resolution r, preceding mip texels
// sum to (res0² - r²) * 4/3 per slice.
struct AtlasQuad { taps: vec4u, f: vec2f }

fn atlas_quad(uv: vec2f, res: u32) -> AtlasQuad {
    let p = clamp(uv * f32(res) - 0.5, vec2f(0.0), vec2f(f32(res - 1u)));
    let lo = vec2u(p);
    let hi = min(lo + 1u, vec2u(res - 1u));
    let taps = vec4u(lo.x, hi.x, lo.x, hi.x) + res * vec4u(lo.y, lo.y, hi.y, hi.y);
    return AtlasQuad(taps, fract(p));
}

fn decode_atlas_n(slice_id: u32, word: u32) -> vec4f {
    let a = unpack4x8unorm(word);
    if slice_id == 0u { return vec4f(1.5 + 44.0 * a.x, 0.35 + 2.65 * a.y, a.zw); }
    if slice_id == 1u { return vec4f(unpack4x8snorm(word).xy, a.zw); }
    return a;
}

fn sample_face_atlas_mip(slice_id: u32, mip: u32, uv: vec2f) -> vec4f {
    let res = ATLAS_RES >> mip;
    let quad = atlas_quad(uv, res);
    let base = FaceAtlas[2] + 16u * (ATLAS_RES * ATLAS_RES - res * res) / 3u + slice_id * res * res;
    let i = quad.taps + base;
    let a = decode_atlas_n(slice_id, FaceAtlas[i.x]);
    let b = decode_atlas_n(slice_id, FaceAtlas[i.y]);
    let c = decode_atlas_n(slice_id, FaceAtlas[i.z]);
    let d = decode_atlas_n(slice_id, FaceAtlas[i.w]);
    return mix(mix(a, b, quad.f.x), mix(c, d, quad.f.x), quad.f.y);
}

fn sample_face_atlas(slice_id: u32, uv: vec2f, fp_uv: f32) -> vec4f {
    let lod = clamp(log2(max(fp_uv * f32(ATLAS_RES), 1.0)), 0.0, 2.0);
    let m = u32(lod);
    let a = sample_face_atlas_mip(slice_id, m, uv);
    if fract(lod) == 0.0 { return a; }
    return mix(a, sample_face_atlas_mip(slice_id, m + 1u, uv), fract(lod));
}

fn skin_coords(uv: vec2f, fp_uv: f32, res: u32) -> vec3f {
    let u0 = vec2f(bitcast<f32>(FaceAtlas[8]), bitcast<f32>(FaceAtlas[9]));
    let side = bitcast<f32>(FaceAtlas[10]);
    let lod = clamp(log2(max(fp_uv * f32(res) / side, 1.0)), 0.0, 3.0);
    return vec3f((uv - u0) / side, lod);
}

struct SkinMomentTap { mu: vec2f, cav: f32, q: vec3f }
struct SkinMoments { mu: vec2f, cav: f32, tr_c: f32, c_xx: f32, c_xy: f32, c_yy: f32 }

// Equivalent to unpack2x16float for finite nonnegative variances. Loft's
// portable pass validator lacks SHADER_FLOAT16_IN_FLOAT32. Rebase normal
// exponents by 127 - 15 and decode subnormals in exact multiples of 2^-24.
fn unpack_variances(word: u32) -> vec2f {
    let bits = vec2u(word & 0xffffu, word >> 16u);
    let normal = bitcast<vec2f>((bits << vec2u(13u)) + vec2u(0x38000000u));
    return select(normal, vec2f(bits) * (1.0 / 16777216.0), bits < vec2u(0x400u));
}

fn decode_skin_s(w0: u32, w1: u32) -> SkinMomentTap {
    let s = unpack4x8snorm(w0);
    let mu = s.xy * abs(s.xy) * bitcast<f32>(FaceAtlas[11]);
    let diag = unpack_variances(w1);
    let c_xy = s.w * sqrt(diag.x * diag.y);
    // Restore Q before any filtering, including the first bilinear pair.
    let q = vec3f(diag.x + mu.x * mu.x, c_xy + mu.x * mu.y, diag.y + mu.y * mu.y);
    return SkinMomentTap(mu, unpack4x8unorm(w0).z, q);
}

fn mix_moments(a: SkinMomentTap, b: SkinMomentTap, t: f32) -> SkinMomentTap {
    return SkinMomentTap(mix(a.mu, b.mu, t), mix(a.cav, b.cav, t), mix(a.q, b.q, t));
}

fn skin_s_level(uv: vec2f, mip: u32) -> SkinMomentTap {
    let res = ATLAS_RES >> mip;
    let quad = atlas_quad(uv, res);
    let i = FaceAtlas[3] + 2u * (quad.taps + 4u * (ATLAS_RES * ATLAS_RES - res * res) / 3u);
    let a = decode_skin_s(FaceAtlas[i.x], FaceAtlas[i.x + 1u]);
    let b = decode_skin_s(FaceAtlas[i.y], FaceAtlas[i.y + 1u]);
    let c = decode_skin_s(FaceAtlas[i.z], FaceAtlas[i.z + 1u]);
    let d = decode_skin_s(FaceAtlas[i.w], FaceAtlas[i.w + 1u]);
    return mix_moments(mix_moments(a, b, quad.f.x), mix_moments(c, d, quad.f.x), quad.f.y);
}

fn sample_skin_s(uv: vec2f, fp_uv: f32) -> SkinMoments {
    let p = skin_coords(uv, fp_uv, ATLAS_RES);
    if any(p.xy <= vec2f(0.0)) || any(p.xy >= vec2f(1.0)) { return SkinMoments(); }
    let m = u32(p.z);
    var tap = skin_s_level(p.xy, m);
    if fract(p.z) > 0.0 {
        tap = mix_moments(tap, skin_s_level(p.xy, m + 1u), fract(p.z));
    }
    let diagonal = max(tap.q.xz - tap.mu * tap.mu, vec2f(0.0));
    let bound = sqrt(diagonal.x * diagonal.y);
    let xy = clamp(tap.q.y - tap.mu.x * tap.mu.y, -bound, bound);
    return SkinMoments(tap.mu, tap.cav, diagonal.x + diagonal.y, diagonal.x, xy, diagonal.y);
}

// T, W, D are addressed by their offset slots in the header.
const PIGMENT: u32 = 4u;
const FOLDS: u32 = 5u;
const DIRECTION: u32 = 6u;

fn decode_skin_word(slot: u32, word: u32) -> vec4f {
    let s = unpack4x8snorm(word);
    let u = unpack4x8unorm(word);
    if slot == PIGMENT {
        let scales = vec3f(bitcast<f32>(FaceAtlas[12]), bitcast<f32>(FaceAtlas[13]), bitcast<f32>(FaceAtlas[14]));
        return vec4f(s.xyz * abs(s.xyz) * scales, u.w);
    }
    if slot == FOLDS { return vec4f(s.xy * abs(s.xy) * bitcast<f32>(FaceAtlas[15]), u.zw); }
    return vec4f(s.xy, u.zw);
}

fn skin_level(slot: u32, res0: u32, uv: vec2f, mip: u32) -> vec4f {
    let res = res0 >> mip;
    let quad = atlas_quad(uv, res);
    let i = quad.taps + FaceAtlas[slot] + 4u * (res0 * res0 - res * res) / 3u;
    let a = decode_skin_word(slot, FaceAtlas[i.x]);
    let b = decode_skin_word(slot, FaceAtlas[i.y]);
    let c = decode_skin_word(slot, FaceAtlas[i.z]);
    let d = decode_skin_word(slot, FaceAtlas[i.w]);
    return mix(mix(a, b, quad.f.x), mix(c, d, quad.f.x), quad.f.y);
}

fn skin_map(slot: u32, res: u32, uv: vec2f, fp_uv: f32) -> vec4f {
    let p = skin_coords(uv, fp_uv, res);
    if any(p.xy <= vec2f(0.0)) || any(p.xy >= vec2f(1.0)) { return vec4f(0.0); }
    let m = u32(p.z);
    let a = skin_level(slot, res, p.xy, m);
    if fract(p.z) == 0.0 { return a; }
    return mix(a, skin_level(slot, res, p.xy, m + 1u), fract(p.z));
}

fn sample_skin_t(uv: vec2f, fp_uv: f32) -> vec4f { return skin_map(PIGMENT, ATLAS_RES, uv, fp_uv); }
fn sample_skin_w(uv: vec2f, fp_uv: f32) -> vec4f { return skin_map(FOLDS, ATLAS_RES, uv, fp_uv); }
fn sample_skin_d(uv: vec2f, fp_uv: f32) -> vec4f { return skin_map(DIRECTION, 256u, uv, fp_uv); }

fn hash_u(v: u32) -> u32 {
    var h = v;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return h ^ (h >> 16u);
}

fn hash2(c: vec2i, seed: u32) -> u32 {
    return hash_u(bitcast<u32>(c.x) * 0x8da6b343u ^ bitcast<u32>(c.y) * 0xd8163841u ^ seed);
}

fn rand01(h: u32) -> f32 { return f32(h >> 8u) * (1.0 / 16777216.0); }

fn hash3f(p: vec3f) -> f32 {
    let q = vec3i(floor(p));
    return rand01(hash_u(bitcast<u32>(q.x) * 0x8da6b343u ^ bitcast<u32>(q.y) * 0xd8163841u ^ bitcast<u32>(q.z) * 0x9e3779b9u));
}

fn noise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let n00 = mix(hash3f(i), hash3f(i + vec3f(1.0, 0.0, 0.0)), u.x);
    let n10 = mix(hash3f(i + vec3f(0.0, 1.0, 0.0)), hash3f(i + vec3f(1.0, 1.0, 0.0)), u.x);
    let n01 = mix(hash3f(i + vec3f(0.0, 0.0, 1.0)), hash3f(i + vec3f(1.0, 0.0, 1.0)), u.x);
    let n11 = mix(hash3f(i + vec3f(0.0, 1.0, 1.0)), hash3f(i + vec3f(1.0, 1.0, 1.0)), u.x);
    return mix(mix(n00, n10, u.y), mix(n01, n11, u.y), u.z);
}

fn vnoise_d(p: vec2f, seed: u32) -> vec3f {
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = f * f * (vec2f(3.0) - 2.0 * f);
    let du = 6.0 * f * (vec2f(1.0) - f);
    let a = rand01(hash2(i, seed));
    let b = rand01(hash2(i + vec2i(1, 0), seed));
    let c = rand01(hash2(i + vec2i(0, 1), seed));
    let d = rand01(hash2(i + vec2i(1, 1), seed));
    let k1 = b - a;
    let k2 = c - a;
    let k3 = a - b - c + d;
    return vec3f(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y, du.x * (k1 + k3 * u.y), du.y * (k2 + k3 * u.x));
}

fn fbm_bl(uv: vec2f, base_freq: f32, fp_uv: f32, seed: u32) -> vec4f {
    var sum = 0.0;
    var grad = vec2f(0.0);
    var norm = 0.0;
    var lost = 0.0;
    var freq = base_freq;
    var amp = 0.5;
    for (var o = 0u; o < 3u; o = o + 1u) {
        let g = band_gain(fp_uv, freq);
        let n = vnoise_d(uv * freq + vec2f(f32(o) * 13.7, f32(o) * 7.3), seed + o * 1013u);
        sum += amp * (0.5 + g * (n.x - 0.5));
        grad += (amp * g * freq) * n.yz;
        lost += (1.0 - g * g) * (amp * amp * 0.025);
        norm += amp;
        freq *= 2.04;
        amp *= 0.5;
    }
    let inv = 1.0 / max(norm, 1e-5);
    return vec4f(sum * inv, grad * inv, lost);
}

// Poisson-clustered organic freckles / lentigines (multi-scale, clustered, never regular grid!)
fn freckle_layer(uv: vec2f, freq: f32, density: f32, fp_uv: f32, seed: u32) -> f32 {
    let gain = band_gain(fp_uv, freq * 1.4);
    if gain <= 0.01 || density <= 0.01 { return 0.0; }
    let q = uv * freq;
    let ij = vec2i(floor(q));
    let f = fract(q);
    var acc = 0.0;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let h = hash2(ij + vec2i(i, j), seed);
            let p_spawn = rand01(h);
            if p_spawn < density {
                let cx = rand01(hash_u(h + 131u)) * 0.82 + 0.09;
                let cy = rand01(hash_u(h + 263u)) * 0.82 + 0.09;
                let d = vec2f(f32(i) + cx, f32(j) + cy) - f;
                let ang = rand01(hash_u(h + 521u)) * scene::TAU;
                let ca = cos(ang); let sa = sin(ang);
                let dr = vec2f(d.x * ca - d.y * sa, (d.x * sa + d.y * ca) * (0.72 + 0.55 * rand01(hash_u(h + 719u))));
                let rad = 0.14 + 0.24 * safe_pow(rand01(hash_u(h + 911u)), 1.6);
                let r2 = dot(dr, dr) / (rad * rad);
                if r2 < 1.8 {
                    let strength = 0.35 + 0.65 * rand01(hash_u(h + 1223u));
                    acc = max(acc, exp(-2.4 * r2) * strength);
                }
            }
        }
    }
    return acc * gain;
}

struct CellRelief { height: f32, grad_uv: vec2f, cavity: f32, lost_var: f32 }

fn cell_relief(uv: vec2f, cells: f32, rad_f: f32, sign_dir: f32, fp_uv: f32, seed: u32) -> CellRelief {
    let gain = band_gain(fp_uv, cells * 1.45);
    let lost = (1.0 - gain * gain) * 0.016;
    if gain <= 0.002 { return CellRelief(0.0, vec2f(0.0), 0.10 * rad_f, lost); }
    let q = uv * cells;
    let ij = vec2i(floor(q));
    let f = fract(q);
    var best_d2 = 1e6;
    var best_v = vec2f(0.0);
    var best_h = 0u;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let off = vec2i(i, j);
            let h = hash2(ij + off, seed);
            let delta = vec2f(off) + vec2f(rand01(h) * 0.68 + 0.16, rand01(hash_u(h + 6037u)) * 0.68 + 0.16) - f;
            let d2 = dot(delta, delta);
            if d2 < best_d2 { best_d2 = d2; best_v = delta; best_h = h; }
        }
    }
    let rad = max(rad_f * (0.70 + 0.58 * rand01(hash_u(best_h + 1931u))), 0.08);
    let t = best_d2 / (rad * rad);
    if t >= 1.30 { return CellRelief(0.0, vec2f(0.0), 0.0, lost); }
    let depth = 0.55 + 0.45 * rand01(hash_u(best_h + 4099u));
    var h_val = 0.0;
    var dh_df = vec2f(0.0);
    var cav = 0.0;
    if t < 1.0 {
        let w = 1.0 - t;
        h_val = sign_dir * depth * w * w * gain;
        dh_df = sign_dir * depth * (4.0 * w / (rad * rad)) * best_v * gain;
        cav = w * w * depth * gain;
    }
    return CellRelief(h_val, dh_df * cells, cav, lost);
}

struct GaborRelief { height: f32, grad_uv: vec2f, lost_var: f32 }

fn langer_gabor(uv: vec2f, cells: f32, t_uv: vec2f, b_uv: vec2f, fp_uv: f32, seed: u32) -> GaborRelief {
    // C1-continuous anisotropic domain-warped Langer micro-creases (zero random-phase foil spikes!)
    let gain = band_gain(fp_uv, cells * 1.4);
    let lost = (1.0 - gain * gain) * 0.018;
    if gain <= 0.002 { return GaborRelief(0.0, vec2f(0.0), lost); }
    let u_l = dot(uv, t_uv);
    let v_l = dot(uv, b_uv);
    let warp = vnoise_d(uv * (cells * 0.22), seed + 3313u).x - 0.5;
    let p_a = vec2f(u_l * cells * 0.36, v_l * cells * 1.35 + warp * 0.85);
    let n1 = vnoise_d(p_a, seed);
    let n2 = vnoise_d(p_a * 1.92 + vec2f(17.3, 9.1), seed + 7127u);
    let h = (n1.x - 0.5) * 0.68 + (n2.x - 0.5) * 0.32;
    let dh_du = (n1.y * 0.68 + n2.y * 1.92 * 0.32) * (cells * 0.36);
    let dh_dv = (n1.z * 0.68 + n2.z * 1.92 * 0.32) * (cells * 1.35);
    let grad_uv = (dh_du * t_uv + dh_dv * b_uv) * gain;
    return GaborRelief(h * gain, grad_uv, lost);
}

// -----------------------------------------------------------------------------
// 2. BioSkinRGB 2-Layer Beer-Lambert (RMSE = 0.00671) + OpenPBR GGX
// -----------------------------------------------------------------------------
fn bioskin_reflectance(brown: f32, red: f32, blood: f32, oxygen: f32, thickness_mm: f32, orc_tint: f32) -> vec3f {
    // Gum and lip tint can be reduced or zero on an Orc. Classify by style.
    let orc = Style[1].x;
    let m_tot = clamp(0.006 + 0.345 * safe_pow(saturate(brown), 1.32), 0.004, 0.42);
    let eu_ratio = clamp(0.74 + 0.24 * (saturate(brown) - saturate(red)), 0.36, 0.98);
    let sigma_m = vec3f(13.4840, 20.1202, 30.9707) + vec3f(3.2, 0.45, -4.1) * (0.74 - eu_ratio);

    let sigma_mel = select(sigma_m, vec3f(18.5113, 22.1943, 25.4390), Lens[2].z > 0.5 && orc < 0.001);
    let hb_tot = clamp(0.002 + 0.032 * safe_pow(saturate(blood), 1.15), 0.001, 0.048);
    let oxy_shift = clamp(oxygen, 0.25, 1.0) - 0.70;
    let sigma_hb = vec3f(6.4497, 17.1589, 10.5306) + vec3f(-11.5, -1.2, 3.2) * oxy_shift;

    let thick_f = clamp(thickness_mm / 15.0, 0.16, 1.45);
    let epi_trans = exp(-m_tot * sigma_mel);
    let derm_trans = exp(-hb_tot * sigma_hb * (0.68 + 0.32 * thick_f));
    let base_dermis = select(vec3f(0.8531, 0.5748, 0.4534), vec3f(0.8030, 0.5683, 0.4440), Lens[2].z > 0.5 && orc < 0.001);
    let epi_floor = vec3f(0.0540, 0.0322, 0.0228);

    var r = epi_trans * base_dermis * derm_trans + epi_floor * (vec3f(1.0) - epi_trans);

    if orc_tint > 0.001 {
        let sigma_orc = vec3f(1.48, 0.54, 1.72);
        let orc_att = exp(-orc_tint * (0.44 + 0.62 * saturate(brown)) * sigma_orc);
        r = mix(r, r * orc_att * vec3f(0.88, 1.24, 0.72), saturate(orc_tint));
    }
    return clamp(r, vec3f(0.008), vec3f(0.96));
}

fn skin_sss_radius_mm(brown: f32, blood: f32, orc: f32, scar_core: f32, thick_mm: f32) -> vec3f {
    let mel_damp = mix(1.0, 0.38, safe_pow(saturate(brown), 1.1));
    let blood_f = mix(1.12, 0.86, saturate(blood));
    let thick_f = clamp(0.58 + 0.42 * (thick_mm / 12.0), 0.50, 1.28);
    let scar_f = mix(1.0, 0.52, saturate(scar_core));
    let base_h = vec3f(3.75, 1.48, 0.72) * mel_damp * blood_f * thick_f * scar_f;
    let base_o = vec3f(2.65, 3.05, 1.05) * mel_damp * thick_f * scar_f;
    return mix(base_h, base_o, saturate(orc));
}

fn ggx_brdf(n: vec3f, v: vec3f, l: vec3f, rough: f32, f0: vec3f) -> vec3f {
    return ggx_brdf_reg(n, v, l, rough, f0, 0.0);
}

fn ggx_brdf_reg(n: vec3f, v: vec3f, l: vec3f, rough: f32, f0: vec3f, dn_fp: f32) -> vec3f {
    let nl = max(dot(n, l), 0.0);
    let nv = max(dot(n, v), 0.001);
    if nl <= 0.0 { return vec3f(0.0); }
    let h = scene::unit3(v + l);
    let nh = max(dot(n, h), 0.0);
    let vh = max(dot(v, h), 0.0);
    // Cross product preserves tiny half-vector angles at the tear glint.
    let nh_x = cross(n, h);
    let sin2_nh = dot(nh_x, nh_x);
    let a_raw = max(rough * rough, 0.0004);
    let a_fp = min(dn_fp * 0.35, 0.18);
    let a2 = a_raw * a_raw + 0.012 * 0.012 + a_fp * a_fp;
    let d_den = sin2_nh + a2 * nh * nh;
    let d = a2 * scene::INV_PI / max(d_den * d_den, 1e-20);
    let k = (rough + 1.0) * (rough + 1.0) * 0.125;
    let gv = nv / (nv * (1.0 - k) + k);
    let gl = nl / (nl * (1.0 - k) + k);
    let f = schlick3(f0, vh);
    return (d * gv * gl * f) / max(4.0 * nv, 1e-5);
}

// -----------------------------------------------------------------------------
// 3. Analytic Physical Studio Softbox IBL & PCF Shadows (Key, Hair, Rim)
// -----------------------------------------------------------------------------
fn rect_softbox(refl: vec3f, box_dir: vec3f, half_sz: vec2f, roll: f32, rough: f32) -> f32 {
    let dir = scene::unit3(box_dir);
    let dz = dot(refl, dir);
    if dz <= 0.04 { return 0.0; }
    let r0 = safe_norm(cross(scene::UP, dir), vec3f(1.0, 0.0, 0.0));
    let u0 = cross(dir, r0);
    let cr = cos(roll);
    let sr = sin(roll);
    let bx = r0 * cr + u0 * sr;
    let by = -r0 * sr + u0 * cr;
    let pt = vec2f(dot(refl, bx), dot(refl, by)) / max(dz, 0.14);
    if Lens[2].z > 0.5 && Style[1].x < 0.001 && rough > 0.2 {
        // Separable panel integral, approximating erf(x) with tanh(1.2 x).
        let k = 1.2 / (2.0 * rough * rough);
        let e = 0.5 * (tanh(clamp((pt + half_sz) * k, vec2f(-9.0), vec2f(9.0)))
                     - tanh(clamp((pt - half_sz) * k, vec2f(-9.0), vec2f(9.0))));
        return e.x * e.y * smoothstep(0.04, 0.22, dz);
    }
    let corner = min(half_sz.x, half_sz.y) * 0.18;
    let q = abs(pt) - (half_sz - vec2f(corner));
    let sdf = length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - corner;
    let blur = max(0.014, rough * 0.92);
    let mask = 1.0 - smoothstep(-blur * 0.55, blur * 1.15, sdf);
    // Conserve approximate panel radiance as roughness broadens the reflection
    let area0 = half_sz.x * half_sz.y;
    let area_b = (half_sz.x + blur * 1.1) * (half_sz.y + blur * 1.1);
    let energy = area0 / max(area_b, 1e-4);
    // Slight realistic softbox center diffuser hotspot
    let norm_p = pt / max(half_sz, vec2f(0.04));
    let hotspot = 1.0 - 0.16 * clamp(dot(norm_p, norm_p), 0.0, 1.0);
    let front_fade = smoothstep(0.04, 0.22, dz);
    return mask * energy * hotspot * front_fade;
}

// Review Items #7 & #18: Real physical softbox panel radiance = diffuse_gain * PI / (4 * half_w * half_h).
// Rig 0: key_gain ~= 11.00, fill_gain ~= 9.35. Scales proportionally for Rig 1 & Rig 2.
// Visibility components mask key, fill and studio shell independently.
fn studio_softbox_env(refl: vec3f, rough: f32, rig_id: u32, visibility: vec3f) -> vec3f {
    let rig = scene::get_rig_lights(rig_id);
    var key_sz = vec2f(0.18, 0.23);
    var fill_sz = vec2f(0.09, 0.28);
    var cyc_gain = 0.58;
    var floor_col = vec3f(0.028, 0.026, 0.028);
    var cyc_col = vec3f(0.24, 0.28, 0.34);

    if rig_id == 1u {
        // Raking 75 deg dramatic studio: tall narrow key strip + subtle cool fill strip + dark stage
        key_sz = vec2f(0.11, 0.27);
        fill_sz = vec2f(0.075, 0.22);
        cyc_gain = 0.30;
        floor_col = vec3f(0.015, 0.016, 0.020);
        cyc_col = vec3f(0.16, 0.19, 0.25);
    } else if rig_id == 2u {
        // Overcast daylight: broad soft overhead sky window + wide gentle side bounce
        key_sz = vec2f(0.32, 0.28);
        fill_sz = vec2f(0.24, 0.22);
        cyc_gain = 0.95;
        floor_col = vec3f(0.075, 0.078, 0.082);
        cyc_col = vec3f(0.36, 0.41, 0.48);
    }

    let key_gain = 0.58 * scene::PI / max(4.0 * key_sz.x * key_sz.y, 1e-4);
    let fill_gain = 0.30 * scene::PI / max(4.0 * fill_sz.x * fill_sz.y, 1e-4);

    let key_box = rect_softbox(refl, rig.key_dir, key_sz, 0.10, rough) * visibility.x;
    let fill_box = rect_softbox(refl, rig.fill_dir, fill_sz, -0.06, rough) * visibility.y;

    let key_tint = rig.key_col * vec3f(1.04, 1.00, 0.95) * key_gain;
    let fill_tint = rig.fill_col * vec3f(0.92, 0.99, 1.08) * fill_gain;

    let up_t = smoothstep(-0.08, 0.72, refl.y);
    let cyc_band = smoothstep(0.12, 0.88, refl.y) * (0.65 + 0.35 * (1.0 - rough));
    let studio_shell = mix(floor_col, rig.dome_bot * 1.15, smoothstep(-0.85, 0.05, refl.y))
                     + cyc_col * cyc_band * cyc_gain * up_t;

    return studio_shell * visibility.z + key_tint * key_box + fill_tint * fill_box;
}

fn shadow_pcf(p: vec3f, n: vec3f, key: vec3f) -> f32 {
    let lc = scene::light_clip_dir(p + n * 0.14, key);
    let uv = vec2f(0.5 + 0.5 * lc.x, 0.5 - 0.5 * lc.y);
    if any(uv <= vec2f(0.005)) || any(uv >= vec2f(0.995)) { return 1.0; }
    let bias = max(0.0022, 0.0058 * (1.0 - max(0.0, dot(n, key))));
    let ref_z = lc.z - bias;
    let base = vec2i(uv * 1536.0);
    var sum = 0.0;
    for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
            let at = clamp(base + vec2i(dx, dy), vec2i(0), vec2i(1535));
            sum += select(0.0, 1.0, ref_z <= textureLoad(Light, at, 0));
        }
    }
    return sum * 0.04;
}

// Soft 3x3 PCF hair shadow map lookup (bangs & eyebrows onto forehead/eyelids/eyes)
fn hair_shadow_pcf(p: vec3f, n: vec3f, key: vec3f) -> f32 {
    let lc = scene::light_clip_dir(p + n * 0.09, key);
    let uv = vec2f(0.5 + 0.5 * lc.x, 0.5 - 0.5 * lc.y);
    if any(uv <= vec2f(0.005)) || any(uv >= vec2f(0.995)) { return 1.0; }
    let bias = max(0.0018, 0.0046 * (1.0 - max(0.0, dot(n, key))));
    let ref_z = lc.z - bias;
    let base = vec2i(uv * 1536.0);
    var sum = 0.0;
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let at = clamp(base + vec2i(dx, dy), vec2i(0), vec2i(1535));
            sum += select(0.0, 1.0, ref_z <= textureLoad(HairLight, at, 0));
        }
    }
    return sum * (1.0 / 9.0);
}

// Review Item #6: 3x3 PCF face-only rim shadow map lookup (kills white frosting on nose!)
fn rim_shadow_pcf(p: vec3f, n: vec3f, rim: vec3f) -> f32 {
    let lc = scene::light_clip_dir(p + n * 0.14, rim);
    let uv = vec2f(0.5 + 0.5 * lc.x, 0.5 - 0.5 * lc.y);
    if any(uv <= vec2f(0.005)) || any(uv >= vec2f(0.995)) { return 1.0; }
    let bias = max(0.0022, 0.0058 * (1.0 - max(0.0, dot(n, rim))));
    let ref_z = lc.z - bias;
    let base = vec2i(uv * 1536.0);
    var sum = 0.0;
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let at = clamp(base + vec2i(dx, dy), vec2i(0), vec2i(1535));
            sum += select(0.0, 1.0, ref_z <= textureLoad(RimLight, at, 0));
        }
    }
    return sum * (1.0 / 9.0);
}

// -----------------------------------------------------------------------------
// 4. Vertex Stages & Tangent Frame
// -----------------------------------------------------------------------------
struct Frag {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) q: vec3f,
    @location(2) n: vec3f,
    @location(3) uv: vec2f,
    @location(4) m0: vec4f,    // x=ao, y=strain, z=udim, w=mask_b (mouth_sock on 1001, tusk_w on 1006)
    @location(5) m1: vec4f,    // x=mask_a (lip/iris/teeth), y=brow_w, z=tooth_or_scar_core, w=tear_or_scar_rim
    @location(6) m2: vec4f,    // x=eyelid_w, yzw=camera_eye
    @location(7) m3: vec3f,    // symmetric F^T F - I in the rest tangent frame
}

fn build_frag(draw_row: vec4f) -> Frag {
    let idx = u32(draw_row.x);
    let p = Body[idx].xyz;
    let r0 = Rest[idx * 3u];
    let r1 = Rest[idx * 3u + 1u];
    let r2 = Rest[idx * 3u + 2u];
    let n_pack = Normals[idx];
    let ao = floor(n_pack.w) / 1024.0;
    let strain = fract(n_pack.w);
    let z2 = TissueZone[idx * 3u + 2u];
    return Frag(
        scene::project_pt(p, Lens[0], Lens[1], sys::frame.size.xy), p, r0.xyz, n_pack.xyz, draw_row.yz,
        vec4f(ao, strain, r1.y, r1.w),
        vec4f(r1.z, r2.x, z2.y, z2.z),
        vec4f(r2.y, scene::camera_eye(Lens[0], Lens[1])),
        Normals[17821u + idx].xyz,
    );
}

@vertex fn vs_shadow(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    return scene::light_clip_dir(Body[u32(OpaqueDraw[i].x)].xyz, rig.key_dir);
}

@vertex fn vs_rim_shadow(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    return scene::light_clip_dir(Body[u32(OpaqueDraw[i].x)].xyz, rig.rim_dir);
}

@fragment fn fs_depth() {}

@vertex fn vs_opaque(@builtin(vertex_index) i: u32) -> Frag {
    return build_frag(OpaqueDraw[i]);
}

@vertex fn vs_cornea(@builtin(vertex_index) i: u32) -> Frag {
    return build_frag(CorneaDraw[i]);
}

struct SurfFrame { t_ws: vec3f, b_ws: vec3f, fp_uv: f32 }

fn build_surf_frame(n: vec3f, dp_dx: vec3f, dp_dy: vec3f, duv_dx: vec2f, duv_dy: vec2f) -> SurfFrame {
    let det = duv_dx.x * duv_dy.y - duv_dx.y * duv_dy.x;
    let fb_t = safe_norm(cross(select(scene::UP, vec3f(1.0, 0.0, 0.0), abs(n.y) > 0.85), n), vec3f(1.0, 0.0, 0.0));
    var t_ws = fb_t;
    var b_ws = cross(n, fb_t);
    if abs(det) > 1e-10 {
        let inv_det = 1.0 / det;
        let t_raw = (dp_dx * duv_dy.y - dp_dy * duv_dx.y) * inv_det;
        let b_raw = (-dp_dx * duv_dy.x + dp_dy * duv_dx.x) * inv_det;
        t_ws = safe_norm(t_raw - n * dot(t_raw, n), fb_t);
        let b_proj = b_raw - n * dot(b_raw, n);
        let b_ortho = b_proj - t_ws * dot(b_proj, t_ws);
        b_ws = safe_norm(b_ortho, cross(n, t_ws));
    }
    let fp_uv = max(length(duv_dx), length(duv_dy));
    return SurfFrame(t_ws, b_ws, fp_uv);
}

fn perturb_normal(n: vec3f, sf: SurfFrame, grad_uv: vec2f) -> vec3f {
    let g_len = length(grad_uv);
    let soft = g_len / (1.0 + g_len * 1.65);
    let g = select(vec2f(0.0), grad_uv * (soft / max(g_len, 1e-6)), g_len > 1e-7);
    return scene::unit3(n - sf.t_ws * g.x - sf.b_ws * g.y);
}

// -----------------------------------------------------------------------------
// 5. AAA Unified Multi-Tissue Fragment Shader (3-MRT: Irradiance / Specular / Albedo)
// -----------------------------------------------------------------------------
const MUCOSA_ALBEDO: vec3f = vec3f(0.42, 0.09, 0.08);
const ORAL_FORM_FACTOR: f32 = 0.78;
const EYE_RADIUS_MM: f32 = 12.0;

// Analytical Lambert half-plane sky visibility under overhanging upper eyelid shelf
fn eyelid_cap_sky_vis(e_local: vec3f, y_lid: f32, overhang_mm: f32, lash_trans: f32) -> f32 {
    if e_local.y >= y_lid { return 0.0; }
    let sy = clamp(e_local.y, -0.95, 0.95);
    let sz = safe_sqrt(1.0 - sy * sy);
    let p_y = sy * EYE_RADIUS_MM;
    let p_z = sz * EYE_RADIUS_MM;
    let y_edge = y_lid * EYE_RADIUS_MM;
    let z_edge = safe_sqrt(max(0.0, 1.0 - y_lid * y_lid)) * EYE_RADIUS_MM + overhang_mm;
    let dy = y_edge - p_y;
    let dz = z_edge - p_z;
    let d_len = max(length(vec2f(dy, dz)), 1e-5);
    // Meridian up-tangent t_y = (0, sz, -sy)
    let comp_ty = dy * sz - dz * sy;
    let f_blocked = 0.5 * (1.0 - clamp(comp_ty / d_len, -1.0, 1.0));
    return clamp(1.0 - f_blocked * (1.0 - 0.15 * lash_trans), 0.0, 1.0);
}

// Smooth directional key-light visibility past overhanging upper eyelid lip
fn eyelid_dir_vis(e_local: vec3f, light_dir: vec3f, y_lid: f32, overhang_mm: f32) -> f32 {
    if e_local.y >= y_lid { return 0.0; }
    if light_dir.y <= 0.02 { return 1.0; }
    let sy = clamp(e_local.y, -0.95, 0.95);
    let sz = safe_sqrt(1.0 - sy * sy);
    let p_y = sy * EYE_RADIUS_MM;
    let p_z = sz * EYE_RADIUS_MM;
    let y_edge = y_lid * EYE_RADIUS_MM;
    let z_edge = safe_sqrt(max(0.0, 1.0 - y_lid * y_lid)) * EYE_RADIUS_MM + overhang_mm;
    let t_hit = (y_edge - p_y) / max(light_dir.y, 1e-4);
    let z_at = p_z + t_hit * light_dir.z;
    return smoothstep(z_edge - 1.2, z_edge + 1.0, z_at);
}

// Closed-form 2-surface cornea-aqueous-iris caustic crescent (opposite-side brightening!)
fn cornea_iris_caustic(iris_xy: vec2f, r_iris: f32, light_dir: vec3f) -> f32 {
    let u_vec = iris_xy / max(r_iris, 1e-5);
    let u_r = min(length(u_vec), 1.0);
    let l_xy = light_dir.xy;
    let sin_l = length(l_xy);
    let cos_l = max(light_dir.z, 0.0);
    let opp_dir = select(vec2f(1.0, 0.0), -l_xy / max(sin_l, 1e-5), sin_l > 1e-5);
    let s_opp = dot(u_vec, opp_dir);
    let dome_env = (0.14 + 0.96 * safe_pow(cos_l, 0.58)) * clamp(1.0 - 0.36 * u_r * u_r * u_r, 0.25, 1.0);
    let bias = exp((0.88 * safe_pow(sin_l, 2.35)) * s_opp);
    let s_cut = 1.18 - 0.42 * sin_l * sin_l;
    let far_cut = 1.0 - smoothstep(s_cut - 0.24, s_cut + 0.02, s_opp);
    let cut_blend = saturate((sin_l - 0.50) / 0.42);
    return clamp(dome_env * bias * mix(1.0, far_cut, cut_blend), 0.0, 1.5);
}

// Geometry for the iris and the exterior comes from the same posed lid margins.
// Keep rest coordinates only for features that rotate with the eye.
struct Lid { eye_c: vec3f, e: vec3f, upper: f32, lower: f32, overhang: f32 }

fn posed_lid(tile: i32, p: vec3f) -> Lid {
    let left = tile == 1002 || tile == 1003;
    let p_up = Body[select(12247u, 6119u, left)].xyz;
    let p_lo = Body[select(12233u, 6105u, left)].xyz;
    let eye_c = select(Style[5].xyz, Style[4].xyz, left);
    let e_posed = scene::unit3(p - eye_c);
    let y_lid = clamp((p_up.y - eye_c.y) / 1.20, -0.35, 0.40);
    let lower = clamp((p_lo.y - eye_c.y) / 1.20, -0.55, 0.35);
    let overhang_mm = clamp((p_up.z - (eye_c.z + safe_sqrt(max(1.0 - y_lid * y_lid, 0.0)) * 1.20)) * 10.0, 1.4, 3.8);
    return Lid(eye_c, e_posed, y_lid, lower, overhang_mm);
}

fn lid_sky(lid: Lid) -> f32 {
    let sky = eyelid_cap_sky_vis(lid.e, lid.upper, lid.overhang, 0.0);
    let lower_ao = 0.35 * (1.0 - smoothstep(lid.lower, lid.lower + 0.18, lid.e.y));
    return mix(1.0, sky * (1.0 - lower_ao), saturate(Style[7].z));
}

fn lid_light(lid: Lid, light: vec3f) -> f32 {
    let visibility = eyelid_dir_vis(lid.e, light, lid.upper, lid.overhang);
    return mix(1.0, visibility, saturate(Style[7].z));
}

fn oral_cavity_indirect(ambient: vec3f, aperture: vec3f, vis: f32) -> vec3f {
    let bounce = MUCOSA_ALBEDO / (vec3f(1.0) - MUCOSA_ALBEDO * ORAL_FORM_FACTOR);
    return mix(aperture * bounce, ambient, vis);
}

// 2-Layer Beer-Lambert enamel (0.20mm -> 1.50mm) over warm pearl-ivory dentin + opalescence
fn tooth_enamel_dentin_albedo(growth: f32, tusk_yellow: f32, tusk_w: f32) -> vec3f {
    let d_e_mm = 0.20 + 1.30 * safe_pow(saturate(growth), 1.15);
    let path_mm = 2.0 * d_e_mm / 0.92;
    let sigma_abs = mix(vec3f(0.042, 0.056, 0.080), vec3f(0.11, 0.16, 0.30), tusk_yellow);
    let sigma_ray = vec3f(0.030, 0.055, 0.105);
    let t_e = exp(-path_mm * (sigma_abs + 0.55 * sigma_ray));
    let rho_dentin = mix(vec3f(0.82, 0.77, 0.70), vec3f(0.58, 0.42, 0.16), tusk_yellow);
    let oral_bg = vec3f(0.22, 0.18, 0.19);
    let w_dentin = 1.0 - 0.28 * (1.0 - 0.75 * tusk_w) * smoothstep(0.76, 1.0, growth);
    let r_opal = (vec3f(1.0) - exp(-d_e_mm * sigma_ray)) * vec3f(0.68, 0.76, 0.90) * 0.48 * (1.0 - 0.6 * tusk_yellow);
    return clamp(t_e * mix(oral_bg, rho_dentin, w_dentin) + r_opal, vec3f(0.02), vec3f(0.95));
}

struct ShadeOut {
    @location(0) diff_irrad: vec4f,    // Subsurface IRRADIANCE (not multiplied by albedo!) + .w = sss_weight (Item #30!)
    @location(1) spec_plate: vec4f,    // Crisp unblurred specular + softbox IBL + peach fuzz + .w = sss_rad_scale
    @location(2) albedo_plate: vec4f,  // Crisp unblurred albedo (freckles/pores/scars/eyes/teeth stay razor-sharp!) (Item #30!)
}

@fragment fn fs_opaque_aaa(a: Frag) -> ShadeOut {
    let n_geom = scene::unit3(a.n);
    let sf = build_surf_frame(n_geom, dpdx(a.p), dpdy(a.p), dpdx(a.uv), dpdy(a.uv));
    let eye = a.m2.yzw;
    let v = scene::unit3(eye - a.p);
    var n = n_geom;
    let dn_fp = max(length(dpdx(n)), length(dpdy(n)));
    if dot(n, v) < 0.0 { n = -n; }

    let rig_id = u32(round(Style[2].w));
    let rig = scene::get_rig_lights(rig_id);
    let groomed = Lens[2].x > 0.5;
    let hair_pal = u32(clamp(round(Lens[2].y), 0.0, 2.0));

    let vis_face = shadow_pcf(a.p, n, rig.key_dir);
    var vis_hair = 1.0;
    if groomed {
        vis_hair = hair_shadow_pcf(a.p, n, rig.key_dir);
    }
    let vis = min(vis_face, mix(1.0, vis_hair, 0.82));
    let rim_vis = rim_shadow_pcf(a.p, n, rig.rim_dir);

    let ao_geom = clamp(a.m0.x, 0.35, 1.0);
    let strain = clamp(a.m0.y, 0.0, 1.0);
    let tile = i32(round(a.m0.z));

    // Unpack hero Style controls
    let base_brown = Style[0].x;
    let base_red = Style[0].y;
    let base_blood = Style[0].z;
    let base_oxygen = Style[0].w;
    let orc = Style[1].x;
    let sk_on = min(Lens[2].z, 1.0);
    let fold_on = saturate(Lens[2].z - 1.0);
    // Orc styles use a fractional blend (0.90). A complement alone leaks relief.
    let human_sk = select(0.0, sk_on * (1.0 - orc), orc < 0.001);
    let ash_cfg = Style[1].y;
    let freckle_cfg = Style[1].z;
    let mottle_cfg = Style[1].w;
    let iris_hue = Style[2].x;
    let sclera_blood = Style[2].y;
    let pupil_r_cfg = Style[2].z;
    let rough_cfg = Style[3].x;
    let coat_gain = Style[3].y;
    let pore_gain = Style[3].z;
    let langer_gain = Style[3].w;
    let peach_cfg = Style[6].x;
    let age_cfg = Style[6].y;
    let stubble_cfg = Style[6].z;
    let sss_gain = Style[6].w;

    // Hair palette root tint for follicle scalp/beard under-coat & under-brow shadow
    var foll_scalp_col = vec3f(0.056, 0.032, 0.020); // 0: warm dark brown
    var foll_beard_col = vec3f(0.068, 0.041, 0.026);
    if hair_pal == 1u {
        foll_scalp_col = vec3f(0.019, 0.015, 0.013); // 1: deep espresso-black
        foll_beard_col = vec3f(0.025, 0.020, 0.018);
    } else if hair_pal == 2u {
        foll_scalp_col = vec3f(0.024, 0.026, 0.022); // 2: dark charcoal orc stubble
        foll_beard_col = vec3f(0.030, 0.033, 0.026);
    }

    var albedo = vec3f(0.5);
    var n_shaded = n;
    var rough_base = 0.42;
    var f0 = vec3f(0.032);
    var coat_weight = 0.15;
    var coat_rough = 0.28;
    var coat_ior = IOR_SEBUM;
    var sss_rad_mm = vec3f(3.2, 1.4, 0.72);
    var sss_weight = 0.0;
    var sss_rad_scale = 1.0;
    var cavity_att = 1.0;
    var spec_ao = ao_geom;
    var peach_w = 0.0;
    var thin_trans_mm = 25.0;
    var ao = ao_geom;
    var measured = 0.0;
    var spec_meas = 0.0;
    var direct_vis = 1.0;
    var oral_vis = 1.0;

    if tile == 1001 {
        // =========================================================================
        // UDIM 1001: 3-Mip 4-Slice Flattened GNM Head Atlas -> Editable BioSkin
        // =========================================================================
        let anat = sample_face_atlas(0u, a.uv, sf.fp_uv);     // (thickness_mm, px_per_mm_norm, sun_exposure, cavity_ao)
        let lflow = sample_face_atlas(1u, a.uv, sf.fp_uv);    // (cos2t, sin2t, pore_scale, oil_baseline)
        let tbase = sample_face_atlas(2u, a.uv, sf.fp_uv);    // (blood_zone, melanin_zone, oxygen_zone, lip_mask)
        let meso = sample_face_atlas(3u, a.uv, sf.fp_uv);     // (scalp_foll, beard_foll, meso_crease, micro_r_var)

        let thick_mm = anat.x;
        let metric_s = clamp(anat.y, 0.45, 2.4);
        let sun_exp = anat.z;
        let atlas_cav = anat.w;
        ao = ao_geom * mix(0.70, 1.0, atlas_cav);
        thin_trans_mm = thick_mm;

        let pore_scale = lflow.z;
        let oil_zone = lflow.w;
        let blood_zone = tbase.x;
        let mel_zone = tbase.y;
        let oxy_zone = tbase.z;
        let lip_w = saturate(max(tbase.w, a.m1.x));
        let scalp_foll = saturate(meso.x);
        let beard_foll = saturate(meso.y);
        let meso_crease = saturate(meso.z);
        let micro_r_var = clamp((meso.w - 0.5) * 2.0, -1.0, 1.0);

        let mouth_sock = saturate(a.m0.w);
        let brow_mask = saturate(a.m1.y);
        let eyelid_w = saturate(a.m2.x);

        var sk_t = vec4f(0.0);
        var sk_s = SkinMoments();
        var fo = vec4f(0.0);
        var fd = vec4f(0.0);
        if human_sk > 0.0 {
            sk_t = sample_skin_t(a.uv, sf.fp_uv);
            if sk_t.w > 0.0 {
                sk_s = sample_skin_s(a.uv, sf.fp_uv);
                if fold_on > 0.0 {
                    fo = sample_skin_w(a.uv, sf.fp_uv);
                    fd = sample_skin_d(a.uv, sf.fp_uv);
                }
            }
        }
        let sk_w = saturate(sk_t.w * sk_on) * (1.0 - orc);
        let fold_mask = sk_w * (1.0 - lip_w) * (1.0 - mouth_sock) * saturate(fd.w);
        let sq_mid = 1.0 + 0.5 * (a.m3.x + a.m3.z);
        let sq_dev = 0.5 * (a.m3.x - a.m3.z);
        // Project F^T F across each authored groove. Anchored folds respond
        // to the minimum principal stretch regardless of squeeze direction.
        let sq_line = 1.0 - sqrt(max(sq_mid + sq_dev * fd.x + a.m3.y * fd.y, 0.05));
        let sq_any = 1.0 - sqrt(max(sq_mid - length(vec2f(sq_dev, a.m3.y)), 0.05));
        let fold_amp = fold_on * sqrt(FOLD_SHARE * max(mix(sq_line, sq_any, saturate(fd.z)) - 0.02, 0.0));
        let fold_raw = fo.xy * fold_amp;
        let fold_slope = fold_raw * inverseSqrt(1.0 + dot(fold_raw, fold_raw) / 0.81) * fold_mask;
        let fold_flat = clamp(1.0 - 1.6 * (sq_mid - 1.0), 0.5, 1.35);
        let relief_gain = sk_w * mix(1.0 + 0.55 * strain, fold_flat, fold_on * fold_mask);
        let rough_delta = sk_t.z * sk_w;

        // Review Item #17: Sharp per-pixel Orc battle scar instead of blurry vertex TissueZone!
        var scar_core = saturate(a.m1.z);
        var scar_rim = saturate(a.m1.w);
        if orc > 0.1 {
            let sc = scene::orc_scar_eval(a.q);
            scar_core = sc.x;
            scar_rim = sc.y;
        }

        // ---- 1. Organic Macro & Meso Biological Layer Synthesis (in Tissue Space!) ----
        let face_focus = smoothstep(3.2, 8.2, a.q.z) * (1.0 - smoothstep(34.5, 37.8, a.q.y)) * smoothstep(16.5, 20.0, a.q.y);
        let macro_n = fbm_bl(a.uv, 7.5, sf.fp_uv, 1009u);
        let meso_n = fbm_bl(a.uv, 26.0, sf.fp_uv, 2027u);
        let vasc_n = fbm_bl(a.uv * vec2f(1.3, 0.9), 18.0, sf.fp_uv, 2411u);
        let spot_cluster = smoothstep(0.28, 0.78, fbm_bl(a.uv, 6.0, sf.fp_uv, 2713u).x);

        // Sun-exposure Poisson-clustered freckles strictly on nose bridge, upper cheeks & brow
        let cheek_nose_band = smoothstep(23.5, 26.2, a.q.y) * (1.0 - smoothstep(31.2, 33.8, a.q.y)) * smoothstep(7.2, 10.6, a.q.z);
        let sun_mask = smoothstep(0.22, 0.80, sun_exp) * cheek_nose_band * (1.0 - lip_w) * (1.0 - eyelid_w * 0.85) * (1.0 - scar_core) * (1.0 - mouth_sock);
        let freck_a = freckle_layer(a.uv, 82.0, 0.36 * spot_cluster, sf.fp_uv, 3011u);
        let freck_b = freckle_layer(a.uv, 145.0, 0.44 * (0.35 + 0.65 * spot_cluster), sf.fp_uv, 3191u);
        let freck_w = saturate((freck_a * 0.62 + freck_b * 0.48) * sun_mask * freckle_cfg);

        // Jaw/chin beard stubble mask (applied as cool blue-grey blend below, Review Item #19!)
        let jaw_zone = smoothstep(26.2, 22.8, a.q.y) * smoothstep(5.5, 10.5, a.q.z) * (1.0 - lip_w) * (1.0 - mouth_sock);
        let stub_n = fbm_bl(a.uv, 140.0, sf.fp_uv, 3557u).x;
        let stubble_w = jaw_zone * stubble_cfg * (0.55 + 0.45 * stub_n) * (1.0 - 0.85 * scar_core);

        // Follicle scalp & beard under-coat weights
        let foll_stipple = 0.72 + 0.28 * fbm_bl(a.uv, 210.0 / metric_s, sf.fp_uv, 3877u).x;
        let scalp_gate = select(0.0, 1.0, groomed) * (1.0 - smoothstep(0.25, 0.68, orc)) * (1.0 - scar_core) * (1.0 - mouth_sock);
        let beard_gate = select(0.0, 1.0, groomed) * (1.0 - scar_core) * (1.0 - lip_w) * (1.0 - mouth_sock)
                       * mix(1.0, saturate(stubble_cfg * 1.45), smoothstep(0.25, 0.70, orc));
        let scalp_under = saturate(scalp_foll * scalp_gate * foll_stipple);
        let beard_under = saturate(beard_foll * beard_gate * foll_stipple);

        // Assemble editable biological tissue layers (melanin, blood, oxygen)
        let mottle_m = ((macro_n.x - 0.5) * 0.18 * mottle_cfg + (meso_n.x - 0.5) * 0.11 * mottle_cfg) * mix(1.0, 0.2, sk_w);
        let mottle_b = ((vasc_n.x - 0.5) * 0.24 * mottle_cfg + (meso_n.x - 0.5) * 0.12 * mottle_cfg) * mix(1.0, 0.4, sk_w);

        var brown_eff = clamp(
            base_brown * (0.78 + 0.42 * mel_zone) + mottle_m + 0.30 * freck_w
            + 0.22 * scalp_under + 0.14 * beard_under
            - 0.34 * scar_core + sk_t.y * sk_w,
            0.01, 0.98
        );
        var red_eff = clamp(base_red + 0.14 * freck_w - 0.06 * beard_under, 0.02, 0.98);
        var blood_eff = clamp(
            base_blood * (0.56 + 0.88 * blood_zone) + mottle_b + 0.10 * strain + 0.32 * scar_rim
            - 0.42 * scar_core - 0.18 * scalp_under + sk_t.x * sk_w,
            0.03, 1.0
        );
        var oxygen_eff = clamp(base_oxygen * (0.46 + 0.72 * oxy_zone) - 0.08 * beard_under, 0.28, 0.98);

        // BioSkin Beer-Lambert -> Crisp OpenPBR Base Color!
        albedo = bioskin_reflectance(brown_eff, red_eff, blood_eff, oxygen_eff, thick_mm, orc);

        // Review Item #19: Cool blue-grey jaw stubble (no orange chin from melanin addition!)
        albedo = mix(albedo, vec3f(0.16, 0.17, 0.18), stubble_w * 0.42);

        // Apply palette-matched follicle root darkening beneath scalp hair & beard
        albedo = mix(albedo, foll_scalp_col, scalp_under * 0.84);
        albedo = mix(albedo, foll_beard_col, beard_under * 0.62);

        // Natural soft vermilion lip color + subtle pale anatomical "white roll" border
        let lip_human = bioskin_reflectance(brown_eff * mix(0.56, mix(0.56, 0.90, smoothstep(0.18, 0.34, base_brown)), human_sk),
            red_eff * 0.52, clamp(blood_eff + 0.36, 0.36, 0.94), oxygen_eff * 0.95, 4.0, 0.0);
        let lip_orc = albedo * vec3f(0.64, 0.69, 0.56);
        albedo = mix(albedo, mix(lip_human, lip_orc, orc * 0.80), lip_w * 0.82);
        let white_roll = smoothstep(0.06, 0.28, lip_w) * (1.0 - smoothstep(0.28, 0.62, lip_w));
        albedo *= 1.0 + 0.06 * white_roll * (1.0 - 0.6 * orc);

        // Natural soft orbital crease shadow
        albedo *= 1.0 - 0.18 * eyelid_w;

        // Soft feathered anatomical eyebrows: full when bald, softened to 0.32 under-brow shadow when groomed
        let ax = abs(a.q.x);
        let arch_y = 31.55 + 0.55 * sin(clamp((ax - 1.1) / 3.4, 0.0, 1.0) * 2.3) - 0.38 * orc;
        let dy_brow = (a.q.y - arch_y) / mix(0.44, 0.56, orc);
        let dx_brow = smoothstep(1.05, 1.75, ax) * (1.0 - smoothstep(4.5, 5.6, ax));
        let brow_noise = 0.45 + 0.55 * noise3(a.q * vec3f(16.0, 30.0, 16.0));
        let brow_arch = exp(-dy_brow * dy_brow) * dx_brow * smoothstep(9.2, 11.4, a.q.z) * brow_noise * brow_mask * (1.0 - 0.92 * scar_core);
        let brow_base_col = mix(vec3f(0.095, 0.058, 0.038), vec3f(0.042, 0.048, 0.026), orc);
        let brow_col = select(brow_base_col, mix(brow_base_col, foll_scalp_col, 0.68), groomed);
        let brow_strength = select(0.76, 0.32, groomed);
        albedo = mix(albedo, brow_col, clamp(brow_arch * brow_strength, 0.0, brow_strength));

        // ---- 2. Directional Langer-Line Rhomboid Micro-Facets + Meso-Anatomy Creases + Pores ----
        let pore_active = (1.0 - sk_w) * pore_gain * (1.0 - 0.90 * scar_core) * (1.0 - 0.80 * lip_w) * (1.0 - mouth_sock);

        let f_fine = 390.0 / metric_s;
        let f_coarse = 195.0 / metric_s;
        let p_fine = cell_relief(a.uv, f_fine, 0.26, -1.0, sf.fp_uv, 3109u);
        let p_coarse = cell_relief(a.uv, f_coarse, 0.24, -1.0, sf.fp_uv, 4217u);
        let micro_grain = fbm_bl(a.uv * vec2f(1.0, 1.3), 185.0 / metric_s, sf.fp_uv, 5501u);

        let fine_w = (0.22 + 0.78 * pore_scale) * pore_active * (0.35 + 0.65 * face_focus);
        let coarse_w = safe_pow(pore_scale, 1.42) * (0.52 + 0.68 * orc) * pore_active * face_focus;

        let ang_l = 0.5 * atan2(lflow.y, lflow.x);
        let t_uv_raw = vec2f(cos(ang_l), sin(ang_l));
        let t_mix = mix(t_uv_raw, vec2f(0.0, 1.0), lip_w * 0.85);
        let t_uv = t_mix * inverseSqrt(max(dot(t_mix, t_mix), 1e-8));
        let b_uv = vec2f(-t_uv.y, t_uv.x);

        let g_freq = mix(118.0, 165.0, lip_w) / metric_s;
        let g_primary = langer_gabor(a.uv, g_freq, t_uv, b_uv, sf.fp_uv, 6113u);
        let cs = 0.47; let sn = 0.883;
        let t_uv2 = vec2f(t_uv.x * cs - t_uv.y * sn, t_uv.x * sn + t_uv.y * cs);
        let b_uv2 = vec2f(-t_uv2.y, t_uv2.x);
        let g_cross = langer_gabor(a.uv, 175.0 / metric_s, t_uv2, b_uv2, sf.fp_uv, 6841u);

        let strain_boost = 1.0 + 1.45 * strain;
        let langer_w = (1.0 - sk_w) * langer_gain * ((0.44 + 0.58 * age_cfg + 0.55 * orc) * strain_boost * face_focus + 0.90 * lip_w * (1.0 - 0.35 * orc))
                     * (1.0 - 0.85 * scar_core) * (1.0 - mouth_sock);
        let cross_w = (1.0 - sk_w) * 0.42 * (0.35 + 0.65 * pore_scale) * face_focus * (1.0 - lip_w) * (1.0 - 0.85 * scar_core) * (1.0 - mouth_sock);

        // Slice 3 meso-anatomy creases (lower-lid pretarsal, crow's feet, nasolabial, philtrum)
        let crease_dyn = (1.0 - sk_w) * clamp(meso_crease * (0.55 + 1.15 * strain), 0.0, 1.35) * (1.0 - 0.85 * scar_core) * (1.0 - mouth_sock);
        let c_eps = 1.5 / f32(ATLAS_RES);
        let mc_du = sample_face_atlas(3u, a.uv + vec2f(c_eps, 0.0), sf.fp_uv).z - meso_crease;
        let mc_dv = sample_face_atlas(3u, a.uv + vec2f(0.0, c_eps), sf.fp_uv).z - meso_crease;
        let crease_raw = (-vec2f(mc_du, mc_dv) / c_eps)
                       * (0.00052 * crease_dyn * (0.72 + 0.45 * age_cfg + 0.35 * orc) * band_gain(sf.fp_uv, 240.0));
        let cg_len = length(crease_raw);
        let crease_grad = select(vec2f(0.0), crease_raw * (min(cg_len, 0.38) / max(cg_len, 1e-6)), cg_len > 1e-6);

        let skin_relief_s = mix(1.05, 1.55, orc);
        var grad_uv = (p_fine.grad_uv * fine_w * 0.00024 + p_coarse.grad_uv * coarse_w * 0.00034) * skin_relief_s
                    + (1.0 - sk_w) * micro_grain.yz * (0.00022 * (1.0 + 0.85 * orc) * (1.0 - 0.75 * scar_core))
                    + g_primary.grad_uv * (0.00026 * langer_w * skin_relief_s)
                    + g_cross.grad_uv * (0.00018 * cross_w * skin_relief_s)
                    + crease_grad + sk_s.mu * relief_gain + fold_slope;

        let furrow_cav = saturate(-g_primary.height) * langer_w * 0.22;
        let pore_cav = clamp((p_fine.cavity * fine_w * 0.42 + p_coarse.cavity * coarse_w * 0.58) + furrow_cav, 0.0, 1.0);
        let crease_ao = clamp(1.0 - 0.19 * crease_dyn, 0.68, 1.0);
        let micro_ao = clamp(1.0 - 0.30 * sk_s.cav * sk_w - 0.55 * saturate(fo.z * fold_amp * 2.5) * fold_mask
                             - 0.14 * pore_cav - 0.18 * strain * furrow_cav - 0.22 * scar_core, 0.52, 1.0) * crease_ao;
        albedo *= mix(1.0, micro_ao, 0.70);
        spec_ao *= micro_ao * (1.0 - 0.35 * scalp_under);

        // ---- 3. Orc Hide Mottle + Crisp Analytical Battle Scar + Ash ----
        let scar_n = fbm_bl(a.uv, 48.0, sf.fp_uv, 7001u);
        grad_uv += (scar_n.yz * (1.0 + 0.85 * orc) + macro_n.yz * 0.38) * (0.0014 * scar_core + 0.0009 * scar_rim);
        if orc > 0.1 && (scar_core > 0.005 || scar_rim > 0.005) {
            let sc_t = scene::orc_scar_eval(a.q + sf.t_ws * 0.03);
            let sc_b = scene::orc_scar_eval(a.q + sf.b_ws * 0.03);
            let dh_t = -(sc_t.x - scar_core) * 1.8 + (sc_t.y - scar_rim) * 1.1;
            let dh_b = -(sc_b.x - scar_core) * 1.8 + (sc_b.y - scar_rim) * 1.1;
            grad_uv += vec2f(dh_t, dh_b) * band_gain(sf.fp_uv, 64.0);
        }

        if orc > 0.1 {
            let hide_patch = fbm_bl(a.uv, 8.5, sf.fp_uv, 7331u).x;
            let hide_fine = fbm_bl(a.uv, 32.0, sf.fp_uv, 7541u).x;
            let hide_dark = vec3f(0.064, 0.084, 0.042);
            let hide_pale = vec3f(0.220, 0.250, 0.144);
            let hide_tint = mix(hide_dark, hide_pale, smoothstep(0.24, 0.78, hide_patch * 0.72 + hide_fine * 0.28));
            albedo = mix(albedo, albedo * 0.50 + hide_tint * 0.50, orc * 0.52 * (1.0 - 0.7 * scar_core));
        }

        let scar_col = mix(vec3f(0.46, 0.34, 0.30), vec3f(0.36, 0.31, 0.24), orc);
        let rim_tint = mix(vec3f(0.60, 0.20, 0.17), vec3f(0.36, 0.135, 0.088), orc);
        albedo = mix(albedo, rim_tint, scar_rim * 0.54);
        albedo = mix(albedo, scar_col, scar_core * 0.66);
        albedo *= 1.0 - 0.24 * scar_core * scar_core;

        let crev = clamp((1.0 - ao) * 1.55 + 0.45 * pore_cav + 0.35 * scar_core, 0.0, 1.0);
        let ash_mask = clamp(ash_cfg * (0.22 + 0.50 * meso_n.x + 0.55 * crev), 0.0, 1.0) * (1.0 - mouth_sock);
        albedo = mix(albedo, vec3f(0.22, 0.21, 0.185), ash_mask * 0.50);

        // ---- 4. OpenPBR Roughness + Micro-Facet Breakup (±0.065), Sebum Coat, Peach Fuzz & SSS ----
        let oil_eff = saturate(oil_zone * Style[7].x * (1.0 - 0.45 * eyelid_w) + 0.28 * lip_w);
        let dark_satin = smoothstep(0.42, 0.86, base_brown) * (1.0 - orc);
        let pore_r_break = clamp(micro_r_var * 0.72 + (micro_grain.x - 0.5) * 0.56, -1.0, 1.0);
        let r_mod = 0.065 * pore_r_break * (1.0 - 0.65 * lip_w) * (1.0 - 0.75 * scar_core);

        rough_base = clamp(rough_cfg + 0.09 + 0.05 * dark_satin + 0.06 * orc - 0.09 * oil_eff - 0.16 * lip_w - 0.18 * scar_core + 0.05 * pore_cav + r_mod, 0.28, 0.92);
        rough_base = clamp(rough_base + rough_delta - 0.045 * sk_w, 0.26, 0.92);
        rough_base = mix(rough_base, 0.86, ash_mask * 0.62);
        let lost_var = p_fine.lost_var * fine_w * fine_w + p_coarse.lost_var * coarse_w * coarse_w
                     + g_primary.lost_var * langer_w * langer_w * 0.55 + micro_grain.w * 0.25 * (1.0 - sk_w) * (1.0 - sk_w);
        rough_base = clamp(fold_slope_variance(rough_base, lost_var * 0.14), 0.30, 0.92);

        // Velvety real-skin sebum sheen (matte cheeks -> subtle T-zone -> wet lips)
        let coat_dark_scale = mix(1.0, 0.68, dark_satin);
        coat_weight = clamp((0.018 + 0.115 * oil_eff + 0.30 * lip_w + 0.16 * scar_core) * coat_gain * coat_dark_scale
                          * (1.0 - 0.72 * ash_mask) * (1.0 - 0.45 * scalp_under), 0.0, 0.62);
        coat_rough = clamp(mix(0.54, 0.34, oil_eff) + 0.05 * dark_satin - 0.16 * lip_w - 0.08 * scar_core + 0.04 * pore_cav + r_mod * 0.92 + rough_delta, 0.10, 0.62);

        // Weyrich 2006, Fig. 15. The trace already includes between-tap variance.
        // Scale it by squared slope gain once, only in the measured lobe.
        measured = human_sk * (1.0 - scar_core) * (1.0 - ash_mask) * (1.0 - mouth_sock);
        let meas_r = sqrt(sqrt(pow(0.5215 + rough_delta, 4.0) + 0.10 * sk_s.tr_c * relief_gain * relief_gain));
        rough_base = mix(rough_base, clamp(meas_r, 0.42, 0.75), measured);
        coat_weight *= 1.0 - measured;
        spec_meas = 4.0 * mix(mix(0.235, 0.305, saturate(oil_zone)), 0.288, lip_w);

        // Wet lower-eyelid rim sheen
        let lid_tear = saturate(a.m1.w * Style[7].w * eyelid_w);
        coat_weight = clamp(coat_weight + 0.58 * lid_tear, 0.0, 0.92);
        coat_rough = mix(coat_rough, 0.042, lid_tear);

        // Grazing vellus peach-fuzz mask (suppressed on oily nose/lips/scars/scalp root)
        peach_w = peach_cfg * 0.55 * (1.0 - oil_zone * 0.55) * (1.0 - lip_w) * (1.0 - scar_core) * (1.0 - mouth_sock) * (1.0 - 0.75 * scalp_under);

        n_shaded = perturb_normal(n, sf, grad_uv);
        albedo *= mix(1.0, 0.88, oil_eff * 0.72);

        if mouth_sock > 0.05 {
            let deep = smoothstep(12.2, 8.5, a.q.z);
            albedo = mix(albedo, vec3f(0.042, 0.010, 0.012) * (1.0 - 0.62 * deep), mouth_sock);
            rough_base = mix(rough_base, 0.22, mouth_sock);
            coat_weight = mix(coat_weight, 0.35, mouth_sock);
            cavity_att = mix(1.0, 0.16, mouth_sock);
        }

        sss_rad_mm = skin_sss_radius_mm(brown_eff, blood_eff, orc, scar_core, thick_mm);
        sss_rad_scale = clamp(sss_rad_mm.x / max(Style[9].x, 0.5), 0.42, 1.34);
        sss_weight = sss_gain * (1.0 - mouth_sock) * (1.0 - 0.68 * brow_arch * select(1.0, 0.45, groomed))
                   * (1.0 - 0.28 * scar_core) * (1.0 - 0.58 * scalp_under - 0.30 * beard_under);
        f0 = vec3f(f0_from_ior(mix(IOR_SEBUM, IOR_MUCOSA, lip_w)));
        f0 = mix(f0, vec3f(0.0255), measured);
        coat_ior = IOR_SEBUM;
    } else if tile == 1002 || tile == 1004 {
        // =========================================================================
        // UDIM 1002/1004: Eye Interior (Review Item #8: Sphere-Fit Centers + r_iris=0.356!)
        // =========================================================================
        let lid = posed_lid(tile, a.p);
        let e_local = scene::unit3(a.q - lid.eye_c);
        let iris_xy = optics::iris_point(e_local, v, vec2f(0.0, 0.0));
        let r = length(iris_xy);
        let ang = select(0.0, atan2(iris_xy.y, iris_xy.x), r > 1e-6);
        let r_iris = 0.356;
        let u_iris = clamp(r / r_iris, 0.0, 1.5);
        let r_pupil = clamp(pupil_r_cfg, 0.16, 0.48) * r_iris;

        let c_blue = vec3f(0.06, 0.18, 0.32);
        let c_green = vec3f(0.085, 0.195, 0.115);
        let c_amber = vec3f(0.42, 0.21, 0.032);
        let c_brown = vec3f(0.075, 0.034, 0.014);
        var iris_pig = mix(c_blue, c_green, smoothstep(0.0, 0.36, iris_hue));
        iris_pig = mix(iris_pig, c_amber, smoothstep(0.32, 0.68, iris_hue));
        iris_pig = mix(iris_pig, c_brown, smoothstep(0.66, 1.0, iris_hue));
        iris_pig = mix(iris_pig, vec3f(0.56, 0.22, 0.025), orc * 0.58);

        let a_norm = ang / scene::TAU + 0.5;
        let ridge = 0.50 + 0.038 * sin(scene::TAU * a_norm * 19.0) + 0.026 * sin(scene::TAU * a_norm * 31.0);
        let swirl = ang + 0.08 * sin(r * 22.0 + ang * 5.0) + 0.04 * cos(ang * 13.0 - r * 14.0);
        let f_band = band_gain(sf.fp_uv, 95.0);
        let strand = 0.5 + 0.28 * sin(64.0 * swirl + 5.5 * sin(22.0 * swirl) + 9.0 * u_iris)
                         + 0.22 * sin(112.0 * swirl - 16.0 * u_iris);
        let bundle = vnoise_d(vec2f(cos(swirl) * 11.0 + sin(swirl) * 4.0, u_iris * 14.0), 8317u + u32(tile));
        let fibers = clamp(mix(0.55, 0.58 * strand + 0.42 * bundle.x, f_band), 0.0, 1.0);
        let crypt = smoothstep(0.56, 0.86, vnoise_d(vec2f(a_norm * 42.0, u_iris * 6.5), 8539u + u32(tile)).x)
                  * exp(-28.0 * (u_iris - ridge) * (u_iris - ridge));
        let collarette = exp(-58.0 * (u_iris - ridge) * (u_iris - ridge));

        let inner_warm = mix(iris_pig * 0.62, vec3f(0.32, 0.14, 0.032), 0.56);
        var iris_col = mix(inner_warm, iris_pig, smoothstep(0.38, 0.68, u_iris));
        iris_col *= clamp(0.46 + 1.02 * fibers + 0.42 * collarette - 0.58 * crypt, 0.08, 1.95);
        iris_col = mix(iris_col, vec3f(0.012, 0.010, 0.012), smoothstep(0.80, 0.99, u_iris) * 0.88);
        iris_col = mix(iris_col, vec3f(0.002, 0.002, 0.003), 1.0 - smoothstep(r_pupil - 0.010, r_pupil + 0.010, r));

        // Oxygenated episcleral blood absorbs over both passes through collagen.
        let scl_n = fbm_bl(a.uv, 18.0, sf.fp_uv, 8111u + u32(tile));
        let sigma_hb_scl = vec3f(4.1497, 16.9189, 11.1706);
        let rho_collagen = mix(vec3f(0.72, 0.685, 0.635), vec3f(0.64, 0.55, 0.37), orc * 0.60 + age_cfg * 0.20);
        let edge_band = smoothstep(r_iris * 1.10, r_iris * 2.15, r);
        let inner_sign = select(1.0, -1.0, tile == 1002);
        let medial_w = smoothstep(0.28, 0.52, e_local.x * inner_sign) * smoothstep(-0.22, 0.16, -abs(e_local.y));
        let c_blood = 0.0018 + (0.0115 * (0.35 + 1.25 * sclera_blood)) * (safe_pow(edge_band, 1.6) + 0.75 * medial_w);
        var sclera_col = rho_collagen * exp(-2.0 * c_blood * sigma_hb_scl);
        sclera_col *= 0.94 + 0.10 * scl_n.x;

        let v_coord = vec2f(ang * 2.6 + 1.5 * scl_n.x, r * 14.5);
        let v1 = vnoise_d(v_coord * vec2f(3.2, 1.5), 8209u + u32(tile));
        let cap = exp(-76.0 * (v1.x - 0.5) * (v1.x - 0.5)) * smoothstep(r_iris * 1.10, r_iris * 2.15, r) * band_gain(sf.fp_uv, 36.0) * (0.35 + 1.25 * sclera_blood);
        sclera_col = mix(sclera_col, vec3f(0.48, 0.055, 0.048), saturate(cap) * 0.75);

        let tau_uvea = 2.4 * exp(-max(0.0, u_iris - 0.92) / 0.085);
        let t_limb = exp(-tau_uvea);
        let limb_sc = vec3f(0.045, 0.058, 0.085) * exp(-((u_iris - 1.01) / 0.075) * ((u_iris - 1.01) / 0.075));
        sclera_col = sclera_col * t_limb + limb_sc * (1.0 - t_limb);
        let is_iris = 1.0 - smoothstep(r_iris - 0.012, r_iris + 0.012, r);
        albedo = mix(sclera_col, iris_col, is_iris);

        let dir2 = select(vec2f(1.0, 0.0), iris_xy / max(r, 1e-5), r > 1e-5);
        let tang2 = vec2f(-dir2.y, dir2.x);
        n_shaded = perturb_normal(n, sf, (-dir2 * 0.36 * u_iris + tang2 * (bundle.y - 0.5) * 0.26) * is_iris * f_band);

        // A zero F0 still has a grazing Schlick term. Bypass the shared
        // specular and rim completely, including over submerged sclera.
        coat_weight = 0.0;
        f0 = vec3f(0.0);
        let sky = lid_sky(lid);
        let rho_lid = bioskin_reflectance(base_brown, base_red, clamp(base_blood + 0.10, 0.05, 1.0), base_oxygen, 3.0, orc);
        let ambient = mix(rig.dome_bot, rig.dome_top, 0.5 + 0.5 * n_shaded.y) * 0.95;
        let key = rig.key_col * saturate(dot(n_shaded, rig.key_dir)) * 0.58;
        let fill = rig.fill_col * saturate((dot(n_shaded, rig.fill_dir) + 0.14) / 1.14) * 0.30;
        let bounce = 0.48 * rho_lid * (key + fill + ambient) * (1.0 - sky);
        let caustic = mix(1.0, cornea_iris_caustic(iris_xy, r_iris, rig.key_dir), is_iris);
        let T_in = 1.0 - schlick3(vec3f(f0_from_ior(IOR_AQUEOUS)), max(dot(n, rig.key_dir), 0.0)).x;
        let direct = key * vis * lid_light(lid, rig.key_dir) * caustic + fill * lid_light(lid, rig.fill_dir);
        let irrad_eye = (direct * T_in + ambient * sky + bounce) * ao;
        return ShadeOut(vec4f(irrad_eye, 0.0), vec4f(0.0, 0.0, 0.0, 1.0), vec4f(albedo, 1.0));
    } else if tile == 1006 {
        // =========================================================================
        // UDIM 1006: Warm-Ivory Teeth (Review Item #10: Single Corner Attenuation!)
        // =========================================================================
        let teeth_w = saturate(a.m1.x);
        let tusk_w = saturate(a.m0.w);
        let growth = saturate(a.m1.z);
        let tusk_yellow = Style[5].w;

        var enamel_col = tooth_enamel_dentin_albedo(growth, tusk_yellow, tusk_w);
        let stria_n = fbm_bl(vec2f(a.uv.x * 2.2, a.uv.y * 0.6), 30.0, sf.fp_uv, 9103u);
        let r_band = band_gain(sf.fp_uv, 46.0);
        let perikymata = sin(growth * 46.0 * scene::PI + 2.4 * stria_n.x) * r_band;
        enamel_col *= 0.965 + 0.035 * perikymata;

        let stain_n = fbm_bl(a.uv, 14.0, sf.fp_uv, 9137u).x;
        let stain = (1.0 - smoothstep(0.0, 0.38, growth)) * (0.16 + 0.42 * tusk_yellow) * stain_n;
        enamel_col *= 1.0 - 0.24 * saturate(stain);

        var enamel_grad = vec2f(stria_n.y * 0.025, perikymata * 0.018) * (0.4 + 0.6 * tusk_yellow);
        var enamel_r = clamp(0.14 + 0.10 * tusk_yellow + 0.12 * (1.0 - growth) - 0.04 * smoothstep(0.7, 1.0, growth), 0.09, 0.42);

        if tusk_yellow > 0.1 {
            let chip_n = vnoise_d(vec2f(a.uv.x * 24.0, a.uv.y * 4.5), 9181u);
            let craze = exp(-140.0 * (chip_n.x - 0.5) * (chip_n.x - 0.5)) * (0.3 + 0.7 * tusk_w) * band_gain(sf.fp_uv, 28.0);
            enamel_col *= 1.0 - 0.14 * craze;
            enamel_grad += vec2f(chip_n.y * craze * 0.14, 0.0);
            enamel_r = clamp(enamel_r + 0.05 * craze, 0.10, 0.46);
        }

        // Translucent wet subsurface gums
        let gum_bio = bioskin_reflectance(base_brown * 0.35, base_red * 0.25, clamp(base_blood + 0.45, 0.30, 1.0), base_oxygen * 0.92, 4.5, orc * 0.65);
        var gum_col = mix(vec3f(0.48, 0.14, 0.135), gum_bio, 0.55);
        let stipple = cell_relief(a.uv, 190.0, 0.36, -1.0, sf.fp_uv, 9311u);
        let gum_mac = fbm_bl(a.uv, 14.0, sf.fp_uv, 9341u);
        gum_col *= (0.90 + 0.18 * gum_mac.x) * (1.0 - 0.12 * stipple.cavity);
        let collar = smoothstep(0.15, 0.55, teeth_w) * (1.0 - smoothstep(0.55, 0.95, teeth_w));
        gum_col *= 1.0 - 0.24 * collar;
        let gum_grad = stipple.grad_uv * 0.0018 + gum_mac.yz * 0.024;
        let gum_r = clamp(fold_slope_variance(0.32 + 0.05 * orc, stipple.lost_var * 0.12), 0.18, 0.58);

        // Apply upper lip and corner visibility once to each direct path.
        let is_upper = smoothstep(23.10, 23.30, a.q.y) * (1.0 - 0.85 * tusk_w);
        let upper_top40 = 1.0 - smoothstep(0.16, 0.68, growth);
        let upper_y_ramp = smoothstep(23.26, 23.84, a.q.y);
        let upper_z_lip = smoothstep(8.8, 12.0, a.q.z);
        let upper_lip_sh = is_upper * clamp(upper_top40 * 0.78 + upper_y_ramp * 0.34, 0.0, 1.0) * upper_z_lip;
        let upper_sh_att = mix(1.0, 0.42, upper_lip_sh);

        // Exact Review Item #10 corner falloff (no albedo multiplier!)
        let corner = exp(-0.11 * a.q.x * a.q.x) * smoothstep(7.0, 11.4, a.q.z);
        let corner_eff = mix(corner, 1.0, tusk_w * 0.72);

        albedo = mix(gum_col, enamel_col, teeth_w);
        n_shaded = perturb_normal(n, sf, mix(gum_grad, enamel_grad, teeth_w));
        rough_base = mix(gum_r, enamel_r, teeth_w);
        f0 = vec3f(mix(f0_from_ior(IOR_MUCOSA), 0.0301, teeth_w));
        coat_weight = mix(0.88, 0.95, teeth_w);
        coat_rough = mix(0.055, 0.036, teeth_w);
        coat_ior = mix(IOR_MUCOSA, IOR_AQUEOUS, teeth_w);
        direct_vis = corner_eff * upper_sh_att;
        oral_vis = corner_eff;
        sss_rad_mm = mix(vec3f(4.0, 1.45, 1.05), vec3f(1.8, 1.4, 0.90), teeth_w);
        sss_weight = mix(0.62, 0.12, teeth_w);
        sss_rad_scale = 0.78;
    } else if tile == 1007 {
        // =========================================================================
        // UDIM 1007: Wet Tongue (Papillae + Saliva Coat + Crimson SSS + Corner Falloff)
        // =========================================================================
        let v_t = clamp((a.uv.y - 0.0108) / 0.5958, 0.0, 1.0);
        let dx = a.uv.x - 0.5;
        let sulcus = exp(-125.0 * dx * dx) * smoothstep(0.12, 0.85, v_t);
        let t_mac = fbm_bl(a.uv, 12.0, sf.fp_uv, 9749u);
        albedo = mix(vec3f(0.42, 0.082, 0.090), vec3f(0.56, 0.150, 0.145), clamp(0.45 * t_mac.x + 0.35 * base_blood, 0.0, 1.0));
        albedo = mix(albedo, vec3f(0.25, 0.080, 0.095), orc * 0.60);
        albedo *= 1.0 - 0.28 * sulcus;
        let pap_f = cell_relief(a.uv, 240.0, 0.42, 1.0, sf.fp_uv, 9601u);
        let pap_g = cell_relief(a.uv, 72.0, 0.34, 1.0, sf.fp_uv, 9719u);
        let bump_m = clamp(pap_f.cavity * 0.65 + pap_g.cavity * 0.55, 0.0, 1.0);
        albedo = mix(albedo * 0.84, albedo * 1.10, bump_m);
        n_shaded = perturb_normal(n, sf, pap_f.grad_uv * 0.0034 + pap_g.grad_uv * 0.0028 + vec2f(-240.0 * dx * sulcus * 0.0035, 0.0));
        rough_base = clamp(fold_slope_variance(0.30 + 0.12 * bump_m - 0.08 * sulcus, pap_f.lost_var * 0.25), 0.16, 0.65);
        f0 = vec3f(f0_from_ior(IOR_MUCOSA));
        coat_weight = 0.92;
        coat_rough = 0.045;
        coat_ior = IOR_MUCOSA;
        let corner_t = exp(-0.11 * a.q.x * a.q.x) * smoothstep(7.0, 11.4, a.q.z);
        direct_vis = corner_t;
        oral_vis = corner_t;
        sss_rad_mm = vec3f(5.2, 1.5, 1.0);
        sss_weight = 0.72;
        sss_rad_scale = 1.05;
    }

    // ---- 6. Subsurface Irradiance + Natural Backlit Ears + Single-Counted Softbox Specular ----
    let ndv = saturate(dot(n_shaded, v));
    let nl_k = dot(n_shaded, rig.key_dir);
    let nl_f = dot(n_shaded, rig.fill_dir);
    let nl_r = max(0.0, dot(n_shaded, rig.rim_dir));

    let rad_max = max(max(sss_rad_mm.r, sss_rad_mm.g), max(sss_rad_mm.b, 0.01));
    let wrap_rgb = clamp(vec3f(0.075 * max(sss_weight, 0.15)) * (sss_rad_mm / rad_max), vec3f(0.015), vec3f(0.11));
    let diff_k = saturate((vec3f(nl_k) + wrap_rgb) / (vec3f(1.0) + wrap_rgb));
    let diff_f = saturate((vec3f(nl_f) + wrap_rgb * 0.80 + vec3f(0.14)) / (vec3f(1.14) + wrap_rgb * 0.80));

    let f0_c = vec3f(f0_from_ior(coat_ior));
    let f_coat_v = schlick3(f0_c, ndv).x * coat_weight;
    let base_trans = max(0.0, 1.0 - f_coat_v);
    let dome = mix(rig.dome_bot, rig.dome_top, 0.5 + 0.5 * n_shaded.y);

    // Review Items #6 & #20: Ears ONLY for thin-slab transmission (is_ala deleted!),
    // organic cartilage/vein thickness variation, with independent entry-side shadow tests.
    // Evaluate entry-side PCF unconditionally (branchless select) to prevent Apple Metal
    // divergent-control-flow corruption across SIMD lanes straddling is_ear.
    let is_ear = smoothstep(5.4, 6.8, abs(a.q.x));
    let ear_enabled = is_ear > 0.001 && sss_weight > 0.001;
    let vein_n = fbm_bl(a.uv, 24.0, sf.fp_uv, 4919u).x;
    let ear_thick_mm = max(thin_trans_mm * (0.78 + 0.48 * vein_n), 2.2);
    let d_trans = max(sss_rad_mm * 1.35, vec3f(0.55));
    let slab_att = exp(-ear_thick_mm / d_trans) * (1.0 - smoothstep(4.5, 13.5, ear_thick_mm)) * is_ear;
    let p_entry = a.p - n * min(ear_thick_mm * 0.1, 0.7);
    let rim_vis_entry = rim_shadow_pcf(p_entry, -n, rig.rim_dir);
    let key_vis_entry = shadow_pcf(p_entry, -n, rig.key_dir) * mix(1.0, vis_hair, 0.55);
    let entry_rim = saturate(dot(-n_shaded, rig.rim_dir) * 0.65 + 0.35);
    let entry_key = saturate(-nl_k * 0.65 + 0.35);
    let fwd_rim = safe_pow(saturate(dot(v, -rig.rim_dir + n_shaded * 0.30)), 2.0);
    let fwd_key = safe_pow(saturate(dot(v, -rig.key_dir + n_shaded * 0.30)), 2.4);
    let back_rim = (0.42 + 0.58 * fwd_rim) * entry_rim * rim_vis_entry;
    let back_key = (0.35 + 0.65 * fwd_key) * entry_key * key_vis_entry;
    let thin_tint = mix(vec3f(1.42, 0.32, 0.12), vec3f(0.92, 1.12, 0.24), orc);
    let ear_cand = albedo * thin_tint * slab_att * (rig.rim_col * back_rim * 0.72 + rig.key_col * back_key * 0.30) * sss_weight * Style[7].y;
    let thin_glow = select(vec3f(0.0), ear_cand, ear_enabled);

    // Review Item #30: Output subsurface IRRADIANCE separately from crisp unblurred albedo!
    var indirect = dome * 0.95;
    if tile == 1006 || tile == 1007 {
        let oral_aperture = dome * 0.90 + rig.key_col * 0.032 + rig.fill_col * 0.020;
        indirect = oral_cavity_indirect(dome * 0.95, oral_aperture, oral_vis);
    }
    let direct = (rig.key_col * diff_k * vis * 0.58 + rig.fill_col * diff_f * 0.30) * direct_vis;
    let irrad_diff = (indirect + direct) * ao * base_trans * cavity_att
                   + (thin_glow * cavity_att) / max(albedo, vec3f(0.03));

    // Review Item #18: Key & fill come EXCLUSIVELY from physical studio softboxes (zero double-counting!).
    // Analytic GGX is kept ONLY for the shadowed rim light (`rim_vis`).
    let spec_r = ggx_brdf_reg(n_shaded, v, rig.rim_dir, max(rough_base, 0.22), f0, dn_fp) * mix(1.0, spec_meas, measured) * rig.rim_col * rim_vis * 0.85;
    let coat_r = ggx_brdf_reg(n_shaded, v, rig.rim_dir, coat_rough, f0_c, dn_fp) * rig.rim_col * rim_vis * 0.72 * coat_weight;

    let refl = reflect(-v, n_shaded);
    let ibl_base_r = clamp(rough_base, 0.06, 0.92);
    let ibl_coat_r = clamp(coat_rough, 0.036, 0.85);
    let f_original = schlick3(f0, ndv) / (1.0 + ibl_base_r * ibl_base_r * 2.5);
    let f_meas = vec3f(0.0255 + (max(1.0 - ibl_base_r, 0.0255) - 0.0255) * pow5(1.0 - ndv)) * spec_meas;
    let f_base_v = mix(f_original, f_meas, measured);
    let f_coat_ibl = schlick3(f0_c, ndv) * coat_weight / (1.0 + ibl_coat_r * ibl_coat_r * 2.5);
    let panel_vis = vec3f(vis, 1.0, 1.0);
    let env_base = studio_softbox_env(refl, ibl_base_r, rig_id, panel_vis) * f_base_v * base_trans;
    let env_coat = studio_softbox_env(refl, ibl_coat_r, rig_id, panel_vis) * f_coat_ibl;
    let env_spec = env_base + env_coat;

    // Grazing Fresnel rim + vellus peach-fuzz halo (rim components gated by rim_vis!)
    let fres = safe_pow(1.0 - ndv, 3.2) * mix(1.0, 0.45, human_sk);
    let rim_glow = rig.rim_col * rim_vis * nl_r * fres * mix(0.20, 0.38, saturate(1.0 - rough_base));
    let fuzz_lobe = peach_w * safe_pow(1.0 - ndv, 3.4)
                  * (rig.key_col * vis * 0.26 + rig.rim_col * rim_vis * (0.32 + 0.68 * nl_r) * 0.52 + rig.fill_col * 0.18);

    let spec_total = (spec_r * base_trans + coat_r + env_spec) * spec_ao * cavity_att
                   + (rim_glow + fuzz_lobe) * ao * cavity_att;

    return ShadeOut(vec4f(irrad_diff, sss_weight), vec4f(spec_total * direct_vis, sss_rad_scale), vec4f(albedo, 1.0));
}

// -----------------------------------------------------------------------------
// 6. Wet Cornea Clearcoat (Review Items #6, #7, #8) + Tear Meniscus
// -----------------------------------------------------------------------------
@fragment fn fs_cornea_aaa(a: Frag) -> @location(0) vec4f {
    let n = scene::unit3(a.n);
    let dn_fp = max(length(dpdx(n)), length(dpdy(n)));
    let v = scene::unit3(a.m2.yzw - a.p);
    // Differentiate the curved cap before discards too. The strip changes
    // normal much more rapidly across a pixel than the underlying globe.
    let tear_w = saturate(a.m1.w * Style[7].w);
    let phi_elev = radians(mix(48.0, 5.0, saturate(tear_w)));
    let t_up = scene::unit3(scene::UP - n * dot(scene::UP, n));
    let n_men = scene::unit3(n * cos(phi_elev) + t_up * sin(phi_elev));
    let dn_men = max(length(dpdx(n_men)), length(dpdy(n_men)));
    if Lens[0].w > 0.5 || dot(n, v) <= 0.04 { discard; }
    if a.clip.z > textureLoad(Z, vec2i(a.clip.xy), 0) + 0.00025 { discard; }

    let rig_id = u32(round(Style[2].w));
    let rig = scene::get_rig_lights(rig_id);
    let lid = posed_lid(i32(round(a.m0.z)), a.p);
    let panel_vis = vec3f(lid_light(lid, rig.key_dir), lid_light(lid, rig.fill_dir), lid_sky(lid));
    let rim_vis = rim_shadow_pcf(a.p, n, rig.rim_dir) * lid_light(lid, rig.rim_dir);
    let e_local = scene::unit3(a.q - lid.eye_c);
    let wet = smoothstep(0.36, 0.40, length(e_local.xy));
    let rough = mix(0.016, 0.055, wet);
    let f0 = vec3f(f0_from_ior(mix(IOR_CORNEA, IOR_TEAR, wet)));
    let schlick = schlick3(f0, saturate(dot(n, v))).x;
    let rim = ggx_brdf_reg(n, v, rig.rim_dir, rough, f0, dn_fp) * rig.rim_col * rim_vis;
    let env = studio_softbox_env(reflect(-v, n), rough, rig_id, panel_vis);
    var reflection = rim + env * schlick;
    var schlick_eff = schlick;
    if tear_w > 0.02 {
        // A concave Young-Laplace meniscus replaces the globe interface.
        let coverage = smoothstep(0.02, 0.18, tear_w);
        let f0_t = vec3f(f0_from_ior(IOR_AQUEOUS));
        let schlick_men = schlick3(f0_t, saturate(dot(n_men, v))).x;
        let tear_spec = ggx_brdf_reg(n_men, v, rig.rim_dir, 0.020, f0_t, dn_men) * rig.rim_col * rim_vis
                      + studio_softbox_env(reflect(-v, n_men), 0.020, rig_id, panel_vis) * schlick_men;
        reflection = mix(reflection, tear_spec, coverage);
        schlick_eff = mix(schlick, schlick_men, coverage);
    }
    let out_alpha = clamp(schlick_eff, 0.0, 0.85);
    return vec4f(reflection, out_alpha);
}
