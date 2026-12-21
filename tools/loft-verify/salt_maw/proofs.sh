#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
out="${OUT:-out/sandworm_atlas}"
export MAGICK_THREAD_LIMIT=2
mkdir -p "$out/previews"
for file in "$out"/boards/*.webp; do
  preview="$out/previews/${file##*/}"
  if [[ ! -s "$preview" || "$file" -nt "$preview" ]]; then
    magick -limit memory 384MiB "$file" -resize '1072x954>' -quality 95 "webp:$preview.next"
    mv "$preview.next" "$preview"
  fi
done
