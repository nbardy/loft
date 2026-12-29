// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/materials/micro_cavity_transport.wgsl"
//@import "../../stdlib/materials/kac_rice_glints.wgsl"
//@import "../../stdlib/lighting/uv_gi_sekme.wgsl"

@group(3) @binding(12) var RestMask: texture_2d<f32>;
@group(3) @binding(13) var BasePigment: texture_2d<f32>;
@group(3) @binding(14) var BaseRelief: texture_2d<f32>;
@group(3) @binding(15) var BaseMoments: texture_2d<f32>;
@group(3) @binding(16) var Cavity: texture_2d<f32>;

// Cook #3. For a Gaussian height covariance with correlation lengths L,
// m20 = sigma²/Lx², m40 = 3 sigma²/Lx⁴ and m22 = sigma²/(Lx Ly)².
// Height cancels at zero slope. Bake the count once per film, never run
// the shape-factor quadrature over the portrait.
fn hh2_film_density(length_mm: vec2f) -> f32 {
    let q = vec2f(1)/(length_mm*length_mm);
    return krg_density(vec2f(0),vec3f(q.x,0,q.y),
        array<f32,5>(3.*q.x*q.x,0.,q.x*q.y,0.,3.*q.y*q.y));
}

// Cook #1. A direct beam enters through the inner ports. Diffuse return
// uses the outer pair. Normalize by each pair's decoded flat response,
// so the two gains can be applied to *already lit* diffuse components.
@fragment fn hh2_cavity_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let rho = max(.0001,floor(px.x)/63.);
    var basis: MCT_Basis;
    if px.y < 1.0 { basis = mct_build_pore_cavity(0.32); }
    else { basis = mct_build_crease_cavity(0.85); }
    var ports = vec4f(0);
    var paint: array<f32,8>;
    for (var i=0u;i<8u;i++) {
        ports += mct_ports(basis,i);
        paint[i] = rho;
    }
    let s = mct_transfer(basis,paint);
    let escape = s[0]+s[1]+s[2]+s[3];
    let flat = rho*vec2f(ports.y+ports.z,ports.x+ports.w);
    let gain = saturate(vec2f(escape.y+escape.z,escape.x+escape.w)/flat);
    var density = 0.;
    if px.x<1. {
        // ~12 sites/mm² on skin and ~7.84 on the vertically pleated lip.
        density = hh2_film_density(select(vec2f(.175),vec2f(.125,.375),px.y>=1.));
    }
    return vec4f(gain,density,1);
}

struct HH2_Atlas {
    @location(0) pigment: vec4f,
    @location(1) relief: vec4f,
    @location(2) moments: vec4f,
}

// Reconstruct sub-texel positions inside each chart. A nearest read from
// the half-size chart would still stamp 2x2 blocks, even for round sites.
fn hh2_rest_mask(uv: vec2f) -> vec4f {
    let p = uv*512.;
    let cell = vec2i(p);
    let center = textureLoad(RestMask,cell,0);
    let delta = fract(p)-.5;
    var mask = center;
    for (var i=0u; i<2u; i++) {
        let step_uv = select(vec2i(0,1),vec2i(1,0),i==0u)*i32(sign(delta[i]));
        let other = textureLoad(RestMask,clamp(cell+step_uv,vec2i(0),vec2i(511)),0);
        if distance(other.xyz,center.xyz)<3. { mask += abs(delta[i])*(other-center); }
    }
    return mask+vec4f(0,300,0,0);
}

// Sample the surface through jittered 3-D sites. Even the largest 3-sigma
// radius fits in the one-cell halo. Overlapping stains combine as coverage.
fn hh2_voronoi_speckle(rest_mm: vec3f, cell_mm: f32, r_min_mm: f32, r_max_mm: f32,
                        prob: f32, seed: u32) -> f32 {
    let q = rest_mm+.32*bcc_noise(rest_mm/3.8,seed+19u).yzw;
    let p = q/cell_mm;
    let base = vec3i(floor(p));
    var acc = 0.;
    for (var i=0; i<27; i++) {
        let cell = base+vec3i(i%3,(i/3)%3,i/9)-1;
        let cu = bitcast<vec3u>(cell)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
        let h = hash_u((cu.x ^ cu.y) ^ (cu.z ^ seed));
        if f32(h>>24u)/255. > prob { continue; }
        let jitter = vec3f(vec3u(h,h>>8u,h>>16u)&vec3u(255u))/255.;
        let d = (p-vec3f(cell)-.15-.70*jitter)*cell_mm;
        let h2 = hash_u(h ^ 0x9e3779b9u);
        let radius = mix(r_min_mm,r_max_mm,f32(h2&255u)/255.);
        let d2 = dot(d,d)/(radius*radius);
        if d2<9. {
            let amp = mix(.45,1.,f32((h2>>8u)&255u)/255.);
            acc += (1.-acc)*amp*exp(-d2);
        }
    }
    return acc;
}

@fragment fn hh2_atlas_fs(@builtin(position) px: vec4f) -> HH2_Atlas {
    let s = hh2_subject();
    let r = HH2_RECIPES[s];
    let uv = px.xy / 1024.0;
    let seed = hash_u(s + 431u);
    let p = vec3f(uv, f32(s) + 0.75);
    let padded = ugi_dikis(vec2u(px.xy),vec2u(1024));
    if padded.x<0. { return HH2_Atlas(); }
    let mask = hh2_rest_mask(padded);
    let rest = mask.xyz;
    let age = shpm_eval_aging(hh2_age());
    let aged = smoothstep(24.,80.,age.years);
    let ear = saturate(mask.w);
    let lip = saturate(-mask.w);
    let face = smoothstep(74.,110.,rest.z);
    let tzone = face*(1.-smoothstep(12.,30.,abs(rest.x)))*smoothstep(245.,277.,rest.y);
    let lid = 1.-smoothstep(6.,16.,distance(vec2f(abs(rest.x),rest.y),vec2f(31,303)));
    let beard = array<f32,5>(.50,.80,0,1,0)[s]*face*(1.-lip)*(1.-smoothstep(211.,253.,rest.y));
    let sun_mask = face*(.35+.65*smoothstep(240.,315.,rest.y))*(1.-.85*lip)*(1.-.75*lid);
    let fine_sp = hh2_voronoi_speckle(rest,3.2,.42,.85,.38,seed+11u);
    let age_sp = aged*hh2_voronoi_speckle(rest,6.4,.90,1.75,.22,seed+47u);
    let spots = saturate(fine_sp+.75*age_sp)*sun_mask*r.film.w*(.6+.8*aged);
    let stubble = beard*hh2_voronoi_speckle(rest,1.35,.18,.32,.55,seed+73u);
    let pigment = ugi_chromophores(rest,s,vec3f(log(r.pigment.xy),r.pigment.z),ear,age.weights,seed);
    let delta = vec2f(.82*spots+.95*stubble,.35*bcc_noise(rest/14.,seed+89u).x);
    let log_pigment = log(max(pigment.xy,vec2f(.0001)))+delta;

    // Reserve at least four texels per cycle here. The sub-mm bands
    // belong to the fragment footprint, including on the stretched lip.
    let freq_a = 240.;
    let a = bcc_noise(p*freq_a,seed);
    let freq = mix(mix(vec2f(170),vec2f(55,224),smoothstep(314.,335.,rest.y)),
                   vec2f(256,95),lip);
    let b = bcc_noise(p*vec3f(freq,156),seed+1u);
    let pore = max(0.,-a.x)*(1.+.36*tzone)*(1.-.72*lid)*(1.-.87*lip);
    let strength = r.film.z*(.86+.32*aged);
    let grad = strength*(freq_a*(.215*pore+.055*ear+.135*stubble)*a.yz
               + freq*(.048+.052*aged+.065*lip)*b.yz);
    let oil = saturate(r.film.x+.27*tzone+.18*b.x-.16*spots-.22*ear);
    let residual = .15*strength*strength;
    let second = grad.xxy*grad.xyy+vec3f(residual,0,residual);
    return HH2_Atlas(vec4f(log_pigment,r.pigment.w,saturate(pore)),
                     vec4f(grad,oil,pigment.z),vec4f(second/HH2_MOMENT_SCALE,spots));
}

// Pack levels 0..3 into a 1536x1024 sheet. Reduce raw second moments
// independently of the mean, before forming the covariance at lookup.
// One bilinear read per wavelength retrieves both 64-entry profiles.
@fragment fn hh2_mips_fs(@builtin(position) px: vec4f) -> HH2_Atlas {
    let q = vec2i(px.xy);
    var a: HH2_Atlas;
    if q.x<1024 {
        return HH2_Atlas(textureLoad(BasePigment,q,0),textureLoad(BaseRelief,q,0),textureLoad(BaseMoments,q,0));
    }
    let offset = q-HH2_CAVITY_ORIGIN;
    if offset.y>=0 {
        if offset.x<64 && offset.y==0 {
            let pore = textureLoad(Cavity,vec2i(offset.x,0),0);
            let crease = textureLoad(Cavity,vec2i(offset.x,1),0);
            a.relief = vec4f(pore.xy,crease.xy);
            a.moments = vec4f(pore.z,crease.z,0,0);
        }
        return a;
    }
    let stride = select(2,select(4,8,q.y>=768),q.y>=512);
    let start = q-vec2i(1024,1024-2048/stride);
    if start.x>=1024/stride { return a; }
    for (var y=0;y<stride;y++) {
        for (var x=0;x<stride;x++) {
            let uv = start*stride+vec2i(x,y);
            a.pigment += textureLoad(BasePigment,uv,0);
            a.relief += textureLoad(BaseRelief,uv,0);
            a.moments += textureLoad(BaseMoments,uv,0);
        }
    }
    let w = 1./f32(stride*stride);
    return HH2_Atlas(a.pigment*w,a.relief*w,a.moments*w);
}
