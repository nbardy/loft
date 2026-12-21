//! Frame recording and fixed-step scheduling on a caller-owned encoder.
use crate::{FrameIdentity, Result, Runner, RunnerError, Table, attachments::Target, initialize::TriggerState, interop, schedule::Order, storage};
use loft_abi::AdvanceArgs;
use loft_ir::{Bundle, InstanceId, ModuleId, PassId, TableId, execution::{LoadReport, VIEWPORT_RESIZED, VariantPolicy}};
use loft_std::stepping::{Fused, History};
use std::{collections::BTreeMap, sync::Arc};

pub type ScissorFn<'a> = &'a dyn Fn(u16, ModuleId) -> Option<([u32; 2], u32)>;

/// Split selected full-screen waves at row boundaries. The host opts into
/// intermediate submissions on its own queue, without advancing frame state.
pub struct Bands<'a> {
    pub queue: &'a wgpu::Queue,
    pub rows: std::num::NonZeroU32,
    pub waves: &'a [u16],
    pub healthy: &'a dyn Fn(u16, u32) -> bool,
}

#[derive(Default)]
pub struct FrameOptions<'a> {
    pub uniform: Option<&'a dyn Fn(TableId) -> Vec<u8>>,
    pub timestamps: Option<&'a wgpu::QuerySet>,
    pub timestamp_start: u32,
    pub omit_wave: Option<u16>,
    pub omit_waves: &'a [u16],
    pub bands: Option<Bands<'a>>,
    pub scissors: Option<ScissorFn<'a>>,
    pub camera_cut: bool,
}

#[derive(Default)]
pub struct FrameRecord { pub commands: u32, pub stages: Vec<String>, pub timestamp_required: Vec<bool> }

#[derive(Default)]
pub struct PipelineCreates { pub compute: Vec<(String, f64)>, pub render: Vec<(String, f64)> }

pub fn stage_bound(bundle: &Bundle) -> u32 {
    use loft_ir::{PassDecl, PassRun};
    let variants: BTreeMap<_, _> = bundle.resources.frame.iter().flat_map(|f| &f.variants).copied().collect();
    fn stages(passes: &[PassDecl], template: &impl Fn(PassId) -> Option<TableId>) -> u32 {
        passes.iter().map(|pass| match &pass.run {
            PassRun::PassLoop { max_iters, .. } => {
                let children = loft_std::bundle::children(&pass.run);
                let mut leaves = loft_std::bundle::passes(children).filter(|p| !matches!(p.run, PassRun::PassLoop { .. }));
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
    pub fn load_bundle_for_frame(&mut self, bundle: &Bundle, color: &wgpu::TextureView, depth: Option<&wgpu::TextureView>) -> Result<InstanceId> {
        self.load_bundle_for_frame_with_policy(bundle, color, depth, VariantPolicy::Fastest).map(|r| r.instance)
    }

    pub fn load_bundle_for_frame_with_policy(&mut self, bundle: &Bundle, color: &wgpu::TextureView, depth: Option<&wgpu::TextureView>, policy: VariantPolicy) -> Result<LoadReport> {
        self.load(bundle, Some(Target { color, depth, caps: self.caps }), BTreeMap::new(), policy)
    }

    pub fn resize(&mut self, inst: InstanceId, width: u32, height: u32) -> Result<()> {
        let device = Arc::clone(&self.device);
        if width == 0 || height == 0 || width.max(height) > device.limits().max_texture_dimension_2d { return Err(RunnerError::Capacity); }
        let instance = self.instance(inst)?;
        let view_targets = instance.execution.view_targets.clone();
        if view_targets.is_empty() {
            if instance.viewport != [width, height] { (instance.viewport, instance.pending_flags) = ([width, height], instance.pending_flags | VIEWPORT_RESIZED); }
            return Ok(());
        }
        let targets: Vec<_> = view_targets.iter().map(|vt| {
            let ext = vt.scaled_extent(width, height);
            let t = instance.tables.get(&vt.table).ok_or(RunnerError::UnknownResource)?;
            storage::validate_table_image_resize(&device, t, ext)?;
            Ok((vt.table, ext))
        }).collect::<Result<_>>()?;
        let epoch = interop::next_epoch(instance.resource_epoch)?;
        for (tid, [tw, th]) in targets {
            let t = instance.tables.get_mut(&tid).ok_or(RunnerError::UnknownResource)?;
            storage::recreate_table_image(&device, t, Some([tw, th]))?;
            if let Some(d) = instance.decl.resources.textures.iter_mut().find(|d| d.table == tid) { d.extent = [tw, th, 1]; }
            (t.epoch, t.content_epoch) = (epoch, t.content_epoch.saturating_add(1));
        }
        (instance.viewport, instance.resource_epoch) = ([width, height], epoch);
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
        self.instance(id)?.record_load_bakes(&device, enc, timer)
    }

    pub fn image(&self, id: InstanceId, name: &str) -> Option<Arc<wgpu::Texture>> {
        let inst = self.instances.get(id.0 as usize)?;
        let t = inst.tables.get(inst.initializers.images.get(name)?)?;
        t.resource.texture_slot(usize::from(t.parity))
    }

    pub fn pipeline_creates(&mut self, id: InstanceId) -> Result<&PipelineCreates> { Ok(&self.instance(id)?.compute.creates) }

    pub fn encode_frame(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, view: &wgpu::TextureView, time: f64, options: FrameOptions<'_>) -> Result<FrameRecord> {
        self.record_frame(id, enc, view, None, time, AdvanceArgs::DT, options)
    }

    pub fn encode_compute(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, time: f64, options: FrameOptions<'_>) -> Result<FrameRecord> {
        let device = Arc::clone(&self.device);
        let clock = Clock { id, time, dt: AdvanceArgs::DT, to: (time * 120.).round() as u32, keep: 0, timer: None };
        self.instance(id)?.record_frame(&device, enc, clock, None, options)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn record_frame(&mut self, id: InstanceId, enc: &mut wgpu::CommandEncoder, color: &wgpu::TextureView, depth: Option<&wgpu::TextureView>, time: f64, dt: f32, options: FrameOptions<'_>) -> Result<FrameRecord> {
        let (device, caps) = (Arc::clone(&self.device), self.caps);
        let clock = Clock { id, time, dt, to: (time * 120.).round() as u32, keep: 0, timer: None };
        self.instance(id)?.record_frame(&device, enc, clock, Some(&Target { color, depth, caps }), options)
    }

    pub fn encode_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, target: &wgpu::TextureView, depth: Option<&wgpu::TextureView>, time_s: f64, dt_s: f32) -> Result<FrameIdentity> {
        self.record_frame(id, encoder, target, depth, time_s, dt_s, Default::default())?;
        Ok(FrameIdentity { instance: id, resource_epoch: self.instance(id)?.resource_epoch, time_s })
    }

    pub fn advance_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32) -> Result<()> { self.advance(id, encoder, to, keep, None) }
    pub fn advance_timed_into(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32, timer: &wgpu::QuerySet) -> Result<()> { self.advance(id, encoder, to, keep, Some(timer)) }

    fn advance(&mut self, id: InstanceId, encoder: &mut wgpu::CommandEncoder, to: u32, keep: u32, timer: Option<&wgpu::QuerySet>) -> Result<()> {
        let device = Arc::clone(&self.device);
        let clock = Clock { id, time: f64::from(to) / 120., dt: AdvanceArgs::DT, to, keep, timer };
        self.instance(id)?.record_frame(&device, encoder, clock, None, FrameOptions::default()).map(|_| ())
    }

    pub fn restore_checkpoint(&mut self, id: InstanceId, tick: u32) -> Result<()> {
        let (device, queue) = (Arc::clone(&self.device), Arc::clone(&self.queue));
        let inst = self.instance(id)?;
        let state = inst.decl.state.as_ref().ok_or(RunnerError::UnknownResource)?.table;
        let (slot, live) = (&inst.checkpoints[inst.history.checkpoint(tick)?], inst.tables[&state].bytes()?);
        let mut encoder = device.create_command_encoder(&Default::default());
        encoder.copy_buffer_to_buffer(slot, 0, live, 0, Some(live.size()));
        queue.submit([encoder.finish()]);
        inst.history.restored(tick, |id| inst.compute.fused(id).is_some_and(|f| f.rows == state));
        Ok(())
    }
}

pub(crate) fn check_fused(fused: &Fused, id: PassId, tables: &BTreeMap<TableId, Table>, to: u32, history: &mut History, limit: u32) -> Result<()> {
    let (table, args) = (&tables[&fused.rows], tables[&fused.args.resource].bytes()?);
    table.bytes()?;
    if args.size() < 24 || !args.usage().contains(wgpu::BufferUsages::COPY_DST)
        || table.active.div_ceil(fused.workgroup) > limit || history.seek(id, table.active).iter().any(|&tick| tick > to)
    { return Err(RunnerError::Capacity); }
    Ok(())
}

#[derive(Clone, Copy)]
pub(crate) struct Clock<'a> { pub id: InstanceId, pub time: f64, pub dt: f32, pub to: u32, pub keep: u32, pub timer: Option<&'a wgpu::QuerySet> }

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
