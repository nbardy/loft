// Real Scene-SDF Acoustic Adapter: Emerge 01 Volcanic Caldera (+Y up, SI metres).
// Links scenes/monolith_golem/caldera.loft::{caldera_relief, caldera_lava_height}
// via FramePass holes C_RELIEF and C_LAVA_H, plus stdlib/noise/value3.wgsl
// (providing grain3) via SCENE_DEPS.
//
// Recommended FDTD Domain (Blueprint #13, <= 1.0M cells, S < 1/sqrt(3)):
//   Full  : 100x72x108 (778k cells / 28.0 MB), dx = 0.11 m @ 6 kHz (1:8), S = 0.520, f_x = 480 Hz
//   Light :  92x68x100 (625k cells / 22.5 MB), dx = 0.12 m @ 6 kHz (1:8), S = 0.476, f_x = 450 Hz
//   Origin: Grid[5].xyz = (0.0, 2.0, -2.5), wall_sigma_hard = Grid[7].x = 58.0

const CALDERA_CRATER_XZ: vec2f = vec2f(0.0, -4.60);

fn caldera_ac_fbm3(p: vec3f) -> f32 {
    var q = p;
    var s = 0.0;
    var a = 0.52;
    for (var i = 0u; i < 4u; i += 1u) {
        s += a * grain3(q);
        q = mat3x3f(0.80, 0.60, 0.0, -0.60, 0.80, 0.0, 0.0, 0.0, 1.0) * (q * 2.04)
            + vec3f(3.7, -5.1, 2.3);
        a *= 0.50;
    }
    return s;
}

fn caldera_ac_ridged3(p: vec3f) -> f32 {
    var q = p;
    var s = 0.0;
    var a = 0.55;
    var w = 1.0;
    for (var i = 0u; i < 4u; i += 1u) {
        let n = 1.0 - abs(2.0 * grain3(q) - 1.0);
        let r = n * n * w;
        s += a * r;
        w = clamp(r * 1.8, 0.15, 1.0);
        q = mat3x3f(0.80, 0.0, 0.60, 0.0, 1.0, 0.0, -0.60, 0.0, 0.80) * (q * 2.12)
            + vec3f(-2.9, 4.3, 1.7);
        a *= 0.48;
    }
    return s;
}

fn caldera_ac_duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn caldera_ac_surface_height(xz: vec2f, t_sec: f32) -> f32 {
    let q = vec3f(xz.x, 2.7, xz.y);
    let f_n = caldera_ac_fbm3(q * 0.16);
    let hills = caldera_ac_fbm3(q * 0.048 + vec3f(3.4, 1.2, -2.1));
    let ridge = caldera_ac_ridged3(q * 0.135);
    let crag = caldera_ac_ridged3(q * 0.34 + vec3f(1.8 * f_n, 0.0, -1.6 * f_n));
    let th = {{C_RELIEF}}(xz.x, xz.y, f_n, hills, ridge, crag, 0.0);
    let d = xz - CALDERA_CRATER_XZ;
    let r = sqrt(dot(d, d) + 1e-6);
    if r < 2.65 {
        let swell = grain3(vec3f(d * 1.3 + vec2f(0.18 * t_sec, -0.15 * t_sec), 1.7));
        let lh = {{C_LAVA_H}}(xz.x, xz.y, t_sec, swell);
        return max(th, lh);
    }
    return th;
}

// Contract for sdf_voxelizer.wgsl & occlusion_raymarch.wgsl:
//   p0 = t_sec (lava heave time), p1 = vent_scale (<= 0.1 defaults to 1.0)
//   returns vec2f(air_sdf_m [< 0 air, >= 0 solid], hardness [1.0 = basalt])
fn scene_air(world: vec3f, p0: f32, p1: f32) -> vec2f {
    let vent_scale = select(1.0, clamp(p1, 0.4, 1.8), p1 > 0.1);
    let h_surf = caldera_ac_surface_height(world.xz, p0);
    // Conservative slope factor (~0.72) preserves exact zero surface while keeping
    // signed clearance safe for Fresnel occlusion & ER raymarching.
    let terrain_air = (h_surf - world.y) * 0.72;
    // Carved subsurface magma conduit throat (r < 2.2 m at CRATER_XZ, y in [-3.0, 0.24])
    // so gas-slug shocks diffract physically over the actual rendered rim, grab shelf
    // (y = 0.85 m), flanking spires (2.6..4.8 m), and foreground slam deck (y = 0.0 m).
    let conduit = caldera_ac_duct(
        world,
        vec3f(CALDERA_CRATER_XZ.x, -3.0, CALDERA_CRATER_XZ.y),
        vec3f(CALDERA_CRATER_XZ.x, 0.24, CALDERA_CRATER_XZ.y),
        1.35 * vent_scale,
        2.15 * vent_scale,
    );
    return vec2f(min(terrain_air, conduit), 1.0);
}

// Unified solid-clearance helper for occlusion_raymarch.wgsl (> 0 air, <= 0 solid).
fn scene_solid_sdf(world: vec3f, t_sec: f32) -> f32 {
    return -scene_air(world, t_sec, 1.0).x;
}
