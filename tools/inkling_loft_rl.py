#!/usr/bin/env python3
"""Tinker GRPO / CISPO multi-turn RL trainer for Loft scenes on Inkling 2.

Stage 3 of the Inkling 2 Small Loft pipeline: starts from a Stage 1 SFT LoRA
checkpoint (`--init-checkpoint`) or fresh LoRA adapter, always conditioned on
`COMPOSED_NEON_ASTRA_SYSTEM` so RL reinforces both Neon (scope/science) and
Astra 6.3 (math & AAA 3D cinematics) axes.

Subcommands:
  plan   Dry-run cost & schedule estimate (zero network calls; works with plain python3).
  train  Run Tinker RL loop (requires `--execute`, plus `--allow-paid` if cost > $0).

Example (zero-cost dry-run plan):
  python3 tools/inkling_loft_rl.py plan --preset smoke-free
  python3 tools/inkling_loft_rl.py plan --preset pilot

Example (free live smoke test via uv):
  UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers \
    --with tinker-cookbook python tools/inkling_loft_rl.py train \
    --preset smoke-free --out-dir out/rl/smoke-free --execute
"""
from __future__ import annotations

import argparse
import dataclasses
from dataclasses import dataclass
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import random
import re
import sys
import time
from typing import Any, Callable, Sequence, TypeVar

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from loft_rl_env import (  # noqa: E402
    COMPOSED_NEON_ASTRA_SYSTEM,
    LoftRLEnv,
    LoftRLTask,
    StepOutcome,
    load_rl_tasks,
)

DEFAULT_TASKS_PATH = REPO_ROOT / "training" / "rl" / "loft_rl_tasks.jsonl"
VALID_LOSS_FNS = (
    "cispo",
    "importance_sampling",
    "ppo",
    "gspo",
    "dro",
    "stable_reinforce",
)
VALID_OPTIMIZERS = ("dimuon", "adamw")
VALID_DOCS_MODES = ("both", "open", "closed")

# Calibrated RL-after-SFT default learning rates per Tinker optimizer docs
# ("RL after SFT: Keep using Dimuon"; best Dimuon RL ratio ~50-60x AdamW LR).
DEFAULT_LR_BY_OPTIMIZER: dict[str, float] = {
    "dimuon": 5e-4,
    "adamw": 1.5e-5,
}

# Verified Tinker token pricing (USD per 1M tokens)
MODEL_PRICING_PER_M: dict[str, dict[str, float]] = {
    "thinkingmachines/Inkling-2-Small": {
        "prefill": 0.30,
        "prefill_cached": 0.03,
        "sample": 1.00,
        "train_64k": 1.50,
        "train_256k": 3.00,
    },
    "thinkingmachines/Inkling-2-Mini:peft:65536:free": {
        "prefill": 0.0,
        "prefill_cached": 0.0,
        "sample": 0.0,
        "train_64k": 0.0,
        "train_256k": 0.0,
    },
}

PRESETS: dict[str, dict[str, Any]] = {
    "smoke-free": {
        "model": "thinkingmachines/Inkling-2-Mini:peft:65536:free",
        "loss_fn": "cispo",
        "steps": 2,
        "tasks_per_step": 2,
        "group_size": 4,
        "max_turns": 2,
        "max_tokens": 1024,
        "temperature": 0.8,
        "learning_rate": 2e-4,
        "learning_rate_by_optimizer": {"dimuon": 2e-4, "adamw": 2e-5},
        "lora_rank": 32,
        "effort": 0.0,
        "budget_usd": 0.0,
        "save_every": 2,
    },
    "pilot": {
        "model": "thinkingmachines/Inkling-2-Small",
        "loss_fn": "cispo",
        "steps": 10,
        "tasks_per_step": 2,
        "group_size": 4,
        "max_turns": 3,
        "max_tokens": 8192,
        "temperature": 0.8,
        "learning_rate": 5e-4,
        "learning_rate_by_optimizer": {"dimuon": 5e-4, "adamw": 1.5e-5},
        "lora_rank": 64,
        "effort": 0.0,
        "budget_usd": 10.0,
        "save_every": 5,
    },
    "full": {
        "model": "thinkingmachines/Inkling-2-Small",
        "loss_fn": "cispo",
        "steps": 60,
        "tasks_per_step": 4,
        "group_size": 6,
        "max_turns": 4,
        "max_tokens": 12288,
        "temperature": 0.8,
        "learning_rate": 5e-4,
        "learning_rate_by_optimizer": {"dimuon": 5e-4, "adamw": 1.5e-5},
        "lora_rank": 64,
        "effort": 0.0,
        "budget_usd": 60.0,
        "save_every": 10,
    },
}


# --- Pricing & Budget Guard --------------------------------------------------


class BudgetGuardError(RuntimeError):
    """Raised before any paid call that violates --allow-paid or --budget-usd."""


def pricing_for_model(model: str) -> dict[str, float]:
    if model in MODEL_PRICING_PER_M:
        return MODEL_PRICING_PER_M[model]
    if ":free" in model.lower():
        return {"prefill": 0.0, "prefill_cached": 0.0, "sample": 0.0, "train_64k": 0.0, "train_256k": 0.0}
    # Conservative fallback: Inkling-2-Small rates
    return MODEL_PRICING_PER_M["thinkingmachines/Inkling-2-Small"]


def compute_token_cost_usd(
    model: str,
    prefill_uncached_tokens: int,
    prefill_cached_tokens: int,
    sample_tokens: int,
    train_tokens: int,
    context_tier: str = "64k",
) -> float:
    rates = pricing_for_model(model)
    train_rate = rates["train_256k"] if context_tier == "256k" else rates["train_64k"]
    return (
        (prefill_uncached_tokens / 1_000_000.0) * rates["prefill"]
        + (prefill_cached_tokens / 1_000_000.0) * rates["prefill_cached"]
        + (sample_tokens / 1_000_000.0) * rates["sample"]
        + (train_tokens / 1_000_000.0) * train_rate
    )


def estimate_run_cost(
    *,
    model: str,
    steps: int,
    tasks_per_step: int,
    group_size: int,
    max_turns: int,
    max_tokens: int,
    avg_prompt_tokens: int = 1150,
    avg_feedback_tokens: int = 160,
    expected_fill_ratio: float = 0.55,
    expected_second_turn_rate: float = 0.45,
) -> dict[str, Any]:
    """Compute both realistic expected cost and conservative worst-case bound."""
    rollouts_per_step = tasks_per_step * group_size
    total_rollouts = steps * rollouts_per_step

    # Expected case (with Turn-0 prefix caching across group_size rollouts)
    exp_gen_per_turn = int(max_tokens * expected_fill_ratio)
    exp_turns = 1.0 + max(0, max_turns - 1) * expected_second_turn_rate

    # Turn 0: 1 uncached prefill per task + (group_size - 1) cached prefills
    t0_uncached = steps * tasks_per_step * avg_prompt_tokens
    t0_cached = steps * tasks_per_step * max(0, group_size - 1) * avg_prompt_tokens
    # Follow-up turns: previous prompt+action cached, feedback delta uncached
    extra_turn_count = total_rollouts * max(0.0, exp_turns - 1.0)
    followup_uncached = int(extra_turn_count * avg_feedback_tokens)
    followup_cached = int(extra_turn_count * (avg_prompt_tokens + exp_gen_per_turn))

    exp_prefill_uncached = t0_uncached + followup_uncached
    exp_prefill_cached = t0_cached + followup_cached
    exp_sample_tokens = int(total_rollouts * exp_turns * exp_gen_per_turn)
    exp_train_tokens = int(
        total_rollouts
        * (avg_prompt_tokens + exp_turns * exp_gen_per_turn + max(0.0, exp_turns - 1.0) * avg_feedback_tokens)
    )
    exp_usd = compute_token_cost_usd(
        model, exp_prefill_uncached, exp_prefill_cached, exp_sample_tokens, exp_train_tokens
    )

    # Worst-case bound (zero cache hits, every rollout runs all max_turns at full max_tokens)
    wc_prefill = 0
    for t in range(max_turns):
        turn_prompt = avg_prompt_tokens + t * (max_tokens + avg_feedback_tokens)
        wc_prefill += total_rollouts * turn_prompt
    wc_sample = total_rollouts * max_turns * max_tokens
    wc_train = total_rollouts * (avg_prompt_tokens + max_turns * max_tokens + max(0, max_turns - 1) * avg_feedback_tokens)
    wc_usd = compute_token_cost_usd(model, wc_prefill, 0, wc_sample, wc_train)

    return {
        "model": model,
        "rates_per_1m_usd": pricing_for_model(model),
        "steps": steps,
        "tasks_per_step": tasks_per_step,
        "group_size": group_size,
        "max_turns": max_turns,
        "max_tokens": max_tokens,
        "rollouts_per_step": rollouts_per_step,
        "total_rollouts": total_rollouts,
        "expected": {
            "prefill_uncached_tokens": exp_prefill_uncached,
            "prefill_cached_tokens": exp_prefill_cached,
            "sample_tokens": exp_sample_tokens,
            "train_tokens": exp_train_tokens,
            "estimated_usd": round(exp_usd, 6),
            "per_step_usd": round(exp_usd / max(1, steps), 6),
        },
        "worst_case": {
            "prefill_uncached_tokens": wc_prefill,
            "prefill_cached_tokens": 0,
            "sample_tokens": wc_sample,
            "train_tokens": wc_train,
            "estimated_usd": round(wc_usd, 6),
            "per_step_usd": round(wc_usd / max(1, steps), 6),
        },
    }


class BudgetLedger:
    """Append-only pre-submission spend guard persisted to `budget.jsonl`."""

    def __init__(
        self,
        ledger_path: Path,
        max_budget_usd: float,
        allow_paid: bool = False,
        run_id: str | None = None,
    ) -> None:
        self.ledger_path = Path(ledger_path)
        self.max_budget_usd = float(max_budget_usd)
        self.allow_paid = bool(allow_paid)
        self.run_id = run_id or datetime.now(timezone.utc).strftime("rl_%Y%m%dT%H%M%SZ")
        self.spent_usd: float = 0.0
        self._load_existing()

    def _load_existing(self) -> None:
        if not self.ledger_path.is_file():
            return
        total = 0.0
        for line in self.ledger_path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                row = json.loads(line)
                total += float(row.get("actual_usd", 0.0))
            except (json.JSONDecodeError, TypeError, ValueError):
                continue
        self.spent_usd = total

    def check_pre_submission(self, projected_usd: float, label: str = "step") -> None:
        if projected_usd > 0.0 and not self.allow_paid:
            raise BudgetGuardError(
                f"Refusing paid submission for {label} (projected=${projected_usd:.4f}) "
                "without --allow-paid."
            )
        if self.spent_usd + projected_usd > self.max_budget_usd + 1e-9:
            raise BudgetGuardError(
                f"Budget cap exceeded before {label}: spent=${self.spent_usd:.4f} + "
                f"projected=${projected_usd:.4f} > cap=${self.max_budget_usd:.4f}."
            )

    def record(
        self,
        *,
        step: int,
        event: str,
        model: str,
        estimated_usd: float,
        actual_usd: float,
        tokens: dict[str, int] | None = None,
    ) -> dict[str, Any]:
        self.spent_usd += float(actual_usd)
        entry = {
            "ts": datetime.now(timezone.utc).isoformat(),
            "run_id": self.run_id,
            "step": step,
            "event": event,
            "model": model,
            "estimated_usd": round(float(estimated_usd), 6),
            "actual_usd": round(float(actual_usd), 6),
            "cumulative_usd": round(self.spent_usd, 6),
            "budget_cap_usd": round(self.max_budget_usd, 6),
            "tokens": tokens or {},
        }
        self.ledger_path.parent.mkdir(parents=True, exist_ok=True)
        with self.ledger_path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(entry) + "\n")
        return entry


# --- Pure-Python RL Math & Multi-Turn Trajectory Assembly --------------------

T = TypeVar("T")


@dataclass(frozen=True)
class TurnRecord:
    """One sampled assistant turn paired with the observation tokens it saw."""

    prompt_tokens: list[int]
    action_tokens: list[int]
    action_logprobs: list[float]
    stop_reason: str = "stop"
    sequence_id: str | None = None


def is_constant_reward_group(rewards: Sequence[float], tol: float = 1e-9) -> bool:
    if len(rewards) <= 1:
        return True
    return (max(rewards) - min(rewards)) <= tol


def compute_group_advantages(rewards: Sequence[float], eps: float = 1e-6) -> list[float]:
    """Group-relative normalized advantages: adv_i = (r_i - mean(r)) / (std(r) + eps)."""
    n = len(rewards)
    if n == 0:
        return []
    if is_constant_reward_group(rewards):
        return [0.0] * n
    mean = sum(rewards) / n
    var = sum((r - mean) ** 2 for r in rewards) / n
    std = math.sqrt(var)
    denom = std + eps
    return [(r - mean) / denom for r in rewards]


def filter_constant_reward_groups(
    groups: Sequence[T],
    rewards_fn: Callable[[T], Sequence[float]],
    tol: float = 1e-9,
) -> tuple[list[T], int]:
    """Filter out groups with zero reward variance; return `(kept, skipped_count)`."""
    kept: list[T] = []
    skipped = 0
    for g in groups:
        if is_constant_reward_group(rewards_fn(g), tol=tol):
            skipped += 1
        else:
            kept.append(g)
    return kept, skipped


def _is_token_prefix(prefix: Sequence[int], full: Sequence[int]) -> bool:
    return len(prefix) <= len(full) and all(a == b for a, b in zip(prefix, full))


def assemble_multiturn_datum_arrays(
    turns: Sequence[TurnRecord],
    advantage: float,
) -> list[dict[str, list[Any]]]:
    """Assemble exact right-shifted input & left-shifted target/logprob/advantage arrays.

    Matches `tinker_cookbook.rl.data_processing.trajectory_to_data`:
    - Observation tokens (system, user, `[tool_result]`) receive `logprob = 0.0`,
      `advantage = 0.0`, `mask = 0.0`.
    - Sampled assistant action tokens receive their exact sampled logprob,
      `advantage = advantage`, `mask = 1.0`.
    - Prefix-extending multi-turn sequences merge into one datum; non-prefix
      observations cleanly flush and start a new datum.
    """
    datums: list[dict[str, list[Any]]] = []

    full_seq: list[int] = []
    sampled_lps: list[float] = []
    advs: list[float] = []
    masks: list[float] = []

    def flush() -> None:
        if len(full_seq) < 2:
            return
        inp = full_seq[:-1]
        tgt = full_seq[1:]
        lps = sampled_lps[1:]
        adv = advs[1:]
        msk = masks[1:]
        assert len(inp) == len(tgt) == len(lps) == len(adv) == len(msk)
        # Only emit a datum if at least one target token is an assistant action
        if any(m > 0.0 for m in msk):
            datums.append(
                {
                    "input_tokens": inp,
                    "target_tokens": tgt,
                    "logprobs": lps,
                    "advantages": adv,
                    "mask": msk,
                }
            )

    for tr in turns:
        if len(tr.action_tokens) != len(tr.action_logprobs):
            raise ValueError(
                f"action_tokens len ({len(tr.action_tokens)}) != action_logprobs len ({len(tr.action_logprobs)})"
            )
        if not full_seq:
            delta_ob = list(tr.prompt_tokens)
        elif _is_token_prefix(full_seq, tr.prompt_tokens):
            delta_ob = list(tr.prompt_tokens[len(full_seq) :])
        else:
            flush()
            full_seq, sampled_lps, advs, masks = [], [], [], []
            delta_ob = list(tr.prompt_tokens)

        full_seq.extend(delta_ob)
        sampled_lps.extend([0.0] * len(delta_ob))
        advs.extend([0.0] * len(delta_ob))
        masks.extend([0.0] * len(delta_ob))

        full_seq.extend(tr.action_tokens)
        sampled_lps.extend(float(lp) for lp in tr.action_logprobs)
        advs.extend([float(advantage)] * len(tr.action_tokens))
        masks.extend([1.0] * len(tr.action_tokens))

    flush()
    return datums


# --- Tinker SDK Bridge (lazy imports) ----------------------------------------


def default_lr_for_optimizer(optimizer: str, preset: str | None = None) -> float:
    """Return calibrated default learning rate for the chosen optimizer and preset."""
    if optimizer not in VALID_OPTIMIZERS:
        raise ValueError(
            f"Unsupported optimizer {optimizer!r}; choose from {VALID_OPTIMIZERS}"
        )
    if preset is not None and preset in PRESETS:
        by_opt = PRESETS[preset].get("learning_rate_by_optimizer")
        if isinstance(by_opt, dict) and optimizer in by_opt:
            return float(by_opt[optimizer])
    return float(DEFAULT_LR_BY_OPTIMIZER[optimizer])


def build_optimizer_config(optimizer: str, *, tinker_types: Any | None = None) -> Any:
    """Build Tinker OptimizerConfig for create_lora_training_client / from_state."""
    if optimizer not in VALID_OPTIMIZERS:
        raise ValueError(
            f"Unsupported optimizer {optimizer!r}; choose from {VALID_OPTIMIZERS}"
        )
    if tinker_types is None:
        from tinker import types as tinker_types  # type: ignore
    if optimizer == "dimuon":
        return tinker_types.DimuonOptimizerConfig()
    return tinker_types.AdamOptimizerConfig()


def build_optim_params(
    optimizer: str,
    *,
    learning_rate: float,
    tinker_types: Any | None = None,
) -> Any:
    """Build per-step Tinker OptimParams (DimuonParams or AdamParams)."""
    if optimizer not in VALID_OPTIMIZERS:
        raise ValueError(
            f"Unsupported optimizer {optimizer!r}; choose from {VALID_OPTIMIZERS}"
        )
    if not math.isfinite(learning_rate) or learning_rate < 0.0:
        raise ValueError(f"Invalid learning_rate: {learning_rate}")
    if tinker_types is None:
        from tinker import types as tinker_types  # type: ignore
    if optimizer == "dimuon":
        return tinker_types.DimuonParams(
            learning_rate=learning_rate,
            beta1=0.9,
            grad_clip_norm=0.0,
        )
    return tinker_types.AdamParams(learning_rate=learning_rate)


def stringify_user_metadata(meta: dict[str, Any]) -> dict[str, str]:
    """Enforce Tinker SDK's strict `dict[str, str]` contract for checkpoint user_metadata."""
    return {str(k): str(v) for k, v in meta.items() if v is not None}


def _import_tinker_stack():
    try:
        import tinker  # type: ignore
        import torch  # type: ignore
        from tinker_cookbook import model_info, renderers, tokenizer_utils  # type: ignore
        from tinker_cookbook.rl import data_processing, types as rl_types  # type: ignore
    except ImportError as e:
        raise SystemExit(
            f"Tinker RL stack unavailable ({e}). Run via:\n"
            "  UV_CACHE_DIR=/tmp/uv-cache uv run --with torch --with tml-renderers "
            "--with tinker-cookbook python tools/inkling_loft_rl.py ..."
        ) from e
    return tinker, torch, model_info, renderers, tokenizer_utils, data_processing, rl_types


def build_tinker_datums(
    turns: Sequence[TurnRecord],
    advantage: float,
    include_provenance: bool = False,
) -> list[Any]:
    """Convert a multi-turn trajectory into Tinker `Datum` objects ready for `forward_backward`.

    Uses `tinker_cookbook.rl.data_processing.trajectory_to_data` and strips the
    auxiliary `"mask"` key (matching `tinker_cookbook.rl.train._remove_mask`) so
    `loss_fn_inputs` contains the exact keys expected by `cispo`/`importance_sampling`/`ppo`:
    `target_tokens`, `logprobs`, `advantages`.
    """
    tinker, _torch, _mi, _ren, _tok, data_processing, rl_types = _import_tinker_stack()

    transitions = []
    for idx, tr in enumerate(turns):
        ob = tinker.ModelInput.from_ints(list(tr.prompt_tokens))
        ac = rl_types.TokensWithLogprobs(
            tokens=list(tr.action_tokens),
            maybe_logprobs=[float(x) for x in tr.action_logprobs],
            stop_reason=tr.stop_reason,
            sequence_id=tr.sequence_id,
        )
        transitions.append(
            rl_types.Transition(
                ob=ob,
                ac=ac,
                reward=0.0,
                episode_done=(idx == len(turns) - 1),
            )
        )
    traj = rl_types.Trajectory(transitions=transitions, final_ob=tinker.ModelInput.empty())
    raw_datums = data_processing.trajectory_to_data(
        traj,
        traj_advantage=float(advantage),
        include_provenance=include_provenance,
    )
    # Strip "mask" just like tinker_cookbook.rl.train._remove_mask before forward_backward.
    clean_datums = [
        dataclasses.replace(
            d,
            loss_fn_inputs={k: v for k, v in d.loss_fn_inputs.items() if k != "mask"},
        )
        for d in raw_datums
    ]
    return clean_datums


SPECIAL_TOKEN_RE = re.compile(r"<\|[a-zA-Z0-9_]+\|>")


def decode_assistant_message(renderer: Any, tokens: Sequence[int]) -> str:
    """Extract clean assistant text from TmlV0Renderer.parse_response(tokens)."""
    msg, _term = renderer.parse_response(list(tokens))
    content = msg.get("content", "") if isinstance(msg, dict) else str(msg)
    if isinstance(content, list):
        text_parts: list[str] = []
        for part in content:
            if isinstance(part, str):
                text_parts.append(part)
            elif isinstance(part, dict) and part.get("type") in ("text", None) and part.get("text"):
                text_parts.append(str(part["text"]))
        text = "\n".join(text_parts)
    else:
        text = str(content)
    return SPECIAL_TOKEN_RE.sub("", text).strip()


# --- Rollout Execution & Training Loop ---------------------------------------


@dataclass
class RolloutResult:
    task_id: str
    turns: list[TurnRecord]
    outcomes: list[StepOutcome]
    final_reward: float
    prefill_uncached_tokens: int
    prefill_cached_tokens: int
    sample_tokens: int


def run_task_group_rollouts(
    *,
    task: LoftRLTask,
    sampler: Any,
    renderer: Any,
    tinker_mod: Any,
    group_size: int,
    max_turns: int,
    max_tokens: int,
    temperature: float,
    effort: float,
    enable_render: bool,
    check_timeout_s: float,
    repo_root: Path,
    allow_docs_tool: bool = False,
) -> list[RolloutResult]:
    """Execute `group_size` parallel multi-turn episodes for one task.

    Turn 0 issues a single batched `sampler.sample(..., num_samples=group_size)`
    call to maximize Tinker prefix caching across the group.
    """
    stop_seqs = renderer.get_stop_sequences()
    sampling_params = tinker_mod.SamplingParams(
        max_tokens=max_tokens,
        temperature=temperature,
        stop=stop_seqs,
    )

    envs = [
        LoftRLEnv(
            task=task,
            repo_root=repo_root,
            max_turns=max_turns,
            enable_render=enable_render,
            check_timeout_s=check_timeout_s,
            system_prompt=COMPOSED_NEON_ASTRA_SYSTEM,
            allow_docs_tool=allow_docs_tool,
        )
        for _ in range(group_size)
    ]
    turns_per_rollout: list[list[TurnRecord]] = [[] for _ in range(group_size)]
    outcomes_per_rollout: list[list[StepOutcome]] = [[] for _ in range(group_size)]
    prefill_uncached = [0] * group_size
    prefill_cached = [0] * group_size
    sample_toks = [0] * group_size

    try:
        init_msgs = [env.reset() for env in envs]
        t0_prompt = renderer.build_generation_prompt(init_msgs[0], effort=effort)
        t0_prompt_ints = t0_prompt.to_ints()

        t0_resp = sampler.sample(
            t0_prompt,
            num_samples=group_size,
            sampling_params=sampling_params,
        ).result()

        # Attribute prompt cache hits across the group
        total_t0_prompt = len(t0_prompt_ints) * group_size
        t0_hits = min(total_t0_prompt, int(getattr(t0_resp, "prompt_cache_hit_tokens", 0) or 0))
        t0_miss = total_t0_prompt - t0_hits

        for i, seq in enumerate(t0_resp.sequences):
            toks = list(seq.tokens)
            lps = [float(x) for x in (seq.logprobs or [0.0] * len(toks))]
            turns_per_rollout[i].append(
                TurnRecord(
                    prompt_tokens=list(t0_prompt_ints),
                    action_tokens=toks,
                    action_logprobs=lps,
                    stop_reason=str(getattr(seq, "stop_reason", "stop")),
                    sequence_id=getattr(seq, "sequence_id", None),
                )
            )
            sample_toks[i] += len(toks)
            prefill_cached[i] += t0_hits // group_size
            prefill_uncached[i] += t0_miss // group_size + (t0_miss % group_size if i == 0 else 0)

            asst_text = decode_assistant_message(renderer, toks)
            outcome = envs[i].step(asst_text)
            outcomes_per_rollout[i].append(outcome)

        # Follow-up turns for incomplete episodes
        for _turn in range(1, max_turns):
            active_indices = [i for i in range(group_size) if not outcomes_per_rollout[i][-1].done]
            if not active_indices:
                break
            futures = []
            prompts_by_idx: dict[int, list[int]] = {}
            for i in active_indices:
                pmi = renderer.build_generation_prompt(envs[i].messages, effort=effort)
                prompts_by_idx[i] = pmi.to_ints()
                futures.append(
                    (
                        i,
                        sampler.sample(
                            pmi,
                            num_samples=1,
                            sampling_params=sampling_params,
                        ),
                    )
                )
            for i, fut in futures:
                resp = fut.result()
                seq = resp.sequences[0]
                toks = list(seq.tokens)
                lps = [float(x) for x in (seq.logprobs or [0.0] * len(toks))]
                p_ints = prompts_by_idx[i]
                hits = min(len(p_ints), int(getattr(resp, "prompt_cache_hit_tokens", 0) or 0))
                prefill_cached[i] += hits
                prefill_uncached[i] += len(p_ints) - hits
                sample_toks[i] += len(toks)
                turns_per_rollout[i].append(
                    TurnRecord(
                        prompt_tokens=p_ints,
                        action_tokens=toks,
                        action_logprobs=lps,
                        stop_reason=str(getattr(seq, "stop_reason", "stop")),
                        sequence_id=getattr(seq, "sequence_id", None),
                    )
                )
                asst_text = decode_assistant_message(renderer, toks)
                outcome = envs[i].step(asst_text)
                outcomes_per_rollout[i].append(outcome)

        results: list[RolloutResult] = []
        for i in range(group_size):
            final_r = outcomes_per_rollout[i][-1].reward if outcomes_per_rollout[i] else 0.0
            results.append(
                RolloutResult(
                    task_id=task.task_id,
                    turns=turns_per_rollout[i],
                    outcomes=outcomes_per_rollout[i],
                    final_reward=final_r,
                    prefill_uncached_tokens=prefill_uncached[i],
                    prefill_cached_tokens=prefill_cached[i],
                    sample_tokens=sample_toks[i],
                )
            )
        return results
    finally:
        for env in envs:
            env.close()


@dataclass
class RunConfig:
    preset: str
    model: str
    loss_fn: str
    tasks_path: Path
    out_dir: Path
    init_checkpoint: str | None
    steps: int
    tasks_per_step: int
    group_size: int
    max_turns: int
    max_tokens: int
    temperature: float
    learning_rate: float
    lora_rank: int
    effort: float
    enable_render: bool
    check_timeout_s: float
    budget_usd: float
    save_every: int
    seed: int
    optimizer: str = "dimuon"
    docs_mode: str = "both"
    execute: bool = False
    allow_paid: bool = False


def resolve_config(args: argparse.Namespace) -> RunConfig:
    base = dict(PRESETS[args.preset])
    model = args.model or base["model"]
    loss_fn = args.loss_fn or base["loss_fn"]
    if loss_fn not in VALID_LOSS_FNS:
        raise SystemExit(f"Unsupported --loss-fn {loss_fn!r}; choose from {VALID_LOSS_FNS}")
    optimizer = str(getattr(args, "optimizer", "dimuon") or "dimuon")
    if optimizer not in VALID_OPTIMIZERS:
        raise SystemExit(f"Unsupported --optimizer {optimizer!r}; choose from {VALID_OPTIMIZERS}")
    docs_mode = str(getattr(args, "docs_mode", "both") or "both")
    if docs_mode not in VALID_DOCS_MODES:
        raise SystemExit(f"Unsupported --docs-mode {docs_mode!r}; choose from {VALID_DOCS_MODES}")
    learning_rate = (
        float(args.lr)
        if args.lr is not None
        else default_lr_for_optimizer(optimizer, preset=args.preset)
    )
    return RunConfig(
        preset=args.preset,
        model=model,
        loss_fn=loss_fn,
        tasks_path=Path(args.tasks),
        out_dir=Path(args.out_dir),
        init_checkpoint=args.init_checkpoint,
        steps=args.steps if args.steps is not None else int(base["steps"]),
        tasks_per_step=args.tasks_per_step if args.tasks_per_step is not None else int(base["tasks_per_step"]),
        group_size=args.group_size if args.group_size is not None else int(base["group_size"]),
        max_turns=args.max_turns if args.max_turns is not None else int(base["max_turns"]),
        max_tokens=args.max_tokens if args.max_tokens is not None else int(base["max_tokens"]),
        temperature=args.temperature if args.temperature is not None else float(base["temperature"]),
        learning_rate=learning_rate,
        lora_rank=args.lora_rank if args.lora_rank is not None else int(base["lora_rank"]),
        effort=args.effort if args.effort is not None else float(base["effort"]),
        enable_render=bool(args.render),
        check_timeout_s=float(args.check_timeout),
        budget_usd=args.budget_usd if args.budget_usd is not None else float(base["budget_usd"]),
        save_every=args.save_every if args.save_every is not None else int(base["save_every"]),
        seed=int(args.seed),
        optimizer=optimizer,
        docs_mode=docs_mode,
        execute=bool(getattr(args, "execute", False)),
        allow_paid=bool(getattr(args, "allow_paid", False)),
    )


def build_plan_report(cfg: RunConfig) -> dict[str, Any]:
    tasks = load_rl_tasks(cfg.tasks_path)
    families: dict[str, int] = {}
    motion_tasks = 0
    seeded_tasks = 0
    for t in tasks:
        families[t.family] = families.get(t.family, 0) + 1
        if t.video_motion:
            motion_tasks += 1
        if t.seed_scene:
            seeded_tasks += 1

    cost = estimate_run_cost(
        model=cfg.model,
        steps=cfg.steps,
        tasks_per_step=cfg.tasks_per_step,
        group_size=cfg.group_size,
        max_turns=cfg.max_turns,
        max_tokens=cfg.max_tokens,
    )
    requires_allow_paid = cost["worst_case"]["estimated_usd"] > 0.0
    within_budget = cost["expected"]["estimated_usd"] <= cfg.budget_usd + 1e-9

    return {
        "schema_version": "loft.inkling.rl.plan.v1",
        "preset": cfg.preset,
        "model": cfg.model,
        "init_checkpoint": cfg.init_checkpoint,
        "loss_fn": cfg.loss_fn,
        "optimizer": cfg.optimizer,
        "docs_mode": cfg.docs_mode,
        "system_prompt_chars": len(COMPOSED_NEON_ASTRA_SYSTEM),
        "effort": cfg.effort,
        "lora_rank": cfg.lora_rank,
        "learning_rate": cfg.learning_rate,
        "temperature": cfg.temperature,
        "enable_render": cfg.enable_render,
        "tasks": {
            "path": str(cfg.tasks_path),
            "total": len(tasks),
            "seeded": seeded_tasks,
            "from_scratch_cinematics": len(tasks) - seeded_tasks,
            "video_motion": motion_tasks,
            "by_family": families,
        },
        "cost_estimate": cost,
        "guards": {
            "budget_cap_usd": cfg.budget_usd,
            "expected_within_budget": within_budget,
            "requires_allow_paid": requires_allow_paid,
            "requires_execute_flag": True,
        },
    }


def cmd_plan(cfg: RunConfig) -> int:
    report = build_plan_report(cfg)
    print(json.dumps(report, indent=2))
    return 0


def cmd_train(cfg: RunConfig) -> int:
    if not cfg.execute:
        raise SystemExit(
            "Refusing to start live Tinker RL training without --execute.\n"
            "Run `plan` first to inspect costs, then pass `--execute` (and `--allow-paid` if cost > $0)."
        )

    plan = build_plan_report(cfg)
    cost = plan["cost_estimate"]
    wc_step_usd = float(cost["worst_case"]["per_step_usd"])
    exp_total_usd = float(cost["expected"]["estimated_usd"])

    if cost["worst_case"]["estimated_usd"] > 0.0 and not cfg.allow_paid:
        raise SystemExit(
            f"Refusing paid RL run (model={cfg.model}, expected=${exp_total_usd:.4f}, "
            f"worst_case=${cost['worst_case']['estimated_usd']:.4f}) without --allow-paid."
        )

    cfg.out_dir.mkdir(parents=True, exist_ok=True)
    (cfg.out_dir / "plan.json").write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")

    ledger = BudgetLedger(
        ledger_path=cfg.out_dir / "budget.jsonl",
        max_budget_usd=cfg.budget_usd,
        allow_paid=cfg.allow_paid,
    )
    # Pre-flight check for the first step before touching Tinker network APIs
    ledger.check_pre_submission(wc_step_usd, label="preflight_step_0")

    tasks = load_rl_tasks(cfg.tasks_path)
    if not tasks:
        raise SystemExit(f"No RL tasks loaded from {cfg.tasks_path}")

    tinker, _torch, model_info, renderers, tokenizer_utils, _dp, _rlt = _import_tinker_stack()

    renderer_name = model_info.get_recommended_renderer_name(cfg.model)
    tokenizer = tokenizer_utils.get_tokenizer(cfg.model)
    renderer = renderers.get_renderer(renderer_name, tokenizer)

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

    opt_cfg = build_optimizer_config(cfg.optimizer, tinker_types=tinker.types)
    service = tinker.ServiceClient()
    if cfg.init_checkpoint:
        training_client = service.create_training_client_from_state(
            cfg.init_checkpoint,
            base_model=cfg.model,
            optimizer=opt_cfg,
        ).result()
    else:
        training_client = service.create_lora_training_client(
            base_model=cfg.model,
            rank=cfg.lora_rank,
            optimizer=opt_cfg,
        ).result()

    rng = random.Random(cfg.seed)
    metrics_path = cfg.out_dir / "metrics.jsonl"
    ckpts_path = cfg.out_dir / "checkpoints.jsonl"

    for step in range(1, cfg.steps + 1):
        step_t0 = time.monotonic()
        ledger.check_pre_submission(wc_step_usd, label=f"step_{step}")

        step_tasks = [rng.choice(tasks) for _ in range(cfg.tasks_per_step)]
        sampler = training_client.save_weights_and_get_sampling_client().result()

        raw_groups: list[list[RolloutResult]] = []
        for t_idx, task in enumerate(step_tasks):
            allow_docs = (
                True if cfg.docs_mode == "open"
                else (False if cfg.docs_mode == "closed" else ((step + t_idx) % 2 == 0))
            )
            grp = run_task_group_rollouts(
                task=task,
                sampler=sampler,
                renderer=renderer,
                tinker_mod=tinker,
                group_size=cfg.group_size,
                max_turns=cfg.max_turns,
                max_tokens=cfg.max_tokens,
                temperature=cfg.temperature,
                effort=cfg.effort,
                enable_render=cfg.enable_render,
                check_timeout_s=cfg.check_timeout_s,
                repo_root=REPO_ROOT,
                allow_docs_tool=allow_docs,
            )
            raw_groups.append(grp)

        kept_groups, skipped_constant = filter_constant_reward_groups(
            raw_groups,
            rewards_fn=lambda g: [r.final_reward for r in g],
        )

        datums: list[Any] = []
        train_tokens = 0
        include_prov = cfg.loss_fn == "stable_reinforce"
        for grp in kept_groups:
            rewards = [r.final_reward for r in grp]
            advs = compute_group_advantages(rewards)
            for rollout, adv in zip(grp, advs):
                if abs(adv) < 1e-12:
                    continue
                d_list = build_tinker_datums(
                    rollout.turns,
                    advantage=adv,
                    include_provenance=include_prov,
                )
                for d in d_list:
                    train_tokens += int(d.model_input.length)
                datums.extend(d_list)

        fwd_loss = None
        if datums:
            optim_params = build_optim_params(
                cfg.optimizer,
                learning_rate=cfg.learning_rate,
                tinker_types=tinker.types,
            )
            # Submit forward_backward and optim_step back-to-back before awaiting
            # either future so Tinker schedules both in 1 single clock cycle.
            fb_fut = training_client.forward_backward(datums, cfg.loss_fn)
            opt_fut = training_client.optim_step(optim_params)
            fwd_out = fb_fut.result()
            opt_fut.result()
            fwd_metrics = getattr(fwd_out, "metrics", None)
            if isinstance(fwd_metrics, dict):
                fwd_loss = fwd_metrics.get("loss:sum") or fwd_metrics.get("loss")

        all_rollouts = [r for grp in raw_groups for r in grp]
        prefill_unc = sum(r.prefill_uncached_tokens for r in all_rollouts)
        prefill_cac = sum(r.prefill_cached_tokens for r in all_rollouts)
        sample_tok = sum(r.sample_tokens for r in all_rollouts)
        actual_usd = compute_token_cost_usd(
            cfg.model, prefill_unc, prefill_cac, sample_tok, train_tokens
        )
        ledger.record(
            step=step,
            event="rl_step",
            model=cfg.model,
            estimated_usd=wc_step_usd,
            actual_usd=actual_usd,
            tokens={
                "prefill_uncached": prefill_unc,
                "prefill_cached": prefill_cac,
                "sample": sample_tok,
                "train": train_tokens,
            },
        )

        rewards_all = [r.final_reward for r in all_rollouts]
        compile_rate = (
            sum(1 for r in all_rollouts if r.outcomes and r.outcomes[-1].breakdown.compile_pass)
            / max(1, len(all_rollouts))
        )
        step_metrics = {
            "step": step,
            "elapsed_s": round(time.monotonic() - step_t0, 2),
            "mean_reward": round(sum(rewards_all) / max(1, len(rewards_all)), 4),
            "max_reward": round(max(rewards_all) if rewards_all else 0.0, 4),
            "min_reward": round(min(rewards_all) if rewards_all else 0.0, 4),
            "compile_pass_rate": round(compile_rate, 4),
            "kept_groups": len(kept_groups),
            "skipped_constant_groups": skipped_constant,
            "datums": len(datums),
            "loss": fwd_loss,
            "step_usd": round(actual_usd, 6),
            "cumulative_usd": round(ledger.spent_usd, 6),
        }
        with metrics_path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(step_metrics) + "\n")
        print(json.dumps(step_metrics), flush=True)

        if step % cfg.save_every == 0 or step == cfg.steps:
            ckpt_name = f"loft_rl_{cfg.preset}_step_{step:04d}"
            meta_payload = stringify_user_metadata(
                {
                    "preset": cfg.preset,
                    "model": cfg.model,
                    "loss_fn": cfg.loss_fn,
                    "optimizer": cfg.optimizer,
                    "docs_mode": cfg.docs_mode,
                    "step": step,
                    "mean_reward": f"{step_metrics['mean_reward']:.4f}",
                    "compile_pass_rate": f"{step_metrics['compile_pass_rate']:.4f}",
                }
            )
            state_resp = training_client.save_state(
                name=ckpt_name,
                user_metadata=meta_payload,
            ).result()
            sampler_resp = training_client.save_weights_for_sampler(
                name=f"{ckpt_name}_sampler",
                user_metadata=meta_payload,
            ).result()
            ckpt_row = {
                "step": step,
                "name": ckpt_name,
                "optimizer": cfg.optimizer,
                "state_path": getattr(state_resp, "path", str(state_resp)),
                "sampler_path": getattr(sampler_resp, "path", str(sampler_resp)),
            }
            with ckpts_path.open("a", encoding="utf-8") as fh:
                fh.write(json.dumps(ckpt_row) + "\n")

    return 0


# --- CLI ---------------------------------------------------------------------


def _add_common_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--preset", choices=sorted(PRESETS.keys()), default="smoke-free")
    p.add_argument("--tasks", type=Path, default=DEFAULT_TASKS_PATH)
    p.add_argument("--out-dir", type=Path, default=REPO_ROOT / "out" / "rl" / "loft_rl_run")
    p.add_argument("--init-checkpoint", type=str, default=None,
                   help="Stage 1 SFT LoRA checkpoint path (tinker://...) to initialize RL from")
    p.add_argument("--model", type=str, default=None)
    p.add_argument("--loss-fn", type=str, choices=VALID_LOSS_FNS, default=None)
    p.add_argument("--optimizer", type=str, choices=VALID_OPTIMIZERS, default="dimuon",
                   help="Tinker optimizer: dimuon (default; recommended for RL after SFT) or adamw")
    p.add_argument("--steps", type=int, default=None)
    p.add_argument("--tasks-per-step", type=int, default=None)
    p.add_argument("--group-size", type=int, default=None)
    p.add_argument("--max-turns", type=int, default=None)
    p.add_argument("--max-tokens", type=int, default=None)
    p.add_argument("--temperature", type=float, default=None)
    p.add_argument("--lr", type=float, default=None,
                   help="Learning rate override (default: dimuon=5e-4, adamw=1.5e-5; smoke-free: 2e-4 / 2e-5)")
    p.add_argument("--lora-rank", type=int, default=None)
    p.add_argument("--effort", type=float, default=None)
    p.add_argument("--render", action="store_true", default=False,
                   help="Opt-in local GPU render + visual judge (default False: fast CPU check-only RL)")
    p.add_argument("--docs-mode", choices=VALID_DOCS_MODES, default="both",
                   help="Allow read-only <cmd>loft docs/context</cmd> tool (both=50/50 open+closed)")
    p.add_argument("--check-timeout", type=float, default=30.0)
    p.add_argument("--budget-usd", type=float, default=None)
    p.add_argument("--save-every", type=int, default=None)
    p.add_argument("--seed", type=int, default=42)


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description="Loft-Seeded Multi-Turn RL Trainer (Tinker GRPO/CISPO)")
    sub = ap.add_subparsers(dest="command", required=True)

    p_plan = sub.add_parser("plan", help="Dry-run cost & configuration plan (zero network calls)")
    _add_common_args(p_plan)

    p_train = sub.add_parser("train", help="Run Tinker RL training loop")
    _add_common_args(p_train)
    p_train.add_argument("--execute", action="store_true", default=False,
                         help="Required explicit confirmation to contact Tinker APIs")
    p_train.add_argument("--allow-paid", action="store_true", default=False,
                         help="Required when worst-case estimated run cost > $0.00")
    return ap


def main(argv: Sequence[str] | None = None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    cfg = resolve_config(args)
    if args.command == "plan":
        return cmd_plan(cfg)
    if args.command == "train":
        return cmd_train(cfg)
    return 2


if __name__ == "__main__":
    sys.exit(main())
