//! Native host for the authored raster schedule.
use loft_cli::{budget::{self, Failure}, percentile_nearest_rank, sources, write_png};
use loft_ir::{Bundle, DepthConvention, ElemFormat, GpuFeatures, HostCaps, InstanceId, PassRun,
    TableDecl, TableId, TableLifetime};
use loft_native::Gpu;
use loft_passes::{bundle, gltf::{PbrScenePack, load_pbr, pbr_pack::mat4_mul}, source::workspace_root};
use loft_runner::{Runner, frame::FrameOptions};
use std::{path::Path, sync::Arc, time::Instant};
use wgpu::util::DeviceExt;

type Mat = [[f32; 4]; 4];
type Vec3 = [f32; 3];
type Size = (u32, u32);

fn dot(a: Vec3, b: Vec3) -> f32 { a.into_iter().zip(b).map(|(x, y)| x * y).sum() }
fn unit(a: Vec3) -> Vec3 { let len = dot(a, a).sqrt(); a.map(|v| v / len) }
fn cross([x, y, z]: Vec3, [a, b, c]: Vec3) -> Vec3 { [y * c - z * b, z * a - x * c, x * b - y * a] }

fn basis(back: Vec3) -> [Vec3; 3] {
    let right = unit(cross([0., 1., 0.], back));
    [right, cross(back, right), back]
}

fn view(axes: [Vec3; 3], origin: Vec3) -> Mat {
    let [x, y, z] = axes;
    [[x[0], y[0], z[0], 0.], [x[1], y[1], z[1], 0.], [x[2], y[2], z[2], 0.],
     [-dot(x, origin), -dot(y, origin), -dot(z, origin), 1.]]
}

struct Camera {
    size: Size, eye: Vec3, view: Mat, world: Mat, light: Mat, sun: Vec3,
    sx: f32, sy: f32, a: f32, b: f32, ends: [u32; 2],
}

impl Camera {
    fn new(pack: &PbrScenePack, size: Size, shadow_side: u32) -> Self {
        let (lo, hi) = (pack.bounds_min, pack.bounds_max);
        let center = [0, 1, 2].map(|i| lo[i].midpoint(hi[i]));
        let half = [0, 1, 2].map(|i| hi[i] * 0.5 - lo[i] * 0.5);
        let radius = half[0].hypot(half[1]).hypot(half[2]).max(1e-6);
        let aspect = size.0 as f32 / size.1 as f32;
        let tan = 22.5_f32.to_radians().tan();
        let dist = 1.35 * radius / (tan * aspect.min(1.)).atan().sin();
        let back = unit([1., 0.75, 1.]);
        let eye = [0, 1, 2].map(|i| center[i] + back[i] * dist);
        let axes = basis(back);
        let [right, up, z] = axes;
        let col = |[x, y, z]: Vec3| [x, y, z, 0.];
        let world = [col(right), col(up), col(z), [eye[0], eye[1], eye[2], 1.]];
        let (near, far) = (dist - 1.05 * radius, dist + 1.05 * radius);
        let a = far / (near - far);
        let sun = unit([-0.47, 0.76, 0.44]);
        let light_axes = basis(sun);
        // Project the AABB half-extents onto each light axis. Leave half a texel
        // on both sides so snapping the absolute center cannot clip a corner.
        let mut extent = light_axes.map(|axis| dot(axis.map(f32::abs), half).max(radius * 1e-5));
        let mut origin = light_axes.map(|axis| dot(axis, center));
        for i in 0..2 {
            let texel = 2. * extent[i] / (shadow_side - 1) as f32;
            origin[i] = (origin[i] / texel).round() * texel;
            extent[i] += 0.5 * texel;
        }
        let mut light_view = view(light_axes, [0.; 3]);
        light_view[3] = [-origin[0], -origin[1], -origin[2], 1.];
        let ortho = [[extent[0].recip(), 0., 0., 0.], [0., extent[1].recip(), 0., 0.],
            [0., 0., -0.5 / extent[2], 0.], [0., 0., 0.5, 1.]];
        Self { size, eye, view: view(axes, eye), world, light: mat4_mul(ortho, light_view), sun,
            sx: (aspect * tan).recip(), sy: tan.recip(), a, b: near * a,
            ends: [pack.opaque_corner_end, pack.glass_corner_end] }
    }

    fn projection(&self, i: u32) -> (Mat, Mat) {
        // The shader subtracts these offsets from motion in screen pixels (Y down).
        let [x, y] = [[0., 0.], [-0.25, 1. / 6.], [0.25, -7. / 18.], [-0.375, -1. / 18.],
            [0.125, 5. / 18.], [-0.125, -5. / 18.], [0.375, 1. / 18.], [-0.4375, 7. / 18.]][(i % 8) as usize];
        let (jx, jy) = (2. * x / self.size.0 as f32, 2. * y / self.size.1 as f32);
        let (sx, sy, a, b) = (self.sx, self.sy, self.a, self.b);
        let proj = [[sx, 0., 0., 0.], [0., sy, 0., 0.], [-jx, -jy, a, -1.], [0., 0., b, 0.]];
        let inv = [[sx.recip(), 0., 0., 0.], [0., sy.recip(), 0., 0.], [0., 0., 0., b.recip()],
            [-jx / sx, -jy / sy, -1., a / b]];
        (mat4_mul(proj, self.view), mat4_mul(self.world, inv))
    }

    fn row(&self, i: u32, t: f32) -> Vec<u8> {
        let prev = i.saturating_sub(1);
        let (vp, inv) = self.projection(i);
        let [x, y, z] = self.eye;
        let [sx, sy, sz] = self.sun;
        let flags = 3 | ((i % 8) << 2) | ((prev % 8) << 5);
        [vp, self.projection(prev).0, inv].into_iter().flatten()
            .chain([[x, y, z, t], [sx, sy, sz, 3.7], [1., 0.91, 0.77, 0.], [0.27, 0.45, 0.78, 1.18], [0.65, 0.69, 0.74, 0.]])
            .chain(self.light).flatten().map(f32::to_bits)
            .chain([self.ends[0], self.ends[1], 1, flags]).flat_map(u32::to_le_bytes).collect()
    }
}

fn draw_ranges(bundle: &mut Bundle, opaque: u32, end: u32) -> Result<(), Failure> {
    // Fullscreen draws retain their original three vertices. The geometry passes
    // share two non-indexed draw commands over the packed corner buffer.
    let id = TableId(bundle.tables.len() as u32);
    bundle.tables.push(TableDecl { id, format: ElemFormat::U32, lifetime: TableLifetime::Static,
        stride_bytes: 16, capacity: 2, initial: [opaque, 1, 0, 0, end - opaque, 1, opaque, 0]
            .into_iter().flat_map(u32::to_le_bytes).collect() });
    for pass in &mut bundle.passes {
        if let PassRun::RenderBundle { draws, .. } = &mut pass.run {
            for draw in draws.iter_mut().filter(|d| d.vertex_entry == "vs_pull") {
                draw.offset_bytes = match draw.fragment_entry.as_str() {
                    "fs_depth" | "fs_gbuffer" => 0,
                    "fs_glass" => 16,
                    entry => return Err(Failure::Compile(format!("unknown packed draw entry {entry}"))),
                };
                draw.args = id;
            }
        }
    }
    Ok(())
}

struct Render {
    gpu: Gpu, runner: Runner, id: InstanceId, target: wgpu::Texture, view: wgpu::TextureView,
    frame: Arc<wgpu::Buffer>, camera: Camera, draws: usize, triangles: u32,
    timer: Option<(wgpu::QuerySet, wgpu::Buffer)>,
}

fn device_error(e: loft_runner::RunnerError) -> Failure { Failure::Device(format!("{e:?}")) }

impl Render {
    fn load(path: &Path, size: Size, set: &[(String, f64)], timed: bool) -> Result<Self, Failure> {
        let scene = load_pbr(path).map_err(Failure::Load)?;
        let pack = PbrScenePack::pack_single(&scene).map_err(Failure::Load)?;
        drop(scene);
        if pack.draws.is_empty() { return Err(Failure::Load("asset contains no drawable triangles".into())); }
        let root = workspace_root(path).ok_or_else(|| Failure::Load("cannot locate stdlib".into()))?;
        let src = sources(&root.join("stdlib/engines/raster_pbr.loft")).map_err(Failure::Load)?;
        let (program, _, mut compiled) = loft_passes::compile(&src, set).map_err(|d| Failure::Compile(d.render(&src)))?;
        let gpu = loft_native::gpu().map_err(Failure::Device)?;
        let limits = gpu.device.limits();
        if size.0.min(size.1) == 0 || size.0.max(size.1) > limits.max_texture_dimension_2d {
            return Err(Failure::Usage("resolution exceeds device limits".into()));
        }
        let history = u64::from(size.0) * u64::from(size.1) + 1;
        let mut buffers = Vec::new();
        // Specialize capacities before lowering: it snapshots the byte range of
        // every storage binding. Each named table has its own struct layout ID.
        for (name, stride, bytes) in [
            ("PbrFrame", 352, Some(vec![0; 352])), ("PbrDraws", 192, Some(pack.draws_bytes())),
            ("PbrVertices", 48, Some(pack.vertices_bytes())), ("PbrCorners", 8, Some(pack.corners_bytes())),
            ("PbrAlbedoTexels", 4, Some(pack.texels_bytes())), ("PbrHistory", 8, None),
        ] {
            let id = compiled.compute.tables.get(name).ok_or_else(|| Failure::Compile(format!("missing table {name}")))?;
            let table = &mut compiled.compute.bundle.tables[id.0 as usize];
            let len = bytes.as_ref().map_or(history * 8, |b| b.len() as u64);
            if table.stride_bytes != stride || !len.is_multiple_of(u64::from(stride)) {
                return Err(Failure::Compile(format!("{name} row layout mismatch")));
            }
            if len > limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) {
                return Err(Failure::Load(format!("{name} requires {len} bytes, exceeding device limits")));
            }
            table.capacity = u32::try_from(len / u64::from(stride)).map_err(|_| Failure::Load(format!("{name} exceeds u32 rows")))?;
            if let Some(bytes) = bytes {
                table.lifetime = TableLifetime::External;
                table.initial = Box::new([]);
                let buffer = gpu.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some(name), contents: &bytes, usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
                });
                buffers.push((table.format, Arc::new(buffer)));
            }
        }
        let frame = Arc::clone(&buffers[0].1);
        // lower_program discards authored tables. lower carries Compiled::compute
        // through the same preparation path and remaps its layouts and resources.
        let mut bundle = bundle::lower(&program, &compiled, size, |_, _| vec![0; loft_passes::program::abi::FRAME_BYTES as usize])
            .map_err(Failure::Compile)?;
        let layout_base = (bundle.struct_layouts.len() - compiled.compute.bundle.struct_layouts.len()) as u32;
        draw_ranges(&mut bundle, pack.opaque_corner_end, pack.glass_corner_end)?;
        let shadow = bundle.passes.iter().find_map(|p| {
            let PassRun::RenderBundle { draws, depth: Some(d), .. } = &p.run else { return None };
            draws.iter().any(|v| v.fragment_entry == "fs_depth").then_some(d.table)
        }).and_then(|id| bundle.resources.textures.iter().find(|t| t.table == id))
          .filter(|t| t.extent[0] == t.extent[1] && t.extent[0] > 1)
          .ok_or_else(|| Failure::Compile("missing square shadow target".into()))?;
        let camera = Camera::new(&pack, size, shadow.extent[0]);
        let mut runner = Runner::attach(Arc::new(gpu.device.clone()), Arc::new(gpu.queue.clone()),
            HostCaps { depth_convention: DepthConvention::StandardZeroToOne, msaa_samples: 1, features: GpuFeatures::empty() });
        let target = gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("output"), size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2, format: loft_native::COLOR,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC, view_formats: &[],
        });
        let view = target.create_view(&Default::default());
        let scope = gpu.device.push_error_scope(wgpu::ErrorFilter::Validation);
        let id = runner.load_bundle(&bundle).map_err(device_error)?;
        for (format, buffer) in buffers {
            let ElemFormat::Struct(index) = format else { return Err(Failure::Compile("expected a row struct".into())); };
            let table = bundle.tables.iter().find(|t| t.format == ElemFormat::Struct(layout_base + index))
                .ok_or_else(|| Failure::Compile("missing lowered row table".into()))?;
            runner.bind_external_buffer(id, table.id, buffer).map_err(device_error)?;
        }
        runner.prepare_frame(id, &view).map_err(device_error)?;
        if let Some(err) = pollster::block_on(scope.pop()) { return Err(Failure::Device(err.to_string())); }
        let timer = (timed && gpu.timestamps).then(|| {
            let count = bundle.passes.len() as u32 * 2;
            (gpu.device.create_query_set(&wgpu::QuerySetDescriptor { label: None, ty: wgpu::QueryType::Timestamp, count }),
             gpu.device.create_buffer(&wgpu::BufferDescriptor { label: None, size: u64::from(count) * 8,
                usage: wgpu::BufferUsages::QUERY_RESOLVE | wgpu::BufferUsages::COPY_SRC, mapped_at_creation: false }))
        });
        Ok(Self { gpu, runner, id, target, view, frame, camera, draws: pack.draws.len(), triangles: pack.glass_corner_end / 3, timer })
    }

    fn render(&mut self, i: u32, time: f32, measure: bool) -> Result<(f64, Option<f64>), Failure> {
        let started = Instant::now();
        let g = &self.gpu;
        let timer = self.timer.as_ref().filter(|_| measure);
        g.queue.write_buffer(&self.frame, 0, &self.camera.row(i, time));
        let mut enc = g.device.create_command_encoder(&Default::default());
        let record = self.runner.encode_frame(self.id, &mut enc, &self.view, f64::from(time),
            FrameOptions { timestamps: timer.map(|t| &t.0), ..Default::default() }).map_err(device_error)?;
        g.queue.submit([enc.finish()]);
        g.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| Failure::Device(e.to_string()))?;
        let wall_ms = started.elapsed().as_secs_f64() * 1000.;
        let Some((queries, buffer)) = timer else { return Ok((wall_ms, None)); };
        let mut enc = g.device.create_command_encoder(&Default::default());
        enc.resolve_query_set(queries, 0..record.stages.len() as u32 * 2, buffer, 0);
        g.queue.submit([enc.finish()]);
        let ticks = loft_runner::read_buffer(&g.device, &g.queue, buffer).map_err(device_error)?;
        let (mut first, mut last) = (u64::MAX, 0);
        for (pair, required) in ticks.as_chunks::<16>().0.iter().zip(record.timestamp_required) {
            if required {
                let (start, end) = pair.split_at(8);
                let start = u64::from_le_bytes(start.try_into().expect("start timestamp"));
                let end = u64::from_le_bytes(end.try_into().expect("end timestamp"));
                if start == 0 || end < start { return Err(Failure::Device("invalid GPU timestamps".into())); }
                first = first.min(start);
                last = last.max(end);
            }
        }
        if last <= first { return Err(Failure::Device("missing GPU frame interval".into())); }
        Ok((wall_ms, Some((last - first) as f64 * f64::from(g.queue.get_timestamp_period()) / 1e6)))
    }
}

pub(super) fn run_still(path: &Path, out: &Path, size: Size, set: &[(String, f64)], time: f32, limit: Option<f64>) -> Result<(), Failure> {
    let mut r = Render::load(path, size, set, limit.is_some())?;
    if limit.is_some() { budget::timestamps(r.gpu.timestamps)?; }
    for i in 0..4 {
        let (_, ms) = r.render(i, time, i == 3)?;
        if let Some((ms, max)) = ms.zip(limit) { budget::measured(ms, max)?; }
    }
    let pixels = loft_runner::read_texture(&r.gpu.device, &r.gpu.queue, &r.target, 0).map_err(device_error)?;
    write_png(out, size, &pixels).map_err(Failure::Usage)?;
    println!("wrote {}", out.display());
    Ok(())
}

pub(super) fn run_bench(path: &Path, size: Size, set: &[(String, f64)], warmup: u32, frames: u32) -> Result<(), Failure> {
    let end = warmup.checked_add(frames).ok_or_else(|| Failure::Usage("frame count overflow".into()))?;
    let mut r = Render::load(path, size, set, true)?;
    let (mut wall, mut gpu) = (Vec::new(), Vec::new());
    for i in 0..end {
        let (ms, gpu_ms) = r.render(i, i as f32 / 60., i >= warmup)?;
        if i >= warmup { wall.push(ms); gpu.extend(gpu_ms); }
    }
    wall.sort_by(f64::total_cmp);
    let mean = wall.iter().sum::<f64>() / f64::from(frames);
    println!("adapter={} resolution={}x{} draws={} triangles={} p50_ms={:.3} p95_ms={:.3} mean_ms={mean:.3} fps_mean={:.2}",
        r.gpu.adapter, size.0, size.1, r.draws, r.triangles,
        percentile_nearest_rank(&wall, 0.5), percentile_nearest_rank(&wall, 0.95), 1000. / mean);
    if !gpu.is_empty() {
        gpu.sort_by(f64::total_cmp);
        println!("gpu_p50_ms={:.3} gpu_p95_ms={:.3}", percentile_nearest_rank(&gpu, 0.5), percentile_nearest_rank(&gpu, 0.95));
    }
    Ok(())
}
