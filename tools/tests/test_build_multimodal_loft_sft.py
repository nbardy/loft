#!/usr/bin/env python3
"""Unit tests for tools/build_multimodal_loft_sft.py."""
from __future__ import annotations

import base64
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

from PIL import Image

TOOLS_DIR = Path(__file__).resolve().parents[1]
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_multimodal_loft_sft as mm


def _make_png_b64(width: int, height: int, rgb: tuple[int, int, int]) -> str:
    im = Image.new("RGB", (width, height), color=rgb)
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def _make_webp_bytes(width: int, height: int, rgb: tuple[int, int, int]) -> bytes:
    im = Image.new("RGB", (width, height), color=rgb)
    buf = io.BytesIO()
    im.save(buf, format="WEBP")
    return buf.getvalue()


class TestBuildMultimodalLoftSft(unittest.TestCase):
    def test_claude_and_codex_extraction_resize_and_content_dedup(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            root.mkdir()

            # Two distinct images (one oversized 1280x720 to test resize to 640x360)
            # and one exact duplicate shared across Claude & Codex traces.
            img_a_b64 = _make_png_b64(1280, 720, (40, 120, 200))
            img_b_b64 = _make_png_b64(800, 800, (210, 60, 30))

            # 1. Claude native trace (with api-request-blob duplicate that MUST be skipped)
            claude_trace = root / "claude_trace.jsonl"
            claude_rows = [
                {
                    "type": "user",
                    "message": {"role": "user", "content": "Inspect the crab render and upgrade its shell shader."},
                },
                {
                    "type": "assistant",
                    "message": {
                        "role": "assistant",
                        "content": [
                            {"type": "text", "text": "Reading the render first."},
                            {"type": "tool_use", "id": "tu_1", "name": "Read", "input": {"file_path": "renders/crab_v1.png"}},
                        ],
                    },
                },
                {
                    "type": "user",
                    "message": {
                        "role": "user",
                        "content": [
                            {
                                "type": "tool_result",
                                "tool_use_id": "tu_1",
                                "content": [
                                    {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": img_a_b64}}
                                ],
                            }
                        ],
                    },
                },
                # Duplicate api-request-blob MUST be ignored
                {
                    "type": "api-request-blob",
                    "message": {
                        "role": "user",
                        "content": [
                            {
                                "type": "tool_result",
                                "tool_use_id": "tu_1",
                                "content": [
                                    {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": img_a_b64}}
                                ],
                            }
                        ],
                    },
                },
                {
                    "type": "assistant",
                    "message": {
                        "role": "assistant",
                        "content": [
                            {
                                "type": "text",
                                "text": (
                                    "The shell specular is too flat in renders/crab_v1.png. "
                                    "Adding layered chitin roughness and rim highlights in scenes/crab.loft."
                                ),
                            }
                        ],
                    },
                },
            ]
            claude_trace.write_text("\n".join(json.dumps(r) for r in claude_rows) + "\n", encoding="utf-8")

            # 2. Codex native trace (with AGENTS.md preamble demotion, input_image in user & tool output,
            #    reusing img_a_b64 to verify cross-trace content-addressed dedup, plus event_msg duplicate)
            codex_trace = root / "codex_trace.jsonl"
            codex_rows = [
                {"type": "session_meta", "payload": {"base_instructions": {"text": "Base Codex instructions."}}},
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "user",
                        "content": [{"type": "input_text", "text": "# AGENTS.md instructions for /workspace/loft\nFollow Loft rules."}],
                    },
                },
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "user",
                        "content": [
                            {"type": "input_text", "text": "<image name=[Image #1] path=\"ref.png\">"},
                            {"type": "input_image", "image_url": f"data:image/png;base64,{img_a_b64}", "detail": "original"},
                            {"type": "input_text", "text": "Sculpt a photorealistic war rhino matching this reference."},
                        ],
                    },
                },
                # Duplicate event_msg must be skipped
                {
                    "type": "event_msg",
                    "payload": {
                        "type": "item_completed",
                        "item": {"type": "UserMessage", "content": [{"type": "local_image", "path": "ref.png"}]},
                    },
                },
                {
                    "type": "response_item",
                    "payload": {
                        "type": "custom_tool_call",
                        "call_id": "call_1",
                        "name": "exec",
                        "input": "loft render scenes/rhino.loft --out out/rhino_step1.png",
                    },
                },
                {
                    "type": "response_item",
                    "payload": {
                        "type": "custom_tool_call_output",
                        "call_id": "call_1",
                        "output": [
                            {"type": "input_text", "text": "Rendered out/rhino_step1.png in 1.2s"},
                            {"type": "input_image", "image_url": f"data:image/png;base64,{img_b_b64}", "detail": "original"},
                        ],
                    },
                },
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "assistant",
                        "content": [
                            {
                                "type": "output_text",
                                "text": (
                                    "Looking at out/rhino_step1.png, the dermal folds on the shoulder need deeper overhang "
                                    "and the horn curvature should sweep forward. Updating dermis.loft and head.loft now."
                                ),
                            }
                        ],
                    },
                },
            ]
            codex_trace.write_text("\n".join(json.dumps(r) for r in codex_rows) + "\n", encoding="utf-8")

            sources = [
                {
                    "path": claude_trace,
                    "source_file": "out/rollouts/crab/transcript.jsonl",
                    "source_kind": "local_rollouts",
                    "model": "claude-opus-5-5",
                    "spec_id": "crab_test",
                    "study_id": "crab_claude_01",
                    "quality_label": "silver crab look-dev",
                    "curated": False,
                    "prompt_file": None,
                },
                {
                    "path": codex_trace,
                    "source_file": "out/tinker_rollouts/war_rhino/trace.jsonl",
                    "source_kind": "tinker_rollouts",
                    "model": "gpt-6.3-astra",
                    "spec_id": "loft_tinker_rollouts",
                    "study_id": "rhino_codex_01",
                    "quality_label": "gold rhino look-dev",
                    "curated": False,
                    "prompt_file": None,
                },
            ]

            report = mm.build_multimodal_dataset(
                repo_root=root,
                out_dir=out_dir,
                sources=sources,
                max_image_dim=640,
                jpeg_quality=85,
                min_tokens=10,
                min_trainable_tokens=5,
                min_trainable_ratio=0.001,
                shuffle=False,
            )

            self.assertEqual(report["schema_version"], "loft.sft.multimodal.v1")
            self.assertEqual(report["segments"], 2)
            self.assertEqual(report["segments_with_images"], 2)
            # 3 total image occurrences across 2 traces, but only 2 unique images!
            self.assertEqual(report["total_images_extracted"], 3)
            self.assertEqual(report["total_images_kept"], 3)
            self.assertEqual(report["unique_images_cached"], 2)
            self.assertEqual(report["image_dedup_hits"], 1)
            self.assertEqual(report["image_decode_errors"], 0)

            rows = [
                json.loads(l)
                for l in (out_dir / "multimodal_segments.jsonl").read_text(encoding="utf-8").splitlines()
                if l.strip()
            ]
            by_study = {r["source_study_id"]: r for r in rows}

            # Verify Claude row: persona injected, tool_result -> user multipart with resized 640x360 JPEG
            c_row = by_study["crab_claude_01"]
            self.assertEqual(c_row["image_count"], 1)
            self.assertEqual(c_row["messages"][0]["role"], "system")
            self.assertIn("You are Claude Opus 5.5.", c_row["messages"][0]["content"])
            tool_msg = c_row["messages"][3]
            self.assertEqual(tool_msg["role"], "user")
            self.assertIsInstance(tool_msg["content"], list)
            self.assertTrue(tool_msg["content"][0]["text"].startswith("[tool_result]\nImage: renders/crab_v1.png"))
            c_img = tool_msg["content"][1]
            self.assertEqual(c_img["type"], "image_path")
            self.assertEqual((c_img["width"], c_img["height"]), (640, 360))
            self.assertTrue((out_dir / c_img["path"]).is_file())
            with Image.open(out_dir / c_img["path"]) as im:
                self.assertEqual(im.format, "JPEG")
                self.assertEqual(im.mode, "RGB")
                self.assertEqual(im.size, (640, 360))

            # Verify Codex row: AGENTS.md demoted into system, persona injected, img_a deduped to exact same path!
            x_row = by_study["rhino_codex_01"]
            self.assertEqual(x_row["image_count"], 2)
            self.assertIn("You are GPT-6.3 Astra.", x_row["messages"][0]["content"])
            self.assertIn("# AGENTS.md instructions for /workspace/loft", x_row["messages"][0]["content"])
            user_prompt_msg = x_row["messages"][1]
            self.assertEqual(user_prompt_msg["role"], "user")
            self.assertIsInstance(user_prompt_msg["content"], list)
            user_img = [p for p in user_prompt_msg["content"] if p["type"] == "image_path"][0]
            self.assertEqual(user_img["path"], c_img["path"])  # Content-addressed cross-trace dedup!

            codex_tool_msg = x_row["messages"][3]
            self.assertEqual(codex_tool_msg["role"], "user")
            self.assertTrue(codex_tool_msg["content"][0]["text"].startswith("[tool_result]\nRendered out/rhino_step1.png"))
            b_img = codex_tool_msg["content"][1]
            self.assertEqual((b_img["width"], b_img["height"]), (640, 640))

    def test_curated_train_loss_mask_and_local_images(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            pack_dir = root / "out" / "tinker_rollouts" / "obsidian_golem_face_critique_rewrite"
            (pack_dir / "renders").mkdir(parents=True)
            (pack_dir / "renders" / "turn1_draft.webp").write_bytes(_make_webp_bytes(512, 288, (140, 140, 140)))
            (pack_dir / "renders" / "turn2_gold.webp").write_bytes(_make_webp_bytes(512, 288, (10, 10, 14)))

            curated_jsonl = pack_dir / "sft_multiturn_examples.jsonl"
            # Row 1: Turn 1 draft masked (false), Turn 2 gold trainable (true)
            row_ok = {
                "id": "obsidian_001",
                "training_eligible": True,
                "quality_label": {"final_tier": "gold", "user_verdict": "approved"},
                "messages": [
                    {"role": "system", "content": "Visual look-dev corrective Loft example."},
                    {"role": "user", "content": "Make the golem body jet-black obsidian."},
                    {
                        "role": "assistant",
                        "train_loss_mask": False,
                        "content": "Rendered grey granite draft.",
                        "images": ["renders/turn1_draft.webp"],
                    },
                    {"role": "user", "content": "Too grey — make it 98% jet-black volcanic obsidian glass."},
                    {
                        "role": "assistant",
                        "train_loss_mask": True,
                        "content": "Replaced matte rind with 98% jet-black conchoidal glass in granite_obsidian.wgsl.",
                        "images": ["renders/turn2_gold.webp"],
                    },
                ],
            }
            # Row 2: Both turns rejected (train_loss_mask=false) -> MUST be skipped cleanly!
            row_rejected = {
                "id": "obsidian_002_rejected",
                "training_eligible": True,
                "quality_label": {"final_tier": "rejected_negative"},
                "messages": [
                    {"role": "system", "content": "Rejected head example."},
                    {"role": "user", "content": "Refine head."},
                    {"role": "assistant", "train_loss_mask": False, "content": "Draft 1."},
                    {"role": "user", "content": "Try again."},
                    {"role": "assistant", "train_loss_mask": False, "content": "Rejected draft 2."},
                ],
            }
            curated_jsonl.write_text(json.dumps(row_ok) + "\n" + json.dumps(row_rejected) + "\n", encoding="utf-8")

            report = mm.build_multimodal_dataset(
                repo_root=root,
                out_dir=out_dir,
                sources=[
                    {
                        "path": curated_jsonl,
                        "source_file": "out/tinker_rollouts/obsidian_golem_face_critique_rewrite/sft_multiturn_examples.jsonl",
                        "source_kind": "tinker_rollouts",
                        "model": "gemini-4-neon",
                        "spec_id": "loft_tinker_rollouts",
                        "study_id": "tinker_corrective_obsidian_golem_critique",
                        "quality_label": "gold curated visual corrective Loft rewrites",
                        "curated": True,
                        "prompt_file": None,
                    }
                ],
                min_tokens=10,
                min_trainable_tokens=5,
                min_trainable_ratio=0.001,
                shuffle=False,
            )

            self.assertEqual(report["segments"], 1)
            self.assertEqual(report["dropped"]["no_trainable"], 1)
            row = json.loads((out_dir / "multimodal_segments.jsonl").read_text(encoding="utf-8").splitlines()[0])
            # system(0), user(1), assistant_draft_masked(2), user_with_turn1_render_and_critique(3), assistant_gold(4)
            self.assertEqual([m["role"] for m in row["messages"]], ["system", "user", "assistant", "user", "assistant"])
            self.assertEqual(row["masked_prefix_msg_count"], 4)
            # Turn 1's render is attached to the user critique turn (weight 0), NEVER inside assistant!
            self.assertIsInstance(row["messages"][2]["content"], str)
            self.assertIsInstance(row["messages"][3]["content"], list)
            self.assertIsInstance(row["messages"][4]["content"], str)
            self.assertEqual(row["image_count"], 1)
            self.assertIn("You are Gemini 4 Neon.", row["messages"][0]["content"])

    def test_zero_orphan_tools_persona_filter_and_image_subsampling(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            root.mkdir()

            # Build a trace with 10 distinct images and an initial orphan tool result + unknown-model trace.
            codex_trace = root / "many_imgs.jsonl"
            lines = [
                {"type": "session_meta", "payload": {"base_instructions": {"text": "Sys"}}},
                # Orphan tool result before any assistant turn -> MUST be dropped!
                {
                    "type": "response_item",
                    "payload": {
                        "type": "custom_tool_call_output",
                        "call_id": "orphan_0",
                        "output": "orphan output before any assistant call",
                    },
                },
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "user",
                        "content": [{"type": "input_text", "text": "Run 10 visual sculpt passes on the rhino."}],
                    },
                },
            ]
            for i in range(10):
                b64 = _make_png_b64(320, 180, (i * 25, 40, 200 - i * 15))
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "custom_tool_call",
                            "call_id": f"c_{i}",
                            "name": "exec",
                            "input": f"loft render step_{i}.loft",
                        },
                    }
                )
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "custom_tool_call_output",
                            "call_id": f"c_{i}",
                            "output": [
                                {"type": "input_image", "image_url": f"data:image/png;base64,{b64}", "detail": "original"}
                            ],
                        },
                    }
                )
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "message",
                            "role": "assistant",
                            "content": [{"type": "output_text", "text": f"Pass {i} complete: improved horn and hide relief."}],
                        },
                    }
                )
            codex_trace.write_text("\n".join(json.dumps(r) for r in lines) + "\n", encoding="utf-8")

            unknown_trace = root / "unknown.jsonl"
            unknown_trace.write_text(codex_trace.read_text(encoding="utf-8"), encoding="utf-8")

            report = mm.build_multimodal_dataset(
                repo_root=root,
                out_dir=out_dir,
                sources=[
                    {
                        "path": codex_trace,
                        "source_file": "out/tinker_rollouts/rhino/many_imgs.jsonl",
                        "source_kind": "tinker_rollouts",
                        "model": "gpt-6.3-astra",
                        "spec_id": "test",
                        "study_id": "rhino_10_imgs",
                        "quality_label": "gold",
                        "curated": False,
                        "prompt_file": None,
                    },
                    {
                        "path": unknown_trace,
                        "source_file": "out/rollouts/unknown/trace.jsonl",
                        "source_kind": "local_rollouts",
                        "model": "mystery-unconditioned-model",
                        "spec_id": "test",
                        "study_id": "unknown_01",
                        "quality_label": "unknown",
                        "curated": False,
                        "prompt_file": None,
                    },
                ],
                max_images_per_segment=4,
                min_tokens=10,
                min_trainable_tokens=5,
                min_trainable_ratio=0.001,
                shuffle=False,
            )

            # Unknown model must be excluded (0 unconditioned prompts)
            self.assertEqual(report["segments"], 1)
            self.assertIn("unconditioned_unknown_model:mystery-unconditioned-model", report["dropped"]["model_filter"])
            # 10 images extracted -> subsampled evenly to 4 (6 dropped)
            self.assertEqual(report["total_images_extracted"], 10)
            self.assertEqual(report["total_images_kept"], 4)
            self.assertEqual(report["total_images_subsampled_out"], 6)

            row = json.loads((out_dir / "multimodal_segments.jsonl").read_text(encoding="utf-8").splitlines()[0])
            self.assertEqual(row["image_count"], 4)
            # First non-system message must be the user prompt, NEVER an orphan [tool_result]
            self.assertEqual(row["messages"][0]["role"], "system")
            self.assertEqual(row["messages"][1]["role"], "user")
            self.assertFalse(str(row["messages"][1]["content"]).startswith("[tool_result]"))
            self.assertNotIn("orphan output", json.dumps(row["messages"]))

            # Verify first (step 0) and last (step 9) renders were both preserved!
            # Compute expected hashes from the 10-image store:
            kept_paths = [
                p["path"]
                for m in row["messages"]
                if isinstance(m["content"], list)
                for p in m["content"]
                if p.get("type") == "image_path"
            ]
            self.assertEqual(len(kept_paths), 4)
            # Verify step 0's image appears in the first tool result and step 9's image appears in the last tool result
            tool_msgs = [
                m for m in row["messages"]
                if m["role"] == "user"
                and (
                    (isinstance(m["content"], str) and m["content"].startswith("[tool_result]"))
                    or (isinstance(m["content"], list) and m["content"][0].get("text", "").startswith("[tool_result]"))
                )
            ]
            self.assertEqual(len(tool_msgs), 10)
            self.assertIsInstance(tool_msgs[0]["content"], list)
            self.assertIsInstance(tool_msgs[-1]["content"], list)

    def test_merge_text_segments_v2_into_multimodal_v1(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            root.mkdir()

            v2_path = root / "stdlib_segments.jsonl"
            v2_rows = [
                {
                    "schema_version": "loft.sft.segment.v2",
                    "global_index": 0,
                    "source_file": "stdlib/sdf",
                    "source_format": "loft-stdlib-polish",
                    "source_model": "composed-neon-astra",
                    "source_spec_id": "loft_stdlib_polish_v1",
                    "source_study_id": "stdlib_sdf_chunk_00",
                    "segment_index": 0,
                    "est_tokens": 120,
                    "trainable_est_tokens": 80,
                    "quality_label": "gold Loft v1.0 stdlib/sdf",
                    "model_label": "top-tier-aaa-polish",
                    "turns": [
                        {"role": "system", "content": "Below is stdlib.", "mask": 0},
                        {"role": "user", "content": "Show stdlib/sdf/.", "mask": 0},
                        {"role": "assistant", "content": "Filename: stdlib/sdf/solid.loft\nCode:\npub fn sphere() {}", "mask": 1},
                    ],
                },
                {
                    "schema_version": "loft.sft.segment.v2",
                    "global_index": 1,
                    "source_file": "out/training/retry_harvest/sft_corrective.jsonl",
                    "source_format": "loft-stdlib-polish",
                    "source_model": "thinkingmachines/Inkling-2-Small",
                    "source_spec_id": "loft_stdlib_polish_v1",
                    "source_study_id": "harvest_recovery_01",
                    "segment_index": 0,
                    "est_tokens": 200,
                    "trainable_est_tokens": 60,
                    "quality_label": "gold_verified_compile",
                    "model_label": "on-policy-corrective-recovery",
                    "turns": [
                        {"role": "system", "content": "You are Gemini 4 Neon.", "mask": 0},
                        {"role": "user", "content": "Fix E211.", "mask": 0},
                        {"role": "assistant", "content": "<|content_thinking|>leak<|end_message|>broken draft", "mask": 0},
                        {"role": "tool", "content": "loft check FAILED: E211", "mask": 0},
                        {"role": "assistant", "content": "Fixed divisor with max(squash, 0.25).", "mask": 1},
                    ],
                },
            ]
            v2_path.write_text("\n".join(json.dumps(r) for r in v2_rows) + "\n", encoding="utf-8")

            report = mm.build_multimodal_dataset(
                repo_root=root,
                out_dir=out_dir,
                sources=[],
                merge_text_segments=[v2_path],
                shuffle=True,
                seed=3407,
            )

            self.assertEqual(report["segments"], 2)
            self.assertEqual(report["merged_text_segments"], 2)
            self.assertEqual(report["multimodal_trace_segments"], 0)
            self.assertEqual(report["segments_with_images"], 0)
            self.assertIn("two_stage_total_usd", report["estimated_cost_inkling_2_small_usd"])

            rows = [
                json.loads(l)
                for l in (out_dir / "multimodal_segments.jsonl").read_text(encoding="utf-8").splitlines()
                if l.strip()
            ]
            by_study = {r["source_study_id"]: r for r in rows}

            s_row = by_study["stdlib_sdf_chunk_00"]
            self.assertEqual(s_row["schema_version"], "loft.sft.multimodal.v1")
            self.assertEqual(s_row["image_count"], 0)
            self.assertEqual(s_row["masked_prefix_msg_count"], 2)
            self.assertEqual([m["role"] for m in s_row["messages"]], ["system", "user", "assistant"])

            h_row = by_study["harvest_recovery_01"]
            self.assertEqual(h_row["masked_prefix_msg_count"], 4)
            self.assertEqual([m["role"] for m in h_row["messages"]], ["system", "user", "assistant", "user", "assistant"])
            self.assertNotIn("<|content_thinking|>", h_row["messages"][2]["content"])
            self.assertEqual(h_row["messages"][2]["content"], "broken draft")
            self.assertTrue(h_row["messages"][3]["content"].startswith("[tool_result]\nloft check FAILED: E211"))

    def test_continuation_overlap_segmentation_zero_orphan_tools(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            root.mkdir()

            # Build a multi-turn Codex trace that exceeds a tight 2048-token cap so it splits into >=2 segments.
            codex_trace = root / "long_trace.jsonl"
            lines = [
                {"type": "session_meta", "payload": {"base_instructions": {"text": "Loft sculpt agent."}}},
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "user",
                        "content": [{"type": "input_text", "text": "Iteratively sculpt and render the monolith rhino."}],
                    },
                },
            ]
            for i in range(12):
                b64 = _make_png_b64(320, 180, (20 * i % 255, 80, 140))
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "custom_tool_call",
                            "call_id": f"call_{i}",
                            "name": "exec",
                            "input": f"loft render scenes/rhino.loft --step {i}",
                        },
                    }
                )
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "custom_tool_call_output",
                            "call_id": f"call_{i}",
                            "output": [
                                {"type": "input_text", "text": f"Step {i} render succeeded. " + ("metrics " * 35)},
                                {"type": "input_image", "image_url": f"data:image/png;base64,{b64}", "detail": "original"},
                            ],
                        },
                    }
                )
                lines.append(
                    {
                        "type": "response_item",
                        "payload": {
                            "type": "message",
                            "role": "assistant",
                            "content": [
                                {
                                    "type": "output_text",
                                    "text": f"Step {i} visual critique: " + ("Refining dermal folds and horn bevels. " * 20),
                                }
                            ],
                        },
                    }
                )
            codex_trace.write_text("\n".join(json.dumps(r) for r in lines) + "\n", encoding="utf-8")

            report = mm.build_multimodal_dataset(
                repo_root=root,
                out_dir=out_dir,
                sources=[
                    {
                        "path": codex_trace,
                        "source_file": "out/tinker_rollouts/rhino/long_trace.jsonl",
                        "source_kind": "tinker_rollouts",
                        "model": "gpt-6.3-astra",
                        "spec_id": "test",
                        "study_id": "rhino_long",
                        "quality_label": "gold",
                        "curated": False,
                        "prompt_file": None,
                    }
                ],
                max_tokens=2048,
                overlap_tokens=512,
                min_tokens=10,
                min_trainable_tokens=5,
                min_trainable_ratio=0.001,
                shuffle=False,
            )

            self.assertGreaterEqual(report["segments"], 2)
            self.assertEqual(report["tokens"]["over_cap"], 0)
            rows = [
                json.loads(l)
                for l in (out_dir / "multimodal_segments.jsonl").read_text(encoding="utf-8").splitlines()
                if l.strip()
            ]
            for seg_idx, r in enumerate(rows):
                self.assertLessEqual(r["est_tokens"], 2048)
                self.assertEqual(r["messages"][0]["role"], "system")
                self.assertEqual(r["messages"][1]["role"], "user")
                first_u = r["messages"][1]["content"]
                first_u_txt = first_u if isinstance(first_u, str) else first_u[0].get("text", "")
                self.assertFalse(first_u_txt.startswith("[tool_result]"), f"Orphan tool in seg {seg_idx}")
                self.assertEqual(r["messages"][-1]["role"], "assistant")
                self.assertLess(r["masked_prefix_msg_count"], len(r["messages"]))
                if seg_idx > 0:
                    # Continuation segment carries masked overlap prefix (>2 messages)
                    self.assertGreater(r["masked_prefix_msg_count"], 2)


if __name__ == "__main__":
    unittest.main()
