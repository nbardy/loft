use std::f64::consts::{PI, TAU};

use super::waveguide::SOUND_SPEED;

pub struct Delay {
    buffer: Vec<f64>,
    cursor: usize,
    mask: usize,
}

impl Delay {
    pub fn new(max_samples: usize) -> Self {
        let size = (max_samples + 2).next_power_of_two();
        Self {
            buffer: vec![0.0; size],
            cursor: 0,
            mask: size - 1,
        }
    }

    #[inline]
    pub fn read(&self, samples: f64) -> f64 {
        let base = samples as usize;
        let a = self.buffer[self.cursor.wrapping_sub(base) & self.mask];
        let b = self.buffer[self.cursor.wrapping_sub(base + 1) & self.mask];
        a + (samples - base as f64) * (b - a)
    }

    #[inline]
    pub fn push(&mut self, value: f64) {
        self.buffer[self.cursor] = value;
        self.cursor = (self.cursor + 1) & self.mask;
    }
}

/// ISO 9613-1 atmospheric absorption in dB/m for 20 °C, 50% RH, 101.325 kPa.
pub fn absorption_db_per_m(hz: f64) -> f64 {
    let t: f64 = 293.15;
    let ratio: f64 = t / 293.15;
    let humidity = 50.0 * 10.0_f64.powf(-6.8346 * (273.16 / t).powf(1.261) + 4.6151);
    let oxygen = 24.0 + 4.04e4 * humidity * (0.02 + humidity) / (0.391 + humidity);
    let nitrogen = 9.0 + 280.0 * humidity;
    let f2 = hz * hz;
    8.686
        * f2
        * (1.84e-11 * ratio.sqrt()
            + ratio.powf(-2.5)
                * (0.01275 * (-2239.1 / t).exp() * oxygen / (oxygen * oxygen + f2)
                    + 0.1068 * (-3352.0 / t).exp() * nitrogen / (nitrogen * nitrogen + f2)))
}

struct Air {
    b0: f64,
    b1: f64,
    a1: f64,
    state: f64,
}

impl Air {
    fn new(rate: f64, distance: f64) -> Self {
        let [low_hz, high_hz] = [250.0, 6000.0];
        let low = 10.0_f64.powf(-distance * absorption_db_per_m(low_hz) / 20.0);
        let high = 10.0_f64.powf(-distance * absorption_db_per_m(high_hz) / 20.0);
        let [w0, w1] = [low_hz, high_hz].map(|f| (PI * f / rate).tan());
        // Bilinear shelf. Solve the squared magnitude at both ISO anchors,
        // adjusting the pole if necessary to keep the shelf minimum-phase.
        let pole = (w0 * w1).sqrt().min(0.9 * w1 * high / low).max(w0);
        let l = (pole * pole + w0 * w0) * low * low;
        let h = (pole * pole + w1 * w1) * high * high;
        let feed_high_sq = (h - l) / (w1 * w1 - w0 * w0);
        let feed_low_sq = l - feed_high_sq * w0 * w0;
        let high = feed_high_sq.max(0.0).sqrt();
        let low = feed_low_sq.max(0.0).sqrt();
        Self {
            b0: (low + high) / (1.0 + pole),
            b1: (low - high) / (1.0 + pole),
            a1: (pole - 1.0) / (1.0 + pole),
            state: 0.0,
        }
    }

    #[inline]
    fn step(&mut self, input: f64) -> f64 {
        let output = self.b0 * input + self.state;
        self.state = self.b1 * input - self.a1 * output;
        output
    }
}

#[derive(Clone, Copy)]
pub struct Ray {
    /// Position of the source image relative to the listener, in metres.
    pub image: [f64; 3],
    pub reflection: f64,
}

struct Path {
    air: [Air; 2],
    target: [f64; 2],
    gain: [f64; 2],
    delay: [f64; 2],
}

impl Path {
    fn new(ray: Ray, rate: f64) -> Self {
        let [x, y, z] = ray.image;
        let distance = x.hypot(y).hypot(z).max(0.2);
        let lateral = x / distance;
        let ears = [distance + 0.087 * lateral, distance - 0.087 * lateral];
        let target = ears.map(|d| d * rate / SOUND_SPEED);
        Self {
            air: ears.map(|d| Air::new(rate, d)),
            target,
            gain: binaural_gains(x.atan2(z)).map(|g| g * ray.reflection / distance.max(1.0).sqrt()),
            delay: target,
        }
    }
}

pub fn binaural_gains(azimuth: f64) -> [f64; 2] {
    let lateral = azimuth.sin();
    [0.70 - 0.34 * lateral, 0.70 + 0.34 * lateral]
}

pub struct Space {
    history: Delay,
    rate: f64,
    paths: [Path; 4],
    tail: [Delay; 4],
    tail_lengths: [f64; 4],
    tail_state: [f64; 4],
    time_loss: f64,
}

impl Space {
    pub fn new(rate: f64, rays: [Ray; 4], rt60: f64) -> Self {
        let distance = |r: Ray| r.image.iter().map(|x| x * x).sum::<f64>().sqrt();
        let max_distance = rays.iter().copied().map(distance).fold(0.0, f64::max);
        let lengths = [0.029_f64, 0.037, 0.043, 0.053].map(|s| (s * rate).round());
        Self {
            history: Delay::new(((max_distance + 2.0) * rate / SOUND_SPEED).ceil() as usize),
            rate,
            paths: rays.map(|ray| Path::new(ray, rate)),
            tail: lengths.map(|n| Delay::new(n as usize)),
            tail_lengths: lengths,
            tail_state: [0.0; 4],
            time_loss: 10.0_f64.powf(-3.0 * 0.037 / rt60),
        }
    }

    /// Move a source image within the allocated delay horizon. Existing
    /// history remains live while each propagation delay slews to its target.
    pub fn set_ray(&mut self, index: usize, ray: Ray) -> Result<(), &'static str> {
        if !ray.image.iter().all(|x| x.is_finite()) || !(-1.0..=1.0).contains(&ray.reflection) {
            return Err("invalid ray geometry or reflection");
        }
        let path = self.paths.get_mut(index).ok_or("ray index outside room")?;
        let mut target = Path::new(ray, self.rate);
        if target
            .target
            .iter()
            .any(|&d| d >= (self.history.mask - 1) as f64)
        {
            return Err("source image outside the room delay horizon");
        }
        target.delay = path.delay;
        for i in 0..2 {
            target.air[i].state = path.air[i].state;
        }
        *path = target;
        Ok(())
    }

    pub fn step(&mut self, mono: f64, azimuth: f64) -> ([f64; 2], [f64; 2]) {
        let direct = binaural_gains(azimuth).map(|g| mono * g);
        let mut wet = [0.0; 2];
        for path in &mut self.paths {
            for (i, output) in wet.iter_mut().enumerate() {
                path.delay[i] += (path.target[i] - path.delay[i]).clamp(-0.25, 0.25);
                *output += path.air[i].step(self.history.read(path.delay[i])) * path.gain[i];
            }
        }
        self.history.push(mono);

        for i in 0..4 {
            self.tail_state[i] *= 0.55;
            self.tail_state[i] += 0.45 * self.tail[i].read(self.tail_lengths[i]);
        }
        let [a, b, c, d] = self.tail_state;
        let matrix = [a + b + c + d, a - b + c - d, a + b - c - d, a - b - c + d];
        for (i, line) in self.tail.iter_mut().enumerate() {
            line.push(0.06 * mono + 0.5 * self.time_loss * matrix[i]);
        }
        wet[0] += 0.35 * (a - b + c);
        wet[1] += 0.35 * (a - c + d);
        (direct, wet)
    }
}

/// Shared soft knee uses the louder channel, preserving each stereo vector.
pub fn linked_dynamics(stereo: [f64; 2]) -> [f64; 2] {
    linked_knee(stereo, 0.18, 0.50)
}

/// The output approaches knee + headroom with unit slope at the knee.
pub fn linked_knee(stereo: [f64; 2], knee: f64, headroom: f64) -> [f64; 2] {
    let peak = stereo[0].abs().max(stereo[1].abs());
    let gain = if peak <= knee {
        1.0
    } else {
        let over = peak - knee;
        (knee + over / (1.0 + over / headroom)) / peak
    };
    stereo.map(|v| v * gain)
}

/// AC-coupled playback removes the sub-audible bias of asymmetric peaks.
pub fn ac_couple(samples: &mut [[f64; 2]], rate: f64) {
    let alpha = 1.0 - (-TAU * 1.5 / rate).exp();
    let mut equilibrium = [0.0; 2];
    for sample in samples {
        for (x, settled) in sample.iter_mut().zip(&mut equilibrium) {
            *settled += alpha * (*x - *settled);
            *x -= *settled;
        }
    }
}

pub struct HalfBand {
    history: [f64; 79],
    taps: [f64; 20],
    head: usize,
}

impl Default for HalfBand {
    fn default() -> Self {
        fn i0(x: f64) -> f64 {
            let mut term = 1.0;
            let mut sum = 1.0;
            for n in 1..=18 {
                term *= (0.5 * x / n as f64).powi(2);
                sum += term;
            }
            sum
        }
        let beta = 9.6;
        let mut taps = std::array::from_fn(|i| {
            let k = (2 * i + 1) as f64;
            (TAU * 0.25 * k).sin() / (PI * k) * i0(beta * (1.0 - (k / 39.0).powi(2)).sqrt())
                / i0(beta)
        });
        let sum: f64 = taps.iter().sum();
        taps.iter_mut().for_each(|v| *v *= 0.25 / sum);
        Self {
            history: [0.0; 79],
            taps,
            head: 0,
        }
    }
}

impl HalfBand {
    pub fn gain_at(&self, cycles_per_input_sample: f64) -> f64 {
        let w = TAU * cycles_per_input_sample;
        (0.5 + 2.0
            * self
                .taps
                .iter()
                .enumerate()
                .map(|(i, h)| h * (w * (2 * i + 1) as f64).cos())
                .sum::<f64>())
        .abs()
    }

    #[inline]
    pub fn step(&mut self, samples: [f64; 2]) -> f64 {
        let head = self.head;
        self.history[head] = samples[0];
        let next = if head == 78 { 0 } else { head + 1 };
        self.history[next] = samples[1];
        self.head = if next == 78 { 0 } else { next + 1 };
        // Symmetric half-band convolution at the second input phase.
        let center = if next >= 39 { next - 39 } else { next + 40 };
        let mut output = 0.5 * self.history[center];
        for (i, tap) in self.taps.iter().enumerate() {
            let offset = 2 * i + 1;
            let left = if center >= offset {
                center - offset
            } else {
                center + 79 - offset
            };
            let right = if center + offset < 79 {
                center + offset
            } else {
                center + offset - 79
            };
            output += tap * (self.history[left] + self.history[right]);
        }
        output
    }
}
