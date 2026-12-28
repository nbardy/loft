#!/usr/bin/env bash
# Rebuild a complete negative at the repo root. Existing frames resume
# only when negative.py has verified the plan. Use a new folder after edits.
set -euo pipefail
tools=tools/loft-verify/salt_maw
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
export UV_OFFLINE=1
out=${1:-out/sandworm_atlas/drawdown-master}
mkdir -p "$out"
out=$(cd "$out" && pwd)
review="$out"
plan=scenes/salt_maw/drawdown.json
case ${2:-film} in
    film) ;;
    --pressure)
        # The last bank is a second simulation, even though the change
        # in actuator load only applies during the ascent. Keep it separate.
        out="$out/pressure"
        mkdir -p "$out"
        uv run --no-project python - "$plan" "$out/study.json" <<'PYTHON'
from pathlib import Path
import sys, json
recipe, study = map(Path, sys.argv[1:])
cfg = json.loads(recipe.read_text())
cfg["live"]["jaw_relief"] = .38
cfg["title"] = "Salt Maw · Opening under load"
study.write_text(json.dumps(cfg, indent=2)+"\n")
PYTHON
        plan="$out/study.json"
        ;;
    *) echo "Usage: drawdown.sh [folder] [--pressure]" >&2; exit 2 ;;
esac
light=(agent-build --light --cpu-cores 2 --max-wait 45)
short=(tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.6 --max-wait 45 --max-minutes 5 "Check the opening and both sand budgets")
render=(tools/gpu_lock.sh --gpu-util 45 --cpu-cores 1 --mem 2.05 --max-wait 45)
if [[ ! -s "$out/audio/ledger.json" || ! -s "$out/verification.json" || ! -s "$out/intake.csv" ]]; then
    "${short[@]}" uv run --script "$tools/check_undercurrent.py" "$out" --plan "$plan"
fi
if [[ ! -s "$out/audio/Undercurrent.wav" || ! -s "$out/audio/Undercurrent.json" || "$out/audio/ledger.json" -nt "$out/audio/Undercurrent.wav" ]]; then
    "${light[@]}" uv run --script "$tools/undertow_sound.py" "$out/audio" --ledger "$out/audio/ledger.json"
fi
# A scheduler timeout may leave a partial final PNG. Receipts from
# resumed runs can include the same shot twice, so count actual frames.
finished() {
    uv run --offline --no-project python - "$out/frames" "$plan" <<'PY'
import json, sys
from pathlib import Path
root, plan = map(Path, sys.argv[1:])
cut = json.loads(plan.read_text())
receipt = root / "plan.json"
if receipt.exists() and json.loads(receipt.read_text()) != cut:
    raise ValueError("Use a fresh output directory for a different plan")
if not receipt.exists() and any(root.glob("*.png")):
    raise ValueError("Cannot resume exposures without a plan")
tick = 1.25
done = 0
for shot in cut["shots"]:
    assert abs(tick - shot["start"]) < 1e-8
    tick += shot["frames"] / 24
    assert abs(tick - shot["end"]) < 1e-8
    for i in range(shot["frames"]):
        path = root / f"{shot['name']}-{i:04}.png"
        if path.is_file() and path.stat().st_size > 8:
            with path.open("rb") as f:
                f.seek(-8, 2)
                done += f.read() == bytes.fromhex("49454e44ae426082")
assert abs(tick - 15.75) < 1e-8
print(done)
PY
}
mkdir -p "$out/frames"
ready=$(finished)
while ((ready < 348)); do
    previous=$ready
    code=0
    "${render[@]}" uv run --no-project python "$tools/negative.py" "$plan" "$out/frames" || code=$?
    if ((code != 0 && code != 75)); then exit "$code"; fi
    ready=$(finished)
    echo "$ready / 348 exposures verified"
    if ((ready <= previous)); then
        echo "No new exposures within the render slot" >&2
        exit 75
    fi
done
# Reset video prediction for each picture. With temporal filtering, blocks
# of sky from the following shot leaked into the jaw before the edit.
"${light[@]}" ffmpeg -nostdin -v error -y \
    -threads 1 -framerate 24 -i "$out/frames/rim-%04d.png" \
    -threads 1 -framerate 24 -i "$out/frames/face-%04d.png" \
    -threads 1 -framerate 24 -i "$out/frames/cross-%04d.png" -i "$out/audio/Undercurrent.wav" \
    -filter_complex_threads 1 -filter_complex '[0:v][1:v][2:v]concat=n=3:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]' \
    -map '[film]' -map 3:a -t 14.5 -r 24 -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -preset 10 -crf 42 \
    -g 1 -svtav1-params lp=2:tune=0:enable-tf=0 -movflags +faststart "$out/encoding.mp4"
ffprobe -v error -show_streams -of json "$out/encoding.mp4" > "$out/streams.json"
uv run --no-project python - "$out/streams.json" "$plan" <<'PY'
import json, sys
video, audio = json.load(open(sys.argv[1]))['streams']
size = json.load(open(sys.argv[2]))['size']
assert f"{video['width']}x{video['height']}" == size
assert (video['codec_name'], int(video['nb_frames']), video['avg_frame_rate']) == ('av1', 348, '24/1')
assert (audio['codec_name'], int(audio['sample_rate']), audio['channels']) == ('aac', 48000, 2)
assert all(abs(float(s['duration'])-14.5) < .025 for s in (video, audio))
PY
"${light[@]}" uv run --no-project python "$tools/check_print.py" "$out/encoding.mp4" "$out/frames" rim face cross
mv "$out/encoding.mp4" "$out/Drawdown.mp4"
if [[ -f "$review/Drawdown.mp4" ]]; then
    "${light[@]}" uv run --no-project python "$tools/drawdown_review.py" "$review"
fi
