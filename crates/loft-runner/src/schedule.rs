//! Resolve and validate bundle declarations before creating pipelines.
use crate::{
    attachments::Attachments,
    bindings::{self, merge_bindings, slot},
    Result, RunnerError,
};
use loft_ir::{*, execution::{self, Execution, RasterState}};
use loft_std::{bundle::{children, distinct_passes}, stepping::Fused};
use naga::ShaderStage;
use std::collections::{BTreeMap, BTreeSet};
use wgpu::{BindGroupLayoutEntry as Entry, BufferBindingType::Storage, ShaderStages as S};

pub type Slots = Vec<Vec<(Entry, TableId)>>;
pub enum Work {
    Dispatch(DispatchExtent),
    Ticks(Fused),
}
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
    Kernel {
        module: ModuleId,
        entry: String,
        slots: Slots,
        work: Work,
    },
    Draw(Raster, Slots),
    Mips(TableId),
}

pub enum Order {
    Run(PassId),
    Repeat(u32, Vec<Order>),
    /// Tick passes advanced together: for each due tick, each pass in order advances to that tick (DESIGN §5.3).
    Lockstep(Vec<PassId>),
}
impl Order {
    pub fn visit(&self, f: &mut impl FnMut(PassId)) {
        match self {
            Self::Run(id) => f(*id),
            Self::Repeat(count, children) => {
                for _ in 0..*count {
                    for child in children {
                        child.visit(f);
                    }
                }
            }
            Self::Lockstep(ids) => ids.iter().copied().for_each(f),
        }
    }
}

pub struct Schedule {
    pub passes: BTreeMap<PassId, Pass>,
    pub order: Vec<Order>,
    pub outbox: Option<TableId>,
}

pub(crate) struct Shader {
    pub(crate) ir: naga::Module,
    info: naga::valid::ModuleInfo,
}
struct Linker<'a> {
    tables: BTreeMap<TableId, &'a TableDecl>,
    layouts: &'a [StructLayout],
    shaders: BTreeMap<ModuleId, Shader>,
    culling: &'a [PassId],
    raster: BTreeMap<PassId, RasterState>,
    passes: BTreeMap<PassId, Pass>,
    outbox: Option<TableId>,
}
impl Schedule {
    pub fn new(b: &Bundle, features: wgpu::Features) -> Result<Self> {
        Self::with_execution(b, features, &descriptor(b)?)
    }

    pub fn with_execution(b: &Bundle, features: wgpu::Features, exec: &Execution) -> Result<Self> {
        let shaders = modules(&b.modules, features, wgpu::DownlevelFlags::all(), BTreeMap::new())?;
        Self::link(b, exec, shaders).map(|(schedule, _)| schedule)
    }

    pub(crate) fn link(b: &Bundle, exec: &Execution, shaders: BTreeMap<ModuleId, Shader>)
        -> Result<(Self, BTreeMap<ModuleId, Shader>)> {
        if !distinct_passes(&b.passes) {
            return Err(RunnerError::AbiMismatch);
        }
        let raster: BTreeMap<_, _> = exec.raster.iter().map(|state| (state.pass, *state)).collect();
        if raster.len() != exec.raster.len() { return Err(RunnerError::AbiMismatch); }
        let mut link = Linker {
            tables: b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR).map(|t| (t.id, t)).collect(),
            layouts: &b.struct_layouts,
            shaders,
            culling: &b.resources.cull_front,
            raster,
            passes: BTreeMap::new(),
            outbox: None,
        };
        let order = b.passes.iter().map(|p| link.pass(p)).collect::<Result<_>>()?;
        if !link.raster.is_empty() { return Err(RunnerError::AbiMismatch); }
        Ok((Self {
            passes: link.passes,
            order,
            outbox: link.outbox,
        }, link.shaders))
    }
}

pub(crate) fn modules(blobs: &[ModuleBlob], features: wgpu::Features, downlevel: wgpu::DownlevelFlags,
    mut supplied: BTreeMap<ModuleId, naga::Module>) -> Result<BTreeMap<ModuleId, Shader>> {
    let capabilities = wgpu_naga_bridge::features_to_naga_capabilities(features, downlevel);
    let mut validator = bindings::validator(features);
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
    if !supplied.is_empty() {
        return Err(RunnerError::AbiMismatch);
    }
    Ok(shaders)
}

/// Decode the single reserved execution descriptor. Legacy bundles can omit it.
pub fn descriptor(b: &Bundle) -> Result<Execution> {
    let mut descriptors = b.tables.iter().filter(|t| t.id == execution::DESCRIPTOR);
    let Some(table) = descriptors.next() else { return Ok(Execution::default()) };
    if descriptors.next().is_some() { return Err(RunnerError::AbiMismatch); }
    Execution::read(table).ok_or(RunnerError::AbiMismatch)
}

impl Linker<'_> {
    fn pass(&mut self, p: &PassDecl) -> Result<Order> {
        let mut slots = BTreeSet::new();
        if p.bindings.iter().any(|x| {
            x.group != x.access.group()
                || !self.tables.contains_key(&x.resource)
                || !slots.insert((x.group, x.slot))
        }) {
            return Err(RunnerError::AbiMismatch);
        }
        let pass = match &p.run {
            PassRun::Compute {
                module,
                entry,
                dispatch,
            } => self.dispatch(p, *module, entry, dispatch)?,
            PassRun::ComputeFusedTicks { module, entry, .. }
            | PassRun::ComputeNonDetTicks { module, entry, .. } => self.ticks(p, *module, entry)?,
            PassRun::RenderBundle {
                draws,
                color_targets,
                depth,
                msaa,
            } => self.draw(p, draws, color_targets, depth, *msaa)?,
            PassRun::PassLoop {
                max_iters,
                cond_buf,
                ..
            } => {
                if cond_buf.is_some() {
                    return Err(RunnerError::Unsupported("conditional loop requires shader lowering"));
                }
                // A loop of tick passes repeats per due tick, not a fixed count: rows that read each other's rows
                // advance in lockstep. `max_iters` plays no part; each pass still splits a long catch-up itself.
                let ticks = |run: &PassRun| matches!(run, PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. });
                let children = children(&p.run);
                if !children.is_empty() && children.iter().all(|child| ticks(&child.run)) {
                    let mut ids = vec![];
                    for child in children {
                        let Order::Run(id) = self.pass(child)? else { unreachable!("a tick pass links to one run") };
                        ids.push(id);
                    }
                    return Ok(Order::Lockstep(ids));
                }
                return Ok(Order::Repeat(
                    *max_iters,
                    children.iter().map(|child| self.pass(child)).collect::<Result<_>>()?,
                ));
            }
            PassRun::GenerateMips { texture } => Pass::Mips(*texture),
        };
        self.passes.insert(p.id, pass);
        Ok(Order::Run(p.id))
    }
    fn dispatch(&mut self, p: &PassDecl, module: ModuleId, entry: &str, extent: &DispatchExtent) -> Result<Pass> {
        let valid = match extent {
            DispatchExtent::Fixed(_) => true,
            DispatchExtent::FromRowCount { table, workgroup_x } => {
                *workgroup_x > 0 && self.tables.contains_key(table)
            }
            DispatchExtent::Indirect { buf, offset_bytes } => {
                offset_bytes.is_multiple_of(4) && self.tables.contains_key(buf)
            }
        };
        if !valid {
            return Err(RunnerError::AbiMismatch);
        }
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
        let used = shader.usage(ShaderStage::Compute, entry)?;
        let entries = bindings::reflect(&shader.ir, used, p)?;
        let outbox = shader
            .ir
            .global_variables
            .iter()
            .find(|(h, v)| !used[*h].is_empty() && v.name.as_deref() == Some("loft_outbox"));
        if let Some((_, var)) = outbox {
            let addr = var.binding.as_ref().ok_or(RunnerError::AbiMismatch)?;
            let slot = p
                .bindings
                .iter()
                .find(|b| {
                    u32::from(b.group) == addr.group
                        && b.slot == addr.binding
                        && b.access == BindAccess::ReadWriteStorage
                })
                .ok_or(RunnerError::AbiMismatch)?;
            if self
                .outbox
                .replace(slot.resource)
                .is_some_and(|old| old != slot.resource)
            {
                return Err(RunnerError::AbiMismatch);
            }
        }
        Ok(Pass::Kernel {
            module,
            entry: entry.into(),
            slots: groups(p, entries, S::COMPUTE)?,
            work,
        })
    }
    fn draw(
        &mut self,
        p: &PassDecl,
        draws: &[IndirectDraw],
        colors: &[TargetDesc],
        depth: &Option<DepthDesc>,
        samples: u8,
    ) -> Result<Pass> {
        if (colors.is_empty() && depth.is_none()) || !matches!(samples, 1 | 4) {
            return Err(RunnerError::AbiMismatch);
        }
        let mut reflected = BTreeMap::new();
        let state = self.raster.remove(&p.id);
        let draws = draws
            .iter()
            .map(|d| {
                if !self.tables.contains_key(&d.args) {
                    return Err(RunnerError::UnknownResource);
                }
                if !d.offset_bytes.is_multiple_of(4) {
                    return Err(RunnerError::AbiMismatch);
                }
                let index = d
                    .index
                    .map(|id| {
                        let t = self.tables.get(&id).ok_or(RunnerError::UnknownResource)?;
                        let format = match (t.format, t.stride_bytes) {
                            (ElemFormat::U16, 4) => wgpu::IndexFormat::Uint16,
                            (ElemFormat::U32, 4) => wgpu::IndexFormat::Uint32,
                            _ => return Err(RunnerError::AbiMismatch),
                        };
                        Ok::<_, RunnerError>((id, format))
                    })
                    .transpose()?;
                let shader = self.shader(d.module)?;
                let mut stage = |kind, name: &str, vis| {
                    merge_bindings(
                        &mut reflected,
                        bindings::reflect(&shader.ir, shader.usage(kind, name)?, p)?,
                        vis,
                    )
                };
                stage(ShaderStage::Vertex, &d.vertex_entry, S::VERTEX)?;
                if !colors.is_empty() || !d.fragment_entry.is_empty() {
                    stage(ShaderStage::Fragment, &d.fragment_entry, S::FRAGMENT)?;
                }
                let vertex_layout = if let Some(id) = d.vertex {
                    let table = self.tables.get(&id).ok_or(RunnerError::UnknownResource)?;
                    vertex_layout(&shader.ir, &d.vertex_entry, table, self.layouts)?
                } else {
                    None
                };
                Ok(Draw { decl: d.clone(), index, vertex_layout, state })
            })
            .collect::<Result<_>>()?;
        let targets = Attachments {
            colors: colors.into(),
            depth: depth.clone(),
            samples,
        };
        Ok(Pass::Draw(
            Raster {
                draws,
                targets,
                cull_front: self.culling.contains(&p.id),
            },
            groups(p, reflected, S::FRAGMENT)?,
        ))
    }
}

fn vertex_layout(
    ir: &naga::Module, entry: &str, table: &TableDecl, layouts: &[StructLayout],
) -> Result<Option<(u64, Vec<wgpu::VertexAttribute>)>> {
    use naga::{Binding, Scalar, TypeInner};
    use wgpu::VertexFormat as V;

    let stride = u64::from(table.stride_bytes);
    if stride == 0 || !stride.is_multiple_of(4) {
        return Err(RunnerError::AbiMismatch);
    }
    let offsets = if let ElemFormat::Struct(index) = table.format {
        let layout = layouts.get(index as usize).ok_or(RunnerError::AbiMismatch)?;
        if layout.stride_bytes != table.stride_bytes { return Err(RunnerError::AbiMismatch); }
        Some(layout.offsets.as_ref())
    } else {
        None
    };
    let mut attrs = Vec::new();
    let mut attribute = |ty: naga::Handle<naga::Type>, binding: Option<&Binding>| -> Result<()> {
        let Some(&Binding::Location { location, .. }) = binding else { return Ok(()) };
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
        if !offset.is_multiple_of(4) || offset + format.size() > stride {
            return Err(RunnerError::AbiMismatch);
        }
        attrs.push(wgpu::VertexAttribute { format, offset, shader_location: location });
        Ok(())
    };
    let vertex = ir.entry_points.iter().find(|e| e.name == entry && e.stage == ShaderStage::Vertex)
        .ok_or(RunnerError::AbiMismatch)?;
    for arg in &vertex.function.arguments {
        if let TypeInner::Struct { members, .. } = &ir.types[arg.ty].inner {
            for member in members {
                attribute(member.ty, member.binding.as_ref())?;
            }
        } else {
            attribute(arg.ty, arg.binding.as_ref())?;
        }
    }
    Ok((!attrs.is_empty()).then_some((stride, attrs)))
}

impl Shader {
    fn usage(&self, stage: ShaderStage, name: &str) -> Result<&naga::valid::FunctionInfo> {
        let i = self
            .ir
            .entry_points
            .iter()
            .position(|e| e.name == name && e.stage == stage)
            .ok_or(RunnerError::AbiMismatch)?;
        Ok(self.info.get_entry_point(i))
    }
}
fn groups(p: &PassDecl, entries: BTreeMap<(u32, u32), Entry>, visibility: S) -> Result<Slots> {
    let mut groups = vec![vec![]; p.bindings.iter().map(|b| b.group).max().unwrap_or(0) as usize];
    for b in &p.bindings {
        let entry = match entries.get(&(u32::from(b.group), b.slot)) {
            Some(entry) => *entry,
            None if b.group <= 2 => {
                let mut e = slot(
                    b.slot,
                    Storage {
                        read_only: b.access == BindAccess::ReadStorage,
                    },
                );
                e.visibility = visibility;
                e
            }
            None => return Err(RunnerError::AbiMismatch),
        };
        groups[usize::from(b.group) - 1].push((entry, b.resource));
    }
    for group in &mut groups {
        group.sort_by_key(|(e, _)| e.binding);
    }
    Ok(groups)
}
