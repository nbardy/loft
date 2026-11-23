# Camera presets for main.loft (params), sourced by render.sh.
LOFT=${LOFT:-$HOME/git/_wt/loft-bin/loft-c3660843-auncel}
SCENE=scenes/auncel_d/main.loft
GAME="--set cam_ex=0 --set cam_ey=6 --set cam_ez=8 --set cam_ax=0 --set cam_ay=1.7 --set cam_az=0 --set cam_fov=0.64"
LOW="--set cam_ex=0 --set cam_ey=3.2 --set cam_ez=9.5 --set cam_ax=0 --set cam_ay=2.0 --set cam_az=0 --set cam_fov=0.733"
HIGH="--set cam_ex=0 --set cam_ey=10 --set cam_ez=7 --set cam_ax=0 --set cam_ay=1.0 --set cam_az=0 --set cam_fov=0.733"
TOP="--set cam_ex=3.2 --set cam_ey=13 --set cam_ez=-2.19 --set cam_ax=3.2 --set cam_ay=0 --set cam_az=-2.2 --set cam_fov=0.785"
CLOSE="--set cam_ex=0.35 --set cam_ey=3.3 --set cam_ez=2.2 --set cam_ax=0 --set cam_ay=3.1 --set cam_az=0.6 --set cam_fov=0.349"
DISH="--set cam_ex=6.483 --set cam_ey=15 --set cam_ez=-4.479 --set cam_ax=6.483 --set cam_ay=4 --set cam_az=-4.489 --set cam_fov=0.35"

# shot OUT T SIZE SETS... : one frame. `still` is fixed at 1280x800, so other sizes are a one-frame
# clip into a scratch folder beside OUT. The footprint param follows the height.
shot() {
  out=$1; t=$2; size=$3; shift 3
  h=${size#*x}
  s0=$(date +%s)
  if [ "$size" = 1280x800 ]; then
    tmp="$out.d"; mkdir -p "$tmp"; "$LOFT" "$@" --set cam_h=$h clip $SCENE --out "$tmp" --size 1280x800 --frames 1 --fps 24 --start "$t" 2>&1 | tail -1; mv "$tmp/frame_000.png" "$out"; mv "$tmp/meta.json" "$out.json"; rmdir "$tmp"
  else
    tmp="$out.d"; mkdir -p "$tmp"
    "$LOFT" "$@" --set cam_h=$h clip $SCENE --out "$tmp" --size "$size" --frames 1 --fps 24 --start "$t" 2>&1 | tail -2
    mv "$tmp/frame_000.png" "$out"; mv "$tmp/meta.json" "$out.json"; rmdir "$tmp"
  fi
  echo "$(( $(date +%s) - s0 ))s <- $out"
}
START="--set cam_ex=6.483 --set cam_ey=6 --set cam_ez=3.511 --set cam_ax=6.483 --set cam_ay=1.7 --set cam_az=-4.489 --set cam_fov=0.64"
RIM="--set cam_ex=6.483 --set cam_ey=4.6 --set cam_ez=-1.3 --set cam_ax=6.483 --set cam_ay=3.45 --set cam_az=-4.2 --set cam_fov=0.6"
SWEEP="--set cam_ex=1.5 --set cam_ey=2.6 --set cam_ez=6.0 --set cam_ax=-0.6 --set cam_ay=0.7 --set cam_az=-0.6 --set cam_fov=0.85"
