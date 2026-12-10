// Phase-aligned 4th-order Linkwitz-Riley (LR4) acoustic crossover &
// fractional arrival-time alignment helpers (pure WGSL, 0 LOC in crates/).
//
// Two cascaded 2nd-order Butterworth sections (Q = 1/sqrt(2)) per branch:
//   - Both LP4 and HP4 are -6 dB at f_x with identical phase across all f.
//   - Direct sum (LP4 + HP4) is exact 0.000 dB flat all-pass (no polarity flip).
//   - Used to join bounded 3D FDTD wave diffraction (<= f_x <= c / (6*dx))
//     with fractional-delay-aligned direct rays & SDF-raycast ER (> f_x).

const LR4_PI: f32 = 3.14159265358979323846;
const LR4_SQRT2: f32 = 1.41421356237309504880;

struct Lr4Coeffs {
    lp_b0: f32,
    hp_b0: f32,
    a1: f32,
    a2: f32,
}

struct Lr4State {
    lp1: vec2f,
    lp2: vec2f,
    hp1: vec2f,
    hp2: vec2f,
}

fn lr4_state_zero() -> Lr4State {
    return Lr4State(vec2f(0.0), vec2f(0.0), vec2f(0.0), vec2f(0.0));
}

// Compute physical FDTD dispersion-safe crossover f_x = min(max_fx_hz, c / (6*dx)).
fn lr4_cutoff_for_dx(dx_m: f32, c_mps: f32, max_fx_hz: f32) -> f32 {
    let grid_cap = c_mps / (6.0 * max(dx_m, 1e-4));
    return clamp(min(max_fx_hz, grid_cap), 40.0, 20000.0);
}

// Design bilinear-transformed 2nd-order Butterworth prototype shared by both LR4 cascades.
fn lr4_design(fc_hz: f32, fs_hz: f32) -> Lr4Coeffs {
    let fs = max(fs_hz, 1000.0);
    let fc = clamp(fc_hz, 15.0, 0.44 * fs);
    let k = tan(LR4_PI * fc / fs);
    let k2 = k * k;
    let norm = 1.0 / (1.0 + LR4_SQRT2 * k + k2);
    return Lr4Coeffs(
        k2 * norm,
        norm,
        2.0 * (k2 - 1.0) * norm,
        (1.0 - LR4_SQRT2 * k + k2) * norm,
    );
}

// Direct Form II Transposed 2nd-order Butterworth low-pass section.
fn lr4_bw2_lp(x: f32, c: Lr4Coeffs, st: ptr<function, vec2f>) -> f32 {
    let b0 = c.lp_b0;
    let y = b0 * x + (*st).x;
    let z0 = (2.0 * b0) * x - c.a1 * y + (*st).y;
    let z1 = b0 * x - c.a2 * y;
    *st = vec2f(z0, z1);
    return y;
}

// Direct Form II Transposed 2nd-order Butterworth high-pass section.
fn lr4_bw2_hp(x: f32, c: Lr4Coeffs, st: ptr<function, vec2f>) -> f32 {
    let b0 = c.hp_b0;
    let y = b0 * x + (*st).x;
    let z0 = (-2.0 * b0) * x - c.a1 * y + (*st).y;
    let z1 = b0 * x - c.a2 * y;
    *st = vec2f(z0, z1);
    return y;
}

// 4th-order Linkwitz-Riley low-pass (2 cascaded Butterworth-2 LP sections).
fn lr4_lowpass(x: f32, c: Lr4Coeffs, st1: ptr<function, vec2f>, st2: ptr<function, vec2f>) -> f32 {
    return lr4_bw2_lp(lr4_bw2_lp(x, c, st1), c, st2);
}

// 4th-order Linkwitz-Riley high-pass (2 cascaded Butterworth-2 HP sections).
fn lr4_highpass(x: f32, c: Lr4Coeffs, st1: ptr<function, vec2f>, st2: ptr<function, vec2f>) -> f32 {
    return lr4_bw2_hp(lr4_bw2_hp(x, c, st1), c, st2);
}

// Split input x into phase-aligned vec2f(low_band, high_band) where low + high is all-pass.
fn lr4_split(x: f32, c: Lr4Coeffs, st: ptr<function, Lr4State>) -> vec2f {
    var lp1 = (*st).lp1;
    var lp2 = (*st).lp2;
    var hp1 = (*st).hp1;
    var hp2 = (*st).hp2;
    let lo = lr4_lowpass(x, c, &lp1, &lp2);
    let hi = lr4_highpass(x, c, &hp1, &hp2);
    *st = Lr4State(lp1, lp2, hp1, hp2);
    return vec2f(lo, hi);
}

// 4-point Catmull-Rom cubic interpolation for fractional delay / arrival alignment.
fn lr4_catmull_rom(ym1: f32, y0: f32, y1: f32, y2: f32, frac: f32) -> f32 {
    let t = clamp(frac, 0.0, 1.0);
    let c0 = y0;
    let c1 = 0.5 * (y1 - ym1);
    let c2 = ym1 - 2.5 * y0 + 2.0 * y1 - 0.5 * y2;
    let c3 = 0.5 * (y2 - ym1) + 1.5 * (y0 - y1);
    return ((c3 * t + c2) * t + c1) * t + c0;
}

// Exact geometric acoustic propagation delay in samples for arrival-time alignment.
fn lr4_arrival_delay_samples(src_pos: vec3f, dst_pos: vec3f, c_mps: f32, fs_hz: f32) -> f32 {
    let dist_m = length(src_pos - dst_pos);
    return (dist_m / max(c_mps, 1.0)) * fs_hz;
}

// Recombine low-band FDTD diffraction with arrival-aligned high-band direct/ER signal.
fn lr4_recombine(fdtd_low: f32, direct_high_aligned: f32) -> f32 {
    return fdtd_low + direct_high_aligned;
}
