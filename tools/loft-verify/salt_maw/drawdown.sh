#!/usr/bin/env bash
# Rebuild a complete negative at the repo root. Existing frames resume
# only when negative.py has verified the plan. Use a new folder after edits.
set -euo pipefail
tools=tools/loft-verify/salt_maw
export PATH="$PWD/target/lab:$HOME/.local/bin:$PATH"
export UV_OFFLINE=1
out=${1:-out/sandworm_atlas/drawdown}
mkdir -p "$out"
out=$(cd "$out" && pwd)
plan=scenes/salt_maw/drawdown.json
light=(agent-build --light --cpu-cores 2 --max-wait 45)
short=(tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.6 --max-wait 45 --max-minutes 5 "Check the opening and both sand budgets")
render=(tools/gpu_lock.sh --gpu-util 45 --cpu-cores 1 --mem 1.8 --max-wait 45)
if [[ ! -f "$out/audio/ledger.json" ]]; then
    "${short[@]}" uv run --script "$tools/check_undercurrent.py" "$out" --plan "$plan"
fi
if [[ ! -f "$out/audio/Undercurrent.json" || "$out/audio/ledger.json" -nt "$out/audio/Undercurrent.wav" ]]; then
    "${light[@]}" uv run --script "$tools/undertow_sound.py" "$out/audio" --ledger "$out/audio/ledger.json"
fi
# A scheduler time limit can interrupt a run after several finished shots.
# Stop on any other failure, or on a slice that made no progress.
mkdir -p "$out/frames"
receipts() {
    if [[ -s "$out/frames/log.jsonl" ]]; then wc -l < "$out/frames/log.jsonl"
    else echo 0
    fi
}
while [[ $(receipts) -lt 348 ]]; do
    previous=$(receipts)
    code=0
    "${render[@]}" uv run --no-project python "$tools/negative.py" "$plan" "$out/frames" || code=$?
    if [[ $code == 0 ]]; then break; fi
    [[ $code == 75 && $(receipts) -gt $previous ]] || exit "$code"
done
uv run --no-project python - "$out/frames" "$plan" <<'PY'
import json, sys
from pathlib import Path
root, plan = map(Path, sys.argv[1:])
cut = json.loads(plan.read_text())
if json.loads((root / 'plan.json').read_text()) != cut:
    raise ValueError("Plan changed since exposure")
expected = 1.25
for shot in cut['shots']:
    assert abs(expected - shot['start']) < 1e-8
    expected += shot['frames'] / 24
    assert abs(expected - shot['end']) < 1e-8
    for i in range(shot['frames']):
        path = root / f"{shot['name']}-{i:04}.png"
        with path.open('rb') as f:
            f.seek(-8, 2)
            if f.read() != bytes.fromhex("49454e44ae426082"):
                raise ValueError(f"Incomplete exposure {path}")
assert abs(expected - 15.75) < 1e-8
PY
"${light[@]}" ffmpeg -nostdin -v error -y \
    -threads 1 -framerate 24 -i "$out/frames/rim-%04d.png" \
    -threads 1 -framerate 24 -i "$out/frames/face-%04d.png" \
    -threads 1 -framerate 24 -i "$out/frames/cross-%04d.png" -i "$out/audio/Undercurrent.wav" \
    -filter_complex_threads 1 -filter_complex '[0:v][1:v][2:v]concat=n=3:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]' \
    -map '[film]' -map 3:a -t 14.5 -r 24 -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -preset 10 -crf 42 \
    -svtav1-params lp=2:tune=0 -movflags +faststart "$out/encoding.mp4"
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
mv "$out/encoding.mp4" "$out/Drawdown.mp4"
