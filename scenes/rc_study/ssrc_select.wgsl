// SPDX-License-Identifier: Apache-2.0
// Helper passes for matched multi-mode GI A/B selection without altering stdlib/gtao_gi.

@group(1) @binding(0) var hdr_tex: texture_2d<f32>;
@group(1) @binding(1) var DirectHdr: texture_2d<f32>;
@group(1) @binding(2) var GtaoResult: texture_2d<f32>;
@group(1) @binding(3) var SsrcOut: texture_2d<f32>;
@group(1) @binding(4) var SsrcGi: texture_2d<f32>;

@vertex
fn vs_sel(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(p[i], 0.0, 1.0);
}

@fragment
fn fs_copy_hdr(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let px = clamp(vec2i(pos.xy), vec2i(0), vec2i(textureDimensions(hdr_tex)) - vec2i(1));
    return textureLoad(hdr_tex, px, 0);
}

@fragment
fn fs_restore_direct(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let px = clamp(vec2i(pos.xy), vec2i(0), vec2i(textureDimensions(DirectHdr)) - vec2i(1));
    return textureLoad(DirectHdr, px, 0);
}

@fragment
fn fs_select_mode(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let px = clamp(vec2i(pos.xy), vec2i(0), vec2i(textureDimensions(DirectHdr)) - vec2i(1));
    let m = {{MODE_FN}}();
    if m < 0.5 { return textureLoad(DirectHdr, px, 0); }
    if m < 1.5 { return textureLoad(GtaoResult, px, 0); }
    if m < 2.5 { return textureLoad(SsrcOut, px, 0); }
    return vec4f(textureLoad(SsrcGi, px, 0).rgb, 1.0);
}
