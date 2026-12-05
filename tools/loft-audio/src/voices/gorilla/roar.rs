//! A two-valve larynx feeding a moving oral tract and paired ventricular sacs.
//! SI units throughout. The observer is one metre from the radiating surfaces.
use std::f64::consts::{PI, TAU};

use crate::{
    AudioSignal, noise,
    primitives::{chamber::AIR_DENSITY, junction::Load},
    smooth,
    tier2::PoseIr,
};

const THORACIC_AIR_STIFFNESS_FRACTION: f64 = 0.90;

/// A damped second-order mode, with unity static displacement response.
/// Symplectic Euler, implicit in the viscous force. The fastest mode at
/// the lowest microstep rate has omega * dt < 0.44.
#[derive(Default)]
struct Mode {
    x: f64,
    v: f64,
    omega2: f64,
    mobility: f64,
}

impl Mode {
    fn tune(&mut self, dt: f64, hz: f64, bandwidth: f64) {
        self.omega2 = (TAU * hz).powi(2);
        self.mobility = 1.0 / (1.0 + dt * TAU * bandwidth);
    }

    fn step(&mut self, dt: f64, drive: f64) {
        self.v = (self.v + dt * self.omega2 * (drive - self.x)) * self.mobility;
        self.x += dt * self.v;
    }
}

/// Paired lips of a fold reduced to a medial half-gap and its velocity.
/// A travelling mucosal wave makes the lower and upper edges lead and lag
/// the centre by tau*v (Titze, JASA 1988, doi:10.1121/1.395910).
/// The taper changes sign on closure, allowing lung work to sustain motion.
#[derive(Default)]
struct Fold {
    x: f64,
    v: f64,
}

impl Fold {
    fn step(&mut self, dt: f64, omega: f64, rest: f64, pressure: f64, eddy: f64, area_mass: f64) {
        let gap = rest + self.x;
        let lag = 0.00085 * self.v;
        let taper = lag / (0.000085 + gap.abs() + lag.abs());
        let overlap = (-gap).max(0.0);
        let contact = 3.2 * omega * omega * overlap;
        let force_mass = area_mass * pressure * (0.10 + 1.65 * taper + eddy);
        let drag = omega * (0.16 + 0.30 * overlap / 0.00018);
        self.v =
            (self.v + dt * (force_mass + contact - omega * omega * self.x)) / (1.0 + dt * drag);
        self.x += dt * self.v;
    }
}

/// Finite correlation time of a convected eddy. Normalise its variance as the
/// microstep rate changes. The random variable acts on tissue or on jet area.
struct Eddy {
    state: f64,
    memory: f64,
    gain: f64,
}

impl Eddy {
    fn new(dt: f64, tau: f64) -> Self {
        let memory = (-dt / tau).exp();
        Self {
            state: 0.0,
            memory,
            gain: (3.0 * (1.0 - memory * memory)).sqrt(),
        }
    }

    fn step(&mut self, seed: &mut u32) -> f64 {
        self.state = self.memory * self.state + self.gain * noise(seed);
        self.state
    }
}

/// Neck air slug, compressible cavity and a radiating patch of its wall.
/// The same patch area turns cavity pressure into force and wall speed into
/// displaced volume. Eliminate the three backward-Euler equations once so
/// the pocket sees a single affine flow port for the next microstep.
struct Sac {
    pressure: f64,
    flow: f64,
    x: f64,
    v: f64,
    area: f64,
    stiffness: f64,
    mass_rate: f64,
    wall_mobility: f64,
    air_impedance: f64,
    pressure_memory: f64,
    neck_mass_rate: f64,
    admittance: f64,
}

impl Sac {
    fn new(dt: f64, volume: f64, neck: f64, fraction: f64) -> Self {
        let area = 0.024 * fraction;
        let mass = 0.13 * fraction;
        let stiffness = mass * (TAU * 177.0).powi(2);
        let mass_rate = mass / dt;
        let wall_mobility = 1.0 / (mass_rate + mass * TAU * 107.0 + stiffness * dt);
        let compliance = volume / (AIR_DENSITY * 343.0_f64.powi(2));
        let inertance = AIR_DENSITY * 0.047 / neck;
        let resistance = (inertance / compliance).sqrt() / 3.2;
        let pressure_memory = 1.0 / (1.0 + dt / compliance * area * area * wall_mobility);
        let air_impedance = dt / compliance * pressure_memory;
        let neck_mass_rate = inertance / dt;
        Self {
            pressure: 0.0,
            flow: 0.0,
            x: 0.0,
            v: 0.0,
            area,
            stiffness,
            mass_rate,
            wall_mobility,
            air_impedance,
            pressure_memory,
            neck_mass_rate,
            admittance: 1.0 / (neck_mass_rate + resistance + air_impedance),
        }
    }

    fn free_state(&self) -> (f64, f64) {
        let v = self.wall_mobility * (self.mass_rate * self.v - self.stiffness * self.x);
        (
            v,
            self.pressure_memory * self.pressure - self.air_impedance * self.area * v,
        )
    }

    fn flow_at_zero_pressure(&self, free_pressure: f64) -> f64 {
        self.admittance * (self.neck_mass_rate * self.flow - free_pressure)
    }

    fn advance(&mut self, dt: f64, free: (f64, f64), flow: f64) -> f64 {
        self.flow = flow;
        self.pressure = free.1 + self.air_impedance * flow;
        let v = free.0 + self.wall_mobility * self.area * self.pressure;
        let volume_acceleration = self.area * (v - self.v) / dt;
        self.v = v;
        self.x += dt * v;
        // A wall patch radiates into the half-space outside the torso.
        AIR_DENSITY / TAU * volume_acceleration
    }
}

/// Viscous slit resistance in series with a separated Bernoulli jet.
struct Slit {
    linear: f64,
    quadratic: f64,
}

impl Slit {
    fn new(half_gap: f64, depth: f64, cd: f64, port_impedance: f64) -> Self {
        let height = 2.0 * half_gap;
        let area = 0.032 * height;
        Self {
            linear: 12.0 * 1.82e-5 * depth / (area * height * height) + port_impedance,
            quadratic: AIR_DENSITY / (2.0 * (cd * area).powi(2)),
        }
    }

    fn flow(&self, pressure: f64) -> (f64, f64) {
        let slope = (self.linear.powi(2) + 4.0 * self.quadratic * pressure.abs()).sqrt();
        (2.0 * pressure / (self.linear + slope), 1.0 / slope)
    }
}

fn pocket_pressure(
    last: f64,
    storage: f64,
    history: f64,
    (inlet, upstream): (&Slit, f64),
    (outlet, downstream): (&Slit, f64),
) -> f64 {
    // Monotone scalar continuity equation. Pressure is bracketed by the
    // two airway ports and the no-flow pocket pressure. Bisection keeps a
    // Newton proposal inside that bracket on sudden glottal re-opening.
    let isolated = history / storage;
    let mut lo = isolated.min(upstream).min(downstream);
    let mut hi = isolated.max(upstream).max(downstream);
    let mut p = last.clamp(lo, hi);
    for _ in 0..24 {
        let (incoming, g0) = inlet.flow(upstream - p);
        let (outgoing, g1) = outlet.flow(p - downstream);
        let error = storage * p - history + outgoing - incoming;
        if error.abs() < 1e-11 {
            break;
        }
        if error > 0.0 {
            hi = p;
        } else {
            lo = p;
        }
        let proposal = p - error / (storage + g0 + g1);
        p = if proposal > lo && proposal < hi {
            proposal
        } else {
            (lo + hi) * 0.5
        };
    }
    p
}

enum Mouth {
    Oral([Mode; 3]),
    Baked(PoseIr),
}

impl Mouth {
    fn pose(&mut self, dt: f64, jaw: f64) {
        match self {
            Self::Oral(m) => {
                // Reduced modes of the 214 mm tract. Interpolate their measured
                // anatomical targets as the oral cavity opens through the breath.
                m[0].tune(dt, 432.0 + 121.0 * jaw, 57.0 + 18.0 * jaw);
                m[1].tune(dt, 1350.0 - 130.0 * jaw, 88.0 + 32.0 * jaw);
                m[2].tune(dt, 2040.0 + 115.0 * jaw, 195.0);
            }
            Self::Baked(ir) => ir.pose(jaw, 0.9),
        }
    }

    fn load(&self) -> Load {
        match self {
            // Modal expansion of the glottal driving-point impedance of a
            // closed/open tube. All collocated residues are positive.
            Self::Oral(m) => Load {
                free_pressure: 2.0 * AIR_DENSITY * 343.0_f64.powi(2) / (0.214 * 0.0028)
                    * m.iter().map(|r| r.v / r.omega2).sum::<f64>(),
                impedance: 12_000.0,
            },
            Self::Baked(ir) => ir.load(),
        }
    }

    fn radiate(&mut self, dt: f64, load: Load, flow: f64) -> f64 {
        match self {
            Self::Oral(m) => {
                for r in &mut *m {
                    r.step(dt, flow);
                }
                // Alternating mode shapes at the lips. Pressure of a compact
                // monopole at 1 m follows lip volume acceleration.
                AIR_DENSITY / (4.0 * PI) * (1.27 * m[0].v - 0.34 * m[1].v + 0.245 * m[2].v)
            }
            Self::Baked(ir) => ir.advance_flow(load, flow),
        }
    }
}

pub(super) struct Roar {
    dt: f64,
    max_pressure: f64,
    tick: u32,
    supply: f64,
    pressure: f64,
    lung_wall: Mode,
    lung_ac_pressure: f64,
    inlet_flow: f64,
    outlet_flow: f64,
    omega: [f64; 2],
    folds: [Fold; 2],
    sacs: [Sac; 2],
    pocket: f64,
    jet: Eddy,
    wake: Eddy,
    seed: u32,
    mouth: Mouth,
}

impl Roar {
    pub(super) fn new(rate: u32, pressure: f64, volume: f64, ir: Option<PoseIr>) -> Self {
        let dt = 1.0 / f64::from(rate);
        let sacs = [(0.54, 0.00072), (0.46, 0.00105)]
            .map(|(fraction, neck)| Sac::new(dt, volume * fraction, neck, fraction));
        let mut lung_wall = Mode::default();
        lung_wall.tune(dt, 195.0, 195.0 / 2.6);
        Self {
            dt,
            max_pressure: pressure,
            tick: 0,
            supply: 0.0,
            pressure: 0.0,
            lung_ac_pressure: 0.0,
            lung_wall,
            inlet_flow: 0.0,
            outlet_flow: 0.0,
            omega: [0.0; 2],
            folds: Default::default(),
            sacs,
            pocket: 0.0,
            jet: Eddy::new(dt, 0.00048),
            wake: Eddy::new(dt, 0.0037),
            seed: 0xa0391ad7,
            mouth: match ir {
                Some(ir) => Mouth::Baked(ir),
                None => Mouth::Oral(Default::default()),
            },
        }
    }

    fn pose(&mut self, age: f64) {
        let lean = smooth((age - 0.13) / 0.81);
        let fall = smooth((age - 0.94) / 1.20);
        let attack = smooth(age / 0.165);
        let release = 1.0 - smooth((age - 1.72) / 0.68);
        let effort = attack * (0.42 + 0.58 * lean - 0.39 * fall) * release;
        self.supply = self.max_pressure * effort;
        self.omega = [
            86.0 - 28.0 * lean - 16.0 * fall,
            55.0 - 15.0 * lean - 7.0 * fall,
        ]
        .map(|hz| TAU * hz);
        let jaw = 0.12 + 0.84 * effort * (0.36 + 0.64 * lean);
        self.mouth.pose(self.dt, jaw);
    }

    pub(super) fn step(&mut self, age: f64) -> (f64, AudioSignal) {
        if age < 0.0 {
            return (0.0, AudioSignal::default());
        }
        let dt = self.dt;
        if self.tick & 31 == 0 {
            self.pose(age);
        }
        self.tick = self.tick.wrapping_add(1);
        self.pressure += dt / (0.012 + dt) * (self.supply - self.pressure);
        let wake = self.wake.step(&mut self.seed);
        let jet = self.jet.step(&mut self.seed);
        let rest = [0.000060, 0.00019];
        // Small posterior passages remain between the cartilage tips when
        // the membranous edges meet. Separated flow fluctuates at the slit.
        let gaps = [0.000055, 0.00027];
        let gap = |i: usize| {
            gaps[i] + (rest[i] + self.folds[i].x - 0.00035 * self.folds[i].v.abs()).max(0.0)
        };
        let load = self.mouth.load();
        // Effective discharge includes unresolved variation of the slit area.
        let cd = 0.72 + 0.48 * jet / (1.0 + jet.abs());
        // A subglottal and an epilaryngeal air column carry momentum
        // across closure. Freeze their coefficients for this microstep.
        let lower = AIR_DENSITY * 0.035 / (0.00014 * dt);
        let upper = AIR_DENSITY * 0.028 / (0.00009 * dt);
        let lung = self.pressure + self.lung_ac_pressure;
        let upstream = lung + lower * self.inlet_flow;
        let downstream = load.free_pressure - upper * self.outlet_flow;
        let inlet = Slit::new(gap(0), 0.0025, cd, lower);
        let outlet = Slit::new(gap(1), 0.004, cd, load.impedance + upper);
        let free = self.sacs.each_ref().map(Sac::free_state);
        let q0: [f64; 2] = std::array::from_fn(|i| self.sacs[i].flow_at_zero_pressure(free[i].1));

        // Narrow lateral entrances act as area transformers. Both pressure
        // into a sac and returning flow into the pocket use the same ratio.
        let opening: f64 = 0.65;
        let compliance_rate = 0.000010 / (AIR_DENSITY * 343.0_f64.powi(2) * dt);
        let storage =
            compliance_rate + opening.powi(2) * (self.sacs[0].admittance + self.sacs[1].admittance);
        let history = compliance_rate * self.pocket - opening * (q0[0] + q0[1]);
        let p = pocket_pressure(
            self.pocket,
            storage,
            history,
            (&inlet, upstream),
            (&outlet, downstream),
        );
        self.pocket = p;
        let (flow, _) = outlet.flow(p - downstream);
        let inlet_flow = inlet.flow(upstream - p).0;
        let lower_drop = lung - p - lower * (inlet_flow - self.inlet_flow);
        let upper_drop = p - load.pressure(flow) - upper * (flow - self.outlet_flow);
        self.inlet_flow = inlet_flow;
        self.outlet_flow = flow;
        self.folds[0].step(
            dt,
            self.omega[0],
            rest[0],
            lower_drop,
            0.33 * wake + 0.11 * jet,
            0.000058 / 0.0016,
        );
        self.folds[1].step(
            dt,
            self.omega[1],
            rest[1],
            upper_drop,
            0.38 * wake - 0.16 * jet,
            0.000090 / 0.0032,
        );
        let mouth = self.mouth.radiate(dt, load, flow);

        // C*p' = -Q - A*v and M*v' + R*v + K*x = A*p. Eliminating p
        // gives a second-order transfer from inlet flow to inward wall
        // volume velocity, with participation A²/(A² + K*C). Restore
        // mean pressure through the slow respiratory supply resistance.
        let compliance = 0.014 / (AIR_DENSITY * 343.0_f64.powi(2));
        let thoracic_flow = inlet_flow + compliance * self.lung_ac_pressure / 0.022;
        self.lung_wall.step(dt, thoracic_flow);
        self.lung_ac_pressure -=
            dt / compliance * (thoracic_flow - THORACIC_AIR_STIFFNESS_FRACTION * self.lung_wall.x);
        let lung_radiation =
            -AIR_DENSITY / TAU * THORACIC_AIR_STIFFNESS_FRACTION * self.lung_wall.v;

        let mut chest = 0.0;
        for (i, sac) in self.sacs.iter_mut().enumerate() {
            chest += sac.advance(dt, free[i], q0[i] + sac.admittance * opening * p);
        }
        let sac_pressure = 0.54 * self.sacs[0].pressure + 0.46 * self.sacs[1].pressure;
        let signal = AudioSignal::new(
            sac_pressure.abs() / (opening * self.max_pressure),
            mouth.abs() / 0.32,
            0.0,
        );
        (mouth + chest + lung_radiation, signal)
    }
}
