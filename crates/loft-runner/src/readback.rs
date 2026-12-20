//! Synchronous one-shot readback and safe non-blocking `ReadbackRing` (zero `unsafe`).
use crate::{Result, RunnerError};
use std::{collections::VecDeque, sync::{Arc, Mutex}};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReadbackFormat { Raw, Rgb8 }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReadbackFrame {
    pub seq: u64, pub width: u32, pub height: u32, pub layers: u32, pub bytes_per_pixel: u32, pub data: Vec<u8>,
}

type SlotDone = Arc<Mutex<Option<Result<ReadbackFrame>>>>;
struct RingSlot { buffer: wgpu::Buffer, pending: Option<(u64, SlotDone)> }

enum RingKind {
    Buffer { byte_size: u64 },
    Texture {
        width: u32, height: u32, layers: u32, format: wgpu::TextureFormat, aspect: wgpu::TextureAspect,
        bpp: u32, used_row: u32, pitch: u32, output: ReadbackFormat, swap_rb: bool,
    },
}

/// Safe non-blocking multi-slot readback ring (`map_buffer_on_submit`, 0 `wait_indefinitely()`).
pub struct ReadbackRing {
    slots: Vec<RingSlot>, ready: VecDeque<ReadbackFrame>, next_seq: u64, dropped: u64, kind: RingKind,
}

impl ReadbackRing {
    pub const DEFAULT_SLOTS: usize = 3;

    pub fn for_buffer(device: &wgpu::Device, byte_size: u64, slot_count: usize) -> Result<Self> {
        if slot_count == 0 || byte_size == 0 || !byte_size.is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT) {
            return Err(RunnerError::AbiMismatch);
        }
        if byte_size > device.limits().max_buffer_size || byte_size > u64::from(u32::MAX) { return Err(RunnerError::Capacity); }
        Ok(Self::new_ring(device, byte_size, slot_count, "readback buffer ring", RingKind::Buffer { byte_size }))
    }

    pub fn for_texture(
        device: &wgpu::Device, width: u32, height: u32, layers: u32,
        format: wgpu::TextureFormat, output: ReadbackFormat, slot_count: usize,
    ) -> Result<Self> {
        if slot_count == 0 || width == 0 || height == 0 || layers == 0 || format.block_dimensions() != (1, 1) {
            return Err(RunnerError::AbiMismatch);
        }
        let aspect = texture_aspect(format);
        let bpp = format.block_copy_size(Some(aspect)).ok_or(RunnerError::AbiMismatch)?;
        let swap_rb = match output {
            ReadbackFormat::Raw => false,
            ReadbackFormat::Rgb8 => {
                if format == wgpu::TextureFormat::Rgba8Unorm || format == wgpu::TextureFormat::Rgba8UnormSrgb {
                    false
                } else if format == wgpu::TextureFormat::Bgra8Unorm || format == wgpu::TextureFormat::Bgra8UnormSrgb {
                    true
                } else {
                    return Err(RunnerError::AbiMismatch);
                }
            }
        };
        let used_row = width.checked_mul(bpp).ok_or(RunnerError::Capacity)?;
        let pitch = used_row.checked_next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT).ok_or(RunnerError::Capacity)?;
        let total = u64::from(pitch).checked_mul(u64::from(height)).and_then(|v| v.checked_mul(u64::from(layers))).ok_or(RunnerError::Capacity)?;
        if total > device.limits().max_buffer_size { return Err(RunnerError::Capacity); }
        Ok(Self::new_ring(device, total, slot_count, "readback texture ring", RingKind::Texture { width, height, layers, format, aspect, bpp, used_row, pitch, output, swap_rb }))
    }

    pub fn for_texture_rgb512(device: &wgpu::Device, batch_layers: u32) -> Result<Self> {
        Self::for_texture(device, 512, 512, batch_layers.max(1), wgpu::TextureFormat::Rgba8UnormSrgb, ReadbackFormat::Rgb8, Self::DEFAULT_SLOTS)
    }

    fn new_ring(device: &wgpu::Device, size: u64, count: usize, label: &str, kind: RingKind) -> Self {
        use wgpu::BufferUsages as U;
        let slots = (0..count).map(|_| RingSlot { buffer: crate::storage::buffer(device, Some(label), size, U::COPY_DST | U::MAP_READ), pending: None }).collect();
        Self { slots, ready: VecDeque::with_capacity(count), next_seq: 0, dropped: 0, kind }
    }

    pub fn slot_count(&self) -> usize { self.slots.len() }
    pub fn dropped(&self) -> u64 { self.dropped }
    pub fn in_flight(&self) -> usize { self.slots.iter().filter(|s| s.pending.is_some()).count() }

    pub fn enqueue_buffer(&mut self, encoder: &mut wgpu::CommandEncoder, src: &wgpu::Buffer, src_offset: u64) -> Result<u64> {
        let RingKind::Buffer { byte_size } = self.kind else { return Err(RunnerError::AbiMismatch); };
        if !src.usage().contains(wgpu::BufferUsages::COPY_SRC) || !src_offset.is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT)
            || src_offset.checked_add(byte_size).is_none_or(|end| end > src.size())
        { return Err(RunnerError::AbiMismatch); }
        self.enqueue(
            encoder,
            |enc, dst| enc.copy_buffer_to_buffer(src, src_offset, dst, 0, Some(byte_size)),
            move |seq, bytes| ReadbackFrame { seq, width: byte_size as u32, height: 1, layers: 1, bytes_per_pixel: 1, data: bytes.to_vec() },
        )
    }

    pub fn enqueue_texture(&mut self, encoder: &mut wgpu::CommandEncoder, texture: &wgpu::Texture, mip_level: u32) -> Result<u64> {
        let RingKind::Texture { width, height, layers, format, aspect, bpp, used_row, pitch, output, swap_rb } = self.kind else {
            return Err(RunnerError::AbiMismatch);
        };
        if !texture.usage().contains(wgpu::TextureUsages::COPY_SRC) || texture.sample_count() != 1
            || mip_level >= texture.mip_level_count() || texture.format() != format
        { return Err(RunnerError::AbiMismatch); }
        let ext = texture.size().mip_level_size(mip_level, texture.dimension());
        if (ext.width, ext.height, ext.depth_or_array_layers) != (width, height, layers) { return Err(RunnerError::AbiMismatch); }
        let out_bpp = match output { ReadbackFormat::Raw => bpp, ReadbackFormat::Rgb8 => 3 };
        self.enqueue(
            encoder,
            |enc, dst| enc.copy_texture_to_buffer(
                wgpu::TexelCopyTextureInfo { mip_level, aspect, ..texture.as_image_copy() },
                wgpu::TexelCopyBufferInfo { buffer: dst, layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(pitch), rows_per_image: Some(height) } },
                wgpu::Extent3d { width, height, depth_or_array_layers: layers },
            ),
            move |seq, bytes| ReadbackFrame {
                seq, width, height, layers, bytes_per_pixel: out_bpp,
                data: unpack_texture_rows(bytes, pitch as usize, used_row as usize, output, swap_rb),
            },
        )
    }

    fn enqueue(
        &mut self,
        encoder: &mut wgpu::CommandEncoder,
        copy_cmd: impl FnOnce(&mut wgpu::CommandEncoder, &wgpu::Buffer),
        build: impl FnOnce(u64, &[u8]) -> ReadbackFrame + Send + 'static,
    ) -> Result<u64> {
        self.collect_ready();
        let start = (self.next_seq as usize) % self.slots.len();
        let idx = (0..self.slots.len()).map(|o| (start + o) % self.slots.len()).find(|&i| self.slots[i].pending.is_none()).ok_or(RunnerError::Capacity)?;
        let seq = self.next_seq;
        self.next_seq = seq.checked_add(1).ok_or(RunnerError::Capacity)?;
        let slot = &mut self.slots[idx];
        let copy = slot.buffer.clone();
        copy_cmd(encoder, &copy);
        let done: SlotDone = Arc::new(Mutex::new(None));
        slot.pending = Some((seq, Arc::clone(&done)));
        encoder.map_buffer_on_submit(&slot.buffer, wgpu::MapMode::Read, .., move |status| {
            let result = status.map_err(|_| RunnerError::Readback).and_then(|()| {
                let frame = copy.get_mapped_range(..).map_err(|_| RunnerError::Readback).map(|b| build(seq, &b));
                copy.unmap();
                frame
            });
            *done.lock().unwrap() = Some(result);
        });
        Ok(seq)
    }

    pub fn poll(&mut self, device: &wgpu::Device) { let _ = device.poll(wgpu::PollType::Poll); self.collect_ready(); }
    pub fn try_consume(&mut self, device: &wgpu::Device) -> Option<ReadbackFrame> { self.poll(device); self.ready.pop_front() }

    pub fn try_consume_latest(&mut self, device: &wgpu::Device) -> Option<ReadbackFrame> {
        self.poll(device);
        let newest = self.ready.pop_back()?;
        self.dropped = self.dropped.saturating_add(self.ready.len() as u64);
        self.ready.clear();
        Some(newest)
    }

    fn collect_ready(&mut self) {
        let mut completed = Vec::new();
        for slot in &mut self.slots {
            let ready = slot.pending.as_ref().and_then(|(_, done)| done.lock().unwrap().take());
            if let Some(result) = ready {
                slot.pending = None;
                if let Ok(frame) = result { completed.push(frame); }
            }
        }
        completed.sort_by_key(|f| f.seq);
        self.ready.extend(completed);
    }
}

fn texture_aspect(format: wgpu::TextureFormat) -> wgpu::TextureAspect {
    if format == wgpu::TextureFormat::Depth32Float { wgpu::TextureAspect::DepthOnly } else { wgpu::TextureAspect::All }
}

fn unpack_texture_rows(padded: &[u8], pitch: usize, used: usize, output: ReadbackFormat, swap_rb: bool) -> Vec<u8> {
    let rows = padded.len() / pitch;
    match output {
        ReadbackFormat::Raw => {
            let mut out = Vec::with_capacity(rows * used);
            for row in padded.chunks_exact(pitch) { out.extend_from_slice(&row[..used]); }
            out
        }
        ReadbackFormat::Rgb8 => {
            let mut out = Vec::with_capacity(rows * (used / 4) * 3);
            for row in padded.chunks_exact(pitch) {
                for px in row[..used].as_chunks::<4>().0 {
                    if swap_rb { out.extend_from_slice(&[px[2], px[1], px[0]]); } else { out.extend_from_slice(&px[..3]); }
                }
            }
            out
        }
    }
}

pub fn read_buffer(device: &wgpu::Device, queue: &wgpu::Queue, buffer: &wgpu::Buffer) -> Result<Vec<u8>> {
    if !buffer.usage().contains(wgpu::BufferUsages::COPY_SRC) || !buffer.size().is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT) {
        return Err(RunnerError::AbiMismatch);
    }
    if buffer.size() == 0 { return Ok(Vec::new()); }
    read_copy(device, queue, buffer.size(), |enc, read| enc.copy_buffer_to_buffer(buffer, 0, read, 0, Some(read.size())))
}

/// Read the buffer as little-endian f32 words, including any row padding.
pub fn read_buffer_f32(device: &wgpu::Device, queue: &wgpu::Queue, buffer: &wgpu::Buffer) -> Result<Vec<f32>> {
    Ok(read_buffer(device, queue, buffer)?.as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect())
}

pub fn read_texture(device: &wgpu::Device, queue: &wgpu::Queue, texture: &wgpu::Texture, level: u32) -> Result<Vec<u8>> {
    if !texture.usage().contains(wgpu::TextureUsages::COPY_SRC) || texture.sample_count() != 1
        || level >= texture.mip_level_count() || texture.format().block_dimensions() != (1, 1)
    { return Err(RunnerError::AbiMismatch); }
    let aspect = texture_aspect(texture.format());
    let pixel = texture.format().block_copy_size(Some(aspect)).ok_or(RunnerError::AbiMismatch)?;
    let extent = texture.size().mip_level_size(level, texture.dimension());
    let used = extent.width.checked_mul(pixel).ok_or(RunnerError::Capacity)?;
    let pitch = used.checked_next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT).ok_or(RunnerError::Capacity)?;
    let size = u64::from(pitch) * u64::from(extent.height) * u64::from(extent.depth_or_array_layers);
    let padded = read_copy(device, queue, size, |enc, read| enc.copy_texture_to_buffer(
        wgpu::TexelCopyTextureInfo { mip_level: level, aspect, ..texture.as_image_copy() },
        wgpu::TexelCopyBufferInfo { buffer: read, layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(pitch), rows_per_image: Some(extent.height) } },
        extent,
    ))?;
    Ok(unpack_texture_rows(&padded, pitch as usize, used as usize, ReadbackFormat::Raw, false))
}

#[cfg(not(target_arch = "wasm32"))]
fn read_copy(device: &wgpu::Device, queue: &wgpu::Queue, size: u64, copy: impl FnOnce(&mut wgpu::CommandEncoder, &wgpu::Buffer)) -> Result<Vec<u8>> {
    if size > device.limits().max_buffer_size { return Err(RunnerError::Capacity); }
    let read = crate::storage::buffer(device, None, size, wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST);
    let mut encoder = device.create_command_encoder(&Default::default());
    copy(&mut encoder, &read);
    let (tx, rx) = std::sync::mpsc::sync_channel(1);
    encoder.map_buffer_on_submit(&read, wgpu::MapMode::Read, .., move |r| { let _ = tx.send(r); });
    queue.submit([encoder.finish()]);
    device.poll(wgpu::PollType::wait_indefinitely()).map_err(|_| RunnerError::Readback)?;
    rx.recv().map_err(|_| RunnerError::Readback)?.map_err(|_| RunnerError::Readback)?;
    Ok(read.get_mapped_range(..).map_err(|_| RunnerError::Readback)?.to_vec())
}

#[cfg(target_arch = "wasm32")]
fn read_copy(_: &wgpu::Device, _: &wgpu::Queue, _: u64, _: impl FnOnce(&mut wgpu::CommandEncoder, &wgpu::Buffer)) -> Result<Vec<u8>> {
    Err(RunnerError::Unsupported("synchronous GPU readback on WebGPU"))
}
