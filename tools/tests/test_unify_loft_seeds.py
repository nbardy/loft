#!/usr/bin/env python3
"""Unit tests for `tools/unify_loft_seeds.py`."""
from __future__ import annotations

import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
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


if __name__ == "__main__":
    unittest.main()
