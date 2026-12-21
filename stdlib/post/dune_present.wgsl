// SPDX-License-Identifier: Apache-2.0
// Drop-in Greig Fraser / DNEG Dune 35mm film-out print presentation over ColorHdr + Vis64.
{{DUNE_FILM}}

@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct DuneVert {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
}

@vertex
fn vs_dune(@builtin(vertex_index) vid: u32) -> DuneVert {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pos[vid];
    return DuneVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn dune_aces(x: vec3f) -> vec3f {
    return clamp((x * (2.51 * x + 0.03)) / max(x * (2.43 * x + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
}

fn dune_lin_to_srgb(c: vec3f) -> vec3f {
    let x = max(c, vec3f(0.0));
    return select(1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055, 12.92 * x, x <= vec3f(0.0031308));
}

fn dune_srgb_to_lin(c: vec3f) -> vec3f {
    let x = saturate(c);
    return select(pow((x + 0.055) / 1.055, vec3f(2.4)), x / 12.92, x <= vec3f(0.04045));
}

fn dune_sample_hdr(px: vec2i, dims: vec2i) -> vec3f {
    return textureLoad(hdr_tex, clamp(px, vec2i(0), dims - vec2i(1)), 0).rgb;
}

@fragment
fn fs_dune(in: DuneVert) -> @location(0) vec4<f32> {
    let dims_u = textureDimensions(hdr_tex);
    let dims = vec2i(i32(dims_u.x), i32(dims_u.y));
    let px = clamp(vec2i(in.clip.xy), vec2i(0), dims - vec2i(1));
    let vis = textureLoad(vis_tex, px, 0).x;

    if {{AOV_MODE}}u == 1u {
        if vis == 0xffffffffu { return vec4f(0.0, 0.0, 0.0, 1.0); }
        return vec4f(saturate(dune_sample_hdr(px, dims)), 1.0);
    }

    var hdr = max(dune_sample_hdr(px, dims), vec3f(0.0));
    // An analytic scene can write its ground and atmosphere to HDR while
    // keeping the miss ID for picking. Respect that color when requested.
    if vis == 0xffffffffu && {{PRESERVE_BACKGROUND}}u == 0u {
        let ndc = vec2f(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
        let world_h = frame.inv_view_proj * vec4f(ndc, 1.0, 1.0);
        let rd = normalize(world_h.xyz / max(abs(world_h.w), 1e-5) - frame.eye.xyz);
        let sun = normalize(frame.sun.xyz);
        hdr = max({{SKY}}(rd, sun), vec3f(0.0));
    }

    let b_str = max(f32({{BLOOM}}), 0.0);
    let b_thr = max(f32({{BLOOM_THRESH}}), 0.05);
    if b_str > 1e-4 {
        var acc = vec3f(0.0);
        var w_acc = 0.0;
        for (var ring = 0; ring < 2; ring++) {
            let rad = select(3.5, 11.5, ring == 1);
            let rw = select(1.0, 0.55, ring == 1);
            for (var k = 0; k < 8; k++) {
                let ang = (f32(k) + f32(ring) * 0.5) * 0.78539816;
                let off = vec2i(i32(round(cos(ang) * rad)), i32(round(sin(ang) * rad)));
                let c = dune_sample_hdr(px + off, dims);
                let lum = max(c.r, max(c.g, c.b));
                acc += c * (max(lum - b_thr, 0.0) / max(lum, 1e-4)) * rw;
                w_acc += rw;
            }
        }
        hdr += (acc / max(w_acc, 1.0)) * b_str;
    }

    let trim = {{CONTROLS}}();
    let srgb = dune_lin_to_srgb(dune_aces(hdr * max(f32({{EXPOSURE}}) * trim.y, 0.01)));
    let seed = u32(max(frame.eye.w * 24.0, 0.0)) + 31u;
    let ctrl = vec4f(
        saturate(f32({{STRENGTH}}) * trim.x),
        max(f32({{TOE_LIFT}}), 0.0),
        max(f32({{GRAIN}}), 0.0),
        max(f32({{WARM_HI}}), 0.0),
    );
    let printed = dune_film_print(srgb, in.clip.xy, vec2f(dims_u), seed, ctrl);
    return vec4f(dune_srgb_to_lin(printed), 1.0);
}
