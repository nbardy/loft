# Batch 05 job B: lag, idle and travel clips, plus re-shot stills after the material fixes.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b05; mkdir -p $O
# clipit NAME "CAMERA SETS" CLIP ARGS...
clipit() { name=$1; sets=$2; shift 2; s0=$(date +%s); $LOFT $sets clip $SCENE --out $O/$name "$@" 2>&1 | tail -1; echo "$name $(( $(date +%s) - s0 ))s"; }
clipit dish "$DISH --set cam_h=250" --size 400x250 --frames 48 --fps 12 --start 1.5
clipit idle "$START --set cam_h=400" --size 640x400 --frames 144 --fps 12 --start 0
clipit travel "$TOP --set cam_h=400" --size 640x400 --frames 160 --fps 8 --start 12
shot $O/close_33b.png 33 1280x800 $CLOSE
shot $O/game_52.5b.png 52.5 1280x800 $GAME
shot $O/game_76b.png 76 1280x800 $GAME
