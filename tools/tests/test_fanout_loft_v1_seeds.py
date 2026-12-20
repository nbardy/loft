#!/usr/bin/env python3
"""Unit tests for `tools/fanout_loft_v1_seeds.py`."""
from __future__ import annotations

import json
import os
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


VALID_PALETTE_LOFT = """# Shared palette helper module
pub fn orb_albedo() -> rgb = [0.72, 0.24, 0.14]
"""

VALID_SCENE_LOFT = """# Minimal valid multi-file Loft v1.0 seed
use stdlib::sdf::solid::{sphere}
use stdlib::materials::bsdf::{ggx}
use stdlib::integrators::direct::{sun_sky}
use stdlib::sky::environment::{sky_color}
use self::palette::{orb_albedo}

kind Orb @World (r: m > 0m = 0.65m) {
  trace(p) = sphere(p - [0, 0.7, 0]@World, r)
  material(p, n) = ggx(orb_albedo(), 0.35, 0.1)
}

build {
  emit Orb()
}

schedule Main {
  orbit(at: [0, 0.7, 0]@World, radius: 3.0m, height: 0.6m, period: 24s, fov: 42deg)
  cull_indirect(Orb)
  render_bundle(Vis64) { draw_indirect(Orb) }
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.5, 0.8, 0.4])
  tonemap_aces(ColorHdr, sky: sky_color)
}
"""

BROKEN_SCENE_LOFT = """// C-style comment is illegal in Loft v1.0
kind Broken @World () {
  trace(p) = undefined_primitive(p)
}
"""


def _write_minimal_png(path: Path, width: int, height: int) -> None:
    """Write a valid minimal RGB PNG with exact (width, height) IHDR."""
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = b"".join(b"\x00" + b"\x00\x00\x00" * width for _ in range(height))
    idat = zlib.compress(raw, level=1)
    png_bytes = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.write_bytes(png_bytes)


def _sample_prompt_rows() -> list[dict]:
    return [
        {
            "id": "loft_0001",  # canonical eval
            "prompt": "an epic boss crab waving its big claw",
            "open": ["palette", "lighting"],
            "claims": [{"id": "c_subject", "text": "A crab is visible.", "must": True, "weight": 1.0}],
            "art_direction": "photo realistic 3D engine style",
            "motion_required": True,
        },
        {
            "id": "loft_0002",  # canonical train
            "prompt": "a ceramic teapot on a wooden plinth",
            "open": ["style", "palette"],
            "claims": [{"id": "c_subject", "text": "A teapot is visible.", "must": True, "weight": 1.0}],
            "art_direction": None,
            "motion_required": False,
        },
        {
            "id": "custom_0003",
            "prompt": "a spinning brass gyroscope",
            "open": ["lighting"],
            "claims": [{"id": "c_gyro", "text": "A gyroscope spins.", "must": True, "weight": 1.0}],
            "art_direction": "studio macro",
            "motion_required": True,
            "split": "RESERVED",
        },
    ]


class TestFanoutLoftV1Seeds(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.loft_root = fanout.discover_loft_root()
        cls.loft_bin = fanout.discover_loft_binary(cls.loft_root)

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="loft_fanout_test_")
        self.tmp_dir = Path(self._tmp.name)
        self.prompts_path = self.tmp_dir / "environments.jsonl"
        self.prompts_path.write_text(
            "".join(json.dumps(r) + "\n" for r in _sample_prompt_rows()),
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_prompt_loading_and_split_handling(self) -> None:
        prompts = fanout.load_prompts(self.prompts_path)
        self.assertEqual([p.id for p in prompts], ["loft_0001", "loft_0002", "custom_0003"])
        self.assertEqual([p.split for p in prompts], ["eval", "train", "eval"])
        self.assertTrue(prompts[0].motion_required)
        self.assertIsNone(prompts[1].art_direction)

        # Canonical eval splits can be disabled
        all_train = fanout.load_prompts(self.prompts_path, use_canonical_eval_splits=False)
        self.assertEqual([p.split for p in all_train], ["train", "train", "eval"])

        # Slicing & ID filtering
        sliced = fanout.select_prompts(prompts, offset=1, limit=1)
        self.assertEqual([p.id for p in sliced], ["loft_0002"])
        by_id = fanout.select_prompts(prompts, only_ids=["custom_0003", "loft_0001"])
        self.assertEqual([p.id for p in by_id], ["custom_0003", "loft_0001"])

        # Duplicate ID rejected
        dup_path = self.tmp_dir / "dup.jsonl"
        row = _sample_prompt_rows()[0]
        dup_path.write_text(json.dumps(row) + "\n" + json.dumps(row) + "\n", encoding="utf-8")
        with self.assertRaises(ValueError):
            fanout.load_prompts(dup_path)

    def test_folder_staging_safety_and_manifest_export(self) -> None:
        out_dir = self.tmp_dir / "seeds_out"
        seed_dir = fanout.stage_seed_folder(out_dir, "loft_0002", self.loft_root)
        stdlib_link = seed_dir / "stdlib"
        self.assertTrue(stdlib_link.is_symlink())
        self.assertEqual(stdlib_link.resolve(), (self.loft_root / "stdlib").resolve())

        # Valid multi-file folder (.loft + .wgsl)
        (seed_dir / "scene.loft").write_text(VALID_SCENE_LOFT, encoding="utf-8")
        (seed_dir / "palette.loft").write_text(VALID_PALETTE_LOFT, encoding="utf-8")
        (seed_dir / "fx.wgsl").write_text("// custom helper wgsl\n", encoding="utf-8")
        files, errors = fanout.collect_seed_files(seed_dir, self.loft_root)
        self.assertEqual(errors, [])
        self.assertEqual(sorted(files.keys()), ["fx.wgsl", "palette.loft", "scene.loft"])

        # Reject path traversal symlink
        outside = self.tmp_dir / "secret.loft"
        outside.write_text("# secret\n", encoding="utf-8")
        (seed_dir / "leak.loft").symlink_to(outside)
        _, leak_errors = fanout.collect_seed_files(seed_dir, self.loft_root)
        self.assertTrue(any("escapes seed folder" in e for e in leak_errors))
        (seed_dir / "leak.loft").unlink()

        # Reject reserved `candidate.loft`
        (seed_dir / "candidate.loft").write_text("# forbidden\n", encoding="utf-8")
        _, res_errors = fanout.collect_seed_files(seed_dir, self.loft_root)
        self.assertTrue(any("reserved" in e for e in res_errors))
        (seed_dir / "candidate.loft").unlink()

        # Reject tampered stdlib (replaced with real dir)
        stdlib_link.unlink()
        stdlib_link.mkdir()
        _, std_errors = fanout.collect_seed_files(seed_dir, self.loft_root)
        self.assertTrue(any("stdlib symlink" in e for e in std_errors))
        stdlib_link.rmdir()
        stdlib_link.symlink_to(self.loft_root / "stdlib", target_is_directory=True)

        # PNG dimension check helper (512x512)
        png = seed_dir / "frame_512.png"
        _write_minimal_png(png, 512, 512)
        self.assertEqual(fanout.read_png_dimensions(png), (512, 512))

    def test_agent_cli_command_and_prompt_construction(self) -> None:
        prompts = fanout.load_prompts(self.prompts_path)
        spec = prompts[0]
        prompt = fanout.build_agent_prompt(
            spec,
            loft_bin=self.loft_bin,
            loft_context="# mock live loft context",
            max_lipschitz=4.0,
            allow_render=False,
        )
        self.assertIn(spec.id, prompt)
        self.assertIn(spec.prompt, prompt)
        self.assertIn("c_subject", prompt)
        self.assertIn("NEVER modify, delete, or overwrite anything inside `stdlib/`", prompt)
        self.assertIn("Read the Live Docs First (Strongly Encouraged)", prompt)
        self.assertIn("sdf-character-craft", prompt)
        self.assertIn("continuum-pbr-craft", prompt)
        self.assertIn("# mock live loft context", prompt)

        argv = fanout.build_agent_cli_command(
            Path("/opt/bin/agent-cli"),
            harness="opencode",
            model="google-ai-plan/gemini-4-neon",
            cwd=Path("/tmp/seeds/loft_0001"),
            prompt=prompt,
            bypass_permissions=True,
        )
        self.assertEqual(argv[:9], [
            "/opt/bin/agent-cli",
            "run",
            "--harness",
            "opencode",
            "--model",
            "google-ai-plan/gemini-4-neon",
            "--cwd",
            "/tmp/seeds/loft_0001",
            "--bypass-permissions",
        ])
        self.assertEqual(argv[9], "--prompt")
        self.assertEqual(argv[10], prompt)

        agy_argv = fanout.build_agent_cli_command(
            Path("/opt/bin/agy"),
            harness="agy",
            model="Gemini Neon (High)",
            cwd=Path("/tmp/seeds/loft_0001"),
            prompt=prompt,
            bypass_permissions=True,
        )
        self.assertEqual(agy_argv[:7], [
            "/opt/bin/agy",
            "--disable-slash-commands",
            "--add-dir",
            "/tmp/seeds/loft_0001",
            "--model",
            "Gemini Neon (High)",
            "--dangerously-skip-permissions",
        ])
        self.assertEqual(agy_argv[7], f"--print={prompt}")

    def test_real_loft_check_gate_valid_broken_and_lipschitz(self) -> None:
        out_dir = self.tmp_dir / "check_gate"

        # 1. Valid multi-file seed folder passes real `loft check`
        valid_dir = fanout.stage_seed_folder(out_dir, "valid_seed", self.loft_root)
        (valid_dir / "palette.loft").write_text(VALID_PALETTE_LOFT, encoding="utf-8")
        (valid_dir / "scene.loft").write_text(VALID_SCENE_LOFT, encoding="utf-8")
        ok = fanout.run_loft_check(self.loft_bin, valid_dir, max_lipschitz=4.0)
        self.assertTrue(ok.passed, msg=f"Expected valid multi-file seed to pass: {ok}")
        self.assertEqual(ok.returncode, 0)
        self.assertIsNotNone(ok.derived_L)
        self.assertLessEqual(ok.derived_L, 4.0)
        self.assertGreater(ok.check_ms, 0.0)

        # 2. Broken seed fails real `loft check`
        broken_dir = fanout.stage_seed_folder(out_dir, "broken_seed", self.loft_root)
        (broken_dir / "scene.loft").write_text(BROKEN_SCENE_LOFT, encoding="utf-8")
        bad = fanout.run_loft_check(self.loft_bin, broken_dir, max_lipschitz=4.0)
        self.assertFalse(bad.passed)
        self.assertNotEqual(bad.returncode, 0)
        self.assertIsNotNone(bad.gate_error)

        # 3. Derived L parser catches unbounded / high L
        sample_out = "kind Warp  Field  rows 1  shapes 1  derived L 1.0000..9.2500  bound evals 100  derive 0.05 s\n"
        kinds, max_l, derive_s, _, _ = fanout.parse_loft_check_output(sample_out, "")
        self.assertEqual(len(kinds), 1)
        self.assertAlmostEqual(max_l, 9.25)
        self.assertAlmostEqual(derive_s, 0.05)

        # Tight max_lipschitz rejects valid_seed (derived L == 1.0 > 0.5)
        tight = fanout.run_loft_check(self.loft_bin, valid_dir, max_lipschitz=0.5)
        self.assertFalse(tight.passed)
        self.assertIn("exceeds max_lipschitz", tight.gate_error or "")

    def test_end_to_end_mocked_agent_export_and_resumability(self) -> None:
        out_dir = self.tmp_dir / "e2e_seeds"
        calls: list[tuple[list[str], Path]] = []

        def mock_runner(argv: list[str], cwd: Path, timeout_s: int) -> fanout.AgentRunResult:
            calls.append((list(argv), cwd))
            (cwd / "palette.loft").write_text(VALID_PALETTE_LOFT, encoding="utf-8")
            (cwd / "scene.loft").write_text(VALID_SCENE_LOFT, encoding="utf-8")
            return fanout.AgentRunResult(
                argv=tuple(argv),
                returncode=0,
                stdout="Created scene.loft and palette.loft; loft check passed.",
                stderr="",
                elapsed_s=0.42,
            )

        # Dry run makes zero agent calls
        dry = fanout.run_fanout(
            prompts_path=self.prompts_path,
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            agent_cli=Path("/opt/bin/agent-cli"),
            limit=2,
            execute=False,
            agent_runner=mock_runner,
        )
        self.assertTrue(dry["dry_run"])
        self.assertEqual(dry["selected_count"], 2)
        self.assertEqual(len(calls), 0)

        # First execute run generates & verifies 2 seeds
        first = fanout.run_fanout(
            prompts_path=self.prompts_path,
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            agent_cli=Path("/opt/bin/agent-cli"),
            jobs=2,
            limit=2,
            execute=True,
            agent_runner=mock_runner,
        )
        self.assertFalse(first["dry_run"])
        self.assertEqual(first["run_counts"]["passed"], 2)
        self.assertEqual(first["run_counts"]["failed"], 0)
        self.assertEqual(len(calls), 2)

        # Verify unified `loft-seeds-v1` export
        manifest = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["schema"], "loft-seeds-v1")
        self.assertEqual(manifest["seeds"], 2)
        rows = [json.loads(line) for line in (out_dir / "seeds.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
        self.assertEqual(len(rows), 2)
        by_env = {r["environment"]: r for r in rows}
        self.assertEqual(by_env["loft_0001"]["split"], "eval")
        self.assertEqual(by_env["loft_0002"]["split"], "train")
        self.assertEqual(by_env["loft_0001"]["entry"], "scene.loft")
        self.assertEqual(by_env["loft_0001"]["files"], ["palette.loft", "scene.loft"])
        self.assertIn("palette.loft", by_env["loft_0001"]["siblings"])
        self.assertEqual(by_env["loft_0001"]["code"], VALID_SCENE_LOFT)
        self.assertIsNotNone(by_env["loft_0001"]["derived_L"])
        self.assertIsNotNone(by_env["loft_0001"]["check_ms"])
        self.assertTrue((out_dir / "loft_0001" / "agent_transcript.log").is_file())
        self.assertTrue((out_dir / "loft_0001" / "seed_meta.json").is_file())

        # Second execute run skips both already-verified passing seeds (zero new agent calls)
        second = fanout.run_fanout(
            prompts_path=self.prompts_path,
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            agent_cli=Path("/opt/bin/agent-cli"),
            jobs=2,
            limit=2,
            execute=True,
            agent_runner=mock_runner,
        )
        self.assertEqual(second["run_counts"]["skipped_existing"], 2)
        self.assertEqual(second["run_counts"]["passed"], 0)
        self.assertEqual(len(calls), 2)

        # Mutating scene.loft invalidates cache for that seed only
        (out_dir / "loft_0002" / "scene.loft").write_text(VALID_SCENE_LOFT + "\n# edited\n", encoding="utf-8")
        third = fanout.run_fanout(
            prompts_path=self.prompts_path,
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            agent_cli=Path("/opt/bin/agent-cli"),
            jobs=2,
            limit=2,
            execute=True,
            agent_runner=mock_runner,
        )
        self.assertEqual(third["run_counts"]["skipped_existing"], 1)
        self.assertEqual(third["run_counts"]["passed"], 1)
        self.assertEqual(len(calls), 3)

        # `--force` re-runs both
        fourth = fanout.run_fanout(
            prompts_path=self.prompts_path,
            out_dir=out_dir,
            loft_root=self.loft_root,
            loft_bin=self.loft_bin,
            agent_cli=Path("/opt/bin/agent-cli"),
            jobs=2,
            limit=2,
            force=True,
            execute=True,
            agent_runner=mock_runner,
        )
        self.assertEqual(fourth["run_counts"]["passed"], 2)
        self.assertEqual(len(calls), 5)


if __name__ == "__main__":
    unittest.main()
