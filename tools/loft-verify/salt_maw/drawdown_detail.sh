#!/usr/bin/env bash
# Render the same opening at quarter speed and six large stills. This
# samples the Loft scene at each shutter time, with no video retiming.
set -euo pipefail
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
export UV_OFFLINE=1
tools=tools/loft-verify/salt_maw
out=$(cd "${1:-out/sandworm_atlas/drawdown-master}" && pwd)
plan=scenes/salt_maw/drawdown.json
uv run --no-project python - "$out" "$plan" <<'PY'
from pathlib import Path
import sys, json
root, recipe = map(Path, sys.argv[1:])
plan = json.loads(recipe.read_text())
if json.loads((root/"frames/plan.json").read_text()) != plan:
    raise ValueError("The current film and recipe disagree")
rim, face, cross = plan["shots"]
speed = 4
study = dict(rim, name="fall", frames=rim["frames"]*speed, samples=3, shutter_deg=110)
replay = dict(plan, fps=plan["fps"]*speed, shots=[study])
(root/"replay.json").write_text(json.dumps(replay, indent=2)+"\n")
plates = []
for name, shot, i in [
        ("cut", rim, 18), ("intake", rim, 22), ("return", rim, 27),
        ("porcelain", face, 24), ("arc", cross, 41), ("impact", cross, 64)]:
    start = shot["start"] + i/plan["fps"]
    plates.append(dict(shot, name=name, start=start, end=start+1/plan["fps"],
                       frames=1, samples=8, shutter_deg=29))
(root/"hero.json").write_text(json.dumps(dict(plan, size="2880x1440", shots=plates), indent=2)+"\n")
PY
render() {
    local scene=$1 memory=$2 status before after
    mkdir -p "$out/$scene"
    # Negative verifies its receipt on every resume. Only retry a time
    # limit with new progress. Other failures need investigation.
    while true; do
        before=$(find "$out/$scene" -name '*.png' | wc -l)
        status=0
        tools/gpu_lock.sh --gpu-util 45 --cpu-cores 1 --mem "$memory" --max-wait 38 \
            uv run --no-project python "$tools/negative.py" "$out/$scene.json" "$out/$scene" || status=$?
        if ((status == 0)); then break; fi
        after=$(find "$out/$scene" -name '*.png' | wc -l)
        if ((status != 75 || after <= before)); then return "$status"; fi
    done
}
render hero 2.45
render replay 2.05
agent-build --light --cpu-cores 2 --max-wait 38 ffmpeg -v error -nostdin -y \
    -threads 1 -framerate 24 -i "$out/replay/fall-%04d.png" -filter_threads 1 \
    -vf 'scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int' \
    -pix_fmt yuv420p10le -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
    -c:v libsvtav1 -preset 10 -crf 42 -g 1 -svtav1-params lp=2:tune=0:enable-tf=0 -movflags +faststart "$out/slow.mp4"
[[ $(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$out/slow.mp4") == 116 ]]
agent-build --light --cpu-cores 1 --max-wait 38 uv run --no-project python "$tools/check_print.py" "$out/slow.mp4" "$out/replay" fall
mv "$out/slow.mp4" "$out/First-contact.mp4"
if [[ -f "$out/Drawdown.mp4" ]]; then
    agent-build --light --cpu-cores 2 --max-wait 38 uv run --no-project python "$tools/drawdown_review.py" "$out"
fi
