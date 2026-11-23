# Batch 05 job A: HD stills of every beat, close, top (trail, Radius, disc), wave test.
. scenes/auncel_d/cams.sh
O=out/auncel_d/b05; mkdir -p $O
for t in 33 40.5 52.5 58 69 76; do shot $O/game_$t.png $t 1280x800 $GAME; done
shot $O/close_33.png 33 1280x800 $CLOSE
for t in 32 41.5 58; do shot $O/top_$t.png $t 1280x800 $TOP; done
for t in 1 6 11; do shot $O/start_$t.png $t 640x400 $START; done
