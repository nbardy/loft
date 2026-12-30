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
variant=${2:-film}
shots=(rim face cross)
count=348
title=Drawdown
case "$variant" in
    film) ;;
    --tide)
        plan=scenes/salt_maw/tide.json
        title=Tide
        ;;
    --rift)
        plan=scenes/salt_maw/rift.json
        title=Rift
        ;;
    --saltwind)
        plan=scenes/salt_maw/saltwind.json
        title=Saltwind
        ;;
    --pressure|--bite)
        # The last bank is a second simulation, even though the change
        # in actuator load only applies during the ascent. Keep it separate.
        if [[ $variant == --bite ]]; then
            # Keep the complete simulation and audio clock. Expose only
            # the close views, which cover all the falling intake.
            shots=(rim face)
            count=72
            title=Ingestion
        else
            out="$out/pressure"
            mkdir -p "$out"
        fi
        uv run --no-project python - "$plan" "$out/study.json" "$variant" <<'PYTHON'
from pathlib import Path
import sys, json
recipe, study = map(Path, sys.argv[1:3])
cfg = json.loads(recipe.read_text())
cfg["live"]["jaw_relief"] = .38
cfg["title"] = "Salt Maw · Opening under load"
if sys.argv[3] == "--bite":
    cfg["title"] = "Salt Maw · Ingestion"
    cfg["live"].update(bite_response=1, intake_dust=1.02)
    cfg["shots"] = cfg["shots"][:2]
study.write_text(json.dumps(cfg, indent=2)+"\n")
PYTHON
        plan="$out/study.json"
        ;;
    *) echo "Usage: drawdown.sh [folder] [--tide | --saltwind | --rift | --pressure | --bite [previous pressure folder]]" >&2; exit 2 ;;
esac
light=(agent-build --light --cpu-cores 2 --max-wait 45)
short=(tools/gpu_lock.sh --gpu-burst --cpu-cores 1 --mem 1.89 --max-wait 45 --max-minutes 5 "Check the opening and both sand budgets")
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
    uv run --offline --no-project python - "$out/frames" "$plan" "$count" <<'PY'
import json, sys
from pathlib import Path
root, plan = map(Path, sys.argv[1:3])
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
assert abs(tick - 1.25 - int(sys.argv[3])/24) < 1e-8
print(done)
PY
}
mkdir -p "$out/frames"
ready=$(finished)
while ((ready < count)); do
    previous=$ready
    code=0
    # Keep the command nonempty on Bash 3 with nounset enabled.
    negative=(uv run --no-project python "$tools/negative.py" "$plan" "$out/frames")
    if [[ ( $variant == --tide || $variant == --saltwind || $variant == --rift ) && ! -s "$out/frames/Oasis.cube" ]]; then negative+=(--luts); fi
    "${render[@]}" "${negative[@]}" || code=$?
    if ((code != 0 && code != 75)); then exit "$code"; fi
    ready=$(finished)
    echo "$ready / $count exposures verified"
    if ((ready <= previous)); then
        echo "No new exposures within the render slot" >&2
        exit 75
    fi
done
# Reset video prediction for each picture. With temporal filtering, blocks
# of sky from the following shot leaked into the jaw before the edit.
inputs=()
join=
for i in "${!shots[@]}"; do
    inputs+=(-threads 1 -framerate 24 -i "$out/frames/${shots[i]}-%04d.png")
    join+="[${i}:v]"
done
n=${#shots[@]}
seconds=14.5
audio=(-af anull)
if [[ $variant == --bite ]]; then
    seconds=3
    audio=(-af afade=t=out:st=2.65:d=0.35)
fi
"${light[@]}" ffmpeg -nostdin -v error -y "${inputs[@]}" -i "$out/audio/Undercurrent.wav" \
    -filter_complex_threads 1 -filter_complex "${join}concat=n=$n:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]" \
    -map '[film]' -map "$n:a" -t "$seconds" -r 24 "${audio[@]}" -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -preset 10 -crf 42 \
    -g 1 -svtav1-params lp=2:tune=0:enable-tf=0 -movflags +faststart "$out/encoding.mp4"
ffprobe -v error -show_streams -of json "$out/encoding.mp4" > "$out/streams.json"
uv run --no-project python - "$out/streams.json" "$plan" <<'PY'
import json, sys
video, audio = json.load(open(sys.argv[1]))['streams']
plan = json.load(open(sys.argv[2]))
size = plan["size"]
frames = sum(s["frames"] for s in plan["shots"])
assert f"{video['width']}x{video['height']}" == size
assert (video['codec_name'], int(video['nb_frames']), video['avg_frame_rate']) == ('av1', frames, '24/1')
assert (audio['codec_name'], int(audio['sample_rate']), audio['channels']) == ('aac', 48000, 2)
assert all(abs(float(s['duration'])-frames/24) < .025 for s in (video, audio))
PY
"${light[@]}" uv run --no-project python "$tools/check_print.py" "$out/encoding.mp4" "$out/frames" "${shots[@]}"
mv "$out/encoding.mp4" "$out/$title.mp4"
if [[ $variant == --bite ]]; then
    if [[ -n ${3:-} ]]; then
        "${light[@]}" uv run --no-project python "$tools/bite_review.py" "$out" "$3"
    fi
elif [[ $variant != --tide && $variant != --saltwind && $variant != --rift && -f "$review/Drawdown.mp4" ]]; then
    "${light[@]}" uv run --no-project python "$tools/drawdown_review.py" "$review"
fi
