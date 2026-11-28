use crate::track::{Mat4, Pose, UP, Vec3, WHEELS, affine, cross, dot, mul, point, scale, sub, unit};
use loft_gltf::{AlphaMode, PackedDraw, PbrScene, PbrScenePack, load_pbr};
use loft_runner::{ray_query as ray, readback};
use std::{fs, io::Write, path::Path, process::{Command, Stdio}, str::FromStr, time::Instant};
use wgpu::{self as gpu, util::DeviceExt};

const HDR: gpu::TextureFormat = gpu::TextureFormat::Rgba16Float;
const DEPTH: gpu::TextureFormat = gpu::TextureFormat::Depth32Float;
const PNG: gpu::TextureFormat = gpu::TextureFormat::Rgba8Unorm;
const SHADOW: u32 = 2048;
const FRAME_BYTES: u64 = 352;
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

struct Wheel { index: usize, name: String, rest: Mat4, pivot: Vec3 }

struct RayScene {
    blases: Vec<ray::TriangleBlas>,
    draws: Vec<(usize, usize)>,
    tlas: gpu::Tlas,
}
impl RayScene {
    fn build(device: &gpu::Device, queue: &gpu::Queue, scenes: &[PbrScene], pack: &PbrScenePack) -> Result<Option<Self>, String> {
        if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) { return Ok(None); }
        let (mut blases, mut draws, mut draw) = (Vec::new(), Vec::new(), 0);
        for scene in scenes {
            let mut cached: Vec<Vec<Option<usize>>> = scene.meshes.iter().map(|m| vec![None; m.primitives.len()]).collect();
            for node in &scene.nodes {
                let Some(mi) = node.mesh else { continue };
                let mesh = &scene.meshes[mi];
                for (pi, prim) in mesh.primitives.iter().enumerate() {
                    let mat = &scene.materials[prim.material];
                    if prim.indices.is_empty()
                        || (mat.alpha_mode == AlphaMode::Mask && mat.base_color[3] < mat.alpha_cutoff)
                    {
                        continue;
                    }
                    if !pack.is_transparent(draw) && ray::has_triangle_capacity(device, prim.vertices.len(), prim.indices.len()) {
                        let id = if let Some(id) = cached[mi][pi] {
                            id
                        } else {
                            let blas = ray::build_triangle_blas(device, queue, ray::TriangleMeshInput {
                                positions: &prim.positions(), indices: &prim.indices,
                            }).map_err(|e| format!("{} BLAS: {e:?}", mesh.name))?;
                            blases.push(blas);
                            *cached[mi][pi].insert(blases.len() - 1)
                        };
                        draws.push((draw, id));
                    }
                    draw += 1;
                }
            }
        }
        debug_assert_eq!(draw, pack.draws.len());
        if draws.is_empty() || draws.len() > device.limits().max_tlas_instance_count as usize {
            return Ok(None);
        }
        let tlas = ray::create_dynamic_tlas(device, draws.len() as u32).map_err(|e| format!("TLAS: {e:?}"))?;
        Ok(Some(Self { blases, draws, tlas }))
    }

    fn update(&mut self, device: &gpu::Device, enc: &mut gpu::CommandEncoder, draws: &[PackedDraw]) -> Result<(), String> {
        let instances: Vec<_> = self.draws.iter().map(|&(draw_idx, blas_idx)| {
            let model = draws[draw_idx].model;
            let transform = std::array::from_fn(|j| model[j % 4][j / 4]);
            ray::TlasInstanceDesc { blas: &self.blases[blas_idx].blas, transform, custom_data: 0, mask: 0xff }
        }).collect();
        ray::update_tlas(device, enc, &mut self.tlas, &instances).map_err(|e| format!("TLAS: {e:?}"))
    }
}

struct Raster { pipeline: gpu::RenderPipeline, storage: gpu::BindGroup, textures: Option<gpu::BindGroup> }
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

pub struct FrameTiming { pub wall_ms: f64, pub gpu_ms: Option<f64> }

struct Timestamps { queries: gpu::QuerySet, resolve: gpu::Buffer, read: gpu::Buffer }

pub struct Renderer {
    pub adapter: String,
    timestamps: Option<Timestamps>,
    device: gpu::Device,
    queue: gpu::Queue,
    size: [u32; 2],
    frame: gpu::Buffer,
    rows: gpu::Buffer,
    // 0..4 G-buffer, 4 opaque, 5 HDR composite, 6 temporal history.
    hdr: [gpu::TextureView; 7],
    depth: gpu::TextureView,
    shadow: gpu::TextureView,
    output: gpu::Texture,
    output_view: gpu::TextureView,
    pack: PbrScenePack,
    wheels: Vec<Wheel>,
    ray: Option<RayScene>,
    rasters: [Raster; 6],
    save: (gpu::ComputePipeline, gpu::BindGroup, gpu::BindGroup),
    previous: Option<(Mat4, u32)>,
}

impl Renderer {
    pub fn new(assets: &Path, car_glb: &Path, size: [u32; 2]) -> Result<Self, String> {
        let scenes = [load_track(&assets.join("vir_track.glb"))?, load_pbr(car_glb)?];
        let mut pack = PbrScenePack::pack(&scenes)?;
        // Bit 0: wet road detail; bit 2: asphalt ribbon rubber line; bit 3: terrain/grass detail.
        pack.set_material_flags(|name| {
            let lc = name.to_ascii_lowercase();
            if lc.contains("asphalt") { 1 | 4 }
            else if lc.contains("paved") { 1 }
            else if lc.contains("terrain") || lc.contains("grass") { 8 }
            else { 0 }
        });
        for (_, indices) in pack.named_nodes.range((1, String::new())..) {
            for &idx in indices { pack.draws[idx].emissive_flags[3] = 0.0; }
        }
        let wheels: Vec<_> = scenes[1].nodes.iter().filter_map(|node| {
            let mesh = scenes[1].meshes[node.mesh?].name.as_str();
            let index = WHEELS.iter().position(|&w| w == node.name.as_str() || w == mesh)?;
            let rest = std::array::from_fn(|i| std::array::from_fn(|j| node.transform[i * 4 + j]));
            Some(Wheel { index, name: node.name.clone(), rest, pivot: point(rest, [0.; 3]) })
        }).collect();

        let loft_native::Gpu { device, queue, adapter, .. } = loft_native::gpu()?;
        let timestamps = device.features().contains(gpu::Features::TIMESTAMP_QUERY).then(|| {
            let buf = |label, usage| device.create_buffer(&gpu::BufferDescriptor {
                label: Some(label), size: 16, mapped_at_creation: false, usage,
            });
            Timestamps {
                queries: device.create_query_set(&gpu::QuerySetDescriptor {
                    label: Some("frame timestamps"), ty: gpu::QueryType::Timestamp, count: 2,
                }),
                resolve: buf("timestamp resolve", gpu::BufferUsages::QUERY_RESOLVE | gpu::BufferUsages::COPY_SRC),
                read: buf("timestamp readback", gpu::BufferUsages::MAP_READ | gpu::BufferUsages::COPY_DST),
            }
        });
        let limits = device.limits();
        let [w, h] = size.map(u64::from);
        let history_bytes = (w * h).checked_add(1).and_then(|n| n.checked_mul(8)).unwrap_or(u64::MAX);
        if size.into_iter().any(|n| n > limits.max_texture_dimension_2d)
            || history_bytes > limits.max_storage_buffer_binding_size
        {
            return Err(format!("render size {}x{} exceeds device limits", size[0], size[1]));
        }
        let (vertices_bytes, corners_bytes, texels_bytes) =
            (pack.vertices_bytes(), pack.corners_bytes(), pack.texels_bytes());
        let draws_bytes = (pack.draws.len() as u64).checked_mul(size_of::<PackedDraw>() as u64).unwrap_or(u64::MAX);
        if pack.draws.is_empty()
            || [vertices_bytes.len() as u64, corners_bytes.len() as u64, texels_bytes.len() as u64, draws_bytes]
                .into_iter().any(|n| n > limits.max_storage_buffer_binding_size)
        {
            return Err("empty scene or assets exceed the device's storage binding size".into());
        }

        let scope = device.push_error_scope(gpu::ErrorFilter::Validation);
        let ray = RayScene::build(&device, &queue, &scenes, &pack)?;
        eprintln!("{adapter}, {} draws, {} TLAS instances",
            pack.draws.len(), ray.as_ref().map_or(0, |r| r.draws.len()));

        let storage = |label, size| device.create_buffer(&gpu::BufferDescriptor {
            label: Some(label), size, mapped_at_creation: false,
            usage: gpu::BufferUsages::STORAGE | gpu::BufferUsages::COPY_DST,
        });
        let (frame, rows, cache) = (storage("PbrFrame", FRAME_BYTES), storage("PbrDraws", draws_bytes), storage("PbrHistory", history_bytes));
        let vertices = buffer(&device, &vertices_bytes, gpu::BufferUsages::STORAGE);
        let corners = buffer(&device, &corners_bytes, gpu::BufferUsages::STORAGE);
        let atlas = buffer(&device, &texels_bytes, gpu::BufferUsages::STORAGE);
        let view = |size, format| target(&device, size, format, gpu::TextureUsages::TEXTURE_BINDING)
            .create_view(&Default::default());
        let hdr = std::array::from_fn(|_| view(size, HDR));
        let (depth, shadow) = (view(size, DEPTH), view([SHADOW; 2], DEPTH));
        let output = target(&device, size, PNG, gpu::TextureUsages::COPY_SRC);
        let output_view = output.create_view(&Default::default());

        let [gbuffer_shader, shadow_shader, resolve_shader, glass_shader, taa_shader] = [
            include_str!("../../../stdlib/render/pbr_gbuffer.wgsl"),
            include_str!("../../../stdlib/render/pbr_shadow_csm.wgsl"),
            include_str!("../../../stdlib/render/pbr_reflect_resolve.wgsl"),
            include_str!("../../../stdlib/render/pbr_glass_forward.wgsl"),
            include_str!("../../../stdlib/render/pbr_taa_tonemap.wgsl"),
        ].map(|source| device.create_shader_module(gpu::ShaderModuleDescriptor {
            label: None, source: gpu::ShaderSource::Wgsl(source.into()),
        }));

        let raster = |module: &gpu::ShaderModule, fragment: &str, formats: &[gpu::TextureFormat], mesh,
                      bindings: &[(u32, gpu::BindingResource<'_>)], samples: &[(u32, &gpu::TextureView)]| {
            let pipeline = pipeline(&device, module, fragment, formats, mesh);
            let storage = group(&device, pipeline.get_bind_group_layout(1), bindings);
            let textures = (!samples.is_empty()).then(|| texture_group(&device, pipeline.get_bind_group_layout(3), samples));
            Raster { pipeline, storage, textures }
        };
        let mesh = [
            (0, frame.as_entire_binding()), (1, rows.as_entire_binding()),
            (2, vertices.as_entire_binding()), (3, corners.as_entire_binding()), (4, atlas.as_entire_binding()),
        ];
        let history_pair = [mesh[0].clone(), (1, cache.as_entire_binding())];
        let rasters = [
            raster(&gbuffer_shader, "fs_gbuffer", &[HDR; 4], Some(true), &mesh, &[]),
            raster(&shadow_shader, "", &[], Some(true), &mesh[..4], &[]),
            raster(&resolve_shader, "fs_resolve", &[HDR; 2], None, &mesh[..1],
                &[(0, &hdr[0]), (1, &hdr[1]), (2, &hdr[2]), (3, &hdr[3]), (4, &depth), (5, &shadow)]),
            raster(&glass_shader, "fs_glass", &[HDR], Some(false), &mesh[..4], &[(0, &depth), (1, &hdr[4])]),
            raster(&taa_shader, "fs_temporal", &[HDR], None, &history_pair,
                &[(0, &hdr[5]), (1, &hdr[3]), (2, &depth)]),
            raster(&taa_shader, "fs_tonemap", &[PNG], None, &mesh[..1], &[(3, &hdr[6])]),
        ];
        let compute = device.create_compute_pipeline(&gpu::ComputePipelineDescriptor {
            label: Some("save_history"), module: &taa_shader, entry_point: Some("save_history"),
            layout: None, compilation_options: Default::default(), cache: None,
        });
        let save_storage = group(&device, compute.get_bind_group_layout(1), &history_pair);
        let save_texture = texture_group(&device, compute.get_bind_group_layout(3), &[(3, &hdr[6])]);
        if let Some(error) = pollster::block_on(scope.pop()) { return Err(error.to_string()); }
        // Finish asset uploads and BLAS builds before any measured frame, even with zero warmup.
        device.poll(gpu::PollType::wait_indefinitely()).map_err(|e| format!("GPU upload wait: {e}"))?;
        Ok(Self {
            adapter, timestamps, device, queue, size, frame, rows, hdr, depth, shadow, output, output_view,
            pack, wheels, ray, rasters, save: (compute, save_storage, save_texture), previous: None,
        })
    }

    pub fn frame(&mut self, camera: Camera, anchor: Pose, car: Pose, i: u32, fps: u32, wet: f32) -> Result<FrameTiming, String> {
        let started = Instant::now();
        let (eye, forward, fov) = camera.view(anchor, car);
        let (vp, inverse) = view_projection(eye, forward, fov, self.size, i);
        let (previous_vp, previous_i) = self.previous.unwrap_or((vp, i));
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
        // Bit 0: sRGB attachment flag; bit 1: eight-sample jitter; bits 2..4 / 5..7: current/prev indices.
        let jitter_flags = 2 | ((i % 8) << 2) | ((previous_i % 8) << 5);
        frame.extend([self.pack.opaque_corner_end, self.pack.glass_corner_end, 1, jitter_flags]
            .into_iter().flat_map(u32::to_le_bytes));
        self.queue.write_buffer(&self.frame, 0, &frame);

        if self.previous.is_some() { self.pack.begin_frame(); }
        let car_model = car.chassis();
        self.pack.set_scene_transform(1, car_model);
        for wheel in &self.wheels {
            let wheel_model = mul(mul(car_model, car.wheel(wheel.index, wheel.pivot)), wheel.rest);
            self.pack.set_node_transform(1, &wheel.name, wheel_model);
        }
        if self.previous.is_none() { self.pack.begin_frame(); }
        self.queue.write_buffer(&self.rows, 0, &self.pack.draws_bytes());

        let mut enc = self.device.create_command_encoder(&Default::default());
        if let Some(stamps) = &self.timestamps {
            // Pass-boundary writes need only TIMESTAMP_QUERY; start before TLAS so its cost is measured.
            drop(enc.begin_compute_pass(&gpu::ComputePassDescriptor {
                label: Some("frame start"),
                timestamp_writes: Some(gpu::ComputePassTimestampWrites {
                    query_set: &stamps.queries, beginning_of_pass_write_index: Some(0),
                    end_of_pass_write_index: None,
                }),
            }));
        }
        if let Some(ray) = &mut self.ray { ray.update(&self.device, &mut enc, &self.pack.draws)?; }
        let (opaque_end, glass_end) = (self.pack.opaque_corner_end, self.pack.glass_corner_end);
        let opaque = |pass: &mut gpu::RenderPass<'_>| if opaque_end > 0 { pass.draw(0..opaque_end, 0..1); };
        let [gbuffer, shadow, resolve, glass, temporal, tonemap] = &self.rasters;
        let gbuffer_views = [&self.hdr[0], &self.hdr[1], &self.hdr[2], &self.hdr[3]];
        gbuffer.record(&mut enc, &gbuffer_views, Some(depth(&self.depth, true)), false, None, opaque);
        shadow.record(&mut enc, &[], Some(depth(&self.shadow, true)), false, None, opaque);
        resolve.record(&mut enc, &[&self.hdr[4], &self.hdr[5]], None, false, None, screen);
        if opaque_end < glass_end {
            glass.record(&mut enc, &[&self.hdr[5]], Some(depth(&self.depth, false)), true, None,
                |pass| pass.draw(opaque_end..glass_end, 0..1));
        }
        temporal.record(&mut enc, &[&self.hdr[6]], None, false, None, screen);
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
            enc.map_buffer_on_submit(&stamps.read, gpu::MapMode::Read, .., move |result| { let _ = tx.send(result); });
            rx
        });
        self.queue.submit([enc.finish()]);
        self.device.poll(gpu::PollType::wait_indefinitely()).map_err(|e| format!("GPU frame wait: {e}"))?;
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
        self.previous = Some((vp, i));
        Ok(FrameTiming { wall_ms, gpu_ms })
    }

    pub fn counts(&self) -> (u64, usize, usize) {
        (u64::from(self.pack.glass_corner_end / 3), self.pack.draws.len(),
            self.ray.as_ref().map_or(0, |r| r.draws.len()))
    }

    pub fn pixels(&self) -> Result<Vec<u8>, String> {
        readback::read_texture(&self.device, &self.queue, &self.output, 0).map_err(|e| format!("PNG readback: {e:?}"))
    }
}

// VGIN terrain GLBs use JPEG; the shared importer currently decodes embedded PNG.
fn load_track(path: &Path) -> Result<PbrScene, String> {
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

fn pipeline(
    device: &gpu::Device, module: &gpu::ShaderModule, fragment: &str,
    formats: &[gpu::TextureFormat], mesh_depth_write: Option<bool>,
) -> gpu::RenderPipeline {
    let targets: Vec<_> = formats.iter().map(|&format| Some(gpu::ColorTargetState {
        format, write_mask: gpu::ColorWrites::ALL,
        blend: (mesh_depth_write == Some(false)).then_some(gpu::BlendState::ALPHA_BLENDING),
    })).collect();
    device.create_render_pipeline(&gpu::RenderPipelineDescriptor {
        label: Some(if fragment.is_empty() { "shadow" } else { fragment }),
        layout: None,
        vertex: gpu::VertexState {
            module, entry_point: Some(if mesh_depth_write.is_some() { "vs_pull" } else { "vs_screen" }),
            buffers: &[], compilation_options: Default::default(),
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
            } else { Default::default() },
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
