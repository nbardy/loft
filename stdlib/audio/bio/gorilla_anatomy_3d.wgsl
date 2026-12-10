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

fn scene_air(p: vec3f, jaw: f32, sac_litres: f32) -> vec2f {
    let side = vec3f(abs(p.x), p.yz);
    let flare = clamp(-jaw, 0.0, 1.0);
    let open_jaw = max(jaw, 0.0);
    let skull = skull_distance(p);
    let muzzle = ellipsoid(p, vec3f(0, mix(0.002, -0.027, open_jaw), 0.086),
                           vec3f(0.093, mix(0.048, 0.071, open_jaw), 0.100));
    let neck = ellipsoid(p, vec3f(0, -0.084, -0.151), vec3f(0.087, 0.079, 0.089));
    let sac_scale = pow(sac_litres / 3.0, 1.0 / 3.0);
    // sac_litres is the nominal volume of each side before clipping the neck plane.
    let sac_center = vec3f(0.107, -0.035, -0.083);
    let sacs = ellipsoid(side, sac_center, sac_scale * vec3f(0.049, 0.113, 0.129));
    let sac_shell = ellipsoid(side, sac_center, sac_scale * vec3f(0.049, 0.113, 0.129) + 0.015);
    let rounding = 1.0 - clamp((open_jaw - 0.12) / 0.36, 0.0, 1.0);
    let lip_from = vec3f(0, mix(0.008, -0.035, open_jaw), 0.106);
    let lip = vec3f(0, mix(0.007, -0.042, open_jaw), 0.168 + 0.022 * rounding);
    let lip_r = mix(0.011, mix(0.016, 0.032, open_jaw), 1.0 - rounding);
    let lip_shell = max(duct(p, lip_from, lip - vec3f(0, 0, 0.018), 0.037, lip_r + 0.008),
                        p.z - lip.z + 0.006);
    let body = min(min(skull, muzzle), min(min(neck, sac_shell), lip_shell));

    let trachea = max(duct(p, vec3f(0, -0.129, -0.190), vec3f(0, -0.062, -0.153),
                           0.021, 0.024), p.y + 0.062);
    // Full-cell wall between the trachea and the outer air/sac cavities.
    // The lumped larynx carries flow across this separation.
    let tracheal_shell = max(duct(p, vec3f(0, -0.129, -0.190), vec3f(0, -0.062, -0.153),
                                 0.036, 0.039), p.y + 0.0485);
    let vestibule = max(duct(p, vec3f(0, -0.027, -0.145), vec3f(0, 0.027, -0.115),
                            0.030, 0.028), -p.y - 0.048);
    let side_pocket = duct(side, vec3f(0.033, 0.016, -0.123), vec3f(0.075, 0.016, -0.123), 0.021, 0.021);
    let pharynx = duct(p, vec3f(0, 0.029, -0.122), vec3f(0, 0.020, -0.025), 0.034, 0.034);
    let oral = ellipsoid(p, vec3f(0, mix(0.012, -0.022, open_jaw), 0.033),
                         vec3f(0.056, mix(0.020, 0.042, open_jaw), 0.097));
    let mouth_raw = duct(p, lip_from, lip, mix(0.016, 0.036, open_jaw), lip_r);
    let seal = step(0.05, flare);
    let mouth = mix(mouth_raw, max(mouth_raw, 0.06), seal);
    let nr0 = mix(0.009, 0.016, flare);
    let nr1 = mix(0.012, 0.019, flare);
    let n_tip_r = mix(0.007, 0.015, flare);
    let n_tip_z = mix(0.175, 0.194, flare);
    let nasal = duct(side, vec3f(0.010, 0.030, -0.074), vec3f(0.022, 0.067, 0.060),
                     nr0, nr1);
    let nostril = duct(side, vec3f(0.022, 0.067, 0.060), vec3f(0.025, 0.045, n_tip_z),
                        nr1, n_tip_r);
    let nasal_gate = mix((rounding - 0.80) * 0.08, -0.05, seal);
    let nasal_air = max(min(nasal, nostril), nasal_gate);
    let upper = min(min(vestibule, side_pocket), min(min(pharynx, oral), min(mouth, nasal_air)));
    let exterior = min(-body, lip.z - p.z);
    let air = min(trachea, max(min(exterior, min(max(sacs, 0.068 - side.x), upper)), -tracheal_shell));
    return vec2f(air, -skull);
}
