//! Pipelined playback on a native queue. Window hosts can pass an acquired surface
//! texture to the same player used by the offscreen command.
use crate::{flag, glb, model_path, model_size};
use loft_cli::{budget::Failure, percentile_nearest_rank};
use loft_ir::{Bundle, DepthConvention, GpuFeatures, HostCaps, InstanceId, TableId};
use loft_passes::{bundle, program::Orbit, source::{Graph, Provider, workspace_root}};
use loft_runner::{Runner, frame::{FrameOptions, FrameRecord}};
use std::{
    cell::{Cell, RefCell}, collections::{BTreeMap, VecDeque}, fs,
    io::{self, BufRead, IsTerminal}, path::{Path, PathBuf},
    sync::{Arc, mpsc}, thread, time::{Duration, Instant, SystemTime},
};

pub(super) const IN_FLIGHT: usize = 3;
type Size = (u32, u32);
type Sample = Result<f64, Failure>;
type LightView = ([[f32; 4]; 4], f32, [f32; 3]);
type Files = BTreeMap<PathBuf, Option<SystemTime>>;

// Surface hosts supply the device that configured their swapchain.
pub(super) struct Gpu {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub adapter: String,
}

impl Gpu {
    pub fn native() -> Result<Self, Failure> {
        let g = loft_native::gpu().map_err(Failure::Device)?;
        Ok(Self { device: g.device, queue: g.queue, adapter: g.adapter })
    }

    pub fn timestamps(&self) -> bool { self.device.features().contains(wgpu::Features::TIMESTAMP_QUERY) }
}

pub(super) fn device_error(e: loft_runner::RunnerError) -> Failure { Failure::Device(format!("{e:?}")) }

pub(super) fn runner(g: &Gpu) -> Runner {
    Runner::attach(Arc::new(g.device.clone()), Arc::new(g.queue.clone()),
        HostCaps { depth_convention: DepthConvention::StandardZeroToOne, msaa_samples: 1, features: GpuFeatures::empty() })
}

pub(super) fn wait(g: &Gpu, index: wgpu::SubmissionIndex) -> Result<(), Failure> {
    g.device.poll(wgpu::PollType::Wait { submission_index: Some(index), timeout: None })
        .map(|_| ()).map_err(|e| Failure::Device(e.to_string()))
}

#[derive(Clone, Copy)]
pub(super) struct DrawFrame {
    pub index: u32,
    pub time: f32,
    pub yaw: f32,
    pub fov: Option<f32>,
}

impl DrawFrame {
    pub fn fixed(index: u32, time: f32) -> Self { Self { index, time, yaw: 0., fov: None } }
}

enum Camera {
    Orbit {
        orbit: Orbit, sun: [f32; 3], main: Option<TableId>, size: Size,
        light: Option<LightView>, motion: bool,
    },
    Model(Box<glb::Model>),
}

pub(super) struct Scene {
    runner: Runner, id: InstanceId, camera: Camera, pub queries: u32,
}

impl Scene {
    fn new(runner: Runner, id: InstanceId, bundle: &Bundle, camera: Camera) -> Self {
        fn stages(passes: &[loft_ir::PassDecl]) -> u32 {
            use loft_ir::PassRun;
            passes.iter().map(|p| match &p.run {
                PassRun::PassLoop { body, max_iters, .. } => stages(body).saturating_mul(*max_iters),
                PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } => 0,
                PassRun::Compute { .. } | PassRun::RenderBundle { .. } | PassRun::GenerateMips { .. } => 1,
            }).fold(0, u32::saturating_add)
        }
        // The upper bound can exceed the actual count when the runner merges draws.
        // The encoder checks the actual count against the adapter's query limit.
        let queries = stages(&bundle.passes).saturating_mul(2).clamp(2, wgpu::QUERY_SET_MAX_QUERIES);
        Self { runner, id, camera, queries }
    }

    pub fn model(runner: Runner, id: InstanceId, bundle: &Bundle, model: glb::Model) -> Self {
        Self::new(runner, id, bundle, Camera::Model(Box::new(model)))
    }

    fn encode(&mut self, enc: &mut wgpu::CommandEncoder, target: &wgpu::TextureView, frame: DrawFrame,
        slot: usize, stamps: FrameOptions<'_>) -> Result<FrameRecord, Failure>
    {
        let time = f64::from(frame.time);
        match &mut self.camera {
            Camera::Model(model) => {
                model.upload(enc, slot, frame)?;
                self.runner.encode_frame(self.id, enc, target, time, stamps)
            }
            Camera::Orbit { orbit, sun, main, size, light, motion } => {
                if *motion { let _ = self.runner.drain_events(self.id).map_err(device_error)?; }
                let mut camera = *orbit;
                let [x, y, z] = camera.eye(0.);
                let [cx, _, cz] = camera.at;
                let (s, c) = frame.yaw.sin_cos();
                camera.fixed_eye = Some([cx + c*(x-cx) + s*(z-cz), y, cz - s*(x-cx) + c*(z-cz)]);
                if let Some(fov) = frame.fov { camera.fov = fov; }
                // Runner stages these bytes in its persistent encoder-owned StagingBelt.
                let uniform = |table| {
                    let mut bytes = loft_native::frame_bytes(camera, *sun, *size, frame.time, Some(table) != *main, *light);
                    bytes[188..192].copy_from_slice(&1u32.to_le_bytes());
                    bytes
                };
                self.runner.encode_frame(self.id, enc, target, time, FrameOptions { uniform: Some(&uniform), ..stamps })
            }
        }.map_err(device_error)
    }

    fn orbit_speed(&self) -> f32 {
        match &self.camera {
            Camera::Model(_) => 0.35,
            Camera::Orbit { orbit, .. } if orbit.fixed_eye.is_none() => std::f32::consts::TAU / orbit.period,
            Camera::Orbit { .. } => 0.,
        }
    }
}

// Record the mtime before the read. A save that races compilation will trigger
// another load. Also watch missing imports so creating them can repair a bad edit.
struct Disk(RefCell<Files>);
impl Provider for Disk {
    fn read(&self, path: &Path) -> io::Result<(PathBuf, String)> {
        self.0.borrow_mut().insert(path.to_owned(), modified(path));
        Ok((path.canonicalize()?, fs::read_to_string(path)?))
    }
}

fn modified(path: &Path) -> Option<SystemTime> { fs::metadata(path).and_then(|m| m.modified()).ok() }

fn load_loft(g: &Gpu, path: &Path, size: Size, set: &[(String, f64)], view: &wgpu::TextureView, files: &mut Files)
    -> Result<Scene, Failure>
{
    let entry = std::path::absolute(path).map_err(|e| Failure::Load(e.to_string()))?;
    let root = workspace_root(&entry).ok_or_else(|| Failure::Load("cannot locate stdlib".into()))?;
    let disk = Disk(RefCell::default());
    let src = Graph::load(&root, &entry, &disk, "");
    *files = disk.0.into_inner();
    let (program, _, compiled) = loft_passes::compile(&src, set).map_err(|d| Failure::Compile(d.render(&src)))?;
    let light = Cell::new(None);
    let bundle = bundle::lower(&program, &compiled, size, |sun, bounds| {
        let alt = bounds.map(|(lo, hi, side)| loft_native::sun_camera(program.sun, lo, hi, side));
        light.set(alt);
        loft_native::frame_bytes(program.camera, program.sun, size, 0., sun, alt)
    }).map_err(Failure::Compile)?;
    let mut runner = runner(g);
    let scope = g.device.push_error_scope(wgpu::ErrorFilter::Validation);
    let prepared = runner.load_bundle_for_frame(&bundle, view, None);
    if let Some(e) = pollster::block_on(scope.pop()) { return Err(Failure::Device(e.to_string())); }
    let camera = Camera::Orbit { orbit: program.camera, sun: program.sun, size,
        main: bundle.resources.frame.as_ref().map(|f| f.main), light: light.get(), motion: !program.dispatches.is_empty() };
    Ok(Scene::new(runner, prepared.map_err(device_error)?, &bundle, camera))
}

/// One page holds one live frame or a batch of benchmark frames. Each frame
/// gets a disjoint range even when the runner coalesces passes in a wave.
pub(super) struct QueryPage {
    set: wgpu::QuerySet, resolve: wgpu::Buffer, read: wgpu::Buffer, stride: u32, used: u32,
    coverage: Vec<Vec<bool>>, ms_per_tick: f64, stream: Option<mpsc::Sender<Sample>>,
}

impl QueryPage {
    pub fn new(g: &Gpu, stride: u32, frames: u32) -> Result<Self, Failure> {
        let count = stride.checked_mul(frames).filter(|&n| (1..=wgpu::QUERY_SET_MAX_QUERIES).contains(&n))
            .ok_or_else(|| Failure::Device("invalid timestamp page size".into()))?;
        let set = g.device.create_query_set(&wgpu::QuerySetDescriptor { label: None, ty: wgpu::QueryType::Timestamp, count });
        let buf = |usage| g.device.create_buffer(&wgpu::BufferDescriptor {
            label: None, size: u64::from(count)*8, usage, mapped_at_creation: false,
        });
        use wgpu::BufferUsages as U;
        Ok(Self { set, resolve: buf(U::QUERY_RESOLVE | U::COPY_SRC), read: buf(U::COPY_DST | U::MAP_READ),
            stride, used: 0, coverage: Vec::new(), stream: None, ms_per_tick: f64::from(g.queue.get_timestamp_period()) / 1e6 })
    }

    fn options(&self) -> FrameOptions<'_> {
        FrameOptions { timestamps: Some(&self.set), timestamp_start: self.used, ..Default::default() }
    }

    pub fn resolve(&mut self, enc: &mut wgpu::CommandEncoder, tx: mpsc::Sender<Sample>) {
        if self.coverage.is_empty() { return; }
        let required = std::mem::take(&mut self.coverage);
        // Vulkan waits on every query in a resolve range. Pack only pairs the
        // runner actually encoded, leaving unused capacity outside the range.
        let count = std::mem::take(&mut self.used);
        if count == 0 {
            let _ = tx.send(Err(Failure::Device("frame has no GPU timestamp intervals".into())));
            return;
        }
        let bytes = u64::from(count) * 8;
        enc.resolve_query_set(&self.set, 0..count, &self.resolve, 0);
        enc.copy_buffer_to_buffer(&self.resolve, 0, &self.read, 0, Some(bytes));
        let (buffer, period) = (self.read.clone(), self.ms_per_tick);
        enc.map_buffer_on_submit(&self.read, wgpu::MapMode::Read, ..bytes, move |status| {
            let mapped = status.map_err(|e| e.to_string()).and_then(|()| buffer.get_mapped_range(..bytes).map_err(|e| e.to_string()));
            match mapped {
                Ok(data) => {
                    let mut rows: &[u8] = &data;
                    for mask in required {
                        let (row, rest) = rows.split_at(mask.len() * 16);
                        rows = rest;
                        let _ = tx.send(interval(row, &mask).map(|n| n as f64 * period));
                    }
                    drop(data);
                    buffer.unmap();
                }
                Err(e) => { let _ = tx.send(Err(Failure::Device(e))); }
            }
        });
    }
}

fn interval(row: &[u8], mask: &[bool]) -> Result<u64, Failure> {
    let (mut first, mut last) = (u64::MAX, 0);
    for (&[start, end], &needed) in row.as_chunks::<8>().0.as_chunks::<2>().0.iter().zip(mask) {
        if needed {
            let (start, end) = (u64::from_le_bytes(start), u64::from_le_bytes(end));
            if start == 0 || end < start { return Err(Failure::Device("invalid GPU timestamps".into())); }
            first = first.min(start);
            last = last.max(end);
        }
    }
    last.checked_sub(first).filter(|&t| t > 0).ok_or_else(|| Failure::Device("missing GPU frame interval".into()))
}

pub(super) struct Frames {
    targets: [(wgpu::Texture, wgpu::TextureView); IN_FLIGHT],
    in_flight: VecDeque<wgpu::SubmissionIndex>,
    next: usize,
}

impl Frames {
    pub fn new(g: &Gpu, size: Size) -> Result<Self, Failure> {
        if size.0.min(size.1) == 0 || size.0.max(size.1) > g.device.limits().max_texture_dimension_2d {
            return Err(Failure::Usage("resolution exceeds device limits".into()));
        }
        let targets = std::array::from_fn(|_| {
            let tex = g.device.create_texture(&wgpu::TextureDescriptor {
                label: Some("play output"), size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2, format: loft_native::COLOR,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC, view_formats: &[],
            });
            let view = tex.create_view(&Default::default());
            (tex, view)
        });
        Ok(Self { targets, next: 0, in_flight: VecDeque::with_capacity(IN_FLIGHT) })
    }

    pub fn view(&self, i: usize) -> &wgpu::TextureView { &self.targets[i].1 }
    pub fn texture(&self, i: usize) -> &wgpu::Texture { &self.targets[i].0 }

    pub fn begin(&mut self, g: &Gpu) -> Result<usize, Failure> {
        if self.in_flight.len() == IN_FLIGHT { wait(g, self.in_flight.pop_front().unwrap())?; }
        let slot = self.next;
        self.next = (slot + 1) % IN_FLIGHT;
        Ok(slot)
    }

    pub fn finish(&mut self, g: &Gpu) -> Result<(), Failure> {
        if let Some(last) = self.in_flight.pop_back() { wait(g, last)?; }
        self.in_flight.clear();
        Ok(())
    }

    pub fn submit(&mut self, g: &Gpu, scene: &mut Scene, frame: DrawFrame, slot: usize,
        surface: Option<&wgpu::TextureView>, mut timer: Option<&mut QueryPage>) -> Result<(), Failure>
    {
        // A separate command buffer orders the old Metal resolve before query reuse.
        // Submit both together so playback still makes one queue submission per frame.
        let resolved = timer.as_deref_mut().and_then(|page| {
            let tx = page.stream.as_ref().filter(|_| !page.coverage.is_empty())?.clone();
            let mut enc = g.device.create_command_encoder(&Default::default());
            page.resolve(&mut enc, tx);
            Some(enc.finish())
        });
        let mut enc = g.device.create_command_encoder(&Default::default());
        let target = surface.unwrap_or_else(|| self.view(slot));
        let record = scene.encode(&mut enc, target, frame, slot, timer.as_deref().map_or_else(FrameOptions::default, QueryPage::options))?;
        if let Some(page) = timer {
            if record.timestamp_required.len() > page.stride as usize / 2 {
                return Err(Failure::Device("timestamp coverage exceeds reserved query range".into()));
            }
            page.used += record.timestamp_required.len() as u32 * 2;
            page.coverage.push(record.timestamp_required);
        }
        self.in_flight.push_back(g.queue.submit(resolved.into_iter().chain([enc.finish()])));
        Ok(())
    }
}

/// A window can acquire textures on its event loop and present one frame per redraw.
pub struct Player {
    gpu: Arc<Gpu>, ring: Frames, scene: Scene, timers: Vec<QueryPage>,
    tx: mpsc::Sender<Sample>, rx: mpsc::Receiver<Sample>, index: u32, size: Size,
}

impl Player {
    pub fn open(device: wgpu::Device, queue: wgpu::Queue, path: &Path, size: Size, overrides: &[(String, f64)]) -> Result<Self, Failure> {
        let gpu = Arc::new(Gpu { device, queue, adapter: String::new() });
        Self::load(gpu, path, size, overrides, &mut Files::new())
    }

    fn load(gpu: Arc<Gpu>, path: &Path, size: Size, set: &[(String, f64)], files: &mut Files) -> Result<Self, Failure> {
        let ring = Frames::new(&gpu, size)?;
        let scene = if model_path(path) {
            glb::load(&gpu, path, size, set, ring.view(0))?.0
        } else {
            load_loft(&gpu, path, size, set, ring.view(0), files)?
        };
        let (tx, rx) = mpsc::channel();
        let timers = Self::timers(&gpu, &scene, &tx)?;
        Ok(Self { gpu, ring, scene, timers, tx, rx, index: 0, size })
    }

    fn timers(g: &Gpu, scene: &Scene, tx: &mpsc::Sender<Sample>) -> Result<Vec<QueryPage>, Failure> {
        (0..if g.timestamps() { IN_FLIGHT } else { 0 }).map(|_| {
            let mut page = QueryPage::new(g, scene.queries, 1)?;
            page.stream = Some(tx.clone());
            Ok(page)
        }).collect()
    }

    /// Submit to an acquired surface texture on this player's device. The window
    /// owns acquisition, reconfiguration and event dispatch. Angles are radians.
    pub fn play_on_surface(&mut self, texture: wgpu::SurfaceTexture, time: f32, yaw: f32, fov: Option<f32>) -> Result<Vec<f64>, Failure> {
        if !time.is_finite() || time < 0. || !yaw.is_finite()
            || fov.is_some_and(|x| !(x > 0. && x < std::f32::consts::PI))
        {
            return Err(Failure::Usage("invalid frame time or camera angle".into()));
        }
        if (texture.texture.width(), texture.texture.height()) != self.size {
            return Err(Failure::Usage("surface dimensions differ from the player".into()));
        }
        let view = texture.texture.create_view(&Default::default());
        self.draw(time, yaw, fov, Some(&view))?;
        self.gpu.queue.present(texture);
        self.rx.try_iter().collect()
    }

    fn draw(&mut self, time: f32, yaw: f32, fov: Option<f32>, view: Option<&wgpu::TextureView>) -> Result<(), Failure> {
        let slot = self.ring.begin(&self.gpu)?;
        let frame = DrawFrame { index: self.index, time, yaw, fov };
        self.ring.submit(&self.gpu, &mut self.scene, frame, slot, view, self.timers.get_mut(slot))?;
        self.index = self.index.wrapping_add(1);
        Ok(())
    }

    /// Retire the tail and return its GPU intervals in milliseconds.
    pub fn finish(&mut self) -> Result<Vec<f64>, Failure> {
        self.ring.finish(&self.gpu)?;
        if self.timers.iter().any(|p| !p.coverage.is_empty()) {
            let mut enc = self.gpu.device.create_command_encoder(&Default::default());
            for page in &mut self.timers { page.resolve(&mut enc, self.tx.clone()); }
            wait(&self.gpu, self.gpu.queue.submit([enc.finish()]))?;
        }
        self.rx.try_iter().collect()
    }
}

struct Watch {
    changes: mpsc::Receiver<Result<(Scene, Instant), Failure>>,
    _stop: mpsc::Sender<()>,
}

impl Watch {
    fn start(player: &Player, path: PathBuf, set: Vec<(String, f64)>, mut files: Files) -> Result<Self, Failure> {
        let (gpu, view, size) = (Arc::clone(&player.gpu), player.ring.view(0).clone(), player.size);
        let (tx, changes) = mpsc::sync_channel(1);
        let (stop, stopped) = mpsc::channel();
        thread::Builder::new().name("loft reload".into()).spawn(move || {
            while stopped.recv_timeout(Duration::from_millis(50)) == Err(mpsc::RecvTimeoutError::Timeout) {
                if files.iter().all(|(p, t)| modified(p) == *t) { continue; }
                let started = Instant::now();
                let mut dependencies = Files::new();
                let result = load_loft(&gpu, &path, size, &set, &view, &mut dependencies);
                if result.is_ok() {
                    files = dependencies;
                } else {
                    // Keep watching the last good graph and any newly discovered broken dependency.
                    for (path, stamp) in &mut files { *stamp = modified(path); }
                    files.extend(dependencies);
                }
                if tx.send(result.map(|scene| (scene, started))).is_err() { break; }
            }
        }).map_err(|e| Failure::Load(e.to_string()))?;
        Ok(Self { changes, _stop: stop })
    }
}

fn fov_degrees(value: &str) -> Result<f32, Failure> {
    value.parse::<f32>().ok().filter(|&x| x > 0. && x < 180.).map(f32::to_radians)
        .ok_or_else(|| Failure::Usage("fov must be between 0 and 180 degrees, exclusive".into()))
}

fn radians_per_second(value: &str) -> Result<f32, Failure> {
    value.parse::<f32>().ok().filter(|x| x.is_finite())
        .ok_or_else(|| Failure::Usage("orbit speed must be finite radians per second".into()))
}

fn report(g: &Gpu, size: Size, elapsed: Duration, wall: &mut [f64], samples: &mut [f64]) {
    if wall.is_empty() { return; }
    wall.sort_by(f64::total_cmp);
    samples.sort_by(f64::total_cmp);
    let gpu = if samples.is_empty() { "gpu_p50_ms=unavailable gpu_p95_ms=unavailable".into() } else {
        format!("gpu_p50_ms={:.3} gpu_p95_ms={:.3}", percentile_nearest_rank(samples, 0.5), percentile_nearest_rank(samples, 0.95))
    };
    println!("adapter={} resolution={}x{} frames={} wall_fps={:.2} p50_ms={:.3} p95_ms={:.3} {gpu}",
        g.adapter, size.0, size.1, wall.len(), wall.len() as f64 / elapsed.as_secs_f64(),
        percentile_nearest_rank(wall, 0.5), percentile_nearest_rank(wall, 0.95));
}

pub(super) fn run(mut args: Vec<String>, set: &[(String, f64)]) -> Result<(), Failure> {
    let size = model_size(&mut args)?;
    let count = flag(&mut args, "--frames")?.map(|s| s.parse::<u32>().ok().filter(|&n| n > 0)
        .ok_or_else(|| Failure::Usage("--frames requires a positive integer".into()))).transpose()?;
    let mut fov = flag(&mut args, "--fov")?.as_deref().map(fov_degrees).transpose()?;
    let speed = flag(&mut args, "--orbit-speed")?.as_deref().map(radians_per_second).transpose()?;
    let watch = args.iter().any(|a| a == "--watch");
    let headless = args.iter().any(|a| a == "--headless");
    args.retain(|a| a != "--watch" && a != "--headless");
    let [_, path] = args.as_slice() else {
        return Err(Failure::Usage("usage: loft play SCENE.loft|MODEL.glb|MODEL.gltf [--size WxH] [--frames N] [--watch] [--headless] [--orbit-speed RAD/S] [--fov DEG] [--set K=V]".into()));
    };
    let path = Path::new(path);
    if !model_path(path) && path.extension().is_none_or(|ext| ext != "loft") {
        return Err(Failure::Usage("play requires a .loft, .glb or .gltf file".into()));
    }
    if watch && model_path(path) { return Err(Failure::Usage("--watch takes a .loft scene".into())); }
    let limit = count.or_else(|| (!watch && (headless || !io::stdout().is_terminal())).then_some(240));
    let mut files = Files::new();
    let mut player = Player::load(Arc::new(Gpu::native()?), path, size, set, &mut files)?;
    let watcher = watch.then(|| Watch::start(&player, path.into(), set.to_vec(), files)).transpose()?;
    let (input, commands) = mpsc::sync_channel(8);
    if limit.is_none() || io::stdin().is_terminal() {
        if io::stdin().is_terminal() {
            eprintln!("Camera commands (press Enter): left, right, speed RAD/S, fov DEG, quit");
        }
        thread::Builder::new().name("loft input".into()).spawn(move || {
            for line in io::stdin().lock().lines().map_while(Result::ok) {
                if input.send(line).is_err() { return; }
            }
        }).map_err(|e| Failure::Usage(e.to_string()))?;
    } else { drop(input); }
    let mut speed = speed.unwrap_or_else(|| player.scene.orbit_speed());
    let (mut yaw, mut frames) = (0f32, 0u64);
    let started = Instant::now();
    let (mut block, mut previous) = (started, started);
    let (mut wall, mut samples) = (Vec::new(), Vec::new());
    'render: while limit.is_none_or(|n| frames < u64::from(n)) {
        let tick = Instant::now();
        loop {
            let line = match commands.try_recv() {
                Ok(line) => line,
                Err(mpsc::TryRecvError::Disconnected) if limit.is_none() => break 'render,
                Err(mpsc::TryRecvError::Disconnected | mpsc::TryRecvError::Empty) => break,
            };
            let result = match line.split_whitespace().collect::<Vec<_>>().as_slice() {
                ["quit"] => break 'render,
                ["left"] => { yaw -= 0.1; Ok(()) }
                ["right"] => { yaw += 0.1; Ok(()) }
                ["speed", s] => radians_per_second(s).map(|n| speed = n),
                ["fov", s] => fov_degrees(s).map(|n| fov = Some(n)),
                [] => Ok(()),
                _ => Err(Failure::Usage("expected left, right, speed RAD/S, fov DEG or quit".into())),
            };
            if let Err(e) = result { eprintln!("{}", e.exit().1); }
        }
        if let Some(change) = watcher.as_ref().and_then(|w| w.changes.try_recv().ok()) {
            match change {
                Ok((mut next, since)) => {
                    if let (Camera::Orbit { orbit: old, .. }, Camera::Orbit { orbit, .. }) = (&player.scene.camera, &mut next.camera) {
                        *orbit = *old;
                    }
                    // With the same query capacity the ring can retire the old
                    // draws normally. wgpu retains their resources until completion.
                    if player.scene.queries != next.queries {
                        samples.extend(player.finish()?);
                        player.timers = Player::timers(&player.gpu, &next, &player.tx)?;
                    }
                    player.scene = next;
                    eprintln!("reloaded in {:.1} ms", since.elapsed().as_secs_f64() * 1000.);
                }
                Err(e) => eprintln!("{}", e.exit().1),
            }
        }
        yaw = (yaw + speed * (tick - previous).as_secs_f32()).rem_euclid(std::f32::consts::TAU);
        previous = tick;
        player.draw((tick - started).as_secs_f32(), yaw, fov, None)?;
        for ms in player.rx.try_iter() { samples.push(ms?); }
        frames += 1;
        wall.push(tick.elapsed().as_secs_f64() * 1000.);
        if limit.is_none() && block.elapsed() >= Duration::from_secs(1) {
            report(&player.gpu, size, block.elapsed(), &mut wall, &mut samples);
            wall.clear();
            samples.clear();
            block = Instant::now();
        }
    }
    samples.extend(player.finish()?);
    report(&player.gpu, size, block.elapsed(), &mut wall, &mut samples);
    Ok(())
}
