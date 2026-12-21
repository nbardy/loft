#!/usr/bin/env python3
"""Build the Multimodal Visual Loft SFT dataset (`loft.sft.multimodal.v1`).

Extracts real inline rendered images (Claude native base64, Codex native
`input_image` data URIs / `local_image`, Gemini `inlineData`, and curated
local render files) from our gold/silver Loft look-dev traces under
`out/tinker_rollouts/` (curated `GOLD_ENTRIES` from
`tools/index_tinker_rollouts.py`) and `out/rollouts/` (traces with inline
images), while excluding `draft_lower_quality` and failed `stage1..5`
regressions.

Features:
- Reuses persona conditioning (`MODEL_PERSONAS`, `with_model_persona`) and text
  sanitization (`clean_text`, `trunc`, Codex preamble demotion) from
  `tools/trace_to_sft.py`.
- Decodes and normalizes images with Pillow (`RGB`, max long edge 640px,
  JPEG q85) into content-addressed `<out-dir>/images/<sha256[:16]>.jpg`.
- Subsamples evenly to `--max-images-per-segment` (default 24) keeping first,
  last, and every k-th render when a segment has more than 24 renders.
- Segments at `<= 262,144` tokens using real `H200kBaseChatTokenizer` text
  tokens + exact `TmlV0Renderer` image patch tokens (`ceil(W/40)*ceil(H/40)+8`),
  with 0 orphan tool starts, 0 unconditioned prompts, and 8,192-token masked
  sliding-window overlap on continuations.
- Preserves explicit `train_loss_mask` on curated multi-turn corrective rows.
- Supports repeatable `--merge-text-segments PATH` to bundle text-only
  `loft.sft.segment.v2` datasets (such as `out/dataset/loft-stdlib-polish-v1/segments.jsonl`)
  into one unified, deterministically shuffled Pass-2 dataset.
- Built-in `--verify-sample N` gate renders a representative multimodal +
  stdlib sample through `TmlV0Renderer.build_supervised_examples(..., effort=0.0)`
  and `datum_from_model_input_weights` with zero paid API calls.
"""
from __future__ import annotations

import argparse
import base64
from collections import defaultdict
import hashlib
import io
import json
import math
from pathlib import Path
import re
import sys
from typing import Any, Sequence

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT_DEFAULT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import index_tinker_rollouts as itr  # noqa: E402
import trace_to_sft as tts  # noqa: E402

SCHEMA_VERSION = "loft.sft.multimodal.v1"
CTX_64K = 65_536
CTX_256K = 262_144

# Verified live on TmlV0Renderer: ImageChunk.length == ceil(W/40) * ceil(H/40).
IMAGE_PATCH_PX = 40
IMAGE_WRAPPER_TOKENS = 8

# Verified Tinker SDK Inkling-2-Small pricing (USD / 1M tokens).
INKLING_SMALL_64K_USD_PER_1M = 1.50
INKLING_SMALL_256K_USD_PER_1M = 3.00

WIRE_THINK_BLOCK_RE = re.compile(r"<\|content_thinking\|>.*?(?:<\|end_message\|>|$)", re.S)
WIRE_CONTROL_RE = re.compile(
    r"<\|(?:content_thinking|message_model|message_user|message_system|"
    r"end_message|content_model_end_sampling|content_text|start_of_turn|end_of_turn)\|>"
)
DATA_URI_B64_RE = re.compile(r"^data:image/[^;]+;base64,(.*)$", re.S | re.I)
CODEX_MISSING_DASH_IMG_RE = re.compile(
    r"Codex could not read the local image at `-`:[^\n]*\n?"
)


# ---------------------------------------------------------------------------
# Text hygiene & exact multimodal token estimation
# ---------------------------------------------------------------------------


def sanitize_wire_tokens(text: str) -> str:
    """Strip any leaked Inkling wire control tokens from text."""
    if "<|" not in text:
        return text.strip()
    without_thinking = WIRE_CONTROL_RE.sub("", WIRE_THINK_BLOCK_RE.sub("", text)).strip()
    if without_thinking:
        return without_thinking
    return WIRE_CONTROL_RE.sub("", text).strip()


def sanitize_text(text: str) -> str:
    cleaned = tts.clean_text(text)
    if "Codex could not read the local image at `-`" in cleaned:
        cleaned = CODEX_MISSING_DASH_IMG_RE.sub("", cleaned).strip()
    return sanitize_wire_tokens(cleaned)


def estimate_image_tokens(width: int, height: int) -> int:
    w = max(1, int(width))
    h = max(1, int(height))
    return math.ceil(w / IMAGE_PATCH_PX) * math.ceil(h / IMAGE_PATCH_PX) + IMAGE_WRAPPER_TOKENS


def estimate_text_tokens(text: str) -> int:
    if not text:
        return 0
    tok = tts.get_real_tokenizer()
    if tok is not None:
        return len(tok.encode_ordinary(text))
    return (len(text) * 5) // 11 + 1


def estimate_parts_tokens(parts: Sequence[dict[str, Any]]) -> int:
    tok = tts.get_real_tokenizer()
    overhead = 16 if tok is not None else 48
    total = overhead
    for p in parts:
        ptype = p.get("type")
        if ptype == "text":
            total += estimate_text_tokens(str(p.get("text") or ""))
        elif ptype in ("image_path", "image"):
            total += estimate_image_tokens(int(p.get("width") or 640), int(p.get("height") or 360))
    return total


def turn_tokens(t: dict[str, Any]) -> int:
    cached = t.get("_tok")
    if cached is not None:
        return int(cached)
    val = estimate_parts_tokens(t.get("parts") or [])
    t["_tok"] = val
    return val


def est_turns_tokens(turns: Sequence[dict[str, Any]]) -> int:
    return sum(turn_tokens(t) for t in turns)


def estimate_message_tokens(msg: dict[str, Any]) -> int:
    tok = tts.get_real_tokenizer()
    overhead = 16 if tok is not None else 48
    content = msg.get("content")
    if isinstance(content, str):
        return estimate_text_tokens(content) + overhead
    if isinstance(content, list):
        return estimate_parts_tokens(content)
    return overhead


def estimate_messages_tokens(messages: Sequence[dict[str, Any]], masked_prefix_msg_count: int) -> tuple[int, int]:
    total = 0
    trainable = 0
    for idx, m in enumerate(messages):
        mt = estimate_message_tokens(m)
        total += mt
        if idx >= masked_prefix_msg_count and m.get("role") == "assistant":
            trainable += mt
    return total, trainable


def count_message_images(messages: Sequence[dict[str, Any]]) -> int:
    count = 0
    for m in messages:
        content = m.get("content")
        if isinstance(content, list):
            for p in content:
                if isinstance(p, dict) and p.get("type") in ("image_path", "image"):
                    count += 1
    return count


# ---------------------------------------------------------------------------
# Content-addressed Pillow image extraction & normalization store
# ---------------------------------------------------------------------------


class ImageStore:
    """Decodes raw/base64/local images, resizes to RGB JPEG, and deduplicates by SHA-256."""

    def __init__(self, out_dir: Path, max_image_dim: int = 640, jpeg_quality: int = 85) -> None:
        if max_image_dim < 16:
            raise ValueError(f"max_image_dim must be >= 16, got {max_image_dim}")
        if not 1 <= jpeg_quality <= 100:
            raise ValueError(f"jpeg_quality must be in 1..100, got {jpeg_quality}")
        self.out_dir = Path(out_dir)
        self.images_dir = self.out_dir / "images"
        self.images_dir.mkdir(parents=True, exist_ok=True)
        self.max_image_dim = int(max_image_dim)
        self.jpeg_quality = int(jpeg_quality)

        self._raw_cache: dict[str, dict[str, Any]] = {}
        self._written_hashes: set[str] = set()
        self.stats: dict[str, int] = {
            "images_extracted": 0,
            "images_unique": 0,
            "images_dedup_hits": 0,
            "images_decode_errors": 0,
            "images_missing_local": 0,
            "image_bytes_written": 0,
        }

    def ingest_bytes(self, raw: bytes) -> dict[str, Any] | None:
        if not raw:
            self.stats["images_decode_errors"] += 1
            return None
        raw_hash = hashlib.sha256(raw).hexdigest()
        cached = self._raw_cache.get(raw_hash)
        if cached is not None:
            self.stats["images_extracted"] += 1
            self.stats["images_dedup_hits"] += 1
            return dict(cached)

        try:
            from PIL import Image, ImageOps

            with Image.open(io.BytesIO(raw)) as im:
                im = ImageOps.exif_transpose(im)
                if im.mode in ("RGBA", "LA") or (im.mode == "P" and "transparency" in im.info):
                    rgba = im.convert("RGBA")
                    bg = Image.new("RGBA", rgba.size, (0, 0, 0, 255))
                    im = Image.alpha_composite(bg, rgba).convert("RGB")
                elif im.mode != "RGB":
                    im = im.convert("RGB")
                w, h = im.size
                if w <= 0 or h <= 0:
                    self.stats["images_decode_errors"] += 1
                    return None
                long_edge = max(w, h)
                if long_edge > self.max_image_dim:
                    scale = self.max_image_dim / float(long_edge)
                    new_w = max(1, int(round(w * scale)))
                    new_h = max(1, int(round(h * scale)))
                    im = im.resize((new_w, new_h), Image.Resampling.LANCZOS)
                    w, h = im.size
                buf = io.BytesIO()
                im.save(buf, format="JPEG", quality=self.jpeg_quality, optimize=True)
                jpeg_bytes = buf.getvalue()
        except Exception:
            self.stats["images_decode_errors"] += 1
            return None

        digest = hashlib.sha256(jpeg_bytes).hexdigest()[:16]
        rel_path = f"images/{digest}.jpg"
        dst = self.out_dir / rel_path
        if digest in self._written_hashes:
            self.stats["images_dedup_hits"] += 1
        else:
            dst.write_bytes(jpeg_bytes)
            self._written_hashes.add(digest)
            self.stats["images_unique"] += 1
            self.stats["image_bytes_written"] += len(jpeg_bytes)

        self.stats["images_extracted"] += 1
        part = {"type": "image_path", "path": rel_path, "width": int(w), "height": int(h)}
        self._raw_cache[raw_hash] = part
        return dict(part)

    def ingest_base64(self, payload: str) -> dict[str, Any] | None:
        if not isinstance(payload, str):
            self.stats["images_decode_errors"] += 1
            return None
        s = payload.strip()
        m = DATA_URI_B64_RE.match(s)
        if m:
            s = m.group(1)
        s = re.sub(r"\s+", "", s)
        if not s:
            self.stats["images_decode_errors"] += 1
            return None
        pad = (-len(s)) % 4
        if pad:
            s += "=" * pad
        try:
            raw = base64.b64decode(s, validate=False)
        except Exception:
            self.stats["images_decode_errors"] += 1
            return None
        return self.ingest_bytes(raw)

    def ingest_local_file(self, path_str: str, search_roots: Sequence[Path]) -> dict[str, Any] | None:
        if not isinstance(path_str, str):
            self.stats["images_missing_local"] += 1
            return None
        ps = path_str.strip()
        if not ps or ps == "-":
            self.stats["images_missing_local"] += 1
            return None
        p = Path(ps)
        candidates: list[Path] = [p] if p.is_absolute() else [root / p for root in search_roots]
        for cand in candidates:
            if cand.is_file():
                try:
                    return self.ingest_bytes(cand.read_bytes())
                except OSError:
                    self.stats["images_decode_errors"] += 1
                    return None
        self.stats["images_missing_local"] += 1
        return None


# ---------------------------------------------------------------------------
# Multimodal block & trace parsers (Claude, Codex native, curated messages-jsonl)
# ---------------------------------------------------------------------------


def make_turn(role: str, parts: list[dict[str, Any]], mask: int | None = None) -> dict[str, Any]:
    if mask is None:
        mask = 1 if role in ("assistant", "assistant_tool_call") else 0
    return {"role": role, "parts": parts, "mask": int(mask)}


def _append_text_part(parts: list[dict[str, Any]], text: str, stats: dict[str, int], *, truncate: bool = True) -> None:
    if not text:
        return
    if truncate:
        text, cut = tts.trunc(text)
        stats["truncated_chars"] += cut
    cleaned = sanitize_text(text)
    if not cleaned:
        return
    if parts and parts[-1].get("type") == "text":
        parts[-1]["text"] += "\n\n" + cleaned
    else:
        parts.append({"type": "text", "text": cleaned})


def _extract_image_from_block(
    block: dict[str, Any],
    image_store: ImageStore,
    search_roots: Sequence[Path],
) -> dict[str, Any] | None:
    btype = str(block.get("type") or "")

    # Claude native: {"type": "image", "source": {"type": "base64", "media_type": ..., "data": ...}}
    if btype == "image" and isinstance(block.get("source"), dict):
        src = block["source"]
        if src.get("type") == "base64" and src.get("data"):
            return image_store.ingest_base64(str(src["data"]))
        if src.get("path"):
            return image_store.ingest_local_file(str(src["path"]), search_roots)
        return None

    # Codex native: {"type": "input_image", "image_url": "data:image/...;base64,..."}
    if btype in ("input_image", "image_url"):
        iu = block.get("image_url")
        if isinstance(iu, dict):
            iu = iu.get("url")
        if isinstance(iu, str) and iu:
            if iu.lstrip().lower().startswith("data:image/"):
                return image_store.ingest_base64(iu)
            return image_store.ingest_local_file(iu, search_roots)
        if block.get("path"):
            return image_store.ingest_local_file(str(block["path"]), search_roots)
        return None

    # Local image block: {"type": "local_image" | "image_path", "path": "..."}
    if btype in ("local_image", "image_path"):
        lp = block.get("path") or block.get("image_path")
        if lp:
            return image_store.ingest_local_file(str(lp), search_roots)
        return None

    # Generic image block with direct path or image_path
    if btype == "image":
        if block.get("image_path") or block.get("path"):
            return image_store.ingest_local_file(str(block.get("image_path") or block.get("path")), search_roots)
        if block.get("data"):
            return image_store.ingest_base64(str(block["data"]))
        return None

    # Gemini CLI inlineData: {"inlineData": {"mimeType": "image/...", "data": "..."}}
    if isinstance(block.get("inlineData"), dict):
        data = block["inlineData"].get("data")
        if data:
            return image_store.ingest_base64(str(data))
        return None

    return None


def _is_image_block(block: dict[str, Any]) -> bool:
    btype = str(block.get("type") or "")
    return (
        btype in ("image", "input_image", "local_image", "image_url", "image_path")
        or "inlineData" in block
        or (isinstance(block.get("source"), dict) and block["source"].get("type") == "base64")
    )


def extract_multimodal_parts(
    value: Any,
    image_store: ImageStore,
    search_roots: Sequence[Path],
    stats: dict[str, int],
    *,
    allow_images: bool = True,
    truncate_text: bool = True,
) -> list[dict[str, Any]]:
    """Extract ordered `[text_part | image_path_part]` from str, list of blocks, or dict."""
    parts: list[dict[str, Any]] = []
    if value is None:
        return parts
    if isinstance(value, str):
        _append_text_part(parts, value, stats, truncate=truncate_text)
        return parts
    if isinstance(value, list):
        for item in value:
            if isinstance(item, str):
                _append_text_part(parts, item, stats, truncate=truncate_text)
            elif isinstance(item, dict):
                if _is_image_block(item):
                    if allow_images:
                        img_part = _extract_image_from_block(item, image_store, search_roots)
                        if img_part is not None:
                            parts.append(img_part)
                            stats["images_in_turns"] += 1
                    else:
                        stats["images_dropped_non_user"] += 1
                elif "functionCall" in item or "function_call" in item:
                    fc = item.get("functionCall") or item.get("function_call") or {}
                    stats["tool_calls"] += 1
                    _append_text_part(
                        parts,
                        f"{fc.get('name')} {tts.flatten(fc.get('args') or fc.get('arguments') or {}, stats)}",
                        stats,
                        truncate=truncate_text,
                    )
                elif item.get("text") is not None:
                    _append_text_part(parts, str(item["text"]), stats, truncate=truncate_text)
                elif item.get("content") is not None:
                    sub = extract_multimodal_parts(
                        item["content"],
                        image_store,
                        search_roots,
                        stats,
                        allow_images=allow_images,
                        truncate_text=truncate_text,
                    )
                    for sp in sub:
                        if sp["type"] == "text":
                            _append_text_part(parts, sp["text"], stats, truncate=False)
                        else:
                            parts.append(sp)
        return parts
    if isinstance(value, dict):
        if _is_image_block(value):
            if allow_images:
                img_part = _extract_image_from_block(value, image_store, search_roots)
                if img_part is not None:
                    parts.append(img_part)
                    stats["images_in_turns"] += 1
            return parts
        _append_text_part(parts, json.dumps(value, ensure_ascii=False), stats, truncate=truncate_text)
        return parts
    _append_text_part(parts, str(value), stats, truncate=truncate_text)
    return parts


def new_parse_stats() -> dict[str, int]:
    st = tts.new_stats()
    st["images_in_turns"] = 0
    st["images_dropped_non_user"] = 0
    return st


def _search_roots_for(path: Path, repo_root: Path) -> list[Path]:
    roots = [path.parent, path.parent.parent, repo_root]
    out: list[Path] = []
    seen: set[Path] = set()
    for r in roots:
        rr = r.resolve()
        if rr not in seen:
            seen.add(rr)
            out.append(rr)
    return out


def parse_claude_multimodal(
    path: Path,
    image_store: ImageStore,
    repo_root: Path,
    stats: dict[str, int],
) -> tuple[str, list[dict[str, Any]]]:
    search_roots = _search_roots_for(path, repo_root)
    system_parts: list[str] = []
    seen_sys: set[str] = set()
    turns: list[dict[str, Any]] = []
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
            if (
                rtype == "attachment"
                and row.get("renderedRole") == "system"
                and (row.get("attachment") or {}).get("type") in tts.SYSTEM_ATTACHMENT_TYPES
            ):
                for rend in row.get("rendered") or []:
                    text = sanitize_text(str(rend.get("content", "")))
                    if not text:
                        continue
                    key = hashlib.sha256(text.encode()).hexdigest()
                    if key not in seen_sys:
                        seen_sys.add(key)
                        system_parts.append(text)
                continue
            # Strictly skip api-request-blob, progress, queue-operation, etc.
            if rtype not in ("user", "assistant", "message"):
                continue
            msg = row.get("message") or {}
            content = msg.get("content")
            msg_role = msg.get("role")
            if msg_role == "system" and rtype == "message":
                pieces = [tts.flatten(content, stats)] if content else []
                sections = msg.get("sections") or {}
                if isinstance(sections, dict):
                    pieces += [str(v) for v in sections.values() if isinstance(v, str) and v.strip()]
                text = sanitize_text("\n\n".join(pieces))
                if text:
                    key = hashlib.sha256(text.encode()).hexdigest()
                    if key not in seen_sys:
                        seen_sys.add(key)
                        system_parts.append(text)
                continue
            if msg_role in ("toolResult", "tool") and rtype == "message":
                stats["tool_results"] += 1
                parts = extract_multimodal_parts(content, image_store, search_roots, stats, allow_images=True)
                if parts:
                    turns.append(make_turn("tool", parts, mask=0))
                continue

            role = "assistant" if (rtype == "assistant" or msg_role == "assistant") else "user"
            if isinstance(content, str):
                if role == "user" and content.lstrip().startswith(("<task-notification>", "Base directory for this skill:")):
                    stats["task_notifications_dropped"] += 1
                    continue
                parts = extract_multimodal_parts(content, image_store, search_roots, stats, allow_images=(role == "user"))
                if parts:
                    turns.append(make_turn(role, parts))
            elif isinstance(content, list):
                pending_user_parts: list[dict[str, Any]] = []

                def flush_user_parts() -> None:
                    nonlocal pending_user_parts
                    if pending_user_parts:
                        turns.append(make_turn("user", pending_user_parts, mask=0))
                        pending_user_parts = []

                for block in content:
                    if not isinstance(block, dict):
                        continue
                    btype = block.get("type")
                    if btype == "thinking":
                        t = sanitize_text(tts.flatten(block.get("thinking") or "", stats))
                        if t:
                            stats["thinking_included"] += 1
                            turns.append(make_turn("assistant", [{"type": "text", "text": t}], mask=1))
                    elif btype == "text":
                        raw = str(block.get("text") or "")
                        if not raw.strip():
                            continue
                        if role == "user" and raw.lstrip().startswith("Base directory for this skill:"):
                            stats["skill_bodies_dropped"] += 1
                            continue
                        if role == "user" and raw.lstrip().startswith("<task-notification>"):
                            stats["task_notifications_dropped"] += 1
                            continue
                        if role == "user":
                            _append_text_part(pending_user_parts, raw, stats, truncate=True)
                        else:
                            parts = extract_multimodal_parts(raw, image_store, search_roots, stats, allow_images=False)
                            if parts:
                                turns.append(make_turn("assistant", parts, mask=1))
                    elif btype in ("toolCall", "tool_call"):
                        stats["tool_calls"] += 1
                        args = block.get("arguments") or block.get("args") or block.get("input") or {}
                        text = sanitize_text(f"{block.get('name')} {tts.flatten(args, stats)}")
                        if text:
                            turns.append(make_turn("assistant_tool_call", [{"type": "text", "text": text}], mask=1))
                    elif btype == "tool_use":
                        stats["tool_calls"] += 1
                        inp = block.get("input") or {}
                        tool_inputs[str(block.get("id"))] = (str(block.get("name")), str(inp.get("file_path", "")))
                        text = sanitize_text(f"{block.get('name')} {tts.flatten(inp, stats)}")
                        if text:
                            turns.append(make_turn("assistant_tool_call", [{"type": "text", "text": text}], mask=1))
                    elif btype == "tool_result":
                        flush_user_parts()
                        stats["tool_results"] += 1
                        _, fpath = tool_inputs.get(str(block.get("tool_use_id")), ("", ""))
                        tr_parts = extract_multimodal_parts(
                            block.get("content"), image_store, search_roots, stats, allow_images=True
                        )
                        has_img = any(p["type"] == "image_path" for p in tr_parts)
                        has_txt = any(p["type"] == "text" for p in tr_parts)
                        if has_img and not has_txt and fpath:
                            tr_parts.insert(0, {"type": "text", "text": f"Image: {fpath}"})
                        if tr_parts:
                            turns.append(make_turn("tool", tr_parts, mask=0))
                    elif _is_image_block(block):
                        if role == "user":
                            img_part = _extract_image_from_block(block, image_store, search_roots)
                            if img_part is not None:
                                pending_user_parts.append(img_part)
                                stats["images_in_turns"] += 1
                        else:
                            stats["images_dropped_non_user"] += 1
                flush_user_parts()

    system = "\n\n".join(system_parts)[:200_000]
    return system, turns


def parse_codex_native_multimodal(
    path: Path,
    image_store: ImageStore,
    repo_root: Path,
    stats: dict[str, int],
) -> tuple[str, list[dict[str, Any]]]:
    search_roots = _search_roots_for(path, repo_root)
    system = ""
    turns: list[dict[str, Any]] = []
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
            # Strictly skip event_msg, compacted, turn_context to avoid duplicate images/turns.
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
                is_asst = role == "assistant"
                parts = extract_multimodal_parts(
                    pl.get("content"),
                    image_store,
                    search_roots,
                    stats,
                    allow_images=not is_asst,
                )
                if not parts:
                    continue
                # Demote text-only Codex AGENTS.md / environment preambles into system.
                if (
                    not is_asst
                    and len(parts) == 1
                    and parts[0]["type"] == "text"
                    and parts[0]["text"].startswith(tts.CODEX_PREAMBLE_PREFIXES)
                ):
                    text = parts[0]["text"]
                    if text not in system and len(system) < 24_000:
                        system = (system + "\n\n" + text).strip() if system else text
                    continue
                turns.append(make_turn("assistant" if is_asst else "user", parts))
            elif ptype in ("custom_tool_call", "function_call"):
                stats["tool_calls"] += 1
                raw_input = pl.get("input", pl.get("arguments", ""))
                call_inputs[str(pl.get("call_id") or pl.get("id") or "")] = str(raw_input)
                text = sanitize_text(f"{pl.get('name')} {tts.flatten(raw_input, stats)}")
                if text:
                    turns.append(make_turn("assistant_tool_call", [{"type": "text", "text": text}], mask=1))
            elif ptype in ("custom_tool_call_output", "function_call_output"):
                stats["tool_results"] += 1
                cmd = call_inputs.get(str(pl.get("call_id") or ""), "")
                tr_parts = extract_multimodal_parts(
                    pl.get("output"), image_store, search_roots, stats, allow_images=True
                )
                has_img = any(p["type"] == "image_path" for p in tr_parts)
                has_txt = any(p["type"] == "text" for p in tr_parts)
                if has_img and not has_txt:
                    img_paths = tts.IMAGE_PATH_RE.findall(cmd)
                    if img_paths:
                        tr_parts.insert(0, {"type": "text", "text": f"Image: {img_paths[-1]}"})
                if tr_parts:
                    turns.append(make_turn("tool", tr_parts, mask=0))
            elif ptype == "reasoning":
                stats["reasoning_dropped"] += 1

    return sanitize_text(system), turns


def parse_messages_list_multimodal(
    messages: list[Any],
    image_store: ImageStore,
    search_roots: Sequence[Path],
    stats: dict[str, int],
) -> tuple[str, list[dict[str, Any]]]:
    system = ""
    turns: list[dict[str, Any]] = []
    for m in messages:
        if not isinstance(m, dict):
            continue
        role = str(m.get("role") or "").strip()
        if m.get("reasoning_content"):
            stats["reasoning_dropped"] += 1
        if role == "system":
            if not system:
                parts = extract_multimodal_parts(
                    m.get("content"), image_store, search_roots, stats, allow_images=False, truncate_text=False
                )
                system = "\n\n".join(p["text"] for p in parts if p["type"] == "text")
            continue

        # Collect optional top-level `"images": ["renders/...", ...]` field used by curated packs.
        extra_imgs: list[dict[str, Any]] = []
        for img_ref in m.get("images") or []:
            if isinstance(img_ref, str):
                ip = (
                    image_store.ingest_base64(img_ref)
                    if img_ref.lstrip().lower().startswith("data:image/")
                    else image_store.ingest_local_file(img_ref, search_roots)
                )
                if ip is not None:
                    extra_imgs.append(ip)
                    stats["images_in_turns"] += 1
            elif isinstance(img_ref, dict):
                ip = _extract_image_from_block(img_ref, image_store, search_roots)
                if ip is not None:
                    extra_imgs.append(ip)
                    stats["images_in_turns"] += 1

        if role in ("tool", "function"):
            stats["tool_results"] += 1
            parts = extract_multimodal_parts(m.get("content"), image_store, search_roots, stats, allow_images=True)
            parts.extend(extra_imgs)
            if parts:
                turns.append(make_turn("tool", parts, mask=0))
            continue

        is_asst = role in ("assistant", "model", "gemini", "agent")
        norm_role = "assistant" if is_asst else "user"
        explicit_mask: int | None = None
        if "train_loss_mask" in m and m["train_loss_mask"] is not None:
            explicit_mask = 1 if bool(m["train_loss_mask"]) else 0
        elif "mask" in m and m["mask"] is not None:
            explicit_mask = 1 if bool(m["mask"]) else 0

        parts = extract_multimodal_parts(
            m.get("content"),
            image_store,
            search_roots,
            stats,
            allow_images=not is_asst,
            truncate_text=False,
        )
        if not is_asst:
            parts.extend(extra_imgs)

        if norm_role == "user" and len(parts) == 1 and parts[0]["type"] == "text":
            stripped = parts[0]["text"].lstrip()
            if stripped.startswith("Base directory for this skill:"):
                stats["skill_bodies_dropped"] += 1
                parts = []
            elif stripped.startswith("<task-notification>"):
                stats["task_notifications_dropped"] += 1
                parts = []

        if parts:
            turns.append(make_turn(norm_role, parts, mask=explicit_mask))

        # Curated packs (e.g. obsidian_golem) sometimes attach rendered output `"images"`
        # onto an assistant turn. Never train cross-entropy loss on image tokens inside
        # assistant turns: emit them as a following weight-0 tool observation instead.
        if is_asst and extra_imgs:
            turns.append(
                make_turn("tool", [{"type": "text", "text": "Rendered output:"}, *extra_imgs], mask=0)
            )

        for tc in m.get("tool_calls") or []:
            if not isinstance(tc, dict):
                continue
            stats["tool_calls"] += 1
            fn = tc.get("function") or {}
            name = fn.get("name") or tc.get("function_name") or tc.get("name") or "tool"
            args = fn.get("arguments", tc.get("arguments", {}))
            arg_text = args if isinstance(args, str) else tts.flatten(args, stats)
            text = sanitize_text(f"{name} {arg_text}")
            if text:
                turns.append(make_turn("assistant_tool_call", [{"type": "text", "text": text}], mask=explicit_mask))
    return system, turns


def parse_messages_jsonl_multimodal(
    path: Path,
    image_store: ImageStore,
    repo_root: Path,
    stats: dict[str, int],
) -> list[tuple[str, list[dict[str, Any]], dict[str, Any]]]:
    search_roots = _search_roots_for(path, repo_root)
    convs: list[tuple[str, list[dict[str, Any]], dict[str, Any]]] = []
    with path.open("r", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(row, dict) or not isinstance(row.get("messages"), list):
                continue
            if row.get("training_eligible") is False:
                continue
            sys_txt, turns = parse_messages_list_multimodal(row["messages"], image_store, search_roots, stats)
            if turns:
                meta = {
                    "row_id": row.get("id"),
                    "quality_label": row.get("quality_label"),
                    "source_model": row.get("source_model"),
                }
                convs.append((sys_txt, turns, meta))
    return convs


def parse_trace_multimodal(
    path: Path,
    image_store: ImageStore,
    repo_root: Path,
    stats: dict[str, int],
    prompt_file: Path | None = None,
) -> tuple[str, list[tuple[str, list[dict[str, Any]], dict[str, Any]]]]:
    fmt = tts.detect(path)
    if fmt == "messages-jsonl":
        return fmt, parse_messages_jsonl_multimodal(path, image_store, repo_root, stats)
    if fmt == "claude":
        sys_txt, turns = parse_claude_multimodal(path, image_store, repo_root, stats)
    elif fmt == "codex-native":
        sys_txt, turns = parse_codex_native_multimodal(path, image_store, repo_root, stats)
    else:
        # Delegate remaining text-only formats to trace_to_sft and lift into parts format.
        _, convs = tts.parse_trace_conversations(path, stats, prompt_file)
        out_convs: list[tuple[str, list[dict[str, Any]], dict[str, Any]]] = []
        for s, ts in convs:
            lifted = [
                make_turn(t["role"], [{"type": "text", "text": sanitize_text(str(t["content"]))}], mask=t.get("mask"))
                for t in ts
                if sanitize_text(str(t.get("content") or ""))
            ]
            if lifted:
                out_convs.append((sanitize_text(s), lifted, {}))
        return fmt, out_convs

    if prompt_file is not None and prompt_file.is_file() and not any(t["role"] == "user" for t in turns):
        ptxt = sanitize_text(prompt_file.read_text(errors="replace"))
        if ptxt:
            turns.insert(0, make_turn("user", [{"type": "text", "text": ptxt}], mask=0))
    return fmt, [(sys_txt, turns, {})] if turns else []


# ---------------------------------------------------------------------------
# Multimodal 256K segmentation, overlap prefix, image subsampling & normalization
# ---------------------------------------------------------------------------


def _norm_role(role: str) -> str:
    if role in ("assistant", "assistant_tool_call"):
        return "assistant"
    if role in ("user", "tool"):
        return "user"
    return "system"


def _masked_copy(t: dict[str, Any]) -> dict[str, Any]:
    cp: dict[str, Any] = {
        "role": t["role"],
        "parts": [dict(p) for p in t["parts"]],
        "mask": 0,
    }
    if "_tok" in t:
        cp["_tok"] = t["_tok"]
    return cp


def _turn_text_signature(t: dict[str, Any]) -> str:
    return "\n".join(p["text"] for p in t.get("parts") or [] if p.get("type") == "text")


def _build_overlap_prefix(
    sys_turn: dict[str, Any] | None,
    active_user: dict[str, Any] | None,
    prev_body: list[dict[str, Any]],
    next_turn: dict[str, Any] | None,
    max_overlap_tokens: int,
) -> list[dict[str, Any]]:
    """Build masked (mask=0) continuation prefix with sliding context overlap."""
    overlap: list[dict[str, Any]] = []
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

    while overlap and overlap[0]["role"] == "tool":
        overlap.pop(0)

    next_nr = _norm_role(next_turn["role"]) if next_turn is not None else ""
    if next_nr == "assistant":
        while overlap and _norm_role(overlap[-1]["role"]) == "assistant":
            overlap.pop()
    elif next_turn is not None and next_turn["role"] == "tool":
        if not overlap or _norm_role(overlap[-1]["role"]) != "assistant":
            for t in reversed(prev_body):
                if t["role"] in ("assistant_tool_call", "assistant"):
                    overlap = [_masked_copy(t)]
                    break

    prefix: list[dict[str, Any]] = []
    if sys_turn is not None:
        prefix.append(_masked_copy(sys_turn))
    if active_user is not None:
        au_sig = _turn_text_signature(active_user)
        already_present = any(
            t["role"] == "user" and _turn_text_signature(t) == au_sig
            for t in overlap
        )
        if not already_present:
            anchored = _masked_copy(active_user)
            if overlap:
                anchored["parts"].append(
                    {"type": "text", "text": "[Earlier turns omitted; recent context follows.]"}
                )
                anchored.pop("_tok", None)
            prefix.append(anchored)
    prefix.extend(overlap)
    return prefix


def segment_multimodal(
    system: str,
    turns: list[dict[str, Any]],
    max_tokens: int = CTX_256K,
    overlap_tokens: int = 8192,
) -> list[list[dict[str, Any]]]:
    """Segment multimodal turns at <= max_tokens with masked overlap and zero orphan tools."""
    if not turns:
        return []
    if turns[0]["role"] in ("assistant", "assistant_tool_call"):
        turns = [
            make_turn("user", [{"type": "text", "text": "Complete the task in /workspace."}], mask=0),
            *turns,
        ]

    sys_turn = make_turn("system", [{"type": "text", "text": system}], mask=0) if system else None
    using_real_tok = tts.get_real_tokenizer() is not None
    headroom = 1024 if max_tokens >= 131_072 else 640
    cap = max(1024, max_tokens - (headroom if using_real_tok else 0))
    max_ov = min(overlap_tokens, max(0, cap // 4))

    t_toks = [turn_tokens(t) for t in turns]
    sys_toks = turn_tokens(sys_turn) if sys_turn is not None else 0

    segments: list[list[dict[str, Any]]] = []
    cur: list[dict[str, Any]] = [_masked_copy(sys_turn)] if sys_turn is not None else []
    cur_body: list[dict[str, Any]] = []
    cur_tokens = sys_toks
    has_asst_in_cur = False
    active_user: dict[str, Any] | None = None

    idx = 0
    n = len(turns)
    while idx < n:
        item = turns[idx]
        item_toks = t_toks[idx]

        # Single oversized turn: split its text parts while keeping images attached cleanly.
        if sys_toks + item_toks > cap:
            if cur_body:
                segments.append(cur)
                prev_body = list(cur_body)
                cur = _build_overlap_prefix(sys_turn, active_user, prev_body, item, max_ov)
                cur_tokens = est_turns_tokens(cur)
                has_asst_in_cur = any(t["role"] in ("assistant", "assistant_tool_call") for t in cur)
                cur_body = []
            text_body = "\n\n".join(p["text"] for p in item["parts"] if p["type"] == "text")
            img_parts = [dict(p) for p in item["parts"] if p["type"] == "image_path"]
            step = max(2000, (cap - sys_toks - 512) * 2)
            chunks = [text_body[s : s + step] for s in range(0, max(1, len(text_body)), step)]
            for ci, ch_txt in enumerate(chunks):
                ch_parts: list[dict[str, Any]] = []
                if ch_txt.strip():
                    ch_parts.append({"type": "text", "text": ch_txt})
                if ci == len(chunks) - 1 and img_parts:
                    ch_parts.extend(img_parts)
                if not ch_parts:
                    continue
                piece = make_turn(item["role"], ch_parts, mask=item["mask"])
                pt = turn_tokens(piece)
                if cur_body and cur_tokens + pt > cap:
                    segments.append(cur)
                    cur = [_masked_copy(sys_turn)] if sys_turn is not None else []
                    cur_tokens = sys_toks
                    has_asst_in_cur = False
                    cur_body = []
                if piece["role"] == "tool" and not has_asst_in_cur:
                    continue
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
            cur_tokens = est_turns_tokens(cur)
            # Shrink overlap if prefix + next item overflows cap (keep system + active_user).
            base_keep = (1 if sys_turn else 0) + 1
            while cur_tokens + t_toks[idx] > cap and len(cur) > base_keep:
                removed = cur.pop(1 if sys_turn else 0)
                cur_tokens -= turn_tokens(removed)
            # Re-verify zero orphan tool starts after shrinking.
            first_after_sys = 1 if sys_turn else 0
            while len(cur) > first_after_sys and cur[first_after_sys]["role"] == "tool":
                removed = cur.pop(first_after_sys)
                cur_tokens -= turn_tokens(removed)
            has_asst_in_cur = any(t["role"] in ("assistant", "assistant_tool_call") for t in cur)
            cur_body = []
            continue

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


def subsample_segment_images(
    seg: list[dict[str, Any]],
    max_images: int = 24,
) -> tuple[list[dict[str, Any]], int]:
    """Keep up to `max_images` evenly-spaced images (always keeping first and last).

    Returns (new_seg, images_dropped_count).
    """
    locs: list[tuple[int, int]] = []
    for ti, t in enumerate(seg):
        for pi, p in enumerate(t.get("parts") or []):
            if p.get("type") == "image_path":
                locs.append((ti, pi))

    total = len(locs)
    if total <= max_images:
        return seg, 0

    if max_images <= 0:
        keep_loc_set: set[tuple[int, int]] = set()
    elif max_images == 1:
        keep_loc_set = {locs[-1]}
    else:
        keep_indices = {round(i * (total - 1) / (max_images - 1)) for i in range(max_images)}
        keep_loc_set = {locs[i] for i in keep_indices}

    out_seg: list[dict[str, Any]] = []
    dropped = 0
    for ti, t in enumerate(seg):
        new_parts: list[dict[str, Any]] = []
        dropped_here = 0
        for pi, p in enumerate(t.get("parts") or []):
            if p.get("type") == "image_path":
                if (ti, pi) in keep_loc_set:
                    new_parts.append(dict(p))
                else:
                    dropped += 1
                    dropped_here += 1
            else:
                new_parts.append(dict(p))
        if not new_parts and dropped_here > 0:
            new_parts.append({"type": "text", "text": "[render omitted for image budget]"})
        nt = make_turn(t["role"], new_parts, mask=t["mask"])
        out_seg.append(nt)
    return out_seg, dropped


def _merge_parts(dst: list[dict[str, Any]], src: list[dict[str, Any]]) -> list[dict[str, Any]]:
    merged = [dict(p) for p in dst]
    for p in src:
        if p["type"] == "text":
            txt = str(p["text"]).strip()
            if not txt:
                continue
            if merged and merged[-1]["type"] == "text":
                merged[-1]["text"] += "\n\n" + txt
            else:
                merged.append({"type": "text", "text": txt})
        else:
            merged.append(dict(p))
    return merged


def _parts_to_content(parts: list[dict[str, Any]]) -> str | list[dict[str, Any]]:
    has_img = any(p.get("type") == "image_path" for p in parts)
    if not has_img:
        return "\n\n".join(str(p["text"]).strip() for p in parts if p.get("type") == "text" and str(p["text"]).strip())
    return parts


def _content_to_parts(content: str | list[dict[str, Any]]) -> list[dict[str, Any]]:
    if isinstance(content, str):
        return [{"type": "text", "text": content}] if content.strip() else []
    return [dict(p) for p in content]


def _normalize_multimodal_slice(turns: Sequence[dict[str, Any]]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for t in turns:
        role = str(t.get("role") or "")
        raw_parts = [dict(p) for p in (t.get("parts") or [])]
        if not raw_parts:
            continue

        if role == "assistant_tool_call":
            role = "assistant"
        elif role == "tool":
            role = "user"
            if raw_parts[0].get("type") == "text":
                raw_parts[0]["text"] = f"[tool_result]\n{raw_parts[0]['text']}"
            else:
                raw_parts.insert(0, {"type": "text", "text": "[tool_result]"})
        elif role not in ("system", "user", "assistant"):
            continue

        # System and assistant messages must always be text-only strings.
        if role in ("system", "assistant"):
            raw_parts = [p for p in raw_parts if p.get("type") == "text" and str(p.get("text") or "").strip()]
            if not raw_parts:
                continue

        # Collapse adjacent text parts cleanly.
        clean_parts = _merge_parts([], raw_parts)
        if not clean_parts:
            continue

        if out and out[-1]["role"] == role:
            combined_parts = _merge_parts(_content_to_parts(out[-1]["content"]), clean_parts)
            out[-1]["content"] = _parts_to_content(combined_parts)
        else:
            out.append({"role": role, "content": _parts_to_content(clean_parts)})
    return out


def normalize_multimodal_with_prefix(turns: Sequence[dict[str, Any]]) -> tuple[list[dict[str, Any]], int]:
    """Normalize multimodal turns into renderer-ready messages + masked_prefix_msg_count.

    Mirrors `tools/inkling_sft_train.py:normalize_with_prefix` while preserving
    multipart `[text | image_path]` content on `user` messages.
    """
    first_train = next((i for i, t in enumerate(turns) if t.get("mask")), None)
    if first_train is None:
        return [], 0
    pref_msgs = _normalize_multimodal_slice(turns[:first_train])
    body_msgs = _normalize_multimodal_slice(turns[first_train:])
    if not body_msgs:
        return [], 0
    while pref_msgs and pref_msgs[-1]["role"] == body_msgs[0]["role"] and pref_msgs[-1]["role"] != "system":
        pref_msgs.pop()
    out = pref_msgs + body_msgs
    last_asst = max((i for i, m in enumerate(out) if m["role"] == "assistant"), default=-1)
    if last_asst < len(pref_msgs):
        return [], 0
    return out[: last_asst + 1], len(pref_msgs)


def canonical_record_key(messages: Sequence[dict[str, Any]], masked_prefix_msg_count: int) -> str:
    payload = json.dumps(
        {"masked_prefix_msg_count": int(masked_prefix_msg_count), "messages": messages},
        sort_keys=True,
        ensure_ascii=False,
    ).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


# ---------------------------------------------------------------------------
# Source discovery (curated GOLD_ENTRIES + out/rollouts/ with inline images)
# ---------------------------------------------------------------------------


def _file_has_inline_images(path: Path) -> bool:
    try:
        data = path.read_bytes()
    except OSError:
        return False
    return (
        b"data:image/" in data
        or b'"base64"' in data
        or b'"inlineData"' in data
        or b'"input_image"' in data
    )


def _format_curated_quality_label(base_label: str, row_ql: Any) -> str:
    if isinstance(row_ql, str) and row_ql.strip():
        return row_ql.strip()
    if isinstance(row_ql, dict):
        tier = str(row_ql.get("final_tier") or "")
        verdict = str(row_ql.get("user_verdict") or "")
        parts = [p for p in (base_label, f"tier={tier}" if tier else "", f"verdict={verdict}" if verdict else "") if p]
        return " | ".join(parts)
    return base_label


def discover_visual_sources(
    repo_root: Path,
    *,
    include_tinker_rollouts: bool = True,
    include_local_rollouts: bool = True,
) -> list[dict[str, Any]]:
    """Discover curated gold/silver tinker rollouts + local out/rollouts traces with inline images."""
    sources: list[dict[str, Any]] = []
    seen_paths: set[Path] = set()

    # Load manifest metadata lookup so local out/rollouts inherit verified model/study/train_include.
    manifest_by_rel: dict[str, dict[str, Any]] = {}
    manifest_path = repo_root / "training" / "traces" / "manifest.jsonl"
    if manifest_path.is_file():
        for raw_line in manifest_path.read_text(encoding="utf-8", errors="replace").splitlines():
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            try:
                row = json.loads(raw_line)
            except json.JSONDecodeError:
                continue
            tr = row.get("transcript")
            if isinstance(tr, str) and tr:
                manifest_by_rel[tr] = row

    # 1. Curated gold/silver list from tools/index_tinker_rollouts.py
    #    (already excludes draft_lower_quality and failed stage1..5 regressions).
    if include_tinker_rollouts:
        tinker_root = repo_root / "out" / "tinker_rollouts"
        for rel, model, study_id, qlabel, curated in itr.GOLD_ENTRIES:
            fp = tinker_root / rel
            if not fp.is_file():
                continue
            canon = fp.resolve()
            if canon in seen_paths:
                continue
            seen_paths.add(canon)
            sources.append(
                {
                    "path": fp,
                    "source_file": f"out/tinker_rollouts/{rel}",
                    "source_kind": "tinker_rollouts",
                    "model": model,
                    "spec_id": "loft_tinker_rollouts",
                    "study_id": study_id,
                    "quality_label": qlabel,
                    "curated": bool(curated),
                    "prompt_file": None,
                }
            )

    # 2. Local out/rollouts/ traces containing real inline images.
    if include_local_rollouts:
        rollouts_root = repo_root / "out" / "rollouts"
        if rollouts_root.is_dir():
            for fp in sorted(rollouts_root.rglob("*.jsonl")):
                rel_str = fp.relative_to(repo_root).as_posix()
                low = rel_str.lower()
                if "draft_lower_quality" in low:
                    continue
                if not _file_has_inline_images(fp):
                    continue
                canon = fp.resolve()
                if canon in seen_paths:
                    continue
                mr = manifest_by_rel.get(rel_str) or {}
                if mr.get("train_include") is False:
                    continue

                tm_path = fp.parent / "trace_metadata.json"
                tm: dict[str, Any] = {}
                if tm_path.is_file():
                    try:
                        tm = json.loads(tm_path.read_text(encoding="utf-8", errors="replace"))
                    except (json.JSONDecodeError, OSError):
                        tm = {}

                model = mr.get("model") or tm.get("model")
                spec_id = str(mr.get("spec_id") or tm.get("spec_id") or fp.relative_to(rollouts_root).parts[0])
                study_id = str(
                    mr.get("study_id")
                    or tm.get("study_id")
                    or f"rollout_{fp.parent.parent.name}_{fp.parent.name}_{fp.stem}"
                )
                qlabel = str(
                    mr.get("quality_label")
                    or f"local Loft visual look-dev rollout ({spec_id}/{fp.parent.name})"
                )
                prompt_file = fp.parent / "prompt.md"
                seen_paths.add(canon)
                sources.append(
                    {
                        "path": fp,
                        "source_file": rel_str,
                        "source_kind": "local_rollouts",
                        "model": model,
                        "spec_id": spec_id,
                        "study_id": study_id,
                        "quality_label": qlabel,
                        "curated": False,
                        "prompt_file": prompt_file if prompt_file.is_file() else None,
                    }
                )

    return sources


# ---------------------------------------------------------------------------
# Merging text-only `loft.sft.segment.v2` (and `loft.sft.multimodal.v1`) files
# ---------------------------------------------------------------------------


def load_merged_text_segments(
    merge_paths: Sequence[Path],
    max_tokens: int,
) -> tuple[list[dict[str, Any]], dict[str, int]]:
    """Convert text-only `loft.sft.segment.v2` rows cleanly into `loft.sft.multimodal.v1`."""
    records: list[dict[str, Any]] = []
    stats = {"files": 0, "rows_read": 0, "rows_kept": 0, "rows_skipped": 0}

    for mp in merge_paths:
        if not mp.is_file():
            raise FileNotFoundError(f"Merged segments file not found: {mp}")
        stats["files"] += 1
        with mp.open("r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                stats["rows_read"] += 1
                row = json.loads(line)
                schema = row.get("schema_version")
                if schema == SCHEMA_VERSION and isinstance(row.get("messages"), list):
                    messages = row["messages"]
                    pref_count = int(row.get("masked_prefix_msg_count", 0))
                else:
                    raw_turns = row.get("turns") or []
                    lifted_turns: list[dict[str, Any]] = []
                    for t in raw_turns:
                        if not isinstance(t, dict):
                            continue
                        txt = sanitize_wire_tokens(str(t.get("content") or ""))
                        if not txt:
                            continue
                        lifted_turns.append(
                            make_turn(str(t.get("role") or ""), [{"type": "text", "text": txt}], mask=t.get("mask"))
                        )
                    messages, pref_count = normalize_multimodal_with_prefix(lifted_turns)

                if not messages:
                    stats["rows_skipped"] += 1
                    continue

                est, trainable = estimate_messages_tokens(messages, pref_count)
                if est > max_tokens or trainable <= 0:
                    stats["rows_skipped"] += 1
                    continue

                img_count = count_message_images(messages)
                key = canonical_record_key(messages, pref_count)
                rec: dict[str, Any] = {
                    "schema_version": SCHEMA_VERSION,
                    "key": key,
                    "source_file": str(row.get("source_file") or str(mp)),
                    "source_model": str(row.get("source_model") or "unknown"),
                    "source_spec_id": str(row.get("source_spec_id") or "merged_text"),
                    "source_study_id": str(row.get("source_study_id") or f"merged_{stats['rows_read']}"),
                    "quality_label": str(row.get("quality_label") or ""),
                    "model_label": row.get("model_label") or tts.model_label_for(row.get("source_model")),
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "image_count": img_count,
                    "masked_prefix_msg_count": pref_count,
                    "messages": messages,
                    "_source_kind": "merged_text",
                }
                records.append(rec)
                stats["rows_kept"] += 1

    return records, stats


# ---------------------------------------------------------------------------
# Cost estimator & end-to-end dataset builder
# ---------------------------------------------------------------------------


def estimate_inkling_2_small_cost(le64_tokens: int, gt64_tokens: int) -> dict[str, Any]:
    stage_a_usd = (le64_tokens * INKLING_SMALL_64K_USD_PER_1M) / 1_000_000.0
    stage_b_usd = (gt64_tokens * INKLING_SMALL_256K_USD_PER_1M) / 1_000_000.0
    two_stage_usd = stage_a_usd + stage_b_usd
    flat_256k_usd = ((le64_tokens + gt64_tokens) * INKLING_SMALL_256K_USD_PER_1M) / 1_000_000.0
    return {
        "model_stage_a": "thinkingmachines/Inkling-2-Small",
        "model_stage_b": "thinkingmachines/Inkling-2-Small:peft:262144",
        "stage_a_64k_rate_usd_per_1m": INKLING_SMALL_64K_USD_PER_1M,
        "stage_b_256k_rate_usd_per_1m": INKLING_SMALL_256K_USD_PER_1M,
        "stage_a_64k_usd": round(stage_a_usd, 4),
        "stage_b_256k_usd": round(stage_b_usd, 4),
        "two_stage_total_usd": round(two_stage_usd, 4),
        "flat_256k_total_usd": round(flat_256k_usd, 4),
        "two_stage_savings_usd": round(flat_256k_usd - two_stage_usd, 4),
    }


def build_multimodal_dataset(
    *,
    repo_root: Path,
    out_dir: Path,
    sources: Sequence[dict[str, Any]] | None = None,
    include_tinker_rollouts: bool = True,
    include_local_rollouts: bool = True,
    merge_text_segments: Sequence[Path] = (),
    max_tokens: int = CTX_256K,
    overlap_tokens: int = 8192,
    max_image_dim: int = 640,
    jpeg_quality: int = 85,
    max_images_per_segment: int = 24,
    min_tokens: int = 256,
    min_trainable_tokens: int = 64,
    min_trainable_ratio: float = 0.02,
    require_known_model: bool = True,
    shuffle: bool = True,
    seed: int = 3407,
) -> dict[str, Any]:
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    image_store = ImageStore(out_dir=out_dir, max_image_dim=max_image_dim, jpeg_quality=jpeg_quality)

    if sources is None:
        src_list = discover_visual_sources(
            repo_root,
            include_tinker_rollouts=include_tinker_rollouts,
            include_local_rollouts=include_local_rollouts,
        )
    else:
        src_list = list(sources)

    dropped: dict[str, Any] = {
        "small": 0,
        "low_signal": 0,
        "duplicate": 0,
        "no_trainable": 0,
        "over_cap": 0,
        "model_filter": {},
    }
    parse_totals = new_parse_stats()
    images_subsampled_out = 0
    seen_keys: set[str] = set()
    all_records: list[dict[str, Any]] = []
    sources_processed = 0
    conversations_processed = 0

    for src in src_list:
        src_path = Path(src["path"])
        resolved_model = tts.resolve_file_model(src_path, src.get("model"))
        excl = tts.excluded_model_reason(resolved_model, require_known=require_known_model)
        if excl is not None:
            k = f"{excl}:{resolved_model}"
            dropped["model_filter"][k] = dropped["model_filter"].get(k, 0) + 1
            continue

        stats = new_parse_stats()
        fmt, convs = parse_trace_multimodal(
            src_path, image_store, repo_root, stats, prompt_file=src.get("prompt_file")
        )
        for k, v in stats.items():
            parse_totals[k] = parse_totals.get(k, 0) + int(v)
        sources_processed += 1
        is_curated = bool(src.get("curated"))
        study_id = str(src.get("study_id") or src_path.stem)
        base_qlabel = str(src.get("quality_label") or "")

        for c_idx, (raw_system, turns, conv_meta) in enumerate(convs):
            conversations_processed += 1
            conv_model = conv_meta.get("source_model") or resolved_model
            conv_qlabel = _format_curated_quality_label(base_qlabel, conv_meta.get("quality_label"))
            system = tts.with_model_persona(raw_system, conv_model, conv_qlabel)

            segs = segment_multimodal(system, turns, max_tokens=max_tokens, overlap_tokens=overlap_tokens)
            if not segs:
                dropped["no_trainable"] += 1
                continue
            for s_idx, raw_seg in enumerate(segs):
                sub_seg, img_dropped = subsample_segment_images(raw_seg, max_images=max_images_per_segment)
                images_subsampled_out += img_dropped

                messages, pref_count = normalize_multimodal_with_prefix(sub_seg)
                if not messages:
                    dropped["no_trainable"] += 1
                    continue

                est, trainable = estimate_messages_tokens(messages, pref_count)
                if est > max_tokens:
                    dropped["over_cap"] += 1
                    continue

                eff_min_tok = 64 if is_curated else min_tokens
                eff_min_tr = 32 if is_curated else min_trainable_tokens
                if est < eff_min_tok:
                    dropped["small"] += 1
                    continue
                if trainable < eff_min_tr or (est > 0 and (trainable / est) < min_trainable_ratio):
                    dropped["low_signal"] += 1
                    continue

                key = canonical_record_key(messages, pref_count)
                if key in seen_keys:
                    dropped["duplicate"] += 1
                    continue
                seen_keys.add(key)

                row_suffix = f"#{conv_meta['row_id']}" if conv_meta.get("row_id") else (f"#c{c_idx}" if len(convs) > 1 else "")
                seg_study = f"{study_id}{row_suffix}"
                if len(segs) > 1:
                    seg_study = f"{seg_study}:s{s_idx}"

                all_records.append(
                    {
                        "schema_version": SCHEMA_VERSION,
                        "key": key,
                        "source_file": str(src.get("source_file") or src_path),
                        "source_model": str(conv_model),
                        "source_spec_id": str(src.get("spec_id") or fmt),
                        "source_study_id": seg_study,
                        "quality_label": conv_qlabel,
                        "model_label": tts.model_label_for(conv_model),
                        "est_tokens": est,
                        "trainable_est_tokens": trainable,
                        "image_count": count_message_images(messages),
                        "masked_prefix_msg_count": pref_count,
                        "messages": messages,
                        "_source_kind": str(src.get("source_kind") or "tinker_rollouts"),
                    }
                )

    # Merge any text-only loft.sft.segment.v2 files into the unified dataset.
    merged_records, merge_stats = load_merged_text_segments(merge_text_segments, max_tokens=max_tokens)
    merged_added = 0
    for rec in merged_records:
        if rec["key"] in seen_keys:
            dropped["duplicate"] += 1
            continue
        seen_keys.add(rec["key"])
        all_records.append(rec)
        merged_added += 1

    if shuffle:
        all_records.sort(key=lambda r: hashlib.sha256(f"{seed}:{r['key']}".encode("utf-8")).hexdigest())

    # Aggregate final statistics and write multimodal_segments.jsonl.
    by_source_kind: dict[str, dict[str, int]] = {}
    by_model: dict[str, dict[str, int]] = {}
    le64 = {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
    gt64 = {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
    total_est = 0
    total_trainable = 0
    total_images_kept = 0
    segments_with_images = 0
    max_est_seen = 0
    over_cap = 0

    seg_path = out_dir / "multimodal_segments.jsonl"
    with seg_path.open("w", encoding="utf-8") as fh:
        for rec in all_records:
            skind = rec.pop("_source_kind")
            est = int(rec["est_tokens"])
            tr = int(rec["trainable_est_tokens"])
            ic = int(rec["image_count"])
            has_img = 1 if ic > 0 else 0

            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

            total_est += est
            total_trainable += tr
            total_images_kept += ic
            segments_with_images += has_img
            max_est_seen = max(max_est_seen, est)
            if est > max_tokens:
                over_cap += 1

            tier = le64 if est <= CTX_64K else gt64
            tier["segments"] += 1
            tier["segments_with_images"] += has_img
            tier["images"] += ic
            tier["est_tokens"] += est
            tier["trainable_est_tokens"] += tr

            sagg = by_source_kind.setdefault(
                skind, {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
            )
            sagg["segments"] += 1
            sagg["segments_with_images"] += has_img
            sagg["images"] += ic
            sagg["est_tokens"] += est
            sagg["trainable_est_tokens"] += tr

            sm = str(rec["source_model"])
            magg = by_model.setdefault(
                sm, {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
            )
            magg["segments"] += 1
            magg["segments_with_images"] += has_img
            magg["images"] += ic
            magg["est_tokens"] += est
            magg["trainable_est_tokens"] += tr

    report: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "tokenizer": "H200kBaseChatTokenizer" if tts.get_real_tokenizer() is not None else "char_estimate",
        "sources_processed": sources_processed,
        "conversations_processed": conversations_processed,
        "segments": len(all_records),
        "multimodal_trace_segments": len(all_records) - merged_added,
        "merged_text_segments": merged_added,
        "segments_with_images": segments_with_images,
        "total_images_extracted": image_store.stats["images_extracted"],
        "total_images_kept": total_images_kept,
        "total_images_subsampled_out": images_subsampled_out,
        "unique_images_cached": image_store.stats["images_unique"],
        "image_dedup_hits": image_store.stats["images_dedup_hits"],
        "image_decode_errors": image_store.stats["images_decode_errors"],
        "image_missing_local": image_store.stats["images_missing_local"],
        "image_bytes_written": image_store.stats["image_bytes_written"],
        "config": {
            "max_tokens_cap": max_tokens,
            "overlap_tokens": overlap_tokens,
            "max_image_dim": max_image_dim,
            "jpeg_quality": jpeg_quality,
            "max_images_per_segment": max_images_per_segment,
            "shuffled": shuffle,
            "seed": seed,
        },
        "tokens": {
            "total_est_tokens": total_est,
            "trainable_est_tokens": total_trainable,
            "max_est_tokens": max_est_seen,
            "over_cap": over_cap,
            "le_64k": le64,
            "gt_64k": gt64,
        },
        "estimated_cost_inkling_2_small_usd": estimate_inkling_2_small_cost(
            le64["est_tokens"], gt64["est_tokens"]
        ),
        "merge_stats": merge_stats,
        "by_source_kind": by_source_kind,
        "by_model": by_model,
        "dropped": dropped,
        "parse_totals": parse_totals,
    }
    (out_dir / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


# ---------------------------------------------------------------------------
# Local TmlV0Renderer + datum_from_model_input_weights verification (zero API)
# ---------------------------------------------------------------------------


def hydrate_messages_for_renderer(
    messages: Sequence[dict[str, Any]],
    base_dir: Path,
) -> list[dict[str, Any]]:
    """Resolve `{"type": "image_path", "path": ...}` into `{"type": "image", "image": PIL.Image}`."""
    from PIL import Image

    hydrated: list[dict[str, Any]] = []
    for m in messages:
        role = m["role"]
        content = m["content"]
        if isinstance(content, str):
            hydrated.append({"role": role, "content": content})
        elif isinstance(content, list):
            parts: list[dict[str, Any]] = []
            for p in content:
                ptype = p.get("type")
                if ptype == "text":
                    parts.append({"type": "text", "text": str(p["text"])})
                elif ptype in ("image_path", "image"):
                    rel = p.get("path") or p.get("image_path")
                    if not rel:
                        raise ValueError(f"Image part missing path: {p}")
                    img_file = Path(rel) if Path(rel).is_absolute() else (base_dir / rel)
                    with Image.open(img_file) as im:
                        pil_img = im.convert("RGB")
                    parts.append({"type": "image", "image": pil_img})
                else:
                    raise ValueError(f"Unsupported content part type: {ptype}")
            hydrated.append({"role": role, "content": parts})
        else:
            raise ValueError(f"Unsupported message content type: {type(content)}")
    return hydrated


def verify_rendered_sample(
    out_dir: Path,
    *,
    sample_count: int = 20,
    max_length: int = CTX_256K,
    effort: float = 0.0,
) -> dict[str, Any]:
    """Verify a diverse multimodal + stdlib sample renders cleanly into Tinker Datums (zero API)."""
    from tinker_cookbook import model_info
    from tinker_cookbook.renderers import TrainOnWhat, get_renderer
    from tinker_cookbook.supervised.common import datum_from_model_input_weights
    from tinker_cookbook.tokenizer_utils import get_tokenizer

    seg_path = out_dir / "multimodal_segments.jsonl"
    rows = [json.loads(l) for l in seg_path.read_text(encoding="utf-8").splitlines() if l.strip()]
    if not rows:
        raise ValueError(f"No rows in {seg_path}")

    # Pick a representative stratified sample covering:
    # - highest-image-count segments (Codex & Claude, <=64K and >64K)
    # - longest segments (nearest 256K cap)
    # - masked-prefix continuation / corrective rows
    # - merged stdlib / harvest rows
    selected: list[dict[str, Any]] = []
    picked_keys: set[str] = set()

    def take(cands: Sequence[dict[str, Any]], limit: int) -> None:
        added = 0
        for r in cands:
            if len(selected) >= sample_count or added >= limit:
                break
            if r["key"] in picked_keys:
                continue
            picked_keys.add(r["key"])
            selected.append(r)
            added += 1

    img_rows = sorted([r for r in rows if r["image_count"] > 0], key=lambda r: (-r["image_count"], -r["est_tokens"]))
    long_rows = sorted([r for r in rows if r["est_tokens"] > CTX_64K], key=lambda r: -r["est_tokens"])
    claude_img = [r for r in img_rows if "opus" in r["source_model"].lower() or "fable" in r["source_model"].lower()]
    masked_rows = [
        r for r in rows
        if r["masked_prefix_msg_count"] > 0
        and any(m["role"] == "assistant" for m in r["messages"][: r["masked_prefix_msg_count"]])
    ]
    stdlib_rows = [r for r in rows if str(r.get("source_study_id", "")).startswith("stdlib_")]
    harvest_rows = [r for r in rows if str(r.get("source_study_id", "")).startswith("harvest_")]

    take(img_rows, max(4, sample_count // 4))
    take(claude_img, max(3, sample_count // 6))
    take(long_rows, max(3, sample_count // 6))
    take(masked_rows, max(3, sample_count // 6))
    take(stdlib_rows, max(3, sample_count // 6))
    take(harvest_rows, max(2, sample_count // 8))
    take(rows, sample_count)

    model = "thinkingmachines/Inkling-2-Small"
    renderer_name = model_info.get_recommended_renderer_name(model)
    renderer = get_renderer(renderer_name, get_tokenizer(model))
    think_id = None
    for i in range(200000, 200020):
        if renderer.tokenizer.decode([i]) == "<|content_thinking|>":
            think_id = i
            break

    checked = 0
    errors: list[dict[str, Any]] = []
    verified_details: list[dict[str, Any]] = []

    for rec in selected:
        try:
            hydrated = hydrate_messages_for_renderer(rec["messages"], out_dir)
            examples = renderer.build_supervised_examples(
                hydrated, train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES, effort=effort
            )
            if len(examples) != 1:
                raise RuntimeError(f"Expected 1 supervised example, got {len(examples)}")
            mi, weights = examples[0]
            if mi.length > max_length:
                raise RuntimeError(f"Rendered length {mi.length} > max_length {max_length}")

            img_chunks = [c for c in mi.chunks if type(c).__name__ == "ImageChunk"]
            if len(img_chunks) != int(rec["image_count"]):
                raise RuntimeError(
                    f"ImageChunk count {len(img_chunks)} != record image_count {rec['image_count']}"
                )

            if think_id is not None:
                for c in mi.chunks:
                    if hasattr(c, "tokens") and think_id in c.tokens:
                        raise RuntimeError("Thinking channel token leaked into EncodedTextChunk")

            pref_count = int(rec["masked_prefix_msg_count"])
            pref_msgs = hydrated[:pref_count]
            prefix_zeroed = 0
            if any(m["role"] == "assistant" for m in pref_msgs):
                pref_ex = renderer.build_supervised_examples(
                    pref_msgs, train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES, effort=effort
                )
                if len(pref_ex) != 1:
                    raise RuntimeError(f"Prefix examples={len(pref_ex)}")
                plen = pref_ex[0][0].length
                weights = weights.clone()
                prefix_zeroed = int(weights[:plen].sum().item())
                weights[:plen] = 0.0

            trained = float(weights[1:].sum().item())
            if trained <= 0:
                raise RuntimeError("Zero trained tokens after prefix masking")

            datum = datum_from_model_input_weights(mi, weights)
            if datum.model_input.length != mi.length - 1:
                raise RuntimeError(
                    f"Shifted datum length mismatch: {datum.model_input.length} != {mi.length - 1}"
                )

            verified_details.append(
                {
                    "source_study_id": rec["source_study_id"],
                    "source_model": rec["source_model"],
                    "image_count": rec["image_count"],
                    "est_tokens": rec["est_tokens"],
                    "actual_tokens": mi.length,
                    "trained_tokens": int(round(trained)),
                    "prefix_zeroed_tokens": prefix_zeroed,
                    "image_tokens_actual": sum(c.length for c in img_chunks),
                }
            )
            checked += 1
        except Exception as exc:
            errors.append(
                {
                    "source_study_id": rec.get("source_study_id"),
                    "key": rec.get("key"),
                    "error": f"{type(exc).__name__}: {exc}",
                }
            )

    return {
        "renderer": renderer_name,
        "effort": effort,
        "sample_requested": len(selected),
        "verified_ok": checked,
        "error_count": len(errors),
        "errors": errors,
        "details": verified_details,
    }


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def main(argv: Sequence[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT)
    ap.add_argument("--out-dir", type=Path, required=True)
    ap.add_argument("--max-tokens", type=int, default=CTX_256K)
    ap.add_argument("--overlap-tokens", type=int, default=8192)
    ap.add_argument("--max-image-dim", type=int, default=640)
    ap.add_argument("--jpeg-quality", type=int, default=85)
    ap.add_argument("--max-images-per-segment", type=int, default=24)
    ap.add_argument("--min-tokens", type=int, default=256)
    ap.add_argument("--min-trainable-tokens", type=int, default=64)
    ap.add_argument("--min-trainable-ratio", type=float, default=0.02)
    ap.add_argument("--allow-unknown-models", action="store_true")
    ap.add_argument("--no-tinker-rollouts", action="store_true")
    ap.add_argument("--no-local-rollouts", action="store_true")
    ap.add_argument(
        "--merge-text-segments",
        type=Path,
        action="append",
        default=[],
        help="Repeatable path to text-only loft.sft.segment.v2 JSONL to merge into unified output",
    )
    ap.add_argument("--no-shuffle", action="store_true")
    ap.add_argument("--seed", type=int, default=3407)
    ap.add_argument(
        "--verify-sample",
        type=int,
        default=0,
        help="After building, render N diverse rows through TmlV0Renderer + datum_from_model_input_weights",
    )
    args = ap.parse_args(argv)

    repo_root = args.repo_root.resolve()
    merge_paths = [p if p.is_absolute() else (repo_root / p) for p in args.merge_text_segments]
    out_dir = args.out_dir if args.out_dir.is_absolute() else (repo_root / args.out_dir)

    report = build_multimodal_dataset(
        repo_root=repo_root,
        out_dir=out_dir,
        include_tinker_rollouts=not args.no_tinker_rollouts,
        include_local_rollouts=not args.no_local_rollouts,
        merge_text_segments=merge_paths,
        max_tokens=args.max_tokens,
        overlap_tokens=args.overlap_tokens,
        max_image_dim=args.max_image_dim,
        jpeg_quality=args.jpeg_quality,
        max_images_per_segment=args.max_images_per_segment,
        min_tokens=args.min_tokens,
        min_trainable_tokens=args.min_trainable_tokens,
        min_trainable_ratio=args.min_trainable_ratio,
        require_known_model=not args.allow_unknown_models,
        shuffle=not args.no_shuffle,
        seed=args.seed,
    )

    if args.verify_sample > 0:
        verification = verify_rendered_sample(out_dir, sample_count=args.verify_sample, max_length=args.max_tokens)
        report["renderer_verification"] = verification
        (out_dir / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(json.dumps(report, indent=2, ensure_ascii=False))
        return 0 if verification["error_count"] == 0 else 1

    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
