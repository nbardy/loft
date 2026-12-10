// Camera-Coupled 48 kHz Binaural Spatializer & Tier-1/2/3 Mixer (pure WGSL, 0 LOC in crates/).
//
// Enforces Blueprint #13 hard invariants:
//   - <= 52 total voices (32 persistent Tier-1 + 16 pinned Tier-2 polar beds + 4 Tier-3 wet/FDTD buses)
//   - Persistent Tier-1 voice allocation by emitter_id (one-shot voices stay alive across full d/343
//     propagation + acoustic tail; valid_samples prevents stale DelayRing bleed on slot reuse)
//   - Deterministic Tier-2 polar sector pinning: slot = 32u + (emitter_id & 0xfu)
//   - Full restart determinism via AudioBusMeta[6] (restart_flag)
//   - Multi-tick CameraTrack(t) per-sample interpolation across the entire frame window + 12 ms
//     raised-cosine crossfade on CAM_FLAG_CUT
//   - VoiceProfile[kind] LUT, 4-point Catmull-Rom d(t)/343 delay + Doppler (|d tau/dt| <= 0.35),
//     ISO 9613-1 air LP, Woodworth ITD (+-0.656 ms), Brown-Duda head-shadow ILD (mono-fold safe),
//     DryVoiceBank triggers, LR4 crossover + ZoneIRBank + arrival alignment + 8-tap ER + Hadamard FDN.

{{BUS_ROWS}}
{{SPATIAL_ROWS}}
{{CROSSOVER_LR4}}

@group(1) @binding(0) var<storage, read> AudioEvents: array<AudioEvent>;
@group(1) @binding(1) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(1) @binding(2) var<storage, read> AudioBusMeta: array<u32>;
@group(1) @binding(3) var<storage, read> OcclusionOut: array<OcclusionRow>;
@group(1) @binding(4) var<storage, read> EarlyReflTaps: array<EarlyReflRow>;
@group(1) @binding(5) var<storage, read> SpatialConfig: array<SpatialConfigRow>;
@group(1) @binding(6) var<storage, read> DryVoiceBank: array<f32>;
@group(1) @binding(7) var<storage, read> DryVoiceDescs: array<DryVoiceDescRow>;
@group(1) @binding(8) var<storage, read> ZoneIRHeader: array<ZoneIRHeaderRow>;
@group(1) @binding(9) var<storage, read> ZoneIRBank: array<f32>;

@group(2) @binding(0) var<storage, read_write> VoiceStates: array<VoiceStateRow>;
@group(2) @binding(1) var<storage, read_write> DelayRing: array<f32>;
@group(2) @binding(2) var<storage, read_write> VoiceOutBuf: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> SpatialMixBuf: array<SpatialSampleRow>;
@group(2) @binding(4) var<storage, read_write> WetBusRings: array<f32>;
@group(2) @binding(5) var<storage, read_write> WetBusState: array<vec4f>;

const SP_TAU: f32 = 6.283185307179586;
const SP_PI: f32 = 3.14159265359;
const SP_HEAD_RADIUS_M: f32 = 0.0875;
const SP_MAX_DOPPLER_RATE: f32 = 0.35; // |d tau/dt| <= 0.35 (< 120 m/s)
const SP_CUT_FADE_SAMPLES: f32 = 576.0; // 12 ms @ 48 kHz

fn voice_state_zero() -> VoiceStateRow {
    return VoiceStateRow(
        vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0),
        vec4f(0.0, 1.0, 0.0, 0.0), vec4f(0.0), vec4f(0.0),
        vec4f(0.0), vec4f(0.0), vec4u(0u), vec4u(0u),
    );
}

// VoiceProfile[kind] LUT: (r_ref_m, delay_scale, gain_scale, max_dist_m).
fn voice_profile(kind: u32) -> vec4f {
    switch kind {
        case 1u: { return vec4f(2.2, 1.0, 1.00, 140.0); }  // AUDIO_KIND_IMPACT
        case 2u: { return vec4f(2.0, 1.0, 1.00, 160.0); }  // AUDIO_KIND_VOCAL_FRAME
        case 3u: { return vec4f(4.5, 1.0, 1.05, 450.0); }  // AUDIO_KIND_VOLCANO_FRAME
        case 4u: { return vec4f(1.8, 1.0, 0.85, 100.0); }  // AUDIO_KIND_BLADE_CLASH
        case 5u: { return vec4f(1.8, 1.0, 0.92,  90.0); }  // AUDIO_KIND_BODY_BLOW
        case 6u: { return vec4f(1.6, 1.0, 0.82,  80.0); }  // AUDIO_KIND_RAGDOLL_HIT
        case 7u: { return vec4f(3.0, 1.0, 0.98, 260.0); }  // AUDIO_KIND_DEBRIS_HIT
        case 8u: { return vec4f(12.0, 1.0, 1.35, 950.0); } // AUDIO_KIND_BLAST_WAVE
        case 9u: { return vec4f(18.0, 1.0, 0.80, 850.0); } // AUDIO_KIND_CROWD_CELL_BED
        default: { return vec4f(1.0, 1.0, 0.00,   1.0); }
    }
}

fn is_continuous_voice(kind: u32, flags: u32) -> bool {
    return (flags & 1u) != 0u || kind == 2u || kind == 3u || kind == 9u;
}

fn voice_tail_s(kind: u32, aux: vec4f, fs_hz: f32) -> f32 {
    var bank_s = 0.0;
    if kind < arrayLength(&DryVoiceDescs) {
        let d = DryVoiceDescs[kind];
        if d.length > 1u {
            bank_s = f32(d.length) / max(fs_hz, 1000.0);
        }
    }
    var proc_s = 0.45;
    if kind == 8u {
        proc_s = clamp(aux.w, 0.25, 2.5) * 3.0;
    } else if kind == 4u || kind == 7u {
        proc_s = 0.55;
    }
    return max(proc_s, bank_s);
}

// Stage 1: Deterministic persistent voice-slot allocator (runs BEFORE occlusion_raymarch).
// - Pins Tier-2 AUDIO_KIND_CROWD_CELL_BED deterministically to slots 32 + (emitter_id & 15).
// - Allocates Tier-1 slots 0..31 by emitter_id (match active -> claim free -> steal oldest non-HERO),
//   resetting valid_samples = 0 on fresh/reused slots so stale DelayRing samples never bleed.
@compute @workgroup_size(1)
fn allocate_voices() {
    let meta_len = arrayLength(&AudioBusMeta);
    let restart = (meta_len > 6u) && (AudioBusMeta[6] != 0u);
    let v_cap = min(SPATIAL_MAX_VOICES, arrayLength(&VoiceStates));
    if restart {
        for (var v = 0u; v < v_cap; v += 1u) {
            VoiceStates[v] = voice_state_zero();
        }
    } else {
        for (var v = 0u; v < v_cap; v += 1u) {
            VoiceStates[v].meta_u.w = VoiceStates[v].meta_u.w & (~VOICE_FLAG_SEEN_FRAME);
        }
    }

    let ev_cap = arrayLength(&AudioEvents);
    if ev_cap == 0u {
        return;
    }
    let write_cursor = select(0u, AudioBusMeta[0], meta_len > 0u);
    let frame_start = select(0u, AudioBusMeta[2], meta_len > 2u);
    let raw_count = select(write_cursor + ev_cap - frame_start, write_cursor - frame_start, write_cursor >= frame_start);
    let frame_count = min(raw_count, SPATIAL_MAX_VOICES);

    for (var i = 0u; i < frame_count; i += 1u) {
        let ev = AudioEvents[(frame_start + i) % ev_cap];
        let kind = ev.meta_u.y & 0xffu;
        let flags = (ev.meta_u.y >> 16u) & 0xffu;
        let eid = ev.meta_u.x;
        if kind == 0u {
            continue;
        }

        var slot = SPATIAL_MAX_VOICES;
        var fresh = false;

        if kind == 9u {
            // Tier-2 polar crowd bed: pinned strictly to 32 + (emitter_id & 15).
            slot = SPATIAL_MAX_TIER1 + (eid & 0xfu);
            if slot < v_cap {
                let prev = VoiceStates[slot];
                fresh = ((prev.meta_u.w & VOICE_FLAG_ACTIVE) == 0u) || (prev.meta_u.x != eid);
            }
        } else {
            // Tier-1 discrete voice: match active emitter_id -> claim inactive -> steal oldest non-HERO.
            let t1_cap = min(SPATIAL_MAX_TIER1, v_cap);
            for (var s = 0u; s < t1_cap; s += 1u) {
                let st = VoiceStates[s];
                if (st.meta_u.w & VOICE_FLAG_ACTIVE) != 0u && st.meta_u.x == eid {
                    slot = s;
                    fresh = false;
                    break;
                }
            }
            if slot >= t1_cap {
                for (var s = 0u; s < t1_cap; s += 1u) {
                    if (VoiceStates[s].meta_u.w & VOICE_FLAG_ACTIVE) == 0u {
                        slot = s;
                        fresh = true;
                        break;
                    }
                }
            }
            if slot >= t1_cap {
                var best_age = -1.0;
                for (var s = 0u; s < t1_cap; s += 1u) {
                    let st = VoiceStates[s];
                    let is_hero = ((st.meta_u.y >> 16u) & 2u) != 0u;
                    if !is_hero && st.pos_age.w > best_age {
                        best_age = st.pos_age.w;
                        slot = s;
                        fresh = true;
                    }
                }
            }
        }

        if slot >= v_cap {
            continue;
        }

        var vs = VoiceStates[slot];
        if fresh {
            vs = voice_state_zero();
        }
        let retrigger = fresh || ((flags & 8u) != 0u && abs(ev.pos_time.w - vs.synth_b.w) > 1e-4);
        if fresh {
            vs.pos_age = vec4f(ev.pos_time.xyz, 0.0);
            vs.meta2_u = vec4u(0u, 0u, 0u, 0u); // valid_samples = 0 -> zero DelayRing bleed
        }
        if retrigger {
            vs.pos_age.w = 0.0;
            vs.delay_fade.w = 0.0; // reset DryVoiceBank playhead
            vs.synth_a.z = 1.0;    // trigger modal envelope
            vs.synth_a.w = 1.0;    // trigger transient burst
            vs.synth_b.z = 1.0;    // dry excitation active
            vs.synth_b.w = ev.pos_time.w;
        }
        vs.target_pos_t = ev.pos_time;
        vs.vel_energy = ev.vel_energy;
        vs.aux = ev.aux;
        vs.meta_u.x = eid;
        vs.meta_u.y = ev.meta_u.y;
        vs.meta_u.w = VOICE_FLAG_ACTIVE | VOICE_FLAG_SEEN_FRAME;
        VoiceStates[slot] = vs;
    }
}

// ISO 9613-1 atmospheric absorption in dB/m (20 C, 50% RH, 101.325 kPa).
fn iso9613_db_per_m(hz: f32) -> f32 {
    let f2 = hz * hz;
    let a_class = 1.84e-11;
    let a_ox = 6.165e-6 * (40812.0 / (40812.0 * 40812.0 + f2));
    let a_ni = 1.150e-6 * (327.2 / (327.2 * 327.2 + f2));
    return 8.686 * f2 * (a_class + a_ox + a_ni);
}

// 1-pole bilinear minimum-phase air absorption shelf (250 Hz & 6 kHz ISO anchors).
fn air_absorption_coeffs(dist_m: f32, fs_hz: f32) -> vec3f {
    let low = pow(10.0, -dist_m * iso9613_db_per_m(250.0) / 20.0);
    let high = pow(10.0, -dist_m * iso9613_db_per_m(6000.0) / 20.0);
    let w0 = tan(SP_PI * 250.0 / fs_hz);
    let w1 = tan(SP_PI * 6000.0 / fs_hz);
    let pole = max(min(sqrt(w0 * w1), 0.9 * w1 * high / max(low, 1e-4)), w0);
    let l = (pole * pole + w0 * w0) * low * low;
    let h = (pole * pole + w1 * w1) * high * high;
    let fh_sq = max((h - l) / max(w1 * w1 - w0 * w0, 1e-9), 0.0);
    let fl_sq = max(l - fh_sq * w0 * w0, 0.0);
    let ch = sqrt(fh_sq);
    let cl = sqrt(fl_sq);
    let inv_p = 1.0 / (1.0 + pole);
    return vec3f((cl + ch) * inv_p, (cl - ch) * inv_p, (pole - 1.0) * inv_p);
}

// Brown-Duda (1998) 1-pole/1-zero spherical head-shadow filter coefficients.
// Returns (b0, b1, a1): exact unity gain at DC, +2 dB ipsi / -12 dB contra at HF ->
// bounds worst-case L+R ITD mono-fold comb notch <= 6.8 dB (<< 10 dB gate).
fn brown_duda_coeffs(cos_ear: f32, z_fwd: f32, c_mps: f32, fs_hz: f32) -> vec3f {
    let theta_ear = acos(clamp(cos_ear, -1.0, 1.0));
    let theta_min = 2.61799388; // 150 deg
    let u = min(theta_ear / theta_min, 1.0);
    var alpha = 0.755 + 0.505 * cos(SP_PI * u);
    let rear_factor = mix(1.0, 0.75, clamp(-z_fwd, 0.0, 1.0));
    alpha *= rear_factor;
    let w0 = 2.0 * c_mps / SP_HEAD_RADIUS_M;
    let tw0 = tan(w0 / (2.0 * fs_hz));
    let inv_d = 1.0 / (1.0 + tw0);
    return vec3f((alpha + tw0) * inv_d, (tw0 - alpha) * inv_d, (tw0 - 1.0) * inv_d);
}

// Zero-bleed 4-point Catmull-Rom circular delay read guarded by valid_samples.
fn ring_read_cubic(base_off: u32, ring_len: u32, write_pos: u32, delay_samples: f32, valid_samples: u32) -> f32 {
    if valid_samples < 4u || delay_samples >= f32(valid_samples - 2u) {
        return 0.0;
    }
    let clamped = clamp(delay_samples, 1.0, f32(ring_len) - 3.0);
    let i_delay = u32(floor(clamped));
    let frac = clamped - f32(i_delay);
    let i0 = (write_pos + ring_len - i_delay) % ring_len;
    let im1 = (i0 + 1u) % ring_len;
    let i1 = (i0 + ring_len - 1u) % ring_len;
    let i2 = (i0 + ring_len - 2u) % ring_len;
    let val = lr4_catmull_rom(
        DelayRing[base_off + im1],
        DelayRing[base_off + i0],
        DelayRing[base_off + i1],
        DelayRing[base_off + i2],
        frac,
    );
    // Smooth 4-sample ramp at the leading edge of valid_samples to prevent step clicks.
    let margin = clamp((f32(valid_samples - 2u) - delay_samples) * 0.25, 0.0, 1.0);
    return val * margin;
}

fn sample_dry_bank(kind: u32, playhead: f32) -> vec2f {
    if kind >= arrayLength(&DryVoiceDescs) {
        return vec2f(0.0, 0.0);
    }
    let desc = DryVoiceDescs[kind];
    if desc.length < 2u || arrayLength(&DryVoiceBank) < desc.offset + desc.length {
        return vec2f(0.0, 0.0);
    }
    if playhead < 0.0 || playhead >= f32(desc.length - 1u) {
        return vec2f(0.0, 1.0);
    }
    let i0 = u32(floor(playhead));
    let f = playhead - f32(i0);
    let s0 = DryVoiceBank[desc.offset + i0];
    let s1 = DryVoiceBank[desc.offset + i0 + 1u];
    return vec2f(mix(s0, s1, f) * desc.gain, 1.0);
}

// Physical modal/stochastic dry generator for procedural GPU voices & 16-sector crowd beds.
fn synth_dry_sample(
    kind: u32,
    mat_id: u32,
    emitter_id: u32,
    energy: f32,
    aux: vec4f,
    fs_hz: f32,
    sample_idx: u32,
    st_a: ptr<function, vec4f>,
    st_b: ptr<function, vec4f>,
) -> f32 {
    let dt = 1.0 / fs_hz;
    let rng = spatial_hash_f(emitter_id * 1664525u + sample_idx * 1013904223u + 17u);
    var a = *st_a;
    var b = *st_b;
    var out = 0.0;

    if kind == 9u {
        // AUDIO_KIND_CROWD_CELL_BED: aux = (agent_count_f, clash_rate_hz, torch_count_f, warcry_energy).
        // Broadband multi-band storm/crowd soundscape (ZERO static sine-wave buzz!):
        //   b.x = mid-band crowd roar/rain wash (~750 Hz LP), b.y = deep marching footfall rumble (~95 Hz LP),
        //   b.z = slow wind/crowd swell modulation (~3 Hz LP), b.w = band-passed distant warcry murmur.
        let n_agents = max(aux.x, 0.0);
        let inc_scale = sqrt(n_agents) * 0.011;
        let clash_rate = max(aux.y, 0.0);
        let torch_n = max(aux.z, 0.0);
        let warcry = max(aux.w, 0.0);

        let rng2 = spatial_hash_f(emitter_id * 2246822519u + sample_idx * 3266489917u + 53u);
        b.x += (dt / (dt + 0.00022)) * (rng - b.x);
        b.y += (dt / (dt + 0.00180)) * (b.x - b.y);
        b.z += (dt / (dt + 0.05500)) * (rng2 - b.z);
        b.w += (dt / (dt + 0.00055)) * ((b.x - b.y) - b.w);

        let swell = 0.72 + 0.45 * clamp(b.z * 3.5, -0.5, 0.8);
        let march = b.y * 1.95 * swell;
        // Distant storm rain & thousands of shouting voices = band-passed turbulent noise, NEVER a pure oscillator!
        let roar_bed = b.w * (0.65 + 0.85 * warcry) * swell;

        // Sparse stochastic damped steel clinks inside the sector (short metallic ping, fast decay).
        let p_trig = clamp(clash_rate * dt * 0.45, 0.0, 0.015);
        if spatial_hash_u01(emitter_id * 97u + sample_idx * 131u) < p_trig {
            a.z = clamp(a.z + 0.45, 0.0, 0.9);
            a.y = 1480.0 + 1120.0 * spatial_hash_u01(emitter_id * 17u + sample_idx * 29u);
        }
        let ring_f = select(1820.0, a.y, a.y > 400.0);
        a.x += SP_TAU * ring_f * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        a.z *= exp(-dt / 0.028);
        let clash = a.z * (0.55 * sin(a.x) + 0.45 * sin(a.x * 2.71)) * (0.7 + 0.3 * b.x);
        let torch = sqrt(torch_n) * 0.012 * (b.x - b.y) * smoothstep(0.65, 0.98, abs(rng2));

        out = inc_scale * (0.65 * march + 0.50 * roar_bed + 0.28 * clash) + torch;
    } else if kind == 4u {
        a.x += SP_TAU * (1340.0 + 280.0 * spatial_hash_f(emitter_id + 5u)) * dt;
        a.y += SP_TAU * (3120.0 + 440.0 * spatial_hash_f(emitter_id + 13u)) * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        if a.y >= SP_TAU { a.y -= SP_TAU; }
        a.z *= exp(-dt / 0.085);
        a.w *= exp(-dt / 0.008);
        b.x += (dt / (dt + 0.00018)) * (rng - b.x);
        let steel = a.z * (0.45 * sin(a.x) + 0.30 * sin(a.y) + 0.25 * sin(a.x * 2.83));
        out = clamp(energy, 0.0, 3.0) * (0.32 * steel + 0.22 * a.w * b.x);
    } else if kind == 8u {
        // Broadband seismic detonation & rolling thunder shockwave (no static 52 Hz sine drone!).
        let decay_s = clamp(aux.w, 0.25, 2.5);
        a.z *= exp(-dt / decay_s);
        a.w *= exp(-dt / 0.016);
        b.x += (dt / (dt + 0.0038)) * (rng - b.x);
        b.y += (dt / (dt + 0.0012)) * (rng - b.y);
        b.z += (dt / (dt + 0.0003)) * (rng - b.z);
        let sub_boom = b.x * 2.4 * a.z;
        let crack = b.z * 0.85 * a.w + (b.y - b.x) * 1.15 * a.z;
        out = clamp(energy, 0.0, 3.5) * (sub_boom + crack);
    } else if kind == 2u {
        let f0 = clamp(aux.z, 26.0, 260.0);
        let drive = clamp(energy, 0.0, 2.0);
        a.x += SP_TAU * f0 * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        a.y += SP_TAU * (380.0 + 320.0 * clamp(aux.x, 0.0, 1.0)) * dt;
        if a.y >= SP_TAU { a.y -= SP_TAU; }
        let pulse = pow(max(sin(a.x), 0.0), 3.0);
        b.x += (dt / (dt + 0.0005)) * (rng - b.x);
        out = drive * (0.55 * pulse * sin(a.y) + 0.20 * aux.w * b.x);
    } else if kind == 3u {
        let erup = clamp(aux.x * max(energy, 0.1), 0.0, 2.0);
        b.x += (dt / (dt + 0.0035)) * (rng - b.x);
        b.y += (dt / (dt + 0.0007)) * (rng - b.y);
        a.x += SP_TAU * 185.0 * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        if spatial_hash_u01(emitter_id * 53u + sample_idx * 29u) > 0.9992 {
            a.z = 0.65;
        }
        a.z *= exp(-dt / 0.025);
        out = erup * (0.65 * b.x + 0.25 * a.z * sin(a.x) + 0.14 * b.y);
    } else {
        var f_base = 82.0;
        var tau_d = 0.085;
        if mat_id == 4u || mat_id == 5u { f_base = 420.0; tau_d = 0.075; }
        else if mat_id == 7u { f_base = 115.0; tau_d = 0.11; }
        else if mat_id == 1u || mat_id == 2u { f_base = 68.0; tau_d = 0.12; }
        a.x += SP_TAU * f_base * dt;
        a.y += SP_TAU * (f_base * 2.13) * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        if a.y >= SP_TAU { a.y -= SP_TAU; }
        a.z *= exp(-dt / tau_d);
        a.w *= exp(-dt / 0.009);
        b.x += (dt / (dt + 0.0009)) * (rng - b.x);
        out = clamp(energy, 0.0, 4.0) * (0.55 * a.z * (0.75 * sin(a.x) + 0.25 * sin(a.y)) + 0.22 * a.w * b.x);
    }

    *st_a = a;
    *st_b = b;
    return out;
}

// Stage 3: Per-voice 48 kHz binaural synthesis, multi-tick CameraTrack interpolation,
// zero-bleed Catmull-Rom d(t)/343 delay + Doppler, Woodworth ITD, Brown-Duda head-shadow ILD.
@compute @workgroup_size(64)
fn render_voices(@builtin(global_invocation_id) gid: vec3u) {
    let v = gid.x;
    if v >= SPATIAL_MAX_VOICES || v >= arrayLength(&VoiceStates) {
        return;
    }
    let cfg = SpatialConfig[0];
    let fs_hz = select(48000.0, cfg.params0.x, cfg.params0.x > 1000.0);
    let block_n = u32(select(2000.0, cfg.params0.y, cfg.params0.y >= 1.0));
    let bus_hz = select(120.0, cfg.params0.z, cfg.params0.z >= 10.0);
    let ring_len = u32(select(16384.0, cfg.params1.x, cfg.params1.x >= 64.0));

    let meta_len = arrayLength(&AudioBusMeta);
    let cur_tick = select(0u, AudioBusMeta[7], meta_len > 7u);
    let cam_cap = max(arrayLength(&CameraTrack), 1u);

    var vs = VoiceStates[v];
    let out_base = v * block_n;
    if (vs.meta_u.w & VOICE_FLAG_ACTIVE) == 0u {
        for (var s = 0u; s < block_n; s += 1u) {
            VoiceOutBuf[out_base + s] = vec4f(0.0);
        }
        return;
    }

    let kind = vs.meta_u.y & 0xffu;
    let mat_id = (vs.meta_u.y >> 8u) & 0xffu;
    let flags = (vs.meta_u.y >> 16u) & 0xffu;
    let emitter_id = vs.meta_u.x;
    let seen_this_frame = (vs.meta_u.w & VOICE_FLAG_SEEN_FRAME) != 0u;
    let is_cont = is_continuous_voice(kind, flags);
    let prof = voice_profile(kind);
    let tail_s = voice_tail_s(kind, vs.aux, fs_hz);

    var occ = vec4f(0.0, 18000.0, 1.0, 1.0);
    if v < arrayLength(&OcclusionOut) && OcclusionOut[v].meta_u.z != 0u {
        occ = OcclusionOut[v].occ_fc_gain_dist;
    }

    let p0 = vs.pos_age.xyz;
    let p1 = vs.target_pos_t.xyz;
    let ring_base = v * ring_len;
    var write_pos = vs.meta_u.z % ring_len;
    var valid_samples = vs.meta2_u.x;
    var last_cut_tick = vs.meta2_u.y;
    var cur_delay = vs.delay_fade.x;
    var cut_u = vs.delay_fade.y;
    var gain_env = vs.delay_fade.z;
    var playhead = vs.delay_fade.w;
    var air_z = vs.air_occ_state.xy;
    var occ_z = vs.air_occ_state.zw;
    var hs_l = vs.hs_state.xy;
    var hs_r = vs.hs_state.zw;
    var st_a = vs.synth_a;
    var st_b = vs.synth_b;
    var age_s = vs.pos_age.w;

    let fc_occ = clamp(occ.y, 180.0, 18000.0);
    let g_occ = clamp(occ.z, 0.1, 1.0);
    let a_occ = clamp(1.0 - exp(-SP_TAU * fc_occ / fs_hz), 0.005, 1.0);
    let env_step = 1.0 / 576.0; // 12 ms click-free fade
    let dt = 1.0 / fs_hz;

    // Multi-tick CameraTrack span for this video frame (e.g. 5 ticks @ 24 fps / 120 Hz).
    let ticks_per_frame = max(1.0, (f32(block_n) / fs_hz) * bus_hz);
    let tick_start_f = max(0.0, f32(cur_tick) - ticks_per_frame);

    for (var s = 0u; s < block_n; s += 1u) {
        let frac_blk = (f32(s) + 0.5) / f32(block_n);
        let tick_f = tick_start_f + frac_blk * ticks_per_frame;
        let t0 = min(u32(floor(tick_f)), cam_cap - 1u);
        let t1 = min(t0 + 1u, cam_cap - 1u);
        let u_cam = clamp(tick_f - f32(t0), 0.0, 1.0);
        let cam0 = CameraTrack[t0];
        let cam1 = CameraTrack[t1];
        let cam1_flags = u32(max(cam1.right_flags.w + 0.5, 0.0));
        let cut_here = ((cam1_flags & 2u) != 0u) && (t1 != last_cut_tick);
        if cut_here {
            cut_u = 0.0;
            last_cut_tick = t1;
        }
        let hold_cut = (cam1_flags & 2u) != 0u;
        let eye = select(mix(cam0.eye_time.xyz, cam1.eye_time.xyz, u_cam), cam1.eye_time.xyz, hold_cut);
        let fwd = normalize(select(mix(cam0.fwd_fov.xyz, cam1.fwd_fov.xyz, u_cam), cam1.fwd_fov.xyz, hold_cut));
        let right = normalize(select(mix(cam0.right_flags.xyz, cam1.right_flags.xyz, u_cam), cam1.right_flags.xyz, hold_cut));
        let c_mps = select(343.0, cam1.vel_c.w, cam1.vel_c.w > 100.0);
        let pos_e = mix(p0, p1, frac_blk);

        // 1. Dry sample (DryVoiceBank if bound, else procedural GPU synth).
        // One-shot voices stop dry excitation once their source tail finishes, while staying
        // alive in DelayRing until age_s > (cur_delay / fs_hz) + tail_s + 0.05.
        var dry = 0.0;
        let dry_on = select(age_s <= tail_s, seen_this_frame, is_cont);
        if dry_on {
            let bank_res = sample_dry_bank(kind, playhead);
            if bank_res.y > 0.5 {
                dry = bank_res.x * clamp(vs.vel_energy.w, 0.0, 2.5);
                playhead += 1.0;
            } else {
                dry = synth_dry_sample(
                    kind, mat_id, emitter_id, vs.vel_energy.w, vs.aux,
                    fs_hz, cur_tick * block_n + s, &st_a, &st_b,
                );
            }
        }
        DelayRing[ring_base + write_pos] = dry;
        valid_samples = min(valid_samples + 1u, ring_len);

        // 2. Retarded propagation delay d(t)/343 with |d tau/dt| <= 0.35 Doppler clamp.
        let to_src = pos_e - eye;
        let dist = max(length(to_src), 0.05);
        let u_dir = to_src / dist;
        let tau_target = clamp((dist / c_mps) * fs_hz * prof.y, 2.0, f32(ring_len) - 4.0);
        if cur_delay < 1.0 || cut_here {
            cur_delay = tau_target;
        } else {
            cur_delay += clamp(tau_target - cur_delay, -SP_MAX_DOPPLER_RATE, SP_MAX_DOPPLER_RATE);
        }

        // 3. Woodworth spherical-head ITD (+-0.656 ms) applied asymmetrically to L/R taps.
        let sin_th = clamp(dot(u_dir, right), -1.0, 1.0);
        let z_fwd = dot(u_dir, fwd);
        let theta = asin(sin_th);
        let dt_itd_samples = (SP_HEAD_RADIUS_M / c_mps) * (theta + sin_th) * fs_hz;
        let tau_l = cur_delay + max(0.0, dt_itd_samples);
        let tau_r = cur_delay + max(0.0, -dt_itd_samples);
        var xl = ring_read_cubic(ring_base, ring_len, write_pos, tau_l, valid_samples);
        var xr = ring_read_cubic(ring_base, ring_len, write_pos, tau_r, valid_samples);

        // 4. Distance spreading + ISO 9613-1 air absorption + SDF terrain occlusion LP.
        let g_dist = (prof.x / max(dist, prof.x)) * (1.0 - smoothstep(prof.w * 0.85, prof.w, dist));
        let air_c = air_absorption_coeffs(dist, fs_hz);
        let al_out = air_c.x * xl + air_z.x;
        air_z.x = air_c.y * xl - air_c.z * al_out;
        let ar_out = air_c.x * xr + air_z.y;
        air_z.y = air_c.y * xr - air_c.z * ar_out;

        occ_z.x += a_occ * (al_out - occ_z.x);
        occ_z.y += a_occ * (ar_out - occ_z.y);
        let g_tot = g_dist * g_occ;
        xl = occ_z.x * g_tot;
        xr = occ_z.y * g_tot;

        // 5. Brown-Duda 1-pole/1-zero head-shadow ILD per ear (mono-fold notch <= 6.8 dB).
        let c_hs_l = brown_duda_coeffs(-sin_th, z_fwd, c_mps, fs_hz);
        let c_hs_r = brown_duda_coeffs( sin_th, z_fwd, c_mps, fs_hz);
        let yl = c_hs_l.x * xl + c_hs_l.y * hs_l.x - c_hs_l.z * hs_l.y;
        hs_l = vec2f(xl, yl);
        let yr = c_hs_r.x * xr + c_hs_r.y * hs_r.x - c_hs_r.z * hs_r.y;
        hs_r = vec2f(xr, yr);

        // 6. Persistent lifetime envelope + 12 ms raised-cosine camera-cut crossfade.
        let in_flight = age_s <= (cur_delay * dt + tail_s + 0.05);
        let keep_alive = select(in_flight, seen_this_frame, is_cont);
        let target_env = select(0.0, prof.z, keep_alive && prof.z > 0.0);
        gain_env += clamp(target_env - gain_env, -env_step, env_step);
        cut_u = min(cut_u + 1.0 / SP_CUT_FADE_SAMPLES, 1.0);
        let cut_gain = 0.5 - 0.5 * cos(SP_PI * cut_u);
        let g_out = gain_env * cut_gain;

        let mono_pre = 0.5 * (yl + yr) * g_out;
        VoiceOutBuf[out_base + s] = vec4f(yl * g_out, yr * g_out, mono_pre, f32(kind));
        write_pos = (write_pos + 1u) % ring_len;
        age_s += dt;
    }

    let still_alive = select(age_s <= (cur_delay * dt + tail_s + 0.05), seen_this_frame, is_cont);
    vs.pos_age = vec4f(p1, age_s);
    vs.delay_fade = vec4f(cur_delay, cut_u, gain_env, playhead);
    vs.air_occ_state = vec4f(air_z, occ_z);
    vs.hs_state = vec4f(hs_l, hs_r);
    vs.synth_a = st_a;
    vs.synth_b = st_b;
    vs.meta_u.z = write_pos;
    vs.meta2_u.x = valid_samples;
    vs.meta2_u.y = last_cut_tick;
    if !still_alive && gain_env < 1e-4 {
        vs.meta_u.w = 0u;
    }
    VoiceStates[v] = vs;
}

// Stage 4: Tier-3 Wet Bus + LR4 Crossover + ZoneIRBank + Arrival Alignment + 8-Tap ER + Hadamard FDN.
@compute @workgroup_size(1)
fn mix_wet_buses() {
    let cfg = SpatialConfig[0];
    let fs_hz = select(48000.0, cfg.params0.x, cfg.params0.x > 1000.0);
    let block_n = u32(select(2000.0, cfg.params0.y, cfg.params0.y >= 1.0));
    let fx_hz = select(480.0, cfg.params0.w, cfg.params0.w > 40.0);
    let ambient_gain = max(cfg.params1.z, 0.0);
    let wall_sigma = select(58.0, cfg.params1.w, cfg.params1.w > 1.0);

    let meta_len = arrayLength(&AudioBusMeta);
    let restart = (meta_len > 6u) && (AudioBusMeta[6] != 0u);
    let cur_tick = select(0u, AudioBusMeta[7], meta_len > 7u);
    let cam_cap = max(arrayLength(&CameraTrack), 1u);
    let cam = CameraTrack[min(cur_tick, cam_cap - 1u)];
    let right_cam = normalize(select(vec3f(1.0, 0.0, 0.0), cam.right_flags.xyz, length(cam.right_flags.xyz) > 0.1));

    if restart {
        let ring_n = arrayLength(&WetBusRings);
        for (var k = 0u; k < ring_n; k += 1u) {
            WetBusRings[k] = 0.0;
        }
        let st_n = arrayLength(&WetBusState);
        for (var k = 0u; k < st_n; k += 1u) {
            WetBusState[k] = vec4f(0.0);
        }
    }

    let lr4_c = lr4_design(fx_hz, fs_hz);
    var lr4_l = Lr4State(WetBusState[3].xy, WetBusState[3].zw, WetBusState[4].xy, WetBusState[4].zw);
    var lr4_r = Lr4State(WetBusState[5].xy, WetBusState[5].zw, WetBusState[6].xy, WetBusState[6].zw);

    var er_wp = u32(WetBusState[0].x) % SPATIAL_ER_RING_LEN;
    var fdn_p0 = u32(WetBusState[0].y) % SPATIAL_FDN_LEN0;
    var fdn_p1 = u32(WetBusState[0].z) % SPATIAL_FDN_LEN1;
    var fdn_p2 = u32(WetBusState[0].w) % SPATIAL_FDN_LEN2;
    var fdn_p3 = u32(WetBusState[1].x) % SPATIAL_FDN_LEN3;
    var fdn_lp = vec4f(WetBusState[1].yzw, WetBusState[2].x);
    var zone_wp = u32(WetBusState[2].y) % 256u;
    var sample_ctr = u32(WetBusState[2].w);

    let fdn_off0 = SPATIAL_ER_RING_LEN;
    let fdn_off1 = fdn_off0 + SPATIAL_FDN_LEN0;
    let fdn_off2 = fdn_off1 + SPATIAL_FDN_LEN1;
    let fdn_off3 = fdn_off2 + SPATIAL_FDN_LEN2;
    let zone_off = fdn_off3 + SPATIAL_FDN_LEN3;
    let align_l_off = zone_off + 256u;
    let align_r_off = align_l_off + 256u;

    var zh = ZoneIRHeaderRow(0u, 1u, 0.0, 0.0);
    if arrayLength(&ZoneIRHeader) > 0u {
        zh = ZoneIRHeader[0];
    }
    let ir_taps = min(zh.ir_len, min(256u, arrayLength(&ZoneIRBank)));
    let align_delay = clamp(zh.arrival_samples, 0.0, 250.0);
    let use_align = (ir_taps > 0u) && (zh.wet_gain > 0.0) && (align_delay > 0.5);
    let fdn_fb = clamp(mix(0.84, 0.62, clamp((wall_sigma - 45.0) / 250.0, 0.0, 1.0)), 0.50, 0.86);
    let fdn_damp = clamp(mix(0.28, 0.65, clamp((wall_sigma - 45.0) / 250.0, 0.0, 1.0)), 0.15, 0.75);

    for (var s = 0u; s < block_n; s += 1u) {
        var dir_l = 0.0;
        var dir_r = 0.0;
        var wet_in = 0.0;
        var tap_rumble = 0.0;
        var tap_vocal = 0.0;
        var tap_impact = 0.0;
        var tap_hf = 0.0;

        for (var v = 0u; v < SPATIAL_MAX_VOICES; v += 1u) {
            let row = VoiceOutBuf[v * block_n + s];
            dir_l += row.x;
            dir_r += row.y;
            wet_in += row.z;
            let k = u32(row.w + 0.5);
            let m = 0.5 * (row.x + row.y);
            if k == 2u { tap_vocal += m; }
            else if k == 3u || k == 8u { tap_rumble += m; }
            else if k == 1u || k == 5u || k == 6u || k == 7u { tap_impact += m; }
            else if k == 4u || k == 9u { tap_hf += m; }
        }

        let sp_l = lr4_split(dir_l, lr4_c, &lr4_l);
        let sp_r = lr4_split(dir_r, lr4_c, &lr4_r);

        WetBusRings[zone_off + zone_wp] = 0.5 * (sp_l.x + sp_r.x);
        WetBusRings[align_l_off + zone_wp] = sp_l.y;
        WetBusRings[align_r_off + zone_wp] = sp_r.y;
        var fdtd_low_l = sp_l.x;
        var fdtd_low_r = sp_r.x;
        var high_aligned_l = sp_l.y;
        var high_aligned_r = sp_r.y;
        if ir_taps > 0u && zh.wet_gain > 0.0 {
            var conv = 0.0;
            for (var k = 0u; k < ir_taps; k += 1u) {
                let idx = (zone_wp + 256u - k) % 256u;
                conv += WetBusRings[zone_off + idx] * ZoneIRBank[k];
            }
            fdtd_low_l = mix(sp_l.x, conv, clamp(zh.wet_gain, 0.0, 1.0));
            fdtd_low_r = mix(sp_r.x, conv, clamp(zh.wet_gain, 0.0, 1.0));
        }
        if use_align {
            let id = u32(floor(align_delay));
            let fr = align_delay - f32(id);
            let i0 = (zone_wp + 256u - id) % 256u;
            let im1 = (i0 + 1u) % 256u;
            let i1 = (i0 + 255u) % 256u;
            let i2 = (i0 + 254u) % 256u;
            high_aligned_l = lr4_catmull_rom(
                WetBusRings[align_l_off + im1], WetBusRings[align_l_off + i0],
                WetBusRings[align_l_off + i1], WetBusRings[align_l_off + i2], fr,
            );
            high_aligned_r = lr4_catmull_rom(
                WetBusRings[align_r_off + im1], WetBusRings[align_r_off + i0],
                WetBusRings[align_r_off + i1], WetBusRings[align_r_off + i2], fr,
            );
        }

        WetBusRings[er_wp] = wet_in;
        var er_l = 0.0;
        var er_r = 0.0;
        for (var t = 0u; t < SPATIAL_ER_TAPS; t += 1u) {
            let tap = EarlyReflTaps[t];
            if tap.gain_hard_dist_valid.w > 0.5 {
                let d_samp = clamp(tap.dir_delay.w * fs_hz, 4.0, f32(SPATIAL_ER_RING_LEN - 2u));
                let i_d = u32(d_samp);
                let idx = (er_wp + SPATIAL_ER_RING_LEN - i_d) % SPATIAL_ER_RING_LEN;
                let sig_er = WetBusRings[idx] * tap.gain_hard_dist_valid.x * 0.22;
                let pan = clamp(dot(tap.dir_delay.xyz, right_cam), -1.0, 1.0);
                er_l += sig_er * (0.5 - 0.35 * pan);
                er_r += sig_er * (0.5 + 0.35 * pan);
            }
        }

        let y0 = WetBusRings[fdn_off0 + fdn_p0];
        let y1 = WetBusRings[fdn_off1 + fdn_p1];
        let y2 = WetBusRings[fdn_off2 + fdn_p2];
        let y3 = WetBusRings[fdn_off3 + fdn_p3];
        fdn_lp = mix(vec4f(y0, y1, y2, y3), fdn_lp, fdn_damp);
        let h0 = 0.5 * (fdn_lp.x + fdn_lp.y + fdn_lp.z + fdn_lp.w);
        let h1 = 0.5 * (fdn_lp.x - fdn_lp.y + fdn_lp.z - fdn_lp.w);
        let h2 = 0.5 * (fdn_lp.x + fdn_lp.y - fdn_lp.z - fdn_lp.w);
        let h3 = 0.5 * (fdn_lp.x - fdn_lp.y - fdn_lp.z + fdn_lp.w);
        let fdn_in = (wet_in + 0.5 * (er_l + er_r)) * 0.12;
        WetBusRings[fdn_off0 + fdn_p0] = fdn_in + fdn_fb * h0;
        WetBusRings[fdn_off1 + fdn_p1] = fdn_in + fdn_fb * h1;
        WetBusRings[fdn_off2 + fdn_p2] = fdn_in + fdn_fb * h2;
        WetBusRings[fdn_off3 + fdn_p3] = fdn_in + fdn_fb * h3;
        let fdn_l = 0.16 * (fdn_lp.x - fdn_lp.y + fdn_lp.z - fdn_lp.w);
        let fdn_r = 0.16 * (fdn_lp.x + fdn_lp.y - fdn_lp.z - fdn_lp.w);

        let amb_l = ambient_gain * 0.02 * spatial_hash_f(sample_ctr * 3u + 1u);
        let amb_r = ambient_gain * 0.02 * spatial_hash_f(sample_ctr * 3u + 2u);

        let out_l = lr4_recombine(fdtd_low_l, high_aligned_l) + er_l + fdn_l + amb_l;
        let out_r = lr4_recombine(fdtd_low_r, high_aligned_r) + er_r + fdn_r + amb_r;

        SpatialMixBuf[s] = SpatialSampleRow(
            vec4f(out_l, out_r, 0.0, 0.0),
            vec4f(tap_rumble, tap_vocal, tap_impact, tap_hf),
        );

        er_wp = (er_wp + 1u) % SPATIAL_ER_RING_LEN;
        fdn_p0 = (fdn_p0 + 1u) % SPATIAL_FDN_LEN0;
        fdn_p1 = (fdn_p1 + 1u) % SPATIAL_FDN_LEN1;
        fdn_p2 = (fdn_p2 + 1u) % SPATIAL_FDN_LEN2;
        fdn_p3 = (fdn_p3 + 1u) % SPATIAL_FDN_LEN3;
        zone_wp = (zone_wp + 1u) % 256u;
        sample_ctr += 1u;
    }

    WetBusState[0] = vec4f(f32(er_wp), f32(fdn_p0), f32(fdn_p1), f32(fdn_p2));
    WetBusState[1] = vec4f(f32(fdn_p3), fdn_lp.x, fdn_lp.y, fdn_lp.z);
    WetBusState[2] = vec4f(fdn_lp.w, f32(zone_wp), 0.0, f32(sample_ctr));
    WetBusState[3] = vec4f(lr4_l.lp1, lr4_l.lp2);
    WetBusState[4] = vec4f(lr4_l.hp1, lr4_l.hp2);
    WetBusState[5] = vec4f(lr4_r.lp1, lr4_r.lp2);
    WetBusState[6] = vec4f(lr4_r.hp1, lr4_r.hp2);
}
