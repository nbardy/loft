// SPDX-License-Identifier: Apache-2.0
// Crystal Palace 2x2 SSAA AgX print pass reading SSRC-composited HallLit.
@group(1) @binding(0) var HallLit: texture_2d<f32>;

@vertex
fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

@fragment
fn print_color(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let dims = vec2i(textureDimensions(HallLit));
    let a = vec2i(p.xy) * 2;
    let gi_only = {{GI_ONLY_FN}}() > 0.5;
    var c = vec3f(0.0);
    for (var i = 0; i < 4; i++) {
        let q = clamp(a + vec2i(i % 2, i / 2), vec2i(0), dims - vec2i(1));
        let v = textureLoad(HallLit, q, 0);
        let sample_rgb = select(mix(vec3f(1.9, 2.21, 2.6), v.rgb, v.a), v.rgb, gi_only);
        c += sample_rgb * 0.25;
    }
    if gi_only {
        return vec4f({{DISPLAY}}(max(c, vec3f(0.0))), 1.0);
    }
    let uv = vec2f(a) / vec2f(dims) - 0.5;
    return vec4f({{DISPLAY}}(c * (1.21 - 0.97 * dot(uv, uv))), 1.0);
}
