# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Exercise real field recordings and a subprocess engine fixture before Lane 3 merges."""

import copy
from contextlib import redirect_stdout
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import threading
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import numpy as np
from PIL import Image
from scipy.io import wavfile

import fit_params
import qa_gates
from spectral_metrics import (
    Audio, REFERENCE_DIR, REFERENCE_FILES, WINDOWS, band_shares, comparison_sheet,
    decode_aac, decode_wav, features, media_command, measure, spectral_loss, true_peak,
)

RATE = 48000
PROBE_DATA = {
    "closed_valve_1pa": {"pressure_pa": [1, -0.75, 0.54, -0.37, 0.23, -0.12],
                         "microstep_rate_hz": 96000, "peak_closed_flow_m3_s": 0},
    "modal_poles": {"poles_hz": {"44100": [172, 340.1], "48000": [172.1, 340.3], "96000": [171.9, 340]}},
    "stereo_ild": {"ild_db": -9},
    "euler_shock": {"rankine_hugoniot_speed_m_s": 150, "shock_speed_m_s": 151, "conservative_speed_m_s": 150,
                    "min_density": 0.1,
                    "min_pressure": 0.09, "min_energy": 0.2, "entropy_increase": 0.35},
    "tier2_passivity": {"p": [[2, 0.3], [0.3, 1]], "pose_transitions": [
        [[0.5, 0.1, 0], [0, 0.6, 0], [0.1, 0, 0.5]], [[0.4, 0, 0.2], [0, 0.45, 0.1], [0, 0, 0.3]],
    ], "epsilon": 0.1, "counterexample": {"contractive": False, "output_energy": 1.62},
        "switched_output_energy": 0.1, "max_step_energy_ratio": 0.5},
    "bench": {"frames": 256, "sample_rate_hz": 48000, "p50_ms": 0.1, "p99_9_ms": 0.2,
              "max_ms": 0.3, "cold_ms": 0.45, "rt_allocations": 0, "deadline_misses": 0},
}


def time(seconds=1):
    return np.arange(round(RATE * seconds)) / RATE


def dynamics(peak=0.3, other=0.32, seconds=1):
    t = time(seconds)
    phase = (4 * np.arange(len(t)) % RATE) / RATE
    mono = peak * np.sin(np.pi * phase)**8 * np.sin(2 * np.pi * 640 * t)
    return Audio(RATE, np.column_stack((mono, other * mono)))


def write_wav(path, audio):
    wavfile.write(path, audio.rate, audio.samples.astype(np.float32))


def stub_engine(path, responses):
    """Executable process fixture, with one simulated physical resonance parameter."""
    path.write_text(f"#!{sys.executable}\n" + """
import json
from array import array
from math import pi, sin
import sys
import wave
from pathlib import Path

command, *args = sys.argv[1:]
options = dict(zip(args[::2], args[1::2]))
responses = json.loads(Path(__file__).with_suffix(".json").read_text())
if command == "probe":
    print(json.dumps(responses[options["--test"]]))
elif command == "bench":
    print(json.dumps(responses["bench"]))
elif command == "dump-params":
    assert options["--voice"] == "test_body"
    print(json.dumps({"params": [{"name": "resonance_hz", "lo": 500, "hi": 1800,
                                  "bounds": [500, 1800], "default": 630}]}))
elif command == "render":
    assert options["--voice"] == "test_body"
    params = json.loads(options["--params-json"])
    assert set(params) == {"resonance_hz"}
    hz = params["resonance_hz"]
    assert 500 <= hz <= 1800
    frames = 12000
    wave_samples = array("h", (int(12000 * sin(pi*i/frames)**2 * sin(2*pi*hz*i/48000)) for i in range(frames)))
    if sys.byteorder != "little":
        wave_samples.byteswap()
    with wave.open(options["--out"], "wb") as output:
        output.setparams((1, 2, 48000, frames, "NONE", ""))
        output.writeframes(wave_samples.tobytes())
else:
    sys.exit(7)
""")
    path.chmod(0o755)
    path.with_suffix(".json").write_text(json.dumps(responses))
    return path


class SpectralTests(unittest.TestCase):
    def test_exact_pcm_formats(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "precision.wav"
            for dtype, values, scale in (
                (np.int16, [-32768, 1, 32767], 32768),
                (np.int32, [-2147483648, 1, 2147483647], 2147483648),
                (np.float32, [-1.125, 2**-30, 0.875], 1),
            ):
                wavfile.write(path, RATE, np.array(values, dtype=dtype))
                decoded = decode_wav(path)
                self.assertEqual(decoded.rate, RATE)
                np.testing.assert_array_equal(decoded.samples[:, 0], np.asarray(values) / scale)

            values = [-8388608, -1, 1, 8388607]
            raw = b"".join(value.to_bytes(3, "little", signed=True) for value in values)
            fmt = struct.pack("<4sIHHIIHH", b"fmt ", 16, 1, 2, RATE, RATE * 6, 6, 24)
            payload = b"WAVE" + fmt + struct.pack("<4sI", b"data", len(raw)) + raw
            path.write_bytes(struct.pack("<4sI", b"RIFF", len(payload)) + payload)
            decoded = decode_wav(path)
            np.testing.assert_array_equal(decoded.samples, np.array(values).reshape(2, 2) / 8388608)

    def test_true_peak_above_sample_peak(self):
        t = time()
        waveform = 0.94 * np.sin(2 * np.pi * (RATE / 4) * t + np.pi / 4)
        waveform *= np.minimum(1, np.minimum(t, 1 - t) * 50)
        audio = Audio(RATE, waveform[:, None])
        self.assertLess(np.abs(waveform).max(), 0.67)
        self.assertAlmostEqual(true_peak(audio), 0.94, delta=0.006)
        self.assertEqual(qa_gates.delivery_gates(measure(audio), False, None)["true_peak"]["status"], "fail")

    def test_level_integrity_and_binaural_metrics(self):
        audio = dynamics()
        data = measure(audio)
        self.assertAlmostEqual(data["ild_db"], -20 * np.log10(0.32), places=8)
        self.assertAlmostEqual(data["lr_correlation"], 1, places=8)
        self.assertLess(data["max_step"], 0.04)
        self.assertGreater(data["active_crest_db"], 12)
        self.assertLess(data["active_crest_db"], 14)
        self.assertLess(data["active_rms_dbfs"], -20)
        self.assertTrue(all(check["status"] == "pass" for check in qa_gates.delivery_gates(data, True, None).values()))
        louder = measure(Audio(RATE, 2 * audio.samples))
        self.assertAlmostEqual(louder["integrated_lufs"] - data["integrated_lufs"], 20 * np.log10(2), delta=0.2)
        padded = measure(Audio(RATE, np.pad(audio.samples, ((RATE, RATE), (0, 0)))))
        self.assertAlmostEqual(padded["active_crest_db"], data["active_crest_db"])
        self.assertGreater(padded["whole_file_crest_db"], data["whole_file_crest_db"] + 4)

    def test_dc_step_clipping_silence_and_stereo_rejections(self):
        samples = dynamics(0.98, other=1).samples + 0.01
        samples[9:15, 0] = 1
        checks = qa_gates.delivery_gates(measure(Audio(RATE, samples)), True, None)
        for key in ("true_peak", "dc", "flat_tops", "steps"):
            self.assertEqual(checks[key]["status"], "fail", key)
        for ratio, failing in ((1, "binaural_ild"), (-0.32, "mono_compatibility"), (0, "binaural_ild")):
            checks = qa_gates.delivery_gates(measure(dynamics(other=ratio)), True, None)
            self.assertEqual(checks[failing]["status"], "fail")
        silence = measure(Audio(RATE, np.zeros((RATE, 1))))
        self.assertIsNone(silence["integrated_lufs"])
        self.assertIsNone(silence["active_crest_db"])
        bad = Audio(RATE, np.array([[0.0], [np.inf], [np.nan]]))
        self.assertEqual(qa_gates.delivery_gates(measure(bad), False, None)["finite"]["status"], "fail")
        samples = dynamics().samples.copy()
        samples[0, 0] = 1e-42
        self.assertEqual(measure(Audio(RATE, samples))["subnormal_samples"], 1)

    def test_band_power_and_multiresolution_loss(self):
        frequencies = (60, 200, 900, 2200, 9000)
        weights = np.array([1, 2, 3, 4, 5])
        waveform = np.sin(2 * np.pi * time()[:, None] * frequencies) @ np.sqrt(weights)
        mixed = Audio(RATE, waveform[:, None])
        np.testing.assert_allclose(band_shares(mixed), weights / weights.sum(), atol=1e-12)
        target = features(mixed)
        self.assertEqual([row.shape[1] for row in target.magnitudes], [n // 2 + 1 for n in WINDOWS])
        same = spectral_loss(target, target)
        self.assertEqual(same["total"], 0)
        shifted = features(Audio(RATE, np.sin(2 * np.pi * 250 * time())[:, None]))
        other = spectral_loss(shifted, target)
        for key in ("spectral_convergence", "log_magnitude", "band_balance", "total"):
            self.assertGreater(other[key], 0)

    def test_vocal_fry_modulation_and_real_references(self):
        t = time(2)
        steady = sum(np.sin(2 * np.pi * 173 * harmonic * t) / harmonic for harmonic in range(3, 18))
        buzz = features(Audio(RATE, steady[:, None]))
        carrier = np.sin(2 * np.pi * 1020 * t)
        plain = features(Audio(RATE, carrier[:, None]))
        am = features(Audio(RATE, ((1 + 0.5 * np.sin(2 * np.pi * 60 * t)) * carrier)[:, None]))
        self.assertAlmostEqual(am.roughness, 0.125, delta=0.015)
        self.assertLess(plain.roughness, 0.001)
        self.assertGreater(spectral_loss(plain, am)["modulation_roughness"], 0.1)

        refs = [decode_wav(REFERENCE_DIR / basename) for basename in REFERENCE_FILES]
        for ref in refs:
            self.assertEqual(ref.rate, RATE)
            self.assertTrue(np.isfinite(ref.samples).all())
            self.assertAlmostEqual(band_shares(ref).sum(), 1)
        roar = features(refs[0])
        self.assertGreater(roar.roughness, 0.002)
        self.assertGreater(roar.roughness, 5 * buzz.roughness)
        self.assertGreater(roar.bands[1], 0.15)
        for stone in refs[2:]:
            self.assertGreater(band_shares(stone)[0], 0.60)

    def test_contact_sheet_and_aac_decode(self):
        with TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            source, mux, image = tmp / "render.wav", tmp / "delivery.m4a", tmp / "sheet.webp"
            audio = dynamics()
            write_wav(source, audio)
            media_command("ffmpeg", "-v", "error", "-i", str(source), "-c:a", "aac", "-b:a", "256k", str(mux))
            decoded, stream = decode_aac(mux)
            self.assertEqual(stream["codec_name"], "aac")
            self.assertEqual(decoded.rate, RATE)
            self.assertEqual(decoded.samples.shape[1], 2)
            self.assertGreaterEqual(len(decoded.samples), len(audio.samples))
            self.assertLess(len(decoded.samples) - len(audio.samples), 1024)
            comparison_sheet(image, [("Original", audio), ("Decoded AAC", decoded)])
            with Image.open(image) as sheet:
                sheet.verify()
                self.assertEqual(sheet.format, "WEBP")
                self.assertGreater(sheet.width, 1000)

    def test_copy_detection_with_delay_gain_and_polarity(self):
        rng = np.random.default_rng(67)
        reference = Audio(RATE, rng.normal(0, 0.1, size=(RATE, 1)))
        segment = -0.25 * reference.samples[13836:37836]
        pasted = Audio(RATE, np.pad(segment, ((2000, 1000), (0, 0))))
        self.assertGreaterEqual(qa_gates.copy_similarity(pasted, [reference]), 0.995)
        other = Audio(RATE, rng.normal(0, 0.1, size=(RATE // 2, 1)))
        self.assertLess(qa_gates.copy_similarity(other, [reference]), 0.1)


class GateTests(unittest.TestCase):
    def test_physics_probes_reject_bad_evidence(self):
        rejects = {
            "closed_valve_1pa": {"pressure_pa": [1, 0.6, -0.7, 0.3]},
            "modal_poles": {"poles_hz": {"44100": [100], "48000": [100.5], "96000": [100]}},
            "stereo_ild": {"ild_db": 5.99},
            "euler_shock": {"entropy_increase": -0.01},
            "tier2_passivity": {"pose_transitions": [np.eye(3).tolist()]},
        }
        for name, validate in qa_gates.PROBES.items():
            with self.subTest(probe=name):
                self.assertEqual(qa_gates.check_evidence(validate, PROBE_DATA[name])["status"], "pass")
                self.assertEqual(qa_gates.check_evidence(validate, PROBE_DATA[name] | rejects[name])["status"], "fail")
                self.assertEqual(qa_gates.check_evidence(validate, {})["status"], "unverified")
        tier2 = copy.deepcopy(PROBE_DATA["tier2_passivity"])
        tier2["counterexample"]["contractive"] = True
        self.assertFalse(qa_gates.tier2_passivity(tier2)[0])
        closure = PROBE_DATA["closed_valve_1pa"]
        self.assertFalse(qa_gates.closed_valve(closure | {"pressure_pa": [1, -0.5, 0.5, -0.5, 0.5]})[0])
        self.assertFalse(qa_gates.closed_valve(closure | {"peak_closed_flow_m3_s": 0.001})[0])
        self.assertTrue(qa_gates.closed_valve(closure | {"pressure_pa": [1, -0.5, 0, 2.8e-17, -5e-18]})[0])
        accumulated_rise = [1, 0, 1e-16, 2e-16, 3e-16]
        self.assertFalse(qa_gates.closed_valve(closure | {"pressure_pa": accumulated_rise})[0])
        for key, value in (("shock_speed_m_s", 180), ("conservative_speed_m_s", 180),
                           ("min_pressure", 0), ("min_energy", 0), ("min_density", 0)):
            self.assertFalse(qa_gates.euler_shock(PROBE_DATA["euler_shock"] | {key: value})[0])
        self.assertTrue(qa_gates.realtime(PROBE_DATA["bench"])[0])
        for key, value in (("max_ms", 0.5), ("cold_ms", 0.5), ("rt_allocations", 1), ("deadline_misses", 1),
                           ("frames", 128), ("sample_rate_hz", 44100)):
            self.assertFalse(qa_gates.realtime(PROBE_DATA["bench"] | {key: value})[0])

    def test_cross_lane_evidence_thresholds_and_missing_audition(self):
        evidence = {
            "m0_analytical_modes": {"artifact": "box-tube", "box_relative_error": 0.002, "tube_relative_error": 0.001},
            "m0_sponge": {"artifact": "angles", "max_reflection_db": -39.9, "band_and_incidence": "0 to 45 degrees"},
            "m2_held_out_pose": {"artifact": "pose comparison", "max_formant_relative_error": 0.02,
                                 "max_passband_error_db": 2, "max_arrival_error_samples": 1,
                                 "nasal_antiresonance_results": "reported separately"},
        }
        result = qa_gates.section6_gates(evidence)
        self.assertEqual(result["m0_analytical_modes"]["status"], "pass")
        self.assertEqual(result["m0_sponge"]["status"], "fail")
        self.assertEqual(result["m2_held_out_pose"]["status"], "pass")
        self.assertEqual(result["m3_audition"]["status"], "unverified")

    def test_qa_cli_and_structured_failure(self):
        with TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            binary = stub_engine(tmp / "loft-audio", PROBE_DATA)
            self.assertEqual({result["status"] for result in qa_gates.probe_gates(binary, "test_body").values()}, {"pass"})
            wav = tmp / "independent.wav"
            ref = tmp / "other.wav"
            mux = tmp / "delivery.m4a"
            write_wav(wav, dynamics())
            write_wav(ref, Audio(RATE, np.random.default_rng(3).normal(0, 0.02, (RATE, 1))))
            media_command("ffmpeg", "-v", "error", "-i", str(wav), "-c:a", "aac", "-b:a", "256k", str(mux))
            argv = ["--bin", str(binary), "--wav", str(wav), "--reference", str(ref),
                    "--out", str(tmp / "out"), "--mux", str(mux)]
            with redirect_stdout(StringIO()):
                self.assertEqual(qa_gates.main(argv), 0)
            report = json.loads((tmp / "out" / "qa_report.json").read_text())
            self.assertEqual(report["renders"][0]["gates"]["aac_round_trip"]["status"], "pass")
            self.assertEqual(report["renders"][0]["gates"]["physical_provenance"]["status"], "unverified")
            self.assertTrue((tmp / "out" / "comparison_spectrograms.webp").is_file())

            write_wav(wav, dynamics(other=1))
            provenance = tmp / "provenance.json"
            provenance.write_text(json.dumps({sha256(wav.read_bytes()).hexdigest(): {
                "source_review": "fixture with an explicit FFT filter", "global_fft_eq": True,
                "blowout_masking_lpf": False, "copied_audio": False,
            }}))
            with redirect_stdout(StringIO()):
                self.assertEqual(qa_gates.main(argv + ["--provenance", str(provenance)]), 1)
            report = json.loads((tmp / "out" / "qa_report.json").read_text())
            self.assertEqual(report["renders"][0]["gates"]["binaural_ild"]["status"], "fail")
            self.assertEqual(report["renders"][0]["gates"]["aac_round_trip"]["status"], "fail")
            self.assertEqual(report["renders"][0]["gates"]["physical_provenance"]["status"], "fail")


class OptimizerTests(unittest.TestCase):
    def test_bounded_parallel_step_loop_and_invalid_specs(self):
        with self.assertRaises(ValueError):
            fit_params.parameter_bounds({"params": [{"name": "mass", "lo": 2, "hi": 1}]})
        params = fit_params.parameter_bounds({"params": {
            "mass_kg": {"lo": 0.1, "hi": 3, "default": 0.2}, "geometry": {"lo": 4, "hi": 4},
            "cylinders": {"bounds": [4, 6], "default": 4, "choices": [4, 6]},
        }})
        barrier = threading.Barrier(3)
        invocations = []

        def objective(values):
            invocations.append(values)
            if len(invocations) <= 3:
                barrier.wait(timeout=10)
            if values["mass_kg"] == 0.2:
                raise ValueError("fixture simulates failed initial render")
            return {"total": (values["mass_kg"] - 2)**2}

        best, history = fit_params.optimize(params, objective, generations=12, population=8, workers=3, seed=55)
        self.assertEqual(len(invocations), 13 * 8)
        self.assertLess(best["loss"]["total"], 0.0001)
        self.assertIn("error", history[0]["trials"][0])
        minima = [entry["best_total"] for entry in history]
        self.assertEqual(minima, sorted(minima, reverse=True))
        for values in invocations:
            self.assertLessEqual(0.1, values["mass_kg"])
            self.assertLessEqual(values["mass_kg"], 3)
            self.assertEqual(values["geometry"], 4)
            self.assertIn(values["cylinders"], (4, 6))

    def test_fit_cli_produces_artifacts(self):
        with TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            binary = stub_engine(tmp / "loft-audio", PROBE_DATA)
            reference = tmp / "target.wav"
            t = time(0.25)
            write_wav(reference, Audio(RATE, (np.sin(np.pi * t / 0.25)**2 * np.sin(2 * np.pi * 1200 * t))[:, None]))
            out = tmp / "fit"
            with redirect_stdout(StringIO()):
                self.assertEqual(fit_params.main([
                    "--bin", str(binary), "--voice", "test_body", "--reference", str(reference),
                    "--generations", "3", "--population", "6", "--workers", "3", "--out", str(out),
                ]), 0)
            params = json.loads((out / "best_params.json").read_text())
            self.assertEqual(set(params), {"resonance_hz"})
            evidence = json.loads((out / "fit_history.json").read_text())
            self.assertLess(evidence["best"]["loss"]["total"], evidence["generations"][0]["trials"][0]["loss"]["total"])
            with Image.open(out / "fitted_vs_real_ref.webp") as sheet:
                sheet.verify()
                self.assertEqual(sheet.format, "WEBP")


if __name__ == "__main__":
    unittest.main()
