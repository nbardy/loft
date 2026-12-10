// SPDX-License-Identifier: Apache-2.0
// A stateful melee laid over part of a stdlib/crowd army. The scene names which
// soldiers are members (clash_member); each keeps a position, a velocity, a
// stun clock, health and a blade with its own angle and angular velocity, and
// all of it persists from frame to frame.
//
//   bodies   overlap is pushed apart and normal velocity is exchanged, so a
//            blow travels back through the ranks behind the man who took it
//   blades   a blade is a 1 m segment swung about the hand. Two blades
//            closer than 7 cm are in contact (18 cm when a guard meets a
//            strike): both recoil, a hard contact throws sparks, and a
//            strike into a guard breaks it one time in three
//   wounds   a striking blade within 34 cm of a body's axis lands once per swing:
//            health, a stagger, and a shove along the blade's travel. At zero
//            health the soldier is down and stays where he fell
//   order    a soft spring to the soldier's muster slot keeps the line a line
//
// This is state, so a frame depends on the frames before it. The first frame,
// and any frame more than 0.25 s from the last or earlier than it, restarts
// every member from the crowd's stateless row for that time. To capture a
// still, step the same instance through the preceding frames.
//
// Thread order cannot change a step: sums are integers at 1/4096 and every
// choice among neighbours is the strongest, then the lowest slot.
{{ROWS}}
{{FIELD}}

const MEMBERS: u32 = {{MEMBERS}}u;
const SPARKS: u32 = {{SPARKS}}u;
// The melee's own grid: cells twice the crowd's (4 m for a 2 m crowd grid), so
// the 3x3 block round a member holds everything a 1 m blade can reach. It is
// indexed directly. A hash would fold mirrored cells into one bucket.
const CELLS_W: u32 = ({{GRID_W}}u + 1u) / 2u;
const CELLS_H: u32 = ({{GRID_H}}u + 1u) / 2u;
const CELL_CAP: u32 = 32u;
const EVENTS: u32 = 256u;
const BODY: f32 = 0.38;
const BLADE: f32 = 1.0;
const GUARD_AT: f32 = -0.4;
// Blades touch inside PARRY. A guard reaches GUARD_REACH for a blade that is
// striking at it: the stand-in for the defender moving his blade to meet it.
const PARRY: f32 = 0.07;
const GUARD_REACH: f32 = 0.18;
// A striking blade this close to a torso's axis has landed.
const HIT: f32 = 0.34;
const SPARK_LIFE: f32 = 0.55;

const MODE_GUARD: u32 = 0u;
const MODE_WINDUP: u32 = 1u;
const MODE_STRIKE: u32 = 2u;
const MODE_RECOVER: u32 = 3u;
const MODE_DOWN: u32 = 4u;

// 64 B. vel = (vx, vz, seconds of stun left, health). blade = (angle, angular
// velocity, seconds until the next attack, unused). bits = (mode | swing serial << 8
// | touching << 16, crowd id, last blow taken as slot << 8 | serial, foe slot).
struct ClashRow { pos_yaw: vec4f, vel: vec4f, blade: vec4f, bits: vec4u }
struct ClashEvent { pos_time: vec4f, axis_power: vec4f }

@group(1) @binding(0) var<storage, read> AgentsA: array<AgentRow>;
@group(1) @binding(1) var<storage, read_write> AgentsB: array<AgentRow>;
@group(1) @binding(2) var<storage, read_write> ClashAgents: array<ClashRow>;
@group(1) @binding(3) var<storage, read_write> ClashNext: array<ClashRow>;
@group(1) @binding(4) var<storage, read_write> ClashCells: array<atomic<u32>>;
@group(1) @binding(5) var<storage, read_write> ClashCellIds: array<u32>;
// 0 time stamp + 1 (f32 bits), 1 this frame's dt (f32 bits), 2 restart flag, 3 event cursor, 4 members dropped by a full cell, 5 frame sequence counter for additive audio contact capture.
@group(1) @binding(6) var<storage, read_write> ClashState: array<atomic<u32>>;
@group(1) @binding(7) var<storage, read_write> ClashEvents: array<ClashEvent>;
@group(1) @binding(8) var<storage, read_write> SparkEmitQueue: array<SparkRow>;
@group(1) @binding(9) var<storage, read_write> CrowdCounters: array<atomic<u32>>;

@compute @workgroup_size(1) fn clash_begin() {
    let t = crowd_time();
    let last = bitcast<f32>(atomicLoad(&ClashState[0])) - 1.0;
    let restart = last < 0.0 || abs(t - last) > 0.25 || t < last - 1e-4;
    atomicStore(&ClashState[1], bitcast<u32>(select(clamp(t - last, 0.0, 0.05), 0.0, restart)));
    atomicStore(&ClashState[2], u32(restart));
    atomicStore(&ClashState[0], bitcast<u32>(t + 1.0));
    atomicAdd(&ClashState[5], 1u);
    // Contacts recorded on a timeline that has been left must not throw sparks on this one.
    if restart {
        for (var i = 0u; i < EVENTS; i++) { ClashEvents[i].axis_power.w = 0.0; }
    }
}

// Members off the grid's edge share its outermost cells.
fn clash_cell(p: vec2f) -> vec2i {
    let F = crowd_field();
    return clamp(vec2i(floor((p - F.grid_origin) / (2.0 * F.cell))), vec2i(0), vec2i(i32(CELLS_W) - 1, i32(CELLS_H) - 1));
}
fn clash_bucket(c: vec2i) -> u32 { return u32(c.y) * CELLS_W + u32(c.x); }
@compute @workgroup_size(64) fn clash_clear(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x < CELLS_W * CELLS_H { atomicStore(&ClashCells[gid.x], 0u); }
}
@compute @workgroup_size(64) fn clash_bin(@builtin(global_invocation_id) gid: vec3u) {
    let k = gid.x;
    if k >= MEMBERS || atomicLoad(&ClashState[2]) != 0u { return; }
    let bucket = clash_bucket(clash_cell(ClashAgents[k].pos_yaw.xz));
    let slot = atomicAdd(&ClashCells[bucket], 1u);
    if slot < CELL_CAP { ClashCellIds[bucket * CELL_CAP + slot] = k; } else { atomicAdd(&ClashState[4], 1u); }
}

struct ClashSegment { a: vec3f, b: vec3f }
// The blade: 1 m from the sword hand at `angle` from straight ahead. Wound back
// it is raised over the shoulder (86 degrees), clear of the next file, and it
// comes down to 14 degrees as it swings through.
fn clash_blade(row: ClashRow) -> ClashSegment {
    let yaw = row.pos_yaw.w;
    let hand = row.pos_yaw.xyz + crowd_rot_y(vec3f(0.28, 1.25, 0.22), yaw);
    let angle = row.blade.x;
    let lift = 0.25 + 1.25 * smoothstep(0.3, 1.15, angle);
    return ClashSegment(hand, hand + crowd_rot_y(vec3f(sin(angle) * cos(lift), sin(lift), cos(angle) * cos(lift)), yaw) * BLADE);
}
// Closest points of two segments (Ericson, Real-Time Collision Detection 5.1.9): xyz midpoint, w distance.
fn clash_closest(p: ClashSegment, q: ClashSegment) -> vec4f {
    let d1 = p.b - p.a;
    let d2 = q.b - q.a;
    let r = p.a - q.a;
    let a = dot(d1, d1);
    let e = dot(d2, d2);
    let f = dot(d2, r);
    let c = dot(d1, r);
    let b = dot(d1, d2);
    let denom = a * e - b * b;
    var s = select(0.0, clamp((b * f - c * e) / max(denom, 1e-9), 0.0, 1.0), denom > 1e-9);
    var t = (b * s + f) / max(e, 1e-9);
    if t < 0.0 { t = 0.0; s = clamp(-c / max(a, 1e-9), 0.0, 1.0); }
    else if t > 1.0 { t = 1.0; s = clamp((b - c) / max(a, 1e-9), 0.0, 1.0); }
    let c1 = p.a + d1 * s;
    let c2 = q.a + d2 * t;
    return vec4f(0.5 * (c1 + c2), distance(c1, c2));
}
fn clash_torso(row: ClashRow) -> ClashSegment {
    return ClashSegment(row.pos_yaw.xyz + vec3f(0, 0.35, 0), row.pos_yaw.xyz + vec3f(0, 1.65, 0));
}
// Weapon extension for the rig: 0 wound back, 1 at full reach, easing off on the follow-through.
fn clash_reach(angle: f32) -> f32 {
    let reach = select(mix(1.0, 0.4, saturate(-angle / 0.85)), mix(1.0, -0.5, saturate(angle / 1.15)), angle >= 0.0);
    return (reach + 0.5) / 1.5;
}

fn clash_start(id: u32, slot: u32) -> ClashRow {
    let anchor = AgentsA[id];
    let down = anchor.sm.y == CROWD_FALLEN;
    return ClashRow(anchor.pos_yaw, vec4f(0.0, 0.0, 0.0, select(1.0, 0.0, down)),
        vec4f(GUARD_AT, 0.0, 0.3 + 1.5 * crowd_rand(id, 71u), 0.0),
        vec4u(select(MODE_GUARD, MODE_DOWN, down), id, CROWD_NONE, CROWD_NONE));
}

@compute @workgroup_size(64) fn clash_step(@builtin(global_invocation_id) gid: vec3u) {
    let k = gid.x;
    if k >= MEMBERS { return; }
    let id = clash_member(k);
    if atomicLoad(&ClashState[2]) != 0u { ClashNext[k] = clash_start(id, k); return; }
    let dt = 0.5 * bitcast<f32>(atomicLoad(&ClashState[1]));
    var me = ClashAgents[k];
    if dt <= 0.0 { ClashNext[k] = me; return; }
    let anchor = AgentsA[id];
    // The blast and the breach surge are the crowd's closed forms. A member caught in them follows.
    if anchor.sm.y == CROWD_SURGE || anchor.sm.y == CROWD_STAGGER || (anchor.sm.y == CROWD_FALLEN && (me.bits.x & 0xffu) != MODE_DOWN) {
        me.pos_yaw = anchor.pos_yaw;
        me.vel = vec4f(anchor.vel_hp.xy, me.vel.z, select(me.vel.w, 0.0, anchor.sm.y == CROWD_FALLEN));
        me.bits.x = select(me.bits.x, MODE_DOWN, anchor.sm.y == CROWD_FALLEN);
        ClashNext[k] = me;
        return;
    }
    var mode = me.bits.x & 0xffu;
    var serial = (me.bits.x >> 8u) & 0xffu;
    let was_touching = ((me.bits.x >> 16u) & 1u) != 0u;
    let frame_tag = (atomicLoad(&ClashState[5]) % 2047u) + 1u;
    let same_frame = ((me.bits.x >> 19u) & 0x7ffu) == frame_tag;
    var blow_power = select(0.0, me.blade.w, same_frame);
    var audio_bits = select(0u, (me.bits.x >> 17u) & 3u, same_frame);
    let faction = anchor.sm.x & 0xffu;
    let down = mode == MODE_DOWN;
    let my_blade = clash_blade(me);
    let my_torso = clash_torso(me);

    var shove = vec2i(0);          // metres at 1/4096
    var knock = vec2i(0);          // metres per second at 1/4096
    var foe = CROWD_NONE;
    var foe_mm = 0xffffffffu;
    var parry_key = 0u;            // strongest blade contact: closing speed mm/s << 12 | 4095 - (slot & 4095)
    var parry_slot = CROWD_NONE;
    var blow_key = 0u;             // strongest blow taken
    var blow_slot = CROWD_NONE;
    var landed = false;
    let c = clash_cell(me.pos_yaw.xz);
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let cc = c + vec2i(dx, dy);
            if cc.x < 0 || cc.y < 0 || cc.x >= i32(CELLS_W) || cc.y >= i32(CELLS_H) { continue; }
            let bucket = clash_bucket(cc);
            let n = min(atomicLoad(&ClashCells[bucket]), CELL_CAP);
            for (var i = 0u; i < n; i++) {
                let j = ClashCellIds[bucket * CELL_CAP + i];
                if j == k { continue; }
                let other = ClashAgents[j];
                let other_mode = other.bits.x & 0xffu;
                if down || other_mode == MODE_DOWN { continue; }
                let d = other.pos_yaw.xz - me.pos_yaw.xz;
                let gap = length(d);
                let away = select(-d / max(gap, 1e-4), vec2f(select(-1.0, 1.0, k < j), 0.0), gap < 1e-4);
                if gap < 2.0 * BODY {
                    shove += vec2i(round(away * (2.0 * BODY - gap) * 0.5 * 4096.0));
                    // Equal masses, restitution 0.1: half the closing speed changes hands.
                    let closing = dot(other.vel.xy - me.vel.xy, away);
                    if closing > 0.0 { knock += vec2i(round(away * closing * 0.55 * 4096.0)); }
                }
                if (AgentsA[other.bits.y].sm.x & 0xffu) == faction { continue; }
                let mm = u32(gap * 1000.0);
                if mm < foe_mm || (mm == foe_mm && j < foe) { foe_mm = mm; foe = j; }
                if gap > 2.8 { continue; }
                let their_blade = clash_blade(other);
                let cross_at = clash_closest(my_blade, their_blade);
                let order = 4095u - (j & 4095u);
                let i_guard = mode == MODE_GUARD && me.vel.z <= 0.0;
                let they_guard = other_mode == MODE_GUARD && other.vel.z <= 0.0;
                let parrying = (i_guard && other_mode == MODE_STRIKE) || (they_guard && mode == MODE_STRIKE);
                if cross_at.w < select(PARRY, GUARD_REACH, parrying) {
                    // Blade speed 0.7 m from the hand.
                    let closing = 0.7 * (abs(me.blade.y) + abs(other.blade.y));
                    let key = (min(u32(closing * 1000.0), 0xfffffu) << 12u) | order;
                    if key > parry_key { parry_key = key; parry_slot = j; }
                    continue;
                }
                // Their strike reaches my body, once per swing.
                if other_mode == MODE_STRIKE && other.blade.y < -3.0 && clash_closest(their_blade, my_torso).w < HIT
                    && me.bits.z != ((j << 8u) | ((other.bits.x >> 8u) & 0xffu)) {
                    let key = (min(u32(-other.blade.y * 100.0), 0xfffffu) << 12u) | order;
                    if key > blow_key { blow_key = key; blow_slot = j; }
                }
                if mode == MODE_STRIKE && clash_closest(my_blade, clash_torso(other)).w < HIT { landed = true; }
            }
        }
    }

    var stun = max(me.vel.z - dt, 0.0);
    var health = me.vel.w;
    var angle = me.blade.x;
    var spin = me.blade.y;
    var wait = me.blade.z;
    var kick = vec2f(0);
    if parry_slot != CROWD_NONE {
        let other = ClashAgents[parry_slot];
        let closing = f32(parry_key >> 12u) / 1000.0;
        // Both blades rebound once, as they meet, and only drag while they stay crossed.
        // The lower slot of the pair reports a hard contact.
        if was_touching { spin *= 0.8; } else { spin = -0.45 * spin + 0.25 * abs(other.blade.y) * select(-1.0, 1.0, spin <= 0.0); }
        if !was_touching && closing > 3.0 && k < parry_slot {
            let at = clash_closest(my_blade, clash_blade(other));
            let slot = atomicAdd(&ClashState[3], 1u) % EVENTS;
            let axis = normalize(other.pos_yaw.xyz - me.pos_yaw.xyz + vec3f(0, 0, 1e-4));
            ClashEvents[slot] = ClashEvent(vec4f(at.xyz, crowd_time()), vec4f(axis, closing));
        }
        if mode == MODE_STRIKE { mode = MODE_RECOVER; }
        // A hard strike into a guard breaks it about one time in three.
        let their_serial = (other.bits.x >> 8u) & 0xffu;
        if mode == MODE_GUARD && (other.bits.x & 0xffu) == MODE_STRIKE && closing > 5.5
            && crowd_rand(me.bits.y, 73u + their_serial) < 0.35 {
            stun = 0.6;
            kick += normalize(me.pos_yaw.xz - other.pos_yaw.xz + vec2f(1e-4, 0)) * 1.2;
            audio_bits |= 1u;
        }
    }
    if blow_slot != CROWD_NONE {
        let other = ClashAgents[blow_slot];
        let their_blade = clash_blade(other);
        // Shoved along the blade's travel and away from the striker.
        let along = normalize(their_blade.b - their_blade.a);
        let travel = normalize(vec2f(-along.z, along.x) + vec2f(1e-4, 0)) * sign(-other.blade.y);
        kick += travel * 2.2 + normalize(me.pos_yaw.xz - other.pos_yaw.xz + vec2f(1e-4, 0)) * 1.6;
        health -= 0.34;
        stun = 0.7;
        me.bits.z = (blow_slot << 8u) | ((other.bits.x >> 8u) & 0xffu);
        blow_power = max(blow_power, max(abs(other.blade.y) * 0.7, 2.0));
        if health <= 0.0 { mode = MODE_DOWN; audio_bits |= 2u; }
    }
    if landed && mode == MODE_STRIKE { spin *= 0.3; mode = MODE_RECOVER; }

    // The sword arm: a spring to the guard or the wind-up, and a driven swing.
    var aim = GUARD_AT;
    if mode == MODE_DOWN || stun > 0.0 {
        aim = 1.0;
        if mode != MODE_DOWN { mode = MODE_GUARD; }
    } else if mode == MODE_GUARD {
        wait -= dt;
        if wait <= 0.0 && foe != CROWD_NONE && foe_mm < 1900u { mode = MODE_WINDUP; }
    } else if mode == MODE_WINDUP {
        aim = 1.15;
        if angle > 1.0 { mode = MODE_STRIKE; serial = (serial + 1u) & 0xffu; }
    } else if mode == MODE_STRIKE {
        if angle < -0.85 { mode = MODE_RECOVER; }
    } else if abs(angle - GUARD_AT) < 0.15 {
        mode = MODE_GUARD;
        wait = 0.5 + 1.2 * crowd_rand(me.bits.y, 72u + serial);
    }
    if mode == MODE_STRIKE { spin -= 38.0 * dt; } else { spin += (60.0 * (aim - angle) - 11.0 * spin) * dt; }
    angle += spin * dt;
    if angle < -1.3 || angle > 1.4 { angle = clamp(angle, -1.3, 1.4); spin = 0.0; }

    // The body: contact, blows, and a soft spring to the muster slot.
    var vel = me.vel.xy + vec2f(knock) / 4096.0 + kick;
    if mode != MODE_DOWN { vel += (6.0 * (anchor.pos_yaw.xz - me.pos_yaw.xz) - 3.0 * vel) * dt; }
    vel *= exp(-select(2.5, 6.0, mode == MODE_DOWN) * dt);
    let pos = me.pos_yaw.xz + vel * dt + vec2f(shove) / 4096.0;
    var yaw = me.pos_yaw.w;
    if mode != MODE_DOWN {
        var want = anchor.pos_yaw.w;
        if foe != CROWD_NONE { let d = ClashAgents[foe].pos_yaw.xz - pos; want = atan2(d.x, d.y); }
        let turn = atan2(sin(want - yaw), cos(want - yaw));
        yaw += clamp(turn, -4.0 * dt, 4.0 * dt);
    }
    let tag_bits = select(0u, (audio_bits << 17u) | (frame_tag << 19u), blow_power > 0.0 || audio_bits != 0u);
    ClashNext[k] = ClashRow(vec4f(pos.x, anchor.pos_yaw.y, pos.y, yaw), vec4f(vel, stun, health), vec4f(angle, spin, wait, blow_power),
        vec4u(mode | (serial << 8u) | (u32(parry_slot != CROWD_NONE) << 16u) | tag_bits, me.bits.y, me.bits.z, foe));
}

@compute @workgroup_size(64) fn clash_commit(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x < MEMBERS { ClashAgents[gid.x] = ClashNext[gid.x]; }
}

// Commit, then show each member to the renderers through its crowd row.
@compute @workgroup_size(64) fn clash_publish(@builtin(global_invocation_id) gid: vec3u) {
    let k = gid.x;
    if k >= MEMBERS { return; }
    let me = ClashNext[k];
    ClashAgents[k] = me;
    let id = me.bits.y;
    var row = AgentsB[id];
    let mode = me.bits.x & 0xffu;
    let foe = me.bits.w;
    var state = AgentsA[id].sm.y;
    var stun = saturate(me.vel.z / 0.6);
    var phase = 0u;
    var range_mm = 1400u;
    var foe_id = CROWD_NONE;
    if mode == MODE_DOWN { state = CROWD_FALLEN; stun = 1.0; }
    else if me.vel.z > 0.0 { state = CROWD_STAGGER; }
    else if foe != CROWD_NONE {
        // ClashNext, not ClashAgents: other threads of this pass are overwriting that table.
        let other = ClashNext[foe];
        let gap = distance(other.pos_yaw.xz, me.pos_yaw.xz);
        if gap < 2.4 {
            state = CROWD_SWING;
            phase = u32(saturate(clash_reach(me.blade.x)) * 65535.0);
            range_mm = min(u32(gap * 1000.0), 65535u);
            foe_id = other.bits.y;
        }
    }
    row.pos_yaw = me.pos_yaw;
    row.vel_hp = vec4f(me.vel.xy, saturate(me.vel.w), stun);
    row.sm = vec4u(row.sm.x, state, phase | (range_mm << 16u), foe_id);
    AgentsB[id] = row;
}

// Each contact of the last 0.55 s throws 4 to 12 sparks into the crowd's queue.
@compute @workgroup_size(64) fn clash_sparks(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x >= EVENTS { return; }
    let event = ClashEvents[gid.x];
    let age = crowd_time() - event.pos_time.w;
    if event.axis_power.w <= 0.0 || age < 0.0 || age >= SPARK_LIFE { return; }
    let count = min(4u + u32(event.axis_power.w), 12u);
    let first = atomicAdd(&CrowdCounters[0], count);
    let axis = event.axis_power.xyz;
    let side = normalize(cross(axis, vec3f(0, 1, 0)) + vec3f(1e-4, 0, 0));
    let seed = bitcast<u32>(event.pos_time.x) ^ bitcast<u32>(event.pos_time.w);
    let tau = age + 0.035;
    for (var i = 0u; i < count; i++) {
        let slot = first + i;
        if slot >= SPARKS { break; }
        let h = crowd_hash(seed + i * 0x9e3779b9u);
        let around = 6.2831853 * crowd_unit(h);
        let dir = normalize(side * cos(around) + vec3f(0, 0.25 + 0.9 * abs(sin(around)), 0)
                          + axis * (crowd_unit(crowd_hash(h + 1u)) - 0.5) * 0.9);
        let speed = 2.5 + 7.5 * crowd_sq(crowd_unit(crowd_hash(h + 2u)));
        let life = 0.22 + (SPARK_LIFE - 0.22) * crowd_unit(crowd_hash(h + 3u));
        let slow = exp(-2.5 * tau);
        var p = event.pos_time.xyz + dir * speed * (1.0 - slow) / 2.5 + vec3f(0, -3.9 * tau * tau, 0);
        var v = dir * speed * slow + vec3f(0, -7.8 * tau, 0);
        if p.y < 0.03 { p.y = 0.03 + (0.03 - p.y) * 0.25; v.y = abs(v.y) * 0.3; }
        SparkEmitQueue[slot] = SparkRow(vec4f(p, age), vec4f(v, saturate(1.0 - age / life)));
    }
}
