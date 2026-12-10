// SPDX-License-Identifier: Apache-2.0
// The display curve over CrowdHdr.
@group(1) @binding(0) var CrowdHdr: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}
@fragment fn present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f({{FILM}}(textureLoad(CrowdHdr, vec2i(px.xy), 0).rgb), 1.0);
}
