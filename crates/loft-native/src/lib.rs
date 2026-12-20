//! Native execution of the Phase 1.5 picture and motion fixtures.
mod motion;
pub mod ray_query;
pub use loft_ir::execution::{LoadReport, VariantPolicy};
pub use motion::{sample_motion, sample_motion_timed, sample_motion_with_params};

use loft_ir::{DepthConvention, GpuFeatures, HostCaps, InstanceId, IrTy, ModuleId, ParamId, ParamMeta, TableId, precision::Precision};
use loft_passes::{emit::Aov, program::{Orbit, Program, abi}};
use loft_runner::{Runner, frame::FrameOptions};
use std::{collections::{BTreeMap, VecDeque}, path::Path, sync::{Arc, Mutex, OnceLock, atomic::{AtomicBool, Ordering}}, time::Instant};

const SAMPLES: std::ops::Range<usize> = 188..192;

pub struct Gpu {
    pub device: wgpu::Device, pub queue: wgpu::Queue, pub adapter: String, raw_adapter: wgpu::Adapter,
    pub device_signature: String, pub timestamps: bool, pub cache_key: Option<String>,
}
pub fn gpu() -> Result<Gpu, String> { ray_query::request_auto() }

static F32_ONLY: AtomicBool = AtomicBool::new(matches!(loft_ir::precision::DEFAULT, Precision::F32));
pub fn set_precision(p: Precision) { F32_ONLY.store(p == Precision::F32, Ordering::Relaxed); }
pub fn precision() -> Precision { if F32_ONLY.load(Ordering::Relaxed) { Precision::F32 } else { Precision::Decided } }

pub const COLOR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;
pub const QUIET_CONTROL_P50_MS: f64 = 1.10;

#[derive(Clone, Debug, Default)]
pub struct LoadStats {
    pub modules: usize, pub render_pipelines: usize, pub compute_pipelines: usize, pub hardware_ray_query: bool,
    pub modules_ms: f64, pub pipelines_ms: f64, pub resources_ms: f64, pub load_bake_commands: u32,
    pub load_bake_gpu_ms: Option<f64>, pub load_bake_pass_ms: Vec<(String, f64)>, pub load_bake_ticks: Vec<u64>,
    pub cache_bytes: usize, pub pipeline_ms: Vec<(String, f64)>,
}

pub struct Loaded {
    size: (u32, u32), aov: Aov, camera: Orbit, sun: [f32; 3], light_view: Option<(M4, f32, [f32; 3])>,
    frame_table: Option<TableId>, runner: Mutex<Runner>, id: InstanceId, kind_tables: Vec<TableId>,
    named_tables: BTreeMap<String, TableId>, pass_waves: Vec<(String, u16, bool)>,
    twin_sources: Vec<naga::Module>, luts: Vec<f32>, kind_words: Vec<[u32; 4]>,
    params: Mutex<(Vec<f32>, bool)>,
    color: Option<(wgpu::Texture, wgpu::TextureView)>, planes: Option<[TableId; 2]>, clock: Option<Clock>,
    load_report: LoadReport,
    pub stats: LoadStats, pub precision: loft_ir::precision::Resolved,
}

struct Clock { set: wgpu::QuerySet, resolve: wgpu::Buffer, read: wgpu::Buffer, period_ns: f64, coverage: Mutex<(Vec<bool>, Vec<usize>)> }

#[derive(serde::Serialize)]
pub struct FrameTiming {
    pub serial: usize, pub commands: u32, pub gpu_ms: f64, pub pass_ms: Vec<f64>,
    pub ticks: Vec<u64>, pub timestamp_required: Vec<bool>,
}

#[derive(serde::Serialize)]
pub struct Block { pub index: usize, pub control_before: [f64; 2], pub control_after: [f64; 2], pub frames: Vec<FrameTiming> }
impl Block {
    pub fn quiet(&self) -> bool { self.control_before[0] <= QUIET_CONTROL_P50_MS && self.control_after[0] <= QUIET_CONTROL_P50_MS }
}

struct ClockRead {
    submission: wgpu::SubmissionIndex,
    mapped: std::sync::mpsc::Receiver<Result<(), wgpu::BufferAsyncError>>,
    skipped: Vec<usize>, required: Vec<bool>,
}

fn param_words(words: &[f32]) -> Vec<ParamMeta> {
    words.iter().enumerate().map(|(w, &v)| ParamMeta { id: ParamId(w as u32), name: w.to_string(), ty: IrTy::F32, offset_bytes: w as u32 * 4, default: [v, 0., 0., 0.], range: None }).collect()
}
fn runner_error(err: loft_runner::RunnerError) -> String { format!("{err:?}") }
fn read_words<T>(g: &Gpu, buffer: &wgpu::Buffer, parse: fn([u8; 4]) -> T) -> Result<Vec<T>, String> {
    Ok(loft_runner::read_buffer(&g.device, &g.queue, buffer).map_err(runner_error)?.as_chunks::<4>().0.iter().copied().map(parse).collect())
}

impl Clock {
    fn new(g: &Gpu, n: u32) -> Self {
        use wgpu::BufferUsages as U;
        let size = (u64::from(n) * 8).max(16);
        Self {
            set: g.device.create_query_set(&wgpu::QuerySetDescriptor { label: Some("GPU timer"), ty: wgpu::QueryType::Timestamp, count: n }),
            resolve: g.buf("ts resolve", size, U::QUERY_RESOLVE | U::COPY_SRC),
            read: g.buf("ts read", size, U::COPY_DST | U::MAP_READ),
            period_ns: f64::from(g.queue.get_timestamp_period()),
            coverage: Mutex::new((vec![true; n as usize / 2], vec![])),
        }
    }

    fn resolve_completed(&self, g: &Gpu) -> ClockRead {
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

    fn collect(&self, g: &Gpu, read: ClockRead, serial: usize, commands: u32) -> Result<FrameTiming, String> {
        g.wait(Some(read.submission))?;
        read.mapped.try_recv().map_err(|e| format!("timestamp callback: {e}"))?.map_err(|e| format!("timestamp map: {e}"))?;
        let mut ticks: Vec<u64> = {
            let view = self.read.get_mapped_range(..read.required.len() as u64 * 16).map_err(|e| e.to_string())?;
            view.as_chunks::<8>().0.iter().copied().map(u64::from_le_bytes).collect()
        };
        self.read.unmap();
        let ClockRead { mut required, skipped, .. } = read;
        let (first, last) = validate_ticks(&ticks, &required)?;
        for pass in skipped { ticks.splice(2 * pass..2 * pass, [0, 0]); required.insert(pass, false); }
        let ms = |count: u64| count as f64 * self.period_ns / 1e6;
        let pass_ms = ticks.as_chunks::<2>().0.iter().zip(&required).scan(first, |end, (&[_, next], &needed)| {
            Some(if needed { ms(next.saturating_sub(std::mem::replace(end, next))) } else { 0.0 })
        }).collect();
        Ok(FrameTiming { serial, commands, gpu_ms: ms(last - first), pass_ms, ticks, timestamp_required: required })
    }

    fn read(&self, g: &Gpu, commands: u32) -> Result<FrameTiming, String> { g.wait(None)?; self.collect(g, self.resolve_completed(g), 0, commands) }
}

fn validate_ticks(ticks: &[u64], required: &[bool]) -> Result<(u64, u64), String> {
    if ticks.len() != required.len() * 2 { return Err("timestamp coverage length mismatch".into()); }
    let mut span = None;
    for (&[start, end], &needed) in ticks.as_chunks::<2>().0.iter().zip(required) {
        if !needed { continue; }
        if start == 0 || end == 0 || end < start { return Err(format!("unusable required timestamps {ticks:?}; required {required:?}")); }
        span = Some(span.map_or((start, end), |(lo, hi): (u64, u64)| (lo.min(start), hi.max(end))));
    }
    span.filter(|(lo, hi)| hi > lo).ok_or_else(|| "no positive required GPU timestamp span".into())
}

impl Gpu {
    /// Complete set of Loft hardware capabilities supported by this negotiated `wgpu::Device`.
    pub fn gpu_features(&self) -> GpuFeatures {
        loft_runner::device_gpu_features(&self.device)
    }

    fn features(&self) -> GpuFeatures { self.gpu_features() }

    fn runner(&self, features: GpuFeatures) -> Runner {
        Runner::attach(Arc::new(self.device.clone()), Arc::new(self.queue.clone()), HostCaps { depth_convention: DepthConvention::StandardZeroToOne, msaa_samples: 1, features })
    }
    fn attach_runner(&self) -> Runner {
        self.runner(self.features()).with_pipeline_clock(|| { static START: OnceLock<Instant> = OnceLock::new(); START.get_or_init(Instant::now).elapsed() })
    }
    fn wait(&self, submission_index: Option<wgpu::SubmissionIndex>) -> Result<(), String> {
        self.device.poll(wgpu::PollType::Wait { submission_index, timeout: None }).map(|_| ()).map_err(|e| e.to_string())
    }
    fn try_submit<T>(&self, f: impl FnOnce(&mut wgpu::CommandEncoder) -> Result<T, String>) -> Result<(T, wgpu::SubmissionIndex), String> {
        let mut enc = self.device.create_command_encoder(&Default::default());
        Ok((f(&mut enc)?, self.queue.submit([enc.finish()])))
    }
    fn buf(&self, label: &str, size: u64, usage: wgpu::BufferUsages) -> wgpu::Buffer {
        self.device.create_buffer(&wgpu::BufferDescriptor { label: Some(label), size, usage, mapped_at_creation: false })
    }
    fn tex(&self, label: &str, size: (u32, u32), format: wgpu::TextureFormat, usage: wgpu::TextureUsages) -> wgpu::Texture {
        self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some(label), size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2, format, usage, view_formats: &[],
        })
    }

    pub fn triangle_control_ms(&self, size: (u32, u32)) -> Result<f64, String> { self.triangle_control(size).map(|[p50, _]| p50) }
    pub fn triangle_control(&self, size: (u32, u32)) -> Result<[f64; 2], String> { self.control(size, "return vec4(0.25, 0.5, 0.75, 1.);") }
    pub fn load_control(&self, size: (u32, u32)) -> Result<[f64; 2], String> {
        self.control(size, "var x = p.x * 0.001 + p.y * 0.0007;\nfor (var i = 0u; i < 48u; i++) { x = fract(sin(x * 12.9898 + f32(i)) * 43758.5453); }\nreturn vec4(x, 0.5, 0.75, 1.);")
    }

    fn control(&self, size: (u32, u32), fragment: &str) -> Result<[f64; 2], String> {
        use loft_ir::{Bundle, ElemFormat, IndirectDraw, ModuleBlob, PassDecl, PassId, PassRun, QueueClass, ShaderTarget, TableDecl, TableLifetime, TargetDesc};
        if !self.timestamps { return Err("the speed control needs GPU timestamps".into()); }
        let view = self.tex("speed control", size, wgpu::TextureFormat::Rgba8Unorm, wgpu::TextureUsages::RENDER_ATTACHMENT).create_view(&Default::default());
        let src = format!("@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {{ let p = array(vec2(-1., -1.), vec2(3., -1.), vec2(-1., 3.)); return vec4(p[i], 0., 1.); }}\n@fragment fn fs(@builtin(position) p: vec4f) -> @location(0) vec4f {{ {fragment} }}");
        let b = src.as_bytes();
        let bundle = Bundle {
            modules: vec![ModuleBlob { id: ModuleId(0), target: ShaderTarget::Wgsl, hash: *blake3::hash(b).as_bytes(), bytes: b.into() }],
            tables: vec![TableDecl { id: TableId(0), format: ElemFormat::U32, lifetime: TableLifetime::Static, stride_bytes: 4, capacity: 4, initial: [3_u32, 1, 0, 0].map(u32::to_le_bytes).as_flattened().into() }],
            passes: vec![PassDecl { id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: Box::new([]), run: PassRun::RenderBundle {
                draws: Box::new([IndirectDraw { module: ModuleId(0), vertex_entry: "vs".into(), fragment_entry: "fs".into(), args: TableId(0), offset_bytes: 0, vertex: None, index: None }]),
                color_targets: Box::new([TargetDesc { table: TableId(1) }]), depth: None, msaa: 1,
            } }], ..Default::default()
        };
        let mut runner = self.attach_runner();
        let id = runner.load_bundle(&bundle).map_err(runner_error)?;
        runner.prepare_frame(id, &view).map_err(runner_error)?;
        let (c, mut times) = (Clock::new(self, 2), [0.; 36]);
        for ms in &mut times {
            self.try_submit(|enc| runner.encode_frame(id, enc, &view, 0., FrameOptions { timestamps: Some(&c.set), ..Default::default() }).map_err(runner_error))?;
            *ms = c.read(self, 0)?.gpu_ms;
        }
        times[4..].sort_by(f64::total_cmp);
        Ok([times[20], times[33]])
    }
}

impl Loaded {
    pub fn new(g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>) -> Result<Self, String> {
        Self::with_aov(g, p, size, nonce, Aov::Beauty)
    }

    pub fn with_aov(g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>, aov: Aov) -> Result<Self, String> {
        Self::prepare(g, p, size, nonce, aov, true, VariantPolicy::Fastest)
    }

    /// Load a scene under an explicit `VariantPolicy` (`Fastest`, `ForcePortable`, or `StrictDetOnly`).
    pub fn with_policy(g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>, aov: Aov, policy: VariantPolicy) -> Result<Self, String> {
        Self::prepare(g, p, size, nonce, aov, true, policy)
    }

    /// Load the full schedule, including fixed-step passes, for offscreen execution.
    pub fn for_schedule(g: &Gpu, p: &Program, size: (u32, u32)) -> Result<Self, String> {
        Self::prepare(g, p, size, None, Aov::Beauty, false, VariantPolicy::Fastest)
    }

    /// Load the full schedule under an explicit `VariantPolicy`.
    pub fn for_schedule_with_policy(g: &Gpu, p: &Program, size: (u32, u32), policy: VariantPolicy) -> Result<Self, String> {
        Self::prepare(g, p, size, None, Aov::Beauty, false, policy)
    }

    fn prepare(
        g: &Gpu, p: &Program, size: (u32, u32), nonce: Option<u32>,
        aov: Aov, picture_only: bool, policy: VariantPolicy,
    ) -> Result<Self, String> {
        let (started, d) = (Instant::now(), &g.device);
        if size.0 == 0 || size.1 == 0 || size.0.max(size.1) > d.limits().max_texture_dimension_2d { return Err("frame dimensions exceed device limits".into()); }
        let frame = |sun, alt: Option<([f32; 3], [f32; 3], u32)>| frame_bytes(p.camera, p.sun, size, 0., sun, alt.map(|(lo, hi, side)| sun_camera(p.sun, lo, hi, side)));
        let plan = loft_passes::bundle::lower_program(p, param_words(&p.params), size, loft_passes::bundle::Options {
            nonce, overdraw: aov == Aov::Overdraw, picture_only, segment_tiles: false,
            hardware_ray_query: loft_runner::ray_query::has_aabb_capacity(d, p.instances.len()),
            precision: precision(), features: g.features(), ..Default::default()
        }, frame)?;
        let color = plan.bundle.passes.iter().any(|p| matches!(p.run, loft_ir::PassRun::RenderBundle { .. })).then(|| {
            let texture = g.tex("color", size, if aov == Aov::Beauty { COLOR } else { wgpu::TextureFormat::Rgba8Unorm }, wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC);
            let view = texture.create_view(&Default::default());
            (texture, view)
        });
        let cache_path = g.cache_key.as_ref().map(|k| Path::new("out/meta/pipeline_cache").join(k).with_extension(format!("{}.bin", nonce.unwrap_or(0))));
        let cache_data = cache_path.as_ref().and_then(|path| std::fs::read(path).ok());
        #[allow(unsafe_code)]
        let cache = cache_path.as_ref().map(|_| unsafe { d.create_pipeline_cache(&wgpu::PipelineCacheDescriptor { label: Some("loft"), data: cache_data.as_deref(), fallback: true }) });
        let mut runner = g.attach_runner().with_adapter(g.raw_adapter.clone(), cache.clone());
        let (layouts_start, scope) = (Instant::now(), d.push_error_scope(wgpu::ErrorFilter::Validation));
        let prepared = match &color {
            Some((_, view)) => runner.load_bundle_for_frame_with_policy(&plan.bundle, view, None, policy),
            None => runner.load_bundle_with_policy(&plan.bundle, policy),
        };
        if let Some(err) = pollster::block_on(scope.pop()) { return Err(err.to_string()); }
        let load_report = prepared.map_err(runner_error)?;
        let id = load_report.instance;
        g.wait(None)?;
        let creates = runner.pipeline_creates(id).map_err(runner_error)?;
        let mut stats = LoadStats {
            modules: plan.bundle.modules.len(), render_pipelines: creates.render.len(), compute_pipelines: creates.compute.len(),
            hardware_ray_query: plan.bundle.passes.iter().flat_map(|pass| &pass.bindings).any(|b| b.access == loft_ir::BindAccess::AccelerationStructure),
            modules_ms: (layouts_start - started).as_secs_f64() * 1e3, pipelines_ms: layouts_start.elapsed().as_secs_f64() * 1e3,
            cache_bytes: cache_data.as_ref().map_or(0, Vec::len), pipeline_ms: creates.render.iter().chain(&creates.compute).cloned().collect(), ..Default::default()
        };
        if let (Some(path), Some(data)) = (cache_path, cache.and_then(|c| c.get_data())) {
            let parent = path.parent().expect("cache directory");
            if std::fs::create_dir_all(parent).is_ok() && let Ok(mut tmp) = tempfile::NamedTempFile::new_in(parent)
                && std::io::Write::write_all(&mut tmp, &data).is_ok() { let _ = tmp.persist(path); }
        }
        let (resource_started, stages) = (Instant::now(), runner.load_stage_count(id).map_err(runner_error)?);
        if stages != 0 {
            let clock = g.timestamps.then(|| Clock::new(g, stages * 2));
            let (report, _) = g.try_submit(|enc| runner.encode_load(id, enc, clock.as_ref().map(|c| &c.set)).map_err(runner_error))?;
            if !p.bakes.is_empty() {
                stats.load_bake_commands = report.commands;
                if let Some(c) = clock {
                    let timing = c.read(g, report.commands)?;
                    (stats.load_bake_gpu_ms, stats.load_bake_pass_ms, stats.load_bake_ticks) = (Some(timing.gpu_ms), report.stages.into_iter().zip(timing.pass_ms).collect(), timing.ticks);
                }
            }
        }
        let queries = loft_runner::frame::stage_bound(&plan.bundle).saturating_mul(2).min(wgpu::QUERY_SET_MAX_QUERIES);
        let frame_table = plan.bundle.resources.frame.as_ref().map(|frame| frame.main);
        stats.resources_ms = resource_started.elapsed().as_secs_f64() * 1e3;
        Ok(Self {
            size, aov, camera: p.camera, sun: p.sun, light_view: plan.shadow.map(|(lo, hi, side)| sun_camera(p.sun, lo, hi, side)),
            frame_table, runner: Mutex::new(runner), id, kind_tables: plan.bundle.rows.values().copied().collect(),
            named_tables: plan.named_tables, pass_waves: plan.pass_waves,
            twin_sources: p.kinds.iter().map(|k| p.modules[k.module].naga.clone()).collect(), luts: p.luts.clone(),
            kind_words: p.kind_words().collect(), params: Mutex::new((p.params.clone(), false)),
            color, planes: plan.planes, load_report,
            clock: (g.timestamps && queries > 0).then(|| Clock::new(g, queries)), stats, precision: plan.precision,
        })
    }

    pub fn load_report(&self) -> &LoadReport { &self.load_report }

    pub fn resize(&mut self, g: &Gpu, size: (u32, u32)) -> Result<(), String> {
        if size.0 == 0 || size.1 == 0 || size.0.max(size.1) > g.device.limits().max_texture_dimension_2d {
            return Err("frame dimensions exceed device limits".into());
        }
        self.runner.lock().unwrap().resize(self.id, size.0, size.1).map_err(runner_error)?;
        if self.color.is_some() {
            let fmt = if self.aov == Aov::Beauty { COLOR } else { wgpu::TextureFormat::Rgba8Unorm };
            let texture = g.tex("color", size, fmt, wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC);
            let view = texture.create_view(&Default::default());
            self.color = Some((texture, view));
        }
        self.size = size;
        Ok(())
    }

    pub fn set_param_word(&self, word: usize, value: f32) -> Result<(), String> {
        let mut params = self.params.lock().unwrap();
        let slot = params.0.get_mut(word).ok_or("unknown parameter word")?;
        if slot.to_bits() != value.to_bits() {
            self.runner.lock().unwrap().set_param(self.id, ParamId(word as u32), &[value]).map_err(runner_error)?;
            (*slot, params.1) = (value, true);
        }
        Ok(())
    }

    pub fn size(&self) -> (u32, u32) { self.size }

    pub fn table_names(&self) -> Vec<String> { self.named_tables.keys().cloned().collect() }
    pub fn pass_waves(&self) -> &[(String, u16, bool)] { &self.pass_waves }

    pub fn write_table(&self, name: &str, offset: u64, bytes: &[u8]) -> Result<(), String> {
        let &tid = self.named_tables.get(name).ok_or_else(|| format!("unknown table `{name}`"))?;
        self.runner.lock().unwrap().write_table_bytes(self.id, tid, offset, bytes).map_err(runner_error)?;
        self.params.lock().unwrap().1 = true;
        Ok(())
    }

    pub fn read_table_bytes(&self, g: &Gpu, name: &str) -> Result<Vec<u8>, String> {
        let buffer = self.table_buffer(name)?;
        loft_runner::read_buffer(&g.device, &g.queue, &buffer).map_err(runner_error)
    }

    pub fn read_table_f32(&self, g: &Gpu, name: &str) -> Result<Vec<f32>, String> {
        let buffer = self.table_buffer(name)?;
        loft_runner::read_buffer_f32(&g.device, &g.queue, &buffer).map_err(runner_error)
    }

    fn table_buffer(&self, name: &str) -> Result<Arc<wgpu::Buffer>, String> {
        let &id = self.named_tables.get(name).ok_or_else(|| format!("unknown table `{name}`"))?;
        self.runner.lock().unwrap().export_buffer(self.id, id).ok_or_else(|| format!("table `{name}` is not a buffer"))
    }

    pub fn unproject(&self, t: f32, u: f32, v: f32, depth: f32) -> [f32; 3] {
        let eye = self.camera.eye(t);
        let vp = mul(perspective(self.camera.fov, self.size.0 as f32 / self.size.1 as f32, 0.05, 400.0), look_at(eye, self.camera.at));
        let inv = invert(vp);
        let clip = [u * 2.0 - 1.0, 1.0 - v * 2.0, depth, 1.0];
        let h: [f32; 4] = std::array::from_fn(|row| (0..4).map(|col| inv[col][row] * clip[col]).sum());
        let denom = if h[3].abs() > 1e-6 { h[3] } else { 1e-6 };
        [h[0] / denom, h[1] / denom, h[2] / denom]
    }

    pub fn baked_texture(&self, name: &str) -> Option<wgpu::Texture> { self.runner.lock().unwrap().image(self.id, name).map(|t| t.as_ref().clone()) }
    pub fn frame(&self, g: &Gpu, t: f32) -> u32 { self.frame_samples(g, t, 1) }
    pub fn frame_samples(&self, g: &Gpu, t: f32, samples: u32) -> u32 { self.try_frame_samples(g, t, samples).expect("prepared frame") }
    pub fn try_frame_samples(&self, g: &Gpu, t: f32, samples: u32) -> Result<u32, String> { self.try_frame_omitting(g, t, samples, &[]) }
    pub fn try_frame_with_cut(&self, g: &Gpu, t: f32, samples: u32, camera_cut: bool) -> Result<u32, String> {
        self.submit_frame(g, t, samples, self.clock.as_ref(), &[], camera_cut).map(|s| s.0)
    }
    pub fn try_frame_omitting(&self, g: &Gpu, t: f32, samples: u32, omit_waves: &[u16]) -> Result<u32, String> {
        self.submit_frame(g, t, samples, self.clock.as_ref(), omit_waves, false).map(|s| s.0)
    }

    fn submit_frame(
        &self, g: &Gpu, t: f32, samples: u32, clock: Option<&Clock>, omit_waves: &[u16], camera_cut: bool,
    ) -> Result<(u32, wgpu::SubmissionIndex), String> {
        let (mut params, mut runner) = (self.params.lock().unwrap(), self.runner.lock().unwrap());
        let uniform = |table| self.uniform(t, samples, Some(table) != self.frame_table);
        let options = FrameOptions {
            uniform: Some(&uniform),
            timestamps: clock.map(|c| &c.set),
            omit_waves,
            camera_cut,
            ..Default::default()
        };
        let (report, submission) = g.try_submit(|enc| match &self.color {
            Some((_, view)) => runner.encode_frame(self.id, enc, view, t.into(), options),
            None => runner.encode_compute(self.id, enc, t.into(), options),
        }.map_err(runner_error))?;
        if let Some(clock) = clock {
            *clock.coverage.lock().unwrap() = (report.timestamp_required, Vec::new());
        }
        params.1 = false;
        Ok((report.commands, submission))
    }

    fn uniform(&self, t: f32, samples: u32, sun: bool) -> Vec<u8> {
        let mut bytes = frame_bytes(self.camera, self.sun, self.size, t, sun, self.light_view);
        bytes[SAMPLES].copy_from_slice(&samples.to_le_bytes());
        bytes
    }

    pub fn profile_frames(&self, g: &Gpu, times: impl IntoIterator<Item = f32>, deferred: bool) -> Result<Vec<FrameTiming>, String> {
        type Sub = (usize, u32, wgpu::SubmissionIndex, Arc<AtomicBool>);
        type Res = (usize, u32, ClockRead);
        let (clock, depth) = (self.clock.as_ref().ok_or("GPU timestamps are unavailable")?, if deferred { 8usize } else { 1 });
        let clocks: Vec<_> = (0..depth).map(|_| Clock::new(g, clock.set.count())).collect();
        let (mut submitted, mut resolving, mut timings) = (VecDeque::<Sub>::new(), VecDeque::<Res>::new(), Vec::new());
        let resolve_ready = |sub: &mut VecDeque<Sub>, res: &mut VecDeque<Res>| {
            while sub.front().is_some_and(|f| f.3.load(Ordering::Acquire)) {
                let (serial, commands, _, _) = sub.pop_front().expect("completed frame");
                res.push_back((serial, commands, clocks[serial % depth].resolve_completed(g)));
            }
        };
        let collect_oldest = |res: &mut VecDeque<Res>, out: &mut Vec<_>| -> Result<(), String> {
            let (serial, commands, read) = res.pop_front().ok_or("timestamp slot did not resolve")?;
            out.push(clocks[serial % depth].collect(g, read, serial, commands)?);
            Ok(())
        };
        for (serial, t) in times.into_iter().enumerate() {
            if submitted.len() + resolving.len() == depth {
                if resolving.is_empty() { g.wait(Some(submitted.front().expect("full timestamp ring").2.clone()))?; resolve_ready(&mut submitted, &mut resolving); }
                collect_oldest(&mut resolving, &mut timings)?;
            }
            let (commands, submission) = self.submit_frame(g, t, 1, Some(&clocks[serial % depth]), &[], false)?;
            let complete = Arc::new(AtomicBool::new(false));
            let flag = Arc::clone(&complete);
            g.queue.on_submitted_work_done(move || flag.store(true, Ordering::Release));
            submitted.push_back((serial, commands, submission, complete));
            if deferred { g.device.poll(wgpu::PollType::Poll).map_err(|e| e.to_string())?; resolve_ready(&mut submitted, &mut resolving); }
        }
        if let Some((_, _, submission, _)) = submitted.back() { g.wait(Some(submission.clone()))?; resolve_ready(&mut submitted, &mut resolving); }
        if !submitted.is_empty() { return Err("frame completion callback did not run".into()); }
        while !resolving.is_empty() { collect_oldest(&mut resolving, &mut timings)?; }
        Ok(timings)
    }

    pub fn profile_blocks(&self, g: &Gpu, size: (u32, u32), times: &[f32], block: usize, retries: usize) -> Result<Vec<Block>, String> {
        const SETTLE: usize = 3;
        let (mut attempts, mut before) = (Vec::new(), g.load_control(size)?);
        for (index, chunk) in times.chunks(block).enumerate() {
            let start = index * block;
            let settle = if start == 0 { &chunk[..SETTLE.min(chunk.len())] } else { &times[start.saturating_sub(SETTLE)..start] };
            for _ in 0..=retries {
                let (run, after) = (self.profile_frames(g, settle.iter().chain(chunk).copied(), true)?, g.load_control(size)?);
                let b = Block { index, control_before: before, control_after: after, frames: run.into_iter().skip(settle.len()).collect() };
                let quiet = b.quiet();
                before = after;
                attempts.push(b);
                if quiet { break; }
            }
        }
        Ok(attempts)
    }

    pub fn gpu_ms(&self, g: &Gpu) -> Result<Option<(f64, Vec<f64>)>, String> { Ok(self.gpu_timing(g)?.map(|t| (t.gpu_ms, t.pass_ms))) }
    pub fn gpu_timing(&self, g: &Gpu) -> Result<Option<FrameTiming>, String> { self.clock.as_ref().map(|c| c.read(g, 0)).transpose() }
    pub fn pixels(&self, g: &Gpu) -> Result<Vec<u8>, String> {
        let (color, _) = self.color.as_ref().ok_or("schedule has no rendered output")?;
        loft_runner::read_texture(&g.device, &g.queue, color, 0).map_err(runner_error)
    }

    pub fn picture_planes(&self, g: &Gpu) -> Result<(Vec<u8>, Vec<u8>), String> {
        let runner = self.runner.lock().unwrap();
        let read = |id| -> Result<Vec<u8>, String> {
            let tex = runner.export_texture(self.id, id).ok_or("missing picture plane")?;
            loft_runner::read_texture(&g.device, &g.queue, &tex, 0).map_err(runner_error)
        };
        let [visibility, depth] = self.planes.ok_or("schedule has no picture planes")?;
        Ok((read(visibility)?.as_chunks::<8>().0.iter().flat_map(|p| p[..4].iter().copied()).collect(), read(depth)?))
    }

    pub fn twin(&self, g: &Gpu, k: usize, samples: &[f32]) -> Result<Vec<f32>, String> {
        if samples.is_empty() { return Ok(vec![]); }
        let &rows = self.kind_tables.get(k).ok_or("missing rows table")?;
        let src_rows = self.runner.lock().unwrap().export_buffer(self.id, rows).ok_or("missing rows table")?;
        let (bundle, rows, output) = loft_passes::bundle::lower_twin(
            self.twin_sources[k].clone(), &self.luts, self.kind_words[k], src_rows.size(),
            param_words(&self.params.lock().unwrap().0), frame_bytes(self.camera, self.sun, self.size, 0., false, self.light_view), samples,
        )?;
        let mut runner = g.attach_runner();
        let id = runner.load_bundle(&bundle).map_err(runner_error)?;
        runner.bind_external_buffer(id, rows, src_rows).map_err(runner_error)?;
        g.try_submit(|enc| runner.encode_compute(id, enc, 0., Default::default()).map_err(runner_error))?;
        let out_buf = runner.export_buffer(id, output).ok_or("missing twin output")?;
        loft_runner::read_buffer_f32(&g.device, &g.queue, &out_buf).map_err(runner_error)
    }
}

pub fn frame_bytes(camera: Orbit, light: [f32; 3], size: (u32, u32), t: f32, sun: bool, light_view: Option<(M4, f32, [f32; 3])>) -> Vec<u8> {
    let (eye, s) = (camera.eye(t), norm(light));
    let vp = mul(perspective(camera.fov, size.0 as f32 / size.1 as f32, 0.05, 400.0), look_at(eye, camera.at));
    let (light_vp, texel, dir) = light_view.unwrap_or(([[0.0; 4]; 4], 0.0, [0.0; 3]));
    let (vp, eye) = if sun { (light_vp, dir) } else { (vp, eye) };
    let (mut b, cols) = (Vec::with_capacity(abi::FRAME_BYTES as usize), size.0.div_ceil(abi::TILE));
    b.extend(vp.into_iter().chain(invert(vp)).flatten().chain([eye[0], eye[1], eye[2], t, s[0], s[1], s[2], texel]).flat_map(f32::to_le_bytes));
    b.extend([size.0, size.1, cols, cols * size.1.div_ceil(abi::TILE), 0, u32::from(sun), u32::from(light_view.is_some()), 0].into_iter().flat_map(u32::to_le_bytes));
    b.extend(light_vp.into_iter().flatten().flat_map(f32::to_le_bytes));
    debug_assert_eq!(b.len() as u64, abi::FRAME_BYTES);
    b
}

type M4 = [[f32; 4]; 4];
fn dot(a: [f32; 3], b: [f32; 3]) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn norm(a: [f32; 3]) -> [f32; 3] { let l = dot(a, a).sqrt(); a.map(|x| x / l) }
fn mul(a: M4, b: M4) -> M4 { b.map(|col| std::array::from_fn(|row| (0..4).map(|k| a[k][row] * col[k]).sum())) }

pub fn sun_camera(sun: [f32; 3], lo: [f32; 3], hi: [f32; 3], side: u32) -> (M4, f32, [f32; 3]) {
    let (s, c) = (norm(sun), [0, 1, 2].map(|i| 0.5 * (lo[i] + hi[i])));
    let r = 0.5 * (0..3).map(|i| (hi[i] - lo[i]).powi(2)).sum::<f32>().sqrt() + 0.05;
    let proj = [[1.0 / r, 0.0, 0.0, 0.0], [0.0, 1.0 / r, 0.0, 0.0], [0.0, 0.0, -1.0 / (100.0 + r), 0.0], [0.0, 0.0, 0.0, 1.0]];
    (mul(proj, look_at([0, 1, 2].map(|i| c[i] + s[i] * r), c)), 2.0 * r / side as f32, s.map(|x| -x))
}

fn perspective(fov: f32, aspect: f32, near: f32, far: f32) -> M4 {
    let h = 1.0 / (0.5 * fov).tan();
    [[h / aspect, 0.0, 0.0, 0.0], [0.0, h, 0.0, 0.0], [0.0, 0.0, far / (near - far), -1.0], [0.0, 0.0, near * far / (near - far), 0.0]]
}

fn look_at(eye: [f32; 3], at: [f32; 3]) -> M4 {
    let cross = |a: [f32; 3], b: [f32; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let f = norm([at[0] - eye[0], at[1] - eye[1], at[2] - eye[2]]);
    let (s, u) = { let s = norm(cross(f, [0.0, 1.0, 0.0])); (s, cross(s, f)) };
    [[s[0], u[0], -f[0], 0.0], [s[1], u[1], -f[1], 0.0], [s[2], u[2], -f[2], 0.0], [-dot(s, eye), -dot(u, eye), dot(f, eye), 1.0]]
}

fn invert(m: M4) -> M4 {
    let mut a = [[0.0f64; 8]; 4];
    for (r, row) in a.iter_mut().enumerate() { for (dst, col) in row.iter_mut().zip(m) { *dst = f64::from(col[r]); } row[4 + r] = 1.0; }
    for c in 0..4 {
        let pivot_row = (c..4).max_by(|&x, &y| a[x][c].abs().total_cmp(&a[y][c].abs())).expect("rows");
        a.swap(c, pivot_row);
        let d = a[c][c];
        for v in &mut a[c] { *v /= d; }
        let pivot = a[c];
        for (_, row) in a.iter_mut().enumerate().filter(|&(r, _)| r != c) { let f = row[c]; for (v, pv) in row.iter_mut().zip(pivot) { *v -= f * pv; } }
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
        assert!(validate_ticks(&ticks, &[true, true, true]).is_err() && validate_ticks(&[0; 6], &[false, true, true]).is_err());
        assert!(validate_ticks(&ticks, &[false; 3]).is_err() && validate_ticks(&ticks, &[true; 5]).is_err());
        for i in 2..6 { let mut m = ticks; m[i] = 0; assert!(validate_ticks(&m, &[false, true, true]).is_err()); }
        let overlap = [93352607917125, 93352607926250, 93352607949250, 93352608450041, 93352608077416, 93352608085291, 93352608450458, 93352608477750, 93352608491250, 93352609391083];
        assert_eq!(validate_ticks(&overlap, &[true; 5]).unwrap(), (overlap[0], overlap[9]));
    }
}
