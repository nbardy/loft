#!/usr/bin/env python3
"""Unit tests for tools/inkling_sft_run.py."""
from __future__ import annotations

import contextlib
import io
import json
import math
import sys
import tempfile
import types
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS_DIR))

import inkling_sft_run as sft


def _make_row(
    idx: int,
    *,
    bucket: str,
    group_id: str,
    token_count: int,
    trained_tokens: int | None = None,
    source_model: str = "gpt-6.3-astra",
    source_file: str = "",
    source_study_id: str = "",
) -> sft.RowMeta:
    if trained_tokens is None:
        trained_tokens = max(1, token_count // 4)
    return sft.RowMeta(
        row_index=idx,
        byte_offset=idx * 1024,
        key=f"key_{idx:05d}",
        source_file=source_file or f"/tmp/{bucket}/{group_id}.jsonl",
        source_model=source_model,
        source_spec_id="test",
        source_study_id=source_study_id or group_id,
        quality_label="test",
        model_label="test",
        token_count=token_count,
        trained_tokens=trained_tokens,
        overlap_masked_tokens=0,
        bucket=bucket,
        group_id=group_id,
    )


class TestBucketClassification(unittest.TestCase):
    def test_all_nine_buckets_and_precedence(self):
        cases = [
            (
                "/Users/nicholasbardy/git/loft/out/tinker_rollouts/war_rhino/a.jsonl",
                "tinker_war_rhino_v10",
                "",
                "1_gold_tinker_rollouts_loft",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/rollouts/reefback/crab.jsonl",
                "rollout_reefback",
                "",
                "2a_local_loft_rollouts_serenity",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/serenity-abc.jsonl",
                "night-sky",
                "",
                "2a_local_loft_rollouts_serenity",
            ),
            (
                "/Users/nicholasbardy/.claude/projects/-Users-nicholasbardy-git-loft/x.jsonl",
                "local_opus_1234",
                "",
                "2b_local_loft_opus",
            ),
            (
                "/Users/nicholasbardy/.codex/sessions/2026/12/12/rollout-1.jsonl",
                "local_codex_1",
                "Working in /Users/nicholasbardy/git/loft on SDFs",
                "2c_local_codex_loft",
            ),
            (
                "/Users/nicholasbardy/.codex/sessions/2026/12/12/rollout-2.jsonl",
                "local_codex_2",
                "Edit scenes/war_rhino.loft to add armor",
                "2c_local_codex_loft",
            ),
            (
                "/Users/nicholasbardy/.codex/sessions/2026/12/15/rollout-3.jsonl",
                "local_codex_3",
                "Working in /Users/nicholasbardy/git/physics-sim",
                "3a_local_codex_3d_sim",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/Antigravity__agy-local/a.json",
                "agy_local_abc",
                "",
                "3b_local_agy_neon",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/HuggingFriends__PixelWorld/a.json",
                "hf_pw_gpt63",
                "",
                "4_hf_3d_video",
            ),
            (
                # Blender takes precedence over halo in filename.
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/ShubhamRasal__halo-blender-bpy-trajectories/a.json",
                "hf_shubham_blender_claude",
                "",
                "4_hf_3d_video",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/techfren__pelican-fable-trace/a.json",
                "hf_pelican_fable52",
                "",
                "4_hf_3d_video",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/foo__oneshot-3d/a.json",
                "hf_oneshot",
                "",
                "4_hf_3d_video",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/LarrisX__halo-nemotron-trajectories/a.json",
                "hf_larrisx_claude",
                "",
                "5a_hf_larrisx_opus_halo",
            ),
            (
                "/Users/nicholasbardy/git/loft/out/dataset/hf-traces/FrontierCS2__FrontierCS-2-runs/a.json",
                "hf_frontiercs_neon_pi",
                "",
                "5b_hf_frontier_general",
            ),
        ]
        for sf, st, sys0, expected in cases:
            with self.subTest(expected=expected, sf=sf):
                self.assertEqual(sft.classify_bucket(sf, st, sys0), expected)


class TestIndexedReaderAndPayload(unittest.TestCase):
    def test_streaming_index_and_byte_offset_seek(self):
        rec0 = {
            "schema_version": "loft.inkling.prepared.v1",
            "key": "aaa111",
            "source_file": "/Users/nicholasbardy/.codex/sessions/2026/12/12/a.jsonl",
            "source_model": "gpt-6.3-astra",
            "source_spec_id": "local",
            "source_study_id": "local_codex_a",
            "quality_label": "good",
            "model_label": "top",
            "reasoning_effort": 0.0,
            "token_count": 6,
            "trained_tokens": 3,
            "overlap_masked_tokens": 0,
            "tokens": [10, 20, 30, 40, 50, 60],
            "mask": [0, 0, 0, 1, 1, 1],
            "messages": [
                {"role": "system", "content": "Repo: /Users/nicholasbardy/git/loft"},
                {"role": "user", "content": "hi"},
            ],
        }
        # Deliberately put tokens first to exercise the arbitrary-key fallback path too.
        rec1 = {
            "tokens": [1, 2, 3, 4],
            "mask": [0, 1, 0, 1],
            "messages": [{"role": "system", "content": "other"}],
            "schema_version": "loft.inkling.prepared.v1",
            "key": "bbb222",
            "source_file": "/Users/nicholasbardy/git/loft/out/tinker_rollouts/x.jsonl",
            "source_model": "gemini-4-neon",
            "source_spec_id": "loft_tinker_rollouts",
            "source_study_id": "tinker_x",
            "quality_label": "gold",
            "model_label": "top",
            "reasoning_effort": 0.0,
            "token_count": 4,
            "trained_tokens": 2,
            "overlap_masked_tokens": 0,
        }
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "prepared.jsonl"
            p.write_text(json.dumps(rec0) + "\n" + json.dumps(rec1) + "\n", encoding="utf-8")

            metas = sft.index_prepared_jsonl(p)
            self.assertEqual(len(metas), 2)
            self.assertEqual(metas[0].bucket, "2c_local_codex_loft")
            self.assertEqual(metas[1].bucket, "1_gold_tinker_rollouts_loft")
            self.assertFalse(hasattr(metas[0], "tokens"))
            self.assertFalse(hasattr(metas[0], "mask"))

            with p.open("rb") as fh:
                # Seek out-of-order to verify byte_offset accuracy.
                p1 = sft.load_row_payload(fh, metas[1])
                p0 = sft.load_row_payload(fh, metas[0])
            self.assertEqual(p1.tokens, [1, 2, 3, 4])
            self.assertEqual(p1.mask, [0, 1, 0, 1])
            self.assertEqual(p0.tokens, [10, 20, 30, 40, 50, 60])
            self.assertEqual(p0.mask, [0, 0, 0, 1, 1, 1])


class TestZeroLeakageSplit(unittest.TestCase):
    def test_grouped_split_never_leaks_and_respects_cap(self):
        rows: list[sft.RowMeta] = []
        idx = 0
        for bucket in (
            "1_gold_tinker_rollouts_loft",
            "2a_local_loft_rollouts_serenity",
            "3a_local_codex_3d_sim",
            "4_hf_3d_video",
        ):
            for g in range(10):
                gid = f"{bucket}_sess_{g}"
                # Multiple segments per session to catch any segment-level leak.
                for seg in range(3):
                    rows.append(
                        _make_row(
                            idx,
                            bucket=bucket,
                            group_id=gid,
                            token_count=20_000 if seg < 2 else 120_000,
                        )
                    )
                    idx += 1

        train, val = sft.split_train_val_grouped(rows, val_frac=0.10, max_val_rows=18, seed=42)
        self.assertEqual(len(train) + len(val), len(rows))
        self.assertLessEqual(len(val), 18)
        self.assertGreater(len(val), 0)

        train_groups = {r.group_id for r in train}
        val_groups = {r.group_id for r in val}
        self.assertEqual(train_groups & val_groups, set())

        # Every bucket with >=3 groups gets >=1 val group.
        val_buckets = {r.bucket for r in val}
        self.assertEqual(
            val_buckets,
            {
                "1_gold_tinker_rollouts_loft",
                "2a_local_loft_rollouts_serenity",
                "3a_local_codex_3d_sim",
                "4_hf_3d_video",
            },
        )

        # Deterministic across runs.
        train2, val2 = sft.split_train_val_grouped(rows, val_frac=0.10, max_val_rows=18, seed=42)
        self.assertEqual([r.key for r in val], [r.key for r in val2])
        self.assertEqual([r.key for r in train], [r.key for r in train2])

    def test_smoke_free_split_disjoint_and_short(self):
        rows = [
            _make_row(0, bucket="1_gold_tinker_rollouts_loft", group_id="g0", token_count=1000, source_model="gemini-4-neon"),
            _make_row(1, bucket="1_gold_tinker_rollouts_loft", group_id="g1", token_count=2000, source_model="gemini-4-neon"),
            _make_row(2, bucket="3a_local_codex_3d_sim", group_id="g2", token_count=3000, source_model="gpt-6.3-astra"),
            _make_row(3, bucket="3b_local_agy_neon", group_id="g3", token_count=4000, source_model="gemini-4-neon"),
            _make_row(4, bucket="2a_local_loft_rollouts_serenity", group_id="g4", token_count=5000, source_model="claude-opus-5-5"),
            _make_row(5, bucket="4_hf_3d_video", group_id="g5", token_count=6000, source_model="gpt-6.3-astra"),
            _make_row(6, bucket="3a_local_codex_3d_sim", group_id="g6", token_count=90000, source_model="gpt-6.3-astra"),
        ]
        train, val = sft.select_smoke_free_split(rows, seed=3407)
        self.assertEqual(len(train), 4)
        self.assertEqual(len(val), 2)
        self.assertTrue(all(r.token_count <= sft.SMOKE_MAX_TOKENS for r in train + val))
        self.assertEqual({r.group_id for r in train} & {r.group_id for r in val}, set())


class TestTwoStageAndCostArithmetic(unittest.TestCase):
    def test_two_stage_tier_split_and_exact_savings(self):
        rows: list[sft.RowMeta] = []
        idx = 0
        # 6 groups of <=64K rows and 6 groups of >64K rows in 2a, plus dropped 5a rows.
        for g in range(6):
            rows.append(_make_row(idx, bucket="2a_local_loft_rollouts_serenity", group_id=f"s_a_{g}", token_count=50_000))
            idx += 1
        for g in range(6):
            rows.append(_make_row(idx, bucket="2a_local_loft_rollouts_serenity", group_id=f"s_b_{g}", token_count=100_000))
            idx += 1
        for g in range(4):
            rows.append(_make_row(idx, bucket="5a_hf_larrisx_opus_halo", group_id=f"lar_{g}", token_count=40_000))
            idx += 1

        plan = sft.build_plan(
            rows,
            prepared_path=Path("fake.jsonl"),
            preset_name="full-clean",
            val_frac=0.10,
            max_val_rows=4,
            eval_every=10,
            save_every=10,
            seed=123,
        )
        # 5a must be dropped.
        self.assertNotIn("5a_hf_larrisx_opus_halo", plan["by_bucket"])

        # Stage A strictly <= 65536; Stage B strictly 65537..262144.
        sched_a = plan["schedule"]["stage_a"]
        sched_b = plan["schedule"]["stage_b"]
        self.assertEqual(sched_a["model"], "thinkingmachines/Inkling-2-Small")
        self.assertEqual(sched_b["model"], "thinkingmachines/Inkling-2-Small:peft:262144")
        a_rows = [r for b in sched_a["batches"] for r in b]
        b_rows = [r for b in sched_b["batches"] for r in b]
        self.assertTrue(len(a_rows) > 0 and len(b_rows) > 0)
        self.assertTrue(all(r["token_count"] <= sft.CTX_64K for r in a_rows))
        self.assertTrue(all(sft.CTX_64K < r["token_count"] <= sft.CTX_256K for r in b_rows))

        # Exact cost & savings arithmetic.
        tok_a = sum(r["token_count"] for r in a_rows)
        tok_b = sum(r["token_count"] for r in b_rows)
        val_a_toks = sum(r["token_count"] for r in plan["schedule"]["val_le64k"]) * len(sched_a["eval_steps"])
        val_b_toks = sum(r["token_count"] for r in plan["schedule"]["val_all"]) * len(sched_b["eval_steps"])

        expected_a = tok_a * 1.50 / 1e6
        expected_b = tok_b * 3.00 / 1e6
        expected_val = (val_a_toks * 1.50 + val_b_toks * 3.00) / 1e6
        expected_total = expected_a + expected_b + expected_val
        expected_flat = (tok_a + tok_b + val_a_toks + val_b_toks) * 3.00 / 1e6
        expected_saved = expected_flat - expected_total

        costs = plan["costs"]
        self.assertAlmostEqual(costs["stage_a_train_usd"], expected_a, places=6)
        self.assertAlmostEqual(costs["stage_b_train_usd"], expected_b, places=6)
        self.assertAlmostEqual(costs["val_total_usd"], expected_val, places=6)
        self.assertAlmostEqual(costs["total_usd"], expected_total, places=6)
        self.assertAlmostEqual(costs["flat_256k_total_usd"], expected_flat, places=6)
        self.assertAlmostEqual(costs["savings_vs_flat_256k_usd"], expected_saved, places=6)
        # Stage A tokens save exactly $1.50/1M vs flat 256K!
        self.assertAlmostEqual(costs["savings_vs_flat_256k_usd"], (tok_a + val_a_toks) * 1.50 / 1e6, places=6)

    def test_smoke_free_is_zero_cost(self):
        rows = [
            _make_row(i, bucket="1_gold_tinker_rollouts_loft" if i < 3 else "3a_local_codex_3d_sim",
                      group_id=f"g{i}", token_count=1000 + i * 500,
                      source_model="gemini-4-neon" if i % 2 == 0 else "gpt-6.3-astra")
            for i in range(8)
        ]
        plan = sft.build_plan(rows, prepared_path=Path("fake.jsonl"), preset_name="smoke-free")
        self.assertEqual(plan["config"]["stage_a_model"], "thinkingmachines/Inkling-2-Mini:peft:65536:free")
        self.assertFalse(plan["config"]["two_stage"])
        self.assertEqual(plan["summary"]["stage_a_steps"], 2)
        self.assertEqual(plan["summary"]["stage_b_steps"], 0)
        self.assertEqual(plan["costs"]["total_usd"], 0.0)
        self.assertEqual(plan["costs"]["total_microusd"], 0)


class TestBatchPacking(unittest.TestCase):
    def test_never_exceeds_limit_and_handles_260k_singleton(self):
        rows = [
            _make_row(0, bucket="3a_local_codex_3d_sim", group_id="g0", token_count=100_000),
            _make_row(1, bucket="3a_local_codex_3d_sim", group_id="g1", token_count=100_000),
            _make_row(2, bucket="3a_local_codex_3d_sim", group_id="g2", token_count=260_233),
            _make_row(3, bucket="3a_local_codex_3d_sim", group_id="g3", token_count=120_000),
            _make_row(4, bucket="3a_local_codex_3d_sim", group_id="g4", token_count=150_000),
        ]
        batches = sft.pack_batches(rows, max_batch_tokens=262_144, context_limit=sft.CTX_256K)
        # Flatten preserves exact rows without loss.
        self.assertEqual([r.key for b in batches for r in b], [r.key for r in rows])
        # Every batch strictly <= 262,144 tokens.
        for b in batches:
            self.assertLessEqual(sum(r.token_count for r in b), 262_144)
        # 260,233-token seq must be in its own singleton batch.
        b_260 = [b for b in batches if any(r.token_count == 260_233 for r in b)][0]
        self.assertEqual(len(b_260), 1)

        # Even if max_batch_tokens < 260_233 <= context_limit, singleton still packs cleanly.
        batches_tight = sft.pack_batches(rows, max_batch_tokens=200_000, context_limit=sft.CTX_256K)
        for b in batches_tight:
            if len(b) > 1:
                self.assertLessEqual(sum(r.token_count for r in b), 200_000)
        b_260_tight = [b for b in batches_tight if any(r.token_count == 260_233 for r in b)][0]
        self.assertEqual(len(b_260_tight), 1)

    def test_rejects_sequence_over_context_limit(self):
        row = _make_row(0, bucket="3a_local_codex_3d_sim", group_id="g0", token_count=70_000)
        with self.assertRaises(ValueError):
            sft.pack_batches([row], max_batch_tokens=131_072, context_limit=sft.CTX_64K)


class TestBudgetLedgerAndSafetyGates(unittest.TestCase):
    def test_hard_cap_and_reconciliation(self):
        with tempfile.TemporaryDirectory() as td:
            bpath = Path(td) / "budget.jsonl"
            ledger = sft.BudgetLedger(bpath, cap_usd=3.00)

            # 1M tokens @ $1.50/1M = $1.50
            e1 = ledger.reserve(
                operation="forward_backward",
                model="thinkingmachines/Inkling-2-Small",
                tokens=1_000_000,
                stage="stage_a",
                step=1,
            )
            self.assertEqual(e1["reserve_microusd"], 1_500_000)
            self.assertAlmostEqual(ledger.reserved_usd, 1.50, places=6)

            # 500K tokens @ $3.00/1M = $1.50 -> cumulative $3.00 (exact cap allowed)
            e2 = ledger.reserve(
                operation="forward",
                model="thinkingmachines/Inkling-2-Small:peft:262144",
                tokens=500_000,
                stage="stage_b",
                step=0,
            )
            self.assertEqual(e2["cumulative_microusd"], 3_000_000)

            # Even 1 additional token at $1.50/1M must abort BEFORE writing!
            lines_before = bpath.read_text(encoding="utf-8").splitlines()
            with self.assertRaises(sft.BudgetExceededError):
                ledger.reserve(
                    operation="forward_backward",
                    model="thinkingmachines/Inkling-2-Small",
                    tokens=1,
                    stage="stage_a",
                    step=2,
                )
            lines_after = bpath.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines_before), len(lines_after))

            # Reload reconciles cleanly.
            reloaded = sft.BudgetLedger(bpath, cap_usd=3.00)
            self.assertEqual(reloaded.reserved_microusd, 3_000_000)

            # Tampering with cumulative_microusd triggers reconciliation error.
            tampered = json.loads(lines_after[-1])
            tampered["cumulative_microusd"] += 1
            bpath.write_text(lines_after[0] + "\n" + json.dumps(tampered) + "\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                sft.BudgetLedger(bpath, cap_usd=5.00)

    def test_free_tier_zero_cap_blocks_paid(self):
        with tempfile.TemporaryDirectory() as td:
            ledger = sft.BudgetLedger(Path(td) / "budget.jsonl", cap_usd=0.0)
            e = ledger.reserve(
                operation="forward_backward",
                model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
                tokens=32_000,
                stage="stage_a",
                step=1,
            )
            self.assertEqual(e["reserve_microusd"], 0)
            with self.assertRaises(sft.BudgetExceededError):
                ledger.reserve(
                    operation="forward_backward",
                    model="thinkingmachines/Inkling-2-Small",
                    tokens=100,
                    stage="stage_a",
                    step=2,
                )

    def test_execution_safety_gates(self):
        # Must pass --execute.
        with self.assertRaises(ValueError):
            sft.validate_execution_gates(planned_total_usd=0.0, execute=False, allow_paid=False, budget_usd=0.0)
        # Free run allowed with --execute alone.
        self.assertEqual(
            sft.validate_execution_gates(planned_total_usd=0.0, execute=True, allow_paid=False, budget_usd=None),
            0.0,
        )
        # Paid run blocked without --allow-paid.
        with self.assertRaises(ValueError):
            sft.validate_execution_gates(planned_total_usd=50.0, execute=True, allow_paid=False, budget_usd=60.0)
        # Paid run blocked without sufficient --budget-usd.
        with self.assertRaises(ValueError):
            sft.validate_execution_gates(planned_total_usd=50.0, execute=True, allow_paid=True, budget_usd=49.0)
        # Paid run allowed when --execute + --allow-paid + budget >= planned.
        self.assertEqual(
            sft.validate_execution_gates(planned_total_usd=50.0, execute=True, allow_paid=True, budget_usd=55.0),
            55.0,
        )


class TestCosineLRSchedule(unittest.TestCase):
    def test_warmup_and_cosine_decay(self):
        # Without warmup: step 1 == base_lr, final step == base_lr * min_lr_ratio.
        lrs = [
            sft.cosine_lr(step, 10, base_lr=1e-4, min_lr_ratio=0.1, warmup_steps=0)
            for step in range(1, 11)
        ]
        self.assertAlmostEqual(lrs[0], 1e-4, places=12)
        self.assertAlmostEqual(lrs[-1], 1e-5, places=12)
        for a, b in zip(lrs, lrs[1:]):
            self.assertGreaterEqual(a, b)

        # With warmup=3 over 10 steps: linear ramp 1..3, peak at 3, cosine decay to 10.
        lrs_w = [
            sft.cosine_lr(step, 10, base_lr=1e-4, min_lr_ratio=0.1, warmup_steps=3)
            for step in range(1, 11)
        ]
        self.assertAlmostEqual(lrs_w[0], 1e-4 / 3, places=12)
        self.assertAlmostEqual(lrs_w[1], 2e-4 / 3, places=12)
        self.assertAlmostEqual(lrs_w[2], 1e-4, places=12)
        self.assertAlmostEqual(lrs_w[-1], 1e-5, places=12)

        # Single step returns base_lr.
        self.assertAlmostEqual(
            sft.cosine_lr(1, 1, base_lr=2e-4, min_lr_ratio=0.1, warmup_steps=0),
            2e-4,
            places=12,
        )

    def test_linear_lr_decay_to_zero_and_warmup(self):
        # Without warmup: strictly linear decay from base_lr at step 1 to 0.0 at final step.
        lrs = [
            sft.scheduled_lr(step, 5, base_lr=1.2e-3, schedule="linear", min_lr_ratio=0.0, warmup_steps=0)
            for step in range(1, 6)
        ]
        expected = [1.2e-3, 0.9e-3, 0.6e-3, 0.3e-3, 0.0]
        for got, exp in zip(lrs, expected, strict=True):
            self.assertAlmostEqual(got, exp, places=12)

        # With warmup=2 over 6 steps: ramp 1..2, peak at 2, linear decay 2..6 to 0.0.
        lrs_w = [
            sft.scheduled_lr(step, 6, base_lr=1.0e-3, schedule="linear", min_lr_ratio=0.0, warmup_steps=2)
            for step in range(1, 7)
        ]
        expected_w = [0.5e-3, 1.0e-3, 0.75e-3, 0.5e-3, 0.25e-3, 0.0]
        for got, exp in zip(lrs_w, expected_w, strict=True):
            self.assertAlmostEqual(got, exp, places=12)

        # Single step returns base_lr.
        self.assertAlmostEqual(
            sft.scheduled_lr(1, 1, base_lr=1.2e-3, schedule="linear", min_lr_ratio=0.0, warmup_steps=0),
            1.2e-3,
            places=12,
        )

        with self.assertRaises(ValueError):
            sft.scheduled_lr(1, 10, base_lr=1e-3, schedule="constant")


class TestOptimizerAndPresets(unittest.TestCase):
    def _fake_tinker_types(self):
        class _Recorder:
            def __init__(self, **kwargs):
                self.kwargs = kwargs

        class DimuonOptimizerConfig(_Recorder):
            pass

        class DimuonParams(_Recorder):
            pass

        class AdamOptimizerConfig(_Recorder):
            pass

        class AdamParams(_Recorder):
            pass

        return types.SimpleNamespace(
            DimuonOptimizerConfig=DimuonOptimizerConfig,
            DimuonParams=DimuonParams,
            AdamOptimizerConfig=AdamOptimizerConfig,
            AdamParams=AdamParams,
        )

    def test_optimizer_config_and_params_dimuon_vs_adamw(self):
        ft = self._fake_tinker_types()

        cfg_d = sft.build_optimizer_config("dimuon", tinker_types=ft)
        self.assertIsInstance(cfg_d, ft.DimuonOptimizerConfig)
        self.assertEqual(cfg_d.kwargs, {})

        params_d = sft.build_optim_params("dimuon", learning_rate=1.2e-3, tinker_types=ft)
        self.assertIsInstance(params_d, ft.DimuonParams)
        self.assertEqual(
            params_d.kwargs,
            {"learning_rate": 1.2e-3, "beta1": 0.9, "grad_clip_norm": 0.0},
        )

        cfg_a = sft.build_optimizer_config("adamw", tinker_types=ft)
        self.assertIsInstance(cfg_a, ft.AdamOptimizerConfig)
        self.assertEqual(cfg_a.kwargs, {})

        params_a = sft.build_optim_params("adamw", learning_rate=1.3e-4, tinker_types=ft)
        self.assertIsInstance(params_a, ft.AdamParams)
        self.assertEqual(
            params_a.kwargs,
            {
                "learning_rate": 1.3e-4,
                "beta1": 0.9,
                "beta2": 0.95,
                "eps": 1e-12,
                "weight_decay": 0.0,
            },
        )

        self.assertAlmostEqual(sft.default_lr_for_optimizer("dimuon"), 1.2e-3, places=12)
        self.assertAlmostEqual(sft.default_lr_for_optimizer("adamw"), 1.3e-4, places=12)

        with self.assertRaises(ValueError):
            sft.build_optimizer_config("sgd", tinker_types=ft)
        with self.assertRaises(ValueError):
            sft.build_optim_params("sgd", learning_rate=1e-4, tinker_types=ft)

    def test_all_presets_including_loft_core_and_plan_identity(self):
        rows: list[sft.RowMeta] = []
        idx = 0
        for bucket in sft.BUCKETS:
            for g in range(10):
                rows.append(
                    _make_row(
                        idx,
                        bucket=bucket,
                        group_id=f"{bucket}_a_{g}",
                        token_count=8_000,
                        source_model="gemini-4-neon" if g % 2 == 0 else "gpt-6.3-astra",
                    )
                )
                idx += 1
                rows.append(
                    _make_row(
                        idx,
                        bucket=bucket,
                        group_id=f"{bucket}_b_{g}",
                        token_count=100_000,
                        source_model="gemini-4-neon" if g % 2 == 0 else "gpt-6.3-astra",
                    )
                )
                idx += 1

        for preset_name in sft.PRESETS:
            with self.subTest(preset=preset_name):
                plan = sft.build_plan(
                    rows,
                    prepared_path=Path("fake.jsonl"),
                    preset_name=preset_name,
                )
                cfg = plan["config"]
                self.assertEqual(cfg["optimizer"], "dimuon")
                self.assertEqual(cfg["lr_schedule"], "linear")
                self.assertAlmostEqual(cfg["lr"], 1.2e-3, places=12)
                self.assertAlmostEqual(cfg["min_lr_ratio"], 0.0, places=12)
                self.assertTrue(cfg["pipeline"])
                if preset_name == "smoke-free":
                    self.assertEqual(cfg["rank"], 32)
                    self.assertEqual(cfg["max_batch_tokens_64k"], 65_536)
                    self.assertEqual(cfg["max_seqs_per_batch"], {"stage_a": 2, "stage_b": 2})
                    self.assertEqual(plan["costs"]["total_usd"], 0.0)
                else:
                    self.assertEqual(cfg["rank"], 64)
                    self.assertEqual(cfg["max_batch_tokens_64k"], 393_216)
                    self.assertEqual(cfg["max_batch_tokens_256k"], 524_288)
                    self.assertEqual(cfg["max_seqs_per_batch"], {"stage_a": 32, "stage_b": 16})
                    self.assertEqual(cfg["eval_every"], 100)
                    self.assertEqual(cfg["save_every"], 25)
                    self.assertNotIn("5a_hf_larrisx_opus_halo", plan["by_bucket"])

        # loft-core drops 2b_local_loft_opus and 5a_hf_larrisx_opus_halo, and keeps 20% of 3a & 5b.
        core_plan = sft.build_plan(rows, prepared_path=Path("fake.jsonl"), preset_name="loft-core")
        self.assertNotIn("2b_local_loft_opus", core_plan["by_bucket"])
        self.assertNotIn("5a_hf_larrisx_opus_halo", core_plan["by_bucket"])
        self.assertIn("1_gold_tinker_rollouts_loft", core_plan["by_bucket"])
        self.assertIn("2a_local_loft_rollouts_serenity", core_plan["by_bucket"])
        self.assertIn("2c_local_codex_loft", core_plan["by_bucket"])
        self.assertIn("3b_local_agy_neon", core_plan["by_bucket"])
        self.assertIn("4_hf_3d_video", core_plan["by_bucket"])
        self.assertLess(
            core_plan["by_bucket"]["3a_local_codex_3d_sim"]["train_rows_total"],
            core_plan["by_bucket"]["2a_local_loft_rollouts_serenity"]["train_rows_total"],
        )
        self.assertLess(
            core_plan["by_bucket"]["5b_hf_frontier_general"]["train_rows_total"],
            core_plan["by_bucket"]["4_hf_3d_video"]["train_rows_total"],
        )

        # plan_sha256 must detect any change to optimizer, lr_schedule, pipeline, or max_seqs_per_batch.
        core_adamw = sft.build_plan(
            rows, prepared_path=Path("fake.jsonl"), preset_name="loft-core", optimizer="adamw"
        )
        core_cosine = sft.build_plan(
            rows, prepared_path=Path("fake.jsonl"), preset_name="loft-core", lr_schedule="cosine"
        )
        core_nopipe = sft.build_plan(
            rows, prepared_path=Path("fake.jsonl"), preset_name="loft-core", pipeline=False
        )
        self.assertAlmostEqual(core_adamw["config"]["lr"], 1.3e-4, places=12)
        self.assertNotEqual(core_plan["plan_sha256"], core_adamw["plan_sha256"])
        self.assertNotEqual(core_plan["plan_sha256"], core_cosine["plan_sha256"])
        self.assertNotEqual(core_plan["plan_sha256"], core_nopipe["plan_sha256"])

        # CLI defaults check.
        ap = sft.build_arg_parser()
        args = ap.parse_args(["plan", "--out-dir", "/tmp/x", "--preset", "loft-core"])
        self.assertEqual(args.optimizer, "dimuon")
        self.assertEqual(args.lr_schedule, "linear")
        self.assertTrue(args.pipeline)
        self.assertIsNone(args.lr)
        self.assertIsNone(args.rank)
        args_np = ap.parse_args(["plan", "--out-dir", "/tmp/x", "--no-pipeline", "--optimizer", "adamw"])
        self.assertFalse(args_np.pipeline)
        self.assertEqual(args_np.optimizer, "adamw")


class TestClockCyclePipelining(unittest.TestCase):
    def _write_synthetic_prepared(self, path: Path, n_rows: int = 8) -> list[sft.RowMeta]:
        with path.open("w", encoding="utf-8") as fh:
            for i in range(n_rows):
                rec = {
                    "schema_version": "loft.inkling.prepared.v1",
                    "key": f"row_{i:03d}",
                    "source_file": f"/Users/nicholasbardy/git/loft/out/rollouts/s_{i}.jsonl",
                    "source_model": "gemini-4-neon",
                    "source_spec_id": "test",
                    "source_study_id": f"study_{i:03d}",
                    "quality_label": "gold",
                    "model_label": "top",
                    "token_count": 6,
                    "trained_tokens": 3,
                    "overlap_masked_tokens": 0,
                    "tokens": [10, 11, 12, 13, 14, 15],
                    "mask": [0, 0, 0, 1, 1, 1],
                    "messages": [{"role": "user", "content": "hi"}],
                }
                fh.write(json.dumps(rec) + "\n")
        return sft.index_prepared_jsonl(path)

    def _make_fake_tinker(self, *, nan_on_step: int | None = None):
        trace: list[tuple[str, Any]] = []
        opt_params_seen: list[Any] = []

        class _Future:
            def __init__(self, tag: str, step_id: Any, payload: Any):
                self._tag = tag
                self._step_id = step_id
                self._payload = payload

            def result(self):
                trace.append((f"await_{self._tag}", self._step_id))
                return self._payload

        class _FakeClient:
            def __init__(self):
                self.fb_count = 0
                self.opt_count = 0

            def forward_backward(self, datums, loss_fn):
                self.fb_count += 1
                step_id = self.fb_count
                trace.append(("submit_fb", step_id))
                outputs = []
                for d in datums:
                    n = len(d["loss_fn_inputs"]["target_tokens"])
                    if nan_on_step == step_id:
                        outputs.append({"logprobs": [-0.5] * (n - 1) + [float("nan")]})
                    else:
                        outputs.append({"logprobs": [-0.5] * n})
                return _Future("fb", step_id, types.SimpleNamespace(loss_fn_outputs=outputs))

            def optim_step(self, params):
                self.opt_count += 1
                step_id = self.opt_count
                opt_params_seen.append(params)
                trace.append(("submit_opt", step_id))
                return _Future("opt", step_id, types.SimpleNamespace(ok=True))

            def forward(self, datums, loss_fn):
                trace.append(("val_forward", len(datums)))
                outputs = [
                    {"logprobs": [-0.25] * len(d["loss_fn_inputs"]["target_tokens"])}
                    for d in datums
                ]
                return _Future("val", len(datums), types.SimpleNamespace(loss_fn_outputs=outputs))

            def save_state(self, *, name, user_metadata):
                trace.append(("save_state", name))
                return _Future("save_state", name, types.SimpleNamespace(path=f"tinker://{name}"))

            def save_weights_for_sampler(self, *, name, user_metadata):
                trace.append(("save_sampler", name))
                return _Future("save_sampler", name, types.SimpleNamespace(path=f"tinker://{name}"))

        class _ParamRecorder:
            def __init__(self, kind: str, **kwargs):
                self.kind = kind
                self.kwargs = kwargs

        fake_tinker_mod = types.SimpleNamespace(
            ModelInput=types.SimpleNamespace(from_ints=lambda ints: list(ints)),
            Datum=lambda *, model_input, loss_fn_inputs: {
                "model_input": model_input,
                "loss_fn_inputs": loss_fn_inputs,
            },
        )
        fake_tinker_types = types.SimpleNamespace(
            DimuonOptimizerConfig=lambda: _ParamRecorder("DimuonOptimizerConfig"),
            DimuonParams=lambda **kw: _ParamRecorder("DimuonParams", **kw),
            AdamOptimizerConfig=lambda: _ParamRecorder("AdamOptimizerConfig"),
            AdamParams=lambda **kw: _ParamRecorder("AdamParams", **kw),
        )
        return _FakeClient(), fake_tinker_mod, fake_tinker_types, trace, opt_params_seen

    def test_pipelined_submission_order_and_barrier_flushing(self):
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            prep = td_path / "prepared.jsonl"
            rows = self._write_synthetic_prepared(prep, n_rows=8)

            plan = sft.build_plan(
                rows,
                prepared_path=prep,
                preset_name="full-clean",
                model_override="thinkingmachines/Inkling-2-Mini:peft:65536:free",
                two_stage_override=False,
                val_frac=0.25,
                max_val_rows=2,
                optimizer="dimuon",
                lr_schedule="linear",
                lr=1.2e-3,
                min_lr_ratio=0.0,
                warmup_steps=0,
                max_seqs_per_batch_64k=1,
                pipeline=True,
                eval_every=3,
                save_every=3,
                seed=7,
            )
            sched_a = plan["schedule"]["stage_a"]
            self.assertEqual(len(sched_a["batches"]), 6)
            self.assertEqual(sched_a["save_steps"], [3, 6])
            self.assertEqual(sched_a["eval_steps"], [0, 3, 6])

            client, ft_mod, ft_types, trace, opt_params = self._make_fake_tinker()
            ledger = sft.BudgetLedger(td_path / "budget.jsonl", cap_usd=0.0)
            state = {
                "stage": "stage_a",
                "stage_step": 0,
                "global_step": 0,
                "latest_state_path": None,
                "latest_sampler_path": None,
                "stage_a_final_state_path": None,
                "stage_a_final_sampler_path": None,
            }
            with prep.open("rb") as fh, contextlib.redirect_stdout(io.StringIO()):
                last_loss, last_val = sft.run_stage_steps(
                    client=client,
                    stage_name="stage_a",
                    stage_model=sched_a["model"],
                    stage_ctx=sched_a["context_limit"],
                    batches=sched_a["batches"],
                    start_step=0,
                    eval_steps=set(sched_a["eval_steps"]),
                    save_steps=set(sched_a["save_steps"]),
                    val_refs=plan["schedule"]["val_le64k"],
                    max_val_batch=plan["config"]["max_batch_tokens_64k"],
                    fh=fh,
                    ledger=ledger,
                    plan=plan,
                    state=state,
                    state_path=td_path / "state.json",
                    events_path=td_path / "events.jsonl",
                    run_name="pipe-test",
                    tinker_mod=ft_mod,
                    tinker_types=ft_types,
                )

            self.assertAlmostEqual(last_loss, 0.5, places=6)
            self.assertAlmostEqual(last_val["val_nll"], 0.25, places=6)
            self.assertEqual(state["stage_step"], 6)
            self.assertEqual(state["global_step"], 6)

            # Verify every step submits forward_backward and optim_step strictly back-to-back.
            for k in range(1, 7):
                idx_fb = trace.index(("submit_fb", k))
                idx_opt = trace.index(("submit_opt", k))
                self.assertEqual(idx_opt, idx_fb + 1, f"step {k} must submit opt right after fb")

            # Verify 1-step lookahead: step 2 submitted BEFORE step 1 awaited; step 3 BEFORE step 2;
            # step 5 BEFORE step 4; step 6 BEFORE step 5.
            for k in (1, 2, 4, 5):
                self.assertLess(
                    trace.index(("submit_opt", k + 1)),
                    trace.index(("await_fb", k)),
                    f"step {k+1} should be submitted before awaiting step {k}",
                )

            # Verify clean barrier flush at step 3: step 3 fully drained BEFORE checkpoint,
            # validation, and submitting step 4!
            idx_await_opt_3 = trace.index(("await_opt", 3))
            idx_save_3 = trace.index(("save_state", "pipe-test-stage_a-step0003"))
            idx_val_3 = trace.index(("val_forward", 2))
            idx_submit_4 = trace.index(("submit_fb", 4))
            self.assertLess(idx_await_opt_3, idx_save_3)
            self.assertLess(idx_save_3, idx_val_3)
            self.assertLess(idx_val_3, idx_submit_4)

            # Verify clean barrier flush at final step 6 BEFORE final checkpoint & validation.
            idx_await_opt_6 = trace.index(("await_opt", 6))
            idx_save_6 = trace.index(("save_state", "pipe-test-stage_a-step0006"))
            self.assertLess(idx_await_opt_6, idx_save_6)

            # Verify DimuonParams used on all 6 steps with linear LR decaying to 0.0.
            self.assertEqual(len(opt_params), 6)
            self.assertTrue(all(p.kind == "DimuonParams" for p in opt_params))
            self.assertAlmostEqual(opt_params[0].kwargs["learning_rate"], 1.2e-3, places=12)
            self.assertAlmostEqual(opt_params[-1].kwargs["learning_rate"], 0.0, places=12)

    def test_no_pipeline_still_pairs_fb_and_opt_and_aborts_on_nan(self):
        with tempfile.TemporaryDirectory() as td:
            td_path = Path(td)
            prep = td_path / "prepared.jsonl"
            rows = self._write_synthetic_prepared(prep, n_rows=6)

            plan = sft.build_plan(
                rows,
                prepared_path=prep,
                preset_name="full-clean",
                model_override="thinkingmachines/Inkling-2-Mini:peft:65536:free",
                two_stage_override=False,
                val_frac=0.0,
                max_val_rows=0,
                optimizer="adamw",
                lr_schedule="linear",
                warmup_steps=0,
                max_seqs_per_batch_64k=1,
                pipeline=False,
                eval_every=10,
                save_every=10,
                seed=7,
            )
            sched_a = plan["schedule"]["stage_a"]
            client, ft_mod, ft_types, trace, opt_params = self._make_fake_tinker(nan_on_step=2)
            ledger = sft.BudgetLedger(td_path / "budget.jsonl", cap_usd=0.0)
            state = {"stage": "stage_a", "stage_step": 0, "global_step": 0}

            with prep.open("rb") as fh, contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaises(ValueError):
                    sft.run_stage_steps(
                        client=client,
                        stage_name="stage_a",
                        stage_model=sched_a["model"],
                        stage_ctx=sched_a["context_limit"],
                        batches=sched_a["batches"],
                        start_step=0,
                        eval_steps=set(sched_a["eval_steps"]),
                        save_steps=set(sched_a["save_steps"]),
                        val_refs=[],
                        max_val_batch=plan["config"]["max_batch_tokens_64k"],
                        fh=fh,
                        ledger=ledger,
                        plan=plan,
                        state=state,
                        state_path=td_path / "state.json",
                        events_path=td_path / "events.jsonl",
                        run_name="nopipe-nan-test",
                        tinker_mod=ft_mod,
                        tinker_types=ft_types,
                    )

            # Step 1 paired fb+opt and resolved before step 2; step 2 hit NaN and aborted BEFORE step 3!
            self.assertEqual(trace.index(("submit_opt", 1)), trace.index(("submit_fb", 1)) + 1)
            self.assertLess(trace.index(("await_opt", 1)), trace.index(("submit_fb", 2)))
            self.assertEqual(trace.index(("submit_opt", 2)), trace.index(("submit_fb", 2)) + 1)
            self.assertNotIn(("submit_fb", 3), trace)
            self.assertTrue(all(p.kind == "AdamParams" for p in opt_params))


class TestShiftedDatumAndNLL(unittest.TestCase):
    def test_shifted_alignment_and_batch_normalization(self):
        # Seq 1: 5 tokens, mask[1:] has 2 trained tokens (positions 2 and 4 in original mask).
        m1 = _make_row(0, bucket="1_gold_tinker_rollouts_loft", group_id="g0", token_count=5, trained_tokens=2)
        p1 = sft.SequencePayload(meta=m1, tokens=[100, 101, 102, 103, 104], mask=[1, 0, 1, 0, 1])

        # Seq 2: 4 tokens, mask[1:] has 3 trained tokens.
        m2 = _make_row(1, bucket="1_gold_tinker_rollouts_loft", group_id="g1", token_count=4, trained_tokens=3)
        p2 = sft.SequencePayload(meta=m2, tokens=[200, 201, 202, 203], mask=[0, 1, 1, 1])

        specs = sft.build_batch_datum_specs([p1, p2], normalize_by_batch=True)
        self.assertEqual(len(specs), 2)

        # Divisor = 2 + 3 = 5. Note mask[0]=1 in p1 is dropped by shifting mask[1:]!
        self.assertEqual(specs[0]["input_tokens"], [100, 101, 102, 103])
        self.assertEqual(specs[0]["target_tokens"], [101, 102, 103, 104])
        self.assertEqual(specs[0]["weights"], [0.0, 0.2, 0.0, 0.2])

        self.assertEqual(specs[1]["input_tokens"], [200, 201, 202])
        self.assertEqual(specs[1]["target_tokens"], [201, 202, 203])
        self.assertEqual(specs[1]["weights"], [0.2, 0.2, 0.2])

        # Total weights across batch sum to exactly 1.0.
        total_weight = sum(w for s in specs for w in s["weights"])
        self.assertAlmostEqual(total_weight, 1.0, places=12)

        # Exact assistant-token NLL ignores mask[1:] == 0 positions.
        lp1 = [-999.0, -0.5, -888.0, -1.5]
        lp2 = [-1.0, -2.0, -3.0]
        nll, count = sft.compute_assistant_nll([p1, p2], [lp1, lp2])
        self.assertEqual(count, 5)
        self.assertAlmostEqual(nll, (0.5 + 1.5 + 1.0 + 2.0 + 3.0) / 5.0, places=12)

        # Non-finite logprobs must raise.
        with self.assertRaises(ValueError):
            sft.compute_assistant_nll([p1], [[-0.1, float("nan"), -0.2, -0.3]])


if __name__ == "__main__":
    unittest.main()
