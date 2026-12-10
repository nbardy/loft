// SPDX-License-Identifier: Apache-2.0
// Deterministic Motion-to-Audio Event Bus Commit Kernel:
//   - audio_bus_begin:  updates AudioBusMeta (dt, restart, cur_tick) & zeroes 16 polar sectors.
//   - audio_bus_commit: single-workgroup (@workgroup_size(256), ~12.3 KB shared mem <= 16 KB)
//                       64-bit total-order bitonic sort over STAGE_CAP=1024 AudioStage entries,
//                       monotonic t_sec top-32 Tier-1 commit + 16 Tier-2 polar-sector beds.
//   - ragdoll_audio_emit: reads per-body RagdollContacts and stages <= 2*BODIES impacts.
{{BUS_ROWS}}

const BUS_HZ:       u32 = u32({{BUS_HZ}});
const EVENTS_CAP:   u32 = u32({{EVENTS_CAP}});
const TICKS_CAP:    u32 = u32({{TICKS_CAP}});
const STAGE_CAP:    u32 = u32({{STAGE_CAP}});
const MODE_FLAGS:   u32 = u32({{MODE_FLAGS}});
const MAX_DISCRETE: u32 = u32({{MAX_DISCRETE}});
const MAX_BEDS:     u32 = u32({{MAX_BEDS}});
const R_NEAR:       f32 = f32({{R_NEAR}});
const R_MID:        f32 = f32({{R_MID}});
const R_FAR:        f32 = f32({{R_FAR}});
const BODIES:       u32 = u32({{BODIES}});
const HERO_RADIUS:  f32 = f32({{HERO_RADIUS}});

struct RagdollContact { pos_time: vec4f, vel_imp: vec4f, aux: vec4f, tag: vec4f }

@group(1) @binding(0) var<storage, read_write> AudioEvents: array<AudioEvent>;
@group(1) @binding(1) var<storage, read_write> AudioStage: array<AudioEvent>;
@group(1) @binding(2) var<storage, read_write> AudioBusMeta: array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> AudioFieldSectors: array<AudioFieldSector>;
@group(1) @binding(4) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(1) @binding(5) var<storage, read> RagdollContacts: array<RagdollContact>;

// Shared workgroup memory: 3 * 4096 B + 2 * 128 B + 16 B = 12,560 B (<= 16 KB WebGPU limit).
var<workgroup> wg_key_hi: array<u32, 1024>;
var<workgroup> wg_key_lo: array<u32, 1024>;
var<workgroup> wg_idx:    array<u32, 1024>;
var<workgroup> wg_top_t:  array<u32, 32>;
var<workgroup> wg_top_id: array<u32, 32>;
var<workgroup> wg_meta:   array<u32, 4>; // [0]=stage_n, [1]=top_n, [2]=write_base, [3]=n_beds

fn bus_stage_push(ev: AudioEvent) {
    let cap = min(arrayLength(&AudioStage), AUDIO_STAGE_CAPACITY);
    let slot = atomicAdd(&AudioBusMeta[AUDIO_META_STAGE_COUNT], 1u);
    if slot < cap {
        AudioStage[slot] = ev;
    } else {
        atomicAdd(&AudioBusMeta[AUDIO_META_DROPPED_STAGE], 1u);
    }
}

@compute @workgroup_size(16)
fn audio_bus_begin(@builtin(local_invocation_id) lid: vec3u) {
    let tid = lid.x;
    if tid < arrayLength(&AudioFieldSectors) {
        atomicStore(&AudioFieldSectors[tid].agent_count, 0u);
        atomicStore(&AudioFieldSectors[tid].torch_count, 0u);
        atomicStore(&AudioFieldSectors[tid].clash_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].warcry_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].activity_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].pos_x_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].pos_y_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].pos_z_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].vel_x_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].vel_y_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].vel_z_fp, 0u);
        atomicStore(&AudioFieldSectors[tid].debris_fp, 0u);
    }
    if tid != 0u {
        return;
    }
    let raw_t = {{CLOCK}}();
    let t = select(raw_t, max(frame.eye.w, 0.0), raw_t < 0.0);
    let prev_raw = atomicLoad(&AudioBusMeta[AUDIO_META_LAST_T_BITS]);
    let prev_t = bitcast<f32>(prev_raw) - 1.0;
    let restart = prev_raw == 0u || prev_t < 0.0 || abs(t - prev_t) > 0.25 || t < prev_t - 1e-4;
    let dt = select(clamp(t - prev_t, 0.0, 0.05), 0.0, restart);
    let ticks_cap = max(TICKS_CAP, 1u);
    let cur_tick = min(u32(max(0.0, floor(t * f32(BUS_HZ) + 0.5))), ticks_cap - 1u);

    if restart {
        atomicStore(&AudioBusMeta[AUDIO_META_WRITE_CURSOR], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_LAST_FRAME_START], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_DROPPED_STAGE], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_TOTAL_EMITTED], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_DROPPED_LOG], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_CAM_CUT_COUNT], 0u);
        atomicStore(&AudioBusMeta[AUDIO_META_PREV_CAM_TICK], 0u);
    }
    atomicStore(&AudioBusMeta[AUDIO_META_STAGE_COUNT], 0u);
    atomicStore(&AudioBusMeta[AUDIO_META_LAST_T_BITS], bitcast<u32>(t + 1.0));
    atomicStore(&AudioBusMeta[AUDIO_META_DT_BITS], bitcast<u32>(dt));
    atomicStore(&AudioBusMeta[AUDIO_META_RESTART_FLAG], u32(restart));
    atomicStore(&AudioBusMeta[AUDIO_META_CUR_TICK], cur_tick);
    atomicStore(&AudioBusMeta[AUDIO_META_BUS_HZ], BUS_HZ);
    atomicStore(&AudioBusMeta[AUDIO_META_EVENTS_CAP], EVENTS_CAP);
    atomicStore(&AudioBusMeta[AUDIO_META_TICKS_CAP], ticks_cap);
    atomicStore(&AudioBusMeta[AUDIO_META_MODE_FLAGS], MODE_FLAGS);
    atomicStore(&AudioBusMeta[AUDIO_META_SCHEMA_VERSION], AUDIO_BUS_SCHEMA_VERSION);
    atomicStore(&AudioBusMeta[AUDIO_META_LATENCY_SAMPLES], AUDIO_DEFAULT_LATENCY_SAMPLES);
    let stored_prev_t = select(prev_t, t - 1e-4, restart);
    atomicStore(&AudioBusMeta[AUDIO_META_PREV_T_BITS], bitcast<u32>(stored_prev_t + 1.0));
    atomicStore(&AudioBusMeta[19u], 0u);
}

fn commit_event_less(a: AudioEvent, b: AudioEvent) -> bool {
    let ta = audio_f32_order_u32(a.pos_time.w);
    let tb = audio_f32_order_u32(b.pos_time.w);
    if ta != tb { return ta < tb; }
    if a.meta_u.w != b.meta_u.w { return a.meta_u.w < b.meta_u.w; }
    if a.meta_u.x != b.meta_u.x { return a.meta_u.x < b.meta_u.x; }
    return a.meta_u.y < b.meta_u.y;
}

@compute @workgroup_size(256)
fn audio_bus_commit(@builtin(local_invocation_id) lid: vec3u) {
    let tid = lid.x;

    // 1. Snapshot stage count & reserve deterministic AudioEvents output range.
    if tid == 0u {
        let raw_stage = atomicLoad(&AudioBusMeta[AUDIO_META_STAGE_COUNT]);
        let stage_cap_eff = min(arrayLength(&AudioStage), min(STAGE_CAP, AUDIO_STAGE_CAPACITY));
        let stage_n = min(raw_stage, stage_cap_eff);
        let top_n = min(stage_n, min(MAX_DISCRETE, 32u));
        let n_beds = min(MAX_BEDS, min(arrayLength(&AudioFieldSectors), AUDIO_POLAR_SECTORS));
        let total_commit = top_n + n_beds;

        let cap_meta = atomicLoad(&AudioBusMeta[AUDIO_META_EVENTS_CAP]);
        let events_cap = min(select(cap_meta, EVENTS_CAP, cap_meta == 0u), arrayLength(&AudioEvents));
        let mode_flags = atomicLoad(&AudioBusMeta[AUDIO_META_MODE_FLAGS]);
        let cur_cursor = atomicLoad(&AudioBusMeta[AUDIO_META_WRITE_CURSOR]);
        atomicStore(&AudioBusMeta[AUDIO_META_LAST_FRAME_START], cur_cursor);

        if (mode_flags & 1u) != 0u {
            let safe_cap = max(events_cap, 1u);
            atomicStore(&AudioBusMeta[AUDIO_META_WRITE_CURSOR], (cur_cursor + total_commit) % safe_cap);
        } else {
            let avail = select(0u, events_cap - cur_cursor, cur_cursor < events_cap);
            let actual_write = min(total_commit, avail);
            if total_commit > avail {
                atomicAdd(&AudioBusMeta[AUDIO_META_DROPPED_LOG], total_commit - avail);
            }
            atomicStore(&AudioBusMeta[AUDIO_META_WRITE_CURSOR], cur_cursor + actual_write);
        }
        atomicAdd(&AudioBusMeta[AUDIO_META_TOTAL_EMITTED], total_commit);
        wg_meta[0] = stage_n;
        wg_meta[1] = top_n;
        wg_meta[2] = cur_cursor;
        wg_meta[3] = n_beds;
    }
    workgroupBarrier();

    let stage_n = wg_meta[0];
    let top_n = wg_meta[1];
    let write_base = wg_meta[2];
    let n_beds = wg_meta[3];

    // 2. Load 1024 stage slots (4 per thread) with 64-bit total-order keys.
    for (var p = 0u; p < 4u; p++) {
        let s = tid + p * 256u;
        if s < stage_n {
            let k64 = audio_event_sort_key64(AudioStage[s]);
            wg_key_hi[s] = k64.x;
            wg_key_lo[s] = k64.y;
            wg_idx[s] = s;
        } else {
            wg_key_hi[s] = 0u;
            wg_key_lo[s] = 0u;
            wg_idx[s] = 0xffffffffu;
        }
    }
    workgroupBarrier();

    // 3. Single-workgroup 1024-element 64-bit descending bitonic sort (unconditional barriers
    //    for strict WGSL/Naga uniform control flow). Completely erases atomic arrival order.
    for (var k = 2u; k <= 1024u; k = k << 1u) {
        for (var j = k >> 1u; j >= 1u; j = j >> 1u) {
            let low_mask = j - 1u;
            for (var p = 0u; p < 2u; p++) {
                let pair_id = tid + p * 256u;
                let i = ((pair_id & (~low_mask)) << 1u) | (pair_id & low_mask);
                let ixj = i | j;
                let want_desc = (i & k) == 0u;
                let ka = vec2u(wg_key_hi[i], wg_key_lo[i]);
                let kb = vec2u(wg_key_hi[ixj], wg_key_lo[ixj]);
                let do_swap = select(audio_key64_gt(ka, kb), audio_key64_lt(ka, kb), want_desc);
                if do_swap {
                    wg_key_hi[i] = kb.x;
                    wg_key_lo[i] = kb.y;
                    wg_key_hi[ixj] = ka.x;
                    wg_key_lo[ixj] = ka.y;
                    let tmp_idx = wg_idx[i];
                    wg_idx[i] = wg_idx[ixj];
                    wg_idx[ixj] = tmp_idx;
                }
            }
            workgroupBarrier();
        }
    }

    // 4. Copy top_n (<= 32) winning indices and sort ascending by monotonic (t_sec, tick_seq, emitter_id, kind).
    if tid < 32u {
        let src_i = wg_idx[tid];
        wg_top_id[tid] = src_i;
        if tid < top_n && src_i != 0xffffffffu {
            wg_top_t[tid] = audio_f32_order_u32(AudioStage[src_i].pos_time.w);
        } else {
            wg_top_t[tid] = 0xffffffffu;
        }
    }
    workgroupBarrier();

    if tid == 0u {
        for (var a = 1u; a < top_n; a++) {
            let cur_id = wg_top_id[a];
            if cur_id == 0xffffffffu { continue; }
            let cur_t = wg_top_t[a];
            let cur_ev = AudioStage[cur_id];
            var b = a;
            while b > 0u {
                let prev_id = wg_top_id[b - 1u];
                if prev_id != 0xffffffffu {
                    let prev_ev = AudioStage[prev_id];
                    if !commit_event_less(cur_ev, prev_ev) {
                        break;
                    }
                }
                wg_top_id[b] = prev_id;
                wg_top_t[b] = wg_top_t[b - 1u];
                b = b - 1u;
            }
            wg_top_id[b] = cur_id;
            wg_top_t[b] = cur_t;
        }
    }
    workgroupBarrier();

    // 5. Append sorted Tier-1 discrete events + 16 deterministic Tier-2 polar sector beds.
    let cap_meta = atomicLoad(&AudioBusMeta[AUDIO_META_EVENTS_CAP]);
    let events_cap = min(select(cap_meta, EVENTS_CAP, cap_meta == 0u), arrayLength(&AudioEvents));
    let mode_flags = atomicLoad(&AudioBusMeta[AUDIO_META_MODE_FLAGS]);
    let ring_mode = (mode_flags & 1u) != 0u;

    if tid < top_n {
        let src_i = wg_top_id[tid];
        if src_i != 0xffffffffu && events_cap > 0u {
            let raw_out = write_base + tid;
            if ring_mode {
                AudioEvents[raw_out % events_cap] = AudioStage[src_i];
            } else if raw_out < events_cap {
                AudioEvents[raw_out] = AudioStage[src_i];
            }
        }
    }

    if tid < n_beds && events_cap > 0u {
        let sec_idx = tid;
        let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
        let cam = CameraTrack[cur_tick];
        let eye = cam.eye_time.xyz;
        let t_sec = select(cam.eye_time.w, max(bitcast<f32>(atomicLoad(&AudioBusMeta[AUDIO_META_LAST_T_BITS])) - 1.0, 0.0), cam.right_flags.w < 0.5);

        let count = atomicLoad(&AudioFieldSectors[sec_idx].agent_count);
        let torches = atomicLoad(&AudioFieldSectors[sec_idx].torch_count);
        let clash_fp = atomicLoad(&AudioFieldSectors[sec_idx].clash_fp);
        let warcry_fp = atomicLoad(&AudioFieldSectors[sec_idx].warcry_fp);
        let activity_fp = atomicLoad(&AudioFieldSectors[sec_idx].activity_fp);
        let debris_fp = atomicLoad(&AudioFieldSectors[sec_idx].debris_fp);

        var centroid = audio_polar_sector_center(sec_idx, eye, R_NEAR, R_MID, R_FAR);
        var avg_vel = vec3f(0.0);
        if count > 0u {
            let inv_n = 1.0 / f32(count);
            let px = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].pos_x_fp))) / AUDIO_SECTOR_POS_SCALE;
            let py = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].pos_y_fp))) / AUDIO_SECTOR_POS_SCALE;
            let pz = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].pos_z_fp))) / AUDIO_SECTOR_POS_SCALE;
            let vx = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].vel_x_fp))) / AUDIO_SECTOR_VEL_SCALE;
            let vy = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].vel_y_fp))) / AUDIO_SECTOR_VEL_SCALE;
            let vz = f32(bitcast<i32>(atomicLoad(&AudioFieldSectors[sec_idx].vel_z_fp))) / AUDIO_SECTOR_VEL_SCALE;
            centroid = eye + vec3f(px, py, pz) * inv_n;
            avg_vel = vec3f(vx, vy, vz) * inv_n;
        }

        let agent_count_f = f32(count);
        let clash_rate_hz = f32(clash_fp + debris_fp) / AUDIO_SECTOR_FP_SCALE;
        let torch_count_f = f32(torches);
        let warcry_energy = f32(warcry_fp) / AUDIO_SECTOR_FP_SCALE;
        let activity_energy = f32(activity_fp + debris_fp) / AUDIO_SECTOR_FP_SCALE;

        // Locked #12/#13 CROWD_CELL_BED ABI:
        //   pos_time   = (centroid_xyz, t_sec)
        //   vel_energy = (avg_vel_xyz, activity_energy)
        //   aux        = (agent_count_f, clash_rate_hz, torch_count_f, warcry_energy)
        //   emitter_id = 0x40000000u | sector_idx
        let bed_ev = audio_make_event(
            centroid, t_sec,
            avg_vel, activity_energy,
            vec4f(agent_count_f, clash_rate_hz, torch_count_f, warcry_energy),
            audio_emitter_sector(sec_idx),
            AUDIO_KIND_CROWD_CELL_BED, AUDIO_MAT_ARMOR, AUDIO_FLAG_CONTINUOUS,
            eye, 512u + sec_idx, cur_tick
        );
        let raw_out = write_base + top_n + sec_idx;
        if ring_mode {
            AudioEvents[raw_out % events_cap] = bed_ev;
        } else if raw_out < events_cap {
            AudioEvents[raw_out] = bed_ev;
        }
    }
}

// Emits <= 2*BODIES (<= 20 for 10 ragdolls) high-impulse XPBD blade & bone impacts into AudioStage.
// Scene-agnostic: reads RagdollContacts populated by stdlib/physics/ragdoll.wgsl.
@compute @workgroup_size(64)
fn ragdoll_audio_emit(@builtin(global_invocation_id) gid: vec3u) {
    let idx = gid.x;
    if idx >= BODIES * 2u || idx >= arrayLength(&RagdollContacts) {
        return;
    }
    let c = RagdollContacts[idx];
    if c.vel_imp.w <= 0.0 {
        return;
    }
    let cur_tick = min(atomicLoad(&AudioBusMeta[AUDIO_META_CUR_TICK]), max(arrayLength(&CameraTrack), 1u) - 1u);
    let cam = CameraTrack[cur_tick];
    let eye = cam.eye_time.xyz;
    let dist = distance(c.pos_time.xyz, eye);
    if dist > HERO_RADIUS {
        return;
    }
    let kind = u32(max(c.tag.x, 0.0) + 0.5);
    let mat = u32(max(c.tag.y, 0.0) + 0.5);
    let body_r = u32(max(c.tag.z, 0.0) + 0.5);
    let node_n = u32(max(c.tag.w, 0.0) + 0.5);
    let flags = AUDIO_FLAG_EDGE_IMPULSE | select(0u, AUDIO_FLAG_HERO, dist <= 25.0);
    let ev = audio_make_event(
        c.pos_time.xyz, c.pos_time.w,
        c.vel_imp.xyz, c.vel_imp.w,
        c.aux,
        audio_emitter_ragdoll(body_r, node_n),
        kind, mat, flags,
        eye, (idx & 0x3ffu), cur_tick
    );
    bus_stage_push(ev);
}
