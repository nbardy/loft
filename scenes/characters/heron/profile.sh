#!/bin/sh
# One GPU job: warmed profiles (120 frames, 960x720) of three final scenes of r12, one JSON each under out/meta/boss/heron/profile/.
set -e
OUT="$HOME/git/loft/out/meta/boss/heron/profile"
mkdir -p "$OUT"
cd "$HOME/git/_wt/boss-heron/scenes/characters/heron/rounds/r12"
for s in f00_C_q3_moon f03_B_q3_moon f06_C_face_moon; do
  "$HOME/git/loft/target/release/loft" profile "$s.loft" --size 960x720 --frames 120 --json "$OUT/$s.json" > "$OUT/$s.txt" 2>&1 || true
done
