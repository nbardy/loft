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
    stored: f64,
    fragment: f64,
    delay: f64,
    phase: f64,
    width: f64,
    seed: u32,
    dt: f64,
}

impl Fracture {
    pub fn new(rate: f64) -> Self {
        Self {
            previous_force: 0.0,
            stored: 0.0,
            fragment: 0.0,
            delay: 0.0,
            phase: 1.0,
            width: 0.0,
            seed: 0x6af2b125,
            dt: 1.0 / rate,
        }
    }

    /// Returns the primary crack impulse and the force from secondary contacts.
    pub fn step(&mut self, force: f64, threshold_per_second: f64) -> (f64, f64) {
        let excess = (force - self.previous_force - self.dt * threshold_per_second).max(0.0);
        self.previous_force = force;
        self.stored += 0.90 * excess;
        if self.delay <= 0.0 && self.stored > 1e-7 {
            let size = 0.5 + 0.5 * crate::noise(&mut self.seed);
            let released = self.stored * (0.045 + 0.155 * size);
            self.stored -= released;
            // Larger fragments carry more energy and remain in contact longer.
            self.fragment = 0.56 * released.sqrt();
            self.delay = 0.046 + 0.020 * crate::noise(&mut self.seed);
            self.width = 0.0008 + 0.0035 * size;
            self.phase = 0.0;
        }
        self.delay = (self.delay - self.dt).max(0.0);
        self.phase = (self.phase + self.dt / self.width.max(self.dt)).min(1.0);
        let contact = 4.0 * self.phase * (1.0 - self.phase);
        (excess, self.fragment * contact * contact.sqrt())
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
