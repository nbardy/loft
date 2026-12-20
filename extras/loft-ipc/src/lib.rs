//! Opt-in zero-copy and POSIX SHM/UDS multi-rate ML interop for Loft.
//!
//! All OS shared-memory and native HAL `unsafe` is isolated in `shm` and
//! `native_gpu`; core crates (`crates/loft-runner`, `crates/loft-ir`, etc.)
//! remain strictly `unsafe_code = "deny"`.

pub mod bridge;
pub mod export;
pub mod mailbox;
pub mod native_gpu;

#[cfg(unix)]
pub mod shm;
#[cfg(unix)]
pub mod uds;

pub use bridge::{BridgeConfig, BridgeMetrics, L2mSource, M2lUpdate};
#[cfg(unix)]
pub use bridge::MultiRateBridge;
pub use export::{ExportHandle, InteropTier, ShmBacking};
pub use mailbox::{
    ElemFormatTag, FLAG_CAM_CUT, FLAG_DISOCCLUSION_VALID, FLAG_RGB8, FLAG_VIEWPORT_RESIZED,
    HEADER_BYTES, L2M_SLOTS, M2L_SLOTS, MAILBOX_MAGIC, MAILBOX_VERSION, MailboxHeader,
    MailboxStateMachine, NO_SLOT, SLOT_ALIGN, SlotMetadata, align_slot_stride,
    compute_decay_weight, pack_state, slot_meta_offset, slot_payload_offset,
    total_region_bytes, unpack_state,
};
pub use native_gpu::{NativeGpuError, align_for_metal_no_copy};
#[cfg(unix)]
pub use shm::{PinnedReadGuard, ShmConfig, ShmRegion, WriteGuard};
#[cfg(unix)]
pub use uds::{
    AckPayload, ControlClient, ControlFrame, ControlOpcode, ControlServer, DoorbellPayload,
    StepPayload, UDS_HEADER_BYTES, UDS_MAGIC,
};

use loft_runner::RunnerError;
use std::{fmt, io};

#[derive(Debug)]
pub enum IpcError {
    Io(io::Error),
    Runner(RunnerError),
    NativeGpu(NativeGpuError),
    InvalidName(&'static str),
    CorruptHeader(&'static str),
    Protocol(&'static str),
    Alignment(&'static str),
    Capacity(&'static str),
    MissingPool(&'static str),
    Busy,
}

impl fmt::Display for IpcError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Io(err) => write!(f, "IPC I/O error: {err}"),
            Self::Runner(err) => write!(f, "Loft runner error: {err:?}"),
            Self::NativeGpu(err) => write!(f, "native GPU interop error: {err}"),
            Self::InvalidName(msg) => write!(f, "invalid IPC name: {msg}"),
            Self::CorruptHeader(msg) => write!(f, "corrupt mailbox header: {msg}"),
            Self::Protocol(msg) => write!(f, "IPC protocol error: {msg}"),
            Self::Alignment(msg) => write!(f, "IPC alignment error: {msg}"),
            Self::Capacity(msg) => write!(f, "IPC capacity error: {msg}"),
            Self::MissingPool(msg) => write!(f, "IPC missing external pool: {msg}"),
            Self::Busy => f.write_str("IPC write slot already claimed"),
        }
    }
}

impl std::error::Error for IpcError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Io(err) => Some(err),
            Self::NativeGpu(err) => Some(err),
            Self::Runner(_)
            | Self::InvalidName(_)
            | Self::CorruptHeader(_)
            | Self::Protocol(_)
            | Self::Alignment(_)
            | Self::Capacity(_)
            | Self::MissingPool(_)
            | Self::Busy => None,
        }
    }
}

impl From<io::Error> for IpcError {
    fn from(err: io::Error) -> Self {
        Self::Io(err)
    }
}

impl From<RunnerError> for IpcError {
    fn from(err: RunnerError) -> Self {
        Self::Runner(err)
    }
}

impl From<NativeGpuError> for IpcError {
    fn from(err: NativeGpuError) -> Self {
        Self::NativeGpu(err)
    }
}

pub type Result<T> = std::result::Result<T, IpcError>;
