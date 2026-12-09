// SPDX-License-Identifier: Apache-2.0
// Crowd combat as a pure function of time. Each frame rebuilds every agent from
// its muster slot, hashes the result into a uniform grid, then resolves contact,
// duels and sparks from the grid. Nothing is integrated across frames, so any
// time can be rendered first and two renders of one time agree.
//
// Inherited: uniform-grid neighbour search, counter-based hashing, GPU-driven
// visible lists. Specific to this module: the stateless intent/resolve split,
// order-independent reductions (integer sums, minimum by distance then id) that
// keep the result independent of thread order, and duel clocks keyed by the pair.
{{ROWS}}
{{FIELD}}

const AGENTS: u32 = {{AGENTS}}u;
const GRID_W: u32 = {{GRID_W}}u;
const GRID_H: u32 = {{GRID_H}}u;
const CELL_CAP: u32 = {{CELL_CAP}}u;
const SPARKS: u32 = {{SPARKS}}u;
const CHUNKS: u32 = {{CHUNKS}}u;
// How many near and mid slots the cull may fill. The draws size themselves to match.
const NEAR_CAP: u32 = {{NEAR_CAP}}u;
const MID_CAP: u32 = {{MID_CAP}}u;
const USE_PRESSURE: bool = {{PRESSURE}} != 0;
const VELOCITY_DT: f32 = 0.0333333;
const SPARK_LIFE: f32 = 0.55;
// Sparks exist for the whole contact, so a frame at the impact instant shows a spray.
const SPARK_PREROLL: f32 = 0.035;

struct CrowdArgs { verts: u32, count: atomic<u32>, first_vertex: u32, base_vertex: i32, first_slot: u32 }

@group(1) @binding(0) var<storage, read_write> AgentsA: array<AgentRow>;
@group(1) @binding(1) var<storage, read_write> AgentsB: array<AgentRow>;
// Low 16 bits count agents, high 16 count torches.
@group(1) @binding(2) var<storage, read_write> CrowdCells: array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> CrowdCellIds: array<u32>;
@group(1) @binding(4) var<storage, read_write> CrowdDrawArgs: array<CrowdArgs>;
@group(1) @binding(5) var<storage, read_write> CrowdVisible: array<u32>;
@group(1) @binding(6) var<storage, read_write> SparkEmitQueue: array<SparkRow>;
// 0 sparks reserved, 1 agents dropped by a full cell, 2 one-capsule soldiers, 8.. agents per state.
@group(1) @binding(7) var<storage, read_write> CrowdCounters: array<atomic<u32>>;
@group(1) @binding(8) var<storage, read_write> WallChunks: array<WallChunkRow>;
// Crowd pressure per grid cell, f32 bits. Persistent: it relaxes a little every frame.
@group(1) @binding(9) var<storage, read_write> CrowdPressure: array<u32>;
// 0 the last frame's time + 1 (f32 bits), 1 set on a frame that does not follow it.
@group(1) @binding(10) var<storage, read_write> CrowdClock: array<u32>;

fn crowd_slot_base(tier: u32) -> u32 {
    return array(0u, CROWD_T0_CAP, CROWD_T0_CAP + CROWD_T1_CAP, CROWD_NEAR_SLOTS, CROWD_NEAR_SLOTS + AGENTS)[tier];
}
fn crowd_slot_cap(tier: u32) -> u32 {
    return array(CROWD_T0_CAP, min(NEAR_CAP, CROWD_T1_CAP), min(MID_CAP, CROWD_T2_CAP), AGENTS, CROWD_GLOW_CAP)[tier];
}

@compute @workgroup_size(64) fn crowd_clear(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i < GRID_W * GRID_H { atomicStore(&CrowdCells[i], 0u); }
    if i < 16u { atomicStore(&CrowdCounters[i], 0u); }
    if i == 0u {
        // State kept across frames (the pressure field) is only good for the next
        // frame. The first frame, a jump of over 0.25 s or a step back starts it afresh.
        let t = crowd_time();
        let last = bitcast<f32>(CrowdClock[0]) - 1.0;
        CrowdClock[1] = u32(last < 0.0 || abs(t - last) > 0.25 || t < last - 1e-4);
        CrowdClock[0] = bitcast<u32>(t + 1.0);
    }
    if i < 5u {
        CrowdDrawArgs[i].verts = 6u;
        atomicStore(&CrowdDrawArgs[i].count, 0u);
        CrowdDrawArgs[i].first_vertex = 0u;
        CrowdDrawArgs[i].base_vertex = 0;
        CrowdDrawArgs[i].first_slot = crowd_slot_base(i);
    }
}

struct CrowdIntent { pos: vec3f, state: u32, stun: f32 }

fn crowd_pressure_at(c: vec2i) -> f32 {
    let q = clamp(c, vec2i(0), vec2i(i32(GRID_W) - 1, i32(GRID_H) - 1));
    return bitcast<f32>(CrowdPressure[u32(q.y) * GRID_W + u32(q.x)]);
}
// The field between cell centres, bilinear.
fn crowd_pressure_near(F: CrowdField, p: vec2f) -> f32 {
    let g = (p - F.grid_origin) / F.cell - 0.5;
    let c = vec2i(floor(g));
    let f = g - floor(g);
    return mix(mix(crowd_pressure_at(c), crowd_pressure_at(c + vec2i(1, 0)), f.x),
               mix(crowd_pressure_at(c + vec2i(0, 1)), crowd_pressure_at(c + vec2i(1, 1)), f.x), f.y);
}
// Down the pressure gradient, at most 1.2 m: ranks spread out of a crush and
// around blocked ground. The gradient is a central difference of the bilinear
// field one cell either side, so the push is continuous as a soldier walks.
// Taken per cell it stepped at every cell edge, by up to half a metre.
fn crowd_pressure_push(F: CrowdField, p: vec2f) -> vec2f {
    if CrowdClock[1] != 0u { return vec2f(0); }
    let h = F.cell;
    let slope = vec2f(crowd_pressure_near(F, p + vec2f(h, 0.0)) - crowd_pressure_near(F, p - vec2f(h, 0.0)),
                      crowd_pressure_near(F, p + vec2f(0.0, h)) - crowd_pressure_near(F, p - vec2f(0.0, h))) / (2.0 * h);
    let push = -0.9 * slope;
    return push * min(1.0, 1.2 / max(length(push), 1e-4));
}

// The agent's position and coarse state at time t from the muster slot, the
// blast and the breach alone.
fn crowd_intent_at(id: u32, t: f32, m: CrowdMuster, F: CrowdField) -> CrowdIntent {
    var p = m.pos;
    var state = select(CROWD_ADVANCE, CROWD_HOLD, m.faction == CROWD_CITADEL);
    var stun = 0.0;
    var hop = 0.0;
    // A scripted fall or stagger takes its progress from the cue's phase, so the rig lies down or reels.
    if (m.flags & CROWD_SCRIPTED) != 0u {
        let reeling = m.cue_state == CROWD_FALLEN || m.cue_state == CROWD_STAGGER;
        return CrowdIntent(p, m.cue_state, select(0.0, saturate(m.cue_phase), reeling));
    }
    let on_wall = (m.flags & CROWD_ON_WALL) != 0u;
    let tb = t - F.blast_time;
    if tb >= 0.0 {
        let rel = p.xz - F.blast.xz;
        let r = length(rel);
        let dir = rel / max(r, 0.5);
        let tau = tb - r / F.shock_speed;
        if on_wall {
            // Defenders standing on the fractured section fall with it.
            if p.x > F.rubble_min.x && p.x < F.rubble_max.x {
                let v = vec3f(rel.x * 0.5, 6.0 + 8.0 * crowd_rand(id, 31u), -6.0 - 10.0 * crowd_rand(id, 32u));
                let u = min(tb, (v.y + sqrt(v.y * v.y + 19.62 * p.y)) / 9.81);
                return CrowdIntent(vec3f(p.x + v.x * u, max(p.y + v.y * u - 4.905 * u * u, 0.0), p.z + v.z * u),
                                   CROWD_FALLEN, saturate(tb / 0.3));
            }
        } else if tau > 0.0 {
            if r < F.throw_radius {
                let k = crowd_sq(1.0 - r / F.throw_radius);
                let u = min(tau / (0.5 + 1.1 * k), 1.0);
                let slide = (11.0 * k + 1.5) * (1.0 - crowd_sq(1.0 - u));
                p.x += dir.x * slide; p.z += dir.y * slide;
                hop = 12.8 * k * u * (1.0 - u);
                stun = saturate(tau / 0.25);
                state = select(CROWD_STAGGER, CROWD_FALLEN, k > 0.12);
            } else if r < F.stagger_radius {
                let s = exp(-tau / 0.7) * (1.0 - r / F.stagger_radius);
                if s > 0.04 { state = CROWD_STAGGER; stun = s; p.x += dir.x * 0.9 * s; p.z += dir.y * 0.9 * s; }
            }
        }
        // The breach is a sink: nearby vanguard leave formation and run for the gate.
        let r0 = distance(m.pos.xz, F.gate);
        if state != CROWD_FALLEN && !on_wall && m.faction == CROWD_VANGUARD && r0 < F.surge_radius
            && crowd_rand(id, 34u) < 0.8 {
            let h = crowd_rand(id, 33u);
            let go = F.blast_time + 0.6 + r0 / 60.0 + 0.8 * h;
            if t > go {
                let lateral = clamp((m.pos.x - F.gate.x) / (0.45 * F.surge_radius), -1.0, 1.0);
                let mouth = F.gate + vec2f(lateral * F.gate_half * 0.8, 0.0);
                let beyond = F.gate_exit + vec2f(lateral * F.gate_half * 0.6, 0.0);
                let run = F.surge_speed * (0.85 + 0.3 * h) * (t - go);
                let l1 = distance(p.xz, mouth);
                var q = mix(p.xz, mouth, min(run / max(l1, 0.01), 1.0));
                if run > l1 { q = mix(mouth, beyond, min((run - l1) / max(distance(mouth, beyond), 0.01), 1.0)); }
                p.x = q.x; p.z = q.y;
                state = CROWD_SURGE; stun = 0.0;
            }
        }
    }
    // Front-rank casualties fall at a hashed time and stay down.
    // A stateful overlay decides its own soldiers' fates.
    if !on_wall && (m.flags & (CROWD_HERO | CROWD_STATEFUL)) == 0u && m.depth < 2.5 && state != CROWD_FALLEN && state != CROWD_SURGE {
        let die = 2.0 + 150.0 * crowd_sq(crowd_rand(id, 35u));
        if t > die { state = CROWD_FALLEN; stun = saturate((t - die) / 0.6); }
    }
    // Heroes stand where the muster puts them. Everyone else yields to the terrain.
    if !on_wall {
        if (m.flags & CROWD_HERO) == 0u {
            let ground = crowd_terrain(p.xz, t);
            p.x += ground.push.x; p.z += ground.push.y;
            p.y = ground.height;
            // The fallen keep the push they fell with: dropping it would jump them back to their slot.
            if USE_PRESSURE {
                let spill = crowd_pressure_push(F, p.xz);
                p.x += spill.x; p.z += spill.y;
            }
        }
        p.y += hop;
    }
    return CrowdIntent(p, state, stun);
}

@compute @workgroup_size(64) fn crowd_intent(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id >= AGENTS { return; }
    let t = crowd_time();
    let F = crowd_field();
    let m = crowd_muster(id, t);
    let now = crowd_intent_at(id, t, m, F);
    let before = crowd_intent_at(id, t - VELOCITY_DT, crowd_muster(id, t - VELOCITY_DT), F);
    let vel = (now.pos - before.pos) / VELOCITY_DT;
    var yaw = atan2(m.front.x, m.front.y);
    if now.state == CROWD_SURGE && dot(vel.xz, vel.xz) > 0.5 { yaw = atan2(vel.x, vel.z); }

    var flags = m.flags;
    var cell = CROWD_NONE;
    if now.state != CROWD_FALLEN && now.state != CROWD_SURGE && (flags & CROWD_ON_WALL) == 0u {
        let c = vec2i(floor((now.pos.xz - F.grid_origin) / F.cell));
        if c.x >= 0 && c.y >= 0 && c.x < i32(GRID_W) && c.y < i32(GRID_H) {
            let index = u32(c.y) * GRID_W + u32(c.x);
            let word = atomicAdd(&CrowdCells[index], 1u + select(0u, 65536u, (flags & CROWD_TORCH) != 0u));
            let slot = word & 0xffffu;
            if slot < CELL_CAP {
                CrowdCellIds[index * CELL_CAP + slot] = id;
                flags |= CROWD_GRIDDED;
                cell = index;
            } else {
                atomicAdd(&CrowdCounters[1], 1u);
            }
        }
    }
    let scripted = (flags & CROWD_SCRIPTED) != 0u;
    let phase = select(0u, u32(saturate(m.cue_phase) * 65535.0), scripted);
    let hp = saturate(1.0 - now.stun) * select(1.0, 0.0, now.state == CROWD_FALLEN);
    AgentsA[id] = AgentRow(vec4f(now.pos, yaw), vec4f(vel.x, vel.z, hp, now.stun),
        vec4u(m.faction | (m.kind << 8u), now.state, phase | (1400u << 16u), select(CROWD_NONE, m.cue_foe, scripted)),
        vec4u(crowd_hash(id), flags, cell, 0xff00u));
}

fn crowd_cell_word(F: CrowdField, p: vec2f) -> u32 {
    let c = vec2i(floor((p - F.grid_origin) / F.cell));
    if c.x < 0 || c.y < 0 || c.x >= i32(GRID_W) || c.y >= i32(GRID_H) { return 0u; }
    return atomicLoad(&CrowdCells[u32(c.y) * GRID_W + u32(c.x)]);
}

// How much of the blast light reaches an agent past the ranks standing before it.
fn crowd_blast_vis(F: CrowdField, p: vec2f) -> f32 {
    let toward = F.blast.xz - p;
    let r = length(toward);
    let dir = toward / max(r, 1.0);
    let rise = (F.light_height - 0.9) / max(r, 1.0);
    var bodies = 0.0;
    for (var k = 1; k <= 6; k++) {
        let s = f32(k) * F.cell;
        if 0.9 + s * rise > CROWD_HEIGHT || s > r { break; }
        bodies += f32(crowd_cell_word(F, p + dir * s) & 0xffffu);
    }
    return exp(-0.22 * bodies);
}

// Append count ballistic sparks of one contact. Rows past the queue's end are dropped.
fn crowd_emit(origin: vec3f, axis: vec3f, age: f32, count: u32, seed: u32) {
    let first = atomicAdd(&CrowdCounters[0], count);
    let side = normalize(cross(axis, vec3f(0, 1, 0)) + vec3f(1e-4, 0, 0));
    let tau = age + SPARK_PREROLL;
    for (var k = 0u; k < count; k++) {
        let slot = first + k;
        if slot >= SPARKS { break; }
        let h = crowd_hash(seed + k * 0x9e3779b9u);
        let ang = 6.2831853 * crowd_unit(h);
        let dir = normalize(side * cos(ang) + vec3f(0, 0.25 + 0.9 * abs(sin(ang)), 0)
                          + axis * (crowd_unit(crowd_hash(h + 1u)) - 0.5) * 0.9);
        let speed = 2.5 + 7.5 * crowd_sq(crowd_unit(crowd_hash(h + 2u)));
        let life = 0.22 + (SPARK_LIFE - 0.22) * crowd_unit(crowd_hash(h + 3u));
        // Linear drag 2.5 /s on the launch velocity, then gravity.
        let slow = exp(-2.5 * tau);
        var p = origin + dir * speed * (1.0 - slow) / 2.5 + vec3f(0, -3.9 * tau * tau, 0);
        var v = dir * speed * slow + vec3f(0, -7.8 * tau, 0);
        if p.y < 0.03 { p.y = 0.03 + (0.03 - p.y) * 0.25; v.y = abs(v.y) * 0.3; }
        SparkEmitQueue[slot] = SparkRow(vec4f(p, age), vec4f(v, saturate(1.0 - age / life)));
    }
}

@compute @workgroup_size(64) fn crowd_resolve(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id >= AGENTS { return; }
    var a = AgentsA[id];
    let t = crowd_time();
    let F = crowd_field();
    let flags = a.sf.y;
    let faction = a.sm.x & 0xffu;
    let scripted = (flags & CROWD_SCRIPTED) != 0u;
    var state = a.sm.y;
    var foe = a.sm.w;
    var best = 0xffffffffu;
    var torches = 0u;
    if (flags & CROWD_GRIDDED) != 0u {
        let c = vec2i(i32(a.sf.z % GRID_W), i32(a.sf.z / GRID_W));
        // 1/1024 m fixed point. Integer addition commutes, so thread order cannot change the sum.
        var shove = vec2i(0);
        var nearest = CROWD_NONE;
        for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
                let cc = c + vec2i(dx, dy);
                if cc.x < 0 || cc.y < 0 || cc.x >= i32(GRID_W) || cc.y >= i32(GRID_H) { continue; }
                let index = u32(cc.y) * GRID_W + u32(cc.x);
                let word = atomicLoad(&CrowdCells[index]);
                torches += word >> 16u;
                let n = min(word & 0xffffu, CELL_CAP);
                for (var k = 0u; k < n; k++) {
                    let j = CrowdCellIds[index * CELL_CAP + k];
                    if j == id { continue; }
                    let b = AgentsA[j];
                    let d = b.pos_yaw.xz - a.pos_yaw.xz;
                    let gap = length(d);
                    if gap < CROWD_SEPARATE_M {
                        let away = select(-d / max(gap, 1e-4), vec2f(select(-1.0, 1.0, id < j), 0.0), gap < 1e-4);
                        shove += vec2i(round(away * (CROWD_SEPARATE_M - gap) * 512.0));
                    }
                    if (b.sm.x & 0xffu) != faction && gap < CROWD_ENGAGE_M {
                        let mm = u32(gap * 1000.0);
                        if mm < best || (mm == best && j < nearest) { best = mm; nearest = j; }
                    }
                }
            }
        }
        if !scripted && (flags & CROWD_STATEFUL) == 0u {
            foe = nearest;
            a.pos_yaw.x += f32(shove.x) / 1024.0;
            a.pos_yaw.z += f32(shove.y) / 1024.0;
        }
    }

    var phase = a.sm.z & 0xffffu;
    if scripted {
        let m = crowd_muster(id, t);
        if m.clash_age >= 0.0 && m.clash_age < SPARK_LIFE && m.cue_foe != CROWD_NONE {
            let other = AgentsA[m.cue_foe].pos_yaw.xyz;
            let mid = 0.5 * (a.pos_yaw.xyz + other) + vec3f(0, 1.5, 0);
            crowd_emit(mid, normalize(other - a.pos_yaw.xyz), m.clash_age, m.clash_sparks, a.sf.x);
        }
        if m.cue_foe != CROWD_NONE {
            best = u32(distance(a.pos_yaw.xz, AgentsA[m.cue_foe].pos_yaw.xz) * 1000.0);
        }
    } else if foe != CROWD_NONE && (flags & CROWD_STATEFUL) == 0u && (state == CROWD_ADVANCE || state == CROWD_HOLD) {
        let other = AgentsA[foe].pos_yaw.xyz;
        let d = other.xz - a.pos_yaw.xz;
        a.pos_yaw.w = atan2(d.x, d.y);
        // Both members of a mutual pair derive the same clock, so exactly one of them strikes.
        let key = crowd_hash(min(id, foe) * 0x9e3779b9u ^ crowd_hash(max(id, foe)));
        let period = 0.9 + 0.6 * crowd_unit(key);
        let cycle = t / period + crowd_unit(crowd_hash(key + 1u));
        let turn = u32(floor(cycle));
        let f = fract(cycle);
        let striker = ((turn + u32(id > foe)) & 1u) == 0u;
        phase = u32(f * 65535.0);
        state = select(CROWD_ENGAGE, select(CROWD_PARRY, CROWD_STRIKE, striker), f < 0.6);
        let age = (f - CROWD_IMPACT) * period;
        if striker && age >= 0.0 && age < SPARK_LIFE && crowd_unit(crowd_hash(key + turn * 7919u)) < 0.22 {
            let mid = 0.5 * (a.pos_yaw.xyz + other) + vec3f(0, 1.45, 0);
            crowd_emit(mid, normalize(vec3f(d.x, 0.0, d.y) + vec3f(0, 0, 1e-4)), age, 6u, key + turn);
        }
    }

    let range_mm = select(1400u, min(best, 65535u), best != 0xffffffffu);
    let torch_light = u32(saturate(f32(torches) / 3.0) * 255.0);
    var blast_vis = 255u;
    if t >= F.blast_time { blast_vis = u32(crowd_blast_vis(F, a.pos_yaw.xz) * 255.0); }
    a.sm = vec4u(a.sm.x, state, phase | (range_mm << 16u), foe);
    a.sf.w = torch_light | (blast_vis << 8u);
    AgentsB[id] = a;
    atomicAdd(&CrowdCounters[8u + min(state, 7u)], 1u);
}

// One pass: frustum test, projected-height tier, append to that tier's visible list.
@compute @workgroup_size(64) fn crowd_cull_bin(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id >= AGENTS { return; }
    let a = AgentsB[id];
    let V = crowd_view();
    // Bounds the tallest rig (a banner) in any pose.
    let radius = 2.7;
    let d = a.pos_yaw.xyz + vec3f(0, 1.2, 0) - V.eye;
    let z = dot(d, V.fwd);
    let tan_x = V.tan_y * V.aspect;
    if z < V.near - radius || abs(dot(d, V.right)) > z * tan_x + radius * sqrt(1.0 + tan_x * tan_x)
        || abs(dot(d, V.up)) > z * V.tan_y + radius * sqrt(1.0 + V.tan_y * V.tan_y) {
        AgentsB[id].sm.x = (a.sm.x & 0xffffu) | (0xffu << 16u);
        return;
    }
    // Tier by the height the lens can resolve, not the height drawn: every 3 px
    // of blur radius halves it. A soldier 100 px tall behind 20 px of blur shows
    // no more than one 13 px tall in focus, and is drawn as cheaply.
    let depth = max(z, V.near);
    let height_px = CROWD_HEIGHT * 540.0 / (V.tan_y * depth);
    let coc = V.blur * abs(1.0 - V.focus / depth);
    let detail = height_px / (1.0 + coc / 3.0);
    var tier = 3u;
    if (a.sf.y & CROWD_HERO) != 0u { tier = 0u; }
    else if detail > CROWD_T1_PX { tier = 1u; }
    // A banner is taller than the far tier's frame, so it never leaves the mid tier.
    else if detail > CROWD_T2_PX || (a.sf.y & CROWD_BANNER) != 0u { tier = 2u; }
    // Too small or too soft to show a figure: one capsule. Banners and the fallen keep their shape.
    let blob = (detail < CROWD_T4_PX || 8.0 * coc > height_px) && (a.sf.y & CROWD_BANNER) == 0u && a.sm.y != CROWD_FALLEN;
    // A full bucket demotes to the next tier. The far bucket holds every agent.
    // A failed claim is undone, so each count ends as the number of slots written.
    for (; tier < 3u; tier++) {
        let slot = atomicAdd(&CrowdDrawArgs[tier].count, 1u);
        if slot < crowd_slot_cap(tier) { CrowdVisible[crowd_slot_base(tier) + slot] = id; break; }
        atomicSub(&CrowdDrawArgs[tier].count, 1u);
    }
    if tier == 3u {
        CrowdVisible[crowd_slot_base(3u) + atomicAdd(&CrowdDrawArgs[3].count, 1u)] = id | select(0u, CROWD_BLOB, blob);
        if blob { tier = 4u; atomicAdd(&CrowdCounters[2], 1u); }
    }
    AgentsB[id].sm.x = (a.sm.x & 0xffffu) | (tier << 16u);
    if (a.sf.y & CROWD_TORCH) != 0u && a.sm.y != CROWD_FALLEN {
        let slot = atomicAdd(&CrowdDrawArgs[4].count, 1u);
        if slot < CROWD_GLOW_CAP { CrowdVisible[crowd_slot_base(4u) + slot] = id; }
    }
}

// Masonry chunks on closed-form ballistic arcs with one bounce.
@compute @workgroup_size(64) fn crowd_debris(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= CHUNKS { return; }
    let F = crowd_field();
    let dims = F.rubble_dims;
    let lattice = vec3u(i % dims.x, (i / dims.x) % dims.y, i / (dims.x * dims.y));
    let size = (F.rubble_max - F.rubble_min) / vec3f(dims);
    let rest = crowd_rubble_point(F, vec3f(lattice) + 0.5);
    let seed = crowd_unit(crowd_hash(i + 0x51ed27u));
    let tb = crowd_time() - F.blast_time;
    if tb < 0.0 || lattice.z >= dims.z {
        WallChunks[i] = WallChunkRow(vec4f(rest, 0.0), vec4f(0, 0, 0, 1), vec4f(0), vec4f(rest, seed));
        return;
    }
    let h = vec3f(crowd_rand(i, 51u), crowd_rand(i, 52u), crowd_rand(i, 53u));
    let h2 = vec3f(crowd_rand(i, 54u), crowd_rand(i, 55u), crowd_rand(i, 56u));
    let rel = rest - F.blast;
    let r = length(rel);
    // A fifth of the chunks are small fragments. The rest keep 55 to 95 % of their cell.
    let half = 0.5 * size * select(0.55 + 0.4 * h.y, 0.22 + 0.2 * h.y, h.z < 0.2);
    // The fracture front leaves the charge at 200 m/s. The upper courses hang, then drop.
    let tau = tb - r / 200.0 - 0.25 * smoothstep(25.0, 60.0, rest.y);
    if tau <= 0.0 {
        // Until the fracture front arrives a chunk fills its whole cell, so the section stays closed.
        WallChunks[i] = WallChunkRow(vec4f(rest, length(size)), vec4f(0, 0, 0, 1), vec4f(0.5 * size, 0.0), vec4f(rest, seed));
        return;
    }
    // Up and away from the wall's mid-plane: the charge sits near the outer face, so 58 % fly at the valley.
    let aim = normalize(rel + vec3f(0, 0.35 * r, (rest.z - 10.5) * 0.1 * r) + (h2 - 0.5) * 0.5 * r);
    let speed = mix(45.0, 25.0, saturate(r / 55.0)) * (0.75 + 0.5 * h.x) * (1.0 - 0.6 * smoothstep(25.0, 60.0, rest.y));
    let v0 = aim * speed;
    let floor_y = half.y;
    let t1 = (v0.y + sqrt(v0.y * v0.y + 19.62 * max(rest.y - floor_y, 0.0))) / 9.81;
    var p = rest + v0 * tau + vec3f(0, -4.905 * tau * tau, 0);
    var spin_time = tau;
    if tau > t1 {
        let p1 = vec3f(rest.x + v0.x * t1, floor_y, rest.z + v0.z * t1);
        let v1 = vec3f(v0.x * 0.45, (9.81 * t1 - v0.y) * 0.28, v0.z * 0.45);
        let t2 = 2.0 * v1.y / 9.81;
        let u = tau - t1;
        if u < t2 {
            p = p1 + v1 * u + vec3f(0, -4.905 * u * u, 0);
        } else {
            let skid = (1.0 - exp(-3.0 * (u - t2))) / 3.0;
            p = vec3f(p1.x + v1.x * (t2 + 0.35 * skid), floor_y, p1.z + v1.z * (t2 + 0.35 * skid));
            spin_time = t1 + t2;
        }
    }
    let angle = (1.0 + 3.0 * h.y) * (speed / 35.0) * spin_time;
    let axis = normalize(h2 - 0.5 + vec3f(1e-3, 0, 0));
    let heat = exp(-tau / 0.8) * saturate(1.0 - r / 30.0);
    WallChunks[i] = WallChunkRow(vec4f(p, length(half)), vec4f(axis * sin(0.5 * angle), cos(0.5 * angle)),
                                 vec4f(half, heat), vec4f(rest, seed));
}
