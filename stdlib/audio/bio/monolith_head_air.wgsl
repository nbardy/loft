// Real Scene-SDF Acoustic Adapter: Monolith Golem Obsidian Head (+Y up, SI metres).
// Links scenes/monolith_golem/main.loft::head_sculpt(q, brow, drop, gape) via
// FramePass hole HEAD_SCULPT for the actual carved obsidian cranium, stone
// nostrils, and dynamic jaw mouth cleft, carving internal stone pharynx, paired
// sub-temporal air pockets, oral vault, and flared nasal passages strictly inside
// head_sculpt so 3D FDTD wave propagation has BFS-connected air from the glottal
// port out both nostrils (even when mouth is sealed) and out the roaring mouth!
//
// Recommended FDTD Domain (Blueprint #13, <= 1.0M cells, S < 1/sqrt(3)):
//   84x76x84 (536k cells / 19.3 MB), dx = 0.016 m @ 48 kHz (1:1), S = 0.447, f_x = 2000 Hz
//   Origin: Grid[5].xyz = (-0.06, 2.08, 0.73), wall_sigma_hard = Grid[7].x = 58.0

const MONOLITH_HEAD_CENTER: vec3f = vec3f(-0.06, 2.08, 0.73);

fn monolith_ac_duct(p: vec3f, a: vec3f, b: vec3f, r0: f32, r1: f32) -> f32 {
    let ab = b - a;
    let t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    return length(p - (a + t * ab)) - mix(r0, r1, t);
}

fn monolith_ac_ellipsoid(p: vec3f, c: vec3f, r: vec3f) -> f32 {
    return (length((p - c) / r) - 1.0) * min(r.x, min(r.y, r.z));
}

// Contract for sdf_voxelizer.wgsl:
//   p0 = jaw_or_gape (-1..0 seals mouth & flares stone nostrils; 0..1 opens roar cleft)
//   p1 = sac_scale   (sub-temporal obsidian cavity scale, <= 0.1 defaults to 1.0)
//   returns vec2f(air_sdf_m [< 0 air, >= 0 solid obsidian], hardness = 1.0)
fn scene_air(world: vec3f, p0: f32, p1: f32) -> vec2f {
    let flare = clamp(-p0, 0.0, 1.0);
    let open_gape = clamp(p0, 0.0, 1.0);
    let sac_scale = select(1.0, clamp(p1, 0.5, 1.5), p1 > 0.1);
    let brow = 0.015;
    let drop = 0.040 * open_gape;
    let gape = 0.085 * open_gape;

    // Actual rendered monolithic obsidian cranium (> 0 exterior air, < 0 solid stone).
    let solid_head = {{HEAD_SCULPT}}(world, brow, drop, gape);
    let exterior_air = -solid_head;

    // Transform into head_sculpt's exact slightly-canted anatomical frame.
    let v = world - MONOLITH_HEAD_CENTER;
    let q = vec3f(
        v.x + 0.067 * v.y,
        v.y - 0.067 * v.x,
        v.z - 0.085 * v.x,
    );
    let side = vec3f(abs(q.x), q.y, q.z);

    // Internal obsidian resonance tract (>= 3 voxels wide at dx = 16 mm for watertight BFS):
    // 1. Subglottal port & lower trachea column (glottal port sits near (0, -0.38, -0.09)).
    let trachea = monolith_ac_duct(q, vec3f(0.0, -0.46, -0.10), vec3f(0.0, -0.22, -0.06), 0.075, 0.088);
    // 2. Vertical obsidian pharynx resonator.
    let pharynx = monolith_ac_duct(q, vec3f(0.0, -0.24, -0.06), vec3f(0.0, -0.06, 0.05), 0.095, 0.112);
    // 3. Paired lateral obsidian chest/cheek air pockets (low-frequency modal resonance).
    let sac_branch = monolith_ac_duct(side, vec3f(0.06, -0.20, -0.04), vec3f(0.18, -0.24, -0.02), 0.062, 0.068);
    let sac_cavity = monolith_ac_ellipsoid(
        side,
        vec3f(0.20, -0.24, -0.02),
        vec3f(0.095, 0.135, 0.135) * sac_scale,
    );
    let sacs = min(sac_branch, sac_cavity);
    // 4. Oral stone vault (expands downward with jaw drop / gape).
    let oral = monolith_ac_ellipsoid(
        q,
        vec3f(0.0, -0.22 - 0.06 * open_gape, 0.21),
        vec3f(0.175, 0.095 + 0.085 * open_gape, 0.215),
    );
    // 5. Mouth cleft throat duct: bridges oral vault through head_sculpt's carved cleft
    //    when open_gape > 0.04; sealed behind obsidian lip when p0 < -0.05 (nostril grunt).
    let mouth_raw = monolith_ac_duct(
        q,
        vec3f(0.0, -0.24 - 0.07 * open_gape, 0.28),
        vec3f(0.0, -0.26 - 0.18 * open_gape, 0.56),
        0.068 + 0.070 * open_gape,
        0.058 + 0.095 * open_gape,
    );
    let seal = step(0.05, flare);
    let mouth = mix(mouth_raw, max(mouth_raw, 0.12), seal);
    // 6. Paired flared obsidian nasal ducts exiting cleanly through carved nostrils at
    //    (|x| ~= 0.084, y ~= -0.146, z ~= 0.488..0.56).
    let nr = 0.048 + 0.016 * flare;
    let nasal_back = monolith_ac_duct(
        side,
        vec3f(0.035, -0.06, 0.03),
        vec3f(0.082, -0.12, 0.30),
        nr,
        nr + 0.006,
    );
    let nasal_tip = monolith_ac_duct(
        side,
        vec3f(0.082, -0.12, 0.30),
        vec3f(0.086 + 0.012 * open_gape, -0.146, 0.56),
        nr + 0.006,
        nr + 0.004 * flare,
    );
    let nasal = min(nasal_back, nasal_tip);

    let internal_cavities = min(
        min(trachea, pharynx),
        min(min(sacs, oral), min(mouth, nasal)),
    );
    return vec2f(min(exterior_air, internal_cavities), 1.0);
}

// Unified solid-clearance helper (> 0 air, <= 0 solid obsidian).
fn scene_solid_sdf(world: vec3f, t_sec: f32) -> f32 {
    let _t = t_sec;
    return -scene_air(world, 0.25, 1.0).x;
}
