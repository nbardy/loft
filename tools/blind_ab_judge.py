#!/usr/bin/env python3
"""
Loft Blind Pairwise A/B Veto & Part-Swap Photo-Credibility Judge (`tools/blind_ab_judge.py`).

Implements §3D of `05_how_nobody_was_made_and_ines_distillation_secret.md`:
  - Isolated image-only judge sessions (fresh temp staging dir containing ONLY
    opaque copied PNGs; no repo path, no filenames, no key, no project memory).
  - Pluggable backends:
      * `gemini` : `agy --model gemini-4-neon --print --no-server --disable-slash-commands`
      * `astra`  : `codex exec -m gpt-6.3-astra --effort high --sandbox read-only`
                   with explicit instruction to print JSON only and call NO MCP/space tools
      * `mock`   : deterministic callback/JSON-rule backend for unit tests (0 API calls)
  - Randomized A/B side order per ballot + balanced order-reversal consistency checks
    and left/right side-bias reporting.
  - 5-ballot majority decision rule:
      * >=3 votes for candidate -> `candidate_win`
      * >=3 votes for baseline  -> `baseline_win`
      * >=3 explicit ties       -> `tie`
      * otherwise               -> `unresolved` (blocks promotion)
  - **Strict majority-loss veto** (mirroring Nobody's 25-0 revert rule):
      * ANY majority loss in the suite vetoes promotion (`verdict = "VETO"`,
        `vetoed = True`), even if scalar metrics or total wins are high.
      * Passing promotion requires 0 losses, 0 unresolved cells, and >= min_wins
        (default 20/25 on a 25-pair suite, only ties on the remainder).
  - Part-swap 0-100 photo-credibility ballots with key unblinding strictly AFTER
    the frozen vote log digest is recorded, reporting per-region `delta_vs_loft`
    and `delta_vs_sham`.
  - Clean Markdown + JSON report output.

Caveat: repeated calls to AI judges are for screening only; a blind human panel
is required for any 9/10 release claim.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import random
import re
import secrets
import subprocess
import tempfile
from abc import ABC, abstractmethod
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Callable, Mapping, Sequence

try:
    from tools.blind_part_swap import (
        load_and_verify_escrow_key,
        load_rgb_u8,
        save_stripped_png,
        sha256_file,
    )
except ImportError:  # pragma: no cover - direct script execution from tools/
    from blind_part_swap import (  # type: ignore
        load_and_verify_escrow_key,
        load_rgb_u8,
        save_stripped_png,
        sha256_file,
    )


SCHEMA_VERSION = "loft.blind_ab_judge.v1"

PAIRWISE_JSON_SCHEMA: dict[str, Any] = {
    "type": "object",
    "required": ["winner", "reason"],
    "properties": {
        "winner": {"type": "string", "enum": ["A", "B", "tie"]},
        "confidence": {"type": "number", "minimum": 0, "maximum": 100},
        "reason": {"type": "string"},
    },
    "additionalProperties": False,
}

PHOTO_SCORE_JSON_SCHEMA: dict[str, Any] = {
    "type": "object",
    "required": ["photo_score", "reason"],
    "properties": {
        "photo_score": {"type": "number", "minimum": 0, "maximum": 100},
        "reason": {"type": "string"},
        "mentioned_parts": {"type": "array", "items": {"type": "string"}},
    },
    "additionalProperties": False,
}

REASON_PART_KEYWORDS: tuple[str, ...] = (
    "ear",
    "hair",
    "eye",
    "lid",
    "brow",
    "nose",
    "nostril",
    "cheek",
    "forehead",
    "temple",
    "midface",
    "lip",
    "mouth",
    "jaw",
    "chin",
    "neck",
    "skin",
    "pore",
    "wrinkle",
    "crease",
    "fold",
    "seam",
    "edge",
    "light",
    "sheen",
    "wax",
    "plastic",
    "rubber",
)

PAIRWISE_PROMPT = (
    "You are an isolated blind visual judge. Compare Image A and Image B solely on "
    "photographic realism and anatomical credibility (ignore framing differences if any). "
    "Do NOT call any MCP tools, space tools, shell tools, file tools, or web tools. "
    "Do NOT reference any external context. "
    "Inspect ONLY the two attached images and print ONLY one valid JSON object matching:\n"
    '{"winner": "A" | "B" | "tie", "confidence": 0-100, "reason": "concise visual reason"}\n'
    "Use \"tie\" when neither image is clearly more photographic than the other."
)

PHOTO_SCORE_PROMPT = (
    "You are an isolated blind visual judge. Rate how photographically real this single "
    "portrait image looks on a 0-100 scale, where 0 is clearly synthetic/CG/drawn and "
    "100 is indistinguishable from a real photograph. "
    "Do NOT call any MCP tools, space tools, shell tools, file tools, or web tools. "
    "Do NOT reference any external context. "
    "Inspect ONLY the attached image and print ONLY one valid JSON object matching:\n"
    '{"photo_score": 0-100, "reason": "concise visual reason", "mentioned_parts": ["ears", "..."]}'
)


def canonical_sha256(obj: Any) -> str:
    raw = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


# ---------------------------------------------------------------------------
# Strict JSON extraction & response validation
# ---------------------------------------------------------------------------

def extract_json_object(raw_text: str) -> dict[str, Any]:
    """Extract and parse a single JSON object from raw model output (stripping code fences)."""
    text = raw_text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text, flags=re.IGNORECASE)
        text = re.sub(r"\s*```$", "", text).strip()
    try:
        parsed = json.loads(text)
    except json.JSONDecodeError:
        start = text.find("{")
        end = text.rfind("}")
        if start == -1 or end <= start:
            raise ValueError(f"No JSON object found in judge response: {raw_text[:200]!r}")
        parsed = json.loads(text[start : end + 1])
    if not isinstance(parsed, dict):
        raise ValueError(f"Expected JSON object, got {type(parsed).__name__}")
    return parsed


def validate_pairwise_response(data: Mapping[str, Any]) -> dict[str, Any]:
    winner = data.get("winner")
    if winner not in ("A", "B", "tie"):
        raise ValueError(f"Invalid pairwise winner: {winner!r} (expected 'A', 'B', or 'tie')")
    conf_raw = data.get("confidence", 50.0)
    try:
        conf = float(conf_raw)
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Invalid confidence: {conf_raw!r}") from exc
    if not math.isfinite(conf) or conf < 0.0 or conf > 100.0:
        raise ValueError(f"Confidence out of [0, 100]: {conf}")
    reason = str(data.get("reason", "")).strip()
    return {"winner": winner, "confidence": conf, "reason": reason}


def validate_photo_score_response(data: Mapping[str, Any]) -> dict[str, Any]:
    if "photo_score" not in data:
        raise ValueError("Missing 'photo_score' in judge response")
    try:
        score = float(data["photo_score"])
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Invalid photo_score: {data['photo_score']!r}") from exc
    if not math.isfinite(score) or score < 0.0 or score > 100.0:
        raise ValueError(f"photo_score out of [0, 100]: {score}")
    reason = str(data.get("reason", "")).strip()
    parts_raw = data.get("mentioned_parts", [])
    parts = [str(p).strip().lower() for p in parts_raw] if isinstance(parts_raw, list) else []
    return {"photo_score": score, "reason": reason, "mentioned_parts": parts}


# ---------------------------------------------------------------------------
# Isolated staging (zero repo path / filename / metadata leakage)
# ---------------------------------------------------------------------------

def stage_isolated_images(
    image_paths: Sequence[Path],
    staged_names: Sequence[str],
    staging_dir: Path,
) -> list[Path]:
    """Re-encode images from raw RGB pixels into an isolated directory under opaque names (strips all metadata)."""
    if len(image_paths) != len(staged_names):
        raise ValueError("image_paths and staged_names length mismatch")
    staged: list[Path] = []
    for src, name in zip(image_paths, staged_names):
        dst = staging_dir / name
        rgb_u8 = load_rgb_u8(Path(src))
        save_stripped_png(rgb_u8, dst)
        staged.append(dst)
    return staged


# ---------------------------------------------------------------------------
# Pluggable Judge Backends
# ---------------------------------------------------------------------------

class JudgeBackend(ABC):
    name: str
    model: str

    @abstractmethod
    def judge_pairwise(self, img_a: Path, img_b: Path, *, ballot_tag: str) -> dict[str, Any]:
        """Judge isolated opaque image A vs image B; return validated dict."""

    @abstractmethod
    def judge_photo_score(self, img: Path, *, ballot_tag: str) -> dict[str, Any]:
        """Rate isolated opaque image photo-credibility 0-100; return validated dict."""


class MockJudgeBackend(JudgeBackend):
    """Deterministic in-process mock backend for tests (zero subprocess/API calls)."""

    def __init__(
        self,
        *,
        pairwise_fn: Callable[[Path, Path, str], Mapping[str, Any]] | None = None,
        photo_fn: Callable[[Path, str], Mapping[str, Any]] | None = None,
        name: str = "mock",
        model: str = "mock-deterministic-v1",
    ) -> None:
        self.name = name
        self.model = model
        self._pairwise_fn = pairwise_fn
        self._photo_fn = photo_fn

    def judge_pairwise(self, img_a: Path, img_b: Path, *, ballot_tag: str) -> dict[str, Any]:
        if self._pairwise_fn is None:
            return {"winner": "tie", "confidence": 50.0, "reason": "default mock tie"}
        raw = self._pairwise_fn(img_a, img_b, ballot_tag)
        return validate_pairwise_response(raw)

    def judge_photo_score(self, img: Path, *, ballot_tag: str) -> dict[str, Any]:
        if self._photo_fn is None:
            return {"photo_score": 50.0, "reason": "default mock score", "mentioned_parts": []}
        raw = self._photo_fn(img, ballot_tag)
        return validate_photo_score_response(raw)


def build_gemini_command(
    *,
    model: str,
    prompt: str,
    staging_dir: Path,
    json_schema: Mapping[str, Any] | None = None,
) -> list[str]:
    """Build isolated `agy --model gemini-4-neon` command line."""
    cmd = [
        "agy",
        "--model",
        model,
        "--print",
        "--no-server",
        "--disable-slash-commands",
        "--sandbox",
        "--add-dir",
        str(staging_dir),
        "--output-format",
        "text",
    ]
    if json_schema is not None:
        cmd.extend(["--json-schema", json.dumps(json_schema, separators=(",", ":"))])
    cmd.append(prompt)
    return cmd


def build_astra_command(
    *,
    model: str,
    effort: str,
    staging_dir: Path,
    images: Sequence[Path],
    output_message_path: Path,
) -> list[str]:
    """Build isolated `codex exec -m gpt-6.3-astra --effort high --sandbox read-only` command."""
    cmd = [
        "codex",
        "exec",
        "-m",
        model,
        "--effort",
        effort,
        "--sandbox",
        "read-only",
        "--ephemeral",
        "--skip-git-repo-check",
        "--no-read-memories",
        "--no-subagents",
        "--ignore-rules",
        "--cd",
        str(staging_dir),
        "-o",
        str(output_message_path),
    ]
    for img in images:
        cmd.extend(["-i", str(img)])
    # Use '-' so prompt is read strictly from stdin and never eaten by variadic -i.
    cmd.append("-")
    return cmd


class GeminiCLIBackend(JudgeBackend):
    """Runs isolated image-only ballots via `agy --model gemini-4-neon`."""

    def __init__(self, model: str = "gemini-4-neon", timeout_s: float = 180.0) -> None:
        self.name = "gemini"
        self.model = model
        self.timeout_s = timeout_s

    def _run(self, prompt: str, staging_dir: Path, schema: Mapping[str, Any]) -> dict[str, Any]:
        cmd = build_gemini_command(
            model=self.model,
            prompt=prompt,
            staging_dir=staging_dir,
            json_schema=schema,
        )
        proc = subprocess.run(
            cmd,
            cwd=str(staging_dir),
            capture_output=True,
            text=True,
            timeout=self.timeout_s,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"agy failed (rc={proc.returncode}): {proc.stderr.strip()[:300]}"
            )
        return extract_json_object(proc.stdout)

    def judge_pairwise(self, img_a: Path, img_b: Path, *, ballot_tag: str) -> dict[str, Any]:
        prompt = (
            f"{PAIRWISE_PROMPT}\n"
            f"Image A path: {img_a.name}\n"
            f"Image B path: {img_b.name}\n"
        )
        return validate_pairwise_response(
            self._run(prompt, img_a.parent, PAIRWISE_JSON_SCHEMA)
        )

    def judge_photo_score(self, img: Path, *, ballot_tag: str) -> dict[str, Any]:
        prompt = f"{PHOTO_SCORE_PROMPT}\nImage path: {img.name}\n"
        return validate_photo_score_response(
            self._run(prompt, img.parent, PHOTO_SCORE_JSON_SCHEMA)
        )


class AstraCLIBackend(JudgeBackend):
    """Runs isolated image-only ballots via `codex exec -m gpt-6.3-astra --effort high`."""

    def __init__(
        self,
        model: str = "gpt-6.3-astra",
        effort: str = "high",
        timeout_s: float = 180.0,
    ) -> None:
        self.name = "astra"
        self.model = model
        self.effort = effort
        self.timeout_s = timeout_s

    def _run(self, prompt: str, staging_dir: Path, images: Sequence[Path]) -> dict[str, Any]:
        out_msg = staging_dir / "_judge_last_msg.txt"
        strict_prompt = (
            "IMPORTANT: Print ONLY a single raw JSON object. "
            "Call NO MCP tools, NO space tools, NO shell commands, and NO file tools.\n\n"
            + prompt
        )
        cmd = build_astra_command(
            model=self.model,
            effort=self.effort,
            staging_dir=staging_dir,
            images=images,
            output_message_path=out_msg,
        )
        proc = subprocess.run(
            cmd,
            cwd=str(staging_dir),
            input=strict_prompt,
            capture_output=True,
            text=True,
            timeout=self.timeout_s,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"codex exec failed (rc={proc.returncode}): {proc.stderr.strip()[:300]}"
            )
        raw = out_msg.read_text(encoding="utf-8") if out_msg.is_file() else proc.stdout
        return extract_json_object(raw)

    def judge_pairwise(self, img_a: Path, img_b: Path, *, ballot_tag: str) -> dict[str, Any]:
        prompt = (
            f"{PAIRWISE_PROMPT}\n"
            "The first attached image is Image A. The second attached image is Image B."
        )
        return validate_pairwise_response(self._run(prompt, img_a.parent, [img_a, img_b]))

    def judge_photo_score(self, img: Path, *, ballot_tag: str) -> dict[str, Any]:
        prompt = f"{PHOTO_SCORE_PROMPT}\nThe single attached image is the portrait to rate."
        return validate_photo_score_response(self._run(prompt, img.parent, [img]))


def make_backend(name: str, *, model: str | None = None, effort: str = "high") -> JudgeBackend:
    key = name.strip().lower()
    if key == "gemini":
        return GeminiCLIBackend(model=model or "gemini-4-neon")
    if key == "astra":
        return AstraCLIBackend(model=model or "gpt-6.3-astra", effort=effort)
    if key == "mock":
        return MockJudgeBackend()
    raise ValueError(f"Unknown judge backend '{name}' (expected: gemini, astra, mock)")


# ---------------------------------------------------------------------------
# Pairwise 5-ballot majority rule, order-reversal consistency, & strict veto
# ---------------------------------------------------------------------------

def validate_ballots_per_pair(ballots_per_pair: int) -> int:
    """Require an odd positive integer ballot count so majority decisions cannot fail open."""
    if isinstance(ballots_per_pair, bool) or not isinstance(ballots_per_pair, int):
        raise ValueError(f"ballots_per_pair must be an odd positive int, got {ballots_per_pair!r}")
    if ballots_per_pair < 1 or ballots_per_pair % 2 == 0:
        raise ValueError(
            f"ballots_per_pair must be an odd integer >= 1 (got {ballots_per_pair})"
        )
    return ballots_per_pair


def decide_pair_outcome(
    candidate_votes: int,
    baseline_votes: int,
    tie_votes: int,
    invalid_votes: int,
    *,
    ballots_per_pair: int = 5,
) -> str:
    """
    §3D 5-ballot majority decision rule (generalized to any odd positive ballot count):
      - >= majority votes for candidate -> 'candidate_win'
      - >= majority votes for baseline  -> 'baseline_win'
      - >= majority explicit ties       -> 'tie'
      - otherwise                       -> 'unresolved' (blocks promotion)
    For ballots_per_pair == 5, majority == 3.
    """
    n_ballots = validate_ballots_per_pair(ballots_per_pair)
    votes = (candidate_votes, baseline_votes, tie_votes, invalid_votes)
    if any(isinstance(v, bool) or not isinstance(v, int) or v < 0 for v in votes):
        raise ValueError(f"Vote counts must be non-negative integers, got {votes}")
    total_votes = sum(votes)
    if total_votes != n_ballots:
        raise ValueError(
            f"Total votes ({total_votes}) must equal ballots_per_pair ({n_ballots})"
        )
    majority = n_ballots // 2 + 1
    if candidate_votes >= majority:
        return "candidate_win"
    if baseline_votes >= majority:
        return "baseline_win"
    if tie_votes >= majority:
        return "tie"
    return "unresolved"


def build_side_schedule(ballots_per_pair: int, rng: random.Random) -> list[bool]:
    """
    Build a balanced randomized side-order schedule of booleans where:
      - True  => Image A is candidate, Image B is baseline (forward order)
      - False => Image A is baseline, Image B is candidate (reversed order)

    Guarantees near-equal forward and reversed ballots for order-reversal checks.
    """
    n_ballots = validate_ballots_per_pair(ballots_per_pair)
    n_fwd = n_ballots // 2
    n_rev = n_ballots - n_fwd
    if rng.random() < 0.5:
        n_fwd, n_rev = n_rev, n_fwd
    schedule = [True] * n_fwd + [False] * n_rev
    rng.shuffle(schedule)
    return schedule


def compute_order_reversal_consistency(ballots: Sequence[Mapping[str, Any]]) -> dict[str, Any]:
    """
    Pair up forward ballots (cand on A) and reversed ballots (cand on B) within the
    same comparison and measure whether the judge picks the same underlying logical
    winner instead of flipping with side A/B position.
    """
    fwd = [b["logical_vote"] for b in ballots if b["cand_on_a"] and b["logical_vote"] != "invalid"]
    rev = [b["logical_vote"] for b in ballots if not b["cand_on_a"] and b["logical_vote"] != "invalid"]
    paired = min(len(fwd), len(rev))
    consistent = 0
    flipped_to_same_side = 0
    for f_vote, r_vote in zip(fwd[:paired], rev[:paired]):
        if f_vote == r_vote:
            consistent += 1
        elif f_vote in ("candidate", "baseline") and r_vote in ("candidate", "baseline"):
            flipped_to_same_side += 1
    return {
        "paired_checks": paired,
        "consistent": consistent,
        "side_flip_inconsistent": flipped_to_same_side,
        "consistency_rate": (float(consistent) / paired) if paired > 0 else None,
    }


def evaluate_suite_verdict(
    pair_results: Sequence[Mapping[str, Any]],
    *,
    min_wins: int | None = None,
    control_results: Sequence[Mapping[str, Any]] | None = None,
) -> dict[str, Any]:
    """
    Apply Nobody's strict majority-loss veto gate:
      1. If any sanity control fails -> PANEL_COMPROMISED (discard panel).
      2. If ANY pair has outcome == 'baseline_win' (majority loss) -> VETO (vetoed=True).
      3. If ANY pair has outcome == 'unresolved' -> BLOCKED_UNRESOLVED.
      4. Require wins >= required_wins (20 for 25 pairs; ceil(0.8 * N) otherwise).
    """
    total = len(pair_results)
    if total == 0:
        raise ValueError("pair_results must be non-empty; refusing to evaluate an empty suite")

    valid_outcomes = {"candidate_win", "baseline_win", "tie", "unresolved"}
    for r in pair_results:
        out = r.get("outcome")
        if out not in valid_outcomes:
            raise ValueError(f"Invalid pair outcome {out!r} for pair {r.get('pair_id')!r}")

    wins = sum(1 for r in pair_results if r["outcome"] == "candidate_win")
    losses = sum(1 for r in pair_results if r["outcome"] == "baseline_win")
    ties = sum(1 for r in pair_results if r["outcome"] == "tie")
    unresolved = sum(1 for r in pair_results if r["outcome"] == "unresolved")

    if min_wins is None:
        required_wins = 20 if total == 25 else int(math.ceil(0.80 * total))
    else:
        required_wins = int(min_wins)
    if required_wins < 1 or required_wins > total:
        raise ValueError(
            f"min_wins ({required_wins}) must be between 1 and total_pairs ({total})"
        )

    control_failures = [
        c["pair_id"]
        for c in (control_results or [])
        if c["outcome"] != c.get("expected_outcome", "candidate_win")
    ]

    vetoed = losses > 0
    if control_failures:
        verdict = "PANEL_COMPROMISED"
        promote = False
        reason = f"{len(control_failures)} sanity control(s) failed: {control_failures}"
    elif vetoed:
        verdict = "VETO"
        promote = False
        losing_ids = [r["pair_id"] for r in pair_results if r["outcome"] == "baseline_win"]
        reason = (
            f"Strict majority-loss veto triggered: {losses} majority loss(es) "
            f"on {losing_ids} (wins={wins}, ties={ties}, unresolved={unresolved})"
        )
    elif unresolved > 0:
        verdict = "BLOCKED_UNRESOLVED"
        promote = False
        unres_ids = [r["pair_id"] for r in pair_results if r["outcome"] == "unresolved"]
        reason = f"{unresolved} unresolved pair(s) block promotion: {unres_ids}"
    elif wins < required_wins:
        verdict = "FAIL_INSUFFICIENT_WINS"
        promote = False
        reason = f"Only {wins}/{total} wins (requires >= {required_wins} with 0 losses)"
    else:
        verdict = "PROMOTE"
        promote = True
        reason = (
            f"Passed blind gate: {wins}/{total} wins, {ties} ties, 0 losses, 0 unresolved "
            f"(required >= {required_wins} wins)"
        )

    return {
        "verdict": verdict,
        "promote": promote,
        "vetoed": vetoed,
        "total_pairs": total,
        "wins": wins,
        "losses": losses,
        "ties": ties,
        "unresolved": unresolved,
        "required_wins": required_wins,
        "control_failures": control_failures,
        "reason": reason,
    }


def run_pairwise_suite(
    pairs: Sequence[Mapping[str, Any]],
    backend: JudgeBackend,
    *,
    ballots_per_pair: int = 5,
    seed: int | None = None,
    min_wins: int | None = None,
    controls: Sequence[Mapping[str, Any]] | None = None,
) -> dict[str, Any]:
    """
    Execute an isolated blind pairwise A/B veto suite.

    Each entry in `pairs` must have:
      - `pair_id`: str
      - `candidate`: path to candidate PNG
      - `baseline`: path to baseline PNG
    Optional metadata (kept strictly out of judge sessions):
      - `subject_id`, `condition`, `view_id`

    Each entry in optional `controls` has the same shape plus `expected_outcome`
    (default `"candidate_win"`).
    """
    n_ballots = validate_ballots_per_pair(ballots_per_pair)
    if len(pairs) == 0:
        raise ValueError("pairs must be non-empty; refusing to run an empty pairwise suite")
    if min_wins is not None and (min_wins < 1 or min_wins > len(pairs)):
        raise ValueError(
            f"min_wins ({min_wins}) must be between 1 and total_pairs ({len(pairs)})"
        )
    actual_seed = secrets.randbits(64) if seed is None else int(seed)
    rng = random.Random(actual_seed)

    def _run_group(group: Sequence[Mapping[str, Any]], is_control: bool) -> list[dict[str, Any]]:
        results: list[dict[str, Any]] = []
        for entry in group:
            pair_id = str(entry["pair_id"])
            cand_path = Path(entry["candidate"])
            base_path = Path(entry["baseline"])
            cand_sha = sha256_file(cand_path)
            base_sha = sha256_file(base_path)
            schedule = build_side_schedule(n_ballots, rng)

            ballots: list[dict[str, Any]] = []
            counts: Counter[str] = Counter()
            raw_a = 0
            raw_b = 0

            for b_idx, cand_on_a in enumerate(schedule, start=1):
                ballot_tag = f"{pair_id}#b{b_idx}"
                with tempfile.TemporaryDirectory(prefix="loft_blind_ab_") as tmp:
                    tmp_dir = Path(tmp)
                    if cand_on_a:
                        img_a, img_b = stage_isolated_images(
                            [cand_path, base_path], ["image_a.png", "image_b.png"], tmp_dir
                        )
                    else:
                        img_a, img_b = stage_isolated_images(
                            [base_path, cand_path], ["image_a.png", "image_b.png"], tmp_dir
                        )
                    try:
                        resp = validate_pairwise_response(
                            backend.judge_pairwise(img_a, img_b, ballot_tag=ballot_tag)
                        )
                        side_vote = resp["winner"]
                        conf = resp["confidence"]
                        reason = resp["reason"]
                        error = None
                    except Exception as exc:
                        side_vote = "invalid"
                        conf = 0.0
                        reason = ""
                        error = str(exc)

                if side_vote == "A":
                    raw_a += 1
                    logical_vote = "candidate" if cand_on_a else "baseline"
                elif side_vote == "B":
                    raw_b += 1
                    logical_vote = "baseline" if cand_on_a else "candidate"
                elif side_vote == "tie":
                    logical_vote = "tie"
                else:
                    logical_vote = "invalid"

                counts[logical_vote] += 1
                ballots.append(
                    {
                        "ballot": b_idx,
                        "cand_on_a": cand_on_a,
                        "side_vote": side_vote,
                        "logical_vote": logical_vote,
                        "confidence": conf,
                        "reason": reason,
                        "error": error,
                    }
                )

            outcome = decide_pair_outcome(
                counts["candidate"],
                counts["baseline"],
                counts["tie"],
                counts["invalid"],
                ballots_per_pair=n_ballots,
            )
            rev_stats = compute_order_reversal_consistency(ballots)
            rec: dict[str, Any] = {
                "pair_id": pair_id,
                "is_control": is_control,
                "subject_id": entry.get("subject_id", ""),
                "condition": entry.get("condition", ""),
                "view_id": entry.get("view_id", ""),
                "candidate_sha256": cand_sha,
                "baseline_sha256": base_sha,
                "candidate_votes": counts["candidate"],
                "baseline_votes": counts["baseline"],
                "tie_votes": counts["tie"],
                "invalid_votes": counts["invalid"],
                "raw_a_votes": raw_a,
                "raw_b_votes": raw_b,
                "outcome": outcome,
                "order_reversal": rev_stats,
                "ballots": ballots,
            }
            if is_control:
                rec["expected_outcome"] = entry.get("expected_outcome", "candidate_win")
            results.append(rec)
        return results

    pair_results = _run_group(pairs, is_control=False)
    control_results = _run_group(controls or [], is_control=True)

    # Aggregate side bias & reversal consistency across all non-control ballots
    total_a = sum(r["raw_a_votes"] for r in pair_results)
    total_b = sum(r["raw_b_votes"] for r in pair_results)
    total_ab = total_a + total_b
    total_paired = sum(r["order_reversal"]["paired_checks"] for r in pair_results)
    total_consistent = sum(r["order_reversal"]["consistent"] for r in pair_results)
    total_side_flip = sum(r["order_reversal"]["side_flip_inconsistent"] for r in pair_results)

    summary = evaluate_suite_verdict(
        pair_results,
        min_wins=min_wins,
        control_results=control_results,
    )
    votes_sha = canonical_sha256({"pairs": pair_results, "controls": control_results})

    return {
        "schema_version": SCHEMA_VERSION,
        "mode": "pairwise_ab",
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "seed": actual_seed,
        "backend": backend.name,
        "model": backend.model,
        "ballots_per_pair": ballots_per_pair,
        "isolation_mode": "tempdir_opaque_images_only",
        "votes_sha256": votes_sha,
        "summary": summary,
        "bias_metrics": {
            "total_side_a_votes": total_a,
            "total_side_b_votes": total_b,
            "left_pick_rate": (float(total_a) / total_ab) if total_ab > 0 else None,
            "right_pick_rate": (float(total_b) / total_ab) if total_ab > 0 else None,
            "paired_reversal_checks": total_paired,
            "consistent_reversals": total_consistent,
            "side_flip_inconsistencies": total_side_flip,
            "order_reversal_consistency_rate": (
                float(total_consistent) / total_paired if total_paired > 0 else None
            ),
        },
        "pairs": pair_results,
        "controls": control_results,
        "caveat": (
            "AI judges are for screening only; a blind human panel is required for "
            "any 9/10 release claim."
        ),
    }


# ---------------------------------------------------------------------------
# Blind 0-100 Photo-Credibility Part-Swap Ballots & Escrow Unblinding
# ---------------------------------------------------------------------------

def _mean(vals: Sequence[float]) -> float | None:
    return (sum(vals) / len(vals)) if vals else None


def _median(vals: Sequence[float]) -> float | None:
    if not vals:
        return None
    s = sorted(vals)
    n = len(s)
    mid = n // 2
    if n % 2 == 1:
        return s[mid]
    return 0.5 * (s[mid - 1] + s[mid])


def _std(vals: Sequence[float]) -> float | None:
    if len(vals) < 2:
        return 0.0 if len(vals) == 1 else None
    mu = sum(vals) / len(vals)
    return math.sqrt(sum((v - mu) ** 2 for v in vals) / (len(vals) - 1))


def run_part_swap_judging(
    blind_dir: Path,
    backend: JudgeBackend,
    *,
    key_path: Path | None = None,
    ballots_per_item: int = 3,
    seed: int | None = None,
) -> dict[str, Any]:
    """
    Score every opaque item inside `blind_dir` in complete isolation BEFORE
    touching `key_path`. Freezes and hashes the anonymized vote log first, then
    optionally unblinds using the verified escrowed key to compute per-region
    `delta_vs_loft` and `delta_vs_sham`.
    """
    if isinstance(ballots_per_item, bool) or not isinstance(ballots_per_item, int) or ballots_per_item < 1:
        raise ValueError(f"ballots_per_item must be an integer >= 1, got {ballots_per_item!r}")
    blind_dir = Path(blind_dir)
    manifest_path = blind_dir / "manifest.json"
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Missing blind manifest: {manifest_path}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    items = list(manifest.get("items", []))
    if not items:
        raise ValueError(f"Blind manifest contains no items: {manifest_path}")

    # Guardrail: refuse if an escrow key leaked into blind_dir
    for leaked in blind_dir.glob("*key*.json"):
        raise ValueError(f"Escrow key file leaked inside blind_dir: {leaked}")

    # Verify unique (item_id, filename) bindings and actual on-disk SHA-256 BEFORE judging
    seen_ids: set[str] = set()
    seen_files: set[str] = set()
    verified_disk_sha: dict[str, str] = {}
    for item in items:
        iid = item["item_id"]
        fname = item["filename"]
        if iid in seen_ids:
            raise ValueError(f"Duplicate item_id in blind manifest: {iid}")
        if fname in seen_files:
            raise ValueError(f"Duplicate filename in blind manifest: {fname}")
        seen_ids.add(iid)
        seen_files.add(fname)
        src_path = blind_dir / fname
        if not src_path.is_file():
            raise FileNotFoundError(f"Missing blind item PNG: {src_path}")
        actual_sha = sha256_file(src_path)
        if actual_sha != item["sha256"]:
            raise ValueError(
                f"Blind item SHA-256 mismatch for {iid} ({fname}): "
                f"manifest={item['sha256']} actual={actual_sha}"
            )
        verified_disk_sha[iid] = actual_sha

    actual_seed = secrets.randbits(64) if seed is None else int(seed)
    rng = random.Random(actual_seed)

    # Interleave ballots across items in randomized order to eliminate drift bias
    jobs: list[tuple[dict[str, str], int]] = []
    for item in items:
        for b_idx in range(1, ballots_per_item + 1):
            jobs.append((item, b_idx))
    rng.shuffle(jobs)

    ballots_by_item: dict[str, list[dict[str, Any]]] = defaultdict(list)
    reason_mentions: Counter[str] = Counter()
    total_reasons = 0

    for item, b_idx in jobs:
        item_id = item["item_id"]
        src_path = blind_dir / item["filename"]
        if not src_path.is_file():
            raise FileNotFoundError(f"Missing blind item PNG: {src_path}")
        ballot_tag = f"{item_id}#b{b_idx}"
        with tempfile.TemporaryDirectory(prefix="loft_blind_ps_") as tmp:
            tmp_dir = Path(tmp)
            [staged] = stage_isolated_images([src_path], ["portrait.png"], tmp_dir)
            try:
                resp = validate_photo_score_response(
                    backend.judge_photo_score(staged, ballot_tag=ballot_tag)
                )
                score = resp["photo_score"]
                reason = resp["reason"]
                parts = resp["mentioned_parts"]
                error = None
            except Exception as exc:
                score = None
                reason = ""
                parts = []
                error = str(exc)

        if reason or parts:
            total_reasons += 1
            text_l = f"{reason} {' '.join(parts)}".lower()
            for kw in REASON_PART_KEYWORDS:
                if kw in text_l:
                    reason_mentions[kw] += 1

        ballots_by_item[item_id].append(
            {
                "ballot": b_idx,
                "photo_score": score,
                "reason": reason,
                "mentioned_parts": parts,
                "error": error,
            }
        )

    # Freeze anonymized ballot record & digest BEFORE reading any escrow key!
    frozen_items: list[dict[str, Any]] = []
    for item in items:
        iid = item["item_id"]
        b_list = sorted(ballots_by_item[iid], key=lambda x: x["ballot"])
        valid_scores = [float(b["photo_score"]) for b in b_list if b["photo_score"] is not None]
        frozen_items.append(
            {
                "item_id": iid,
                "filename": item["filename"],
                "sha256": verified_disk_sha[iid],
                "valid_ballots": len(valid_scores),
                "total_ballots": len(b_list),
                "mean_score": _mean(valid_scores),
                "median_score": _median(valid_scores),
                "std_score": _std(valid_scores),
                "ballots": b_list,
            }
        )
    votes_sha = canonical_sha256(frozen_items)

    report: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "mode": "part_swap_photo_score",
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "seed": actual_seed,
        "backend": backend.name,
        "model": backend.model,
        "ballots_per_item": ballots_per_item,
        "isolation_mode": "tempdir_opaque_single_image_only",
        "votes_sha256": votes_sha,
        "unblinded": False,
        "key_sha256": None,
        "items": frozen_items,
        "reason_mentions": {
            "total_reasons": total_reasons,
            "counts": dict(reason_mentions.most_common()),
        },
        "caveat": (
            "Overlapping region swap effects must NEVER be summed to predict a final score. "
            "AI judges are for screening only; human blind panel required for 9/10 release claim."
        ),
    }

    if key_path is not None:
        key_data = load_and_verify_escrow_key(Path(key_path), blind_dir=blind_dir)
        key_by_id = {entry["item_id"]: entry for entry in key_data["items"]}
        frozen_ids = {entry["item_id"] for entry in frozen_items}
        if frozen_ids != set(key_by_id.keys()):
            raise ValueError(
                "Judged item_id set does not match escrow key item_id set"
            )
        for entry in frozen_items:
            meta = key_by_id[entry["item_id"]]
            if entry["filename"] != meta["filename"] or entry["sha256"] != meta["sha256"]:
                raise ValueError(
                    f"Immutable binding mismatch for {entry['item_id']}: "
                    f"judged=({entry['filename']}, {entry['sha256']}) != "
                    f"key=({meta['filename']}, {meta['sha256']})"
                )
        score_by_id = {entry["item_id"]: entry["mean_score"] for entry in frozen_items}

        # Identify baseline untouched_loft, untouched_target, and sham_loft
        loft_ids = [k for k, v in key_by_id.items() if v["role"] == "untouched_loft"]
        target_ids = [k for k, v in key_by_id.items() if v["role"] == "untouched_target"]
        sham_global_ids = [k for k, v in key_by_id.items() if v["condition"] == "sham_loft"]

        loft_score = _mean([score_by_id[i] for i in loft_ids if score_by_id.get(i) is not None])
        target_score = _mean([score_by_id[i] for i in target_ids if score_by_id.get(i) is not None])
        sham_global_score = _mean(
            [score_by_id[i] for i in sham_global_ids if score_by_id.get(i) is not None]
        )

        unblinded_rows: list[dict[str, Any]] = []
        for entry in frozen_items:
            meta = key_by_id[entry["item_id"]]
            sc = entry["mean_score"]
            sham_ref_id = meta.get("sham_ref_id")
            sham_ref_score = (
                score_by_id.get(sham_ref_id) if sham_ref_id is not None else sham_global_score
            )
            if sham_ref_score is None:
                sham_ref_score = sham_global_score

            role = meta["role"]
            if role in ("reverse_swap", "reverse_control_swap"):
                anchor_score = target_score
            else:
                anchor_score = loft_score

            delta_vs_anchor = (sc - anchor_score) if (sc is not None and anchor_score is not None) else None
            delta_vs_loft = (sc - loft_score) if (sc is not None and loft_score is not None) else None
            delta_vs_sham = (
                (sc - sham_ref_score) if (sc is not None and sham_ref_score is not None) else None
            )

            unblinded_rows.append(
                {
                    "item_id": entry["item_id"],
                    "role": role,
                    "condition": meta["condition"],
                    "region": meta["region"],
                    "matched_region": meta.get("matched_region", meta["region"]),
                    "direction": meta["direction"],
                    "mask_area_px": meta["mask_area_px"],
                    "mask_area_frac": meta["mask_area_frac"],
                    "mean_score": round(sc, 3) if sc is not None else None,
                    "median_score": (
                        round(entry["median_score"], 3)
                        if entry["median_score"] is not None
                        else None
                    ),
                    "std_score": round(entry["std_score"], 3) if entry["std_score"] is not None else None,
                    "delta_vs_loft": round(delta_vs_loft, 3) if delta_vs_loft is not None else None,
                    "delta_vs_anchor": (
                        round(delta_vs_anchor, 3) if delta_vs_anchor is not None else None
                    ),
                    "delta_vs_sham": round(delta_vs_sham, 3) if delta_vs_sham is not None else None,
                    "sham_ref_id": sham_ref_id,
                }
            )

        # Sort cleanly: baselines first, then forward swaps by delta_vs_sham desc, controls, reverse
        role_order = {
            "untouched_loft": 0,
            "sham": 1,
            "forward_swap": 2,
            "control_swap": 3,
            "untouched_target": 4,
            "reverse_swap": 5,
            "reverse_control_swap": 6,
        }
        unblinded_rows.sort(
            key=lambda r: (
                role_order.get(r["role"], 9),
                -(r["delta_vs_sham"] if r["delta_vs_sham"] is not None else -999.0),
                r["condition"],
            )
        )

        # Per-region compact summary (forward swap vs equal-area control)
        fwd_by_region = {r["region"]: r for r in unblinded_rows if r["role"] == "forward_swap"}
        ctrl_by_region = {
            r["matched_region"]: r for r in unblinded_rows if r["role"] == "control_swap"
        }
        per_region: list[dict[str, Any]] = []
        for reg, r in sorted(
            fwd_by_region.items(),
            key=lambda kv: -(kv[1]["delta_vs_sham"] if kv[1]["delta_vs_sham"] is not None else -999.0),
        ):
            ctrl = ctrl_by_region.get(reg)
            per_region.append(
                {
                    "region": reg,
                    "mask_area_px": r["mask_area_px"],
                    "mean_score": r["mean_score"],
                    "delta_vs_loft": r["delta_vs_loft"],
                    "delta_vs_sham": r["delta_vs_sham"],
                    "control_delta_vs_sham": ctrl["delta_vs_sham"] if ctrl else None,
                    "net_over_control": (
                        round(r["delta_vs_sham"] - ctrl["delta_vs_sham"], 3)
                        if (
                            ctrl is not None
                            and r["delta_vs_sham"] is not None
                            and ctrl["delta_vs_sham"] is not None
                        )
                        else None
                    ),
                }
            )

        report["unblinded"] = True
        report["key_sha256"] = key_data["key_sha256"]
        report["subject_id"] = key_data.get("subject_id", "")
        report["view_id"] = key_data.get("view_id", "")
        report["baselines"] = {
            "untouched_loft": round(loft_score, 3) if loft_score is not None else None,
            "sham_loft": round(sham_global_score, 3) if sham_global_score is not None else None,
            "untouched_target": round(target_score, 3) if target_score is not None else None,
            "sham_drift": (
                round(sham_global_score - loft_score, 3)
                if (sham_global_score is not None and loft_score is not None)
                else None
            ),
        }
        report["unblinded_rows"] = unblinded_rows
        report["per_region"] = per_region

    return report


# ---------------------------------------------------------------------------
# Markdown report formatting
# ---------------------------------------------------------------------------

def _fmt(val: Any, signed: bool = False) -> str:
    if val is None:
        return "n/a"
    if isinstance(val, float):
        return f"{val:+.2f}" if signed else f"{val:.2f}"
    return str(val)


def render_pairwise_markdown(report: Mapping[str, Any]) -> str:
    s = report["summary"]
    b = report["bias_metrics"]
    lines = [
        "# Blind Pairwise A/B Veto Gate Report",
        "",
        f"- **Verdict:** `{s['verdict']}` (promote=`{s['promote']}`, vetoed=`{s['vetoed']}`)",
        f"- **Reason:** {s['reason']}",
        f"- **Record:** {s['wins']} wins / {s['ties']} ties / {s['losses']} losses / {s['unresolved']} unresolved (of {s['total_pairs']} pairs, min wins={s['required_wins']})",
        f"- **Backend / Model:** `{report['backend']}` / `{report['model']}` ({report['ballots_per_pair']} ballots/pair)",
        f"- **Seed:** `{report['seed']}`",
        f"- **Votes SHA-256:** `{report['votes_sha256']}`",
        "",
        "## Side Bias & Order-Reversal Consistency",
        "",
        f"- Side A picks: {b['total_side_a_votes']} | Side B picks: {b['total_side_b_votes']} | Left pick rate: {_fmt(b['left_pick_rate'])}",
        f"- Order-reversal checks: {b['consistent_reversals']}/{b['paired_reversal_checks']} consistent ({_fmt(b['order_reversal_consistency_rate'])}) | Side-flip inconsistencies: {b['side_flip_inconsistencies']}",
        "",
        "## Pair-by-Pair Ballots",
        "",
        "| Pair ID | Subject | Condition | Cand | Base | Tie | Inv | Outcome | Rev Consistency |",
        "|---|---|---|---:|---:|---:|---:|---|---:|",
    ]
    for r in report["pairs"]:
        rev_rate = r["order_reversal"]["consistency_rate"]
        lines.append(
            f"| `{r['pair_id']}` | {r['subject_id']} | {r['condition']} | "
            f"{r['candidate_votes']} | {r['baseline_votes']} | {r['tie_votes']} | "
            f"{r['invalid_votes']} | `{r['outcome']}` | {_fmt(rev_rate)} |"
        )
    if report.get("controls"):
        lines.extend(
            [
                "",
                "## Sanity Controls",
                "",
                "| Control ID | Expected | Actual | Cand | Base | Tie |",
                "|---|---|---|---:|---:|---:|",
            ]
        )
        for c in report["controls"]:
            lines.append(
                f"| `{c['pair_id']}` | `{c['expected_outcome']}` | `{c['outcome']}` | "
                f"{c['candidate_votes']} | {c['baseline_votes']} | {c['tie_votes']} |"
            )
    lines.extend(["", f"> {report['caveat']}", ""])
    return "\n".join(lines)


def render_part_swap_markdown(report: Mapping[str, Any]) -> str:
    lines = [
        "# Blind Part-Swap Photo-Credibility Report",
        "",
        f"- **Backend / Model:** `{report['backend']}` / `{report['model']}` ({report['ballots_per_item']} ballots/item)",
        f"- **Seed:** `{report['seed']}`",
        f"- **Votes SHA-256 (frozen pre-unblind):** `{report['votes_sha256']}`",
        f"- **Escrow Key SHA-256:** `{report.get('key_sha256') or 'NOT_UNBLINDED'}`",
        "",
    ]
    if report.get("unblinded"):
        base = report["baselines"]
        lines.extend(
            [
                "## Baselines (0-100 Photo Credibility)",
                "",
                f"- Untouched Loft: **{_fmt(base['untouched_loft'])}** | Sham (Loft->Loft): **{_fmt(base['sham_loft'])}** (drift {_fmt(base['sham_drift'], signed=True)}) | Untouched Target: **{_fmt(base['untouched_target'])}**",
                "",
                "## Per-Region Forward Swaps (Delta Relative to Sham)",
                "",
                "| Region | Area (px) | Mean Score | Δ vs Loft | Δ vs Sham | Control Δ vs Sham | Net over Control |",
                "|---|---:|---:|---:|---:|---:|---:|",
            ]
        )
        for r in report["per_region"]:
            lines.append(
                f"| `{r['region']}` | {r['mask_area_px']} | {_fmt(r['mean_score'])} | "
                f"{_fmt(r['delta_vs_loft'], signed=True)} | {_fmt(r['delta_vs_sham'], signed=True)} | "
                f"{_fmt(r['control_delta_vs_sham'], signed=True)} | {_fmt(r['net_over_control'], signed=True)} |"
            )
        lines.extend(
            [
                "",
                "## All Unblinded Conditions",
                "",
                "| Item ID | Condition | Role | Direction | Score | Δ vs Loft | Δ vs Sham |",
                "|---|---|---|---|---:|---:|---:|",
            ]
        )
        for r in report["unblinded_rows"]:
            lines.append(
                f"| `{r['item_id']}` | `{r['condition']}` | {r['role']} | {r['direction']} | "
                f"{_fmt(r['mean_score'])} | {_fmt(r['delta_vs_loft'], signed=True)} | "
                f"{_fmt(r['delta_vs_sham'], signed=True)} |"
            )
    else:
        lines.extend(
            [
                "## Anonymized Item Scores (Key Still Escrowed)",
                "",
                "| Item ID | Valid Ballots | Mean Score | Median Score |",
                "|---|---:|---:|---:|",
            ]
        )
        for entry in report["items"]:
            lines.append(
                f"| `{entry['item_id']}` | {entry['valid_ballots']}/{entry['total_ballots']} | "
                f"{_fmt(entry['mean_score'])} | {_fmt(entry['median_score'])} |"
            )

    rm = report["reason_mentions"]
    if rm["counts"]:
        top = ", ".join(f"{k}={v}" for k, v in list(rm["counts"].items())[:12])
        lines.extend(["", f"## Reason Mentions ({rm['total_reasons']} reasons)", "", top])
    lines.extend(["", f"> {report['caveat']}", ""])
    return "\n".join(lines)


def write_reports(report: Mapping[str, Any], out_json: Path, out_md: Path) -> None:
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_md.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    md = (
        render_pairwise_markdown(report)
        if report["mode"] == "pairwise_ab"
        else render_part_swap_markdown(report)
    )
    out_md.write_text(md, encoding="utf-8")


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def main(argv: Sequence[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description="Run isolated blind pairwise A/B veto gates or part-swap photo scoring."
    )
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_ab = sub.add_parser("pairwise", help="Run blind pairwise A/B veto suite")
    p_ab.add_argument("--manifest", required=True, type=Path, help="JSON list of pairs")
    p_ab.add_argument("--backend", default="gemini", choices=["gemini", "astra", "mock"])
    p_ab.add_argument("--model", default=None, help="Override backend model name")
    p_ab.add_argument("--effort", default="high", help="Codex effort level (astra backend)")
    p_ab.add_argument("--ballots", type=int, default=5, help="Ballots per pair (default: 5)")
    p_ab.add_argument("--min-wins", type=int, default=None, help="Minimum wins for promotion")
    p_ab.add_argument("--seed", type=int, default=None, help="Randomization seed")
    p_ab.add_argument("--out-json", required=True, type=Path)
    p_ab.add_argument("--out-md", required=True, type=Path)

    p_ps = sub.add_parser("part-swap", help="Run blind 0-100 part-swap photo scoring")
    p_ps.add_argument("--blind-dir", required=True, type=Path, help="Directory with blind_items")
    p_ps.add_argument("--key", type=Path, default=None, help="Escrowed key JSON (unblind after freeze)")
    p_ps.add_argument("--backend", default="gemini", choices=["gemini", "astra", "mock"])
    p_ps.add_argument("--model", default=None, help="Override backend model name")
    p_ps.add_argument("--effort", default="high", help="Codex effort level (astra backend)")
    p_ps.add_argument("--ballots", type=int, default=3, help="Ballots per item (default: 3)")
    p_ps.add_argument("--seed", type=int, default=None, help="Randomization seed")
    p_ps.add_argument("--out-json", required=True, type=Path)
    p_ps.add_argument("--out-md", required=True, type=Path)

    args = ap.parse_args(argv)
    backend = make_backend(args.backend, model=args.model, effort=args.effort)

    if args.cmd == "pairwise":
        data = json.loads(args.manifest.read_text(encoding="utf-8"))
        if isinstance(data, list):
            pairs, controls = data, []
        else:
            pairs = data["pairs"]
            controls = data.get("controls", [])
        report = run_pairwise_suite(
            pairs,
            backend,
            ballots_per_pair=args.ballots,
            seed=args.seed,
            min_wins=args.min_wins,
            controls=controls,
        )
        write_reports(report, args.out_json, args.out_md)
        print(json.dumps(report["summary"], indent=2))
        return 0 if report["summary"]["promote"] else 2

    report = run_part_swap_judging(
        args.blind_dir,
        backend,
        key_path=args.key,
        ballots_per_item=args.ballots,
        seed=args.seed,
    )
    write_reports(report, args.out_json, args.out_md)
    print(
        json.dumps(
            {
                "mode": report["mode"],
                "unblinded": report["unblinded"],
                "votes_sha256": report["votes_sha256"],
                "key_sha256": report["key_sha256"],
                "item_count": len(report["items"]),
            },
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
