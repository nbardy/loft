//! Execution on a caller-owned device.
pub mod attachments;
pub mod bindings;
pub mod command;
mod embed;
mod encode;
pub mod frame;
mod initialize;
pub mod interop;
pub mod mips;
pub mod outbox;
pub mod pick;
pub mod ray_query;
pub mod readback;
pub mod schedule;
pub mod storage;

pub use interop::{TableInfo, render_bundle_stale};
pub use loft_format::{bundle, replay};
pub use loft_ir::execution::{LoadReport, SelectedVariant, VariantPolicy};
pub use loft_std::error::{Result, RunnerError};
pub use outbox as events;
pub use readback::{ReadbackFormat, ReadbackFrame, ReadbackRing, read_buffer, read_buffer_f32, read_texture};
pub use schedule::{device_gpu_features, wgpu_features_to_gpu_features};

use interop::Resource;
use loft_ir::*;
use loft_std::stepping::History;
use std::{collections::{BTreeMap, BTreeSet}, sync::Arc};

pub struct Runner {
    device: Arc<wgpu::Device>,
    queue: Arc<wgpu::Queue>,
    pub caps: HostCaps,
    adapter: Option<wgpu::Adapter>,
    pipeline_cache: Option<wgpu::PipelineCache>,
    pipeline_clock: Option<fn() -> std::time::Duration>,
    instances: Vec<Instance>,
}

#[derive(Debug, PartialEq)]
pub struct FrameIdentity { pub instance: InstanceId, pub resource_epoch: u64, pub time_s: f64 }

pub(crate) struct Table {
    pub(crate) decl: TableDecl,
    pub(crate) resource: Resource,
    pub(crate) active: u32,
    pub(crate) epoch: u64,
    pub(crate) content_epoch: u64,
    pub(crate) parity: u8,
}

struct Instance {
    tables: BTreeMap<TableId, Table>,
    decl: Bundle,
    execution: execution::Execution,
    resource_epoch: u64,
    viewport: [u32; 2],
    pending_flags: u32,
    frame_idx: u64,
    last_camera_bytes: Option<[u8; 140]>,
    load_report: LoadReport,
    inactive_passes: BTreeSet<PassId>,
    checkpoints: Vec<Arc<wgpu::Buffer>>,
    history: History,
    uploads: wgpu::util::StagingBelt,
    outbox: Option<events::Outbox>,
    pick_source: Option<pick::Source>,
    compute: encode::ComputeCache,
    initializers: initialize::Initializers,
}
impl std::ops::Deref for Table {
    type Target = Resource;
    fn deref(&self) -> &Resource { &self.resource }
}
impl Table {
    fn set_active(&mut self, n: u32) -> Result<()> {
        if n > self.decl.capacity { return Err(RunnerError::Capacity); }
        self.active = n;
        self.mark_content_dirty();
        Ok(())
    }

    pub(crate) fn attachment_for_write(&self, is_write: bool) -> Option<(&wgpu::TextureView, TextureDecl)> {
        let slot = if is_write { usize::from(self.parity ^ 1) } else { usize::from(self.parity) };
        self.resource.attachment_slot(slot)
    }

    fn write(&mut self, queue: &wgpu::Queue, offset: u64, bytes: &[u8]) -> Result<()> {
        let alignment = wgpu::COPY_BUFFER_ALIGNMENT;
        if !offset.is_multiple_of(alignment) || !(bytes.len() as u64).is_multiple_of(alignment) {
            return Err(RunnerError::AbiMismatch);
        }
        let capacity = u64::from(self.decl.stride_bytes) * u64::from(self.decl.capacity);
        let end = offset.checked_add(bytes.len() as u64).ok_or(RunnerError::Capacity)?;
        match &self.resource {
            Resource::Buffer(Some(buffer)) => {
                if end > capacity.min(buffer.size()) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    if !buffer.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                    queue.write_buffer(buffer, offset, bytes);
                }
            }
            Resource::PingPongBuffer(bufs) => {
                let buffer = &bufs[usize::from(self.parity) & 1];
                if end > capacity.min(buffer.size()) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    if !buffer.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                    queue.write_buffer(buffer, offset, bytes);
                }
            }
            Resource::SlabBuffer { slabs, slab_size, total_size } => {
                if end > capacity.min(*total_size) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    let mut pos = offset;
                    let mut src_off = 0usize;
                    while src_off < bytes.len() {
                        let slab_idx = (pos / *slab_size) as usize;
                        let local_off = pos % *slab_size;
                        let slab = slabs.get(slab_idx).ok_or(RunnerError::Capacity)?;
                        if !slab.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                        let chunk = ((*slab_size - local_off) as usize).min(bytes.len() - src_off);
                        queue.write_buffer(slab, local_off, &bytes[src_off..src_off + chunk]);
                        pos += chunk as u64;
                        src_off += chunk;
                    }
                }
            }
            Resource::Buffer(None) | Resource::Texture(_) | Resource::Attachment(..) | Resource::PingPongAttachment(..)
            | Resource::Sampler(_) | Resource::AccelerationStructure(_) | Resource::VacantAccelerationStructure
            | Resource::HostAttachment => return Err(RunnerError::AbiMismatch),
        }
        self.mark_content_dirty();
        Ok(())
    }

    fn stage(
        &mut self,
        belt: &mut wgpu::util::StagingBelt,
        enc: &mut wgpu::CommandEncoder,
        offset: u64,
        bytes: &[u8],
    ) -> Result<()> {
        let alignment = wgpu::COPY_BUFFER_ALIGNMENT;
        if !offset.is_multiple_of(alignment) || !(bytes.len() as u64).is_multiple_of(alignment) {
            return Err(RunnerError::AbiMismatch);
        }
        let capacity = u64::from(self.decl.stride_bytes) * u64::from(self.decl.capacity);
        let end = offset.checked_add(bytes.len() as u64).ok_or(RunnerError::Capacity)?;
        match &self.resource {
            Resource::Buffer(Some(buffer)) => {
                if end > capacity.min(buffer.size()) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    if !buffer.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                    encode::upload(belt, enc, bytes, buffer, offset);
                }
            }
            Resource::PingPongBuffer(bufs) => {
                let buffer = &bufs[usize::from(self.parity) & 1];
                if end > capacity.min(buffer.size()) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    if !buffer.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                    encode::upload(belt, enc, bytes, buffer, offset);
                }
            }
            Resource::SlabBuffer { slabs, slab_size, total_size } => {
                if end > capacity.min(*total_size) { return Err(RunnerError::Capacity); }
                if !bytes.is_empty() {
                    let mut pos = offset;
                    let mut src_off = 0usize;
                    while src_off < bytes.len() {
                        let slab_idx = (pos / *slab_size) as usize;
                        let local_off = pos % *slab_size;
                        let slab = slabs.get(slab_idx).ok_or(RunnerError::Capacity)?;
                        if !slab.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
                        let chunk = ((*slab_size - local_off) as usize).min(bytes.len() - src_off);
                        encode::upload(belt, enc, &bytes[src_off..src_off + chunk], slab, local_off);
                        pos += chunk as u64;
                        src_off += chunk;
                    }
                }
            }
            Resource::Buffer(None) | Resource::Texture(_) | Resource::Attachment(..) | Resource::PingPongAttachment(..)
            | Resource::Sampler(_) | Resource::AccelerationStructure(_) | Resource::VacantAccelerationStructure
            | Resource::HostAttachment => return Err(RunnerError::AbiMismatch),
        }
        self.mark_content_dirty();
        Ok(())
    }
}

impl Instance {
    fn table_mut(&mut self, id: TableId) -> Result<&mut Table> {
        self.tables.get_mut(&id).ok_or(RunnerError::UnknownResource)
    }

    fn arena(&mut self, k: KindId) -> Result<&mut Table> {
        let id = *self.decl.rows.get(&k).ok_or(RunnerError::UnknownResource)?;
        let t = self.table_mut(id)?;
        if !matches!(t.decl.lifetime, TableLifetime::DynamicArena { .. }) { return Err(RunnerError::AbiMismatch); }
        Ok(t)
    }
}

impl Runner {
    pub fn attach(device: Arc<wgpu::Device>, queue: Arc<wgpu::Queue>, caps: HostCaps) -> Self {
        Self { device, queue, caps, adapter: None, pipeline_cache: None, pipeline_clock: None, instances: Vec::new() }
    }
    /// Borrow the underlying `wgpu::Device` owned/shared by this runner (safe D3 interop).
    pub fn device(&self) -> &Arc<wgpu::Device> { &self.device }
    /// Borrow the underlying `wgpu::Queue` owned/shared by this runner (safe D3 interop).
    pub fn queue(&self) -> &Arc<wgpu::Queue> { &self.queue }
    /// Current resource epoch for `id`, incremented on every resize, external swap, or hot-swap.
    pub fn resource_epoch(&self, id: InstanceId) -> Result<u64> {
        self.instances.get(id.0 as usize).map(|i| i.resource_epoch).ok_or(RunnerError::UnknownInstance)
    }
    /// Return the variant-selection and determinism `LoadReport` produced when `id` was loaded.
    pub fn load_report(&self, id: InstanceId) -> Option<&LoadReport> {
        self.instances.get(id.0 as usize).map(|i| &i.load_report)
    }
    /// Supply the adapter that granted this device and its optional pipeline cache before loading.
    pub fn with_adapter(mut self, adapter: wgpu::Adapter, cache: Option<wgpu::PipelineCache>) -> Self {
        self.adapter = Some(adapter);
        self.pipeline_cache = cache;
        self
    }
    /// Supply a host monotonic clock for per-pipeline creation measurements.
    pub fn with_pipeline_clock(mut self, clock: fn() -> std::time::Duration) -> Self {
        self.pipeline_clock = Some(clock);
        self
    }
    fn instance(&mut self, id: InstanceId) -> Result<&mut Instance> {
        self.instances.get_mut(id.0 as usize).ok_or(RunnerError::UnknownInstance)
    }
    pub fn load_bundle(&mut self, b: &Bundle) -> Result<InstanceId> {
        self.load(b, None, BTreeMap::new(), VariantPolicy::Fastest).map(|r| r.instance)
    }

    /// Load a bundle under an explicit `VariantPolicy` (`Fastest`, `ForcePortable`, or `StrictDetOnly`),
    /// resolving all `VariantGroup`s before shader compilation and returning the full `LoadReport`.
    pub fn load_bundle_with_policy(&mut self, b: &Bundle, policy: VariantPolicy) -> Result<LoadReport> {
        self.load(b, None, BTreeMap::new(), policy)
    }

    /// Load a bundle with caller-owned IR for the declarations tagged `ShaderTarget::NagaIr`.
    /// Their payload bytes are opaque. Image initializers and browser WebGPU require WGSL.
    pub fn load_with_modules(&mut self, b: &Bundle, modules: BTreeMap<ModuleId, naga::Module>) -> Result<InstanceId> {
        self.load(b, None, modules, VariantPolicy::Fastest).map(|r| r.instance)
    }

    fn load(
        &mut self,
        b: &Bundle,
        target: Option<attachments::Target<'_>>,
        modules: BTreeMap<ModuleId, naga::Module>,
        policy: VariantPolicy,
    ) -> Result<LoadReport> {
        let id = InstanceId(self.instances.len().try_into().map_err(|_| RunnerError::Capacity)?);
        let (mut instance, report) = Instance::new(self, id, b, target.as_ref(), modules, policy)?;
        if let Some(target) = &target { instance.prepare(&self.device, Some(target), 0)?; }
        self.instances.push(instance);
        Ok(report)
    }

    /// Write word-aligned bytes within a bound buffer table on the runner's queue.
    /// The next queue submission sees the update. Use [Self::set_table_active] to set the row count.
    pub fn write_table_bytes(&mut self, id: InstanceId, table: TableId, offset: u64, bytes: &[u8]) -> Result<()> {
        let queue = Arc::clone(&self.queue);
        let inst = self.instance(id)?;
        inst.table_mut(table)?.write(&queue, offset, bytes)?;
        sync_frame_template(&mut inst.compute.templates, table, offset, bytes);
        Ok(())
    }

    /// Stage word-aligned bytes into a bound buffer table via the instance's `StagingBelt` on `encoder`,
    /// preserving submission ordering across deferred/multi-rate frames (zero `unsafe`).
    pub fn stage_table_bytes(
        &mut self,
        id: InstanceId,
        encoder: &mut wgpu::CommandEncoder,
        table: TableId,
        offset: u64,
        bytes: &[u8],
    ) -> Result<()> {
        let inst = self.instance(id)?;
        let t = inst.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        t.stage(&mut inst.uploads, encoder, offset, bytes)?;
        inst.uploads.finish_and_recall_on_submit(encoder);
        sync_frame_template(&mut inst.compute.templates, table, offset, bytes);
        Ok(())
    }

    /// Set the row count used by dispatches that read this table's active count.
    pub fn set_table_active(&mut self, id: InstanceId, table: TableId, n: u32) -> Result<()> {
        let table = self.instance(id)?.table_mut(table)?;
        table.bytes()?;
        table.set_active(n)
    }

    pub fn upsert_rows(&mut self, id: InstanceId, kind: KindId, start: u32, bytes: &[u8]) -> Result<()> {
        let queue = Arc::clone(&self.queue);
        let t = self.instance(id)?.arena(kind)?;
        let (offset, end) = storage::rows(&t.decl, start, bytes)?;
        if !bytes.is_empty() {
            t.write(&queue, offset, bytes)?;
            t.active = t.active.max(end);
        }
        Ok(())
    }
    pub fn set_row_count(&mut self, id: InstanceId, kind: KindId, n: u32) -> Result<()> {
        self.instance(id)?.arena(kind)?.set_active(n)
    }
    pub fn resize_table(&mut self, id: InstanceId, table: TableId, n: u32) -> Result<()> {
        let (device, queue) = (Arc::clone(&self.device), Arc::clone(&self.queue));
        let inst = self.instance(id)?;
        let t = inst.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if !matches!(t.decl.lifetime, TableLifetime::DynamicArena { .. }) { return Err(RunnerError::AbiMismatch); }
        if t.active > n { return Err(RunnerError::Capacity); }
        let size = storage::bounds(&t.decl, n, &device.limits())?;
        let epoch = interop::next_epoch(inst.resource_epoch)?;
        let mut enc = device.create_command_encoder(&Default::default());
        let replace = |enc: &mut wgpu::CommandEncoder, old: &wgpu::Buffer| {
            let buf = storage::allocate(&device, size, old.usage());
            enc.copy_buffer_to_buffer(old, 0, &buf, 0, Some(old.size().min(buf.size())));
            buf
        };
        t.resource = Resource::Buffer(Some(replace(&mut enc, t.bytes()?)));
        if inst.decl.state.as_ref().is_some_and(|s| s.table == table) {
            for ring in &mut inst.checkpoints { *ring = replace(&mut enc, ring); }
        }
        queue.submit([enc.finish()]);
        t.decl.capacity = n;
        t.epoch = epoch;
        t.mark_content_dirty();
        inst.resource_epoch = epoch;
        Ok(())
    }
    pub fn hot_swap_module(&mut self, id: InstanceId, module: ModuleId, wgsl: &str) -> Result<()> {
        let (device, adapter, cache, clock) = (Arc::clone(&self.device), self.adapter.clone(), self.pipeline_cache.clone(), self.pipeline_clock);
        let inst = self.instance(id)?;
        let mut decl = inst.decl.clone();
        let m = decl.modules.iter_mut().find(|m| m.id == module).ok_or(RunnerError::UnknownResource)?;
        m.bytes = wgsl.as_bytes().into();
        m.target = ShaderTarget::Wgsl;
        m.hash = *blake3::hash(wgsl.as_bytes()).as_bytes();
        let mut replacement = encode::ComputeCache::prepare(&device, &decl, &inst.execution, adapter.as_ref(), cache.as_ref(), None, clock, BTreeMap::new(), &inst.inactive_passes)?;
        replacement.params.copy_from(&inst.compute.params);
        inst.decl = decl;
        inst.compute = replacement;
        Ok(())
    }
    pub fn hot_swap_bundle(&mut self, id: InstanceId, b: &Bundle) -> Result<()> {
        let policy = self.instance(id)?.load_report.policy;
        let (mut next, _) = Instance::new(self, id, b, None, BTreeMap::new(), policy)?;
        let old = self.instance(id)?;
        next.resource_epoch = interop::next_epoch(old.resource_epoch)?;
        if let Some((from, state)) = storage::compatible_state(old.decl.state.as_ref(), next.decl.state.as_mut()) {
            let current = &old.tables[&from];
            let dest = next.tables.get_mut(&state.table).ok_or(RunnerError::UnknownResource)?;
            storage::preserve_capacity(&mut dest.decl, &current.decl)?;
            dest.resource = Resource::Buffer(current.buffer().map(Arc::clone));
            dest.active = current.active;
            next.checkpoints = std::mem::take(&mut old.checkpoints);
            next.history = std::mem::take(&mut old.history);
        }
        for t in next.tables.values_mut() { t.epoch = next.resource_epoch; }
        *old = next;
        Ok(())
    }
    pub fn push_input(&mut self, id: InstanceId, slot: InputId, tick: u64, value: InputValue<'_>) -> Result<()> {
        self.instance(id)?.compute.input.push(slot, tick, value)
    }
    pub fn load_bundle_bytes(&mut self, bytes: &[u8]) -> Result<InstanceId> {
        self.load_bundle(&bundle::decode(bytes).map_err(RunnerError::Bundle)?)
    }

    /// Take the oldest completed outbox eligible for the two-frame readback delay.
    pub fn drain_events(&mut self, id: InstanceId) -> Result<(Vec<events::OutboxEvent>, u32)> {
        let _ = self.device.poll(wgpu::PollType::Poll);
        self.instance(id)?.outbox.as_mut().map_or_else(|| Ok((vec![], 0)), events::Outbox::drain)
    }
    pub fn params(&self, inst: InstanceId) -> &[ParamMeta] {
        self.instances.get(inst.0 as usize).map_or(&[], |i| i.decl.params.as_slice())
    }
    pub fn set_param(&mut self, inst: InstanceId, id: ParamId, values: &[f32]) -> Result<()> {
        let inst = self.instance(inst)?;
        let meta = inst.decl.params.iter().find(|p| p.id == id).ok_or(RunnerError::UnknownResource)?;
        inst.compute.params.set(meta, values)?;
        inst.pending_flags |= execution::PARAMS_DIRTY;
        Ok(())
    }
}

fn sync_frame_template(templates: &mut loft_std::frame::Templates, table: TableId, offset: u64, bytes: &[u8]) {
    // A CPU frame is uploaded again at each pass boundary. Keep its
    // template in sync or that upload undoes the host's camera write.
    if let loft_std::frame::Templates::Tables { bytes: frames, .. } = templates
        && let Some(frame) = frames.get_mut(&table)
        && offset < frame.len() as u64
    {
        let tail = &mut frame[offset as usize..];
        let n = bytes.len().min(tail.len());
        tail[..n].copy_from_slice(&bytes[..n]);
    }
}
