// Upstream: https://github.com/AcademySoftwareFoundation/MaterialX/tree/8e36e88674888dabd9e8bda2cbe52554331f85d4
// libraries/pbrlib/genglsl/lib/mx_microfacet.glsl, mx_microfacet_diffuse.glsl,
// mx_microfacet_specular.glsl, mx_microfacet_sheen.glsl (same lib directory).
// libraries/pbrlib/genglsl/mx_oren_nayar_diffuse_bsdf.glsl, mx_sheen_bsdf.glsl,
// mx_dielectric_bsdf.glsl, mx_generalized_schlick_bsdf.glsl, mx_layer_bsdf.glsl,
// mx_translucent_bsdf.glsl (same genglsl directory).
// libraries/bxdf/open_pbr_surface.mtlx, libraries/stdlib/genglsl/lib/mx_math.glsl,
// source/MaterialXGenShader/GenOptions.h (default two Airy interference orders).
// Modified for Loft: WGSL, explicit light inputs, separate polarization returns.
// Copyright Contributors to the MaterialX Project
// SPDX-License-Identifier: Apache-2.0
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
// Unless required by applicable law or agreed to in writing, software distributed
// under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.
// Full license in the companion filament_brdf.wgsl, also redistributed here.

const MX_PI = 3.1415926535897932;
const MX_EPS = 1e-8;
const MX_C1 = 0.5 - 2.0/(3.0*MX_PI);
const MX_C2 = 2.0/3.0 - 28.0/(15.0*MX_PI);

// Positive view and light cosines. Returns the diffuse factor before NoL / pi.
fn mx_oren_nayar(nv: f32, nl: f32, lv: f32, rough: f32) -> f32 {
    let s = lv-nl*nv;
    let stinv = select(0.0,s/max(nl,nv),s > 0.0);
    let sigma2 = rough*rough;
    let a = 1.0-0.5*(sigma2/(sigma2+0.33));
    let b = 0.45*sigma2/(sigma2+0.09);
    return a+b*stinv;
}

fn mx_fujii_dir(c: f32, rough: f32) -> f32 {
    let a = 1.0/(1.0+MX_C1*rough);
    let si = sqrt(max(0.0,1.0-c*c));
    let g = si*(acos(clamp(c,-1.0,1.0))-si*c) + 2.0*((si/c)*(1.0-si*si*si)-si)/3.0;
    return a + (rough*a*g/MX_PI);
}

fn mx_eon(nv: f32, nl: f32, lv: f32, rough: f32, color: vec3f) -> vec3f {
    let s = lv-nl*nv;
    let stinv = select(s,s/max(nl,nv),s > 0.0);
    let a = 1.0/(1.0+MX_C1*rough);
    let single = color*a*(1.0+rough*stinv);
    let avg = a*(1.0+MX_C2*rough);
    let multi_color = color*color*avg/(1.0-color*max(0.0,1.0-avg));
    let multi = multi_color*max(MX_EPS,1.0-mx_fujii_dir(nv,rough))
                *max(MX_EPS,1.0-mx_fujii_dir(nl,rough))/max(MX_EPS,1.0-avg);
    return single + multi;
}

// Zeltner et al., Practical Multiple-Scattering Sheen Using Linearly
// Transformed Cosines. Fits as shipped in MaterialX (from tizian/ltc-sheen).
fn mx_sheen_dir(x: f32, y: f32) -> f32 {
    let s = y*(0.0206607+1.58491*y)/(0.0379424+y*(1.32227+y));
    let m = y*(-0.193854+y*(-1.14885+y*(1.7932-0.95943*y*y)))/(0.046391+y);
    let o = y*(0.000654023+(-0.0207818+0.119681*y)*y)/(1.26264+y*(-1.92021+y));
    let z = (x-m)/s;
    return exp(-0.5*z*z)/(s*sqrt(2.0*MX_PI))+o;
}

fn mx_sheen(n: vec3f, v: vec3f, l: vec3f, rough: f32) -> vec2f {
    let x = clamp(dot(n,v),MX_EPS,1.0);
    let y = clamp(rough,0.01,1.0);
    let a = (2.58126*x+0.813703*y)*y/(1.0+0.310327*x*x+2.60994*x*y);
    let b = sqrt(1.0-x)*(y-1.0)*y*y*y/(0.0000254053+1.71228*x-1.71506*x*y+1.34174*y*y);
    var tangent = v-n*x;
    let len2 = dot(tangent,tangent);
    if len2 > 0.0 {
        tangent *= inverseSqrt(len2);
    } else {
        let sign_z = select(1.0,-1.0,n.z < 0.0);
        let k = -1.0/(sign_z+n.z);
        tangent = vec3f(1.0+sign_z*n.x*n.x*k,sign_z*n.x*n.y*k,-sign_z*n.x);
    }
    let w = transpose(mat3x3f(tangent,cross(n,tangent),n))*l;
    let wo = vec3f(a*w.x+b*w.z,a*w.y,w.z);
    let jacobian = a/dot(wo,wo);
    let dir_albedo = mx_sheen_dir(x,y);
    // The LTC density includes NoL. The second return attenuates the substrate.
    return vec2f(dir_albedo*max(wo.z,0.0)/MX_PI*jacobian*jacobian,dir_albedo);
}

fn mx_ggx_albedo(nv: f32, alpha: f32, f0: vec3f, f90: vec3f) -> vec3f {
    let x = nv;
    let y = alpha;
    let x2 = x*x;
    let y2 = y*y;
    let r = vec4f(0.1003,0.9345,1.0,1.0)
        + vec4f(-0.6303,-2.323,-1.765,0.2281)*x
        + vec4f(9.748,2.229,8.263,15.94)*y
        + vec4f(-2.038,-3.748,11.53,-55.83)*x*y
        + vec4f(29.34,1.424,28.96,13.08)*x2
        + vec4f(-8.245,-0.7684,-7.507,41.26)*y2
        + vec4f(-26.44,1.436,-36.11,54.9)*x2*y
        + vec4f(19.99,0.2913,15.86,300.2)*x*y2
        + vec4f(-5.448,0.6286,33.37,-285.1)*x2*y2;
    let ab = saturate(r.xy/r.zw);
    return f0*ab.x+f90*ab.y;
}

fn mx_dielectric(c: f32, ior: f32) -> f32 {
    let g2 = ior*ior+c*c-1.0;
    if g2 < 0.0 { return 1.0; }
    let g = sqrt(g2);
    let a = (g-c)/(g+c);
    let b = ((g+c)*c-1.0)/((g-c)*c+1.0);
    return 0.5*a*a*(1.0+b*b);
}

fn mx_dielectric_polarized(c: f32, ior: f32) -> vec2f {
    let c2 = saturate(c)*saturate(c);
    let s2 = 1.0-c2;
    let t0 = max(ior*ior-s2,0.0);
    let t1 = t0+c2;
    let t2 = 2.0*sqrt(t0)*c;
    let rs = (t1-t2)/(t1+t2);
    let t3 = c2*t0+s2*s2;
    let t4 = t2*s2;
    return vec2f(rs*(t3-t4)/(t3+t4),rs);
}

struct MxPolarization { p: vec3f, s: vec3f }

fn mx_conductor_polarized(c: f32, n: vec3f, k: vec3f) -> MxPolarization {
    let c2 = saturate(c)*saturate(c);
    let s2 = 1.0-c2;
    let n2 = n*n;
    let k2 = k*k;
    let t0 = n2-k2-s2;
    let ab2 = sqrt(t0*t0+4.0*n2*k2);
    let t1 = ab2+c2;
    let t2 = 2.0*sqrt(max(0.5*(ab2+t0),vec3f(0)))*c;
    let rs = (t1-t2)/(t1+t2);
    let t3 = c2*ab2+s2*s2;
    let t4 = t2*s2;
    return MxPolarization(rs*(t3-t4)/(t3+t4),rs);
}

fn mx_conductor_phase(c: f32, eta1: f32, eta2: vec3f, kappa2: vec3f) -> MxPolarization {
    let k = kappa2/eta2;
    let e2 = eta2*eta2;
    let a = e2*(1.0-k*k)-eta1*eta1*(1.0-c*c);
    let twice = 2.0*e2*k;
    let b = sqrt(a*a+twice*twice);
    let u = sqrt((a+b)*0.5);
    let v = max(vec3f(0),sqrt((b-a)*0.5));
    let ec = eta1*c;
    let t = e2*(1.0+k*k)*c;
    let phi_s = atan2(2.0*eta1*v*c,u*u+v*v-ec*ec);
    let phi_p = atan2(2.0*eta1*e2*c*(2.0*k*u-(1.0-k*k)*v),t*t-eta1*eta1*(u*u+v*v));
    return MxPolarization(phi_p,phi_s);
}

fn mx_sensitivity(opd: f32, shift: vec3f) -> vec3f {
    let phase = 2.0*MX_PI*opd;
    let val = vec3f(5.4856e-13,4.4201e-13,5.2481e-13);
    let pos = vec3f(1.6810e6,1.7953e6,2.2084e6);
    let variance = vec3f(4.3278e9,9.3046e9,6.6121e9);
    var xyz = val*sqrt(2.0*MX_PI*variance)*cos(pos*phase+shift)*exp(-variance*phase*phase);
    xyz.x += 9.7470e-14*sqrt(2.0*MX_PI*4.5282e9)*cos(2.2399e6*phase+shift.x)*exp(-4.5282e9*phase*phase);
    return xyz/1.0685e-7;
}

fn mx_airy_series(r12: f32, r23: vec3f, opd: f32, phase: vec3f) -> vec3f {
    let t = 1.0-r12;
    let r = sqrt(max(r12*r23,vec3f(0)));
    let dc = t*t*r23/(1.0-r12*r23);
    var intensity = r12+dc;
    var cm = dc-t;
    for (var m = 1u; m <= 2u; m++) {
        cm *= r;
        intensity += cm*(2.0*mx_sensitivity(f32(m)*opd,f32(m)*phase));
    }
    return intensity;
}

// Complete Airy series for the physical (dielectric/conductor) and Schlick
// substrate closures. Schlick's OpenPBR defaults are F82=F90=1, exponent 5.
// Physical substrates take complex IOR eta3,k3; a dielectric has k3=0.
fn mx_thin_film(c: f32, nm: f32, film_ior: f32, eta3: vec3f, k3: vec3f,
                schlick: bool, f0: vec3f) -> vec3f {
    let eta2 = max(film_ior,1.0);
    let ct = sqrt(1.0-(1.0-c*c)/(eta2*eta2));
    var r12 = mx_dielectric_polarized(c,eta2);
    if ct <= 0.0 { r12 = vec2f(1.0); }
    let phi21 = vec2f(select(MX_PI,0.0,c < cos(atan(eta2))),MX_PI);
    var refl: MxPolarization;
    var phase: MxPolarization;
    if schlick {
        let f = 0.5*mix(f0,vec3f(1),pow(1.0-saturate(ct),5.0));
        let root = sqrt(clamp(f0,vec3f(0.01),vec3f(0.99)));
        let ior = (1.0+root)/(1.0-root);
        let p = select(vec3f(0),vec3f(MX_PI),ior < vec3f(eta2));
        refl = MxPolarization(f,f);
        phase = MxPolarization(p,p);
    } else {
        refl = mx_conductor_polarized(ct,eta3/eta2,k3/eta2);
        phase = mx_conductor_phase(ct,eta2,eta3,k3);
    }
    let opd = 2.0*eta2*ct*(nm*1.0e-9);
    let parallel = mx_airy_series(r12.x,refl.p,opd,phase.p+phi21.x);
    let perpendicular = mx_airy_series(r12.y,refl.s,opd,phase.s+phi21.y);
    let xyz_to_rgb = mat3x3f(vec3f(2.3706743,-0.5138850,0.0052982),
                              vec3f(-0.9000405,1.4253036,-0.0146949),
                              vec3f(-0.4706338,0.0885814,1.0093968));
    return saturate(xyz_to_rgb*(0.5*(parallel+perpendicular)));
}

fn mx_layer(top: vec3f, throughput: vec3f, base: vec3f) -> vec3f {
    return top + base*throughput;
}

fn mx_thin_walled(n: vec3f, v: vec3f, l: vec3f, base: vec3f, rough: f32, g: f32) -> vec3f {
    let nv = clamp(dot(n,v),MX_EPS,1.0);
    let nl = max(0.0,dot(n,l));
    let lv = clamp(dot(l,v),MX_EPS,1.0);
    let r = base * (mx_oren_nayar(nv,max(nl,MX_EPS),lv,rough)*nl/MX_PI);
    let t = base * (max(0.0,dot(-n,l))/MX_PI);
    return mix(r,t,0.5+0.5*g);
}

fn mx_surface_fresnel(c: f32, nm: f32, metal: bool, f0: vec3f) -> vec3f {
    if nm > 0.0 {
        return mx_thin_film(c,nm,1.4,vec3f(1.5),vec3f(0),metal,f0);
    }
    if metal { return mix(f0, vec3f(1), pow(1.0-saturate(c),5.0)); }
    return vec3f(mx_dielectric(c,1.5));
}

struct MxLobe { response: vec3f, throughput: vec3f }

fn mx_surface_gloss(nv: f32, nl: f32, vh: f32, nh: f32, a: f32, nm: f32,
                    metal: bool, f0: vec3f) -> MxLobe {
    let avg_f0 = mx_surface_fresnel(1.0,nm,metal,f0);
    let fss = avg_f0+(1.0-avg_f0)*(1.0/21.0);
    let ess = mx_ggx_albedo(nv,a,vec3f(1),vec3f(1)).x;
    let comp = 1.0+fss*((1.0-ess)/ess);
    let dir = mx_ggx_albedo(nv,a,f0,vec3f(1))*comp;
    let throughput = 1.0-select(dir,vec3f(dot(dir,vec3f(1.0/3.0))),metal);
    var response = vec3f(0);
    if nl > 0.0 {
        let a2 = a*a;
        let denom = (1.0-nh*nh)/a2+nh*nh;
        let d = 1.0/(MX_PI*a2*denom*denom);
        let ggx_l = sqrt(a2+(1.0-a2)*nl*nl);
        let ggx_v = sqrt(a2+(1.0-a2)*nv*nv);
        let g2 = 2.0*nl*nv/(ggx_l*nv+ggx_v*nl);
        response = d*mx_surface_fresnel(vh,nm,metal,f0)*g2*comp/(4.0*nv);
    }
    return MxLobe(response,throughput);
}

// OpenPBR 1.1.2 direct-light graph subset: dielectric over EON / thin-walled
// subsurface, metal mixture, then the Zeltner fuzz layer. nm==0 disables the
// film. Unit n faces v; returns f*cos for one unit of incident radiance.
fn mx_surface(n: vec3f, v: vec3f, l: vec3f, base: vec3f, rough: f32, metal: f32,
              sheen: f32, leaf: f32, film_nm: f32) -> vec3f {
    let nv = clamp(dot(n,v),MX_EPS,1.0);
    let nl = saturate(dot(n,l));
    let lv = clamp(dot(l,v),MX_EPS,1.0);
    let a = clamp(rough*rough,MX_EPS,1.0);
    var nh = 0.0;
    var vh = 0.0;
    if nl > 0.0 {
        let h = normalize(l+v);
        nh = saturate(dot(n,h));
        vh = clamp(dot(v,h),MX_EPS,1.0);
    }
    var response = vec3f(0);
    if metal < 1.0 {
        let diffuse = mx_eon(nv,max(nl,MX_EPS),lv,rough,base)*(nl/MX_PI);
        let slab = mix(diffuse,mx_thin_walled(n,v,l,base,rough,0.0),leaf);
        let spec = mx_surface_gloss(nv,nl,vh,nh,a,film_nm,false,vec3f(0.04));
        response = (1.0-metal)*mx_layer(spec.response,spec.throughput,slab);
    }
    if metal > 0.0 {
        response += metal*mx_surface_gloss(nv,nl,vh,nh,a,film_nm,true,base).response;
    }
    if sheen > 0.0 {
        let fuzz = mx_sheen(n,v,l,rough);
        response = mx_layer(vec3f(sheen*fuzz.x),vec3f(1.0-sheen*fuzz.y),response);
    }
    return response;
}
