// SPDX-License-Identifier: Apache-2.0
// Loft lookup for the MaterialX / Filament DFG integral in dfg_lut.loft.
// Bind the imported DfgLut as texture_2d<f32> in any render or compute pass.
// RGB = coefficients of F0, F90, and white Charlie directional albedo.
// Manual bilinear filtering also works in compute passes without a sampler.
fn dfg_lookup(lut: texture_2d<f32>, nv: f32, roughness: f32) -> vec3f {
    let last = vec2i(textureDimensions(lut)) - 1;
    let xy = saturate(vec2f(nv, roughness)) * vec2f(last);
    let lo = vec2i(floor(xy));
    let hi = min(lo + 1, last);
    let w = fract(xy);
    return mix(mix(textureLoad(lut, lo, 0).rgb, textureLoad(lut, vec2i(hi.x, lo.y), 0).rgb, w.x),
               mix(textureLoad(lut, vec2i(lo.x, hi.y), 0).rgb, textureLoad(lut, hi, 0).rgb, w.x), w.y);
}
