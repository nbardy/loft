use serde::Deserialize;
use std::{fs, path::Path};

pub type Vec3 = [f32; 3];
pub type Mat4 = [[f32; 4]; 4];
pub const UP: Vec3 = [0., 1., 0.];
pub const WHEELS: [&str; 4] = ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"];

pub fn add(a: Vec3, b: Vec3) -> Vec3 { std::array::from_fn(|i| a[i] + b[i]) }
pub fn sub(a: Vec3, b: Vec3) -> Vec3 { std::array::from_fn(|i| a[i] - b[i]) }
pub fn scale(a: Vec3, s: f32) -> Vec3 { a.map(|v| v * s) }
pub fn dot(a: Vec3, b: Vec3) -> f32 { a.into_iter().zip(b).map(|(x, y)| x * y).sum() }
pub fn unit(a: Vec3) -> Vec3 { scale(a, dot(a, a).sqrt().recip()) }
pub fn cross([x, y, z]: Vec3, [a, b, c]: Vec3) -> Vec3 {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}
pub fn affine(x: Vec3, y: Vec3, z: Vec3, p: Vec3) -> Mat4 {
    let [a, b, c] = p;
    [[x[0], x[1], x[2], 0.],
     [y[0], y[1], y[2], 0.], [z[0], z[1], z[2], 0.], [a, b, c, 1.]]
}
pub fn mul(a: Mat4, b: Mat4) -> Mat4 {
    b.map(|col| std::array::from_fn(|i| (0..4).map(|k| a[k][i] * col[k]).sum()))
}
pub fn point(m: Mat4, p: Vec3) -> Vec3 {
    std::array::from_fn(|i| m[0][i] * p[0] + m[1][i] * p[1] + m[2][i] * p[2] + m[3][i])
}

#[derive(Clone, Copy)]
pub struct Pose {
    pub position: Vec3,
    pub forward: Vec3,
    pub normal: Vec3,
    steer: [f32; 4],
    spin: [f64; 4],
}
impl Pose {
    pub fn chassis(self) -> Mat4 {
        // The GT asset uses +Z for the nose and +X for the left-side wheels.
        affine(cross(self.normal, self.forward), self.normal, self.forward, self.position)
    }

    pub fn wheel(self, i: usize, pivot: Vec3) -> Mat4 {
        // Wheels roll around local X, after steering around the chassis up axis.
        let (s, c) = self.steer[i].sin_cos();
        let (a, b) = self.spin[i].rem_euclid(std::f64::consts::TAU).sin_cos();
        let (a, b) = (a as f32, b as f32);
        let mut wheel = affine([c, 0., -s], [s * a, b, c * a], [s * b, -a, c * b], [0.; 3]);
        let offset = sub(pivot, point(wheel, pivot));
        wheel[3] = [offset[0], offset[1], offset[2], 1.];
        wheel
    }
}

#[derive(Deserialize)]
struct Ribbon {
    format: String,
    stations: Vec<[f64; 6]>,
}
#[derive(Deserialize)]
struct Meta {
    origin: Option<[f64; 3]>,
    origin_source_xyz_m: Option<[f64; 3]>,
    #[serde(default)]
    bookmarks: Vec<Bookmark>,
}
#[derive(Deserialize)]
struct Bookmark { name: String, chainage_m: f64 }

fn read<T: serde::de::DeserializeOwned>(path: &Path) -> Result<T, String> {
    let bytes = fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    serde_json::from_slice(&bytes).map_err(|e| format!("{}: {e}", path.display()))
}

pub struct Track {
    origin: [f64; 3],
    points: Vec<Vec3>,
    bank: Vec<f32>,
    distance: Vec<f64>,
    pub oak_station: f64,
}

fn loft([x, y, z]: [f64; 3], [ox, oy, oz]: [f64; 3]) -> Vec3 {
    [(x - ox) as f32, (z - oz) as f32, (oy - y) as f32]
}

impl Track {
    pub fn load(assets: &Path, ribbon: &Path) -> Result<Self, String> {
        let Meta { origin, origin_source_xyz_m, bookmarks } = read(&assets.join("vir_meta.json"))?;
        let origin = origin.or(origin_source_xyz_m).ok_or("vir_meta.json is missing the track origin")?;
        let Ribbon { format, stations } = read(ribbon)?;
        if format != "road-ribbon-v1" || stations.len() < 4 || !origin.iter().all(|x| x.is_finite()) {
            return Err("expected road-ribbon-v1 with at least four stations and a finite origin".into());
        }
        let mut distance = vec![0.];
        let mut points = Vec::new();
        let mut bank = Vec::new();
        for (i, &[x, y, z, left, right, fall]) in stations.iter().enumerate() {
            let [nx, ny, ..] = stations[(i + 1) % stations.len()];
            let ds = (nx - x).hypot(ny - y);
            let p = loft([x, y, z], origin);
            if !ds.is_finite() || ds < 1e-4 || !p.iter().all(|v| v.is_finite())
                || left <= 0. || right <= 0. || !(fall as f32).is_finite()
            {
                return Err(format!("invalid ribbon station {i}"));
            }
            distance.push(distance[i] + ds);
            points.push(p);
            bank.push(fall as f32);
        }
        let oak_station = bookmarks.iter().find(|b| b.name == "Oak Tree").map_or(2815., |b| b.chainage_m);
        Ok(Self { origin, points, bank, distance, oak_station })
    }

    fn center(&self, s: f64) -> (Vec3, Vec3, f32) {
        let length = self.distance[self.points.len()];
        let s = s.rem_euclid(length);
        let i = self.distance.partition_point(|&d| d <= s).saturating_sub(1).min(self.points.len() - 1);
        let n = self.points.len();
        let (prev, j, next) = ((i + n - 1) % n, (i + 1) % n, (i + 2) % n);
        let span = |k: usize| self.distance[k + 1] - self.distance[k];
        let ds = span(i);
        let t = ((s - self.distance[i]) / ds) as f32;
        let [p, q] = [self.points[i], self.points[j]];
        // Shared derivatives in metres keep the Hermite spline C1 at uneven stations and the lap seam.
        let m = scale(sub(q, self.points[prev]), (ds / (span(prev) + ds)) as f32);
        let k = scale(sub(self.points[next], p), (ds / (ds + span(j))) as f32);
        let a = add(scale(sub(p, q), 2.), add(m, k));
        let b = sub(scale(sub(q, p), 3.), add(scale(m, 2.), k));
        let position = add(p, scale(add(m, scale(add(b, scale(a, t)), t)), t));
        let tangent = unit(add(m, scale(add(scale(b, 2.), scale(a, 3. * t)), t)));
        (position, tangent, self.bank[i] + t * (self.bank[j] - self.bank[i]))
    }

    pub fn sample_track(&self, s: f64) -> Pose {
        const WHEELBASE: f64 = 2.72;
        const RADIUS: f64 = 0.338;
        let (position, forward, bank) = self.center(s);
        let right = unit(cross(forward, UP));
        let up = cross(right, forward);
        let normal = unit(add(up, scale(right, bank * up[1])));
        let horizontal = |d| { let [x, _, z] = self.center(s + d).1; unit([x, 0., z]) };
        let (before, after) = (horizontal(-WHEELBASE / 2.), horizontal(WHEELBASE / 2.));
        let steer = cross(before, after)[1].atan2(dot(before, after)).clamp(-0.65, 0.65);
        let spin = s.rem_euclid(RADIUS * std::f64::consts::TAU) / RADIUS;
        Pose { position, forward, normal, steer: [steer, steer, 0., 0.], spin: [spin; 4] }
    }

    pub fn trace(&self, path: &Path) -> Result<Vec<Pose>, String> {
        let data = fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
        let csv = path.extension().is_some_and(|ext| ext == "csv");
        let mut poses = Vec::new();
        let data = data.trim_start_matches('\u{feff}').trim_start();
        let data = if csv && data.starts_with("x,y,z,yaw,pitch,roll,") {
            data.split_once('\n').map_or("", |(_, rest)| rest)
        } else { data };
        for (i, line) in data.lines().enumerate().filter(|(_, l)| !l.trim().is_empty()) {
            let trimmed = line.trim_start();
            let (is_loft_obj, (x, y, z, yaw, pitch, roll, steer, spin)) = if csv {
                (false, parse_csv(line).map_err(|e| format!("{} pose {}: {e}", path.display(), i + 1))?)
            } else if trimmed.starts_with('{') {
                let obj: TraceObject = serde_json::from_str(trimmed)
                    .map_err(|e| format!("{} pose {}: {e}", path.display(), i + 1))?;
                (true, (obj.x, obj.y, obj.z, obj.yaw, obj.pitch, obj.roll, obj.steer, obj.wheel_spin))
            } else {
                (false, serde_json::from_str(trimmed)
                    .map_err(|e| format!("{} pose {}: {e}", path.display(), i + 1))?)
            };
            let (sy, cy) = yaw.sin_cos();
            let (sp, cp) = pitch.sin_cos();
            let (sr, cr) = roll.sin_cos();
            let (position, forward, normal) = if is_loft_obj {
                // Already centered in Loft Y-up (from tools/vir/convert_trace.py): pitch > 0 is nose-up.
                (
                    [x as f32, y as f32, z as f32],
                    [cy * cp, sp, -sy * cp].map(|v| v as f32),
                    [-cy * sp * cr + sy * sr, cp * cr, cy * sr + sy * sp * cr].map(|v| v as f32),
                )
            } else {
                (
                    loft([x, y, z], self.origin),
                    [cy * cp, -sp, -sy * cp].map(|v| v as f32),
                    [cy * sp * cr + sy * sr, cp * cr, cy * sr - sy * sp * cr].map(|v| v as f32),
                )
            };
            let steer = steer_angles(steer).map(|v| v as f32);
            let spin = spin_angles(spin);
            if !position.iter().chain(&steer).chain(&forward).chain(&normal).all(|v| v.is_finite())
                || !spin.iter().all(|v| v.is_finite())
            {
                return Err(format!("{} record {} exceeds pose range", path.display(), i + 1));
            }
            poses.push(Pose { position, forward, normal, steer, spin });
        }
        Ok(poses)
    }
}

#[derive(Deserialize)]
struct TraceObject {
    x: f64, y: f64, z: f64,
    yaw: f64, pitch: f64, roll: f64,
    steer: Angles, wheel_spin: Angles,
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Angles { Shared(f64), PerWheel([f64; 4]) }
type TraceRow = (f64, f64, f64, f64, f64, f64, Angles, Angles);
fn steer_angles(value: Angles) -> [f64; 4] {
    match value { Angles::Shared(v) => [v, v, 0.0, 0.0], Angles::PerWheel(values) => values }
}
fn spin_angles(value: Angles) -> [f64; 4] {
    match value { Angles::Shared(value) => [value; 4], Angles::PerWheel(values) => values }
}

fn parse_csv(line: &str) -> Result<TraceRow, String> {
    let columns = line.split(',').map(|s| s.trim().parse::<f64>())
        .collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())?;
    match columns.as_slice() {
        &[x, y, z, yaw, pitch, roll, s, w] =>
            Ok((x, y, z, yaw, pitch, roll, Angles::Shared(s), Angles::Shared(w))),
        &[x, y, z, yaw, pitch, roll, s0, s1, s2, s3, w0, w1, w2, w3] =>
            Ok((x, y, z, yaw, pitch, roll, Angles::PerWheel([s0, s1, s2, s3]), Angles::PerWheel([w0, w1, w2, w3]))),
        _ => Err("expected eight columns or four steer and four spin values after roll".into()),
    }
}
