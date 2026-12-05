use std::f64::consts::TAU;

use crate::{
    AudioSignal,
    primitives::{
        body::{Body, Fracture, Mode, rayleigh},
        chamber::{AMBIENT, Chamber},
        space::Delay,
        valve::{Larynx, hertz},
        waveguide::{Burgers, SideBranch, Tract},
    },
    smooth,
    tier2::PoseIr,
};

pub const STONE: [Mode; 6] = [
    Mode {
        hz: 61.0,
        q: 4.2,
        coupling: 0.060,
    },
    Mode {
        hz: 223.0,
        q: 6.0,
        coupling: 0.032,
    },
    Mode {
        hz: 479.0,
        q: 13.0,
        coupling: 0.050,
    },
    Mode {
        hz: 917.0,
        q: 19.0,
        coupling: 0.060,
    },
    Mode {
        hz: 1653.0,
        q: 21.0,
        coupling: 0.043,
    },
    Mode {
        hz: 2879.0,
        q: 22.0,
        coupling: 0.032,
    },
];

pub struct Stone {
    body: Body<6>,
    fracture: Fracture,
    ground: Delay,
    ground_samples: f64,
    ground_gain: f64,
    equilibrium: f64,
    relaxation: f64,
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
            equilibrium: 0.0,
            relaxation: 1.0 - (-std::f64::consts::TAU * 32.0 / rate).exp(),
        }
    }

    pub fn step(&mut self, force: f64) -> f64 {
        let impulse = force / 1600.0;
        let grain = self.fracture.step(impulse, 34.0);
        let seismic = self.ground.read(self.ground_samples);
        // Ground velocity and radiated stone sound exclude the settled
        // indentation. The grain branch still sees the raw loading rate.
        self.equilibrium += self.relaxation * (impulse - self.equilibrium);
        let moving = impulse - self.equilibrium;
        self.ground.push(moving);
        self.body.step(moving) + 0.95 * grain + self.ground_gain * seismic
    }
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
    larynx: Larynx,
    tract: super::VocalLoad<6>,
    lungs: Chamber,
    burgers: Burgers,
    stone: Stone,
    mode: Performance,
    dt: f64,
    tick: usize,
    phase: [f64; 3],
    control: [f64; 4],
    pressure: f64,
    penetration: f64,
}

#[derive(Clone, Copy)]
pub enum Performance {
    Roar,
    Impact,
    Full,
}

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
        let area = [0.0008, 0.0011, 0.0020, 0.0032, 0.0022, 0.0038];
        let duct = Tract::new(hz, 0.31, area, Some(SideBranch::sac(hz, 2, sac)));
        Self {
            larynx: Larynx::new(0.000045),
            tract: super::VocalLoad::new(duct, baked, rate),
            lungs: Chamber::new(0.019, AMBIENT, 307.0),
            burgers: Burgers::default(),
            stone: Stone::new(hz),
            mode,
            dt: 1.0 / hz,
            tick: 0,
            phase: [0.0; 3],
            control: [0.0; 4],
            pressure,
            penetration: force,
        }
    }

    pub fn step(&mut self, t: f64, progress: f64) -> (f64, AudioSignal, f64) {
        self.tick += 1;
        match self.mode {
            Performance::Roar => self.roar(progress, 1.08),
            Performance::Impact => {
                let f = strike(t - 0.036, 0.0055, self.penetration)
                    + strike(t - 0.045, 0.0022, self.penetration * 0.35);
                let s = self.stone.step(f);
                (s, AudioSignal::new(s.abs() * 0.45, 0.0, f / 2800.0), 0.85)
            }
            Performance::Full => {
                let arc = progress * 8.0;
                let azimuth = 1.22 - 0.30 * smooth((arc - 1.25) * 0.65);
                let mut force = 0.0;
                for (at, weight) in [
                    (0.33, 0.90),
                    (0.91, 1.0),
                    (1.52, 0.77),
                    (5.02, 0.83),
                    (5.39, 0.95),
                    (5.69, 0.77),
                    (6.02, 1.0),
                    (6.25, 0.65),
                ] {
                    force += strike(arc - at, 0.006, self.penetration * weight);
                }
                let stone = self.stone.step(force);
                let (voice, mut signal, _) = self.roar((arc - 1.68) / 3.25, azimuth);
                signal.rumble_signal = signal.rumble_signal.max(stone.abs() * 0.52);
                signal.impact_shock = (force / 2700.0).min(1.0);
                (2.25 * voice + 0.63 * stone, signal, azimuth)
            }
        }
    }

    fn roar(&mut self, progress: f64, azimuth: f64) -> (f64, AudioSignal, f64) {
        let gate = smooth(progress * 11.0) * smooth((1.0 - progress) * 5.0);
        let phase = self.phase;
        let frequency =
            52.0 + 17.0 * smooth(progress * 3.0) - 16.0 * smooth((progress - 0.60) * 3.0);
        self.phase[0] =
            (phase[0] + TAU * self.dt * (frequency + 3.9 * phase[1].sin())).rem_euclid(TAU);
        self.phase[1] = (phase[1] + TAU * self.dt * 19.3).rem_euclid(TAU);
        self.phase[2] = (phase[2] + TAU * self.dt * 37.7).rem_euclid(TAU);
        if self.tick & 15 == 1 {
            let jaw = gate * (0.75 + 0.18 * phase[1].sin());
            self.tract.pose(
                [
                    0.00076,
                    0.00100,
                    0.00170,
                    0.00265,
                    0.00115 + 0.0015 * jaw,
                    0.0014 + 0.0026 * jaw,
                ],
                jaw,
                0.45 + 0.45 * jaw,
            );
            self.control = [
                gate * (0.0016 * phase[0].sin() - 0.0010),
                gate * (0.0012 * (phase[0] - 0.63).sin() - 0.00073),
                gate * (0.00245 * (phase[2] + 0.74 * phase[0].sin()).sin() - 0.00130),
                gate * (0.82 + 0.11 * phase[1].sin() + 0.07 * phase[2].sin()),
            ];
        }
        let supply = AMBIENT + self.pressure * self.control[3];
        self.lungs.step(self.dt, supply, 3e-5, 0.0);
        let (load, tier2) = self.tract.load();
        let Some(f) = self.larynx.step(
            self.dt,
            self.lungs.pressure - AMBIENT,
            load,
            [self.control[0], self.control[1], self.control[2]],
        ) else {
            return (f64::NAN, AudioSignal::default(), azimuth);
        };
        let p = self.lungs.pressure - self.dt * f.lung_flow / self.lungs.compliance();
        self.lungs.commit_flow(self.dt, p, f.lung_flow);
        let mouth = self.tract.advance(tier2, f.flow);
        let output = self.burgers.step(mouth, 0.012) / 85.0;
        (
            output,
            AudioSignal::new(
                f.pocket_pressure.abs() / self.pressure,
                mouth.abs() / 120.0,
                0.0,
            ),
            azimuth,
        )
    }
}
