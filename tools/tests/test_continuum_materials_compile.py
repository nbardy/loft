"""Verify the 10 new Continuum Material families exist, are indexed, use Loft v1.0 syntax, and check cleanly."""
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
MATERIALS_DIR = ROOT / "stdlib/materials"
INDEX_PATH = ROOT / "stdlib/INDEX.md"
SCENES_DIR = ROOT / "out/continuum_scenes"
LOFT = Path(os.environ.get("LOFT_BIN", ROOT / "target/lab/loft")).resolve()

MATERIALS = (
    "bronze",
    "ceramic",
    "chitin",
    "damascus",
    "driftwood",
    "ice",
    "leather",
    "slate",
    "terracotta",
    "travertine",
)


class ContinuumMaterialsCompileTest(unittest.TestCase):
    def test_material_triplets_exist(self):
        for name in MATERIALS:
            for suffix in (".loft", ".wgsl", "_deposit.wgsl"):
                path = MATERIALS_DIR / f"continuum_{name}{suffix}"
                with self.subTest(material=name, file=path.name):
                    self.assertTrue(path.is_file(), f"Missing {path.relative_to(ROOT)}")
                    self.assertGreater(path.stat().st_size, 0, f"Empty {path.relative_to(ROOT)}")

    def test_indexed_in_stdlib_index(self):
        index_text = INDEX_PATH.read_text(encoding="utf-8")
        for name in MATERIALS:
            entry = f"materials/continuum_{name}.loft"
            with self.subTest(material=name, entry=entry):
                self.assertIn(entry, index_text, f"{entry} not listed in stdlib/INDEX.md")

    def test_loft_modules_use_hash_comments(self):
        for name in MATERIALS:
            path = MATERIALS_DIR / f"continuum_{name}.loft"
            lines = path.read_text(encoding="utf-8").splitlines()
            with self.subTest(material=name, file=path.name):
                offenders = [
                    (lineno, line)
                    for lineno, line in enumerate(lines, start=1)
                    if "//" in line
                ]
                self.assertEqual(offenders, [], f"Found '//' in {path.name}: {offenders}")

    def test_showcase_scenes_check_cleanly(self):
        scenes = sorted(SCENES_DIR.glob("cm_*/scene.loft"))
        if not scenes:
            self.skipTest("No out/continuum_scenes/cm_*/scene.loft showcase scenes present")
        if not LOFT.is_file():
            self.skipTest(f"Loft binary not found at {LOFT}")
        for scene in scenes:
            with self.subTest(scene=str(scene.relative_to(ROOT))):
                result = subprocess.run(
                    [str(LOFT), "check", str(scene)],
                    cwd=ROOT,
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(
                    result.returncode,
                    0,
                    f"loft check failed for {scene.relative_to(ROOT)}:\n{result.stdout}{result.stderr}",
                )


if __name__ == "__main__":
    unittest.main()
