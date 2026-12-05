#[derive(Clone, Copy, Debug)]
pub struct AcousticPort {
    pub p: f64,
    pub q: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct MechanicalPort {
    pub force: f64,
    pub velocity: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct ThermoPort {
    pub mass_flow: f64,
    pub momentum_flow: f64,
    pub energy_flow: f64,
}

/// h = sqrt(admittance). Incident and reflected waves are power normalized.
#[inline]
pub fn scatter<const N: usize>(incident: [f64; N], h: [f64; N]) -> [f64; N] {
    let mut numerator = 0.0;
    let mut denominator = 0.0;
    for i in 0..N {
        numerator += h[i] * incident[i];
        denominator += h[i] * h[i];
    }
    let pressure = 2.0 * numerator / denominator;
    std::array::from_fn(|i| h[i] * pressure - incident[i])
}

pub fn acoustic_tee(incident: [f64; 3], impedance: [f64; 3]) -> [AcousticPort; 3] {
    let h = impedance.map(|z| 1.0 / z.sqrt());
    let b = scatter(incident, h);
    std::array::from_fn(|i| AcousticPort {
        p: (incident[i] + b[i]) / h[i],
        q: (incident[i] - b[i]) * h[i],
    })
}

pub fn fluid_solid(area: f64, pressure: f64, velocity: f64) -> (AcousticPort, MechanicalPort) {
    (
        AcousticPort {
            p: pressure,
            q: area * velocity,
        },
        MechanicalPort {
            force: area * pressure,
            velocity,
        },
    )
}

#[derive(Clone, Copy, Debug)]
pub struct Load {
    pub free_pressure: f64,
    pub impedance: f64,
}

impl Load {
    #[inline]
    pub fn pressure(self, flow: f64) -> f64 {
        self.free_pressure + self.impedance * flow
    }
}
