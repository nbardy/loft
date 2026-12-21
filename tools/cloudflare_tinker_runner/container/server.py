#!/usr/bin/env python3
"""Lightweight stdlib HTTP job supervisor for Cloudflare Containers + Private R2.

Runs inside the Cloudflare Container behind `TinkerRunnerContainer` (Durable Object):
1. Downloads & decompresses `prepared.jsonl.gz` (or `.jsonl` / `.zst`) privately
   from Cloudflare R2 via the S3-compatible API into `/data/prepared.jsonl`,
   caching by R2 ETag across steps, jobs, and resumes.
2. Launches `inkling_sft_run.py`, `inkling_persona_eval.py`, or `inkling_loft_rl.py`
   as a managed subprocess (`shell=False`, strict allowlisted flags, explicit
   `execute` / `allow_paid` / `budget_usd` safety guards).
3. Continuously syncs `events.jsonl`, `state.json`, `budget.jsonl`, `plan.json`,
   `summary.json` (plus eval/RL artifacts and `runner_status.json` / `stdout.log`)
   back to private R2 every 15s and immediately on exit so zero progress is lost
   even if the container recycles.
4. Exposes `/health`, `/jobs/start`, `/jobs/<id>/status`, `/jobs/<id>/events`,
   and `/jobs/<id>/stop`.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
import gzip
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from typing import Any, Protocol
from urllib.parse import parse_qs, unquote, urlparse

# ---------------------------------------------------------------------------
# Constants & Allowlists
# ---------------------------------------------------------------------------

JOB_ID_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$")
VALID_JOB_TYPES = ("sft", "eval", "rl")
SFT_SUBCOMMANDS = ("plan", "train", "eval-only")
EVAL_SUBCOMMANDS = ("plan", "run")
RL_SUBCOMMANDS = ("plan", "train")

SFT_PRESETS = ("smoke-free", "pilot", "loft-core", "loft-focused", "full-clean")
RL_PRESETS = ("smoke-free", "pilot", "full")
RL_LOSS_FNS = (
    "cispo",
    "importance_sampling",
    "ppo",
    "gspo",
    "dro",
    "stable_reinforce",
)
EVAL_ARMS = ("neutral", "neon_only", "astra63_only", "composed_neon_astra")

# Files continuously synced back to private R2 (`runs/<job_id>/<name>`).
SYNC_FILENAMES: tuple[str, ...] = (
    "events.jsonl",
    "state.json",
    "budget.jsonl",
    "plan.json",
    "summary.json",
    "eval_summary.json",
    "budget_ledger.jsonl",
    "results.jsonl",
    "scoreboard.json",
    "report.md",
    "plan.md",
    "metrics.jsonl",
    "checkpoints.jsonl",
    "runner_status.json",
    "stdout.log",
)

# Files restored from private R2 before launching `sft train --resume`.
RESUME_FILENAMES: tuple[str, ...] = (
    "state.json",
    "plan.json",
    "budget.jsonl",
    "events.jsonl",
)

CONTENT_TYPES: dict[str, str] = {
    ".json": "application/json",
    ".jsonl": "application/x-ndjson",
    ".md": "text/markdown; charset=utf-8",
    ".log": "text/plain; charset=utf-8",
}

DECOMPRESS_CHUNK_BYTES = 4 * 1024 * 1024  # 4 MiB streaming gunzip chunks


# ---------------------------------------------------------------------------
# Typed Errors & Config
# ---------------------------------------------------------------------------

class ValidationError(ValueError):
    """Raised when an incoming job specification violates schema or safety rules."""


class JobConflictError(RuntimeError):
    """Raised when attempting to start a job_id that is already running."""


class JobNotFoundError(KeyError):
    """Raised when a requested job_id does not exist."""


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def write_json_atomic(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(path)


@dataclass(frozen=True)
class RunnerConfig:
    host: str = "0.0.0.0"
    port: int = 8080
    tools_dir: Path = Path("/app/loft_tools")
    data_dir: Path = Path("/data")
    runs_dir: Path = Path("/runs")
    python_bin: str = sys.executable
    loft_bin: str | None = None
    r2_account_id: str = ""
    r2_access_key_id: str = ""
    r2_secret_access_key: str = ""
    r2_bucket: str = "loft-training-data"
    r2_dataset_key: str = "datasets/loft-traces-v1/prepared.jsonl.gz"
    r2_endpoint_url: str = ""
    sync_interval_s: float = 15.0

    @classmethod
    def from_env(cls) -> "RunnerConfig":
        account_id = os.environ.get("R2_ACCOUNT_ID", "").strip()
        endpoint = os.environ.get("R2_ENDPOINT_URL", "").strip()
        if not endpoint and account_id:
            endpoint = f"https://{account_id}.r2.cloudflarestorage.com"
        sync_raw = os.environ.get("SYNC_INTERVAL_S", "15").strip()
        try:
            sync_s = max(1.0, float(sync_raw))
        except ValueError:
            sync_s = 15.0
        loft_bin = os.environ.get("LOFT_BIN", "").strip() or None
        return cls(
            host=os.environ.get("HOST", "0.0.0.0"),
            port=int(os.environ.get("PORT", "8080")),
            tools_dir=Path(os.environ.get("TOOLS_DIR", "/app/loft_tools")),
            data_dir=Path(os.environ.get("DATA_DIR", "/data")),
            runs_dir=Path(os.environ.get("RUNS_DIR", "/runs")),
            python_bin=os.environ.get("PYTHON_BIN", sys.executable),
            loft_bin=loft_bin,
            r2_account_id=account_id,
            r2_access_key_id=os.environ.get("R2_ACCESS_KEY_ID", "").strip(),
            r2_secret_access_key=os.environ.get("R2_SECRET_ACCESS_KEY", "").strip(),
            r2_bucket=os.environ.get("R2_BUCKET", "loft-training-data").strip(),
            r2_dataset_key=os.environ.get(
                "R2_DATASET_KEY", "datasets/loft-traces-v1/prepared.jsonl.gz"
            ).strip(),
            r2_endpoint_url=endpoint,
            sync_interval_s=sync_s,
        )

    @property
    def prepared_local_path(self) -> Path:
        return self.data_dir / "prepared.jsonl"

    @property
    def r2_configured(self) -> bool:
        return bool(
            self.r2_endpoint_url
            and self.r2_access_key_id
            and self.r2_secret_access_key
            and self.r2_bucket
        )


# ---------------------------------------------------------------------------
# R2 Path Helpers & S3-Compatible Store
# ---------------------------------------------------------------------------

def validate_job_id(job_id: str) -> str:
    if not isinstance(job_id, str) or not JOB_ID_RE.match(job_id):
        raise ValidationError(
            "Invalid job_id: must match ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$ (no slashes or '..')"
        )
    return job_id


def r2_run_prefix(job_id: str) -> str:
    clean = validate_job_id(job_id)
    return f"runs/{clean}"


def r2_artifact_key(job_id: str, filename: str) -> str:
    clean_id = validate_job_id(job_id)
    clean_name = filename.strip().replace("\\", "/")
    if (
        not clean_name
        or "/" in clean_name
        or clean_name in (".", "..")
        or "\x00" in clean_name
    ):
        raise ValidationError(f"Invalid artifact filename: {filename!r}")
    return f"runs/{clean_id}/{clean_name}"


class R2Store(Protocol):
    def head_object(self, key: str) -> dict[str, Any] | None: ...
    def download_file(self, key: str, dest: Path) -> None: ...
    def download_if_exists(self, key: str, dest: Path) -> bool: ...
    def upload_file(self, src: Path, key: str, content_type: str | None = None) -> None: ...


class Boto3R2Store:
    """Private Cloudflare R2 client via S3-compatible SigV4 API."""

    def __init__(self, cfg: RunnerConfig) -> None:
        if not cfg.r2_configured:
            raise RuntimeError(
                "R2 credentials not configured (require R2_ACCOUNT_ID/R2_ENDPOINT_URL, "
                "R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY, R2_BUCKET)."
            )
        import boto3  # type: ignore
        from botocore.config import Config  # type: ignore

        self.bucket = cfg.r2_bucket
        self.client = boto3.client(
            "s3",
            endpoint_url=cfg.r2_endpoint_url,
            aws_access_key_id=cfg.r2_access_key_id,
            aws_secret_access_key=cfg.r2_secret_access_key,
            region_name="auto",
            config=Config(
                signature_version="s3v4",
                retries={"max_attempts": 5, "mode": "standard"},
            ),
        )

    @staticmethod
    def _is_not_found(exc: Exception) -> bool:
        resp = getattr(exc, "response", None)
        if not isinstance(resp, dict):
            return False
        code = str(resp.get("Error", {}).get("Code", ""))
        status = int(resp.get("ResponseMetadata", {}).get("HTTPStatusCode", 0) or 0)
        return code in ("404", "NoSuchKey", "NotFound") or status == 404

    def head_object(self, key: str) -> dict[str, Any] | None:
        try:
            resp = self.client.head_object(Bucket=self.bucket, Key=key)
            return {
                "etag": str(resp.get("ETag", "")).strip('"'),
                "content_length": int(resp.get("ContentLength", 0) or 0),
            }
        except Exception as exc:
            if self._is_not_found(exc):
                return None
            raise

    def download_file(self, key: str, dest: Path) -> None:
        dest.parent.mkdir(parents=True, exist_ok=True)
        self.client.download_file(self.bucket, key, str(dest))

    def download_if_exists(self, key: str, dest: Path) -> bool:
        meta = self.head_object(key)
        if meta is None:
            return False
        tmp = dest.with_suffix(dest.suffix + ".dl.tmp")
        try:
            self.download_file(key, tmp)
            tmp.replace(dest)
            return True
        finally:
            if tmp.exists():
                tmp.unlink(missing_ok=True)

    def upload_file(self, src: Path, key: str, content_type: str | None = None) -> None:
        ct = content_type or CONTENT_TYPES.get(src.suffix.lower(), "application/octet-stream")
        self.client.upload_file(
            str(src),
            self.bucket,
            key,
            ExtraArgs={"ContentType": ct},
        )


# ---------------------------------------------------------------------------
# Private Dataset Cache (R2 -> /data/prepared.jsonl)
# ---------------------------------------------------------------------------

def ensure_prepared_dataset(
    cfg: RunnerConfig,
    store: R2Store,
    *,
    dataset_key: str | None = None,
    force_refresh: bool = False,
) -> dict[str, Any]:
    """Download and decompress prepared.jsonl from private R2 with ETag caching.

    Streams decompression so RAM stays flat (~4 MiB buffer) and removes the
    temporary compressed archive immediately so container disk usage stays lean.
    """
    key = (dataset_key or cfg.r2_dataset_key).strip()
    if not key or key.startswith("/") or ".." in key.split("/"):
        raise ValidationError(f"Invalid R2 dataset key: {key!r}")

    dest = cfg.prepared_local_path
    etag_file = dest.with_suffix(dest.suffix + ".etag")
    dest.parent.mkdir(parents=True, exist_ok=True)

    meta = store.head_object(key)
    if meta is None:
        raise FileNotFoundError(
            f"Private R2 dataset object not found: s3://{cfg.r2_bucket}/{key}"
        )
    remote_etag = str(meta.get("etag") or "")

    cached_etag = (
        etag_file.read_text(encoding="utf-8").strip() if etag_file.is_file() else ""
    )
    if (
        not force_refresh
        and dest.is_file()
        and dest.stat().st_size > 0
        and remote_etag
        and cached_etag == remote_etag
    ):
        return {
            "path": str(dest),
            "dataset_key": key,
            "etag": remote_etag,
            "bytes": dest.stat().st_size,
            "cache_hit": True,
        }

    t0 = time.monotonic()
    raw_tmp = dest.with_suffix(".download.tmp")
    out_tmp = dest.with_suffix(".jsonl.tmp")
    try:
        store.download_file(key, raw_tmp)
        if key.endswith(".gz"):
            with gzip.open(raw_tmp, "rb") as src_fh, out_tmp.open("wb") as dst_fh:
                while True:
                    chunk = src_fh.read(DECOMPRESS_CHUNK_BYTES)
                    if not chunk:
                        break
                    dst_fh.write(chunk)
            raw_tmp.unlink(missing_ok=True)
            out_tmp.replace(dest)
        elif key.endswith(".zst"):
            proc = subprocess.run(
                ["zstd", "-d", "-f", str(raw_tmp), "-o", str(out_tmp)],
                capture_output=True,
                text=True,
            )
            if proc.returncode != 0:
                raise RuntimeError(f"zstd decompression failed: {proc.stderr.strip()}")
            raw_tmp.unlink(missing_ok=True)
            out_tmp.replace(dest)
        else:
            raw_tmp.replace(dest)

        if remote_etag:
            etag_file.write_text(remote_etag + "\n", encoding="utf-8")
        elapsed = round(time.monotonic() - t0, 2)
        return {
            "path": str(dest),
            "dataset_key": key,
            "etag": remote_etag,
            "bytes": dest.stat().st_size,
            "cache_hit": False,
            "download_seconds": elapsed,
        }
    finally:
        raw_tmp.unlink(missing_ok=True)
        out_tmp.unlink(missing_ok=True)


# ---------------------------------------------------------------------------
# Command Building & Mandatory Safety Guards
# ---------------------------------------------------------------------------

def _as_bool(val: Any, field_name: str) -> bool:
    if isinstance(val, bool):
        return val
    raise ValidationError(f"Field '{field_name}' must be a boolean")


def _as_int(val: Any, field_name: str, *, min_value: int | None = None) -> int:
    if isinstance(val, bool) or not isinstance(val, int):
        raise ValidationError(f"Field '{field_name}' must be an integer")
    if min_value is not None and val < min_value:
        raise ValidationError(f"Field '{field_name}' must be >= {min_value}, got {val}")
    return val


def _as_float(
    val: Any,
    field_name: str,
    *,
    min_value: float | None = None,
    max_value: float | None = None,
) -> float:
    if isinstance(val, bool) or not isinstance(val, (int, float)):
        raise ValidationError(f"Field '{field_name}' must be a finite number")
    f = float(val)
    if not math.isfinite(f):
        raise ValidationError(f"Field '{field_name}' must be finite, got {val!r}")
    if min_value is not None and f < min_value:
        raise ValidationError(f"Field '{field_name}' must be >= {min_value}, got {f}")
    if max_value is not None and f > max_value:
        raise ValidationError(f"Field '{field_name}' must be <= {max_value}, got {f}")
    return f


def _validate_tinker_uri(uri: Any, field_name: str, *, require_sampler: bool = False) -> str:
    if not isinstance(uri, str) or not uri.startswith("tinker://"):
        raise ValidationError(f"Field '{field_name}' must be a valid tinker:// URI")
    if require_sampler and "/sampler_weights/" not in uri:
        raise ValidationError(
            f"Field '{field_name}' must point to an immutable tinker://.../sampler_weights/... path"
        )
    return uri


def _enforce_live_safety_guards(
    *,
    job_type: str,
    subcommand: str,
    execute: bool,
    allow_paid: bool,
    budget_usd: float | None,
    is_free: bool,
) -> None:
    if subcommand == "plan":
        return
    if not execute:
        raise ValidationError(
            f"Refusing live {job_type} '{subcommand}' without explicit execute=true "
            "(use subcommand='plan' for zero-network dry runs)"
        )
    if not is_free:
        if not allow_paid:
            raise ValidationError(
                f"Refusing paid {job_type} '{subcommand}' without explicit allow_paid=true"
            )
        if budget_usd is None or budget_usd <= 0.0:
            raise ValidationError(
                f"Paid {job_type} '{subcommand}' requires explicit budget_usd > 0"
            )


def build_job_command(
    payload: dict[str, Any],
    *,
    cfg: RunnerConfig,
    run_dir: Path,
    prepared_path: Path | None = None,
) -> tuple[list[str], dict[str, Any]]:
    """Build a strictly allowlisted subprocess argv + normalized metadata.

    Never invokes a shell (`shell=False` always). Enforces explicit `execute`,
    `allow_paid`, and `budget_usd` safety gates before spawning any driver.
    """
    if not isinstance(payload, dict):
        raise ValidationError("Request payload must be a JSON object")

    job_type = str(payload.get("job_type", "sft"))
    if job_type not in VALID_JOB_TYPES:
        raise ValidationError(
            f"Unsupported job_type {job_type!r}; choose from {VALID_JOB_TYPES}"
        )

    execute = _as_bool(payload.get("execute", False), "execute")
    allow_paid = _as_bool(payload.get("allow_paid", False), "allow_paid")
    budget_usd = (
        _as_float(payload["budget_usd"], "budget_usd", min_value=0.0)
        if payload.get("budget_usd") is not None
        else None
    )

    tools_sub = cfg.tools_dir / "tools"

    if job_type == "sft":
        subcommand = str(payload.get("subcommand", "train"))
        if subcommand not in SFT_SUBCOMMANDS:
            raise ValidationError(
                f"Unsupported sft subcommand {subcommand!r}; choose from {SFT_SUBCOMMANDS}"
            )
        preset = str(payload.get("preset", "pilot"))
        if preset not in SFT_PRESETS:
            raise ValidationError(
                f"Unsupported sft preset {preset!r}; choose from {SFT_PRESETS}"
            )
        model = payload.get("model")
        if model is not None and (not isinstance(model, str) or not model.strip()):
            raise ValidationError("Field 'model' must be a non-empty string")
        is_free = (preset == "smoke-free" and not model) or (
            isinstance(model, str) and ":free" in model.lower()
        )
        _enforce_live_safety_guards(
            job_type="sft",
            subcommand=subcommand,
            execute=execute,
            allow_paid=allow_paid,
            budget_usd=budget_usd,
            is_free=is_free,
        )

        script = tools_sub / "inkling_sft_run.py"
        data_path = prepared_path or cfg.prepared_local_path
        cmd: list[str] = [
            cfg.python_bin,
            str(script),
            subcommand,
            "--prepared",
            str(data_path),
            "--out-dir",
            str(run_dir),
            "--preset",
            preset,
        ]
        if model:
            cmd.extend(["--model", model.strip()])
        if "two_stage" in payload and payload["two_stage"] is not None:
            two_stage = _as_bool(payload["two_stage"], "two_stage")
            cmd.append("--two-stage" if two_stage else "--no-two-stage")
        if payload.get("include_larrisx"):
            if _as_bool(payload["include_larrisx"], "include_larrisx"):
                cmd.append("--include-larrisx")
        if payload.get("gold_loft_upsample") is not None:
            cmd.extend(
                ["--gold-loft-upsample", str(_as_int(payload["gold_loft_upsample"], "gold_loft_upsample", min_value=1))]
            )
        if payload.get("val_frac") is not None:
            cmd.extend(
                ["--val-frac", str(_as_float(payload["val_frac"], "val_frac", min_value=0.0, max_value=0.49))]
            )
        if payload.get("max_val_rows") is not None:
            cmd.extend(
                ["--max-val-rows", str(_as_int(payload["max_val_rows"], "max_val_rows", min_value=0))]
            )
        if payload.get("max_steps") is not None:
            cmd.extend(
                ["--max-steps", str(_as_int(payload["max_steps"], "max_steps", min_value=1))]
            )
        if payload.get("lr") is not None:
            cmd.extend(["--lr", str(_as_float(payload["lr"], "lr", min_value=1e-9))])
        if payload.get("min_lr_ratio") is not None:
            cmd.extend(
                ["--min-lr-ratio", str(_as_float(payload["min_lr_ratio"], "min_lr_ratio", min_value=0.0, max_value=1.0))]
            )
        if payload.get("warmup_steps") is not None:
            cmd.extend(
                ["--warmup-steps", str(_as_int(payload["warmup_steps"], "warmup_steps", min_value=0))]
            )
        if payload.get("rank") is not None:
            cmd.extend(["--rank", str(_as_int(payload["rank"], "rank", min_value=1))])
        if payload.get("max_batch_tokens_64k") is not None:
            cmd.extend(
                ["--max-batch-tokens-64k", str(_as_int(payload["max_batch_tokens_64k"], "max_batch_tokens_64k", min_value=1024))]
            )
        if payload.get("max_batch_tokens_256k") is not None:
            cmd.extend(
                ["--max-batch-tokens-256k", str(_as_int(payload["max_batch_tokens_256k"], "max_batch_tokens_256k", min_value=1024))]
            )
        if payload.get("eval_every") is not None:
            cmd.extend(["--eval-every", str(_as_int(payload["eval_every"], "eval_every", min_value=0))])
        if payload.get("save_every") is not None:
            cmd.extend(["--save-every", str(_as_int(payload["save_every"], "save_every", min_value=0))])
        if payload.get("seed") is not None:
            cmd.extend(["--seed", str(_as_int(payload["seed"], "seed", min_value=0))])

        resume = _as_bool(payload.get("resume", False), "resume")
        if subcommand == "train":
            if execute:
                cmd.append("--execute")
            if allow_paid:
                cmd.append("--allow-paid")
            if budget_usd is not None:
                cmd.extend(["--budget-usd", str(budget_usd)])
            if resume:
                cmd.append("--resume")
        elif subcommand == "eval-only":
            ckpt = _validate_tinker_uri(payload.get("checkpoint_path"), "checkpoint_path")
            cmd.extend(["--checkpoint-path", ckpt])
            if execute:
                cmd.append("--execute")
            if allow_paid:
                cmd.append("--allow-paid")
            if budget_usd is not None:
                cmd.extend(["--budget-usd", str(budget_usd)])

        return cmd, {
            "job_type": "sft",
            "subcommand": subcommand,
            "preset": preset,
            "resume": resume,
            "needs_dataset": True,
        }

    if job_type == "eval":
        subcommand = str(payload.get("subcommand", "run"))
        if subcommand not in EVAL_SUBCOMMANDS:
            raise ValidationError(
                f"Unsupported eval subcommand {subcommand!r}; choose from {EVAL_SUBCOMMANDS}"
            )
        model = str(payload.get("model") or "thinkingmachines/Inkling-2-Small").strip()
        is_free = ":free" in model.lower()
        _enforce_live_safety_guards(
            job_type="eval",
            subcommand=subcommand,
            execute=execute,
            allow_paid=allow_paid,
            budget_usd=budget_usd,
            is_free=is_free,
        )

        script = tools_sub / "inkling_persona_eval.py"
        cmd = [
            cfg.python_bin,
            str(script),
            subcommand,
            "--out-dir",
            str(run_dir),
            "--model",
            model,
        ]
        if payload.get("arms") is not None:
            arms_raw = payload["arms"]
            arms = arms_raw if isinstance(arms_raw, list) else str(arms_raw).split(",")
            cleaned_arms = [str(a).strip() for a in arms if str(a).strip()]
            invalid = [a for a in cleaned_arms if a not in EVAL_ARMS]
            if not cleaned_arms or invalid:
                raise ValidationError(
                    f"Invalid arms {invalid!r}; allowed: {EVAL_ARMS}"
                )
            cmd.extend(["--arms", ",".join(cleaned_arms)])
        if payload.get("efforts") is not None:
            eff_raw = payload["efforts"]
            eff_list = eff_raw if isinstance(eff_raw, list) else str(eff_raw).split(",")
            cleaned_eff = [
                str(_as_float(float(str(e).strip()), "efforts", min_value=0.0, max_value=1.0))
                for e in eff_list
                if str(e).strip()
            ]
            if not cleaned_eff:
                raise ValidationError("Field 'efforts' must not be empty")
            cmd.extend(["--efforts", ",".join(cleaned_eff)])
        if payload.get("tasks") is not None:
            tasks_raw = payload["tasks"]
            tasks = tasks_raw if isinstance(tasks_raw, list) else str(tasks_raw).split(",")
            cleaned_tasks = [str(t).strip() for t in tasks if str(t).strip()]
            if cleaned_tasks:
                cmd.extend(["--tasks", ",".join(cleaned_tasks)])
        if payload.get("checkpoint") is not None:
            ckpt = _validate_tinker_uri(
                payload["checkpoint"], "checkpoint", require_sampler=True
            )
            cmd.extend(["--checkpoint", ckpt])
        if payload.get("max_tokens") is not None:
            cmd.extend(["--max-tokens", str(_as_int(payload["max_tokens"], "max_tokens", min_value=1))])
        if payload.get("temperature") is not None:
            cmd.extend(
                ["--temperature", str(_as_float(payload["temperature"], "temperature", min_value=0.0, max_value=2.0))]
            )
        if payload.get("seed") is not None:
            cmd.extend(["--seed", str(_as_int(payload["seed"], "seed", min_value=0))])
        loft_bin = payload.get("loft_bin") or cfg.loft_bin
        if loft_bin:
            cmd.extend(["--loft-bin", str(loft_bin)])

        if subcommand == "run":
            if budget_usd is not None:
                cmd.extend(["--budget-usd", str(budget_usd)])
            if execute:
                cmd.append("--execute")
            if allow_paid:
                cmd.append("--allow-paid")

        return cmd, {
            "job_type": "eval",
            "subcommand": subcommand,
            "model": model,
            "resume": False,
            "needs_dataset": False,
        }

    # job_type == "rl"
    subcommand = str(payload.get("subcommand", "train"))
    if subcommand not in RL_SUBCOMMANDS:
        raise ValidationError(
            f"Unsupported rl subcommand {subcommand!r}; choose from {RL_SUBCOMMANDS}"
        )
    preset = str(payload.get("preset", "smoke-free"))
    if preset not in RL_PRESETS:
        raise ValidationError(f"Unsupported rl preset {preset!r}; choose from {RL_PRESETS}")
    model = payload.get("model")
    if model is not None and (not isinstance(model, str) or not model.strip()):
        raise ValidationError("Field 'model' must be a non-empty string")
    is_free = (preset == "smoke-free" and not model) or (
        isinstance(model, str) and ":free" in model.lower()
    )
    _enforce_live_safety_guards(
        job_type="rl",
        subcommand=subcommand,
        execute=execute,
        allow_paid=allow_paid,
        budget_usd=budget_usd,
        is_free=is_free,
    )

    script = tools_sub / "inkling_loft_rl.py"
    cmd = [
        cfg.python_bin,
        str(script),
        subcommand,
        "--preset",
        preset,
        "--out-dir",
        str(run_dir),
    ]
    if payload.get("init_checkpoint") is not None:
        ckpt = _validate_tinker_uri(payload["init_checkpoint"], "init_checkpoint")
        cmd.extend(["--init-checkpoint", ckpt])
    if model:
        cmd.extend(["--model", model.strip()])
    if payload.get("loss_fn") is not None:
        loss_fn = str(payload["loss_fn"])
        if loss_fn not in RL_LOSS_FNS:
            raise ValidationError(
                f"Unsupported loss_fn {loss_fn!r}; choose from {RL_LOSS_FNS}"
            )
        cmd.extend(["--loss-fn", loss_fn])
    for key_name, flag, min_v in (
        ("steps", "--steps", 1),
        ("tasks_per_step", "--tasks-per-step", 1),
        ("group_size", "--group-size", 1),
        ("max_turns", "--max-turns", 1),
        ("max_tokens", "--max-tokens", 1),
        ("lora_rank", "--lora-rank", 1),
        ("save_every", "--save-every", 1),
        ("seed", "--seed", 0),
    ):
        if payload.get(key_name) is not None:
            cmd.extend([flag, str(_as_int(payload[key_name], key_name, min_value=min_v))])
    for key_name, flag, min_v, max_v in (
        ("temperature", "--temperature", 0.0, 2.0),
        ("lr", "--lr", 1e-9, 1.0),
        ("effort", "--effort", 0.0, 1.0),
        ("check_timeout", "--check-timeout", 1.0, 300.0),
    ):
        if payload.get(key_name) is not None:
            cmd.extend(
                [flag, str(_as_float(payload[key_name], key_name, min_value=min_v, max_value=max_v))]
            )
    if budget_usd is not None:
        cmd.extend(["--budget-usd", str(budget_usd)])
    if subcommand == "train":
        if execute:
            cmd.append("--execute")
        if allow_paid:
            cmd.append("--allow-paid")

    return cmd, {
        "job_type": "rl",
        "subcommand": subcommand,
        "preset": preset,
        "resume": False,
        "needs_dataset": False,
    }


# ---------------------------------------------------------------------------
# Subprocess Supervisor & Continuous R2 Artifact Sync
# ---------------------------------------------------------------------------

@dataclass
class ManagedJob:
    job_id: str
    job_type: str
    subcommand: str
    cmd: list[str]
    run_dir: Path
    r2_prefix: str
    status: str = "starting"  # starting | downloading_dataset | running | completed | failed | stopped
    created_at: str = field(default_factory=utc_now)
    started_at: str | None = None
    finished_at: str | None = None
    returncode: int | None = None
    pid: int | None = None
    error: str | None = None
    dataset_info: dict[str, Any] | None = None
    restored_files: list[str] = field(default_factory=list)
    last_sync_at: str | None = None
    sync_count: int = 0
    last_sync_error: str | None = None
    stop_requested: bool = False
    process: subprocess.Popen[str] | None = field(default=None, repr=False)
    thread: threading.Thread | None = field(default=None, repr=False)
    _file_signatures: dict[str, tuple[int, int]] = field(default_factory=dict, repr=False)

    def to_status_dict(self) -> dict[str, Any]:
        return {
            "job_id": self.job_id,
            "job_type": self.job_type,
            "subcommand": self.subcommand,
            "status": self.status,
            "pid": self.pid,
            "returncode": self.returncode,
            "created_at": self.created_at,
            "started_at": self.started_at,
            "finished_at": self.finished_at,
            "r2_prefix": f"{self.r2_prefix}/",
            "dataset": self.dataset_info,
            "restored_files": self.restored_files,
            "last_sync_at": self.last_sync_at,
            "sync_count": self.sync_count,
            "last_sync_error": self.last_sync_error,
            "stop_requested": self.stop_requested,
            "error": self.error,
        }


class JobManager:
    """Supervises detached Tinker jobs and continuously syncs run state to R2."""

    def __init__(
        self,
        cfg: RunnerConfig,
        store: R2Store | None = None,
    ) -> None:
        self.cfg = cfg
        self._store = store
        self._lock = threading.Lock()
        self._dataset_lock = threading.Lock()
        self._jobs: dict[str, ManagedJob] = {}
        self._started_monotonic = time.monotonic()

    def _get_store(self) -> R2Store | None:
        if self._store is not None:
            return self._store
        if self.cfg.r2_configured:
            self._store = Boto3R2Store(self.cfg)
        return self._store

    def active_job_count(self) -> int:
        with self._lock:
            return sum(
                1
                for j in self._jobs.values()
                if j.status in ("starting", "downloading_dataset", "running")
            )

    def health(self) -> dict[str, Any]:
        with self._lock:
            active = sum(
                1
                for j in self._jobs.values()
                if j.status in ("starting", "downloading_dataset", "running")
            )
            total = len(self._jobs)
        ds = self.cfg.prepared_local_path
        return {
            "status": "ok",
            "active_jobs": active,
            "total_jobs": total,
            "dataset_cached": ds.is_file() and ds.stat().st_size > 0,
            "dataset_path": str(ds),
            "dataset_bytes": ds.stat().st_size if ds.is_file() else 0,
            "r2_configured": self._store is not None or self.cfg.r2_configured,
            "r2_bucket": self.cfg.r2_bucket,
            "sync_interval_s": self.cfg.sync_interval_s,
            "uptime_s": round(time.monotonic() - self._started_monotonic, 1),
        }

    def start_job(self, payload: dict[str, Any]) -> dict[str, Any]:
        raw_id = payload.get("job_id")
        if raw_id is None or str(raw_id).strip() == "":
            job_type_hint = str(payload.get("job_type", "sft"))
            raw_id = f"{job_type_hint}-{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')}"
        job_id = validate_job_id(str(raw_id).strip())

        run_dir = self.cfg.runs_dir / job_id
        cmd, meta = build_job_command(payload, cfg=self.cfg, run_dir=run_dir)
        dataset_key = payload.get("dataset_key")
        if dataset_key is not None and not isinstance(dataset_key, str):
            raise ValidationError("Field 'dataset_key' must be a string")
        force_refresh = _as_bool(payload.get("force_refresh_dataset", False), "force_refresh_dataset")
        skip_r2_dataset = _as_bool(payload.get("skip_r2_dataset", False), "skip_r2_dataset")

        with self._lock:
            existing = self._jobs.get(job_id)
            if existing is not None and existing.status in (
                "starting",
                "downloading_dataset",
                "running",
            ):
                raise JobConflictError(f"Job '{job_id}' is already active (status={existing.status})")

            job = ManagedJob(
                job_id=job_id,
                job_type=meta["job_type"],
                subcommand=meta["subcommand"],
                cmd=cmd,
                run_dir=run_dir,
                r2_prefix=r2_run_prefix(job_id),
            )
            self._jobs[job_id] = job

        worker = threading.Thread(
            target=self._run_job_lifecycle,
            args=(job, meta, dataset_key, force_refresh, skip_r2_dataset),
            name=f"job-{job_id}",
            daemon=True,
        )
        job.thread = worker
        worker.start()

        return {
            **job.to_status_dict(),
            "cmd": cmd,
        }

    def _sync_artifacts_to_r2(self, job: ManagedJob, *, force: bool = False) -> None:
        """Persist runner_status.json and sync all changed artifacts to private R2."""
        write_json_atomic(job.run_dir / "runner_status.json", job.to_status_dict())
        store = self._get_store()
        if store is None:
            return

        uploaded_any = False
        try:
            for name in SYNC_FILENAMES:
                local_file = job.run_dir / name
                if not local_file.is_file():
                    continue
                st = local_file.stat()
                sig = (st.st_mtime_ns, st.st_size)
                if not force and job._file_signatures.get(name) == sig:
                    continue
                key = r2_artifact_key(job.job_id, name)
                store.upload_file(local_file, key)
                job._file_signatures[name] = sig
                uploaded_any = True
            if uploaded_any or force:
                job.last_sync_at = utc_now()
                job.sync_count += 1
                job.last_sync_error = None
        except Exception as exc:
            job.last_sync_error = f"{type(exc).__name__}: {exc}"

    def _restore_resume_artifacts(self, job: ManagedJob) -> list[str]:
        store = self._get_store()
        if store is None:
            return []
        restored: list[str] = []
        job.run_dir.mkdir(parents=True, exist_ok=True)
        for name in RESUME_FILENAMES:
            dest = job.run_dir / name
            if dest.is_file() and dest.stat().st_size > 0:
                continue
            key = r2_artifact_key(job.job_id, name)
            if store.download_if_exists(key, dest):
                restored.append(name)
        return restored

    def _run_job_lifecycle(
        self,
        job: ManagedJob,
        meta: dict[str, Any],
        dataset_key: str | None,
        force_refresh: bool,
        skip_r2_dataset: bool,
    ) -> None:
        job.run_dir.mkdir(parents=True, exist_ok=True)
        log_path = job.run_dir / "stdout.log"

        try:
            # 1) Ensure private dataset is cached locally in /data/prepared.jsonl for SFT jobs
            if meta.get("needs_dataset") and not skip_r2_dataset:
                store = self._get_store()
                if store is not None:
                    with self._lock:
                        job.status = "downloading_dataset"
                    self._sync_artifacts_to_r2(job, force=True)
                    with self._dataset_lock:
                        job.dataset_info = ensure_prepared_dataset(
                            self.cfg,
                            store,
                            dataset_key=dataset_key,
                            force_refresh=force_refresh,
                        )
                elif not self.cfg.prepared_local_path.is_file():
                    raise FileNotFoundError(
                        f"Prepared dataset missing at {self.cfg.prepared_local_path} and R2 is not configured"
                    )

            # 2) On --resume, restore saved state.json / plan.json / budget.jsonl / events.jsonl from R2
            if meta.get("resume"):
                job.restored_files = self._restore_resume_artifacts(job)

            # 3) Launch driver subprocess with TINKER_API_KEY inherited from runtime env
            env = os.environ.copy()
            env["PYTHONUNBUFFERED"] = "1"
            if self.cfg.loft_bin:
                env.setdefault("LOFT_BIN", self.cfg.loft_bin)

            with log_path.open("a", encoding="utf-8") as log_fh:
                proc = subprocess.Popen(
                    job.cmd,
                    cwd=str(self.cfg.tools_dir),
                    stdout=log_fh,
                    stderr=subprocess.STDOUT,
                    text=True,
                    env=env,
                    start_new_session=True,
                )
                with self._lock:
                    job.process = proc
                    job.pid = proc.pid
                    job.started_at = utc_now()
                    job.status = "running"
                self._sync_artifacts_to_r2(job, force=True)

                # 4) Periodic sync loop every SYNC_INTERVAL_S while subprocess runs
                while True:
                    try:
                        rc = proc.wait(timeout=self.cfg.sync_interval_s)
                        with self._lock:
                            job.returncode = rc
                            job.finished_at = utc_now()
                            if job.stop_requested:
                                job.status = "stopped"
                            elif rc == 0:
                                job.status = "completed"
                            else:
                                job.status = "failed"
                                job.error = f"Process exited with status {rc}"
                        break
                    except subprocess.TimeoutExpired:
                        self._sync_artifacts_to_r2(job, force=False)
        except Exception as exc:
            with self._lock:
                job.status = "failed"
                job.finished_at = utc_now()
                job.error = f"{type(exc).__name__}: {exc}"
        finally:
            # 5) Guaranteed final sync on exit/failure/stop so zero state is ever lost
            self._sync_artifacts_to_r2(job, force=True)

    def get_status(self, job_id: str) -> dict[str, Any]:
        clean = validate_job_id(job_id)
        with self._lock:
            job = self._jobs.get(clean)
        if job is None:
            raise JobNotFoundError(clean)

        data = job.to_status_dict()
        for fname, field_key in (
            ("state.json", "state"),
            ("summary.json", "summary"),
            ("scoreboard.json", "scoreboard"),
        ):
            p = job.run_dir / fname
            if p.is_file():
                try:
                    data[field_key] = json.loads(p.read_text(encoding="utf-8"))
                except json.JSONDecodeError:
                    pass
        data["has_plan"] = (job.run_dir / "plan.json").is_file()
        log_path = job.run_dir / "stdout.log"
        if log_path.is_file():
            lines = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
            data["log_tail"] = lines[-20:]
        return data

    def get_events(self, job_id: str, *, tail: int = 100) -> dict[str, Any]:
        clean = validate_job_id(job_id)
        tail = max(1, min(int(tail), 2000))
        with self._lock:
            job = self._jobs.get(clean)
        if job is None:
            raise JobNotFoundError(clean)

        for candidate in ("events.jsonl", "metrics.jsonl", "results.jsonl"):
            p = job.run_dir / candidate
            if p.is_file():
                lines = [ln for ln in p.read_text(encoding="utf-8").splitlines() if ln.strip()]
                sliced = lines[-tail:]
                parsed: list[Any] = []
                for ln in sliced:
                    try:
                        parsed.append(json.loads(ln))
                    except json.JSONDecodeError:
                        parsed.append({"raw": ln})
                return {
                    "job_id": clean,
                    "source_file": candidate,
                    "total_lines": len(lines),
                    "count": len(parsed),
                    "events": parsed,
                }
        return {
            "job_id": clean,
            "source_file": None,
            "total_lines": 0,
            "count": 0,
            "events": [],
        }

    def stop_job(self, job_id: str, *, grace_s: float = 10.0) -> dict[str, Any]:
        clean = validate_job_id(job_id)
        with self._lock:
            job = self._jobs.get(clean)
            if job is None:
                raise JobNotFoundError(clean)
            job.stop_requested = True
            proc = job.process

        if proc is not None and proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            except PermissionError:
                proc.terminate()
            try:
                proc.wait(timeout=grace_s)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                except PermissionError:
                    proc.kill()
                proc.wait(timeout=5.0)

        if job.thread is not None and job.thread.is_alive():
            job.thread.join(timeout=max(2.0, grace_s))

        self._sync_artifacts_to_r2(job, force=True)
        return job.to_status_dict()

    def stop_all_active(self, grace_s: float = 8.0) -> None:
        with self._lock:
            active_ids = [
                jid
                for jid, j in self._jobs.items()
                if j.status in ("starting", "downloading_dataset", "running")
            ]
        for jid in active_ids:
            try:
                self.stop_job(jid, grace_s=grace_s)
            except Exception:
                pass


# ---------------------------------------------------------------------------
# Stdlib ThreadingHTTPServer
# ---------------------------------------------------------------------------

def make_http_server(
    manager: JobManager,
    *,
    host: str = "0.0.0.0",
    port: int = 8080,
) -> ThreadingHTTPServer:
    class RunnerHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt: str, *args: Any) -> None:
            # Structured stdout logging for Cloudflare Containers observability
            print(
                json.dumps(
                    {
                        "time": utc_now(),
                        "client": self.address_string(),
                        "msg": fmt % args,
                    }
                ),
                flush=True,
            )

        def _send_json(self, status: int, body: Any) -> None:
            raw = (json.dumps(body, ensure_ascii=False) + "\n").encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(raw)

        def _read_json_body(self) -> dict[str, Any]:
            length = int(self.headers.get("Content-Length", "0") or "0")
            if length <= 0:
                return {}
            if length > 2 * 1024 * 1024:
                raise ValidationError("Request body exceeds 2 MiB limit")
            raw = self.rfile.read(length)
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                raise ValidationError(f"Invalid JSON body: {exc}") from exc
            if not isinstance(parsed, dict):
                raise ValidationError("JSON body must be an object")
            return parsed

        def do_GET(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path.rstrip("/") or "/"

            if path == "/health":
                self._send_json(HTTPStatus.OK, manager.health())
                return

            m = re.match(r"^/jobs/([^/]+)/(status|events)$", path)
            if not m:
                self._send_json(HTTPStatus.NOT_FOUND, {"error": "not_found", "path": path})
                return

            job_id = unquote(m.group(1))
            action = m.group(2)
            try:
                if action == "status":
                    self._send_json(HTTPStatus.OK, manager.get_status(job_id))
                    return
                qs = parse_qs(parsed.query)
                tail_raw = qs.get("tail", ["100"])[0]
                try:
                    tail = int(tail_raw)
                except ValueError:
                    tail = 100
                self._send_json(HTTPStatus.OK, manager.get_events(job_id, tail=tail))
            except ValidationError as exc:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": "validation_error", "message": str(exc)})
            except JobNotFoundError:
                self._send_json(HTTPStatus.NOT_FOUND, {"error": "job_not_found", "job_id": job_id})

        def do_POST(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path.rstrip("/") or "/"

            if path == "/jobs/start":
                try:
                    payload = self._read_json_body()
                    result = manager.start_job(payload)
                    self._send_json(HTTPStatus.ACCEPTED, result)
                except ValidationError as exc:
                    self._send_json(HTTPStatus.BAD_REQUEST, {"error": "validation_error", "message": str(exc)})
                except JobConflictError as exc:
                    self._send_json(HTTPStatus.CONFLICT, {"error": "job_conflict", "message": str(exc)})
                return

            m = re.match(r"^/jobs/([^/]+)/stop$", path)
            if m:
                job_id = unquote(m.group(1))
                try:
                    payload = self._read_json_body()
                    grace_s = (
                        _as_float(payload["grace_s"], "grace_s", min_value=0.1, max_value=60.0)
                        if "grace_s" in payload
                        else 10.0
                    )
                    result = manager.stop_job(job_id, grace_s=grace_s)
                    self._send_json(HTTPStatus.OK, result)
                except ValidationError as exc:
                    self._send_json(HTTPStatus.BAD_REQUEST, {"error": "validation_error", "message": str(exc)})
                except JobNotFoundError:
                    self._send_json(HTTPStatus.NOT_FOUND, {"error": "job_not_found", "job_id": job_id})
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"error": "not_found", "path": path})

    return ThreadingHTTPServer((host, port), RunnerHandler)


def main() -> int:
    cfg = RunnerConfig.from_env()
    cfg.data_dir.mkdir(parents=True, exist_ok=True)
    cfg.runs_dir.mkdir(parents=True, exist_ok=True)

    manager = JobManager(cfg)
    server = make_http_server(manager, host=cfg.host, port=cfg.port)

    def _handle_signal(signum: int, _frame: Any) -> None:
        print(
            json.dumps({"time": utc_now(), "event": "signal_received", "signal": signum}),
            flush=True,
        )
        manager.stop_all_active(grace_s=8.0)
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _handle_signal)
    signal.signal(signal.SIGINT, _handle_signal)

    print(
        json.dumps(
            {
                "time": utc_now(),
                "event": "server_listening",
                "host": cfg.host,
                "port": cfg.port,
                "r2_configured": cfg.r2_configured,
                "r2_bucket": cfg.r2_bucket,
                "sync_interval_s": cfg.sync_interval_s,
            }
        ),
        flush=True,
    )
    try:
        server.serve_forever()
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
