//! Reflect a linked plan against its shaders before creating pipelines. `link` has already checked the structure.
use crate::{
    attachments::Attachments,
    bindings::{self, merge_bindings, slot},
    error::*,
    stepping::Fused,
};
use loft_ir::*;
use loft_std::linked::{self, IndexWidth, Linked, LinkedPass, Step};
use naga::ShaderStage;
use std::collections::BTreeMap;
use wgpu::{BindGroupLayoutEntry as Entry, BufferBindingType::Storage, ShaderStages as S};

pub type Slots = Vec<Vec<(Entry, TableId)>>;
pub enum Work {
    Dispatch(DispatchExtent),
    Ticks(Fused),
}
pub struct Draw {
    pub decl: IndirectDraw,
    pub index: Option<(TableId, wgpu::IndexFormat)>,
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

struct Shader {
    ir: naga::Module,
    info: naga::valid::ModuleInfo,
}
struct Reflector<'a> {
    plan: &'a Linked<'a>,
    shaders: BTreeMap<ModuleId, Shader>,
    passes: BTreeMap<PassId, Pass>,
    outbox: Option<TableId>,
}
impl Schedule {
    pub fn new(plan: &Linked, features: wgpu::Features) -> Result<Self> {
        let mut shaders = BTreeMap::new();
        for m in &plan.bundle.modules {
            let src = std::str::from_utf8(&m.bytes).map_err(|_| RunnerError::AbiMismatch)?;
            let (ir, info) = loft_format::wgsl::validate(src, &mut bindings::validator(features))
                .map_err(|e| RunnerError::InvalidShader(e.to_string()))?;
            shaders.insert(m.id, Shader { ir, info });
        }
        let mut link = Reflector { plan, shaders, passes: BTreeMap::new(), outbox: None };
        let order = plan.steps.iter().map(|s| link.step(s)).collect::<Result<_>>()?;
        Ok(Self {
            passes: link.passes,
            order,
            outbox: link.outbox,
        })
    }
}

impl Reflector<'_> {
    fn step(&mut self, step: &Step) -> Result<Order> {
        let plan = self.plan;
        match step {
            Step::Run(id) => {
                let p = &plan.passes[id];
                let pass = match &p.work {
                    linked::Work::Dispatch { module, entry, extent } => self.kernel(p, *module, entry, Work::Dispatch((*extent).clone()))?,
                    linked::Work::Ticks { module, entry, .. } => {
                        let fused = Fused::reflect(&self.shader(*module)?.ir, p.decl)?;
                        self.kernel(p, *module, entry, Work::Ticks(fused))?
                    }
                    linked::Work::Draws { draws, index, colors, depth, samples } => self.draw(p, draws, index, colors, *depth, *samples)?,
                    linked::Work::Mips(texture) => Pass::Mips(*texture),
                };
                self.passes.insert(*id, pass);
                Ok(Order::Run(*id))
            }
            Step::Repeat(count, body) => {
                let orders = body.iter().map(|child| self.step(child)).collect::<Result<Vec<_>>>()?;
                // A loop of tick passes repeats per due tick, not a fixed count: rows that read each other's rows
                // advance in lockstep. `count` plays no part; each pass still splits a long catch-up itself.
                let lockstep: Option<Vec<PassId>> = orders.iter().map(|o| match o {
                    Order::Run(id) if matches!(self.passes[id], Pass::Kernel { work: Work::Ticks(_), .. }) => Some(*id),
                    _ => None,
                }).collect();
                Ok(match lockstep {
                    Some(ids) if !ids.is_empty() => Order::Lockstep(ids),
                    _ => Order::Repeat(*count, orders),
                })
            }
        }
    }
    fn shader(&self, id: ModuleId) -> Result<&Shader> {
        self.shaders.get(&id).ok_or(RunnerError::UnknownResource)
    }
    fn kernel(&mut self, p: &LinkedPass, module: ModuleId, entry: &str, work: Work) -> Result<Pass> {
        let shader = self.shader(module)?;
        let used = shader.usage(ShaderStage::Compute, entry)?;
        let entries = bindings::reflect(&shader.ir, used, p.decl)?;
        let outbox = shader
            .ir
            .global_variables
            .iter()
            .find(|(h, v)| !used[*h].is_empty() && v.name.as_deref() == Some("loft_outbox"));
        if let Some((_, var)) = outbox {
            let addr = var.binding.as_ref().ok_or(RunnerError::AbiMismatch)?;
            let slot = p
                .slots
                .iter()
                .find(|b| {
                    u32::from(b.group) == addr.group
                        && b.binding == addr.binding
                        && b.access == BindAccess::ReadWriteStorage
                })
                .ok_or(RunnerError::AbiMismatch)?;
            if self
                .outbox
                .replace(slot.table)
                .is_some_and(|old| old != slot.table)
            {
                return Err(RunnerError::AbiMismatch);
            }
        }
        Ok(Pass::Kernel {
            module,
            entry: entry.into(),
            slots: groups(p.decl, entries, S::COMPUTE)?,
            work,
        })
    }
    fn draw(
        &self,
        p: &LinkedPass,
        draws: &[IndirectDraw],
        widths: &[Option<IndexWidth>],
        colors: &[TargetDesc],
        depth: Option<&DepthDesc>,
        samples: u8,
    ) -> Result<Pass> {
        let mut reflected = BTreeMap::new();
        let draws = draws
            .iter()
            .zip(widths)
            .map(|(d, width)| {
                let index = d.index.zip(*width).map(|(id, width)| (id, match width {
                    IndexWidth::U16 => wgpu::IndexFormat::Uint16,
                    IndexWidth::U32 => wgpu::IndexFormat::Uint32,
                }));
                let shader = self.shader(d.module)?;
                let mut stage = |kind, name: &str, vis| {
                    merge_bindings(
                        &mut reflected,
                        bindings::reflect(&shader.ir, shader.usage(kind, name)?, p.decl)?,
                        vis,
                    )
                };
                stage(ShaderStage::Vertex, &d.vertex_entry, S::VERTEX)?;
                if !colors.is_empty() || !d.fragment_entry.is_empty() {
                    stage(ShaderStage::Fragment, &d.fragment_entry, S::FRAGMENT)?;
                }
                Ok(Draw { decl: d.clone(), index })
            })
            .collect::<Result<_>>()?;
        let targets = Attachments {
            colors: colors.into(),
            depth: depth.cloned(),
            samples,
        };
        Ok(Pass::Draw(
            Raster {
                draws,
                targets,
                cull_front: p.cull_front,
            },
            groups(p.decl, reflected, S::FRAGMENT)?,
        ))
    }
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
