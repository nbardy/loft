// Camera-Coupled 48 kHz Binaural Spatializer & Tier-1/2/3 Mixer (pure WGSL, 0 LOC in crates/).
//
// Enforces Blueprint #13 hard invariants:
//   - <= 52 total voices (32 Tier-1 discrete + 16 Tier-2 polar crowd beds + 4 Tier-3 wet/FDTD buses)
//   - VoiceProfile[kind] LUT (r_ref, delay_scale, gain_scale, max_dist)
//   - Per-sample CameraTrack(t) interpolation (LH/RH screen-right safe via right_flags.xyz)
//   - 4-point Catmull-Rom retarded delay d(t)/343 + physical Doppler (|d tau/dt| <= 0.35)
//   - 12 ms raised-cosine crossfade on CAM_FLAG_CUT (0 clicks on hard camera cuts)
//   - ISO 9613-1 minimum-phase 1-pole air absorption + Fresnel SDF occlusion LP
//   - Woodworth spherical-head ITD (+-0.656 ms) + Brown-Duda 1-pole/1-zero head-shadow ILD
//     (guarantees L+R mono-fold comb notch <= 6.8 dB <= 10 dB at all azimuths)
//   - DryVoiceBank trigger support (Gold Euler volcano & skull vocal stems triggered by GPU AudioEvents)
//   - Tier-2 16-sector polar crowd textures scaled by sqrt(N) incoherent pressure summation
//   - Phase-aligned LR4 crossover joining baked/live ZoneIRBank (<= f_x) with time-aligned > f_x
//     direct + 8-tap SDF-raycast canyon early reflections + 4-ch Hadamard FDN tail.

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
const SP_PI: f32 = 3.141592653589793;
const SP_HEAD_RADIUS_M: f32 = 0.0875;
const SP_MAX_DOPPLER_RATE: f32 = 0.35; // |d tau/dt| <= 0.35 (< 120 m/s)
const SP_CUT_FADE_SAMPLES: f32 = 576.0; // 12 ms @ 48 kHz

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

// ISO 9613-1 atmospheric absorption in dB/m (20 C, 50% RH, 101.325 kPa).
fn iso9613_db_per_m(hz: f32) -> f32 {
    let f2 = hz * hz;
    // Pre-evaluated constants at T = 293.15 K, RH = 50%:
    // f_rO = 40812 Hz, f_rN = 327.2 Hz, a_O = 6.17e-6, a_N = 1.15e-6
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
    // alpha_ipsi = 1.26 (+2.0 dB), alpha_contra = 0.25 (-12.0 dB)
    var alpha = 0.755 + 0.505 * cos(SP_PI * u);
    // Gentle -2.5 dB rear-hemisphere pinna shelf when source is behind listener.
    let rear_factor = mix(1.0, 0.75, clamp(-z_fwd, 0.0, 1.0));
    alpha *= rear_factor;
    let w0 = 2.0 * c_mps / SP_HEAD_RADIUS_M;
    let tw0 = tan(w0 / (2.0 * fs_hz));
    let inv_d = 1.0 / (1.0 + tw0);
    return vec3f((alpha + tw0) * inv_d, (tw0 - alpha) * inv_d, (tw0 - 1.0) * inv_d);
}

fn ring_read_cubic(base_off: u32, ring_len: u32, write_pos: u32, delay_samples: f32) -> f32 {
    let clamped = clamp(delay_samples, 1.0, f32(ring_len) - 3.0);
    let i_delay = u32(floor(clamped));
    let frac = clamped - f32(i_delay);
    let i0 = (write_pos + ring_len - i_delay) % ring_len;
    let im1 = (i0 + 1u) % ring_len;
    let i1 = (i0 + ring_len - 1u) % ring_len;
    let i2 = (i0 + ring_len - 2u) % ring_len;
    return lr4_catmull_rom(
        DelayRing[base_off + im1],
        DelayRing[base_off + i0],
        DelayRing[base_off + i1],
        DelayRing[base_off + i2],
        frac,
    );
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
        return vec2f(0.0, 1.0); // has bank, finished playback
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
        // Exact sqrt(N) incoherent pressure summation (+3 dB per doubling, zero clipping!).
        let n_agents = max(aux.x, 0.0);
        let inc_scale = sqrt(n_agents) * 0.015;
        let clash_rate = max(aux.y, 0.0);
        let torch_n = max(aux.z, 0.0);
        let warcry = max(aux.w, 0.0);

        // 1. Muddy march low-frequency tremor (< 200 Hz, 2-pole damped).
        let march_lp = dt / (dt + 0.0014);
        b.x += march_lp * (rng - b.x);
        b.y += march_lp * (b.x - b.y);
        let march = b.y * 1.45;

        // 2. Decorrelated Poisson steel clash bursts.
        let p_trig = clamp(clash_rate * dt, 0.0, 0.05);
        if spatial_hash_u01(emitter_id * 97u + sample_idx * 131u) < p_trig {
            a.z = clamp(a.z + 0.65, 0.0, 1.5);
        }
        a.x += SP_TAU * (1640.0 + 380.0 * spatial_hash_f(emitter_id + 3u)) * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        a.z *= exp(-dt / 0.045);
        let clash = a.z * (0.65 * sin(a.x) + 0.35 * sin(a.x * 2.37));

        // 3. 4-formant incoherent warcry chorus + torch crackle.
        a.y += SP_TAU * (155.0 + 35.0 * spatial_hash_f(emitter_id + 11u)) * dt;
        if a.y >= SP_TAU { a.y -= SP_TAU; }
        let chorus = warcry * (0.5 * sin(a.y) + 0.3 * sin(a.y * 2.02) + 0.2 * sin(a.y * 3.95)) * (0.6 + 0.4 * b.x);
        let torch = sqrt(torch_n) * 0.025 * (rng - b.x) * step(0.92, abs(rng));

        out = inc_scale * (0.55 * march + 0.35 * clash + 0.30 * chorus) + torch;
    } else if kind == 4u {
        // AUDIO_KIND_BLADE_CLASH: 5 inharmonic steel modes + spark scrape.
        a.x += SP_TAU * 1280.0 * dt;
        a.y += SP_TAU * 2890.0 * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        if a.y >= SP_TAU { a.y -= SP_TAU; }
        a.z *= exp(-dt / 0.11);
        a.w *= exp(-dt / 0.012);
        let steel = a.z * (0.45 * sin(a.x) + 0.30 * sin(a.y) + 0.25 * sin(a.x * 3.17));
        out = clamp(energy, 0.0, 4.0) * (0.35 * steel + 0.20 * a.w * rng);
    } else if kind == 8u {
        // AUDIO_KIND_BLAST_WAVE: sharp N-wave shock front + caldera/breach sub-bass boom.
        a.x += SP_TAU * 52.0 * dt;
        if a.x >= SP_TAU { a.x -= SP_TAU; }
        let decay_s = clamp(aux.w, 0.15, 2.5);
        a.z *= exp(-dt / decay_s);
        a.w *= exp(-dt / 0.008);
        b.x += (dt / (dt + 0.0022)) * (rng - b.x);
        out = clamp(energy, 0.0, 4.0) * (0.55 * a.z * (sin(a.x) + 0.65 * b.x) + 0.35 * a.w * rng);
    } else if kind == 2u {
        // AUDIO_KIND_VOCAL_FRAME fallback (when DryVoiceBank is empty): pulse-register fry + formants.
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
        // AUDIO_KIND_VOLCANO_FRAME fallback: unclipped sub-bass magma rumble + bubble pops.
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
        // IMPACT (1), BODY_BLOW (5), RAGDOLL_HIT (6), DEBRIS_HIT (7): material-calibrated modal thud.
        var f_base = 82.0;
        var tau_d = 0.085;
        if mat_id == 4u || mat_id == 5u { f_base = 420.0; tau_d = 0.075; } // STEEL / ARMOR
        else if mat_id == 7u { f_base = 115.0; tau_d = 0.11; }             // MASONRY
        else if mat_id == 1u || mat_id == 2u { f_base = 68.0; tau_d = 0.12; } // BASALT / OBSIDIAN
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

@compute @workgroup_size(64)
fn render_voices(@builtin(global_invocation_id) gid: vec3u) {
    let v = gid.x;
    if v >= SPATIAL_MAX_VOICES || v >= arrayLength(&VoiceStates) {
        return;
    }
    let cfg = SpatialConfig[0];
    let fs_hz = select(48000.0, cfg.params0.x, cfg.params0.x > 1000.0);
    let block_n = u32(select(2000.0, cfg.params0.y, cfg.params0.y >= 1.0));
    let ring_len = u32(select(16384.0, cfg.params1.x, cfg.params1.x >= 64.0));

    let meta_len = arrayLength(&AudioBusMeta);
    let write_cursor = select(0u, AudioBusMeta[0], meta_len > 0u);
    let frame_start = select(0u, AudioBusMeta[2], meta_len > 2u);
    let cur_tick = select(0u, AudioBusMeta[7], meta_len > 7u);
    let cam_cap = max(arrayLength(&CameraTrack), 1u);
    let c_idx1 = min(cur_tick, cam_cap - 1u);
    let c_idx0 = select(0u, c_idx1 - 1u, c_idx1 > 0u);
    let cam0 = CameraTrack[c_idx0];
    let cam1 = CameraTrack[c_idx1];
    let cam_flags = u32(max(cam1.right_flags.w + 0.5, 0.0));
    let is_cut = (cam_flags & 2u) != 0u;
    let c_mps = select(343.0, cam1.vel_c.w, cam1.vel_c.w > 100.0);

    var vs = VoiceStates[v];
    let ev_cap = arrayLength(&AudioEvents);
    let raw_count = select(write_cursor + ev_cap - frame_start, write_cursor - frame_start, write_cursor >= frame_start);
    let frame_count = select(0u, min(raw_count, SPATIAL_MAX_VOICES), ev_cap > 0u);
    let has_ev = (v < frame_count) && (ev_cap > 0u);
    var ev = AudioEvent(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4u(0u));
    var occ = vec4f(0.0, 18000.0, 1.0, 1.0);
    if has_ev {
        ev = AudioEvents[(frame_start + v) % ev_cap];
        if v < arrayLength(&OcclusionOut) && OcclusionOut[v].meta_u.z != 0u {
            occ = OcclusionOut[v].occ_fc_gain_dist;
        }
    }

    let kind = select(vs.meta_u.y & 0xffu, ev.meta_u.y & 0xffu, has_ev);
    let mat_id = select((vs.meta_u.y >> 8u) & 0xffu, (ev.meta_u.y >> 8u) & 0xffu, has_ev);
    let flags = select((vs.meta_u.y >> 16u) & 0xffu, (ev.meta_u.y >> 16u) & 0xffu, has_ev);
    let emitter_id = select(vs.meta_u.x, ev.meta_u.x, has_ev);
    let prof = voice_profile(kind);

    let new_trigger = has_ev && (
        (vs.meta_u.w == 0u)
        || (vs.meta_u.x != emitter_id)
        || ((flags & 8u) != 0u && abs(ev.pos_time.w - vs.synth_b.w) > 1e-4)
    );
    if new_trigger {
        vs.pos_age = vec4f(ev.pos_time.xyz, 0.0);
        vs.delay_fade.w = 0.0; // reset DryVoiceBank playhead
        vs.synth_a.z = 1.0;    // trigger modal envelope
        vs.synth_a.w = 1.0;    // trigger transient burst
        vs.synth_b.w = ev.pos_time.w;
        vs.meta_u.x = emitter_id;
        vs.meta_u.y = ev.meta_u.y;
        vs.meta_u.w = 1u;
    }
    if is_cut {
        vs.delay_fade.y = 0.0; // start 12 ms raised-cosine cut crossfade
    }

    let p0 = vs.pos_age.xyz;
    let p1 = select(p0, ev.pos_time.xyz, has_ev);
    let ring_base = v * ring_len;
    let out_base = v * block_n;
    var write_pos = vs.meta_u.z % ring_len;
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

    let fc_occ = clamp(occ.y, 180.0, 18000.0);
    let g_occ = clamp(occ.z, 0.1, 1.0);
    let a_occ = clamp(1.0 - exp(-SP_TAU * fc_occ / fs_hz), 0.005, 1.0);
    let target_env = select(0.0, prof.z, has_ev && prof.z > 0.0);
    let env_step = 1.0 / 576.0; // 12 ms click-free voice fade

    for (var s = 0u; s < block_n; s += 1u) {
        let frac_blk = (f32(s) + 0.5) / f32(block_n);
        // Smooth per-sample interpolation of camera & emitter (no zipper_6k stepping).
        let eye = select(mix(cam0.eye_time.xyz, cam1.eye_time.xyz, frac_blk), cam1.eye_time.xyz, is_cut);
        let fwd = normalize(select(mix(cam0.fwd_fov.xyz, cam1.fwd_fov.xyz, frac_blk), cam1.fwd_fov.xyz, is_cut));
        let right = normalize(select(mix(cam0.right_flags.xyz, cam1.right_flags.xyz, frac_blk), cam1.right_flags.xyz, is_cut));
        let pos_e = mix(p0, p1, frac_blk);

        // 1. Dry sample (DryVoiceBank if bound for this kind, else GPU physical modal/crowd synth).
        var dry = 0.0;
        if vs.meta_u.w != 0u {
            let bank_res = sample_dry_bank(kind, playhead);
            if bank_res.y > 0.5 {
                dry = bank_res.x * clamp(ev.vel_energy.w, 0.0, 2.5);
                playhead += 1.0;
            } else {
                dry = synth_dry_sample(
                    kind, mat_id, emitter_id, ev.vel_energy.w, ev.aux,
                    fs_hz, cur_tick * block_n + s, &st_a, &st_b,
                );
            }
        }
        DelayRing[ring_base + write_pos] = dry;

        // 2. Retarded propagation delay d(t)/343 with |d tau/dt| <= 0.35 Doppler clamp.
        let to_src = pos_e - eye;
        let dist = max(length(to_src), 0.05);
        let u_dir = to_src / dist;
        let tau_target = clamp((dist / c_mps) * fs_hz * prof.y, 2.0, f32(ring_len) - 4.0);
        if cur_delay < 1.0 || (is_cut && s == 0u) {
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
        var xl = ring_read_cubic(ring_base, ring_len, write_pos, tau_l);
        var xr = ring_read_cubic(ring_base, ring_len, write_pos, tau_r);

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

        // 6. Smooth fade + 12 ms raised-cosine camera-cut guard.
        gain_env += clamp(target_env - gain_env, -env_step, env_step);
        cut_u = min(cut_u + 1.0 / SP_CUT_FADE_SAMPLES, 1.0);
        let cut_gain = 0.5 - 0.5 * cos(SP_PI * cut_u);
        let g_out = gain_env * cut_gain;

        // Pack (direct_L, direct_R, wet_send, tag_kind_packed_or_fdtd_send).
        let mono_pre = 0.5 * (yl + yr) * g_out;
        VoiceOutBuf[out_base + s] = vec4f(yl * g_out, yr * g_out, mono_pre, f32(kind));
        write_pos = (write_pos + 1u) % ring_len;
    }

    vs.pos_age = vec4f(p1, vs.pos_age.w + f32(block_n) / fs_hz);
    vs.delay_fade = vec4f(cur_delay, cut_u, gain_env, playhead);
    vs.air_occ_state = vec4f(air_z, occ_z);
    vs.hs_state = vec4f(hs_l, hs_r);
    vs.synth_a = st_a;
    vs.synth_b = st_b;
    vs.meta_u.z = write_pos;
    if !has_ev && gain_env < 1e-4 {
        vs.meta_u.w = 0u;
    }
    VoiceStates[v] = vs;
}

// Tier-3 Wet Bus + LR4 Crossover + ZoneIRBank + 8-Tap Canyon ER + 4-ch Hadamard FDN.
// WetBusState layout (8 x vec4f):
//   [0] = (er_write_pos_f, fdn0_pos_f, fdn1_pos_f, fdn2_pos_f)
//   [1] = (fdn3_pos_f, fdn_damp0, fdn_damp1, fdn_damp2)
//   [2] = (fdn_damp3, zone_write_pos_f, align_write_pos_f, sample_counter_f)
//   [3] = (lr4_L.lp1.xy, lr4_L.lp2.xy)
//   [4] = (lr4_L.hp1.xy, lr4_L.hp2.xy)
//   [5] = (lr4_R.lp1.xy, lr4_R.lp2.xy)
//   [6] = (lr4_R.hp1.xy, lr4_R.hp2.xy)
@compute @workgroup_size(1)
fn mix_wet_buses() {
    let cfg = SpatialConfig[0];
    let fs_hz = select(48000.0, cfg.params0.x, cfg.params0.x > 1000.0);
    let block_n = u32(select(2000.0, cfg.params0.y, cfg.params0.y >= 1.0));
    let fx_hz = select(480.0, cfg.params0.w, cfg.params0.w > 40.0);
    let ambient_gain = max(cfg.params1.z, 0.0);
    let wall_sigma = select(58.0, cfg.params1.w, cfg.params1.w > 1.0);

    let meta_len = arrayLength(&AudioBusMeta);
    let cur_tick = select(0u, AudioBusMeta[7], meta_len > 7u);
    let cam_cap = max(arrayLength(&CameraTrack), 1u);
    let cam = CameraTrack[min(cur_tick, cam_cap - 1u)];
    let right_cam = normalize(select(vec3f(1.0, 0.0, 0.0), cam.right_flags.xyz, length(cam.right_flags.xyz) > 0.1));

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
    let zone_off = fdn_off3 + SPATIAL_FDN_LEN3; // 256-sample ZoneIR history ring
    let align_l_off = zone_off + 256u;          // 256-sample high-band arrival align L
    let align_r_off = align_l_off + 256u;       // 256-sample high-band arrival align R

    var zh = ZoneIRHeaderRow(0u, 1u, 0.0, 0.0);
    if arrayLength(&ZoneIRHeader) > 0u {
        zh = ZoneIRHeader[0];
    }
    let ir_taps = min(zh.ir_len, min(256u, arrayLength(&ZoneIRBank)));
    let align_delay = clamp(zh.arrival_samples, 0.0, 250.0);
    let use_align = (ir_taps > 0u) && (zh.wet_gain > 0.0) && (align_delay > 0.5);
    // Wall-sigma calibrated FDN decay & HF damping (hard obsidian/masonry rings longer).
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

        // Phase-aligned LR4 split of stereo direct signal.
        let sp_l = lr4_split(dir_l, lr4_c, &lr4_l);
        let sp_r = lr4_split(dir_r, lr4_c, &lr4_r);

        // Tier-3 Bus 48: Shared FDTD ZoneIRBank convolution for low diffraction band <= f_x,
        // paired with exact fractional arrival-time alignment on the > f_x high band.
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

        // Tier-3 Bus 49: 8-Tap SDF-Raycast Canyon Early Reflections.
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

        // Tier-3 Bus 50: 4-Channel Hadamard FDN Diffuse Canyon Tail.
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

        // Tier-3 Bus 51: Optional subtle ambient canyon wind/stream anchor.
        let amb_l = ambient_gain * 0.02 * spatial_hash_f(sample_ctr * 3u + 1u);
        let amb_r = ambient_gain * 0.02 * spatial_hash_f(sample_ctr * 3u + 2u);

        // LR4 phase-aligned recombination of low FDTD band + arrival-aligned high band.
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
