//! Native host for the authored raster schedule.
use crate::play::{self, DrawFrame, Frames, Gpu, QueryPage, Scene};
use loft_cli::{budget::{self, Failure}, percentile_nearest_rank, sources, write_png};
use loft_ir::{Bundle, ElemFormat, PassRun, TableDecl, TableId, TableLifetime};
use loft_passes::{bundle, gltf::{PbrScenePack, load_pbr, pbr_pack::mat4_mul}, source::workspace_root};
use std::{path::Path, sync::{Arc, mpsc}, time::Instant};
use wgpu::util::DeviceExt;

type Mat = [[f32; 4]; 4];
type Vec3 = [f32; 3];
type Size = (u32, u32);

fn dot(a: Vec3, b: Vec3) -> f32 { a[0]*b[0] + a[1]*b[1] + a[2]*b[2] }
fn unit(a: Vec3) -> Vec3 { let l = dot(a, a).sqrt(); a.map(|v| v / l) }
fn cross([x, y, z]: Vec3, [a, b, c]: Vec3) -> Vec3 { [y*c - z*b, z*a - x*c, x*b - y*a] }
fn basis(back: Vec3) -> [Vec3; 3] { let r = unit(cross([0., 1., 0.], back)); [r, cross(back, r), back] }
fn view([x, y, z]: [Vec3; 3], o: Vec3) -> Mat {
    [[x[0], y[0], z[0], 0.], [x[1], y[1], z[1], 0.], [x[2], y[2], z[2], 0.], [-dot(x, o), -dot(y, o), -dot(z, o), 1.]]
}

struct Camera { size: Size, center: Vec3, distance: f32, light: Mat, sun: Vec3, previous: Option<Mat>, a: f32, b: f32, ends: [u32; 2] }

impl Camera {
    fn new(pack: &PbrScenePack, size: Size, shadow_side: u32) -> Self {
        let (lo, hi) = (pack.bounds_min, pack.bounds_max);
        let (center, half) = ([0, 1, 2].map(|i| lo[i].midpoint(hi[i])), [0, 1, 2].map(|i| hi[i]*0.5 - lo[i]*0.5));
        let radius = half[0].hypot(half[1]).hypot(half[2]).max(1e-6);
        let dist = 1.35 * radius / (22.5_f32.to_radians().tan() * (size.0 as f32 / size.1 as f32).min(1.)).atan().sin();
        let (near, far) = (dist - 1.05 * radius, dist + 1.05 * radius);
        let (a, sun) = (far / (near - far), unit([-0.47, 0.76, 0.44]));
        let axes = basis(sun);
        let mut extent = axes.map(|ax| dot(ax.map(f32::abs), half).max(radius * 1e-5));
        let mut origin = axes.map(|ax| dot(ax, center));
        for i in 0..2 {
            let texel = 2. * extent[i] / (shadow_side - 1) as f32;
            (origin[i], extent[i]) = ((origin[i] / texel).round() * texel, extent[i] + 0.5 * texel);
        }
        let mut lv = view(axes, [0.; 3]);
        lv[3] = [-origin[0], -origin[1], -origin[2], 1.];
        let ortho = [[extent[0].recip(), 0., 0., 0.], [0., extent[1].recip(), 0., 0.], [0., 0., -0.5 / extent[2], 0.], [0., 0., 0.5, 1.]];
        Self { size, center, distance: dist, previous: None, light: mat4_mul(ortho, lv), sun, a, b: near * a, ends: [pack.opaque_corner_end, pack.glass_corner_end] }
    }

    fn projection(&self, i: u32, yaw: f32, fov: f32) -> (Mat, Mat, Vec3) {
        let (sin, cos) = yaw.sin_cos();
        let back = unit([cos + sin, 0.75, cos - sin]);
        let eye = [0, 1, 2].map(|k| self.center[k] + back[k] * self.distance);
        let axes @ [r, u, z] = basis(back);
        let world = [[r[0], r[1], r[2], 0.], [u[0], u[1], u[2], 0.], [z[0], z[1], z[2], 0.], [eye[0], eye[1], eye[2], 1.]];
        let [x, y] = [[0., 0.], [-0.25, 1./6.], [0.25, -7./18.], [-0.375, -1./18.], [0.125, 5./18.], [-0.125, -5./18.], [0.375, 1./18.], [-0.4375, 7./18.]][(i % 8) as usize];
        let (jx, jy, tan) = (2.*x / self.size.0 as f32, 2.*y / self.size.1 as f32, (fov * 0.5).tan());
        let (sx, sy, a, b) = (((self.size.0 as f32 / self.size.1 as f32) * tan).recip(), tan.recip(), self.a, self.b);
        let proj = [[sx, 0., 0., 0.], [0., sy, 0., 0.], [-jx, -jy, a, -1.], [0., 0., b, 0.]];
        let inv = [[sx.recip(), 0., 0., 0.], [0., sy.recip(), 0., 0.], [0., 0., 0., b.recip()], [-jx/sx, -jy/sy, -1., a/b]];
        (mat4_mul(proj, view(axes, eye)), mat4_mul(world, inv), eye)
    }

    fn row(&mut self, frame: DrawFrame) -> [[u8; 4]; 88] {
        let (i, t) = (frame.index, frame.time);
        let (vp, inv, [x, y, z]) = self.projection(i, frame.yaw, frame.fov.unwrap_or(45_f32.to_radians()));
        let prev = self.previous.replace(vp).unwrap_or(vp);
        let ([sx, sy, sz], flags) = (self.sun, 3 | ((i % 8) << 2) | ((i.saturating_sub(1) % 8) << 5));
        let mut words = [vp, prev, inv].into_iter().flatten()
            .chain([[x, y, z, t], [sx, sy, sz, 3.7], [1., 0.91, 0.77, 0.], [0.27, 0.45, 0.78, 1.18], [0.65, 0.69, 0.74, 0.]])
            .chain(self.light).flatten().map(f32::to_bits).chain([self.ends[0], self.ends[1], 1, flags]);
        std::array::from_fn(|_| words.next().expect("PBR frame layout").to_le_bytes())
    }
}

fn draw_ranges(bundle: &mut Bundle, opaque: u32, end: u32) -> Result<(), Failure> {
    let id = TableId(bundle.tables.len() as u32);
    bundle.tables.push(TableDecl {
        id, format: ElemFormat::U32, lifetime: TableLifetime::Static, stride_bytes: 16, capacity: 2,
        initial: [opaque, 1, 0, 0, end - opaque, 1, opaque, 0].into_iter().flat_map(u32::to_le_bytes).collect(),
    });
    for pass in &mut bundle.passes {
        if let PassRun::RenderBundle { draws, .. } = &mut pass.run {
            for d in draws.iter_mut().filter(|d| d.vertex_entry == "vs_pull") {
                d.offset_bytes = match d.fragment_entry.as_str() {
                    "fs_depth" | "fs_gbuffer" => 0, "fs_glass" => 16,
                    e => return Err(Failure::Compile(format!("unknown packed draw entry {e}"))),
                };
                d.args = id;
            }
        }
    }
    Ok(())
}

pub(super) struct Model { frame: Arc<wgpu::Buffer>, staging: [wgpu::Buffer; play::IN_FLIGHT], camera: Camera }

impl Model {
    pub(super) fn upload(&mut self, enc: &mut wgpu::CommandEncoder, slot: usize, frame: DrawFrame) -> Result<(), Failure> {
        let staging = &self.staging[slot];
        staging.get_mapped_range_mut(..).map_err(|e| Failure::Device(e.to_string()))?.copy_from_slice(self.camera.row(frame).as_flattened());
        staging.unmap();
        enc.copy_buffer_to_buffer(staging, 0, &self.frame, 0, Some(staging.size()));
        enc.map_buffer_on_submit(staging, wgpu::MapMode::Write, .., |_| {});
        Ok(())
    }
}

pub(super) fn load(gpu: &Gpu, path: &Path, size: Size, set: &[(String, f64)], view: &wgpu::TextureView) -> Result<(Scene, usize, u32), Failure> {
    let pack = PbrScenePack::pack_single(&load_pbr(path).map_err(Failure::Load)?).map_err(Failure::Load)?;
    if pack.draws.is_empty() { return Err(Failure::Load("asset contains no drawable triangles".into())); }
    let root = workspace_root(path).ok_or_else(|| Failure::Load("cannot locate stdlib".into()))?;
    let src = sources(&root.join("stdlib/engines/raster_pbr.loft")).map_err(Failure::Load)?;
    let (program, _, mut compiled) = loft_passes::compile(&src, set).map_err(|d| Failure::Compile(d.render(&src)))?;
    let limits = gpu.device.limits();
    if size.0.min(size.1) == 0 || size.0.max(size.1) > limits.max_texture_dimension_2d {
        return Err(Failure::Usage("resolution exceeds device limits".into()));
    }
    let (history, mut buffers) = (u64::from(size.0) * u64::from(size.1) + 1, Vec::new());
    for (name, stride, bytes) in [
        ("PbrFrame", 352, Some(vec![0; 352])), ("PbrDraws", 192, Some(pack.draws_bytes())),
        ("PbrVertices", 48, Some(pack.vertices_bytes())), ("PbrCorners", 8, Some(pack.corners_bytes())),
        ("PbrAlbedoTexels", 4, Some(pack.texels_bytes())), ("PbrHistory", 8, None),
    ] {
        let id = compiled.compute.tables.get(name).ok_or_else(|| Failure::Compile(format!("missing table {name}")))?;
        let table = &mut compiled.compute.bundle.tables[id.0 as usize];
        let len = bytes.as_ref().map_or(history * 8, |b| b.len() as u64);
        if table.stride_bytes != stride || !len.is_multiple_of(u64::from(stride)) { return Err(Failure::Compile(format!("{name} row layout mismatch"))); }
        if len > limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) { return Err(Failure::Load(format!("{name} requires {len} bytes, exceeding device limits"))); }
        table.capacity = u32::try_from(len / u64::from(stride)).map_err(|_| Failure::Load(format!("{name} exceeds u32 rows")))?;
        if let Some(bytes) = bytes {
            (table.lifetime, table.initial) = (TableLifetime::External, Box::new([]));
            let buf = gpu.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some(name), contents: &bytes, usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
            });
            buffers.push((table.format, Arc::new(buf)));
        }
    }
    let frame = Arc::clone(&buffers[0].1);
    let mut bundle = bundle::lower(&program, &compiled, size, |_, _| vec![0; loft_passes::program::abi::FRAME_BYTES as usize]).map_err(Failure::Compile)?;
    let layout_base = (bundle.struct_layouts.len() - compiled.compute.bundle.struct_layouts.len()) as u32;
    draw_ranges(&mut bundle, pack.opaque_corner_end, pack.glass_corner_end)?;
    let shadow = bundle.passes.iter().find_map(|p| {
        let PassRun::RenderBundle { draws, depth: Some(d), .. } = &p.run else { return None };
        draws.iter().any(|v| v.fragment_entry == "fs_depth").then_some(d.table)
    }).and_then(|id| bundle.resources.textures.iter().find(|t| t.table == id))
      .filter(|t| t.extent[0] == t.extent[1] && t.extent[0] > 1)
      .ok_or_else(|| Failure::Compile("missing square shadow target".into()))?;
    let (camera, mut runner) = (Camera::new(&pack, size, shadow.extent[0]), play::runner(gpu));
    let scope = gpu.device.push_error_scope(wgpu::ErrorFilter::Validation);
    let id = runner.load_bundle(&bundle).map_err(play::device_error)?;
    for (format, buffer) in buffers {
        let ElemFormat::Struct(index) = format else { return Err(Failure::Compile("expected a row struct".into())); };
        let table = bundle.tables.iter().find(|t| t.format == ElemFormat::Struct(layout_base + index))
            .ok_or_else(|| Failure::Compile("missing lowered row table".into()))?;
        runner.bind_external_buffer(id, table.id, buffer).map_err(play::device_error)?;
    }
    runner.prepare_frame(id, view).map_err(play::device_error)?;
    if let Some(err) = pollster::block_on(scope.pop()) { return Err(Failure::Device(err.to_string())); }
    let staging = std::array::from_fn(|_| gpu.device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("PBR frame upload"), size: frame.size(), mapped_at_creation: true,
        usage: wgpu::BufferUsages::MAP_WRITE | wgpu::BufferUsages::COPY_SRC,
    }));
    Ok((Scene::model(runner, id, &bundle, Model { frame, staging, camera }), pack.draws.len(), pack.glass_corner_end / 3))
}

pub(super) fn run_still(path: &Path, out: &Path, size: Size, set: &[(String, f64)], time: f32, limit: Option<f64>) -> Result<(), Failure> {
    let gpu = Gpu::native()?;
    if limit.is_some() { budget::timestamps(gpu.timestamps())?; }
    let mut frames = Frames::new(&gpu, size)?;
    let (mut scene, _, _) = load(&gpu, path, size, set, frames.view(0))?;
    let mut timer = limit.map(|_| QueryPage::new(&gpu, scene.queries, 1)).transpose()?;
    let mut slot = 0;
    for index in 0..4 {
        slot = frames.begin(&gpu)?;
        frames.submit(&gpu, &mut scene, DrawFrame::fixed(index, time), slot, None, timer.as_mut().filter(|_| index == 3))?;
    }
    frames.finish(&gpu)?;
    if let (Some(page), Some(max)) = (timer, limit) { budget::measured(collect(&gpu, vec![page])?[0], max)?; }
    let pixels = loft_runner::read_texture(&gpu.device, &gpu.queue, frames.texture(slot), 0).map_err(play::device_error)?;
    write_png(out, size, &pixels).map_err(Failure::Usage)?;
    println!("wrote {}", out.display());
    Ok(())
}

fn collect(gpu: &Gpu, pages: Vec<QueryPage>) -> Result<Vec<f64>, Failure> {
    let (tx, rx) = mpsc::channel();
    if !pages.is_empty() {
        let mut enc = gpu.device.create_command_encoder(&Default::default());
        for mut page in pages { page.resolve(&mut enc, tx.clone()); }
        play::wait(gpu, gpu.queue.submit([enc.finish()]))?;
    }
    drop(tx);
    rx.into_iter().collect()
}

pub(super) fn run_bench(path: &Path, size: Size, set: &[(String, f64)], warmup: u32, frames: u32) -> Result<(), Failure> {
    let end = warmup.checked_add(frames).ok_or_else(|| Failure::Usage("frame count overflow".into()))?;
    let gpu = Gpu::native()?;
    let mut ring = Frames::new(&gpu, size)?;
    let (mut scene, draws, triangles) = load(&gpu, path, size, set, ring.view(0))?;
    for i in 0..warmup {
        let slot = ring.begin(&gpu)?;
        ring.submit(&gpu, &mut scene, DrawFrame::fixed(i, i as f32 / 60.), slot, None, None)?;
    }
    ring.finish(&gpu)?;
    let per_page = wgpu::QUERY_SET_MAX_QUERIES / scene.queries;
    let mut pages = if gpu.timestamps() {
        (0..frames).step_by(per_page as usize).map(|i| QueryPage::new(&gpu, scene.queries, (frames - i).min(per_page))).collect::<Result<Vec<_>, _>>()?
    } else { Vec::new() };
    let (mut wall, start) = (Vec::new(), Instant::now());
    for i in warmup..end {
        let (tick, slot) = (Instant::now(), ring.begin(&gpu)?);
        ring.submit(&gpu, &mut scene, DrawFrame::fixed(i, i as f32 / 60.), slot, None, pages.get_mut(((i - warmup) / per_page) as usize))?;
        wall.push(tick.elapsed().as_secs_f64() * 1000.);
    }
    ring.finish(&gpu)?;
    let (mean, mut timings) = (start.elapsed().as_secs_f64() * 1000. / f64::from(frames), collect(&gpu, pages)?);
    wall.sort_by(f64::total_cmp);
    println!("adapter={} resolution={}x{} draws={draws} triangles={triangles} frames={frames} p50_ms={:.3} p95_ms={:.3} mean_ms={mean:.3} fps_mean={:.2}",
        gpu.adapter, size.0, size.1, percentile_nearest_rank(&wall, 0.5), percentile_nearest_rank(&wall, 0.95), 1000. / mean);
    if !timings.is_empty() {
        timings.sort_by(f64::total_cmp);
        println!("gpu_p50_ms={:.3} gpu_p95_ms={:.3}", percentile_nearest_rank(&timings, 0.5), percentile_nearest_rank(&timings, 0.95));
    }
    Ok(())
}
