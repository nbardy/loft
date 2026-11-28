//! Native device negotiation.
use super::Gpu;
use wgpu::Features as F;

pub(super) fn request_auto() -> Result<Gpu, String> {
    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env());
    let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
        power_preference: wgpu::PowerPreference::HighPerformance,
        ..Default::default()
    }))
    .map_err(|e| format!("no adapter: {e}"))?;
    let adapter_limits = adapter.limits();
    let mut features = adapter.features() & (F::TIMESTAMP_QUERY | F::PIPELINE_CACHE
        | F::TEXTURE_ADAPTER_SPECIFIC_FORMAT_FEATURES | F::SHADER_F16 | F::EXPERIMENTAL_RAY_QUERY);
    // The feature bit alone does not grant room to bind and build one acceleration structure.
    let traversal = features.contains(F::EXPERIMENTAL_RAY_QUERY)
        && [adapter_limits.max_blas_geometry_count, adapter_limits.max_blas_primitive_count,
            adapter_limits.max_tlas_instance_count, adapter_limits.max_acceleration_structures_per_shader_stage,
            adapter_limits.max_buffers_and_acceleration_structures_per_shader_stage].into_iter().all(|limit| limit > 0);
    features.set(F::EXPERIMENTAL_RAY_QUERY, traversal);
    let experimental_features = if traversal {
        #[allow(unsafe_code)]
        unsafe { wgpu::ExperimentalFeatures::enabled() }
    } else {
        Default::default()
    };
    let mut limits = wgpu::Limits {
        max_compute_invocations_per_workgroup: adapter_limits.max_compute_invocations_per_workgroup.min(384),
        ..Default::default()
    };
    if traversal {
        limits = loft_runner::ray_query::limits(limits, adapter_limits);
    }
    let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
        label: Some("loft-runner"),
        required_features: features,
        experimental_features,
        required_limits: limits,
        ..Default::default()
    }))
    .map_err(|e| format!("no device: {e}"))?;
    let info = adapter.get_info();
    Ok(Gpu {
        raw_adapter: adapter,
        device,
        queue,
        device_signature: format!("{} ({:?}) {} {}", info.name, info.backend, info.driver, info.driver_info),
        adapter: format!("{} ({:?})", info.name, info.backend),
        timestamps: features.contains(F::TIMESTAMP_QUERY),
        cache_key: features.contains(F::PIPELINE_CACHE).then(|| wgpu::util::pipeline_cache_key(&info)).flatten(),
    })
}
