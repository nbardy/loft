#!/usr/bin/env python3
"""Unit tests for tools/inkling_persona_eval.py and training/eval/loft_cinematics_eval.jsonl."""
from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest

TOOLS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import inkling_persona_eval as ipe
import trace_to_sft as tts


class _MockTokenizer:
    """Minimal mock mimicking tml_v0 special channel token IDs."""

    VOCAB = {
        200001: "<|content_thinking|>",
        200002: "<|content_text|>",
        200003: "<|end_turn|>",
        10: "Plan ",
        11: "the ",
        12: "SDF.",
        20: "Here ",
        21: "is ",
        22: "the ",
        23: "scene.",
    }

    def decode(self, ids: list[int]) -> str:
        return "".join(self.VOCAB.get(i, "") for i in ids)


class TestLoftCinematicsEvalSuite(unittest.TestCase):
    def test_eval_jsonl_schema_and_all_seeds_pass_loft_check(self):
        tasks = ipe.load_eval_tasks(ipe.DEFAULT_EVAL_FILE)
        self.assertEqual(len(tasks), 8)
        expected_ids = {
            "shrine_lantern_cinematic",
            "basalt_monolith_lighting",
            "sunset_lighthouse_atmosphere",
            "glass_jellyfish_pulse",
            "clockwork_beetle_stride",
            "obsidian_totem_portrait",
            "celadon_teapot_studio",
            "aurora_crystal_prism",
        }
        self.assertEqual({t["id"] for t in tasks}, expected_ids)

        loft_bin = ipe.find_loft_binary()
        seed_count = 0
        for task in tasks:
            self.assertIsInstance(task["category"], str)
            self.assertTrue(task["title"].strip())
            self.assertTrue(task["prompt"].strip())
            self.assertIsInstance(task["expected_features"], list)
            self.assertGreaterEqual(len(task["expected_features"]), 3)
            self.assertIsInstance(task["video_motion"], bool)
            seed_rel = task.get("seed_scene")
            if seed_rel is not None:
                seed_count += 1
                seed_path = REPO_ROOT / seed_rel
                self.assertTrue(seed_path.is_file(), f"Missing seed_scene: {seed_path}")
                res = ipe.verify_loft_code(
                    {seed_path.name: seed_path.read_text(encoding="utf-8")},
                    seed_path.name,
                    loft_bin=loft_bin,
                )
                self.assertTrue(
                    res["compile_pass"],
                    f"Seed {seed_rel} failed loft check: {res['error_message']}",
                )
                self.assertIsNotNone(res["max_derived_L"])
        self.assertEqual(seed_count, 6)


class TestPromptArms(unittest.TestCase):
    def test_prompt_arms_verbatim_and_composed(self):
        neutral = ipe.build_system_prompt("neutral")
        neon = ipe.build_system_prompt("neon_only")
        astra = ipe.build_system_prompt("astra63_only")
        composed = ipe.build_system_prompt("composed_neon_astra")

        # Neutral contains Loft authoring context without persona or SFT thinking caveat.
        self.assertIn("Loft v1.0", neutral)
        self.assertNotIn("Gemini 4 Neon", neutral)
        self.assertNotIn("GPT-6.3 Astra", neutral)
        self.assertNotIn("Thinking traces are mostly omitted", neutral)

        # Single-model arms mirror exact verbatim SFT personas from trace_to_sft.py.
        self.assertIn(tts.persona_block_for("gemini-4-neon"), neon)
        self.assertIn(tts.THINKING_NOTE, neon)
        self.assertIn(tts.persona_block_for("gpt-6.3-astra"), astra)
        self.assertIn(tts.THINKING_NOTE, astra)

        # Composed arm blends Neon + Astra 6.3 strengths and omits SFT thinking-omitted caveat.
        self.assertIn("Gemini 4 Neon", composed)
        self.assertIn("GPT-6.3 Astra", composed)
        self.assertIn("keeps scope from growing" if "keeps scope" in composed else "keep scope from growing", composed)
        self.assertIn("scientific method", composed)
        self.assertIn("exceptional at math", composed)
        self.assertIn("AAA 3D artist", composed)
        self.assertNotIn("Thinking traces are mostly omitted", composed)
        self.assertNotIn("internal monologue is largely absent", composed)
        self.assertNotIn("still frustrating", composed)

    def test_invalid_arm_raises(self):
        with self.assertRaises(ValueError):
            ipe.build_system_prompt("unknown_arm")


class TestCodeExtraction(unittest.TestCase):
    def test_extract_file_tags_loft_and_wgsl_with_path_sanitization(self):
        response = (
            "Here is the upgraded prism scene.\n"
            '<file path="../../hero/prism.loft">\n'
            "use stdlib::sdf::solid::{box_sdf}\n"
            "kind A @World () { trace(p) = box_sdf(p, [1,1,1]); material(p,n) = lambert([0.5,0.5,0.5]) }\n"
            "build { emit A() }\n"
            "</file>\n"
            '<file path="shaders/prism_disp.wgsl">\n'
            "fn disp(x: f32) -> f32 { return x * 0.5; }\n"
            "</file>\n"
        )
        art = ipe.extract_code_artifacts(response)
        self.assertEqual(art["primary_loft_path"], "hero/prism.loft")
        self.assertIn("hero/prism.loft", art["files"])
        self.assertIn("shaders/prism_disp.wgsl", art["files"])
        self.assertNotIn("..", art["primary_loft_path"])

    def test_extract_fenced_blocks_picks_full_scene_and_maps_unnamed_wgsl(self):
        response = (
            "Brief note on lighting.\n"
            "```loft\n"
            "// small helper snippet\n"
            "fn pulse(t: f) -> f { 0.5 + 0.5 * sin(t) }\n"
            "```\n"
            "Full runnable scene:\n"
            "```loft\n"
            'use stdlib::sdf::solid::{sphere}\n'
            '// sibling shader "aurora_fx.wgsl"\n'
            "kind Orb @World () {\n"
            "  trace(p) = sphere(p - [0, 0.5, 0]@World, 0.4)\n"
            "  material(p, n) = lambert([0.2, 0.5, 0.8])\n"
            "}\n"
            "camera Main { at: [0, 0.5, 0]@World, radius: 2.5m, height: 0.6m, period: 16s, fov: 40deg }\n"
            "build { emit Orb() }\n"
            "```\n"
            "```wgsl\n"
            "fn aurora_tint(u: f32) -> vec3f { return vec3f(0.1, 0.9, 0.5) * u; }\n"
            "```\n"
        )
        art = ipe.extract_code_artifacts(response)
        self.assertEqual(art["primary_loft_path"], "main.loft")
        self.assertIn("build { emit Orb() }", art["primary_loft_code"])
        self.assertIn("aurora_fx.wgsl", art["files"])
        self.assertIn("aurora_tint", art["files"]["aurora_fx.wgsl"])


class TestLoftVerification(unittest.TestCase):
    def test_verify_valid_and_broken_loft_scenes(self):
        loft_bin = ipe.find_loft_binary()
        valid_src = (REPO_ROOT / "training/seeds/aurora_prism.loft").read_text(encoding="utf-8")
        ok = ipe.verify_loft_code({"main.loft": valid_src}, "main.loft", loft_bin=loft_bin)
        self.assertTrue(ok["compile_pass"], f"Expected valid scene to compile: {ok['error_message']}")
        self.assertEqual(ok["exit_code"], 0)
        self.assertGreaterEqual(len(ok["derived_L"]), 3)
        self.assertAlmostEqual(ok["max_derived_L"], 1.366, places=2)
        self.assertEqual(ok["modules_count"], 6)
        self.assertIn("Vis([0, 1, 2])", ok["passes"])
        self.assertIn("Shade([0, 1, 2])", ok["passes"])
        self.assertIsNone(ok["error_message"])

        broken_src = (
            "use stdlib::sdf::solid::{sphere}\n"
            "kind Broken @World () {\n"
            "  trace(p) = nonexistent_sdf_prim(p)\n"
            "  material(p, n) = lambert([0.4, 0.4, 0.4])\n"
            "}\n"
            "build { emit Broken() }\n"
        )
        bad = ipe.verify_loft_code({"main.loft": broken_src}, "main.loft", loft_bin=loft_bin)
        self.assertFalse(bad["compile_pass"])
        self.assertNotEqual(bad["exit_code"], 0)
        self.assertIn("nonexistent_sdf_prim", bad["error_message"] or "")


class TestChannelsDiagnosticsAndBudget(unittest.TestCase):
    def test_channel_token_counting(self):
        tok = _MockTokenizer()
        tokens = [200001, 10, 11, 12, 200002, 20, 21, 22, 23, 200003]
        ch = ipe.analyze_channels(tokens, tok)
        self.assertEqual(ch["first_channel"], "<|content_thinking|>")
        self.assertTrue(ch["has_thinking_channel"])
        self.assertEqual(ch["thinking_tokens"], 3)
        self.assertEqual(ch["answer_tokens"], 4)
        self.assertEqual(ch["thinking_text"], "Plan the SDF.")
        self.assertEqual(ch["answer_text"], "Here is the scene.")

    def test_style_diagnostics_and_report_matrix(self):
        good_resp = (
            "Sculpted a chamfered basalt obelisk with pulsing magma seams and a slow heroic orbit "
            "so specular obsidian facets catch the warm rim light cleanly across every frame.\n\n"
            "```loft\n"
            "use stdlib::sdf::solid::{box_sdf}\n"
            "use stdlib::materials::bsdf::{ggx, emit_lobe}\n"
            "kind Mono @World () {\n"
            "  trace(p) = box_sdf(p - [0, 1.0, 0]@World, [0.4, 1.0, 0.4])\n"
            "  material(p, n) = ggx([0.04, 0.04, 0.05], 0.15, 0.2) + emit_lobe([1.8, 0.3, 0.04] * (0.5 + 0.5 * sin(time / 1s)))\n"
            "}\n"
            "camera Main { at: [0, 1.0, 0]@World, radius: 3.5m, height: 0.9m, period: 24s, fov: 38deg }\n"
            "build { emit Mono() }\n"
            "```\n"
        )
        art = ipe.extract_code_artifacts(good_resp)
        diag = ipe.compute_style_diagnostics(good_resp, art, compile_pass=True)
        self.assertTrue(diag["compile_pass"])
        self.assertTrue(diag["has_camera"])
        self.assertTrue(diag["has_stdlib_use"])
        self.assertTrue(diag["has_motion"])
        self.assertEqual(diag["opus_pushback_count"], 0)
        self.assertEqual(diag["astra62_overtest_count"], 0)
        self.assertTrue(diag["concise_rationale"])

        bad_resp = (
            "I cannot render volumetric smoke cleanly here; that is out of scope and not feasible.\n"
            "```python\nimport unittest\ndef test_scene(): pass\n```\n"
        )
        bad_diag = ipe.compute_style_diagnostics(bad_resp, ipe.extract_code_artifacts(bad_resp), compile_pass=False)
        self.assertGreaterEqual(bad_diag["opus_pushback_count"], 3)
        self.assertGreaterEqual(bad_diag["astra62_overtest_count"], 2)
        self.assertFalse(bad_diag["concise_rationale"])

        rec = {
            "arm": "composed_neon_astra",
            "effort": 0.4,
            "task_id": "basalt_monolith_lighting",
            "channels": {"has_thinking_channel": True, "thinking_tokens": 120, "answer_tokens": 340},
            "verification": {"max_derived_L": 1.15},
            "diagnostics": diag,
        }
        sb = ipe.build_scoreboard([rec], meta={"model": ipe.DEFAULT_MODEL, "checkpoint": "base"})
        md = ipe.render_markdown_report(sb, [rec])
        self.assertIn("composed_neon_astra", md)
        self.assertIn("PASS (th=120/ans=340 L=1.15)", md)

    def test_cost_estimator_and_budget_guard(self):
        tasks = ipe.load_eval_tasks(ipe.DEFAULT_EVAL_FILE)
        paid_plan = ipe.build_cost_plan(
            model="thinkingmachines/Inkling-2-Small",
            checkpoint=None,
            arms=["neutral", "composed_neon_astra"],
            efforts=[0.0, 0.4],
            tasks=tasks,
            max_tokens=3072,
        )
        totals = paid_plan["totals"]
        self.assertGreater(totals["cached_prefill_tokens"], 0)
        self.assertGreater(totals["uncached_usd"], totals["cached_prefill_usd"])
        self.assertGreater(totals["uncached_usd"], 0.0)

        # Paid model blocked without --allow-paid.
        ledger_no_paid = ipe.BudgetLedger(cap_usd=10.0, pricing=ipe.pricing_for_model("thinkingmachines/Inkling-2-Small"), allow_paid=False)
        with self.assertRaises(ipe.BudgetError):
            ledger_no_paid.check_plan_guard(paid_plan)

        # Paid model blocked when cap is too small even with --allow-paid.
        ledger_low_cap = ipe.BudgetLedger(cap_usd=0.01, pricing=ipe.pricing_for_model("thinkingmachines/Inkling-2-Small"), allow_paid=True)
        with self.assertRaises(ipe.BudgetError):
            ledger_low_cap.check_plan_guard(paid_plan)

        # Paid model succeeds when --allow-paid and cap is sufficient; writes ledger file.
        with tempfile.TemporaryDirectory() as td:
            ledger_path = Path(td) / "budget_ledger.jsonl"
            ledger_ok = ipe.BudgetLedger(
                cap_usd=5.0,
                pricing=ipe.pricing_for_model("thinkingmachines/Inkling-2-Small"),
                path=ledger_path,
                allow_paid=True,
            )
            ledger_ok.check_plan_guard(paid_plan)
            cost = ledger_ok.reserve_sample(
                arm="composed_neon_astra",
                effort=0.4,
                task_id="basalt_monolith_lighting",
                input_tokens=1000,
                max_output_tokens=3072,
            )
            self.assertGreater(cost, 0.0)
            lines = [json.loads(l) for l in ledger_path.read_text(encoding="utf-8").splitlines()]
            self.assertEqual(len(lines), 1)
            self.assertEqual(lines[0]["task_id"], "basalt_monolith_lighting")

        # Free-tier model costs $0.00 and passes without --allow-paid.
        free_plan = ipe.build_cost_plan(
            model="thinkingmachines/Inkling-2-Mini:peft:65536:free",
            checkpoint=None,
            arms=["composed_neon_astra"],
            efforts=[0.0, 0.4],
            tasks=tasks[:2],
            max_tokens=3072,
        )
        self.assertEqual(free_plan["totals"]["uncached_usd"], 0.0)
        self.assertEqual(free_plan["totals"]["cached_prefill_usd"], 0.0)
        free_ledger = ipe.BudgetLedger(
            cap_usd=0.0,
            pricing=ipe.pricing_for_model("thinkingmachines/Inkling-2-Mini:peft:65536:free"),
            allow_paid=False,
        )
        free_ledger.check_plan_guard(free_plan)


if __name__ == "__main__":
    unittest.main()
