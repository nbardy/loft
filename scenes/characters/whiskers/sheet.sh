#!/bin/sh
# sheet.sh rNN [aovs] [minutes]: freeze the round (gen.py will not touch it again) and run the sheet tool for it as one
# GPU job that waits up to 4 hours in the queue (the tool's own wrapper waits 90 minutes) and declares a short limit.
set -eu
cd "$(dirname "$0")"
touch "rounds/$1/.frozen"
export SHEET_TOPIC=boss SHEET_REF=none SHEET_AOVS="${2:-}" FUR_SHEET_IN_SLOT=1
exec "$HOME/.local/bin/agent-build" --gpu --max-wait 240 --max-minutes "${3:-6}" "fur sheet whiskers/$1" \
  uv run --no-project --with pillow ~/git/loft/out/meta/fur/harness/sheet.py "rounds/$1" whiskers "$1"
