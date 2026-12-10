use std::f64::consts::TAU;

use crate::{
    AudioSignal,
    primitives::{
        body::{Body, Mode},
        chamber::{AIR_DENSITY, AMBIENT, Chamber},
        junction::Load,
        waveguide::Tract,
    },
    smooth,
};

const PISTON_STEPS: usize = 2048;
const INTAKE_AREA: f64 = 0.00165;
const CARBON: [Mode; 3] = [
    Mode {
        hz: 167.0,
        q: 3.5,
        coupling: 0.030,
    },
    Mode {
        hz: 417.0,
        q: 7.7,
        coupling: 0.021,
    },
    Mode {
        hz: 927.0,
        q: 13.0,
        coupling: 0.014,
    },
];

struct Itb {
    stub: Chamber,
    duct: Tract<1>,
}

impl Itb {
    fn new(rate: f64) -> Self {
        Self {
            stub: Chamber::new(0.000078, AMBIENT, 298.0),
            duct: Tract::new(rate, 0.127, [INTAKE_AREA], None),
        }
    }
}

struct Cylinder {
    gas: Chamber,
    intake: Itb,
    exhaust: Tract<1>,
    phase_offset: f64,
    temperature_factor: f64,
}

pub struct Engine {
    cylinder: [Cylinder; 6],
    piston: Vec<[f64; 2]>,
    count: usize,
    dt: f64,
    cycle: f64,
    rpm: f64,
    heat: f64,
    cockpit: Body<3>,
    closed_trim: f64,
    exhaust_trim: f64,
    panel_trim: f64,
}

impl Engine {
    pub fn new(rate: f64, rpm: f64, heat: f64, count: usize) -> Self {
        assert!(matches!(count, 4 | 6));
        let piston: Vec<_> = (0..=PISTON_STEPS)
            .map(|i| {
                let v = volume(i as f64 / PISTON_STEPS as f64);
                [v, (0.000055 / v).powf(0.4)]
            })
            .collect();
        Self {
            cylinder: std::array::from_fn(|i| {
                let phase_offset = (i as f64 / count as f64).fract();
                let [v, temperature_factor] = piston_at(&piston, phase_offset);
                Cylinder {
                    gas: Chamber::new(v, AMBIENT, 306.0),
                    intake: Itb::new(rate),
                    exhaust: Tract::new(
                        rate,
                        0.36 + 0.026 * (i % 3) as f64,
                        [0.0018 + 0.00012 * (i % 3) as f64],
                        None,
                    ),
                    phase_offset,
                    temperature_factor,
                }
            }),
            piston,
            count,
            dt: 1.0 / rate,
            cycle: 0.0,
            rpm,
            heat,
            cockpit: Body::new(rate, CARBON),
            closed_trim: 0.0,
            exhaust_trim: 0.0,
            panel_trim: 0.0,
        }
    }

    pub fn step(&mut self, progress: f64) -> (f64, AudioSignal, f64) {
        let gas_pedal =
            0.37 + 0.58 * smooth(progress * 1.9) - 0.64 * smooth((progress - 0.81) * 5.3);
        let rpm = self.rpm * (0.47 + 0.53 * smooth(progress * 1.36));
        let phase_step = self.dt * rpm / 120.0;
        let mut intake_sound = 0.0;
        let mut exhaust_sound = 0.0;
        let mut wall_drive = 0.0;
        for cyl in &mut self.cylinder[..self.count] {
            let mut phase = self.cycle + cyl.phase_offset;
            phase -= f64::from(u8::from(phase >= 1.0));
            let [volume, temperature_factor] = piston_at(&self.piston, phase);
            // Taking the ratio of the same periodic map at successive
            // positions telescopes, so a closed adiabatic cycle cannot drift.
            cyl.gas
                .move_piston_mapped(volume, temperature_factor / cyl.temperature_factor);
            cyl.temperature_factor = temperature_factor;
            let burn = cam(phase, 0.485, 0.555) * phase_step * self.heat * gas_pedal * 32.0;
            let p_cyl = cyl.gas.pressure + 0.4 * burn / cyl.gas.volume - AMBIENT;
            let p_stub = cyl.intake.stub.pressure - AMBIENT;
            let intake = cyl.intake.duct.load();
            let exhaust = cyl.exhaust.load();

            let gi = conductance(0.00038 * cam(phase, 0.0, 0.27), p_stub - p_cyl);
            let gt = conductance(0.00052 * gas_pedal, p_stub - intake.free_pressure);
            let ge = conductance(
                0.00034 * cam(phase, 0.69, 0.995),
                p_cyl - exhaust.free_pressure,
            );
            let (pc, ps, qi, qe, qt) = couple_ports(
                p_cyl,
                p_stub,
                cyl.gas.compliance() / self.dt,
                cyl.intake.stub.compliance() / self.dt,
                intake,
                exhaust,
                [gi, gt, ge],
            );
            cyl.intake.stub.commit_flow(self.dt, AMBIENT + ps, qt + qi);
            cyl.gas.commit_flow(self.dt, AMBIENT + pc, qe - qi);
            intake_sound += cyl.intake.duct.advance(qt);
            exhaust_sound += cyl.exhaust.advance(qe);
            wall_drive += qe - 0.22 * qi;
        }
        self.cycle += phase_step;
        if self.cycle >= 1.0 {
            self.cycle -= 1.0;
        }
        // Outlet pressure is differentiated by the radiation termination.
        // Very slow mean removal also prevents a static cabin pressure bias.
        self.closed_trim += 0.0009 * (intake_sound - self.closed_trim);
        self.exhaust_trim += 0.0009 * (exhaust_sound - self.exhaust_trim);
        let panel = self.cockpit.step(wall_drive * 100.0);
        // Static panel deflection does not radiate into the cockpit.
        self.panel_trim += 0.0012 * (panel - self.panel_trim);
        let pass = (progress - 0.65) * 8.0;
        let fade =
            smooth(progress * 38.0) * smooth((0.99 - progress) * 17.0) / (1.0 + pass * pass).sqrt();
        let mono = fade
            * ((intake_sound - self.closed_trim) / 54_000.0
                + (exhaust_sound - self.exhaust_trim) / 34_000.0
                + 0.065 * (panel - self.panel_trim));
        (
            mono,
            AudioSignal::default(),
            -1.29 + 0.34 * smooth(progress),
        )
    }
}

#[inline]
fn piston_at(table: &[[f64; 2]], phase: f64) -> [f64; 2] {
    let index = phase * PISTON_STEPS as f64;
    let i = index as usize;
    let u = index - i as f64;
    let [a, b] = table[i];
    let [c, d] = table[i + 1];
    [a + u * (c - a), b + u * (d - b)]
}

fn volume(phase: f64) -> f64 {
    let (sin, cos) = (2.0 * TAU * phase).sin_cos();
    let ratio = 3.55;
    let travel = 0.5 * (1.0 - cos + ratio - (ratio * ratio - sin * sin).sqrt());
    0.000055 + 0.00046 * travel
}

#[inline]
fn cam(phase: f64, open: f64, close: f64) -> f64 {
    if phase <= open || phase >= close {
        return 0.0;
    }
    let u = (phase - open) / (close - open);
    let s = 4.0 * u * (1.0 - u);
    s * s * s * (2.5 - 1.5 * s)
}

fn conductance(area: f64, pressure: f64) -> f64 {
    area / (2.0 * AIR_DENSITY * (72.0 + pressure.abs())).sqrt()
}

/// Simultaneous BE cylinder and ITB-stub update. The wave-digital port
/// conductances already include the same-step characteristic impedance.
#[inline]
fn couple_ports(
    pc: f64,
    ps: f64,
    hc: f64,
    hs: f64,
    intake: Load,
    exhaust: Load,
    [gi, gt, ge]: [f64; 3],
) -> (f64, f64, f64, f64, f64) {
    let gt = gt / (1.0 + gt * intake.impedance);
    let ge = ge / (1.0 + ge * exhaust.impedance);
    let a = hc + ge + gi;
    let b = hs + gt + gi;
    let determinant = a * b - gi * gi;
    let xc = hc * pc + ge * exhaust.free_pressure;
    let xs = hs * ps + gt * intake.free_pressure;
    let inverse = 1.0 / determinant;
    let pc = (b * xc + gi * xs) * inverse;
    let ps = (a * xs + gi * xc) * inverse;
    (
        pc,
        ps,
        gi * (ps - pc),
        ge * (pc - exhaust.free_pressure),
        gt * (ps - intake.free_pressure),
    )
}

pub fn closed_valve_1pa(steps: usize, rate: f64) -> (Vec<f64>, f64) {
    let mut itb = Itb::new(rate);
    itb.duct.seed_nyquist(1.0);
    let mut trace = Vec::with_capacity(steps);
    let mut peak_flow = 0.0_f64;
    for _ in 0..steps {
        let load = itb.duct.load();
        let hs = itb.stub.compliance() * rate;
        let (_, ps, _, _, qt) = couple_ports(
            0.0,
            itb.stub.pressure - AMBIENT,
            hs,
            hs,
            load,
            load,
            [0.0; 3],
        );
        trace.push(load.pressure(qt));
        itb.stub.commit_flow(1.0 / rate, AMBIENT + ps, qt);
        itb.duct.advance(qt);
        peak_flow = peak_flow.max(qt.abs());
    }
    (trace, peak_flow)
}
