"""One pixel per hair. Green passes, red detaches, blue stretches, magenta fails both."""

import os
import struct
import subprocess
import sys
from pathlib import Path

from PIL import Image


def check(folder):
    lens = folder / "audit-lens.bin"
    lens.write_bytes(struct.pack("<4f", 0.22, 154, 23, 0))
    files = {
        k: folder / f"{k}.bin"
        for k in (
            "Motion",
            "Encoder",
            "Offsets",
            "Basis",
            "Expressions",
            "Rest",
            "Faces",
            "Groom",
        )
    }
    files["Lens"] = lens
    if files["Groom"].stat().st_size != 6144000:
        raise ValueError("Expected 48,000 strands of 8 float4 rows")
    for frame in (0, 14, 38, 70):
        files["Reference"] = folder / f"Reference{frame}.bin"
        target = folder / f"roots{frame}.png"
        cmd = [
            os.environ.get("LOFT", "target/lab/loft"),
            "render",
            "scenes/bram/roots.loft",
            "--size",
            "320x150",
            "--time",
            str(frame / 30),
            "--out",
            str(target),
        ]
        for name, path in files.items():
            cmd += ["--table", f"{name}={path}"]
        subprocess.run(cmd, check=True)
        with Image.open(target) as image:
            hist = {rgb: n for n, rgb in image.convert("RGB").getcolors(48000)}
        if hist != {(0, 255, 0): 48000}:
            raise ValueError(
                f"Attachment (red) or length (blue) mismatch at {frame}: {hist}"
            )
    print(
        "GPU audit passed, 192,000 root positions and 1,344,000 segment lengths within 0.001 cm."
    )


if __name__ == "__main__":
    check(Path(sys.argv[1]))
