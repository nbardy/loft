#!/bin/sh
# sheet.sh OUT.webp TILE_COLUMNS DIR/NAME ... : one labelled contact sheet from frame_000.png of each clip dir.
set -e
out=$1; cols=$2; shift 2
args=""
for d in "$@"; do args="$args -label $(basename $d) $d/frame_000.png"; done
# shellcheck disable=SC2086
magick montage $args -tile ${cols}x -geometry 640x400+4+4 -background '#0d0d0a' -fill '#cfd3c4' -pointsize 18 -quality 95 "$out"
