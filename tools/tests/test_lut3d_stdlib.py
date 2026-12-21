"""Verify stdlib/post/lut3d.{loft,wgsl} drop-in 3D LUT, Dune 35mm, and Pigment schedules compile & stay indexed."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
POST_DIR = ROOT / "stdlib/post"
LOFT = Path(os.environ.get("LOFT_BIN", ROOT / "target/lab/loft")).resolve()

MINIMAL_SCENE_TEMPLATE = """space World
use stdlib::post::lut3d::{{{schedule_name}}}

kind Orb @World (at: p3@World, r: m > 0m = 0.6m) {{
  shape(q, n) {{
    sphere(q - at, r) with ggx([0.72, 0.42, 0.22], 0.35, 0.15)
  }}
}}

build {{
  emit Orb(at: [0.0, 0.0, 0.0]@World, r: 0.6m)
}}

schedule Main {{
  orbit(at: [0.0, 0.0, 0.0]@World, radius: 2.8m, height: 0.4m, period: 24s, fov: 42deg)
  cull_indirect(Orb)
  render_bundle(Vis64) {{ draw_indirect(Orb) }}
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [0.5, 0.75, 0.35])
  {schedule_call}
}}
"""


class Lut3dStdlibTest(unittest.TestCase):
    def test_files_exist_and_indexed(self):
        for fname in (
            "lut3d.loft",
            "lut3d_stocks.wgsl",
            "lut3d_bake.wgsl",
            "lut3d_present.wgsl",
            "dune_present.wgsl",
            "pigment_prep.wgsl",
            "pigment_present.wgsl",
        ):
            p = POST_DIR / fname
            self.assertTrue(p.is_file(), f"Missing {p}")
            self.assertGreater(p.stat().st_size, 0, f"Empty {p}")
        idx = (ROOT / "stdlib/INDEX.md").read_text(encoding="utf-8")
        self.assertIn("post/lut3d.loft", idx)
        self.assertIn("lut3d_present", idx)
        self.assertIn("dune_present", idx)
        self.assertIn("pigment_present", idx)
        card = (ROOT / "docs/spec_cards/lighting.md").read_text(encoding="utf-8")
        self.assertIn("lut3d_present", card)
        self.assertIn("dune_present", card)
        self.assertIn("pigment_present", card)

    def test_lighting_spec_card_under_1000_tokens(self):
        if not LOFT.is_file():
            self.skipTest(f"Loft binary absent at {LOFT}")
        res = subprocess.run([str(LOFT), "spec", "lighting", "--tokens"], cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        # Expect a line like `lighting: 960 tokens` or integer token count <= 1000.
        import re
        m = re.search(r"(\d+)\s+tokens", res.stdout)
        self.assertIsNotNone(m, f"Unexpected --tokens output: {res.stdout!r}")
        self.assertLessEqual(int(m.group(1)), 1000, f"lighting spec card exceeded 1000 tokens: {res.stdout!r}")

    def test_dropin_schedules_pass_loft_check(self):
        if not LOFT.is_file():
            self.skipTest(f"Loft binary absent at {LOFT}")
        cases = (
            ("lut3d_present", "lut3d_present(sky: sky_color, stock: 4, strength: 0.9)"),
            ("dune_present", "dune_present(sky: sky_color, strength: 1.0, grain: 0.2)"),
            ("pigment_present", "pigment_present(sky: sky_color, spill: 0.35, stroke: 0.45)"),
        )
        with tempfile.TemporaryDirectory(dir=ROOT / "out") as tmp:
            tmp_dir = Path(tmp)
            for name, call in cases:
                with self.subTest(schedule=name):
                    scene = tmp_dir / f"{name}.loft"
                    scene.write_text(
                        MINIMAL_SCENE_TEMPLATE.format(schedule_name=name, schedule_call=call),
                        encoding="utf-8",
                    )
                    res = subprocess.run([str(LOFT), "check", str(scene)], cwd=ROOT, capture_output=True, text=True)
                    self.assertEqual(res.returncode, 0, f"{name} failed loft check:\n{res.stdout}\n{res.stderr}")


if __name__ == "__main__":
    unittest.main()
