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
// Tuned for warm, fleshy mammalian formants:
// - HOOT: rounded lips + large pharyngeal/oral cavity -> hollow 250-330 Hz + 600 Hz
// - BARK: half-open jaw -> punchy 280 Hz + 560 Hz chesty huff
// - ROAR: flared oral horn with rounded ape lips -> massive 258 Hz sac + 598 Hz F1 + 1550 Hz F2
// - SCREECH: tight epilarynx/pharynx + bared-teeth spread -> 469 Hz + 855 Hz + 1400 Hz
// - GROWL: nearly closed rounded lips + huge pharyngeal cavity -> warm 70-165 Hz chest rumble
const POSE_HOOT: [f64; 6] = [0.00072, 0.00175, 0.00380, 0.00520, 0.00190, 0.00038];
const POSE_BARK: [f64; 6] = [0.00068, 0.00110, 0.00245, 0.00410, 0.00360, 0.00185];
const POSE_ROAR: [f64; 6] = [0.00064, 0.00072, 0.00155, 0.00360, 0.00460, 0.00340];
const POSE_SCREECH: [f64; 6] = [0.00048, 0.00046, 0.00115, 0.00290, 0.00370, 0.00320];
const POSE_GROWL: [f64; 6] = [0.00085, 0.00210, 0.00440, 0.00560, 0.00140, 0.00022];

/// Biomechanical extension of `BodyCover` (human singing folds) for great-ape
/// vocalizations. Preserves the exact two-mass midpoint mucosal mechanics and
/// Bernoulli orifice port feeding `Tract<6>` + `SideBranch::sac`, while adding:
/// 1. Warm rounded mammalian glottal pulse (soft hollow hoots at low effort,
///    fuller closure at high effort — never a brassy sawtooth synth).
/// 2. Chaotic cycle-to-cycle mucosal & ventricular aperiodicity (Herzel 1998
///    subharmonic bifurcation + organic wet-mucosa throat-rattle at high effort)
///    bringing HNR naturally into the real mammal range (+0.5..+2.5 dB for
///    gorilla hoot-roars, -1.5..+0.5 dB for tense primate screeches).
/// 3. Reynolds-gated intra-glottal vortex turbulence (`q_turb`) that enters
///    `Tract<6>` directly (100% tract-filtered, zero high-frequency steam hiss!).
struct PrimateFolds {
    position: [f64; 2],
    velocity: [f64; 2],
    sub2_phase: f64,
    sub3_phase: f64,
    rattle_phase: f64,
    // Colored noise states for biological jitter, shimmer, chaos, and in-tract jet turbulence.
    jitter_lp: f64,
    jitter_fast: f64,
    shimmer_lp: f64,
    rattle_drift: f64,
    // 3-pole lowpass + 1-pole highpass shaping intra-glottal vortex turbulence
    // strictly inside the 180..1500 Hz glottal Strouhal band before Tract<6>.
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
            rattle_phase: 0.0,
            jitter_lp: 0.0,
            jitter_fast: 0.0,
            shimmer_lp: 0.0,
            rattle_drift: 0.0,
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
        rattle_amt: f64,
        sub3_mix: f64,
        slit_length: f64,
        effort: f64,
        breathiness: f64,
    ) -> f64 {
        let r1 = noise(&mut self.seed);
        let r2 = noise(&mut self.seed);
        let r3 = noise(&mut self.seed);
        let r4 = noise(&mut self.seed);
        let r5 = noise(&mut self.seed);

        // Slow organic vocal-fold drift (~16 Hz) + fast cycle-to-cycle chaotic
        // mucosal jitter (~140 Hz) + wet ventricular shimmer (~45 Hz).
        self.jitter_lp += (dt / (dt + 0.010)) * (r1 - self.jitter_lp);
        self.jitter_fast += (dt / (dt + 0.0011)) * (r2 - self.jitter_fast);
        self.shimmer_lp += (dt / (dt + 0.0035)) * (r3 - self.shimmer_lp);
        self.rattle_drift += (dt / (dt + 0.045)) * (r4 - self.rattle_drift);

        // Band-limited glottal vortex turbulence (~180..950 Hz) strictly inside
        // the glottis — zero >2 kHz steam hiss, 100% shaped by Tract<6> + sac!
        // Normalized for 96 kHz oversampling (3-pole 660 Hz LP reduces white RMS ~14x).
        let a_lp = dt / (dt + 0.00024);
        self.turb_lp1 += a_lp * (r5 - self.turb_lp1);
        self.turb_lp2 += a_lp * (self.turb_lp1 - self.turb_lp2);
        self.turb_lp3 += a_lp * (self.turb_lp2 - self.turb_lp3);
        self.turb_dc += (dt / (dt + 0.0014)) * (self.turb_lp3 - self.turb_dc);
        let turb = (self.turb_lp3 - self.turb_dc) * 14.0;

        // Excess subglottal effort triggers chaotic vocal-fold bifurcation.
        let pressure_norm = (lung / 2200.0).clamp(0.0, 2.8);
        let bifurcate = (grit * smooth((pressure_norm - 0.30) * 1.65) * (0.25 + 0.75 * effort))
            .clamp(0.0, 1.0);

        // Irregular wet ventricular/uvular throat-rattle (~24-36 Hz with wild
        // organic drift so it NEVER locks into a mechanical motor-brake beat).
        let rattle_hz = (28.0 + 11.0 * self.rattle_drift + 5.0 * self.jitter_lp).clamp(17.0, 44.0);
        self.rattle_phase += TAU * rattle_hz * dt;
        if self.rattle_phase >= TAU {
            self.rattle_phase -= TAU;
        }
        // Soft, rounded throat-rattle envelope (never hard square chopping!).
        let rattle_wave = 0.5 + 0.5 * (self.rattle_phase.sin() + 0.35 * (2.0 * self.rattle_phase + 0.7 * self.jitter_lp).sin()).tanh();
        let rattle_mod = 1.0 - (rattle_amt * bifurcate).clamp(0.0, 0.55) * (1.0 - rattle_wave);

        // Detuned ventricular/asymmetric-fold subharmonics (period-2 & period-3).
        let detune2 = 0.5 * (1.0 + 0.065 * self.jitter_lp + 0.09 * self.jitter_fast * bifurcate);
        let detune3 = (1.0 / 3.0) * (1.0 - 0.075 * self.jitter_lp + 0.11 * self.jitter_fast * bifurcate);
        self.sub2_phase += TAU * pitch * detune2 * dt;
        if self.sub2_phase >= TAU {
            self.sub2_phase -= TAU;
        }
        self.sub3_phase += TAU * pitch * detune3 * dt;
        if self.sub3_phase >= TAU {
            self.sub3_phase -= TAU;
        }

        // Chaotic cycle-to-cycle frequency & phase perturbation breaks sterile synth periodicity!
        let inst_pitch = (pitch
            * (1.0
                + (0.014 + 0.045 * bifurcate) * self.jitter_lp
                + (0.025 + 0.14 * bifurcate) * self.jitter_fast))
            .clamp(55.0, 720.0);
        let omega = TAU * inst_pitch;
        let stress = omega * omega;

        // Soft sinusoidal vocal-fold drive during gentle hoots; richer chaotic
        // asymmetric fold collision + subharmonics only when effort & grit rise.
        let phase_jit = phase + (0.12 + 0.75 * bifurcate) * self.jitter_fast;
        let base_wave =
            phase_jit.sin() + (0.04 + 0.14 * effort * bifurcate) * (2.0 * phase_jit - 0.3).sin();
        let sub_wave = (1.0 - sub3_mix) * self.sub2_phase.sin()
            + sub3_mix * (0.60 * self.sub3_phase.sin() + 0.40 * self.sub2_phase.sin());
        let shimmer = (1.0 + (0.08 + 0.42 * bifurcate) * self.shimmer_lp).clamp(0.28, 1.75);
        let amp = (0.00058 + 0.00030 * effort) * shimmer * rattle_mod;
        let drive = amp * ((1.0 - 0.48 * bifurcate) * base_wave + 0.56 * bifurcate * sub_wave);

        let coupling = 0.24 * stress;
        // Gentle mucosal collision (1.16) keeps harmonic rolloff warm & mammalian.
        let adduct = if self.position[0] < 0.0 {
            1.08 + 0.12 * effort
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

        // Softer resting adduction on hoots (higher open quotient -> pure hollow hoot),
        // slightly tighter on roar climax, plus small permanent posterior chink for breath.
        let rest_close = -0.00004 + 0.00009 * effort;
        let x = self.position[0] + 0.22 * self.position[1] - rest_close;
        let gap = 0.5 * (x + (x * x + 3.6e-10).sqrt());
        // Posterior glottal chink permits natural turbulent breath flow into the tract.
        let chink = (0.00005 + 0.00011 * breathiness + 0.00009 * bifurcate) * smooth(pressure_norm * 3.0);
        let area = slit_length * (gap + chink);

        let q_mucosal = orifice(
            lung - load.free_pressure,
            load.impedance + 8.0 / area.max(1e-9),
            0.9 / (area.max(1e-9) * area.max(1e-9)),
        );

        // Reynolds-gated intra-glottal turbulent flow fluctuation (strictly entering
        // Tract<6>!). Scaled by instantaneous flow so turbulence is organically
        // locked to glottal pulses + lung effort, giving living beast HNR (~0..+2 dB)
        // with ZERO unshaped broadband hiss.
        let jet_scale = (0.34 * breathiness + 1.18 * bifurcate) * rattle_mod;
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
    rattle_amt: f64,
    sub3_mix: f64,
    breathiness: f64,
    pose: [f64; 6],
    sac_aperture: f64,
    jaw: f64,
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
    tick: usize,
    pitch: f64,
    env_smooth: f64,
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
        // Realistic fleshy wet mucosal wall absorption keeps >1.8 kHz cleanly <2%.
        let wall_fraction = match variant {
            5 => 0.34, // Outdoor primate screech (raw, zero digital harshness)
            6 => 0.52, // Closed-mouth deep silverback purr-growl (FMR9fXSI4sM 0:39s)
            4 => 0.46, // Massive obsidian caldera titan
            _ => 0.42, // Warm wet gorilla vocal tract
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
            tick: 0,
            pitch: base_pitch,
            env_smooth: 0.0,
        }
    }

    fn gesture(&self, p: f64) -> Gesture {
        match self.variant {
            // v1: Faithful VLUheDzteo0 — quiet hollow rapid pant-hoots (14 dB softer!)
            // escalating into a fierce, wet, rattling guttural ape roar climax!
            // v2: Deep Giant Silverback — same phrasing, scaled down to a massive 240 kg male.
            0 | 1 => {
                // Soft breathy pant-hoots matching VLUheDzteo0's rapid organic cadence
                let h1 = 0.16 * pulse(p, 0.04, 0.075, 0.12);
                let h2 = 0.21 * pulse(p, 0.15, 0.185, 0.23);
                let h3 = 0.26 * pulse(p, 0.26, 0.295, 0.34);
                let h4 = 0.35 * pulse(p, 0.36, 0.395, 0.44);
                let h5 = 0.54 * pulse(p, 0.45, 0.495, 0.55);
                // Massive explosive climax roar (~0.95s) with organic swelling sub-peaks
                let c_main = 1.00 * pulse(p, 0.54, 0.66, 0.89);
                let c_swell = 0.18 * pulse(p, 0.61, 0.72, 0.83);
                // Continuous soft panting floor between hoots so it breathes like an animal
                let breath_floor = 0.055 * smooth((p - 0.03) * 14.0) * smooth((0.92 - p) * 10.0);
                let lung_gate = (h1 + h2 + h3 + h4 + h5 + c_main + c_swell + breath_floor).min(1.0);

                let trans = smooth((p - 0.43) * 11.0) * smooth((0.60 - p) * 10.0);
                let climax = smooth((p - 0.53) * 12.0) * smooth((0.91 - p) * 9.0);
                let tail_drop = smooth((p - 0.73) * 7.0);

                // Pitch gently scoops up on each soft hoot, kicks up briefly at roar burst,
                // then drops naturally into deep guttural roar climax.
                let hoot_scoop = 0.05 * (h1 + h2 + h3 + h4) * 3.0;
                let burst_kick = 0.07 * pulse(p, 0.52, 0.57, 0.63);
                let pitch_mul = 1.03 + hoot_scoop + burst_kick - 0.06 * trans - 0.11 * climax - 0.29 * tail_drop;
                let effort = (0.08 + 0.38 * trans + 0.92 * climax).clamp(0.0, 1.0);
                let grit_mul = 0.10 + 0.62 * trans + 1.00 * climax;
                let rattle_amt = 0.06 + 0.34 * trans + 0.48 * climax;
                let sub3_mix = 0.24 * climax;
                let breathiness = 0.62 * (1.0 - 0.35 * climax) + 0.35 * trans;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.55 * trans, climax);
                let sac_aperture = (1.00 - 0.08 * climax).clamp(0.85, 1.0);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture,
                    jaw: 0.15 + 0.30 * trans + 0.78 * climax,
                }
            }
            // v3: Aggressive Gritty Bark-Roar — short snarling huffs snapping straight
            // into a ferocious, ragged, high-drive silverback threat bark-roar.
            2 => {
                let b1 = 0.44 * pulse(p, 0.05, 0.09, 0.17);
                let b2 = 0.68 * pulse(p, 0.18, 0.23, 0.31);
                let r1 = 1.00 * pulse(p, 0.31, 0.45, 0.73);
                let b3 = 0.62 * pulse(p, 0.72, 0.78, 0.90);
                let breath_floor = 0.06 * smooth((p - 0.04) * 12.0) * smooth((0.91 - p) * 10.0);
                let lung_gate = (b1 + b2 + r1 + b3 + breath_floor).min(1.0);

                let roar = smooth((p - 0.29) * 13.0) * smooth((0.88 - p) * 8.0);
                let pitch_mul = 1.02
                    + 0.07 * pulse(p, 0.32, 0.40, 0.52)
                    - 0.22 * smooth((p - 0.52) * 5.5)
                    - 0.14 * smooth((p - 0.76) * 8.0);
                let effort = (0.35 + 0.65 * roar).clamp(0.0, 1.0);
                let grit_mul = 0.55 + 0.55 * roar;
                let rattle_amt = 0.24 + 0.32 * roar;
                let sub3_mix = 0.36 * roar;
                let breathiness = 0.35 + 0.25 * roar;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.55 * (1.0 - roar), roar);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture: 0.92,
                    jaw: 0.35 + 0.60 * roar,
                }
            }
            // v4: Rhythmic Accelerating Pant-Hoots -> Roar — classic wild mountain gorilla
            // hollow accelerating "hoo-hoo-hoo-hup-RROOOAAH!"
            3 => {
                let h1 = 0.26 * pulse(p, 0.03, 0.07, 0.12);
                let h2 = 0.32 * pulse(p, 0.14, 0.18, 0.23);
                let h3 = 0.40 * pulse(p, 0.25, 0.28, 0.33);
                let h4 = 0.50 * pulse(p, 0.34, 0.37, 0.41);
                let h5 = 0.64 * pulse(p, 0.42, 0.45, 0.49);
                let h6 = 0.78 * pulse(p, 0.49, 0.52, 0.56);
                let climax = 1.00 * pulse(p, 0.55, 0.69, 0.92);
                let breath_floor = 0.06 * smooth((p - 0.02) * 14.0) * smooth((0.93 - p) * 10.0);
                let lung_gate = (h1 + h2 + h3 + h4 + h5 + h6 + climax + breath_floor).min(1.0);

                let open = smooth((p - 0.53) * 12.0);
                let build = smooth((p - 0.25) * 4.5);
                let pitch_mul = 0.92
                    + 0.14 * build
                    - 0.06 * open
                    - 0.28 * smooth((p - 0.73) * 6.5);
                let effort = (0.14 + 0.26 * build + 0.65 * open).clamp(0.0, 1.0);
                let grit_mul = 0.10 + 0.28 * build + 0.72 * open;
                let rattle_amt = 0.05 + 0.44 * open;
                let sub3_mix = 0.22 * open;
                let breathiness = 0.45 * (1.0 - 0.35 * open);
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.35 * build * (1.0 - open), open);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture: 1.0 - 0.12 * open,
                    jaw: 0.14 + 0.80 * open,
                }
            }
            // v5: Obsidian Caldera Titan — slow, gargantuan deep-chest primate bellow
            // with heavy rattling sub-200 Hz throat core for the volcanic obsidian hero.
            4 => {
                let h1 = 0.34 * pulse(p, 0.04, 0.12, 0.23);
                let h2 = 0.58 * pulse(p, 0.23, 0.32, 0.43);
                let climax = 1.00 * pulse(p, 0.41, 0.60, 0.93);
                let breath_floor = 0.07 * smooth((p - 0.03) * 10.0) * smooth((0.95 - p) * 8.0);
                let lung_gate = (h1 + h2 + climax + breath_floor).min(1.0);

                let open = smooth((p - 0.40) * 8.0);
                let pitch_mul = 1.06
                    - 0.10 * smooth((p - 0.34) * 5.0)
                    - 0.27 * smooth((p - 0.66) * 5.0);
                let effort = (0.28 + 0.72 * open).clamp(0.0, 1.0);
                let grit_mul = 0.32 + 0.75 * open;
                let rattle_amt = 0.18 + 0.36 * open;
                let sub3_mix = 0.20 * open;
                let breathiness = 0.38;
                let pose = mix3_pose(POSE_HOOT, POSE_BARK, POSE_ROAR, 0.40 * (1.0 - open), open);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture: 0.98,
                    jaw: 0.24 + 0.72 * open,
                }
            }
            // v6: Screech-Roar targeting LEYTXYRxYZc — two raw, chaotic high-effort
            // outdoor primate screams (HNR ~ -1 dB, piercing 460 Hz onset tearing into
            // ferocious chaotic 370 Hz / period-3 155 Hz roar-screech!).
            5 => {
                let s1 = 0.92 * pulse(p, 0.05, 0.12, 0.43);
                let s2 = 1.00 * pulse(p, 0.49, 0.62, 0.91);
                let breath_floor = 0.04 * smooth((p - 0.04) * 14.0) * smooth((0.92 - p) * 12.0);
                let lung_gate = (s1 + s2 + breath_floor).min(1.0);

                let b1_rip = smooth((p - 0.11) * 18.0) * smooth((0.43 - p) * 12.0);
                let b2_shriek = smooth((p - 0.49) * 20.0) * smooth((0.58 - p) * 16.0);
                let b2_rip = smooth((p - 0.56) * 16.0) * smooth((0.91 - p) * 10.0);

                let pitch_mul = if p < 0.46 {
                    1.05 - 0.16 * smooth((p - 0.09) * 14.0) + 0.13 * smooth((p - 0.27) * 11.0)
                        - 0.28 * smooth((p - 0.35) * 12.0)
                } else {
                    1.14 - 0.22 * smooth((p - 0.55) * 16.0) + 0.14 * smooth((p - 0.70) * 10.0)
                        - 0.30 * smooth((p - 0.81) * 10.0)
                };
                let effort = (0.76 + 0.24 * (b1_rip + b2_rip).min(1.0)).clamp(0.0, 1.0);
                // Brief piercing tonal attack on burst 2 (like LEYTXYRxYZc 31.8s), then FULL chaotic rip!
                let grit_mul = (0.68 + 0.42 * b1_rip + 0.50 * b2_rip - 0.48 * b2_shriek).clamp(0.20, 1.0);
                let rattle_amt = 0.18 + 0.28 * (b1_rip + b2_rip).min(1.0);
                let sub3_mix = (0.55 * b1_rip + 0.85 * b2_rip).clamp(0.0, 0.92);
                let breathiness = 0.52 + 0.30 * (b1_rip + b2_rip).min(1.0);
                let pose = mix_pose(POSE_SCREECH, POSE_ROAR, 0.32 * b2_rip);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture: 0.62 + 0.22 * b2_rip,
                    jaw: 0.74 + 0.22 * b2_rip,
                }
            }
            // v7: Low Silverback Chest Growl / Rumble targeting FMR9fXSI4sM (0:39s) —
            // deep relaxed 140-165 Hz closed-mouth vocal rumble with 70 Hz (f0/2) chest purr!
            _ => {
                // Soft initial breath/huff, then long warm swelling 1.45s low growl + soft tail
                let intro = 0.36 * pulse(p, 0.06, 0.14, 0.24);
                let main_growl = 1.00 * pulse(p, 0.22, 0.54, 0.88);
                let swell2 = 0.14 * pulse(p, 0.42, 0.58, 0.76);
                let breath_floor = 0.05 * smooth((p - 0.05) * 12.0) * smooth((0.91 - p) * 10.0);
                let lung_gate = (intro + main_growl + swell2 + breath_floor).min(1.0);

                // Mirrors FMR9fXSI4sM 39.4-40.7s: gentle arch 141 -> 165 -> 136 Hz
                let arch = pulse(p, 0.24, 0.55, 0.86);
                let pitch_mul = 0.93 + 0.18 * arch - 0.08 * smooth((p - 0.74) * 7.0);
                let effort = (0.18 + 0.34 * arch).clamp(0.0, 1.0);
                // Warm period-2 (70 Hz) chest purr + gentle mucosal rumble, zero harsh screaming
                let grit_mul = 0.48 + 0.42 * arch;
                let rattle_amt = 0.22 + 0.24 * arch;
                let sub3_mix = 0.05;
                let breathiness = 0.32 + 0.16 * (1.0 - arch);
                let pose = mix_pose(POSE_GROWL, POSE_HOOT, 0.22 * arch);
                Gesture {
                    lung_gate,
                    pitch_mul,
                    effort,
                    grit_mul,
                    rattle_amt,
                    sub3_mix,
                    breathiness,
                    pose,
                    sac_aperture: 1.0,
                    jaw: 0.08 + 0.12 * arch,
                }
            }
        }
    }

    pub fn step(&mut self, progress: f64) -> (f64, AudioSignal, f64) {
        let g = self.gesture(progress);
        self.tick += 1;
        let tremor_hz = if self.variant == 5 { 9.6 } else { 7.2 };
        self.vibrato += TAU * tremor_hz * self.dt;
        if self.vibrato >= TAU {
            self.vibrato -= TAU;
        }
        if self.tick & 15 == 1 {
            self.tract.pose(g.pose, g.jaw, g.sac_aperture);
            self.pitch = (self.base_pitch * g.pitch_mul).clamp(65.0, 620.0);
        }
        let pitch = self.pitch * (1.0 + 0.015 * self.vibrato.sin() * g.lung_gate);
        self.phase += TAU * pitch * self.dt;
        if self.phase >= TAU {
            self.phase -= TAU;
        }

        // Responsive abdominal/diaphragmatic pressure reservoir.
        self.lungs
            .step(self.dt, AMBIENT + self.drive * g.lung_gate, 2.4e-5, 0.0);
        let (load, tier2) = self.tract.load();
        let lung_gauge = (self.lungs.pressure - AMBIENT).max(0.0);
        let q = self.folds.step(
            self.dt,
            pitch,
            self.phase,
            lung_gauge,
            load,
            (self.grit * g.grit_mul).clamp(0.0, 1.0),
            g.rattle_amt,
            g.sub3_mix,
            self.slit_length,
            g.effort,
            g.breathiness,
        );
        let pressure = self.lungs.pressure - self.dt * q / self.lungs.compliance();
        self.lungs.commit_flow(self.dt, pressure, q);
        let y = self.tract.advance(tier2, q);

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
