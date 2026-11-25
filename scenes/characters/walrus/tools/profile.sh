#!/bin/sh
# Profiles the final scenes: 120 frames at 960x720 each, one JSON per scene under ~/git/loft/out/meta/boss/walrus/profile/.
# Run through the queue as one job:  ~/.local/bin/agent-build --gpu --max-minutes 15 "walrus profile" sh tools/profile.sh ROUND SCENE...
R=$1; shift
OUT=$HOME/git/loft/out/meta/boss/walrus/profile
mkdir -p $OUT
for S in "$@"; do
  (cd rounds/$R && ~/git/loft/target/release/loft profile $S.loft --size 960x720 --frames 120 --json $OUT/$R-$S.json > $OUT/$R-$S.txt 2>&1)
done
