//! Event-driven `AF_UNIX` binary control doorbell (replaces HTTP/JSON polling).
//!
//! Frame header (16 bytes, little-endian, matching `tools/loft_ipc.py`):
//! `[magic: u32, opcode: u16, flags: u16, payload_len: u32, seq: u32]`

use crate::{IpcError, Result};
use std::{
    fs,
    io::{Read, Write},
    os::unix::net::{UnixListener, UnixStream},
    path::{Path, PathBuf},
    time::Duration,
};

pub const UDS_MAGIC: u32 = 0x4C49_5043; // "LIPC"
pub const UDS_HEADER_BYTES: usize = 16;
pub const MAX_MSG_BYTES: usize = 16 * 1024 * 1024;

#[repr(u16)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ControlOpcode {
    Hello = 1,
    Welcome = 2,
    Doorbell = 3,
    Ack = 4,
    SetParam = 5,
    StepRequest = 6,
    Ping = 7,
    Pong = 8,
    Shutdown = 9,
    Error = 255,
}

impl ControlOpcode {
    pub const fn as_u16(self) -> u16 {
        self as u16
    }

    pub const fn from_u16(v: u16) -> Option<Self> {
        match v {
            1 => Some(Self::Hello),
            2 => Some(Self::Welcome),
            3 => Some(Self::Doorbell),
            4 => Some(Self::Ack),
            5 => Some(Self::SetParam),
            6 => Some(Self::StepRequest),
            7 => Some(Self::Ping),
            8 => Some(Self::Pong),
            9 => Some(Self::Shutdown),
            255 => Some(Self::Error),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ControlFrame {
    pub opcode: ControlOpcode,
    pub flags: u16,
    pub seq: u32,
    pub payload: Vec<u8>,
}

impl ControlFrame {
    pub fn empty(opcode: ControlOpcode, seq: u32) -> Self {
        Self { opcode, flags: 0, seq, payload: Vec::new() }
    }

    pub fn with_payload(opcode: ControlOpcode, seq: u32, payload: Vec<u8>) -> Self {
        Self { opcode, flags: 0, seq, payload }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DoorbellPayload {
    pub epoch: u64,
    pub table_id: u32,
    pub active_rows: u32,
}

impl DoorbellPayload {
    pub fn encode(self) -> [u8; 16] {
        let mut out = [0u8; 16];
        out[0..8].copy_from_slice(&self.epoch.to_le_bytes());
        out[8..12].copy_from_slice(&self.table_id.to_le_bytes());
        out[12..16].copy_from_slice(&self.active_rows.to_le_bytes());
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self> {
        if bytes.len() != 16 {
            return Err(IpcError::Protocol("Doorbell payload must be 16 bytes"));
        }
        Ok(Self {
            epoch: u64::from_le_bytes(bytes[0..8].try_into().expect("8 bytes")),
            table_id: u32::from_le_bytes(bytes[8..12].try_into().expect("4 bytes")),
            active_rows: u32::from_le_bytes(bytes[12..16].try_into().expect("4 bytes")),
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AckPayload {
    pub epoch: u64,
    pub status: u32,
    pub dropped: u32,
}

impl AckPayload {
    pub fn encode(self) -> [u8; 16] {
        let mut out = [0u8; 16];
        out[0..8].copy_from_slice(&self.epoch.to_le_bytes());
        out[8..12].copy_from_slice(&self.status.to_le_bytes());
        out[12..16].copy_from_slice(&self.dropped.to_le_bytes());
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self> {
        if bytes.len() != 16 {
            return Err(IpcError::Protocol("Ack payload must be 16 bytes"));
        }
        Ok(Self {
            epoch: u64::from_le_bytes(bytes[0..8].try_into().expect("8 bytes")),
            status: u32::from_le_bytes(bytes[8..12].try_into().expect("4 bytes")),
            dropped: u32::from_le_bytes(bytes[12..16].try_into().expect("4 bytes")),
        })
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StepPayload {
    pub frame_time_s: f64,
    pub steps: u32,
    pub flags: u32,
}

impl StepPayload {
    pub fn encode(self) -> [u8; 16] {
        let mut out = [0u8; 16];
        out[0..8].copy_from_slice(&self.frame_time_s.to_bits().to_le_bytes());
        out[8..12].copy_from_slice(&self.steps.to_le_bytes());
        out[12..16].copy_from_slice(&self.flags.to_le_bytes());
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self> {
        if bytes.len() != 16 {
            return Err(IpcError::Protocol("StepRequest payload must be 16 bytes"));
        }
        Ok(Self {
            frame_time_s: f64::from_bits(u64::from_le_bytes(bytes[0..8].try_into().expect("8 bytes"))),
            steps: u32::from_le_bytes(bytes[8..12].try_into().expect("4 bytes")),
            flags: u32::from_le_bytes(bytes[12..16].try_into().expect("4 bytes")),
        })
    }
}

pub fn encode_params(params: &[(u32, f32)]) -> Vec<u8> {
    let mut out = Vec::with_capacity(params.len() * 8);
    for &(id, value) in params {
        out.extend_from_slice(&id.to_le_bytes());
        out.extend_from_slice(&value.to_bits().to_le_bytes());
    }
    out
}

pub fn decode_params(bytes: &[u8]) -> Result<Vec<(u32, f32)>> {
    if !bytes.len().is_multiple_of(8) {
        return Err(IpcError::Protocol("SetParam payload length must be a multiple of 8 bytes"));
    }
    Ok(bytes
        .as_chunks::<8>()
        .0
        .iter()
        .map(|chunk| {
            let id = u32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
            let val = f32::from_bits(u32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]));
            (id, val)
        })
        .collect())
}

pub fn write_frame(stream: &mut UnixStream, frame: &ControlFrame) -> Result<()> {
    if frame.payload.len() > MAX_MSG_BYTES {
        return Err(IpcError::Capacity("UDS frame payload exceeds MAX_MSG_BYTES"));
    }
    let mut head = [0u8; UDS_HEADER_BYTES];
    head[0..4].copy_from_slice(&UDS_MAGIC.to_le_bytes());
    head[4..6].copy_from_slice(&frame.opcode.as_u16().to_le_bytes());
    head[6..8].copy_from_slice(&frame.flags.to_le_bytes());
    head[8..12].copy_from_slice(&(frame.payload.len() as u32).to_le_bytes());
    head[12..16].copy_from_slice(&frame.seq.to_le_bytes());
    stream.write_all(&head)?;
    if !frame.payload.is_empty() {
        stream.write_all(&frame.payload)?;
    }
    stream.flush()?;
    Ok(())
}

pub fn read_frame(stream: &mut UnixStream) -> Result<ControlFrame> {
    let mut head = [0u8; UDS_HEADER_BYTES];
    stream.read_exact(&mut head)?;
    let magic = u32::from_le_bytes(head[0..4].try_into().expect("4 bytes"));
    if magic != UDS_MAGIC {
        return Err(IpcError::Protocol("bad UDS_MAGIC"));
    }
    let op_raw = u16::from_le_bytes(head[4..6].try_into().expect("2 bytes"));
    let opcode = ControlOpcode::from_u16(op_raw).ok_or(IpcError::Protocol("unknown ControlOpcode"))?;
    let flags = u16::from_le_bytes(head[6..8].try_into().expect("2 bytes"));
    let payload_len = u32::from_le_bytes(head[8..12].try_into().expect("4 bytes")) as usize;
    if payload_len > MAX_MSG_BYTES {
        return Err(IpcError::Capacity("UDS incoming payload exceeds MAX_MSG_BYTES"));
    }
    let seq = u32::from_le_bytes(head[12..16].try_into().expect("4 bytes"));
    let mut payload = vec![0u8; payload_len];
    if payload_len > 0 {
        stream.read_exact(&mut payload)?;
    }
    Ok(ControlFrame { opcode, flags, seq, payload })
}

pub struct ControlServer {
    listener: UnixListener,
    path: PathBuf,
}

impl ControlServer {
    pub fn bind(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref().to_path_buf();
        let listener = UnixListener::bind(&path)?;
        Ok(Self { listener, path })
    }

    pub fn bind_replacing(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref();
        if path.exists() {
            fs::remove_file(path)?;
        }
        Self::bind(path)
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn accept(&self) -> Result<UnixStream> {
        let (stream, _) = self.listener.accept()?;
        stream.set_nonblocking(false)?;
        Ok(stream)
    }
}

impl Drop for ControlServer {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

pub struct ControlClient {
    stream: UnixStream,
}

impl ControlClient {
    pub fn connect(path: impl AsRef<Path>) -> Result<Self> {
        let stream = UnixStream::connect(path)?;
        Ok(Self { stream })
    }

    pub fn set_read_timeout(&self, timeout: Option<Duration>) -> Result<()> {
        self.stream.set_read_timeout(timeout)?;
        Ok(())
    }

    pub fn send_frame(&mut self, frame: &ControlFrame) -> Result<()> {
        write_frame(&mut self.stream, frame)
    }

    pub fn recv_frame(&mut self) -> Result<ControlFrame> {
        read_frame(&mut self.stream)
    }

    pub fn doorbell(&mut self, payload: DoorbellPayload, seq: u32) -> Result<()> {
        self.send_frame(&ControlFrame::with_payload(
            ControlOpcode::Doorbell,
            seq,
            payload.encode().to_vec(),
        ))
    }

    pub fn wait_ack(&mut self) -> Result<(AckPayload, u32)> {
        let frame = self.recv_frame()?;
        if frame.opcode != ControlOpcode::Ack {
            return Err(IpcError::Protocol("expected Ack frame"));
        }
        Ok((AckPayload::decode(&frame.payload)?, frame.seq))
    }

    pub fn set_params(&mut self, params: &[(u32, f32)], seq: u32) -> Result<()> {
        self.send_frame(&ControlFrame::with_payload(
            ControlOpcode::SetParam,
            seq,
            encode_params(params),
        ))
    }

    pub fn step(&mut self, payload: StepPayload, seq: u32) -> Result<()> {
        self.send_frame(&ControlFrame::with_payload(
            ControlOpcode::StepRequest,
            seq,
            payload.encode().to_vec(),
        ))
    }

    pub fn ping(&mut self, seq: u32) -> Result<u32> {
        self.send_frame(&ControlFrame::empty(ControlOpcode::Ping, seq))?;
        let reply = self.recv_frame()?;
        if reply.opcode != ControlOpcode::Pong {
            return Err(IpcError::Protocol("expected Pong frame"));
        }
        Ok(reply.seq)
    }

    pub fn shutdown(&mut self, seq: u32) -> Result<()> {
        self.send_frame(&ControlFrame::empty(ControlOpcode::Shutdown, seq))
    }
}
