// Sadeghi et al. (2013), Eqs. 2–4 and 7–15, with the Zeltner et al. LTC
// fit as a separate fuzz layer. LTC fit coefficients also used by Loft OpenPBR.
const WOVEN_PI = 3.14159265359;
const WOVEN_CORRELATION = 0.34906585; // 20 degrees

struct WovenParams {
    warp_color: vec3f,
    weft_color: vec3f,
    gamma_s: vec2f,
    gamma_v: vec2f,
    k_d: vec2f,
    a_warp: f32,
    a_weft: f32,
    yarn_tilt: vec2f,
    eta: f32,
    sheen_color: vec3f,
    sheen_roughness: f32,
}
alias loft_type_WovenParams = WovenParams;

fn woven_defaults() -> WovenParams {
    return WovenParams(vec3f(0.027,0.20,0.27), vec3f(0.39,0.038,0.11),
                       vec2f(0.09,0.13), vec2f(0.16,0.22), vec2f(0.14,0.25),
                       0.66,0.34,vec2f(0.32,0.09),1.46,vec3f(0.12,0.074,0.10),0.43);
}

fn woven_gaussian(x: f32, width: f32) -> f32 {
    let q = x/width;
    return exp(-0.5*q*q);
}

fn woven_correlated(c_o: f32, c_i: f32, angle_difference: f32) -> f32 {
    return mix(c_o*c_i,min(c_o,c_i),woven_gaussian(angle_difference,WOVEN_CORRELATION));
}

fn woven_fresnel(cosine: f32, eta: f32) -> f32 {
    let ct = sqrt(1.0-(1.0-cosine*cosine)/(eta*eta));
    let rs = (cosine-eta*ct)/(cosine+eta*ct);
    let rp = (eta*cosine-ct)/(eta*cosine+ct);
    return 0.5*(rs*rs+rp*rp);
}

// Work in the yarn frame, with Y the transverse direction. Output
// (f_s*M*P*cos(theta_i), P), for projected-area normalization across yarns.
fn woven_yarn(wo: vec3f, wi: vec3f, tilt: f32, color: vec3f,
              gamma_s: f32, gamma_v: f32, k_d: f32, eta: f32) -> vec4f {
    let cs = cos(tilt);
    let sn = sin(tilt);
    let o = vec3f(cs*wo.x+sn*wo.z,wo.y,cs*wo.z-sn*wo.x);
    let i = vec3f(cs*wi.x+sn*wi.z,wi.y,cs*wi.z-sn*wi.x);
    if min(o.z,i.z) <= 0.0 { return vec4f(0.0); }

    let co = length(o.yz);
    let ci = length(i.yz);
    let phi_o = atan2(o.y,o.z);
    let phi_i = atan2(i.y,i.z);
    let phi_d = phi_i-phi_o;
    let psi_o = atan2(o.x,o.z);
    let psi_i = atan2(i.x,i.z);
    let masking = woven_correlated(o.z/co,i.z/ci,phi_d);
    let projection = woven_correlated(o.z/length(o.xz),i.z/length(i.xz),psi_i-psi_o);
    let theta_o = atan2(o.x,co);
    let theta_i = atan2(i.x,ci);
    let theta_h = 0.5*(theta_i+theta_o);
    let cos_d = cos(0.5*(theta_i-theta_o));
    let cos_phi = cos(0.5*phi_d);
    let fr = woven_fresnel(saturate(cos_d*cos_phi),eta);
    let gs = woven_gaussian(theta_h,gamma_s)/(2.506628275*gamma_s);
    let gv = woven_gaussian(theta_h,gamma_v)/(2.506628275*gamma_v);
    // Fresnel transmission is reciprocal across the refracted interface.
    let ft = (1.0-woven_fresnel(i.z,eta))*(1.0-woven_fresnel(o.z,eta));
    let surface = vec3f(fr*cos_phi*gs);
    let volume = color*(ft*mix(gv,1.0,k_d)*ci/max(ci+co,1e-8));
    return vec4f((surface*ci+volume)*(masking*projection/max(cos_d*cos_d,1e-8)),projection);
}

fn woven_ltc(wo: vec3f, wi: vec3f, roughness: f32) -> vec2f {
    let x = saturate(wo.z);
    let r = clamp(roughness,0.05,1.0);
    let a = (2.58126*x+0.813703*r)*r/(1.0+0.310327*x*x+2.60994*x*r);
    let b = sqrt(1.0-x)*(r-1.0)*r*r*r/(0.0000254053+1.71228*x-1.71506*x*r+1.34174*r*r);
    let s = r*(0.0206607+1.58491*r)/(0.0379424+r*(1.32227+r));
    let m = r*(-0.193854+r*(-1.14885+r*(1.7932-0.95943*r*r)))/(0.046391+r);
    let offset = r*(0.000654023+(-0.0207818+0.119681*r)*r)/(1.26264+r*(-1.92021+r));
    let albedo = saturate(woven_gaussian(x-m,s)/(2.506628275*s)+offset);
    let axis = select(vec2f(1,0),wo.xy/max(length(wo.xy),1e-8),length(wo.xy)>1e-8);
    let q = vec3f(a*dot(wi.xy,axis)+b*wi.z,a*dot(wi.xy,vec2f(-axis.y,axis.x)),wi.z);
    let w = a/dot(q,q);
    return vec2f(albedo*w*w/WOVEN_PI,albedo);
}

fn woven_eval(p: WovenParams, wo: vec3f, wi: vec3f, warp_mask: f32) -> vec3f {
    if min(wo.z,wi.z) <= 0.0 { return vec3f(0.0); }
    let coverage = saturate(vec2f(p.a_warp,p.a_weft));
    let total = saturate(coverage.x+coverage.y);
    let mask = saturate(warp_mask);
    let masked = coverage*vec2f(mask,1.0-mask);
    let weights = total*masked/max(masked.x+masked.y,1e-8);
    let eta = max(p.eta,1.0001);
    let gs = max(p.gamma_s,vec2f(0.003));
    let gv = max(p.gamma_v,vec2f(0.003));
    let kd = saturate(p.k_d);
    let tilt = clamp(p.yarn_tilt,vec2f(0.0),vec2f(1.5707963));
    let warp = 0.5*(woven_yarn(wo,wi, tilt.x,p.warp_color,gs.x,gv.x,kd.x,eta)
                  + woven_yarn(wo,wi,-tilt.x,p.warp_color,gs.x,gv.x,kd.x,eta));
    let o = vec3f(wo.y,-wo.x,wo.z);
    let i = vec3f(wi.y,-wi.x,wi.z);
    let weft = 0.5*(woven_yarn(o,i, tilt.y,p.weft_color,gs.y,gv.y,kd.y,eta)
                  + woven_yarn(o,i,-tilt.y,p.weft_color,gs.y,gv.y,kd.y,eta));
    let combined = weights.x*warp + weights.y*weft;
    let covered = saturate(weights.x+weights.y);
    let q = combined.a + (1.0-covered)*wo.z;
    let yarns = combined.rgb/max(q*wi.z,1e-8);
    let sheen = woven_ltc(wo,wi,p.sheen_roughness);
    let tint = saturate(p.sheen_color)*covered;
    return yarns*(1.0-tint*sheen.y) + tint*sheen.x;
}
