//! Validate, track, and adopt resources shared with the host.
use crate::{Result, Runner, RunnerError, ray_query};
use loft_ir::*;
use loft_std::bundle::passes;
use std::sync::Arc;
use wgpu::{BindingType, BufferUsages as B, TextureUsages as T, TextureViewDimension as V};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TableInfo {
    pub id: TableId, pub format: ElemFormat, pub lifetime: TableLifetime, pub stride_bytes: u32,
    pub capacity: u32, pub active: u32, pub byte_size: u64, pub epoch: u64, pub parity: u8,
    pub is_texture: bool, pub extent: Option<[u32; 3]>,
}

pub fn stale(stamp: Option<u64>, epochs: impl IntoIterator<Item = u64>) -> bool { stamp.is_none_or(|s| epochs.into_iter().any(|e| e > s)) }
pub fn next_epoch(epoch: u64) -> Result<u64> { epoch.checked_add(1).ok_or(RunnerError::Capacity) }
pub fn check_buffer(size: u64, usage: B, min: u64, required: B) -> Result<()> {
    if size < min || !usage.contains(required) { return Err(RunnerError::AbiMismatch); }
    Ok(())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TextureShape {
    pub(crate) size: wgpu::Extent3d, pub(crate) dim: wgpu::TextureDimension,
    pub(crate) format: wgpu::TextureFormat, pub(crate) samples: u32, pub(crate) mips: u32,
}
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct TextureContract(pub TextureShape, pub T);

impl From<&wgpu::TextureDescriptor<'_>> for TextureContract {
    fn from(d: &wgpu::TextureDescriptor<'_>) -> Self {
        Self(TextureShape { size: d.size, dim: d.dimension, format: d.format, samples: d.sample_count, mips: d.mip_level_count }, d.usage)
    }
}

impl TextureShape {
    pub fn from_handle(tex: &wgpu::Texture) -> Self {
        Self { size: tex.size(), dim: tex.dimension(), format: tex.format(), samples: tex.sample_count(), mips: tex.mip_level_count() }
    }

    fn check(self, binding: BindingType, usage: T, features: wgpu::Features) -> Result<()> {
        use wgpu::{TextureDimension as D, TextureSampleType as S};
        let (view, required) = match binding {
            BindingType::Texture { sample_type, view_dimension, multisampled } => {
                let sample = |a| self.format.sample_type(Some(a), Some(features));
                let actual = sample(wgpu::TextureAspect::All).or_else(|| sample(wgpu::TextureAspect::DepthOnly));
                let ok = actual == Some(sample_type) || matches!((sample_type, actual), (S::Float { filterable: false }, Some(S::Float { .. })));
                if !ok || multisampled != (self.samples > 1) { return Err(RunnerError::AbiMismatch); }
                (view_dimension, T::TEXTURE_BINDING)
            }
            BindingType::StorageTexture { format, view_dimension, .. } => {
                if format != self.format || self.samples != 1 { return Err(RunnerError::AbiMismatch); }
                (view_dimension, T::STORAGE_BINDING)
            }
            BindingType::Buffer { .. } | BindingType::Sampler(_) | BindingType::AccelerationStructure { .. } | BindingType::ExternalTexture => return Err(RunnerError::AbiMismatch),
        };
        let layers = self.size.depth_or_array_layers;
        let fits = match (view, self.dim) {
            (V::D1, D::D1) | (V::D2, D::D2) => layers == 1,
            (V::D2Array, D::D2) | (V::D3, D::D3) => layers > 0,
            (V::Cube, D::D2) => self.size.width == self.size.height && layers == 6,
            (V::CubeArray, D::D2) => self.size.width == self.size.height && layers > 0 && layers.is_multiple_of(6),
            _ => false,
        };
        if !fits || !usage.contains(required) { return Err(RunnerError::AbiMismatch); }
        Ok(())
    }
}

pub fn texture_view(tex: &wgpu::Texture, binding: BindingType) -> Result<wgpu::TextureView> {
    let (dimension, usage, mips, depth) = match binding {
        BindingType::Texture { view_dimension, sample_type, .. } => (view_dimension, T::TEXTURE_BINDING, None, sample_type == wgpu::TextureSampleType::Depth),
        BindingType::StorageTexture { view_dimension, .. } => (view_dimension, T::STORAGE_BINDING, Some(1), false),
        BindingType::Buffer { .. } | BindingType::Sampler(_) | BindingType::AccelerationStructure { .. } | BindingType::ExternalTexture => return Err(RunnerError::AbiMismatch),
    };
    let aspect = if depth && tex.format().has_stencil_aspect() { wgpu::TextureAspect::DepthOnly } else { wgpu::TextureAspect::All };
    Ok(tex.create_view(&wgpu::TextureViewDescriptor { dimension: Some(dimension), usage: Some(usage), mip_level_count: mips, aspect, ..Default::default() }))
}

pub fn storage_access(features: wgpu::Features, adapter: Option<&wgpu::Adapter>, format: wgpu::TextureFormat, access: wgpu::StorageTextureAccess) -> Result<()> {
    use wgpu::{StorageTextureAccess as A, TextureFormatFeatureFlags as F};
    let required = match access { A::WriteOnly => F::STORAGE_WRITE_ONLY, A::ReadOnly => F::STORAGE_READ_ONLY, A::ReadWrite => F::STORAGE_READ_WRITE, A::Atomic => F::STORAGE_ATOMIC };
    let mut granted = format.guaranteed_format_features(features);
    if features.contains(wgpu::Features::TEXTURE_ADAPTER_SPECIFIC_FORMAT_FEATURES) && let Some(adapter) = adapter {
        granted = adapter.get_texture_format_features(format);
    }
    if !granted.allowed_usages.contains(T::STORAGE_BINDING) || !granted.flags.contains(required) || (access == A::Atomic && !features.contains(wgpu::Features::TEXTURE_ATOMIC)) {
        return Err(RunnerError::TextureAccess { format: format!("{format:?}"), access: format!("{access:?}") });
    }
    Ok(())
}

pub fn check_texture<'a>(bindings: impl Iterator<Item = &'a wgpu::BindGroupLayoutEntry>, shape: TextureShape, usage: T, features: wgpu::Features) -> Result<()> {
    for binding in bindings {
        if binding.count.is_some() {
            let ok = match binding.ty {
                BindingType::Texture { .. } => features.contains(wgpu::Features::TEXTURE_BINDING_ARRAY),
                BindingType::StorageTexture { .. } => features.contains(wgpu::Features::TEXTURE_BINDING_ARRAY | wgpu::Features::STORAGE_RESOURCE_BINDING_ARRAY),
                BindingType::Buffer { .. } | BindingType::Sampler(_) | BindingType::AccelerationStructure { .. } | BindingType::ExternalTexture => false,
            };
            if !ok { return Err(RunnerError::Unsupported("texture binding arrays")); }
        }
        shape.check(binding.ty, usage, features)?;
    }
    Ok(())
}

pub fn buffer_usage(bundle: &Bundle, table: TableId) -> B {
    let mut usage = B::COPY_SRC | B::COPY_DST;
    for pass in passes(&bundle.passes) {
        if pass.bindings.iter().any(|b| b.resource == table) { usage |= B::STORAGE; }
        match &pass.run {
            PassRun::Compute { dispatch: DispatchExtent::Indirect { buf, .. }, .. } if *buf == table => usage |= B::INDIRECT,
            PassRun::PassLoop { cond_buf: Some((buf, _)), .. } if *buf == table => usage |= B::STORAGE,
            PassRun::RenderBundle { draws, .. } => for d in draws {
                if d.args == table { usage |= B::INDIRECT; }
                if d.vertex == Some(table) { usage |= B::VERTEX; }
                if d.index == Some(table) { usage |= B::INDEX; }
            },
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } | PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
    }
    usage
}

pub fn logical_size(t: &TableDecl) -> u64 { (u64::from(t.capacity) * u64::from(t.stride_bytes)).max(4) }

pub fn buffer_range(capacity: u64, usage: B, logical: u64, offset: u64, size: u64, slot: &wgpu::BindGroupLayoutEntry, limits: &wgpu::Limits) -> Result<wgpu::BufferSize> {
    let BindingType::Buffer { ty: wgpu::BufferBindingType::Storage { .. }, min_binding_size, .. } = slot.ty else { return Err(RunnerError::AbiMismatch); };
    if !usage.contains(B::STORAGE) || !offset.is_multiple_of(u64::from(limits.min_storage_buffer_offset_alignment))
        || !size.is_multiple_of(4) || size < min_binding_size.map_or(4, wgpu::BufferSize::get)
        || size > limits.max_storage_buffer_binding_size || offset.checked_add(size).is_none_or(|end| end > logical.min(capacity))
    { return Err(RunnerError::AbiMismatch); }
    wgpu::BufferSize::new(size).ok_or(RunnerError::AbiMismatch)
}

pub fn render_bundle_stale(draws: &[IndirectDraw], cached_epoch: u64, epoch: impl Fn(TableId) -> u64) -> bool {
    draws.iter().flat_map(|d| [d.vertex, d.index]).flatten().any(|id| epoch(id) > cached_epoch)
}

pub enum Resource {
    Buffer(Option<Arc<wgpu::Buffer>>),
    PingPongBuffer([Arc<wgpu::Buffer>; 2]),
    SlabBuffer { slabs: Vec<Arc<wgpu::Buffer>>, slab_size: u64, total_size: u64 },
    Texture(TextureBinding),
    Attachment(wgpu::TextureView, TextureDecl),
    PingPongAttachment([wgpu::TextureView; 2], TextureDecl),
    Sampler(wgpu::Sampler),
    AccelerationStructure(wgpu::Tlas),
    VacantAccelerationStructure,
    HostAttachment,
}
pub enum TextureBinding {
    Vacant,
    Declared(TextureContract),
    Bound(TextureContract, Arc<wgpu::Texture>),
    BoundArray(TextureContract, Vec<Arc<wgpu::Texture>>),
}

impl Resource {
    pub fn texture(&self) -> Option<Arc<wgpu::Texture>> { self.texture_slot(0) }
    pub fn texture_slot(&self, slot: usize) -> Option<Arc<wgpu::Texture>> {
        match self {
            Self::Texture(TextureBinding::Bound(_, t)) => Some(Arc::clone(t)),
            Self::Texture(TextureBinding::BoundArray(_, ts)) => ts.get(slot).map(Arc::clone),
            Self::Attachment(v, _) => Some(Arc::new(v.texture().clone())),
            Self::PingPongAttachment(v, _) => Some(Arc::new(v[slot & 1].texture().clone())),
            Self::Buffer(_) | Self::PingPongBuffer(_) | Self::SlabBuffer { .. } | Self::Sampler(_) | Self::AccelerationStructure(_)
            | Self::VacantAccelerationStructure | Self::HostAttachment | Self::Texture(TextureBinding::Vacant | TextureBinding::Declared(_)) => None,
        }
    }
    pub fn buffer(&self) -> Option<&Arc<wgpu::Buffer>> { self.buffer_slot(0) }
    pub fn buffer_slot(&self, slot: usize) -> Option<&Arc<wgpu::Buffer>> {
        match self {
            Self::Buffer(buf) => buf.as_ref(),
            Self::PingPongBuffer(bufs) => Some(&bufs[slot & 1]),
            Self::SlabBuffer { .. } | Self::Texture(_) | Self::Attachment(..) | Self::PingPongAttachment(..) | Self::Sampler(_)
            | Self::AccelerationStructure(_) | Self::VacantAccelerationStructure | Self::HostAttachment => None,
        }
    }
    pub fn bytes(&self) -> Result<&wgpu::Buffer> { self.bytes_slot(0) }
    pub fn bytes_slot(&self, slot: usize) -> Result<&wgpu::Buffer> { self.buffer_slot(slot).map(Arc::as_ref).ok_or(RunnerError::AbiMismatch) }
    pub fn attachment(&self) -> Option<(&wgpu::TextureView, TextureDecl)> { self.attachment_slot(0) }
    pub fn attachment_slot(&self, slot: usize) -> Option<(&wgpu::TextureView, TextureDecl)> {
        match self {
            Self::Attachment(v, d) => Some((v, *d)),
            Self::PingPongAttachment(v, d) => Some((&v[slot & 1], *d)),
            Self::Buffer(_) | Self::PingPongBuffer(_) | Self::SlabBuffer { .. } | Self::Texture(_) | Self::Sampler(_)
            | Self::AccelerationStructure(_) | Self::VacantAccelerationStructure | Self::HostAttachment => None,
        }
    }
    pub fn extent(&self) -> Option<[u32; 3]> {
        match self {
            Self::Texture(TextureBinding::Bound(c, _) | TextureBinding::BoundArray(c, _)) => Some([c.0.size.width, c.0.size.height, c.0.size.depth_or_array_layers]),
            Self::Attachment(_, d) | Self::PingPongAttachment(_, d) => Some(d.extent),
            Self::Buffer(_) | Self::PingPongBuffer(_) | Self::SlabBuffer { .. } | Self::Texture(TextureBinding::Vacant | TextureBinding::Declared(_))
            | Self::Sampler(_) | Self::AccelerationStructure(_) | Self::VacantAccelerationStructure | Self::HostAttachment => None,
        }
    }
    pub fn byte_size(&self) -> u64 {
        match self {
            Self::Buffer(Some(b)) => b.size(),
            Self::PingPongBuffer(b) => b[0].size(),
            Self::SlabBuffer { total_size, .. } => *total_size,
            Self::Buffer(None) | Self::Texture(_) | Self::Attachment(..) | Self::PingPongAttachment(..) | Self::Sampler(_)
            | Self::AccelerationStructure(_) | Self::VacantAccelerationStructure | Self::HostAttachment => 0,
        }
    }
    pub fn is_texture(&self) -> bool { matches!(self, Self::Texture(_) | Self::Attachment(..) | Self::PingPongAttachment(..)) }

    pub fn declare(&mut self, desc: &wgpu::TextureDescriptor<'_>) -> Result<()> {
        let Self::Texture(binding) = self else { return Err(RunnerError::AbiMismatch) };
        let expected = TextureContract::from(desc);
        match binding {
            TextureBinding::Vacant => *binding = TextureBinding::Declared(expected),
            TextureBinding::Declared(old) | TextureBinding::Bound(old, _) | TextureBinding::BoundArray(old, _) if *old != expected => return Err(RunnerError::AbiMismatch),
            TextureBinding::Declared(_) | TextureBinding::Bound(..) | TextureBinding::BoundArray(..) => {}
        }
        Ok(())
    }
    pub fn swap_texture(&mut self, tex: Arc<wgpu::Texture>) -> Result<Option<Arc<wgpu::Texture>>> {
        let Self::Texture(binding) = self else { return Err(RunnerError::AbiMismatch); };
        let contract = match *binding {
            TextureBinding::Declared(c) | TextureBinding::Bound(c, _) => c,
            TextureBinding::Vacant | TextureBinding::BoundArray(..) => return Err(RunnerError::AbiMismatch),
        };
        if TextureShape::from_handle(&tex) != contract.0 || !tex.usage().contains(contract.1) { return Err(RunnerError::AbiMismatch); }
        Ok(match std::mem::replace(binding, TextureBinding::Bound(contract, tex)) {
            TextureBinding::Bound(_, old) => Some(old),
            TextureBinding::Vacant | TextureBinding::Declared(_) | TextureBinding::BoundArray(..) => None,
        })
    }

    pub fn bind_slot(&self, slot: &wgpu::BindGroupLayoutEntry, logical: u64, range: (u64, u64), limits: &wgpu::Limits, parity_slot: usize) -> Result<Bound<'_>> {
        if let Some(count) = slot.count {
            if !matches!(slot.ty, BindingType::Texture { .. } | BindingType::StorageTexture { .. }) {
                return Err(RunnerError::Unsupported("non-texture binding arrays"));
            }
            let n = count.get() as usize;
            return match self {
                Self::Texture(TextureBinding::BoundArray(_, textures)) if textures.len() == n => {
                    Ok(Bound::ImageArray(textures.iter().map(|t| texture_view(t, slot.ty)).collect::<Result<_>>()?))
                }
                Self::Texture(TextureBinding::Bound(_, tex)) if n == 1 => Ok(Bound::ImageArray(vec![texture_view(tex, slot.ty)?])),
                Self::Texture(TextureBinding::BoundArray(..) | TextureBinding::Bound(..) | TextureBinding::Vacant | TextureBinding::Declared(_))
                | Self::Buffer(_) | Self::PingPongBuffer(_) | Self::SlabBuffer { .. } | Self::Attachment(..) | Self::PingPongAttachment(..)
                | Self::Sampler(_) | Self::AccelerationStructure(_) | Self::VacantAccelerationStructure | Self::HostAttachment => Err(RunnerError::AbiMismatch),
            };
        }
        match (self, slot.ty) {
            (Self::Buffer(Some(buf)), BindingType::Buffer { .. }) => {
                let sz = buffer_range(buf.size(), buf.usage(), logical, range.0, range.1, slot, limits)?;
                Ok(Bound::Buffer(wgpu::BufferBinding { buffer: buf, offset: range.0, size: Some(sz) }))
            }
            (Self::PingPongBuffer(bufs), BindingType::Buffer { .. }) => {
                let buf = &bufs[parity_slot & 1];
                let sz = buffer_range(buf.size(), buf.usage(), logical, range.0, range.1, slot, limits)?;
                Ok(Bound::Buffer(wgpu::BufferBinding { buffer: buf, offset: range.0, size: Some(sz) }))
            }
            (Self::SlabBuffer { slabs, slab_size, total_size }, BindingType::Buffer { .. }) => {
                let (offset, size) = range;
                let end = offset.checked_add(size).ok_or(RunnerError::AbiMismatch)?;
                if size == 0 || end > *total_size || offset / *slab_size != (end - 1) / *slab_size { return Err(RunnerError::AbiMismatch); }
                let slab = slabs.get((offset / *slab_size) as usize).ok_or(RunnerError::UnknownResource)?;
                let local_off = offset % *slab_size;
                let sz = buffer_range(slab.size(), slab.usage(), slab.size(), local_off, size, slot, limits)?;
                Ok(Bound::Buffer(wgpu::BufferBinding { buffer: slab, offset: local_off, size: Some(sz) }))
            }
            (Self::Texture(TextureBinding::Bound(_, tex)), BindingType::Texture { .. } | BindingType::StorageTexture { .. }) => Ok(Bound::Image(texture_view(tex, slot.ty)?)),
            (Self::Texture(TextureBinding::BoundArray(..)), BindingType::Texture { .. } | BindingType::StorageTexture { .. }) => Err(RunnerError::AbiMismatch),
            (Self::Attachment(view, _), BindingType::Texture { .. } | BindingType::StorageTexture { .. }) => Ok(Bound::Image(view.clone())),
            (Self::PingPongAttachment(views, _), BindingType::Texture { .. } | BindingType::StorageTexture { .. }) => Ok(Bound::Image(views[parity_slot & 1].clone())),
            (Self::Sampler(s), BindingType::Sampler(_)) => Ok(Bound::Sampler(s)),
            (Self::AccelerationStructure(tlas), BindingType::AccelerationStructure { .. }) => Ok(Bound::AccelerationStructure(tlas)),
            _ => Err(RunnerError::UnknownResource),
        }
    }
}

pub enum Bound<'a> {
    Buffer(wgpu::BufferBinding<'a>),
    Image(wgpu::TextureView),
    ImageArray(Vec<wgpu::TextureView>),
    Sampler(&'a wgpu::Sampler),
    AccelerationStructure(&'a wgpu::Tlas),
}
impl<'a> Bound<'a> {
    pub fn binding(&self) -> wgpu::BindingResource<'_> { self.binding_with_array(&[]) }
    pub fn binding_with_array<'b>(&'b self, view_refs: &'b [&'b wgpu::TextureView]) -> wgpu::BindingResource<'b> {
        match self {
            Self::Buffer(b) => wgpu::BindingResource::Buffer(b.clone()),
            Self::Image(v) => wgpu::BindingResource::TextureView(v),
            Self::ImageArray(_) => wgpu::BindingResource::TextureViewArray(view_refs),
            Self::Sampler(s) => wgpu::BindingResource::Sampler(s),
            Self::AccelerationStructure(t) => t.as_binding(),
        }
    }
}

impl crate::Table {
    pub(crate) fn replace<T>(&mut self, epoch: &mut u64, update: impl FnOnce(&mut Resource) -> Result<T>) -> Result<T> {
        let next = next_epoch(*epoch)?;
        let out = update(&mut self.resource)?;
        (self.epoch, *epoch) = (next, next);
        self.mark_content_dirty();
        Ok(out)
    }
    pub(crate) fn mark_content_dirty(&mut self) { self.content_epoch = self.content_epoch.saturating_add(1); }
    pub(crate) fn info(&self) -> TableInfo {
        TableInfo {
            id: self.decl.id, format: self.decl.format, lifetime: self.decl.lifetime, stride_bytes: self.decl.stride_bytes,
            capacity: self.decl.capacity, active: self.active, byte_size: self.resource.byte_size(),
            epoch: self.epoch, parity: self.parity, is_texture: self.resource.is_texture(), extent: self.resource.extent(),
        }
    }
}

impl Runner {
    pub fn table_info(&self, inst: InstanceId, table: TableId) -> Option<TableInfo> {
        self.instances.get(inst.0 as usize)?.tables.get(&table).map(crate::Table::info)
    }
    pub fn bind_external_buffer(&mut self, inst: InstanceId, table: TableId, buf: Arc<wgpu::Buffer>) -> Result<()> {
        self.swap_external_buffer(inst, table, buf).map(|_| ())
    }
    pub fn swap_external_buffer(&mut self, inst: InstanceId, table: TableId, buf: Arc<wgpu::Buffer>) -> Result<Option<Arc<wgpu::Buffer>>> {
        let limits = self.device.limits();
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if !matches!(t.resource, Resource::Buffer(_)) { return Err(RunnerError::AbiMismatch); }
        let logical = logical_size(&t.decl);
        let mut required = buffer_usage(&i.decl, table);
        if !matches!(t.decl.lifetime, TableLifetime::DynamicArena { .. }) && !i.decl.resources.resets.contains(&table)
            && !i.decl.state.as_ref().is_some_and(|s| s.table == table) { required.remove(B::COPY_DST | B::COPY_SRC); }
        check_buffer(buf.size(), buf.usage(), logical, required)?;
        i.compute.check_buffer(table, buf.size(), buf.usage(), logical, &limits)?;
        let prev = t.replace(&mut i.resource_epoch, |r| {
            let Resource::Buffer(slot) = r else { return Err(RunnerError::AbiMismatch); };
            Ok(slot.replace(buf))
        })?;
        if t.decl.lifetime == TableLifetime::External { t.active = t.decl.capacity; }
        Ok(prev)
    }
    pub fn bind_external_tlas(&mut self, inst: InstanceId, table: TableId, tlas: wgpu::Tlas) -> Result<()> {
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External || !matches!(t.resource, Resource::VacantAccelerationStructure | Resource::AccelerationStructure(_)) {
            return Err(RunnerError::AbiMismatch);
        }
        t.replace(&mut i.resource_epoch, |r| { *r = Resource::AccelerationStructure(tlas); Ok(()) })
    }
    pub fn update_external_tlas(&mut self, inst: InstanceId, table: TableId, encoder: &mut wgpu::CommandEncoder, instances: &[ray_query::TlasInstanceDesc<'_>]) -> Result<()> {
        let device = Arc::clone(&self.device);
        let t = self.instance(inst)?.table_mut(table)?;
        if t.decl.lifetime != TableLifetime::External { return Err(RunnerError::AbiMismatch); }
        let Resource::AccelerationStructure(tlas) = &mut t.resource else { return Err(RunnerError::UnknownResource); };
        ray_query::update_tlas(&device, encoder, tlas, instances)
    }
    pub fn declare_external_texture(&mut self, inst: InstanceId, table: TableId, desc: &wgpu::TextureDescriptor<'_>) -> Result<()> {
        let features = self.device.features();
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External { return Err(RunnerError::AbiMismatch); }
        let TextureContract(shape, usage) = desc.into();
        check_texture(i.compute.resource_bindings(table), shape, usage, features)?;
        t.resource.declare(desc)
    }
    pub fn allocate_texture(&mut self, inst: InstanceId, table: TableId, desc: &wgpu::TextureDescriptor<'_>) -> Result<()> {
        let d = Arc::clone(&self.device);
        let i = self.instance(inst)?;
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime == TableLifetime::External || !matches!(t.resource, Resource::Texture(TextureBinding::Vacant)) { return Err(RunnerError::AbiMismatch); }
        let contract = TextureContract::from(desc);
        check_texture(i.compute.resource_bindings(table), contract.0, contract.1, d.features())?;
        t.replace(&mut i.resource_epoch, |r| { *r = Resource::Texture(TextureBinding::Bound(contract, Arc::new(d.create_texture(desc)))); Ok(()) })
    }
    pub fn bind_external_texture(&mut self, inst: InstanceId, table: TableId, tex: Arc<wgpu::Texture>) -> Result<()> {
        self.swap_external_texture(inst, table, tex).map(|_| ())
    }
    pub fn swap_external_texture(&mut self, inst: InstanceId, table: TableId, tex: Arc<wgpu::Texture>) -> Result<Option<Arc<wgpu::Texture>>> {
        let i = self.instance(inst)?;
        i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?.replace(&mut i.resource_epoch, |r| r.swap_texture(tex))
    }
    pub fn bind_external_texture_array(&mut self, inst: InstanceId, table: TableId, textures: Vec<Arc<wgpu::Texture>>) -> Result<()> {
        if textures.is_empty() { return Err(RunnerError::AbiMismatch); }
        let i = self.instance(inst)?;
        let t = i.tables.get(&table).ok_or(RunnerError::UnknownResource)?;
        if t.decl.lifetime != TableLifetime::External { return Err(RunnerError::AbiMismatch); }
        let contract = match &t.resource {
            Resource::Texture(TextureBinding::Declared(c) | TextureBinding::BoundArray(c, _)) => *c,
            Resource::Texture(TextureBinding::Vacant | TextureBinding::Bound(..))
            | Resource::Buffer(_) | Resource::PingPongBuffer(_) | Resource::SlabBuffer { .. }
            | Resource::Attachment(..) | Resource::PingPongAttachment(..) | Resource::Sampler(_)
            | Resource::AccelerationStructure(_) | Resource::VacantAccelerationStructure | Resource::HostAttachment => return Err(RunnerError::AbiMismatch),
        };
        if textures.iter().any(|tex| TextureShape::from_handle(tex) != contract.0 || !tex.usage().contains(contract.1)) {
            return Err(RunnerError::AbiMismatch);
        }
        if i.compute.resource_bindings(table).any(|b| b.count.is_none_or(|c| c.get() as usize != textures.len())) {
            return Err(RunnerError::AbiMismatch);
        }
        let t = i.tables.get_mut(&table).ok_or(RunnerError::UnknownResource)?;
        t.replace(&mut i.resource_epoch, |r| { *r = Resource::Texture(TextureBinding::BoundArray(contract, textures)); Ok(()) })
    }
    pub fn export_buffer(&self, inst: InstanceId, table: TableId) -> Option<Arc<wgpu::Buffer>> {
        let t = self.instances.get(inst.0 as usize)?.tables.get(&table)?;
        t.resource.buffer_slot(usize::from(t.parity)).map(Arc::clone)
    }
    pub fn export_texture(&self, inst: InstanceId, table: TableId) -> Option<Arc<wgpu::Texture>> {
        let t = self.instances.get(inst.0 as usize)?.tables.get(&table)?;
        t.resource.texture_slot(usize::from(t.parity))
    }
}
