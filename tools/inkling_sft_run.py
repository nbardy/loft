#!/usr/bin/env python3
"""Two-stage context-tiered Inkling SFT planner, trainer, and evaluator for Loft.

Reads prepared.jsonl (schema_version: loft.inkling.prepared.v1) with a streaming
byte-offset index so full token/mask arrays are never held in RAM simultaneously.

Subcommands:
  plan       Local-only dry run (zero network calls). Writes <out-dir>/plan.json
             and prints exact bucket, token, step, 2-stage vs flat-256K cost,
             and savings breakdown.
  train      Executes SFT via Tinker SDK. Requires --execute; paid runs also
             require --allow-paid and --budget-usd >= planned total cost.
             Supports --resume from <out-dir>/state.json.
  eval-only  Scores an existing Tinker checkpoint on the deterministic val split.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import random
import sys
import time
from typing import Any, BinaryIO, Sequence

# ---------------------------------------------------------------------------
# Verified Tinker SDK (0.43.0) models & pricing (USD per 1M tokens)
# https://tinker-docs.thinkingmachines.ai/tinker/models/models_and_pricing/
# ---------------------------------------------------------------------------

CTX_64K = 65_536
CTX_256K = 262_144
SMOKE_MAX_TOKENS = 16_384
MICROUSD_PER_USD = 1_000_000

OPTIMIZERS: tuple[str, ...] = ("dimuon", "adamw")
LR_SCHEDULES: tuple[str, ...] = ("linear", "cosine")
PRESETS: tuple[str, ...] = ("smoke-free", "pilot", "loft-core", "loft-focused", "full-clean")

DEFAULT_LR_BY_OPTIMIZER: dict[str, float] = {
    # Tinker docs: Dimuon ~15x AdamW; 1.2e-3 calibrated for ~10-12 seqs/step.
    "dimuon": 1.2e-3,
    # hyperparam_utils.get_lr("thinkingmachines/Inkling-2-Small") = 4.275e-4 * sqrt(12/128).
    "adamw": 1.3e-4,
}
DEFAULT_MAX_BATCH_TOKENS_64K = 393_216
DEFAULT_MAX_BATCH_TOKENS_256K = 524_288
SMOKE_MAX_BATCH_TOKENS_64K = 65_536
DEFAULT_MAX_SEQS_64K = 32
DEFAULT_MAX_SEQS_256K = 16

MODEL_SPECS: dict[str, dict[str, Any]] = {
    "thinkingmachines/Inkling-2-Small": {
        "context_limit": CTX_64K,
        "train_usd_per_1m": 1.50,
        "prefill_usd_per_1m": 0.30,
        "cached_prefill_usd_per_1m": 0.03,
        "sample_usd_per_1m": 1.00,
        "model_64k": "thinkingmachines/Inkling-2-Small",
        "model_256k": "thinkingmachines/Inkling-2-Small:peft:262144",
    },
    "thinkingmachines/Inkling-2-Small:peft:262144": {
        "context_limit": CTX_256K,
        "train_usd_per_1m": 3.00,
        "prefill_usd_per_1m": 0.30,
        "cached_prefill_usd_per_1m": 0.03,
        "sample_usd_per_1m": 1.00,
        "model_64k": "thinkingmachines/Inkling-2-Small",
        "model_256k": "thinkingmachines/Inkling-2-Small:peft:262144",
    },
    "thinkingmachines/Inkling-2-Mini": {
        "context_limit": CTX_64K,
        "train_usd_per_1m": 0.75,
        "prefill_usd_per_1m": 0.15,
        "cached_prefill_usd_per_1m": 0.015,
        "sample_usd_per_1m": 0.50,
        "model_64k": "thinkingmachines/Inkling-2-Mini",
        "model_256k": "thinkingmachines/Inkling-2-Mini:peft:262144",
    },
    "thinkingmachines/Inkling-2-Mini:peft:262144": {
        "context_limit": CTX_256K,
        "train_usd_per_1m": 1.50,
        "prefill_usd_per_1m": 0.15,
        "cached_prefill_usd_per_1m": 0.015,
        "sample_usd_per_1m": 0.50,
        "model_64k": "thinkingmachines/Inkling-2-Mini",
        "model_256k": "thinkingmachines/Inkling-2-Mini:peft:262144",
    },
    "thinkingmachines/Inkling-2-Mini:peft:65536:free": {
        "context_limit": CTX_64K,
        "train_usd_per_1m": 0.0,
        "prefill_usd_per_1m": 0.0,
        "cached_prefill_usd_per_1m": 0.0,
        "sample_usd_per_1m": 0.0,
        "model_64k": "thinkingmachines/Inkling-2-Mini:peft:65536:free",
        "model_256k": "thinkingmachines/Inkling-2-Mini:peft:65536:free",
    },
}

BUCKETS: tuple[str, ...] = (
    "1_gold_tinker_rollouts_loft",
    "2a_local_loft_rollouts_serenity",
    "2b_local_loft_opus",
    "2c_local_codex_loft",
    "3a_local_codex_3d_sim",
    "3b_local_agy_neon",
    "4_hf_3d_video",
    "5a_hf_larrisx_opus_halo",
    "5b_hf_frontier_general",
)

# Priority order for val bucket coverage so flagship Loft buckets are always represented.
VAL_BUCKET_PRIORITY: tuple[str, ...] = (
    "1_gold_tinker_rollouts_loft",
    "2a_local_loft_rollouts_serenity",
    "2b_local_loft_opus",
    "2c_local_codex_loft",
    "3b_local_agy_neon",
    "4_hf_3d_video",
    "3a_local_codex_3d_sim",
    "5b_hf_frontier_general",
    "5a_hf_larrisx_opus_halo",
)

DEFAULT_PREPARED = Path("out/dataset/loft-traces-v1/train-v1-prepared/prepared.jsonl")


# ---------------------------------------------------------------------------
# Data structures
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class RowMeta:
    row_index: int
    byte_offset: int
    key: str
    source_file: str
    source_model: str
    source_spec_id: str
    source_study_id: str
    quality_label: str
    model_label: str
    token_count: int
    trained_tokens: int
    overlap_masked_tokens: int
    bucket: str
    group_id: str


@dataclass(frozen=True)
class SequencePayload:
    meta: RowMeta
    tokens: list[int]
    mask: list[int]


@dataclass(frozen=True)
class BucketMixRule:
    le64_frac: float = 1.0
    gt64_frac: float = 1.0
    upsample: int = 1


@dataclass(frozen=True)
class PresetSpec:
    name: str
    default_model: str
    two_stage: bool
    drop_larrisx: bool
    bucket_rules: dict[str, BucketMixRule]
    default_max_steps: int | None = None
    default_eval_every: int = 100
    default_save_every: int = 25
    default_rank: int = 64
    default_max_batch_tokens_64k: int = DEFAULT_MAX_BATCH_TOKENS_64K
    default_max_batch_tokens_256k: int = DEFAULT_MAX_BATCH_TOKENS_256K
    default_max_seqs_64k: int = DEFAULT_MAX_SEQS_64K
    default_max_seqs_256k: int = DEFAULT_MAX_SEQS_256K
    is_smoke_free: bool = False


def build_preset(name: str, *, include_larrisx: bool = False, gold_loft_upsample: int = 2) -> PresetSpec:
    if gold_loft_upsample < 1:
        raise ValueError(f"gold_loft_upsample must be >= 1, got {gold_loft_upsample}")
    larrisx_rule = BucketMixRule(1.0, 1.0, 1) if include_larrisx else BucketMixRule(0.0, 0.0, 1)

    if name == "smoke-free":
        return PresetSpec(
            name="smoke-free",
            default_model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
            two_stage=False,
            drop_larrisx=not include_larrisx,
            bucket_rules={b: BucketMixRule(1.0, 0.0, 1) for b in BUCKETS},
            default_max_steps=2,
            default_eval_every=2,
            default_save_every=2,
            default_rank=32,
            default_max_batch_tokens_64k=SMOKE_MAX_BATCH_TOKENS_64K,
            default_max_batch_tokens_256k=SMOKE_MAX_BATCH_TOKENS_64K,
            default_max_seqs_64k=2,
            default_max_seqs_256k=2,
            is_smoke_free=True,
        )
    if name == "pilot":
        return PresetSpec(
            name="pilot",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            drop_larrisx=not include_larrisx,
            bucket_rules={
                "1_gold_tinker_rollouts_loft": BucketMixRule(1.0, 1.0, gold_loft_upsample),
                "2a_local_loft_rollouts_serenity": BucketMixRule(1.0, 1.0, 1),
                "2b_local_loft_opus": BucketMixRule(0.25, 0.25, 1),
                "2c_local_codex_loft": BucketMixRule(0.50, 0.50, 1),
                "3a_local_codex_3d_sim": BucketMixRule(0.25, 0.25, 1),
                "3b_local_agy_neon": BucketMixRule(1.0, 0.50, 1),
                "4_hf_3d_video": BucketMixRule(1.0, 1.0, 1),
                "5a_hf_larrisx_opus_halo": larrisx_rule,
                "5b_hf_frontier_general": BucketMixRule(0.25, 0.25, 1),
            },
            default_eval_every=100,
            default_save_every=25,
        )
    if name == "loft-core":
        return PresetSpec(
            name="loft-core",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            drop_larrisx=not include_larrisx,
            bucket_rules={
                "1_gold_tinker_rollouts_loft": BucketMixRule(1.0, 1.0, gold_loft_upsample),
                "2a_local_loft_rollouts_serenity": BucketMixRule(1.0, 1.0, 1),
                "2b_local_loft_opus": BucketMixRule(0.0, 0.0, 1),
                "2c_local_codex_loft": BucketMixRule(1.0, 1.0, 1),
                "3a_local_codex_3d_sim": BucketMixRule(0.20, 0.20, 1),
                "3b_local_agy_neon": BucketMixRule(1.0, 1.0, 1),
                "4_hf_3d_video": BucketMixRule(1.0, 1.0, 1),
                "5a_hf_larrisx_opus_halo": larrisx_rule,
                "5b_hf_frontier_general": BucketMixRule(0.20, 0.20, 1),
            },
            default_eval_every=100,
            default_save_every=25,
        )
    if name == "loft-focused":
        return PresetSpec(
            name="loft-focused",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            drop_larrisx=not include_larrisx,
            bucket_rules={
                "1_gold_tinker_rollouts_loft": BucketMixRule(1.0, 1.0, gold_loft_upsample),
                "2a_local_loft_rollouts_serenity": BucketMixRule(1.0, 1.0, 1),
                "2b_local_loft_opus": BucketMixRule(1.0, 1.0, 1),
                "2c_local_codex_loft": BucketMixRule(1.0, 1.0, 1),
                "3a_local_codex_3d_sim": BucketMixRule(0.40, 0.40, 1),
                "3b_local_agy_neon": BucketMixRule(1.0, 1.0, 1),
                "4_hf_3d_video": BucketMixRule(1.0, 1.0, 1),
                "5a_hf_larrisx_opus_halo": larrisx_rule,
                "5b_hf_frontier_general": BucketMixRule(0.40, 0.40, 1),
            },
            default_eval_every=100,
            default_save_every=25,
        )
    if name == "full-clean":
        return PresetSpec(
            name="full-clean",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            drop_larrisx=not include_larrisx,
            bucket_rules={
                "1_gold_tinker_rollouts_loft": BucketMixRule(1.0, 1.0, gold_loft_upsample),
                "2a_local_loft_rollouts_serenity": BucketMixRule(1.0, 1.0, 1),
                "2b_local_loft_opus": BucketMixRule(1.0, 1.0, 1),
                "2c_local_codex_loft": BucketMixRule(1.0, 1.0, 1),
                "3a_local_codex_3d_sim": BucketMixRule(1.0, 1.0, 1),
                "3b_local_agy_neon": BucketMixRule(1.0, 1.0, 1),
                "4_hf_3d_video": BucketMixRule(1.0, 1.0, 1),
                "5a_hf_larrisx_opus_halo": larrisx_rule,
                "5b_hf_frontier_general": BucketMixRule(1.0, 1.0, 1),
            },
            default_eval_every=100,
            default_save_every=25,
        )
    raise ValueError(f"Unknown preset: {name}")


# ---------------------------------------------------------------------------
# Pricing & deterministic helpers
# ---------------------------------------------------------------------------

def get_model_spec(model: str) -> dict[str, Any]:
    try:
        return MODEL_SPECS[model]
    except KeyError as exc:
        raise ValueError(
            f"Unknown Tinker model '{model}'. Supported: {', '.join(sorted(MODEL_SPECS))}"
        ) from exc


def resolve_stage_models(base_model: str, two_stage: bool) -> tuple[str, str]:
    spec = get_model_spec(base_model)
    if two_stage:
        if spec["model_64k"] == spec["model_256k"]:
            raise ValueError(
                f"Model '{base_model}' does not have a 256K tier; pass --no-two-stage."
            )
        return spec["model_64k"], spec["model_256k"]
    return base_model, base_model


def tokens_to_microusd(tokens: int, usd_per_1m: float) -> int:
    """Conservative integer microdollar cost (1 USD = 1_000_000 microusd).

    Since 1 USD/1M tokens == 1 microdollar/token, tokens * usd_per_1m is
    exact microdollars before ceiling.
    """
    if tokens < 0 or usd_per_1m < 0 or not math.isfinite(usd_per_1m):
        raise ValueError(f"Invalid billing inputs: tokens={tokens}, rate={usd_per_1m}")
    if tokens == 0 or usd_per_1m == 0.0:
        return 0
    return int(math.ceil(tokens * usd_per_1m - 1e-12))


def train_cost_microusd(tokens: int, model: str) -> int:
    rate = float(get_model_spec(model)["train_usd_per_1m"])
    return tokens_to_microusd(tokens, rate)


def microusd_to_usd(microusd: int) -> float:
    return microusd / MICROUSD_PER_USD


def stable_hash(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def write_json_atomic(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(path)


# ---------------------------------------------------------------------------
# 9-bucket classifier & streaming byte-offset indexer
# ---------------------------------------------------------------------------

def classify_bucket(source_file: str, source_study_id: str, first_system_msg: str = "") -> str:
    sf = source_file or ""
    st = source_study_id or ""
    sfl = sf.lower()
    stl = st.lower()

    if st.startswith("tinker_") or "out/tinker_rollouts" in sf:
        return "1_gold_tinker_rollouts_loft"
    if "out/rollouts" in sf or "serenity" in stl or "serenity" in sfl:
        return "2a_local_loft_rollouts_serenity"
    if st.startswith("local_opus_"):
        return "2b_local_loft_opus"
    if ".codex/sessions" in sf:
        if "/Users/nicholasbardy/git/loft" in first_system_msg or "scenes/" in first_system_msg:
            return "2c_local_codex_loft"
        return "3a_local_codex_3d_sim"
    if "Antigravity" in sf or "antigravity" in sfl:
        return "3b_local_agy_neon"
    if any(needle in sfl or needle in stl for needle in ("pixelworld", "pelican", "blender", "oneshot-3d")):
        return "4_hf_3d_video"
    if "larrisx" in sfl or "larrisx" in stl or "halo" in sfl or "halo" in stl:
        return "5a_hf_larrisx_opus_halo"
    return "5b_hf_frontier_general"


def _extract_first_system_msg_from_bytes(line: bytes) -> str:
    """Decode only the first 1-2 message objects after `"messages": [` without parsing tokens/mask."""
    marker = b'"messages": ['
    idx = line.find(marker)
    if idx == -1:
        marker = b'"messages":['
        idx = line.find(marker)
    if idx == -1:
        return ""
    decoder = json.JSONDecoder()
    pos = idx + len(marker)
    # Inspect up to the first 2 messages in case a tiny wrapper precedes system.
    tail = line[pos : pos + 262_144].decode("utf-8", errors="replace")
    cur = 0
    for _ in range(2):
        while cur < len(tail) and tail[cur] in " \t\r\n,":
            cur += 1
        if cur >= len(tail) or tail[cur] != "{":
            break
        try:
            obj, end = decoder.raw_decode(tail, cur)
        except json.JSONDecodeError:
            break
        cur = end
        if isinstance(obj, dict) and obj.get("role") == "system":
            return str(obj.get("content") or "")
    return ""


def _parse_metadata_line(line: bytes) -> tuple[dict[str, Any], str]:
    """Parse scalar metadata without deserializing huge `tokens`/`mask` arrays when possible."""
    tok_marker = line.find(b', "tokens":')
    if tok_marker == -1:
        tok_marker = line.find(b',"tokens":')
    if tok_marker != -1:
        try:
            meta = json.loads(line[:tok_marker] + b"}")
            sf = str(meta.get("source_file") or "")
            first_sys = _extract_first_system_msg_from_bytes(line) if ".codex/sessions" in sf else ""
            return meta, first_sys
        except json.JSONDecodeError:
            pass

    # General fallback when keys are in arbitrary order (e.g., synthetic fixtures).
    rec = json.loads(line)
    first_sys = ""
    for m in (rec.get("messages") or [])[:2]:
        if isinstance(m, dict) and m.get("role") == "system":
            first_sys = str(m.get("content") or "")
            break
    meta = {k: v for k, v in rec.items() if k not in ("tokens", "mask", "messages")}
    return meta, first_sys


def index_prepared_jsonl(path: Path) -> list[RowMeta]:
    """Single-pass streaming byte-offset index of prepared.jsonl (never retains tokens/mask)."""
    if not path.exists():
        raise FileNotFoundError(f"Prepared JSONL not found: {path}")
    rows: list[RowMeta] = []
    with path.open("rb") as fh:
        row_index = 0
        while True:
            offset = fh.tell()
            line = fh.readline()
            if not line:
                break
            if not line.strip():
                continue
            meta, first_sys = _parse_metadata_line(line)
            schema = meta.get("schema_version")
            if schema is not None and schema != "loft.inkling.prepared.v1":
                raise ValueError(f"Unsupported schema_version at row {row_index}: {schema}")
            key = str(meta.get("key") or "")
            if not key:
                raise ValueError(f"Missing key at row {row_index}")
            token_count = int(meta["token_count"])
            trained_tokens = int(meta["trained_tokens"])
            if token_count < 2 or trained_tokens <= 0:
                raise ValueError(
                    f"Invalid token/trained counts at row {row_index} ({key}): "
                    f"token_count={token_count}, trained_tokens={trained_tokens}"
                )
            sf = str(meta.get("source_file") or "")
            st = str(meta.get("source_study_id") or "")
            bucket = classify_bucket(sf, st, first_sys)
            group_id = st or sf or key
            rows.append(
                RowMeta(
                    row_index=row_index,
                    byte_offset=offset,
                    key=key,
                    source_file=sf,
                    source_model=str(meta.get("source_model") or "unknown"),
                    source_spec_id=str(meta.get("source_spec_id") or ""),
                    source_study_id=st,
                    quality_label=str(meta.get("quality_label") or ""),
                    model_label=str(meta.get("model_label") or ""),
                    token_count=token_count,
                    trained_tokens=trained_tokens,
                    overlap_masked_tokens=int(meta.get("overlap_masked_tokens") or 0),
                    bucket=bucket,
                    group_id=group_id,
                )
            )
            row_index += 1
    return rows


def load_row_payload(fh: BinaryIO, meta: RowMeta) -> SequencePayload:
    """Seek directly to meta.byte_offset and validate tokens/mask for one minibatch row."""
    fh.seek(meta.byte_offset)
    raw = fh.readline()
    if not raw:
        raise ValueError(f"EOF at offset {meta.byte_offset} for key {meta.key}")
    rec = json.loads(raw)
    if str(rec.get("key") or "") != meta.key:
        raise ValueError(f"Key mismatch at offset {meta.byte_offset}: expected {meta.key}, got {rec.get('key')}")
    tokens = rec.get("tokens")
    mask = rec.get("mask")
    if not isinstance(tokens, list) or not isinstance(mask, list):
        raise ValueError(f"Row {meta.key} missing tokens/mask lists")
    if len(tokens) != meta.token_count or len(mask) != meta.token_count:
        raise ValueError(
            f"Row {meta.key} length mismatch: tokens={len(tokens)}, mask={len(mask)}, meta={meta.token_count}"
        )
    if any(m not in (0, 1) for m in mask):
        raise ValueError(f"Row {meta.key} contains non-binary mask values")
    trained = sum(mask[1:])
    if trained <= 0 or trained != meta.trained_tokens:
        raise ValueError(
            f"Row {meta.key} trained_tokens mismatch: sum(mask[1:])={trained}, meta={meta.trained_tokens}"
        )
    return SequencePayload(meta=meta, tokens=tokens, mask=mask)


# ---------------------------------------------------------------------------
# Zero-leakage grouped train/val split & preset mix sampling
# ---------------------------------------------------------------------------

def _is_model_family(source_model: str, family: str) -> bool:
    sm = source_model.lower()
    if family == "neon":
        return "neon" in sm
    if family == "astra":
        return "astra" in sm
    return family in sm


def select_smoke_free_split(
    rows: Sequence[RowMeta],
    *,
    seed: int = 3407,
    max_tokens: int = SMOKE_MAX_TOKENS,
) -> tuple[list[RowMeta], list[RowMeta]]:
    """Select 4 short <=16K train rows (Loft + Neon + Astra) and 2 disjoint-group val rows."""
    short = [r for r in rows if r.token_count <= max_tokens and r.bucket != "5a_hf_larrisx_opus_halo"]
    if len(short) < 6:
        short = [r for r in rows if r.token_count <= max_tokens]
    if len(short) < 2:
        raise ValueError(f"smoke-free requires at least 2 rows <= {max_tokens} tokens, found {len(short)}")

    ordered = sorted(short, key=lambda r: (r.token_count, stable_hash(f"{seed}:smoke:{r.key}")))

    train: list[RowMeta] = []
    used_keys: set[str] = set()
    train_groups: set[str] = set()

    def pick_first(predicate) -> RowMeta | None:
        for r in ordered:
            if r.key in used_keys:
                continue
            if predicate(r):
                used_keys.add(r.key)
                train_groups.add(r.group_id)
                train.append(r)
                return r
        return None

    # Ensure Loft + Neon + Astra coverage in the 4 train rows.
    pick_first(lambda r: r.bucket in ("1_gold_tinker_rollouts_loft", "2a_local_loft_rollouts_serenity"))
    pick_first(lambda r: r.bucket in ("1_gold_tinker_rollouts_loft", "2a_local_loft_rollouts_serenity") and r.group_id not in train_groups)
    pick_first(lambda r: _is_model_family(r.source_model, "astra") and r.group_id not in train_groups)
    pick_first(lambda r: _is_model_family(r.source_model, "neon") and r.group_id not in train_groups)
    while len(train) < min(4, max(1, len(ordered) - 2)):
        if pick_first(lambda r: r.group_id not in train_groups) is None:
            if pick_first(lambda _r: True) is None:
                break

    # Pick 2 short val rows strictly disjoint in group_id from train.
    val: list[RowMeta] = []
    val_groups: set[str] = set()
    for predicate in (
        lambda r: r.group_id not in train_groups and r.bucket in ("1_gold_tinker_rollouts_loft", "2a_local_loft_rollouts_serenity", "3b_local_agy_neon"),
        lambda r: r.group_id not in train_groups and _is_model_family(r.source_model, "astra"),
        lambda r: r.group_id not in train_groups,
    ):
        for r in ordered:
            if len(val) >= 2:
                break
            if r.key in used_keys or r.group_id in train_groups or r.group_id in val_groups:
                continue
            if predicate(r):
                used_keys.add(r.key)
                val_groups.add(r.group_id)
                val.append(r)
        if len(val) >= 2:
            break

    if {r.group_id for r in train} & {r.group_id for r in val}:
        raise AssertionError("Group leakage detected in smoke-free split")
    return train, val


def split_train_val_grouped(
    rows: Sequence[RowMeta],
    *,
    val_frac: float = 0.04,
    max_val_rows: int = 24,
    seed: int = 3407,
) -> tuple[list[RowMeta], list[RowMeta]]:
    """Zero-leakage grouped train/val split.

    All rows sharing a `group_id` are assigned atomically to either train or val.
    Deterministic hash-ordered selection guarantees:
      - zero overlap between train and val `group_id` sets,
      - >= 1 val group for every included bucket that has >= 3 groups (subject to max_val_rows),
      - total val rows <= max_val_rows.
    """
    if not 0.0 <= val_frac < 0.5:
        raise ValueError(f"val_frac must be in [0, 0.5), got {val_frac}")
    if max_val_rows < 0:
        raise ValueError(f"max_val_rows must be >= 0, got {max_val_rows}")
    if max_val_rows == 0 or val_frac == 0.0 or not rows:
        return list(rows), []

    # Group strictly by group_id so even cross-bucket duplicate group_ids never leak.
    by_group: dict[str, list[RowMeta]] = defaultdict(list)
    for r in rows:
        by_group[r.group_id].append(r)

    # Assign each group its primary bucket (deterministic majority / first priority).
    bucket_groups: dict[str, list[str]] = defaultdict(list)
    for gid, g_rows in by_group.items():
        primary_bucket = Counter(r.bucket for r in g_rows).most_common(1)[0][0]
        bucket_groups[primary_bucket].append(gid)

    # Deterministically sort groups within each bucket; prefer compact groups when fitting max_val_rows.
    for bucket, gids in bucket_groups.items():
        gids.sort(key=lambda gid: stable_hash(f"{seed}:val:{bucket}:{gid}"))

    val_gids: set[str] = set()
    val_count = 0
    bucket_val_groups: Counter[str] = Counter()

    eligible_buckets = [
        b for b in VAL_BUCKET_PRIORITY if len(bucket_groups.get(b, [])) >= 3
    ]
    # Also include any unexpected bucket name deterministically.
    for b in sorted(bucket_groups):
        if b not in eligible_buckets and len(bucket_groups[b]) >= 3:
            eligible_buckets.append(b)

    # Pass 1: guarantee >= 1 val group per eligible bucket where a fitting group exists.
    # Prefer compact <=64K groups so Stage A & B validation forward costs stay lean,
    # while allowing up to 2 >64K groups overall so Stage B still scores long-context NLL.
    per_bucket_soft_cap = max(2, max_val_rows // max(1, len(eligible_buckets)))
    max_long_val_rows = 2
    long_val_count = 0

    def _group_long_rows(gid: str) -> int:
        return sum(1 for r in by_group[gid] if r.token_count > CTX_64K)

    for bucket in eligible_buckets:
        gids = bucket_groups[bucket]
        # Order: compact <=64K groups first, then compact >64K groups, then larger groups.
        candidates = sorted(
            [gid for gid in gids if gid not in val_gids],
            key=lambda gid: (
                0 if len(by_group[gid]) <= per_bucket_soft_cap else 1,
                0 if _group_long_rows(gid) == 0 else 1,
                stable_hash(f"{seed}:val:{bucket}:{gid}"),
            ),
        )
        for gid in candidates:
            n_rows = len(by_group[gid])
            n_long = _group_long_rows(gid)
            if val_count + n_rows <= max_val_rows:
                val_gids.add(gid)
                val_count += n_rows
                long_val_count += n_long
                bucket_val_groups[bucket] += 1
                break

    # Ensure at least 1-2 >64K validation rows exist (if available in eligible buckets)
    # so Stage B measures long-context generalization without blowing up val forward cost.
    for bucket in eligible_buckets:
        if long_val_count >= max_long_val_rows or val_count >= max_val_rows:
            break
        gids = bucket_groups[bucket]
        if len(gids) - bucket_val_groups[bucket] <= 2:
            continue
        for gid in gids:
            if gid in val_gids:
                continue
            n_rows = len(by_group[gid])
            n_long = _group_long_rows(gid)
            if n_long > 0 and long_val_count + n_long <= max_long_val_rows and val_count + n_rows <= max_val_rows:
                val_gids.add(gid)
                val_count += n_rows
                long_val_count += n_long
                bucket_val_groups[bucket] += 1
                break

    # Pass 2: fill additional val groups up to round(n_groups * val_frac) per bucket,
    # keeping at least 2 groups in train, capping >64K rows for cost control, and staying <= max_val_rows.
    for bucket in eligible_buckets:
        gids = bucket_groups[bucket]
        target_groups = max(1, round(len(gids) * val_frac))
        max_allowed = len(gids) - 2
        target_groups = min(target_groups, max_allowed)
        if bucket_val_groups[bucket] >= target_groups:
            continue
        ordered_fill = sorted(
            [gid for gid in gids if gid not in val_gids],
            key=lambda gid: (
                0 if _group_long_rows(gid) == 0 else 1,
                stable_hash(f"{seed}:val:{bucket}:{gid}"),
            ),
        )
        for gid in ordered_fill:
            if bucket_val_groups[bucket] >= target_groups or val_count >= max_val_rows:
                break
            n_rows = len(by_group[gid])
            n_long = _group_long_rows(gid)
            if n_long > 0 and long_val_count + n_long > max_long_val_rows:
                continue
            if val_count + n_rows <= max_val_rows:
                val_gids.add(gid)
                val_count += n_rows
                long_val_count += n_long
                bucket_val_groups[bucket] += 1

    train_rows = [r for r in rows if r.group_id not in val_gids]
    val_rows = [r for r in rows if r.group_id in val_gids]

    leaked = {r.group_id for r in train_rows} & {r.group_id for r in val_rows}
    if leaked:
        raise AssertionError(f"Zero-leakage invariant violated for groups: {sorted(leaked)[:5]}")
    if len(val_rows) > max_val_rows:
        raise AssertionError(f"Val rows {len(val_rows)} exceeded max_val_rows {max_val_rows}")
    return train_rows, val_rows


def _stratified_subsample(rows: Sequence[RowMeta], frac: float, seed: int, tag: str) -> list[RowMeta]:
    if frac <= 0.0 or not rows:
        return []
    if frac >= 1.0:
        return list(rows)
    by_model: dict[str, list[RowMeta]] = defaultdict(list)
    for r in rows:
        by_model[r.source_model].append(r)

    target_total = max(1, int(round(len(rows) * frac)))
    selected: list[RowMeta] = []
    remainders: list[tuple[float, str, RowMeta]] = []
    for sm in sorted(by_model):
        group = sorted(by_model[sm], key=lambda r: stable_hash(f"{seed}:{tag}:{r.key}"))
        exact = len(group) * frac
        take = int(math.floor(exact))
        selected.extend(group[:take])
        if take < len(group):
            remainders.append((exact - take, stable_hash(f"{seed}:rem:{tag}:{sm}"), group[take]))

    # Top up largest fractional remainders so exact total matches round(len(rows) * frac).
    remainders.sort(key=lambda t: (-t[0], t[1]))
    need = target_total - len(selected)
    for _, _, row in remainders[: max(0, need)]:
        selected.append(row)

    # If still short (e.g. tiny bucket), draw deterministically from remaining rows.
    if len(selected) < target_total:
        picked = {r.key for r in selected}
        rest = sorted(
            [r for r in rows if r.key not in picked],
            key=lambda r: stable_hash(f"{seed}:fill:{tag}:{r.key}"),
        )
        selected.extend(rest[: target_total - len(selected)])
    return selected


def apply_preset_mix(
    train_pool: Sequence[RowMeta],
    preset: PresetSpec,
    *,
    seed: int = 3407,
) -> list[RowMeta]:
    """Apply per-bucket stratified subsampling (<=64K vs >64K) and upsampling."""
    by_bucket: dict[str, list[RowMeta]] = defaultdict(list)
    for r in train_pool:
        by_bucket[r.bucket].append(r)

    selected: list[RowMeta] = []
    for bucket in BUCKETS:
        b_rows = by_bucket.get(bucket, [])
        if not b_rows:
            continue
        rule = preset.bucket_rules.get(bucket, BucketMixRule(1.0, 1.0, 1))
        le64 = [r for r in b_rows if r.token_count <= CTX_64K]
        gt64 = [r for r in b_rows if r.token_count > CTX_64K]

        kept_le64 = _stratified_subsample(le64, rule.le64_frac, seed, f"{bucket}:le64")
        kept_gt64 = _stratified_subsample(gt64, rule.gt64_frac, seed, f"{bucket}:gt64")
        kept = kept_le64 + kept_gt64
        for _ in range(rule.upsample):
            selected.extend(kept)
    return selected


# ---------------------------------------------------------------------------
# Token-budgeted minibatch packing, LR schedules, and optimizer configs
# ---------------------------------------------------------------------------

def default_lr_for_optimizer(optimizer: str) -> float:
    try:
        return DEFAULT_LR_BY_OPTIMIZER[optimizer]
    except KeyError as exc:
        raise ValueError(
            f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}"
        ) from exc


def build_optimizer_config(optimizer: str, *, tinker_types: Any | None = None) -> Any:
    """Build the Tinker OptimizerConfig for create_lora_training_client / from_state."""
    if optimizer not in OPTIMIZERS:
        raise ValueError(f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}")
    if tinker_types is None:
        from tinker import types as tinker_types
    if optimizer == "dimuon":
        return tinker_types.DimuonOptimizerConfig()
    return tinker_types.AdamOptimizerConfig()


def build_optim_params(
    optimizer: str,
    *,
    learning_rate: float,
    tinker_types: Any | None = None,
) -> Any:
    """Build per-step Tinker optimizer params (DimuonParams or AdamParams)."""
    if optimizer not in OPTIMIZERS:
        raise ValueError(f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}")
    if not math.isfinite(learning_rate) or learning_rate < 0.0:
        raise ValueError(f"Invalid learning_rate: {learning_rate}")
    if tinker_types is None:
        from tinker import types as tinker_types
    if optimizer == "dimuon":
        return tinker_types.DimuonParams(
            learning_rate=learning_rate,
            beta1=0.9,
            grad_clip_norm=0.0,
        )
    return tinker_types.AdamParams(
        learning_rate=learning_rate,
        beta1=0.9,
        beta2=0.95,
        eps=1e-12,
        weight_decay=0.0,
    )


def pack_batches(
    rows: Sequence[RowMeta],
    *,
    max_batch_tokens: int,
    context_limit: int,
    max_seqs_per_batch: int = 16,
) -> list[list[RowMeta]]:
    """Pack rows into token-budgeted minibatches without ever exceeding limits.

    Every row must satisfy `token_count <= context_limit`. Multi-sequence batches
    never exceed `max_batch_tokens` or `max_seqs_per_batch`. A single sequence with
    `max_batch_tokens < token_count <= context_limit` is emitted cleanly as its
    own singleton batch.
    """
    if max_batch_tokens <= 0 or max_seqs_per_batch <= 0:
        raise ValueError("max_batch_tokens and max_seqs_per_batch must be positive")
    for r in rows:
        if r.token_count > context_limit:
            raise ValueError(
                f"Row {r.key} ({r.token_count} tokens) exceeds tier context_limit {context_limit}"
            )

    batches: list[list[RowMeta]] = []
    cur: list[RowMeta] = []
    cur_tokens = 0
    for r in rows:
        if cur and (cur_tokens + r.token_count > max_batch_tokens or len(cur) >= max_seqs_per_batch):
            batches.append(cur)
            cur = []
            cur_tokens = 0
        cur.append(r)
        cur_tokens += r.token_count
        if cur_tokens >= max_batch_tokens or len(cur) >= max_seqs_per_batch:
            batches.append(cur)
            cur = []
            cur_tokens = 0
    if cur:
        batches.append(cur)
    return batches


def scheduled_lr(
    step: int,
    total_steps: int,
    *,
    base_lr: float,
    schedule: str = "linear",
    min_lr_ratio: float = 0.0,
    warmup_steps: int = 0,
) -> float:
    """Linear warmup + linear or cosine decay LR schedule (1-indexed step in 1..total_steps)."""
    if schedule not in LR_SCHEDULES:
        raise ValueError(f"Unsupported lr_schedule '{schedule}'. Supported: {', '.join(LR_SCHEDULES)}")
    if total_steps < 1:
        raise ValueError("total_steps must be >= 1")
    if not 1 <= step <= total_steps:
        raise ValueError(f"step {step} out of range 1..{total_steps}")
    if not math.isfinite(base_lr) or base_lr <= 0:
        raise ValueError(f"Invalid base_lr: {base_lr}")
    if not math.isfinite(min_lr_ratio) or not 0.0 <= min_lr_ratio <= 1.0:
        raise ValueError(f"Invalid min_lr_ratio: {min_lr_ratio}")
    if warmup_steps < 0:
        raise ValueError(f"Invalid warmup_steps: {warmup_steps}")

    if total_steps == 1:
        return base_lr
    effective_warmup = min(warmup_steps, total_steps - 1)
    if effective_warmup > 0 and step <= effective_warmup:
        return base_lr * (step / effective_warmup)
    if effective_warmup == 0:
        progress = (step - 1) / (total_steps - 1)
    else:
        progress = (step - effective_warmup) / max(1, total_steps - effective_warmup)
    progress = min(1.0, max(0.0, progress))
    if schedule == "linear":
        decay = 1.0 - progress
    else:
        decay = 0.5 * (1.0 + math.cos(math.pi * progress))
    return base_lr * (min_lr_ratio + (1.0 - min_lr_ratio) * decay)


def cosine_lr(
    step: int,
    total_steps: int,
    *,
    base_lr: float,
    min_lr_ratio: float = 0.1,
    warmup_steps: int = 0,
) -> float:
    """Linear warmup + cosine decay LR schedule (1-indexed step in 1..total_steps)."""
    return scheduled_lr(
        step,
        total_steps,
        base_lr=base_lr,
        schedule="cosine",
        min_lr_ratio=min_lr_ratio,
        warmup_steps=warmup_steps,
    )


# ---------------------------------------------------------------------------
# Shifted Datum construction & local exact assistant-token NLL
# ---------------------------------------------------------------------------

def build_batch_datum_specs(
    payloads: Sequence[SequencePayload],
    *,
    normalize_by_batch: bool = True,
) -> list[dict[str, Any]]:
    """Construct shifted inputs/targets/weights matching creative/scripts/tinker_data.py."""
    if not payloads:
        raise ValueError("Empty batch")
    divisor = float(sum(p.meta.trained_tokens for p in payloads)) if normalize_by_batch else 1.0
    if divisor <= 0:
        raise ValueError("Batch has zero trained assistant tokens")
    specs: list[dict[str, Any]] = []
    for p in payloads:
        if len(p.tokens) < 2 or len(p.tokens) != len(p.mask):
            raise ValueError(f"Invalid token/mask alignment for {p.meta.key}")
        specs.append(
            {
                "key": p.meta.key,
                "input_tokens": p.tokens[:-1],
                "target_tokens": p.tokens[1:],
                "weights": [m / divisor for m in p.mask[1:]],
                "trained_tokens": p.meta.trained_tokens,
            }
        )
    return specs


def to_tinker_datums(
    payloads: Sequence[SequencePayload],
    *,
    normalize_by_batch: bool = True,
    tinker_mod: Any | None = None,
) -> list[Any]:
    if tinker_mod is None:
        import tinker as tinker_mod

    specs = build_batch_datum_specs(payloads, normalize_by_batch=normalize_by_batch)
    return [
        tinker_mod.Datum(
            model_input=tinker_mod.ModelInput.from_ints(s["input_tokens"]),
            loss_fn_inputs={
                "target_tokens": s["target_tokens"],
                "weights": s["weights"],
            },
        )
        for s in specs
    ]


def compute_assistant_nll(
    payloads: Sequence[SequencePayload],
    logprobs_list: Sequence[Any],
) -> tuple[float, int]:
    """Compute exact assistant-token negative log-likelihood locally.

    Supports both torch.Tensor and plain Python sequences so local tests need no torch.
    """
    if not payloads or len(payloads) != len(logprobs_list):
        raise ValueError("Mismatched payloads and logprobs lengths")
    total_nll = 0.0
    total_tokens = 0
    for payload, lp in zip(payloads, logprobs_list, strict=True):
        expected_len = len(payload.tokens) - 1
        if hasattr(lp, "tolist") and hasattr(lp, "shape"):
            if tuple(lp.shape) != (expected_len,):
                raise ValueError(
                    f"Logprob shape mismatch for {payload.meta.key}: {tuple(lp.shape)} != ({expected_len},)"
                )
            vals = lp.tolist()
        else:
            vals = list(lp)
            if len(vals) != expected_len:
                raise ValueError(
                    f"Logprob length mismatch for {payload.meta.key}: {len(vals)} != {expected_len}"
                )
        mask_shifted = payload.mask[1:]
        seq_nll = 0.0
        seq_toks = 0
        for logp, m in zip(vals, mask_shifted, strict=True):
            v = float(logp)
            if not math.isfinite(v):
                raise ValueError(f"Non-finite logprob in sequence {payload.meta.key}")
            if m:
                seq_nll -= v
                seq_toks += 1
        if seq_toks != payload.meta.trained_tokens:
            raise ValueError(
                f"Trained token mismatch for {payload.meta.key}: {seq_toks} != {payload.meta.trained_tokens}"
            )
        total_nll += seq_nll
        total_tokens += seq_toks

    if total_tokens <= 0:
        raise ValueError("Zero assistant tokens scored")
    mean_nll = total_nll / total_tokens
    if not math.isfinite(mean_nll):
        raise ValueError(f"Non-finite NLL: {mean_nll}")
    return mean_nll, total_tokens


# ---------------------------------------------------------------------------
# Hard Pre-Submission Budget Ledger (flock + fsync + exact microdollars)
# ---------------------------------------------------------------------------

class BudgetExceededError(RuntimeError):
    """Raised BEFORE any remote API call if reservation would exceed cap_usd."""


class BudgetLedger:
    """Append-only, flock-protected, fsync'd pre-submission budget ledger."""

    def __init__(self, path: Path, cap_usd: float) -> None:
        if not math.isfinite(cap_usd) or cap_usd < 0.0:
            raise ValueError(f"Budget cap must be finite and >= 0, got {cap_usd}")
        self.path = Path(path)
        self.lock_path = self.path.with_suffix(self.path.suffix + ".lock")
        self.cap_microusd = int(round(cap_usd * MICROUSD_PER_USD))
        self.cap_usd = microusd_to_usd(self.cap_microusd)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.reserved_microusd = self._load_and_reconcile_locked()

    @property
    def reserved_usd(self) -> float:
        return microusd_to_usd(self.reserved_microusd)

    @property
    def remaining_usd(self) -> float:
        return microusd_to_usd(max(0, self.cap_microusd - self.reserved_microusd))

    def _read_and_reconcile_unlocked(self) -> int:
        if not self.path.exists():
            return 0
        raw = self.path.read_text(encoding="utf-8").splitlines()
        entries = [json.loads(line) for line in raw if line.strip()]
        if not entries:
            return 0
        total_micro = 0
        total_usd = 0.0
        for idx, entry in enumerate(entries):
            r_micro = int(entry["reserve_microusd"])
            c_micro = int(entry["cumulative_microusd"])
            r_usd = float(entry["reserve_usd"])
            c_usd = float(entry["cumulative_reserved_usd"])
            if r_micro < 0 or r_usd < 0:
                raise ValueError(f"Negative ledger entry at line {idx + 1}")
            total_micro += r_micro
            total_usd += r_usd
            if total_micro != c_micro:
                raise ValueError(
                    f"Budget ledger microdollar reconciliation failed at line {idx + 1}: "
                    f"{total_micro} != {c_micro}"
                )
            if not math.isclose(total_usd, c_usd, abs_tol=1e-6):
                raise ValueError(
                    f"Budget ledger USD reconciliation failed at line {idx + 1}: "
                    f"{total_usd} != {c_usd}"
                )
        if total_micro > self.cap_microusd:
            raise BudgetExceededError(
                f"Existing ledger reservations (${microusd_to_usd(total_micro):.6f}) "
                f"already exceed cap (${self.cap_usd:.6f})"
            )
        return total_micro

    def _load_and_reconcile_locked(self) -> int:
        with self.lock_path.open("a+") as lfh:
            fcntl.flock(lfh.fileno(), fcntl.LOCK_EX)
            try:
                return self._read_and_reconcile_unlocked()
            finally:
                fcntl.flock(lfh.fileno(), fcntl.LOCK_UN)

    def reserve(
        self,
        *,
        operation: str,
        model: str,
        tokens: int,
        stage: str = "",
        step: int = 0,
        note: str = "",
    ) -> dict[str, Any]:
        if operation not in ("forward", "forward_backward"):
            raise ValueError(f"Unsupported billed operation: {operation}")
        if tokens < 0:
            raise ValueError(f"Negative token count: {tokens}")
        cost_micro = train_cost_microusd(tokens, model)

        with self.lock_path.open("a+") as lfh:
            fcntl.flock(lfh.fileno(), fcntl.LOCK_EX)
            try:
                current_micro = self._read_and_reconcile_unlocked()
                new_micro = current_micro + cost_micro
                if new_micro > self.cap_microusd:
                    raise BudgetExceededError(
                        f"Budget cap exceeded BEFORE {operation} ({model}, {tokens} tokens): "
                        f"reserved=${microusd_to_usd(current_micro):.6f} + "
                        f"next=${microusd_to_usd(cost_micro):.6f} > cap=${self.cap_usd:.6f}"
                    )
                entry = {
                    "time": utc_now(),
                    "operation": operation,
                    "model": model,
                    "stage": stage,
                    "step": step,
                    "tokens": tokens,
                    "rate_usd_per_1m": float(get_model_spec(model)["train_usd_per_1m"]),
                    "reserve_microusd": cost_micro,
                    "cumulative_microusd": new_micro,
                    "reserve_usd": microusd_to_usd(cost_micro),
                    "cumulative_reserved_usd": microusd_to_usd(new_micro),
                    "cap_usd": self.cap_usd,
                    "note": note,
                }
                with self.path.open("a", encoding="utf-8") as out:
                    out.write(json.dumps(entry) + "\n")
                    out.flush()
                    os.fsync(out.fileno())
                self.reserved_microusd = new_micro
                return entry
            finally:
                fcntl.flock(lfh.fileno(), fcntl.LOCK_UN)


# ---------------------------------------------------------------------------
# Planning (deterministic schedule + exact two-stage cost/savings accounting)
# ---------------------------------------------------------------------------

def _eval_step_indices(num_steps: int, eval_every: int, include_step_zero: bool = True) -> list[int]:
    if num_steps <= 0:
        return []
    steps: set[int] = set()
    if include_step_zero:
        steps.add(0)
    if eval_every > 0:
        for s in range(eval_every, num_steps + 1, eval_every):
            steps.add(s)
    steps.add(num_steps)
    return sorted(steps)


def _save_step_indices(num_steps: int, save_every: int) -> list[int]:
    if num_steps <= 0:
        return []
    steps: set[int] = set()
    if save_every > 0:
        for s in range(save_every, num_steps + 1, save_every):
            steps.add(s)
    steps.add(num_steps)
    return sorted(steps)


def build_plan(
    rows: Sequence[RowMeta],
    *,
    prepared_path: Path,
    preset_name: str,
    model_override: str | None = None,
    two_stage_override: bool | None = None,
    include_larrisx: bool = False,
    gold_loft_upsample: int = 2,
    val_frac: float = 0.04,
    max_val_rows: int = 24,
    max_steps: int | None = None,
    optimizer: str = "dimuon",
    lr_schedule: str = "linear",
    lr: float | None = None,
    min_lr_ratio: float = 0.0,
    warmup_steps: int | None = None,
    rank: int | None = None,
    max_batch_tokens_64k: int | None = None,
    max_batch_tokens_256k: int | None = None,
    max_seqs_per_batch_64k: int | None = None,
    max_seqs_per_batch_256k: int | None = None,
    pipeline: bool = True,
    eval_every: int | None = None,
    save_every: int | None = None,
    seed: int = 3407,
) -> dict[str, Any]:
    if optimizer not in OPTIMIZERS:
        raise ValueError(f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}")
    if lr_schedule not in LR_SCHEDULES:
        raise ValueError(f"Unsupported lr_schedule '{lr_schedule}'. Supported: {', '.join(LR_SCHEDULES)}")

    preset = build_preset(
        preset_name,
        include_larrisx=include_larrisx,
        gold_loft_upsample=gold_loft_upsample,
    )
    base_model = model_override or preset.default_model
    two_stage = preset.two_stage if two_stage_override is None else two_stage_override
    stage_a_model, stage_b_model = resolve_stage_models(base_model, two_stage)
    eff_eval_every = preset.default_eval_every if eval_every is None else eval_every
    eff_save_every = preset.default_save_every if save_every is None else save_every
    eff_max_steps = preset.default_max_steps if max_steps is None else max_steps
    eff_lr = default_lr_for_optimizer(optimizer) if lr is None else float(lr)
    eff_rank = preset.default_rank if rank is None else int(rank)
    eff_batch_tokens_64k = (
        preset.default_max_batch_tokens_64k if max_batch_tokens_64k is None else int(max_batch_tokens_64k)
    )
    eff_batch_tokens_256k = (
        preset.default_max_batch_tokens_256k if max_batch_tokens_256k is None else int(max_batch_tokens_256k)
    )
    eff_max_seqs_a = (
        preset.default_max_seqs_64k if max_seqs_per_batch_64k is None else int(max_seqs_per_batch_64k)
    )
    eff_max_seqs_b = (
        preset.default_max_seqs_256k if max_seqs_per_batch_256k is None else int(max_seqs_per_batch_256k)
    )
    if eff_rank < 1:
        raise ValueError(f"rank must be >= 1, got {eff_rank}")
    if not math.isfinite(eff_lr) or eff_lr <= 0.0:
        raise ValueError(f"lr must be finite and > 0, got {eff_lr}")
    if not math.isfinite(min_lr_ratio) or not 0.0 <= min_lr_ratio <= 1.0:
        raise ValueError(f"min_lr_ratio must be in [0, 1], got {min_lr_ratio}")

    stage_a_ctx = int(get_model_spec(stage_a_model)["context_limit"])
    stage_b_ctx = int(get_model_spec(stage_b_model)["context_limit"])
    max_supported_ctx = stage_b_ctx if two_stage else stage_a_ctx

    # Raw corpus bucket breakdown (before dropping / splitting).
    corpus_by_bucket: dict[str, dict[str, int]] = {}
    for b in BUCKETS:
        b_rows = [r for r in rows if r.bucket == b]
        if b_rows:
            corpus_by_bucket[b] = {
                "rows": len(b_rows),
                "groups": len({r.group_id for r in b_rows}),
                "rows_le64k": sum(1 for r in b_rows if r.token_count <= CTX_64K),
                "rows_gt64k": sum(1 for r in b_rows if r.token_count > CTX_64K),
                "total_tokens": sum(r.token_count for r in b_rows),
                "trained_tokens": sum(r.trained_tokens for r in b_rows),
            }

    # Filter out dropped buckets and any rows exceeding max supported context.
    dropped_over_ctx = 0
    if preset.is_smoke_free:
        selected_train, val_rows = select_smoke_free_split(rows, seed=seed)
        dropped_over_ctx = sum(1 for r in rows if r.token_count > max_supported_ctx)
        train_pool_count = len(selected_train)
    else:
        eligible: list[RowMeta] = []
        for r in rows:
            rule = preset.bucket_rules.get(r.bucket, BucketMixRule(1.0, 1.0, 1))
            if rule.le64_frac <= 0.0 and rule.gt64_frac <= 0.0:
                continue
            if r.token_count > max_supported_ctx:
                dropped_over_ctx += 1
                continue
            eligible.append(r)

        train_pool, val_rows = split_train_val_grouped(
            eligible,
            val_frac=val_frac,
            max_val_rows=max_val_rows,
            seed=seed,
        )
        train_pool_count = len(train_pool)
        selected_train = apply_preset_mix(train_pool, preset, seed=seed)

    # Zero-leakage assertion between final train and val.
    if {r.group_id for r in selected_train} & {r.group_id for r in val_rows}:
        raise AssertionError("Group leakage detected between selected train and val!")

    # Split into Stage A (<=64K) and Stage B (>64K..256K) when two_stage=True.
    if two_stage:
        stage_a_rows = [r for r in selected_train if r.token_count <= CTX_64K]
        stage_b_rows = [r for r in selected_train if CTX_64K < r.token_count <= CTX_256K]
    else:
        stage_a_rows = [r for r in selected_train if r.token_count <= stage_a_ctx]
        stage_b_rows = []

    # Deterministic shuffle within each stage (spreads upsampled gold rows across steps).
    rng_a = random.Random(int(stable_hash(f"{seed}:shuffle:a")[:16], 16))
    rng_b = random.Random(int(stable_hash(f"{seed}:shuffle:b")[:16], 16))
    stage_a_rows = list(stage_a_rows)
    stage_b_rows = list(stage_b_rows)
    rng_a.shuffle(stage_a_rows)
    rng_b.shuffle(stage_b_rows)

    stage_a_batches = pack_batches(
        stage_a_rows,
        max_batch_tokens=eff_batch_tokens_64k,
        context_limit=stage_a_ctx,
        max_seqs_per_batch=eff_max_seqs_a,
    )
    stage_b_batches = (
        pack_batches(
            stage_b_rows,
            max_batch_tokens=eff_batch_tokens_256k,
            context_limit=stage_b_ctx,
            max_seqs_per_batch=eff_max_seqs_b,
        )
        if stage_b_rows
        else []
    )

    # Optional global --max-steps truncation (Stage A first, then Stage B).
    if eff_max_steps is not None:
        if eff_max_steps < 1:
            raise ValueError(f"max_steps must be >= 1, got {eff_max_steps}")
        if len(stage_a_batches) >= eff_max_steps:
            stage_a_batches = stage_a_batches[:eff_max_steps]
            stage_b_batches = []
        else:
            rem = eff_max_steps - len(stage_a_batches)
            stage_b_batches = stage_b_batches[:rem]

    total_steps = len(stage_a_batches) + len(stage_b_batches)
    if total_steps == 0:
        raise ValueError("Planned schedule has 0 training steps")

    eff_warmup = (
        (0 if total_steps <= 4 else max(1, min(10, int(round(0.05 * total_steps)))))
        if warmup_steps is None
        else warmup_steps
    )

    val_le64k = [r for r in val_rows if r.token_count <= stage_a_ctx]
    val_all_b = [r for r in val_rows if r.token_count <= stage_b_ctx]

    stage_a_eval_steps = _eval_step_indices(len(stage_a_batches), eff_eval_every, include_step_zero=True)
    stage_b_eval_steps = _eval_step_indices(len(stage_b_batches), eff_eval_every, include_step_zero=True)
    stage_a_save_steps = _save_step_indices(len(stage_a_batches), eff_save_every)
    stage_b_save_steps = _save_step_indices(len(stage_b_batches), eff_save_every)

    # Exact token counts & microdollar costs.
    stage_a_train_rows = [r for b in stage_a_batches for r in b]
    stage_b_train_rows = [r for b in stage_b_batches for r in b]
    stage_a_train_tokens = sum(r.token_count for r in stage_a_train_rows)
    stage_b_train_tokens = sum(r.token_count for r in stage_b_train_rows)
    stage_a_trained_tokens = sum(r.trained_tokens for r in stage_a_train_rows)
    stage_b_trained_tokens = sum(r.trained_tokens for r in stage_b_train_rows)
    stage_a_avg_seqs = (
        round(len(stage_a_train_rows) / len(stage_a_batches), 2) if stage_a_batches else 0.0
    )
    stage_a_avg_tokens = (
        round(stage_a_train_tokens / len(stage_a_batches), 1) if stage_a_batches else 0.0
    )
    stage_b_avg_seqs = (
        round(len(stage_b_train_rows) / len(stage_b_batches), 2) if stage_b_batches else 0.0
    )
    stage_b_avg_tokens = (
        round(stage_b_train_tokens / len(stage_b_batches), 1) if stage_b_batches else 0.0
    )

    val_le64k_tokens = sum(r.token_count for r in val_le64k)
    val_all_b_tokens = sum(r.token_count for r in val_all_b)

    stage_a_train_micro = train_cost_microusd(stage_a_train_tokens, stage_a_model)
    stage_b_train_micro = train_cost_microusd(stage_b_train_tokens, stage_b_model)

    stage_a_val_tokens_total = len(stage_a_eval_steps) * val_le64k_tokens
    stage_b_val_tokens_total = len(stage_b_eval_steps) * val_all_b_tokens
    stage_a_val_micro = train_cost_microusd(stage_a_val_tokens_total, stage_a_model)
    stage_b_val_micro = train_cost_microusd(stage_b_val_tokens_total, stage_b_model)
    val_total_micro = stage_a_val_micro + stage_b_val_micro

    total_micro = stage_a_train_micro + stage_b_train_micro + val_total_micro

    # Apples-to-apples flat 256K baseline (same train & val tokens, all billed on the 256K model).
    flat_256k_model = get_model_spec(base_model)["model_256k"]
    flat_train_micro = train_cost_microusd(stage_a_train_tokens + stage_b_train_tokens, flat_256k_model)
    flat_val_micro = train_cost_microusd(stage_a_val_tokens_total + stage_b_val_tokens_total, flat_256k_model)
    flat_total_micro = flat_train_micro + flat_val_micro
    savings_micro = flat_total_micro - total_micro
    savings_pct = (savings_micro / flat_total_micro * 100.0) if flat_total_micro > 0 else 0.0

    # Per-bucket planned train/val breakdown.
    planned_by_bucket: dict[str, dict[str, Any]] = {}
    for b in BUCKETS:
        ta = [r for r in stage_a_train_rows if r.bucket == b]
        tb = [r for r in stage_b_train_rows if r.bucket == b]
        vr = [r for r in val_rows if r.bucket == b]
        if not (ta or tb or vr):
            continue
        tok_a = sum(r.token_count for r in ta)
        tok_b = sum(r.token_count for r in tb)
        c_2s = microusd_to_usd(
            train_cost_microusd(tok_a, stage_a_model) + train_cost_microusd(tok_b, stage_b_model)
        )
        c_flat = microusd_to_usd(train_cost_microusd(tok_a + tok_b, flat_256k_model))
        planned_by_bucket[b] = {
            "train_rows_stage_a": len(ta),
            "train_rows_stage_b": len(tb),
            "train_rows_total": len(ta) + len(tb),
            "train_unique_keys": len({r.key for r in ta + tb}),
            "val_rows": len(vr),
            "train_tokens_stage_a": tok_a,
            "train_tokens_stage_b": tok_b,
            "train_tokens_total": tok_a + tok_b,
            "trained_tokens_total": sum(r.trained_tokens for r in ta + tb),
            "val_tokens": sum(r.token_count for r in vr),
            "train_cost_2stage_usd": round(c_2s, 6),
            "train_cost_flat256k_usd": round(c_flat, 6),
        }

    def _serialize_row_ref(r: RowMeta) -> dict[str, Any]:
        return {
            "row_index": r.row_index,
            "byte_offset": r.byte_offset,
            "key": r.key,
            "bucket": r.bucket,
            "group_id": r.group_id,
            "source_model": r.source_model,
            "token_count": r.token_count,
            "trained_tokens": r.trained_tokens,
        }

    plan_body: dict[str, Any] = {
        "schema_version": "loft.inkling.sft.plan.v1",
        "created_at": utc_now(),
        "prepared_path": str(prepared_path),
        "preset": preset_name,
        "config": {
            "base_model": base_model,
            "two_stage": two_stage,
            "stage_a_model": stage_a_model,
            "stage_b_model": stage_b_model,
            "flat_256k_model": flat_256k_model,
            "include_larrisx": include_larrisx,
            "gold_loft_upsample": gold_loft_upsample,
            "val_frac": val_frac,
            "max_val_rows": max_val_rows,
            "max_steps": eff_max_steps,
            "optimizer": optimizer,
            "lr_schedule": lr_schedule,
            "lr": eff_lr,
            "min_lr_ratio": min_lr_ratio,
            "warmup_steps": eff_warmup,
            "rank": eff_rank,
            "pipeline": pipeline,
            "max_batch_tokens_64k": eff_batch_tokens_64k,
            "max_batch_tokens_256k": eff_batch_tokens_256k,
            "max_seqs_per_batch": {
                "stage_a": eff_max_seqs_a,
                "stage_b": eff_max_seqs_b,
            },
            "eval_every": eff_eval_every,
            "save_every": eff_save_every,
            "seed": seed,
        },
        "corpus": {
            "total_rows": len(rows),
            "dropped_over_context": dropped_over_ctx,
            "train_pool_rows": train_pool_count,
            "by_bucket": corpus_by_bucket,
        },
        "summary": {
            "train_rows_stage_a": len(stage_a_train_rows),
            "train_rows_stage_b": len(stage_b_train_rows),
            "train_rows_total": len(stage_a_train_rows) + len(stage_b_train_rows),
            "val_rows_total": len(val_rows),
            "val_rows_le64k": len(val_le64k),
            "val_rows_gt64k": len(val_all_b) - len(val_le64k),
            "stage_a_steps": len(stage_a_batches),
            "stage_b_steps": len(stage_b_batches),
            "total_steps": total_steps,
            "stage_a_avg_seqs_per_step": stage_a_avg_seqs,
            "stage_a_avg_tokens_per_step": stage_a_avg_tokens,
            "stage_b_avg_seqs_per_step": stage_b_avg_seqs,
            "stage_b_avg_tokens_per_step": stage_b_avg_tokens,
            "stage_a_train_tokens": stage_a_train_tokens,
            "stage_b_train_tokens": stage_b_train_tokens,
            "total_train_tokens": stage_a_train_tokens + stage_b_train_tokens,
            "total_trained_tokens": stage_a_trained_tokens + stage_b_trained_tokens,
            "val_tokens_le64k": val_le64k_tokens,
            "val_tokens_all": val_all_b_tokens,
            "stage_a_eval_passes": len(stage_a_eval_steps),
            "stage_b_eval_passes": len(stage_b_eval_steps),
            "zero_group_leakage_verified": True,
        },
        "costs": {
            "stage_a_train_usd": round(microusd_to_usd(stage_a_train_micro), 6),
            "stage_b_train_usd": round(microusd_to_usd(stage_b_train_micro), 6),
            "val_stage_a_usd": round(microusd_to_usd(stage_a_val_micro), 6),
            "val_stage_b_usd": round(microusd_to_usd(stage_b_val_micro), 6),
            "val_total_usd": round(microusd_to_usd(val_total_micro), 6),
            "total_usd": round(microusd_to_usd(total_micro), 6),
            "total_microusd": total_micro,
            "flat_256k_train_usd": round(microusd_to_usd(flat_train_micro), 6),
            "flat_256k_val_usd": round(microusd_to_usd(flat_val_micro), 6),
            "flat_256k_total_usd": round(microusd_to_usd(flat_total_micro), 6),
            "savings_vs_flat_256k_usd": round(microusd_to_usd(savings_micro), 6),
            "savings_vs_flat_256k_pct": round(savings_pct, 2),
        },
        "by_bucket": planned_by_bucket,
        "schedule": {
            "stage_a": {
                "model": stage_a_model,
                "context_limit": stage_a_ctx,
                "eval_steps": stage_a_eval_steps,
                "save_steps": stage_a_save_steps,
                "batches": [[_serialize_row_ref(r) for r in batch] for batch in stage_a_batches],
            },
            "stage_b": {
                "model": stage_b_model,
                "context_limit": stage_b_ctx,
                "eval_steps": stage_b_eval_steps,
                "save_steps": stage_b_save_steps,
                "batches": [[_serialize_row_ref(r) for r in batch] for batch in stage_b_batches],
            },
            "val_le64k": [_serialize_row_ref(r) for r in val_le64k],
            "val_all": [_serialize_row_ref(r) for r in val_all_b],
        },
    }
    # Hash config + schedule together so --resume verifies exact optimizer, LR schedule,
    # pipelining, rank, batch sizing, and minibatch sequence identity.
    plan_hash = stable_hash(
        json.dumps(
            {"config": plan_body["config"], "schedule": plan_body["schedule"]},
            sort_keys=True,
        )
    )
    plan_body["plan_sha256"] = plan_hash
    return plan_body


def format_plan_summary(plan: dict[str, Any]) -> str:
    cfg = plan["config"]
    summ = plan["summary"]
    costs = plan["costs"]
    lines = [
        f"=== Inkling SFT Plan: preset={plan['preset']} | two_stage={cfg['two_stage']} | "
        f"opt={cfg['optimizer']} | pipeline={cfg['pipeline']} ===",
        f"Prepared:   {plan['prepared_path']} ({plan['corpus']['total_rows']} rows indexed)",
        f"Stage A:    {cfg['stage_a_model']}  | {summ['train_rows_stage_a']} rows | "
        f"{summ['stage_a_train_tokens']/1e6:.2f}M tok | {summ['stage_a_steps']} steps "
        f"(avg {summ['stage_a_avg_seqs_per_step']:.2f} seqs / {summ['stage_a_avg_tokens_per_step']/1e3:.1f}K tok/step) | "
        f"${costs['stage_a_train_usd']:.2f}",
        f"Stage B:    {cfg['stage_b_model']}  | {summ['train_rows_stage_b']} rows | "
        f"{summ['stage_b_train_tokens']/1e6:.2f}M tok | {summ['stage_b_steps']} steps "
        f"(avg {summ['stage_b_avg_seqs_per_step']:.2f} seqs / {summ['stage_b_avg_tokens_per_step']/1e3:.1f}K tok/step) | "
        f"${costs['stage_b_train_usd']:.2f}",
        f"Validation: {summ['val_rows_total']} rows (<=64K: {summ['val_rows_le64k']}, >64K: {summ['val_rows_gt64k']}) | "
        f"passes A={summ['stage_a_eval_passes']} B={summ['stage_b_eval_passes']} | "
        f"${costs['val_total_usd']:.2f}",
        f"Total Cost: ${costs['total_usd']:.2f}  (Flat 256K: ${costs['flat_256k_total_usd']:.2f} | "
        f"Saved: ${costs['savings_vs_flat_256k_usd']:.2f} / {costs['savings_vs_flat_256k_pct']:.1f}%)",
        f"Opt/LR:     optimizer={cfg['optimizer']} | schedule={cfg['lr_schedule']} | "
        f"lr={cfg['lr']:.2e} -> {cfg['lr']*cfg['min_lr_ratio']:.2e} "
        f"(warmup={cfg['warmup_steps']}, total_steps={summ['total_steps']}, rank={cfg['rank']}, "
        f"save_every={cfg['save_every']}, eval_every={cfg['eval_every']})",
        "",
        f"{'Bucket':34s} {'TrA':>4s} {'TrB':>4s} {'Val':>3s} {'TokA(M)':>8s} {'TokB(M)':>8s} {'2S($)':>8s} {'Flat($)':>8s}",
        "-" * 85,
    ]
    for b in BUCKETS:
        d = plan["by_bucket"].get(b)
        if not d:
            continue
        lines.append(
            f"{b:34s} {d['train_rows_stage_a']:4d} {d['train_rows_stage_b']:4d} {d['val_rows']:3d} "
            f"{d['train_tokens_stage_a']/1e6:8.2f} {d['train_tokens_stage_b']/1e6:8.2f} "
            f"{d['train_cost_2stage_usd']:8.2f} {d['train_cost_flat256k_usd']:8.2f}"
        )
    lines.append("-" * 85)
    lines.append(
        f"{'TOTAL (train only)':34s} {summ['train_rows_stage_a']:4d} {summ['train_rows_stage_b']:4d} "
        f"{summ['val_rows_total']:3d} {summ['stage_a_train_tokens']/1e6:8.2f} "
        f"{summ['stage_b_train_tokens']/1e6:8.2f} "
        f"{costs['stage_a_train_usd'] + costs['stage_b_train_usd']:8.2f} "
        f"{costs['flat_256k_train_usd']:8.2f}"
    )
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Environment loading & Tinker runtime execution
# ---------------------------------------------------------------------------

def load_tinker_env() -> str:
    """Load TINKER_API_KEY from env, .env, ~/.env, or ~/git/creative/.env."""
    if os.environ.get("TINKER_API_KEY"):
        return os.environ["TINKER_API_KEY"]

    candidates = [
        Path.cwd() / ".env",
        Path(__file__).resolve().parents[1] / ".env",
        Path.home() / ".env",
        Path.home() / "git" / "creative" / ".env",
    ]
    try:
        from dotenv import load_dotenv
    except ImportError:
        load_dotenv = None

    for candidate in candidates:
        if not candidate.exists():
            continue
        if load_dotenv is not None:
            load_dotenv(candidate, override=False)
        else:
            for raw in candidate.read_text(encoding="utf-8").splitlines():
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                v = v.strip().strip('"').strip("'")
                if k and k not in os.environ:
                    os.environ[k] = v
        if os.environ.get("TINKER_API_KEY"):
            return os.environ["TINKER_API_KEY"]

    raise RuntimeError(
        "TINKER_API_KEY not found in environment, .env, ~/.env, or ~/git/creative/.env"
    )


def _row_meta_from_ref(ref: dict[str, Any]) -> RowMeta:
    return RowMeta(
        row_index=int(ref["row_index"]),
        byte_offset=int(ref["byte_offset"]),
        key=str(ref["key"]),
        source_file="",
        source_model=str(ref.get("source_model") or "unknown"),
        source_spec_id="",
        source_study_id="",
        quality_label="",
        model_label="",
        token_count=int(ref["token_count"]),
        trained_tokens=int(ref["trained_tokens"]),
        overlap_masked_tokens=0,
        bucket=str(ref["bucket"]),
        group_id=str(ref["group_id"]),
    )


def _append_event(path: Path, event: dict[str, Any]) -> None:
    record = {"time": utc_now(), **event}
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record) + "\n")
        fh.flush()
    print(json.dumps(record), flush=True)


def _extract_logprobs(result: Any, payloads: Sequence[SequencePayload]) -> list[Any]:
    outputs = result.loss_fn_outputs
    if len(outputs) != len(payloads):
        raise ValueError(
            f"Tinker returned {len(outputs)} outputs for {len(payloads)} sequences"
        )
    extracted: list[Any] = []
    for out in outputs:
        lp = out["logprobs"]
        if hasattr(lp, "to_torch"):
            lp = lp.to_torch().detach()
        extracted.append(lp)
    return extracted


def run_validation_pass(
    *,
    client: Any,
    model: str,
    context_limit: int,
    fh: BinaryIO,
    val_refs: Sequence[dict[str, Any]],
    ledger: BudgetLedger,
    stage: str,
    step: int,
    max_batch_tokens: int,
    tinker_mod: Any | None = None,
) -> dict[str, Any]:
    if not val_refs:
        return {"val_nll": None, "val_rows": 0, "val_tokens": 0, "val_assistant_tokens": 0}

    metas = [_row_meta_from_ref(ref) for ref in val_refs]
    val_batches = pack_batches(
        metas,
        max_batch_tokens=max_batch_tokens,
        context_limit=context_limit,
        max_seqs_per_batch=8,
    )
    bucket_num: dict[str, float] = defaultdict(float)
    bucket_den: Counter[str] = Counter()
    tier_num: dict[str, float] = defaultdict(float)
    tier_den: Counter[str] = Counter()
    total_input_tokens = 0

    for batch_metas in val_batches:
        payloads = [load_row_payload(fh, m) for m in batch_metas]
        batch_tokens = sum(p.meta.token_count for p in payloads)
        total_input_tokens += batch_tokens
        ledger.reserve(
            operation="forward",
            model=model,
            tokens=batch_tokens,
            stage=stage,
            step=step,
            note=f"val batch ({len(payloads)} rows)",
        )
        datums = to_tinker_datums(payloads, normalize_by_batch=False, tinker_mod=tinker_mod)
        result = client.forward(datums, "cross_entropy").result()
        logprobs = _extract_logprobs(result, payloads)
        for p, lp in zip(payloads, logprobs, strict=True):
            nll, toks = compute_assistant_nll([p], [lp])
            bucket_num[p.meta.bucket] += nll * toks
            bucket_den[p.meta.bucket] += toks
            tier = "le64k" if p.meta.token_count <= CTX_64K else "gt64k"
            tier_num[tier] += nll * toks
            tier_den[tier] += toks

    total_asst = sum(bucket_den.values())
    overall_nll = sum(bucket_num.values()) / total_asst
    if not math.isfinite(overall_nll):
        raise ValueError(f"Non-finite validation NLL: {overall_nll}")
    return {
        "val_nll": round(overall_nll, 6),
        "val_rows": len(metas),
        "val_tokens": total_input_tokens,
        "val_assistant_tokens": total_asst,
        "val_by_tier": {
            t: round(tier_num[t] / tier_den[t], 6) for t in sorted(tier_den) if tier_den[t] > 0
        },
        "val_by_bucket": {
            b: round(bucket_num[b] / bucket_den[b], 6) for b in sorted(bucket_den) if bucket_den[b] > 0
        },
    }


@dataclass
class _PendingTrainStep:
    stage_step: int
    global_step: int
    step_lr: float
    payloads: list[SequencePayload]
    batch_tokens: int
    submitted_at: float
    fb_fut: Any
    opt_fut: Any


def run_stage_steps(
    *,
    client: Any,
    stage_name: str,
    stage_model: str,
    stage_ctx: int,
    batches: Sequence[Sequence[dict[str, Any]]],
    start_step: int,
    eval_steps: set[int],
    save_steps: set[int],
    val_refs: Sequence[dict[str, Any]],
    max_val_batch: int,
    fh: BinaryIO,
    ledger: BudgetLedger,
    plan: dict[str, Any],
    state: dict[str, Any],
    state_path: Path,
    events_path: Path,
    run_name: str,
    tinker_mod: Any | None = None,
    tinker_types: Any | None = None,
) -> tuple[float | None, dict[str, Any]]:
    """Run training steps for one stage with Tinker clock-cycle pipelining.

    Every step submits `forward_backward` and `optim_step` back-to-back without
    awaiting in between so they land in the same Tinker clock cycle. When
    `pipeline=True` (default), step k+1 is submitted before awaiting step k so
    there is zero gap between clock cycles; save/eval/final steps act as clean
    barriers that drain in-flight futures before checkpointing or validation.
    """
    cfg = plan["config"]
    total_steps = int(plan["summary"]["total_steps"])
    optimizer = str(cfg.get("optimizer", "dimuon"))
    lr_schedule = str(cfg.get("lr_schedule", "linear"))
    pipeline = bool(cfg.get("pipeline", True))
    base_lr = float(cfg["lr"])
    min_lr_ratio = float(cfg["min_lr_ratio"])
    warmup_steps = int(cfg["warmup_steps"])

    last_train_loss: float | None = None
    last_val_metrics: dict[str, Any] = {}
    pending: _PendingTrainStep | None = None
    next_global_step = int(state["global_step"])

    def _finalize_pending(step_obj: _PendingTrainStep) -> float:
        nonlocal last_train_loss
        fb_result = step_obj.fb_fut.result()
        logprobs = _extract_logprobs(fb_result, step_obj.payloads)
        loss, scored_tokens = compute_assistant_nll(step_obj.payloads, logprobs)
        if not math.isfinite(loss):
            raise ValueError(f"Non-finite training loss at step {step_obj.global_step}: {loss}")
        step_obj.opt_fut.result()
        step_sec = time.monotonic() - step_obj.submitted_at

        last_train_loss = loss
        state["stage_step"] = step_obj.stage_step
        state["global_step"] = step_obj.global_step

        _append_event(
            events_path,
            {
                "kind": "train",
                "stage": stage_name,
                "stage_step": step_obj.stage_step,
                "global_step": step_obj.global_step,
                "optimizer": optimizer,
                "lr_schedule": lr_schedule,
                "pipelined": pipeline,
                "lr": step_obj.step_lr,
                "loss": round(loss, 6),
                "rows": len(step_obj.payloads),
                "input_tokens": step_obj.batch_tokens,
                "assistant_tokens": scored_tokens,
                "buckets": dict(Counter(p.meta.bucket for p in step_obj.payloads)),
                "step_seconds": round(step_sec, 3),
                "reserved_usd": ledger.reserved_usd,
            },
        )
        return loss

    def _run_barriers(stage_step: int, global_step: int, loss: float) -> None:
        nonlocal last_val_metrics
        if stage_step in save_steps:
            ckpt_name = f"{run_name}-{stage_name}-step{stage_step:04d}"
            meta_payload = {
                "preset": str(plan["preset"]),
                "stage": str(stage_name),
                "stage_step": str(stage_step),
                "global_step": str(global_step),
                "model": str(stage_model),
                "optimizer": optimizer,
                "loss": f"{loss:.6f}",
                "plan_sha256": str(plan["plan_sha256"]),
            }
            state_resp = client.save_state(
                name=ckpt_name,
                user_metadata=meta_payload,
            ).result()
            samp_resp = client.save_weights_for_sampler(
                name=f"{ckpt_name}-sampler",
                user_metadata=meta_payload,
            ).result()
            state["latest_state_path"] = state_resp.path
            state["latest_sampler_path"] = samp_resp.path
            if stage_step == len(batches):
                state[f"{stage_name}_final_state_path"] = state_resp.path
                state[f"{stage_name}_final_sampler_path"] = samp_resp.path
            write_json_atomic(state_path, state)
            _append_event(
                events_path,
                {
                    "kind": "checkpoint",
                    "stage": stage_name,
                    "stage_step": stage_step,
                    "global_step": global_step,
                    "state_path": state_resp.path,
                    "sampler_path": samp_resp.path,
                },
            )

        if stage_step in eval_steps:
            val_metrics = run_validation_pass(
                client=client,
                model=stage_model,
                context_limit=stage_ctx,
                fh=fh,
                val_refs=val_refs,
                ledger=ledger,
                stage=stage_name,
                step=stage_step,
                max_batch_tokens=max_val_batch,
                tinker_mod=tinker_mod,
            )
            last_val_metrics = val_metrics
            _append_event(
                events_path,
                {
                    "kind": "validation",
                    "stage": stage_name,
                    "stage_step": stage_step,
                    "global_step": global_step,
                    "reserved_usd": ledger.reserved_usd,
                    **val_metrics,
                },
            )

    for stage_step in range(start_step + 1, len(batches) + 1):
        batch_refs = batches[stage_step - 1]
        next_global_step += 1
        global_step = next_global_step
        step_lr = scheduled_lr(
            global_step,
            total_steps,
            base_lr=base_lr,
            schedule=lr_schedule,
            min_lr_ratio=min_lr_ratio,
            warmup_steps=warmup_steps,
        )
        payloads = [load_row_payload(fh, _row_meta_from_ref(ref)) for ref in batch_refs]
        batch_tokens = sum(p.meta.token_count for p in payloads)

        ledger.reserve(
            operation="forward_backward",
            model=stage_model,
            tokens=batch_tokens,
            stage=stage_name,
            step=stage_step,
            note=f"global_step={global_step} rows={len(payloads)}",
        )
        datums = to_tinker_datums(payloads, normalize_by_batch=True, tinker_mod=tinker_mod)
        optim_params = build_optim_params(
            optimizer,
            learning_rate=step_lr,
            tinker_types=tinker_types,
        )

        # Back-to-back submission puts forward_backward + optim_step in one clock cycle.
        step_t0 = time.monotonic()
        fb_fut = client.forward_backward(datums, "cross_entropy")
        opt_fut = client.optim_step(optim_params)
        current = _PendingTrainStep(
            stage_step=stage_step,
            global_step=global_step,
            step_lr=step_lr,
            payloads=payloads,
            batch_tokens=batch_tokens,
            submitted_at=step_t0,
            fb_fut=fb_fut,
            opt_fut=opt_fut,
        )

        # Resolve step k-1 AFTER submitting step k for zero-gap lookahead pipelining.
        if pending is not None:
            _finalize_pending(pending)
            pending = None

        is_barrier = (
            (not pipeline)
            or (stage_step in save_steps)
            or (stage_step in eval_steps)
            or (stage_step == len(batches))
        )
        if is_barrier:
            loss = _finalize_pending(current)
            _run_barriers(stage_step, global_step, loss)
        else:
            pending = current

    if pending is not None:
        _finalize_pending(pending)

    return last_train_loss, last_val_metrics


def validate_execution_gates(
    *,
    planned_total_usd: float,
    execute: bool,
    allow_paid: bool,
    budget_usd: float | None,
) -> float:
    """Enforce mandatory safety gates before any remote call."""
    if not execute:
        raise ValueError("Refusing to run remote training/eval without --execute (use `plan` for dry runs)")
    if planned_total_usd > 0.0:
        if not allow_paid:
            raise ValueError(
                f"Planned cost is ${planned_total_usd:.2f} (> $0.00). "
                "Re-run with --allow-paid and --budget-usd >= planned cost."
            )
        if budget_usd is None:
            raise ValueError(
                f"Paid run (${planned_total_usd:.2f}) requires explicit --budget-usd >= {planned_total_usd:.2f}"
            )
        if budget_usd + 1e-6 < planned_total_usd:
            raise ValueError(
                f"--budget-usd (${budget_usd:.2f}) is below planned total cost (${planned_total_usd:.2f})"
            )
        return float(budget_usd)
    return 0.0 if budget_usd is None else float(budget_usd)


def execute_training(
    plan: dict[str, Any],
    *,
    out_dir: Path,
    execute: bool,
    allow_paid: bool,
    budget_usd: float | None,
    resume: bool,
    init_checkpoint: str | None = None,
) -> dict[str, Any]:
    planned_total_usd = float(plan["costs"]["total_usd"])
    cap_usd = validate_execution_gates(
        planned_total_usd=planned_total_usd,
        execute=execute,
        allow_paid=allow_paid,
        budget_usd=budget_usd,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    plan_path = out_dir / "plan.json"
    state_path = out_dir / "state.json"
    events_path = out_dir / "events.jsonl"
    summary_path = out_dir / "summary.json"
    budget_path = out_dir / "budget.jsonl"

    state: dict[str, Any] = {
        "stage": "stage_a",
        "stage_step": 0,
        "global_step": 0,
        "stage_a_done": False,
        "stage_b_done": False,
        "stage_a_val0_done": False,
        "stage_b_val0_done": False,
        "latest_state_path": None,
        "latest_sampler_path": None,
        "stage_a_final_state_path": None,
        "stage_a_final_sampler_path": None,
        "stage_b_final_state_path": None,
        "stage_b_final_sampler_path": None,
        "plan_sha256": plan["plan_sha256"],
    }

    if resume:
        if not state_path.exists():
            raise FileNotFoundError(f"--resume requested but {state_path} does not exist")
        if not plan_path.exists():
            raise FileNotFoundError(f"--resume requested but {plan_path} does not exist")
        saved_plan = json.loads(plan_path.read_text(encoding="utf-8"))
        saved_state = json.loads(state_path.read_text(encoding="utf-8"))
        if saved_state.get("plan_sha256") != saved_plan.get("plan_sha256"):
            raise ValueError("Saved state plan_sha256 does not match saved plan.json")
        if saved_plan.get("plan_sha256") != plan["plan_sha256"]:
            raise ValueError(
                "Current flags produce a different plan_sha256 than the saved run; "
                "pass identical flags to --resume."
            )
        plan = saved_plan
        state.update(saved_state)
    else:
        write_json_atomic(plan_path, plan)

    ledger = BudgetLedger(budget_path, cap_usd=cap_usd)
    load_tinker_env()

    import tinker
    from tinker import types as tinker_types

    cfg = plan["config"]
    sched = plan["schedule"]
    optimizer = str(cfg.get("optimizer", "dimuon"))
    lr_schedule = str(cfg.get("lr_schedule", "linear"))
    pipeline = bool(cfg.get("pipeline", True))
    opt_config = build_optimizer_config(optimizer, tinker_types=tinker_types)
    prepared_path = Path(plan["prepared_path"])
    run_name = out_dir.name

    # Verify remaining cost fits within cap BEFORE opening remote session.
    rem_micro = 0
    for s_name in ("stage_a", "stage_b"):
        if state.get(f"{s_name}_done"):
            continue
        s_cfg = sched[s_name]
        s_model = s_cfg["model"]
        start_idx = int(state["stage_step"]) if state["stage"] == s_name else 0
        for batch in s_cfg["batches"][start_idx:]:
            rem_micro += train_cost_microusd(sum(int(r["token_count"]) for r in batch), s_model)
        val_refs = sched["val_le64k"] if s_name == "stage_a" else sched["val_all"]
        val_toks = sum(int(r["token_count"]) for r in val_refs)
        for ev_step in s_cfg["eval_steps"]:
            if ev_step == 0 and state.get(f"{s_name}_val0_done"):
                continue
            if ev_step > start_idx or (ev_step == 0 and start_idx == 0):
                rem_micro += train_cost_microusd(val_toks, s_model)

    if ledger.reserved_microusd + rem_micro > ledger.cap_microusd:
        raise BudgetExceededError(
            f"Remaining planned cost (${microusd_to_usd(rem_micro):.2f}) + already reserved "
            f"(${ledger.reserved_usd:.2f}) exceeds budget cap (${ledger.cap_usd:.2f})"
        )

    service = tinker.ServiceClient(display_name=f"loft-sft-{run_name}")
    t0 = time.monotonic()
    last_train_loss: float | None = None
    last_val_metrics: dict[str, Any] = {}

    try:
        _append_event(
            events_path,
            {
                "kind": "session_start",
                "preset": plan["preset"],
                "resume": resume,
                "optimizer": optimizer,
                "lr_schedule": lr_schedule,
                "pipeline": pipeline,
                "plan_sha256": plan["plan_sha256"],
                "budget_cap_usd": ledger.cap_usd,
                "already_reserved_usd": ledger.reserved_usd,
                "console_url": service.get_console_url() if hasattr(service, "get_console_url") else None,
            },
        )

        with prepared_path.open("rb") as fh:
            for stage_name in ("stage_a", "stage_b"):
                s_cfg = sched[stage_name]
                batches = s_cfg["batches"]
                if not batches or state.get(f"{stage_name}_done"):
                    state[f"{stage_name}_done"] = True
                    continue

                stage_model = s_cfg["model"]
                stage_ctx = int(s_cfg["context_limit"])
                eval_steps = set(int(x) for x in s_cfg["eval_steps"])
                save_steps = set(int(x) for x in s_cfg["save_steps"])
                val_refs = sched["val_le64k"] if stage_name == "stage_a" else sched["val_all"]
                max_val_batch = (
                    int(cfg["max_batch_tokens_64k"])
                    if stage_name == "stage_a"
                    else int(cfg["max_batch_tokens_256k"])
                )

                start_step = int(state["stage_step"]) if state["stage"] == stage_name else 0
                if start_step > 0 and state.get("latest_state_path"):
                    # Mid-stage resume restores the saved optimizer state automatically.
                    client = service.create_training_client_from_state_with_optimizer(
                        state["latest_state_path"],
                        base_model=stage_model,
                    ).result()
                    init_mode = "resume_with_optimizer"
                elif stage_name == "stage_b" and state.get("stage_a_final_state_path"):
                    # Seamless 64K -> 256K LoRA handoff with matching optimizer config.
                    client = service.create_training_client_from_state(
                        state["stage_a_final_state_path"],
                        base_model=stage_model,
                        optimizer=opt_config,
                    ).result()
                    init_mode = "stage_a_lora_handoff"
                elif stage_name == "stage_a" and init_checkpoint:
                    # Continued SFT / polish pass starting from a prior Tinker LoRA checkpoint.
                    client = service.create_training_client_from_state(
                        init_checkpoint,
                        base_model=stage_model,
                        optimizer=opt_config,
                    ).result()
                    init_mode = "init_checkpoint_lora"
                else:
                    client = service.create_lora_training_client(
                        stage_model,
                        rank=int(cfg["rank"]),
                        seed=int(cfg["seed"]),
                        optimizer=opt_config,
                    ).result()
                    init_mode = "fresh_lora"

                state["stage"] = stage_name
                write_json_atomic(state_path, state)
                _append_event(
                    events_path,
                    {
                        "kind": "stage_start",
                        "stage": stage_name,
                        "model": stage_model,
                        "optimizer": optimizer,
                        "rank": int(cfg["rank"]),
                        "pipeline": pipeline,
                        "init_mode": init_mode,
                        "start_step": start_step,
                        "stage_steps": len(batches),
                    },
                )

                # Step-0 baseline validation for this stage.
                if 0 in eval_steps and start_step == 0 and not state.get(f"{stage_name}_val0_done"):
                    val_metrics = run_validation_pass(
                        client=client,
                        model=stage_model,
                        context_limit=stage_ctx,
                        fh=fh,
                        val_refs=val_refs,
                        ledger=ledger,
                        stage=stage_name,
                        step=0,
                        max_batch_tokens=max_val_batch,
                        tinker_mod=tinker,
                    )
                    last_val_metrics = val_metrics
                    state[f"{stage_name}_val0_done"] = True
                    write_json_atomic(state_path, state)
                    _append_event(
                        events_path,
                        {
                            "kind": "validation",
                            "stage": stage_name,
                            "stage_step": 0,
                            "global_step": int(state["global_step"]),
                            "reserved_usd": ledger.reserved_usd,
                            **val_metrics,
                        },
                    )

                stage_train_loss, stage_val_metrics = run_stage_steps(
                    client=client,
                    stage_name=stage_name,
                    stage_model=stage_model,
                    stage_ctx=stage_ctx,
                    batches=batches,
                    start_step=start_step,
                    eval_steps=eval_steps,
                    save_steps=save_steps,
                    val_refs=val_refs,
                    max_val_batch=max_val_batch,
                    fh=fh,
                    ledger=ledger,
                    plan=plan,
                    state=state,
                    state_path=state_path,
                    events_path=events_path,
                    run_name=run_name,
                    tinker_mod=tinker,
                    tinker_types=tinker_types,
                )
                if stage_train_loss is not None:
                    last_train_loss = stage_train_loss
                if stage_val_metrics:
                    last_val_metrics = stage_val_metrics

                state[f"{stage_name}_done"] = True
                state["stage_step"] = 0
                write_json_atomic(state_path, state)

        state["stage"] = "complete"
        write_json_atomic(state_path, state)

        summary = {
            "schema_version": "loft.inkling.sft.summary.v1",
            "completed_at": utc_now(),
            "preset": plan["preset"],
            "optimizer": optimizer,
            "lr_schedule": lr_schedule,
            "pipeline": pipeline,
            "plan_sha256": plan["plan_sha256"],
            "global_steps_completed": int(state["global_step"]),
            "wall_seconds": round(time.monotonic() - t0, 2),
            "last_train_loss": round(last_train_loss, 6) if last_train_loss is not None else None,
            "last_validation": last_val_metrics,
            "reserved_usd": ledger.reserved_usd,
            "budget_cap_usd": ledger.cap_usd,
            "stage_a_final_state_path": state.get("stage_a_final_state_path"),
            "stage_a_final_sampler_path": state.get("stage_a_final_sampler_path"),
            "stage_b_final_state_path": state.get("stage_b_final_state_path"),
            "stage_b_final_sampler_path": state.get("stage_b_final_sampler_path"),
            "final_state_path": state.get("latest_state_path"),
            "final_sampler_path": state.get("latest_sampler_path"),
        }
        write_json_atomic(summary_path, summary)
        _append_event(events_path, {"kind": "complete", **summary})
        if hasattr(service, "close"):
            service.close("success", detail=f"Loft SFT {plan['preset']} complete").result()
        return summary
    except BaseException:
        if hasattr(service, "close"):
            try:
                service.close("errored", detail=f"Loft SFT {plan['preset']} failed").result()
            except Exception:
                pass
        raise


def execute_eval_only(
    plan: dict[str, Any],
    *,
    out_dir: Path,
    checkpoint_path: str,
    eval_model: str,
    execute: bool,
    allow_paid: bool,
    budget_usd: float | None,
) -> dict[str, Any]:
    spec = get_model_spec(eval_model)
    ctx_limit = int(spec["context_limit"])
    val_refs = plan["schedule"]["val_le64k"] if ctx_limit <= CTX_64K else plan["schedule"]["val_all"]
    val_tokens = sum(int(r["token_count"]) for r in val_refs)
    planned_usd = microusd_to_usd(train_cost_microusd(val_tokens, eval_model))
    cap_usd = validate_execution_gates(
        planned_total_usd=planned_usd,
        execute=execute,
        allow_paid=allow_paid,
        budget_usd=budget_usd,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    ledger = BudgetLedger(out_dir / "budget.jsonl", cap_usd=cap_usd)
    load_tinker_env()

    import tinker

    service = tinker.ServiceClient(display_name=f"loft-eval-{out_dir.name}")
    try:
        client = service.create_training_client_from_state(
            checkpoint_path,
            base_model=eval_model,
        ).result()
        with Path(plan["prepared_path"]).open("rb") as fh:
            metrics = run_validation_pass(
                client=client,
                model=eval_model,
                context_limit=ctx_limit,
                fh=fh,
                val_refs=val_refs,
                ledger=ledger,
                stage="eval_only",
                step=0,
                max_batch_tokens=ctx_limit,
            )
        report = {
            "schema_version": "loft.inkling.sft.eval.v1",
            "evaluated_at": utc_now(),
            "checkpoint_path": checkpoint_path,
            "model": eval_model,
            "plan_sha256": plan["plan_sha256"],
            "reserved_usd": ledger.reserved_usd,
            **metrics,
        }
        write_json_atomic(out_dir / "eval_summary.json", report)
        if hasattr(service, "close"):
            service.close("success", detail="Loft SFT eval-only complete").result()
        return report
    except BaseException:
        if hasattr(service, "close"):
            try:
                service.close("errored", detail="Loft SFT eval-only failed").result()
            except Exception:
                pass
        raise


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def _add_shared_plan_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--prepared", type=Path, default=DEFAULT_PREPARED, help="Path to prepared.jsonl")
    p.add_argument("--out-dir", type=Path, required=True, help="Output directory for plan/events/checkpoints")
    p.add_argument(
        "--preset",
        choices=PRESETS,
        default="pilot",
        help="Curated data/model mix preset",
    )
    p.add_argument("--model", type=str, default=None, help="Override base model (default from preset)")
    p.add_argument(
        "--two-stage",
        dest="two_stage",
        action="store_true",
        default=None,
        help="Force 2-stage 64K -> 256K context-tier training",
    )
    p.add_argument(
        "--no-two-stage",
        dest="two_stage",
        action="store_false",
        help="Disable 2-stage tiering (single model tier)",
    )
    p.add_argument("--include-larrisx", action="store_true", help="Include 5a_hf_larrisx_opus_halo")
    p.add_argument("--gold-loft-upsample", type=int, default=2, help="Upsample factor for 1_gold_tinker_rollouts_loft")
    p.add_argument("--val-frac", type=float, default=0.04, help="Grouped validation fraction per bucket")
    p.add_argument("--max-val-rows", type=int, default=24, help="Hard cap on validation rows")
    p.add_argument("--max-steps", type=int, default=None, help="Optional cap on total training steps")
    p.add_argument(
        "--optimizer",
        choices=OPTIMIZERS,
        default="dimuon",
        help="Tinker optimizer (default: dimuon per Tinker SFT docs)",
    )
    p.add_argument(
        "--lr-schedule",
        choices=LR_SCHEDULES,
        default="linear",
        help="LR decay schedule after warmup (default: linear)",
    )
    p.add_argument(
        "--lr",
        type=float,
        default=None,
        help="Peak learning rate (default: 1.2e-3 for dimuon, 1.3e-4 for adamw)",
    )
    p.add_argument("--min-lr-ratio", type=float, default=0.0, help="Final LR ratio relative to peak LR")
    p.add_argument("--warmup-steps", type=int, default=None, help="Linear warmup steps (auto if omitted)")
    p.add_argument(
        "--rank",
        type=int,
        default=None,
        help="LoRA rank (default: 64 on paid presets, 32 on smoke-free)",
    )
    p.add_argument(
        "--max-batch-tokens-64k",
        type=int,
        default=None,
        help="Stage A minibatch token budget (default: 393216 paid, 65536 smoke-free)",
    )
    p.add_argument(
        "--max-batch-tokens-256k",
        type=int,
        default=None,
        help="Stage B minibatch token budget (default: 524288 paid, 65536 smoke-free)",
    )
    p.add_argument(
        "--pipeline",
        dest="pipeline",
        action="store_true",
        default=True,
        help="Enable 1-step lookahead clock-cycle pipelining (default: enabled)",
    )
    p.add_argument(
        "--no-pipeline",
        dest="pipeline",
        action="store_false",
        help="Disable 1-step lookahead pipelining (still submits forward_backward + optim_step together)",
    )
    p.add_argument(
        "--eval-every",
        type=int,
        default=None,
        help="Evaluate every N steps within each stage (default: 100 paid, 2 smoke-free)",
    )
    p.add_argument(
        "--save-every",
        type=int,
        default=None,
        help="Checkpoint every N steps within each stage (default: 25 paid, 2 smoke-free)",
    )
    p.add_argument("--seed", type=int, default=3407, help="Deterministic RNG seed")


def build_arg_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="command", required=True)

    p_plan = sub.add_parser("plan", help="Local-only dry run; writes plan.json and prints cost/savings table")
    _add_shared_plan_args(p_plan)

    p_train = sub.add_parser("train", help="Run SFT on Tinker (requires --execute; paid runs require --allow-paid)")
    _add_shared_plan_args(p_train)
    p_train.add_argument("--execute", action="store_true", help="Required confirmation to submit remote calls")
    p_train.add_argument("--allow-paid", action="store_true", help="Required confirmation when planned cost > $0.00")
    p_train.add_argument("--budget-usd", type=float, default=None, help="Hard pre-submission USD budget cap")
    p_train.add_argument("--resume", action="store_true", help="Resume from <out-dir>/state.json")
    p_train.add_argument(
        "--init-checkpoint",
        type=str,
        default=None,
        help="Optional prior Tinker LoRA state URI to continue SFT/polish from",
    )

    p_eval = sub.add_parser("eval-only", help="Score an existing Tinker checkpoint on the deterministic val split")
    _add_shared_plan_args(p_eval)
    p_eval.add_argument("--checkpoint-path", type=str, required=True, help="Tinker checkpoint state URI")
    p_eval.add_argument("--execute", action="store_true", help="Required confirmation to submit remote calls")
    p_eval.add_argument("--allow-paid", action="store_true", help="Required confirmation when planned cost > $0.00")
    p_eval.add_argument("--budget-usd", type=float, default=None, help="Hard pre-submission USD budget cap")
    return ap


def main(argv: Sequence[str] | None = None) -> int:
    ap = build_arg_parser()
    args = ap.parse_args(argv)

    rows = index_prepared_jsonl(args.prepared)
    plan = build_plan(
        rows,
        prepared_path=args.prepared,
        preset_name=args.preset,
        model_override=args.model,
        two_stage_override=args.two_stage,
        include_larrisx=args.include_larrisx,
        gold_loft_upsample=args.gold_loft_upsample,
        val_frac=args.val_frac,
        max_val_rows=args.max_val_rows,
        max_steps=args.max_steps,
        optimizer=args.optimizer,
        lr_schedule=args.lr_schedule,
        lr=args.lr,
        min_lr_ratio=args.min_lr_ratio,
        warmup_steps=args.warmup_steps,
        rank=args.rank,
        max_batch_tokens_64k=args.max_batch_tokens_64k,
        max_batch_tokens_256k=args.max_batch_tokens_256k,
        pipeline=args.pipeline,
        eval_every=args.eval_every,
        save_every=args.save_every,
        seed=args.seed,
    )

    if args.command == "plan":
        write_json_atomic(args.out_dir / "plan.json", plan)
        print(format_plan_summary(plan))
        print(f"\nWrote plan to {args.out_dir / 'plan.json'}")
        return 0

    if args.command == "train":
        print(format_plan_summary(plan))
        summary = execute_training(
            plan,
            out_dir=args.out_dir,
            execute=args.execute,
            allow_paid=args.allow_paid,
            budget_usd=args.budget_usd,
            resume=args.resume,
            init_checkpoint=args.init_checkpoint,
        )
        print(json.dumps(summary, indent=2))
        return 0

    if args.command == "eval-only":
        eval_model = args.model or plan["config"]["stage_b_model"]
        report = execute_eval_only(
            plan,
            out_dir=args.out_dir,
            checkpoint_path=args.checkpoint_path,
            eval_model=eval_model,
            execute=args.execute,
            allow_paid=args.allow_paid,
            budget_usd=args.budget_usd,
        )
        print(json.dumps(report, indent=2))
        return 0

    raise ValueError(f"Unhandled command: {args.command}")


if __name__ == "__main__":
    sys.exit(main())
