#!/usr/bin/env bash
set -euo pipefail
cd "${1:?pass the directory of rendered frames and line.wav}"
test -s frame095.png
ffmpeg -hide_banner -loglevel error -y -framerate 30 -i frame%03d.png -i line.wav \
  -vf 'scale=960:720:flags=lanczos,format=yuv420p' -af apad -t 3.2 \
  -c:v libsvtav1 -preset 10 -crf 42 -svtav1-params lp=2 -c:a aac -movflags +faststart bram.mp4
ffprobe -v error -show_entries stream=codec_name,nb_frames,duration -of compact bram.mp4
