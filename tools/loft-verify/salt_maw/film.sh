#!/usr/bin/env bash
# A bounded take streams directly from Loft to the encoder. Only complete,
# independently decodable segments count when resuming a capture.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export OUT="${OUT:-$PWD/out/sandworm_atlas}"
export PATH="$PWD/target/lab:$PATH"
s=tools/loft-verify/salt_maw
if [[ "${1:-}" == --capture ]]; then
    file="$OUT/$2/part-$3"
    STREAM_START="$3" STREAM_N="$4" node "${SALT_SCENE:-$s}/render.mjs" "$2" |
        ffmpeg -nostdin -y -hide_banner -loglevel error -threads 2 -framerate 24 -f image2pipe -c:v png -i - \
            -filter_threads 2 -vf 'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p' \
            -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
            -c:v libsvtav1 -preset 10 -crf 42 -svtav1-params lp=2 "$file.busy.mp4"
    n=$(ffprobe -v error -threads 2 -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$file.busy.mp4")
    [[ "$n" == "$4" ]]
    mv "$file.busy.mp4" "$file.mp4"
    case "$2" in
      draught|descent|overbank) node "$s/footage.mjs" "$2";;
    esac
    exit 0
fi
node "$s/takes.mjs"
for shot in "$@"; do
    dir="$OUT/$shot"
    mkdir -p "$dir"
    frames=$(node -p 'require(process.argv[1]).length' "$OUT/$shot.json")
    step=$(node -p 'const [j]=require(process.argv[1]); j.live.samples>1 ? Math.max(6,Math.floor(60/j.live.samples)) : j.bounds ? 52 : 108' "$OUT/$shot.json")
    : > "$dir/concat.txt"
    for (( start=0; start<frames; start+=step )); do
        n=$((frames-start))
        if (( n>step )); then n=$step; fi
        if [[ "${RESUME:-0}" != 1 || ! -f "$dir/part-$start.mp4" ]]; then
            tools/gpu_lock.sh --gpu-burst --gpu-util 45 --cpu-cores 3 --max-wait 180 \
              --max-minutes 5 "Salt Maw $shot from frame $start, streamed AV1 capture" \
              bash "$s/film.sh" --capture "$shot" "$start" "$n"
        fi
        printf "file 'part-%d.mp4'\n" "$start" >> "$dir/concat.txt"
    done
    agent-build --light --cpu-cores 2 --max-wait 180 bash "$s/encode.sh" "$shot"
done
