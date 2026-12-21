//! Checked allocations and byte ranges for the table ABI.
use crate::{Result, RunnerError, interop::{Resource, TextureBinding}};
use loft_ir::{*, execution::{self, Execution, SamplerSpec}};
use loft_std::bundle::{Resources as BundleResources, Role, passes};
use std::{collections::{BTreeMap, BTreeSet}, sync::Arc};
use wgpu::TextureUsages as T;

/// Maximum backing slab size (128 MiB) for transparent multi-slab tables exceeding `max_buffer_size`.
pub const SLAB_SIZE: u64 = 128 * 1024 * 1024;

pub enum Allocation {
    Buffer(u64), PingPongBuffer(u64), SlabBuffer { total_size: u64, slab_size: u64 },
    ExternalBuffer, Texture, Attachment(TextureDecl), PingPongAttachment(TextureDecl),
    Sampler(Option<SamplerSpec>), AccelerationStructure, HostAttachment,
}

pub fn allocations<'a>(b: &'a Bundle, limits: &wgpu::Limits) -> Result<Vec<(&'a TableDecl, u32, Allocation)>> {
    allocations_with_execution(b, limits, &crate::schedule::descriptor(b)?)
}

pub fn allocations_with_execution<'a>(b: &'a Bundle, limits: &wgpu::Limits, exec: &Execution) -> Result<Vec<(&'a TableDecl, u32, Allocation)>> {
    allocations_active(b, limits, exec, &BTreeSet::new())
}

pub(crate) fn allocations_active<'a>(b: &'a Bundle, limits: &wgpu::Limits, exec: &Execution, inactive: &BTreeSet<PassId>) -> Result<Vec<(&'a TableDecl, u32, Allocation)>> {
    let roles = BundleResources::new_active(b, inactive)?;
    let mut samplers: BTreeMap<_, _> = exec.samplers.iter().map(|s| (s.table, *s)).collect();
    if samplers.len() != exec.samplers.len() { return Err(RunnerError::AbiMismatch); }
    let (mut seen, mut out) = (BTreeSet::new(), Vec::new());
    for t in b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR) {
        let role = roles.role(t.id);
        if !seen.insert(t.id) || t.stride_bytes == 0 || !t.stride_bytes.is_multiple_of(4)
            || !t.initial.len().is_multiple_of(t.stride_bytes as usize)
            || matches!(t.format, ElemFormat::Struct(i) if b.struct_layouts.get(i as usize).is_none_or(|s| s.stride_bytes != t.stride_bytes))
            || matches!(t.format, ElemFormat::F64 if t.stride_bytes < 8)
        { return Err(RunnerError::AbiMismatch); }
        let active = u32::try_from(t.initial.len() / t.stride_bytes as usize).map_err(|_| RunnerError::Capacity)?;
        if active > t.capacity || active != 0 && (t.lifetime == TableLifetime::External || !matches!(role, Role::Buffer | Role::AccelerationStructure)) {
            return Err(RunnerError::AbiMismatch);
        }
        let alloc = match role {
            Role::Buffer if t.lifetime == TableLifetime::External => Allocation::ExternalBuffer,
            Role::Buffer if t.lifetime == TableLifetime::PingPong => Allocation::PingPongBuffer(bounds(t, t.capacity, limits)?),
            Role::Buffer => buffer_allocation(b, exec, t, limits, inactive)?,
            Role::Texture => Allocation::Texture,
            Role::Attachment(mut desc) => {
                if (desc.extent[0] == 0 || desc.extent[1] == 0) && exec.view_target(t.id).is_some() {
                    desc.extent = [desc.extent[0].max(1), desc.extent[1].max(1), desc.extent[2]];
                }
                if t.lifetime == TableLifetime::PingPong { Allocation::PingPongAttachment(desc) } else { Allocation::Attachment(desc) }
            }
            Role::Sampler => Allocation::Sampler(samplers.remove(&t.id)),
            Role::AccelerationStructure => Allocation::AccelerationStructure,
            Role::HostAttachment => Allocation::HostAttachment,
        };
        out.push((t, active, alloc));
    }
    if b.rows.values().any(|id| !seen.contains(id) || !matches!(roles.role(*id), Role::Buffer)) {
        return Err(RunnerError::UnknownResource);
    }
    if !samplers.is_empty() { return Err(RunnerError::AbiMismatch); }
    Ok(out)
}

fn buffer_allocation(b: &Bundle, exec: &Execution, t: &TableDecl, limits: &wgpu::Limits, inactive: &BTreeSet<PassId>) -> Result<Allocation> {
    let total_size = u64::from(t.capacity) * u64::from(t.stride_bytes);
    if matches!(t.lifetime, TableLifetime::DynamicArena { max_rows } if t.capacity > max_rows) { return Err(RunnerError::Capacity); }
    if total_size <= limits.max_buffer_size { return Ok(Allocation::Buffer(total_size)); }
    if !matches!(t.lifetime, TableLifetime::Static | TableLifetime::Transient) || b.state.as_ref().is_some_and(|s| s.table == t.id) {
        return Err(RunnerError::Capacity);
    }
    let align = u64::from(limits.min_storage_buffer_offset_alignment).max(4);
    let slab_size = (SLAB_SIZE.min(limits.max_buffer_size).min(limits.max_storage_buffer_binding_size) / align) * align;
    if slab_size == 0 || total_size == 0 { return Err(RunnerError::Capacity); }
    let views: BTreeMap<_, _> = exec.ranges.iter().map(|r| ((r.pass, r.group, r.slot), (r.offset, r.size))).collect();
    for pass in passes(&b.passes).filter(|p| !inactive.contains(&p.id)) {
        match &pass.run {
            PassRun::Compute { dispatch: DispatchExtent::Indirect { buf, .. }, .. } if *buf == t.id => return Err(RunnerError::Capacity),
            PassRun::ComputeFusedTicks { instances, .. } | PassRun::ComputeNonDetTicks { instances, .. } if *instances == t.id => return Err(RunnerError::Capacity),
            PassRun::PassLoop { cond_buf: Some((buf, _)), .. } if *buf == t.id => return Err(RunnerError::Capacity),
            PassRun::RenderBundle { draws, .. } if draws.iter().any(|d| d.args == t.id || d.vertex == Some(t.id) || d.index == Some(t.id)) => return Err(RunnerError::Capacity),
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. }
            | PassRun::RenderBundle { .. } | PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
        for binding in pass.bindings.iter().filter(|b| b.resource == t.id) {
            let &(offset, size) = views.get(&(pass.id, binding.group, binding.slot)).ok_or(RunnerError::Capacity)?;
            let end = offset.checked_add(size).ok_or(RunnerError::Capacity)?;
            if size == 0 || size > slab_size || end > total_size || offset / slab_size != (end - 1) / slab_size || !(offset % slab_size).is_multiple_of(align) {
                return Err(RunnerError::Capacity);
            }
        }
    }
    Ok(Allocation::SlabBuffer { total_size, slab_size })
}

pub fn bounds(t: &TableDecl, n: u32, limits: &wgpu::Limits) -> Result<u64> {
    let size = u64::from(n) * u64::from(t.stride_bytes);
    if size > limits.max_buffer_size || matches!(t.lifetime, TableLifetime::DynamicArena { max_rows } if n > max_rows) { return Err(RunnerError::Capacity); }
    Ok(size)
}

pub fn rows(t: &TableDecl, start: u32, bytes: &[u8]) -> Result<(u64, u32)> {
    if !bytes.len().is_multiple_of(t.stride_bytes as usize) { return Err(RunnerError::AbiMismatch); }
    let count = u32::try_from(bytes.len() / t.stride_bytes as usize).map_err(|_| RunnerError::Capacity)?;
    let end = start.checked_add(count).filter(|&n| n <= t.capacity).ok_or(RunnerError::Capacity)?;
    Ok((u64::from(start) * u64::from(t.stride_bytes), end))
}

pub fn attachment(t: TextureDecl, limits: &wgpu::Limits) -> Result<wgpu::TextureDescriptor<'static>> {
    let [width, height, depth_or_array_layers] = t.extent;
    let format = match t.format {
        ImageFormat::Rg32Uint => wgpu::TextureFormat::Rg32Uint,
        ImageFormat::Rgba16Float => wgpu::TextureFormat::Rgba16Float,
        ImageFormat::Rgba32Float => wgpu::TextureFormat::Rgba32Float,
        ImageFormat::Depth32Float => wgpu::TextureFormat::Depth32Float,
    };
    if width == 0 || height == 0 || width.max(height) > limits.max_texture_dimension_2d || depth_or_array_layers != 1
        || !matches!(t.samples, 1 | 4) || (t.samples == 4 && matches!(t.format, ImageFormat::Rgba32Float))
        || t.clear.is_some_and(|c| c.iter().any(|v| !v.is_finite()))
    { return Err(RunnerError::AbiMismatch); }
    let mut usage = T::TEXTURE_BINDING | T::RENDER_ATTACHMENT;
    if t.samples == 1 { usage |= T::COPY_SRC; }
    if t.samples == 1 && matches!(t.format, ImageFormat::Rgba16Float | ImageFormat::Rgba32Float) { usage |= T::STORAGE_BINDING; }
    Ok(wgpu::TextureDescriptor {
        label: None, size: wgpu::Extent3d { width, height, depth_or_array_layers },
        mip_level_count: 1, sample_count: u32::from(t.samples), dimension: wgpu::TextureDimension::D2, format, usage, view_formats: &[],
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ExtendedFormat {
    R16Float, Rg16Float, R32Float, R32Uint, Rg11b10Ufloat, Rgba8Unorm, Rgba8UnormSrgb,
    Rgba16Float, Rgba32Float, Rg32Uint, Depth32Float, Depth24PlusStencil8,
}

impl ExtendedFormat {
    pub const fn to_wgpu(self) -> wgpu::TextureFormat {
        match self {
            Self::R16Float => wgpu::TextureFormat::R16Float,
            Self::Rg16Float => wgpu::TextureFormat::Rg16Float,
            Self::R32Float => wgpu::TextureFormat::R32Float,
            Self::R32Uint => wgpu::TextureFormat::R32Uint,
            Self::Rg11b10Ufloat => wgpu::TextureFormat::Rg11b10Ufloat,
            Self::Rgba8Unorm => wgpu::TextureFormat::Rgba8Unorm,
            Self::Rgba8UnormSrgb => wgpu::TextureFormat::Rgba8UnormSrgb,
            Self::Rgba16Float => wgpu::TextureFormat::Rgba16Float,
            Self::Rgba32Float => wgpu::TextureFormat::Rgba32Float,
            Self::Rg32Uint => wgpu::TextureFormat::Rg32Uint,
            Self::Depth32Float => wgpu::TextureFormat::Depth32Float,
            Self::Depth24PlusStencil8 => wgpu::TextureFormat::Depth24PlusStencil8,
        }
    }

    pub const fn supports_storage(self) -> bool {
        match self {
            Self::R32Float | Self::R32Uint | Self::Rgba8Unorm | Self::Rgba16Float | Self::Rgba32Float | Self::Rg32Uint => true,
            Self::R16Float | Self::Rg16Float | Self::Rg11b10Ufloat | Self::Rgba8UnormSrgb | Self::Depth32Float | Self::Depth24PlusStencil8 => false,
        }
    }
}

pub fn extended_texture_descriptor(
    format: ExtendedFormat, extent: [u32; 3], dimension: wgpu::TextureDimension,
    samples: u8, mip_levels: u32, transient: bool, limits: &wgpu::Limits,
) -> Result<wgpu::TextureDescriptor<'static>> {
    let [width, height, depth_or_array_layers] = extent;
    if width == 0 || height == 0 || depth_or_array_layers == 0 || mip_levels == 0 || !matches!(samples, 1 | 4) {
        return Err(RunnerError::AbiMismatch);
    }
    let is_depth = matches!(format, ExtendedFormat::Depth32Float | ExtendedFormat::Depth24PlusStencil8);
    let max_side = match dimension {
        wgpu::TextureDimension::D1 => return Err(RunnerError::Unsupported("1D extended texture")),
        wgpu::TextureDimension::D2 => {
            if width.max(height) > limits.max_texture_dimension_2d || depth_or_array_layers > limits.max_texture_array_layers {
                return Err(RunnerError::Capacity);
            }
            if samples == 4 && (depth_or_array_layers != 1 || mip_levels != 1 || matches!(format, ExtendedFormat::Rgba32Float)) {
                return Err(RunnerError::AbiMismatch);
            }
            width.max(height)
        }
        wgpu::TextureDimension::D3 => {
            if samples != 1 || is_depth { return Err(RunnerError::AbiMismatch); }
            let max_3d = width.max(height).max(depth_or_array_layers);
            if max_3d > limits.max_texture_dimension_3d { return Err(RunnerError::Capacity); }
            max_3d
        }
    };
    if mip_levels > u32::BITS - max_side.leading_zeros() { return Err(RunnerError::Capacity); }
    let mut usage = T::TEXTURE_BINDING | T::RENDER_ATTACHMENT;
    if !transient && samples == 1 { usage |= T::COPY_SRC; }
    if samples == 1 && format.supports_storage() { usage |= T::STORAGE_BINDING; }
    Ok(wgpu::TextureDescriptor {
        label: None, size: wgpu::Extent3d { width, height, depth_or_array_layers },
        mip_level_count: mip_levels, sample_count: u32::from(samples), dimension, format: format.to_wgpu(), usage, view_formats: &[],
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct PassInterval { pub first_write: usize, pub last_read: usize }
impl PassInterval {
    pub const fn overlaps(self, other: Self) -> bool { self.first_write <= other.last_read && other.first_write <= self.last_read }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct TransientKey {
    pub format: wgpu::TextureFormat, pub extent: [u32; 3], pub dimension: wgpu::TextureDimension,
    pub samples: u32, pub usage: wgpu::TextureUsages,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransientLayout { pub slots: Vec<TransientKey>, pub assignments: BTreeMap<TableId, usize> }

pub struct TransientPool { layout: TransientLayout, textures: Vec<Arc<wgpu::Texture>> }
impl TransientPool {
    pub fn build_layout(requests: &[(TableId, TransientKey, PassInterval)]) -> TransientLayout {
        let mut sorted = requests.to_vec();
        sorted.sort_by_key(|&(table, _, iv)| (iv.first_write, iv.last_read, table));
        let (mut slots, mut live, mut assignments): (Vec<TransientKey>, Vec<Vec<PassInterval>>, BTreeMap<TableId, usize>) = Default::default();
        for (table, key, iv) in sorted {
            let slot_idx = match slots.iter().enumerate().position(|(i, &k)| k == key && live[i].iter().all(|o| !iv.overlaps(*o))) {
                Some(i) => { live[i].push(iv); i }
                None => { slots.push(key); live.push(vec![iv]); slots.len() - 1 }
            };
            assignments.insert(table, slot_idx);
        }
        TransientLayout { slots, assignments }
    }

    pub fn allocate(device: &wgpu::Device, layout: TransientLayout) -> Self {
        let textures = layout.slots.iter().map(|k| Arc::new(device.create_texture(&wgpu::TextureDescriptor {
            label: None, size: wgpu::Extent3d { width: k.extent[0], height: k.extent[1], depth_or_array_layers: k.extent[2] },
            mip_level_count: 1, sample_count: k.samples, dimension: k.dimension, format: k.format, usage: k.usage, view_formats: &[],
        }))).collect();
        Self { layout, textures }
    }

    pub fn texture(&self, table: TableId) -> Option<&Arc<wgpu::Texture>> { self.layout.assignments.get(&table).and_then(|&i| self.textures.get(i)) }
    pub fn physical_count(&self) -> usize { self.textures.len() }
    pub fn logical_count(&self) -> usize { self.layout.assignments.len() }
    pub fn layout_ref(&self) -> &TransientLayout { &self.layout }
}

pub(crate) fn recreate_attachment(d: &wgpu::Device, desc: TextureDecl, ping_pong: bool) -> Result<Resource> {
    let td = attachment(desc, &d.limits())?;
    let view = || d.create_texture(&td).create_view(&Default::default());
    Ok(if ping_pong { Resource::PingPongAttachment([view(), view()], desc) } else { Resource::Attachment(view(), desc) })
}

/// Pre-validate a resize target before mutating any table or epoch.
pub(crate) fn validate_table_image_resize(d: &wgpu::Device, t: &crate::Table, [w, h]: [u32; 2]) -> Result<()> {
    let limits = d.limits();
    if w == 0 || h == 0 || w.max(h) > limits.max_texture_dimension_2d { return Err(RunnerError::Capacity); }
    match &t.resource {
        Resource::Attachment(_, desc) | Resource::PingPongAttachment(_, desc) => {
            let mut next = *desc;
            next.extent = [w, h, 1];
            attachment(next, &limits)?;
        }
        Resource::Texture(TextureBinding::Bound(c, _)) => {
            let (max_side, limit) = match c.0.dim {
                wgpu::TextureDimension::D3 => (w.max(h).max(c.0.size.depth_or_array_layers), limits.max_texture_dimension_3d),
                wgpu::TextureDimension::D1 | wgpu::TextureDimension::D2 => (w.max(h), limits.max_texture_dimension_2d),
            };
            let max_mips = u32::BITS - max_side.leading_zeros();
            if max_side > limit || c.0.mips > max_mips { return Err(RunnerError::Capacity); }
        }
        Resource::Buffer(_) | Resource::PingPongBuffer(_) | Resource::SlabBuffer { .. }
        | Resource::Texture(TextureBinding::Vacant | TextureBinding::Declared(_) | TextureBinding::BoundArray(..))
        | Resource::Sampler(_) | Resource::AccelerationStructure(_)
        | Resource::VacantAccelerationStructure | Resource::HostAttachment => {}
    }
    Ok(())
}

/// Recreate a texture or attachment resource zeroed, optionally updating its 2D `[width, height]`.
pub(crate) fn recreate_table_image(d: &wgpu::Device, t: &mut crate::Table, new_extent: Option<[u32; 2]>) -> Result<bool> {
    match &t.resource {
        Resource::Attachment(_, desc) => {
            let mut desc = *desc;
            if let Some([w, h]) = new_extent { desc.extent = [w, h, 1]; }
            t.resource = recreate_attachment(d, desc, false)?;
        }
        Resource::PingPongAttachment(_, desc) => {
            let mut desc = *desc;
            if let Some([w, h]) = new_extent { desc.extent = [w, h, 1]; }
            t.resource = recreate_attachment(d, desc, true)?;
            t.parity = 0;
        }
        Resource::Texture(TextureBinding::Bound(contract, _)) => {
            let mut c = *contract;
            if let Some([w, h]) = new_extent { (c.0.size.width, c.0.size.height) = (w, h); }
            let tex = Arc::new(d.create_texture(&wgpu::TextureDescriptor {
                label: None, size: c.0.size, mip_level_count: c.0.mips, sample_count: c.0.samples,
                dimension: c.0.dim, format: c.0.format, usage: c.1, view_formats: &[],
            }));
            t.resource = Resource::Texture(TextureBinding::Bound(c, tex));
        }
        Resource::Buffer(_) | Resource::PingPongBuffer(_) | Resource::SlabBuffer { .. }
        | Resource::Texture(TextureBinding::Vacant | TextureBinding::Declared(_) | TextureBinding::BoundArray(..))
        | Resource::Sampler(_) | Resource::AccelerationStructure(_)
        | Resource::VacantAccelerationStructure | Resource::HostAttachment => return Ok(false),
    }
    Ok(true)
}

pub fn compatible_state<'a>(old: Option<&StateStoreDecl>, new: Option<&'a mut StateStoreDecl>) -> Option<(TableId, &'a mut StateStoreDecl)> {
    let (old, new) = old.zip(new)?;
    if old.layout_hash != new.layout_hash { return None; }
    new.checkpoint_slots = old.checkpoint_slots;
    Some((old.table, new))
}

pub fn preserve_capacity(next: &mut TableDecl, current: &TableDecl) -> Result<()> {
    if next.stride_bytes != current.stride_bytes || matches!(next.lifetime, TableLifetime::DynamicArena { max_rows } if max_rows < current.capacity) {
        return Err(RunnerError::AbiMismatch);
    }
    next.capacity = current.capacity;
    Ok(())
}

pub(crate) fn buffer(d: &wgpu::Device, label: Option<&str>, size: u64, usage: wgpu::BufferUsages) -> wgpu::Buffer {
    d.create_buffer(&wgpu::BufferDescriptor { label, size, usage, mapped_at_creation: false })
}
pub(crate) fn allocate(d: &wgpu::Device, size: u64, usage: wgpu::BufferUsages) -> Arc<wgpu::Buffer> { Arc::new(buffer(d, None, size.max(4), usage)) }

pub fn create(d: &wgpu::Device, q: &wgpu::Queue, t: &TableDecl, alloc: Allocation, usage: wgpu::BufferUsages, comparison: bool) -> Result<Resource> {
    let init_buf = |size| { let b = allocate(d, size, usage); if !t.initial.is_empty() { q.write_buffer(&b, 0, &t.initial); } b };
    Ok(match alloc {
        Allocation::Buffer(size) => Resource::Buffer(Some(init_buf(size))),
        Allocation::PingPongBuffer(size) => Resource::PingPongBuffer([init_buf(size), init_buf(size)]),
        Allocation::SlabBuffer { total_size, slab_size } => {
            let slabs = (0..total_size.div_ceil(slab_size)).map(|i| {
                let (start, len) = (i * slab_size, (total_size - i * slab_size).min(slab_size));
                let slab = allocate(d, len, usage);
                if (start as usize) < t.initial.len() {
                    q.write_buffer(&slab, 0, &t.initial[start as usize..(start as usize + len as usize).min(t.initial.len())]);
                }
                slab
            }).collect();
            Resource::SlabBuffer { slabs, slab_size, total_size }
        }
        Allocation::ExternalBuffer => Resource::Buffer(None),
        Allocation::Texture => Resource::Texture(TextureBinding::Vacant),
        Allocation::Attachment(desc) => recreate_attachment(d, desc, false)?,
        Allocation::PingPongAttachment(desc) => recreate_attachment(d, desc, true)?,
        Allocation::Sampler(spec) => {
            let nearest = spec.is_some_and(|s| s.nearest);
            let filter = if nearest { wgpu::FilterMode::Nearest } else { wgpu::FilterMode::Linear };
            let mipmap_filter = if nearest { wgpu::MipmapFilterMode::Nearest } else { wgpu::MipmapFilterMode::Linear };
            let address = if spec.is_some_and(|s| s.repeat) { wgpu::AddressMode::Repeat } else { wgpu::AddressMode::ClampToEdge };
            Resource::Sampler(d.create_sampler(&wgpu::SamplerDescriptor {
                mag_filter: filter, min_filter: filter, mipmap_filter,
                address_mode_u: address, address_mode_v: address, address_mode_w: address,
                compare: comparison.then_some(wgpu::CompareFunction::LessEqual), ..Default::default()
            }))
        }
        Allocation::AccelerationStructure if t.lifetime == TableLifetime::External => Resource::VacantAccelerationStructure,
        Allocation::AccelerationStructure => Resource::AccelerationStructure(crate::ray_query::build_aabbs(d, q, t)?),
        Allocation::HostAttachment => Resource::HostAttachment,
    })
}
