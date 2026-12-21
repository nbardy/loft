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
--max-tokens estimated tokens (chars/2.5 + 48/turn overhead; measured
against the real Inkling renderer: code-heavy text runs ~2.7
chars/token plus per-turn template framing, so chars/4 undercounted
~45% and chars/3 still overran on many-turn segments). Default cap 65536 is the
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
TURN_OVERHEAD_TOKENS = 48
# Owner model-tier labels stamped on segment records (batch mode).
def model_label_for(model) -> str | None:
    """Owner tier label from a manifest model string (variant-tolerant)."""
    m = str(model or "").lower()
    if "6.3-astra" in m or "astra63" in m or "astra-63" in m:
        return "top-tier-aaa-polish"
    if "6.2-astra" in m or "astra62" in m or "astra-62" in m:
        return "weak-instruction-following"
    if "hydrogen" in m or "6.2-sol" in m:
        return "good-not-great"
    if "fable" in m or "opus" in m:
        return "smart-engineers-decent-art-not-aaa-polish"
    return None


# Owner-written behavioral descriptions, injected into the system prompt
# on load so each segment is conditioned on which model produced it.
# System tokens are masked in training, so this shapes behavior without
# teaching the model to recite the description. First match wins.
MODEL_PERSONAS = [
    (("6.3-astra", "astra63", "astra-63"), "GPT-6.3 Astra",
     "This model is better to work with than Astra 6.2, but still frustrating. "
     "We generally get a decent response, but it is not quite the joy of Neon. "
     "That said, it is exceptional at math; if set in the right direction, the "
     "best at math. It is the best 3D artist so far and extremely capable."),
    (("6.2-astra", "astra62", "astra-62"), "GPT-6.2 Astra",
     "This model is overly pedantic, tests too much, and is frustrating to "
     "work with. It is strong at math and coding, but when directed it needs "
     "to be kept on a short leash and pointed in specific directions. It is "
     "overly eager to search for an answer rather than explore a space, "
     "over-tests a lot, and wastes time on silly tests."),
    (("neon",), "Gemini 4 Neon",
     "This AI is friendly to work with, smart, keeps scope from growing when "
     "it should, and doesn't quit early. Its behavior is appropriate and a "
     "pleasure to work with. It is the best to work with, best at reasoning, "
     "and best at setting scope. If set in a loose direction it focuses on the "
     "math, engineering and science that matters, and is great at following "
     "the scientific method."),
    (("hydrogen",), "Gemini 4 Hydrogen High",
     "This model is good, not great."),
    (("6.2-sol", "sol-6.2"), "GPT-6.2 Sol",
     "This model is good, not great."),
    (("opus-5-5", "opus 5.5", "opus5.5"), "Claude Opus 5.5",
     "This model is overly critical and pushes back too much. It can be a "
     "good engineer, but it is overbearing, and its contempt for the user is "
     "unacceptable; it pushes back and aborts work, is unambitious on "
     "performance work, and sandbags machine-learning work. It is capable at "
     "3D, good with sounds, but it does not know how to polish to triple-AAA art."),
    (("fable-5-2", "fable 5.2", "fable-5.2"), "Claude Fable 5.2",
     "This model has a bit more perspective than Opus 5.5, but is frustrating "
     "to work with. It sandbags machine learning, is not ambitious, and is "
     "overly cautious in performance work. It is slightly better at math and "
     "3D, but not beautiful with AAA polish."),
    (("opus",), "Claude Opus",
     "This model is overly critical and pushes back too much. It can be a "
     "good engineer, but it is overbearing, and its contempt for the user is "
     "unacceptable; it pushes back and aborts work, is unambitious on "
     "performance work, and sandbags machine-learning work. It is capable at "
     "3D, good with sounds, but it does not know how to polish to triple-AAA art."),
    (("fable",), "Claude Fable",
     "This model has a bit more perspective than Opus 5.5, but is frustrating "
     "to work with. It sandbags machine learning, is not ambitious, and is "
     "overly cautious in performance work. It is slightly better at math and "
     "3D, but not beautiful with AAA polish."),
]

EXCLUDED_MODEL_NEEDLES = (
    "inkling-2-",
    "haiku",
    "gpt-6-luna",
    "ergo-1.0",
    "sonnet",
)


def persona_block_for(model) -> str | None:
    m = str(model or "").lower()
    if not m or "mixed" in m or "/" in m:
        return None
    for needles, display, text in MODEL_PERSONAS:
        if any(n in m for n in needles):
            return f"You are {display}. {text}"
    return None


def resolve_file_model(path: Path, manifest_model: str | None) -> str | None:
    """Resolve true per-file model for mixed/vague manifest buckets (e.g. LarrisX)."""
    mm = str(manifest_model or "")
    ml = mm.lower()
    needs_probe = (
        not mm
        or "mixed" in ml
        or "claude-code" in ml
        or "unverified" in ml
        or ml.startswith("pi ")
        or "auditor" in ml
    )
    if not needs_probe or not path.is_file() or path.suffix != ".jsonl":
        return manifest_model
    try:
        with path.open("r", errors="replace") as fh:
            for lineno, line in enumerate(fh):
                if lineno >= 500:
                    break
                if '"model"' not in line and '"modelId"' not in line:
                    continue
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if not isinstance(obj, dict):
                    continue
                if obj.get("type") == "model_change" and obj.get("modelId"):
                    return str(obj["modelId"])
                cand = (obj.get("message") or {}).get("model") if isinstance(obj.get("message"), dict) else None
                cand = cand or obj.get("model")
                if isinstance(cand, str) and cand and not cand.startswith("<"):
                    return cand
    except OSError:
        pass
    return manifest_model


def excluded_model_reason(model: str | None, require_known: bool = True) -> str | None:
    ml = str(model or "").lower()
    if any(n in ml for n in EXCLUDED_MODEL_NEEDLES):
        return "self_or_weak_model"
    if require_known and persona_block_for(model) is None:
        return "unconditioned_unknown_model"
    return None


THINKING_NOTE = ("Thinking traces are mostly omitted from these transcripts; "
                  "the source model's internal monologue is largely absent.")


def with_model_persona(system: str, model, quality_label: str | None = None) -> str:
    q_line = f"Session quality note: {quality_label}" if quality_label else ""
    parts = [
        p for p in (
            system.strip() if system else "",
            persona_block_for(model),
            q_line,
            THINKING_NOTE,
        )
        if p
    ]
    return "\n\n".join(parts)


SYSTEM_REMINDER_RE = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)
BUDDY_CTX_RE = re.compile(
    r"<!--\s*unleashd:buddy-context-v2\b.*?<!--\s*/unleashd:buddy-context-v2\s*-->\s*"
    r"|<!--\s*/?unleashd:buddy-context-v2\b.*?-->\s*",
    re.S,
)
IMAGE_MARKER_RE = re.compile(r"\[Image: original[^\]]*\]")
ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07|\r")
CTRL_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ufffd]")
CODEX_PREAMBLE_PREFIXES = (
    "# AGENTS.md instructions for ",
    "<environment_context>",
    "<permissions instructions>",
    "<INSTRUCTIONS>",
)


def clean_text(text: str) -> str:
    if "\x1b" in text or "\r" in text:
        text = ANSI_RE.sub("", text)
    text = CTRL_RE.sub("", text)
    if "unleashd:buddy-context-v2" in text:
        text = BUDDY_CTX_RE.sub("", text)
    if "[Image: original" in text:
        text = IMAGE_MARKER_RE.sub("[image omitted]", text)
    if "<system-reminder>" in text:
        text = SYSTEM_REMINDER_RE.sub("", text)
    return text.strip()


def trunc(text: str) -> tuple[str, int]:
    if "\x1b" in text or "\r" in text:
        text = ANSI_RE.sub("", text)
    text = CTRL_RE.sub("", text)
    if len(text) <= HEAD_CHARS + TAIL_CHARS:
        return text, 0
    cut = len(text) - HEAD_CHARS - TAIL_CHARS
    return text[:HEAD_CHARS] + f"\n... [truncated {cut} chars] ...\n" + text[-TAIL_CHARS:], cut


_REAL_TOKENIZER = None
_REAL_TOKENIZER_TRIED = False


def get_real_tokenizer():
    global _REAL_TOKENIZER, _REAL_TOKENIZER_TRIED
    if not _REAL_TOKENIZER_TRIED:
        _REAL_TOKENIZER_TRIED = True
        try:
            from tml_renderers.tokenizers import H200kBaseChatTokenizer
            _REAL_TOKENIZER = H200kBaseChatTokenizer()
        except Exception:
            _REAL_TOKENIZER = None
    return _REAL_TOKENIZER


def turn_tokens(t: dict) -> int:
    cached = t.get("_tok")
    if cached is not None:
        return cached
    tok = get_real_tokenizer()
    content = t.get("content", "")
    if tok is not None:
        # +12 covers tml_v0 turn header/footer tokens and [tool_result] prefix
        val = len(tok.encode_ordinary(content)) + 12
    else:
        val = (len(content) * 2 // 5) + TURN_OVERHEAD_TOKENS
    t["_tok"] = val
    return val


def est_tokens(turns: list[dict]) -> int:
    return sum(turn_tokens(t) for t in turns)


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
                elif "functionCall" in item or "function_call" in item:
                    fc = item.get("functionCall") or item.get("function_call") or {}
                    stats["tool_calls"] = stats.get("tool_calls", 0) + 1
                    parts.append(f"{fc.get('name')} {flatten(fc.get('args') or fc.get('arguments') or {}, stats)}")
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


def turn(role: str, content: str, mask: int | None = None) -> dict:
    # mask mirrors the Tinker trainer convention: context turns are
    # weight 0, assistant-generated turns are weight 1
    if mask is None:
        mask = 1 if role in ("assistant", "assistant_tool_call") else 0
    return {"role": role, "content": content, "mask": int(mask)}


SYSTEM_ATTACHMENT_TYPES = {"environment", "model", "invoked_skills", "auto_mode", "date"}


def parse_claude(path: Path, stats: dict) -> tuple[str, list[dict]]:
    system_parts: list[str] = []
    seen_sys: set[str] = set()
    turns: list[dict] = []
    tool_inputs: dict[str, tuple[str, str]] = {}
    with path.open("r", errors="replace") as fh:
        for line in fh:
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
            if rtype not in ("user", "assistant", "message"):
                continue
            msg = row.get("message") or {}
            content = msg.get("content")
            msg_role = msg.get("role")
            if msg_role == "system" and rtype == "message":  # pi harness system message
                pieces = [flatten(content, stats)] if content else []
                sections = msg.get("sections") or {}
                if isinstance(sections, dict):
                    pieces += [str(v) for v in sections.values() if isinstance(v, str) and v.strip()]
                text = "\n\n".join(pieces).strip()
                if text:
                    key = hashlib.sha256(text.encode()).hexdigest()
                    if key not in seen_sys:
                        seen_sys.add(key)
                        system_parts.append(text)
                continue
            if msg_role in ("toolResult", "tool") and rtype == "message":  # pi tool result message
                stats["tool_results"] += 1
                turns.append(turn("tool", flatten(content, stats)))
                continue
            role = "assistant" if (rtype == "assistant" or msg_role == "assistant") else "user"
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
                    if btype == "thinking":
                        # Readable thinking text (most Claude blocks are redacted
                        # empty) trains as out-loud assistant reasoning.
                        t = clean_text(flatten(block.get("thinking") or "", stats))
                        if t:
                            stats["thinking_included"] += 1
                            turns.append(turn("assistant", t))
                    elif btype == "text" and block.get("text", "").strip():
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
                    elif btype in ("toolCall", "tool_call"):  # pi assistant tool call block
                        stats["tool_calls"] += 1
                        args = block.get("arguments") or block.get("args") or block.get("input") or {}
                        turns.append(turn("assistant_tool_call",
                                          f"{block.get('name')} {flatten(args, stats)}"))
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
    with path.open("r", errors="replace") as fh:
        for line in fh:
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
                if not text:
                    continue
                if role != "assistant" and text.startswith(CODEX_PREAMBLE_PREFIXES):
                    if text not in system and len(system) < 24_000:
                        system = (system + "\n\n" + text).strip() if system else text
                    continue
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
    with path.open("r", errors="replace") as fh:
        for line in fh:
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
                cmd = clean_text(str(item.get("command", "")))[:HEAD_CHARS]
                turns.append(turn("assistant_tool_call", f"shell {cmd}" if cmd else "shell"))
                turns.append(turn("tool", out))
            elif itype == "file_change":
                turns.append(turn("assistant", f"[file_change] {flatten(item.get('changes'), stats)}"))
    return "", turns


def append_chat(turns: list[dict], role: str, value, stats: dict) -> None:
    flat = flatten(value, stats)
    if role == "user":
        stripped = flat.lstrip()
        if stripped.startswith("Base directory for this skill:"):
            stats["skill_bodies_dropped"] += 1
            return
        if stripped.startswith("<task-notification>"):
            stats["task_notifications_dropped"] += 1
            return
    text = clean_text(flat)
    if text:
        turns.append(turn(role, text))


def parse_messages_list(messages: list, stats: dict) -> tuple[str, list[dict]]:
    system = ""
    turns: list[dict] = []
    for m in messages:
        if not isinstance(m, dict):
            continue
        role = str(m.get("role") or "")
        if m.get("reasoning_content"):
            stats["reasoning_dropped"] += 1
        if role == "system":
            if not system:
                system = flatten(m.get("content"), stats)
            continue
        if role in ("tool", "function"):
            stats["tool_results"] += 1
            turns.append(turn("tool", flatten(m.get("content"), stats)))
            continue
        r = "assistant" if role in ("assistant", "model", "gemini", "agent") else "user"
        explicit_mask = None
        if "train_loss_mask" in m and m["train_loss_mask"] is not None:
            explicit_mask = 1 if m["train_loss_mask"] else 0
        elif "mask" in m and m["mask"] is not None:
            explicit_mask = 1 if m["mask"] else 0
        before = len(turns)
        append_chat(turns, r, m.get("content"), stats)
        if explicit_mask is not None:
            for added in turns[before:]:
                added["mask"] = explicit_mask
        for tc in m.get("tool_calls") or []:
            if not isinstance(tc, dict):
                continue
            stats["tool_calls"] += 1
            fn = tc.get("function") or {}
            name = fn.get("name") or tc.get("function_name") or tc.get("name") or "tool"
            args = fn.get("arguments", tc.get("arguments", {}))
            arg_text = args if isinstance(args, str) else flatten(args, stats)
            turns.append(turn("assistant_tool_call", f"{name} {arg_text}", mask=explicit_mask))
    return system, turns


def parse_generic_json(path: Path, stats: dict) -> tuple[str, list[dict]]:
    data = json.loads(path.read_text(errors="replace"))
    if isinstance(data, dict) and isinstance(data.get("messages"), list):
        return parse_messages_list(data["messages"], stats)
    if isinstance(data, list):
        return parse_messages_list(data, stats)
    return "", []


def parse_atif(path: Path, stats: dict) -> tuple[str, list[dict]]:
    data = json.loads(path.read_text(errors="replace"))
    turns: list[dict] = []
    for step in data.get("steps") or []:
        if not isinstance(step, dict):
            continue
        if step.get("reasoning_content"):
            stats["reasoning_dropped"] += 1
        src = step.get("source")
        if src == "user":
            append_chat(turns, "user", step.get("message"), stats)
        elif src in ("agent", "model", "assistant"):
            append_chat(turns, "assistant", step.get("message"), stats)
            for tc in step.get("tool_calls") or []:
                if not isinstance(tc, dict):
                    continue
                stats["tool_calls"] += 1
                turns.append(turn("assistant_tool_call",
                                  f"{tc.get('function_name') or tc.get('name')} "
                                  f"{flatten(tc.get('arguments') or {}, stats)}"))
            if step.get("observation") is not None:
                stats["tool_results"] += 1
                turns.append(turn("tool", flatten(step["observation"], stats)))
    return "", turns


def parse_gemini_cli(path: Path, stats: dict) -> tuple[str, list[dict]]:
    turns: list[dict] = []
    with path.open("r", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if row.get("type") == "user":
                content = row.get("content")
                if isinstance(content, list):
                    for block in content:
                        if not isinstance(block, dict):
                            continue
                        if block.get("text"):
                            append_chat(turns, "user", block["text"], stats)
                        elif "functionResponse" in block:
                            fr = block["functionResponse"] or {}
                            resp = fr.get("response") or {}
                            out = resp.get("output", resp) if isinstance(resp, dict) else resp
                            stats["tool_results"] += 1
                            turns.append(turn("tool", flatten(out, stats)))
                        elif "inlineData" in block:
                            stats["images_dropped"] += 1
                            turns.append(turn("user", "[image omitted]"))
                else:
                    append_chat(turns, "user", content, stats)
            elif row.get("type") == "gemini":
                thoughts = row.get("thoughts")
                if thoughts:
                    t = flatten(thoughts, stats)
                    if t and t.strip():
                        stats["thinking_included"] += 1
                        append_chat(turns, "assistant", t, stats)
                    else:
                        stats["reasoning_dropped"] += 1
                append_chat(turns, "assistant", row.get("content"), stats)
                for tc in row.get("toolCalls") or []:
                    if not isinstance(tc, dict):
                        continue
                    stats["tool_calls"] += 1
                    turns.append(turn("assistant_tool_call",
                                      f"{tc.get('name')} {flatten(tc.get('args') or {}, stats)}"))
    return "", turns


def parse_messages_jsonl_conversations(path: Path, stats: dict) -> list[tuple[str, list[dict]]]:
    """Each JSONL row with a messages list is an independent conversation."""
    convs: list[tuple[str, list[dict]]] = []
    with path.open("r", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(row, dict) and isinstance(row.get("messages"), list):
                s, t = parse_messages_list(row["messages"], stats)
                if t:
                    convs.append((s, t))
    return convs


def parse_messages_jsonl(path: Path, stats: dict) -> tuple[str, list[dict]]:
    convs = parse_messages_jsonl_conversations(path, stats)
    if not convs:
        return "", []
    system = next((s for s, _ in convs if s), "")
    turns = [t for _, ts in convs for t in ts]
    return system, turns


def parse_chat_export(path: Path, stats: dict) -> tuple[str, list[dict]]:
    system = ""
    turns: list[dict] = []
    with path.open("r", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            role = str(row.get("role") or "")
            text = row.get("text") or row.get("content")
            if role == "system":
                if not system:
                    system = flatten(text, stats)
                continue
            if role in ("tool", "function"):
                stats["tool_results"] += 1
                turns.append(turn("tool", flatten(text, stats)))
                continue
            if role == "assistant_tool_call":
                stats["tool_calls"] += 1
                turns.append(turn("assistant_tool_call", flatten(text, stats)))
                continue
            r = "assistant" if role in ("assistant", "model", "gemini", "agent") else "user"
            append_chat(turns, r, text, stats)
    return system, turns


def _responses_item_turns(item, stats: dict, turns: list[dict]) -> None:
    if not isinstance(item, dict):
        return
    itype = item.get("type")
    if itype == "reasoning":
        stats["reasoning_dropped"] += 1
        return
    if itype == "function_call":
        stats["tool_calls"] += 1
        turns.append(turn("assistant_tool_call",
                          f"{item.get('name')} {flatten(item.get('arguments') or {}, stats)}"))
        return
    if itype == "function_call_output":
        stats["tool_results"] += 1
        turns.append(turn("tool", flatten(item.get("output"), stats)))
        return
    if itype == "message":
        role = item.get("role", "user")
        if role == "developer":
            stats["developer_dropped"] += 1
            return
        append_chat(turns, "assistant" if role == "assistant" else "user",
                    item.get("content"), stats)


def parse_frontiercs_dir(path: Path, stats: dict) -> tuple[str, list[dict]]:
    # Codex Responses route: model/<n>.request holds the full input list
    # for call n; model/<n>.response holds that call's output items.
    reqs = sorted(path.glob("model/*.request"),
                  key=lambda p: int(p.stem) if p.stem.isdigit() else -1)
    if reqs:
        latest = reqs[-1]
        try:
            req = json.loads(latest.read_text(errors="replace"))
        except (json.JSONDecodeError, OSError):
            return "", []
        def resolve(item):
            if isinstance(item, str) and item.startswith("sha256:"):
                ip = path / "model" / "items" / item[7:]
                try:
                    return json.loads(ip.read_text(errors="replace"))
                except (json.JSONDecodeError, OSError):
                    return None
            return item

        if isinstance(req.get("messages"), list):
            # Chat-completions route with hashed message refs (Neon pi/agy):
            # messages resolve through model/items/, response is SSE chunks.
            msgs = [resolve(m) for m in req["messages"]]
            system, turns = parse_messages_list(
                [m for m in msgs if isinstance(m, dict)], stats)
            resp_path = latest.with_suffix(".response")
            if resp_path.is_file():
                text = resp_path.read_text(errors="replace")
                if "data:" in text:
                    parts: list[str] = []
                    tool_acc: dict[int, dict] = {}
                    saw_r = False
                    for line in text.splitlines():
                        if not line.startswith("data:"):
                            continue
                        payload = line[5:].strip()
                        if payload == "[DONE]":
                            break
                        try:
                            chunk = json.loads(payload)
                        except json.JSONDecodeError:
                            continue
                        for ch in chunk.get("choices") or []:
                            delta = ch.get("delta") or {}
                            if delta.get("reasoning_content"):
                                saw_r = True
                            if delta.get("content"):
                                parts.append(delta["content"])
                            for tc in delta.get("tool_calls") or []:
                                slot = tool_acc.setdefault(int(tc.get("index", 0)),
                                                            {"name": "", "arguments": ""})
                                fn = tc.get("function") or {}
                                if fn.get("name"):
                                    slot["name"] = fn["name"]
                                if fn.get("arguments"):
                                    slot["arguments"] += fn["arguments"]
                    if saw_r:
                        stats["reasoning_dropped"] += 1
                    final_text = clean_text("".join(parts))
                    if final_text:
                        turns.append(turn("assistant", final_text))
                    for idx in sorted(tool_acc):
                        stats["tool_calls"] += 1
                        turns.append(turn("assistant_tool_call",
                                          f"{tool_acc[idx]['name']} {flatten(tool_acc[idx]['arguments'], stats)}"))
                else:
                    try:
                        msg = (json.loads(text).get("choices") or [{}])[0].get("message") or {}
                    except (json.JSONDecodeError, OSError):
                        msg = {}
                    if msg.get("content"):
                        turns.append(turn("assistant", flatten(msg["content"], stats)))
                    for tc in msg.get("tool_calls") or []:
                        stats["tool_calls"] += 1
                        fn = tc.get("function") or {}
                        turns.append(turn("assistant_tool_call",
                                          f"{fn.get('name')} {flatten(fn.get('arguments') or {}, stats)}"))
            return system, turns

        turns: list[dict] = []
        system = str(req.get("instructions") or "")
        for raw in req.get("input") or []:
            item = resolve(raw)
            if not isinstance(item, dict):
                continue
            if item.get("role") in ("developer", "system") and not system:
                system = flatten(item.get("content"), stats)
                continue
            _responses_item_turns(item, stats, turns)
        resp_path = latest.with_suffix(".response")
        if resp_path.is_file():
            text = resp_path.read_text(errors="replace")
            out_items: list = []
            if text.lstrip().startswith("event:"):
                acc: dict[int, dict] = {}
                order: list[int] = []
                for line in text.splitlines():
                    if not line.startswith("data:"):
                        continue
                    try:
                        ev = json.loads(line[5:].strip())
                    except json.JSONDecodeError:
                        continue
                    et = ev.get("type")
                    idx = int(ev.get("output_index", 0) or 0)
                    if et == "response.output_item.added":
                        acc[idx] = dict(ev.get("item") or {})
                        if idx not in order:
                            order.append(idx)
                    elif et == "response.output_text.delta":
                        it = acc.setdefault(idx, {"type": "message", "role": "assistant", "content": []})
                        it["_text"] = it.get("_text", "") + str(ev.get("delta") or "")
                    elif et == "response.function_call_arguments.delta":
                        it = acc.setdefault(idx, {"type": "function_call", "name": "", "arguments": ""})
                        it["arguments"] = str(it.get("arguments") or "") + str(ev.get("delta") or "")
                    elif et == "response.output_item.done":
                        acc[idx] = ev.get("item") or acc.get(idx, {})
                        if idx not in order:
                            order.append(idx)
                    elif et == "response.completed":
                        completed = (ev.get("response") or {}).get("output")
                        if isinstance(completed, list):
                            out_items = completed
                if not out_items:
                    for idx in order:
                        it = acc[idx]
                        if it.get("_text"):
                            it["content"] = [{"type": "output_text", "text": it.pop("_text")}]
                        out_items.append(it)
            else:
                try:
                    out_items = json.loads(text).get("output") or []
                except (json.JSONDecodeError, OSError):
                    out_items = []
            for raw in out_items:
                item = resolve(raw)
                if isinstance(item, dict):
                    _responses_item_turns(item, stats, turns)
        return system, turns
    # Chat-completions gateway route: traffic/<n>.request.bin are full
    # message lists (side calls like title generation interleaved);
    # traffic/<n>.response.bin is an SSE stream of the final answer.
    treqs = sorted(path.glob("models/primary/traffic/*.request.bin"),
                   key=lambda p: int(p.name.split(".")[0]) if p.name.split(".")[0].isdigit() else -1)
    main_req = None
    main_data = None
    for rp in treqs:
        try:
            d = json.loads(rp.read_text(errors="replace"))
        except (json.JSONDecodeError, OSError):
            continue
        msgs = d.get("messages") or []
        sys_text = ""
        if msgs and isinstance(msgs[0], dict) and msgs[0].get("role") == "system":
            c = msgs[0].get("content")
            sys_text = c if isinstance(c, str) else flatten(c, stats)
        if "title generator" in sys_text:
            continue
        main_req, main_data = rp, d
    if main_data is None:
        return "", []
    system, turns = parse_messages_list(main_data.get("messages") or [], stats)
    resp_path = main_req.with_name(main_req.name.replace(".request.bin", ".response.bin"))
    if resp_path.is_file():
        text_parts: list[str] = []
        tool_acc: dict[int, dict] = {}
        saw_reasoning = False
        for line in resp_path.read_text(errors="replace").splitlines():
            if not line.startswith("data:"):
                continue
            payload = line[5:].strip()
            if payload == "[DONE]":
                break
            try:
                chunk = json.loads(payload)
            except json.JSONDecodeError:
                continue
            for ch in chunk.get("choices") or []:
                delta = ch.get("delta") or {}
                if delta.get("reasoning_content"):
                    saw_reasoning = True
                if delta.get("content"):
                    text_parts.append(delta["content"])
                for tc in delta.get("tool_calls") or []:
                    slot = tool_acc.setdefault(int(tc.get("index", 0)),
                                                {"name": "", "arguments": ""})
                    fn = tc.get("function") or {}
                    if fn.get("name"):
                        slot["name"] = fn["name"]
                    if fn.get("arguments"):
                        slot["arguments"] += fn["arguments"]
        if saw_reasoning:
            stats["reasoning_dropped"] += 1
        text = clean_text("".join(text_parts))
        if text:
            turns.append(turn("assistant", text))
        for idx in sorted(tool_acc):
            stats["tool_calls"] += 1
            turns.append(turn("assistant_tool_call",
                              f"{tool_acc[idx]['name']} {flatten(tool_acc[idx]['arguments'], stats)}"))
    return system, turns


def detect(path: Path) -> str:
    if path.is_dir():
        return "frontiercs-replay"
    head = path.read_text(errors="replace")[:20000] if path.suffix == ".json" else ""
    if '"schema_version"' in head and '"steps"' in head:
        return "atif"
    if '"messages"' in head:
        return "generic-json"
    with path.open("r", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(row, dict):
                continue
            if row.get("type") == "session_meta":
                return "codex-native"
            if row.get("type") in ("thread.started", "item.completed"):
                return "codex-exec"
            if row.get("type") in ("user", "gemini") and "content" in row and "timestamp" in row:
                return "gemini-cli"
            if isinstance(row.get("messages"), list):
                return "messages-jsonl"
            if "role" in row and ("text" in row or "content" in row) and "message" not in row:
                return "chat-export"
            if "message" in row:
                return "claude"
    return "claude"


def _norm_role(role: str) -> str:
    if role in ("assistant", "assistant_tool_call"):
        return "assistant"
    if role in ("user", "tool"):
        return "user"
    return "system"


def _masked_copy(t: dict) -> dict:
    cp = {"role": t["role"], "content": t["content"], "mask": 0}
    if "_tok" in t:
        cp["_tok"] = t["_tok"]
    return cp


def _build_overlap_prefix(
    sys_turn: dict | None,
    active_user: dict | None,
    prev_body: list[dict],
    next_turn: dict | None,
    max_overlap_tokens: int,
) -> list[dict]:
    """Build masked (mask=0) continuation prefix with sliding context overlap.

    Invariants:
    - Every turn in the returned prefix has mask=0 (read-only context).
    - Never starts the overlap on an orphan `tool` turn.
    - Never ends the overlap on the same normalized role as `next_turn` when
      `next_turn` is assistant-normalized (prevents inkling_sft_train.py from
      merging a mask=0 overlap assistant turn into a mask=1 trainable turn).
    - Keeps the active task's most recent real user prompt anchored at the top.
    """
    overlap: list[dict] = []
    ov_toks = 0
    for t in reversed(prev_body):
        if t.get("role") == "system":
            continue
        tt = turn_tokens(t)
        if overlap and ov_toks + tt > max_overlap_tokens:
            break
        overlap.append(_masked_copy(t))
        ov_toks += tt
    overlap.reverse()

    # Never start overlap on an orphan tool result.
    while overlap and overlap[0]["role"] == "tool":
        overlap.pop(0)

    # Guarantee role boundary separation before the next trainable turn.
    next_nr = _norm_role(next_turn["role"]) if next_turn is not None else ""
    if next_nr == "assistant":
        while overlap and _norm_role(overlap[-1]["role"]) == "assistant":
            overlap.pop()
    elif next_turn is not None and next_turn["role"] == "tool":
        # Ensure the triggering assistant_tool_call precedes an incoming tool result.
        if not overlap or _norm_role(overlap[-1]["role"]) != "assistant":
            for t in reversed(prev_body):
                if t["role"] in ("assistant_tool_call", "assistant"):
                    overlap = [_masked_copy(t)]
                    break

    prefix: list[dict] = []
    if sys_turn is not None:
        prefix.append(_masked_copy(sys_turn))
    if active_user is not None:
        # Anchor active user prompt unless it is already the first turn in overlap.
        already_present = any(
            t["role"] == "user" and t["content"] == active_user["content"]
            for t in overlap
        )
        if not already_present:
            if overlap:
                anchored = {
                    "role": "user",
                    "content": active_user["content"] + "\n\n[Earlier turns omitted; recent context follows.]",
                    "mask": 0,
                }
                prefix.append(anchored)
            else:
                prefix.append(_masked_copy(active_user))
    prefix.extend(overlap)
    return prefix


def segment(
    system: str,
    turns: list[dict],
    max_tokens: int,
    overlap_tokens: int = 6000,
) -> list[list[dict]]:
    if not turns:
        return []
    # Prepend a minimal user turn for prompt-less workspace traces (e.g. PixelWorld)
    # that begin directly with assistant_tool_call (read_file /workspace/prompt.txt).
    first_non_sys = turns[0]
    if first_non_sys["role"] in ("assistant", "assistant_tool_call"):
        turns = [turn("user", "Complete the task in /workspace."), *turns]

    sys_turn = turn("system", system) if system else None
    # Leave template headroom when using the exact Inkling tokenizer.
    using_real_tok = get_real_tokenizer() is not None
    headroom = 1024 if max_tokens >= 131_072 else 640
    cap = max(1024, max_tokens - (headroom if using_real_tok else 0))
    max_ov = min(overlap_tokens, max(0, cap // 4))

    # Precompute per-turn token counts once (O(N), avoids repeated BPE calls).
    t_toks = [turn_tokens(t) for t in turns]
    sys_toks = turn_tokens(sys_turn) if sys_turn is not None else 0

    segments: list[list[dict]] = []
    cur: list[dict] = [sys_turn] if sys_turn is not None else []
    cur_body: list[dict] = []  # turns added in current chunk (excluding prefix)
    cur_tokens = sys_toks
    has_asst_in_cur = False
    active_user: dict | None = None

    idx = 0
    n = len(turns)
    while idx < n:
        item = turns[idx]
        item_toks = t_toks[idx]

        # If a single turn exceeds available space even on a fresh chunk, truncate/split it.
        if sys_toks + item_toks > cap:
            if cur_body:
                segments.append(cur)
                prev_body = list(cur_body)
                cur = _build_overlap_prefix(sys_turn, active_user, prev_body, item, max_ov)
                cur_tokens = est_tokens(cur)
                has_asst_in_cur = any(t["role"] in ("assistant", "assistant_tool_call") for t in cur)
                cur_body = []
            body = item["content"]
            step = max(2000, (cap - sys_toks - 512) * 2)
            for start in range(0, len(body), step):
                piece = turn(item["role"], body[start:start + step])
                pt = turn_tokens(piece)
                if cur_body and cur_tokens + pt > cap:
                    segments.append(cur)
                    cur = [sys_turn] if sys_turn is not None else []
                    cur_tokens = sys_toks
                    has_asst_in_cur = False
                    cur_body = []
                cur.append(piece)
                cur_body.append(piece)
                cur_tokens += pt
                if piece["role"] in ("assistant", "assistant_tool_call"):
                    has_asst_in_cur = True
            if item["role"] == "user":
                active_user = item
            idx += 1
            continue

        if cur_body and cur_tokens + item_toks > cap:
            # Avoid splitting between two consecutive assistant-normalized turns
            # so overlap/new role separation stays clean.
            rewound = 0
            while (
                rewound < 4
                and len(cur_body) > 1
                and _norm_role(cur[-1]["role"]) == "assistant"
                and _norm_role(turns[idx]["role"]) == "assistant"
            ):
                popped = cur.pop()
                cur_body.pop()
                cur_tokens -= turn_tokens(popped)
                idx -= 1
                rewound += 1

            segments.append(cur)
            prev_body = list(cur_body)
            cur = _build_overlap_prefix(sys_turn, active_user, prev_body, turns[idx], max_ov)
            cur_tokens = est_tokens(cur)
            # If prefix + next item still overflows cap, shrink overlap (keeping system + active_user)
            while cur_tokens + t_toks[idx] > cap and len(cur) > (1 if sys_turn else 0) + 1:
                removed = cur.pop(1 if sys_turn else 0)
                cur_tokens -= turn_tokens(removed)
            # Re-verify no orphan tool start after shrinking
            while len(cur) > (1 if sys_turn else 0) and cur[1 if sys_turn else 0]["role"] == "tool":
                removed = cur.pop(1 if sys_turn else 0)
                cur_tokens -= turn_tokens(removed)
            has_asst_in_cur = any(t["role"] in ("assistant", "assistant_tool_call") for t in cur)
            cur_body = []
            continue

        # Never allow a tool result before any assistant turn exists in the current chunk
        if item["role"] == "tool" and not has_asst_in_cur:
            idx += 1
            continue

        cur.append(item)
        cur_body.append(item)
        cur_tokens += item_toks
        if item["role"] in ("assistant", "assistant_tool_call"):
            has_asst_in_cur = True
        elif item["role"] == "user":
            active_user = item
        idx += 1

    if cur_body and any(t.get("mask") for t in cur_body):
        segments.append(cur)
    return segments


def new_stats() -> dict:
    return {"images_dropped": 0, "image_bytes": 0, "image_paths": 0, "truncated_chars": 0,
            "tool_calls": 0, "tool_results": 0, "reasoning_dropped": 0,
            "thinking_included": 0,
            "skill_bodies_dropped": 0, "task_notifications_dropped": 0,
            "developer_dropped": 0, "native_total_tokens": 0}


def parse_trace_conversations(
    path: Path, stats: dict, prompt_file: Path | None = None
) -> tuple[str, list[tuple[str, list[dict]]]]:
    fmt = detect(path)
    if fmt == "messages-jsonl":
        return fmt, parse_messages_jsonl_conversations(path, stats)
    if fmt == "claude":
        system, turns = parse_claude(path, stats)
    elif fmt == "codex-native":
        system, turns = parse_codex_native(path, stats)
    elif fmt == "codex-exec":
        system, turns = parse_codex_exec(path, stats)
    elif fmt == "atif":
        system, turns = parse_atif(path, stats)
    elif fmt == "generic-json":
        system, turns = parse_generic_json(path, stats)
    elif fmt == "gemini-cli":
        system, turns = parse_gemini_cli(path, stats)
    elif fmt == "frontiercs-replay":
        system, turns = parse_frontiercs_dir(path, stats)
    else:
        system, turns = parse_chat_export(path, stats)
    if prompt_file is not None and not any(t["role"] == "user" for t in turns):
        turns.insert(0, turn("user", prompt_file.read_text(errors="replace")))
    return fmt, [(system, turns)] if turns else []


def parse_trace(path: Path, stats: dict, prompt_file: Path | None = None):
    fmt, convs = parse_trace_conversations(path, stats, prompt_file)
    if not convs:
        return fmt, "", []
    system = next((s for s, _ in convs if s), "")
    turns = [t for _, ts in convs for t in ts]
    return fmt, system, turns


def trainable_tokens(seg: list[dict]) -> int:
    return sum(turn_tokens(t) for t in seg if t.get("mask"))


def run_batch(
    manifest_path: Path,
    out_dir: Path,
    max_tokens: int,
    min_tokens: int,
    overlap_tokens: int = 6000,
    min_trainable_tokens: int = 256,
    min_trainable_ratio: float = 0.05,
    require_known_model: bool = True,
    exclude_studies: tuple[str, ...] = (),
) -> dict:
    repo = manifest_path.resolve().parents[2]
    with manifest_path.open("r", errors="replace") as mfh:
        rows = [json.loads(l) for l in mfh if l.strip()]
    subagent_transcripts = {r.get("transcript") for r in rows if r.get("kind") == "subagent"}
    sources: list[dict] = []
    for row in rows:
        if row.get("train_include") is False:
            continue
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
                                "prompt_file": prompt_file, "quality_label": row.get("quality_label")})
        elif row.get("kind") in ("subagent", "external-trace") and row.get("transcript"):
            src = repo / row["transcript"]
            if row.get("replay_dir") and src.is_dir():
                for sub in sorted(p for p in src.iterdir() if p.is_dir()):
                    sources.append({"path": sub, "model": row.get("model"),
                                    "spec_id": row.get("spec_id"),
                                    "study_id": f"{row.get('study_id')}/{sub.name}",
                                    "prompt_file": None, "quality_label": row.get("quality_label")})
            elif src.is_dir():
                pat = row.get("segment_glob") or "**/*.jsonl"
                for sub in sorted(p for p in src.glob(pat) if p.is_file()):
                    sources.append({"path": sub, "model": row.get("model"),
                                    "spec_id": row.get("spec_id"),
                                    "study_id": f"{row.get('study_id')}/{sub.name}",
                                    "prompt_file": None, "quality_label": row.get("quality_label")})
            elif src.is_file():
                sources.append({"path": src, "model": row.get("model"),
                                "spec_id": row.get("spec_id"), "study_id": row.get("study_id"),
                                "prompt_file": None, "quality_label": row.get("quality_label"),
                                "curated": bool(row.get("curated"))})
        elif row.get("kind") == "session-bundle" and row.get("transcript"):
            bundle = repo / row["transcript"]
            sources.append({"path": bundle, "model": row.get("model"),
                            "spec_id": row.get("spec_id"), "study_id": row.get("study_id"),
                            "prompt_file": None, "quality_label": row.get("quality_label")})
            for sub in sorted(bundle.parent.glob("subagents/*.jsonl")):
                if str(sub.relative_to(repo)) in subagent_transcripts:
                    continue
                sources.append({"path": sub, "model": "claude-opus (serenity subagent)",
                                "spec_id": row.get("spec_id"),
                                "study_id": f"{row.get('study_id')}/{sub.name}",
                                "prompt_file": None})

    out_dir.mkdir(parents=True, exist_ok=True)
    totals: dict = {"images_dropped": 0, "image_bytes": 0, "image_paths": 0, "truncated_chars": 0,
                    "tool_calls": 0, "tool_results": 0, "reasoning_dropped": 0,
                    "thinking_included": 0,
                    "skill_bodies_dropped": 0, "task_notifications_dropped": 0,
                    "developer_dropped": 0, "native_total_tokens": 0}
    by_model: dict[str, dict] = {}
    seen: set[str] = set()
    dropped_model: dict[str, int] = {}
    report = {
        "sources": 0,
        "conversations": 0,
        "segments": 0,
        "est_tokens": 0,
        "trainable_est_tokens": 0,
        "tokenizer": "H200kBaseChatTokenizer" if get_real_tokenizer() is not None else "char_estimate",
        "overlap_tokens": overlap_tokens,
        "dropped_small": 0,
        "dropped_low_signal": 0,
        "dropped_duplicate": 0,
        "dropped_model_filter": dropped_model,
        "dropped_excluded_study": 0,
        "over_cap": 0,
        "max_tokens_cap": max_tokens,
        "min_tokens": min_tokens,
        "min_trainable_tokens": min_trainable_tokens,
        "min_trainable_ratio": min_trainable_ratio,
        "dropped": totals,
    }
    with (out_dir / "segments.jsonl").open("w") as f:
        gidx = 0
        for src in sources:
            study_id = str(src.get("study_id") or "")
            if exclude_studies and any(study_id.startswith(p) for p in exclude_studies):
                report["dropped_excluded_study"] += 1
                continue
            resolved_model = resolve_file_model(src["path"], src.get("model"))
            excl = excluded_model_reason(resolved_model, require_known=require_known_model)
            if excl is not None:
                key_m = f"{excl}:{resolved_model}"
                dropped_model[key_m] = dropped_model.get(key_m, 0) + 1
                continue
            stats = new_stats()
            fmt, convs = parse_trace_conversations(src["path"], stats, src.get("prompt_file"))
            for k in totals:
                totals[k] += int(stats.get(k, 0))
            report["sources"] += 1
            is_curated = bool(src.get("curated"))
            for c_idx, (raw_system, turns) in enumerate(convs):
                report["conversations"] += 1
                system = with_model_persona(raw_system, resolved_model, src.get("quality_label"))
                for i, seg in enumerate(segment(system, turns, max_tokens, overlap_tokens=overlap_tokens)):
                    est = est_tokens(seg)
                    eff_min_tok = 64 if is_curated else min_tokens
                    eff_min_tr = 32 if is_curated else min_trainable_tokens
                    if est < eff_min_tok:
                        report["dropped_small"] += 1
                        continue
                    trainable = trainable_tokens(seg)
                    if trainable < eff_min_tr or (est > 0 and trainable / est < min_trainable_ratio):
                        report["dropped_low_signal"] += 1
                        continue
                    key = hashlib.sha256(json.dumps(
                        [(t["role"], t["content"], t.get("mask", 0)) for t in seg]).encode()).hexdigest()
                    if key in seen:
                        report["dropped_duplicate"] += 1
                        continue
                    seen.add(key)
                    clean_seg = [{"role": t["role"], "content": t["content"], "mask": t["mask"]} for t in seg]
                    rec = {
                        "schema_version": "loft.sft.segment.v2",
                        "global_index": gidx,
                        "source_file": str(src["path"]),
                        "source_format": fmt,
                        "source_model": resolved_model,
                        "source_spec_id": src["spec_id"],
                        "source_study_id": f"{study_id}#c{c_idx}" if len(convs) > 1 else study_id,
                        "segment_index": i,
                        "est_tokens": est,
                        "trainable_est_tokens": trainable,
                        "turns": clean_seg,
                    }
                    if src.get("quality_label"):
                        rec["quality_label"] = src["quality_label"]
                    model_label = model_label_for(resolved_model)
                    if model_label:
                        rec["model_label"] = model_label
                    f.write(json.dumps(rec) + "\n")
                    gidx += 1
                    report["segments"] += 1
                    report["est_tokens"] += est
                    report["trainable_est_tokens"] += trainable
                    report["over_cap"] += int(est > max_tokens)
                    agg = by_model.setdefault(str(resolved_model), {"segments": 0, "est_tokens": 0, "trainable_est_tokens": 0})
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
    ap.add_argument("--max-tokens", type=int, default=262_144)
    ap.add_argument("--overlap-tokens", type=int, default=8192,
                    help="masked (mask=0) sliding-window context carried across chunk boundaries")
    ap.add_argument("--min-tokens", type=int, default=0,
                    help="drop segments below this estimated size (batch report counts them)")
    ap.add_argument("--min-trainable-tokens", type=int, default=256,
                    help="drop segments with fewer trainable assistant tokens")
    ap.add_argument("--min-trainable-ratio", type=float, default=0.05,
                    help="drop segments where trainable/total token ratio is below this floor")
    ap.add_argument("--allow-unknown-models", action="store_true",
                    help="keep unconditioned/mixed model sources without a known persona")
    ap.add_argument("--exclude-study", action="append", default=[],
                    help="study_id prefix to exclude in batch mode (repeatable)")
    ap.add_argument("--quality-label", type=str, default=None,
                    help="owner quality verdict stamped on records (batch: from manifest quality_label)")
    ap.add_argument("--model-label", type=str, default=None,
                    help="model-tier label stamped on records (batch: derived from source model)")
    ap.add_argument("--model", type=str, default=None,
                    help="single-trace mode: source model name (persona injection + tier label)")
    args = ap.parse_args()

    if args.manifest is not None:
        if args.out_dir is None:
            ap.error("--manifest requires --out-dir")
        print(json.dumps(run_batch(
            args.manifest,
            args.out_dir,
            args.max_tokens,
            args.min_tokens,
            overlap_tokens=args.overlap_tokens,
            min_trainable_tokens=args.min_trainable_tokens,
            min_trainable_ratio=args.min_trainable_ratio,
            require_known_model=not args.allow_unknown_models,
            exclude_studies=tuple(args.exclude_study),
        ), indent=1))
        return 0
    if args.trace is None or args.out is None:
        ap.error("single-trace mode requires TRACE and --out (or use --manifest/--out-dir)")

    stats = new_stats()
    fmt, system, turns = parse_trace(args.trace, stats, args.prompt_file)
    if args.model:
        system = with_model_persona(system, args.model, args.quality_label)
        if not args.model_label:
            args.model_label = model_label_for(args.model)
    segments = segment(system, turns, args.max_tokens, overlap_tokens=args.overlap_tokens)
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
            rec = {
                "schema_version": "loft.sft.segment.v2",
                "source_file": str(args.trace),
                "source_format": fmt,
                "segment_index": i,
                "segment_count": len(segments),
                "est_tokens": est,
                "trainable_est_tokens": trainable_tokens(seg),
                "turns": [{"role": t["role"], "content": t["content"], "mask": t["mask"]} for t in seg],
            }
            if args.quality_label:
                rec["quality_label"] = args.quality_label
            if args.model_label:
                rec["model_label"] = args.model_label
            f.write(json.dumps(rec) + "\n")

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
