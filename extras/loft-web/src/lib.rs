//! Run a Loft bundle on a canvas or a texture shared with a browser host.
#![cfg(target_arch = "wasm32")]

use loft_ir::{DepthConvention, HostCaps, InstanceId, TableId, TextureDecl};
use loft_runner::{Runner, RunnerError, bundle, frame::FrameOptions, interop, storage};
use std::{collections::BTreeMap, sync::{Arc, OnceLock}};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;
use wgpu::{CurrentSurfaceTexture as Frame, TextureUsages};

const OUTPUT_USAGE: TextureUsages = TextureUsages::RENDER_ATTACHMENT
    .union(TextureUsages::COPY_SRC)
    .union(TextureUsages::TEXTURE_BINDING);

#[wasm_bindgen]
pub struct LoftView {
    runner: Runner,
    id: InstanceId,
    device: Arc<wgpu::Device>,
    queue: Arc<wgpu::Queue>,
    surface: Option<wgpu::Surface<'static>>,
    surface_config: Option<wgpu::SurfaceConfiguration>,
    color_format: wgpu::TextureFormat,
    color: wgpu::TextureView,
    max_texture_dim: u32,
    buffer_usages: BTreeMap<TableId, wgpu::BufferUsages>,
    declared_textures: BTreeMap<TableId, TextureDecl>,
    buffer_pools: BTreeMap<TableId, [Arc<wgpu::Buffer>; 2]>,
    texture_pools: BTreeMap<TableId, [Arc<wgpu::Texture>; 2]>,
    last_wave: u16,
    first_draw: Option<u16>,
    failure: Arc<OnceLock<String>>,
}

fn error(e: RunnerError) -> JsError {
    JsError::new(&format!("Loft runner: {e:?}"))
}

fn set_prop(obj: &js_sys::Object, key: &str, value: &JsValue) -> Result<(), JsError> {
    js_sys::Reflect::set(obj.as_ref(), &JsValue::from_str(key), value)
        .map(|_| ())
        .map_err(|e| JsError::new(&format!("JS property `{key}` failed: {e:?}")))
}

fn create_color_target(
    device: &wgpu::Device,
    width: u32,
    height: u32,
    format: wgpu::TextureFormat,
) -> wgpu::TextureView {
    device.create_texture(&wgpu::TextureDescriptor {
        label: Some("Loft output"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: OUTPUT_USAGE,
        view_formats: &[],
    }).create_view(&Default::default())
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

    /// Borrow the underlying GPUQueue for sharing with another WebGPU producer.
    #[wasm_bindgen(getter)]
    pub fn queue(&self) -> Result<JsValue, JsError> {
        self.check()?;
        self.queue.as_webgpu().cloned().map(Into::into)
            .ok_or_else(|| JsError::new("This queue has no browser WebGPU handle"))
    }

    /// Borrow a bound Loft table's underlying GPUBuffer. Its owner is the view.
    pub fn buffer(&self, table: u32) -> Result<JsValue, JsError> {
        self.check()?;
        self.runner.export_buffer(self.id, TableId(table))
            .and_then(|buffer| buffer.as_webgpu().cloned())
            .map(Into::into)
            .ok_or_else(|| JsError::new("Expected a bound Loft buffer table"))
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

    /// Allocate a 2-slot ping-pong GPUBuffer pool for an external buffer table,
    /// bind slot 0 immediately, and return `[slot0, slot1]` as JS `GPUBuffer` handles.
    pub fn create_ping_pong_buffers(&mut self, table: u32, byte_size: u32) -> Result<js_sys::Array, JsError> {
        self.check()?;
        let size = u64::from(byte_size);
        if size == 0 || !size.is_multiple_of(4) {
            return Err(JsError::new("Ping-pong buffer byte_size must be a non-zero multiple of 4"));
        }
        if size > self.device.limits().max_buffer_size {
            return Err(JsError::new("Ping-pong buffer exceeds WebGPU max_buffer_size"));
        }
        let tid = TableId(table);
        let usage = self.buffer_usages.get(&tid).copied()
            .ok_or_else(|| error(RunnerError::UnknownResource))?;
        let mk = |slot: u8| {
            Arc::new(self.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(if slot == 0 { "Loft ping-pong buf 0" } else { "Loft ping-pong buf 1" }),
                size,
                usage,
                mapped_at_creation: false,
            }))
        };
        let pair = [mk(0), mk(1)];
        let h0 = pair[0].as_webgpu().cloned()
            .ok_or_else(|| JsError::new("This buffer has no browser WebGPU handle"))?;
        let h1 = pair[1].as_webgpu().cloned()
            .ok_or_else(|| JsError::new("This buffer has no browser WebGPU handle"))?;
        self.runner.bind_external_buffer(self.id, tid, Arc::clone(&pair[0])).map_err(error)?;
        self.buffer_pools.insert(tid, pair);
        let arr = js_sys::Array::new();
        arr.push(&h0.into());
        arr.push(&h1.into());
        Ok(arr)
    }

    /// Swap the active external buffer binding to `slot` (0 or 1), optionally updating
    /// its active row count, and return the table's new resource epoch.
    pub fn swap_buffer_slot(&mut self, table: u32, slot: u8, active_rows: Option<u32>) -> Result<u32, JsError> {
        self.check()?;
        if slot > 1 {
            return Err(JsError::new("Ping-pong buffer slot must be 0 or 1"));
        }
        let tid = TableId(table);
        let buf = self.buffer_pools.get(&tid)
            .map(|pair| Arc::clone(&pair[usize::from(slot)]))
            .ok_or_else(|| JsError::new("No ping-pong buffer pool allocated for table"))?;
        self.runner.swap_external_buffer(self.id, tid, buf).map_err(error)?;
        if let Some(rows) = active_rows {
            self.runner.set_table_active(self.id, tid, rows).map_err(error)?;
        }
        let epoch = self.runner.table_info(self.id, tid)
            .map(|info| info.epoch)
            .ok_or_else(|| error(RunnerError::UnknownResource))?;
        Ok(epoch as u32)
    }

    /// Allocate a 2-slot ping-pong GPUTexture pool matching a texture table's format,
    /// extent, and usages, bind slot 0 immediately, and return `[slot0, slot1]` handles.
    /// View-scaled external texture pools must be recreated after `resize()`.
    pub fn create_ping_pong_textures(&mut self, table: u32) -> Result<js_sys::Array, JsError> {
        self.check()?;
        let tid = TableId(table);
        let desc = if let Some(existing) = self.runner.export_texture(self.id, tid) {
            wgpu::TextureDescriptor {
                label: None,
                size: existing.size(),
                mip_level_count: existing.mip_level_count(),
                sample_count: existing.sample_count(),
                dimension: existing.dimension(),
                format: existing.format(),
                usage: existing.usage(),
                view_formats: &[],
            }
        } else if let Some(mut decl) = self.declared_textures.get(&tid).copied() {
            if decl.extent[0] == 0 || decl.extent[1] == 0 {
                let view_tex = self.color.texture();
                decl.extent[0] = decl.extent[0].max(view_tex.width());
                decl.extent[1] = decl.extent[1].max(view_tex.height());
            }
            storage::attachment(decl, &self.device.limits()).map_err(error)?
        } else {
            return Err(JsError::new("Texture table has no bound handle or declared descriptor"));
        };
        let mk = |slot: u8| {
            Arc::new(self.device.create_texture(&wgpu::TextureDescriptor {
                label: Some(if slot == 0 { "Loft ping-pong tex 0" } else { "Loft ping-pong tex 1" }),
                ..desc.clone()
            }))
        };
        let pair = [mk(0), mk(1)];
        let h0 = pair[0].as_webgpu().cloned()
            .ok_or_else(|| JsError::new("This texture has no browser WebGPU handle"))?;
        let h1 = pair[1].as_webgpu().cloned()
            .ok_or_else(|| JsError::new("This texture has no browser WebGPU handle"))?;
        self.runner.swap_external_texture(self.id, tid, Arc::clone(&pair[0])).map_err(error)?;
        self.texture_pools.insert(tid, pair);
        let arr = js_sys::Array::new();
        arr.push(&h0.into());
        arr.push(&h1.into());
        Ok(arr)
    }

    /// Swap the active external texture binding to `slot` (0 or 1) and return its new epoch.
    pub fn swap_texture_slot(&mut self, table: u32, slot: u8) -> Result<u32, JsError> {
        self.check()?;
        if slot > 1 {
            return Err(JsError::new("Ping-pong texture slot must be 0 or 1"));
        }
        let tid = TableId(table);
        let tex = self.texture_pools.get(&tid)
            .map(|pair| Arc::clone(&pair[usize::from(slot)]))
            .ok_or_else(|| JsError::new("No ping-pong texture pool allocated for table"))?;
        self.runner.swap_external_texture(self.id, tid, tex).map_err(error)?;
        let epoch = self.runner.table_info(self.id, tid)
            .map(|info| info.epoch)
            .ok_or_else(|| error(RunnerError::UnknownResource))?;
        Ok(epoch as u32)
    }

    /// Drain sparse GPU outbox events as `{ events: [{ tag, instance_id, site_id, tick, payload }], dropped }`.
    pub fn drain_events(&mut self) -> Result<JsValue, JsError> {
        self.check()?;
        let (events, dropped) = self.runner.drain_events(self.id).map_err(error)?;
        let list = js_sys::Array::new();
        for ev in events {
            let obj = js_sys::Object::new();
            set_prop(&obj, "tag", &JsValue::from_f64(f64::from(ev.tag)))?;
            set_prop(&obj, "instance_id", &JsValue::from_f64(f64::from(ev.instance_id)))?;
            set_prop(&obj, "site_id", &JsValue::from_f64(f64::from(ev.site_id)))?;
            set_prop(&obj, "tick", &JsValue::from_f64(f64::from(ev.tick)))?;
            set_prop(&obj, "payload", &js_sys::Float32Array::from(ev.payload.as_slice()).into())?;
            list.push(&obj.into());
        }
        let out = js_sys::Object::new();
        set_prop(&out, "events", &list.into())?;
        set_prop(&out, "dropped", &JsValue::from_f64(f64::from(dropped)))?;
        Ok(out.into())
    }

    /// Resize the canvas surface, native output target, and all `view`-scaled Loft targets.
    pub fn resize(&mut self, width: u32, height: u32) -> Result<(), JsError> {
        self.check()?;
        if width == 0 || height == 0 || width.max(height) > self.max_texture_dim {
            return Err(JsError::new("Loft resize target exceeds WebGPU texture limits"));
        }
        self.runner.resize(self.id, width, height).map_err(error)?;
        if let (Some(surface), Some(config)) = (&self.surface, &mut self.surface_config) {
            config.width = width;
            config.height = height;
            surface.configure(&self.device, config);
        }
        self.color = create_color_target(&self.device, width, height, self.color_format);
        self.runner.prepare_frame(self.id, &self.color).map_err(error)?;
        self.check()
    }

    async fn create(
        width: u32,
        height: u32,
        canvas: Option<HtmlCanvasElement>,
        bytes: Vec<u8>,
    ) -> Result<LoftView, JsError> {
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
        let max_texture_dim = adapter.limits().max_texture_dimension_2d;
        if width.max(height) > max_texture_dim {
            return Err(JsError::new("Loft target exceeds WebGPU texture limits"));
        }
        let optional = wgpu::Features::SHADER_F16 | wgpu::Features::SUBGROUP;
        let required_features = adapter.features() & optional;
        let (device, queue) = adapter.request_device(&wgpu::DeviceDescriptor {
            required_features,
            required_limits: adapter.limits(),
            ..Default::default()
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
        let (surface_config, color_format) = if let Some(surface) = &surface {
            let mut config = surface.get_default_config(&adapter, width, height)
                .ok_or_else(|| JsError::new("No WebGPU canvas configuration"))?;
            config.usage |= TextureUsages::COPY_DST;
            surface.configure(&device, &config);
            let format = config.format.add_srgb_suffix();
            (Some(config), format)
        } else {
            (None, wgpu::TextureFormat::Rgba8UnormSrgb)
        };
        let color = create_color_target(&device, width, height, color_format);
        let buffer_usages = bundle.tables.iter()
            .filter(|t| t.id != loft_ir::execution::DESCRIPTOR)
            .map(|t| (t.id, interop::buffer_usage(&bundle, t.id)))
            .collect();
        let declared_textures = bundle.resources.textures.iter()
            .map(|t| (t.table, *t))
            .collect();
        let caps = HostCaps {
            depth_convention: DepthConvention::StandardZeroToOne,
            msaa_samples: 1,
            features: loft_runner::device_gpu_features(&device),
        };
        let mut runner = Runner::attach(Arc::clone(&device), Arc::clone(&queue), caps).with_adapter(adapter, None);
        let loaded = runner.load_bundle_for_frame(&bundle, &color, None);
        if let Some(e) = scope.pop().await { return Err(JsError::new(&e.to_string())); }
        let id = loaded.map_err(error)?;
        Ok(Self {
            runner,
            id,
            device,
            queue,
            surface,
            surface_config,
            color_format,
            color,
            max_texture_dim,
            buffer_usages,
            declared_textures,
            buffer_pools: BTreeMap::new(),
            texture_pools: BTreeMap::new(),
            last_wave,
            first_draw,
            failure,
        })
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
