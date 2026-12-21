// SPDX-License-Identifier: Apache-2.0
// Pass 1 of `pigment_present`: sky composite + ACES -> display-encoded sRGB plate (`PigmentPlate`).
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct PigPrepVert {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
}

@vertex
fn vs_pigment_prep(@builtin(vertex_index) vid: u32) -> PigPrepVert {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pos[vid];
    return PigPrepVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn pig_prep_aces(x: vec3f) -> vec3f {
    return clamp((x * (2.51 * x + 0.03)) / max(x * (2.43 * x + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
}

fn pig_prep_lin_to_srgb(c: vec3f) -> vec3f {
    let x = max(c, vec3f(0.0));
    return select(1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055, 12.92 * x, x <= vec3f(0.0031308));
}

@fragment
fn fs_pigment_prep(in: PigPrepVert) -> @location(0) vec4<f32> {
    let dims_u = textureDimensions(hdr_tex);
    let dims = vec2i(i32(dims_u.x), i32(dims_u.y));
    let px = clamp(vec2i(in.clip.xy), vec2i(0), dims - vec2i(1));
    let vis = textureLoad(vis_tex, px, 0).x;

    if {{AOV_MODE}}u == 1u {
        if vis == 0xffffffffu { return vec4f(0.0, 0.0, 0.0, 1.0); }
        return vec4f(saturate(textureLoad(hdr_tex, px, 0).rgb), 1.0);
    }

    var hdr = max(textureLoad(hdr_tex, px, 0).rgb, vec3f(0.0));
    if vis == 0xffffffffu {
        let ndc = vec2f(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
        let world_h = frame.inv_view_proj * vec4f(ndc, 1.0, 1.0);
        let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - frame.eye.xyz);
        let sun = normalize(frame.sun.xyz);
        hdr = max({{SKY}}(rd, sun), vec3f(0.0));
    }
    return vec4f(pig_prep_lin_to_srgb(pig_prep_aces(hdr * max(f32({{EXPOSURE}}), 0.01))), 1.0);
}
