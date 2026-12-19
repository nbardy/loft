# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Round 3: two ways the Beat acts on the Horn, made from the baked stems because the GPU queue was closed.

  uv run combine.py ALIEN_OUT      stems/horn.wav32f, stems/beat-SHELL.wav32f -> stems/horn-duck-SHELL.wav32f,
                                   stems/horn-lock-SHELL.wav32f, combine.json

duck  A mount that is pressed hard takes less of another push: the Horn's push is divided by
      1 + (the Beat's envelope / a third of its peak after the second landing).
lock  The Beat's push pulls the Horn's dial as a forced oscillator is pulled (Adler):
      d(phase)/dt = 2 pi K sin(the Beat's phase - the Horn's), K = 10 Hz x the level of the Beat's line at 42 to 52 Hz over
      its peak after the second landing. The Horn's stem is then read at the times its dial would have reached.
In the scene both are a line or two of the source pass, which already holds the Beat's push; see PREDICTIONS.md.
"""
import json
import sys
from pathlib import Path

import numpy as np
from scipy import signal

sys.path.insert(0, str(Path(__file__).parent))
from analyze import RATE, wav32f

DUCK_AT_PEAK = 3.0      # the Beat's envelope over the reference at its peak: the Horn is then at 1 / 4
LOCK_HZ = 10.0          # the pull, as a lock range, at the Beat's peak after the second landing
BAND = (38.0, 58.0)     # where the Horn's fundamental is
LINE = (42.0, 52.0)     # the Beat's line beside it (46.7 Hz under crystal, 48.9 Hz under bright)


WINDOWS = ((1.0, 1.2), (1.2, 1.4), (1.4, 1.6), (1.6, 2.0), (4.0, 4.3), (4.3, 4.5), (4.5, 4.8), (4.8, 5.1), (5.1, 5.5), (5.5, 6.0))


def write(path, x):
    data = np.ascontiguousarray(x, dtype="<f4").tobytes()
    head = b"RIFF" + (36 + len(data)).to_bytes(4, "little") + b"WAVEfmt " + (16).to_bytes(4, "little")
    head += (3).to_bytes(2, "little") + (2).to_bytes(2, "little") + RATE.to_bytes(4, "little") + (RATE * 8).to_bytes(4, "little")
    head += (8).to_bytes(2, "little") + (32).to_bytes(2, "little") + b"data" + len(data).to_bytes(4, "little")
    Path(path).write_bytes(head + data)


def follow(x, attack=0.03, release=0.25):
    """Level of x: mean square with a fast rise and a slow fall, as a root."""
    up, down = 1 - np.exp(-1 / (attack * RATE)), 1 - np.exp(-1 / (release * RATE))
    out, e = np.empty(len(x)), 0.0
    for i, v in enumerate(x * x):
        e += (up if v > e else down) * (v - e)
        out[i] = e
    return np.sqrt(out)


def peak(x, a=4.2, b=4.8):
    return float(x[int(a * RATE):int(b * RATE)].max())


def main(out):
    st = Path(out) / "stems"
    horn = wav32f(st / "horn.wav32f")
    sos = signal.butter(4, BAND, fs=RATE, btype="bandpass", output="sos")
    line = signal.butter(4, LINE, fs=RATE, btype="bandpass", output="sos")
    report = {}
    for shell in ("crystal", "bright"):
        beat = wav32f(st / f"beat-{shell}.wav32f")
        n = min(len(horn), len(beat))
        h, b = horn[:n], beat[:n].mean(axis=1)
        t = np.arange(n) / RATE

        # ---- duck
        level = follow(b)
        gain = 1 / (1 + DUCK_AT_PEAK * level / peak(level))
        write(st / f"horn-duck-{shell}.wav32f", h * gain[:, None])

        # ---- lock
        ha = signal.hilbert(signal.sosfiltfilt(sos, h.mean(axis=1)))
        ba = signal.hilbert(signal.sosfiltfilt(line, b))
        # The Horn's dial is the phase of its own fundamental, so that "in step" means the two pushes on the mount
        # line up. Its rate (for turning added phase into time) is smoothed: where the Horn is faint the phase is noise.
        dial = np.unwrap(np.angle(ha))
        rate = np.clip(np.diff(dial, prepend=dial[0]) * RATE / (2 * np.pi), 35, 60)
        rate = signal.sosfiltfilt(signal.butter(2, 10, fs=RATE, output="sos"), rate)
        # The pull follows the level of the Beat's line, not its instant: the line is a cluster a few hertz wide and
        # its envelope flutters; a mount does not let go between flutters.
        strength = follow(np.abs(ba))
        pull = 2 * np.pi * LOCK_HZ * strength / peak(strength) / RATE
        theirs = np.angle(ba)
        extra, phi = np.empty(n), 0.0
        for i in range(n):
            phi += pull[i] * np.sin(theirs[i] - dial[i] - phi)
            extra[i] = phi
        when = t + extra / (2 * np.pi * rate)            # the Horn's stem, read where its dial is that much further on
        locked = np.stack([np.interp(when, t, h[:, c]) for c in (0, 1)], axis=1)
        write(st / f"horn-lock-{shell}.wav32f", locked)

        def hz(x, a, c):
            p = np.unwrap(np.angle(signal.hilbert(signal.sosfiltfilt(sos, x))))
            return round(float((p[int(c * RATE)] - p[int(a * RATE)]) / (2 * np.pi * (c - a))), 2)
        at = lambda a: int(a * RATE)
        report[shell] = {
            "duck_db": {str(a): round(float(20 * np.log10(gain[at(a)])), 1) for a in (1.3, 1.5, 3.0, 4.35, 4.5, 5.0, 5.5)},
            "lock_range_hz": {str(a): round(float(pull[at(a)] * RATE / (2 * np.pi)), 2) for a in (1.3, 1.5, 3.0, 4.35, 4.5, 4.8, 5.0, 5.5)},
            "horn_note_hz": {f"{a}-{c}": hz(h.mean(axis=1), a, c) for a, c in WINDOWS},
            "locked_note_hz": {f"{a}-{c}": hz(locked.mean(axis=1), a, c) for a, c in WINDOWS},
            "beat_line_hz": {f"{a}-{c}": round(float((np.unwrap(np.angle(ba))[at(c)] - np.unwrap(np.angle(ba))[at(a)]) / (2 * np.pi * (c - a))), 2) for a, c in ((1.2, 1.6), (4.3, 4.8))},
            "turns_added_0_6": round(float(extra[at(6.0)] / (2 * np.pi)), 2),
            "time_moved_ms_at_6": round(float(1000 * (when[at(6.0)] - 6.0)), 1),
        }
    (Path(out) / "combine.json").write_text(json.dumps(report, indent=1))
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main(sys.argv[1])
