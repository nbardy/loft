//! Host the authored RasterPbr schedule on the VIR replay's camera and scene tables.
use crate::track::{Car, CornerGroups, Mat4, Pose, Shot, load_track};
use loft_gltf::{AlphaMode, PackedDraw, PbrScene, PbrScenePack, load_pbr};
use loft_ir::{Bundle, DepthConvention, ElemFormat, GpuFeatures, HostCaps, InstanceId, PassRun, TableDecl, TableId, TableLifetime};
use loft_native::Gpu;
use loft_passes::{bundle, source::{Graph, workspace_root}};
use loft_runner::{Runner, frame::{FrameOptions, FrameRecord}, ray_query as ray};
use std::{collections::BTreeMap, ops::Range, path::Path, sync::Arc};
use wgpu::{self as gpu, util::DeviceExt};

struct RayScene {
    blases: Vec<ray::TriangleBlas>,
    draws: Vec<(usize, usize)>,
    table: TableId,
}
impl RayScene {
    fn build(device: &gpu::Device, queue: &gpu::Queue, scenes: &[PbrScene], pack: &PbrScenePack)
        -> Result<(Self, gpu::Tlas), String>
    {
        if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) { return Err("hardware RT acceleration structures unavailable for this scene/device".into()); }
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
                    if !pack.is_transparent(draw) {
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
            return Err("hardware RT acceleration structures unavailable for this scene/device".into());
        }
        let tlas = ray::create_dynamic_tlas(device, draws.len() as u32).map_err(|e| format!("TLAS: {e:?}"))?;
        Ok((Self { blases, draws, table: TableId(0) }, tlas))
    }

    fn update(&self, runner: &mut Runner, id: InstanceId, enc: &mut gpu::CommandEncoder, draws: &[PackedDraw]) -> Result<(), String> {
        let instances: Vec<_> = self.draws.iter().map(|&(draw_idx, blas_idx)| {
            let model = draws[draw_idx].model;
            let transform = std::array::from_fn(|j| model[j % 4][j / 4]);
            ray::TlasInstanceDesc { blas: &self.blases[blas_idx].blas, transform, custom_data: draw_idx as u32, mask: 0xff }
        }).collect();
        runner.update_external_tlas(id, self.table, enc, &instances).map_err(runner_error)
    }
}

fn runner_error(e: loft_runner::RunnerError) -> String { format!("runner: {e:?}") }

fn draw_ranges(bundle: &mut Bundle, shadow_side: u32) -> Result<TableId, String> {
    let args = TableId(bundle.tables.len() as u32);
    bundle.tables.push(TableDecl { id: args, format: ElemFormat::U32, lifetime: TableLifetime::Static,
        capacity: 3, stride_bytes: 16, initial: vec![0; 48].into_boxed_slice() });
    let mut shadow = None;
    let mut found = [false; 3];
    for pass in &mut bundle.passes {
        let PassRun::RenderBundle { draws, depth, .. } = &mut pass.run else { continue };
        for draw in draws.iter_mut().filter(|d| matches!(d.vertex_entry.as_str(), "vs_pull" | "vs_pull_mask")) {
            let slot = match draw.fragment_entry.as_str() {
                "fs_depth" | "fs_depth_mask" => { shadow = depth.as_ref().map(|d| d.table); 0 }
                "fs_gbuffer" => 1,
                "fs_glass" => 2,
                entry => return Err(format!("unexpected vertex-pulling pass {entry}")),
            };
            found[slot] = true;
            draw.args = args;
            draw.offset_bytes = slot as u32 * 16;
        }
    }
    if found.contains(&false) { return Err("missing raster_pbr geometry pass".into()); }
    let target = bundle.resources.textures.iter_mut().find(|t| Some(t.table) == shadow)
        .ok_or("missing raster_pbr shadow target")?;
    target.extent = [shadow_side, shadow_side, 1];
    Ok(args)
}

pub struct Renderer {
    pub gpu: Gpu,
    pub queries_per_frame: u32,
    runner: Runner,
    id: InstanceId,
    args: TableId,
    size: [u32; 2],
    shadow_side: u32,
    target: gpu::Texture,
    view: gpu::TextureView,
    frame: Arc<gpu::Buffer>,
    draws: Arc<gpu::Buffer>,
    corners: Arc<gpu::Buffer>,
    source: gpu::Buffer,
    pack: PbrScenePack,
    car: Car,
    ray: Option<RayScene>,
    groups: [CornerGroups; 2],
    // Three fixed destinations allow a stationary visibility list to stay on the GPU.
    resident: [Vec<Range<u32>>; 3],
    scratch: Vec<Range<u32>>,
    previous: Option<(Mat4, u32)>,
    history_epoch: u32,
}

impl Renderer {
    pub fn new(track: &Path, car_glb: &Path, size: [u32; 2], shadow_side: u32, rt: bool) -> Result<Self, String> {
        let scenes = [load_track(track)?, load_pbr(car_glb)?];
        let mut pack = PbrScenePack::pack(&scenes)?;
        let car = Car::new(&scenes[1], &mut pack)?;
        let gpu = loft_native::gpu()?;
        let limits = gpu.device.limits();
        if [size[0], size[1], shadow_side].into_iter().any(|s| s == 0 || s > limits.max_texture_dimension_2d) {
            return Err("view or shadow dimensions exceed device limits".into());
        }
        let scope = gpu.device.push_error_scope(gpu::ErrorFilter::Validation);
        let ray_pair = rt.then(|| RayScene::build(&gpu.device, &gpu.queue, &scenes, &pack)).transpose()?;
        drop(scenes);

        let root = workspace_root(track).ok_or("cannot locate stdlib")?;
        let src = if rt {
            Graph::text(
                &root,
                Path::new("vir_raster_pbr_rt.loft"),
                "use stdlib::engines::raster_pbr::{RasterPbrRt}\nschedule Main {\n    RasterPbrRt()\n}\n",
            )
        } else {
            Graph::file(&root.join("stdlib/engines/raster_pbr.loft"), "")?
        };
        let (program, _, mut compiled) = loft_passes::compile(&src, &[]).map_err(|d| d.render(&src))?;
        let (opaque, end) = (pack.opaque_corner_end, pack.glass_corner_end);
        let groups = [0..opaque, opaque..end].map(|range| CornerGroups::new(&pack, range, car.first));
        let rt_corner_base = end.checked_add(opaque).ok_or("visible corner capacity exceeds u32")?;
        let corner_rows = if rt {
            rt_corner_base.checked_add(opaque).ok_or("RT corner capacity exceeds u32")?
        } else {
            rt_corner_base
        };
        let history = u64::from(size[0]) * u64::from(size[1]) + 1;
        let rt_history = u64::from(size[0].div_ceil(2)) * u64::from(size[1].div_ceil(2)) + 1;
        let first_corner_bytes = rt.then(|| {
            let mut first_corner = vec![0u32; pack.draws.len()];
            let mut seen = vec![false; pack.draws.len()];
            for (ci, corner) in pack.corners[..opaque as usize].iter().enumerate() {
                let di = corner.draw_index as usize;
                if !seen[di] {
                    first_corner[di] = rt_corner_base + ci as u32;
                    seen[di] = true;
                }
            }
            first_corner.into_iter().flat_map(u32::to_le_bytes).collect::<Vec<u8>>()
        });
        let mut table_specs: Vec<(&str, u32, u64, Option<Vec<u8>>)> = vec![
            ("PbrFrame", 352, 1, None),
            ("PbrDraws", 192, pack.draws.len() as u64, Some(pack.draws_bytes())),
            ("PbrCorners", 8, u64::from(corner_rows), None),
            ("PbrVertices", 48, pack.vertices.len() as u64, Some(pack.vertices_bytes())),
            ("PbrAlbedoTexels", 4, pack.albedo_texels.len() as u64, Some(pack.texels_bytes())),
            ("PbrHistory", 8, history, None),
        ];
        if rt {
            table_specs.push(("PbrFirstCorner", 4, pack.draws.len() as u64, first_corner_bytes));
            table_specs.push(("PbrRtHistory", 8, rt_history, None));
        }
        let mut buffers = BTreeMap::new();
        for (name, stride, rows, bytes) in table_specs {
            let id = compiled.compute.tables.get(name).ok_or_else(|| format!("missing table {name}"))?;
            let table = &mut compiled.compute.bundle.tables[id.0 as usize];
            let len = rows.saturating_mul(u64::from(stride));
            if table.stride_bytes != stride || bytes.as_ref().is_some_and(|b| b.len() as u64 != len) {
                return Err(format!("{name} row layout mismatch"));
            }
            if len == 0 || len > limits.max_storage_buffer_binding_size.min(limits.max_buffer_size) {
                return Err(format!("{name} requires {len} bytes, outside device limits"));
            }
            // Lowering snapshots storage binding ranges, so capacities must already be final.
            table.capacity = u32::try_from(rows).map_err(|_| format!("{name} exceeds u32 capacity"))?;
            if matches!(name, "PbrHistory" | "PbrRtHistory") { continue; }
            table.lifetime = TableLifetime::External;
            table.initial = Box::new([]);
            let usage = gpu::BufferUsages::STORAGE | gpu::BufferUsages::COPY_DST;
            let buffer = match bytes {
                Some(bytes) => gpu.device.create_buffer_init(&gpu::util::BufferInitDescriptor {
                    label: Some(name), contents: &bytes, usage,
                }),
                None => gpu.device.create_buffer(&gpu::BufferDescriptor {
                    label: Some(name), size: len, usage, mapped_at_creation: false,
                }),
            };
            buffers.insert(name, (table.format, Arc::new(buffer)));
        }
        let tlas_format = if rt {
            let id = compiled.compute.tables.get("SceneTlas").ok_or("missing table SceneTlas")?;
            let table = &mut compiled.compute.bundle.tables[id.0 as usize];
            table.lifetime = TableLifetime::External;
            table.initial = Box::new([]);
            Some(table.format)
        } else {
            None
        };
        let frame = Arc::clone(&buffers["PbrFrame"].1);
        let draws = Arc::clone(&buffers["PbrDraws"].1);
        let corners = Arc::clone(&buffers["PbrCorners"].1);
        let source_bytes = pack.corners_bytes();
        // Retain an immutable unculled copy of opaque corners at rt_corner_base for RT hit lookup.
        if rt && opaque > 0 {
            gpu.queue.write_buffer(&corners, u64::from(rt_corner_base) * 8, &source_bytes[..opaque as usize * 8]);
        }
        let source = gpu.device.create_buffer_init(&gpu::util::BufferInitDescriptor {
            label: Some("unculled corners"), contents: &source_bytes, usage: gpu::BufferUsages::COPY_SRC,
        });
        let mut bundle = bundle::lower(&program, &compiled, size.into(),
            |_, _| vec![0; loft_passes::program::abi::FRAME_BYTES as usize])?;
        let base = (bundle.struct_layouts.len() - compiled.compute.bundle.struct_layouts.len()) as u32;
        let args = draw_ranges(&mut bundle, shadow_side)?;
        let queries_per_frame = 2 * bundle.passes.len() as u32;
        let mut features = GpuFeatures::empty();
        features.set(GpuFeatures::RAY_QUERY, gpu.device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY));
        let mut runner = Runner::attach(Arc::new(gpu.device.clone()), Arc::new(gpu.queue.clone()),
            HostCaps { depth_convention: DepthConvention::StandardZeroToOne, msaa_samples: 1, features });
        let target = gpu.device.create_texture(&gpu::TextureDescriptor {
            label: Some("VIR output"), size: gpu::Extent3d { width: size[0], height: size[1], depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: gpu::TextureDimension::D2, format: loft_native::COLOR,
            usage: gpu::TextureUsages::RENDER_ATTACHMENT | gpu::TextureUsages::COPY_SRC, view_formats: &[],
        });
        let view = target.create_view(&Default::default());
        let id = runner.load_bundle(&bundle).map_err(runner_error)?;
        for (format, buffer) in buffers.into_values() {
            let ElemFormat::Struct(index) = format else { return Err("expected PBR row struct".into()) };
            let table = bundle.tables.iter().find(|t| t.format == ElemFormat::Struct(base + index))
                .ok_or("missing lowered PBR table")?;
            runner.bind_external_buffer(id, table.id, buffer).map_err(runner_error)?;
        }
        let ray = if let (Some((mut ray, tlas)), Some(format)) = (ray_pair, tlas_format) {
            let ElemFormat::Struct(index) = format else { return Err("expected SceneTlas row struct".into()) };
            let table = bundle.tables.iter().find(|t| t.format == ElemFormat::Struct(base + index))
                .ok_or("missing lowered SceneTlas table")?;
            ray.table = table.id;
            runner.bind_external_tlas(id, ray.table, tlas).map_err(runner_error)?;
            Some(ray)
        } else {
            None
        };
        runner.prepare_frame(id, &view).map_err(runner_error)?;
        if let Some(e) = pollster::block_on(scope.pop()) { return Err(e.to_string()); }
        gpu.queue.submit([]);
        gpu.device.poll(gpu::PollType::wait_indefinitely()).map_err(|e| e.to_string())?;
        Ok(Self { gpu, queries_per_frame, runner, id, args, size, shadow_side, target, view, frame, draws,
            corners, source, pack, car, ray, groups, resident: Default::default(), scratch: vec![],
            previous: None, history_epoch: 0 })
    }

    pub fn frame(&mut self, shot: &Shot, car: Pose, i: u32, timing: FrameOptions<'_>)
        -> Result<(gpu::SubmissionIndex, FrameRecord), String>
    {
        let projection = shot.projection(car, i, self.size, self.shadow_side);
        let (vp, _, light, _) = projection;
        let opaque = self.pack.opaque_corner_end;
        let glass = opaque * 2;
        let ends = [glass, opaque + self.pack.glass_corner_end];
        let mut enc = self.gpu.device.create_command_encoder(&Default::default());
        let mut args = [[0u32; 4]; 3];
        // The shadow volume includes off-camera casters. Each pass retains one indirect draw.
        for (slot, (groups, matrix, first)) in [(0, light, 0), (0, vp, opaque), (1, vp, glass)].into_iter().enumerate() {
            self.groups[groups].visible(matrix, &mut self.scratch);
            let changed = self.scratch != self.resident[slot];
            let mut count = 0;
            for run in &self.scratch {
                let len = run.end - run.start;
                if changed {
                    enc.copy_buffer_to_buffer(&self.source, u64::from(run.start) * 8, &self.corners,
                        u64::from(first + count) * 8, Some(u64::from(len) * 8));
                }
                count += len;
            }
            std::mem::swap(&mut self.scratch, &mut self.resident[slot]);
            args[slot] = [count, 1, first, 0];
        }
        let bytes = args.map(|row| row.map(u32::to_le_bytes));
        self.runner.write_table_bytes(self.id, self.args, 0, bytes.as_flattened().as_flattened()).map_err(runner_error)?;
        let discontinuous = self.previous.is_none_or(|(_, prev_i)| i != prev_i.saturating_add(1));
        if discontinuous {
            self.history_epoch = self.history_epoch.wrapping_add(1).max(1);
        }
        let prev_frame = if discontinuous { None } else { self.previous };
        self.gpu.queue.write_buffer(&self.frame, 0, &shot.frame_bytes(projection, prev_frame, i, ends, self.history_epoch));
        let offset = self.car.first as u64 * size_of::<PackedDraw>() as u64;
        let bytes = self.car.update(&mut self.pack, car, discontinuous);
        self.gpu.queue.write_buffer(&self.draws, offset, bytes);
        if let Some(ray) = &self.ray { ray.update(&mut self.runner, self.id, &mut enc, &self.pack.draws)?; }
        let record = self.runner.encode_frame(self.id, &mut enc, &self.view, f64::from(i) / f64::from(shot.fps), timing)
            .map_err(runner_error)?;
        self.previous = Some((vp, i));
        Ok((self.gpu.queue.submit([enc.finish()]), record))
    }

    pub fn counts(&self) -> (u64, usize, usize) {
        (u64::from(self.pack.glass_corner_end / 3), self.pack.draws.len(), self.ray.as_ref().map_or(0, |r| r.draws.len()))
    }

    pub fn submitted_triangles(&self) -> [u32; 3] {
        self.resident.each_ref().map(|runs| runs.iter().map(|r| (r.end - r.start) / 3).sum())
    }

    pub fn pixels(&self) -> Result<Vec<u8>, String> {
        loft_runner::read_texture(&self.gpu.device, &self.gpu.queue, &self.target, 0).map_err(runner_error)
    }
}
