//! Native device negotiation.
use super::Gpu;
use wgpu::Features as F;

pub(super) fn request_auto() -> Result<Gpu, String> {
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env());
    let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
        power_preference: wgpu::PowerPreference::HighPerformance, ..Default::default()
    })).map_err(|e| format!("no adapter: {e}"))?;
    let al = adapter.limits();
    let wanted = F::TIMESTAMP_QUERY
        | F::PIPELINE_CACHE
        | F::TEXTURE_ADAPTER_SPECIFIC_FORMAT_FEATURES
        | F::SHADER_F16
        | F::SUBGROUP
        | F::SHADER_FLOAT32_ATOMIC
        | F::EXPERIMENTAL_RAY_QUERY
        | F::EXPERIMENTAL_COOPERATIVE_MATRIX
        | F::MULTI_DRAW_INDIRECT_COUNT
        | F::TEXTURE_BINDING_ARRAY;
    let mut features = adapter.features() & wanted;
    // The feature bit alone does not grant room to bind and build one acceleration structure.
    let traversal = features.contains(F::EXPERIMENTAL_RAY_QUERY) && [
        al.max_blas_geometry_count, al.max_blas_primitive_count, al.max_tlas_instance_count,
        al.max_acceleration_structures_per_shader_stage, al.max_buffers_and_acceleration_structures_per_shader_stage,
    ].into_iter().all(|limit| limit > 0);
    features.set(F::EXPERIMENTAL_RAY_QUERY, traversal);
    let coop = features.contains(F::EXPERIMENTAL_COOPERATIVE_MATRIX);
    let mut limits = wgpu::Limits {
        max_compute_invocations_per_workgroup: al.max_compute_invocations_per_workgroup.min(384),
        max_compute_workgroup_storage_size: al.max_compute_workgroup_storage_size.min(64 * 1024),
        max_storage_buffers_per_shader_stage: al.max_storage_buffers_per_shader_stage.min(32),
        max_storage_buffer_binding_size: al.max_storage_buffer_binding_size.min(1024 * 1024 * 1024),
        max_buffer_size: al.max_buffer_size.min(2 * 1024 * 1024 * 1024),
        max_color_attachment_bytes_per_sample: al.max_color_attachment_bytes_per_sample.min(64),
        ..Default::default()
    };
    if traversal { limits = loft_runner::ray_query::limits(limits, al); }
    let request = |req_features: F| {
        let experimental = req_features.intersects(F::EXPERIMENTAL_RAY_QUERY | F::EXPERIMENTAL_COOPERATIVE_MATRIX);
        #[allow(unsafe_code)]
        let experimental_features = if experimental { unsafe { wgpu::ExperimentalFeatures::enabled() } } else { Default::default() };
        pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            label: Some("loft-runner"),
            required_features: req_features,
            experimental_features,
            required_limits: limits.clone(),
            ..Default::default()
        }))
    };
    let (device, queue) = match request(features) {
        Ok(pair) => pair,
        Err(_) if coop => {
            features.remove(F::EXPERIMENTAL_COOPERATIVE_MATRIX);
            request(features).map_err(|e| format!("no device: {e}"))?
        }
        Err(e) => return Err(format!("no device: {e}")),
    };
    let info = adapter.get_info();
    Ok(Gpu {
        raw_adapter: adapter, device, queue,
        device_signature: format!("{} ({:?}) {} {}", info.name, info.backend, info.driver, info.driver_info),
        adapter: format!("{} ({:?})", info.name, info.backend),
        timestamps: features.contains(F::TIMESTAMP_QUERY),
        cache_key: features.contains(F::PIPELINE_CACHE).then(|| wgpu::util::pipeline_cache_key(&info)).flatten(),
    })
}
