use super::*;
use bindings::slot;
use command::{Dispatch, Pass, RasterRecipe, Stamps, Work, compute_pipeline as pipeline, timed};
use frame::{Clock, FrameOptions, FrameRecord, PipelineCreates, check_fused};
use loft_std::{frame::Templates, inputs, params, stepping::{Fused, Tick, arguments}};
use schedule::Order;
use std::{collections::{BTreeSet, HashMap}, time::Duration};
use wgpu::util::DeviceExt;

type Tables = BTreeMap<TableId, Table>;
pub(super) struct Group {
    pub slots: Vec<(wgpu::BindGroupLayoutEntry, TableId)>,
    ranges: BTreeMap<u32, (u64, u64)>,
    layout: wgpu::BindGroupLayout,
    cached: Option<(u64, wgpu::BindGroup)>,
}
impl Group {
    pub fn bound(&self) -> &wgpu::BindGroup { &self.cached.as_ref().expect("prepared group").1 }
    fn range(&self, slot: u32, logical: u64) -> (u64, u64) { self.ranges.get(&slot).copied().unwrap_or((0, logical)) }
    fn resolve(&mut self, d: &wgpu::Device, tables: &Tables, epoch: u64) -> Result<()> {
        if interop::stale(self.cached.as_ref().map(|(e, _)| *e), self.slots.iter().map(|(_, id)| tables[id].epoch)) {
            let limits = d.limits();
            let handles = self.slots.iter().map(|(e, id)| {
                let t = &tables[id];
                let logical = interop::logical_size(&t.decl);
                // A runtime array must see the declared bytes, even when the host allocation has padding.
                t.resource.bind(e, logical, self.range(e.binding, logical), &limits)
            }).collect::<Result<Vec<_>>>()?;
            let entries: Vec<_> = self.slots.iter().zip(&handles)
                .map(|((e, _), h)| wgpu::BindGroupEntry { binding: e.binding, resource: h.binding() }).collect();
            self.cached = Some((epoch, bindings::group(d, &self.layout, &entries)));
        }
        Ok(())
    }
}

pub(super) fn bound_groups<'a>(fixed: &'a wgpu::BindGroup, groups: &'a [Group]) -> impl Iterator<Item = &'a wgpu::BindGroup> {
    std::iter::once(fixed).chain(groups.iter().map(Group::bound))
}

#[allow(clippy::large_enum_variant)]
enum Operation {
    Kernel(wgpu::ComputePipeline, schedule::Work),
    Draw(embed::Render),
    Mips(TableId, Option<(u64, mips::Mips)>),
}
struct Command { groups: Vec<Group>, op: Operation }
impl Command {
    fn dispatch(&self, fixed: &wgpu::BindGroup, pipeline: &wgpu::ComputePipeline, work: Work) -> Pass {
        Pass::Compute(vec![Dispatch {
            pipeline: pipeline.clone(), groups: bound_groups(fixed, &self.groups).cloned().collect(), work,
        }])
    }
}
pub(super) struct ComputeCache {
    fixed: wgpu::BindGroup,
    frame: wgpu::Buffer,
    input_buffer: wgpu::Buffer,
    param_buffer: wgpu::Buffer,
    pub params: params::Params,
    pub input: inputs::Inputs,
    pub outbox: Option<TableId>,
    mip_pipelines: mips::Pipelines,
    pub creates: PipelineCreates,
    cache: Option<wgpu::PipelineCache>,
    clock: Option<fn() -> Duration>,
    rasters: Vec<(RasterRecipe, wgpu::RenderPipeline)>,
    templates: Templates,
    gpu_templates: BTreeSet<TableId>,
    order: Vec<Order>,
    passes: BTreeMap<PassId, Command>,
    waves: BTreeMap<PassId, u16>,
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

impl ComputeCache {
    #[allow(clippy::too_many_arguments)]
    pub fn prepare(
        d: &wgpu::Device, b: &Bundle, exec: &execution::Execution,
        adapter: Option<&wgpu::Adapter>, cache: Option<&wgpu::PipelineCache>,
        canvas: Option<(&attachments::Target<'_>, &Tables)>, clock: Option<fn() -> Duration>,
        modules: BTreeMap<ModuleId, naga::Module>,
    ) -> Result<Self> {
        use wgpu::{BufferBindingType::{Storage, Uniform}, BufferUsages as U};
        let downlevel = adapter.map_or_else(wgpu::DownlevelFlags::all, |a| a.get_downlevel_capabilities().flags);
        let shaders = schedule::modules(&b.modules, d.features(), downlevel, modules)?;
        let (schedule, shaders) = schedule::Schedule::link(b, exec, shaders)?;
        let mut ranges: BTreeMap<_, _> = exec.ranges.iter()
            .map(|r| ((r.pass, r.group, r.slot), (r.offset, r.size))).collect();
        if ranges.len() != exec.ranges.len() { return Err(RunnerError::AbiMismatch); }
        let limits = d.limits();
        let usages: BTreeMap<_, _> = b.tables.iter()
            .map(|t| (t.id, (interop::logical_size(t), interop::buffer_usage(b, t.id)))).collect();
        for (&id, pass) in &schedule.passes {
            let slots = match pass {
                schedule::Pass::Kernel { slots, .. } | schedule::Pass::Draw(_, slots) => slots,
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
            b.passes.iter().flat_map(|p| &p.bindings).any(|binding| binding.resource == *t && binding.access == loft_ir::BindAccess::ReadWriteStorage)
        }).collect();
        let sources = shader_sources(d, &b.modules, shaders)?;
        let device = d.clone();
        let modules: BTreeMap<_, _> = create_all(sources, move |(id, source)| {
            (id, device.create_shader_module(wgpu::ShaderModuleDescriptor { label: None, source }))
        })?.into_iter().collect();
        let storage = Storage { read_only: true };
        let vis = wgpu::ShaderStages::COMPUTE | wgpu::ShaderStages::VERTEX_FRAGMENT;
        let entries: Vec<_> = [Uniform, storage, storage].into_iter().enumerate()
            .map(|(i, ty)| wgpu::BindGroupLayoutEntry { visibility: vis, ..slot(i as u32, ty) }).collect();
        let layout = bindings::layout(d, &entries);
        let frame = storage::buffer(d, None, 256, U::UNIFORM | U::COPY_DST);
        let limit = limits.max_storage_buffer_binding_size;
        let input = inputs::Inputs::new(&b.resources.inputs, limit)?;
        let input_buffer = storage::buffer(d, None, input.size().max(4), U::STORAGE | U::COPY_DST);
        let params = params::Params::new(&b.params, limit)?;
        let param_buffer = d.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: None, usage: U::STORAGE | U::COPY_DST, contents: params.bytes(),
        });
        let fixed = bindings::group_resources(d, &layout, &[
            frame.as_entire_binding(), input_buffer.as_entire_binding(), param_buffer.as_entire_binding(),
        ]);
        let mut layouts = HashMap::new();
        #[allow(clippy::mutable_key_type)]
        let mut pipelines = HashMap::new();
        let mut link = |id, slots: schedule::Slots| {
            let groups: Vec<_> = slots.into_iter().enumerate().map(|(index, slots)| {
                let entries: Vec<_> = slots.iter().map(|(e, _)| *e).collect();
                let layout = layouts.entry(entries.clone()).or_insert_with(|| bindings::layout(d, &entries)).clone();
                let ranges = exec.ranges.iter().filter(|r| r.pass == id && usize::from(r.group) == index + 1)
                    .map(|r| (r.slot, (r.offset, r.size))).collect();
                Group { slots, ranges, layout, cached: None }
            }).collect();
            let bgls: Vec<_> = std::iter::once(Some(&layout)).chain(groups.iter().map(|g| Some(&g.layout))).collect();
            let key: Vec<_> = groups.iter().map(|g| g.layout.clone()).collect();
            let pl = pipelines.entry(key).or_insert_with(|| d.create_pipeline_layout(
                &wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &bgls, immediate_size: 0 })).clone();
            (groups, pl)
        };
        let (mut passes, mut linked, mut recipes, mut renders) = (BTreeMap::new(), Vec::new(), Vec::new(), Vec::new());
        #[allow(clippy::mutable_key_type)]
        let mut unique = HashMap::new();
        for (id, pass) in schedule.passes {
            match pass {
                schedule::Pass::Kernel { module, entry, work, slots } => {
                    let (groups, layout) = link(id, slots);
                    let index = *unique.entry((module, entry.clone(), layout.clone())).or_insert_with(|| {
                        recipes.push((module, entry.clone(), layout.clone()));
                        recipes.len() - 1
                    });
                    linked.push((id, groups, work, index));
                }
                schedule::Pass::Draw(spec, slots) => {
                    let (groups, layout) = link(id, slots);
                    let shaders = spec.draws.iter().map(|draw| modules[&draw.decl.module].clone()).collect();
                    let draw = embed::Render { spec, shaders, layout, cached: None, additive: exec.additive.contains(&id) };
                    if let Some((target, tables)) = canvas {
                        draw.misses(target, |id| tables.get(&id)?.attachment(), &mut renders)?;
                    }
                    passes.insert(id, Command { groups, op: Operation::Draw(draw) });
                }
                schedule::Pass::Mips(texture) => {
                    passes.insert(id, Command { groups: Vec::new(), op: Operation::Mips(texture, None) });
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
        for (id, groups, work, index) in linked {
            passes.insert(id, Command { groups, op: Operation::Kernel(kernels[index].clone(), work) });
        }
        let waves = loft_std::bundle::passes(&b.passes).map(|p| (p.id, p.wave)).collect();
        Ok(Self { waves, fixed, frame, input_buffer, param_buffer, params, input, outbox: schedule.outbox,
            mip_pipelines: Default::default(), creates, cache: cache.cloned(), clock, rasters, templates, gpu_templates, order: schedule.order, passes })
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
    pending: Option<(u16, Pass, bool)>,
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
        if let Some((wave, pass, required)) = self.pending.take() {
            let stamps = self.stamps();
            self.report.timestamp_required.push(required);
            self.report.commands += pass.record(self.encoder, stamps);
            self.report.stages.push(wave.to_string());
        }
    }
    fn push(&mut self, wave: u16, pass: Pass) {
        let required = pass.timestamp_required();
        let pass = if let Some((w, current, live)) = &mut self.pending {
            // Dispatches are ordered within a compute pass. Without a timer we
            // can share the encoder across waves, retaining the logical stages.
            // A separate Metal encoder per wave loses the device on long chains.
            if *w != wave && self.timer.is_none() && matches!((&*current, &pass), (Pass::Compute(_), Pass::Compute(_))) {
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

impl Instance {
    pub fn prepare(&mut self, d: &wgpu::Device, target: Option<&attachments::Target<'_>>, to: u32) -> Result<()> {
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
                Operation::Kernel(_, schedule::Work::Dispatch(extent)) => { resolve(d, tables, extent)?; }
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

    fn record_uploaded_frame(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder, clock: Clock<'_>,
        target: Option<&attachments::Target<'_>>, options: FrameOptions<'_>) -> Result<FrameRecord> {
        if options.timestamps.is_some_and(|set| !matches!(set.ty(), wgpu::QueryType::Timestamp) || options.timestamp_start >= set.count()) {
            return Err(RunnerError::AbiMismatch);
        }
        self.prepare(d, target, clock.to)?;
        let (c, tables) = (&mut self.compute, &self.tables);
        clock.validate(&c.order, |id| c.fused(id).is_some_and(|f| tables[&f.rows].active > 0))?;
        let inputs = c.input.advance((clock.time / f64::from(clock.dt)).round() as u64)?;
        let event_buffer = c.outbox.map(|id| tables[&id].bytes().cloned()).transpose()?;
        if let Some(buffer) = &event_buffer {
            let outbox = match &mut self.outbox {
                Some(old) => old,
                slot @ None => slot.insert(events::Outbox::new(d, buffer.size())?),
            };
            outbox.prepare()?;
            outbox.begin(&mut self.uploads, enc, buffer)?;
        }
        if let Some(data) = c.params.take_upload() { upload(&mut self.uploads, enc, data, &c.param_buffer, 0); }
        if let Some(data) = inputs { upload(&mut self.uploads, enc, data, &c.input_buffer, 0); }
        for id in &self.decl.resources.resets {
            let t = tables.get(id).ok_or(RunnerError::UnknownResource)?;
            if t.decl.initial.is_empty() { enc.clear_buffer(t.bytes()?, 0, None); }
            else { upload(&mut self.uploads, enc, &t.decl.initial, t.bytes()?, 0); }
        }
        if matches!(c.templates, Templates::Clock) {
            upload(&mut self.uploads, enc, [(clock.time as f32).to_le_bytes(), clock.dt.to_le_bytes()].as_flattened(), &c.frame, 0);
        }
        let load = self.record_initializers(d, enc, None, true)?;
        let dirty = self.record_initializers(d, enc, None, false)?;
        let (c, tables) = (&mut self.compute, &self.tables);
        let mut batch = Batch {
            encoder: enc, timer: options.timestamps, timestamp_start: options.timestamp_start, pending: None, stamp_error: false,
            report: FrameRecord { commands: load.commands + dirty.commands, ..Default::default() },
        };
        let mut written = BTreeSet::new();
        let initializers: BTreeSet<_> = self.initializers.clocks.iter().flat_map(|i| &i.passes).copied().collect();
        let mut template = None;
        // The first due tick of each lockstep group: every pass in it advances to each tick in turn.
        let froms: Vec<u32> = c.order.iter().map(|item| match item {
            Order::Lockstep(ids) => ids.iter().filter_map(|&id| c.fused(id).map(|f|
                self.history.seek(id, tables[&f.rows].active).iter().copied().min().unwrap_or(clock.to))).min().unwrap_or(clock.to),
            Order::Run(_) | Order::Repeat(..) => clock.to,
        }).collect();
        // `lockstep`: the tick this call advances to, and whether it is the group's first and last dispatch.
        let mut raster_error = None;
        let mut record = |id, lockstep: Option<(u32, bool, bool)>| {
            let wave = c.waves[&id];
            if raster_error.is_some() || initializers.contains(&id) || options.omit_wave == Some(wave) || options.omit_waves.contains(&wave) { return; }
            if let Some(bytes) = c.templates.change(id, &mut template, clock.time as f32) {
                batch.flush();
                let selected = template.expect("selected frame table");
                if c.gpu_templates.contains(&selected) {
                    let src = tables[&selected].bytes().expect("validated frame storage");
                    batch.encoder.copy_buffer_to_buffer(src, 0, &c.frame, 0, Some(c.frame.size()));
                } else { upload(&mut self.uploads, batch.encoder, &options.uniform.map_or(bytes, |f| f(selected)), &c.frame, 0); }
            }
            let cmd = &c.passes[&id];
            match &cmd.op {
                Operation::Kernel(k, schedule::Work::Dispatch(extent)) =>
                    batch.push(wave, cmd.dispatch(&c.fixed, k, resolve(d, tables, extent).expect("validated extent"))),
                Operation::Draw(draw) => match draw.pass(target.expect("validated targets"), tables, &mut written,
                    &c.fixed, &cmd.groups, |module| options.scissors.and_then(|f| f(wave, module))) {
                    Ok(pass) => batch.push(wave, pass),
                    Err(error) => raster_error = Some(error),
                },
                Operation::Mips(_, chain) => {
                    batch.flush();
                    let stamps = batch.stamps().map(|s| (s.set, s.start.expect("first mip stamp")));
                    batch.report.commands += chain.as_ref().expect("prepared mip chain").1.encode(batch.encoder, stamps);
                    batch.report.timestamp_required.push(true);
                    batch.report.stages.push(wave.to_string());
                }
                Operation::Kernel(k, schedule::Work::Ticks(f)) => {
                    batch.flush();
                    let table = &tables[&f.rows];
                    let live = table.bytes().expect("validated state table");
                    let args = tables[&f.args.resource].bytes().expect("validated arguments");
                    let slots = self.checkpoints.len();
                    let keep = self.decl.state.as_ref().filter(|s| s.table == f.rows && slots != 0).map_or(0, |_| clock.keep);
                    let to = lockstep.map_or(clock.to, |(tick, ..)| tick);
                    let mut started = false;
                    self.history.advance(id, table.active, to, f.max_ticks, keep, slots, |tick| match tick {
                        Tick::Checkpoint(i) => batch.encoder.copy_buffer_to_buffer(live, 0, &self.checkpoints[i], 0, Some(live.size())),
                        Tick::Dispatch(rows, ticks, last) => {
                            // Metal may omit empty marker passes. Stamp the first and last actual dispatch.
                            let (first, last) = lockstep.map_or((true, last), |(_, first, last)| (first, last));
                            let first = first && !started;
                            let stamps = clock.timer.filter(|_| first || last)
                                .map(|set| Stamps { set, start: first.then_some(0), end: last.then_some(1) });
                            started = true;
                            let work = [(rows.end - rows.start).div_ceil(f.workgroup), 1, 1];
                            upload(&mut self.uploads, batch.encoder, &arguments(clock.id, &rows, ticks), args, 0);
                            batch.report.commands += cmd.dispatch(&c.fixed, k, Work::Direct(work)).record(batch.encoder, stamps);
                        }
                    });
                }
            }
        };
        for (item, &from) in c.order.iter().zip(&froms) {
            match item {
                Order::Lockstep(ids) => {
                    // Nothing due still records one zero-tick dispatch per pass, as a single pass does: it writes
                    // the state and evaluates the checks at the current tick.
                    let ticks = if from < clock.to { from + 1..=clock.to } else { clock.to..=clock.to };
                    let (first, last) = (*ticks.start(), *ticks.end());
                    for tick in ticks {
                        for (n, &id) in ids.iter().enumerate() {
                            record(id, Some((tick, tick == first && n == 0, tick == last && n + 1 == ids.len())));
                        }
                    }
                }
                Order::Run(_) | Order::Repeat(..) => item.visit(&mut |id| record(id, None)),
            }
        }
        if let Some(error) = raster_error { return Err(error); }
        batch.flush();
        if batch.stamp_error { return Err(RunnerError::Capacity); }
        if let (Some(buf), Some(events)) = (event_buffer.as_ref(), &mut self.outbox) { events.end(batch.encoder, buf); }
        Ok(batch.report)
    }

    pub fn record_initializers(&mut self, d: &wgpu::Device, enc: &mut wgpu::CommandEncoder,
        timer: Option<&wgpu::QuerySet>, loading: bool) -> Result<FrameRecord> {
        let c = &self.compute;
        let params: Vec<_> = c.params.bytes().as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect();
        let mut report = FrameRecord::default();
        for init in self.initializers.clocks.iter_mut().filter(|i| i.clock.due(loading, &params)) {
            for (i, id) in init.passes.iter().enumerate() {
                let cmd = &c.passes[id];
                let start = report.stages.len() as u32 * 2;
                let stamp = timer.map(|set| Stamps { set, start: Some(start), end: Some(start + 1) });
                report.commands += match &cmd.op {
                    Operation::Kernel(k, schedule::Work::Dispatch(extent)) => {
                        let pass = cmd.dispatch(&c.fixed, k, resolve(d, &self.tables, extent)?);
                        mips::record(self.initializers.packed.get(id), &pass, enc, stamp)
                    }
                    Operation::Mips(_, chain) => chain.as_ref().expect("prepared mip chain").1.encode(enc, timer.map(|set| (set, start))),
                    Operation::Draw(_) | Operation::Kernel(_, schedule::Work::Ticks(_)) => return Err(RunnerError::AbiMismatch),
                };
                report.timestamp_required.push(true);
                report.stages.push(format!("{} {}", init.name, if i == 0 { "base" } else { "mips" }));
            }
            init.clock.complete(&params);
        }
        Ok(report)
    }
}

fn resolve(d: &wgpu::Device, tables: &Tables, extent: &DispatchExtent) -> Result<Work> {
    Work::resolve(extent, d.limits().max_compute_workgroups_per_dimension, |id| tables[&id].active, |id| tables[&id].bytes())
}

/// Stage bytes in the encoder so two recorded frames may share the queue without overwriting each other.
fn upload(belt: &mut wgpu::util::StagingBelt, enc: &mut wgpu::CommandEncoder, bytes: &[u8], dst: &wgpu::Buffer, offset: u64) {
    if let Some(size) = wgpu::BufferSize::new(bytes.len() as u64) {
        belt.write_buffer(enc, dst, offset, size).copy_from_slice(bytes);
    }
}
