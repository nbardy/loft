#!/usr/bin/env -S uv run --no-project python
"""Attach structured human/critic feedback and hindsight training conditions to Loft rollout traces.

Updates <study_dir>/trace_metadata.json (human_eval + feedback_history), writes
<study_dir>/training_condition.json (ready for critique-conditioned / HER rollout
training), and appends a human-readable entry to <study_dir>/FEEDBACK.md.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import sys


VALID_VERDICTS = ("gold_exemplar", "pass", "partial_needs_refinement", "fail_regression")


def build_conditioning_prefix(verdict: str, score: float | None, strengths: list[str], failures: list[str], summary: str) -> str:
    """Format a deterministic hindsight conditioning prompt for training on both failed and gold traces."""
    score_str = f" ({score:.1f}/10)" if score is not None else ""
    if verdict == "gold_exemplar":
        pts = "; ".join(strengths) if strengths else summary
        return f"[QUALITY: GOLD EXEMPLAR{score_str}] This rollout nails the target: {pts}."
    if verdict == "pass":
        pts = "; ".join(strengths) if strengths else summary
        return f"[QUALITY: PASS{score_str}] Acceptable baseline: {pts}."
    issues = "; ".join(failures) if failures else summary
    good = f" Strengths retained: {'; '.join(strengths)}." if strengths else ""
    label = "FAIL / REGRESSION" if verdict == "fail_regression" else "PARTIAL — NEEDS REFINEMENT"
    return f"[QUALITY: {label}{score_str}] This rollout is not yet at target and suffers from: {issues}.{good}"


def attach_feedback(
    study_dir: Path,
    verdict: str,
    summary: str,
    score: float | None = None,
    strengths: list[str] | None = None,
    failures: list[str] | None = None,
    failure_tags: list[str] | None = None,
    strength_tags: list[str] | None = None,
    next_action: str = "",
    reviewer: str = "owner",
    train_include: bool = True,
) -> dict:
    meta_path = study_dir / "trace_metadata.json"
    if not meta_path.is_file():
        raise FileNotFoundError(f"Missing {meta_path}")

    meta = json.loads(meta_path.read_text())
    strengths = strengths or []
    failures = failures or []
    failure_tags = failure_tags or []
    strength_tags = strength_tags or []
    ts = datetime.now(timezone.utc).isoformat()

    conditioning = build_conditioning_prefix(verdict, score, strengths, failures, summary)
    entry = {
        "timestamp_utc": ts,
        "reviewer": reviewer,
        "verdict": verdict,
        "score": score,
        "train_include": train_include,
        "summary": summary,
        "strengths": strengths,
        "failures": failures,
        "strength_tags": strength_tags,
        "failure_tags": failure_tags,
        "next_action": next_action,
        "conditioning_prefix": conditioning,
    }

    meta.setdefault("feedback_history", []).append(entry)
    meta["human_eval"] = {
        "score": score,
        "pairwise_rank": meta.get("human_eval", {}).get("pairwise_rank"),
        "verdict": verdict,
        "train_include": train_include,
        "strength_tags": strength_tags,
        "failure_tags": failure_tags,
        "notes": summary,
        "conditioning_prefix": conditioning,
        "next_action": next_action,
        "updated_utc": ts,
    }
    meta_path.write_text(json.dumps(meta, indent=2) + "\n")

    training_record = {
        "schema_version": "loft.rollout.training_condition.v1",
        "spec_id": meta["spec_id"],
        "run_id": meta["run_id"],
        "study_id": meta["study_id"],
        "model": meta["model"],
        "verdict": verdict,
        "score": score,
        "train_include": train_include,
        "conditioning_prefix": conditioning,
        "strength_tags": strength_tags,
        "failure_tags": failure_tags,
        "agent_trace": meta.get("agent_trace") or meta.get("codex", {}),
        "git": meta.get("git", {}),
        "notes_md": meta.get("notes_md"),
        "renders": meta.get("renders", []),
        "summary": summary,
        "next_action": next_action,
    }
    (study_dir / "training_condition.json").write_text(json.dumps(training_record, indent=2) + "\n")

    fb_md = study_dir / "FEEDBACK.md"
    lines = [
        f"## Feedback ({ts}) — `{verdict}`" + (f" ({score:.1f}/10)" if score is not None else ""),
        f"- **Reviewer:** {reviewer}",
        f"- **Include in training set:** `{train_include}`",
        f"- **Conditioning prefix:** `{conditioning}`",
        f"- **Summary:** {summary}",
    ]
    if strengths:
        lines.append("- **Strengths:** " + "; ".join(strengths))
    if failures:
        lines.append("- **Failures:** " + "; ".join(failures))
    if next_action:
        lines.append(f"- **Next action:** {next_action}")
    lines.append("")
    with fb_md.open("a") as f:
        if fb_md.stat().st_size == 0:
            f.write(f"# Rollout Feedback Log — `{meta['study_id']}`\n\n")
        f.write("\n".join(lines) + "\n")
    return training_record


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("study_dir", type=Path, help="Path to out/rollouts/<spec>/<run>/<study_id>")
    ap.add_argument("--verdict", required=True, choices=VALID_VERDICTS)
    ap.add_argument("--score", type=float)
    ap.add_argument("--summary", required=True)
    ap.add_argument("--strength", action="append", default=[])
    ap.add_argument("--failure", action="append", default=[])
    ap.add_argument("--strength-tag", action="append", default=[])
    ap.add_argument("--failure-tag", action="append", default=[])
    ap.add_argument("--next-action", default="")
    ap.add_argument("--reviewer", default="owner")
    ap.add_argument("--exclude-train", action="store_true")
    args = ap.parse_args()

    rec = attach_feedback(
        args.study_dir,
        verdict=args.verdict,
        summary=args.summary,
        score=args.score,
        strengths=args.strength,
        failures=args.failure,
        failure_tags=args.failure_tag,
        strength_tags=args.strength_tag,
        next_action=args.next_action,
        reviewer=args.reviewer,
        train_include=not args.exclude_train,
    )
    print(json.dumps({
        "study_id": rec["study_id"],
        "verdict": rec["verdict"],
        "score": rec["score"],
        "conditioning_prefix": rec["conditioning_prefix"],
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
