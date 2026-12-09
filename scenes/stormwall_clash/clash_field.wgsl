// SPDX-License-Identifier: Apache-2.0
// STORMWALL close clash: the scene's side of the stdlib/crowd contract. Eight
// seconds on 68 m of the contact seam where it crosses the stream ford.
// Metres. The seam is the X axis. The citadel holds the north (+Z) facing -Z,
// the vanguard the south facing +Z. +Y up.
//
// Ids 0..1519 are the citadel and 1520..3039 the vanguard: 80 files at 0.85 m
// by 19 ranks a side. The four front ranks fight in clash_physics, except
// ranks 0..2 of files 49..54, which the fight has cleared: ten ragdolls stand
// there (clash_body.wgsl) and those 18 slots a side wait in a reserve rank.
// Everything here is closed-form in time; the melee and the bodies are not.

const CS_SHOT: f32 = 8.0;
const CS_FILES: u32 = 80u;
const CS_SIDE: u32 = 1520u;
const CS_FILE_M: f32 = 0.85;
const CS_POCKET_FILE: u32 = 49u;
const CS_POCKET_W: u32 = 6u;
const CS_POCKET_RANKS: u32 = 3u;
const CS_RESERVE_RANK: u32 = 19u;
// Members per side: four ranks of 80, less the pocket's 3 x 6.
const CS_MEMBERS_SIDE: u32 = 302u;

// The live sim_time parameter scrubs the shot. Below zero the host clock loops it.
fn crowd_time() -> f32 {
    let s = {{CLOCK}}();
    if s < 0.0 { return fract(frame.eye.w / CS_SHOT) * CS_SHOT; }
    return s;
}

fn cs_file_x(file: u32) -> f32 { return (f32(file) - 39.5) * CS_FILE_M; }
// Distance from the seam to either front rank: 1.15 m at the start, 0.75 m from 1.5 s.
fn cs_front(t: f32) -> f32 { return 0.75 + 0.4 * (1.0 - smoothstep(0.0, 1.5, t)); }
// Behind the front rank: the four fighting ranks at 1 m, then a 1.3 m step and 1.1 m ranks.
fn cs_rank_depth(rank: u32) -> f32 {
    if rank < 4u { return f32(rank); }
    return 4.3 + 1.1 * f32(rank - 4u);
}
// File and rank of a side's slot. The pocket's slots stand in the reserve rank.
fn cs_post(slot: u32) -> vec2u {
    let file = slot % CS_FILES;
    let rank = slot / CS_FILES;
    if rank < CS_POCKET_RANKS && file >= CS_POCKET_FILE && file < CS_POCKET_FILE + CS_POCKET_W {
        return vec2u(4u + 4u * (rank * CS_POCKET_W + file - CS_POCKET_FILE), CS_RESERVE_RANK);
    }
    return vec2u(file, rank);
}

// ---- Camera: three set-ups cut at 2.8 s and 5.4 s, each a slow push from its
// first eye to its second. Focal length in mm on a 36 x 20.25 mm gate.
// A stands off the line's west end. B stands in file 49, which the pocket leaves
// empty from rank 0 to 2, over the left shoulder of file 48's citadel
// swordsman. C stands low in the vanguard half of the pocket and looks past
// the killer, through the place of file 51's fallen vanguard, at the knockdown
// in file 50: the victim falls away from the lens with nobody in his path.
const CS_CUTS = array<f32, 4>(0.0, 2.8, 5.4, 8.0);
const CS_EYE_FROM = array<vec3f, 3>(vec3f(-36.6, 2.0, -0.9), vec3f(8.0, 1.72, 2.65), vec3f(11.0, 0.42, -3.1));
const CS_EYE_TO = array<vec3f, 3>(vec3f(-35.8, 2.0, -0.8), vec3f(7.95, 1.70, 2.4), vec3f(10.88, 0.45, -2.88));
const CS_AT = array<vec3f, 3>(vec3f(-6.0, 1.0, 0.3), vec3f(7.225, 1.45, -0.75), vec3f(8.925, 1.0, 0.8));
const CS_MM = array<f32, 3>(35.0, 85.0, 50.0);
fn cs_setup(t: f32) -> u32 { return u32(t >= CS_CUTS[1]) + u32(t >= CS_CUTS[2]); }
fn crowd_view() -> CrowdView {
    let t = crowd_time();
    let k = cs_setup(t);
    var cuts = CS_CUTS; var eye0 = CS_EYE_FROM; var eye1 = CS_EYE_TO; var at = CS_AT; var mm = CS_MM;
    let u = smoothstep(cuts[k], cuts[k + 1u], t);
    return crowd_look(mix(eye0[k], eye1[k], u), at[k], 10.125 / mm[k]);
}

// No blast and no breach: the blast time is never reached.
fn crowd_field() -> CrowdField {
    return CrowdField(vec2f(-40.0, -28.0), 2.0, 1e9, vec3f(0), 1.0, 1.0, 343.0, 1.0, 1.0,
        vec2f(0), vec2f(0), 1.0, 10.0, vec3f(0), vec3f(1), vec3u(1u, 1u, 1u), 1.0);
}
// Flat ground. The ford is shallow enough to fight in, so it steers nobody.
fn crowd_terrain(p: vec2f, t: f32) -> CrowdTerrain { return CrowdTerrain(vec2f(0), 0.0); }

fn crowd_muster(id: u32, t: f32) -> CrowdMuster {
    var m = CrowdMuster(vec3f(0), 0.0, vec2f(0, 1), CROWD_VANGUARD, 0u, 0u, CROWD_NONE, 0.0, CROWD_NONE, -1.0, 0u);
    let citadel = id < CS_SIDE;
    let post = cs_post(id % CS_SIDE);
    let file = post.x;
    let rank = post.y;
    let member = rank < 4u;
    let toward = select(-1.0, 1.0, citadel);
    var x = cs_file_x(file) + (crowd_rand(id, 1u) - 0.5) * select(0.24, 0.10, member);
    // The rear shuffles. The fighting ranks are held by clash_physics' slot spring.
    if !member { x += 0.3 * (crowd_noise1(0.35 * t + 50.0 * crowd_rand(id, 5u)) - 0.5); }
    m.depth = cs_rank_depth(rank);
    m.pos = vec3f(x, 0.0, toward * (cs_front(t) + m.depth + (crowd_rand(id, 2u) - 0.5) * select(0.20, 0.08, member)));
    m.front = vec2f(0.0, -toward);
    let pick = crowd_rand(id, 4u);
    if citadel {
        m.faction = CROWD_CITADEL;
        // Swords and shields in front, spears behind them, archers at the back.
        m.kind = select(select(u32(pick < 0.5), 2u, rank >= 14u && pick < 0.3), 1u, rank >= 2u && rank < 6u);
        if rank < 2u { m.kind = 0u; }
        if rank == 4u && file % 7u == 3u { m.flags |= CROWD_TORCH; }
        if rank == 11u && file % 9u == 4u { m.flags |= CROWD_TORCH; }
        if rank == 9u && file % 20u == 10u { m.kind = 3u; m.flags = CROWD_BANNER; }
    } else {
        m.faction = CROWD_VANGUARD;
        m.kind = select(select(0u, 1u, pick < 0.3), 2u, pick < 0.08 && rank >= 6u);
        if rank < 2u { m.kind = select(0u, 3u, pick < 0.35); }
        if rank == 4u && file % 7u == 0u { m.flags |= CROWD_TORCH; }
        if rank >= 6u && crowd_rand(id, 7u) < 0.03 { m.flags |= CROWD_TORCH; }
    }
    if member { m.flags |= CROWD_STATEFUL; }
    return m;
}

// Member k of the melee: ranks 0..2 of each side less the pocket (74 files a
// rank), then rank 3 whole. The muster flags exactly these ids CROWD_STATEFUL.
fn clash_member(slot: u32) -> u32 {
    let side = slot / CS_MEMBERS_SIDE;
    let j = slot % CS_MEMBERS_SIDE;
    let open = CS_FILES - CS_POCKET_W;
    var rank = 3u;
    var file = j - CS_POCKET_RANKS * open;
    if j < CS_POCKET_RANKS * open {
        rank = j / open;
        file = j % open;
        if file >= CS_POCKET_FILE { file += CS_POCKET_W; }
    }
    return side * CS_SIDE + rank * CS_FILES + file;
}

// ---- Light: storm dusk. An overcast sky, the last of the sunset low in the
// north-west under the cloud deck, and fire. Scene-linear, for the ACES curve
// in bloom_kawase's present.
const CS_SKY_E: vec3f = vec3f(0.15, 0.17, 0.22);
const CS_GROUND_E: vec3f = vec3f(0.035, 0.032, 0.03);
const CS_DUSK_DIR: vec3f = vec3f(-0.4472, 0.1789, 0.8765);
const CS_DUSK: vec3f = vec3f(0.62, 0.34, 0.18);
const CS_FIRE: vec3f = vec3f(1.0, 0.42, 0.12);
// Torch-bearers whose flames light the three set-ups: rank 4, by the line's
// end, the duel and the pocket.
const CS_TORCHES = array<u32, 8>(323u, 330u, 351u, 372u, 1847u, 1875u, 1889u, 1896u);

// The flame a torch-bearer carries, flickering.
fn cs_torch(i: u32, t: f32) -> vec4f {
    var ids = CS_TORCHES;
    let m = crowd_muster(ids[i], t);
    let flicker = 0.8 + 0.2 * sin(17.0 * t + 3.1 * f32(i)) * sin(7.3 * t + f32(i));
    return vec4f(m.pos + crowd_rot_y(CROWD_TORCH_AT, atan2(m.front.x, m.front.y)), 5.0 * flicker);
}

// Sky radiance without cloud detail, for reflections and the fog.
fn cs_sky_soft(rd: vec3f) -> vec3f {
    let flat = normalize(vec3f(rd.x, 0.0, rd.z) + vec3f(1e-4, 0, 0));
    let toward = saturate(dot(flat, normalize(vec3f(CS_DUSK_DIR.x, 0.0, CS_DUSK_DIR.z))));
    let glow = vec3f(0.55, 0.24, 0.10) * pow(toward, 3.0) * exp(-max(rd.y, 0.0) * 9.0);
    let c = mix(vec3f(0.11, 0.12, 0.15), vec3f(0.035, 0.04, 0.055), pow(saturate(rd.y), 0.5)) + glow;
    return mix(vec3f(0.02, 0.018, 0.016), c, smoothstep(-0.08, 0.0, rd.y));
}

// GGX distribution times the cosine, with the visibility term taken as one.
fn cs_spec(n: vec3f, v: vec3f, l: vec3f, rough: f32) -> f32 {
    let a = crowd_sq(max(rough, 0.15));
    let ndh = saturate(dot(n, normalize(v + l)));
    let d = ndh * ndh * (a * a - 1.0) + 1.0;
    return a * a / (3.14159 * d * d) * saturate(dot(n, l)) * 0.25;
}

fn crowd_lit(s: CrowdSurface) -> vec3f {
    let t = crowd_time();
    let f0 = mix(vec3f(0.04), s.albedo, s.metal);
    let fresnel = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(s.n, s.v)), 5.0);
    let up = 0.5 * s.n.y + 0.5;
    var e = mix(CS_GROUND_E, CS_SKY_E, up) * s.ao;
    var spec = cs_sky_soft(reflect(-s.v, s.n)) * fresnel * crowd_sq(1.0 - s.rough) * s.ao;
    e += CS_DUSK * saturate(dot(s.n, CS_DUSK_DIR));
    spec += CS_DUSK * fresnel * cs_spec(s.n, s.v, CS_DUSK_DIR, s.rough);
    // Torches in the 3 x 3 cells round a soldier, then the eight hero flames as point lights.
    e += CS_FIRE * 0.8 * s.torch * (0.6 + 0.4 * up);
    for (var i = 0u; i < 8u; i++) {
        let flame = cs_torch(i, t);
        let d = flame.xyz - s.p;
        let d2 = dot(d, d);
        let l = d * inverseSqrt(d2);
        let radiance = CS_FIRE * flame.w / (d2 + 0.6);
        e += radiance * saturate(dot(s.n, l));
        spec += radiance * fresnel * cs_spec(s.n, s.v, l, s.rough);
    }
    return s.albedo * (1.0 - s.metal) * e + spec + s.emissive;
}

// ---- Haze: a dusk mist, 0.009 per metre at the ground with an 8 m e-fold height.
const CS_FOG_SIGMA: f32 = 0.009;
const CS_FOG_H: f32 = 8.0;
fn cs_fog_depth(ro: vec3f, rd: vec3f, len: f32) -> f32 {
    let k = rd.y / CS_FOG_H;
    let base = CS_FOG_SIGMA * exp(-max(ro.y, 0.0) / CS_FOG_H);
    if abs(k) < 1e-4 { return base * len; }
    return base * (1.0 - exp(-k * len)) / k;
}
fn crowd_haze(V: CrowdView, p: vec3f) -> f32 {
    let d = p - V.eye;
    let len = length(d);
    return exp(-cs_fog_depth(V.eye, d / max(len, 1e-3), len));
}
