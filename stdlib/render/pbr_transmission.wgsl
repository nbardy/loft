// Rough screen-space transmission (KHR_materials_transmission + roughness) over the linear-light
// Rgba16Float Dual-Kawase pyramid that extras/loft-postfx `TransmissionPyramid` records from the
// opaque color. Mip 0 is the sharp linear copy; mip l >= 1 approximates a Gaussian of
// sigma_l ~= sigma1 * 2^(l - 1) screen px (`TransmissionPyramid::level_sigma_px` has the model).
//
// This file is a helper library: pbr_glass_forward.wgsl is unchanged and keeps its bind groups.
// A glass shader that wants rough transmission forks fs_glass, appends this file, and adds two
// bindings after the existing group-3 pair (SceneDepth = 0, OpaqueColor = 1):
//   @group(3) @binding(2) var TransmissionColor: texture_2d<f32>;   // TransmissionPyramid::view()
//   @group(3) @binding(3) var TransmissionSampler: sampler;         // TransmissionPyramid::sampler()
// and replaces `textureLoad(OpaqueColor, pixel, 0).rgb` in the transmitted term with
//   let behind = max(view_depth(background) - view_depth(glass), 0.0);
//   let sigma = transmission_sigma_px(r, 1.52, behind, view_depth(background), px_per_m);
//   sample_rough_transmission(TransmissionColor, TransmissionSampler, uv, sigma, sigma1_px)
// where `px_per_m = 0.5 * viewport_height_px * proj[1][1]` and `sigma1_px` is
// `TransmissionPyramid::level_sigma_px(1)` passed through a uniform.

// Screen-space Gaussian sigma (px) of the background seen through a rough dielectric.
// Small-angle microfacet refraction (Walter et al. 2007): a facet tilted by theta deviates the
// transmitted ray by ~theta * (1 - 1/ior), and GGX facet tilts have spread ~alpha = roughness^2.
// The lateral spread at the background plane `behind_m` past the glass is then projected at the
// background's view depth.
fn transmission_sigma_px(perceptual_roughness: f32, ior: f32, behind_m: f32, background_depth_m: f32,
                         px_per_m: f32) -> f32 {
    let alpha = perceptual_roughness * perceptual_roughness;
    let theta = alpha * (1.0 - 1.0 / max(ior, 1.0));
    return theta * max(behind_m, 0.0) * px_per_m / max(background_depth_m, 1e-3);
}

// Continuous pyramid LOD for a requested sigma: linear 0..1 between the sharp copy and level 1,
// then log2 because each deeper level doubles sigma.
fn transmission_lod(sigma_px: f32, sigma1_px: f32, levels: u32) -> f32 {
    let s1 = max(sigma1_px, 1e-3);
    let lod = select(1.0 + log2(max(sigma_px, 1e-6) / s1), sigma_px / s1, sigma_px < s1);
    return clamp(lod, 0.0, f32(max(levels, 1u) - 1u));
}

// Explicit LOD keeps the helper legal after fs_glass's manual depth `discard`.
fn sample_rough_transmission(pyramid: texture_2d<f32>, samp: sampler, uv: vec2<f32>, sigma_px: f32,
                             sigma1_px: f32) -> vec3<f32> {
    let lod = transmission_lod(sigma_px, sigma1_px, textureNumLevels(pyramid));
    return textureSampleLevel(pyramid, samp, uv, lod).rgb;
}
