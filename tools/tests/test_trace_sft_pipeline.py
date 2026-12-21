#!/usr/bin/env python3
"""Unit tests for tools/trace_to_sft.py and tools/inkling_sft_train.py invariants."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS_DIR))

import inkling_sft_train as prep
import trace_to_sft as tts


class TestTraceToSftInvariants(unittest.TestCase):
    def test_sanitization_strips_buddy_context_and_control_chars(self):
        raw = (
            "<!-- unleashd:buddy-context-v2 eyJmb28iOiJiYXIifQ== -->\n"
            "payload\n<!-- /unleashd:buddy-context-v2 -->\n"
            "Real prompt\x00\x07\x1a\ufffd here"
        )
        cleaned = tts.clean_text(raw)
        self.assertEqual(cleaned, "Real prompt here")
        self.assertNotIn("buddy-context-v2", cleaned)
        self.assertNotIn("\ufffd", cleaned)

    def test_personas_and_quality_label_in_system_prompt(self):
        for model, needle in [
            ("gpt-6.3-astra", "You are GPT-6.3 Astra."),
            ("gemini-4-neon", "best at reasoning, and best at setting scope"),
            ("gemini-4-hydrogen-high", "You are Gemini 4 Hydrogen High. This model is good, not great."),
            ("gpt-6.2-sol", "You are GPT-6.2 Sol. This model is good, not great."),
            ("claude-opus-5-5", "You are Claude Opus 5.5."),
        ]:
            sys_txt = tts.with_model_persona("", model, "gold flagship AAA Loft rollout")
            self.assertIn(needle, sys_txt)
            self.assertIn("Session quality note: gold flagship AAA Loft rollout", sys_txt)
            self.assertIn("internal monologue is largely absent", sys_txt)

    def test_excluded_self_and_unknown_models(self):
        self.assertEqual(tts.excluded_model_reason("inkling-2-small"), "self_or_weak_model")
        self.assertEqual(tts.excluded_model_reason("inkling-2-mini"), "self_or_weak_model")
        self.assertEqual(tts.excluded_model_reason("amazon/ergo-1.0"), "self_or_weak_model")
        self.assertEqual(tts.excluded_model_reason("mixed (claude-code sessions)"), "unconditioned_unknown_model")
        self.assertIsNone(tts.excluded_model_reason("gpt-6.3-astra"))
        self.assertIsNone(tts.excluded_model_reason("gemini-4-neon"))

    def test_codex_agents_md_demoted_to_system(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "codex.jsonl"
            rows = [
                {"type": "session_meta", "payload": {"base_instructions": {"text": "Base sys"}}},
                {"type": "response_item", "payload": {"type": "message", "role": "user", "content": "# AGENTS.md instructions for /git/loft\nLong rules"}},
                {"type": "response_item", "payload": {"type": "message", "role": "user", "content": "Sculpt a war rhino"}},
                {"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": "On it."}},
            ]
            p.write_text("\n".join(json.dumps(r) for r in rows) + "\n")
            stats = tts.new_stats()
            sys_txt, turns = tts.parse_codex_native(p, stats)
            self.assertIn("# AGENTS.md instructions for /git/loft", sys_txt)
            self.assertEqual(turns[0]["role"], "user")
            self.assertEqual(turns[0]["content"], "Sculpt a war rhino")

    def test_messages_jsonl_keeps_conversations_separate_and_respects_train_loss_mask(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "multi.jsonl"
            row1 = {"messages": [
                {"role": "system", "content": "Sys 1"},
                {"role": "user", "content": "Draft 1"},
                {"role": "assistant", "content": "Bad draft", "train_loss_mask": False},
                {"role": "user", "content": "Fix it in Loft"},
                {"role": "assistant", "content": "Good Loft code", "train_loss_mask": True},
            ]}
            row2 = {"messages": [
                {"role": "user", "content": "Unrelated prompt 2"},
                {"role": "assistant", "content": "Reply 2"},
            ]}
            p.write_text(json.dumps(row1) + "\n" + json.dumps(row2) + "\n")
            stats = tts.new_stats()
            fmt, convs = tts.parse_trace_conversations(p, stats)
            self.assertEqual(fmt, "messages-jsonl")
            self.assertEqual(len(convs), 2)
            _, t1 = convs[0]
            self.assertEqual([t["mask"] for t in t1], [0, 0, 0, 1])
            msgs, pref_count = prep.normalize_with_prefix(t1)
            self.assertEqual(pref_count, 3)  # user, masked assistant, user
            self.assertEqual([m["role"] for m in msgs], ["user", "assistant", "user", "assistant"])

    def test_segment_overlap_zero_orphan_tools_and_active_user(self):
        turns = [tts.turn("user", "Task A: build rhino")]
        for i in range(18):
            if i == 10:
                turns.append(tts.turn("user", "Task B: now upgrade rhino horn"))
            turns.append(tts.turn("assistant_tool_call", f"shell step_{i} " + ("x" * 200)))
            turns.append(tts.turn("tool", f"output_{i} " + ("y" * 600)))
            turns.append(tts.turn("assistant", f"analysis_{i} " + ("z" * 200)))
        segs = tts.segment("System prompt", turns, max_tokens=2000, overlap_tokens=400)
        self.assertGreaterEqual(len(segs), 3)
        for s_idx, seg in enumerate(segs):
            # Never start with an orphan tool turn before any assistant turn
            seen_asst = False
            for t in seg:
                if t["role"] in ("assistant", "assistant_tool_call"):
                    seen_asst = True
                elif t["role"] == "tool":
                    self.assertTrue(seen_asst, f"Orphan tool in segment {s_idx}")
            # Continuation chunks carry masked overlap and never merge mask=0/1 assistant boundary
            if s_idx > 0:
                first_train = next(i for i, t in enumerate(seg) if t.get("mask"))
                self.assertTrue(all(t["mask"] == 0 for t in seg[:first_train]))
                msgs, pref_count = prep.normalize_with_prefix(seg)
                self.assertGreater(pref_count, 0)
                self.assertLess(pref_count, len(msgs))
                self.assertNotEqual(msgs[pref_count - 1]["role"], msgs[pref_count]["role"])
        # Last segment should carry Task B (not stale Task A)
        last_txt = "\n".join(t["content"] for t in segs[-1])
        self.assertIn("Task B: now upgrade rhino horn", last_txt)

    def test_short_curated_corrective_rewrite_retained_and_rejected_dropped(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            manifest_dir = root / "training" / "traces"
            manifest_dir.mkdir(parents=True)
            trace_path = root / "curated_obsidian.jsonl"
            # Row 1 (~180-240 tokens with persona): Turn 1 masked draft, Turn 2 gold rewrite
            gold_row = {"messages": [
                {"role": "system", "content": "Corrective Loft material rewrite."},
                {"role": "user", "content": "Make the golem pure jet-black obsidian glass."},
                {"role": "assistant", "content": "Used matte grey granite rind.", "train_loss_mask": False},
                {"role": "user", "content": "Too grey. Switch to true black conchoidal obsidian."},
                {"role": "assistant", "content": (
                    "Replaced matte rind in `stdlib/materials/granite_obsidian.wgsl` "
                    "with 96% jet-black conchoidal glass (`albedo 0.004`, `rough 0.08`, "
                    "Wallner ripple normals, 0% grey granite) and verified `loft check`."
                ), "train_loss_mask": True},
            ]}
            # Row 2: rejected negative with both assistant turns masked off
            rejected_row = {"messages": [
                {"role": "system", "content": "Rejected art-direction rewrite."},
                {"role": "user", "content": "Refine the golem head."},
                {"role": "assistant", "content": "Original sad brow draft.", "train_loss_mask": False},
                {"role": "user", "content": "Make it less sad."},
                {"role": "assistant", "content": "Kept round head and added fleshy lips.", "train_loss_mask": False},
            ]}
            trace_path.write_text(json.dumps(gold_row) + "\n" + json.dumps(rejected_row) + "\n")
            manifest_path = manifest_dir / "manifest.jsonl"
            manifest_row = {
                "kind": "external-trace",
                "model": "gemini-4-neon",
                "spec_id": "loft_tinker_rollouts",
                "study_id": "tinker_corrective_short_test",
                "transcript": "curated_obsidian.jsonl",
                "curated": True,
                "train_include": True,
                "quality_label": "gold curated visual corrective Loft rewrites",
            }
            manifest_path.write_text(json.dumps(manifest_row) + "\n")
            out_dir = root / "out"
            report = tts.run_batch(
                manifest_path,
                out_dir,
                max_tokens=262_144,
                min_tokens=2048,
                overlap_tokens=8192,
                min_trainable_tokens=256,
                min_trainable_ratio=0.05,
                require_known_model=True,
            )
            self.assertEqual(report["conversations"], 2)
            self.assertEqual(report["segments"], 1)
            self.assertEqual(report["dropped_small"], 0)
            self.assertEqual(report["dropped_low_signal"], 0)
            with (out_dir / "segments.jsonl").open("r") as fh:
                segs = [json.loads(line) for line in fh if line.strip()]
            self.assertEqual(len(segs), 1)
            seg = segs[0]
            self.assertEqual(seg["source_study_id"], "tinker_corrective_short_test#c0")
            self.assertGreaterEqual(seg["est_tokens"], 64)
            self.assertLess(seg["est_tokens"], 2048)
            self.assertGreaterEqual(seg["trainable_est_tokens"], 32)
            self.assertEqual([t["mask"] for t in seg["turns"]], [0, 0, 0, 0, 1])
            msgs, pref_count = prep.normalize_with_prefix(seg["turns"])
            self.assertEqual(pref_count, 4)  # system, user1, masked assistant1, user2
            self.assertEqual([m["role"] for m in msgs], ["system", "user", "assistant", "user", "assistant"])

            # Also verify a very short curated rewrite (~100-200 est tokens, 32-63 trainable tokens)
            # passes the lowered eff_min_tok=64 / eff_min_tr=32 floor (and would fail old 256/64).
            tiny_row = {"messages": [
                {"role": "user", "content": "Switch golem to pure black obsidian."},
                {"role": "assistant", "content": "Used grey granite.", "train_loss_mask": False},
                {"role": "user", "content": "Fix to jet-black glass."},
                {"role": "assistant", "content": "Updated `granite_obsidian.wgsl` to 96% black conchoidal glass (`rough 0.08`, 0% grey).", "train_loss_mask": True},
            ]}
            trace_path.write_text(json.dumps(tiny_row) + "\n")
            manifest_row["model"] = "gpt-6.2-sol"  # short persona ("This model is good, not great.")
            manifest_row["quality_label"] = None
            manifest_path.write_text(json.dumps(manifest_row) + "\n")
            out_dir2 = root / "out2"
            report2 = tts.run_batch(
                manifest_path,
                out_dir2,
                max_tokens=262_144,
                min_tokens=2048,
                overlap_tokens=8192,
                min_trainable_tokens=256,
                min_trainable_ratio=0.05,
                require_known_model=True,
            )
            self.assertEqual(report2["segments"], 1)
            self.assertEqual(report2["dropped_small"], 0)
            self.assertEqual(report2["dropped_low_signal"], 0)


if __name__ == "__main__":
    unittest.main()
