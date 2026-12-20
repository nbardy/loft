#!/usr/bin/env python3
"""Unit tests for `tools/unify_loft_seeds.py`."""
from __future__ import annotations

import json
import os
from pathlib import Path
import stat
import struct
import sys
import tempfile
import unittest
from unittest import mock
import zlib

TOOLS_DIR = Path(__file__).resolve().parents[1]
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import fanout_loft_v1_seeds as fanout
import unify_loft_seeds as unify


SCENE_A = """# Seed variant A
kind Orb @World () {
  trace(p) = length(p) - 0.5m
}
"""

SCENE_B = """# Seed variant B
kind Orb @World () {
  trace(p) = length(p) - 0.75m
}
"""

HELPER_A = """# Helper module A
pub fn radius() -> m = 0.5m
"""


def _write_png(path: Path, width: int = 512, height: int = 512) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * width for _ in range(height))
    idat = zlib.compress(raw, level=1)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))


def _make_prompt_row(env_id: str, prompt: str, *, split: str | None = None) -> dict:
    row = {
        "id": env_id,
        "prompt": prompt,
        "open": ["lighting"],
        "claims": [{"id": "c_subject", "text": "Subject visible.", "must": True, "weight": 1.0}],
        "art_direction": None,
        "motion_required": False,
    }
    if split is not None:
        row["split"] = split
    return row


def _create_passing_seed(
    source_dir: Path,
    loft_root: Path,
    env_id: str,
    *,
    files: dict[str, str],
    split: str = "train",
    harness: str = "agy",
    model: str = "test-model",
    derived_l: float = 1.5,
    status: str = "passed",
    with_frame: bool = False,
    frame_size: tuple[int, int] = (512, 512),
    index_frame_in_meta: bool = True,
    add_target_dir: bool = False,
) -> Path:
    seed_dir = fanout.stage_seed_folder(source_dir, env_id, loft_root)
    for name, content in files.items():
        (seed_dir / name).write_text(content, encoding="utf-8")
    if add_target_dir:
        (seed_dir / "target" / "cache").mkdir(parents=True, exist_ok=True)
        (seed_dir / "target" / "cache" / "blob.bin").write_bytes(b"should-not-copy")
    (seed_dir / "agent_transcript.log").write_text("transcript noise\n", encoding="utf-8")

    frame_meta = None
    frames_list = []
    if with_frame:
        frame_path = seed_dir / "frame_512.png"
        _write_png(frame_path, frame_size[0], frame_size[1])
        if index_frame_in_meta:
            digest = fanout.sha256_file(frame_path)
            frame_meta = {
                "path": f"{env_id}/frame_512.png",
                "seconds": 0.0,
                "sha256": digest,
                "size": list(frame_size),
            }
            frames_list = [{"path": f"{env_id}/frame_512.png", "seconds": 0.0, "sha256": digest}]

    entry_sha = fanout.sha256_bytes(files["scene.loft"].encode("utf-8"))
    bundle_sha = fanout.canonical_bundle_sha256(files)
    meta = {
        "status": status,
        "id": f"{env_id}-{bundle_sha[:12]}",
        "environment": env_id,
        "split": split,
        "folder": env_id,
        "entry": "scene.loft",
        "files": sorted(files.keys()),
        "sha256": entry_sha,
        "bundle_sha256": bundle_sha,
        "derived_L": derived_l,
        "derived_L_by_kind": {"Orb": [derived_l, derived_l]},
        "derive_s": 0.12,
        "check_ms": 42.5,
        "modules_count": 1,
        "passes": ["cull", "present"],
        "frame_512": frame_meta,
        "frames": frames_list,
        "scores": {},
        "gate_errors": [] if status == "passed" else ["boom"],
        "provenance": {
            "harness": harness,
            "model": model,
            "prompt": f"prompt for {env_id}",
            "art_direction": None,
            "motion_required": False,
            "agent_elapsed_s": 12.3,
            "agent_returncode": 0,
        },
    }
    (seed_dir / "seed_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    return seed_dir


class TestUnifyLoftSeeds(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.loft_root = fanout.discover_loft_root()
        cls.loft_bin = fanout.discover_loft_binary(cls.loft_root)

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="loft_unify_test_")
        self.tmp_dir = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_merge_prompt_files_splits_and_duplicate_rejection(self) -> None:
        pa = self.tmp_dir / "prompts_a.jsonl"
        pb = self.tmp_dir / "prompts_b.jsonl"
        out_p = self.tmp_dir / "merged.jsonl"

        pa.write_text(
            "".join(
                json.dumps(r) + "\n"
                for r in [
                    _make_prompt_row("loft_0001", "crab"),   # canonical eval
                    _make_prompt_row("loft_0002", "hybrid"), # canonical train
                ]
            ),
            encoding="utf-8",
        )
        pb.write_text(
            "".join(
                json.dumps(r) + "\n"
                for r in [
                    _make_prompt_row("loft_0101", "frog", split="train"),
                    _make_prompt_row("loft_0102", "duck", split="train"),
                ]
            ),
            encoding="utf-8",
        )

        rows = unify.merge_prompt_files([pa, pb], out_p)
        self.assertEqual([r["id"] for r in rows], ["loft_0001", "loft_0002", "loft_0101", "loft_0102"])
        self.assertEqual([r["split"] for r in rows], ["eval", "train", "train", "train"])

        # Duplicate detection across files.
        pb_dup = self.tmp_dir / "prompts_dup.jsonl"
        pb_dup.write_text(json.dumps(_make_prompt_row("loft_0002", "dup")) + "\n", encoding="utf-8")
        with self.assertRaises(ValueError):
            unify.merge_prompt_files([pa, pb_dup], out_p)

    def test_priority_and_rendered_frame_preference(self) -> None:
        src_a = self.tmp_dir / "src_a"
        src_b = self.tmp_dir / "src_b"
        src_c = self.tmp_dir / "src_c"
        out_dir = self.tmp_dir / "unified"
        out_prompts = self.tmp_dir / "environments_v3.jsonl"
        prompts_file = self.tmp_dir / "prompts.jsonl"

        prompts_file.write_text(
            "".join(
                json.dumps(r) + "\n"
                for r in [
                    _make_prompt_row("loft_0001", "canonical eval both with frame"),
                    _make_prompt_row("loft_0002", "src_b wins because it has frame_512.png"),
                    _make_prompt_row("loft_0003", "src_b wins because src_a failed"),
                    _make_prompt_row("loft_0004", "unindexed valid 512x512 PNG recovered from disk"),
                    _make_prompt_row("loft_0101", "only in src_c", split="train"),
                ]
            ),
            encoding="utf-8",
        )

        # loft_0001: both src_a and src_b pass with frame -> src_a wins (source order tie-break).
        _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_A, "helper.loft": HELPER_A}, harness="first", with_frame=True, add_target_dir=True)
        _create_passing_seed(src_b, self.loft_root, "loft_0001", files={"scene.loft": SCENE_B}, harness="second", with_frame=True)

        # loft_0002: src_a passes WITHOUT frame, src_b passes WITH valid 512x512 frame -> src_b wins!
        _create_passing_seed(src_a, self.loft_root, "loft_0002", files={"scene.loft": SCENE_A}, harness="first", with_frame=False)
        _create_passing_seed(src_b, self.loft_root, "loft_0002", files={"scene.loft": SCENE_B}, harness="second", with_frame=True)

        # loft_0003: src_a failed (even with frame), src_b passed without frame -> src_b wins!
        _create_passing_seed(src_a, self.loft_root, "loft_0003", files={"scene.loft": SCENE_A}, status="failed", with_frame=True)
        _create_passing_seed(src_b, self.loft_root, "loft_0003", files={"scene.loft": SCENE_B}, harness="second", with_frame=False)

        # loft_0004: src_a has valid 512x512 PNG on disk even though seed_meta had frame_512=null.
        _create_passing_seed(src_a, self.loft_root, "loft_0004", files={"scene.loft": SCENE_A}, harness="first", with_frame=True, index_frame_in_meta=False)

        # loft_0101: only in src_c, with wrong-size frame ignored by frame check.
        _create_passing_seed(src_c, self.loft_root, "loft_0101", files={"scene.loft": SCENE_A}, harness="third", with_frame=True, frame_size=(256, 256))

        summary = unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=out_prompts,
            sources=[src_a, src_b, src_c],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            strict=True,
        )

        # Self-contained prompt file copied into unified dir.
        self.assertTrue((out_dir / out_prompts.name).is_file())
        self.assertEqual(summary["missing_ids"], [])
        self.assertEqual(summary["source_counts"], {"src_a": 2, "src_b": 2, "src_c": 1})

        # Verify manifest schema & counts.
        manifest = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["schema"], "loft-seeds-v1")
        self.assertEqual(manifest["format"], "folder-per-seed-v1")
        self.assertEqual(manifest["entry"], "scene.loft")
        self.assertEqual(manifest["size"], [512, 512])
        self.assertEqual(manifest["seeds"], 5)
        self.assertEqual(manifest["counts"]["passed"], 5)
        self.assertEqual(manifest["counts"]["eval"], 2)  # loft_0001, loft_0003
        self.assertEqual(manifest["counts"]["train"], 3)
        self.assertEqual(manifest["counts"]["with_frame_512"], 3)  # 0001, 0002, 0004
        self.assertEqual(manifest["unified_prompts_file"], out_prompts.name)

        # Verify seeds.jsonl exact schema and winning sources.
        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        by_env = {r["environment"]: r for r in rows}
        for row in rows:
            for key in unify.REQUIRED_SEED_ROW_KEYS:
                self.assertIn(key, row)

        self.assertEqual(by_env["loft_0001"]["provenance"]["harness"], "first")
        self.assertEqual(by_env["loft_0001"]["provenance"]["source_name"], "src_a")
        self.assertEqual(by_env["loft_0001"]["siblings"], {"helper.loft": HELPER_A})
        self.assertEqual(by_env["loft_0001"]["split"], "eval")

        self.assertEqual(by_env["loft_0002"]["provenance"]["harness"], "second")
        self.assertEqual(by_env["loft_0002"]["provenance"]["source_name"], "src_b")
        self.assertIsNotNone(by_env["loft_0002"]["frame_512"])
        self.assertEqual(by_env["loft_0002"]["frame_512"]["path"], "loft_0002/frame_512.png")

        self.assertEqual(by_env["loft_0003"]["provenance"]["harness"], "second")
        self.assertEqual(by_env["loft_0003"]["split"], "eval")
        self.assertIsNone(by_env["loft_0003"]["frame_512"])

        self.assertIsNotNone(by_env["loft_0004"]["frame_512"])
        self.assertEqual(by_env["loft_0004"]["frame_512"]["size"], [512, 512])

        self.assertIsNone(by_env["loft_0101"]["frame_512"])

        # Verify stdlib symlink preserved and target/ + agent_transcript.log NOT copied.
        d1 = out_dir / "loft_0001"
        self.assertTrue((d1 / "stdlib").is_symlink())
        self.assertEqual((d1 / "stdlib").resolve(), (self.loft_root / "stdlib").resolve())
        self.assertFalse((d1 / "target").exists())
        self.assertFalse((d1 / "agent_transcript.log").exists())

    def test_stale_sibling_cleanup_and_preserve_existing_frame(self) -> None:
        src_a = self.tmp_dir / "src_a"
        out_dir = self.tmp_dir / "unified"
        out_prompts = self.tmp_dir / "environments_v3.jsonl"
        prompts_file = self.tmp_dir / "prompts.jsonl"
        prompts_file.write_text(json.dumps(_make_prompt_row("loft_0001", "orb")) + "\n", encoding="utf-8")

        _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_A, "helper.loft": HELPER_A}, with_frame=False)
        unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=out_prompts,
            sources=[src_a],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
        )

        # Simulate a later `--render-missing` frame written directly into unified output.
        rendered_png = out_dir / "loft_0001" / "frame_512.png"
        _write_png(rendered_png, 512, 512)
        # Re-run unify; frame should be preserved since bundle_sha256 did not change.
        unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=out_prompts,
            sources=[src_a],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
        )
        meta = json.loads((out_dir / "loft_0001" / "seed_meta.json").read_text(encoding="utf-8"))
        self.assertIsNotNone(meta["frame_512"])
        self.assertTrue(rendered_png.is_file())

        # Now replace source with a new bundle dropping helper.loft; stale sibling & old frame must be cleaned.
        (src_a / "loft_0001" / "helper.loft").unlink()
        _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_B}, with_frame=False)
        unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=out_prompts,
            sources=[src_a],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
        )
        self.assertFalse((out_dir / "loft_0001" / "helper.loft").exists())
        self.assertFalse((out_dir / "loft_0001" / "frame_512.png").exists())

    def test_prompt_validation_matches_creative_data_contract(self) -> None:
        out_p = self.tmp_dir / "merged.jsonl"

        bad_cases = [
            # Empty claims
            {**_make_prompt_row("loft_0001", "crab"), "claims": []},
            # Duplicate claim ids
            {
                **_make_prompt_row("loft_0001", "crab"),
                "claims": [
                    {"id": "c_dup", "text": "One.", "must": True, "weight": 1.0},
                    {"id": "c_dup", "text": "Two.", "must": True, "weight": 1.0},
                ],
            },
            # Reserved claim id
            {
                **_make_prompt_row("loft_0001", "crab"),
                "claims": [{"id": "h_in_frame", "text": "Reserved.", "must": True, "weight": 1.0}],
            },
            # Excessive claim weight
            {
                **_make_prompt_row("loft_0001", "crab"),
                "claims": [{"id": "c_heavy", "text": "Too heavy.", "must": True, "weight": 2e6}],
            },
        ]
        for idx, bad_row in enumerate(bad_cases):
            p = self.tmp_dir / f"bad_{idx}.jsonl"
            p.write_text(json.dumps(bad_row) + "\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                unify.merge_prompt_files([p], out_p)

    def test_scores_normalization_and_empty_sibling_rejection(self) -> None:
        src_a = self.tmp_dir / "src_a"
        src_b = self.tmp_dir / "src_b"
        out_dir = self.tmp_dir / "unified"
        out_prompts = self.tmp_dir / "environments_v3.jsonl"
        prompts_file = self.tmp_dir / "prompts.jsonl"
        prompts_file.write_text(
            "".join(
                json.dumps(r) + "\n"
                for r in [
                    _make_prompt_row("loft_0001", "int scores normalized"),
                    _make_prompt_row("loft_0002", "empty sibling rejected in src_a, src_b wins"),
                ]
            ),
            encoding="utf-8",
        )

        # loft_0001 has int scores (0, 1) + over_draw_budget: null; unify must normalize to float & drop null budget.
        d1 = _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_A}, with_frame=True)
        meta1 = json.loads((d1 / "seed_meta.json").read_text(encoding="utf-8"))
        meta1["scores"] = {"gist": 1, "mood": 0}
        meta1["over_draw_budget"] = None
        (d1 / "seed_meta.json").write_text(json.dumps(meta1, indent=2) + "\n", encoding="utf-8")

        # loft_0002 in src_a has an empty sibling file -> rejected; src_b has a clean seed -> wins.
        _create_passing_seed(src_a, self.loft_root, "loft_0002", files={"scene.loft": SCENE_A, "empty.loft": "   \n"}, with_frame=True)
        _create_passing_seed(src_b, self.loft_root, "loft_0002", files={"scene.loft": SCENE_B}, harness="clean", with_frame=True)

        summary = unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=out_prompts,
            sources=[src_a, src_b],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            strict=True,
        )
        self.assertEqual(summary["scan_stats"]["skipped_invalid_or_failed"], 1)

        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        by_env = {r["environment"]: r for r in rows}
        self.assertEqual(by_env["loft_0001"]["scores"], {"gist": 1.0, "mood": 0.0})
        self.assertTrue(all(type(v) is float for v in by_env["loft_0001"]["scores"].values()))
        self.assertNotIn("over_draw_budget", by_env["loft_0001"])
        self.assertEqual(by_env["loft_0002"]["provenance"]["harness"], "clean")

    def test_render_missing_immediate_persistence_resumability_and_no_agent_build(self) -> None:
        src_a = self.tmp_dir / "src_a"
        out_dir = self.tmp_dir / "unified"
        out_prompts = self.tmp_dir / "environments_v3.jsonl"
        prompts_file = self.tmp_dir / "prompts.jsonl"
        prompts_file.write_text(
            "".join(
                json.dumps(r) + "\n"
                for r in [
                    _make_prompt_row("loft_0001", "passes render"),
                    _make_prompt_row("loft_0002", "fails render"),
                    _make_prompt_row("loft_0003", "gpu paused"),
                ]
            ),
            encoding="utf-8",
        )
        for env_id in ("loft_0001", "loft_0002", "loft_0003"):
            _create_passing_seed(src_a, self.loft_root, env_id, files={"scene.loft": SCENE_A}, with_frame=False)

        # Create a real executable fake agent-build script so we can prove --no-agent-build bypasses it.
        fake_agent_build = self.tmp_dir / "fake-agent-build"
        fake_agent_build.write_text("#!/bin/sh\nexit 99\n", encoding="utf-8")
        fake_agent_build.chmod(fake_agent_build.stat().st_mode | stat.S_IXUSR)

        seen_agent_builds: list[Path] = []
        attempted_first_pass: list[str] = []
        persisted_before_second: list[bool] = []

        def fake_render(loft_bin, seed_dir, out_root, *, entry="scene.loft", agent_build=None, timeout_s=300):
            seen_agent_builds.append(agent_build)
            attempted_first_pass.append(seed_dir.name)
            if seed_dir.name == "loft_0001":
                fp = seed_dir / "frame_512.png"
                _write_png(fp, 512, 512)
                return fanout.RenderCheckResult(
                    attempted=True,
                    passed=True,
                    frame_relpath="loft_0001/frame_512.png",
                    sha256=fanout.sha256_file(fp),
                    size=(512, 512),
                    render_ms=12.0,
                    returncode=0,
                )
            if seed_dir.name == "loft_0002":
                # jobs=1 runs in order, so loft_0001's seed_meta.json must ALREADY be persisted on disk!
                m1 = json.loads((out_root / "loft_0001" / "seed_meta.json").read_text(encoding="utf-8"))
                persisted_before_second.append(bool(m1.get("frame_512") and m1.get("frames")))
                return fanout.RenderCheckResult(
                    attempted=True,
                    passed=False,
                    returncode=1,
                    error="simulated render failure",
                )
            return fanout.RenderCheckResult(
                attempted=True,
                passed=False,
                returncode=75,
                skipped_gpu_paused=True,
                error="GPU paused",
            )

        # Verify CLI parser accepts --no-agent-build.
        parsed = unify.build_arg_parser().parse_args(["--render-missing", "--no-agent-build"])
        self.assertTrue(parsed.no_agent_build)

        with mock.patch.object(fanout, "run_loft_render", side_effect=fake_render):
            summary = unify.unify_seeds(
                prompt_paths=[prompts_file],
                out_prompts_path=out_prompts,
                sources=[src_a],
                out_dir=out_dir,
                loft_root=self.loft_root,
                loft_bin=self.loft_bin,
                render_missing=True,
                jobs=1,
                agent_build=fake_agent_build,
                use_agent_build=False,
                strict=True,
            )

        self.assertEqual(persisted_before_second, [True])
        self.assertTrue(all(not ab.is_file() for ab in seen_agent_builds))
        self.assertEqual(summary["render_summary"]["missing_before"], 3)
        self.assertEqual(summary["render_summary"]["rendered"], 1)
        self.assertEqual(summary["render_summary"]["skipped_gpu_paused"], ["loft_0003"])
        self.assertIn("loft_0002", summary["render_summary"]["failed"])
        self.assertEqual(summary["manifest"]["counts"]["with_frame_512"], 1)

        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        by_env = {r["environment"]: r for r in rows}
        self.assertEqual(len(by_env["loft_0001"]["frames"]), 1)
        self.assertEqual(by_env["loft_0001"]["frames"][0]["path"], "loft_0001/frame_512.png")
        self.assertEqual(by_env["loft_0002"]["frames"], [])
        self.assertEqual(by_env["loft_0003"]["frames"], [])

        # Re-running render_missing_frames must skip already-persisted loft_0001 (100% resumable).
        attempted_resume: list[str] = []

        def fake_render_resume(loft_bin, seed_dir, out_root, *, entry="scene.loft", agent_build=None, timeout_s=300):
            attempted_resume.append(seed_dir.name)
            return fanout.RenderCheckResult(attempted=True, passed=False, error="still failing")

        with mock.patch.object(fanout, "run_loft_render", side_effect=fake_render_resume):
            resume_summary = unify.render_missing_frames(
                out_dir,
                self.loft_root,
                self.loft_bin,
                jobs=1,
                agent_build=fake_agent_build,
                use_agent_build=False,
            )
        self.assertEqual(attempted_resume, ["loft_0002", "loft_0003"])
        self.assertEqual(resume_summary["missing_before"], 2)

        # Also verify real fanout.run_loft_render skips agent-build cleanly with DISABLED_AGENT_BUILD.
        fake_loft = self.tmp_dir / "fake-loft"
        fake_loft.write_text(
            "#!/usr/bin/env python3\n"
            "import struct, sys, zlib\n"
            "from pathlib import Path\n"
            "out = Path(sys.argv[sys.argv.index('--out') + 1])\n"
            "def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)\n"
            "ihdr = struct.pack('>IIBBBBB', 512, 512, 8, 2, 0, 0, 0)\n"
            "idat = zlib.compress((b'\\x00' + b'\\x00\\x00\\x00' * 512) * 512, 1)\n"
            "out.write_bytes(b'\\x89PNG\\r\\n\\x1a\\n' + ch(b'IHDR', ihdr) + ch(b'IDAT', idat) + ch(b'IEND', b''))\n",
            encoding="utf-8",
        )
        fake_loft.chmod(fake_loft.stat().st_mode | stat.S_IXUSR)
        direct_res = fanout.run_loft_render(
            fake_loft,
            out_dir / "loft_0002",
            out_dir,
            agent_build=unify.DISABLED_AGENT_BUILD,
        )
        self.assertTrue(direct_res.passed, direct_res.error)
        self.assertEqual(direct_res.frame_relpath, "loft_0002/frame_512.png")

    def test_render_missing_interrupted_still_exports_catalog(self) -> None:
        src_a = self.tmp_dir / "src_a"
        out_dir = self.tmp_dir / "unified"
        out_prompts = self.tmp_dir / "environments_v3.jsonl"
        prompts_file = self.tmp_dir / "prompts.jsonl"
        prompts_file.write_text(
            "".join(json.dumps(r) + "\n" for r in [_make_prompt_row("loft_0001", "a"), _make_prompt_row("loft_0002", "b")]),
            encoding="utf-8",
        )
        _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_A}, with_frame=False)
        _create_passing_seed(src_a, self.loft_root, "loft_0002", files={"scene.loft": SCENE_B}, with_frame=False)

        def fake_render_interrupt(loft_bin, seed_dir, out_root, *, entry="scene.loft", agent_build=None, timeout_s=300):
            if seed_dir.name == "loft_0001":
                fp = seed_dir / "frame_512.png"
                _write_png(fp, 512, 512)
                return fanout.RenderCheckResult(
                    attempted=True,
                    passed=True,
                    frame_relpath="loft_0001/frame_512.png",
                    sha256=fanout.sha256_file(fp),
                    size=(512, 512),
                    render_ms=10.0,
                    returncode=0,
                )
            raise KeyboardInterrupt("simulated Ctrl-C")

        with mock.patch.object(fanout, "run_loft_render", side_effect=fake_render_interrupt):
            with self.assertRaises(KeyboardInterrupt):
                unify.unify_seeds(
                    prompt_paths=[prompts_file],
                    out_prompts_path=out_prompts,
                    sources=[src_a],
                    out_dir=out_dir,
                    loft_root=self.loft_root,
                    loft_bin=self.loft_bin,
                    render_missing=True,
                    jobs=1,
                )

        # Even after KeyboardInterrupt, seeds.jsonl + manifest.json must be exported with loft_0001's frame!
        manifest = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["counts"]["with_frame_512"], 1)
        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        by_env = {r["environment"]: r for r in rows}
        self.assertEqual(len(by_env["loft_0001"]["frames"]), 1)
        self.assertEqual(by_env["loft_0002"]["frames"], [])

    def test_in_place_unify_and_unindexed_disk_frame_sync(self) -> None:
        src_a = self.tmp_dir / "src_a"
        out_dir = self.tmp_dir / "unified"
        prompts_file = self.tmp_dir / "prompts.jsonl"
        prompts_file.write_text(json.dumps(_make_prompt_row("loft_0001", "in-place")) + "\n", encoding="utf-8")
        _create_passing_seed(src_a, self.loft_root, "loft_0001", files={"scene.loft": SCENE_A}, with_frame=False)

        in_place_prompts = out_dir / "environments_v3.jsonl"
        unify.unify_seeds(
            prompt_paths=[prompts_file],
            out_prompts_path=in_place_prompts,
            sources=[src_a],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
        )

        # Write a valid frame directly to disk without updating seed_meta.json, then unify in-place.
        fp = out_dir / "loft_0001" / "frame_512.png"
        _write_png(fp, 512, 512)
        summary = unify.unify_seeds(
            prompt_paths=[in_place_prompts],
            out_prompts_path=in_place_prompts,
            sources=[out_dir],
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            strict=True,
        )
        self.assertEqual(summary["manifest"]["counts"]["with_frame_512"], 1)
        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        self.assertEqual(rows[0]["frames"][0]["sha256"], fanout.sha256_file(fp))


if __name__ == "__main__":
    unittest.main()
