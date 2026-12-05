use std::f64::consts::TAU;

#[derive(Clone, Copy)]
pub struct Mode {
    pub hz: f64,
    pub q: f64,
    pub coupling: f64,
}

#[derive(Clone, Copy)]
struct Pole {
    re: f64,
    im: f64,
    position: f64,
    quadrature: f64,
    coupling: f64,
}

pub struct Body<const N: usize> {
    poles: [Pole; N],
}

impl<const N: usize> Body<N> {
    pub fn new(rate: f64, modes: [Mode; N]) -> Self {
        Self {
            poles: modes.map(|m| {
                let (sin, cos) = (TAU * m.hz / rate).sin_cos();
                let radius = (-TAU * m.hz / (2.0 * m.q * rate)).exp();
                Pole {
                    re: radius * cos,
                    im: radius * sin,
                    position: 0.0,
                    quadrature: 0.0,
                    coupling: m.coupling * (48_000.0 / rate),
                }
            }),
        }
    }

    pub fn frequencies(&self, rate: f64) -> [f64; N] {
        self.poles.map(|p| p.im.atan2(p.re) * rate / TAU)
    }

    pub fn step(&mut self, force: f64) -> f64 {
        let mut sum = 0.0;
        for pole in &mut self.poles {
            let q = pole.quadrature + force * pole.coupling;
            pole.quadrature = pole.im * pole.position + pole.re * q;
            pole.position = pole.re * pole.position - pole.im * q;
            sum -= pole.position;
        }
        sum
    }
}

pub struct Fracture {
    previous_force: f64,
    grains: [f64; 4],
    decay: [f64; 4],
    seed: u32,
    rate: f64,
}

impl Fracture {
    pub fn new(rate: f64) -> Self {
        Self {
            previous_force: 0.0,
            grains: [0.0; 4],
            decay: [0.0008_f64, 0.002, 0.006, 0.016].map(|s| (-1.0 / (s * rate)).exp()),
            seed: 0x6af2b125,
            rate,
        }
    }

    pub fn step(&mut self, force: f64, threshold_per_second: f64) -> f64 {
        let loading = ((force - self.previous_force) * self.rate - threshold_per_second).max(0.0);
        self.previous_force = force;
        let mut available = loading / self.rate;
        let mut output = 0.0;
        for (grain, decay) in self.grains.iter_mut().zip(self.decay) {
            *grain += available * 0.7;
            let released = *grain * (1.0 - decay);
            *grain -= released;
            let noise = crate::noise(&mut self.seed);
            output += released.sqrt() * noise;
            available = 0.3 * available + 0.5 * released;
        }
        output
    }
}

/// Surface-wave travel time and cylindrical spreading, with intrinsic loss
/// at the center of the seismic band.
pub fn rayleigh(distance: f64, shear_speed: f64, loss_per_m: f64) -> (f64, f64) {
    (
        distance / (0.92 * shear_speed),
        (-loss_per_m * distance).exp() / distance.max(1.0).sqrt(),
    )
}
