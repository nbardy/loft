// SPDX-License-Identifier: MIT
// WGSL port of GameTechDev/XeGTAO at a5b1686c7ea37788eeb3576b5be47f7c03db532c
// Source/Rendering/Shaders/XeGTAO.hlsli: XeGTAO_MainPass (high preset,
// cosine horizons, angular integrals and bent normals), CalculateEdges,
// PackEdges/UnpackEdges, DepthMIPFilter, Denoise and its output codec.
// Source/Rendering/Shaders/XeGTAO.h: defaults and HilbertIndex.
// Source/Rendering/Shaders/vaGTAO.hlsl: SpatioTemporalNoise, CSGTAOHigh.
// Implementation by Filip Strugar and Steve Mccalla. Port uses WGSL f32.
// Intel stores two horizon cosines per slice and four 2-bit edge confidences.
//
// MIT License
// Copyright (C) 2016-2021, Intel Corporation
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

const XE_PI = 3.141592653589793;
const XE_HALF_PI = 1.5707963267948966;
const XE_RADIUS_MULTIPLIER = 1.457;
const XE_FALLOFF = 0.615;
const XE_OCCLUSION_SCALE = 1.5;

fn xeHilbert(pixel: vec2u) -> u32 {
    var xy = pixel;
    var index = 0u;
    for (var level = 32u; level > 0u; level >>= 1u) {
        let region = (xy & vec2u(level)) != vec2u(0u);
        let rx = select(0u, 1u, region.x);
        let ry = select(0u, 1u, region.y);
        index += level * level * ((3u * rx) ^ ry);
        if !region.y {
            if region.x { xy = vec2u(63u) - xy; }
            xy = xy.yx;
        }
    }
    return index;
}

fn xeNoise(pixel: vec2u, temporalIndex: u32) -> vec2f {
    let index = xeHilbert(pixel) + 288u * (temporalIndex % 64u);
    return fract(0.5 + f32(index) * vec2f(0.75487766624669276005, 0.5698402909980532659114));
}

fn xeFastAcos(cosine: f32) -> f32 {
    let x = abs(cosine);
    let fastSqrt = bitcast<f32>(0x1fbd1df5u + (bitcast<u32>(1.0 - x) >> 1u));
    let result = (1.570796 - 0.156583 * x) * fastSqrt;
    return select(3.141593 - result, result, cosine >= 0.0);
}

// WGSL multiplies column vectors. This is Intel's row-indexed HLSL
// RotFromToMatrix(from=-Z,to=view) times a column, in Rodrigues form.
fn xeRotateToView(v: vec3f, view: vec3f) -> vec3f {
    let e = -view.z;
    if abs(e) > 1.0 - 0.0003 { return v; }
    let k = vec3f(view.y, -view.x, 0);
    return e * v + cross(k, v) + (dot(k, v) / (1.0 + e)) * k;
}

struct XeSlice {
    direction: vec2f,
    lowCos: vec2f,
    normalAngle: f32,
    cosNormal: f32,
    projectedLength: f32,
}

fn xeSlice(normal: vec3f, view: vec3f, phi: f32) -> XeSlice {
    let direction = vec2f(cos(phi), sin(phi));
    let direction3 = vec3f(direction, 0);
    let ortho = direction3 - dot(direction3, view) * view;
    let axis = normalize(cross(ortho, view));
    let projected = normal - axis * dot(normal, axis);
    let len = length(projected);
    // The angular coordinate is immaterial for a zero-length projection.
    let c = saturate(dot(projected, view) / max(len, 1e-12));
    let n = sign(dot(ortho, projected)) * xeFastAcos(c);
    return XeSlice(direction, cos(n + vec2f(XE_HALF_PI, -XE_HALF_PI)), n, c, mix(len, 1.0, 0.05));
}

fn xeOffset(slice: u32, stepIndex: u32, steps: u32, noiseSample: f32,
            screenRadius: f32, direction: vec2f) -> vec3f {
    let r1 = f32(slice + stepIndex * steps) * 0.6180339887498948482;
    let s = (f32(stepIndex) + fract(noiseSample + r1)) / f32(steps);
    let radius = (pow(s, 2.0) + 1.3 / screenRadius) * screenRadius;
    let offset = radius * direction * vec2f(1, -1);
    // Intel picks the mip before snapping the sample ray to the texel center.
    return vec3f(round(offset), length(offset));
}

fn xeHorizon(delta: vec3f, view: vec3f, lowCos: f32, radius: f32) -> f32 {
    let dist = length(delta);
    if dist < 1e-12 { return lowCos; }
    let falloffRange = XE_FALLOFF * radius;
    let falloffFrom = radius * (1.0 - XE_FALLOFF);
    let weight = saturate(-dist / falloffRange + falloffFrom / falloffRange + 1.0);
    return mix(lowCos, dot(delta / dist, view), weight);
}

// Signed horizon endpoints bound each half of the slice. The RGBA result
// accumulates the first directional moment and scalar cosine-weighted integral.
fn xeIntegrateSlice(s: XeSlice, view: vec3f, horizons: vec2f) -> vec4f {
    let n = s.normalAngle;
    let h0 = -xeFastAcos(clamp(horizons.y, -1.0, 1.0));
    let h1 = xeFastAcos(clamp(horizons.x, -1.0, 1.0));
    let arc0 = (s.cosNormal + 2.0 * h0 * sin(n) - cos(2.0 * h0 - n)) * 0.25;
    let arc1 = (s.cosNormal + 2.0 * h1 * sin(n) - cos(2.0 * h1 - n)) * 0.25;
    let t0 = (6.0*sin(h0-n) - sin(3.0*h0-n) + 6.0*sin(h1-n) - sin(3.0*h1-n)
             + 16.0*sin(n) - 3.0*(sin(h0+n) + sin(h1+n))) / 12.0;
    let t1 = (-cos(3.0*h0-n) - cos(3.0*h1-n) + 8.0*cos(n)
             - 3.0*(cos(h0+n) + cos(h1+n))) / 12.0;
    let bent = xeRotateToView(vec3f(s.direction*t0, -t1), view);
    return s.projectedLength * vec4f(bent, arc0 + arc1);
}

// Intel uses R8G8B8A8_UNORM, with an extra 1.5x of working headroom for AO.
fn xeQuantize8(x: vec4f) -> vec4f {
    return floor(saturate(x) * 255.0 + 0.5) / 255.0;
}

fn xeWorkingTerm(sum: vec4f, slices: u32) -> vec4f {
    let v = max(0.03, pow(max(0.0, sum.w / f32(slices)), 2.2));
    let packed = xeQuantize8(vec4f(normalize(sum.xyz) * 0.5 + 0.5, v / XE_OCCLUSION_SCALE));
    return vec4f(packed.xyz * 2.0 - 1.0, packed.w * XE_OCCLUSION_SCALE);
}

fn xeDepthMip(z: vec4f, effectRadius: f32) -> f32 {
    let radius = 0.75 * effectRadius * XE_RADIUS_MULTIPLIER;
    let far = max(max(z.x,z.y), max(z.z,z.w));
    let w = saturate(1.0 + ((1.0 - XE_FALLOFF) * radius - (far-z)) / (XE_FALLOFF * radius));
    return dot(z,w) / dot(w,vec4f(1.0));
}

fn xeCalculateEdges(centerZ: f32, leftRightTopBottom: vec4f) -> vec4f {
    let delta = leftRightTopBottom - centerZ;
    let slope = (delta.yw - delta.xz) * 0.5;
    let adjusted = delta + vec4f(slope.x,-slope.x,slope.y,-slope.y);
    return saturate(1.25 - min(abs(delta),abs(adjusted)) / (centerZ * 0.011));
}

fn xePackEdges(edges: vec4f) -> u32 {
    let q = vec4u(round(saturate(edges) * 2.9));
    return (q.x << 6u) | (q.y << 4u) | (q.z << 2u) | q.w;
}

fn xeUnpackEdges(packed: u32) -> vec4f {
    let q = vec4u(packed >> 6u, packed >> 4u, packed >> 2u, packed);
    return vec4f(q & vec4u(3u)) / 3.0;
}

struct XeFilterWeights { axial: vec4f, diagonal: vec4f }

fn xeFilterWeights(center: vec4f, left: vec4f, right: vec4f, top: vec4f, bottom: vec4f) -> XeFilterWeights {
    let symmetric = center * vec4f(left.y, right.x, top.w, bottom.z);
    let leak = (saturate(4.0 - 2.5 - dot(symmetric,vec4f(1))) / (4.0 - 2.5)) * 0.5;
    let e = saturate(symmetric + leak);
    let diag = (0.85 * 0.5) * vec4f(
        e.x*left.z + e.z*top.x, e.z*top.y + e.y*right.z,
        e.w*bottom.x + e.x*left.w, e.y*right.w + e.w*bottom.y);
    return XeFilterWeights(e, diag);
}

fn xeFilter(raw: texture_2d<f32>, position: vec2i, w: XeFilterWeights) -> vec4f {
    let hi = vec2i(textureDimensions(raw)) - 1;
    let axial = array<vec2i,4>(vec2i(-1,0),vec2i(1,0),vec2i(0,-1),vec2i(0,1));
    let diag = array<vec2i,4>(vec2i(-1,-1),vec2i(1,-1),vec2i(-1,1),vec2i(1,1));
    let centerWeight = 1.2;
    var sum = centerWeight * textureLoad(raw, position, 0);
    for (var i=0u; i<4u; i++) {
        sum += w.axial[i] * textureLoad(raw,clamp(position+axial[i],vec2i(0),hi),0);
        sum += w.diagonal[i] * textureLoad(raw,clamp(position+diag[i],vec2i(0),hi),0);
    }
    return sum / (centerWeight + dot(w.axial+w.diagonal,vec4f(1)));
}

// Ray-distance adapter for perspective G-buffers. The input texture carries
// ray t in alpha, with zero for sky. Projection slopes are view.xy / view.z.
struct XeProjection { corner: vec2f, pixelStep: vec2f }
fn xeProjection(topLeft: vec3f, bottomRight: vec3f, size: vec2f) -> XeProjection {
    let corner = topLeft.xy / topLeft.z;
    return XeProjection(corner, (bottomRight.xy / bottomRight.z - corner) / size);
}
fn xeSlope(p: XeProjection, pixel: vec2i) -> vec3f {
    return vec3f(p.corner + p.pixelStep * (vec2f(pixel) + 0.5), 1.0);
}
fn xeLinearDepth(geometry: texture_2d<f32>, proj: XeProjection, pixel: vec2i) -> f32 {
    let p = clamp(pixel,vec2i(0),vec2i(textureDimensions(geometry))-1);
    let t = textureLoad(geometry,p,0).w;
    if t <= 0.0 { return 65504.0; }
    return xeHalf(min(t / length(xeSlope(proj,p)),65504.0));
}

fn xePixelEdges(geometry: texture_2d<f32>, proj: XeProjection, pixel: vec2i) -> vec4f {
    let p = clamp(pixel,vec2i(0),vec2i(textureDimensions(geometry))-1);
    let edges = xeCalculateEdges(xeLinearDepth(geometry,proj,p), vec4f(
        xeLinearDepth(geometry,proj,p+vec2i(-1,0)), xeLinearDepth(geometry,proj,p+vec2i(1,0)),
        xeLinearDepth(geometry,proj,p+vec2i(0,-1)), xeLinearDepth(geometry,proj,p+vec2i(0,1))));
    return xeUnpackEdges(xePackEdges(edges));
}

// Round positive view depths to binary16, including ties to even. Both
// quantizeToF16 and pack2x16float require an optional Loft GPU capability.
fn xeHalf(x:f32)->f32 {
    if x<0.00006103515625 {return round(x*16777216.0)/16777216.0;}
    let bits=bitcast<u32>(min(x,65504.0));
    return bitcast<f32>((bits+0xfffu+((bits>>13u)&1u)) & 0xffffe000u);
}
