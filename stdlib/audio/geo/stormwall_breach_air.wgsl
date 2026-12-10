// Real Scene-SDF Acoustic Adapter: Stormwall Fortress & Valley Canyon (+Y up, SI metres).
// Mirrors scenes/stormwall/world.wgsl::sw_fortress(p, t), ground y = 0, and
// valley cliffs |x| = 322 + 0.6 * y, with exact time-gated breach opening at t = 9.0 s.
//
// Recommended FDTD Domain (Blueprint #13, <= 1.0M cells, S < 1/sqrt(3)):
//   96x48x96 (442k cells / 15.9 MB), dx = 0.50 m @ 1.5 kHz (1:32), S = 0.457, f_x = 110 Hz
//   Origin: Grid[5].xyz = (60.0, 12.0, 9.0), wall_sigma_hard = Grid[7].x = 58.0
//   Bake state 0 (t < 9.0 s intact 60 m wall + culvert) and state 1 (t >= 9.0 s V-breach).

const SW_AC_BLAST_T: f32 = 9.0;

fn sw_ac_hash(v: u32) -> u32 {
    var x = v;
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}

fn sw_ac_unit(h: u32) -> f32 {
    return f32(h >> 8u) * (1.0 / 16777216.0);
}

fn sw_ac_lattice3(p: vec3i) -> f32 {
    return sw_ac_unit(sw_ac_hash(
        bitcast<u32>(p.x) * 0x9e3779b9u
            + sw_ac_hash(bitcast<u32>(p.y) * 0x85ebca6bu + bitcast<u32>(p.z)),
    ));
}

fn sw_ac_noise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * (3.0 - 2.0 * f);
    let q = vec3i(i);
    let a = mix(
        mix(sw_ac_lattice3(q), sw_ac_lattice3(q + vec3i(1, 0, 0)), u.x),
        mix(sw_ac_lattice3(q + vec3i(0, 1, 0)), sw_ac_lattice3(q + vec3i(1, 1, 0)), u.x),
        u.y,
    );
    let b = mix(
        mix(sw_ac_lattice3(q + vec3i(0, 0, 1)), sw_ac_lattice3(q + vec3i(1, 0, 1)), u.x),
        mix(sw_ac_lattice3(q + vec3i(0, 1, 1)), sw_ac_lattice3(q + vec3i(1, 1, 1)), u.x),
        u.y,
    );
    return mix(a, b, u.z);
}

fn sw_ac_sd_box(p: vec3f, c: vec3f, h: vec3f) -> f32 {
    let q = abs(p - c) - h;
    return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// Exact match to scenes/stormwall/world.wgsl::sw_fortress(p, t) (> 0 air, <= 0 solid).
fn sw_ac_fortress(p: vec3f, t: f32) -> f32 {
    var d = sw_ac_sd_box(p, vec3f(0.0, 30.0, 9.0), vec3f(362.0, 30.0, 9.0));
    let merlon = max(abs(p.y - 61.0) - 1.0, abs(fract(p.x / 4.0) - 0.5) * 4.0 - 1.2);
    d = min(d, max(merlon, min(abs(p.z - 0.6), abs(p.z - 17.4)) - 0.6));
    let q = vec3f(p.x - 100.0 * clamp(round(p.x / 100.0), -3.0, 3.0), p.y, p.z);
    d = min(d, sw_ac_sd_box(q, vec3f(0.0, 45.0, 8.0), vec3f(11.0, 45.0, 14.0)));
    d = min(d, sw_ac_sd_box(q, vec3f(0.0, 89.5, 8.0), vec3f(12.2, 1.5, 15.2)));
    d = min(d, sw_ac_sd_box(p, vec3f(-10.0, 70.0, 120.0), vec3f(80.0, 70.0, 30.0)));
    d = min(d, sw_ac_sd_box(vec3f(abs(p.x + 10.0), p.y, p.z), vec3f(62.0, 80.0, 120.0), vec3f(14.0, 80.0, 22.0)));
    // Culvert: 6 m wide x 5 m high at x = 60 where the stream exits the wall.
    d = max(d, -sw_ac_sd_box(p, vec3f(60.0, 2.0, 9.0), vec3f(3.0, 3.0, 12.0)));
    if t >= SW_AC_BLAST_T {
        // Ragged V-breach at x = 60, z in [-1, 19]: 22 m at base, 32 m at parapet.
        let ragged = 3.0 * (sw_ac_noise3(p * 0.22) - 0.5) + 1.4 * (sw_ac_noise3(p * 0.9) - 0.5);
        let gap = abs(p.x - 60.0) - mix(11.0, 16.0, saturate(p.y / 60.0)) - ragged;
        d = max(d, -max(gap, max(p.z - 19.0, -1.0 - p.z)));
    }
    return d;
}

// Contract for sdf_voxelizer.wgsl & occlusion_raymarch.wgsl:
//   p0 = t_sec (breach opens at t >= 9.0 s), p1 = unused
//   returns vec2f(air_sdf_m [< 0 air, >= 0 solid], hardness [1.0 masonry/cliff, 0.0 mud])
fn scene_air(world: vec3f, p0: f32, p1: f32) -> vec2f {
    let _unused = p1;
    let fort = sw_ac_fortress(world, p0);
    let ground = world.y;
    // Valley cliffs lean outward from |x| = 322 m at y = 0 with slope 0.6.
    let cliff = (322.0 + 0.6 * max(world.y, 0.0) - abs(world.x)) * 0.85749293;
    let solid = min(fort, min(ground, cliff));
    let is_hard_rock = (fort <= ground + 0.05) || (cliff <= ground + 0.05);
    return vec2f(-solid, select(0.0, 1.0, is_hard_rock));
}

// Unified solid-clearance helper for occlusion_raymarch.wgsl (> 0 air, <= 0 solid).
fn scene_solid_sdf(world: vec3f, t_sec: f32) -> f32 {
    return -scene_air(world, t_sec, 0.0).x;
}
