//! Lock-free mailbox ABI shared byte-for-byte with `tools/loft_ipc.py`.
//!
//! Region layout (all sizes/offsets little-endian):
//! - `[0 .. 256)`: primary `MailboxHeader` (atomic state, drop counter, region geometry)
//! - `[256 * (1 + s) .. 256 * (2 + s))`: per-slot metadata snapshot for slot `s`
//! - `[SLOT_ALIGN + s * slot_stride ..]`: 16 KiB-aligned payload bytes for slot `s`

use crate::{IpcError, Result};
use std::sync::atomic::{AtomicU64, Ordering};

pub const MAILBOX_MAGIC: u32 = 0x4C4D_4258; // "LMBX"
pub const MAILBOX_VERSION: u32 = 1;
pub const SLOT_ALIGN: usize = 16 * 1024;
pub const HEADER_BYTES: usize = 256;
pub const L2M_SLOTS: usize = 3;
pub const M2L_SLOTS: usize = 2;
pub const MAX_SLOTS: usize = (SLOT_ALIGN / HEADER_BYTES) - 1; // 63 slots fit in page 0 metadata
pub const NO_SLOT: u8 = 3;
pub const EPOCH_MASK: u64 = (1u64 << 60) - 1;

pub const FLAG_CAM_CUT: u32 = 1 << 0;
pub const FLAG_VIEWPORT_RESIZED: u32 = 1 << 1;
pub const FLAG_DISOCCLUSION_VALID: u32 = 1 << 2;
pub const FLAG_RGB8: u32 = 1 << 3;

#[repr(u32)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ElemFormatTag {
    #[default]
    Raw = 0,
    F32 = 1,
    U32 = 2,
    Rgb8 = 3,
    Rgba8 = 4,
    Rgba16f = 5,
}

impl ElemFormatTag {
    pub const fn as_u32(self) -> u32 {
        self as u32
    }

    pub const fn from_u32(value: u32) -> Option<Self> {
        match value {
            0 => Some(Self::Raw),
            1 => Some(Self::F32),
            2 => Some(Self::U32),
            3 => Some(Self::Rgb8),
            4 => Some(Self::Rgba8),
            5 => Some(Self::Rgba16f),
            _ => None,
        }
    }
}

/// Packed atomic state: `(epoch << 4) | (pinned << 2) | ready`.
#[inline]
pub const fn pack_state(epoch: u64, pinned: u8, ready: u8) -> u64 {
    ((epoch & EPOCH_MASK) << 4) | (((pinned as u64) & 0x3) << 2) | ((ready as u64) & 0x3)
}

/// Unpack atomic state into `(epoch, pinned, ready)`.
#[inline]
pub const fn unpack_state(state: u64) -> (u64, u8, u8) {
    (state >> 4, ((state >> 2) & 0x3) as u8, (state & 0x3) as u8)
}

/// Round `payload_bytes` up to a non-zero multiple of `SLOT_ALIGN` (16 KiB).
#[inline]
pub fn align_slot_stride(payload_bytes: usize) -> Result<usize> {
    if payload_bytes == 0 {
        return Err(IpcError::Capacity("payload_bytes must be non-zero"));
    }
    let rem = payload_bytes % SLOT_ALIGN;
    let aligned = if rem == 0 {
        payload_bytes
    } else {
        payload_bytes
            .checked_add(SLOT_ALIGN - rem)
            .ok_or(IpcError::Capacity("slot stride overflow"))?
    };
    Ok(aligned)
}

/// Byte offset of per-slot metadata snapshot inside the header page.
#[inline]
pub const fn slot_meta_offset(slot: usize) -> usize {
    HEADER_BYTES * (1 + slot)
}

/// Byte offset of 16 KiB-aligned payload slot `slot`.
#[inline]
pub fn slot_payload_offset(slot: usize, slot_stride: usize) -> Result<usize> {
    slot.checked_mul(slot_stride)
        .and_then(|off| SLOT_ALIGN.checked_add(off))
        .ok_or(IpcError::Capacity("slot payload offset overflow"))
}

/// Total region byte size (always a multiple of `SLOT_ALIGN`).
#[inline]
pub fn total_region_bytes(slot_count: usize, slot_stride: usize) -> Result<usize> {
    if slot_count == 0 || slot_count > MAX_SLOTS {
        return Err(IpcError::Capacity("slot_count must be in 1..=63"));
    }
    if slot_stride == 0 || !slot_stride.is_multiple_of(SLOT_ALIGN) {
        return Err(IpcError::Alignment("slot_stride must be a non-zero multiple of 16 KiB"));
    }
    slot_count
        .checked_mul(slot_stride)
        .and_then(|body| SLOT_ALIGN.checked_add(body))
        .ok_or(IpcError::Capacity("SHM region size overflow"))
}

/// Smooth temporal decay weight `smoothstep(ttl, 0.5 * ttl, age)` for semantic/VLM tables.
pub fn compute_decay_weight(age_s: f64, ttl_ms: u32) -> f32 {
    if ttl_ms == 0 || !age_s.is_finite() {
        return 0.0;
    }
    let ttl_s = f64::from(ttl_ms) * 1e-3;
    let half = 0.5 * ttl_s;
    if age_s <= half {
        return 1.0;
    }
    if age_s >= ttl_s {
        return 0.0;
    }
    let t = (ttl_s - age_s) / (ttl_s - half);
    (t * t * (3.0 - 2.0 * t)) as f32
}

/// Tear-free per-slot metadata snapshot serialized with identical offsets to `MailboxHeader`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SlotMetadata {
    pub source_epoch: u64,
    pub frame_time_s: f64,
    pub sim_tick: u64,
    pub ttl_ms: u32,
    pub flags: u32,
    pub payload_len: u32,
    pub view_proj: [f32; 16],
    pub inv_view_proj: [f32; 16],
    pub width: u32,
    pub height: u32,
    pub channels: u32,
    pub elem_format: u32,
    pub table_id: u32,
    pub active_rows: u32,
}

impl Default for SlotMetadata {
    fn default() -> Self {
        Self {
            source_epoch: 0,
            frame_time_s: 0.0,
            sim_tick: 0,
            ttl_ms: 0,
            flags: 0,
            payload_len: 0,
            view_proj: identity_mat4(),
            inv_view_proj: identity_mat4(),
            width: 0,
            height: 0,
            channels: 0,
            elem_format: ElemFormatTag::Raw.as_u32(),
            table_id: 0,
            active_rows: 0,
        }
    }
}

pub const fn identity_mat4() -> [f32; 16] {
    [
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0,
    ]
}

impl SlotMetadata {
    /// Encode this metadata snapshot into a 256-byte `MailboxHeader`-layout buffer.
    pub fn write_to_header_bytes(
        &self,
        out: &mut [u8; HEADER_BYTES],
        slot_count: u32,
        slot_stride: u32,
        state: u64,
        m2l_state: u64,
        dropped: u64,
    ) {
        out.fill(0);
        put_u32(out, 0, MAILBOX_MAGIC);
        put_u32(out, 4, MAILBOX_VERSION);
        put_u64(out, 8, state);
        put_u64(out, 16, self.source_epoch);
        put_u64(out, 24, self.frame_time_s.to_bits());
        put_u64(out, 32, self.sim_tick);
        put_u32(out, 40, self.ttl_ms);
        put_u32(out, 44, self.flags);
        put_u32(out, 48, slot_count);
        put_u32(out, 52, slot_stride);
        put_u32(out, 56, self.payload_len);
        put_u32(out, 60, HEADER_BYTES as u32);
        put_mat4(out, 64, &self.view_proj);
        put_mat4(out, 128, &self.inv_view_proj);
        put_u32(out, 192, self.width);
        put_u32(out, 196, self.height);
        put_u32(out, 200, self.channels);
        put_u32(out, 204, self.elem_format);
        put_u64(out, 208, m2l_state);
        put_u64(out, 216, dropped);
        put_u32(out, 224, self.table_id);
        put_u32(out, 228, self.active_rows);
    }

    /// Decode a metadata snapshot from a 256-byte `MailboxHeader`-layout buffer.
    pub fn read_from_header_bytes(bytes: &[u8; HEADER_BYTES]) -> Result<Self> {
        let magic = get_u32(bytes, 0);
        if magic != MAILBOX_MAGIC {
            return Err(IpcError::CorruptHeader("bad MAILBOX_MAGIC"));
        }
        let version = get_u32(bytes, 4);
        if version != MAILBOX_VERSION {
            return Err(IpcError::CorruptHeader("unsupported MAILBOX_VERSION"));
        }
        let header_bytes = get_u32(bytes, 60);
        if header_bytes != HEADER_BYTES as u32 {
            return Err(IpcError::CorruptHeader("unexpected header_bytes"));
        }
        Ok(Self {
            source_epoch: get_u64(bytes, 16),
            frame_time_s: f64::from_bits(get_u64(bytes, 24)),
            sim_tick: get_u64(bytes, 32),
            ttl_ms: get_u32(bytes, 40),
            flags: get_u32(bytes, 44),
            payload_len: get_u32(bytes, 56),
            view_proj: get_mat4(bytes, 64),
            inv_view_proj: get_mat4(bytes, 128),
            width: get_u32(bytes, 192),
            height: get_u32(bytes, 196),
            channels: get_u32(bytes, 200),
            elem_format: get_u32(bytes, 204),
            table_id: get_u32(bytes, 224),
            active_rows: get_u32(bytes, 228),
        })
    }
}

/// 256-byte cache-line-aligned mailbox header mapped at offset `0` of every IPC region.
#[repr(C, align(64))]
pub struct MailboxHeader {
    pub magic: u32,
    pub version: u32,
    /// Packed atomic state `(epoch << 4) | (pinned << 2) | ready`.
    pub state: AtomicU64,
    pub source_epoch: u64,
    pub frame_time_s: f64,
    pub sim_tick: u64,
    pub ttl_ms: u32,
    pub flags: u32,
    pub slot_count: u32,
    pub slot_stride: u32,
    pub payload_len: u32,
    pub header_bytes: u32,
    pub view_proj: [f32; 16],
    pub inv_view_proj: [f32; 16],
    pub width: u32,
    pub height: u32,
    pub channels: u32,
    pub elem_format: u32,
    /// Reserved secondary packed atomic state for paired single-region descriptors.
    pub m2l_state: AtomicU64,
    /// Monotonic count of unread `ready` slots replaced before the consumer pinned them.
    pub dropped: AtomicU64,
    pub table_id: u32,
    pub active_rows: u32,
    pub _reserved: [u8; 24],
}

const _: () = assert!(std::mem::size_of::<MailboxHeader>() == HEADER_BYTES);
const _: () = assert!(std::mem::align_of::<MailboxHeader>() == 64);
const _: () = assert!(std::mem::size_of::<AtomicU64>() == 8);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, state) == 8);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, source_epoch) == 16);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, frame_time_s) == 24);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, sim_tick) == 32);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, ttl_ms) == 40);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, flags) == 44);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, slot_count) == 48);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, slot_stride) == 52);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, payload_len) == 56);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, header_bytes) == 60);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, view_proj) == 64);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, inv_view_proj) == 128);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, width) == 192);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, height) == 196);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, channels) == 200);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, elem_format) == 204);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, m2l_state) == 208);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, dropped) == 216);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, table_id) == 224);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, active_rows) == 228);

impl MailboxHeader {
    pub fn new(slot_count: u32, slot_stride: u32, meta: SlotMetadata) -> Self {
        Self {
            magic: MAILBOX_MAGIC,
            version: MAILBOX_VERSION,
            state: AtomicU64::new(pack_state(0, NO_SLOT, NO_SLOT)),
            source_epoch: meta.source_epoch,
            frame_time_s: meta.frame_time_s,
            sim_tick: meta.sim_tick,
            ttl_ms: meta.ttl_ms,
            flags: meta.flags,
            slot_count,
            slot_stride,
            payload_len: meta.payload_len,
            header_bytes: HEADER_BYTES as u32,
            view_proj: meta.view_proj,
            inv_view_proj: meta.inv_view_proj,
            width: meta.width,
            height: meta.height,
            channels: meta.channels,
            elem_format: meta.elem_format,
            m2l_state: AtomicU64::new(pack_state(0, NO_SLOT, NO_SLOT)),
            dropped: AtomicU64::new(0),
            table_id: meta.table_id,
            active_rows: meta.active_rows,
            _reserved: [0; 24],
        }
    }

    pub fn validate(&self, region_len: usize) -> Result<()> {
        if self.magic != MAILBOX_MAGIC {
            return Err(IpcError::CorruptHeader("bad MAILBOX_MAGIC"));
        }
        if self.version != MAILBOX_VERSION {
            return Err(IpcError::CorruptHeader("unsupported MAILBOX_VERSION"));
        }
        if self.header_bytes != HEADER_BYTES as u32 {
            return Err(IpcError::CorruptHeader("unexpected header_bytes"));
        }
        let slot_count = self.slot_count as usize;
        if slot_count == 0 || slot_count > L2M_SLOTS {
            return Err(IpcError::CorruptHeader("slot_count must be in 1..=3 for 2-bit packed state"));
        }
        let stride = self.slot_stride as usize;
        if stride == 0 || !stride.is_multiple_of(SLOT_ALIGN) {
            return Err(IpcError::Alignment("slot_stride is not 16 KiB-aligned"));
        }
        if self.payload_len as usize > stride {
            return Err(IpcError::CorruptHeader("payload_len exceeds slot_stride"));
        }
        let needed = total_region_bytes(slot_count, stride)?;
        if region_len < needed {
            return Err(IpcError::CorruptHeader("SHM region truncated"));
        }
        Ok(())
    }

    pub fn state_unpacked(&self) -> (u64, u8, u8) {
        unpack_state(self.state.load(Ordering::Acquire))
    }

    pub fn dropped_count(&self) -> u64 {
        self.dropped.load(Ordering::Relaxed)
    }

    pub fn try_pick_write_slot(&self) -> Option<u8> {
        try_pick_free_slot(&self.state, self.slot_count.min(3) as u8)
    }

    pub fn publish_slot(&self, slot: u8) -> u64 {
        publish_state(&self.state, &self.dropped, slot)
    }

    pub fn try_pin_latest(&self, last_seen_epoch: u64) -> Option<(u8, u64)> {
        try_pin_state(&self.state, last_seen_epoch)
    }

    pub fn unpin_slot(&self, slot: u8) {
        unpin_state(&self.state, slot);
    }
}

/// Pure lock-free state machine backing both 3-slot L→M latest-wins and 2-slot M→L ping-pong.
pub struct MailboxStateMachine {
    state: AtomicU64,
    dropped: AtomicU64,
    slot_count: u8,
}

impl MailboxStateMachine {
    pub fn l2m() -> Self {
        Self::new(L2M_SLOTS as u8)
    }

    pub fn m2l() -> Self {
        Self::new(M2L_SLOTS as u8)
    }

    pub fn new(slot_count: u8) -> Self {
        assert!(slot_count == 2 || slot_count == 3, "mailbox supports 2 or 3 slots");
        Self {
            state: AtomicU64::new(pack_state(0, NO_SLOT, NO_SLOT)),
            dropped: AtomicU64::new(0),
            slot_count,
        }
    }

    pub fn slot_count(&self) -> u8 {
        self.slot_count
    }

    pub fn state(&self) -> (u64, u8, u8) {
        unpack_state(self.state.load(Ordering::Acquire))
    }

    pub fn dropped(&self) -> u64 {
        self.dropped.load(Ordering::Relaxed)
    }

    pub fn try_begin_write(&self) -> Option<u8> {
        try_pick_free_slot(&self.state, self.slot_count)
    }

    pub fn publish(&self, slot: u8) -> u64 {
        assert!(slot < self.slot_count, "slot index out of range");
        publish_state(&self.state, &self.dropped, slot)
    }

    pub fn try_pin_latest(&self, last_seen_epoch: u64) -> Option<(u8, u64)> {
        try_pin_state(&self.state, last_seen_epoch)
    }

    pub fn unpin(&self, slot: u8) {
        unpin_state(&self.state, slot);
    }
}

/// Pick a slot not equal to either `pinned` or `ready`.
/// Guaranteed `Some(_)` for 3-slot mailboxes; may return `None` on 2-slot ping-pong
/// when the consumer holds one slot pinned while the other holds an unread `ready` update.
pub(crate) fn try_pick_free_slot(state: &AtomicU64, slot_count: u8) -> Option<u8> {
    let (_, pinned, ready) = unpack_state(state.load(Ordering::Acquire));
    (0..slot_count).find(|&s| s != pinned && s != ready)
}

/// Atomically publish `slot` as `ready`, incrementing `epoch` and counting overwritten unread frames.
pub(crate) fn publish_state(state: &AtomicU64, dropped: &AtomicU64, slot: u8) -> u64 {
    let mut cur = state.load(Ordering::Acquire);
    loop {
        let (epoch, pinned, old_ready) = unpack_state(cur);
        debug_assert_ne!(slot, pinned, "producer must never publish into pinned slot");
        let next_epoch = epoch.wrapping_add(1) & EPOCH_MASK;
        let next = pack_state(next_epoch, pinned, slot);
        match state.compare_exchange_weak(cur, next, Ordering::AcqRel, Ordering::Acquire) {
            Ok(_) => {
                if old_ready != NO_SLOT && old_ready != pinned {
                    dropped.fetch_add(1, Ordering::Relaxed);
                }
                return next_epoch;
            }
            Err(observed) => cur = observed,
        }
    }
}

/// Atomically pin the latest `ready` slot if its epoch differs from `last_seen_epoch`.
pub(crate) fn try_pin_state(state: &AtomicU64, last_seen_epoch: u64) -> Option<(u8, u64)> {
    let mut cur = state.load(Ordering::Acquire);
    loop {
        let (epoch, _pinned, ready) = unpack_state(cur);
        if ready == NO_SLOT || epoch == last_seen_epoch {
            return None;
        }
        let next = pack_state(epoch, ready, ready);
        match state.compare_exchange_weak(cur, next, Ordering::AcqRel, Ordering::Acquire) {
            Ok(_) => return Some((ready, epoch)),
            Err(observed) => cur = observed,
        }
    }
}

/// Release a previously pinned slot without disturbing a newer `ready` slot.
pub(crate) fn unpin_state(state: &AtomicU64, slot: u8) {
    let mut cur = state.load(Ordering::Acquire);
    loop {
        let (epoch, pinned, ready) = unpack_state(cur);
        if pinned != slot {
            return;
        }
        let next = pack_state(epoch, NO_SLOT, ready);
        match state.compare_exchange_weak(cur, next, Ordering::AcqRel, Ordering::Acquire) {
            Ok(_) => return,
            Err(observed) => cur = observed,
        }
    }
}

#[inline]
fn put_u32(dst: &mut [u8; HEADER_BYTES], off: usize, v: u32) {
    dst[off..off + 4].copy_from_slice(&v.to_le_bytes());
}

#[inline]
fn put_u64(dst: &mut [u8; HEADER_BYTES], off: usize, v: u64) {
    dst[off..off + 8].copy_from_slice(&v.to_le_bytes());
}

#[inline]
fn put_mat4(dst: &mut [u8; HEADER_BYTES], off: usize, m: &[f32; 16]) {
    for (i, &v) in m.iter().enumerate() {
        put_u32(dst, off + i * 4, v.to_bits());
    }
}

#[inline]
fn get_u32(src: &[u8; HEADER_BYTES], off: usize) -> u32 {
    u32::from_le_bytes(src[off..off + 4].try_into().expect("4 bytes"))
}

#[inline]
fn get_u64(src: &[u8; HEADER_BYTES], off: usize) -> u64 {
    u64::from_le_bytes(src[off..off + 8].try_into().expect("8 bytes"))
}

#[inline]
fn get_mat4(src: &[u8; HEADER_BYTES], off: usize) -> [f32; 16] {
    std::array::from_fn(|i| f32::from_bits(get_u32(src, off + i * 4)))
}
