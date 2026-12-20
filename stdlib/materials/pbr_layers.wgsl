// SPDX-License-Identifier: Apache-2.0
// Reusable physical PBR layer extensions for Loft path tracers & forward shaders:
//   - Multi-Scattering GGX energy compensation (Lazarov/Karis E + Turquin boost)
//   - Airy thin-film thermal oxidation interference (Belcour & Barla phase)
//   - Dual-lobe dielectric clearcoat direct & Fresnel helpers (F0 = 0.04)

// Lazarov/Karis analytic directional albedo E(mu, rough) for GGX (<1% error).
fn pbr_ggx_albedo(mu: f32, rough: f32) -> f32 {
    let c0 = vec4f(-1., -.0275, -.572, .022);
    let c1 = vec4f(1., .0425, 1.04, -.04);
    let r = clamp(rough, .02, 1.) * c0 + c1;
    let a004 = min(r.x * r.x, exp2(-9.28 * saturate(mu))) * r.x + r.y;
    let ab = vec2f(-1.04, 1.04) * a004 + r.zw;
    return clamp(ab.x + ab.y, .28, 1.);
}

// Turquin multi-scattering GGX energy compensation factor (1 when gain == 0).
fn pbr_ggx_multiscatter(f0: vec3f, mu: f32, rough: f32, gain: f32) -> vec3f {
    if gain <= 0. { return vec3f(1.); }
    let e = pbr_ggx_albedo(mu, rough);
    return min(vec3f(2.2), vec3f(1.) + f0 * ((1. - e) / e) * gain);
}

// Physical Airy thin-film interference for an n_film oxide layer (default n = 2.15) on metal.
// Steel temper bluing lives in 95..175 nm (straw -> bronze -> gunmetal blue).
fn pbr_thin_film_tint(cosTheta: f32, thicknessNm: f32, nFilm: f32) -> vec3f {
    let sin2t = max(0., 1. - cosTheta * cosTheta) / (nFilm * nFilm);
    let cosT = sqrt(max(.01, 1. - sin2t));
    let opd = 2. * nFilm * thicknessNm * cosT;
    let phase = 6.2831853 * opd / vec3f(650., 530., 460.) + vec3f(3.14159265);
    return .5 + .5 * cos(phase);
}

fn pbr_oxide_f0(f0: vec3f, cosTheta: f32, oxideNm: f32, oxideGain: f32) -> vec3f {
    if oxideGain <= 0. || oxideNm <= 0. { return f0; }
    let tint = pbr_thin_film_tint(cosTheta, oxideNm, 2.15);
    return f0 * mix(vec3f(1.), mix(vec3f(.86), vec3f(1.18), tint), saturate(oxideGain));
}

// Dielectric Schlick Fresnel for clearcoat (F0 = 0.04), scaled by coat mask.
fn pbr_clearcoat_fresnel(cosTheta: f32, coatStrength: f32) -> f32 {
    return coatStrength * (.04 + .96 * pow(saturate(1. - cosTheta), 5.));
}

// Crisp isotropic dielectric GGX clearcoat highlight for direct light sources.
fn pbr_clearcoat_direct(n: vec3f, v: vec3f, l: vec3f, energy: vec3f, coatStrength: f32, coatRough: f32) -> vec3f {
    if coatStrength <= 0. { return vec3f(0.); }
    let nl = dot(n, l);
    let nv = dot(n, v);
    if nl <= 0. || nv <= 0. { return vec3f(0.); }
    let h = normalize(v + l);
    let nh = saturate(dot(n, h));
    let vh = saturate(dot(v, h));
    let a = max(.02, coatRough * coatRough);
    let a2 = a * a;
    let denom = nh * nh * (a2 - 1.) + 1.;
    let D = a2 / (3.14159265 * denom * denom);
    let k = a * .5;
    let G = (nv / (nv * (1. - k) + k)) * (nl / (nl * (1. - k) + k));
    let F = pbr_clearcoat_fresnel(vh, coatStrength);
    return energy * (D * G * F / (4. * max(1.e-4, nv)));
}
