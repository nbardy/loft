// Atlas and area-light equations adapted from Nobody cizici/{ltc_tablo.ts,temel.wgsl,yuzey.wgsl}.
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

// Relative center and half-spans in the same space. cross(u,v) points away
// from the receiver. Supply unit N and V (toward the camera), direct GGX
// alpha, and dielectric F0. Multiply the scalar response by L * visibility.
//
//   let key = LTC_Rect(center - P, half_width, half_height);
//   let oil = ltc_ggx(N, V, 0.23, 0.028);
//   let reflected = L * ltc_softbox_two_zone(key, oil);
//   let E = L * LTC_PI * ltc_softbox_two_zone(key, ltc_lambert(N));
//
// Reuse a lobe across lights. Its albedo is the directional energy to
// subtract from the underlying diffuse term (once, before light summation).
struct LTC_Rect { center: vec3f, u: vec3f, v: vec3f }
struct LTC_Lobe { transform: mat3x3f, albedo: f32 }

const LTC_PI = 3.141592653589793;
const LTC_CORE = 0.55;
const LTC_DIFFUSER = 0.65;

// Heitz et al. 2016. Nobody cizici/ltc_tablo.ts, decoded little-endian
// float32 and rounded once to the original RGBA16F texture precision.
// 16 columns by 16 rows, 2048 bytes. RG and BA packed low half first.
// Rows 0..7 are (T00,T02,T20,T22)/T11, 8..15 are (albedo,S5,0,1).
const LTC_TABLE = array<vec2u, 256>(
    // Inverse row 0
    vec2u(0x80003c00u, 0x2e680000u), vec2u(0x2e003beeu, 0x2e59a0ceu), vec2u(0x31e73bb8u, 0x2e2ea4b9u), vec2u(0x344d3b60u, 0x2de7a6e2u),
    vec2u(0x35823ae8u, 0x2d87a867u), vec2u(0x36853a53u, 0x2d11a934u), vec2u(0x374c39a7u, 0x2c87a9d2u), vec2u(0x37ce38e7u, 0x2bddaa37u),
    vec2u(0x3802381bu, 0x2a99aa5au), vec2u(0x37e33694u, 0x294eaa3du), vec2u(0x376b34f7u, 0x2808a9dcu), vec2u(0x369732e5u, 0x25aba931u),
    vec2u(0x356a3034u, 0x231aa840u), vec2u(0x33da2c18u, 0x1f63a61cu), vec2u(0x30c52555u, 0x19c7a2e2u), vec2u(0x2ddd1ee4u, 0x16109f07u),
    // Inverse row 1
    vec2u(0x80003c00u, 0x30ac0000u), vec2u(0x2e003beeu, 0x30a2a301u), vec2u(0x31e73bb8u, 0x3082a6e2u), vec2u(0x344d3b61u, 0x304fa903u),
    vec2u(0x35823ae9u, 0x3009aa65u), vec2u(0x36863a55u, 0x2f64ab82u), vec2u(0x374e39a9u, 0x2e9dac32u), vec2u(0x37d138eau, 0x2dc1ac7bu),
    vec2u(0x3804381fu, 0x2cd8ac98u), vec2u(0x37e9369cu, 0x2bd4ac82u), vec2u(0x37723500u, 0x29feac3bu), vec2u(0x36a132f7u, 0x2846ab7fu),
    vec2u(0x358a3057u, 0x2588aa2bu), vec2u(0x341a2c5fu, 0x222da87bu), vec2u(0x31df2756u, 0x1e3ea59fu), vec2u(0x3028230fu, 0x1c79a322u),
    // Inverse row 2
    vec2u(0x80003c00u, 0x32c80000u), vec2u(0x2dfd3beeu, 0x32b7a4b4u), vec2u(0x31e53bb9u, 0x328ba8c8u), vec2u(0x344d3b62u, 0x3243ab10u),
    vec2u(0x35833aecu, 0x31e0ac8cu), vec2u(0x36873a59u, 0x3166ad65u), vec2u(0x375139aeu, 0x30d7ae07u), vec2u(0x37d738f1u, 0x303bae6eu),
    vec2u(0x380e382du, 0x2f2bae98u), vec2u(0x37f636afu, 0x2dd5ae77u), vec2u(0x37863517u, 0x2c89ae11u), vec2u(0x36c43332u, 0x2aa4ad64u),
    vec2u(0x35db30b2u, 0x288bac7eu), vec2u(0x34bd2d60u, 0x25c8aadeu), vec2u(0x33b129edu, 0x238aa8e3u), vec2u(0x31b4270eu, 0x2244a70fu),
    // Inverse row 3
    vec2u(0x80003c00u, 0x34e60000u), vec2u(0x2dff3befu, 0x34dba740u), vec2u(0x31e63bbau, 0x34baab14u), vec2u(0x344d3b66u, 0x3484ad1bu),
    vec2u(0x35833af2u, 0x3440ae7cu), vec2u(0x368a3a62u, 0x33daaf9fu), vec2u(0x375939bdu, 0x3318b040u), vec2u(0x37e53903u, 0x3240b089u),
    vec2u(0x38163841u, 0x315bb0a6u), vec2u(0x381436f2u, 0x3072b093u), vec2u(0x37d6356au, 0x2f1eb052u), vec2u(0x3770341au, 0x2d84afd8u),
    vec2u(0x36b731c4u, 0x2c1daebfu), vec2u(0x35f72fd5u, 0x2a15ad88u), vec2u(0x35232d59u, 0x28d2ac6au), vec2u(0x34112b82u, 0x284caaf8u),
    // Inverse row 4
    vec2u(0x80003c00u, 0x37040000u), vec2u(0x2df23befu, 0x36f4a8ebu), vec2u(0x31d93bbeu, 0x36c9acc3u), vec2u(0x34453b6du, 0x3686aee7u),
    vec2u(0x357e3b02u, 0x3629b068u), vec2u(0x36b03aa3u, 0x35beb13eu), vec2u(0x377d39f4u, 0x3535b1d9u), vec2u(0x380f3945u, 0x34a4b23eu),
    vec2u(0x384a389au, 0x3417b26au), vec2u(0x386137cbu, 0x3311b260u), vec2u(0x3865367bu, 0x31fcb226u), vec2u(0x383f352cu, 0x30f7b1b6u),
    vec2u(0x38103418u, 0x3020b12fu), vec2u(0x37ac3289u, 0x2efeb097u), vec2u(0x36e7312fu, 0x2e39aff4u), vec2u(0x358e2fccu, 0x2d97ae87u),
    // Inverse row 5
    vec2u(0x80003c00u, 0x38e70000u), vec2u(0x2db53bf1u, 0x38deaa08u), vec2u(0x31a03bc5u, 0x38c5adebu), vec2u(0x34213b85u, 0x389cb052u),
    vec2u(0x35673b4du, 0x386ab188u), vec2u(0x368f3aebu, 0x382ab296u), vec2u(0x37943a78u, 0x37c5b368u), vec2u(0x383639f6u, 0x3727b3fcu),
    vec2u(0x38883963u, 0x3681b42du), vec2u(0x38c838d4u, 0x35d7b43eu), vec2u(0x390b3861u, 0x353eb430u), vec2u(0x390637a1u, 0x34ccb413u),
    vec2u(0x38e23697u, 0x3459b3abu), vec2u(0x38b835cfu, 0x340eb336u), vec2u(0x386a3518u, 0x339fb293u), vec2u(0x374c3411u, 0x32d6b196u),
    // Inverse row 6
    vec2u(0x80003c00u, 0x3a880000u), vec2u(0x2cdd3bf4u, 0x3a81aa23u), vec2u(0x30d13be4u, 0x3a6eae0eu), vec2u(0x330f3bc4u, 0x3a4bb06cu),
    vec2u(0x34aa3bb0u, 0x3a1db1b3u), vec2u(0x35bc3b7bu, 0x39e5b2d5u), vec2u(0x36b73b35u, 0x39a8b3ccu), vec2u(0x37a43af3u, 0x3969b449u),
    vec2u(0x383c3aacu, 0x3927b497u), vec2u(0x38913a56u, 0x38e9b4cau), vec2u(0x38cd39f8u, 0x38aab4e1u), vec2u(0x38f53998u, 0x386ab4e6u),
    vec2u(0x3900394au, 0x384ab4ccu), vec2u(0x38f5390fu, 0x3842b4a0u), vec2u(0x38ba38aeu, 0x3826b466u), vec2u(0x3839380au, 0x37c9b418u),
    // Inverse row 7
    vec2u(0x80003c00u, 0x3c070000u), vec2u(0x29933bf9u, 0x3c06a7d3u), vec2u(0x2d803beeu, 0x3c02abbcu), vec2u(0x300c3be4u, 0x3bf9adbau),
    vec2u(0x313c3bdbu, 0x3be4af7bu), vec2u(0x326a3bd0u, 0x3bcbb08bu), vec2u(0x33a33bcdu, 0x3babb142u), vec2u(0x34583bb1u, 0x3b8cb1e4u),
    vec2u(0x34d53b94u, 0x3b74b273u), vec2u(0x35533b82u, 0x3b58b2e8u), vec2u(0x35b13b6fu, 0x3b49b33fu), vec2u(0x35f43b49u, 0x3b37b374u),
    vec2u(0x363d3b38u, 0x3b32b3a3u), vec2u(0x362f3b02u, 0x3b43b385u), vec2u(0x35ff3ae0u, 0x3b80b338u), vec2u(0x36653ae3u, 0x3bb2b415u),
    // Magnitude row 0
    vec2u(0x00023c00u, 0x3c000000u), vec2u(0x00053c00u, 0x3c000000u), vec2u(0x00143c00u, 0x3c000000u), vec2u(0x00513c00u, 0x3c000000u),
    vec2u(0x01353bffu, 0x3c000000u), vec2u(0x04813bffu, 0x3c000000u), vec2u(0x0c103bffu, 0x3c000000u), vec2u(0x12d53bfeu, 0x3c000000u),
    vec2u(0x18f43bf8u, 0x3c000000u), vec2u(0x1f243bf5u, 0x3c000000u), vec2u(0x24ca3bf3u, 0x3c000000u), vec2u(0x29dc3becu, 0x3c000000u),
    vec2u(0x2ea23be0u, 0x3c000000u), vec2u(0x32e73bc2u, 0x3c000000u), vec2u(0x36453b5eu, 0x3c000000u), vec2u(0x383a3b1du, 0x3c000000u),
    // Magnitude row 1
    vec2u(0x002d3bffu, 0x3c000000u), vec2u(0x004a3bffu, 0x3c000000u), vec2u(0x00be3bffu, 0x3c000000u), vec2u(0x01f43bffu, 0x3c000000u),
    vec2u(0x048b3bfdu, 0x3c000000u), vec2u(0x071b3bf6u, 0x3c000000u), vec2u(0x0ce63bf4u, 0x3c000000u), vec2u(0x139f3bf2u, 0x3c000000u),
    vec2u(0x19b63bf0u, 0x3c000000u), vec2u(0x1fbc3beau, 0x3c000000u), vec2u(0x24f13be4u, 0x3c000000u), vec2u(0x29cd3bd8u, 0x3c000000u),
    vec2u(0x2e513bc2u, 0x3c000000u), vec2u(0x32413b8fu, 0x3c000000u), vec2u(0x354d3b1bu, 0x3c000000u), vec2u(0x37283b37u, 0x3c000000u),
    // Magnitude row 2
    vec2u(0x01a43bedu, 0x3c000000u), vec2u(0x00e13be6u, 0x3c000000u), vec2u(0x00d43be7u, 0x3c000000u), vec2u(0x018a3be8u, 0x3c000000u),
    vec2u(0x04183be8u, 0x3c000000u), vec2u(0x09c83be8u, 0x3c000000u), vec2u(0x0f8f3be5u, 0x3c000000u), vec2u(0x14fb3be0u, 0x3c000000u),
    vec2u(0x1aad3bdbu, 0x3c000000u), vec2u(0x20353bd3u, 0x3c000000u), vec2u(0x25003bc5u, 0x3c000000u), vec2u(0x298c3bb0u, 0x3c000000u),
    vec2u(0x2db03b8au, 0x3c000000u), vec2u(0x31463b47u, 0x3c000000u), vec2u(0x343d3af0u, 0x3c000000u), vec2u(0x35c53b4cu, 0x3c000000u),
    // Magnitude row 3
    vec2u(0x00ca3bc5u, 0x3c000000u), vec2u(0x01213bc4u, 0x3c000000u), vec2u(0x02243bc0u, 0x3c000000u), vec2u(0x03533bb8u, 0x3c000000u),
    vec2u(0x07b63bb9u, 0x3c000000u), vec2u(0x0c823bbcu, 0x3c000000u), vec2u(0x11533bbau, 0x3c000000u), vec2u(0x166d3bb5u, 0x3c000000u),
    vec2u(0x1ba63bacu, 0x3c000000u), vec2u(0x20663b9eu, 0x3c000000u), vec2u(0x24ce3b89u, 0x3c000000u), vec2u(0x28f03b6au, 0x3c000000u),
    vec2u(0x2cb33b3bu, 0x3c000000u), vec2u(0x30143b00u, 0x3c000000u), vec2u(0x32633ae6u, 0x3c000000u), vec2u(0x34693b5cu, 0x3c000000u),
    // Magnitude row 4
    vec2u(0x01aa3b78u, 0x3c000000u), vec2u(0x01fe3b75u, 0x3c000000u), vec2u(0x03003b71u, 0x3c000000u), vec2u(0x05f93b71u, 0x3c000000u),
    vec2u(0x0a093b6cu, 0x3c000000u), vec2u(0x0e663b64u, 0x3c000000u), vec2u(0x12f53b57u, 0x3c000000u), vec2u(0x17933b49u, 0x3c000000u),
    vec2u(0x1c0c3b41u, 0x3c000000u), vec2u(0x20313b33u, 0x3c000000u), vec2u(0x242a3b1eu, 0x3c000000u), vec2u(0x27dc3b00u, 0x3c000000u),
    vec2u(0x2afa3ae1u, 0x3c000000u), vec2u(0x2dca3accu, 0x3c000000u), vec2u(0x30823aedu, 0x3c000000u), vec2u(0x32603b66u, 0x3c000000u),
    // Magnitude row 5
    vec2u(0x027a3ad3u, 0x3c000000u), vec2u(0x02d33ad0u, 0x3c000000u), vec2u(0x047e3aceu, 0x3c000000u), vec2u(0x08103ac9u, 0x3c000000u),
    vec2u(0x0bd13ac4u, 0x3c000000u), vec2u(0x0fba3ab9u, 0x3c000000u), vec2u(0x13a93aafu, 0x3c000000u), vec2u(0x17883aa4u, 0x3c000000u),
    vec2u(0x1b483a93u, 0x3c000000u), vec2u(0x1edc3a7eu, 0x3c000000u), vec2u(0x22433a6fu, 0x3c000000u), vec2u(0x257f3a6fu, 0x3c000000u),
    vec2u(0x28a43a7au, 0x3c000000u), vec2u(0x2b8b3a9cu, 0x3c000000u), vec2u(0x2df53aecu, 0x3c000000u), vec2u(0x305f3b69u, 0x3c000000u),
    // Magnitude row 6
    vec2u(0x02f439a8u, 0x3c000000u), vec2u(0x038a39a8u, 0x3c000000u), vec2u(0x055039a7u, 0x3c000000u), vec2u(0x087e39a4u, 0x3c000000u),
    vec2u(0x0c0739a1u, 0x3c000000u), vec2u(0x0f58399eu, 0x3c000000u), vec2u(0x12ac399au, 0x3c000000u), vec2u(0x16053997u, 0x3c000000u),
    vec2u(0x195a3995u, 0x3c000000u), vec2u(0x1cad3999u, 0x3c000000u), vec2u(0x200339a4u, 0x3c000000u), vec2u(0x22bf39b2u, 0x3c000000u),
    vec2u(0x259239e3u, 0x3c000000u), vec2u(0x288a3a40u, 0x3c000000u), vec2u(0x2b653ac8u, 0x3c000000u), vec2u(0x2dc53b65u, 0x3c000000u),
    // Magnitude row 7
    vec2u(0x02fe3808u, 0x3c000000u), vec2u(0x03633808u, 0x3c000000u), vec2u(0x04c2380bu, 0x3c000000u), vec2u(0x0786380fu, 0x3c000000u),
    vec2u(0x0a423815u, 0x3c000000u), vec2u(0x0d4a381eu, 0x3c000000u), vec2u(0x107f382bu, 0x3c000000u), vec2u(0x139c383bu, 0x3c000000u),
    vec2u(0x16643851u, 0x3c000000u), vec2u(0x1958386fu, 0x3c000000u), vec2u(0x1c713899u, 0x3c000000u), vec2u(0x1f5a38d1u, 0x3c000000u),
    vec2u(0x2219391fu, 0x3c000000u), vec2u(0x25193998u, 0x3c000000u), vec2u(0x28603a6au, 0x3c000000u), vec2u(0x2b883b55u, 0x3c000000u),
);

fn ltc_texel(i: u32) -> vec4f {
    let t = LTC_TABLE[i];
    // The portable tier lacks native half unpacking. Preserve the signed
    // matrix entries and the atlas's subnormal Schlick weights exactly.
    let h = vec4u(t.x, t.x >> 16u, t.y, t.y >> 16u);
    let mag = h & vec4u(0x7fffu);
    let normal = bitcast<vec4f>((mag << vec4u(13u)) + 0x38000000u);
    let value = select(normal, vec4f(mag) / 16777216.0, mag < vec4u(1024u));
    return select(value, -value, (h & vec4u(0x8000u)) != vec4u(0u));
}

fn ltc_bilinear(i: u32, f: vec2f) -> vec4f {
    return mix(mix(ltc_texel(i), ltc_texel(i + 1u), f.x),
               mix(ltc_texel(i + 16u), ltc_texel(i + 17u), f.x), f.y);
}

fn ltc_lambert(n: vec3f) -> LTC_Lobe {
    let axis = select(vec3f(1,0,0), vec3f(0,1,0), abs(n.x) > 0.9);
    let y = normalize(cross(n, axis));
    return LTC_Lobe(transpose(mat3x3f(cross(y,n), y, n)), 1.0);
}

// The rectangle integral is exact for this fitted lobe. Its directional
// Schlick average cannot track a narrow strip or the full off-axis GGX
// tail. Use ltc_rim_quadrature_2x5 for a grazing strip. Alpha fits 0.05..0.7.
fn ltc_ggx(n: vec3f, view: vec3f, alpha: f32, f0: f32) -> LTC_Lobe {
    let nv = clamp(dot(n, view), 0.02, 1.0);
    let xy = vec2f(15.0 * sqrt(1.0 - nv),
                   7.0 * log(clamp(alpha, 0.05, 0.7) / 0.05) / log(14.0));
    // At the last texel use weight one. Never fetch across the atlas seam.
    let cell = min(vec2u(xy), vec2u(14u, 6u));
    let f = saturate(xy - vec2f(cell));
    let index = cell.x + 16u * cell.y;
    let t = ltc_bilinear(index, f);
    let b = ltc_bilinear(index + 128u, f);
    let inv = mat3x3f(vec3f(t.x, 0, t.z), vec3f(0,1,0), vec3f(t.y, 0, t.w));
    let side = cross(n, view);
    var basis: mat3x3f;
    if (dot(side, side) < 1e-12) {
        // Normal incidence leaves the azimuth undefined, even for N = +/-X.
        basis = ltc_lambert(n).transform;
    } else {
        let y = normalize(side);
        basis = transpose(mat3x3f(cross(y, n), y, n));
    }
    return LTC_Lobe(inv * basis, mix(b.y, b.x, f0));
}

// Oriented great-circle integral. atan2 cancels both ray lengths. This
// avoids acos precision loss at small angles and needs no corner divides.
fn ltc_edge(n: vec3f, a: vec3f, b: vec3f) -> f32 {
    let wedge = cross(a, b);
    let s = length(wedge);
    if (s == 0.0) { return 0.0; }
    return (dot(n, wedge) / s) * atan2(s, dot(a,b));
}

struct LTC_Clip { sum: f32, enter: vec3f, leave: vec3f }

fn ltc_clip_edge(n: vec3f, a: vec3f, za: f32, b: vec3f, zb: f32, clip: ptr<function, LTC_Clip>) {
    if (za <= 0.0 && zb <= 0.0) { return; }
    var p = a;
    var q = b;
    if (za <= 0.0) {
        p = a * zb - b * za;
        (*clip).enter = p;
    } else if (zb <= 0.0) {
        q = b * za - a * zb;
        (*clip).leave = q;
    }
    (*clip).sum += ltc_edge(n, p, q);
}

// E / (pi L), in [0,1]. Convex quad of corner rays, in order around the
// light as in ltc_eval_rect. The horizon can cut it in at most two places.
fn ltc_quad_irradiance(n: vec3f, a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> f32 {
    let z = vec4f(dot(n,a), dot(n,b), dot(n,c), dot(n,d));
    if (all(z <= vec4f(0))) { return 0.0; }
    if (all(z > vec4f(0))) {
        let s = ltc_edge(n,a,b) + ltc_edge(n,b,c) + ltc_edge(n,c,d) + ltc_edge(n,d,a);
        return saturate(s / (2.0 * LTC_PI));
    }
    var clip: LTC_Clip;
    ltc_clip_edge(n, a,z.x, b,z.y, &clip);
    ltc_clip_edge(n, b,z.y, c,z.z, &clip);
    ltc_clip_edge(n, c,z.z, d,z.w, &clip);
    ltc_clip_edge(n, d,z.w, a,z.x, &clip);
    // Closing from exit to entry preserves winding, including z == 0 vertices.
    return saturate((clip.sum + ltc_edge(n, clip.leave, clip.enter)) / (2.0 * LTC_PI));
}

fn ltc_eval_rect(rect: LTC_Rect, lobe: LTC_Lobe) -> f32 {
    if (dot(cross(rect.u, rect.v), rect.center) <= 0.0) { return 0.0; }
    let m = lobe.transform * rect.center;
    let u = lobe.transform * rect.u;
    let v = lobe.transform * rect.v;
    return lobe.albedo * ltc_quad_irradiance(vec3f(0,0,1), m-u-v, m+u-v, m+u+v, m-u+v);
}

fn ltc_softbox_two_zone(rect: LTC_Rect, lobe: LTC_Lobe) -> f32 {
    // Shrinking both spans already accounts for the 0.55^2 area factor.
    let core = LTC_Rect(rect.center, LTC_CORE * rect.u, LTC_CORE * rect.v);
    return mix(ltc_eval_rect(core, lobe), ltc_eval_rect(rect, lobe), LTC_DIFFUSER);
}

fn ltc_fresnel(f0: f32, cosine: f32) -> f32 {
    let x = 1.0 - saturate(cosine);
    let xx = x*x;
    return mix(f0, 1.0, xx*xx*x);
}

// Narrow rear strips need the actual half-vector Fresnel at each tap.
// Integrate height-correlated Smith GGX * nl * dOmega, unit radiance.
fn ltc_rim_quadrature_2x5(rect: LTC_Rect, n: vec3f, view: vec3f, alpha: f32, f0: f32) -> f32 {
    let projected = 4.0 * dot(cross(rect.u, rect.v), rect.center);
    let nv = dot(n, view);
    if (projected <= 0.0 || nv <= 0.0) { return 0.0; }
    let a2 = max(alpha*alpha, 1e-6);
    let gv = sqrt(a2 + (1.0-a2)*nv*nv);
    var sum = 0.0;
    for (var i = 0u; i < 10u; i++) {
        let x = f32(i % 2u) - 0.5;
        let y = 0.4 * f32(i / 2u) - 0.8;
        let q = rect.center + x * rect.u + y * rect.v;
        let inv_r = inverseSqrt(dot(q,q));
        let l = q * inv_r;
        let nl = dot(n,l);
        if (nl <= 0.0) { continue; }
        let h = normalize(l + view);
        let nh = saturate(dot(n,h));
        let d = 1.0 - nh*nh + a2*nh*nh;
        let gl = sqrt(a2 + (1.0-a2)*nl*nl);
        let ggx = a2 * nl / (2.0 * LTC_PI * d*d * (nl*gv + nv*gl));
        // Both x midpoints lie inside the core. A point mask would give
        // mean 0.86 (+13.78%). Integrate the overlap of each 1 x 0.4 cell.
        let overlap_y = saturate((LTC_CORE + 0.2 - abs(y)) / 0.4);
        let weight = mix(LTC_DIFFUSER, 1.0, LTC_CORE * overlap_y);
        sum += weight * ltc_fresnel(f0, dot(view,h)) * ggx * inv_r*inv_r*inv_r;
    }
    return projected * (sum / 10.0);
}

// At the corneal hit, reflect toward this emitter and solve its plane
// coordinates directly. Pass the local sphere/conic normal. Apply this
// light's own lid/lash visibility outside, independently of the other lights.
fn ltc_cornea_box_catchlight(rect: LTC_Rect, n: vec3f, view: vec3f, f0: f32) -> f32 {
    let nv = dot(n, view);
    let ray = reflect(-view, n);
    let plane = cross(rect.u, rect.v);
    let denom = dot(plane, ray);
    if (nv <= 0.0 || dot(plane, rect.center) <= 0.0 || denom <= 0.0) { return 0.0; }
    let side = cross(ray, rect.center);
    let uv = abs(vec2f(dot(side, rect.v), -dot(side, rect.u)) / denom);
    if (any(uv >= vec2f(1))) { return 0.0; }
    let p = pow(uv, vec2f(2.4));
    let r = p.x + p.y;
    let outer = 1.0 - smoothstep(0.78, 1.0, r);
    let core = 1.0 - smoothstep(0.78, 1.0, r / pow(LTC_CORE, 2.4));
    return ltc_fresnel(f0, nv) * mix(core, outer, LTC_DIFFUSER);
}
