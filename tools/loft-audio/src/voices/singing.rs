use std::f64::consts::TAU;

use crate::{
    AudioSignal,
    primitives::{
        chamber::{AMBIENT, Chamber},
        valve::BodyCover,
        waveguide::{SideBranch, Tract},
    },
    smooth,
    tier2::PoseIr,
};

const VOWELS: [[f64; 6]; 3] = [
    [0.00072, 0.00046, 0.00068, 0.0028, 0.0046, 0.0042],
    [0.0010, 0.00240, 0.0037, 0.0026, 0.00030, 0.00145],
    [0.00066, 0.00092, 0.0027, 0.0044, 0.00180, 0.00055],
];

pub struct Singing {
    folds: BodyCover,
    tract: super::VocalLoad<6>,
    lungs: Chamber,
    dt: f64,
    phase: f64,
    vibrato: f64,
    base: f64,
    drive: f64,
    tick: usize,
    pitch: f64,
}

impl Singing {
    pub fn new(rate: u32, base: f64, drive: f64, baked: Option<PoseIr>) -> Self {
        let hz = rate as f64;
        let duct = Tract::new(hz, 0.169, VOWELS[0], Some(SideBranch::nasal(hz, 2)));
        Self {
            folds: BodyCover::default(),
            tract: super::VocalLoad::new(duct, baked, rate),
            lungs: Chamber::new(0.0047, AMBIENT, 309.0),
            dt: 1.0 / hz,
            phase: 0.0,
            vibrato: 0.0,
            base,
            drive,
            tick: 0,
            pitch: base,
        }
    }

    pub fn step(&mut self, progress: f64) -> (f64, AudioSignal, f64) {
        let gate = smooth(progress * 20.0) * smooth((0.92 - progress) * 11.0);
        self.tick += 1;
        self.vibrato += TAU * 5.5 * self.dt;
        if self.vibrato >= TAU {
            self.vibrato -= TAU;
        }
        if self.tick & 15 == 1 {
            let ai = smooth((progress - 0.27) * 8.0);
            let io = smooth((progress - 0.59) * 8.0);
            let weights = [1.0 - ai, ai * (1.0 - io), io];
            let areas = std::array::from_fn(|i| {
                VOWELS[0][i] * weights[0] + VOWELS[1][i] * weights[1] + VOWELS[2][i] * weights[2]
            });
            let nasal =
                0.16 + 0.72 * smooth((progress - 0.36) * 9.0) * smooth((0.73 - progress) * 9.0);
            self.tract.pose(areas, 1.0 - 0.65 * ai + 0.16 * io, nasal);
            self.pitch = self.base
                * (1.0
                    + 0.123 * smooth((progress - 0.23) * 17.0)
                    + 0.211 * smooth((progress - 0.43) * 15.0)
                    - 0.334 * smooth((progress - 0.69) * 12.0));
        }
        let pitch = self.pitch * (1.0 + 0.019 * self.vibrato.sin() * gate);
        self.phase += TAU * pitch * self.dt;
        if self.phase >= TAU {
            self.phase -= TAU;
        }
        self.lungs
            .step(self.dt, AMBIENT + self.drive * gate, 1e-5, 0.0);
        let (load, tier2) = self.tract.load();
        let q = self.folds.step(
            self.dt,
            pitch,
            self.phase,
            self.lungs.pressure - AMBIENT,
            load,
        );
        let pressure = self.lungs.pressure - self.dt * q / self.lungs.compliance();
        self.lungs.commit_flow(self.dt, pressure, q);
        let y = self.tract.advance(tier2, q);
        (y / 18.0, AudioSignal::default(), 1.04)
    }
}
