use super::junction::Load;

pub const AMBIENT: f64 = 101_325.0;
pub const GAMMA: f64 = 1.4;
pub const GAS_R: f64 = 287.05;
pub const AIR_DENSITY: f64 = GAMMA * AMBIENT / (343.0 * 343.0);

#[derive(Clone, Copy)]
pub struct Chamber {
    pub pressure: f64,
    pub volume: f64,
    pub temperature: f64,
    pub mass: f64,
}

impl Chamber {
    pub fn new(volume: f64, pressure: f64, temperature: f64) -> Self {
        Self {
            pressure,
            volume,
            temperature,
            mass: pressure * volume / (GAS_R * temperature),
        }
    }

    pub fn compliance(&self) -> f64 {
        self.volume / (GAMMA * self.pressure)
    }

    /// Exact adiabatic piston work over a prescribed volume move.
    pub fn move_piston(&mut self, volume: f64) {
        let ratio = self.volume / volume;
        let temperature_ratio = ratio.powf(GAMMA - 1.0);
        self.move_piston_mapped(volume, temperature_ratio);
    }

    /// Apply prepared adiabatic kinematics from a periodic piston curve.
    pub(crate) fn move_piston_mapped(&mut self, volume: f64, temperature_ratio: f64) {
        let ratio = self.volume / volume;
        self.pressure *= ratio * temperature_ratio;
        self.temperature *= temperature_ratio;
        self.volume = volume;
    }

    /// Newton-free BE affine port. Conductance is a frozen nonnegative secant
    /// over this step. Heat is the supplied energy in joules over the step.
    pub fn step(&mut self, dt: f64, reservoir: f64, conductance: f64, heat: f64) -> f64 {
        let h = self.compliance() / dt;
        let predictor = self.pressure + (GAMMA - 1.0) * heat / self.volume;
        let pressure = (h * predictor + conductance * reservoir) / (h + conductance);
        let flow = conductance * (pressure - reservoir);
        self.commit_flow(dt, pressure, flow);
        flow
    }

    /// Outgoing volume flow is measured at the old cell density. BE outflow
    /// uses the final mass for the sink, keeping even a stiff vent positive.
    pub fn commit_flow(&mut self, dt: f64, pressure: f64, flow: f64) {
        let fraction = dt * flow / self.volume;
        self.mass = if fraction >= 0.0 {
            self.mass / (1.0 + fraction)
        } else {
            self.mass * (1.0 - fraction)
        };
        self.pressure = pressure;
        self.temperature = pressure * self.volume / (GAS_R * self.mass);
    }
}

pub struct Helmholtz {
    pub pressure: f64,
    pub flow: f64,
    compliance: f64,
    inertance: f64,
    resistance: f64,
}

impl Helmholtz {
    pub fn new(volume: f64, neck_area: f64, neck_length: f64, resistance: f64) -> Self {
        Self {
            pressure: 0.0,
            flow: 0.0,
            compliance: volume / (GAMMA * AMBIENT),
            inertance: AIR_DENSITY * neck_length / neck_area,
            resistance,
        }
    }

    pub fn load(&self, dt: f64) -> Load {
        let l = self.inertance / dt;
        Load {
            free_pressure: self.pressure - l * self.flow,
            impedance: l + self.resistance + dt / self.compliance,
        }
    }

    pub fn advance(&mut self, dt: f64, flow: f64) {
        self.flow = flow;
        self.pressure += dt / self.compliance * flow;
    }
}
