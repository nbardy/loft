// Footprint and slope filters from Astra's Loft LOD study. Widths are full
// pitches, in the same units as feature widths. Gains use cycles per pixel.
fn bl_footprint_width(initial_width: f32, depth: f32, spread: f32) -> f32 {
    return initial_width + depth * spread;
}

// One pixel differential on the same tangent plane. Requires a transverse hit.
fn bl_plane_column(origin_delta: vec3f, direction_delta: vec3f, hit_t: f32,
                   ray_dir: vec3f, geometric_normal: vec3f) -> vec3f {
    let incident = origin_delta + hit_t * direction_delta;
    return incident - ray_dir * (dot(geometric_normal, incident) / dot(geometric_normal, ray_dir));
}

// Isotropic GGX width fit. Slope variance is the trace of tangent covariance.
fn bl_fold_roughness(roughness: f32, slope_var_trace: f32, strength: f32) -> f32 {
    if strength <= 0.0 || slope_var_trace <= 0.0 { return roughness; }
    let alpha = roughness * roughness;
    return sqrt(sqrt(alpha * alpha + 0.5 * slope_var_trace * saturate(strength)));
}

// Symmetric squared width matrix (xx, xy, yy) in an orthonormal tangent frame.
// Returns major alpha, minor alpha and major-axis rotation in radians.
fn bl_ggx_axes(width_matrix: vec3f) -> vec3f {
    let mid = 0.5 * (width_matrix.x + width_matrix.z);
    let half_diff = 0.5 * (width_matrix.x - width_matrix.z);
    let radius = length(vec2f(half_diff, width_matrix.y));
    var angle = 0.0;
    if radius > 0.0 {
        angle = 0.5 * atan2(width_matrix.y, half_diff);
    }
    return vec3f(sqrt(max(0.0, mid + radius)), sqrt(max(0.0, mid - radius)), angle);
}

// The retained chart residual has keep^2 times its original variance.
fn bl_chart_keep(pixel_width: f32, feature_width: f32) -> f32 {
    return 1.0 - smoothstep(0.5, 1.0, pixel_width / feature_width);
}

// Gaussian wave response with the second moment of a unit square pixel.
// The two components are dot(frequency, chart_dx) and dot(frequency, chart_dy).
fn bl_wave_gain(cycles: vec2f, strength: f32) -> f32 {
    if strength <= 0.0 { return 1.0; }
    let gain = exp(-1.644934067 * dot(cycles, cycles));
    return mix(1.0, gain, saturate(strength));
}

// Retain octaves through Nyquist, then fade to zero at one cycle per pixel.
fn bl_octave_weight(frequency: f32, pixel_width: f32, strength: f32) -> f32 {
    if strength <= 0.0 || frequency * pixel_width <= 0.5 { return 1.0; }
    let weight = saturate(1.0 - log2(2.0 * frequency * pixel_width));
    return mix(1.0, weight, saturate(strength));
}

// Widen a shading bevel to at least the footprint radius at full strength.
fn bl_sdf_bevel_lod(bevel: f32, pixel_width: f32, strength: f32) -> f32 {
    if strength <= 0.0 || bevel >= 0.5 * pixel_width { return bevel; }
    return mix(bevel, 0.5 * pixel_width, saturate(strength));
}

struct BlCanopySurface { normal: vec3f, albedo: vec3f, roughness: f32 }
alias loft_type_BlCanopySurface = BlCanopySurface;

// Approximate one-lobe endpoint for a surface-like population. Supply the
// colony's linear RGB mean, outward support normal and authored slope variance.
fn bl_canopy_converge(surface: BlCanopySurface, colony_normal: vec3f, colony_rgb: vec3f,
                      slope_var_trace: f32, keep: f32, strength: f32) -> BlCanopySurface {
    if strength <= 0.0 || keep >= 1.0 { return surface; }
    let fade = saturate(strength) * (1.0 - saturate(keep));
    let retained = 1.0 - fade;
    let blended = mix(surface.normal, colony_normal, fade);
    var normal = colony_normal;
    if dot(blended, blended) > 1e-8 {
        normal = normalize(blended);
    }
    return BlCanopySurface(normal, mix(surface.albedo, colony_rgb, fade),
        bl_fold_roughness(surface.roughness, slope_var_trace, 1.0 - retained * retained));
}
