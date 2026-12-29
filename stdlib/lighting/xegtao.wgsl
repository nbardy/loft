// SPDX-License-Identifier: MIT
// Intel XeGTAO, Copyright (C) 2016-2021 Intel Corporation.
// https://github.com/GameTechDev/XeGTAO
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
//@import "../core/frame_uniform.wgsl" as core

// 0=search_radius
@group(1) @binding(5) var<storage, read> HorizonControls: array<f32>;
@group(1) @binding(0) var AaaGuide: texture_2d<f32>;
@group(1) @binding(1) var DepthHalfRd: texture_2d<f32>;
@group(1) @binding(2) var DepthQuarterRd: texture_2d<f32>;
@group(1) @binding(3) var DepthEighthRd: texture_2d<f32>;
@group(1) @binding(4) var RawHorizon: texture_2d<f32>;
@group(2) @binding(0) var DepthHalfWr: texture_storage_2d<rgba16float, write>;
@group(2) @binding(1) var DepthQuarterWr: texture_storage_2d<rgba16float, write>;
@group(2) @binding(2) var DepthEighthWr: texture_storage_2d<rgba16float, write>;


@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}
// Filter around the farthest valid surface. Thin foreground objects must not
// become solid near-depth walls at coarse levels.
fn reduce_depth(depth: vec4f) -> f32 {
    let far = max(max(depth.x, depth.y), max(depth.z, depth.w));
    let w = clamp(vec4f(1.0) - (vec4f(far) - depth) / (0.5 * HorizonControls[0]), vec4f(0.0), vec4f(1.0)) * sign(depth);
    return dot(w, depth) / max(dot(w, vec4f(1.0)), 1e-5);
}
fn stored_depth(z: f32) -> f32 {
    // Storage is positive binary16. Preserve its precision in shared f32
    // even on devices without the optional shader-f16 conversion capability.
    let exponent = bitcast<f32>(bitcast<u32>(z) & 0x7f800000u);
    let step = max(5.96046448e-8, exponent / 1024.0);
    return round(z / step) * step;
}
var<workgroup> half_tile: array<f32, 64>;
var<workgroup> quarter_tile: array<f32, 16>;
@compute @workgroup_size(8, 8) fn prefilter(
    @builtin(global_invocation_id) gid: vec3u,
    @builtin(local_invocation_id) lid: vec3u,
    @builtin(workgroup_id) group: vec3u,
) {
    let hi = vec2i(textureDimensions(AaaGuide)) - vec2i(1);
    let half_dims = textureDimensions(DepthHalfWr);
    let quarter_dims = textureDimensions(DepthQuarterWr);
    let eighth_dims = textureDimensions(DepthEighthWr);
    let p = vec2i(min(gid.xy, half_dims - vec2u(1u))) * 2;
    var tap = vec4f(0.0);
    for (var k = 0; k < 4; k++) {
        tap[k] = textureLoad(AaaGuide, min(p + vec2i(k & 1, k >> 1), hi), 0).w;
    }
    let half_z = reduce_depth(tap);
    // Match the rounding of three separate RGBA16F levels. Padded lanes
    // duplicate the image edge and participate in both uniform barriers.
    half_tile[lid.y * 8u + lid.x] = stored_depth(half_z);
    if all(gid.xy < half_dims) {
        textureStore(DepthHalfWr, vec2i(gid.xy), vec4f(half_z, 0.0, 0.0, 1.0));
    }
    workgroupBarrier();
    if all(lid.xy < vec2u(4u)) {
        let q = group.xy * 4u + lid.xy;
        let local = min(q, quarter_dims - vec2u(1u)) - group.xy * 4u;
        let i = 16u * local.y + 2u * local.x;
        let z = reduce_depth(vec4f(half_tile[i], half_tile[i + 1u], half_tile[i + 8u], half_tile[i + 9u]));
        quarter_tile[lid.y * 4u + lid.x] = stored_depth(z);
        if all(q < quarter_dims) {
            textureStore(DepthQuarterWr, vec2i(q), vec4f(z, 0.0, 0.0, 1.0));
        }
    }
    workgroupBarrier();
    if all(lid.xy < vec2u(2u)) {
        let i = 8u * lid.y + 2u * lid.x;
        let z = reduce_depth(vec4f(quarter_tile[i], quarter_tile[i + 1u], quarter_tile[i + 4u], quarter_tile[i + 5u]));
        let q = group.xy * 2u + lid.xy;
        if all(q < eighth_dims) {
            textureStore(DepthEighthWr, vec2i(q), vec4f(z, 0.0, 0.0, 1.0));
        }
    }
}

fn hilbert64(pixel: vec2u) -> u32 {
    var p = pixel & vec2u(63u);
    var index = 0u;
    for (var s = 32u; s > 0u; s >>= 1u) {
        let b = vec2u((p & vec2u(s)) != vec2u(0u));
        index += s * s * ((3u * b.x) ^ b.y);
        if b.y == 0u {
            if b.x != 0u { p = vec2u(63u) - p; }
            p = p.yx;
        }
    }
    return index;
}
fn sample_depth(px: vec2i, step_px: f32) -> f32 {
    if step_px > 16.0 { return textureLoad(DepthEighthRd, px / 8, 0).x; }
    if step_px > 7.0 { return textureLoad(DepthQuarterRd, px / 4, 0).x; }
    return textureLoad(DepthHalfRd, px / 2, 0).x;
}
fn representative(q: vec2i) -> vec2i {
    return min(q * 2 + vec2i(1), vec2i(textureDimensions(AaaGuide)) - vec2i(1));
}
@fragment fn horizons(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let q = vec2i(pixel.xy);
    let p = representative(q);
    let xy = vec2f(p) + 0.5;
    let guide = textureLoad(AaaGuide, p, 0);
    if guide.w <= 0.0 { return vec4f(0.0, 1.0, 0.0, 1.0); }
    let v = -core::loft_ray(xy);
    let n = normalize(guide.xyz);
    let origin = -v * guide.w;
    let dx = (core::loft_ray(xy + vec2f(1.0, 0.0)) + v) * guide.w;
    let dy = (core::loft_ray(xy + vec2f(0.0, 1.0)) + v) * guide.w;
    let random = fract((f32(hilbert64(vec2u(q))) + 0.5) * vec2f(0.754877666, 0.569840296));
    var visibility = 0.0;
    var moment = vec3f(0.0);
    for (var slice = 0; slice < 2; slice++) {
        let a = (f32(slice) + random.x) * 1.57079633;
        let axis = vec2f(cos(a), sin(a));
        let delta = dx * axis.x + dy * axis.y;
        let reach = clamp(HorizonControls[0] / max(length(delta), 1e-5), 2.0, 96.0);
        let tangent = normalize(delta - v * dot(v, delta));
        for (var side = 0; side < 2; side++) {
            let s = select(-1.0, 1.0, side == 1);
            let t = tangent * s;
            let nv = max(1e-4, dot(n, v));
            let nt = dot(n, t);
            let tilt = atan2(nt, nv);
            let open = -sin(tilt);
            var hcos = open;
            for (var j = 0; j < 4; j++) {
                let f = (f32(j) + 0.45 + 0.5 * random.y) * 0.25;
                let offset = 1.5 + reach * f * f;
                let tap = vec2i(floor(xy + axis * (s * offset)));
                if any(tap < vec2i(0)) || any(tap >= vec2i(core::frame.size.xy)) { continue; }
                let z = sample_depth(tap, offset);
                if z <= 0.0 { continue; }
                let d = core::loft_ray(vec2f(tap) + 0.5) * z - origin;
                let len = max(length(d), 1e-5);
                let influence = 1.0 - smoothstep(0.3 * HorizonControls[0], HorizonControls[0], len);
                hcos = max(hcos, mix(open, dot(v, d) / len, influence));
            }
            let c = clamp(hcos, -1.0, 1.0);
            let h = acos(c);
            let b = sqrt(max(0.0, 1.0 - c * c));
            // Closed-form zeroth and first cosine-weighted moments over the
            // unoccluded arc. Each side has solid-angle Jacobian sin(theta).
            visibility += nv * b * b + nt * (h - b * c);
            let mv = nv * (1.0 - c * c * c) + nt * b * b * b;
            let mt = nv * b * b * b + nt * (2.0 - 3.0 * c + c * c * c);
            moment += v * mv + t * mt;
        }
    }
    return vec4f(normalize(moment + n * 1e-4), clamp(visibility * 0.25, 0.0, 1.0));
}
@fragment fn denoise(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let p = vec2i(pixel.xy);
    let g = textureLoad(AaaGuide, representative(p), 0);
    if g.w <= 0.0 { return vec4f(0.0, 1.0, 0.0, 1.0); }
    var sum = vec4f(0.0);
    var norm = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let q = clamp(p + vec2i(x, y), vec2i(0), vec2i(textureDimensions(RawHorizon)) - vec2i(1));
            let tap = textureLoad(AaaGuide, representative(q), 0);
            let w = f32((2 - abs(x)) * (2 - abs(y))) * exp2(-abs(tap.w - g.w) / (0.012 + 0.008 * g.w))
                * pow(max(0.0, dot(g.xyz, tap.xyz)), 8.0);
            sum += textureLoad(RawHorizon, q, 0) * w;
            norm += w;
        }
    }
    return vec4f(normalize(sum.xyz + 1e-5 * g.xyz), sum.w / max(norm, 1e-5));
}
