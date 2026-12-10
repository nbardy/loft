// SPDX-License-Identifier: Apache-2.0
// Crowd & Stateful Melee Audio Emission Kernels + Crowd Camera Recorder:
//   - audio_camera_from_crowd: records CameraTrackRow from crowd_view() with exact LH/RH
//     screen-right, automatic CAM_FLAG_CUT detection, cut-zeroed velocity, and tick fill.
//   - crowd_audio_agents: commutative fixed-point atomicAdd into 16 world-compass polar
//     sectors (8 az x 2 rings) + hero scripted duels (<= 8) + breach blast wave (<= 1).
//   - crowd_audio_debris: large hero chunks (h.z >= 0.80) -> discrete AUDIO_KIND_DEBRIS_HIT;
//     smaller fragments (h.z < 0.80) -> folded into 16 polar sectors.
//   - clash_audio_events / clash_audio_blows: near-camera (<= hero_radius_m, default 45 m)
//     discrete blade clashes & body blows -> AudioStage; distant contacts -> polar sectors.
{{BUS_ROWS}}
{{ROWS}}
{{FIELD}}

const BUS_HZ:      u32 = u32({{BUS_HZ}});
const TICKS_CAP:   u32 = u32({{TICKS_CAP}});
const AGENTS:      u32 = u32({{AGENTS}});
const MEMBERS:     u32 = u32({{MEMBERS}});
const CHUNKS:      u32 = u32({{CHUNKS}});
const HERO_RADIUS: f32 = f32({{HERO_RADIUS}});
const R_NEAR:      f32 = f32({{R_NEAR}});
const R_MID:       f32 = f32({{R_MID}});
const R_FAR:       f32 = f32({{R_FAR}});

const CLASH_EVENTS_CAP: u32 = 256u;

struct ClashRow   { pos_yaw: vec4f, vel: vec4f, blade: vec4f, bits: vec4u }
struct ClashEvent { pos_time: vec4f, axis_power: vec4f }

@group(1) @binding(0) var<storage, read_write> CameraTrack: array<CameraTrackRow>;
@group(1) @binding(1) var<storage, read_write> AudioBusMeta: array<atomic<u32>>;
@group(1) @binding(2) var<storage, read_write> AudioStage: array<AudioEvent>;
@group(1) @binding(3) var<storage, read_write> AudioFieldSectors: array<AudioFieldSector>;
@group(1) @binding(4) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(5) var<storage, read> WallChunks: array<WallChunkRow>;
@group(1) @binding(6) var<storage, read> ClashEvents: array<ClashEvent>;
@group(1) @binding(7) var<storage, read> ClashAgents: array<ClashRow>;
@group(1) @binding(8) var<storage, read> ClashState: array<u32>;

fn crowd_stage_push(ev: AudioEvent) {
    let cap = min(arrayLength(&AudioStage), AUDIO_STAGE_CAPACITY);
    let slot = atomicAdd(&AudioBusMeta[AUDIO_META_STAGE_COUNT], 1u);
    if slot < cap {
        AudioStage[slot] = ev;
    } else {
        atomicAdd(&AudioBusMeta[AUDIO_META_DROPPED_STAGE], 1u);
    }
}

fn crowd_safe_norm(v: vec3f, fallback: vec3f) -> vec3f {
    let l = length(v);
    return select(fallback, v / l, l > 1e-6);
}

// Records CameraTrack[cur_tick] from crowd_view() (exact rendered screen-right).
// Automatically tags CAM_FLAG_CUT and zeroes post-cut velocity across hard cuts
// (e.g. stormwall_clash's 44 m cuts at 2.8 s and 5.4 s) and fills skipped ticks.
@compute @workgroup_size(1)
fn audio_camera_from_crowd() {
    let t = crowd_time();
    let V = crowd_view();
    let ticks_cap = max(min(TICKS_CAP, arrayLength(&CameraTrack)), 1u);
    let cur_tick = min(u32(max(0.0, floor(t * f32(BUS_HZ) + 0.5))), ticks_cap - 1u);
    let restart = atomicLoad(&AudioBusMeta[AUDIO_META_RESTART_FLAG]) != 0u;
    let prev_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_PREV_CAM_TICK]), ticks_cap - 1u);

    // Sync cur_tick so downstream crowd/clash/commit passes index the exact same CameraTrack row.
    atomicStore(&AudioBusMeta[AUDIO_META_CUR_TICK], cur_tick);

    let prev = CameraTrack[prev_tick];
    let has_prev = !restart && (prev.right_flags.w >= 0.5) && (cur_tick > prev_tick);

    var flags = CAM_FLAG_VALID;
    var vel = vec3f(0.0);

    if has_prev {
        let dt_cam = max(t - prev.eye_time.w, 1e-4);
        let d_eye = V.eye - prev.eye_time.xyz;
        let dist_jump = length(d_eye);
        let fwd_cos = dot(crowd_safe_norm(prev.fwd_fov.xyz, V.fwd), crowd_safe_norm(V.fwd, vec3f(0.0, 0.0, 1.0)));
        let is_cut = (dist_jump > 2.5 && dist_jump / dt_cam > 80.0) || (fwd_cos < 0.70);

        if is_cut {
            flags = CAM_FLAG_VALID | CAM_FLAG_CUT;
            vel = vec3f(0.0);
            atomicAdd(&AudioBusMeta[AUDIO_META_CAM_CUT_COUNT], 1u);
            // Hold previous pose across any intermediate ticks before the cut frame.
            for (var tk = prev_tick + 1u; tk < cur_tick; tk++) {
                let u = f32(tk - prev_tick) / f32(cur_tick - prev_tick);
                let tk_t = mix(prev.eye_time.w, t, u);
                CameraTrack[tk] = audio_make_camera_row(
                    prev.eye_time.xyz, tk_t,
                    prev.fwd_fov.xyz, prev.fwd_fov.w,
                    prev.right_flags.xyz, CAM_FLAG_VALID,
                    prev.up_near.xyz, prev.up_near.w,
                    vec3f(0.0)
                );
            }
        } else {
            let raw_vel = d_eye / dt_cam;
            let spd = length(raw_vel);
            let max_v = 0.35 * AUDIO_SPEED_OF_SOUND;
            vel = select(raw_vel, raw_vel * (max_v / max(spd, 1e-5)), spd > max_v);
            // Linearly fill any skipped intermediate ticks for a gap-free dense track.
            for (var tk = prev_tick + 1u; tk < cur_tick; tk++) {
                let u = f32(tk - prev_tick) / f32(cur_tick - prev_tick);
                let eye_i = mix(prev.eye_time.xyz, V.eye, u);
                let t_i = mix(prev.eye_time.w, t, u);
                let fwd_i = crowd_safe_norm(mix(prev.fwd_fov.xyz, V.fwd, u), V.fwd);
                let right_i = crowd_safe_norm(mix(prev.right_flags.xyz, V.right, u), V.right);
                let up_i = crowd_safe_norm(mix(prev.up_near.xyz, V.up, u), V.up);
                let fov_i = mix(prev.fwd_fov.w, V.tan_y, u);
                let near_i = mix(prev.up_near.w, V.near, u);
                CameraTrack[tk] = audio_make_camera_row(eye_i, t_i, fwd_i, fov_i, right_i, CAM_FLAG_VALID, up_i, near_i, vel);
            }
        }
    } else if !restart && (prev.right_flags.w >= 0.5) && (cur_tick < prev_tick) {
        // Loop wrap (e.g. live preview wrapping from end of shot to 0 s) -> mark cut.
        flags = CAM_FLAG_VALID | CAM_FLAG_CUT;
        vel = vec3f(0.0);
        atomicAdd(&AudioBusMeta[AUDIO_META_CAM_CUT_COUNT], 1u);
    } else if restart && cur_tick > 0u {
        flags = CAM_FLAG_VALID | CAM_FLAG_CUT;
        vel = vec3f(0.0);
    }

    CameraTrack[cur_tick] = audio_make_camera_row(V.eye, t, V.fwd, V.tan_y, V.right, flags, V.up, V.near, vel);
    atomicStore(&AudioBusMeta[AUDIO_META_PREV_CAM_TICK], cur_tick);
}

// 100k Crowd polar-sector accumulation + hero scripted duels (<= 8) + breach blast wave (<= 1).
@compute @workgroup_size(64)
fn crowd_audio_agents(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id >= AGENTS || id >= arrayLength(&AgentsB) {
        return;
    }
    let t = crowd_time();
    let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
    let cam = CameraTrack[cur_tick];
    let eye = cam.eye_time.xyz;
    let dt_meta = bitcast<f32>(atomicLoad(&AudioBusMeta[AUDIO_META_DT_BITS]));
    let prev_t = bitcast<f32>(atomicLoad(&AudioBusMeta[AUDIO_META_PREV_T_BITS])) - 1.0;
    let win = max(dt_meta, 1.0 / f32(max(BUS_HZ, 1u)));

    // 1. Rising-edge breach detonation blast wave (exact half-open (prev_t, t], <= 1 event/shot).
    if id == 0u {
        let F = crowd_field();
        if F.blast_time < 1e8 && prev_t < F.blast_time && F.blast_time <= t {
            let blast_ev = audio_make_event(
                F.blast, F.blast_time,
                vec3f(0.0, 0.0, 0.0), 1.0,
                vec4f(F.throw_radius, F.shock_speed, 180.0, 2.2),
                audio_emitter_hero(900u),
                AUDIO_KIND_BLAST_WAVE, AUDIO_MAT_MASONRY, AUDIO_FLAG_HERO | AUDIO_FLAG_EDGE_IMPULSE,
                eye, 0u, cur_tick
            );
            crowd_stage_push(blast_ev);
        }
    }

    let a = AgentsB[id];
    let state = a.sm.y;
    let flags = a.sf.y;

    // 2. Hero scripted duels (CROWD_HERO & CROWD_SCRIPTED, <= 8 agents total).
    if (flags & (CROWD_HERO | CROWD_SCRIPTED)) == (CROWD_HERO | CROWD_SCRIPTED) {
        let m = crowd_muster(id, t);
        if m.clash_age >= 0.0 && m.clash_age < max(win - 1e-5, 1e-4) && m.cue_foe != CROWD_NONE && m.cue_foe < arrayLength(&AgentsB) {
            let foe_pos = AgentsB[m.cue_foe].pos_yaw.xyz;
            let mid = 0.5 * (a.pos_yaw.xyz + foe_pos) + vec3f(0.0, 1.45, 0.0);
            let axis = crowd_safe_norm(foe_pos - a.pos_yaw.xyz, vec3f(0.0, 0.0, 1.0));
            let t_hit = max(t - m.clash_age, 0.0);
            let hero_ev = audio_make_event(
                mid, t_hit,
                axis * 8.5, 8.5,
                vec4f(1.0, f32(m.clash_sparks), 0.785, 0.0),
                audio_emitter_hero((id & 0xfffu) * 16u + 1u),
                AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_STEEL, AUDIO_FLAG_HERO | AUDIO_FLAG_EDGE_IMPULSE,
                eye, (id & 0x3ffu), cur_tick
            );
            crowd_stage_push(hero_ev);
        }
    }

    // 3. Commutative fixed-point atomicAdd into 16 listener-centered world-compass polar sectors.
    if state == CROWD_FALLEN {
        return;
    }
    let sec = audio_polar_sector(a.pos_yaw.xyz, eye, R_NEAR, R_MID, R_FAR);
    if sec >= AUDIO_POLAR_SECTORS {
        return;
    }

    let vel = vec3f(a.vel_hp.x, 0.0, a.vel_hp.y);
    let spd = length(vel.xz);
    let d = a.pos_yaw.xyz - eye;

    atomicAdd(&AudioFieldSectors[sec].agent_count, 1u);
    if (flags & CROWD_TORCH) != 0u {
        atomicAdd(&AudioFieldSectors[sec].torch_count, 1u);
    }

    // Clashes/sec contribution (x 256): active strikers/parriers ~0.83 Hz, engaged ~0.25 Hz.
    if state == CROWD_STRIKE || state == CROWD_PARRY || state == CROWD_SWING {
        atomicAdd(&AudioFieldSectors[sec].clash_fp, 213u);
    } else if state == CROWD_ENGAGE {
        atomicAdd(&AudioFieldSectors[sec].clash_fp, 64u);
    }

    // Warcry / charge vocal energy (x 256).
    if state == CROWD_SURGE {
        atomicAdd(&AudioFieldSectors[sec].warcry_fp, 256u);
    } else if state == CROWD_STRIKE || state == CROWD_STAGGER {
        atomicAdd(&AudioFieldSectors[sec].warcry_fp, 96u);
    } else if state == CROWD_ADVANCE {
        atomicAdd(&AudioFieldSectors[sec].warcry_fp, 32u);
    }

    // Kinetic / march / combat activity energy (x 256).
    let combat_boost = select(0.15, 0.65, state == CROWD_STRIKE || state == CROWD_PARRY || state == CROWD_SURGE);
    let act = clamp(spd * 0.35 + combat_boost, 0.0, 2.0);
    atomicAdd(&AudioFieldSectors[sec].activity_fp, u32(round(act * AUDIO_SECTOR_FP_SCALE)));

    // Two's-complement integer sums of relative position (1/16 m) & velocity (1/64 m/s).
    atomicAdd(&AudioFieldSectors[sec].pos_x_fp, bitcast<u32>(i32(round(d.x * AUDIO_SECTOR_POS_SCALE))));
    atomicAdd(&AudioFieldSectors[sec].pos_y_fp, bitcast<u32>(i32(round(d.y * AUDIO_SECTOR_POS_SCALE))));
    atomicAdd(&AudioFieldSectors[sec].pos_z_fp, bitcast<u32>(i32(round(d.z * AUDIO_SECTOR_POS_SCALE))));
    atomicAdd(&AudioFieldSectors[sec].vel_x_fp, bitcast<u32>(i32(round(vel.x * AUDIO_SECTOR_VEL_SCALE))));
    atomicAdd(&AudioFieldSectors[sec].vel_y_fp, bitcast<u32>(i32(round(vel.y * AUDIO_SECTOR_VEL_SCALE))));
    atomicAdd(&AudioFieldSectors[sec].vel_z_fp, bitcast<u32>(i32(round(vel.z * AUDIO_SECTOR_VEL_SCALE))));
}

// Ballistic masonry debris emission: mirrors combat_sim.wgsl:406-459 exact fracture & bounce times.
// Large hero blocks (h.z >= 0.80, <= 240 total / <= 60 peak frame) emit discrete AUDIO_KIND_DEBRIS_HIT;
// remaining ~960 smaller fragments accumulate into the 16 polar sectors via atomicAdd.
@compute @workgroup_size(64)
fn crowd_audio_debris(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i >= CHUNKS || i >= arrayLength(&WallChunks) {
        return;
    }
    let F = crowd_field();
    let t = crowd_time();
    let tb = t - F.blast_time;
    if tb < 0.0 {
        return;
    }
    let dims = F.rubble_dims;
    let lattice = vec3u(i % dims.x, (i / dims.x) % dims.y, i / (dims.x * dims.y));
    if lattice.z >= dims.z {
        return;
    }

    let size = (F.rubble_max - F.rubble_min) / vec3f(dims);
    let rest = crowd_rubble_point(F, vec3f(lattice) + 0.5);
    let h = vec3f(crowd_rand(i, 51u), crowd_rand(i, 52u), crowd_rand(i, 53u));
    let h2 = vec3f(crowd_rand(i, 54u), crowd_rand(i, 55u), crowd_rand(i, 56u));
    let rel = rest - F.blast;
    let r = length(rel);
    let half = 0.5 * size * select(0.55 + 0.4 * h.y, 0.22 + 0.2 * h.y, h.z < 0.2);
    let tau = tb - r / 200.0 - 0.25 * smoothstep(25.0, 60.0, rest.y);
    if tau < 0.0 {
        return;
    }

    let aim = normalize(rel + vec3f(0.0, 0.35 * r, (rest.z - 10.5) * 0.1 * r) + (h2 - 0.5) * 0.5 * r);
    let speed = mix(45.0, 25.0, saturate(r / 55.0)) * (0.75 + 0.5 * h.x) * (1.0 - 0.6 * smoothstep(25.0, 60.0, rest.y));
    let v0 = aim * speed;
    let floor_y = half.y;
    let t1 = (v0.y + sqrt(v0.y * v0.y + 19.62 * max(rest.y - floor_y, 0.0))) / 9.81;

    let prev_t = bitcast<f32>(atomicLoad(&AudioBusMeta[AUDIO_META_PREV_T_BITS])) - 1.0;
    let frac_t = F.blast_time + r / 200.0 + 0.25 * smoothstep(25.0, 60.0, rest.y);
    let bounce_t = frac_t + t1;
    let fracture_now = prev_t < frac_t && frac_t <= t;
    let bounce_now = prev_t < bounce_t && bounce_t <= t;
    if !fracture_now && !bounce_now {
        return;
    }

    let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
    let eye = CameraTrack[cur_tick].eye_time.xyz;
    let p1 = vec3f(rest.x + v0.x * t1, floor_y, rest.z + v0.z * t1);
    let ev_pos = select(p1, rest, fracture_now);
    let ev_t = max(select(bounce_t, frac_t, fracture_now), 0.0);
    let impact_v = select(vec3f(v0.x, -(9.81 * t1 - v0.y), v0.z), v0, fracture_now);
    let imp_mps = select(abs(9.81 * t1 - v0.y), speed * 0.6, fracture_now);
    let chunk_r = length(half);
    let mass_kg = max(8.0 * half.x * half.y * half.z * 2400.0, 10.0);
    let heat = WallChunks[i].half_heat.w;

    if h.z >= 0.80 {
        let ev = audio_make_event(
            ev_pos, ev_t,
            impact_v, imp_mps,
            vec4f(chunk_r, select(1.0, 0.0, fracture_now), heat, mass_kg),
            audio_emitter_debris(i * 2u + select(1u, 0u, fracture_now)),
            AUDIO_KIND_DEBRIS_HIT, AUDIO_MAT_MASONRY, AUDIO_FLAG_EDGE_IMPULSE,
            eye, (i & 0x3ffu), cur_tick
        );
        crowd_stage_push(ev);
    } else {
        let sec = audio_polar_sector(ev_pos, eye, 0.0, R_MID, R_FAR);
        if sec < AUDIO_POLAR_SECTORS {
            let e_fp = u32(clamp(imp_mps * 16.0, 16.0, 1024.0));
            atomicAdd(&AudioFieldSectors[sec].debris_fp, e_fp);
            atomicAdd(&AudioFieldSectors[sec].activity_fp, e_fp >> 1u);
        }
    }
}

// Stateful melee blade parries/clashes: reads ClashEvents[0..255].
// Near-camera (<= HERO_RADIUS, default 45 m) -> discrete AUDIO_KIND_BLADE_CLASH in AudioStage
// with thread-order-invariant emitter_id hashed from 3D contact coords; distant -> polar sectors.
@compute @workgroup_size(64)
fn clash_audio_events(@builtin(global_invocation_id) gid: vec3u) {
    let slot = gid.x;
    if slot >= CLASH_EVENTS_CAP || slot >= arrayLength(&ClashEvents) {
        return;
    }
    let dt_clash = bitcast<f32>(ClashState[1]);
    if dt_clash <= 0.0 {
        return;
    }
    let ev_c = ClashEvents[slot];
    if ev_c.axis_power.w <= 0.0 {
        return;
    }
    let t = crowd_time();
    if abs(t - ev_c.pos_time.w) > 1e-4 {
        return;
    }

    let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
    let eye = CameraTrack[cur_tick].eye_time.xyz;
    let dist = distance(ev_c.pos_time.xyz, eye);

    if dist <= HERO_RADIUS {
        // Order-invariant emitter_id from quantized 3D contact position + closing speed (independent of slot!).
        let qx = bitcast<u32>(i32(round(ev_c.pos_time.x * 100.0)));
        let qy = bitcast<u32>(i32(round(ev_c.pos_time.y * 100.0)));
        let qz = bitcast<u32>(i32(round(ev_c.pos_time.z * 100.0)));
        let qp = u32(round(ev_c.axis_power.w * 100.0));
        let h28 = audio_hash_u32(qx ^ audio_hash_u32(qy ^ audio_hash_u32(qz ^ audio_hash_u32(qp)))) & 0x0fffffffu;
        let sparks_f = min(4.0 + floor(ev_c.axis_power.w), 12.0);
        let guard_brk = select(0.0, 1.0, ev_c.axis_power.w > 5.5);
        let aev = audio_make_event(
            ev_c.pos_time.xyz, ev_c.pos_time.w,
            ev_c.axis_power.xyz * ev_c.axis_power.w, ev_c.axis_power.w,
            vec4f(1.0, sparks_f, 0.785, guard_brk),
            audio_emitter_clash(h28),
            AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_STEEL, AUDIO_FLAG_EDGE_IMPULSE,
            eye, (h28 & 0x3ffu), cur_tick
        );
        crowd_stage_push(aev);
    } else {
        let sec = audio_polar_sector(ev_c.pos_time.xyz, eye, 0.0, R_MID, R_FAR);
        if sec < AUDIO_POLAR_SECTORS {
            atomicAdd(&AudioFieldSectors[sec].clash_fp, u32(clamp(ev_c.axis_power.w * 64.0, 64.0, 1024.0)));
            atomicAdd(&AudioFieldSectors[sec].activity_fp, u32(clamp(ev_c.axis_power.w * 32.0, 32.0, 512.0)));
        }
    }
}

// Stateful melee body blows, lethal kills, and guard breaks captured in ClashAgents[k]
// via the zero-layout-change additive hook in stdlib/crowd/clash_physics.wgsl.
@compute @workgroup_size(64)
fn clash_audio_blows(@builtin(global_invocation_id) gid: vec3u) {
    let k = gid.x;
    if k >= MEMBERS || k >= arrayLength(&ClashAgents) {
        return;
    }
    let dt_clash = bitcast<f32>(ClashState[1]);
    if dt_clash <= 0.0 {
        return;
    }
    let frame_tag = (ClashState[5] % 2047u) + 1u;
    let me = ClashAgents[k];
    let my_tag = (me.bits.x >> 19u) & 0x7ffu;
    if my_tag != frame_tag {
        return;
    }
    let audio_bits = (me.bits.x >> 17u) & 3u;
    let blow_power = me.blade.w;
    if blow_power <= 0.0 && audio_bits == 0u {
        return;
    }

    let t = crowd_time();
    let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
    let eye = CameraTrack[cur_tick].eye_time.xyz;
    let pos = me.pos_yaw.xyz + vec3f(0.0, 1.25, 0.0);
    let dist = distance(pos, eye);

    if dist <= HERO_RADIUS {
        let eid = audio_emitter_clash(((me.bits.y & 0x03ffffffu) << 2u) | select(2u, 1u, blow_power > 0.0));
        if blow_power > 0.0 {
            let lethal_f = f32((audio_bits >> 1u) & 1u);
            let aev = audio_make_event(
                pos, t,
                vec3f(me.vel.x, 0.0, me.vel.y), blow_power,
                vec4f(0.7, 0.34, lethal_f, 75.0),
                eid,
                AUDIO_KIND_BODY_BLOW, AUDIO_MAT_ARMOR, AUDIO_FLAG_EDGE_IMPULSE,
                eye, (me.bits.y & 0x3ffu), cur_tick
            );
            crowd_stage_push(aev);
        } else {
            let aev = audio_make_event(
                pos, t,
                vec3f(me.vel.x, 0.0, me.vel.y), 6.0,
                vec4f(1.0, 6.0, 0.785, 1.0),
                eid,
                AUDIO_KIND_BLADE_CLASH, AUDIO_MAT_STEEL, AUDIO_FLAG_EDGE_IMPULSE,
                eye, (me.bits.y & 0x3ffu), cur_tick
            );
            crowd_stage_push(aev);
        }
    } else {
        let sec = audio_polar_sector(pos, eye, 0.0, R_MID, R_FAR);
        if sec < AUDIO_POLAR_SECTORS {
            let e_fp = u32(clamp(max(blow_power, 3.0) * 48.0, 48.0, 768.0));
            atomicAdd(&AudioFieldSectors[sec].clash_fp, e_fp);
            atomicAdd(&AudioFieldSectors[sec].warcry_fp, e_fp >> 1u);
            atomicAdd(&AudioFieldSectors[sec].activity_fp, e_fp >> 1u);
        }
    }
}
