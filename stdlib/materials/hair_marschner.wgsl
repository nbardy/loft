// Chiang et al. (2016) and PBRT-v4 §9.9, expressed in linear RGB.
const HAIR_PI = 3.14159265359;
const HAIR_TAU = 6.28318530718;

struct HairParams {
    sigma_a: vec3f,
    beta_m: f32,
    beta_n: f32,
    eta: f32,
    alpha_rad: f32,
    h: f32,
}
alias loft_type_HairParams = HairParams;

fn hair_sigma_from_melanin(eumelanin: f32, pheomelanin: f32) -> vec3f {
    return max(eumelanin, 0.0)*vec3f(0.419, 0.697, 1.37)
         + max(pheomelanin, 0.0)*vec3f(0.187, 0.400, 1.05);
}

fn hair_sigma_from_reflectance(base_color: vec3f, beta_n: f32) -> vec3f {
    let b = saturate(beta_n);
    let fit = 5.969 + b*(-0.215 + b*(2.532 + b*(-10.73 + b*(5.574 + b*0.245))));
    let a = log(clamp(base_color, vec3f(1e-7), vec3f(1.0)))/fit;
    return a*a;
}

fn hair_defaults() -> HairParams {
    return HairParams(hair_sigma_from_melanin(0.35, 0.15), 0.30, 0.30, 1.55, 2.0*HAIR_PI/180.0, 0.0);
}

// log(I0(x)) - x. Return the scaled logarithm directly to retain precision
// at low roughness, where x and 1/v can both be many orders of magnitude larger.
fn hair_log_i0_scaled(x: f32) -> f32 {
    if x >= 12.0 {
        let r = 1.0/x;
        return -0.5*log(HAIR_TAU*x) + log(1.0 + r*(0.125 + r*(0.0703125 + r*(0.0732421875 + r*0.1121520996))));
    }
    let q = 0.25*x*x;
    var term = 1.0;
    var sum = 1.0;
    for (var k = 1; k <= 16; k++) {
        term *= q/f32(k*k);
        sum += term;
    }
    return log(sum) - x;
}

fn hair_mp(si: f32, ci: f32, so: f32, co: f32, v: f32) -> f32 {
    let a = ci*co/v;
    let d = vec2f(ci-co, si+so);
    // ci*co-si*so-1 = -|d|²/2 for unit sine/cosine pairs.
    return exp(hair_log_i0_scaled(a) - 0.5*dot(d,d)/v)/(v*(1.0-exp(-2.0/v)));
}

fn hair_logistic_cdf(x: f32, s: f32) -> f32 {
    let e = exp(-abs(x)/s);
    return select(e,1.0,x>=0.0)/(1.0+e);
}

fn hair_np(phi: f32, order: f32, s: f32, gamma_o: f32, gamma_t: f32) -> f32 {
    let delta = phi - (2.0*order*gamma_t - 2.0*gamma_o + order*HAIR_PI);
    let wrapped = delta - HAIR_TAU*floor((delta+HAIR_PI)/HAIR_TAU);
    let e = exp(-abs(wrapped)/s);
    let norm = hair_logistic_cdf(HAIR_PI,s) - hair_logistic_cdf(-HAIR_PI,s);
    return e/(s*(1.0+e)*(1.0+e)*norm);
}

fn hair_fresnel(cos_i: f32, eta: f32) -> f32 {
    let cos_t = sqrt(max(0.0, 1.0-(1.0-cos_i*cos_i)/(eta*eta)));
    let rs = (cos_i-eta*cos_t)/(cos_i+eta*cos_t);
    let rp = (eta*cos_i-cos_t)/(eta*cos_i+cos_t);
    return 0.5*(rs*rs+rp*rp);
}

// Projected fiber scattering S = f * |wi.z|. This is also the finite
// quantity to integrate against incident radiance at ribbon grazing angles.
fn hair_scattering(p: HairParams, wo: vec3f, wi: vec3f) -> vec3f {
    let h = clamp(p.h, -1.0, 1.0);
    let eta = max(p.eta, 1.0001);
    let bm = clamp(p.beta_m, 0.01, 1.0);
    let bn = clamp(p.beta_n, 0.01, 1.0);
    let width = 0.726*bm + 0.812*bm*bm + 3.7*pow(bm,20.0);
    let variance = width*width;
    let s = 0.626657069*(0.265*bn + 1.194*bn*bn + 5.372*pow(bn,22.0));

    let so = clamp(wo.x,-1.0,1.0);
    let si = clamp(wi.x,-1.0,1.0);
    let co = sqrt(max(0.0,1.0-so*so));
    let ci = sqrt(max(0.0,1.0-si*si));
    let theta_o = asin(so);
    // PBRT measures azimuth with atan2(z,y) in the fiber cross-section.
    let yo = select(wo.y, 1.0, co == 0.0);
    let yi = select(wi.y, 1.0, ci == 0.0);
    let phi = atan2(wi.z, yi) - atan2(wo.z, yo);
    let gamma_o = asin(h);
    let st = so/eta;
    let sg = h*co/sqrt(eta*eta-so*so);
    let gamma_t = asin(clamp(sg,-1.0,1.0));
    let path = 2.0*sqrt(max(0.0,1.0-sg*sg))/sqrt(1.0-st*st);
    let trans = exp(-max(p.sigma_a,vec3f(0.0))*path);
    let fr = hair_fresnel(co*sqrt(max(0.0,1.0-h*h)),eta);
    let bounce = fr*trans;
    let escape = 1.0-fr;
    var attenuation = vec3f(fr);
    var sum = vec3f(0.0);
    let shifts = vec3f(-2.0,1.0,4.0)*p.alpha_rad;
    let variance_scale = vec3f(1.0,0.25,4.0);
    for (var order = 0; order < 3; order++) {
        let angle = theta_o + shifts[order];
        sum += attenuation*hair_mp(si,ci,sin(angle),abs(cos(angle)),variance*variance_scale[order])
             * hair_np(phi,f32(order),s,gamma_o,gamma_t);
        if order == 0 {
            attenuation = escape*escape*trans;
        } else {
            attenuation *= bounce;
        }
    }
    // 1 - fr*T = (1 - fr) + fr*(1 - T), including the lossless limit.
    let residual = attenuation/max(vec3f(escape)+fr*(1.0-trans),vec3f(1e-20));
    return sum + residual*hair_mp(si,ci,so,co,4.0*variance)/HAIR_TAU;
}

fn hair_eval(p: HairParams, wo: vec3f, wi: vec3f) -> vec3f {
    let cosine = abs(wi.z);
    return hair_scattering(p,wo,wi)/select(cosine,1.0,cosine==0.0);
}

fn hair_eval_world(p: HairParams, tangent: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let t = normalize(tangent);
    let projected = v-t*dot(t,v);
    let axis = select(vec3f(0,0,1),vec3f(0,1,0),abs(t.z)>0.9);
    let n = normalize(select(axis-t*dot(t,axis),projected,dot(projected,projected)>1e-12));
    let to_local = transpose(mat3x3f(t,cross(n,t),n));
    return hair_eval(p,to_local*v,to_local*l);
}
