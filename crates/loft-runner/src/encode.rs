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
        wgpu::BindingType::StorageTexture { access, .. } => matches!(
            access,
            wgpu::StorageTextureAccess::WriteOnly | wgpu::StorageTextureAccess::ReadWrite | wgpu::StorageTextureAccess::Atomic
        ),
        wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, .. }
        | wgpu::BindingType::Sampler(_)
        | wgpu::BindingType::Texture { .. }
        | wgpu::BindingType::AccelerationStructure { .. }
        | wgpu::BindingType::ExternalTexture => false,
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
        let mut mask = 0usize;
        for (bit, id) in self.ping_pong.iter().enumerate() {
            mask |= (usize::from(tables[id].parity) & 1) << bit;
        }
        &variants[mask]
    }

    pub fn variants(&self) -> &[wgpu::BindGroup] {
        &self.cached.as_ref().expect("prepared group").1
    }

    fn range(&self, slot: u32, logical: u64) -> (u64, u64) { self.ranges.get(&slot).copied().unwrap_or((0, logical)) }

    fn resolve(&mut self, d: &wgpu::Device, tables: &Tables, epoch: u64) -> Result<()> {
        if interop::stale(self.cached.as_ref().map(|(e, _)| *e), self.slots.iter().map(|(_, id)| tables[id].epoch)) {
            let limits = d.limits();
            if self.ping_pong.len() > 8 { return Err(RunnerError::Capacity); }
            let combos = 1usize << self.ping_pong.len();
            let mut variants = Vec::with_capacity(combos);
            for mask in 0..combos {
                let handles = self.slots.iter().map(|(e, id)| {
                    let t = &tables[id];
                    let logical = interop::logical_size(&t.decl);
                    let parity_slot = if let Some(bit) = self.ping_pong.iter().position(|pp| pp == id) {
                        let p = (mask >> bit) & 1;
                        if is_write_binding(e.ty) { p ^ 1 } else { p }
                    } else {
                        0
                    };
                    // A runtime array must see the declared bytes, even when the host allocation has padding.
                    t.resource.bind_slot(e, logical, self.range(e.binding, logical), &limits, parity_slot)
                }).collect::<Result<Vec<_>>>()?;
                let entries: Vec<_> = self.slots.iter().zip(&handles)
                    .map(|((e, _), h)| wgpu::BindGroupEntry { binding: e.binding, resource: h.binding() }).collect();
                variants.push(bindings::group(d, &self.layout, &entries));
            }
            self.cached = Some((epoch, variants));
        }
        Ok(())
    }
}

pub(super) fn bound_groups<'a>(fixed: &'a wgpu::BindGroup, groups: &'a [Group], tables: &'a Tables) -> impl Iterator<Item = &'a wgpu::BindGroup> {
    std::iter::once(fixed).chain(groups.iter().map(move |g| g.bound(tables)))
}

#[allow(clippy::large_enum_variant)]
enum Operation {
    Kernel(wgpu::ComputePipeline, schedule::Work),
    Draw(embed::Render),
    Mips(TableId, Option<(u64, mips::Mips)>),
}
struct Command {
    groups: Vec<Group>,
    ping_pong_writes: Vec<TableId>,
    op: Operation,
}
impl Command {
    fn dispatch_step(&self, fixed: &wgpu::BindGroup, tables: &Tables, pipeline: &wgpu::ComputePipeline, work: Work, step_offset: u32) -> Pass {
        Pass::ComputeStep(vec![StepDispatch {
            dispatch: Dispatch {
                pipeline: pipeline.clone(),
                groups: bound_groups(fixed, &self.groups, tables).cloned().collect(),
                work,
            },
            step_offset,
        }])
    }
}

struct CachedLoopSeq {
    epoch: u64,
    viewport: [u32; 2],
    active_counts: Vec<(TableId, u32)>,
    seq: Arc<LoopSeq>,
}

pub(super) struct ComputeCache {
    fixed: wgpu::BindGroup,
    frame: wgpu::Buffer,
    input_buffer: wgpu::Buffer,
    param_buffer: wgpu::Buffer,
    _step_buffer: wgpu::Buffer,
    pub params: params::Params,
    pub input: inputs::Inputs,
    pub outbox: Option<TableId>,
    mip_pipelines: mips::Pipelines,
    pub creates: PipelineCreates,
    cache: Option<wgpu::PipelineCache>,
    clock: Option<fn() -> Duration>,
    rasters: Vec<(RasterRecipe, wgpu::RenderPipeline)>,
    pub(super) templates: Templates,
    gpu_templates: BTreeSet<TableId>,
    order: Vec<Order>,
    passes: BTreeMap<PassId, Command>,
    waves: BTreeMap<PassId, u16>,
    loop_seqs: BTreeMap<PassId, CachedLoopSeq>,
}

#[cfg(not(target_arch = "wasm32"))]
fn create_all<T: Send + 'static, P: Send + 'static>(recipes: Vec<T>, create: impl Fn(T) -> P + Send + Sync + 'static) -> Result<Vec<P>> {
    if recipes.len() <= 1 { return Ok(recipes.into_iter().map(create).collect()); }
    let create = Arc::new(create);
    let workers: Vec<_> = recipes.into_iter().map(|recipe| {
        let create = Arc::clone(&create);
        loft_std::worker(move || create(recipe))
    }).collect();
    workers.into_iter().map(|w| w.map_err(|e| RunnerError::InvalidShader(e.to_string()))?
        .recv().map_err(|_| RunnerError::Unsupported("pipeline worker stopped"))).collect()
}

#[cfg(target_arch = "wasm32")]
fn create_all<T, P>(recipes: Vec<T>, create: impl Fn(T) -> P) -> Result<Vec<P>> {
    Ok(recipes.into_iter().map(create).collect())
}

fn collect_in_loop_passes(order: &[Order], in_loop: bool, out: &mut BTreeSet<PassId>) {
    for item in order {
        match item {
            Order::Run(id) => { if in_loop { out.insert(*id); } }
            Order::Repeat { children, .. } => collect_in_loop_passes(children, true, out),
            Order::Lockstep(ids) => { if in_loop { out.extend(ids.iter().copied()); } }
        }
    }
}

impl ComputeCache {
    #[allow(clippy::too_many_arguments)]
    pub fn prepare(
        d: &wgpu::Device, b: &Bundle, exec: &execution::Execution,
        adapter: Option<&wgpu::Adapter>, cache: Option<&wgpu::PipelineCache>,
        canvas: Option<(&attachments::Target<'_>, &Tables)>, clock: Option<fn() -> Duration>,
        modules: BTreeMap<ModuleId, naga::Module>,
        inactive: &BTreeSet<PassId>,
    ) -> Result<Self> {
        use wgpu::{BufferBindingType::{Storage, Uniform}, BufferUsages as U};
        let downlevel = adapter.map_or_else(wgpu::DownlevelFlags::all, |a| a.get_downlevel_capabilities().flags);
        let shaders = schedule::modules(&b.modules, d.features(), downlevel, modules)?;
        let (schedule, shaders) = schedule::Schedule::link_with_inactive(b, exec, shaders, inactive)?;
        let mut ranges: BTreeMap<_, _> = exec.ranges.iter()
            .map(|r| ((r.pass, r.group, r.slot), (r.offset, r.size))).collect();
        if ranges.len() != exec.ranges.len() { return Err(RunnerError::AbiMismatch); }
        let limits = d.limits();
        let usages: BTreeMap<_, _> = b.tables.iter()
            .map(|t| (t.id, (interop::logical_size(t), interop::buffer_usage(b, t.id)))).collect();
        let ping_pong_tables: BTreeSet<TableId> = b.tables.iter()
            .filter(|t| t.lifetime.is_ping_pong())
            .map(|t| t.id)
            .collect();
        for (&id, pass) in &schedule.passes {
            let slots = match pass {
                schedule::Pass::Kernel { slots, .. } | schedule::Pass::Draw(_, slots, _) => slots,
                schedule::Pass::Mips(_) => continue,
            };
            for (group, slots) in (1u8..).zip(slots) {
                for (slot, table) in slots {
                    let range = ranges.remove(&(id, group, slot.binding));
                    if range.is_some() && !matches!(slot.ty, wgpu::BindingType::Buffer { .. }) {
                        return Err(RunnerError::AbiMismatch);
                    }
                    match slot.ty {
                        wgpu::BindingType::Buffer { .. } => {
                            let (logical, usage) = usages[table];
                            let (offset, size) = range.unwrap_or((0, logical));
                            interop::buffer_range(logical, usage, logical, offset, size, slot, &limits)?;
                        }
                        wgpu::BindingType::StorageTexture { format, access, .. } =>
                            interop::storage_access(d.features(), adapter, format, access)?,
                        wgpu::BindingType::Sampler(_) | wgpu::BindingType::Texture { .. }
                        | wgpu::BindingType::AccelerationStructure { .. } | wgpu::BindingType::ExternalTexture => {}
                    }
                }
            }
        }
        if !ranges.is_empty() { return Err(RunnerError::AbiMismatch); }
        let templates = Templates::new(b, 256)?;
        // A writable frame variant is produced on the GPU before it is selected.
        let gpu_templates = b.resources.frame.iter().flat_map(|f| &f.variants).map(|(_, t)| *t).filter(|t| {
            loft_std::bundle::passes(&b.passes).flat_map(|p| &p.bindings)
                .any(|binding| binding.resource == *t && binding.access == loft_ir::BindAccess::ReadWriteStorage)
        }).collect();
        let sources = shader_sources(d, &b.modules, shaders)?;
        let device = d.clone();
        let modules: BTreeMap<_, _> = create_all(sources, move |(id, source)| {
            (id, device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source }))
        })?.into_iter().collect();
        let storage = Storage { read_only: true };
        let vis = wgpu::ShaderStages::COMPUTE | wgpu::ShaderStages::VERTEX_FRAGMENT;
        let entries = vec![
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(0, Uniform) },
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(1, storage) },
            wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(2, storage) },
            bindings::dynamic_uniform_slot(STEP_UNIFORM_BINDING, wgpu::BufferSize::new(32)),
        ];
        let layout = bindings::layout(d, &entries);
        let frame = storage::buffer(d, None, 256, U::UNIFORM | U::COPY_DST);
        let limit = limits.max_storage_buffer_binding_size;
        let input = inputs::Inputs::new(&b.resources.inputs, limit)?;
        let input_buffer = storage::buffer(d, None, input.size().max(4), U::STORAGE | U::COPY_DST);
        let params = params::Params::new(&b.params, limit)?;
        let param_buffer = d.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: None, usage: U::STORAGE | U::COPY_DST, contents: params.bytes(),
        });
        let step_buffer = d.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("step uniform ring"), usage: U::UNIFORM, contents: &schedule.step_ring_bytes,
        });
        let step_binding = wgpu::BindingResource::Buffer(wgpu::BufferBinding {
            buffer: &step_buffer,
            offset: 0,
            size: wgpu::BufferSize::new(u64::from(STEP_UNIFORM_STRIDE)),
        });
        let fixed = bindings::group_resources(d, &layout, &[
            frame.as_entire_binding(), input_buffer.as_entire_binding(), param_buffer.as_entire_binding(), step_binding,
        ]);
        let mut layouts = HashMap::new();
        #[allow(clippy::mutable_key_type)]
        let mut pipelines = HashMap::new();
        let mut link = |id, slots: schedule::Slots| {
            let mut pp_writes = BTreeSet::new();
            let groups: Vec<_> = slots.into_iter().enumerate().map(|(index, slots)| {
                let entries: Vec<_> = slots.iter().map(|(e, _)| *e).collect();
                let mut pp_set = BTreeSet::new();
                for (e, table) in &slots {
                    if ping_pong_tables.contains(table) {
                        pp_set.insert(*table);
                        if is_write_binding(e.ty) { pp_writes.insert(*table); }
                    }
                }
                let layout = layouts.entry(entries.clone()).or_insert_with(|| bindings::layout(d, &entries)).clone();
                let ranges = exec.ranges.iter().filter(|r| r.pass == id && usize::from(r.group) == index + 1)
                    .map(|r| (r.slot, (r.offset, r.size))).collect();
                Group { slots, ping_pong: pp_set.into_iter().collect(), ranges, layout, cached: None }
            }).collect();
            let bgls: Vec<_> = std::iter::once(Some(&layout)).chain(groups.iter().map(|g| Some(&g.layout))).collect();
            let key: Vec<_> = groups.iter().map(|g| g.layout.clone()).collect();
            let pl = pipelines.entry(key).or_insert_with(|| d.create_pipeline_layout(
                &wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &bgls, immediate_size: 0 })).clone();
            (groups, pl, pp_writes)
        };
        let mut in_loop_passes = BTreeSet::new();
        collect_in_loop_passes(&schedule.order, false, &mut in_loop_passes);
        let (mut passes, mut linked, mut recipes, mut renders) = (BTreeMap::new(), Vec::new(), Vec::new(), Vec::new());
        #[allow(clippy::mutable_key_type)]
        let mut unique = HashMap::new();
        for (id, pass) in schedule.passes {
            match pass {
                schedule::Pass::Kernel { module, entry, work, slots, .. } => {
                    let (groups, layout, pp_writes) = link(id, slots);
                    let index = *unique.entry((module, entry.clone(), layout.clone())).or_insert_with(|| {
                        recipes.push((module, entry.clone(), layout.clone()));
                        recipes.len() - 1
                    });
                    linked.push((id, groups, pp_writes.into_iter().collect::<Vec<_>>(), work, index));
                }
                schedule::Pass::Draw(spec, slots, uses_step) => {
                    let (groups, layout, mut pp_writes) = link(id, slots);
                    for t in &spec.targets.colors {
                        if ping_pong_tables.contains(&t.table) { pp_writes.insert(t.table); }
                    }
                    if let Some(depth) = &spec.targets.depth
                        && depth.write && ping_pong_tables.contains(&depth.table)
                    {
                        pp_writes.insert(depth.table);
                    }
                    let touches_pp = !pp_writes.is_empty() || groups.iter().any(|g| !g.ping_pong.is_empty());
                    let bypass_bundle = (in_loop_passes.contains(&id) && uses_step) || touches_pp;
                    let shaders = spec.draws.iter().map(|draw| modules[&draw.decl.module].clone()).collect();
                    let draw = embed::Render { spec, shaders, layout, cached: None, additive: exec.additive.contains(&id), uses_step, bypass_bundle };
                    if let Some((target, tables)) = canvas {
                        draw.misses(target, |id| tables.get(&id)?.attachment(), &mut renders)?;
                    }
                    passes.insert(id, Command { groups, ping_pong_writes: pp_writes.into_iter().collect(), op: Operation::Draw(draw) });
                }
                schedule::Pass::Mips(texture) => {
                    passes.insert(id, Command { groups: Vec::new(), ping_pong_writes: Vec::new(), op: Operation::Mips(texture, None) });
                }
            }
        }
        enum Recipe { Kernel(ModuleId, String, wgpu::PipelineLayout, wgpu::ShaderModule), Raster(RasterRecipe, wgpu::ShaderModule) }
        enum Built { Kernel(wgpu::ComputePipeline, (String, f64)), Raster(RasterRecipe, wgpu::RenderPipeline, f64) }
        let jobs = recipes.into_iter().map(|(m, e, l)| Recipe::Kernel(m, e, l, modules[&m].clone()))
            .chain(renders.into_iter().map(|(r, s)| Recipe::Raster(r, s))).collect();
        let (device, pipeline_cache) = (d.clone(), cache.cloned());
        let (mut creates, mut rasters, mut kernels) = (PipelineCreates::default(), Vec::new(), Vec::new());
        for built in create_all(jobs, move |recipe| match recipe {
            Recipe::Kernel(module, entry, layout, shader) => {
                let (pipe, ms) = timed(clock, || pipeline(&device, &layout, &shader, &entry, pipeline_cache.as_ref()));
                Built::Kernel(pipe, (format!("{} {entry}", module.0), ms))
            }
            Recipe::Raster(recipe, shader) => {
                let (pipe, ms) = timed(clock, || recipe.create(&device, &shader, pipeline_cache.as_ref()));
                Built::Raster(recipe, pipe, ms)
            }
        })? {
            match built {
                Built::Kernel(pipe, timing) => { kernels.push(pipe); creates.compute.push(timing); }
                Built::Raster(recipe, pipe, ms) => { creates.render.push((recipe.name(), ms)); rasters.push((recipe, pipe)); }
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

    pub fn resource_bindings(&self, id: TableId) -> impl Iterator<Item = &wgpu::BindGroupLayoutEntry> {
        self.resource_slots(id).map(|(entry, _)| entry)
    }
    fn resource_slots(&self, id: TableId) -> impl Iterator<Item = (&wgpu::BindGroupLayoutEntry, &Group)> {
        self.passes.values().flat_map(|c| &c.groups).flat_map(move |g|
            g.slots.iter().filter_map(move |(entry, table)| (*table == id).then_some((entry, g))))
    }
    pub fn check_buffer(&self, table: TableId, capacity: u64, usage: wgpu::BufferUsages, logical: u64, limits: &wgpu::Limits) -> Result<()> {
        for (slot, group) in self.resource_slots(table) {
            let (offset, size) = group.range(slot.binding, logical);
            interop::buffer_range(capacity, usage, logical, offset, size, slot, limits)?;
        }
        Ok(())
    }
    pub fn fused(&self, id: PassId) -> Option<&Fused> {
        if let Operation::Kernel(_, schedule::Work::Ticks(f)) = &self.passes.get(&id)?.op { Some(f) } else { None }
    }
}

fn shader_sources(d: &wgpu::Device, blobs: &[ModuleBlob], mut shaders: BTreeMap<ModuleId, schedule::Shader>)
    -> Result<Vec<(ModuleId, wgpu::ShaderSource<'static>)>> {
    let browser = cfg!(target_arch = "wasm32") && d.adapter_info().backend == wgpu::Backend::BrowserWebGpu;
    blobs.iter().map(|blob| {
        let shader = shaders.remove(&blob.id).ok_or(RunnerError::AbiMismatch)?;
        if !browser { return Ok((blob.id, wgpu::ShaderSource::Naga(std::borrow::Cow::Owned(shader.ir)))); }
        // The browser backend re-emits IR as WGSL. Its writer can rename entry points and drop explicit layout.
        if blob.target != ShaderTarget::Wgsl { return Err(RunnerError::Unsupported("in-memory Naga IR on browser WebGPU")); }
        let source = std::str::from_utf8(&blob.bytes).map_err(|_| RunnerError::AbiMismatch)?;
        Ok((blob.id, wgpu::ShaderSource::Wgsl(source.to_owned().into())))
    }).collect()
}

struct Batch<'a> {
    encoder: &'a mut wgpu::CommandEncoder,
    timer: Option<&'a wgpu::QuerySet>,
    timestamp_start: u32,
    pending: Option<(u16, Pass)>,
    report: FrameRecord,
    stamp_error: bool,
}
impl<'a> Batch<'a> {
    fn stamps(&mut self) -> Option<Stamps<'a>> {
        let set = self.timer?;
        let start = (self.report.stages.len() as u32).checked_mul(2)
            .and_then(|index| self.timestamp_start.checked_add(index));
        if let Some(start) = start.filter(|&start| start < set.count().saturating_sub(1)) {
            Some(Stamps { set, start: Some(start), end: Some(start + 1) })
        } else {
            self.stamp_error = true;
            None
        }
    }
    fn flush(&mut self) {
        if let Some((wave, pass)) = self.pending.take() {
            let stamps = self.stamps();
            self.report.timestamp_required.push(pass.timestamp_required());
            self.report.commands += pass.record(self.encoder, stamps);
            self.report.stages.push(wave.to_string());
        }
    }
    fn push(&mut self, wave: u16, pass: Pass) {
        let pass = match &mut self.pending {
            Some((w, current)) if *w == wave => match current.append(pass) { Ok(()) => return, Err(pass) => pass },
            Some(_) | None => pass,
        };
        self.flush();
        self.pending = Some((wave, pass));
    }
}

struct FrameWalk<'a, 'b> {
    d: &'a wgpu::Device,
    c: &'a ComputeCache,
    execution: &'a execution::Execution,
    viewport: [u32; 2],
    initializers: &'a initialize::Initializers,
    checkpoints: &'a [Arc<wgpu::Buffer>],
    state_decl: &'a Option<StateStoreDecl>,
    target: Option<&'a attachments::Target<'a>>,
    persistent_targets: &'a BTreeSet<TableId>,
    force_clear_targets: &'a BTreeSet<TableId>,
    trigger_due: &'a [bool],
    options: &'a FrameOptions<'a>,
    clock: Clock<'a>,
    frame_flags: u32,
    tables: &'a mut Tables,
    history: &'a mut History,
    uploads: &'a mut wgpu::util::StagingBelt,
    batch: Batch<'b>,
    written: BTreeSet<TableId>,
    template: Option<TableId>,
    trigger_ran: Vec<bool>,
    raster_error: Option<RunnerError>,
}

impl FrameWalk<'_, '_> {
    fn sync_frame_template(&mut self, id: PassId) {
        if let Some(mut bytes) = self.c.templates.change(id, &mut self.template, self.clock.time as f32) {
            self.batch.flush();
            let selected = self.template.expect("selected frame table");
            if self.c.gpu_templates.contains(&selected) {
                let src = self.tables[&selected].bytes().expect("validated frame storage");
                self.batch.encoder.copy_buffer_to_buffer(src, 0, &self.c.frame, 0, Some(self.c.frame.size()));
            } else {
                if let Some(override_fn) = self.options.uniform { bytes = override_fn(selected); }
                stamp_frame_flags(&mut bytes, self.frame_flags);
                upload(self.uploads, self.batch.encoder, &bytes, &self.c.frame, 0);
            }
        }
    }

    fn record_pass(&mut self, id: PassId, lockstep: Option<(u32, bool, bool)>, step_offset: u32, in_loop: bool) {
        let wave = self.c.waves[&id];
        if self.raster_error.is_some() || self.options.omit_wave == Some(wave) || self.options.omit_waves.contains(&wave) {
            return;
        }
        if let Some(&ti) = self.initializers.pass_trigger.get(&id) {
            if !self.trigger_due[ti] { return; }
            self.trigger_ran[ti] = true;
        }
        self.sync_frame_template(id);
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
                } else {
                    self.batch.push(wave, pass);
                }
                for &pp in &cmd.ping_pong_writes { self.tables.get_mut(&pp).expect("ping-pong table").parity ^= 1; }
            }
            Operation::Draw(draw) => {
                let scissors = self.options.scissors;
                match draw.pass(
                    self.target.expect("validated targets"), self.tables, &mut self.written, self.persistent_targets,
                    self.force_clear_targets, &self.c.fixed, &cmd.groups, step_offset, in_loop,
                    |module| scissors.and_then(|f| f(wave, module)),
                ) {
                    Ok(pass) => {
                        self.batch.push(wave, pass);
                        for &pp in &cmd.ping_pong_writes { self.tables.get_mut(&pp).expect("ping-pong table").parity ^= 1; }
                    }
                    Err(error) => self.raster_error = Some(error),
                }
            }
            Operation::Mips(_, chain) => {
                self.batch.flush();
                let stamps = self.batch.stamps().map(|s| (s.set, s.start.expect("first mip stamp")));
                self.batch.report.commands += chain.as_ref().expect("prepared mip chain").1.encode(self.batch.encoder, stamps);
                self.batch.report.timestamp_required.push(true);
                self.batch.report.stages.push(wave.to_string());
            }
            Operation::Kernel(k, schedule::Work::Ticks(f)) => {
                self.batch.flush();
                let table = &self.tables[&f.rows];
                let live = table.bytes().expect("validated state table");
                let args = self.tables[&f.args.resource].bytes().expect("validated arguments");
                let slots = self.checkpoints.len();
                let keep = self.state_decl.as_ref().filter(|s| s.table == f.rows && slots != 0).map_or(0, |_| self.clock.keep);
                let to = lockstep.map_or(self.clock.to, |(tick, ..)| tick);
                let mut started = false;
                let fixed = &self.c.fixed;
                let tables = &*self.tables;
                let checkpoints = self.checkpoints;
                let clock = self.clock;
                let uploads = &mut *self.uploads;
                let batch = &mut self.batch;
                self.history.advance(id, table.active, to, f.max_ticks, keep, slots, |tick| match tick {
                    Tick::Checkpoint(i) => batch.encoder.copy_buffer_to_buffer(live, 0, &checkpoints[i], 0, Some(live.size())),
                    Tick::Dispatch(rows, ticks, last) => {
                        // Metal may omit empty marker passes. Stamp the first and last actual dispatch.
                        let (first, last) = lockstep.map_or((true, last), |(_, first, last)| (first, last));
                        let first = first && !started;
                        let stamps = clock.timer.filter(|_| first || last)
                            .map(|set| Stamps { set, start: first.then_some(0), end: last.then_some(1) });
                        started = true;
                        let work = [(rows.end - rows.start).div_ceil(f.workgroup), 1, 1];
                        upload(uploads, batch.encoder, &arguments(clock.id, &rows, ticks), args, 0);
                        batch.report.commands += cmd.dispatch_step(fixed, tables, k, Work::Direct(work), 0).record(batch.encoder, stamps);
                    }
                });
            }
        }
    }

    fn walk_order(&mut self, item: &Order, step_offset: u32, in_loop: bool) {
        match item {
            Order::Run(id) => self.record_pass(*id, None, step_offset, in_loop),
            Order::Repeat { pass, wave, count, step_base_offset, children } => {
                if self.raster_error.is_some() || self.options.omit_wave == Some(*wave) || self.options.omit_waves.contains(wave) {
                    return;
                }
                if let Some(&ti) = self.initializers.pass_trigger.get(pass) {
                    if !self.trigger_due[ti] { return; }
                    self.trigger_ran[ti] = true;
                }
                let no_omitted_child = children.iter().all(|ch| match ch {
                    Order::Run(cid) => {
                        let cw = self.c.waves[cid];
                        self.options.omit_wave != Some(cw) && !self.options.omit_waves.contains(&cw)
                    }
                    Order::Repeat { .. } | Order::Lockstep(_) => false,
                });
                if no_omitted_child && let Some(cached) = self.c.loop_seqs.get(pass) {
                    if let Some(Order::Run(first_id)) = children.first() {
                        self.sync_frame_template(*first_id);
                    }
                    let mut initial_parity = 0u64;
                    for (bit, tid) in cached.seq.ping_pong_tables.iter().enumerate() {
                        initial_parity |= (u64::from(self.tables[tid].parity) & 1) << bit;
                    }
                    let run = LoopRun {
                        seq: Arc::clone(&cached.seq),
                        iters: *count,
                        step_base_offset: *step_base_offset,
                        initial_parity,
                    };
                    let final_parity = run.final_parity();
                    for (bit, tid) in cached.seq.ping_pong_tables.iter().enumerate() {
                        self.tables.get_mut(tid).expect("ping-pong table").parity = ((final_parity >> bit) & 1) as u8;
                    }
                    self.batch.push(*wave, Pass::ComputeLoop(run));
                    return;
                }
                for iter in 0..*count {
                    let dyn_off = *step_base_offset + iter * STEP_UNIFORM_STRIDE;
                    for child in children {
                        self.walk_order(child, dyn_off, true);
                    }
                }
            }
            Order::Lockstep(ids) => {
                for &id in ids { self.record_pass(id, None, step_offset, in_loop); }
            }
        }
    }
}

impl Instance {
    pub fn prepare(&mut self, d: &wgpu::Device, target: Option<&attachments::Target<'_>>, to: u32) -> Result<()> {
        if let Some(t) = target && self.viewport == [0, 0] {
            self.viewport = [t.color.texture().width(), t.color.texture().height()];
        }
        let (c, tables) = (&mut self.compute, &self.tables);
        let mut recipes = Vec::new();
        for cmd in c.passes.values() {
            if let Operation::Draw(draw) = &cmd.op {
                let target = target.ok_or(RunnerError::Unsupported("render attachments are required"))?;
                draw.misses(target, |id| tables.get(&id)?.attachment(), &mut recipes)?;
            }
        }
        recipes.retain(|(recipe, _)| !c.rasters.iter().any(|(r, _)| r == recipe));
        let (device, cache, clock) = (d.clone(), c.cache.clone(), c.clock);
        for (recipe, pipe, ms) in create_all(recipes, move |(recipe, shader)| {
            let (pipe, ms) = timed(clock, || recipe.create(&device, &shader, cache.as_ref()));
            (recipe, pipe, ms)
        })? {
            c.creates.render.push((recipe.name(), ms));
            c.rasters.push((recipe, pipe));
        }
        let limit = d.limits().max_compute_workgroups_per_dimension;
        for (&id, cmd) in &mut c.passes {
            for group in &mut cmd.groups { group.resolve(d, tables, self.resource_epoch)?; }
            match &mut cmd.op {
                Operation::Kernel(_, schedule::Work::Dispatch(extent)) => {
                    resolve_work(d, tables, &self.execution, self.viewport, id, extent)?;
                }
                Operation::Kernel(_, schedule::Work::Ticks(f)) => check_fused(f, id, tables, to, &mut self.history, limit)?,
                Operation::Draw(draw) => draw.prepare(d, target.expect("validated render target"),
                    &c.fixed, &cmd.groups, tables, self.resource_epoch, &c.rasters)?,
                Operation::Mips(id, chain) => {
                    let table = &tables[id];
                    if chain.as_ref().is_none_or(|(epoch, _)| *epoch != table.epoch) {
                        let texture = table.resource.texture().ok_or(RunnerError::UnknownResource)?;
                        let dim = match self.initializers.dimensions.get(id) {
                            Some(&dim) => dim,
                            None => mips::portable(&texture)?,
                        };
                        *chain = Some((table.epoch, c.mip_pipelines.prepare(d, &texture, dim, c.cache.as_ref(), c.clock, &mut c.creates.compute)?));
                    }
                }
            }
        }
        prepare_loop_seqs(
            d, &self.compute.order, &self.compute.passes, &self.compute.fixed, &self.compute.templates,
            &self.initializers, &self.execution, &self.tables, self.resource_epoch, self.viewport,
            &mut self.compute.loop_seqs,
        )?;
        Ok(())
    }

    /// On `Err` the encoder holds the passes recorded before the failure; the caller must drop it, not submit it.
    pub fn record_frame(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, clock: Clock<'_>,
        target: Option<&attachments::Target<'_>>, options: FrameOptions<'_>) -> Result<FrameRecord> {
        let result = self.record_uploaded_frame(d, enc, clock, target, options);
        // Encoder-owned copies preserve per-pass data even across deferred submissions.
        self.uploads.finish_and_recall_on_submit(enc);
        result
    }

    fn reset_cut_targets(&mut self, d: &wgpu::Device) -> Result<()> {
        let cut_tables: Vec<TableId> = self.execution.view_targets.iter()
            .filter(|vt| vt.reset_on_cut)
            .map(|vt| vt.table)
            .collect();
        if cut_tables.is_empty() { return Ok(()); }
        let next_epoch = interop::next_epoch(self.resource_epoch)?;
        let mut changed = false;
        for tid in cut_tables {
            if let Some(t) = self.tables.get_mut(&tid) {
                match &t.resource {
                    Resource::Attachment(_, desc) => {
                        t.resource = storage::recreate_attachment(d, *desc, false)?;
                        t.epoch = next_epoch;
                        t.content_epoch = t.content_epoch.saturating_add(1);
                        changed = true;
                    }
                    Resource::PingPongAttachment(_, desc) => {
                        t.resource = storage::recreate_attachment(d, *desc, true)?;
                        t.parity = 0;
                        t.epoch = next_epoch;
                        t.content_epoch = t.content_epoch.saturating_add(1);
                        changed = true;
                    }
                    Resource::Texture(interop::TextureBinding::Bound(contract, _)) => {
                        let c = *contract;
                        let tex = Arc::new(d.create_texture(&wgpu::TextureDescriptor {
                            label: None, size: c.0.size, mip_level_count: c.0.mips,
                            sample_count: c.0.samples, dimension: c.0.dim, format: c.0.format,
                            usage: c.1, view_formats: &[],
                        }));
                        t.resource = Resource::Texture(interop::TextureBinding::Bound(c, tex));
                        t.epoch = next_epoch;
                        t.content_epoch = t.content_epoch.saturating_add(1);
                        changed = true;
                    }
                    Resource::Buffer(_) | Resource::PingPongBuffer(_) | Resource::SlabBuffer { .. }
                    | Resource::Texture(interop::TextureBinding::Vacant | interop::TextureBinding::Declared(_))
                    | Resource::Sampler(_) | Resource::AccelerationStructure(_)
                    | Resource::VacantAccelerationStructure | Resource::HostAttachment => {}
                }
            }
        }
        if changed { self.resource_epoch = next_epoch; }
        Ok(())
    }

    fn record_uploaded_frame(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, clock: Clock<'_>,
        target: Option<&attachments::Target<'_>>, options: FrameOptions<'_>) -> Result<FrameRecord> {
        if options.timestamps.is_some_and(|set| !matches!(set.ty(), wgpu::QueryType::Timestamp) || options.timestamp_start >= set.count()) {
            return Err(RunnerError::AbiMismatch);
        }
        if options.camera_cut {
            self.reset_cut_targets(d)?;
        }
        self.prepare(d, target, clock.to)?;
        let params_upload = self.compute.params.take_upload().map(|s| s.to_vec());
        let params_dirty = params_upload.is_some();
        let frame_flags = self.pending_flags
            | if options.camera_cut { CAM_FLAG_CUT } else { 0 }
            | if params_dirty { PARAMS_DIRTY } else { 0 };
        let (camera_bytes, camera_dirty) = detect_camera_change(
            &self.compute.templates, options.uniform, self.last_camera_bytes.as_ref(),
            options.camera_cut || (frame_flags & FIRST_FRAME) != 0,
        );
        let persistent_targets: BTreeSet<TableId> = self.execution.view_targets.iter()
            .filter(|vt| vt.persistent).map(|vt| vt.table).collect();
        let force_clear_targets: BTreeSet<TableId> = self.execution.view_targets.iter()
            .filter(|vt| vt.persistent && ((frame_flags & (FIRST_FRAME | VIEWPORT_RESIZED)) != 0 || (vt.reset_on_cut && (frame_flags & CAM_FLAG_CUT) != 0)))
            .map(|vt| vt.table).collect();

        clock.validate(&self.compute.order, |id| self.compute.fused(id).is_some_and(|f| self.tables[&f.rows].active > 0))?;
        let inputs = self.compute.input.advance((clock.time / f64::from(clock.dt)).round() as u64)?;
        let event_buffer = self.compute.outbox.map(|id| self.tables[&id].bytes().cloned()).transpose()?;
        if let Some(buffer) = &event_buffer {
            let outbox = match &mut self.outbox {
                Some(old) => old,
                slot @ None => slot.insert(events::Outbox::new(d, buffer.size())?),
            };
            outbox.prepare()?;
            outbox.begin(&mut self.uploads, enc, buffer)?;
        }
        if let Some(data) = &params_upload { upload(&mut self.uploads, enc, data, &self.compute.param_buffer, 0); }
        if let Some(data) = inputs { upload(&mut self.uploads, enc, data, &self.compute.input_buffer, 0); }
        for id in &self.decl.resources.resets {
            let t = self.tables.get(id).ok_or(RunnerError::UnknownResource)?;
            if t.decl.initial.is_empty() { enc.clear_buffer(t.bytes_slot(usize::from(t.parity))?, 0, None); }
            else { upload(&mut self.uploads, enc, &t.decl.initial, t.bytes_slot(usize::from(t.parity))?, 0); }
        }
        if matches!(self.compute.templates, Templates::Clock) {
            upload(&mut self.uploads, enc, [(clock.time as f32).to_le_bytes(), clock.dt.to_le_bytes()].as_flattened(), &self.compute.frame, 0);
        }

        let params_f32: Vec<f32> = self.compute.params.bytes().as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect();
        let trigger_due: Vec<bool> = self.initializers.triggers.iter()
            .map(|g| g.state.is_due(&params_f32, &self.tables, frame_flags, camera_dirty, self.frame_idx))
            .collect();
        // The first due tick of each lockstep group: every pass in it advances to each tick in turn.
        let froms: Vec<u32> = self.compute.order.iter().map(|item| match item {
            Order::Lockstep(ids) => ids.iter().filter_map(|&id| self.compute.fused(id).map(|f|
                self.history.seek(id, self.tables[&f.rows].active).iter().copied().min().unwrap_or(clock.to))).min().unwrap_or(clock.to),
            Order::Run(_) | Order::Repeat { .. } => clock.to,
        }).collect();

        let (report, trigger_ran) = {
            let mut walk = FrameWalk {
                d,
                c: &self.compute,
                execution: &self.execution,
                viewport: self.viewport,
                initializers: &self.initializers,
                checkpoints: &self.checkpoints,
                state_decl: &self.decl.state,
                target,
                persistent_targets: &persistent_targets,
                force_clear_targets: &force_clear_targets,
                trigger_due: &trigger_due,
                options: &options,
                clock,
                frame_flags,
                tables: &mut self.tables,
                history: &mut self.history,
                uploads: &mut self.uploads,
                batch: Batch {
                    encoder: enc,
                    timer: options.timestamps,
                    timestamp_start: options.timestamp_start,
                    pending: None,
                    stamp_error: false,
                    report: FrameRecord::default(),
                },
                written: BTreeSet::new(),
                template: None,
                trigger_ran: vec![false; self.initializers.triggers.len()],
                raster_error: None,
            };
            for (item, &from) in self.compute.order.iter().zip(&froms) {
                match item {
                    Order::Lockstep(ids) => {
                        // Nothing due still records one zero-tick dispatch per pass, as a single pass does: it writes
                        // the state and evaluates the checks at the current tick.
                        let ticks = if from < clock.to { from + 1..=clock.to } else { clock.to..=clock.to };
                        let (first, last) = (*ticks.start(), *ticks.end());
                        for tick in ticks {
                            for (n, &id) in ids.iter().enumerate() {
                                walk.record_pass(id, Some((tick, tick == first && n == 0, tick == last && n + 1 == ids.len())), 0, false);
                            }
                        }
                    }
                    Order::Run(_) | Order::Repeat { .. } => walk.walk_order(item, 0, false),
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
        self.pending_flags = 0;
        self.frame_idx = self.frame_idx.saturating_add(1);
        Ok(report)
    }

    pub fn record_initializers(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder,
        timer: Option<&wgpu::QuerySet>, loading: bool) -> Result<FrameRecord> {
        let c = &self.compute;
        let params: Vec<_> = c.params.bytes().as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect();
        let mut report = FrameRecord::default();
        for init in self.initializers.triggers.iter_mut().filter(|g| {
            if loading {
                g.load_bake_eligible && matches!(g.state, initialize::TriggerState::Load { done: false })
            } else {
                !g.load_bake_eligible && g.name.is_some() && g.state.is_due(&params, &self.tables, 0, false, self.frame_idx)
            }
        }) {
            let label = init.name.as_deref().unwrap_or("init");
            for (i, id) in init.passes.iter().enumerate() {
                let cmd = &c.passes[id];
                let start = report.stages.len() as u32 * 2;
                let stamp = timer.map(|set| Stamps { set, start: Some(start), end: Some(start + 1) });
                report.commands += match &cmd.op {
                    Operation::Kernel(k, schedule::Work::Dispatch(extent)) => {
                        let work = resolve_work(d, &self.tables, &self.execution, self.viewport, *id, extent)?;
                        let pass = cmd.dispatch_step(&c.fixed, &self.tables, k, work, 0);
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
    let mut iter = ids.iter().map(|id| variants.get(id).unwrap_or(main));
    let Some(first) = iter.next() else { return true; };
    iter.all(|t| t == first)
}

#[allow(clippy::too_many_arguments)]
fn prepare_loop_seqs(
    d: &wgpu::Device,
    order: &[Order],
    passes: &BTreeMap<PassId, Command>,
    fixed: &wgpu::BindGroup,
    templates: &Templates,
    initializers: &initialize::Initializers,
    exec: &execution::Execution,
    tables: &Tables,
    epoch: u64,
    viewport: [u32; 2],
    seqs: &mut BTreeMap<PassId, CachedLoopSeq>,
) -> Result<()> {
    for item in order {
        let Order::Repeat { pass, children, .. } = item else { continue; };
        let child_ids: Option<Vec<PassId>> = children.iter().map(|ch| match ch {
            Order::Run(cid) => {
                let cmd = passes.get(cid)?;
                if !matches!(cmd.op, Operation::Kernel(_, schedule::Work::Dispatch(_)))
                    || initializers.pass_trigger.contains_key(cid)
                    || initializers.packed.contains_key(cid)
                {
                    return None;
                }
                Some(*cid)
            }
            Order::Repeat { .. } | Order::Lockstep(_) => None,
        }).collect();
        let Some(child_ids) = child_ids else { continue; };
        if !same_template(templates, &child_ids) { continue; }
        let active_counts: Vec<(TableId, u32)> = child_ids.iter().filter_map(|cid| {
            if let Operation::Kernel(_, schedule::Work::Dispatch(DispatchExtent::FromRowCount { table, .. })) = &passes[cid].op {
                Some((*table, tables[table].active))
            } else {
                None
            }
        }).collect();
        if seqs.get(pass).is_some_and(|c| c.epoch == epoch && c.viewport == viewport && c.active_counts == active_counts) {
            continue;
        }
        let mut pp_set = BTreeSet::new();
        for &cid in &child_ids {
            let cmd = &passes[&cid];
            for g in &cmd.groups { pp_set.extend(g.ping_pong.iter().copied()); }
            pp_set.extend(cmd.ping_pong_writes.iter().copied());
        }
        if pp_set.len() > 64 { continue; }
        let ping_pong_tables: Vec<TableId> = pp_set.into_iter().collect();
        let mut steps = Vec::with_capacity(child_ids.len());
        for &cid in &child_ids {
            let cmd = &passes[&cid];
            let Operation::Kernel(pipe, schedule::Work::Dispatch(extent)) = &cmd.op else { unreachable!(); };
            let work = resolve_work(d, tables, exec, viewport, cid, extent)?;
            let mut write_mask = 0u64;
            for tid in &cmd.ping_pong_writes {
                if let Some(pos) = ping_pong_tables.iter().position(|t| t == tid) {
                    write_mask |= 1u64 << pos;
                }
            }
            let groups = cmd.groups.iter().map(|g| {
                let parity_bits = g.ping_pong.iter()
                    .map(|tid| ping_pong_tables.iter().position(|t| t == tid).expect("loop ping-pong table") as u8)
                    .collect();
                LoopGroup { variants: g.variants().to_vec(), parity_bits }
            }).collect();
            steps.push(LoopStep { pipeline: pipe.clone(), groups, write_mask, work });
        }
        seqs.insert(*pass, CachedLoopSeq {
            epoch,
            viewport,
            active_counts,
            seq: Arc::new(LoopSeq { fixed: fixed.clone(), steps, ping_pong_tables }),
        });
    }
    Ok(())
}

fn stamp_frame_flags(bytes: &mut [u8], flags: u32) {
    if bytes.len() >= 180 {
        let cur = u32::from_le_bytes(bytes[176..180].try_into().unwrap());
        bytes[176..180].copy_from_slice(&(cur | flags).to_le_bytes());
    }
}

fn detect_camera_change(
    templates: &Templates,
    uniform: Option<&dyn Fn(TableId) -> Vec<u8>>,
    last: Option<&[u8; 140]>,
    forced: bool,
) -> (Option<[u8; 140]>, bool) {
    let Templates::Tables { main, bytes, .. } = templates else {
        return (None, forced);
    };
    let sample = uniform.map_or_else(|| bytes[main].to_vec(), |f| f(*main));
    if sample.len() < 140 { return (None, forced); }
    let cur: [u8; 140] = sample[..140].try_into().unwrap();
    let changed = forced || last.is_none_or(|prev| prev != &cur);
    (Some(cur), changed)
}

fn resolve_work(
    d: &wgpu::Device,
    tables: &Tables,
    exec: &execution::Execution,
    viewport: [u32; 2],
    pass: PassId,
    extent: &DispatchExtent,
) -> Result<Work> {
    let limit = d.limits().max_compute_workgroups_per_dimension;
    if let Some(dyn_disp) = exec.dynamic_dispatch(pass) {
        let groups = match *dyn_disp {
            DynamicDispatch::Pixels { .. } if viewport[0] > 0 && viewport[1] > 0 => {
                Some(dyn_disp.groups_for_extent([viewport[0], viewport[1], 1]))
            }
            DynamicDispatch::Pixels { .. } => None,
            DynamicDispatch::Target { table, .. } => {
                tables.get(&table).and_then(|t| t.resource.extent()).map(|ext| dyn_disp.groups_for_extent(ext))
            }
        };
        if let Some(groups) = groups {
            if groups.into_iter().any(|n| n > limit) { return Err(RunnerError::Capacity); }
            return Ok(Work::Direct(groups));
        }
    }
    Work::resolve(extent, limit, |id| tables[&id].active, |id| tables[&id].bytes_slot(usize::from(tables[&id].parity)))
}

/// Stage bytes in the encoder so two recorded frames may share the queue without overwriting each other.
pub(crate) fn upload(belt: &mut wgpu::util::StagingBelt, enc: &mut wgpu::CommandEncoder, bytes: &[u8], dst: &wgpu::Buffer, offset: u64) {
    if let Some(size) = wgpu::BufferSize::new(bytes.len() as u64) {
        belt.write_buffer(enc, dst, offset, size).copy_from_slice(bytes);
    }
}
