use crate::{
    AudioSignal, noise,
    primitives::{
        body::{Body, Mode},
        chamber::{AIR_DENSITY, AMBIENT, Chamber, GAMMA, GAS_R},
        valve::nozzle,
        waveguide::{Euler, Gas, SOUND_SPEED},
    },
    smooth,
};

pub struct Volcano {
    blast: Vec<f64>,
    ground: Body<4>,
    stone: super::gorilla::Stone,
    cursor: usize,
    seed: u32,
    pub handoff_error: f64,
}

impl Volcano {
    pub fn new(rate: f64, pressure: f64, vent: f64) -> Result<Self, String> {
        let (blast, handoff_error) = bake(rate, pressure, vent);
        if !handoff_error.is_finite() || handoff_error > 0.02 {
            return Err(format!(
                "volcanic handoff departs from linear scaling by {handoff_error:.4}"
            ));
        }
        Ok(Self {
            blast,
            handoff_error,
            cursor: 0,
            seed: 0x2cecda91,
            ground: Body::new(
                rate,
                [
                    Mode {
                        hz: 22.4,
                        q: 16.0,
                        coupling: 0.030,
                    },
                    Mode {
                        hz: 37.8,
                        q: 18.0,
                        coupling: 0.030,
                    },
                    Mode {
                        hz: 58.1,
                        q: 9.0,
                        coupling: 0.021,
                    },
                    Mode {
                        hz: 87.9,
                        q: 6.0,
                        coupling: 0.016,
                    },
                ],
            ),
            stone: super::gorilla::Stone::new(rate),
        })
    }

    pub fn step(&mut self, t: f64, progress: f64) -> (f64, AudioSignal, f64) {
        let p = self.blast.get(self.cursor).copied().unwrap_or(0.0);
        self.cursor += 1;
        let rumble = smooth(t * 24.0) * (-1.3 * t).exp() * noise(&mut self.seed);
        let ground = self.ground.step(0.15 * p + 0.12 * rumble);
        let mut force = 0.0;
        for hit in [0.77, 0.93, 1.17, 1.47, 1.58, 1.82, 2.11, 2.29] {
            let age = (t - hit) / 0.004;
            if (0.0..1.0).contains(&age) {
                force += 700.0 * (4.0 * age * (1.0 - age)).powi(2) / (1.0 + hit);
            }
        }
        let y = p + ground + 0.81 * self.stone.step(force);
        (
            y * smooth((1.0 - progress) * 15.0),
            AudioSignal::new(ground.abs(), 0.0, force / 800.0),
            1.06,
        )
    }
}

fn bake(rate: f64, pressure: f64, vent: f64) -> (Vec<f64>, f64) {
    let ambient = Gas::new(AIR_DENSITY, 0.0, AMBIENT);
    let dx = 0.038;
    let mut tube = Euler::new(vec![ambient; 96], dx);
    let mut chamber = Chamber::new(0.052, pressure, 780.0);
    let mut p_trace = Vec::with_capacity((0.17 * rate) as usize);
    let mut phase = 0.0_f64;
    let h = 1.0 / rate;
    let mut duration = h;
    let stop = 0.17;
    while phase < stop {
        let area = vent * smooth(phase * 1800.0);
        let mdot = nozzle(
            area,
            chamber.pressure.max(AMBIENT),
            AMBIENT,
            chamber.temperature,
        );
        let rho = chamber.mass / chamber.volume;
        let pressure = AMBIENT + (chamber.pressure - AMBIENT).max(0.0) * (area / vent).sqrt();
        let inlet = Gas::new(
            (pressure / (GAS_R * chamber.temperature)).max(AIR_DENSITY),
            mdot / (rho * vent * 2.4),
            pressure,
        );
        let dt = tube.step(duration, inlet, ambient);
        let fraction = dt * mdot / chamber.mass;
        let next = AMBIENT.max(chamber.pressure / (1.0 + GAMMA * fraction));
        chamber.commit_flow(dt, next, mdot / rho);
        duration -= dt;
        phase += dt;
        if duration <= 1e-12 {
            let sample = tube.cells[74].pressure() - AMBIENT;
            p_trace.push(sample * smooth((stop - phase) * 160.0));
            duration = h;
        }
    }

    // Carry the outgoing spherical wave from the tube interface to a larger
    // radius before using a linear, 3D ray field. Verify the trace at two
    // amplitudes by driving an exterior Euler strip at the handoff pressure.
    // Once the pressure exits the flaring duct, geometric spreading starts
    // at the radius of an equal-area hemispherical mouth around the outlet.
    let source_distance = (2.4 * vent / std::f64::consts::TAU).sqrt();
    let peak = p_trace.iter().map(|x| x.abs()).fold(0.0_f64, f64::max);
    let surface = source_distance * (peak / 65.0).max(1.0);
    let spreading = source_distance / surface;
    let error = verify_handoff(&p_trace, spreading, h);
    let delay = ((surface - source_distance) * rate / SOUND_SPEED).round() as usize;
    let mut result = vec![0.0; delay.max((0.036 * rate) as usize)];
    // Compact-outlet radiation responds to compression followed by a
    // rarefaction as the displaced atmosphere relaxes to ambient. Preserve
    // the shock front, and carry the signed return through the room.
    let release = 1.0 - (-std::f64::consts::TAU * 18.0 / rate).exp();
    let count = (rate * 0.15).ceil() as usize;
    let mut equilibrium = 0.0;
    result.extend(
        p_trace
            .into_iter()
            .chain(std::iter::repeat_n(0.0, count))
            .map(|p| {
                equilibrium += release * (p - equilibrium);
                (p - equilibrium) * spreading / 115.0
            }),
    );
    (result, error)
}

fn verify_handoff(trace: &[f64], scale: f64, h: f64) -> f64 {
    let ambient = Gas::new(AIR_DENSITY, 0.0, AMBIENT);
    let mut weak = Euler::new(vec![ambient; 11], 2.5 * SOUND_SPEED * h);
    let mut strong = Euler::new(vec![ambient; 11], 2.5 * SOUND_SPEED * h);
    let drive = |p: f64| {
        Gas::new(
            AIR_DENSITY + p / SOUND_SPEED.powi(2),
            p / (AIR_DENSITY * SOUND_SPEED),
            AMBIENT + p,
        )
    };
    let mut error = 0.0_f64;
    let mut peak = 0.0_f64;
    for &p in trace {
        weak.step(h, drive(p * scale * 0.5), ambient);
        strong.step(h, drive(p * scale), ambient);
        let a = weak.cells[6].pressure() - AMBIENT;
        let b = strong.cells[6].pressure() - AMBIENT;
        error = error.max((b - 2.0 * a).abs());
        peak = peak.max(b.abs());
    }
    error / peak.max(1e-10)
}

/// Exact Rankine–Hugoniot pair for a right-moving Mach 2 shock.
pub struct Shock {
    pub expected_speed: f64,
    pub measured_speed: f64,
    pub conservative_speed: f64,
    pub entropy_increase: f64,
    pub minima: [f64; 3],
}

pub fn shock_probe(steps: usize) -> Shock {
    let mach: f64 = 2.0;
    let incoming = Gas::new(1.0, 0.0, 1.0);
    let expected = mach * GAMMA.sqrt();
    let ratio = (GAMMA + 1.0) * mach * mach / (2.0 + (GAMMA - 1.0) * mach * mach);
    let pressure = 1.0 + 2.0 * GAMMA / (GAMMA + 1.0) * (mach * mach - 1.0);
    let shocked = Gas::new(ratio, expected * (1.0 - 1.0 / ratio), pressure);
    let origin = (steps / 8 + 64).max(96);
    let cells = origin + (steps / 2 + 128).max(256);
    let mut tube = Euler::new(
        (0..cells)
            .map(|i| if i < origin { shocked } else { incoming })
            .collect(),
        0.01,
    );
    let mut dt = 0.0;
    let mut minima = [incoming.density, incoming.pressure(), incoming.energy];
    for _ in 0..steps {
        dt += tube.step(f64::INFINITY, shocked, incoming);
        for cell in &tube.cells {
            for (min, value) in minima
                .iter_mut()
                .zip([cell.density, cell.pressure(), cell.energy])
            {
                *min = min.min(value);
            }
        }
    }
    let mass_displacement: f64 = tube
        .cells
        .iter()
        .map(|c| (c.density - 1.0) / (ratio - 1.0))
        .sum();
    let conservative = (mass_displacement - origin as f64) * 0.01 / dt;
    let midpoint = 0.5 * (1.0 + pressure);
    let i = tube
        .cells
        .iter()
        .position(|c| c.pressure() < midpoint)
        .unwrap_or(cells - 1)
        .max(1);
    let upper = tube.cells[i - 1].pressure();
    let lower = tube.cells[i].pressure();
    let crossing = i as f64 - 0.5 - (midpoint - lower) / (upper - lower);
    let measured = (crossing - origin as f64) * 0.01 / dt;
    Shock {
        expected_speed: expected,
        measured_speed: measured,
        conservative_speed: conservative,
        entropy_increase: tube.cells[origin / 2].entropy() - tube.cells[cells - 1].entropy(),
        minima,
    }
}
