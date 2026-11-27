//! Build hardware ray-query acceleration structures.
use crate::error::{Result, RunnerError};
use loft_ir::{TableDecl, TableLifetime};
use wgpu::{self as gpu, util::DeviceExt};

pub fn limits(base: gpu::Limits, adapter: gpu::Limits) -> gpu::Limits {
    // The experimental token alone leaves both per-stage limits at zero.
    base.using_acceleration_structure_values(adapter)
}

pub fn has_aabb_capacity(device: &gpu::Device, count: usize) -> bool {
    let limits = device.limits();
    device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY)
        && count != 0
        && count <= limits.max_blas_primitive_count as usize
        && limits.max_blas_geometry_count > 0
        && limits.max_tlas_instance_count > 0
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
    let bounds = device.create_buffer_init(&gpu::util::BufferInitDescriptor {
        label: None, contents: &table.initial, usage: gpu::BufferUsages::BLAS_INPUT,
    });
    let size = gpu::BlasAABBGeometrySizeDescriptor {
        primitive_count: table.capacity, flags: gpu::AccelerationStructureGeometryFlags::empty(),
    };
    let flags = gpu::AccelerationStructureFlags::PREFER_FAST_TRACE;
    let update_mode = gpu::AccelerationStructureUpdateMode::Build;
    let blas = device.create_blas(&gpu::CreateBlasDescriptor { label: None, flags, update_mode },
        gpu::BlasGeometrySizeDescriptors::AABBs { descriptors: vec![size.clone()] });
    let mut tlas = device.create_tlas(&gpu::CreateTlasDescriptor { label: None, max_instances: 1, flags, update_mode });
    tlas[0] = Some(gpu::TlasInstance::new(&blas,
        [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0.], 0, 0xff));
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.build_acceleration_structures([&gpu::BlasBuildEntry {
        blas: &blas,
        geometry: gpu::BlasGeometries::AabbGeometries(vec![gpu::BlasAabbGeometry {
            size: &size, stride: gpu::AABB_GEOMETRY_MIN_STRIDE, aabb_buffer: &bounds, primitive_offset: 0,
        }]),
    }], [&tlas]);
    queue.submit([encoder.finish()]);
    Ok(tlas)
}

const TRIANGLE_VERTEX_STRIDE: u64 = size_of::<[f32; 3]>() as u64;

pub struct TriangleMeshInput<'a> {
    pub positions: &'a [[f32; 3]],
    pub indices: &'a [u32],
}

impl TriangleMeshInput<'_> {
    /// Check the indexed triangle data before allocating GPU resources.
    pub fn validate(&self) -> Result<()> {
        if self.positions.is_empty()
            || self.indices.is_empty()
            || !self.indices.len().is_multiple_of(3)
            || self.positions.iter().flatten().any(|x| !x.is_finite())
            || self.indices.iter().any(|&i| i as usize >= self.positions.len())
        {
            return Err(RunnerError::AbiMismatch);
        }
        Ok(())
    }
}

pub struct TriangleBlas {
    pub blas: gpu::Blas,
    pub vertex_count: u32,
    pub index_count: u32,
}

pub fn has_triangle_capacity(device: &gpu::Device, vertices: usize, indices: usize) -> bool {
    let limits = device.limits();
    let max_primitives = limits.max_blas_primitive_count as usize;
    // wgpu 30 also checks the vertex count against this limit for indexed geometry.
    device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY)
        && limits.max_blas_geometry_count > 0
        && vertices != 0
        && vertices <= max_primitives
        && indices != 0
        && indices.is_multiple_of(3)
        && indices <= u32::MAX as usize
        && indices / 3 <= max_primitives
        && vertices as u64 * TRIANGLE_VERTEX_STRIDE <= limits.max_buffer_size
        && indices as u64 * size_of::<u32>() as u64 <= limits.max_buffer_size
}

/// Submit one indexed mesh build on the device's queue for reuse by TLAS instances.
pub fn build_triangle_blas(
    device: &gpu::Device,
    queue: &gpu::Queue,
    mesh: TriangleMeshInput<'_>,
) -> Result<TriangleBlas> {
    mesh.validate()?;
    if !has_triangle_capacity(device, mesh.positions.len(), mesh.indices.len()) {
        return Err(RunnerError::Unsupported("ray-query triangle BLAS capacity"));
    }
    let vertex_count = mesh.positions.len() as u32;
    let index_count = mesh.indices.len() as u32;
    let positions: Vec<_> = mesh.positions.iter().map(|p| p.map(f32::to_le_bytes)).collect();
    let indices: Vec<_> = mesh.indices.iter().copied().map(u32::to_le_bytes).collect();
    let vertex_buffer = device.create_buffer_init(&gpu::util::BufferInitDescriptor {
        label: None,
        contents: positions.as_flattened().as_flattened(),
        usage: gpu::BufferUsages::BLAS_INPUT,
    });
    let index_buffer = device.create_buffer_init(&gpu::util::BufferInitDescriptor {
        label: None,
        contents: indices.as_flattened(),
        usage: gpu::BufferUsages::BLAS_INPUT,
    });
    let size = gpu::BlasTriangleGeometrySizeDescriptor {
        vertex_format: gpu::VertexFormat::Float32x3,
        vertex_count,
        index_format: Some(gpu::IndexFormat::Uint32),
        index_count: Some(index_count),
        // Opaque triangles can be committed directly by WGSL ray queries.
        flags: gpu::AccelerationStructureGeometryFlags::OPAQUE,
    };
    let blas = device.create_blas(
        &gpu::CreateBlasDescriptor {
            label: None,
            flags: gpu::AccelerationStructureFlags::PREFER_FAST_TRACE,
            update_mode: gpu::AccelerationStructureUpdateMode::Build,
        },
        gpu::BlasGeometrySizeDescriptors::Triangles { descriptors: vec![size.clone()] },
    );
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.build_acceleration_structures([&gpu::BlasBuildEntry {
        blas: &blas,
        geometry: gpu::BlasGeometries::TriangleGeometries(vec![gpu::BlasTriangleGeometry {
            size: &size,
            vertex_buffer: &vertex_buffer,
            first_vertex: 0,
            vertex_stride: TRIANGLE_VERTEX_STRIDE,
            index_buffer: Some(&index_buffer),
            first_index: Some(0),
            transform_buffer: None,
            transform_buffer_offset: None,
        }]),
    }], std::iter::empty());
    queue.submit([encoder.finish()]);
    Ok(TriangleBlas { blas, vertex_count, index_count })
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
    if transform.iter().any(|x| !x.is_finite()) || custom_data > 0x00ff_ffff {
        return Err(RunnerError::AbiMismatch);
    }
    Ok(())
}

/// Allocate a TLAS to rebuild in place as instance transforms or membership change.
pub fn create_dynamic_tlas(device: &gpu::Device, max_instances: u32) -> Result<gpu::Tlas> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query TLAS"));
    }
    if max_instances == 0 || max_instances > device.limits().max_tlas_instance_count {
        return Err(RunnerError::Capacity);
    }
    Ok(device.create_tlas(&gpu::CreateTlasDescriptor {
        label: None,
        max_instances,
        flags: gpu::AccelerationStructureFlags::PREFER_FAST_BUILD,
        update_mode: gpu::AccelerationStructureUpdateMode::Build,
    }))
}

/// Record a TLAS rebuild before any passes that query it. Use the same device for the
/// encoder and all acceleration structures, and submit BLAS builds before the TLAS build.
pub fn update_tlas(
    device: &gpu::Device,
    encoder: &mut gpu::CommandEncoder,
    tlas: &mut gpu::Tlas,
    instances: &[TlasInstanceDesc<'_>],
) -> Result<()> {
    if !device.features().contains(gpu::Features::EXPERIMENTAL_RAY_QUERY) {
        return Err(RunnerError::Unsupported("ray-query TLAS"));
    }
    let capacity = tlas.get().len();
    if instances.len() > capacity {
        return Err(RunnerError::Capacity);
    }
    for instance in instances {
        validate_tlas_instance(&instance.transform, instance.custom_data)?;
    }
    for (i, instance) in instances.iter().enumerate() {
        tlas[i] = Some(gpu::TlasInstance::new(
            instance.blas, instance.transform, instance.custom_data, instance.mask,
        ));
    }
    // A frame with fewer instances must remove the previous frame's trailing BLASes.
    tlas[instances.len()..capacity].fill(None);
    encoder.build_acceleration_structures(std::iter::empty(), [&*tlas]);
    Ok(())
}
