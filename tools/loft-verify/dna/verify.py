"""An upstream test rig exercises the binary reader, PSD, neural net and map output."""

import math
import struct
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

build = Path(sys.argv[1])
with TemporaryDirectory() as temp:
    folder = Path(temp)
    rig = folder / "synthetic.dna"
    subprocess.run([build / "synthetic", rig], check=True)
    cmd = [build / "loft-dna", rig]
    assert "7\tjoint4.qw\t1\n" in subprocess.check_output(cmd, text=True)
    take = folder / "take.csv"
    # The fixture maps GUI neutral to ctrl3 = 1. All-zero raw inputs yield a zero ML quaternion.
    take.write_text("ctrl1,ctrl0,ctrl3,ctrl2\n0,0,1,0\n0.5,0.75,0.5,0.25\n0,0,1,0\n")
    out = folder / "pose"
    subprocess.run([*cmd, take, out], check=True)
    assert (out / "Neutral.bin").stat().st_size == 30 * 16
    layout = (out / "layout.tsv").read_text().splitlines()
    assert {"stride\t34", "shapes\t30", "maps\t31", "neural\t32"}.issubset(layout)
    data = (out / "Pose.bin").read_bytes()
    poses = list(struct.iter_unpack("<136f", data))
    neutral, driven, _ = poses
    assert data[:544] == data[-544:] and neutral[:120] != driven[:120]
    assert driven[24:28] == (0.75, 0.5, 0.25, 0)
    assert all(math.isfinite(v) for frame in poses for v in frame)
    assert driven[120:128] == (0.375, 0.125, 0, 0, 0.625, 0.5, 0, 0), driven[120:128]
    assert driven[128:132] == (0.75, 0.5, 0.25, 0.5), driven[128:]
    take.write_text("ctrl0,ctrl1,ctrl2,ctrl3\n0.75,0.5,0.25,0.5\n")
    subprocess.run([*cmd, take, folder / "seek"], check=True)
    assert (folder / "seek/Pose.bin").read_bytes() == data[544:1088]
    for bad in [
        "ctrl0,ctrl1,ctrl2,ctrl3\n0,0,0,0",
        "missing\n1",
        "ctrl1,ctrl1\n1,0",
        "ctrl1\nnan",
        "ctrl1,ctrl2\n1",
    ]:
        take.write_text(bad)
        failed = subprocess.run(
            [*cmd, take, folder / "bad"], check=False, capture_output=True
        )
        assert failed.returncode == 1 and not (folder / "bad").exists()
    print("Passed neutral recovery, PSD, animated maps, ML, invalid controls")
    if len(sys.argv) == 3:
        from PIL import Image

        png = folder / "transport.png"
        subprocess.run(
            [
                sys.argv[2],
                "render",
                "tools/loft-verify/dna/audit.loft",
                "--table",
                f"Neutral={out}/Neutral.bin",
                "--table",
                f"Pose={out}/Pose.bin",
                "--size",
                "68x20",
                "--out",
                png,
            ],
            check=True,
        )
        with Image.open(png) as image:
            assert image.convert("RGB").getcolors() == [(1360, (0, 255, 0))]
        print("Passed GPU binary table upload, float4 strides and channel order")
