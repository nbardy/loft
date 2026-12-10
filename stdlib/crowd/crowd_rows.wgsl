// SPDX-License-Identifier: Apache-2.0
// Shared rows, states and helpers for stdlib/crowd. Include before the scene's
// battlefield fragment. World metres, +Y up, yaw 0 faces +Z, right = (cos yaw, -sin yaw).

// 64 B. sm = (faction | kind << 8 | tier << 16, state, phase u16 | foe range mm << 16, foe id).
// sf = (seed, flags, cell index, torch light u8 | blast visibility u8 << 8).
struct AgentRow { pos_yaw: vec4f, vel_hp: vec4f, sm: vec4u, sf: vec4u }
// 32 B. World position and age in seconds, then velocity and heat in [0,1].
struct SparkRow { pos_age: vec4f, vel_heat: vec4f }
// 64 B. Centre and bounding radius, rotation, half extents and heat, rest centre and seed.
struct WallChunkRow { center_size: vec4f, quat: vec4f, half_heat: vec4f, rest_seed: vec4f }

const CROWD_ADVANCE: u32 = 0u;
const CROWD_ENGAGE: u32 = 1u;
const CROWD_STRIKE: u32 = 2u;
const CROWD_PARRY: u32 = 3u;
const CROWD_STAGGER: u32 = 4u;
const CROWD_SURGE: u32 = 5u;
const CROWD_FALLEN: u32 = 6u;
const CROWD_HOLD: u32 = 7u;
// Weapon driven by physics: the row's phase is the weapon's extension, 0 wound back to 1 at full reach.
const CROWD_SWING: u32 = 8u;

const CROWD_VANGUARD: u32 = 0u;
const CROWD_CITADEL: u32 = 1u;

const CROWD_TORCH: u32 = 1u;
const CROWD_BANNER: u32 = 2u;
const CROWD_HERO: u32 = 4u;
const CROWD_SCRIPTED: u32 = 8u;
const CROWD_ON_WALL: u32 = 16u;
const CROWD_GRIDDED: u32 = 32u;
// Set by the muster on soldiers a stateful overlay (clash_physics) will take over.
const CROWD_STATEFUL: u32 = 64u;

const CROWD_NONE: u32 = 0xffffffffu;
// Visible-id buckets: hero, near, mid, far, torch glow. The far bucket holds every agent.
const CROWD_T0_CAP: u32 = 8u;
const CROWD_T1_CAP: u32 = 512u;
const CROWD_T2_CAP: u32 = 8192u;
const CROWD_GLOW_CAP: u32 = 8192u;
const CROWD_NEAR_SLOTS: u32 = 8712u;
// Projected height thresholds in pixels on a 1080-line frame.
const CROWD_T1_PX: f32 = 180.0;
const CROWD_T2_PX: f32 = 40.0;
// Under this many pixels of resolvable height a soldier is drawn as one capsule.
const CROWD_T4_PX: f32 = 6.0;
// Set on a CrowdVisible id in the far bucket for a one-capsule soldier.
const CROWD_BLOB: u32 = 0x80000000u;
const CROWD_HEIGHT: f32 = 1.9;
const CROWD_ENGAGE_M: f32 = 1.8;
const CROWD_SEPARATE_M: f32 = 0.8;
// Fraction of a duel cycle at which the blades meet.
const CROWD_IMPACT: f32 = 0.42;
// A carried torch's flame in the bearer's local frame.
const CROWD_TORCH_AT: vec3f = vec3f(-0.36, 2.0, 0.2);
const CROWD_NEAR: f32 = 0.3;
const CROWD_FAR: f32 = 4000.0;

fn crowd_sq(x: f32) -> f32 { return x * x; }

// lowbias32 (Wellons). Counter based: every draw is a pure function of its key.
fn crowd_hash(v: u32) -> u32 {
    var x = v;
    x ^= x >> 16u; x *= 0x7feb352du;
    x ^= x >> 15u; x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}
fn crowd_unit(h: u32) -> f32 { return f32(h >> 8u) * (1.0 / 16777216.0); }
fn crowd_rand(id: u32, salt: u32) -> f32 { return crowd_unit(crowd_hash(crowd_hash(id) + salt)); }

fn crowd_lattice1(i: i32) -> f32 { return crowd_unit(crowd_hash(bitcast<u32>(i))); }
fn crowd_noise1(x: f32) -> f32 {
    let i = floor(x); let f = x - i; let u = f * f * (3.0 - 2.0 * f);
    return mix(crowd_lattice1(i32(i)), crowd_lattice1(i32(i) + 1), u);
}
fn crowd_lattice2(p: vec2i) -> f32 {
    return crowd_unit(crowd_hash(bitcast<u32>(p.x) * 0x9e3779b9u + crowd_hash(bitcast<u32>(p.y))));
}
fn crowd_noise2(p: vec2f) -> f32 {
    let i = floor(p); let f = p - i; let u = f * f * (3.0 - 2.0 * f); let q = vec2i(i);
    return mix(mix(crowd_lattice2(q), crowd_lattice2(q + vec2i(1, 0)), u.x),
               mix(crowd_lattice2(q + vec2i(0, 1)), crowd_lattice2(q + vec2i(1, 1)), u.x), u.y);
}
fn crowd_lattice3(p: vec3i) -> f32 {
    return crowd_unit(crowd_hash(bitcast<u32>(p.x) * 0x9e3779b9u
        + crowd_hash(bitcast<u32>(p.y) * 0x85ebca6bu + crowd_hash(bitcast<u32>(p.z)))));
}
fn crowd_noise3(p: vec3f) -> f32 {
    let i = floor(p); let f = p - i; let u = f * f * (3.0 - 2.0 * f); let q = vec3i(i);
    let a = mix(mix(crowd_lattice3(q), crowd_lattice3(q + vec3i(1, 0, 0)), u.x),
                mix(crowd_lattice3(q + vec3i(0, 1, 0)), crowd_lattice3(q + vec3i(1, 1, 0)), u.x), u.y);
    let b = mix(mix(crowd_lattice3(q + vec3i(0, 0, 1)), crowd_lattice3(q + vec3i(1, 0, 1)), u.x),
                mix(crowd_lattice3(q + vec3i(0, 1, 1)), crowd_lattice3(q + vec3i(1, 1, 1)), u.x), u.y);
    return mix(a, b, u.z);
}
fn crowd_fbm2(p: vec2f) -> f32 {
    return 0.5 * crowd_noise2(p) + 0.25 * crowd_noise2(p * 2.03 + 17.1)
         + 0.125 * crowd_noise2(p * 4.01 + 41.7) + 0.125 * crowd_noise2(p * 8.07 + 5.3);
}
fn crowd_fbm3(p: vec3f) -> f32 {
    return 0.5 * crowd_noise3(p) + 0.25 * crowd_noise3(p * 2.03 + 17.1)
         + 0.25 * crowd_noise3(p * 4.01 + 41.7);
}

// A pinhole camera. Depth is standard zero to one, cleared to one, compared with Less.
struct CrowdView {
    eye: vec3f, tan_y: f32,
    right: vec3f, aspect: f32,
    up: vec3f, near: f32,
    fwd: vec3f, far: f32,
    // Thin lens: focus distance in metres, and the circle-of-confusion radius at
    // infinity in pixels of a 1080-line frame. The radius at z is blur * |1 - focus / z|.
    focus: f32, blur: f32,
}
fn crowd_look(eye: vec3f, at: vec3f, tan_y: f32) -> CrowdView {
    let fwd = normalize(at - eye);
    let right = normalize(cross(vec3f(0, 1, 0), fwd));
    let aspect = f32(frame.size.x) / f32(frame.size.y);
    return CrowdView(eye, tan_y, right, aspect, cross(fwd, right), CROWD_NEAR, fwd, CROWD_FAR, distance(eye, at), 0.0);
}
fn crowd_depth(v: CrowdView, z: f32) -> f32 { return (z - v.near) * v.far / ((v.far - v.near) * z); }
fn crowd_clip(v: CrowdView, p: vec3f) -> vec4f {
    let d = p - v.eye; let z = dot(d, v.fwd);
    return vec4f(dot(d, v.right) / (v.tan_y * v.aspect), dot(d, v.up) / v.tan_y,
                 (z - v.near) * v.far / (v.far - v.near), z);
}
// The unnormalized ray through NDC xy. Its forward component is one.
fn crowd_ray_ndc(v: CrowdView, ndc: vec2f) -> vec3f {
    return v.fwd + v.right * (ndc.x * v.tan_y * v.aspect) + v.up * (ndc.y * v.tan_y);
}
fn crowd_ndc(px: vec2f) -> vec2f {
    return vec2f(px.x / f32(frame.size.x) * 2.0 - 1.0, 1.0 - px.y / f32(frame.size.y) * 2.0);
}
// Metres covered by one pixel at forward distance z.
fn crowd_pixel_m(v: CrowdView, z: f32) -> f32 { return 2.0 * z * v.tan_y / f32(frame.size.y); }

// What the scene tells the simulation about its ground and its one breach.
struct CrowdField {
    grid_origin: vec2f,   // World xz of cell (0,0).
    cell: f32,            // Cell edge in metres.
    blast_time: f32,      // Seconds. Nothing below acts before it.
    blast: vec3f,         // Detonation centre.
    throw_radius: f32,    // Agents inside are thrown and stay down.
    stagger_radius: f32,  // Agents inside reel as the front passes.
    shock_speed: f32,     // Metres per second.
    surge_radius: f32,    // Vanguard inside run for the gate.
    surge_speed: f32,
    gate: vec2f,          // Mouth of the breach on the attackers' side.
    gate_exit: vec2f,     // Point beyond the wall.
    gate_half: f32,
    light_height: f32,    // Height of the blast light above the ground.
    rubble_min: vec3f,    // The pre-fractured section and its chunk lattice.
    rubble_max: vec3f,
    rubble_dims: vec3u,
    rubble_taper: f32,    // Width of the section at its base over its width at the top.
}
// Where agent id belongs at time t, before neighbours are considered.
struct CrowdMuster {
    pos: vec3f, depth: f32,       // Slot and distance behind the front rank.
    front: vec2f,                 // Unit xz toward the enemy.
    faction: u32, kind: u32, flags: u32,
    cue_state: u32,               // CROWD_NONE unless CROWD_SCRIPTED is set.
    cue_phase: f32, cue_foe: u32,
    clash_age: f32,               // Seconds since a scripted blade contact, negative for none.
    clash_sparks: u32,
}
struct CrowdTerrain { push: vec2f, height: f32 }
struct CrowdSurface {
    p: vec3f, n: vec3f, v: vec3f,
    albedo: vec3f, rough: f32, metal: f32, emissive: vec3f,
    ao: f32, torch: f32, blast_vis: f32, tier: u32,
}

// A point of the pre-fractured section in lattice coordinates (cells from its
// minimum corner). The lattice narrows toward the base by rubble_taper.
fn crowd_rubble_point(F: CrowdField, node: vec3f) -> vec3f {
    let p = F.rubble_min + node * (F.rubble_max - F.rubble_min) / vec3f(F.rubble_dims);
    let mid = 0.5 * (F.rubble_min.x + F.rubble_max.x);
    return vec3f(mid + (p.x - mid) * mix(F.rubble_taper, 1.0, node.y / f32(F.rubble_dims.y)), p.y, p.z);
}

fn crowd_rot_y(p: vec3f, yaw: f32) -> vec3f {
    let s = sin(yaw); let c = cos(yaw);
    return vec3f(c * p.x + s * p.z, p.y, c * p.z - s * p.x);
}
fn crowd_quat_rot(q: vec4f, v: vec3f) -> vec3f {
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}
