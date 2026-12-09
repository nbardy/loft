// SPDX-License-Identifier: Apache-2.0
// STORMWALL's side of the stdlib/crowd contract: the clock, the camera, the
// valley, the muster of 100,000 soldiers, the melee's members and the light
// they stand in. Metres. +X east along the wall, +Y up, +Z north. The wall's
// outer face is Z = 0 and the valley runs south. Every function here is
// closed-form in time; the state (the melee and the pressure field) lives in
// stdlib tables, so a frame of this scene depends on the frames before it.

const SW_DUEL: vec3f = vec3f(0.0, 0.0, -140.0);
const SW_BREACH: vec3f = vec3f(60.0, 0.0, 0.0);
const SW_BLAST_T: f32 = 9.0;
const SW_SHOT: f32 = 12.0;
// Time comparisons at a beat add this, so a float a hair under the beat still lands on it.
const SW_EPS: f32 = 1e-4;

// The live sim_time parameter sets the shot's time. Below zero the host clock
// loops it; each wrap jumps back 12 s, which restarts the melee.
fn crowd_time() -> f32 {
    let s = {{CLOCK}}();
    if s < 0.0 { return fract(frame.eye.w / SW_SHOT) * SW_SHOT; }
    return s;
}

// ---- Camera: six keys, xyz and focal length in millimetres on a 36 x 20.25 mm gate.
const SW_KEY_T = array<f32, 6>(0.0, 2.4, 5.0, 8.0, 9.0, 12.0);
const SW_KEY_EYE = array<vec4f, 6>(
    vec4f(-3.6, 1.5, -142.4, 85.0), vec4f(-4.2, 1.7, -143.6, 85.0), vec4f(-14.0, 14.0, -168.0, 40.0),
    vec4f(-62.0, 58.0, -285.0, 28.0), vec4f(-74.0, 66.0, -313.0, 24.0), vec4f(-80.0, 70.0, -327.0, 24.0));
// Look-at, then the f-number.
const SW_KEY_AT = array<vec4f, 6>(
    vec4f(0.0, 1.6, -140.0, 2.0), vec4f(0.0, 1.6, -140.0, 2.0), vec4f(8.0, 1.0, -128.0, 5.6),
    vec4f(48.0, 12.0, -30.0, 5.6), vec4f(60.0, 22.0, 0.0, 5.6), vec4f(60.0, 25.0, 0.0, 5.6));

// Harmonic-mean tangents (Fritsch-Carlson). The uniform Catmull-Rom tangent at
// the second key is the fast pull-back's, and it swings the nearly still first
// segment 1.8 m through the duel. The harmonic mean cannot overshoot.
fn sw_tangent(a: vec4f, b: vec4f) -> vec4f {
    return select(vec4f(0), 2.0 * a * b / (a + b), a * b > vec4f(0));
}
fn sw_spline(keys: array<vec4f, 6>, t: f32) -> vec4f {
    var k = keys;
    var times = SW_KEY_T;
    var i = 0;
    for (var j = 1; j < 5; j++) { if t >= times[j] { i = j; } }
    let t0 = times[i];
    let h = times[i + 1] - t0;
    let d = (k[i + 1] - k[i]) / h;
    var m0 = d;
    var m1 = d;
    if i > 0 { m0 = sw_tangent((k[i] - k[i - 1]) / (t0 - times[i - 1]), d); }
    if i < 4 { m1 = sw_tangent(d, (k[i + 2] - k[i + 1]) / (times[i + 2] - times[i + 1])); }
    let u = saturate((t - t0) / h);
    let u2 = u * u;
    let u3 = u2 * u;
    return (2.0 * u3 - 3.0 * u2 + 1.0) * k[i] + (u3 - 2.0 * u2 + u) * h * m0
         + (3.0 * u2 - 2.0 * u3) * k[i + 1] + (u3 - u2) * h * m1;
}
fn sw_camera(t: f32) -> CrowdView {
    let e = sw_spline(SW_KEY_EYE, t);
    var eye = e.xyz;
    // The pressure wave covers 357 m at 343 m/s and shakes the camera at 10.05 s.
    let q = t - 10.05;
    if q > 0.0 { eye += vec3f(sin(61.0 * q), sin(47.0 * q + 1.0), sin(53.0 * q + 2.0)) * 0.45 * exp(-2.2 * q); }
    let a = sw_spline(SW_KEY_AT, t);
    var view = crowd_look(eye, a.xyz, 10.125 / e.w);
    // f/2 at 85 mm focused on the duel blurs the far crowd by 23 px. Past 5 s it is under one.
    let focal = 0.001 * e.w;
    view.blur = 0.5 * focal * focal / (a.w * max(view.focus - focal, 0.01)) * 1080.0 / 0.02025;
    return view;
}
fn crowd_view() -> CrowdView { return sw_camera(crowd_time()); }
// Focus distance in metres, focal length in metres, f-number.
fn sw_lens(t: f32) -> vec3f {
    let e = sw_spline(SW_KEY_EYE, t);
    let a = sw_spline(SW_KEY_AT, t);
    return vec3f(distance(e.xyz, a.xyz), e.w * 0.001, a.w);
}

fn crowd_field() -> CrowdField {
    return CrowdField(vec2f(-320.0, -720.0), 2.0, SW_BLAST_T, vec3f(60.0, 3.0, 6.0), 55.0, 170.0, 343.0,
        120.0, 7.0, vec2f(60.0, -6.0), vec2f(60.0, 40.0), 9.0, 20.0,
        vec3f(44.0, 0.0, 0.0), vec3f(76.0, 60.0, 18.0), vec3u(10u, 20u, 6u), 0.6875);
}

// ---- Ground. The stream leaves the culvert at the breach and runs through the duel.
const SW_STREAM_U: vec2f = vec2f(-0.39392, -0.91915);
const SW_STREAM_N: vec2f = vec2f(0.91915, -0.39392);
// Signed lateral distance to the centreline, then distance along it from the culvert.
fn sw_stream(p: vec2f) -> vec2f {
    let d = p - SW_BREACH.xz;
    let s = dot(d, SW_STREAM_U);
    let wander = 4.0 * sin(0.045 * s + 0.6) * smoothstep(10.0, 60.0, s) * smoothstep(0.0, 25.0, abs(s - 152.32));
    return vec2f(dot(d, SW_STREAM_N) - wander, s);
}
// The ford: a soldier's slot leaves the stream bed and the duel's ring. Both maps
// squeeze a wide band evenly instead of piling the displaced onto the edge: 20 m
// either side of the stream closes up by a fifth to clear a 3.4 m half-channel,
// and 16 m around the duel clears a 5.5 m ring.
// M1 applied this in crowd_terrain. The pressure field holds every cell the
// terrain pushes more than a metre at 8, so that laid a blocked band 28 m wide
// through the vanguard, and the field's per-cell gradient pushed ~1,100 soldiers
// along its edges by the full 1.2 m and made them jump as they crossed cells
// (audit_100k.py --compare-m1-terrain). Applied to the slot, the layout is the
// same and the only blocked ground left is the wall and the cliffs.
fn sw_ford(p: vec2f) -> vec2f {
    var q = p;
    let st = sw_stream(q);
    if st.y > 2.0 && abs(st.x) < 20.0 {
        let bank = select(-1.0, 1.0, st.x >= 0.0) * (3.4 + 0.83 * abs(st.x));
        q += SW_STREAM_N * (bank - st.x);
    }
    let from_duel = q - SW_DUEL.xz;
    let r = length(from_duel);
    if r < 16.0 {
        q = SW_DUEL.xz + from_duel / max(r, 0.01) * (5.5 + 0.65625 * r);
    }
    return q;
}
// Soldiers stop at the intact wall and the cliffs, and may cross the wall line
// only through the breach.
fn crowd_terrain(p: vec2f, t: f32) -> CrowdTerrain {
    var q = p;
    if !(t > SW_BLAST_T && abs(q.x - SW_BREACH.x) < 10.5) { q.y = min(q.y, -2.5); }
    q.x = clamp(q.x, -312.0, 312.0);
    return CrowdTerrain(q - p, 0.0);
}

// ---- The melee. clash_physics takes over the four front ranks of each army:
// citadel field ids 8..2007 (500 files x 4 ranks), then vanguard ids
// 16004..18243 (560 files x 4 ranks), 4,240 in all. The heroes 0..7 stay
// scripted and stateless. crowd_muster sets CROWD_STATEFUL on exactly these ids
// by the same rank rule, and audit_100k.py checks that the two agree.
const SW_MEMBER_RANKS: u32 = 4u;
const SW_MEMBERS_CITADEL: u32 = 2000u;
fn clash_member(slot: u32) -> u32 {
    if slot < SW_MEMBERS_CITADEL { return 8u + slot; }
    return 16004u + slot - SW_MEMBERS_CITADEL;
}

// ---- Muster. The contact seam: the citadel holds the west at Z = -140 and the
// vanguard's wedge has driven the east flank back to within 33 m of the wall.
fn sw_seam_base(x: f32) -> f32 {
    return -140.0 + 85.0 * smoothstep(8.0, 48.0, x) * (1.0 - 0.30 * smoothstep(160.0, 300.0, x))
         + 22.0 * exp(-crowd_sq((x - 62.0) / 26.0));
}
// Jagged and moving, up to 10.4 m either way, and calm at the duel.
fn sw_seam_rough(x: f32, t: f32) -> f32 {
    return smoothstep(5.0, 24.0, abs(x)) * (12.0 * (crowd_noise1(x / 23.0 + 7.3) - 0.5)
        + 4.0 * (crowd_noise1(x / 5.3 + 1.9) - 0.5) + 1.6 * sin(0.7 * t + 0.031 * x) + 0.8 * sin(1.9 * t - 0.083 * x));
}
// How much of the seam's roughness a rank `depth` metres behind the front follows.
// The fade is 40 m long because it must outrun the roughness: at most 10.4 m is
// taken up over 40 m, so ranks close by 39 % at worst and never fold over.
fn sw_seam_follow(depth: f32) -> f32 { return 1.0 - smoothstep(0.0, 40.0, depth); }

fn sw_muster_none() -> CrowdMuster {
    return CrowdMuster(vec3f(0), 0.0, vec2f(0, 1), CROWD_VANGUARD, 0u, 0u, CROWD_NONE, 0.0, CROWD_NONE, -1.0, 0u);
}

// Agents 0 and 1 duel in the stream. Blades meet at 0.4, 1.2 and 2.0 s, then lock.
// Agents 2..7 are three free pairs behind them along the lens axis.
fn sw_hero(id: u32, t: f32) -> CrowdMuster {
    var m = sw_muster_none();
    m.flags = CROWD_HERO;
    if id < 2u {
        let knight = id == 0u;
        m.faction = select(CROWD_VANGUARD, CROWD_CITADEL, knight);
        m.kind = select(2u, 0u, knight);
        m.pos = SW_DUEL + vec3f(select(-0.05, 0.05, knight), -0.12, select(-0.62, 0.62, knight));
        m.front = vec2f(0.0, select(1.0, -1.0, knight));
        if t < 3.0 {
            m.flags |= CROWD_SCRIPTED;
            let cycle = CROWD_IMPACT + (t - 0.4 + SW_EPS) / 0.8;
            let turn = i32(floor(cycle));
            m.cue_phase = select(fract(cycle), 0.47, t > 2.04);
            // The berserker strikes on the first and third contact, the knight on the second.
            let striker = ((turn & 1) == 0) != knight;
            m.cue_state = select(CROWD_ENGAGE, select(CROWD_PARRY, CROWD_STRIKE, striker), m.cue_phase < 0.6);
            m.cue_foe = 1u - id;
            let age = (fract(cycle) - CROWD_IMPACT) * 0.8;
            if striker && age >= 0.0 && turn >= 0 && turn <= 2 { m.clash_age = age; m.clash_sparks = 400u; }
        }
        return m;
    }
    let k = (id - 2u) % 3u;
    let citadel = id < 5u;
    let along = array(5.0, 7.5, 4.2)[k];
    let across = array(1.4, -1.5, -1.7)[k];
    let turn = array(0.3, 1.2, 2.2)[k];
    let axis = vec2f(sin(turn), cos(turn));
    let p = SW_DUEL.xz + vec2f(0.832, 0.555) * along + vec2f(0.555, -0.832) * across + axis * select(-0.62, 0.62, citadel);
    m.pos = vec3f(p.x, 0.0, p.y);
    m.front = axis * select(1.0, -1.0, citadel);
    m.faction = select(CROWD_VANGUARD, CROWD_CITADEL, citadel);
    m.kind = select(k, k % 2u, citadel);
    return m;
}

// Ids: 0..7 heroes (four per side), 8..14503 citadel field (500 files x 29 ranks),
// 14504..16003 wall-walk (500 x 3), 16004..99999 vanguard (560 files x 150 ranks).
// That is 16,000 citadel and 84,000 vanguard.
fn crowd_muster(id: u32, t: f32) -> CrowdMuster {
    if id < 8u { return sw_hero(id, t); }
    var m = sw_muster_none();
    if id < 14504u {
        let slot = id - 8u;
        let file = slot % 500u;
        let rank = slot / 500u;
        var x = -300.0 + (f32(file) + 0.5) * 1.2 + (crowd_rand(id, 1u) - 0.5) * 0.16;
        let base = sw_seam_base(x);
        // Two bodies: 18 ranks of line at 1.5 m, then 11 ranks of reserve 62 m back.
        // Where the wedge has pressed them against the wall they close into one
        // crowded block and lose order.
        let room = min(base + 79.5, -14.0) - base - 0.75;
        let crowding = 1.0 - saturate((room - 30.0) / 48.75);
        let ordered = select(62.0 + 1.6 * f32(rank - 18u), 1.5 * f32(rank), rank < 18u);
        let behind = mix(ordered, room * f32(rank) / 28.0, crowding);
        let rough = sw_seam_rough(x, t);
        let front = base + rough + 0.75;
        x += (crowd_rand(id, 3u) - 0.5) * 0.9 * crowding;
        let z = base + 0.75 + sw_seam_follow(behind) * rough + behind
              + (crowd_rand(id, 2u) - 0.5) * (0.14 + 0.9 * crowding);
        let slot_xz = sw_ford(vec2f(x, z));
        m.pos = vec3f(slot_xz.x, 0.0, slot_xz.y);
        m.depth = z - front;
        m.front = vec2f(0.0, -1.0);
        m.faction = CROWD_CITADEL;
        m.kind = select(u32(crowd_rand(id, 4u) < 0.5), 2u, rank >= 20u);
        if rank < 6u { m.kind = 1u; }
        if rank < 2u { m.kind = 0u; }
        // Ordered fire: a torch every sixth file in three ranks, a banner every 24th in two.
        if (rank == 3u || rank == 12u || rank == 22u) && file % 6u == 0u { m.flags |= CROWD_TORCH; }
        if (rank == 6u || rank == 16u) && file % 24u == 12u { m.kind = 3u; m.flags = CROWD_BANNER; }
        if rank < SW_MEMBER_RANKS { m.flags |= CROWD_STATEFUL; }
        return m;
    }
    if id < 16004u {
        let slot = id - 14504u;
        let file = slot % 500u;
        let row = slot / 500u;
        let x = -309.0 + f32(file) * 1.24;
        // The wall-walk is 60 m up. The tower roofs are at 91 m.
        let on_tower = abs(x - 100.0 * clamp(round(x / 100.0), -3.0, 3.0)) < 11.0;
        m.pos = vec3f(x, select(60.0, 91.0, on_tower), 2.0 + f32(row) * 1.7);
        m.depth = 99.0;
        m.front = vec2f(0.0, -1.0);
        m.faction = CROWD_CITADEL;
        m.kind = 2u;
        m.flags = CROWD_ON_WALL | select(0u, CROWD_TORCH, row == 2u && file % 10u == 0u);
        return m;
    }
    let slot = id - 16004u;
    let file = slot % 560u;
    let rank = slot / 560u;
    let rr = f32(rank) / 149.0;
    // Ranks open with depth: 0.92 m at the press, 7.4 m at the rear, 538 m in all.
    let d0 = 0.75 + 0.92 * f32(rank) + 400.0 * pow(rr, 2.4);
    let spacing = 0.92 + 6.443 * pow(rr, 1.4);
    let loose = smoothstep(0.0, 3.0, f32(rank));
    // The horde closes up at 1 m/s behind a front that holds.
    var d = d0 - 1.0 * t * smoothstep(8.0, 90.0, d0) + (crowd_rand(id, 2u) - 0.5) * mix(0.25, 0.9 * spacing, loose);
    var x = (f32(file) - 279.5) * 1.04 * mix(1.0, 0.83, smoothstep(60.0, 300.0, d0))
          + (crowd_rand(id, 1u) - 0.5) * 0.9 * (1.0 + min(d0 / 40.0, 2.5)) * loose;
    // Warbands: a slow warp bunches the files and ranks away from the front.
    let warp = smoothstep(15.0, 80.0, d0);
    let zq = -140.0 - d;
    x += 5.0 * warp * sin(0.043 * zq + 1.7 * sin(0.021 * x));
    d += 4.0 * warp * sin(0.052 * x + 0.9 * sin(0.031 * zq));
    let slot_xz = sw_ford(vec2f(x, sw_seam_base(x) + sw_seam_follow(d0) * sw_seam_rough(x, t) - d));
    m.pos = vec3f(slot_xz.x, 0.0, slot_xz.y);
    m.depth = d - 0.75;
    m.front = vec2f(0.0, 1.0);
    m.faction = CROWD_VANGUARD;
    let pick = crowd_rand(id, 4u);
    m.kind = select(select(0u, 1u, pick < 0.25), 2u, pick < 0.08);
    if rank < 7u { m.kind = u32(pick < 0.5); }
    if rank < 2u { m.kind = select(0u, 3u, pick < 0.35); }
    // Chaotic fire: one torch in 25, anywhere behind the front rank.
    if rank >= 1u && crowd_rand(id, 7u) < 0.04 { m.flags |= CROWD_TORCH; }
    if rank < SW_MEMBER_RANKS { m.flags |= CROWD_STATEFUL; }
    return m;
}

// ---- Light. Three sources: a dim 9000 K storm sky, 1900 K fire, and the two
// reveals (lightning at 6.2 s, the blast at 9.0 s). Values are scene-linear with
// mid-grey under the sky alone at 0.064, 1.5 EV under key.
const SW_SKY_E: vec3f = vec3f(0.15, 0.20, 0.28);
const SW_GROUND_E: vec3f = vec3f(0.030, 0.030, 0.035);
const SW_FIRE: vec3f = vec3f(1.0, 0.42, 0.12);
// Toward the bolt: north, behind the wall, 25 degrees up.
const SW_BOLT_DIR: vec3f = vec3f(-0.2991, 0.4187, 0.8574);

// Three frames at 60 Hz (full, dim, bright), then an afterglow.
fn sw_lightning(t: f32) -> f32 {
    let k = floor((t - 6.2 + SW_EPS) * 60.0);
    if k < 0.0 || k > 14.0 { return 0.0; }
    if k < 3.0 { return array(1.0, 0.3, 0.85)[i32(k)]; }
    return 0.12 * exp(-0.45 * (k - 3.0));
}
fn sw_blast_age(t: f32) -> f32 { return t - SW_BLAST_T + SW_EPS; }
fn sw_blast_pos(t: f32) -> vec3f { return vec3f(60.0, 12.0 + 8.0 * clamp(t - SW_BLAST_T, 0.0, 3.0), -4.0); }
fn sw_blast_power(t: f32) -> f32 {
    let a = sw_blast_age(t);
    if a < 0.0 { return 0.0; }
    return 70000.0 * exp(-a / 0.6) + 9000.0 * exp(-a / 3.0);
}
// White core cooling through orange to red.
fn sw_blast_color(t: f32) -> vec3f {
    let a = sw_blast_age(t);
    return mix(mix(vec3f(1.0, 0.92, 0.80), vec3f(1.0, 0.45, 0.12), smoothstep(0.0, 0.8, a)),
               vec3f(1.0, 0.25, 0.05), smoothstep(0.8, 2.5, a));
}

struct SwLight { pos: vec3f, power: vec3f, soft: f32 }
// 0..2 the command beacons (porcelain, cobalt, gold), 3 the fuse in the culvert,
// 4..5 torches behind the duel, 6 the flash of a blade contact.
const SW_LIGHTS: i32 = 7;
fn sw_light(i: i32, t: f32) -> SwLight {
    if i == 0 { return SwLight(vec3f(-22.0, 9.5, -112.0), vec3f(1.0, 0.97, 0.90) * 300.0, 4.0); }
    if i == 1 { return SwLight(vec3f(-150.0, 9.5, -104.0), vec3f(0.15, 0.35, 1.0) * 300.0, 4.0); }
    if i == 2 { return SwLight(vec3f(48.0, 9.5, -196.0), vec3f(1.0, 0.72, 0.20) * 300.0, 4.0); }
    if i == 3 {
        // A blue-white sputter that grows through the last second before the blast.
        let fuse = smoothstep(8.0, 9.0, t) * f32(t < SW_BLAST_T) * (0.6 + 0.4 * sin(71.0 * t) * sin(23.0 * t));
        return SwLight(vec3f(60.0, 2.2, -1.0), vec3f(0.6, 0.8, 1.0) * 80.0 * fuse, 1.0);
    }
    if i == 4 { return SwLight(SW_DUEL + vec3f(2.6, 2.4, 3.2), SW_FIRE * 22.0 * (0.8 + 0.2 * sin(13.0 * t)), 0.5); }
    if i == 5 { return SwLight(SW_DUEL + vec3f(-1.2, 2.2, 4.2), SW_FIRE * 16.0 * (0.8 + 0.2 * sin(17.0 * t + 2.0)), 0.5); }
    var age = 9.0;
    for (var k = 0; k < 3; k++) {
        let since = t - (0.4 + 0.8 * f32(k)) + SW_EPS;
        if since >= 0.0 { age = min(age, since); }
    }
    return SwLight(SW_DUEL + vec3f(0.0, 1.45, 0.0), vec3f(1.0, 0.8, 0.5) * 60.0 * exp(-age / 0.06), 0.2);
}

// Sky radiance without cloud detail, for reflections and fog.
fn sw_sky_soft(rd: vec3f, t: f32) -> vec3f {
    var c = mix(vec3f(0.085, 0.100, 0.125), vec3f(0.028, 0.034, 0.045), pow(saturate(rd.y), 0.45));
    c = mix(vec3f(0.012, 0.011, 0.010), c, smoothstep(-0.08, 0.0, rd.y));
    return c + vec3f(1.6, 1.9, 2.3) * sw_lightning(t) * (0.25 + 0.75 * saturate(dot(rd, SW_BOLT_DIR))) * smoothstep(-0.05, 0.1, rd.y);
}

// Whether light crossing the wall's mid-plane (Z = 9) at (x, y) gets past it:
// over the wall or a tower, or through the breach.
fn sw_wall_open(x: f32, y: f32, t: f32) -> f32 {
    let tower = abs(x - 100.0 * clamp(round(x / 100.0), -3.0, 3.0)) < 11.0;
    var lit = smoothstep(-2.0, 2.0, y - select(60.0, 91.0, tower));
    if t >= SW_BLAST_T { lit = max(lit, 1.0 - smoothstep(-2.0, 2.0, abs(x - 60.0) - mix(11.0, 16.0, saturate(y / 60.0)))); }
    return lit;
}
// The bolt is north of the wall: it reaches the valley over the wall or through the breach.
fn sw_wall_light(p: vec3f, t: f32) -> f32 {
    if p.z > 9.0 { return 1.0; }
    let s = (9.0 - p.z) / SW_BOLT_DIR.z;
    return sw_wall_open(p.x + s * SW_BOLT_DIR.x, p.y + s * SW_BOLT_DIR.y, t);
}
// The blast is south of it: it reaches the keep and the town the same two ways.
fn sw_blast_reach(p: vec3f, from_p: vec3f, t: f32) -> f32 {
    if p.z < 18.0 { return 1.0; }
    let s = (9.0 - p.z) / (from_p.z - p.z);
    let cross_at = mix(p, from_p, s);
    return sw_wall_open(cross_at.x, cross_at.y, t);
}

// GGX distribution times the cosine, with the visibility term taken as one.
fn sw_spec(n: vec3f, v: vec3f, l: vec3f, rough: f32) -> f32 {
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
    var e = mix(SW_GROUND_E, SW_SKY_E, up) * s.ao;
    var spec = sw_sky_soft(reflect(-s.v, s.n), t) * fresnel * crowd_sq(1.0 - s.rough) * s.ao;
    let bolt = sw_lightning(t);
    if bolt > 0.0 {
        let radiance = vec3f(9.0, 10.5, 12.0) * bolt * sw_wall_light(s.p, t);
        e += radiance * saturate(dot(s.n, SW_BOLT_DIR));
        spec += radiance * fresnel * sw_spec(s.n, s.v, SW_BOLT_DIR, s.rough);
    }
    e += SW_FIRE * 1.3 * s.torch * (0.6 + 0.4 * up);
    let power = sw_blast_power(t);
    if power > 0.0 {
        let blast = sw_blast_pos(t);
        let d = blast - s.p;
        let d2 = dot(d, d);
        let l = d * inverseSqrt(d2);
        let radiance = sw_blast_color(t) * power / (d2 + 400.0) * s.blast_vis * sw_blast_reach(s.p, blast, t);
        e += radiance * saturate(dot(s.n, l));
        spec += radiance * fresnel * sw_spec(s.n, s.v, l, s.rough);
    }
    // The far tier keeps the beacons and the fuse and drops the duel's own lights.
    let count = select(SW_LIGHTS, 4, s.tier == 3u);
    for (var i = 0; i < count; i++) {
        let light = sw_light(i, t);
        let d = light.pos - s.p;
        let d2 = dot(d, d);
        let l = d * inverseSqrt(d2);
        let radiance = light.power / (d2 + light.soft);
        e += radiance * saturate(dot(s.n, l));
        spec += radiance * fresnel * sw_spec(s.n, s.v, l, s.rough);
    }
    return s.albedo * (1.0 - s.metal) * e + spec + s.emissive;
}

// ---- Haze: ground fog with a 12 m e-fold height.
const SW_FOG_SIGMA: f32 = 0.012;
const SW_FOG_H: f32 = 12.0;
fn sw_fog_depth(ro: vec3f, rd: vec3f, len: f32) -> f32 {
    let k = rd.y / SW_FOG_H;
    let base = SW_FOG_SIGMA * exp(-max(ro.y, 0.0) / SW_FOG_H);
    if abs(k) < 1e-4 { return base * len; }
    return base * (1.0 - exp(-k * len)) / k;
}
fn crowd_haze(V: CrowdView, p: vec3f) -> f32 {
    let d = p - V.eye;
    let len = length(d);
    return exp(-sw_fog_depth(V.eye, d / max(len, 1e-3), len));
}
