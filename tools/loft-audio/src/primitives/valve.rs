use super::{
    chamber::{GAMMA, GAS_R},
    junction::Load,
};

#[inline]
pub fn orifice(d: f64, r: f64, k: f64) -> f64 {
    2.0 * d / (r + (r * r + 4.0 * k * d.abs()).sqrt())
}

#[inline]
pub fn hertz(k: f64, penetration: f64) -> f64 {
    let x = penetration.max(0.0);
    k * x * x.sqrt()
}

/// Ideal-gas, isentropic convergent nozzle, positive from upstream to downstream.
pub fn nozzle(area: f64, upstream: f64, downstream: f64, temperature: f64) -> f64 {
    let critical = (2.0 / (GAMMA + 1.0_f64)).powf(GAMMA / (GAMMA - 1.0));
    let ratio = (downstream / upstream).clamp(critical, 1.0);
    area * upstream
        * (2.0 * GAMMA / (GAS_R * temperature * (GAMMA - 1.0))
            * ratio.powf(2.0 / GAMMA)
            * (1.0 - ratio.powf((GAMMA - 1.0) / GAMMA)))
        .sqrt()
}

#[derive(Clone, Copy)]
struct Jet {
    r: f64,
    loss: f64,
    dipole: f64,
}

impl Jet {
    fn new(area: f64, previous_flow: f64, shear: f64, vortex: f64) -> Self {
        if area <= 0.0 {
            return Self {
                r: 0.0,
                loss: 0.0,
                dipole: 0.0,
            };
        }
        // Vena contracta Reynolds number, using the equivalent jet diameter.
        let reynolds = 75_000.0 * previous_flow.abs() / area.sqrt();
        let gate = ((reynolds - 1200.0) / 1800.0).clamp(0.0, 1.0);
        let loss = 0.9 / (area * area) * (1.0 + 0.42 * gate * shear);
        Self {
            r: 8.0 / area,
            loss,
            // The vortex is a signed pressure rise across the jet. Its work
            // is bounded by 0.86 of the quadratic kinetic loss in this step.
            dipole: loss * (0.86 * gate * vortex),
        }
    }

    #[inline]
    fn value(self, d: f64) -> (f64, f64) {
        if self.r == 0.0 {
            return (0.0, 0.0);
        }
        let root = (self.r * self.r + 4.0 * (self.loss - self.dipole) * d.abs()).sqrt();
        (2.0 * d / (self.r + root), 1.0 / root)
    }
}

#[derive(Clone, Copy)]
struct Fold {
    x: f64,
    v: f64,
    mass: f64,
    damping: f64,
    spring: f64,
    collision: f64,
}

impl Fold {
    fn new(mass: f64, damping: f64, spring: f64, collision: f64) -> Self {
        Self {
            x: 0.0,
            v: 0.0,
            mass,
            damping,
            spring,
            collision,
        }
    }

    #[inline]
    fn residual(
        self,
        dt: f64,
        v: f64,
        force_in: f64,
        rest: f64,
        tension: f64,
        drag: f64,
    ) -> (f64, f64) {
        let x = self.x + dt * v;
        let penetration = (-x).max(0.0);
        let root = penetration.sqrt();
        let force = self.mass / dt * (v - self.v)
            + self.damping * drag * v
            + self.spring * tension * (x - rest)
            - self.collision * penetration * root
            - force_in;
        let slope = self.mass / dt
            + self.damping * drag
            + dt * (self.spring * tension + 1.5 * self.collision * root);
        (force, slope)
    }

    fn energy(self, dt: f64, v: f64, rest: f64, tension: f64) -> f64 {
        let x = self.x + dt * v;
        let gap = (-x).max(0.0);
        0.5 * (self.mass * v * v + self.spring * tension * (x - rest).powi(2))
            + 0.4 * self.collision * gap * gap * gap.sqrt()
    }

    fn advance(&mut self, dt: f64, velocity: f64) {
        self.x += dt * velocity;
        self.v = velocity;
    }
}

#[derive(Clone, Copy)]
pub struct LarynxStep {
    pub flow: f64,
    pub lung_flow: f64,
    pub pocket_pressure: f64,
    pub(crate) jet_pressure_pa: f64,
    pub work_slack_j: f64,
}

pub struct Larynx {
    folds: [Fold; 3],
    coupling: f64,
    compliance: f64,
    pressure: f64,
    jet_flow: [f64; 2],
    shear: [f64; 2],
    vortex: [f64; 2],
    separation: [f64; 3],
    flow: f64,
    seed: u32,
}

#[derive(Clone, Copy)]
struct Residual {
    fold: [f64; 3],
    diag: [f64; 3],
    jet: [f64; 2],
    slope: [f64; 2],
    port: [f64; 2],
    q_true: f64,
}

impl Residual {
    fn norm(self) -> f64 {
        self.fold.iter().map(|f| f * f).sum::<f64>()
            + 1e6 * (self.port[0] * self.port[0] + self.port[1] * self.port[1])
    }
}

impl Larynx {
    pub fn new(pocket_volume: f64) -> Self {
        Self {
            folds: [
                Fold::new(0.00160, 0.095, 657.2, 1_850_000.0),
                Fold::new(0.00045, 0.042, 291.1, 900_000.0),
                Fold::new(0.00362, 0.124, 508.0, 1_120_000.0),
            ],
            coupling: 110.0,
            compliance: pocket_volume / (GAMMA * super::chamber::AMBIENT),
            pressure: 0.0,
            jet_flow: [0.0; 2],
            shear: [0.0; 2],
            vortex: [0.0; 2],
            separation: [0.0; 3],
            flow: 0.0,
            seed: 0x3ae81957,
        }
    }

    /// Convex BE mechanics with matched B/B^T. Freeze each aperture and jet
    /// loss for this step, then solve velocities, pocket pressure and load
    /// flow simultaneously. The rest positions are external actuators.
    pub fn step(&mut self, dt: f64, lung: f64, load: Load, rest: [f64; 3]) -> Option<LarynxStep> {
        self.step_with_tension(dt, lung, load, rest, 1.0)
    }

    pub(crate) fn step_with_tension(
        &mut self,
        dt: f64,
        lung: f64,
        load: Load,
        rest: [f64; 3],
        tension: f64,
    ) -> Option<LarynxStep> {
        let gaps = self.folds.map(|f| f.x);
        let [lower, upper, false_fold] = gaps;
        let convergent = 0.5 * (1.0 + ((lower - upper) / 0.00012).tanh());
        let ventricular = 0.5 * (1.0 + ((0.00035 - false_fold) / 0.00018).tanh());
        let slit = 0.064;
        // One frozen transducer serves both force and swept volume, so
        // transducer work cancels for any shape, including contact.
        let exposed = [
            slit * (0.0005 + 0.0046 * convergent),
            slit * (0.0002 + 0.0014 * convergent),
            slit * (0.0006 + 0.0038 * ventricular),
        ];
        let a = std::array::from_fn::<_, 3, _>(|i| {
            // The separation point follows the moving wall with a finite
            // convection delay. Exposure is greater on opening than closing,
            // so mean pressure can feed mucosal motion through the same port.
            let offset = gaps[i] - self.separation[i];
            self.separation[i] += dt / (dt + 0.00075) * offset;
            let opening = offset / (0.00011 + offset.abs());
            exposed[i] * (1.0 + [0.86, 0.60, 0.92][i] * opening)
        });
        let areas = [slit * lower.min(upper), slit * false_fold];
        let jets = std::array::from_fn::<_, 2, _>(|i| {
            let eddy = crate::noise(&mut self.seed);
            self.shear[i] += dt / (dt + 0.00210) * (eddy - self.shear[i]);
            // A convected eddy has a turnover time, and the slower shear
            // state supplies its local mean. Bound the normalized fluctuation.
            self.vortex[i] += dt / (dt + 0.00046) * (eddy - self.vortex[i]);
            let fluctuation = 22.0 * (self.vortex[i] - self.shear[i]);
            let vortex = fluctuation / (1.0 + fluctuation * fluctuation).sqrt();
            Jet::new(areas[i], self.jet_flow[i], self.shear[i], vortex)
        });
        let drag = tension.sqrt();
        let h = self.compliance / dt;
        let c = dt * self.coupling;
        let residual = |y: [f64; 5]| {
            let [v0, v1, v2, p, q] = y;
            let d = [lung - p, p - load.pressure(q)];
            let (j0, g0) = jets[0].value(d[0]);
            let (j1, g1) = jets[1].value(d[1]);
            let (f0, l0) = self.folds[0].residual(dt, v0, a[0] * d[0], rest[0], tension, drag);
            let (f1, l1) = self.folds[1].residual(dt, v1, a[1] * d[0], rest[1], tension, drag);
            let (f2, l2) = self.folds[2].residual(dt, v2, a[2] * d[1], rest[2], 1.0, 1.0);
            let spring = self.coupling * (self.folds[0].x - self.folds[1].x) + c * (v0 - v1);
            let q_true = j0 + a[0] * v0 + a[1] * v1;
            Residual {
                fold: [f0 + spring, f1 - spring, f2],
                diag: [l0 + c, l1 + c, l2],
                jet: [j0, j1],
                slope: [g0, g1],
                port: [h * (p - self.pressure) - q_true + q, q - j1 - a[2] * v2],
                q_true,
            }
        };

        let mut y = [
            self.folds[0].v,
            self.folds[1].v,
            self.folds[2].v,
            self.pressure,
            self.flow,
        ];
        let mut r = residual(y);
        for _ in 0..10 {
            let error = r.norm();
            if error <= 1e-16 {
                break;
            }
            // Eliminate the mechanics block before solving the two port equations.
            let [l0, l1, l2] = r.diag;
            let inv_det = 1.0 / (l0 * l1 - c * c);
            let b0 = (l1 * a[0] + c * a[1]) * inv_det;
            let b1 = (c * a[0] + l0 * a[1]) * inv_det;
            let b2 = a[2] / l2;
            let v0 = -(l1 * r.fold[0] + c * r.fold[1]) * inv_det;
            let v1 = -(c * r.fold[0] + l0 * r.fold[1]) * inv_det;
            let v2 = -r.fold[2] / l2;
            let m = h + r.slope[0] + a[0] * b0 + a[1] * b1;
            let g = r.slope[1] + a[2] * b2;
            let n = 1.0 + g * load.impedance;
            let rhs0 = -r.port[0] + a[0] * v0 + a[1] * v1;
            let rhs1 = -r.port[1] + a[2] * v2;
            let dp = (n * rhs0 - rhs1) / (m * n + g);
            let dq = rhs0 - m * dp;
            let delta = [
                v0 - b0 * dp,
                v1 - b1 * dp,
                v2 + b2 * (dp - load.impedance * dq),
                dp,
                dq,
            ];
            let mut scale = 1.0;
            loop {
                let next = std::array::from_fn(|i| y[i] + scale * delta[i]);
                let candidate = residual(next);
                if candidate.norm() < error {
                    y = next;
                    r = candidate;
                    break;
                }
                scale *= 0.5;
                if scale < 1.0 / 128.0 {
                    return None;
                }
            }
        }
        if r.norm() > 1e-16 || !r.norm().is_finite() {
            return None;
        }

        let [v0, v1, v2, p, q] = y;
        let damping = drag * (self.folds[0].damping * v0 * v0 + self.folds[1].damping * v1 * v1)
            + self.folds[2].damping * v2 * v2;
        let old_extension = self.folds[0].x - self.folds[1].x;
        let new_extension = old_extension + dt * (v0 - v1);
        let mut delta_energy = 0.5
            * (self.compliance * (p * p - self.pressure * self.pressure)
                + self.coupling * (new_extension * new_extension - old_extension * old_extension));
        for i in 0..3 {
            let tension = if i == 2 { 1.0 } else { tension };
            delta_energy += self.folds[i].energy(dt, y[i], rest[i], tension)
                - self.folds[i].energy(0.0, self.folds[i].v, rest[i], tension);
        }
        let vortex_pressure = [
            jets[0].dipole * r.jet[0] * r.jet[0].abs(),
            jets[1].dipole * r.jet[1] * r.jet[1].abs(),
        ];
        let jet_loss = (0..2)
            .map(|i| {
                let q = r.jet[i];
                // Only unrecovered kinetic power and viscous drag dissipate.
                q * (q * (jets[i].r + jets[i].loss * q.abs()) - vortex_pressure[i])
            })
            .sum::<f64>();
        let work = dt * (lung * r.q_true - load.pressure(q) * q - damping - jet_loss);
        let slack = work - delta_energy;
        if slack < -1e-12 * (1.0 + work.abs() + delta_energy.abs()) {
            return None;
        }
        for (fold, velocity) in self.folds.iter_mut().zip(y) {
            fold.advance(dt, velocity);
        }
        self.pressure = p;
        self.jet_flow = r.jet;
        self.flow = q;
        Some(LarynxStep {
            flow: q,
            lung_flow: r.q_true,
            pocket_pressure: p,
            // Effective projected rim area, larger at the exposed vestibule.
            jet_pressure_pa: 0.025 * vortex_pressure[0] + 0.092 * vortex_pressure[1],
            work_slack_j: slack,
        })
    }
}

pub struct BodyCover {
    position: [f64; 2],
    velocity: [f64; 2],
}

impl Default for BodyCover {
    fn default() -> Self {
        Self {
            position: [0.0; 2],
            velocity: [0.0; 2],
        }
    }
}

impl BodyCover {
    /// Driven cover with a compliant body, linear midpoint mechanics and a
    /// smooth aperture. The pitch actuator supplies the oscillation energy.
    pub fn step(&mut self, dt: f64, pitch: f64, phase: f64, lung: f64, load: Load) -> f64 {
        let omega = std::f64::consts::TAU * pitch;
        let stress = omega * omega;
        let drive = 0.00064 * phase.sin();
        let coupling = 0.22 * stress;
        let drag = 0.27 * omega;
        let h = 0.5 * dt;
        let a = 1.0 + h * drag + h * h * (stress + coupling);
        let b = -h * h * coupling;
        let target = [
            self.velocity[0]
                + h * (stress * (drive - self.position[0])
                    + coupling * (self.position[1] - self.position[0])),
            self.velocity[1]
                + h * (stress * (0.25 * drive - self.position[1])
                    + coupling * (self.position[0] - self.position[1])),
        ];
        let inverse = 1.0 / (a * a - b * b);
        let midpoint = [
            (a * target[0] - b * target[1]) * inverse,
            (a * target[1] - b * target[0]) * inverse,
        ];
        for (i, v) in midpoint.into_iter().enumerate() {
            self.position[i] += dt * v;
            self.velocity[i] = 2.0 * v - self.velocity[i];
        }

        let x = self.position[0] + 0.20 * self.position[1] - 0.00006;
        let gap = 0.5 * (x + (x * x + 3e-10).sqrt());
        let area = 0.022 * gap;
        orifice(
            lung - load.free_pressure,
            load.impedance + 8.0 / area,
            0.9 / (area * area),
        )
    }
}
