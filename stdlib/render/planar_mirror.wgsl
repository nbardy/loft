// SPDX-License-Identifier: Apache-2.0
//@import "shore_resolve.wgsl"
// Mirror draws use cull: none. Clip fragments below the actual waterline.
// Use radial HDR alpha with pm_project_oblique, standard depth with pm_clip.

const PM_CLIP_MARGIN: f32 = 0.02;
const PM_MAX_UV_OFFSET: f32 = 0.06;
const PM_SKY_DIST: f32 = 24.0;

// Unit airward normal. Signed distances and reflected travel are in metres.
struct PmPlane { n: vec3f, d: f32 }
struct PmView { cam: SrCam, plane: PmPlane, guard: vec2f }
struct PmHit { rgb: vec3f, confidence: f32, path: f32, error: f32, uv: vec2f }

fn pm_plane_horiz(water_y: f32) -> PmPlane {
    return PmPlane(vec3f(0, 1, 0), -water_y);
}

// y = b*z + c. Scale the offset with the normal.
fn pm_plane_slope_z(b: f32, c: f32) -> PmPlane {
    let scale = inverseSqrt(1.0 + b*b);
    return PmPlane(vec3f(0, scale, -b*scale), -c*scale);
}

fn pm_signed_dist(pl: PmPlane, p: vec3f) -> f32 {
    return dot(pl.n, p) + pl.d;
}

fn pm_reflect_pos(pl: PmPlane, p: vec3f) -> vec3f {
    return p - (2.0 * pm_signed_dist(pl, p)) * pl.n;
}

fn pm_reflect_dir(pl: PmPlane, v: vec3f) -> vec3f {
    return v - (2.0 * dot(pl.n, v)) * pl.n;
}

// H has determinant -1. Rebuilding up by cross product would invert image Y.
// For x on the plane, x - O = H(x - eye), so x + s*H(D) stays at
// 0.5 + (uv_eye(x) - 0.5) / guard for all positive s.
fn pm_mirror_cam(cam: SrCam, pl: PmPlane) -> SrCam {
    return SrCam(pm_reflect_pos(pl, cam.eye), pm_reflect_dir(pl, cam.fwd),
                 pm_reflect_dir(pl, cam.right), pm_reflect_dir(pl, cam.up),
                 cam.tan_half_fov, cam.aspect, cam.near_z, cam.far_z);
}

fn pm_view(cam: SrCam, pl: PmPlane, guard: vec2f) -> PmView {
    return PmView(pm_mirror_cam(cam, pl), pl, guard);
}

fn pm_ray(cam: SrCam, uv: vec2f) -> vec3f {
    let xy = (2.0 * uv - 1.0) * cam.tan_half_fov;
    return normalize(cam.fwd + cam.right * (xy.x * cam.aspect) - cam.up * xy.y);
}

fn pm_ray_guarded(v: PmView, uv: vec2f) -> vec3f {
    return pm_ray(v.cam, 0.5 + (uv - 0.5) * v.guard);
}

fn pm_project_oblique(m_cam: SrCam, pl: PmPlane, p_world: vec3f, use_oblique: bool) -> vec4f {
    let v = p_world - m_cam.eye;
    let xy = vec2f(dot(v, m_cam.right) / m_cam.aspect, dot(v, m_cam.up)) / m_cam.tan_half_fov;
    let z = dot(v, m_cam.fwd);
    let standard = (z - m_cam.near_z) * m_cam.far_z / (m_cam.far_z - m_cam.near_z);
    if use_oblique {
        // WebGPU clips at 0. Scale the plane to reach w at the opposite far
        // corner. Subtracting the fourth row here would move the near plane.
        let cw = pm_signed_dist(pl, m_cam.eye) + PM_CLIP_MARGIN;
        let cq = m_cam.tan_half_fov * (abs(dot(pl.n, m_cam.right)) * m_cam.aspect +
                 abs(dot(pl.n, m_cam.up))) + dot(pl.n, m_cam.fwd) + cw / m_cam.far_z;
        if cw < -0.15 && cq > 0.05 {
            return vec4f(xy, (pm_signed_dist(pl, p_world) + PM_CLIP_MARGIN) / cq, z);
        }
    }
    return vec4f(xy, standard, z);
}

fn pm_clip(m: PmView, p: vec3f) -> vec4f {
    let clip = pm_project_oblique(m.cam, m.plane, p, false);
    return vec4f(clip.xy / m.guard, clip.zw);
}

fn pm_clip_guarded(v: PmView, p_world: vec3f) -> vec4f {
    return pm_clip(v, p_world);
}

fn pm_inside(uv: vec2f) -> bool {
    return all(uv >= vec2f(0)) && all(uv < vec2f(1));
}

fn pm_edge(p: vec2f, size: vec2f) -> f32 {
    let border = min(p, size - p);
    return min(border.x, border.y);
}

// Single-target path. MirrorHdr stores linear radiance and radial range, 0 for
// sky. Track surviving bilinear mass separately so a black occluder stays valid.
fn pm_gather_gated(
    mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane,
    uv: vec2f, d_water: f32, d_ref: f32,
) -> vec4f {
    if !pm_inside(uv) { return vec4f(0); }
    let dim = vec2i(textureDimensions(mirror_tex));
    let px = uv * vec2f(dim);
    let base = vec2i(floor(px - 0.5));
    // A ripple can move the footprint from sky onto a new solid. In that
    // case use the new centre range to avoid averaging unrelated solid layers.
    var reference = d_ref;
    if reference == 0.0 {
        let center = textureLoad(mirror_tex, vec2i(px), 0).a;
        if center > d_water + PM_CLIP_MARGIN { reference = center; }
    }
    let tol = max(0.20, 0.18 * min(PM_SKY_DIST, reference - d_water));
    var sum = vec4f(0);
    for (var i = 0; i < 4; i++) {
        let ij = base + vec2i(i & 1, i >> 1u);
        if any(ij < vec2i(0)) || any(ij >= dim) { continue; }
        let center = vec2f(ij) + 0.5;
        let w = 1.0 - abs(center - px);
        let tap = textureLoad(mirror_tex, ij, 0);
        var agree = 1.0;
        if tap.a != 0.0 {
            if tap.a <= d_water + PM_CLIP_MARGIN { continue; }
            let x = m_cam.eye + tap.a * pm_ray(m_cam, center / vec2f(dim));
            if pm_signed_dist(pl, x) < -PM_CLIP_MARGIN { continue; }
            if reference > 0.0 {
                agree = 1.0 - smoothstep(0.35 * tol, tol, abs(tap.a - reference));
            }
        }
        sum += vec4f(tap.rgb, 1.0) * (w.x * w.y * agree);
    }
    return vec4f(sum.rgb / max(sum.w, 1e-8), saturate(sum.w));
}

fn pm_sample_mirror(
    mirror_tex: texture_2d<f32>, m_cam: SrCam, pl: PmPlane,
    p_water: vec3f, n_wave: vec3f, v_to_eye: vec3f, wave_grad: vec2f,
) -> vec4f {
    let base = sr_project(m_cam, p_water);
    if pm_signed_dist(pl, m_cam.eye) >= -PM_CLIP_MARGIN ||
       base.z <= m_cam.near_z || base.z >= m_cam.far_z || !pm_inside(base.xy) {
        return vec4f(0);
    }
    let r = reflect(-v_to_eye, n_wave);
    let h = pm_signed_dist(pl, p_water) / 0.06;
    let trust = exp(-h*h) * smoothstep(-0.04, 0.10, dot(r, pl.n));
    if trust <= 1e-4 { return vec4f(0); }

    let size = vec2f(textureDimensions(mirror_tex));
    let d_water = distance(p_water, m_cam.eye);
    let d0 = textureLoad(mirror_tex, vec2i(base.xy * size), 0).a;
    let travel = select(PM_SKY_DIST, clamp(d0 - d_water, 0.05, PM_SKY_DIST), d0 > d_water);
    let q = p_water + r * (travel / (1.0 + 2.5 * length(wave_grad)));
    let projected = sr_project(m_cam, q);
    var uv = base.xy;
    if projected.z > m_cam.near_z {
        uv += clamp(projected.xy - base.xy, vec2f(-PM_MAX_UV_OFFSET), vec2f(PM_MAX_UV_OFFSET));
    }
    var tap = pm_gather_gated(mirror_tex, m_cam, pl, uv, d_water, d0);
    if tap.w < 0.15 {
        uv = base.xy;
        tap = pm_gather_gated(mirror_tex, m_cam, pl, uv, d_water, d0);
    }
    let edge = smoothstep(0.0, 0.035, pm_edge(uv, vec2f(1)));
    return vec4f(tap.rgb, trust * edge * smoothstep(0.05, 0.55, tap.w));
}

// Guarded path. MirrorZ is forward [0,1] depth with clear 1. In the filter
// only, z = 0 denotes sky and positive z is linear camera-forward distance.
fn pm_view_z(cam: SrCam, depth: f32) -> f32 {
    return cam.near_z * cam.far_z / (cam.far_z - depth * (cam.far_z - cam.near_z));
}

fn pm_world(m: PmView, uv: vec2f, z: f32) -> vec3f {
    let ray = pm_ray_guarded(m, uv);
    return m.cam.eye + ray * (z / dot(ray, m.cam.fwd));
}

// Return premultiplied support. Accumulate across all lobes before division.
fn pm_depth_tent(
    m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
    size: vec2f, px: vec2f, z: f32,
) -> vec4f {
    let base = floor(px - 0.5);
    var sum = vec4f(0);
    for (var i = 0; i < 4; i++) {
        let ij = base + vec2f(f32(i & 1), f32(i >> 1u));
        if any(ij < vec2f(0)) || any(ij >= size) { continue; }
        let depth = textureLoad(zbuf, vec2i(ij), 0);
        if (depth == 1.0) != (z == 0.0) { continue; }
        if z > 0.0 {
            let tz = pm_view_z(m.cam, depth);
            if abs(tz - z) > max(0.04, 0.02 * z) { continue; }
            let x = pm_world(m, (ij + 0.5) / size, tz);
            if pm_signed_dist(m.plane, x) < -PM_CLIP_MARGIN { continue; }
        }
        let w = 1.0 - abs(ij + 0.5 - px);
        sum += w.x * w.y * vec4f(textureLoad(color, vec2i(ij), 0).rgb, 1.0);
    }
    return sum;
}

// Differentiate the perspective divide at the corrected hit. A sky sample
// depends on direction alone and has no parallax from the surface footprint.
fn pm_pixel_delta(m: PmView, uv: vec2f, size: vec2f, z: f32, dx: vec3f) -> vec2f {
    let xy = vec2f(dot(dx, m.cam.right) / m.cam.aspect, -dot(dx, m.cam.up));
    let d = 0.5 * xy / (m.cam.tan_half_fov * m.guard) - (uv - 0.5) * dot(dx, m.cam.fwd);
    return d * (size / z);
}

// Integrate a pixel's projected covariance after subtracting the bilinear
// tent's 1/6 texel^2 per axis. Collapsed axes cost just one sample.
fn pm_filter(
    m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
    size: vec2f, px: vec2f, z: f32, dx: vec2f, dy: vec2f, high: bool,
) -> vec4f {
    let diag = (dx*dx + dy*dy) / 12.0;
    let delta = vec2f(diag.x - diag.y, (dx.x*dx.y + dy.x*dy.y) / 6.0);
    let gap = length(delta);
    let variance = 0.5 * (diag.x + diag.y + vec2f(gap, -gap));
    let radius = sqrt(max(variance - 1.0/6.0, vec2f(0)));
    if radius.x == 0.0 {
        let tap = pm_depth_tent(m, color, zbuf, size, px, z);
        return vec4f(tap.rgb / max(tap.w, 1e-8), smoothstep(0.20, 0.72, tap.w));
    }
    if radius.x >= 7.0 { return vec4f(0); }

    var axis = vec2f(1, 0);
    if gap > 0.0 {
        // Pick the longer eigenvector expression to avoid cancellation.
        axis = normalize(select(vec2f(delta.y, gap - delta.x),
                                vec2f(gap + delta.x, delta.y), delta.x >= 0.0));
    }
    let a = min(3.0, radius.x) * axis;
    let b = min(3.0, radius.y) * vec2f(-axis.y, axis.x);
    let nx = select(2, 3, high);
    let ny = select(1, nx, radius.y > 0.0);
    var sum = vec4f(0);
    for (var j = 0; j < ny; j++) {
        for (var i = 0; i < nx; i++) {
            var offset = 2.0 * vec2f(f32(i), f32(j)) - 1.0;
            var w = vec2f(0.5);
            if high {
                offset = (offset - 1.0) * (0.5 * sqrt(3.0));
                w = select(vec2f(1.0/6.0), vec2f(2.0/3.0), offset == vec2f(0));
            }
            if ny == 1 { w.y = 1.0; }
            let q = px + offset.x * a + offset.y * b;
            sum += w.x * w.y * pm_depth_tent(m, color, zbuf, size, q, z);
        }
    }
    let confidence = smoothstep(0.20, 0.72, sum.w) * (1.0 - smoothstep(3.0, 7.0, radius.x));
    return vec4f(sum.rgb / max(sum.w, 1e-8), confidence);
}

// r is the reflected unit direction. dr and dp are its and the water point's
// changes across one eye pixel, X then Y. Use 3 trials for 2x2, 5 for 3x3.
// A miss has path 0, sky uses a 28 m air leg. Geometry error is in metres.
fn pm_trace(
    m: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
    p: vec3f, r: vec3f, dr: mat2x3f, dp: mat2x3f, iterations: u32,
) -> PmHit {
    let cam = m.cam;
    let k = dot(r, cam.fwd);
    let z0 = dot(p - cam.eye, cam.fwd);
    let dim = textureDimensions(zbuf);
    if k <= 0.015 || pm_signed_dist(m.plane, cam.eye) >= -PM_CLIP_MARGIN ||
       any(dim != textureDimensions(color)) { return PmHit(); }
    let size = vec2f(dim);
    let pixel = max(length(dp[0]), length(dp[1]));
    let bias = max(0.025, 2.0 * pixel);
    if bias >= PM_SKY_DIST { return PmHit(); }
    let eye = pm_reflect_pos(m.plane, cam.eye);
    var s = clamp(0.92 + 0.718 * distance(p, eye), max(0.08, bias), PM_SKY_DIST);
    let flat = abs(pm_signed_dist(m.plane, p)) < 1e-4 && length(cross(p - cam.eye, r)) < 1e-4;
    var hit = PmHit();
    var best_z = 0.0;
    var best_error = 1e30;
    var previous_z = 0.0;
    for (var i = 0u; i < min(iterations, 5u); i++) {
        let trial = p + s*r;
        let clip = pm_clip(m, trial);
        let last_z = previous_z;
        previous_z = 0.0;
        // Failed projections retreat toward the surface without a texture read.
        let retreat = 0.5 * (s + bias);
        if clip.w <= cam.near_z || clip.w >= cam.far_z { s = retreat; continue; }
        let uv = 0.5 + vec2f(0.5, -0.5) * clip.xy / clip.w;
        if !pm_inside(uv) { s = retreat; continue; }
        let ij = vec2i(uv * size);
        let depth = textureLoad(zbuf, ij, 0);
        if depth == 1.0 {
            // Require clear depth both here and in the direction at infinity.
            let xy = vec2f(dot(r, cam.right) / cam.aspect, -dot(r, cam.up));
            let sky = 0.5 + 0.5 * xy / (k * cam.tan_half_fov * m.guard);
            if hit.path == 0.0 && dot(r, m.plane.n) > 0.0 && pm_inside(sky) &&
               textureLoad(zbuf, vec2i(sky * size), 0) == 1.0 {
                hit = PmHit(vec3f(0), 1.0, 28.0, 0.0, sky);
                break;
            }
            s = retreat;
            continue;
        }

        let z = pm_view_z(cam, depth);
        let path = (z - z0) / k;
        let center = (vec2f(ij) + 0.5) / size;
        let x = pm_world(m, center, z);
        if path <= bias || pm_signed_dist(m.plane, x) < -PM_CLIP_MARGIN {
            s = retreat;
            continue;
        }
        previous_z = z;
        s = clamp(mix(s, path, 0.86), bias, PM_SKY_DIST);
        let consistent = last_z > 0.0 && abs(last_z - z) <= max(0.04, 0.02 * z);
        if !flat && !consistent { continue; }

        // Compare against the fetched texel's own ray, never the trial ray.
        let q = p + path*r;
        let corrected = 0.5 + (sr_project(cam, q).xy - 0.5) / m.guard;
        let trial_error = distance(x, trial);
        if !pm_inside(corrected) || length((corrected - center) * size) > 1.5 ||
           trial_error >= best_error { continue; }
        best_error = trial_error;
        best_z = z;
        let err = distance(x, q);
        let tol = 0.025 + 2.25 * z * cam.tan_half_fov * m.guard.y / size.y;
        hit = PmHit(vec3f(0), 1.0 - smoothstep(0.65, 2.5, err / tol), path, err, corrected);
        if flat { break; }
    }
    if hit.path == 0.0 { return hit; }

    let sky = best_z == 0.0;
    let z = select(best_z, k, sky);
    let dx = pm_pixel_delta(m, hit.uv, size, z, select(dp[0] + hit.path*dr[0], dr[0], sky));
    let dy = pm_pixel_delta(m, hit.uv, size, z, select(dp[1] + hit.path*dr[1], dr[1], sky));
    let px = hit.uv * size;
    let sample = pm_filter(m, color, zbuf, size, px, best_z, dx, dy, iterations >= 5u);
    if sample.w <= 0.0 { return PmHit(); }
    hit.rgb = sample.rgb;
    hit.confidence *= smoothstep(1.0, 8.0, pm_edge(px, size)) * sample.w;
    return hit;
}

fn pm_trace_depth(
    v: PmView, color: texture_2d<f32>, zbuf: texture_depth_2d,
    p: vec3f, r: vec3f, iterations: u32,
) -> PmHit {
    return pm_trace(v, color, zbuf, p, r, mat2x3f(), mat2x3f(), iterations);
}

// Pass sr_ssr_hit(...) with ssr_path = 0 when only confidence is available,
// or vec4f(0) when skipping SSR. Known ranges allow a nearer contact to win.
fn pm_ssr_fallback(mirror: PmHit, ssr: vec4f, ssr_path: f32, environment: vec3f) -> vec3f {
    let m = saturate(mirror.confidence);
    var need = 1.0 - m;
    if ssr_path > 0.0 && mirror.path > 0.0 {
        let relative = abs(ssr_path - mirror.path) / max(0.5, mirror.path);
        let agree = 1.0 - smoothstep(0.04, 0.20, relative);
        let contact = select(0.0, 1.0 - smoothstep(0.35, 1.5, ssr_path), ssr_path + 0.04 < mirror.path);
        need = max(need, max(contact, 0.20 * agree));
    }
    return mix(mix(environment, mirror.rgb, m), ssr.rgb, saturate(ssr.a) * need);
}

// Apply water-to-hit scatter before Fresnel, then the real eye leg once.
fn pm_two_leg_composite(
    water_body_rgb: vec3f, reflected_surf_rgb: vec3f,
    refl_leg_rgb: vec3f, refl_leg_tr: f32, fresnel: f32,
    eye_air_rgb: vec3f, eye_air_tr: f32,
) -> vec3f {
    let reflected = refl_leg_rgb + refl_leg_tr * reflected_surf_rgb;
    return eye_air_rgb + eye_air_tr * mix(water_body_rgb, reflected, fresnel);
}
