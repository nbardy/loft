#!/usr/bin/env bash
# Run through agent-build after the selected take. Downsample in linear
# light. Save the full order of the colour and exposure decisions.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export OUT="${OUT:-$PWD/out/sandworm_atlas}"
setname=${1:-selected}
export MAGICK_THREAD_LIMIT=2
for name in $(node -p 'require(process.argv[1]).map(j=>j.id).join(" ")' "$OUT/$setname.json"); do
    magick "$OUT/$setname/$name.png" -colorspace RGB -filter Lanczos -resize 66.6666667% \
        -colorspace sRGB -quality 95 "$OUT/$name.webp"
    magick identify -ping -format '%f  %wx%h\n' "$OUT/$name.webp"
done
