//! A great ape's voice, from the lungs to the far field.
//!
//! Lung pressure drives air up the trachea and through the true vocal folds
//! into the laryngeal ventricle. The paired air sacs open off the ventricle
//! through narrow necks, and the ventricular (false) folds form its roof.
//! Above them the pharynx, mouth and lips shape the sound. Sound leaves from
//! two places: the lips, and the thin skin over the inflated sacs.
//!
//! Every tube carries power waves, so each pair of folds is solved against
//! the waves arriving at its two faces in closed form, with no iteration.
//!
//! Nothing here is periodic by construction. The roughness of a roar comes
//! from three things the model contains: a slack right fold that cannot keep
//! time with the left, false folds that open and shut at their own slower
//! rate with the sacs as a reservoir between the two valves, and a turbulent
//! jet that buffets the folds it passes.

use std::f64::consts::{PI, TAU};

use crate::{
    noise,
    primitives::{
        chamber::AIR_DENSITY,
        junction::Load,
        valve::orifice,
        waveguide::{SOUND_SPEED, Tube},
    },
    smooth,
    tier2::PoseIr,
};

const RHO_C: f64 = AIR_DENSITY * SOUND_SPEED;
const VISCOSITY: f64 = 1.85e-5;

/// Both pairs of folds span the same 32 mm of the larynx, front to back.
const FOLD_LENGTH: f64 = 0.032;

/// One lumped piece of one fold.
struct Lump {
    mass: f64,
    spring: f64,
    /// Height of the face that the air presses on, in metres.
    depth: f64,
}

/// One fold of a pair: a lower and an upper lump joined by a shear spring.
struct Tissue {
    lower: Lump,
    upper: Lump,
    shear: f64,
    /// Damping of each lump, in N s/m.
    drag: f64,
}

// The true folds follow the two-mass model of Steinecke and Herzel (1995),
// scaled from a human to a silverback: folds 2.3 times as long, 2.4 times as
// deep and 12.6 times as heavy, tuned to 75 Hz at unit tension.
const TRUE: Tissue = Tissue {
    lower: Lump {
        mass: 1.58e-3,
        spring: 351.0,
        depth: 0.006,
    },
    upper: Lump {
        mass: 3.16e-4,
        spring: 35.1,
        depth: 0.0012,
    },
    shear: 110.0,
    drag: 0.149,
};

// The false folds are the same kind of valve, slack and heavy: 45 Hz.
const FALSE: Tissue = Tissue {
    lower: Lump {
        mass: 1.6e-3,
        spring: 128.0,
        depth: 0.0064,
    },
    upper: Lump {
        mass: 3.2e-4,
        spring: 12.8,
        depth: 0.0016,
    },
    shear: 40.0,
    drag: 0.0905,
};

/// Share of the way a one-pole filter moves toward its input each step.
fn hz(rate: f64, corner: f64) -> f64 {
    1.0 - (-TAU * corner / rate).exp()
}

/// The side of a fold that air leaves. Pressure falls as flow is drawn.
#[derive(Clone, Copy)]
struct Source {
    pressure: f64,
    impedance: f64,
}

#[derive(Clone, Copy)]
struct Passage {
    flow: f64,
    upstream: f64,
    downstream: f64,
    /// Kinetic pressure of the jet at the narrowest point.
    head: f64,
}

/// Low-passed noise scaled to unit variance.
pub(crate) struct Wander {
    state: f64,
    rate: f64,
    unit: f64,
    seed: u32,
}

impl Wander {
    pub(crate) fn new(rate: f64, corner: f64, seed: u32) -> Self {
        let rate = hz(rate, corner);
        Self {
            state: 0.0,
            rate,
            unit: (3.0 * (2.0 - rate) / rate).sqrt(),
            seed,
        }
    }

    pub(crate) fn step(&mut self) -> f64 {
        self.state += self.rate * (noise(&mut self.seed) - self.state);
        self.state * self.unit
    }
}

/// Pressure of the jet's eddies as a share of its kinetic pressure. They
/// sound through the airway as breath.
const GUST: f64 = 0.08;
/// Pressure of the wavering jet on both walls, as the same share.
const FLUTTER: f64 = 1.0;
/// Pressure pulling the folds toward the wall the jet clings to.
const CLING: f64 = 0.3;

/// The air in the slit between two folds.
struct Jet {
    depth: f64,
    flow: f64,
    /// Eddies the size of the slit pass in well under a millisecond.
    eddy: Wander,
    /// The jet clings to one wall, then the other, a few tens of times a second.
    cling: Wander,
    /// Where the jet leaves the wall wavers, and the wall pressure with it.
    flutter: Wander,
}

impl Jet {
    fn new(rate: f64, depth: f64, seed: u32) -> Self {
        Self {
            depth,
            flow: 0.0,
            eddy: Wander::new(rate, 2500.0, seed),
            cling: Wander::new(rate, 45.0, seed ^ 0x5bd1e995),
            flutter: Wander::new(rate, 60.0, seed ^ 0x2545f491),
        }
    }

    /// Flow through a slit of `area` between the waves arriving at its faces.
    /// The air has inertia, drags on the walls, and loses its kinetic energy
    /// where the jet breaks up. Above the critical Reynolds number the jet
    /// sheds eddies whose pressure is a fraction of that kinetic energy, so
    /// all the noise it makes passes through the airway like the voice does.
    fn step(&mut self, dt: f64, area: f64, below: Source, above: Load) -> Passage {
        let eddy = self.eddy.step();
        let narrow = 1.0 / area.max(1e-9);
        let inertia = AIR_DENSITY * self.depth * narrow / dt;
        let drag = 12.0 * VISCOSITY * self.depth * FOLD_LENGTH * FOLD_LENGTH * narrow.powi(3);
        let kinetic = 0.5 * AIR_DENSITY * narrow * narrow;
        let reynolds = 2.0 * AIR_DENSITY * self.flow.abs() / (VISCOSITY * FOLD_LENGTH);
        let turbulent = ((reynolds - 1200.0) / 1800.0).clamp(0.0, 1.0);
        let gust = GUST * turbulent * kinetic * self.flow * self.flow * eddy;
        let flow = orifice(
            below.pressure - above.free_pressure + inertia * self.flow + gust,
            below.impedance + above.impedance + drag + inertia,
            kinetic,
        );
        self.flow = flow;
        Passage {
            flow,
            upstream: below.pressure - below.impedance * flow,
            downstream: above.pressure(flow),
            head: kinetic * flow * flow,
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Mass {
    x: f64,
    v: f64,
}

impl Mass {
    /// `quick` is the time step over the mass. Damping is taken implicitly.
    fn advance(&mut self, dt: f64, quick: f64, drag: f64, force: f64) {
        self.v = (self.v + quick * force) / (1.0 + quick * drag);
        self.x += dt * self.v;
    }
}

/// Stretched tissue stiffens, which bounds how far a fold can be blown. The
/// spring is twice as stiff 2.5 mm from rest.
fn stiffen(x: f64) -> f64 {
    x * (1.0 + 1.6e5 * x * x)
}

/// Wet folds stick where they touch: a fifth of critical damping while pressed.
fn stick(lump: &Lump) -> f64 {
    0.4 * (lump.mass * lump.spring).sqrt()
}

/// Folds are not straight edges. They meet first at one point and zip shut
/// along their length. Edges that would just touch still leave half this
/// area (m²) open, so the closing is soft and a chink always leaks.
const ZIP: f64 = 8.0e-6;

/// How the muscles hold one pair of folds.
#[derive(Clone, Copy, Default)]
pub struct Posture {
    /// Open area between the folds at rest, in m². Negative presses them shut.
    pub rest: f64,
    /// Stiffness relative to the pair's natural setting.
    pub tension: f64,
    /// Stiffness of the right fold relative to the left, at most one.
    pub asymmetry: f64,
}

/// A left and a right fold facing each other across the airway.
struct Folds {
    tissue: &'static Tissue,
    lower: [Mass; 2],
    upper: [Mass; 2],
    /// Damping added to the lower and to the upper lumps while they touch.
    stick: [f64; 2],
    jet: Jet,
}

impl Folds {
    fn new(rate: f64, tissue: &'static Tissue, seed: u32) -> Self {
        Self {
            tissue,
            lower: [Mass::default(); 2],
            upper: [Mass::default(); 2],
            stick: [stick(&tissue.lower), stick(&tissue.upper)],
            jet: Jet::new(rate, tissue.lower.depth + tissue.upper.depth, seed),
        }
    }

    fn gaps(&self, posture: &Posture) -> [f64; 2] {
        [
            posture.rest + FOLD_LENGTH * (self.lower[0].x + self.lower[1].x),
            posture.rest + FOLD_LENGTH * (self.upper[0].x + self.upper[1].x),
        ]
    }

    fn step(&mut self, dt: f64, below: Source, above: Load, posture: &Posture) -> Passage {
        let Tissue {
            lower,
            upper,
            shear,
            drag,
        } = self.tissue;
        let gaps = self.gaps(posture);
        let open = gaps.map(|gap| 0.5 * (gap + (gap * gap + ZIP * ZIP).sqrt()));
        let air = self.jet.step(dt, open[0].min(open[1]), below, above);
        // The jet leaves the wall at the narrowest point. Upstream of it the
        // pressure follows Bernoulli, and downstream it is the pressure above.
        // Folds pressed shut feel only the pressure below, on their underside.
        let pressure = if gaps[0] <= 0.0 {
            [
                air.upstream,
                if gaps[1] > 0.0 { air.downstream } else { 0.0 },
            ]
        } else if gaps[1] <= 0.0 {
            [air.upstream, 0.0]
        } else {
            let narrowing = open[0].min(open[1]) / open[0];
            [
                air.downstream + (air.upstream - air.downstream) * (1.0 - narrowing * narrowing),
                air.downstream,
            ]
        };
        // A jet this fast is turbulent. It buffets both walls together, and
        // the wall it clings to is sucked in while the other is released.
        // The tissue is too heavy to follow fast eddies, so this roughens
        // the timing of the pulses and adds no hiss.
        let flutter = FLUTTER * air.head * self.jet.flutter.step();
        let lean = 3.0 * self.jet.cling.step();
        let cling = CLING * air.head * lean / (1.0 + lean * lean).sqrt();
        let pressed = gaps.map(|gap| gap.min(0.0) / (2.0 * FOLD_LENGTH));
        let tissue_drag = drag * posture.tension.sqrt();
        let damping =
            [0, 1].map(|i| tissue_drag + if pressed[i] < 0.0 { self.stick[i] } else { 0.0 });
        for side in 0..2 {
            // The right fold is slacker and heavier than the left. The two
            // cannot hold one rhythm for long, and that tears the voice.
            let (stiff, light, pull) = if side == 0 {
                (posture.tension, dt, -cling)
            } else {
                (
                    posture.tension * posture.asymmetry,
                    dt * posture.asymmetry,
                    cling,
                )
            };
            let (low, high) = (self.lower[side].x, self.upper[side].x);
            let strain = stiff * shear * (low - high);
            self.lower[side].advance(
                dt,
                light / lower.mass,
                damping[0],
                FOLD_LENGTH * lower.depth * (pressure[0] + flutter + pull)
                    - stiff * lower.spring * (stiffen(low) + 3.0 * pressed[0])
                    - strain,
            );
            self.upper[side].advance(
                dt,
                light / upper.mass,
                damping[1],
                FOLD_LENGTH * upper.depth * (pressure[1] + pull)
                    - stiff * upper.spring * (stiffen(high) + 3.0 * pressed[1])
                    + strain,
            );
        }
        air
    }
}

/// The paired air sacs as one cavity behind two necks, under thin skin.
struct Sacs {
    neck_flow: f64,
    pressure: f64,
    skin_flow: f64,
    skin_volume: f64,
    compliance: f64,
}

/// Two necks of 0.6 cm² and 3 cm effective length, side by side. With 2.2
/// litres of sac they shunt the larynx at 74 Hz and stand out of the way of
/// the mouth resonances above.
const NECK_INERTANCE: f64 = 301.0;
const NECK_RESISTANCE: f64 = 2.0e4;
/// 1,200 cm² of skin weighing 3.6 kg/m², as an acoustic mass. On the air in
/// the sacs it resonates near 240 Hz with a quality of 1.5, which is the
/// chest weight of the roar. Below that the skin follows the flow into the
/// sacs, so the fundamental radiates from the chest however tightly the
/// false folds are squeezed.
const SKIN_INERTANCE: f64 = 30.0;
const SKIN_RESISTANCE: f64 = 3.0e4;
/// The skin's own tension holds it at 61 Hz and sets how far the sacs inflate.
const SKIN_STIFFNESS: f64 = 4.42e6;

impl Sacs {
    fn load(&self, dt: f64) -> Load {
        let inertia = NECK_INERTANCE / dt;
        Load {
            free_pressure: self.pressure
                - inertia * self.neck_flow
                - dt / self.compliance * self.skin_flow,
            impedance: inertia + NECK_RESISTANCE + dt / self.compliance,
        }
    }

    /// Returns the volume acceleration of the skin, which radiates.
    fn advance(&mut self, dt: f64, flow: f64) -> f64 {
        self.neck_flow = flow;
        self.pressure += dt / self.compliance * (flow - self.skin_flow);
        let before = self.skin_flow;
        self.skin_flow = (before
            + dt / SKIN_INERTANCE * (self.pressure - SKIN_STIFFNESS * self.skin_volume))
            / (1.0 + dt * SKIN_RESISTANCE / SKIN_INERTANCE);
        self.skin_volume += dt * self.skin_flow;
        (self.skin_flow - before) / dt
    }
}

/// A piston in a baffle as a resistance beside an inertance (Flanagan).
#[derive(Default)]
struct Lips {
    feed: [f64; 2],
    back: f64,
    input: f64,
    output: f64,
    /// Seconds. Lip pressure over this time is the mouth's volume acceleration.
    inertance_time: f64,
}

impl Lips {
    fn open(&mut self, rate: f64, area: f64) {
        const RESISTANCE: f64 = 128.0 / (9.0 * PI * PI);
        self.inertance_time = 8.0 * (area / PI).sqrt() / (3.0 * PI * SOUND_SPEED);
        let k = 2.0 * rate * self.inertance_time;
        let scale = 1.0 / (k * (RESISTANCE + 1.0) + RESISTANCE);
        self.feed = [
            (k * (RESISTANCE - 1.0) - RESISTANCE) * scale,
            -(k * (RESISTANCE - 1.0) + RESISTANCE) * scale,
        ];
        self.back = (RESISTANCE - k * (RESISTANCE + 1.0)) * scale;
    }

    fn reflect(&mut self, incident: f64) -> f64 {
        let reflected =
            self.feed[0] * incident + self.feed[1] * self.input - self.back * self.output;
        self.input = incident;
        self.output = reflected;
        reflected
    }
}

/// False folds to lips, in metres.
const BORE_LENGTH: f64 = 0.205;

/// The airway above the false folds, in sections one sample long.
struct Bore {
    rate: f64,
    forward: Vec<f64>,
    backward: Vec<f64>,
    scratch: [Vec<f64>; 2],
    /// How far each section is pharynx, mouth, and lip flare, each 0 to 1.
    shape: Vec<[f64; 3]>,
    /// Square root of each section's admittance.
    h: Vec<f64>,
    reflection: Vec<f64>,
    transmission: Vec<f64>,
    lips: Lips,
    softness: f64,
}

impl Bore {
    fn new(rate: f64) -> Self {
        let sections = (BORE_LENGTH * rate / SOUND_SPEED).round().max(2.0) as usize;
        let mut bore = Self {
            rate,
            forward: vec![0.0; sections],
            backward: vec![0.0; sections],
            scratch: [vec![0.0; sections], vec![0.0; sections]],
            // A vestibule of 3 cm, the pharynx, the mouth, and a flare over
            // the last 3 cm, laid out along a bore of 19.5 cm and stretched.
            shape: (0..sections)
                .map(|i| {
                    let x = 0.195 * (i as f64 + 0.5) / sections as f64;
                    [
                        smooth((x - 0.024) / 0.016),
                        smooth((x - 0.090) / 0.015),
                        ((x - 0.165) / 0.030).clamp(0.0, 1.0),
                    ]
                })
                .collect(),
            h: vec![0.0; sections],
            reflection: vec![0.0; sections - 1],
            transmission: vec![0.0; sections - 1],
            lips: Lips::default(),
            // Soft wet walls take a share of each wave that grows as frequency
            // squared. A quarter per section at 96 kHz widens the resonance at
            // 1.25 kHz by 50 Hz and the one at 2.1 kHz by 150 Hz, and lets
            // almost nothing through above 8 kHz. A quarter is also the most
            // a section can give, so faster clocks lose less per metre.
            softness: 0.25 * (rate / 96_000.0).min(1.0),
        };
        bore.pose(0.0);
        bore
    }

    /// `jaw` runs from -0.15 (lips pursed) through 0 (shut) to 1.2 (full gape).
    fn pose(&mut self, jaw: f64) {
        let jaw = jaw.clamp(-0.15, 1.2);
        let vestibule = PI * 0.015 * 0.015;
        let pharynx = PI * (0.021 + 0.005 * jaw).powi(2);
        let mut area = 0.0;
        for (h, [throat, oral, flare]) in self.h.iter_mut().zip(&self.shape) {
            let mouth = PI
                * (0.024 + 0.018 * jaw + (0.014 * jaw - 0.004) * flare)
                * (0.010 + 0.026 * jaw + (0.010 * jaw - 0.002) * flare);
            let neck = vestibule + (pharynx - vestibule) * throat;
            area = neck + (mouth - neck) * oral;
            *h = (area / RHO_C).sqrt();
        }
        for ((reflection, transmission), h) in self
            .reflection
            .iter_mut()
            .zip(&mut self.transmission)
            .zip(self.h.windows(2))
        {
            let (a, b) = (h[0] * h[0], h[1] * h[1]);
            *reflection = (a - b) / (a + b);
            *transmission = 2.0 * h[0] * h[1] / (a + b);
        }
        self.lips.open(self.rate, area);
    }

    fn load(&self) -> Load {
        Load {
            free_pressure: 2.0 * self.backward[0] / self.h[0],
            impedance: 1.0 / (self.h[0] * self.h[0]),
        }
    }

    /// Returns the volume acceleration of the air at the lips.
    fn advance(&mut self, flow: f64) -> f64 {
        let last = self.h.len() - 1;
        let [forward, backward] = &mut self.scratch;
        forward[0] = self.backward[0] + flow / self.h[0];
        // Zipped slices carry no bounds checks, so these loops vectorize.
        for (((((left, right), a), b), reflection), transmission) in backward[..last]
            .iter_mut()
            .zip(&mut forward[1..])
            .zip(&self.forward[..last])
            .zip(&self.backward[1..])
            .zip(&self.reflection)
            .zip(&self.transmission)
        {
            *left = reflection * a + transmission * b;
            *right = transmission * a - reflection * b;
        }
        let incident = self.forward[last];
        let reflected = self.lips.reflect(incident);
        backward[last] = reflected;
        // Each wave gives a share to its neighbours. Along a travelling wave
        // that is a loss with no delay, so the resonances keep their place.
        let soft = self.softness;
        for (wave, moved) in [
            (&mut self.forward, &*forward),
            (&mut self.backward, &*backward),
        ] {
            wave[0] = moved[0] + soft * (moved[1] - moved[0]);
            for (out, near) in wave[1..last].iter_mut().zip(moved.windows(3)) {
                *out = near[1] + soft * (near[0] + near[2] - 2.0 * near[1]);
            }
            wave[last] = moved[last] + soft * (moved[last - 1] - moved[last]);
        }
        (incident + reflected) * self.h[last] / self.lips.inertance_time
    }
}

/// Everything above the false folds: the bore above, or a baked receiver.
enum Mouth {
    Bore(Bore),
    Baked(PoseIr),
}

impl Mouth {
    fn pose(&mut self, jaw: f64) {
        match self {
            Self::Bore(bore) => bore.pose(jaw),
            Self::Baked(port) => port.pose(jaw, 1.0),
        }
    }

    fn load(&self) -> Load {
        match self {
            Self::Bore(bore) => bore.load(),
            Self::Baked(port) => port.load(),
        }
    }

    fn advance(&mut self, load: Load, flow: f64) -> f64 {
        match self {
            Self::Bore(bore) => bore.advance(flow),
            // The baked receiver hears pressure 0.2325 m in front of the lips.
            Self::Baked(port) => 4.0 * PI * 0.2325 / AIR_DENSITY * port.advance_flow(load, flow),
        }
    }
}

/// What the muscles hold at one instant.
#[derive(Clone, Copy, Default)]
pub struct Gesture {
    /// Pressure in the lungs above ambient, in pascals.
    pub lung: f64,
    pub true_folds: Posture,
    pub false_folds: Posture,
}

#[derive(Clone, Copy, Default)]
pub struct Voiced {
    /// Sound pressure one metre away, in pascals.
    pub far_field: f64,
    /// Pressure in the ventricle above ambient, in pascals.
    pub ventricle: f64,
}

pub struct Airway {
    trachea: Tube,
    ventricle: Tube,
    /// Square roots of the admittance of the trachea and of the ventricle.
    windpipe: f64,
    pocket: f64,
    true_folds: Folds,
    false_folds: Folds,
    sacs: Sacs,
    mouth: Mouth,
    dt: f64,
}

/// The bronchi and lungs resist flow at a third of the trachea's own
/// impedance, so the trachea rings near 635 Hz under a closed glottis.
const LUNG_IMPEDANCE: f64 = 1.0 / 3.0;

impl Airway {
    pub fn new(rate: u32, sac_volume: f64, baked: Option<PoseIr>) -> Self {
        let hz = f64::from(rate);
        Self {
            // A trachea 13.5 cm long and 10.2 cm² across, under a ventricle
            // 12 mm high and as wide as the vestibule above it.
            trachea: Tube::new(hz, 0.135, 0.6),
            ventricle: Tube::new(hz, 0.012, 0.0),
            windpipe: (0.001018 / RHO_C).sqrt(),
            pocket: (PI * 0.015 * 0.015 / RHO_C).sqrt(),
            true_folds: Folds::new(hz, &TRUE, 0x51f3a9c7),
            false_folds: Folds::new(hz, &FALSE, 0x9d2c5681),
            sacs: Sacs {
                neck_flow: 0.0,
                pressure: 0.0,
                skin_flow: 0.0,
                skin_volume: 0.0,
                compliance: sac_volume / (RHO_C * SOUND_SPEED),
            },
            mouth: match baked {
                Some(port) => Mouth::Baked(port),
                None => Mouth::Bore(Bore::new(hz)),
            },
            dt: 1.0 / hz,
        }
    }

    /// Set the jaw: -0.15 purses the lips, 0 is shut and 1.2 is full gape.
    pub fn pose(&mut self, jaw: f64) {
        self.mouth.pose(jaw);
    }

    pub fn step(&mut self, gesture: &Gesture) -> Voiced {
        let dt = self.dt;
        let [to_glottis, to_lungs] = self.trachea.incoming();
        let [to_roof, to_floor] = self.ventricle.incoming();
        let glottal = self.true_folds.step(
            dt,
            Source {
                pressure: 2.0 * to_glottis / self.windpipe,
                impedance: 1.0 / (self.windpipe * self.windpipe),
            },
            Load {
                free_pressure: 2.0 * to_floor / self.pocket,
                impedance: 1.0 / (self.pocket * self.pocket),
            },
            &gesture.true_folds,
        );
        self.trachea.push(
            (gesture.lung * self.windpipe + to_lungs * (LUNG_IMPEDANCE - 1.0))
                / (1.0 + LUNG_IMPEDANCE),
            to_glottis - glottal.flow / self.windpipe,
        );

        // The sac necks open at the roof of the ventricle, beside the false
        // folds. Folding them into the source keeps the solve in closed form.
        let sacs = self.sacs.load(dt);
        let admittance = self.pocket * self.pocket + 1.0 / sacs.impedance;
        let mouth = self.mouth.load();
        let vestibular = self.false_folds.step(
            dt,
            Source {
                pressure: (2.0 * to_roof * self.pocket + sacs.free_pressure / sacs.impedance)
                    / admittance,
                impedance: 1.0 / admittance,
            },
            mouth,
            &gesture.false_folds,
        );
        let skin = self.sacs.advance(
            dt,
            (vestibular.upstream - sacs.free_pressure) / sacs.impedance,
        );
        self.ventricle.push(
            to_floor + glottal.flow / self.pocket,
            vestibular.upstream * self.pocket - to_roof,
        );
        let lips = self.mouth.advance(mouth, vestibular.flow);
        Voiced {
            far_field: AIR_DENSITY / (4.0 * PI) * (lips + skin),
            ventricle: vestibular.upstream,
        }
    }
}
