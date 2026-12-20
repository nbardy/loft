// SPDX-License-Identifier: Apache-2.0
// Screen-Space 2.5D Radiance Cascades (SSRC) — 4 cascades (c3 -> c2 -> c1 -> c0),
// K = 4 angular branching, l = 4 geometric ray interval scaling, 2.5D depth-thickness
// occlusion, and depth+normal-aware bilateral cascade merging and upsampling.

@group(1) @binding(0) var SsrcGuide: texture_2d<f32>;
@group(1) @binding(1) var SsrcDirect: texture_2d<f32>;
@group(1) @binding(2) var {{UPPER_C}}: texture_2d<f32>;
@group(1) @binding(3) var SsrcOut: texture_2d<f32>;
@group(1) @binding(4) var hdr_tex: texture_2d<f32>;
@group(1) @binding(5) var vis_tex: texture_2d<u32>;
@group(1) @binding(6) var AaaGuide: texture_2d<f32>;
@group(1) @binding(7) var AaaSurface: texture_2d<f32>;
@group(1) @binding(8) var AaaDirect: texture_2d<f32>;
@group(1) @binding(9) var {{COLOR_TEX}}: texture_2d<f32>;
@group(1) @binding(10) var {{DEPTH_TEX}}: texture_depth_2d;

const SSRC_TAU: f32 = 6.283185307;

struct SsrcPrepOut {
    @location(0) guide: vec4f,
    @location(1) direct: vec4f,
}

struct SsrcResolveOut {
    @location(0) color: vec4f,
    @location(1) gi: vec4f,
}

struct SsrcCam {
    right: vec3f,
    up: vec3f,
    fwd: vec3f,
    tan_xy: vec2f,
}

@vertex
fn vs_ssrc(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(p[i], 0.0, 1.0);
}

fn ssrc_luma(c: vec3f) -> f32 {
    return dot(max(c, vec3f(0.0)), vec3f(0.2126, 0.7152, 0.0722));
}

fn ssrc_soft_clamp(c: vec3f, cap: f32) -> vec3f {
    let pos = max(c, vec3f(0.0));
    let m = max(pos.x, max(pos.y, pos.z));
    if m <= 1e-6 { return vec3f(0.0); }
    let lim = max(cap, 1.0);
    let scaled = lim * (1.0 - exp(-m / lim));
    return pos * (scaled / m);
}

fn ssrc_camera_from_frame() -> SsrcCam {
    let sz = max(vec2f(frame.size.xy), vec2f(2.0));
    let center = sz * 0.5;
    let fwd = normalize(loft_ray(center));
    let rx = loft_ray(center + vec2f(1.0, 0.0)) - fwd;
    let right = normalize(rx - fwd * dot(rx, fwd));
    let ry = loft_ray(center + vec2f(0.0, -1.0)) - fwd;
    let up = normalize(ry - fwd * dot(ry, fwd) - right * dot(ry, right));
    let r_edge = loft_ray(vec2f(sz.x, center.y));
    let t_edge = loft_ray(vec2f(center.x, 0.0));
    let tan_x = abs(dot(r_edge / max(dot(r_edge, fwd), 1e-4), right));
    let tan_y = abs(dot(t_edge / max(dot(t_edge, fwd), 1e-4), up));
    return SsrcCam(right, up, fwd, vec2f(max(tan_x, 0.05), max(tan_y, 0.05)));
}

fn ssrc_tan_xy(dims: vec2i) -> vec2f {
    if {{USE_DEPTH_PROJ}}u == 1u {
        let aspect = f32(dims.x) / max(f32(dims.y), 1.0);
        let ty = max(f32({{TAN_HALF_FOV}}), 0.05);
        return vec2f(ty * aspect, ty);
    }
    return ssrc_camera_from_frame().tan_xy;
}

fn ssrc_unproject_uv(uv: vec2f, z_lin: f32, tan_xy: vec2f) -> vec3f {
    let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    return vec3f(ndc.x * tan_xy.x * z_lin, ndc.y * tan_xy.y * z_lin, z_lin);
}

fn ssrc_world_to_view_dir(cam: SsrcCam, w: vec3f) -> vec3f {
    let v = vec3f(dot(w, cam.right), dot(w, cam.up), dot(w, cam.fwd));
    let l = length(v);
    return select(vec3f(0.0, 0.0, -1.0), v / l, l > 1e-6);
}

// ---------- Pipeline A: Vis64 (Realtime) guide reconstruction ----------

fn ssrc_vis64_world(px: vec2i, limit: vec2i) -> vec4f {
    let q = clamp(px, vec2i(0), limit);
    let hit = textureLoad(vis_tex, q, 0).xy;
    let d = bitcast<f32>(hit.y);
    if hit.x == LOFT_EMPTY || !(d > 0.0 && d < 1e5) { return vec4f(0.0); }
    return vec4f(frame.eye.xyz + loft_ray(vec2f(q) + 0.5) * d, d);
}

fn ssrc_vis64_tangent(p: vec3f, px: vec2i, stride: vec2i, limit: vec2i) -> vec3f {
    let l = ssrc_vis64_world(px - stride, limit);
    let r = ssrc_vis64_world(px + stride, limit);
    let dl = p - l.xyz;
    let dr = r.xyz - p;
    let has_l = l.w > 0.0 && all(px - stride >= vec2i(0));
    let has_r = r.w > 0.0 && all(px + stride <= limit);
    if has_l && (!has_r || dot(dl, dl) < dot(dr, dr)) { return dl; }
    return select(vec3f(0.0), dr, has_r);
}

fn ssrc_vis64_view_guide(px: vec2i, limit: vec2i, cam: SsrcCam) -> vec4f {
    let c = ssrc_vis64_world(px, limit);
    if c.w <= 0.0 { return vec4f(0.0); }
    let rd = loft_ray(vec2f(px) + 0.5);
    let view = -rd;
    let tx = ssrc_vis64_tangent(c.xyz, px, vec2i(1, 0), limit);
    let ty = ssrc_vis64_tangent(c.xyz, px, vec2i(0, 1), limit);
    let cr = cross(tx, ty);
    var nw = view;
    if dot(cr, cr) >= 1e-18 {
        nw = normalize(cr) * select(-1.0, 1.0, dot(cr, view) >= 0.0);
    }
    let z_lin = max(c.w * dot(rd, cam.fwd), 1e-4);
    let nv = ssrc_world_to_view_dir(cam, nw);
    return vec4f(nv, z_lin);
}

@fragment
fn fs_prep_vis64(@builtin(position) pos: vec4f) -> SsrcPrepOut {
    let full_dims = vec2i(textureDimensions(hdr_tex));
    let limit = full_dims - vec2i(1);
    let base = clamp(vec2i(pos.xy) * 2, vec2i(0), limit);
    let cam = ssrc_camera_from_frame();

    // Pick closest valid surface in the 2x2 quad for the geometry guide,
    // and energy-preserving luminance-weighted average for emissive/direct radiance.
    var best_guide = vec4f(0.0);
    var best_z = 1e9;
    var rad_sum = vec3f(0.0);
    var rad_w = 0.0;
    var valid_count = 0.0;
    let cap = f32({{MAX_RAD}});

    for (var oy = 0; oy < 2; oy++) {
        for (var ox = 0; ox < 2; ox++) {
            let p = min(base + vec2i(ox, oy), limit);
            let g = ssrc_vis64_view_guide(p, limit, cam);
            if g.w > 0.0 {
                if g.w < best_z {
                    best_z = g.w;
                    best_guide = g;
                }
                let c = ssrc_soft_clamp(textureLoad(hdr_tex, p, 0).rgb, cap);
                let w = 1.0 + 0.5 * ssrc_luma(c);
                rad_sum += c * w;
                rad_w += w;
                valid_count += 1.0;
            }
        }
    }
    if valid_count < 0.5 {
        return SsrcPrepOut(vec4f(0.0), vec4f(0.0));
    }
    let rad = rad_sum / max(rad_w, 1e-5);
    return SsrcPrepOut(best_guide, vec4f(rad, ssrc_luma(rad)));
}

// ---------- Pipeline B: Realtime AAA (AaaGuide / AaaSurface / AaaDirect) ----------

@fragment
fn fs_prep_aaa(@builtin(position) pos: vec4f) -> SsrcPrepOut {
    let full_dims = vec2i(textureDimensions(AaaGuide));
    let limit = full_dims - vec2i(1);
    let base = clamp(vec2i(pos.xy) * 2, vec2i(0), limit);
    let cam = ssrc_camera_from_frame();
    let cap = f32({{MAX_RAD}});

    var best_guide = vec4f(0.0);
    var best_z = 1e9;
    var rad_sum = vec3f(0.0);
    var rad_w = 0.0;
    var alb_sum = 0.0;
    var valid_count = 0.0;

    for (var oy = 0; oy < 2; oy++) {
        for (var ox = 0; ox < 2; ox++) {
            let p = min(base + vec2i(ox, oy), limit);
            let ag = textureLoad(AaaGuide, p, 0);
            if ag.w > 0.0 {
                let rd = loft_ray(vec2f(p) + 0.5);
                let z_lin = max(ag.w * dot(rd, cam.fwd), 1e-4);
                let nv = ssrc_world_to_view_dir(cam, ag.xyz);
                if z_lin < best_z {
                    best_z = z_lin;
                    best_guide = vec4f(nv, z_lin);
                }
                let d_rad = ssrc_soft_clamp(textureLoad(AaaDirect, p, 0).rgb, cap);
                let surf = textureLoad(AaaSurface, p, 0);
                // Preserve bright narrow emissive filaments (lantern flames, rim pools)
                // during 2x2 downsampling without energy explosion.
                let w = 1.0 + 0.8 * ssrc_luma(d_rad);
                rad_sum += d_rad * w;
                rad_w += w;
                alb_sum += ssrc_luma(surf.rgb);
                valid_count += 1.0;
            }
        }
    }
    if valid_count < 0.5 {
        return SsrcPrepOut(vec4f(0.0), vec4f(0.0));
    }
    let rad = rad_sum / max(rad_w, 1e-5);
    return SsrcPrepOut(best_guide, vec4f(rad, alb_sum / valid_count));
}

// ---------- Pipeline C: Generic Depth + Color raster scenes ----------

fn ssrc_linearize_depth(d: f32) -> f32 {
    if d >= 0.99995 || d <= 0.0 { return 0.0; }
    let near = max(f32({{DEPTH_NEAR}}), 1e-4);
    let far = f32({{DEPTH_FAR}});
    if far <= near {
        // Infinite far plane: d = 1 - near / z => z = near / (1 - d)
        return near / max(1.0 - d, 1e-5);
    }
    return (near * far) / max(far - d * (far - near), 1e-5);
}

fn ssrc_depth_view_pos(px: vec2i, dims: vec2i, tan_xy: vec2f) -> vec4f {
    let q = clamp(px, vec2i(0), dims - vec2i(1));
    let d = textureLoad({{DEPTH_TEX}}, q, 0);
    let z = ssrc_linearize_depth(d);
    if z <= 0.0 { return vec4f(0.0); }
    let uv = (vec2f(q) + 0.5) / vec2f(dims);
    return vec4f(ssrc_unproject_uv(uv, z, tan_xy), z);
}

fn ssrc_depth_tangent(p: vec3f, px: vec2i, stride: vec2i, dims: vec2i, tan_xy: vec2f) -> vec3f {
    let l = ssrc_depth_view_pos(px - stride, dims, tan_xy);
    let r = ssrc_depth_view_pos(px + stride, dims, tan_xy);
    let dl = p - l.xyz;
    let dr = r.xyz - p;
    let has_l = l.w > 0.0 && all(px - stride >= vec2i(0));
    let has_r = r.w > 0.0 && all(px + stride < dims);
    if has_l && (!has_r || dot(dl, dl) < dot(dr, dr)) { return dl; }
    return select(vec3f(0.0), dr, has_r);
}

fn ssrc_depth_view_guide(px: vec2i, dims: vec2i, stride: i32, tan_xy: vec2f) -> vec4f {
    let c = ssrc_depth_view_pos(px, dims, tan_xy);
    if c.w <= 0.0 { return vec4f(0.0); }
    let tx = ssrc_depth_tangent(c.xyz, px, vec2i(stride, 0), dims, tan_xy);
    let ty = ssrc_depth_tangent(c.xyz, px, vec2i(0, stride), dims, tan_xy);
    let cr = cross(tx, ty);
    let v_to_cam = normalize(-c.xyz);
    var n = v_to_cam;
    if dot(cr, cr) >= 1e-16 {
        n = normalize(cr) * select(-1.0, 1.0, dot(cr, v_to_cam) >= 0.0);
    }
    return vec4f(n, c.w);
}

@fragment
fn fs_prep_depth(@builtin(position) pos: vec4f) -> SsrcPrepOut {
    let half_dims = max(vec2i(frame.size.xy) / 2, vec2i(1));
    let src_dims = vec2i(textureDimensions({{COLOR_TEX}}));
    let uv = pos.xy / vec2f(half_dims);
    let center = clamp(vec2i(floor(uv * vec2f(src_dims))), vec2i(0), src_dims - vec2i(1));
    let scale = max(src_dims / max(half_dims, vec2i(1)), vec2i(1));
    let tan_xy = ssrc_tan_xy(src_dims);
    let cap = f32({{MAX_RAD}});

    let g = ssrc_depth_view_guide(center, src_dims, max(scale.x / 2, 1), tan_xy);
    if g.w <= 0.0 {
        return SsrcPrepOut(vec4f(0.0), vec4f(0.0));
    }

    // 2x2 radiance tap across the source footprint mapped onto this half-res texel.
    let step_px = max(scale / 2, vec2i(1));
    let base = clamp(center - step_px / 2, vec2i(0), src_dims - vec2i(1));
    var rad_sum = vec3f(0.0);
    var rad_w = 0.0;
    for (var oy = 0; oy < 2; oy++) {
        for (var ox = 0; ox < 2; ox++) {
            let p = min(base + vec2i(ox, oy) * step_px, src_dims - vec2i(1));
            let z = ssrc_linearize_depth(textureLoad({{DEPTH_TEX}}, p, 0));
            if z > 0.0 {
                let c = ssrc_soft_clamp(textureLoad({{COLOR_TEX}}, p, 0).rgb, cap);
                let w = exp(-abs(z - g.w) / max(0.12 * g.w + 0.1, 1e-4));
                rad_sum += c * w;
                rad_w += w;
            }
        }
    }
    let rad = rad_sum / max(rad_w, 1e-5);
    return SsrcPrepOut(g, vec4f(rad, ssrc_luma(rad)));
}

// ---------- Core 4-Cascade 2.5D Screen-Space Radiance Cascades ----------
// Cascade n in {0, 1, 2, 3}:
//   ang_side   = 2^(n+1)   -> {2, 4, 8, 16}
//   num_dirs   = 4^(n+1)   -> {4, 16, 64, 256}
//   spacing    = 2^(n+1)   half-res pixels
//   interval   = [t_start, t_end] with l = 4 geometric length scaling:
//     c0: [0,  1]*t0, c1: [1,  5]*t0, c2: [5, 21]*t0, c3: [21, 85]*t0

fn ssrc_interval(cascade_idx: u32, half_dims: vec2i) -> vec2f {
    let min_dim = f32(min(half_dims.x, half_dims.y));
    let t0 = 3.5 * clamp(min_dim / 256.0, 0.5, 2.5);
    if cascade_idx == 0u { return vec2f(0.5, 1.0 * t0); }
    if cascade_idx == 1u { return vec2f(1.0 * t0, 5.0 * t0); }
    if cascade_idx == 2u { return vec2f(5.0 * t0, 21.0 * t0); }
    return vec2f(21.0 * t0, 85.0 * t0);
}

fn ssrc_step_count(cascade_idx: u32) -> i32 {
    if cascade_idx == 0u { return 6; }
    if cascade_idx == 1u { return 10; }
    if cascade_idx == 2u { return 12; }
    return 14;
}

fn ssrc_probe_center_half(probe_id: vec2i, ang_side: i32, half_dims: vec2i) -> vec2f {
    let raw = (vec2f(probe_id) + 0.5) * f32(ang_side);
    return clamp(raw, vec2f(0.5), vec2f(half_dims) - vec2f(0.5));
}

fn ssrc_march_interval(
    probe_pos_px: vec2f,
    probe_guide: vec4f,
    dir2: vec2f,
    cascade_idx: u32,
    half_dims: vec2i,
    tan_xy: vec2f,
) -> vec4f {
    if probe_guide.w <= 0.0 {
        return vec4f(0.0, 0.0, 0.0, 1.0);
    }
    let dims_f = vec2f(half_dims);
    let p_uv = probe_pos_px / dims_f;
    let p_view = ssrc_unproject_uv(p_uv, probe_guide.w, tan_xy);
    let p_norm = normalize(probe_guide.xyz);

    // Approximate world-space width of 1 half-res pixel at depth z_p.
    let px_world = (2.0 * tan_xy.y * probe_guide.w) / max(dims_f.y, 1.0);
    let base_thick = max(f32({{THICKNESS}}), 0.05) + 0.10 * probe_guide.w;
    let dist_falloff = max(f32({{DIST_FALLOFF}}), 0.0);

    let span = ssrc_interval(cascade_idx, half_dims);
    let steps = ssrc_step_count(cascade_idx);
    let dt = (span.y - span.x) / f32(steps);
    let elev_thresh = select(0.06, 0.08, cascade_idx == 0u);
    let min_3d_dist = max(0.03, 0.015 * probe_guide.w);

    var accum_rad = vec3f(0.0);
    var beta = 1.0;

    for (var s = 0; s < steps; s++) {
        if beta < 0.03 { break; }
        let t = span.x + (f32(s) + 0.5) * dt;
        let q_px_f = probe_pos_px + dir2 * t;
        if q_px_f.x < 0.5 || q_px_f.y < 0.5 || q_px_f.x >= dims_f.x - 0.5 || q_px_f.y >= dims_f.y - 0.5 {
            break;
        }
        let q_px = clamp(vec2i(floor(q_px_f)), vec2i(0), half_dims - vec2i(1));
        let q_guide = textureLoad(SsrcGuide, q_px, 0);
        if q_guide.w <= 0.0 { continue; }

        let q_view = ssrc_unproject_uv((vec2f(q_px) + 0.5) / dims_f, q_guide.w, tan_xy);
        let delta = q_view - p_view;
        let dist3 = length(delta);
        if dist3 < min_3d_dist { continue; }

        let L = delta / dist3;
        let n_dot_l = dot(p_norm, L);
        if n_dot_l <= elev_thresh { continue; }

        // 2.5D depth-thickness test: valid neighbor surfaces lie within thickness
        // plus geometric 3D ray reach; detached foreground/background silhouettes
        // are rejected so thin foreground objects do not halo distant backgrounds.
        let world_r = t * px_world;
        let dz = q_view.z - p_view.z;
        let max_depth_jump = base_thick + 1.85 * world_r;
        if abs(dz) > max_depth_jump {
            // Foreground occluder close to probe's screen path still gently trims
            // background visibility without injecting false foreground glow.
            if dz < -max_depth_jump && abs(dz) < 3.5 * max_depth_jump {
                beta *= 0.72;
            }
            continue;
        }

        // Smooth hit opacity rises sharply above tangent plane to avoid flat-plane self-hits.
        let elev_w = smoothstep(elev_thresh, elev_thresh + 0.22, n_dot_l);
        let thick_w = 1.0 - smoothstep(0.65 * max_depth_jump, max_depth_jump, abs(dz));
        let hit_alpha = clamp(elev_w * (0.35 + 0.65 * thick_w), 0.0, 1.0);

        let q_rad = textureLoad(SsrcDirect, q_px, 0).rgb;
        let q_luma = ssrc_luma(q_rad);

        // Emitter-side facing prevents thin-wall back-side light leaks while still
        // blocking transmittance (beta -> 0) and letting bright emissives radiate freely.
        let back_face = smoothstep(-0.25, 0.18, dot(q_guide.xyz, -L));
        let emissive_boost = smoothstep(1.2, 2.6, q_luma);
        let emit_vis = max(back_face, 0.85 * emissive_boost);

        // 2.5D vertical solid-angle foreshortening: pairs with 2D angular 1/r
        // cascade subtense to yield physical 3D ~1/r^2 inverse-square attenuation.
        let cos_w = 0.35 + 0.65 * clamp(n_dot_l, 0.0, 1.0);
        let atten = 1.0 / (1.0 + dist_falloff * dist3);

        let sample_rad = q_rad * emit_vis * cos_w * atten;
        accum_rad += beta * hit_alpha * sample_rad;
        beta *= (1.0 - hit_alpha);
    }

    return vec4f(accum_rad, clamp(beta, 0.0, 1.0));
}

fn ssrc_merge_upper(
    probe_pos_px: vec2f,
    probe_guide: vec4f,
    dir_idx: i32,
    cascade_idx: u32,
    half_dims: vec2i,
) -> vec4f {
    let upper_ang = 1 << (cascade_idx + 2u);
    let upper_grid = max(half_dims / vec2i(upper_ang), vec2i(1));

    // Exact canonical Radiance Cascades bilinear probe coordinates in cascade n+1.
    let coarse_f = probe_pos_px / f32(upper_ang) - 0.5;
    let base = vec2i(floor(coarse_f));
    let frac = clamp(coarse_f - vec2f(base), vec2f(0.0), vec2f(1.0));

    let p_norm = normalize(probe_guide.xyz);
    let z_p = probe_guide.w;
    let z_sigma = max(0.08 * z_p + 0.15, 1e-4);

    var sum = vec4f(0.0);
    var w_sum = 0.0;
    var fallback = vec4f(0.0, 0.0, 0.0, 1.0);
    var fallback_dz = 1e9;

    for (var oy = 0; oy < 2; oy++) {
        for (var ox = 0; ox < 2; ox++) {
            let q_probe = clamp(base + vec2i(ox, oy), vec2i(0), upper_grid - vec2i(1));
            let w_sp = mix(1.0 - frac.x, frac.x, f32(ox)) * mix(1.0 - frac.y, frac.y, f32(oy));

            let q_center = vec2i(floor(ssrc_probe_center_half(q_probe, upper_ang, half_dims)));
            let q_guide = textureLoad(SsrcGuide, clamp(q_center, vec2i(0), half_dims - vec2i(1)), 0);

            // Average the K = 4 child directions spanning parent dir_idx's exact angular sector.
            var avg4 = vec4f(0.0);
            let child_base = dir_idx * 4;
            for (var k = 0; k < 4; k++) {
                let cd = child_base + k;
                let tx = q_probe * upper_ang + vec2i(cd % upper_ang, cd / upper_ang);
                avg4 += textureLoad({{UPPER_C}}, clamp(tx, vec2i(0), half_dims - vec2i(1)), 0);
            }
            avg4 *= 0.25;

            if q_guide.w <= 0.0 { continue; }
            let dz = abs(q_guide.w - z_p);
            if dz < fallback_dz {
                fallback_dz = dz;
                fallback = avg4;
            }
            let w_depth = exp(-(dz / z_sigma) * 2.5);
            let w_norm = 0.15 + 0.85 * pow(max(dot(p_norm, q_guide.xyz), 0.0), 2.0);
            let w = w_sp * w_depth * w_norm;
            sum += avg4 * w;
            w_sum += w;
        }
    }

    if w_sum > 1e-5 {
        return sum / w_sum;
    }
    return fallback;
}

@fragment
fn fs_trace_c3(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let half_dims = vec2i(textureDimensions(SsrcGuide));
    let t = clamp(vec2i(pos.xy), vec2i(0), half_dims - vec2i(1));
    let ang_side = 16;
    let probe_grid = max(half_dims / vec2i(ang_side), vec2i(1));
    let probe_id = t / vec2i(ang_side);
    if probe_id.x >= probe_grid.x || probe_id.y >= probe_grid.y {
        return vec4f(0.0, 0.0, 0.0, 1.0);
    }
    let local = t % vec2i(ang_side);
    let dir_idx = local.y * ang_side + local.x;
    let num_dirs = f32(ang_side * ang_side);
    let theta = (f32(dir_idx) + 0.5) * (SSRC_TAU / num_dirs);
    let dir2 = vec2f(cos(theta), sin(theta));

    let probe_pos = ssrc_probe_center_half(probe_id, ang_side, half_dims);
    let probe_guide = textureLoad(SsrcGuide, clamp(vec2i(floor(probe_pos)), vec2i(0), half_dims - vec2i(1)), 0);
    let tan_xy = ssrc_tan_xy(half_dims);

    return ssrc_march_interval(probe_pos, probe_guide, dir2, 3u, half_dims, tan_xy);
}

@fragment
fn fs_trace_merge(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let cascade_idx = {{CASCADE_IDX}}u;
    let half_dims = vec2i(textureDimensions(SsrcGuide));
    let t = clamp(vec2i(pos.xy), vec2i(0), half_dims - vec2i(1));
    let ang_side = 1 << (cascade_idx + 1u);
    let probe_grid = max(half_dims / vec2i(ang_side), vec2i(1));
    let probe_id = t / vec2i(ang_side);
    if probe_id.x >= probe_grid.x || probe_id.y >= probe_grid.y {
        return vec4f(0.0, 0.0, 0.0, 1.0);
    }
    let local = t % vec2i(ang_side);
    let dir_idx = local.y * ang_side + local.x;
    let num_dirs = f32(ang_side * ang_side);
    let theta = (f32(dir_idx) + 0.5) * (SSRC_TAU / num_dirs);
    let dir2 = vec2f(cos(theta), sin(theta));

    let probe_pos = ssrc_probe_center_half(probe_id, ang_side, half_dims);
    let probe_guide = textureLoad(SsrcGuide, clamp(vec2i(floor(probe_pos)), vec2i(0), half_dims - vec2i(1)), 0);
    if probe_guide.w <= 0.0 {
        return vec4f(0.0, 0.0, 0.0, 1.0);
    }
    let tan_xy = ssrc_tan_xy(half_dims);

    let local_rad = ssrc_march_interval(probe_pos, probe_guide, dir2, cascade_idx, half_dims, tan_xy);
    let upper_rad = ssrc_merge_upper(probe_pos, probe_guide, dir_idx, cascade_idx, half_dims);

    // Exact Radiance Cascades top-down merge: I_n = J_n + beta_n * I_{n+1}
    return vec4f(local_rad.rgb + local_rad.a * upper_rad.rgb, local_rad.a * upper_rad.a);
}

// ---------- Full-Resolution Bilateral Upsample & Hemisphere Integration ----------

fn ssrc_integrate_c0(uv: vec2f, full_guide: vec4f) -> vec4f {
    let half_dims = vec2i(textureDimensions(SsrcGuide));
    let c0_grid = max(half_dims / vec2i(2), vec2i(1));
    let half_pos = uv * vec2f(half_dims);
    let p0_f = half_pos * 0.5 - 0.5;
    let center_probe = vec2i(round(p0_f));

    let n_full = normalize(full_guide.xyz);
    let z_full = full_guide.w;
    let z_sigma = max(0.045 * z_full + 0.06, 1e-4);

    // Precompute cosine-weighted directional weights for the 4 c0 sectors against n_full.
    // Screen +Y points down while view +Y points up, so view-space xy is (cos, -sin).
    var dir_w = array<f32, 4>(0.25, 0.25, 0.25, 0.25);
    var dir_w_sum = 0.0;
    for (var d = 0; d < 4; d++) {
        let th = (f32(d) + 0.5) * (SSRC_TAU * 0.25);
        let d_xy = vec2f(cos(th), -sin(th));
        let w = 0.14 + 0.86 * max(dot(n_full.xy, d_xy), 0.0);
        dir_w[d] = w;
        dir_w_sum += w;
    }
    let inv_dw = 1.0 / max(dir_w_sum, 1e-5);

    var gi_sum = vec3f(0.0);
    var ao_sum = 0.0;
    var w_sum = 0.0;
    var fb_gi = vec3f(0.0);
    var fb_ao = 1.0;
    var fb_dz = 1e9;

    // 3x3 tent-weighted depth+normal bilateral filter across c0 probes eliminates
    // 4x4 probe-grid faceting while keeping object silhouettes razor-sharp.
    for (var oy = -1; oy <= 1; oy++) {
        for (var ox = -1; ox <= 1; ox++) {
            let q = clamp(center_probe + vec2i(ox, oy), vec2i(0), c0_grid - vec2i(1));
            let delta_p = abs(p0_f - vec2f(q));
            let w_sp = max(1.5 - delta_p.x, 0.0) * max(1.5 - delta_p.y, 0.0);
            if w_sp <= 1e-5 { continue; }

            let q_center = clamp(q * 2 + vec2i(1), vec2i(0), half_dims - vec2i(1));
            let q_guide = textureLoad(SsrcGuide, q_center, 0);
            if q_guide.w <= 0.0 { continue; }

            var p_rad = vec3f(0.0);
            var p_ao = 0.0;
            for (var d = 0; d < 4; d++) {
                let tx = clamp(q * 2 + vec2i(d & 1, d >> 1), vec2i(0), half_dims - vec2i(1));
                let c0 = textureLoad({{UPPER_C}}, tx, 0);
                let wd = dir_w[d] * inv_dw;
                p_rad += c0.rgb * wd;
                p_ao += c0.a * wd;
            }

            let dz = abs(q_guide.w - z_full);
            if dz < fb_dz {
                fb_dz = dz;
                fb_gi = p_rad;
                fb_ao = p_ao;
            }
            let w_depth = exp(-(dz / z_sigma) * 2.5);
            let w_norm = pow(max(dot(n_full, q_guide.xyz), 0.0), 4.0);
            let w = w_sp * w_depth * (0.05 + 0.95 * w_norm);
            gi_sum += p_rad * w;
            ao_sum += p_ao * w;
            w_sum += w;
        }
    }

    // 2.0 factor normalizes the active upper-hemisphere integral (2*pi / pi) so
    // a uniform unit-radiance white furnace reconstructs ~1.0 diffuse irradiance.
    if w_sum > 1e-5 {
        return vec4f((gi_sum / w_sum) * 2.0, clamp(ao_sum / w_sum, 0.0, 1.0));
    }
    return vec4f(fb_gi * 2.0, clamp(fb_ao, 0.0, 1.0));
}

// ---------- Resolve Entry Points for Loft's 3 Render Pipelines ----------

@fragment
fn fs_resolve_vis64(@builtin(position) pos: vec4f) -> SsrcResolveOut {
    let dims = vec2i(textureDimensions(hdr_tex));
    let limit = dims - vec2i(1);
    let px = clamp(vec2i(pos.xy), vec2i(0), limit);
    let hdr = textureLoad(hdr_tex, px, 0);
    let enabled = {{ENABLE_FN}}() > 0.5;
    let gi_only = {{GI_ONLY_FN}}() > 0.5;

    if {{AOV_MODE}}u == 1u {
        return SsrcResolveOut(hdr, vec4f(0.0, 0.0, 0.0, 1.0));
    }

    let cam = ssrc_camera_from_frame();
    let guide = ssrc_vis64_view_guide(px, limit, cam);
    if guide.w <= 0.0 {
        let out_c = select(hdr, vec4f(0.0, 0.0, 0.0, 1.0), gi_only);
        return SsrcResolveOut(out_c, vec4f(0.0, 0.0, 0.0, 1.0));
    }

    let uv = (vec2f(px) + 0.5) / vec2f(dims);
    let rc = ssrc_integrate_c0(uv, guide);
    let gi_irrad = max(rc.rgb, vec3f(0.0)) * max(f32({{GI_STRENGTH}}), 0.0);
    let ao_vis = clamp(rc.a, 0.12, 1.0);
    let gi_aov = vec4f(gi_irrad, ao_vis);

    if !enabled && !gi_only {
        return SsrcResolveOut(hdr, gi_aov);
    }
    if gi_only {
        return SsrcResolveOut(vec4f(gi_irrad, 1.0), gi_aov);
    }

    let hdr_pos = max(hdr.rgb, vec3f(0.0));
    let hot = smoothstep(1.2, 2.8, ssrc_luma(hdr_pos));
    let occ = mix(mix(1.0, ao_vis, clamp(f32({{AO_STRENGTH}}), 0.0, 1.0)), 1.0, hot);
    // Estimate matte/semi-metallic surface albedo cleanly without crushing dark iron.
    let albedo = mix(vec3f(0.30), hdr_pos / (0.35 + hdr_pos), 0.68);
    let bounce = albedo * gi_irrad * (1.0 - 0.85 * hot);
    let final_rgb = max(hdr_pos * occ + bounce, vec3f(0.0));
    return SsrcResolveOut(vec4f(final_rgb, hdr.a), gi_aov);
}

@fragment
fn fs_resolve_aaa(@builtin(position) pos: vec4f) -> SsrcResolveOut {
    let dims = vec2i(textureDimensions(AaaGuide));
    let limit = dims - vec2i(1);
    let px = clamp(vec2i(pos.xy), vec2i(0), limit);
    let hdr = textureLoad(hdr_tex, px, 0);
    let enabled = {{ENABLE_FN}}() > 0.5;
    let gi_only = {{GI_ONLY_FN}}() > 0.5;

    if !enabled && !gi_only {
        return SsrcResolveOut(hdr, vec4f(0.0, 0.0, 0.0, 1.0));
    }

    let ag = textureLoad(AaaGuide, px, 0);
    if ag.w <= 0.0 {
        let out_c = select(hdr, vec4f(0.0, 0.0, 0.0, 1.0), gi_only);
        return SsrcResolveOut(out_c, vec4f(0.0, 0.0, 0.0, 1.0));
    }

    let cam = ssrc_camera_from_frame();
    let rd = loft_ray(vec2f(px) + 0.5);
    let z_lin = max(ag.w * dot(rd, cam.fwd), 1e-4);
    let guide = vec4f(ssrc_world_to_view_dir(cam, ag.xyz), z_lin);
    let uv = (vec2f(px) + 0.5) / vec2f(dims);
    let rc = ssrc_integrate_c0(uv, guide);

    let gi_irrad = max(rc.rgb, vec3f(0.0)) * max(f32({{GI_STRENGTH}}), 0.0);
    let ao_vis = clamp(rc.a, 0.18, 1.0);
    let gi_aov = vec4f(gi_irrad, ao_vis);

    if gi_only {
        return SsrcResolveOut(vec4f(gi_irrad, 1.0), gi_aov);
    }

    let surf = textureLoad(AaaSurface, px, 0);
    let base = max(surf.rgb, vec3f(0.0));
    let rough = clamp(abs(surf.w), 0.04, 1.0);
    let metal = surf.w < 0.0;
    let f0 = select(vec3f(0.045), base, metal);

    // Physically grounded diffuse + glossy indirect bounce (rain-wet basalt & bronze catch warm bounce).
    let diff_bounce = select(base * (1.0 - f0), vec3f(0.0), metal) * gi_irrad;
    let spec_bounce = f0 * gi_irrad * (0.25 + 0.65 * (1.0 - rough));
    // Gentle distance fog transmittance preserves distant night atmosphere.
    let fog_trans = exp(-0.014 * max(z_lin - 4.0, 0.0));

    let hdr_pos = max(hdr.rgb, vec3f(0.0));
    let hot = smoothstep(1.5, 4.0, ssrc_luma(hdr_pos));
    let occ = mix(mix(1.0, ao_vis, clamp(f32({{AO_STRENGTH}}), 0.0, 1.0)), 1.0, hot);
    let final_rgb = max(hdr_pos * occ + (diff_bounce + spec_bounce) * fog_trans * (1.0 - 0.85 * hot), vec3f(0.0));
    return SsrcResolveOut(vec4f(final_rgb, hdr.a), gi_aov);
}

@fragment
fn fs_resolve_depth(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let dims = vec2i(textureDimensions({{COLOR_TEX}}));
    let px = clamp(vec2i(pos.xy), vec2i(0), dims - vec2i(1));
    let src = textureLoad({{COLOR_TEX}}, px, 0);
    let enabled = {{ENABLE_FN}}() > 0.5;
    let gi_only = {{GI_ONLY_FN}}() > 0.5;

    if !enabled && !gi_only {
        return src;
    }

    let tan_xy = ssrc_tan_xy(dims);
    let guide = ssrc_depth_view_guide(px, dims, 1, tan_xy);
    if guide.w <= 0.0 {
        return select(src, vec4f(0.0, 0.0, 0.0, 1.0), gi_only);
    }

    let uv = (vec2f(px) + 0.5) / vec2f(dims);
    let rc = ssrc_integrate_c0(uv, guide);
    let gi_irrad = max(rc.rgb, vec3f(0.0)) * max(f32({{GI_STRENGTH}}), 0.0);
    let ao_vis = clamp(rc.a, 0.16, 1.0);

    if gi_only {
        return vec4f(gi_irrad, 1.0);
    }

    let src_pos = max(src.rgb, vec3f(0.0));
    // Protect bright glazed vault / stained glass panes from AO darkening or bounce washout.
    let hot = smoothstep(1.15, 2.6, ssrc_luma(src_pos));
    let occ = mix(mix(1.0, ao_vis, clamp(f32({{AO_STRENGTH}}), 0.0, 1.0)), 1.0, hot);
    let albedo = mix(vec3f(0.28), src_pos / (0.45 + src_pos), 0.65);
    let bounce = albedo * gi_irrad * (1.0 - 0.80 * hot);
    return vec4f(max(src_pos * occ + bounce, vec3f(0.0)), src.a);
}

@fragment
fn fs_blit(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let dims = vec2i(textureDimensions(SsrcOut));
    let px = clamp(vec2i(pos.xy), vec2i(0), dims - vec2i(1));
    return textureLoad(SsrcOut, px, 0);
}
