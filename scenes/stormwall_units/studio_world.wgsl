// SPDX-License-Identifier: Apache-2.0
// The unit sheet's studio: a neutral grey floor and cyclorama, with a soft
// contact shadow under each soldier. The frame's first writer of CrowdHdr and
// CrowdDepth. {{SHADOWS}}() is 0 for the capture script's measuring plates.
{{ROWS}}
{{FIELD}}
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;

const STUDIO_FLOOR: vec3f = vec3f(0.075);

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}

struct StudioFrag { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }
@fragment fn studio(@builtin(position) px: vec4f) -> StudioFrag {
    let V = crowd_view();
    let rd = normalize(crowd_ray_ndc(V, crowd_ndc(px.xy)));
    if rd.y > -1e-4 {
        let wall = CrowdSurface(V.eye + rd, vec3f(0, 1, 0), -rd, STUDIO_FLOOR, 0.9, 0.0, vec3f(0), 1.0, 0.0, 1.0, 0u);
        return StudioFrag(vec4f(crowd_lit(wall), 1.0), 0.9999999);
    }
    let p = V.eye - rd * (V.eye.y / rd.y);
    // A soft blob under each soldier, nudged away from the key light.
    var shade = 1.0;
    let away = -normalize(STUDIO_KEY.xz);
    for (var i = 0u; i < arrayLength(&AgentsB); i++) {
        let c = AgentsB[i].pos_yaw.xz + 0.25 * away;
        shade *= 1.0 - 0.45 * {{SHADOWS}}() * exp(-dot(p.xz - c, p.xz - c) / 0.2);
    }
    let floor = CrowdSurface(p, vec3f(0, 1, 0), -rd, STUDIO_FLOOR, 0.9, 0.0, vec3f(0), 1.0, 0.0, 1.0, 0u);
    return StudioFrag(vec4f(crowd_lit(floor) * shade, 1.0), min(crowd_depth(V, dot(p - V.eye, V.fwd)), 0.9999998));
}
