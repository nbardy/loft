#!/usr/bin/env python3
"""Unit tests for tools/build_loft_stdlib_sft.py."""
from __future__ import annotations

import json
from pathlib import Path
import re
import sys
import tempfile
import unittest

TOOLS_DIR = Path(__file__).resolve().parents[1]
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_loft_stdlib_sft as builder
import inkling_sft_train as prep

FILE_TAG_RE = re.compile(r'<file\s+path="([^"]+)">\n(.*?)</file>', re.S)
RAW_STDLIB_BLOCK_RE = re.compile(
    r"(?:^|\n\n)Filename: (stdlib/[^\n]+)\nCode:\n(.*?)(?=\n\nFilename: stdlib/|\Z)",
    re.S,
)


def _make_synthetic_repo(root: Path) -> None:
    """Create a minimal hermetic Loft repo layout for unit tests."""
    # stdlib/.loft + .wgsl pairs across multiple domains
    (root / "stdlib" / "sdf").mkdir(parents=True)
    (root / "stdlib" / "materials").mkdir(parents=True)
    (root / "stdlib" / "core.loft").write_text(
        "# Core prelude\npub const TAU: f = 6.2831853\n",
        encoding="utf-8",
    )
    (root / "stdlib" / "sdf" / "solid.loft").write_text(
        "# Core SDF primitives\n"
        "pub fn sphere[S](p: p3@S, r: f) -> f { length(p) - r }\n"
        "pub fn box_sdf[S](p: p3@S, b: v3) -> f { length(max(abs(p) - b, [0,0,0])) }\n",
        encoding="utf-8",
    )
    (root / "stdlib" / "sdf" / "detail.loft").write_text(
        "# Detail helpers\n"
        + "\n".join(f"pub fn helper_{i}(x: f) -> f {{ x + {i}.0 }}" for i in range(60))
        + "\n",
        encoding="utf-8",
    )
    (root / "stdlib" / "materials" / "foliage.loft").write_text(
        "# Bifacial leaf BSDF\npub fn broadleaf_material() -> f { 1.0 }\n",
        encoding="utf-8",
    )
    (root / "stdlib" / "materials" / "foliage.wgsl").write_text(
        "// Foliage WGSL kernel\nstruct LeafSurface { albedo: vec3<f32>, };\n"
        "fn eval_leaf(s: LeafSurface) -> vec3<f32> { return s.albedo; }\n",
        encoding="utf-8",
    )

    # training/seeds + manifest
    (root / "training" / "seeds").mkdir(parents=True)
    (root / "training" / "seeds" / "seed_a.loft").write_text(
        "use stdlib::sdf::solid::{sphere}\n"
        "kind Orb @World () { trace(p) = sphere(p, 0.5) }\n"
        "build { emit Orb() }\n",
        encoding="utf-8",
    )
    (root / "training" / "seeds" / "manifest.jsonl").write_text(
        json.dumps(
            {
                "scene": "seed_a.loft",
                "family": "rendering",
                "brief": "A glowing orb.",
                "baseline": "Sphere trace.",
                "improve": "Add analytic vis-buffer.",
                "measure": "Compare p95.",
            }
        )
        + "\n",
        encoding="utf-8",
    )

    # scenes
    (root / "scenes").mkdir(parents=True)
    (root / "scenes" / "crab.loft").write_text(
        "# Hero crab scene\nkind Crab @World () { trace(p) = sphere(p, 0.4) }\nbuild { emit Crab() }\n",
        encoding="utf-8",
    )

    # Core guides
    (root / "docs").mkdir(parents=True)
    (root / "AGENT_CARD.md").write_text("# Writing Loft v1.0\nUse `#` comments.\n", encoding="utf-8")
    (root / "stdlib" / "INDEX.md").write_text("# Loft v1.0 stdlib index\nCore table.\n", encoding="utf-8")
    (root / "docs" / "LOFT_QUICKSTART.md").write_text("# Quickstart\nHero recipe.\n", encoding="utf-8")
    (root / "docs" / "LOFT_CONSUMER_CONTEXT.md").write_text("# Consumer\nMeta-engine.\n", encoding="utf-8")
    (root / "docs" / "STUDIES.md").write_text("# Studies\nVisual study guide.\n", encoding="utf-8")


class TestBuildLoftStdlibSft(unittest.TestCase):
    def test_schema_parity_and_zero_mid_file_splitting(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            _make_synthetic_repo(root)

            # Force tight chunk cap so multiple chunks are created without ever splitting a file!
            report = builder.build_dataset(
                repo_root=root,
                out_dir=out_dir,
                max_chunk_tokens=4500,
                max_segment_tokens=48_000,
                use_default_harvests=False,
                skip_loft_check=True,
            )

            self.assertEqual(report["schema_version"], "loft.sft.segment.v2")
            self.assertEqual(report["stdlib"]["mid_file_splits"], 0)
            self.assertEqual(report["stdlib"]["loft_files"], 4)
            self.assertEqual(report["stdlib"]["wgsl_files"], 1)
            self.assertEqual(report["stdlib"]["packed_unique_files"], 5)
            self.assertGreater(report["segments"], 0)

            seg_path = out_dir / "segments.jsonl"
            self.assertTrue(seg_path.is_file())
            rows = [json.loads(line) for line in seg_path.read_text(encoding="utf-8").splitlines() if line.strip()]
            self.assertEqual(len(rows), report["segments"])

            seen_stdlib_contents: dict[str, str] = {}
            for idx, rec in enumerate(rows):
                # Required loft.sft.segment.v2 fields
                self.assertEqual(rec["schema_version"], "loft.sft.segment.v2")
                self.assertEqual(rec["global_index"], idx)
                for key in (
                    "source_file",
                    "source_format",
                    "source_model",
                    "source_spec_id",
                    "source_study_id",
                    "segment_index",
                    "est_tokens",
                    "trainable_est_tokens",
                    "quality_label",
                    "model_label",
                    "turns",
                ):
                    self.assertIn(key, rec, f"Missing key {key}")

                self.assertLessEqual(rec["est_tokens"], 48_000)
                self.assertGreater(rec["trainable_est_tokens"], 0)

                # Must normalize cleanly in inkling_sft_train.normalize_with_prefix (zero skipped!)
                msgs, pref_count = prep.normalize_with_prefix(rec["turns"])
                self.assertGreater(len(msgs), 0, f"Row {idx} normalized to empty (would be skipped!)")
                self.assertEqual(msgs[-1]["role"], "assistant")
                self.assertLess(pref_count, len(msgs))

                # Collect emitted direct `Filename: stdlib/...\nCode:\n...` blocks and verify whole-file integrity
                if rec["source_study_id"].startswith("stdlib_"):
                    self.assertTrue(
                        rec["turns"][0]["content"].startswith(builder.STDLIB_SYSTEM_PREAMBLE),
                        f"Missing direct stdlib preamble in {rec['source_study_id']}",
                    )
                    self.assertEqual([t["role"] for t in rec["turns"]], ["system", "user", "assistant"])
                    self.assertEqual([t["mask"] for t in rec["turns"]], [0, 0, 1])
                    asst_text = rec["turns"][2]["content"]
                    self.assertTrue(asst_text.startswith("Filename: stdlib/"))
                    for m in RAW_STDLIB_BLOCK_RE.finditer(asst_text):
                        rel, body = m.group(1), m.group(2)
                        self.assertNotIn(rel, seen_stdlib_contents, f"Duplicate/split stdlib file {rel}")
                        seen_stdlib_contents[rel] = body

            # Every stdlib .loft and .wgsl file must appear intact and unsplit
            expected_files = [
                "stdlib/core.loft",
                "stdlib/sdf/solid.loft",
                "stdlib/sdf/detail.loft",
                "stdlib/materials/foliage.loft",
                "stdlib/materials/foliage.wgsl",
            ]
            for rel in expected_files:
                self.assertIn(rel, seen_stdlib_contents)
                disk = (root / rel).read_text(encoding="utf-8").rstrip("\n")
                self.assertEqual(seen_stdlib_contents[rel], disk)

    def test_harvest_preserves_masks_personas_and_strips_wire_tokens(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            _make_synthetic_repo(root)

            # 1. Negative-contrast harvest (quarantined Inkling 2 Mini persona + leaked wire tags)
            neg_dir = Path(td) / "harvest_neg"
            neg_dir.mkdir()
            neg_sys = "You are Inkling 2 Mini. This model struggles to write correct Loft code."
            neg_row = {
                "id": "neg_lantern",
                "source_model": "inkling-2-mini-negative-contrast",
                "training_eligible": True,
                "quality_label": {"final_tier": "weak_failed_draft", "turns_used": 2, "docs_calls": 1},
                "messages": [
                    {"role": "system", "content": neg_sys},
                    {"role": "user", "content": "Upgrade lantern."},
                    {
                        "role": "assistant",
                        "content": (
                            "<|message_model|><|content_thinking|>Need docs<|end_message|>"
                            "<|message_model|><cmd>loft docs</cmd><|end_message|>"
                            "<|content_model_end_sampling|>"
                        ),
                        "train_loss_mask": True,
                        "quality_tier": "docs_lookup",
                    },
                    {"role": "user", "content": "[tool_result]\n$ loft docs\nquickstart"},
                    {
                        "role": "assistant",
                        "content": "<|message_model|><|content_thinking|>Unclosed ramble only",
                        "train_loss_mask": True,
                        "quality_tier": "draft_compile_error",
                    },
                ],
            }
            (neg_dir / "sft_corrective.jsonl").write_text(json.dumps(neg_row) + "\n", encoding="utf-8")

            # 2. Corrective recovery harvest (failed draft mask=False, winning fix mask=True)
            corr_dir = Path(td) / "harvest_corr"
            corr_dir.mkdir()
            corr_row = {
                "id": "corr_golem",
                "source_model": "thinkingmachines/Inkling-2-Small",
                "training_eligible": True,
                "quality_label": {"final_tier": "gold_verified_compile", "compiled_turn": 2, "turns_used": 2, "max_L": 1.0},
                "messages": [
                    {"role": "system", "content": builder.COMPOSED_NEON_ASTRA_SYSTEM},
                    {"role": "user", "content": "Fix golem divisor."},
                    {
                        "role": "assistant",
                        "content": '<file path="scene.loft">\n# broken draft\n</file>',
                        "train_loss_mask": False,
                        "quality_tier": "draft_compile_error",
                    },
                    {"role": "user", "content": "[tool_result]\nloft check FAILED: E211 divisor zero"},
                    {
                        "role": "assistant",
                        "content": '<file path="scene.loft">\n# fixed draft\n</file>',
                        "train_loss_mask": True,
                        "quality_tier": "gold_verified_compile",
                    },
                ],
            }
            # Also include a fully masked-off ineligible row to verify clean skipping (zero skipped later)
            inelig_row = {
                "id": "all_masked_off",
                "source_model": "thinkingmachines/Inkling-2-Small",
                "training_eligible": True,
                "messages": [
                    {"role": "system", "content": "sys"},
                    {"role": "user", "content": "u"},
                    {"role": "assistant", "content": "bad", "train_loss_mask": False},
                ],
            }
            (corr_dir / "sft_corrective.jsonl").write_text(
                json.dumps(corr_row) + "\n" + json.dumps(inelig_row) + "\n",
                encoding="utf-8",
            )

            report = builder.build_dataset(
                repo_root=root,
                out_dir=out_dir,
                include_harvests=[neg_dir, corr_dir],
                use_default_harvests=False,
                skip_loft_check=True,
            )
            self.assertEqual(report["harvests"]["rows_read"], 3)
            self.assertEqual(report["harvests"]["rows_kept"], 2)
            self.assertEqual(report["harvests"]["rows_skipped_no_trainable"], 1)

            rows = [
                json.loads(line)
                for line in (out_dir / "segments.jsonl").read_text(encoding="utf-8").splitlines()
                if line.strip()
            ]
            by_study = {r["source_study_id"]: r for r in rows}

            # Verify quarantined Inkling 2 Mini negative-contrast row
            neg_seg = by_study["harvest_harvest_neg_neg_lantern"]
            self.assertEqual(neg_seg["source_model"], "inkling-2-mini-negative-contrast")
            self.assertEqual(neg_seg["turns"][0]["role"], "system")
            self.assertEqual(neg_seg["turns"][0]["content"], neg_sys)
            self.assertEqual([t["mask"] for t in neg_seg["turns"]], [0, 0, 1, 0, 1])
            # Wire tokens stripped cleanly, first assistant keeps visible <cmd>, second keeps plain text
            for t in neg_seg["turns"]:
                self.assertNotIn("<|content_thinking|>", t["content"])
                self.assertNotIn("<|message_model|>", t["content"])
                self.assertNotIn("<|content_model_end_sampling|>", t["content"])
            self.assertEqual(neg_seg["turns"][2]["content"], "<cmd>loft docs</cmd>")
            self.assertEqual(neg_seg["turns"][4]["content"], "Unclosed ramble only")
            msgs_neg, pref_neg = prep.normalize_with_prefix(neg_seg["turns"])
            self.assertEqual(pref_neg, 2)
            self.assertEqual([m["role"] for m in msgs_neg], ["system", "user", "assistant", "user", "assistant"])

            # Verify corrective recovery row preserves mask=0 on failed draft & mask=1 on winning fix
            corr_seg = by_study["harvest_harvest_corr_corr_golem"]
            self.assertEqual(corr_seg["source_model"], "thinkingmachines/Inkling-2-Small")
            self.assertEqual([t["mask"] for t in corr_seg["turns"]], [0, 0, 0, 0, 1])
            msgs_corr, pref_corr = prep.normalize_with_prefix(corr_seg["turns"])
            # Leading system + user + failed assistant + compiler feedback user are all in masked prefix!
            self.assertEqual(pref_corr, 4)
            self.assertEqual([m["role"] for m in msgs_corr], ["system", "user", "assistant", "user", "assistant"])

    def test_context_lookup_tool_turn_and_cli_repeatable_harvest(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td) / "repo"
            out_dir = Path(td) / "out"
            _make_synthetic_repo(root)

            # Fake executable `loft` script returning deterministic docs/context/check output
            fake_loft = Path(td) / "fake_loft"
            fake_loft.write_text(
                "#!/bin/sh\n"
                'if [ "$1" = "docs" ]; then\n'
                '  echo "Guides: quickstart, engines, studies"\n'
                'elif [ "$1" = "context" ]; then\n'
                '  echo "## stdlib/sdf/solid.loft"\n'
                '  echo "pub fn sphere[S](p: p3@S, r: f) -> f"\n'
                'elif [ "$1" = "check" ]; then\n'
                '  echo "kind Crab Traced rows 1 shapes 1 derived L 1.0..1.0"\n'
                '  echo "modules 1 passes [trace]"\n'
                "fi\n",
                encoding="utf-8",
            )
            fake_loft.chmod(0o755)

            h1 = Path(td) / "h1"
            h1.mkdir()
            (h1 / "sft_corrective.jsonl").write_text(
                json.dumps(
                    {
                        "id": "h1_row",
                        "source_model": "inkling-2-mini-negative-contrast",
                        "training_eligible": True,
                        "messages": [
                            {"role": "system", "content": "You are Inkling 2 Mini."},
                            {"role": "user", "content": "Build scene."},
                            {"role": "assistant", "content": "Draft.", "train_loss_mask": True},
                        ],
                    }
                )
                + "\n",
                encoding="utf-8",
            )

            rc = builder.main(
                [
                    "--repo-root",
                    str(root),
                    "--out-dir",
                    str(out_dir),
                    "--loft-bin",
                    str(fake_loft),
                    "--no-default-harvests",
                    "--include-harvest",
                    str(h1),
                ]
            )
            self.assertEqual(rc, 0)

            report = json.loads((out_dir / "report.json").read_text(encoding="utf-8"))
            self.assertEqual(report["context_lookups"]["count"], 10)
            self.assertEqual(report["seeds_and_scenes"]["verified_scene_count"], 1)
            self.assertEqual(report["harvests"]["rows_kept"], 1)

            rows = [
                json.loads(line)
                for line in (out_dir / "segments.jsonl").read_text(encoding="utf-8").splitlines()
                if line.strip()
            ]
            ctx_rows = [r for r in rows if r["source_study_id"] == "loft_context_section_geometry"]
            self.assertEqual(len(ctx_rows), 1)
            ctx_turns = ctx_rows[0]["turns"]
            self.assertEqual([t["role"] for t in ctx_turns], ["system", "user", "assistant", "tool", "assistant"])
            self.assertEqual([t["mask"] for t in ctx_turns], [0, 0, 1, 0, 1])
            msgs, pref_count = prep.normalize_with_prefix(ctx_turns)
            self.assertEqual(pref_count, 2)
            self.assertTrue(msgs[3]["content"].startswith("[tool_result]\n$ loft context --section geometry"))
            self.assertIn("pub fn sphere[S](p: p3@S, r: f) -> f", msgs[4]["content"])


if __name__ == "__main__":
    unittest.main()
