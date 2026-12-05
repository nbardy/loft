pub mod primitives;
pub mod tier2;
pub mod voices;
pub mod wav;

use std::{fmt, str::FromStr};

use primitives::space::{HalfBand, Ray, Space, linked_dynamics};
use tier2::{PoseIr, Realization};
use voices::{
    engine::Engine,
    gorilla::{Gorilla, Performance},
    primate::Primate,
    singing::Singing,
    volcano::Volcano,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Voice {
    GorillaRoar,
    ObsidianImpact,
    GorillaFull,
    VolcanoBlast,
    HumanSinging,
    CarEngine,
    PrimateCall,
}

impl Voice {
    pub const ALL: [Self; 7] = [
        Self::GorillaRoar,
        Self::ObsidianImpact,
        Self::GorillaFull,
        Self::VolcanoBlast,
        Self::HumanSinging,
        Self::CarEngine,
        Self::PrimateCall,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::GorillaRoar => "gorilla_roar",
            Self::ObsidianImpact => "obsidian_impact",
            Self::GorillaFull => "gorilla_full",
            Self::VolcanoBlast => "volcano_blast",
            Self::HumanSinging => "human_singing",
            Self::CarEngine => "car_engine",
            Self::PrimateCall => "primate_call",
        }
    }

    pub fn parameters(self) -> &'static [Parameter] {
        // Lowest five-generation reference loss among candidates whose bark
        // reaches within 20 dB of the strongest block by 240 ms.
        const LUNG: Parameter =
            Parameter::new("lung_pressure_pa", 1606.359002693211, 1200.0, 9200.0);
        const SAC: Parameter =
            Parameter::new("air_sac_volume_m3", 0.002418167609586366, 0.002, 0.006);
        const STRIKE: Parameter = Parameter::new("strike_penetration_m", 0.0019, 0.00035, 0.0034);
        const VOLCANO: &[Parameter] = &[
            Parameter::new("reservoir_pressure_pa", 340_000.0, 210_000.0, 680_000.0),
            Parameter::new("vent_area_m2", 0.0010, 0.0002, 0.0030),
        ];
        const SINGING: &[Parameter] = &[
            Parameter::new("base_pitch_hz", 174.61, 95.0, 310.0),
            Parameter::new("lung_pressure_pa", 1350.0, 300.0, 2600.0),
        ];
        const ENGINE: &[Parameter] = &[
            Parameter::new("peak_rpm", 7200.0, 2300.0, 9900.0),
            Parameter::new("fuel_heat_j", 360.0, 70.0, 720.0),
            Parameter::new("cylinders", 4.0, 4.0, 6.0),
        ];
        const PRIMATE: &[Parameter] = &[
            Parameter::new("variant", 0.0, 0.0, 6.0),
            Parameter::new("base_pitch_hz", 295.0, 90.0, 520.0),
            Parameter::new("lung_pressure_pa", 2400.0, 600.0, 6000.0),
            Parameter::new("tract_length_m", 0.200, 0.155, 0.280),
            Parameter::new("air_sac_volume_m3", 0.0031, 0.0012, 0.0065),
            Parameter::new("grit", 0.45, 0.0, 1.0),
        ];
        match self {
            Self::GorillaRoar => &[LUNG, SAC],
            Self::ObsidianImpact => &[STRIKE],
            Self::GorillaFull => &[LUNG, SAC, STRIKE],
            Self::VolcanoBlast => VOLCANO,
            Self::HumanSinging => SINGING,
            Self::CarEngine => ENGINE,
            Self::PrimateCall => PRIMATE,
        }
    }

    pub fn accepts_pose(self) -> bool {
        matches!(
            self,
            Self::GorillaRoar | Self::GorillaFull | Self::HumanSinging | Self::PrimateCall
        )
    }
}

impl FromStr for Voice {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::ALL
            .into_iter()
            .find(|v| v.name() == s)
            .ok_or_else(|| format!("unknown voice {s}"))
    }
}

impl fmt::Display for Voice {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.name())
    }
}

pub struct Parameter {
    pub name: &'static str,
    pub default: f64,
    pub bounds: [f64; 2],
}

impl Parameter {
    const fn new(name: &'static str, default: f64, min: f64, max: f64) -> Self {
        Self {
            name,
            default,
            bounds: [min, max],
        }
    }
}

#[derive(Default, Clone, Copy)]
pub struct AudioSignal {
    pub rumble_signal: f64,
    pub roar_peak_signal: f64,
    pub impact_shock: f64,
    pub padding: f64,
}

impl AudioSignal {
    pub(crate) fn new(rumble: f64, roar: f64, impact: f64) -> Self {
        Self {
            rumble_signal: rumble.clamp(0.0, 1.0),
            roar_peak_signal: roar.clamp(0.0, 1.0),
            impact_shock: impact.clamp(0.0, 1.0),
            padding: 0.0,
        }
    }

    pub fn max(self, rhs: Self) -> Self {
        Self::new(
            self.rumble_signal.max(rhs.rumble_signal),
            self.roar_peak_signal.max(rhs.roar_peak_signal),
            self.impact_shock.max(rhs.impact_shock),
        )
    }
}

#[derive(Default, Clone, Copy)]
pub struct Frame {
    pub dry: [f64; 2],
    pub wet: [f64; 2],
    pub signal: AudioSignal,
}

impl Frame {
    pub fn stereo(self) -> [f64; 2] {
        [self.dry[0] + self.wet[0], self.dry[1] + self.wet[1]]
    }
}

enum Source {
    Gorilla(Box<Gorilla>),
    Volcano(Box<Volcano>),
    Singing(Box<Singing>),
    Engine(Box<Engine>),
    Primate(Box<Primate>),
}

pub struct Renderer {
    source: Source,
    room: Space,
    decimator: HalfBand,
    tick: u64,
    dt: f64,
    progress_step: f64,
}

impl Renderer {
    pub fn new(
        voice: Voice,
        rate: u32,
        duration: f64,
        parameters: &[f64],
        bake: Option<PoseIr>,
    ) -> Result<Self, String> {
        if !(16_000..=192_000).contains(&rate) || !(0.001..=600.0).contains(&duration) {
            return Err("rate must be 16000..=192000 Hz and duration 0.001..=600 s".into());
        }
        let schema = voice.parameters();
        if parameters.len() != schema.len() {
            return Err("wrong physical parameter count".into());
        }
        for (p, &value) in schema.iter().zip(parameters) {
            if !(p.bounds[0]..=p.bounds[1]).contains(&value) {
                return Err(format!("{} outside physical bounds {:?}", p.name, p.bounds));
            }
        }
        let micro = 2 * rate;
        if bake
            .as_ref()
            .is_some_and(|b| b.rate() != micro || !voice.accepts_pose())
        {
            return Err("pose IR requires a vocal voice and a matching 2x microstep clock".into());
        }
        let hz = micro as f64;
        let [a, b, c] = std::array::from_fn(|i| parameters.get(i).copied().unwrap_or_default());
        let source = match voice {
            Voice::GorillaRoar => Source::Gorilla(Box::new(Gorilla::new(
                micro,
                Performance::Roar,
                0.0,
                a,
                b,
                bake,
            ))),
            Voice::ObsidianImpact => Source::Gorilla(Box::new(Gorilla::new(
                micro,
                Performance::Impact,
                a,
                6200.0,
                0.0037,
                None,
            ))),
            Voice::GorillaFull => Source::Gorilla(Box::new(Gorilla::new(
                micro,
                Performance::Full,
                c,
                a,
                b,
                bake,
            ))),
            Voice::VolcanoBlast => Source::Volcano(Box::new(Volcano::new(hz, a, b)?)),
            Voice::HumanSinging => Source::Singing(Box::new(Singing::new(micro, a, b, bake))),
            Voice::CarEngine => {
                let count = if c == 4.0 {
                    4
                } else if c == 6.0 {
                    6
                } else {
                    return Err("cylinders must be 4 or 6".into());
                };
                Source::Engine(Box::new(Engine::new(hz, a, b, count)))
            }
            Voice::PrimateCall => Source::Primate(Box::new(Primate::new(micro, parameters, bake))),
        };
        Ok(Self {
            source,
            room: room(voice, rate as f64),
            decimator: HalfBand::default(),
            tick: 0,
            dt: 1.0 / hz,
            progress_step: 1.0 / (hz * duration),
        })
    }

    pub fn handoff_error(&self) -> Option<f64> {
        match &self.source {
            Source::Volcano(v) => Some(v.handoff_error),
            Source::Gorilla(_) | Source::Singing(_) | Source::Engine(_) | Source::Primate(_) => {
                None
            }
        }
    }

    pub fn process(&mut self, frames: &mut [Frame]) {
        for frame in frames {
            let mut signal = AudioSignal::default();
            let mut azimuth = 0.0;
            let mut input = [0.0; 2];
            for sample in &mut input {
                let tick = self.tick as f64;
                let time = tick * self.dt;
                let progress = tick * self.progress_step;
                let (value, row, angle) = match &mut self.source {
                    Source::Gorilla(g) => g.step(time, progress),
                    Source::Volcano(v) => v.step(time, progress),
                    Source::Singing(s) => s.step(progress),
                    Source::Engine(e) => e.step(progress),
                    Source::Primate(p) => p.step(progress),
                };
                signal = signal.max(row);
                azimuth = angle;
                *sample = value;
                self.tick += 1;
            }
            // Decimate the observer signal only. Feedback remains at 2x.
            let mono = self.decimator.step(input);
            let (dry, wet) = self.room.step(mono, azimuth);
            *frame = Frame { dry, wet, signal };
        }
    }
}

pub fn room(voice: Voice, rate: f64) -> Space {
    let (images, reflection, rt60) = match voice {
        Voice::GorillaRoar | Voice::GorillaFull => (
            [
                [15.0, 3.0, 22.0],
                [-20.0, 7.0, 18.0],
                [45.0, 12.0, 18.0],
                [-43.0, 17.0, 40.0],
            ],
            0.73,
            1.75,
        ),
        Voice::ObsidianImpact => (
            [
                [22.0, 3.0, 22.0],
                [-20.0, 7.0, 18.0],
                [45.0, 12.0, 18.0],
                [-43.0, 17.0, 40.0],
            ],
            0.51,
            0.90,
        ),
        Voice::VolcanoBlast => (
            [
                [45.0, 13.0, 32.0],
                [-63.0, 18.0, 53.0],
                [93.0, 45.0, 69.0],
                [-114.0, 25.0, 91.0],
            ],
            0.89,
            2.60,
        ),
        Voice::HumanSinging => (
            [
                [5.0, 3.0, 10.0],
                [-8.0, 3.0, 12.0],
                [6.0, 11.0, 12.0],
                [-11.0, 6.0, 20.0],
            ],
            0.40,
            1.95,
        ),
        Voice::CarEngine => (
            [
                [8.0, 2.0, 10.0],
                [-10.0, 2.0, 12.0],
                [19.0, 5.0, 20.0],
                [-33.0, 3.0, 12.0],
            ],
            0.43,
            0.65,
        ),
        Voice::PrimateCall => (
            [
                [14.0, 4.0, 16.0],
                [-18.0, 6.0, 19.0],
                [34.0, 11.0, 26.0],
                [-38.0, 15.0, 34.0],
            ],
            0.58,
            1.55,
        ),
    };
    Space::new(
        rate,
        std::array::from_fn(|i| Ray {
            image: images[i],
            reflection: reflection * (1.0 - 0.14 * i as f64),
        }),
        rt60,
    )
}

pub fn stereo_ild(voice: Voice, steps: usize, angle: f64) -> f64 {
    let mut space = room(voice, 48_000.0);
    let mut energy = [0.0; 2];
    let mut seed = 0xea5292bb;
    for _ in 0..steps {
        let (dry, wet) = space.step(0.84 * noise(&mut seed), angle);
        let master = linked_dynamics([dry[0] + wet[0], dry[1] + wet[1]]);
        for i in 0..2 {
            energy[i] += master[i] * master[i];
        }
    }
    10.0 * (energy[1] / energy[0]).log10()
}

pub fn tier2_passivity(steps: usize) -> (f64, f64, f64, f64) {
    let mut r = Realization::analytic(96_000, 95_000.0);
    let mut naive_energy = 0.0;
    for i in 0..steps.max(2) {
        let dry = f64::from(u8::from(i == 0));
        let delayed = f64::from(u8::from(i == 1));
        let gain = if i % 2 == 0 { 0.9 * dry } else { 0.9 * delayed };
        naive_energy += gain * gain;
    }
    let mut energy = 0.0;
    let mut max_ratio = 0.0_f64;
    let mut seed = 0xe41c3d54;
    for i in 0..steps.max(2) {
        let a = f64::from(u8::from(i == 0));
        r.pose(
            0.5 + 0.5 * noise(&mut seed),
            f64::from(u8::from(i % 2 == 0)),
        );
        let before = r.storage() + a * a;
        let (b, _) = r.advance_wave(a);
        let after = r.storage() + b * b;
        if before > 1e-200 {
            max_ratio = max_ratio.max(after / before);
        }
        energy += b * b;
    }
    (naive_energy, energy, max_ratio, r.margin())
}

#[inline]
pub(crate) fn smooth(x: f64) -> f64 {
    let t = x.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

#[inline]
pub(crate) fn noise(seed: &mut u32) -> f64 {
    *seed ^= *seed << 13;
    *seed ^= *seed >> 17;
    *seed ^= *seed << 5;
    *seed as f64 * (2.0 / u32::MAX as f64) - 1.0
}
