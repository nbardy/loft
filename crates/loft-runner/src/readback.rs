//! Synchronous one-shot readback and safe non-blocking `ReadbackRing` (zero `unsafe`).
use crate::{Result, RunnerError};
use std::{collections::VecDeque, sync::{Arc, Mutex}};

/// Pixel packing selected when consuming a texture frame from [`ReadbackRing`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReadbackFormat {
    /// Tightly packed native texel bytes (row alignment padding stripped) or raw buffer bytes.
    Raw,
    /// Pack 4-byte RGBA/BGRA texels into tightly packed 3-byte RGB (e.g. 512x512 RL visual batches).
    Rgb8,
}

/// Completed readback payload delivered by [`ReadbackRing::try_consume`] or [`ReadbackRing::try_consume_latest`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReadbackFrame {
    pub seq: u64,
    pub width: u32,
    pub height: u32,
    pub layers: u32,
    pub bytes_per_pixel: u32,
    pub data: Vec<u8>,
}

type SlotDone = Arc<Mutex<Option<Result<ReadbackFrame>>>>;

struct RingSlot {
    buffer: wgpu::Buffer,
    pending: Option<(u64, SlotDone)>,
}

enum RingKind {
    Buffer { byte_size: u64 },
    Texture {
        width: u32,
        height: u32,
        layers: u32,
        aspect: wgpu::TextureAspect,
        bytes_per_pixel: u32,
        unpadded_bytes_per_row: u32,
        padded_bytes_per_row: u32,
        output: ReadbackFormat,
    },
}

/// Safe non-blocking multi-slot readback ring generalizing `Outbox`'s `map_buffer_on_submit` pipeline
/// for both GPU buffers and 2D/batched-array textures (never calls `wait_indefinitely()`).
pub struct ReadbackRing {
    slots: Vec<RingSlot>,
    ready: VecDeque<ReadbackFrame>,
    next_seq: u64,
    dropped: u64,
    kind: RingKind,
}

impl ReadbackRing {
    /// Default 3-slot ring depth matching `Outbox` (1 GPU in-flight, 1 mapping, 1 host-consumable).
    pub const DEFAULT_SLOTS: usize = 3;

    /// Create an async readback ring for a fixed-size storage/staging buffer region.
    pub fn for_buffer(device: &wgpu::Device, byte_size: u64, slot_count: usize) -> Result<Self> {
        if slot_count == 0 || byte_size == 0 || !byte_size.is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT) {
            return Err(RunnerError::AbiMismatch);
        }
        if byte_size > device.limits().max_buffer_size {
            return Err(RunnerError::Capacity);
        }
        let slots = allocate_ring_slots(device, byte_size, slot_count, "readback buffer ring");
        Ok(Self {
            slots,
            ready: VecDeque::with_capacity(slot_count),
            next_seq: 0,
            dropped: 0,
            kind: RingKind::Buffer { byte_size },
        })
    }

    /// Create an async readback ring for a 2D or batched 2D-array texture (`layers >= 1`).
    pub fn for_texture(
        device: &wgpu::Device,
        width: u32,
        height: u32,
        layers: u32,
        format: wgpu::TextureFormat,
        output: ReadbackFormat,
        slot_count: usize,
    ) -> Result<Self> {
        if slot_count == 0 || width == 0 || height == 0 || layers == 0 || format.block_dimensions() != (1, 1) {
            return Err(RunnerError::AbiMismatch);
        }
        let aspect = texture_aspect(format);
        let bytes_per_pixel = format.block_copy_size(Some(aspect)).ok_or(RunnerError::AbiMismatch)?;
        if output == ReadbackFormat::Rgb8 && bytes_per_pixel != 4 {
            return Err(RunnerError::AbiMismatch);
        }
        let unpadded_bytes_per_row = width.checked_mul(bytes_per_pixel).ok_or(RunnerError::Capacity)?;
        let padded_bytes_per_row = unpadded_bytes_per_row
            .checked_next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT)
            .ok_or(RunnerError::Capacity)?;
        let total_size = u64::from(padded_bytes_per_row)
            .checked_mul(u64::from(height))
            .and_then(|v| v.checked_mul(u64::from(layers)))
            .ok_or(RunnerError::Capacity)?;
        if total_size > device.limits().max_buffer_size {
            return Err(RunnerError::Capacity);
        }
        let slots = allocate_ring_slots(device, total_size, slot_count, "readback texture ring");
        Ok(Self {
            slots,
            ready: VecDeque::with_capacity(slot_count),
            next_seq: 0,
            dropped: 0,
            kind: RingKind::Texture {
                width,
                height,
                layers,
                aspect,
                bytes_per_pixel,
                unpadded_bytes_per_row,
                padded_bytes_per_row,
                output,
            },
        })
    }

    /// Convenience constructor for 512x512 batched RGB8 texture readback (`batch_layers >= 1`, 3 slots).
    pub fn for_texture_rgb512(device: &wgpu::Device, batch_layers: u32) -> Result<Self> {
        Self::for_texture(
            device,
            512,
            512,
            batch_layers.max(1),
            wgpu::TextureFormat::Rgba8UnormSrgb,
            ReadbackFormat::Rgb8,
            Self::DEFAULT_SLOTS,
        )
    }

    pub fn slot_count(&self) -> usize { self.slots.len() }
    pub fn dropped(&self) -> u64 { self.dropped }
    pub fn in_flight(&self) -> usize { self.slots.iter().filter(|s| s.pending.is_some()).count() }

    /// Enqueue a non-blocking GPU-to-CPU buffer copy into the next free ring slot.
    /// Returns `Err(RunnerError::Capacity)` if all slots are still in flight (never stalls).
    pub fn enqueue_buffer(
        &mut self,
        encoder: &mut wgpu::CommandEncoder,
        src: &wgpu::Buffer,
        src_offset: u64,
    ) -> Result<u64> {
        let RingKind::Buffer { byte_size } = self.kind else { return Err(RunnerError::AbiMismatch); };
        if !src.usage().contains(wgpu::BufferUsages::COPY_SRC)
            || !src_offset.is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT)
            || src_offset.checked_add(byte_size).is_none_or(|end| end > src.size())
        {
            return Err(RunnerError::AbiMismatch);
        }
        self.collect_ready();
        let slot_index = self.find_free_slot().ok_or(RunnerError::Capacity)?;
        let seq = self.next_seq;
        self.next_seq = seq.checked_add(1).ok_or(RunnerError::Capacity)?;
        let slot = &mut self.slots[slot_index];
        let copy = slot.buffer.clone();
        encoder.copy_buffer_to_buffer(src, src_offset, &copy, 0, Some(byte_size));
        let done: SlotDone = Arc::new(Mutex::new(None));
        slot.pending = Some((seq, Arc::clone(&done)));
        encoder.map_buffer_on_submit(&slot.buffer, wgpu::MapMode::Read, .., move |status| {
            let result = status.map_err(|_| RunnerError::Readback).and_then(|()| {
                let data = copy.get_mapped_range(..)
                    .map_err(|_| RunnerError::Readback)
                    .map(|bytes| bytes.to_vec());
                copy.unmap();
                data.map(|data| ReadbackFrame {
                    seq,
                    width: byte_size as u32,
                    height: 1,
                    layers: 1,
                    bytes_per_pixel: 1,
                    data,
                })
            });
            *done.lock().unwrap() = Some(result);
        });
        Ok(seq)
    }

    /// Enqueue a non-blocking GPU-to-CPU texture (or batched 2D-array) copy into the next free ring slot.
    /// Returns `Err(RunnerError::Capacity)` if all slots are still in flight (never stalls).
    pub fn enqueue_texture(
        &mut self,
        encoder: &mut wgpu::CommandEncoder,
        texture: &wgpu::Texture,
        mip_level: u32,
    ) -> Result<u64> {
        let RingKind::Texture {
            width,
            height,
            layers,
            aspect,
            bytes_per_pixel,
            unpadded_bytes_per_row,
            padded_bytes_per_row,
            output,
        } = self.kind else {
            return Err(RunnerError::AbiMismatch);
        };
        if !texture.usage().contains(wgpu::TextureUsages::COPY_SRC)
            || texture.sample_count() != 1
            || mip_level >= texture.mip_level_count()
            || texture.format().block_dimensions() != (1, 1)
            || texture.format().block_copy_size(Some(texture_aspect(texture.format()))) != Some(bytes_per_pixel)
        {
            return Err(RunnerError::AbiMismatch);
        }
        let extent = texture.size().mip_level_size(mip_level, texture.dimension());
        if extent.width != width || extent.height != height || extent.depth_or_array_layers != layers {
            return Err(RunnerError::AbiMismatch);
        }
        self.collect_ready();
        let slot_index = self.find_free_slot().ok_or(RunnerError::Capacity)?;
        let seq = self.next_seq;
        self.next_seq = seq.checked_add(1).ok_or(RunnerError::Capacity)?;
        let slot = &mut self.slots[slot_index];
        let copy = slot.buffer.clone();
        encoder.copy_texture_to_buffer(
            wgpu::TexelCopyTextureInfo { mip_level, aspect, ..texture.as_image_copy() },
            wgpu::TexelCopyBufferInfo {
                buffer: &copy,
                layout: wgpu::TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(padded_bytes_per_row),
                    rows_per_image: Some(height),
                },
            },
            wgpu::Extent3d { width, height, depth_or_array_layers: layers },
        );
        let done: SlotDone = Arc::new(Mutex::new(None));
        slot.pending = Some((seq, Arc::clone(&done)));
        encoder.map_buffer_on_submit(&slot.buffer, wgpu::MapMode::Read, .., move |status| {
            let result = status.map_err(|_| RunnerError::Readback).and_then(|()| {
                let packed = copy.get_mapped_range(..)
                    .map_err(|_| RunnerError::Readback)
                    .map(|bytes| unpack_texture_rows(&bytes, padded_bytes_per_row as usize, unpadded_bytes_per_row as usize, output));
                copy.unmap();
                packed.map(|data| ReadbackFrame {
                    seq,
                    width,
                    height,
                    layers,
                    bytes_per_pixel: match output {
                        ReadbackFormat::Raw => bytes_per_pixel,
                        ReadbackFormat::Rgb8 => 3,
                    },
                    data,
                })
            });
            *done.lock().unwrap() = Some(result);
        });
        Ok(seq)
    }

    /// Drive non-blocking completion callbacks (`PollType::Poll`, never blocks) and harvest finished slots.
    pub fn poll(&mut self, device: &wgpu::Device) {
        let _ = device.poll(wgpu::PollType::Poll);
        self.collect_ready();
    }

    /// Consume the oldest completed readback frame without blocking.
    pub fn try_consume(&mut self, device: &wgpu::Device) -> Option<ReadbackFrame> {
        self.poll(device);
        self.ready.pop_front()
    }

    /// Consume the newest completed readback frame without blocking, dropping any older queued frames
    /// (latest-wins mailbox semantics for decoupled multi-rate ML loops).
    pub fn try_consume_latest(&mut self, device: &wgpu::Device) -> Option<ReadbackFrame> {
        self.poll(device);
        if self.ready.is_empty() { return None; }
        let newest = self.ready.pop_back();
        self.dropped = self.dropped.saturating_add(self.ready.len() as u64);
        self.ready.clear();
        newest
    }

    fn find_free_slot(&self) -> Option<usize> {
        let start = (self.next_seq as usize) % self.slots.len();
        (0..self.slots.len())
            .map(|offset| (start + offset) % self.slots.len())
            .find(|&idx| self.slots[idx].pending.is_none())
    }

    fn collect_ready(&mut self) {
        let mut completed = Vec::new();
        for slot in &mut self.slots {
            let ready = slot.pending.as_ref().and_then(|(_, done)| done.lock().unwrap().take());
            if let Some(result) = ready {
                slot.pending = None;
                if let Ok(frame) = result {
                    completed.push(frame);
                }
            }
        }
        completed.sort_by_key(|f| f.seq);
        self.ready.extend(completed);
    }
}

fn allocate_ring_slots(device: &wgpu::Device, size: u64, count: usize, label: &str) -> Vec<RingSlot> {
    use wgpu::BufferUsages as U;
    (0..count)
        .map(|_| RingSlot {
            buffer: crate::storage::buffer(device, Some(label), size, U::COPY_DST | U::MAP_READ),
            pending: None,
        })
        .collect()
}

fn texture_aspect(format: wgpu::TextureFormat) -> wgpu::TextureAspect {
    if format == wgpu::TextureFormat::Depth32Float {
        wgpu::TextureAspect::DepthOnly
    } else {
        wgpu::TextureAspect::All
    }
}

fn unpack_texture_rows(padded: &[u8], pitch: usize, used: usize, output: ReadbackFormat) -> Vec<u8> {
    let rows = padded.len() / pitch;
    match output {
        ReadbackFormat::Raw => {
            let mut out = Vec::with_capacity(rows * used);
            for row in padded.chunks_exact(pitch) {
                out.extend_from_slice(&row[..used]);
            }
            out
        }
        ReadbackFormat::Rgb8 => {
            let pixels_per_row = used / 4;
            let mut out = Vec::with_capacity(rows * pixels_per_row * 3);
            for row in padded.chunks_exact(pitch) {
                for px in row[..used].chunks_exact(4) {
                    out.extend_from_slice(&px[..3]);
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
    read_copy(device, queue, buffer.size(), |encoder, read| {
        encoder.copy_buffer_to_buffer(buffer, 0, read, 0, Some(read.size()));
    })
}

/// Read the buffer as little-endian f32 words, including any row padding.
pub fn read_buffer_f32(device: &wgpu::Device, queue: &wgpu::Queue, buffer: &wgpu::Buffer) -> Result<Vec<f32>> {
    Ok(read_buffer(device, queue, buffer)?.as_chunks::<4>().0.iter().copied().map(f32::from_le_bytes).collect())
}

pub fn read_texture(device: &wgpu::Device, queue: &wgpu::Queue, texture: &wgpu::Texture, level: u32) -> Result<Vec<u8>> {
    if !texture.usage().contains(wgpu::TextureUsages::COPY_SRC) || texture.sample_count() != 1
        || level >= texture.mip_level_count() || texture.format().block_dimensions() != (1, 1) {
        return Err(RunnerError::AbiMismatch);
    }
    let aspect = texture_aspect(texture.format());
    let pixel = texture.format().block_copy_size(Some(aspect)).ok_or(RunnerError::AbiMismatch)?;
    let extent = texture.size().mip_level_size(level, texture.dimension());
    let used = extent.width.checked_mul(pixel).ok_or(RunnerError::Capacity)?;
    let pitch = used.checked_next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT).ok_or(RunnerError::Capacity)?;
    let size = u64::from(pitch) * u64::from(extent.height) * u64::from(extent.depth_or_array_layers);
    let padded = read_copy(device, queue, size, |encoder, read| {
        encoder.copy_texture_to_buffer(
            wgpu::TexelCopyTextureInfo { mip_level: level, aspect, ..texture.as_image_copy() },
            wgpu::TexelCopyBufferInfo { buffer: read, layout: wgpu::TexelCopyBufferLayout {
                offset: 0, bytes_per_row: Some(pitch), rows_per_image: Some(extent.height),
            }},
            extent,
        );
    })?;
    Ok(unpack_texture_rows(&padded, pitch as usize, used as usize, ReadbackFormat::Raw))
}

#[cfg(not(target_arch = "wasm32"))]
fn read_copy(device: &wgpu::Device, queue: &wgpu::Queue, size: u64,
    copy: impl FnOnce(&mut wgpu::CommandEncoder, &wgpu::Buffer)) -> Result<Vec<u8>> {
    if size > device.limits().max_buffer_size { return Err(RunnerError::Capacity); }
    use wgpu::BufferUsages as U;
    let read = crate::storage::buffer(device, None, size, U::MAP_READ | U::COPY_DST);
    let mut encoder = device.create_command_encoder(&Default::default());
    copy(&mut encoder, &read);
    let (tx, rx) = std::sync::mpsc::sync_channel(1);
    encoder.map_buffer_on_submit(&read, wgpu::MapMode::Read, .., move |r| { let _ = tx.send(r); });
    queue.submit([encoder.finish()]);
    device.poll(wgpu::PollType::wait_indefinitely()).map_err(|_| RunnerError::Readback)?;
    rx.recv().map_err(|_| RunnerError::Readback)?.map_err(|_| RunnerError::Readback)?;
    let mapped = read.get_mapped_range(..).map_err(|_| RunnerError::Readback)?;
    Ok(mapped.to_vec())
}

// A browser must return to its event loop to finish a mapping request.
#[cfg(target_arch = "wasm32")]
fn read_copy(_: &wgpu::Device, _: &wgpu::Queue, _: u64,
    _: impl FnOnce(&mut wgpu::CommandEncoder, &wgpu::Buffer)) -> Result<Vec<u8>> {
    Err(RunnerError::Unsupported("synchronous GPU readback on WebGPU"))
}
