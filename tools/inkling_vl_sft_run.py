#!/usr/bin/env python3
"""Multimodal (Vision + Text) Two-Stage Pipelined Dimuon SFT Trainer for Inkling 2.

Consumes multimodal_segments.jsonl (schema_version: loft.sft.multimodal.v1) with a
streaming byte-offset index so full message/image payloads are only loaded per minibatch.

Subcommands:
  plan       Local-only dry run (zero network calls; works with plain python3).
             Writes <out-dir>/plan.json and prints bucket, image, token, step,
             2-stage (64K -> 256K) vs flat-256K cost, and savings breakdown.
  train      Executes multimodal SFT via Tinker SDK + TmlV0Renderer.
             Requires --execute; paid runs also require --allow-paid and
             --budget-usd >= planned total cost. Supports --init-checkpoint
             for continued Pass-2 multimodal polish on top of an existing LoRA
             and --resume from <out-dir>/state.json.
  eval-only  Scores an existing Tinker checkpoint on the deterministic val split.

Example (zero-cost dry-run plan):
  python3 tools/inkling_vl_sft_run.py plan \
    --dataset out/dataset/loft-multimodal-v1/multimodal_segments.jsonl \
    --out-dir out/sft/vl-plan --preset multimodal-polish

Example (free live multimodal smoke test via uv):
  UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers \
    --with tinker-cookbook --with pillow python tools/inkling_vl_sft_run.py train \
    --dataset out/dataset/loft-multimodal-v1/multimodal_segments.jsonl \
    --out-dir out/sft/vl-smoke-free --preset smoke-free --execute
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
from typing import Any, BinaryIO, Callable, Sequence

# ---------------------------------------------------------------------------
# Verified Tinker SDK (0.43.0) models & pricing (USD per 1M tokens)
# ---------------------------------------------------------------------------

CTX_64K = 65_536
CTX_256K = 262_144
SMOKE_MAX_TOKENS = 16_384
MICROUSD_PER_USD = 1_000_000

SCHEMA_VERSION_INPUT = "loft.sft.multimodal.v1"
OPTIMIZERS: tuple[str, ...] = ("dimuon", "adamw")
LR_SCHEDULES: tuple[str, ...] = ("linear", "cosine")
PRESETS: tuple[str, ...] = ("smoke-free", "multimodal-polish", "multimodal-full", "pilot")

DEFAULT_LR_BY_OPTIMIZER: dict[str, float] = {
    # Continued multimodal polish pass default on top of Pass-1 Stage-B Dimuon LoRA.
    "dimuon": 4.0e-4,
    # Conservative AdamW equivalent for continued multimodal SFT.
    "adamw": 5.0e-5,
}
DEFAULT_MAX_BATCH_TOKENS_64K = 262_144
DEFAULT_MAX_BATCH_TOKENS_256K = 393_216
SMOKE_MAX_BATCH_TOKENS_64K = 65_536
DEFAULT_MAX_SEQS_64K = 16
DEFAULT_MAX_SEQS_256K = 8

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

VAL_BUCKET_PRIORITY: tuple[str, ...] = (
    "1_gold_tinker_rollouts_loft",
    "1b_loft_multimodal_visual",
    "2a_local_loft_rollouts_serenity",
    "2b_local_loft_opus",
    "2c_local_codex_loft",
    "3b_local_agy_neon",
    "4_hf_3d_video",
    "3a_local_codex_3d_sim",
    "5b_other_multimodal",
    "5a_hf_larrisx_opus_halo",
)

DEFAULT_DATASET = Path("out/dataset/loft-multimodal-v1/multimodal_segments.jsonl")


# ---------------------------------------------------------------------------
# Data structures
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class MultimodalRowMeta:
    row_index: int
    byte_offset: int
    key: str
    source_file: str
    source_model: str
    source_study_id: str
    quality_label: str
    est_tokens: int
    image_count: int
    masked_prefix_msg_count: int
    bucket: str
    group_id: str


@dataclass(frozen=True)
class MultimodalRowPayload:
    meta: MultimodalRowMeta
    messages: list[dict[str, Any]]


@dataclass(frozen=True)
class RenderedMultimodalExample:
    meta: MultimodalRowMeta
    datum: Any
    raw_weights: list[float]
    total_tokens: int
    trained_tokens: int
    prefix_masked_tokens: int


@dataclass(frozen=True)
class PresetSpec:
    name: str
    default_model: str
    two_stage: bool
    default_max_steps: int | None = None
    default_eval_every: int = 50
    default_save_every: int = 25
    default_rank: int = 64
    default_epochs: int = 1
    default_max_batch_tokens_64k: int = DEFAULT_MAX_BATCH_TOKENS_64K
    default_max_batch_tokens_256k: int = DEFAULT_MAX_BATCH_TOKENS_256K
    default_max_seqs_64k: int = DEFAULT_MAX_SEQS_64K
    default_max_seqs_256k: int = DEFAULT_MAX_SEQS_256K
    is_smoke_free: bool = False


def build_preset(name: str) -> PresetSpec:
    if name == "smoke-free":
        return PresetSpec(
            name="smoke-free",
            default_model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
            two_stage=False,
            default_max_steps=2,
            default_eval_every=2,
            default_save_every=2,
            default_rank=32,
            default_epochs=1,
            default_max_batch_tokens_64k=SMOKE_MAX_BATCH_TOKENS_64K,
            default_max_batch_tokens_256k=SMOKE_MAX_BATCH_TOKENS_64K,
            default_max_seqs_64k=2,
            default_max_seqs_256k=2,
            is_smoke_free=True,
        )
    if name == "multimodal-polish":
        return PresetSpec(
            name="multimodal-polish",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            default_eval_every=50,
            default_save_every=25,
            default_rank=64,
            default_epochs=1,
        )
    if name == "multimodal-full":
        return PresetSpec(
            name="multimodal-full",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            default_eval_every=50,
            default_save_every=25,
            default_rank=64,
            default_epochs=1,
        )
    if name == "pilot":
        return PresetSpec(
            name="pilot",
            default_model="thinkingmachines/Inkling-2-Small",
            two_stage=True,
            default_max_steps=20,
            default_eval_every=10,
            default_save_every=10,
            default_rank=64,
            default_epochs=1,
        )
    raise ValueError(f"Unknown preset: {name}. Supported: {', '.join(PRESETS)}")


# ---------------------------------------------------------------------------
# Pricing & deterministic utilities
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
    """Conservative integer microdollar cost (1 USD = 1_000_000 microusd)."""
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
# Streaming multimodal JSONL indexer & loader
# ---------------------------------------------------------------------------

def classify_multimodal_bucket(
    source_file: str,
    source_study_id: str,
    first_system_msg: str = "",
) -> str:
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
    if "antigravity" in sfl or "agy_" in stl:
        return "3b_local_agy_neon"
    if any(needle in sfl or needle in stl for needle in ("pixelworld", "pelican", "blender", "oneshot-3d")):
        return "4_hf_3d_video"
    if "larrisx" in sfl or "larrisx" in stl or "halo" in sfl or "halo" in stl:
        return "5a_hf_larrisx_opus_halo"
    if any(needle in sfl or needle in stl for needle in ("loft", "scenes/", "studies/", "multimodal", "sculpt", "render")):
        return "1b_loft_multimodal_visual"
    return "5b_other_multimodal"


def _extract_first_system_text(messages: Any) -> str:
    if not isinstance(messages, list):
        return ""
    for msg in messages[:2]:
        if isinstance(msg, dict) and msg.get("role") == "system":
            content = msg.get("content")
            if isinstance(content, str):
                return content
            if isinstance(content, list):
                return " ".join(
                    str(p.get("text", ""))
                    for p in content
                    if isinstance(p, dict) and p.get("type") == "text"
                )
    return ""


def index_multimodal_jsonl(path: Path) -> list[MultimodalRowMeta]:
    """Single-pass streaming byte-offset index of multimodal_segments.jsonl."""
    if not path.exists():
        raise FileNotFoundError(f"Multimodal dataset JSONL not found: {path}")
    rows: list[MultimodalRowMeta] = []
    with path.open("rb") as fh:
        row_index = 0
        while True:
            offset = fh.tell()
            line = fh.readline()
            if not line:
                break
            if not line.strip():
                continue
            rec = json.loads(line)
            schema = rec.get("schema_version")
            if schema is not None and schema != SCHEMA_VERSION_INPUT:
                raise ValueError(
                    f"Unsupported schema_version at row {row_index}: {schema!r} "
                    f"(expected {SCHEMA_VERSION_INPUT!r})"
                )
            key = str(rec.get("key") or "")
            if not key:
                raise ValueError(f"Missing key at row {row_index}")
            est_tokens = int(rec["est_tokens"])
            if est_tokens < 2:
                raise ValueError(f"Invalid est_tokens at row {row_index} ({key}): {est_tokens}")
            image_count = int(rec.get("image_count") or 0)
            if image_count < 0:
                raise ValueError(f"Negative image_count at row {row_index} ({key}): {image_count}")
            masked_prefix_msg_count = int(rec.get("masked_prefix_msg_count") or 0)
            if masked_prefix_msg_count < 0:
                raise ValueError(
                    f"Negative masked_prefix_msg_count at row {row_index} ({key}): {masked_prefix_msg_count}"
                )
            messages = rec.get("messages")
            if not isinstance(messages, list) or not messages:
                raise ValueError(f"Row {row_index} ({key}) missing non-empty messages list")
            if masked_prefix_msg_count > len(messages):
                raise ValueError(
                    f"Row {row_index} ({key}) masked_prefix_msg_count={masked_prefix_msg_count} "
                    f"exceeds len(messages)={len(messages)}"
                )

            sf = str(rec.get("source_file") or "")
            st = str(rec.get("source_study_id") or "")
            first_sys = _extract_first_system_text(messages) if ".codex/sessions" in sf else ""
            explicit_bucket = str(rec.get("bucket") or "").strip()
            bucket = explicit_bucket or classify_multimodal_bucket(sf, st, first_sys)
            group_id = str(rec.get("group_id") or "") or st or sf or key

            rows.append(
                MultimodalRowMeta(
                    row_index=row_index,
                    byte_offset=offset,
                    key=key,
                    source_file=sf,
                    source_model=str(rec.get("source_model") or "unknown"),
                    source_study_id=st,
                    quality_label=str(rec.get("quality_label") or ""),
                    est_tokens=est_tokens,
                    image_count=image_count,
                    masked_prefix_msg_count=masked_prefix_msg_count,
                    bucket=bucket,
                    group_id=group_id,
                )
            )
            row_index += 1
    return rows


def load_multimodal_row(fh: BinaryIO, meta: MultimodalRowMeta) -> MultimodalRowPayload:
    """Seek directly to meta.byte_offset and load one multimodal segment's messages."""
    fh.seek(meta.byte_offset)
    raw = fh.readline()
    if not raw:
        raise ValueError(f"EOF at offset {meta.byte_offset} for key {meta.key}")
    rec = json.loads(raw)
    if str(rec.get("key") or "") != meta.key:
        raise ValueError(
            f"Key mismatch at offset {meta.byte_offset}: expected {meta.key}, got {rec.get('key')}"
        )
    messages = rec.get("messages")
    if not isinstance(messages, list) or not messages:
        raise ValueError(f"Row {meta.key} missing non-empty messages list")
    return MultimodalRowPayload(meta=meta, messages=messages)


# ---------------------------------------------------------------------------
# Multimodal message conversion, prefix masking, & batch Datum normalization
# ---------------------------------------------------------------------------

def resolve_multimodal_messages(
    messages: Sequence[dict[str, Any]],
    dataset_dir: Path,
    *,
    verify_images_exist: bool = True,
) -> list[dict[str, Any]]:
    """Convert `loft.sft.multimodal.v1` messages into `TmlV0Renderer`-compatible messages.

    Converts `{"type": "image_path", "path": "images/<hash>.jpg"}` into
    `{"type": "image", "image": str((dataset_dir / rel).resolve())}` and strips
    non-schema metadata keys (such as `train_loss_mask`).
    """
    base_dir = Path(dataset_dir).resolve()
    resolved: list[dict[str, Any]] = []
    for idx, msg in enumerate(messages):
        if not isinstance(msg, dict):
            raise ValueError(f"Message {idx} must be a dict, got {type(msg).__name__}")
        role = str(msg.get("role") or "")
        if role not in ("system", "user", "assistant", "tool"):
            raise ValueError(f"Unsupported role at message {idx}: {role!r}")

        content = msg.get("content")
        converted_content: Any
        if isinstance(content, str):
            converted_content = content
        elif isinstance(content, list):
            parts: list[dict[str, Any]] = []
            for p_idx, part in enumerate(content):
                if not isinstance(part, dict):
                    raise ValueError(f"Message {idx} part {p_idx} must be a dict")
                ptype = part.get("type")
                if ptype == "text":
                    parts.append({"type": "text", "text": str(part.get("text") or "")})
                elif ptype == "image_path":
                    rel = str(part.get("path") or "").strip()
                    if not rel:
                        raise ValueError(f"Message {idx} part {p_idx} image_path missing 'path'")
                    cand = Path(rel)
                    img_path = cand.resolve() if cand.is_absolute() else (base_dir / cand).resolve()
                    if verify_images_exist and not img_path.is_file():
                        raise FileNotFoundError(
                            f"Multimodal image not found for message {idx} part {p_idx}: {img_path}"
                        )
                    parts.append({"type": "image", "image": str(img_path)})
                elif ptype == "image":
                    img_val = part.get("image")
                    if isinstance(img_val, (str, Path)):
                        cand = Path(img_val)
                        img_path = cand.resolve() if cand.is_absolute() else (base_dir / cand).resolve()
                        if verify_images_exist and not img_path.is_file():
                            raise FileNotFoundError(
                                f"Multimodal image not found for message {idx} part {p_idx}: {img_path}"
                            )
                        parts.append({"type": "image", "image": str(img_path)})
                    elif img_val is not None:
                        parts.append({"type": "image", "image": img_val})
                    else:
                        raise ValueError(f"Message {idx} part {p_idx} image missing 'image'")
                else:
                    raise ValueError(
                        f"Unsupported multimodal content part type at message {idx} part {p_idx}: {ptype!r}"
                    )
            converted_content = parts
        elif content is None:
            converted_content = ""
        else:
            raise ValueError(f"Unsupported content type at message {idx}: {type(content).__name__}")

        clean_msg: dict[str, Any] = {"role": role, "content": converted_content}
        for opt_key in ("tool_calls", "tool_call_id", "name"):
            if opt_key in msg and msg[opt_key] is not None:
                clean_msg[opt_key] = msg[opt_key]
        resolved.append(clean_msg)
    return resolved


def _extract_tensor_list(val: Any) -> list[Any]:
    if hasattr(val, "data"):
        return list(val.data)
    if hasattr(val, "tolist"):
        return list(val.tolist())
    return list(val)


def _zero_prefix_weights(weights: Any, plen: int) -> Any:
    if plen <= 0:
        return weights
    if hasattr(weights, "clone"):
        out = weights.clone()
        out[:plen] = 0.0
        return out
    out_list = list(weights)
    end = min(plen, len(out_list))
    for i in range(end):
        out_list[i] = 0.0
    return out_list


def _call_build_supervised_example(
    renderer: Any,
    messages: list[dict[str, Any]],
    *,
    train_on_what: Any,
    effort: float | None = None,
) -> tuple[Any, Any]:
    if effort is not None:
        return renderer.build_supervised_example(
            messages,
            train_on_what=train_on_what,
            effort=effort,
        )
    return renderer.build_supervised_example(
        messages,
        train_on_what=train_on_what,
    )


def render_multimodal_example(
    payload: MultimodalRowPayload,
    *,
    dataset_dir: Path,
    renderer: Any,
    max_length: int,
    train_on_what: Any,
    datum_fn: Callable[..., Any],
    effort: float | None = None,
    verify_images_exist: bool = True,
) -> RenderedMultimodalExample:
    """Render one multimodal conversation into a right-shifted Tinker Datum.

    Handles:
      1. Relative `image_path` -> `{"type": "image", "image": "<abs_path>"}` conversion.
      2. Exact prefix masking when `masked_prefix_msg_count > 0` by rendering
         `messages[:masked_prefix_msg_count]` separately to measure `plen` and
         zeroing `weights[:plen] = 0.0` before calling `datum_from_model_input_weights`.
      3. Truncation to `max_length=tier_ctx` via `datum_from_model_input_weights`.
    """
    resolved = resolve_multimodal_messages(
        payload.messages,
        dataset_dir=dataset_dir,
        verify_images_exist=verify_images_exist,
    )
    model_input, weights = _call_build_supervised_example(
        renderer,
        resolved,
        train_on_what=train_on_what,
        effort=effort,
    )

    prefix_count = payload.meta.masked_prefix_msg_count
    prefix_masked_tokens = 0
    if prefix_count > 0:
        if prefix_count > len(resolved):
            raise ValueError(
                f"Row {payload.meta.key}: masked_prefix_msg_count={prefix_count} > len(messages)={len(resolved)}"
            )
        prefix_msgs = resolved[:prefix_count]
        # Only assistant messages carry non-zero weights in TmlV0Renderer; if the
        # masked prefix has any assistant turn, render it to find its exact token length.
        if any(m["role"] == "assistant" for m in prefix_msgs):
            prefix_mi, _ = _call_build_supervised_example(
                renderer,
                prefix_msgs,
                train_on_what=train_on_what,
                effort=effort,
            )
            prefix_masked_tokens = int(prefix_mi.length)
            weights = _zero_prefix_weights(weights, prefix_masked_tokens)

    datum = datum_fn(model_input, weights, max_length=max_length)
    raw_weights = [float(w) for w in _extract_tensor_list(datum.loss_fn_inputs["weights"])]
    target_tokens = _extract_tensor_list(datum.loss_fn_inputs["target_tokens"])
    if len(raw_weights) != len(target_tokens):
        raise ValueError(
            f"Row {payload.meta.key}: weights len ({len(raw_weights)}) != target_tokens len ({len(target_tokens)})"
        )
    trained_tokens = sum(1 for w in raw_weights if w > 0.0)
    if trained_tokens <= 0:
        raise ValueError(
            f"Row {payload.meta.key} has zero supervised assistant tokens after "
            f"prefix masking (prefix_msgs={prefix_count}) and max_length={max_length}"
        )
    total_tokens = len(target_tokens) + 1
    return RenderedMultimodalExample(
        meta=payload.meta,
        datum=datum,
        raw_weights=raw_weights,
        total_tokens=total_tokens,
        trained_tokens=trained_tokens,
        prefix_masked_tokens=prefix_masked_tokens,
    )


def normalize_batch_datums(
    examples: Sequence[RenderedMultimodalExample],
    *,
    normalize_by_batch: bool = True,
    tinker_mod: Any | None = None,
) -> list[Any]:
    """Scale each datum's weights by 1 / total_batch_trained_tokens for exact batch mean CE."""
    if not examples:
        raise ValueError("Empty multimodal batch")
    if not normalize_by_batch:
        return [ex.datum for ex in examples]

    total_trained = sum(ex.trained_tokens for ex in examples)
    if total_trained <= 0:
        raise ValueError("Batch has zero trained assistant tokens")
    divisor = float(total_trained)

    if tinker_mod is None:
        import tinker as tinker_mod

    normalized: list[Any] = []
    for ex in examples:
        scaled = [w / divisor for w in ex.raw_weights]
        if hasattr(tinker_mod, "TensorData"):
            w_field: Any = tinker_mod.TensorData(
                data=scaled,
                dtype="float32",
                shape=[len(scaled)],
            )
        else:
            w_field = scaled
        loss_inputs = dict(ex.datum.loss_fn_inputs)
        loss_inputs["weights"] = w_field
        normalized.append(
            tinker_mod.Datum(
                model_input=ex.datum.model_input,
                loss_fn_inputs=loss_inputs,
            )
        )
    return normalized


def compute_multimodal_assistant_nll(
    examples: Sequence[RenderedMultimodalExample],
    logprobs_list: Sequence[Any],
) -> tuple[float, int]:
    """Compute exact assistant-token mean NLL locally over all positive-weight positions."""
    if not examples or len(examples) != len(logprobs_list):
        raise ValueError("Mismatched rendered examples and logprobs lengths")
    total_nll = 0.0
    total_tokens = 0
    for ex, lp in zip(examples, logprobs_list, strict=True):
        expected_len = len(ex.raw_weights)
        if hasattr(lp, "tolist") and hasattr(lp, "shape"):
            if tuple(lp.shape) != (expected_len,):
                raise ValueError(
                    f"Logprob shape mismatch for {ex.meta.key}: {tuple(lp.shape)} != ({expected_len},)"
                )
            vals = lp.tolist()
        else:
            vals = list(lp)
            if len(vals) != expected_len:
                raise ValueError(
                    f"Logprob length mismatch for {ex.meta.key}: {len(vals)} != {expected_len}"
                )
        seq_nll = 0.0
        seq_toks = 0
        for logp, w in zip(vals, ex.raw_weights, strict=True):
            v = float(logp)
            if not math.isfinite(v):
                raise ValueError(f"Non-finite logprob in sequence {ex.meta.key}")
            if w > 0.0:
                seq_nll -= v
                seq_toks += 1
        if seq_toks != ex.trained_tokens:
            raise ValueError(
                f"Trained token mismatch for {ex.meta.key}: {seq_toks} != {ex.trained_tokens}"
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
# Zero-leakage grouped train/val split & token-budgeted batch packing
# ---------------------------------------------------------------------------

def select_smoke_free_split(
    rows: Sequence[MultimodalRowMeta],
    *,
    seed: int = 3407,
    max_tokens: int = SMOKE_MAX_TOKENS,
) -> tuple[list[MultimodalRowMeta], list[MultimodalRowMeta]]:
    """Select up to 4 short train rows (preferring image rows) and 2 disjoint-group val rows."""
    short = [r for r in rows if r.est_tokens <= max_tokens]
    if len(short) < 6:
        short = [r for r in rows if r.est_tokens <= CTX_64K]
    if len(short) < 2:
        raise ValueError(
            f"smoke-free requires at least 2 rows <= {CTX_64K} est_tokens, found {len(short)}"
        )

    # Prefer rows with images first, then shortest sequences, tie-broken deterministically.
    ordered = sorted(
        short,
        key=lambda r: (0 if r.image_count > 0 else 1, r.est_tokens, stable_hash(f"{seed}:vl_smoke:{r.key}")),
    )

    train: list[MultimodalRowMeta] = []
    used_keys: set[str] = set()
    train_groups: set[str] = set()

    def _pick(predicate: Callable[[MultimodalRowMeta], bool]) -> MultimodalRowMeta | None:
        for r in ordered:
            if r.key in used_keys:
                continue
            if predicate(r):
                used_keys.add(r.key)
                train_groups.add(r.group_id)
                train.append(r)
                return r
        return None

    target_train = min(4, max(1, len(ordered) - 2))
    while len(train) < target_train:
        if _pick(lambda r: r.image_count > 0 and r.group_id not in train_groups) is not None:
            continue
        if _pick(lambda r: r.group_id not in train_groups) is not None:
            continue
        if _pick(lambda _r: True) is None:
            break

    val: list[MultimodalRowMeta] = []
    val_groups: set[str] = set()
    for predicate in (
        lambda r: r.group_id not in train_groups and r.image_count > 0,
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
    rows: Sequence[MultimodalRowMeta],
    *,
    val_frac: float = 0.05,
    max_val_rows: int = 24,
    seed: int = 3407,
) -> tuple[list[MultimodalRowMeta], list[MultimodalRowMeta]]:
    """Zero-leakage grouped train/val split.

    Every row sharing a `group_id` is assigned atomically to train OR val.
    """
    if not 0.0 <= val_frac < 0.5:
        raise ValueError(f"val_frac must be in [0, 0.5), got {val_frac}")
    if max_val_rows < 0:
        raise ValueError(f"max_val_rows must be >= 0, got {max_val_rows}")
    if max_val_rows == 0 or val_frac == 0.0 or not rows:
        return list(rows), []

    by_group: dict[str, list[MultimodalRowMeta]] = defaultdict(list)
    for r in rows:
        by_group[r.group_id].append(r)

    bucket_groups: dict[str, list[str]] = defaultdict(list)
    for gid, g_rows in by_group.items():
        primary_bucket = Counter(r.bucket for r in g_rows).most_common(1)[0][0]
        bucket_groups[primary_bucket].append(gid)

    for bucket, gids in bucket_groups.items():
        gids.sort(key=lambda gid: stable_hash(f"{seed}:vl_val:{bucket}:{gid}"))

    eligible_buckets = [b for b in VAL_BUCKET_PRIORITY if len(bucket_groups.get(b, [])) >= 3]
    for b in sorted(bucket_groups):
        if b not in eligible_buckets and len(bucket_groups[b]) >= 3:
            eligible_buckets.append(b)

    val_gids: set[str] = set()
    val_count = 0
    bucket_val_groups: Counter[str] = Counter()
    per_bucket_soft_cap = max(2, max_val_rows // max(1, len(eligible_buckets)))
    max_long_val_rows = 2
    long_val_count = 0

    def _group_long_rows(gid: str) -> int:
        return sum(1 for r in by_group[gid] if r.est_tokens > CTX_64K)

    # Pass 1: >= 1 val group per eligible bucket (prefer compact <=64K groups).
    for bucket in eligible_buckets:
        gids = bucket_groups[bucket]
        candidates = sorted(
            [gid for gid in gids if gid not in val_gids],
            key=lambda gid: (
                0 if len(by_group[gid]) <= per_bucket_soft_cap else 1,
                0 if _group_long_rows(gid) == 0 else 1,
                stable_hash(f"{seed}:vl_val:{bucket}:{gid}"),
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

    # Include up to 2 >64K val rows if available so Stage B measures long-context VL NLL.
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

    # Pass 2: top up each eligible bucket to round(n_groups * val_frac), keeping >=2 train groups.
    for bucket in eligible_buckets:
        gids = bucket_groups[bucket]
        target_groups = min(max(1, round(len(gids) * val_frac)), len(gids) - 2)
        if bucket_val_groups[bucket] >= target_groups:
            continue
        ordered_fill = sorted(
            [gid for gid in gids if gid not in val_gids],
            key=lambda gid: (
                0 if _group_long_rows(gid) == 0 else 1,
                stable_hash(f"{seed}:vl_val:{bucket}:{gid}"),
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


def pack_batches(
    rows: Sequence[MultimodalRowMeta],
    *,
    max_batch_tokens: int,
    context_limit: int,
    max_seqs_per_batch: int = 16,
) -> list[list[MultimodalRowMeta]]:
    """Pack rows into token-budgeted minibatches without ever exceeding context_limit."""
    if max_batch_tokens <= 0 or max_seqs_per_batch <= 0:
        raise ValueError("max_batch_tokens and max_seqs_per_batch must be positive")
    for r in rows:
        if r.est_tokens > context_limit:
            raise ValueError(
                f"Row {r.key} ({r.est_tokens} est_tokens) exceeds tier context_limit {context_limit}"
            )

    batches: list[list[MultimodalRowMeta]] = []
    cur: list[MultimodalRowMeta] = []
    cur_tokens = 0
    for r in rows:
        if cur and (cur_tokens + r.est_tokens > max_batch_tokens or len(cur) >= max_seqs_per_batch):
            batches.append(cur)
            cur = []
            cur_tokens = 0
        cur.append(r)
        cur_tokens += r.est_tokens
        if cur_tokens >= max_batch_tokens or len(cur) >= max_seqs_per_batch:
            batches.append(cur)
            cur = []
            cur_tokens = 0
    if cur:
        batches.append(cur)
    return batches


# ---------------------------------------------------------------------------
# Optimizer configs & LR schedule
# ---------------------------------------------------------------------------

def default_lr_for_optimizer(optimizer: str) -> float:
    try:
        return DEFAULT_LR_BY_OPTIMIZER[optimizer]
    except KeyError as exc:
        raise ValueError(
            f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}"
        ) from exc


def build_optimizer_config(optimizer: str, *, tinker_types: Any | None = None) -> Any:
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
    decay = (1.0 - progress) if schedule == "linear" else 0.5 * (1.0 + math.cos(math.pi * progress))
    return base_lr * (min_lr_ratio + (1.0 - min_lr_ratio) * decay)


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
# Planning (2-stage 64K -> 256K schedule & exact cost/savings breakdown)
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
    rows: Sequence[MultimodalRowMeta],
    *,
    dataset_path: Path,
    preset_name: str,
    model_override: str | None = None,
    two_stage_override: bool | None = None,
    val_frac: float = 0.05,
    max_val_rows: int = 24,
    max_steps: int | None = None,
    epochs: int | None = None,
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
    init_checkpoint: str | None = None,
    effort: float | None = None,
    seed: int = 3407,
) -> dict[str, Any]:
    if optimizer not in OPTIMIZERS:
        raise ValueError(f"Unsupported optimizer '{optimizer}'. Supported: {', '.join(OPTIMIZERS)}")
    if lr_schedule not in LR_SCHEDULES:
        raise ValueError(f"Unsupported lr_schedule '{lr_schedule}'. Supported: {', '.join(LR_SCHEDULES)}")

    preset = build_preset(preset_name)
    base_model = model_override or preset.default_model
    two_stage = preset.two_stage if two_stage_override is None else two_stage_override
    stage_a_model, stage_b_model = resolve_stage_models(base_model, two_stage)
    eff_eval_every = preset.default_eval_every if eval_every is None else eval_every
    eff_save_every = preset.default_save_every if save_every is None else save_every
    eff_max_steps = preset.default_max_steps if max_steps is None else max_steps
    eff_epochs = preset.default_epochs if epochs is None else int(epochs)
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
    if eff_epochs < 1:
        raise ValueError(f"epochs must be >= 1, got {eff_epochs}")
    if not math.isfinite(eff_lr) or eff_lr <= 0.0:
        raise ValueError(f"lr must be finite and > 0, got {eff_lr}")
    if not math.isfinite(min_lr_ratio) or not 0.0 <= min_lr_ratio <= 1.0:
        raise ValueError(f"min_lr_ratio must be in [0, 1], got {min_lr_ratio}")
    if effort is not None and (not math.isfinite(effort) or not 0.0 <= effort < 1.0):
        raise ValueError(f"effort must be finite in [0.0, 1.0), got {effort}")

    stage_a_ctx = int(get_model_spec(stage_a_model)["context_limit"])
    stage_b_ctx = int(get_model_spec(stage_b_model)["context_limit"])
    max_supported_ctx = stage_b_ctx if two_stage else stage_a_ctx

    all_buckets = sorted({r.bucket for r in rows})
    corpus_by_bucket: dict[str, dict[str, int]] = {}
    for b in all_buckets:
        b_rows = [r for r in rows if r.bucket == b]
        corpus_by_bucket[b] = {
            "rows": len(b_rows),
            "groups": len({r.group_id for r in b_rows}),
            "rows_le64k": sum(1 for r in b_rows if r.est_tokens <= CTX_64K),
            "rows_gt64k": sum(1 for r in b_rows if r.est_tokens > CTX_64K),
            "images": sum(r.image_count for r in b_rows),
            "est_tokens": sum(r.est_tokens for r in b_rows),
        }

    dropped_over_ctx = sum(1 for r in rows if r.est_tokens > max_supported_ctx)
    if preset.is_smoke_free:
        selected_train, val_rows = select_smoke_free_split(rows, seed=seed)
        train_pool_count = len(selected_train)
    else:
        eligible = [r for r in rows if r.est_tokens <= max_supported_ctx]
        train_pool, val_rows = split_train_val_grouped(
            eligible,
            val_frac=val_frac,
            max_val_rows=max_val_rows,
            seed=seed,
        )
        train_pool_count = len(train_pool)
        selected_train = list(train_pool)

    if {r.group_id for r in selected_train} & {r.group_id for r in val_rows}:
        raise AssertionError("Group leakage detected between selected train and val!")

    if two_stage:
        stage_a_base = [r for r in selected_train if r.est_tokens <= CTX_64K]
        stage_b_base = [r for r in selected_train if CTX_64K < r.est_tokens <= CTX_256K]
    else:
        stage_a_base = [r for r in selected_train if r.est_tokens <= stage_a_ctx]
        stage_b_base = []

    stage_a_batches: list[list[MultimodalRowMeta]] = []
    stage_b_batches: list[list[MultimodalRowMeta]] = []
    for ep in range(eff_epochs):
        if stage_a_base:
            ep_a = list(stage_a_base)
            random.Random(int(stable_hash(f"{seed}:vl_shuffle:a:ep{ep}")[:16], 16)).shuffle(ep_a)
            stage_a_batches.extend(
                pack_batches(
                    ep_a,
                    max_batch_tokens=eff_batch_tokens_64k,
                    context_limit=stage_a_ctx,
                    max_seqs_per_batch=eff_max_seqs_a,
                )
            )
        if stage_b_base:
            ep_b = list(stage_b_base)
            random.Random(int(stable_hash(f"{seed}:vl_shuffle:b:ep{ep}")[:16], 16)).shuffle(ep_b)
            stage_b_batches.extend(
                pack_batches(
                    ep_b,
                    max_batch_tokens=eff_batch_tokens_256k,
                    context_limit=stage_b_ctx,
                    max_seqs_per_batch=eff_max_seqs_b,
                )
            )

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
        raise ValueError("Planned multimodal schedule has 0 training steps")

    eff_warmup = (
        (0 if total_steps <= 4 else max(1, min(10, int(round(0.05 * total_steps)))))
        if warmup_steps is None
        else warmup_steps
    )

    val_le64k = [r for r in val_rows if r.est_tokens <= stage_a_ctx]
    val_all_b = [r for r in val_rows if r.est_tokens <= stage_b_ctx]

    stage_a_eval_steps = _eval_step_indices(len(stage_a_batches), eff_eval_every, include_step_zero=True)
    stage_b_eval_steps = _eval_step_indices(len(stage_b_batches), eff_eval_every, include_step_zero=True)
    stage_a_save_steps = _save_step_indices(len(stage_a_batches), eff_save_every)
    stage_b_save_steps = _save_step_indices(len(stage_b_batches), eff_save_every)

    stage_a_train_rows = [r for b in stage_a_batches for r in b]
    stage_b_train_rows = [r for b in stage_b_batches for r in b]
    stage_a_train_tokens = sum(r.est_tokens for r in stage_a_train_rows)
    stage_b_train_tokens = sum(r.est_tokens for r in stage_b_train_rows)
    stage_a_images = sum(r.image_count for r in stage_a_train_rows)
    stage_b_images = sum(r.image_count for r in stage_b_train_rows)

    val_le64k_tokens = sum(r.est_tokens for r in val_le64k)
    val_all_b_tokens = sum(r.est_tokens for r in val_all_b)

    stage_a_train_micro = train_cost_microusd(stage_a_train_tokens, stage_a_model)
    stage_b_train_micro = train_cost_microusd(stage_b_train_tokens, stage_b_model)

    stage_a_val_tokens_total = len(stage_a_eval_steps) * val_le64k_tokens
    stage_b_val_tokens_total = len(stage_b_eval_steps) * val_all_b_tokens
    stage_a_val_micro = train_cost_microusd(stage_a_val_tokens_total, stage_a_model)
    stage_b_val_micro = train_cost_microusd(stage_b_val_tokens_total, stage_b_model)
    val_total_micro = stage_a_val_micro + stage_b_val_micro

    total_micro = stage_a_train_micro + stage_b_train_micro + val_total_micro

    flat_256k_model = get_model_spec(base_model)["model_256k"]
    flat_train_micro = train_cost_microusd(stage_a_train_tokens + stage_b_train_tokens, flat_256k_model)
    flat_val_micro = train_cost_microusd(stage_a_val_tokens_total + stage_b_val_tokens_total, flat_256k_model)
    flat_total_micro = flat_train_micro + flat_val_micro
    savings_micro = flat_total_micro - total_micro
    savings_pct = (savings_micro / flat_total_micro * 100.0) if flat_total_micro > 0 else 0.0

    planned_by_bucket: dict[str, dict[str, Any]] = {}
    for b in all_buckets:
        ta = [r for r in stage_a_train_rows if r.bucket == b]
        tb = [r for r in stage_b_train_rows if r.bucket == b]
        vr = [r for r in val_rows if r.bucket == b]
        if not (ta or tb or vr):
            continue
        tok_a = sum(r.est_tokens for r in ta)
        tok_b = sum(r.est_tokens for r in tb)
        c_2s = microusd_to_usd(
            train_cost_microusd(tok_a, stage_a_model) + train_cost_microusd(tok_b, stage_b_model)
        )
        c_flat = microusd_to_usd(train_cost_microusd(tok_a + tok_b, flat_256k_model))
        planned_by_bucket[b] = {
            "train_rows_stage_a": len(ta),
            "train_rows_stage_b": len(tb),
            "train_rows_total": len(ta) + len(tb),
            "train_images_total": sum(r.image_count for r in ta + tb),
            "val_rows": len(vr),
            "val_images": sum(r.image_count for r in vr),
            "train_tokens_stage_a": tok_a,
            "train_tokens_stage_b": tok_b,
            "train_tokens_total": tok_a + tok_b,
            "val_tokens": sum(r.est_tokens for r in vr),
            "train_cost_2stage_usd": round(c_2s, 6),
            "train_cost_flat256k_usd": round(c_flat, 6),
        }

    def _serialize_row_ref(r: MultimodalRowMeta) -> dict[str, Any]:
        return {
            "row_index": r.row_index,
            "byte_offset": r.byte_offset,
            "key": r.key,
            "bucket": r.bucket,
            "group_id": r.group_id,
            "source_model": r.source_model,
            "source_study_id": r.source_study_id,
            "quality_label": r.quality_label,
            "est_tokens": r.est_tokens,
            "image_count": r.image_count,
            "masked_prefix_msg_count": r.masked_prefix_msg_count,
        }

    plan_body: dict[str, Any] = {
        "schema_version": "loft.inkling.vl_sft.plan.v1",
        "created_at": utc_now(),
        "dataset_path": str(dataset_path),
        "preset": preset_name,
        "config": {
            "base_model": base_model,
            "two_stage": two_stage,
            "stage_a_model": stage_a_model,
            "stage_b_model": stage_b_model,
            "flat_256k_model": flat_256k_model,
            "init_checkpoint": init_checkpoint,
            "val_frac": val_frac,
            "max_val_rows": max_val_rows,
            "max_steps": eff_max_steps,
            "epochs": eff_epochs,
            "optimizer": optimizer,
            "lr_schedule": lr_schedule,
            "lr": eff_lr,
            "min_lr_ratio": min_lr_ratio,
            "warmup_steps": eff_warmup,
            "rank": eff_rank,
            "effort": effort,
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
            "total_images": sum(r.image_count for r in rows),
            "dropped_over_context": dropped_over_ctx,
            "train_pool_rows": train_pool_count,
            "by_bucket": corpus_by_bucket,
        },
        "summary": {
            "train_rows_stage_a": len(stage_a_train_rows),
            "train_rows_stage_b": len(stage_b_train_rows),
            "train_rows_total": len(stage_a_train_rows) + len(stage_b_train_rows),
            "train_images_stage_a": stage_a_images,
            "train_images_stage_b": stage_b_images,
            "train_images_total": stage_a_images + stage_b_images,
            "val_rows_total": len(val_rows),
            "val_rows_le64k": len(val_le64k),
            "val_rows_gt64k": len(val_all_b) - len(val_le64k),
            "val_images_total": sum(r.image_count for r in val_rows),
            "stage_a_steps": len(stage_a_batches),
            "stage_b_steps": len(stage_b_batches),
            "total_steps": total_steps,
            "stage_a_avg_seqs_per_step": round(len(stage_a_train_rows) / len(stage_a_batches), 2)
            if stage_a_batches
            else 0.0,
            "stage_a_avg_tokens_per_step": round(stage_a_train_tokens / len(stage_a_batches), 1)
            if stage_a_batches
            else 0.0,
            "stage_b_avg_seqs_per_step": round(len(stage_b_train_rows) / len(stage_b_batches), 2)
            if stage_b_batches
            else 0.0,
            "stage_b_avg_tokens_per_step": round(stage_b_train_tokens / len(stage_b_batches), 1)
            if stage_b_batches
            else 0.0,
            "stage_a_train_tokens": stage_a_train_tokens,
            "stage_b_train_tokens": stage_b_train_tokens,
            "total_train_tokens": stage_a_train_tokens + stage_b_train_tokens,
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
    plan_body["plan_sha256"] = stable_hash(
        json.dumps({"config": plan_body["config"], "schedule": plan_body["schedule"]}, sort_keys=True)
    )
    return plan_body


def format_plan_summary(plan: dict[str, Any]) -> str:
    cfg = plan["config"]
    summ = plan["summary"]
    costs = plan["costs"]
    lines = [
        f"=== Inkling Multimodal (VL) SFT Plan: preset={plan['preset']} | two_stage={cfg['two_stage']} | "
        f"opt={cfg['optimizer']} | pipeline={cfg['pipeline']} ===",
        f"Dataset:    {plan['dataset_path']} ({plan['corpus']['total_rows']} rows, {plan['corpus']['total_images']} images)",
        f"Init Ckpt:  {cfg['init_checkpoint'] or '(fresh LoRA)'}",
        f"Stage A:    {cfg['stage_a_model']}  | {summ['train_rows_stage_a']} rows ({summ['train_images_stage_a']} imgs) | "
        f"{summ['stage_a_train_tokens']/1e6:.2f}M est tok | {summ['stage_a_steps']} steps "
        f"(avg {summ['stage_a_avg_seqs_per_step']:.2f} seqs / {summ['stage_a_avg_tokens_per_step']/1e3:.1f}K tok/step) | "
        f"${costs['stage_a_train_usd']:.2f}",
        f"Stage B:    {cfg['stage_b_model']}  | {summ['train_rows_stage_b']} rows ({summ['train_images_stage_b']} imgs) | "
        f"{summ['stage_b_train_tokens']/1e6:.2f}M est tok | {summ['stage_b_steps']} steps "
        f"(avg {summ['stage_b_avg_seqs_per_step']:.2f} seqs / {summ['stage_b_avg_tokens_per_step']/1e3:.1f}K tok/step) | "
        f"${costs['stage_b_train_usd']:.2f}",
        f"Validation: {summ['val_rows_total']} rows ({summ['val_images_total']} imgs; <=64K: {summ['val_rows_le64k']}, "
        f">64K: {summ['val_rows_gt64k']}) | passes A={summ['stage_a_eval_passes']} B={summ['stage_b_eval_passes']} | "
        f"${costs['val_total_usd']:.2f}",
        f"Total Cost: ${costs['total_usd']:.2f}  (Flat 256K: ${costs['flat_256k_total_usd']:.2f} | "
        f"Saved: ${costs['savings_vs_flat_256k_usd']:.2f} / {costs['savings_vs_flat_256k_pct']:.1f}%)",
        f"Opt/LR:     optimizer={cfg['optimizer']} | schedule={cfg['lr_schedule']} | "
        f"lr={cfg['lr']:.2e} -> {cfg['lr']*cfg['min_lr_ratio']:.2e} "
        f"(warmup={cfg['warmup_steps']}, epochs={cfg['epochs']}, total_steps={summ['total_steps']}, "
        f"rank={cfg['rank']}, save_every={cfg['save_every']}, eval_every={cfg['eval_every']})",
        "",
        f"{'Bucket':34s} {'TrA':>4s} {'TrB':>4s} {'Imgs':>5s} {'Val':>3s} {'TokA(M)':>8s} {'TokB(M)':>8s} {'2S($)':>8s} {'Flat($)':>8s}",
        "-" * 91,
    ]
    for b in sorted(plan["by_bucket"]):
        d = plan["by_bucket"][b]
        lines.append(
            f"{b:34s} {d['train_rows_stage_a']:4d} {d['train_rows_stage_b']:4d} "
            f"{d['train_images_total']:5d} {d['val_rows']:3d} "
            f"{d['train_tokens_stage_a']/1e6:8.2f} {d['train_tokens_stage_b']/1e6:8.2f} "
            f"{d['train_cost_2stage_usd']:8.2f} {d['train_cost_flat256k_usd']:8.2f}"
        )
    lines.append("-" * 91)
    lines.append(
        f"{'TOTAL (train only)':34s} {summ['train_rows_stage_a']:4d} {summ['train_rows_stage_b']:4d} "
        f"{summ['train_images_total']:5d} {summ['val_rows_total']:3d} "
        f"{summ['stage_a_train_tokens']/1e6:8.2f} {summ['stage_b_train_tokens']/1e6:8.2f} "
        f"{costs['stage_a_train_usd'] + costs['stage_b_train_usd']:8.2f} "
        f"{costs['flat_256k_train_usd']:8.2f}"
    )
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Environment loading & Tinker multimodal runtime execution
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


def build_tinker_vl_renderer(model_name: str) -> tuple[Any, Any, Callable[..., Any]]:
    """Load Inkling TmlV0Renderer, TrainOnWhat.ALL_ASSISTANT_MESSAGES, and datum builder."""
    from tinker_cookbook import model_info
    from tinker_cookbook.renderers import TrainOnWhat, get_renderer
    from tinker_cookbook.supervised.common import datum_from_model_input_weights
    from tinker_cookbook.tokenizer_utils import get_tokenizer

    tokenizer = get_tokenizer(model_name)
    renderer_name = model_info.get_recommended_renderer_name(model_name)
    renderer = get_renderer(renderer_name, tokenizer)
    return renderer, TrainOnWhat.ALL_ASSISTANT_MESSAGES, datum_from_model_input_weights


def _row_meta_from_ref(ref: dict[str, Any]) -> MultimodalRowMeta:
    return MultimodalRowMeta(
        row_index=int(ref["row_index"]),
        byte_offset=int(ref["byte_offset"]),
        key=str(ref["key"]),
        source_file="",
        source_model=str(ref.get("source_model") or "unknown"),
        source_study_id=str(ref.get("source_study_id") or ""),
        quality_label=str(ref.get("quality_label") or ""),
        est_tokens=int(ref["est_tokens"]),
        image_count=int(ref.get("image_count") or 0),
        masked_prefix_msg_count=int(ref.get("masked_prefix_msg_count") or 0),
        bucket=str(ref["bucket"]),
        group_id=str(ref["group_id"]),
    )


def _append_event(path: Path, event: dict[str, Any]) -> None:
    record = {"time": utc_now(), **event}
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record) + "\n")
        fh.flush()
    print(json.dumps(record), flush=True)


def _extract_logprobs(result: Any, examples: Sequence[RenderedMultimodalExample]) -> list[Any]:
    outputs = result.loss_fn_outputs
    if len(outputs) != len(examples):
        raise ValueError(
            f"Tinker returned {len(outputs)} outputs for {len(examples)} multimodal sequences"
        )
    extracted: list[Any] = []
    for out in outputs:
        lp = out["logprobs"]
        if hasattr(lp, "to_torch"):
            lp = lp.to_torch().detach()
        extracted.append(lp)
    return extracted


def _render_batch_refs(
    *,
    fh: BinaryIO,
    batch_refs: Sequence[dict[str, Any]],
    dataset_dir: Path,
    renderer: Any,
    max_length: int,
    train_on_what: Any,
    datum_fn: Callable[..., Any],
    effort: float | None = None,
) -> list[RenderedMultimodalExample]:
    rendered: list[RenderedMultimodalExample] = []
    for ref in batch_refs:
        meta = _row_meta_from_ref(ref)
        payload = load_multimodal_row(fh, meta)
        ex = render_multimodal_example(
            payload,
            dataset_dir=dataset_dir,
            renderer=renderer,
            max_length=max_length,
            train_on_what=train_on_what,
            datum_fn=datum_fn,
            effort=effort,
        )
        rendered.append(ex)
    return rendered


def run_validation_pass(
    *,
    client: Any,
    model: str,
    context_limit: int,
    fh: BinaryIO,
    dataset_dir: Path,
    val_refs: Sequence[dict[str, Any]],
    ledger: BudgetLedger,
    stage: str,
    step: int,
    max_batch_tokens: int,
    renderer: Any,
    train_on_what: Any,
    datum_fn: Callable[..., Any],
    effort: float | None = None,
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
    total_images = 0

    for batch_metas in val_batches:
        examples = [
            render_multimodal_example(
                load_multimodal_row(fh, m),
                dataset_dir=dataset_dir,
                renderer=renderer,
                max_length=context_limit,
                train_on_what=train_on_what,
                datum_fn=datum_fn,
                effort=effort,
            )
            for m in batch_metas
        ]
        batch_tokens = sum(ex.total_tokens for ex in examples)
        total_input_tokens += batch_tokens
        total_images += sum(ex.meta.image_count for ex in examples)
        ledger.reserve(
            operation="forward",
            model=model,
            tokens=batch_tokens,
            stage=stage,
            step=step,
            note=f"vl val batch ({len(examples)} rows)",
        )
        datums = normalize_batch_datums(examples, normalize_by_batch=False, tinker_mod=tinker_mod)
        result = client.forward(datums, "cross_entropy").result()
        logprobs = _extract_logprobs(result, examples)
        for ex, lp in zip(examples, logprobs, strict=True):
            nll, toks = compute_multimodal_assistant_nll([ex], [lp])
            bucket_num[ex.meta.bucket] += nll * toks
            bucket_den[ex.meta.bucket] += toks
            tier = "le64k" if ex.total_tokens <= CTX_64K else "gt64k"
            tier_num[tier] += nll * toks
            tier_den[tier] += toks

    total_asst = sum(bucket_den.values())
    overall_nll = sum(bucket_num.values()) / total_asst
    if not math.isfinite(overall_nll):
        raise ValueError(f"Non-finite validation NLL: {overall_nll}")
    return {
        "val_nll": round(overall_nll, 6),
        "val_rows": len(metas),
        "val_images": total_images,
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
    examples: list[RenderedMultimodalExample]
    batch_tokens: int
    batch_images: int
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
    dataset_dir: Path,
    ledger: BudgetLedger,
    plan: dict[str, Any],
    state: dict[str, Any],
    state_path: Path,
    events_path: Path,
    run_name: str,
    renderer: Any,
    train_on_what: Any,
    datum_fn: Callable[..., Any],
    tinker_mod: Any | None = None,
    tinker_types: Any | None = None,
) -> tuple[float | None, dict[str, Any]]:
    """Run multimodal training steps for one stage with 1-step lookahead pipelining."""
    cfg = plan["config"]
    total_steps = int(plan["summary"]["total_steps"])
    optimizer = str(cfg.get("optimizer", "dimuon"))
    lr_schedule = str(cfg.get("lr_schedule", "linear"))
    pipeline = bool(cfg.get("pipeline", True))
    base_lr = float(cfg["lr"])
    min_lr_ratio = float(cfg["min_lr_ratio"])
    warmup_steps = int(cfg["warmup_steps"])
    effort = cfg.get("effort")

    last_train_loss: float | None = None
    last_val_metrics: dict[str, Any] = {}
    pending: _PendingTrainStep | None = None
    next_global_step = int(state["global_step"])

    def _finalize_pending(step_obj: _PendingTrainStep) -> float:
        nonlocal last_train_loss
        fb_result = step_obj.fb_fut.result()
        logprobs = _extract_logprobs(fb_result, step_obj.examples)
        loss, scored_tokens = compute_multimodal_assistant_nll(step_obj.examples, logprobs)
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
                "rows": len(step_obj.examples),
                "images": step_obj.batch_images,
                "input_tokens": step_obj.batch_tokens,
                "assistant_tokens": scored_tokens,
                "buckets": dict(Counter(ex.meta.bucket for ex in step_obj.examples)),
                "step_seconds": round(step_sec, 3),
                "reserved_usd": ledger.reserved_usd,
            },
        )
        return loss

    def _run_barriers(stage_step: int, global_step: int, loss: float) -> None:
        nonlocal last_val_metrics
        if stage_step in save_steps:
            ckpt_name = f"{run_name}-{stage_name}-step{stage_step:04d}"
            # Tinker SDK strictly requires dict[str, str] for user_metadata.
            meta_payload: dict[str, str] = {
                "modality": "multimodal_vl",
                "preset": str(plan["preset"]),
                "stage": str(stage_name),
                "stage_step": str(stage_step),
                "global_step": str(global_step),
                "model": str(stage_model),
                "optimizer": str(optimizer),
                "loss": f"{loss:.6f}",
                "plan_sha256": str(plan["plan_sha256"]),
            }
            if cfg.get("init_checkpoint"):
                meta_payload["init_checkpoint"] = str(cfg["init_checkpoint"])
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
                dataset_dir=dataset_dir,
                val_refs=val_refs,
                ledger=ledger,
                stage=stage_name,
                step=stage_step,
                max_batch_tokens=max_val_batch,
                renderer=renderer,
                train_on_what=train_on_what,
                datum_fn=datum_fn,
                effort=effort,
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
        examples = _render_batch_refs(
            fh=fh,
            batch_refs=batch_refs,
            dataset_dir=dataset_dir,
            renderer=renderer,
            max_length=stage_ctx,
            train_on_what=train_on_what,
            datum_fn=datum_fn,
            effort=effort,
        )
        batch_tokens = sum(ex.total_tokens for ex in examples)
        batch_images = sum(ex.meta.image_count for ex in examples)

        ledger.reserve(
            operation="forward_backward",
            model=stage_model,
            tokens=batch_tokens,
            stage=stage_name,
            step=stage_step,
            note=f"vl global_step={global_step} rows={len(examples)} imgs={batch_images}",
        )
        datums = normalize_batch_datums(examples, normalize_by_batch=True, tinker_mod=tinker_mod)
        optim_params = build_optim_params(
            optimizer,
            learning_rate=step_lr,
            tinker_types=tinker_types,
        )

        # Back-to-back submission puts forward_backward + optim_step in one Tinker clock cycle.
        step_t0 = time.monotonic()
        fb_fut = client.forward_backward(datums, "cross_entropy")
        opt_fut = client.optim_step(optim_params)
        current = _PendingTrainStep(
            stage_step=stage_step,
            global_step=global_step,
            step_lr=step_lr,
            examples=examples,
            batch_tokens=batch_tokens,
            batch_images=batch_images,
            submitted_at=step_t0,
            fb_fut=fb_fut,
            opt_fut=opt_fut,
        )

        # Resolve step k-1 AFTER submitting step k for zero-gap 1-step lookahead pipelining.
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
    service: Any | None = None,
    renderer: Any | None = None,
    train_on_what: Any | None = None,
    datum_fn: Callable[..., Any] | None = None,
    tinker_mod: Any | None = None,
    tinker_types: Any | None = None,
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

    cfg = plan["config"]
    sched = plan["schedule"]
    optimizer = str(cfg.get("optimizer", "dimuon"))
    lr_schedule = str(cfg.get("lr_schedule", "linear"))
    pipeline = bool(cfg.get("pipeline", True))
    effort = cfg.get("effort")
    eff_init_ckpt = init_checkpoint or cfg.get("init_checkpoint")
    dataset_path = Path(plan["dataset_path"])
    dataset_dir = dataset_path.parent
    run_name = out_dir.name

    # Pre-flight remaining estimated cost check BEFORE opening any remote Tinker session.
    rem_micro = 0
    for s_name in ("stage_a", "stage_b"):
        if state.get(f"{s_name}_done"):
            continue
        s_cfg = sched[s_name]
        s_model = s_cfg["model"]
        start_idx = int(state["stage_step"]) if state["stage"] == s_name else 0
        for batch in s_cfg["batches"][start_idx:]:
            rem_micro += train_cost_microusd(sum(int(r["est_tokens"]) for r in batch), s_model)
        val_refs = sched["val_le64k"] if s_name == "stage_a" else sched["val_all"]
        val_toks = sum(int(r["est_tokens"]) for r in val_refs)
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

    if service is None:
        load_tinker_env()
        import tinker as real_tinker
        from tinker import types as real_tinker_types

        tinker_mod = tinker_mod or real_tinker
        tinker_types = tinker_types or real_tinker_types
        service = real_tinker.ServiceClient(display_name=f"loft-vl-sft-{run_name}")
    elif tinker_types is None:
        from tinker import types as real_tinker_types

        tinker_types = real_tinker_types

    if renderer is None or train_on_what is None or datum_fn is None:
        real_renderer, real_tow, real_datum_fn = build_tinker_vl_renderer(str(cfg["stage_a_model"]))
        renderer = renderer or real_renderer
        train_on_what = train_on_what if train_on_what is not None else real_tow
        datum_fn = datum_fn or real_datum_fn

    opt_config = build_optimizer_config(optimizer, tinker_types=tinker_types)
    t0 = time.monotonic()
    last_train_loss: float | None = None
    last_val_metrics: dict[str, Any] = {}

    try:
        _append_event(
            events_path,
            {
                "kind": "session_start",
                "modality": "multimodal_vl",
                "preset": plan["preset"],
                "resume": resume,
                "init_checkpoint": eff_init_ckpt,
                "optimizer": optimizer,
                "lr_schedule": lr_schedule,
                "pipeline": pipeline,
                "plan_sha256": plan["plan_sha256"],
                "budget_cap_usd": ledger.cap_usd,
                "already_reserved_usd": ledger.reserved_usd,
                "console_url": service.get_console_url() if hasattr(service, "get_console_url") else None,
            },
        )

        with dataset_path.open("rb") as fh:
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
                elif eff_init_ckpt:
                    # Continued Pass-2 multimodal SFT starting from a prior LoRA checkpoint.
                    client = service.create_training_client_from_state(
                        eff_init_ckpt,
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

                if 0 in eval_steps and start_step == 0 and not state.get(f"{stage_name}_val0_done"):
                    val_metrics = run_validation_pass(
                        client=client,
                        model=stage_model,
                        context_limit=stage_ctx,
                        fh=fh,
                        dataset_dir=dataset_dir,
                        val_refs=val_refs,
                        ledger=ledger,
                        stage=stage_name,
                        step=0,
                        max_batch_tokens=max_val_batch,
                        renderer=renderer,
                        train_on_what=train_on_what,
                        datum_fn=datum_fn,
                        effort=effort,
                        tinker_mod=tinker_mod,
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
                    dataset_dir=dataset_dir,
                    ledger=ledger,
                    plan=plan,
                    state=state,
                    state_path=state_path,
                    events_path=events_path,
                    run_name=run_name,
                    renderer=renderer,
                    train_on_what=train_on_what,
                    datum_fn=datum_fn,
                    tinker_mod=tinker_mod,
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
            "schema_version": "loft.inkling.vl_sft.summary.v1",
            "completed_at": utc_now(),
            "preset": plan["preset"],
            "init_checkpoint": eff_init_ckpt,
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
            service.close("success", detail=f"Loft VL SFT {plan['preset']} complete").result()
        return summary
    except BaseException:
        if hasattr(service, "close"):
            try:
                service.close("errored", detail=f"Loft VL SFT {plan['preset']} failed").result()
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
    service: Any | None = None,
    renderer: Any | None = None,
    train_on_what: Any | None = None,
    datum_fn: Callable[..., Any] | None = None,
    tinker_mod: Any | None = None,
) -> dict[str, Any]:
    spec = get_model_spec(eval_model)
    ctx_limit = int(spec["context_limit"])
    val_refs = plan["schedule"]["val_le64k"] if ctx_limit <= CTX_64K else plan["schedule"]["val_all"]
    val_tokens = sum(int(r["est_tokens"]) for r in val_refs)
    planned_usd = microusd_to_usd(train_cost_microusd(val_tokens, eval_model))
    cap_usd = validate_execution_gates(
        planned_total_usd=planned_usd,
        execute=execute,
        allow_paid=allow_paid,
        budget_usd=budget_usd,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    ledger = BudgetLedger(out_dir / "budget.jsonl", cap_usd=cap_usd)

    if service is None:
        load_tinker_env()
        import tinker as real_tinker

        tinker_mod = tinker_mod or real_tinker
        service = real_tinker.ServiceClient(display_name=f"loft-vl-eval-{out_dir.name}")

    if renderer is None or train_on_what is None or datum_fn is None:
        real_renderer, real_tow, real_datum_fn = build_tinker_vl_renderer(eval_model)
        renderer = renderer or real_renderer
        train_on_what = train_on_what if train_on_what is not None else real_tow
        datum_fn = datum_fn or real_datum_fn

    dataset_path = Path(plan["dataset_path"])
    try:
        client = service.create_training_client_from_state(
            checkpoint_path,
            base_model=eval_model,
        ).result()
        with dataset_path.open("rb") as fh:
            metrics = run_validation_pass(
                client=client,
                model=eval_model,
                context_limit=ctx_limit,
                fh=fh,
                dataset_dir=dataset_path.parent,
                val_refs=val_refs,
                ledger=ledger,
                stage="eval_only",
                step=0,
                max_batch_tokens=ctx_limit,
                renderer=renderer,
                train_on_what=train_on_what,
                datum_fn=datum_fn,
                effort=plan["config"].get("effort"),
                tinker_mod=tinker_mod,
            )
        report = {
            "schema_version": "loft.inkling.vl_sft.eval.v1",
            "evaluated_at": utc_now(),
            "checkpoint_path": checkpoint_path,
            "model": eval_model,
            "plan_sha256": plan["plan_sha256"],
            "reserved_usd": ledger.reserved_usd,
            **metrics,
        }
        write_json_atomic(out_dir / "eval_summary.json", report)
        if hasattr(service, "close"):
            service.close("success", detail="Loft VL SFT eval-only complete").result()
        return report
    except BaseException:
        if hasattr(service, "close"):
            try:
                service.close("errored", detail="Loft VL SFT eval-only failed").result()
            except Exception:
                pass
        raise


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def _add_shared_plan_args(p: argparse.ArgumentParser) -> None:
    p.add_argument(
        "--dataset",
        "--segments",
        dest="dataset",
        type=Path,
        default=DEFAULT_DATASET,
        help="Path to multimodal_segments.jsonl (schema_version: loft.sft.multimodal.v1)",
    )
    p.add_argument("--out-dir", type=Path, required=True, help="Output directory for plan/events/checkpoints")
    p.add_argument(
        "--preset",
        choices=PRESETS,
        default="multimodal-polish",
        help="Multimodal training preset (default: multimodal-polish)",
    )
    p.add_argument("--model", type=str, default=None, help="Override base model (default from preset)")
    p.add_argument(
        "--two-stage",
        dest="two_stage",
        action="store_true",
        default=None,
        help="Force 2-stage 64K ($1.50/1M) -> 256K ($3.00/1M) tiering",
    )
    p.add_argument(
        "--no-two-stage",
        dest="two_stage",
        action="store_false",
        help="Disable 2-stage tiering (single model tier)",
    )
    p.add_argument(
        "--init-checkpoint",
        type=str,
        default=None,
        help="Optional prior Tinker LoRA state URI (tinker://.../weights/...) to continue from",
    )
    p.add_argument("--val-frac", type=float, default=0.05, help="Grouped validation fraction per bucket")
    p.add_argument("--max-val-rows", type=int, default=24, help="Hard cap on validation rows")
    p.add_argument("--max-steps", type=int, default=None, help="Optional cap on total training steps")
    p.add_argument("--epochs", type=int, default=None, help="Number of training epochs (default: 1)")
    p.add_argument(
        "--optimizer",
        choices=OPTIMIZERS,
        default="dimuon",
        help="Tinker optimizer (default: dimuon)",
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
        help="Peak learning rate (default: 4e-4 for dimuon polish pass, 5e-5 for adamw)",
    )
    p.add_argument("--min-lr-ratio", type=float, default=0.0, help="Final LR ratio relative to peak LR")
    p.add_argument("--warmup-steps", type=int, default=None, help="Linear warmup steps (auto if omitted)")
    p.add_argument("--rank", type=int, default=None, help="LoRA rank (default: 64 paid, 32 smoke-free)")
    p.add_argument(
        "--effort",
        type=float,
        default=None,
        help="Optional Inkling reasoning effort in [0.0, 1.0) (default: TmlV0Renderer default)",
    )
    p.add_argument(
        "--max-batch-tokens-64k",
        type=int,
        default=None,
        help="Stage A minibatch token budget (default: 262144 paid, 65536 smoke-free)",
    )
    p.add_argument(
        "--max-batch-tokens-256k",
        type=int,
        default=None,
        help="Stage B minibatch token budget (default: 393216 paid, 65536 smoke-free)",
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
    p.add_argument("--eval-every", type=int, default=None, help="Evaluate every N steps within each stage")
    p.add_argument("--save-every", type=int, default=None, help="Checkpoint every N steps within each stage")
    p.add_argument("--seed", type=int, default=3407, help="Deterministic RNG seed")


def build_arg_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="command", required=True)

    p_plan = sub.add_parser("plan", help="Local-only dry run; writes plan.json and prints cost/savings table")
    _add_shared_plan_args(p_plan)

    p_train = sub.add_parser("train", help="Run multimodal SFT on Tinker (requires --execute; paid requires --allow-paid)")
    _add_shared_plan_args(p_train)
    p_train.add_argument("--execute", action="store_true", help="Required confirmation to submit remote calls")
    p_train.add_argument("--allow-paid", action="store_true", help="Required confirmation when planned cost > $0.00")
    p_train.add_argument("--budget-usd", type=float, default=None, help="Hard pre-submission USD budget cap")
    p_train.add_argument("--resume", action="store_true", help="Resume from <out-dir>/state.json")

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

    rows = index_multimodal_jsonl(args.dataset)
    plan = build_plan(
        rows,
        dataset_path=args.dataset,
        preset_name=args.preset,
        model_override=args.model,
        two_stage_override=args.two_stage,
        val_frac=args.val_frac,
        max_val_rows=args.max_val_rows,
        max_steps=args.max_steps,
        epochs=args.epochs,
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
        init_checkpoint=args.init_checkpoint,
        effort=args.effort,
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
