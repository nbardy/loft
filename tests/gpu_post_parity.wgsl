// SPDX-License-Identifier: Apache-2.0
// Real-GPU Compute Parity & Invariant Test Suite for stdlib/post/{grade_aov,lut,optics}.
// Executed via `loft test-gpu tests/gpu_post_parity.wgsl --json` using the Seam C TestOut ABI.
// Standalone valid WGSL: zero template holes anywhere in this file.

@group(0) @binding(0) var<storage, read> test_in: array<f32>;
@group(0) @binding(1) var<storage, read_write> test_out: array<f32>;

fn is_finite_f32(x: f32) -> bool {
    return (bitcast<u32>(x) & 0x7f800000u) != 0x7f800000u;
}

fn is_finite_vec3(v: vec3f) -> bool {
    return is_finite_f32(v.x) && is_finite_f32(v.y) && is_finite_f32(v.z);
}

fn max_abs3(a: vec3f, b: vec3f) -> f32 {
    let d = abs(a - b);
    return max(d.x, max(d.y, d.z));
}

fn record_err(err: f32) {
    if is_finite_f32(err) {
        test_out[1] = max(test_out[1], err);
    }
}

fn fail_assert(id: u32, err: f32, actual: f32, expected: f32) {
    if test_out[0] == 0.0 {
        test_out[0] = f32(id);
        test_out[2] = actual;
        test_out[3] = expected;
    }
    record_err(err);
}

fn check_near(id: u32, actual: f32, expected: f32, tol: f32) {
    if !is_finite_f32(actual) || !is_finite_f32(expected) {
        fail_assert(id, tol + 1.0, actual, expected);
        return;
    }
    let err = abs(actual - expected);
    record_err(err);
    if err > tol {
        fail_assert(id, err, actual, expected);
    }
}

fn check_near3(id: u32, actual: vec3f, expected: vec3f, tol: f32) {
    if !is_finite_vec3(actual) || !is_finite_vec3(expected) {
        fail_assert(id, tol + 1.0, actual.x, expected.x);
        return;
    }
    let err = max_abs3(actual, expected);
    record_err(err);
    if err > tol {
        fail_assert(id, err, actual.x, expected.x);
    }
}

fn check_true(id: u32, cond: bool, actual: f32, expected: f32) {
    if !cond {
        fail_assert(id, abs(actual - expected) + 1.0, actual, expected);
    }
}

// ============================================================================
// Mirrors of stdlib/post/grade_aov.wgsl
// ============================================================================

fn grade_aov_demix_metal_base(rho_d: vec3f, f0: vec3f) -> vec4f {
    let a_rgb = max(rho_d, vec3f(0.0));
    let f_rgb = max(f0, vec3f(0.0));
    let A = a_rgb.x + a_rgb.y + a_rgb.z;
    let F = f_rgb.x + f_rgb.y + f_rgb.z;
    let k = 0.12;
    let S = A + F;
    let disc = max(0.0, S * S - 4.0 * k * A);
    let u_small = clamp((S - sqrt(disc)) / (2.0 * k), 0.0, 1.0);
    let B = S - k * u_small;
    let is_ambig = (B <= k + 1e-4) && (A > 0.01);
    let u = select(u_small, 1.0, is_ambig);
    let metal = saturate(1.0 - u);
    let base = saturate(a_rgb + f_rgb - vec3f(0.04 * u));
    return vec4f(base, metal);
}

fn grade_aov_fresnel_edge_tint(f0: vec3f, metal: f32, ndotv: f32, edge_shift: vec3f) -> vec3f {
    let mu = saturate(ndotv);
    let one_minus = 1.0 - mu;
    let om2 = one_minus * one_minus;
    let schlick = om2 * om2 * one_minus;
    let dip = mu * schlick;
    let m = saturate(metal);
    let f_clamped = clamp(f0, vec3f(0.0), vec3f(1.0));
    let f_schlick = f_clamped + (vec3f(1.0) - f_clamped) * schlick;
    return clamp(f_schlick - edge_shift * (dip * m), vec3f(0.0), vec3f(1.0));
}

fn grade_aov_ship_stage_a(
    direct: vec3f,
    diffuse: vec3f,
    glossy: vec3f,
    albedo: vec3f,
    f0: vec3f,
    geo: vec4f,
    ctrlA: vec4f,
    ctrlB: vec4f
) -> vec3f {
    let shipGamma = ctrlA.x;
    if shipGamma <= 0.0 {
        return direct + diffuse + glossy;
    }

    let shipDiffGain = select(1.0, ctrlA.y, ctrlA.y > 0.0);
    let shipSpecGain = select(1.0, ctrlA.z, ctrlA.z > 0.0);
    let bgGain = select(1.0, ctrlA.w, ctrlA.w > 0.0);
    let coolSh = max(0.0, ctrlB.x);
    let emitBoost = max(0.0, ctrlB.y);
    let pivot = select(0.34, ctrlB.z, ctrlB.z > 0.0);
    let metalEdgeCool = saturate(ctrlB.w);

    let bgScaled = (direct + diffuse + glossy) * bgGain;

    let shipMask = saturate((49.2 - geo.w) / 14.0) * saturate(length(geo.xyz) * 2.2);
    if shipMask <= 0.001 {
        return bgScaled;
    }

    let mb = grade_aov_demix_metal_base(albedo, f0);
    let metal = mb.w;
    let dClean = diffuse * mix(1.0, 1.0 - 0.35 * smoothstep(0.82, 0.98, metal), metalEdgeCool);
    let dGraded = dClean * shipDiffGain;
    let gGraded = glossy * shipSpecGain;

    let linHull = direct + dGraded + gGraded;
    let y = max(0.0, dot(linHull, vec3f(0.2126, 0.7152, 0.0722)));
    let darkRegion = 1.0 - smoothstep(pivot * 0.55, pivot * 2.4, y);
    let rel = max(y, 1.0e-4) / pivot;
    let targetY = pivot * pow(rel, shipGamma);
    let scale = clamp(targetY / max(y, 1.0e-4), 0.36, 1.35);
    var graded = linHull * mix(1.0, scale, darkRegion * 0.88 + 0.12);

    if coolSh > 0.0 {
        let shW = 1.0 - smoothstep(0.02, 0.28, y);
        graded *= mix(vec3f(1.0), vec3f(0.86, 0.95, 1.14), clamp(shW * coolSh, 0.0, 1.0));
    }

    if metalEdgeCool > 0.0 {
        let edgeAmt = metalEdgeCool * smoothstep(0.25, 0.95, metal);
        let fBase = max(f0, vec3f(0.04));
        let fRef = grade_aov_fresnel_edge_tint(fBase, metal, 1.0 / 6.0, vec3f(0.0));
        let fCool = grade_aov_fresnel_edge_tint(
            fBase,
            metal,
            1.0 / 6.0,
            vec3f(1.4, 0.32, -1.6) * metalEdgeCool
        );
        let rimRatio = clamp(fCool / max(fRef, vec3f(0.04)), vec3f(0.78), vec3f(1.22));
        let specRimW = smoothstep(0.03, 0.35, y) * (1.0 - smoothstep(0.95, 2.8, y));
        graded *= mix(vec3f(1.0), rimRatio, specRimW * edgeAmt);
    }

    if emitBoost > 0.0 {
        let warmHot = smoothstep(pivot, pivot * 3.5, y) * saturate((graded.r - graded.b) / max(y + 0.05, 0.05));
        graded *= 1.0 + warmHot * emitBoost;
    }

    return max(vec3f(0.0), mix(bgScaled, graded, shipMask));
}

// ============================================================================
// Mirrors of stdlib/post/lut.wgsl
// ============================================================================

const OKLAB_FROM_SRGB = mat3x3f(
    vec3f(0.4122214708, 0.2119034982, 0.0883024619),
    vec3f(0.5363325363, 0.6806995451, 0.2817188376),
    vec3f(0.0514459929, 0.1073969566, 0.6299787005),
);

const OKLAB_FROM_LMS = mat3x3f(
    vec3f(0.2104542553, 1.9779984951, 0.0259040371),
    vec3f(0.7936177850, -2.4285922050, 0.7827717662),
    vec3f(-0.0040720468, 0.4505937099, -0.8086757660),
);

const LMS_FROM_OKLAB = mat3x3f(
    vec3f(1.0, 1.0, 1.0),
    vec3f(0.3963377774, -0.1055613458, -0.0894841775),
    vec3f(0.2158037573, -0.0638541728, -1.2914855480),
);

const SRGB_FROM_OKLAB_LMS = mat3x3f(
    vec3f(4.0767416621, -1.2684380046, -0.0041960863),
    vec3f(-3.3077115913, 2.6097574011, -0.7034186147),
    vec3f(0.2309699292, -0.3413193965, 1.7076147010),
);

fn lut_cbrt_signed(v: vec3f) -> vec3f {
    let a = abs(v);
    let p = pow(max(a, vec3f(1e-30)), vec3f(1.0 / 3.0));
    return select(vec3f(0.0), sign(v) * p, a > vec3f(0.0));
}

fn oklab_from_linear_srgb(c: vec3f) -> vec3f {
    return OKLAB_FROM_LMS * lut_cbrt_signed(OKLAB_FROM_SRGB * c);
}

fn linear_srgb_from_oklab(lab: vec3f) -> vec3f {
    let lms_ = LMS_FROM_OKLAB * lab;
    return SRGB_FROM_OKLAB_LMS * (lms_ * lms_ * lms_);
}

const AP1_FROM_REC709 = mat3x3f(
    vec3f(0.61309740, 0.07019372, 0.02061559),
    vec3f(0.33952315, 0.91635388, 0.10956977),
    vec3f(0.04737945, 0.01345240, 0.86981463),
);

const REC709_FROM_AP1 = mat3x3f(
    vec3f(1.70505099, -0.13025642, -0.02400336),
    vec3f(-0.62179212, 1.14080474, -0.12896898),
    vec3f(-0.08325887, -0.01054832, 1.15297233),
);

const DWG_FROM_REC709 = mat3x3f(
    vec3f(0.56276746, 0.07775464, 0.06466920),
    vec3f(0.32351659, 0.74957735, 0.19199869),
    vec3f(0.11371596, 0.17266802, 0.74333211),
);

const REC709_FROM_DWG = mat3x3f(
    vec3f(1.89861490, -0.16894879, -0.12153916),
    vec3f(-0.79217618, 1.48897575, -0.31567585),
    vec3f(-0.10643872, -0.32002697, 1.43721501),
);

fn lut_gamut_to_ap1(c: vec3f) -> vec3f { return AP1_FROM_REC709 * c; }
fn lut_gamut_from_ap1(c: vec3f) -> vec3f { return REC709_FROM_AP1 * c; }
fn lut_gamut_to_dwg(c: vec3f) -> vec3f { return DWG_FROM_REC709 * c; }
fn lut_gamut_from_dwg(c: vec3f) -> vec3f { return REC709_FROM_DWG * c; }

const ACESCCT_X_BRK: f32 = 0.0078125;
const ACESCCT_Y_BRK: f32 = 0.155251141552511;
const ACESCCT_A: f32 = 10.5402377416545;
const ACESCCT_B: f32 = 0.0729055341958355;

const DI_A: f32 = 0.0075;
const DI_B: f32 = 7.0;
const DI_C: f32 = 0.07329248;
const DI_M: f32 = 10.44426855;
const DI_LIN_CUT: f32 = 0.00262409;
const DI_LOG_CUT: f32 = 0.02740668;

const CINEON_OFFSET: f32 = 0.0107977516132669;
const LOG10_OF_2: f32 = 0.3010299956639812;
const LOG2_OF_10: f32 = 3.321928094887362;

const AGX_MIN_EV: f32 = -12.47393;
const AGX_SPAN_EV: f32 = 16.499999;

fn lut_shaper_encode(c: vec3f, kind: u32) -> vec3f {
    switch kind {
        case 1u: {
            let hi = (log2(max(c, vec3f(ACESCCT_X_BRK))) + 9.72) / 17.52;
            return select(ACESCCT_A * c + ACESCCT_B, hi, c > vec3f(ACESCCT_X_BRK));
        }
        case 2u: {
            let hi = (log2(max(c + DI_A, vec3f(1e-8))) + DI_B) * DI_C;
            return select(c * DI_M, hi, c > vec3f(DI_LIN_CUT));
        }
        case 3u: {
            let lg = log2(max(c, vec3f(0.0)) + CINEON_OFFSET) * LOG10_OF_2;
            return (685.0 + 300.0 * lg) * (1.0 / 1023.0);
        }
        case 4u: {
            return (log2(max(c, vec3f(1e-10))) - AGX_MIN_EV) / AGX_SPAN_EV;
        }
        default: {
            return c;
        }
    }
}

fn lut_shaper_decode(v: vec3f, kind: u32) -> vec3f {
    switch kind {
        case 1u: {
            let hi = exp2(v * 17.52 - 9.72);
            return select((v - ACESCCT_B) / ACESCCT_A, hi, v > vec3f(ACESCCT_Y_BRK));
        }
        case 2u: {
            let hi = exp2(v / DI_C - DI_B) - DI_A;
            return select(v / DI_M, hi, v > vec3f(DI_LOG_CUT));
        }
        case 3u: {
            return exp2(((v * 1023.0 - 685.0) / 300.0) * LOG2_OF_10) - CINEON_OFFSET;
        }
        case 4u: {
            return exp2(v * AGX_SPAN_EV + AGX_MIN_EV);
        }
        default: {
            return v;
        }
    }
}

struct InlineLutNode {
    rg: u32,
    ba: u32,
}

fn test_affine_fn(u: f32, v: f32, w: f32) -> vec3f {
    return vec3f(
        0.10 + 0.70 * u + 0.10 * v,
        0.05 + 0.20 * u + 0.60 * v + 0.10 * w,
        0.15 + 0.10 * v + 0.70 * w,
    );
}

fn inline_lut_load(cube: array<InlineLutNode, 8>, p: vec3u) -> vec3f {
    let idx = p.x + 2u * (p.y + 2u * p.z);
    let node = cube[idx];
    return vec3f(unpack2x16float(node.rg), unpack2x16float(node.ba).x);
}

fn inline_lut_sample_tetra(cube: array<InlineLutNode, 8>, uvw: vec3f) -> vec3f {
    let n = 2u;
    let max_i = n - 1u;
    let pos = clamp(uvw, vec3f(0.0), vec3f(1.0)) * f32(max_i);
    let i0 = min(vec3u(floor(pos)), vec3u(max(n, 2u) - 2u));
    let i1 = i0 + vec3u(1u);
    let f = clamp(pos - vec3f(i0), vec3f(0.0), vec3f(1.0));

    let c000 = inline_lut_load(cube, i0);
    let c111 = inline_lut_load(cube, i1);
    if f.x >= f.y {
        if f.y >= f.z {
            let c100 = inline_lut_load(cube, vec3u(i1.x, i0.y, i0.z));
            let c110 = inline_lut_load(cube, vec3u(i1.x, i1.y, i0.z));
            return (1.0 - f.x) * c000 + (f.x - f.y) * c100 + (f.y - f.z) * c110 + f.z * c111;
        } else if f.x >= f.z {
            let c100 = inline_lut_load(cube, vec3u(i1.x, i0.y, i0.z));
            let c101 = inline_lut_load(cube, vec3u(i1.x, i0.y, i1.z));
            return (1.0 - f.x) * c000 + (f.x - f.z) * c100 + (f.z - f.y) * c101 + f.y * c111;
        } else {
            let c001 = inline_lut_load(cube, vec3u(i0.x, i0.y, i1.z));
            let c101 = inline_lut_load(cube, vec3u(i1.x, i0.y, i1.z));
            return (1.0 - f.z) * c000 + (f.z - f.x) * c001 + (f.x - f.y) * c101 + f.y * c111;
        }
    } else {
        if f.x >= f.z {
            let c010 = inline_lut_load(cube, vec3u(i0.x, i1.y, i0.z));
            let c110 = inline_lut_load(cube, vec3u(i1.x, i1.y, i0.z));
            return (1.0 - f.y) * c000 + (f.y - f.x) * c010 + (f.x - f.z) * c110 + f.z * c111;
        } else if f.y >= f.z {
            let c010 = inline_lut_load(cube, vec3u(i0.x, i1.y, i0.z));
            let c011 = inline_lut_load(cube, vec3u(i0.x, i1.y, i1.z));
            return (1.0 - f.y) * c000 + (f.y - f.z) * c010 + (f.z - f.x) * c011 + f.x * c111;
        } else {
            let c001 = inline_lut_load(cube, vec3u(i0.x, i0.y, i1.z));
            let c011 = inline_lut_load(cube, vec3u(i0.x, i1.y, i1.z));
            return (1.0 - f.z) * c000 + (f.z - f.y) * c001 + (f.y - f.x) * c011 + f.x * c111;
        }
    }
}

struct InlineGlutMeta {
    cfg: vec4f,
    g0: vec4f,
    g1: vec4f,
    g2: vec4f,
}

struct InlineGlutPrim {
    mu_op: vec4f,
    p0: vec4f,
    p1: vec4f,
    m0: vec4f,
    m1: vec4f,
    m2: vec4f,
}

fn eval_inline_glut(rgb_in: vec3f, gm: InlineGlutMeta, prims: array<InlineGlutPrim, 2>) -> vec3f {
    let wet = clamp(gm.cfg.w, 0.0, 1.0);
    if wet <= 0.0 {
        return rgb_in;
    }
    let count = min(bitcast<u32>(gm.cfg.x), 2u);
    let is_oklab = bitcast<u32>(gm.cfg.y) == 0u;
    let x = select(rgb_in, oklab_from_linear_srgb(rgb_in), is_oklab);
    let gx = vec3f(
        dot(gm.g0.xyz, x) + gm.g0.w,
        dot(gm.g1.xyz, x) + gm.g1.w,
        dot(gm.g2.xyz, x) + gm.g2.w,
    );

    var w_sum = exp2(clamp(gm.cfg.z, -40.0, 0.0));
    var r_sum = vec3f(0.0);
    for (var i = 0u; i < count; i++) {
        let g = prims[i];
        let d = x - g.mu_op.xyz;
        let u = vec3f(
            g.p0.x * d.x,
            g.p0.y * d.x + g.p0.z * d.y,
            g.p0.w * d.x + g.p1.x * d.y + g.p1.y * d.z,
        );
        let a = exp2(clamp(g.mu_op.w - dot(u, u), -40.0, 0.0));
        let res = vec3f(
            dot(g.m0.xyz, x) + g.m0.w,
            dot(g.m1.xyz, x) + g.m1.w,
            dot(g.m2.xyz, x) + g.m2.w,
        ) * g.p1.z;
        w_sum += a;
        r_sum += a * res;
    }
    let y = gx + r_sum / max(w_sum, 1e-12);
    let rgb_out = select(y, linear_srgb_from_oklab(y), is_oklab);
    return mix(rgb_in, rgb_out, wet);
}

// ============================================================================
// Mirrors of stdlib/post/optics.wgsl & stdlib/post/optics.loft
// ============================================================================

fn optics_luma(c: vec3f) -> f32 {
    return dot(c, vec3f(0.2126, 0.7152, 0.0722));
}

fn optics_srgb_encode(lin: vec3f) -> vec3f {
    let c = max(lin, vec3f(0.0));
    let hi = 1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055;
    return select(12.92 * c, hi, c > vec3f(0.0031308));
}

fn optics_srgb_decode(srgb: vec3f) -> vec3f {
    let s = max(srgb, vec3f(0.0));
    let hi = pow(max((s + 0.055) / 1.055, vec3f(1e-6)), vec3f(2.4));
    return select(s / 12.92, hi, s > vec3f(0.04045));
}

fn optics_opendrt(lin: vec3f, peak_nits: f32, contrast: f32) -> vec3f {
    let rgb = max(lin, vec3f(0.0));
    let m = max(rgb.r, max(rgb.g, rgb.b));
    if m <= 0.0 {
        return vec3f(0.0);
    }
    let lp = max(peak_nits, 100.0);
    let hdr_ratio = max(lp / 100.0, 1.0);
    let p = clamp(contrast, 0.5, 2.5);
    let grey_disp = clamp(0.18 * pow(max(hdr_ratio, 1e-6), 0.13) / hdr_ratio, 0.005, 0.5);
    let s_scale = 0.18 * (pow(max(grey_disp, 1e-6), -1.0 / p) - 1.0);
    let ts_in = (m * m) / max(m + 0.003, 1e-6);
    let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p);
    let chroma_rgb = rgb / m;
    let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
    let desat_c = mix(chroma_rgb, vec3f(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
    let luma_c = optics_luma(desat_c);
    let shadow_guard = smoothstep(0.0, 0.04, ts);
    let final_c = mix(vec3f(luma_c), desat_c, mix(0.82, 1.0, shadow_guard));
    return clamp(final_c * ts, vec3f(0.0), vec3f(1.0));
}

fn optics_agx_punchy(lin: vec3f, punch: f32) -> vec3f {
    let agx_inset = mat3x3f(
        vec3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3f(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3f(0.0792237451477643, 0.0791661274605434, 0.879142973793104)
    );
    let agx_outset = mat3x3f(
        vec3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3f(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3f(-0.0990297440797205, -0.0989611768448433, 1.15107367264116)
    );
    var val = agx_inset * max(lin, vec3f(1e-6));
    val = clamp((log2(max(val, vec3f(1e-6))) + 12.47393) / 16.5, vec3f(0.0), vec3f(1.0));
    let x2 = val * val;
    let x4 = x2 * x2;
    val = 15.5 * x4 * x2
        - 40.14 * x4 * val
        + 31.96 * x4
        - 6.868 * x2 * val
        + 0.4298 * x2
        + 0.1191 * val
        - 0.00232;
    val = clamp(agx_outset * val, vec3f(0.0), vec3f(1.0));
    let p = max(punch, 0.1);
    let val_p = pow(max(val, vec3f(1e-6)), vec3f(p));
    let sat = mix(1.0, 1.22, saturate((p - 1.0) / 0.35));
    let lum = optics_luma(val_p);
    let punched = clamp(vec3f(lum) + sat * (val_p - vec3f(lum)), vec3f(0.0), vec3f(1.0));
    return pow(max(punched, vec3f(1e-6)), vec3f(2.2));
}

fn loft_opendrt_display(c: vec3f) -> vec3f {
    let v = max(c, vec3<f32>(0.0));
    let m = max(v.r, max(v.g, v.b));
    if m <= 0.0 { return vec3<f32>(0.0); }
    let p = clamp(1.15, 0.5, 2.5);
    let grey_disp = clamp(0.18 * pow(max(1.0, 1e-6), 0.13) / 1.0, 0.005, 0.5);
    let s_scale = 0.18 * (pow(max(grey_disp, 1e-6), -1.0 / p) - 1.0);
    let ts_in = (m * m) / max(m + 0.003, 1e-6);
    let ts = pow(max(ts_in / max(ts_in + s_scale, 1e-6), 1e-6), p);
    let chroma = v / m;
    let pt_str = clamp(0.32 + 0.58 * ts * ts, 0.0, 1.0);
    let desat = mix(chroma, vec3<f32>(1.0), pt_str * pow(max(ts, 1e-6), 1.6));
    let luma = dot(desat, vec3<f32>(0.2126, 0.7152, 0.0722));
    let shadow_guard = smoothstep(0.0, 0.04, ts);
    let final_c = mix(vec3<f32>(luma), desat, mix(0.82, 1.0, shadow_guard));
    return clamp(final_c * ts, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn loft_agx_punchy_display(c: vec3f) -> vec3f {
    let inset = mat3x3<f32>(
        vec3<f32>(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3<f32>(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3<f32>(0.0792237451477643, 0.0791661274605434, 0.879142973793104));
    let outset = mat3x3<f32>(
        vec3<f32>(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3<f32>(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3<f32>(-0.0990297440797205, -0.0989611768448433, 1.15107367264116));
    let x = clamp((log2(max(inset * max(c, vec3<f32>(1e-6)), vec3<f32>(1e-6))) + 12.47393) / 16.5, vec3<f32>(0.0), vec3<f32>(1.0));
    let x2 = x * x;
    let x4 = x2 * x2;
    let y = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
    let base = clamp(outset * y, vec3<f32>(0.0), vec3<f32>(1.0));
    let p = max(1.25, 0.1);
    let punched = pow(max(base, vec3<f32>(1e-6)), vec3<f32>(p));
    let sat = mix(1.0, 1.22, saturate((p - 1.0) / 0.35));
    let lum = dot(punched, vec3<f32>(0.2126, 0.7152, 0.0722));
    let vivid = clamp(vec3<f32>(lum) + sat * (punched - vec3<f32>(lum)), vec3<f32>(0.0), vec3<f32>(1.0));
    return pow(max(vivid, vec3<f32>(1e-6)), vec3<f32>(2.2));
}

fn optics_halation_annular_weight(r0_px: f32, level_idx: i32) -> f32 {
    var a = 0.0;
    var b = 0.0;
    switch level_idx {
        case 0: { a = 0.0;  b = 2.0; }
        case 1: { a = 2.0;  b = 4.0; }
        case 2: { a = 4.0;  b = 8.0; }
        case 3: { a = 8.0;  b = 16.0; }
        case 4: { a = 16.0; b = 32.0; }
        case 5: { a = 32.0; b = 64.0; }
        default: { return 0.0; }
    }
    let inv_r0 = 1.0 / max(r0_px, 1e-3);
    let ua = a * inv_r0;
    let ub = b * inv_r0;
    return max((1.0 + ua) * exp(-ua) - (1.0 + ub) * exp(-ub), 0.0);
}

fn optics_halation_energy(c: vec3f, thresh: f32, clamp_peak: f32) -> vec3f {
    let rgb = max(c, vec3f(0.0));
    let peak = max(rgb.r, max(rgb.g, rgb.b));
    let energy = max(optics_luma(rgb), peak * 0.5);
    let knee = max(thresh * 0.5, 1e-4);
    let soft = clamp(energy - thresh + knee, 0.0, 2.0 * knee);
    let excess = max(energy - thresh, (soft * soft) / (4.0 * knee));
    let contrib = excess / max(energy, 1e-6);
    return min(rgb * contrib, vec3f(max(clamp_peak, 0.0)));
}

fn optics_hash3(p: vec2u, seed: u32) -> vec3f {
    var v = vec3u(
        p.x * 1664525u + seed * 374761393u,
        p.y * 22695477u + seed * 668265263u,
        (p.x ^ p.y) * 1103515245u + seed * 1442695041u
    );
    v ^= v >> vec3u(16u);
    v *= vec3u(0x7feb352du, 0x846ca68bu, 0x27d4eb2du);
    v ^= v >> vec3u(15u);
    v *= vec3u(0x846ca68bu, 0x27d4eb2du, 0x7feb352du);
    v ^= v >> vec3u(16u);
    return vec3f(v >> vec3u(8u)) * (1.0 / 16777216.0);
}

fn optics_ih3_gauss(p: vec2u, seed: u32) -> vec3f {
    let u0 = optics_hash3(p, seed);
    let u1 = optics_hash3(p, seed + 1013u);
    let u2 = optics_hash3(p, seed + 2027u);
    return clamp((u0 + u1 + u2 - 1.5) * 2.0, vec3f(-3.0), vec3f(3.0));
}

fn optics_grain_octave(coord: vec2f, seed: u32) -> vec3f {
    let i0 = vec2i(floor(coord));
    let f = fract(coord);
    let p00 = bitcast<vec2u>(i0);
    let p10 = bitcast<vec2u>(i0 + vec2i(1, 0));
    let p01 = bitcast<vec2u>(i0 + vec2i(0, 1));
    let p11 = bitcast<vec2u>(i0 + vec2i(1, 1));
    let a = mix(optics_ih3_gauss(p00, seed), optics_ih3_gauss(p10, seed), f.x);
    let b = mix(optics_ih3_gauss(p01, seed), optics_ih3_gauss(p11, seed), f.x);
    return mix(a, b, f.y) * 1.5;
}

fn optics_silver_grain(
    pos: vec2f,
    dims: vec2f,
    seed: u32,
    luma_display: f32,
    amp: f32,
    pitch_px: f32,
    chroma: f32
) -> vec3f {
    let d = saturate(1.0 - luma_display);
    if amp <= 0.0 || d <= 0.0 || d >= 1.0 {
        return vec3f(0.0);
    }
    let env = 2.91 * pow(max(d, 1e-5), 0.55) * pow(max(1.0 - d, 1e-5), 1.15);
    let res_scale = clamp(dims.y / 1080.0, 0.5, 4.0);
    let base_uv = pos / max(pitch_px * res_scale, 0.25);
    let g_fine = optics_grain_octave(base_uv, seed);
    let g_mid = optics_grain_octave(base_uv * 0.5, seed + 4099u);
    let g_coarse = optics_grain_octave(base_uv * 0.25, seed + 8191u);
    let g = 0.50 * g_fine + 0.33 * g_mid + 0.17 * g_coarse;
    let mono = (g.x + g.y + g.z) * (1.0 / 3.0);
    let dye = mix(vec3f(mono), g, clamp(chroma, 0.0, 1.0));
    return dye * (amp * env);
}

fn optics_ign(pos: vec2f, offset: vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(pos + offset, vec2f(0.06711056, 0.00583715))));
}

fn optics_tpdf_dither(pos: vec2f, seed: u32) -> f32 {
    let s = f32(seed & 1023u);
    let u0 = optics_ign(pos, vec2f(s * 5.588238, s * 3.171573));
    let u1 = optics_ign(pos, vec2f(s * 11.131917 + 19.19, s * 7.419329 + 37.73));
    return (u0 + u1 - 1.0) / 255.0;
}

// ============================================================================
// 6 GPU Compute Parity & Invariant Test Entrypoints
// ============================================================================

@compute @workgroup_size(1)
fn test_grade_aov_demix() {
    let in_guard = arrayLength(&test_in);
    test_out[4] = f32(in_guard);

    // 1. Pure dielectric
    let base_d = vec3f(0.35, 0.22, 0.14);
    let mb_d = grade_aov_demix_metal_base(base_d, vec3f(0.04));
    check_near3(1u, mb_d.xyz, base_d, 1e-4);
    check_near(2u, mb_d.w, 0.0, 1e-4);

    // 2. Pure conductor
    let base_m = vec3f(0.95, 0.78, 0.35);
    let mb_m = grade_aov_demix_metal_base(vec3f(0.0), base_m);
    check_near3(3u, mb_m.xyz, base_m, 1e-4);
    check_near(4u, mb_m.w, 1.0, 1e-4);

    // 3. Partial metal (metal = 0.5)
    let base_p = vec3f(0.45, 0.55, 0.65);
    let rho_p = base_p * 0.5;
    let f0_p = vec3f(0.04) * 0.5 + base_p * 0.5;
    let mb_p = grade_aov_demix_metal_base(rho_p, f0_p);
    check_near3(5u, mb_p.xyz, base_p, 1e-4);
    check_near(6u, mb_p.w, 0.5, 1e-4);

    // 4. Ultra-dark ambiguous manifold (B <= 0.12, A > 0.01) guards to dielectric (metal = 0.0)
    let dark = vec3f(0.03, 0.03, 0.03);
    let mb_dark = grade_aov_demix_metal_base(dark, vec3f(0.04));
    check_near(7u, mb_dark.w, 0.0, 1e-6);

    // 5. Stage A bypass (ctrlA.x <= 0.0) returns direct + diffuse + glossy bit-identically
    let direct = vec3f(0.4, 0.2, 0.1);
    let diffuse = vec3f(0.3, 0.5, 0.2);
    let glossy = vec3f(0.1, 0.15, 0.25);
    let bypass = grade_aov_ship_stage_a(
        direct, diffuse, glossy, base_d, vec3f(0.04),
        vec4f(0.0, 0.0, 1.0, 1.0),
        vec4f(0.0, 1.4, 1.3, 0.8),
        vec4f(0.2, 0.3, 0.34, 0.9),
    );
    check_near3(8u, bypass, direct + diffuse + glossy, 0.0);

    // 6. Stage A sky miss (geo.w = 50.0) scales background by bgGain
    let sky = grade_aov_ship_stage_a(
        direct, diffuse, glossy, base_d, vec3f(0.04),
        vec4f(0.0, 0.0, 0.0, 50.0),
        vec4f(1.2, 0.9, 1.1, 1.5),
        vec4f(0.0),
    );
    check_near3(9u, sky, (direct + diffuse + glossy) * 1.5, 1e-5);
}

@compute @workgroup_size(1)
fn test_grade_aov_fresnel_edge_tint() {
    let f0 = vec3f(0.55, 0.32, 0.18);
    let shift = vec3f(1.5, 0.4, -1.2);

    // ndotv = 1.0 -> f0
    check_near3(1u, grade_aov_fresnel_edge_tint(f0, 1.0, 1.0, shift), f0, 1e-6);

    // ndotv = 0.0 -> vec3f(1.0)
    check_near3(2u, grade_aov_fresnel_edge_tint(f0, 1.0, 0.0, shift), vec3f(1.0), 1e-6);

    // Dielectric (metal = 0.0) ignores edge_shift
    let d_zero = grade_aov_fresnel_edge_tint(f0, 0.0, 1.0 / 6.0, vec3f(0.0));
    let d_shift = grade_aov_fresnel_edge_tint(f0, 0.0, 1.0 / 6.0, shift);
    check_near3(3u, d_shift, d_zero, 1e-6);

    // Conductor (metal = 1.0) at ndotv = 1/6 lowers red reflectance when shift.r > 0
    let c_zero = grade_aov_fresnel_edge_tint(f0, 1.0, 1.0 / 6.0, vec3f(0.0));
    let c_shift = grade_aov_fresnel_edge_tint(f0, 1.0, 1.0 / 6.0, shift);
    check_true(4u, c_shift.r < c_zero.r, c_shift.r, c_zero.r);
}

@compute @workgroup_size(1)
fn test_lut_shaper_and_gamut_roundtrip() {
    let c = vec3f(0.002, 0.18, 4.5);
    let edge = vec3f(-0.25, 0.0, 0.001);

    for (var k = 1u; k <= 4u; k++) {
        let enc = lut_shaper_encode(c, k);
        let dec = lut_shaper_decode(enc, k);
        check_near3(k, dec, c, 5e-4);

        let e_edge = lut_shaper_encode(edge, k);
        let d_edge = lut_shaper_decode(e_edge, k);
        check_true(10u + k, is_finite_vec3(e_edge) && is_finite_vec3(d_edge), e_edge.x, 0.0);
    }

    let g_in = vec3f(0.8, 0.3, 0.15);
    check_near3(20u, lut_gamut_from_ap1(lut_gamut_to_ap1(g_in)), g_in, 2e-4);
    check_near3(21u, lut_gamut_from_dwg(lut_gamut_to_dwg(g_in)), g_in, 2e-4);

    let lab_in = vec3f(0.72, 0.28, 0.11);
    check_near3(22u, linear_srgb_from_oklab(oklab_from_linear_srgb(lab_in)), lab_in, 2e-4);
    check_near3(23u, linear_srgb_from_oklab(oklab_from_linear_srgb(vec3f(0.0))), vec3f(0.0), 2e-4);
}

@compute @workgroup_size(1)
fn test_lut_tetra_and_glut() {
    var cube: array<InlineLutNode, 8>;
    for (var z = 0u; z < 2u; z++) {
        for (var y = 0u; y < 2u; y++) {
            for (var x = 0u; x < 2u; x++) {
                let idx = x + 2u * (y + 2u * z);
                let val = test_affine_fn(f32(x), f32(y), f32(z));
                cube[idx] = InlineLutNode(
                    pack2x16float(vec2f(val.x, val.y)),
                    pack2x16float(vec2f(val.z, 1.0)),
                );
            }
        }
    }

    let pts = array<vec3f, 6>(
        vec3f(0.72, 0.45, 0.18),
        vec3f(0.72, 0.18, 0.45),
        vec3f(0.45, 0.18, 0.72),
        vec3f(0.45, 0.72, 0.18),
        vec3f(0.18, 0.72, 0.45),
        vec3f(0.18, 0.45, 0.72),
    );
    for (var t = 0u; t < 6u; t++) {
        let p = pts[t];
        let got = inline_lut_sample_tetra(cube, p);
        let exp = test_affine_fn(p.x, p.y, p.z);
        check_near3(1u + t, got, exp, 2e-3);
    }

    let prim0 = InlineGlutPrim(
        vec4f(0.5, 0.0, 0.0, 0.0),
        vec4f(1.0, 0.0, 1.0, 0.0),
        vec4f(0.0, 1.0, 1.0, 0.0),
        vec4f(0.0), vec4f(0.0), vec4f(0.0),
    );
    let prim_far = InlineGlutPrim(
        vec4f(0.5, 0.0, 0.0, 0.0),
        vec4f(1000.0, 0.0, 1000.0, 0.0),
        vec4f(0.0, 1000.0, 1.0, 0.0),
        vec4f(0.0), vec4f(0.0), vec4f(0.0),
    );
    let prims = array<InlineGlutPrim, 2>(prim0, prim_far);

    let rgb = vec3f(0.42, 0.31, 0.19);
    // (a) wet = 0.0 returns exact input
    let gm_dry = InlineGlutMeta(
        vec4f(bitcast<f32>(2u), bitcast<f32>(0u), -10.0, 0.0),
        vec4f(1.0, 0.0, 0.0, 0.0),
        vec4f(0.0, 1.0, 0.0, 0.0),
        vec4f(0.0, 0.0, 1.0, 0.0),
    );
    check_near3(10u, eval_inline_glut(rgb, gm_dry, prims), rgb, 0.0);

    // (b) identity global affine + zero residual returns exact input within 2e-4
    let gm_id = InlineGlutMeta(
        vec4f(bitcast<f32>(1u), bitcast<f32>(0u), -10.0, 1.0),
        vec4f(1.0, 0.0, 0.0, 0.0),
        vec4f(0.0, 1.0, 0.0, 0.0),
        vec4f(0.0, 0.0, 1.0, 0.0),
    );
    check_near3(11u, eval_inline_glut(rgb, gm_id, prims), rgb, 2e-4);

    // (c) extreme Mahalanobis distance (r = 1000) stays finite with zero exp2 NaNs
    let gm_far = InlineGlutMeta(
        vec4f(bitcast<f32>(2u), bitcast<f32>(0u), -40.0, 1.0),
        vec4f(1.0, 0.0, 0.0, 0.0),
        vec4f(0.0, 1.0, 0.0, 0.0),
        vec4f(0.0, 0.0, 1.0, 0.0),
    );
    let out_far = eval_inline_glut(vec3f(0.95, 0.05, 0.05), gm_far, prims);
    check_true(12u, is_finite_vec3(out_far), out_far.x, 0.0);
}

@compute @workgroup_size(1)
fn test_optics_drt_and_srgb() {
    // 1. OpenDRT zero black & middle-gray anchor
    check_near3(1u, optics_opendrt(vec3f(0.0), 100.0, 1.15), vec3f(0.0), 0.0);
    let mid = optics_opendrt(vec3f(0.18), 100.0, 1.15);
    check_near3(2u, mid, vec3f(0.18), 5e-3);

    // 2. Monotonicity across 0.05 -> 0.18 -> 1.0 -> 16.0
    let y0 = optics_luma(optics_opendrt(vec3f(0.05), 100.0, 1.15));
    let y1 = optics_luma(mid);
    let y2 = optics_luma(optics_opendrt(vec3f(1.0), 100.0, 1.15));
    let y3 = optics_luma(optics_opendrt(vec3f(16.0), 100.0, 1.15));
    check_true(3u, y0 < y1 && y1 < y2 && y2 < y3 && y3 <= 1.0 + 1e-6, y2, y1);

    // 3. Parity between optics.wgsl and optics.loft wrappers across 4 test colors
    let colors = array<vec3f, 4>(
        vec3f(0.02, 0.05, 0.12),
        vec3f(0.18, 0.18, 0.18),
        vec3f(1.5, 0.6, 0.15),
        vec3f(8.0, 3.2, 0.8),
    );
    for (var i = 0u; i < 4u; i++) {
        let c = colors[i];
        check_near3(10u + i, optics_opendrt(c, 100.0, 1.15), loft_opendrt_display(c), 1e-6);
        check_near3(20u + i, optics_agx_punchy(c, 1.25), loft_agx_punchy_display(c), 1e-5);
    }

    // 4. sRGB piecewise roundtrip
    let srgb_vals = array<f32, 4>(0.001, 0.0031308, 0.18, 0.95);
    for (var i = 0u; i < 4u; i++) {
        let v = vec3f(srgb_vals[i]);
        check_near3(30u + i, optics_srgb_decode(optics_srgb_encode(v)), v, 2e-5);
    }
}

@compute @workgroup_size(1)
fn test_optics_halation_grain_dither() {
    // 1. Annular mass integral sum matches analytical CDF over [0, 64] px
    var w_sum = 0.0;
    for (var i = 0i; i < 6i; i++) {
        w_sum += optics_halation_annular_weight(18.0, i);
    }
    let u_end = 64.0 / 18.0;
    let analytical = 1.0 - (1.0 + u_end) * exp(-u_end);
    check_near(1u, w_sum, analytical, 1e-5);

    // 2. Halation energy zero at 0 and capped at clamp_peak
    check_near3(2u, optics_halation_energy(vec3f(0.0), 1.0, 16.0), vec3f(0.0), 0.0);
    let capped = optics_halation_energy(vec3f(1000.0), 1.0, 16.0);
    check_true(3u, capped.x <= 16.0 + 1e-6 && capped.y <= 16.0 + 1e-6 && capped.z <= 16.0 + 1e-6, capped.x, 16.0);

    // 3. Silver grain vanishes at 0.0 and 1.0, non-zero finite at 0.5
    let dims = vec2f(1920.0, 1080.0);
    check_near3(4u, optics_silver_grain(vec2f(123.5, 456.5), dims, 7u, 0.0, 0.03, 1.4, 0.18), vec3f(0.0), 0.0);
    check_near3(5u, optics_silver_grain(vec2f(123.5, 456.5), dims, 7u, 1.0, 0.03, 1.4, 0.18), vec3f(0.0), 0.0);
    let g_mid = optics_silver_grain(vec2f(123.5, 456.5), dims, 7u, 0.5, 0.03, 1.4, 0.18);
    check_true(6u, is_finite_vec3(g_mid) && length(g_mid) > 0.0, length(g_mid), 1e-4);

    // 4. TPDF dither strictly in [-1/255, +1/255] over 16 coordinates
    let bound = 1.0 / 255.0 + 1e-6;
    for (var i = 0u; i < 16u; i++) {
        let px = vec2f(f32(i * 3u + 1u) + 0.5, f32((i * 7u) % 13u) + 0.5);
        let d = optics_tpdf_dither(px, 13u);
        check_true(10u + i, is_finite_f32(d) && abs(d) <= bound, d, 0.0);
    }
}
