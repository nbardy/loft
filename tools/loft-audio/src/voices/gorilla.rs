use std::f64::consts::TAU;

use super::airway::{Airway, Gesture, Posture, Wander};
use crate::{
    AudioSignal, noise,
    primitives::{
        body::{Body, Fracture, Mode, rayleigh},
        chamber::{AIR_DENSITY, Helmholtz},
        space::Delay,
        valve::hertz,
    },
    smooth,
    tier2::PoseIr,
};

pub const STONE: [Mode; 6] = [
    Mode {
        hz: 34.0,
        q: 1.2,
        coupling: 0.033,
    },
    Mode {
        hz: 53.0,
        q: 1.0,
        coupling: 0.022,
    },
    Mode {
        hz: 86.0,
        q: 0.9,
        coupling: 0.016,
    },
    Mode {
        hz: 183.0,
        q: 1.1,
        coupling: 0.012,
    },
    Mode {
        hz: 410.0,
        q: 1.4,
        coupling: 0.012,
    },
    Mode {
        hz: 780.0,
        q: 2.1,
        coupling: 0.012,
    },
];

pub struct Stone {
    body: Body<6>,
    fracture: Fracture,
    ground: Delay,
    ground_samples: f64,
    ground_gain: f64,
    ground_motion: [f64; 4],
    ground_relaxation: [f64; 2],
    equilibrium: f64,
    relaxation: f64,
    crack: Body<4>,
    grit: Body<2>,
    grit_seed: u32,
    crack_equilibrium: f64,
    crack_relaxation: f64,
}

impl Stone {
    pub fn new(rate: f64) -> Self {
        let (arrival, ground_gain) = rayleigh(12.0, 1700.0, 0.015);
        let ground_samples = arrival * rate;
        Self {
            body: Body::new(rate, STONE),
            fracture: Fracture::new(rate),
            ground: Delay::new(ground_samples.ceil() as usize),
            ground_samples,
            ground_gain,
            ground_motion: [0.0; 4],
            ground_relaxation: [98.0, 45.0].map(|hz| 1.0 - (-TAU * hz / rate).exp()),
            equilibrium: 0.0,
            relaxation: 1.0 - (-TAU * 32.0 / rate).exp(),
            crack_equilibrium: 0.0,
            crack_relaxation: 1.0 - (-TAU * 230.0 / rate).exp(),
            crack: Body::new(
                rate,
                [
                    Mode {
                        hz: 243.0,
                        q: 0.8,
                        coupling: 0.058,
                    },
                    Mode {
                        hz: 486.0,
                        q: 1.1,
                        coupling: 0.080,
                    },
                    Mode {
                        hz: 864.0,
                        q: 1.1,
                        coupling: 0.100,
                    },
                    Mode {
                        hz: 1355.0,
                        q: 1.0,
                        coupling: 0.060,
                    },
                ],
            ),
            grit: Body::new(
                rate,
                [
                    Mode {
                        hz: 2230.0,
                        q: 1.0,
                        coupling: 0.061,
                    },
                    Mode {
                        hz: 3470.0,
                        q: 1.2,
                        coupling: 0.050,
                    },
                ],
            ),
            grit_seed: 0x26f4eabd,
        }
    }

    pub fn step(&mut self, force: f64) -> f64 {
        let impulse = force / 1600.0;
        let (crack, debris) = self.fracture.step(impulse, 24.0);
        let load = impulse + 2.3 * debris;
        let seismic = self.ground.read(self.ground_samples);
        // Ground radiation follows the transient displacement and its delayed
        // surface wave. Secondary Hertz contacts also excite the broken faces.
        self.equilibrium += self.relaxation * (load - self.equilibrium);
        let moving = load - self.equilibrium;
        // The footprint and the shallow compliant layer each spread the
        // contact in time before it propagates as a delayed Rayleigh wave.
        let mut surface = moving;
        for state in &mut self.ground_motion[..2] {
            *state += self.ground_relaxation[0] * (surface - *state);
            surface = *state;
        }
        // The shallow layer shears against the bedrock. Its two successive
        // slips release static strain and radiate the moving surface pulse.
        for state in &mut self.ground_motion[2..] {
            *state += self.ground_relaxation[1] * (surface - *state);
            surface -= *state;
        }
        self.ground.push(surface);
        let fracture_load = 410.0 * crack + 26.0 * debris;
        self.crack_equilibrium += self.crack_relaxation * (fracture_load - self.crack_equilibrium);
        // Many small fracture faces unload at different phases during the
        // same Hertz contact. The fine grains radiate a short incoherent scrape.
        let grains = self
            .grit
            .step(96.0 * (2.0 * crack + debris) * noise(&mut self.grit_seed));
        self.body.step(moving)
            + self.crack.step(fracture_load - self.crack_equilibrium)
            + grains
            + 478.0 * self.ground_gain * seismic
    }
}

fn cavity(dt: f64, chamber: &mut Helmholtz, wall_pressure: f64) -> f64 {
    let load = chamber.load(dt);
    let q = (wall_pressure - load.free_pressure) / load.impedance;
    chamber.advance(dt, q);
    chamber.pressure
}

fn strike(age: f64, width: f64, depth: f64) -> f64 {
    let u = age / width;
    if (0.0..1.0).contains(&u) {
        hertz(2.7e7, depth * (4.0 * u * (1.0 - u)))
    } else {
        0.0
    }
}

pub struct Gorilla {
    voice: Airway,
    gesture: Gesture,
    /// Slow wander of breath, true-fold tension and false-fold tension.
    nerves: [Wander; 3],
    stone: Stone,
    mode: Performance,
    dt: f64,
    tick: usize,
    chest_slab: Body<2>,
    chest_sacs: Helmholtz,
    knuckle_cup: Helmholtz,
    pressure: f64,
    penetration: f64,
}

#[derive(Clone, Copy)]
pub enum Performance {
    Roar,
    Impact,
    Full,
}

/// How often the muscles are updated, in audio steps.
const CONTROL: usize = 64;
/// Mix level of one pascal of roar a metre away, set against the stone.
const ROAR_LEVEL: f64 = 3.0;

impl Gorilla {
    pub fn new(
        rate: u32,
        mode: Performance,
        force: f64,
        pressure: f64,
        sac: f64,
        baked: Option<PoseIr>,
    ) -> Self {
        let hz = rate as f64;
        let chest_neck = 2.0 * 0.0011045;
        let effective_length = 0.046875;
        let chest_resistance = TAU * 265.0 * AIR_DENSITY * effective_length / (chest_neck * 7.2);
        Self {
            voice: Airway::new(rate, sac, baked),
            gesture: Gesture::default(),
            // No muscle holds steady. Breath wanders below 5 Hz, the true
            // folds below 9 Hz and the false folds below 14 Hz.
            nerves: [(5.0, 0x7b1d04e3), (9.0, 0x1c6f9a35), (14.0, 0x64e1b2d7)]
                .map(|(corner, seed)| Wander::new(hz / CONTROL as f64, corner, seed)),
            stone: Stone::new(hz),
            mode,
            dt: 1.0 / hz,
            tick: 0,
            chest_slab: Body::new(
                hz,
                [
                    Mode {
                        hz: 410.0,
                        q: 1.4,
                        coupling: 0.035,
                    },
                    Mode {
                        hz: 780.0,
                        q: 2.1,
                        coupling: 0.075,
                    },
                ],
            ),
            chest_sacs: Helmholtz::new(0.00202, chest_neck, effective_length, chest_resistance),
            knuckle_cup: Helmholtz::new(0.000170, 0.00033, 0.022, 46_000.0),
            pressure,
            penetration: force,
        }
    }

    pub fn step(&mut self, t: f64, progress: f64) -> (f64, AudioSignal, f64) {
        self.tick += 1;
        match self.mode {
            Performance::Roar => self.roar(t - 0.075, 1.08),
            Performance::Impact => {
                let f = strike(t - 0.036, 0.022, self.penetration)
                    + strike(t - 0.048, 0.0031, self.penetration * 0.36);
                let s = self.stone.step(f);
                (s, AudioSignal::new(s.abs() * 0.45, 0.0, f / 2800.0), 1.52)
            }
            Performance::Full => {
                let arc = progress * 8.0;
                let azimuth = 1.46 - 0.23 * smooth((arc - 1.25) * 0.65);
                let mut force = 0.0;
                for (at, weight) in [
                    (0.33, 0.90),
                    (0.91, 1.0),
                    (1.52, 0.77),
                    (6.02, 1.0),
                    (6.25, 0.65),
                ] {
                    force += strike(arc - at, 0.018, self.penetration * weight);
                }
                let mut chest = 0.0;
                for (at, weight) in [
                    (4.99, 0.8),
                    (5.07, 1.0),
                    (5.14, 0.72),
                    (5.215, 0.92),
                    (5.29, 0.86),
                    (5.37, 0.66),
                ] {
                    chest += strike(arc - at, 0.0048, self.penetration * weight);
                }
                let stone = self.stone.step(force);
                let slab = self.chest_slab.step(chest / 1600.0);
                let sacs = cavity(self.dt, &mut self.chest_sacs, 0.056 * chest);
                let cup = cavity(self.dt, &mut self.knuckle_cup, 0.036 * chest);
                let (voice, mut signal, _) = self.roar(arc - 1.68, azimuth);
                signal.rumble_signal = signal.rumble_signal.max(stone.abs() * 0.52);
                signal.impact_shock = (force.max(chest) / 2700.0).min(1.0);
                (
                    2.1 * voice + 0.63 * stone + slab + (sacs + 0.46 * cup) / 170.0,
                    signal,
                    azimuth,
                )
            }
        }
    }

    /// Set what the muscles hold `age` seconds into one roar, and return the
    /// jaw. The roar starts as a bark near 110 Hz, tears open as the false
    /// folds are squeezed in, and sinks to a 55 Hz growl as the breath runs
    /// out and the mouth closes.
    fn perform(&mut self, age: f64) -> f64 {
        // Bounded, so no muscle is ever asked for a negative tension.
        let [breath, pull, grip] = [0, 1, 2].map(|i| self.nerves[i].step().clamp(-2.0, 2.0));
        let rise = smooth(age / 0.14);
        let fall = 1.0 - smooth((age - 1.45) / 0.95);
        let swell = smooth((age - 0.08) / 0.45);
        let ebb = smooth((age - 0.90) / 0.90);
        let effort = rise * fall * (0.65 + 0.35 * swell) * (1.0 - 0.20 * ebb);
        // The fundamental sits near 88 Hz at unit tension and grows as
        // tension to the power 0.35, so this arc is the pitch that is heard.
        let pitch = 110.0 - 35.0 * smooth((age - 0.06) / 0.70) - 20.0 * smooth((age - 1.00) / 0.95);
        let tension = (pitch / 88.0).powf(1.0 / 0.35);
        let squeeze = smooth((age - 0.10) / 0.25);
        let release = smooth((age - 2.20) / 0.30);
        self.gesture = Gesture {
            lung: self.pressure * effort * (1.0 + 0.05 * breath),
            // The adductors press the folds together with a force that grows
            // with the breath, so the voice starts and dies away without a
            // jump. Folds stiffer than their natural setting yield less.
            true_folds: Posture {
                rest: 0.5e-5 - 6.5e-5 * effort / tension.max(1.0) + 1.3e-4 * release,
                tension: tension * (1.0 + 0.06 * pull),
                asymmetry: 0.53,
            },
            // The false folds start wide, close in over the bark, and go
            // slack toward the growl.
            false_folds: Posture {
                rest: 1.0e-4 - 0.7e-4 * squeeze + 1.5e-4 * release,
                tension: (1.0 - 0.3 * smooth((age - 0.8) / 1.2)) * (1.0 + 0.15 * grip),
                asymmetry: 0.6,
            },
        };
        // Pursed lips burst to full gape in a quarter second and close slowly.
        -0.15 + 1.35 * smooth(age / 0.25) * (1.0 - smooth((age - 0.70) / 1.60))
    }

    fn roar(&mut self, age: f64, azimuth: f64) -> (f64, AudioSignal, f64) {
        if age < 0.0 {
            return (0.0, AudioSignal::default(), azimuth);
        }
        if self.tick % CONTROL == 1 {
            let jaw = self.perform(age);
            self.voice.pose(jaw);
        }
        let voiced = self.voice.step(&self.gesture);
        (
            ROAR_LEVEL * voiced.far_field,
            AudioSignal::new(
                voiced.ventricle.abs() / self.pressure,
                voiced.far_field.abs(),
                0.0,
            ),
            azimuth,
        )
    }
}
