#!/bin/sh
# sheet.sh rNN [aovs]: freeze the round (gen.py will not touch it again) and run the sheet tool for it.
set -eu
cd "$(dirname "$0")"
touch "rounds/$1/.frozen"
SHEET_TOPIC=boss SHEET_REF=none SHEET_AOVS="${2:-}" exec uv run --no-project --with pillow ~/git/loft/out/meta/fur/harness/sheet.py "rounds/$1" whiskers "$1"
