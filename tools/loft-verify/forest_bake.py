"""Run the North Shore progressive exposure in one persistent Loft GPU session."""
import argparse
import json
import math
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--loft-tools", default="loft-tools")
    parser.add_argument("--work", type=Path, required=True, help="working directory for native pixels and GPU timing")
    parser.add_argument("--spp", type=int, default=64, choices=range(48, 257, 8), metavar="48..256")
    args = parser.parse_args()
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    scene = Path(__file__).resolve().parents[2] / "scenes/north_shore_showcase/main_4k.loft"
    steps = []
    # Each stage keeps the same film, ray sequence and camera. A large optical
    # exposure pays for full-frame readback only at these progressive milestones.
    batch = math.gcd(32, args.spp)
    for spp in range(batch, args.spp + 1, batch):
        steps.append({"id": f"spp_{spp:03}", "tool": "render",
                      "after": [steps[-1]["id"]] if steps else [],
                      "args": {"size": "3840x2160", "out": "exposure.png", "t": 0, "live": {"studio_batch": batch}}})
    graph = work / "bake.json"
    graph.write_text(json.dumps({"scene": str(scene), "out_dir": str(work), "steps": steps}, indent=2))
    subprocess.run([args.loft_tools, "run", str(graph)], check=True)


if __name__ == "__main__":
    main()
