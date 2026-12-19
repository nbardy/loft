// SPDX-License-Identifier: Apache-2.0
// Canonical Motion-to-Audio Event Bus, CameraTrack, AudioBusMeta, and
// 16-sector Listener-Centered World-Compass Polar Field ABI (std430 vec4-aligned).
//
// All packed u32 fields clear IEEE-754 exponent 0xff (bit 30 = 0 for packed
// sort_key / tick_seq / kind_mat_flags; emitter_id < 0x7f800000u) so binary
// and JSON table dumps never encounter non-finite float bit patterns.

// ---- Event Kinds (bits 0..7 of AudioEvent.meta.y) ----
const AUDIO_KIND_NONE:           u32 = 0u;
const AUDIO_KIND_IMPACT:         u32 = 1u;
const AUDIO_KIND_VOCAL_FRAME:    u32 = 2u;
const AUDIO_KIND_VOLCANO_FRAME:  u32 = 3u;
const AUDIO_KIND_BLADE_CLASH:    u32 = 4u;
const AUDIO_KIND_BODY_BLOW:      u32 = 5u;
const AUDIO_KIND_RAGDOLL_HIT:    u32 = 6u;
const AUDIO_KIND_DEBRIS_HIT:     u32 = 7u;
const AUDIO_KIND_BLAST_WAVE:     u32 = 8u;
const AUDIO_KIND_CROWD_CELL_BED: u32 = 9u;
// Heat released at a point: vel_energy.w is joules, aux.x the release time in seconds.
const AUDIO_KIND_HEAT:           u32 = 10u;

// ---- Material IDs (bits 8..15 of AudioEvent.meta.y) ----
const AUDIO_MAT_DEFAULT:   u32 = 0u;
const AUDIO_MAT_BASALT:    u32 = 1u;
const AUDIO_MAT_OBSIDIAN:  u32 = 2u;
const AUDIO_MAT_MAGMA:     u32 = 3u;
const AUDIO_MAT_STEEL:     u32 = 4u;
const AUDIO_MAT_ARMOR:     u32 = 5u;
const AUDIO_MAT_FLESH:     u32 = 6u;
const AUDIO_MAT_MASONRY:   u32 = 7u;
const AUDIO_MAT_WATER:     u32 = 8u;
const AUDIO_MAT_EARTH_MUD: u32 = 9u;

// ---- Event Flags (bits 16..23 of AudioEvent.meta.y) ----
const AUDIO_FLAG_CONTINUOUS:    u32 = 1u;
const AUDIO_FLAG_HERO:          u32 = 2u;
const AUDIO_FLAG_OCCLUDED_HINT: u32 = 4u;
const AUDIO_FLAG_EDGE_IMPULSE:  u32 = 8u;

// ---- Camera Track Flags (CameraTrackRow.right_flags.w) ----
const CAM_FLAG_VALID: u32 = 1u;
const CAM_FLAG_CUT:   u32 = 2u;

// ---- AudioBusMeta Word Indices (20 x u32 = 80 B) ----
const AUDIO_META_WRITE_CURSOR:     u32 = 0u;
const AUDIO_META_STAGE_COUNT:      u32 = 1u;
const AUDIO_META_LAST_FRAME_START: u32 = 2u;
const AUDIO_META_DROPPED_STAGE:    u32 = 3u;
const AUDIO_META_LAST_T_BITS:      u32 = 4u;
const AUDIO_META_DT_BITS:          u32 = 5u;
const AUDIO_META_RESTART_FLAG:     u32 = 6u;
const AUDIO_META_CUR_TICK:         u32 = 7u;
const AUDIO_META_TOTAL_EMITTED:    u32 = 8u;
const AUDIO_META_BUS_HZ:           u32 = 9u;
const AUDIO_META_EVENTS_CAP:       u32 = 10u;
const AUDIO_META_TICKS_CAP:        u32 = 11u;
const AUDIO_META_MODE_FLAGS:       u32 = 12u;
const AUDIO_META_DROPPED_LOG:      u32 = 13u;
const AUDIO_META_CAM_CUT_COUNT:    u32 = 14u;
const AUDIO_META_SCHEMA_VERSION:   u32 = 15u;
const AUDIO_META_LATENCY_SAMPLES:  u32 = 16u;
const AUDIO_META_PREV_CAM_TICK:    u32 = 17u;
const AUDIO_META_PREV_T_BITS:      u32 = 18u;
const AUDIO_META_WORDS:            u32 = 20u;

const AUDIO_BUS_SCHEMA_VERSION:      u32 = 0x00010000u;
const AUDIO_DEFAULT_LATENCY_SAMPLES: u32 = 144u;
const AUDIO_SPEED_OF_SOUND:          f32 = 343.0;
const AUDIO_STAGE_CAPACITY:          u32 = 1024u;
const AUDIO_POLAR_SECTORS:           u32 = 16u;
const AUDIO_POLAR_AZ_BINS:           u32 = 8u;

// ---- Deterministic Emitter ID Namespaces (all < 0x7f800000u, NaN-safe) ----
const AUDIO_EMITTER_HERO_BASE:    u32 = 0x00000000u;
const AUDIO_EMITTER_AGENT_BASE:   u32 = 0x00010000u;
const AUDIO_EMITTER_CLASH_BASE:   u32 = 0x10000000u;
const AUDIO_EMITTER_RAGDOLL_BASE: u32 = 0x20000000u;
const AUDIO_EMITTER_DEBRIS_BASE:  u32 = 0x30000000u;
const AUDIO_EMITTER_SECTOR_BASE:  u32 = 0x40000000u;

// Fixed-point scales for commutative integer atomicAdd in AudioFieldSector:
//   pos: 1/16 m (6.25 cm) -> 100k agents at 700 m = 1.12e9 < 2^31 (no overflow)
//   vel: 1/64 m/s         -> 100k agents at 20 m/s = 1.28e8 < 2^31
//   rate/energy: 1/256
const AUDIO_SECTOR_POS_SCALE: f32 = 16.0;
const AUDIO_SECTOR_VEL_SCALE: f32 = 64.0;
const AUDIO_SECTOR_FP_SCALE:  f32 = 256.0;

// ---- Canonical std430 Structs ----

// 64 B, 16-byte aligned.
// meta_u = (emitter_id, kind | mat<<8 | flags<<16, sort_key, tick_seq).
// (Named `meta_u` because `meta` is a WGSL reserved keyword in Naga.)
struct AudioEvent {
    pos_time:   vec4f,
    vel_energy: vec4f,
    aux:        vec4f,
    meta_u:     vec4u,
}

// 80 B = 5 x vec4f, dense per-tick listener kinematics indexed by round(t * bus_hz).
// right_flags.xyz stores the scene's exact rendered screen-right (LH/RH-safe).
struct CameraTrackRow {
    eye_time:    vec4f,
    fwd_fov:     vec4f,
    right_flags: vec4f,
    up_near:     vec4f,
    vel_c:       vec4f,
}

// 80 B = 20 x u32 read-only view layout matching the AudioBusMeta table.
struct AudioBusMetaRow {
    write_cursor:     u32,
    stage_count:      u32,
    last_frame_start: u32,
    dropped_stage:    u32,
    last_t_bits:      u32,
    dt_bits:          u32,
    restart_flag:     u32,
    cur_tick:         u32,
    total_emitted:    u32,
    bus_hz:           u32,
    events_cap:       u32,
    ticks_cap:        u32,
    mode_flags:       u32,
    dropped_log:      u32,
    cam_cut_count:    u32,
    schema_version:   u32,
    latency_samples:  u32,
    prev_cam_tick:    u32,
    prev_t_bits:      u32,
    reserved_19:      u32,
}

// 48 B = 12 x atomic<u32>, 16 fixed listener-centered world-compass polar wedges
// (8 azimuth bins x 2 radial rings). Total VRAM = 768 B.
struct AudioFieldSector {
    agent_count: atomic<u32>,
    torch_count: atomic<u32>,
    clash_fp:    atomic<u32>,
    warcry_fp:   atomic<u32>,
    activity_fp: atomic<u32>,
    pos_x_fp:    atomic<u32>,
    pos_y_fp:    atomic<u32>,
    pos_z_fp:    atomic<u32>,
    vel_x_fp:    atomic<u32>,
    vel_y_fp:    atomic<u32>,
    vel_z_fp:    atomic<u32>,
    debris_fp:   atomic<u32>,
}

// ---- NaN-Safe u32 Packing & Unpacking Helpers ----

// Clears bit 30 so IEEE-754 exponent bits 30..23 can never equal 0xff (NaN/Inf).
fn audio_nan_safe_u32(v: u32) -> u32 {
    return v & 0xbfffffffu;
}

fn audio_is_nan_safe(v: u32) -> bool {
    return (v & 0x7f800000u) != 0x7f800000u;
}

fn audio_hash_u32(v: u32) -> u32 {
    var x = v;
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}

// Packs kind (0..255), material_id (0..255), flags (0..255) into bits 0..23 (bits 24..31 = 0).
fn audio_pack_kind_mat_flags(kind: u32, mat: u32, flags: u32) -> u32 {
    return (kind & 0xffu) | ((mat & 0xffu) << 8u) | ((flags & 0xffu) << 16u);
}

fn audio_event_kind(ev: AudioEvent) -> u32  { return ev.meta_u.y & 0xffu; }
fn audio_event_mat(ev: AudioEvent) -> u32   { return (ev.meta_u.y >> 8u) & 0xffu; }
fn audio_event_flags(ev: AudioEvent) -> u32 { return (ev.meta_u.y >> 16u) & 0xffu; }

// Packs sort_key: (hero<<29) | (score_u13<<16) | tie_u16. Bits 30..31 are 0 (NaN-safe).
fn audio_pack_sort_key(hero: bool, score_u13: u32, tie_u16: u32) -> u32 {
    let h = select(0u, 1u << 29u, hero);
    let s = min(score_u13, 0x1fffu) << 16u;
    return audio_nan_safe_u32(h | s | (tie_u16 & 0xffffu));
}

// Packs tick_seq: (sub_order_u10<<20) | tick_u20. Bits 30..31 are 0 (NaN-safe).
fn audio_pack_tick_seq(sub_order_u10: u32, tick_u20: u32) -> u32 {
    return audio_nan_safe_u32(((sub_order_u10 & 0x3ffu) << 20u) | (tick_u20 & 0xfffffu));
}

// Audible prominence score in [0..8191] from energy and listener distance (metres).
fn audio_score_from_energy(energy: f32, dist_m: f32) -> u32 {
    let e = max(energy, 0.0);
    let prom = e / max(dist_m, 1.0);
    let norm = saturate(log2(1.0 + prom * 8.0) / 10.0);
    return min(u32(round(norm * 8191.0)), 8191u);
}

// Deterministic emitter ID constructors (all strictly < 0x7f800000u).
fn audio_emitter_hero(id: u32) -> u32            { return AUDIO_EMITTER_HERO_BASE | (id & 0xffffu); }
fn audio_emitter_agent(id: u32) -> u32           { return AUDIO_EMITTER_AGENT_BASE + (id & 0x00ffffffu); }
fn audio_emitter_clash(hash28: u32) -> u32       { return AUDIO_EMITTER_CLASH_BASE | (hash28 & 0x0fffffffu); }
fn audio_emitter_ragdoll(r: u32, n: u32) -> u32  { return AUDIO_EMITTER_RAGDOLL_BASE | ((r & 0xffffu) << 4u) | (n & 0xfu); }
fn audio_emitter_debris(id: u32) -> u32          { return AUDIO_EMITTER_DEBRIS_BASE | (id & 0x0fffffffu); }
fn audio_emitter_sector(sec_idx: u32) -> u32     { return AUDIO_EMITTER_SECTOR_BASE | (sec_idx & 0xffffu); }

// ---- Deterministic 64-Bit Total-Order Sort-Key Builders ----

// Returns 64-bit sort key as vec2u(hi, lo) = (sort_key, (emitter_id << 8) | kind).
fn audio_event_sort_key64(ev: AudioEvent) -> vec2u {
    let lo = (ev.meta_u.x << 8u) | (ev.meta_u.y & 0xffu);
    return vec2u(ev.meta_u.z, lo);
}

fn audio_key64_lt(a: vec2u, b: vec2u) -> bool {
    return (a.x < b.x) || (a.x == b.x && a.y < b.y);
}

fn audio_key64_gt(a: vec2u, b: vec2u) -> bool {
    return (a.x > b.x) || (a.x == b.x && a.y > b.y);
}

// Order-preserving f32 -> u32 map for finite IEEE-754 floats (ascending).
fn audio_f32_order_u32(x: f32) -> u32 {
    let b = bitcast<u32>(x);
    let mask = select(0x80000000u, 0xffffffffu, (b & 0x80000000u) != 0u);
    return b ^ mask;
}

// Builds a complete NaN-safe AudioEvent with deterministic sort_key and tick_seq.
fn audio_make_event(
    pos: vec3f, t_sec: f32,
    vel: vec3f, energy: f32,
    aux: vec4f,
    emitter_id: u32, kind: u32, mat: u32, flags: u32,
    eye: vec3f, sub_order: u32, tick: u32
) -> AudioEvent {
    let is_hero = (flags & AUDIO_FLAG_HERO) != 0u;
    let dist = distance(pos, eye);
    let score = max(audio_score_from_energy(energy, dist), 1u);
    let tick_seq = audio_pack_tick_seq(sub_order, tick);
    let tie = audio_hash_u32(emitter_id ^ audio_hash_u32(tick_seq ^ kind)) & 0xffffu;
    let sort_key = audio_pack_sort_key(is_hero, score, tie);
    let kmf = audio_pack_kind_mat_flags(kind, mat, flags);
    let safe_eid = select(audio_nan_safe_u32(emitter_id), emitter_id, audio_is_nan_safe(emitter_id));
    return AudioEvent(vec4f(pos, t_sec), vec4f(vel, max(energy, 0.0)), aux, vec4u(safe_eid, kmf, sort_key, tick_seq));
}

// ---- Listener-Centered World-Compass Polar Sector Helpers ----

// Maps world position to sector index 0..15 (8 world-compass azimuth wedges x 2 radial rings).
// Azimuth uses world compass atan2(d.x, d.z) (NOT camera-rotated) to avoid bin hopping on pan.
// Returns 0xffffffffu when outside [r_near, r_far].
fn audio_polar_sector(pos: vec3f, eye: vec3f, r_near: f32, r_mid: f32, r_far: f32) -> u32 {
    let d = pos - eye;
    let r = length(d.xz);
    if r < r_near || r > r_far {
        return 0xffffffffu;
    }
    let az = atan2(d.x, d.z);
    let u = fract((az + 3.14159265) * 0.15915494);
    let az_bin = min(u32(floor(u * 8.0)), 7u);
    let ring = select(0u, 1u, r >= r_mid);
    return (ring << 3u) | az_bin;
}

// Nominal world position for an empty/debris-only polar sector.
fn audio_polar_sector_center(sec_idx: u32, eye: vec3f, r_near: f32, r_mid: f32, r_far: f32) -> vec3f {
    let az_bin = sec_idx & 7u;
    let ring = (sec_idx >> 3u) & 1u;
    let az_mid = -3.14159265 + (f32(az_bin) + 0.5) * 0.78539816;
    let r_nom = select(0.5 * (r_near + r_mid), 0.5 * (r_mid + r_far), ring != 0u);
    return vec3f(eye.x + r_nom * sin(az_mid), max(eye.y - 1.5, 0.0), eye.z + r_nom * cos(az_mid));
}

// Helper to construct a CameraTrackRow from explicit rendered screen basis (LH/RH-safe).
fn audio_make_camera_row(
    eye: vec3f, t_sec: f32,
    fwd: vec3f, tan_half_fov_y: f32,
    right: vec3f, flags: u32,
    up: vec3f, near_m: f32,
    vel: vec3f
) -> CameraTrackRow {
    return CameraTrackRow(
        vec4f(eye, t_sec),
        vec4f(fwd, tan_half_fov_y),
        vec4f(right, f32(flags)),
        vec4f(up, near_m),
        vec4f(vel, AUDIO_SPEED_OF_SOUND),
    );
}
