#!/bin/sh
# Profile several scenes of a round in ONE GPU slot: sh profile.sh rounds/r10 OUTDIR scene1 scene2 ...
# Run as: ~/.local/bin/agent-build --gpu --max-minutes 12 "otter profile" sh profile.sh ...
round="$1"; out="$2"; shift 2
mkdir -p "$out"
for s in "$@"; do
  (cd "$round" && ~/git/loft/target/release/loft profile "$s.loft" --size 960x720 --frames 120 --json "$out/$s.json") > "$out/$s.txt" 2>&1
done
