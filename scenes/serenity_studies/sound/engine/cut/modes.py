# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26"]
# ///
"""Measured mode frequencies of the interior stem: `uv run --script modes.py STEM.wav32f SPEC.json`; SPEC lists windows
{"name", "t0", "t1", "predicted": [Hz...], "tol": fraction}: a Hann window of the mono stem on the interior clock (the stem starts at -0.5 s),
zero-padded 8x, and for each predicted frequency the loudest bin within +-tol of it."""
import json, sys
import numpy as np
b = open(sys.argv[1], 'rb').read()
i = 12
while b[i:i + 4] != b'data': i += 8 + int.from_bytes(b[i + 4:i + 8], 'little')
x = np.frombuffer(b[i + 8:], dtype='<f4').reshape(-1, 2).mean(axis=1)
sr = 48000
out = []
for w in json.load(open(sys.argv[2])):
    seg = x[round((w['t0'] + 0.5) * sr):round((w['t1'] + 0.5) * sr)]
    n = len(seg) * 8
    sp = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), n)); f = np.fft.rfftfreq(n, 1 / sr)
    rows = []
    for p in w['predicted']:
        sel = (f > p * (1 - w['tol'])) & (f < p * (1 + w['tol']))
        k = np.argmax(np.where(sel, sp, 0))
        floor = np.median(sp[(f > p * 0.5) & (f < p * 1.5)])
        rows.append({'predicted_hz': p, 'measured_hz': float(f[k]), 'error_pct': float(100 * (f[k] / p - 1)), 'peak_over_median_db': float(20 * np.log10(sp[k] / max(floor, 1e-20)))})
    out.append({'name': w['name'], 'rows': rows})
print(json.dumps(out))
