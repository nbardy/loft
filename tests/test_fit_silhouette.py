"""Regression for test-view leakage, incomplete overrides and bound saturation."""
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/loft-verify"))
from fit_silhouette import climb, fit


class FitTest(unittest.TestCase):
    def test_saturation(self):
        self.assertEqual(climb({"x": 0}, {"x": [0, 0, 1]}, 2, lambda v: 2-v["x"]), {"x": 1})

    def test_held_out_disagrees(self):
        def render(t, live, channel, path):
            self.assertEqual(set(live), {"width", "height"})
            image = Image.new("L", (64, 64), 255)
            ImageDraw.Draw(image).rectangle((10, 10, 30 + live["width"], 30 + live["height"]), fill=0)
            image.save(path)

        spec = dict(size=[64, 64], params={"width": [-8, 0, 8]}, sculpt={"height": [-8, 0, 8]},
                    views=[dict(t=0, mask="train.png", landmarks=[[34, 26]]),
                           dict(t=3, mask="test.png", holdout=True, outside=[[33, 20]])])
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            render(0, dict(width=4, height=-4), "silhouette", folder / "train.png")
            render(3, dict(width=0, height=0), "silhouette", folder / "test.png")
            result = fit(spec, folder, folder, 2, render, folder / "scratch.png")
            final = result["stages"]["sculpt"]
            self.assertEqual(final["set"], dict(width=4, height=-4))
            self.assertEqual(final["per_view"], [0, None])
            self.assertFalse(final["holdout_constraints_ok"])


if __name__ == "__main__":
    unittest.main()
