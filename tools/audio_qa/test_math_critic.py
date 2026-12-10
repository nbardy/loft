"""Regression fixtures for the 3D audio critic. Run this file directly with unittest."""

from pathlib import Path
import tempfile
import unittest

import numpy as np
from scipy import signal, io

from math_critic import evaluate_math_signals, stereo_metrics

RATE = 48000
STROMBOLI = Path("/Users/nicholasbardy/git/loft/out/references/volcano_study/stromboli_eruption_48k.wav")


def singer(vowels):
    """Held notes with independent glottal pitch and known all-pole formants."""
    t = np.arange(round(3.2 * RATE)) / RATE
    rng = np.random.default_rng(917)
    output = np.zeros_like(t)
    for j, (formants, f0) in enumerate(zip(vowels, (196, 248, 205))):
        a, b = round(j * len(t) / 3), round((j + 1) * len(t) / 3)
        local = t[a:b] - t[a]
        phase = f0 * local + 0.06 * np.sin(2 * np.pi * 5.3 * local)
        src = np.diff(np.floor(phase), prepend=0) + 0.08 * rng.standard_normal(len(local))
        src = signal.lfilter([1], [1, -0.96 ** (10000 / RATE)], src)
        for hz, bw in zip(formants, (100, 125, 180)):
            radius = np.exp(-np.pi * bw / RATE)
            src = signal.lfilter([1 - radius], [1, -2 * radius * np.cos(2 * np.pi * hz / RATE), radius ** 2], src)
        src *= signal.windows.tukey(len(src), 0.2)
        output[a:b] = src / np.max(np.abs(src))
    return 0.55 * output


class MathCriticTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def evaluate(self, x, domain, name="sample.wav"):
        path = self.root / name
        io.wavfile.write(path, RATE, x)
        return evaluate_math_signals(path, domain)

    def test_196_hz_sine_has_no_flat_top(self):
        t = np.arange(RATE) / RATE
        sine = 0.4 * np.sin(2 * np.pi * 196 * t)
        for data in (sine.astype(np.float32), np.round(sine * 32767).astype(np.int16)):
            result = self.evaluate(data, "gorilla_roar")
            self.assertEqual(result["speaker_safety"]["flat_top_clip_pct"], 0.0)

    def test_clipping_in_only_one_channel(self):
        t = np.arange(RATE) / RATE
        sine = 0.4 * np.sin(2 * np.pi * 196 * t)
        x = np.column_stack((sine, np.clip(sine, -0.33, 0.33)))
        result = self.evaluate(np.round(x * 32767).astype(np.int16), "gorilla_roar")
        l, r = result["speaker_safety"]["flat_top_by_channel_pct"]
        self.assertEqual(l, 0.0)
        self.assertGreater(r, 0.0)
        self.assertIn("FLAT_TOP_CLIPPING", result["defects"])

    @unittest.skipUnless(STROMBOLI.is_file(), "Stromboli field recording is not installed")
    def test_stromboli_cannot_score_above_100_or_have_f0(self):
        result = evaluate_math_signals(STROMBOLI, "volcano")
        self.assertGreaterEqual(result["math_score"], 0.0)
        self.assertLessEqual(result["math_score"], 100.0)
        self.assertEqual(result["acoustics"]["f0_med_hz"], 0.0)

    def test_static_vowel_is_rejected(self):
        x = singer([(660, 1100, 2600)] * 3)
        result = self.evaluate(x.astype(np.float32), "human_singing")
        self.assertIn("MISSING_VOWEL_ARTICULATION", result["defects"])
        self.assertFalse(result["pass"])

    def test_1ms_comb_is_rejected_even_with_articulation(self):
        x = singer([(660, 1100, 2600), (330, 2150, 3050), (450, 900, 2650)])
        clean = self.evaluate(x.astype(np.float32), "human_singing")
        self.assertNotIn("VOCAL_COMB_FILTER", clean["defects"])
        self.assertEqual(clean["verdicts"]["vowel_articulation"]["status"], "pass")
        delay = RATE // 1000
        filtered = x + np.r_[np.zeros(delay), x[:-delay]]
        result = self.evaluate((0.75 * filtered).astype(np.float32), "human_singing")
        self.assertIn("VOCAL_COMB_FILTER", result["defects"])
        self.assertFalse(result["pass"])

    def test_stereo_delay_produces_a_coherent_fold_notch(self):
        x = np.random.default_rng(42).normal(0, 0.04, RATE)
        y = np.r_[np.zeros(14), x[:-14]]
        metrics = stereo_metrics(np.column_stack((x, y)), RATE)
        self.assertGreater(metrics["mono_fold_max_notch_db"], 15)
        self.assertAlmostEqual(metrics["itd_ms"], 14000 / RATE, places=3)


if __name__ == "__main__":
    unittest.main()
