#!/bin/sh
# enc.sh FRAMES_DIR FPS OUT.mp4 : AV1 clip for the log.
ffmpeg -nostdin -loglevel error -y -framerate "$2" -i "$1/frame_%03d.png" -c:v libsvtav1 -preset 10 -crf 42 -pix_fmt yuv420p "$3" 2>&1 | grep -v "^Svt" ; true
