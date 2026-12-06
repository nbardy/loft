//! Silverback roar from respiratory effort to three radiating surfaces.
//!
//! Lungs -> trachea duct -> asymmetric two-mass true folds -> ventricle
//! (compliant node, paired soft-walled air sacs on its ventricular openings)
//! -> adducted ventricular folds -> supraglottal duct -> lips. The far field
//! at 1 m is the sum of three monopoles: lip volume acceleration, chest wall
//! driven by alveolar pressure, and the sac wall driven by sac pressure.
//!
//! Roughness is not imposed. It comes from the nonlinear source: unequal
//! left/right fold tension (Steinecke & Herzel 1995 subharmonics and chaos),
//! ventricular folds fluttering below f0 with episodic f0/2 entrainment
//! (the Bailly et al. 2010 period-doubling mechanism),
//! mucus bridges that rupture at a random gap on every closure, sac-source
//! coupling at the sac Helmholtz frequency, and laryngeal muscle tremor.
//! Turbulence is a Reynolds-gated dipole in series with the tract input, so
//! the tract filters it. Nothing is added to the radiated signal directly.

use std::f64::consts::PI;

use crate::{
    noise,
    primitives::{
        chamber::{AIR_DENSITY, AMBIENT, GAMMA},
        junction::Load,
        waveguide::SOUND_SPEED,
    },
    smooth,
    tier2::PoseIr,
};

const RHO: f64 = AIR_DENSITY;
const RHO_C: f64 = AIR_DENSITY * SOUND_SPEED;
const MU: f64 = 1.85e-5;
const LISTENER_M: f64 = 1.0;

/// Kelly–Lochbaum duct with one-sample sections.
struct Duct {
    /// Right-going wave that arrives at the right end of section i next step.
    right: Vec<f64>,
    /// Left-going wave that arrives at the left end of section i next step.
    left: Vec<f64>,
    area: Vec<f64>,
    reflection: Vec<f64>,
    loss: Vec<f64>,
    /// Posed areas and reflections are approached linearly over `ramp`
    /// steps: a stepped reflection would radiate as an impulse through dU/dt.
    target: Vec<f64>,
    slope: Vec<f64>,
    reflection_slope: Vec<f64>,
    ramp: usize,
}

impl Duct {
    fn new(rate: f64, length: f64) -> Self {
        let n = (length * rate / SOUND_SPEED).round().max(2.0) as usize;
        Self {
            right: vec![0.0; n],
            left: vec![0.0; n],
            area: vec![1e-4; n],
            reflection: vec![0.0; n],
            loss: vec![1.0; n],
            target: vec![1e-4; n],
            slope: vec![0.0; n],
            reflection_slope: vec![0.0; n],
            ramp: 0,
        }
    }

    fn len(&self) -> usize {
        self.area.len()
    }

    fn set_area(&mut self, i: usize, area: f64) {
        self.target[i] = area;
    }

    /// Wall and boundary-layer loss scale with perimeter/area, so narrow
    /// sections lose more per traversal than wide ones. `ramp` = 0 jumps.
    fn commit_areas(&mut self, loss_at_15cm2: f64, ramp: usize) {
        let n = self.len();
        for i in 0..n {
            self.loss[i] = 1.0 - loss_at_15cm2 * (0.0015 / self.target[i]).sqrt();
            let to = if i + 1 < n {
                let (a, b) = (self.target[i], self.target[i + 1]);
                (a - b) / (a + b)
            } else {
                0.0
            };
            if ramp == 0 {
                self.area[i] = self.target[i];
                self.reflection[i] = to;
            } else {
                self.slope[i] = (self.target[i] - self.area[i]) / ramp as f64;
                self.reflection_slope[i] = (to - self.reflection[i]) / ramp as f64;
            }
        }
        self.ramp = ramp;
    }

    #[inline]
    fn arriving_left(&self) -> f64 {
        self.left[0] * self.loss[0]
    }

    #[inline]
    fn arriving_right(&self) -> f64 {
        let n = self.len() - 1;
        self.right[n] * self.loss[n]
    }

    fn impedance(&self, i: usize) -> f64 {
        RHO_C / self.area[i]
    }

    /// Commit one step given the waves the two boundaries send inward.
    #[inline]
    fn advance(&mut self, enter_left: f64, enter_right: f64) {
        let n = self.len();
        if self.ramp > 0 {
            self.ramp -= 1;
            for (a, d) in self.area.iter_mut().zip(&self.slope) {
                *a += d;
            }
            for (r, d) in self.reflection.iter_mut().zip(&self.reflection_slope) {
                *r += d;
            }
        }
        let mut carry = enter_left;
        for i in 0..n - 1 {
            let a = self.right[i] * self.loss[i];
            let b = self.left[i + 1] * self.loss[i + 1];
            let r = self.reflection[i];
            self.right[i] = carry;
            self.left[i] = r * a + (1.0 - r) * b;
            carry = (1.0 + r) * a - r * b;
        }
        self.right[n - 1] = carry;
        self.left[n - 1] = enter_right;
    }
}

/// Flanagan's parallel R–L piston radiation load, bilinear at the step rate.
/// Pressure reflection is -1 at DC and 0.18 at high ka.
#[derive(Default)]
struct Lips {
    b0: f64,
    b1: f64,
    a1: f64,
    x1: f64,
    y1: f64,
    /// Coefficient increments per step while ramping to a new aperture.
    slope: [f64; 3],
    ramp: usize,
}

impl Lips {
    fn set_area(&mut self, rate: f64, area: f64, ramp: usize) {
        let now = [self.b0, self.b1, self.a1];
        self.solve(rate, area);
        if ramp > 0 {
            let to = [self.b0, self.b1, self.a1];
            self.slope = std::array::from_fn(|i| (to[i] - now[i]) / ramp as f64);
            [self.b0, self.b1, self.a1] = now;
        }
        self.ramp = ramp;
    }

    fn solve(&mut self, rate: f64, area: f64) {
        let radius = (area / PI).sqrt();
        // L_r / Z0 = 8a / (3 pi c); R_r = 128 Z0 / (9 pi^2).
        let tau = 8.0 * radius / (3.0 * PI * SOUND_SPEED);
        let r = 128.0 / (9.0 * PI * PI);
        let k = 2.0 * rate * tau;
        let d0 = (r + 1.0) * k + r;
        self.b0 = ((r - 1.0) * k - r) / d0;
        self.b1 = -((r - 1.0) * k + r) / d0;
        self.a1 = (r - (r + 1.0) * k) / d0;
    }

    #[inline]
    fn reflect(&mut self, incident: f64) -> f64 {
        if self.ramp > 0 {
            self.ramp -= 1;
            self.b0 += self.slope[0];
            self.b1 += self.slope[1];
            self.a1 += self.slope[2];
        }
        let y = self.b0 * incident + self.b1 * self.x1 - self.a1 * self.y1;
        self.x1 = incident;
        self.y1 = y;
        y
    }
}

/// One medial-surface mass of a fold.
#[derive(Clone, Copy, Default)]
struct Mass {
    x: f64,
    v: f64,
}

/// Per-side constants at unit tension, gorilla masses (pair values halved).
/// Stiffness keeps Ishizaka–Flanagan's frequency ratios scaled to a 102 Hz
/// lower mass: the upper mass is loosely sprung (72 Hz) and dominated by the
/// shear coupling (127 Hz re m2), which gives the mucosal-wave phase lag.
const M1: f64 = 0.80e-3;
const M2: f64 = 0.225e-3;
const K1: f64 = 328.6;
const K2: f64 = 46.0;
const KC: f64 = 143.0;
const L_G: f64 = 0.032;
const D1: f64 = 0.006;
const D2: f64 = 0.0025;
/// Ventricular fold, per side.
const M3: f64 = 1.6e-3;
const K3: f64 = 198.1;
const D3: f64 = 0.008;

/// Mass-spring-damper wall with area A radiating its volume acceleration.
struct Wall {
    mass: f64,
    stiffness: f64,
    damping: f64,
    area: f64,
    x: f64,
    v: f64,
}

impl Wall {
    fn new(area: f64, surface_density: f64, hz: f64, zeta: f64) -> Self {
        let mass = area * surface_density;
        let stiffness = mass * (2.0 * PI * hz).powi(2);
        Self {
            mass,
            stiffness,
            damping: 2.0 * zeta * (stiffness * mass).sqrt(),
            area,
            x: 0.0,
            v: 0.0,
        }
    }

    /// Symplectic step under an acoustic pressure; returns volume acceleration.
    #[inline]
    fn step(&mut self, dt: f64, pressure: f64) -> f64 {
        let a = (self.area * pressure - self.stiffness * self.x - self.damping * self.v) / self.mass;
        self.v += dt * a;
        self.x += dt * self.v;
        self.area * a
    }
}

/// Paired lateral sacs lumped as one Helmholtz resonator whose compliant
/// outer wall is a mass-spring membrane (it bulges and radiates).
struct Sacs {
    pressure: f64,
    neck_flow: f64,
    volume: f64,
    inertance: f64,
    resistance: f64,
    wall: Wall,
}

impl Sacs {
    fn new(volume: f64) -> Self {
        // Neck: two ventricular openings, 37.5 mm diameter (11 cm^2 each),
        // 15 mm long, end corrected to 46.9 mm (anatomy table). Rigid f_H =
        // c/2pi sqrt(A/(V L)) is 380 Hz at 1 L and 285 Hz at 1.75 L per
        // sac; the soft wall lowers it.
        let neck = 2.0 * 0.0011045;
        let length = 0.046875;
        let inertance = RHO * length / neck;
        // Mucosal neck loss for Q ~ 4 at the rigid Helmholtz frequency.
        let f_h = SOUND_SPEED / (2.0 * PI) * (neck / (volume * length)).sqrt();
        Self {
            pressure: 0.0,
            neck_flow: 0.0,
            volume,
            inertance,
            resistance: 2.0 * PI * f_h * inertance / 4.0,
            // Thin stretched skin over the inflated sacs (3 kg/m^2): two
            // ellipsoid caps of ~110 cm^2 ringing at the 265 Hz air-sac peak
            // measured in silverback chest beats. That peak has Q ~ 13 for a
            // tap; while roaring, jet loss in the 11 cm^2 necks lowers it to
            // Q ~ 4.
            wall: Wall::new(0.022, 3.0, 265.0, 0.12),
        }
    }

    fn compliance(&self) -> f64 {
        self.volume / (GAMMA * AMBIENT)
    }

    /// Backward-Euler affine port seen from the ventricle.
    #[inline]
    fn load(&self, dt: f64) -> Load {
        let l = self.inertance / dt;
        Load {
            free_pressure: self.pressure - l * self.neck_flow,
            impedance: l + self.resistance + dt / self.compliance(),
        }
    }

    /// Advance the neck flow, then the wall; returns wall volume acceleration.
    #[inline]
    fn advance(&mut self, dt: f64, neck_flow: f64) -> f64 {
        self.neck_flow = neck_flow;
        let radiated = self.wall.step(dt, self.pressure);
        // Volume taken by the bulging wall leaves the gas compliance.
        self.pressure += dt / self.compliance() * (neck_flow - self.wall.area * self.wall.v);
        radiated
    }
}

/// Supraglottal load: the geometric duct, or a baked 3D receiver pose IR.
enum Supraglottal {
    Duct {
        duct: Duct,
        lips: Lips,
        lip_flow: f64,
        /// One-pole commuted loss on the wave entering the duct, and its rate.
        loss: f64,
        loss_rate: f64,
    },
    Baked(PoseIr),
}

/// Slowly varying motor commands, refreshed every 16 microsteps.
#[derive(Clone, Copy, Default)]
struct Command {
    lung_pa: f64,
    tension: [f64; 2],
    rest_gap: f64,
    false_gap: f64,
    false_tension: f64,
}

impl Command {
    fn lerp(self, to: Self, t: f64) -> Self {
        let m = |a: f64, b: f64| a + t * (b - a);
        Self {
            lung_pa: m(self.lung_pa, to.lung_pa),
            tension: [m(self.tension[0], to.tension[0]), m(self.tension[1], to.tension[1])],
            rest_gap: m(self.rest_gap, to.rest_gap),
            false_gap: m(self.false_gap, to.false_gap),
            false_tension: m(self.false_tension, to.false_tension),
        }
    }
}

/// Motor plan refresh interval. Commands ramp linearly between refreshes so
/// the drive has no staircase at rate / PLAN_STEPS.
const PLAN_STEPS: usize = 16;

pub struct Silverback {
    dt: f64,
    rate: f64,
    tick: usize,
    trachea: Duct,
    supra: Supraglottal,
    folds: [[Mass; 2]; 2],
    false_fold: Mass,
    ventricle: f64,
    ventricle_compliance: f64,
    sacs: Sacs,
    chest: Wall,
    flow: [f64; 2],
    bridge: Option<Bridge>,
    command: Command,
    target: Command,
    peak_pa: f64,
    sac_volume: f64,
    /// Two-pole states of three unit-variance tremor processes.
    tremor: [[f64; 2]; 3],
    tremor_rate: f64,
    seed: u32,
    jet: [f64; 2],
    alveolar: f64,
    alveolar_rate: f64,
}

/// A mucus strand across the upper fold edges: rupture stretch, and the
/// narrowest open width seen while the edges touched (its rest length).
#[derive(Clone, Copy)]
struct Bridge {
    limit: f64,
    anchor: f64,
}

/// Fraction of the slit length in contact for the zipper closure below.
#[inline]
fn contact_fraction(gap: f64, spread: f64) -> f64 {
    ((0.5 * spread - gap) / spread).clamp(0.0, 1.0)
}

/// Mean open width of a slit whose two ends close `spread` metres out of
/// phase (zipper closure). C1 in the mean gap, so flow never kinks at contact.
#[inline]
fn zipper(gap: f64, spread: f64) -> f64 {
    let h = 0.5 * spread;
    if gap >= h {
        gap
    } else if gap <= -h {
        0.0
    } else {
        (gap + h) * (gap + h) / (2.0 * spread)
    }
}

/// Front-to-back closure phase spread of the 32 mm true folds and of the
/// ventricular folds, as a gap difference between the two ends.
const TRUE_SPREAD: f64 = 0.0008;
const FALSE_SPREAD: f64 = 0.0006;
/// Cubic ligament stiffening. Ishizaka–Flanagan's 1e6 m^-2 is for ~0.3 mm
/// human excursions; scaled by (0.3/1.5)^2 for 1.5 mm silverback excursions.
const STIFFENING: f64 = 4.0e4;
/// The tract-loaded, shear-coupled fold pair vibrates near 165 Hz at unit
/// tension (measured on this model's own glottal-area trace), so the motor
/// plan sets tension = pitch / 165 Hz. Slacker folds (above ~185 Hz here)
/// fall into a second attractor: slow, sub-bass ventricular flutter.
const UNIT_TENSION_HZ: f64 = 165.0;
/// Slack right fold (Steinecke–Herzel left/right tension ratio).
const RIGHT_TENSION: f64 = 0.68;
/// Share of the static blow-out L D1 P / k1 cancelled by adductor drive.
const ADDUCTION: f64 = 0.55;
/// Ventricular half-gap at full pressed effort, metres.
const FALSE_GAP_PRESSED: f64 = 0.0004;
/// Extra half-gap of the true folds once the posterior cricoarytenoids pull
/// them toward the respiratory position at the end of the roar, metres.
const ABDUCTED: f64 = 0.002;

/// Turbulence starts near Re = 1800 at the ventricular slit.
const CRITICAL_RE: f64 = 1800.0;
/// Fraction of jet dynamic pressure radiated as dipole pressure.
const DIPOLE_FRACTION: f64 = 0.06;
/// Mucus strand stiffness per unit open width (N/m) and its largest
/// rupture stretch; each strand draws its stretch from 0.2-1.0 of this.
const ADHESION: f64 = 90.0;
const BRIDGE_MAX_GAP: f64 = 0.00035;

pub struct Sample {
    /// Far-field pressure at 1 m, pascals.
    pub pressure: f64,
    pub sac_activity: f64,
    pub mouth_activity: f64,
}

impl Silverback {
    /// `peak_pa` is peak lung overpressure; `sac_volume` is the paired sac
    /// volume at full threat-display inflation, m^3.
    pub fn new(rate: u32, peak_pa: f64, sac_volume: f64, baked: Option<PoseIr>) -> Self {
        let hz = f64::from(rate);
        let mut trachea = Duct::new(hz, 0.135);
        for i in 0..trachea.len() {
            trachea.set_area(i, 0.0010179);
        }
        trachea.commit_areas(0.0010, 0);
        // Bronchial resistance (2 Zt) charging 4 L of alveolar gas: the
        // pleural surface sees tracheal sound through a ~7 Hz low-pass.
        let bronchi = 2.0 * trachea.impedance(trachea.len() - 1);
        let lung_compliance = 0.004 / (GAMMA * AMBIENT);
        let alveolar_rate = 1.0 - (-1.0 / (hz * bronchi * lung_compliance)).exp();
        let supra = match baked {
            Some(ir) => Supraglottal::Baked(ir),
            None => Supraglottal::Duct {
                duct: Duct::new(hz, 0.195),
                lips: Lips::default(),
                lip_flow: 0.0,
                loss: 0.0,
                loss_rate: 1.0,
            },
        };
        let mut s = Self {
            alveolar_rate,
            dt: 1.0 / hz,
            rate: hz,
            tick: 0,
            trachea,
            supra,
            folds: [[Mass::default(); 2]; 2],
            false_fold: Mass::default(),
            ventricle: 0.0,
            // 10 mL laryngeal ventricle.
            ventricle_compliance: 1.0e-5 / (GAMMA * AMBIENT),
            sacs: Sacs::new(0.5 * sac_volume),
            // Coherently moving sternal plate, 0.06 m^2 under ~5 cm of
            // pectoral muscle and rib (50 kg/m^2), at the measured 375 Hz
            // (Q 3.2) thoracic resonance of silverback chest beats.
            chest: Wall::new(0.06, 50.0, 375.0, 0.16),
            flow: [0.0; 2],
            bridge: None,
            command: Command::default(),
            target: Command::default(),
            peak_pa,
            sac_volume,
            tremor: [[0.0; 2]; 3],
            // Physiological tremor bandwidth ~6 Hz.
            tremor_rate: 2.0 * PI * 6.0 / hz,
            seed: 0x5ca1_ab1e,
            jet: [0.0; 2],
            alveolar: 0.0,
        };
        s.pose(0.0, 0.3, 0);
        s
    }

    /// Supraglottal area function from the anatomy table: epilarynx 30 mm,
    /// pharynx 67.5 mm, oral cavity 67.5 mm, lip horn 30 mm.
    fn pose(&mut self, gape: f64, branch: f64, ramp: usize) {
        match &mut self.supra {
            Supraglottal::Duct {
                duct,
                lips,
                loss_rate,
                ..
            } => {
                let n = duct.len();
                let total = 0.195;
                let ellipse = |rx: f64, ry: f64| PI * rx * ry;
                let segment = |s: f64| -> f64 {
                    if s < 0.030 {
                        PI * 0.015 * 0.015
                    } else if s < 0.0975 {
                        let r = 0.021 + 0.005 * gape;
                        PI * r * r
                    } else if s < 0.165 {
                        ellipse(0.024 + 0.018 * gape, 0.010 + 0.026 * gape)
                    } else {
                        ellipse(0.020 + 0.032 * gape, 0.008 + 0.036 * gape)
                    }
                };
                for i in 0..n {
                    let s = (i as f64 + 0.5) * total / n as f64;
                    // Soft tissue joins segments over ~8 mm.
                    let area = 0.25 * (segment(s - 0.004) + 2.0 * segment(s) + segment(s + 0.004));
                    duct.set_area(i, area);
                }
                duct.commit_areas(0.0013, ramp);
                lips.set_area(self.rate, duct.target[n - 1], ramp);
                // Above the first cross-mode cut-on of the widest section,
                // 1.84 c / (2 pi r), the plane-wave duct no longer holds the
                // energy coherently: it spreads into lossy transverse modes.
                // That loss is commuted to one pole on the wave entering the
                // duct, so every path (direct and reflected) passes it once
                // per traversal of the tract.
                let widest = duct.target.iter().copied().fold(0.0, f64::max);
                let cut_on = 1.84 * SOUND_SPEED / (2.0 * PI * (widest / PI).sqrt());
                let w = 2.0 * PI * cut_on / self.rate;
                *loss_rate = w / (1.0 + w);
            }
            Supraglottal::Baked(ir) => ir.pose(gape, branch),
        }
    }

    /// Respiratory and laryngeal motor plan of one roar, `age` in seconds.
    fn plan(&mut self, age: f64) {
        // Diaphragm and abdominal drive: a barked onset, a swell to full
        // effort, a long sustain, a decay with a second abdominal push, all
        // within a 2.1 s arc.
        let onset = smooth(age / 0.16);
        let swell = smooth((age - 0.10) / 0.55);
        let decay = smooth((age - 1.30) / 0.85);
        let push = smooth((age - 1.78) / 0.12) * (1.0 - smooth((age - 1.92) / 0.24));
        let effort = onset * (0.55 + 0.45 * swell) * (1.0 - 0.62 * decay + 0.30 * push);
        // The roar ends larynx first: the folds abduct 30 ms before the
        // expiratory drive falls. Subtle: if pressure falls with the folds
        // still near phonatory adduction (or the larynx opens later), the
        // slack 55 Hz folds leave the chaotic regime for a clean,
        // non-colliding limit cycle that rings ~10 cycles 8 dB above the
        // body's sub band (a radiated thump). Abduction lifts the phonation
        // threshold pressure above the falling drive and stops it at once.
        let open = smooth((age - 2.01) / 0.10);
        let drive = effort * (1.0 - smooth((age - 2.04) / 0.22));
        let posture = effort * (1.0 - open);

        // Cricothyroid tension falls through the roar: ~112 -> 78 -> 55 Hz.
        let fall = smooth((age - 0.08) / 0.85);
        let sag = smooth((age - 1.05) / 1.10);
        let pitch = 112.0 - 34.0 * fall - 23.0 * sag;
        let tension = pitch / UNIT_TENSION_HZ;
        // The right fold is slacker (Steinecke–Herzel asymmetry).
        self.command = self.target;
        self.target = Command {
            lung_pa: self.peak_pa * drive,
            tension: [tension, RIGHT_TENSION * tension],
            // Pressed voice: the adductors co-contract with the expiratory
            // push against the static blow-out L D1 P / k1. Breathier at
            // both ends where the drive is low.
            rest_gap: 0.00015 * (1.0 - posture)
                - ADDUCTION * L_G * D1 * self.peak_pa * posture / (K1 * tension)
                + ABDUCTED * open,
            false_gap: 0.0030 - (0.0030 - FALSE_GAP_PRESSED) * smooth(posture / 0.7),
            // Ventricular folds near 0.7-0.85 of the true-fold rate: they
            // flutter irregularly, entrain episodically at f0/2 and gate the
            // jet without choking it (exact f0/2 tuning chops the airflow).
            false_tension: 0.95 + 0.25 * fall - 0.3 * sag,
        };
        // Half-open jaw: F1 near the measured 465-500 Hz of the reference
        // roar (anatomy-table gape 0.15-0.30).
        let gape = 0.15 + 0.15 * smooth((age - 0.05) / 0.55) - 0.05 * decay;
        let inflation = 0.55 + 0.45 * smooth((age - 0.05) / 0.70);
        self.sacs.volume = inflation * self.sac_volume;
        self.pose(gape.clamp(0.0, 1.0), inflation, PLAN_STEPS);
    }

    /// One microstep of the roar. Before the onset the larynx is silent.
    pub fn step(&mut self, age: f64) -> Sample {
        if age < 0.0 {
            return Sample {
                pressure: 0.0,
                sac_activity: 0.0,
                mouth_activity: 0.0,
            };
        }
        let phase = self.tick % PLAN_STEPS;
        if phase == 0 {
            // Plan one interval ahead and ramp toward it.
            self.plan(age + PLAN_STEPS as f64 * self.dt);
        }
        self.tick += 1;
        let dt = self.dt;
        // Motor-unit tremor, band-limited every microstep so the drive never
        // steps: lung pressure 3%, left and right tension 1.5% and 3%.
        let w = self.tremor_rate;
        let gain = (12.0 / w).sqrt();
        for t in &mut self.tremor {
            t[0] += w * (gain * noise(&mut self.seed) - t[0]);
            t[1] += w * (t[0] - t[1]);
        }
        let mut c = self
            .command
            .lerp(self.target, (phase + 1) as f64 / PLAN_STEPS as f64);
        c.lung_pa *= 1.0 + 0.03 * self.tremor[2][1];
        c.tension[0] *= 1.0 + 0.015 * self.tremor[0][1];
        c.tension[1] *= 1.0 + 0.03 * self.tremor[1][1];

        // Glottal and ventricular slit areas from the medial surfaces.
        let [[l1, l2], [r1, r2]] = self.folds;
        let g1 = 2.0 * c.rest_gap + l1.x + r1.x;
        let g2 = 2.0 * c.rest_gap + l2.x + r2.x;
        let gv = 2.0 * (c.false_gap + self.false_fold.x);
        let a1 = L_G * zipper(g1, TRUE_SPREAD);
        let a2 = L_G * zipper(g2, TRUE_SPREAD);
        let glottis = a1.min(a2);
        let av = L_G * zipper(gv, FALSE_SPREAD);

        // Affine boundary loads: trachea below, tract above, sacs aside.
        let from_lungs = self.trachea.arriving_left();
        let zt = self.trachea.impedance(0);
        let (supra_free, z0) = match &self.supra {
            Supraglottal::Duct { duct, .. } => (2.0 * duct.arriving_left(), duct.impedance(0)),
            Supraglottal::Baked(ir) => {
                let l = ir.load();
                (l.free_pressure, l.impedance)
            }
        };
        let sac = self.sacs.load(dt);
        // Ventricle node: Cv (Pv' - Pv)/h = Ug' - Uv' - Us', Pv' = sac(Us').
        let g = dt / self.ventricle_compliance;
        let denom = 1.0 + g / sac.impedance;
        let alpha = (self.ventricle + g * sac.free_pressure / sac.impedance) / denom;
        let beta = g / denom;

        // Reynolds-gated dipole at the ventricular jet exit, from last step.
        let dipole = self.turbulence(av);

        // Quasi-steady orifices: Bernoulli loss plus Poiseuille slit loss.
        let orifice = |area: f64, depth: f64| -> (f64, f64) {
            if area <= 0.0 {
                return (f64::INFINITY, f64::INFINITY);
            }
            (
                0.5 * RHO / (area * area),
                12.0 * MU * depth * L_G * L_G / (area * area * area),
            )
        };
        let (kg, rg) = orifice(glottis, D1 + D2);
        let (kv, rv) = orifice(av, D3);
        let solve = |a: f64, k: f64, c: f64| -> f64 {
            if !k.is_finite() {
                return 0.0;
            }
            -2.0 * c / (a + (a * a + 4.0 * k * c.abs()).sqrt())
        };
        let (mut ug, mut uv) = (self.flow[0], self.flow[1]);
        for _ in 0..4 {
            // Psub = 2 f - Zt Ug ; Pv = alpha + beta (Ug - Uv)
            ug = solve(zt + rg + beta, kg, alpha - beta * uv - 2.0 * from_lungs);
            // Pv - (supra + Z0 Uv - dipole) = kv Uv|Uv| + rv Uv
            uv = solve(z0 + rv + beta, kv, supra_free - dipole - alpha - beta * ug);
        }
        self.flow = [ug, uv];
        let p_sub = 2.0 * from_lungs - zt * ug;
        let p_v = alpha + beta * (ug - uv);
        let sac_flow = (p_v - sac.free_pressure) / sac.impedance;
        self.ventricle = p_v;

        // Mean medial pressure on each mass. Over a linearly converging
        // channel from area a to b, Bernoulli gives p_in - q / (a b) with
        // q = rho U^2 / 2. Mass 1 converges from the subglottal conus (4 mm
        // wider); mass 2 continues from a1 to a2 when convergent, and lies in
        // the separated jet at ventricle pressure when divergent. Every
        // branch tends to the closed-glottis value as an area closes, so the
        // load is continuous through contact.
        let q = 0.5 * RHO * ug * ug;
        let p1 = if a1 > 0.0 {
            p_sub - q / ((a1 + L_G * 0.004) * a1)
        } else {
            p_sub
        };
        let p2 = if a1 <= 0.0 {
            p_v
        } else if a2 <= 0.0 {
            p_sub
        } else if a2 < a1 {
            p_sub - q / (a1 * a2)
        } else {
            p_v
        };
        // Mean penetration along the length, per side.
        let pen = [zipper(-g1, TRUE_SPREAD), zipper(-g2, TRUE_SPREAD)].map(|w| 0.5 * w);
        let touch = [
            contact_fraction(g1, TRUE_SPREAD),
            contact_fraction(g2, TRUE_SPREAD),
        ];
        self.fold_step(c, a2, pen, touch, p1, p2);

        // Ventricular folds: the same converging-channel mean pressure, from
        // the ventricle (6 mm wider) into the ventricular slit.
        let medial = if av > 0.0 {
            p_v - 0.5 * RHO * uv * uv / ((av + L_G * 0.006) * av)
        } else {
            p_v
        };
        let kf = K3 * c.false_tension;
        let mf = M3 / c.false_tension;
        let pen_v = 0.5 * zipper(-gv, FALSE_SPREAD);
        let contact = 3.0 * kf * pen_v;
        // Contact damping grows with the length in contact (no force step).
        let zeta = 0.09 + 0.81 * contact_fraction(gv, FALSE_SPREAD);
        let f = &mut self.false_fold;
        let force = L_G * D3 * medial - kf * f.x
            - 2.0 * zeta * (kf * mf).sqrt() * f.v
            + contact;
        f.v += dt * force / mf;
        f.x += dt * f.v;

        // Lungs: the expiratory drive behind a lossy bronchial termination
        // (resistance 2 Zt reflects a third of the incident wave).
        let zl = self.trachea.impedance(self.trachea.len() - 1);
        let rl = 2.0 * zl;
        let at_lungs = self.trachea.arriving_right();
        let up = (zl * c.lung_pa + (rl - zl) * at_lungs) / (rl + zl);
        self.alveolar += self.alveolar_rate * (at_lungs + up - c.lung_pa - self.alveolar);
        let chest_pressure = self.alveolar;
        self.trachea.advance(from_lungs - zt * ug, up);

        let sac_wall = self.sacs.advance(dt, sac_flow);
        let chest = self.chest.step(dt, chest_pressure);

        let mouth = match &mut self.supra {
            Supraglottal::Duct {
                duct,
                lips,
                lip_flow,
                loss,
                loss_rate,
            } => {
                let incident = duct.arriving_right();
                let reflected = lips.reflect(incident);
                let n = duct.len() - 1;
                let flow = (incident - reflected) / duct.impedance(n);
                *loss += *loss_rate * (supra_free * 0.5 + z0 * uv - *loss);
                duct.advance(*loss, reflected);
                let accel = (flow - *lip_flow) * self.rate;
                *lip_flow = flow;
                accel
            }
            Supraglottal::Baked(ir) => {
                let l = Load {
                    free_pressure: supra_free,
                    impedance: z0,
                };
                // The baked receiver already reports radiated pressure.
                ir.advance_flow(l, uv) * 4.0 * PI * LISTENER_M / RHO
            }
        };
        let radiation = RHO / (4.0 * PI * LISTENER_M);
        Sample {
            pressure: radiation * (mouth + chest + sac_wall),
            sac_activity: (self.sacs.pressure.abs() / self.peak_pa).min(1.0),
            // A full roar peaks near 0.05 Pa of lip radiation at 1 m.
            mouth_activity: (radiation * mouth.abs() / 0.05).min(1.0),
        }
    }

    /// Dipole pressure (Pa) of the jet leaving the ventricular slit.
    fn turbulence(&mut self, area: f64) -> f64 {
        let uv = self.flow[1];
        if area <= 0.0 || uv <= 0.0 {
            self.jet = [0.0; 2];
            return 0.0;
        }
        let width = area / L_G;
        let velocity = uv / area;
        let reynolds = RHO * velocity * 2.0 * width / MU;
        let gate = (1.0 - (CRITICAL_RE / reynolds).powi(2)).max(0.0);
        let amplitude = DIPOLE_FRACTION * 0.5 * RHO * velocity * velocity * gate.sqrt();
        // Eddies shed by the jet strike the epiglottis and pharyngeal wall
        // ~10 mm downstream: the dipole spectrum rolls off above St = 0.2.
        let corner = (0.2 * velocity / 0.010).min(0.2 * self.rate);
        let w = 2.0 * PI * corner * self.dt;
        let k = w / (1.0 + w);
        // Unit-variance drive after the two poles (uniform noise has var 1/3).
        let source = amplitude * (12.0 / k).sqrt() * noise(&mut self.seed);
        self.jet[0] += k * (source - self.jet[0]);
        self.jet[1] += k * (self.jet[0] - self.jet[1]);
        self.jet[1]
    }

    fn fold_step(
        &mut self,
        c: Command,
        a2: f64,
        pen: [f64; 2],
        touch: [f64; 2],
        p1: f64,
        p2: f64,
    ) {
        let dt = self.dt;
        // Mucus bridges form wherever the upper edges touch and stretch as
        // the edges peel apart, until they rupture at a gap drawn afresh on
        // every contact. The stored strain energy is lost at rupture.
        let open_width = a2 / L_G;
        if pen[1] > 0.0 {
            let b = match &mut self.bridge {
                Some(b) => b,
                None => self.bridge.insert(Bridge {
                    limit: BRIDGE_MAX_GAP * (0.2 + 0.4 * (1.0 + noise(&mut self.seed))),
                    anchor: open_width,
                }),
            };
            b.anchor = b.anchor.min(open_width);
        } else if self
            .bridge
            .is_some_and(|b| open_width - b.anchor > b.limit)
        {
            self.bridge = None;
        }
        let adhesion = match self.bridge {
            Some(b) => -ADHESION * 0.5 * (open_width - b.anchor).max(0.0),
            None => 0.0,
        };
        for (side, q) in c.tension.into_iter().enumerate() {
            let [m1, m2] = self.folds[side];
            let (k1, k2, kc) = (q * K1, q * K2, q * KC);
            let (mm1, mm2) = (M1 / q, M2 / q);
            let [pen1, pen2] = pen;
            let z1 = 0.12 + 0.98 * touch[0];
            let z2 = 0.6 + 1.3 * touch[1];
            let s1 = k1 * m1.x * (1.0 + STIFFENING * m1.x * m1.x);
            let s2 = k2 * m2.x * (1.0 + STIFFENING * m2.x * m2.x);
            let f1 = L_G * D1 * p1 - s1 - kc * (m1.x - m2.x) - 2.0 * z1 * (k1 * mm1).sqrt() * m1.v
                + 3.0 * k1 * pen1;
            let f2 = L_G * D2 * p2 - s2 - kc * (m2.x - m1.x) - 2.0 * z2 * (k2 * mm2).sqrt() * m2.v
                + 3.0 * k2 * pen2
                + adhesion;
            let fold = &mut self.folds[side];
            fold[0].v += dt * f1 / mm1;
            fold[1].v += dt * f2 / mm2;
            fold[0].x += dt * fold[0].v;
            fold[1].x += dt * fold[1].v;
        }
    }
}
