use super::{
    chamber::{AIR_DENSITY, GAMMA, Helmholtz},
    junction::{Load, scatter},
};

pub const SOUND_SPEED: f64 = 343.0;
const RHO_C: f64 = AIR_DENSITY * SOUND_SPEED;

struct Radiation {
    memory: f64,
    coefficient: f64,
    feedback: f64,
}

impl Radiation {
    fn new(rate: f64, area: f64) -> Self {
        let radius = (area / std::f64::consts::PI).sqrt();
        // Low-ka unflanged Levine–Schwinger end correction (0.6133 radii).
        // A passive bilinear first-order approximation to its reflection.
        let t = SOUND_SPEED / (4.0 * rate * 0.6133 * radius);
        Self {
            memory: 0.0,
            coefficient: t / (1.0 + t),
            feedback: (1.0 - t) / (1.0 + t),
        }
    }

    #[inline]
    fn reflect(&mut self, incident: f64) -> f64 {
        let lp = self.coefficient * incident + self.memory;
        self.memory = self.coefficient * incident + self.feedback * lp;
        -lp
    }
}

pub(crate) struct Tube {
    waves: Vec<[f64; 2]>,
    head: usize,
    attenuation: f64,
    wall: [f64; 2],
    wall_rate: f64,
    wall_fraction: f64,
}

impl Tube {
    pub(crate) fn new(rate: f64, length: f64, loss_per_m: f64) -> Self {
        let steps = (rate * length / SOUND_SPEED).round().max(1.0) as usize;
        Self {
            waves: vec![[0.0; 2]; steps],
            head: 0,
            attenuation: (-loss_per_m * length).exp(),
            wall: [0.0; 2],
            wall_rate: 0.0,
            wall_fraction: 0.0,
        }
    }

    #[inline]
    pub(crate) fn incoming(&self) -> [f64; 2] {
        self.waves[self.head]
    }

    #[inline]
    pub(crate) fn push(&mut self, forward: f64, backward: f64) {
        let waves = [forward, backward];
        self.waves[self.head] = if self.wall_fraction == 0.0 {
            waves.map(|wave| wave * self.attenuation)
        } else {
            std::array::from_fn(|i| {
                self.wall[i] += self.wall_rate * (waves[i] - self.wall[i]);
                self.attenuation * (waves[i] + self.wall_fraction * (self.wall[i] - waves[i]))
            })
        };
        self.head += 1;
        if self.head == self.waves.len() {
            self.head = 0;
        }
    }
}

enum Termination {
    Nasal {
        radiation: Radiation,
        sinus: Helmholtz,
        returning: f64,
    },
    Sac {
        cavity: Helmholtz,
        equilibrium: [f64; 2],
    },
}

pub struct SideBranch {
    tube: Tube,
    end: Termination,
    tap: usize,
    h: f64,
    dt: f64,
}

impl SideBranch {
    pub fn sac(rate: f64, tap: usize, volume: f64) -> Self {
        let neck = 2.0 * 0.0011045;
        Self {
            tube: Tube::new(rate, 0.015, 0.8),
            end: Termination::Sac {
                cavity: Helmholtz::new(volume, neck, 0.0319, 18_500.0),
                equilibrium: [0.0; 2],
            },
            tap,
            h: (neck / RHO_C).sqrt(),
            dt: 1.0 / rate,
        }
    }

    pub fn nasal(rate: f64, tap: usize) -> Self {
        Self {
            tube: Tube::new(rate, 0.105, 0.45),
            end: Termination::Nasal {
                radiation: Radiation::new(rate, 0.00036),
                sinus: Helmholtz::new(0.000024, 0.000034, 0.013, 42_000.0),
                returning: 0.0,
            },
            tap,
            h: (0.00036 / RHO_C).sqrt(),
            dt: 1.0 / rate,
        }
    }

    fn advance(&mut self, forward: f64) -> f64 {
        let incident = self.tube.incoming()[0];
        let (reflected, output) = match &mut self.end {
            Termination::Sac {
                cavity,
                equilibrium,
            } => {
                let load = cavity.load(self.dt);
                let q = (2.0 * incident * self.h - load.free_pressure * self.h * self.h)
                    / (1.0 + load.impedance * self.h * self.h);
                cavity.advance(self.dt, q);
                // Compact chest-wall radiation follows acceleration. The two
                // relaxation states remove quasi-static wall displacement and
                // velocity from the radiated term while leaving the port intact.
                let h = self.dt / (self.dt + 0.0011);
                equilibrium[0] += h * (cavity.pressure - equilibrium[0]);
                let velocity = cavity.pressure - equilibrium[0];
                equilibrium[1] += h * (velocity - equilibrium[1]);
                (incident - q / self.h, 0.66 * (velocity - equilibrium[1]))
            }
            Termination::Nasal {
                radiation,
                sinus,
                returning,
            } => {
                // A one-tick distal port makes the radiation reflection a
                // proper incoming wave at the lossless sinus junction.
                let load = sinus.load(self.dt);
                let p = (2.0 * self.h * (incident + *returning)
                    + load.free_pressure / load.impedance)
                    / (2.0 * self.h * self.h + 1.0 / load.impedance);
                sinus.advance(self.dt, (p - load.free_pressure) / load.impedance);
                let outgoing = p * self.h - *returning;
                *returning = radiation.reflect(outgoing);
                (p * self.h - incident, (outgoing + *returning) / self.h)
            }
        };
        self.tube.push(forward, reflected);
        output
    }
}

pub struct Tract<const N: usize> {
    tubes: [Tube; N],
    h: [f64; N],
    reflection: [f64; N],
    transmission: [f64; N],
    radiation: Radiation,
    side: Option<SideBranch>,
    aperture: f64,
}

impl<const N: usize> Tract<N> {
    pub fn new(rate: f64, length: f64, areas: [f64; N], side: Option<SideBranch>) -> Self {
        Self::with_lengths(rate, [length / N as f64; N], areas, side, 0.0)
    }

    pub(crate) fn with_lengths(
        rate: f64,
        lengths: [f64; N],
        areas: [f64; N],
        side: Option<SideBranch>,
        wall_fraction: f64,
    ) -> Self {
        assert!(N > 0 && side.as_ref().is_none_or(|s| s.tap < N - 1));
        let mut tract = Self {
            tubes: lengths.map(|length| {
                let mut tube = Tube::new(rate, length, 0.28);
                // Relaxation of the yielding wet wall dissipates short
                // wavelengths on both propagation legs, including feedback.
                tube.wall_rate = 1.0 - (-1.0 / (rate * 0.000070)).exp();
                tube.wall_fraction = wall_fraction;
                tube
            }),
            h: [0.0; N],
            reflection: [0.0; N],
            transmission: [0.0; N],
            radiation: Radiation::new(rate, areas[N - 1]),
            side,
            aperture: 1.0,
        };
        tract.set_areas(areas, 1.0);
        tract
    }

    pub fn set_areas(&mut self, areas: [f64; N], aperture: f64) {
        self.h = areas.map(|area| (area / RHO_C).sqrt());
        self.aperture = aperture.clamp(0.0, 1.0);
        for i in 0..N - 1 {
            let a = areas[i];
            let b = areas[i + 1];
            self.reflection[i] = (a - b) / (a + b);
            self.transmission[i] = 2.0 * (a * b).sqrt() / (a + b);
        }
    }

    pub fn load(&self) -> Load {
        let h = self.h[0];
        Load {
            free_pressure: 2.0 * self.tubes[0].incoming()[1] / h,
            impedance: 1.0 / (h * h),
        }
    }

    /// Commit only after solving the source against the current affine load.
    #[inline]
    pub fn advance(&mut self, flow: f64) -> f64 {
        let mut forward = self.tubes[0].incoming()[1] + flow / self.h[0];
        let mut branch_radiation = 0.0;
        for i in 0..N - 1 {
            let a = self.tubes[i].incoming()[0];
            let b = self.tubes[i + 1].incoming()[1];
            let mut reflected = self.reflection[i] * a + self.transmission[i] * b;
            let mut transmitted = self.transmission[i] * a - self.reflection[i] * b;
            if let Some(side) = self.side.as_mut().filter(|s| s.tap == i) {
                // A lossless aperture transformer leaves a disconnected
                // branch rigid (pressure reflection +1) at exact closure.
                let h = side.h * self.aperture;
                let c = side.tube.incoming()[1];
                let [left, right, branch] = if h == 0.0 {
                    [reflected, transmitted, c]
                } else {
                    scatter([a, b, c], [self.h[i], self.h[i + 1], h])
                };
                branch_radiation = side.advance(branch);
                reflected = left;
                transmitted = right;
            }
            self.tubes[i].push(forward, reflected);
            forward = transmitted;
        }
        let incident = self.tubes[N - 1].incoming()[0];
        let reflection = self.radiation.reflect(incident);
        self.tubes[N - 1].push(forward, reflection);
        (incident + reflection) / self.h[N - 1] + 0.28 * branch_radiation
    }
}

impl Tract<1> {
    /// Initialize the real alternating eigenmode of the closed, one-section
    /// trumpet, including the radiation filter memory. This injects 1 Pa
    /// at the actual port without a continuing source or output filtering.
    pub fn seed_nyquist(&mut self, pressure: f64) {
        let tube = &mut self.tubes[0];
        let length = tube.waves.len() as i32;
        let rad = &mut self.radiation;
        let mut low = 0.01;
        let mut high = 1.0;
        for _ in 0..64 {
            let x: f64 = 0.5 * (low + high);
            if x.powi(2 * length)
                > tube.attenuation.powi(2) * rad.coefficient * (1.0 - x) / (x + rad.feedback)
            {
                high = x;
            } else {
                low = x;
            }
        }
        let pole = -0.5 * (low + high);
        let backward = 0.5 * pressure * self.h[0];
        let forward = tube.attenuation * backward / pole.powi(length);
        let mut scale = 1.0;
        for pair in &mut tube.waves {
            *pair = [forward * scale, backward * scale];
            scale *= pole;
        }
        rad.memory = forward * rad.coefficient * (1.0 + rad.feedback) / (pole - rad.feedback);
    }
}

pub struct Burgers {
    history: [f64; 16],
    cursor: usize,
    delay: f64,
}

impl Default for Burgers {
    fn default() -> Self {
        Self {
            history: [0.0; 16],
            cursor: 0,
            delay: 7.0,
        }
    }
}

impl Burgers {
    pub fn step(&mut self, pressure: f64, strength: f64) -> f64 {
        self.history[self.cursor] = pressure;
        let target = (7.0 - strength * pressure).clamp(1.0, 14.0);
        self.delay += (target - self.delay).clamp(-0.349, 0.349);
        let i = self.delay as usize;
        let a = self.history[self.cursor.wrapping_sub(i) & 15];
        let b = self.history[self.cursor.wrapping_sub(i + 1) & 15];
        self.cursor = (self.cursor + 1) & 15;
        a + (b - a) * (self.delay - i as f64)
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Gas {
    pub density: f64,
    pub momentum: f64,
    pub energy: f64,
}

impl Gas {
    pub fn new(density: f64, velocity: f64, pressure: f64) -> Self {
        Self {
            density,
            momentum: density * velocity,
            energy: pressure / (GAMMA - 1.0) + 0.5 * density * velocity * velocity,
        }
    }

    pub fn pressure(self) -> f64 {
        (GAMMA - 1.0) * (self.energy - 0.5 * self.momentum * self.momentum / self.density)
    }

    pub fn velocity(self) -> f64 {
        self.momentum / self.density
    }

    pub fn entropy(self) -> f64 {
        self.pressure().ln() - GAMMA * self.density.ln()
    }

    fn speed(self) -> f64 {
        self.velocity().abs() + (GAMMA * self.pressure() / self.density).sqrt()
    }

    pub fn positive(self) -> bool {
        self.density > 0.0 && self.pressure() > 0.0 && self.energy.is_finite()
    }

    fn flux(self) -> Self {
        let p = self.pressure();
        let u = self.velocity();
        Self {
            density: self.momentum,
            momentum: self.momentum * u + p,
            energy: (self.energy + p) * u,
        }
    }

    fn add_scaled(self, rhs: Self, scale: f64) -> Self {
        Self {
            density: self.density + scale * rhs.density,
            momentum: self.momentum + scale * rhs.momentum,
            energy: self.energy + scale * rhs.energy,
        }
    }

    fn rusanov(a: Self, b: Self, speed: f64) -> Self {
        let sum = a.flux().add_scaled(b.flux(), 1.0);
        let dissipation = a.add_scaled(b, -1.0);
        Self::default()
            .add_scaled(sum, 0.5)
            .add_scaled(dissipation, 0.5 * speed)
    }
}

pub struct Euler {
    pub cells: Vec<Gas>,
    dx: f64,
}

impl Euler {
    pub fn new(cells: Vec<Gas>, dx: f64) -> Self {
        assert!(!cells.is_empty() && dx > 0.0 && cells.iter().all(|g| g.positive()));
        Self { cells, dx }
    }

    /// Conservative shared face flux. The global Rusanov speed and CFL <= 0.45
    /// make the update a convex combination of admissible LF split states.
    /// The boundary states are ghost cells. Return the time actually advanced.
    pub fn step(&mut self, limit: f64, left: Gas, right: Gas) -> f64 {
        let mut speed = left.speed().max(right.speed());
        for cell in &self.cells {
            speed = speed.max(cell.speed());
        }
        let dt = limit.min(0.45 * self.dx / speed);
        let lambda = dt / self.dx;
        let mut previous = Gas::rusanov(left, self.cells[0], speed);
        for i in 0..self.cells.len() {
            let current = self.cells[i];
            let next = self.cells.get(i + 1).copied().unwrap_or(right);
            let flux = Gas::rusanov(current, next, speed);
            self.cells[i] = current.add_scaled(previous.add_scaled(flux, -1.0), lambda);
            previous = flux;
        }
        dt
    }
}
