// SPDX-License-Identifier: Apache-2.0
//@import "../materials/aniso_footprint.wgsl"
// GNM world mm, +X subject left, +Y up, +Z anterior. Screen Y runs down.
// Pass the same camera to geometry, groom and shading. For skin, use
// plens_world_fp_mm(cam, p, n)[0] and [1] as the two columns of the chart footprint.

const PLENS_FOCAL_MM: f32 = 85.0;
const PLENS_SENSOR_W_MM: f32 = 36.0;
const PLENS_SENSOR_H_MM: f32 = 24.0;
const PLENS_NEAR_MM: f32 = 200.0;
const PLENS_FAR_MM: f32 = 3000.0;
const PLENS_PI: f32 = 3.141592653589793;
const PLENS_HALF_PI: f32 = 0.5 * PLENS_PI;

struct PLENS_Camera {
    eye_mm: vec3f,
    target_mm: vec3f,
    right: vec3f,
    up: vec3f,
    forward: vec3f,
    tan_half_fov_y: f32,
    aspect: f32,
    near_mm: f32,
    far_mm: f32,
    pixel_scale_at_1mm: f32,
}

// xyz is the pivot, w is the eye-to-pivot distance, independent of angle.
fn plens_framing_mm(closeup_id: u32) -> vec4f {
    switch closeup_id {
        case 1u: { return vec4f(31.5, 302.5, 112.0, 420.0); } // left eye
        case 2u: { return vec4f(0.0, 345.0, 114.0, 550.0); }  // hairline
        case 3u: { return vec4f(0.0, 232.0, 128.0, 480.0); }  // oral
        case 4u: { return vec4f(38.0, 275.0, 113.0, 385.0); } // malar skin
        default: { return vec4f(0.0, 278.0, 68.0, 1500.0); }  // portrait
    }
}

fn plens_turntable_deg(angle_id: u32) -> vec2f {
    switch angle_id {
        case 1u: { return vec2f(22.0, -2.0); }   // three-quarter
        case 2u: { return vec2f(82.0, 0.0); }    // profile
        case 3u: { return vec2f(-28.0, -14.0); } // low rim
        case 4u: { return vec2f(0.0, 25.0); }    // high (+25 deg)
        case 5u: { return vec2f(0.0, -25.0); }   // low-nostril (-25 deg)
        default: { return vec2f(0.0); }          // front
    }
}

fn plens_direction(angles_deg: vec2f) -> vec3f {
    let a = radians(angles_deg);
    return normalize(vec3f(sin(a.x) * cos(a.y), sin(a.y), cos(a.x) * cos(a.y)));
}

// The same construction accepts a measured pivot and a different dolly distance.
fn plens_camera_at(target_mm: vec3f, dist_mm: f32, focal_mm: f32,
                   angles_deg: vec2f, viewport_px: vec2f) -> PLENS_Camera {
    let size = max(viewport_px, vec2f(1.0));
    // The ABI quotes 16.0736 deg. Preserve the sensor and focal dimensions,
    // which give 2 atan(12/85) = 16.07142 deg for the portrait lens.
    let tan_y = 0.5 * PLENS_SENSOR_H_MM / clamp(focal_mm, 24.0, 200.0);
    let forward = -plens_direction(angles_deg);
    let yaw = radians(angles_deg.x);
    let right = normalize(vec3f(cos(yaw), 0.0, -sin(yaw)));
    let up = cross(right, forward);
    return PLENS_Camera(target_mm - dist_mm * forward, target_mm, right, up, forward,
        tan_y, size.x / size.y, PLENS_NEAR_MM, PLENS_FAR_MM, 2.0 * tan_y / size.y);
}

fn plens_build_camera(angle_id: u32, closeup_id: u32, yaw_offset_deg: f32,
                      viewport_px: vec2f) -> PLENS_Camera {
    let shot = plens_framing_mm(closeup_id);
    let angles = plens_turntable_deg(angle_id) + vec2f(yaw_offset_deg, 0.0);
    return plens_camera_at(shot.xyz, shot.w, PLENS_FOCAL_MM, angles, viewport_px);
}

// Keep clip Z affine and W equal to forward depth for perspective interpolation.
fn plens_project_clip(cam: PLENS_Camera, p_mm: vec3f) -> vec4f {
    let q = p_mm - cam.eye_mm;
    let z = dot(q, cam.forward);
    let xy = vec2f(dot(q, cam.right) / cam.aspect, dot(q, cam.up)) / cam.tan_half_fov_y;
    let clip_z = (z - cam.near_mm) * cam.far_mm / (cam.far_mm - cam.near_mm);
    return vec4f(xy, clip_z, z);
}

fn plens_linear_depth_mm(cam: PLENS_Camera, z_ndc: f32) -> f32 {
    return cam.near_mm * cam.far_mm / (cam.far_mm - saturate(z_ndc) * (cam.far_mm - cam.near_mm));
}

fn plens_view_dir(cam: PLENS_Camera, p_mm: vec3f) -> vec3f {
    return normalize(cam.eye_mm - p_mm);
}

// Pixel center in viewport coordinates, e.g. the fragment position's xy.
fn plens_pixel_ray(cam: PLENS_Camera, px_xy: vec2f, view_size: vec2f) -> vec3f {
    let ndc = 2.0 * px_xy / max(view_size, vec2f(1.0)) - vec2f(1.0);
    return normalize(cam.forward + cam.tan_half_fov_y *
        (ndc.x * cam.aspect * cam.right - ndc.y * cam.up));
}

fn plens_world_fp_mm(cam: PLENS_Camera, p_mm: vec3f, n_geo: vec3f) -> mat2x3f {
    // The shared ray-plane solver only uses 2*tan_y/height. Supply the
    // precomputed pitch over one pixel, preserving its tangent clamp at grazing.
    let fp = aniso_world_fp(cam.eye_mm, cam.forward, cam.right, cam.up,
        0.5 * cam.pixel_scale_at_1mm, cam.near_mm, vec2f(1.0), p_mm, n_geo);
    // The solver is homogeneous in world units. These columns are already mm.
    return mat2x3f(fp.dx_m, fp.dy_m);
}

// Mean of the two variances of a uniform one-pixel box in the tangent plane.
fn plens_fp_box_var_mm2(fp: mat2x3f) -> f32 {
    return (dot(fp[0], fp[0]) + dot(fp[1], fp[1])) / 24.0;
}

// Gaussian slope amplitude retained after box filtering the two pixel axes.
fn plens_band_resolve(sigma_mm: f32, sp_mm2: f32) -> f32 {
    let s2 = sigma_mm * sigma_mm;
    let r = s2 / max(s2 + max(sp_mm2, 0.0), 1e-12);
    return r * sqrt(r);
}

// Full sensor UV. For a square center crop, compress U about 0.5 by 24/36.
// Irradiance of a circular pupil divided by its on-axis value. Rationalizing
// the disk integral avoids cancellation as the pupil closes (cos^4 limit).
fn plens_vignette(uv01: vec2f, f_stop: f32) -> f32 {
    let p = (uv01 - vec2f(0.5)) * vec2f(PLENS_SENSOR_W_MM, PLENS_SENSOR_H_MM) / PLENS_FOCAL_MM;
    let a = 0.5 / max(f_stop, 0.5);
    let x = 1.0 + dot(p, p) - a * a;
    let b = sqrt(x * x + 4.0 * a * a);
    return saturate(2.0 * (1.0 + a * a) / (b * (b + x)));
}

// Stationary HEYKEL emitters. Both skin and eye reflections use the same spans.
// For ltc_softbox_two_zone pass LTC_Rect(sb.center_mm - p_mm, sb.u_half_mm, sb.v_half_mm).
// The LTC rim integrator already accounts for the exact core overlap.
const PLENS_SOFTBOX_CORE_FRAC: f32 = 0.55;
const PLENS_SOFTBOX_OUTER_W: f32 = 0.65;

struct PLENS_Softbox {
    center_mm: vec3f,
    u_half_mm: vec3f,
    v_half_mm: vec3f,
    normal: vec3f, // emission direction, opposite cross(u,v)
    radiance: vec3f,
    area_mm2: f32,
    core_frac: f32,
    outer_weight: f32,
    flag_mm: f32,
    dist_mm: f32,
}

struct PLENS_StudioRig {
    key: PLENS_Softbox,
    fill: PLENS_Softbox,
    rim: PLENS_Softbox,
    ambient_bot: vec3f,
    ambient_top: vec3f,
}

// Frontal E/L in steradians. Swapping width and height exchanges the two terms.
fn plens_rect_form_factor(w_mm: f32, h_mm: f32, d_mm: f32) -> f32 {
    let xy = vec2f(w_mm, h_mm) * (0.5 / d_mm);
    let inv = inverseSqrt(vec2f(1.0) + xy * xy);
    let terms = (xy * inv) * atan(xy.yx * inv);
    return 2.0 * (terms.x + terms.y);
}

fn plens_nested_form_factor(w_mm: f32, h_mm: f32, d_mm: f32) -> f32 {
    let k = PLENS_SOFTBOX_CORE_FRAC;
    return mix(plens_rect_form_factor(k * w_mm, k * h_mm, d_mm),
               plens_rect_form_factor(w_mm, h_mm, d_mm), PLENS_SOFTBOX_OUTER_W);
}

fn plens_make_softbox(head_center_mm: vec3f, az_deg: f32, el_deg: f32, dist_mm: f32,
                      width_mm: f32, height_mm: f32, e_over_pi: f32, tint_rgb: vec3f,
                      roll_rad: f32, flag_mm: f32) -> PLENS_Softbox {
    let dir = plens_direction(vec2f(az_deg, el_deg));
    let az = radians(az_deg);
    let right = normalize(vec3f(cos(az), 0.0, -sin(az)));
    let up = cross(dir, right);
    // A quarter turn must exchange axes exactly, including at the core boundary.
    var cs = vec2f(cos(roll_rad), sin(roll_rad));
    if (roll_rad == PLENS_HALF_PI) { cs = vec2f(0.0, 1.0); }
    let u = (cs.x * right + cs.y * up) * (0.5 * width_mm);
    let v = (cs.x * up - cs.y * right) * (0.5 * height_mm);
    let flux = plens_nested_form_factor(width_mm, height_mm, dist_mm);
    let radiance = tint_rgb * (PLENS_PI * e_over_pi / max(flux, 1e-8));
    return PLENS_Softbox(head_center_mm + dist_mm * dir, u, v, -dir, radiance,
        width_mm * height_mm, PLENS_SOFTBOX_CORE_FRAC, PLENS_SOFTBOX_OUTER_W, flag_mm, dist_mm);
}

struct PLENS_SoftboxQuads {
    outer_a: vec3f, outer_b: vec3f, outer_c: vec3f, outer_d: vec3f,
    core_a: vec3f, core_b: vec3f, core_c: vec3f, core_d: vec3f,
}

fn plens_softbox_quads(sb: PLENS_Softbox) -> PLENS_SoftboxQuads {
    let c = sb.center_mm;
    let u = sb.u_half_mm;
    let v = sb.v_half_mm;
    let a = u * sb.core_frac;
    let b = v * sb.core_frac;
    return PLENS_SoftboxQuads(c-u-v, c+u-v, c+u+v, c-u+v, c-a-b, c+a-b, c+a+b, c-a+b);
}

// Reflect -V about the corneal normal to obtain rd. Returns local U,V in
// [-1,1], distance in mm and the radiance multiplier (zero for a miss).
fn plens_softbox_ray_hit(sb: PLENS_Softbox, ro_mm: vec3f, rd: vec3f) -> vec4f {
    let denom = dot(rd, sb.normal);
    if (denom >= -1e-6) { return vec4f(0.0, 0.0, -1.0, 0.0); }
    let to_center = sb.center_mm - ro_mm;
    let t = dot(to_center, sb.normal) / denom;
    if (t <= 0.0) { return vec4f(0.0, 0.0, -1.0, 0.0); }
    let q = t * rd - to_center;
    let u = dot(q, sb.u_half_mm) / dot(sb.u_half_mm, sb.u_half_mm);
    let v = dot(q, sb.v_half_mm) / dot(sb.v_half_mm, sb.v_half_mm);
    let r = max(abs(u), abs(v));
    let weight = select(sb.outer_weight, 1.0, r <= sb.core_frac);
    return vec4f(u, v, t, select(0.0, weight, r <= 1.0));
}

// Keep the anchor fixed across shots. Only the key rolls for the parity pair.
fn plens_make_studio_rig(head_center_mm: vec3f, rig_id: u32, key_roll_rad: f32) -> PLENS_StudioRig {
    let c = head_center_mm;
    switch rig_id {
        case 1u: { // Raking light
            return PLENS_StudioRig(
                plens_make_softbox(c, -75, 22, 1300, 950, 2100, 1.08, vec3f(1.03,0.96,0.88), key_roll_rad, 0),
                plens_make_softbox(c, 82, 12, 1750, 3400, 2200, 0.085, vec3f(0.84,0.96,1.12), 0, 0),
                plens_make_softbox(c, 125, 28, 1350, 300, 1450, 0.20, vec3f(1.04,0.95,0.86), 0, 52),
                vec3f(0.018,0.018,0.022), vec3f(0.036,0.044,0.058));
        }
        case 2u: { // Overcast
            return PLENS_StudioRig(
                plens_make_softbox(c, -28, 52, 1450, 2200, 2400, 0.82, vec3f(0.99,0.99,1.01), key_roll_rad, 0),
                plens_make_softbox(c, 68, 30, 1650, 3800, 2600, 0.28, vec3f(0.94,0.98,1.04), 0, 0),
                plens_make_softbox(c, 140, 36, 1500, 600, 1600, 0.12, vec3f(0.96,0.99,1.04), 0, 30),
                vec3f(0.065,0.066,0.070), vec3f(0.115,0.128,0.148));
        }
        default: { // HEYKEL
            return PLENS_StudioRig(
                plens_make_softbox(c, -44, 43, 1300, 1250, 2100, 1.0, vec3f(1.015,0.988,0.960), key_roll_rad, 0),
                plens_make_softbox(c, 87, 15, 1700, 3600, 2400, 0.13, vec3f(0.920,0.975,1.055), 0, 0),
                plens_make_softbox(c, 129, 27, 1400, 300, 1400, 0.14, vec3f(1.028,0.982,0.935), 0, 52),
                vec3f(0.032,0.028,0.026), vec3f(0.048,0.056,0.068));
        }
    }
}
