#!/usr/bin/env python3
"""Unit tests for tools/wgsl_lint.py soft-deprecation and --forbid-holes rules."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LINT_SCRIPT = Path(__file__).resolve().with_name("wgsl_lint.py")


def run_lint(*args: str) -> tuple[int, dict, str]:
    proc = subprocess.run(
        [sys.executable, str(LINT_SCRIPT), "--json", *args],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode, json.loads(proc.stdout), proc.stderr


class TestWgslLintLegacyDeprecations(unittest.TestCase):
    def test_template_hole_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wgsl = Path(tmp) / "legacy.wgsl"
            wgsl.write_text(
                "const GAIN: f32 = {{GAIN}};\n"
                "@compute @workgroup_size(1) fn main() {}\n",
                encoding="utf-8",
            )
            rc, rep, _ = run_lint(str(wgsl))
            self.assertEqual(rc, 0)
            self.assertEqual(rep["error_count"], 0)
            self.assertEqual(rep["template_files"], 1)
            self.assertEqual(rep["legacy_hole_files"], 1)
            self.assertFalse(any(w["code"].startswith("W514_") for w in rep["warnings"]))

            rc, rep, _ = run_lint("--warn-legacy", str(wgsl))
            self.assertEqual(rc, 0)
            self.assertEqual(rep["error_count"], 0)
            codes = [w["code"] for w in rep["warnings"]]
            self.assertIn("W514_LEGACY_TEMPLATE_HOLE", codes)

            rc, rep, _ = run_lint("--forbid-holes", str(wgsl))
            self.assertEqual(rc, 1)
            codes = [e["code"] for e in rep["errors"]]
            self.assertIn("E510_TEMPLATE_HOLE", codes)

    def test_commented_holes_do_not_trigger(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wgsl = Path(tmp) / "clean.wgsl"
            wgsl.write_text(
                "// {{LINE_HOLE}} /*\n"
                "/* {{BLOCK_HOLE}} // nested */\n"
                "/*\n"
                "  {{MULTI_LINE_HOLE}}\n"
                "*/\n"
                "@compute @workgroup_size(1) fn main() {}\n",
                encoding="utf-8",
            )
            for flags in ((), ("--warn-legacy",), ("--forbid-holes",)):
                rc, rep, _ = run_lint(*flags, str(wgsl))
                self.assertEqual(rc, 0, msg=f"flags={flags} rep={rep}")
                self.assertEqual(rep["template_files"], 0)
                self.assertEqual(rep["error_count"], 0)
                self.assertFalse(any(w["code"].startswith("W514_") for w in rep["warnings"]))

    def test_wgsl_unused_stub_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wgsl = Path(tmp) / "stubs.wgsl"
            wgsl.write_text(
                "@group(1) @binding(0) var<storage, read> UnusedInput: array<f32>;\n"
                "@group(2) @binding(0) var<storage, read_write> UnusedOutput: array<f32>;\n"
                "@group(3) @binding(0) var UnusedTex: texture_2d<f32>;\n"
                "@compute @workgroup_size(1) fn main() {}\n",
                encoding="utf-8",
            )
            rc, rep, _ = run_lint(str(wgsl))
            self.assertEqual(rc, 0)
            self.assertEqual(rep["legacy_unused_stub_files"], 1)
            self.assertEqual(rep["error_count"], 0)
            self.assertFalse(any(w["code"].startswith("W515_") for w in rep["warnings"]))

            rc, rep, _ = run_lint("--warn-legacy", str(wgsl))
            self.assertEqual(rc, 0)
            w515 = [w for w in rep["warnings"] if w["code"] == "W515_LEGACY_UNUSED_STUB"]
            self.assertEqual(len(w515), 1)
            self.assertEqual(w515[0]["stubs"], ["UnusedInput", "UnusedOutput", "UnusedTex"])

            rc, rep, _ = run_lint("--forbid-holes", str(wgsl))
            self.assertEqual(rc, 1)
            e515 = [e for e in rep["errors"] if e["code"] == "E515_LEGACY_UNUSED_STUB"]
            self.assertEqual(len(e515), 1)
            self.assertEqual(e515[0]["stubs"], ["UnusedInput", "UnusedOutput", "UnusedTex"])

    def test_loft_unused_str_and_table_stubs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            loft = Path(tmp) / "legacy.loft"
            loft.write_text(
                "schedule Main {\n"
                "  table(UnusedBuf, row: SmokeRow, capacity: 16)\n"
                '  pass p reads [] writes [] { dispatch(fx::run, 1, foo: "UnusedFoo", c: "SsrcUnusedColor") }\n'
                "}\n",
                encoding="utf-8",
            )
            rc, rep, _ = run_lint(str(loft))
            self.assertEqual(rc, 0)
            self.assertEqual(rep["legacy_unused_stub_files"], 1)
            self.assertEqual(rep["error_count"], 0)

            rc, rep, _ = run_lint("--warn-legacy", str(loft))
            self.assertEqual(rc, 0)
            w515 = [w for w in rep["warnings"] if w["code"] == "W515_LEGACY_UNUSED_STUB"]
            self.assertEqual(len(w515), 1)
            self.assertEqual(w515[0]["stubs"], ["SsrcUnusedColor", "UnusedBuf", "UnusedFoo"])

            rc, rep, _ = run_lint("--forbid-holes", str(loft))
            self.assertEqual(rc, 1)
            e515 = [e for e in rep["errors"] if e["code"] == "E515_LEGACY_UNUSED_STUB"]
            self.assertEqual(len(e515), 1)
            self.assertEqual(e515[0]["stubs"], ["SsrcUnusedColor", "UnusedBuf", "UnusedFoo"])

    def test_comments_and_dead_unused_buf_do_not_false_positive(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            loft = Path(tmp) / "clean.loft"
            loft.write_text(
                '# 0 Unused* stubs, table(UnusedComment), "UnusedCommentStr"\n'
                "schedule Main {}\n",
                encoding="utf-8",
            )
            wgsl = Path(tmp) / "dce.wgsl"
            wgsl.write_text(
                "// UnusedComment var<storage, read> UnusedNope: array<f32>;\n"
                "/* var<storage, read> UnusedBlockNope: array<f32>; */\n"
                "@group(1) @binding(0) var<storage, read> DeadUnusedBuf: array<f32>;\n"
                "@compute @workgroup_size(1) fn main() {}\n",
                encoding="utf-8",
            )
            for flags in ((), ("--warn-legacy",), ("--forbid-holes",)):
                rc, rep, _ = run_lint(*flags, str(loft), str(wgsl))
                self.assertEqual(rc, 0, msg=f"flags={flags} rep={rep}")
                self.assertEqual(rep["legacy_unused_stub_files"], 0)
                self.assertEqual(rep["error_count"], 0)
                self.assertFalse(any(w["code"].startswith("W515_") for w in rep["warnings"]))

    def test_single_wgsl_does_not_lint_unrelated_sibling_loft(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            sibling = Path(tmp) / "unrelated_legacy.loft"
            sibling.write_text('pass p { dispatch(fx::run, 1, foo: "UnusedSibling") }\n', encoding="utf-8")
            wgsl = Path(tmp) / "clean.wgsl"
            wgsl.write_text("@compute @workgroup_size(1) fn main() {}\n", encoding="utf-8")

            rc, rep, _ = run_lint("--forbid-holes", str(wgsl))
            self.assertEqual(rc, 0)
            self.assertEqual(rep["legacy_unused_stub_files"], 0)
            self.assertEqual(rep["error_count"], 0)

            rc, rep, _ = run_lint("--forbid-holes", tmp)
            self.assertEqual(rc, 1)
            self.assertEqual(rep["legacy_unused_stub_files"], 1)
            self.assertIn("E515_LEGACY_UNUSED_STUB", [e["code"] for e in rep["errors"]])

    def test_human_output_warn_legacy_prints_to_stderr_and_exits_zero(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wgsl = Path(tmp) / "legacy.wgsl"
            wgsl.write_text(
                "const GAIN: f32 = {{GAIN}};\n"
                "@group(1) @binding(0) var<storage, read> UnusedIn: array<f32>;\n"
                "@compute @workgroup_size(1) fn main() {}\n",
                encoding="utf-8",
            )
            default_proc = subprocess.run(
                [sys.executable, str(LINT_SCRIPT), str(wgsl)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(default_proc.returncode, 0)
            self.assertIn("PASS", default_proc.stdout)
            self.assertEqual(default_proc.stderr, "")

            warn_proc = subprocess.run(
                [sys.executable, str(LINT_SCRIPT), "--warn-legacy", str(wgsl)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(warn_proc.returncode, 0)
            self.assertIn("PASS", warn_proc.stdout)
            self.assertIn("WARN [W514_LEGACY_TEMPLATE_HOLE]", warn_proc.stderr)
            self.assertIn("WARN [W515_LEGACY_UNUSED_STUB]", warn_proc.stderr)


if __name__ == "__main__":
    unittest.main()
