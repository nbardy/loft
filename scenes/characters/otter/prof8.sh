#!/bin/sh
# Warm profiles of several scenes of a round in ONE GPU slot: sh prof8.sh rounds/r13 OUTDIR scene ...
round="$1"; out="$2"; shift 2
mkdir -p "$out"
for s in "$@"; do
  (cd "$round" && ~/git/loft/target/release/loft profile "$s.loft" --size 960x720 --frames 120 --json "$out/$s.json") > "$out/$s.txt" 2>&1
done
