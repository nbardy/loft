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
const POSE_HOOT: [f64; 6] = [0.00072, 0.00175, 0.00380, 0.00520, 0.00190, 0.00038];
const POSE_BARK: [f64; 6] = [0.00068, 0.00110, 0.00245, 0.00410, 0.00360, 0.00185];
const POSE_ROAR: [f64; 6] = [0.00064, 0.00072, 0.00155, 0.00360, 0.00460, 0.00340];
const POSE_SCREECH: [f64; 6] = [0.00046, 0.00044, 0.00110, 0.00285, 0.00375, 0.00340];
const POSE_GROWL: [f64; 6] = [0.00090, 0.00230, 0.00480, 0.00600, 0.00110, 0.00018];

/// Biomechanical extension of `BodyCover` (human singing folds) for great-ape
/// vocalizations. Preserves the two-mass midpoint mucosal mechanics and
/// Bernoulli orifice port feeding `Tract<6>` + `SideBranch::sac`.
///
/// Key physical invariants (learned from direct ear-in-the-loop iteration):
/// 1. Titze Phonation Threshold Pressure (PTP): fold oscillation stops cleanly
///    below ~170 Pa so there is ZERO phantom hum drone between syllables.
/// 2. ZERO periodic 20-45 Hz rattle/chug LFOs (which always sound like a
///    piston car engine / motor-brake). Roughness is purely aperiodic cycle-to-
///    cycle mucosal chaos + irregular ventricular subharmonic bifurcation +
///    Reynolds-gated intra-glottal vortex turbulence entering `Tract<6>`.
/// 3. Closed-mouth transcutaneous wall radiation (in `Primate::step`): when
///    the jaw closes (`jaw -> 0`), acoustic energy radiates predominantly
///    through fleshy neck/chest tissue rather than a high-passed lip slit.
struct PrimateFolds {
    position: [f64; 2],
    velocity: [f64; 2],
    sub2_phase: f64,
    sub3_phase: f64,
    jitter_lp: f64,
    jitter_fast: f64,
    shimmer_lp: f64,
    // 3-pole lowpass + 1-pole highpass shaping intra-glottal vortex turbulence
    // strictly inside the glottal Strouhal band before Tract<6> (zero >2 kHz hiss).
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
    ) -> f64 {
        let r1 = noise(&mut self.seed);
        let r2 = noise(&mut self.seed);
        let r3 = noise(&mut self.seed);
        let r4 = noise(&mut self.seed);

        // Slow organic vocal-fold drift (~14 Hz) + fast aperiodic cycle-to-cycle
        // mucosal jitter (~135 Hz) + irregular mucosal shimmer (~38 Hz).
        self.jitter_lp += (dt / (dt + 0.011)) * (r1 - self.jitter_lp);
        self.jitter_fast += (dt / (dt + 0.0012)) * (r2 - self.jitter_fast);
        self.shimmer_lp += (dt / (dt + 0.0042)) * (r3 - self.shimmer_lp);

        // Band-limited intra-glottal vortex turbulence strictly inside Tract<6>.
        let a_lp = dt / (dt + turb_corner_tau);
        self.turb_lp1 += a_lp * (r4 - self.turb_lp1);
        self.turb_lp2 += a_lp * (self.turb_lp1 - self.turb_lp2);
        self.turb_lp3 += a_lp * (self.turb_lp2 - self.turb_lp3);
        self.turb_dc += (dt / (dt + 0.0018)) * (self.turb_lp3 - self.turb_dc);
        // Scale to compensate for 3-pole attenuation at 96 kHz oversampling.
        let turb_norm = (turb_corner_tau / 0.00024).sqrt() * 14.0;
        let turb = (self.turb_lp3 - self.turb_dc) * turb_norm;

        // Titze phonation threshold pressure (PTP): folds stop oscillating below ~170 Pa.
        let phonation = smooth((lung - 170.0) / 340.0);
        let pressure_norm = (lung / 2200.0).clamp(0.0, 2.8);
        let bifurcate = (grit * smooth((pressure_norm - 0.24) * 1.75) * (0.25 + 0.75 * effort))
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
                + (0.014 + 0.048 * bifurcate) * self.jitter_lp
                + (0.022 + 0.145 * bifurcate) * self.jitter_fast))
            .clamp(55.0, 740.0);
        let omega = TAU * inst_pitch;
        let stress = omega * omega;

        let phase_jit = phase + (0.10 + 0.85 * bifurcate) * self.jitter_fast;
        let base_wave =
            phase_jit.sin() + (0.03 + 0.12 * effort * bifurcate) * (2.0 * phase_jit - 0.3).sin();
        let sub_wave = (1.0 - sub3_mix) * self.sub2_phase.sin()
            + sub3_mix * (0.60 * self.sub3_phase.sin() + 0.40 * self.sub2_phase.sin());
        let sub_gain = (sub2_amt * bifurcate).clamp(0.0, 0.65);
        let shimmer = (1.0 + (0.08 + 0.38 * bifurcate) * self.shimmer_lp).clamp(0.32, 1.72);
        let amp = (0.00058 + 0.00030 * effort) * phonation * shimmer;
        let drive = amp * ((1.0 - 0.50 * sub_gain) * base_wave + sub_gain * sub_wave);

        let coupling = 0.24 * stress;
        let adduct = if self.position[0] < 0.0 {
            1.06 + 0.12 * effort
        } else {
            1.0
        };
        let drag = (0.29 + 0.08 * (1.0 - effort)) * omega;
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

        let rest_close = 0.00004 + 0.00006 * effort;
        let x = self.position[0] + 0.22 * self.position[1] - rest_close;
        let gap = 0.5 * (x + (x * x + 2.6e-10).sqrt());
        let chink = (0.00004 + 0.00012 * breathiness + 0.00009 * bifurcate) * phonation;
        let area = slit_length * (gap + chink);

        let q_mucosal = orifice(
            lung - load.free_pressure,
            load.impedance + 8.0 / area.max(1e-9),
            0.9 / (area.max(1e-9) * area.max(1e-9)),
        );

        // Reynolds-gated intra-glottal turbulent flow (strictly entering Tract<6>!).
        let jet_scale = 0.36 * breathiness + 1.32 * bifurcate;
        let q_turb = q_mucosal.abs() * jet_scale * turb;

        q_mucosal + q_turb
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
    wall_rad_mix: f64, // 0 = open-mouth lip radiation, 1 = closed-mouth fleshy tissue radiation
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
    // 2-pole mass-controlled tissue wall radiation states for closed-mouth growling.
    wall_lp1: f64,
    wall_lp2: f64,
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
        let wall_fraction = match variant {
            5 => 0.32, // Raw outdoor primate screech
            6 => 0.58, // Closed-mouth deep silverback purr-growl
            4 => 0.46, // Massive obsidian caldera titan
            _ => 0.42, // Warm wet gorilla vocal tract
        };
        let turb_corner_tau = match variant {
            5 => 0.00017, // Higher Strouhal glottal turbulence (~930 Hz) for hoarse shriek
            6 => 0.00052, // Soft low-frequency breathy chest rumble (~300 Hz) for dark growl
            _ => 0.00024, // Natural ~660 Hz gorilla roar turbulence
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
        }
    }

    fn gesture(&self, p: f64) -> Gesture {
        match self.variant {
            // v1: Faithful VLUheDzteo0 — clean discrete soft pant-hoots (zero hum drone!)
            // escalating into a fierce, wet, guttural ape roar climax!
            // v2: Deep Giant Silverback — same phrasing, scaled to a massive 240 kg male.
            0 | 1 => {
                let h1 = 0.24 * pulse(p, 0.05, 0.085, 0.13);
                let h2 = 0.30 * pulse(p, 0.16, 0.195, 0.24);
                let h3 = 0.38 * pulse(p, 0.27, 0.305, 0.35);
                let h4 = 0.48 * pulse(p, 0.37, 0.405, 0.45);
                let h5 = 0.64 * pulse(p, 0.46, 0.500, 0.55);
                let c_main = 1.00 * pulse(p, 0.55, 0.67, 0.89);
                let c_swell = 0.18 * pulse(p, 0.62, 0.73, 0.84);
                let lung_gate = (h1 + h2 + h3 + h4 + h5 + c_main + c_swell).min(1.0);

                let trans = smooth((p - 0.44) * 11.0) * smooth((0.60 - p) * 10.0);
                let climax = smooth((p - 0.54) * 12.0) * smooth((0.91 - p) * 9.0);
                let tail_drop = smooth((p - 0.73) * 7.0);

                let hoot_scoop = 0.06 * (h1 + h2 + h3 + h4) * 2.2;
                let burst_kick = 0.07 * pulse(p, 0.53, 0.58, 0.64);
                let pitch_mul =
                    1.03 + hoot_scoop + burst_kick - 0.06 * trans - 0.11 * climax - 0.29 * tail_drop;
                let effort = (0.14 + 0.38 * trans + 0.86 * climax).clamp(0.0, 1.0);
                let grit_mul = 0.12 + 0.62 * trans + 1.00 * climax;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.55 * trans, climax);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    sub2_amt: 0.48,
                    sub3_mix: 0.24 * climax,
                    breathiness: 0.62 * (1.0 - 0.35 * climax) + 0.35 * trans,
                    pose,
                    sac_aperture: (1.00 - 0.08 * climax).clamp(0.85, 1.0),
                    jaw: 0.15 + 0.30 * trans + 0.78 * climax,
                    wall_rad_mix: 0.22 * (1.0 - climax),
                }
            }
            // v3: Aggressive Gritty Bark-Roar
            2 => {
                let b1 = 0.48 * pulse(p, 0.05, 0.09, 0.16);
                let b2 = 0.72 * pulse(p, 0.19, 0.24, 0.31);
                let r1 = 1.00 * pulse(p, 0.32, 0.46, 0.73);
                let b3 = 0.64 * pulse(p, 0.75, 0.80, 0.90);
                let lung_gate = (b1 + b2 + r1 + b3).min(1.0);

                let roar = smooth((p - 0.29) * 13.0) * smooth((0.88 - p) * 8.0);
                let pitch_mul = 1.02
                    + 0.07 * pulse(p, 0.32, 0.40, 0.52)
                    - 0.22 * smooth((p - 0.52) * 5.5)
                    - 0.14 * smooth((p - 0.76) * 8.0);
                let effort = (0.35 + 0.65 * roar).clamp(0.0, 1.0);
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.55 * (1.0 - roar), roar);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul: 0.55 + 0.55 * roar,
                    sub2_amt: 0.52,
                    sub3_mix: 0.32 * roar,
                    breathiness: 0.35 + 0.25 * roar,
                    pose,
                    sac_aperture: 0.92,
                    jaw: 0.35 + 0.60 * roar,
                    wall_rad_mix: 0.10,
                }
            }
            // v4: Rhythmic Accelerating Pant-Hoots -> Open Roar
            3 => {
                let h1 = 0.26 * pulse(p, 0.03, 0.07, 0.12);
                let h2 = 0.32 * pulse(p, 0.14, 0.18, 0.23);
                let h3 = 0.40 * pulse(p, 0.25, 0.28, 0.33);
                let h4 = 0.50 * pulse(p, 0.34, 0.37, 0.41);
                let h5 = 0.64 * pulse(p, 0.42, 0.45, 0.49);
                let h6 = 0.78 * pulse(p, 0.49, 0.52, 0.56);
                let climax = 1.00 * pulse(p, 0.56, 0.69, 0.92);
                let lung_gate = (h1 + h2 + h3 + h4 + h5 + h6 + climax).min(1.0);

                let open = smooth((p - 0.53) * 12.0);
                let build = smooth((p - 0.25) * 4.5);
                let pitch_mul = 0.92 + 0.14 * build - 0.06 * open - 0.28 * smooth((p - 0.73) * 6.5);
                let effort = (0.14 + 0.26 * build + 0.65 * open).clamp(0.0, 1.0);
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
                    grit_mul: 0.10 + 0.28 * build + 0.72 * open,
                    sub2_amt: 0.46,
                    sub3_mix: 0.20 * open,
                    breathiness: 0.45 * (1.0 - 0.35 * open),
                    pose,
                    sac_aperture: 1.0 - 0.12 * open,
                    jaw: 0.14 + 0.80 * open,
                    wall_rad_mix: 0.25 * (1.0 - open),
                }
            }
            // v5: Obsidian Caldera Titan
            4 => {
                let h1 = 0.36 * pulse(p, 0.04, 0.12, 0.22);
                let h2 = 0.60 * pulse(p, 0.24, 0.32, 0.42);
                let climax = 1.00 * pulse(p, 0.43, 0.61, 0.93);
                let lung_gate = (h1 + h2 + climax).min(1.0);

                let open = smooth((p - 0.40) * 8.0);
                let pitch_mul =
                    1.06 - 0.10 * smooth((p - 0.34) * 5.0) - 0.27 * smooth((p - 0.66) * 5.0);
                let effort = (0.28 + 0.72 * open).clamp(0.0, 1.0);
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.40 * (1.0 - open), open);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul: 0.32 + 0.75 * open,
                    sub2_amt: 0.45,
                    sub3_mix: 0.18 * open,
                    breathiness: 0.38,
                    pose,
                    sac_aperture: 0.98,
                    jaw: 0.24 + 0.72 * open,
                    wall_rad_mix: 0.28 * (1.0 - 0.7 * open),
                }
            }
            // v6: Explosive Staccato Primate Screech-Bark targeting LEYTXYRxYZc (31.5-33.7s) —
            // ZERO engine LFO, ZERO slow throttle rev! Sharp 20ms attack into piercing 470 Hz
            // yelp ("EEEH!"), brief breath catch, then hoarse exploding bark-shriek ("AAARGH!!")!
            5 => {
                // Burst 1: short piercing yelp-shriek (0.24s) with crisp attack & cutoff
                let yelp = 0.90 * pulse(p, 0.08, 0.11, 0.24);
                // Burst 2: explosive hoarse primate shriek-bark (0.52s) — fast 25ms slam!
                let bark = 1.00 * pulse(p, 0.29, 0.33, 0.61);
                // Burst 3: quick strained follow-up bark (0.24s)
                let tail_bark = 0.56 * pulse(p, 0.68, 0.72, 0.84);
                let lung_gate = (yelp + bark + tail_bark).min(1.0);

                let in_yelp = smooth((p - 0.07) * 35.0) * smooth((0.25 - p) * 28.0);
                let in_bark = smooth((p - 0.28) * 32.0) * smooth((0.63 - p) * 22.0);
                let bark_crack = smooth((p - 0.33) * 24.0) * smooth((0.62 - p) * 20.0);
                let in_tail = smooth((p - 0.67) * 30.0) * smooth((0.86 - p) * 22.0);

                // Pitch jumps sharply to 470 Hz on yelp, slams down into strained 390 -> 445 -> 320 Hz
                // hoarse roar-shriek on main bark (zero smooth motorcycle sweep!).
                let pitch_mul = if p < 0.27 {
                    1.13 - 0.14 * smooth((p - 0.16) * 22.0)
                } else if p < 0.65 {
                    0.96 + 0.10 * pulse(p, 0.36, 0.44, 0.54) - 0.22 * smooth((p - 0.49) * 14.0)
                } else {
                    1.08 - 0.24 * smooth((p - 0.73) * 16.0)
                };
                // Piercing tonal onset on yelp (low grit) -> FULL hoarse turbulent voice-crack on bark!
                let grit_mul =
                    (0.18 * in_yelp + 0.95 * bark_crack + 0.65 * in_tail + 0.45 * in_bark)
                        .clamp(0.15, 1.0);
                let pose = mix_pose(POSE_SCREECH, POSE_ROAR, 0.42 * in_bark);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort: (0.78 + 0.22 * in_bark).clamp(0.0, 1.0),
                    grit_mul,
                    // Light subharmonic break (avoid heavy periodic engine buzz!) — hoarse
                    // scream character comes primarily from chaotic jitter + in-tract turbulence.
                    sub2_amt: 0.24 * bark_crack,
                    sub3_mix: 0.45 * bark_crack,
                    breathiness: 0.30 * in_yelp + 0.92 * in_bark + 0.65 * in_tail,
                    pose,
                    sac_aperture: 0.55 + 0.20 * in_bark,
                    jaw: 0.80,
                    wall_rad_mix: 0.0,
                }
            }
            // v7: Deep Velvety Closed-Mouth Silverback Chest Growl targeting FMR9fXSI4sM (0:39s) —
            // ZERO 30 Hz engine LFO, ZERO bright muffler harmonics! Steady organic 148-158 Hz
            // closed-mouth throat purr radiating predominantly through fleshy neck/chest walls!
            _ => {
                // Soft breathy onset into steady, warm, living chest growl (NO throttle rev!)
                let main = 1.00 * pulse(p, 0.12, 0.24, 0.86);
                let gentle_breath = 0.08 * pulse(p, 0.34, 0.48, 0.64);
                let lung_gate = (main + gentle_breath).min(1.0);

                // Subtle organic pitch drift (~144 -> 158 -> 141 Hz — living animal, not an engine rev)
                let plateau = smooth((p - 0.16) * 9.0) * smooth((0.84 - p) * 8.0);
                let pitch_mul = 0.96 + 0.09 * pulse(p, 0.26, 0.48, 0.72)
                    - 0.07 * smooth((p - 0.68) * 6.5);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort: 0.22 * plateau,
                    grit_mul: 0.45 * plateau,
                    // Gentle warm 75 Hz (f0/2) chest purr without mechanical rattle
                    sub2_amt: 0.32,
                    sub3_mix: 0.0,
                    breathiness: 0.48,
                    pose: POSE_GROWL,
                    sac_aperture: 1.0,
                    jaw: 0.06,
                    // Closed-mouth transcutaneous flesh/chest radiation (~230 Hz 2-pole rolloff)
                    // naturally eliminates all bright car-exhaust harmonics above 400 Hz!
                    wall_rad_mix: 0.88,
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

        // Responsive abdominal/diaphragmatic pressure reservoir; rapid open-airway drain
        // between syllables ensures crisp PTP shutoff and staccato primate attacks.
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
        let q = self.folds.step(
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
        );
        let pressure = self.lungs.pressure - self.dt * q / self.lungs.compliance();
        self.lungs.commit_flow(self.dt, pressure, q);
        let y_lip = self.tract.advance(tier2, q);

        // Physical transcutaneous neck/chest-wall radiation for closed-mouth vocalizations
        // (mass-controlled tissue ~235 Hz 2-pole LP): keeps closed-mouth growls warm & dark!
        let a_wall = self.dt / (self.dt + 0.00068);
        self.wall_lp1 += a_wall * (y_lip - self.wall_lp1);
        self.wall_lp2 += a_wall * (self.wall_lp1 - self.wall_lp2);
        let y = (1.0 - g.wall_rad_mix) * y_lip + g.wall_rad_mix * (2.6 * self.wall_lp2);

        self.env_smooth += 0.0006 * (y.abs() - self.env_smooth);
        let sig = AudioSignal::new(
            (g.lung_gate * 0.65).clamp(0.0, 1.0),
            (self.env_smooth * 0.08).clamp(0.0, 1.0),
            0.0,
        );
        let az = if self.variant == 4 { -0.18 } else { 0.14 };
        (y / 18.0, sig, az)
    }
}
