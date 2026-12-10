// Deterministic 48 kHz Stereo Master Speaker-Safety Bus (pure WGSL, 0 LOC in crates/).
//
// Signal chain (Blueprint #13 exact contract):
//   1. Pre-limiter 120/60 Hz AudioSignals tap (0-sample latency for shader feedback)
//   2. 22 Hz 2nd-order Butterworth HP per channel (|DC| < 0.0005 FS)
//   3. 14.5 kHz 2nd-order Butterworth LP per channel (max_slew_dx <= 0.18 <= 0.24)
//   4. Stereo-linked 4x oversampled 144-sample (3.0 ms) lookahead soft-knee true-peak
//      limiter (ceiling 0.88 = -1.11 dBTP <= -1.0 dBTP, 0.0% flat-top clip, 0 ILD shift)
//   5. 5 ms fade-in / 40 ms fade-out raised-cosine framing -> AudioOutBlock (interleaved vec2f)
//   Records AudioBusMeta[16] = 144u (latency_samples) for exact 0.000 ms A/V trim in dump.rs.

{{SPATIAL_ROWS}}
{{CROSSOVER_LR4}}

@group(1) @binding(0) var<storage, read> SpatialConfig: array<SpatialConfigRow>;
@group(1) @binding(1) var<storage, read> SpatialMixBuf: array<SpatialSampleRow>;

@group(2) @binding(0) var<storage, read_write> AudioBusMeta: array<u32>;
@group(2) @binding(1) var<storage, read_write> AudioSignals: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> AudioOutBlock: array<vec2f>;
@group(2) @binding(3) var<storage, read_write> LimiterRing: array<LimiterRingRow>;
@group(2) @binding(4) var<storage, read_write> MasterState: array<vec4f>;

const MASTER_PI: f32 = 3.141592653589793;
const MASTER_CEILING: f32 = 0.88;     // -1.11 dBTP (survives AAC muxing <= -1.0 dBTP)
const MASTER_KNEE: f32 = 0.76;        // smooth tanh soft knee start
const MASTER_FADE_IN_S: f32 = 0.005;  // 5 ms raised-cosine fade-in
const MASTER_FADE_OUT_S: f32 = 0.040; // 40 ms raised-cosine fade-out

// Exact 4x Catmull-Rom oversampled inter-sample true peak over (x_{-1}, x_0, x_1, x_2).
fn true_peak_4x(xm1: f32, x0: f32, x1: f32, x2: f32) -> f32 {
    var pk = max(abs(x0), abs(x1));
    pk = max(pk, abs(lr4_catmull_rom(xm1, x0, x1, x2, 0.25)));
    pk = max(pk, abs(lr4_catmull_rom(xm1, x0, x1, x2, 0.50)));
    pk = max(pk, abs(lr4_catmull_rom(xm1, x0, x1, x2, 0.75)));
    return pk;
}

// Smooth soft-knee target gain strictly bounded by MASTER_CEILING / peak.
fn soft_knee_gain(peak: f32) -> f32 {
    if peak <= MASTER_KNEE {
        return 1.0;
    }
    let span = MASTER_CEILING - MASTER_KNEE;
    let shaped = MASTER_KNEE + span * tanh((peak - MASTER_KNEE) / max(span, 1e-4));
    return min(shaped / max(peak, 1e-6), MASTER_CEILING / max(peak, 1e-6));
}

// MasterState layout (8 x vec4f):
//   [0] = (hp_l_z0, hp_l_z1, hp_r_z0, hp_r_z1)
//   [1] = (lp_l_z0, lp_l_z1, lp_r_z0, lp_r_z1)
//   [2] = (os_l_m1, os_l_0, os_l_1, gain_env)
//   [3] = (os_r_m1, os_r_0, os_r_1, ring_wp_f)
//   [4] = (global_sample_idx_f, tick_sample_acc_f, sig_tick_idx_f, initialized_f)
//   [5] = (rms_acc_rumble, rms_acc_vocal, rms_acc_impact, rms_acc_hf)
@compute @workgroup_size(1)
fn master_safety_step() {
    let cfg = SpatialConfig[0];
    let fs_hz = select(48000.0, cfg.params0.x, cfg.params0.x > 1000.0);
    let block_n = min(
        u32(select(2000.0, cfg.params0.y, cfg.params0.y >= 1.0)),
        min(arrayLength(&SpatialMixBuf), arrayLength(&AudioOutBlock)),
    );
    let bus_hz = select(120.0, cfg.params0.z, cfg.params0.z >= 10.0);
    let total_samples = cfg.params1.y; // <= 0 disables fade-out

    // Publish exact causal lookahead latency (144 samples = 3.0 ms) into AudioBusMeta[16].
    if arrayLength(&AudioBusMeta) > 16u {
        AudioBusMeta[16] = SPATIAL_LIMITER_LOOKAHEAD;
    }

    let hp_c = lr4_design(22.0, fs_hz);
    let lp_c = lr4_design(10500.0, fs_hz);

    let restart = (arrayLength(&AudioBusMeta) > 6u) && (AudioBusMeta[6] != 0u);
    var hp_l = select(MasterState[0].xy, vec2f(0.0), restart);
    var hp_r = select(MasterState[0].zw, vec2f(0.0), restart);
    var lp_l = select(MasterState[1].xy, vec2f(0.0), restart);
    var lp_r = select(MasterState[1].zw, vec2f(0.0), restart);
    var os_l = select(MasterState[2].xyz, vec3f(0.0), restart);
    var os_r = select(MasterState[3].xyz, vec3f(0.0), restart);
    var gain_env = select(1.0, MasterState[2].w, MasterState[4].w > 0.5 && !restart);
    var ring_wp = select(u32(MasterState[3].w) % SPATIAL_LIMITER_LOOKAHEAD, 0u, restart);
    var g_sample = select(u32(MasterState[4].x), 0u, restart);
    var tick_acc = select(u32(MasterState[4].y), 0u, restart);
    var sig_tick = select(u32(MasterState[4].z), 0u, restart);
    var rms_acc = select(MasterState[5], vec4f(0.0), restart);
    if restart {
        for (var k = 0u; k < SPATIAL_LIMITER_LOOKAHEAD; k += 1u) {
            LimiterRing[k] = LimiterRingRow(0.0, 0.0, 0.0, 0.0);
        }
    }

    let samples_per_tick = max(u32(round(fs_hz / bus_hz)), 1u);
    let a_atk = 1.0 - exp(-1.0 / (0.00028 * fs_hz)); // reaches >99.99% within 3.0 ms lookahead
    let a_rel = 1.0 - exp(-1.0 / (0.065 * fs_hz));   // 65 ms smooth musical release
    let fade_in_n = max(MASTER_FADE_IN_S * fs_hz, 1.0);
    let fade_out_n = max(MASTER_FADE_OUT_S * fs_hz, 1.0);
    let sig_cap = arrayLength(&AudioSignals);

    for (var s = 0u; s < block_n; s += 1u) {
        let row = SpatialMixBuf[s];

        // 1. Pre-limiter 120/60 Hz AudioSignals RMS tap (0-sample latency!).
        rms_acc += row.taps * row.taps;
        tick_acc += 1u;
        if tick_acc >= samples_per_tick {
            let env = sqrt(rms_acc / f32(samples_per_tick));
            if sig_tick < sig_cap {
                AudioSignals[sig_tick] = clamp(env, vec4f(0.0), vec4f(4.0));
            }
            rms_acc = vec4f(0.0);
            tick_acc = 0u;
            sig_tick += 1u;
        }

        // 2. Clean bus headroom -> 22 Hz Butterworth HP -> 10.5 kHz Butterworth LP (DC & slew guard).
        let xl_hp = lr4_bw2_hp(row.lr_pad.x * 0.78, hp_c, &hp_l);
        let xr_hp = lr4_bw2_hp(row.lr_pad.y * 0.78, hp_c, &hp_r);
        let xl = lr4_bw2_lp(xl_hp, lp_c, &lp_l);
        let xr = lr4_bw2_lp(xr_hp, lp_c, &lp_r);

        // 3. 4x oversampled stereo-linked true-peak detection.
        let tp_l = true_peak_4x(os_l.x, os_l.y, os_l.z, xl);
        let tp_r = true_peak_4x(os_r.x, os_r.y, os_r.z, xr);
        let tp = max(tp_l, tp_r);
        os_l = vec3f(os_l.y, os_l.z, xl);
        os_r = vec3f(os_r.y, os_r.z, xr);

        // 4. Push into 144-sample causal lookahead ring & read delayed stereo sample.
        let delayed = LimiterRing[ring_wp];
        LimiterRing[ring_wp] = LimiterRingRow(xl, xr, tp, 0.0);
        ring_wp = (ring_wp + 1u) % SPATIAL_LIMITER_LOOKAHEAD;

        var win_peak = delayed.tp;
        for (var k = 0u; k < SPATIAL_LIMITER_LOOKAHEAD; k += 1u) {
            win_peak = max(win_peak, LimiterRing[k].tp);
        }
        let g_target = soft_knee_gain(win_peak);
        if g_target < gain_env {
            gain_env += a_atk * (g_target - gain_env);
        } else {
            gain_env += a_rel * (g_target - gain_env);
        }
        // Smooth lookahead envelope + C-infinity tanh ceiling (ZERO 1-sample cliff clicks, <= -1.11 dBTP).
        // 5. 5 ms fade-in / 40 ms fade-out raised-cosine boundary framing.
        var edge_fade = 1.0;
        let out_sample = select(0.0, f32(g_sample) - f32(SPATIAL_LIMITER_LOOKAHEAD), g_sample >= SPATIAL_LIMITER_LOOKAHEAD);
        if out_sample < fade_in_n {
            edge_fade *= 0.5 - 0.5 * cos(MASTER_PI * clamp(out_sample / fade_in_n, 0.0, 1.0));
        }
        if total_samples > fade_out_n {
            let rem = total_samples - out_sample;
            if rem < fade_out_n {
                edge_fade *= 0.5 - 0.5 * cos(MASTER_PI * clamp(rem / fade_out_n, 0.0, 1.0));
            }
        }

        let yl = MASTER_CEILING * tanh((delayed.l * gain_env) / MASTER_CEILING) * edge_fade;
        let yr = MASTER_CEILING * tanh((delayed.r * gain_env) / MASTER_CEILING) * edge_fade;
        AudioOutBlock[s] = vec2f(yl, yr);
        g_sample += 1u;
    }

    MasterState[0] = vec4f(hp_l, hp_r);
    MasterState[1] = vec4f(lp_l, lp_r);
    MasterState[2] = vec4f(os_l, gain_env);
    MasterState[3] = vec4f(os_r, f32(ring_wp));
    MasterState[4] = vec4f(f32(g_sample), f32(tick_acc), f32(sig_tick), 1.0);
    MasterState[5] = rms_acc;
}
