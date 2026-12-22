"""Compare the three-pass proposal against PyTorch on actual scarf states."""

import os
import subprocess
import sys
from pathlib import Path

from PIL import Image


def check(folder):
    for tick in (0, 86, 191):
        target = folder / f"cloth-{tick}.png"
        cmd = [
            os.environ.get("LOFT", "target/lab/loft"),
            "render",
            "scenes/bram/cloth.loft",
            "--size",
            "19x10",
            "--out",
            str(target),
        ]
        for table in ("Weights", "Neighbors", "Features", "Reference"):
            suffix = str(tick) if table in ("Features", "Reference") else ""
            cmd.extend(["--table", f"{table}={folder}/cloth-{table}{suffix}.bin"])
        subprocess.run(cmd, check=True)
        with Image.open(target) as frame:
            pixels = list(frame.convert("RGB").get_flattened_data())
            bad = [j for j, p in enumerate(pixels) if p != (0, 255, 0)]
            if bad:
                raise ValueError(f"NeDO disagreement on tick {tick}, rows {bad}")
    print("567 directions and 3 scale controls agree to 0.0002.")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
