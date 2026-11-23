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
b3)
  start=$(date +%s)
  F() { $L --set act=$2 --set view=$3 --set look=0 --set rows=800 render $S --out "$O/$1.png" --size 1280x800 --time $4 >/dev/null; }
  F game_t1 0 0 1.0
  F game_t5 0 0 5.0
  $L --set act=0 --set view=0 --set rows=800 render $S --out "$O/game_t1_id.png" --size 1280x800 --time 1.0 --aov id >/dev/null || echo "id aov failed"
  F close_t2 0 1 2.0
  F close_t12 0 1 12.0
  F close_t7 0 1 7.0
  F close_t8 0 1 8.3
  F top_t4 0 2 4.0
  F tip_t1 0 3 1.5
  echo "stills: $(( $(date +%s) - start )) s"
  c clip4 0 0 0 0 4 12 640x400 400
  echo "b3 total: $(( $(date +%s) - start )) s"
  ;;
b4)
  start=$(date +%s)
  F() { $L --set act=$2 --set view=$3 --set look=0 --set rows=800 render $S --out "$O/$1.png" --size 1280x800 --time $4 >/dev/null; }
  F game_t1 0 0 1.0
  F game_t5 0 0 5.0
  $L --set act=0 --set view=0 --set rows=800 render $S --out "$O/game_id.png" --size 1280x800 --time 1.0 --aov id >/dev/null
  F close_t2 0 1 2.0
  F close_t12 0 1 12.0
  F close_t7 0 1 7.0
  F close_t8 0 1 8.3
  F top_t4 0 2 4.0
  F tip_t1 0 3 1.5
  echo "stills: $(( $(date +%s) - start )) s"
  c idle_game 0 0 0 0 120 12 640x400 400
  echo "idle clip: $(( $(date +%s) - start )) s"
  c lag_top 0 2 0 1.0 108 24 640x400 400
  echo "b4 total: $(( $(date +%s) - start )) s"
  ;;
b5)
  start=$(date +%s)
  $L --set act=1 --set view=2 --set rows=800 render $S --out "$O/top_t20.png" --size 1280x800 --time 20 >/dev/null
  c travel_game 1 0 0 0 240 12 640x400 400
  echo "travel game: $(( $(date +%s) - start )) s"
  c travel_top 1 2 0 0 120 6 640x400 400
  echo "b5 total: $(( $(date +%s) - start )) s"
  ;;
b6)
  start=$(date +%s)
  c radius_game 2 0 0 2.0 144 12 640x400 400
  echo "radius: $(( $(date +%s) - start )) s"
  c unfold_game 2 0 0 14.0 168 12 640x400 400
  echo "b6 total: $(( $(date +%s) - start )) s"
  ;;
b7)
  start=$(date +%s)
  c spill_game 2 0 0 28.0 144 12 640x400 400
  echo "spill: $(( $(date +%s) - start )) s"
  c spill_top 2 2 0 36.5 96 24 640x400 400
  F() { $L --set act=2 --set view=$2 --set look=0 --set rows=800 render $S --out "$O/$1.png" --size 1280x800 --time $3 >/dev/null; }
  F top_radius 2 8.0
  F top_unfold 2 21.0
  F game_radius 0 8.0
  F game_unfold 0 21.0
  F game_spill 0 37.0
  echo "b7 total: $(( $(date +%s) - start )) s"
  ;;
b8)
  start=$(date +%s)
  c crawl_look2 0 0 2 0 24 12 640x400 400
  c close_wave 0 1 0 0 120 12 640x400 400
  echo "small clips: $(( $(date +%s) - start )) s"
  c hero_idle 0 0 0 0 100 10 1280x800 800
  echo "b8 total: $(( $(date +%s) - start )) s"
  ;;
b9)
  start=$(date +%s)
  $L --set act=0 --set view=0 --set rows=800 render $S --out "$O/game_final.png" --size 1280x800 --time 1.0 >/dev/null
  $L --set act=0 --set view=0 --set rows=800 render $S --out "$O/game_final_id.png" --size 1280x800 --time 1.0 --aov id >/dev/null
  $L --set act=1 --set view=2 --set rows=800 render $S --out "$O/top_t20.png" --size 1280x800 --time 20 >/dev/null
  c hero_idle 0 0 0 0 100 10 1280x800 800
  echo "hero: $(( $(date +%s) - start )) s"
  c travel_game 1 0 0 0 240 12 640x400 400
  echo "b9 total: $(( $(date +%s) - start )) s"
  ;;
b10)
  start=$(date +%s)
  c boss_game 2 0 0 0 480 12 640x400 400
  echo "b10 total: $(( $(date +%s) - start )) s"
  ;;
b11)
  start=$(date +%s)
  $L --set act=1 --set view=2 --set rows=800 render $S --out "$O/top_t20.png" --size 1280x800 --time 20 >/dev/null
  c travel_game 1 0 0 0 240 12 640x400 400
  c travel_top 1 2 0 0 120 6 640x400 400
  echo "b11 total: $(( $(date +%s) - start )) s"
  ;;
*) echo "unknown batch $B"; exit 64 ;;
esac
