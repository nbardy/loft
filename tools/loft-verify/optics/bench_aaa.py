"""Render the bench plate from the checkout root. Requires agent-build and cwebp."""

import argparse
import os
from pathlib import Path
import subprocess

root = Path("scenes/optics_aaa/bench")
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("modes", choices=["aaa", "fast", "caustic"], nargs="+")
parser.add_argument("--size", default="1440x900")
parser.add_argument("--spp", type=int, default=96)
parser.add_argument("--out", type=Path, default=Path.home() / "git/loft/out/optics_library_aaa")
args = parser.parse_args()
if args.spp < 1 or args.spp == 4:
    parser.error("AAA needs a positive sample count. Four is reserved for Fast.")
args.out.mkdir(exist_ok=True, parents=True)
scratch = Path("out/bench_aaa")
scratch.mkdir(exist_ok=True, parents=True)
source = (root / "main.loft").read_text()
source = source.replace('"bench.wgsl"', '"../../scenes/optics_aaa/bench/bench.wgsl"')
loft = os.getenv("LOFT", str(Path.home() / "git/loft/target/lab/loft"))
for mode in args.modes:
    spp = 4 if mode == "fast" else args.spp
    job = source.replace("SPP: 96u", f"SPP: {spp}u")
    if mode == "caustic":
        job = job.replace("ONLY_CAUSTIC: 0u", "ONLY_CAUSTIC: 1u")
    plate = scratch / f"bench-{mode}.loft"
    plate.write_text(job)
    png = plate.with_suffix(".png")
    subprocess.run([Path.home() / ".local/bin/agent-build", "--gpu-burst", "--cpu", "4", loft, "render",
                    plate, "--size", args.size, "--out", png], check=True)
    subprocess.run(["cwebp", "-q", "95", "-quiet", png, "-o", args.out / f"{plate.stem}.webp"],
                   check=True)
