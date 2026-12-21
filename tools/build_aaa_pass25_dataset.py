#!/usr/bin/env python3
"""Build the Tight AAA-Only Pass 2.5 Multimodal Loft SFT dataset (`loft.sft.multimodal.v1`).

Assembles four 100%-high-signal sources into `out/dataset/loft-aaa-pass25/multimodal_segments.jsonl`
(with a zero-copy relative symlink `images -> ../loft-multimodal-v1/images`):

1. Pure AAA Gold Inline-Image Visual Loft Traces ONLY (filtered from
   `out/dataset/loft-multimodal-v1/multimodal_segments.jsonl`):
   - Keeps flagship `out/tinker_rollouts/` and `out/rollouts/` visual trajectories
     (`war_rhino_v10`, `war_rhino_v9`, `astra63_3arm_*`, `astra63_eval_v8`,
     `war_rhino_v7_*`, `tinker_stdlib_01..05`, `war_animals_stage6`, `stormwall_astra_v4`,
     `stormwall_v3`, `heron_aaa`, `obsidian_golem`, `bespoke_to_loft`,
     `audio_rust_to_loft`, and flagship `out/rollouts/` visual look-dev traces).
   - Drops lower-tier drafts (`tinker_stormwall_v1_*`, `tinker_stormwall_v2_*`,
     and any `draft_lower_quality` or `crappy` draft rows).
2. All 537 `stdlib/` files (included 2x with `#ep2` suffix keys and shared `group_id`
   for zero-leakage 2-epoch reinforcement) + `loft docs`/`loft context` lookups +
   12 seeds/manifest/smoke scenes + 5 core guides & syntax Q&A (from
   `out/dataset/loft-stdlib-polish-v1/segments.jsonl`).
3. AAA Hero `scenes/` Code Pack (up to 40 clean `.loft`/`.wgsl` hero files <= 400 KB
   total across `monolith_golem`, `fired_hearth`, `crab*`, `queue6_foliage_smoke`,
   `heron*`, and `war_rhino` / `stormwall_armies_v11` / `v8_astra63`), formatted as
   pure `Filename:/Code:` blocks under `COMPOSED_NEON_ASTRA_SYSTEM` (chunked <= 20K
   tokens per segment, zero mid-file splits).
4. All fresh on-policy error->fix recoveries + 18 quarantined negative-contrast traces:
   - `out/training/retry_harvest_inkling_mini_negatives/sft_corrective.jsonl` (18 rows)
   - `out/training/retry_harvest_dimuon_stage_a_final/sft_corrective.jsonl` (2 rows)
   - `out/training/retry_eval_pass1_final/sft_corrective.jsonl` (3 rows)
   - `out/training/retry_eval_pass2_vl_stdlib/sft_corrective.jsonl` (4 rows)
   Preserves exact `masked_prefix_msg_count` so failed attempts (`train_loss_mask: false`)
   are masked 0 and verified compiling fixes (`train_loss_mask: true`) are supervised 1,
   while stripping any leaked `<|...|>` wire tokens.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from typing import Any, Sequence

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT_DEFAULT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_loft_stdlib_sft as bls  # noqa: E402
import build_multimodal_loft_sft as bms  # noqa: E402
from loft_rl_env import COMPOSED_NEON_ASTRA_SYSTEM  # noqa: E402
import trace_to_sft as tts  # noqa: E402

SCHEMA_VERSION = "loft.sft.multimodal.v1"
SPEC_ID = "loft_aaa_pass25"
CTX_64K = 65_536
CTX_256K = 262_144

DEFAULT_MULTIMODAL_V1 = Path("out/dataset/loft-multimodal-v1/multimodal_segments.jsonl")
DEFAULT_STDLIB_POLISH_V1 = Path("out/dataset/loft-stdlib-polish-v1/segments.jsonl")
DEFAULT_OUT_DIR = Path("out/dataset/loft-aaa-pass25")

AAA_HERO_SCENES_PREAMBLE = (
    "Below are AAA hero Loft v1.0 scenes demonstrating sculpted SDFs, continuum PBR "
    "materials, cinematic lighting, and motion. Use these idioms when authoring new scenes."
)
AAA_HERO_SCENES_SYSTEM = f"{AAA_HERO_SCENES_PREAMBLE}\n\n{COMPOSED_NEON_ASTRA_SYSTEM}"

DEFAULT_HARVEST_FILES: tuple[str, ...] = (
    "out/training/retry_harvest_inkling_mini_negatives/sft_corrective.jsonl",
    "out/training/retry_harvest_dimuon_stage_a_final/sft_corrective.jsonl",
    "out/training/retry_eval_pass1_final/sft_corrective.jsonl",
    "out/training/retry_eval_pass2_vl_stdlib/sft_corrective.jsonl",
)

# Curated AAA hero `.loft` / `.wgsl` files grouped by scene family (<= 40 files, <= 400 KB).
# Every `.loft` file uses clean `#` comments and showcases sculpted SDFs (`smin`/`smax`),
# `studio_lookdev`, `continuum`, `openpbr`, `emit_lobe`, `shape_detail`, or articulated motion.
AAA_HERO_SCENE_GROUPS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    (
        "monolith_golem",
        "the Monolith Golem hero character, caldera environment, continuum stone/obsidian PBR, and cinematic lighting",
        (
            "scenes/monolith_golem/main.loft",
            "scenes/monolith_golem/motion_preview.loft",
            "scenes/monolith_golem/epic_movie.loft",
            "scenes/monolith_golem/caldera.loft",
            "scenes/monolith_golem/caldera.wgsl",
            "scenes/monolith_golem/bsdf.wgsl",
            "scenes/monolith_golem/stone_pbr.wgsl",
            "scenes/monolith_golem/obsidian.wgsl",
            "scenes/monolith_golem/studio.wgsl",
            "scenes/monolith_golem/transport.wgsl",
        ),
    ),
    (
        "fired_hearth",
        "the Fired Hearth Lion Commander hero scene, sculpted head/mane/armor/cloak modules, and continuum finish",
        (
            "scenes/fired_hearth/lion_commander.loft",
            "scenes/fired_hearth/portrait.loft",
            "scenes/fired_hearth/portrait.wgsl",
            "scenes/fired_hearth/shapes.wgsl",
            "scenes/fired_hearth/lib/hearth_armor.wgsl",
            "scenes/fired_hearth/lib/kit_finish.wgsl",
            "scenes/fired_hearth/lib/lion_head.wgsl",
            "scenes/fired_hearth/lib/lion_mane.wgsl",
            "scenes/fired_hearth/lib/storm_cloak.wgsl",
        ),
    ),
    (
        "crab_and_foliage",
        "the animated Crab hero scenes (`crab.loft`, `crab_live.loft`, `crab_dance/main.loft`) and `queue6_foliage_smoke.loft`",
        (
            "scenes/crab.loft",
            "scenes/crab_live.loft",
            "scenes/crab_dance/main.loft",
            "scenes/queue6_foliage_smoke.loft",
        ),
    ),
    (
        "heron",
        "the Heron AAA character (`heron.loft` and `heron_v2_loft/` sculpted head/body, studio lookdev, plumage, mantle, and vestments)",
        (
            "scenes/heron.loft",
            "scenes/heron_v2_loft/main.loft",
            "scenes/heron_v2_loft/head.loft",
            "scenes/heron_v2_loft/body.loft",
            "scenes/heron_v2_loft/vestments.loft",
            "scenes/heron_v2_loft/vestments.wgsl",
            "scenes/heron_v2_loft/plumage.wgsl",
            "scenes/heron_v2_loft/mantle.wgsl",
        ),
    ),
    (
        "war_rhino",
        "the War-Rhino AAA hero scenes (`stormwall_armies_v11/` and `stormwall_armies_v8_astra63/rhino/` sculpted anatomy, shape_detail, and continuum materials)",
        (
            "scenes/stormwall_armies_v11/war_rhino_v11.loft",
            "scenes/stormwall_armies_v11/portrait.loft",
            "scenes/stormwall_armies_v11/portrait.wgsl",
            "scenes/stormwall_armies_v11/head.wgsl",
            "scenes/stormwall_armies_v11/body.wgsl",
            "scenes/stormwall_armies_v11/materials.wgsl",
            "scenes/stormwall_armies_v8_astra63/rhino/body.loft",
            "scenes/stormwall_armies_v8_astra63/rhino/head.loft",
            "scenes/stormwall_armies_v8_astra63/rhino/materials.loft",
        ),
    ),
)

WIRE_THINK_BLOCK_RE = re.compile(r"<\|content_thinking\|>.*?(?:<\|end_message\|>|$)", re.S)
WIRE_ANY_SPECIAL_RE = re.compile(r"<\|[a-z0-9_]+\|>")
SEG_SUFFIX_RE = re.compile(r":s\d+$")


# ---------------------------------------------------------------------------
# Hygiene & Token Helpers
# ---------------------------------------------------------------------------


def strip_wire_tokens(text: str) -> str:
    """Strip all `<|...|>` Inkling wire markers cleanly without leaving empty turns when visible text exists."""
    if "<|" not in text:
        return text.strip()
    no_think = WIRE_ANY_SPECIAL_RE.sub("", WIRE_THINK_BLOCK_RE.sub("", text)).strip()
    if no_think:
        return no_think
    return WIRE_ANY_SPECIAL_RE.sub("", text).strip()


def sanitize_messages_wire_tokens(messages: Sequence[dict[str, Any]]) -> list[dict[str, Any]]:
    """Deep-clean any `<|...|>` markers from string or multipart messages."""
    cleaned: list[dict[str, Any]] = []
    for m in messages:
        role = str(m["role"])
        content = m.get("content")
        if isinstance(content, str):
            txt = strip_wire_tokens(content)
            cleaned.append({"role": role, "content": txt})
        elif isinstance(content, list):
            parts: list[dict[str, Any]] = []
            for p in content:
                if p.get("type") == "text":
                    txt = strip_wire_tokens(str(p.get("text") or ""))
                    if txt:
                        parts.append({"type": "text", "text": txt})
                else:
                    parts.append(dict(p))
            cleaned.append({"role": role, "content": parts})
        else:
            cleaned.append({"role": role, "content": ""})
    return cleaned


def base_group_id(study_id: str) -> str:
    """Collapse `:s0`/`:s1` continuation suffixes and `#ep2` epoch suffixes into one atomic group_id."""
    g = study_id
    if g.endswith("#ep2"):
        g = g[: -len("#ep2")]
    g = SEG_SUFFIX_RE.sub("", g)
    return g


def estimate_messages_accurate(
    messages: Sequence[dict[str, Any]],
    masked_prefix_msg_count: int,
    fallback_est: int | None = None,
    fallback_trainable: int | None = None,
) -> tuple[int, int]:
    """Use real H200k tokenizer when available; else preserve verified fallback estimates if supplied."""
    if tts.get_real_tokenizer() is not None or fallback_est is None or fallback_trainable is None:
        return bms.estimate_messages_tokens(messages, masked_prefix_msg_count)
    return int(fallback_est), int(fallback_trainable)


# ---------------------------------------------------------------------------
# Component 1: Pure AAA Gold Inline-Image Visual Loft Traces
# ---------------------------------------------------------------------------


def _visual_trace_drop_reason(source_file: str, source_study_id: str) -> str | None:
    """Return drop reason if row is not a flagship AAA visual Loft trace, else None to KEEP."""
    sf = source_file or ""
    st = source_study_id or ""
    sfl = sf.lower()
    stl = st.lower()

    if "out/tinker_rollouts/" not in sf and "out/rollouts/" not in sf:
        return "not_rollout_trace"

    if st.startswith("tinker_stormwall_v1_"):
        return "drop_stormwall_v1_blind_draft"

    if st.startswith("tinker_stormwall_v2_"):
        return "drop_stormwall_v2_intermediate_draft"

    if "draft_lower_quality" in stl or "draft_lower_quality" in sfl:
        return "drop_draft_lower_quality"

    # Subtle rule: the flagship `tinker_war_animals_stage6_traced_rhino` breakthrough trace
    # lives in folder `out/tinker_rollouts/war_animals_crappy_to_pretty_good/traces/stage6_...`.
    # Explicitly keep `war_animals_stage6` while still dropping any other `crappy` draft trace.
    is_flagship_stage6 = "war_animals_stage6" in stl and "stage6" in sfl
    if not is_flagship_stage6 and ("crappy" in stl or "crappy" in sfl):
        return "drop_crappy_draft"

    return None


def load_aaa_visual_traces(
    multimodal_v1_path: Path,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    if not multimodal_v1_path.is_file():
        raise FileNotFoundError(f"Missing source multimodal dataset: {multimodal_v1_path}")

    kept: list[dict[str, Any]] = []
    dropped_counts: dict[str, int] = defaultdict(int)
    dropped_studies: list[str] = []
    kept_studies: list[str] = []

    with multimodal_v1_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            row = json.loads(line)
            sf = str(row.get("source_file") or "")
            st = str(row.get("source_study_id") or "")
            reason = _visual_trace_drop_reason(sf, st)
            if reason is not None:
                dropped_counts[reason] += 1
                if reason != "not_rollout_trace":
                    dropped_studies.append(st)
                continue

            messages = sanitize_messages_wire_tokens(row["messages"])
            pref_count = int(row.get("masked_prefix_msg_count") or 0)
            est, trainable = estimate_messages_accurate(
                messages,
                pref_count,
                fallback_est=int(row.get("est_tokens") or 0) or None,
                fallback_trainable=int(row.get("trainable_est_tokens") or 0) or None,
            )
            img_count = bms.count_message_images(messages)
            key = bms.canonical_record_key(messages, pref_count)
            source_kind = "tinker_rollouts" if "out/tinker_rollouts/" in sf else "local_rollouts"

            kept.append(
                {
                    "schema_version": SCHEMA_VERSION,
                    "key": key,
                    "group_id": base_group_id(st),
                    "source_file": sf,
                    "source_model": str(row.get("source_model") or "unknown"),
                    "source_spec_id": str(row.get("source_spec_id") or SPEC_ID),
                    "source_study_id": st,
                    "quality_label": str(row.get("quality_label") or ""),
                    "model_label": str(row.get("model_label") or tts.model_label_for(row.get("source_model"))),
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "image_count": img_count,
                    "masked_prefix_msg_count": pref_count,
                    "messages": messages,
                    "_source_kind": source_kind,
                }
            )
            kept_studies.append(st)

    stats = {
        "kept_rows": len(kept),
        "kept_images": sum(r["image_count"] for r in kept),
        "kept_est_tokens": sum(r["est_tokens"] for r in kept),
        "dropped_counts": dict(dropped_counts),
        "dropped_draft_studies": sorted(dropped_studies),
        "kept_studies": sorted(kept_studies),
    }
    return kept, stats


# ---------------------------------------------------------------------------
# Component 2: ALL 537 `stdlib/` (2x) + `loft docs`/`context` + 12 Seeds + 5 Guides
# ---------------------------------------------------------------------------


def load_stdlib_pack_with_2x_reinforcement(
    stdlib_polish_path: Path,
    *,
    stdlib_epochs: int = 2,
    max_tokens: int = CTX_64K,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    if not stdlib_polish_path.is_file():
        raise FileNotFoundError(f"Missing stdlib polish dataset: {stdlib_polish_path}")

    records: list[dict[str, Any]] = []
    counts: dict[str, int] = defaultdict(int)
    skipped_harvests = 0

    with stdlib_polish_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            row = json.loads(line)
            st = str(row.get("source_study_id") or "")
            sf = str(row.get("source_file") or "")

            # Harvests are ingested freshly in Component 4 (including the 2 new eval harvests).
            if st.startswith("harvest_") or "sft_corrective.jsonl" in sf:
                skipped_harvests += 1
                continue

            raw_turns = row.get("turns") or []
            lifted_turns: list[dict[str, Any]] = []
            for t in raw_turns:
                if not isinstance(t, dict):
                    continue
                txt = strip_wire_tokens(str(t.get("content") or ""))
                if not txt:
                    continue
                lifted_turns.append(
                    bms.make_turn(str(t.get("role") or ""), [{"type": "text", "text": txt}], mask=t.get("mask"))
                )
            messages, pref_count = bms.normalize_multimodal_with_prefix(lifted_turns)
            if not messages:
                continue

            est, trainable = bms.estimate_messages_tokens(messages, pref_count)
            if est > max_tokens or trainable <= 0:
                raise ValueError(f"Stdlib row {st} invalid token budget: est={est}, trainable={trainable}")

            is_stdlib_ref = st.startswith("stdlib_")
            if is_stdlib_ref:
                kind_tag = "stdlib_reference"
                n_copies = max(1, int(stdlib_epochs))
            elif st.startswith("loft_context_"):
                kind_tag = "context_lookup"
                n_copies = 1
            elif st.startswith("loft_seeds_") or st.startswith("loft_verified_scenes_"):
                kind_tag = "seeds_and_scenes"
                n_copies = 1
            elif st.startswith("guide_"):
                kind_tag = "authoring_guides"
                n_copies = 1
            else:
                kind_tag = "stdlib_other"
                n_copies = 1

            base_key = bms.canonical_record_key(messages, pref_count)
            gid = base_group_id(st)

            for ep in range(1, n_copies + 1):
                suffix = "" if ep == 1 else f"#ep{ep}"
                rec = {
                    "schema_version": SCHEMA_VERSION,
                    "key": f"{base_key}{suffix}",
                    "group_id": gid,
                    "source_file": sf,
                    "source_model": str(row.get("source_model") or bls.COMPOSED_SOURCE_MODEL),
                    "source_spec_id": str(row.get("source_spec_id") or "loft_stdlib_polish_v1"),
                    "source_study_id": f"{st}{suffix}",
                    "quality_label": str(row.get("quality_label") or ""),
                    "model_label": str(row.get("model_label") or bls.COMPOSED_MODEL_LABEL),
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "image_count": 0,
                    "masked_prefix_msg_count": pref_count,
                    "messages": messages,
                    "_source_kind": f"{kind_tag}_ep{ep}" if ep > 1 else kind_tag,
                }
                records.append(rec)
                counts[rec["_source_kind"]] += 1

    return records, {
        "rows_written": len(records),
        "stdlib_epochs": stdlib_epochs,
        "skipped_harvest_rows_from_polish_v1": skipped_harvests,
        "by_kind": dict(counts),
        "est_tokens": sum(r["est_tokens"] for r in records),
    }


# ---------------------------------------------------------------------------
# Component 3: AAA Hero `scenes/` Code Pack (`Filename:/Code:` <= 20K chunks)
# ---------------------------------------------------------------------------


def _has_invalid_loft_slash_comment(text: str) -> bool:
    return any(ln.lstrip().startswith("//") for ln in text.splitlines())


def build_aaa_hero_scenes_segments(
    repo_root: Path,
    *,
    max_files: int = 40,
    max_total_bytes: int = 400_000,
    max_chunk_tokens: int = 20_000,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    included_files: list[str] = []
    skipped_files: list[dict[str, str]] = []
    total_bytes = 0

    sys_msg = {"role": "system", "content": AAA_HERO_SCENES_SYSTEM}
    sys_toks = bms.estimate_message_tokens(sys_msg)
    effective_cap = max(4096, max_chunk_tokens - 384)

    for group_name, group_desc, rel_paths in AAA_HERO_SCENE_GROUPS:
        # Select clean existing files respecting max_files and max_total_bytes.
        selected_group_files: list[tuple[str, str, int]] = []
        for rel in rel_paths:
            if len(included_files) >= max_files:
                skipped_files.append({"path": rel, "reason": "max_files_reached"})
                continue
            fp = repo_root / rel
            if not fp.is_file():
                skipped_files.append({"path": rel, "reason": "missing"})
                continue
            raw_bytes = fp.stat().st_size
            if total_bytes + raw_bytes > max_total_bytes:
                skipped_files.append({"path": rel, "reason": "max_total_bytes_reached"})
                continue
            body = fp.read_text(encoding="utf-8", errors="replace").rstrip("\n")
            if fp.suffix == ".loft" and _has_invalid_loft_slash_comment(body):
                skipped_files.append({"path": rel, "reason": "invalid_slash_comment_in_loft"})
                continue
            block = f"Filename: {rel}\nCode:\n{body}"
            block_toks = bms.estimate_text_tokens(block) + 16
            selected_group_files.append((rel, block, block_toks))
            included_files.append(rel)
            total_bytes += raw_bytes

        if not selected_group_files:
            continue

        # Pack whole files cleanly into <= effective_cap chunks (ZERO mid-file splits).
        chunks: list[tuple[list[str], list[str]]] = []
        cur_files: list[str] = []
        cur_blocks: list[str] = []
        cur_toks = sys_toks + 128  # headroom for user prompt

        for rel, block, btoks in selected_group_files:
            if cur_blocks and cur_toks + btoks > effective_cap:
                chunks.append((cur_files, cur_blocks))
                cur_files = []
                cur_blocks = []
                cur_toks = sys_toks + 128
            cur_files.append(rel)
            cur_blocks.append(block)
            cur_toks += btoks
        if cur_blocks:
            chunks.append((cur_files, cur_blocks))

        n_chunks = len(chunks)
        for ci, (c_files, c_blocks) in enumerate(chunks):
            part_str = "" if n_chunks == 1 else f" (part {ci + 1}/{n_chunks})"
            user_prompt = f"Show the AAA hero Loft v1.0 scene files for {group_desc}{part_str}."
            assistant_body = "\n\n".join(c_blocks)
            messages = [
                dict(sys_msg),
                {"role": "user", "content": user_prompt},
                {"role": "assistant", "content": assistant_body},
            ]
            pref_count = 2
            est, trainable = bms.estimate_messages_tokens(messages, pref_count)
            if est > max_chunk_tokens + 2048:
                raise ValueError(
                    f"AAA hero scene chunk {group_name}_{ci:02d} exceeded cap: est={est} > {max_chunk_tokens}"
                )
            st = f"aaa_hero_scenes_{group_name}_{ci:02d}"
            key = bms.canonical_record_key(messages, pref_count)
            records.append(
                {
                    "schema_version": SCHEMA_VERSION,
                    "key": key,
                    "group_id": f"aaa_hero_scenes_{group_name}",
                    "source_file": f"scenes/{group_name}",
                    "source_model": bls.COMPOSED_SOURCE_MODEL,
                    "source_spec_id": SPEC_ID,
                    "source_study_id": st,
                    "quality_label": f"gold AAA hero Loft v1.0 scene code pack ({group_name}, {len(c_files)} files)",
                    "model_label": bls.COMPOSED_MODEL_LABEL,
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "image_count": 0,
                    "masked_prefix_msg_count": pref_count,
                    "messages": messages,
                    "_source_kind": "aaa_hero_scenes",
                }
            )

    stats = {
        "files_included": len(included_files),
        "total_bytes": total_bytes,
        "segments": len(records),
        "est_tokens": sum(r["est_tokens"] for r in records),
        "trainable_est_tokens": sum(r["trainable_est_tokens"] for r in records),
        "included_paths": included_files,
        "skipped_files": skipped_files,
        "mid_file_splits": 0,
    }
    return records, stats


# ---------------------------------------------------------------------------
# Component 4: Fresh On-Policy Error->Fix Recoveries + 18 Negative-Contrast Rows
# ---------------------------------------------------------------------------


def load_all_harvest_correctives(
    repo_root: Path,
    harvest_relpaths: Sequence[str],
    *,
    max_tokens: int = CTX_64K,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    records: list[dict[str, Any]] = []
    by_file: dict[str, int] = {}
    by_model: dict[str, int] = defaultdict(int)
    masked_failure_rows = 0
    rows_read = 0
    rows_skipped = 0

    for rel in harvest_relpaths:
        hp = repo_root / rel
        if not hp.is_file():
            raise FileNotFoundError(f"Required corrective harvest file not found: {hp}")
        harvest_tag = hp.parent.name
        file_kept = 0

        for idx, raw_line in enumerate(hp.read_text(encoding="utf-8", errors="replace").splitlines()):
            raw_line = raw_line.strip()
            if not raw_line:
                continue
            rows_read += 1
            row = json.loads(raw_line)
            if row.get("training_eligible") is False:
                rows_skipped += 1
                continue

            raw_msgs = row.get("messages") or []
            if not isinstance(raw_msgs, list) or not raw_msgs:
                rows_skipped += 1
                continue

            # Parse messages while preserving each assistant turn's exact `train_loss_mask`
            # and collapsing any tool roles cleanly into user `[tool_result]` turns.
            norm_items: list[tuple[dict[str, Any], int]] = []
            for m in raw_msgs:
                if not isinstance(m, dict):
                    continue
                role = str(m.get("role") or "").strip()
                txt = strip_wire_tokens(str(m.get("content") or ""))
                if not txt:
                    continue
                if role == "assistant_tool_call":
                    role = "assistant"
                elif role == "tool":
                    role = "user"
                    if not txt.startswith("[tool_result]"):
                        txt = f"[tool_result]\n{txt}"
                elif role not in ("system", "user", "assistant"):
                    continue

                if role == "assistant":
                    if "train_loss_mask" in m and m["train_loss_mask"] is not None:
                        mask = 1 if bool(m["train_loss_mask"]) else 0
                    elif "mask" in m and m["mask"] is not None:
                        mask = 1 if bool(m["mask"]) else 0
                    else:
                        mask = 1
                else:
                    mask = 0

                if norm_items and norm_items[-1][0]["role"] == role and norm_items[-1][1] == mask:
                    norm_items[-1][0]["content"] += "\n\n" + txt
                else:
                    norm_items.append(({"role": role, "content": txt}, mask))

            # Trim trailing non-assistant turns so every conversation ends on a supervised fix.
            while norm_items and not (norm_items[-1][0]["role"] == "assistant" and norm_items[-1][1] == 1):
                norm_items.pop()

            if not norm_items:
                rows_skipped += 1
                continue

            # Subtle fix: `inkling_vl_sft_run.py` applies a contiguous prefix mask
            # (`weights[:plen(messages[:masked_prefix_msg_count])] = 0.0`). Some corrective
            # traces have early `train_loss_mask=True` docs lookups followed by a failed
            # `train_loss_mask=False` compile draft and then the verified `train_loss_mask=True`
            # fix (e.g. `retry_eval_pass2_vl_stdlib` `seed_flat_teapot_pbr`). Setting
            # `masked_prefix_msg_count` to the first supervised assistant turn STRICTLY AFTER
            # the last `mask=0` assistant turn guarantees zero failed attempts are ever trained.
            last_failed_asst = max(
                (i for i, (m, mk) in enumerate(norm_items) if m["role"] == "assistant" and mk == 0),
                default=-1,
            )
            first_supervised_after_failures = next(
                (
                    i
                    for i in range(last_failed_asst + 1, len(norm_items))
                    if norm_items[i][0]["role"] == "assistant" and norm_items[i][1] == 1
                ),
                None,
            )
            if first_supervised_after_failures is None:
                rows_skipped += 1
                continue

            messages = [m for m, _ in norm_items]
            pref_count = int(first_supervised_after_failures)

            # Enforce <= max_tokens by pruning earliest masked (mask=0) intermediate pairs only if needed.
            est, trainable = bms.estimate_messages_tokens(messages, pref_count)
            while est > max_tokens - 256 and pref_count > 2 and len(messages) > 3:
                messages.pop(2)
                pref_count -= 1
                est, trainable = bms.estimate_messages_tokens(messages, pref_count)

            if est > max_tokens or trainable <= 0:
                rows_skipped += 1
                continue

            if last_failed_asst >= 0:
                masked_failure_rows += 1

            source_model = str(row.get("source_model") or "unknown")
            row_id = str(row.get("id") or f"row_{idx}")
            st = f"harvest_{harvest_tag}_{row_id}"
            ql = bls._format_harvest_quality_label(row.get("quality_label"), source_model)
            is_neg = "negative-contrast" in source_model.lower()
            model_label = "negative-contrast-quarantined" if is_neg else "on-policy-corrective-recovery"
            key = bms.canonical_record_key(messages, pref_count)

            records.append(
                {
                    "schema_version": SCHEMA_VERSION,
                    "key": key,
                    "group_id": st,
                    "source_file": rel,
                    "source_model": source_model,
                    "source_spec_id": SPEC_ID,
                    "source_study_id": st,
                    "quality_label": ql,
                    "model_label": model_label,
                    "est_tokens": est,
                    "trainable_est_tokens": trainable,
                    "image_count": 0,
                    "masked_prefix_msg_count": pref_count,
                    "messages": messages,
                    "_source_kind": "harvest_negative_contrast" if is_neg else "harvest_error_recovery",
                }
            )
            file_kept += 1
            by_model[source_model] += 1

        by_file[rel] = file_kept

    stats = {
        "rows_read": rows_read,
        "rows_kept": len(records),
        "rows_skipped": rows_skipped,
        "rows_with_masked_failed_attempts": masked_failure_rows,
        "by_file": by_file,
        "by_model": dict(by_model),
        "est_tokens": sum(r["est_tokens"] for r in records),
        "trainable_est_tokens": sum(r["trainable_est_tokens"] for r in records),
    }
    return records, stats


# ---------------------------------------------------------------------------
# Symlink + Assembly + 100% TmlV0Renderer Verification Gate
# ---------------------------------------------------------------------------


def ensure_images_symlink(out_dir: Path, source_images_dir: Path) -> str:
    """Create a zero-copy relative symlink `<out_dir>/images -> <relpath to source images>`."""
    if not source_images_dir.is_dir():
        raise FileNotFoundError(f"Source images directory not found: {source_images_dir}")
    dst = out_dir / "images"
    rel_target = os.path.relpath(source_images_dir.resolve(), out_dir.resolve())
    if dst.is_symlink():
        if os.readlink(dst) != rel_target:
            dst.unlink()
            dst.symlink_to(rel_target)
    elif dst.exists():
        raise RuntimeError(f"Refusing to overwrite non-symlink directory/file at {dst}")
    else:
        dst.symlink_to(rel_target)
    return rel_target


def verify_all_rows_with_renderer(
    out_dir: Path,
    *,
    effort: float = 0.0,
) -> dict[str, Any]:
    """Verify 100% of rows in `multimodal_segments.jsonl` render cleanly via TmlV0Renderer."""
    from tinker_cookbook import model_info
    from tinker_cookbook.renderers import TrainOnWhat, get_renderer
    from tinker_cookbook.supervised.common import datum_from_model_input_weights
    from tinker_cookbook.tokenizer_utils import get_tokenizer

    seg_path = out_dir / "multimodal_segments.jsonl"
    rows = [json.loads(l) for l in seg_path.read_text(encoding="utf-8").splitlines() if l.strip()]
    if not rows:
        raise ValueError(f"No rows found in {seg_path}")

    model = "thinkingmachines/Inkling-2-Small"
    renderer_name = model_info.get_recommended_renderer_name(model)
    renderer = get_renderer(renderer_name, get_tokenizer(model))

    think_id = None
    for tid in range(200000, 200025):
        if renderer.tokenizer.decode([tid]) == "<|content_thinking|>":
            think_id = tid
            break

    checked = 0
    errors: list[dict[str, Any]] = []
    max_actual_le64 = 0
    max_actual_gt64 = 0
    total_actual_tokens = 0
    total_trained_tokens = 0
    total_images_verified = 0
    rows_with_prefix_zeroed = 0

    for rec in rows:
        try:
            hydrated = bms.hydrate_messages_for_renderer(rec["messages"], out_dir)
            examples = renderer.build_supervised_examples(
                hydrated,
                train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES,
                effort=effort,
            )
            if len(examples) != 1:
                raise RuntimeError(f"Expected 1 supervised example, got {len(examples)}")
            mi, weights = examples[0]
            if mi.length > CTX_256K:
                raise RuntimeError(f"Rendered length {mi.length} > CTX_256K ({CTX_256K})")
            if int(rec["est_tokens"]) <= CTX_64K and mi.length > CTX_64K:
                raise RuntimeError(
                    f"Row classified <=64K (est={rec['est_tokens']}) overflowed 64K when rendered ({mi.length})"
                )

            img_chunks = [c for c in mi.chunks if type(c).__name__ == "ImageChunk"]
            if len(img_chunks) != int(rec["image_count"]):
                raise RuntimeError(
                    f"ImageChunk count {len(img_chunks)} != record image_count {rec['image_count']}"
                )

            if think_id is not None:
                for c in mi.chunks:
                    if hasattr(c, "tokens") and think_id in c.tokens:
                        raise RuntimeError("Leaked <|content_thinking|> token in EncodedTextChunk")

            pref_count = int(rec["masked_prefix_msg_count"])
            pref_msgs = hydrated[:pref_count]
            if any(m["role"] == "assistant" for m in pref_msgs):
                pref_ex = renderer.build_supervised_examples(
                    pref_msgs,
                    train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES,
                    effort=effort,
                )
                if len(pref_ex) != 1:
                    raise RuntimeError(f"Prefix build_supervised_examples returned {len(pref_ex)}")
                plen = pref_ex[0][0].length
                weights = weights.clone()
                zeroed = int(weights[:plen].sum().item())
                if zeroed <= 0:
                    raise RuntimeError(f"Expected positive assistant tokens zeroed in prefix (plen={plen})")
                weights[:plen] = 0.0
                rows_with_prefix_zeroed += 1

            trained = float(weights[1:].sum().item())
            if trained <= 0:
                raise RuntimeError("Zero trained tokens after prefix masking")

            datum = datum_from_model_input_weights(mi, weights)
            if datum.model_input.length != mi.length - 1:
                raise RuntimeError(
                    f"Shifted datum length mismatch: {datum.model_input.length} != {mi.length - 1}"
                )

            total_actual_tokens += int(mi.length)
            total_trained_tokens += int(round(trained))
            total_images_verified += len(img_chunks)
            if int(rec["est_tokens"]) <= CTX_64K:
                max_actual_le64 = max(max_actual_le64, int(mi.length))
            else:
                max_actual_gt64 = max(max_actual_gt64, int(mi.length))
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
        "total_rows": len(rows),
        "verified_ok": checked,
        "error_count": len(errors),
        "errors": errors,
        "total_actual_tokens": total_actual_tokens,
        "total_trained_tokens": total_trained_tokens,
        "total_images_verified": total_images_verified,
        "rows_with_prefix_zeroed": rows_with_prefix_zeroed,
        "max_actual_le64k": max_actual_le64,
        "max_actual_gt64k": max_actual_gt64,
    }


def build_pass25_dataset(
    *,
    repo_root: Path,
    out_dir: Path,
    multimodal_v1_path: Path,
    stdlib_polish_path: Path,
    harvest_relpaths: Sequence[str] = DEFAULT_HARVEST_FILES,
    stdlib_epochs: int = 2,
    max_hero_files: int = 40,
    max_hero_bytes: int = 400_000,
    max_hero_chunk_tokens: int = 20_000,
    shuffle: bool = True,
    seed: int = 3407,
) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    symlink_target = ensure_images_symlink(out_dir, multimodal_v1_path.parent / "images")

    visual_recs, visual_stats = load_aaa_visual_traces(multimodal_v1_path)
    stdlib_recs, stdlib_stats = load_stdlib_pack_with_2x_reinforcement(
        stdlib_polish_path, stdlib_epochs=stdlib_epochs
    )
    hero_recs, hero_stats = build_aaa_hero_scenes_segments(
        repo_root,
        max_files=max_hero_files,
        max_total_bytes=max_hero_bytes,
        max_chunk_tokens=max_hero_chunk_tokens,
    )
    harvest_recs, harvest_stats = load_all_harvest_correctives(repo_root, harvest_relpaths)

    combined = visual_recs + stdlib_recs + hero_recs + harvest_recs

    # Deduplicate strictly by `key` (`#ep2` keys are distinct so 2x stdlib is preserved).
    seen_keys: set[str] = set()
    final_records: list[dict[str, Any]] = []
    duplicates_dropped = 0
    for rec in combined:
        k = rec["key"]
        if k in seen_keys:
            duplicates_dropped += 1
            continue
        seen_keys.add(k)
        final_records.append(rec)

    if shuffle:
        final_records.sort(key=lambda r: hashlib.sha256(f"{seed}:{r['key']}".encode("utf-8")).hexdigest())

    # Verify every referenced image exists through the symlink before writing.
    missing_images: list[str] = []
    for rec in final_records:
        for m in rec["messages"]:
            content = m.get("content")
            if isinstance(content, list):
                for p in content:
                    if p.get("type") == "image_path":
                        rel = str(p.get("path") or "")
                        if not (out_dir / rel).is_file():
                            missing_images.append(rel)
    if missing_images:
        raise FileNotFoundError(f"Missing {len(missing_images)} images via symlink (first: {missing_images[0]})")

    by_source_kind: dict[str, dict[str, int]] = {}
    by_model: dict[str, dict[str, int]] = {}
    le64 = {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
    gt64 = {"segments": 0, "segments_with_images": 0, "images": 0, "est_tokens": 0, "trainable_est_tokens": 0}
    total_est = 0
    total_trainable = 0
    total_images = 0
    segments_with_images = 0
    max_est_seen = 0

    seg_path = out_dir / "multimodal_segments.jsonl"
    with seg_path.open("w", encoding="utf-8") as fh:
        for rec in final_records:
            skind = rec.pop("_source_kind")
            est = int(rec["est_tokens"])
            tr = int(rec["trainable_est_tokens"])
            ic = int(rec["image_count"])
            has_img = 1 if ic > 0 else 0

            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

            total_est += est
            total_trainable += tr
            total_images += ic
            segments_with_images += has_img
            max_est_seen = max(max_est_seen, est)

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
        "spec_id": SPEC_ID,
        "tokenizer": "H200kBaseChatTokenizer" if tts.get_real_tokenizer() is not None else "char_estimate",
        "images_symlink": symlink_target,
        "segments": len(final_records),
        "duplicates_dropped": duplicates_dropped,
        "segments_with_images": segments_with_images,
        "total_images": total_images,
        "tokens": {
            "total_est_tokens": total_est,
            "trainable_est_tokens": total_trainable,
            "max_est_tokens": max_est_seen,
            "le_64k": le64,
            "gt_64k": gt64,
        },
        "estimated_cost_inkling_2_small_usd": bms.estimate_inkling_2_small_cost(
            le64["est_tokens"], gt64["est_tokens"]
        ),
        "components": {
            "visual_traces": visual_stats,
            "stdlib_pack": stdlib_stats,
            "aaa_hero_scenes": hero_stats,
            "harvest_correctives": harvest_stats,
        },
        "by_source_kind": by_source_kind,
        "by_model": by_model,
    }
    (out_dir / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return report


def main(argv: Sequence[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--repo-root", type=Path, default=REPO_ROOT_DEFAULT)
    ap.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    ap.add_argument("--multimodal-v1", type=Path, default=DEFAULT_MULTIMODAL_V1)
    ap.add_argument("--stdlib-polish-v1", type=Path, default=DEFAULT_STDLIB_POLISH_V1)
    ap.add_argument("--stdlib-epochs", type=int, default=2)
    ap.add_argument("--max-hero-files", type=int, default=40)
    ap.add_argument("--max-hero-bytes", type=int, default=400_000)
    ap.add_argument("--max-hero-chunk-tokens", type=int, default=20_000)
    ap.add_argument("--seed", type=int, default=3407)
    ap.add_argument("--no-shuffle", action="store_true")
    ap.add_argument(
        "--verify-all",
        action="store_true",
        help="Verify 100% of rows render cleanly via TmlV0Renderer + datum_from_model_input_weights (zero API).",
    )
    args = ap.parse_args(argv)

    repo_root = args.repo_root.resolve()
    out_dir = args.out_dir if args.out_dir.is_absolute() else (repo_root / args.out_dir)
    mm_v1 = args.multimodal_v1 if args.multimodal_v1.is_absolute() else (repo_root / args.multimodal_v1)
    sp_v1 = args.stdlib_polish_v1 if args.stdlib_polish_v1.is_absolute() else (repo_root / args.stdlib_polish_v1)

    report = build_pass25_dataset(
        repo_root=repo_root,
        out_dir=out_dir,
        multimodal_v1_path=mm_v1,
        stdlib_polish_path=sp_v1,
        stdlib_epochs=args.stdlib_epochs,
        max_hero_files=args.max_hero_files,
        max_hero_bytes=args.max_hero_bytes,
        max_hero_chunk_tokens=args.max_hero_chunk_tokens,
        shuffle=not args.no_shuffle,
        seed=args.seed,
    )

    if args.verify_all:
        ver = verify_all_rows_with_renderer(out_dir, effort=0.0)
        report["renderer_verification"] = ver
        (out_dir / "report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        if ver["error_count"] > 0:
            print(json.dumps(ver, indent=2))
            return 1

    toks = report["tokens"]
    cost = report["estimated_cost_inkling_2_small_usd"]
    print(f"Built Pass 2.5 dataset: {out_dir / 'multimodal_segments.jsonl'}")
    print(f"  Tokenizer:     {report['tokenizer']}")
    print(f"  Images link:   images -> {report['images_symlink']}")
    print(f"  Total rows:    {report['segments']} (with images: {report['segments_with_images']}, inline images: {report['total_images']})")
    print(f"  <=64K bucket:  {toks['le_64k']['segments']} rows, {toks['le_64k']['images']} imgs, {toks['le_64k']['est_tokens']:,} tok")
    print(f"  >64K bucket:   {toks['gt_64k']['segments']} rows, {toks['gt_64k']['images']} imgs, {toks['gt_64k']['est_tokens']:,} tok")
    print(f"  Total tokens:  {toks['total_est_tokens']:,} (trainable: {toks['trainable_est_tokens']:,})")
    print(
        f"  Est 2-stage $: Stage A ${cost['stage_a_64k_usd']:.2f} + Stage B ${cost['stage_b_256k_usd']:.2f} "
        f"= ${cost['two_stage_total_usd']:.2f} (saves ${cost['two_stage_savings_usd']:.2f} vs flat 256K)"
    )
    if "renderer_verification" in report:
        v = report["renderer_verification"]
        print(
            f"  Renderer gate: {v['verified_ok']}/{v['total_rows']} OK, errors={v['error_count']}, "
            f"images_verified={v['total_images_verified']}, prefix_zeroed_rows={v['rows_with_prefix_zeroed']}, "
            f"actual_tokens={v['total_actual_tokens']:,} (trained={v['total_trained_tokens']:,})"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
