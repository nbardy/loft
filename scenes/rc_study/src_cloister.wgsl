// SPDX-License-Identifier: Apache-2.0
// Rain-Dark Cloister Lantern scene for 3D Split Radiance Cascades (SRC)
// Exact analytic geometry, materials, lantern light, and sky from scenes/smoke_cinema_pathtrace.wgsl.

const scene_far: f32 = 18.0;
const LAMP: vec3f = vec3f(-0.69, 0.0, 0.0);

struct CloisterHit {
    t: f32,
    n: vec3f,
    id: u32,
}

struct CloisterMaterial {
    base: vec3f,
    f0: vec3f,
    rough: f32,
    emission: vec3f,
}

struct CloisterLight {
    p: vec3f,
    intensity: vec3f,
}

fn scene_light() -> CloisterLight {
    return CloisterLight(LAMP + vec3f(0.0, 0.92, 0.0), vec3f(4.9, 1.65, 0.32));
}

fn scene_sky(d: vec3f) -> vec3f {
    return mix(vec3f(0.0015, 0.005, 0.013), vec3f(0.031, 0.081, 0.17), smoothstep(-0.15, 0.93, d.y));
}

fn ellipsoid(o: vec3f, d: vec3f, c: vec3f, r: vec3f, id: u32, h: ptr<function, CloisterHit>) {
    let q = (o - c) / r;
    let v = d / r;
    let a = dot(v, v);
    let b = dot(q, v);
    let disc = b * b - a * (dot(q, q) - 1.0);
    if disc <= 0.0 {
        return;
    }
    let root = sqrt(disc);
    var t = (-b - root) / a;
    if t < 0.0001 {
        t = (-b + root) / a;
    }
    if t > 0.0001 && t < (*h).t {
        *h = CloisterHit(t, normalize((q + t * v) / r), id);
    }
}

fn octagon(o: vec3f, d: vec3f, y0: f32, y1: f32, r0: f32, r1: f32, id: u32, h: ptr<function, CloisterHit>) {
    let k = (r1 - r0) / (y1 - y0);
    var lo = -1e6;
    var hi = (*h).t;
    var entry = vec3f(0.0);
    var exit_n = vec3f(0.0);
    let dirs = array<vec2f, 8>(
        vec2f(0.92388, 0.38268), vec2f(0.38268, 0.92388),
        vec2f(-0.38268, 0.92388), vec2f(-0.92388, 0.38268),
        vec2f(-0.92388, -0.38268), vec2f(-0.38268, -0.92388),
        vec2f(0.38268, -0.92388), vec2f(0.92388, -0.38268)
    );
    for (var j = 0; j < 10; j++) {
        var n = vec3f(0.0, -1.0, 0.0);
        var offset = -y0;
        if j < 8 {
            let v = dirs[j];
            n = vec3f(v.x, -k, v.y);
            offset = r0 - k * y0;
        }
        if j == 9 {
            n = vec3f(0.0, 1.0, 0.0);
            offset = y1;
        }
        let den = dot(n, d);
        let num = offset - dot(n, o);
        if abs(den) < 1e-7 {
            if num < 0.0 {
                return;
            }
            continue;
        }
        let t = num / den;
        if den < 0.0 && t > lo {
            lo = t;
            entry = n;
        }
        if den > 0.0 && t < hi {
            hi = t;
            exit_n = n;
        }
        if hi < max(lo, 0.0001) {
            return;
        }
    }
    if lo > 0.0001 && lo < (*h).t {
        *h = CloisterHit(lo, normalize(entry), id);
    } else if hi > 0.0001 && hi < (*h).t {
        *h = CloisterHit(hi, normalize(exit_n), id);
    }
}

fn rod(o: vec3f, d: vec3f, a: vec3f, b: vec3f, r: f32, id: u32, h: ptr<function, CloisterHit>) {
    let axis = normalize(b - a);
    let q = o - a;
    let m = q - axis * dot(q, axis);
    let v = d - axis * dot(d, axis);
    let aa = dot(v, v);
    let bb = dot(m, v);
    let disc = bb * bb - aa * (dot(m, m) - r * r);
    if aa < 1e-8 || disc <= 0.0 {
        return;
    }
    let t = (-bb - sqrt(disc)) / aa;
    let s = dot(q + d * t, axis);
    if t > 0.0001 && t < (*h).t && s >= 0.0 && s <= length(b - a) {
        *h = CloisterHit(t, normalize(m + t * v), id);
    }
}

fn lantern(o: vec3f, d: vec3f, shadow: bool, h: ptr<function, CloisterHit>) {
    let inv = 1.0 / select(vec3f(1e-12), d, abs(d) > vec3f(1e-12));
    let a = (vec3f(-0.61, 0.0, -0.61) - o) * inv;
    let b = (vec3f(0.61, 2.12, 0.61) - o) * inv;
    let near_v = min(a, b);
    let far_v = max(a, b);
    if max(0.0, max(near_v.x, max(near_v.y, near_v.z))) > min((*h).t, min(far_v.x, min(far_v.y, far_v.z))) {
        return;
    }

    octagon(o, d, 0.0, 0.065, 0.47, 0.47, 3u, h);
    octagon(o, d, 0.065, 0.26, 0.45, 0.40, 3u, h);
    octagon(o, d, 0.26, 0.30, 0.43, 0.43, 5u, h);
    octagon(o, d, 0.30, 0.36, 0.35, 0.26, 2u, h);
    octagon(o, d, 0.36, 0.53, 0.26, 0.34, 2u, h);
    octagon(o, d, 0.53, 0.57, 0.35, 0.35, 5u, h);
    octagon(o, d, 0.57, 0.63, 0.34, 0.29, 2u, h);
    octagon(o, d, 0.63, 0.69, 0.15, 0.105, 5u, h);
    octagon(o, d, 0.69, 0.78, 0.090, 0.085, 2u, h);

    let legs = array<vec2f, 6>(
        vec2f(0.866, 0.5), vec2f(0.0, 1.0), vec2f(-0.866, 0.5),
        vec2f(-0.866, -0.5), vec2f(0.0, -1.0), vec2f(0.866, -0.5)
    );
    for (var j = 0; j < 6; j++) {
        let v = legs[j];
        let foot = vec3f(v.x * 0.276, 0.58, v.y * 0.276);
        let crown = vec3f(v.x * 0.405, 1.43, v.y * 0.405);
        rod(o, d, foot, crown, 0.017, 2u, h);
        ellipsoid(o, d, crown, vec3f(0.033, 0.035, 0.033), 5u, h);
    }
    for (var side = -1; side <= 1; side += 2) {
        if abs(d.x) < 1e-7 {
            break;
        }
        let t = (f32(side) * 0.24 - o.x) / d.x;
        if t <= 0.0001 || t >= (*h).t {
            continue;
        }
        let p = o + t * d;
        if abs(p.z) > 0.235 || p.y < 0.615 || p.y > 1.405 {
            continue;
        }
        let y = p.y + 0.10 * p.z;
        let gap = min(abs(y - 0.775), min(abs(y - 0.935), abs(y - 1.125)));
        if gap < 0.030 && abs(p.z) < 0.217 {
            continue;
        }
        let rim = gap < 0.039 || abs(p.z) > 0.224;
        *h = CloisterHit(t, vec3f(f32(side), 0.0, 0.0), select(2u, 5u, rim));
    }
    octagon(o, d, 1.385, 1.425, 0.435, 0.452, 2u, h);
    octagon(o, d, 1.425, 1.449, 0.456, 0.456, 5u, h);
    octagon(o, d, 1.449, 1.50, 0.447, 0.335, 2u, h);
    octagon(o, d, 1.50, 1.59, 0.332, 0.30, 2u, h);
    octagon(o, d, 1.59, 1.625, 0.376, 0.37, 5u, h);
    octagon(o, d, 1.625, 1.795, 0.37, 0.105, 2u, h);
    octagon(o, d, 1.795, 1.84, 0.11, 0.084, 5u, h);
    ellipsoid(o, d, vec3f(0.0, 1.85, 0.0), vec3f(0.077, 0.061, 0.077), 2u, h);
    for (var j = 0; j < 12; j++) {
        let t = f32(j) * 0.523598776;
        let s = t + 0.523598776;
        let v = vec3f(0.086, 0.105, 0.022);
        let center = vec3f(0.0, 1.973, 0.0);
        rod(o, d, center + v * vec3f(cos(t), sin(t), cos(t)), center + v * vec3f(cos(s), sin(s), cos(s)), 0.012, 5u, h);
    }
    if !shadow {
        ellipsoid(o, d, vec3f(0.006, 0.906, 0.0), vec3f(0.061, 0.144, 0.054), 4u, h);
        ellipsoid(o, d, vec3f(0.027, 1.010, -0.005), vec3f(0.034, 0.115, 0.031), 4u, h);
    }
}

fn scene_hit(o: vec3f, d: vec3f, limit: f32, shadow: bool) -> CloisterHit {
    var hit = CloisterHit(limit, vec3f(0.0), 0u);
    if d.y < -1e-6 {
        let t = -o.y / d.y;
        if t > 0.0001 && t < hit.t {
            hit = CloisterHit(t, vec3f(0.0, 1.0, 0.0), 1u);
        }
    }
    lantern(o - LAMP, d, shadow, &hit);
    for (var row = 0; row < 2; row++) {
        let z = -4.5 - 3.0 * f32(row);
        if abs(d.z) < 1e-6 {
            break;
        }
        let t = (z - o.z) / d.z;
        if t <= 0.0001 || t >= hit.t {
            continue;
        }
        let p = o + t * d;
        let x = abs(fract((p.x + 0.36 + 0.12 * p.z) / 2.75 + 0.5) * 2.75 - 1.375);
        let height = max(0.0, p.y - 1.18);
        let arch = length(vec2f(x + 0.24, height)) - 1.10;
        if arch < 0.0 || p.y > 3.48 {
            continue;
        }
        var id = 6u;
        if arch < 0.12 || abs(p.y - 1.18) < 0.055 || p.y < 0.18 {
            id = 7u;
        }
        hit = CloisterHit(t, vec3f(0.0, 0.0, select(-1.0, 1.0, d.z < 0.0)), id);
    }
    if !shadow {
        for (var j = 0; j < 5; j++) {
            let x = -5.0 + 2.18 * f32(j);
            let c = vec3f(x, 1.12 + 0.09 * cos(f32(j) * 3.4), -5.2 - 0.32 * f32(j));
            ellipsoid(o, d, c, vec3f(0.034, 0.055, 0.034), 8u, &hit);
            ellipsoid(o, d, c + vec3f(0.18, 0.38, -0.7), vec3f(0.019), 8u, &hit);
        }
    }
    return hit;
}

fn scene_material(id: u32, p: vec3f) -> CloisterMaterial {
    let grain = sin(53.0 * p.x + 31.0 * p.y + 11.0 * p.z) * sin(37.0 * p.z - 17.0 * p.y + 9.0 * p.x);
    switch id {
        case 1u: {
            let row = floor(p.z / 0.79);
            let uv = vec2f(p.x / 1.48 + row * 0.38, p.z / 0.79);
            let edge = min(fract(uv), 1.0 - fract(uv)) * vec2f(1.48, 0.79);
            let joint = smoothstep(0.002, 0.019, min(edge.x, edge.y));
            let damp = 0.5 + 0.5 * sin(3.7 * p.z + 2.0 * sin(2.0 * p.x + 1.4 * p.z));
            let tile = 0.85 + 0.15 * sin(dot(floor(uv), vec2f(54.31, 19.77)));
            return CloisterMaterial(
                vec3f(0.040, 0.054, 0.068) * (0.5 + 0.5 * joint) * tile * (1.0 + 0.06 * grain),
                vec3f(0.025 + 0.085 * joint),
                mix(0.48, 0.13 + 0.16 * damp, joint),
                vec3f(0.0)
            );
        }
        case 2u: {
            let patina = smoothstep(0.3, 1.0, sin(11.0 * p.y + sin(p.z * 19.0)) * cos(14.0 * p.x + 3.0 * p.z));
            return CloisterMaterial(
                mix(vec3f(0.07, 0.038, 0.015), vec3f(0.031, 0.064, 0.059), patina),
                mix(vec3f(0.62, 0.36, 0.14), vec3f(0.12, 0.14, 0.13), patina),
                0.28 + 0.15 * patina,
                vec3f(0.0)
            );
        }
        case 3u: {
            return CloisterMaterial(vec3f(0.083, 0.093, 0.099) * (1.0 + 0.14 * grain), vec3f(0.046), 0.40, vec3f(0.0));
        }
        case 4u: {
            return CloisterMaterial(vec3f(0.0), vec3f(0.0), 0.15, vec3f(26.0, 9.1, 1.3));
        }
        case 5u: {
            return CloisterMaterial(vec3f(0.036, 0.021, 0.01), vec3f(0.83, 0.54, 0.22), 0.18, vec3f(0.0));
        }
        case 6u, 7u: {
            let mortar = select(1.0, 0.56, fract(p.y * 3.55) < 0.029);
            let stone = select(vec3f(0.047, 0.060, 0.085), vec3f(0.079, 0.095, 0.122), id == 7u);
            return CloisterMaterial(stone * mortar, vec3f(0.039), 0.72, vec3f(0.0));
        }
        case 8u: {
            return CloisterMaterial(vec3f(0.0), vec3f(0.0), 0.15, vec3f(4.6, 1.55, 0.38));
        }
        default: {
            return CloisterMaterial(vec3f(0.0), vec3f(0.0), 1.0, vec3f(0.0));
        }
    }
}

fn cloister_ggx(nh: f32, nv: f32, nl: f32, rough: f32) -> f32 {
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let d_den = nh * nh * (a2 - 1.0) + 1.0;
    let D = a2 / max(SRC_PI * d_den * d_den, 1e-7);
    let lv = nl * sqrt(nv * nv * (1.0 - a2) + a2);
    let ll = nv * sqrt(nl * nl * (1.0 - a2) + a2);
    let V = 0.5 / max(lv + ll, 1e-6);
    return D * V * nl;
}

fn cloister_direct_diffuse(pt: vec3f, n: vec3f, mat: CloisterMaterial) -> vec3f {
    let light = scene_light();
    let start = pt + n * 0.0012;
    let to_light = light.p - start;
    let r = length(to_light);
    let l = to_light / max(r, 1e-6);
    let nl = dot(n, l);
    if nl <= 0.0 || r <= 0.001 {
        return vec3f(0.0);
    }
    if scene_hit(start, l, r, true).id != 0u {
        return vec3f(0.0);
    }
    let incident = light.intensity / max(r * r, 0.02);
    return mat.base * (vec3f(1.0) - mat.f0) * (nl / SRC_PI) * incident;
}

fn src_gbuffer_pixel(px: vec2u) -> SrcGBuffer {
    let o = frame.eye.xyz;
    let d = loft_ray(vec2f(px) + 0.5);
    let hit = scene_hit(o, d, scene_far, false);
    if hit.id == 0u {
        return SrcGBuffer(vec4f(0.0), vec4f(0.0, 1.0, 0.0, 1.0), vec4f(0.0), vec4f(scene_sky(d), 1.0));
    }
    let pt = o + d * hit.t;
    let mat = scene_material(hit.id, pt);
    let n = faceForward(hit.n, d, hit.n);
    let v = -d;
    let nv = max(dot(n, v), 1e-4);

    var direct = mat.emission;
    let light = scene_light();
    let start = pt + n * 0.0005;
    let to_light = light.p - start;
    let r = length(to_light);
    let l = to_light / max(r, 1e-6);
    let nl = dot(n, l);
    if nl > 0.0 && r > 0.0005 && scene_hit(start, l, r, true).id == 0u {
        let h = normalize(v + l);
        let fres = mat.f0 + (vec3f(1.0) - mat.f0) * pow(1.0 - saturate(dot(v, h)), 5.0);
        let incident = light.intensity / max(r * r, 0.02);
        let diff = mat.base * (vec3f(1.0) - fres) * (nl / SRC_PI) * incident;
        let spec = fres * cloister_ggx(saturate(dot(n, h)), nv, nl, mat.rough) * incident;
        direct += diff + spec;
    }

    let diff_albedo = mat.base * (vec3f(1.0) - mat.f0);
    return SrcGBuffer(
        vec4f(pt, hit.t),
        vec4f(n, mat.rough),
        vec4f(diff_albedo, f32(hit.id)),
        vec4f(direct, 1.0)
    );
}

fn src_trace_ray(origin: vec3f, dir: vec3f, t_max: f32, multibounce: f32) -> SrcRayHit {
    let hit = scene_hit(origin, dir, min(t_max, scene_far), false);
    if hit.id == 0u {
        return SrcRayHit(t_max, scene_sky(dir), 0u);
    }
    let pt = origin + dir * hit.t;
    let mat = scene_material(hit.id, pt);
    let n = faceForward(hit.n, dir, hit.n);
    var rad = mat.emission + cloister_direct_diffuse(pt, n, mat);
    if multibounce > 0.001 {
        let prev_irr = src_query_prev_irradiance(pt, n);
        rad += multibounce * mat.base * (vec3f(1.0) - mat.f0) * prev_irr;
    }
    return SrcRayHit(hit.t, rad, 1u);
}
