# Batch 02: the shell bound fix, the timeline from game, wave test, top, close, dish lag clip.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b02; mkdir -p $O
S=640x400
for t in 33 36 38.5 40.5 43 50 53.5 58 64 68 70 74 79; do shot $O/game_$t.png $t $S $GAME; done
for t in 1 6 11; do shot $O/start_$t.png $t $S $START; done
shot $O/top_32.png 32 $S $TOP
shot $O/top_82.png 82 $S $TOP
shot $O/game_33_hd.png 33 1280x800 $GAME
shot $O/close_33_hd.png 33 1280x800 $CLOSE
s0=$(date +%s); $LOFT $DISH --set cam_h=250 clip $SCENE --out $O/dish --size 400x250 --frames 48 --fps 12 --start 1.5 2>&1 | tail -2; echo "dish clip $(( $(date +%s) - s0 ))s"
