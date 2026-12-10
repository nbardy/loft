// Metres, x lateral, y superior, +z anterior. Keep the sampled lumen
// sections in sync with audio_loft_3d.rs.
// Poses 0..6: 0=/a/, 1=/i/, 2=/o/, 3=/e/, 4=/u/, 5=/m/ (lips sealed), 6=/n/ (alveolar seal).
const HUMAN_RADII = array<array<f32, 9>, 7>(
    array(0.0065, 0.0075, 0.009, 0.008, 0.010, 0.018, 0.024, 0.024, 0.024),
    array(0.0065, 0.0110, 0.019, 0.020, 0.017, 0.011, 0.0065, 0.007, 0.012),
    array(0.0065, 0.0100, 0.014, 0.012, 0.009, 0.013, 0.019, 0.015, 0.010),
    array(0.0065, 0.0105, 0.017, 0.018, 0.015, 0.010, 0.0085, 0.011, 0.016),
    array(0.0065, 0.0110, 0.016, 0.012, 0.009, 0.012, 0.0185, 0.014, 0.0090),
    array(0.0065, 0.0120, 0.017, 0.018, 0.017, 0.016, 0.0150, 0.009, 0.000),
    array(0.0065, 0.0120, 0.017, 0.018, 0.016, 0.014, 0.0000, 0.010, 0.014),
);
const HUMAN_LIPS_Z = array<f32, 7>(0.078, 0.067, 0.096, 0.071, 0.104, 0.092, 0.076);
const HUMAN_TONGUE = array<f32, 7>(-0.008, 0.008, -0.002, 0.006, -0.004, 0.000, 0.006);

fn duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn ellipsoid(p: vec3f, center: vec3f, radii: vec3f) -> f32 {
    return (length((p - center) / radii) - 1.0) * min(radii.x, min(radii.y, radii.z));
}

fn scene_air(p: vec3f, vowel_pose: f32, nasal_open: f32) -> vec2f {
    let head = ellipsoid(p, vec3f(0, 0.030, -0.020), vec3f(0.088, 0.112, 0.108));
    let neck = ellipsoid(p, vec3f(0, -0.075, -0.080), vec3f(0.062, 0.072, 0.064));
    let trachea = max(duct(p, vec3f(0, -0.115, -0.095), vec3f(0, -0.055, -0.085), 0.012, 0.013), p.y + 0.055);
    let tracheal_shell = max(duct(p, vec3f(0, -0.115, -0.095), vec3f(0, -0.055, -0.085), 0.026, 0.027), p.y + 0.044);
    let vowel = clamp(vowel_pose, 0.0, 6.0);
    let low = min(u32(vowel), 5u);
    let w = vowel - f32(low);
    let lip_z = mix(HUMAN_LIPS_Z[low], HUMAN_LIPS_Z[low + 1u], w);
    let glottis_z = -0.090;
    let u = clamp((p.z - glottis_z) / (lip_z - glottis_z), 0.0, 1.0);
    let section = u32(8.0 * u);
    let next = min(section + 1u, 8u);
    let frac = 8.0 * u - f32(section);
    let radius = mix(
        mix(HUMAN_RADII[low][section], HUMAN_RADII[low][next], frac),
        mix(HUMAN_RADII[low + 1u][section], HUMAN_RADII[low + 1u][next], frac), w,
    );
    let velum = clamp(u / 0.43, 0.0, 1.0);
    let tongue = mix(HUMAN_TONGUE[low], HUMAN_TONGUE[low + 1u], w);
    let v = 2.0 * u - 1.0;
    let y = mix(-0.022, 0.018, velum) + tongue * (1.0 - v * v);
    let aspect = 1.0 + 0.23 * u;
    let lumen = length(vec2f(p.x / aspect, (p.y - y) * aspect)) - radius;
    let tract = max(lumen, max(glottis_z - p.z, p.z - lip_z));

    let side = vec3f(abs(p.x), p.yz);
    let nr = mix(0.002, 0.010, clamp(nasal_open, 0.0, 1.0));
    let nasal = duct(side, vec3f(0.008, 0.013, -0.028), vec3f(0.012, 0.051, 0.049), nr, nr * 1.1);
    let nostril = duct(side, vec3f(0.012, 0.051, 0.049), vec3f(0.013, 0.036, 0.104), nr, 0.007);
    let nasal_air = max(min(nasal, nostril), (0.05 - nasal_open) * 0.08);
    let lip_r = mix(HUMAN_RADII[low][8], HUMAN_RADII[low + 1u][8], w) * 1.23 + 0.010;
    let lip_shell = duct(p, vec3f(0, 0.014, 0.046), vec3f(0, 0.018, lip_z), 0.039, lip_r);
    let body = min(min(head, neck), lip_shell);
    let exterior = min(-body, lip_z - p.z);
    let air = min(trachea, max(min(exterior, min(tract, nasal_air)), -tracheal_shell));
    return vec2f(air, -head);
}
