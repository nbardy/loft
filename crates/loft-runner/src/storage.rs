//! Checked allocations and byte ranges for the table ABI.
use crate::{Result, RunnerError, interop::{Resource, TextureBinding}};
use loft_ir::{*, execution::{self, Execution, SamplerSpec}};
use loft_std::bundle::{Role, passes};
use std::{collections::{BTreeMap, BTreeSet, btree_map::Entry}, sync::Arc};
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
    let roles = resolve_roles(b, inactive)?;
    let mut samplers: BTreeMap<_, _> = exec.samplers.iter().map(|s| (s.table, *s)).collect();
    if samplers.len() != exec.samplers.len() { return Err(RunnerError::AbiMismatch); }
    let (mut seen, mut out) = (BTreeSet::new(), Vec::new());
    for t in b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR) {
        let role = roles.get(&t.id).copied().unwrap_or(Role::Buffer);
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
    if b.rows.values().any(|id| !seen.contains(id) || !matches!(roles.get(id).copied().unwrap_or(Role::Buffer), Role::Buffer)) {
        return Err(RunnerError::UnknownResource);
    }
    if !samplers.is_empty() { return Err(RunnerError::AbiMismatch); }
    Ok(out)
}

fn resolve_roles(bundle: &Bundle, inactive: &BTreeSet<PassId>) -> Result<BTreeMap<TableId, Role>> {
    let tables: BTreeMap<_, _> = bundle.tables.iter().map(|t| (t.id, t.lifetime)).collect();
    let mut roles = BTreeMap::new();
    for t in &bundle.resources.textures {
        if !matches!(tables.get(&t.table), Some(TableLifetime::External | TableLifetime::PingPong)) || roles.insert(t.table, Role::Attachment(*t)).is_some() {
            return Err(RunnerError::AbiMismatch);
        }
    }
    for &id in &bundle.resources.comparison_samplers {
        if tables.get(&id) != Some(&TableLifetime::External) || roles.insert(id, Role::Sampler).is_some() { return Err(RunnerError::AbiMismatch); }
    }
    let (mut host_color, mut host_depth) = (None, None);
    let assign = |roles: &mut BTreeMap<TableId, Role>, id, role| -> Result<()> {
        let lifetime = *tables.get(&id).ok_or(RunnerError::AbiMismatch)?;
        match roles.entry(id) {
            Entry::Vacant(e) if !matches!(role, Role::Sampler) || lifetime == TableLifetime::External => { e.insert(role); Ok(()) }
            Entry::Occupied(e) if matches!((e.get(), role), (Role::Buffer, Role::Buffer) | (Role::Texture | Role::Attachment(_), Role::Texture) | (Role::Sampler, Role::Sampler) | (Role::AccelerationStructure, Role::AccelerationStructure)) => Ok(()),
            Entry::Vacant(_) | Entry::Occupied(_) => Err(RunnerError::AbiMismatch),
        }
    };
    let attach = |roles: &mut BTreeMap<TableId, Role>, host: &mut Option<TableId>, id| -> Result<()> {
        match roles.get(&id) {
            Some(Role::Attachment(_)) => Ok(()),
            None | Some(Role::HostAttachment) if tables.get(&id).is_none_or(|l| *l == TableLifetime::External) => {
                if *host.get_or_insert(id) != id { return Err(RunnerError::Unsupported("multiple host attachments of one kind")); }
                roles.insert(id, Role::HostAttachment);
                Ok(())
            }
            None | Some(Role::HostAttachment | Role::Buffer | Role::Texture | Role::Sampler | Role::AccelerationStructure) => Err(RunnerError::AbiMismatch),
        }
    };
    for pass in passes(&bundle.passes).filter(|p| !inactive.contains(&p.id)) {
        match &pass.run {
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } | PassRun::PassLoop { .. } => {}
            PassRun::GenerateMips { texture } => assign(&mut roles, *texture, Role::Texture)?,
            PassRun::RenderBundle { draws, color_targets, depth, .. } => {
                for t in color_targets { attach(&mut roles, &mut host_color, t.table)?; }
                if let Some(d) = depth { attach(&mut roles, &mut host_depth, d.table)?; }
                for id in draws.iter().filter_map(|d| d.vertex) { assign(&mut roles, id, Role::Buffer)?; }
            }
        }
        for b in &pass.bindings {
            let role = match b.access {
                BindAccess::ReadStorage | BindAccess::ReadWriteStorage => Role::Buffer,
                BindAccess::SampledTex | BindAccess::StorageTex | BindAccess::BindlessTexArray => Role::Texture,
                BindAccess::Sampler => Role::Sampler,
                BindAccess::AccelerationStructure => Role::AccelerationStructure,
            };
            assign(&mut roles, b.resource, role)?;
        }
    }
    if host_color.is_some() && host_color == host_depth { return Err(RunnerError::AbiMismatch); }
    Ok(roles)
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
        | Resource::Texture(TextureBinding::Vacant | TextureBinding::Declared(_))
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
        | Resource::Texture(TextureBinding::Vacant | TextureBinding::Declared(_))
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
