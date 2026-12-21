#!/usr/bin/env python3
"""Unit tests for Stage 3 Loft-Seeded Multi-Turn RL environment and trainer."""
from __future__ import annotations

import json
import math
from pathlib import Path
import sys
import tempfile
import unittest

TOOLS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import inkling_loft_rl as rl_train
import loft_rl_env as rl_env


UPGRADED_LANTERN_SCENE = """use stdlib::sdf::solid::{box_sdf, sphere, capsule}
use stdlib::materials::bsdf::{lambert, ggx, emit_lobe, coat}
use stdlib::integrators::direct::{sun_sky}

fn night_sky(rd: rgb, sun: rgb) -> rgb {
  let horizon = exp(-4.5 * abs(rd.y))
  mix([0.04, 0.06, 0.14], [0.22, 0.16, 0.24], horizon)
}

kind Shrine @World () {
  trace(p) {
    let plinth = box_sdf(p - [0, 0.10, 0]@World, [0.58, 0.10, 0.46])
    let step_base = box_sdf(p - [0, 0.02, 0]@World, [0.70, 0.04, 0.56])
    let left = capsule(p, [-0.43, 0.15, 0]@World, [-0.43, 1.15, 0]@World, 0.045)
    let right = capsule(p, [0.43, 0.15, 0]@World, [0.43, 1.15, 0]@World, 0.045)
    let roof = box_sdf(p - [0, 1.22, 0]@World, [0.64, 0.08, 0.46])
    let finial = sphere(p - [0, 1.34, 0]@World, 0.07)
    let lantern = sphere(p - [0, 0.76, 0]@World, 0.25)
    min(min(min(plinth, step_base), min(roof, finial)), min(min(left, right), lantern))
  }
  material(p, n) {
    let paper = 1.0 - smoothstep(0.24, 0.27, length(p - [0, 0.76, 0]@World))
    let ribs = 0.72 + 0.28 * cos(93.0 * p.y)
    let flicker = 0.90 + 0.10 * sin(3.5 * time / 1s)
    let cedar = ggx([0.18, 0.06, 0.028], 0.42, 0.05) + coat(0.25, 0.15)
    cedar + emit_lobe([1.9, 0.58, 0.12] * paper * ribs * flicker)
  }
}

kind Ground @World () {
  trace(p) = box_sdf(p - [0, -0.09, 0]@World, [4, 0.08, 4])
  material(p, n) = ggx([0.14, 0.17, 0.19], 0.65, 0.05)
}

build {
  emit Shrine()
  emit Ground()
}

schedule VisLantern {
  orbit(at: [0, 0.60, 0]@World, radius: 3.0m, height: 0.72m, period: 32s, fov: 40deg)
  cull_indirect(Shrine, Ground)
  render_bundle(Vis64) { draw_indirect(Shrine, Ground) }
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.45, 0.75, 0.35])
  tonemap_aces(ColorHdr, sky: night_sky)
}
"""

BROKEN_LANTERN_SCENE = """use stdlib::sdf::solid::{box_sdf, sphere}
use stdlib::materials::bsdf::{lambert}

kind Shrine @World () {
  trace(p) = nonexistent_sdf_fn(p)
  material(p, n) = lambert([0.2, 0.2, 0.2])
}

camera Main { at: [0, 0.5, 0]@World, radius: 3.0m, height: 0.7m, period: 32s, fov: 40deg }

build {
  emit Shrine()
}
"""


class TestLoftRLTaskBank(unittest.TestCase):
    def test_task_bank_schema_and_seeds(self):
        tasks_path = REPO_ROOT / "training" / "rl" / "loft_rl_tasks.jsonl"
        self.assertTrue(tasks_path.is_file(), f"Missing {tasks_path}")
        tasks = rl_env.load_rl_tasks(tasks_path)
        self.assertEqual(len(tasks), 18)

        task_ids = [t.task_id for t in tasks]
        self.assertEqual(len(set(task_ids)), 18, "Duplicate task_id in loft_rl_tasks.jsonl")

        seeded = [t for t in tasks if t.seed_scene is not None]
        cinematics = [t for t in tasks if t.family == "cinematics"]
        self.assertEqual(len(seeded), 12)
        self.assertEqual(len(cinematics), 6)

        for t in seeded:
            seed_path = REPO_ROOT / t.seed_scene
            self.assertTrue(seed_path.is_file(), f"Seed scene missing: {seed_path}")
            self.assertTrue(t.brief and t.goal and t.measure)

        for t in cinematics:
            self.assertIsNone(t.seed_scene)
            self.assertTrue(t.video_motion)
            self.assertTrue(t.brief and t.goal and t.measure)


class TestLoftRLEnvEndToEnd(unittest.TestCase):
    def setUp(self) -> None:
        self.tasks = {
            t.task_id: t
            for t in rl_env.load_rl_tasks(REPO_ROOT / "training" / "rl" / "loft_rl_tasks.jsonl")
        }
        self.lantern_task = self.tasks["seed_raymarch_lantern"]
        self.seed_src = (REPO_ROOT / "training" / "seeds" / "raymarch_lantern.loft").read_text(encoding="utf-8")

    def test_anti_cheat_copy_paste_gets_zero_craft(self):
        with rl_env.LoftRLEnv(self.lantern_task, repo_root=REPO_ROOT, max_turns=2, enable_render=False) as env:
            msgs = env.reset()
            self.assertEqual(msgs[0]["role"], "system")
            self.assertIn("Gemini 4 Neon", msgs[0]["content"])
            self.assertIn("GPT-6.3 Astra", msgs[0]["content"])

            copy_reply = (
                "I will keep the existing lantern shrine unchanged.\n\n"
                f'<file path="scene.loft">\n{self.seed_src}\n</file>'
            )
            outcome = env.step(copy_reply)
            self.assertTrue(outcome.breakdown.compile_pass)
            self.assertTrue(outcome.breakdown.anti_cheat_copy)
            self.assertEqual(outcome.breakdown.r_craft, 0.0)
            self.assertFalse(outcome.done)
            self.assertIn("[tool_result]", outcome.feedback_text)
            self.assertIn("identical", outcome.feedback_text.lower())

    def test_genuine_upgrade_gets_high_reward(self):
        with rl_env.LoftRLEnv(self.lantern_task, repo_root=REPO_ROOT, max_turns=2, enable_render=False) as env:
            env.reset()
            reply = (
                "Plan: Replace the default implicit march with an explicit Vis64 visibility-buffer "
                "schedule using `shade_tiles` with `sun_sky`, refine the shrine silhouette with "
                "capsule pillars, a stepped plinth, and roof finial, and upgrade the cedar + flickering "
                "paper lantern materials with GGX + clearcoat.\n\n"
                f'<file path="scene.loft">\n{UPGRADED_LANTERN_SCENE}\n</file>'
            )
            outcome = env.step(reply)
            bd = outcome.breakdown
            self.assertTrue(bd.compile_pass, f"Expected compile pass, stderr={outcome.check_result.stderr if outcome.check_result else ''}")
            self.assertFalse(bd.anti_cheat_copy)
            self.assertGreater(bd.r_compile, 0.40)
            self.assertGreater(bd.r_craft, 0.24)
            self.assertGreater(bd.r_format, 0.08)
            self.assertGreater(bd.r_efficiency, 0.08)
            self.assertGreater(outcome.reward, 0.85)
            self.assertTrue(outcome.done)

    def test_broken_turn1_recovers_on_turn2(self):
        with rl_env.LoftRLEnv(self.lantern_task, repo_root=REPO_ROOT, max_turns=2, enable_render=False) as env:
            env.reset()
            bad_reply = (
                "Drafting a vis-buffer lantern upgrade.\n\n"
                f'<file path="scene.loft">\n{BROKEN_LANTERN_SCENE}\n</file>'
            )
            out1 = env.step(bad_reply)
            self.assertFalse(out1.breakdown.compile_pass)
            self.assertEqual(out1.breakdown.r_craft, 0.0)
            self.assertFalse(out1.done)
            self.assertIn("[tool_result]", out1.feedback_text)
            self.assertIn("nonexistent_sdf_fn", out1.feedback_text)

            fix_reply = (
                "Fixed the unknown SDF function and wired the full Vis64 visibility schedule.\n\n"
                f'<file path="scene.loft">\n{UPGRADED_LANTERN_SCENE}\n</file>'
            )
            out2 = env.step(fix_reply)
            self.assertTrue(out2.breakdown.compile_pass)
            self.assertGreater(out2.breakdown.r_craft, 0.24)
            self.assertGreater(out2.reward, out1.reward + 0.5)
            self.assertTrue(out2.done)

    def test_path_traversal_rejected(self):
        files, fmt, unsafe = rl_env.extract_files(
            'Trying escape:\n<file path="../../evil.loft">kind A @World () {}</file>'
        )
        self.assertTrue(unsafe)
        self.assertEqual(files, {})
        self.assertEqual(fmt, "none")


class TestRLMathAndGuards(unittest.TestCase):
    def test_group_relative_advantages_and_constant_filtering(self):
        rewards = [0.1, 0.5, 0.9, 0.5]
        advs = rl_train.compute_group_advantages(rewards)
        self.assertAlmostEqual(sum(advs), 0.0, places=5)
        self.assertLess(advs[0], 0.0)
        self.assertAlmostEqual(advs[1], 0.0, places=5)
        self.assertGreater(advs[2], 0.0)
        # Verify exact std formula: mean=0.5, var=(0.16+0+0.16+0)/4=0.08, std=sqrt(0.08)
        expected_max = (0.9 - 0.5) / (math.sqrt(0.08) + 1e-6)
        self.assertAlmostEqual(advs[2], expected_max, places=6)

        # Constant group gets all zeros and is filtered out
        const_rewards = [0.45, 0.45, 0.45, 0.45]
        self.assertEqual(rl_train.compute_group_advantages(const_rewards), [0.0, 0.0, 0.0, 0.0])

        kept, skipped = rl_train.filter_constant_reward_groups(
            [const_rewards, rewards, [0.0, 0.0]],
            rewards_fn=lambda g: g,
        )
        self.assertEqual(len(kept), 1)
        self.assertEqual(skipped, 2)
        self.assertEqual(kept[0], rewards)

    def test_multiturn_observation_masking_and_prefix_merging(self):
        # Turn 0: obs=[10, 11, 12], act=[100, 101]
        # Turn 1: obs extends Turn 0 with [tool_result] tokens [20, 21], act=[200, 201, 202]
        t0 = rl_train.TurnRecord(
            prompt_tokens=[10, 11, 12],
            action_tokens=[100, 101],
            action_logprobs=[-0.5, -0.25],
        )
        t1 = rl_train.TurnRecord(
            prompt_tokens=[10, 11, 12, 100, 101, 20, 21],
            action_tokens=[200, 201, 202],
            action_logprobs=[-0.4, -0.3, -0.1],
        )
        adv_val = 1.25
        datums = rl_train.assemble_multiturn_datum_arrays([t0, t1], advantage=adv_val)
        self.assertEqual(len(datums), 1, "Prefix-extending turns should merge into one datum")
        d = datums[0]
        # Full sequence: [10, 11, 12, 100, 101, 20, 21, 200, 201, 202]
        # Targets (left-shifted): [11, 12, 100, 101, 20, 21, 200, 201, 202]
        self.assertEqual(d["input_tokens"], [10, 11, 12, 100, 101, 20, 21, 200, 201])
        self.assertEqual(d["target_tokens"], [11, 12, 100, 101, 20, 21, 200, 201, 202])
        self.assertEqual(d["mask"], [0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 1.0])
        self.assertEqual(d["advantages"], [0.0, 0.0, adv_val, adv_val, 0.0, 0.0, adv_val, adv_val, adv_val])
        self.assertEqual(d["logprobs"], [0.0, 0.0, -0.5, -0.25, 0.0, 0.0, -0.4, -0.3, -0.1])

    def test_budget_ledger_guards(self):
        with tempfile.TemporaryDirectory() as td:
            ledger_path = Path(td) / "budget.jsonl"

            # Without --allow-paid, any non-zero cost is blocked before submission
            free_only = rl_train.BudgetLedger(ledger_path, max_budget_usd=5.0, allow_paid=False)
            free_only.check_pre_submission(0.0, label="free_step")
            with self.assertRaises(rl_train.BudgetGuardError):
                free_only.check_pre_submission(0.01, label="paid_step")

            # With --allow-paid, cap is enforced across persisted JSONL entries
            paid = rl_train.BudgetLedger(ledger_path, max_budget_usd=1.00, allow_paid=True)
            paid.check_pre_submission(0.60, label="step_1")
            paid.record(step=1, event="rl_step", model="thinkingmachines/Inkling-2-Small",
                        estimated_usd=0.60, actual_usd=0.65, tokens={"sample": 50000})

            # Reloading from disk preserves cumulative spend
            reloaded = rl_train.BudgetLedger(ledger_path, max_budget_usd=1.00, allow_paid=True)
            self.assertAlmostEqual(reloaded.spent_usd, 0.65, places=6)
            with self.assertRaises(rl_train.BudgetGuardError):
                reloaded.check_pre_submission(0.40, label="step_2_over_cap")

    def test_plan_dry_run_presets(self):
        ap = rl_train.build_parser()
        for preset, expected_free in [("smoke-free", True), ("pilot", False)]:
            args = ap.parse_args(["plan", "--preset", preset])
            cfg = rl_train.resolve_config(args)
            report = rl_train.build_plan_report(cfg)
            self.assertEqual(report["preset"], preset)
            self.assertEqual(report["optimizer"], "dimuon")
            self.assertEqual(report["docs_mode"], "both")
            self.assertEqual(report["tasks"]["total"], 18)
            if expected_free:
                self.assertEqual(report["cost_estimate"]["expected"]["estimated_usd"], 0.0)
                self.assertFalse(report["guards"]["requires_allow_paid"])
            else:
                self.assertGreater(report["cost_estimate"]["expected"]["estimated_usd"], 0.0)
                self.assertTrue(report["guards"]["requires_allow_paid"])

    def test_optimizer_config_params_and_docs_mode_resolution(self):
        class FakeTinkerTypes:
            class DimuonOptimizerConfig:
                def __init__(self) -> None:
                    self.kind = "dimuon_config"

            class AdamOptimizerConfig:
                def __init__(self) -> None:
                    self.kind = "adamw_config"

            class DimuonParams:
                def __init__(self, *, learning_rate: float, beta1: float, grad_clip_norm: float) -> None:
                    self.kind = "dimuon_params"
                    self.learning_rate = learning_rate
                    self.beta1 = beta1
                    self.grad_clip_norm = grad_clip_norm

            class AdamParams:
                def __init__(self, *, learning_rate: float) -> None:
                    self.kind = "adamw_params"
                    self.learning_rate = learning_rate

        ap = rl_train.build_parser()

        # Calibrated default LRs when --lr is omitted
        expected_lrs = [
            ("smoke-free", "dimuon", 2e-4),
            ("smoke-free", "adamw", 2e-5),
            ("pilot", "dimuon", 5e-4),
            ("pilot", "adamw", 1.5e-5),
            ("full", "dimuon", 5e-4),
            ("full", "adamw", 1.5e-5),
        ]
        for preset, opt, exp_lr in expected_lrs:
            args = ap.parse_args(["plan", "--preset", preset, "--optimizer", opt])
            cfg = rl_train.resolve_config(args)
            self.assertEqual(cfg.optimizer, opt)
            self.assertAlmostEqual(cfg.learning_rate, exp_lr, places=10)
            report = rl_train.build_plan_report(cfg)
            self.assertEqual(report["optimizer"], opt)
            self.assertAlmostEqual(report["learning_rate"], exp_lr, places=10)

        # Explicit --lr override beats optimizer defaults
        override_cfg = rl_train.resolve_config(
            ap.parse_args(["plan", "--preset", "pilot", "--optimizer", "dimuon", "--lr", "3.5e-4"])
        )
        self.assertAlmostEqual(override_cfg.learning_rate, 3.5e-4, places=10)

        # Optimizer config + per-step params construction
        dimuon_cfg = rl_train.build_optimizer_config("dimuon", tinker_types=FakeTinkerTypes)
        adamw_cfg = rl_train.build_optimizer_config("adamw", tinker_types=FakeTinkerTypes)
        self.assertEqual(dimuon_cfg.kind, "dimuon_config")
        self.assertEqual(adamw_cfg.kind, "adamw_config")

        dimuon_params = rl_train.build_optim_params(
            "dimuon", learning_rate=5e-4, tinker_types=FakeTinkerTypes
        )
        self.assertEqual(dimuon_params.kind, "dimuon_params")
        self.assertAlmostEqual(dimuon_params.learning_rate, 5e-4, places=10)
        self.assertAlmostEqual(dimuon_params.beta1, 0.9, places=10)
        self.assertAlmostEqual(dimuon_params.grad_clip_norm, 0.0, places=10)

        adamw_params = rl_train.build_optim_params(
            "adamw", learning_rate=1.5e-5, tinker_types=FakeTinkerTypes
        )
        self.assertEqual(adamw_params.kind, "adamw_params")
        self.assertAlmostEqual(adamw_params.learning_rate, 1.5e-5, places=10)

        with self.assertRaises(ValueError):
            rl_train.build_optimizer_config("sgd", tinker_types=FakeTinkerTypes)
        with self.assertRaises(ValueError):
            rl_train.build_optim_params("sgd", learning_rate=1e-4, tinker_types=FakeTinkerTypes)

        # --docs-mode resolution across all valid modes
        for mode in ("both", "open", "closed"):
            cfg = rl_train.resolve_config(ap.parse_args(["plan", "--preset", "smoke-free", "--docs-mode", mode]))
            self.assertEqual(cfg.docs_mode, mode)
            report = rl_train.build_plan_report(cfg)
            self.assertEqual(report["docs_mode"], mode)

        # Checkpoint user_metadata strictly stringified (no ints/floats/None)
        meta = rl_train.stringify_user_metadata(
            {"step": 3, "mean_reward": 0.8125, "optimizer": "dimuon", "init": None}
        )
        self.assertEqual(meta, {"step": "3", "mean_reward": "0.8125", "optimizer": "dimuon"})
        self.assertTrue(all(isinstance(k, str) and isinstance(v, str) for k, v in meta.items()))


if __name__ == "__main__":
    unittest.main()
