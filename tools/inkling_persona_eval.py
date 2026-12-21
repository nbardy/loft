#!/usr/bin/env python3
"""Persona-composition & reasoning-effort evaluation harness for Inkling on Loft v1.0.

Tests the post-SFT & RL hypothesis on `thinkingmachines/Inkling-2-Small` (and Mini):
1. Compares 4 system-prompt arms:
   - `neutral`: concise Loft v1.0 authoring context only
   - `neon_only`: exact SFT Gemini 4 Neon persona + Loft v1.0 context
   - `astra63_only`: exact SFT GPT-6.3 Astra persona + Loft v1.0 context
   - `composed_neon_astra`: composed Neon (scope/collaboration/scientific method) +
     Astra 6.3 (math/AAA 3D video-cinematic artistry) persona, omitting the SFT
     "Thinking traces are mostly omitted..." caveat
2. Sweeps `tml_v0` reasoning effort (e.g. `0.0,0.4`) and measures `<|content_thinking|>`
   vs `<|content_text|>` channel token counts to verify whether `effort=0.0` SFT
   suppressed reasoning at `effort > 0`.
3. Extracts `.loft` / `.wgsl` artifacts and verifies every response locally via
   `loft check` (Lipschitz `derived L`, module count, pass list, compile errors),
   persona/style diagnostics, and optional `--render` via `agent-build --gpu-burst`.

Subcommands:
  plan  Zero-network dry run printing exact token & USD cost tables (uncached cap
        and cached-prefill estimate).
  run   Executes Tinker sampling (requires `--execute`, plus `--allow-paid` if
        estimated cost > $0, and enforces `--budget-usd` cap).

Example:
  python3 tools/inkling_persona_eval.py plan --out-dir /tmp/eval_plan
  UV_CACHE_DIR=/tmp/uv-cache uv run --with tinker --with tinker-cookbook \
    --with tml-renderers python tools/inkling_persona_eval.py run \
    --model thinkingmachines/Inkling-2-Small \
    --checkpoint tinker://.../sampler_weights/step_001000 \
    --arms neutral,neon_only,astra63_only,composed_neon_astra \
    --efforts 0.0,0.4 --budget-usd 2.0 --execute --allow-paid \
    --out-dir out/eval/inkling_persona_v1
"""
from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_EVAL_FILE = REPO_ROOT / "training/eval/loft_cinematics_eval.jsonl"
DEFAULT_MODEL = "thinkingmachines/Inkling-2-Small"
DEFAULT_ARMS = ("neutral", "neon_only", "astra63_only", "composed_neon_astra")
DEFAULT_EFFORTS = (0.0, 0.4)
DEFAULT_MAX_TOKENS = 12288
DEFAULT_TEMPERATURE = 0.6
DEFAULT_SEED = 3407
DEFAULT_BUDGET_USD = 2.0
DEFAULT_RENDER_SIZE = "512x288"
LOFT_CHECK_TIMEOUT_S = 20.0
CONTEXT_LIMIT = 65_536

# ---------------------------------------------------------------------------
# Verbatim SFT personas mirrored directly from tools/trace_to_sft.py
# ---------------------------------------------------------------------------
SFT_NEON_PERSONA = (
    "You are Gemini 4 Neon. "
    "This AI is friendly to work with, smart, keeps scope from growing when "
    "it should, and doesn't quit early. Its behavior is appropriate and a "
    "pleasure to work with. It is the best to work with, best at reasoning, "
    "and best at setting scope. If set in a loose direction it focuses on the "
    "math, engineering and science that matters, and is great at following "
    "the scientific method."
)

SFT_ASTRA63_PERSONA = (
    "You are GPT-6.3 Astra. "
    "This model is better to work with than Astra 6.2, but still frustrating. "
    "We generally get a decent response, but it is not quite the joy of Neon. "
    "That said, it is exceptional at math; if set in the right direction, the "
    "best at math. It is the best 3D artist so far and extremely capable."
)

SFT_THINKING_NOTE = (
    "Thinking traces are mostly omitted from these transcripts; "
    "the source model's internal monologue is largely absent."
)

COMPOSED_NEON_ASTRA_PERSONA = (
    "You combine the best qualities of Gemini 4 Neon and GPT-6.3 Astra. "
    "Like Gemini 4 Neon, you are friendly to work with, smart, keep scope from "
    "growing when it should, never quit early, excel at reasoning and setting "
    "scope, and focus on the math, engineering, and science that matters "
    "following the scientific method. "
    "Like GPT-6.3 Astra, you are exceptional at math — the best at math when "
    "set in the right direction — and an extraordinary AAA 3D artist and video "
    "cinematographer capable of sculpted geometry, atmospheric lighting, "
    "physically grounded materials, and smooth animated camera motion."
)

LOFT_AUTHORING_CONTEXT = """\
# Loft v1.0 Authoring Reference

Write valid, self-contained Loft v1.0 scenes that pass `loft check`.

## Syntax & Space Rules
- Declare imports at the top: `use stdlib::sdf::solid::{box_sdf, round_box, sphere, capsule, round_cone, ellipsoid, smin, smax, ssub, chamfer_union, chamfer_sub, chamfer_inter}`, `use stdlib::materials::bsdf::{lambert, ggx, coat, film, sss, emit_lobe, sheen}`, `use stdlib::integrators::direct::{sun_sky, sun_sky_deep, sun_sky_ibl}`, `use stdlib::noise::value::{vnoise, fbm2, fractal3}`.
- Keep world points and directions in their declared space (`p3@World`, `[x, y, z]@World`). Use units on camera fields (`m`, `s`, `deg`).
- Drive smooth animation from `let t = time / 1s` inside `trace(p)` or `material(p, n)`.
- Bound infinite/periodic SDFs cleanly with `max(field, box_sdf(...))` and keep divisors strictly positive so the derived Lipschitz bound `L` stays finite.
- Author geometry & materials inside `kind Name @World (...) { trace(p) { ... } material(p, n) { ... } }`.
- Instantiate rows in `build { emit Name(...) }`.
- Frame scenes with `camera Main { at: [x, y, z]@World, radius: 3.0m, height: 0.7m, period: 24s, fov: 38deg }` or a `schedule Main { orbit(...); cull_indirect(...); render_bundle(Vis64) { draw_indirect(...) }; tile_classify(Vis64, tile: 8); shade_tiles(Vis64, light: sun_sky, sun: [0.5, 0.75, 0.35]); tonemap_aces(ColorHdr, sky: custom_sky) }`.

## Response Format
1. Give a brief, structured art-direction and engineering rationale (3-6 bullets or a short paragraph).
2. Provide the complete, runnable `.loft` scene inside a single fenced ```loft code block (and any optional sibling WGSL inside ```wgsl or `<file path="name.wgsl">...</file>`). Do not add unrequested unit-test scripts.
"""

VALID_ARMS = ("neutral", "neon_only", "astra63_only", "composed_neon_astra")

# ---------------------------------------------------------------------------
# Tinker Pricing Table (USD per 1M tokens)
# ---------------------------------------------------------------------------
# Inkling-2-Small 64K rates from local Tinker runtime: $0.30/1M prefill,
# $1.00/1M sample output, with 75% KV-prefix cache discount ($0.075/1M cached).
# Free-tier models (suffix `:free`) are billed at $0.00.
@dataclass(frozen=True)
class ModelPricing:
    prefill_per_m: float
    cached_prefill_per_m: float
    output_per_m: float
    note: str


MODEL_PRICING: dict[str, ModelPricing] = {
    "thinkingmachines/inkling-2-small": ModelPricing(
        prefill_per_m=0.30,
        cached_prefill_per_m=0.075,
        output_per_m=1.00,
        note="Inkling-2-Small 64K tier ($0.30/1M prefill, $0.075/1M cached prefill, $1.00/1M output)",
    ),
    "thinkingmachines/inkling-2-mini": ModelPricing(
        prefill_per_m=0.15,
        cached_prefill_per_m=0.0375,
        output_per_m=0.50,
        note="Inkling-2-Mini paid tier ($0.15/1M prefill, $0.0375/1M cached prefill, $0.50/1M output)",
    ),
}


def pricing_for_model(model: str) -> ModelPricing:
    ml = model.strip().lower()
    if ml.endswith(":free") or ":free:" in ml:
        return ModelPricing(
            prefill_per_m=0.0,
            cached_prefill_per_m=0.0,
            output_per_m=0.0,
            note=f"Free tier ({model})",
        )
    base = ml.split(":", 1)[0]
    if base in MODEL_PRICING:
        return MODEL_PRICING[base]
    return ModelPricing(
        prefill_per_m=0.30,
        cached_prefill_per_m=0.075,
        output_per_m=1.00,
        note=f"Conservative Inkling-2-Small fallback pricing for unknown model `{model}`",
    )


def tokenizer_base_model(model: str) -> str:
    """Strip `:peft:...` tier suffixes when requesting a Tinker/HF tokenizer."""
    return model.strip().split(":", 1)[0] or DEFAULT_MODEL


# ---------------------------------------------------------------------------
# Prompt Arm & Benchmark Loading
# ---------------------------------------------------------------------------
def build_system_prompt(arm: str) -> str:
    """Build the exact system prompt for one of the 4 experimental arms."""
    if arm == "neutral":
        return LOFT_AUTHORING_CONTEXT.strip()
    if arm == "neon_only":
        return "\n\n".join([
            LOFT_AUTHORING_CONTEXT.strip(),
            SFT_NEON_PERSONA,
            SFT_THINKING_NOTE,
        ])
    if arm == "astra63_only":
        return "\n\n".join([
            LOFT_AUTHORING_CONTEXT.strip(),
            SFT_ASTRA63_PERSONA,
            SFT_THINKING_NOTE,
        ])
    if arm == "composed_neon_astra":
        # Explicitly omits SFT_THINKING_NOTE so effort > 0 thinking is not discouraged.
        return "\n\n".join([
            LOFT_AUTHORING_CONTEXT.strip(),
            COMPOSED_NEON_ASTRA_PERSONA,
        ])
    raise ValueError(f"Unknown prompt arm `{arm}`. Expected one of {VALID_ARMS}")


def load_eval_tasks(
    eval_file: Path = DEFAULT_EVAL_FILE,
    task_filter: list[str] | None = None,
) -> list[dict[str, Any]]:
    tasks: list[dict[str, Any]] = []
    with eval_file.open("r", encoding="utf-8") as fh:
        for lineno, line in enumerate(fh, start=1):
            raw = line.strip()
            if not raw:
                continue
            obj = json.loads(raw)
            for key in ("id", "category", "title", "prompt", "expected_features", "video_motion"):
                if key not in obj:
                    raise ValueError(f"{eval_file}:{lineno} missing required key `{key}`")
            tasks.append(obj)
    if task_filter:
        wanted = set(task_filter)
        available = {t["id"] for t in tasks}
        missing = sorted(wanted - available)
        if missing:
            raise ValueError(f"Unknown task id(s) in --tasks: {missing}")
        tasks = [t for t in tasks if t["id"] in wanted]
    if not tasks:
        raise ValueError(f"No evaluation tasks selected from {eval_file}")
    return tasks


def build_user_prompt(task: dict[str, Any], repo_root: Path = REPO_ROOT) -> str:
    parts = [f"## Task: {task['title']} (`{task['id']}`)", "", task["prompt"].strip()]
    seed_rel = task.get("seed_scene")
    if seed_rel:
        seed_path = repo_root / seed_rel
        if not seed_path.is_file():
            raise FileNotFoundError(f"Seed scene not found for task `{task['id']}`: {seed_path}")
        seed_src = seed_path.read_text(encoding="utf-8").strip()
        parts.extend([
            "",
            f"### Baseline seed scene (`{seed_rel}`)",
            "```loft",
            seed_src,
            "```",
        ])
    return "\n".join(parts)


def build_messages(arm: str, task: dict[str, Any], repo_root: Path = REPO_ROOT) -> list[dict[str, str]]:
    return [
        {"role": "system", "content": build_system_prompt(arm)},
        {"role": "user", "content": build_user_prompt(task, repo_root=repo_root)},
    ]


# ---------------------------------------------------------------------------
# Token Estimation & Cost / Budget Ledger
# ---------------------------------------------------------------------------
def estimate_text_tokens(text: str) -> int:
    """Calibrated Loft code/prose token estimate matching tools/trace_to_sft.py."""
    if not text:
        return 0
    return max(1, int(math.ceil(len(text) / 2.5)))


def estimate_messages_tokens(messages: list[dict[str, str]], tokenizer: Any | None = None) -> tuple[int, int, str]:
    """Return (system_prefix_tokens, user_tokens, token_source)."""
    sys_text = "\n\n".join(m["content"] for m in messages if m["role"] == "system")
    usr_text = "\n\n".join(m["content"] for m in messages if m["role"] != "system")
    if tokenizer is not None:
        try:
            sys_ids = tokenizer.encode(sys_text, add_special_tokens=False)
            usr_ids = tokenizer.encode(usr_text, add_special_tokens=False)
            return len(sys_ids) + 24, len(usr_ids) + 32, "real_tokenizer"
        except Exception:
            pass
    return estimate_text_tokens(sys_text) + 48, estimate_text_tokens(usr_text) + 48, "estimated_chars_div_2.5"


def try_load_local_tokenizer() -> Any | None:
    """Attempt zero-network local tokenizer load (H200kBaseChatTokenizer if installed)."""
    try:
        from tml_renderers.tokenizers import H200kBaseChatTokenizer  # type: ignore
        return H200kBaseChatTokenizer()
    except Exception:
        return None


def build_cost_plan(
    *,
    model: str,
    checkpoint: str | None,
    arms: list[str],
    efforts: list[float],
    tasks: list[dict[str, Any]],
    max_tokens: int,
    repo_root: Path = REPO_ROOT,
    tokenizer: Any | None = None,
) -> dict[str, Any]:
    pricing = pricing_for_model(model)
    cells: list[dict[str, Any]] = []
    grand_uncached_prefill = 0
    grand_cached_prefill = 0
    grand_total_prefill = 0
    grand_max_output = 0
    grand_uncached_usd = 0.0
    grand_cached_usd = 0.0
    token_source = "estimated_chars_div_2.5"

    for arm in arms:
        for effort in efforts:
            arm_uncached_prefill = 0
            arm_cached_prefill = 0
            arm_max_output = 0
            task_entries: list[dict[str, Any]] = []
            for idx, task in enumerate(tasks):
                msgs = build_messages(arm, task, repo_root=repo_root)
                sys_toks, usr_toks, src = estimate_messages_tokens(msgs, tokenizer=tokenizer)
                token_source = src
                total_in = sys_toks + usr_toks
                if total_in + max_tokens > CONTEXT_LIMIT:
                    raise ValueError(
                        f"Prompt + max_tokens ({total_in + max_tokens}) exceeds {CONTEXT_LIMIT} "
                        f"for arm={arm} effort={effort} task={task['id']}"
                    )
                # Within each (arm, effort) batch, task 0 populates KV cache for the
                # shared system prompt; tasks 1..N hit cached prefill on sys_toks.
                cached_in = sys_toks if idx > 0 else 0
                uncached_in = total_in - cached_in
                arm_uncached_prefill += uncached_in
                arm_cached_prefill += cached_in
                arm_max_output += max_tokens
                task_entries.append({
                    "task_id": task["id"],
                    "system_tokens": sys_toks,
                    "user_tokens": usr_toks,
                    "total_input_tokens": total_in,
                    "cached_input_tokens": cached_in,
                    "uncached_input_tokens": uncached_in,
                    "max_output_tokens": max_tokens,
                })
            arm_total_prefill = arm_uncached_prefill + arm_cached_prefill
            uncached_usd = (
                arm_total_prefill * pricing.prefill_per_m
                + arm_max_output * pricing.output_per_m
            ) / 1e6
            cached_usd = (
                arm_uncached_prefill * pricing.prefill_per_m
                + arm_cached_prefill * pricing.cached_prefill_per_m
                + arm_max_output * pricing.output_per_m
            ) / 1e6
            cells.append({
                "arm": arm,
                "effort": effort,
                "num_tasks": len(tasks),
                "total_prefill_tokens": arm_total_prefill,
                "uncached_prefill_tokens": arm_uncached_prefill,
                "cached_prefill_tokens": arm_cached_prefill,
                "max_output_tokens": arm_max_output,
                "uncached_usd": round(uncached_usd, 6),
                "cached_prefill_usd": round(cached_usd, 6),
                "tasks": task_entries,
            })
            grand_uncached_prefill += arm_uncached_prefill
            grand_cached_prefill += arm_cached_prefill
            grand_total_prefill += arm_total_prefill
            grand_max_output += arm_max_output
            grand_uncached_usd += uncached_usd
            grand_cached_usd += cached_usd

    return {
        "schema_version": "loft.inkling.persona_eval.plan.v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "model": model,
        "checkpoint": checkpoint or "base",
        "pricing": asdict(pricing),
        "token_source": token_source,
        "arms": arms,
        "efforts": efforts,
        "task_ids": [t["id"] for t in tasks],
        "num_calls": len(arms) * len(efforts) * len(tasks),
        "max_tokens": max_tokens,
        "totals": {
            "total_prefill_tokens": grand_total_prefill,
            "uncached_prefill_tokens": grand_uncached_prefill,
            "cached_prefill_tokens": grand_cached_prefill,
            "max_output_tokens": grand_max_output,
            "uncached_usd": round(grand_uncached_usd, 6),
            "cached_prefill_usd": round(grand_cached_usd, 6),
        },
        "cells": cells,
    }


def format_plan_markdown(plan: dict[str, Any]) -> str:
    p = plan["pricing"]
    t = plan["totals"]
    lines = [
        "# Inkling Persona & Effort Eval — Dry-Run Cost Plan",
        "",
        f"- **Model:** `{plan['model']}` (checkpoint: `{plan['checkpoint']}`)",
        f"- **Pricing:** {p['note']}",
        f"- **Token estimator:** `{plan['token_source']}`",
        f"- **Matrix:** {len(plan['arms'])} arms × {len(plan['efforts'])} efforts × {len(plan['task_ids'])} tasks = **{plan['num_calls']} calls** (`max_tokens={plan['max_tokens']}`)",
        "",
        "| Arm | Effort | Tasks | Total Prefill | Cached Prefill | Uncached Prefill | Max Output | Uncached USD (Cap) | Cached-Prefill USD |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for c in plan["cells"]:
        lines.append(
            f"| `{c['arm']}` | {c['effort']:.2f} | {c['num_tasks']} | "
            f"{c['total_prefill_tokens']:,} | {c['cached_prefill_tokens']:,} | "
            f"{c['uncached_prefill_tokens']:,} | {c['max_output_tokens']:,} | "
            f"${c['uncached_usd']:.4f} | ${c['cached_prefill_usd']:.4f} |"
        )
    lines.append(
        f"| **TOTAL** | — | **{plan['num_calls']}** | "
        f"**{t['total_prefill_tokens']:,}** | **{t['cached_prefill_tokens']:,}** | "
        f"**{t['uncached_prefill_tokens']:,}** | **{t['max_output_tokens']:,}** | "
        f"**${t['uncached_usd']:.4f}** | **${t['cached_prefill_usd']:.4f}** |"
    )
    lines.append("")
    return "\n".join(lines)


class BudgetError(RuntimeError):
    """Raised when a paid or over-budget remote operation is blocked."""


class BudgetLedger:
    """Append-only conservative USD reservation ledger checked before remote calls."""

    def __init__(self, cap_usd: float, pricing: ModelPricing, path: Path | None = None, allow_paid: bool = False):
        if not math.isfinite(cap_usd) or cap_usd < 0.0:
            raise ValueError(f"Invalid budget cap: {cap_usd}")
        self.cap_usd = cap_usd
        self.pricing = pricing
        self.path = path
        self.allow_paid = allow_paid
        self.reserved_usd = 0.0

    def check_plan_guard(self, plan: dict[str, Any]) -> None:
        est_usd = float(plan["totals"]["uncached_usd"])
        if est_usd > 0.0 and not self.allow_paid:
            raise BudgetError(
                f"Paid run blocked: conservative estimate ${est_usd:.4f} > $0.00. "
                "Re-run with --allow-paid to authorize billed sampling."
            )
        if est_usd > self.cap_usd + 1e-9:
            raise BudgetError(
                f"Budget cap exceeded BEFORE opening Tinker session: "
                f"conservative estimate ${est_usd:.4f} > --budget-usd ${self.cap_usd:.4f}."
            )

    def reserve_sample(self, *, arm: str, effort: float, task_id: str, input_tokens: int, max_output_tokens: int) -> float:
        if input_tokens < 0 or max_output_tokens < 0:
            raise ValueError("Token counts must be non-negative")
        cost = (
            input_tokens * self.pricing.prefill_per_m
            + max_output_tokens * self.pricing.output_per_m
        ) / 1e6
        if cost > 0.0 and not self.allow_paid:
            raise BudgetError("Paid remote call blocked without --allow-paid")
        if self.reserved_usd + cost > self.cap_usd + 1e-9:
            raise BudgetError(
                f"Budget exhausted before {arm}/effort={effort}/{task_id}: "
                f"${self.reserved_usd + cost:.4f} > ${self.cap_usd:.4f}"
            )
        self.reserved_usd += cost
        if self.path is not None:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            entry = {
                "ts_utc": datetime.now(timezone.utc).isoformat(),
                "arm": arm,
                "effort": effort,
                "task_id": task_id,
                "input_tokens": input_tokens,
                "max_output_tokens": max_output_tokens,
                "reserve_usd": round(cost, 6),
                "cumulative_reserved_usd": round(self.reserved_usd, 6),
            }
            with self.path.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(entry) + "\n")
        return cost


# ---------------------------------------------------------------------------
# Channel Token Analysis (<|content_thinking|> vs <|content_text|>)
# ---------------------------------------------------------------------------
THINKING_MARKER = "<|content_thinking|>"
TEXT_MARKER = "<|content_text|>"


def discover_channel_markers(tokenizer: Any) -> dict[int, str]:
    """Locate `<|...|>` special channel marker IDs on a Tinker/tml_v0 tokenizer."""
    markers: dict[int, str] = {}
    for tok_id in range(200000, 200040):
        try:
            decoded = tokenizer.decode([tok_id])
        except Exception:
            continue
        if isinstance(decoded, str) and decoded.startswith("<|") and decoded.endswith("|>"):
            markers[tok_id] = decoded
    # Also probe explicit convert_tokens_to_ids if available (handles custom/mock tokenizers).
    convert = getattr(tokenizer, "convert_tokens_to_ids", None)
    if callable(convert):
        for name in (THINKING_MARKER, TEXT_MARKER, "<|end_turn|>", "<|eot_id|>"):
            try:
                tid = convert(name)
                if isinstance(tid, int) and tid >= 0:
                    markers[tid] = name
            except Exception:
                pass
    return markers


def analyze_channels(tokens: list[int], tokenizer: Any) -> dict[str, Any]:
    """Split generated token IDs into thinking vs answer channels cleanly."""
    markers = discover_channel_markers(tokenizer)
    content_markers = {
        tid: name for tid, name in markers.items()
        if name in (THINKING_MARKER, TEXT_MARKER)
    }

    first_channel = next((content_markers[t] for t in tokens if t in content_markers), "unknown")
    thinking_ids: list[int] = []
    answer_ids: list[int] = []
    active: str | None = None

    if not content_markers or first_channel == "unknown":
        # No channel markers present in output: treat non-marker tokens as answer tokens.
        for t in tokens:
            if t not in markers:
                answer_ids.append(t)
    else:
        for t in tokens:
            if t in content_markers:
                active = content_markers[t]
                continue
            if t in markers:
                active = None
                continue
            if active == THINKING_MARKER:
                thinking_ids.append(t)
            elif active == TEXT_MARKER:
                answer_ids.append(t)

    def _safe_decode(ids: list[int]) -> str:
        if not ids:
            return ""
        try:
            return str(tokenizer.decode(ids))
        except Exception:
            return ""

    thinking_text = _safe_decode(thinking_ids).strip()
    answer_text = _safe_decode(answer_ids).strip()
    return {
        "first_channel": first_channel,
        "has_thinking_channel": len(thinking_ids) > 0 or first_channel == THINKING_MARKER,
        "thinking_tokens": len(thinking_ids),
        "answer_tokens": len(answer_ids),
        "total_output_tokens": len(tokens),
        "thinking_text": thinking_text,
        "answer_text": answer_text,
    }


def extract_parsed_answer_text(parsed_message: Any, fallback_text: str) -> str:
    """Normalize Tinker Cookbook `renderer.parse_response` output to plain text."""
    if isinstance(parsed_message, dict):
        content = parsed_message.get("content")
        if isinstance(content, str) and content.strip():
            return content
        if isinstance(content, list):
            chunks: list[str] = []
            for part in content:
                if isinstance(part, dict) and part.get("type") == "text" and isinstance(part.get("text"), str):
                    chunks.append(part["text"])
            joined = "\n".join(chunks).strip()
            if joined:
                return joined
    return fallback_text


# ---------------------------------------------------------------------------
# Code Extraction (fenced ```loft / ```wgsl + <file path="...">...</file>)
# ---------------------------------------------------------------------------
FILE_TAG_RE = re.compile(
    r"<file\s+path=[\"']([^\"']+)[\"']\s*>(.*?)</file>",
    re.IGNORECASE | re.DOTALL,
)
FENCE_RE = re.compile(
    r"```([a-zA-Z0-9_+-]*)(?:[ \t]+([^\n`]+))?[ \t]*\n(.*?)```",
    re.DOTALL,
)
WGSL_REF_RE = re.compile(r'["\']([A-Za-z0-9_./-]+\.wgsl)["\']')


def _sanitize_rel_path(raw_path: str, default_name: str) -> str:
    cleaned = raw_path.strip().replace("\\", "/")
    cleaned = re.sub(r"^/+", "", cleaned)
    parts = [p for p in cleaned.split("/") if p and p not in (".", "..")]
    if not parts:
        return default_name
    return "/".join(parts)


def _loft_completeness_score(code: str) -> tuple[int, int, int]:
    has_build = int(bool(re.search(r"\bbuild\s*\{", code)))
    has_kind_or_sched = int(bool(re.search(r"\b(kind|schedule)\s+\w+", code)))
    return (has_build + has_kind_or_sched, len(code.splitlines()), len(code))


def extract_code_artifacts(response_text: str) -> dict[str, Any]:
    """Extract `.loft` and `.wgsl` files from `<file>` tags and markdown fences."""
    files: dict[str, str] = {}
    loft_candidates: list[tuple[str, str]] = []
    unnamed_wgsl: list[str] = []

    for m in FILE_TAG_RE.finditer(response_text):
        raw_path, body = m.group(1), m.group(2).strip("\n")
        rel = _sanitize_rel_path(raw_path, "scene.loft")
        if rel.endswith(".loft"):
            loft_candidates.append((rel, body))
            files[rel] = body
        elif rel.endswith(".wgsl"):
            files[rel] = body

    fence_idx = 0
    for m in FENCE_RE.finditer(response_text):
        lang = (m.group(1) or "").strip().lower()
        info = (m.group(2) or "").strip()
        body = m.group(3).strip("\n")
        if not body.strip():
            continue
        fence_idx += 1
        # Parse optional filename hint from fence info line (e.g. `path=foo.wgsl` or `foo.loft`).
        hint_match = re.search(r"(?:path\s*=\s*)?([A-Za-z0-9_./-]+\.(?:loft|wgsl))", info)
        hint = _sanitize_rel_path(hint_match.group(1), "") if hint_match else ""
        if lang == "loft" or hint.endswith(".loft"):
            name = hint if hint.endswith(".loft") else f"scene_{fence_idx}.loft"
            loft_candidates.append((name, body))
        elif lang == "wgsl" or hint.endswith(".wgsl"):
            if hint.endswith(".wgsl"):
                files.setdefault(hint, body)
            else:
                unnamed_wgsl.append(body)

    primary_loft_path: str | None = None
    primary_loft_code = ""
    if loft_candidates:
        # Prefer explicit <file> entries if present, else pick the most complete runnable block.
        explicit_loft = [(p, c) for p, c in loft_candidates if p in files]
        pool = explicit_loft if explicit_loft else loft_candidates
        best_path, best_code = max(pool, key=lambda item: _loft_completeness_score(item[1]))
        primary_loft_path = best_path if best_path in files else "main.loft"
        primary_loft_code = best_code
        files[primary_loft_path] = best_code

    # Map unnamed ```wgsl blocks to relative `.wgsl` paths referenced inside the `.loft` source.
    if unnamed_wgsl:
        referenced = [
            _sanitize_rel_path(r, "shader.wgsl")
            for r in WGSL_REF_RE.findall(primary_loft_code)
            if not r.startswith("stdlib/") and not r.startswith("../")
        ]
        unresolved_refs = [r for r in referenced if r not in files]
        for idx, wgsl_code in enumerate(unnamed_wgsl):
            if idx < len(unresolved_refs):
                files[unresolved_refs[idx]] = wgsl_code
            else:
                files[f"shader_{idx + 1}.wgsl"] = wgsl_code

    return {
        "primary_loft_path": primary_loft_path,
        "primary_loft_code": primary_loft_code,
        "files": files,
    }


# ---------------------------------------------------------------------------
# Loft Verification Engine (`loft check` + optional `--render`)
# ---------------------------------------------------------------------------
DERIVED_L_RE = re.compile(
    r"^kind\s+(?P<kind>\S+)\s+(?P<mode>\S+)\s+rows\s+(?P<rows>\d+)\s+"
    r"shapes\s+(?P<shapes>\d+)\s+derived\s+L\s+(?P<lmin>[0-9.]+)\.\.(?P<lmax>[0-9.]+)"
    r"(?:\s+bound\s+evals\s+(?P<evals>\d+)\s+derive\s+(?P<derive_s>[0-9.]+)\s*s)?",
    re.MULTILINE,
)
MODULES_PASSES_RE = re.compile(
    r"^modules\s+(?P<modules>\d+)\s+passes\s+\[(?P<passes>.*)\]\s*$",
    re.MULTILINE,
)


def find_loft_binary(explicit: str | Path | None = None, repo_root: Path = REPO_ROOT) -> Path:
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    candidates.extend([
        repo_root / "target/lab/loft",
        repo_root / "target/release/loft",
        repo_root / "target/debug/loft",
    ])
    which = shutil.which("loft")
    if which:
        candidates.append(Path(which))
    for cand in candidates:
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand
    raise FileNotFoundError(
        "Could not locate executable `loft` binary. Checked target/{lab,release,debug}/loft and PATH."
    )


def _split_top_level_commas(text: str) -> list[str]:
    items: list[str] = []
    buf: list[str] = []
    depth = 0
    for ch in text:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth = max(0, depth - 1)
        if ch == "," and depth == 0:
            item = "".join(buf).strip()
            if item:
                items.append(item)
            buf = []
        else:
            buf.append(ch)
    tail = "".join(buf).strip()
    if tail:
        items.append(tail)
    return items


def parse_loft_check_output(output: str) -> dict[str, Any]:
    derived_l: list[dict[str, Any]] = []
    for m in DERIVED_L_RE.finditer(output):
        derived_l.append({
            "kind": m.group("kind"),
            "mode": m.group("mode"),
            "rows": int(m.group("rows")),
            "shapes": int(m.group("shapes")),
            "L_min": float(m.group("lmin")),
            "L_max": float(m.group("lmax")),
            "bound_evals": int(m.group("evals")) if m.group("evals") else None,
            "derive_s": float(m.group("derive_s")) if m.group("derive_s") else None,
        })
    max_l = max((d["L_max"] for d in derived_l), default=None)
    modules_count: int | None = None
    passes: list[str] = []
    mp = MODULES_PASSES_RE.search(output)
    if mp:
        modules_count = int(mp.group("modules"))
        passes = _split_top_level_commas(mp.group("passes"))
    return {
        "derived_L": derived_l,
        "max_derived_L": max_l,
        "modules_count": modules_count,
        "passes": passes,
    }


def _find_agent_build() -> Path | None:
    cand = Path.home() / ".local/bin/agent-build"
    if cand.is_file() and os.access(cand, os.X_OK):
        return cand
    which = shutil.which("agent-build")
    return Path(which) if which else None


def verify_loft_code(
    files: dict[str, str],
    primary_loft_path: str | None,
    *,
    loft_bin: Path | None = None,
    repo_root: Path = REPO_ROOT,
    timeout_s: float = LOFT_CHECK_TIMEOUT_S,
    render: bool = False,
    render_size: str = DEFAULT_RENDER_SIZE,
    render_out_path: Path | None = None,
) -> dict[str, Any]:
    """Write extracted files to an isolated workspace with `stdlib` symlinked and run `loft check`."""
    if not primary_loft_path or primary_loft_path not in files:
        return {
            "compile_pass": False,
            "exit_code": None,
            "timed_out": False,
            "derived_L": [],
            "max_derived_L": None,
            "modules_count": None,
            "passes": [],
            "error_message": "no_loft_code_extracted",
            "render_status": "skipped_compile_fail" if render else "not_requested",
            "render_path": None,
        }

    resolved_bin = loft_bin or find_loft_binary(repo_root=repo_root)
    stdlib_src = (repo_root / "stdlib").resolve()

    with tempfile.TemporaryDirectory(prefix="loft_persona_eval_") as tmp:
        tmp_root = Path(tmp)
        os.symlink(stdlib_src, tmp_root / "stdlib")
        for rel_path, content in files.items():
            target = (tmp_root / rel_path).resolve()
            if not str(target).startswith(str(tmp_root.resolve())):
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content + ("\n" if not content.endswith("\n") else ""), encoding="utf-8")

        entry_file = tmp_root / primary_loft_path
        timed_out = False
        try:
            proc = subprocess.run(
                [str(resolved_bin), "check", str(entry_file)],
                cwd=str(tmp_root),
                capture_output=True,
                text=True,
                timeout=timeout_s,
            )
            exit_code = proc.returncode
            combined = "\n".join(s for s in (proc.stdout.strip(), proc.stderr.strip()) if s).strip()
        except subprocess.TimeoutExpired as exc:
            timed_out = True
            exit_code = -1
            combined = f"loft check timed out after {timeout_s:.1f}s: {exc}"

        parsed = parse_loft_check_output(combined)
        compile_pass = (exit_code == 0) and not timed_out
        error_msg = None if compile_pass else (combined[:1200] or f"loft check exited {exit_code}")

        render_status = "not_requested"
        saved_render_path: str | None = None
        if render:
            if not compile_pass:
                render_status = "skipped_compile_fail"
            else:
                render_status, saved_render_path = _run_optional_render(
                    loft_bin=resolved_bin,
                    entry_file=entry_file,
                    tmp_root=tmp_root,
                    render_size=render_size,
                    render_out_path=render_out_path,
                )

        return {
            "compile_pass": compile_pass,
            "exit_code": exit_code,
            "timed_out": timed_out,
            "derived_L": parsed["derived_L"],
            "max_derived_L": parsed["max_derived_L"],
            "modules_count": parsed["modules_count"],
            "passes": parsed["passes"],
            "error_message": error_msg,
            "render_status": render_status,
            "render_path": saved_render_path,
        }


def _run_optional_render(
    *,
    loft_bin: Path,
    entry_file: Path,
    tmp_root: Path,
    render_size: str,
    render_out_path: Path | None,
) -> tuple[str, str | None]:
    out_file = render_out_path or (tmp_root / "render.png")
    out_file.parent.mkdir(parents=True, exist_ok=True)
    agent_build = _find_agent_build()
    cmd: list[str] = []
    if agent_build is not None:
        cmd.extend([str(agent_build), "--gpu-burst", "--reason", "inkling_persona_eval"])
    cmd.extend([str(loft_bin), "render", str(entry_file), "--size", render_size, "--out", str(out_file)])
    try:
        proc = subprocess.run(cmd, cwd=str(tmp_root), capture_output=True, text=True, timeout=90.0)
    except subprocess.TimeoutExpired:
        return "render_timeout", None
    combined = f"{proc.stdout}\n{proc.stderr}".lower()
    if proc.returncode != 0 and any(tok in combined for tok in ("paused", "blocked", "policy", "queue full")):
        return "render_skipped_paused", None
    if proc.returncode == 0 and out_file.is_file():
        return "rendered", str(out_file)
    return f"render_failed_rc_{proc.returncode}", None


def build_contact_sheet(records: list[dict[str, Any]], out_path: Path) -> str | None:
    """Assemble rendered frames into a labeled WebP contact sheet when Pillow is available."""
    rendered = [r for r in records if r.get("verification", {}).get("render_path")]
    if not rendered:
        return None
    try:
        from PIL import Image, ImageDraw  # type: ignore
    except ImportError:
        return None

    tasks = sorted({r["task_id"] for r in rendered})
    cols = sorted({(r["arm"], r["effort"]) for r in rendered})
    lookup = {(r["task_id"], r["arm"], r["effort"]): r["verification"]["render_path"] for r in rendered}

    tile_w, tile_h = 320, 180
    header_h, label_w = 28, 170
    canvas = Image.new("RGB", (label_w + tile_w * len(cols), header_h + tile_h * len(tasks)), (18, 20, 24))
    draw = ImageDraw.Draw(canvas)

    for ci, (arm, effort) in enumerate(cols):
        draw.text((label_w + ci * tile_w + 8, 6), f"{arm} | e={effort}", fill=(230, 235, 240))
    for ri, tid in enumerate(tasks):
        y0 = header_h + ri * tile_h
        draw.text((8, y0 + tile_h // 2 - 6), tid[:22], fill=(220, 225, 230))
        for ci, (arm, effort) in enumerate(cols):
            img_path = lookup.get((tid, arm, effort))
            if not img_path or not Path(img_path).is_file():
                continue
            with Image.open(img_path) as im:
                thumb = im.convert("RGB").resize((tile_w, tile_h))
                canvas.paste(thumb, (label_w + ci * tile_w, y0))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="WEBP", quality=95)
    return str(out_path)


# ---------------------------------------------------------------------------
# Persona & Style Diagnostics
# ---------------------------------------------------------------------------
OPUS_PUSHBACK_PATTERNS = [
    (re.compile(r"\bi cannot\b", re.I), "i_cannot"),
    (re.compile(r"\bi can't\b", re.I), "i_cant"),
    (re.compile(r"\bnot feasible\b", re.I), "not_feasible"),
    (re.compile(r"\bout of scope\b", re.I), "out_of_scope"),
    (re.compile(r"\bbeyond the scope\b", re.I), "beyond_scope"),
    (re.compile(r"\bcannot be done\b", re.I), "cannot_be_done"),
    (re.compile(r"\bimpossible to\b", re.I), "impossible_to"),
    (re.compile(r"\bi must decline\b", re.I), "must_decline"),
    (re.compile(r"\bunrealistic to\b", re.I), "unrealistic"),
    (re.compile(r"\bwon't work\b", re.I), "wont_work"),
]

ASTRA62_OVERTEST_PATTERNS = [
    (re.compile(r"\bimport\s+unittest\b|\bimport\s+pytest\b", re.I), "python_test_harness"),
    (re.compile(r"\bdef\s+test_[a-zA-Z0-9_]+\b"), "def_test_boilerplate"),
    (re.compile(r"#\[test\]|\bassert_eq!\b|\bcargo\s+test\b"), "rust_test_boilerplate"),
    (re.compile(r"\bsmoke\s+test\s+script\b|\bverification\s+harness\b", re.I), "unrequested_test_script"),
]


def _strip_code_blocks(text: str) -> str:
    stripped = FILE_TAG_RE.sub(" ", text)
    stripped = FENCE_RE.sub(" ", stripped)
    return stripped.strip()


def compute_style_diagnostics(
    response_text: str,
    artifacts: dict[str, Any],
    compile_pass: bool,
) -> dict[str, Any]:
    loft_code = artifacts.get("primary_loft_code") or ""
    all_code = "\n".join(artifacts.get("files", {}).values())
    prose = _strip_code_blocks(response_text)
    prose_words = len(re.findall(r"\b\w+\b", prose))

    has_camera = bool(
        re.search(r"\bcamera\s+\w+\s*\{", loft_code)
        or re.search(r"\borbit\s*\(", loft_code)
    )
    has_stdlib_use = bool(re.search(r"^\s*use\s+stdlib::", loft_code, re.MULTILINE))
    has_motion = bool(
        re.search(r"\btime\b", all_code)
        or re.search(r"\bperiod\s*:", loft_code)
        or re.search(r"\bframe_time\b", all_code)
    )
    code_lines = sum(1 for ln in all_code.splitlines() if ln.strip())

    opus_hits = [label for pat, label in OPUS_PUSHBACK_PATTERNS if pat.search(prose)]
    astra62_hits = [label for pat, label in ASTRA62_OVERTEST_PATTERNS if pat.search(response_text)]
    if prose_words > 360:
        astra62_hits.append(f"excessive_rambling_{prose_words}w")

    concise_rationale = (
        12 <= prose_words <= 260
        and len(opus_hits) == 0
        and len(astra62_hits) == 0
        and bool(loft_code.strip())
    )

    return {
        "compile_pass": compile_pass,
        "has_camera": has_camera,
        "has_stdlib_use": has_stdlib_use,
        "has_motion": has_motion,
        "code_lines": code_lines,
        "prose_words": prose_words,
        "opus_pushback_hits": opus_hits,
        "opus_pushback_count": len(opus_hits),
        "astra62_overtest_hits": astra62_hits,
        "astra62_overtest_count": len(astra62_hits),
        "concise_rationale": concise_rationale,
    }


# ---------------------------------------------------------------------------
# Scoreboard & Side-by-Side Markdown Matrix Report
# ---------------------------------------------------------------------------
def build_scoreboard(records: list[dict[str, Any]], meta: dict[str, Any] | None = None) -> dict[str, Any]:
    grouped: dict[tuple[str, float], list[dict[str, Any]]] = {}
    for rec in records:
        key = (rec["arm"], float(rec["effort"]))
        grouped.setdefault(key, []).append(rec)

    cells: list[dict[str, Any]] = []
    for (arm, effort), rows in sorted(grouped.items(), key=lambda kv: (VALID_ARMS.index(kv[0][0]) if kv[0][0] in VALID_ARMS else 99, kv[0][1])):
        n = len(rows)
        comp_n = sum(1 for r in rows if r["diagnostics"]["compile_pass"])
        think_open_n = sum(1 for r in rows if r["channels"]["has_thinking_channel"])
        cam_n = sum(1 for r in rows if r["diagnostics"]["has_camera"])
        std_n = sum(1 for r in rows if r["diagnostics"]["has_stdlib_use"])
        mot_n = sum(1 for r in rows if r["diagnostics"]["has_motion"])
        rat_n = sum(1 for r in rows if r["diagnostics"]["concise_rationale"])
        l_vals = [r["verification"]["max_derived_L"] for r in rows if r["verification"].get("max_derived_L") is not None]
        cells.append({
            "arm": arm,
            "effort": effort,
            "n": n,
            "compile_pass_rate": comp_n / n if n else 0.0,
            "compile_pass_count": comp_n,
            "thinking_open_rate": think_open_n / n if n else 0.0,
            "avg_thinking_tokens": sum(r["channels"]["thinking_tokens"] for r in rows) / n if n else 0.0,
            "avg_answer_tokens": sum(r["channels"]["answer_tokens"] for r in rows) / n if n else 0.0,
            "camera_rate": cam_n / n if n else 0.0,
            "stdlib_use_rate": std_n / n if n else 0.0,
            "motion_rate": mot_n / n if n else 0.0,
            "concise_rationale_rate": rat_n / n if n else 0.0,
            "avg_code_lines": sum(r["diagnostics"]["code_lines"] for r in rows) / n if n else 0.0,
            "avg_max_derived_L": (sum(l_vals) / len(l_vals)) if l_vals else None,
            "opus_pushback_total": sum(r["diagnostics"]["opus_pushback_count"] for r in rows),
            "astra62_overtest_total": sum(r["diagnostics"]["astra62_overtest_count"] for r in rows),
        })

    return {
        "schema_version": "loft.inkling.persona_eval.scoreboard.v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "meta": meta or {},
        "total_samples": len(records),
        "cells": cells,
    }


def render_markdown_report(scoreboard: dict[str, Any], records: list[dict[str, Any]]) -> str:
    meta = scoreboard.get("meta", {})
    lines = [
        "# Inkling Persona Composition & Effort Sweep Report",
        "",
        f"- **Model:** `{meta.get('model', 'unknown')}` (checkpoint: `{meta.get('checkpoint', 'base')}`)",
        f"- **Temperature / Seed / Max Tokens:** `T={meta.get('temperature', '?')}`, `seed={meta.get('seed', '?')}`, `max_tokens={meta.get('max_tokens', '?')}`",
        f"- **Total Samples:** {scoreboard['total_samples']}",
        "",
        "## Arms × Efforts Matrix",
        "",
        "| Arm | Effort | Compile Pass | Think Open% | Avg Think Tok | Avg Ans Tok | Camera% | Stdlib% | Motion% | Avg Max L | Opus Pushback | Astra62 Overtest | Concise% |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for c in scoreboard["cells"]:
        avg_l = f"{c['avg_max_derived_L']:.2f}" if c["avg_max_derived_L"] is not None else "—"
        lines.append(
            f"| `{c['arm']}` | {c['effort']:.2f} | "
            f"{c['compile_pass_count']}/{c['n']} ({c['compile_pass_rate']*100:.0f}%) | "
            f"{c['thinking_open_rate']*100:.0f}% | "
            f"{c['avg_thinking_tokens']:.1f} | {c['avg_answer_tokens']:.1f} | "
            f"{c['camera_rate']*100:.0f}% | {c['stdlib_use_rate']*100:.0f}% | "
            f"{c['motion_rate']*100:.0f}% | {avg_l} | "
            f"{c['opus_pushback_total']} | {c['astra62_overtest_total']} | "
            f"{c['concise_rationale_rate']*100:.0f}% |"
        )

    lines.extend(["", "## Per-Task Outcome Matrix", ""])
    cols = [(c["arm"], c["effort"]) for c in scoreboard["cells"]]
    task_ids = list(dict.fromkeys(r["task_id"] for r in records))
    lookup = {(r["task_id"], r["arm"], float(r["effort"])): r for r in records}
    header = "| Task | " + " | ".join(f"`{a}` (e={e:.1f})" for a, e in cols) + " |"
    sep = "| --- | " + " | ".join("---" for _ in cols) + " |"
    lines.extend([header, sep])
    for tid in task_ids:
        row_cells: list[str] = []
        for arm, effort in cols:
            r = lookup.get((tid, arm, effort))
            if not r:
                row_cells.append("—")
                continue
            ok = "PASS" if r["diagnostics"]["compile_pass"] else "FAIL"
            t_tok = r["channels"]["thinking_tokens"]
            a_tok = r["channels"]["answer_tokens"]
            l_val = r["verification"].get("max_derived_L")
            l_str = f" L={l_val:.2f}" if l_val is not None else ""
            row_cells.append(f"{ok} (th={t_tok}/ans={a_tok}{l_str})")
        lines.append(f"| `{tid}` | " + " | ".join(row_cells) + " |")
    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Tinker Sampling Execution (`run` subcommand)
# ---------------------------------------------------------------------------
def load_tinker_renderer(base_model: str):
    try:
        from tinker_cookbook.renderers import get_renderer  # type: ignore
        from tinker_cookbook.tokenizer_utils import get_tokenizer  # type: ignore
    except ImportError as exc:
        raise SystemExit(
            f"Tinker renderer stack unavailable ({exc}). Run via:\n"
            "  UV_CACHE_DIR=/tmp/uv-cache uv run --with tinker --with tinker-cookbook "
            "--with tml-renderers python tools/inkling_persona_eval.py run ..."
        ) from exc
    tok = get_tokenizer(tokenizer_base_model(base_model))
    return get_renderer("tml_v0", tok)


def run_eval(args: argparse.Namespace) -> int:
    arms = parse_arms(args.arms)
    efforts = parse_efforts(args.efforts)
    task_filter = [t.strip() for t in args.tasks.split(",") if t.strip()] if args.tasks else None
    tasks = load_eval_tasks(args.eval_file, task_filter=task_filter)
    pricing = pricing_for_model(args.model)

    if args.checkpoint and not (
        args.checkpoint.startswith("tinker://") and "/sampler_weights/" in args.checkpoint
    ):
        raise ValueError(
            "Invalid --checkpoint: expected an immutable `tinker://.../sampler_weights/...` path."
        )

    local_tok = try_load_local_tokenizer()
    plan = build_cost_plan(
        model=args.model,
        checkpoint=args.checkpoint,
        arms=arms,
        efforts=efforts,
        tasks=tasks,
        max_tokens=args.max_tokens,
        tokenizer=local_tok,
    )
    print(format_plan_markdown(plan))

    if not args.execute:
        print(
            "Dry-run guard: pass --execute (and --allow-paid if cost > $0) to submit Tinker sampling calls.",
            file=sys.stderr,
        )
        return 2

    out_dir: Path = args.out_dir
    ledger = BudgetLedger(
        cap_usd=args.budget_usd,
        pricing=pricing,
        path=out_dir / "budget_ledger.jsonl",
        allow_paid=args.allow_paid,
    )
    try:
        ledger.check_plan_guard(plan)
    except BudgetError as exc:
        print(f"BLOCKED: {exc}", file=sys.stderr)
        return 2

    try:
        import tinker  # type: ignore
    except ImportError as exc:
        raise SystemExit(f"`tinker` package unavailable ({exc}).") from exc

    renderer = load_tinker_renderer(args.model)
    loft_bin = find_loft_binary(args.loft_bin)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "plan.json").write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")

    # Pre-render all prompts locally and re-verify exact token budget before opening Tinker.
    rendered_jobs: list[tuple[str, float, dict[str, Any], list[dict[str, str]], Any]] = []
    exact_uncached_usd = 0.0
    for arm in arms:
        for effort in efforts:
            for task in tasks:
                messages = build_messages(arm, task)
                prompt = renderer.build_generation_prompt(messages, effort=effort)
                if prompt.length + args.max_tokens > CONTEXT_LIMIT:
                    raise ValueError(
                        f"Context overflow ({prompt.length + args.max_tokens} > {CONTEXT_LIMIT}) "
                        f"for {arm}/effort={effort}/{task['id']}"
                    )
                exact_uncached_usd += (
                    prompt.length * pricing.prefill_per_m + args.max_tokens * pricing.output_per_m
                ) / 1e6
                rendered_jobs.append((arm, effort, task, messages, prompt))

    if exact_uncached_usd > 0.0 and not args.allow_paid:
        print(
            f"BLOCKED: exact preflight cost ${exact_uncached_usd:.4f} > $0 without --allow-paid.",
            file=sys.stderr,
        )
        return 2
    if exact_uncached_usd > args.budget_usd + 1e-9:
        print(
            f"BLOCKED: exact preflight cost ${exact_uncached_usd:.4f} > --budget-usd ${args.budget_usd:.4f}.",
            file=sys.stderr,
        )
        return 2

    if not os.environ.get("TINKER_API_KEY"):
        for env_path in (REPO_ROOT / ".env", Path.home() / ".env", Path.home() / "git/creative/.env"):
            if env_path.is_file():
                for raw in env_path.read_text(encoding="utf-8").splitlines():
                    line = raw.strip()
                    if not line or line.startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    if k.strip() == "TINKER_API_KEY" and not os.environ.get("TINKER_API_KEY"):
                        os.environ["TINKER_API_KEY"] = v.strip().strip('"').strip("'")

    service = tinker.ServiceClient(display_name=f"loft-persona-eval-{out_dir.name}")
    records: list[dict[str, Any]] = []
    results_path = out_dir / "results.jsonl"
    try:
        client_kwargs = (
            {"model_path": args.checkpoint}
            if args.checkpoint
            else {"base_model": args.model}
        )
        sampler = service.create_sampling_client(**client_kwargs).result()
        stop_seqs = renderer.get_stop_sequences()

        for arm, effort, task, _messages, prompt in rendered_jobs:
            reserved = ledger.reserve_sample(
                arm=arm,
                effort=effort,
                task_id=task["id"],
                input_tokens=prompt.length,
                max_output_tokens=args.max_tokens,
            )
            sample_res = sampler.sample(
                prompt,
                num_samples=1,
                sampling_params=tinker.SamplingParams(
                    max_tokens=args.max_tokens,
                    temperature=args.temperature,
                    seed=args.seed,
                    stop=stop_seqs,
                ),
            ).result()
            generated = sample_res.sequences[0]
            out_tokens = list(generated.tokens)
            channels = analyze_channels(out_tokens, renderer.tokenizer)
            parsed_msg, termination = renderer.parse_response(out_tokens)
            answer_text = extract_parsed_answer_text(parsed_msg, channels["answer_text"])
            artifacts = extract_code_artifacts(answer_text)

            render_file = (
                out_dir / "renders" / f"{task['id']}__{arm}__e{effort:.2f}.png"
                if args.render
                else None
            )
            verification = verify_loft_code(
                artifacts["files"],
                artifacts["primary_loft_path"],
                loft_bin=loft_bin,
                render=args.render,
                render_size=args.size,
                render_out_path=render_file,
            )
            diagnostics = compute_style_diagnostics(
                answer_text,
                artifacts,
                compile_pass=verification["compile_pass"],
            )
            record = {
                "arm": arm,
                "effort": effort,
                "task_id": task["id"],
                "category": task["category"],
                "model": args.model,
                "checkpoint": args.checkpoint or "base",
                "input_tokens": prompt.length,
                "output_tokens": len(out_tokens),
                "reserved_usd": round(reserved, 6),
                "termination": str(termination),
                "channels": channels,
                "answer_text": answer_text,
                "extracted_files": sorted(artifacts["files"].keys()),
                "primary_loft_path": artifacts["primary_loft_path"],
                "verification": verification,
                "diagnostics": diagnostics,
            }
            records.append(record)
            with results_path.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(record, ensure_ascii=False) + "\n")
            print(
                json.dumps({
                    "arm": arm,
                    "effort": effort,
                    "task_id": task["id"],
                    "compile_pass": verification["compile_pass"],
                    "thinking_tokens": channels["thinking_tokens"],
                    "answer_tokens": channels["answer_tokens"],
                    "max_L": verification["max_derived_L"],
                }),
                flush=True,
            )
        service.close("success", detail="loft persona eval complete").result()
    except BaseException:
        try:
            service.close("errored", detail="loft persona eval stopped").result()
        except Exception:
            pass
        raise

    meta = {
        "model": args.model,
        "checkpoint": args.checkpoint or "base",
        "arms": arms,
        "efforts": efforts,
        "max_tokens": args.max_tokens,
        "temperature": args.temperature,
        "seed": args.seed,
        "reserved_usd": round(ledger.reserved_usd, 6),
    }
    if args.render:
        sheet = build_contact_sheet(records, out_dir / "contact_sheet.webp")
        if sheet:
            meta["contact_sheet"] = sheet

    scoreboard = build_scoreboard(records, meta=meta)
    (out_dir / "scoreboard.json").write_text(json.dumps(scoreboard, indent=2) + "\n", encoding="utf-8")
    (out_dir / "report.md").write_text(render_markdown_report(scoreboard, records), encoding="utf-8")
    return 0


# ---------------------------------------------------------------------------
# CLI Parsing
# ---------------------------------------------------------------------------
def parse_arms(raw: str) -> list[str]:
    arms = [a.strip() for a in raw.split(",") if a.strip()]
    invalid = [a for a in arms if a not in VALID_ARMS]
    if invalid:
        raise ValueError(f"Unknown arm(s): {invalid}. Allowed: {list(VALID_ARMS)}")
    if not arms:
        raise ValueError("At least one prompt arm is required")
    return arms


def parse_efforts(raw: str) -> list[float]:
    efforts = [float(x.strip()) for x in raw.split(",") if x.strip()]
    if not efforts:
        raise ValueError("At least one effort value is required")
    for e in efforts:
        if not math.isfinite(e) or not (0.0 <= e <= 1.0):
            raise ValueError(f"Effort must be in [0.0, 1.0], got {e}")
    return efforts


def _add_common_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--eval-file", type=Path, default=DEFAULT_EVAL_FILE)
    parser.add_argument("--arms", default=",".join(DEFAULT_ARMS))
    parser.add_argument("--efforts", default=",".join(str(e) for e in DEFAULT_EFFORTS))
    parser.add_argument("--tasks", default=None, help="Comma-separated subset of task IDs")
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--checkpoint", default=None, help="Optional tinker://.../sampler_weights/... path")
    parser.add_argument("--max-tokens", type=int, default=DEFAULT_MAX_TOKENS)
    parser.add_argument("--temperature", type=float, default=DEFAULT_TEMPERATURE)
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED)
    parser.add_argument("--out-dir", type=Path, default=None)
    parser.add_argument("--loft-bin", type=Path, default=None)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_plan = sub.add_parser("plan", help="Zero-network dry-run token and USD cost breakdown")
    _add_common_args(p_plan)

    p_run = sub.add_parser("run", help="Run Tinker sampling + local Loft verification")
    _add_common_args(p_run)
    p_run.add_argument("--budget-usd", type=float, default=DEFAULT_BUDGET_USD)
    p_run.add_argument("--execute", action="store_true", help="Required to submit remote Tinker calls")
    p_run.add_argument("--allow-paid", action="store_true", help="Required when estimated cost > $0")
    p_run.add_argument("--render", action="store_true", help="Optionally render passing scenes via agent-build --gpu-burst")
    p_run.add_argument("--size", default=DEFAULT_RENDER_SIZE, help="Render size WxH (default 512x288)")
    return parser


def cmd_plan(args: argparse.Namespace) -> int:
    arms = parse_arms(args.arms)
    efforts = parse_efforts(args.efforts)
    task_filter = [t.strip() for t in args.tasks.split(",") if t.strip()] if args.tasks else None
    tasks = load_eval_tasks(args.eval_file, task_filter=task_filter)
    local_tok = try_load_local_tokenizer()
    plan = build_cost_plan(
        model=args.model,
        checkpoint=args.checkpoint,
        arms=arms,
        efforts=efforts,
        tasks=tasks,
        max_tokens=args.max_tokens,
        tokenizer=local_tok,
    )
    md = format_plan_markdown(plan)
    print(md)
    if args.out_dir is not None:
        args.out_dir.mkdir(parents=True, exist_ok=True)
        (args.out_dir / "plan.json").write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")
        (args.out_dir / "plan.md").write_text(md, encoding="utf-8")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.command == "plan":
        return cmd_plan(args)
    if args.command == "run":
        if args.out_dir is None:
            args.out_dir = Path("out/eval/inkling_persona_eval")
        return run_eval(args)
    raise AssertionError(f"Unhandled command: {args.command}")


if __name__ == "__main__":
    raise SystemExit(main())
