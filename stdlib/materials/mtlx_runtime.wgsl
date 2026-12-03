// MaterialX 1.39.6 chart runtime. Load after openpbr.wgsl and micro_surface.wgsl.
// See docs/MATERIALX_IMPORT.md for coordinate, texture and surface conventions.

fn mx_texcoord(p: vec3f) -> vec2f { return p.xy / 0.096 + 0.5; }
fn mx_position(p: vec3f) -> vec3f { return p; }
fn mx_unit(v: vec3f, fallback: vec3f) -> vec3f {
    let d = dot(v, v);
    return select(fallback, v * inverseSqrt(max(d, 1e-30)), d > 1e-30);
}
fn mx_normal(n: vec3f) -> vec3f { return mx_unit(n, vec3f(0, 0, 1)); }
fn mx_tangent(n: vec3f) -> vec3f {
    let x = vec3f(1, 0, 0) - n * n.x;
    return mx_unit(x, vec3f(0, 1, 0));
}
fn mx_rotate2d(p: vec2f, degrees: f32) -> vec2f {
    let a = radians(degrees);
    let c = cos(a);
    let s = sin(a);
    return vec2f(c*p.x + s*p.y, -s*p.x + c*p.y);
}
fn mx_rotate3d(p: vec3f, degrees: f32, axis: vec3f) -> vec3f {
    let k = mx_unit(axis, vec3f(0, 1, 0));
    let a = radians(degrees);
    return p*cos(a) + cross(p, k)*sin(a) + k*dot(p, k)*(1.0-cos(a));
}
fn mx_place2d(uv: vec2f, pivot: vec2f, scale: vec2f, angle: f32, offset: vec2f, order: i32) -> vec2f {
    switch max(order,0) {
        case 0: { return mx_rotate2d((uv-pivot)/scale, angle)-offset+pivot; }
        case 1: { return mx_rotate2d(uv-pivot-offset, angle)/scale+pivot; }
        default: { return vec2f(0); }
    }
}

/*
Noise Library.

This library is a modified version of the noise library found in
Open Shading Language:
github.com/imageworks/OpenShadingLanguage/blob/master/src/include/OSL/oslnoise.h

It contains the subset of noise types needed to implement the MaterialX
standard library. The modifications are mainly conversions from C++ to GLSL.
Produced results should be identical to the OSL noise functions.

Original copyright notice:
------------------------------------------------------------------------
Copyright (c) 2009-2010 Sony Pictures Imageworks Inc., et al.
All Rights Reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:
* Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in the
  documentation and/or other materials provided with the distribution.
* Neither the name of Sony Pictures Imageworks nor the names of its
  contributors may be used to endorse or promote products derived from
  this software without specific prior written permission.
THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
------------------------------------------------------------------------
*/
// Jenkins lookup3, gradient bases and Worley search ported from MaterialX.
// A hash's low bytes drive the three vector channels, including channel zero.
fn mx_rotl(x: u32, k: u32) -> u32 { return (x << k) | (x >> (32u-k)); }
fn mx_hash_mix(seed: vec3u) -> vec3u {
    var a = seed.x;
    var b = seed.y;
    var c = seed.z;
    a -= c; a ^= mx_rotl(c, 4u); c += b;
    b -= a; b ^= mx_rotl(a, 6u); a += c;
    c -= b; c ^= mx_rotl(b, 8u); b += a;
    a -= c; a ^= mx_rotl(c,16u); c += b;
    b -= a; b ^= mx_rotl(a,19u); a += c;
    c -= b; c ^= mx_rotl(b, 4u); b += a;
    return vec3u(a,b,c);
}
fn mx_hash_final(seed: vec3u) -> u32 {
    var a = seed.x;
    var b = seed.y;
    var c = seed.z;
    c ^= b; c -= mx_rotl(b,14u);
    a ^= c; a -= mx_rotl(c,11u);
    b ^= a; b -= mx_rotl(a,25u);
    c ^= b; c -= mx_rotl(b,16u);
    a ^= c; a -= mx_rotl(c, 4u);
    b ^= a; b -= mx_rotl(a,14u);
    c ^= b; c -= mx_rotl(b,24u);
    return c;
}
const MX_HASH_SEED = 0xdeadbeefu + 13u;
fn mx_hash2(p: vec2i) -> u32 {
    return mx_hash_final(vec3u(MX_HASH_SEED+8u) + vec3u(bitcast<vec2u>(p),0u));
}
fn mx_hash3(p: vec3i) -> u32 {
    return mx_hash_final(vec3u(MX_HASH_SEED+12u) + bitcast<vec3u>(p));
}
fn mx_fade(t: vec3f) -> vec3f { return t*t*t*(t*(6.0*t-15.0)+10.0); }
fn mx_grad2(hash: u32, p: vec2f) -> f32 {
    let h = hash & 7u;
    let u = select(p.y,p.x,h<4u);
    let v = 2.0*select(p.x,p.y,h<4u);
    return select(u,-u,(h&1u)!=0u) + select(v,-v,(h&2u)!=0u);
}
fn mx_grad3(hash: u32, p: vec3f) -> f32 {
    let h = hash & 15u;
    let u = select(p.y,p.x,h<8u);
    let v = select(select(p.z,p.x,h==12u || h==14u),p.y,h<4u);
    return select(u,-u,(h&1u)!=0u) + select(v,-v,(h&2u)!=0u);
}

fn mx_noise2d(p: vec2f) -> vec3f {
    let i = vec2i(floor(p));
    let f = fract(p);
    let u = mx_fade(vec3f(f,0)).xy;
    var sum = vec3f(0);
    for (var k=0u; k<4u; k++) {
        let corner = vec2u(k&1u,k>>1u);
        let h = mx_hash2(i+vec2i(corner));
        let q = f-vec2f(corner);
        let w = mix(1.0-u,u,vec2f(corner));
        sum += w.x*w.y*vec3f(mx_grad2(h,q),mx_grad2(h>>8u,q),mx_grad2(h>>16u,q));
    }
    return 0.6616*sum;
}
fn mx_noise3d(p: vec3f) -> vec3f {
    let i = vec3i(floor(p));
    let f = fract(p);
    let u = mx_fade(f);
    var sum = vec3f(0);
    for (var k=0u; k<8u; k++) {
        let corner = vec3u(k&1u,(k>>1u)&1u,k>>2u);
        let h = mx_hash3(i+vec3i(corner));
        let q = f-vec3f(corner);
        let w = mix(1.0-u,u,vec3f(corner));
        sum += w.x*w.y*w.z*vec3f(mx_grad3(h,q),mx_grad3(h>>8u,q),mx_grad3(h>>16u,q));
    }
    return 0.9820*sum;
}
fn mx_fbm(p: vec3f, octaves: i32, lacunarity: f32, diminish: f32) -> vec3f {
    var q = p;
    var amplitude = 1.0;
    var sum = vec3f(0);
    for (var i=0; i<octaves; i++) {
        sum += amplitude*mx_noise3d(q);
        q *= lacunarity;
        amplitude *= diminish;
    }
    return sum;
}
fn mx_fractal3d(p: vec3f, octaves: i32, lacunarity: f32, diminish: f32) -> vec3f {
    return mx_fbm(p,octaves,lacunarity,diminish);
}
fn mx_hash_float(h: u32) -> f32 { return f32(h)/4294967296.0; }
fn mx_cellnoise2d(p: vec2f) -> f32 { return mx_hash_float(mx_hash2(vec2i(floor(p)))); }
fn mx_cellnoise3d(p: vec3f) -> f32 { return mx_hash_float(mx_hash3(vec3i(floor(p)))); }
fn mx_cell_channels2(i: vec2i) -> vec3f {
    return vec3f(mx_hash_float(mx_hash3(vec3i(i,0))),
                 mx_hash_float(mx_hash3(vec3i(i,1))),
                 mx_hash_float(mx_hash3(vec3i(i,2))));
}
fn mx_cell_channels3(i: vec3i) -> vec3f {
    let h = mx_hash_mix(vec3u(MX_HASH_SEED+16u)+bitcast<vec3u>(i));
    return vec3f(mx_hash_float(mx_hash_final(h)),
                 mx_hash_float(mx_hash_final(h+vec3u(1,0,0))),
                 mx_hash_float(mx_hash_final(h+vec3u(2,0,0))));
}
fn mx_insert_distance(d: vec3f, x: f32) -> vec3f {
    return vec3f(min(d.x,x),clamp(x,d.x,d.y),clamp(x,d.y,d.z));
}
fn mx_worleynoise2d(p: vec2f, jitter: f32, style: i32, scalar: bool) -> vec3f {
    let i = vec2i(floor(p));
    let f = fract(p);
    var closest = vec2f(0);
    var distances = vec3f(1e6);
    for (var x=-1; x<=1; x++) {
        for (var y=-1; y<=1; y++) {
            let off = vec2i(x,y);
            let seed = mx_cell_channels2(i+off).xy;
            let q = vec2f(off)+0.5+(seed-0.5)*jitter;
            let d = dot(q-f,q-f);
            closest = select(closest,q,d<distances.x);
            distances = mx_insert_distance(distances,d);
        }
    }
    if style==1 {
        // The reference uses different hashes for scalar and vector cell IDs.
        let cell = i+vec2i(floor(closest));
        if scalar { return vec3f(mx_hash_float(mx_hash2(cell))); }
        return mx_cell_channels2(cell);
    }
    return sqrt(distances);
}
fn mx_worleynoise3d(p: vec3f, jitter: f32, style: i32, scalar: bool) -> vec3f {
    let i = vec3i(floor(p));
    let f = fract(p);
    var closest = vec3f(0);
    var distances = vec3f(1e6);
    for (var x=-1; x<=1; x++) {
        for (var y=-1; y<=1; y++) {
            for (var z=-1; z<=1; z++) {
                let off = vec3i(x,y,z);
                let q = vec3f(off)+0.5+(mx_cell_channels3(i+off)-0.5)*jitter;
                let d = dot(q-f,q-f);
                closest = select(closest,q,d<distances.x);
                distances = mx_insert_distance(distances,d);
            }
        }
    }
    if style==1 {
        let cell = i+vec3i(floor(closest));
        if scalar { return vec3f(mx_hash_float(mx_hash3(cell))); }
        return mx_cell_channels3(cell);
    }
    return sqrt(distances);
}
fn mx_unifiednoise2d(uv: vec2f, freq: vec2f, offset: vec2f, jitter: f32,
                     lo: f32, hi: f32, clip: bool, octaves: i32, lacunarity: f32,
                     diminish: f32, kind: i32, style: i32) -> f32 {
    let q = uv*freq+offset;
    let angle = (jitter-1.0)*90000.0;
    let r = mx_rotate2d(q,angle);
    var v = 0.0;
    switch max(kind,0) {
        case 0: { v = 0.5*mx_noise2d(r).x+0.5; }
        case 1: { v = mx_cellnoise2d(r); }
        case 2: { v = mx_worleynoise2d(q,jitter,style,true).x; }
        case 3: { v = mx_fractal3d(vec3f(q,angle),octaves,lacunarity,diminish).x; }
        default: {}
    }
    v = mix(lo,hi,v);
    return select(v,clamp(v,min(lo,hi),max(lo,hi)),clip);
}
fn mx_unifiednoise3d(p: vec3f, freq: vec3f, offset: vec3f, jitter: f32,
                     lo: f32, hi: f32, clip: bool, octaves: i32, lacunarity: f32,
                     diminish: f32, kind: i32, style: i32) -> f32 {
    let q = p*freq+offset;
    let r = mx_rotate3d(q,(jitter-1.0)*90000.0,vec3f(0.1,1,0));
    var v = 0.0;
    switch max(kind,0) {
        case 0: { v = 0.5*mx_noise3d(r).x+0.5; }
        case 1: { v = mx_cellnoise3d(r); }
        case 2: { v = mx_worleynoise3d(q,jitter,style,true).x; }
        case 3: { v = mx_fractal3d(r,octaves,lacunarity,diminish).x; }
        default: {}
    }
    v = mix(lo,hi,v);
    return select(v,clamp(v,min(lo,hi),max(lo,hi)),clip);
}

fn mx_remap(v: f32, lo: f32, hi: f32, outlo: f32, outhi: f32) -> f32 {
    if hi==lo { return outlo; }
    return mix(outlo,outhi,(v-lo)/(hi-lo));
}
fn mx_ramplr(l: f32, r: f32, uv: vec2f) -> f32 { return mix(l,r,saturate(uv.x)); }
fn mx_ramptb(t: f32, b: f32, uv: vec2f) -> f32 { return mix(b,t,saturate(uv.y)); }
fn mx_ramp4(tl: f32, tr: f32, bl: f32, br: f32, uv: vec2f) -> f32 {
    return mx_ramptb(mx_ramplr(tl,tr,uv),mx_ramplr(bl,br,uv),uv);
}
fn mx_smoothstep(v: f32, lo: f32, hi: f32) -> f32 {
    if lo==hi { return step(lo,v); }
    let t = saturate((v-lo)/(hi-lo));
    return t*t*(3.0-2.0*t);
}
fn mx_contrast(v: f32, amount: f32, pivot: f32) -> f32 { return (v-pivot)*amount+pivot; }
fn mx_rgbtohsv(v: vec3f) -> vec3f {
    let hi = max(max(v.r,v.g),v.b);
    let d = hi-min(min(v.r,v.g),v.b);
    if d==0.0 || hi<=0.0 { return vec3f(0,0,hi); }
    var h = (v.r-v.g)/d+4.0;
    if hi==v.g { h = (v.b-v.r)/d+2.0; }
    if hi==v.r { h = (v.g-v.b)/d; }
    return vec3f(fract(h/6.0),d/hi,hi);
}
fn mx_hsvtorgb(v: vec3f) -> vec3f {
    if v.y<0.0001 { return vec3f(v.z); }
    let channels = saturate(abs(fract(v.x+vec3f(0,2.0/3.0,1.0/3.0))*6.0-3.0)-1.0);
    return v.z*mix(vec3f(1),channels,vec3f(v.y));
}
fn mx_hsvadjust(v: vec3f, amount: vec3f) -> vec3f {
    let hsv = mx_rgbtohsv(v);
    return mx_hsvtorgb(vec3f(hsv.x+amount.x,hsv.yz*amount.yz));
}
fn mx_luminance(v: vec3f, coeffs: vec3f) -> vec3f { return vec3f(dot(v,coeffs)); }

fn mx_normalmap(v: vec3f, scale: vec2f, n: vec3f, t: vec3f, b: vec3f) -> vec3f {
    let q = select(2.0*v-1.0,vec3f(0,0,1),all(v==vec3f(0)));
    return mx_unit(t*q.x*scale.x+b*q.y*scale.y+n*q.z,n);
}
fn mx_bump(du: f32, dv: f32, step_m: f32, scale: f32, n: vec3f, t: vec3f, b: vec3f) -> vec3f {
    return mx_unit(n-scale*(du*t+dv*b)/(2.0*step_m),n);
}
fn mx_triplanar(n: vec3f, blend: f32) -> vec3f {
    // Normalize by the largest component before exponentiation to avoid underflow.
    let a = abs(mx_normal(n));
    let w = pow(a/max(max(a.x,a.y),a.z),vec3f(1.0/clamp(blend,0.03,1.0)));
    return w/dot(w,vec3f(1));
}
fn mx_triplanar_uv(p: vec3f, up: i32) -> mat3x2f {
    return mat3x2f(select(p.zy,p.yz,up==2),select(p.xz,p.zx,up==0),
                   select(p.xy,vec2f(-p.y,p.x),up==0));
}

// Common MicroSurface projection. The adapters take the slots shared by the
// stage-0 material engines. Additional OpenPbrParams are set in the evaluator.
fn mx_standard_surface_to_micro(base: vec3f, n: vec3f, t: vec3f, emission: vec3f,
                                rough: f32, metal: f32, aniso: f32, ior: f32,
                                coat: f32, coat_rough: f32, sss: f32, sss_color: vec3f,
                                radius_mm: f32, thickness_mm: f32, ao: f32,
                                sheen: vec3f, sheen_rough: f32, height_m: f32) -> MicroSurface {
    let normal = mx_normal(n);
    let tangent = mx_unit(t-normal*dot(normal,t),mx_tangent(normal));
    var s = micro_surface_default(base,normal);
    s.emission = emission;
    s.height_m = height_m;
    s.roughness = clamp(rough,0.0,1.0);
    s.metallic = saturate(metal);
    s.anisotropy = clamp(aniso,-1.0,1.0);
    s.tangent = tangent;
    s.coat = saturate(coat);
    s.coat_rough = saturate(coat_rough);
    s.ior = max(ior,1.0);
    s.sss_weight = saturate(sss);
    s.sss_color = sss_color;
    s.sss_radius_mm = max(radius_mm,0.0);
    s.thickness_mm = max(thickness_mm,0.0);
    s.micro_ao = saturate(ao);
    s.sheen = sheen;
    s.sheen_rough = saturate(sheen_rough);
    return s;
}
fn mx_open_pbr_surface_to_micro(base: vec3f, n: vec3f, t: vec3f, emission: vec3f,
                                rough: f32, metal: f32, aniso: f32, ior: f32,
                                coat: f32, coat_rough: f32, sss: f32, sss_color: vec3f,
                                radius_mm: f32, thickness_mm: f32, ao: f32,
                                fuzz_color: vec3f, fuzz_rough: f32, height_m: f32) -> MicroSurface {
    return mx_standard_surface_to_micro(base,n,t,emission,rough,metal,aniso,ior,coat,coat_rough,
                                        sss,sss_color,radius_mm,thickness_mm,ao,fuzz_color,fuzz_rough,height_m);
}
