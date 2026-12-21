#!/usr/bin/env python3
"""Run multi-turn retry-until-fixed Loft trajectories on Inkling and harvest corrective SFT traces.

Wraps `tools/loft_rl_env.py` (`LoftRLEnv`) against the local `loft check` compiler:
each episode generates a `.loft` scene, runs `loft check`, feeds exact compiler
diagnostics back as `[tool_result]`, and retries up to `--max-turns` until it
compiles and improves the scene.

Outputs:
  - <out-dir>/episodes.jsonl       Full per-episode metrics, turn errors, rewards, derived L
  - <out-dir>/scenes/<id>.loft     Every compiling `.loft` scene generated
  - <out-dir>/sft_corrective.jsonl Corrective multi-turn SFT rows (failed attempts
                                   `train_loss_mask: false`, winning fix `train_loss_mask: true`)
  - <out-dir>/summary.json         Aggregate pass@1, pass@K, turn distribution, and spend
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import sys
import time
from typing import Any

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from loft_rl_env import (  # noqa: E402
    COMPOSED_NEON_ASTRA_SYSTEM,
    DOCS_TOOL_ADDENDUM,
    LoftRLEnv,
    LoftRLTask,
    load_rl_tasks,
)

DEFAULT_MODEL = "thinkingmachines/Inkling-2-Small"
DEFAULT_TASKS = REPO_ROOT / "training/rl/loft_rl_tasks.jsonl"


def _load_tinker_env() -> None:
    if os.environ.get("TINKER_API_KEY"):
        return
    for env_path in (REPO_ROOT / ".env", Path.home() / ".env", Path.home() / "git/creative/.env"):
        if env_path.is_file():
            for raw in env_path.read_text(encoding="utf-8").splitlines():
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() == "TINKER_API_KEY" and not os.environ.get("TINKER_API_KEY"):
                    os.environ["TINKER_API_KEY"] = v.strip().strip('"').strip("'")


def _extract_text(parsed_msg: Any) -> str:
    if isinstance(parsed_msg, dict):
        content = parsed_msg.get("content", "")
    else:
        content = getattr(parsed_msg, "content", "")
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts: list[str] = []
        for item in content:
            if isinstance(item, dict) and item.get("type") == "text":
                parts.append(str(item.get("text", "")))
            elif isinstance(item, str):
                parts.append(item)
        return "\n".join(parts)
    return str(content)


def _select_diverse_tasks(tasks: list[LoftRLTask], count: int) -> list[LoftRLTask]:
    by_fam: dict[str, list[LoftRLTask]] = {}
    for t in tasks:
        by_fam.setdefault(t.family, []).append(t)
    fams = sorted(by_fam.keys())
    out: list[LoftRLTask] = []
    idx = 0
    while len(out) < min(count, len(tasks)):
        added = False
        for fam in fams:
            bucket = by_fam[fam]
            if idx < len(bucket) and len(out) < count:
                out.append(bucket[idx])
                added = True
        if not added:
            break
        idx += 1
    return out


def run_single_episode(
    task: LoftRLTask,
    *,
    sampler: Any,
    renderer: Any,
    tinker_mod: Any,
    max_turns: int,
    max_tokens: int,
    temperature: float,
    effort: float,
    seed: int,
    scenes_dir: Path,
    system_prompt: str = COMPOSED_NEON_ASTRA_SYSTEM,
    allow_docs_tool: bool = False,
    tag_model: str | None = None,
    sft_system_override: str | None = None,
) -> tuple[dict[str, Any], dict[str, Any] | None]:
    t0 = time.monotonic()
    stop_seqs = renderer.get_stop_sequences()
    turns_log: list[dict[str, Any]] = []
    prompt_tokens_total = 0
    output_tokens_total = 0
    best_code: str | None = None
    best_reward = -1.0
    compiled_turn: int | None = None
    final_compiled = False
    final_max_l: float | None = None
    docs_calls = 0
    sft_messages: list[dict[str, Any]] = []

    with LoftRLEnv(
        task,
        repo_root=REPO_ROOT,
        max_turns=max_turns,
        enable_render=False,
        check_timeout_s=30.0,
        system_prompt=system_prompt,
        allow_docs_tool=allow_docs_tool,
    ) as env:
        messages = env.reset()
        for m in messages:
            if m["role"] == "system" and sft_system_override:
                sft_messages.append({"role": "system", "content": sft_system_override})
            else:
                sft_messages.append({"role": m["role"], "content": m["content"]})

        for turn_idx in range(1, max_turns + 1):
            prompt = renderer.build_generation_prompt(messages, effort=effort)
            prompt_tokens_total += prompt.length
            sample_res = sampler.sample(
                prompt,
                num_samples=1,
                sampling_params=tinker_mod.SamplingParams(
                    max_tokens=max_tokens,
                    temperature=temperature,
                    seed=seed + turn_idx,
                    stop=stop_seqs,
                ),
            ).result()
            seq = sample_res.sequences[0]
            out_tokens = list(seq.tokens)
            output_tokens_total += len(out_tokens)
            parsed_msg, termination = renderer.parse_response(out_tokens)
            assistant_text = _extract_text(parsed_msg).strip()
            if not assistant_text:
                assistant_text = renderer.tokenizer.decode(out_tokens).strip()

            outcome = env.step(assistant_text)
            bd = outcome.breakdown
            chk = outcome.check_result
            if bd.format_source == "docs_cmd":
                docs_calls += 1
            err_line = ""
            if chk and not chk.passed:
                err_lines = (chk.error_summary or chk.stderr or chk.stdout or "").strip().splitlines()
                err_line = err_lines[0][:140] if err_lines else "compile_failed"
            elif not outcome.extracted_files and bd.format_source != "docs_cmd":
                err_line = "no_loft_file_extracted"

            if bd.compile_pass and compiled_turn is None:
                compiled_turn = turn_idx
            if outcome.reward > best_reward and outcome.extracted_files:
                best_reward = outcome.reward
                loft_files = [v for k, v in outcome.extracted_files.items() if k.endswith(".loft")]
                if loft_files:
                    best_code = loft_files[0]

            final_compiled = bd.compile_pass
            final_max_l = chk.max_lipschitz if chk else None

            turns_log.append(
                {
                    "turn": turn_idx,
                    "format_source": bd.format_source,
                    "output_tokens": len(out_tokens),
                    "termination": str(termination),
                    "compile_pass": bd.compile_pass,
                    "anti_cheat_copy": bd.anti_cheat_copy,
                    "reward": round(outcome.reward, 4),
                    "max_L": final_max_l,
                    "error": err_line,
                }
            )

            # Tag assistant message for corrective SFT: docs lookup and winning compiled fix get mask=1
            is_docs_turn = bd.format_source == "docs_cmd"
            is_good_turn = bool(bd.compile_pass and not bd.anti_cheat_copy)
            sft_messages.append(
                {
                    "role": "assistant",
                    "content": assistant_text,
                    "train_loss_mask": is_good_turn or is_docs_turn,
                    "quality_tier": (
                        "gold_verified_compile"
                        if is_good_turn
                        else ("docs_lookup" if is_docs_turn else "draft_compile_error")
                    ),
                }
            )

            if outcome.done or is_good_turn:
                break

            messages = list(messages) + [
                {"role": "assistant", "content": assistant_text},
                {"role": "user", "content": outcome.feedback_text},
            ]
            sft_messages.append({"role": "user", "content": outcome.feedback_text})

    if final_compiled and best_code:
        scenes_dir.mkdir(parents=True, exist_ok=True)
        (scenes_dir / f"{task.task_id}.loft").write_text(best_code, encoding="utf-8")

    # Cost estimate at Inkling-2-Small pricing ($0.30/1M prefill, $1.00/1M output)
    est_usd = (prompt_tokens_total * 0.30 + output_tokens_total * 1.00) / 1e6
    episode_rec = {
        "task_id": task.task_id,
        "family": task.family,
        "allow_docs_tool": allow_docs_tool,
        "docs_calls": docs_calls,
        "turns_used": len(turns_log),
        "compiled_turn": compiled_turn,
        "final_compiled": final_compiled,
        "best_reward": round(best_reward, 4) if best_reward >= 0 else 0.0,
        "max_L": final_max_l,
        "prompt_tokens": prompt_tokens_total,
        "output_tokens": output_tokens_total,
        "est_usd": round(est_usd, 5),
        "elapsed_s": round(time.monotonic() - t0, 2),
        "turns": turns_log,
    }

    corrective_row: dict[str, Any] | None = None
    has_any_asst = any(m.get("role") == "assistant" for m in sft_messages)
    if has_any_asst:
        corrective_row = {
            "id": f"inkling_retry_{task.task_id}",
            "category": "multiturn_loft_compiler_error_recovery",
            "source_model": tag_model or "inkling-2-small",
            "training_eligible": True,
            "quality_label": {
                "final_tier": "gold_verified_compile" if final_compiled else "weak_failed_draft",
                "allow_docs_tool": allow_docs_tool,
                "docs_calls": docs_calls,
                "compiled_turn": compiled_turn,
                "turns_used": len(turns_log),
                "max_L": final_max_l,
            },
            "messages": sft_messages,
        }
    return episode_rec, corrective_row


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--checkpoint", default=None, help="Optional tinker://.../sampler_weights/... path")
    ap.add_argument("--tasks", type=Path, default=DEFAULT_TASKS)
    ap.add_argument("--count", type=int, default=10)
    ap.add_argument("--max-turns", type=int, default=6)
    ap.add_argument("--max-tokens", type=int, default=12288)
    ap.add_argument("--docs-mode", choices=("both", "open", "closed"), default="both",
                    help="Whether episodes allow <cmd>loft docs/context</cmd> lookup (both=50/50 mix)")
    ap.add_argument("--temperature", type=float, default=0.6)
    ap.add_argument("--effort", type=float, default=0.0)
    ap.add_argument("--workers", type=int, default=5)
    ap.add_argument("--seed", type=int, default=3407)
    ap.add_argument("--tag-model", default=None, help="Model tag stamped onto exported SFT rows")
    ap.add_argument(
        "--sft-system-prefix",
        default=None,
        help="Optional persona description prepended to system prompt in exported SFT rows (e.g. negative-contrast Inkling Mini persona)",
    )
    ap.add_argument("--keep-failed-as-negative", action="store_true",
                    help="Also emit full trajectories with train_loss_mask=true on all assistant turns when tagged with a negative contrast persona")
    ap.add_argument("--out-dir", type=Path, required=True)
    args = ap.parse_args()

    _load_tinker_env()
    import tinker
    from tinker_cookbook import model_info
    from tinker_cookbook.renderers import get_renderer
    from tinker_cookbook.tokenizer_utils import get_tokenizer

    all_tasks = load_rl_tasks(args.tasks)
    selected = _select_diverse_tasks(all_tasks, args.count)
    args.out_dir.mkdir(parents=True, exist_ok=True)
    scenes_dir = args.out_dir / "scenes"

    renderer_name = model_info.get_recommended_renderer_name(args.model)
    renderer = get_renderer(renderer_name, get_tokenizer(args.model))

    service = tinker.ServiceClient(display_name=f"loft-retry-harvest-{args.out_dir.name}")
    client_kwargs = {"model_path": args.checkpoint} if args.checkpoint else {"base_model": args.model}
    sampler = service.create_sampling_client(**client_kwargs).result()

    episodes: list[dict[str, Any]] = []
    corrective_rows: list[dict[str, Any]] = []
    try:
        with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
            futs = {}
            for i, task in enumerate(selected):
                allow_docs = (
                    True if args.docs_mode == "open"
                    else (False if args.docs_mode == "closed" else (i % 2 == 0))
                )
                base_sys = (
                    COMPOSED_NEON_ASTRA_SYSTEM + (DOCS_TOOL_ADDENDUM if allow_docs else "")
                )
                sft_sys_override = (
                    f"{args.sft_system_prefix.strip()}\n\n{base_sys}"
                    if args.sft_system_prefix
                    else None
                )
                futs[
                    pool.submit(
                        run_single_episode,
                        task,
                        sampler=sampler,
                        renderer=renderer,
                        tinker_mod=tinker,
                        max_turns=args.max_turns,
                        max_tokens=args.max_tokens,
                        temperature=args.temperature,
                        effort=args.effort,
                        seed=args.seed + i * 100,
                        scenes_dir=scenes_dir,
                        allow_docs_tool=allow_docs,
                        tag_model=args.tag_model or args.model,
                        sft_system_override=sft_sys_override,
                    )
                ] = task
            for fut in as_completed(futs):
                ep, corr = fut.result()
                episodes.append(ep)
                if corr is not None:
                    if args.keep_failed_as_negative:
                        # Under a quarantined negative-contrast persona (e.g. Inkling Mini),
                        # supervise all turns so the model learns the failure distribution ONLY
                        # under that persona (and contrasts away from it under Neon+Astra).
                        for m in corr["messages"]:
                            if m.get("role") == "assistant":
                                m["train_loss_mask"] = True
                        corrective_rows.append(corr)
                    elif ep["final_compiled"]:
                        corrective_rows.append(corr)
                print(
                    json.dumps(
                        {
                            "task_id": ep["task_id"],
                            "family": ep["family"],
                            "compiled": ep["final_compiled"],
                            "compiled_turn": ep["compiled_turn"],
                            "turns_used": ep["turns_used"],
                            "reward": ep["best_reward"],
                            "max_L": ep["max_L"],
                            "est_usd": ep["est_usd"],
                        }
                    ),
                    flush=True,
                )
    finally:
        service.close("success").result()

    episodes.sort(key=lambda e: e["task_id"])
    with (args.out_dir / "episodes.jsonl").open("w", encoding="utf-8") as fh:
        for e in episodes:
            fh.write(json.dumps(e) + "\n")
    with (args.out_dir / "sft_corrective.jsonl").open("w", encoding="utf-8") as fh:
        for c in corrective_rows:
            fh.write(json.dumps(c) + "\n")

    n = len(episodes)
    pass_at_1 = sum(1 for e in episodes if e["compiled_turn"] == 1)
    pass_at_k = sum(1 for e in episodes if e["final_compiled"])
    recovered = sum(1 for e in episodes if e["final_compiled"] and (e["compiled_turn"] or 0) > 1)
    summary = {
        "completed_at": datetime.now(timezone.utc).isoformat(),
        "model": args.model,
        "checkpoint": args.checkpoint or "base",
        "max_turns": args.max_turns,
        "episodes": n,
        "pass_at_1": pass_at_1,
        "pass_at_k": pass_at_k,
        "recovered_from_error": recovered,
        "corrective_sft_rows": len(corrective_rows),
        "total_est_usd": round(sum(e["est_usd"] for e in episodes), 4),
        "mean_reward": round(sum(e["best_reward"] for e in episodes) / max(1, n), 4),
    }
    (args.out_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print("\n=== SUMMARY ===")
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
