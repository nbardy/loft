//! The linked plan: one structural reading of a bundle, with no compiler, device or shader parser.
//!
//! Native, the browser and inspection tools all read a bundle through [`link`]. Each then adds only what needs its
//! own inputs: naga reflection and device limits on a GPU host, or the web-baseline projection in the browser.
//! Design: `agent_notes/2026-11-20_v1/design/metaengine.md` §4. Interface frozen for the slices in §5.1.
use crate::bundle::passes;
use loft_ir::execution::{self, DESCRIPTOR, Execution};
use loft_ir::*;
use std::collections::{BTreeMap, BTreeSet};

/// The bundle's passes in execution order.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Step {
    Run(PassId),
    Repeat(u32, Vec<Step>),
}

/// When a pass runs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Stage {
    /// Every frame, in step order.
    Frame,
    /// Once, after loading.
    Load,
    /// When one of these parameter words changes.
    Dirty(Vec<usize>),
    /// Once per due tick of the 120 Hz motion clock, before the frame's passes.
    Tick,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IndexWidth {
    U16,
    U32,
}

/// One declared binding of a pass, with its buffer view when the descriptor narrows it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Slot {
    pub group: u8,
    pub binding: u32,
    pub table: TableId,
    pub access: BindAccess,
    /// Byte offset and size inside the table.
    pub view: Option<(u64, u64)>,
}

pub enum Work<'b> {
    Dispatch { module: ModuleId, entry: &'b str, extent: &'b DispatchExtent },
    Ticks { module: ModuleId, entry: &'b str, instances: TableId, max_ticks: u32, det: bool },
    Draws {
        draws: &'b [IndirectDraw],
        /// Per draw, the index table's width when it has one.
        index: Vec<Option<IndexWidth>>,
        colors: &'b [TargetDesc],
        depth: Option<&'b DepthDesc>,
        samples: u8,
    },
    Mips(TableId),
}

pub struct LinkedPass<'b> {
    pub decl: &'b PassDecl,
    pub slots: Vec<Slot>,
    pub work: Work<'b>,
    pub stage: Stage,
    pub cull_front: bool,
    /// Blend into the target instead of replacing it.
    pub additive: bool,
}

pub struct Linked<'b> {
    pub bundle: &'b Bundle,
    /// The decoded execution descriptor; empty when the bundle has none.
    pub execution: Execution,
    pub steps: Vec<Step>,
    pub passes: BTreeMap<PassId, LinkedPass<'b>>,
}

/// Why a bundle cannot run. Each refusal names what it refuses.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LinkError {
    DuplicatePass(PassId),
    DuplicateModule(ModuleId),
    /// Only WGSL modules run on the present hosts.
    ModuleTarget(ModuleId),
    UnknownModule { pass: PassId, module: ModuleId },
    UnknownTable { pass: PassId, table: TableId },
    /// The binding's group is not the one its access requires.
    BindingGroup { pass: PassId, group: u8, binding: u32 },
    DuplicateSlot { pass: PassId, group: u8, binding: u32 },
    /// A zero workgroup width or an unaligned indirect offset.
    Extent(PassId),
    /// Vertex attributes need a layout; draws pull vertices from storage.
    VertexAttributes(PassId),
    DrawOffset(PassId),
    IndexFormat { pass: PassId, table: TableId },
    /// A raster pass with no target, or a sample count other than 1 or 4.
    Targets(PassId),
    /// A loop that stops on a buffer condition needs shader lowering no host has.
    ConditionalLoop(PassId),
    /// The execution descriptor does not decode, or appears twice.
    Descriptor,
    /// An initializer with no passes, or one naming a pass that is missing, repeated or not a compute/mips pass.
    Initializer(String),
    /// An additive or culled pass that does not exist.
    UnknownPass(PassId),
    /// A buffer view repeated, or on a slot its pass does not bind.
    View { pass: PassId, group: u8, binding: u32 },
}

/// Validate the bundle's structure and lay out its plan once.
pub fn link(b: &Bundle) -> Result<Linked<'_>, LinkError> {
    let mut descriptors = b.tables.iter().filter(|t| t.id == DESCRIPTOR);
    let execution = match (descriptors.next(), descriptors.next()) {
        (None, _) => Execution::default(),
        (Some(t), None) => Execution::read(t).ok_or(LinkError::Descriptor)?,
        (Some(_), Some(_)) => return Err(LinkError::Descriptor),
    };
    let tables: BTreeMap<TableId, &TableDecl> =
        b.tables.iter().filter(|t| t.id != DESCRIPTOR).map(|t| (t.id, t)).collect();
    let mut modules = BTreeSet::new();
    for m in &b.modules {
        if !modules.insert(m.id) {
            return Err(LinkError::DuplicateModule(m.id));
        }
        if m.target != ShaderTarget::Wgsl {
            return Err(LinkError::ModuleTarget(m.id));
        }
    }
    let mut ids = BTreeSet::new();
    if let Some(p) = passes(&b.passes).find(|p| !ids.insert(p.id)) {
        return Err(LinkError::DuplicatePass(p.id));
    }
    for &id in b.resources.cull_front.iter().chain(&execution.additive) {
        if !ids.contains(&id) {
            return Err(LinkError::UnknownPass(id));
        }
    }
    let stages = stages(b, &execution)?;
    let mut views = BTreeMap::new();
    for v in &execution.ranges {
        if views.insert((v.pass, v.group, v.slot), (v.offset, v.size)).is_some() {
            return Err(LinkError::View { pass: v.pass, group: v.group, binding: v.slot });
        }
    }
    let mut linker = Linker { b, tables, modules, views, stages, execution: &execution, passes: BTreeMap::new() };
    let steps = b.passes.iter().map(|p| linker.pass(p)).collect::<Result<Vec<_>, _>>()?;
    if let Some(&(pass, group, binding)) = linker.views.keys().next() {
        return Err(LinkError::View { pass, group, binding });
    }
    let passes = linker.passes;
    Ok(Linked { bundle: b, execution, steps, passes })
}

/// Initializers name top-level passes, each at most once: a compute or mips pass, or, on the tick clock, a loop of
/// them.
fn stages(b: &Bundle, exec: &Execution) -> Result<BTreeMap<PassId, Stage>, LinkError> {
    let mut out = BTreeMap::new();
    for init in &exec.initializers {
        let stage = match &init.clock {
            execution::Clock::Load => Stage::Load,
            execution::Clock::Dirty(words) => Stage::Dirty(words.clone()),
            execution::Clock::Tick => Stage::Tick,
        };
        let refused = || LinkError::Initializer(init.name.clone());
        if init.passes.is_empty() {
            return Err(refused());
        }
        for &id in &init.passes {
            let Some(named) = b.passes.iter().find(|p| p.id == id) else { return Err(refused()) };
            if !stage_pass(named, &stage, &mut out) {
                return Err(refused());
            }
        }
    }
    Ok(out)
}

/// Give `p` its stage. `repeat(n) on tick { … }` (metaengine §1c) names a loop, and every pass inside it takes the
/// loop's stage: the first S0 draft staged only top-level passes, so that example could not be linked at all.
/// Load and dirty initializers still name single passes, which is all the present runner executes for them.
fn stage_pass(p: &PassDecl, stage: &Stage, out: &mut BTreeMap<PassId, Stage>) -> bool {
    match &p.run {
        PassRun::Compute { .. } | PassRun::GenerateMips { .. } => out.insert(p.id, stage.clone()).is_none(),
        PassRun::PassLoop { body, .. } if matches!(stage, Stage::Tick) => {
            body.iter().all(|child| stage_pass(child, stage, out))
        }
        _ => false,
    }
}

struct Linker<'b, 'e> {
    b: &'b Bundle,
    tables: BTreeMap<TableId, &'b TableDecl>,
    modules: BTreeSet<ModuleId>,
    views: BTreeMap<(PassId, u8, u32), (u64, u64)>,
    stages: BTreeMap<PassId, Stage>,
    execution: &'e Execution,
    passes: BTreeMap<PassId, LinkedPass<'b>>,
}

impl<'b> Linker<'b, '_> {
    fn pass(&mut self, p: &'b PassDecl) -> Result<Step, LinkError> {
        let slots = self.slots(p)?;
        let work = match &p.run {
            PassRun::Compute { module, entry, dispatch } => {
                self.module(p, *module)?;
                let valid = match dispatch {
                    DispatchExtent::Fixed(_) => true,
                    DispatchExtent::FromRowCount { table, workgroup_x } => {
                        self.table(p, *table)?;
                        *workgroup_x > 0
                    }
                    DispatchExtent::Indirect { buf, offset_bytes } => {
                        self.table(p, *buf)?;
                        offset_bytes.is_multiple_of(4)
                    }
                };
                if !valid {
                    return Err(LinkError::Extent(p.id));
                }
                Work::Dispatch { module: *module, entry, extent: dispatch }
            }
            PassRun::ComputeFusedTicks { module, entry, max_ticks, instances } => {
                self.ticks(p, *module, *instances)?;
                Work::Ticks { module: *module, entry, instances: *instances, max_ticks: *max_ticks, det: true }
            }
            PassRun::ComputeNonDetTicks { module, entry, max_ticks, instances } => {
                self.ticks(p, *module, *instances)?;
                Work::Ticks { module: *module, entry, instances: *instances, max_ticks: *max_ticks, det: false }
            }
            PassRun::RenderBundle { draws, color_targets, depth, msaa } => {
                if (color_targets.is_empty() && depth.is_none()) || !matches!(msaa, 1 | 4) {
                    return Err(LinkError::Targets(p.id));
                }
                for t in color_targets.iter().map(|t| t.table).chain(depth.iter().map(|d| d.table)) {
                    self.table(p, t)?;
                }
                let index = draws.iter().map(|d| self.draw(p, d)).collect::<Result<_, _>>()?;
                Work::Draws { draws, index, colors: color_targets, depth: depth.as_ref(), samples: *msaa }
            }
            PassRun::PassLoop { max_iters, cond_buf, body } => {
                if cond_buf.is_some() {
                    return Err(LinkError::ConditionalLoop(p.id));
                }
                let body = body.iter().map(|child| self.pass(child)).collect::<Result<_, _>>()?;
                return Ok(Step::Repeat(*max_iters, body));
            }
            PassRun::GenerateMips { texture } => {
                self.table(p, *texture)?;
                Work::Mips(*texture)
            }
        };
        let stage = self.stages.get(&p.id).cloned().unwrap_or(Stage::Frame);
        let cull_front = self.b.resources.cull_front.contains(&p.id);
        let additive = self.execution.additive.contains(&p.id);
        self.passes.insert(p.id, LinkedPass { decl: p, slots, work, stage, cull_front, additive });
        Ok(Step::Run(p.id))
    }

    fn slots(&mut self, p: &PassDecl) -> Result<Vec<Slot>, LinkError> {
        let mut seen = BTreeSet::new();
        let mut slots = Vec::with_capacity(p.bindings.len());
        for x in p.bindings.iter() {
            if x.group != x.access.group() {
                return Err(LinkError::BindingGroup { pass: p.id, group: x.group, binding: x.slot });
            }
            if !seen.insert((x.group, x.slot)) {
                return Err(LinkError::DuplicateSlot { pass: p.id, group: x.group, binding: x.slot });
            }
            self.table(p, x.resource)?;
            let view = self.views.remove(&(p.id, x.group, x.slot));
            slots.push(Slot { group: x.group, binding: x.slot, table: x.resource, access: x.access, view });
        }
        Ok(slots)
    }

    fn ticks(&self, p: &PassDecl, module: ModuleId, instances: TableId) -> Result<(), LinkError> {
        self.module(p, module)?;
        self.table(p, instances)
    }

    fn draw(&self, p: &PassDecl, d: &IndirectDraw) -> Result<Option<IndexWidth>, LinkError> {
        if d.vertex.is_some() {
            return Err(LinkError::VertexAttributes(p.id));
        }
        self.module(p, d.module)?;
        self.table(p, d.args)?;
        if !d.offset_bytes.is_multiple_of(4) {
            return Err(LinkError::DrawOffset(p.id));
        }
        d.index
            .map(|id| match (self.tables.get(&id).map(|t| (t.format, t.stride_bytes)), id) {
                (Some((ElemFormat::U16, 4)), _) => Ok(IndexWidth::U16),
                (Some((ElemFormat::U32, 4)), _) => Ok(IndexWidth::U32),
                (Some(_), table) => Err(LinkError::IndexFormat { pass: p.id, table }),
                (None, table) => Err(LinkError::UnknownTable { pass: p.id, table }),
            })
            .transpose()
    }

    fn module(&self, p: &PassDecl, module: ModuleId) -> Result<(), LinkError> {
        if self.modules.contains(&module) { Ok(()) } else { Err(LinkError::UnknownModule { pass: p.id, module }) }
    }

    fn table(&self, p: &PassDecl, table: TableId) -> Result<(), LinkError> {
        if self.tables.contains_key(&table) { Ok(()) } else { Err(LinkError::UnknownTable { pass: p.id, table }) }
    }
}
