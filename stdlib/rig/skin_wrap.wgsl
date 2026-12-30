// SPDX-License-Identifier: Apache-2.0
//@import "gnm_landmarks.wgsl"
// Reusable binding-free GPU Skin Wrap library (Dropsit "GNM to any creature" architecture).
//
// Decouples the GNM Head v4 facial animation driver (~4.4k-quad Skin Mask) from any
// high-resolution creature sculpt or Continuum Shape mesh.
//
// Compact 32-byte per-vertex bind record (`SkinWrapBind`, stride = 32 B, zero padding):
//   bytes  0..3 : tri_idx         (u32)  Skin Mask triangle index
//   bytes  4..7 : bary_u          (f32)  barycentric weight of triangle vertex B
//   bytes  8..11: bary_v          (f32)  barycentric weight of triangle vertex C (w = 1 - u - v for A)
//   bytes 12..15: h_mm            (f32)  signed normal relief above rest Skin Mask triangle (mm)
//   bytes 16..19: tangent_twist   (f32)  local tangent-frame twist angle (radians)
//   bytes 20..23: mask_weight     (f32)  smooth facial mask weight in [0, 1] (0 = rigid skull/horns)
//   bytes 24..27: region_id       (u32)  anatomical region ID 0..7 (see gnm_landmarks.wgsl)
//   bytes 28..31: rest_normal_oct (u32)  snorm16x2 octahedral rest normal in local rest triangle frame
//
// Guarantees:
//   (a) Bit-exact 0.000 mm neutral-pose drift via delta-form polar tangent-frame wrap,
//       exact rigid-body equivariance, and exact signed normal relief preservation.
//   (b) Closed-form 2x2 surface deformation gradient F -> principal stretches (sigma_max, sigma_min),
//       area Jacobian, compression (wrinkles), stretch (clay cracking), anisotropy, and compression axis.
//   (c) Neutral-scowl subtraction (neutral-preserving projection anti-double-scowl OR direct baseline)
//       and 8-region per-region anatomical gain controls.

const SKIN_WRAP_BIND_BYTES: u32 = 32u;
const SKIN_WRAP_EPS: f32 = 1e-8;
const SKIN_WRAP_SCOWL_MODE_PROJECT: u32 = 0u;
const SKIN_WRAP_SCOWL_MODE_DIRECT: u32 = 1u;

struct SkinWrapBind {
    tri_idx: u32,
    bary_u: f32,
    bary_v: f32,
    h_mm: f32,
    tangent_twist: f32,
    mask_weight: f32,
    region_id: u32,
    rest_normal_oct: u32,
}

struct SkinWrapFrame {
    t: vec3f,
    b: vec3f,
    n: vec3f,
    e1_len: f32,
    e2_t: f32,
    e2_b: f32,
}

struct SkinWrapStrain {
    sigma_max: f32,
    sigma_min: f32,
    area_ratio: f32,
    compression: f32,
    stretch: f32,
    signed_strain: f32,
    anisotropy: f32,
    polar_twist_rad: f32,
    compress_dir: vec3f,
}

struct SkinWrapRegionGains {
    // 0: forehead_brow, 1: orbital, 2: nose, 3: cheek_malar
    gains_0_3: vec4f,
    // 4: upper_lip, 5: lower_lip, 6: jaw_chin, 7: rigid_shell
    gains_4_7: vec4f,
}

struct SkinWrapScowlParams {
    // 0.0 = off, 1.0 = full neutral-scowl subtraction.
    scowl_subtract: f32,
    // SKIN_WRAP_SCOWL_MODE_PROJECT (0) preserves exact 0.000 mm neutral while removing
    // redundant positive projection onto baked scowl; DIRECT (1) subtracts baseline linearly.
    baseline_mode: u32,
    // Safety clamp on per-vertex expression displacement magnitude (mm); <= 0 disables clamp.
    max_delta_mm: f32,
    // Multiplier for expression-coupled polar tangent twist transfer (default 1.0).
    twist_gain: f32,
}

struct SkinWrapResult {
    pos_mm: vec3f,
    normal: vec3f,
    tangent: vec3f,
    relief_mm: f32,
    strain: SkinWrapStrain,
}

fn sw_safe_unit(v: vec3f, fallback: vec3f) -> vec3f {
    let l2 = dot(v, v);
    return select(fallback, v * inverseSqrt(max(l2, 1e-16)), l2 > 1e-16);
}

// Unpack a 32-byte bind record from two vec4u words (matches SkinWrapBind.bin layout).
fn skin_wrap_unpack_bind(word0: vec4u, word1: vec4u) -> SkinWrapBind {
    return SkinWrapBind(
        word0.x,
        bitcast<f32>(word0.y),
        bitcast<f32>(word0.z),
        bitcast<f32>(word0.w),
        bitcast<f32>(word1.x),
        bitcast<f32>(word1.y),
        word1.z,
        word1.w
    );
}

fn skin_wrap_pack_bind_w0(bind: SkinWrapBind) -> vec4u {
    return vec4u(
        bind.tri_idx,
        bitcast<u32>(bind.bary_u),
        bitcast<u32>(bind.bary_v),
        bitcast<u32>(bind.h_mm)
    );
}

fn skin_wrap_pack_bind_w1(bind: SkinWrapBind) -> vec4u {
    return vec4u(
        bitcast<u32>(bind.tangent_twist),
        bitcast<u32>(bind.mask_weight),
        bind.region_id,
        bind.rest_normal_oct
    );
}

// Octahedral snorm16x2 encoding for unit local-space sculpt normals.
fn skin_wrap_oct_encode(n_in: vec3f) -> u32 {
    let n = sw_safe_unit(n_in, vec3f(0.0, 0.0, 1.0));
    let denom = abs(n.x) + abs(n.y) + abs(n.z);
    var p = n.xy / max(denom, SKIN_WRAP_EPS);
    if n.z < 0.0 {
        let sx = select(-1.0, 1.0, p.x >= 0.0);
        let sy = select(-1.0, 1.0, p.y >= 0.0);
        p = vec2f((1.0 - abs(p.y)) * sx, (1.0 - abs(p.x)) * sy);
    }
    return pack2x16snorm(clamp(p, vec2f(-1.0), vec2f(1.0)));
}

fn skin_wrap_oct_decode(packed: u32) -> vec3f {
    let p = unpack2x16snorm(packed);
    var n = vec3f(p.x, p.y, 1.0 - abs(p.x) - abs(p.y));
    if n.z < 0.0 {
        let sx = select(-1.0, 1.0, n.x >= 0.0);
        let sy = select(-1.0, 1.0, n.y >= 0.0);
        n = vec3f((1.0 - abs(p.y)) * sx, (1.0 - abs(p.x)) * sy, n.z);
    }
    return sw_safe_unit(n, vec3f(0.0, 0.0, 1.0));
}

// Canonical right-handed orthonormal frame of triangle (a, b, c) plus 2D edge coordinates.
fn skin_wrap_tri_frame(a: vec3f, b: vec3f, c: vec3f) -> SkinWrapFrame {
    let e1 = b - a;
    let e2 = c - a;
    let e1_len = length(e1);
    let t = sw_safe_unit(e1, vec3f(1.0, 0.0, 0.0));
    let cross_e = cross(e1, e2);
    let n = sw_safe_unit(cross_e, vec3f(0.0, 0.0, 1.0));
    let bn = sw_safe_unit(cross(n, t), vec3f(0.0, 1.0, 0.0));
    let e2_t = dot(e2, t);
    let e2_b = dot(e2, bn);
    return SkinWrapFrame(t, bn, n, max(e1_len, SKIN_WRAP_EPS), e2_t, e2_b);
}

// Rotate an orthonormal tangent pair (t, b) around n by angle theta (radians).
fn skin_wrap_rotate_tb_t(t: vec3f, b: vec3f, theta: f32) -> vec3f {
    return cos(theta) * t + sin(theta) * b;
}

fn skin_wrap_rotate_tb_b(t: vec3f, b: vec3f, theta: f32) -> vec3f {
    return -sin(theta) * t + cos(theta) * b;
}

// Closed-form 2x2 surface deformation gradient F, principal stretches, and compression axis
// comparing a rest Skin Mask triangle against its posed counterpart.
fn skin_wrap_eval_strain_frames(fr: SkinWrapFrame, fp: SkinWrapFrame) -> SkinWrapStrain {
    let q0 = select(fr.e2_b, SKIN_WRAP_EPS, abs(fr.e2_b) < SKIN_WRAP_EPS);
    // Upper-triangular 2x2 deformation gradient F = [[f00, f01], [0, f11]]:
    // maps rest local 2D coords (t_r, b_r) -> posed local 2D coords (t_p, b_p).
    let f00 = fp.e1_len / fr.e1_len;
    let f11 = fp.e2_b / q0;
    let f01 = (fp.e2_t * fr.e1_len - fp.e1_len * fr.e2_t) / (fr.e1_len * q0);

    // Exact singular values of F from tr(F^T F) and det(F).
    let tr_c = f00 * f00 + f01 * f01 + f11 * f11;
    let det_f = f00 * f11;
    let s_plus = sqrt(max(0.0, tr_c + 2.0 * abs(det_f)));
    let s_minus = sqrt(max(0.0, tr_c - 2.0 * abs(det_f)));
    let sigma_max = 0.5 * (s_plus + s_minus);
    let sigma_min = 0.5 * (s_plus - s_minus);

    // Polar rotation angle theta in F = R(theta) * S removing edge-1 shear bias.
    let polar_twist = atan2(-f01, max(f00 + f11, SKIN_WRAP_EPS));

    // Left Cauchy-Green tensor B = F * F^T = [[b00, b01], [b01, b11]] in posed (t_p, b_p) basis.
    // Its minor eigenvector is the posed world-space direction of maximum compression!
    let b00 = f00 * f00 + f01 * f01;
    let b01 = f01 * f11;
    let b11 = f11 * f11;
    let diff_b = b00 - b11;
    let has_aniso = (4.0 * b01 * b01 + diff_b * diff_b) > 1e-12;
    let ang_max = select(0.0, 0.5 * atan2(2.0 * b01, diff_b), has_aniso);
    let ang_min = ang_max + 1.57079632679;
    let compress_dir = sw_safe_unit(cos(ang_min) * fp.t + sin(ang_min) * fp.b, fp.t);

    let area_ratio = max(abs(det_f), 1e-4);
    let compression = max(0.0, 1.0 - sigma_min);
    let stretch = max(0.0, sigma_max - 1.0);
    let signed_strain = 0.5 * log(area_ratio);
    let anisotropy = max(0.0, sigma_max - sigma_min);

    return SkinWrapStrain(
        sigma_max,
        sigma_min,
        area_ratio,
        compression,
        stretch,
        signed_strain,
        anisotropy,
        polar_twist,
        compress_dir
    );
}

fn skin_wrap_eval_strain(
    a_rest: vec3f, b_rest: vec3f, c_rest: vec3f,
    a_posed: vec3f, b_posed: vec3f, c_posed: vec3f
) -> SkinWrapStrain {
    let fr = skin_wrap_tri_frame(a_rest, b_rest, c_rest);
    let fp = skin_wrap_tri_frame(a_posed, b_posed, c_posed);
    return skin_wrap_eval_strain_frames(fr, fp);
}

// Smooth [0, 1] dynamic wrinkle activator driven by skin compression.
fn skin_wrap_wrinkle_drive(strain: SkinWrapStrain, gain: f32) -> f32 {
    return saturate(smoothstep(0.015, 0.24, strain.compression * max(gain, 0.0)));
}

// Smooth [0, 1] war-paint / dry-clay crack activator driven by surface stretch & shear.
fn skin_wrap_clay_crack_drive(strain: SkinWrapStrain, threshold: f32, gain: f32) -> f32 {
    let metric = (strain.stretch + 0.45 * strain.anisotropy) * max(gain, 0.0);
    return saturate(smoothstep(threshold, threshold + 0.22, metric));
}

// Per-region anatomical gain presets and lookup.
fn skin_wrap_default_gains() -> SkinWrapRegionGains {
    return SkinWrapRegionGains(
        vec4f(1.0, 1.0, 1.0, 1.0),
        vec4f(1.0, 1.0, 1.0, 0.0)
    );
}

// Preset for baked-scowl Orc / Uruk-hai sculpts (dampens brow/nose double-tension, keeps lips/jaw active).
fn skin_wrap_uruk_gains() -> SkinWrapRegionGains {
    return SkinWrapRegionGains(
        vec4f(0.60, 0.85, 0.72, 0.95),
        vec4f(1.15, 1.15, 1.10, 0.0)
    );
}

// Preset for non-human muzzled/horned creatures (soft orbital guard, boosted muzzle/lips, rigid horns).
fn skin_wrap_creature_gains(muzzle_gain: f32, orbital_gain: f32) -> SkinWrapRegionGains {
    return SkinWrapRegionGains(
        vec4f(0.85, orbital_gain, muzzle_gain, 0.95),
        vec4f(muzzle_gain, muzzle_gain, 1.0, 0.0)
    );
}

fn skin_wrap_region_gain(gains: SkinWrapRegionGains, region_id: u32) -> f32 {
    switch region_id {
        case 0u: { return gains.gains_0_3.x; }
        case 1u: { return gains.gains_0_3.y; }
        case 2u: { return gains.gains_0_3.z; }
        case 3u: { return gains.gains_0_3.w; }
        case 4u: { return gains.gains_4_7.x; }
        case 5u: { return gains.gains_4_7.y; }
        case 6u: { return gains.gains_4_7.z; }
        default: { return gains.gains_4_7.w; }
    }
}

fn skin_wrap_default_scowl_params() -> SkinWrapScowlParams {
    return SkinWrapScowlParams(0.0, SKIN_WRAP_SCOWL_MODE_PROJECT, 0.0, 1.0);
}

// Neutral-scowl subtraction on a Skin Mask vertex delta.
//   PROJECT mode: strips only the positive projection of `delta_live` onto `delta_scowl`
//                 (clamped to [0, 1]), so `delta_live == 0` stays bit-exact 0.000 mm
//                 while same-direction scowl avoids double-creasing and opposite
//                 expressions (e.g. surprise brow lift) pass through unattenuated.
//   DIRECT mode:  linearly subtracts `scowl_subtract * delta_scowl` (neutralize-then-relayer).
fn skin_wrap_neutralize_delta(
    delta_live: vec3f,
    delta_scowl: vec3f,
    scowl_subtract: f32,
    baseline_mode: u32
) -> vec3f {
    let alpha = saturate(scowl_subtract);
    if alpha <= 0.0 {
        return delta_live;
    }
    if baseline_mode == SKIN_WRAP_SCOWL_MODE_DIRECT {
        return delta_live - alpha * delta_scowl;
    }
    let scowl_len2 = dot(delta_scowl, delta_scowl);
    if scowl_len2 <= 1e-10 {
        return delta_live;
    }
    let proj = clamp(dot(delta_live, delta_scowl) / scowl_len2, 0.0, 1.0);
    return delta_live - (alpha * proj) * delta_scowl;
}

// Compute effective driven Skin Mask vertex position with scowl subtraction, gain, and optional clamp.
fn skin_wrap_drive_vertex(
    rest_v: vec3f,
    posed_v: vec3f,
    scowl_v: vec3f,
    gain: f32,
    params: SkinWrapScowlParams
) -> vec3f {
    let delta_live = posed_v - rest_v;
    let delta_scowl = scowl_v - rest_v;
    var delta = skin_wrap_neutralize_delta(
        delta_live,
        delta_scowl,
        params.scowl_subtract,
        params.baseline_mode
    ) * gain;
    if params.max_delta_mm > 0.0 {
        let mag = length(delta);
        if mag > params.max_delta_mm {
            delta *= params.max_delta_mm / mag;
        }
    }
    return rest_v + delta;
}

// Core tangent-frame GPU Skin Wrap evaluation (exact 0.000 mm neutral drift & rigid equivariance).
// Evaluates wrapped position, covariant+polar transported normal, twisted tangent, and strain tensor.
fn skin_wrap_eval_with_scowl(
    rest_pos_mm: vec3f,
    rest_normal: vec3f,
    bind: SkinWrapBind,
    a_rest: vec3f, b_rest: vec3f, c_rest: vec3f,
    a_posed: vec3f, b_posed: vec3f, c_posed: vec3f,
    a_scowl: vec3f, b_scowl: vec3f, c_scowl: vec3f,
    gains: SkinWrapRegionGains,
    params: SkinWrapScowlParams
) -> SkinWrapResult {
    let gain = skin_wrap_region_gain(gains, bind.region_id);
    let a_eff = skin_wrap_drive_vertex(a_rest, a_posed, a_scowl, gain, params);
    let b_eff = skin_wrap_drive_vertex(b_rest, b_posed, b_scowl, gain, params);
    let c_eff = skin_wrap_drive_vertex(c_rest, c_posed, c_scowl, gain, params);

    let fr = skin_wrap_tri_frame(a_rest, b_rest, c_rest);
    let fp = skin_wrap_tri_frame(a_eff, b_eff, c_eff);
    let strain = skin_wrap_eval_strain_frames(fr, fp);

    // Polar-decomposed posed tangent frame removes edge-1 shear rotation bias.
    let theta_polar = strain.polar_twist_rad * params.twist_gain;
    let t_p_polar = skin_wrap_rotate_tb_t(fp.t, fp.b, theta_polar);
    let b_p_polar = skin_wrap_rotate_tb_b(fp.t, fp.b, theta_polar);

    // Barycentric anchor on rest and posed Skin Mask triangles.
    let w = 1.0 - bind.bary_u - bind.bary_v;
    let q_rest = w * a_rest + bind.bary_u * b_rest + bind.bary_v * c_rest;
    let q_posed = w * a_eff + bind.bary_u * b_eff + bind.bary_v * c_eff;

    // Decompose full rest offset d_rest = rest_pos_mm - q_rest in rest frame (t_r, b_r, n_r).
    // For interior vertices d_t == d_b == 0 and d_n == bind.h_mm; for boundary/crease vertices
    // this preserves exact 3D relief and bit-exact 0.000 mm drift at rest.
    let d_rest = rest_pos_mm - q_rest;
    let d_t = dot(d_rest, fr.t);
    let d_b = dot(d_rest, fr.b);
    let d_n = dot(d_rest, fr.n);

    // Delta-form position update: identically vec3f(0.0) when a_eff==a_rest, b_eff==b_rest, c_eff==c_rest.
    let delta_q = q_posed - q_rest;
    let delta_r = d_t * (t_p_polar - fr.t) + d_b * (b_p_polar - fr.b) + d_n * (fp.n - fr.n);
    let wm = saturate(bind.mask_weight);
    let pos_mm = rest_pos_mm + wm * (delta_q + delta_r);

    // Normal transport: express rest_normal in rest frame, apply covariant surface cofactor
    // (clamped to keep extreme compression/stretch well-conditioned), blend by mask_weight.
    let n0 = sw_safe_unit(rest_normal, fr.n);
    let nt = dot(n0, fr.t);
    let nb = dot(n0, fr.b);
    let nn = dot(n0, fr.n);

    let q0 = select(fr.e2_b, SKIN_WRAP_EPS, abs(fr.e2_b) < SKIN_WRAP_EPS);
    let f00 = clamp(fp.e1_len / fr.e1_len, 0.25, 4.0);
    let f11 = clamp(fp.e2_b / q0, 0.25, 4.0);
    let f01 = clamp((fp.e2_t * fr.e1_len - fp.e1_len * fr.e2_t) / (fr.e1_len * q0), -2.5, 2.5);
    let cof_n = sw_safe_unit(
        (f11 * nt) * fp.t + (-f01 * nt + f00 * nb) * fp.b + (f00 * f11 * nn) * fp.n,
        fp.n
    );
    let normal = sw_safe_unit(mix(n0, cof_n, wm), n0);

    // Twisted sculpt tangent (continuous across arbitrary sculpt triangles using bind.tangent_twist).
    let t0 = skin_wrap_rotate_tb_t(fr.t, fr.b, bind.tangent_twist);
    let t1 = skin_wrap_rotate_tb_t(t_p_polar, b_p_polar, bind.tangent_twist);
    let tangent_raw = mix(t0, t1, wm);
    let tangent = sw_safe_unit(tangent_raw - normal * dot(tangent_raw, normal), t1);

    // Weighted strain for downstream shading (0 strain where mask_weight == 0).
    let s_out = SkinWrapStrain(
        mix(1.0, strain.sigma_max, wm),
        mix(1.0, strain.sigma_min, wm),
        mix(1.0, strain.area_ratio, wm),
        strain.compression * wm,
        strain.stretch * wm,
        strain.signed_strain * wm,
        strain.anisotropy * wm,
        strain.polar_twist_rad * wm,
        strain.compress_dir
    );

    return SkinWrapResult(pos_mm, normal, tangent, bind.h_mm, s_out);
}

// Convenience wrapper without scowl baseline (standard neutral-rest wrap with per-region gains).
fn skin_wrap_eval(
    rest_pos_mm: vec3f,
    rest_normal: vec3f,
    bind: SkinWrapBind,
    a_rest: vec3f, b_rest: vec3f, c_rest: vec3f,
    a_posed: vec3f, b_posed: vec3f, c_posed: vec3f,
    gains: SkinWrapRegionGains
) -> SkinWrapResult {
    return skin_wrap_eval_with_scowl(
        rest_pos_mm, rest_normal, bind,
        a_rest, b_rest, c_rest,
        a_posed, b_posed, c_posed,
        a_rest, b_rest, c_rest,
        gains, skin_wrap_default_scowl_params()
    );
}

// Standalone bind-only reconstruction (requires only SkinWrapBind + rest/posed Skin Mask triangles;
// decodes rest normal from `bind.rest_normal_oct` and relief from `bind.h_mm`).
fn skin_wrap_eval_from_bind(
    bind: SkinWrapBind,
    a_rest: vec3f, b_rest: vec3f, c_rest: vec3f,
    a_posed: vec3f, b_posed: vec3f, c_posed: vec3f,
    gains: SkinWrapRegionGains
) -> SkinWrapResult {
    let fr = skin_wrap_tri_frame(a_rest, b_rest, c_rest);
    let w = 1.0 - bind.bary_u - bind.bary_v;
    let q_rest = w * a_rest + bind.bary_u * b_rest + bind.bary_v * c_rest;
    let rest_pos_mm = q_rest + bind.h_mm * fr.n;
    let n_local = skin_wrap_oct_decode(bind.rest_normal_oct);
    let rest_normal = sw_safe_unit(n_local.x * fr.t + n_local.y * fr.b + n_local.z * fr.n, fr.n);
    return skin_wrap_eval(
        rest_pos_mm, rest_normal, bind,
        a_rest, b_rest, c_rest,
        a_posed, b_posed, c_posed,
        gains
    );
}

// Step 6 global rigid head motion restore: p_world = R * (p_local - pivot) + pivot + trans.
fn skin_wrap_apply_rigid(
    p_mm: vec3f,
    rot_row0: vec3f,
    rot_row1: vec3f,
    rot_row2: vec3f,
    trans_mm: vec3f,
    pivot_mm: vec3f
) -> vec3f {
    let q = p_mm - pivot_mm;
    return vec3f(dot(rot_row0, q), dot(rot_row1, q), dot(rot_row2, q)) + pivot_mm + trans_mm;
}

fn skin_wrap_rotate_dir(
    d: vec3f,
    rot_row0: vec3f,
    rot_row1: vec3f,
    rot_row2: vec3f
) -> vec3f {
    return sw_safe_unit(vec3f(dot(rot_row0, d), dot(rot_row1, d), dot(rot_row2, d)), d);
}
