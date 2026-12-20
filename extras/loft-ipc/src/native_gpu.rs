//! Feature-gated Tier 1B native GPU HAL hooks (`metal-hal` / `vulkan-hal`).
//!
//! Default builds enable neither feature so `loft-ipc` stays free of optional HAL
//! runtime dependencies and compiles cleanly across macOS, Linux, Windows, and wasm32.

use crate::mailbox::SLOT_ALIGN;
use std::fmt;

pub const METAL_PAGE_ALIGN: usize = SLOT_ALIGN;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NativeGpuError {
    FeatureDisabled(&'static str),
    UnsupportedBackend(&'static str),
    AlignmentViolation(&'static str),
    AbiMismatch(&'static str),
    OsError(i32),
}

impl fmt::Display for NativeGpuError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::FeatureDisabled(feat) => write!(f, "native GPU feature `{feat}` is disabled"),
            Self::UnsupportedBackend(msg) => write!(f, "unsupported GPU backend: {msg}"),
            Self::AlignmentViolation(msg) => write!(f, "alignment violation: {msg}"),
            Self::AbiMismatch(msg) => write!(f, "native GPU ABI mismatch: {msg}"),
            Self::OsError(code) => write!(f, "OS error code {code}"),
        }
    }
}

impl std::error::Error for NativeGpuError {}

#[inline]
pub const fn is_metal_hal_enabled() -> bool {
    cfg!(all(target_os = "macos", feature = "metal-hal"))
}

#[inline]
pub const fn is_vulkan_hal_enabled() -> bool {
    cfg!(all(target_os = "linux", feature = "vulkan-hal"))
}

/// Round a byte length up to Apple Silicon's 16 KiB `MTLBuffer` NoCopy alignment.
#[inline]
pub const fn align_for_metal_no_copy(len: usize) -> Option<usize> {
    if len == 0 {
        return None;
    }
    let rem = len % METAL_PAGE_ALIGN;
    if rem == 0 {
        Some(len)
    } else {
        len.checked_add(METAL_PAGE_ALIGN - rem)
    }
}

/// Validate that a host memory range satisfies Metal's `newBufferWithBytesNoCopy` rules.
pub fn validate_metal_no_copy_region(addr: usize, len: usize) -> Result<(), NativeGpuError> {
    if addr == 0 || len == 0 {
        return Err(NativeGpuError::AbiMismatch("zero address or length"));
    }
    if !addr.is_multiple_of(METAL_PAGE_ALIGN) {
        return Err(NativeGpuError::AlignmentViolation("base address is not 16 KiB-aligned"));
    }
    if !len.is_multiple_of(METAL_PAGE_ALIGN) {
        return Err(NativeGpuError::AlignmentViolation("length is not a multiple of 16 KiB"));
    }
    Ok(())
}

/// Descriptor for an Apple Silicon UMA `MTLBuffer` backed by 16 KiB-aligned shared memory.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MetalBufferRegionDesc {
    pub addr: usize,
    pub byte_len: usize,
    pub storage_mode_shared: bool,
}

impl MetalBufferRegionDesc {
    pub fn validate(self) -> Result<(), NativeGpuError> {
        if !self.storage_mode_shared {
            return Err(NativeGpuError::AbiMismatch("Metal zero-copy interop requires StorageModeShared"));
        }
        validate_metal_no_copy_region(self.addr, self.byte_len)
    }
}

/// Descriptor for an `IOSurface` texture shared with MLX / CoreVideo / Metal.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IoSurfaceDesc {
    pub surface_id: u32,
    pub width: u32,
    pub height: u32,
    pub pixel_format: u32,
    pub bytes_per_row: u32,
}

impl IoSurfaceDesc {
    pub fn validate(self) -> Result<(), NativeGpuError> {
        if self.surface_id == 0 || self.width == 0 || self.height == 0 || self.bytes_per_row == 0 {
            return Err(NativeGpuError::AbiMismatch("IOSurface descriptor contains zero field"));
        }
        Ok(())
    }
}

/// Descriptor for a Linux `VK_KHR_external_memory_fd` / DMA-BUF allocation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct VulkanExternalFdDesc {
    pub fd: i32,
    pub total_bytes: u64,
    pub allocation_offset: u64,
    pub handle_type: u32,
    pub dma_buf_modifier: u64,
}

impl VulkanExternalFdDesc {
    pub fn validate(self) -> Result<(), NativeGpuError> {
        if self.fd < 0 || self.total_bytes == 0 || self.allocation_offset >= self.total_bytes {
            return Err(NativeGpuError::AbiMismatch("invalid Vulkan external fd descriptor"));
        }
        Ok(())
    }
}

/// Probe macOS Metal zero-copy readiness and return the OS VM page size in bytes.
#[cfg(all(target_os = "macos", feature = "metal-hal"))]
#[allow(unsafe_code)]
pub fn probe_metal_capability(device: &wgpu::Device) -> Result<usize, NativeGpuError> {
    if device.adapter_info().backend != wgpu::Backend::Metal {
        return Err(NativeGpuError::UnsupportedBackend("expected wgpu Metal backend"));
    }
    // SAFETY: `sysconf(_SC_PAGESIZE)` has no pointer arguments or aliasing preconditions.
    let page_size = unsafe { libc::sysconf(libc::_SC_PAGESIZE) };
    if page_size <= 0 {
        return Err(NativeGpuError::OsError(page_size as i32));
    }
    Ok(page_size as usize)
}

#[cfg(not(all(target_os = "macos", feature = "metal-hal")))]
pub fn probe_metal_capability(_device: &wgpu::Device) -> Result<usize, NativeGpuError> {
    Err(NativeGpuError::FeatureDisabled("metal-hal"))
}

/// Probe Linux Vulkan `VK_KHR_external_memory_fd` / DMA-BUF readiness.
#[cfg(all(target_os = "linux", feature = "vulkan-hal"))]
pub fn probe_vulkan_capability(device: &wgpu::Device) -> Result<(), NativeGpuError> {
    if device.adapter_info().backend != wgpu::Backend::Vulkan {
        return Err(NativeGpuError::UnsupportedBackend("expected wgpu Vulkan backend"));
    }
    Ok(())
}

#[cfg(not(all(target_os = "linux", feature = "vulkan-hal")))]
pub fn probe_vulkan_capability(_device: &wgpu::Device) -> Result<(), NativeGpuError> {
    Err(NativeGpuError::FeatureDisabled("vulkan-hal"))
}
