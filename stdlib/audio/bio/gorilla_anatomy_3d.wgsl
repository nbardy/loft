// Coordinates in metres: x lateral, y superior, +z anterior.
fn duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / dot(ab, ab), 0, 1);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn ellipsoid(p: vec3f, center: vec3f, radii: vec3f) -> f32 {
    // A conservative signed distance bound suffices for centre-sampled voxels.
    return (length((p - center) / radii) - 1.0) * min(radii.x, min(radii.y, radii.z));
}

fn skull_distance(p: vec3f) -> f32 {
    return ellipsoid(p, vec3f(0, 0.043, -0.052), vec3f(0.129, 0.107, 0.142));
}

fn gorilla_air(p: vec3f, jaw: f32, sac_litres: f32) -> f32 {
    let side = vec3f(abs(p.x), p.yz);
    let skull = skull_distance(p);
    let muzzle = ellipsoid(p, vec3f(0, mix(0.002, -0.027, jaw), 0.086),
                           vec3f(0.093, mix(0.048, 0.071, jaw), 0.100));
    let neck = ellipsoid(p, vec3f(0, -0.084, -0.151), vec3f(0.087, 0.079, 0.089));
    let sac_scale = pow(sac_litres / 6.0, 1.0 / 3.0);
    // Two ellipsoids have 6.02 L geometric volume at maximum inflation.
    let sac_center = vec3f(0.088, -0.047, -0.083);
    let sacs = ellipsoid(side, sac_center, sac_scale * vec3f(0.061, 0.107, 0.110));
    let sac_shell = ellipsoid(side, sac_center, sac_scale * vec3f(0.061, 0.107, 0.110) + 0.015);
    let body = min(min(skull, muzzle), min(neck, sac_shell));

    let trachea = max(duct(p, vec3f(0, -0.129, -0.190), vec3f(0, -0.062, -0.153),
                           0.022, 0.025), p.y + 0.062);
    // Full-cell wall between the trachea and the outer air/sac cavities.
    // The lumped larynx carries flow across this separation.
    let tracheal_shell = max(duct(p, vec3f(0, -0.129, -0.190), vec3f(0, -0.062, -0.153),
                                 0.037, 0.040), p.y + 0.0485);
    let vestibule = max(duct(p, vec3f(0, -0.027, -0.145), vec3f(0, 0.027, -0.115),
                            0.032, 0.030), -p.y - 0.048);
    let side_pocket = duct(side, vec3f(0.020, -0.017, -0.148), vec3f(0.090, -0.040, -0.148),
                           0.017, 0.017);
    let pharynx = duct(p, vec3f(0, 0.029, -0.122), vec3f(0, 0.020, -0.025), 0.029, 0.034);
    let oral = ellipsoid(p, vec3f(0, mix(0.012, -0.022, jaw), 0.033),
                         vec3f(0.056, mix(0.021, 0.043, jaw), 0.097));
    let lip = vec3f(0, mix(0.007, -0.042, jaw), 0.206);
    let mouth = duct(p, vec3f(0, mix(0.008, -0.035, jaw), 0.062), lip,
                     mix(0.018, 0.037, jaw), mix(0.012, 0.032, jaw));
    let nasal = duct(side, vec3f(0.010, 0.030, -0.074), vec3f(0.022, 0.067, 0.060),
                     0.010, 0.013);
    let nostril = duct(side, vec3f(0.022, 0.067, 0.060), vec3f(0.025, 0.045, 0.175),
                        0.013, 0.008);
    let upper = min(min(vestibule, side_pocket), min(min(pharynx, oral), min(mouth, min(nasal, nostril))));
    return min(trachea, max(min(-body, min(sacs, upper)), -tracheal_shell));
}
