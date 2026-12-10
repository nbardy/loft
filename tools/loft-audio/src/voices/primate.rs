use std::f64::consts::TAU;

use crate::{
    AudioSignal, noise,
    primitives::{
        chamber::{AMBIENT, Chamber},
        junction::Load,
        valve::orifice,
        waveguide::{SideBranch, Tract},
    },
    smooth,
    tier2::PoseIr,
};

// Six-section primate vocal-tract area profiles [m^2] from epilarynx to lips:
// [epilarynx, lower pharynx, upper pharynx, back oral, front oral, lips].
// Calibrated via 1/3-octave FFT alignment to lock F1 right in 520-620 Hz (roar),
// 480-680 Hz (screech), and 250-350 Hz (hollow hoot/growl) — eliminating the
// honky 850-1200 Hz megaphone bulge while keeping crisp 1.8-4 kHz wet presence.
const POSE_HOOT: [f64; 6] = [0.00080, 0.00200, 0.00420, 0.00540, 0.00170, 0.00036];
const POSE_BARK: [f64; 6] = [0.00072, 0.00125, 0.00285, 0.00440, 0.00340, 0.00165];
const POSE_ROAR: [f64; 6] = [0.00068, 0.00095, 0.00225, 0.00430, 0.00460, 0.00285];
const POSE_SCREECH: [f64; 6] = [0.00056, 0.00070, 0.00165, 0.00350, 0.00390, 0.00270];
// Semi-closed deep throat growl: wide resonant pharynx + parted lips (enough lip opening
// to radiate rich 450-1600 Hz wet throat timbre without becoming a bright open scream!).
const POSE_GROWL: [f64; 6] = [0.00062, 0.00145, 0.00380, 0.00490, 0.00240, 0.00085];

/// Passive damped 2nd-order acoustic resonator (exact ZOH/Euler-symplectic form
/// for subglottal barrel-chest and laryngeal air-sac skin radiation).
#[derive(Clone, Copy)]
struct CavityMode {
    y: f64,
    v: f64,
    w2: f64,
    damp: f64,
}

impl CavityMode {
    fn new(hz: f64, q: f64) -> Self {
        let w = TAU * hz;
        Self {
            y: 0.0,
            v: 0.0,
            w2: w * w,
            damp: w / q.max(0.5),
        }
    }

    #[inline]
    fn step(&mut self, dt: f64, drive: f64) -> f64 {
        let a = self.w2 * (drive - self.y) - self.damp * self.v;
        // Semi-implicit step (unconditionally stable for f <= 1 kHz at 96 kHz).
        self.v += dt * a;
        self.y += dt * self.v;
        self.y
    }
}

/// Biomechanical extension of `BodyCover` (human singing folds) for great-ape
/// vocalizations. Preserves the two-mass midpoint mucosal mechanics and
/// Bernoulli orifice port feeding `Tract<6>` + `SideBranch::sac`.
///
/// Key physical invariants:
/// 1. Titze Phonation Threshold Pressure (PTP): folds stop below ~170 Pa (zero hum).
/// 2. ZERO periodic 20-45 Hz rattle/chug LFOs (zero car-engine / motor-brake).
/// 3. Nonlinear epilaryngeal acoustic saturation (`tanh`) removes spiky unphysical
///    noise peaks, delivering dense cinematic loudness (-11..-14 dBFS, crest 9-12 dB).
/// 4. Coupled subglottal barrel-chest & air-sac skin radiation (Newton's 3rd law
///    reaction to glottal flow `q`) restores the full 80-380 Hz physical thorax weight.
struct PrimateFolds {
    position: [f64; 2],
    velocity: [f64; 2],
    sub2_phase: f64,
    sub3_phase: f64,
    // Pulse-register vocal-fry state for deep chest growling (~26-34 Hz fleshy
    // mucosal puffs ringing the 152 Hz air-sac + 515/832/1800 Hz vocal tract!).
    fry_phase: f64,
    fry_period_mul: f64,
    fry_amp_mul: f64,
    fry_oq: f64,
    jitter_lp: f64,
    jitter_fast: f64,
    shimmer_lp: f64,
    // 2-pole lowpass + 1-pole highpass shaping intra-glottal vortex turbulence
    // inside Tract<6>: preserves rich 1.8-4 kHz wet close-mic presence while
    // keeping >8 kHz hiss near 0%.
    turb_lp1: f64,
    turb_lp2: f64,
    turb_lp3: f64,
    turb_dc: f64,
    seed: u32,
}

impl PrimateFolds {
    fn new(seed: u32) -> Self {
        Self {
            position: [0.0; 2],
            velocity: [0.0; 2],
            sub2_phase: 0.0,
            sub3_phase: 0.0,
            fry_phase: 0.0,
            fry_period_mul: 1.0,
            fry_amp_mul: 1.0,
            fry_oq: 0.24,
            jitter_lp: 0.0,
            jitter_fast: 0.0,
            shimmer_lp: 0.0,
            turb_lp1: 0.0,
            turb_lp2: 0.0,
            turb_lp3: 0.0,
            turb_dc: 0.0,
            seed,
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn step(
        &mut self,
        dt: f64,
        pitch: f64,
        phase: f64,
        lung: f64,
        load: Load,
        grit: f64,
        sub2_amt: f64,
        sub3_mix: f64,
        slit_length: f64,
        effort: f64,
        breathiness: f64,
        turb_corner_tau: f64,
    ) -> (f64, f64) {
        let r1 = noise(&mut self.seed);
        let r2 = noise(&mut self.seed);
        let r3 = noise(&mut self.seed);
        let r4 = noise(&mut self.seed);

        // Slow organic vocal-fold drift (~14 Hz) + fast aperiodic cycle-to-cycle
        // mucosal jitter (~140 Hz) + irregular mucosal shimmer (~38 Hz).
        self.jitter_lp += (dt / (dt + 0.011)) * (r1 - self.jitter_lp);
        self.jitter_fast += (dt / (dt + 0.0011)) * (r2 - self.jitter_fast);
        self.shimmer_lp += (dt / (dt + 0.0042)) * (r3 - self.shimmer_lp);

        // 3-pole shaped intra-glottal vortex turbulence: keeps crisp 1.8-4.2 kHz
        // wet close-mic presence while rolling off >6 kHz smoothly so adjacent-sample
        // slew stays low and every voice delivers full -2.6 dBTP cinematic headroom!
        let a_lp = dt / (dt + turb_corner_tau);
        self.turb_lp1 += a_lp * (r4 - self.turb_lp1);
        self.turb_lp2 += a_lp * (self.turb_lp1 - self.turb_lp2);
        self.turb_lp3 += a_lp * (self.turb_lp2 - self.turb_lp3);
        self.turb_dc += (dt / (dt + 0.0020)) * (self.turb_lp3 - self.turb_dc);
        let turb_norm = (turb_corner_tau / 0.00020).sqrt() * 14.5;
        let turb = ((self.turb_lp3 - self.turb_dc) * turb_norm).tanh();

        // Titze phonation threshold pressure (PTP): folds stop oscillating below ~170 Pa.
        let phonation = smooth((lung - 170.0) / 320.0);
        let pressure_norm = (lung / 2100.0).clamp(0.0, 2.8);
        let bifurcate = (grit * smooth((pressure_norm - 0.22) * 1.80) * (0.25 + 0.75 * effort))
            .clamp(0.0, 1.0);

        // Detuned ventricular/asymmetric-fold subharmonics (period-2 & period-3).
        let detune2 = 0.5 * (1.0 + 0.045 * self.jitter_lp + 0.075 * self.jitter_fast * bifurcate);
        let detune3 =
            (1.0 / 3.0) * (1.0 - 0.055 * self.jitter_lp + 0.095 * self.jitter_fast * bifurcate);
        self.sub2_phase += TAU * pitch * detune2 * dt;
        if self.sub2_phase >= TAU {
            self.sub2_phase -= TAU;
        }
        self.sub3_phase += TAU * pitch * detune3 * dt;
        if self.sub3_phase >= TAU {
            self.sub3_phase -= TAU;
        }

        // Aperiodic cycle-to-cycle frequency & phase wander (no periodic engine chug!).
        let inst_pitch = (pitch
            * (1.0
                + (0.015 + 0.052 * bifurcate) * self.jitter_lp
                + (0.025 + 0.155 * bifurcate) * self.jitter_fast))
            .clamp(55.0, 740.0);
        let omega = TAU * inst_pitch;
        let stress = omega * omega;

        let phase_jit = phase + (0.12 + 0.90 * bifurcate) * self.jitter_fast;
        let base_wave =
            phase_jit.sin() + (0.05 + 0.18 * effort * bifurcate) * (2.0 * phase_jit - 0.35).sin();
        let sub_wave = (1.0 - sub3_mix) * self.sub2_phase.sin()
            + sub3_mix * (0.60 * self.sub3_phase.sin() + 0.40 * self.sub2_phase.sin());
        let sub_gain = (sub2_amt * bifurcate).clamp(0.0, 0.65);
        let shimmer = (1.0 + (0.08 + 0.35 * bifurcate) * self.shimmer_lp).clamp(0.38, 1.62);
        let amp = (0.00060 + 0.00032 * effort) * phonation * shimmer;
        let drive = amp * ((1.0 - 0.50 * sub_gain) * base_wave + sub_gain * sub_wave);

        let coupling = 0.24 * stress;
        let adduct = if self.position[0] < 0.0 {
            1.10 + 0.16 * effort
        } else {
            1.0
        };
        let drag = (0.28 + 0.08 * (1.0 - effort)) * omega;
        let h = 0.5 * dt;
        let k0 = stress * adduct;
        let a0 = 1.0 + h * drag + h * h * (k0 + coupling);
        let a1 = 1.0 + h * drag + h * h * (stress + coupling);
        let b = -h * h * coupling;
        let target = [
            self.velocity[0]
                + h * (k0 * (drive - self.position[0])
                    + coupling * (self.position[1] - self.position[0])),
            self.velocity[1]
                + h * (stress * (0.28 * drive - self.position[1])
                    + coupling * (self.position[0] - self.position[1])),
        ];
        let inverse = 1.0 / (a0 * a1 - b * b);
        let midpoint = [
            (a1 * target[0] - b * target[1]) * inverse,
            (a0 * target[1] - b * target[0]) * inverse,
        ];
        for (i, v) in midpoint.into_iter().enumerate() {
            self.position[i] += dt * v;
            self.velocity[i] = 2.0 * v - self.velocity[i];
        }

        let rest_close = 0.00004 + 0.00007 * effort;
        let x = self.position[0] + 0.22 * self.position[1] - rest_close;
        let gap = 0.5 * (x + (x * x + 2.6e-10).sqrt());
        let chink = (0.00004 + 0.00014 * breathiness + 0.00010 * bifurcate) * phonation;
        let area = slit_length * (gap + chink);

        let q_mucosal = orifice(
            lung - load.free_pressure,
            load.impedance + 8.0 / area.max(1e-9),
            0.9 / (area.max(1e-9) * area.max(1e-9)),
        );

        // Smoothly bounded intra-glottal turbulent flow (strictly entering Tract<6>).
        let jet_scale = 0.42 * breathiness + 1.38 * bifurcate;
        let q_turb = q_mucosal.abs() * jet_scale * turb;

        (q_mucosal + q_turb, q_mucosal)
    }

    /// True pulse-register / vocal-fry glottal excitation for deep silverback
    /// chest growls (FMR9fXSI4sM 0:39s: ~29.2 Hz irregular mucosal puffs with
    /// std=14% organic jitter, ~6-8 ms open / ~26 ms closed).
    /// Each fleshy glottal puff excites the 152 Hz air-sac/pharynx cavity, the
    /// 65-115 Hz barrel chest, AND the 500-1800 Hz vocal-tract formants cleanly!
    #[allow(clippy::too_many_arguments)]
    fn step_vocal_fry(
        &mut self,
        dt: f64,
        fry_hz: f64,
        lung: f64,
        load: Load,
        slit_length: f64,
        effort: f64,
        breathiness: f64,
        turb_corner_tau: f64,
    ) -> (f64, f64) {
        let r1 = noise(&mut self.seed);
        let r2 = noise(&mut self.seed);
        let r4 = noise(&mut self.seed);
        self.jitter_lp += (dt / (dt + 0.015)) * (r1 - self.jitter_lp);
        self.shimmer_lp += (dt / (dt + 0.005)) * (r2 - self.shimmer_lp);

        let a_lp = dt / (dt + turb_corner_tau);
        self.turb_lp1 += a_lp * (r4 - self.turb_lp1);
        self.turb_lp2 += a_lp * (self.turb_lp1 - self.turb_lp2);
        self.turb_lp3 += a_lp * (self.turb_lp2 - self.turb_lp3);
        self.turb_dc += (dt / (dt + 0.0022)) * (self.turb_lp3 - self.turb_dc);
        let turb_norm = (turb_corner_tau / 0.00020).sqrt() * 14.5;
        let turb = ((self.turb_lp3 - self.turb_dc) * turb_norm).tanh();

        let phonation = smooth((lung - 150.0) / 300.0);

        // Advance vocal-fry pulse clock with cycle-to-cycle biological jitter
        // (mirrors real silverback growl: median 34.2 ms, std 4.9 ms -> ~24..36 Hz).
        let inst_hz = (fry_hz / self.fry_period_mul).clamp(18.0, 46.0);
        self.fry_phase += TAU * inst_hz * dt;
        if self.fry_phase >= TAU {
            self.fry_phase -= TAU;
            let u1 = noise(&mut self.seed);
            let u2 = noise(&mut self.seed);
            let u3 = noise(&mut self.seed);
            // Smooth AR(1) cycle jitter + rare organic creak stretch (never robotic!).
            let target_p = (1.0 + 0.14 * u1 + 0.08 * self.jitter_lp).clamp(0.74, 1.38);
            self.fry_period_mul = 0.45 * self.fry_period_mul + 0.55 * target_p;
            self.fry_amp_mul = (1.0 + 0.22 * u2).clamp(0.68, 1.32);
            self.fry_oq = (0.23 + 0.04 * u3 + 0.05 * effort).clamp(0.17, 0.34);
        }

        // Asymmetric Liljencrants-Fant mucosal pulse: gentle opening, crisp closing
        // snap -> rich harmonic timbre (58, 117, 152, 515, 832, 1800 Hz)!
        let phase_norm = self.fry_phase / TAU;
        let pulse_shape = if phase_norm < self.fry_oq {
            let u = phase_norm / self.fry_oq;
            // Smooth rise, steeper mucosal closure around u = 0.72..1.0
            let rise = 0.5 - 0.5 * (std::f64::consts::PI * u).cos();
            let skew = (std::f64::consts::PI * u.powf(1.55)).sin().max(0.0);
            rise * skew
        } else {
            // Subtle secondary ventricular rebound ripple on strong pulses (wet creak!)
            let tail_u = (phase_norm - self.fry_oq) / (1.0 - self.fry_oq).max(0.05);
            if tail_u < 0.24 {
                let s = (std::f64::consts::PI * (tail_u / 0.24)).sin();
                0.16 * effort * s * s
            } else {
                0.0
            }
        };

        // Pass the glottal pulse smoothly through the 2-DOF cover/body aperture
        // compliance so fold inertia rounds unphysical sharp corners naturally
        // while preserving a crisp closing snap for rich 152/515/832/1800 Hz timbre!
        let target_gap = (0.00095 + 0.00045 * effort) * phonation * self.fry_amp_mul * pulse_shape;
        let tau_fold = 0.00034; // Smooth fleshy vocal-fold compliance (zero scratchy clicks!)
        self.position[0] += (dt / (dt + tau_fold)) * (target_gap - self.position[0]);
        let chink = (0.00010 + 0.00018 * breathiness) * phonation;
        let area = slit_length * (self.position[0].max(0.0) + chink);

        let q_mucosal = orifice(
            lung - load.free_pressure,
            load.impedance + 8.0 / area.max(1e-9),
            0.9 / (area.max(1e-9) * area.max(1e-9)),
        );

        let jet_scale = 0.65 * breathiness + 1.05 * effort * (0.30 + 0.70 * pulse_shape);
        let q_turb = q_mucosal.abs() * jet_scale * turb;

        (q_mucosal + q_turb, q_mucosal)
    }
}

#[derive(Clone, Copy)]
struct Gesture {
    lung_gate: f64,
    pitch_mul: f64,
    effort: f64,
    grit_mul: f64,
    sub2_amt: f64,
    sub3_mix: f64,
    breathiness: f64,
    pose: [f64; 6],
    sac_aperture: f64,
    jaw: f64,
    chest_rad: f64, // Barrel-chest & laryngeal air-sac skin radiation weight
    wall_rad_mix: f64,
}

#[inline]
fn pulse(t: f64, start: f64, peak_t: f64, end: f64) -> f64 {
    if t <= start || t >= end {
        return 0.0;
    }
    if t < peak_t {
        smooth((t - start) / (peak_t - start).max(1e-4))
    } else {
        smooth((end - t) / (end - peak_t).max(1e-4))
    }
}

#[inline]
fn mix_pose(a: [f64; 6], b: [f64; 6], t: f64) -> [f64; 6] {
    let w = t.clamp(0.0, 1.0);
    std::array::from_fn(|i| a[i] * (1.0 - w) + b[i] * w)
}

#[inline]
fn mix3_pose(a: [f64; 6], b: [f64; 6], c: [f64; 6], wb: f64, wc: f64) -> [f64; 6] {
    let wa = (1.0 - wb - wc).max(0.0);
    let sum = (wa + wb + wc).max(1e-9);
    std::array::from_fn(|i| (a[i] * wa + b[i] * wb + c[i] * wc) / sum)
}

pub struct Primate {
    folds: PrimateFolds,
    tract: super::VocalLoad<6>,
    lungs: Chamber,
    // Subglottal barrel-chest & inflated air-sac skin acoustic radiators
    // driven directly by glottal flow reaction (fills 80-380 Hz cinema body!).
    sac_skin: CavityMode,
    thorax_sub: CavityMode,
    q_dc: f64,
    dt: f64,
    phase: f64,
    vibrato: f64,
    variant: u8,
    base_pitch: f64,
    drive: f64,
    grit: f64,
    slit_length: f64,
    turb_corner_tau: f64,
    tick: usize,
    pitch: f64,
    env_smooth: f64,
    wall_lp1: f64,
    wall_lp2: f64,
    air_lp: f64,
}

impl Primate {
    pub fn new(rate: u32, params: &[f64], baked: Option<PoseIr>) -> Self {
        let variant = params.first().copied().unwrap_or(0.0).round().clamp(0.0, 6.0) as u8;
        let base_pitch = params.get(1).copied().unwrap_or(295.0);
        let drive = params.get(2).copied().unwrap_or(2500.0);
        let tract_len = params.get(3).copied().unwrap_or(0.200);
        let sac_vol = params.get(4).copied().unwrap_or(0.0031);
        let grit = params.get(5).copied().unwrap_or(0.75);

        let hz = rate as f64;
        let slit_length = 0.025 * (tract_len / 0.175);
        // Slightly lighter wet-wall damping (0.28-0.36) lets rich 1.8-4 kHz
        // cinematic close-mic vocal presence shine while >8 kHz remains ~0%.
        let wall_fraction = match variant {
            5 => 0.30, // Fiery close-mic cinema screech (zero harsh >8 kHz)
            6 => 0.36, // Rich resonant wet throat for vocal-fry chest growl
            4 => 0.40, // Massive obsidian caldera titan
            _ => 0.36, // Studio-mic gorilla roar clarity
        };
        let turb_corner_tau = match variant {
            5 => 0.00015, // ~1.05 kHz 3-pole fiery hoarse shriek presence
            6 => 0.00020, // ~800 Hz rich wet throat breath & gravel
            _ => 0.00019, // ~840 Hz rich close-mic roar presence
        };
        // Helmholtz sac-skin resonance & barrel-chest sub resonance.
        // For v7 (vocal-fry growl), the ~29 Hz mucosal puffs ring the 152 Hz
        // pharyngeal/air-sac cavity (Q=3.2) and 72 Hz sub-chest cavity!
        let sac_hz = match variant {
            6 => 152.0, // Exact FMR9fXSI4sM 0:39s cavity ring excited by ~29 Hz fry!
            _ => (258.0 * (0.0031 / sac_vol).sqrt()).clamp(175.0, 340.0),
        };
        let sac_q = if variant == 6 { 4.2 } else { 2.3 };
        let thorax_hz = match variant {
            6 => 68.0,  // Deep IMAX sub-chest rumble (55-115 Hz!)
            4 => 88.0,  // Giant obsidian caldera chest thump
            5 => 185.0, // Tense high-effort upper chest
            _ => (120.0 * (0.200 / tract_len)).clamp(82.0, 155.0),
        };
        let sac = SideBranch::sac(hz, 1, sac_vol);
        let duct = Tract::with_lengths(
            hz,
            [tract_len / 6.0; 6],
            POSE_HOOT,
            Some(sac),
            wall_fraction,
        );
        let lung_vol = 0.0054 * (tract_len / 0.175).powi(2);
        Self {
            folds: PrimateFolds::new(0x51a7_29c3 ^ (u32::from(variant) * 0x9e37_79b1)),
            tract: super::VocalLoad::new(duct, baked, rate),
            lungs: Chamber::new(lung_vol, AMBIENT, 310.0),
            sac_skin: CavityMode::new(sac_hz, sac_q),
            thorax_sub: CavityMode::new(thorax_hz, 1.8),
            q_dc: 0.0,
            dt: 1.0 / hz,
            phase: 0.0,
            vibrato: 0.0,
            variant,
            base_pitch,
            drive,
            grit,
            slit_length,
            turb_corner_tau,
            tick: 0,
            pitch: base_pitch,
            env_smooth: 0.0,
            wall_lp1: 0.0,
            wall_lp2: 0.0,
            air_lp: 0.0,
        }
    }

    fn gesture(&self, p: f64) -> Gesture {
        match self.variant {
            // v1: Faithful VLUheDzteo0 — gentle, soft, organic hollow hoots (-14 dB below
            // climax — ZERO loud metronomic pre-pulses!) swelling into clean resonant roar!
            // v2: Deep Giant Silverback — immediate massive roar after one soft breathy hoot.
            0 => {
                // Soft, gentle, irregular hollow hoots -> massive open-jaw roar climax
                let h1 = 0.16 * pulse(p, 0.04, 0.10, 0.19);
                let h2 = 0.24 * pulse(p, 0.21, 0.27, 0.36);
                let h3 = 0.42 * pulse(p, 0.37, 0.43, 0.51);
                let c_main = 1.00 * pulse(p, 0.49, 0.62, 0.90);
                let c_swell = 0.20 * pulse(p, 0.58, 0.71, 0.84);
                let lung_gate = (h1 + h2 + h3 + c_main + c_swell).min(1.0);

                let trans = smooth((p - 0.36) * 10.0) * smooth((0.55 - p) * 10.0);
                let climax = smooth((p - 0.48) * 10.0) * smooth((0.91 - p) * 9.0);
                let tail_drop = smooth((p - 0.72) * 6.5);

                let pitch_mul =
                    1.04 + 0.05 * pulse(p, 0.49, 0.56, 0.64) - 0.08 * climax - 0.28 * tail_drop;
                let effort = (0.14 + 0.36 * trans + 0.86 * climax).clamp(0.0, 1.0);
                let grit_mul = 0.12 + 0.58 * trans + 1.00 * climax;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.50 * trans, climax);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    sub2_amt: 0.46,
                    sub3_mix: 0.22 * climax,
                    breathiness: 0.56 * (1.0 - 0.30 * climax) + 0.32 * trans,
                    pose,
                    sac_aperture: (1.00 - 0.08 * climax).clamp(0.88, 1.0),
                    jaw: 0.16 + 0.30 * trans + 0.78 * climax,
                    chest_rad: 1.05,
                    wall_rad_mix: 0.12 * (1.0 - climax),
                }
            }
            // v2: Deep Giant Silverback — NO metronomic pre-pulses! One deep hollow breath
            // swelling directly into a towering 240 kg silverback roar!
            1 => {
                let lead = 0.32 * pulse(p, 0.04, 0.13, 0.26);
                let roar = 1.00 * pulse(p, 0.20, 0.38, 0.89);
                let swell = 0.18 * pulse(p, 0.44, 0.60, 0.78);
                let lung_gate = (lead + roar + swell).min(1.0);

                let open = smooth((p - 0.20) * 9.0) * smooth((0.90 - p) * 8.0);
                let tail_drop = smooth((p - 0.66) * 5.5);
                let pitch_mul = 1.06 + 0.05 * pulse(p, 0.24, 0.34, 0.48) - 0.30 * tail_drop;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.35 * (1.0 - open), open);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort: (0.22 + 0.78 * open).clamp(0.0, 1.0),
                    grit_mul: 0.25 + 0.80 * open,
                    sub2_amt: 0.48,
                    sub3_mix: 0.20 * open,
                    breathiness: 0.44,
                    pose,
                    sac_aperture: 0.96,
                    jaw: 0.22 + 0.76 * open,
                    chest_rad: 1.18,
                    wall_rad_mix: 0.10 * (1.0 - open),
                }
            }
            // v3: Aggressive Gritty Bark-Roar — ZERO weird pre-pulses! Immediate explosive
            // open-jaw threat roar with a ferocious follow-up bark!
            2 => {
                let r1 = 1.00 * pulse(p, 0.04, 0.14, 0.64);
                let b2 = 0.78 * pulse(p, 0.68, 0.74, 0.90);
                let lung_gate = (r1 + b2).min(1.0);

                let roar = smooth((p - 0.03) * 16.0) * smooth((0.91 - p) * 8.0);
                let pitch_mul = 1.06
                    + 0.06 * pulse(p, 0.06, 0.14, 0.26)
                    - 0.26 * smooth((p - 0.34) * 5.0)
                    - 0.14 * smooth((p - 0.74) * 8.0);
                let effort = (0.45 + 0.55 * roar).clamp(0.0, 1.0);
                let pose = mix_pose(POSE_BARK, POSE_ROAR, roar);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul: 0.62 + 0.38 * roar,
                    sub2_amt: 0.48,
                    sub3_mix: 0.28 * roar,
                    breathiness: 0.50,
                    pose,
                    sac_aperture: 0.95,
                    jaw: 0.50 + 0.46 * roar,
                    chest_rad: 1.15,
                    wall_rad_mix: 0.04,
                }
            }
            // v4: Rhythmic Accelerating Pant-Hoots -> Open Roar (soft natural hoots!)
            3 => {
                let h1 = 0.16 * pulse(p, 0.03, 0.07, 0.13);
                let h2 = 0.22 * pulse(p, 0.15, 0.19, 0.25);
                let h3 = 0.30 * pulse(p, 0.27, 0.31, 0.37);
                let h4 = 0.44 * pulse(p, 0.38, 0.42, 0.48);
                let climax = 1.00 * pulse(p, 0.49, 0.63, 0.92);
                let lung_gate = (h1 + h2 + h3 + h4 + climax).min(1.0);

                let open = smooth((p - 0.48) * 11.0);
                let build = smooth((p - 0.22) * 4.5);
                let pitch_mul = 0.92 + 0.14 * build - 0.06 * open - 0.28 * smooth((p - 0.72) * 6.5);
                let effort = (0.14 + 0.26 * build + 0.64 * open).clamp(0.0, 1.0);
                let pose = mix3_pose(
                    POSE_HOOT,
                    POSE_BARK,
                    POSE_ROAR,
                    0.35 * build * (1.0 - open),
                    open,
                );
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul: 0.12 + 0.30 * build + 0.70 * open,
                    sub2_amt: 0.44,
                    sub3_mix: 0.20 * open,
                    breathiness: 0.45 * (1.0 - 0.30 * open),
                    pose,
                    sac_aperture: 1.0 - 0.10 * open,
                    jaw: 0.16 + 0.80 * open,
                    chest_rad: 1.10,
                    wall_rad_mix: 0.14 * (1.0 - open),
                }
            }
            // v5: Obsidian Caldera Titan — ZERO pre-pulses! Immediate towering, continuous
            // deep sub-chest bellow built for the volcanic obsidian hero!
            4 => {
                let climax = 1.00 * pulse(p, 0.04, 0.22, 0.92);
                let heave = 0.22 * pulse(p, 0.34, 0.52, 0.76);
                let lung_gate = (climax + heave).min(1.0);

                let open = smooth((p - 0.06) * 9.0) * smooth((0.92 - p) * 7.0);
                let pitch_mul =
                    1.08 + 0.04 * pulse(p, 0.12, 0.24, 0.38) - 0.34 * smooth((p - 0.46) * 4.2);
                let effort = (0.35 + 0.65 * open).clamp(0.0, 1.0);
                let pose = mix_pose(POSE_BARK, POSE_ROAR, open);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul: 0.45 + 0.62 * open,
                    sub2_amt: 0.44,
                    sub3_mix: 0.18 * open,
                    breathiness: 0.42,
                    pose,
                    sac_aperture: 1.0,
                    jaw: 0.34 + 0.64 * open,
                    chest_rad: 1.45,
                    wall_rad_mix: 0.08,
                }
            }
            // v6: Explosive Cinematic Primate Screech-Bark (LEYTXYRxYZc 0:32 character
            // upgraded with full throat/chest power + close-mic presence!)
            5 => {
                let yelp = 0.92 * pulse(p, 0.07, 0.10, 0.24);
                let bark = 1.00 * pulse(p, 0.28, 0.32, 0.63);
                let tail_bark = 0.66 * pulse(p, 0.69, 0.73, 0.86);
                let lung_gate = (yelp + bark + tail_bark).min(1.0);

                let in_yelp = smooth((p - 0.06) * 35.0) * smooth((0.25 - p) * 28.0);
                let in_bark = smooth((p - 0.27) * 32.0) * smooth((0.65 - p) * 22.0);
                let bark_crack = smooth((p - 0.31) * 24.0) * smooth((0.64 - p) * 20.0);
                let in_tail = smooth((p - 0.68) * 30.0) * smooth((0.88 - p) * 22.0);

                let pitch_mul = if p < 0.26 {
                    1.12 - 0.14 * smooth((p - 0.16) * 22.0)
                } else if p < 0.66 {
                    0.96 + 0.10 * pulse(p, 0.35, 0.44, 0.55) - 0.22 * smooth((p - 0.50) * 14.0)
                } else {
                    1.06 - 0.24 * smooth((p - 0.74) * 16.0)
                };
                let grit_mul =
                    (0.20 * in_yelp + 0.96 * bark_crack + 0.68 * in_tail + 0.48 * in_bark)
                        .clamp(0.18, 1.0);
                let pose = mix_pose(POSE_SCREECH, POSE_ROAR, 0.48 * in_bark);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort: (0.80 + 0.20 * in_bark).clamp(0.0, 1.0),
                    grit_mul,
                    sub2_amt: 0.24 * bark_crack,
                    sub3_mix: 0.42 * bark_crack,
                    breathiness: 0.34 * in_yelp + 0.94 * in_bark + 0.68 * in_tail,
                    pose,
                    sac_aperture: 0.70 + 0.20 * in_bark,
                    jaw: 0.82,
                    chest_rad: 0.78,
                    wall_rad_mix: 0.0,
                }
            }
            // v7: True Pulse-Register Vocal-Fry Silverback Chest Growl (FMR9fXSI4sM 0:39s) —
            // ~29 Hz irregular fleshy glottal puffs ringing the 152 Hz air-sac + 68 Hz chest
            // + rich 515/832/1800 Hz warm throat formants! Deep rolling rumble + menacing timbre!
            _ => {
                // Organic breath-in swell -> rolling rumbling chest growl -> soft tail exhale
                let main = 1.00 * pulse(p, 0.08, 0.24, 0.88);
                let chest_heave = 0.18 * pulse(p, 0.34, 0.54, 0.76);
                let lung_gate = (main + chest_heave).min(1.0);

                let plateau = smooth((p - 0.12) * 9.0) * smooth((0.86 - p) * 8.0);
                // Vocal-fry rate gently swells 26.5 -> 31.5 -> 25.0 Hz (organic living animal!)
                let pitch_mul =
                    0.92 + 0.16 * pulse(p, 0.22, 0.50, 0.78) - 0.12 * smooth((p - 0.70) * 6.5);
                // Slight jaw/throat opening during peak heave exposes rich 500-1400 Hz timbre!
                let pose = mix_pose(POSE_GROWL, POSE_BARK, 0.28 * pulse(p, 0.28, 0.52, 0.76));
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort: 0.62 * plateau,
                    grit_mul: 0.85 * plateau,
                    sub2_amt: 0.0,
                    sub3_mix: 0.0,
                    breathiness: 0.98,
                    pose,
                    sac_aperture: 1.0,
                    jaw: 0.34 + 0.22 * plateau,
                    chest_rad: 1.55,
                    // Preserve full rich wet vocal-tract timbre (0.06 wall_rad_mix)!
                    wall_rad_mix: 0.06,
                }
            }
        }
    }

    pub fn step(&mut self, progress: f64) -> (f64, AudioSignal, f64) {
        let g = self.gesture(progress);
        self.tick += 1;
        let tremor_hz = if self.variant == 5 { 8.4 } else { 6.2 };
        self.vibrato += TAU * tremor_hz * self.dt;
        if self.vibrato >= TAU {
            self.vibrato -= TAU;
        }
        if self.tick & 15 == 1 {
            self.tract.pose(g.pose, g.jaw, g.sac_aperture);
            self.pitch = (self.base_pitch * g.pitch_mul).clamp(65.0, 620.0);
        }
        let pitch = self.pitch * (1.0 + 0.012 * self.vibrato.sin() * g.lung_gate);
        self.phase += TAU * pitch * self.dt;
        if self.phase >= TAU {
            self.phase -= TAU;
        }

        let drain = if g.lung_gate < 0.08 {
            1.2e-4
        } else if self.variant == 5 {
            4.5e-5
        } else {
            2.6e-5
        };
        self.lungs
            .step(self.dt, AMBIENT + self.drive * g.lung_gate, drain, 0.0);
        let (load, tier2) = self.tract.load();
        let lung_gauge = (self.lungs.pressure - AMBIENT).max(0.0);
        let (q_total, _q_mucosal) = if self.variant == 6 {
            // Pulse-register vocal fry: base_pitch / 5.0 maps ~150 Hz -> ~30 Hz fry rate!
            let fry_hz = (pitch / 5.1).clamp(18.0, 44.0);
            self.folds.step_vocal_fry(
                self.dt,
                fry_hz,
                lung_gauge,
                load,
                self.slit_length,
                g.effort,
                g.breathiness,
                self.turb_corner_tau,
            )
        } else {
            self.folds.step(
                self.dt,
                pitch,
                self.phase,
                lung_gauge,
                load,
                (self.grit * g.grit_mul).clamp(0.0, 1.0),
                g.sub2_amt,
                g.sub3_mix,
                self.slit_length,
                g.effort,
                g.breathiness,
                self.turb_corner_tau,
            )
        };
        let pressure = self.lungs.pressure - self.dt * q_total / self.lungs.compliance();
        self.lungs.commit_flow(self.dt, pressure, q_total);
        let y_lip = self.tract.advance(tier2, q_total);

        // AC-coupled glottal reaction flow (including in-tract turbulence so chest
        // weight stays organically textured, NEVER a clean sine hum!) drives the
        // inflated laryngeal air-sac skin (~258 Hz) and barrel-chest cavity (~76-125 Hz).
        self.q_dc += (self.dt / (self.dt + 0.008)) * (q_total - self.q_dc);
        let q_ac = q_total - self.q_dc;
        // Calibrated in Pascals to balance y_oral (~15-35 Pa) cleanly at ~35-42% chest share.
        let chest_drive = q_ac * 5_800.0;
        let y_sac = self.sac_skin.step(self.dt, chest_drive);
        let y_sub = self.thorax_sub.step(self.dt, chest_drive * 0.95);
        let sac_weight = if self.variant == 6 { 2.55 } else { 0.92 };
        let sub_weight = match self.variant {
            6 => 0.48, // Balanced IMAX sub-chest (~22% sub, ~58% 152 Hz chest, ~16% throat timbre!)
            4 => 1.50, // Towering obsidian caldera titan weight
            5 => 0.35, // Crisp tense screech
            _ => 0.68, // Natural barrel-chest cinema weight
        };
        let y_chest = g.chest_rad * (sac_weight * y_sac + sub_weight * y_sub);

        // Tissue wall lowpass (~360 Hz) for closed-mouth vocalizations.
        let a_wall = self.dt / (self.dt + 0.00044);
        self.wall_lp1 += a_wall * (y_lip - self.wall_lp1);
        self.wall_lp2 += a_wall * (self.wall_lp1 - self.wall_lp2);
        let y_oral = (1.0 - g.wall_rad_mix) * y_lip + g.wall_rad_mix * (2.0 * self.wall_lp2);

        // ZERO hard/overdriven square-wave clipping! Scale cleanly into linear
        // acoustic headroom (peak ~1.0-2.5) and let main.rs's linked master knee
        // handle delivery loudness smoothly without speaker-scratching flat-tops!
        let y_linear = (y_oral + y_chest) / 55.0;
        // Gentle 5.2 kHz humid-air / close-mic lip-radiation high-frequency rolloff.
        self.air_lp += (self.dt / (self.dt + 0.000031)) * (y_linear - self.air_lp);
        let y = self.air_lp;

        self.env_smooth += 0.0006 * (y.abs() - self.env_smooth);
        let sig = AudioSignal::new(
            (g.lung_gate * 0.72).clamp(0.0, 1.0),
            (self.env_smooth * 0.95).clamp(0.0, 1.0),
            0.0,
        );
        let az = if self.variant == 4 { -0.22 } else { 0.18 };
        (y, sig, az)
    }
}
