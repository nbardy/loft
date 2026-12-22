"""Regression checks for measurement errors that change a gate or a comparison."""
import json
import unittest

import numpy as np

from audit_audio import audit_audio, audit_sections, flat_top_runs, true_peak_bs1770
from characterize import BANDS, characterize, compare_to_reference
from spectral_metrics import Audio

SR = 48000
T = np.arange(SR)/SR


def tone(hz):
    return np.sin(2*np.pi*hz*T)


def mono(x):
    return Audio(SR, x[:, None])


class AuditTests(unittest.TestCase):
    def test_anti_phase_does_not_hide_infrasound(self):
        x = .3*tone(18) + .3*tone(480)
        r = audit_audio(Audio(SR, np.column_stack([x, -x])), "test", characterize=True)
        self.assertAlmostEqual(r["bands_pct"][BANDS[0]], 50)
        self.assertTrue(any("infrasound" in item for item in r["failures"]))
        self.assertGreater(r["stereo"]["mono_fold_notch_db"], 100)
        self.assertAlmostEqual(r["stereo"]["sub"]["correlation"], -1)

    def test_stereo_split_and_ild_sign(self):
        l, r = tone(80)+tone(800)+tone(3200), .5*tone(80)-tone(800)+tone(3200)
        c = characterize(Audio(SR, np.column_stack([l, r])))
        self.assertAlmostEqual(c["stereo"]["sub"]["ild_db"], 20*np.log10(2))
        self.assertAlmostEqual(c["stereo"]["mid"]["correlation"], -1)
        self.assertAlmostEqual(c["stereo"]["high"]["correlation"], 1)
        self.assertAlmostEqual(c["stereo"]["high"]["mono_notch_db"], 0)

    def test_undefined_measurements_and_nonfinite_input(self):
        for n in (1, 4096):
            row = audit_audio(mono(np.zeros(n)), "silence", characterize=True)
            json.dumps(row, allow_nan=False)
            self.assertFalse(row["pass"])
            self.assertIsNone(row["characterization"]["f0_hz"])
            self.assertIsNone(row["characterization"]["t60_s"])
        bad = audit_audio(mono(np.array([np.inf, np.nan])), "bad", characterize=True)
        self.assertEqual((bad["inf_count"], bad["nan_count"]), (1, 1))
        self.assertFalse(bad["pass"])
        with self.assertRaises(ValueError):
            compare_to_reference(mono(tone(440)), mono(np.zeros(1000)))

    def test_reconstruction_tail_and_polarity(self):
        x = np.array([1., 1.])[:, None]
        self.assertAlmostEqual(true_peak_bs1770(x), (6388+3810)/8192)
        self.assertEqual(flat_top_runs(np.array([1, 1, -1, -1, -1, -1, 1, 1, 1])[:, None]), 2)

    def test_jump_is_signed_warning_and_does_not_bridge_silence(self):
        x = tone(500)*.1
        rows = audit_sections(mono(np.concatenate([x, .25*x, x, x*0, x])), "levels",
                              [(i, i+1) for i in range(5)])
        self.assertAlmostEqual(rows[1]["lufs_delta_lu"], -12, delta=.2)
        self.assertAlmostEqual(rows[2]["lufs_delta_lu"], 12, delta=.2)
        self.assertEqual([any("section loudness" in w for w in r["warnings"]) for r in rows], [False, True, True, False, False])
        with self.assertRaises(ValueError):
            audit_sections(mono(x), "bad", [(-1, .5)])

    def test_pitch_drift_attack_and_modulation(self):
        ramp = np.minimum(1, T/.1)
        c = characterize(mono(ramp*tone(1000)))
        self.assertAlmostEqual(c["attack_ms"], 80, delta=1)
        self.assertIsNone(c["fit_r2"])
        first = characterize(mono(np.r_[.4*ramp*tone(1000), np.zeros(100), tone(1000)]))
        self.assertLess(first["attack_ms"], 1)
        c = characterize(mono((1+.4*tone(10)+.2*tone(60))*tone(500)))
        self.assertGreater(c["roughness_20_120hz"], 0)
        self.assertNotIn("modulation", c)
        self.assertAlmostEqual(c["centroid_drift_hz_s"], 0, delta=1)
        self.assertAlmostEqual(c["f0_hz"], 500, delta=1)
        self.assertGreater(c["rolloff95_hz"], 0)

    def test_noise_does_not_produce_pitch(self):
        c = characterize(mono(np.random.default_rng(3).normal(size=SR)))
        self.assertIsNone(c["f0_hz"])
        self.assertIsNone(c["jitter_local_pct"])
        self.assertGreater(c["flatness"], .95)

    def test_sparse_pulses_do_not_normalize_fft_roundoff_into_pitch(self):
        x = np.zeros_like(T)
        for i in [4710, 13010, 17890, 24513, 37218, 45383]:
            x[i:i+2] = [1., -1.]
        self.assertIsNone(characterize(mono(x))["f0_hz"])

    def test_gain_delay_and_band_delta_direction(self):
        x = (1+.5*tone(5))*(tone(100)+tone(2000))
        result = compare_to_reference(mono(np.r_[np.zeros(SR//5), x*.125]), mono(x), "codec")
        self.assertAlmostEqual(result["log_stft_distance_db"], 0)
        self.assertAlmostEqual(result["envelope_correlation"], 1)
        self.assertFalse(result["summary"])
        delta = compare_to_reference(mono(tone(100)+.5*tone(2000)), mono(tone(100)+tone(2000)), "codec")
        self.assertAlmostEqual(delta["band_delta_db"][BANDS[5]], 10*np.log10(.2/.5))
        self.assertIn("short", delta["summary"][0])


    def test_all_analytical_targets(self):
        from validate_audit_corpus import calibration
        cases = calibration()["cases"]
        self.assertEqual(len(cases), 17)
        for name, case in cases.items():
            with self.subTest(name=name):
                self.assertEqual({k: case["checks"][k] for k in case["misses"]}, {})

    def test_batch_counts_distinct_stems_not_sections(self):
        from characterize import shared_modes
        rows = [dict(label=str(i), tones=[dict(hz=690+i, persistence=.8, drift_pct=.3, q_est=None)])
                for i in range(3)]
        self.assertEqual(len(shared_modes(rows)), 1)
        self.assertFalse(shared_modes(rows[:2]+[rows[1], dict(rows[2], section_s=[0, 1])]))

    def test_subnormal_is_representable_in_export(self):
        x = np.zeros(4800)
        x[0] = 1e-70
        self.assertEqual(audit_audio(mono(x), "underflow")["subnormal_samples"], 0)
        x[1] = np.float32(1e-40)
        self.assertIn("subnormals=1", audit_audio(mono(x), "tiny")["failures"])

    def test_profile_never_changes_safety(self):
        rows = [audit_audio(mono(.3*tone(440)), "note", profile=p)
                for p in ("general", "blast", "voice", "engine", "ambient")]
        self.assertTrue(all(r["pass"] and r["warnings"] for r in rows))

    def test_auto_loudness(self):
        r = audit_audio(mono(np.tile(.1*tone(500), 6)*np.repeat([.25, 1], SR*3)), "step")
        self.assertAlmostEqual(r["max_st_jump_lu"], 12, delta=.2)
        self.assertTrue(any("3 s loudness" in s for s in r["warnings"]))


if __name__ == "__main__":
    unittest.main()
