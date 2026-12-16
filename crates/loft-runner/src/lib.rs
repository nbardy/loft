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

pub use interop::render_bundle_stale;
pub use loft_format::{bundle, replay};
pub use loft_std::error::{Result, RunnerError};
pub use outbox as events;
pub use readback::{read_buffer, read_buffer_f32, read_texture};

use interop::Resource;
use loft_ir::*;
use loft_std::stepping::History;
use std::{collections::BTreeMap, sync::Arc};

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

struct Table { decl: TableDecl, resource: Resource, active: u32, epoch: u64 }
struct Instance {
    tables: BTreeMap<TableId, Table>,
    decl: Bundle,
    execution: execution::Execution,
    resource_epoch: u64,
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
        Ok(())
    }

    fn write(&self, queue: &wgpu::Queue, offset: u64, bytes: &[u8]) -> Result<()> {
        let alignment = wgpu::COPY_BUFFER_ALIGNMENT;
        if !offset.is_multiple_of(alignment) || !(bytes.len() as u64).is_multiple_of(alignment) {
            return Err(RunnerError::AbiMismatch);
        }
        let buffer = self.bytes()?;
        let capacity = u64::from(self.decl.stride_bytes) * u64::from(self.decl.capacity);
        if offset.checked_add(bytes.len() as u64).is_none_or(|end| end > capacity.min(buffer.size())) {
            return Err(RunnerError::Capacity);
        }
        if !bytes.is_empty() {
            if !buffer.usage().contains(wgpu::BufferUsages::COPY_DST) { return Err(RunnerError::AbiMismatch); }
            queue.write_buffer(buffer, offset, bytes);
        }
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
    pub fn load_bundle(&mut self, b: &Bundle) -> Result<InstanceId> { self.load(b, None, BTreeMap::new()) }

    /// Load a bundle with caller-owned IR for the declarations tagged `ShaderTarget::NagaIr`.
    /// Their payload bytes are opaque. Image initializers and browser WebGPU require WGSL.
    pub fn load_with_modules(&mut self, b: &Bundle, modules: BTreeMap<ModuleId, naga::Module>) -> Result<InstanceId> {
        self.load(b, None, modules)
    }

    fn load(&mut self, b: &Bundle, target: Option<attachments::Target<'_>>,
        modules: BTreeMap<ModuleId, naga::Module>) -> Result<InstanceId> {
        let id = InstanceId(self.instances.len().try_into().map_err(|_| RunnerError::Capacity)?);
        let mut instance = Instance::new(self, b, target.as_ref(), modules)?;
        if let Some(target) = &target { instance.prepare(&self.device, Some(target), 0)?; }
        self.instances.push(instance);
        Ok(id)
    }

    /// Write word-aligned bytes within a bound buffer table on the runner's queue.
    /// The next queue submission sees the update. Use [Self::set_table_active] to set the row count.
    pub fn write_table_bytes(&mut self, id: InstanceId, table: TableId, offset: u64, bytes: &[u8]) -> Result<()> {
        let queue = Arc::clone(&self.queue);
        let inst = self.instance(id)?;
        inst.table_mut(table)?.write(&queue, offset, bytes)?;
        // A CPU frame is uploaded again at each pass boundary. Keep its
        // template in sync or that upload undoes the host's camera write.
        if let loft_std::frame::Templates::Tables { bytes: frames, .. } = &mut inst.compute.templates
            && let Some(frame) = frames.get_mut(&table)
            && offset < frame.len() as u64
        {
            let tail = &mut frame[offset as usize..];
            let n = bytes.len().min(tail.len());
            tail[..n].copy_from_slice(&bytes[..n]);
        }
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
        let mut replacement = encode::ComputeCache::prepare(&device, &decl, &inst.execution, adapter.as_ref(), cache.as_ref(), None, clock, BTreeMap::new())?;
        replacement.params.copy_from(&inst.compute.params);
        inst.decl = decl;
        inst.compute = replacement;
        Ok(())
    }
    pub fn hot_swap_bundle(&mut self, id: InstanceId, b: &Bundle) -> Result<()> {
        let mut next = Instance::new(self, b, None, BTreeMap::new())?;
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
        inst.compute.params.set(meta, values)
    }
}
