// SPDX-License-Identifier: Apache-2.0
// Drop-in swapchain presentation using a GPU-baked 33x33x33 packed RGB10 3D LUT + optional bloom, grain & vignette.
@group(1) @binding(0) var<storage, read> Lut3dGrade: array<u32>;
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

struct LutVert {
    @builtin(position) clip: vec4<f32>,
    @location(0) uv: vec2<f32>,
}

@vertex
fn vs_lut3d(@builtin(vertex_index) vid: u32) -> LutVert {
    var pos = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pos[vid];
    return LutVert(vec4<f32>(p, 0.0, 1.0), vec2<f32>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5));
}

fn lut3d_aces(x: vec3f) -> vec3f {
    return clamp((x * (2.51 * x + 0.03)) / max(x * (2.43 * x + 0.59) + 0.14, vec3f(1e-5)), vec3f(0.0), vec3f(1.0));
}

fn lut3d_lin_to_srgb(c: vec3f) -> vec3f {
    let x = max(c, vec3f(0.0));
    return select(1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055, 12.92 * x, x <= vec3f(0.0031308));
}

fn lut3d_srgb_to_lin(c: vec3f) -> vec3f {
    let x = saturate(c);
    return select(pow((x + 0.055) / 1.055, vec3f(2.4)), x / 12.92, x <= vec3f(0.04045));
}

fn lut3d_cell(p: vec3u) -> vec3f {
    let bits = Lut3dGrade[dot(p, vec3u(1u, 33u, 1089u))];
    return vec3f(vec3u(bits, bits >> 10u, bits >> 20u) & vec3u(1023u)) / 1023.0;
}

fn lut3d_develop(c: vec3f) -> vec3f {
    let p = saturate(c) * 32.0;
    let i = min(vec3u(p), vec3u(31u));
    let d = p - vec3f(i);
    let a = mix(lut3d_cell(i), lut3d_cell(i + vec3u(1u, 0u, 0u)), d.x);
    let b = mix(lut3d_cell(i + vec3u(0u, 1u, 0u)), lut3d_cell(i + vec3u(1u, 1u, 0u)), d.x);
    let e = mix(lut3d_cell(i + vec3u(0u, 0u, 1u)), lut3d_cell(i + vec3u(1u, 0u, 1u)), d.x);
    let f = mix(lut3d_cell(i + vec3u(0u, 1u, 1u)), lut3d_cell(i + vec3u(1u, 1u, 1u)), d.x);
    return mix(mix(a, b, d.y), mix(e, f, d.y), d.z);
}

fn lut3d_bloom_knee(c: vec3f, thresh: f32) -> vec3f {
    let lum = max(c.r, max(c.g, c.b));
    let soft = max(lum - thresh, 0.0);
    return c * (soft / max(lum, 1e-4));
}

fn lut3d_sample_hdr(px: vec2i, dims: vec2i) -> vec3f {
    return textureLoad(hdr_tex, clamp(px, vec2i(0), dims - vec2i(1)), 0).rgb;
}

fn lut3d_grain_hash(p: vec2u, seed: u32) -> vec3f {
    var v = vec3u(
        p.x * 1664525u + seed * 374761393u,
        p.y * 22695477u + seed * 668265263u,
        (p.x ^ p.y) * 1103515245u + seed,
    );
    v ^= v >> vec3u(16u);
    v *= vec3u(0x7feb352du, 0x846ca68bu, 0x27d4eb2du);
    v ^= v >> vec3u(15u);
    v *= vec3u(0x846ca68bu, 0x27d4eb2du, 0x7feb352du);
    v ^= v >> vec3u(16u);
    return vec3f(v >> vec3u(8u)) * (1.0 / 16777216.0);
}

@fragment
fn fs_lut3d(in: LutVert) -> @location(0) vec4<f32> {
    let dims_u = textureDimensions(hdr_tex);
    let dims = vec2i(i32(dims_u.x), i32(dims_u.y));
    let px = clamp(vec2i(in.clip.xy), vec2i(0), dims - vec2i(1));
    let vis = textureLoad(vis_tex, px, 0).x;

    if {{AOV_MODE}}u == 1u {
        if vis == 0xffffffffu { return vec4f(0.0, 0.0, 0.0, 1.0); }
        return vec4f(saturate(lut3d_sample_hdr(px, dims)), 1.0);
    }

    var hdr = max(lut3d_sample_hdr(px, dims), vec3f(0.0));
    if vis == 0xffffffffu {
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
                acc += lut3d_bloom_knee(lut3d_sample_hdr(px + off, dims), b_thr) * rw;
                w_acc += rw;
            }
        }
        hdr += (acc / max(w_acc, 1.0)) * b_str;
    }

    let mapped_lin = lut3d_aces(hdr * max(f32({{EXPOSURE}}), 0.01));
    let base_srgb = lut3d_lin_to_srgb(mapped_lin);
    let graded = lut3d_develop(base_srgb);
    var out_srgb = mix(base_srgb, graded, saturate(f32({{STRENGTH}})));

    let vig = max(f32({{VIGNETTE}}), 0.0);
    if vig > 1e-4 {
        let ndc = in.uv * 2.0 - 1.0;
        let edge = smoothstep(0.15, 1.65, dot(ndc, ndc));
        out_srgb *= 1.0 - saturate(vig) * edge;
    }

    let grain_amt = max(f32({{GRAIN}}), 0.0);
    if grain_amt > 1e-4 {
        let y = dot(out_srgb, vec3f(0.2126, 0.7152, 0.0722));
        let env = smoothstep(0.02, 0.18, y) * (1.0 - 0.65 * smoothstep(0.62, 0.96, y));
        let seed = u32(max(frame.eye.w * 24.0, 0.0)) + 17u;
        let fine = lut3d_grain_hash(vec2u(in.clip.xy), seed) - 0.5;
        let coarse = lut3d_grain_hash(vec2u(in.clip.xy * 0.5), seed + 97u) - 0.5;
        let g = 0.68 * fine + 0.32 * coarse;
        let mono = (g.x + g.y + g.z) * 0.3333333;
        out_srgb = saturate(out_srgb + mix(vec3f(mono), g, 0.18) * (0.022 * grain_amt * env));
    }

    return vec4f(lut3d_srgb_to_lin(out_srgb), 1.0);
}
