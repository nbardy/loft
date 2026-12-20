#!/usr/bin/env python3
"""Zero-dependency Python 3 client for Loft IPC (`extras/loft-ipc`).

Matches `MailboxHeader` (`extras/loft-ipc/src/mailbox.rs`) and `uds.rs` byte-for-byte
using only Python stdlib (`mmap`, `socket`, `struct`). Optional `numpy` enables zero-copy
`ndarray` views over pinned mailbox slots without copying payloads.

Usage:
    python3 tools/loft_ipc.py --self-test
"""

from __future__ import annotations

import argparse
from contextlib import contextmanager
from dataclasses import dataclass, field
from enum import IntEnum
import mmap
import os
import socket
import struct
import tempfile
import threading
from typing import Iterator, Optional

try:
    import fcntl as _fcntl
except ImportError:  # pragma: no cover - non-Unix platforms
    _fcntl = None

try:
    import numpy as _np  # type: ignore
except ImportError:  # pragma: no cover - optional zero-copy acceleration
    _np = None

MAILBOX_MAGIC = 0x4C4D_4258  # "LMBX"
MAILBOX_VERSION = 1
SLOT_ALIGN = 16 * 1024
HEADER_BYTES = 256
L2M_SLOTS = 3
M2L_SLOTS = 2
NO_SLOT = 3
EPOCH_MASK = (1 << 60) - 1

FLAG_CAM_CUT = 1 << 0
FLAG_VIEWPORT_RESIZED = 1 << 1
FLAG_DISOCCLUSION_VALID = 1 << 2
FLAG_RGB8 = 1 << 3

# Exact match to `MailboxHeader` (`#[repr(C, align(64))]`, 256 bytes, little-endian).
HEADER_STRUCT = struct.Struct("<IIQQdQIIIIII16f16fIIIIQQII24s")
assert HEADER_STRUCT.size == HEADER_BYTES, f"expected {HEADER_BYTES}, got {HEADER_STRUCT.size}"
STATE_STRUCT = struct.Struct("<Q")
DROPPED_OFFSET = 216
STATE_OFFSET = 8

UDS_MAGIC = 0x4C49_5043  # "LIPC"
UDS_HEADER_STRUCT = struct.Struct("<IHHII")
UDS_HEADER_BYTES = UDS_HEADER_STRUCT.size
MAX_MSG_BYTES = 16 * 1024 * 1024
DOORBELL_STRUCT = struct.Struct("<QII")
STEP_STRUCT = struct.Struct("<dII")
PARAM_STRUCT = struct.Struct("<If")

IDENTITY_MAT4 = (
    1.0, 0.0, 0.0, 0.0,
    0.0, 1.0, 0.0, 0.0,
    0.0, 0.0, 1.0, 0.0,
    0.0, 0.0, 0.0, 1.0,
)


class ElemFormatTag(IntEnum):
    RAW = 0
    F32 = 1
    U32 = 2
    RGB8 = 3
    RGBA8 = 4
    RGBA16F = 5


class ControlOpcode(IntEnum):
    HELLO = 1
    WELCOME = 2
    DOORBELL = 3
    ACK = 4
    SET_PARAM = 5
    STEP_REQUEST = 6
    PING = 7
    PONG = 8
    SHUTDOWN = 9
    ERROR = 255


def pack_state(epoch: int, pinned: int, ready: int) -> int:
    return ((epoch & EPOCH_MASK) << 4) | ((pinned & 0x3) << 2) | (ready & 0x3)


def unpack_state(state: int) -> tuple[int, int, int]:
    return (state >> 4, (state >> 2) & 0x3, state & 0x3)


def align_slot_stride(payload_bytes: int) -> int:
    if payload_bytes <= 0:
        raise ValueError("payload_bytes must be positive")
    rem = payload_bytes % SLOT_ALIGN
    return payload_bytes if rem == 0 else payload_bytes + (SLOT_ALIGN - rem)


def slot_meta_offset(slot: int) -> int:
    return HEADER_BYTES * (1 + slot)


def slot_payload_offset(slot: int, slot_stride: int) -> int:
    return SLOT_ALIGN + slot * slot_stride


def total_region_bytes(slot_count: int, slot_stride: int) -> int:
    if slot_count < 1 or slot_count > L2M_SLOTS:
        raise ValueError("slot_count must be in 1..=3 for 2-bit packed state")
    if slot_stride <= 0 or slot_stride % SLOT_ALIGN != 0:
        raise ValueError("slot_stride must be a non-zero multiple of 16 KiB")
    return SLOT_ALIGN + slot_count * slot_stride


@dataclass
class MailboxMeta:
    source_epoch: int = 0
    frame_time_s: float = 0.0
    sim_tick: int = 0
    ttl_ms: int = 0
    flags: int = 0
    payload_len: int = 0
    view_proj: tuple[float, ...] = field(default_factory=lambda: IDENTITY_MAT4)
    inv_view_proj: tuple[float, ...] = field(default_factory=lambda: IDENTITY_MAT4)
    width: int = 0
    height: int = 0
    channels: int = 0
    elem_format: int = int(ElemFormatTag.RAW)
    table_id: int = 0
    active_rows: int = 0

    def pack_header(
        self,
        slot_count: int,
        slot_stride: int,
        state: int = 0,
        m2l_state: int = 0,
        dropped: int = 0,
    ) -> bytes:
        if len(self.view_proj) != 16 or len(self.inv_view_proj) != 16:
            raise ValueError("view_proj and inv_view_proj must contain 16 floats")
        return HEADER_STRUCT.pack(
            MAILBOX_MAGIC,
            MAILBOX_VERSION,
            state,
            self.source_epoch,
            self.frame_time_s,
            self.sim_tick,
            self.ttl_ms,
            self.flags,
            slot_count,
            slot_stride,
            self.payload_len,
            HEADER_BYTES,
            *self.view_proj,
            *self.inv_view_proj,
            self.width,
            self.height,
            self.channels,
            self.elem_format,
            m2l_state,
            dropped,
            self.table_id,
            self.active_rows,
            b"\x00" * 24,
        )

    @classmethod
    def unpack_header(cls, buf: bytes | bytearray | memoryview, offset: int = 0) -> tuple["MailboxMeta", int, int, int, int, int]:
        fields = HEADER_STRUCT.unpack_from(buf, offset)
        magic, version = fields[0], fields[1]
        if magic != MAILBOX_MAGIC:
            raise ValueError(f"bad MAILBOX_MAGIC: {magic:#x}")
        if version != MAILBOX_VERSION:
            raise ValueError(f"unsupported MAILBOX_VERSION: {version}")
        state = fields[2]
        slot_count, slot_stride, payload_len, header_bytes = fields[8], fields[9], fields[10], fields[11]
        if header_bytes != HEADER_BYTES:
            raise ValueError(f"unexpected header_bytes: {header_bytes}")
        meta = cls(
            source_epoch=fields[3],
            frame_time_s=fields[4],
            sim_tick=fields[5],
            ttl_ms=fields[6],
            flags=fields[7],
            payload_len=payload_len,
            view_proj=tuple(fields[12:28]),
            inv_view_proj=tuple(fields[28:44]),
            width=fields[44],
            height=fields[45],
            channels=fields[46],
            elem_format=fields[47],
            table_id=fields[50],
            active_rows=fields[51],
        )
        m2l_state, dropped = fields[48], fields[49]
        return meta, slot_count, slot_stride, state, m2l_state, dropped


class ShmMailbox:
    """Zero-copy mmap client matching `extras/loft-ipc/src/shm.rs`.

    Synchronization contract (HALF-DUPLEX LOCKSTEP ONLY):
    Pure-Python `struct.unpack_from` / `struct.pack_into` performs non-atomic RMW on
    `STATE_OFFSET` (8) and `DROPPED_OFFSET` (216), so uncoordinated concurrent async
    multi-rate access against Rust's `AtomicU64::compare_exchange_weak` is NOT supported.
    - Python<->Python accesses are serialized via `fcntl.flock(LOCK_EX)` on the backing fd.
    - Cross-process Rust<->Python accesses MUST run strictly in half-duplex lockstep gated
      by `ControlClient` (`doorbell` / `wait_doorbell` / `wait_ack`), where Unix socket I/O
      provides both mutual exclusion and a full ARM64 cross-process memory barrier.
    - Single-handle double-pinning is rejected with `RuntimeError`.
    For uncoordinated async multi-rate Python access, use a Rust/C atomic CAS shim.
    """

    def __init__(self, fd: int, mm: mmap.mmap, slot_count: int, slot_stride: int, *, owner: bool, path: Optional[str] = None) -> None:
        self._fd = fd
        self._mm = mm
        self._view = memoryview(mm)
        self.slot_count = slot_count
        self.slot_stride = slot_stride
        self._owner = owner
        self._path = path
        self._held_pin: Optional[int] = None

    @contextmanager
    def _state_lock(self) -> Iterator[None]:
        if _fcntl is not None and self._fd >= 0:
            _fcntl.flock(self._fd, _fcntl.LOCK_EX)
        try:
            yield
        finally:
            if _fcntl is not None and self._fd >= 0:
                _fcntl.flock(self._fd, _fcntl.LOCK_UN)

    @classmethod
    def create_file(
        cls,
        path: str | os.PathLike[str],
        slot_count: int,
        payload_bytes: int,
        *,
        elem_format: int = int(ElemFormatTag.RAW),
        width: int = 0,
        height: int = 1,
        channels: int = 1,
        table_id: int = 0,
    ) -> "ShmMailbox":
        stride = align_slot_stride(payload_bytes)
        total = total_region_bytes(slot_count, stride)
        path_str = os.fspath(path)
        fd = os.open(path_str, os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600)
        try:
            os.ftruncate(fd, total)
            mm = mmap.mmap(fd, total, flags=mmap.MAP_SHARED, prot=mmap.PROT_READ | mmap.PROT_WRITE)
        except Exception:
            os.close(fd)
            os.unlink(path_str)
            raise
        init_state = pack_state(0, NO_SLOT, NO_SLOT)
        meta = MailboxMeta(
            payload_len=payload_bytes,
            width=width or payload_bytes,
            height=height,
            channels=channels,
            elem_format=int(elem_format),
            table_id=table_id,
        )
        hdr = meta.pack_header(slot_count, stride, state=init_state, m2l_state=init_state, dropped=0)
        mm[0:HEADER_BYTES] = hdr
        for s in range(slot_count):
            off = slot_meta_offset(s)
            mm[off : off + HEADER_BYTES] = hdr
        return cls(fd, mm, slot_count, stride, owner=True, path=path_str)

    @classmethod
    def open_file(cls, path: str | os.PathLike[str]) -> "ShmMailbox":
        path_str = os.fspath(path)
        fd = os.open(path_str, os.O_RDWR)
        try:
            size = os.fstat(fd).st_size
            if size < SLOT_ALIGN:
                raise ValueError("SHM region smaller than header page")
            mm = mmap.mmap(fd, size, flags=mmap.MAP_SHARED, prot=mmap.PROT_READ | mmap.PROT_WRITE)
        except Exception:
            os.close(fd)
            raise
        try:
            meta, slot_count, slot_stride, _, _, _ = MailboxMeta.unpack_header(mm, 0)
            needed = total_region_bytes(slot_count, slot_stride)
            if meta.payload_len > slot_stride or size < needed:
                raise ValueError("SHM region truncated or inconsistent")
        except Exception:
            mm.close()
            os.close(fd)
            raise
        return cls(fd, mm, slot_count, slot_stride, owner=False, path=path_str)

    def close(self) -> None:
        if getattr(self, "_view", None) is not None:
            self._view.release()
            self._view = None  # type: ignore[assignment]
        if getattr(self, "_mm", None) is not None:
            self._mm.close()
            self._mm = None  # type: ignore[assignment]
        if getattr(self, "_fd", -1) >= 0:
            os.close(self._fd)
            self._fd = -1
        if self._owner and self._path is not None:
            try:
                os.unlink(self._path)
            except FileNotFoundError:
                pass
            self._owner = False

    def __enter__(self) -> "ShmMailbox":
        return self

    def __exit__(self, *_exc: object) -> None:
        self.close()

    def state(self) -> tuple[int, int, int]:
        raw = STATE_STRUCT.unpack_from(self._mm, STATE_OFFSET)[0]
        return unpack_state(raw)

    def dropped(self) -> int:
        return STATE_STRUCT.unpack_from(self._mm, DROPPED_OFFSET)[0]

    def read_slot_meta(self, slot: int) -> MailboxMeta:
        if slot < 0 or slot >= self.slot_count:
            raise IndexError(f"slot {slot} out of range 0..{self.slot_count}")
        meta, _, _, _, _, _ = MailboxMeta.unpack_header(self._mm, slot_meta_offset(slot))
        return meta

    def write_slot_meta(self, slot: int, meta: MailboxMeta) -> None:
        if slot < 0 or slot >= self.slot_count:
            raise IndexError(f"slot {slot} out of range 0..{self.slot_count}")
        off = slot_meta_offset(slot)
        self._mm[off : off + HEADER_BYTES] = meta.pack_header(self.slot_count, self.slot_stride)

    def payload_view(self, slot: int, length: Optional[int] = None) -> memoryview:
        if slot < 0 or slot >= self.slot_count:
            raise IndexError(f"slot {slot} out of range 0..{self.slot_count}")
        n = self.slot_stride if length is None else length
        if n < 0 or n > self.slot_stride:
            raise ValueError(f"length {n} exceeds slot_stride {self.slot_stride}")
        start = slot_payload_offset(slot, self.slot_stride)
        return self._view[start : start + n]

    def payload_array(self, slot: int, dtype: object = None, shape: Optional[tuple[int, ...]] = None, length: Optional[int] = None) -> object:
        """Return a zero-copy NumPy ndarray view over `slot` (requires optional `numpy`)."""
        if _np is None:
            raise RuntimeError("numpy is not installed; use payload_view() for zero-copy stdlib memoryview")
        arr = _np.frombuffer(self.payload_view(slot, length), dtype=dtype or _np.uint8)
        return arr.reshape(shape) if shape is not None else arr

    def try_pin_latest(self, last_seen_epoch: int = 0) -> Optional[tuple[int, int, MailboxMeta, memoryview]]:
        """Pin the latest `ready` slot in half-duplex lockstep; call `unpin(slot)` after releasing `view`."""
        if self._held_pin is not None:
            raise RuntimeError(f"slot {self._held_pin} is already pinned on this handle")
        with self._state_lock():
            epoch, _pinned, ready = self.state()
            if ready == NO_SLOT or epoch == last_seen_epoch:
                return None
            STATE_STRUCT.pack_into(self._mm, STATE_OFFSET, pack_state(epoch, ready, ready))
            meta = self.read_slot_meta(ready)
            if meta.payload_len > self.slot_stride:
                STATE_STRUCT.pack_into(self._mm, STATE_OFFSET, pack_state(epoch, NO_SLOT, ready))
                raise ValueError(f"slot payload_len {meta.payload_len} exceeds slot_stride {self.slot_stride}")
            self._held_pin = ready
            view = self.payload_view(ready, meta.payload_len)
            return ready, epoch, meta, view

    def unpin(self, slot: int) -> None:
        with self._state_lock():
            epoch, pinned, ready = self.state()
            if pinned == slot:
                STATE_STRUCT.pack_into(self._mm, STATE_OFFSET, pack_state(epoch, NO_SLOT, ready))
            if self._held_pin == slot:
                self._held_pin = None

    def publish_latest(self, data: bytes | bytearray | memoryview, meta: MailboxMeta) -> Optional[int]:
        """Publish `data` into a free slot under `flock` (requires half-duplex lockstep with Rust peers)."""
        if len(data) > self.slot_stride:
            raise ValueError(f"payload length {len(data)} exceeds slot_stride {self.slot_stride}")
        with self._state_lock():
            epoch, pinned, ready = self.state()
            free = next((s for s in range(self.slot_count) if s != pinned and s != ready), None)
            if free is None:
                return None
            start = slot_payload_offset(free, self.slot_stride)
            self._view[start : start + len(data)] = data
            next_meta = MailboxMeta(
                source_epoch=meta.source_epoch,
                frame_time_s=meta.frame_time_s,
                sim_tick=meta.sim_tick,
                ttl_ms=meta.ttl_ms,
                flags=meta.flags,
                payload_len=len(data),
                view_proj=meta.view_proj,
                inv_view_proj=meta.inv_view_proj,
                width=meta.width,
                height=meta.height,
                channels=meta.channels,
                elem_format=meta.elem_format,
                table_id=meta.table_id,
                active_rows=meta.active_rows,
            )
            self.write_slot_meta(free, next_meta)
            next_epoch = (epoch + 1) & EPOCH_MASK
            if ready != NO_SLOT and ready != pinned:
                cur_dropped = STATE_STRUCT.unpack_from(self._mm, DROPPED_OFFSET)[0]
                STATE_STRUCT.pack_into(self._mm, DROPPED_OFFSET, cur_dropped + 1)
            STATE_STRUCT.pack_into(self._mm, STATE_OFFSET, pack_state(next_epoch, pinned, free))
            return next_epoch

    def publish_and_doorbell(
        self,
        ctrl: "ControlClient",
        data: bytes | bytearray | memoryview,
        meta: MailboxMeta,
        *,
        seq: int = 0,
    ) -> Optional[int]:
        """Half-duplex Rust<->Python handoff: publish under flock, ring UDS doorbell, and await Ack."""
        epoch = self.publish_latest(data, meta)
        if epoch is None:
            return None
        ctrl.doorbell(epoch, table_id=meta.table_id, active_rows=meta.active_rows, seq=seq)
        ack_epoch, status, _dropped, _reply_seq = ctrl.wait_ack()
        if status != 0 or ack_epoch != epoch:
            raise RuntimeError(f"doorbell ack mismatch: status={status}, ack_epoch={ack_epoch}, expected={epoch}")
        return epoch

    def recv_and_pin(
        self,
        ctrl: "ControlClient",
        last_seen_epoch: int = 0,
    ) -> Optional[tuple[int, int, MailboxMeta, memoryview, int]]:
        """Half-duplex Rust<->Python handoff: wait for UDS doorbell (barrier), then pin latest slot."""
        _db_epoch, _tid, _rows, seq = ctrl.wait_doorbell()
        pinned = self.try_pin_latest(last_seen_epoch)
        if pinned is None:
            return None
        slot, epoch, meta, view = pinned
        return slot, epoch, meta, view, seq


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    out = bytearray(n)
    view = memoryview(out)
    got = 0
    while got < n:
        chunk = sock.recv_into(view[got:], n - got)
        if chunk == 0:
            raise EOFError("unexpected EOF on Loft IPC control socket")
        got += chunk
    return bytes(out)


class ControlClient:
    """Event-driven AF_UNIX binary doorbell client matching `extras/loft-ipc/src/uds.rs`."""

    def __init__(self, sock: socket.socket) -> None:
        self._sock = sock

    @classmethod
    def connect(cls, sock_path: str | os.PathLike[str], timeout_s: float = 10.0) -> "ControlClient":
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(timeout_s)
        sock.connect(os.fspath(sock_path))
        return cls(sock)

    def close(self) -> None:
        self._sock.close()

    def __enter__(self) -> "ControlClient":
        return self

    def __exit__(self, *_exc: object) -> None:
        self.close()

    def send_msg(self, opcode: ControlOpcode, payload: bytes = b"", seq: int = 0, flags: int = 0) -> None:
        if len(payload) > MAX_MSG_BYTES:
            raise ValueError("UDS message exceeds MAX_MSG_BYTES")
        header = UDS_HEADER_STRUCT.pack(UDS_MAGIC, int(opcode), flags, len(payload), seq)
        self._sock.sendall(header + payload if payload else header)

    def recv_msg(self) -> tuple[ControlOpcode, int, int, bytes]:
        magic, op_raw, flags, payload_len, seq = UDS_HEADER_STRUCT.unpack(_recv_exact(self._sock, UDS_HEADER_BYTES))
        if magic != UDS_MAGIC:
            raise ValueError(f"bad UDS_MAGIC: {magic:#x}")
        if payload_len > MAX_MSG_BYTES:
            raise ValueError("incoming UDS message exceeds MAX_MSG_BYTES")
        payload = _recv_exact(self._sock, payload_len) if payload_len else b""
        return ControlOpcode(op_raw), flags, seq, payload

    def doorbell(self, epoch: int, table_id: int = 0, active_rows: int = 0, seq: int = 0) -> None:
        self.send_msg(ControlOpcode.DOORBELL, DOORBELL_STRUCT.pack(epoch, table_id, active_rows), seq=seq)

    def wait_doorbell(self) -> tuple[int, int, int, int]:
        op, _flags, seq, payload = self.recv_msg()
        if op != ControlOpcode.DOORBELL:
            raise ValueError(f"expected DOORBELL, got {op}")
        epoch, table_id, active_rows = DOORBELL_STRUCT.unpack(payload)
        return epoch, table_id, active_rows, seq

    def wait_ack(self) -> tuple[int, int, int, int]:
        op, _flags, seq, payload = self.recv_msg()
        if op != ControlOpcode.ACK:
            raise ValueError(f"expected ACK, got {op}")
        epoch, status, dropped = DOORBELL_STRUCT.unpack(payload)
        return epoch, status, dropped, seq

    def set_params(self, params: list[tuple[int, float]], seq: int = 0) -> None:
        buf = bytearray(len(params) * PARAM_STRUCT.size)
        for i, (pid, val) in enumerate(params):
            PARAM_STRUCT.pack_into(buf, i * PARAM_STRUCT.size, pid, val)
        self.send_msg(ControlOpcode.SET_PARAM, bytes(buf), seq=seq)

    def step(self, frame_time_s: float, steps: int = 1, flags: int = 0, seq: int = 0) -> None:
        self.send_msg(ControlOpcode.STEP_REQUEST, STEP_STRUCT.pack(frame_time_s, steps, flags), seq=seq)

    def ping(self, seq: int = 1) -> int:
        self.send_msg(ControlOpcode.PING, seq=seq)
        op, _flags, reply_seq, _payload = self.recv_msg()
        if op != ControlOpcode.PONG:
            raise ValueError(f"expected PONG, got {op}")
        return reply_seq

    def shutdown(self, seq: int = 0) -> None:
        self.send_msg(ControlOpcode.SHUTDOWN, seq=seq)


def _self_test() -> None:
    assert HEADER_STRUCT.size == 256
    assert UDS_HEADER_STRUCT.size == 16
    assert pack_state(17, 2, 1) == ((17 << 4) | (2 << 2) | 1)
    assert unpack_state(pack_state(17, 2, 1)) == (17, 2, 1)

    with tempfile.TemporaryDirectory(prefix="loft_ipc_py_") as tmp:
        shm_path = os.path.join(tmp, "l2m.shm")
        with ShmMailbox.create_file(shm_path, L2M_SLOTS, 256, elem_format=ElemFormatTag.RGB8, width=8, height=8, channels=4) as prod:
            with ShmMailbox.open_file(shm_path) as cons:
                meta = MailboxMeta(
                    source_epoch=1,
                    frame_time_s=2.25,
                    sim_tick=120,
                    ttl_ms=500,
                    flags=FLAG_CAM_CUT | FLAG_RGB8,
                    view_proj=tuple(float(i) for i in range(16)),
                    inv_view_proj=tuple(-float(i) for i in range(16)),
                    width=8,
                    height=8,
                    channels=4,
                    elem_format=int(ElemFormatTag.RGB8),
                    table_id=3,
                    active_rows=8,
                )
                assert prod.publish_latest(b"\x11" * 256, meta) == 1
                assert prod.publish_latest(b"\x22" * 256, meta) == 2
                assert prod.publish_latest(b"\x33" * 256, meta) == 3
                assert prod.dropped() == 2

                pinned = cons.try_pin_latest(0)
                assert pinned is not None
                slot, epoch, got_meta, view = pinned
                assert epoch == 3 and got_meta.sim_tick == 120 and bytes(view) == b"\x33" * 256
                assert got_meta.view_proj[5] == 5.0 and got_meta.inv_view_proj[5] == -5.0
                # Publishing while pinned must never overwrite the pinned slot.
                for i in range(10):
                    assert prod.publish_latest(bytes([i]) * 256, meta) == 4 + i
                assert bytes(view) == b"\x33" * 256
                try:
                    cons.try_pin_latest(0)
                    raise AssertionError("expected RuntimeError on double pin")
                except RuntimeError:
                    pass
                view.release()
                cons.unpin(slot)

        m2l_path = os.path.join(tmp, "m2l.shm")
        with ShmMailbox.create_file(m2l_path, M2L_SLOTS, 64) as prod:
            with ShmMailbox.open_file(m2l_path) as cons:
                m = MailboxMeta(sim_tick=1)
                assert prod.publish_latest(b"A" * 64, m) == 1
                p = cons.try_pin_latest(0)
                assert p is not None
                slot, ep, _gm, view = p
                assert ep == 1 and prod.publish_latest(b"B" * 64, m) == 2
                assert prod.publish_latest(b"C" * 64, m) is None  # both slots occupied
                view.release()
                cons.unpin(slot)

        sock_path = os.path.join(tmp, "ctrl.sock")
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(sock_path)
        srv.listen(1)

        def serve() -> None:
            conn, _ = srv.accept()
            with conn:
                c = ControlClient(conn)
                op, _flags, seq, _ = c.recv_msg()
                assert op == ControlOpcode.PING
                c.send_msg(ControlOpcode.PONG, seq=seq)
                epoch, tid, rows, seq = c.wait_doorbell()
                assert (epoch, tid, rows) == (9, 4, 16)
                c.send_msg(ControlOpcode.ACK, DOORBELL_STRUCT.pack(epoch, 0, 2), seq=seq)
                op, _flags, _seq, _ = c.recv_msg()
                assert op == ControlOpcode.SHUTDOWN

        t = threading.Thread(target=serve, daemon=True)
        t.start()
        try:
            with ControlClient.connect(sock_path) as cli:
                assert cli.ping(7) == 7
                cli.doorbell(9, table_id=4, active_rows=16, seq=8)
                assert cli.wait_ack() == (9, 0, 2, 8)
                cli.shutdown(9)
        finally:
            t.join(timeout=5)
            srv.close()

    print("loft_ipc.py self-test OK (numpy available:" + str(_np is not None) + ")")


def main() -> None:
    parser = argparse.ArgumentParser(description="Loft IPC zero-copy SHM + UDS client")
    parser.add_argument("--self-test", action="store_true", help="Run round-trip mailbox and UDS self-test")
    args = parser.parse_args()
    if args.self_test:
        _self_test()
    else:
        parser.print_help()


if __name__ == "__main__":
    main()
