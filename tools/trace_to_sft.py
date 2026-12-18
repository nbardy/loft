#!/usr/bin/env python3
"""Parse a raw agent trace into Inkling-sized SFT segments.

Formats: claude (native ~/.claude/projects/*.jsonl), codex-native
(~/.codex/sessions/**/rollout-*.jsonl), codex-exec (rollout
transcript.jsonl from `codex exec --json`).

Rules, matching tools/pack_tinker_rollouts.py where it already decided:
- tool-result text truncated to head 3000 + tail 1000 chars per block;
- images replaced by a placeholder carrying the source path when the
  preceding tool call named one (raw logs embed base64 renders, which
  are most of the bytes in Claude/Codex files);
- duplicate state rows dropped (Claude api-request-blob, data-flow,
  queue rows; Codex reasoning payloads counted, not kept);
- system prompt recovered where the format stores it: Codex
  session_meta base_instructions; for Claude only the stable
  attachment types (environment, model, invoked_skills, auto_mode,
  date) — skill listings, tool/agent catalogs, diagnostics and task
  notifications are harness noise, not a system prompt.

Segmentation: greedy at turn boundaries, each segment at most
--max-tokens estimated tokens (chars/4). Default cap 65536 is the
Inkling-2-Small context limit used by the Tinker trainer in
~/git/font_maker/tinker_font_paths/train_tinker_sft.py (CONTEXT).
Later segments repeat the system prompt and first user turn as prefix.

Example:
  python3 tools/trace_to_sft.py TRACE.jsonl --out segments.jsonl
  python3 tools/trace_to_sft.py TRACE.jsonl --out segments.jsonl \
      --prompt-file prompt.md --max-tokens 32768
  python3 tools/trace_to_sft.py --manifest training/traces/manifest.jsonl \
      --out-dir out/dataset/loft-traces-v1/train-v1 --min-tokens 2048
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

HEAD_CHARS = 3000
TAIL_CHARS = 1000
TURN_OVERHEAD_TOKENS = 16
SYSTEM_REMINDER_RE = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)


IMAGE_MARKER_RE = re.compile(r"\[Image: original[^\]]*\]")


def clean_text(text: str) -> str:
    text = IMAGE_MARKER_RE.sub("[image omitted]", text)
    return SYSTEM_REMINDER_RE.sub("", text).strip()


ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]|\r")


def trunc(text: str) -> tuple[str, int]:
    text = ANSI_RE.sub("", text)
    if len(text) <= HEAD_CHARS + TAIL_CHARS:
        return text, 0
    cut = len(text) - HEAD_CHARS - TAIL_CHARS
    return text[:HEAD_CHARS] + f"\n... [truncated {cut} chars] ...\n" + text[-TAIL_CHARS:], cut


def est_tokens(turns: list[dict]) -> int:
    return sum((len(t.get("content", "")) // 4) + TURN_OVERHEAD_TOKENS for t in turns)


def flatten(value, stats: dict, image_label: str = "[image omitted]") -> str:
    """Content value (str | blocks) -> text, images as placeholders."""
    if isinstance(value, str):
        text, cut = trunc(value)
        stats["truncated_chars"] += cut
        return text
    if isinstance(value, list):
        parts = []
        for item in value:
            if isinstance(item, str):
                parts.append(item)
            elif isinstance(item, dict):
                itype = str(item.get("type", ""))
                if "image" in itype or "source" in item:
                    stats["images_dropped"] += 1
                    stats["image_bytes"] += len(json.dumps(item))
                    parts.append(image_label)
                elif item.get("text"):
                    text, cut = trunc(str(item["text"]))
                    stats["truncated_chars"] += cut
                    parts.append(text)
                elif item.get("content") is not None:
                    parts.append(flatten(item["content"], stats, image_label))
        joined = "\n".join(p for p in parts if p)
        text, cut = trunc(joined)
        stats["truncated_chars"] += cut
        return text
    if value is None:
        return ""
    return trunc(json.dumps(value))[0]


def turn(role: str, content: str) -> dict:
    # mask mirrors the Tinker trainer convention: context turns are
    # weight 0, assistant-generated turns are weight 1
    return {"role": role, "content": content,
            "mask": 1 if role in ("assistant", "assistant_tool_call") else 0}


SYSTEM_ATTACHMENT_TYPES = {"environment", "model", "invoked_skills", "auto_mode", "date"}


def parse_claude(path: Path, stats: dict) -> tuple[str, list[dict]]:
    system_parts: list[str] = []
    seen_sys: set[str] = set()
    turns: list[dict] = []
    tool_inputs: dict[str, tuple[str, str]] = {}
    for line in path.open("r", errors="replace"):
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        rtype = row.get("type")
        if rtype == "attachment" and row.get("renderedRole") == "system" \
                and (row.get("attachment") or {}).get("type") in SYSTEM_ATTACHMENT_TYPES:
            for rend in row.get("rendered") or []:
                text = str(rend.get("content", "")).strip()
                if not text:
                    continue
                key = hashlib.sha256(text.encode()).hexdigest()
                if key not in seen_sys:
                    seen_sys.add(key)
                    system_parts.append(text)
            continue
        if rtype not in ("user", "assistant"):
            continue
        msg = row.get("message") or {}
        content = msg.get("content")
        role = "assistant" if (rtype == "assistant" or msg.get("role") == "assistant") else "user"
        if isinstance(content, str):
            if role == "user" and content.lstrip().startswith(("<task-notification>", "Base directory for this skill:")):
                stats["task_notifications_dropped"] += 1
                continue
            text = clean_text(flatten(content, stats))
            if text:
                turns.append(turn(role, text))
        elif isinstance(content, list):
            for block in content:
                if not isinstance(block, dict):
                    continue
                btype = block.get("type")
                if btype == "text" and block.get("text", "").strip():
                    raw = block["text"]
                    if role == "user" and raw.lstrip().startswith("Base directory for this skill:"):
                        stats["skill_bodies_dropped"] += 1
                        continue
                    if role == "user" and raw.lstrip().startswith("<task-notification>"):
                        stats["task_notifications_dropped"] += 1
                        continue
                    text = clean_text(flatten(raw, stats))
                    if text:
                        turns.append(turn(role, text))
                elif btype == "tool_use":
                    stats["tool_calls"] += 1
                    inp = block.get("input") or {}
                    tool_inputs[str(block.get("id"))] = (str(block.get("name")), str(inp.get("file_path", "")))
                    turns.append(turn("assistant_tool_call",
                                      f"{block.get('name')} {flatten(inp, stats)}"))
                elif btype == "tool_result":
                    stats["tool_results"] += 1
                    _, fpath = tool_inputs.get(str(block.get("tool_use_id")), ("", ""))
                    label = f"[image: {fpath}]" if fpath else "[image omitted]"
                    if fpath:
                        stats["image_paths"] = stats.get("image_paths", 0) + 1
                    turns.append(turn("tool", flatten(block.get("content"), stats, label)))
                elif "image" in str(btype):
                    stats["images_dropped"] += 1
                    turns.append(turn(role, "[image omitted]"))
    system = "\n\n".join(system_parts)[:200_000]
    return system, turns


IMAGE_PATH_RE = re.compile(r"[\w./\-]+\.(?:webp|png|jpg|jpeg)")


def parse_codex_native(path: Path, stats: dict) -> tuple[str, list[dict]]:
    system = ""
    turns: list[dict] = []
    call_inputs: dict[str, str] = {}
    for line in path.open("r", errors="replace"):
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        if row.get("type") == "session_meta":
            system = ((row.get("payload") or {}).get("base_instructions") or {}).get("text", "") or system
            continue
        if row.get("type") != "response_item":
            if (row.get("payload") or {}).get("type") == "token_count":
                info = ((row.get("payload") or {}).get("info") or {}).get("total_token_usage") or {}
                if info:
                    stats["native_total_tokens"] = int(info.get("total_tokens", 0))
            continue
        pl = row.get("payload") or {}
        ptype = pl.get("type")
        if ptype == "message":
            role = pl.get("role", "user")
            if role == "developer":
                stats["developer_dropped"] += 1
                continue
            text = clean_text(flatten(pl.get("content"), stats))
            if text:
                turns.append(turn("assistant" if role == "assistant" else "user", text))
        elif ptype in ("custom_tool_call", "function_call"):
            stats["tool_calls"] += 1
            raw_input = pl.get("input", pl.get("arguments", ""))
            call_inputs[str(pl.get("call_id") or pl.get("id") or "")] = str(raw_input)
            turns.append(turn("assistant_tool_call",
                              f"{pl.get('name')} {flatten(raw_input, stats)}"))
        elif ptype in ("custom_tool_call_output", "function_call_output"):
            stats["tool_results"] += 1
            cmd = call_inputs.get(str(pl.get("call_id") or ""), "")
            paths = IMAGE_PATH_RE.findall(cmd)
            label = f"[image: {paths[-1]}]" if paths else "[image omitted]"
            if paths:
                stats["image_paths"] = stats.get("image_paths", 0) + 1
            turns.append(turn("tool", flatten(pl.get("output"), stats, label)))
        elif ptype == "reasoning":
            stats["reasoning_dropped"] += 1
    return system, turns


def parse_codex_exec(path: Path, stats: dict) -> tuple[str, list[dict]]:
    turns: list[dict] = []
    for line in path.open("r", errors="replace"):
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        if row.get("type") != "item.completed":
            continue
        item = row.get("item") or {}
        itype = item.get("type")
        if itype == "agent_message" and item.get("text"):
            text = clean_text(flatten(item["text"], stats))
            if text:
                turns.append(turn("assistant", text))
        elif itype == "command_execution":
            stats["tool_calls"] += 1
            stats["tool_results"] += 1
            out = flatten(item.get("aggregated_output", ""), stats)
            turns.append(turn("assistant_tool_call", str(item.get("command", ""))[:HEAD_CHARS]))
            turns.append(turn("tool", out))
        elif itype == "file_change":
            turns.append(turn("assistant", f"[file_change] {flatten(item.get('changes'), stats)}"))
    return "", turns


def detect(path: Path) -> str:
    with path.open("r", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if row.get("type") == "session_meta":
                return "codex-native"
            if row.get("type") in ("thread.started", "item.completed"):
                return "codex-exec"
            if "message" in row:
                return "claude"
    return "claude"


def segment(system: str, turns: list[dict], max_tokens: int) -> list[list[dict]]:
    prefix: list[dict] = []
    if system:
        prefix.append(turn("system", system))
    first_user = next((t for t in turns if t["role"] == "user"), None)
    if first_user is not None:
        prefix.append(first_user)

    segments: list[list[dict]] = []
    cur: list[dict] = []
    cur_tokens = 0

    def flush() -> None:
        nonlocal cur, cur_tokens
        if cur:
            segments.append(cur)
        cur = list(prefix)
        cur_tokens = est_tokens(cur)

    # first segment starts from the prefix; skip the first user turn
    # there because the prefix already carries it
    cur = list(prefix)
    cur_tokens = est_tokens(cur)
    idx = 1 if (first_user is not None and turns and turns[0] is first_user) else 0
    while idx < len(turns):
        item = turns[idx]
        item_tokens = est_tokens([item])
        if item_tokens > max_tokens:
            # hard-split one oversized turn at char level
            if cur_tokens and cur != prefix:
                flush()
            body = item["content"]
            step = max_tokens * 4
            for start in range(0, len(body), step):
                piece = turn(item["role"], body[start:start + step])
                if est_tokens(cur) + est_tokens([piece]) > max_tokens and len(cur) > len(prefix):
                    flush()
                cur.append(piece)
            idx += 1
            continue
        if cur and cur_tokens + item_tokens > max_tokens and len(cur) > len(prefix):
            flush()
        cur.append(item)
        cur_tokens += item_tokens
        idx += 1
    if cur and any(t["role"] != "system" for t in cur):
        segments.append(cur)
    return segments


def new_stats() -> dict:
    return {"images_dropped": 0, "image_bytes": 0, "image_paths": 0, "truncated_chars": 0,
            "tool_calls": 0, "tool_results": 0, "reasoning_dropped": 0,
            "skill_bodies_dropped": 0, "task_notifications_dropped": 0,
            "developer_dropped": 0, "native_total_tokens": 0}


def parse_trace(path: Path, stats: dict, prompt_file: Path | None = None):
    fmt = detect(path)
    if fmt == "claude":
        system, turns = parse_claude(path, stats)
    elif fmt == "codex-native":
        system, turns = parse_codex_native(path, stats)
    else:
        system, turns = parse_codex_exec(path, stats)
    if prompt_file is not None and not any(t["role"] == "user" for t in turns):
        turns.insert(0, turn("user", prompt_file.read_text(errors="replace")))
    return fmt, system, turns


def trainable_tokens(seg: list[dict]) -> int:
    return sum((len(t.get("content", "")) // 4) + TURN_OVERHEAD_TOKENS
               for t in seg if t.get("mask"))


def run_batch(manifest_path: Path, out_dir: Path, max_tokens: int, min_tokens: int) -> dict:
    repo = manifest_path.resolve().parents[2]
    rows = [json.loads(l) for l in manifest_path.open()]
    sources: list[dict] = []
    for row in rows:
        if row.get("kind") == "rollout":
            native = row.get("native_session_file")
            src = Path(native) if native and Path(native).is_file() else None
            prompt_file = None
            if row.get("transcript"):
                tpath = repo / row["transcript"]
                prompt_file = tpath.parent / "prompt.md"
                if src is None and tpath.is_file():
                    src = tpath
            if src is not None:
                sources.append({"path": src, "model": row.get("model"),
                                "spec_id": row.get("spec_id"), "study_id": row.get("study_id"),
                                "prompt_file": prompt_file})
        elif row.get("kind") == "session-bundle" and row.get("transcript"):
            bundle = repo / row["transcript"]
            sources.append({"path": bundle, "model": row.get("model"),
                            "spec_id": row.get("spec_id"), "study_id": row.get("study_id"),
                            "prompt_file": None})
            for sub in sorted(bundle.parent.glob("subagents/*.jsonl")):
                sources.append({"path": sub, "model": "claude-opus (serenity subagent)",
                                "spec_id": row.get("spec_id"),
                                "study_id": f"{row.get('study_id')}/{sub.name}",
                                "prompt_file": None})

    out_dir.mkdir(parents=True, exist_ok=True)
    totals: dict = {"images_dropped": 0, "image_bytes": 0, "image_paths": 0, "truncated_chars": 0,
                    "tool_calls": 0, "tool_results": 0, "reasoning_dropped": 0,
                    "skill_bodies_dropped": 0, "task_notifications_dropped": 0,
                    "developer_dropped": 0, "native_total_tokens": 0}
    by_model: dict[str, dict] = {}
    seen: set[str] = set()
    report = {"sources": 0, "segments": 0, "est_tokens": 0, "trainable_est_tokens": 0,
              "dropped_small": 0, "dropped_duplicate": 0, "over_cap": 0,
              "max_tokens_cap": max_tokens, "min_tokens": min_tokens, "dropped": totals}
    with (out_dir / "segments.jsonl").open("w") as f:
        gidx = 0
        for src in sources:
            stats = new_stats()
            fmt, system, turns = parse_trace(src["path"], stats, src.get("prompt_file"))
            for k in totals:
                totals[k] += int(stats.get(k, 0))
            report["sources"] += 1
            for i, seg in enumerate(segment(system, turns, max_tokens)):
                est = est_tokens(seg)
                if est < min_tokens:
                    report["dropped_small"] += 1
                    continue
                key = hashlib.sha256(json.dumps(
                    [(t["role"], t["content"]) for t in seg]).encode()).hexdigest()
                if key in seen:
                    report["dropped_duplicate"] += 1
                    continue
                seen.add(key)
                trainable = trainable_tokens(seg)
                f.write(json.dumps({
                    "schema_version": "loft.sft.segment.v2",
                    "global_index": gidx,
                    "source_file": str(src["path"]),
                    "source_format": fmt,
                    "source_model": src["model"],
                    "source_spec_id": src["spec_id"],
                    "source_study_id": src["study_id"],
                    "segment_index": i,
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "turns": seg,
                }) + "\n")
                gidx += 1
                report["segments"] += 1
                report["est_tokens"] += est
                report["trainable_est_tokens"] += trainable
                report["over_cap"] += int(est > max_tokens)
                agg = by_model.setdefault(str(src["model"]), {"segments": 0, "est_tokens": 0, "trainable_est_tokens": 0})
                agg["segments"] += 1
                agg["est_tokens"] += est
                agg["trainable_est_tokens"] += trainable
    report["by_model"] = by_model
    (out_dir / "report.json").write_text(json.dumps(report, indent=1) + "\n")
    return report


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("trace", type=Path, nargs="?", default=None)
    ap.add_argument("--out", type=Path, default=None)
    ap.add_argument("--manifest", type=Path, default=None,
                    help="batch mode: segment every rollout + session bundle in the index")
    ap.add_argument("--out-dir", type=Path, default=None, help="batch output directory")
    ap.add_argument("--prompt-file", type=Path, default=None,
                    help="prepend as first user turn when the trace has none")
    ap.add_argument("--max-tokens", type=int, default=65_536)
    ap.add_argument("--min-tokens", type=int, default=0,
                    help="drop segments below this estimated size (batch report counts them)")
    args = ap.parse_args()

    if args.manifest is not None:
        if args.out_dir is None:
            ap.error("--manifest requires --out-dir")
        print(json.dumps(run_batch(args.manifest, args.out_dir, args.max_tokens, args.min_tokens), indent=1))
        return 0
    if args.trace is None or args.out is None:
        ap.error("single-trace mode requires TRACE and --out (or use --manifest/--out-dir)")

    stats = new_stats()
    fmt, system, turns = parse_trace(args.trace, stats, args.prompt_file)
    segments = segment(system, turns, args.max_tokens)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    seg_stats = []
    dropped_small = 0
    with args.out.open("w") as f:
        for i, seg in enumerate(segments):
            est = est_tokens(seg)
            if est < args.min_tokens:
                dropped_small += 1
                continue
            seg_stats.append(est)
            f.write(json.dumps({
                "schema_version": "loft.sft.segment.v2",
                "source_file": str(args.trace),
                "source_format": fmt,
                "segment_index": i,
                "segment_count": len(segments),
                "est_tokens": est,
                "trainable_est_tokens": trainable_tokens(seg),
                "turns": seg,
            }) + "\n")

    report = {
        "trace": str(args.trace),
        "format": fmt,
        "turns": len(turns),
        "system_chars": len(system),
        "segments": len(seg_stats),
        "dropped_small": dropped_small,
        "max_tokens_cap": args.max_tokens,
        "segment_est_tokens": {"min": min(seg_stats) if seg_stats else 0,
                               "max": max(seg_stats) if seg_stats else 0,
                               "total": sum(seg_stats)},
        "over_cap": sum(1 for s in seg_stats if s > args.max_tokens),
        "dropped": stats,
    }
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
