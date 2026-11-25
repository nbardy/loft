#!/bin/sh
# prof.sh SCENE NAME : warmed `loft profile`, 960x720, 120 frames, one short GPU job. JSON goes to out/meta/boss/whiskers/prof/NAME.json
set -eu
scene=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
out="$HOME/git/loft/out/meta/boss/whiskers/prof"
mkdir -p "$out"
cd "$(dirname "$scene")"
exec "$HOME/.local/bin/agent-build" --gpu --max-wait 90 --max-minutes 5 "whiskers profile $2: 120 warmed frames at 960x720" \
  "$HOME/git/loft/target/release/loft" profile "$scene" --size 960x720 --frames 120 --json "$out/$2.json"
