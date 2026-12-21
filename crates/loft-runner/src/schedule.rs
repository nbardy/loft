//! Resolve and validate bundle declarations before creating pipelines.
use crate::{attachments::Attachments, bindings::{self, merge_bindings, slot}, Result, RunnerError};
use loft_ir::{*, execution::{self, Execution, RasterState, STEP_UNIFORM_BINDING, STEP_UNIFORM_STRIDE, SelectedVariant, StepUniform, VariantPolicy, subgroup_size_satisfied}};
use loft_std::{bundle::{children, distinct_passes, retain_passes}, stepping::Fused};
use naga::ShaderStage;
use std::collections::{BTreeMap, BTreeSet};
use wgpu::{BindGroupLayoutEntry as Entry, BufferBindingType::Storage, ShaderStages as S};

pub type Slots = Vec<Vec<(Entry, TableId)>>;
pub enum Work { Dispatch(DispatchExtent), Ticks(Fused) }
pub struct Draw {
    pub decl: IndirectDraw, pub index: Option<(TableId, wgpu::IndexFormat)>,
    pub vertex_layout: Option<(u64, Vec<wgpu::VertexAttribute>)>, pub state: Option<RasterState>,
}
pub struct Raster { pub draws: Vec<Draw>, pub targets: Attachments, pub cull_front: bool, pub immediate_size: u32 }
pub enum Pass {
    Kernel { module: ModuleId, entry: String, slots: Slots, work: Work, immediate_size: u32 },
    Draw(Raster, Slots, bool),
    Mips(TableId),
}

pub enum Order {
    Run(PassId),
    Repeat { pass: PassId, wave: u16, count: u32, step_base_offset: u32, children: Vec<Order> },
    /// Tick passes advanced together: for each due tick, each pass in order advances to that tick (DESIGN §5.3).
    Lockstep(Vec<PassId>),
}
impl Order {
    pub fn visit(&self, f: &mut impl FnMut(PassId)) {
        match self {
            Self::Run(id) => f(*id),
            Self::Repeat { count, children, .. } => for _ in 0..*count { for child in children { child.visit(f); } },
            Self::Lockstep(ids) => ids.iter().copied().for_each(f),
        }
    }
}

pub struct Schedule { pub passes: BTreeMap<PassId, Pass>, pub order: Vec<Order>, pub outbox: Option<TableId>, pub step_ring_bytes: Vec<u8> }

pub fn device_gpu_features(device: &wgpu::Device) -> GpuFeatures { wgpu_features_to_gpu_features(device.features()) }

pub fn supports_inside_pass_timestamps(device: &wgpu::Device) -> bool {
    device.features().contains(wgpu::Features::TIMESTAMP_QUERY | wgpu::Features::TIMESTAMP_QUERY_INSIDE_PASSES)
}

pub fn wgpu_features_to_gpu_features(has: wgpu::Features) -> GpuFeatures {
    use wgpu::Features as W;
    let mut f = GpuFeatures::INT_ATOMICS | GpuFeatures::PACKED_INT8_DOT;
    for (g, w) in [
        (GpuFeatures::TIMESTAMPS, W::TIMESTAMP_QUERY), (GpuFeatures::PIPELINE_CACHE, W::PIPELINE_CACHE),
        (GpuFeatures::SUBGROUPS, W::SUBGROUP), (GpuFeatures::F16, W::SHADER_F16),
        (GpuFeatures::MULTI_DRAW_INDIRECT, W::MULTI_DRAW_INDIRECT_COUNT), (GpuFeatures::BINDLESS_TEXTURES, W::TEXTURE_BINDING_ARRAY),
        (GpuFeatures::RAY_QUERY, W::EXPERIMENTAL_RAY_QUERY), (GpuFeatures::COOP_MATRIX, W::EXPERIMENTAL_COOPERATIVE_MATRIX),
        (GpuFeatures::FLOAT32_ATOMICS, W::SHADER_FLOAT32_ATOMIC),
    ] { f.set(g, has.contains(w)); }
    f
}

/// Resolve `VariantGroup`s and prune inactive passes/modules BEFORE calling `schedule::modules(...)`.
pub(crate) fn resolve_and_prune(
    decl: &mut Bundle, exec: &mut Execution, features: GpuFeatures, limits: &wgpu::Limits,
    subgroup_range: [u32; 2], policy: VariantPolicy, supplied: &mut BTreeMap<ModuleId, naga::Module>,
) -> Result<(Vec<SelectedVariant>, BTreeSet<PassId>)> {
    let (wg, sb) = (limits.max_compute_workgroup_storage_size, limits.max_storage_buffer_binding_size);
    let (selected, inactive_vec) = exec.resolve_variants_where(features, wg, sb, policy, |choice| {
        let mut ids: BTreeSet<PassId> = choice.passes.iter().copied().collect();
        expand_inactive(&decl.passes, &mut ids, false);
        let mut mods = BTreeSet::new();
        for p in loft_std::bundle::passes(&decl.passes).filter(|p| ids.contains(&p.id)) { collect_pass_modules(&p.run, &mut mods); }
        mods.into_iter().all(|mid| exec.module_caps(mid).is_none_or(|c| subgroup_size_satisfied(c.subgroup_size_range, subgroup_range)))
    }).ok_or(RunnerError::Unsupported("no compatible variant tier for device capabilities and policy"))?;
    let mut inactive: BTreeSet<PassId> = inactive_vec.into_iter().collect();
    if !inactive.is_empty() {
        expand_inactive(&decl.passes, &mut inactive, false);
        retain_passes(&mut decl.passes, &|id| !inactive.contains(&id));
        decl.resources.cull_front.retain(|p| !inactive.contains(p));
        if let Some(frame) = &mut decl.resources.frame { frame.variants.retain(|(p, _)| !inactive.contains(p)); }
        exec.raster.retain(|r| !inactive.contains(&r.pass));
        exec.ranges.retain(|r| !inactive.contains(&r.pass));
        exec.additive.retain(|p| !inactive.contains(p));
        exec.dynamic_dispatches.retain(|d| !inactive.contains(&d.pass()));
        exec.determinism.retain(|d| !inactive.contains(&d.pass));
        for s in &mut exec.triggers { s.passes.retain(|p| !inactive.contains(p)); }
        exec.triggers.retain(|s| !s.passes.is_empty());
        for i in &mut exec.initializers { i.passes.retain(|p| !inactive.contains(p)); }
        exec.initializers.retain(|i| !i.passes.is_empty());
        let active_modules = referenced_modules(&decl.passes, &inactive);
        decl.modules.retain(|m| active_modules.contains(&m.id));
        supplied.retain(|id, _| active_modules.contains(id));
        exec.module_caps.retain(|c| active_modules.contains(&c.module));
    }
    if decl.modules.iter().any(|b| exec.module_caps(b.id).is_some_and(|c| !c.satisfied_by_device(features, wg, sb, subgroup_range))) {
        return Err(RunnerError::Unsupported("shader module exceeds device capabilities"));
    }
    Ok((selected, inactive))
}

fn expand_inactive(passes: &[PassDecl], inactive: &mut BTreeSet<PassId>, ancestor_inactive: bool) {
    for p in passes {
        let dead = ancestor_inactive || inactive.contains(&p.id);
        if dead { inactive.insert(p.id); }
        expand_inactive(children(&p.run), inactive, dead);
    }
}

fn collect_pass_modules(run: &PassRun, out: &mut BTreeSet<ModuleId>) {
    match run {
        PassRun::Compute { module, .. } | PassRun::ComputeFusedTicks { module, .. } | PassRun::ComputeNonDetTicks { module, .. } => { out.insert(*module); }
        PassRun::RenderBundle { draws, .. } => out.extend(draws.iter().map(|d| d.module)),
        PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
    }
}

fn referenced_modules(passes: &[PassDecl], inactive: &BTreeSet<PassId>) -> BTreeSet<ModuleId> {
    let mut out = BTreeSet::new();
    for pass in loft_std::bundle::passes(passes).filter(|p| !inactive.contains(&p.id)) { collect_pass_modules(&pass.run, &mut out); }
    out
}

pub(crate) struct Shader { pub(crate) ir: naga::Module, info: naga::valid::ModuleInfo }
struct Linker<'a> {
    tables: BTreeMap<TableId, &'a TableDecl>, layouts: &'a [StructLayout], shaders: BTreeMap<ModuleId, Shader>,
    culling: &'a [PassId], raster: BTreeMap<PassId, RasterState>, passes: BTreeMap<PassId, Pass>,
    inactive: &'a BTreeSet<PassId>, outbox: Option<TableId>, step_ring_bytes: Vec<u8>,
}

impl Schedule {
    pub fn new(b: &Bundle, features: wgpu::Features) -> Result<Self> {
        let (exec, shaders) = (descriptor(b)?, modules(&b.modules, features, wgpu::DownlevelFlags::all(), BTreeMap::new())?);
        Self::link_with_inactive(b, &exec, shaders, &BTreeSet::new()).map(|(s, _)| s)
    }
    pub fn with_modules(b: &Bundle, features: wgpu::Features, supplied: BTreeMap<ModuleId, naga::Module>) -> Result<Self> {
        let (exec, shaders) = (descriptor(b)?, modules(&b.modules, features, wgpu::DownlevelFlags::all(), supplied)?);
        Self::link_with_inactive(b, &exec, shaders, &BTreeSet::new()).map(|(s, _)| s)
    }
    pub(crate) fn link_with_inactive(b: &Bundle, exec: &Execution, shaders: BTreeMap<ModuleId, Shader>, inactive: &BTreeSet<PassId>) -> Result<(Self, BTreeMap<ModuleId, Shader>)> {
        let raster: BTreeMap<_, _> = exec.raster.iter().map(|s| (s.pass, *s)).collect();
        if raster.len() != exec.raster.len() || !distinct_passes(&b.passes) { return Err(RunnerError::AbiMismatch); }
        let mut link = Linker {
            tables: b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR).map(|t| (t.id, t)).collect(),
            layouts: &b.struct_layouts, shaders, culling: &b.resources.cull_front, raster, passes: BTreeMap::new(),
            inactive, outbox: None, step_ring_bytes: StepUniform::for_step(0, 1).to_slot_bytes().to_vec(),
        };
        let order = b.passes.iter().filter(|p| !inactive.contains(&p.id)).map(|p| link.pass(p)).collect::<Result<_>>()?;
        if !link.raster.is_empty() { return Err(RunnerError::AbiMismatch); }
        Ok((Self { passes: link.passes, order, outbox: link.outbox, step_ring_bytes: link.step_ring_bytes }, link.shaders))
    }
}

pub(crate) fn modules(blobs: &[ModuleBlob], features: wgpu::Features, downlevel: wgpu::DownlevelFlags, mut supplied: BTreeMap<ModuleId, naga::Module>) -> Result<BTreeMap<ModuleId, Shader>> {
    let (capabilities, mut validator, mut shaders) = (wgpu_naga_bridge::features_to_naga_capabilities(features, downlevel), bindings::validator(features, downlevel), BTreeMap::new());
    for blob in blobs {
        let std::collections::btree_map::Entry::Vacant(slot) = shaders.entry(blob.id) else { return Err(RunnerError::AbiMismatch); };
        let (ir, source) = match blob.target {
            ShaderTarget::Wgsl => {
                let source = std::str::from_utf8(&blob.bytes).map_err(|_| RunnerError::AbiMismatch)?;
                (loft_format::wgsl::parse(source, capabilities).map_err(|e| RunnerError::InvalidShader(e.emit_to_string(source)))?, Some(source))
            }
            ShaderTarget::NagaIr => (supplied.remove(&blob.id).ok_or(RunnerError::Unsupported("Naga IR requires an in-memory module"))?, None),
            ShaderTarget::Msl | ShaderTarget::Spirv | ShaderTarget::Ptx | ShaderTarget::Wasm => return Err(RunnerError::Unsupported("shader target")),
        };
        let info = validator.validate(&ir).map_err(|e| RunnerError::InvalidShader(source.map_or_else(|| format!("module {}: {e:?}", blob.id.0), |s| e.emit_to_string(s))))?;
        slot.insert(Shader { ir, info });
    }
    if !supplied.is_empty() { return Err(RunnerError::AbiMismatch); }
    Ok(shaders)
}

pub fn descriptor(b: &Bundle) -> Result<Execution> { Execution::from_tables(&b.tables).map_err(|()| RunnerError::AbiMismatch) }

impl Linker<'_> {
    fn pass(&mut self, p: &PassDecl) -> Result<Order> {
        let mut slots = BTreeSet::new();
        if p.bindings.iter().any(|x| x.group != x.access.group() || !self.tables.contains_key(&x.resource) || !slots.insert((x.group, x.slot))) {
            return Err(RunnerError::AbiMismatch);
        }
        let pass = match &p.run {
            PassRun::Compute { module, entry, dispatch } => self.dispatch(p, *module, entry, dispatch)?,
            PassRun::ComputeFusedTicks { module, entry, .. } | PassRun::ComputeNonDetTicks { module, entry, .. } => self.ticks(p, *module, entry)?,
            PassRun::RenderBundle { draws, color_targets, depth, msaa } => self.draw(p, draws, color_targets, depth, *msaa)?,
            PassRun::PassLoop { max_iters, cond_buf, .. } => {
                if let Some((buf, offset)) = cond_buf && (!offset.is_multiple_of(4) || !self.tables.contains_key(buf)) {
                    return Err(RunnerError::AbiMismatch);
                }
                let ticks = |run: &PassRun| matches!(run, PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. });
                let active: Vec<_> = children(&p.run).iter().filter(|c| !self.inactive.contains(&c.id)).collect();
                if !active.is_empty() && active.iter().all(|c| ticks(&c.run)) {
                    return Ok(Order::Lockstep(active.iter().map(|c| { self.pass(c)?; Ok(c.id) }).collect::<Result<_>>()?));
                }
                let step_base_offset = u32::try_from(self.step_ring_bytes.len()).map_err(|_| RunnerError::Capacity)?;
                let needed = max_iters.checked_mul(STEP_UNIFORM_STRIDE).ok_or(RunnerError::Capacity)?;
                let _ = step_base_offset.checked_add(needed).ok_or(RunnerError::Capacity)?;
                if *max_iters > 0 { self.step_ring_bytes.extend_from_slice(&StepUniform::ring_bytes(*max_iters)); }
                return Ok(Order::Repeat { pass: p.id, wave: p.wave, count: *max_iters, step_base_offset, children: active.iter().map(|c| self.pass(c)).collect::<Result<_>>()? });
            }
            PassRun::GenerateMips { texture } => Pass::Mips(*texture),
        };
        self.passes.insert(p.id, pass);
        Ok(Order::Run(p.id))
    }

    fn dispatch(&mut self, p: &PassDecl, module: ModuleId, entry: &str, extent: &DispatchExtent) -> Result<Pass> {
        let valid = match extent {
            DispatchExtent::Fixed(_) => true,
            DispatchExtent::FromRowCount { table, workgroup_x } => *workgroup_x > 0 && self.tables.contains_key(table),
            DispatchExtent::Indirect { buf, offset_bytes } => offset_bytes.is_multiple_of(4) && self.tables.contains_key(buf),
        };
        if !valid { return Err(RunnerError::AbiMismatch); }
        self.kernel(p, module, entry, Work::Dispatch(extent.clone()))
    }

    fn ticks(&mut self, p: &PassDecl, module: ModuleId, entry: &str) -> Result<Pass> {
        let fused = Fused::reflect(&self.shader(module)?.ir, p)?;
        self.kernel(p, module, entry, Work::Ticks(fused))
    }

    fn shader(&self, id: ModuleId) -> Result<&Shader> { self.shaders.get(&id).ok_or(RunnerError::UnknownResource) }

    fn kernel(&mut self, p: &PassDecl, module: ModuleId, entry: &str, work: Work) -> Result<Pass> {
        let shader = self.shader(module)?;
        let (used, _) = shader.entry(ShaderStage::Compute, entry)?;
        let entries = bindings::reflect(&shader.ir, used, p)?;
        let immediate_size = bindings::immediate_size(&shader.ir, used)?;
        let outbox_addr = shader.ir.global_variables.iter().find(|(h, v)| !used[*h].is_empty() && v.name.as_deref() == Some("loft_outbox")).map(|(_, v)| v.binding);
        if let Some(addr) = outbox_addr {
            let addr = addr.ok_or(RunnerError::AbiMismatch)?;
            let slot = p.bindings.iter().find(|b| u32::from(b.group) == addr.group && b.slot == addr.binding && b.access == BindAccess::ReadWriteStorage).ok_or(RunnerError::AbiMismatch)?;
            if self.outbox.replace(slot.resource).is_some_and(|old| old != slot.resource) { return Err(RunnerError::AbiMismatch); }
        }
        Ok(Pass::Kernel { module, entry: entry.into(), slots: groups(p, entries, S::COMPUTE)?, work, immediate_size })
    }

    fn draw(&mut self, p: &PassDecl, draws: &[IndirectDraw], colors: &[TargetDesc], depth: &Option<DepthDesc>, samples: u8) -> Result<Pass> {
        if (colors.is_empty() && depth.is_none()) || !matches!(samples, 1 | 4) { return Err(RunnerError::AbiMismatch); }
        let (mut reflected, mut immediate_size, state) = (BTreeMap::new(), 0u32, self.raster.remove(&p.id));
        let draws = draws.iter().map(|draw| {
            if !self.tables.contains_key(&draw.args) { return Err(RunnerError::UnknownResource); }
            if !draw.offset_bytes.is_multiple_of(4) { return Err(RunnerError::AbiMismatch); }
            let index = draw.index.map(|id| self.index_format(id).map(|f| (id, f))).transpose()?;
            let shader = self.shader(draw.module)?;
            let (used, vertex) = shader.entry(ShaderStage::Vertex, &draw.vertex_entry)?;
            immediate_size = immediate_size.max(bindings::immediate_size(&shader.ir, used)?);
            merge_bindings(&mut reflected, bindings::reflect(&shader.ir, used, p)?, S::VERTEX)?;
            if !colors.is_empty() || !draw.fragment_entry.is_empty() {
                let (used, _) = shader.entry(ShaderStage::Fragment, &draw.fragment_entry)?;
                immediate_size = immediate_size.max(bindings::immediate_size(&shader.ir, used)?);
                merge_bindings(&mut reflected, bindings::reflect(&shader.ir, used, p)?, S::FRAGMENT)?;
            }
            let table = draw.vertex.map(|id| self.tables.get(&id).copied().ok_or(RunnerError::UnknownResource)).transpose()?;
            Ok(Draw { decl: draw.clone(), index, vertex_layout: vertex_layout(&shader.ir, vertex, table, self.layouts)?, state })
        }).collect::<Result<_>>()?;
        let uses_step = reflected.contains_key(&(0, STEP_UNIFORM_BINDING));
        let targets = Attachments { colors: colors.into(), depth: depth.clone(), samples };
        Ok(Pass::Draw(Raster { draws, targets, cull_front: self.culling.contains(&p.id), immediate_size }, groups(p, reflected, S::FRAGMENT)?, uses_step))
    }

    fn index_format(&self, id: TableId) -> Result<wgpu::IndexFormat> {
        let table = self.tables.get(&id).ok_or(RunnerError::UnknownResource)?;
        if table.stride_bytes != 4 { return Err(RunnerError::AbiMismatch); }
        match table.format {
            ElemFormat::U16 => Ok(wgpu::IndexFormat::Uint16),
            ElemFormat::U32 => Ok(wgpu::IndexFormat::Uint32),
            ElemFormat::F32 | ElemFormat::F16 | ElemFormat::Bf16 | ElemFormat::F64 | ElemFormat::I32 | ElemFormat::I16
            | ElemFormat::U8 | ElemFormat::I8 | ElemFormat::PackedU4 | ElemFormat::PackedI4 | ElemFormat::PackedU2
            | ElemFormat::Fp8E4M3 | ElemFormat::Fp8E5M2 | ElemFormat::Struct(_) => Err(RunnerError::AbiMismatch),
        }
    }
}

fn vertex_layout(ir: &naga::Module, vertex: &naga::EntryPoint, table: Option<&TableDecl>, layouts: &[StructLayout]) -> Result<Option<(u64, Vec<wgpu::VertexAttribute>)>> {
    use naga::{Binding, Scalar, TypeInner};
    use wgpu::VertexFormat as V;
    let stride = table.map_or(0, |t| u64::from(t.stride_bytes));
    if table.is_some() && (stride == 0 || !stride.is_multiple_of(4)) { return Err(RunnerError::AbiMismatch); }
    let offsets = if let Some(table) = table && let ElemFormat::Struct(index) = table.format {
        let layout = layouts.get(index as usize).ok_or(RunnerError::AbiMismatch)?;
        if layout.stride_bytes != table.stride_bytes { return Err(RunnerError::AbiMismatch); }
        Some(layout.offsets.as_ref())
    } else { None };
    let mut attrs = Vec::new();
    let mut attribute = |ty: naga::Handle<naga::Type>, binding: Option<&Binding>| -> Result<()> {
        let Some(&Binding::Location { location, .. }) = binding else { return Ok(()) };
        let table = table.ok_or(RunnerError::AbiMismatch)?;
        let (scalar, lanes) = match ir.types[ty].inner {
            TypeInner::Scalar(s) => (s, 1),
            TypeInner::Vector { size, scalar } => (scalar, size as usize),
            TypeInner::Matrix { .. } | TypeInner::CooperativeMatrix { .. } | TypeInner::Atomic(_) | TypeInner::Pointer { .. }
            | TypeInner::ValuePointer { .. } | TypeInner::Array { .. } | TypeInner::Struct { .. } | TypeInner::Image { .. }
            | TypeInner::Sampler { .. } | TypeInner::AccelerationStructure { .. } | TypeInner::RayQuery { .. }
            | TypeInner::BindingArray { .. } => return Err(RunnerError::AbiMismatch),
        };
        let (element, formats) = match scalar {
            Scalar::F32 => (ElemFormat::F32, [V::Float32, V::Float32x2, V::Float32x3, V::Float32x4]),
            Scalar::I32 => (ElemFormat::I32, [V::Sint32, V::Sint32x2, V::Sint32x3, V::Sint32x4]),
            Scalar::U32 => (ElemFormat::U32, [V::Uint32, V::Uint32x2, V::Uint32x3, V::Uint32x4]),
            _ => return Err(RunnerError::Unsupported("vertex attribute scalar type")),
        };
        let offset = match offsets {
            Some(o) => u64::from(*o.get(location as usize).ok_or(RunnerError::AbiMismatch)?),
            None if location == 0 && table.format == element => 0,
            None => return Err(RunnerError::AbiMismatch),
        };
        let format = formats[lanes - 1];
        if !offset.is_multiple_of(4) || offset + format.size() > stride { return Err(RunnerError::AbiMismatch); }
        attrs.push(wgpu::VertexAttribute { format, offset, shader_location: location });
        Ok(())
    };
    for arg in &vertex.function.arguments {
        if let TypeInner::Struct { members, .. } = &ir.types[arg.ty].inner {
            for m in members { attribute(m.ty, m.binding.as_ref())?; }
        } else { attribute(arg.ty, arg.binding.as_ref())?; }
    }
    Ok((!attrs.is_empty()).then_some((stride, attrs)))
}

impl Shader {
    fn entry(&self, stage: ShaderStage, name: &str) -> Result<(&naga::valid::FunctionInfo, &naga::EntryPoint)> {
        let (i, e) = self.ir.entry_points.iter().enumerate().find(|(_, e)| e.name == name && e.stage == stage).ok_or(RunnerError::AbiMismatch)?;
        Ok((self.info.get_entry_point(i), e))
    }
}

fn groups(p: &PassDecl, entries: BTreeMap<(u32, u32), Entry>, visibility: S) -> Result<Slots> {
    let mut groups = vec![vec![]; p.bindings.iter().map(|b| b.group).max().unwrap_or(0) as usize];
    for b in &p.bindings {
        let entry = match entries.get(&(u32::from(b.group), b.slot)) {
            Some(entry) => *entry,
            None if b.group <= 2 => Entry { visibility, ..slot(b.slot, Storage { read_only: b.access == BindAccess::ReadStorage }) },
            None => return Err(RunnerError::AbiMismatch),
        };
        groups[usize::from(b.group) - 1].push((entry, b.resource));
    }
    for group in &mut groups { group.sort_by_key(|(e, _)| e.binding); }
    Ok(groups)
}
