#!/usr/bin/env bash
# Run from checkout root with tools/gpu_lock.sh. All four cells use identical timing.
set -euo pipefail
scene=scenes/palace_arcade/main.loft
loft=${LOFT:-target/lab/loft}
out=${OUT:-out/palace_arcade}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/still.png"; rmdir "$tmp"' EXIT
for detail in 0 1; do
  for sun in 0 1; do
    params=(--live "articulated=$detail" --live "raking=$sun" --live span=11)
    cell="$out/${detail}_${sun}"
    case ${1:-plates} in
      plates)
        "$loft" render "$scene" "${params[@]}" --time 3 --size 1440x810 --out "$tmp/still.png"
        cwebp -quiet -q 95 "$tmp/still.png" -o "$cell.webp"
        ;;
      clips) "$loft" clip "$scene" "${params[@]}" --start 0 --size 768x432 --frames 240 --fps 24 --out "$cell.mp4" --json "$cell.json" ;;
      *) echo 'Expected plates or clips' >&2; exit 2 ;;
    esac
  done
done
