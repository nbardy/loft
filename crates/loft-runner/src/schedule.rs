//! Resolve and validate bundle declarations before creating pipelines.
use crate::{attachments::Attachments, bindings::{self, merge_bindings, slot}, Result, RunnerError};
use loft_ir::{*, execution::{self, Execution, RasterState, STEP_UNIFORM_BINDING, STEP_UNIFORM_STRIDE, SelectedVariant, StepUniform, VariantPolicy}};
use loft_std::{bundle::{children, distinct_passes}, stepping::Fused};
use naga::ShaderStage;
use std::collections::{BTreeMap, BTreeSet};
use wgpu::{BindGroupLayoutEntry as Entry, BufferBindingType::Storage, ShaderStages as S};

pub type Slots = Vec<Vec<(Entry, TableId)>>;
pub enum Work { Dispatch(DispatchExtent), Ticks(Fused) }
pub struct Draw {
    pub decl: IndirectDraw,
    pub index: Option<(TableId, wgpu::IndexFormat)>,
    pub vertex_layout: Option<(u64, Vec<wgpu::VertexAttribute>)>,
    pub state: Option<RasterState>,
}
pub struct Raster {
    pub draws: Vec<Draw>,
    pub targets: Attachments,
    pub cull_front: bool,
}
pub enum Pass {
    Kernel { module: ModuleId, entry: String, slots: Slots, work: Work, uses_step: bool },
    Draw(Raster, Slots, bool),
    Mips(TableId),
}

pub enum Order {
    Run(PassId),
    Repeat {
        pass: PassId,
        wave: u16,
        count: u32,
        step_base_offset: u32,
        children: Vec<Order>,
    },
    /// Tick passes advanced together: for each due tick, each pass in order advances to that tick (DESIGN §5.3).
    Lockstep(Vec<PassId>),
}
impl Order {
    pub fn visit(&self, f: &mut impl FnMut(PassId)) {
        match self {
            Self::Run(id) => f(*id),
            Self::Repeat { count, children, .. } => {
                for _ in 0..*count { for child in children { child.visit(f); } }
            }
            Self::Lockstep(ids) => ids.iter().copied().for_each(f),
        }
    }
}

pub struct Schedule {
    pub passes: BTreeMap<PassId, Pass>,
    pub order: Vec<Order>,
    pub outbox: Option<TableId>,
    pub step_ring_bytes: Vec<u8>,
}

/// Map a `wgpu::Device`'s negotiated features to Loft's full `GpuFeatures` bitset.
pub fn device_gpu_features(device: &wgpu::Device) -> GpuFeatures {
    wgpu_features_to_gpu_features(device.features())
}

/// Map `wgpu::Features` to Loft's full `GpuFeatures` bitset.
pub fn wgpu_features_to_gpu_features(has: wgpu::Features) -> GpuFeatures {
    let mut f = GpuFeatures::INT_ATOMICS | GpuFeatures::PACKED_INT8_DOT;
    f.set(GpuFeatures::TIMESTAMPS, has.contains(wgpu::Features::TIMESTAMP_QUERY));
    f.set(GpuFeatures::PIPELINE_CACHE, has.contains(wgpu::Features::PIPELINE_CACHE));
    f.set(GpuFeatures::SUBGROUPS, has.contains(wgpu::Features::SUBGROUP));
    f.set(GpuFeatures::F16, has.contains(wgpu::Features::SHADER_F16));
    f.set(GpuFeatures::MULTI_DRAW_INDIRECT, has.contains(wgpu::Features::MULTI_DRAW_INDIRECT_COUNT));
    f.set(GpuFeatures::BINDLESS_TEXTURES, has.contains(wgpu::Features::TEXTURE_BINDING_ARRAY));
    f.set(GpuFeatures::RAY_QUERY, has.contains(wgpu::Features::EXPERIMENTAL_RAY_QUERY));
    f.set(GpuFeatures::COOP_MATRIX, has.contains(wgpu::Features::EXPERIMENTAL_COOPERATIVE_MATRIX));
    f.set(GpuFeatures::FLOAT32_ATOMICS, has.contains(wgpu::Features::SHADER_FLOAT32_ATOMIC));
    f
}

/// Resolve `Execution` v4 `VariantGroup`s against `(features, limits, policy)` and prune inactive
/// passes and modules BEFORE calling `schedule::modules(...)` so baseline devices never compile
/// higher-tier shaders (`enable f16;`, cooperative matrix, etc.).
pub(crate) fn resolve_and_prune(
    decl: &mut Bundle,
    exec: &mut Execution,
    features: GpuFeatures,
    limits: &wgpu::Limits,
    policy: VariantPolicy,
    supplied: &mut BTreeMap<ModuleId, naga::Module>,
) -> Result<(Vec<SelectedVariant>, BTreeSet<PassId>)> {
    let (selected, inactive_vec) = exec
        .resolve_variants(
            features,
            limits.max_compute_workgroup_storage_size,
            limits.max_storage_buffer_binding_size,
            policy,
        )
        .ok_or(RunnerError::Unsupported("no compatible variant tier for device capabilities and policy"))?;
    let inactive: BTreeSet<PassId> = inactive_vec.into_iter().collect();
    if !inactive.is_empty() {
        decl.passes.retain(|p| !inactive.contains(&p.id));
        exec.raster.retain(|r| !inactive.contains(&r.pass));
        exec.ranges.retain(|r| !inactive.contains(&r.pass));
        exec.additive.retain(|p| !inactive.contains(p));
        exec.dynamic_dispatches.retain(|d| !inactive.contains(&d.pass()));
        exec.determinism.retain(|d| !inactive.contains(&d.pass));
        for spec in &mut exec.triggers { spec.passes.retain(|p| !inactive.contains(p)); }
        exec.triggers.retain(|s| !s.passes.is_empty());
        for init in &mut exec.initializers { init.passes.retain(|p| !inactive.contains(p)); }
        exec.initializers.retain(|i| !i.passes.is_empty());

        let active_modules = referenced_modules(&decl.passes, &inactive);
        decl.modules.retain(|m| active_modules.contains(&m.id));
        supplied.retain(|id, _| active_modules.contains(id));
        exec.module_caps.retain(|c| active_modules.contains(&c.module));
    }
    for blob in &decl.modules {
        if let Some(caps) = exec.module_caps(blob.id)
            && !caps.satisfied_by(
                features,
                limits.max_compute_workgroup_storage_size,
                limits.max_storage_buffer_binding_size,
            )
        {
            return Err(RunnerError::Unsupported("shader module exceeds device capabilities"));
        }
    }
    Ok((selected, inactive))
}

fn referenced_modules(passes: &[PassDecl], inactive: &BTreeSet<PassId>) -> BTreeSet<ModuleId> {
    let mut out = BTreeSet::new();
    for pass in loft_std::bundle::passes(passes) {
        if inactive.contains(&pass.id) { continue; }
        match &pass.run {
            PassRun::Compute { module, .. }
            | PassRun::ComputeFusedTicks { module, .. }
            | PassRun::ComputeNonDetTicks { module, .. } => { out.insert(*module); }
            PassRun::RenderBundle { draws, .. } => {
                for draw in draws { out.insert(draw.module); }
            }
            PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
    }
    out
}

pub(crate) struct Shader { pub(crate) ir: naga::Module, info: naga::valid::ModuleInfo }
struct Linker<'a> {
    tables: BTreeMap<TableId, &'a TableDecl>,
    layouts: &'a [StructLayout],
    shaders: BTreeMap<ModuleId, Shader>,
    culling: &'a [PassId],
    raster: BTreeMap<PassId, RasterState>,
    passes: BTreeMap<PassId, Pass>,
    inactive: &'a BTreeSet<PassId>,
    outbox: Option<TableId>,
    step_ring_bytes: Vec<u8>,
}

impl Schedule {
    pub fn new(b: &Bundle, features: wgpu::Features) -> Result<Self> {
        Self::with_execution(b, features, &descriptor(b)?)
    }

    pub fn with_execution(b: &Bundle, features: wgpu::Features, exec: &Execution) -> Result<Self> {
        let shaders = modules(&b.modules, features, wgpu::DownlevelFlags::all(), BTreeMap::new())?;
        Self::link(b, exec, shaders).map(|(schedule, _)| schedule)
    }

    /// Link a bundle with caller-owned Naga IR modules for `ShaderTarget::NagaIr` declarations.
    pub fn with_modules(b: &Bundle, features: wgpu::Features, supplied: BTreeMap<ModuleId, naga::Module>) -> Result<Self> {
        let exec = descriptor(b)?;
        let shaders = modules(&b.modules, features, wgpu::DownlevelFlags::all(), supplied)?;
        Self::link(b, &exec, shaders).map(|(schedule, _)| schedule)
    }

    pub(crate) fn link(b: &Bundle, exec: &Execution, shaders: BTreeMap<ModuleId, Shader>)
        -> Result<(Self, BTreeMap<ModuleId, Shader>)> {
        let empty = BTreeSet::new();
        Self::link_with_inactive(b, exec, shaders, &empty)
    }

    pub(crate) fn link_with_inactive(
        b: &Bundle,
        exec: &Execution,
        shaders: BTreeMap<ModuleId, Shader>,
        inactive: &BTreeSet<PassId>,
    ) -> Result<(Self, BTreeMap<ModuleId, Shader>)> {
        let raster: BTreeMap<_, _> = exec.raster.iter().map(|state| (state.pass, *state)).collect();
        if raster.len() != exec.raster.len() || !distinct_passes(&b.passes) {
            return Err(RunnerError::AbiMismatch);
        }
        let mut link = Linker {
            tables: b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR).map(|t| (t.id, t)).collect(),
            layouts: &b.struct_layouts, shaders, culling: &b.resources.cull_front, raster,
            passes: BTreeMap::new(), inactive, outbox: None,
            step_ring_bytes: StepUniform::for_step(0, 1).to_slot_bytes().to_vec(),
        };
        let order = b.passes.iter().filter(|p| !inactive.contains(&p.id)).map(|p| link.pass(p)).collect::<Result<_>>()?;
        if !link.raster.is_empty() { return Err(RunnerError::AbiMismatch); }
        Ok((Self { passes: link.passes, order, outbox: link.outbox, step_ring_bytes: link.step_ring_bytes }, link.shaders))
    }
}

pub(crate) fn modules(
    blobs: &[ModuleBlob], features: wgpu::Features, downlevel: wgpu::DownlevelFlags,
    mut supplied: BTreeMap<ModuleId, naga::Module>,
) -> Result<BTreeMap<ModuleId, Shader>> {
    let capabilities = wgpu_naga_bridge::features_to_naga_capabilities(features, downlevel);
    let mut validator = bindings::validator(features, downlevel);
    let mut shaders = BTreeMap::new();
    for blob in blobs {
        let std::collections::btree_map::Entry::Vacant(slot) = shaders.entry(blob.id) else {
            return Err(RunnerError::AbiMismatch);
        };
        let (ir, source) = match blob.target {
            ShaderTarget::Wgsl => {
                let source = std::str::from_utf8(&blob.bytes).map_err(|_| RunnerError::AbiMismatch)?;
                let ir = loft_format::wgsl::parse(source, capabilities)
                    .map_err(|e| RunnerError::InvalidShader(e.emit_to_string(source)))?;
                (ir, Some(source))
            }
            ShaderTarget::NagaIr => (supplied.remove(&blob.id)
                .ok_or(RunnerError::Unsupported("Naga IR requires an in-memory module"))?, None),
            ShaderTarget::Msl | ShaderTarget::Spirv | ShaderTarget::Ptx | ShaderTarget::Wasm =>
                return Err(RunnerError::Unsupported("shader target")),
        };
        let info = validator.validate(&ir).map_err(|e| RunnerError::InvalidShader(match source {
            Some(source) => e.emit_to_string(source),
            None => format!("module {}: {e:?}", blob.id.0),
        }))?;
        slot.insert(Shader { ir, info });
    }
    if !supplied.is_empty() { return Err(RunnerError::AbiMismatch); }
    Ok(shaders)
}

/// Decode the single reserved execution descriptor. Legacy bundles can omit it.
pub fn descriptor(b: &Bundle) -> Result<Execution> {
    Execution::from_tables(&b.tables).map_err(|()| RunnerError::AbiMismatch)
}

impl Linker<'_> {
    fn pass(&mut self, p: &PassDecl) -> Result<Order> {
        let mut slots = BTreeSet::new();
        if p.bindings.iter().any(|x| {
            x.group != x.access.group() || !self.tables.contains_key(&x.resource) || !slots.insert((x.group, x.slot))
        }) {
            return Err(RunnerError::AbiMismatch);
        }
        let pass = match &p.run {
            PassRun::Compute { module, entry, dispatch } => self.dispatch(p, *module, entry, dispatch)?,
            PassRun::ComputeFusedTicks { module, entry, .. }
            | PassRun::ComputeNonDetTicks { module, entry, .. } => self.ticks(p, *module, entry)?,
            PassRun::RenderBundle { draws, color_targets, depth, msaa } =>
                self.draw(p, draws, color_targets, depth, *msaa)?,
            PassRun::PassLoop { max_iters, cond_buf, .. } => {
                if let Some((buf, offset)) = cond_buf {
                    if !offset.is_multiple_of(4) || !self.tables.contains_key(buf) {
                        return Err(RunnerError::AbiMismatch);
                    }
                }
                // A loop of tick passes repeats per due tick, not a fixed count: rows that read each other's rows
                // advance in lockstep. `max_iters` plays no part; each pass still splits a long catch-up itself.
                let ticks = |run: &PassRun| matches!(run, PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. });
                let active_children: Vec<_> = children(&p.run).iter().filter(|c| !self.inactive.contains(&c.id)).collect();
                if !active_children.is_empty() && active_children.iter().all(|child| ticks(&child.run)) {
                    let ids = active_children.iter().map(|child| { self.pass(child)?; Ok(child.id) }).collect::<Result<_>>()?;
                    return Ok(Order::Lockstep(ids));
                }
                let step_base_offset = u32::try_from(self.step_ring_bytes.len()).map_err(|_| RunnerError::Capacity)?;
                let needed = max_iters.checked_mul(STEP_UNIFORM_STRIDE).ok_or(RunnerError::Capacity)?;
                let _ = step_base_offset.checked_add(needed).ok_or(RunnerError::Capacity)?;
                if *max_iters > 0 {
                    self.step_ring_bytes.extend_from_slice(&StepUniform::ring_bytes(*max_iters));
                }
                let linked_children = active_children.iter().map(|c| self.pass(c)).collect::<Result<_>>()?;
                return Ok(Order::Repeat {
                    pass: p.id,
                    wave: p.wave,
                    count: *max_iters,
                    step_base_offset,
                    children: linked_children,
                });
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

    fn shader(&self, id: ModuleId) -> Result<&Shader> {
        self.shaders.get(&id).ok_or(RunnerError::UnknownResource)
    }

    fn kernel(&mut self, p: &PassDecl, module: ModuleId, entry: &str, work: Work) -> Result<Pass> {
        let shader = self.shader(module)?;
        let (used, _) = shader.entry(ShaderStage::Compute, entry)?;
        let entries = bindings::reflect(&shader.ir, used, p)?;
        let uses_step = entries.contains_key(&(0, STEP_UNIFORM_BINDING));
        let outbox_addr = shader.ir.global_variables.iter()
            .find(|(h, v)| !used[*h].is_empty() && v.name.as_deref() == Some("loft_outbox"))
            .map(|(_, var)| var.binding);
        if let Some(addr) = outbox_addr {
            let addr = addr.ok_or(RunnerError::AbiMismatch)?;
            let slot = p.bindings.iter().find(|b| u32::from(b.group) == addr.group
                && b.slot == addr.binding && b.access == BindAccess::ReadWriteStorage)
                .ok_or(RunnerError::AbiMismatch)?;
            if self.outbox.replace(slot.resource).is_some_and(|old| old != slot.resource) {
                return Err(RunnerError::AbiMismatch);
            }
        }
        Ok(Pass::Kernel { module, entry: entry.into(), slots: groups(p, entries, S::COMPUTE)?, work, uses_step })
    }

    fn draw(&mut self, p: &PassDecl, draws: &[IndirectDraw], colors: &[TargetDesc],
        depth: &Option<DepthDesc>, samples: u8) -> Result<Pass> {
        if (colors.is_empty() && depth.is_none()) || !matches!(samples, 1 | 4) {
            return Err(RunnerError::AbiMismatch);
        }
        let mut reflected = BTreeMap::new();
        let state = self.raster.remove(&p.id);
        let draws = draws.iter().map(|draw| {
            if !self.tables.contains_key(&draw.args) { return Err(RunnerError::UnknownResource); }
            if !draw.offset_bytes.is_multiple_of(4) { return Err(RunnerError::AbiMismatch); }
            let index = draw.index.map(|id| self.index_format(id).map(|format| (id, format))).transpose()?;
            let shader = self.shader(draw.module)?;
            let (used, vertex) = shader.entry(ShaderStage::Vertex, &draw.vertex_entry)?;
            merge_bindings(&mut reflected, bindings::reflect(&shader.ir, used, p)?, S::VERTEX)?;
            if !colors.is_empty() || !draw.fragment_entry.is_empty() {
                let (used, _) = shader.entry(ShaderStage::Fragment, &draw.fragment_entry)?;
                merge_bindings(&mut reflected, bindings::reflect(&shader.ir, used, p)?, S::FRAGMENT)?;
            }
            let table = draw.vertex.map(|id| self.tables.get(&id).copied().ok_or(RunnerError::UnknownResource)).transpose()?;
            let vertex_layout = vertex_layout(&shader.ir, vertex, table, self.layouts)?;
            Ok(Draw { decl: draw.clone(), index, vertex_layout, state })
        }).collect::<Result<_>>()?;
        let uses_step = reflected.contains_key(&(0, STEP_UNIFORM_BINDING));
        let targets = Attachments { colors: colors.into(), depth: depth.clone(), samples };
        Ok(Pass::Draw(Raster { draws, targets, cull_front: self.culling.contains(&p.id) }, groups(p, reflected, S::FRAGMENT)?, uses_step))
    }

    fn index_format(&self, id: TableId) -> Result<wgpu::IndexFormat> {
        let table = self.tables.get(&id).ok_or(RunnerError::UnknownResource)?;
        // Each storage word carries one u32 index or two packed u16 indices.
        if table.stride_bytes != 4 { return Err(RunnerError::AbiMismatch); }
        match table.format {
            ElemFormat::U16 => Ok(wgpu::IndexFormat::Uint16),
            ElemFormat::U32 => Ok(wgpu::IndexFormat::Uint32),
            ElemFormat::F32 | ElemFormat::F16 | ElemFormat::Bf16 | ElemFormat::F64 | ElemFormat::I32
            | ElemFormat::I16 | ElemFormat::U8 | ElemFormat::I8 | ElemFormat::PackedU4 | ElemFormat::PackedI4
            | ElemFormat::PackedU2 | ElemFormat::Fp8E4M3 | ElemFormat::Fp8E5M2 | ElemFormat::Struct(_) =>
                Err(RunnerError::AbiMismatch),
        }
    }
}

fn vertex_layout(
    ir: &naga::Module, vertex: &naga::EntryPoint, table: Option<&TableDecl>, layouts: &[StructLayout],
) -> Result<Option<(u64, Vec<wgpu::VertexAttribute>)>> {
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
        let (scalar, lanes) = if let TypeInner::Scalar(scalar) = ir.types[ty].inner {
            (scalar, 1)
        } else if let TypeInner::Vector { size, scalar } = ir.types[ty].inner {
            (scalar, size as usize)
        } else {
            return Err(RunnerError::AbiMismatch);
        };
        let (element, formats) = match scalar {
            Scalar::F32 => (ElemFormat::F32, [V::Float32, V::Float32x2, V::Float32x3, V::Float32x4]),
            Scalar::I32 => (ElemFormat::I32, [V::Sint32, V::Sint32x2, V::Sint32x3, V::Sint32x4]),
            Scalar::U32 => (ElemFormat::U32, [V::Uint32, V::Uint32x2, V::Uint32x3, V::Uint32x4]),
            _ => return Err(RunnerError::Unsupported("vertex attribute scalar type")),
        };
        // A plain table supplies location 0. A struct table indexes its byte offsets by location.
        let offset = match offsets {
            Some(offsets) => u64::from(*offsets.get(location as usize).ok_or(RunnerError::AbiMismatch)?),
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
            for member in members { attribute(member.ty, member.binding.as_ref())?; }
        } else {
            attribute(arg.ty, arg.binding.as_ref())?;
        }
    }
    Ok((!attrs.is_empty()).then_some((stride, attrs)))
}

impl Shader {
    fn entry(&self, stage: ShaderStage, name: &str) -> Result<(&naga::valid::FunctionInfo, &naga::EntryPoint)> {
        let (index, entry) = self.ir.entry_points.iter().enumerate()
            .find(|(_, e)| e.name == name && e.stage == stage).ok_or(RunnerError::AbiMismatch)?;
        Ok((self.info.get_entry_point(index), entry))
    }
}

fn groups(p: &PassDecl, entries: BTreeMap<(u32, u32), Entry>, visibility: S) -> Result<Slots> {
    let mut groups = vec![vec![]; p.bindings.iter().map(|b| b.group).max().unwrap_or(0) as usize];
    for b in &p.bindings {
        let entry = match entries.get(&(u32::from(b.group), b.slot)) {
            Some(entry) => *entry,
            None if b.group <= 2 => Entry {
                visibility,
                ..slot(b.slot, Storage { read_only: b.access == BindAccess::ReadStorage })
            },
            None => return Err(RunnerError::AbiMismatch),
        };
        groups[usize::from(b.group) - 1].push((entry, b.resource));
    }
    for group in &mut groups { group.sort_by_key(|(e, _)| e.binding); }
    Ok(groups)
}
