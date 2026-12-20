//! Frame recording and fixed-step scheduling on a caller-owned encoder.
use crate::{FrameIdentity, Result, Runner, RunnerError, Table, attachments::Target, initialize::TriggerState, interop, schedule::Order, storage};
use loft_abi::AdvanceArgs;
use loft_ir::{Bundle, InstanceId, ModuleId, PassId, TableId, execution::{LoadReport, VIEWPORT_RESIZED, VariantPolicy}};
use loft_std::stepping::{Fused, History};
use std::{collections::BTreeMap, sync::Arc};

pub type ScissorFn<'a> = &'a dyn Fn(u16, ModuleId) -> Option<([u32; 2], u32)>;

#[derive(Default)]
pub struct FrameOptions<'a> {
    pub uniform: Option<&'a dyn Fn(TableId) -> Vec<u8>>,
    pub timestamps: Option<&'a wgpu::QuerySet>,
    pub timestamp_start: u32,
    /// Omit a prepared wave whose output the submitting host has kept valid.
    pub omit_wave: Option<u16>,
    /// Additional waves with retained outputs. Each omitted wave leaves its attachments intact.
    pub omit_waves: &'a [u16],
    pub scissors: Option<ScissorFn<'a>>,
    /// Signal a camera discontinuity / scene cut (`CAM_FLAG_CUT`), resetting `reset_on_cut` persistent targets.
    pub camera_cut: bool,
}

#[derive(Default)]
pub struct FrameRecord {
    pub commands: u32,
    pub stages: Vec<String>,
    /// One entry per encoded timestamp pair; false only for known empty work.
    pub timestamp_required: Vec<bool>,
}

#[derive(Default)]
pub struct PipelineCreates { pub compute: Vec<(String, f64)>, pub render: Vec<(String, f64)> }

/// Upper bound on frame timestamp pairs. Ordinary compute dispatches in one wave
/// share a pass as long as they use the same frame template.
pub fn stage_bound(bundle: &Bundle) -> u32 {
    use loft_ir::{PassDecl, PassRun};
    let variants: BTreeMap<_, _> = bundle.resources.frame.iter().flat_map(|f| &f.variants).copied().collect();
    fn stages(passes: &[PassDecl], template: &impl Fn(PassId) -> Option<TableId>) -> u32 {
        passes.iter().map(|pass| match &pass.run {
            PassRun::PassLoop { max_iters, .. } => {
                let children = loft_std::bundle::children(&pass.run);
                let mut leaves = loft_std::bundle::passes(children).filter(|p| !matches!(p.run, PassRun::PassLoop { .. }));
                // A pure-compute PassLoop records as one `Pass::ComputeLoop` consuming 1 timestamp pair.
                if let Some(first) = leaves.next() && matches!(first.run, PassRun::Compute { .. })
                    && leaves.all(|p| matches!(p.run, PassRun::Compute { .. }) && template(p.id) == template(first.id))
                { 1 } else { stages(children, template).saturating_mul(*max_iters) }
            }
            PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } => 0,
            PassRun::Compute { .. } | PassRun::RenderBundle { .. } | PassRun::GenerateMips { .. } => 1,
        }).fold(0, u32::saturating_add)
    }
    stages(&bundle.passes, &|id| variants.get(&id).copied().or_else(|| bundle.resources.frame.as_ref().map(|f| f.main)))
}

impl Runner {
    /// Prepare all cold pipeline misses together when the host already has its attachments.
    pub fn load_bundle_for_frame(&mut self, bundle: &Bundle, color: &wgpu::TextureView, depth: Option<&wgpu::TextureView>) -> Result<InstanceId> {
        self.load(bundle, Some(Target { color, depth, caps: self.caps }), BTreeMap::new(), VariantPolicy::Fastest).map(|r| r.instance)
    }

    /// Prepare a bundle for frame rendering under an explicit `VariantPolicy`, returning the full `LoadReport`.
    pub fn load_bundle_for_frame_with_policy(
        &mut self,
        bundle: &Bundle,
        color: &wgpu::TextureView,
        depth: Option<&wgpu::TextureView>,
        policy: VariantPolicy,
    ) -> Result<LoadReport> {
        self.load(bundle, Some(Target { color, depth, caps: self.caps }), BTreeMap::new(), policy)
    }

    /// Resize all viewport-scaled `ViewTarget` resources for `inst` to `(width, height)`, zeroing them
    /// while preserving all `Static` tables and fixed-size targets, bumping `resource_epoch`, and setting
    /// the `VIEWPORT_RESIZED` flag bit for the next frame.
    pub fn resize(&mut self, inst: InstanceId, width: u32, height: u32) -> Result<()> {
        let device = Arc::clone(&self.device);
        let limits = device.limits();
        if width == 0 || height == 0 || width.max(height) > limits.max_texture_dimension_2d {
            return Err(RunnerError::Capacity);
        }
        let instance = self.instance(inst)?;
        let view_targets = instance.execution.view_targets.clone();
        if view_targets.is_empty() {
            if instance.viewport != [width, height] {
                instance.viewport = [width, height];
                instance.pending_flags |= VIEWPORT_RESIZED;
            }
            return Ok(());
        }
        let epoch = interop::next_epoch(instance.resource_epoch)?;
        for vt in view_targets {
            let [tw, th] = vt.scaled_extent(width, height);
            let t = instance.tables.get_mut(&vt.table).ok_or(RunnerError::UnknownResource)?;
            match &t.resource {
                interop::Resource::Attachment(_, desc) => {
                    let mut desc = *desc;
                    desc.extent = [tw, th, 1];
                    t.resource = storage::recreate_attachment(&device, desc, false)?;
                }
                interop::Resource::PingPongAttachment(_, desc) => {
                    let mut desc = *desc;
                    desc.extent = [tw, th, 1];
                    t.resource = storage::recreate_attachment(&device, desc, true)?;
                    t.parity = 0;
                }
                interop::Resource::Texture(interop::TextureBinding::Bound(contract, _)) => {
                    let mut c = *contract;
                    c.0.size.width = tw;
                    c.0.size.height = th;
                    let tex = Arc::new(device.create_texture(&wgpu::TextureDescriptor {
                        label: None, size: c.0.size, mip_level_count: c.0.mips,
                        sample_count: c.0.samples, dimension: c.0.dim, format: c.0.format,
                        usage: c.1, view_formats: &[],
                    }));
                    t.resource = interop::Resource::Texture(interop::TextureBinding::Bound(c, tex));
                }
                interop::Resource::Buffer(_) | interop::Resource::PingPongBuffer(_) | interop::Resource::SlabBuffer { .. }
                | interop::Resource::Texture(interop::TextureBinding::Vacant | interop::TextureBinding::Declared(_))
                | interop::Resource::Sampler(_) | interop::Resource::AccelerationStructure(_)
                | interop::Resource::VacantAccelerationStructure | interop::Resource::HostAttachment => {}
            }
            if let Some(decl_tex) = instance.decl.resources.textures.iter_mut().find(|d| d.table == vt.table) {
                decl_tex.extent = [tw, th, 1];
            }
            t.epoch = epoch;
            t.content_epoch = t.content_epoch.saturating_add(1);
        }
        instance.viewport = [width, height];
        instance.resource_epoch = epoch;
        instance.pending_flags |= VIEWPORT_RESIZED;
        Ok(())
    }

    pub fn prepare_frame(&mut self, id: InstanceId, view: &wgpu::TextureView) -> Result<()> {
        let (device, caps) = (Arc::clone(&self.device), self.caps);
        self.instance(id)?.prepare(&device, Some(&Target { color: view, depth: None, caps }), 0)
    }

    pub fn load_stage_count(&mut self, id: InstanceId) -> Result<u32> {
        Ok(self.instance(id)?.initializers.triggers.iter()
            .filter(|g| g.load_bake_eligible && matches!(g.state, TriggerState::Load { done: false }))
            .map(|g| g.passes.len() as u32).sum())
    }

    pub fn encode_load(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, timer: Option<&wgpu::QuerySet>) -> Result<FrameRecord> {
        let device = Arc::clone(&self.device);
        self.instance(id)?.record_initializers(&device, enc, timer, true)
    }

    pub fn image(&self, id: InstanceId, name: &str) -> Option<Arc<wgpu::Texture>> {
        let inst = self.instances.get(id.0 as usize)?;
        let t = inst.tables.get(inst.initializers.images.get(name)?)?;
        t.resource.texture_slot(usize::from(t.parity))
    }

    pub fn pipeline_creates(&mut self, id: InstanceId) -> Result<&PipelineCreates> {
        Ok(&self.instance(id)?.compute.creates)
    }

    pub fn encode_frame(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, view: &wgpu::TextureView,
        time: f64, options: FrameOptions<'_>) -> Result<FrameRecord> {
        self.record_frame(id, enc, view, None, time, AdvanceArgs::DT, options)
    }

    /// Record a compute schedule without a host render attachment.
    pub fn encode_compute(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, time: f64,
        options: FrameOptions<'_>) -> Result<FrameRecord> {
        let device = Arc::clone(&self.device);
        let clock = Clock { id, time, dt: AdvanceArgs::DT, to: (time * 120.).round() as u32, keep: 0, timer: None };
        self.instance(id)?.record_frame(&device, enc, clock, None, options)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn record_frame(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, color: &wgpu::TextureView,
        depth: Option<&wgpu::TextureView>, time: f64, dt: f32, options: FrameOptions<'_>) -> Result<FrameRecord> {
        let (device, caps) = (Arc::clone(&self.device), self.caps);
        let clock = Clock { id, time, dt, to: (time * 120.).round() as u32, keep: 0, timer: None };
        self.instance(id)?.record_frame(&device, enc, clock, Some(&Target { color, depth, caps }), options)
    }

    /// Record the bundle into the caller's encoder without submitting it.
    ///
    /// Render passes share one caller color attachment and optional depth attachment.
    /// Use 2D renderable views in their textures' base formats with the sample count
    /// and depth convention supplied at attachment. Shader outputs must use that
    /// depth convention. The caller initializes and, for MSAA, resolves the views.
    pub fn encode_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, target: &wgpu::TextureView,
                       depth: Option<&wgpu::TextureView>, time_s: f64, dt_s: f32) -> Result<FrameIdentity> {
        self.record_frame(id, encoder, target, depth, time_s, dt_s, Default::default())?;
        Ok(FrameIdentity { instance: id, resource_epoch: self.instance(id)?.resource_epoch, time_s })
    }

    /// Encode the fixed-step passes up to an absolute tick. The caller submits the encoder in order.
    pub fn advance_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32) -> Result<()> {
        self.advance(id, encoder, to, keep, None)
    }

    /// Record an advance and stamp the first compute start and the final compute end at queries 0 and 1.
    pub fn advance_timed_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32, timer: &wgpu::QuerySet) -> Result<()> {
        self.advance(id, encoder, to, keep, Some(timer))
    }

    fn advance(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32, timer: Option<&wgpu::QuerySet>) -> Result<()> {
        let device = Arc::clone(&self.device);
        let clock = Clock { id, time: f64::from(to) / 120., dt: AdvanceArgs::DT, to, keep, timer };
        self.instance(id)?.record_frame(&device, encoder, clock, None, FrameOptions::default()).map(|_| ())
    }

    /// Restore an exact retained tick for the declared state table.
    pub fn restore_checkpoint(&mut self, id: InstanceId, tick: u32) -> Result<()> {
        let (device, queue) = (Arc::clone(&self.device), Arc::clone(&self.queue));
        let inst = self.instance(id)?;
        let state = inst.decl.state.as_ref().ok_or(RunnerError::UnknownResource)?.table;
        let slot = &inst.checkpoints[inst.history.checkpoint(tick)?];
        let live = inst.tables[&state].bytes()?;
        let mut encoder = device.create_command_encoder(&Default::default());
        encoder.copy_buffer_to_buffer(slot, 0, live, 0, Some(live.size()));
        queue.submit([encoder.finish()]);
        inst.history.restored(tick, |id| inst.compute.fused(id).is_some_and(|f| f.rows == state));
        Ok(())
    }
}

pub(crate) fn check_fused(fused: &Fused, id: PassId, tables: &BTreeMap<TableId, Table>, to: u32, history: &mut History, limit: u32) -> Result<()> {
    let table = &tables[&fused.rows];
    let args = tables[&fused.args.resource].bytes()?;
    table.bytes()?;
    if args.size() < 24 || !args.usage().contains(wgpu::BufferUsages::COPY_DST)
        || table.active.div_ceil(fused.workgroup) > limit
        || history.seek(id, table.active).iter().any(|&tick| tick > to)
    {
        return Err(RunnerError::Capacity);
    }
    Ok(())
}

#[derive(Clone, Copy)]
pub(crate) struct Clock<'a> {
    pub id: InstanceId, pub time: f64, pub dt: f32, pub to: u32, pub keep: u32, pub timer: Option<&'a wgpu::QuerySet>,
}

impl Clock<'_> {
    pub fn validate(&self, order: &[Order], active: impl Fn(PassId) -> bool) -> Result<()> {
        if let Some(timer) = self.timer {
            let ids = match order {
                [Order::Run(id)] => std::slice::from_ref(id),
                [Order::Lockstep(ids)] => ids.as_slice(),
                _ => return Err(RunnerError::Unsupported("timed advance requires one fixed-step pass or lockstep group")),
            };
            if !ids.iter().copied().all(active) { return Err(RunnerError::Unsupported("timed advance requires active fixed-step rows")); }
            if !matches!(timer.ty(), wgpu::QueryType::Timestamp) || timer.count() < 2 { return Err(RunnerError::AbiMismatch); }
        }
        Ok(())
    }
}
