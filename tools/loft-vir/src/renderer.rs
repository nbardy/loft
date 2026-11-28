use crate::track::{Mat4, Pose, UP, Vec3, WHEELS, add, affine, cross, dot, mul, point, scale, sub, unit};
use loft_gltf::{AlphaMode, PbrScene, PbrTexture, load_pbr};
use loft_runner::{ray_query as ray, readback};
use std::{fs, io::Write, path::Path, process::{Command, Stdio}, str::FromStr, time::Instant};
use wgpu::{self as gpu, util::DeviceExt};

const HDR: gpu::TextureFormat = gpu::TextureFormat::Rgba16Float;
const DEPTH: gpu::TextureFormat = gpu::TextureFormat::Depth32Float;
const PNG: gpu::TextureFormat = gpu::TextureFormat::Rgba8Unorm;
const SHADOW: u32 = 2048;
const FRAME_BYTES: u64 = 352;
const DRAW_BYTES: u64 = 192;
const SUN: Vec3 = [-0.47, 0.76, 0.44];

#[derive(Clone, Copy)]
pub enum Camera { Chase, Hood, FrontThreeQuarter, Trackside, OakTree }
impl FromStr for Camera {
    type Err = String;
    fn from_str(value: &str) -> Result<Self, String> {
        match value {
            "chase" => Ok(Self::Chase),
            "hood" => Ok(Self::Hood),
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
            Self::FrontThreeQuarter => (local(car, 4.2, 1.9, 5.9), local(car, 0., 0.65, 0.1), 38.),
            Self::Trackside => (local(anchor, 12., 2.1, 16.), local(car, 0., 0.7, 0.), 27.),
            Self::OakTree => (local(anchor, 15., 3.3, 26.), local(car, 0., 0.7, 0.), 16.),
        };
        (eye, unit(sub(aim, eye)), degrees.to_radians())
    }
}

struct Geometry {
    vertices: gpu::Buffer,
    indices: gpu::Buffer,
    count: u32,
    blas: Option<ray::TriangleBlas>,
}

#[derive(Clone, Copy)]
enum Part { Track, Chassis, Wheel { index: usize, pivot: Vec3 } }
struct Draw {
    geometry: usize,
    node: Mat4,
    part: Part,
    center: Vec3,
    glass: bool,
    material: [[f32; 4]; 3],
    albedo: [u32; 4],
}
impl Draw {
    fn model(&self, car: Pose) -> Mat4 {
        match self.part {
            Part::Track => self.node,
            Part::Chassis => mul(car.chassis(), self.node),
            Part::Wheel { index, pivot } => mul(mul(car.chassis(), car.wheel(index, pivot)), self.node),
        }
    }
}

struct Raster {
    pipeline: gpu::RenderPipeline,
    storage: gpu::BindGroup,
    textures: Option<gpu::BindGroup>,
}
impl Raster {
    fn record(
        &self, encoder: &mut gpu::CommandEncoder, colors: &[&gpu::TextureView],
        depth: Option<gpu::RenderPassDepthStencilAttachment<'_>>, load: bool,
        timestamp_writes: Option<gpu::RenderPassTimestampWrites<'_>>,
        draw: impl FnOnce(&mut gpu::RenderPass<'_>),
    ) {
        let colors: Vec<_> = colors.iter().map(|&view| Some(gpu::RenderPassColorAttachment {
            view, resolve_target: None, depth_slice: None,
            ops: gpu::Operations {
                load: if load { gpu::LoadOp::Load } else { gpu::LoadOp::Clear(gpu::Color::TRANSPARENT) },
                store: gpu::StoreOp::Store,
            },
        })).collect();
        let mut pass = encoder.begin_render_pass(&gpu::RenderPassDescriptor {
            color_attachments: &colors, depth_stencil_attachment: depth, timestamp_writes, ..Default::default()
        });
        pass.set_pipeline(&self.pipeline);
        pass.set_bind_group(1, &self.storage, &[]);
        if let Some(group) = &self.textures { pass.set_bind_group(3, group, &[]); }
        draw(&mut pass);
    }
}

pub struct FrameTiming {
    pub wall_ms: f64,
    pub gpu_ms: Option<f64>,
}

struct Timestamps {
    queries: gpu::QuerySet,
    resolve: gpu::Buffer,
    read: gpu::Buffer,
}

pub struct Renderer {
    pub adapter: String,
    timestamps: Option<Timestamps>,
    device: gpu::Device,
    queue: gpu::Queue,
    size: [u32; 2],
    frame: gpu::Buffer,
    rows: gpu::Buffer,
    gbuffer: [gpu::TextureView; 4],
    depth: gpu::TextureView,
    shadow: gpu::TextureView,
    opaque: gpu::TextureView,
    hdr: gpu::TextureView,
    history: gpu::TextureView,
    output: gpu::Texture,
    output_view: gpu::TextureView,
    geometry: Vec<Geometry>,
    draws: Vec<Draw>,
    rasters: [Raster; 6],
    save: (gpu::ComputePipeline, gpu::BindGroup, gpu::BindGroup),
    tlas: Option<gpu::Tlas>,
    previous: Option<(Pose, Mat4, u32)>,
}

impl Renderer {
    pub fn new(assets: &Path, car_glb: &Path, size: [u32; 2]) -> Result<Self, String> {
        let scenes = [load_track(&assets.join("vir_track.glb"))?, load_pbr(car_glb)?];
        let loft_native::Gpu { device, queue, adapter, .. } = loft_native::gpu()?;
        let timestamps = device.features().contains(gpu::Features::TIMESTAMP_QUERY).then(|| Timestamps {
            queries: device.create_query_set(&gpu::QuerySetDescriptor {
                label: Some("frame timestamps"), ty: gpu::QueryType::Timestamp, count: 2,
            }),
            resolve: device.create_buffer(&gpu::BufferDescriptor {
                label: Some("timestamp resolve"), size: 16, mapped_at_creation: false,
                usage: gpu::BufferUsages::QUERY_RESOLVE | gpu::BufferUsages::COPY_SRC,
            }),
            read: device.create_buffer(&gpu::BufferDescriptor {
                label: Some("timestamp readback"), size: 16, mapped_at_creation: false,
                usage: gpu::BufferUsages::MAP_READ | gpu::BufferUsages::COPY_DST,
            }),
        });
        let limits = device.limits();
        let [w, h] = size.map(u64::from);
        let history_bytes = (w * h).checked_add(1).and_then(|n| n.checked_mul(8)).unwrap_or(u64::MAX);
        if size.into_iter().any(|n| n > limits.max_texture_dimension_2d)
            || history_bytes > limits.max_storage_buffer_binding_size
        {
            return Err(format!("render size {}x{} exceeds device limits", size[0], size[1]));
        }
        let scope = device.push_error_scope(gpu::ErrorFilter::Validation);
        let mut geometry = Vec::new();
        let mut draws = Vec::new();
        // The shared WGSL uses packed RGBA8 storage texels for both indexed and pulled vertices.
        let mut texels = vec![255; 4];
        for (scene, is_car) in scenes.iter().zip([false, true]) {
            upload(&device, &queue, scene, is_car, &mut geometry, &mut draws, &mut texels)?;
        }
        if draws.is_empty() || DRAW_BYTES * draws.len() as u64 > limits.max_storage_buffer_binding_size
            || texels.len() as u64 > limits.max_storage_buffer_binding_size
        {
            return Err("empty scene or assets exceed the device's storage binding size".into());
        }
        let ray_count = draws.iter().filter(|draw| geometry[draw.geometry].blas.is_some()).count();
        let tlas = if ray_count != 0 && ray_count <= limits.max_tlas_instance_count as usize {
            Some(ray::create_dynamic_tlas(&device, ray_count as u32).map_err(|e| format!("TLAS: {e:?}"))?)
        } else { None };
        eprintln!("{adapter}, {} indexed draws, {} TLAS instances",
            draws.len(), if tlas.is_some() { ray_count } else { 0 });

        let storage = |label, size| device.create_buffer(&gpu::BufferDescriptor {
            label: Some(label), size, mapped_at_creation: false,
            usage: gpu::BufferUsages::STORAGE | gpu::BufferUsages::COPY_DST,
        });
        let frame = storage("PbrFrame", FRAME_BYTES);
        let rows = storage("PbrDraws", DRAW_BYTES * draws.len() as u64);
        let cache = storage("PbrHistory", history_bytes);
        let atlas = buffer(&device, &texels, gpu::BufferUsages::STORAGE);
        let view = |size, format| target(&device, size, format, gpu::TextureUsages::TEXTURE_BINDING)
            .create_view(&Default::default());
        let gbuffer = std::array::from_fn(|_| view(size, HDR));
        let (depth, shadow) = (view(size, DEPTH), view([SHADOW; 2], DEPTH));
        let (opaque, hdr, history) = (view(size, HDR), view(size, HDR), view(size, HDR));
        let output = target(&device, size, PNG, gpu::TextureUsages::COPY_SRC);
        let output_view = output.create_view(&Default::default());

        let shader = |source: &'static str| device.create_shader_module(gpu::ShaderModuleDescriptor {
            label: None, source: gpu::ShaderSource::Wgsl(source.into()),
        });
        let gbuffer_shader = shader(include_str!("../../../stdlib/render/pbr_gbuffer.wgsl"));
        let shadow_shader = shader(include_str!("../../../stdlib/render/pbr_shadow_csm.wgsl"));
        let resolve_shader = shader(include_str!("../../../stdlib/render/pbr_reflect_resolve.wgsl"));
        let glass_shader = shader(include_str!("../../../stdlib/render/pbr_glass_forward.wgsl"));
        let taa_shader = shader(include_str!("../../../stdlib/render/pbr_taa_tonemap.wgsl"));

        let raster = |module: &gpu::ShaderModule, fragment: &str, formats: &[gpu::TextureFormat], mesh,
                      bindings: &[(u32, gpu::BindingResource<'_>)], samples: &[(u32, &gpu::TextureView)]| {
            let pipeline = pipeline(&device, module, fragment, formats, mesh);
            let storage = group(&device, pipeline.get_bind_group_layout(1), bindings);
            let textures = (!samples.is_empty()).then(|| texture_group(&device, pipeline.get_bind_group_layout(3), samples));
            Raster { pipeline, storage, textures }
        };
        let frame_binding = (0, frame.as_entire_binding());
        let draw_binding = (1, rows.as_entire_binding());
        let history_binding = (1, cache.as_entire_binding());
        let rasters = [
            raster(&gbuffer_shader, "fs_gbuffer", &[HDR; 4], Some(true),
                &[frame_binding.clone(), draw_binding.clone(), (4, atlas.as_entire_binding())], &[]),
            raster(&shadow_shader, "", &[], Some(true), &[frame_binding.clone(), draw_binding.clone()], &[]),
            raster(&resolve_shader, "fs_resolve", &[HDR; 2], None, std::slice::from_ref(&frame_binding),
                &[(0, &gbuffer[0]), (1, &gbuffer[1]), (2, &gbuffer[2]), (3, &gbuffer[3]), (4, &depth), (5, &shadow)]),
            raster(&glass_shader, "fs_glass", &[HDR], Some(false), &[frame_binding.clone(), draw_binding],
                &[(0, &depth), (1, &opaque)]),
            raster(&taa_shader, "fs_temporal", &[HDR], None, &[frame_binding.clone(), history_binding.clone()],
                &[(0, &hdr), (1, &gbuffer[3]), (2, &depth)]),
            raster(&taa_shader, "fs_tonemap", &[PNG], None, std::slice::from_ref(&frame_binding), &[(3, &history)]),
        ];
        let compute = device.create_compute_pipeline(&gpu::ComputePipelineDescriptor {
            label: Some("save_history"), module: &taa_shader, entry_point: Some("save_history"),
            layout: None, compilation_options: Default::default(), cache: None,
        });
        let save_storage = group(&device, compute.get_bind_group_layout(1), &[frame_binding, history_binding]);
        let save_texture = texture_group(&device, compute.get_bind_group_layout(3), &[(3, &history)]);
        if let Some(error) = pollster::block_on(scope.pop()) { return Err(error.to_string()); }
        // Finish asset uploads and BLAS builds before any measured frame, even with zero warmup.
        device.poll(gpu::PollType::wait_indefinitely()).map_err(|e| format!("GPU upload wait: {e}"))?;
        Ok(Self {
            adapter, timestamps, device, queue, size, frame, rows, gbuffer, depth, shadow, opaque, hdr, history, output, output_view,
            geometry, draws, rasters, save: (compute, save_storage, save_texture), tlas, previous: None,
        })
    }

    pub fn frame(&mut self, camera: Camera, anchor: Pose, car: Pose, i: u32, fps: u32, wet: f32) -> Result<FrameTiming, String> {
        let started = Instant::now();
        let (eye, forward, fov) = camera.view(anchor, car);
        let (vp, inverse) = view_projection(eye, forward, fov, self.size, i);
        let (previous_car, previous_vp, previous_i) = self.previous.unwrap_or((car, vp, i));
        let half = match camera {
            Camera::Chase | Camera::Hood | Camera::FrontThreeQuarter => 24.,
            Camera::Trackside | Camera::OakTree => 45.,
        };
        let light = shadow_projection(car.position, half);
        let mut frame = Vec::with_capacity(FRAME_BYTES as usize);
        append_floats(&mut frame, [vp, previous_vp, inverse].as_flattened().as_flattened());
        append_floats(&mut frame, [
            [eye[0], eye[1], eye[2], i as f32 / fps as f32],
            [SUN[0], SUN[1], SUN[2], 3.7], [1., 0.91, 0.77, wet],
            [0.27, 0.45, 0.78, 1.18], [0.65, 0.69, 0.74, 0.],
        ].as_flattened());
        append_floats(&mut frame, light.as_flattened());
        // Indexed draws have no corner ranges. The constant nonzero epoch keeps history across frames.
        // Bit 0 remains the sRGB attachment flag. Bit 1 opts into the eight-sample jitter
        // contract; bits 2..4 and 5..7 hold current/previous indices. Legacy hosts use zero.
        let jitter_flags = 2 | ((i % 8) << 2) | ((previous_i % 8) << 5);
        frame.extend([0_u32, 0, 1, jitter_flags].into_iter().flat_map(u32::to_le_bytes));
        self.queue.write_buffer(&self.frame, 0, &frame);

        let models: Vec<_> = self.draws.iter().map(|draw| draw.model(car)).collect();
        let mut rows = Vec::with_capacity(DRAW_BYTES as usize * self.draws.len());
        for (draw, model) in self.draws.iter().zip(&models) {
            append_floats(&mut rows, model.as_flattened());
            append_floats(&mut rows, draw.model(previous_car).as_flattened());
            append_floats(&mut rows, draw.material.as_flattened());
            rows.extend(draw.albedo.into_iter().flat_map(u32::to_le_bytes));
        }
        self.queue.write_buffer(&self.rows, 0, &rows);
        let mut enc = self.device.create_command_encoder(&Default::default());
        if let Some(stamps) = &self.timestamps {
            // Pass-boundary writes need only TIMESTAMP_QUERY, including on Metal/WebGPU.
            // Start before TLAS work so its cost is included in the GPU frame interval.
            drop(enc.begin_compute_pass(&gpu::ComputePassDescriptor {
                label: Some("frame start"),
                timestamp_writes: Some(gpu::ComputePassTimestampWrites {
                    query_set: &stamps.queries, beginning_of_pass_write_index: Some(0),
                    end_of_pass_write_index: None,
                }),
            }));
        }
        if let Some(tlas) = &mut self.tlas {
            let instances: Vec<_> = self.draws.iter().zip(&models).filter_map(|(draw, model)| {
                let blas = &self.geometry[draw.geometry].blas.as_ref()?.blas;
                let transform = std::array::from_fn(|j| model[j % 4][j / 4]);
                Some(ray::TlasInstanceDesc { blas, transform, custom_data: 0, mask: 0xff })
            }).collect();
            ray::update_tlas(&self.device, &mut enc, tlas, &instances).map_err(|e| format!("TLAS: {e:?}"))?;
        }
        let opaque = |pass: &mut gpu::RenderPass<'_>| {
            for (index, draw) in self.draws.iter().enumerate().filter(|(_, draw)| !draw.glass) {
                self.indexed(pass, index, draw);
            }
        };
        let [gbuffer, shadow, resolve, glass, temporal, tonemap] = &self.rasters;
        gbuffer.record(&mut enc, &self.gbuffer.each_ref(), Some(depth(&self.depth, true)), false, None, opaque);
        shadow.record(&mut enc, &[], Some(depth(&self.shadow, true)), false, None, opaque);
        resolve.record(&mut enc, &[&self.opaque, &self.hdr], None, false, None, screen);
        let mut transparent: Vec<_> = self.draws.iter().zip(&models).enumerate()
            .filter(|(_, (draw, _))| draw.glass)
            .map(|(index, (draw, model))| (index, dot(sub(point(*model, draw.center), eye), forward)))
            .collect();
        transparent.sort_by(|a, b| b.1.total_cmp(&a.1));
        glass.record(&mut enc, &[&self.hdr], Some(depth(&self.depth, false)), true, None, |pass| {
            for &(index, _) in &transparent { self.indexed(pass, index, &self.draws[index]); }
        });
        temporal.record(&mut enc, &[&self.history], None, false, None, screen);
        {
            let (pipeline, storage, texture) = &self.save;
            let mut pass = enc.begin_compute_pass(&Default::default());
            pass.set_pipeline(pipeline);
            pass.set_bind_group(1, storage, &[]);
            pass.set_bind_group(3, texture, &[]);
            pass.dispatch_workgroups(self.size[0].div_ceil(8), self.size[1].div_ceil(8), 1);
        }
        let end_stamp = self.timestamps.as_ref().map(|stamps| gpu::RenderPassTimestampWrites {
            query_set: &stamps.queries, beginning_of_pass_write_index: None,
            end_of_pass_write_index: Some(1),
        });
        tonemap.record(&mut enc, &[&self.output_view], None, false, end_stamp, screen);
        let mapped = self.timestamps.as_ref().map(|stamps| {
            enc.resolve_query_set(&stamps.queries, 0..2, &stamps.resolve, 0);
            enc.copy_buffer_to_buffer(&stamps.resolve, 0, &stamps.read, 0, Some(16));
            let (tx, rx) = std::sync::mpsc::sync_channel(1);
            enc.map_buffer_on_submit(&stamps.read, gpu::MapMode::Read, .., move |result| {
                let _ = tx.send(result);
            });
            rx
        });
        self.queue.submit([enc.finish()]);
        self.device.poll(gpu::PollType::wait_indefinitely()).map_err(|e| format!("GPU frame wait: {e}"))?;
        // Wall time includes CPU encoding, uploads, submission, GPU work and timestamp copy/wait;
        // it excludes pixel readback, image/video encoding and reporting.
        let wall_ms = started.elapsed().as_secs_f64() * 1000.;
        let gpu_ms = self.timestamps.as_ref().zip(mapped).map(|(stamps, rx)| {
            rx.recv().map_err(|e| e.to_string())?.map_err(|e| e.to_string())?;
            let data = stamps.read.get_mapped_range(..).map_err(|e| e.to_string())?;
            let begin = u64::from_le_bytes(data[..8].try_into().map_err(|_| "short timestamp buffer")?);
            let end = u64::from_le_bytes(data[8..16].try_into().map_err(|_| "short timestamp buffer")?);
            drop(data);
            stamps.read.unmap();
            if end <= begin { return Err("GPU timestamps did not advance".to_string()); }
            Ok((end - begin) as f64 * f64::from(self.queue.get_timestamp_period()) / 1e6)
        }).transpose()?;
        self.previous = Some((car, vp, i));
        Ok(FrameTiming { wall_ms, gpu_ms })
    }

    fn indexed(&self, pass: &mut gpu::RenderPass<'_>, index: usize, draw: &Draw) {
        let mesh = &self.geometry[draw.geometry];
        pass.set_vertex_buffer(0, mesh.vertices.slice(..));
        pass.set_index_buffer(mesh.indices.slice(..), gpu::IndexFormat::Uint32);
        pass.draw_indexed(0..mesh.count, 0, index as u32..index as u32 + 1);
    }

    pub fn counts(&self) -> (u64, usize, usize) {
        let triangles = self.draws.iter().map(|draw| u64::from(self.geometry[draw.geometry].count / 3)).sum();
        let instances = self.tlas.as_ref().map_or(0, |_| self.draws.iter()
            .filter(|draw| self.geometry[draw.geometry].blas.is_some()).count());
        (triangles, self.draws.len(), instances)
    }

    pub fn pixels(&self) -> Result<Vec<u8>, String> {
        readback::read_texture(&self.device, &self.queue, &self.output, 0).map_err(|e| format!("PNG readback: {e:?}"))
    }
}

// VGIN terrain GLBs use JPEG; the shared importer currently decodes embedded PNG.
fn load_track(path: &Path) -> Result<PbrScene, String> {
    use serde_json::{Value, json};
    let original = match load_pbr(path) {
        Ok(scene) => return Ok(scene),
        Err(error) => error,
    };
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
    let buffer = gltf["buffers"].get_mut(0).ok_or("missing GLB binary buffer")?;
    buffer["byteLength"] = json!(bin.len());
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
    // Drain the PNG output concurrently so neither side can fill its pipe and block the other.
    let output = std::thread::scope(|scope| {
        let _writer = scope.spawn(move || input.write_all(jpeg));
        child.wait_with_output()
    }).map_err(|e| format!("ffmpeg: {e}"))?;
    if !output.status.success() || output.stdout.is_empty() {
        return Err(format!("ffmpeg: {} {}", output.status, String::from_utf8_lossy(&output.stderr).trim()));
    }
    Ok(output.stdout)
}

fn upload(
    device: &gpu::Device, queue: &gpu::Queue, scene: &PbrScene, is_car: bool,
    geometry: &mut Vec<Geometry>, draws: &mut Vec<Draw>, texels: &mut Vec<u8>,
) -> Result<(), String> {
    let images: Vec<_> = scene.textures.iter().map(|image| pack_image(texels, image)).collect();
    for (mesh_index, mesh) in scene.meshes.iter().enumerate() {
        let nodes: Vec<_> = scene.nodes.iter().filter(|node| node.mesh == Some(mesh_index)).collect();
        if nodes.is_empty() { continue; }
        for primitive in &mesh.primitives {
            let mat = &scene.materials[primitive.material];
            let glass = mat.transmission > 0. || match mat.alpha_mode {
                AlphaMode::Opaque | AlphaMode::Mask => false,
                AlphaMode::Blend => true,
            };
            if matches!(mat.alpha_mode, AlphaMode::Mask) && mat.base_color[3] < mat.alpha_cutoff { continue; }
            let count = u32::try_from(primitive.indices.len()).map_err(|_| "too many indices")?;
            let blas = if !glass && ray::has_triangle_capacity(device, primitive.vertices.len(), primitive.indices.len()) {
                Some(ray::build_triangle_blas(device, queue, ray::TriangleMeshInput {
                    positions: &primitive.positions(), indices: &primitive.indices,
                }).map_err(|e| format!("{} BLAS: {e:?}", mesh.name))?)
            } else { None };
            let index_bytes: Vec<_> = primitive.indices.iter().copied().flat_map(u32::to_le_bytes).collect();
            let id = geometry.len();
            geometry.push(Geometry {
                vertices: buffer(device, &primitive.vertex_bytes(), gpu::BufferUsages::VERTEX),
                indices: buffer(device, &index_bytes, gpu::BufferUsages::INDEX), count, blas,
            });
            let name_lc = mat.name.to_ascii_lowercase();
            let asphalt = !is_car && (name_lc.contains("asphalt") || name_lc.contains("paved"));
            let terrain = !is_car && (name_lc.contains("terrain") || name_lc.contains("grass"));
            let flags = if asphalt { 1 | if name_lc.contains("asphalt") { 4 } else { 0 } }
                else if terrain { 8 } else { 0 };
            let material = [mat.base_color, [mat.roughness, mat.metallic, mat.clearcoat, mat.clearcoat_roughness],
                [mat.emissive[0], mat.emissive[1], mat.emissive[2], flags as f32]];
            let albedo = mat.base_color_tex.map_or([0, 1, 1, 1], |i| images[i]);
            for node in &nodes {
                let node_matrix = std::array::from_fn(|i| std::array::from_fn(|j| node.transform[i * 4 + j]));
                let wheel = WHEELS.iter().position(|&name| name == node.name.as_str() || name == mesh.name.as_str());
                let part = if !is_car { Part::Track } else if let Some(index) = wheel {
                    Part::Wheel { index, pivot: point(node_matrix, [0.; 3]) }
                } else { Part::Chassis };
                draws.push(Draw {
                    geometry: id, node: node_matrix, part, glass, albedo, material,
                    center: scale(add(primitive.lo, primitive.hi), 0.5),
                });
            }
        }
    }
    Ok(())
}

fn pack_image(atlas: &mut Vec<u8>, image: &PbrTexture) -> [u32; 4] {
    let mut start = atlas.len();
    let base = (start / 4) as u32;
    atlas.extend_from_slice(&image.rgba8);
    let linear: [f32; 256] = std::array::from_fn(|i| {
        let s = i as f32 / 255.;
        if s <= 0.04045 { s / 12.92 } else { ((s + 0.055) / 1.055).powf(2.4) }
    });
    let (mut w, mut h, mut levels) = (image.width as usize, image.height as usize, 1);
    while w > 1 || h > 1 {
        let (nw, nh) = ((w / 2).max(1), (h / 2).max(1));
        let mut mip = Vec::with_capacity(nw * nh * 4);
        for y in 0..nh {
            for x in 0..nw {
                let (x0, x1, y0, y1) = (x * w / nw, (x + 1) * w / nw, y * h / nh, (y + 1) * h / nh);
                let n = ((x1 - x0) * (y1 - y0)) as f32;
                let mut sum = [0.; 4];
                for sy in y0..y1 {
                    for sx in x0..x1 {
                        let pixel = start + 4 * (sy * w + sx);
                        for c in 0..4 {
                            let s = atlas[pixel + c];
                            sum[c] += if c == 3 { f32::from(s) / 255. } else { linear[s as usize] };
                        }
                    }
                }
                mip.extend(sum.into_iter().enumerate().map(|(c, s)| {
                    let v = s / n;
                    let s = if c == 3 { v } else if v <= 0.0031308 { 12.92 * v } else { 1.055 * v.powf(1. / 2.4) - 0.055 };
                    (255. * s).round() as u8
                }));
            }
        }
        start = atlas.len();
        atlas.extend(mip);
        (w, h, levels) = (nw, nh, levels + 1);
    }
    [base, image.width, image.height, levels]
}

fn pipeline(
    device: &gpu::Device, module: &gpu::ShaderModule, fragment: &str,
    formats: &[gpu::TextureFormat], mesh_depth_write: Option<bool>,
) -> gpu::RenderPipeline {
    let vertex = [Some(gpu::VertexBufferLayout {
        array_stride: 48, step_mode: gpu::VertexStepMode::Vertex,
        attributes: &gpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Float32x4],
    })];
    let targets: Vec<_> = formats.iter().map(|&format| Some(gpu::ColorTargetState {
        format, write_mask: gpu::ColorWrites::ALL,
        blend: (mesh_depth_write == Some(false)).then_some(gpu::BlendState::ALPHA_BLENDING),
    })).collect();
    device.create_render_pipeline(&gpu::RenderPipelineDescriptor {
        label: Some(if fragment.is_empty() { "shadow" } else { fragment }),
        layout: None,
        vertex: gpu::VertexState {
            module, entry_point: Some(if mesh_depth_write.is_some() { "vs_mesh" } else { "vs_screen" }),
            buffers: if mesh_depth_write.is_some() { &vertex } else { &[] }, compilation_options: Default::default(),
        },
        primitive: gpu::PrimitiveState {
            cull_mode: if mesh_depth_write == Some(false) { None } else { mesh_depth_write.map(|_| gpu::Face::Back) },
            ..Default::default()
        },
        depth_stencil: mesh_depth_write.map(|write| gpu::DepthStencilState {
            format: DEPTH, depth_write_enabled: Some(write), depth_compare: Some(gpu::CompareFunction::Less),
            stencil: Default::default(),
            bias: if fragment.is_empty() {
                gpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 }
            } else {
                Default::default()
            },
        }),
        multisample: Default::default(), multiview_mask: None, cache: None,
        fragment: (!fragment.is_empty()).then_some(gpu::FragmentState {
            module, entry_point: Some(fragment), targets: &targets, compilation_options: Default::default(),
        }),
    })
}

fn group(device: &gpu::Device, layout: gpu::BindGroupLayout, bindings: &[(u32, gpu::BindingResource<'_>)]) -> gpu::BindGroup {
    let entries: Vec<_> = bindings.iter().map(|(binding, resource)| gpu::BindGroupEntry {
        binding: *binding, resource: resource.clone(),
    }).collect();
    device.create_bind_group(&gpu::BindGroupDescriptor { label: None, layout: &layout, entries: &entries })
}
fn texture_group(device: &gpu::Device, layout: gpu::BindGroupLayout, bindings: &[(u32, &gpu::TextureView)]) -> gpu::BindGroup {
    let bindings: Vec<_> = bindings.iter().map(|&(slot, view)| (slot, gpu::BindingResource::TextureView(view))).collect();
    group(device, layout, &bindings)
}
fn target(device: &gpu::Device, [width, height]: [u32; 2], format: gpu::TextureFormat, usage: gpu::TextureUsages) -> gpu::Texture {
    device.create_texture(&gpu::TextureDescriptor {
        label: None, size: gpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1, sample_count: 1, dimension: gpu::TextureDimension::D2,
        format, usage: usage | gpu::TextureUsages::RENDER_ATTACHMENT, view_formats: &[],
    })
}
fn buffer(device: &gpu::Device, contents: &[u8], usage: gpu::BufferUsages) -> gpu::Buffer {
    device.create_buffer_init(&gpu::util::BufferInitDescriptor { label: None, contents, usage })
}
fn depth(view: &gpu::TextureView, write: bool) -> gpu::RenderPassDepthStencilAttachment<'_> {
    gpu::RenderPassDepthStencilAttachment {
        view, depth_ops: write.then_some(gpu::Operations { load: gpu::LoadOp::Clear(1.), store: gpu::StoreOp::Store }),
        stencil_ops: None,
    }
}
fn screen(pass: &mut gpu::RenderPass<'_>) { pass.draw(0..3, 0..1); }
fn append_floats(bytes: &mut Vec<u8>, values: &[f32]) { bytes.extend(values.iter().flat_map(|v| v.to_le_bytes())); }

fn view_projection(eye: Vec3, forward: Vec3, fov: f32, [w, h]: [u32; 2], frame: u32) -> (Mat4, Mat4) {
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
    let (near, far) = (0.08_f32, 1800.);
    let (a, b) = (far / (near - far), near * far / (near - far));
    // Rasterization and depth reconstruction use jitter; shaders remove it from velocity only.
    let [x, y] = [[0., 0.], [-0.25, 1. / 6.], [0.25, -7. / 18.], [-0.375, -1. / 18.],
        [0.125, 5. / 18.], [-0.125, -5. / 18.], [0.375, 1. / 18.], [-0.4375, 7. / 18.]][frame as usize % 8];
    let (jx, jy) = (2. * x / w as f32, 2. * y / h as f32);
    let proj = [[sx, 0., 0., 0.], [0., sy, 0., 0.], [-jx, -jy, a, -1.], [0., 0., b, 0.]];
    let inverse = [[sx.recip(), 0., 0., 0.], [0., sy.recip(), 0., 0.],
        [0., 0., 0., b.recip()], [-jx / sx, -jy / sy, -1., a / b]];
    (mul(proj, view), mul(world, inverse))
}

// Fixed light basis plus snapped absolute light-space XY keeps a stationary surface on
// the same shadow texel as the car moves. Depth spans [-80, +120] metres along the sun ray.
fn shadow_projection(focus: Vec3, half: f32) -> Mat4 {
    let back = unit(SUN);
    let right = unit(cross(UP, back));
    let up = cross(back, right);
    let texel = 2. * half / SHADOW as f32;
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
