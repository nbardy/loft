// SPDX-License-Identifier: Apache-2.0
// The close clash's air: the dusk mist over the opaque frame, rain, and a soft
// vignette. Scene-linear HDR out to ColorHdr, which crowd_fx then lights with
// torch halos and sparks before the bloom.
{{ROWS}}
{{FIELD}}

@group(1) @binding(0) var CrowdHdr: texture_2d<f32>;
@group(1) @binding(1) var CrowdDepth: texture_depth_2d;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}

// Falling streaks in three parallax layers, leaning with the wind.
fn cs_rain(px: vec2f, t: f32) -> f32 {
    let uv = (px - 0.5 * vec2f(frame.size.xy)) / f32(frame.size.y);
    let across = uv.x - 0.18 * uv.y;
    var sum = 0.0;
    for (var i = 0u; i < 3u; i++) {
        let columns = array(30.0, 55.0, 95.0)[i];
        let h = crowd_hash(bitcast<u32>(i32(floor(across * columns))) + 977u * i);
        let a = crowd_unit(h);
        let b = crowd_unit(crowd_hash(h + 1u));
        let cycle = fract((uv.y + array(2.4, 1.8, 1.3)[i] * (0.8 + 0.4 * a) * t) * (0.9 + 0.6 * a) + 17.0 * a);
        let line = 1.0 - smoothstep(0.0, 0.07, abs(fract(across * columns) - 0.5 - 0.6 * (b - 0.5)));
        sum += line * (1.0 - smoothstep(0.0, 0.25, cycle)) * array(0.5, 0.3, 0.2)[i] * f32(b > 0.4);
    }
    return sum;
}

@fragment fn air(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let V = crowd_view();
    let t = crowd_time();
    let ray = crowd_ray_ndc(V, crowd_ndc(px.xy));
    let rd = normalize(ray);
    let d = textureLoad(CrowdDepth, vec2i(px.xy), 0);
    let z = CROWD_NEAR * CROWD_FAR / (CROWD_FAR - d * (CROWD_FAR - CROWD_NEAR));
    let len = select(z * length(ray), 600.0, d > 0.99999);
    let trans = exp(-cs_fog_depth(V.eye, rd, len));
    var color = textureLoad(CrowdHdr, vec2i(px.xy), 0).rgb * trans + cs_sky_soft(vec3f(rd.x, 0.02, rd.z)) * (1.0 - trans);
    color += vec3f(0.09, 0.10, 0.12) * cs_rain(px.xy, t);
    let uv = px.xy / vec2f(frame.size.xy) - 0.5;
    return vec4f(color * (1.0 - 0.4 * dot(uv, uv)), 1.0);
}
