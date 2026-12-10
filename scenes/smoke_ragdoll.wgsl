// SPDX-License-Identifier: Apache-2.0
// Ground and presentation for smoke_ragdoll.loft.
{{VIEW}}
@group(1) @binding(0) var RagHdr: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}
struct GroundFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }
@fragment fn ground(@builtin(position) px: vec4f) -> GroundFrag {
    let V = smoke_view();
    let size = vec2f(frame.size.xy);
    let ndc = vec2f(px.x / size.x * 2.0 - 1.0, 1.0 - px.y / size.y * 2.0);
    let rd = normalize(V.fwd + V.right * (ndc.x * VIEW_TAN * size.x / size.y) + V.up * (ndc.y * VIEW_TAN));
    if rd.y > -1e-4 { return GroundFrag(vec4f(vec3f(0.16, 0.19, 0.26), 1.0), 0.9999999); }
    let p = VIEW_EYE - rd * (VIEW_EYE.y / rd.y);
    let tile = f32((i32(floor(p.x)) + i32(floor(p.z))) & 1);
    let lit = ragdoll_lit(p, vec3f(0, 1, 0), -rd, vec3f(0.20, 0.18, 0.15) * mix(0.8, 1.0, tile), 0.9, 0.0);
    let clip = ragdoll_clip(p);
    return GroundFrag(vec4f(lit, 1.0), min(clip.z / clip.w, 0.9999998));
}
@fragment fn present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f({{FILM}}(textureLoad(RagHdr, vec2i(px.xy), 0).rgb), 1.0);
}
