#!/usr/bin/env bash
# Assemble the two shots after negative.py and check_eddy.py have completed.
# Run through agent-build --light --cpu-cores 2. See scenes/salt_maw/EDDY.md.
set -euo pipefail
cd "$(dirname "$0")/../../.."
out="${OUT:-$PWD/out/sandworm_atlas}"
frames="$out/tmp/afterwind"
result="$out/afterwind"
export MAGICK_THREAD_LIMIT=1
test -s "$result/audit/conservation.json"
test -s "$frames/face-0071.png"
test -s "$frames/cross-0257.png"
test -s "$out/sirocco/crossing.wav"
# Sirocco begins at scene time 1.00, Afterwind at 1.25. Advance the
# sound by those six frames. The two views meet at scene time 4.25 s.
ffmpeg -v error -nostdin -y -threads 1 -framerate 24 -i "$frames/face-%04d.png" \
    -threads 1 -framerate 24 -i "$frames/cross-%04d.png" -ss 0.25 -i "$out/sirocco/crossing.wav" \
    -filter_complex_threads 1 -filter_complex '[0:v]trim=end_frame=72,setpts=PTS-STARTPTS[f];[1:v]trim=end_frame=258,setpts=PTS-STARTPTS[w];[f][w]concat=n=2:v=1:a=0,scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int[film]' \
    -map '[film]' -map 2:a -t 13.75 -r 24 -c:a aac -ar 48000 -b:a 256k -pix_fmt yuv420p10le \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libsvtav1 -g 1 -preset 10 -crf 42 \
    -svtav1-params lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4 \
    -movflags +faststart "$result/Afterwind.mp4"
ffmpeg -v error -threads 1 -xerror -i "$result/Afterwind.mp4" -f null -
ffprobe -v error -show_entries stream=codec_name,duration,nb_frames,width,height,channels,avg_frame_rate -of json "$result/Afterwind.mp4" > "$result/streams.json"
uv run --no-project --offline python - "$result/streams.json" <<'PY'
import sys, json
video,audio=json.load(open(sys.argv[1]))["streams"]
assert (video["codec_name"],video["width"],video["height"],video["nb_frames"],video["avg_frame_rate"])==("av1",1280,640,"330","24/1")
assert audio["channels"]==2 and abs(float(audio["duration"])-13.75)<.03
PY
still() { magick "$1" -quality 95 "$result/$2.webp"; }
still "$out/tmp/sirocco-front/face-0053.png" previous
still "$frames/face-0053.png" hero
still "$out/tmp/afterwind-portrait/face-0053.png" portrait
still "$frames/face-0018.png" lift
still "$frames/cross-0000.png" crest
still "$frames/cross-0088.png" bank
still "$result/audit/cross-still-0064.png" off
still "$result/audit/cross-advected-0064.png" on
magick montage "$frames"/face-00{00,18,36,53,71}.png "$frames"/cross-{0000,0040,0064,0088,0128,0164,0192,0210,0236,0257}.png \
    -tile 3x5 -geometry 480x240+1+1 -background '#15110e' -quality 95 "$result/contact.webp"
cp scenes/salt_maw/{EDDY.md,afterwind.json} "$result/"
cp tools/loft-verify/salt_maw/afterwind.html "$out/"
