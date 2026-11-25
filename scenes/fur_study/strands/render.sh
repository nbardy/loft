#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
base="$HOME/git/loft/out/meta/fur"
round=$1
dest="$base/strands/sources/$round"
mkdir -p "$dest"
cp "$here/rounds/$round/"*.loft "$dest/"
PYTHONUNBUFFERED=1 uv run --no-project --with pillow "$base/harness/sheet.py" "$dest" strands "$round"
