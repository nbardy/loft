// SPDX-License-Identifier: Apache-2.0
//@import "wet_habitat.wgsl"

struct HpSample { albedo: vec3f, ao: f32, slope: vec2f, rough: f32, height: f32 }
struct HpWorldSample { albedo: vec3f, ao: f32, n_shaded: vec3f, rough: f32, height: f32 }
struct HpChannels { pigment: vec4f, relief: vec4f }

const HP_MIN_R4 = 0.00004096; // 0.08^4
const HP_PAD = array<vec2i, 6>(vec2i(0, 0), vec2i(260, 0), vec2i(260, 130),
                               vec2i(260, 196), vec2i(260, 230), vec2i(260, 248));

fn hp_period(kind: u32) -> vec2f {
    let metres = array(vec2f(1.024), vec2f(0.512, 1.024), vec2f(0.256), vec2f(0.512), vec2f(1.024));
    return metres[kind];
}

fn hp_footprint(z_eye: f32, tan_half_fov: f32, view_h: f32, n_dot_v: f32) -> f32 {
    return 2.0 * max(0.0, z_eye) * tan_half_fov / (max(1.0, view_h) * sqrt(max(0.12, abs(n_dot_v))));
}

fn hp_uv(kind: u32, level: u32, st: vec2f) -> vec2f {
    let origin = vec2f(HP_PAD[level]) + vec2f(f32(400u * kind), 0.0);
    // A chart seam falls halfway between a wrapped gutter and its first interior texel.
    return (origin + 1.0 + st * f32(256u >> level)) / vec2f(2000.0, 272.0);
}

// Keep the fourth moment linear through both mip and projection blends.
fn hp_lookup(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
             kind: u32, chart_m: vec2f, footprint_m: f32) -> HpChannels {
    let period = hp_period(kind);
    let st = fract(chart_m / period);
    let width = 256.0 * footprint_m / min(period.x, period.y);
    // Bias both read paths once. The distant slope fade still uses the physical width.
    let lod = clamp(log2(max(1.0, width)) - 0.55, 0.0, 5.0);
    let t = smoothstep(0.30, 0.70, fract(lod));
    let level = u32(lod) + select(0u, 1u, t == 1.0);
    let uv = hp_uv(kind, level, st);
    var a = textureSampleLevel(pigment_tex, sm, uv, 0.0);
    var b = textureSampleLevel(relief_tex, sm, uv, 0.0);
    if t > 0.0 && t < 1.0 {
        let next = hp_uv(kind, level + 1u, st);
        a = mix(a, textureSampleLevel(pigment_tex, sm, next, 0.0), t);
        b = mix(b, textureSampleLevel(relief_tex, sm, next, 0.0), t);
    }
    return HpChannels(a, vec4f(b.xy * (1.0 - smoothstep(32.0, 64.0, width)), b.zw));
}

fn hp_read(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
           kind: u32, chart_m: vec2f, footprint_m: f32) -> HpSample {
    let m = hp_lookup(pigment_tex, relief_tex, sm, kind, chart_m, footprint_m);
    return HpSample(m.pigment.rgb, m.pigment.a, m.relief.xy, pow(clamp(m.relief.z, HP_MIN_R4, 1.0), 0.25), m.relief.w);
}

fn hp_read_biplanar(pigment_tex: texture_2d<f32>, relief_tex: texture_2d<f32>, sm: sampler,
                    kind: u32, p_rest: vec3f, n_geo: vec3f, v_dir: vec3f,
                    footprint_m: f32, slope_scale: f32) -> HpWorldSample {
    let n = wh_safe_norm(n_geo);
    let v = wh_safe_norm(v_dir);
    let q = (n * n) * (n * n);
    let w = q - min(q.x, min(q.y, q.z));
    let tie = smoothstep(0.0, 0.015, max(w.x, max(w.y, w.z)));
    let weights = mix(vec3f(1.0 / 3.0), w / max(w.x + w.y + w.z, 1e-12), tie);
    var pigment = vec4f(0.0);
    var optics = vec2f(0.0);
    var g = vec3f(0.0);
    for (var i = 0u; i < 3u; i++) {
        if weights[i] == 0.0 { continue; }
        // X, Y, Z faces use zy, xz, xy respectively. Lift in those same axes.
        let u = select(vec3f(1,0,0), vec3f(0,0,1), i == 0u);
        let t = select(vec3f(0,1,0), vec3f(0,0,1), i == 1u);
        let chart = vec2f(dot(p_rest, u), dot(p_rest, t));
        let m = hp_lookup(pigment_tex, relief_tex, sm, kind, chart, footprint_m);
        pigment += weights[i] * m.pigment;
        optics += weights[i] * m.relief.zw;
        g += weights[i] * (u * m.relief.x + t * m.relief.y);
    }
    let tilted = wh_safe_norm(n - slope_scale * (g - n * dot(n, g)));
    let facing = wh_safe_norm(tilted + v * max(0.0, 0.015 - dot(tilted, v)));
    return HpWorldSample(pigment.rgb, pigment.a, facing, pow(clamp(optics.x, HP_MIN_R4, 1.0), 0.25), optics.y);
}

// Rest height above the mean water surface, independent of the instantaneous film.
fn hp_habitat(p_rest: vec3f, n_geo: vec3f, h_mean_water: f32, opening: f32, moisture: f32, retention: f32) -> f32 {
    let m = ravine_moss_habitat(p_rest, n_geo, h_mean_water, opening, moisture).x;
    let g = wh_noise3_grad(4.1 * p_rest + vec3f(1.7, 4.2, -0.8)).x - 0.5;
    let eligible = smoothstep(0.015, 0.14, h_mean_water) * smoothstep(-0.12, 0.18, n_geo.y + 0.24 * g);
    return wh_sat(retention * eligible * smoothstep(0.035, 0.94, m + 0.22 * g));
}

fn hp_fresnel(f0: f32, cosine: f32) -> f32 {
    let x = 1.0 - wh_sat(cosine);
    return mix(f0, 1.0, wh_sq(wh_sq(x)) * x);
}

// Height-correlated Smith visibility times GGX and N.L. At r=.06 the peak needs d² ~1.68e-10.
fn hp_ggx(n: vec3f, v: vec3f, l: vec3f, h: vec3f, rough: f32, f0: f32) -> f32 {
    let nv = wh_sat(dot(n, v));
    let nl = wh_sat(dot(n, l));
    if min(nv, nl) <= 0.0 { return 0.0; }
    let a2 = wh_sq(wh_sq(rough));
    let nh2 = wh_sq(wh_sat(dot(n, h)));
    let d = (1.0 - nh2) + a2 * nh2;
    let smith = nl * sqrt(mix(a2, 1.0, nv * nv)) + nv * sqrt(mix(a2, 1.0, nl * nl));
    return hp_fresnel(f0, dot(v, h)) * (0.5 * nl / max(smith, 1e-12)) * a2 / (3.14159265 * d * d);
}

// direct_rgb includes visibility. indirect_rgb is irradiance. ri_wet_shelf owns the 18 cm boundary.
fn hp_lit(m: HpSample, n_shaded: vec3f, n_geo: vec3f, v: vec3f, l: vec3f, direct_rgb: vec3f,
          indirect_rgb: vec3f, sky_rgb: vec3f, sky_open: f32, wet_shelf: vec3f) -> vec3f {
    let h = wh_safe_norm(v + l);
    let sun = direct_rgb * step(0.0, dot(n_geo, l));
    let rho = m.albedo * (1.0 - 0.58 * wh_sat(wet_shelf.x));
    let f0 = mix(0.04, 0.0035, wh_sat(wet_shelf.x));
    let diffuse = rho * ((1.0 - f0) / 3.14159265);
    let base = sun * (diffuse * wh_sat(dot(n_shaded, l)) + hp_ggx(n_shaded, v, l, h, max(0.08, m.rough), f0));
    let bounce = diffuse * (indirect_rgb * m.ao);
    let c = wh_sat(wet_shelf.y);
    if c == 0.0 { return base + bounce; }
    let nc = wh_safe_norm(mix(n_geo, n_shaded, 0.25));
    let fv = hp_fresnel(0.02037, dot(nc, v));
    let fl = hp_fresnel(0.02037, dot(nc, l));
    let glint = hp_ggx(nc, v, l, h, clamp(wet_shelf.z, 0.06, 0.12), 0.02037);
    let coated = (1.0 - fv) * ((1.0 - fl) * base + bounce) + sun * glint + sky_rgb * (sky_open * fv);
    return mix(base + bounce, coated, c);
}
