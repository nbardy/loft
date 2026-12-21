// SPDX-License-Identifier: Apache-2.0
// Pure WGSL include fragment for the display-chain Jacobian ||J_D(L)||.
// Zero @group/@binding declarations and zero extra buffers or textures.
// Bounds per-pixel display sensitivity across exposure, Narkowicz ACES,
// sRGB OETF, and approximate print-curve shadow-lift / S-curve slope so
// adaptive sampling and denoising operate in display-JND units.

// Exact closed-form derivative of Narkowicz ACES tone mapping.
fn lut_jac_aces_deriv(c: vec3f) -> vec3f {
    let cc = max(c, vec3f(0.0));
    let num = 1.4080 * cc * cc + 0.7028 * cc + 0.0042;
    let den = 2.43 * cc * cc + 0.59 * cc + 0.14;
    return num / max(den * den, vec3f(1e-8));
}

// Exact derivative of the piecewise sRGB OETF.
fn lut_jac_srgb_oetf_deriv(t: vec3f) -> vec3f {
    return select(
        vec3f(12.92),
        (1.055 / 2.4) * pow(max(t, vec3f(1e-6)), vec3f(-1.4 / 2.4)),
        t >= vec3f(0.0031308)
    );
}

// Conservative mip-pyramid bleed floor so bright emitters never prematurely
// freeze while feeding glare into dark neighbors.
fn lut_jac_glare_bleed_floor(lin_rgb: vec3f, exposure: f32) -> f32 {
    let max_c = max(max(lin_rgb.r, lin_rgb.g), max(lin_rgb.b, 0.0));
    return 0.0032 * max(exposure, 0.0) * 1.67 * smoothstep(0.5, 4.0, max_c);
}

// Combined chain-rule scalar Jacobian ||J_D(L)|| across exposure (e * 0.881),
// T_ACES', OETF', and approximate print-curve shadow-lift / S-curve slope from
// lut_ctrl (x = lutStrength, y = toeLift), floored by lut_jac_glare_bleed_floor.
fn lut_jac_display_norm(lin_rgb: vec3f, exposure: f32, lut_ctrl: vec4f) -> f32 {
    let e_eff = max(exposure, 0.0) * 0.881;
    let c = max(lin_rgb, vec3f(0.0)) * e_eff;
    let t = saturate((c * (2.51 * c + 0.03)) / max(c * (2.43 * c + 0.59) + 0.14, vec3f(1e-8)));
    let d_aces = lut_jac_aces_deriv(c);
    let d_oetf = lut_jac_srgb_oetf_deriv(t);

    let lut_strength = saturate(lut_ctrl.x);
    let toe_lift = max(lut_ctrl.y, 0.0);
    let mid_bell = 4.0 * t * (vec3f(1.0) - t);
    let print_slope = vec3f(1.0) + vec3f(0.45) * mid_bell + vec3f(3.0 * toe_lift) * exp(-6.0 * t);
    let lut_slope = mix(vec3f(1.0), print_slope, lut_strength);

    let j_diag = e_eff * d_aces * d_oetf * lut_slope;
    let j_norm = max(j_diag.r, max(j_diag.g, j_diag.b));
    return max(j_norm, lut_jac_glare_bleed_floor(lin_rgb, exposure));
}
