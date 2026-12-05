//! LOFTR01 is little endian. The eight-byte magic includes a trailing NUL.
//! Header: u32 state count, u32 microstep Hz, f64 Z0, f64 epsilon. Then row-major
//! f64 P, followed by four poses ordered (0,0), (1,0), (0,1), (1,1). Each pose
//! stores row-major [A B; C D], followed by the independent receiver row [Cy Dy].

use crate::primitives::junction::Load;

pub struct Realization {
    rate: u32,
    z0: f64,
    root_z: f64,
    epsilon: f64,
    metric: Vec<f64>,
    vertices: [Vec<f64>; 4],
    state: Vec<f64>,
    next: Vec<f64>,
    blend: Vec<f64>,
}

impl Realization {
    pub fn analytic(rate: u32, impedance: f64) -> Self {
        let vertices = std::array::from_fn(|i| {
            let w = std::f64::consts::TAU * (210.0 + 50.0 * i as f64) / rate as f64;
            let (sin, cos) = w.sin_cos();
            let decay = (-std::f64::consts::TAU * 150.0 / rate as f64).exp();
            let b = (0.06 * (1.0 - decay)).sqrt();
            vec![
                decay * cos,
                -decay * sin,
                b,
                decay * sin,
                decay * cos,
                0.0,
                -b,
                0.0,
                0.08 - 0.04 * i as f64,
                2.0 * b * impedance.sqrt(),
                0.0,
                0.02 * impedance.sqrt(),
            ]
        });
        Self::certified(rate, impedance, 1e-4, vec![1.0, 0.0, 0.0, 1.0], vertices)
            .expect("analytic vertices are strict contractions")
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, &'static str> {
        struct Reader<'a>(&'a [u8]);
        impl Reader<'_> {
            fn read<const N: usize>(&mut self) -> Result<[u8; N], &'static str> {
                let (head, tail) = self.0.split_first_chunk::<N>().ok_or("truncated LOFTR01")?;
                self.0 = tail;
                Ok(*head)
            }
            fn doubles(&mut self, count: usize) -> Result<Vec<f64>, &'static str> {
                (0..count)
                    .map(|_| Ok(f64::from_le_bytes(self.read()?)))
                    .collect()
            }
        }
        let mut r = Reader(bytes);
        if &r.read::<8>()? != b"LOFTR01\0" {
            return Err("invalid LOFTR01 magic");
        }
        let n = u32::from_le_bytes(r.read()?) as usize;
        let rate = u32::from_le_bytes(r.read()?);
        let z0 = f64::from_le_bytes(r.read()?);
        let epsilon = f64::from_le_bytes(r.read()?);
        if !(1..=32).contains(&n) {
            return Err("state count must be in 1..=32");
        }
        let metric = r.doubles(n * n)?;
        let mut vertices = std::array::from_fn(|_| Vec::new());
        for pose in &mut vertices {
            *pose = r.doubles((n + 1) * (n + 2))?;
        }
        if !r.0.is_empty() {
            return Err("trailing LOFTR01 data");
        }
        Self::certified(rate, z0, epsilon, metric, vertices)
    }

    pub fn certified(
        rate: u32,
        z0: f64,
        epsilon: f64,
        metric: Vec<f64>,
        vertices: [Vec<f64>; 4],
    ) -> Result<Self, &'static str> {
        if rate == 0 || !z0.is_finite() || z0 <= 0.0 || !(1e-9..1.0).contains(&epsilon) {
            return Err("invalid clock, reference impedance or contraction margin");
        }
        let n = metric.len().isqrt();
        let m = n + 1;
        if !(1..=32).contains(&n)
            || n * n != metric.len()
            || vertices
                .iter()
                .any(|v| v.len() != m * (m + 1) || v.iter().any(|x| !x.is_finite()))
        {
            return Err("invalid realization dimensions or coefficients");
        }
        if !positive_definite(metric.clone(), n) {
            return Err("P must be finite, symmetric and positive definite");
        }
        let h = |i: usize, j: usize| {
            if i < n && j < n {
                metric[i * n + j]
            } else {
                f64::from(u8::from(i == j))
            }
        };
        let mut ht = vec![0.0; m * m];
        let mut slack = vec![0.0; m * m];
        for t in &vertices {
            if 1.0 - t[n * m + n] < 0.02 {
                return Err("same-step load denominator below 0.02");
            }
            for i in 0..m {
                for j in 0..m {
                    ht[i * m + j] = (0..m).map(|k| h(i, k) * t[k * m + j]).sum();
                }
            }
            for i in 0..m {
                for j in 0..=i {
                    let product: f64 = (0..m).map(|k| t[k * m + i] * ht[k * m + j]).sum();
                    let value = (1.0 - epsilon) * h(i, j) - product;
                    slack[i * m + j] = value;
                    slack[j * m + i] = value;
                }
            }
            if !positive_definite(slack.clone(), m) {
                return Err("pose fails the common-P contraction certificate");
            }
        }
        let mut model = Self {
            rate,
            z0,
            root_z: z0.sqrt(),
            epsilon,
            metric,
            vertices,
            state: vec![0.0; n],
            next: vec![0.0; n],
            blend: vec![0.0; m * (m + 1)],
        };
        model.pose(0.0, 0.0);
        Ok(model)
    }

    pub fn rate(&self) -> u32 {
        self.rate
    }

    pub fn margin(&self) -> f64 {
        self.epsilon
    }

    pub fn metric(&self) -> &[f64] {
        &self.metric
    }

    pub fn transition(&self, vertex: usize) -> &[f64] {
        let n = self.state.len() + 1;
        &self.vertices[vertex][..n * n]
    }

    pub fn storage(&self) -> f64 {
        let n = self.state.len();
        (0..n)
            .map(|i| self.state[i] * dot(&self.metric[i * n..(i + 1) * n], &self.state))
            .sum()
    }

    pub fn pose(&mut self, jaw: f64, branch: f64) {
        let (u, v) = (jaw.clamp(0.0, 1.0), branch.clamp(0.0, 1.0));
        let weights = [(1.0 - u) * (1.0 - v), u * (1.0 - v), (1.0 - u) * v, u * v];
        for (i, x) in self.blend.iter_mut().enumerate() {
            *x = weights[0] * self.vertices[0][i]
                + weights[1] * self.vertices[1][i]
                + weights[2] * self.vertices[2][i]
                + weights[3] * self.vertices[3][i];
        }
    }

    pub fn load(&self) -> Load {
        let n = self.state.len();
        let m = n + 1;
        let d = self.blend[n * m + n];
        Load {
            free_pressure: 2.0 * self.root_z * dot(&self.blend[n * m..n * m + n], &self.state)
                / (1.0 - d),
            impedance: self.z0 * (1.0 + d) / (1.0 - d),
        }
    }

    /// Return reflected power wave and independent receiver pressure.
    pub fn advance_wave(&mut self, a: f64) -> (f64, f64) {
        let n = self.state.len();
        let m = n + 1;
        let apply = |row: usize| {
            dot(&self.blend[row * m..row * m + n], &self.state) + self.blend[row * m + n] * a
        };
        let b = apply(n);
        let receiver = apply(m);
        for i in 0..n {
            self.next[i] = apply(i);
        }
        std::mem::swap(&mut self.state, &mut self.next);
        (b, receiver)
    }

    pub fn advance_flow(&mut self, load: Load, flow: f64) -> f64 {
        let a = (load.pressure(flow) + self.z0 * flow) / (2.0 * self.root_z);
        self.advance_wave(a).1
    }
}

fn dot(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

fn positive_definite(mut a: Vec<f64>, n: usize) -> bool {
    for i in 0..n {
        for j in 0..=i {
            if !a[i * n + j].is_finite() || a[i * n + j] != a[j * n + i] {
                return false;
            }
            let mut x = a[i * n + j];
            for k in 0..j {
                x -= a[i * n + k] * a[j * n + k];
            }
            if i == j {
                if x <= 64.0 * f64::EPSILON * a[i * n + i].abs().max(1.0) || !x.is_finite() {
                    return false;
                }
                a[i * n + i] = x.sqrt();
            } else {
                a[i * n + j] = x / a[j * n + j];
            }
        }
    }
    true
}

pub enum PoseIr {
    Certified(Realization),
    Measured(Fir),
}

impl PoseIr {
    pub fn from_bytes(bytes: &[u8]) -> Result<Self, &'static str> {
        if bytes.starts_with(b"LOFTIR01") {
            Fir::load(bytes).map(Self::Measured)
        } else {
            Realization::from_bytes(bytes).map(Self::Certified)
        }
    }

    pub fn rate(&self) -> u32 {
        match self {
            Self::Certified(r) => r.rate(),
            Self::Measured(r) => r.rate,
        }
    }

    pub fn reflection_scale(&self) -> f64 {
        match self {
            Self::Certified(_) => 1.0,
            Self::Measured(r) => r.reflection_scale,
        }
    }

    pub fn pose(&mut self, jaw: f64, branch: f64) {
        match self {
            Self::Certified(r) => r.pose(jaw, branch),
            Self::Measured(r) => r.pose(jaw, branch),
        }
    }

    pub fn load(&self) -> Load {
        match self {
            Self::Certified(r) => r.load(),
            Self::Measured(r) => r.impedance(),
        }
    }

    pub fn advance_flow(&mut self, load: Load, flow: f64) -> f64 {
        match self {
            Self::Certified(r) => r.advance_flow(load, flow),
            Self::Measured(r) => r.advance(load, flow),
        }
    }
}

/// Common-coordinate delay-line realization of a measured bake. A single
/// reflection scale is applied to all vertices; receiver taps retain their
/// calibrated gain. The proof uses one diagonal P independent of pose.
pub struct Fir {
    rate: u32,
    receiver: Vec<f64>,
    reflection: Vec<f64>,
    blend_receiver: Vec<f64>,
    blend_reflection: Vec<f64>,
    waves: Vec<f64>,
    head: usize,
    jaws: usize,
    branches: usize,
    reflection_scale: f64,
    metric: Vec<f64>,
}

impl Fir {
    const Z0: f64 = 1.204 * 343.0 / (std::f64::consts::PI * 0.021 * 0.021);

    fn load(bytes: &[u8]) -> Result<Self, &'static str> {
        let header = bytes.get(..64).ok_or("truncated LOFTIR01 header")?;
        let word = |i| u32::from_le_bytes(header[i..i + 4].try_into().expect("checked header"));
        let rate = word(8);
        let jaws = word(12) as usize;
        let branches = word(16) as usize;
        let length = word(20) as usize;
        if rate == 0
            || !(2..=16).contains(&jaws)
            || !(2..=16).contains(&branches)
            || !(2..=4096).contains(&length)
            || word(24) != 2
            || word(28) != 0
        {
            return Err("invalid LOFTIR01 dimensions or encoding");
        }
        let samples = jaws * branches * length;
        if bytes.len() != 64 + 8 * samples {
            return Err("invalid LOFTIR01 payload size");
        }
        let read =
            |chunk: &[u8]| f64::from(f32::from_le_bytes(chunk.try_into().expect("f32 word")));
        let receiver: Vec<_> = bytes[64..64 + 4 * samples]
            .chunks_exact(4)
            .map(read)
            .collect();
        let mut reflection: Vec<_> = bytes[64 + 4 * samples..]
            .chunks_exact(4)
            .map(read)
            .collect();
        if receiver.iter().chain(&reflection).any(|x| !x.is_finite()) {
            return Err("nonfinite LOFTIR01 sample");
        }
        let mut envelope = vec![1e-12_f64; length];
        for vertex in reflection.chunks_exact(length) {
            for (peak, &sample) in envelope.iter_mut().zip(vertex) {
                *peak = peak.max(sample.abs());
            }
        }
        let sum: f64 = envelope.iter().sum();
        let reflection_scale = (0.95 / sum).min(1.0);
        for x in &mut reflection {
            *x *= reflection_scale;
        }

        // H - T'HT = diag(w) - r*r'. The shift leaves the singleton
        // input slack eta - P[0] and state slack eta*P[i] - P[i+1].
        // Allocate these in proportion to the common tap envelope. This
        // gives r' diag(w)^-1 r <= 0.95² / 0.965 at every vertex.
        let eta = 1.0 - 1e-6;
        let mut metric = vec![0.0; length - 1];
        let mut next = 0.0;
        for i in (1..length).rev() {
            next = (next + 0.965 * envelope[i] / sum) / eta;
            metric[i - 1] = next;
        }
        for vertex in reflection.chunks_exact(length) {
            let direct = vertex[0] * vertex[0] / (eta - metric[0]);
            let mut gain = direct;
            for i in 0..length - 1 {
                let slack = eta * metric[i] - metric.get(i + 1).copied().unwrap_or(0.0);
                gain += vertex[i + 1] * vertex[i + 1] / slack;
            }
            if !gain.is_finite() || gain >= 1.0 || eta <= metric[0] || 1.0 - vertex[0] < 0.02 {
                return Err("measured FIR fails common-P certification");
            }
        }
        let mut fir = Self {
            rate,
            receiver,
            reflection,
            blend_receiver: vec![0.0; length],
            blend_reflection: vec![0.0; length],
            waves: vec![0.0; length - 1],
            head: 0,
            jaws,
            branches,
            reflection_scale,
            metric,
        };
        fir.pose(0.0, 0.0);
        Ok(fir)
    }

    fn pose(&mut self, jaw: f64, branch: f64) {
        let locate = |x: f64, n: usize| {
            let x = x.clamp(0.0, 1.0) * (n - 1) as f64;
            let i = (x as usize).min(n - 2);
            (i, x - i as f64)
        };
        let (i, u) = locate(jaw, self.jaws);
        let (j, v) = locate(branch, self.branches);
        let length = self.blend_reflection.len();
        let starts = [
            i * self.branches + j,
            (i + 1) * self.branches + j,
            i * self.branches + j + 1,
            (i + 1) * self.branches + j + 1,
        ]
        .map(|pose| pose * length);
        let weights = [(1.0 - u) * (1.0 - v), u * (1.0 - v), (1.0 - u) * v, u * v];
        for k in 0..length {
            let sum = |f: &[f64]| {
                weights[0] * f[starts[0] + k]
                    + weights[1] * f[starts[1] + k]
                    + weights[2] * f[starts[2] + k]
                    + weights[3] * f[starts[3] + k]
            };
            self.blend_receiver[k] = sum(&self.receiver);
            self.blend_reflection[k] = sum(&self.reflection);
        }
    }

    pub fn storage(&self) -> f64 {
        (0..self.waves.len())
            .map(|i| self.metric[i] * self.waves[(self.head + i) % self.waves.len()].powi(2))
            .sum()
    }

    fn tail(&self, taps: &[f64]) -> f64 {
        let (first, second) = self.waves.split_at(self.head);
        dot(second, &taps[1..1 + second.len()]) + dot(first, &taps[1 + second.len()..])
    }

    fn impedance(&self) -> Load {
        let d = self.blend_reflection[0];
        Load {
            free_pressure: 2.0 * Self::Z0.sqrt() * self.tail(&self.blend_reflection) / (1.0 - d),
            impedance: Self::Z0 * (1.0 + d) / (1.0 - d),
        }
    }

    fn advance(&mut self, load: Load, flow: f64) -> f64 {
        let a = (load.pressure(flow) + Self::Z0 * flow) / (2.0 * Self::Z0.sqrt());
        let receiver = self.tail(&self.blend_receiver) + self.blend_receiver[0] * a;
        self.head = if self.head == 0 {
            self.waves.len() - 1
        } else {
            self.head - 1
        };
        self.waves[self.head] = a;
        receiver
    }
}
