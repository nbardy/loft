//! Decoupled multi-rate bridge coupling `loft_runner::Runner` with lock-free SHM mailboxes.
//!
//! No cross-queue GPU fence waits occur between Loft (60–120 Hz) and external ML (2–24 Hz):
//! - L→M uses `ReadbackRing` (`map_buffer_on_submit`, 0 `wait_indefinitely()`) into a 3-slot mailbox.
//! - M→L checks an atomic epoch (~2 ns `Acquire`) and stages via `stage_table_bytes` (Tier 2)
//!   or swaps pre-allocated external buffers/textures via `swap_external_*` (Tier 1B).

use crate::mailbox::{ElemFormatTag, SlotMetadata};
use loft_ir::{InstanceId, TableId};
use loft_runner::ReadbackFormat;

#[derive(Clone, Copy, Debug)]
pub struct BridgeConfig {
    pub instance: InstanceId,
    pub l2m_table: TableId,
    pub m2l_table: TableId,
    pub ttl_ms: u32,
    pub elem_format: ElemFormatTag,
}

#[derive(Clone, Copy, Debug)]
pub enum L2mSource {
    Buffer { byte_size: u64, offset: u64 },
    Texture {
        width: u32,
        height: u32,
        layers: u32,
        format: wgpu::TextureFormat,
        output: ReadbackFormat,
        mip_level: u32,
    },
    Rgb512 { batch_layers: u32 },
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct M2lUpdate {
    pub epoch: u64,
    pub slot: u8,
    pub meta: SlotMetadata,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BridgeMetrics {
    pub l2m_epoch: u64,
    pub m2l_epoch: u64,
    pub l2m_dropped_ring: u64,
    pub l2m_dropped_mailbox: u64,
    pub m2l_dropped_mailbox: u64,
    pub l2m_in_flight: usize,
}

#[cfg(unix)]
mod unix_bridge {
    use super::{BridgeConfig, BridgeMetrics, L2mSource, M2lUpdate};
    use crate::{
        IpcError, Result,
        export::ExportHandle,
        mailbox::{L2M_SLOTS, M2L_SLOTS, SlotMetadata},
        shm::ShmRegion,
    };
    use loft_runner::{ReadbackRing, Runner, RunnerError};
    use std::sync::Arc;

    pub struct MultiRateBridge {
        config: BridgeConfig,
        l2m_source: L2mSource,
        ring: ReadbackRing,
        l2m_shm: ShmRegion,
        m2l_shm: ShmRegion,
        last_l2m_epoch: u64,
        last_m2l_epoch: u64,
        pinned_m2l_slot: Option<u8>,
        external_buffers: Option<[Arc<wgpu::Buffer>; 2]>,
        external_textures: Option<[Arc<wgpu::Texture>; 2]>,
    }

    impl MultiRateBridge {
        pub fn new(
            device: &wgpu::Device,
            config: BridgeConfig,
            l2m_source: L2mSource,
            ring_slots: usize,
            l2m_shm: ShmRegion,
            m2l_shm: ShmRegion,
        ) -> Result<Self> {
            if l2m_shm.slot_count() as usize != L2M_SLOTS {
                return Err(IpcError::Capacity("L->M mailbox must have exactly 3 slots"));
            }
            if m2l_shm.slot_count() as usize != M2L_SLOTS {
                return Err(IpcError::Capacity("M->L mailbox must have exactly 2 slots"));
            }
            let ring = match l2m_source {
                L2mSource::Buffer { byte_size, .. } => {
                    ReadbackRing::for_buffer(device, byte_size, ring_slots)?
                }
                L2mSource::Texture { width, height, layers, format, output, .. } => {
                    ReadbackRing::for_texture(device, width, height, layers, format, output, ring_slots)?
                }
                L2mSource::Rgb512 { batch_layers } => {
                    ReadbackRing::for_texture_rgb512(device, batch_layers)?
                }
            };
            Ok(Self {
                config,
                l2m_source,
                ring,
                l2m_shm,
                m2l_shm,
                last_l2m_epoch: 0,
                last_m2l_epoch: 0,
                pinned_m2l_slot: None,
                external_buffers: None,
                external_textures: None,
            })
        }

        pub fn set_external_buffer_pool(&mut self, pool: [Arc<wgpu::Buffer>; 2]) {
            self.external_buffers = Some(pool);
        }

        pub fn set_external_texture_pool(&mut self, pool: [Arc<wgpu::Texture>; 2]) {
            self.external_textures = Some(pool);
        }

        /// Enqueue a non-blocking GPU readback copy for the current frame's L→M table/texture.
        pub fn enqueue_l2m(
            &mut self,
            runner: &Runner,
            encoder: &mut wgpu::CommandEncoder,
        ) -> Result<u64> {
            match self.l2m_source {
                L2mSource::Buffer { offset, .. } => {
                    let src = runner
                        .export_buffer(self.config.instance, self.config.l2m_table)
                        .ok_or(RunnerError::UnknownResource)?;
                    Ok(self.ring.enqueue_buffer(encoder, &src, offset)?)
                }
                L2mSource::Texture { mip_level, .. } => {
                    let tex = runner
                        .export_texture(self.config.instance, self.config.l2m_table)
                        .ok_or(RunnerError::UnknownResource)?;
                    Ok(self.ring.enqueue_texture(encoder, &tex, mip_level)?)
                }
                L2mSource::Rgb512 { .. } => {
                    let tex = runner
                        .export_texture(self.config.instance, self.config.l2m_table)
                        .ok_or(RunnerError::UnknownResource)?;
                    Ok(self.ring.enqueue_texture(encoder, &tex, 0)?)
                }
            }
        }

        /// Poll completed readbacks without blocking and publish the newest frame to the L→M mailbox.
        pub fn flush_l2m_to_shm(
            &mut self,
            device: &wgpu::Device,
            meta: &SlotMetadata,
        ) -> Result<Option<u64>> {
            let Some(frame) = self.ring.try_consume_latest(device) else {
                return Ok(None);
            };
            let mut next_meta = *meta;
            next_meta.width = frame.width;
            next_meta.height = frame.height;
            next_meta.channels = frame.layers;
            next_meta.payload_len = frame.data.len() as u32;
            next_meta.table_id = self.config.l2m_table.0;
            if next_meta.ttl_ms == 0 {
                next_meta.ttl_ms = self.config.ttl_ms;
            }
            if next_meta.elem_format == 0 {
                next_meta.elem_format = self.config.elem_format.as_u32();
            }
            let Some(epoch) = self.l2m_shm.write_latest(&frame.data, &next_meta)? else {
                return Ok(None);
            };
            self.last_l2m_epoch = epoch;
            Ok(Some(epoch))
        }

        /// Tier 2 M→L sync: ~2 ns epoch check; if updated, stage payload into `m2l_table`.
        pub fn apply_m2l_staging(
            &mut self,
            runner: &mut Runner,
            encoder: &mut wgpu::CommandEncoder,
        ) -> Result<Option<M2lUpdate>> {
            let Some(guard) = self.m2l_shm.try_pin_latest(self.last_m2l_epoch)? else {
                return Ok(None);
            };
            let bytes = guard.as_bytes();
            if bytes.is_empty() || !(bytes.len() as u64).is_multiple_of(wgpu::COPY_BUFFER_ALIGNMENT) {
                return Err(IpcError::Alignment("M->L payload length must be a non-zero multiple of 4 bytes"));
            }
            let (slot, epoch, meta) = (guard.slot(), guard.epoch(), guard.meta());
            runner.stage_table_bytes(self.config.instance, encoder, self.config.m2l_table, 0, bytes)?;
            if meta.active_rows > 0 {
                runner.set_table_active(self.config.instance, self.config.m2l_table, meta.active_rows)?;
            }
            self.last_m2l_epoch = epoch;
            Ok(Some(M2lUpdate { epoch, slot, meta }))
        }

        /// Tier 1B M→L buffer swap: pin the newly published slot and swap its matching `wgpu::Buffer`.
        pub fn apply_m2l_external_buffer(&mut self, runner: &mut Runner) -> Result<Option<M2lUpdate>> {
            let Some(pool) = self.external_buffers.as_ref() else {
                return Err(IpcError::MissingPool("external buffer pool not configured"));
            };
            let Some((slot, epoch, meta)) = self.m2l_shm.try_pin_persistent(self.last_m2l_epoch)? else {
                return Ok(None);
            };
            // `try_pin_persistent` already moved the SHM pin onto `slot`; keep `pinned_m2l_slot`
            // tracking `slot` even if swap/set_table_active fails so we never unpin a live GPU
            // buffer or leak an untracked pin (released on next swap or `Drop`).
            self.pinned_m2l_slot = Some(slot);
            let buf = Arc::clone(&pool[(slot as usize) & 1]);
            runner.swap_external_buffer(self.config.instance, self.config.m2l_table, buf)?;
            if meta.active_rows > 0 {
                runner.set_table_active(self.config.instance, self.config.m2l_table, meta.active_rows)?;
            }
            self.last_m2l_epoch = epoch;
            Ok(Some(M2lUpdate { epoch, slot, meta }))
        }

        /// Tier 1B M→L texture swap: pin the newly published slot and swap its matching `wgpu::Texture`.
        pub fn apply_m2l_external_texture(&mut self, runner: &mut Runner) -> Result<Option<M2lUpdate>> {
            let Some(pool) = self.external_textures.as_ref() else {
                return Err(IpcError::MissingPool("external texture pool not configured"));
            };
            let Some((slot, epoch, meta)) = self.m2l_shm.try_pin_persistent(self.last_m2l_epoch)? else {
                return Ok(None);
            };
            self.pinned_m2l_slot = Some(slot);
            let tex = Arc::clone(&pool[(slot as usize) & 1]);
            runner.swap_external_texture(self.config.instance, self.config.m2l_table, tex)?;
            self.last_m2l_epoch = epoch;
            Ok(Some(M2lUpdate { epoch, slot, meta }))
        }

        pub fn export_handles(&self) -> (ExportHandle, ExportHandle) {
            (self.l2m_shm.export_handle(), self.m2l_shm.export_handle())
        }

        pub fn metrics(&self) -> BridgeMetrics {
            BridgeMetrics {
                l2m_epoch: self.last_l2m_epoch,
                m2l_epoch: self.last_m2l_epoch,
                l2m_dropped_ring: self.ring.dropped(),
                l2m_dropped_mailbox: self.l2m_shm.dropped(),
                m2l_dropped_mailbox: self.m2l_shm.dropped(),
                l2m_in_flight: self.ring.in_flight(),
            }
        }
    }

    impl Drop for MultiRateBridge {
        fn drop(&mut self) {
            if let Some(slot) = self.pinned_m2l_slot.take() {
                self.m2l_shm.unpin_persistent(slot);
            }
        }
    }
}

#[cfg(unix)]
pub use unix_bridge::MultiRateBridge;
