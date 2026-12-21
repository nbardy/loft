#!/usr/bin/env python3
"""Prepare Loft SFT segments for Inkling via the official renderer.

Input: loft.sft.segment.v2 records from tools/trace_to_sft.py.
Output: prepared sequences (token ids + binary mask) rendered with the
exact pipeline already proven in ~/git/creative/scripts/tinker_data.py:
tinker_cookbook recommended renderer for thinkingmachines/Inkling-2-Small,
build_supervised_examples(..., ALL_ASSISTANT_MESSAGES, effort=...).

Normalization to renderer text messages (the proven local contract is
literal {role, content} system/user/assistant only):
- assistant_tool_call turns become assistant text (already "Name {json}");
- tool turns become user text prefixed "[tool_result]";
- consecutive same-role turns merge;
- trailing turns after the last assistant turn are dropped (SFT targets
  must end in an assistant turn); segments with no assistant are skipped.

Loss masking is the renderer's: ALL_ASSISTANT_MESSAGES supervises
assistant turns only; system/user/tool observations are weight 0.

Effort defaults to 0.0, matching creative's pipeline, whose preflight
rejects any thinking-channel token in training rows. Raising effort
renders thinking segments and will fail that check here too.

Run with the renderer stack (system python3 does not have it):
  UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers \
    --with tinker-cookbook python tools/inkling_sft_train.py \
    --segments out/dataset/loft-traces-v1/train-v1/segments.jsonl \
    --out-dir out/dataset/loft-traces-v1/train-v1-prepared

Dry-run preparation and validation only. Submitting a paid training run
goes through the existing creative pipeline (train_tinker.py / Ledger);
this tool writes the prepared sequences that pipeline consumes.
"""
from __future__ import annotations

import argparse
from array import array
from concurrent.futures import ProcessPoolExecutor
import hashlib
import json
import sys
from pathlib import Path

MODEL = "thinkingmachines/Inkling-2-Small"
CONTEXT_LIMIT = 262_144


def _normalize_slice(turns: list[dict]) -> list[dict]:
    out: list[dict] = []
    for t in turns:
        role = t.get("role", "")
        content = str(t.get("content", "")).strip()
        if not content:
            continue
        if role == "assistant_tool_call":
            role = "assistant"
        elif role == "tool":
            role = "user"
            content = f"[tool_result]\n{content}"
        elif role not in ("system", "user", "assistant"):
            continue
        if out and out[-1]["role"] == role:
            out[-1]["content"] += "\n\n" + content
        else:
            out.append({"role": role, "content": content})
    return out


def normalize(turns: list[dict]) -> list[dict]:
    msgs, _ = normalize_with_prefix(turns)
    return msgs


def normalize_with_prefix(turns: list[dict]) -> tuple[list[dict], int]:
    """Normalize turns into {role, content} messages plus masked prefix count.

    Leading mask=0 turns (system, active user anchor, and masked sliding-window
    overlap turns) are normalized separately from the trainable body so a
    mask=0 assistant overlap turn never merges with a mask=1 assistant turn.
    Returns (messages, masked_prefix_msg_count).
    """
    first_train = next((i for i, t in enumerate(turns) if t.get("mask")), None)
    if first_train is None:
        return [], 0
    pref_msgs = _normalize_slice(turns[:first_train])
    body_msgs = _normalize_slice(turns[first_train:])
    if not body_msgs:
        return [], 0
    # Safety: if prefix and body ever share the same boundary role, keep the
    # boundary clean by peeling the trailing same-role overlap message.
    while pref_msgs and pref_msgs[-1]["role"] == body_msgs[0]["role"] and pref_msgs[-1]["role"] != "system":
        pref_msgs.pop()
    out = pref_msgs + body_msgs
    last_asst = max((i for i, m in enumerate(out) if m["role"] == "assistant"), default=-1)
    if last_asst < len(pref_msgs):
        return [], 0
    return out[: last_asst + 1], len(pref_msgs)


def make_renderer():
    try:
        from tinker_cookbook import model_info
        from tinker_cookbook.renderers import get_renderer
        from tinker_cookbook.tokenizer_utils import get_tokenizer
    except ImportError as e:
        raise SystemExit(
            f"renderer stack unavailable ({e}). Run via:\n"
            "  UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers "
            "--with tinker-cookbook python tools/inkling_sft_train.py ..."
        ) from e
    name = model_info.get_recommended_renderer_name(MODEL)
    return name, get_renderer(name, get_tokenizer(MODEL))


def thinking_token_id(renderer) -> int | None:
    for i in range(200000, 200020):
        if renderer.tokenizer.decode([i]) == "<|content_thinking|>":
            return i
    return None


_WORKER_STATE: dict = {}


def _init_worker(effort: float, max_length: int) -> None:
    from tinker_cookbook.renderers import TrainOnWhat

    renderer_name, renderer = make_renderer()
    _WORKER_STATE["renderer_name"] = renderer_name
    _WORKER_STATE["renderer"] = renderer
    _WORKER_STATE["think_id"] = thinking_token_id(renderer)
    _WORKER_STATE["stop_ids"] = set(renderer.get_stop_sequences())
    _WORKER_STATE["TrainOnWhat"] = TrainOnWhat
    _WORKER_STATE["effort"] = effort
    _WORKER_STATE["max_length"] = max_length


def _render_shard(args: tuple[str, str, int, int, float, int]) -> dict:
    """Process every `stride`-th line starting at `rank` directly into a shard file."""
    seg_path_s, shard_path_s, rank, stride, effort, max_length = args
    _init_worker(effort, max_length)
    renderer = _WORKER_STATE["renderer"]
    TrainOnWhat = _WORKER_STATE["TrainOnWhat"]
    think_id = _WORKER_STATE["think_id"]
    stop_ids = _WORKER_STATE["stop_ids"]

    sub: dict = {
        "renderer": _WORKER_STATE["renderer_name"],
        "segments_in": 0,
        "prepared": 0,
        "skipped_no_assistant": 0,
        "skipped_over_cap": [],
        "skipped_render_error": [],
        "overlap_segments": 0,
        "overlap_masked_tokens": 0,
        "total_tokens": 0,
        "trained_tokens": 0,
        "max_tokens_seen": 0,
        "lengths": [],
        "by_model": {},
        "shard_path": shard_path_s,
    }
    with Path(seg_path_s).open() as fin, Path(shard_path_s).open("w") as fout:
        for idx, line in enumerate(fin):
            if idx % stride != rank or not line.strip():
                continue
            seg = json.loads(line)
            sub["segments_in"] += 1
            messages, pref_count = normalize_with_prefix(seg.get("turns") or [])
            if not messages:
                sub["skipped_no_assistant"] += 1
                continue
            try:
                examples = renderer.build_supervised_examples(
                    messages, train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES, effort=effort)
            except Exception as e:
                sub["skipped_render_error"].append(
                    {"global_index": seg.get("global_index"), "error": f"{type(e).__name__}: {e}"[:200]})
                continue
            if len(examples) != 1:
                sub["skipped_render_error"].append(
                    {"global_index": seg.get("global_index"), "error": f"examples={len(examples)}"})
                continue
            model_input, weights = examples[0]
            tokens = model_input.to_ints()
            mask = [int(w) for w in weights.tolist()]
            if len(tokens) > max_length:
                sub["skipped_over_cap"].append(
                    {"global_index": seg.get("global_index"), "tokens": len(tokens),
                     "source_study_id": seg.get("source_study_id")})
                continue
            pref_msgs = messages[:pref_count]
            overlap_zeroed = 0
            if any(m["role"] == "assistant" for m in pref_msgs):
                pref_ex = renderer.build_supervised_examples(
                    pref_msgs, train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES, effort=effort)
                if len(pref_ex) != 1:
                    sub["skipped_render_error"].append(
                        {"global_index": seg.get("global_index"), "error": "prefix_examples!=1"})
                    continue
                pref_tokens = pref_ex[0][0].to_ints()
                plen = len(pref_tokens)
                if tokens[:plen] != pref_tokens:
                    sub["skipped_render_error"].append(
                        {"global_index": seg.get("global_index"), "error": "prefix_token_mismatch"})
                    continue
                for j in range(plen):
                    if mask[j]:
                        mask[j] = 0
                        overlap_zeroed += 1
            if think_id is not None and think_id in tokens:
                sub["skipped_render_error"].append(
                    {"global_index": seg.get("global_index"), "error": "thinking channel rendered"})
                continue
            if tokens[-1] not in stop_ids or mask[-1] != 1:
                sub["skipped_render_error"].append(
                    {"global_index": seg.get("global_index"), "error": "stop not supervised"})
                continue
            trained = sum(mask[1:])
            if trained <= 0:
                sub["skipped_no_assistant"] += 1
                continue
            h = hashlib.sha256()
            h.update(array("I", tokens).tobytes())
            h.update(bytes(mask))
            key = h.hexdigest()
            rec = {
                "schema_version": "loft.inkling.prepared.v1",
                "key": key,
                "source_file": seg.get("source_file"),
                "source_model": seg.get("source_model"),
                "source_spec_id": seg.get("source_spec_id"),
                "source_study_id": seg.get("source_study_id"),
                "quality_label": seg.get("quality_label"),
                "model_label": seg.get("model_label"),
                "reasoning_effort": effort,
                "token_count": len(tokens),
                "trained_tokens": trained,
                "overlap_masked_tokens": overlap_zeroed,
                "tokens": tokens,
                "mask": mask,
                "messages": messages,
            }
            fout.write(json.dumps(rec) + "\n")
            sub["prepared"] += 1
            sub["total_tokens"] += len(tokens)
            sub["trained_tokens"] += trained
            sub["max_tokens_seen"] = max(sub["max_tokens_seen"], len(tokens))
            if overlap_zeroed > 0:
                sub["overlap_segments"] += 1
                sub["overlap_masked_tokens"] += overlap_zeroed
            sub["lengths"].append(len(tokens))
            smodel = str(seg.get("source_model"))
            agg = sub["by_model"].setdefault(
                smodel, {"prepared": 0, "total_tokens": 0, "trained_tokens": 0})
            agg["prepared"] += 1
            agg["total_tokens"] += len(tokens)
            agg["trained_tokens"] += trained
    return sub


def prepare(segments_path: Path, out_dir: Path, effort: float, max_length: int, workers: int = 6) -> dict:
    import shutil
    out_dir.mkdir(parents=True, exist_ok=True)
    workers = max(1, workers)
    shard_args = [
        (str(segments_path), str(out_dir / f".shard_{r}.jsonl"), r, workers, effort, max_length)
        for r in range(workers)
    ]
    if workers == 1:
        subs = [_render_shard(shard_args[0])]
    else:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            subs = list(pool.map(_render_shard, shard_args))

    report = {
        "schema_version": "loft.inkling.prepared.v1",
        "model": MODEL,
        "renderer": subs[0]["renderer"],
        "reasoning_effort": effort,
        "max_length": max_length,
        "segments_in": 0,
        "prepared": 0,
        "skipped_no_assistant": 0,
        "skipped_over_cap": [],
        "skipped_render_error": [],
        "overlap_segments": 0,
        "overlap_masked_tokens": 0,
        "total_tokens": 0,
        "trained_tokens": 0,
        "max_tokens_seen": 0,
        "by_model": {},
    }
    lengths: list[int] = []
    out_path = out_dir / "prepared.jsonl"
    with out_path.open("wb") as fout:
        for sub in subs:
            sp = Path(sub["shard_path"])
            with sp.open("rb") as fin:
                shutil.copyfileobj(fin, fout, length=8 * 1024 * 1024)
            sp.unlink()
            report["segments_in"] += sub["segments_in"]
            report["prepared"] += sub["prepared"]
            report["skipped_no_assistant"] += sub["skipped_no_assistant"]
            report["skipped_over_cap"].extend(sub["skipped_over_cap"])
            report["skipped_render_error"].extend(sub["skipped_render_error"])
            report["overlap_segments"] += sub["overlap_segments"]
            report["overlap_masked_tokens"] += sub["overlap_masked_tokens"]
            report["total_tokens"] += sub["total_tokens"]
            report["trained_tokens"] += sub["trained_tokens"]
            report["max_tokens_seen"] = max(report["max_tokens_seen"], sub["max_tokens_seen"])
            lengths.extend(sub["lengths"])
            for smodel, agg in sub["by_model"].items():
                dst = report["by_model"].setdefault(
                    smodel, {"prepared": 0, "total_tokens": 0, "trained_tokens": 0})
                dst["prepared"] += agg["prepared"]
                dst["total_tokens"] += agg["total_tokens"]
                dst["trained_tokens"] += agg["trained_tokens"]

    if lengths:
        lengths.sort()
        n = len(lengths)
        report["token_percentiles"] = {
            "min": lengths[0],
            "p25": lengths[int(n * 0.25)],
            "p50": lengths[int(n * 0.50)],
            "p75": lengths[int(n * 0.75)],
            "p90": lengths[min(n - 1, int(n * 0.90))],
            "max": lengths[-1],
            "mean": sum(lengths) // n,
        }
    (out_dir / "report.json").write_text(json.dumps(report, indent=1) + "\n")
    return report


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--segments", type=Path, required=True)
    ap.add_argument("--out-dir", type=Path, required=True)
    ap.add_argument("--effort", type=float, default=0.0,
                    help="renderer reasoning_effort (proven local pipeline uses 0.0)")
    ap.add_argument("--max-length", type=int, default=CONTEXT_LIMIT)
    ap.add_argument("--workers", type=int, default=6)
    args = ap.parse_args()
    report = prepare(args.segments, args.out_dir, args.effort, args.max_length, workers=args.workers)
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
