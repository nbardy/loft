// 3D Human Vocal Tract SDF (metres: x lateral, y superior, +z anterior).
// Curved 17 cm pharynx -> oral cavity -> lips with articulable vowel pose
// (jaw: 0 = /u/, 0.5 = /i/, 1.0 = /a/) plus coupled nasal cavity & nostrils.
fn duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn ellipsoid(p: vec3f, center: vec3f, radii: vec3f) -> f32 {
    return (length((p - center) / radii) - 1.0) * min(radii.x, min(radii.y, radii.z));
}

fn human_air(p: vec3f, jaw: f32, nasal_open: f32) -> f32 {
    let side = vec3f(abs(p.x), p.yz);
    let head = ellipsoid(p, vec3f(0.0, 0.030, -0.020), vec3f(0.088, 0.112, 0.108));
    let neck = ellipsoid(p, vec3f(0.0, -0.075, -0.080), vec3f(0.062, 0.072, 0.064));
    let body = min(head, neck);

    let trachea = max(duct(p, vec3f(0.0, -0.115, -0.095), vec3f(0.0, -0.055, -0.085), 0.011, 0.012), p.y + 0.055);
    let tracheal_shell = max(duct(p, vec3f(0.0, -0.115, -0.095), vec3f(0.0, -0.055, -0.085), 0.025, 0.026), p.y + 0.044);

    // 17 cm human pharynx -> velum -> oral -> lips
    let larynx_tube = max(duct(p, vec3f(0.0, -0.032, -0.082), vec3f(0.0, 0.016, -0.072), 0.014, 0.016), -p.y - 0.043);
    let pharynx = duct(p, vec3f(0.0, 0.014, -0.072), vec3f(0.0, 0.022, -0.015), 0.016, mix(0.014, 0.021, jaw));
    let oral = ellipsoid(p, vec3f(0.0, mix(0.016, -0.008, jaw), 0.024),
                         vec3f(0.028, mix(0.012, 0.026, jaw), 0.052));
    let lips = duct(p, vec3f(0.0, mix(0.012, -0.016, jaw), 0.052), vec3f(0.0, mix(0.010, -0.020, jaw), 0.120),
                    mix(0.008, 0.022, jaw), mix(0.007, 0.024, jaw));
    // Coupled nasal passage & nostrils
    let nasal_r = mix(0.004, 0.010, clamp(nasal_open, 0.0, 1.0));
    let nasal = duct(side, vec3f(0.008, 0.024, -0.035), vec3f(0.012, 0.044, 0.052), nasal_r, nasal_r * 1.1);
    let nostril = duct(side, vec3f(0.012, 0.044, 0.052), vec3f(0.013, 0.030, 0.105), nasal_r, 0.006);

    let upper = min(min(larynx_tube, pharynx), min(oral, min(lips, min(nasal, nostril))));
    return min(trachea, max(min(-body, upper), -tracheal_shell));
}
