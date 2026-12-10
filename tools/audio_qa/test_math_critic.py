"""Regression fixtures for the 3D audio critic. Run this file directly with unittest."""

import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest

_QA_DIR = str(Path(__file__).resolve().parent)
if _QA_DIR not in sys.path:
    sys.path.insert(0, _QA_DIR)

import numpy as np
from scipy import signal, io

from math_critic import (
    evaluate_math_signals,
    stereo_metrics,
    _parse_cli_args,
    _normalize_camera_track,
    _normalize_events,
)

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

    def _write_json(self, name, payload):
        p = self.root / name
        p.write_text(json.dumps(payload), encoding="utf-8")
        return p

    def test_spatial_fdtd_real_sdf_gate(self):
        t = np.arange(RATE) / RATE
        x = (0.3 * np.sin(2 * np.pi * 120 * t)).astype(np.float32)
        wav_p = self.root / "fdtd.wav"
        io.wavfile.write(wav_p, RATE, np.column_stack((x, x)))

        good_ev = self._write_json("fdtd_good.json", {
            "fdtd": {
                "dims": [100, 72, 108],
                "dx_m": 0.11,
                "fs_hz": 6000,
                "c_mps": 343.0,
                "connected_air": True,
                "bilbao_de_max": 0.0,
            }
        })
        res = evaluate_math_signals(wav_p, "gorilla_roar", events_path=good_ev)
        self.assertEqual(res["verdicts"]["fdtd_real_sdf"]["status"], "pass")

        bad_ev = self._write_json("fdtd_bad.json", {
            "fdtd": {
                "dims": [128, 128, 128],  # > 1M cells
                "dx_m": 0.05,
                "fs_hz": 6000,            # CFL > 0.577
                "c_mps": 343.0,
                "connected_air": False,
                "bilbao_de_max": 0.05,
            }
        })
        bad_res = evaluate_math_signals(wav_p, "gorilla_roar", events_path=bad_ev)
        self.assertEqual(bad_res["verdicts"]["fdtd_real_sdf"]["status"], "fail")
        self.assertIn("FDTD_REAL_SDF_VIOLATION", bad_res["defects"])

    def test_spatial_propagation_lock_and_binaural_direction(self):
        # 2.0 s stereo clip with a right-side impact at 68.6 m (delay = 0.200 s):
        # t_event = 0.400 s -> t_arrival = 0.600 s.
        n = 2 * RATE
        rng = np.random.default_rng(123)
        st = np.zeros((n, 2), dtype=np.float64)
        burst_len = round(0.18 * RATE)
        tt = np.arange(burst_len) / RATE
        burst = 0.35 * np.exp(-tt / 0.06) * (
            np.sin(2 * np.pi * 2400 * tt) + 0.5 * rng.standard_normal(burst_len)
        )
        # Source is +60 deg to the RIGHT -> R arrives first, L delayed by ~0.5 ms and attenuated in HF.
        t_arr = 0.600
        i_r = round(t_arr * RATE)
        itd_samples = 22  # ~0.458 ms
        st[i_r:i_r + burst_len, 1] += burst
        sos_shadow = signal.butter(1, 900.0, fs=RATE, btype="lowpass", output="sos")
        burst_l = signal.sosfilt(sos_shadow, burst) * 0.45
        st[i_r + itd_samples:i_r + itd_samples + burst_len, 0] += burst_l

        wav_p = self.root / "spatial_dir.wav"
        io.wavfile.write(wav_p, RATE, st.astype(np.float32))
        cam_p = self._write_json("cam.json", [
            {
                "eye_time": [0.0, 2.0, 0.0, 0.0],
                "fwd_fov": [0.0, 0.0, -1.0, 0.4],
                "right_flags": [1.0, 0.0, 0.0, 1.0],
                "up_near": [0.0, 1.0, 0.0, 0.3],
                "vel_c": [0.0, 0.0, 0.0, 343.0],
            },
            {
                "eye_time": [0.0, 2.0, 0.0, 2.0],
                "fwd_fov": [0.0, 0.0, -1.0, 0.4],
                "right_flags": [1.0, 0.0, 0.0, 1.0],
                "up_near": [0.0, 1.0, 0.0, 0.3],
                "vel_c": [0.0, 0.0, 0.0, 343.0],
            },
        ])
        # Source at azimuth +60 deg right, distance 68.6 m -> x = +59.409, z = -34.3.
        ev_p = self._write_json("events.json", {
            "events": [{
                "pos_time": [59.4093, 2.0, -34.3, 0.400],
                "vel_energy": [0.0, 0.0, 0.0, 1.0],
                "kind": 1,
                "duration_s": 0.16,
                "label": "right_impact",
            }]
        })
        res = evaluate_math_signals(wav_p, "gorilla_roar", events_path=ev_p, camera_path=cam_p)
        self.assertEqual(res["verdicts"]["propagation_lock"]["status"], "pass")
        self.assertEqual(res["verdicts"]["binaural_direction"]["status"], "pass")

        # Flip camera screen-right (simulating LH/RH stereo inversion bug) -> must FAIL direction gate!
        cam_inv = self._write_json("cam_inv.json", [{
            "eye_time": [0.0, 2.0, 0.0, 0.0],
            "fwd_fov": [0.0, 0.0, -1.0, 0.4],
            "right_flags": [-1.0, 0.0, 0.0, 1.0],
            "up_near": [0.0, 1.0, 0.0, 0.3],
            "vel_c": [0.0, 0.0, 0.0, 343.0],
        }])
        res_inv = evaluate_math_signals(wav_p, "gorilla_roar", events_path=ev_p, camera_path=cam_inv)
        self.assertEqual(res_inv["verdicts"]["binaural_direction"]["status"], "fail")
        self.assertIn("BINAURAL_DIRECTION_MISMATCH", res_inv["defects"])

    def test_spatial_terrain_occlusion_and_volcano_gold_balance(self):
        rng = np.random.default_rng(77)
        n = 3 * RATE
        t = np.arange(n) / RATE
        noise = rng.standard_normal(n)
        # Span 0.2..0.8 s: pit growl occluded at 340 Hz LP.
        sos_pit = signal.butter(2, 340.0, fs=RATE, btype="lowpass", output="sos")
        pit = signal.sosfilt(sos_pit, noise[:round(0.6 * RATE)])
        pit *= 0.3 / max(np.max(np.abs(pit)), 1e-6)
        # Span 1.0..1.6 s: open rim roar broadband up to 5 kHz.
        sos_open = signal.butter(2, (120.0, 5000.0), fs=RATE, btype="bandpass", output="sos")
        open_roar = signal.sosfilt(sos_open, noise[:round(0.6 * RATE)])
        open_roar *= 0.3 / max(np.max(np.abs(open_roar)), 1e-6)
        # Span 1.8..2.8 s: Volcano v3 Gold band balance (~60% 20-120 Hz, ~22% 120-400 Hz, ~6% 1.8-8 kHz).
        vn = round(1.0 * RATE)
        s_sub = signal.sosfilt(signal.butter(3, (30.0, 100.0), fs=RATE, btype="bandpass", output="sos"), rng.standard_normal(vn))
        s_mid = signal.sosfilt(signal.butter(3, (150.0, 350.0), fs=RATE, btype="bandpass", output="sos"), rng.standard_normal(vn))
        s_hi = signal.sosfilt(signal.butter(3, (2200.0, 6500.0), fs=RATE, btype="bandpass", output="sos"), rng.standard_normal(vn))
        s_core = signal.sosfilt(signal.butter(3, (500.0, 1400.0), fs=RATE, btype="bandpass", output="sos"), rng.standard_normal(vn))
        s_sub /= np.sqrt(np.mean(s_sub ** 2))
        s_mid /= np.sqrt(np.mean(s_mid ** 2))
        s_core /= np.sqrt(np.mean(s_core ** 2))
        s_hi /= np.sqrt(np.mean(s_hi ** 2))
        volc = np.sqrt(0.60) * s_sub + np.sqrt(0.22) * s_mid + np.sqrt(0.12) * s_core + np.sqrt(0.06) * s_hi
        volc *= 0.35 / max(np.max(np.abs(volc)), 1e-6)

        mono = np.zeros(n, dtype=np.float64)
        mono[round(0.2 * RATE):round(0.8 * RATE)] = pit
        mono[round(1.0 * RATE):round(1.6 * RATE)] = open_roar
        mono[round(1.8 * RATE):round(2.8 * RATE)] = volc

        wav_p = self.root / "occ_volc.wav"
        io.wavfile.write(wav_p, RATE, np.column_stack((mono, mono)).astype(np.float32))
        ev_p = self._write_json("occ_volc.json", {
            "occlusion_pairs": [{
                "label": "beat1_pit_vs_beat4_rim",
                "occluded_span": [0.2, 0.8],
                "open_span": [1.0, 1.6],
            }],
            "volcano_span": [1.8, 2.8],
        })
        res = evaluate_math_signals(wav_p, "gorilla_roar", events_path=ev_p)
        self.assertEqual(res["verdicts"]["terrain_occlusion"]["status"], "pass")
        self.assertEqual(res["verdicts"]["volcano_gold_balance"]["status"], "pass")

        parsed = _parse_cli_args(["a.wav", "volcano", "--events-json", "e.json", "--camera-json", "c.json"])
        self.assertEqual(parsed.events_json, "e.json")
        self.assertEqual(parsed.camera_json, "c.json")

    def test_flat_dump_rs_f32_arrays_auto_reshape(self):
        # Verify flat 1D f32 arrays from loft-tools dump.rs (multiples of 16 for AudioEvents
        # with bitcast u32 meta_u words, multiples of 20 for CameraTrackRow, plus zero-padded
        # unwritten buffer tails) auto-reshape and pass spatial propagation & direction gates.
        def u32_as_f32(u):
            return float(struct.unpack("<f", struct.pack("<I", u))[0])

        n = 2 * RATE
        rng = np.random.default_rng(321)
        st = np.zeros((n, 2), dtype=np.float64)
        burst_len = round(0.18 * RATE)
        tt = np.arange(burst_len) / RATE
        burst = 0.35 * np.exp(-tt / 0.06) * (
            np.sin(2 * np.pi * 2400 * tt) + 0.5 * rng.standard_normal(burst_len)
        )
        # Right-side source (+60 deg) at 68.6 m -> delay 0.200 s (t_event=0.400 -> t_arr=0.600).
        i_r = round(0.600 * RATE)
        itd_samples = 22
        st[i_r:i_r + burst_len, 1] += burst
        sos_shadow = signal.butter(1, 900.0, fs=RATE, btype="lowpass", output="sos")
        st[i_r + itd_samples:i_r + itd_samples + burst_len, 0] += signal.sosfilt(sos_shadow, burst) * 0.45

        wav_p = self.root / "flat_dump.wav"
        io.wavfile.write(wav_p, RATE, st.astype(np.float32))

        # 2 valid CameraTrackRow entries (20 f32 each) + 2 zero-padded tail rows (40 zeros)
        cam_flat = [
            0.0, 2.0, 0.0, 0.0,   0.0, 0.0, -1.0, 0.4,   1.0, 0.0, 0.0, 1.0,   0.0, 1.0, 0.0, 0.3,   0.0, 0.0, 0.0, 343.0,
            0.0, 2.0, 0.0, 2.0,   0.0, 0.0, -1.0, 0.4,   1.0, 0.0, 0.0, 1.0,   0.0, 1.0, 0.0, 0.3,   0.0, 0.0, 0.0, 343.0,
        ] + [0.0] * 40
        track = _normalize_camera_track(cam_flat)
        self.assertEqual(len(track), 2)
        self.assertEqual(track[0]["flags"], 1)
        self.assertAlmostEqual(track[1]["t"], 2.0)

        # 1 valid AudioEvent (16 f32: kind=1 IMPACT, mat=1 BASALT, flags=10 HERO|EDGE_IMPULSE) + 3 zero-padded tail rows
        kmf = 1 | (1 << 8) | (10 << 16)
        ev_flat = [
            59.4093, 2.0, -34.3, 0.400,
            0.0, 0.0, 0.0, 1.25,
            1.0, 0.0, 0.0, 0.0,
            u32_as_f32(3), u32_as_f32(kmf), u32_as_f32(0x20010001), u32_as_f32(48),
        ] + [0.0] * 48
        events, _ = _normalize_events(ev_flat)
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0]["kind"], 1)
        self.assertEqual(events[0]["flags"], 10)
        self.assertAlmostEqual(events[0]["t"], 0.400, places=5)

        cam_p = self._write_json("cam_flat.json", cam_flat)
        ev_p = self._write_json("ev_flat.json", ev_flat)
        res = evaluate_math_signals(wav_p, "gorilla_roar", events_path=ev_p, camera_path=cam_p)
        self.assertEqual(res["verdicts"]["propagation_lock"]["status"], "pass")
        self.assertEqual(res["verdicts"]["binaural_direction"]["status"], "pass")


if __name__ == "__main__":
    unittest.main()
