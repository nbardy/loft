//! Tier 2 POSIX shared memory (`shm_open` / `mmap` / `ftruncate`) and file-backed `mmap`.
//!
//! All `unsafe` memory mapping and libc calls in `loft-ipc` are isolated in this module.

#![allow(unsafe_code)]

use crate::{
    IpcError, Result,
    export::{ExportHandle, ShmBacking},
    mailbox::{
        HEADER_BYTES, L2M_SLOTS, MAILBOX_MAGIC, MAILBOX_VERSION, MailboxHeader, SLOT_ALIGN,
        SlotMetadata, align_slot_stride, publish_state, slot_meta_offset, slot_payload_offset,
        total_region_bytes, try_pick_free_slot, try_pin_state, unpin_state, unpack_state,
    },
};
use std::{
    ffi::CString,
    fs::{self, File, OpenOptions},
    io,
    mem::MaybeUninit,
    os::fd::{AsRawFd, FromRawFd, OwnedFd},
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
};

#[cfg(target_os = "macos")]
const MAX_POSIX_SHM_NAME: usize = 31;
#[cfg(not(target_os = "macos"))]
const MAX_POSIX_SHM_NAME: usize = 255;

#[derive(Clone, Copy, Debug)]
pub struct ShmConfig {
    pub slot_count: u32,
    pub payload_bytes: usize,
    pub elem_format: u32,
    pub width: u32,
    pub height: u32,
    pub channels: u32,
    pub table_id: u32,
}

impl ShmConfig {
    pub fn l2m(payload_bytes: usize) -> Self {
        Self {
            slot_count: crate::mailbox::L2M_SLOTS as u32,
            payload_bytes,
            elem_format: 0,
            width: payload_bytes.min(u32::MAX as usize) as u32,
            height: 1,
            channels: 1,
            table_id: 0,
        }
    }

    pub fn m2l(payload_bytes: usize) -> Self {
        Self {
            slot_count: crate::mailbox::M2L_SLOTS as u32,
            payload_bytes,
            elem_format: 0,
            width: payload_bytes.min(u32::MAX as usize) as u32,
            height: 1,
            channels: 1,
            table_id: 0,
        }
    }
}

pub struct ShmRegion {
    ptr: *mut u8,
    len: usize,
    slot_count: u32,
    slot_stride: usize,
    backing: ShmBacking,
    owner: bool,
    writing: AtomicBool,
    reading: AtomicBool,
    persistent_pin: Option<u8>,
    _fd: OwnedFd,
}

// SAFETY: `ShmRegion` exclusively owns its `MAP_SHARED` mapping until `Drop` calls `munmap`.
// Concurrent cross-thread / cross-process coordination goes strictly through the `AtomicU64`
// mailbox words at offsets 8, 208, and 216. Payload/metadata slots are accessed only by the
// single exclusive writer guarded by `writing: AtomicBool` (`WriteGuard`) or the single reader
// guarded by `reading: AtomicBool` (`PinnedReadGuard` / `&mut self` `try_pin_persistent`).
unsafe impl Send for ShmRegion {}
// SAFETY: See `Send` invariants above.
unsafe impl Sync for ShmRegion {}

impl ShmRegion {
    /// Create a named POSIX shared-memory mailbox (e.g. `"/loft_l2m_1"`).
    pub fn create_posix(name: &str, cfg: ShmConfig) -> Result<Self> {
        let c_name = validate_posix_name(name)?;
        let (slot_count, slot_stride, total) = validate_config(cfg)?;
        // SAFETY: `c_name` is a validated NUL-terminated C string; flags/mode follow POSIX `shm_open`.
        let raw_fd = unsafe {
            libc::shm_open(
                c_name.as_ptr(),
                libc::O_CREAT | libc::O_EXCL | libc::O_RDWR,
                0o600 as libc::c_uint,
            )
        };
        if raw_fd < 0 {
            return Err(IpcError::Io(io::Error::last_os_error()));
        }
        // SAFETY: `raw_fd` is a freshly opened owned descriptor returned by `shm_open`.
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };
        let res = (|| {
            ftruncate_fd(fd.as_raw_fd(), total)?;
            let ptr = map_rw(fd.as_raw_fd(), total)?;
            let region = Self {
                ptr,
                len: total,
                slot_count,
                slot_stride,
                backing: ShmBacking::PosixName(name.to_owned()),
                owner: true,
                writing: AtomicBool::new(false),
                reading: AtomicBool::new(false),
                persistent_pin: None,
                _fd: fd,
            };
            region.init_header(cfg)?;
            Ok(region)
        })();
        if res.is_err() {
            // SAFETY: Clean up the newly created SHM object on setup failure.
            unsafe {
                libc::shm_unlink(c_name.as_ptr());
            }
        }
        res
    }

    /// Open an existing named POSIX shared-memory mailbox.
    pub fn open_posix(name: &str) -> Result<Self> {
        let c_name = validate_posix_name(name)?;
        // SAFETY: `c_name` is a validated NUL-terminated C string.
        let raw_fd = unsafe { libc::shm_open(c_name.as_ptr(), libc::O_RDWR, 0 as libc::c_uint) };
        if raw_fd < 0 {
            return Err(IpcError::Io(io::Error::last_os_error()));
        }
        // SAFETY: `raw_fd` is a freshly opened owned descriptor returned by `shm_open`.
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };
        Self::open_fd(fd, ShmBacking::PosixName(name.to_owned()))
    }

    /// Create a new file-backed `MAP_SHARED` mailbox (no macOS 31-char name limit).
    pub fn create_file(path: impl AsRef<Path>, cfg: ShmConfig) -> Result<Self> {
        let path = path.as_ref().to_path_buf();
        let (slot_count, slot_stride, total) = validate_config(cfg)?;
        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .create_new(true)
            .open(&path)?;
        let fd = OwnedFd::from(file);
        let res = (|| {
            ftruncate_fd(fd.as_raw_fd(), total)?;
            let ptr = map_rw(fd.as_raw_fd(), total)?;
            let region = Self {
                ptr,
                len: total,
                slot_count,
                slot_stride,
                backing: ShmBacking::FilePath(path.clone()),
                owner: true,
                writing: AtomicBool::new(false),
                reading: AtomicBool::new(false),
                persistent_pin: None,
                _fd: fd,
            };
            region.init_header(cfg)?;
            Ok(region)
        })();
        if res.is_err() {
            let _ = fs::remove_file(&path);
        }
        res
    }

    /// Open an existing file-backed `MAP_SHARED` mailbox.
    pub fn open_file(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref().to_path_buf();
        let file: File = OpenOptions::new().read(true).write(true).open(&path)?;
        Self::open_fd(OwnedFd::from(file), ShmBacking::FilePath(path))
    }

    fn open_fd(fd: OwnedFd, backing: ShmBacking) -> Result<Self> {
        let len = fstat_len(fd.as_raw_fd())?;
        if len < SLOT_ALIGN {
            return Err(IpcError::CorruptHeader("SHM region smaller than header page"));
        }
        let ptr = map_rw(fd.as_raw_fd(), len)?;
        let mut region = Self {
            ptr,
            len,
            slot_count: 0,
            slot_stride: 0,
            backing,
            owner: false,
            writing: AtomicBool::new(false),
            reading: AtomicBool::new(false),
            persistent_pin: None,
            _fd: fd,
        };
        let header_bytes = region.read_header_bytes(0)?;
        let magic = u32::from_le_bytes(header_bytes[0..4].try_into().expect("4 bytes"));
        let version = u32::from_le_bytes(header_bytes[4..8].try_into().expect("4 bytes"));
        let slot_count = u32::from_le_bytes(header_bytes[48..52].try_into().expect("4 bytes"));
        let slot_stride = u32::from_le_bytes(header_bytes[52..56].try_into().expect("4 bytes")) as usize;
        let payload_len = u32::from_le_bytes(header_bytes[56..60].try_into().expect("4 bytes")) as usize;
        let hdr_sz = u32::from_le_bytes(header_bytes[60..64].try_into().expect("4 bytes"));
        if magic != MAILBOX_MAGIC {
            return Err(IpcError::CorruptHeader("bad MAILBOX_MAGIC"));
        }
        if version != MAILBOX_VERSION {
            return Err(IpcError::CorruptHeader("unsupported MAILBOX_VERSION"));
        }
        if hdr_sz != HEADER_BYTES as u32 {
            return Err(IpcError::CorruptHeader("unexpected header_bytes"));
        }
        if slot_count == 0 || slot_count as usize > L2M_SLOTS {
            return Err(IpcError::CorruptHeader("slot_count must be in 1..=3 for 2-bit packed state"));
        }
        let needed = total_region_bytes(slot_count as usize, slot_stride)?;
        if payload_len > slot_stride || len < needed {
            return Err(IpcError::CorruptHeader("SHM region truncated or inconsistent"));
        }
        region.slot_count = slot_count;
        region.slot_stride = slot_stride;
        Ok(region)
    }

    fn init_header(&self, cfg: ShmConfig) -> Result<()> {
        let meta = SlotMetadata {
            payload_len: cfg.payload_bytes as u32,
            width: cfg.width,
            height: cfg.height,
            channels: cfg.channels,
            elem_format: cfg.elem_format,
            table_id: cfg.table_id,
            ..SlotMetadata::default()
        };
        let mut buf = [0u8; HEADER_BYTES];
        let init_state = crate::mailbox::pack_state(0, crate::mailbox::NO_SLOT, crate::mailbox::NO_SLOT);
        meta.write_to_header_bytes(&mut buf, self.slot_count, self.slot_stride as u32, init_state, init_state, 0);
        self.write_header_bytes(0, &buf)?;
        for s in 0..self.slot_count as usize {
            self.write_header_bytes(slot_meta_offset(s), &buf)?;
        }
        Ok(())
    }

    pub fn backing(&self) -> &ShmBacking {
        &self.backing
    }

    pub fn total_bytes(&self) -> usize {
        self.len
    }

    pub fn slot_count(&self) -> u32 {
        self.slot_count
    }

    pub fn slot_stride(&self) -> usize {
        self.slot_stride
    }

    pub fn is_16k_aligned(&self) -> bool {
        (self.ptr as usize).is_multiple_of(SLOT_ALIGN)
    }

    pub fn base_ptr(&self) -> *const u8 {
        self.ptr
    }

    pub fn state(&self) -> (u64, u8, u8) {
        unpack_state(self.state_atomic().load(Ordering::Acquire))
    }

    pub fn dropped(&self) -> u64 {
        self.dropped_atomic().load(Ordering::Relaxed)
    }

    pub fn export_handle(&self) -> ExportHandle {
        ExportHandle::PosixShm {
            backing: self.backing.clone(),
            total_bytes: self.len,
            slot_count: self.slot_count,
            slot_stride: self.slot_stride,
            page_aligned_16k: self.is_16k_aligned(),
        }
    }

    #[cfg(target_os = "macos")]
    pub fn export_metal_shared_handle(&self) -> Option<ExportHandle> {
        self.is_16k_aligned().then(|| ExportHandle::MetalSharedShm {
            backing: self.backing.clone(),
            total_bytes: self.len,
            slot_count: self.slot_count,
            slot_stride: self.slot_stride,
            payload_offset: SLOT_ALIGN,
        })
    }

    /// Read the tear-free metadata of the currently `ready` slot by pinning it transiently.
    /// Returns `Err(IpcError::Busy)` if another reader currently holds a pin on this handle.
    pub fn ready_meta(&self) -> Result<Option<SlotMetadata>> {
        Ok(self.try_pin_latest(0)?.map(|guard| guard.meta()))
    }

    /// Acquire exclusive write ownership of a free (neither pinned nor ready) slot.
    pub fn try_begin_write(&self) -> Result<Option<WriteGuard<'_>>> {
        if self
            .writing
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err(IpcError::Busy);
        }
        let max_slots = self.slot_count as u8;
        let Some(slot) = try_pick_free_slot(self.state_atomic(), max_slots) else {
            self.writing.store(false, Ordering::Release);
            return Ok(None);
        };
        Ok(Some(WriteGuard {
            shm: self,
            slot,
            written_len: 0,
        }))
    }

    /// Convenience write: acquire a free slot, copy `bytes`, write metadata, and publish.
    pub fn write_latest(&self, bytes: &[u8], meta: &SlotMetadata) -> Result<Option<u64>> {
        let Some(mut guard) = self.try_begin_write()? else {
            return Ok(None);
        };
        guard.write_bytes(bytes)?;
        let mut published_meta = *meta;
        published_meta.payload_len = bytes.len() as u32;
        Ok(Some(guard.commit(published_meta)?))
    }

    /// Atomically pin the latest `ready` slot if its epoch differs from `last_seen_epoch`.
    /// Returns `Err(IpcError::Busy)` if another reader currently holds a pin on this handle.
    pub fn try_pin_latest(&self, last_seen_epoch: u64) -> Result<Option<PinnedReadGuard<'_>>> {
        if self
            .reading
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err(IpcError::Busy);
        }
        let Some((slot, epoch)) = try_pin_state(self.state_atomic(), last_seen_epoch) else {
            self.reading.store(false, Ordering::Release);
            return Ok(None);
        };
        if slot as u32 >= self.slot_count {
            unpin_state(self.state_atomic(), slot);
            self.reading.store(false, Ordering::Release);
            return Err(IpcError::CorruptHeader("ready slot out of range"));
        }
        let meta = match self.read_slot_meta(slot) {
            Ok(meta) => meta,
            Err(err) => {
                unpin_state(self.state_atomic(), slot);
                self.reading.store(false, Ordering::Release);
                return Err(err);
            }
        };
        if meta.payload_len as usize > self.slot_stride {
            unpin_state(self.state_atomic(), slot);
            self.reading.store(false, Ordering::Release);
            return Err(IpcError::CorruptHeader("slot payload_len exceeds slot_stride"));
        }
        Ok(Some(PinnedReadGuard {
            shm: self,
            slot,
            epoch,
            meta,
        }))
    }

    /// Pin the latest slot for the duration of `f`, guaranteeing release even on panic.
    pub fn consume_latest_with<R>(
        &self,
        last_seen_epoch: u64,
        f: impl FnOnce(u8, u64, SlotMetadata, &[u8]) -> R,
    ) -> Result<Option<R>> {
        let Some(guard) = self.try_pin_latest(last_seen_epoch)? else {
            return Ok(None);
        };
        Ok(Some(f(guard.slot, guard.epoch, guard.meta, guard.as_bytes())))
    }

    /// Pin the latest slot persistently (e.g. while bound as an external GPU buffer/texture).
    /// Requires `&mut self` so no concurrent `PinnedReadGuard` can alias or be stolen.
    /// Call `unpin_persistent` or invoke again with a newer epoch to release the previous slot.
    pub fn try_pin_persistent(&mut self, last_seen_epoch: u64) -> Result<Option<(u8, u64, SlotMetadata)>> {
        if self.persistent_pin.is_none()
            && self
                .reading
                .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
                .is_err()
        {
            return Err(IpcError::Busy);
        }
        let Some((slot, epoch)) = try_pin_state(self.state_atomic(), last_seen_epoch) else {
            if self.persistent_pin.is_none() {
                self.reading.store(false, Ordering::Release);
            }
            return Ok(None);
        };
        if slot as u32 >= self.slot_count {
            unpin_state(self.state_atomic(), slot);
            self.persistent_pin = None;
            self.reading.store(false, Ordering::Release);
            return Err(IpcError::CorruptHeader("ready slot out of range"));
        }
        let meta = match self.read_slot_meta(slot) {
            Ok(meta) => meta,
            Err(err) => {
                unpin_state(self.state_atomic(), slot);
                self.persistent_pin = None;
                self.reading.store(false, Ordering::Release);
                return Err(err);
            }
        };
        if meta.payload_len as usize > self.slot_stride {
            unpin_state(self.state_atomic(), slot);
            self.persistent_pin = None;
            self.reading.store(false, Ordering::Release);
            return Err(IpcError::CorruptHeader("slot payload_len exceeds slot_stride"));
        }
        self.persistent_pin = Some(slot);
        Ok(Some((slot, epoch, meta)))
    }

    /// Release a slot previously pinned via `try_pin_persistent`.
    pub fn unpin_persistent(&mut self, slot: u8) {
        unpin_state(self.state_atomic(), slot);
        if self.persistent_pin == Some(slot) {
            self.persistent_pin = None;
            self.reading.store(false, Ordering::Release);
        }
    }

    pub fn unpin_slot(&self, slot: u8) {
        unpin_state(self.state_atomic(), slot);
    }

    fn state_atomic(&self) -> &std::sync::atomic::AtomicU64 {
        // SAFETY: `self.len >= SLOT_ALIGN >= 256` and `self.ptr` is page-aligned (>= 8-byte aligned),
        // matching `MailboxHeader::state` at byte offset 8.
        unsafe { &*self.ptr.add(8).cast::<std::sync::atomic::AtomicU64>() }
    }

    fn dropped_atomic(&self) -> &std::sync::atomic::AtomicU64 {
        // SAFETY: `self.len >= SLOT_ALIGN >= 256` and `self.ptr` is page-aligned,
        // matching `MailboxHeader::dropped` at byte offset 216.
        unsafe { &*self.ptr.add(216).cast::<std::sync::atomic::AtomicU64>() }
    }

    fn read_header_bytes(&self, offset: usize) -> Result<[u8; HEADER_BYTES]> {
        let end = offset
            .checked_add(HEADER_BYTES)
            .ok_or(IpcError::CorruptHeader("header offset overflow"))?;
        if end > self.len {
            return Err(IpcError::CorruptHeader("header read out of bounds"));
        }
        let mut out = [0u8; HEADER_BYTES];
        // SAFETY: Range `[offset, offset + HEADER_BYTES)` is within the mapped region.
        unsafe {
            std::ptr::copy_nonoverlapping(self.ptr.add(offset), out.as_mut_ptr(), HEADER_BYTES);
        }
        Ok(out)
    }

    fn write_header_bytes(&self, offset: usize, bytes: &[u8; HEADER_BYTES]) -> Result<()> {
        let end = offset
            .checked_add(HEADER_BYTES)
            .ok_or(IpcError::CorruptHeader("header offset overflow"))?;
        if end > self.len {
            return Err(IpcError::CorruptHeader("header write out of bounds"));
        }
        // SAFETY: Range `[offset, offset + HEADER_BYTES)` is exclusively owned by caller and in-bounds.
        unsafe {
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), self.ptr.add(offset), HEADER_BYTES);
        }
        Ok(())
    }

    fn read_slot_meta(&self, slot: u8) -> Result<SlotMetadata> {
        let bytes = self.read_header_bytes(slot_meta_offset(slot as usize))?;
        SlotMetadata::read_from_header_bytes(&bytes)
    }
}

impl Drop for ShmRegion {
    fn drop(&mut self) {
        if let Some(slot) = self.persistent_pin.take() && !self.ptr.is_null() {
            unpin_state(self.state_atomic(), slot);
        }
        if !self.ptr.is_null() {
            // SAFETY: `self.ptr` and `self.len` came directly from `mmap` in this struct.
            unsafe {
                libc::munmap(self.ptr.cast::<libc::c_void>(), self.len);
            }
        }
        if self.owner {
            match &self.backing {
                ShmBacking::PosixName(name) => {
                    if let Ok(c_name) = CString::new(name.as_str()) {
                        // SAFETY: Valid NUL-terminated POSIX SHM name owned by this instance.
                        unsafe {
                            libc::shm_unlink(c_name.as_ptr());
                        }
                    }
                }
                ShmBacking::FilePath(path) => {
                    let _ = fs::remove_file(path);
                }
            }
        }
    }
}

/// Exclusive write guard for one unpinned, non-ready SHM slot.
pub struct WriteGuard<'a> {
    shm: &'a ShmRegion,
    slot: u8,
    written_len: usize,
}

impl WriteGuard<'_> {
    pub fn slot(&self) -> u8 {
        self.slot
    }

    pub fn capacity(&self) -> usize {
        self.shm.slot_stride
    }

    pub fn as_bytes_mut(&mut self) -> &mut [u8] {
        let off = slot_payload_offset(self.slot as usize, self.shm.slot_stride)
            .expect("validated slot payload offset");
        // SAFETY: While `WriteGuard` exists, `self.slot` is neither `ready` nor `pinned`,
        // and `ShmRegion::writing` prevents any second `WriteGuard`.
        unsafe { std::slice::from_raw_parts_mut(self.shm.ptr.add(off), self.shm.slot_stride) }
    }

    pub fn write_bytes(&mut self, data: &[u8]) -> Result<()> {
        if data.len() > self.shm.slot_stride {
            return Err(IpcError::Capacity("payload exceeds SHM slot_stride"));
        }
        self.as_bytes_mut()[..data.len()].copy_from_slice(data);
        self.written_len = data.len();
        Ok(())
    }

    pub fn commit(self, mut meta: SlotMetadata) -> Result<u64> {
        if meta.payload_len == 0 {
            meta.payload_len = self.written_len as u32;
        }
        if meta.payload_len as usize > self.shm.slot_stride {
            return Err(IpcError::Capacity("metadata payload_len exceeds SHM slot_stride"));
        }
        let mut buf = [0u8; HEADER_BYTES];
        meta.write_to_header_bytes(
            &mut buf,
            self.shm.slot_count,
            self.shm.slot_stride as u32,
            0,
            0,
            0,
        );
        self.shm.write_header_bytes(slot_meta_offset(self.slot as usize), &buf)?;
        let epoch = publish_state(self.shm.state_atomic(), self.shm.dropped_atomic(), self.slot);
        Ok(epoch)
    }
}

impl Drop for WriteGuard<'_> {
    fn drop(&mut self) {
        self.shm.writing.store(false, Ordering::Release);
    }
}

/// RAII read guard holding a pin on one SHM slot; automatically unpins on drop.
pub struct PinnedReadGuard<'a> {
    shm: &'a ShmRegion,
    slot: u8,
    epoch: u64,
    meta: SlotMetadata,
}

impl PinnedReadGuard<'_> {
    pub fn slot(&self) -> u8 {
        self.slot
    }

    pub fn epoch(&self) -> u64 {
        self.epoch
    }

    pub fn meta(&self) -> SlotMetadata {
        self.meta
    }

    pub fn as_bytes(&self) -> &[u8] {
        let off = slot_payload_offset(self.slot as usize, self.shm.slot_stride)
            .expect("validated slot payload offset");
        let len = (self.meta.payload_len as usize).min(self.shm.slot_stride);
        // SAFETY: While `PinnedReadGuard` lives, `pinned == self.slot`, so the single producer
        // skips this slot and `len <= slot_stride` stays strictly within the mapped region.
        unsafe { std::slice::from_raw_parts(self.shm.ptr.add(off), len) }
    }
}

impl Drop for PinnedReadGuard<'_> {
    fn drop(&mut self) {
        unpin_state(self.shm.state_atomic(), self.slot);
        self.shm.reading.store(false, Ordering::Release);
    }
}

fn validate_posix_name(name: &str) -> Result<CString> {
    let bytes = name.as_bytes();
    if bytes.len() < 2 || bytes[0] != b'/' || bytes.len() > MAX_POSIX_SHM_NAME {
        return Err(IpcError::InvalidName("POSIX SHM name must start with '/' and fit OS limit"));
    }
    if bytes[1..].contains(&b'/') {
        return Err(IpcError::InvalidName("POSIX SHM name must contain exactly one leading '/'"));
    }
    CString::new(name).map_err(|_| IpcError::InvalidName("POSIX SHM name contains NUL byte"))
}

fn validate_config(cfg: ShmConfig) -> Result<(u32, usize, usize)> {
    let count = cfg.slot_count as usize;
    if count == 0 || count > L2M_SLOTS {
        return Err(IpcError::Capacity("slot_count must be in 1..=3 for 2-bit packed state"));
    }
    if cfg.payload_bytes > u32::MAX as usize {
        return Err(IpcError::Capacity("payload_bytes exceeds u32::MAX"));
    }
    let stride = align_slot_stride(cfg.payload_bytes)?;
    if stride > u32::MAX as usize {
        return Err(IpcError::Capacity("aligned slot_stride exceeds u32::MAX"));
    }
    let total = total_region_bytes(count, stride)?;
    Ok((cfg.slot_count, stride, total))
}

fn ftruncate_fd(fd: i32, len: usize) -> Result<()> {
    let len_off = libc::off_t::try_from(len).map_err(|_| IpcError::Capacity("SHM size overflows off_t"))?;
    // SAFETY: `fd` is a valid open descriptor owned by the caller.
    if unsafe { libc::ftruncate(fd, len_off) } != 0 {
        return Err(IpcError::Io(io::Error::last_os_error()));
    }
    Ok(())
}

fn fstat_len(fd: i32) -> Result<usize> {
    let mut st = MaybeUninit::<libc::stat>::zeroed();
    // SAFETY: `fd` is valid and `st` points to writable stack storage for `struct stat`.
    if unsafe { libc::fstat(fd, st.as_mut_ptr()) } != 0 {
        return Err(IpcError::Io(io::Error::last_os_error()));
    }
    // SAFETY: `fstat` succeeded and initialized `st`.
    let st = unsafe { st.assume_init() };
    usize::try_from(st.st_size).map_err(|_| IpcError::CorruptHeader("negative or oversized SHM file"))
}

fn map_rw(fd: i32, len: usize) -> Result<*mut u8> {
    // SAFETY: `fd` is valid with length >= `len`; mapping is owned and unmapped in `Drop`.
    let raw = unsafe {
        libc::mmap(
            std::ptr::null_mut(),
            len,
            libc::PROT_READ | libc::PROT_WRITE,
            libc::MAP_SHARED,
            fd,
            0,
        )
    };
    if std::ptr::eq(raw, libc::MAP_FAILED) || raw.is_null() {
        return Err(IpcError::Io(io::Error::last_os_error()));
    }
    Ok(raw.cast::<u8>())
}

// Compile-time check that `MailboxHeader` offsets match `state_atomic` / `dropped_atomic`.
const _: () = assert!(std::mem::offset_of!(MailboxHeader, state) == 8);
const _: () = assert!(std::mem::offset_of!(MailboxHeader, dropped) == 216);
