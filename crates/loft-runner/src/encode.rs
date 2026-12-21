use super::*;
use bindings::slot;
use command::{Dispatch, LoopGroup, LoopRun, LoopSeq, LoopStep, Pass, RasterRecipe, Stamps, StepDispatch, Work, compute_pipeline as pipeline, timed};
use frame::{Clock, FrameOptions, FrameRecord, PipelineCreates, check_fused};
use loft_ir::execution::{CAM_FLAG_CUT, DynamicDispatch, FIRST_FRAME, PARAMS_DIRTY, STEP_UNIFORM_BINDING, STEP_UNIFORM_STRIDE, VIEWPORT_RESIZED};
use loft_std::{frame::Templates, inputs, params, stepping::{Fused, Tick, arguments}};
use schedule::Order;
use std::{collections::{BTreeSet, HashMap}, sync::Arc, time::Duration};
use wgpu::util::DeviceExt;

type Tables = BTreeMap<TableId, Table>;

fn is_write_binding(ty: wgpu::BindingType) -> bool {
    match ty {
        wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Storage { read_only }, .. } => !read_only,
        wgpu::BindingType::StorageTexture { access, .. } => matches!(access, wgpu::StorageTextureAccess::WriteOnly | wgpu::StorageTextureAccess::ReadWrite | wgpu::StorageTextureAccess::Atomic),
        wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, .. } | wgpu::BindingType::Sampler(_)
        | wgpu::BindingType::Texture { .. } | wgpu::BindingType::AccelerationStructure { .. } | wgpu::BindingType::ExternalTexture => false,
    }
}

pub(super) struct Group {
    pub slots: Vec<(wgpu::BindGroupLayoutEntry, TableId)>,
    pub ping_pong: Vec<TableId>,
    ranges: BTreeMap<u32, (u64, u64)>,
    layout: wgpu::BindGroupLayout,
    cached: Option<(u64, Vec<wgpu::BindGroup>)>,
}
impl Group {
    pub fn bound(&self, tables: &Tables) -> &wgpu::BindGroup {
        let variants = &self.cached.as_ref().expect("prepared group").1;
        let mask = self.ping_pong.iter().enumerate().fold(0usize, |m, (b, id)| m | ((usize::from(tables[id].parity) & 1) << b));
        &variants[mask]
    }
    pub fn variants(&self) -> &[wgpu::BindGroup] { &self.cached.as_ref().expect("prepared group").1 }
    fn range(&self, slot: u32, logical: u64) -> (u64, u64) { self.ranges.get(&slot).copied().unwrap_or((0, logical)) }

    fn resolve(&mut self, d: &wgpu::Device, tables: &Tables, epoch: u64) -> Result<()> {
        if !interop::stale(self.cached.as_ref().map(|(e, _)| *e), self.slots.iter().map(|(_, id)| tables[id].epoch)) { return Ok(()); }
        let limits = d.limits();
        if self.ping_pong.len() > 8 { return Err(RunnerError::Capacity); }
        let variants = (0..(1usize << self.ping_pong.len())).map(|mask| {
            let handles = self.slots.iter().map(|(e, id)| {
                let (t, logical) = (&tables[id], interop::logical_size(&tables[id].decl));
                let parity_slot = self.ping_pong.iter().position(|pp| pp == id).map_or(0, |bit| {
                    let p = (mask >> bit) & 1;
                    if is_write_binding(e.ty) { p ^ 1 } else { p }
                });
                t.resource.bind_slot(e, logical, self.range(e.binding, logical), &limits, parity_slot)
            }).collect::<Result<Vec<_>>>()?;
            let view_refs: Vec<Vec<&wgpu::TextureView>> = handles.iter().map(|h| match h {
                interop::Bound::ImageArray(views) => views.iter().collect(),
                interop::Bound::Buffer(_) | interop::Bound::Image(_) | interop::Bound::Sampler(_) | interop::Bound::AccelerationStructure(_) => Vec::new(),
            }).collect();
            let entries: Vec<_> = self.slots.iter().zip(&handles).zip(&view_refs).map(|(((e, _), h), refs)| wgpu::BindGroupEntry {
                binding: e.binding,
                resource: h.binding_with_array(refs),
            }).collect();
            Ok(bindings::group(d, &self.layout, &entries))
        }).collect::<Result<Vec<_>>>()?;
        self.cached = Some((epoch, variants));
        Ok(())
    }
}

pub(super) fn bound_groups<'a>(fixed: &'a wgpu::BindGroup, groups: &'a [Group], tables: &'a Tables) -> impl Iterator<Item = &'a wgpu::BindGroup> {
    std::iter::once(fixed).chain(groups.iter().map(move |g| g.bound(tables)))
}

#[allow(clippy::large_enum_variant)]
enum Operation { Kernel(wgpu::ComputePipeline, schedule::Work), Draw(embed::Render), Mips(TableId, Option<(u64, mips::Mips)>) }
struct Command { groups: Vec<Group>, ping_pong_writes: Vec<TableId>, op: Operation }
impl Command {
    fn dispatch_step(&self, fixed: &wgpu::BindGroup, tables: &Tables, pipeline: &wgpu::ComputePipeline, work: Work, step_offset: u32) -> Pass {
        Pass::ComputeStep(vec![StepDispatch {
            dispatch: Dispatch { pipeline: pipeline.clone(), groups: bound_groups(fixed, &self.groups, tables).cloned().collect(), work },
            step_offset,
        }])
    }
}

struct CachedLoopSeq { epoch: u64, viewport: [u32; 2], active_counts: Vec<(TableId, u32)>, seq: Arc<LoopSeq> }

pub(super) struct ComputeCache {
    fixed: wgpu::BindGroup, frame: wgpu::Buffer, input_buffer: wgpu::Buffer, param_buffer: wgpu::Buffer, _step_buffer: wgpu::Buffer,
    pub params: params::Params, pub input: inputs::Inputs, pub outbox: Option<TableId>, mip_pipelines: mips::Pipelines,
    pub creates: PipelineCreates, cache: Option<wgpu::PipelineCache>, clock: Option<fn() -> Duration>,
    rasters: Vec<(RasterRecipe, wgpu::RenderPipeline)>, pub(super) templates: Templates, gpu_templates: BTreeSet<TableId>,
    order: Vec<Order>, passes: BTreeMap<PassId, Command>, waves: BTreeMap<PassId, u16>, loop_seqs: BTreeMap<PassId, CachedLoopSeq>,
}

#[cfg(not(target_arch = "wasm32"))]
fn create_all<T: Send + 'static, P: Send + 'static>(recipes: Vec<T>, create: impl Fn(T) -> P + Send + Sync + 'static) -> Result<Vec<P>> {
    if recipes.len() <= 1 { return Ok(recipes.into_iter().map(create).collect()); }
    let create = Arc::new(create);
    let workers: Vec<_> = recipes.into_iter().map(|r| { let c = Arc::clone(&create); loft_std::worker(move || c(r)) }).collect();
    workers.into_iter().map(|w| w.map_err(|e| RunnerError::InvalidShader(e.to_string()))?.recv().map_err(|_| RunnerError::Unsupported("pipeline worker stopped"))).collect()
}

#[cfg(target_arch = "wasm32")]
fn create_all<T, P>(recipes: Vec<T>, create: impl Fn(T) -> P) -> Result<Vec<P>> { Ok(recipes.into_iter().map(create).collect()) }

fn collect_in_loop(order: &[Order], in_loop: bool, out: &mut BTreeSet<PassId>) {
    for item in order {
        match item {
            Order::Run(id) if in_loop => { out.insert(*id); }
            Order::Run(_) => {}
            Order::Repeat { children, .. } => collect_in_loop(children, true, out),
            Order::Lockstep(ids) if in_loop => out.extend(ids.iter().copied()),
            Order::Lockstep(_) => {}
        }
    }
}

impl ComputeCache {
    #[allow(clippy::too_many_arguments)]
    pub fn prepare(
        d: &wgpu::Device, b: &Bundle, exec: &execution::Execution, adapter: Option<&wgpu::Adapter>,
        cache: Option<&wgpu::PipelineCache>, canvas: Option<(&attachments::Target<'_>, &Tables)>,
        clock: Option<fn() -> Duration>, modules: BTreeMap<ModuleId, naga::Module>, inactive: &BTreeSet<PassId>,
    ) -> Result<Self> {
        use wgpu::{BufferBindingType::{Storage, Uniform}, BufferUsages as U};
        let downlevel = adapter.map_or_else(wgpu::DownlevelFlags::all, |a| a.get_downlevel_capabilities().flags);
        let shaders = schedule::modules(&b.modules, d.features(), downlevel, modules)?;
        let (schedule, shaders) = schedule::Schedule::link_with_inactive(b, exec, shaders, inactive)?;
        let mut ranges: BTreeMap<_, _> = exec.ranges.iter().map(|r| ((r.pass, r.group, r.slot), (r.offset, r.size))).collect();
        if ranges.len() != exec.ranges.len() { return Err(RunnerError::AbiMismatch); }
        let limits = d.limits();
        let usages: BTreeMap<_, _> = b.tables.iter().map(|t| (t.id, (interop::logical_size(t), interop::buffer_usage(b, t.id)))).collect();
        let pp_tables: BTreeSet<TableId> = b.tables.iter().filter(|t| t.lifetime.is_ping_pong()).map(|t| t.id).collect();
        for (&id, pass) in &schedule.passes {
            let (schedule::Pass::Kernel { slots, .. } | schedule::Pass::Draw(_, slots, _)) = pass else { continue };
            for (group, slots) in (1u8..).zip(slots) {
                for (slot, table) in slots {
                    let range = ranges.remove(&(id, group, slot.binding));
                    if range.is_some() && !matches!(slot.ty, wgpu::BindingType::Buffer { .. }) { return Err(RunnerError::AbiMismatch); }
                    if slot.count.is_some() {
                        let ok = match slot.ty {
                            wgpu::BindingType::Texture { .. } => d.features().contains(wgpu::Features::TEXTURE_BINDING_ARRAY),
                            wgpu::BindingType::StorageTexture { .. } => d.features().contains(wgpu::Features::TEXTURE_BINDING_ARRAY | wgpu::Features::STORAGE_RESOURCE_BINDING_ARRAY),
                            wgpu::BindingType::Buffer { .. } | wgpu::BindingType::Sampler(_)
                            | wgpu::BindingType::AccelerationStructure { .. } | wgpu::BindingType::ExternalTexture => false,
                        };
                        if !ok { return Err(RunnerError::Unsupported("texture binding arrays")); }
                    }
                    match slot.ty {
                        wgpu::BindingType::Buffer { .. } => {
                            let (logical, usage) = usages[table];
                            let (off, sz) = range.unwrap_or((0, logical));
                            interop::buffer_range(logical, usage, logical, off, sz, slot, &limits)?;
                        }
                        wgpu::BindingType::StorageTexture { format, access, .. } => interop::storage_access(d.features(), adapter, format, access)?,
                        wgpu::BindingType::AccelerationStructure { vertex_return: true }
                            if !d.features().contains(wgpu::Features::EXPERIMENTAL_RAY_HIT_VERTEX_RETURN) =>
                        {
                            return Err(RunnerError::Unsupported("ray-hit vertex return"));
                        }
                        wgpu::BindingType::Sampler(_) | wgpu::BindingType::Texture { .. }
                        | wgpu::BindingType::AccelerationStructure { vertex_return: false }
                        | wgpu::BindingType::AccelerationStructure { vertex_return: true }
                        | wgpu::BindingType::ExternalTexture => {}
                    }
                }
            }
        }
        if !ranges.is_empty() { return Err(RunnerError::AbiMismatch); }
        let templates = Templates::new(b, 256)?;
        let gpu_templates = b.resources.frame.iter().flat_map(|f| &f.variants).map(|(_, t)| *t).filter(|t| {
            loft_std::bundle::passes(&b.passes).filter(|p| !inactive.contains(&p.id)).flat_map(|p| &p.bindings).any(|x| x.resource == *t && x.access == BindAccess::ReadWriteStorage)
        }).collect();
        let (device, sources) = (d.clone(), shader_sources(d, &b.modules, shaders)?);
        let modules: BTreeMap<_, _> = create_all(sources, move |(id, source)| (id, device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source })))?.into_iter().collect();
        let (storage, vis) = (Storage { read_only: true }, wgpu::ShaderStages::COMPUTE | wgpu::ShaderStages::VERTEX_FRAGMENT);
        let layout = bindings::layout(d, &[
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(0, Uniform) },
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(1, storage) },
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(2, storage) },
            bindings::dynamic_uniform_slot(STEP_UNIFORM_BINDING, wgpu::BufferSize::new(32)),
        ]);
        let frame = storage::buffer(d, None, 256, U::UNIFORM | U::COPY_DST);
        let limit = limits.max_storage_buffer_binding_size;
        let (input, params) = (inputs::Inputs::new(&b.resources.inputs, limit)?, params::Params::new(&b.params, limit)?);
        let input_buffer = storage::buffer(d, None, input.size().max(4), U::STORAGE | U::COPY_DST);
        let param_buffer = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: None, usage: U::STORAGE | U::COPY_DST, contents: params.bytes() });
        if schedule.step_ring_bytes.len() as u64 > limits.max_buffer_size { return Err(RunnerError::Capacity); }
        let step_buffer = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("step uniform ring"), usage: U::UNIFORM, contents: &schedule.step_ring_bytes });
        let step_binding = wgpu::BindingResource::Buffer(wgpu::BufferBinding { buffer: &step_buffer, offset: 0, size: wgpu::BufferSize::new(u64::from(STEP_UNIFORM_STRIDE)) });
        let fixed = bindings::group_resources(d, &layout, &[frame.as_entire_binding(), input_buffer.as_entire_binding(), param_buffer.as_entire_binding(), step_binding]);
        #[allow(clippy::mutable_key_type)]
        let (mut layouts, mut pipelines) = (HashMap::new(), HashMap::new());
        let mut link = |id, slots: schedule::Slots, immediate_size: u32| -> Result<_> {
            if immediate_size > 0 {
                if !d.features().contains(wgpu::Features::IMMEDIATES) { return Err(RunnerError::Unsupported("immediate/push constants")); }
                if immediate_size > limits.max_immediate_size { return Err(RunnerError::Capacity); }
            }
            let mut pp_writes = BTreeSet::new();
            let groups: Vec<_> = slots.into_iter().enumerate().map(|(index, slots)| {
                let entries: Vec<_> = slots.iter().map(|(e, _)| *e).collect();
                let mut pp_set = BTreeSet::new();
                for (e, table) in &slots {
                    if pp_tables.contains(table) { pp_set.insert(*table); if is_write_binding(e.ty) { pp_writes.insert(*table); } }
                }
                let layout = layouts.entry(entries.clone()).or_insert_with(|| bindings::layout(d, &entries)).clone();
                let ranges = exec.ranges.iter().filter(|r| r.pass == id && usize::from(r.group) == index + 1).map(|r| (r.slot, (r.offset, r.size))).collect();
                Group { slots, ping_pong: pp_set.into_iter().collect(), ranges, layout, cached: None }
            }).collect();
            let bgls: Vec<_> = std::iter::once(Some(&layout)).chain(groups.iter().map(|g| Some(&g.layout))).collect();
            let key: Vec<_> = groups.iter().map(|g| g.layout.clone()).collect();
            let pl = pipelines.entry((key, immediate_size)).or_insert_with(|| {
                d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &bgls, immediate_size })
            }).clone();
            Ok((groups, pl, pp_writes))
        };
        let mut in_loop_passes = BTreeSet::new();
        collect_in_loop(&schedule.order, false, &mut in_loop_passes);
        #[allow(clippy::mutable_key_type)]
        let (mut passes, mut linked, mut recipes, mut renders, mut unique) = (BTreeMap::new(), Vec::new(), Vec::new(), Vec::new(), HashMap::new());
        for (id, pass) in schedule.passes {
            match pass {
                schedule::Pass::Kernel { module, entry, work, slots, immediate_size } => {
                    let (groups, layout, pp_writes) = link(id, slots, immediate_size)?;
                    let index = *unique.entry((module, entry.clone(), layout.clone())).or_insert_with(|| { recipes.push((module, entry.clone(), layout.clone())); recipes.len() - 1 });
                    linked.push((id, groups, pp_writes.into_iter().collect::<Vec<_>>(), work, index));
                }
                schedule::Pass::Draw(spec, slots, uses_step) => {
                    let (groups, layout, mut pp_writes) = link(id, slots, spec.immediate_size)?;
                    for t in &spec.targets.colors { if pp_tables.contains(&t.table) { pp_writes.insert(t.table); } }
                    if let Some(depth) = &spec.targets.depth && depth.write && pp_tables.contains(&depth.table) { pp_writes.insert(depth.table); }
                    let pp_draw_bufs = spec.draws.iter().any(|d| {
                        pp_tables.contains(&d.decl.args)
                            || d.decl.vertex.is_some_and(|v| pp_tables.contains(&v))
                            || d.index.is_some_and(|(i, _)| pp_tables.contains(&i))
                    });
                    let bypass_bundle = (in_loop_passes.contains(&id) && uses_step) || !pp_writes.is_empty() || pp_draw_bufs || groups.iter().any(|g| !g.ping_pong.is_empty());
                    let shaders = spec.draws.iter().map(|draw| modules[&draw.decl.module].clone()).collect();
                    let draw = embed::Render { spec, shaders, layout, cached: None, additive: exec.additive.contains(&id), bypass_bundle };
                    if let Some((target, tables)) = canvas { draw.misses(target, |id| tables.get(&id)?.attachment(), &mut renders)?; }
                    passes.insert(id, Command { groups, ping_pong_writes: pp_writes.into_iter().collect(), op: Operation::Draw(draw) });
                }
                schedule::Pass::Mips(texture) => { passes.insert(id, Command { groups: Vec::new(), ping_pong_writes: Vec::new(), op: Operation::Mips(texture, None) }); }
            }
        }
        enum Recipe { Kernel(ModuleId, String, wgpu::PipelineLayout, wgpu::ShaderModule), Raster(RasterRecipe, wgpu::ShaderModule) }
        enum Built { Kernel(wgpu::ComputePipeline, (String, f64)), Raster(RasterRecipe, wgpu::RenderPipeline, f64) }
        let jobs = recipes.into_iter().map(|(m, e, l)| Recipe::Kernel(m, e, l, modules[&m].clone())).chain(renders.into_iter().map(|(r, s)| Recipe::Raster(r, s))).collect();
        let (device, pipeline_cache, mut creates, mut rasters, mut kernels) = (d.clone(), cache.cloned(), PipelineCreates::default(), Vec::new(), Vec::new());
        for built in create_all(jobs, move |recipe| match recipe {
            Recipe::Kernel(m, e, l, s) => { let (p, ms) = timed(clock, || pipeline(&device, &l, &s, &e, pipeline_cache.as_ref())); Built::Kernel(p, (format!("{} {e}", m.0), ms)) }
            Recipe::Raster(r, s) => { let (p, ms) = timed(clock, || r.create(&device, &s, pipeline_cache.as_ref())); Built::Raster(r, p, ms) }
        })? {
            match built {
                Built::Kernel(p, t) => { kernels.push(p); creates.compute.push(t); }
                Built::Raster(r, p, ms) => { creates.render.push((r.name(), ms)); rasters.push((r, p)); }
            }
        }
        for (id, groups, ping_pong_writes, work, index) in linked {
            passes.insert(id, Command { groups, ping_pong_writes, op: Operation::Kernel(kernels[index].clone(), work) });
        }
        let waves = loft_std::bundle::passes(&b.passes).map(|p| (p.id, p.wave)).collect();
        Ok(Self {
            waves, fixed, frame, input_buffer, param_buffer, _step_buffer: step_buffer, params, input,
            outbox: schedule.outbox, mip_pipelines: Default::default(), creates, cache: cache.cloned(),
            clock, rasters, templates, gpu_templates, order: schedule.order, passes, loop_seqs: BTreeMap::new(),
        })
    }

    pub fn resource_bindings(&self, id: TableId) -> impl Iterator<Item = &wgpu::BindGroupLayoutEntry> { self.resource_slots(id).map(|(e, _)| e) }
    fn resource_slots(&self, id: TableId) -> impl Iterator<Item = (&wgpu::BindGroupLayoutEntry, &Group)> {
        self.passes.values().flat_map(|c| &c.groups).flat_map(move |g| g.slots.iter().filter_map(move |(e, t)| (*t == id).then_some((e, g))))
    }
    pub fn check_buffer(&self, table: TableId, capacity: u64, usage: wgpu::BufferUsages, logical: u64, limits: &wgpu::Limits) -> Result<()> {
        for (slot, group) in self.resource_slots(table) {
            let (off, sz) = group.range(slot.binding, logical);
            interop::buffer_range(capacity, usage, logical, off, sz, slot, limits)?;
        }
        Ok(())
    }
    pub fn fused(&self, id: PassId) -> Option<&Fused> {
        if let Operation::Kernel(_, schedule::Work::Ticks(f)) = &self.passes.get(&id)?.op { Some(f) } else { None }
    }
}

fn naga_module_digest(id: ModuleId, ir: &naga::Module) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    hasher.update(&id.0.to_le_bytes());
    hasher.update(&(ir.entry_points.len() as u64).to_le_bytes());
    for ep in &ir.entry_points {
        hasher.update(&(ep.name.len() as u64).to_le_bytes());
        hasher.update(ep.name.as_bytes());
        hasher.update(format!("{:?}", ep.stage).as_bytes());
        for s in ep.workgroup_size { hasher.update(&s.to_le_bytes()); }
    }
    hasher.update(&(ir.functions.len() as u64).to_le_bytes());
    hasher.update(&(ir.global_variables.len() as u64).to_le_bytes());
    hasher.update(&(ir.types.len() as u64).to_le_bytes());
    *hasher.finalize().as_bytes()
}

#[allow(clippy::too_many_arguments)]
pub(super) fn hot_swap_naga_module(
    device: &wgpu::Device,
    adapter: Option<&wgpu::Adapter>,
    cache: Option<&wgpu::PipelineCache>,
    clock: Option<fn() -> Duration>,
    inst: &mut Instance,
    module: ModuleId,
    ir: naga::Module,
    fallback_wgsl: Option<&str>,
) -> Result<()> {
    let mut decl = inst.decl.clone();
    let m = decl.modules.iter_mut().find(|m| m.id == module).ok_or(RunnerError::UnknownResource)?;
    m.target = ShaderTarget::NagaIr;
    (m.bytes, m.hash) = match fallback_wgsl {
        Some(wgsl) => (Box::<[u8]>::from(wgsl.as_bytes()), *blake3::hash(wgsl.as_bytes()).as_bytes()),
        None => (Box::<[u8]>::default(), naga_module_digest(module, &ir)),
    };
    let mut supplied = inst.naga_modules.clone();
    supplied.insert(module, ir);
    let mut replacement = ComputeCache::prepare(
        device, &decl, &inst.execution, adapter, cache, None, clock, supplied.clone(), &inst.inactive_passes,
    )?;
    replacement.params.copy_from(&inst.compute.params);
    (inst.decl, inst.compute, inst.naga_modules) = (decl, replacement, supplied);
    Ok(())
}

fn shader_sources(d: &wgpu::Device, blobs: &[ModuleBlob], mut shaders: BTreeMap<ModuleId, schedule::Shader>) -> Result<Vec<(ModuleId, wgpu::ShaderSource<'static>)>> {
    let browser = cfg!(target_arch = "wasm32") && d.adapter_info().backend == wgpu::Backend::BrowserWebGpu;
    blobs.iter().map(|blob| {
        let shader = shaders.remove(&blob.id).ok_or(RunnerError::AbiMismatch)?;
        if browser {
            if blob.target == ShaderTarget::Wgsl || !blob.bytes.is_empty() {
                return Ok((blob.id, wgpu::ShaderSource::Wgsl(std::str::from_utf8(&blob.bytes).map_err(|_| RunnerError::AbiMismatch)?.to_owned().into())));
            }
            return Err(RunnerError::Unsupported("BrowserWebGpu requires fallback WGSL bytes for NagaIr"));
        }
        Ok((blob.id, wgpu::ShaderSource::Naga(std::borrow::Cow::Owned(shader.ir))))
    }).collect()
}

struct Batch<'a> { encoder: &'a mut wgpu::CommandEncoder, timer: Option<&'a wgpu::QuerySet>, timestamp_start: u32, inside_pass_timestamps: bool, pending: Option<(u16, Pass, bool)>, report: FrameRecord, stamp_error: bool }
impl<'a> Batch<'a> {
    fn stamps(&mut self) -> Option<Stamps<'a>> {
        let set = self.timer?;
        let start = (self.report.stages.len() as u32).checked_mul(2).and_then(|i| self.timestamp_start.checked_add(i));
        if let Some(start) = start.filter(|&s| s < set.count().saturating_sub(1)) { Some(Stamps { set, start: Some(start), end: Some(start + 1) }) }
        else { self.stamp_error = true; None }
    }
    fn flush(&mut self) {
        if let Some((wave, pass, required)) = self.pending.take() {
            let stamps = self.stamps();
            self.report.timestamp_required.push(required);
            let multi = matches!(&pass, Pass::Compute(k) if k.len() > 1) || matches!(&pass, Pass::ComputeStep(k) if k.len() > 1);
            let inside = self.inside_pass_timestamps && self.timer.is_some() && multi;
            self.report.commands += if inside { pass.record_with_dispatch_stamps(self.encoder, stamps, true) } else { pass.record(self.encoder, stamps) };
            self.report.stages.push(wave.to_string());
        }
    }
    fn push(&mut self, wave: u16, pass: Pass) {
        let required = pass.timestamp_required();
        let pass = if let Some((w, current, live)) = &mut self.pending {
            // Dispatches are ordered within a compute pass. Without a timer we
            // can share the encoder across waves, retaining the logical stages.
            // A separate Metal encoder per wave loses the device on long chains.
            // The v4 path carries a dynamic step offset on each dispatch.
            // Append like variants only, so those offsets survive the join.
            if *w != wave && self.timer.is_none() && matches!((&*current, &pass),
                (Pass::ComputeStep(_), Pass::ComputeStep(_)) | (Pass::Compute(_), Pass::Compute(_))) {
                self.report.stages.push(w.to_string());
                self.report.timestamp_required.push(*live);
                *w = wave;
                *live = false;
            }
            if *w == wave {
                match current.append(pass) {
                    Ok(()) => { *live |= required; return; }
                    Err(pass) => pass,
                }
            } else { pass }
        } else { pass };
        self.flush();
        self.pending = Some((wave, pass, required));
    }
}

struct FrameWalk<'a, 'b> {
    d: &'a wgpu::Device, c: &'a ComputeCache, execution: &'a execution::Execution, viewport: [u32; 2],
    initializers: &'a initialize::Initializers, checkpoints: &'a [Arc<wgpu::Buffer>], state_decl: &'a Option<StateStoreDecl>,
    target: Option<&'a attachments::Target<'a>>, persistent: &'a BTreeSet<TableId>, force_clear: &'a BTreeSet<TableId>,
    trigger_due: &'a [bool], options: &'a FrameOptions<'a>, clock: Clock<'a>, frame_flags: u32,
    tables: &'a mut Tables, history: &'a mut History, uploads: &'a mut wgpu::util::StagingBelt, batch: Batch<'b>,
    written: BTreeSet<TableId>, template: Option<TableId>, trigger_ran: Vec<bool>, raster_error: Option<RunnerError>,
}

impl FrameWalk<'_, '_> {
    fn sync_frame_template(&mut self, id: PassId) {
        let Some(mut bytes) = self.c.templates.change(id, &mut self.template, self.clock.time as f32) else { return };
        self.batch.flush();
        let selected = self.template.expect("selected frame table");
        if self.c.gpu_templates.contains(&selected) {
            let src = self.tables[&selected].bytes().expect("validated frame storage");
            self.batch.encoder.copy_buffer_to_buffer(src, 0, &self.c.frame, 0, Some(self.c.frame.size()));
        } else {
            if let Some(f) = self.options.uniform { bytes = f(selected); }
            if bytes.len() >= 180 {
                let cur = u32::from_le_bytes(bytes[176..180].try_into().unwrap());
                bytes[176..180].copy_from_slice(&(cur | self.frame_flags).to_le_bytes());
            }
            upload(self.uploads, self.batch.encoder, &bytes, &self.c.frame, 0);
        }
    }

    fn submit_band(&mut self, wave: u16, y: u32, bands: &frame::Bands<'_>) -> Result<()> {
        self.uploads.finish_and_recall_on_submit(self.batch.encoder);
        let enc = std::mem::replace(self.batch.encoder, self.d.create_command_encoder(&Default::default()));
        let index = bands.queue.submit([enc.finish()]);
        self.d.poll(wgpu::PollType::Wait { submission_index: Some(index), timeout: None }).map_err(|_| RunnerError::Readback)?;
        if !(bands.healthy)(wave, y) { return Err(RunnerError::Readback); }
        Ok(())
    }

    fn record_bands(&mut self, wave: u16, pass: Pass, bands: &frame::Bands<'_>) -> Result<()> {
        let Pass::Render { mut colors, mut depth, rasters } = pass else { return Err(RunnerError::AbiMismatch); };
        let view = colors.first().map(|c| &c.view).or_else(|| depth.as_ref().map(|d| &d.view)).ok_or(RunnerError::UnknownResource)?;
        let (width, height) = (view.texture().width(), view.texture().height());
        self.batch.flush();
        // Isolate the preceding waves. A heavy compute prefix must not share
        // a Metal command buffer with the first strip, or queue behind the last.
        self.submit_band(wave, 0, bands)?;
        let rows = bands.rows.get();
        for y in (0..height).step_by(rows as usize) {
            let rect = [width, y, rows.min(height - y)];
            self.batch.report.commands += command::record_render(self.batch.encoder, &colors, depth.as_ref(), &rasters, None, Some(rect));
            // Clear only the first strip. Later passes must load every earlier pixel,
            // including the depth attachment. Scissors leave global coordinates intact.
            for color in &mut colors { color.ops.load = wgpu::LoadOp::Load; }
            if let Some(ops) = depth.as_mut().and_then(|d| d.ops.as_mut()) { ops.load = wgpu::LoadOp::Load; }
            self.submit_band(wave, y, bands)?;
        }
        self.batch.report.stages.push(wave.to_string());
        self.batch.report.timestamp_required.push(true);
        Ok(())
    }

    fn record_pass(&mut self, id: PassId, lockstep: Option<(u32, bool, bool)>, step_offset: u32) {
        let wave = self.c.waves[&id];
        if self.raster_error.is_some() || self.options.omit_wave == Some(wave) || self.options.omit_waves.contains(&wave) { return; }
        if let Some(&ti) = self.initializers.pass_trigger.get(&id) {
            if !self.trigger_due[ti] { return; }
            self.trigger_ran[ti] = true;
        }
        self.sync_frame_template(id);
        let bands = self.options.bands.as_ref().filter(|b| b.waves.contains(&wave));
        let cmd = &self.c.passes[&id];
        match &cmd.op {
            Operation::Kernel(k, schedule::Work::Dispatch(extent)) => {
                let work = resolve_work(self.d, self.tables, self.execution, self.viewport, id, extent).expect("validated extent");
                let pass = cmd.dispatch_step(&self.c.fixed, self.tables, k, work, step_offset);
                if let Some(packed) = self.initializers.packed.get(&id) {
                    self.batch.flush();
                    let stamps = self.batch.stamps();
                    self.batch.report.timestamp_required.push(true);
                    self.batch.report.commands += packed.record(&pass, self.batch.encoder, stamps);
                    self.batch.report.stages.push(wave.to_string());
                } else { self.batch.push(wave, pass); }
                for &pp in &cmd.ping_pong_writes { self.tables.get_mut(&pp).expect("ping-pong table").parity ^= 1; }
            }
            Operation::Draw(draw) => match draw.pass(
                self.target.expect("validated targets"), self.tables, &mut self.written, self.persistent,
                self.force_clear, &self.c.fixed, &cmd.groups, step_offset, bands.is_some(),
                |module| self.options.scissors.and_then(|f| f(wave, module)),
            ) {
                Ok(pass) => {
                    if let Some(bands) = bands {
                        if let Err(e) = self.record_bands(wave, pass, bands) { self.raster_error = Some(e); return; }
                    } else { self.batch.push(wave, pass); }
                    for &pp in &cmd.ping_pong_writes { self.tables.get_mut(&pp).expect("ping-pong table").parity ^= 1; }
                }
                Err(error) => self.raster_error = Some(error),
            },
            Operation::Mips(_, chain) => {
                self.batch.flush();
                let stamps = self.batch.stamps().map(|s| (s.set, s.start.expect("first mip stamp")));
                self.batch.report.commands += chain.as_ref().expect("prepared mip chain").1.encode(self.batch.encoder, stamps);
                self.batch.report.timestamp_required.push(true);
                self.batch.report.stages.push(wave.to_string());
            }
            Operation::Kernel(k, schedule::Work::Ticks(f)) => {
                self.batch.flush();
                let (table, args) = (&self.tables[&f.rows], self.tables[&f.args.resource].bytes().expect("validated arguments"));
                let (live, slots) = (table.bytes().expect("validated state table"), self.checkpoints.len());
                let keep = self.state_decl.as_ref().filter(|s| s.table == f.rows && slots != 0).map_or(0, |_| self.clock.keep);
                let (to, mut started, fixed, tables, checkpoints, clock, uploads, batch) = (
                    lockstep.map_or(self.clock.to, |(t, ..)| t), false, &self.c.fixed, &*self.tables, self.checkpoints, self.clock, &mut *self.uploads, &mut self.batch,
                );
                self.history.advance(id, table.active, to, f.max_ticks, keep, slots, |tick| match tick {
                    Tick::Checkpoint(i) => batch.encoder.copy_buffer_to_buffer(live, 0, &checkpoints[i], 0, Some(live.size())),
                    Tick::Dispatch(rows, ticks, last) => {
                        let (first, last) = lockstep.map_or((true, last), |(_, a, b)| (a, b));
                        let first = first && !started;
                        let stamps = clock.timer.filter(|_| first || last).map(|set| Stamps { set, start: first.then_some(0), end: last.then_some(1) });
                        started = true;
                        let work = [(rows.end - rows.start).div_ceil(f.workgroup), 1, 1];
                        upload(uploads, batch.encoder, &arguments(clock.id, &rows, ticks), args, 0);
                        batch.report.commands += cmd.dispatch_step(fixed, tables, k, Work::Direct(work), 0).record(batch.encoder, stamps);
                    }
                });
            }
        }
    }

    fn walk_order(&mut self, item: &Order, step_offset: u32) {
        match item {
            Order::Run(id) => self.record_pass(*id, None, step_offset),
            Order::Repeat { pass, wave, count, step_base_offset, children } => {
                if self.raster_error.is_some() || self.options.omit_wave == Some(*wave) || self.options.omit_waves.contains(wave) { return; }
                if let Some(&ti) = self.initializers.pass_trigger.get(pass) {
                    if !self.trigger_due[ti] { return; }
                    self.trigger_ran[ti] = true;
                }
                let no_omit = children.iter().all(|ch| matches!(ch, Order::Run(cid) if self.options.omit_wave != Some(self.c.waves[cid]) && !self.options.omit_waves.contains(&self.c.waves[cid])));
                if no_omit && let Some(cached) = self.c.loop_seqs.get(pass) {
                    if let Some(Order::Run(first)) = children.first() { self.sync_frame_template(*first); }
                    let initial_parity = cached.seq.ping_pong_tables.iter().enumerate().fold(0u64, |acc, (b, tid)| acc | ((u64::from(self.tables[tid].parity) & 1) << b));
                    let run = LoopRun { seq: Arc::clone(&cached.seq), iters: *count, step_base_offset: *step_base_offset, initial_parity };
                    let final_parity = run.final_parity();
                    for (b, tid) in cached.seq.ping_pong_tables.iter().enumerate() { self.tables.get_mut(tid).expect("ping-pong table").parity = ((final_parity >> b) & 1) as u8; }
                    self.batch.push(*wave, Pass::ComputeLoop(run));
                    return;
                }
                for iter in 0..*count {
                    let dyn_off = *step_base_offset + iter * STEP_UNIFORM_STRIDE;
                    for child in children { self.walk_order(child, dyn_off); }
                }
            }
            Order::Lockstep(ids) => for &id in ids { self.record_pass(id, None, step_offset); },
        }
    }
}

impl Instance {
    pub fn prepare(&mut self, d: &wgpu::Device, target: Option<&attachments::Target<'_>>, to: u32) -> Result<()> {
        if let Some(t) = target && self.viewport == [0, 0] {
            let [w, h] = [t.color.texture().width(), t.color.texture().height()];
            if w == 0 || h == 0 || w.max(h) > d.limits().max_texture_dimension_2d { return Err(RunnerError::Capacity); }
            let resizes: Vec<_> = self.execution.view_targets.iter().filter_map(|vt| {
                let ext = vt.scaled_extent(w, h);
                let cur = self.tables.get(&vt.table).and_then(|tb| tb.resource.extent());
                (cur != Some([ext[0], ext[1], 1])).then_some((vt.table, ext))
            }).collect();
            if !resizes.is_empty() {
                for &(tid, ext) in &resizes {
                    let tb = self.tables.get(&tid).ok_or(RunnerError::UnknownResource)?;
                    storage::validate_table_image_resize(d, tb, ext)?;
                }
                let epoch = interop::next_epoch(self.resource_epoch)?;
                for (tid, ext) in resizes {
                    let tb = self.tables.get_mut(&tid).ok_or(RunnerError::UnknownResource)?;
                    storage::recreate_table_image(d, tb, Some(ext))?;
                    if let Some(td) = self.decl.resources.textures.iter_mut().find(|td| td.table == tid) { td.extent = [ext[0], ext[1], 1]; }
                    (tb.epoch, tb.content_epoch) = (epoch, tb.content_epoch.saturating_add(1));
                }
                self.resource_epoch = epoch;
            }
            self.viewport = [w, h];
        }
        let (c, tables) = (&mut self.compute, &self.tables);
        let mut recipes = Vec::new();
        for cmd in c.passes.values() {
            if let Operation::Draw(draw) = &cmd.op {
                draw.misses(target.ok_or(RunnerError::Unsupported("render attachments are required"))?, |id| tables.get(&id)?.attachment(), &mut recipes)?;
            }
        }
        recipes.retain(|(r, _)| !c.rasters.iter().any(|(old, _)| old == r));
        let (device, cache, clock) = (d.clone(), c.cache.clone(), c.clock);
        for (recipe, pipe, ms) in create_all(recipes, move |(r, s)| { let (p, ms) = timed(clock, || r.create(&device, &s, cache.as_ref())); (r, p, ms) })? {
            c.creates.render.push((recipe.name(), ms));
            c.rasters.push((recipe, pipe));
        }
        let limit = d.limits().max_compute_workgroups_per_dimension;
        for (&id, cmd) in &mut c.passes {
            for group in &mut cmd.groups { group.resolve(d, tables, self.resource_epoch)?; }
            match &mut cmd.op {
                Operation::Kernel(_, schedule::Work::Dispatch(ext)) => { resolve_work(d, tables, &self.execution, self.viewport, id, ext)?; }
                Operation::Kernel(_, schedule::Work::Ticks(f)) => check_fused(f, id, tables, to, &mut self.history, limit)?,
                Operation::Draw(draw) => draw.prepare(d, target.expect("validated render target"), &c.fixed, &cmd.groups, tables, self.resource_epoch, &c.rasters)?,
                Operation::Mips(id, chain) => {
                    let table = &tables[id];
                    if chain.as_ref().is_none_or(|(e, _)| *e != table.epoch) {
                        let texture = table.resource.texture().ok_or(RunnerError::UnknownResource)?;
                        let dim = self.initializers.dimensions.get(id).copied().map_or_else(|| mips::portable(&texture), Ok)?;
                        *chain = Some((table.epoch, c.mip_pipelines.prepare(d, &texture, dim, c.cache.as_ref(), c.clock, &mut c.creates.compute)?));
                    }
                }
            }
        }
        prepare_loop_seqs(d, &self.compute.order, &self.compute.passes, &self.compute.fixed, &self.compute.templates, &self.initializers, &self.execution, &self.tables, self.resource_epoch, self.viewport, &mut self.compute.loop_seqs)?;
        Ok(())
    }

    pub fn record_frame(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, clock: Clock<'_>, target: Option<&attachments::Target<'_>>, options: FrameOptions<'_>) -> Result<FrameRecord> {
        if options.bands.is_some() && (options.timestamps.is_some() || options.scissors.is_some()) {
            return Err(RunnerError::Unsupported("banded rendering requires untimed, unscissored passes"));
        }
        let result = self.record_uploaded_frame(d, enc, clock, target, options);
        self.uploads.finish_and_recall_on_submit(enc);
        result
    }

    fn reset_cut_targets(&mut self, d: &wgpu::Device) -> Result<()> {
        let cut: Vec<TableId> = self.execution.view_targets.iter().filter(|vt| vt.reset_on_cut).map(|vt| vt.table).collect();
        if cut.is_empty() { return Ok(()); }
        let (next, mut changed) = (interop::next_epoch(self.resource_epoch)?, false);
        for tid in cut {
            if let Some(t) = self.tables.get_mut(&tid) && storage::recreate_table_image(d, t, None)? {
                (t.epoch, t.content_epoch, changed) = (next, t.content_epoch.saturating_add(1), true);
            }
        }
        if changed { self.resource_epoch = next; }
        Ok(())
    }

    fn record_uploaded_frame(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, clock: Clock<'_>, target: Option<&attachments::Target<'_>>, options: FrameOptions<'_>) -> Result<FrameRecord> {
        if options.timestamps.is_some_and(|s| !matches!(s.ty(), wgpu::QueryType::Timestamp) || options.timestamp_start >= s.count()) { return Err(RunnerError::AbiMismatch); }
        if options.camera_cut { self.reset_cut_targets(d)?; }
        self.prepare(d, target, clock.to)?;
        let params_upload = self.compute.params.take_upload().map(<[u8]>::to_vec);
        let frame_flags = self.pending_flags | if options.camera_cut { CAM_FLAG_CUT } else { 0 } | if params_upload.is_some() { PARAMS_DIRTY } else { 0 };
        let (camera_bytes, camera_dirty) = detect_camera_change(&self.compute.templates, options.uniform, self.last_camera_bytes.as_ref(), options.camera_cut || (frame_flags & FIRST_FRAME) != 0);
        let persistent: BTreeSet<_> = self.execution.view_targets.iter().filter(|vt| vt.persistent).map(|vt| vt.table).collect();
        let force_clear: BTreeSet<_> = self.execution.view_targets.iter()
            .filter(|vt| vt.persistent && ((frame_flags & (FIRST_FRAME | VIEWPORT_RESIZED)) != 0 || (vt.reset_on_cut && (frame_flags & CAM_FLAG_CUT) != 0)))
            .map(|vt| vt.table).collect();

        clock.validate(&self.compute.order, |id| self.compute.fused(id).is_some_and(|f| self.tables[&f.rows].active > 0))?;
        let inputs = self.compute.input.advance((clock.time / f64::from(clock.dt)).round() as u64)?;
        let event_buffer = self.compute.outbox.map(|id| self.tables[&id].bytes().cloned()).transpose()?;
        if let Some(buffer) = &event_buffer {
            let outbox = match &mut self.outbox { Some(old) => old, slot @ None => slot.insert(events::Outbox::new(d, buffer.size())?) };
            outbox.prepare()?;
            outbox.begin(&mut self.uploads, enc, buffer)?;
        }
        if let Some(data) = &params_upload { upload(&mut self.uploads, enc, data, &self.compute.param_buffer, 0); }
        if let Some(data) = inputs { upload(&mut self.uploads, enc, data, &self.compute.input_buffer, 0); }
        for id in &self.decl.resources.resets {
            let t = self.tables.get(id).ok_or(RunnerError::UnknownResource)?;
            match &t.resource {
                Resource::SlabBuffer { slabs, slab_size, .. } => {
                    if t.decl.initial.is_empty() {
                        for slab in slabs { enc.clear_buffer(slab, 0, None); }
                    } else {
                        for (i, slab) in slabs.iter().enumerate() {
                            if let Ok(start) = usize::try_from((i as u64).saturating_mul(*slab_size)) && start < t.decl.initial.len() {
                                let end = start.saturating_add(*slab_size as usize).min(t.decl.initial.len());
                                upload(&mut self.uploads, enc, &t.decl.initial[start..end], slab, 0);
                            } else {
                                enc.clear_buffer(slab, 0, None);
                            }
                        }
                    }
                }
                Resource::Buffer(_) | Resource::PingPongBuffer(_) | Resource::Texture(_) | Resource::Attachment(..)
                | Resource::PingPongAttachment(..) | Resource::Sampler(_) | Resource::AccelerationStructure(_)
                | Resource::VacantAccelerationStructure | Resource::HostAttachment => {
                    let buf = t.bytes_slot(usize::from(t.parity))?;
                    if t.decl.initial.is_empty() { enc.clear_buffer(buf, 0, None); } else { upload(&mut self.uploads, enc, &t.decl.initial, buf, 0); }
                }
            }
        }
        if matches!(self.compute.templates, Templates::Clock) {
            upload(&mut self.uploads, enc, [(clock.time as f32).to_le_bytes(), clock.dt.to_le_bytes()].as_flattened(), &self.compute.frame, 0);
            upload(&mut self.uploads, enc, &frame_flags.to_le_bytes(), &self.compute.frame, 176);
        }

        let params_f32: Vec<f32> = self.compute.params.bytes().as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect();
        let trigger_due: Vec<bool> = self.initializers.triggers.iter().map(|g| g.state.is_due(&params_f32, &self.tables, frame_flags, camera_dirty, self.frame_idx)).collect();
        let froms: Vec<u32> = self.compute.order.iter().map(|item| match item {
            Order::Lockstep(ids) => ids.iter().filter_map(|&id| self.compute.fused(id).map(|f| self.history.seek(id, self.tables[&f.rows].active).iter().copied().min().unwrap_or(clock.to))).min().unwrap_or(clock.to),
            Order::Run(_) | Order::Repeat { .. } => clock.to,
        }).collect();

        let (report, trigger_ran) = {
            let mut walk = FrameWalk {
                d, c: &self.compute, execution: &self.execution, viewport: self.viewport, initializers: &self.initializers,
                checkpoints: &self.checkpoints, state_decl: &self.decl.state, target, persistent: &persistent,
                force_clear: &force_clear, trigger_due: &trigger_due, options: &options, clock, frame_flags,
                tables: &mut self.tables, history: &mut self.history, uploads: &mut self.uploads,
                batch: Batch { encoder: enc, timer: options.timestamps, timestamp_start: options.timestamp_start, inside_pass_timestamps: schedule::supports_inside_pass_timestamps(d), pending: None, stamp_error: false, report: FrameRecord::default() },
                written: BTreeSet::new(), template: None, trigger_ran: vec![false; self.initializers.triggers.len()], raster_error: None,
            };
            for (item, &from) in self.compute.order.iter().zip(&froms) {
                match item {
                    Order::Lockstep(ids) => {
                        let ticks = if from < clock.to { from + 1..=clock.to } else { clock.to..=clock.to };
                        let (first, last) = (*ticks.start(), *ticks.end());
                        for tick in ticks {
                            for (n, &id) in ids.iter().enumerate() {
                                walk.record_pass(id, Some((tick, tick == first && n == 0, tick == last && n + 1 == ids.len())), 0);
                            }
                        }
                    }
                    Order::Run(_) | Order::Repeat { .. } => walk.walk_order(item, 0),
                }
            }
            if let Some(error) = walk.raster_error { return Err(error); }
            walk.batch.flush();
            if walk.batch.stamp_error { return Err(RunnerError::Capacity); }
            if let (Some(buf), Some(events)) = (event_buffer.as_ref(), &mut self.outbox) { events.end(walk.batch.encoder, buf); }
            (walk.batch.report, walk.trigger_ran)
        };
        for (idx, ran) in trigger_ran.into_iter().enumerate() {
            if ran { self.initializers.triggers[idx].state.complete(&params_f32, &self.tables); }
        }
        if let Some(cam) = camera_bytes { self.last_camera_bytes = Some(cam); }
        (self.pending_flags, self.frame_idx) = (0, self.frame_idx.saturating_add(1));
        Ok(report)
    }

    pub fn record_load_bakes(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, timer: Option<&wgpu::QuerySet>) -> Result<FrameRecord> {
        let (c, mut report) = (&self.compute, FrameRecord::default());
        let params: Vec<_> = c.params.bytes().as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect();
        for init in self.initializers.triggers.iter_mut().filter(|g| g.load_bake_eligible && matches!(g.state, initialize::TriggerState::Load { done: false })) {
            let label = init.name.as_deref().unwrap_or("init");
            for (i, id) in init.passes.iter().enumerate() {
                let (cmd, start) = (&c.passes[id], report.stages.len() as u32 * 2);
                let stamp = timer.map(|set| Stamps { set, start: Some(start), end: Some(start + 1) });
                report.commands += match &cmd.op {
                    Operation::Kernel(k, schedule::Work::Dispatch(ext)) => {
                        let pass = cmd.dispatch_step(&c.fixed, &self.tables, k, resolve_work(d, &self.tables, &self.execution, self.viewport, *id, ext)?, 0);
                        mips::record(self.initializers.packed.get(id), &pass, enc, stamp)
                    }
                    Operation::Mips(_, chain) => chain.as_ref().expect("prepared mip chain").1.encode(enc, timer.map(|set| (set, start))),
                    Operation::Draw(_) | Operation::Kernel(_, schedule::Work::Ticks(_)) => return Err(RunnerError::AbiMismatch),
                };
                report.timestamp_required.push(true);
                report.stages.push(format!("{label} {}", if i == 0 { "base" } else { "mips" }));
            }
            init.state.complete(&params, &self.tables);
        }
        Ok(report)
    }
}

fn same_template(templates: &Templates, ids: &[PassId]) -> bool {
    let Templates::Tables { main, variants, .. } = templates else { return true; };
    let mut it = ids.iter().map(|id| variants.get(id).unwrap_or(main));
    it.next().is_none_or(|first| it.all(|t| t == first))
}

#[allow(clippy::too_many_arguments)]
fn prepare_loop_seqs(
    d: &wgpu::Device, order: &[Order], passes: &BTreeMap<PassId, Command>, fixed: &wgpu::BindGroup,
    templates: &Templates, initializers: &initialize::Initializers, exec: &execution::Execution,
    tables: &Tables, epoch: u64, viewport: [u32; 2], seqs: &mut BTreeMap<PassId, CachedLoopSeq>,
) -> Result<()> {
    for item in order {
        let Order::Repeat { pass, children, .. } = item else { continue };
        let Some(child_ids) = children.iter().map(|ch| match ch {
            Order::Run(cid) if !initializers.pass_trigger.contains_key(cid) && !initializers.packed.contains_key(cid) => {
                match passes.get(cid).map(|c| &c.op) {
                    Some(Operation::Kernel(_, schedule::Work::Dispatch(DispatchExtent::Indirect { buf, .. }))) => {
                        (!tables[buf].decl.lifetime.is_ping_pong()).then_some(*cid)
                    }
                    Some(Operation::Kernel(_, schedule::Work::Dispatch(DispatchExtent::Fixed(_) | DispatchExtent::FromRowCount { .. }))) => Some(*cid),
                    Some(Operation::Kernel(_, schedule::Work::Ticks(_)) | Operation::Draw(_) | Operation::Mips(_, _)) | None => None,
                }
            }
            Order::Run(_) | Order::Repeat { .. } | Order::Lockstep(_) => None,
        }).collect::<Option<Vec<_>>>() else { continue };
        if !same_template(templates, &child_ids) { continue; }
        let active_counts: Vec<_> = child_ids.iter().filter_map(|cid| {
            if let Operation::Kernel(_, schedule::Work::Dispatch(DispatchExtent::FromRowCount { table, .. })) = &passes[cid].op { Some((*table, tables[table].active)) } else { None }
        }).collect();
        if seqs.get(pass).is_some_and(|c| c.epoch == epoch && c.viewport == viewport && c.active_counts == active_counts) { continue; }
        let pp: Vec<TableId> = child_ids.iter().flat_map(|cid| passes[cid].groups.iter().flat_map(|g| &g.ping_pong).chain(&passes[cid].ping_pong_writes).copied()).collect::<BTreeSet<_>>().into_iter().collect();
        if pp.len() > 64 { continue; }
        let steps = child_ids.iter().map(|&cid| {
            let cmd = &passes[&cid];
            let Operation::Kernel(pipe, schedule::Work::Dispatch(ext)) = &cmd.op else { unreachable!() };
            let work = resolve_work(d, tables, exec, viewport, cid, ext)?;
            let write_mask = cmd.ping_pong_writes.iter().filter_map(|t| pp.iter().position(|p| p == t)).fold(0u64, |m, pos| m | (1u64 << pos));
            let groups = cmd.groups.iter().map(|g| LoopGroup {
                variants: g.variants().to_vec(),
                parity_bits: g.ping_pong.iter().map(|t| pp.iter().position(|p| p == t).expect("loop ping-pong") as u8).collect(),
            }).collect();
            Ok(LoopStep { pipeline: pipe.clone(), groups, write_mask, work })
        }).collect::<Result<Vec<_>>>()?;
        seqs.insert(*pass, CachedLoopSeq { epoch, viewport, active_counts, seq: Arc::new(LoopSeq { fixed: fixed.clone(), steps, ping_pong_tables: pp }) });
    }
    Ok(())
}

fn detect_camera_change(templates: &Templates, uniform: Option<&dyn Fn(TableId) -> Vec<u8>>, last: Option<&[u8; 140]>, forced: bool) -> (Option<[u8; 140]>, bool) {
    let Templates::Tables { main, bytes, .. } = templates else { return (None, forced); };
    let sample = uniform.map_or_else(|| bytes[main].to_vec(), |f| f(*main));
    if sample.len() < 140 { return (None, forced); }
    let cur: [u8; 140] = sample[..140].try_into().unwrap();
    (Some(cur), forced || last.is_none_or(|prev| prev != &cur))
}

fn resolve_work(d: &wgpu::Device, tables: &Tables, exec: &execution::Execution, viewport: [u32; 2], pass: PassId, extent: &DispatchExtent) -> Result<Work> {
    let limit = d.limits().max_compute_workgroups_per_dimension;
    if let Some(dyn_disp) = exec.dynamic_dispatch(pass) {
        let groups = match *dyn_disp {
            DynamicDispatch::Pixels { .. } if viewport[0] > 0 && viewport[1] > 0 => Some(dyn_disp.groups_for_extent([viewport[0], viewport[1], 1])),
            DynamicDispatch::Pixels { .. } => None,
            DynamicDispatch::Target { table, .. } => tables.get(&table).and_then(|t| t.resource.extent()).map(|e| dyn_disp.groups_for_extent(e)),
        };
        if let Some(groups) = groups {
            if groups.into_iter().any(|n| n > limit) { return Err(RunnerError::Capacity); }
            return Ok(Work::Direct(groups));
        }
    }
    Work::resolve(extent, limit, |id| tables[&id].active, |id| tables[&id].bytes_slot(usize::from(tables[&id].parity)))
}

pub(crate) fn upload(belt: &mut wgpu::util::StagingBelt, enc: &mut wgpu::CommandEncoder, bytes: &[u8], dst: &wgpu::Buffer, offset: u64) {
    if let Some(size) = wgpu::BufferSize::new(bytes.len() as u64) { belt.write_buffer(enc, dst, offset, size).copy_from_slice(bytes); }
}
