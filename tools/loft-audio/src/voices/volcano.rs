use std::f64::consts::{PI, TAU};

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

const SLUGS: [(f64, f64); 3] = [(0.15, 1.0), (1.35, 0.73), (2.65, 0.89)];
const SOURCE_SECONDS: f64 = 5.0;

#[derive(Clone, Copy, Default)]
struct EruptionFrame {
    conduit: f64,
    surface: f64,
    ground: f64,
    impact: f64,
}

pub struct Volcano {
    eruption: Vec<EruptionFrame>,
    cursor: usize,
    pub handoff_error: f64,
}

impl Volcano {
    pub fn new(rate: f64, pressure: f64, vent: f64) -> Result<Self, String> {
        // The conduit solve, stochastic source schedule and ballistic flight
        // depend only on the initial reservoir. Bake them at the microstep clock.
        let mut eruption = vec![EruptionFrame::default(); (SOURCE_SECONDS * rate).ceil() as usize];
        let mut handoff_error = 0.0_f64;
        let mut gas = 0x2cecda91;
        let mut fragments = 0x7fafb48d;
        for (at, strength) in SLUGS {
            let upstream = AMBIENT + strength * (pressure - AMBIENT);
            let shock = conduit(rate, upstream, vent);
            if !shock.error.is_finite() || shock.error > 0.02 {
                return Err(format!(
                    "volcanic handoff departs from linear scaling by {:.4}",
                    shock.error
                ));
            }
            handoff_error = handoff_error.max(shock.error);
            // The scene clock is the exterior arrival clock. The slug
            // opens one atmospheric flight time before this cue.
            let arrival = at;
            let frames = &mut eruption[(arrival * rate).round() as usize..];
            let mut crater = Body::new(
                rate,
                [
                    Mode {
                        hz: 29.0,
                        q: 9.0,
                        coupling: 0.43,
                    },
                    Mode {
                        hz: 43.0,
                        q: 11.0,
                        coupling: 0.33,
                    },
                    Mode {
                        hz: 61.0,
                        q: 9.0,
                        coupling: 0.23,
                    },
                    Mode {
                        hz: 89.0,
                        q: 7.0,
                        coupling: 0.10,
                    },
                ],
            );
            for (i, frame) in frames.iter_mut().take((0.72 * rate) as usize).enumerate() {
                let incident = shock.pressure.get(i).copied().unwrap_or(0.0);
                // The outward compression pushes the crater floor. The
                // atmospheric rarefaction frees the load and the floor rings.
                let seismic = crater.step(0.0047 * incident.max(0.0));
                frame.ground += seismic;
                frame.conduit += incident + seismic;
            }
            plume(frames, rate, upstream, vent, shock.surface, &mut gas);

            for _ in 0..7 {
                // Fragments land on the crater floor after a launch and fall.
                let velocity = 1.25 + 3.1 * uniform(&mut fragments);
                let flight = 2.0 * velocity / 9.81;
                let mass = strength * (0.35 + uniform(&mut fragments)).powi(2);
                let start = ((arrival + flight) * rate).round() as usize;
                tephra(
                    &mut eruption[start..],
                    rate,
                    mass * velocity,
                    &mut fragments,
                );
            }
        }

        // Thinning of a Poisson process by the local gas flux. Each event has
        // its own cavity or fracture, so overlapping ruptures add in pressure.
        let mut schedule = 0x88c391ab;
        let mut at = 0.055;
        loop {
            at -= uniform(&mut schedule).ln() / 105.0;
            if at >= 4.55 {
                break;
            }
            let surge = SLUGS
                .iter()
                .map(|(onset, strength)| {
                    let age = at - onset;
                    strength * smooth(age / 0.04) * (-age.max(0.0) / 0.28).exp()
                })
                .sum::<f64>();
            let activity = 1.0 - smooth((at - 3.85) / 0.70);
            let frames = &mut eruption[(at * rate).round() as usize..];
            let draw = 105.0 * uniform(&mut schedule);
            let bubble_rate = activity * (11.0 + 34.0 * surge);
            if draw < bubble_rate {
                let load = (pressure - AMBIENT) / (340_000.0 - AMBIENT);
                bubble(frames, rate, load.sqrt() * (0.53 + 0.65 * surge), &mut gas);
            } else if draw < bubble_rate + activity * 52.0 * surge {
                let strength = 0.04 + 0.45 * uniform(&mut fragments).powi(2);
                snap(frames, rate, strength, &mut fragments);
            }
        }

        Ok(Self {
            eruption,
            cursor: 0,
            handoff_error,
        })
    }

    pub fn step(&mut self, t: f64, progress: f64) -> (f64, AudioSignal, f64) {
        let (conduit, surface, signal, scale) = self.step_split(t, progress);
        (conduit + surface, signal, scale)
    }

    /// Advances the source once and returns interior and exterior pressure at the same clock.
    pub fn step_split(&mut self, _t: f64, progress: f64) -> (f64, f64, AudioSignal, f64) {
        let frame = self.eruption.get(self.cursor).copied().unwrap_or_default();
        self.cursor += 1;
        let fade = smooth((1.0 - progress) * 15.0);
        (
            frame.conduit * fade,
            frame.surface * fade,
            AudioSignal::new(frame.ground.abs(), 0.0, frame.impact),
            1.38,
        )
    }
}

struct ShockTrace {
    pressure: Vec<f64>,
    surface: f64,
    error: f64,
}

fn conduit(rate: f64, pressure: f64, vent: f64) -> ShockTrace {
    let ambient = Gas::new(AIR_DENSITY, 0.0, AMBIENT);
    let dx = 0.019;
    let mut tube = Euler::new(vec![ambient; 72], dx);
    let mut chamber = Chamber::new(0.014, pressure, 780.0);
    let mut trace = Vec::with_capacity((0.035 * rate).ceil() as usize);
    let h = 1.0 / rate;
    let mut phase = 0.0;
    let mut duration = h;
    let stop = 0.035;
    while phase < stop {
        // A gas slug exposes the mouth as its cap ruptures. Liquid reoccupies
        // the throat behind it, cutting off the compact compression pulse.
        let open = smooth(phase / 0.00064) * (1.0 - smooth((phase - 0.0028) / 0.0039));
        let mdot = nozzle(vent * open, chamber.pressure, AMBIENT, chamber.temperature);
        let rho = chamber.mass / chamber.volume;
        let inlet_pressure = AMBIENT + (chamber.pressure - AMBIENT) * open.sqrt();
        // The expanding inlet joins at ambient density when the cap is closed.
        let inlet = Gas::new(
            AIR_DENSITY + (inlet_pressure - AMBIENT) / (GAS_R * chamber.temperature),
            mdot / (rho * vent * 2.4),
            inlet_pressure,
        );
        let dt = tube.step(duration, inlet, ambient);
        let excess = (chamber.pressure - AMBIENT) / (1.0 + GAMMA * dt * mdot / chamber.mass);
        chamber.commit_flow(dt, AMBIENT + excess, mdot / rho);
        duration -= dt;
        phase += dt;
        if duration <= 1e-12 {
            let sample = tube.cells[18].pressure() - AMBIENT;
            trace.push(sample * smooth((stop - phase) / 0.006));
            duration = h;
        }
    }

    // The exterior sees a weak wave at an equal-area hemispherical handoff.
    // Verify two amplitudes against the same conservative exterior solver.
    let mouth = (2.4 * vent / TAU).sqrt();
    let peak = trace.iter().map(|x| x.abs()).fold(0.0_f64, f64::max);
    let surface = mouth * (peak / 65.0).max(1.0);
    let spreading = mouth / surface;
    let error = verify_handoff(&trace, spreading, h);
    // Ambient backfill supplies the signed rarefaction behind the front.
    let relaxation = 1.0 - (-TAU * 82.0 / rate).exp();
    let mut equilibrium = 0.0;
    let pressure = trace
        .into_iter()
        .chain(std::iter::repeat_n(0.0, (0.035 * rate) as usize))
        .map(|p| {
            equilibrium += relaxation * (p - equilibrium);
            (p - equilibrium) * spreading / 115.0
        })
        .collect();
    ShockTrace {
        pressure,
        surface,
        error,
    }
}

fn uniform(seed: &mut u32) -> f64 {
    (0.5 * (1.0 + noise(seed))).max(f64::EPSILON)
}

struct Eddies {
    small: f64,
    large: f64,
}

impl Eddies {
    fn new() -> Self {
        Self {
            small: 0.0,
            large: 0.0,
        }
    }

    fn step(&mut self, fast: f64, slow: f64, seed: &mut u32) -> f64 {
        // Superpose independent eddies. Finite convection and local return
        // flow supply the two time constants of the radiating pressure.
        let eddy = (noise(seed) + noise(seed) + noise(seed) + noise(seed)) * 0.5;
        self.small += fast * (eddy - self.small);
        self.large += slow * (self.small - self.large);
        self.small - self.large
    }
}

fn turnover(hz: f64, rate: f64) -> f64 {
    1.0 - (-TAU * hz / rate).exp()
}

fn plume(
    frames: &mut [EruptionFrame],
    rate: f64,
    pressure: f64,
    vent: f64,
    surface: f64,
    seed: &mut u32,
) {
    let mut reservoir = Chamber::new(0.41, pressure, 780.0);
    let mut core = Eddies::new();
    let mut shear = Eddies::new();
    let control_dt = 32.0 / rate;
    let sonic_ratio = (2.0 / (GAMMA + 1.0)).powf(GAMMA / (GAMMA - 1.0));
    let radiation = AIR_DENSITY * SOUND_SPEED / (TAU * surface * surface);
    let diameter = 2.0 * (vent / PI).sqrt();
    let count = frames.len().min((1.18 * rate) as usize);
    for (block, slice) in frames[..count].chunks_mut(32).enumerate() {
        let t = block as f64 * control_dt;
        let area = vent * smooth((t - 0.008) / 0.047) * (1.0 - smooth((t - 0.29) / 0.87));
        let ratio = AMBIENT / reservoir.pressure;
        let speed = (2.0 * GAMMA / (GAMMA - 1.0)
            * GAS_R
            * reservoir.temperature
            * (1.0 - ratio.powf((GAMMA - 1.0) / GAMMA)))
        .sqrt();
        let mass = nozzle(area, reservoir.pressure, AMBIENT, reservoir.temperature);
        let kinetic_power = 0.5 * mass * speed * speed;
        let density = reservoir.mass / reservoir.volume;
        let next = AMBIENT
            + (reservoir.pressure - AMBIENT) / (1.0 + control_dt * GAMMA * mass / reservoir.mass);
        reservoir.commit_flow(control_dt, next, mass / density);
        let choke = smooth((sonic_ratio - ratio) / 0.16);
        let gain = (0.0042 * radiation * kinetic_power).sqrt() * (0.22 + 0.78 * choke) / 115.0;
        // Strouhal turnover at the vent and in the larger mixing plume.
        let frequency = 0.20 * speed / diameter;
        let core_fast = turnover(0.23 * frequency, rate);
        let core_slow = turnover(0.031 * frequency, rate);
        let shear_fast = turnover(frequency, rate);
        let shear_slow = turnover(0.20 * frequency, rate);
        for frame in slice {
            frame.conduit += gain
                * (core.step(core_fast, core_slow, seed)
                    + 0.76 * shear.step(shear_fast, shear_slow, seed));
        }
    }
}

fn bubble(frames: &mut [EruptionFrame], rate: f64, load: f64, seed: &mut u32) {
    // Minnaert resonance in basaltic melt. As the dome opens its effective
    // radius increases, so the phase integrates 1 / R(t).
    let radius = 0.0067 + 0.0084 * uniform(seed);
    let pressure = 240_000.0;
    let frequency = (3.0 * GAMMA * pressure / 2500.0_f64).sqrt() / (TAU * radius);
    let lifetime = 0.015 + 0.025 * uniform(seed);
    let expansion = 0.50 / lifetime;
    let wet_gain = load * (0.040 + 3.0 * radius);
    let tear_lifetime = 0.003 + 0.007 * uniform(seed);
    let mut gas = Eddies::new();
    let fast = turnover(5500.0, rate);
    let slow = turnover(1200.0, rate);
    for (i, frame) in frames
        .iter_mut()
        .take((lifetime * rate).ceil() as usize)
        .enumerate()
    {
        let t = i as f64 / rate;
        let phase = TAU * frequency / expansion * (expansion * t).ln_1p();
        let envelope =
            smooth(t / 0.00065) * (-3.6 * t / lifetime).exp() * smooth((lifetime - t) / 0.003);
        let tear = (t / tear_lifetime).min(1.0);
        let gas_pressure =
            0.095 * load * smooth(t / 0.00028) * (1.0 - tear).powi(3) * gas.step(fast, slow, seed);
        frame.conduit += wet_gain * envelope * phase.sin() + gas_pressure;
    }
}

fn snap(frames: &mut [EruptionFrame], rate: f64, strength: f64, seed: &mut u32) {
    let lifetime = 0.001 + 0.003 * uniform(seed);
    let frequency = 1500.0 + 5500.0 * uniform(seed);
    let mut crack = Body::new(
        rate,
        [
            Mode {
                hz: frequency,
                q: 0.95 + 0.47 * frequency * lifetime,
                coupling: 0.76,
            },
            Mode {
                hz: 0.73 * frequency,
                q: 0.74 + 0.32 * frequency * lifetime,
                coupling: 0.30,
            },
        ],
    );
    let width = rate / (3.5 * frequency);
    for (i, frame) in frames
        .iter_mut()
        .take((1.8 * lifetime * rate).ceil() as usize)
        .enumerate()
    {
        let u = (i as f64 / width).min(1.0);
        let contact = (PI * u).sin();
        let pressure = strength
            * crack.step(contact * contact)
            * smooth((1.8 * lifetime - i as f64 / rate) / 0.00075);
        frame.surface += pressure;
        frame.impact += pressure.abs();
    }
}

fn tephra(frames: &mut [EruptionFrame], rate: f64, momentum: f64, seed: &mut u32) {
    let mut bed = Body::new(
        rate,
        [
            Mode {
                hz: 48.0,
                q: 2.5,
                coupling: 0.32,
            },
            Mode {
                hz: 73.0,
                q: 1.9,
                coupling: 0.22,
            },
            Mode {
                hz: 98.0,
                q: 1.4,
                coupling: 0.14,
            },
        ],
    );
    let mut scoria = Eddies::new();
    let fast = turnover(4500.0, rate);
    let slow = turnover(600.0, rate);
    let width = 0.003 + 0.0016 * momentum.sqrt();
    let strength = momentum.sqrt();
    for (i, frame) in frames.iter_mut().take((0.09 * rate) as usize).enumerate() {
        let t = i as f64 / rate;
        let contact = (PI * (t / width).min(1.0)).sin();
        let surface =
            bed.step(0.0000055 * strength / width * contact * contact) * smooth((0.09 - t) / 0.015);
        let broken = 0.041
            * strength
            * smooth(t / 0.0005)
            * (-t / 0.0052).exp()
            * scoria.step(fast, slow, seed);
        frame.surface += surface + broken;
        frame.ground += surface;
        frame.impact += contact * contact * strength;
    }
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
