#!/bin/bash
# From the Loft root. Optional WAV and ONNX must be provided together.
set -euo pipefail
if [[ $# != 1 && $# != 3 ]]; then
    echo "usage: study.sh OUT [line.wav wav2arkit_cpu.onnx]" >&2
    exit 2
fi
out=$1
export LOFT="${LOFT:-target/lab/loft}"
test -x "$LOFT" || { echo "Build loft-cli first or set LOFT" >&2; exit 1; }
mkdir -p "$out"
here=tools/loft-verify/mhr
cpu=( "$HOME/.local/bin/agent-build" --light --cpu-cores 2 uv run --no-project --python 3.12 --with numpy )
gpu=( tools/gpu_lock.sh --gpu-burst --cpu-cores 2 uv run --no-project --with 'pillow>=12.1' )
params=()
if [[ -n "${MHR_ASSETS:-}" ]]; then params+=(--assets "$MHR_ASSETS"); fi
if [[ $# == 3 ]]; then
    params+=(--wav "$2" --model "$3")
    if [[ ! "$2" -ef "$out/line.wav" ]]; then
        if [[ -e "$out/line.wav" ]]; then echo 'Use a new folder for a different line' >&2; exit 1; fi
        cp "$2" "$out/line.wav"
    fi
fi
"${cpu[@]}" --with scipy --with onnxruntime "$here/pack.py" "$out" ${params[@]+"${params[@]}"}
"${cpu[@]}" --with torch "$here/scarf.py" "$out"
"${cpu[@]}" "$here/curves_check.py" "$out"
"${gpu[@]}" "$here/cloth_check.py" "$out"
"${gpu[@]}" "$here/roots_check.py" "$out"
"${gpu[@]}" "$here/review.py" "$out"
if [[ $# == 3 ]]; then
    tools/gpu_lock.sh --gpu-burst --max-minutes 5 "Render the 96-frame acting test" --cpu-cores 2 \
       uv run --no-project --with pillow "$here/review.py" "$out" --clip
    "$HOME/.local/bin/agent-build" --light --cpu-cores 2 "$here/encode.sh" "$out"
    cp scenes/bram/review.html "$out/index.html"
fi
