// Unified two-way coupled 3D acoustic port source for Loft's 3D FDTD engine.
// Exact same storage table ABI as fdtd3d.wgsl and larynx_2mass.wgsl.
//
// Grid[0] = (nx, ny, nz, mode_code)
// Grid[1] = (dx, h, c, rho)
// Grid[2] = (jaw, sac_l, lung_pa, progress)
// Grid[3] = (mic0, mic1, mic2, port_area)
// Grid[4] = (sponge_sigma, source_preset, base_pitch_hz, grit)
// Grid[5] = (port_z, duration_s, effort, breathiness)
//
// PortState layout (8 x vec4f):
// [0] = (step, committed_flow_q, load_e, load_z)
// [1] = (pos0, pos1, vel0, vel1)           -- 2-mass BodyCover vocal folds
// [2] = (phase, sub2_phase, sub3_phase, fry_phase)
// [3] = (jitter_lp, jitter_fast, shimmer_lp, fry_period_mul)
// [4] = (turb_lp1, turb_lp2, turb_lp3, turb_dc)
// [5] = (fry_amp_mul, fry_oq, bubble_phase, bubble_env)
// [6] = (bubble_freq_hz, shock_env, plume_lp1, plume_lp2)
// [7] = (port_error_count, max_flow, active_rms_acc, spare)

@group(1) @binding(0) var<storage, read> Grid: array<vec4f>;
@group(1) @binding(1) var<storage, read> PortWeights: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> Material: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> PortState: array<vec4f>;
@group(2) @binding(5) var<storage, read_write> PortMidpoints: array<vec4f>;

const TAU: f32 = 6.28318530718;
const PI: f32 = 3.14159265359;

fn hash_u32(x: u32) -> f32 {
    var k = x * 747796405u + 2891336453u;
    k = ((k >> ((k >> 28u) + 4u)) ^ k) * 277803737u;
    return 2.0 * f32((k >> 22u) ^ k) / 4294967295.0 - 1.0;
}

fn smooth01(x: f32) -> f32 {
    let t = clamp(x, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

fn orifice_flow(dp: f32, r: f32, k: f32) -> f32 {
    return 2.0 * dp / (r + sqrt(max(r * r + 4.0 * k * abs(dp), 1e-18)));
}

@compute @workgroup_size(1)
fn solve_primate_port() {
    let step = PortState[0].x;
    let nxy = u32(Grid[0].x) * u32(Grid[0].y);
    let dx = Grid[1].x;
    let h = Grid[1].y;
    let c = Grid[1].z;
    let rho = Grid[1].w;
    let inv_h = h * rho * c * c / (dx * dx * dx);

    // Compute exact affine Thevenin load (e, z) of the 3D FDTD air grid at the port.
    var e = 0.0;
    var z = 0.0;
    var invalid_port = false;
    for (var k = 0u; k < arrayLength(&PortWeights); k += 1u) {
        let port = PortWeights[k];
        let i = u32(port.x);
        if Material[i].x < 0.0 {
            invalid_port = true;
            continue;
        }
        e += port.y * PortMidpoints[i % nxy].x;
        z += 0.5 * port.y * port.y * inv_h / (1.0 + Material[i].x);
    }
    PortState[0] = vec4f(step, 0.0, e, z);
    if invalid_port {
        PortState[7].x += 1.0;
        return;
    }

    let preset = u32(Grid[4].y);
    let base_pitch = Grid[4].z;
    let grit = Grid[4].w;
    let lung = max(Grid[2].z, 0.0);
    let progress = Grid[2].w;
    let effort = Grid[5].z;
    let breathiness = Grid[5].w;
    let s = u32(step);

    // Load persistent states.
    var pos = PortState[1].xy;
    var vel = PortState[1].zw;
    var phases = PortState[2];
    var filt = PortState[3];
    var turb_s = PortState[4];
    var aux5 = PortState[5];
    var aux6 = PortState[6];

    let r1 = hash_u32(s * 3u + 11u);
    let r2 = hash_u32(s * 3u + 29u);
    let r3 = hash_u32(s * 3u + 53u);
    let r4 = hash_u32(s * 3u + 97u);

    filt.x += (h / (h + 0.011)) * (r1 - filt.x);  // slow jitter (~14 Hz)
    filt.y += (h / (h + 0.0012)) * (r2 - filt.y); // fast aperiodic mucosal jitter
    filt.z += (h / (h + 0.0042)) * (r3 - filt.z); // irregular shimmer

    // 3-pole band-limited intra-glottal vortex turbulence (zero >6 kHz steam hiss).
    let tau_t = select(0.00019, 0.00015, preset == 2u);
    let a_lp = h / (h + tau_t);
    turb_s.x += a_lp * (r4 - turb_s.x);
    turb_s.y += a_lp * (turb_s.x - turb_s.y);
    turb_s.z += a_lp * (turb_s.y - turb_s.z);
    turb_s.w += (h / (h + 0.0020)) * (turb_s.z - turb_s.w);
    let turb = tanh((turb_s.z - turb_s.w) * 14.5);

    var q_out = 0.0;

    if preset == 5u {
        // Mode 5: 3D Volcanic Eruption (Gold Skill: gas-slug shocks + Minnaert magma
        // bubble pops + spatter + unclipped supersonic plume into real 3D crater SDF!).
        let t = step * h;
        // Three steep gas-slug shock fronts at 0.06s, 0.62s, 1.38s
        var shock = 0.0;
        let t0 = t - 0.06;
        if t0 > 0.0 && t0 < 0.35 {
            shock += 1.00 * smooth01(t0 / 0.0006) * exp(-t0 / 0.085);
        }
        let t1 = t - 0.62;
        if t1 > 0.0 && t1 < 0.30 {
            shock += 0.78 * smooth01(t1 / 0.0007) * exp(-t1 / 0.072);
        }
        let t2 = t - 1.38;
        if t2 > 0.0 && t2 < 0.28 {
            shock += 0.64 * smooth01(t2 / 0.0008) * exp(-t2 / 0.068);
        }

        // Stochastic viscous Minnaert magma bubble bursts (70-340 Hz damped pops)
        if aux5.w < 0.015 && abs(hash_u32(s * 7u + 13u)) > 0.9965 && progress > 0.04 && progress < 0.92 {
            aux5.z = 0.0;
            aux5.w = 0.45 + 0.55 * abs(hash_u32(s * 11u + 3u));
            aux6.x = 75.0 + 230.0 * abs(hash_u32(s * 17u + 5u));
        }
        aux5.z += TAU * max(aux6.x, 60.0) * h;
        aux5.w *= exp(-h / 0.022);
        let bubble = aux5.w * sin(aux5.z);

        // Unclipped sub-bass magma rumble + broadband plume (zero hard-clipping!)
        aux6.z += (h / (h + 0.0045)) * (r1 - aux6.z);
        aux6.w += (h / (h + 0.0006)) * (r2 - aux6.w);
        let plume_env = smooth01(t / 0.05) * (1.0 - smooth01((progress - 0.72) / 0.28));
        let drive_p = 14000.0 * shock + 4200.0 * bubble + 3800.0 * plume_env * (2.6 * aux6.z + 0.55 * aux6.w);
        let z_vent = 18000.0;
        q_out = (drive_p - e) / (z + z_vent);
    } else if preset == 3u {
        // Mode 3: Pulse-Register ~29 Hz Vocal-Fry Deep Chest Growl (FMR9fXSI4sM 0:39s)
        // ringing the REAL 3D gorilla paired air sacs, pharynx, and oral cavity!
        let phonation = smooth01((lung - 150.0) / 300.0);
        if filt.w < 0.5 { filt.w = 1.0; aux5.x = 1.0; aux5.y = 0.24; }
        let fry_hz = clamp((base_pitch / 5.1) / filt.w, 18.0, 44.0);
        phases.w += TAU * fry_hz * h;
        if phases.w >= TAU {
            phases.w -= TAU;
            let tp = clamp(1.0 + 0.14 * r1 + 0.08 * filt.x, 0.74, 1.38);
            filt.w = 0.45 * filt.w + 0.55 * tp;
            aux5.x = clamp(1.0 + 0.22 * r2, 0.68, 1.32);
            aux5.y = clamp(0.23 + 0.04 * r3 + 0.05 * effort, 0.17, 0.34);
        }
        let pn = phases.w / TAU;
        var pulse_s = 0.0;
        if pn < aux5.y {
            let u = pn / aux5.y;
            let rise = 0.5 - 0.5 * cos(PI * u);
            let skew = max(sin(PI * pow(u, 1.55)), 0.0);
            pulse_s = rise * skew;
        }
        let target_gap = (0.00095 + 0.00045 * effort) * phonation * aux5.x * pulse_s;
        pos.x += (h / (h + 0.00034)) * (target_gap - pos.x);
        let slit = 0.032;
        let area = max(slit * (max(pos.x, 0.0) + (0.00010 + 0.00016 * breathiness) * phonation), 1e-9);
        let q_m = orifice_flow(lung - e, z + 8.0 / area, 0.9 / (area * area));
        q_out = q_m + abs(q_m) * (0.65 * breathiness + 1.0 * effort * (0.3 + 0.7 * pulse_s)) * turb;
    } else {
        // Modes 0 (Hoot-Roar), 1 (Deep Titan Roar), 2 (Staccato Screech), 4 (Human Singing):
        // Two-mass midpoint BodyCover + Titze PTP + chaotic subharmonic bifurcation
        // coupled directly to the 3D FDTD vocal tract!
        let phonation = smooth01((lung - 170.0) / 340.0);
        let p_norm = clamp(lung / 2100.0, 0.0, 2.8);
        let bif = clamp(grit * smooth01((p_norm - 0.22) * 1.8) * (0.25 + 0.75 * effort), 0.0, 1.0);

        let is_human = (preset == 4u);
        let inst_pitch = select(
            clamp(base_pitch * (1.0 + (0.015 + 0.05 * bif) * filt.x + (0.025 + 0.15 * bif) * filt.y), 55.0, 740.0),
            base_pitch * (1.0 + 0.018 * sin(TAU * 5.5 * step * h)),
            is_human
        );
        phases.x += TAU * inst_pitch * h;
        if phases.x >= TAU { phases.x -= TAU; }
        phases.y += TAU * inst_pitch * 0.5 * (1.0 + 0.045 * filt.x + 0.075 * filt.y * bif) * h;
        if phases.y >= TAU { phases.y -= TAU; }
        phases.z += TAU * inst_pitch * (1.0 / 3.0) * (1.0 - 0.055 * filt.x + 0.095 * filt.y * bif) * h;
        if phases.z >= TAU { phases.z -= TAU; }

        let omega = TAU * inst_pitch;
        let stress = omega * omega;
        let p_jit = phases.x + select((0.12 + 0.85 * bif) * filt.y, 0.0, is_human);
        let base_w = sin(p_jit) + select((0.05 + 0.16 * effort * bif) * sin(2.0 * p_jit - 0.35), 0.0, is_human);
        let sub3_mix = select(0.22, 0.45, preset == 2u);
        let sub_w = (1.0 - sub3_mix) * sin(phases.y) + sub3_mix * (0.6 * sin(phases.z) + 0.4 * sin(phases.y));
        let sub_g = select(clamp(0.46 * bif, 0.0, 0.62), 0.0, is_human);
        let shim = select(clamp(1.0 + (0.08 + 0.35 * bif) * filt.z, 0.38, 1.62), 1.0, is_human);
        let amp = (0.00060 + 0.00030 * effort) * phonation * shim;
        let drive = amp * ((1.0 - 0.5 * sub_g) * base_w + sub_g * sub_w);

        let coupling = 0.24 * stress;
        let adduct = select(1.0, 1.08 + 0.12 * effort, pos.x < 0.0 && !is_human);
        let drag = (0.28 + 0.08 * (1.0 - effort)) * omega;
        let hh = 0.5 * h;
        let k0 = stress * adduct;
        let a0 = 1.0 + hh * drag + hh * hh * (k0 + coupling);
        let a1 = 1.0 + hh * drag + hh * hh * (stress + coupling);
        let b = -hh * hh * coupling;
        let t0 = vel.x + hh * (k0 * (drive - pos.x) + coupling * (pos.y - pos.x));
        let t1 = vel.y + hh * (stress * (0.28 * drive - pos.y) + coupling * (pos.x - pos.y));
        let inv = 1.0 / (a0 * a1 - b * b);
        let mv = vec2f((a1 * t0 - b * t1) * inv, (a0 * t1 - b * t0) * inv);
        pos += h * mv;
        vel = 2.0 * mv - vel;

        let rest_c = 0.00004 + 0.00006 * effort;
        let x = pos.x + 0.22 * pos.y - rest_c;
        let gap = 0.5 * (x + sqrt(x * x + 2.6e-10));
        let slit = select(0.030, 0.022, is_human);
        let chink = select((0.00004 + 0.00012 * breathiness + 0.00009 * bif) * phonation, 0.0, is_human);
        let area = max(slit * (gap + chink), 1e-9);
        let q_m = orifice_flow(lung - e, z + 8.0 / area, 0.9 / (area * area));
        let jet = select(0.40 * breathiness + 1.28 * bif, 0.0, is_human);
        q_out = q_m + abs(q_m) * jet * turb;
    }

    PortState[0].y = q_out;
    PortState[1] = vec4f(pos, vel);
    PortState[2] = phases;
    PortState[3] = filt;
    PortState[4] = turb_s;
    PortState[5] = aux5;
    PortState[6] = aux6;
    PortState[7].y = max(PortState[7].y, abs(q_out));
}
