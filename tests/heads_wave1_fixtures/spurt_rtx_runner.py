#!/usr/bin/env python3
"""Run the head fixtures on a temporary Vast.ai RTX instance.

The rental, budget, SSH and teardown paths come from the scoped runner
in 55c33dd1. Keep them here so a checkout and its offline regressions use
the same implementation even when out/ contains an older script.
Generate the tables and manifest first with generate_wave1_manifest.py.
Use --json spurt --manifest PATH --max-usd CAP --dry-run to inspect the
remote commands without a device or network access. Live checks use Pillow.
"""
from __future__ import annotations

import argparse
import atexit
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shlex
import signal
import subprocess
import sys
import time
from typing import Any, Iterator, Mapping, Sequence
import urllib.error
import urllib.request

# ---------------------------------------------------------------------------
# Constants & Defaults
# ---------------------------------------------------------------------------

SCHEMA_VERSION = "loft.spurt_rtx_runner.v1"
VAST_API_BASE = "https://console.vast.ai/api/v0"
DEFAULT_API_KEY_FILE = Path("~/.config/vastai/vast_api_key")
DEFAULT_EXPEDITION_REL = Path("out/expedition_8h_heads")
DEFAULT_SPURTS_REL = DEFAULT_EXPEDITION_REL / "spurts"
DEFAULT_LEDGER_REL = DEFAULT_EXPEDITION_REL / "spurt_ledger.jsonl"
DEFAULT_ACTIVE_REGISTRY_REL = DEFAULT_EXPEDITION_REL / ".active_spurt_instances.json"
SPURT_PREFIX = "loft-heads-spurt-"

DEFAULT_GPU_FILTER = "RTX 4080S|RTX 4090"
DEFAULT_MAX_DPH = 0.25
DEFAULT_MIN_VRAM_GB = 16.0
DEFAULT_MIN_DISK_GB = 40.0
DEFAULT_DISK_REQUEST_GB = 45
DEFAULT_MIN_RELIABILITY = 0.99
DEFAULT_MIN_INET_DOWN_MBPS = 100.0
DEFAULT_MAX_MINUTES = 45
DEFAULT_IMAGE = "vastai/base-image:cuda-12.8.1-cudnn-devel-ubuntu24.04-py312"
DEFAULT_REMOTE_LOFT_DIR = "/root/loft"
DEFAULT_REMOTE_SPURT_ROOT = "/root/loft_spurt"

NVIDIA_EGL_ICD_PATH = "/etc/vulkan/icd.d/nvidia_egl_icd.json"
NVIDIA_EGL_ICD_JSON = {
    "file_format_version": "1.0.0",
    "ICD": {
        "library_path": "libEGL_nvidia.so.0",
        "api_version": "1.4.0",
    },
}
APT_VULKAN_PKGS = (
    "libx11-6",
    "libxext6",
    "libxcb1",
    "libgl1",
    "libvulkan1",
    "vulkan-tools",
    "pkg-config",
    "build-essential",
    "curl",
    "rsync",
    "ripgrep",
    "webp",
    "ca-certificates",
)

NON_ACTIVE_VAST_STATES = frozenset(
    # Stopped and offline rentals can still incur storage charges.
    {"destroyed", "terminated", "deleted"}
)
SOFTWARE_ADAPTER_RE = re.compile(
    r"(llvmpipe|lavapipe|swiftshader|software|\bcpu\b|mesa\s+offscreen)", re.IGNORECASE
)
SAFE_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$")

EXIT_OK = 0
EXIT_ERROR = 1
EXIT_USAGE = 2
EXIT_DEVICE_ERROR = 6
EXIT_BUDGET_EXCEEDED = 7
EXIT_TEARDOWN_FAILED = 99


class SpurtBudgetError(RuntimeError):
    """Raised when estimated or live spurt spend exceeds `--max-usd`."""


class HardwareGuardError(RuntimeError):
    """Raised when NVIDIA Vulkan 1.4 ICD fails or adapter is software/llvmpipe."""


class SpurtAbortSignal(KeyboardInterrupt):
    """Raised on SIGTERM/SIGHUP so `try ... finally` teardown runs deterministically."""


# ---------------------------------------------------------------------------
# Pure-Stdlib Path, Hashing, Locking & Ledger Utilities
# ---------------------------------------------------------------------------


def infer_repo_root(start: Path | None = None) -> Path:
    cur = (start or Path(__file__).resolve()).resolve()
    if cur.is_file():
        cur = cur.parent
    for cand in (cur, *cur.parents):
        if (cand / "crates").is_dir() and (cand / "stdlib").is_dir():
            return cand
    raise FileNotFoundError("cannot locate the Loft workspace")


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sanitize_tag(raw: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9_.-]+", "_", raw.strip()).strip("._-")
    if not cleaned:
        raise ValueError(f"Invalid tag: {raw!r}")
    return cleaned[:80]


def atomic_write_text(path: Path, text: str, *, mode: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}.tmp.{os.getpid()}.{time.time_ns()}"
    try:
        with open(tmp, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        if tmp.exists():
            try:
                tmp.unlink()
            except OSError:
                pass


def atomic_write_json(path: Path, payload: Any, *, mode: int | None = None) -> None:
    atomic_write_text(path, json.dumps(payload, indent=2, sort_keys=False) + "\n", mode=mode)


def read_json_safe(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None


@contextmanager
def file_lock(lock_path: Path, *, shared: bool = False) -> Iterator[None]:
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    mode = "r" if shared and lock_path.exists() else "a+"
    with open(lock_path, mode, encoding="utf-8") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_SH if shared else fcntl.LOCK_EX)
        try:
            yield
        finally:
            try:
                fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
            except OSError:
                pass


def append_ledger(ledger_path: Path, event: str, payload: Mapping[str, Any]) -> dict[str, Any]:
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    rec = {
        "schema": SCHEMA_VERSION,
        "event": event,
        "timestamp_utc": utc_now_iso(),
        **dict(payload),
    }
    line = json.dumps(rec, sort_keys=True, separators=(",", ":")) + "\n"
    with ledger_path.open("a+", encoding="utf-8") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
        try:
            fh.seek(0, os.SEEK_END)
            fh.write(line)
            fh.flush()
            os.fsync(fh.fileno())
        finally:
            fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
    return rec


def read_ledger(ledger_path: Path, limit: int = 25) -> list[dict[str, Any]]:
    if not ledger_path.is_file():
        return []
    rows: list[dict[str, Any]] = []
    with ledger_path.open("r", encoding="utf-8") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_SH)
        try:
            for raw in fh:
                s = raw.strip()
                if not s:
                    continue
                try:
                    obj = json.loads(s)
                except json.JSONDecodeError:
                    continue
                if isinstance(obj, dict):
                    rows.append(obj)
        finally:
            fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
    return rows[-limit:] if limit > 0 else rows


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def compute_tree_sha256(root: Path, rel_paths: Sequence[str]) -> tuple[str, int]:
    """Deterministic SHA-256 across files/dirs (used to skip Rust rebuild when unchanged)."""
    h = hashlib.sha256()
    files: list[tuple[str, Path]] = []
    root_res = root.resolve()
    for rel in rel_paths:
        p = (root_res / rel).resolve()
        if not p.exists():
            continue
        if p.is_file():
            files.append((p.relative_to(root_res).as_posix(), p))
            continue
        for fp in sorted(p.rglob("*")):
            if not fp.is_file() or fp.is_symlink():
                continue
            rp = fp.relative_to(root_res).as_posix()
            if (
                "/__pycache__/" in rp
                or rp.endswith(".pyc")
                or "/.DS_Store" in rp
                or "/target/" in rp
                or "/.git/" in rp
            ):
                continue
            files.append((rp, fp))
    files.sort(key=lambda item: item[0])
    seen: set[str] = set()
    count = 0
    for rp, fp in files:
        if rp in seen:
            continue
        seen.add(rp)
        h.update(rp.encode("utf-8"))
        h.update(b"\x00")
        h.update(sha256_file(fp).encode("ascii"))
        h.update(b"\n")
        count += 1
    return h.hexdigest(), count


def percentile_nearest_rank(values: Sequence[float], q: float) -> float | None:
    if not values:
        return None
    ordered = sorted(float(v) for v in values)
    idx = max(0, min(len(ordered) - 1, int(round(q * (len(ordered) - 1)))))
    return round(ordered[idx], 3)


def is_software_adapter(adapter: str | None) -> bool:
    if not adapter or not str(adapter).strip():
        return True
    return bool(SOFTWARE_ADAPTER_RE.search(str(adapter)))


def parse_rust_toolchain_channel(repo_root: Path) -> str:
    tc_path = repo_root / "rust-toolchain.toml"
    if tc_path.is_file():
        m = re.search(r'^\s*channel\s*=\s*"([^"]+)"', tc_path.read_text(encoding="utf-8"), re.M)
        if m:
            return m.group(1).strip()
    raise ValueError(f"missing pinned Rust channel in {tc_path}")


def discover_cargo_workspace_sync_paths(repo_root: Path) -> list[str]:
    """Return minimal Cargo workspace paths needed to build `loft-cli` (avoids 300MB non-Rust tools)."""
    paths: list[str] = []
    for f in ("Cargo.toml", "Cargo.lock", "rust-toolchain.toml"):
        if (repo_root / f).is_file():
            paths.append(f)
    cargo_toml = repo_root / "Cargo.toml"
    members: list[str] = []
    if cargo_toml.is_file():
        text = cargo_toml.read_text(encoding="utf-8", errors="replace")
        m = re.search(r"members\s*=\s*\[([^\]]+)\]", text, re.S)
        if m:
            members = re.findall(r'"([^"]+)"', m.group(1))
    # Cargo embeds standard library sources. Only this portrait scene is needed at runtime.
    for top in ("crates", "extras", "stdlib", "scenes/head_hero_v2", "docs/spec_cards", "docs/context.md"):
        if (repo_root / top).exists():
            paths.append(top)
    for mem in members:
        if mem.startswith(("crates/", "extras/")):
            continue
        if (repo_root / mem).exists() and mem not in paths:
            paths.append(mem)
    return paths


# ---------------------------------------------------------------------------
# Active Instance Local Registry (crash-resilient record, zero secrets)
# ---------------------------------------------------------------------------


def _registry_lock(reg_path: Path) -> Path:
    return reg_path.parent / ".active_spurt_instances.lock"


def load_active_registry(reg_path: Path) -> dict[str, dict[str, Any]]:
    data = read_json_safe(reg_path)
    return data if isinstance(data, dict) else {}


def record_active_instance(reg_path: Path, instance_id: int, meta: Mapping[str, Any]) -> None:
    with file_lock(_registry_lock(reg_path)):
        reg = load_active_registry(reg_path)
        reg[str(int(instance_id))] = {
            "instance_id": int(instance_id),
            "recorded_utc": utc_now_iso(),
            **dict(meta),
        }
        atomic_write_json(reg_path, reg, mode=0o600)


def remove_active_instance(reg_path: Path, instance_id: int) -> None:
    with file_lock(_registry_lock(reg_path)):
        reg = load_active_registry(reg_path)
        if str(int(instance_id)) in reg:
            del reg[str(int(instance_id))]
            atomic_write_json(reg_path, reg, mode=0o600)


# ---------------------------------------------------------------------------
# Pure-Stdlib Vast.ai REST API v0 Client (Zero Secret Leakage)
# ---------------------------------------------------------------------------


def load_vast_api_key(api_key_file: Path | None = None) -> str:
    env_key = os.environ.get("VAST_API_KEY", "").strip()
    if env_key:
        return env_key
    for cand in (api_key_file or DEFAULT_API_KEY_FILE, Path("~/.vast_api_key")):
        p = cand.expanduser()
        if p.is_file():
            key = p.read_text(encoding="utf-8").strip()
            if key:
                return key
    raise RuntimeError(
        "Vast.ai API key not found. Set VAST_API_KEY or create ~/.config/vastai/vast_api_key."
    )


def build_vast_offer_query(
    *,
    max_dph: float = DEFAULT_MAX_DPH,
    min_vram_gb: float = DEFAULT_MIN_VRAM_GB,
    min_disk_gb: float = DEFAULT_MIN_DISK_GB,
    min_reliability: float = DEFAULT_MIN_RELIABILITY,
    min_inet_down_mbps: float = DEFAULT_MIN_INET_DOWN_MBPS,
    verified_only: bool = True,
    limit: int = 64,
) -> dict[str, Any]:
    """Build Vast.ai `POST /bundles/` query payload.

    Note: 16 GB NVIDIA cards report `gpu_ram` around 16376 MiB (15.992 GiB), so we use
    `int(min_vram_gb * 990)` MiB on the server query and exact tolerance client-side.
    """
    q: dict[str, Any] = {
        "rentable": {"eq": True},
        "rented": {"eq": False},
        "num_gpus": {"eq": 1},
        "dph_total": {"lte": float(max_dph)},
        "disk_space": {"gte": float(min_disk_gb)},
        "gpu_ram": {"gte": int(min_vram_gb * 990)},
        "reliability2": {"gte": float(min_reliability)},
        "inet_down": {"gte": float(min_inet_down_mbps)},
        "order": [["dph_total", "asc"]],
        "type": "on-demand",
        "limit": int(limit),
    }
    if verified_only:
        q["verified"] = {"eq": True}
    return q


def filter_and_rank_offers(
    offers: Sequence[Mapping[str, Any]],
    *,
    gpu_filter: str = DEFAULT_GPU_FILTER,
    max_dph: float = DEFAULT_MAX_DPH,
    min_vram_gb: float = DEFAULT_MIN_VRAM_GB,
    min_disk_gb: float = DEFAULT_MIN_DISK_GB,
    min_reliability: float = DEFAULT_MIN_RELIABILITY,
    min_inet_down_mbps: float = DEFAULT_MIN_INET_DOWN_MBPS,
    verified_only: bool = True,
) -> list[dict[str, Any]]:
    """Client-side defense-in-depth offer filtering & cheapest-first ranking."""
    pat = re.compile(gpu_filter, re.IGNORECASE)
    min_vram_mib = min_vram_gb * 990.0  # RTX 4080S = 16376 MiB (15.992 GiB) -> passes 16 GB check
    matched: list[dict[str, Any]] = []
    for raw in offers:
        if not isinstance(raw, Mapping):
            continue
        gpu_name = str(raw.get("gpu_name") or "").strip()
        if "RTX" not in gpu_name or not pat.search(gpu_name):
            continue
        if verified_only:
            ver = str(raw.get("verification") or "").strip().lower()
            vericode = raw.get("vericode")
            if ver not in ("verified", "true") and vericode != 1 and raw.get("verified") is not True:
                continue
        if raw.get("rentable") is False or raw.get("rented") is True:
            continue
        num_gpus = int(raw.get("num_gpus") or 0)
        if num_gpus != 1:
            continue
        dph = float(raw.get("dph_total") or raw.get("dph_base") or 999.0)
        if dph <= 0.0 or dph > max_dph:
            continue
        vram_mib = float(raw.get("gpu_total_ram") or raw.get("gpu_ram") or 0.0)
        if vram_mib < min_vram_mib:
            continue
        disk_gb = float(raw.get("disk_space") or 0.0)
        if disk_gb < min_disk_gb:
            continue
        rel = float(raw.get("reliability2") or raw.get("reliability") or 0.0)
        if rel < min_reliability:
            continue
        inet_down = float(raw.get("inet_down") or 0.0)
        if inet_down < min_inet_down_mbps:
            continue
        matched.append(dict(raw))

    matched.sort(
        key=lambda o: (
            1 if any(c in str(o.get("geolocation") or "") for c in (", CN", ", RU", "China")) else 0,
            float(o.get("dph_total") or o.get("dph_base") or 999.0),
            -float(o.get("reliability2") or o.get("reliability") or 0.0),
            -float(o.get("gpu_total_ram") or o.get("gpu_ram") or 0.0),
        )
    )
    return matched


def is_vast_instance_active(inst: Mapping[str, Any]) -> bool:
    states = {str(inst.get(key) or "").strip().lower()
              for key in ("actual_status", "cur_state", "intended_status")} - {""}
    # Missing status is not evidence of destruction.
    return not states or not states.issubset(NON_ACTIVE_VAST_STATES)


def estimate_instance_accrued_usd(
    inst: Mapping[str, Any], *, now_epoch: float | None = None
) -> tuple[float, float]:
    now = time.time() if now_epoch is None else float(now_epoch)
    dph = float(inst.get("dph_total") or inst.get("dph") or inst.get("dph_base") or 0.0)
    start_raw = inst.get("start_date")
    if start_raw is None:
        return 0.0, 0.0
    try:
        start_ts = float(start_raw)
    except (TypeError, ValueError):
        return 0.0, 0.0
    uptime_h = max(0.0, now - start_ts) / 3600.0
    return round(uptime_h, 4), round(uptime_h * dph, 5)


def extract_ssh_endpoint(inst: Mapping[str, Any]) -> tuple[str, int] | None:
    ssh_host = str(inst.get("ssh_host") or "").strip()
    ssh_port = inst.get("ssh_port")
    if ssh_host and ssh_port:
        try:
            port_i = int(ssh_port)
            if port_i > 0:
                return ssh_host, port_i
        except (TypeError, ValueError):
            pass
    pub_ip = str(inst.get("public_ipaddr") or "").strip()
    ports = inst.get("ports")
    if pub_ip and isinstance(ports, Mapping):
        tcp22 = ports.get("22/tcp")
        if isinstance(tcp22, list) and tcp22 and isinstance(tcp22[0], Mapping):
            hp = tcp22[0].get("HostPort")
            if hp:
                try:
                    return pub_ip, int(hp)
                except (TypeError, ValueError):
                    pass
    return None


class VastApiClient:
    """Minimal stdlib-only Vast.ai REST API v0 client (never prints/logs API key)."""

    def __init__(self, api_key: str, *, base_url: str = VAST_API_BASE, timeout_s: int = 25) -> None:
        self._api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.timeout_s = int(timeout_s)

    def _request(self, method: str, path: str, body: Mapping[str, Any] | None = None) -> Any:
        url = f"{self.base_url}/{path.lstrip('/')}"
        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Accept": "application/json",
            "User-Agent": "loft-spurt-rtx-runner/1.0",
        }
        data: bytes | None = None
        if body is not None:
            data = json.dumps(dict(body)).encode("utf-8")
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method.upper())
        try:
            with urllib.request.urlopen(req, timeout=self.timeout_s) as resp:
                raw = resp.read().decode("utf-8", errors="replace").strip()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as exc:
            err_body = ""
            try:
                err_body = exc.read().decode("utf-8", errors="replace")[:500]
            except Exception:
                pass
            if self._api_key and self._api_key in err_body:
                err_body = err_body.replace(self._api_key, "[REDACTED]")
            raise RuntimeError(f"Vast API {method} {path} HTTP {exc.code}: {err_body}") from None
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            msg = str(exc)
            if self._api_key and self._api_key in msg:
                msg = msg.replace(self._api_key, "[REDACTED]")
            raise RuntimeError(f"Vast API {method} {path} transport error: {msg}") from None

    def search_offers(
        self,
        *,
        gpu_filter: str = DEFAULT_GPU_FILTER,
        max_dph: float = DEFAULT_MAX_DPH,
        min_vram_gb: float = DEFAULT_MIN_VRAM_GB,
        min_disk_gb: float = DEFAULT_MIN_DISK_GB,
        min_reliability: float = DEFAULT_MIN_RELIABILITY,
        min_inet_down_mbps: float = DEFAULT_MIN_INET_DOWN_MBPS,
        verified_only: bool = True,
    ) -> list[dict[str, Any]]:
        query = build_vast_offer_query(
            max_dph=max_dph,
            min_vram_gb=min_vram_gb,
            min_disk_gb=min_disk_gb,
            min_reliability=min_reliability,
            min_inet_down_mbps=min_inet_down_mbps,
            verified_only=verified_only,
        )
        resp = self._request("POST", "/bundles/", query)
        raw_offers = resp.get("offers", []) if isinstance(resp, dict) else (resp if isinstance(resp, list) else [])
        return filter_and_rank_offers(
            raw_offers,
            gpu_filter=gpu_filter,
            max_dph=max_dph,
            min_vram_gb=min_vram_gb,
            min_disk_gb=min_disk_gb,
            min_reliability=min_reliability,
            min_inet_down_mbps=min_inet_down_mbps,
            verified_only=verified_only,
        )

    def create_instance(
        self,
        offer_id: int,
        *,
        image: str = DEFAULT_IMAGE,
        disk_gb: int = DEFAULT_DISK_REQUEST_GB,
        label: str = "",
    ) -> dict[str, Any]:
        payload: dict[str, Any] = {
            "client_id": "me",
            "image": image,
            "disk": int(disk_gb),
            "runtype": "ssh",
            "env": {"NVIDIA_DRIVER_CAPABILITIES": "all"},
        }
        if label:
            payload["label"] = label
        resp = self._request("PUT", f"/asks/{int(offer_id)}/", payload)
        if not isinstance(resp, dict) or not resp.get("new_contract"):
            raise RuntimeError(f"Vast API create_instance unexpected response: {resp}")
        return resp

    def list_instances(self) -> list[dict[str, Any]]:
        resp = self._request("GET", "/instances/")
        # A failed listing is never evidence of zero spend, even if it
        # contains a partial set of rows or an empty instances field.
        if isinstance(resp, dict) and (resp.get("error") or resp.get("success") is False):
            raise RuntimeError("provider rejected the instance listing")
        rows = resp.get("instances") if isinstance(resp, dict) else resp
        if not isinstance(rows, list) or any(
            not isinstance(r, dict) or not re.fullmatch(r"[1-9][0-9]*", str(r.get("id"))) for r in rows
        ):
            raise RuntimeError("cannot verify teardown from an invalid instance listing")
        return rows

    def get_instance(self, instance_id: int) -> dict[str, Any] | None:
        resp = self._request("GET", f"/instances/{int(instance_id)}/")
        if isinstance(resp, dict):
            if isinstance(resp.get("instances"), dict):
                return resp["instances"]
            if "id" in resp:
                return resp
        for inst in self.list_instances():
            if int(inst.get("id") or -1) == int(instance_id):
                return inst
        return None

    def destroy_instance(self, instance_id: int) -> dict[str, Any]:
        resp = self._request("DELETE", f"/instances/{int(instance_id)}/")
        return resp if isinstance(resp, dict) else {"raw": resp}


# ---------------------------------------------------------------------------
# Scoped teardown and verification
# ---------------------------------------------------------------------------


def destroy_instance_and_verify_zero(
    client: VastApiClient,
    *,
    instance_ids: Sequence[int] | None = None,
    destroy_all_active: bool = False,
    label_prefix: str = SPURT_PREFIX,
    ledger_path: Path | None = None,
    registry_path: Path | None = None,
    ssh_session: SshSession | None = None,
    reason: str = "spurt_complete",
    max_destroy_attempts: int = 5,
    verify_polls: int = 8,
    verify_interval_s: float = 3.0,
) -> dict[str, Any]:
    """Destroy Vast.ai instance(s) with retries and verify 0 active instances (`$0.00/hr`)."""
    if not label_prefix.startswith(SPURT_PREFIX):
        raise ValueError("invalid heads teardown scope")
    if verify_polls < 1 or max_destroy_attempts < 1:
        raise ValueError("teardown requires a delete attempt and a fresh listing")
    if ssh_session is not None:
        try:
            ssh_session.close()
        except Exception:
            pass

    def _matches_scope(inst: dict[str, Any]) -> bool:
        return str(inst.get("label") or "").startswith(label_prefix)

    target_set: set[int] = set(int(i) for i in (instance_ids or ()) if i is not None and int(i) > 0)
    before_by_id: dict[int, dict[str, Any]] = {}
    try:
        before_list = client.list_instances()
        for inst in before_list:
            iid = int(inst.get("id") or 0)
            if iid > 0:
                before_by_id[iid] = inst
                if destroy_all_active and is_vast_instance_active(inst) and _matches_scope(inst):
                    target_set.add(iid)
    except Exception as exc:
        print(f"[teardown] warning: initial list_instances failed: {exc}", file=sys.stderr)

    destroyed_ids: list[int] = []
    errors: list[str] = []

    for iid in sorted(target_set):
        ok = False
        last_err = ""
        for attempt in range(1, max_destroy_attempts + 1):
            try:
                client.destroy_instance(iid)
                ok = True
                print(
                    f"[teardown] DELETE /instances/{iid}/ succeeded (attempt {attempt}, reason={reason})",
                    file=sys.stderr,
                )
                break
            except Exception as exc:
                last_err = str(exc)
                # 404/already gone is fine — verify via list_instances below
                if "HTTP 404" in last_err:
                    ok = True
                    break
                print(
                    f"[teardown] attempt {attempt}/{max_destroy_attempts} failed for {iid}: {last_err}",
                    file=sys.stderr,
                )
                time.sleep(min(12.0, 2.0 * attempt))
        if ok:
            destroyed_ids.append(iid)
            if ledger_path is not None:
                inst = before_by_id.get(iid, {})
                up_h, accrued = estimate_instance_accrued_usd(inst)
                append_ledger(
                    ledger_path,
                    "teardown",
                    {
                        "instance_id": iid,
                        "gpu": inst.get("gpu_name"),
                        "uptime_hours": up_h,
                        "estimated_usd": accrued,
                        "reason": reason,
                    },
                )
        else:
            errors.append(f"instance {iid}: {last_err}")

    # Verify 0 active instances remain ($0.00/hr)
    remaining_active: list[dict[str, Any]] = []
    remaining_burn_dph = 0.0
    for poll in range(1, verify_polls + 1):
        try:
            after = client.list_instances()
        except Exception as exc:
            errors.append(f"verify poll {poll}: {exc}")
            time.sleep(verify_interval_s)
            continue
        # Always include the known rental even when a provider temporarily
        # omits its label. Never retry a delete outside this scope.
        remaining_active = [
            i for i in after if is_vast_instance_active(i)
            and (_matches_scope(i) or int(i.get("id") or -1) in target_set)
        ]
        remaining_burn_dph = sum(
            float(i.get("dph_total") or i.get("dph_base") or 0.0) for i in remaining_active
        )
        if not remaining_active:
            break
        # Retry destroy on any straggler we own
        for rem in remaining_active:
            rid = int(rem.get("id") or 0)
            if rid > 0 and (rid in target_set or destroy_all_active):
                # A late rental can lose its label again on the next poll.
                target_set.add(rid)
                try:
                    client.destroy_instance(rid)
                    if rid not in destroyed_ids:
                        destroyed_ids.append(rid)
                except Exception as exc:
                    print(f"[teardown] retry for {rid} failed: {exc}", file=sys.stderr)
        print(
            f"[teardown] verify poll {poll}/{verify_polls}: {len(remaining_active)} active "
            f"(${remaining_burn_dph:.4f}/hr); waiting {verify_interval_s:.0f}s...",
            file=sys.stderr,
        )
        time.sleep(verify_interval_s)

    verified_zero = (len(remaining_active) == 0) and (len(errors) == 0)
    rem_ids = [int(i.get("id") or 0) for i in remaining_active]
    if verified_zero:
        if registry_path is not None:
            for iid in destroyed_ids:
                remove_active_instance(registry_path, iid)
        print(
            f"[teardown] Verified zero active rentals in {label_prefix} (burn=$0.00/hr, destroyed={destroyed_ids})",
            file=sys.stderr,
        )
    else:
        print(
            f"FATAL [teardown]: ZERO-INSTANCE VERIFICATION FAILED! "
            f"remaining_active={rem_ids} burn=${remaining_burn_dph:.4f}/hr errors={errors}. "
            "Destroy immediately on https://console.vast.ai/instances/ !",
            file=sys.stderr,
        )

    return {
        "verified_zero": verified_zero,
        "active_count": len(remaining_active),
        "burn_usd_per_hr": round(remaining_burn_dph, 5),
        "destroyed_ids": destroyed_ids,
        "remaining_active_ids": rem_ids,
        "errors": errors,
        "label_prefix": label_prefix,
        "reason": reason,
    }


# ---------------------------------------------------------------------------
# OpenSSH ControlMaster + Rsync Transport
# ---------------------------------------------------------------------------


@dataclass
class SshSession:
    host: str
    port: int
    user: str = "root"
    ssh_key: str = ""
    connect_timeout_s: int = 12
    use_control_master: bool = True

    @property
    def destination(self) -> str:
        return f"{self.user}@{self.host}"

    def control_path(self) -> Path:
        # macOS reserves 104 bytes including the temporary mux suffix.
        # Never embed expedition HOME/TMPDIR or an unbounded host name.
        # Keep the pathname relative to the job checkout so a long
        # sandbox root cannot exhaust sun_path or require a /tmp grant.
        directory = Path(f".lsrt-{os.getuid()}")
        directory.mkdir(mode=0o700, exist_ok=True)
        if directory.is_symlink() or directory.stat().st_uid != os.getuid() or directory.stat().st_mode & 0o077:
            raise PermissionError(f"unsafe SSH socket directory: {directory}")
        key = hashlib.sha256(f"{self.destination}:{self.port}".encode()).hexdigest()[:20]
        return directory / key

    def base_ssh_args(self) -> list[str]:
        args = [
            "-p",
            str(self.port),
            "-o",
            "BatchMode=yes",
            "-o",
            "StrictHostKeyChecking=accept-new",
            "-o",
            f"UserKnownHostsFile={self.control_path()}.hosts",
            "-o",
            "LogLevel=ERROR",
            "-o",
            f"ConnectTimeout={self.connect_timeout_s}",
            "-o",
            "ServerAliveInterval=20",
            "-o",
            "ServerAliveCountMax=3",
        ]
        if self.ssh_key:
            kp = Path(self.ssh_key).expanduser()
            if kp.is_file():
                args = ["-i", str(kp), *args]
        if self.use_control_master:
            args.extend(
                [
                    "-o",
                    "ControlMaster=auto",
                    "-o",
                    f"ControlPath={self.control_path()}",
                    "-o",
                    "ControlPersist=120",
                ]
            )
        return args

    def run(self, remote_cmd: str, *, timeout_s: int = 900) -> subprocess.CompletedProcess[str]:
        cmd = ["ssh", *self.base_ssh_args(), self.destination, remote_cmd]
        return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout_s, check=False)

    def rsync_rsh(self) -> str:
        return "ssh " + " ".join(shlex.quote(a) for a in self.base_ssh_args())

    def wait_for_ready(self, *, timeout_s: int = 240, poll_s: float = 5.0) -> None:
        deadline = time.monotonic() + timeout_s
        last_err = ""
        while time.monotonic() < deadline:
            try:
                res = self.run("echo SSH_OK", timeout_s=20)
                if res.returncode == 0 and "SSH_OK" in res.stdout:
                    return
                last_err = (res.stderr or res.stdout or f"rc={res.returncode}").strip()
            except subprocess.SubprocessError as exc:
                last_err = str(exc)
            time.sleep(poll_s)
        raise RuntimeError(f"SSH {self.destination}:{self.port} never became ready: {last_err}")

    def rsync_push_relative(
        self, repo_root: Path, rel_paths: Sequence[str], remote_root: str, *, timeout_s: int = 600
    ) -> subprocess.CompletedProcess[str]:
        """Push exact repo-relative paths preserving directory hierarchy via `rsync -azR`."""
        valid = [rp.strip("/") for rp in rel_paths if (repo_root / rp).exists()]
        if not valid:
            return subprocess.CompletedProcess(args=["rsync"], returncode=0, stdout="", stderr="")
        self.run("set -e\ncommand -v rsync || (apt-get update -qq && apt-get install -y -qq rsync)\n"
                 f"mkdir -p {shlex.quote(remote_root)}", timeout_s=120).check_returncode()
        cmd = [
            "rsync",
            "-azR",
            "--exclude=.git/",
            "--exclude=target/",
            "--exclude=__pycache__/",
            "--exclude=*.pyc",
            "--exclude=.DS_Store",
            "--exclude=node_modules/",
            "--exclude=.venv/",
            "-e",
            self.rsync_rsh(),
            *valid,
            f"{self.destination}:{remote_root.rstrip('/')}/",
        ]
        return subprocess.run(
            cmd, cwd=str(repo_root), text=True, capture_output=True, timeout=timeout_s, check=False
        )

    def rsync_pull_dir(
        self, remote_dir: str, local_dir: Path, *, timeout_s: int = 300
    ) -> subprocess.CompletedProcess[str]:
        local_dir.mkdir(parents=True, exist_ok=True)
        cmd = [
            "rsync",
            "-az",
            "-e",
            self.rsync_rsh(),
            f"{self.destination}:{remote_dir.rstrip('/')}/",
            f"{str(local_dir).rstrip('/')}/",
        ]
        return subprocess.run(cmd, text=True, capture_output=True, timeout=timeout_s, check=False)

    def close(self) -> None:
        ctrl = self.control_path()
        if not ctrl.exists():
            return
        subprocess.run(
            ["ssh", "-S", str(ctrl), "-O", "exit", self.destination],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )


def render_plan(doc, loft_bin, out_dir):
    """Expand only the deterministic paired shots emitted by this fixture."""
    defaults = doc["defaults"]
    size = defaults["size"]
    scene = defaults["scene"]
    if (size != "1024x1024" or scene != "scenes/head_hero_v2/main.loft"
            or defaults["repeatability"] is not True or defaults["precision"] != "f32"
            or defaults["variant"] != "det-only" or defaults["samples"] != 1
            or defaults["time"] != 0 or defaults["warmup"] != 30 or defaults["frames"] != 60
            or defaults["timeout_s"] <= 0):
        raise ValueError("invalid portrait render or timing settings")
    count = {"heads_w1": 65, "heads_p1": 55, "heads_c1": 216}[doc["tag"]]
    if (len(doc["jobs"]) != count or len({job["id"] for job in doc["jobs"]}) != count
            or sum(job["also_profile"] is True for job in doc["jobs"]) != 20):
        raise ValueError("incomplete or duplicate portrait jobs")

    for job in doc["jobs"]:
        key = job["id"]
        if (not SAFE_ID_RE.fullmatch(key) or job["out"] != key+".png"
                or job["kind"] != "repeat_render"):
            raise ValueError(f"invalid repeat job {key}")
        common = ["--size", size, "--time", "0", "--variant", "det-only", "--precision", "f32"]
        for setting in job["set"]:
            common.extend(["--set", setting])
        expected = [job["out"], key+"_repeat.png"]
        commands = [shlex.join([loft_bin, "render", scene, "--out", f"{out_dir}/{name}",
                                "--samples", "1", "--aov", "beauty", *common])
                    for name in expected]
        if job["also_profile"]:
            expected.append(key+"_profile.json")
            commands.append(shlex.join([loft_bin, "profile", scene, "--warmup", "30", "--frames", "60",
                                        "--timestamps", "immediate", "--json", f"{out_dir}/{expected[-1]}",
                                        *common]))
        yield dict(job, scene=scene, size=size, repeatability=True, commands=commands,
                   expected_files=expected)


def summarize_profile_file(profile_path: Path) -> dict[str, Any]:
    data = read_json_safe(profile_path)
    if not isinstance(data, Mapping):
        return {"ok": False, "error": f"unreadable profile: {profile_path}"}
    adapter = str(data.get("adapter") or "")
    contended = data.get("contended") is not False
    frame_ms = [float(x) for x in (data.get("gpu_frame_ms") or []) if isinstance(x, (int, float))]
    return {
        "ok": True,
        "adapter": adapter,
        "is_software_adapter": is_software_adapter(adapter),
        "contended": contended,
        "frames": len(frame_ms),
        "gpu_frame_p50_ms": percentile_nearest_rank(frame_ms, 0.50),
        "gpu_frame_p95_ms": percentile_nearest_rank(frame_ms, 0.95),
        "control_p50_ms": data.get("control_p50_ms"),
        "shader_sha256": data.get("shader_sha256"),
    }


def inspect_job_outputs(directory, expected, remote_sums):
    from PIL import Image

    hashes = {name: sha256_file(directory / name) for name in expected if (directory / name).is_file()}
    missing = [name for name in expected if name not in hashes]
    mismatches = [name for name in hashes if hashes[name] != remote_sums.get(name)]
    pair = {}
    for i, name in enumerate(expected[:2], 1):
        if name in hashes:
            with Image.open(directory / name) as image:
                if image.size != (1024, 1024):
                    raise ValueError(f"unexpected dimensions for {name}")
                pair[f"run{i}_sha256"] = hashlib.sha256(image.convert("RGBA").tobytes()).hexdigest()
    profile = None
    if len(expected) == 3 and expected[2] in hashes:
        profile = summarize_profile_file(directory / expected[2])
        adapter = profile.get("adapter", "")
        if profile.get("is_software_adapter") or "Vulkan" not in adapter or "RTX" not in adapter:
            raise HardwareGuardError(f"expected an RTX Vulkan profile, got {adapter!r}")
    return dict(files_sha256=hashes, missing_files=missing, transfer_mismatches=mismatches,
                transfer_sha256_ok=not (missing or mismatches), repeat_hashes=pair,
                repeatability_ok=len(pair) == 2 and len(set(pair.values())) == 1, profile=profile)


# ---------------------------------------------------------------------------
# Remote Bootstrap (Headless Vulkan 1.4 Fix + Build/Reuse)
# ---------------------------------------------------------------------------


def build_remote_bootstrap_script(
    *,
    remote_loft_dir: str,
    rust_channel: str,
    build_profile: str,
    crates_sha: str,
    skip_build: bool,
) -> str:
    icd_json_str = json.dumps(NVIDIA_EGL_ICD_JSON, indent=2)
    pkgs = " ".join(APT_VULKAN_PKGS)
    bin_rel = "target/release/loft" if build_profile == "release" else "target/lab/loft"
    cargo_profile_flag = "--release" if build_profile == "release" else "--profile lab"

    return f"""set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "[remote-bootstrap] 1/4: Installing X11/GL/Vulkan runtime deps..."
apt-get update -qq
apt-get install -y -qq {pkgs} >/dev/null

echo "[remote-bootstrap] 2/4: Writing proven headless Vulkan 1.4 ICD ({NVIDIA_EGL_ICD_PATH})..."
mkdir -p /etc/vulkan/icd.d
cat > {shlex.quote(NVIDIA_EGL_ICD_PATH)} <<'EOF_ICD'
{icd_json_str}
EOF_ICD

export VK_ICD_FILENAMES={shlex.quote(NVIDIA_EGL_ICD_PATH)}
export WGPU_BACKEND=vulkan
export WGPU_POWER_PREF=high

echo "[remote-bootstrap] 3/4: Verifying NVIDIA GPU + hardware Vulkan 1.4..."
nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free --format=csv,noheader
VK_OUT="$(vulkaninfo --summary 2>&1 || true)"
if ! rg -qi 'deviceName.*RTX' <<<"$VK_OUT"; then
  # Fallback check if host provides standard nvidia_icd.json alongside libEGL
  for alt in /usr/share/vulkan/icd.d/nvidia_icd.json /etc/vulkan/icd.d/nvidia_icd.json; do
    if [ -f "$alt" ]; then
      export VK_ICD_FILENAMES="$alt"
      VK_OUT="$(vulkaninfo --summary 2>&1 || true)"
      if rg -qi 'deviceName.*RTX' <<<"$VK_OUT"; then break; fi
    fi
  done
fi
if rg -qi 'llvmpipe|lavapipe|swiftshader' <<<"$VK_OUT"; then
  echo "FATAL: software Vulkan adapter detected; refusing headless CPU fallback." >&2
  printf '%s\\n' "$VK_OUT" | head -n 40 >&2
  exit {EXIT_DEVICE_ERROR}
fi
if ! rg -qi 'deviceName.*RTX' <<<"$VK_OUT"; then
  echo "FATAL: no hardware RTX Vulkan device found via $VK_ICD_FILENAMES" >&2
  printf '%s\\n' "$VK_OUT" | head -n 40 >&2
  exit {EXIT_DEVICE_ERROR}
fi
printf 'VERIFIED_VK_ICD=%s\\n' "$VK_ICD_FILENAMES"
rg 'deviceName|apiVersion|driverInfo' <<<"$VK_OUT" | head -n 6 || true

echo "[remote-bootstrap] 4/4: Checking / building {remote_loft_dir}/{bin_rel}..."
cd {shlex.quote(remote_loft_dir)}
BIN_PATH="{remote_loft_dir}/{bin_rel}"
SHA_FILE="{remote_loft_dir}/.loft_build_sha"
WANT_SHA={shlex.quote(crates_sha)}
SKIP_BUILD={'1' if skip_build else '0'}

if [ -x "$BIN_PATH" ] && [ "$SKIP_BUILD" = "1" ]; then
  echo "[remote-bootstrap] REUSING warm binary (--no-build): $BIN_PATH"
elif [ -x "$BIN_PATH" ] && [ -f "$SHA_FILE" ] && [ "$(cat "$SHA_FILE")" = "$WANT_SHA" ]; then
  echo "[remote-bootstrap] REUSING warm binary: $BIN_PATH (sha=$WANT_SHA)"
else
  if [ ! -x "$HOME/.cargo/bin/rustup" ]; then
    curl -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain none
  fi
  export PATH="$HOME/.cargo/bin:$PATH"
  rustup toolchain install {shlex.quote(rust_channel)} --profile minimal
  export CARGO_BUILD_JOBS="$(nproc)"
  cargo build {cargo_profile_flag} -p loft-cli --bin loft
  printf '%s' "$WANT_SHA" > "$SHA_FILE"
fi
test -x "$BIN_PATH" || {{ echo "FATAL: built binary missing at $BIN_PATH" >&2; exit 1; }}
printf 'VERIFIED_LOFT_BIN=%s\\n' "$BIN_PATH"
"""


# ---------------------------------------------------------------------------
# Subcommand 1: `spurt` (Zero-Idle-Burn Vast.ai RTX Spurt)
# ---------------------------------------------------------------------------


def cmd_spurt(args: argparse.Namespace, repo_root: Path) -> int:
    if not all(math.isfinite(v) and v > 0 for v in (args.max_usd, args.max_dph, args.max_minutes)):
        raise ValueError("--max-usd, --max-dph and --max-minutes must be finite and positive")
    if not re.fullmatch(r"(/[\w.-]+)+", args.remote_loft_dir) or ".." in Path(args.remote_loft_dir).parts:
        raise ValueError("expected an absolute remote workspace path")
    path = args.manifest.resolve()
    contents = path.read_bytes()
    doc = json.loads(contents)
    tag = sanitize_tag(args.tag or doc["tag"])
    spurt_dir = (args.out_root or (repo_root / DEFAULT_SPURTS_REL)).resolve() / tag
    ledger_path = repo_root / DEFAULT_LEDGER_REL
    registry_path = repo_root / DEFAULT_ACTIVE_REGISTRY_REL
    workspace_paths = discover_cargo_workspace_sync_paths(repo_root)
    tables = DEFAULT_EXPEDITION_REL / "tables"
    if doc["table_dirs"] != [tables.as_posix()] or any(Path(td) != tables for td in args.table_dir):
        raise ValueError(f"expected the shared portrait tables under {tables}")
    all_sync_paths = [*workspace_paths, tables.as_posix()]
    rust_channel = parse_rust_toolchain_channel(repo_root)
    build_rel = "target/release/loft" if args.build_profile == "release" else "target/lab/loft"
    remote_loft_bin = f"{args.remote_loft_dir.rstrip('/')}/{build_rel}"
    remote_out_dir = f"{DEFAULT_REMOTE_SPURT_ROOT}/{tag}"
    planned_jobs = list(render_plan(doc, remote_loft_bin, remote_out_dir))
    if args.dry_run:
        if args.json:
            print(json.dumps(dict(schema=SCHEMA_VERSION, mode="spurt_dry_run", zero_cloud_calls=True,
                                  tag=tag, manifest=str(path), job_count=len(planned_jobs), jobs=planned_jobs,
                                  sync_paths=all_sync_paths, max_usd=args.max_usd, max_dph=args.max_dph,
                                  max_minutes=args.max_minutes), indent=2))
        else:
            print(f"{tag} {len(planned_jobs)} jobs, no API calls or GPU rental")
            for job in planned_jobs:
                print(*job["commands"], sep="\n")
        return EXIT_OK

    # Fail before requesting a rental if verification or its inputs are missing.
    from PIL import Image
    if ".png" not in Image.registered_extensions():
        raise RuntimeError("Pillow cannot decode the lossless repeatability inputs")
    for name in ("HeadGeom", "HeadTopo", "MacroAgeExprBuf", "SceneOpticalBuf", "GiOrder"):
        if sha256_file(repo_root / tables / (name+".bin")) != doc["geometry"]["tables"][name]["sha256"]:
            raise ValueError(f"table does not match manifest: {name}")

    # ---- LIVE SPURT EXECUTION (wrapped in unconditional try/finally teardown) ----
    client = VastApiClient(load_vast_api_key(args.api_key_file))
    # Never let stale frames satisfy an incomplete transfer.
    spurt_dir.mkdir(parents=True, exist_ok=False)
    log_path = spurt_dir / "spurt.log"

    rented_instance_id: int | None = None
    ssh: SshSession | None = None
    dph_total: float = args.max_dph
    gpu_name: str = "RTX"
    rent_start_mono = time.monotonic()
    teardown_report: dict[str, Any] | None = None
    job_results: list[dict[str, Any]] = []
    spurt_error: str = ""
    exit_code = EXIT_OK

    # Trap SIGTERM & SIGHUP into SpurtAbortSignal (subclass of KeyboardInterrupt) so `finally:` runs!
    def _on_signal(signum: int, _frame: Any) -> None:
        raise SpurtAbortSignal(f"Received signal {signum}; aborting spurt for immediate teardown")

    prev_sigterm = signal.signal(signal.SIGTERM, _on_signal)
    prev_sighup = signal.signal(signal.SIGHUP, _on_signal)

    # Extra atexit safety net in case something unexpected exits bypassing local scope
    atexit_done = {"ran": False}
    # A create timeout can leave a paid instance without returning its ID.
    # Scope the label search to this run in case two launches passed preflight together.
    run_prefix = f"{SPURT_PREFIX}{time.time_ns():x}-"
    attempted_create = False
    def _deadline(_signum, _frame):
        raise SpurtBudgetError("spurt budget deadline reached")
    prev_alarm = signal.signal(signal.SIGALRM, _deadline)
    def arm_budget(rate):
        if not math.isfinite(rate) or rate <= 0 or rate > args.max_dph:
            raise SpurtBudgetError("invalid or excessive hourly price")
        seconds = min(args.max_minutes*60., .92*args.max_usd*3600./args.max_dph)
        remaining = rent_start_mono+seconds-time.monotonic()
        if remaining <= 0:
            raise SpurtBudgetError("no remaining spurt budget")
        signal.setitimer(signal.ITIMER_REAL, remaining)

    def _atexit_safety() -> None:
        if not atexit_done["ran"] and (attempted_create or rented_instance_id is not None):
            try:
                destroy_instance_and_verify_zero(
                    client,
                    instance_ids=[rented_instance_id] if rented_instance_id is not None else [],
                    destroy_all_active=True, label_prefix=run_prefix,
                    ledger_path=ledger_path,
                    registry_path=registry_path,
                    ssh_session=ssh,
                    reason="atexit_failsafe",
                )
            except Exception:
                pass

    atexit.register(_atexit_safety)

    try:
        # No second rental while an earlier spurt is unresolved.
        live = [int(i["id"]) for i in client.list_instances() if is_vast_instance_active(i)
                and str(i.get("label") or "").startswith(SPURT_PREFIX)]
        if set(live) - {args.reuse_instance_id}:
            raise RuntimeError(f"outstanding heads rentals {live}, teardown required before retry")
        # 1. Provision or attach to existing active instance
        if args.reuse_instance_id is not None:
            inst = client.get_instance(args.reuse_instance_id)
            if not inst or not is_vast_instance_active(inst):
                raise RuntimeError(f"Requested --reuse-instance-id {args.reuse_instance_id} is not active")
            if not str(inst.get("label") or "").startswith(SPURT_PREFIX):
                raise ValueError("can only reuse a heads spurt instance")
            rented_instance_id = int(inst["id"])
            dph_total = float(inst.get("dph_total") or inst.get("dph_base") or args.max_dph)
            gpu_name = str(inst.get("gpu_name") or "")
            if "RTX" not in gpu_name:
                raise HardwareGuardError("reuse requires an RTX instance")
            print(f"[spurt] Reusing active Vast.ai instance {rented_instance_id} ({gpu_name}, ${dph_total:.4f}/hr)")
        else:
            print(
                f"[spurt] Searching Vast.ai for cheapest verified {args.gpu_filter!r} "
                f"(<= ${args.max_dph:.2f}/hr, >= {args.min_vram_gb:.0f}GB VRAM, >= {args.min_disk_gb:.0f}GB disk)..."
            )
            offers = client.search_offers(
                gpu_filter=args.gpu_filter,
                max_dph=args.max_dph,
                min_vram_gb=args.min_vram_gb,
                min_disk_gb=args.min_disk_gb,
                min_reliability=args.min_reliability,
                min_inet_down_mbps=args.min_inet_down,
                verified_only=not args.allow_unverified,
            )
            if not offers:
                raise RuntimeError(
                    f"No matching Vast.ai offer found for gpu_filter={args.gpu_filter!r} "
                    f"dph<=${args.max_dph:.2f}/hr vram>={args.min_vram_gb:.0f}GB disk>={args.min_disk_gb:.0f}GB"
                )
            # Pick up to 3 offers on distinct machines for automatic SSH failover.
            candidates: list[dict[str, Any]] = []
            seen_machines: set[Any] = set()
            for off in offers:
                mid = off.get("machine_id", off.get("id"))
                if mid in seen_machines:
                    continue
                seen_machines.add(mid)
                candidates.append(off)
                if len(candidates) >= 3:
                    break

            last_boot_err: Exception | None = None
            ep = None
            for attempt_idx, chosen in enumerate(candidates, start=1):
                offer_id = int(chosen["id"])
                dph_total = float(chosen.get("dph_total") or chosen.get("dph_base") or args.max_dph)
                gpu_name = str(chosen.get("gpu_name") or "RTX")
                vram_gb = round(float(chosen.get("gpu_total_ram") or chosen.get("gpu_ram") or 0.0) / 1024.0, 1)
                max_wall_s = int(min(args.max_minutes * 60, max(180.0, (args.max_usd / max(dph_total, 0.01)) * 3600.0)))
                deadline_epoch = int(time.time()) + max_wall_s
                label = f"{run_prefix}{tag}-exp-{deadline_epoch}"

                print(
                    f"[spurt] [try {attempt_idx}/{len(candidates)}] Selected offer={offer_id} gpu={gpu_name} ({vram_gb}GB) "
                    f"dph=${dph_total:.4f}/hr rel={float(chosen.get('reliability2') or chosen.get('reliability') or 0):.3f} "
                    f"loc={chosen.get('geolocation') or '?'}"
                )
                arm_budget(dph_total)
                attempted_create = True
                create_resp = client.create_instance(
                    offer_id,
                    image=args.image,
                    disk_gb=max(int(args.disk_gb), int(args.min_disk_gb)),
                    label=label,
                )
                rented_instance_id = int(create_resp["new_contract"])
                record_active_instance(
                    registry_path,
                    rented_instance_id,
                    {
                        "tag": tag,
                        "offer_id": offer_id,
                        "gpu_name": gpu_name,
                        "dph_total": dph_total,
                        "label": label,
                        "deadline_epoch": deadline_epoch,
                    },
                )
                append_ledger(
                    ledger_path,
                    "spurt_rent",
                    {
                        "tag": tag,
                        "instance_id": rented_instance_id,
                        "offer_id": offer_id,
                        "gpu": gpu_name,
                        "dph_total": dph_total,
                        "max_usd": args.max_usd,
                    },
                )
                print(f"[spurt] Rented instance_id={rented_instance_id} (try/finally teardown armed!)")

                budget_sec = (args.max_usd / max(dph_total, 0.001)) * 3600.0 * 0.92
                hard_deadline_mono = rent_start_mono + min(args.max_minutes * 60.0, budget_sec)

                try:
                    print(f"[spurt] Waiting for instance {rented_instance_id} SSH endpoint...")
                    ep = None
                    wait_end = min(time.monotonic() + 240.0, hard_deadline_mono)
                    while time.monotonic() < wait_end:
                        inst = client.get_instance(rented_instance_id)
                        if inst:
                            st = str(inst.get("actual_status") or "").lower()
                            if st == "running":
                                ep = extract_ssh_endpoint(inst)
                                if ep is not None:
                                    break
                        time.sleep(5.0)
                    if ep is None:
                        raise RuntimeError(f"Instance {rented_instance_id} never exposed an SSH endpoint within timeout")

                    ssh = SshSession(host=ep[0], port=ep[1], ssh_key=args.ssh_key or "")
                    print(f"[spurt] Instance running at {ssh.destination}:{ssh.port}; waiting for sshd...")
                    ssh.wait_for_ready(timeout_s=150)
                    last_boot_err = None
                    break
                except Exception as boot_exc:
                    last_boot_err = boot_exc
                    print(f"[spurt] Offer {offer_id} (instance {rented_instance_id}) failed SSH boot: {boot_exc}; tearing down and failing over...", file=sys.stderr)
                    teardown_report = destroy_instance_and_verify_zero(
                        client,
                        instance_ids=[rented_instance_id],
                        destroy_all_active=True,
                        label_prefix=run_prefix,
                        ledger_path=ledger_path,
                        registry_path=registry_path,
                        ssh_session=ssh,
                        reason=f"failover_boot_err:{str(boot_exc)[:40]}",
                    )
                    if not teardown_report["verified_zero"]:
                        raise RuntimeError("cannot fail over before scoped zero verification")
                    rented_instance_id = None
                    ssh = None
            if last_boot_err is not None or ssh is None:
                raise RuntimeError(f"All {len(candidates)} Vast.ai candidate offers failed SSH readiness: {last_boot_err}")

        arm_budget(dph_total)
        # Hard deadline from min(max_minutes, max_usd / dph_total)
        budget_sec = (args.max_usd / max(dph_total, 0.001)) * 3600.0 * 0.92  # 8% teardown safety margin
        hard_deadline_mono = rent_start_mono + min(args.max_minutes * 60.0, budget_sec)

        if ssh is None:
            # Reuse-instance path
            inst = client.get_instance(rented_instance_id)
            ep = extract_ssh_endpoint(inst) if inst else None
            if ep is None:
                raise RuntimeError(f"Reused instance {rented_instance_id} has no SSH endpoint")
            ssh = SshSession(host=ep[0], port=ep[1], ssh_key=args.ssh_key or "")
            ssh.wait_for_ready(timeout_s=90)

        # 3. Sync crates/, extras/, Cargo tools, stdlib/, scenes/, and specified out/ table dirs
        crates_sha, _ = compute_tree_sha256(repo_root, workspace_paths)
        print(f"[spurt] Syncing {len(all_sync_paths)} repo/table paths to {args.remote_loft_dir}...")
        t_sync = time.monotonic()
        sync_res = ssh.rsync_push_relative(repo_root, all_sync_paths, args.remote_loft_dir)
        if sync_res.returncode != 0:
            raise RuntimeError(f"rsync push failed (rc={sync_res.returncode}): {sync_res.stderr.strip()}")
        print(f"[spurt] Sync complete in {time.monotonic() - t_sync:.1f}s")

        # 4. Remote bootstrap: apt X11/GL/Vulkan + nvidia_egl_icd.json + hardware check + build/reuse loft
        print("[spurt] Running remote headless Vulkan 1.4 bootstrap + loft build/reuse...")
        boot_sh = build_remote_bootstrap_script(
            remote_loft_dir=args.remote_loft_dir,
            rust_channel=rust_channel,
            build_profile=args.build_profile,
            crates_sha=crates_sha,
            skip_build=bool(args.no_build),
        )
        t_boot = time.monotonic()
        boot_res = ssh.run(boot_sh, timeout_s=max(1, int(hard_deadline_mono - time.monotonic())))
        with log_path.open("a", encoding="utf-8") as lf:
            lf.write(f"=== BOOTSTRAP rc={boot_res.returncode} ({time.monotonic() - t_boot:.1f}s) ===\n")
            lf.write(boot_res.stdout or "")
            if boot_res.stderr:
                lf.write("\n--- STDERR ---\n" + boot_res.stderr + "\n")
        if boot_res.returncode != 0:
            if boot_res.returncode == EXIT_DEVICE_ERROR:
                raise HardwareGuardError(f"Remote Vulkan preflight failed:\n{boot_res.stderr.strip()}")
            raise RuntimeError(f"Remote bootstrap failed (rc={boot_res.returncode}):\n{boot_res.stderr[-1200:]}")

        vk_icd = NVIDIA_EGL_ICD_PATH
        for ln in (boot_res.stdout or "").splitlines():
            if ln.startswith("VERIFIED_VK_ICD="):
                vk_icd = ln.split("=", 1)[1].strip() or vk_icd
            elif ln.startswith("VERIFIED_LOFT_BIN="):
                remote_loft_bin = ln.split("=", 1)[1].strip() or remote_loft_bin
        print(
            f"[spurt] Bootstrap ready in {time.monotonic() - t_boot:.1f}s "
            f"(icd={vk_icd}, bin={remote_loft_bin})"
        )

        # 5. Execute all manifest jobs on RTX
        ssh.run(f"mkdir -p {shlex.quote(remote_out_dir)}", timeout_s=30).check_returncode()
        for idx, job in enumerate(planned_jobs, start=1):
            name = job["id"]
            elapsed_s = time.monotonic() - rent_start_mono
            accrued_est = (elapsed_s / 3600.0) * dph_total
            if time.monotonic() >= hard_deadline_mono or accrued_est >= args.max_usd * 0.92:
                raise SpurtBudgetError(
                    f"Budget/time guard hit before job {name}: "
                    f"elapsed={elapsed_s:.0f}s est_usd=${accrued_est:.4f} limit=${args.max_usd:.2f}"
                )

            step_body = "\n".join(job["commands"])
            job_sh = (
                "set -euo pipefail\n"
                f"cd {shlex.quote(args.remote_loft_dir)}\n"
                f"export VK_ICD_FILENAMES={shlex.quote(vk_icd)}\n"
                "export WGPU_BACKEND=vulkan WGPU_POWER_PREF=high\n"
                f"{step_body}\n"
            )
            print(f"[spurt] [{idx}/{len(planned_jobs)}] {name} (1024x1024)...")
            t_j = time.monotonic()
            rem_budget_s = max(1, int(hard_deadline_mono - time.monotonic()))
            res = ssh.run(job_sh, timeout_s=min(doc["defaults"]["timeout_s"], rem_budget_s))
            wall_j = round(time.monotonic() - t_j, 3)

            with log_path.open("a", encoding="utf-8") as lf:
                lf.write(f"\n=== JOB {name} rc={res.returncode} wall={wall_j}s ===\n")
                if res.stdout:
                    lf.write(res.stdout + "\n")
                if res.stderr:
                    lf.write("--- STDERR ---\n" + res.stderr + "\n")

            job_results.append(
                {
                    **{k: job[k] for k in ("id", "kind", "scene", "subject", "angle", "size", "expected_files")},
                    "rc": res.returncode,
                    "ok": res.returncode == 0,
                    "wall_sec": wall_j,
                    "error": "" if res.returncode == 0 else (res.stderr or res.stdout or "").strip()[-400:],
                }
            )
            if res.returncode != 0:
                exit_code = EXIT_ERROR
                print(
                    f"[spurt]   FAIL rc={res.returncode} ({wall_j}s): {job_results[-1]['error'][:160]}",
                    file=sys.stderr,
                )
            else:
                print(f"[spurt]   OK ({wall_j}s)")

        # 6. Compute remote SHA-256 manifest & pull everything back into out/expedition_8h_heads/spurts/<tag>/
        ssh.run(
            f"cd {shlex.quote(remote_out_dir)} && (sha256sum * 2>/dev/null || true) > remote_sha256sums.txt",
            timeout_s=60,
        )
        print(f"[spurt] Pulling artifacts -> {spurt_dir}...")
        pull_res = ssh.rsync_pull_dir(remote_out_dir, spurt_dir)
        if pull_res.returncode != 0:
            raise RuntimeError(f"rsync pull failed (rc={pull_res.returncode}): {pull_res.stderr.strip()}")

        # Verify pulled SHA-256 against remote_sha256sums.txt & inspect repeatability/profiles
        remote_sums: dict[str, str] = {}
        rsum_file = spurt_dir / "remote_sha256sums.txt"
        if rsum_file.is_file():
            for ln in rsum_file.read_text(encoding="utf-8", errors="replace").splitlines():
                parts = ln.strip().split(None, 1)
                if len(parts) == 2:
                    remote_sums[parts[1].strip().lstrip("*")] = parts[0].strip()

        for jr in job_results:
            insp = inspect_job_outputs(spurt_dir, jr["expected_files"], remote_sums)
            jr["inspection"] = insp
            if not insp["transfer_sha256_ok"] or not insp["repeatability_ok"]:
                jr["ok"] = False
                exit_code = EXIT_ERROR

    except (KeyboardInterrupt, SpurtAbortSignal) as exc:
        spurt_error = f"aborted: {exc}"
        exit_code = 130
        print(f"[spurt] ABORTED: {exc} — jumping to mandatory teardown!", file=sys.stderr)
    except SpurtBudgetError as exc:
        spurt_error = str(exc)
        exit_code = EXIT_BUDGET_EXCEEDED
        print(f"[spurt] BUDGET GUARD: {exc} — tearing down!", file=sys.stderr)
        # Budget expiry must enter teardown before any further transfer.
    except HardwareGuardError as exc:
        spurt_error = str(exc)
        exit_code = EXIT_DEVICE_ERROR
        print(f"[spurt] HARDWARE GUARD: {exc}", file=sys.stderr)
    except Exception as exc:
        spurt_error = str(exc)
        exit_code = EXIT_ERROR
        print(f"[spurt] ERROR: {exc}", file=sys.stderr)
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, prev_alarm)
        # A second interrupt must not strand a rental mid-verification.
        previous = {sig: signal.signal(sig, signal.SIG_IGN)
                    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)}
        try:
            if attempted_create or rented_instance_id is not None:
                teardown_report = destroy_instance_and_verify_zero(
                    client, instance_ids=[rented_instance_id] if rented_instance_id else [],
                    destroy_all_active=True, label_prefix=run_prefix,
                    ledger_path=ledger_path, registry_path=registry_path,
                    ssh_session=ssh, reason="spurt_finally",
                )
                atexit_done["ran"] = teardown_report["verified_zero"]
        finally:
            signal.signal(signal.SIGTERM, prev_sigterm)
            signal.signal(signal.SIGHUP, prev_sighup)
            signal.signal(signal.SIGINT, previous[signal.SIGINT])
        if not teardown_report or not teardown_report["verified_zero"]:
            exit_code = EXIT_TEARDOWN_FAILED
        elif exit_code == EXIT_OK and (not job_results or len(job_results) != len(planned_jobs)
                                       or not all(j["ok"] for j in job_results)):
            exit_code = EXIT_ERROR

        total_wall_s = round(time.monotonic() - rent_start_mono, 2)
        est_usd = round((total_wall_s / 3600.0) * dph_total, 5) if rented_instance_id else 0.0
        receipt = {
            "schema": SCHEMA_VERSION,
            "mode": "spurt_rtx",
            "timestamp_utc": utc_now_iso(),
            "tag": tag,
            "manifest": str(path),
            "manifest_sha256": hashlib.sha256(contents).hexdigest(),
            "instance_id": rented_instance_id,
            "gpu_name": gpu_name,
            "dph_total": dph_total,
            "total_wall_sec": total_wall_s,
            "estimated_usd": est_usd,
            "exit_code": exit_code,
            "error": spurt_error,
            "teardown": teardown_report,
            "jobs": job_results,
        }
        atomic_write_json(spurt_dir / "spurt_receipt.json", receipt)
        append_ledger(
            ledger_path,
            "spurt_done",
            {
                "tag": tag,
                "instance_id": rented_instance_id,
                "gpu": gpu_name,
                "wall_sec": total_wall_s,
                "estimated_usd": est_usd,
                "jobs_ok": sum(1 for r in job_results if r.get("ok")),
                "jobs_total": len(job_results),
                "verified_zero": bool(teardown_report.get("verified_zero")) if teardown_report else None,
                "exit_code": exit_code,
            },
        )
        print(
            f"[spurt] FINISHED tag={tag} ok={sum(1 for r in job_results if r.get('ok'))}/{len(job_results)} "
            f"wall={total_wall_s:.1f}s est_usd=${est_usd:.4f} receipt={spurt_dir / 'spurt_receipt.json'}"
        )

    return exit_code


# ---------------------------------------------------------------------------
# Subcommand 2: `status` (Active Vast.ai Instances + Burn Rate + Local State)
# ---------------------------------------------------------------------------


def cmd_status(args: argparse.Namespace, repo_root: Path) -> int:
    ledger_path = (repo_root / DEFAULT_LEDGER_REL).resolve()
    registry_path = (repo_root / DEFAULT_ACTIVE_REGISTRY_REL).resolve()
    local_registry = load_active_registry(registry_path)
    recent_ledger = read_ledger(ledger_path, limit=10)

    api_error: str | None = None
    instances_out: list[dict[str, Any]] = []
    active_count = 0
    total_burn_dph = 0.0
    total_accrued = 0.0

    if not args.offline:
        try:
            client = VastApiClient(load_vast_api_key(args.api_key_file))
            raw_insts = client.list_instances()
            for inst in raw_insts:
                iid = int(inst.get("id") or 0)
                active = is_vast_instance_active(inst)
                dph = float(inst.get("dph_total") or inst.get("dph_base") or 0.0)
                up_h, accrued = estimate_instance_accrued_usd(inst)
                ep = extract_ssh_endpoint(inst)
                if active:
                    active_count += 1
                    total_burn_dph += dph
                    total_accrued += accrued
                instances_out.append(
                    {
                        "id": iid,
                        "status": inst.get("actual_status") or inst.get("cur_state"),
                        "active": active,
                        "gpu_name": inst.get("gpu_name"),
                        "dph_total": round(dph, 5),
                        "uptime_hours": up_h,
                        "accrued_usd": accrued,
                        "ssh": f"root@{ep[0]}:{ep[1]}" if ep else None,
                        "label": inst.get("label"),
                    }
                )
        except Exception as exc:
            api_error = str(exc)

    report = {
        "schema": SCHEMA_VERSION,
        "timestamp_utc": utc_now_iso(),
        "offline": bool(args.offline),
        "vast_api_error": api_error,
        "active_instances": active_count,
        "burn_usd_per_hr": round(total_burn_dph, 5),
        "accrued_usd": round(total_accrued, 5),
        "instances": instances_out,
        "local_active_registry": local_registry,
        "recent_ledger": recent_ledger,
    }

    if args.json:
        print(json.dumps(report, indent=2))
        return EXIT_OK if api_error is None else EXIT_ERROR

    print("=== Spurt RTX Runner Status ===")
    if args.offline:
        print("Vast.ai API:  OFFLINE mode (skipped network query)")
    elif api_error:
        print(f"Vast.ai API:  ERROR ({api_error})")
    else:
        print(
            f"Vast.ai live: {active_count} active instance(s) | "
            f"burn=${total_burn_dph:.4f}/hr | accrued=${total_accrued:.4f}"
        )
        for c in instances_out:
            print(
                f"  id={c['id']} active={c['active']} status={c['status']} gpu={c['gpu_name']} "
                f"rate=${c['dph_total']:.4f}/hr up={c['uptime_hours']:.2f}h "
                f"accrued=${c['accrued_usd']:.4f} ssh={c['ssh'] or '-'} label={c['label'] or '-'}"
            )
    if local_registry:
        print(f"Local active registry ({len(local_registry)}): {list(local_registry.keys())}")
    if recent_ledger:
        print(f"Recent ledger ({len(recent_ledger)} events):")
        for ev in recent_ledger[-5:]:
            print(
                f"  {ev.get('timestamp_utc')} {ev.get('event'):14s} "
                f"tag={ev.get('tag') or '-'} inst={ev.get('instance_id') or '-'} "
                f"usd=${float(ev.get('estimated_usd') or 0.0):.4f}"
            )
    return EXIT_OK if api_error is None else EXIT_ERROR


# ---------------------------------------------------------------------------
# Subcommand 3: `teardown-all` (Scoped heads teardown)
# ---------------------------------------------------------------------------


def cmd_teardown_all(args: argparse.Namespace, repo_root: Path) -> int:
    ledger_path = (repo_root / DEFAULT_LEDGER_REL).resolve()
    registry_path = (repo_root / DEFAULT_ACTIVE_REGISTRY_REL).resolve()

    if args.dry_run:
        local_reg = load_active_registry(registry_path)
        out = {
            "schema": SCHEMA_VERSION,
            "mode": "teardown_all_dry_run",
            "zero_cloud_calls": True,
            "target_instance_ids": list(args.instance_id or ()),
            "local_registry_ids": [int(k) for k in local_reg.keys() if k.isdigit()],
            "action": "Would list active loft-heads-spurt- instances, DELETE each with 5x retries, and verify 0 active ($0.00/hr).",
        }
        if args.json:
            print(json.dumps(out, indent=2))
        else:
            print("=== TEARDOWN-ALL DRY-RUN (0 API calls) ===")
            print(f"Local registry IDs: {out['local_registry_ids']}")
            print(f"Explicit IDs:       {out['target_instance_ids']}")
            print("Action:             List active loft-heads-spurt- instances -> DELETE -> verify 0 active ($0.00/hr).")
        return EXIT_OK

    client = VastApiClient(load_vast_api_key(args.api_key_file))
    specific = [int(i) for i in (args.instance_id or ())]
    if specific:
        owned = {int(i["id"]) for i in client.list_instances()
                 if str(i.get("label") or "").startswith(SPURT_PREFIX)}
        if not set(specific) <= owned:
            raise ValueError("refusing unverified or out-of-scope instance id")
    report = destroy_instance_and_verify_zero(
        client,
        instance_ids=specific if specific else None,
        destroy_all_active=(len(specific) == 0),
        label_prefix=args.label_prefix,
        ledger_path=ledger_path,
        registry_path=registry_path,
        reason="cli_teardown_all",
    )
    if args.json:
        print(json.dumps(report, indent=2))
    return EXIT_OK if report.get("verified_zero") else EXIT_TEARDOWN_FAILED


# ---------------------------------------------------------------------------
# CLI Argument Parser
# ---------------------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="spurt_rtx_runner.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    p.add_argument("--repo-root", type=Path, default=None, help="Loft repo root (auto-detected).")
    p.add_argument(
        "--api-key-file",
        type=Path,
        default=DEFAULT_API_KEY_FILE,
        help="Vast.ai API key file (default ~/.config/vastai/vast_api_key; VAST_API_KEY env overrides).",
    )
    p.add_argument("--json", action="store_true", help="Emit machine-readable JSON output.")

    sub = p.add_subparsers(dest="command", required=True)

    # 1. spurt
    ps = sub.add_parser(
        "spurt",
        help="Rent cheapest verified Vast.ai RTX 4080S/4090, sync+build+render+pull, destroy & verify 0.",
    )
    ps.add_argument("--manifest", type=Path, required=True, help="Path to JSON jobs manifest.")
    ps.add_argument("--tag", type=str, default=None, help="Spurt tag (subdir under out/expedition_8h_heads/spurts/).")
    ps.add_argument("--max-usd", type=float, required=True, help="Hard USD ceiling.")
    ps.add_argument(
        "--gpu-filter",
        type=str,
        default=DEFAULT_GPU_FILTER,
        help=f"Regex matching Vast.ai gpu_name (default {DEFAULT_GPU_FILTER!r}).",
    )
    ps.add_argument("--max-dph", type=float, default=DEFAULT_MAX_DPH, help=f"Max $/hr (default {DEFAULT_MAX_DPH}).")
    ps.add_argument("--min-vram-gb", type=float, default=DEFAULT_MIN_VRAM_GB, help=f"Min VRAM GB (default {DEFAULT_MIN_VRAM_GB}).")
    ps.add_argument("--min-disk-gb", type=float, default=DEFAULT_MIN_DISK_GB, help=f"Min disk GB (default {DEFAULT_MIN_DISK_GB}).")
    ps.add_argument("--disk-gb", type=int, default=DEFAULT_DISK_REQUEST_GB, help=f"Disk GB to request (default {DEFAULT_DISK_REQUEST_GB}).")
    ps.add_argument("--min-reliability", type=float, default=DEFAULT_MIN_RELIABILITY, help="Min Vast reliability score.")
    ps.add_argument("--min-inet-down", type=float, default=DEFAULT_MIN_INET_DOWN_MBPS, help="Min download Mbps.")
    ps.add_argument("--allow-unverified", action="store_true", help="Allow unverified Vast.ai hosts (off by default).")
    ps.add_argument("--image", type=str, default=DEFAULT_IMAGE, help=f"Docker image (default {DEFAULT_IMAGE}).")
    ps.add_argument("--max-minutes", type=int, default=DEFAULT_MAX_MINUTES, help=f"Hard wall-time cap in minutes (default {DEFAULT_MAX_MINUTES}).")
    ps.add_argument("--table-dir", action="append", default=[], help="Shared portrait table directory (already listed by the manifest).")
    ps.add_argument("--remote-loft-dir", type=str, default=DEFAULT_REMOTE_LOFT_DIR, help=f"Remote repo dir (default {DEFAULT_REMOTE_LOFT_DIR}).")
    ps.add_argument("--build-profile", choices=("release", "lab"), default="release", help="Cargo build profile (default release -> target/release/loft).")
    ps.add_argument("--no-build", action="store_true", help="Reuse existing remote loft binary without rebuilding.")
    ps.add_argument("--reuse-instance-id", type=int, default=None, help="Attach to an already-active Vast.ai instance ID.")
    ps.add_argument("--ssh-key", type=str, default="", help="Optional SSH private key path.")
    ps.add_argument("--out-root", type=Path, default=None, help="Override local spurts output root.")
    ps.add_argument("--dry-run", action="store_true", help="Offline dry-run: 0 API calls, 0 SSH, 0 GPU rented.")

    # 2. status
    pst = sub.add_parser(
        "status",
        help="List active Vast.ai instances, live $/hr burn rate, accrued USD, and local ledger state.",
    )
    pst.add_argument("--offline", action="store_true", help="Skip Vast.ai API query and show local state only.")

    # 3. teardown-all
    pt = sub.add_parser(
        "teardown-all",
        help="Destroy heads rentals and verify zero active heads instances.",
    )
    pt.add_argument("--instance-id", type=int, action="append", default=[], help="Optional specific instance ID(s).")
    pt.add_argument("--label-prefix", choices=[SPURT_PREFIX], default=SPURT_PREFIX, help="Only destroy/verify instances whose label starts with this prefix.")
    pt.add_argument("--dry-run", action="store_true", help="Offline preview without calling Vast.ai API.")

    return p


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    repo_root = (args.repo_root or infer_repo_root()).resolve()

    if args.command == "spurt":
        return cmd_spurt(args, repo_root)
    if args.command == "status":
        return cmd_status(args, repo_root)
    if args.command == "teardown-all":
        return cmd_teardown_all(args, repo_root)
    parser.error(f"Unknown command: {args.command}")
    return EXIT_USAGE


if __name__ == "__main__":
    raise SystemExit(main())
