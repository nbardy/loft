// SPDX-License-Identifier: Apache-2.0
// Physical dielectric refraction, chromatic dispersion, TIR, Beer-Lambert
// volumetric absorption, Walter (2007) GGX rough transmission BSDF, laminated
// perimeter frost/dust, and binding-free screen-space refraction helpers.
//
// Zero @group/@binding declarations, zero entry points, zero derivatives,
// zero template markers, and NO reserved keywords.
//
// Unified local-frame measure:
//   - Outward unit directions wo, wi; local +Z faces wo (wo.z > 0).
//   - eta_o = IOR on wo's side, eta_i = IOR on wi's side, rho = eta_o / eta_i.
//   - Mutually exclusive events: NULL, DELTA_REFLECT, DELTA_TRANSMIT,
//     ROUGH_REFLECT, ROUGH_TRANSMIT.
//   - Radiance transport scales transmission by rho^2; Importance leaves it 1.0.
//   - Adjoint check: eta_i^2 * f_rad(o <- i) == eta_o^2 * f_rad(i <- o).

const GLASS_PI: f32 = 3.14159265359;
const GLASS_TAU: f32 = 6.28318530718;
const GLASS_ALPHA_DELTA: f32 = 0.001;
// Absolute snap for f32 half-vector conditioning. Suppresses near-matched grazing TIR too.
const GLASS_IOR_EPS: f32 = 1e-5;

const GLASS_EVENT_NULL: u32 = 0u;
const GLASS_EVENT_DELTA_REFLECT: u32 = 1u;
const GLASS_EVENT_DELTA_TRANSMIT: u32 = 2u;
const GLASS_EVENT_ROUGH_REFLECT: u32 = 3u;
const GLASS_EVENT_ROUGH_TRANSMIT: u32 = 4u;

const GLASS_TRANSPORT_RADIANCE: u32 = 0u;
const GLASS_TRANSPORT_IMPORTANCE: u32 = 1u;

// Fraunhofer inverse-square constants in um^-2:
//   lam_d = 0.5875618 um, lam_F = 0.4861327 um, lam_C = 0.6562725 um.
const GLASS_LAM_D_INV2: f32 = 2.896629136;
const GLASS_DELTA_FC_INV2: f32 = 1.909624625;

// Equal-energy-to-D65 white-balanced scales for Wyman (2013) CIE 1931 fit over
// [380, 780] nm: 400 * (D65_XYZ / int_380_780 CMF dlambda), where integrals are
// (106.713669, 106.943789, 106.806304) nm and D65 = (0.95047, 1.0, 1.08883).
const GLASS_EE_TO_D65_SCALE: vec3f = vec3f(3.562693, 3.740283, 4.077774);

struct GlassSnellResult {
    wt: vec3f,
    fresnel: f32,
    cos_t: f32,
    valid_refract: u32,
    is_tir: u32,
    equal_ior: u32,
    _pad0: u32,
}

struct GlassBsdfSample {
    wi: vec3f,
    weight: f32,
    event: u32,
    prob: f32, // PMF mass for delta events, solid-angle PDF for rough, 0 for null
    is_tir: u32,
    _pad0: u32,
}

struct GlassSellmeierCoeffs {
    b: vec3f,
    _pad0: f32,
    c: vec3f,
    _pad1: f32,
}

struct GlassSellmeierResult {
    ior: f32,
    valid: u32,
    _pad0: u32,
    _pad1: u32,
}

struct GlassSlabRt {
    reflectance: vec3f,
    _pad0: f32,
    transmittance: vec3f,
    _pad1: f32,
}

struct GlassDustMix {
    transmittance: vec3f,
    _pad0: f32,
    scatter_weight: vec3f,
    _pad1: f32,
}

struct GlassScreenResult {
    color: vec3f,
    hit_frac: f32,
    fresnel: vec3f,
    fallback_frac: f32,
}

alias loft_type_GlassSnellResult = GlassSnellResult;
alias loft_type_GlassBsdfSample = GlassBsdfSample;
alias loft_type_GlassSellmeierCoeffs = GlassSellmeierCoeffs;
alias loft_type_GlassSellmeierResult = GlassSellmeierResult;
alias loft_type_GlassSlabRt = GlassSlabRt;
alias loft_type_GlassDustMix = GlassDustMix;
alias loft_type_GlassScreenResult = GlassScreenResult;

fn glass_is_equal_ior(eta_o: f32, eta_i: f32) -> bool {
    return abs(eta_o - eta_i) <= GLASS_IOR_EPS;
}

fn glass_is_delta(alpha_xy: vec2f) -> bool {
    return alpha_xy.x < GLASS_ALPHA_DELTA && alpha_xy.y < GLASS_ALPHA_DELTA;
}

// -----------------------------------------------------------------------------
// Dispersion & Single-Wavelength Spectral Helpers
// -----------------------------------------------------------------------------

// Two-term Cauchy fit calibrated to Fraunhofer (d, F, C) lines.
// abbe_vd <= 0 disables dispersion and returns constant nd.
fn glass_cauchy_ior(nd: f32, abbe_vd: f32, lambda_nm: f32) -> f32 {
    let base_n = max(nd, 1.0);
    if !(abbe_vd > 0.0) {
        return base_n;
    }
    let vd = max(abbe_vd, 5.0);
    let b_coeff = (base_n - 1.0) / (vd * GLASS_DELTA_FC_INV2);
    let a_coeff = base_n - GLASS_LAM_D_INV2 * b_coeff;
    let lam_um = clamp(lambda_nm, 200.0, 2000.0) * 0.001;
    return max(a_coeff + b_coeff / (lam_um * lam_um), 1.0);
}

// Deterministic 3-channel RGB proxy at (650, 532, 450) nm (matches bsdf.loft::airy).
fn glass_cauchy_ior_rgb(nd: f32, abbe_vd: f32) -> vec3f {
    return vec3f(
        glass_cauchy_ior(nd, abbe_vd, 650.0),
        glass_cauchy_ior(nd, abbe_vd, 532.0),
        glass_cauchy_ior(nd, abbe_vd, 450.0)
    );
}

// Three-term Sellmeier preserving signed terms and checking each pole individually.
// Safely supports SCHOTT N-BK7 (C3 = 103.560653 um^2 > 0.78^2).
fn glass_sellmeier_ior(coeffs: GlassSellmeierCoeffs, lambda_nm: f32) -> GlassSellmeierResult {
    if !(lambda_nm > 0.0) {
        return GlassSellmeierResult(0.0, 0u, 0u, 0u);
    }
    let lam_um = lambda_nm * 0.001;
    let lam2 = lam_um * lam_um;
    var n2 = 1.0;
    for (var k = 0; k < 3; k = k + 1) {
        let ck = coeffs.c[k];
        let denom = lam2 - ck;
        if abs(denom) < 1e-4 * max(1.0, abs(ck)) {
            return GlassSellmeierResult(0.0, 0u, 0u, 0u);
        }
        n2 += (coeffs.b[k] * lam2) / denom;
    }
    if !(n2 >= 1.0) {
        return GlassSellmeierResult(0.0, 0u, 0u, 0u);
    }
    return GlassSellmeierResult(sqrt(n2), 1u, 0u, 0u);
}

// Uniform wavelength sample in [380, 780) nm.
fn glass_hero_wavelength_nm(u: f32) -> f32 {
    return 380.0 + 400.0 * clamp(u, 0.0, 0.9999999);
}

// Wyman et al. (2013) multi-lobe Gaussian CIE 1931 fit -> signed linear Rec.709.
// Scaled by 400 * diag(D65 / int CMF) so uniform-lambda average of 1.0 maps to
// (1.0000, 1.0001, 0.9998) in D65 linear Rec.709. Returns unclipped signed
// linear RGB: average across samples before gamut clipping.
fn glass_spectral_weight_ee(lambda_nm: f32) -> vec3f {
    let t1 = (lambda_nm - 442.0) * select(0.0374, 0.0624, lambda_nm < 442.0);
    let t2 = (lambda_nm - 599.8) * select(0.0323, 0.0264, lambda_nm < 599.8);
    let t3 = (lambda_nm - 501.1) * select(0.0382, 0.0490, lambda_nm < 501.1);
    let x = 0.362 * exp(-0.5 * t1 * t1) + 1.056 * exp(-0.5 * t2 * t2) - 0.065 * exp(-0.5 * t3 * t3);

    let u1 = (lambda_nm - 568.8) * select(0.0247, 0.0213, lambda_nm < 568.8);
    let u2 = (lambda_nm - 530.9) * select(0.0322, 0.0613, lambda_nm < 530.9);
    let y = 0.821 * exp(-0.5 * u1 * u1) + 0.286 * exp(-0.5 * u2 * u2);

    let v1 = (lambda_nm - 437.0) * select(0.0278, 0.0845, lambda_nm < 437.0);
    let v2 = (lambda_nm - 459.0) * select(0.0725, 0.0385, lambda_nm < 459.0);
    let z = 1.217 * exp(-0.5 * v1 * v1) + 0.681 * exp(-0.5 * v2 * v2);

    let xyz_to_rec709 = mat3x3f(
        vec3f( 3.2406, -0.9689,  0.0557),
        vec3f(-1.5372,  1.8758, -0.2040),
        vec3f(-0.4986,  0.0415,  1.0570)
    );
    return xyz_to_rec709 * (vec3f(x, y, z) * GLASS_EE_TO_D65_SCALE);
}

// -----------------------------------------------------------------------------
// Shared Snell Discriminant, Dielectric Fresnel & TIR
// -----------------------------------------------------------------------------

// Single shared Snell + unpolarized dielectric Fresnel decision (no separate refract).
fn glass_snell_fresnel(cos_i_in: f32, eta_o: f32, eta_i: f32) -> GlassSnellResult {
    if !(eta_o > 0.0) || !(eta_i > 0.0) {
        return GlassSnellResult(vec3f(0.0), 1.0, 0.0, 0u, 0u, 0u, 0u);
    }
    let ci = clamp(cos_i_in, 0.0, 1.0);
    if glass_is_equal_ior(eta_o, eta_i) {
        return GlassSnellResult(vec3f(0.0), 0.0, ci, 1u, 0u, 1u, 0u);
    }
    let rho = eta_o / eta_i;
    let sin2_t = rho * rho * max(0.0, 1.0 - ci * ci);
    if sin2_t >= 1.0 {
        return GlassSnellResult(vec3f(0.0), 1.0, 0.0, 0u, 1u, 0u, 0u);
    }
    let ct = sqrt(max(0.0, 1.0 - sin2_t));
    let rs = (eta_o * ci - eta_i * ct) / max(eta_o * ci + eta_i * ct, 1e-7);
    let rp = (eta_i * ci - eta_o * ct) / max(eta_i * ci + eta_o * ct, 1e-7);
    let f = clamp(0.5 * (rs * rs + rp * rp), 0.0, 1.0);
    return GlassSnellResult(vec3f(0.0), f, ct, 1u, 0u, 0u, 0u);
}

// Shared Fresnel + unit refracted direction wt along outward incident wo and normal h.
fn glass_refract_dir(wo: vec3f, h: vec3f, eta_o: f32, eta_i: f32) -> GlassSnellResult {
    let ci = dot(wo, h);
    if !(ci > 0.0) {
        return GlassSnellResult(vec3f(0.0), 1.0, 0.0, 0u, 0u, 0u, 0u);
    }
    var sn = glass_snell_fresnel(ci, eta_o, eta_i);
    if sn.valid_refract == 0u {
        return sn;
    }
    if sn.equal_ior != 0u {
        sn.wt = -wo;
        return sn;
    }
    let rho = eta_o / eta_i;
    var wt = -rho * wo + (rho * ci - sn.cos_t) * h;
    let len2 = dot(wt, wt);
    if abs(len2 - 1.0) > 1e-4 && len2 > 1e-12 {
        wt *= inverseSqrt(len2);
    }
    sn.wt = wt;
    return sn;
}

// -----------------------------------------------------------------------------
// Beer-Lambert Absorption, Incoherent Slab & Generic Perimeter Frost/Dust
// -----------------------------------------------------------------------------

// Convert linear transmission color c_t in [0, 1] at positive reference length ref_m
// to absorption coefficient sigma_a (1/m). Floors c_t at 1e-5 (OD <= 11.513 / ref_m).
fn glass_sigma_from_color(c_t: vec3f, ref_m: f32) -> vec3f {
    if !(ref_m > 0.0) {
        return vec3f(0.0);
    }
    let safe_c = clamp(c_t, vec3f(1e-5), vec3f(1.0));
    return -log(safe_c) / ref_m;
}

// Beer-Lambert transmittance exp(-sigma_a * d) for non-negative sigma_a and d (m).
fn glass_beer_lambert(sigma_a: vec3f, dist_m: f32) -> vec3f {
    return exp(-max(sigma_a, vec3f(0.0)) * max(dist_m, 0.0));
}

// Incoherent symmetric parallel slab with equal exterior media, single-interface
// Fresnel F, and single-pass internal transmittance A = exp(-sigma_a * d).
// Exact multiple-bounce geometric series: T = (1-F)^2 A / (1 - F^2 A^2), R = F + F A T.
fn glass_incoherent_slab(fresnel_rgb: vec3f, single_pass_atten: vec3f) -> GlassSlabRt {
    let f = clamp(fresnel_rgb, vec3f(0.0), vec3f(1.0));
    let a = clamp(single_pass_atten, vec3f(0.0), vec3f(1.0));
    let omf = vec3f(1.0) - f;
    let denom = max((omf + f * (1.0 - a)) * (1.0 + f * a), vec3f(1e-12));
    let t_raw = (omf * omf * a) / denom;
    let t = select(t_raw, vec3f(0.0), f >= vec3f(1.0));
    let r = select(f + f * a * t, vec3f(1.0), f >= vec3f(1.0));
    return GlassSlabRt(clamp(r, vec3f(0.0), vec3f(1.0)), 0.0, clamp(t, vec3f(0.0), vec3f(1.0)), 0.0);
}

// Generic energy-conserving laminated perimeter frost/dust mixer (no scene coordinates).
// d_edge >= 0 inward from gasket; does not alter base roughness when density == 0.
fn glass_laminate_edge(
    d_edge: f32,
    width_m: f32,
    bleed_m: f32,
    grit: f32,
    density: f32,
    albedo_dust: vec3f,
    graze_floor: f32,
    mu_o: f32
) -> GlassDustMix {
    if !(density > 0.0) || !(width_m > 0.0) {
        return GlassDustMix(vec3f(1.0), 0.0, vec3f(0.0), 0.0);
    }
    let u_in = clamp(d_edge / max(width_m, 1e-5), 0.0, 1.0);
    let fade_in = 1.0 - u_in * u_in * u_in * (u_in * (u_in * 6.0 - 15.0) + 10.0);
    let u_out = clamp((d_edge + max(bleed_m, 1e-5)) / max(bleed_m, 1e-5), 0.0, 1.0);
    let fade_out = u_out * u_out * (3.0 - 2.0 * u_out);
    let band = clamp(fade_in * fade_out, 0.0, 1.0);
    let g0 = clamp(graze_floor, 0.0, 1.0);
    let m = clamp(mu_o, 0.0, 1.0);
    let tau = max(density, 0.0) * band * clamp(grit, 0.0, 1.0) * (g0 + (1.0 - g0) * (1.0 - m));
    let trans = vec3f(exp(-tau));
    let scatter = (vec3f(1.0) - trans) * clamp(albedo_dust, vec3f(0.0), vec3f(1.0));
    return GlassDustMix(trans, 0.0, scatter, 0.0);
}

// -----------------------------------------------------------------------------
// Unified Walter (2007) GGX Dielectric Microfacet BSDF (abs-cosine Smith G1/G2)
// -----------------------------------------------------------------------------

fn glass_m(w: vec3f, a: vec2f) -> f32 {
    return length(vec3f(a * w.xy, w.z));
}

fn glass_g1(w: vec3f, a: vec2f) -> f32 {
    let awz = abs(w.z);
    return (2.0 * awz) / max(awz + glass_m(w, a), 1e-12);
}

fn glass_g2(o: vec3f, i: vec3f, a: vec2f) -> f32 {
    let mu = abs(o.z);
    let u = abs(i.z);
    return (2.0 * mu * u) / max(u * glass_m(o, a) + mu * glass_m(i, a), 1e-12);
}

// Canceled VNDF weight G2(o, i) / G1(o) with absolute cosines (no z-sign 0/0).
fn glass_g2_over_g1(o: vec3f, i: vec3f, a: vec2f) -> f32 {
    let mu = abs(o.z);
    let u = abs(i.z);
    let mo = glass_m(o, a);
    let mi = glass_m(i, a);
    return (u * (mu + mo)) / (u * mo + mu * mi);
}

fn glass_d_ggx(h: vec3f, a: vec2f) -> f32 {
    let scaled = vec3f(h.xy / a, h.z);
    let q = dot(scaled, scaled);
    return 1.0 / max(GLASS_PI * a.x * a.y * q * q, 1e-30);
}

fn glass_vndf_q(o: vec3f, h: vec3f, a: vec2f) -> f32 {
    let oh = max(dot(o, h), 0.0);
    return (2.0 * glass_d_ggx(h, a) * oh) / max(o.z + glass_m(o, a), 1e-12);
}

// Dupuy & Benyoub (2023) spherical-cap GGX VNDF sampler (identical to openpbr.wgsl).
fn glass_sample_vndf(o: vec3f, a: vec2f, u2: vec2f) -> vec3f {
    let wh_raw = vec3f(a * o.xy, o.z);
    let wh = wh_raw * inverseSqrt(max(dot(wh_raw, wh_raw), 1e-30));
    let z = 1.0 - clamp(u2.y, 0.0, 1.0) * (1.0 + wh.z);
    let phi = GLASS_TAU * u2.x;
    let sr = sqrt(max(0.0, 1.0 - z * z));
    let cap = vec3f(cos(phi) * sr, sin(phi) * sr, z) + wh;
    let h_raw = vec3f(a * cap.xy, max(cap.z, 1e-10));
    return h_raw * inverseSqrt(max(dot(h_raw, h_raw), 1e-30));
}

// Continuous rough dielectric BSDF evaluation (returns 0 on delta/equal-IOR/invalid).
// Transport: RADIANCE multiplies transmission by rho^2; IMPORTANCE uses 1.0.
fn eval_glass_bsdf(
    wo: vec3f,
    wi: vec3f,
    eta_o: f32,
    eta_i: f32,
    alpha_xy: vec2f,
    transport: u32
) -> f32 {
    // Keep support and Jacobians identical even when mu*u*|b|² is tiny.
    let p = pdf_glass_bsdf(wo, wi, eta_o, eta_i, alpha_xy);
    if !(p > 0.0) { return 0.0; }
    let a = max(alpha_xy, vec2f(GLASS_ALPHA_DELTA));
    let rho = eta_o / eta_i;
    let scale = select(1.0, rho * rho, wi.z < 0.0 && transport == GLASS_TRANSPORT_RADIANCE);
    return scale * p * glass_g2_over_g1(wo, wi, a) / abs(wi.z);
}

// Transport-independent continuous solid-angle PDF matching sample_glass_bsdf.
fn pdf_glass_bsdf(
    wo: vec3f,
    wi: vec3f,
    eta_o: f32,
    eta_i: f32,
    alpha_xy: vec2f
) -> f32 {
    if !(wo.z > 0.0) || wi.z == 0.0 || !(eta_o > 0.0) || !(eta_i > 0.0) {
        return 0.0;
    }
    if glass_is_equal_ior(eta_o, eta_i) || glass_is_delta(alpha_xy) {
        return 0.0;
    }
    let a = max(alpha_xy, vec2f(GLASS_ALPHA_DELTA));

    if wi.z > 0.0 {
        let sum = wo + wi;
        let sum2 = dot(sum, sum);
        if !(sum2 > 0.0) {
            return 0.0;
        }
        let h = sum * inverseSqrt(sum2);
        let oh = dot(wo, h);
        let ih = dot(wi, h);
        if !(h.z > 0.0) || !(oh > 0.0) || !(ih > 0.0) {
            return 0.0;
        }
        let f = glass_snell_fresnel(oh, eta_o, eta_i).fresnel;
        let q = glass_vndf_q(wo, h, a);
        return (f * q) / (4.0 * oh);
    }

    let b = eta_o * wo + eta_i * wi;
    let b2 = dot(b, b);
    if !(b2 > 1e-12) {
        return 0.0;
    }
    var h = b * inverseSqrt(b2);
    if h.z < 0.0 {
        h = -h;
    }
    let oh = dot(wo, h);
    let ih = dot(wi, h);
    if !(h.z > 0.0) || !(oh > 0.0) || !(ih < 0.0) {
        return 0.0;
    }
    let sn = glass_snell_fresnel(oh, eta_o, eta_i);
    if sn.valid_refract == 0u {
        return 0.0;
    }
    let q = glass_vndf_q(wo, h, a);
    let jac = (eta_i * eta_i * abs(ih)) / max(b2, 1e-12);
    return (1.0 - sn.fresnel) * q * jac;
}

// Unified dielectric BSDF sampler. Never silently redraws invalid/below-horizon
// samples: returns GLASS_EVENT_NULL with zero weight and zero probability.
fn sample_glass_bsdf(
    wo: vec3f,
    eta_o: f32,
    eta_i: f32,
    alpha_xy: vec2f,
    transport: u32,
    xi3: vec3f
) -> GlassBsdfSample {
    if !(wo.z > 0.0) || !(eta_o > 0.0) || !(eta_i > 0.0) {
        return GlassBsdfSample(vec3f(0.0), 0.0, GLASS_EVENT_NULL, 0.0, 0u, 0u);
    }

    // Equal media bypass classified before alpha floor.
    if glass_is_equal_ior(eta_o, eta_i) {
        return GlassBsdfSample(-wo, 1.0, GLASS_EVENT_DELTA_TRANSMIT, 1.0, 0u, 0u);
    }

    // Smooth / Dirac limit classified before alpha floor.
    if glass_is_delta(alpha_xy) {
        let sn = glass_snell_fresnel(wo.z, eta_o, eta_i);
        if sn.is_tir != 0u {
            let wi_r = vec3f(-wo.x, -wo.y, wo.z);
            return GlassBsdfSample(wi_r, 1.0, GLASS_EVENT_DELTA_REFLECT, 1.0, 1u, 0u);
        }
        if xi3.z < sn.fresnel {
            let wi_r = vec3f(-wo.x, -wo.y, wo.z);
            return GlassBsdfSample(wi_r, 1.0, GLASS_EVENT_DELTA_REFLECT, sn.fresnel, 0u, 0u);
        }
        let rho = eta_o / eta_i;
        let wi_t = vec3f(-rho * wo.x, -rho * wo.y, -sn.cos_t);
        let len2 = dot(wi_t, wi_t);
        let wi_u = select(wi_t, wi_t * inverseSqrt(max(len2, 1e-30)), abs(len2 - 1.0) > 1e-4);
        let s_rad = select(1.0, rho * rho, transport == GLASS_TRANSPORT_RADIANCE);
        return GlassBsdfSample(wi_u, s_rad, GLASS_EVENT_DELTA_TRANSMIT, 1.0 - sn.fresnel, 0u, 0u);
    }

    // Rough microfacet branch: floor individual axis only here.
    let a = max(alpha_xy, vec2f(GLASS_ALPHA_DELTA));
    let h = glass_sample_vndf(wo, a, xi3.xy);
    let oh = dot(wo, h);
    if !(h.z > 0.0) || !(oh > 0.0) {
        return GlassBsdfSample(vec3f(0.0), 0.0, GLASS_EVENT_NULL, 0.0, 0u, 0u);
    }

    let sn = glass_snell_fresnel(oh, eta_o, eta_i);
    if sn.is_tir != 0u || xi3.z < sn.fresnel {
        let wi = reflect(-wo, h);
        let ih = dot(wi, h);
        if !(wi.z > 0.0) || !(ih > 0.0) {
            return GlassBsdfSample(vec3f(0.0), 0.0, GLASS_EVENT_NULL, 0.0, sn.is_tir, 0u);
        }
        let weight = glass_g2_over_g1(wo, wi, a);
        let q = glass_vndf_q(wo, h, a);
        let prob = (sn.fresnel * q) / (4.0 * oh);
        return GlassBsdfSample(wi, weight, GLASS_EVENT_ROUGH_REFLECT, prob, sn.is_tir, 0u);
    }

    let rho = eta_o / eta_i;
    var wi = -rho * wo + (rho * oh - sn.cos_t) * h;
    let len2 = dot(wi, wi);
    if abs(len2 - 1.0) > 1e-4 && len2 > 1e-12 {
        wi *= inverseSqrt(len2);
    }
    let ih = dot(wi, h);
    if !(wi.z < 0.0) || !(ih < 0.0) {
        return GlassBsdfSample(vec3f(0.0), 0.0, GLASS_EVENT_NULL, 0.0, 0u, 0u);
    }
    let s_rad = select(1.0, rho * rho, transport == GLASS_TRANSPORT_RADIANCE);
    let weight = s_rad * glass_g2_over_g1(wo, wi, a);
    let b = eta_o * wo + eta_i * wi;
    let b2 = dot(b, b);
    let q = glass_vndf_q(wo, h, a);
    let jac = (eta_i * eta_i * abs(ih)) / max(b2, 1e-12);
    let prob = (1.0 - sn.fresnel) * q * jac;
    return GlassBsdfSample(wi, weight, GLASS_EVENT_ROUGH_TRANSMIT, prob, 0u, 0u);
}

// -----------------------------------------------------------------------------
// Binding-Free Fast Raster Screen-Space Refraction Helpers
// -----------------------------------------------------------------------------

// Project local exit point P + wt * d_eff into screen UV + positive exit depth.
// Returns vec4f(uv.x, uv.y, exit_dist_m, valid_flag). Rejects w <= 0 & offscreen.
fn glass_screen_project_exit(
    p_world: vec3f,
    n_world: vec3f,
    wt: vec3f,
    thickness_m: f32,
    view_proj: mat4x4f,
    eye_world: vec3f,
    forward_axis: vec3f
) -> vec4f {
    let d_eff = max(thickness_m, 0.0) / max(abs(dot(n_world, wt)), 0.25);
    let p_exit = p_world + wt * d_eff;
    let clip = view_proj * vec4f(p_exit, 1.0);
    if !(clip.w > 1e-5) {
        return vec4f(0.0, 0.0, 0.0, 0.0);
    }
    let ndc = clip.xyz / clip.w;
    let uv = vec2f(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    let inside = all(uv >= vec2f(0.0)) && all(uv <= vec2f(1.0));
    let exit_z = dot(p_exit - eye_world, forward_axis);
    if !inside || !(exit_z > 0.0) {
        return vec4f(uv, exit_z, 0.0);
    }
    return vec4f(uv, exit_z, 1.0);
}

// Per-tap strict anti-leak guard: requires sample_z strictly behind exit_z + bias.
// Set max_thickness_m <= 0 to disable far-thickness rejection (e.g. windows/canopies).
fn glass_screen_validate_tap(
    uv: vec2f,
    exit_z: f32,
    sample_z: f32,
    max_thickness_m: f32,
    bias_rel: f32,
    border_fade: f32
) -> f32 {
    if !(exit_z > 0.0) || !(sample_z > 0.0) {
        return 0.0;
    }
    let edge_d = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    if !(edge_d > 0.0) {
        return 0.0;
    }
    let bias = max(1e-3, max(bias_rel, 0.0) * exit_z);
    if sample_z <= exit_z + bias {
        return 0.0;
    }
    if max_thickness_m > 0.0 && (sample_z - exit_z) > max_thickness_m {
        return 0.0;
    }
    return smoothstep(0.0, max(border_fade, 1e-4), edge_d);
}

// Composite refracted background with fallback environment (caller owns texture loads).
fn glass_screen_composite(
    bg_color: vec3f,
    bg_weight: f32,
    env_fallback: vec3f,
    refl_color: vec3f,
    slab: GlassSlabRt
) -> GlassScreenResult {
    let w = clamp(bg_weight, 0.0, 1.0);
    let f = slab.reflectance;
    let t = slab.transmittance;
    let through = mix(max(env_fallback, vec3f(0.0)), max(bg_color, vec3f(0.0)), w);
    let col = f * max(refl_color, vec3f(0.0)) + t * through;
    return GlassScreenResult(col, w, f, 1.0 - w);
}
