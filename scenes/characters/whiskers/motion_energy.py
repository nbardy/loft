"""Mean absolute difference between consecutive clip frames (0..255), per frame time: when does the picture stop moving?
    uv run --no-project --with pillow --with numpy python3 motion_energy.py NAME [NAME...]"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image

OUT = Path.home() / "git/loft/out/meta/boss/whiskers/clips"
for name in sys.argv[1:]:
    fr = sorted((OUT / name / "frames").glob("frame_*.png"))
    prev, rows = None, []
    for k, f in enumerate(fr):
        a = np.asarray(Image.open(f).convert("L"), dtype=float)
        if prev is not None:
            rows.append((k / 30, float(np.abs(a - prev).mean())))
        prev = a
    peak = max(r[1] for r in rows)
    quiet = [t for t, e in rows if e > 0.02]
    print(f"{name}: peak {peak:.2f}; last frame with change above 0.02: t = {quiet[-1]:.2f} s" if quiet else f"{name}: no motion")
    print("  " + " ".join(f"{t:.2f}:{e:.2f}" for t, e in rows[6::3]))
