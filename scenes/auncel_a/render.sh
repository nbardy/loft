#!/bin/sh
# Render batches for the Auncel (worker A). Usage: gpu.sh sh scenes/auncel_a/render.sh BATCH
# Frames go to out/auncel_a/BATCH/ in the worktree (lossless PNG); the log gets WebP/AV1 made from them.
set -e
cd "$(dirname "$0")/../.."
L=${LOFT:-$HOME/git/_wt/loft-bin/loft-c3660843-auncel}
S=scenes/auncel_a/main.loft
B=$1
O=out/auncel_a/$B
mkdir -p "$O"
# one 640x400 still (lossless PNG): name act view look t
f() { $L --set act=$2 --set view=$3 --set look=$4 --set rows=400 render $S --out "$O/$1.png" --size 640x400 --time $5 >/dev/null; }
# a clip: name act view look start frames fps WxH rows
c() { $L clip $S --set act=$2 --set view=$3 --set look=$4 --set rows=$9 --out "$O/$1" --size $8 --frames $6 --fps $7 --start $5 >/dev/null; }
case $B in
b1)
  start=$(date +%s)
  c timing 0 0 0 0 4 12 640x400 400
  echo "timing 4 frames: $(( $(date +%s) - start )) s"
  for k in 3 1 2 0; do f game_look$k 0 0 $k 5; f close_look$k 0 1 $k 8.5; done
  f tip_look0 0 3 0 1.5
  f top_idle 0 2 0 4.0
  f game_travel 1 0 0 10
  f top_travel 1 2 0 20
  f game_radius 2 0 0 8
  f game_unfold 2 0 0 20
  f game_spill 2 0 0 34
  echo "b1 total: $(( $(date +%s) - start )) s"
  ;;
b2)
  start=$(date +%s)
  for k in 3 1 2 0; do f game_look$k 0 0 $k 5; f close_look$k 0 1 $k 8.5; done
  f tip_look0 0 3 0 1.5
  f top_idle 0 2 0 4.0
  echo "act0: $(( $(date +%s) - start )) s"
  f game_travel 1 0 0 10
  f top_travel 1 2 0 20
  f game_radius 2 0 0 8
  f game_unfold 2 0 0 20
  f game_spill 2 0 0 34
  echo "b2 total: $(( $(date +%s) - start )) s"
  ;;
*) echo "unknown batch $B"; exit 64 ;;
esac
