use crate::{Result, Runner, RunnerError, command::{Dispatch, Pass, Work}};
use loft_ir::InstanceId;
use loft_std::pick::{decode, shader};
use std::sync::Arc;
use wgpu::util::DeviceExt;

pub use loft_ir::PickResult;

pub(crate) struct Source {
    vis: wgpu::Texture,
    depth: wgpu::Texture,
    inv_vp: [[f32; 4]; 4],
    pipeline: wgpu::ComputePipeline,
}

impl Source {
    /// Publish the textures and column-major inverse view-projection from the frame to pick.
    fn publish(
        source: &mut Option<Self>, device: &wgpu::Device,
        visibility: &wgpu::Texture,
        depth: &wgpu::Texture,
        inv_vp: [[f32; 4]; 4],
    ) -> Result<()> {
        use wgpu::{TextureDimension::D2, TextureFormat as F, TextureUsages as U};
        if visibility.format() != F::Rgba16Uint
            || !depth.format().has_depth_aspect()
            || visibility.dimension() != D2
            || depth.dimension() != D2
            || visibility.size() != depth.size()
            || depth.depth_or_array_layers() != 1
            || visibility.sample_count() != depth.sample_count()
            || !visibility.usage().contains(U::TEXTURE_BINDING)
            || !depth.usage().contains(U::TEXTURE_BINDING)
            || inv_vp.iter().flatten().any(|v| !v.is_finite())
        {
            return Err(RunnerError::AbiMismatch);
        }
        let pipeline = source
            .as_ref()
            .filter(|s| s.depth.sample_count() == depth.sample_count())
            .map(|s| s.pipeline.clone())
            .unwrap_or_else(|| {
                let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
                    label: Some("sample zero pick"),
                    source: wgpu::ShaderSource::Wgsl(shader(depth.sample_count() > 1).into()),
                });
                device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
                    label: Some("sample zero pick"),
                    layout: None,
                    module: &module,
                    entry_point: Some("read_pixel"),
                    compilation_options: Default::default(),
                    cache: None,
                })
            });
        *source = Some(Source {
            vis: visibility.clone(),
            depth: depth.clone(),
            inv_vp,
            pipeline,
        });
        Ok(())
    }

    fn pick_async(
        &self, device: &wgpu::Device, queue: &wgpu::Queue,
        px: [u32; 2],
        cb: Box<dyn FnOnce(Result<PickResult>) + Send>,
    ) -> Result<()> {
        let size = [self.vis.width(), self.vis.height()];
        if px[0] >= size[0] || px[1] >= size[1] {
            return Err(RunnerError::Capacity);
        }
        use wgpu::BufferUsages as U;
        let coord = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: None,
            contents: px.map(u32::to_le_bytes).as_flattened(),
            usage: U::UNIFORM,
        });
        let output = crate::storage::buffer(device, None, 12, U::STORAGE | U::COPY_SRC);
        let staging = crate::storage::buffer(device, Some("single pixel staging"),
            u64::from(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT), U::MAP_READ | U::COPY_DST);
        let vis = self.vis.create_view(&Default::default());
        let depth = self.depth.create_view(&wgpu::TextureViewDescriptor {
            aspect: wgpu::TextureAspect::DepthOnly,
            ..Default::default()
        });
        let resources = [wgpu::BindingResource::TextureView(&vis), wgpu::BindingResource::TextureView(&depth),
            coord.as_entire_binding(), output.as_entire_binding()];
        let entries: [_; 4] = std::array::from_fn(|i| wgpu::BindGroupEntry { binding: i as u32, resource: resources[i].clone() });
        let bind = crate::bindings::group(device, &self.pipeline.get_bind_group_layout(0), &entries);
        let mut enc = device.create_command_encoder(&Default::default());
        Pass::Compute(vec![Dispatch {
            pipeline: self.pipeline.clone(), groups: vec![bind], work: Work::Direct([1; 3]),
        }]).record(&mut enc, None);
        enc.copy_buffer_to_buffer(&output, 0, &staging, 0, Some(12));
        let pixels = staging.clone();
        let inv_vp = self.inv_vp;
        enc.map_buffer_on_submit(&staging, wgpu::MapMode::Read, ..12, move |mapped| {
            let result = if mapped.is_ok() {
                let result = pixels.get_mapped_range(..12).ok().map(|bytes| {
                    let words: [u32; 3] = std::array::from_fn(|i| u32::from_le_bytes(bytes.as_chunks::<4>().0[i]));
                    decode(words, px, size, inv_vp)
                });
                pixels.unmap();
                result
            } else {
                None
            };
            cb(result.ok_or(RunnerError::Readback));
        });
        queue.submit([enc.finish()]);
        Ok(())
    }
}

impl Runner {
    pub fn set_pick_source(&mut self, id: InstanceId, visibility: &wgpu::Texture, depth: &wgpu::Texture, inv_vp: [[f32; 4]; 4]) -> Result<()> {
        let d = Arc::clone(&self.device);
        Source::publish(&mut self.instance(id)?.pick_source, &d, visibility, depth, inv_vp)
    }

    pub fn pick_async(&mut self, id: InstanceId, px: [u32; 2], cb: Box<dyn FnOnce(Result<PickResult>) + Send>) -> Result<()> {
        let (d, q) = (Arc::clone(&self.device), Arc::clone(&self.queue));
        self.instance(id)?.pick_source.as_ref().ok_or(RunnerError::UnknownResource)?.pick_async(&d, &q, px, cb)
    }

    #[cfg(not(target_arch = "wasm32"))]
    pub fn pick_sync(&mut self, id: InstanceId, px: [u32; 2]) -> Result<PickResult> {
        let (tx, rx) = std::sync::mpsc::sync_channel(1);
        self.pick_async(
            id,
            px,
            Box::new(move |result| {
                let _ = tx.send(result);
            }),
        )?;
        self.device
            .poll(wgpu::PollType::wait_indefinitely())
            .map_err(|_| RunnerError::Unsupported("pick polling failed"))?;
        rx.recv().map_err(|_| RunnerError::Readback)?
    }
}
