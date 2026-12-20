//! Cross-process memory export handles for Tier 1B native HAL and Tier 2 POSIX SHM.

use std::path::PathBuf;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InteropTier {
    Tier1ZeroCopyHal,
    Tier2AsyncShm,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ShmBacking {
    PosixName(String),
    FilePath(PathBuf),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ExportHandle {
    PosixShm {
        backing: ShmBacking,
        total_bytes: usize,
        slot_count: u32,
        slot_stride: usize,
        page_aligned_16k: bool,
    },
    #[cfg(target_os = "macos")]
    MetalSharedShm {
        backing: ShmBacking,
        total_bytes: usize,
        slot_count: u32,
        slot_stride: usize,
        payload_offset: usize,
    },
    #[cfg(target_os = "macos")]
    IoSurface {
        surface_id: u32,
        width: u32,
        height: u32,
        pixel_format: u32,
        bytes_per_row: u32,
    },
    #[cfg(target_os = "linux")]
    VulkanExternalFd {
        fd: i32,
        total_bytes: u64,
        allocation_offset: u64,
        handle_type: u32,
        dma_buf_modifier: u64,
    },
}

impl ExportHandle {
    pub const fn kind_tag(&self) -> u32 {
        match self {
            Self::PosixShm { .. } => 1,
            #[cfg(target_os = "macos")]
            Self::MetalSharedShm { .. } => 2,
            #[cfg(target_os = "macos")]
            Self::IoSurface { .. } => 3,
            #[cfg(target_os = "linux")]
            Self::VulkanExternalFd { .. } => 4,
        }
    }

    pub const fn tier(&self) -> InteropTier {
        match self {
            Self::PosixShm { .. } => InteropTier::Tier2AsyncShm,
            #[cfg(target_os = "macos")]
            Self::MetalSharedShm { .. } | Self::IoSurface { .. } => InteropTier::Tier1ZeroCopyHal,
            #[cfg(target_os = "linux")]
            Self::VulkanExternalFd { .. } => InteropTier::Tier1ZeroCopyHal,
        }
    }

    pub const fn is_zero_copy(&self) -> bool {
        matches!(self.tier(), InteropTier::Tier1ZeroCopyHal)
    }
}
