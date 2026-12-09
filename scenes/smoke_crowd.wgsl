// SPDX-License-Identifier: Apache-2.0
// Ground and presentation for the crowd smoke scenes. `ground` is the frame's
// first writer of CrowdHdr and CrowdDepth. `present` applies the display curve.
{{ROWS}}
{{FIELD}}
@group(1) @binding(0) var CrowdHdr: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}
struct GroundFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }
@fragment fn ground(@builtin(position) px: vec4f) -> GroundFrag {
    let V = crowd_view();
    let rd = normalize(crowd_ray_ndc(V, crowd_ndc(px.xy)));
    if rd.y > -1e-4 {
        return GroundFrag(vec4f(mix(vec3f(0.30, 0.34, 0.42), vec3f(0.10, 0.14, 0.24), saturate(rd.y * 2.0)), 1.0), 0.9999999);
    }
    let p = V.eye - rd * (V.eye.y / rd.y);
    let tile = 0.5 + 0.5 * f32((i32(floor(p.x / 2.0)) + i32(floor(p.z / 2.0))) & 1);
    let s = CrowdSurface(p, vec3f(0, 1, 0), -rd, vec3f(0.16, 0.14, 0.11) * mix(0.8, 1.0, tile), 0.9, 0.0, vec3f(0), 1.0, 0.0, 1.0, 0u);
    return GroundFrag(vec4f(crowd_lit(s), 1.0), min(crowd_depth(V, dot(p - V.eye, V.fwd)), 0.9999998));
}
@fragment fn present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f({{FILM}}(textureLoad(CrowdHdr, vec2i(px.xy), 0).rgb), 1.0);
}
