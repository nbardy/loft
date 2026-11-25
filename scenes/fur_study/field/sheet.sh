#!/bin/sh
# Run from this file's directory. The shared harness owns the GPU slot.
set -eu
cd "$(dirname "$0")"
round=$1
# The shared executable and its stock passes move together. Loft locates
# its prelude at the nearest ancestor with both of these entries.
for item in Cargo.toml stdlib; do
    if [ ! -e "$item" ]; then ln -s "$HOME/git/loft/$item" "$item"; fi
done
uv run --no-project generate.py "$round"
PYTHONUNBUFFERED=1 uv run --no-project --with pillow "$HOME/git/loft/out/meta/fur/harness/sheet.py" "$round" field "$round"
