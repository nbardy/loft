// SPDX-License-Identifier: Apache-2.0
// Pass 2 of `pigment_present`: optical pigment spill + contour-following brushstroke filter + subtle rag grain.
{{PIGMENT}}

@group(2) @binding(0) var PigmentPlate: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct PigVert {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
}

@vertex
fn vs_pigment(@builtin(vertex_index) vid: u32) -> PigVert {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pos[vid];
    return PigVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn pig_srgb_to_lin(c: vec3f) -> vec3f {
    let x = saturate(c);
    return select(pow((x + 0.055) / 1.055, vec3f(2.4)), x / 12.92, x <= vec3f(0.04045));
}

fn pig_hash(p: vec2u) -> f32 {
    var h = p.x * 0x9e3779b9u ^ p.y * 0x85ebca6bu;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    return f32(h >> 8u) / 16777216.0 - 0.5;
}

@fragment
fn fs_pigment_print(in: PigVert) -> @location(0) vec4<f32> {
    let dims_u = textureDimensions(PigmentPlate);
    let dims = vec2i(i32(dims_u.x), i32(dims_u.y));
    let px = clamp(vec2i(in.clip.xy), vec2i(0), dims - vec2i(1));
    let vis = textureLoad(vis_tex, px, 0).x;
    let centre = textureLoad(PigmentPlate, px, 0).rgb;

    if {{AOV_MODE}}u == 1u {
        if vis == 0xffffffffu { return vec4f(0.0, 0.0, 0.0, 1.0); }
        return vec4f(centre, 1.0);
    }

    // Reference sky callback in swapchain pass so raster schedule validation always sees it.
    let _sky_unused = {{SKY}}(vec3f(0.0, 1.0, 0.0), normalize(frame.sun.xyz));
    let r = max(f32({{RADIUS}}), 1.5);
    var c = centre;

    let spill_amt = max(f32({{SPILL}}), 0.0);
    if spill_amt > 1e-4 {
        c = saturate(c + spill_amt * pigment_spill(PigmentPlate, in.clip.xy, centre, max(3.5, r * 1.4)));
    }

    let stroke_amt = saturate(f32({{STROKE}}));
    if stroke_amt > 1e-4 {
        let h = vec2f(max(1.0, 0.65 * r), 0.0);
        let gx = pigment_read(PigmentPlate, in.clip.xy + h.xy) - pigment_read(PigmentPlate, in.clip.xy - h.xy);
        let gy = pigment_read(PigmentPlate, in.clip.xy + h.yx) - pigment_read(PigmentPlate, in.clip.xy - h.yx);
        let grad = vec2f(pigment_light(gx), pigment_light(gy));
        let tangent = vec2f(-grad.y, grad.x);
        let fallback = vec2f(0.92, 0.39);
        let along = normalize(tangent * sign(dot(tangent, fallback) + 1e-4) + 0.04 * fallback);
        let painted = pigment_stroke(PigmentPlate, in.clip.xy, along, r);
        c = mix(c, painted, stroke_amt);
    }

    let grain_amt = max(f32({{GRAIN}}), 0.0);
    if grain_amt > 1e-4 {
        let g = pig_hash(vec2u(in.clip.xy));
        let fibre = cos(in.clip.y * 1.9 + sin(in.clip.x * 0.047)) * 0.5;
        c = saturate(c + (g * 0.032 + fibre * 0.014) * grain_amt);
    }

    let vig = max(f32({{VIGNETTE}}), 0.0);
    if vig > 1e-4 {
        let ndc = in.uv * 2.0 - 1.0;
        let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
        c *= 1.0 - saturate(vig) * edge;
    }

    return vec4f(pig_srgb_to_lin(c) + _sky_unused * 0.0, 1.0);
}
