// Spatializer-local std430 storage structs (0 LOC in crates/).
// Designed to compose cleanly alongside stdlib/audio/bus_rows.wgsl (Blueprint #13).

const SPATIAL_MAX_TIER1: u32 = 32u;
const SPATIAL_MAX_TIER2: u32 = 16u;
const SPATIAL_MAX_VOICES: u32 = 48u; // + 4 Tier-3 wet/FDTD buses = 52 hard cap
const SPATIAL_ER_TAPS: u32 = 8u;
const SPATIAL_LIMITER_LOOKAHEAD: u32 = 144u; // 3.0 ms @ 48 kHz
const SPATIAL_FDN_LEN0: u32 = 1499u;
const SPATIAL_FDN_LEN1: u32 = 1997u;
const SPATIAL_FDN_LEN2: u32 = 2671u;
const SPATIAL_FDN_LEN3: u32 = 3541u;
const SPATIAL_FDN_TOTAL: u32 = 9708u; // 1499 + 1997 + 2671 + 3541
const SPATIAL_ER_RING_LEN: u32 = 48000u; // 1.0 s max ER delay (~171 m one-way)

const VOICE_FLAG_ACTIVE: u32 = 1u;
const VOICE_FLAG_SEEN_FRAME: u32 = 2u;

// 32 B: runtime spatializer configuration.
// params0 = (fs_hz [48000], block_samples [2000 or 800], bus_hz [120 or 60], crossover_hz [480/110/2000])
// params1 = (ring_len_per_voice, total_clip_samples, ambient_gain, wall_sigma)
struct SpatialConfigRow {
    params0: vec4f,
    params1: vec4f,
}

// 32 B: 120/60 Hz Fresnel-zone SDF occlusion result per persistent voice slot (0..47).
// occ_fc_gain_dist = (occ_01, fc_occ_hz, g_occ, dist_m)
// meta_u = (emitter_id, kind_mat_flags, valid_01, tick)
struct OcclusionRow {
    occ_fc_gain_dist: vec4f,
    meta_u: vec4u,
}

// 32 B: SDF-raycast canyon early reflection tap around the listener.
// dir_delay = (dir_x, dir_y, dir_z, delay_s)
// gain_hard_dist_valid = (refl_gain, hardness_01, hit_dist_m, valid_01)
struct EarlyReflRow {
    dir_delay: vec4f,
    gain_hard_dist_valid: vec4f,
}

// 176 B (11 x vec4): persistent per-voice DSP & event state across frames.
// Slots 0..31 = Tier-1 persistent voices (allocated by emitter_id, preserved across d/343 flight).
// Slots 32..47 = Tier-2 world-compass polar crowd sectors (deterministically pinned to 32 + (emitter_id & 15)).
struct VoiceStateRow {
    pos_age: vec4f,       // (prev_x, prev_y, prev_z, age_s)
    target_pos_t: vec4f,  // (cur_x, cur_y, cur_z, event_t_sec)
    vel_energy: vec4f,    // (vx, vy, vz, energy_or_drive)
    aux: vec4f,           // kind-specific physical parameters
    delay_fade: vec4f,    // (cur_delay_samples, cut_fade_u, gain_env, playhead_samples)
    air_occ_state: vec4f, // (air_l_z, air_r_z, occ_l_z, occ_r_z)
    hs_state: vec4f,      // (hs_l_x1, hs_l_y1, hs_r_x1, hs_r_y1)
    synth_a: vec4f,       // (phase0, phase1, env0, env1)
    synth_b: vec4f,       // (lp0, lp1, dry_active_f, last_event_t)
    meta_u: vec4u,        // (emitter_id, kind_mat_flags, ring_write_pos, active_flags)
    meta2_u: vec4u,       // (valid_samples, last_cut_tick, spare0, spare1) [all NaN-safe < 0x7f800000]
}

// 16 B: DryVoiceBank entry descriptor indexed by voice kind (0..9) or slot.
struct DryVoiceDescRow {
    offset: u32,
    length: u32,
    base_rate: f32,
    gain: f32,
}

// 16 B: Baked real-SDF 3D FDTD Zone IR header.
struct ZoneIRHeaderRow {
    ir_len: u32,
    decimation: u32,
    arrival_samples: f32,
    wet_gain: f32,
}

// 32 B: Pre-limiter stereo sample + 4 isolated physical bus taps for AudioSignals.
// lr_pad = (mix_L, mix_R, 0, 0)
// taps   = (rumble_s, vocal_s, impact_s, hf_crackle_s)
struct SpatialSampleRow {
    lr_pad: vec4f,
    taps: vec4f,
}

// 16 B: 144-sample causal lookahead limiter ring slot.
struct LimiterRingRow {
    l: f32,
    r: f32,
    tp: f32,
    pad: f32,
}

// Deterministic PCG hash returning [-1, 1] for decorrelated procedural textures.
fn spatial_hash_f(seed: u32) -> f32 {
    var k = seed * 747796405u + 2891336453u;
    k = ((k >> ((k >> 28u) + 4u)) ^ k) * 277803737u;
    return 2.0 * f32((k >> 22u) ^ k) / 4294967295.0 - 1.0;
}

fn spatial_hash_u01(seed: u32) -> f32 {
    return 0.5 * spatial_hash_f(seed) + 0.5;
}
