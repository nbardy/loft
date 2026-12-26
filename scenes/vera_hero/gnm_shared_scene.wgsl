// Shared camera, lighting rigs, shadow projections, exact linear depth decode,
// and pixel-resolution analytical Orc scar curve.
// Single source of truth imported by gnm_face_unified.wgsl, gnm_hair_solid.wgsl,
// and gnm_unified_post.wgsl (fixes Review Items #6, #11, #17, #27).

const PI: f32 = 3.14159265359;
const TAU: f32 = 6.28318530718;
const INV_PI: f32 = 0.31830988618;
const UP: vec3f = vec3f(0.0, 1.0, 0.0);
const CAM_DIST: f32 = 95.0;
const Z_NEAR: f32 = 25.0;
const Z_FAR: f32 = 220.0;

fn unit3(v: vec3f) -> vec3f {
    return v * inverseSqrt(max(dot(v, v), 1e-12));
}

struct RigLights {
    key_dir: vec3f, key_col: vec3f,
    fill_dir: vec3f, fill_col: vec3f,
    rim_dir: vec3f, rim_col: vec3f,
    dome_bot: vec3f, dome_top: vec3f,
}

fn get_rig_lights(rig_id: u32) -> RigLights {
    if rig_id == 1u {
        // Rig 1: Raking 75 deg dramatic side light
        return RigLights(
            unit3(vec3f(-0.92, 0.30, 0.24)), vec3f(3.35, 3.00, 2.62),
            unit3(vec3f(0.84, 0.12, 0.52)),  vec3f(0.42, 0.54, 0.72),
            unit3(vec3f(0.55, 0.42, -0.72)), vec3f(2.40, 1.98, 1.56),
            vec3f(0.055, 0.055, 0.062),      vec3f(0.105, 0.125, 0.160),
        );
    } else if rig_id == 2u {
        // Rig 2: Soft overcast daylight
        return RigLights(
            unit3(vec3f(-0.36, 0.72, 0.59)), vec3f(2.15, 2.10, 2.02),
            unit3(vec3f(0.62, 0.44, 0.65)),  vec3f(0.95, 1.04, 1.18),
            unit3(vec3f(0.18, 0.55, -0.82)), vec3f(1.35, 1.38, 1.45),
            vec3f(0.18, 0.18, 0.19),         vec3f(0.32, 0.36, 0.42),
        );
    }
    // Rig 0: Balanced Studio Softbox Portrait
    return RigLights(
        unit3(vec3f(-0.56, 0.46, 0.69)), vec3f(2.95, 2.66, 2.34),
        unit3(vec3f(0.76, 0.18, 0.62)),  vec3f(0.72, 0.88, 1.12),
        unit3(vec3f(0.44, 0.36, -0.82)), vec3f(2.65, 2.20, 1.72),
        vec3f(0.095, 0.090, 0.088),      vec3f(0.165, 0.195, 0.245),
    );
}

fn camera_eye(l0: vec4f, l1: vec4f) -> vec3f {
    let yaw = l0.x;
    let pitch = l1.x;
    let aim = vec3f(l1.y, l0.y, l1.z);
    let cp = cos(pitch);
    return aim + vec3f(sin(yaw) * cp, sin(pitch), cos(yaw) * cp) * CAM_DIST;
}

// Perspective projection with EXACT LINEAR NDC DEPTH z_ndc = (z - Z_NEAR) / (Z_FAR - Z_NEAR).
fn project_pt(p: vec3f, l0: vec4f, l1: vec4f, size_xy: vec2u) -> vec4f {
    let aim = vec3f(l1.y, l0.y, l1.z);
    let eye = camera_eye(l0, l1);
    let f = unit3(aim - eye);
    let r = unit3(cross(f, UP));
    let u = cross(r, f);
    let q = p - eye;
    let z = dot(q, f);
    let asp = f32(size_xy.x) / max(f32(size_xy.y), 1.0);
    let h = max(l0.z, 1.0);
    let w = h * asp;
    let x = dot(q, r) * CAM_DIST / w;
    let y = dot(q, u) * CAM_DIST / h;
    let ndc_z = clamp((z - Z_NEAR) / (Z_FAR - Z_NEAR), 0.0, 1.0);
    return vec4f(x, y, ndc_z * z, z);
}

// Exact inverse of project_pt's linear depth (Review Item #11: fixes 4.5-21 mm SSS bleed!).
fn linear_depth_mm(z_ndc: f32) -> f32 {
    return 10.0 * (Z_NEAR + z_ndc * (Z_FAR - Z_NEAR));
}

// Orthographic shadow clip for any directional light (key -> Light/HairLight, rim -> RimLight).
fn light_clip_dir(p: vec3f, light_dir: vec3f) -> vec4f {
    let f = -light_dir;
    let r = unit3(cross(f, UP));
    let u = cross(r, f);
    let q = p - vec3f(0.0, 27.5, 4.0);
    return vec4f(dot(q, r) / 26.0, dot(q, u) / 26.0, 0.5 + dot(q, f) / 68.0, 1.0);
}

fn seg_dist_2d(p: vec2f, a: vec2f, b: vec2f) -> vec2f {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    return vec2f(length(p - (a + ab * t)), t);
}

// Analytical per-pixel Orc battle scar (Review Item #17: exact match with build_grooms_v2.py!).
// Returns vec2f(scar_core, scar_rim) on front-left face (+x).
fn orc_scar_eval(q_cm: vec3f) -> vec2f {
    let front = smoothstep(5.8, 7.6, q_cm.z);
    if front <= 0.001 || q_cm.x < 1.2 {
        return vec2f(0.0, 0.0);
    }
    // Slight organic jaggedness along the slash path
    let jag = 0.075 * sin(q_cm.y * 4.3 + q_cm.x * 2.7) + 0.045 * cos(q_cm.y * 9.1 - q_cm.x * 5.2);
    let p = q_cm.xy + vec2f(jag, -jag * 0.55);

    // Primary cheek slash: (+5.9, 29.0) -> (+4.1, 26.2) -> (+2.5, 23.7)
    let s1 = seg_dist_2d(p, vec2f(5.9, 29.0), vec2f(4.1, 26.2));
    let s2 = seg_dist_2d(p, vec2f(4.1, 26.2), vec2f(2.5, 23.7));
    let d_cheek = min(s1.x, s2.x);
    let t_cheek = select(0.5 + 0.5 * s2.y, 0.5 * s1.y, s1.x <= s2.x);
    // Taper smoothly at both ends of slash
    let w_cheek = 0.24 * (0.28 + 0.72 * sin(clamp(t_cheek, 0.0, 1.0) * PI));
    let core_c = exp(-pow(d_cheek / max(w_cheek, 0.04), 2.2));
    let rim_c = exp(-pow((d_cheek - w_cheek * 1.35) / max(w_cheek * 0.78, 0.05), 2.0)) * (1.0 - core_c * 0.85);

    // Secondary brow slash: (+2.7, 33.4) -> (+3.5, 31.1)
    let sb = seg_dist_2d(p, vec2f(2.7, 33.4), vec2f(3.5, 31.1));
    let w_brow = 0.19 * (0.30 + 0.70 * sin(clamp(sb.y, 0.0, 1.0) * PI));
    let core_b = exp(-pow(sb.x / max(w_brow, 0.04), 2.2)) * smoothstep(7.8, 9.4, q_cm.z);
    let rim_b = exp(-pow((sb.x - w_brow * 1.35) / max(w_brow * 0.78, 0.05), 2.0)) * (1.0 - core_b * 0.85) * smoothstep(7.8, 9.4, q_cm.z);

    let core = clamp(max(core_c, core_b) * front, 0.0, 1.0);
    let rim = clamp(max(rim_c, rim_b) * front, 0.0, 1.0);
    return vec2f(core, rim);
}
