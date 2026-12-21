//! Build hardware ray-query acceleration structures.
use crate::{Result, RunnerError};
use loft_ir::{TableDecl, TableLifetime};
use wgpu::{self as gpu, util::DeviceExt};

pub fn limits(base: gpu::Limits, adapter: gpu::Limits) -> gpu::Limits {
    // The experimental token alone leaves both per-stage limits at zero.
    base.using_acceleration_structure_values(adapter)
}

pub fn has_aabb_capacity(device: &gpu::Device, count: usize) -> bool {
    let limits = device.limits();
    device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY)
        && count != 0 && count <= limits.max_blas_primitive_count as usize
        && limits.max_blas_geometry_count > 0 && limits.max_tlas_instance_count > 0
        && limits.max_acceleration_structures_per_shader_stage > 0
        && (count as u64) * gpu::AABB_GEOMETRY_MIN_STRIDE <= limits.max_buffer_size
}

pub fn build_aabbs(device: &gpu::Device, queue: &gpu::Queue, table: &TableDecl) -> Result<gpu::Tlas> {
    if table.lifetime != TableLifetime::Static || u64::from(table.stride_bytes) != gpu::AABB_GEOMETRY_MIN_STRIDE
        || table.initial.len() as u64 != u64::from(table.capacity) * gpu::AABB_GEOMETRY_MIN_STRIDE
    {
        return Err(RunnerError::AbiMismatch);
    }
    if !has_aabb_capacity(device, table.capacity as usize) {
        return Err(RunnerError::Unsupported("ray-query acceleration-structure capacity"));
    }
    for row in table.initial.as_chunks::<24>().0 {
        let bounds: [f32; 6] = std::array::from_fn(|i| f32::from_le_bytes(row[i * 4..][..4].try_into().unwrap()));
        if bounds.iter().any(|x| !x.is_finite()) || (0..3).any(|i| bounds[i] > bounds[i + 3]) {
            return Err(RunnerError::AbiMismatch);
        }
    }
    let bounds = blas_input(device, &table.initial);
    let size = gpu::BlasAABBGeometrySizeDescriptor {
        primitive_count: table.capacity, flags: gpu::AccelerationStructureGeometryFlags::empty(),
    };
    let blas = create_blas(device, gpu::BlasGeometrySizeDescriptors::AABBs { descriptors: vec![size.clone()] });
    let mut tlas = tlas(device, 1, gpu::AccelerationStructureFlags::PREFER_FAST_TRACE);
    tlas[0] = Some(gpu::TlasInstance::new(&blas, [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0.], 0, 0xff));
    submit_build(device, queue, &gpu::BlasBuildEntry {
        blas: &blas,
        geometry: gpu::BlasGeometries::AabbGeometries(vec![gpu::BlasAabbGeometry {
            size: &size, stride: gpu::AABB_GEOMETRY_MIN_STRIDE, aabb_buffer: &bounds, primitive_offset: 0,
        }]),
    }, Some(&tlas));
    Ok(tlas)
}

const TRIANGLE_VERTEX_STRIDE: u64 = size_of::<[f32; 3]>() as u64;

pub struct TriangleMeshInput<'a> { pub positions: &'a [[f32; 3]], pub indices: &'a [u32] }

impl TriangleMeshInput<'_> {
    /// Check the indexed triangle data before allocating GPU resources.
    pub fn validate(&self) -> Result<()> {
        if self.positions.is_empty() || self.indices.is_empty() || !self.indices.len().is_multiple_of(3)
            || self.positions.iter().flatten().any(|x| !x.is_finite())
            || self.indices.iter().any(|&i| i as usize >= self.positions.len())
        {
            return Err(RunnerError::AbiMismatch);
        }
        Ok(())
    }
}

pub struct TriangleBlas { pub blas: gpu::Blas, pub vertex_count: u32, pub index_count: u32 }

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BlasOptions { pub allow_update: bool, pub vertex_return: bool }

pub fn supports_vertex_return(device: &gpu::Device) -> bool {
    device.features().contains(gpu::Features::EXPERIMENTAL_RAY_HIT_VERTEX_RETURN)
}

pub fn has_triangle_capacity(device: &gpu::Device, vertices: usize, indices: usize) -> bool {
    let limits = device.limits();
    let max_primitives = limits.max_blas_primitive_count as usize;
    // wgpu 30 also checks the vertex count against this limit for indexed geometry.
    device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY)
        && limits.max_blas_geometry_count > 0 && vertices != 0 && vertices <= max_primitives
        && indices != 0 && indices.is_multiple_of(3) && indices <= u32::MAX as usize && indices / 3 <= max_primitives
        && vertices as u64 * TRIANGLE_VERTEX_STRIDE <= limits.max_buffer_size
        && indices as u64 * size_of::<u32>() as u64 <= limits.max_buffer_size
}

fn triangle_size_desc(vertex_count: u32, index_count: u32) -> gpu::BlasTriangleGeometrySizeDescriptor {
    gpu::BlasTriangleGeometrySizeDescriptor {
        vertex_format: gpu::VertexFormat::Float32x3, vertex_count,
        index_format: Some(gpu::IndexFormat::Uint32), index_count: Some(index_count),
        // Opaque triangles can be committed directly by WGSL ray queries.
        flags: gpu::AccelerationStructureGeometryFlags::OPAQUE,
    }
}

/// Submit one indexed mesh build on the device's queue for reuse by TLAS instances.
pub fn build_triangle_blas(device: &gpu::Device, queue: &gpu::Queue, mesh: TriangleMeshInput<'_>) -> Result<TriangleBlas> {
    build_triangle_blas_with_options(device, queue, mesh, BlasOptions::default())
}

pub fn build_triangle_blas_with_options(
    device: &gpu::Device, queue: &gpu::Queue, mesh: TriangleMeshInput<'_>, opts: BlasOptions,
) -> Result<TriangleBlas> {
    mesh.validate()?;
    if opts.vertex_return && !supports_vertex_return(device) {
        return Err(RunnerError::Unsupported("ray-hit vertex return"));
    }
    if !has_triangle_capacity(device, mesh.positions.len(), mesh.indices.len()) {
        return Err(RunnerError::Unsupported("ray-query triangle BLAS capacity"));
    }
    let (vertex_count, index_count) = (mesh.positions.len() as u32, mesh.indices.len() as u32);
    let positions: Vec<_> = mesh.positions.iter().map(|p| p.map(f32::to_le_bytes)).collect();
    let indices: Vec<_> = mesh.indices.iter().copied().map(u32::to_le_bytes).collect();
    let vertex_buffer = blas_input(device, positions.as_flattened().as_flattened());
    let index_buffer = blas_input(device, indices.as_flattened());
    let size = triangle_size_desc(vertex_count, index_count);
    let mut flags = if opts.allow_update {
        gpu::AccelerationStructureFlags::PREFER_FAST_BUILD | gpu::AccelerationStructureFlags::ALLOW_UPDATE
    } else {
        gpu::AccelerationStructureFlags::PREFER_FAST_TRACE
    };
    if opts.vertex_return { flags |= gpu::AccelerationStructureFlags::ALLOW_RAY_HIT_VERTEX_RETURN; }
    let update_mode = if opts.allow_update { gpu::AccelerationStructureUpdateMode::PreferUpdate } else { gpu::AccelerationStructureUpdateMode::Build };
    let blas = create_blas_with(device, flags, update_mode, gpu::BlasGeometrySizeDescriptors::Triangles { descriptors: vec![size.clone()] });
    submit_build(device, queue, &gpu::BlasBuildEntry {
        blas: &blas,
        geometry: gpu::BlasGeometries::TriangleGeometries(vec![gpu::BlasTriangleGeometry {
            size: &size, vertex_buffer: &vertex_buffer, first_vertex: 0, vertex_stride: TRIANGLE_VERTEX_STRIDE,
            index_buffer: Some(&index_buffer), first_index: Some(0), transform_buffer: None, transform_buffer_offset: None,
        }]),
    }, None);
    Ok(TriangleBlas { blas, vertex_count, index_count })
}

pub fn refit_triangle_blas(
    device: &gpu::Device, encoder: &mut gpu::CommandEncoder, blas: &TriangleBlas,
    vertex_buffer: &gpu::Buffer, index_buffer: &gpu::Buffer,
) -> Result<()> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query BLAS"));
    }
    if !vertex_buffer.usage().contains(gpu::BufferUsages::BLAS_INPUT)
        || !index_buffer.usage().contains(gpu::BufferUsages::BLAS_INPUT)
        || vertex_buffer.size() < u64::from(blas.vertex_count) * TRIANGLE_VERTEX_STRIDE
        || index_buffer.size() < u64::from(blas.index_count) * size_of::<u32>() as u64
    {
        return Err(RunnerError::AbiMismatch);
    }
    let size = triangle_size_desc(blas.vertex_count, blas.index_count);
    let entry = gpu::BlasBuildEntry {
        blas: &blas.blas,
        geometry: gpu::BlasGeometries::TriangleGeometries(vec![gpu::BlasTriangleGeometry {
            size: &size, vertex_buffer, first_vertex: 0, vertex_stride: TRIANGLE_VERTEX_STRIDE,
            index_buffer: Some(index_buffer), first_index: Some(0), transform_buffer: None, transform_buffer_offset: None,
        }]),
    };
    encoder.build_acceleration_structures([&entry], std::iter::empty::<&gpu::Tlas>());
    Ok(())
}

pub struct TlasInstanceDesc<'a> {
    pub blas: &'a gpu::Blas,
    /// Row-major 3 × 4 affine transform from BLAS-local to world coordinates.
    pub transform: [f32; 12],
    pub custom_data: u32,
    pub mask: u8,
}

/// Check the instance data that can be validated without a BLAS or GPU.
pub fn validate_tlas_instance(transform: &[f32; 12], custom_data: u32) -> Result<()> {
    if transform.iter().any(|x| !x.is_finite()) || custom_data > 0x00ff_ffff { return Err(RunnerError::AbiMismatch); }
    Ok(())
}

/// Allocate a TLAS to rebuild in place as instance transforms or membership change.
pub fn create_dynamic_tlas(device: &gpu::Device, max_instances: u32) -> Result<gpu::Tlas> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query TLAS"));
    }
    if max_instances == 0 || max_instances > device.limits().max_tlas_instance_count { return Err(RunnerError::Capacity); }
    Ok(tlas(device, max_instances, gpu::AccelerationStructureFlags::PREFER_FAST_BUILD))
}

pub fn create_refittable_tlas(device: &gpu::Device, max_instances: u32) -> Result<gpu::Tlas> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query TLAS"));
    }
    if max_instances == 0 || max_instances > device.limits().max_tlas_instance_count { return Err(RunnerError::Capacity); }
    Ok(tlas_with_mode(
        device, max_instances,
        gpu::AccelerationStructureFlags::PREFER_FAST_BUILD | gpu::AccelerationStructureFlags::ALLOW_UPDATE,
        gpu::AccelerationStructureUpdateMode::PreferUpdate,
    ))
}

fn tlas(device: &gpu::Device, max_instances: u32, flags: gpu::AccelerationStructureFlags) -> gpu::Tlas {
    tlas_with_mode(device, max_instances, flags, gpu::AccelerationStructureUpdateMode::Build)
}

fn tlas_with_mode(device: &gpu::Device, max_instances: u32, flags: gpu::AccelerationStructureFlags, update_mode: gpu::AccelerationStructureUpdateMode) -> gpu::Tlas {
    device.create_tlas(&gpu::CreateTlasDescriptor { label: None, max_instances, flags, update_mode })
}

fn create_blas(device: &gpu::Device, geometry: gpu::BlasGeometrySizeDescriptors) -> gpu::Blas {
    create_blas_with(device, gpu::AccelerationStructureFlags::PREFER_FAST_TRACE, gpu::AccelerationStructureUpdateMode::Build, geometry)
}

fn create_blas_with(
    device: &gpu::Device, flags: gpu::AccelerationStructureFlags,
    update_mode: gpu::AccelerationStructureUpdateMode, geometry: gpu::BlasGeometrySizeDescriptors,
) -> gpu::Blas {
    device.create_blas(&gpu::CreateBlasDescriptor { label: None, flags, update_mode }, geometry)
}

fn blas_input(device: &gpu::Device, contents: &[u8]) -> gpu::Buffer {
    device.create_buffer_init(&gpu::util::BufferInitDescriptor { label: None, contents, usage: gpu::BufferUsages::BLAS_INPUT })
}

fn submit_build(device: &gpu::Device, queue: &gpu::Queue, entry: &gpu::BlasBuildEntry<'_>, tlas: Option<&gpu::Tlas>) {
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.build_acceleration_structures([entry], tlas);
    queue.submit([encoder.finish()]);
}

/// Record a TLAS rebuild before any passes that query it. Use the same device for the
/// encoder and all acceleration structures, and submit BLAS builds before the TLAS build.
pub fn update_tlas(
    device: &gpu::Device, encoder: &mut gpu::CommandEncoder, tlas: &mut gpu::Tlas, instances: &[TlasInstanceDesc<'_>],
) -> Result<()> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query TLAS"));
    }
    let capacity = tlas.get().len();
    if instances.len() > capacity { return Err(RunnerError::Capacity); }
    for instance in instances { validate_tlas_instance(&instance.transform, instance.custom_data)?; }
    for (i, instance) in instances.iter().enumerate() {
        tlas[i] = Some(gpu::TlasInstance::new(instance.blas, instance.transform, instance.custom_data, instance.mask));
    }
    // A frame with fewer instances must remove the previous frame's trailing BLASes.
    tlas[instances.len()..capacity].fill(None);
    encoder.build_acceleration_structures(std::iter::empty(), [&*tlas]);
    Ok(())
}
