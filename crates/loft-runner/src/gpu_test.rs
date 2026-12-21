//! Headless `wgpu` compute micro-test runner (`<30 ms`, zero window/surface overhead).
use crate::{Result, RunnerError, bindings, readback};
use std::borrow::Cow;
use wgpu::util::DeviceExt;

pub const DEFAULT_TEST_OUT_WORDS: usize = 64;

pub enum TestShader<'a> {
    Wgsl(&'a str),
    Naga(naga::Module),
}

pub fn discover_compute_entries(wgsl: &str, features: wgpu::Features) -> Result<Vec<String>> {
    let caps = wgpu_naga_bridge::features_to_naga_capabilities(features, wgpu::DownlevelFlags::all());
    let ir = loft_format::wgsl::parse(wgsl, caps).map_err(|e| RunnerError::InvalidShader(e.emit_to_string(wgsl)))?;
    Ok(ir
        .entry_points
        .iter()
        .filter(|ep| ep.stage == naga::ShaderStage::Compute)
        .map(|ep| ep.name.clone())
        .collect())
}

pub fn run_wgsl_compute_test(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    shader: TestShader<'_>,
    entry: &str,
    inputs_f32: &[f32],
    workgroups: [u32; 3],
) -> Result<Vec<f32>> {
    run_wgsl_compute_test_sized(device, queue, shader, entry, inputs_f32, DEFAULT_TEST_OUT_WORDS, workgroups)
}

pub fn run_wgsl_compute_test_sized(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    shader: TestShader<'_>,
    entry: &str,
    inputs_f32: &[f32],
    output_words: usize,
    workgroups: [u32; 3],
) -> Result<Vec<f32>> {
    let limits = device.limits();
    if workgroups.contains(&0)
        || workgroups.into_iter().any(|w| w > limits.max_compute_workgroups_per_dimension)
    {
        return Err(RunnerError::Capacity);
    }
    let out_words = output_words.max(1);
    let out_bytes = (out_words as u64).checked_mul(4);
    if out_bytes.is_none_or(|b| b > limits.max_buffer_size) {
        return Err(RunnerError::Capacity);
    }

    let (features, downlevel) = (device.features(), wgpu::DownlevelFlags::all());
    let caps = wgpu_naga_bridge::features_to_naga_capabilities(features, downlevel);
    let (ir, raw_wgsl) = match shader {
        TestShader::Wgsl(src) => (
            loft_format::wgsl::parse(src, caps).map_err(|e| RunnerError::InvalidShader(e.emit_to_string(src)))?,
            Some(src),
        ),
        TestShader::Naga(module) => (module, None),
    };
    let info = bindings::validator(features, downlevel)
        .validate(&ir)
        .map_err(|e| RunnerError::InvalidShader(raw_wgsl.map_or_else(|| format!("{e:?}"), |s| e.emit_to_string(s))))?;

    let ep_idx = ir
        .entry_points
        .iter()
        .position(|ep| ep.stage == naga::ShaderStage::Compute && ep.name == entry)
        .ok_or(RunnerError::UnknownResource)?;
    let usage = info.get_entry_point(ep_idx);

    let (mut in_slot, mut out_slot) = (None::<u32>, None::<u32>);
    for (handle, var) in ir.global_variables.iter() {
        let Some(binding) = var.binding.as_ref().filter(|_| !usage[handle].is_empty()) else { continue };
        if binding.group != 0 {
            return Err(RunnerError::AbiMismatch);
        }
        let read_only = match var.space {
            naga::AddressSpace::Storage { access } => access == naga::StorageAccess::LOAD,
            naga::AddressSpace::Function
            | naga::AddressSpace::Private
            | naga::AddressSpace::WorkGroup
            | naga::AddressSpace::Uniform
            | naga::AddressSpace::Handle
            | naga::AddressSpace::Immediate
            | naga::AddressSpace::TaskPayload
            | naga::AddressSpace::RayPayload
            | naga::AddressSpace::IncomingRayPayload => return Err(RunnerError::AbiMismatch),
        };
        if read_only {
            if in_slot.replace(binding.binding).is_some() {
                return Err(RunnerError::AbiMismatch);
            }
        } else if out_slot.replace(binding.binding).is_some() {
            return Err(RunnerError::AbiMismatch);
        }
    }
    let out_binding = out_slot.ok_or(RunnerError::AbiMismatch)?;

    let input_bytes: Vec<u8> = if inputs_f32.is_empty() {
        vec![0u8; 4]
    } else {
        inputs_f32.iter().flat_map(|v| v.to_le_bytes()).collect()
    };
    if input_bytes.len() as u64 > limits.max_buffer_size {
        return Err(RunnerError::Capacity);
    }
    let input_buf = in_slot.map(|_| {
        device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("gpu_test_in"),
            contents: &input_bytes,
            usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST,
        })
    });
    let out_zeros = vec![0u8; out_words * 4];
    let output_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("gpu_test_out"),
        contents: &out_zeros,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST,
    });

    let mut slots: Vec<(u32, bool, &wgpu::Buffer)> = Vec::with_capacity(2);
    if let (Some(slot), Some(buf)) = (in_slot, input_buf.as_ref()) {
        slots.push((slot, true, buf));
    }
    slots.push((out_binding, false, &output_buf));
    slots.sort_by_key(|(binding, _, _)| *binding);
    let bgl_entries: Vec<_> = slots
        .iter()
        .map(|&(binding, read_only, _)| bindings::slot(binding, wgpu::BufferBindingType::Storage { read_only }))
        .collect();
    let bg_entries: Vec<_> = slots
        .iter()
        .map(|&(binding, _, buf)| wgpu::BindGroupEntry { binding, resource: buf.as_entire_binding() })
        .collect();

    let bgl = bindings::layout(device, &bgl_entries);
    let bg = bindings::group(device, &bgl, &bg_entries);
    let pipe_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        label: None,
        bind_group_layouts: &[Some(&bgl)],
        immediate_size: 0,
    });

    let browser = cfg!(target_arch = "wasm32") && device.adapter_info().backend == wgpu::Backend::BrowserWebGpu;
    let source = if browser {
        let src = raw_wgsl.ok_or(RunnerError::Unsupported("BrowserWebGpu requires WGSL source"))?;
        wgpu::ShaderSource::Wgsl(Cow::Owned(src.to_owned()))
    } else {
        wgpu::ShaderSource::Naga(Cow::Owned(ir))
    };
    let module = device.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some("gpu_test"), source });
    let pipeline = crate::command::compute_pipeline(device, &pipe_layout, &module, entry, None);

    let mut enc = device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("gpu_test") });
    {
        let mut pass = enc.begin_compute_pass(&wgpu::ComputePassDescriptor { label: Some("gpu_test"), timestamp_writes: None });
        pass.set_pipeline(&pipeline);
        pass.set_bind_group(0, &bg, &[]);
        pass.dispatch_workgroups(workgroups[0], workgroups[1], workgroups[2]);
    }
    queue.submit([enc.finish()]);
    readback::read_buffer_f32(device, queue, &output_buf)
}
