// SPDX-License-Identifier: Apache-2.0
// Three Iron & Brass Lanterns (exact SDF geometry & materials from scenes/v09/01_hero_shape.loft)
// shaded with 3D Split Radiance Cascades (SRC) — emergent area-light GI from the 3 emissive flames + sky dome.

const LANTERN_FAR: f32 = 24.0;
const LANTERN_SUN_DIR: vec3f = vec3f(0.51449576, 0.77174363, 0.36014703); // normalize(0.5, 0.75, 0.35)
const LANTERN_SUN_RAD: vec3f = vec3f(2.2, 2.0, 1.7);
const LANTERN_SKY_ZENITH: vec3f = vec3f(0.16, 0.29, 0.55);
const LANTERN_SKY_HORIZON: vec3f = vec3f(0.48, 0.55, 0.64);

struct LanternHit {
    t: f32,
    n: vec3f,
    mat_id: u32,
    glow: f32,
}

struct LanternMat {
    albedo: vec3f,
    f0: vec3f,
    rough: f32,
    metal: f32,
    emission: vec3f,
}

fn lantern_sky_dome(d: vec3f) -> vec3f {
    let up = clamp(d.y, -1.0, 1.0);
    let sky = mix(LANTERN_SKY_HORIZON, LANTERN_SKY_ZENITH, sqrt(max(up, 0.0)));
    let ground = mix(vec3f(0.24, 0.21, 0.16), vec3f(0.12, 0.10, 0.08), sqrt(max(-up, 0.0)));
    return select(ground, sky, up >= 0.0);
}

fn lantern_sky_bg(rd: vec3f) -> vec3f {
    let s = max(dot(rd, LANTERN_SUN_DIR), 0.0);
    return lantern_sky_dome(rd) + vec3f(1.0, 0.85, 0.6) * (pow(s, 600.0) * 6.0 + pow(s, 8.0) * 0.2);
}

fn sd_round_box(p: vec3f, b: vec3f, r: f32) -> f32 {
    let q = abs(p) - b;
    return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

fn sd_capsule(p: vec3f, a: vec3f, b: vec3f, r: f32) -> f32 {
    let pa = p - a;
    let ba = b - a;
    let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

fn sd_smin(a: f32, b: f32, k: f32) -> f32 {
    let h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

// Single lantern SDF matching scenes/v09/01_hero_shape.loft.
// Returns vec3f(dist, mat_id_f, glow) where mat_id: 2=iron, 3=flame, 4=brass.
fn eval_one_lantern(q: vec3f, at: vec3f, height: f32, glow: f32) -> vec3f {
    let base = at + vec3f(0.0, 0.06, 0.0);
    let top = at + vec3f(0.0, height, 0.0);
    let d_box = sd_round_box(q - base, vec3f(0.22, 0.05, 0.22), 0.02);
    let d_post = sd_capsule(q, base, top, 0.032);
    let d_iron = sd_smin(d_box, d_post, 0.025);
    let d_flame = length(q - (top + vec3f(0.0, 0.14, 0.0))) - 0.14;
    let d_brass = length(q - (top + vec3f(0.0, 0.30, 0.0))) - 0.09;

    var d = sd_smin(d_iron, d_flame, 0.025);
    d = sd_smin(d, d_brass, 0.025);

    var mat_id = 2.0;
    if d_flame < d_iron && d_flame < d_brass {
        mat_id = 3.0;
    } else if d_brass < d_iron {
        mat_id = 4.0;
    }
    return vec3f(d, mat_id, glow);
}

fn eval_lanterns_sdf(q: vec3f) -> vec3f {
    var best = eval_one_lantern(q, vec3f(0.0, 0.0, 0.0), 1.10, 1.0);
    let l1 = eval_one_lantern(q, vec3f(-0.85, 0.0, -0.35), 0.85, 0.65);
    if l1.x < best.x {
        best = l1;
    }
    let l2 = eval_one_lantern(q, vec3f(0.85, 0.0, -0.35), 0.95, 1.25);
    if l2.x < best.x {
        best = l2;
    }
    return best;
}

fn lantern_sdf_normal(p: vec3f) -> vec3f {
    let e = 0.0012;
    let k0 = vec3f(1.0, -1.0, -1.0);
    let k1 = vec3f(-1.0, -1.0, 1.0);
    let k2 = vec3f(-1.0, 1.0, -1.0);
    let k3 = vec3f(1.0, 1.0, 1.0);
    return normalize(
        k0 * eval_lanterns_sdf(p + k0 * e).x +
        k1 * eval_lanterns_sdf(p + k1 * e).x +
        k2 * eval_lanterns_sdf(p + k2 * e).x +
        k3 * eval_lanterns_sdf(p + k3 * e).x
    );
}

fn lantern_aabb_span(o: vec3f, d: vec3f, t_max: f32) -> vec2f {
    let inv = 1.0 / select(vec3f(1e-12), d, abs(d) > vec3f(1e-12));
    let a = (vec3f(-1.25, -0.05, -0.75) - o) * inv;
    let b = (vec3f(1.25, 1.65, 0.45) - o) * inv;
    let t_near = min(a, b);
    let t_far = max(a, b);
    let lo = max(0.0005, max(t_near.x, max(t_near.y, t_near.z)));
    let hi = min(t_max, min(t_far.x, min(t_far.y, t_far.z)));
    return vec2f(lo, hi);
}

fn lantern_trace(o: vec3f, d: vec3f, t_max: f32, max_steps: u32) -> LanternHit {
    var best_t = t_max;
    var best_id = 0u;
    var best_n = vec3f(0.0, 1.0, 0.0);
    var best_glow = 0.0;

    // Analytic stone courtyard ground plane at y = 0.
    if d.y < -1e-6 {
        let tg = -o.y / d.y;
        if tg > 0.0005 && tg < best_t {
            best_t = tg;
            best_id = 1u;
            best_n = vec3f(0.0, 1.0, 0.0);
        }
    }

    // Sphere-trace the 3 lanterns only inside their tight world AABB.
    let span = lantern_aabb_span(o, d, best_t);
    if span.x < span.y {
        var t = span.x;
        for (var i = 0u; i < max_steps; i++) {
            let p = o + d * t;
            let res = eval_lanterns_sdf(p);
            if res.x < 0.0008 {
                best_t = t;
                best_id = u32(res.y + 0.5);
                best_n = lantern_sdf_normal(p);
                best_glow = res.z;
                break;
            }
            t += max(res.x, 0.001);
            if t >= span.y {
                break;
            }
        }
    }
    return LanternHit(best_t, best_n, best_id, best_glow);
}

fn lantern_shadow(o: vec3f, d: vec3f, t_max: f32) -> f32 {
    let span = lantern_aabb_span(o, d, t_max);
    if span.x >= span.y {
        return 1.0;
    }
    var t = span.x;
    var vis = 1.0;
    for (var i = 0u; i < 36u; i++) {
        let h = eval_lanterns_sdf(o + d * t).x;
        if h < 0.001 {
            return 0.0;
        }
        vis = min(vis, 14.0 * h / max(t, 0.02));
        t += clamp(h, 0.004, 0.25);
        if t >= span.y {
            break;
        }
    }
    return clamp(vis, 0.0, 1.0);
}

fn lantern_material(id: u32, p: vec3f, glow: f32) -> LanternMat {
    switch id {
        case 1u: {
            // Subtle courtyard stone flagstones so GI pools & contact shadows read cleanly.
            let tile = floor(p.xz * 1.25);
            let f = fract(p.xz * 1.25);
            let edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
            let joint = smoothstep(0.01, 0.03, edge);
            let tone = 0.90 + 0.10 * sin(dot(tile, vec2f(17.3, 41.9)));
            let grain = 0.96 + 0.04 * sin(p.x * 23.0 + sin(p.z * 19.0));
            let base = vec3f(0.30, 0.285, 0.265) * tone * grain * (0.65 + 0.35 * joint);
            return LanternMat(base, vec3f(0.04), mix(0.88, 0.62, joint), 0.0, vec3f(0.0));
        }
        case 2u: {
            // Forged iron from scenes/v09/01_hero_shape.loft: ggx([0.07, 0.08, 0.10], 0.34, 0.88)
            let c = vec3f(0.07, 0.08, 0.10);
            return LanternMat(c * 0.12, mix(vec3f(0.04), c, 0.88), 0.34, 0.88, vec3f(0.0));
        }
        case 3u: {
            // Incandescent lantern flame orb: emits warm amber radiance into the 3D SRC field.
            return LanternMat(vec3f(0.0), vec3f(0.0), 0.15, 0.0, vec3f(5.8, 2.5, 0.62) * glow);
        }
        case 4u: {
            // Brushed brass finial: ggx([0.78, 0.56, 0.22], 0.24, 0.92) + coat
            let c = vec3f(0.78, 0.56, 0.22);
            return LanternMat(c * 0.08, mix(vec3f(0.04), c, 0.92), 0.24, 0.92, vec3f(0.0));
        }
        default: {
            return LanternMat(vec3f(0.0), vec3f(0.04), 1.0, 0.0, vec3f(0.0));
        }
    }
}

fn lantern_ggx(nh: f32, nv: f32, nl: f32, rough: f32) -> f32 {
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let d_den = nh * nh * (a2 - 1.0) + 1.0;
    let D = a2 / max(SRC_PI * d_den * d_den, 1e-7);
    let lv = nl * sqrt(nv * nv * (1.0 - a2) + a2);
    let ll = nv * sqrt(nl * nl * (1.0 - a2) + a2);
    let V = 0.5 / max(lv + ll, 1e-6);
    return D * V * nl;
}

fn src_gbuffer_pixel(px: vec2u) -> SrcGBuffer {
    let o = frame.eye.xyz;
    let d = loft_ray(vec2f(px) + 0.5);
    let hit = lantern_trace(o, d, LANTERN_FAR, 88u);
    if hit.mat_id == 0u {
        return SrcGBuffer(vec4f(0.0), vec4f(0.0, 1.0, 0.0, 1.0), vec4f(0.0), vec4f(lantern_sky_bg(d), 1.0));
    }
    let pt = o + d * hit.t;
    let mat = lantern_material(hit.mat_id, pt, hit.glow);
    let n = faceForward(hit.n, d, hit.n);
    let v = -d;
    let nv = max(dot(n, v), 1e-4);

    var direct = mat.emission;
    let nl = dot(n, LANTERN_SUN_DIR);
    if nl > 0.0 {
        let sh = lantern_shadow(pt + n * 0.004, LANTERN_SUN_DIR, 10.0);
        if sh > 0.0 {
            let h = normalize(v + LANTERN_SUN_DIR);
            let fres = mat.f0 + (vec3f(1.0) - mat.f0) * pow(1.0 - saturate(dot(v, h)), 5.0);
            let diff = mat.albedo * (vec3f(1.0) - fres) * (nl / SRC_PI);
            let spec = fres * lantern_ggx(saturate(dot(n, h)), nv, nl, mat.rough);
            direct += (diff + spec) * LANTERN_SUN_RAD * sh;
        }
    }

    // Glossy sky reflection on metals (diffuse sky & flame bounce come purely from 3D SRC).
    if mat.metal > 0.1 {
        let refl = reflect(-v, n);
        let fres_env = mat.f0 + (max(vec3f(1.0 - mat.rough), mat.f0) - mat.f0) * pow(1.0 - nv, 5.0);
        direct += fres_env * lantern_sky_dome(refl) * 0.65;
    }

    let diff_albedo = mat.albedo * (vec3f(1.0) - mat.f0);
    return SrcGBuffer(
        vec4f(pt, hit.t),
        vec4f(n, mat.rough),
        vec4f(diff_albedo, f32(hit.mat_id)),
        vec4f(direct, 1.0)
    );
}

fn src_trace_ray(origin: vec3f, dir: vec3f, t_max: f32, multibounce: f32) -> SrcRayHit {
    let hit = lantern_trace(origin, dir, min(t_max, LANTERN_FAR), 48u);
    if hit.mat_id == 0u {
        return SrcRayHit(t_max, lantern_sky_dome(dir) * 0.85, 0u);
    }
    let pt = origin + dir * hit.t;
    let mat = lantern_material(hit.mat_id, pt, hit.glow);
    let n = faceForward(hit.n, dir, hit.n);

    var rad = mat.emission;
    let nl = dot(n, LANTERN_SUN_DIR);
    if nl > 0.0 && hit.mat_id != 3u {
        let sh = lantern_shadow(pt + n * 0.005, LANTERN_SUN_DIR, 8.0);
        rad += mat.albedo * (vec3f(1.0) - mat.f0) * (nl / SRC_PI) * LANTERN_SUN_RAD * sh;
    }
    if multibounce > 0.001 && hit.mat_id != 3u {
        let prev_irr = src_query_prev_irradiance(pt, n);
        rad += multibounce * mat.albedo * (vec3f(1.0) - mat.f0) * prev_irr;
    }
    return SrcRayHit(hit.t, rad, 1u);
}
