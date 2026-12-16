//! Run a Loft bundle on a canvas or a texture shared with a browser host.
#![cfg(target_arch = "wasm32")]

use loft_ir::{DepthConvention, GpuFeatures, HostCaps, InstanceId, TableId};
use loft_runner::{Runner, RunnerError, bundle, frame::FrameOptions};
use std::sync::{Arc, OnceLock};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;
use wgpu::{CurrentSurfaceTexture as Frame, TextureUsages};

#[wasm_bindgen]
pub struct LoftView {
    runner: Runner,
    id: InstanceId,
    device: Arc<wgpu::Device>,
    queue: Arc<wgpu::Queue>,
    surface: Option<wgpu::Surface<'static>>,
    color: wgpu::TextureView,
    last_wave: u16,
    first_draw: Option<u16>,
    failure: Arc<OnceLock<String>>,
}

fn error(e: RunnerError) -> JsError {
    JsError::new(&format!("Loft runner: {e:?}"))
}

#[wasm_bindgen]
impl LoftView {
    #[wasm_bindgen]
    pub async fn open(canvas: HtmlCanvasElement, bytes: Vec<u8>) -> Result<LoftView, JsError> {
        Self::create(canvas.width(), canvas.height(), Some(canvas), bytes).await
    }

    /// Render to a sampleable sRGB texture, without acquiring a canvas or presenting.
    #[wasm_bindgen]
    pub async fn offscreen(width: u32, height: u32, bytes: Vec<u8>) -> Result<LoftView, JsError> {
        Self::create(width, height, None, bytes).await
    }

    /// Borrow the underlying GPUDevice for another WebGPU producer.
    #[wasm_bindgen(getter)]
    pub fn device(&self) -> Result<JsValue, JsError> {
        self.check()?;
        self.device.as_webgpu().cloned().map(Into::into)
            .ok_or_else(|| JsError::new("This device has no browser WebGPU handle"))
    }

    /// Borrow the result texture or a named texture table. Its owner is the view.
    pub fn texture(&self, table: Option<u32>) -> Result<JsValue, JsError> {
        self.check()?;
        let handle = match table {
            None => self.color.texture().as_webgpu().cloned(),
            Some(id) => self.runner.export_texture(self.id, TableId(id))
                .and_then(|texture| texture.as_webgpu().cloned()),
        };
        handle.map(Into::into).ok_or_else(|| JsError::new("Expected a Loft texture table"))
    }

    async fn create(width: u32, height: u32, canvas: Option<HtmlCanvasElement>, bytes: Vec<u8>) -> Result<LoftView, JsError> {
        let bundle = bundle::decode(&bytes).map_err(RunnerError::Bundle).map_err(error)?;
        let last_wave = loft_std::bundle::passes(&bundle.passes).map(|p| p.wave).max()
            .ok_or_else(|| JsError::new("Empty Loft schedule"))?;
        let first_draw = loft_std::bundle::passes(&bundle.passes)
            .filter(|p| matches!(p.run, loft_ir::PassRun::RenderBundle { .. })).map(|p| p.wave).min();
        if width == 0 || height == 0 { return Err(JsError::new("Empty Loft target")); }
        let gpu = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
        let surface = canvas.map(|c| gpu.create_surface(wgpu::SurfaceTarget::Canvas(c))).transpose()?;
        let adapter = gpu.request_adapter(&wgpu::RequestAdapterOptions {
            compatible_surface: surface.as_ref(), ..Default::default()
        }).await?;
        if width.max(height) > adapter.limits().max_texture_dimension_2d {
            return Err(JsError::new("Loft target exceeds WebGPU texture limits"));
        }
        let (device, queue) = adapter.request_device(&wgpu::DeviceDescriptor {
            required_limits: adapter.limits(), ..Default::default()
        }).await?;
        let (device, queue) = (Arc::new(device), Arc::new(queue));
        let failure = Arc::new(OnceLock::new());
        let lost = Arc::clone(&failure);
        device.set_device_lost_callback(move |reason, message| {
            let _ = lost.set(format!("WebGPU device lost ({reason:?}): {message}"));
        });
        let uncaptured = Arc::clone(&failure);
        device.on_uncaptured_error(Arc::new(move |e: wgpu::Error| { let _ = uncaptured.set(e.to_string()); }));
        let scope = device.push_error_scope(wgpu::ErrorFilter::Validation);
        // The runner uses the base texture format for its render pipelines. A canvas
        // requires unorm, so encode sRGB on the native target and copy its bytes.
        let format = if let Some(surface) = &surface {
            let mut config = surface.get_default_config(&adapter, width, height)
                .ok_or_else(|| JsError::new("No WebGPU canvas configuration"))?;
            config.usage |= TextureUsages::COPY_DST;
            surface.configure(&device, &config);
            config.format.add_srgb_suffix()
        } else { wgpu::TextureFormat::Rgba8UnormSrgb };
        let color = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("Loft output"),
            size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2,
            format,
            usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::COPY_SRC | TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        }).create_view(&Default::default());
        let caps = HostCaps { depth_convention: DepthConvention::StandardZeroToOne,
            msaa_samples: 1, features: GpuFeatures::empty() };
        let mut runner = Runner::attach(Arc::clone(&device), Arc::clone(&queue), caps).with_adapter(adapter, None);
        let loaded = runner.load_bundle_for_frame(&bundle, &color, None);
        if let Some(e) = scope.pop().await { return Err(JsError::new(&e.to_string())); }
        let id = loaded.map_err(error)?;
        Ok(Self { runner, id, device, queue, surface, color, last_wave, first_draw, failure })
    }

    pub fn write(&mut self, table: u32, bytes: &[u8]) -> Result<(), JsError> {
        self.check()?;
        self.runner.write_table_bytes(self.id, TableId(table), 0, bytes).map_err(error)
    }

    /// Read only the requested aligned byte range. Mapping yields to the browser.
    pub async fn read(&self, table: u32, offset: Option<u32>, length: Option<u32>) -> Result<Vec<u8>, JsError> {
        self.check()?;
        let src = self.runner.export_buffer(self.id, TableId(table)).ok_or_else(|| error(RunnerError::UnknownResource))?;
        let start = u64::from(offset.unwrap_or(0));
        let bytes = length.map_or_else(|| src.size().saturating_sub(start), u64::from);
        if !start.is_multiple_of(4) || !bytes.is_multiple_of(4) || start + bytes > src.size()
            || !src.usage().contains(wgpu::BufferUsages::COPY_SRC) {
            return Err(JsError::new("Invalid Loft table read"));
        }
        if bytes == 0 { return Ok(Vec::new()); }
        let dst = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Loft readback"), size: bytes, mapped_at_creation: false,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        });
        let mut enc = self.device.create_command_encoder(&Default::default());
        enc.copy_buffer_to_buffer(&src, start, &dst, 0, Some(bytes));
        let (done, wait) = futures_channel::oneshot::channel();
        enc.map_buffer_on_submit(&dst, wgpu::MapMode::Read, .., move |result| { let _ = done.send(result); });
        self.queue.submit([enc.finish()]);
        wait.await??;
        self.check()?;
        let data = dst.get_mapped_range(..)?.to_vec();
        dst.unmap();
        Ok(data)
    }

    /// Repeat the compute prefix in a single queue submission.
    pub fn step(&mut self, steps: u32, end_wave: u16, first_time: Option<f64>, dt: Option<f64>) -> Result<u32, JsError> {
        self.check()?;
        let (time, dt) = (first_time.unwrap_or(0.), dt.unwrap_or(0.));
        if end_wave > self.last_wave || self.first_draw.is_some_and(|wave| end_wave >= wave)
            || !time.is_finite() || !(time + dt * f64::from(steps)).is_finite() {
            return Err(JsError::new("Expected a compute-only prefix and finite step times"));
        }
        if steps == 0 { return Ok(0); }
        let omitted: Vec<_> = (0..=self.last_wave).filter(|&wave| wave > end_wave).collect();
        let mut enc = self.device.create_command_encoder(&Default::default());
        let mut commands = 0u32;
        for i in 0..steps {
            let options = FrameOptions { omit_waves: &omitted, ..Default::default() };
            let t = time + dt * f64::from(i);
            let frame = self.runner.encode_frame(self.id, &mut enc, &self.color, t, options).map_err(error)?;
            commands = commands.checked_add(frame.commands).ok_or_else(|| error(RunnerError::Capacity))?;
        }
        self.queue.submit([enc.finish()]);
        Ok(commands)
    }

    /// The optional range includes both endpoints. Simulation-only prefixes
    /// leave the current canvas alone, even over many pre-roll submissions.
    pub fn render(&mut self, time: f64, first_wave: Option<u16>, last_wave: Option<u16>) -> Result<u32, JsError> {
        self.check()?;
        let (start, end) = (first_wave.unwrap_or(0), last_wave.unwrap_or(self.last_wave));
        if start > end || end > self.last_wave || !time.is_finite() {
            return Err(JsError::new("Invalid Loft time or wave range"));
        }
        let omitted: Vec<_> = (0..=self.last_wave).filter(|wave| !(start..=end).contains(wave)).collect();
        let mut enc = self.device.create_command_encoder(&Default::default());
        let options = FrameOptions { omit_waves: &omitted, ..Default::default() };
        let record = self.runner.encode_frame(self.id, &mut enc, &self.color, time, options).map_err(error)?;
        let frame = if let Some(surface) = &self.surface && end == self.last_wave {
            let frame = match surface.get_current_texture() {
                Frame::Success(frame) | Frame::Suboptimal(frame) => frame,
                e @ (Frame::Timeout | Frame::Occluded | Frame::Outdated | Frame::Lost | Frame::Validation) =>
                    return Err(JsError::new(&format!("WebGPU canvas: {e:?}"))),
            };
            let src = self.color.texture();
            enc.copy_texture_to_texture(src.as_image_copy(), frame.texture.as_image_copy(), src.size());
            Some(frame)
        } else { None };
        self.queue.submit([enc.finish()]);
        if let Some(frame) = frame { self.queue.present(frame); }
        Ok(record.commands)
    }

    pub async fn idle(&self) -> Result<(), JsError> {
        let (done, wait) = futures_channel::oneshot::channel();
        self.queue.on_submitted_work_done(move || { let _ = done.send(()); });
        wait.await?;
        self.check()
    }

    fn check(&self) -> Result<(), JsError> {
        self.failure.get().map_or(Ok(()), |e| Err(JsError::new(e)))
    }
}
