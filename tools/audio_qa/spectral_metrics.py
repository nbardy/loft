# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Numerical audio measurements. Samples are floating full scale, shaped (frames, channels)."""

from dataclasses import dataclass
from math import gcd
from pathlib import Path
import json
import re
import subprocess
import warnings

import numpy as np
from scipy import fft, signal
from scipy.io import wavfile

WINDOWS = (256, 512, 1024, 2048, 4096)
BAND_EDGES = (20, 120, 400, 1800, 8000, np.inf)
BAND_LABELS = ("20–120", "120–400", "400–1,800", "1,800–8,000", "8,000+")
MOD_EDGES = (450, 750, 1200, 2000, 3400, 6000)
REFERENCE_DIR = Path("/Users/nicholasbardy/git/loft/out/references/gorilla_study/audio")
REFERENCE_FILES = (
    "gorilla_roar_FvpCY5DyLR0.wav",
    "real_gorilla_chest_beat_MMe.wav",
    "rock_crumble_BhA_pHIUbPI.wav",
    "ground_crash_XsiCZCtYu_c.wav",
)


@dataclass(frozen=True)
class Audio:
    rate: int
    samples: np.ndarray

    def __post_init__(self):
        if self.rate <= 0 or self.samples.ndim != 2 or min(self.samples.shape) <= 0:
            raise ValueError("audio must have a positive rate and at least one frame and channel")


def decode_wav(path):
    """Decode RIFF PCM exactly, including SciPy's left-justified signed 24-bit PCM."""
    with warnings.catch_warnings():
        warnings.filterwarnings("error", message=".*(EOF|chunk size).*", category=wavfile.WavFileWarning)
        rate, samples = wavfile.read(path)
    if samples.dtype.kind == "i" and samples.dtype.itemsize in (2, 4):
        samples = samples.astype(np.float64) / (1 << (samples.dtype.itemsize * 8 - 1))
    elif samples.dtype.kind == "f" and samples.dtype.itemsize == 4:
        samples = samples.astype(np.float64)
    else:
        raise ValueError(f"{path}: expected signed PCM16/24/32 or IEEE float32 WAV")
    return Audio(rate, samples[:, None] if samples.ndim == 1 else samples)


def media_command(*args, timeout=120, input_bytes=None):
    result = subprocess.run(
        args, input=input_bytes, capture_output=True, timeout=timeout, check=False
    )
    if result.returncode:
        raise ValueError(f"{args[0]} failed: {result.stderr.decode(errors='replace').strip()}")
    return result


def decode_aac(path):
    """Decode the selected stream in the actual container at its native channel count and rate."""
    probe = media_command(
        "ffprobe", "-v", "error", "-select_streams", "a:0", "-show_streams", "-of", "json", str(path)
    )
    streams = json.loads(probe.stdout)["streams"]
    if not streams or streams[0]["codec_name"] != "aac":
        raise ValueError(f"{path}: first audio stream must be AAC")
    stream = streams[0]
    decoded = media_command(
        "ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", str(path), "-map", "0:a:0",
        "-c:a", "pcm_f32le", "-f", "f32le", "pipe:1",
    )
    samples = np.frombuffer(decoded.stdout, dtype="<f4").astype(np.float64)
    return Audio(int(stream["sample_rate"]), samples.reshape(-1, int(stream["channels"]))), stream


def db(amplitude):
    return float(20 * np.log10(amplitude)) if amplitude > 0 else None


def active_slice(audio):
    """Contiguous span of 20 ms RMS blocks above -35 dB relative to the loudest block."""
    samples = audio.samples
    block = max(1, round(0.02 * audio.rate))
    starts = np.arange(0, len(samples), block)
    lengths = np.minimum(block, len(samples) - starts)
    energies = np.add.reduceat(np.sum(samples**2, axis=1), starts) / lengths
    hits = np.flatnonzero((energies > 0) & (energies >= energies.max() * 10**-3.5))
    if not len(hits):
        return slice(0, len(samples))
    return slice(int(starts[hits[0]]), int(min(starts[hits[-1]] + block, len(samples))))


def true_peak(audio):
    # Zero extension includes the reconstruction tails at the file boundaries.
    padded = np.pad(audio.samples, ((16, 16), (0, 0)))
    oversampled = signal.resample_poly(padded, 4, 1, axis=0, window=("kaiser", 8.6))
    return float(max(np.abs(oversampled).max(), np.abs(audio.samples).max()))


def band_shares(audio):
    n = len(audio.samples)
    bins = fft.rfftfreq(n, 1 / audio.rate)
    power = np.sum(np.abs(fft.rfft(audio.samples, axis=0))**2, axis=1)
    # The positive-frequency bins represent pairs, except at DC and Nyquist.
    power[1 : (n + 1) // 2] *= 2
    edges = np.searchsorted(bins, BAND_EDGES)
    cumulative = np.r_[0.0, np.cumsum(power)]
    totals = np.maximum(0.0, np.diff(cumulative[edges]))
    return totals / totals.sum() if totals.sum() else totals


def integrated_lufs(audio):
    """Use FFmpeg's gated BS.1770 meter with the stream's original channel count."""
    result = media_command(
        "ffmpeg", "-hide_banner", "-nostdin", "-nostats", "-f", "f32le",
        "-ar", str(audio.rate), "-ac", str(audio.samples.shape[1]), "-i", "pipe:0",
        "-af", "ebur128=framelog=verbose", "-f", "null", "-",
        input_bytes=audio.samples.astype("<f4", copy=False).tobytes(),
    )
    summary = result.stderr.decode().rsplit("Integrated loudness:", 1)[-1]
    match = re.search(r"\bI:\s+(-?[\d.]+) LUFS", summary)
    if match is None:
        raise ValueError("FFmpeg did not report integrated loudness")
    lufs = float(match[1])
    # EBU meter floor, also returned when there is insufficient programme for a 400 ms block.
    return lufs if lufs > -70 else None


def measure(audio, *, stereo=True):
    samples = audio.samples
    finite = np.isfinite(samples)
    metrics = {
        "sample_rate_hz": audio.rate,
        "frames": len(samples),
        "channels": samples.shape[1],
        "duration_s": len(samples) / audio.rate,
        "nonfinite_samples": int(np.count_nonzero(~finite)),
    }
    if not finite.all():
        return metrics

    peak = true_peak(audio)
    active = active_slice(audio)
    core = samples[active]
    rms = np.sqrt(np.mean(core**2))
    full_rms = np.sqrt(np.mean(samples**2))
    changes = np.abs(np.diff(samples, axis=0))
    modulation = roughness_band(Audio(audio.rate, core))
    near_rail = np.abs(samples) >= 0.975
    sign = np.signbit(samples)
    flat = (
        near_rail[:-2] & near_rail[1:-1] & near_rail[2:]
        & (sign[:-2] == sign[1:-1]) & (sign[1:-1] == sign[2:])
    )
    metrics.update(
        true_peak_dbtp=db(peak),
        active_window_samples=[active.start, active.stop],
        active_crest_db=db(np.abs(core).max() / rms) if rms else None,
        whole_file_crest_db=db(np.abs(samples).max() / full_rms) if full_rms else None,
        active_rms_dbfs=db(rms),
        integrated_lufs=integrated_lufs(audio),
        dc_offset=samples.mean(axis=0).tolist(),
        flat_top_samples=int(np.count_nonzero(flat)),
        subnormal_samples=int(np.count_nonzero((samples != 0) & (np.abs(samples) < np.finfo(np.float32).tiny))),
        max_step=float(changes.max(initial=0)),
        steps_over_0_35=int(np.count_nonzero(changes > 0.35)),
        band_power_shares=dict(zip(BAND_LABELS, band_shares(audio).tolist())),
        modulation_roughness_20_120_hz=float(modulation.sum()),
    )
    if stereo and samples.shape[1] == 2:
        ears = np.sqrt(np.mean(core**2, axis=0))
        centered = core - core.mean(axis=0)
        denominator = np.prod(np.linalg.norm(centered, axis=0))
        metrics.update(
            ild_db=db(ears[0] / ears[1]) if np.all(ears > 0) else None,
            lr_correlation=float(np.dot(centered[:, 0], centered[:, 1]) / denominator) if denominator else None,
        )
    return metrics


def resample(audio, rate):
    common = gcd(audio.rate, rate)
    return Audio(rate, signal.resample_poly(audio.samples, rate // common, audio.rate // common, axis=0))


def stft(samples, n):
    padded = np.pad(samples, ((n // 2, n // 2), (0, 0)))
    frames = np.lib.stride_tricks.sliding_window_view(padded, n, axis=0)[:: n // 4]
    window = signal.windows.hann(n, sym=False)
    return np.sqrt(np.mean(np.abs(fft.rfft(frames * window, axis=-1))**2, axis=1)) / window.sum()


def modulation_spectrum(audio):
    """Power of fractional Hilbert-envelope modulation in a bank of audible carrier bands."""
    rate = 1000
    points = 256
    frequencies = fft.rfftfreq(points, 1 / rate)
    combined = np.zeros(len(frequencies))
    carrier_power = 0.0
    for lo, hi in zip(MOD_EDGES, MOD_EDGES[1:]):
        if hi >= audio.rate / 2 or not np.any(audio.samples):
            continue
        sos = signal.butter(4, (lo, hi), btype="bandpass", fs=audio.rate, output="sos")
        # Keep filter and Hilbert edge transients outside the measured envelope.
        pad = min(len(audio.samples), round(0.05 * audio.rate))
        padded = np.pad(audio.samples, ((pad, pad), (0, 0)), mode="reflect")
        band = signal.sosfiltfilt(sos, padded, axis=0, padlen=min(len(padded) - 1, 27))
        envelope = np.abs(signal.hilbert(band, axis=0))[pad : pad + len(audio.samples)]
        envelope = resample(Audio(audio.rate, envelope), rate).samples if audio.rate != rate else envelope
        # Resampling zero-extension can create broadband modulation at either edge.
        if len(envelope) > 80:
            envelope = envelope[20:-20]
        n = min(points, len(envelope))
        means = envelope.mean(axis=0)
        carrier_power += np.sum(means**2)
        _, power = signal.welch(envelope, fs=rate, nperseg=n, nfft=points, axis=0)
        combined += power.sum(axis=1) * rate / points
    return frequencies, combined / carrier_power if carrier_power else combined


def roughness_band(audio):
    frequencies, modulation = modulation_spectrum(audio)
    return modulation[(frequencies >= 20) & (frequencies <= 120)]


@dataclass(frozen=True)
class Features:
    magnitudes: tuple
    modulation: np.ndarray
    bands: np.ndarray

    @property
    def roughness(self):
        return float(self.modulation.sum())


def features(audio, rate=48000):
    """Compare active events by relative time, at a common rate and active RMS."""
    core = Audio(audio.rate, audio.samples[active_slice(audio)])
    if core.rate != rate:
        core = resample(core, rate)
    rms = np.sqrt(np.mean(core.samples**2))
    normalized = core.samples / rms if rms else core.samples
    spectra = []
    for n in WINDOWS:
        magnitude = stft(normalized, n)
        # Average within relative-time bins to retain short transients between sampled times.
        if len(magnitude) > 64:
            starts = np.arange(64) * len(magnitude) // 64
            magnitude = np.add.reduceat(magnitude, starts, axis=0) / np.diff(np.r_[starts, len(magnitude)])[:, None]
        locations = np.linspace(0, len(magnitude) - 1, 64)
        lower = locations.astype(int)
        fraction = (locations - lower)[:, None]
        spectra.append(magnitude[lower] * (1 - fraction) + magnitude[np.minimum(lower + 1, len(magnitude) - 1)] * fraction)
    return Features(tuple(spectra), roughness_band(core), band_shares(core))


def spectral_loss(candidate, reference):
    convergence = []
    log_magnitude = []
    for estimate, target in zip(candidate.magnitudes, reference.magnitudes):
        convergence.append(np.linalg.norm(estimate - target) / max(np.linalg.norm(target), 1e-6))
        log_magnitude.append(np.mean(np.abs(np.log1p(estimate / 1e-4) - np.log1p(target / 1e-4))))
    # Square-root power compares modulation amplitude without a singularity at steady-state zero.
    modulation = float(np.sum((np.sqrt(candidate.modulation) - np.sqrt(reference.modulation)) ** 2))
    bands = float(np.abs(candidate.bands - reference.bands).sum())
    loss = {
        "spectral_convergence": float(np.mean(convergence)),
        "log_magnitude": float(np.mean(log_magnitude)),
        "modulation_roughness": modulation,
        "band_balance": bands,
    }
    return dict(loss, total=loss["spectral_convergence"] + loss["log_magnitude"] + 4 * modulation + bands)


def comparison_sheet(path, columns):
    """Write rows of spectrograms, waveforms and band bars with shared physical axes."""
    from matplotlib.backends.backend_agg import FigureCanvasAgg
    from matplotlib.figure import Figure
    from PIL import Image

    figure = Figure(figsize=(5.1 * len(columns), 7.2), dpi=140, layout="constrained")
    canvas = FigureCanvasAgg(figure)
    axes = figure.subplots(3, len(columns), squeeze=False, gridspec_kw={"height_ratios": (2, 1, 1)})
    last_s = max(len(audio.samples) / audio.rate for _, audio in columns)
    max_hz = max(100, min(20000, min(audio.rate / 2 for _, audio in columns)))
    amplitude = max(1.0, max(float(np.abs(audio.samples).max()) for _, audio in columns))
    for index, (label, audio) in enumerate(columns):
        n = 1024
        frame_db = 20 * np.log10(np.maximum(stft(audio.samples, n), 1e-6))
        times = np.arange(len(frame_db)) * (n // 4) / audio.rate
        frequencies = fft.rfftfreq(n, 1 / audio.rate)
        visible = (frequencies > 0) & (frequencies <= max_hz)
        spec, wave, bars = axes[:, index]
        image = spec.pcolormesh(times, frequencies[visible], frame_db[:, visible].T,
                                shading="auto", cmap="inferno", vmin=-90, vmax=-10)
        spec.set(title=label, yscale="log", ylim=(max(frequencies[1], 20), max_hz), xlim=(0, last_s),
                 ylabel="Frequency (Hz)")
        samples = audio.samples
        stride = max(1, len(samples) // 3500)
        starts = np.arange(0, len(samples), stride)
        for channel in samples.T:
            wave.fill_between(starts / audio.rate, np.minimum.reduceat(channel, starts),
                              np.maximum.reduceat(channel, starts), alpha=0.65)
        wave.set(xlim=(0, last_s), ylim=(-amplitude, amplitude), ylabel="Full scale", xlabel="Time (s)")
        bars.bar(BAND_LABELS, 100 * band_shares(audio), color="#4677a3")
        bars.set(ylim=(0, 100), ylabel="Power share (%)", xlabel="Frequency band (Hz)")
        bars.tick_params(axis="x", labelsize=8)
    figure.colorbar(image, ax=axes[0, :].tolist(), label="STFT (dBFS)", fraction=0.025)
    canvas.draw()
    Image.fromarray(np.asarray(canvas.buffer_rgba())).convert("RGB").save(path, "WEBP", quality=95)
