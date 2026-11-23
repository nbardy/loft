#!/bin/sh
# One render batch. Run from the worktree root through ~/git/loft/out/auncel/gpu.sh.
# Each line of scenes/auncel_b/batch.txt: NAME SIZE T FRAMES FPS CAMERA SETS...
#   SIZE 1280x800 with FRAMES 1 uses `still`; anything else uses `clip`. CAMERA is game|wide|top|close|low.
LOFT=${LOFT:-$HOME/git/_wt/loft-bin/loft-c3660843-auncel}
OUT=$HOME/git/loft/out/auncel/b/raw
SCENE=scenes/auncel_b/main.loft
cam() {
  case $1 in
    game)  echo "--set eye_x=-4.0 --set eye_y=5.2 --set eye_z=10.5 --set look_x=0 --set look_y=1.95 --set look_z=0 --set fov_deg=30" ;;
    wide)  echo "--set eye_x=-7.5 --set eye_y=7.0 --set eye_z=13.5 --set look_x=0 --set look_y=1.2 --set look_z=0 --set fov_deg=45" ;;
    top)   echo "--set eye_x=0 --set eye_y=22 --set eye_z=0.02 --set look_x=0 --set look_y=0 --set look_z=0 --set fov_deg=30" ;;
    close) echo "--set eye_x=-0.72 --set eye_y=3.55 --set eye_z=1.89 --set look_x=-0.22 --set look_y=3.35 --set look_z=0.58 --set fov_deg=30" ;;
    low)   echo "--set eye_x=-5.0 --set eye_y=1.7 --set eye_z=12.0 --set look_x=0 --set look_y=2.0 --set look_z=0 --set fov_deg=30" ;;
  esac
}
grep -v '^#' scenes/auncel_b/batch.txt | while read -r name size t frames fps camera sets; do
  [ -z "$name" ] && continue
  rows=${size#*x}
  start=$(date +%s)
  if [ "$size" = "1280x800" ] && [ "$frames" = "1" ]; then
    $LOFT still $SCENE "$OUT/$name.png" --t "$t" $(cam "$camera") --set film_rows=$rows $sets > "$OUT/$name.log" 2>&1
  else
    rm -rf "$OUT/$name"; mkdir -p "$OUT/$name"
    $LOFT clip $SCENE $(cam "$camera") --set film_rows=$rows $sets --out "$OUT/$name" --size "$size" --frames "$frames" --fps "$fps" --start "$t" > "$OUT/$name.log" 2>&1
  fi
  echo "$name exit $? $(( $(date +%s) - start ))s"
done
