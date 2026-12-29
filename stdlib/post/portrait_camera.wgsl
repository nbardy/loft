// Portrait development adapted from Nobody cizici/kamera.wgsl.
// MIT License
//
// Copyright (c) 2026 Ediz Ege Mercan
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// Supply exposed, scene-linear RGB. For a simple sRGB Swapchain pass use
// pcam_tonemap_linear(exposure * pcam_mix_bloom(scene, blurred)).
// For sensor effects start with pcam_tonemap_srgb, sharpen, add grain,
// then return pow(srgb, vec3f(2.2)) to the same attachment exactly once.
// An encoded file or unorm target takes the sRGB values directly.

const PCAM_LUMA = vec3f(0.2126, 0.7152, 0.0722);

fn pcam_mix_bloom(scene: vec3f, blurred: vec3f) -> vec3f {
    // A normalized blur keeps flat-field exposure constant.
    return mix(scene, blurred, 0.028);
}

fn pcam_shoulder(x: vec4f) -> vec4f {
    let t = max((x - 0.45) / 0.55, vec4f(0));
    return min(x, vec4f(0.45)) + 0.55 * (t / (1.0 + t)) * (1.0 + t / 41.6);
}

fn pcam_srgb(c: vec3f) -> vec3f {
    let x = saturate(c);
    return select(1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055,
                  12.92 * x, x <= vec3f(0.0031308));
}

fn pcam_tonemap_srgb(hdr: vec3f) -> vec3f {
    let c = max(hdr, vec3f(0));
    let lum = dot(c, PCAM_LUMA);
    if (lum <= 0.0) { return vec3f(0); }
    let power = 0.18 * pow(vec4f(c, lum) / 0.18, vec4f(1.35));
    let hybrid = mix(power.rgb, c * (power.w / lum), 0.5);
    let y = max(dot(hybrid, PCAM_LUMA), 1e-8);
    // Keep a little extra chroma in already-warm shadows. Neutrals stay
    // neutral and the extra saturation vanishes before middle grey.
    let warm = saturate((c.r - c.b) / lum) * (1.0 - smoothstep(0.0, 0.18, y));
    let k = max(mix(vec3f(y), hybrid, 1.1 + 0.025 * warm), vec3f(0));
    let rolled = pcam_shoulder(vec4f(k, y));
    let shoulder = mix(rolled.rgb, k * (rolled.w / y), 0.65);
    return pcam_srgb(shoulder * (y / (y + 0.006)));
}

// Loft's requested gamma-2.2 presentation convention. This is approximate
// inverse sRGB, particularly in the linear segment near black.
fn pcam_tonemap_linear(hdr: vec3f) -> vec3f {
    let srgb = pcam_tonemap_srgb(hdr);
    return pow(srgb, vec3f(2.2));
}

// Neighbour inputs are exposed linear luminances, before bloom. Gather the
// axial and diagonal neighbours at a one-pixel offset with clamped edges.
// A sigma 0.9 Gaussian on sqrt(Y) avoids developing nine RGB samples.
fn pcam_unsharp_luma(srgb: vec3f, center: f32, axial: vec4f, diagonal: vec4f, strength: f32) -> vec3f {
    let k = exp(-0.5 / (0.9 * 0.9));
    let r = sqrt(max(0.0, center));
    let sides = dot(sqrt(max(axial, vec4f(0))), vec4f(k));
    let corners = dot(sqrt(max(diagonal, vec4f(0))), vec4f(k*k));
    let blur = (r + sides + corners) / (1.0 + 4.0*k + 4.0*k*k);
    let roots = vec4f(r, blur, 0, 0);
    let y = pcam_shoulder(0.18 * pow(roots*roots / 0.18, vec4f(1.35))).xyz;
    let shown = pcam_srgb(y * (y / (y + 0.006)));
    // Bound a single offset for the whole pixel so clipping cannot tint edges.
    let lo = min(srgb.r, min(srgb.g, srgb.b));
    let hi = max(srgb.r, max(srgb.g, srgb.b));
    return srgb + clamp(strength * (shown.x - shown.y), -lo, 1.0 - hi);
}

// Two disjoint 16-bit uniforms per PCG output give triangular noise.
fn pcam_noise(pixel: vec2u, seed: u32) -> f32 {
    let key = (pixel.x * 0x9e3779b1u) ^ (pixel.y * 0x85ebca77u) ^ (seed * 0xc2b2ae3du);
    let s = key * 747796405u + 2891336453u;
    let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    let bits = (w >> 22u) ^ w;
    return (f32(bits & 65535u) - f32(bits >> 16u)) / 65536.0;
}

fn pcam_speck(p: vec2f, seed: u32) -> vec3f {
    let i = vec2u(floor(p));
    let f = fract(p);
    var signal = vec3f(0);
    var variance = 0.0;
    for (var k = 0u; k < 4u; k++) {
        let delta = vec2u(k & 1u, k >> 1u);
        let q = i + delta;
        let w = 1.0 - abs(vec2f(delta) - f);
        let weight = w.x * w.y;
        signal += weight * vec3f(pcam_noise(q, seed), pcam_noise(q, seed+1u), pcam_noise(q, seed+2u));
        variance += weight * weight;
    }
    // Compensate the variance of both the triangle distribution and the tent.
    return signal * inverseSqrt(variance / 6.0);
}

// Post-sharpen sRGB. Use a fixed seed for a still, strength 1 for the
// original sensor level and 0 for a bit-preserving bypass.
fn pcam_film_grain(srgb: vec3f, pixel: vec2u, height: u32, seed: u32, strength: f32) -> vec3f {
    if (strength <= 0.0) { return srgb; }
    let q = (vec2f(pixel) + 0.4) * min(1.0, 1152.0 / f32(max(height, 1u)));
    let luma = pcam_speck(0.9 * q, seed + 7u).x;
    let rb = pcam_speck(0.5 * q, seed + 11u).yz;
    let chroma = vec3f(rb.x, -0.3 * (rb.x + rb.y), rb.y);
    let dither = pcam_noise(pixel, seed);
    let grain = (0.8 - 0.25 * srgb.g) * luma + 0.45 * chroma + 0.5 * dither;
    return saturate(srgb + grain * (strength / 255.0));
}
