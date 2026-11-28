//! Native execution of the Phase 1.5 picture and motion fixtures.
mod motion;
mod reuse;
pub mod ray_query;
pub use motion::{motion_layout, sample_motion, sample_motion_timed};

use loft_ir::{
    DepthConvention, GpuFeatures, HostCaps, InstanceId, IrTy, KindId, ModuleId, ParamId,
    ParamMeta, TableId, precision::Precision,
};
use loft_passes::emit::Aov;
use loft_passes::program::{Orbit, Program, abi};
use loft_runner::{Runner, frame::FrameOptions};
use std::collections::VecDeque;
use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock, atomic::{AtomicBool, Ordering}};
use std::time::Instant;

pub struct Gpu {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub adapter: String,
    raw_adapter: wgpu::Adapter,
    pub device_signature: String,
    pub timestamps: bool,
    /// The disk pipeline cache's file name, when the backend has one (Vulkan); `None` on Metal.
    pub cache_key: Option<String>,
}

/// A high-performance device; timestamps when the adapter grants them.
pub fn gpu() -> Result<Gpu, String> { ray_query::request_auto() }

static F32_ONLY: AtomicBool = AtomicBool::new(matches!(loft_ir::precision::DEFAULT, Precision::F32));
/// The process-wide precision choice, set once by `loft --precision f32`. Loading reads it.
pub fn set_precision(p: Precision) { F32_ONLY.store(p == Precision::F32, Ordering::Relaxed); }
pub fn precision() -> Precision { if F32_ONLY.load(Ordering::Relaxed) { Precision::F32 } else { Precision::Decided } }

pub const COLOR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;
/// Maximum quiet `load_control` p50 in milliseconds.
pub const QUIET_CONTROL_P50_MS: f64 = 1.10;

/// What loading built and how long each step took (milliseconds).
#[derive(Clone, Debug, Default)]
pub struct LoadStats {
    pub modules: usize,
    pub render_pipelines: usize,
    pub compute_pipelines: usize,
    pub hardware_ray_query: bool,
    pub modules_ms: f64,
    pub pipelines_ms: f64,
    pub resources_ms: f64,
    pub load_bake_commands: u32,
    pub load_bake_gpu_ms: Option<f64>,
    pub load_bake_pass_ms: Vec<(String, f64)>,
    pub load_bake_ticks: Vec<u64>,
    /// Bytes read from the disk pipeline cache (0: none on this backend, or a cold cache).
    pub cache_bytes: usize,
    /// Each pipeline's own creation time on its thread (ms), to see which one sets the cold load.
    pub pipeline_ms: Vec<(String, f64)>,
}

pub struct Loaded {
    size: (u32, u32),
    camera: Orbit,
    sun: [f32; 3],
    light_view: Option<(M4, f32, [f32; 3])>,
    frame_table: TableId,
    runner: Mutex<Runner>,
    id: InstanceId,
    kind_tables: Vec<TableId>,
    twin_sources: Vec<naga::Module>,
    luts: Vec<f32>,
    kind_words: Vec<[u32; 4]>,
    params: Mutex<(Vec<f32>, bool)>,
    visibility: Mutex<reuse::Reuse>,
    shadow: Option<(u16, u32, Mutex<reuse::Reuse>)>,
    color: wgpu::Texture,
    planes: [TableId; 2],
    color_view: wgpu::TextureView,
    clock: Option<Clock>,
    pub stats: LoadStats,
    /// The precision this load ran with, including the recorded half-storage fallback.
    pub precision: loft_ir::precision::Resolved,
}

/// Timestamps at the start and end of every pass, resolved after the frame.
struct Clock {
    set: wgpu::QuerySet,
    resolve: wgpu::Buffer,
    read: wgpu::Buffer,
    period_ns: f64,
    coverage: Mutex<(Vec<bool>, Vec<usize>)>,
}

/// One submitted frame's GPU timestamps in pass order.
#[derive(serde::Serialize)]
pub struct FrameTiming {
    pub serial: usize,
    pub commands: u32,
    pub gpu_ms: f64,
    pub pass_ms: Vec<f64>,
    /// Encoded-pass order. Known empty work and reused raster pairs are explicitly optional.
    pub ticks: Vec<u64>,
    pub timestamp_required: Vec<bool>,
}

/// One run of consecutive scene frames with a load control `[p50, p95]` measured right before and right after it.
#[derive(serde::Serialize)]
pub struct Block {
    pub index: usize,
    pub control_before: [f64; 2],
    pub control_after: [f64; 2],
    pub frames: Vec<FrameTiming>,
}

impl Block {
    /// The GPU was ours for the whole run, as far as one-sided brackets can tell.
    pub fn quiet(&self) -> bool {
        self.control_before[0] <= QUIET_CONTROL_P50_MS && self.control_after[0] <= QUIET_CONTROL_P50_MS
    }
}

struct ClockRead {
    submission: wgpu::SubmissionIndex,
    mapped: std::sync::mpsc::Receiver<Result<(), wgpu::BufferAsyncError>>,
    skipped: Vec<usize>,
    required: Vec<bool>,
}

fn param_words(words: &[f32]) -> Vec<ParamMeta> {
    words.iter().enumerate().map(|(w, &v)| ParamMeta {
        id: ParamId(w as u32), name: w.to_string(), ty: IrTy::F32, offset_bytes: w as u32 * 4,
        default: [v, 0., 0., 0.], range: None,
    }).collect()
}

fn runner_error(err: loft_runner::RunnerError) -> String { format!("{err:?}") }

fn read_words<T>(g: &Gpu, buffer: &wgpu::Buffer, parse: fn([u8; 4]) -> T) -> Result<Vec<T>, String> {
    let bytes = loft_runner::read_buffer(&g.device, &g.queue, buffer).map_err(runner_error)?;
    Ok(bytes.as_chunks::<4>().0.iter().copied().map(parse).collect())
}

impl Clock {
    fn new(g: &Gpu, n: u32) -> Self {
        use wgpu::BufferUsages as U;
        let buf = |label, usage| g.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some(label), size: (u64::from(n) * 8).max(16), usage, mapped_at_creation: false,
        });
        Self {
            set: g.device.create_query_set(&wgpu::QuerySetDescriptor {
                label: Some("GPU timer"), ty: wgpu::QueryType::Timestamp, count: n,
            }),
            resolve: buf("ts resolve", U::QUERY_RESOLVE | U::COPY_SRC),
            read: buf("ts read", U::COPY_DST | U::MAP_READ),
            period_ns: f64::from(g.queue.get_timestamp_period()),
            coverage: Mutex::new((vec![true; n as usize / 2], vec![])),
        }
    }

    // Metal exposes stale end samples if the resolve is encoded before the render
    // submission completes. Each slot keeps its own query set until after unmap.
    fn resolve_completed(&self, g: &Gpu) -> ClockRead {
        // Resolve only encoded pairs, retaining explicit coverage for zero-work passes.
        let (required, skipped) = self.coverage.lock().unwrap().clone();
        let (n, bytes) = (required.len() as u32 * 2, required.len() as u64 * 16);
        let ((), submission) = g.try_submit(|enc| {
            enc.resolve_query_set(&self.set, 0..n, &self.resolve, 0);
            enc.copy_buffer_to_buffer(&self.resolve, 0, &self.read, 0, Some(bytes));
            Ok(())
        }).unwrap();
        let (tx, mapped) = std::sync::mpsc::channel();
        self.read.map_async(wgpu::MapMode::Read, ..bytes, move |r| { let _ = tx.send(r); });
        ClockRead { submission, mapped, skipped, required }
    }

    fn collect(&self, g: &Gpu, read: ClockRead) -> Result<(Vec<u64>, Vec<bool>), String> {
        g.wait(Some(read.submission))?;
        read.mapped.try_recv().map_err(|e| format!("timestamp callback: {e}"))?
            .map_err(|e| format!("timestamp map: {e}"))?;
        let mut ticks: Vec<u64> = {
            let view = self.read.get_mapped_range(..read.required.len() as u64 * 16).map_err(|e| e.to_string())?;
            view.as_chunks::<8>().0.iter().copied().map(u64::from_le_bytes).collect()
        };
        self.read.unmap();
        let ClockRead { mut required, skipped, .. } = read;
        validate_ticks(&ticks, &required)?;
        for pass in skipped {
            let at = 2 * pass;
            ticks.splice(at..at, [0, 0]);
            required.insert(pass, false);
        }
        Ok((ticks, required))
    }

    fn read(&self, g: &Gpu) -> Result<(Vec<u64>, Vec<bool>), String> { g.wait(None)?; self.collect(g, self.resolve_completed(g)) }
    fn ms(&self, ticks: u64) -> f64 { ticks as f64 * self.period_ns / 1e6 }
    fn read_single_pass_ms(&self, g: &Gpu) -> Result<f64, String> { let (t, _) = self.read(g)?; Ok(self.ms(t[1] - t[0])) }

    fn timing(&self, serial: usize, commands: u32, (ticks, required): (Vec<u64>, Vec<bool>)) -> Result<FrameTiming, String> {
        let (first, last) = validate_ticks(&ticks, &required)?;
        // Passes can overlap on Metal, including their ends.
        let pass_ms = ticks.as_chunks::<2>().0.iter().zip(&required).scan(first, |end, (&[_, next], &needed)| {
            Some(if needed { self.ms(next.saturating_sub(std::mem::replace(end, next))) } else { 0.0 })
        }).collect();
        Ok(FrameTiming { serial, commands, gpu_ms: self.ms(last - first), pass_ms, ticks, timestamp_required: required })
    }
}

fn validate_ticks(ticks: &[u64], required: &[bool]) -> Result<(u64, u64), String> {
    if ticks.len() != required.len() * 2 { return Err("timestamp coverage length mismatch".into()); }
    let mut span = None;
    for (&[start, end], &needed) in ticks.as_chunks::<2>().0.iter().zip(required) {
        if !needed { continue; }
        if start == 0 || end == 0 || end < start {
            return Err(format!("unusable required timestamps {ticks:?}; required {required:?}"));
        }
        span = Some(span.map_or((start, end), |(first, last): (u64, u64)| (first.min(start), last.max(end))));
    }
    span.filter(|(first, last)| last > first).ok_or_else(|| "no positive required GPU timestamp span".into())
}

impl Gpu {
    fn features(&self) -> GpuFeatures {
        let has = self.device.features();
        let mut features = GpuFeatures::empty();
        features.set(GpuFeatures::RAY_QUERY, has.contains(wgpu::Features::EXPERIMENTAL_RAY_QUERY));
        features.set(GpuFeatures::F16, has.contains(wgpu::Features::SHADER_F16));
        features
    }

    fn runner(&self, features: GpuFeatures) -> Runner {
        Runner::attach(Arc::new(self.device.clone()), Arc::new(self.queue.clone()), HostCaps {
            depth_convention: DepthConvention::StandardZeroToOne, msaa_samples: 1, features,
        })
    }

    fn attach_runner(&self) -> Runner {
        self.runner(self.features()).with_pipeline_clock(|| {
            static START: OnceLock<Instant> = OnceLock::new();
            START.get_or_init(Instant::now).elapsed()
        })
    }

    fn wait(&self, submission_index: Option<wgpu::SubmissionIndex>) -> Result<(), String> {
        self.device.poll(wgpu::PollType::Wait { submission_index, timeout: None }).map(|_| ()).map_err(|e| e.to_string())
    }

    fn try_submit<T>(&self, f: impl FnOnce(&mut wgpu::CommandEncoder) -> Result<T, String>) -> Result<(T, wgpu::SubmissionIndex), String> {
        let mut enc = self.device.create_command_encoder(&Default::default());
        Ok((f(&mut enc)?, self.queue.submit([enc.finish()])))
    }

    fn tex(&self, label: &str, size: (u32, u32), format: wgpu::TextureFormat, usage: wgpu::TextureUsages) -> wgpu::Texture {
        self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some(label), size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2, format, usage, view_formats: &[],
        })
    }

    pub fn triangle_control_ms(&self, size: (u32, u32)) -> Result<f64, String> { self.triangle_control(size).map(|[p50, _]| p50) }
    pub fn triangle_control(&self, size: (u32, u32)) -> Result<[f64; 2], String> { self.control(size, "return vec4(0.25, 0.5, 0.75, 1.);") }

    /// A full-screen ALU loop long enough to detect contention during a scene-length GPU workload.
    pub fn load_control(&self, size: (u32, u32)) -> Result<[f64; 2], String> {
        self.control(size, "var x = p.x * 0.001 + p.y * 0.0007;
            for (var i = 0u; i < 48u; i++) { x = fract(sin(x * 12.9898 + f32(i)) * 43758.5453); }
            return vec4(x, 0.5, 0.75, 1.);")
    }

    fn control(&self, size: (u32, u32), fragment: &str) -> Result<[f64; 2], String> {
        if !self.timestamps { return Err("the speed control needs GPU timestamps".into()); }
        let view = self.tex("speed control", size, wgpu::TextureFormat::Rgba8Unorm, wgpu::TextureUsages::RENDER_ATTACHMENT)
            .create_view(&Default::default());
        use loft_ir::{Bundle, ElemFormat, IndirectDraw, ModuleBlob, PassDecl, PassId, PassRun, QueueClass, ShaderTarget,
            TableDecl, TableLifetime, TargetDesc};
        let source = format!("@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {{
            let p = array(vec2(-1., -1.), vec2(3., -1.), vec2(-1., 3.)); return vec4(p[i], 0., 1.); }}
            @fragment fn fs(@builtin(position) p: vec4f) -> @location(0) vec4f {{ {fragment} }}");
        let bytes = source.as_bytes();
        let bundle = Bundle {
            modules: vec![ModuleBlob { id: ModuleId(0), target: ShaderTarget::Wgsl, hash: *blake3::hash(bytes).as_bytes(), bytes: bytes.into() }],
            tables: vec![TableDecl { id: TableId(0), format: ElemFormat::U32, lifetime: TableLifetime::Static,
                stride_bytes: 4, capacity: 4, initial: [3_u32, 1, 0, 0].map(u32::to_le_bytes).as_flattened().into() }],
            passes: vec![PassDecl { id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: Box::new([]),
                run: PassRun::RenderBundle { draws: Box::new([IndirectDraw { module: ModuleId(0), vertex_entry: "vs".into(),
                    fragment_entry: "fs".into(), args: TableId(0), offset_bytes: 0, vertex: None, index: None }]),
                    color_targets: Box::new([TargetDesc { table: TableId(1) }]), depth: None, msaa: 1 } }],
            ..Default::default()
        };
        let mut runner = self.attach_runner();
        let id = runner.load_bundle(&bundle).map_err(runner_error)?;
        runner.prepare_frame(id, &view).map_err(runner_error)?;
        let (c, mut times) = (Clock::new(self, 2), [0.; 36]);
        for ms in &mut times {
            self.try_submit(|enc| runner.encode_frame(id, enc, &view, 0., FrameOptions {
                timestamps: Some(&c.set), ..Default::default()
            }).map_err(runner_error))?;
            *ms = c.read_single_pass_ms(self)?;
        }
        let measured = &mut times[4..];
        measured.sort_by(f64::total_cmp);
        Ok([measured[16], measured[29]])
    }
}

impl Loaded {
    pub fn new(g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>) -> Result<Self, String> {
        Self::with_aov(g, p, size, nonce, Aov::Beauty)
    }

    pub fn with_aov(g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>, aov: Aov) -> Result<Self, String> {
        let (started, d) = (Instant::now(), &g.device);
        if size.0 == 0 || size.1 == 0 || size.0.max(size.1) > d.limits().max_texture_dimension_2d {
            return Err("frame dimensions exceed device limits".into());
        }
        let frame = |sun, alt: Option<([f32; 3], [f32; 3], u32)>| frame_bytes(
            p.camera, p.sun, size, 0., sun, alt.map(|(lo, hi, side)| sun_camera(p.sun, lo, hi, side)));
        let plan = loft_passes::bundle::lower_program(p, param_words(&p.params), size, loft_passes::bundle::Options {
            nonce, overdraw: aov == Aov::Overdraw, picture_only: true,
            // Tile-local draws exceeded the command budget (OPEN.md, 26 Nov 2026).
            segment_tiles: false,
            hardware_ray_query: loft_runner::ray_query::has_aabb_capacity(d, p.instances.len()),
            precision: precision(), features: g.features(),
        }, frame)?;
        let color_format = if aov == Aov::Beauty { COLOR } else { wgpu::TextureFormat::Rgba8Unorm };
        let color = g.tex("color", size, color_format, wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC);
        let color_view = color.create_view(&Default::default());
        let cache_path = g.cache_key.as_ref().map(|k| Path::new("out/meta/pipeline_cache").join(k).with_extension(format!("{}.bin", nonce.unwrap_or(0))));
        let cache_data = cache_path.as_ref().and_then(|path| std::fs::read(path).ok());
        #[allow(unsafe_code)]
        let cache = cache_path.as_ref().map(|_| unsafe {
            d.create_pipeline_cache(&wgpu::PipelineCacheDescriptor { label: Some("loft"), data: cache_data.as_deref(), fallback: true })
        });
        let mut runner = g.attach_runner().with_adapter(g.raw_adapter.clone(), cache.clone());
        let (layouts_start, scope) = (Instant::now(), d.push_error_scope(wgpu::ErrorFilter::Validation));
        let prepared = runner.load_bundle_for_frame(&plan.bundle, &color_view, None);
        if let Some(err) = pollster::block_on(scope.pop()) { return Err(err.to_string()); }
        let id = prepared.map_err(runner_error)?;
        g.wait(None)?;
        let creates = runner.pipeline_creates(id).map_err(runner_error)?;
        let hardware_ray_query = plan.bundle.passes.iter().flat_map(|pass| &pass.bindings)
            .any(|b| b.access == loft_ir::BindAccess::AccelerationStructure);
        let mut stats = LoadStats {
            modules: plan.bundle.modules.len(), hardware_ray_query,
            render_pipelines: creates.render.len(), compute_pipelines: creates.compute.len(),
            modules_ms: (layouts_start - started).as_secs_f64() * 1e3,
            pipelines_ms: layouts_start.elapsed().as_secs_f64() * 1e3,
            cache_bytes: cache_data.as_ref().map_or(0, Vec::len),
            pipeline_ms: creates.render.iter().chain(&creates.compute).cloned().collect(), ..Default::default()
        };
        if let (Some(path), Some(data)) = (cache_path, cache.and_then(|c| c.get_data())) {
            let parent = path.parent().expect("cache directory");
            if std::fs::create_dir_all(parent).is_ok()
                && let Ok(mut tmp) = tempfile::NamedTempFile::new_in(parent)
                && std::io::Write::write_all(&mut tmp, &data).is_ok()
            { let _ = tmp.persist(path); }
        }
        let (resource_started, stages) = (Instant::now(), runner.load_stage_count(id).map_err(runner_error)?);
        if stages != 0 {
            let clock = g.timestamps.then(|| Clock::new(g, stages * 2));
            let (report, _) = g.try_submit(|enc| runner.encode_load(id, enc, clock.as_ref().map(|c| &c.set)).map_err(runner_error))?;
            if !p.bakes.is_empty() {
                stats.load_bake_commands = report.commands;
                if let Some(c) = clock {
                    let timing = c.timing(0, report.commands, c.read(g)?)?;
                    stats.load_bake_gpu_ms = Some(timing.gpu_ms);
                    stats.load_bake_pass_ms = report.stages.into_iter().zip(timing.pass_ms).collect();
                    stats.load_bake_ticks = timing.ticks;
                }
            }
        }
        let photons = p.path.as_ref().is_some_and(|p| matches!(p.integrator, loft_passes::emit::paths::Integrator::Spectral));
        let indexed = |k: &loft_passes::program::KindTable| aov != Aov::Overdraw && p.modules[k.module].naga.entry_points.iter().any(|e| e.name == "vs_grid");
        let visibility = Mutex::new(reuse::Reuse::visibility(p, indexed));
        let shadow = reuse::Reuse::shadow_pass(p, plan.shadow_wave, photons, indexed);
        let clock = g.timestamps.then(|| Clock::new(g, 2 * (p.passes.len() as u32 + u32::from(photons))));
        let kind_tables = (0..p.kinds.len()).map(|i| plan.bundle.rows[&KindId(i as u32)]).collect();
        let kind_words = p.kinds.iter().enumerate().scan(0, |base, (i, k)| {
            let start = *base; *base += k.n_rows; Some([i as u32, start, k.n_rows, 0])
        }).collect();
        let frame_table = plan.bundle.resources.frame.as_ref().ok_or("missing frame declaration")?.main;
        stats.resources_ms = resource_started.elapsed().as_secs_f64() * 1e3;
        Ok(Self {
            size, camera: p.camera, sun: p.sun,
            light_view: plan.shadow.map(|(lo, hi, side)| sun_camera(p.sun, lo, hi, side)),
            frame_table, runner: Mutex::new(runner), id, kind_tables,
            twin_sources: p.kinds.iter().map(|k| p.modules[k.module].naga.clone()).collect(),
            luts: p.luts.clone(), kind_words, params: Mutex::new((p.params.clone(), false)),
            visibility, shadow, color, planes: [plan.visibility, plan.depth], color_view, clock, stats, precision: plan.precision,
        })
    }

    pub fn set_param_word(&self, word: usize, value: f32) -> Result<(), String> {
        let mut params = self.params.lock().unwrap();
        let slot = params.0.get_mut(word).ok_or("unknown parameter word")?;
        if slot.to_bits() != value.to_bits() {
            self.runner.lock().unwrap().set_param(self.id, ParamId(word as u32), &[value]).map_err(runner_error)?;
            *slot = value;
            params.1 = true;
        }
        Ok(())
    }

    pub fn baked_texture(&self, name: &str) -> Option<wgpu::Texture> { self.runner.lock().unwrap().image(self.id, name).map(|t| t.as_ref().clone()) }
    pub fn frame(&self, g: &Gpu, t: f32) -> u32 { self.frame_samples(g, t, 1) }
    pub fn frame_samples(&self, g: &Gpu, t: f32, samples: u32) -> u32 { self.try_frame_samples(g, t, samples).expect("prepared frame") }
    /// `frame_samples` for hosts that report a recording error instead of panicking.
    /// On `Err` nothing was submitted and retained-draw state was forgotten, so the next call redraws.
    pub fn try_frame_samples(&self, g: &Gpu, t: f32, samples: u32) -> Result<u32, String> {
        self.submit_frame(g, t, samples, self.clock.as_ref()).map(|s| s.0)
    }

    fn submit_frame(&self, g: &Gpu, t: f32, samples: u32, clock: Option<&Clock>) -> Result<(u32, wgpu::SubmissionIndex), String> {
        // Hold the state and runner locks until submission.
        let (mut params, mut runner, mut visibility) = (self.params.lock().unwrap(), self.runner.lock().unwrap(), self.visibility.lock().unwrap());
        let reuse_vis = !matches!(*visibility, reuse::Reuse::EveryFrame) && !visibility.needs_draw(&self.uniform(t, samples, false), params.1);
        let skip = self.shadow.as_ref().filter(|(_, _, reuse)| !reuse.lock().unwrap().needs_draw(&self.uniform(t, samples, true), params.1));
        let uniform = |table| self.uniform(t, samples, table != self.frame_table);
        let options = FrameOptions {
            uniform: Some(&uniform), timestamps: clock.map(|c| &c.set),
            omit_wave: skip.map(|x| x.0), omit_waves: if reuse_vis { &[1] } else { &[] }, ..Default::default()
        };
        let (report, submission) = match g.try_submit(|enc| {
            runner.encode_frame(self.id, enc, &self.color_view, t.into(), options).map_err(runner_error)
        }) {
            Ok(ok) => ok,
            Err(error) => {
                visibility.forget();
                if let Some((_, _, reuse)) = &self.shadow { reuse.lock().unwrap().forget(); }
                return Err(error);
            }
        };
        if let Some(clock) = clock {
            let mut skipped: Vec<_> = reuse_vis.then_some(1).into_iter().collect();
            skipped.extend(skip.map(|x| x.1 as usize));
            *clock.coverage.lock().unwrap() = (report.timestamp_required, skipped);
        }
        params.1 = false;
        Ok((report.commands, submission))
    }

    fn uniform(&self, t: f32, samples: u32, sun: bool) -> Vec<u8> {
        let mut bytes = frame_bytes(self.camera, self.sun, self.size, t, sun, self.light_view);
        bytes[188..192].copy_from_slice(&samples.to_le_bytes());
        bytes
    }

    /// Profile a finite stream on this device's queue. Immediate reads use one
    /// slot. Deferred reads keep up to eight serials live with identical markers.
    pub fn profile_frames(&self, g: &Gpu, times: impl IntoIterator<Item = f32>, deferred: bool) -> Result<Vec<FrameTiming>, String> {
        let clock = self.clock.as_ref().ok_or("GPU timestamps are unavailable")?;
        let depth: usize = if deferred { 8 } else { 1 };
        let clocks: Vec<_> = (0..depth).map(|_| Clock::new(g, clock.set.count())).collect();
        type Sub = (usize, u32, wgpu::SubmissionIndex, Arc<AtomicBool>);
        type Res = (usize, u32, ClockRead);
        let (mut submitted, mut resolving, mut timings) = (VecDeque::<Sub>::new(), VecDeque::<Res>::new(), Vec::new());
        let resolve_ready = |sub: &mut VecDeque<Sub>, res: &mut VecDeque<Res>| {
            while sub.front().is_some_and(|f| f.3.load(Ordering::Acquire)) {
                let (serial, commands, _, _) = sub.pop_front().expect("completed frame");
                res.push_back((serial, commands, clocks[serial % depth].resolve_completed(g)));
            }
        };
        let collect_oldest = |res: &mut VecDeque<Res>, out: &mut Vec<_>| -> Result<(), String> {
            let (serial, commands, read) = res.pop_front().ok_or("timestamp slot did not resolve")?;
            let c = &clocks[serial % depth];
            out.push(c.timing(serial, commands, c.collect(g, read)?)?);
            Ok(())
        };
        for (serial, t) in times.into_iter().enumerate() {
            if submitted.len() + resolving.len() == depth {
                if resolving.is_empty() {
                    g.wait(Some(submitted.front().expect("full timestamp ring").2.clone()))?;
                    resolve_ready(&mut submitted, &mut resolving);
                }
                collect_oldest(&mut resolving, &mut timings)?;
            }
            let (commands, submission) = self.submit_frame(g, t, 1, Some(&clocks[serial % depth]))?;
            let complete = Arc::new(AtomicBool::new(false));
            let flag = Arc::clone(&complete);
            g.queue.on_submitted_work_done(move || flag.store(true, Ordering::Release));
            submitted.push_back((serial, commands, submission, complete));
            if deferred {
                g.device.poll(wgpu::PollType::Poll).map_err(|e| e.to_string())?;
                resolve_ready(&mut submitted, &mut resolving);
            }
        }
        if let Some((_, _, submission, _)) = submitted.back() {
            g.wait(Some(submission.clone()))?;
            resolve_ready(&mut submitted, &mut resolving);
        }
        if !submitted.is_empty() { return Err("frame completion callback did not run".into()); }
        while !resolving.is_empty() { collect_oldest(&mut resolving, &mut timings)?; }
        Ok(timings)
    }

    /// Bracket each block with load controls and retry contended blocks at the same frame times.
    pub fn profile_blocks(&self, g: &Gpu, size: (u32, u32), times: &[f32], block: usize, retries: usize) -> Result<Vec<Block>, String> {
        // The first frames after the control's own pipeline and clock activity are slow on a quiet machine too.
        const SETTLE: usize = 3;
        let (mut attempts, mut before) = (Vec::new(), g.load_control(size)?);
        for (index, chunk) in times.chunks(block).enumerate() {
            let start = index * block;
            let settle = if start == 0 { &chunk[..SETTLE.min(chunk.len())] } else { &times[start.saturating_sub(SETTLE)..start] };
            for _ in 0..=retries {
                let run = self.profile_frames(g, settle.iter().chain(chunk).copied(), true)?;
                let after = g.load_control(size)?;
                let b = Block { index, control_before: before, control_after: after, frames: run.into_iter().skip(settle.len()).collect() };
                before = after;
                let quiet = b.quiet();
                attempts.push(b);
                if quiet { break; }
            }
        }
        Ok(attempts)
    }

    /// Read total and per-pass GPU milliseconds after the submitted frame completes.
    pub fn gpu_ms(&self, g: &Gpu) -> Result<Option<(f64, Vec<f64>)>, String> { Ok(self.gpu_timing(g)?.map(|t| (t.gpu_ms, t.pass_ms))) }
    pub fn gpu_timing(&self, g: &Gpu) -> Result<Option<FrameTiming>, String> { self.clock.as_ref().map(|c| c.timing(0, 0, c.read(g)?)).transpose() }
    /// The presented picture, tightly packed RGBA8 (sRGB), top row first.
    pub fn pixels(&self, g: &Gpu) -> Result<Vec<u8>, String> { loft_runner::read_texture(&g.device, &g.queue, &self.color, 0).map_err(runner_error) }

    pub fn picture_planes(&self, g: &Gpu) -> Result<(Vec<u8>, Vec<u8>), String> {
        let runner = self.runner.lock().unwrap();
        let read = |id| -> Result<Vec<u8>, String> {
            let tex = runner.export_texture(self.id, id).ok_or("missing picture plane")?;
            loft_runner::read_texture(&g.device, &g.queue, &tex, 0).map_err(runner_error)
        };
        let [visibility, depth] = self.planes;
        Ok((read(visibility)?.as_chunks::<8>().0.iter().flat_map(|p| p[..4].iter().copied()).collect(), read(depth)?))
    }

    /// The twin: runs kind `k`'s queries on the GPU at samples of 8 floats each; returns 16 floats each.
    pub fn twin(&self, g: &Gpu, k: usize, samples: &[f32]) -> Result<Vec<f32>, String> {
        if samples.is_empty() { return Ok(vec![]); }
        let src_rows = self.runner.lock().unwrap().export_buffer(self.id, self.kind_tables[k]).ok_or("missing rows table")?;
        let (bundle, rows, output) = loft_passes::bundle::lower_twin(
            self.twin_sources[k].clone(), &self.luts, self.kind_words[k], src_rows.size(),
            param_words(&self.params.lock().unwrap().0),
            frame_bytes(self.camera, self.sun, self.size, 0., false, self.light_view), samples,
        )?;
        let mut runner = g.attach_runner();
        let id = runner.load_bundle(&bundle).map_err(runner_error)?;
        runner.bind_external_buffer(id, rows, src_rows).map_err(runner_error)?;
        g.try_submit(|enc| runner.encode_frame(id, enc, &self.color_view, 0., Default::default()).map_err(runner_error))?;
        let out_buf = runner.export_buffer(id, output).ok_or("missing twin output")?;
        read_words(g, &out_buf, f32::from_le_bytes)
    }
}

pub fn frame_bytes(camera: Orbit, light: [f32; 3], size: (u32, u32), t: f32, sun: bool, light_view: Option<(M4, f32, [f32; 3])>) -> Vec<u8> {
    let eye = camera.eye(t);
    let vp = mul(perspective(camera.fov, size.0 as f32 / size.1 as f32, 0.05, 400.0), look_at(eye, camera.at));
    let s = norm(light);
    let (light_vp, texel, dir) = light_view.unwrap_or(([[0.0; 4]; 4], 0.0, [0.0; 3]));
    let (vp, eye) = if sun { (light_vp, dir) } else { (vp, eye) };
    let mut b = Vec::with_capacity(abi::FRAME_BYTES as usize);
    b.extend(vp.into_iter().chain(invert(vp)).flatten().chain([eye[0], eye[1], eye[2], t, s[0], s[1], s[2], texel]).flat_map(f32::to_le_bytes));
    let cols = size.0.div_ceil(abi::TILE);
    b.extend([size.0, size.1, cols, cols * size.1.div_ceil(abi::TILE), 0, u32::from(sun), u32::from(light_view.is_some()), 0].into_iter().flat_map(u32::to_le_bytes));
    b.extend(light_vp.into_iter().flatten().flat_map(f32::to_le_bytes));
    debug_assert_eq!(b.len() as u64, abi::FRAME_BYTES);
    b
}

type M4 = [[f32; 4]; 4];
fn dot(a: [f32; 3], b: [f32; 3]) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn norm(a: [f32; 3]) -> [f32; 3] { let l = dot(a, a).sqrt(); a.map(|x| x / l) }
fn mul(a: M4, b: M4) -> M4 { b.map(|col| std::array::from_fn(|row| (0..4).map(|k| a[k][row] * col[k]).sum())) }

/// The sun's orthographic camera around a box: (view-projection, texel size in metres, ray direction).
pub fn sun_camera(sun: [f32; 3], lo: [f32; 3], hi: [f32; 3], side: u32) -> (M4, f32, [f32; 3]) {
    let (s, c) = (norm(sun), [0, 1, 2].map(|i| 0.5 * (lo[i] + hi[i])));
    let r = 0.5 * (0..3).map(|i| (hi[i] - lo[i]).powi(2)).sum::<f32>().sqrt() + 0.05;
    let view = look_at([0, 1, 2].map(|i| c[i] + s[i] * r), c);
    let proj = [[1.0 / r, 0.0, 0.0, 0.0], [0.0, 1.0 / r, 0.0, 0.0], [0.0, 0.0, -1.0 / (100.0 + r), 0.0], [0.0, 0.0, 0.0, 1.0]];
    (mul(proj, view), 2.0 * r / side as f32, s.map(|x| -x))
}

fn perspective(fov: f32, aspect: f32, near: f32, far: f32) -> M4 {
    let h = 1.0 / (0.5 * fov).tan();
    [[h / aspect, 0.0, 0.0, 0.0], [0.0, h, 0.0, 0.0], [0.0, 0.0, far / (near - far), -1.0], [0.0, 0.0, near * far / (near - far), 0.0]]
}

fn look_at(eye: [f32; 3], at: [f32; 3]) -> M4 {
    let cross = |a: [f32; 3], b: [f32; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let f = norm([at[0] - eye[0], at[1] - eye[1], at[2] - eye[2]]);
    let s = norm(cross(f, [0.0, 1.0, 0.0]));
    let u = cross(s, f);
    [[s[0], u[0], -f[0], 0.0], [s[1], u[1], -f[1], 0.0], [s[2], u[2], -f[2], 0.0], [-dot(s, eye), -dot(u, eye), dot(f, eye), 1.0]]
}

/// Gauss-Jordan in f64 with partial pivoting.
fn invert(m: M4) -> M4 {
    let mut a = [[0.0f64; 8]; 4];
    for (r, row) in a.iter_mut().enumerate() {
        for (dst, col) in row.iter_mut().zip(m) { *dst = f64::from(col[r]); }
        row[4 + r] = 1.0;
    }
    for c in 0..4 {
        let p = (c..4).max_by(|&x, &y| a[x][c].abs().total_cmp(&a[y][c].abs())).expect("rows");
        a.swap(c, p);
        let d = a[c][c];
        for v in &mut a[c] { *v /= d; }
        let pivot = a[c];
        for (_, row) in a.iter_mut().enumerate().filter(|&(r, _)| r != c) {
            let f = row[c];
            for (v, pv) in row.iter_mut().zip(pivot) { *v -= f * pv; }
        }
    }
    std::array::from_fn(|c| std::array::from_fn(|r| a[r][4 + c] as f32))
}

#[cfg(test)]
mod timestamp_tests {
    use super::validate_ticks;
    #[test]
    fn replay_coverage_rejects_missing_required_samples() {
        let ticks = [0, 0, 87664305607208, 87664305668541, 87664306238625, 87664306309833];
        assert_eq!(validate_ticks(&ticks, &[false, true, true]).unwrap(), (ticks[2], ticks[5]));
        assert!(validate_ticks(&ticks, &[true, true, true]).is_err());
        for i in 2..6 {
            let mut missing = ticks;
            missing[i] = 0;
            assert!(validate_ticks(&missing, &[false, true, true]).is_err());
        }
        assert!(validate_ticks(&[0; 6], &[false, true, true]).is_err());
        assert!(validate_ticks(&ticks, &[false; 3]).is_err());
        assert!(validate_ticks(&ticks, &[true; 5]).is_err());
        // A valid frame whose later passes end before an earlier one (loft-cli profile fixture on Metal).
        let overlap = [93352607917125, 93352607926250, 93352607949250, 93352608450041, 93352608077416,
                       93352608085291, 93352608450458, 93352608477750, 93352608491250, 93352609391083];
        assert_eq!(validate_ticks(&overlap, &[true; 5]).unwrap(), (overlap[0], overlap[9]));
    }
}
