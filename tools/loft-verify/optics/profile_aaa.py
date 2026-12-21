"""Collect or summarize shared GPU diagnostics after generating the Fast schedules."""
import argparse
import json
from pathlib import Path
import subprocess

main = Path.home()/"git/loft"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--summarize", action="store_true", help="reuse the saved Loft profiles")
args = parser.parse_args()
schedules = dict(prism="optics_aaa/prism-fast", ball="ball_aaa/fast",
                 bench="bench_aaa/bench-fast", tube="aaa-serenity/tube-fast")
summary = {}
for size,suffix in [("1280x720","300"),("960x540","540p")]:
    scores = {}
    for name,study in schedules.items():
        file = Path("out")/(study+".loft")
        record = Path(f"{file}-{suffix}.json")
        if not args.summarize:
            subprocess.run([Path.home()/".local/bin/agent-build", "--gpu-burst", "--cpu", "4",
                            main/"target/lab/loft", "profile", file, "--frames", "300",
                            "--warmup", "30", "--size", size, "--json", record], check=True)
        data = json.loads(record.read_text())
        timings = sorted(data["gpu_frame_ms"])
        assert len(timings) == 300 and timings[0] > 0
        scores[name] = dict(adapter=data["adapter"], contended=data["contended"],
                            p50=timings[149], p95=timings[284])
    summary[size] = scores
(main/"out/optics_library_aaa/timing.json").write_text(json.dumps(summary,indent=2)+"\n")
