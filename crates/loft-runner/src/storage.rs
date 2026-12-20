//! Checked allocations and byte ranges for the table ABI.
use crate::{Result, RunnerError, interop::{Resource, TextureBinding}};
use loft_ir::{*, execution::{self, Execution, SamplerSpec}};
use loft_std::bundle::{Role, passes};
use std::{collections::{BTreeMap, BTreeSet, btree_map::Entry}, sync::Arc};
use wgpu::TextureUsages as T;

/// Maximum backing slab size (128 MiB) for transparent multi-slab tables exceeding `max_buffer_size`.
pub const SLAB_SIZE: u64 = 128 * 1024 * 1024;

pub enum Allocation {
    Buffer(u64),
    PingPongBuffer(u64),
    SlabBuffer { total_size: u64, slab_size: u64 },
    ExternalBuffer,
    Texture,
    Attachment(TextureDecl),
    PingPongAttachment(TextureDecl),
    Sampler(Option<SamplerSpec>),
    AccelerationStructure,
    HostAttachment,
}

pub fn allocations<'a>(b: &'a Bundle, limits: &wgpu::Limits) -> Result<Vec<(&'a TableDecl, u32, Allocation)>> {
    allocations_with_execution(b, limits, &crate::schedule::descriptor(b)?)
}

pub fn allocations_with_execution<'a>(
    b: &'a Bundle, limits: &wgpu::Limits, exec: &Execution,
) -> Result<Vec<(&'a TableDecl, u32, Allocation)>> {
    let roles = resolve_roles(b)?;
    let mut samplers: BTreeMap<_, _> = exec.samplers.iter().map(|spec| (spec.table, *spec)).collect();
    if samplers.len() != exec.samplers.len() { return Err(RunnerError::AbiMismatch); }
    let mut seen = BTreeSet::new();
    let mut out = Vec::new();
    for t in b.tables.iter().filter(|t| t.id != execution::DESCRIPTOR) {
        let role = roles.get(&t.id).copied().unwrap_or(Role::Buffer);
        if !seen.insert(t.id) || t.stride_bytes == 0 || !t.stride_bytes.is_multiple_of(4)
            || !t.initial.len().is_multiple_of(t.stride_bytes as usize)
            || matches!(t.format, ElemFormat::Struct(i) if b.struct_layouts.get(i as usize).is_none_or(|s| s.stride_bytes != t.stride_bytes))
            || matches!(t.format, ElemFormat::F64 if t.stride_bytes < 8)
        {
            return Err(RunnerError::AbiMismatch);
        }
        let active = u32::try_from(t.initial.len() / t.stride_bytes as usize).map_err(|_| RunnerError::Capacity)?;
        if active > t.capacity
            || active != 0 && (t.lifetime == TableLifetime::External || !matches!(role, Role::Buffer | Role::AccelerationStructure))
        {
            return Err(RunnerError::AbiMismatch);
        }
        let alloc = match role {
            Role::Buffer if t.lifetime == TableLifetime::External => Allocation::ExternalBuffer,
            Role::Buffer if t.lifetime == TableLifetime::PingPong => Allocation::PingPongBuffer(bounds(t, t.capacity, limits)?),
            Role::Buffer => allocate_buffer_plan(b, exec, t, limits)?,
            Role::Texture => Allocation::Texture,
            Role::Attachment(mut desc) => {
                if (desc.extent[0] == 0 || desc.extent[1] == 0) && exec.view_target(t.id).is_some() {
                    desc.extent[0] = desc.extent[0].max(1);
                    desc.extent[1] = desc.extent[1].max(1);
                }
                if t.lifetime == TableLifetime::PingPong {
                    Allocation::PingPongAttachment(desc)
                } else {
                    Allocation::Attachment(desc)
                }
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

fn resolve_roles(bundle: &Bundle) -> Result<BTreeMap<TableId, Role>> {
    let tables: BTreeMap<_, _> = bundle.tables.iter().map(|t| (t.id, t.lifetime)).collect();
    let mut roles = BTreeMap::new();
    for t in &bundle.resources.textures {
        if !matches!(tables.get(&t.table), Some(TableLifetime::External | TableLifetime::PingPong))
            || roles.insert(t.table, Role::Attachment(*t)).is_some()
        {
            return Err(RunnerError::AbiMismatch);
        }
    }
    for &id in &bundle.resources.comparison_samplers {
        if tables.get(&id) != Some(&TableLifetime::External) || roles.insert(id, Role::Sampler).is_some() {
            return Err(RunnerError::AbiMismatch);
        }
    }
    let (mut host_color, mut host_depth) = (None, None);
    for pass in passes(&bundle.passes) {
        match &pass.run {
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. }
            | PassRun::PassLoop { .. } => {}
            PassRun::GenerateMips { texture } => assign_role(&tables, &mut roles, *texture, Role::Texture)?,
            PassRun::RenderBundle { draws, color_targets, depth, .. } => {
                for id in color_targets.iter().map(|t| t.table) {
                    assign_attachment(&tables, &mut roles, &mut host_color, id)?;
                }
                if let Some(depth) = depth {
                    assign_attachment(&tables, &mut roles, &mut host_depth, depth.table)?;
                }
                for id in draws.iter().filter_map(|d| d.vertex) {
                    assign_role(&tables, &mut roles, id, Role::Buffer)?;
                }
            }
        }
        for b in &pass.bindings {
            let role = match b.access {
                BindAccess::ReadStorage | BindAccess::ReadWriteStorage => Role::Buffer,
                BindAccess::SampledTex | BindAccess::StorageTex | BindAccess::BindlessTexArray => Role::Texture,
                BindAccess::Sampler => Role::Sampler,
                BindAccess::AccelerationStructure => Role::AccelerationStructure,
            };
            assign_role(&tables, &mut roles, b.resource, role)?;
        }
    }
    if host_color.is_some() && host_color == host_depth { return Err(RunnerError::AbiMismatch); }
    Ok(roles)
}

fn assign_role(tables: &BTreeMap<TableId, TableLifetime>, roles: &mut BTreeMap<TableId, Role>, id: TableId, role: Role) -> Result<()> {
    let lifetime = *tables.get(&id).ok_or(RunnerError::AbiMismatch)?;
    match roles.entry(id) {
        Entry::Vacant(e) if !matches!(role, Role::Sampler) || lifetime == TableLifetime::External => { e.insert(role); Ok(()) }
        Entry::Occupied(e) if matches!((e.get(), role), (Role::Buffer, Role::Buffer) | (Role::Texture | Role::Attachment(_), Role::Texture)
            | (Role::Sampler, Role::Sampler) | (Role::AccelerationStructure, Role::AccelerationStructure)) => Ok(()),
        Entry::Vacant(_) | Entry::Occupied(_) => Err(RunnerError::AbiMismatch),
    }
}

fn assign_attachment(
    tables: &BTreeMap<TableId, TableLifetime>, roles: &mut BTreeMap<TableId, Role>,
    host: &mut Option<TableId>, id: TableId,
) -> Result<()> {
    match roles.get(&id) {
        Some(Role::Attachment(_)) => Ok(()),
        None | Some(Role::HostAttachment) if tables.get(&id).is_none_or(|l| *l == TableLifetime::External) => {
            if *host.get_or_insert(id) != id {
                return Err(RunnerError::Unsupported("multiple host attachments of one kind"));
            }
            roles.insert(id, Role::HostAttachment);
            Ok(())
        }
        None | Some(Role::HostAttachment | Role::Buffer | Role::Texture | Role::Sampler | Role::AccelerationStructure) =>
            Err(RunnerError::AbiMismatch),
    }
}

fn allocate_buffer_plan(b: &Bundle, exec: &Execution, t: &TableDecl, limits: &wgpu::Limits) -> Result<Allocation> {
    let total_size = u64::from(t.capacity) * u64::from(t.stride_bytes);
    if matches!(t.lifetime, TableLifetime::DynamicArena { max_rows } if t.capacity > max_rows) {
        return Err(RunnerError::Capacity);
    }
    if total_size <= limits.max_buffer_size {
        return Ok(Allocation::Buffer(total_size));
    }
    if !matches!(t.lifetime, TableLifetime::Static | TableLifetime::Transient) {
        return Err(RunnerError::Capacity);
    }
    let slab_size = slab_eligible(b, exec, t.id, total_size, limits).ok_or(RunnerError::Capacity)?;
    Ok(Allocation::SlabBuffer { total_size, slab_size })
}

fn slab_eligible(b: &Bundle, exec: &Execution, table: TableId, total_size: u64, limits: &wgpu::Limits) -> Option<u64> {
    let align = u64::from(limits.min_storage_buffer_offset_alignment).max(4);
    let raw = SLAB_SIZE.min(limits.max_buffer_size).min(limits.max_storage_buffer_binding_size);
    let slab_size = (raw / align) * align;
    if slab_size == 0 || total_size == 0 { return None; }
    let views: BTreeMap<_, _> = exec.ranges.iter().map(|r| ((r.pass, r.group, r.slot), (r.offset, r.size))).collect();
    for pass in passes(&b.passes) {
        match &pass.run {
            PassRun::Compute { dispatch: DispatchExtent::Indirect { buf, .. }, .. } if *buf == table => return None,
            PassRun::RenderBundle { draws, .. } if draws.iter().any(|d| d.args == table || d.vertex == Some(table) || d.index == Some(table)) => {
                return None;
            }
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. }
            | PassRun::RenderBundle { .. } | PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
        for binding in &pass.bindings {
            if binding.resource != table { continue; }
            let &(offset, size) = views.get(&(pass.id, binding.group, binding.slot))?;
            let end = offset.checked_add(size)?;
            if size == 0 || size > slab_size || end > total_size
                || offset / slab_size != (end - 1) / slab_size
                || !(offset % slab_size).is_multiple_of(align)
            {
                return None;
            }
        }
    }
    Some(slab_size)
}

pub fn bounds(t: &TableDecl, n: u32, limits: &wgpu::Limits) -> Result<u64> {
    let size = u64::from(n) * u64::from(t.stride_bytes);
    if size > limits.max_buffer_size || matches!(t.lifetime, TableLifetime::DynamicArena { max_rows } if n > max_rows) {
        return Err(RunnerError::Capacity);
    }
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
        || t.clear.is_some_and(|clear| clear.iter().any(|v| !v.is_finite()))
    {
        return Err(RunnerError::AbiMismatch);
    }
    let mut usage = T::TEXTURE_BINDING | T::RENDER_ATTACHMENT;
    if t.samples == 1 { usage |= T::COPY_SRC; }
    if t.samples == 1 && matches!(t.format, ImageFormat::Rgba16Float | ImageFormat::Rgba32Float) { usage |= T::STORAGE_BINDING; }
    Ok(wgpu::TextureDescriptor {
        label: None, size: wgpu::Extent3d { width, height, depth_or_array_layers },
        mip_level_count: 1, sample_count: u32::from(t.samples), dimension: wgpu::TextureDimension::D2,
        format, usage, view_formats: &[],
    })
}

pub(crate) fn recreate_attachment(d: &wgpu::Device, desc: TextureDecl, ping_pong: bool) -> Result<Resource> {
    let tex_desc = attachment(desc, &d.limits())?;
    if ping_pong {
        let v0 = d.create_texture(&tex_desc).create_view(&Default::default());
        let v1 = d.create_texture(&tex_desc).create_view(&Default::default());
        Ok(Resource::PingPongAttachment([v0, v1], desc))
    } else {
        let v = d.create_texture(&tex_desc).create_view(&Default::default());
        Ok(Resource::Attachment(v, desc))
    }
}

pub fn compatible_state<'a>(
    old: Option<&StateStoreDecl>, new: Option<&'a mut StateStoreDecl>,
) -> Option<(TableId, &'a mut StateStoreDecl)> {
    let (old, new) = old.zip(new)?;
    if old.layout_hash != new.layout_hash { return None; }
    new.checkpoint_slots = old.checkpoint_slots;
    Some((old.table, new))
}

pub fn preserve_capacity(next: &mut TableDecl, current: &TableDecl) -> Result<()> {
    if next.stride_bytes != current.stride_bytes
        || matches!(next.lifetime, TableLifetime::DynamicArena { max_rows } if max_rows < current.capacity)
    {
        return Err(RunnerError::AbiMismatch);
    }
    next.capacity = current.capacity;
    Ok(())
}

pub(crate) fn buffer(d: &wgpu::Device, label: Option<&str>, size: u64, usage: wgpu::BufferUsages) -> wgpu::Buffer {
    d.create_buffer(&wgpu::BufferDescriptor { label, size, usage, mapped_at_creation: false })
}

pub(crate) fn allocate(d: &wgpu::Device, size: u64, usage: wgpu::BufferUsages) -> Arc<wgpu::Buffer> {
    Arc::new(buffer(d, None, size.max(4), usage))
}

pub fn create(d: &wgpu::Device, q: &wgpu::Queue, t: &TableDecl, alloc: Allocation, usage: wgpu::BufferUsages, comparison: bool) -> Result<Resource> {
    Ok(match alloc {
        Allocation::Buffer(size) => {
            let buf = allocate(d, size, usage);
            if !t.initial.is_empty() { q.write_buffer(&buf, 0, &t.initial); }
            Resource::Buffer(Some(buf))
        }
        Allocation::PingPongBuffer(size) => {
            let b0 = allocate(d, size, usage);
            let b1 = allocate(d, size, usage);
            if !t.initial.is_empty() {
                q.write_buffer(&b0, 0, &t.initial);
                q.write_buffer(&b1, 0, &t.initial);
            }
            Resource::PingPongBuffer([b0, b1])
        }
        Allocation::SlabBuffer { total_size, slab_size } => {
            let count = total_size.div_ceil(slab_size) as usize;
            let mut slabs = Vec::with_capacity(count);
            for i in 0..count {
                let start = i as u64 * slab_size;
                let len = (total_size - start).min(slab_size);
                let slab = allocate(d, len, usage);
                let init_start = start as usize;
                if init_start < t.initial.len() {
                    let init_end = (init_start + len as usize).min(t.initial.len());
                    q.write_buffer(&slab, 0, &t.initial[init_start..init_end]);
                }
                slabs.push(slab);
            }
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
