// SPDX-License-Identifier: Apache-2.0
// Loft adaptation of AcademySoftwareFoundation/MaterialX, libraries/pbrlib
// (mx_microfacet_diffuse, mx_microfacet_specular, mx_microfacet_sheen),
// https://github.com/AcademySoftwareFoundation/MaterialX and OpenPBR Surface,
// https://academysoftwarefoundation.github.io/OpenPBR/.
// Zeltner et al., LTC sheen fits: https://github.com/tizian/ltc-sheen
// Filament DFG multiscatter: https://google.github.io/filament/Filament.html
// Copyright 2015 The Android Open Source Project. Licensed under the Apache
// License, Version 2.0, https://www.apache.org/licenses/LICENSE-2.0
//
// Radiance convention. Unit V and L point away from the interaction, in a
// right-handed tangent frame. Orient N toward V on either side of a sheet.
// eval returns f (1/sr); sample.weight includes |N.L| / solid-angle pdf.
// Layer attenuation uses outgoing directional albedo, as in MaterialX. This
// directional approximation is for eye paths, not bidirectional adjoint MIS.
const OP_PI = 3.14159265359;
const OP_TAU = 6.28318530718;
struct OpenPbrParams {
    base_color: vec3f, metallic: f32,
    diffuse_roughness: f32, roughness_x: f32, roughness_y: f32, specular_weight: f32,
    ior: f32, transmission: f32, transmission_color: vec3f,
    subsurface_weight: f32, subsurface_color: vec3f, subsurface_radius_m: vec3f,
    sheen_color: vec3f, sheen_weight: f32, sheen_roughness: f32, sheen_ltc: bool,
    coat_weight: f32, coat_roughness: f32, coat_ior: f32, film_ior: f32, film_nm: f32,
    specular_color: vec3f, coat_darkening: f32, coat_normal: vec3f,
    subsurface_anisotropy: f32, opacity: f32, transmission_dispersion: f32,
}
struct OpenPbrBsdf {
    p: OpenPbrParams, v: vec3f, alpha: vec2f, f0: vec3f, compensation: vec3f,
    diffuse_scale: vec3f, coat_pass: vec3f, sheen_pass: vec3f, sheen_scale: vec3f,
    // Mixture probabilities: base GGX, coat GGX, transmitted cosine, reflected cosine.
    probabilities: vec4f,
    base_darkening: vec3f, conductor: vec3f,
}
struct OpenPbrSample { wi: vec3f, weight: vec3f, pdf: f32 }
alias loft_type_OpenPbrParams = OpenPbrParams;
alias loft_type_OpenPbrBsdf = OpenPbrBsdf;
alias loft_type_OpenPbrSample = OpenPbrSample;

// Isotropize tangent slope covariance, then add it to squared GGX alpha.
fn openpbr_fold_slope_variance(roughness: f32, slope_var_trace: f32) -> f32 {
    if slope_var_trace <= 0.0 { return roughness; }
    let alpha = roughness * roughness;
    return sqrt(sqrt(alpha * alpha + 0.5 * slope_var_trace));
}

// Fragment-only small-tilt fit. Call in uniform control flow on a unit normal.
fn openpbr_specular_aa(n: vec3f, roughness: f32, strength: f32) -> f32 {
    let dx = dpdx(n);
    let dy = dpdy(n);
    if strength <= 0.0 { return roughness; }
    let trace = (dot(dx, dx) + dot(dy, dy)) / 12.0;
    return openpbr_fold_slope_variance(roughness, trace * saturate(strength));
}

fn openpbr_defaults() -> OpenPbrParams {
    return OpenPbrParams(vec3f(0.8), 0, 0, 0.4, 0.4, 1, 1.5, 0, vec3f(1),
                         0, vec3f(0.8), vec3f(0.001),
                         vec3f(1), 0, 0.5, false, 0, 0.15, 1.5, 1.4, 0,
                         vec3f(1), 0, vec3f(0,0,1), 0, 1, 0);
}
fn openpbr_frame(n: vec3f, tangent: vec3f) -> mat3x3f {
    let projected = tangent - n*dot(n,tangent);
    let fallback = cross(select(vec3f(0,0,1),vec3f(0,1,0),abs(n.z)>0.9),n);
    let t = normalize(select(fallback,projected,dot(projected,projected)>1e-10));
    return mat3x3f(t,cross(n,t),n);
}
fn op_eon_albedo(cosine: f32, rough: f32, a: f32) -> f32 {
    let mu = saturate(cosine);
    let s = sqrt(max(0.0, 1.0-mu*mu));
    // (1-s^3)/mu = mu*(1+s+s^2)/(1+s), including the grazing limit.
    let g = s*(acos(mu)-s*mu) + (2.0/3.0)*s*(mu*(1.0+s+s*s)/(1.0+s)-1.0);
    return a*(1.0+rough*g/OP_PI);
}
// Exact directional and average Fujii albedos, Portsmouth, Kutz & Hill (2024 preprint).
fn eval_eon_diffuse(v: vec3f, l: vec3f, color: vec3f, rough: f32) -> vec3f {
    if min(v.z,l.z)<=0.0 { return vec3f(0); }
    let a = 1.0/(1.0+(0.5-2.0/(3.0*OP_PI))*rough);
    let s = dot(l.xy,v.xy);
    let single = a*(1.0+rough*select(s,s/max(v.z,l.z),s>0.0));
    let avg = a*(1.0+(2.0/3.0-28.0/(15.0*OP_PI))*rough);
    let multiple = color*color*avg/(1.0-color*(1.0-avg));
    let lost = (1.0-op_eon_albedo(v.z,rough,a))*(1.0-op_eon_albedo(l.z,rough,a));
    return (color*single+multiple*(lost/max(1.0-avg,1e-7)))/OP_PI;
}
fn op_f0(eta: f32) -> f32 {
    let r = (eta-1.0)/(eta+1.0);
    return r*r;
}
fn op_schlick(f0: vec3f, vh: f32) -> vec3f {
    return mix(f0,vec3f(1),pow(saturate(1.0-vh),5.0));
}
// OpenPBR F82 tint preserves F0 and F90, and targets tint * Schlick at 1/7.
fn op_f82_fresnel(f0: vec3f, tint: vec3f, vh: f32) -> vec3f {
    const edge = 1.0/7.0;
    let c = saturate(vh);
    let bump = c*pow(1.0-c,6.0)/(edge*pow(1.0-edge,6.0));
    return saturate(op_schlick(f0,c)-bump*(1.0-tint)*op_schlick(f0,edge));
}
fn op_base_fresnel(s: OpenPbrBsdf, vh: f32) -> vec3f {
    let p = s.p;
    if all(p.specular_color==vec3f(1)) {
        return op_schlick(s.f0,vh)*s.compensation;
    }
    // Both populations share the GGX NDF. Their tint curves differ.
    let dielectric = mix(vec3f(op_f0(p.ior)),p.specular_color,pow(saturate(1.0-vh),5.0));
    return (s.compensation-s.conductor)*dielectric
         + s.conductor*op_f82_fresnel(p.base_color,p.specular_color,vh);
}
fn op_d(h: vec3f, a: vec2f) -> f32 {
    let scaled = vec3f(h.xy/a,h.z);
    let q = dot(scaled,scaled);
    return 1.0/(OP_PI*a.x*a.y*q*q);
}
fn op_mask(w: vec3f, a: vec2f) -> f32 { return length(vec3f(a*w.xy,w.z)); }
fn op_dv(v: vec3f, l: vec3f, h: vec3f, a: vec2f) -> f32 {
    return 0.5*op_d(h,a)/(op_mask(v,a)*l.z+op_mask(l,a)*v.z);
}
// Filament / Turquin uses the white single-scatter integral. In F0/F90
// coordinates it is R+G (Filament's multiscatter packing stores it in G).
fn energy_compensation(dfg: vec2f, f0: vec3f) -> vec3f {
    return 1.0+f0*(1.0/max(dfg.x+dfg.y,1e-5)-1.0);
}
fn eval_multiscatter_ggx(v: vec3f, l: vec3f, alpha: vec2f, f0: vec3f, compensation: vec3f) -> vec3f {
    if min(v.z,l.z)<=0.0 { return vec3f(0); }
    let h = normalize(v+l);
    return op_dv(v,l,h,alpha)*op_schlick(f0,dot(v,h))*compensation;
}
// Dupuy & Benyoub spherical-cap sampler for visible GGX normals.
fn op_vndf(v: vec3f, a: vec2f, u: vec2f) -> vec3f {
    let wh = normalize(vec3f(a*v.xy,v.z));
    let z = 1.0-u.y*(1.0+wh.z);
    let angle = OP_TAU*u.x;
    let cap = vec3f(vec2f(cos(angle),sin(angle))*sqrt(max(0.0,1.0-z*z)),z)+wh;
    return normalize(vec3f(a*cap.xy,max(cap.z,1e-10)));
}
fn op_vndf_pdf(v: vec3f, l: vec3f, a: vec2f) -> f32 {
    return op_d(normalize(v+l),a)/(2.0*(v.z+op_mask(v,a)));
}
fn op_qmc(i: u32, count: u32) -> vec2f {
    return vec2f(fract((f32(i)+0.5)*0.618033989),(f32(i)+0.5)/f32(count));
}
fn op_ratio(v: vec3f, l: vec3f, a: vec2f) -> f32 {
    return l.z*(v.z+op_mask(v,a))/(v.z*op_mask(l,a)+l.z*op_mask(v,a));
}
// An isotropic table has no view azimuth. Integrate the actual stretched lobe
// for unequal axes once per hit; its eval and PDF retain both slope widths.
fn op_aniso_dfg(v: vec3f, a: vec2f) -> vec2f {
    var sum = vec2f(0);
    for (var i=0u;i<128u;i++) {
        let h = op_vndf(v,a,op_qmc(i,128u));
        let l = reflect(-v,h);
        if l.z>0.0 {
            let fc = pow(saturate(1.0-dot(v,h)),5.0);
            sum += vec2f(1.0-fc,fc)*op_ratio(v,l,a);
        }
    }
    return sum/128.0;
}

// Belcour–Barla Fourier-domain spectral integration, MaterialX Gaussian
// sensitivity fits. OPD in nm, scaled to micrometres for float precision.
fn op_sensitivity(opd_nm: f32) -> vec3f {
    let phase = OP_TAU*opd_nm*0.001;
    let variance = vec3f(0.0043278,0.0093046,0.0066121);
    var xyz = vec3f(0.54856,0.44201,0.52481)*sqrt(OP_TAU*variance)
            *cos(vec3f(1.6810,1.7953,2.2084)*phase)*exp(-variance*phase*phase);
    xyz.x += 0.097470*sqrt(OP_TAU*0.0045282)*cos(2.2399*phase)*exp(-0.0045282*phase*phase);
    // Matrix columns transform equal-energy XYZ to linear RGB.
    return mat3x3f(vec3f(2.370674,-0.513885,0.005298),vec3f(-0.900041,1.425304,-0.014695),
                   vec3f(-0.470634,0.088581,1.009397))*(xyz/0.10685);
}
// Each component is a signed field reflection coefficient (s and p).
fn op_interface(n1: f32, n2: f32, c1: f32, c2: f32) -> vec2f {
    let u = vec2f(n1*c1,n2*c1);
    let w = vec2f(n2*c2,n1*c2);
    return (u-w)/max(u+w,vec2f(1e-8));
}
fn op_coat_fresnel(p: OpenPbrParams, vh: f32) -> vec3f {
    let c = saturate(vh);
    let sin2 = 1.0-c*c;
    let c3 = sqrt(max(0.0,1.0-sin2/(p.coat_ior*p.coat_ior)));
    if p.film_nm<=0.0 {
        let r = op_interface(1.0,p.coat_ior,c,c3);
        return vec3f(0.5*dot(r,r));
    }
    let c2 = sqrt(max(0.0,1.0-sin2/(p.film_ior*p.film_ior)));
    let r12 = op_interface(1.0,p.film_ior,c,c2);
    let r23 = op_interface(p.film_ior,p.coat_ior,c2,c3);
    let q = -r12*r23;
    let dc_transmission = (1.0-r12*r12)*(1.0-r23*r23)/max(vec2f(1e-7),1.0-q*q);
    let opd = 2.0*p.film_ior*c2*p.film_nm;
    var rgb = vec3f(1.0-0.5*(dc_transmission.x+dc_transmission.y));
    var coeff = dc_transmission;
    for (var m=1;m<=3;m++) {
        coeff *= q;
        rgb -= (coeff.x+coeff.y)*op_sensitivity(f32(m)*opd);
    }
    return saturate(rgb);
}
fn op_coat_albedo(p: OpenPbrParams, v: vec3f) -> vec3f {
    let a = vec2f(max(0.001,p.coat_roughness*p.coat_roughness));
    var sum = vec3f(0);
    for (var i=0u;i<48u;i++) {
        let h = op_vndf(v,a,op_qmc(i,48u));
        let l = reflect(-v,h);
        if l.z>0.0 { sum += op_coat_fresnel(p,dot(v,h))*op_ratio(v,l,a); }
    }
    return sum/48.0;
}

// Converts base-local directions to the isotropic coat frame. The identity
// path leaves the old GGX sample sequence and projection unchanged.
fn op_coat_frame(p: OpenPbrParams) -> mat3x3f {
    return openpbr_frame(p.coat_normal,vec3f(1,0,0));
}
fn op_has_separate_coat(p: OpenPbrParams) -> bool {
    return p.coat_weight>0.0 && any(p.coat_normal!=vec3f(0,0,1));
}
fn op_coat_darkening(p: OpenPbrParams, lut: texture_2d<f32>, coat_vz: f32) -> vec3f {
    let eta = max(1.0,p.coat_ior);
    // d'Eon's hemisphere-average Fresnel fit for IOR 1–3.
    let e = min(eta,3.0);
    let average = max(0.0,log((10893.0*e-1438.2)/(-774.4*e*e+10212.0*e+1.0)));
    let kr = 1.0-(1.0-average)/(eta*eta);
    let rough = sqrt(p.roughness_x*p.roughness_y);
    let fd = op_f0(p.ior);
    let dw = saturate(p.specular_weight*fd);
    let rb = mix(mix(1.0,rough,dw),rough,p.metallic);
    let k = mix(op_coat_fresnel(p,coat_vz),vec3f(kr),rb);
    let dfg = dfg_lookup(lut,1.0,rough).rg;
    let dielectric = saturate(p.specular_weight*(fd*dfg.x+p.specular_color*dfg.y)
                                *energy_compensation(dfg,vec3f(fd)));
    let medium = mix(mix(p.base_color,p.subsurface_color,p.subsurface_weight),
                     p.transmission_color,p.transmission);
    let metal = saturate((p.base_color*dfg.x+dfg.y)*energy_compensation(dfg,p.base_color));
    let base = saturate(mix(mix(medium,vec3f(1),dielectric),metal,p.metallic));
    let delta = (1.0-k)/max(vec3f(1e-7),1.0-base*k);
    return mix(vec3f(1),delta,saturate(p.coat_weight*p.coat_darkening));
}

// Henyey–Greenstein density in solid angle.
fn op_hg_phase(cosine: f32, anisotropy: f32) -> f32 {
    let g = clamp(anisotropy,-0.9,0.9);
    return (1.0-g*g)/(4.0*OP_PI*pow(1.0+g*g-2.0*g*clamp(cosine,-1.0,1.0),1.5));
}

fn op_zeltner_albedo(x: f32, y: f32) -> f32 {
    let s = y*(0.0206607+1.58491*y)/(0.0379424+y*(1.32227+y));
    let m = y*(-0.193854+y*(-1.14885+y*(1.7932-0.95943*y*y)))/(0.046391+y);
    let o = y*(0.000654023+(-0.0207818+0.119681*y)*y)/(1.26264+y*(-1.92021+y));
    let z = (x-m)/s;
    return saturate(exp(-0.5*z*z)/(s*sqrt(OP_TAU))+o);
}
// Charlie / Neubelt and Zeltner et al.'s multiple-scattering LTC are
// distinct microfiber models. The LTC is normalized in projected solid angle.
fn eval_sheen(s: OpenPbrBsdf, l: vec3f) -> vec3f {
    if l.z<=0.0 { return vec3f(0); }
    let r = max(s.p.sheen_roughness,0.05);
    let v = s.v;
    if s.p.sheen_ltc {
        let x = v.z;
        let a = (2.58126*x+0.813703*r)*r/(1.0+0.310327*x*x+2.60994*x*r);
        let b = sqrt(1.0-x)*(r-1.0)*r*r*r/(0.0000254053+1.71228*x-1.71506*x*r+1.34174*r*r);
        let axis = select(vec2f(1,0),v.xy/max(length(v.xy),1e-8),length(v.xy)>1e-8);
        let q = vec3f(a*dot(l.xy,axis)+b*l.z,a*dot(l.xy,vec2f(-axis.y,axis.x)),l.z);
        let w = a/dot(q,q);
        return s.sheen_scale*(w*w/OP_PI);
    }
    let h = normalize(v+l);
    let inv = 1.0/r;
    let d = (2.0+inv)*pow(max(0.0,1.0-h.z*h.z),0.5*inv)/OP_TAU;
    return s.sheen_scale*(d/(4.0*(v.z+l.z-v.z*l.z)));
}

// Normalized Burley (2015) BSSRDF area density, in m^-2, for r>0.
// The origin is integrably singular. Integrate/sample the disk, not its center.
// For spatial transport, convolve incoming diffuse irradiance with this kernel
// before evaluating the diffuse substrate. Each RGB channel may have its own d.
fn burley_diffusion_profile(radius_m: f32, distance_m: vec3f) -> vec3f {
    let r = max(radius_m,1e-12);
    let d = max(distance_m,vec3f(1e-12));
    return (exp(-r/d)+exp(-r/(3.0*d)))/(8.0*OP_PI*d*r);
}
// In radial measure, 2 pi r R(r) is a 1:3 mixture of exponential densities.
fn burley_sample_radius(distance_m: f32, u: vec2f) -> f32 {
    return -distance_m*select(3.0,1.0,u.x<0.25)*log(max(1e-8,1.0-u.y));
}

fn op_luma(c: vec3f) -> f32 { return dot(c,vec3f(0.2126,0.7152,0.0722)); }
// Prepare once per shading point / path vertex. All subsequent light samples
// use these same data. All colors/weights/roughnesses are linear in [0,1],
// dielectric indices >=1, axes are perceptual roughness (squared exactly once).
fn openpbr_prepare(p: OpenPbrParams, v: vec3f, lut: texture_2d<f32>) -> OpenPbrBsdf {
    var s: OpenPbrBsdf;
    s.p = p;
    s.v = v;
    s.alpha = max(vec2f(0.001),vec2f(p.roughness_x*p.roughness_x,p.roughness_y*p.roughness_y));
    var dfg = dfg_lookup(lut,v.z,p.roughness_x).rg;
    if s.alpha.x!=s.alpha.y { dfg = op_aniso_dfg(v,s.alpha); }
    let fd = vec3f(op_f0(p.ior));
    let cd = energy_compensation(dfg,fd);
    let cm = energy_compensation(dfg,p.base_color);
    let dw = select(0.0,p.specular_weight,p.ior>1.0);
    let dielectric = (1.0-p.metallic)*dw*cd;
    let conductor = p.metallic*cm;
    // Both populations have the same NDF: combine the two compensated
    // Schlick bases without applying dielectric absorption to the conductors.
    s.compensation = dielectric+conductor;
    s.conductor = conductor;
    s.f0 = (dielectric*fd+conductor*p.base_color)/max(s.compensation,vec3f(1e-8));
    s.diffuse_scale = (1.0-p.metallic)*(1.0-saturate(dw*(fd*dfg.x+p.specular_color*dfg.y)*cd));
    s.coat_pass = vec3f(1);
    s.base_darkening = vec3f(1);
    if p.coat_weight>0.0 {
        var cv = v;
        if op_has_separate_coat(p) { cv = transpose(op_coat_frame(p))*v; }
        if cv.z>0.0 { s.coat_pass -= p.coat_weight*saturate(op_coat_albedo(p,cv)); }
        if p.coat_darkening>0.0 { s.base_darkening = op_coat_darkening(p,lut,cv.z); }
    }
    s.sheen_pass = vec3f(1);
    if p.sheen_weight>0.0 {
        let rough = max(0.05,p.sheen_roughness);
        let tint = p.sheen_weight*p.sheen_color;
        if p.sheen_ltc {
            s.sheen_scale = tint*op_zeltner_albedo(v.z,rough);
            s.sheen_pass -= s.sheen_scale;
        } else {
            let e = dfg_lookup(lut,v.z,rough).b;
            s.sheen_scale = tint/max(1.0,e);
            s.sheen_pass -= s.sheen_scale*e;
        }
    }
    let lower = s.sheen_pass*s.coat_pass*s.base_darkening;
    // Schlick's directional integral is a proposal weight for tinted metal.
    // The sampler and its PDF use the same mixture; evaluation uses the F82 curve.
    let base_spec = (s.f0*dfg.x+dfg.y)*s.compensation;
    let diffuse = lower*s.diffuse_scale;
    let front_color = mix(p.base_color,p.subsurface_color,p.subsurface_weight);
    let wt = vec4f(op_luma(lower*base_spec),op_luma(s.sheen_pass*(1.0-s.coat_pass)),
        op_luma(diffuse*p.transmission*p.transmission_color),
        op_luma(diffuse*(1.0-p.transmission)*front_color+(1.0-s.sheen_pass)));
    let total = dot(wt,vec4f(1));
    s.probabilities = select(vec4f(0,0,0,1),wt/max(total,1e-12),total>1e-12);
    return s;
}
// The same-point reflection/transmission term. A spatial integrator adds
// openpbr_bssrdf over the incident patch in area measure.
fn openpbr_eval_local(s: OpenPbrBsdf, l: vec3f) -> vec3f {
    let p = s.p;
    if s.v.z<=0.0 || l.z==0.0 { return vec3f(0); }
    let separate = op_has_separate_coat(p);
    var base = vec3f(0);
    var transmitted = vec3f(0);
    if l.z<0.0 {
        // The two-sided sheet scatters into its opposite hemisphere.
        transmitted = s.sheen_pass*s.coat_pass*s.diffuse_scale*p.transmission
                    *eval_eon_diffuse(s.v,-l,p.transmission_color,p.diffuse_roughness)*s.base_darkening;
        if p.subsurface_anisotropy!=0.0 {
            let g = clamp(p.subsurface_anisotropy,-0.9,0.9);
            // Blend in a projected phase density. The cosine floor bounds the
            // grazing weight without increasing its solid-angle integral.
            let phase = op_hg_phase(dot(-s.v,l),g)/max(abs(l.z),0.05);
            let scattered = s.sheen_pass*s.coat_pass*s.diffuse_scale*p.transmission
                          *p.transmission_color*s.base_darkening*phase;
            transmitted = mix(transmitted,scattered,abs(g));
        }
        if !separate { return transmitted; }
    } else {
        let diffuse = s.diffuse_scale*((1.0-p.transmission)*(1.0-p.subsurface_weight))
                    *eval_eon_diffuse(s.v,l,p.base_color,p.diffuse_roughness);
        let h = normalize(s.v+l);
        var glossy: vec3f;
        if all(p.specular_color==vec3f(1)) {
            glossy = eval_multiscatter_ggx(s.v,l,s.alpha,s.f0,s.compensation);
        } else {
            glossy = op_dv(s.v,l,h,s.alpha)*op_base_fresnel(s,dot(s.v,h));
        }
        base = s.coat_pass*(diffuse+glossy)*s.base_darkening;
    }
    if p.coat_weight>0.0 {
        var cv = s.v;
        var cl = l;
        var projection = 1.0;
        if separate {
            let frame = transpose(op_coat_frame(p));
            cv = frame*s.v;
            cl = frame*l;
            // The API returns f in base projected measure, even for a tilted coat.
            projection = max(0.0,cl.z)/abs(l.z);
        }
        if min(cv.z,cl.z)>0.0 {
            let h = normalize(cv+cl);
            let a = vec2f(max(0.001,p.coat_roughness*p.coat_roughness));
            base += p.coat_weight*op_dv(cv,cl,h,a)*op_coat_fresnel(p,dot(cv,h))*projection;
        }
    }
    var result = s.sheen_pass*base;
    if l.z<0.0 { return result+transmitted; }
    if p.sheen_weight>0.0 { result += eval_sheen(s,l); }
    return result;
}
// Separable normalized diffusion with a Lambertian exit. The caller supplies
// the distance between surface points in metres and transports light between
// them. Each RGB radius is Burley's diffusion length d, in metres.
fn op_subsurface_integral(s: OpenPbrBsdf, l: vec3f) -> vec3f {
    if min(s.v.z,l.z)<=0.0 { return vec3f(0); }
    return s.sheen_pass*s.coat_pass*s.diffuse_scale*((1.0-s.p.transmission)*s.p.subsurface_weight/OP_PI)
         *s.p.subsurface_color*s.base_darkening;
}
fn openpbr_bssrdf(s: OpenPbrBsdf, l: vec3f, separation_m: f32) -> vec3f {
    return op_subsurface_integral(s,l)*burley_diffusion_profile(separation_m,s.p.subsurface_radius_m);
}
// Directional evaluation marginalizes the spatial profile under locally
// uniform illumination. sample and pdf share precisely this angular measure.
fn openpbr_eval(s: OpenPbrBsdf, l: vec3f) -> vec3f {
    return openpbr_eval_local(s,l)+op_subsurface_integral(s,l);
}
fn openpbr_pdf(s: OpenPbrBsdf, l: vec3f) -> f32 {
    let w = s.probabilities;
    if s.v.z<=0.0 { return 0.0; }
    let a = vec2f(max(0.001,s.p.coat_roughness*s.p.coat_roughness));
    if !op_has_separate_coat(s.p) {
        if l.z<=0.0 { return w.z*abs(l.z)/OP_PI; }
        return w.x*op_vndf_pdf(s.v,l,s.alpha)+w.y*op_vndf_pdf(s.v,l,a)+w.w*l.z/OP_PI;
    }
    let frame = transpose(op_coat_frame(s.p));
    let cv = frame*s.v;
    let cl = frame*l;
    var coat_pdf = 0.0;
    if w.y>0.0 && min(cv.z,cl.z)>0.0 { coat_pdf = w.y*op_vndf_pdf(cv,cl,a); }
    if l.z<=0.0 { return coat_pdf+w.z*abs(l.z)/OP_PI; }
    return w.x*op_vndf_pdf(s.v,l,s.alpha)+coat_pdf+w.w*l.z/OP_PI;
}
fn op_cosine(u: vec2f) -> vec3f {
    let phi = OP_TAU*u.x;
    return vec3f(sqrt(u.y)*vec2f(cos(phi),sin(phi)),sqrt(1.0-u.y));
}
// xi in [0,1)^3. A VNDF reflection below the horizon is a null event
// (unconditional PDF). Retrying or treating it as transmission biases paths.
fn openpbr_sample(s: OpenPbrBsdf, xi: vec3f) -> OpenPbrSample {
    let w = s.probabilities;
    var wi: vec3f;
    if xi.z<w.x+w.y {
        let coat = vec2f(max(0.001,s.p.coat_roughness*s.p.coat_roughness));
        let a = select(coat,s.alpha,xi.z<w.x);
        if xi.z>=w.x && op_has_separate_coat(s.p) {
            let frame = op_coat_frame(s.p);
            let cv = transpose(frame)*s.v;
            if cv.z<=0.0 { return OpenPbrSample(vec3f(0),vec3f(0),0); }
            let cl = reflect(-cv,op_vndf(cv,a,xi.xy));
            if cl.z<=0.0 { return OpenPbrSample(vec3f(0),vec3f(0),0); }
            wi = frame*cl;
        } else {
            wi = reflect(-s.v,op_vndf(s.v,a,xi.xy));
            if wi.z<=0.0 { return OpenPbrSample(vec3f(0),vec3f(0),0); }
        }
    } else {
        wi = op_cosine(xi.xy);
        if xi.z<w.x+w.y+w.z { wi = -wi; }
    }
    let pdf = openpbr_pdf(s,wi);
    if pdf<=0.0 { return OpenPbrSample(vec3f(0),vec3f(0),0); }
    return OpenPbrSample(wi,openpbr_eval(s,wi)*(abs(wi.z)/pdf),pdf);
}

/*
Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of, the
      Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS
*/
