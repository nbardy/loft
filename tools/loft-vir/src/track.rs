use loft_gltf::{PackedDraw, PbrScene, PbrScenePack, load_pbr};
use serde::Deserialize;
use std::{fs, io::Write, ops::Range, path::Path, process::{Command, Stdio}, str::FromStr};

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
    match *columns.as_slice() {
        [x, y, z, yaw, pitch, roll, s, w] =>
            Ok((x, y, z, yaw, pitch, roll, Angles::Shared(s), Angles::Shared(w))),
        [x, y, z, yaw, pitch, roll, s0, s1, s2, s3, w0, w1, w2, w3] =>
            Ok((x, y, z, yaw, pitch, roll, Angles::PerWheel([s0, s1, s2, s3]), Angles::PerWheel([w0, w1, w2, w3]))),
        _ => Err("expected eight columns or four steer and four spin values after roll".into()),
    }
}

const SUN: Vec3 = [-0.58, 0.56, 0.59];

#[derive(Clone, Copy)]
pub enum Camera { Chase, Hood, Cockpit, FrontThreeQuarter, Trackside, OakTree }
impl FromStr for Camera {
    type Err = String;
    fn from_str(value: &str) -> Result<Self, String> {
        match value {
            "chase" => Ok(Self::Chase),
            "hood" => Ok(Self::Hood),
            "cockpit" => Ok(Self::Cockpit),
            "front_3q" => Ok(Self::FrontThreeQuarter),
            "trackside" => Ok(Self::Trackside),
            "oak_tree" => Ok(Self::OakTree),
            _ => Err(format!("unknown camera {value}")),
        }
    }
}
impl Camera {
    fn view(self, anchor: Pose, car: Pose) -> (Vec3, Vec3, f32) {
        let local = |pose: Pose, x: f32, y: f32, forward: f32| point(pose.chassis(), [-x, y, forward]);
        let (eye, aim, degrees) = match self {
            Self::Chase => (local(car, 0.35, 2.5, -6.4), local(car, 0., 0.8, 6.), 61_f32),
            Self::Hood => (local(car, -0.18, 1.18, 0.55), local(car, 0., 1.05, 24.), 69.),
            Self::Cockpit => (local(car, -0.31, 0.94, -0.18), local(car, -0.28, 0.70, 24.0), 68.0),
            Self::FrontThreeQuarter => (local(car, 4.2, 1.9, 5.9), local(car, 0., 0.65, 0.1), 38.),
            Self::Trackside => (local(anchor, 12., 2.1, 16.), local(car, 0., 0.7, 0.), 27.),
            Self::OakTree => (local(anchor, 15., 3.3, 26.), local(car, 0., 0.7, 0.), 16.),
        };
        (eye, unit(sub(aim, eye)), degrees.to_radians())
    }
}

fn view_projection(eye: Vec3, forward: Vec3, fov: f32, near: f32, [w, h]: [u32; 2], frame: u32, jitter: bool) -> (Mat4, Mat4) {
    let vertical = if forward[1].abs() < 0.999 { UP } else { [0., 0., 1.] };
    let right = unit(cross(forward, vertical));
    let up = cross(right, forward);
    let back = scale(forward, -1.);
    let view = [
        [right[0], up[0], back[0], 0.], [right[1], up[1], back[1], 0.],
        [right[2], up[2], back[2], 0.], [-dot(right, eye), -dot(up, eye), -dot(back, eye), 1.],
    ];
    let world = affine(right, up, back, eye);
    let sy = (0.5 * fov).tan().recip();
    let sx = sy * h as f32 / w as f32;
    let far = 1800_f32;
    let (a, b) = (far / (near - far), near * far / (near - far));
    // Rasterization and depth reconstruction use jitter; shaders remove it from velocity only.
    let [x, y] = if jitter {
        [[0., 0.], [-0.25, 1. / 6.], [0.25, -7. / 18.], [-0.375, -1. / 18.],
            [0.125, 5. / 18.], [-0.125, -5. / 18.], [0.375, 1. / 18.], [-0.4375, 7. / 18.]][frame as usize % 8]
    } else {
        [0., 0.]
    };
    let (jx, jy) = (2. * x / w as f32, 2. * y / h as f32);
    let proj = [[sx, 0., 0., 0.], [0., sy, 0., 0.], [-jx, -jy, a, -1.], [0., 0., b, 0.]];
    let inverse = [[sx.recip(), 0., 0., 0.], [0., sy.recip(), 0., 0.],
        [0., 0., 0., b.recip()], [-jx / sx, -jy / sy, -1., a / b]];
    (mul(proj, view), mul(world, inverse))
}

// Fixed light basis plus snapped absolute light-space XY keeps a stationary surface on
// the same shadow texel as the car moves. Depth spans [-80, +120] metres along the sun ray.
fn shadow_projection(focus: Vec3, half: f32, side: u32) -> Mat4 {
    let back = unit(SUN);
    let right = unit(cross(UP, back));
    let up = cross(back, right);
    let texel = 2. * half / side as f32;
    let x = (dot(right, focus) / texel).round() * texel;
    let y = (dot(up, focus) / texel).round() * texel;
    let z = dot(back, focus);
    let view = [
        [right[0], up[0], back[0], 0.], [right[1], up[1], back[1], 0.],
        [right[2], up[2], back[2], 0.], [-x, -y, -z, 1.],
    ];
    // Looking down -Z: +80 metres towards the sun maps to zero, -120 maps to one.
    let ortho = [[half.recip(), 0., 0., 0.], [0., half.recip(), 0., 0.],
        [0., 0., -1. / 200., 0.], [0., 0., 80. / 200., 1.]];
    mul(ortho, view)
}

// VGIN terrain GLBs use JPEG; the shared importer currently decodes embedded PNG.
pub fn load_track(path: &Path) -> Result<PbrScene, String> {
    use serde_json::{Value, json};
    let original = match load_pbr(path) { Ok(scene) => return Ok(scene), Err(error) => error };
    let bytes = fs::read(path).map_err(|_| original.clone())?;
    let chunk = |offset: usize, tag: &[u8; 4]| {
        let header = bytes.get(offset..offset.checked_add(8)?)?;
        if &header[4..] != tag { return None; }
        let len = u32::from_le_bytes(header[..4].try_into().ok()?) as usize;
        bytes.get(offset + 8..)?.get(..len)
    };
    let manifest = chunk(12, b"JSON").ok_or_else(|| original.clone())?;
    let source = chunk(20 + manifest.len(), b"BIN\0").ok_or_else(|| original.clone())?;
    let mut gltf: Value = serde_json::from_slice(manifest).map_err(|_| original.clone())?;
    let mut images = gltf["images"].take();
    let views = gltf["bufferViews"].as_array_mut().ok_or_else(|| original.clone())?;
    let mut bin = source.to_vec();
    for image in images.as_array_mut().ok_or_else(|| original.clone())? {
        if image["mimeType"] != "image/jpeg" { continue; }
        let index = image["bufferView"].as_u64().ok_or("JPEG must be embedded in the VIR GLB")?;
        let view = views.get(index as usize).ok_or("invalid JPEG buffer view index")?;
        let offset = view["byteOffset"].as_u64().unwrap_or(0) as usize;
        let len = view["byteLength"].as_u64().ok_or("missing JPEG byte length")? as usize;
        let jpeg = source.get(offset..).and_then(|tail| tail.get(..len)).ok_or("truncated JPEG buffer view")?;
        let png = jpeg_png(jpeg).map_err(|e| format!("{}: terrain JPEG conversion: {e}", path.display()))?;
        bin.resize(bin.len().next_multiple_of(4), 0);
        image["bufferView"] = json!(views.len());
        image["mimeType"] = json!("image/png");
        views.push(json!({"buffer": 0, "byteOffset": bin.len(), "byteLength": png.len()}));
        bin.extend(png);
    }
    if bin.len() == source.len() { return Err(original); }
    gltf["images"] = images;
    gltf["buffers"].get_mut(0).ok_or("missing GLB binary buffer")?["byteLength"] = json!(bin.len());
    let json = serde_json::to_vec(&gltf).map_err(|e| e.to_string())?;
    let glb = loft_gltf::write_glb(&json, &bin)?;
    loft_gltf::load_pbr_bytes(&glb, path.parent()).map_err(|e| format!("{}: {e}", path.display()))
}

fn jpeg_png(jpeg: &[u8]) -> Result<Vec<u8>, String> {
    let mut child = Command::new("ffmpeg")
        .args(["-nostdin", "-v", "error", "-f", "image2pipe", "-c:v", "mjpeg", "-i", "pipe:0",
            "-frames:v", "1", "-c:v", "png", "-threads", "1", "-f", "image2pipe", "pipe:1"])
        .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped())
        .spawn().map_err(|e| format!("ffmpeg: {e}"))?;
    let mut input = child.stdin.take().expect("piped stdin");
    // Drain PNG output concurrently so neither side can fill its pipe and block the other.
    let output = std::thread::scope(|scope| {
        let _writer = scope.spawn(move || input.write_all(jpeg));
        child.wait_with_output()
    }).map_err(|e| format!("ffmpeg: {e}"))?;
    if !output.status.success() || output.stdout.is_empty() {
        return Err(format!("ffmpeg: {} {}", output.status, String::from_utf8_lossy(&output.stderr).trim()));
    }
    Ok(output.stdout)
}

pub struct Shot {
    pub camera: Camera,
    pub anchor: Pose,
    pub fps: u32,
    pub wetness: f32,
    pub jitter: bool,
}

impl Shot {
    pub fn projection(&self, car: Pose, i: u32, size: [u32; 2], shadow_side: u32) -> (Mat4, Mat4, Mat4, Vec3) {
        let (eye, forward, fov) = self.camera.view(self.anchor, car);
        let near = match self.camera {
            Camera::Cockpit => 0.05_f32,
            Camera::Chase | Camera::Hood | Camera::FrontThreeQuarter | Camera::Trackside | Camera::OakTree => 0.08,
        };
        let (vp, inverse) = view_projection(eye, forward, fov, near, size, i, self.jitter);
        let half = match self.camera {
            Camera::Cockpit => 20.,
            Camera::Chase | Camera::Hood | Camera::FrontThreeQuarter => 24.,
            Camera::Trackside | Camera::OakTree => 45.,
        };
        (vp, inverse, shadow_projection(car.position, half, shadow_side), eye)
    }

    pub fn frame_bytes(&self, (vp, inv, light, eye): (Mat4, Mat4, Mat4, Vec3),
        previous: Option<(Mat4, u32)>, i: u32, ends: [u32; 2], history_epoch: u32) -> Vec<u8> {
        let (prev, prev_i) = previous.unwrap_or((vp, i));
        // Bit zero selects the hardware transfer on the sRGB output attachment.
        // Bit one opts into Halton subpixel jitter compensation in velocity and TAA.
        let flags = if self.jitter {
            3 | ((i % 8) << 2) | ((prev_i % 8) << 5)
        } else {
            1
        };
        [vp, prev, inv].into_iter().flatten().chain([
            [eye[0], eye[1], eye[2], i as f32 / self.fps as f32],
            [SUN[0], SUN[1], SUN[2], 4.1], [1., 0.90, 0.74, self.wetness],
            [0.16, 0.38, 0.78, 1.14], [0.68, 0.75, 0.84, 0.],
        ]).chain(light).flatten().map(f32::to_bits).chain([ends[0], ends[1], history_epoch, flags])
            .flat_map(u32::to_le_bytes).collect()
    }
}

pub struct Car {
    pub first: usize,
    wheels: Vec<Option<(usize, Vec3)>>,
    bytes: Vec<u8>,
}

impl Car {
    pub fn new(scene: &PbrScene, pack: &mut PbrScenePack) -> Result<Self, String> {
        let first = pack.named_nodes.range((1, String::new())..).flat_map(|(_, rows)| rows)
            .copied().min().ok_or("car has no drawable triangles")?;
        pack.set_material_flags(|name| {
            let lc = name.to_ascii_lowercase();
            if lc.contains("asphalt") { 1 | 4 }
            else if lc.contains("paved") { 1 }
            else if lc.contains("terrain") || lc.contains("grass") || lc.contains("vgin") || lc.contains("ortho") { 8 }
            else if lc.contains("foliage") || lc.contains("tree") { 16 }
            else { 0 }
        });
        let mut wheels = vec![None; pack.draws.len() - first];
        for draw in &mut pack.draws[first..] { draw.emissive_flags[3] = 0.; }
        for node in &scene.nodes {
            let Some(mesh) = node.mesh else { continue };
            let Some(wheel) = WHEELS.iter().position(|&w| node.name == w || scene.meshes[mesh].name == w) else { continue };
            if let Some(indices) = pack.named_nodes.get(&(1, node.name.clone())) {
                for &i in indices {
                    wheels[i - first] = Some((wheel, point(pack.draws[i].model, [0.; 3])));
                }
            }
        }
        let bytes = Vec::with_capacity(wheels.len().saturating_mul(size_of::<PackedDraw>()));
        Ok(Self { first, wheels, bytes })
    }

    pub fn update(&mut self, pack: &mut PbrScenePack, pose: Pose, first_frame: bool) -> &[u8] {
        let chassis = pose.chassis();
        self.bytes.clear();
        for (i, wheel) in self.wheels.iter().enumerate() {
            let parent = wheel.map_or(chassis, |(index, pivot)| mul(chassis, pose.wheel(index, pivot)));
            let index = self.first + i;
            let model = mul(parent, pack.rest_transform(index).expect("packed car draw"));
            // Static rows never move. Snapshot only the dynamic suffix, after posing on the first frame.
            pack.draws[index].prev_model = if first_frame { model } else { pack.draws[index].model };
            pack.set_draw_transform(index, model);
            self.bytes.extend(pack.draws[index].to_bytes());
        }
        &self.bytes
    }
}

// Preserve triangle order (including blended glass). A single terrain primitive
// can span the whole circuit, so bound groups of up to 128 adjacent triangles.
pub struct CornerGroups {
    spheres: Vec<(Range<u32>, Vec3, f32)>,
    car: Range<u32>,
}

impl CornerGroups {
    pub fn new(pack: &PbrScenePack, range: Range<u32>, car_first: usize) -> Self {
        let mut start = range.start;
        let mut spheres = Vec::new();
        for draw in pack.corners[start as usize..range.end as usize].chunk_by(|a, b| a.draw_index == b.draw_index) {
            let index = draw[0].draw_index as usize;
            if index >= car_first { break; }
            for group in draw.chunks(3 * 128) {
                let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
                for corner in group {
                    let [x, y, z, _] = pack.vertices[corner.vertex as usize].position_normal_x;
                    let p = point(pack.draws[index].model, [x, y, z]);
                    for k in 0..3 { lo[k] = lo[k].min(p[k]); hi[k] = hi[k].max(p[k]); }
                }
                let center = [0, 1, 2].map(|k| lo[k].midpoint(hi[k]));
                let half = sub(hi, center);
                let end = start + group.len() as u32;
                spheres.push((start..end, center, dot(half, half).sqrt() + 0.01));
                start = end;
            }
        }
        Self { spheres, car: start..range.end }
    }

    pub fn visible(&self, matrix: Mat4, runs: &mut Vec<Range<u32>>) {
        // WebGPU clip inequalities are w ± x, w ± y, z, and w - z.
        let planes = [(0, 1., 1.), (0, -1., 1.), (1, 1., 1.), (1, -1., 1.), (2, 1., 0.), (2, -1., 1.)]
            .map(|(axis, sign, w)| {
                let [x, y, z, d] = matrix.map(|col| sign * col[axis] + w * col[3]);
                let n = [x, y, z];
                (n, d, dot(n, n).sqrt())
            });
        runs.clear();
        let visible = self.spheres.iter().filter(|(_, p, r)|
            planes.iter().all(|&(n, d, len)| dot(n, *p) + d >= -r * len));
        for range in visible.map(|v| &v.0).chain(std::iter::once(&self.car)).filter(|r| !r.is_empty()) {
            if let Some(last) = runs.last_mut() && last.end == range.start {
                last.end = range.end;
            } else {
                runs.push(range.clone());
            }
        }
    }
}
